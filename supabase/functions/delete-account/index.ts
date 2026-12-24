import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.1";
import { hasFreshWebAuthentication } from "./fresh-auth.ts";
import {
  deleteUserVideoShareObjects,
  VIDEO_SHARE_BUCKET,
} from "./storage-cleanup.ts";
import { createRemoteJWKSet, jwtVerify } from "https://esm.sh/jose@6.3.1";

const appleKeys = createRemoteJWKSet(
  new URL("https://appleid.apple.com/auth/keys"),
);
const reply = (status: number, message: string) =>
  new Response(JSON.stringify({ message }), {
    status,
    headers: { "Content-Type": "application/json" },
  });
Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return reply(405, "POST required");
  const auth = request.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) {
    return reply(401, "Authentication required");
  }
  const url = Deno.env.get("SUPABASE_URL")!;
  const client = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
  });
  const { data: { user }, error } = await client.auth.getUser(auth.slice(7));
  if (error || !user) return reply(401, "Invalid session");
  const identity = user.identities?.find((i) => i.provider === "apple");
  try {
    const body = await request.json();
    if (identity) {
      if (
        typeof body.appleAuthorizationCode !== "string" ||
        body.appleAuthorizationCode.length > 2048
      ) return reply(400, "Fresh Apple authorization required");
      const clientID = Deno.env.get("APPLE_CLIENT_ID");
      const clientSecret = Deno.env.get("APPLE_CLIENT_SECRET");
      if (!clientID || !clientSecret) {
        return reply(503, "Apple revocation configuration required");
      }
      const exchange = await fetch("https://appleid.apple.com/auth/token", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          client_id: clientID,
          client_secret: clientSecret,
          code: body.appleAuthorizationCode,
          grant_type: "authorization_code",
        }),
      });
      if (!exchange.ok) return reply(400, "Apple authorization expired");
      const tokens = await exchange.json();
      const { payload } = await jwtVerify(tokens.id_token, appleKeys, {
        issuer: "https://appleid.apple.com",
        audience: clientID,
      });
      if (payload.sub !== identity.identity_data?.sub) {
        return reply(403, "Apple identity mismatch");
      }
      const revoke = await fetch("https://appleid.apple.com/auth/revoke", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          client_id: clientID,
          client_secret: clientSecret,
          token: tokens.refresh_token,
          token_type_hint: "refresh_token",
        }),
      });
      if (!revoke.ok) return reply(502, "Apple revocation failed");
    } else {
      // getUser above has validated this exact JWT. Token refresh must not
      // count as reauthentication, so check the signed AMR event timestamp.
      const payloadPart = auth.slice(7).split(".")[1];
      const base64 = payloadPart.replace(/-/g, "+").replace(/_/g, "/");
      const claims = JSON.parse(
        atob(base64 + "=".repeat((4 - base64.length % 4) % 4)),
      );
      if (
        claims.sub !== user.id || !user.email_confirmed_at ||
        !hasFreshWebAuthentication(claims)
      ) return reply(403, "Fresh authentication required");
    }
    const admin = createClient(
      url,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false } },
    );
    const signout = await admin.auth.admin.signOut(auth.slice(7), "global");
    if (signout.error) return reply(502, "Session revocation failed");
    const videoCleanup = await deleteUserVideoShareObjects({
      async listUserShares(userId) {
        const { data, error } = await admin
          .from("video_shares")
          .select("id, storage_path")
          .is("storage_deleted_at", null)
          .or(`sender_id.eq.${userId},recipient_id.eq.${userId}`);
        return {
          data: Array.isArray(data)
            ? data.map((row: { id: string; storage_path: string }) => ({
              id: row.id,
              storage_path: row.storage_path,
            }))
            : [],
          error: error ? { code: error.code, message: error.message } : null,
        };
      },
      async removeObjects(paths) {
        const { error } = await admin.storage
          .from(VIDEO_SHARE_BUCKET)
          .remove(paths);
        return { error: error ? { message: error.message } : null };
      },
      async recordCleanupAttempt(userId, shareIds) {
        const { error } = await admin.rpc(
          "record_account_deletion_video_share_cleanup",
          { p_user_id: userId, p_share_ids: shareIds },
        );
        return {
          error: error ? { code: error.code, message: error.message } : null,
        };
      },
    }, user.id);
    if (!videoCleanup.ok) return reply(502, "Video share cleanup failed");
    const deletion = await admin.auth.admin.deleteUser(user.id);
    if (deletion.error) return reply(502, "Account deletion failed");
    return reply(200, "Deleted");
  } catch {
    return reply(400, "Unable to verify authentication");
  }
});
