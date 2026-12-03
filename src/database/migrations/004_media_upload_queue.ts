import type { DatabaseMigration } from '../types';

const sql = `
  CREATE TABLE media_upload_queue (
    id TEXT PRIMARY KEY NOT NULL,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('memory', 'love_note', 'profile')),
    entity_id TEXT NOT NULL,
    local_uri TEXT NOT NULL,
    destination_path TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    byte_size INTEGER,
    width INTEGER,
    height INTEGER,
    status TEXT NOT NULL DEFAULT 'queued'
      CHECK (status IN ('queued', 'uploading', 'uploaded', 'failed', 'cancelled')),
    attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
    max_attempts INTEGER NOT NULL DEFAULT 5 CHECK (max_attempts BETWEEN 1 AND 20),
    last_error TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    uploaded_at TEXT
  );
  CREATE INDEX media_upload_queue_ready_idx ON media_upload_queue(status, created_at);
  CREATE INDEX media_upload_queue_entity_idx ON media_upload_queue(entity_type, entity_id);
`;

export const mediaUploadQueueMigration: DatabaseMigration = {
  version: 4,
  name: 'media_upload_queue',
  up: async (database) => database.execAsync(sql),
};
