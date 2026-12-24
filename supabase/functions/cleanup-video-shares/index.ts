import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.1";
import { type CleanupShareRow, handleCleanupRequest } from "./core.ts";

const VIDEO_SHARE_BUCKET = "video-shares";

Deno.serve(async (request: Request) => {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const cleanupSecret = Deno.env.get("VIDEO_SHARE_CLEANUP_SECRET");

  if (!url || !serviceRoleKey) {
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

  return await handleCleanupRequest(request, {
    cleanupSecret,
    async claimBatch(batchLimit) {
      const { data, error } = await admin.rpc(
        "claim_video_shares_for_cleanup",
        { p_batch_limit: batchLimit },
      );
      return {
        data: Array.isArray(data) ? (data as CleanupShareRow[]) : [],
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
        error: error ? { message: error.message } : null,
      };
    },
  });
});
