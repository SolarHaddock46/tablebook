import { ManualBookingSchema } from "@tablebook/shared";
import { requireOwner } from "@/lib/auth-helpers";
import { legacyCreate, legacyReservationError } from "@/lib/legacy-reservations";

export async function POST(request: Request) {
  try {
    const input = ManualBookingSchema.parse(await request.json());
    const actor = await requireOwner(request, input.restaurant_id);
    return await legacyCreate(request, actor, {
      restaurantId: input.restaurant_id, tableId: input.table_id,
      date: input.date, time: input.time, guests: input.guests, source: "direct",
      manual: { name: input.guest_name, phone: input.guest_phone, note: input.manual_note }
    });
  } catch (error) {
    return legacyReservationError(error);
  }
}
