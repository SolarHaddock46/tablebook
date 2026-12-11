import { eq } from "drizzle-orm";
import { bookings, getDb } from "@tablebook/db";
import { getReviewReminderOpenUrl } from "@/lib/review-reminder-links";
import { verifyReviewReminderToken } from "@/lib/review-reminder-token";

type Props = {
  params: Promise<{ token: string }>;
};

export async function GET(request: Request, { params }: Props) {
  try {
    const { token } = await params;
    const payload = await verifyReviewReminderToken(token);
    if (!payload) {
      return new Response("Invalid or expired link", { status: 400 });
    }

    const db = getDb();
    const [row] = await db
      .select({
        restaurantId: bookings.restaurantId,
        userId: bookings.userId
      })
      .from(bookings)
      .where(eq(bookings.id, payload.bookingId))
      .limit(1);

    if (!row || row.restaurantId !== payload.restaurantId || row.userId !== payload.userId) {
      return new Response("Invalid or expired link", { status: 400 });
    }

    return new Response(null, {
      status: 303,
      headers: {
        Location: getReviewReminderOpenUrl(token, request),
        "Referrer-Policy": "no-referrer",
        "Cache-Control": "no-store"
      }
    });
  } catch {
    return new Response("Internal server error", { status: 500 });
  }
}
