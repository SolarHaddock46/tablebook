import { randomUUID } from "node:crypto";
import { eq } from "drizzle-orm";
import { bookings, getDb, mapBooking, mapRestaurant, restaurants } from "@tablebook/db";
import type { AuthUser } from "@tablebook/shared";
import { ZodError } from "zod";
import { jsonError } from "./auth-helpers";
import { visit } from "./booking-slots";
import { ReservationError } from "./reservation-errors";
import { changeReservation, createReservation, type ReservationAction, type ReservationInput } from "./reservations-service";

export async function legacyCreate(
  request: Request, actor: AuthUser, input: Omit<ReservationInput, "date" | "time" | "guests"> & {
    date: string; time: string; guests: number;
  }
) {
  const key = request.headers.get("Idempotency-Key") ?? randomUUID();
  if (!/^[A-Za-z0-9._:-]{1,128}$/.test(key)) throw new ReservationError(400, "INVALID_INPUT");
  const slot = visit.parse({ ...input, time: input.time.slice(0, 5) });
  const result = await createReservation(actor, { ...input, ...slot }, key);
  const { booking, restaurant } = await legacyBooking(result.id);
  return Response.json(input.manual ? { booking } : { booking, restaurant }, { status: 201 });
}

export async function legacyChange(actor: AuthUser, id: string, action: ReservationAction, reason?: string) {
  const result = await changeReservation(actor, id, action, reason);
  const { booking } = await legacyBooking(result.id);
  return Response.json({ booking });
}

async function legacyBooking(id: string) {
  const [record] = await getDb().select({ booking: bookings, restaurant: restaurants }).from(bookings)
    .innerJoin(restaurants, eq(restaurants.id, bookings.restaurantId)).where(eq(bookings.id, id));
  if (!record) throw new ReservationError(404, "NOT_FOUND");
  return { booking: mapBooking(record.booking), restaurant: mapRestaurant(record.restaurant) };
}

export function legacyReservationError(error: unknown) {
  if (error instanceof ZodError) return Response.json({ error: error.flatten() }, { status: 400 });
  if (error instanceof ReservationError) {
    switch (error.code) {
      case "SLOT_TAKEN": return Response.json({ error: "Slot unavailable" }, { status: 409 });
      case "INVALID_STATUS": return Response.json({ error: "Booking state does not allow this action" }, { status: 400 });
    }
  }
  return jsonError(error);
}
