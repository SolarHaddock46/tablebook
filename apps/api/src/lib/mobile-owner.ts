import { and, eq } from "drizzle-orm";
import { z } from "zod";
import { getDb, restaurants } from "@tablebook/db";
import { getMobilePrincipal } from "@/lib/mobile-session";

export class MobileOwnerError extends Error {
  constructor(readonly status: number, readonly code: string) { super(code); }
}

export async function requireMobileOwner(request: Request) {
  const principal = await getMobilePrincipal(request);
  if (!principal) throw new MobileOwnerError(401, "UNAUTHORIZED");
  if (principal.user.role !== "restaurant_owner" || !principal.user.email_verified) {
    throw new MobileOwnerError(403, "FORBIDDEN");
  }
  return principal.user.id;
}

export async function requireMobileRestaurant(request: Request, id: string) {
  const ownerId = await requireMobileOwner(request);
  if (!z.string().uuid().safeParse(id).success) throw new MobileOwnerError(404, "NOT_FOUND");
  const [row] = await getDb().select().from(restaurants)
    .where(and(eq(restaurants.id, id), eq(restaurants.ownerId, ownerId)));
  if (!row) throw new MobileOwnerError(404, "NOT_FOUND");
  return row;
}
