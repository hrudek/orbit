/** The stored row a `put` with `baseRevision` is checked against: its revision and whether it is deleted. */
export type StoredRevision = { revision: number; deleted: boolean };

/**
 * Optimistic concurrency for `put`: `baseRevision` is the revision the caller last saw of this
 * mini-app, 0 when it saw none. A deleted row counts as absent (0) or as its deletion revision.
 * Returns the conflict message, or undefined when the put may go ahead (always without `baseRevision`).
 */
export function baseRevisionConflict(id: string, stored: StoredRevision | undefined, baseRevision: number | undefined): string | undefined {
  if (baseRevision === undefined) return undefined;
  const current = stored && !stored.deleted ? stored.revision : 0;
  if (baseRevision === current || (stored?.deleted && baseRevision === stored.revision)) return undefined;
  const state = stored?.deleted ? `deleted at revision ${stored.revision}` : `at revision ${current}`;
  return `MINIAPP_CONFLICT: "${id}" is ${state}, not baseRevision ${baseRevision}. ` +
    "Read it again (get or changes), merge your change and put it with the current revision.";
}

/** A page of the change feed is cut after this many bytes of serialized changes (the phone does not page yet, so this is large) (at least one change always goes out). */
export const changesPageBytes = 4 * 1024 * 1024;

/**
 * Takes changes in revision order until the next one would pass `limit` bytes. `cursor` is the revision to
 * pass as `sinceRevision` next: the last delivered revision when `hasMore`, else `storeRevision`.
 */
export function pageChanges<T extends { revision: number }>(
  changes: T[], sizeOf: (change: T) => number, storeRevision: number, limit = changesPageBytes,
): { page: T[]; cursor: number; hasMore: boolean } {
  let bytes = 0;
  let count = 0;
  for (const change of changes) {
    const size = sizeOf(change);
    if (count > 0 && bytes + size > limit) break;
    bytes += size;
    count += 1;
  }
  const page = changes.slice(0, count);
  const hasMore = count < changes.length;
  return { page, cursor: hasMore ? page[page.length - 1].revision : storeRevision, hasMore };
}

const encoder = new TextEncoder();
/** UTF-8 byte length; `Buffer` is not available in Executor's Workers runtime. */
export const utf8Bytes = (text: string): number => encoder.encode(text).length;
