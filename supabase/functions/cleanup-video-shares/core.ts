export const CLEANUP_BATCH_LIMIT = 100;
export const CLEANUP_MAX_BATCHES = 5;
export const MIN_CLEANUP_SECRET_LENGTH = 24;

export interface CleanupShareRow {
  id: string;
  storage_path: string;
  status: string;
}

export interface CleanupDeps {
  cleanupSecret: string | undefined;
  claimBatch(
    batchLimit: number,
  ): Promise<{ data: CleanupShareRow[] | null; error: { message?: string } | null }>;
  removeStorageObjects(
    paths: string[],
  ): Promise<{ error: { message?: string } | null }>;
  markStorageDeleted(
    shareIds: string[],
  ): Promise<{ data: number | null; error: { message?: string } | null }>;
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

export function timingSafeEqual(a: string, b: string): boolean {
  const encoder = new TextEncoder();
  const ab = encoder.encode(a);
  const bb = encoder.encode(b);
  const maxLen = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

function extractSecret(request: Request): string {
  const direct = request.headers.get("x-cleanup-secret");
  if (direct !== null) return direct.trim();
  const auth = request.headers.get("Authorization");
  if (auth?.startsWith("Bearer ")) return auth.slice(7).trim();
  return "";
}

export async function handleCleanupRequest(
  request: Request,
  deps: CleanupDeps,
): Promise<Response> {
  if (request.method !== "POST") {
    return jsonReply(405, { ok: false, error: "method_not_allowed" });
  }

  const secret = deps.cleanupSecret ?? "";
  if (secret.length < MIN_CLEANUP_SECRET_LENGTH) {
    return jsonReply(500, { ok: false, error: "cleanup_not_configured" });
  }

  const provided = extractSecret(request);
  if (!provided || !timingSafeEqual(provided, secret)) {
    return jsonReply(401, { ok: false, error: "unauthorized" });
  }

  let claimed = 0;
  let deleted = 0;
  let failed = 0;

  for (let batch = 0; batch < CLEANUP_MAX_BATCHES; batch++) {
    const result = await deps.claimBatch(CLEANUP_BATCH_LIMIT);
    if (result.error) {
      return jsonReply(500, {
        ok: false,
        error: "claim_failed",
        claimed,
        deleted,
        failed,
      });
    }

    const rows = result.data ?? [];
    if (rows.length === 0) break;
    claimed += rows.length;

    let succeededIds: string[] = [];
    const batchRemove = await deps.removeStorageObjects(
      rows.map((r) => r.storage_path),
    );
    if (!batchRemove.error) {
      succeededIds = rows.map((r) => r.id);
    } else {
      for (const row of rows) {
        const singleRemove = await deps.removeStorageObjects([
          row.storage_path,
        ]);
        if (!singleRemove.error) {
          succeededIds.push(row.id);
        } else {
          failed += 1;
        }
      }
    }

    if (succeededIds.length > 0) {
      const marked = await deps.markStorageDeleted(succeededIds);
      if (marked.error) {
        failed += succeededIds.length;
        break;
      }
      deleted += succeededIds.length;
    }

    if (rows.length < CLEANUP_BATCH_LIMIT || succeededIds.length === 0) break;
  }

  return jsonReply(200, { ok: true, claimed, deleted, failed });
}
