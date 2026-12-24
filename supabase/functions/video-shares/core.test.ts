import {
  handleVideoSharesRequest,
  type VideoSharesDeps,
} from "./core.ts";

const SENDER = "10000000-0000-4000-8000-000000000001";
const RECIPIENT = "10000000-0000-4000-8000-000000000002";
const SHARE_ID = "20000000-0000-4000-8000-000000000001";
const KEY_ID = "30000000-0000-4000-8000-000000000001";
const PUB_KEY = "B" + "a".repeat(86);

function assert(condition: boolean, message: string) {
  if (!condition) throw new Error(message);
}

function makeRequest(body: unknown, token = "valid-token", method = "POST"): Request {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("https://example.supabase.co/functions/v1/video-shares", {
    method,
    headers,
    body: method === "POST" ? JSON.stringify(body) : undefined,
  });
}

function makeDeps(overrides: Partial<VideoSharesDeps> = {}): VideoSharesDeps {
  return {
    authenticateUser: async (token) => token === "valid-token" ? { id: SENDER } : null,
    prepareShare: async (args) => ({
      data: {
        id: args.p_share_id,
        storage_path: `${args.p_sender_id}/${args.p_share_id}.bin`,
        upload_expires_at: "2026-12-23T13:30:00Z",
        expires_at: "2026-12-24T13:15:00Z",
      },
      error: null,
    }),
    lookupSenderStoragePath: async (senderId, shareId) => ({
      data: `${senderId}/${shareId}.bin`,
      error: null,
    }),
    getObjectSize: async () => ({ data: 1024, error: null }),
    commitShare: async (args) => ({
      data: {
        id: args.p_share_id,
        recipient_id: RECIPIENT,
        committed_at: "2026-12-23T13:15:00Z",
        expires_at: "2026-12-24T13:15:00Z",
      },
      error: null,
    }),
    authorizeDownload: async (args) => ({
      data: {
        id: args.p_share_id,
        sender_id: SENDER,
        recipient_key_id: KEY_ID,
        ephemeral_public_key: PUB_KEY,
        crypto_version: 1,
        storage_path: `${SENDER}/${args.p_share_id}.bin`,
        ciphertext_bytes: 1024,
        duration_ms: 9000,
        subject: "math",
        committed_at: "2026-12-23T13:15:00Z",
        expires_at: "2026-12-24T13:15:00Z",
      },
      error: null,
    }),
    confirmReceived: async () => ({
      data: {
        storage_path: `${SENDER}/${SHARE_ID}.bin`,
        storage_deleted_at: null,
        already_consumed: false,
      },
      error: null,
    }),
    cancelShare: async () => ({
      data: {
        storage_path: `${SENDER}/${SHARE_ID}.bin`,
        storage_deleted_at: null,
        already_closed: false,
      },
      error: null,
    }),
    createSignedUploadUrl: async (path) => ({
      data: {
        signedUrl: `https://example.supabase.co/storage/v1/object/upload/sign/video-shares/${path}?token=tok`,
        token: "tok",
      },
      error: null,
    }),
    createSignedDownloadUrl: async (path) => ({
      data: {
        signedUrl: `https://example.supabase.co/storage/v1/object/sign/video-shares/${path}?token=dl`,
      },
      error: null,
    }),
    removeStorageObjects: async () => ({ error: null }),
    markStorageDeleted: async (ids) => ({ data: ids.length, error: null }),
    ...overrides,
  };
}

Deno.test("rejects non-POST, missing auth, and invalid session", async () => {
  const deps = makeDeps();
  assert((await handleVideoSharesRequest(makeRequest({}, "valid-token", "GET"), deps)).status === 405, "expected 405");
  assert((await handleVideoSharesRequest(makeRequest({}, ""), deps)).status === 401, "expected 401 missing");
  assert((await handleVideoSharesRequest(makeRequest({}, "bad"), deps)).status === 401, "expected 401 invalid");
});

Deno.test("validates create payload strictly", async () => {
  const deps = makeDeps();
  const nonV4 = await handleVideoSharesRequest(makeRequest({
    action: "create",
    share_id: "20000000-0000-1000-8000-000000000001",
    recipient_id: RECIPIENT,
    recipient_key_id: KEY_ID,
    ephemeral_public_key: PUB_KEY,
    ciphertext_bytes: 1024,
    duration_ms: 9000,
    subject: "math",
  }), deps);
  assert(nonV4.status === 400, "expected 400 for non-v4 share_id");

  const tooLarge = await handleVideoSharesRequest(makeRequest({
    action: "create",
    share_id: SHARE_ID,
    recipient_id: RECIPIENT,
    recipient_key_id: KEY_ID,
    ephemeral_public_key: PUB_KEY,
    ciphertext_bytes: 2_097_153,
    duration_ms: 9000,
    subject: "math",
  }), deps);
  assert(tooLarge.status === 400, "expected 400 for oversized ciphertext");

  const badKey = await handleVideoSharesRequest(makeRequest({
    action: "create",
    share_id: SHARE_ID,
    recipient_id: RECIPIENT,
    recipient_key_id: KEY_ID,
    ephemeral_public_key: "A" + "a".repeat(86),
    ciphertext_bytes: 1024,
    duration_ms: 9000,
    subject: "math",
  }), deps);
  assert(badKey.status === 400, "expected 400 for invalid public key");
});

Deno.test("create returns signed upload url and cancels on signed-url failure", async () => {
  const ok = await handleVideoSharesRequest(makeRequest({
    action: "create",
    share_id: SHARE_ID,
    recipient_id: RECIPIENT,
    recipient_key_id: KEY_ID,
    ephemeral_public_key: PUB_KEY,
    ciphertext_bytes: 1024,
    duration_ms: 9000,
    subject: "math",
  }), makeDeps());
  assert(ok.status === 200, "expected 200");
  const payload = await ok.json();
  assert(payload.ok === true && payload.upload_token === "tok", "expected upload payload");

  let cancelled = false;
  let markedDeleted = false;
  const failed = await handleVideoSharesRequest(makeRequest({
    action: "create",
    share_id: SHARE_ID,
    recipient_id: RECIPIENT,
    recipient_key_id: KEY_ID,
    ephemeral_public_key: PUB_KEY,
    ciphertext_bytes: 1024,
    duration_ms: 9000,
    subject: "math",
  }), makeDeps({
    createSignedUploadUrl: async () => ({ data: null, error: { message: "boom" } }),
    cancelShare: async () => {
      cancelled = true;
      return {
        data: { storage_path: `${SENDER}/${SHARE_ID}.bin`, storage_deleted_at: null, already_closed: false },
        error: null,
      };
    },
    markStorageDeleted: async () => {
      markedDeleted = true;
      return { data: 1, error: null };
    },
  }));
  assert(failed.status === 502 && cancelled && markedDeleted, "expected rollback on upload url failure");
});

Deno.test("commit, download, cancel, and idempotent confirm_received work end-to-end", async () => {
  const commit = await handleVideoSharesRequest(makeRequest({ action: "commit", share_id: SHARE_ID }), makeDeps());
  assert(commit.status === 200, "expected 200 commit");

  const download = await handleVideoSharesRequest(makeRequest({ action: "download", share_id: SHARE_ID }), makeDeps());
  assert(download.status === 200, "expected 200 download");
  const dlJson = await download.json();
  assert(dlJson.expires_in === 120 && dlJson.share.subject === "math", "expected download metadata");

  let removed = 0;
  let marked = 0;
  const confirm1 = await handleVideoSharesRequest(
    makeRequest({ action: "confirm_received", share_id: SHARE_ID }),
    makeDeps({
      removeStorageObjects: async () => { removed++; return { error: null }; },
      markStorageDeleted: async () => { marked++; return { data: 1, error: null }; },
    }),
  );
  const c1 = await confirm1.json();
  assert(confirm1.status === 200 && c1.cloud_deleted === true && removed === 1 && marked === 1, "expected cloud delete");

  const confirm2 = await handleVideoSharesRequest(
    makeRequest({ action: "confirm_received", share_id: SHARE_ID }),
    makeDeps({
      confirmReceived: async () => ({
        data: { storage_path: `${SENDER}/${SHARE_ID}.bin`, storage_deleted_at: "2026-12-23T13:16:00Z", already_consumed: true },
        error: null,
      }),
      removeStorageObjects: async () => { throw new Error("should not delete twice"); },
    }),
  );
  const c2 = await confirm2.json();
  assert(c2.already_consumed === true && c2.cloud_deleted === true, "expected idempotent confirm");

  const transientDeleteFail = await handleVideoSharesRequest(
    makeRequest({ action: "confirm_received", share_id: SHARE_ID }),
    makeDeps({
      removeStorageObjects: async () => ({ error: { message: "transient" } }),
      markStorageDeleted: async () => { throw new Error("must not mark deleted when remove fails"); },
    }),
  );
  const c3 = await transientDeleteFail.json();
  assert(transientDeleteFail.status === 200 && c3.cloud_deleted === false, "expected cloud_deleted false on transient failure");

  const cancel = await handleVideoSharesRequest(makeRequest({ action: "cancel", share_id: SHARE_ID }), makeDeps());
  assert(cancel.status === 200 && (await cancel.json()).cloud_deleted === true, "expected cancel ok");
});

Deno.test("maps domain errors to expected HTTP status codes", async () => {
  const cases: Array<[string, number]> = [
    ["not_friends", 403],
    ["recipient_key_missing", 409],
    ["recipient_key_mismatch", 409],
    ["sender_active_limit", 429],
    ["sender_daily_limit", 429],
    ["recipient_inbox_limit", 429],
    ["download_limit_exceeded", 429],
    ["share_not_found", 404],
    ["share_expired", 410],
    ["upload_expired", 410],
    ["share_not_available", 409],
    ["invalid_share_state", 409],
    ["upload_size_mismatch", 400],
  ];
  for (const [message, status] of cases) {
    const res = await handleVideoSharesRequest(
      makeRequest({ action: "download", share_id: SHARE_ID }),
      makeDeps({ authorizeDownload: async () => ({ data: null, error: { message } }) }),
    );
    assert(res.status === status, `expected ${status} for ${message}, got ${res.status}`);
  }
});
