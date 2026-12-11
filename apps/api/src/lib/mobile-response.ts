import { randomUUID } from "node:crypto";

export function mobileError(status: number, code: string, fieldErrors?: Record<string, string[]>) {
  return Response.json({ code, requestId: randomUUID(), ...(fieldErrors ? { fieldErrors } : {}) }, {
    status,
    headers: { "Cache-Control": "no-store" }
  });
}

export function mobileJSON(data: unknown, status = 200) {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}
