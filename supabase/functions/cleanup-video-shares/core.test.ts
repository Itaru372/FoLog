import {
  CLEANUP_BATCH_LIMIT,
  type CleanupShareRow,
  handleCleanupRequest,
  timingSafeEqual,
} from "./core.ts";

const SECRET = "s".repeat(32);

function assert(condition: boolean, message: string) {
  if (!condition) throw new Error(message);
}

function makeReq(headers: Record<string, string> = {}, method = "POST"): Request {
  return new Request("https://example.supabase.co/functions/v1/cleanup-video-shares", {
    method,
    headers,
  });
}

Deno.test("timingSafeEqual matches exact strings only", () => {
  assert(timingSafeEqual(SECRET, SECRET), "identical strings must match");
  assert(!timingSafeEqual(SECRET, SECRET.slice(0, -1)), "length mismatch must fail");
  assert(!timingSafeEqual(SECRET, "t" + SECRET.slice(1)), "content mismatch must fail");
});

Deno.test("enforces method, configured secret length, and secret header", async () => {
  const base = {
    cleanupSecret: SECRET,
    claimBatch: async () => ({ data: [], error: null }),
    removeStorageObjects: async () => ({ error: null }),
    markStorageDeleted: async () => ({ data: 0, error: null }),
  };
  assert((await handleCleanupRequest(makeReq({}, "GET"), base)).status === 405, "expected 405");
  assert((await handleCleanupRequest(makeReq({ "x-cleanup-secret": "short" }), { ...base, cleanupSecret: "short" })).status === 500, "expected 500 for weak secret");
  assert((await handleCleanupRequest(makeReq(), base)).status === 401, "expected 401 missing secret");
  assert((await handleCleanupRequest(makeReq({ "x-cleanup-secret": "wrong" }), base)).status === 401, "expected 401 wrong secret");
  const okBearer = await handleCleanupRequest(makeReq({ Authorization: `Bearer ${SECRET}` }), base);
  assert(okBearer.status === 200, "expected 200 bearer secret");
});

Deno.test("drains batches and falls back to per-object delete on batch failure", async () => {
  const batch1: CleanupShareRow[] = Array.from({ length: CLEANUP_BATCH_LIMIT }, (_, i) => ({
    id: `id-1-${i}`,
    storage_path: `s/1-${i}.bin`,
    status: "expired",
  }));
  const batch2: CleanupShareRow[] = [
    { id: "ok-1", storage_path: "s/ok-1.bin", status: "consumed" },
    { id: "bad-1", storage_path: "s/bad-1.bin", status: "cancelled" },
  ];
  const batches = [batch1, batch2];
  const marked: string[][] = [];

  const res = await handleCleanupRequest(makeReq({ "x-cleanup-secret": SECRET }), {
    cleanupSecret: SECRET,
    claimBatch: async () => ({ data: batches.shift() ?? [], error: null }),
    removeStorageObjects: async (paths) => {
      if (paths.length === 2) return { error: { message: "partial fail" } };
      if (paths.length === 1 && paths[0] === "s/bad-1.bin") return { error: { message: "not deletable" } };
      return { error: null };
    },
    markStorageDeleted: async (ids) => {
      marked.push(ids);
      return { data: ids.length, error: null };
    },
  });

  const payload = await res.json();
  assert(res.status === 200 && payload.ok === true, "expected 200");
  assert(payload.claimed === 102, `expected 102 claimed, got ${payload.claimed}`);
  assert(payload.deleted === 101, `expected 101 deleted, got ${payload.deleted}`);
  assert(payload.failed === 1, `expected 1 failed, got ${payload.failed}`);
  assert(marked.length === 2 && marked[1].length === 1 && marked[1][0] === "ok-1", "expected only ok-1 marked in batch 2");
});
