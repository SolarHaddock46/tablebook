import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { MobileOwnerError, requireMobileRestaurant } from "@/lib/mobile-owner";
import { editorView, restaurantEditorInput, saveRestaurant } from "@/lib/restaurant-editor";

type Context = { params: Promise<{ id: string }> };

async function editor(request: Request, context: Context, write: boolean) {
  try {
    const { id } = await context.params;
    const restaurant = await requireMobileRestaurant(request, id);
    if (!write) return mobileJSON(editorView(restaurant));
    const parsed = restaurantEditorInput.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return mobileError(400, "INVALID_INPUT");
    return mobileJSON(await saveRestaurant(restaurant.ownerId!, parsed.data, restaurant));
  } catch (error) {
    if (error instanceof MobileOwnerError) return mobileError(error.status, error.code);
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export function GET(request: Request, context: Context) { return editor(request, context, false); }
export function PUT(request: Request, context: Context) { return editor(request, context, true); }
