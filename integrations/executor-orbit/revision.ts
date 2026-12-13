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
