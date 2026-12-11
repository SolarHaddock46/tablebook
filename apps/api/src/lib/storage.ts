import { randomUUID } from "node:crypto";
import { mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import path from "node:path";
import { DeleteObjectCommand, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

export type PresignedUpload = {
  upload_url: string;
  public_url: string;
  storage_key: string;
};

export type LocalUpload = {
  public_url: string;
  storage_key: string;
};

function readEnv(name: string): string | undefined {
  const value = process.env[name]?.trim();
  return value || undefined;
}

export function isS3Configured(): boolean {
  return Boolean(readEnv("S3_BUCKET") && readEnv("AWS_ACCESS_KEY_ID") && readEnv("AWS_SECRET_ACCESS_KEY"));
}

function getS3Client(): S3Client {
  const region = readEnv("S3_REGION") ?? "us-east-1";
  const endpoint = readEnv("S3_ENDPOINT");
  return new S3Client({
    region,
    endpoint,
    forcePathStyle: Boolean(endpoint),
    credentials: {
      accessKeyId: readEnv("AWS_ACCESS_KEY_ID")!,
      secretAccessKey: readEnv("AWS_SECRET_ACCESS_KEY")!
    }
  });
}

function buildPublicUrl(key: string): string {
  const customBase = readEnv("S3_PUBLIC_URL");
  if (customBase) {
    return `${customBase.replace(/\/$/, "")}/${key}`;
  }
  const bucket = readEnv("S3_BUCKET")!;
  const region = readEnv("S3_REGION") ?? "us-east-1";
  const endpoint = readEnv("S3_ENDPOINT");
  if (endpoint) {
    return `${endpoint.replace(/\/$/, "")}/${bucket}/${key}`;
  }
  if (region === "us-east-1") {
    return `https://${bucket}.s3.amazonaws.com/${key}`;
  }
  return `https://${bucket}.s3.${region}.amazonaws.com/${key}`;
}

function sanitizeExtension(contentType: string, fileName?: string): string {
  if (fileName) {
    const ext = path.extname(fileName).slice(1).toLowerCase();
    if (["jpg", "jpeg", "png", "webp", "gif"].includes(ext)) {
      return ext === "jpeg" ? "jpg" : ext;
    }
  }
  if (contentType.includes("png")) return "png";
  if (contentType.includes("webp")) return "webp";
  if (contentType.includes("gif")) return "gif";
  return "jpg";
}

export function buildPhotoKey(restaurantId: string, contentType: string, fileName?: string): string {
  const extension = sanitizeExtension(contentType, fileName);
  return `restaurants/${restaurantId}/${randomUUID()}.${extension}`;
}

export async function createPresignedUpload(
  restaurantId: string,
  contentType: string,
  fileName?: string
): Promise<PresignedUpload> {
  if (!isS3Configured()) {
    throw new Error("S3 is not configured");
  }

  const key = buildPhotoKey(restaurantId, contentType, fileName);
  const client = getS3Client();
  const command = new PutObjectCommand({
    Bucket: readEnv("S3_BUCKET")!,
    Key: key,
    ContentType: contentType
  });
  const uploadUrl = await getSignedUrl(client, command, { expiresIn: Constants.PresignExpiresSeconds });

  return {
    upload_url: uploadUrl,
    public_url: buildPublicUrl(key),
    storage_key: key
  };
}

export async function deleteStorageObject(storageKey: string | null | undefined): Promise<void> {
  if (!storageKey) {
    return;
  }

  if (storageKey.startsWith("local/")) {
    const relativePath = storageKey.slice("local/".length);
    if (validLocalPath(relativePath)) {
      await unlink(localPath(relativePath)).catch((error: NodeJS.ErrnoException) => {
        if (error.code !== "ENOENT") throw error;
      });
    }
  } else if (isS3Configured()) {
    await getS3Client().send(new DeleteObjectCommand({ Bucket: readEnv("S3_BUCKET")!, Key: storageKey }));
  }
}

function validLocalPath(relativePath: string) {
  return /^[a-f0-9-]{36}\/[a-f0-9-]{36}\.(jpg|png|gif|webp)$/i.test(relativePath);
}

function localPath(relativePath: string) {
  return path.join(readEnv("PHOTO_STORAGE_DIR") ?? path.join(process.cwd(), "public", "uploads"), relativePath);
}

export async function readLocalPhoto(relativePath: string) {
  if (!validLocalPath(relativePath)) return null;
  try {
    return await readFile(localPath(relativePath));
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return null;
    throw error;
  }
}

export const maxPhotoBytes = 8 * 1024 * 1024;

export function photoContentType(buffer: Buffer): string | null {
  if (buffer.length > maxPhotoBytes) return null;
  if (buffer.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff])) &&
      buffer.subarray(-2).equals(Buffer.from([0xff, 0xd9]))) return "image/jpeg";
  if (buffer.length >= 33 && buffer.subarray(0, 8).equals(Buffer.from("89504e470d0a1a0a", "hex")) &&
      buffer.toString("ascii", 12, 16) === "IHDR") return "image/png";
  if (buffer.length >= 14 && ["GIF87a", "GIF89a"].includes(buffer.toString("ascii", 0, 6))) return "image/gif";
  if (buffer.length >= 20 && buffer.toString("ascii", 0, 4) === "RIFF" &&
      buffer.toString("ascii", 8, 12) === "WEBP" && buffer.readUInt32LE(4) + 8 === buffer.length) return "image/webp";
  return null;
}

export async function saveLocalUpload(
  restaurantId: string,
  contentType: string,
  buffer: Buffer,
  request?: Request
): Promise<LocalUpload> {
  const extension = sanitizeExtension(contentType);
  const relativePath = `${restaurantId}/${randomUUID()}.${extension}`;
  const storageKey = `local/${relativePath}`;
  const absoluteDir = path.dirname(localPath(relativePath));
  await mkdir(absoluteDir, { recursive: true });
  await writeFile(path.join(absoluteDir, path.basename(relativePath)), buffer);

  const apiPublicUrl = resolveApiPublicUrl(request);
  return {
    public_url: `${apiPublicUrl}/media/local/${relativePath}`,
    storage_key: storageKey
  };
}

export function resolveApiPublicUrl(request?: Request): string {
  const fromEnv = readEnv("API_PUBLIC_URL");
  if (fromEnv) {
    return fromEnv.replace(/\/$/, "");
  }

  if (request) {
    const host = request.headers.get("x-forwarded-host") ?? request.headers.get("host");
    if (host) {
      const proto = request.headers.get("x-forwarded-proto") ?? "http";
      return `${proto}://${host}`.replace(/\/$/, "");
    }
  }

  return "http://localhost:3000";
}

enum Constants {
  PresignExpiresSeconds = 900
}

export async function savePhotoUpload(restaurantId: string, type: string, buffer: Buffer, request: Request) {
  if (!isS3Configured()) return saveLocalUpload(restaurantId, type, buffer, request);
  const key = buildPhotoKey(restaurantId, type);
  await getS3Client().send(new PutObjectCommand({
    Bucket: readEnv("S3_BUCKET")!, Key: key, ContentType: type, Body: buffer
  }));
  return { public_url: buildPublicUrl(key), storage_key: key };
}

export async function readPhotoUpload(request: Request) {
  const stream = request.body?.getReader();
  if (!stream) return { status: 415 } as const;
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await stream.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxPhotoBytes) {
        await stream.cancel();
        return { status: 413 } as const;
      }
      chunks.push(value);
    }
  } finally {
    stream.releaseLock();
  }
  const bytes = Buffer.concat(chunks, size);
  const type = photoContentType(bytes);
  return type ? { status: 200, bytes, type } as const : { status: 415 } as const;
}
