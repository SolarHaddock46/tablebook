import { and, eq, sql } from "drizzle-orm";
import { bookings, getDb, mapBooking, restaurants, reviews, users } from "@tablebook/db";
import type { BookingRow } from "@tablebook/db";
import { canSendReviewReminder, type Locale } from "@tablebook/shared";
import { sendReviewReminderEmail } from "@/lib/email";
import { signReviewReminderToken } from "@/lib/review-reminder-token";
import { isRestaurantPremium, loadPremiumRestaurantIds } from "@/lib/subscription-service";

export type ReviewReminderSendResult =
  | { sent: true; bookingId: string }
  | { sent: false; bookingId: string; reason: string };

async function sendReviewReminderForBooking(row: BookingRow): Promise<ReviewReminderSendResult> {
  const db = getDb();
  const booking = mapBooking(row);

  if (!row.userId) {
    return { sent: false, bookingId: row.id, reason: "no_user" };
  }

  const [userRow] = await db.select().from(users).where(eq(users.id, row.userId)).limit(1);
  if (!userRow) {
    return { sent: false, bookingId: row.id, reason: "no_user" };
  }

  const [existingReview] = await db
    .select({ id: reviews.id })
    .from(reviews)
    .where(and(eq(reviews.restaurantId, row.restaurantId), eq(reviews.userId, row.userId)))
    .limit(1);

  const eligibility = canSendReviewReminder(booking, {
    hasReview: Boolean(existingReview), startsAt: row.startsAt
  });

  if (!eligibility.eligible) {
    return { sent: false, bookingId: row.id, reason: eligibility.reason };
  }

  const [restaurantRow] = await db
    .select()
    .from(restaurants)
    .where(eq(restaurants.id, row.restaurantId))
    .limit(1);

  if (!restaurantRow) {
    return { sent: false, bookingId: row.id, reason: "restaurant_not_found" };
  }

  const premium = await isRestaurantPremium(row.restaurantId);
  if (!premium) {
    return { sent: false, bookingId: row.id, reason: "premium_required" };
  }

  const locale = userRow.locale as Locale;
  const restaurantName = locale === "ru" ? restaurantRow.nameRu : restaurantRow.nameEn;

  const token = await signReviewReminderToken({
    bookingId: row.id,
    restaurantId: row.restaurantId,
    userId: row.userId
  });

  await sendReviewReminderEmail({
    email: userRow.email,
    token,
    locale,
    restaurantName
  });

  return { sent: true, bookingId: row.id };
}

export async function enqueueReviewReminder(row: BookingRow) {
  if (!row.userId || row.reviewReminderSent || !["confirmed", "completed"].includes(row.status)) {
    return false;
  }
  if (!(await isRestaurantPremium(row.restaurantId))) return false;
  await getDb().execute(sql`
    INSERT INTO review_reminder_jobs (booking_id, next_attempt_at)
    VALUES (${row.id}, GREATEST(now(), ${row.startsAt.toISOString()}::timestamptz + interval '1 second'))
    ON CONFLICT (booking_id) DO NOTHING
  `);
  return true;
}

export async function processDueReviewReminders() {
  const db = getDb();
  const premiumIds = [...await loadPremiumRestaurantIds()];
  if (premiumIds.length > 0) {
    await db.execute(sql`
      INSERT INTO review_reminder_jobs (booking_id)
      SELECT b.id FROM bookings b
      WHERE b.starts_at < now() AND b.user_id IS NOT NULL AND NOT b.review_reminder_sent
        AND b.status IN ('confirmed', 'completed')
        AND b.restaurant_id IN (${sql.join(premiumIds.map((id) => sql`${id}::uuid`), sql`, `)})
        AND NOT EXISTS (SELECT 1 FROM review_reminder_jobs j WHERE j.booking_id = b.id)
      ORDER BY b.starts_at, b.id LIMIT 50
      ON CONFLICT (booking_id) DO NOTHING
    `);
  }

  const results: ReviewReminderSendResult[] = [];
  for (let index = 0; index < 50; index += 1) {
    const [job] = await db.execute<{ booking_id: string; attempts: number }>(sql`
      WITH due AS (
        SELECT booking_id FROM review_reminder_jobs
        WHERE result IS NULL AND next_attempt_at <= now() AND (lease_until IS NULL OR lease_until < now())
        ORDER BY next_attempt_at, booking_id LIMIT 1 FOR UPDATE SKIP LOCKED
      )
      UPDATE review_reminder_jobs j SET lease_until = now() + interval '5 minutes', attempts = j.attempts + 1
      FROM due WHERE j.booking_id = due.booking_id RETURNING j.booking_id, j.attempts
    `);
    if (!job) break;

    let result: ReviewReminderSendResult;
    try {
      const [row] = await db.select().from(bookings).where(eq(bookings.id, job.booking_id));
      result = row ? await sendReviewReminderForBooking(row)
        : { sent: false, bookingId: job.booking_id, reason: "missing_booking" };
    } catch {
      result = { sent: false, bookingId: job.booking_id, reason: "delivery_failed" };
    }
    const retry = !result.sent && job.attempts < 5
      && ["delivery_failed", "premium_required"].includes(result.reason);
    await db.transaction(async (tx) => {
      const finished = await tx.execute(sql`
        UPDATE review_reminder_jobs SET lease_until = NULL,
          next_attempt_at = now() + (${2 ** job.attempts} * interval '1 minute'),
          result = ${retry ? null : result.sent ? "sent" : result.reason},
          sent_at = CASE WHEN ${result.sent} THEN now() ELSE NULL END
        WHERE booking_id = ${job.booking_id} AND attempts = ${job.attempts}
        RETURNING booking_id
      `);
      if (result.sent && finished.length) {
        await tx.update(bookings).set({ reviewReminderSent: true, updatedAt: new Date() })
          .where(eq(bookings.id, job.booking_id));
      }
    });
    results.push(result);
  }

  const sent = results.filter((item) => item.sent).length;
  return { processed: results.length, sent, skipped: results.length - sent, results };
}
