import { describe, expect, test } from 'bun:test';
import { Database } from 'bun:sqlite';
import { runMigrations } from '../../src/database/migrate.ts';
import { commitLocalMutation } from '../../src/sync/outbox.repository.ts';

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

  test('commits a local row and outbox operation atomically and does not replay duplicates', async () => {
    const database = createDatabaseAdapter();
    await runMigrations(database);
    let mutationCount = 0;
    const input = {
      operationId: 'operation-1',
      entityType: 'important_date',
      entityId: 'date-1',
      operation: 'create',
      payload: { id: 'date-1', title: 'Anniversary' },
      createdAt: '2026-12-03T00:00:00.000Z',
    };
    const mutate = async ({ database: db }) => {
      mutationCount += 1;
      await db.runAsync(
        `INSERT INTO profiles (id, display_name, created_at, updated_at)
         VALUES ('user-1', 'You', 'now', 'now');`,
      );
      return 'created';
    };

    expect(await commitLocalMutation(database, input, mutate)).toBe('created');
    expect(await commitLocalMutation(database, input, mutate)).toBeNull();
    expect(mutationCount).toBe(1);
    expect(database.sqlite.query('SELECT COUNT(*) AS count FROM sync_outbox').get().count).toBe(1);
    database.sqlite.close();
  });

  test('rolls back the feature mutation when its outbox insert fails', async () => {
    const database = createDatabaseAdapter();
    await runMigrations(database);
    const input = {
      operationId: 'operation-bad',
      entityType: 'profile',
      entityId: 'user-1',
      operation: 'create',
      payload: { id: 'user-1' },
      createdAt: '2026-12-03T00:00:00.000Z',
    };

    await expect(commitLocalMutation(database, input, async ({ database: db }) => {
      await db.runAsync(
        `INSERT INTO profiles (id, display_name, created_at, updated_at)
         VALUES ('user-1', 'You', 'now', 'now');`,
      );
      throw new Error('simulate failure before outbox insert');
    })).rejects.toThrow('simulate failure');

    expect(database.sqlite.query('SELECT COUNT(*) AS count FROM profiles').get().count).toBe(0);
    expect(database.sqlite.query('SELECT COUNT(*) AS count FROM sync_outbox').get().count).toBe(0);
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
