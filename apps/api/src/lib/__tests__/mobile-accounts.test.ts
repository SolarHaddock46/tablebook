import { randomUUID } from "node:crypto";
import { eq } from "drizzle-orm";
import { afterAll, beforeAll, expect, test, vi } from "vitest";
import { closeDb, getDb, users } from "@tablebook/db";
import { POST as auth } from "@/app/api/v2/auth/[action]/route";
import { GET as me } from "@/app/api/v2/me/route";

vi.mock("@/lib/email", () => ({
  sendVerificationEmail: vi.fn(),
  sendPasswordResetEmail: vi.fn()
}));

const databaseURL = process.env.TEST_DATABASE_URL;
const emails: string[] = [];
const password = "test-password-123";

beforeAll(() => {
  if (databaseURL) process.env.DATABASE_URL = databaseURL;
});

afterAll(async () => {
  if (!databaseURL) return;
  for (const email of emails) await getDb().delete(users).where(eq(users.email, email));
  await closeDb();
});

function post(action: string, body: unknown, accessToken?: string) {
  return auth(new Request("http://localhost/api/v2/auth/" + action, {
    method: "POST",
    body: JSON.stringify(body),
    headers: accessToken ? { Authorization: "Bearer " + accessToken } : {}
  }), { params: Promise.resolve({ action }) });
}

function account(accessToken: string) {
  return me(new Request("http://localhost/api/v2/me", {
    headers: { Authorization: "Bearer " + accessToken }
  }));
}

test.skipIf(!databaseURL).each(["user", "restaurant_owner"])("account lifecycle for %s", async (role) => {
  const email = randomUUID() + "@example.test";
  emails.push(email);
  const credentials = { email, password };
  const registration = await post("register", { ...credentials, role });
  expect(registration.status).toBe(201);
  expect((await registration.json()).user.role).toBe(role);
  const login = await post("login", credentials);
  expect(login.status).toBe(200);
  const session = await login.json();
  expect((await account(session.accessToken)).status).toBe(200);
  expect((await post("resend-verification", {}, session.accessToken)).status).toBe(200);
  const [unverified] = await getDb().select().from(users).where(eq(users.email, email));
  expect((await post("confirm-email", { token: unverified.emailVerificationToken })).status).toBe(200);
  expect((await (await account(session.accessToken)).json()).email_verified).toBe(true);

  const refresh = { token: session.refreshToken };
  const attempts = await Promise.all([post("refresh", refresh), post("refresh", refresh)]);
  expect(attempts.map(({ status }) => status).sort()).toEqual([200, 401]);
  const rotated = await attempts.find(({ ok }) => ok)!.json();
  expect((await post("logout", { token: rotated.refreshToken })).status).toBe(200);
  expect((await account(rotated.accessToken)).status).toBe(401);

  const secondSession = await (await post("login", credentials)).json();
  expect((await post("forgot-password", { email })).status).toBe(200);
  const [reset] = await getDb().select().from(users).where(eq(users.email, email));
  const resetInput = { token: reset.passwordResetToken, password: password + "-new" };
  expect((await post("reset-password", resetInput)).status).toBe(200);
  expect((await post("reset-password", resetInput)).status).toBe(400);
  expect((await account(secondSession.accessToken)).status).toBe(401);
  expect((await post("refresh", { token: secondSession.refreshToken })).status).toBe(401);
  expect((await post("login", { email, password: resetInput.password })).status).toBe(200);
});

test.skipIf(!databaseURL)("rate limits repeated login attempts", async () => {
  const email = randomUUID() + "@example.test";
  for (let index = 0; index < 10; index++) {
    expect((await post("login", { email, password })).status).toBe(401);
  }
  expect((await post("login", { email, password })).status).toBe(429);
});

test("validates malformed account input with a stable code", async () => {
  const response = await post("login", { email: "not-an-email" });
  expect(response.status).toBe(400);
  expect(await response.json()).toMatchObject({
    code: "INVALID_INPUT",
    requestId: expect.any(String),
    fieldErrors: { email: expect.any(Array), password: expect.any(Array) }
  });
});
