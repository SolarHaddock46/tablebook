import { authenticateAccount } from "@/lib/accounts-service";
import { LoginSchema } from "@tablebook/shared";
import { jsonError } from "@/lib/auth-helpers";
import { signAccessToken } from "@/lib/jwt";

export async function POST(request: Request) {
  try {
    const parsed = LoginSchema.safeParse(await request.json());
    if (!parsed.success) {
      return Response.json({ error: parsed.error.flatten() }, { status: 400 });
    }

    const account = await authenticateAccount(parsed.data.email, parsed.data.password);
    if (!account) return Response.json({ error: "Invalid credentials" }, { status: 401 });
    const { user } = account;
    const accessToken = await signAccessToken(user);
    return Response.json({ user, accessToken, email_verified: user.email_verified });
  } catch (error) {
    return jsonError(error);
  }
}
