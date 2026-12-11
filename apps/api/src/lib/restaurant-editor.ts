import { eq } from "drizzle-orm";
import { z } from "zod";
import { getDb, restaurants, restaurantSubscriptions, subscriptionPlans, type RestaurantRow } from "@tablebook/db";
import { SubscriptionConstants } from "@tablebook/shared";
import { MobileOwnerError } from "./mobile-owner";

const label = z.string().trim().min(1).max(150);
const tableInput = z.object({
  id: z.string().min(1).max(150),
  zoneRu: label,
  zoneEn: label,
  capacity: z.number().int().min(1).max(20)
});

export const restaurantEditorInput = z.object({
  nameRu: label, nameEn: label,
  cuisineRu: label, cuisineEn: label,
  districtRu: label, districtEn: label,
  priceLevel: z.number().int().min(1).max(4),
  latitude: z.number().min(-90).max(90),
  longitude: z.number().min(-180).max(180),
  timeZone: z.string().max(100).refine((value) => {
    try { new Intl.DateTimeFormat("en", { timeZone: value }); return true; }
    catch { return false; }
  }),
  available: z.boolean(),
  tables: z.array(tableInput).max(200).refine((tables) => new Set(tables.map(({ id }) => id)).size === tables.length)
});

export function editorView(row: RestaurantRow) {
  const legacyTables = z.array(z.object({
    id: z.string(), zone_ru: z.string(), zone_en: z.string(), capacity: z.number()
  })).safeParse(row.tables);
  return { id: row.id, editor: {
    nameRu: row.nameRu, nameEn: row.nameEn,
    cuisineRu: row.cuisineRu, cuisineEn: row.cuisineEn,
    districtRu: row.districtRu, districtEn: row.districtEn, priceLevel: row.priceLevel,
    latitude: Number(row.lat), longitude: Number(row.lng), timeZone: row.timeZone,
    available: row.status === "active" && row.hasAvailability,
    tables: legacyTables.success ? legacyTables.data.map((table) => ({
      id: table.id, zoneRu: table.zone_ru, zoneEn: table.zone_en, capacity: table.capacity
    })) : []
  } };
}

export async function saveRestaurant(ownerId: string, input: z.infer<typeof restaurantEditorInput>, existing?: RestaurantRow) {
  const { tables, latitude, longitude, available, ...fields } = input;
  if (available && !tables.length) throw new MobileOwnerError(400, "TABLE_REQUIRED");
  const values = {
    ...fields, lat: String(latitude), lng: String(longitude), hasAvailability: available,
    tables: tables.map(({ zoneRu, zoneEn, ...table }) => ({ ...table, zone_ru: zoneRu, zone_en: zoneEn }))
  };
  return getDb().transaction(async (tx) => {
    if (existing) {
      const [current] = await tx.select().from(restaurants).where(eq(restaurants.id, existing.id)).for("update");
      if (!current || current.ownerId !== ownerId) throw new MobileOwnerError(404, "NOT_FOUND");
      if (available && current.status === "suspended") throw new MobileOwnerError(403, "FORBIDDEN");
      // Existing reservations keep their original local time and time zone.
      const [updated] = await tx.update(restaurants).set({
        ...values, timeZone: current.timeZone, status: available ? "active" : current.status
      }).where(eq(restaurants.id, current.id)).returning();
      return editorView(updated);
    }

    const [trial] = await tx.select().from(subscriptionPlans).where(eq(subscriptionPlans.name, "trial"));
    if (!trial) throw new MobileOwnerError(503, "TRIAL_UNAVAILABLE");
    const [created] = await tx.insert(restaurants).values({
      ...values, ownerId, distanceKm: "1.0", status: available ? "active" : "draft"
    }).returning();
    await tx.insert(restaurantSubscriptions).values({
      restaurantId: created.id, planId: trial.id, status: "trial",
      expiresAt: new Date(Date.now() + SubscriptionConstants.TrialDurationDays * 86400_000)
    });
    return editorView(created);
  });
}
