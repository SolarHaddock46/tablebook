import { loadPremiumRestaurantIds } from "./subscription-service";
import { and, eq, sql } from "drizzle-orm";
import { getDb, restaurants, type RestaurantRow } from "@tablebook/db";
import type { AuthUser } from "@tablebook/shared";
import { freeTablesFor, type Visit } from "./booking-slots";
import { ReservationError } from "./reservation-errors";
import { listRestaurantPhotos, loadAvatarUrls } from "./restaurant-photos-service";

function card(row: RestaurantRow, available: boolean, coverUrl?: string) {
  return {
    id: row.id, nameRu: row.nameRu, nameEn: row.nameEn,
    cuisineRu: row.cuisineRu, cuisineEn: row.cuisineEn,
    districtRu: row.districtRu, districtEn: row.districtEn,
    priceLevel: row.priceLevel, rating: Number(row.rating),
    timeZone: row.timeZone, available, coverUrl: coverUrl ?? null
  };
}


export async function searchCatalog(user: AuthUser, query: Visit & {
  cuisine?: string; district?: string; price?: number; offset: number; limit: number; exclude?: string;
}) {
  const cuisines = query.cuisine === undefined ? user.preferred_cuisines ?? [] : [query.cuisine].filter(Boolean);
  const districts = query.district === undefined ? user.preferred_districts ?? [] : [query.district].filter(Boolean);
  const price = query.price ?? user.preferred_price_level;
  const matches = (values: string[], english: ReturnType<typeof sql>, russian: ReturnType<typeof sql>) =>
    values.length ? sql`EXISTS (SELECT 1 FROM (VALUES ${sql.join(values.map((value) => sql`(${value})`), sql`, `)}) f(value)
      WHERE strpos(lower(${english}), lower(f.value)) > 0 OR strpos(lower(${russian}), lower(f.value)) > 0)` : sql`true`;
  const db = getDb();
  const premium = query.exclude ? [...await loadPremiumRestaurantIds()] : [];
  const results = await db.execute<{
    id: string; available: boolean; cuisine: boolean; district: boolean; price: boolean;
  }>(sql`
    WITH candidates AS (
      SELECT r.id, r.rating, EXISTS (${freeTablesFor(query)}) AS available,
        ${matches(cuisines, sql`r.cuisine_en`, sql`r.cuisine_ru`)} AS cuisine,
        ${matches(districts, sql`r.district_en`, sql`r.district_ru`)} AS district,
        ${price ? sql`r.price_level = ${price}` : sql`true`} AS price
      FROM restaurants r WHERE r.status = 'active'
        ${query.exclude ? sql`AND r.id <> ${query.exclude}::uuid` : sql``}
    ), scored AS (
      SELECT *, ((NOT cuisine)::int + (NOT district)::int + (NOT price)::int) AS misses
      FROM candidates WHERE available
    )
    SELECT id, available, cuisine, district, price FROM scored
    WHERE misses = (SELECT min(misses) FROM scored)
    ORDER BY ${premium.length ? sql`(id IN (${sql.join(premium.map((id) => sql`${id}::uuid`), sql`, `)})) DESC,` : sql``}
      rating DESC, id LIMIT ${query.limit + 1} OFFSET ${query.offset}
  `);
  const page = results.slice(0, query.limit);
  if (!page.length) return { items: [], nextOffset: null };
  const ids = page.map(({ id }) => id);
  const [rows, covers] = await Promise.all([
    db.select().from(restaurants).where(sql`${restaurants.id} IN (${sql.join(ids.map((id) => sql`${id}::uuid`), sql`, `)})`),
    loadAvatarUrls(ids)
  ]);
  const byId = new Map(rows.map((row) => [row.id, row]));
  return {
    items: page.flatMap((hit) => {
      const row = byId.get(hit.id);
      if (!row) return [];
      const relaxed = (["cuisine", "district", "price"] as const).filter((field) => !hit[field]);
      return [{ ...card(row, hit.available, covers.get(row.id)), relaxed }];
    }),
    nextOffset: results.length > query.limit ? query.offset + query.limit : null
  };
}

export async function restaurantDetails(id: string) {
  const [row] = await getDb().select().from(restaurants)
    .where(and(eq(restaurants.id, id), eq(restaurants.status, "active")));
  if (!row) throw new ReservationError(404, "NOT_FOUND");
  const photos = await listRestaurantPhotos(id);
  return { ...card(row, row.hasAvailability, photos.find((photo) => photo.is_avatar)?.url), photos: photos.map(({ url }) => url) };
}

export async function availability(id: string, slot: Visit) {
  const [row] = await getDb().select({ timeZone: restaurants.timeZone }).from(restaurants)
    .where(and(eq(restaurants.id, id), eq(restaurants.status, "active")));
  if (!row) throw new ReservationError(404, "NOT_FOUND");
  const options = await getDb().execute<{
    id: string; zoneRu: string; zoneEn: string; capacity: number;
  }>(sql`SELECT options.* FROM restaurants r CROSS JOIN LATERAL (${freeTablesFor(slot)}) options
    WHERE r.id = ${id}::uuid`);
  return { timeZone: row.timeZone, tables: [...options] };
}
