import { describe, expect, test } from 'bun:test';
import { Database } from 'bun:sqlite';
import { runMigrations } from '../../src/database/migrate.ts';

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
      try {
        await callback();
        sqlite.exec('COMMIT;');
      } catch (error) {
        sqlite.exec('ROLLBACK;');
        throw error;
      }
    },
    closeAsync: async () => sqlite.close(),
  };
}

describe('local SQLite migrations', () => {
  test('applies all four migrations and records their versions', async () => {
    const database = createDatabaseAdapter();

    const applied = await runMigrations(database);

    expect(applied.map((migration) => migration.version)).toEqual([1, 2, 3, 4]);
    expect(applied.map((migration) => migration.name)).toEqual([
      'initial_schema',
      'feature_data',
      'sync_foundation',
      'media_upload_queue',
    ]);

    const tables = database.sqlite
      .query("SELECT name FROM sqlite_master WHERE type = 'table'")
      .all()
      .map((row) => row.name);

    for (const table of [
      'profiles',
      'couples',
      'couple_members',
      'important_dates',
      'meetings',
      'memories',
      'love_notes',
      'daily_answers',
      'affection_events',
      'notifications',
      'sync_outbox',
      'sync_conflicts',
      'sync_tombstones',
      'media_upload_queue',
    ]) {
      expect(tables).toContain(table);
    }

    expect(database.sqlite.query('PRAGMA foreign_keys;').get().foreign_keys).toBe(1);
    database.sqlite.close();
  });

  test('is idempotent when the same migration history is applied twice', async () => {
    const database = createDatabaseAdapter();

    await runMigrations(database);
    const secondRun = await runMigrations(database);

    expect(secondRun).toHaveLength(4);
    expect(database.sqlite.query('SELECT COUNT(*) AS count FROM schema_migrations').get().count).toBe(4);
    database.sqlite.close();
  });

  test('rolls back a migration when its SQL fails before the ledger insert', async () => {
    const database = createDatabaseAdapter();
    const migrations = [{
      version: 1,
      name: 'deliberately_broken',
      up: async (db) => {
        await db.execAsync('CREATE TABLE should_rollback (id TEXT PRIMARY KEY);');
        await db.execAsync('THIS IS NOT VALID SQL;');
      },
    }];

    await expect(runMigrations(database, migrations)).rejects.toThrow();

    const table = database.sqlite
      .query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'should_rollback'")
      .get();
    const ledgerCount = database.sqlite
      .query('SELECT COUNT(*) AS count FROM schema_migrations')
      .get().count;

    expect(table).toBeNull();
    expect(ledgerCount).toBe(0);
    database.sqlite.close();
  });

  test('enforces foreign keys on the initialized connection', async () => {
    const database = createDatabaseAdapter();
    await runMigrations(database);

    expect(() => database.sqlite.query(
      "INSERT INTO couple_members (couple_id, user_id, joined_at, updated_at) VALUES ('missing-couple', 'missing-user', 'now', 'now')",
    ).run()).toThrow();

    database.sqlite.close();
  });
});
