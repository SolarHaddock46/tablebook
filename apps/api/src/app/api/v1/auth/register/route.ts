import { RegisterSchema } from "@tablebook/shared";
import { jsonError } from "@/lib/auth-helpers";
import { registerAccount } from "@/lib/accounts-service";
import { signAccessToken } from "@/lib/jwt";

export async function POST(request: Request) {
  try {
    const parsed = RegisterSchema.safeParse(await request.json());
    if (!parsed.success) {
      return Response.json({ error: parsed.error.flatten() }, { status: 400 });
    }

    const account = await registerAccount(parsed.data);
    if (!account) return Response.json({ error: "Email already registered" }, { status: 409 });
    const { user } = account;
    const accessToken = await signAccessToken(user);
    return Response.json({ user, accessToken }, { status: 201 });
  } catch (error) {
    return jsonError(error);
  }
}
