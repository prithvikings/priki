import type { AppDatabase } from '../database/types';
import type { ImportantDateRow, MeetingRow, ManualMilestoneRow, RepositoryContext } from './types';
import { commitLocalMutation } from '../sync/outbox.repository';

export async function listImportantDates(db: AppDatabase, coupleId: string): Promise<ImportantDateRow[]> {
  return db.getAllAsync<ImportantDateRow>(
    'SELECT * FROM important_dates WHERE couple_id = ? ORDER BY date_value ASC, created_at ASC;',
    coupleId,
  );
}

export async function saveImportantDate(
  db: AppDatabase,
  context: RepositoryContext,
  input: Omit<ImportantDateRow, 'created_at' | 'updated_at' | 'version'>,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: input.id + ':upsert:' + context.now,
    entityType: 'important_date',
    entityId: input.id,
    operation: 'create',
    payload: input,
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO important_dates (id, couple_id, title, date_value, date_type, notes, created_by, created_at, updated_at, version)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
       ON CONFLICT(id) DO UPDATE SET title=excluded.title, date_value=excluded.date_value,
         date_type=excluded.date_type, notes=excluded.notes, updated_at=excluded.updated_at,
         version=important_dates.version+1
       WHERE important_dates.couple_id=excluded.couple_id AND important_dates.created_by=excluded.created_by;`,
      input.id, input.couple_id, input.title.trim(), input.date_value, input.date_type,
      input.notes, input.created_by, context.now, context.now,
    );
  });
}

export async function deleteImportantDate(db: AppDatabase, context: RepositoryContext, id: string): Promise<void> {
  await commitLocalMutation(db, {
    operationId: id + ':delete:' + context.now, entityType: 'important_date',
    entityId: id, operation: 'delete', payload: { id, coupleId: context.coupleId },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync('DELETE FROM important_dates WHERE id=? AND couple_id=? AND created_by=?;', id, context.coupleId, context.userId);
  });
}

export async function listMeetings(db: AppDatabase, coupleId: string): Promise<MeetingRow[]> {
  return db.getAllAsync<MeetingRow>('SELECT * FROM meetings WHERE couple_id=? ORDER BY starts_at ASC;', coupleId);
}

export async function saveMeeting(db: AppDatabase, context: RepositoryContext, input: Omit<MeetingRow, 'created_at'|'updated_at'|'version'>): Promise<void> {
  await commitLocalMutation(db, {
    operationId: input.id + ':upsert:' + context.now, entityType: 'meeting', entityId: input.id,
    operation: 'create', payload: input, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO meetings (id,couple_id,title,status,starts_at,ends_at,location,notes,created_by,created_at,updated_at,version)
       VALUES (?,?,?,?,?,?,?,?,?,?,?,1)
       ON CONFLICT(id) DO UPDATE SET title=excluded.title,status=excluded.status,starts_at=excluded.starts_at,
        ends_at=excluded.ends_at,location=excluded.location,notes=excluded.notes,updated_at=excluded.updated_at,
        version=meetings.version+1
       WHERE meetings.couple_id=excluded.couple_id AND meetings.created_by=excluded.created_by;`,
      input.id,input.couple_id,input.title.trim(),input.status,input.starts_at,input.ends_at,input.location,
      input.notes,input.created_by,context.now,context.now,
    );
  });
}

export async function listManualMilestones(db: AppDatabase, coupleId: string): Promise<ManualMilestoneRow[]> {
  return db.getAllAsync<ManualMilestoneRow>('SELECT * FROM manual_milestones WHERE couple_id=? ORDER BY milestone_date DESC;', coupleId);
}

export async function saveManualMilestone(db: AppDatabase, context: RepositoryContext, input: Omit<ManualMilestoneRow,'created_at'|'updated_at'|'version'>): Promise<void> {
  await commitLocalMutation(db, {
    operationId: input.id + ':upsert:' + context.now, entityType: 'manual_milestone',
    entityId: input.id, operation: 'create', payload: input, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO manual_milestones (id,couple_id,title,milestone_date,description,created_by,created_at,updated_at,version)
       VALUES (?,?,?,?,?,?,?,?,1)
       ON CONFLICT(id) DO UPDATE SET title=excluded.title,milestone_date=excluded.milestone_date,
        description=excluded.description,updated_at=excluded.updated_at,version=manual_milestones.version+1
       WHERE manual_milestones.couple_id=excluded.couple_id AND manual_milestones.created_by=excluded.created_by;`,
      input.id,input.couple_id,input.title.trim(),input.milestone_date,input.description,input.created_by,context.now,context.now,
    );
  });
}

export async function deleteManualMilestone(db: AppDatabase, context: RepositoryContext, id: string): Promise<void> {
  await commitLocalMutation(db, {
    operationId: id + ':delete:' + context.now, entityType: 'manual_milestone',
    entityId: id, operation: 'delete', payload: { id, coupleId: context.coupleId },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync('DELETE FROM manual_milestones WHERE id=? AND couple_id=? AND created_by=?;', id, context.coupleId, context.userId);
  });
}
