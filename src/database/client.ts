import * as SQLite from 'expo-sqlite';
import { runMigrations } from './migrate';
import type { AppDatabase } from './types';
import { DatabaseInitializationError } from './types';

const DATABASE_NAME = 'priki.db';

let databasePromise: Promise<AppDatabase> | null = null;

/**
 * Returns the single initialized application database connection.
 * Concurrent callers share one open/migration operation.
 */
export function getDatabase(): Promise<AppDatabase> {
  if (!databasePromise) {
    databasePromise = (async () => {
      let database: AppDatabase | null = null;
      try {
        database = await SQLite.openDatabaseAsync(DATABASE_NAME);
        await database.execAsync('PRAGMA journal_mode = WAL;');
        await runMigrations(database);
        return database;
      } catch (error) {
        if (database) await database.closeAsync().catch(() => undefined);
        throw new DatabaseInitializationError(
          'Priki local storage could not be opened. Inspect the original database error before attempting destructive recovery.',
          error,
        );
      }
    })().catch((error: unknown) => {
      // Permit retry after a transient open or migration failure.
      databasePromise = null;
      throw error;
    });
  }

  return databasePromise;
}

/** Test/dev lifecycle hook; production code should not close the singleton. */
export async function closeDatabaseForTests(): Promise<void> {
  const pendingDatabase = databasePromise;
  databasePromise = null;
  if (pendingDatabase) {
    const database = await pendingDatabase;
    await database.closeAsync();
  }
}
