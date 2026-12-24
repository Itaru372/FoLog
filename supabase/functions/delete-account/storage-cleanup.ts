export const VIDEO_SHARE_BUCKET = "video-shares";
const CHUNK_SIZE = 100;

export interface UserVideoShareObject {
  id: string;
  storage_path: string;
}

export interface VideoShareCleanupStore {
  listUserShares(
    userId: string,
  ): Promise<{
    data: UserVideoShareObject[] | null;
    error: { code?: string; message?: string } | null;
  }>;
  removeObjects(
    paths: string[],
  ): Promise<{ error: { code?: string; message?: string } | null }>;
  recordCleanupAttempt(
    userId: string,
    shareIds: string[],
  ): Promise<{ error: { code?: string; message?: string } | null }>;
}

function isMissingSchemaObjectError(
  error: { code?: string; message?: string } | null,
): boolean {
  if (!error) return false;
  return (
    error.code === "42P01" ||
    error.code === "PGRST205" ||
    error.code === "42883" ||
    error.code === "PGRST202"
  );
}

export async function deleteUserVideoShareObjects(
  store: VideoShareCleanupStore,
  userId: string,
): Promise<{ ok: boolean; deleted: number }> {
  const listed = await store.listUserShares(userId);
  if (listed.error) {
    if (isMissingSchemaObjectError(listed.error)) {
      return { ok: true, deleted: 0 };
    }
    return { ok: false, deleted: 0 };
  }

  const idsByPath = new Map<string, string[]>();
  for (const row of listed.data ?? []) {
    if (row.storage_path.length === 0) continue;
    const existing = idsByPath.get(row.storage_path) ?? [];
    if (row.id.length > 0 && !existing.includes(row.id)) {
      existing.push(row.id);
    }
    idsByPath.set(row.storage_path, existing);
  }

  const paths = [...idsByPath.keys()];
  if (paths.length === 0) return { ok: true, deleted: 0 };

  let deleted = 0;
  for (let i = 0; i < paths.length; i += CHUNK_SIZE) {
    const chunkPaths = paths.slice(i, i + CHUNK_SIZE);
    const removed = await store.removeObjects(chunkPaths);
    if (removed.error) {
      return { ok: false, deleted };
    }
    const chunkIds = [
      ...new Set(chunkPaths.flatMap((path) => idsByPath.get(path) ?? [])),
    ];
    if (chunkIds.length > 0) {
      const recorded = await store.recordCleanupAttempt(userId, chunkIds);
      if (recorded.error && !isMissingSchemaObjectError(recorded.error)) {
        return { ok: false, deleted };
      }
    }
    deleted += chunkPaths.length;
  }

  return { ok: true, deleted };
}
