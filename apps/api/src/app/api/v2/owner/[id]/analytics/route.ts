import { and, eq, sql } from "drizzle-orm";
import { z } from "zod";
import { bookings, getDb, restaurants } from "@tablebook/db";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";
import { isRestaurantPremium } from "@/lib/subscription-service";

type Context = { params: Promise<{ id: string }> };
const revenueInput = z.object({
  bookingId: z.string().uuid(),
  revenueCents: z.number().int().min(0).max(2_147_483_647)
});

async function analytics(request: Request, context: Context, write: boolean) {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    if (principal.user.role !== "restaurant_owner" || !principal.user.email_verified) {
      return mobileError(403, "FORBIDDEN");
    }
    const { id } = await context.params;
    if (!z.string().uuid().safeParse(id).success) return mobileError(404, "NOT_FOUND");
    const db = getDb();
    const [restaurant] = await db.select({ zone: restaurants.timeZone }).from(restaurants)
      .where(and(eq(restaurants.id, id), eq(restaurants.ownerId, principal.user.id)));
    if (!restaurant) return mobileError(404, "NOT_FOUND");
    if (!(await isRestaurantPremium(id))) return mobileError(403, "PREMIUM_REQUIRED");

    if (write) {
      const parsed = revenueInput.safeParse(await request.json().catch(() => null));
      if (!parsed.success) return mobileError(400, "INVALID_INPUT");
      const [saved] = await db.update(bookings).set({
        revenueCents: parsed.data.revenueCents, revenueReported: true, updatedAt: new Date()
      }).where(and(eq(bookings.id, parsed.data.bookingId), eq(bookings.restaurantId, id),
        eq(bookings.status, "completed"))).returning({ id: bookings.id });
      return saved ? mobileJSON({ ok: true }) : mobileError(404, "NOT_FOUND");
    }

    const days = Number(new URL(request.url).searchParams.get("days") ?? "30");
    if (![7, 30, 90].includes(days)) return mobileError(400, "INVALID_INPUT");
    const rows = await db.execute<{
      day: string; total: number; completed: number; cancelled: number;
      revenue: string | null; peak: number | null;
    }>(sql`
      WITH daily AS (
        SELECT b.date, count(*)::int AS total,
          count(*) FILTER (WHERE b.status = 'completed')::int AS completed,
          count(*) FILTER (WHERE b.status = 'cancelled')::int AS cancelled,
          sum(b.revenue_cents) FILTER (WHERE b.status = 'completed' AND b.revenue_reported) AS revenue
        FROM bookings b WHERE b.restaurant_id = ${id} AND b.date BETWEEN
          (now() AT TIME ZONE ${restaurant.zone})::date - (${days}::int - 1)
          AND (now() AT TIME ZONE ${restaurant.zone})::date
        GROUP BY b.date
      ), occupancy AS (
        SELECT b.date, date_trunc('minute', b.starts_at) AS slot, count(DISTINCT b.table_id) AS occupied,
          bool_and(coalesce(t.active, false)) AS known
        FROM bookings b JOIN daily d ON d.date = b.date
        LEFT JOIN restaurant_tables t ON t.restaurant_id = b.restaurant_id AND t.id = b.table_id
        WHERE b.restaurant_id = ${id} AND b.status IN ('confirmed', 'completed')
        GROUP BY b.date, slot
      ), peak AS (
        SELECT date, CASE WHEN bool_and(known) THEN max(occupied) END AS occupied FROM occupancy GROUP BY date
      )
      SELECT d.date::text AS day, d.total, d.completed, d.cancelled, d.revenue,
        (100 * p.occupied / nullif((SELECT count(*) FROM restaurant_tables WHERE restaurant_id = ${id} AND active), 0))::int AS peak
      FROM daily d LEFT JOIN peak p ON p.date = d.date ORDER BY d.date
    `);
    return mobileJSON(rows.map((row) => ({ ...row, revenue: row.revenue === null ? null : Number(row.revenue) })));
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export function GET(request: Request, context: Context) { return analytics(request, context, false); }
export function PUT(request: Request, context: Context) { return analytics(request, context, true); }
