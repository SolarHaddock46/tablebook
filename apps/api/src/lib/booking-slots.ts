import { sql } from "drizzle-orm";
import { z } from "zod";

export const visitDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine((value) => {
  const date = new Date(value + "T00:00:00Z");
  return value >= "1900-01-01" && Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
});
export const visitTime = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
export const visit = z.object({
  date: visitDate, time: visitTime, guests: z.coerce.number().int().min(1).max(20)
});
export type Visit = z.infer<typeof visit>;

export function wallTime(date: string, time: string) {
  return sql`(${date}::date + ${time}::time)`;
}

export function startInstant(date: string, time: string, zone: string | ReturnType<typeof sql>) {
  return sql`(${wallTime(date, time)} AT TIME ZONE ${zone})`;
}

export function bookingMinute(date: Date) {
  return new Date(Math.floor(date.getTime() / 60_000) * 60_000);
}

export function sameBookingMinute(column: ReturnType<typeof sql>, start: ReturnType<typeof sql>) {
  return sql`${column} >= ${start} AND ${column} < ${start} + interval '1 minute'`;
}

export function cancellationFor(status: string, startsAt: Date, now = new Date()) {
  const deadline = new Date(bookingMinute(startsAt).getTime() - 4 * 3600_000);
  return { deadline, allowed: status === "pending" || (status === "confirmed" && now < deadline) };
}

export function freeTablesFor({ date, time, guests }: Visit) {
  const instant = startInstant(date, time, sql`r.time_zone`);
  return sql`
    SELECT t.id, t.zone_ru AS "zoneRu", t.zone_en AS "zoneEn", t.capacity
    FROM restaurant_tables t
    WHERE t.restaurant_id = r.id AND t.active AND t.capacity >= ${guests}
      AND r.status = 'active' AND r.has_availability AND ${instant} > now()
      AND (${instant} AT TIME ZONE r.time_zone) = ${wallTime(date, time)}
      AND NOT EXISTS (
        SELECT 1 FROM bookings b WHERE b.restaurant_id = r.id
          AND b.table_id = t.id AND b.status = 'confirmed' AND ${sameBookingMinute(sql`b.starts_at`, instant)}
      )
    ORDER BY t.capacity, t.id`;
}
