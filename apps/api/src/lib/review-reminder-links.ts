import { resolveApiPublicUrl } from "@/lib/storage";

export function getMobileEmailLink(action: "verify-email" | "reset-password" | "review", token: string, request?: Request) {
  const base = process.env.IOS_AUTH_LINK_BASE_URL?.trim() || resolveApiPublicUrl(request);
  const url = new URL(`/mobile-link/${action}`, base);
  url.searchParams.set("token", token);
  return url.toString();
}

export function getReviewReminderOpenUrl(token: string, request?: Request) {
  return getMobileEmailLink("review", token, request);
}
