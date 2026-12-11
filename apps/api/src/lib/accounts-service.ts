import bcrypt from "bcryptjs";
import { eq } from "drizzle-orm";
import { getDb, mapAuthUser, users } from "@tablebook/db";
import type { RegisterSchema } from "@tablebook/shared";
import type { z } from "zod";
import { issueEmailVerification } from "./email-verification";

export async function authenticateAccount(email: string, password: string) {
  const [row] = await getDb().select().from(users).where(eq(users.email, email.toLowerCase()));
  if (!row || !(await bcrypt.compare(password, row.passwordHash))) return null;
  return { user: mapAuthUser(row), passwordHash: row.passwordHash };
}

export async function registerAccount(input: z.infer<typeof RegisterSchema>) {
  const [row] = await getDb().insert(users)
    .values({
      email: input.email.toLowerCase(),
      passwordHash: await bcrypt.hash(input.password, 10),
      role: input.role,
      displayName: input.display_name ?? input.full_name ?? null,
      fullName: input.full_name ?? null,
      phone: input.phone ?? null,
      preferredCuisines: input.preferred_cuisines ?? null,
      preferredDistricts: input.preferred_districts ?? null,
      preferredPriceLevel: input.preferred_price_level ?? null
    })
    .onConflictDoNothing({ target: users.email })
    .returning();

  if (!row) return null;
  try {
    await issueEmailVerification(row);
  } catch {
    // Registration is already committed and the verification screen can resend.
    console.error("[accounts] Initial verification email could not be sent");
  }
  return { user: mapAuthUser(row), passwordHash: row.passwordHash };
}
