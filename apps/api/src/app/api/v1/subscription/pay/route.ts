export async function POST() {
  return Response.json({ error: "Payments are disabled", code: "PAYMENTS_DISABLED" }, { status: 410 });
}
