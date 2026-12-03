import type { DatabaseMigration } from '../types';

const sql = `
  CREATE TABLE sync_metadata (
    key TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL,
    updated_at TEXT NOT NULL
  );

  CREATE TABLE sync_outbox (
    operation_id TEXT PRIMARY KEY NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL CHECK (operation IN ('create', 'update', 'delete')),
    payload_json TEXT NOT NULL CHECK (json_valid(payload_json)),
    base_version INTEGER,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'failed', 'blocked')),
    attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    last_error TEXT
  );
  CREATE INDEX sync_outbox_pending_idx ON sync_outbox(status, created_at);
  CREATE INDEX sync_outbox_entity_idx ON sync_outbox(entity_type, entity_id, created_at);

  CREATE TABLE sync_conflicts (
    id TEXT PRIMARY KEY NOT NULL,
    operation_id TEXT REFERENCES sync_outbox(operation_id) ON DELETE SET NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    local_payload_json TEXT NOT NULL CHECK (json_valid(local_payload_json)),
    remote_payload_json TEXT NOT NULL CHECK (json_valid(remote_payload_json)),
    local_version INTEGER,
    remote_version INTEGER,
    resolution TEXT NOT NULL DEFAULT 'unresolved'
      CHECK (resolution IN ('unresolved', 'local_wins', 'remote_wins', 'merged', 'discarded')),
    created_at TEXT NOT NULL,
    resolved_at TEXT
  );
  CREATE INDEX sync_conflicts_entity_idx ON sync_conflicts(entity_type, entity_id, created_at DESC);

  CREATE TABLE sync_tombstones (
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    deleted_at TEXT NOT NULL,
    server_version INTEGER,
    operation_id TEXT,
    PRIMARY KEY (entity_type, entity_id)
  );

  CREATE TABLE sync_entity_versions (
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    server_version INTEGER NOT NULL CHECK (server_version >= 0),
    local_version INTEGER NOT NULL CHECK (local_version >= 0),
    server_updated_at TEXT,
    local_updated_at TEXT NOT NULL,
    PRIMARY KEY (entity_type, entity_id)
  );
`;

export const syncFoundationMigration: DatabaseMigration = {
  version: 3,
  name: 'sync_foundation',
  up: async (database) => database.execAsync(sql),
};
