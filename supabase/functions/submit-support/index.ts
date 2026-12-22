import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.1";

const ALLOWED_CATEGORIES = new Set([
  "bug",
  "usage",
  "account",
  "privacy",
  "feedback",
  "other",
]);

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const CODE_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";

function corsHeaders(origin: string | null): Record<string, string> {
  const allowed =
    origin === "https://folog.vercel.app" ||
    (origin !== null && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin));
  return {
    "Access-Control-Allow-Origin": allowed && origin ? origin : "https://folog.vercel.app",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Vary": "Origin",
  };
}

function jsonReply(
  status: number,
  body: Record<string, unknown>,
  origin: string | null,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...corsHeaders(origin),
    },
  });
}

function generateReferenceCode(): string {
  const bytes = new Uint8Array(6);
  crypto.getRandomValues(bytes);
  let out = "FLG-";
  for (const b of bytes) {
    out += CODE_ALPHABET[b % CODE_ALPHABET.length];
  }
  return out;
}

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("Origin");

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(origin) });
  }
  if (request.method !== "POST") {
    return jsonReply(405, { ok: false, error: "method_not_allowed" }, origin);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonReply(400, { ok: false, error: "invalid_json" }, origin);
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return jsonReply(400, { ok: false, error: "invalid_json" }, origin);
  }

  // Silent honeypot check for automated bots
  if (typeof body.website === "string" && body.website.trim().length > 0) {
    return jsonReply(200, {
      ok: true,
      referenceCode: generateReferenceCode(),
      receivedAt: new Date().toISOString(),
    }, origin);
  }

  const category = typeof body.category === "string" ? body.category.trim() : "";
  const email = typeof body.email === "string" ? body.email.trim() : "";
  const message = typeof body.message === "string" ? body.message.trim() : "";
  const deviceInfo = typeof body.deviceInfo === "string"
    ? body.deviceInfo.trim().slice(0, 200)
    : "";
  const locale = body.locale === "ja" ? "ja" : "en";

  if (!ALLOWED_CATEGORIES.has(category)) {
    return jsonReply(400, { ok: false, error: "invalid_category" }, origin);
  }
  if (email.length < 3 || email.length > 254 || !EMAIL_RE.test(email)) {
    return jsonReply(400, { ok: false, error: "invalid_email" }, origin);
  }
  if (message.length < 10 || message.length > 4000) {
    return jsonReply(400, { ok: false, error: "invalid_message" }, origin);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonReply(500, { ok: false, error: "server_misconfigured" }, origin);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });

  // Privacy-preserving per-IP rate limit (5 inquiries per 15 minutes)
  const forwardedFor = request.headers.get("x-forwarded-for") ??
    request.headers.get("cf-connecting-ip") ?? "";
  const clientIp = forwardedFor.split(",")[0]?.trim() ?? "";
  const clientHash = clientIp ? await sha256Hex(`folog-support:${clientIp}`) : "";

  if (clientHash) {
    const windowStart = new Date(Date.now() - 15 * 60 * 1000).toISOString();
    const { count, error: countError } = await admin
      .from("support_inquiries")
      .select("id", { count: "exact", head: true })
      .eq("client_hash", clientHash)
      .gte("created_at", windowStart);

    if (!countError && (count ?? 0) >= 5) {
      return jsonReply(429, { ok: false, error: "rate_limited" }, origin);
    }
  }

  const referenceCode = generateReferenceCode();
  const { data, error } = await admin
    .from("support_inquiries")
    .insert({
      reference_code: referenceCode,
      category,
      email,
      message,
      device_info: deviceInfo,
      locale,
      client_hash: clientHash,
    })
    .select("reference_code, created_at")
    .single();

  if (error || !data) {
    console.error("support_inquiries insert failed", error?.message);
    return jsonReply(500, { ok: false, error: "save_failed" }, origin);
  }

  return jsonReply(200, {
    ok: true,
    referenceCode: data.reference_code,
    receivedAt: data.created_at,
  }, origin);
});
