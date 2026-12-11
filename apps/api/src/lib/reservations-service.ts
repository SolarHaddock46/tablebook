import { isRestaurantPremium, matchesBlacklistPhone } from "./subscription-service";
import { createHash } from "node:crypto";
import { and, asc, desc, eq, gt, inArray, sql } from "drizzle-orm";
import {
  bookingCommands, bookings, events, getDb, restaurantBlacklist, restaurants,
  restaurantSubscriptions, subscriptionPlans, users,
  type BookingRow, type RestaurantRow
} from "@tablebook/db";
import type { AuthUser } from "@tablebook/shared";
import { bookingMinute, cancellationFor, freeTablesFor, sameBookingMinute, type Visit } from "./booking-slots";
import { ReservationError, unavailable } from "./reservation-errors";

type Tx = Parameters<Parameters<ReturnType<typeof getDb>["transaction"]>[0]>[0];
export type ReservationInput = Visit & {
  restaurantId: string;
  tableId: string;
  source: "direct" | "ai-alternative" | "quick-book";
  revenueCents?: number;
  manual?: { name: string; phone: string; note?: string };
};
export type ReservationAction = "confirm" | "reject" | "cancel" | "complete";

function reservationView(row: BookingRow, restaurant: RestaurantRow, owner: boolean, name?: string | null) {
  const now = Date.now();
  const minute = bookingMinute(row.startsAt);
  const cancellation = cancellationFor(row.status, row.startsAt);
  return {
    id: row.id, restaurantId: row.restaurantId, restaurantNameRu: restaurant.nameRu,
    restaurantNameEn: restaurant.nameEn, timeZone: restaurant.timeZone, tableId: row.tableId,
    date: row.date, time: row.time.slice(0, 5), guests: row.guests, status: row.status,
    startsAt: minute.toISOString(), cancellationDeadline: cancellation.deadline.toISOString(),
    canCancel: cancellation.allowed,
    canComplete: owner && row.status === "confirmed" && now >= minute.getTime(),
    rejectionReason: row.rejectionReason, isManual: row.isManual,
    guestName: owner ? row.guestName ?? name ?? null : null,
    guestPhone: owner ? row.guestPhone : null, note: owner ? row.manualNote : null
  };
}

async function lockRestaurant(tx: Tx, id: string) {
  const [restaurant] = await tx.select().from(restaurants).where(eq(restaurants.id, id)).for("update");
  if (!restaurant) throw new ReservationError(404, "NOT_FOUND");
  return restaurant;
}

async function requireFreeSlot(tx: Tx, restaurant: RestaurantRow, input: Visit & { tableId: string }) {
  const [table] = await tx.execute<{ id: string }>(sql`
    SELECT options.id FROM restaurants r CROSS JOIN LATERAL (${freeTablesFor(input)}) options
    WHERE r.id = ${restaurant.id}::uuid AND options.id = ${input.tableId}`);
  if (!table) unavailable();
}

async function consumeLimit(tx: Tx, restaurant: RestaurantRow) {
  const [subscription] = await tx.select({
    id: restaurantSubscriptions.id, status: restaurantSubscriptions.status,
    expiresAt: restaurantSubscriptions.expiresAt, lastResetAt: restaurantSubscriptions.lastResetAt,
    count: restaurantSubscriptions.bookingsThisMonth, limit: subscriptionPlans.maxBookingsMonthly
  }).from(restaurantSubscriptions)
    .innerJoin(subscriptionPlans, eq(subscriptionPlans.id, restaurantSubscriptions.planId))
    .where(eq(restaurantSubscriptions.restaurantId, restaurant.id))
    .orderBy(desc(restaurantSubscriptions.createdAt), desc(restaurantSubscriptions.id)).limit(1)
    .for("update", { of: restaurantSubscriptions });
  if (!subscription) throw new ReservationError(403, "NO_SUBSCRIPTION");
  const clock = new Intl.DateTimeFormat("en", { timeZone: restaurant.timeZone, year: "numeric", month: "numeric" });
  const now = new Date();
  const reset = clock.format(now) !== clock.format(subscription.lastResetAt);
  const count = reset ? 0 : subscription.count;
  if (count >= subscription.limit || subscription.status === "expired" ||
      subscription.status === "cancelled" || (subscription.expiresAt && subscription.expiresAt <= now)) {
    throw new ReservationError(403, "BOOKING_LIMIT_REACHED");
  }
  await tx.update(restaurantSubscriptions).set({
    bookingsThisMonth: count + 1, ...(reset ? { lastResetAt: now } : {})
  }).where(eq(restaurantSubscriptions.id, subscription.id));
}

async function rejectCompetitors(tx: Tx, winner: BookingRow, actorId: string) {
  const rejected = await tx.update(bookings)
    .set({ status: "rejected", rejectionReason: "slot_taken", updatedAt: new Date() })
    .where(and(eq(bookings.restaurantId, winner.restaurantId), eq(bookings.tableId, winner.tableId),
      sameBookingMinute(sql`${bookings.startsAt}`, sql`${bookingMinute(winner.startsAt).toISOString()}::timestamptz`), eq(bookings.status, "pending")))
    .returning({ id: bookings.id });
  if (rejected.length) {
    await tx.insert(events).values(rejected.map(({ id }) => ({
      userId: actorId, eventName: "booking_rejected",
      payload: { booking_id: id, restaurant_id: winner.restaurantId, reason: "slot_taken" }
    })));
  }
}

function isSlotConflict(error: unknown): boolean {
  if (typeof error !== "object" || error === null) return false;
  if ("code" in error && error.code === "23505" && "constraint_name" in error &&
      ["idx_bookings_slot", "bookings_confirmed_instant"].includes(String(error.constraint_name))) return true;
  return "cause" in error && isSlotConflict(error.cause);
}

export async function createReservation(actor: AuthUser, input: ReservationInput, key: string) {
  const owner = Boolean(input.manual);
  if (actor.role !== (owner ? "restaurant_owner" : "user")) throw new ReservationError(403, "FORBIDDEN");
  const fingerprint = createHash("sha256").update(JSON.stringify([
    input.restaurantId, input.tableId, input.date, input.time, input.guests, input.source, input.revenueCents ?? 0,
    input.manual?.name, input.manual?.phone, input.manual?.note
  ])).digest("hex");
  try {
    return await getDb().transaction(async (tx) => {
      const lookup = and(eq(bookingCommands.actorId, actor.id), eq(bookingCommands.key, key));
      const [claimed] = await tx.insert(bookingCommands).values({ actorId: actor.id, key, fingerprint })
        .onConflictDoNothing().returning({ key: bookingCommands.key });
      if (!claimed) {
        const [saved] = await tx.select().from(bookingCommands).where(lookup);
        if (!saved || saved.fingerprint !== fingerprint) throw new ReservationError(409, "IDEMPOTENCY_CONFLICT");
        return saved.result as ReturnType<typeof reservationView>;
      }
      const restaurant = await lockRestaurant(tx, input.restaurantId);
      if (owner && restaurant.ownerId !== actor.id) throw new ReservationError(404, "NOT_FOUND");
      await requireFreeSlot(tx, restaurant, input);
      const phone = input.manual?.phone ?? actor.phone;
      if (phone && await isRestaurantPremium(restaurant.id, tx)) {
        const [blocked] = await tx.select({ id: restaurantBlacklist.id }).from(restaurantBlacklist)
          .where(and(eq(restaurantBlacklist.restaurantId, restaurant.id), matchesBlacklistPhone(phone)));
        if (blocked) throw new ReservationError(403, "GUEST_BLACKLISTED");
      }
      await consumeLimit(tx, restaurant);
      const [row] = await tx.insert(bookings).values({
        restaurantId: restaurant.id, userId: owner ? null : actor.id, tableId: input.tableId,
        date: input.date, time: input.time, guests: input.guests, status: owner ? "confirmed" : "pending",
        source: input.source, revenueCents: input.revenueCents ?? 0, isManual: owner,
        guestName: input.manual?.name, guestPhone: input.manual?.phone, manualNote: input.manual?.note
      }).returning();
      if (owner) await rejectCompetitors(tx, row, actor.id);
      await tx.insert(events).values({
        userId: actor.id, eventName: owner ? "manual_booking_created" : "booking_created",
        payload: { booking_id: row.id, restaurant_id: restaurant.id, source: input.source }
      });
      const result = reservationView(row, restaurant, owner);
      await tx.update(bookingCommands).set({ result }).where(lookup);
      return result;
    });
  } catch (error) {
    if (isSlotConflict(error)) unavailable();
    throw error;
  }
}

export async function changeReservation(actor: AuthUser, id: string, action: ReservationAction, reason?: string) {
  try {
    return await getDb().transaction(async (tx) => {
      const [current] = await tx.select({ restaurantId: bookings.restaurantId }).from(bookings).where(eq(bookings.id, id));
      if (!current) throw new ReservationError(404, "NOT_FOUND");
      const restaurant = await lockRestaurant(tx, current.restaurantId);
      const [row] = await tx.select().from(bookings).where(eq(bookings.id, id)).for("update");
      const owner = actor.role === "restaurant_owner" && restaurant.ownerId === actor.id;
      const guest = actor.role === "user" && row?.userId === actor.id;
      if (!row || !(action === "cancel" ? guest || (owner && row.isManual) : owner)) throw new ReservationError(404, "NOT_FOUND");
      const now = new Date();
      const view = reservationView(row, restaurant, owner);
      if (action === "confirm") {
        if (row.status !== "pending") {
          if (row.rejectionReason === "slot_taken") unavailable();
          throw new ReservationError(409, "INVALID_STATUS");
        }
        await requireFreeSlot(tx, restaurant, { ...row, time: row.time.slice(0, 5) });
      }
      if (action === "reject" && row.status !== "pending") throw new ReservationError(409, "INVALID_STATUS");
      if (action === "complete" && !view.canComplete) throw new ReservationError(409, "INVALID_STATUS");
      if (action === "cancel" && !view.canCancel) throw new ReservationError(409, "CANCELLATION_UNAVAILABLE");
      const status = { confirm: "confirmed", reject: "rejected", cancel: "cancelled", complete: "completed" } as const;
      const [updated] = await tx.update(bookings).set({
        status: status[action], updatedAt: now,
        ...(action === "cancel" ? { cancelledAt: now } : {}),
        ...(action === "reject" ? { rejectionReason: reason } : {})
      }).where(eq(bookings.id, id)).returning();
      if (action === "confirm") await rejectCompetitors(tx, updated, actor.id);
      await tx.insert(events).values({
        userId: actor.id, eventName: `booking_${updated.status}`,
        payload: { booking_id: updated.id, restaurant_id: restaurant.id }
      });
      const [guestAccount] = owner && updated.userId
        ? await tx.select({ name: sql<string>`coalesce(${users.displayName}, ${users.fullName}, ${users.email})` })
          .from(users).where(eq(users.id, updated.userId))
        : [];
      return reservationView(updated, restaurant, owner, guestAccount?.name);
    });
  } catch (error) {
    if (isSlotConflict(error)) unavailable();
    throw error;
  }
}

export async function ownedRestaurants(actor: AuthUser) {
  if (actor.role !== "restaurant_owner") throw new ReservationError(403, "FORBIDDEN");
  return getDb().select({
    id: restaurants.id, nameRu: restaurants.nameRu, nameEn: restaurants.nameEn, timeZone: restaurants.timeZone
  }).from(restaurants).where(eq(restaurants.ownerId, actor.id)).orderBy(asc(restaurants.createdAt), asc(restaurants.id));
}

export async function readReservations(actor: AuthUser, input: {
  id?: string; restaurantId?: string; date?: string; filter?: "pending" | "confirmed" | "all";
  past?: boolean; offset: number; limit: number;
}) {
  const owner = actor.role === "restaurant_owner";
  if (!owner && actor.role !== "user") throw new ReservationError(403, "FORBIDDEN");
  const db = getDb();
  const conditions = [
    owner ? eq(restaurants.ownerId, actor.id) : eq(bookings.userId, actor.id)
  ];
  if (input.id) conditions.push(eq(bookings.id, input.id));
  if (owner && input.restaurantId) conditions.push(eq(bookings.restaurantId, input.restaurantId));
  if (owner && input.date) conditions.push(eq(bookings.date, input.date));
  if (owner && input.filter && input.filter !== "all") conditions.push(eq(bookings.status, input.filter));
  if (!owner && !input.id) {
    const active = and(inArray(bookings.status, ["pending", "confirmed"]), gt(bookings.startsAt, new Date()));
    conditions.push(input.past ? sql`not (${active})` : active!);
  }
  const direction = input.past ? desc : asc;
  const rows = await db.select({ row: bookings, restaurant: restaurants,
    name: sql<string | null>`coalesce(${users.displayName}, ${users.fullName}, ${users.email})`
  }).from(bookings).innerJoin(restaurants, eq(restaurants.id, bookings.restaurantId))
    .leftJoin(users, eq(users.id, bookings.userId)).where(and(...conditions))
    .orderBy(direction(bookings.startsAt), direction(bookings.id)).offset(input.offset).limit(input.limit + 1);
  if (input.id && !rows.length) throw new ReservationError(404, "NOT_FOUND");
  return {
    items: rows.slice(0, input.limit).map(({ row, restaurant, name }) => reservationView(row, restaurant, owner, name)),
    nextOffset: rows.length > input.limit ? input.offset + input.limit : null
  };
}

export async function pendingReservations(actor: AuthUser, restaurantId: string) {
  if (actor.role !== "restaurant_owner") throw new ReservationError(403, "FORBIDDEN");
  const db = getDb();
  const [restaurant] = await db.select({ id: restaurants.id }).from(restaurants)
    .where(and(eq(restaurants.id, restaurantId), eq(restaurants.ownerId, actor.id)));
  if (!restaurant) throw new ReservationError(404, "NOT_FOUND");
  const [row] = await db.select({ total: sql<number>`count(*)::int` }).from(bookings)
    .where(and(eq(bookings.restaurantId, restaurantId), eq(bookings.status, "pending")));
  return row.total;
}
