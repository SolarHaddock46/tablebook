import { z } from "zod";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { MobileOwnerError, requireMobileRestaurant } from "@/lib/mobile-owner";
import {
  deleteRestaurantPhoto, listRestaurantPhotos, PhotoError, registerRestaurantPhoto,
  reorderRestaurantPhotos, setRestaurantPhotoAvatar
} from "@/lib/restaurant-photos-service";
import { deleteStorageObject, readPhotoUpload, savePhotoUpload } from "@/lib/storage";

type Context = { params: Promise<{ id: string }> };
const actionInput = z.discriminatedUnion("action", [
  z.object({ action: z.literal("cover"), photoId: z.string().uuid() }),
  z.object({ action: z.literal("delete"), photoId: z.string().uuid() }),
  z.object({ action: z.literal("order"), photoIds: z.array(z.string().uuid()).max(200) })
]);

async function photos(request: Request, context: Context, action: "list" | "upload" | "edit") {
  try {
    const { id } = await context.params;
    await requireMobileRestaurant(request, id);
    if (action === "upload") {
      const file = await readPhotoUpload(request);
      if (file.status !== 200) return mobileError(file.status, file.status === 413 ? "PHOTO_TOO_LARGE" : "INVALID_PHOTO");
      const saved = await savePhotoUpload(id, file.type, file.bytes, request);
      try {
        await registerRestaurantPhoto(id, { url: saved.public_url, storage_key: saved.storage_key });
      } catch (error) {
        await deleteStorageObject(saved.storage_key);
        throw error;
      }
    } else if (action === "edit") {
      const input = actionInput.safeParse(await request.json().catch(() => null));
      if (!input.success) return mobileError(400, "INVALID_INPUT");
      switch (input.data.action) {
        case "cover": await setRestaurantPhotoAvatar(id, input.data.photoId); break;
        case "delete": await deleteRestaurantPhoto(id, input.data.photoId); break;
        case "order": await reorderRestaurantPhotos(id, input.data.photoIds); break;
      }
    }
    const items = await listRestaurantPhotos(id);
    return mobileJSON(items.map((item) => ({ id: item.id, url: item.url, cover: item.is_avatar })));
  } catch (error) {
    if (error instanceof MobileOwnerError) return mobileError(error.status, error.code);
    if (error instanceof PhotoError) return mobileError(error.status, "INVALID_PHOTO_COMMAND");
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export function GET(request: Request, context: Context) { return photos(request, context, "list"); }
export function POST(request: Request, context: Context) { return photos(request, context, "upload"); }
export function PUT(request: Request, context: Context) { return photos(request, context, "edit"); }
