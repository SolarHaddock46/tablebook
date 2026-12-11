import { eq } from "drizzle-orm";
import { getDb, mapAuthUser, users } from "@tablebook/db";
import { UpdateMeSchema } from "@tablebook/shared";
import type { z } from "zod";

export async function updateProfile(userId: string, data: z.output<typeof UpdateMeSchema>) {
  if (!Object.keys(data).length) {
    const [row] = await getDb().select().from(users).where(eq(users.id, userId));
    return mapAuthUser(row);
  }
  const db = getDb();
  const updates: Partial<{
    displayName: string | null;
    fullName: string | null;
    phone: string | null;
    locale: string;
    preferredCuisines: string[] | null;
    preferredDistricts: string[] | null;
    preferredPriceLevel: number | null;
  }> = {};
  if (data.display_name !== undefined) {
    updates.displayName = data.display_name;
  }
  if (data.full_name !== undefined) {
    updates.fullName = data.full_name;
  }
  if (data.phone !== undefined) {
    updates.phone = data.phone;
  }
  if (data.locale !== undefined) {
    updates.locale = data.locale;
  }
  if (data.preferred_cuisines !== undefined) {
    updates.preferredCuisines = data.preferred_cuisines;
  }
  if (data.preferred_districts !== undefined) {
    updates.preferredDistricts = data.preferred_districts;
  }
  if (data.preferred_price_level !== undefined) {
    updates.preferredPriceLevel = data.preferred_price_level;
  }

  const [row] = await db
    .update(users)
    .set(updates)
    .where(eq(users.id, userId))
    .returning();

  return mapAuthUser(row);
}
