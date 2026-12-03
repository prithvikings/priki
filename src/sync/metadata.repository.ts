import type { AppDatabase } from '../database/types';

export async function getSyncMetadata(
  database: AppDatabase,
  key: string,
): Promise<string | null> {
  const row = await database.getFirstAsync<{ value: string }>(
    'SELECT value FROM sync_metadata WHERE key = ?;',
    key,
  );
  return row?.value ?? null;
}

export async function setSyncMetadata(
  database: AppDatabase,
  key: string,
  value: string,
  updatedAt: string,
): Promise<void> {
  await database.runAsync(
    `INSERT INTO sync_metadata (key, value, updated_at)
     VALUES (?, ?, ?)
     ON CONFLICT(key) DO UPDATE SET
       value = excluded.value,
       updated_at = excluded.updated_at;`,
    key,
    value,
    updatedAt,
  );
}
