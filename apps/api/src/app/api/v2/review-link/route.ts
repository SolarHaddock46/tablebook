import { and, eq, inArray, lt } from "drizzle-orm";
import { bookings, getDb } from "@tablebook/db";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";
import { verifyReviewReminderToken } from "@/lib/review-reminder-token";

export async function POST(request: Request) {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    const body = await request.json().catch(() => null);
    const token = typeof body?.token === "string" && body.token.length <= 2048 ? body.token : "";
    const link = token && await verifyReviewReminderToken(token);
    if (!link) return mobileError(400, "INVALID_TOKEN");
    if (principal.user.id !== link.userId || principal.user.role !== "user") {
      return mobileError(403, "WRONG_ACCOUNT");
    }
    const [booking] = await getDb().select({ restaurantId: bookings.restaurantId }).from(bookings).where(and(
      eq(bookings.id, link.bookingId), eq(bookings.restaurantId, link.restaurantId), eq(bookings.userId, link.userId),
      inArray(bookings.status, ["confirmed", "completed"]), lt(bookings.startsAt, new Date())
    ));
    return booking ? mobileJSON(booking) : mobileError(400, "INVALID_TOKEN");
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}
