-- One row per mini-app id. A deleted mini-app keeps its row (deleted = 1, manifest NULL) so
-- miniapps.changes can tell the phone to remove it.
CREATE TABLE miniapps (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  version INTEGER NOT NULL,
  manifest TEXT,
  source TEXT NOT NULL,
  revision INTEGER NOT NULL,
  updated_at TEXT NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX miniapps_revision ON miniapps (revision);
