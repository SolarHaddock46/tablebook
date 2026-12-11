import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { bookings, getDb } from "@tablebook/db";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { MobileOwnerError, requireMobileRestaurant } from "@/lib/mobile-owner";
import { enqueueReviewReminder } from "@/lib/review-reminders-service";

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const { id } = await context.params;
    await requireMobileRestaurant(request, id);
    const input = z.object({ bookingId: z.string().uuid() }).safeParse(await request.json().catch(() => null));
    if (!input.success) return mobileError(400, "INVALID_INPUT");
    const [booking] = await getDb().select().from(bookings).where(and(
      eq(bookings.id, input.data.bookingId), eq(bookings.restaurantId, id)
    ));
    if (!booking) return mobileError(404, "NOT_FOUND");
    if (!(await enqueueReviewReminder(booking))) return mobileError(409, "REMINDER_UNAVAILABLE");
    return mobileJSON({ ok: true });
  } catch (error) {
    if (error instanceof MobileOwnerError) return mobileError(error.status, error.code);
    return mobileError(500, "INTERNAL_ERROR");
  }
}
