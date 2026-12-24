import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.1";
import {
  type AuthorizedDownloadShare,
  type CancelShareResult,
  type CommittedVideoShare,
  type ConfirmReceivedResult,
  handleVideoSharesRequest,
  type PreparedVideoShare,
  VIDEO_SHARE_BUCKET,
} from "./core.ts";

function firstRow<T>(data: unknown): T | null {
  if (Array.isArray(data)) return (data[0] as T | undefined) ?? null;
  if (data && typeof data === "object") return data as T;
  return null;
}

Deno.serve(async (request: Request) => {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceRoleKey) {
    return new Response(
      JSON.stringify({ ok: false, error: "server_misconfigured" }),
      {
        status: 500,
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "Cache-Control": "no-store",
        },
      },
    );
  }

  const admin = createClient(url, serviceRoleKey, {
    auth: { persistSession: false },
  });

  return await handleVideoSharesRequest(request, {
    async authenticateUser(token) {
      const client = createClient(url, anonKey, {
        auth: { persistSession: false },
        global: { headers: { Authorization: `Bearer ${token}` } },
      });
      const { data: { user }, error } = await client.auth.getUser(token);
      if (error || !user) return null;
      return { id: user.id };
    },

    async prepareShare(args) {
      const { data, error } = await admin.rpc("prepare_video_share", args);
      return {
        data: firstRow<PreparedVideoShare>(data),
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async lookupSenderStoragePath(senderId, shareId) {
      const { data, error } = await admin
        .from("video_shares")
        .select("storage_path")
        .eq("id", shareId)
        .eq("sender_id", senderId)
        .maybeSingle();
      return {
        data: data?.storage_path ?? null,
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async getObjectSize(storagePath) {
      const { data, error } = await admin.rpc("video_share_object_size", {
        p_path: storagePath,
      });
      const size = typeof data === "number"
        ? data
        : typeof data === "string" && data !== ""
        ? Number(data)
        : null;
      return {
        data: size !== null && Number.isFinite(size) ? size : null,
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async commitShare(args) {
      const { data, error } = await admin.rpc("commit_video_share", args);
      return {
        data: firstRow<CommittedVideoShare>(data),
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async authorizeDownload(args) {
      const { data, error } = await admin.rpc(
        "authorize_video_share_download",
        args,
      );
      return {
        data: firstRow<AuthorizedDownloadShare>(data),
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async confirmReceived(args) {
      const { data, error } = await admin.rpc(
        "confirm_video_share_received",
        args,
      );
      return {
        data: firstRow<ConfirmReceivedResult>(data),
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async cancelShare(args) {
      const { data, error } = await admin.rpc("cancel_video_share", args);
      return {
        data: firstRow<CancelShareResult>(data),
        error: error ? { message: error.message, code: error.code } : null,
      };
    },

    async createSignedUploadUrl(storagePath) {
      const { data, error } = await admin.storage
        .from(VIDEO_SHARE_BUCKET)
        .createSignedUploadUrl(storagePath, { upsert: false });
      return {
        data: data ? { signedUrl: data.signedUrl, token: data.token } : null,
        error: error ? { message: error.message } : null,
      };
    },

    async createSignedDownloadUrl(storagePath, expiresInSeconds) {
      const { data, error } = await admin.storage
        .from(VIDEO_SHARE_BUCKET)
        .createSignedUrl(storagePath, expiresInSeconds);
      return {
        data: data ? { signedUrl: data.signedUrl } : null,
        error: error ? { message: error.message } : null,
      };
    },

    async removeStorageObjects(paths) {
      const { error } = await admin.storage
        .from(VIDEO_SHARE_BUCKET)
        .remove(paths);
      return { error: error ? { message: error.message } : null };
    },

    async markStorageDeleted(shareIds) {
      const { data, error } = await admin.rpc(
        "mark_video_shares_storage_deleted",
        { p_share_ids: shareIds },
      );
      return {
        data: typeof data === "number" ? data : null,
        error: error ? { message: error.message, code: error.code } : null,
      };
    },
  });
});
