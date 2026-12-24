import { deleteUserVideoShareObjects } from "./storage-cleanup.ts";

function assert(condition: boolean, message: string) {
  if (!condition) throw new Error(message);
}

Deno.test("treats missing video_shares table as a no-op", async () => {
  const result = await deleteUserVideoShareObjects({
    listUserStoragePaths: async () => ({
      data: null,
      error: { code: "42P01", message: "relation does not exist" },
    }),
    removeObjects: async () => {
      throw new Error("should not be called");
    },
  }, "user-1");
  assert(result.ok && result.deleted === 0, "expected ok no-op");
});

Deno.test("removes user video share objects in chunks of 100", async () => {
  const paths = Array.from({ length: 125 }, (_, i) => `sender/${i}.bin`);
  const calls: number[] = [];
  const result = await deleteUserVideoShareObjects({
    listUserStoragePaths: async () => ({
      data: [...paths, paths[0]],
      error: null,
    }),
    removeObjects: async (chunk) => {
      calls.push(chunk.length);
      return { error: null };
    },
  }, "user-1");
  assert(result.ok, "expected ok");
  assert(result.deleted === 125, `expected 125 deleted, got ${result.deleted}`);
  assert(calls.length === 2 && calls[0] === 100 && calls[1] === 25, "expected chunks 100 and 25");
});

Deno.test("fails when listing or removing objects fails", async () => {
  const listFail = await deleteUserVideoShareObjects({
    listUserStoragePaths: async () => ({
      data: null,
      error: { code: "50000", message: "db error" },
    }),
    removeObjects: async () => ({ error: null }),
  }, "user-1");
  assert(!listFail.ok, "expected list failure");

  const removeFail = await deleteUserVideoShareObjects({
    listUserStoragePaths: async () => ({
      data: ["sender/1.bin"],
      error: null,
    }),
    removeObjects: async () => ({ error: { message: "storage unavailable" } }),
  }, "user-1");
  assert(!removeFail.ok, "expected remove failure");
});
