import { verifyReviewReminderToken } from "@/lib/review-reminder-token";

const actions = new Set(["verify-email", "reset-password", "review"]);

export async function GET(request: Request, context: { params: Promise<{ action: string }> }) {
  const { action } = await context.params;
  const tokens = new URL(request.url).searchParams.getAll("token");
  const token = tokens.length === 1 ? tokens[0] : null;
  if (!actions.has(action) || !token || (action === "review" && !(await verifyReviewReminderToken(token))) || !/^[\w.-]{1,2048}$/.test(token)) {
    return new Response("Недействительная ссылка", { status: 400 });
  }
  const link = `tablebook://${action}?token=${encodeURIComponent(token)}`;
  return new Response(`<!doctype html>
<html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>ЗаСтолом</title></head><body><main><h1>ЗаСтолом</h1>
<p><a href="${link}">Открыть в приложении</a></p>
<p>Откройте эту страницу на iPhone с установленным приложением.</p>
</main></body></html>`, {
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'"
    }
  });
}
