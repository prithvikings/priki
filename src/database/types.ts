import type * as SQLite from 'expo-sqlite';

export type AppDatabase = SQLite.SQLiteDatabase;

export interface DatabaseMigration {
  /** Positive, monotonically increasing schema version. */
  version: number;
  /** Stable identifier stored with the applied migration. */
  name: string;
  /** Static SQL only. User input must never be interpolated here. */
  up: (database: AppDatabase) => Promise<void>;
}

export interface AppliedMigration {
  version: number;
  name: string;
  applied_at: string;
}

export class DatabaseInitializationError extends Error {
  readonly cause: unknown;

  constructor(message: string, cause: unknown) {
    super(message);
    this.name = 'DatabaseInitializationError';
    this.cause = cause;
  }
}
