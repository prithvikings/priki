import type { MediaFileMetadata } from './types';

export interface MediaFileSystem {
  ensureMediaDirectory(): Promise<void>;
  inspect(uri: string): Promise<MediaFileMetadata>;
  copyToMediaDirectory(sourceUri: string, fileName: string): Promise<string>;
  delete(uri: string): Promise<void>;
}

export interface PersistPickedMediaInput {
  id: string;
  sourceUri: string;
  mimeType: string;
  fileName?: string | null;
}

function safeExtension(fileName: string | null | undefined): string {
  const extension = fileName?.split('.').pop()?.toLowerCase();
  if (extension && /^[a-z0-9]{1,10}$/.test(extension)) return extension;
  return 'bin';
}

export async function persistPickedMedia(
  fileSystem: MediaFileSystem,
  input: PersistPickedMediaInput,
): Promise<{ localUri: string; mimeType: string; byteSize: number }> {
  if (!/^[a-zA-Z0-9_-]{8,128}$/.test(input.id)) {
    throw new Error('Media ID must be a stable, URL-safe identifier.');
  }
  if (!input.sourceUri.trim()) throw new Error('A source media URI is required.');
  if (!input.mimeType.trim()) throw new Error('A media MIME type is required.');

  const source = await fileSystem.inspect(input.sourceUri);
  if (!source.exists) throw new Error('The selected media file no longer exists.');

  await fileSystem.ensureMediaDirectory();
  const extension = safeExtension(input.fileName ?? source.name);
  const localUri = await fileSystem.copyToMediaDirectory(
    input.sourceUri,
    `${input.id}.${extension}`,
  );
  const persisted = await fileSystem.inspect(localUri);
  if (!persisted.exists) throw new Error('The selected media could not be persisted.');
  return {
    localUri,
    mimeType: input.mimeType,
    byteSize: persisted.size ?? source.size ?? 0,
  };
}
