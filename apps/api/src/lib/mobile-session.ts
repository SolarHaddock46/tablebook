import { createHash, randomBytes } from "node:crypto";
import { and, eq, gt, sql } from "drizzle-orm";
import { authRateLimits, getDb, mapAuthUser, mobileSessions, users } from "@tablebook/db";
import { SignJWT, jwtVerify } from "jose";
import type { AuthUser } from "@tablebook/shared";

const audience = "tablebook-ios";
const accessLifetime = "15m";
const sessionLifetime = 30 * 24 * 60 * 60 * 1000;

function secret() {
  const value = process.env.AUTH_SECRET;
  if (!value) throw new Error("Missing AUTH_SECRET");
  return new TextEncoder().encode(value);
}

function hash(value: string) {
  return createHash("sha256").update(value).digest("hex");
}

function newRefreshToken() {
  return randomBytes(32).toString("base64url");
}

async function makeSession(user: AuthUser, id: string, refreshToken: string) {
  const accessToken = await new SignJWT({ sid: id })
    .setProtectedHeader({ alg: "HS256" })
    .setAudience(audience)
    .setSubject(user.id)
    .setIssuedAt()
    .setExpirationTime(accessLifetime)
    .sign(secret());
  return { user, accessToken, refreshToken };
}

export async function createMobileSession(user: AuthUser, expectedPasswordHash?: string) {
  const refreshToken = newRefreshToken();
  return getDb().transaction(async (tx) => {
    const [current] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
    if (!current || (expectedPasswordHash && current.passwordHash !== expectedPasswordHash)) return null;
    const [session] = await tx.insert(mobileSessions).values({
      userId: user.id,
      refreshHash: hash(refreshToken),
      expiresAt: new Date(Date.now() + sessionLifetime)
    }).returning();
    return makeSession(mapAuthUser(current), session.id, refreshToken);
  });
}

export async function rotateMobileSession(token: string) {
  const refreshToken = newRefreshToken();
  return getDb().transaction(async (tx) => {
    const [session] = await tx.update(mobileSessions)
      .set({ refreshHash: hash(refreshToken) })
      .where(and(eq(mobileSessions.refreshHash, hash(token)), gt(mobileSessions.expiresAt, new Date())))
      .returning();
    if (!session) return null;
    const [user] = await tx.select().from(users).where(eq(users.id, session.userId));
    return user ? makeSession(mapAuthUser(user), session.id, refreshToken) : null;
  });
}

export async function getMobilePrincipal(request: Request) {
  const header = request.headers.get("authorization");
  if (!header?.startsWith("Bearer ")) return null;
  let claims;
  try {
    claims = (await jwtVerify(header.slice(7), secret(), { audience, algorithms: ["HS256"] })).payload;
  } catch {
    return null;
  }
  if (typeof claims.sid !== "string" || !claims.sub) return null;
  const [row] = await getDb().select({ user: users, sessionId: mobileSessions.id })
    .from(mobileSessions)
    .innerJoin(users, eq(users.id, mobileSessions.userId))
    .where(and(eq(mobileSessions.id, claims.sid), eq(users.id, claims.sub), gt(mobileSessions.expiresAt, new Date())));
  return row ? { user: mapAuthUser(row.user), sessionId: row.sessionId } : null;
}

export async function revokeMobileSession(token: string) {
  await getDb().delete(mobileSessions).where(eq(mobileSessions.refreshHash, hash(token)));
}

export async function allowAuthAttempt(scope: string, subject: string, limit: number, minutes: number) {
  const key = hash(`${scope}:${subject}`);
  const [row] = await getDb().insert(authRateLimits)
    .values({ key, attempts: 1, expiresAt: new Date(Date.now() + minutes * 60_000) })
    .onConflictDoUpdate({
      target: authRateLimits.key,
      set: {
        attempts: sql`case when ${authRateLimits.expiresAt} <= now() then 1 else ${authRateLimits.attempts} + 1 end`,
        expiresAt: sql`case when ${authRateLimits.expiresAt} <= now() then excluded.expires_at else ${authRateLimits.expiresAt} end`
      }
    }).returning({ attempts: authRateLimits.attempts });
  return row.attempts <= limit;
}
