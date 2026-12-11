import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { getDb, restaurants } from "@tablebook/db";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";
import { isRestaurantPremium, premiumDemoEnabled } from "@/lib/subscription-service";

type Context = { params: Promise<{ id: string }> };
const input = z.object({ enabled: z.boolean() }).strict();

async function premium(request: Request, context: Context, update: boolean) {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    if (principal.user.role !== "restaurant_owner" || !principal.user.email_verified) {
      return mobileError(403, "FORBIDDEN");
    }
    const { id } = await context.params;
    if (!z.string().uuid().safeParse(id).success) return mobileError(404, "NOT_FOUND");
    const db = getDb();
    const scope = and(eq(restaurants.id, id), eq(restaurants.ownerId, principal.user.id));
    const [existing] = await db.select({ demo: restaurants.premiumDemo }).from(restaurants).where(scope);
    if (!existing) return mobileError(404, "NOT_FOUND");
    let demo = existing.demo;
    if (update) {
      const parsed = input.safeParse(await request.json().catch(() => null));
      if (!parsed.success) return mobileError(400, "INVALID_INPUT");
      demo = parsed.data.enabled;
      if (demo && !premiumDemoEnabled()) return mobileError(403, "DEMO_DISABLED");
      const [saved] = await db.update(restaurants).set({ premiumDemo: demo }).where(scope)
        .returning({ id: restaurants.id });
      if (!saved) return mobileError(404, "NOT_FOUND");
    }
    return mobileJSON({ demo: demo && premiumDemoEnabled(), demoAvailable: premiumDemoEnabled(),
      premium: await isRestaurantPremium(id) });
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export function GET(request: Request, context: Context) {
  return premium(request, context, false);
}

export function PUT(request: Request, context: Context) {
  return premium(request, context, true);
}
