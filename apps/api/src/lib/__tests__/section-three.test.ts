import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { randomUUID } from "node:crypto";
import { SignJWT } from "jose";
import { eq, inArray, sql } from "drizzle-orm";
import { afterAll, expect, test, vi } from "vitest";
import { bookings, closeDb, events, getDb, mapAuthUser, restaurants, reviewReminderJobs, subscriptionPayments, users } from "@tablebook/db";
import { PUT as putProfile } from "@/app/api/v2/me/route";
import { GET as getPremium, PUT as setPremium } from "@/app/api/v2/owner/[id]/premium/route";
import { POST as pay } from "@/app/api/v1/subscription/pay/route";
import { createTrialSubscription } from "@/lib/subscription-service";
import { GET as getReservation, POST as postReservation } from "@/app/api/v2/reservations/[...path]/route";
import { createMobileSession } from "@/lib/mobile-session";
import { photoContentType, maxPhotoBytes } from "@/lib/storage";

import { availability } from "@/lib/catalog-service";
import { readReservations } from "@/lib/reservations-service";
import { GET as getBlacklist, POST as addBlockedGuest, DELETE as deleteBlockedGuest } from "@/app/api/v2/owner/[id]/blacklist/route";

import { processDueReviewReminders } from "@/lib/review-reminders-service";
import { sendReviewReminderEmail } from "@/lib/email";

vi.mock("@/lib/email", () => ({ sendReviewReminderEmail: vi.fn() }));

import { POST as enqueueReminder } from "@/app/api/v2/owner/[id]/reminders/route";
import { GET as readAnalytics, PUT as reportRevenue } from "@/app/api/v2/owner/[id]/analytics/route";
import { GET as readReviews, PUT as saveReview, DELETE as deleteReview } from "@/app/api/v2/restaurants/[id]/reviews/route";
import { POST as reviewLink } from "@/app/api/v2/review-link/route";
import { GET as mobileLink } from "@/app/mobile-link/[action]/route";
import { signReviewReminderToken } from "@/lib/review-reminder-token";
import { POST as createRestaurant } from "@/app/api/v2/owner/restaurants/route";
import { PUT as updateRestaurant } from "@/app/api/v2/owner/restaurants/[id]/route";
import { POST as uploadPhoto, PUT as editPhotos } from "@/app/api/v2/owner/restaurants/[id]/photos/route";
import { GET as servePhoto } from "@/app/media/local/[id]/[file]/route";

const databaseURL = process.env.TEST_DATABASE_URL;

afterAll(async () => {
  await closeDb();
});

test("rejects the legacy payment endpoint", async () => {
  expect((await pay()).status).toBe(410);
});

test("rejects forged image content and oversized uploads", () => {
  expect(photoContentType(Buffer.from("<svg/>"))).toBeNull();
  expect(photoContentType(Buffer.alloc(maxPhotoBytes + 1))).toBeNull();
  expect(photoContentType(Buffer.from("ffd8ffe00000ffd9", "hex"))).toBe("image/jpeg");
});

test.skipIf(!databaseURL)("persists profiles and scopes repeatable demo commands to verified owners", async () => {
  process.env.DATABASE_URL = databaseURL!;
  const db = getDb();
  const accounts = await db.insert(users).values(
    (["user", "restaurant_owner", "restaurant_owner"] as const).map((role) => ({
      role, email: randomUUID() + "@example.test", passwordHash: "unused", emailVerified: true
    }))
  ).returning();
  const [guest, owner, other] = accounts;
  const ids = accounts.map(({ id }) => id);
  const storage = await mkdtemp(join(tmpdir(), "tablebook-photo-test-"));
  try {
    const [guestSession, ownerSession, otherSession] = await Promise.all(accounts.map(
      (row) => createMobileSession(mapAuthUser(row))
    ));
    if (!guestSession || !ownerSession || !otherSession) throw new Error("Missing test sessions");
    const [restaurant] = await db.insert(restaurants).values({
      ownerId: owner.id, nameRu: "Тест", nameEn: "Test", cuisineRu: "Тест", cuisineEn: "Test",
      districtRu: "Тест", districtEn: "Test", priceLevel: 1, distanceKm: "1", lat: "0", lng: "0",
      hasAvailability: true, tables: [{ id: "test-table", capacity: 2, zone_ru: "Зал", zone_en: "Hall" }]
    }).returning();
    function request(method: string, token: string, body?: unknown) {
      return new Request("http://localhost", { method, headers: { Authorization: "Bearer " + token },
        body: body === undefined ? undefined : JSON.stringify(body) });
    }
    const profile = await putProfile(request("PUT", guestSession.accessToken, {
      full_name: "Guest", locale: "en", preferred_cuisines: ["Italian"], preferred_districts: [], preferred_price_level: 3
    }));
    expect(profile.status).toBe(200);
    expect(await profile.json()).toMatchObject({ id: guest.id, locale: "en", preferred_price_level: 3 });
    const cleared = await putProfile(request("PUT", guestSession.accessToken, { locale: "en", preferred_cuisines: [], preferred_districts: [] }));
    expect(await cleared.json()).toMatchObject({ preferred_price_level: null });

    const context = { params: Promise.resolve({ id: restaurant.id }) };
    const command = (enabled: boolean, token = ownerSession.accessToken) =>
      setPremium(request("PUT", token, { enabled }), context);
    const paymentsBefore = await db.$count(subscriptionPayments);
    vi.stubEnv("TABLEBOOK_PREMIUM_DEMO", "false");
    expect((await command(true)).status).toBe(403);
    vi.stubEnv("TABLEBOOK_PREMIUM_DEMO", "true");
    expect((await command(true, otherSession.accessToken)).status).toBe(404);
    expect((await command(true, guestSession.accessToken)).status).toBe(403);
    for (const response of await Promise.all([command(true), command(true)])) {
      expect(await response.json()).toMatchObject({ demo: true, premium: true });
    }
    expect(await (await getPremium(request("GET", ownerSession.accessToken), context)).json())
      .toMatchObject({ demo: true, premium: true });
    const add = await addBlockedGuest(request("POST", ownerSession.accessToken, { guest_phone: "8 (999) 123-45-67" }), context);
    expect(add.status).toBe(200);
    const [blocked] = await add.json();
    expect(blocked.guest_phone).toBe("79991234567");
    expect(await (await addBlockedGuest(request("POST", ownerSession.accessToken, {
      guest_phone: "+7 999 123 45 67"
    }), context)).json()).toHaveLength(1);
    expect((await getBlacklist(request("GET", otherSession.accessToken), context)).status).toBe(404);
    const remove = new Request("http://localhost?entry=" + blocked.id, {
      method: "DELETE", headers: { Authorization: "Bearer " + ownerSession.accessToken }
    });
    expect(await (await deleteBlockedGuest(remove, context)).json()).toEqual([]);

    const date = new Date(Date.now() + 2 * 86400_000).toISOString().slice(0, 10);
    const visit = { date, time: "15:30", guests: 2 };
    expect((await availability(restaurant.id, visit)).tables).toHaveLength(1);
    const [minuteBooking] = await db.insert(bookings).values({
      ...visit, time: "15:30:45", restaurantId: restaurant.id, userId: guest.id,
      tableId: "test-table", source: "direct", status: "confirmed"
    }).returning();
    expect(minuteBooking.time.slice(0, 8)).toBe("15:30:00");
    // Simulate a legacy row whose instant was written before minute precision.
    await db.update(bookings).set({ startsAt: sql`${bookings.startsAt} + interval '45 seconds'` })
      .where(eq(bookings.id, minuteBooking.id));
    expect((await availability(restaurant.id, visit)).tables).toHaveLength(0);
    expect((await availability(restaurant.id, { ...visit, time: "15:31" })).tables).toHaveLength(1);
    const { items } = await readReservations(mapAuthUser(guest), { id: minuteBooking.id, limit: 1, offset: 0 });
    expect(items[0]).toMatchObject({ time: "15:30", startsAt: minuteBooking.startsAt.toISOString() });
    await createTrialSubscription(restaurant.id);
    const route = (...path: string[]) => ({ params: Promise.resolve({ path }) });
    const query = new URLSearchParams({ date, time: "15:31", guests: "2" });
    const catalog = await getReservation(new Request("http://localhost?" + query, {
      headers: { Authorization: "Bearer " + guestSession.accessToken }
    }), route("catalog"));
    expect(await catalog.json()).toMatchObject({ items: expect.arrayContaining([
      expect.objectContaining({ id: restaurant.id })
    ]) });
    const creation = request("POST", guestSession.accessToken, {
      ...visit, time: "15:31", restaurantId: restaurant.id, tableId: "test-table"
    });
    creation.headers.set("Idempotency-Key", randomUUID());
    const createdBooking = await postReservation(creation, route("bookings"));
    expect(createdBooking.status).toBe(201);
    const pending = await createdBooking.json();
    expect(pending.status).toBe("pending");
    expect((await postReservation(request("POST", otherSession.accessToken, { action: "confirm" }),
      route("bookings", pending.id))).status).toBe(404);
    const confirmed = await postReservation(request("POST", ownerSession.accessToken, { action: "confirm" }),
      route("bookings", pending.id));
    expect(await confirmed.json()).toMatchObject({ status: "confirmed", guestName: guest.email, time: "15:31" });
    const guestView = await getReservation(request("GET", guestSession.accessToken), route("bookings", pending.id));
    expect(await guestView.json()).toMatchObject({ status: "confirmed", guestName: null, time: "15:31" });

    const [booking] = await db.insert(bookings).values({
      restaurantId: restaurant.id, userId: guest.id, tableId: "test-table",
      status: "completed", date: "2020-01-01", time: "14:00", guests: 2, source: "direct"
    }).returning();
    const enqueue = (token: string) => enqueueReminder(request("POST", token, { bookingId: booking.id }), context);
    expect((await enqueue(otherSession.accessToken)).status).toBe(404);
    for (const response of await Promise.all([enqueue(ownerSession.accessToken), enqueue(ownerSession.accessToken)])) {
      expect(response.status).toBe(200);
    }
    const jobScope = eq(reviewReminderJobs.bookingId, booking.id);
    expect(await db.$count(reviewReminderJobs, jobScope)).toBe(1);
    vi.mocked(sendReviewReminderEmail).mockRejectedValueOnce(new Error("Temporary SMTP failure"));
    await processDueReviewReminders();
    const [waiting] = await db.select().from(reviewReminderJobs).where(jobScope);
    expect(waiting).toMatchObject({ attempts: 1, result: null, sentAt: null });
    await db.update(reviewReminderJobs).set({ nextAttemptAt: new Date(0) }).where(jobScope);
    await Promise.all([processDueReviewReminders(), processDueReviewReminders()]);
    const [sent] = await db.select().from(reviewReminderJobs).where(jobScope);
    expect(sent).toMatchObject({ attempts: 2, result: "sent", sentAt: expect.any(Date) });
    expect(sendReviewReminderEmail).toHaveBeenCalledTimes(2);
    const ticket = await signReviewReminderToken({
      bookingId: booking.id, restaurantId: restaurant.id, userId: guest.id
    });
    const linkPage = (token: string) => mobileLink(new Request("http://localhost/mobile-link/review?token=" + token),
      { params: Promise.resolve({ action: "review" }) });
    const expired = await new SignJWT({ rid: restaurant.id, uid: guest.id, typ: "review_reminder" })
      .setProtectedHeader({ alg: "HS256" }).setSubject(booking.id).setExpirationTime(1)
      .sign(new TextEncoder().encode(process.env.AUTH_SECRET));
    expect((await linkPage(expired)).status).toBe(400);
    expect((await reviewLink(request("POST", guestSession.accessToken, { token: expired }))).status).toBe(400);
    expect((await reviewLink(new Request("http://localhost", {
      method: "POST", body: JSON.stringify({ token: ticket })
    }))).status).toBe(401);
    expect((await linkPage("invalid")).status).toBe(400);
    const page = await linkPage(ticket);
    expect(page.headers.get("Referrer-Policy")).toBe("no-referrer");
    expect(await page.text()).toContain("tablebook://review?token=");
    expect((await reviewLink(request("POST", ownerSession.accessToken, { token: ticket }))).status).toBe(403);
    expect(await (await reviewLink(request("POST", guestSession.accessToken, { token: ticket }))).json())
      .toEqual({ restaurantId: restaurant.id });
    const review = await saveReview(request("PUT", guestSession.accessToken, { rating: 5, body: "Good" }), context);
    expect(await review.json()).toMatchObject({ own: { rating: 5, body: "Good" } });
    expect(await (await saveReview(request("PUT", guestSession.accessToken, { rating: 4 }), context)).json())
      .toMatchObject({ own: { rating: 4 }, items: [{ rating: 4 }] });
    expect(await (await readReviews(request("GET", ownerSession.accessToken), context)).json())
      .toMatchObject({ items: [{ rating: 4 }], canReview: false });
    expect(await (await deleteReview(request("DELETE", guestSession.accessToken), context)).json())
      .toMatchObject({ items: [] });

    const currentDay = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Moscow" }).format(new Date());
    const [currentVisit] = await db.insert(bookings).values({
      restaurantId: restaurant.id, userId: guest.id, tableId: "test-table",
      status: "completed", date: currentDay, time: "00:00", guests: 2, source: "direct"
    }).returning();
    expect((await reportRevenue(request("PUT", ownerSession.accessToken, {
      bookingId: currentVisit.id, revenueCents: 42900
    }), context)).status).toBe(200);
    expect(await (await readAnalytics(request("GET", ownerSession.accessToken), context)).json())
      .toContainEqual({ day: currentDay, total: 1, completed: 1, cancelled: 0, peak: 100, revenue: 42900 });

    const input = {
      nameRu: "Стол", nameEn: "Table", cuisineRu: "Кухня", cuisineEn: "Cuisine",
      districtRu: "Район", districtEn: "District", priceLevel: 2, latitude: 55, longitude: 37,
      timeZone: "Europe/Moscow", available: true, tables: [{ id: "stable", capacity: 2, zoneRu: "Зал", zoneEn: "Hall" }]
    };
    const createdResponse = await createRestaurant(request("POST", ownerSession.accessToken, input));
    expect(createdResponse.status).toBe(201);
    const created = await createdResponse.json();
    const editorContext = { params: Promise.resolve({ id: created.id }) };
    const updated = await updateRestaurant(request("PUT", ownerSession.accessToken, {
      ...input, available: false, tables: []
    }), editorContext);
    expect(updated.status).toBe(200);
    const [deactivated] = await db.execute(sql`
      SELECT active FROM restaurant_tables WHERE restaurant_id = ${created.id} AND id = 'stable'
    `);
    expect(deactivated.active).toBe(false);

    vi.stubEnv("PHOTO_STORAGE_DIR", storage);
    vi.stubEnv("API_PUBLIC_URL", "http://tablebook.test:3000");
    vi.stubEnv("S3_BUCKET", "");
    const jpeg = Buffer.from("ffd8ffe00000ffd9", "hex");
    const upload = (token: string, bytes: Buffer) => uploadPhoto(new Request("http://localhost", {
      method: "POST", headers: { Authorization: "Bearer " + token }, body: new Uint8Array(bytes)
    }), editorContext);
    expect((await upload(otherSession.accessToken, jpeg)).status).toBe(404);
    expect((await upload(ownerSession.accessToken, Buffer.from("not an image"))).status).toBe(415);
    const photoResponse = await upload(ownerSession.accessToken, jpeg);
    expect(photoResponse.status).toBe(200);
    const [photo] = await photoResponse.json();
    expect(photo.url).toMatch(/^http:\/\/tablebook\.test:3000\/media\/local\//);
    const file = new URL(photo.url).pathname.split("/").at(-1)!;
    const assetContext = { params: Promise.resolve({ id: created.id, file }) };
    const asset = await servePhoto(request("GET", guestSession.accessToken), assetContext);
    expect(asset.headers.get("Content-Type")).toBe("image/jpeg");
    expect(Buffer.from(await asset.arrayBuffer())).toEqual(jpeg);
    expect(await (await editPhotos(request("PUT", ownerSession.accessToken, {
      action: "delete", photoId: photo.id
    }), editorContext)).json()).toEqual([]);
    expect((await servePhoto(request("GET", guestSession.accessToken), assetContext)).status).toBe(404);

    expect(await (await command(false)).json()).toMatchObject({ demo: false, premium: false });
    expect(await (await command(false)).json()).toMatchObject({ demo: false, premium: false });
    expect(await db.$count(subscriptionPayments)).toBe(paymentsBefore);
  } finally {
    vi.unstubAllEnvs();
    await rm(storage, { recursive: true, force: true });
    await db.delete(bookings).where(eq(bookings.userId, guest.id));
    await db.delete(restaurants).where(inArray(restaurants.ownerId, [owner.id, other.id]));
    await db.delete(events).where(inArray(events.userId, ids));
    await db.delete(users).where(inArray(users.id, ids));
  }
}, 30_000);
