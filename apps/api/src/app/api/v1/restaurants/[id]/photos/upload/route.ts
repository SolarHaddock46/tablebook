import { jsonError, requireOwner } from "@/lib/auth-helpers";
import { PhotoError, registerRestaurantPhoto } from "@/lib/restaurant-photos-service";
import { deleteStorageObject, isS3Configured, maxPhotoBytes, photoContentType, saveLocalUpload } from "@/lib/storage";

type Props = {
  params: Promise<{ id: string }>;
};

export async function POST(request: Request, { params }: Props) {
  try {
    const { id } = await params;
    await requireOwner(request, id);

    if (isS3Configured()) {
      return Response.json(
        { error: "Use presigned upload when S3 is configured", code: "USE_PRESIGN" },
        { status: 400 }
      );
    }

    const formData = await request.formData();
    const file = formData.get("file");
    if (!(file instanceof File)) {
      return Response.json({ error: "Missing file" }, { status: 400 });
    }

    if (file.size > maxPhotoBytes) return Response.json({ error: "Photo is too large" }, { status: 413 });
    const buffer = Buffer.from(await file.arrayBuffer());
    const contentType = photoContentType(buffer);
    if (!contentType || (file.type && file.type !== contentType)) {
      return Response.json({ error: "Unsupported photo" }, { status: 415 });
    }
    const saved = await saveLocalUpload(id, contentType, buffer, request);
    try {
      const photo = await registerRestaurantPhoto(id, {
        url: saved.public_url,
        storage_key: saved.storage_key
      });
      return Response.json({ photo }, { status: 201 });
    } catch (error) {
      await deleteStorageObject(saved.storage_key);
      throw error;
    }
  } catch (error) {
    if (error instanceof PhotoError) {
      return Response.json({ error: error.message }, { status: error.status });
    }
    return jsonError(error);
  }
}
