// Called only after Supabase Auth validates the bearer token with getUser().
export function hasFreshWebAuthentication(
  claims: Record<string, unknown>,
  now = Date.now() / 1000,
): boolean {
  if (claims.is_anonymous === true || !Array.isArray(claims.amr)) return false;
  return claims.amr.some((claim: unknown) => {
    if (typeof claim !== "object" || claim === null) return false;
    const { method, timestamp } = claim as {
      method?: unknown;
      timestamp?: unknown;
    };
    return typeof method === "string" &&
      ["passkey", "otp", "magiclink", "email/signup"].includes(method) &&
      typeof timestamp === "number" && Number.isFinite(timestamp) &&
      timestamp <= now + 30 && now - timestamp <= 300;
  });
}
