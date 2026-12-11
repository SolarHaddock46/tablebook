import { UpdateMeSchema } from "@tablebook/shared";
import { updateProfile } from "@/lib/profile-service";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { getMobilePrincipal } from "@/lib/mobile-session";

export async function GET(request: Request) {
  try {
    const principal = await getMobilePrincipal(request);
    return principal ? mobileJSON(principal.user) : mobileError(401, "UNAUTHORIZED");
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}

export async function PUT(request: Request) {
  try {
    const principal = await getMobilePrincipal(request);
    if (!principal) return mobileError(401, "UNAUTHORIZED");
    const parsed = UpdateMeSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success || !parsed.data.locale || !parsed.data.preferred_cuisines || !parsed.data.preferred_districts) {
      return mobileError(400, "INVALID_INPUT");
    }
    const { full_name = null, phone = null, preferred_price_level = null, ...settings } = parsed.data;
    return mobileJSON(await updateProfile(principal.user.id, {
      ...settings, full_name, phone, preferred_price_level
    }));
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}
