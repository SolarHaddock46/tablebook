import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { MobileOwnerError, requireMobileOwner } from "@/lib/mobile-owner";
import { restaurantEditorInput, saveRestaurant } from "@/lib/restaurant-editor";

export async function POST(request: Request) {
  try {
    const owner = await requireMobileOwner(request);
    const parsed = restaurantEditorInput.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return mobileError(400, "INVALID_INPUT");
    return mobileJSON(await saveRestaurant(owner, parsed.data), 201);
  } catch (error) {
    if (error instanceof MobileOwnerError) return mobileError(error.status, error.code);
    return mobileError(500, "INTERNAL_ERROR");
  }
}
