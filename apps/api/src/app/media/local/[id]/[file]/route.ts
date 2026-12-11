import { photoContentType, readLocalPhoto } from "@/lib/storage";

export async function GET(_request: Request, context: { params: Promise<{ id: string; file: string }> }) {
  const { id, file } = await context.params;
  const photo = await readLocalPhoto(id + "/" + file);
  const type = photo && photoContentType(photo);
  if (!photo || !type) return new Response(null, { status: 404 });
  return new Response(new Uint8Array(photo), {
    headers: {
      "Content-Type": type,
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "public, max-age=300"
    }
  });
}
