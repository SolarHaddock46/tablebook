import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { getDb, restaurantBlacklist, restaurants } from "@tablebook/db";
import { BlacklistEntrySchema } from "@tablebook/shared";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";
import { addBlacklistEntry, isRestaurantPremium, listBlacklist, normalizePhone } from "@/lib/subscription-service";

type Context = { params: Promise<{ id: string }> };

async function blacklist(request: Request, context: Context, action: "list" | "add" | "remove") {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    if (principal.user.role !== "restaurant_owner" || !principal.user.email_verified) {
      return mobileError(403, "FORBIDDEN");
    }
    const { id } = await context.params;
    if (!z.string().uuid().safeParse(id).success) return mobileError(404, "NOT_FOUND");
    const db = getDb();
    const [owned] = await db.select({ id: restaurants.id }).from(restaurants)
      .where(and(eq(restaurants.id, id), eq(restaurants.ownerId, principal.user.id)));
    if (!owned) return mobileError(404, "NOT_FOUND");
    if (!(await isRestaurantPremium(id))) return mobileError(403, "PREMIUM_REQUIRED");

    if (action === "add") {
      const parsed = BlacklistEntrySchema.safeParse(await request.json().catch(() => null));
      if (!parsed.success || !normalizePhone(parsed.data.guest_phone)) return mobileError(400, "INVALID_INPUT");
      await addBlacklistEntry(id, parsed.data);
    } else if (action === "remove") {
      const entry = new URL(request.url).searchParams.get("entry");
      if (!z.string().uuid().safeParse(entry).success || !entry) return mobileError(400, "INVALID_INPUT");
      await db.delete(restaurantBlacklist)
        .where(and(eq(restaurantBlacklist.restaurantId, id), eq(restaurantBlacklist.id, entry)));
    }

    return mobileJSON(await listBlacklist(id));
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export function GET(request: Request, context: Context) {
  return blacklist(request, context, "list");
}
export function POST(request: Request, context: Context) {
  return blacklist(request, context, "add");
}
export function DELETE(request: Request, context: Context) {
  return blacklist(request, context, "remove");
}
