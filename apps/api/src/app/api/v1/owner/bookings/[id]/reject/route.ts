import { RejectBookingSchema } from "@tablebook/shared";
import { requireAuth } from "@/lib/auth-helpers";
import { legacyChange, legacyReservationError } from "@/lib/legacy-reservations";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  try {
    const actor = await requireAuth(request);
    const { id } = await params;
    const input = RejectBookingSchema.parse(await request.json().catch(() => ({})));
    return await legacyChange(actor, id, "reject", input.reason);
  } catch (error) {
    return legacyReservationError(error);
  }
}
