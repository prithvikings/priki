import type { AppDatabase } from '../database/types';
import type { EnqueueMediaUploadInput, MediaUploadQueueRow } from './types';

export async function enqueueMediaUpload(
  db: AppDatabase,
  input: EnqueueMediaUploadInput,
  now: string,
): Promise<void> {
  if (!input.id.trim() || !input.entityId.trim() || !input.localUri.trim() || !input.destinationPath.trim()) {
    throw new Error('Media upload ID, entity, local URI, and destination path are required.');
  }
  if (!input.mimeType.trim()) throw new Error('Media upload MIME type is required.');
  if (input.maxAttempts !== undefined && (!Number.isInteger(input.maxAttempts) || input.maxAttempts < 1 || input.maxAttempts > 20)) {
    throw new Error('Media upload maxAttempts must be an integer between 1 and 20.');
  }
  for (const [name, value] of [['byteSize', input.byteSize], ['width', input.width], ['height', input.height]] as const) {
    if (value != null && (!Number.isInteger(value) || value < 0)) {
      throw new Error(`Media upload ${name} must be a non-negative integer.`);
    }
  }

  await db.runAsync(
    `INSERT INTO media_upload_queue (
      id,entity_type,entity_id,local_uri,destination_path,mime_type,byte_size,width,height,
      status,attempt_count,max_attempts,created_at,updated_at
    ) VALUES (?,?,?,?,?,?,?,?,?,'queued',0,?,?,?);`,
    input.id, input.entityType, input.entityId, input.localUri, input.destinationPath,
    input.mimeType, input.byteSize ?? null, input.width ?? null, input.height ?? null,
    input.maxAttempts ?? 5, now, now,
  );
}

export async function listReadyMediaUploads(
  db: AppDatabase,
  limit = 20,
): Promise<MediaUploadQueueRow[]> {
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
    throw new Error('Media upload page size must be an integer between 1 and 100.');
  }
  return db.getAllAsync<MediaUploadQueueRow>(
    `SELECT * FROM media_upload_queue
     WHERE status='queued' AND attempt_count < max_attempts
     ORDER BY created_at ASC,id ASC LIMIT ?;`,
    limit,
  );
}

export async function markMediaUploadUploading(db: AppDatabase, id: string, now: string): Promise<void> {
  const result = await db.runAsync(
    `UPDATE media_upload_queue SET status='uploading',attempt_count=attempt_count+1,updated_at=?
     WHERE id=? AND status='queued' AND attempt_count < max_attempts;`,
    now, id,
  );
  if (result.changes === 0) throw new Error('Media upload is not queued or has exhausted its retry limit.');
}

export async function markMediaUploadUploaded(db: AppDatabase, id: string, now: string): Promise<void> {
  const result = await db.runAsync(
    `UPDATE media_upload_queue SET status='uploaded',uploaded_at=?,updated_at=?,last_error=NULL
     WHERE id=? AND status='uploading';`,
    now, now, id,
  );
  if (result.changes === 0) throw new Error('Only an uploading media item can be marked uploaded.');
}

export async function markMediaUploadFailed(db: AppDatabase, id: string, error: string, now: string): Promise<void> {
  const result = await db.runAsync(
    `UPDATE media_upload_queue SET status='failed',last_error=?,updated_at=?
     WHERE id=? AND status='uploading';`,
    error.slice(0, 1000), now, id,
  );
  if (result.changes === 0) throw new Error('Only an uploading media item can be marked failed.');
}

export async function retryMediaUpload(db: AppDatabase, id: string, now: string): Promise<void> {
  const result = await db.runAsync(
    `UPDATE media_upload_queue SET status='queued',last_error=NULL,updated_at=?
     WHERE id=? AND status='failed' AND attempt_count < max_attempts;`,
    now, id,
  );
  if (result.changes === 0) throw new Error('Media upload cannot be retried or has exhausted its retry limit.');
}

export async function cancelMediaUpload(db: AppDatabase, id: string, now: string): Promise<void> {
  const result = await db.runAsync(
    `UPDATE media_upload_queue SET status='cancelled',updated_at=?
     WHERE id=? AND status IN ('queued','failed');`,
    now, id,
  );
  if (result.changes === 0) throw new Error('Only queued or failed media uploads can be cancelled.');
}

export async function deleteMediaUploadRecord(db: AppDatabase, id: string): Promise<void> {
  const result = await db.runAsync(
    `DELETE FROM media_upload_queue WHERE id=? AND status IN ('uploaded','cancelled');`,
    id,
  );
  if (result.changes === 0) throw new Error('Only uploaded or cancelled media records can be removed.');
}
