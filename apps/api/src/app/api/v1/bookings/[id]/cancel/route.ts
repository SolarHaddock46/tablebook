import { requireAuth } from "@/lib/auth-helpers";
import { legacyChange, legacyReservationError } from "@/lib/legacy-reservations";

export async function PATCH(request: Request, { params }: { params: Promise<{ id: string }> }) {
  try {
    const actor = await requireAuth(request);
    const { id } = await params;
    return await legacyChange(actor, id, "cancel");
  } catch (error) {
    return legacyReservationError(error);
  }
}
