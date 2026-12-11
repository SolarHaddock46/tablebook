import bcrypt from "bcryptjs";
import { and, eq, gt } from "drizzle-orm";
import { getDb, mapAuthUser, mobileSessions, users } from "@tablebook/db";
import { ResetPasswordSchema } from "@tablebook/shared";
import { jsonError } from "@/lib/auth-helpers";

export async function POST(request: Request) {
  try {
    const parsed = ResetPasswordSchema.safeParse(await request.json());
    if (!parsed.success) {
      return Response.json({ error: parsed.error.flatten() }, { status: 400 });
    }

    const db = getDb();
    const now = new Date();
    const [row] = await db
      .select()
      .from(users)
      .where(eq(users.passwordResetToken, parsed.data.token))
      .limit(1);

    if (!row || !row.passwordResetExpires || row.passwordResetExpires <= now) {
      return Response.json({ error: "Invalid or expired reset token" }, { status: 400 });
    }

    const passwordHash = await bcrypt.hash(parsed.data.password, 10);
    const updated = await db.transaction(async (tx) => {
      const [changed] = await tx.update(users)
        .set({ passwordHash, passwordResetToken: null, passwordResetExpires: null })
        .where(and(
          eq(users.id, row.id),
          eq(users.passwordResetToken, parsed.data.token),
          gt(users.passwordResetExpires, new Date())
        ))
        .returning();
      if (changed) await tx.delete(mobileSessions).where(eq(mobileSessions.userId, changed.id));
      return changed;
    });
    if (!updated) return Response.json({ error: "Invalid or expired reset token" }, { status: 400 });

    return Response.json({ ok: true, user: mapAuthUser(updated) });
  } catch (error) {
    return jsonError(error);
  }
}
