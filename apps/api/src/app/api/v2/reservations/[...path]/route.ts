import { z } from "zod";
import { getMobilePrincipal } from "@/lib/mobile-session";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { visit, visitDate } from "@/lib/booking-slots";
import { availability, restaurantDetails, searchCatalog } from "@/lib/catalog-service";
import { ReservationError } from "@/lib/reservation-errors";
import {
  changeReservation, createReservation, ownedRestaurants, pendingReservations, readReservations
} from "@/lib/reservations-service";

type Context = { params: Promise<{ path: string[] }> };
const idSchema = z.string().uuid();
const page = z.object({
  offset: z.coerce.number().int().min(0).max(100_000).default(0),
  limit: z.coerce.number().int().min(1).max(50).default(20)
});
const searchQuery = visit.merge(page).extend({
  cuisine: z.string().trim().max(80).optional(),
  district: z.string().trim().max(80).optional(),
  price: z.coerce.number().int().min(0).max(4).optional(),
  exclude: idSchema.optional()
});
const bookingQuery = page.extend({
  restaurantId: idSchema.optional(), date: visitDate.optional(),
  filter: z.enum(["all", "confirmed", "pending"]).optional(),
  period: z.enum(["upcoming", "past"]).optional()
});
const creation = visit.extend({
  restaurantId: idSchema, tableId: z.string().trim().min(1).max(200),
  source: z.enum(["direct", "ai-alternative", "quick-book"]).default("direct"),
  manual: z.object({
    name: z.string().trim().min(1).max(120),
    phone: z.string().trim().max(32).refine((value) => value.replace(/\D/g, "").length >= 5),
    note: z.string().trim().max(500).optional()
  }).optional()
});
const mutation = z.discriminatedUnion("action", [
  z.object({ action: z.literal("confirm") }),
  z.object({ action: z.literal("reject"), reason: z.string().trim().min(1).max(500) }),
  z.object({ action: z.literal("cancel") }),
  z.object({ action: z.literal("complete") })
]);
const commandKey = z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/);

function failure(error: unknown) {
  if (error instanceof ReservationError) return mobileError(error.status, error.code);
  if (error instanceof z.ZodError) {
    const fields = Object.fromEntries(Object.entries(error.flatten().fieldErrors)
      .filter((entry): entry is [string, string[]] => entry[1] !== undefined));
    return mobileError(400, "INVALID_INPUT", fields);
  }
  if (error instanceof SyntaxError) return mobileError(400, "INVALID_INPUT");
  console.error("[reservations] request failed", error instanceof Error ? error.name : "Unknown");
  return mobileError(500, "INTERNAL_ERROR");
}

async function principal(request: Request) {
  const session = await getMobilePrincipal(request);
  if (!session) throw new ReservationError(401, "UNAUTHORIZED");
  if (!session.user.email_verified || session.user.role === "admin") throw new ReservationError(403, "FORBIDDEN");
  return session.user;
}

export async function GET(request: Request, { params }: Context) {
  try {
    const actor = await principal(request);
    const [scope, id, operation, extra] = (await params).path;
    if (extra) return mobileError(404, "NOT_FOUND");
    const query = Object.fromEntries(new URL(request.url).searchParams);
    if (scope === "catalog") {
      if (!id) return mobileJSON(await searchCatalog(actor, searchQuery.parse(query)));
      const restaurant = idSchema.parse(id);
      if (operation === "availability") return mobileJSON(await availability(restaurant, visit.parse(query)));
      if (!operation) return mobileJSON(await restaurantDetails(restaurant));
    }
    if (scope === "owner" && id === "restaurants" && !operation) return mobileJSON(await ownedRestaurants(actor));
    if (scope === "owner" && id && operation === "pending") {
      return mobileJSON({ count: await pendingReservations(actor, idSchema.parse(id)) });
    }
    if (scope === "bookings" && !operation) {
      if (id) return mobileJSON((await readReservations(actor, { id: idSchema.parse(id), offset: 0, limit: 1 })).items[0]);
      const input = bookingQuery.parse(query);
      return mobileJSON(await readReservations(actor, { ...input, past: input.period === "past" }));
    }
    return mobileError(404, "NOT_FOUND");
  } catch (error) {
    return failure(error);
  }
}

export async function POST(request: Request, { params }: Context) {
  try {
    const actor = await principal(request);
    const [scope, id, operation] = (await params).path;
    if (scope !== "bookings" || operation) return mobileError(404, "NOT_FOUND");
    if (!id) {
      const key = commandKey.parse(request.headers.get("Idempotency-Key"));
      return mobileJSON(await createReservation(actor, creation.parse(await request.json()), key), 201);
    }
    const input = mutation.parse(await request.json());
    return mobileJSON(await changeReservation(actor, idSchema.parse(id), input.action, input.action === "reject" ? input.reason : undefined));
  } catch (error) {
    return failure(error);
  }
}
