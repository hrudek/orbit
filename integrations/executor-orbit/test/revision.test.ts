import assert from "node:assert/strict";
import { test } from "node:test";
import { baseRevisionConflict, pageChanges } from "../revision.js";

test("a put without baseRevision is never a conflict", () => {
  assert.equal(baseRevisionConflict("a", { revision: 9, deleted: false }, undefined), undefined);
  assert.equal(baseRevisionConflict("a", undefined, undefined), undefined);
});

test("baseRevision must match the stored revision of a live mini-app", () => {
  assert.equal(baseRevisionConflict("a", { revision: 9, deleted: false }, 9), undefined);
  const message = baseRevisionConflict("a", { revision: 9, deleted: false }, 4);
  assert.match(message ?? "", /^MINIAPP_CONFLICT: "a" is at revision 9, not baseRevision 4\./);
  assert.match(baseRevisionConflict("a", { revision: 9, deleted: false }, 0) ?? "", /MINIAPP_CONFLICT/);
});

test("a new or deleted mini-app accepts 0, and a deleted one its deletion revision", () => {
  assert.equal(baseRevisionConflict("a", undefined, 0), undefined);
  assert.equal(baseRevisionConflict("a", { revision: 7, deleted: true }, 0), undefined);
  assert.equal(baseRevisionConflict("a", { revision: 7, deleted: true }, 7), undefined);
  assert.match(baseRevisionConflict("a", { revision: 7, deleted: true }, 5) ?? "", /deleted at revision 7, not baseRevision 5/);
  assert.match(baseRevisionConflict("a", undefined, 3) ?? "", /is at revision 0, not baseRevision 3/);
});

test("pageChanges delivers everything in one page when it fits", () => {
  const changes = [{ revision: 3 }, { revision: 5 }];
  assert.deepEqual(pageChanges(changes, () => 10, 9, 100), { page: changes, cursor: 9, hasMore: false });
  assert.deepEqual(pageChanges([], () => 10, 9, 100), { page: [], cursor: 9, hasMore: false });
});

test("pageChanges cuts by bytes, resumes at the last delivered revision and always makes progress", () => {
  const changes = [{ revision: 1 }, { revision: 2 }, { revision: 4 }];
  assert.deepEqual(pageChanges(changes, () => 40, 4, 100), { page: changes.slice(0, 2), cursor: 2, hasMore: true });
  assert.deepEqual(pageChanges(changes.slice(2), () => 40, 4, 100), { page: [changes[2]], cursor: 4, hasMore: false });
  assert.deepEqual(pageChanges(changes, () => 500, 4, 100), { page: [changes[0]], cursor: 1, hasMore: true });
});

test("pageChanges reads at most one change past the page", () => {
  let read = 0;
  function* changes() {
    for (let revision = 1; revision <= 100; revision++) {
      read += 1;
      yield { revision };
    }
  }
  const { page, cursor, hasMore } = pageChanges(changes(), () => 40, 100, 100);
  assert.deepEqual({ size: page.length, cursor, hasMore, read }, { size: 2, cursor: 2, hasMore: true, read: 3 });
});
