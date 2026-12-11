export class ReservationError extends Error {
  constructor(readonly status: number, readonly code: string) { super(code); }
}

export function unavailable(): never {
  throw new ReservationError(409, "SLOT_TAKEN");
}
