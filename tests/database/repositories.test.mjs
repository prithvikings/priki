import { describe, expect, test } from 'bun:test';
import { Database } from 'bun:sqlite';
import { runMigrations } from '../../src/database/migrate.ts';
import { createMemory, listMemories, updateMemory, deleteMemory } from '../../src/repositories/memories.repository.ts';
import { submitOwnDailyAnswer, getOwnDailyAnswer } from '../../src/repositories/daily-us.repository.ts';
import { createLoveNote, updateDraftLoveNote, markReceivedLoveNoteOpened } from '../../src/repositories/love-notes.repository.ts';
import { sendAffection, markAffectionRead } from '../../src/repositories/affection.repository.ts';
import { listNotifications, markNotificationRead } from '../../src/repositories/notifications.repository.ts';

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

async function seededDatabase() {
  const db = createDatabaseAdapter();
  await runMigrations(db);
  const sql = db.sqlite;
  sql.query("INSERT INTO profiles(id,display_name,created_at,updated_at) VALUES('user-a','A','now','now'),('user-b','B','now','now')").run();
  sql.query("INSERT INTO couples(id,created_by,created_at,updated_at) VALUES('couple-1','user-a','now','now')").run();
  sql.query("INSERT INTO couple_members(couple_id,user_id,joined_at,updated_at) VALUES('couple-1','user-a','now','now'),('couple-1','user-b','now','now')").run();
  sql.query("INSERT INTO daily_questions(id,category,question_text,created_at) VALUES('q-001','Memories','A question?','now')").run();
  sql.query("INSERT INTO daily_prompts(id,couple_id,question_id,local_date,timezone,question_text,category,cycle_number,assigned_at) VALUES('prompt-1','couple-1','q-001','2026-12-03','Asia/Kolkata','A question?','Memories',1,'now')").run();
  sql.query("INSERT INTO love_notes(id,couple_id,sender_id,recipient_id,title,body,status,sent_at,delivered_at,created_at,updated_at) VALUES('incoming','couple-1','user-b','user-a','Hi','Hello','delivered','now','now','now','now')").run();
  sql.query("INSERT INTO notifications(id,couple_id,recipient_id,notification_type,title,dedupe_key,created_at) VALUES('n-a','couple-1','user-a','system','For A','a','now'),('n-b','couple-1','user-b','system','For B','b','now')").run();
  return db;
}

const context = { coupleId: 'couple-1', userId: 'user-a', now: '2026-12-03T10:00:00.000Z' };

describe('typed feature repositories', () => {
  test('memory writes are owner-scoped and deletes preserve a tombstone', async () => {
    const db = await seededDatabase();
    await createMemory(db, context, { id: 'memory-1', title: 'First', description: 'A day', memory_date: '2026-12-01' });
    expect((await listMemories(db, 'couple-1')).length).toBe(1);
    await updateMemory(db, context, { id: 'memory-1', title: 'Updated', description: 'Changed', memory_date: '2026-12-02' });
    expect((await listMemories(db, 'couple-1'))[0].title).toBe('Updated');
    await deleteMemory(db, context, 'memory-1');
    expect(await listMemories(db, 'couple-1')).toHaveLength(0);
    expect(db.sqlite.query("SELECT deleted_at FROM memories WHERE id='memory-1'").get().deleted_at).not.toBeNull();
    db.sqlite.close();
  });

  test('Daily Us answer API only reads and writes the authenticated member answer', async () => {
    const db = await seededDatabase();
    await submitOwnDailyAnswer(db, context, { id: 'answer-a', promptId: 'prompt-1', answerText: 'My private answer' });
    expect((await getOwnDailyAnswer(db, 'prompt-1', 'user-a')).answer_text).toBe('My private answer');
    expect(await getOwnDailyAnswer(db, 'prompt-1', 'user-b')).toBeNull();
    expect(db.sqlite.query('SELECT COUNT(*) AS count FROM daily_answers').get().count).toBe(1);
    db.sqlite.close();
  });

  test('Love Note recipient opening is constrained to delivered notes', async () => {
    const db = await seededDatabase();
    await markReceivedLoveNoteOpened(db, context, 'incoming');
    const opened = db.sqlite.query("SELECT status,opened_at FROM love_notes WHERE id='incoming'").get();
    expect(opened.status).toBe('opened');
    expect(opened.opened_at).toBe(context.now);
    await expect(updateDraftLoveNote(db, context, { id: 'incoming', title: 'Changed', body: 'Changed' })).rejects.toThrow('Only the sender can update a Love Note while it is a draft.');
    expect(db.sqlite.query("SELECT body FROM love_notes WHERE id='incoming'").get().body).toBe('Hello');
    expect(db.sqlite.query("SELECT COUNT(*) AS count FROM sync_outbox WHERE entity_id='incoming' AND operation='update'").get().count).toBe(0);
    db.sqlite.close();
  });

  test('Love Note creation rejects invalid recipient and records sent timestamps', async () => {
    const db = await seededDatabase();
    await expect(createLoveNote(db, context, { id: 'bad', recipientId: 'user-a', title: '', body: 'Hi', status: 'draft' })).rejects.toThrow();
    await createLoveNote(db, context, { id: 'sent', recipientId: 'user-b', title: 'Hello', body: 'Hi', status: 'sent' });
    const row = db.sqlite.query("SELECT status,sent_at FROM love_notes WHERE id='sent'").get();
    expect(row.status).toBe('sent');
    expect(row.sent_at).toBe(context.now);
    db.sqlite.close();
  });

  test('affection reads can only be recorded by the recipient', async () => {
    const db = await seededDatabase();
    await sendAffection(db, context, { id: 'affection-1', recipientId: 'user-b', type: 'hug' });
    await expect(markAffectionRead(db, context, 'affection-1')).rejects.toThrow('Affection event is not available to this recipient or was already read.');
    expect(db.sqlite.query('SELECT COUNT(*) AS count FROM affection_event_reads').get().count).toBe(0);
    expect(db.sqlite.query("SELECT COUNT(*) AS count FROM sync_outbox WHERE entity_id='affection-1' AND operation='create'").get().count).toBe(1);
    const recipientContext = { ...context, userId: 'user-b' };
    await markAffectionRead(db, recipientContext, 'affection-1');
    expect(db.sqlite.query('SELECT COUNT(*) AS count FROM affection_event_reads').get().count).toBe(1);
    db.sqlite.close();
  });

  test('notifications are recipient-scoped and read timestamps are per recipient', async () => {
    const db = await seededDatabase();
    expect(await listNotifications(db, 'couple-1', 'user-a')).toHaveLength(1);
    await markNotificationRead(db, context, 'n-a');
    expect(db.sqlite.query("SELECT read_at FROM notifications WHERE id='n-a'").get().read_at).toBe(context.now);
    expect(db.sqlite.query("SELECT read_at FROM notifications WHERE id='n-b'").get().read_at).toBeNull();
    db.sqlite.close();
  });
});
