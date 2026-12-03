import { describe, expect, test } from 'bun:test';
import { Database } from 'bun:sqlite';
import { runMigrations } from '../../src/database/migrate.ts';
import { persistPickedMedia } from '../../src/media/local-media.ts';
import {
  enqueueMediaUpload, listReadyMediaUploads, markMediaUploadUploading,
  markMediaUploadUploaded, markMediaUploadFailed, retryMediaUpload,
  cancelMediaUpload,
} from '../../src/media/upload-queue.repository.ts';

function createDatabaseAdapter() {
  const sqlite = new Database(':memory:');
  return {
    sqlite,
    execAsync: async (sql) => sqlite.exec(sql),
    getFirstAsync: async (sql, ...params) => sqlite.query(sql).get(...params) ?? null,
    getAllAsync: async (sql, ...params) => sqlite.query(sql).all(...params),
    runAsync: async (sql, ...params) => sqlite.query(sql).run(...params),
    withTransactionAsync: async (callback) => {
      sqlite.exec('BEGIN IMMEDIATE;');
      try { await callback(); sqlite.exec('COMMIT;'); }
      catch (error) { sqlite.exec('ROLLBACK;'); throw error; }
    },
    closeAsync: async () => sqlite.close(),
  };
}

describe('persistent media and upload queue', () => {
  test('copies picker cache media into durable app storage with a stable name', async () => {
    const files = new Map([['cache://picked/photo.jpg', { exists: true, name: 'photo.jpg', size: 1234 }]]);
    const fs = {
      ensureMediaDirectory: async () => {},
      inspect: async (uri) => files.get(uri) ?? { exists: false, name: '', size: null },
      copyToMediaDirectory: async (source, name) => {
        const uri = `document://priki-media/${name}`;
        files.set(uri, { ...files.get(source) });
        return uri;
      },
      delete: async (uri) => { files.delete(uri); },
    };
    const result = await persistPickedMedia(fs, {
      id: 'media_12345678', sourceUri: 'cache://picked/photo.jpg',
      mimeType: 'image/jpeg', fileName: 'photo.jpg',
    });
    expect(result.localUri).toBe('document://priki-media/media_12345678.jpg');
    expect(result.byteSize).toBe(1234);
    expect(files.get(result.localUri).exists).toBe(true);
  });

  test('rejects missing source files and unsafe media identifiers', async () => {
    const fs = {
      ensureMediaDirectory: async () => {},
      inspect: async () => ({ exists: false, name: '', size: null }),
      copyToMediaDirectory: async () => 'never',
      delete: async () => {},
    };
    await expect(persistPickedMedia(fs, {
      id: 'bad/id', sourceUri: 'cache://missing', mimeType: 'image/jpeg',
    })).rejects.toThrow('stable, URL-safe');
    await expect(persistPickedMedia(fs, {
      id: 'media_12345678', sourceUri: 'cache://missing', mimeType: 'image/jpeg',
    })).rejects.toThrow('no longer exists');
  });

  test('tracks upload lifecycle, retries, and terminal states', async () => {
    const db = createDatabaseAdapter();
    await runMigrations(db);
    await enqueueMediaUpload(db, {
      id: 'upload-1', entityType: 'memory', entityId: 'memory-1',
      localUri: 'file://documents/photo.jpg', destinationPath: 'couples/c1/memories/m1/photo.jpg',
      mimeType: 'image/jpeg', byteSize: 1234, maxAttempts: 2,
    }, '2026-12-03T10:00:00.000Z');
    expect(await listReadyMediaUploads(db)).toHaveLength(1);

    await markMediaUploadUploading(db, 'upload-1', '2026-12-03T10:01:00.000Z');
    await markMediaUploadFailed(db, 'upload-1', 'Network unavailable', '2026-12-03T10:02:00.000Z');
    await retryMediaUpload(db, 'upload-1', '2026-12-03T10:03:00.000Z');
    await markMediaUploadUploading(db, 'upload-1', '2026-12-03T10:04:00.000Z');
    await markMediaUploadUploaded(db, 'upload-1', '2026-12-03T10:05:00.000Z');

    const row = db.sqlite.query("SELECT status,attempt_count,uploaded_at FROM media_upload_queue WHERE id='upload-1'").get();
    expect(row.status).toBe('uploaded');
    expect(row.attempt_count).toBe(2);
    expect(row.uploaded_at).toBe('2026-12-03T10:05:00.000Z');
    await expect(markMediaUploadUploading(db, 'upload-1', 'later')).rejects.toThrow();
    db.sqlite.close();
  });

  test('enforces retry limits and cancellation only before upload starts', async () => {
    const db = createDatabaseAdapter();
    await runMigrations(db);
    await enqueueMediaUpload(db, {
      id: 'upload-2', entityType: 'love_note', entityId: 'note-1',
      localUri: 'file://documents/note.jpg', destinationPath: 'couples/c1/notes/n1/note.jpg',
      mimeType: 'image/jpeg', maxAttempts: 1,
    }, 'now');
    await markMediaUploadUploading(db, 'upload-2', 'now');
    await markMediaUploadFailed(db, 'upload-2', 'failed', 'now');
    await expect(retryMediaUpload(db, 'upload-2', 'now')).rejects.toThrow('exhausted its retry limit');

    await enqueueMediaUpload(db, {
      id: 'upload-3', entityType: 'profile', entityId: 'user-1',
      localUri: 'file://documents/avatar.jpg', destinationPath: 'profiles/u1/avatar.jpg',
      mimeType: 'image/jpeg',
    }, 'now');
    await cancelMediaUpload(db, 'upload-3', 'now');
    expect(db.sqlite.query("SELECT status FROM media_upload_queue WHERE id='upload-3'").get().status).toBe('cancelled');
    db.sqlite.close();
  });
});
