import type { AppDatabase, AppliedMigration, DatabaseMigration } from './types';
import { DatabaseInitializationError } from './types';
import { migrations as registeredMigrations } from './migrations';

const MIGRATION_TABLE_SQL = `
  CREATE TABLE IF NOT EXISTS schema_migrations (
    version INTEGER PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    applied_at TEXT NOT NULL
  );
`;

function validateMigrations(items: readonly DatabaseMigration[]): void {
  let previousVersion = 0;
  const names = new Set<string>();

  for (const migration of items) {
    if (!Number.isSafeInteger(migration.version) || migration.version <= previousVersion) {
      throw new Error(
        `Invalid migration order: version ${migration.version} must be a positive, strictly increasing integer.`,
      );
    }
    if (!migration.name.trim() || names.has(migration.name)) {
      throw new Error(`Invalid or duplicate migration name: "${migration.name}".`);
    }
    names.add(migration.name);
    previousVersion = migration.version;
  }
}

/**
 * Creates the migration ledger and applies pending migrations in order.
 * Each migration and its ledger insert commit or roll back together.
 */
export async function runMigrations(
  database: AppDatabase,
  items: readonly DatabaseMigration[] = registeredMigrations,
): Promise<AppliedMigration[]> {
  try {
    validateMigrations(items);

    // Foreign-key enforcement is connection-scoped and must be enabled
    // before any transaction begins.
    await database.execAsync('PRAGMA foreign_keys = ON;');
    const foreignKeys = await database.getFirstAsync<{ foreign_keys: number }>(
      'PRAGMA foreign_keys;',
    );
    if (foreignKeys?.foreign_keys !== 1) {
      throw new Error('SQLite foreign-key enforcement could not be enabled.');
    }

    await database.execAsync(MIGRATION_TABLE_SQL);

    const applied = await database.getAllAsync<AppliedMigration>(
      'SELECT version, name, applied_at FROM schema_migrations ORDER BY version ASC;',
    );
    const appliedByVersion = new Map(applied.map((item) => [item.version, item]));

    for (const migration of items) {
      const existing = appliedByVersion.get(migration.version);
      if (existing) {
        if (existing.name !== migration.name) {
          throw new Error(
            `Migration history mismatch at version ${migration.version}: expected "${migration.name}", found "${existing.name}".`,
          );
        }
        continue;
      }

      const laterApplied = applied.find((item) => item.version > migration.version);
      if (laterApplied) {
        throw new Error(
          `Migration history has a gap: version ${migration.version} is missing before applied version ${laterApplied.version}.`,
        );
      }

      await database.withTransactionAsync(async () => {
        await migration.up(database);
        await database.runAsync(
          'INSERT INTO schema_migrations (version, name, applied_at) VALUES (?, ?, ?);',
          migration.version,
          migration.name,
          new Date().toISOString(),
        );
      });
    }

    return database.getAllAsync<AppliedMigration>(
      'SELECT version, name, applied_at FROM schema_migrations ORDER BY version ASC;',
    );
  } catch (error) {
    if (error instanceof DatabaseInitializationError) throw error;
    throw new DatabaseInitializationError(
      'Unable to initialize the local database or apply its migrations. A migration is recorded only after its SQL transaction commits.',
      error,
    );
  }
}
