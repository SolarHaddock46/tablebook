import { updateProfile } from "@/lib/profile-service";
import { eq } from "drizzle-orm";
import { getDb, mapAuthUser, users } from "@tablebook/db";
import { UpdateMeSchema } from "@tablebook/shared";
import { jsonError, requireAuth } from "@/lib/auth-helpers";

export async function GET(request: Request) {
  try {
    const authUser = await requireAuth(request);
    const db = getDb();
    const [row] = await db.select().from(users).where(eq(users.id, authUser.id)).limit(1);
    if (!row) {
      return Response.json({ error: "User not found" }, { status: 404 });
    }
    return Response.json(mapAuthUser(row));
  } catch (error) {
    return jsonError(error);
  }
}

export async function PATCH(request: Request) {
  try {
    const authUser = await requireAuth(request);
    const parsed = UpdateMeSchema.safeParse(await request.json());
    if (!parsed.success) {
      return Response.json({ error: parsed.error.flatten() }, { status: 400 });
    }

    return Response.json(await updateProfile(authUser.id, parsed.data));
  } catch (error) {
    return jsonError(error);
  }
}
