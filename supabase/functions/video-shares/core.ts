export const VIDEO_SHARE_BUCKET = "video-shares";
export const MAX_CIPHERTEXT_BYTES = 2_097_152;
export const MIN_CIPHERTEXT_BYTES = 64;
export const MIN_DURATION_MS = 100;
export const MAX_DURATION_MS = 11_000;
export const SIGNED_DOWNLOAD_TTL_SECONDS = 120;

const ALLOWED_SUBJECTS = new Set([
  "math",
  "english",
  "japanese",
  "science",
  "social",
  "programming",
  "creative",
  "other",
  "unknown",
]);

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const UUID_V4_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const P256_PUBLIC_KEY_RE = /^B[A-Za-z0-9_-]{86}$/;

export interface VideoShareErrorResult {
  message?: string;
  code?: string;
}

export interface RpcResult<T> {
  data: T | null;
  error: VideoShareErrorResult | null;
}

export interface PreparedVideoShare {
  id: string;
  storage_path: string;
  upload_expires_at: string;
  expires_at: string;
}

export interface CommittedVideoShare {
  id: string;
  recipient_id: string;
  committed_at: string;
  expires_at: string;
}

export interface AuthorizedDownloadShare {
  id: string;
  sender_id: string;
  recipient_key_id: string;
  ephemeral_public_key: string;
  crypto_version: number;
  storage_path: string;
  ciphertext_bytes: number;
  duration_ms: number;
  subject: string;
  committed_at: string | null;
  expires_at: string;
}

export interface ConfirmReceivedResult {
  storage_path: string;
  storage_deleted_at: string | null;
  already_consumed: boolean;
}

export interface CancelShareResult {
  storage_path: string;
  storage_deleted_at: string | null;
  already_closed: boolean;
}

export interface VideoSharesDeps {
  authenticateUser(token: string): Promise<{ id: string } | null>;
  prepareShare(args: {
    p_sender_id: string;
    p_share_id: string;
    p_recipient_id: string;
    p_recipient_key_id: string;
    p_ephemeral_public_key: string;
    p_ciphertext_bytes: number;
    p_duration_ms: number;
    p_subject: string;
  }): Promise<RpcResult<PreparedVideoShare>>;
  lookupSenderStoragePath(
    senderId: string,
    shareId: string,
  ): Promise<RpcResult<string | null>>;
  getObjectSize(storagePath: string): Promise<RpcResult<number | null>>;
  commitShare(args: {
    p_sender_id: string;
    p_share_id: string;
    p_actual_size: number;
  }): Promise<RpcResult<CommittedVideoShare>>;
  authorizeDownload(args: {
    p_recipient_id: string;
    p_share_id: string;
  }): Promise<RpcResult<AuthorizedDownloadShare>>;
  confirmReceived(args: {
    p_recipient_id: string;
    p_share_id: string;
  }): Promise<RpcResult<ConfirmReceivedResult>>;
  cancelShare(args: {
    p_sender_id: string;
    p_share_id: string;
  }): Promise<RpcResult<CancelShareResult>>;
  createSignedUploadUrl(
    storagePath: string,
  ): Promise<RpcResult<{ signedUrl: string; token: string }>>;
  createSignedDownloadUrl(
    storagePath: string,
    expiresInSeconds: number,
  ): Promise<RpcResult<{ signedUrl: string }>>;
  removeStorageObjects(
    paths: string[],
  ): Promise<{ error: VideoShareErrorResult | null }>;
  markStorageDeleted(shareIds: string[]): Promise<RpcResult<number>>;
}

function jsonReply(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function mapDomainError(error: VideoShareErrorResult | null): Response {
  const code = (error?.message ?? "").trim();
  switch (code) {
    case "not_friends":
      return jsonReply(403, { ok: false, error: code });
    case "recipient_key_missing":
    case "recipient_key_mismatch":
    case "share_not_available":
    case "invalid_share_state":
      return jsonReply(409, { ok: false, error: code });
    case "sender_active_limit":
    case "sender_daily_limit":
    case "recipient_inbox_limit":
    case "download_limit_exceeded":
      return jsonReply(429, { ok: false, error: code });
    case "share_not_found":
      return jsonReply(404, { ok: false, error: code });
    case "share_expired":
    case "upload_expired":
      return jsonReply(410, { ok: false, error: code });
    case "upload_size_mismatch":
    case "invalid_participants":
    case "invalid_share_id":
    case "invalid_key_id":
    case "invalid_ephemeral_key":
    case "invalid_ciphertext_size":
    case "invalid_duration":
    case "invalid_subject":
      return jsonReply(400, { ok: false, error: code });
    default:
      if (error?.code === "23505") {
        return jsonReply(409, { ok: false, error: "duplicate_share_id" });
      }
      return jsonReply(500, { ok: false, error: "internal_error" });
  }
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value);
}

function isUuidV4(value: unknown): value is string {
  return typeof value === "string" && UUID_V4_RE.test(value);
}

function isIntInRange(value: unknown, min: number, max: number): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= min &&
    value <= max;
}

export async function handleVideoSharesRequest(
  request: Request,
  deps: VideoSharesDeps,
): Promise<Response> {
  if (request.method !== "POST") {
    return jsonReply(405, { ok: false, error: "method_not_allowed" });
  }

  const authHeader = request.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) {
    return jsonReply(401, { ok: false, error: "authentication_required" });
  }
  const token = authHeader.slice(7).trim();
  if (!token) {
    return jsonReply(401, { ok: false, error: "authentication_required" });
  }

  const user = await deps.authenticateUser(token);
  if (!user) {
    return jsonReply(401, { ok: false, error: "invalid_session" });
  }

  let body: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonReply(400, { ok: false, error: "invalid_json" });
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return jsonReply(400, { ok: false, error: "invalid_json" });
  }

  const action = typeof body.action === "string" ? body.action : "";

  switch (action) {
    case "create": {
      if (!isUuidV4(body.share_id)) {
        return jsonReply(400, { ok: false, error: "invalid_share_id" });
      }
      if (!isUuid(body.recipient_id)) {
        return jsonReply(400, { ok: false, error: "invalid_recipient_id" });
      }
      if (!isUuidV4(body.recipient_key_id)) {
        return jsonReply(400, { ok: false, error: "invalid_key_id" });
      }
      if (
        typeof body.ephemeral_public_key !== "string" ||
        !P256_PUBLIC_KEY_RE.test(body.ephemeral_public_key)
      ) {
        return jsonReply(400, { ok: false, error: "invalid_ephemeral_key" });
      }
      if (
        !isIntInRange(
          body.ciphertext_bytes,
          MIN_CIPHERTEXT_BYTES,
          MAX_CIPHERTEXT_BYTES,
        )
      ) {
        return jsonReply(400, { ok: false, error: "invalid_ciphertext_size" });
      }
      if (
        !isIntInRange(body.duration_ms, MIN_DURATION_MS, MAX_DURATION_MS)
      ) {
        return jsonReply(400, { ok: false, error: "invalid_duration" });
      }
      if (
        typeof body.subject !== "string" || !ALLOWED_SUBJECTS.has(body.subject)
      ) {
        return jsonReply(400, { ok: false, error: "invalid_subject" });
      }

      const shareId = body.share_id.toLowerCase();
      const recipientId = body.recipient_id.toLowerCase();
      const recipientKeyId = body.recipient_key_id.toLowerCase();

      const prepared = await deps.prepareShare({
        p_sender_id: user.id.toLowerCase(),
        p_share_id: shareId,
        p_recipient_id: recipientId,
        p_recipient_key_id: recipientKeyId,
        p_ephemeral_public_key: body.ephemeral_public_key,
        p_ciphertext_bytes: body.ciphertext_bytes,
        p_duration_ms: body.duration_ms,
        p_subject: body.subject,
      });
      if (prepared.error || !prepared.data) {
        return mapDomainError(prepared.error);
      }

      const upload = await deps.createSignedUploadUrl(
        prepared.data.storage_path,
      );
      if (upload.error || !upload.data) {
        await deps.cancelShare({
          p_sender_id: user.id.toLowerCase(),
          p_share_id: shareId,
        });
        await deps.markStorageDeleted([shareId]);
        return jsonReply(502, { ok: false, error: "upload_url_failed" });
      }

      return jsonReply(200, {
        ok: true,
        share_id: prepared.data.id,
        storage_path: prepared.data.storage_path,
        upload_url: upload.data.signedUrl,
        upload_token: upload.data.token,
        upload_expires_at: prepared.data.upload_expires_at,
        expires_at: prepared.data.expires_at,
      });
    }

    case "commit": {
      if (!isUuidV4(body.share_id)) {
        return jsonReply(400, { ok: false, error: "invalid_share_id" });
      }
      const shareId = body.share_id.toLowerCase();
      const senderId = user.id.toLowerCase();

      const lookup = await deps.lookupSenderStoragePath(senderId, shareId);
      if (lookup.error) {
        return mapDomainError(lookup.error);
      }
      if (!lookup.data) {
        return jsonReply(404, { ok: false, error: "share_not_found" });
      }

      const sizeResult = await deps.getObjectSize(lookup.data);
      if (sizeResult.error) {
        return mapDomainError(sizeResult.error);
      }
      if (sizeResult.data === null) {
        return jsonReply(400, { ok: false, error: "upload_size_mismatch" });
      }

      const committed = await deps.commitShare({
        p_sender_id: senderId,
        p_share_id: shareId,
        p_actual_size: sizeResult.data,
      });
      if (committed.error || !committed.data) {
        return mapDomainError(committed.error);
      }

      return jsonReply(200, {
        ok: true,
        share_id: committed.data.id,
        recipient_id: committed.data.recipient_id,
        committed_at: committed.data.committed_at,
        expires_at: committed.data.expires_at,
      });
    }

    case "download": {
      if (!isUuidV4(body.share_id)) {
        return jsonReply(400, { ok: false, error: "invalid_share_id" });
      }
      const shareId = body.share_id.toLowerCase();
      const recipientId = user.id.toLowerCase();

      const authorized = await deps.authorizeDownload({
        p_recipient_id: recipientId,
        p_share_id: shareId,
      });
      if (authorized.error || !authorized.data) {
        return mapDomainError(authorized.error);
      }

      const signed = await deps.createSignedDownloadUrl(
        authorized.data.storage_path,
        SIGNED_DOWNLOAD_TTL_SECONDS,
      );
      if (signed.error || !signed.data) {
        return jsonReply(502, { ok: false, error: "download_url_failed" });
      }

      return jsonReply(200, {
        ok: true,
        download_url: signed.data.signedUrl,
        expires_in: SIGNED_DOWNLOAD_TTL_SECONDS,
        share: {
          id: authorized.data.id,
          sender_id: authorized.data.sender_id,
          recipient_key_id: authorized.data.recipient_key_id,
          ephemeral_public_key: authorized.data.ephemeral_public_key,
          crypto_version: authorized.data.crypto_version,
          ciphertext_bytes: authorized.data.ciphertext_bytes,
          duration_ms: authorized.data.duration_ms,
          subject: authorized.data.subject,
          committed_at: authorized.data.committed_at,
          expires_at: authorized.data.expires_at,
        },
      });
    }

    case "confirm_received": {
      if (!isUuidV4(body.share_id)) {
        return jsonReply(400, { ok: false, error: "invalid_share_id" });
      }
      const shareId = body.share_id.toLowerCase();
      const recipientId = user.id.toLowerCase();

      const confirmed = await deps.confirmReceived({
        p_recipient_id: recipientId,
        p_share_id: shareId,
      });
      if (confirmed.error || !confirmed.data) {
        return mapDomainError(confirmed.error);
      }

      let cloudDeleted = confirmed.data.storage_deleted_at !== null;
      if (!cloudDeleted) {
        const removal = await deps.removeStorageObjects([
          confirmed.data.storage_path,
        ]);
        if (!removal.error) {
          const marked = await deps.markStorageDeleted([shareId]);
          cloudDeleted = !marked.error;
        }
      }

      return jsonReply(200, {
        ok: true,
        share_id: shareId,
        already_consumed: confirmed.data.already_consumed,
        cloud_deleted: cloudDeleted,
      });
    }

    case "cancel": {
      if (!isUuidV4(body.share_id)) {
        return jsonReply(400, { ok: false, error: "invalid_share_id" });
      }
      const shareId = body.share_id.toLowerCase();
      const senderId = user.id.toLowerCase();

      const cancelled = await deps.cancelShare({
        p_sender_id: senderId,
        p_share_id: shareId,
      });
      if (cancelled.error || !cancelled.data) {
        return mapDomainError(cancelled.error);
      }

      let cloudDeleted = cancelled.data.storage_deleted_at !== null;
      if (!cloudDeleted) {
        // Attempt immediate removal now; mark_video_shares_storage_deleted keeps
        // storage_deleted_at null until upload_url_expires_at passes so a delayed PUT
        // using Supabase's 2-hour signed upload URL is swept by the final cleanup run.
        const removal = await deps.removeStorageObjects([
          cancelled.data.storage_path,
        ]);
        if (!removal.error) {
          const marked = await deps.markStorageDeleted([shareId]);
          cloudDeleted = !marked.error;
        }
      }

      return jsonReply(200, {
        ok: true,
        share_id: shareId,
        already_closed: cancelled.data.already_closed,
        cloud_deleted: cloudDeleted,
      });
    }

    default:
      return jsonReply(400, { ok: false, error: "invalid_action" });
  }
}
