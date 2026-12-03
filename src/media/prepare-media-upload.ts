import type { AppDatabase } from '../database/types';
import { enqueueMediaUpload } from './upload-queue.repository';
import { persistPickedMedia, type MediaFileSystem, type PersistPickedMediaInput } from './local-media';
import type { EnqueueMediaUploadInput } from './types';

type PrepareMediaUploadInput = PersistPickedMediaInput
  & Omit<EnqueueMediaUploadInput, 'localUri' | 'mimeType' | 'byteSize'>;

export async function prepareMediaUpload(
  db: AppDatabase,
  fileSystem: MediaFileSystem,
  input: PrepareMediaUploadInput,
  now: string,
): Promise<{ localUri: string; uploadId: string }> {
  const persisted = await persistPickedMedia(fileSystem, {
    id: input.id,
    sourceUri: input.sourceUri,
    mimeType: input.mimeType,
    fileName: input.fileName,
  });

  try {
    await enqueueMediaUpload(db, {
      id: input.id,
      entityType: input.entityType,
      entityId: input.entityId,
      localUri: persisted.localUri,
      destinationPath: input.destinationPath,
      mimeType: persisted.mimeType,
      byteSize: persisted.byteSize,
      width: input.width,
      height: input.height,
      maxAttempts: input.maxAttempts,
    }, now);
  } catch (error) {
    await fileSystem.delete(persisted.localUri).catch(() => undefined);
    throw error;
  }

  return { localUri: persisted.localUri, uploadId: input.id };
}
