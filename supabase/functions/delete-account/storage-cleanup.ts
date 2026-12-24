export const VIDEO_SHARE_BUCKET = "video-shares";
const CHUNK_SIZE = 100;

export interface VideoShareCleanupStore {
  listUserStoragePaths(
    userId: string,
  ): Promise<{
    data: string[] | null;
    error: { code?: string; message?: string } | null;
  }>;
  removeObjects(
    paths: string[],
  ): Promise<{ error: { code?: string; message?: string } | null }>;
}

function isMissingRelationError(
  error: { code?: string; message?: string } | null,
): boolean {
  if (!error) return false;
  return error.code === "42P01" || error.code === "PGRST205";
}

export async function deleteUserVideoShareObjects(
  store: VideoShareCleanupStore,
  userId: string,
): Promise<{ ok: boolean; deleted: number }> {
  const listed = await store.listUserStoragePaths(userId);
  if (listed.error) {
    if (isMissingRelationError(listed.error)) {
      return { ok: true, deleted: 0 };
    }
    return { ok: false, deleted: 0 };
  }

  const paths = [...new Set((listed.data ?? []).filter((p) => p.length > 0))];
  if (paths.length === 0) return { ok: true, deleted: 0 };

  let deleted = 0;
  for (let i = 0; i < paths.length; i += CHUNK_SIZE) {
    const chunk = paths.slice(i, i + CHUNK_SIZE);
    const removed = await store.removeObjects(chunk);
    if (removed.error) {
      return { ok: false, deleted };
    }
    deleted += chunk.length;
  }

  return { ok: true, deleted };
}
