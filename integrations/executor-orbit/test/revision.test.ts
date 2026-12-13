import assert from "node:assert/strict";
import { test } from "node:test";
import { baseRevisionConflict } from "../revision.js";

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
