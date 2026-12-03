import { Directory, File, Paths } from 'expo-file-system';
import type { MediaFileSystem } from './local-media';

const MEDIA_DIRECTORY_NAME = 'priki-media';

export const expoMediaFileSystem: MediaFileSystem = {
  async ensureMediaDirectory() {
    const directory = new Directory(Paths.document, MEDIA_DIRECTORY_NAME);
    if (!directory.exists) directory.create({ idempotent: true, intermediates: true });
  },
  async inspect(uri) {
    const file = new File(uri);
    return {
      exists: file.exists,
      name: file.name,
      size: file.size,
    };
  },
  async copyToMediaDirectory(sourceUri, fileName) {
    const directory = new Directory(Paths.document, MEDIA_DIRECTORY_NAME);
    if (!directory.exists) directory.create({ idempotent: true, intermediates: true });
    const source = new File(sourceUri);
    const destination = new File(directory, fileName);
    await source.copy(destination);
    if (!destination.exists) throw new Error('File copy completed without a destination file.');
    return destination.uri;
  },
  async delete(uri) {
    const file = new File(uri);
    if (file.exists) file.delete();
  },
};
