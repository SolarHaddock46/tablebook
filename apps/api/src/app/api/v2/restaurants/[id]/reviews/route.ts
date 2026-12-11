import { and, desc, eq, inArray, lt } from "drizzle-orm";
import { z } from "zod";
import { bookings, getDb, recalculateRestaurantRating, restaurants, reviews, users } from "@tablebook/db";
import { ReviewSchema } from "@tablebook/shared";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";

type Context = { params: Promise<{ id: string }> };

async function handle(request: Request, context: Context, action: "read" | "save" | "delete") {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    const { user } = principal;
    if (!user.email_verified) return mobileError(403, "FORBIDDEN");
    const { id } = await context.params;
    if (!z.string().uuid().safeParse(id).success) return mobileError(404, "NOT_FOUND");
    const db = getDb();
    const [restaurant] = await db.select({ id: restaurants.id }).from(restaurants)
      .where(and(eq(restaurants.id, id), user.role === "restaurant_owner"
        ? eq(restaurants.ownerId, user.id) : eq(restaurants.status, "active")));
    if (!restaurant) return mobileError(404, "NOT_FOUND");

    const scope = and(eq(reviews.restaurantId, id), eq(reviews.userId, user.id));
    const [visit] = user.role === "user" ? await db.select({ id: bookings.id }).from(bookings)
      .where(and(eq(bookings.restaurantId, id), eq(bookings.userId, user.id), lt(bookings.startsAt, new Date()),
        inArray(bookings.status, ["confirmed", "completed"]))).limit(1) : [];
    if (action !== "read") {
      if (user.role !== "user") return mobileError(403, "FORBIDDEN");
      await db.transaction(async (tx) => {
        await tx.select({ id: restaurants.id }).from(restaurants).where(eq(restaurants.id, id)).for("update");
        if (action === "delete") {
          await tx.delete(reviews).where(scope);
        } else {
          const parsed = ReviewSchema.safeParse(await request.json().catch(() => null));
          if (!parsed.success) throw new ReviewFailure(400, "INVALID_INPUT");
          const [existing] = await tx.select({ id: reviews.id }).from(reviews).where(scope);
          if (!visit && !existing) throw new ReviewFailure(403, "VISIT_REQUIRED");
          const changes = { rating: parsed.data.rating, body: parsed.data.body?.trim() || null };
          await tx.insert(reviews).values({ ...changes, restaurantId: id, userId: user.id })
            .onConflictDoUpdate({ target: [reviews.restaurantId, reviews.userId], set: changes });
        }
        await recalculateRestaurantRating(id, tx);
      });
    }
    const fields = { id: reviews.id, rating: reviews.rating, body: reviews.body, author: users.displayName };
    const [items, [own]] = await Promise.all([
      db.select(fields).from(reviews).leftJoin(users, eq(users.id, reviews.userId))
        .where(eq(reviews.restaurantId, id)).orderBy(desc(reviews.createdAt), desc(reviews.id)).limit(100),
      db.select(fields).from(reviews).leftJoin(users, eq(users.id, reviews.userId)).where(scope)
    ]);
    return mobileJSON({ items, own, canReview: Boolean(visit || own) });
  } catch (error) {
    if (error instanceof ReviewFailure) return mobileError(error.status, error.code);
    return mobileError(500, "INTERNAL_ERROR");
  }
}

class ReviewFailure extends Error {
  constructor(readonly status: number, readonly code: string) { super(code); }
}

export function GET(request: Request, context: Context) { return handle(request, context, "read"); }
export function PUT(request: Request, context: Context) { return handle(request, context, "save"); }
export function DELETE(request: Request, context: Context) { return handle(request, context, "delete"); }
