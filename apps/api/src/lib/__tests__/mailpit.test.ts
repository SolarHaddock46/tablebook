import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { sendPasswordResetEmail, sendReviewReminderEmail, sendVerificationEmail } from "@/lib/email";

const { createTransport, sendMail } = vi.hoisted(() => {
  const sendMail = vi.fn();
  return { sendMail, createTransport: vi.fn(() => ({ sendMail })) };
});

vi.mock("nodemailer", () => ({ default: { createTransport } }));

beforeEach(() => {
  vi.clearAllMocks();
  vi.stubEnv("SMTP_LOCAL_MAILPIT", "true");
  vi.stubEnv("SMTP_HOST", "mailpit");
  vi.stubEnv("SMTP_PORT", "1025");
  vi.stubEnv("SMTP_USER", "");
  vi.stubEnv("SMTP_PASS", "");
  vi.stubEnv("GMAIL_USER", "");
  vi.stubEnv("GMAIL_APP_PASSWORD", "");
  vi.stubEnv("IOS_AUTH_LINK_BASE_URL", "http://test-mac.local:3000");
  sendMail.mockResolvedValue({ messageId: "test-message" });
});

afterEach(() => {
  vi.unstubAllEnvs();
});

test.each([
  { action: "verify-email", send: sendVerificationEmail },
  { action: "reset-password", send: sendPasswordResetEmail }
])("delivers $action with the Mac LAN address through Mailpit", async ({ action, send }) => {
  await send({ email: "guest@example.test", token: "abc+/=?", locale: "en" });

  expect(createTransport).toHaveBeenCalledWith(
    expect.objectContaining({ host: "mailpit", port: 1025, secure: false, auth: undefined })
  );
  const url = `http://test-mac.local:3000/mobile-link/${action}?token=abc%2B%2F%3D%3F`;
  expect(sendMail).toHaveBeenCalledWith(expect.objectContaining({
    to: "guest@example.test",
    text: expect.stringContaining(url),
    html: expect.stringContaining(`href="${url}"`)
  }));
});

test.each([
  { localFlag: "false", host: "mailpit" },
  { localFlag: "true", host: "external.example.test" }
])("requires SMTP credentials outside the local Mailpit configuration ($localFlag, $host)", async ({ localFlag, host }) => {
  vi.stubEnv("SMTP_LOCAL_MAILPIT", localFlag);
  vi.stubEnv("SMTP_HOST", host);

  await expect(sendVerificationEmail({
    email: "guest@example.test", token: "token", locale: "en"
  })).rejects.toThrow("Missing SMTP configuration");
  expect(createTransport).not.toHaveBeenCalled();
});

test("routes all email actions through the API without an Expo origin", async () => {
  vi.stubEnv("IOS_AUTH_LINK_BASE_URL", "");
  vi.stubEnv("API_PUBLIC_URL", "https://api.example.test/");
  vi.stubEnv("APP_URL", "https://legacy.example.test");
  const input = { email: "guest@example.test", token: "test.token", locale: "en" } as const;
  await sendVerificationEmail(input);
  await sendPasswordResetEmail(input);
  await sendReviewReminderEmail({ ...input, restaurantName: "Test Restaurant" });
  expect(sendMail.mock.calls.map(([message]) =>
    message.text.match(/https:\/\/[^\s]+/g)?.[0]
  )).toEqual([
    "https://api.example.test/mobile-link/verify-email?token=test.token",
    "https://api.example.test/mobile-link/reset-password?token=test.token",
    "https://api.example.test/mobile-link/review?token=test.token"
  ]);
});
