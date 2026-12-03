import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { RepositoryContext } from './types';

export interface AffectionEventRow {
  id: string; couple_id: string; sender_id: string; recipient_id: string;
  event_type: 'hug'|'kiss'; created_at: string;
}
export interface LoveReasonRow {
  id: string; couple_id: string|null; text: string; created_by: string|null;
  is_curated: number; created_at: string; updated_at: string; version: number;
}

export async function listAffectionEvents(db: AppDatabase, coupleId: string): Promise<AffectionEventRow[]> {
  return db.getAllAsync<AffectionEventRow>(
    'SELECT * FROM affection_events WHERE couple_id=? ORDER BY created_at DESC;',
    coupleId,
  );
}

export async function sendAffection(
  db: AppDatabase, context: RepositoryContext,
  input: { id: string; recipientId: string; type: 'hug'|'kiss' },
): Promise<void> {
  if (input.recipientId === context.userId) throw new Error('Affection recipient must be the other couple member.');
  const payload = { id: input.id, couple_id: context.coupleId, sender_id: context.userId, recipient_id: input.recipientId, event_type: input.type };
  await commitLocalMutation(db, {
    operationId: input.id + ':create', entityType: 'affection_event',
    entityId: input.id, operation: 'create', payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'INSERT INTO affection_events(id,couple_id,sender_id,recipient_id,event_type,created_at) VALUES(?,?,?,?,?,?);',
      input.id, context.coupleId, context.userId, input.recipientId, input.type, context.now,
    );
  });
}

export async function markAffectionRead(
  db: AppDatabase, context: RepositoryContext, eventId: string,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: eventId + ':read:' + context.userId,
    entityType: 'affection_event_read', entityId: eventId,
    operation: 'create', payload: { eventId, coupleId: context.coupleId, recipientId: context.userId },
    createdAt: context.now,
  }, async ({ database }) => {
    const result = await database.runAsync(
      'INSERT INTO affection_event_reads(event_id,couple_id,recipient_id,read_at) SELECT id,couple_id,recipient_id,? FROM affection_events WHERE id=? AND couple_id=? AND recipient_id=? ON CONFLICT(event_id) DO NOTHING;',
      context.now, eventId, context.coupleId, context.userId,
    );
    if (result.changes === 0) {
      throw new Error('Affection event is not available to this recipient or was already read.');
    }
  });
}

export async function listLoveReasons(db: AppDatabase, coupleId: string): Promise<LoveReasonRow[]> {
  return db.getAllAsync<LoveReasonRow>(
    'SELECT * FROM love_reasons WHERE is_curated=1 OR couple_id=? ORDER BY created_at DESC;',
    coupleId,
  );
}

export async function createLoveReason(
  db: AppDatabase, context: RepositoryContext, input: { id: string; text: string },
): Promise<void> {
  const payload = { id: input.id, couple_id: context.coupleId, created_by: context.userId, text: input.text.trim() };
  await commitLocalMutation(db, {
    operationId: input.id + ':create', entityType: 'love_reason',
    entityId: input.id, operation: 'create', payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'INSERT INTO love_reasons(id,couple_id,text,created_by,is_curated,created_at,updated_at,version) VALUES(?,?,?,?,0,?,?,1);',
      input.id, context.coupleId, input.text.trim(), context.userId, context.now, context.now,
    );
  });
}

export async function setLoveReasonFavorite(
  db: AppDatabase, context: RepositoryContext, reasonId: string, favorite: boolean,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: reasonId + ':favorite:' + context.userId + ':' + context.now,
    entityType: 'love_reason_favorite', entityId: reasonId,
    operation: favorite ? 'create' : 'delete',
    payload: { reasonId, userId: context.userId, favorite }, createdAt: context.now,
  }, async ({ database }) => {
    if (favorite) {
      await database.runAsync(
        'INSERT INTO love_reason_favorites(reason_id,user_id,created_at) VALUES(?,?,?) ON CONFLICT(reason_id,user_id) DO NOTHING;',
        reasonId, context.userId, context.now,
      );
    } else {
      await database.runAsync('DELETE FROM love_reason_favorites WHERE reason_id=? AND user_id=?;', reasonId, context.userId);
    }
  });
}
