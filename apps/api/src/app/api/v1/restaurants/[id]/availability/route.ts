import { z } from "zod";
import { jsonError } from "@/lib/auth-helpers";
import { visit } from "@/lib/booking-slots";
import { availability } from "@/lib/catalog-service";

type Props = { params: Promise<{ id: string }> };

export async function GET(request: Request, { params }: Props) {
  try {
    const { id } = await params;
    const { searchParams } = new URL(request.url);
    const date = searchParams.get("date") ?? new Date().toISOString().slice(0, 10);
    const time = searchParams.get("time") ?? "19:00";
    const parsed = visit.safeParse({ date, time: time.slice(0, 5), guests: searchParams.get("guests") ?? "2" });
    if (!z.string().uuid().safeParse(id).success || !parsed.success) {
      return Response.json({ error: "Invalid visit" }, { status: 400 });
    }
    const result = await availability(id, parsed.data);
    const tables = result.tables.map(({ id, capacity, zoneRu, zoneEn }) => ({
      id, capacity, zone_ru: zoneRu, zone_en: zoneEn
    }));
    return Response.json({ tables, date, time, guests: parsed.data.guests });
  } catch (error) {
    return jsonError(error);
  }
}
