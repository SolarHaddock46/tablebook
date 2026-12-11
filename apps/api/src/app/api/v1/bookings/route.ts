import { BookingSchema } from "@tablebook/shared";
import { requireAuth } from "@/lib/auth-helpers";
import { legacyCreate, legacyReservationError } from "@/lib/legacy-reservations";

export async function POST(request: Request) {
  try {
    const actor = await requireAuth(request);
    const input = BookingSchema.parse(await request.json());
    return await legacyCreate(request, actor, {
      restaurantId: input.restaurant_id, tableId: input.table_id,
      date: input.date, time: input.time, guests: input.guests,
      source: input.source, revenueCents: input.revenue_cents
    });
  } catch (error) {
    return legacyReservationError(error);
  }
}
