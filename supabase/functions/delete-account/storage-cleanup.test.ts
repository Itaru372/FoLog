import { deleteUserVideoShareObjects } from "./storage-cleanup.ts";

function assert(condition: boolean, message: string) {
  if (!condition) throw new Error(message);
}

Deno.test("treats missing video_shares table as a no-op", async () => {
  const result = await deleteUserVideoShareObjects({
    listUserShares: async () => ({
      data: null,
      error: { code: "42P01", message: "relation does not exist" },
    }),
    removeObjects: async () => {
      throw new Error("should not be called");
    },
    recordCleanupAttempt: async () => {
      throw new Error("should not be called");
    },
  }, "user-1");
  assert(result.ok && result.deleted === 0, "expected ok no-op");
});

Deno.test("removes user video share objects and records cleanup attempts in chunks of 100", async () => {
  const shares = Array.from({ length: 125 }, (_, i) => ({
    id: `share-${i}`,
    storage_path: `sender/${i}.bin`,
  }));
  const removeCalls: number[] = [];
  const recordedCalls: { userId: string; shareIds: string[] }[] = [];
  const result = await deleteUserVideoShareObjects({
    listUserShares: async () => ({
      data: [...shares, shares[0]],
      error: null,
    }),
    removeObjects: async (chunk) => {
      removeCalls.push(chunk.length);
      return { error: null };
    },
    recordCleanupAttempt: async (userId, shareIds) => {
      recordedCalls.push({ userId, shareIds });
      return { error: null };
    },
  }, "user-1");
  assert(result.ok, "expected ok");
  assert(result.deleted === 125, `expected 125 deleted, got ${result.deleted}`);
  assert(
    removeCalls.length === 2 && removeCalls[0] === 100 && removeCalls[1] === 25,
    "expected remove chunks 100 and 25",
  );
  assert(
    recordedCalls.length === 2 &&
      recordedCalls[0].userId === "user-1" &&
      recordedCalls[0].shareIds.length === 100 &&
      recordedCalls[0].shareIds[0] === "share-0" &&
      recordedCalls[0].shareIds[99] === "share-99" &&
      recordedCalls[1].userId === "user-1" &&
      recordedCalls[1].shareIds.length === 25 &&
      recordedCalls[1].shareIds[0] === "share-100" &&
      recordedCalls[1].shareIds[24] === "share-124",
    "expected recordCleanupAttempt chunks to match removed shares",
  );
});

Deno.test("treats missing recordCleanupAttempt RPC as backwards-compatible no-op", async () => {
  for (const code of ["42883", "PGRST202"]) {
    const result = await deleteUserVideoShareObjects({
      listUserShares: async () => ({
        data: [{ id: "share-1", storage_path: "sender/1.bin" }],
        error: null,
      }),
      removeObjects: async () => ({ error: null }),
      recordCleanupAttempt: async () => ({
        error: { code, message: "function does not exist" },
      }),
    }, "user-1");
    assert(result.ok && result.deleted === 1, `expected ok for ${code}`);
  }
});

Deno.test("fails when listing, removing, or recording cleanup fails", async () => {
  const listFail = await deleteUserVideoShareObjects({
    listUserShares: async () => ({
      data: null,
      error: { code: "50000", message: "db error" },
    }),
    removeObjects: async () => ({ error: null }),
    recordCleanupAttempt: async () => ({ error: null }),
  }, "user-1");
  assert(!listFail.ok, "expected list failure");

  const removeFail = await deleteUserVideoShareObjects({
    listUserShares: async () => ({
      data: [{ id: "share-1", storage_path: "sender/1.bin" }],
      error: null,
    }),
    removeObjects: async () => ({ error: { message: "storage unavailable" } }),
    recordCleanupAttempt: async () => {
      throw new Error("should not record after remove failure");
    },
  }, "user-1");
  assert(!removeFail.ok, "expected remove failure");

  const recordFail = await deleteUserVideoShareObjects({
    listUserShares: async () => ({
      data: [{ id: "share-1", storage_path: "sender/1.bin" }],
      error: null,
    }),
    removeObjects: async () => ({ error: null }),
    recordCleanupAttempt: async () => ({
      error: { code: "50000", message: "db write failed" },
    }),
  }, "user-1");
  assert(!recordFail.ok, "expected record failure");
});
