import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { LoveNoteRow, RepositoryContext } from './types';

export async function listLoveNotes(db: AppDatabase, coupleId: string, userId: string): Promise<LoveNoteRow[]> {
  return db.getAllAsync<LoveNoteRow>(
    'SELECT * FROM love_notes WHERE couple_id=? AND (sender_id=? OR recipient_id=?) ORDER BY created_at DESC;',
    coupleId, userId, userId,
  );
}

export async function createLoveNote(
  db: AppDatabase,
  context: RepositoryContext,
  input: { id: string; recipientId: string; title: string; body: string; status: 'draft'|'scheduled'|'sent'; scheduledFor?: string|null },
): Promise<void> {
  if (input.recipientId === context.userId) throw new Error('A Love Note recipient must be the other couple member.');
  if (input.status === 'scheduled' && !input.scheduledFor) throw new Error('Scheduled Love Notes require scheduledFor.');
  if (input.status !== 'scheduled' && input.scheduledFor) throw new Error('Only scheduled Love Notes may have scheduledFor.');
  const payload = {
    id: input.id, couple_id: context.coupleId, sender_id: context.userId,
    recipient_id: input.recipientId, title: input.title.trim(), body: input.body.trim(),
    status: input.status, scheduled_for: input.scheduledFor ?? null,
  };
  await commitLocalMutation(db, {
    operationId: input.id + ':create', entityType: 'love_note', entityId: input.id,
    operation: 'create', payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO love_notes (id,couple_id,sender_id,recipient_id,title,body,status,scheduled_for,sent_at,created_at,updated_at,version)
       VALUES (?,?,?,?,?,?,?,?,?,?,?,1);`,
      input.id, context.coupleId, context.userId, input.recipientId,
      input.title.trim(), input.body.trim(), input.status, input.scheduledFor ?? null,
      input.status === 'sent' ? context.now : null, context.now, context.now,
    );
  });
}

export async function updateDraftLoveNote(
  db: AppDatabase,
  context: RepositoryContext,
  input: { id: string; title: string; body: string },
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: input.id + ':edit:' + context.now,
    entityType: 'love_note', entityId: input.id, operation: 'update',
    payload: input, createdAt: context.now,
  }, async ({ database }) => {
    const result = await database.runAsync(
      `UPDATE love_notes SET title=?,body=?,updated_at=?,version=version+1
       WHERE id=? AND couple_id=? AND sender_id=? AND status='draft';`,
      input.title.trim(), input.body.trim(), context.now,
      input.id, context.coupleId, context.userId,
    );
    if (result.changes === 0) {
      throw new Error('Only the sender can update a Love Note while it is a draft.');
    }
  });
}

export async function cancelScheduledLoveNote(db: AppDatabase, context: RepositoryContext, id: string): Promise<void> {
  await commitLocalMutation(db, {
    operationId: id + ':cancel:' + context.now,
    entityType: 'love_note', entityId: id, operation: 'update',
    payload: { id, status: 'draft', scheduled_for: null }, createdAt: context.now,
  }, async ({ database }) => {
    const result = await database.runAsync(
      `UPDATE love_notes SET status='draft',scheduled_for=NULL,updated_at=?,version=version+1
       WHERE id=? AND couple_id=? AND sender_id=? AND status='scheduled';`,
      context.now, id, context.coupleId, context.userId,
    );
    if (result.changes === 0) {
      throw new Error('Only the sender can cancel a scheduled Love Note.');
    }
  });
}

export async function markReceivedLoveNoteOpened(
  db: AppDatabase,
  context: RepositoryContext,
  id: string,
): Promise<void> {
  // Opening is a recipient action. The server remains responsible for the
  // delivered -> opened transition and its immutable timestamp.
  await commitLocalMutation(db, {
    operationId: id + ':opened:' + context.userId,
    entityType: 'love_note_open', entityId: id, operation: 'create',
    payload: { id, recipientId: context.userId }, createdAt: context.now,
  }, async ({ database }) => {
    const result = await database.runAsync(
      `UPDATE love_notes SET status='opened',opened_at=?,updated_at=?,version=version+1
       WHERE id=? AND couple_id=? AND recipient_id=? AND status='delivered';`,
      context.now, context.now, id, context.coupleId, context.userId,
    );
    if (result.changes === 0) {
      throw new Error('Only the recipient can open a delivered Love Note.');
    }
  });
}

export async function setLoveNoteFavorite(
  db: AppDatabase,
  context: RepositoryContext,
  noteId: string,
  favorite: boolean,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: noteId + ':favorite:' + context.userId + ':' + context.now,
    entityType: 'love_note_favorite', entityId: noteId,
    operation: favorite ? 'create' : 'delete',
    payload: { noteId, userId: context.userId, favorite }, createdAt: context.now,
  }, async ({ database }) => {
    if (favorite) {
      await database.runAsync(
        'INSERT INTO love_note_favorites(note_id,user_id,created_at) VALUES(?,?,?) ON CONFLICT(note_id,user_id) DO NOTHING;',
        noteId, context.userId, context.now,
      );
    } else {
      await database.runAsync('DELETE FROM love_note_favorites WHERE note_id=? AND user_id=?;', noteId, context.userId);
    }
  });
}

export async function setLoveNoteHeart(
  db: AppDatabase,
  context: RepositoryContext,
  noteId: string,
  hearted: boolean,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: noteId + ':heart:' + context.userId + ':' + context.now,
    entityType: 'love_note_reaction', entityId: noteId,
    operation: hearted ? 'create' : 'delete',
    payload: { noteId, userId: context.userId, hearted }, createdAt: context.now,
  }, async ({ database }) => {
    if (hearted) {
      await database.runAsync(
        'INSERT INTO love_note_reactions(note_id,user_id,reaction,created_at) VALUES(?,?,\'heart\',?) ON CONFLICT(note_id,user_id) DO NOTHING;',
        noteId, context.userId, context.now,
      );
    } else {
      await database.runAsync('DELETE FROM love_note_reactions WHERE note_id=? AND user_id=?;', noteId, context.userId);
    }
  });
}
