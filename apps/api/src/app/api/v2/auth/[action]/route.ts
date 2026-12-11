import { eq } from "drizzle-orm";
import { z } from "zod";
import { getDb, users } from "@tablebook/db";
import { ForgotPasswordSchema, LoginSchema, RegisterSchema, ResetPasswordSchema } from "@tablebook/shared";
import { authenticateAccount, registerAccount } from "@/lib/accounts-service";
import { POST as forgotPassword } from "@/app/api/v1/auth/forgot-password/route";
import { POST as resetPassword } from "@/app/api/v1/auth/reset-password/route";
import { issueEmailVerification, verifyEmailToken } from "@/lib/email-verification";
import { mobileError, mobileJSON } from "@/lib/mobile-response";
import { allowAuthAttempt, createMobileSession, getMobilePrincipal, revokeMobileSession, rotateMobileSession } from "@/lib/mobile-session";

const tokenSchema = z.object({ token: z.string().min(1).max(2048) });

export async function POST(request: Request, context: { params: Promise<{ action: string }> }) {
  const { action } = await context.params;
  try {
    if (action === "resend-verification") {
      const principal = await getMobilePrincipal(request);
      if (!principal) return mobileError(401, "UNAUTHORIZED");
      if (principal.user.email_verified) return mobileJSON({ ok: true });
      if (!(await allowAuthAttempt(action, principal.user.id, 3, 15))) {
        return mobileError(429, "RATE_LIMITED");
      }
      const [row] = await getDb().select().from(users).where(eq(users.id, principal.user.id));
      if (!row) return mobileError(401, "UNAUTHORIZED");
      await issueEmailVerification(row);
      return mobileJSON({ ok: true });
    }

    const body = await request.clone().json().catch(() => null);
    switch (action) {
      case "login": {
        const input = LoginSchema.safeParse(body);
        if (!input.success) return mobileError(400, "INVALID_INPUT", input.error.flatten().fieldErrors);
        const email = input.data.email.toLowerCase();
        if (!(await allowAuthAttempt(action, email, 10, 15))) return mobileError(429, "RATE_LIMITED");
        const account = await authenticateAccount(email, input.data.password);
        if (!account) return mobileError(401, "INVALID_CREDENTIALS");
        const session = await createMobileSession(account.user, account.passwordHash);
        return session ? mobileJSON(session) : mobileError(401, "INVALID_CREDENTIALS");
      }
      case "register": {
        const input = RegisterSchema.safeParse(body);
        if (!input.success) return mobileError(400, "INVALID_INPUT", input.error.flatten().fieldErrors);
        if (!(await allowAuthAttempt(action, input.data.email.toLowerCase(), 3, 15))) {
          return mobileError(429, "RATE_LIMITED");
        }
        const account = await registerAccount(input.data);
        if (!account) return mobileError(409, "EMAIL_IN_USE");
        const session = await createMobileSession(account.user, account.passwordHash);
        return session ? mobileJSON(session, 201) : mobileError(500, "INTERNAL_ERROR");
      }
      case "refresh":
      case "logout":
      case "confirm-email": {
        const input = tokenSchema.safeParse(body);
        if (!input.success) return mobileError(400, "INVALID_INPUT");
        if (action === "logout") {
          await revokeMobileSession(input.data.token);
          return mobileJSON({ ok: true });
        }
        if (action === "refresh") {
          const session = await rotateMobileSession(input.data.token);
          return session ? mobileJSON(session) : mobileError(401, "UNAUTHORIZED");
        }
        const user = await verifyEmailToken(input.data.token);
        return user ? mobileJSON({ ok: true }) : mobileError(400, "INVALID_TOKEN");
      }
      case "forgot-password": {
        const input = ForgotPasswordSchema.safeParse(body);
        if (!input.success) return mobileError(400, "INVALID_INPUT", input.error.flatten().fieldErrors);
        if (await allowAuthAttempt(action, input.data.email.toLowerCase(), 3, 15)) await forgotPassword(request);
        return mobileJSON({ ok: true });
      }
      case "reset-password": {
        const input = ResetPasswordSchema.safeParse(body);
        if (!input.success) return mobileError(400, "INVALID_INPUT", input.error.flatten().fieldErrors);
        const result = await resetPassword(request);
        if (result.ok) return mobileJSON({ ok: true });
        return result.status === 400 ? mobileError(400, "INVALID_TOKEN") : mobileError(500, "INTERNAL_ERROR");
      }
      default:
        return mobileError(404, "NOT_FOUND");
    }
  } catch {
    return mobileError(500, "INTERNAL_ERROR");
  }
}
