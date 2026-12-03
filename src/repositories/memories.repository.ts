import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { MemoryRow, RepositoryContext } from './types';

export async function listMemories(db: AppDatabase, coupleId: string): Promise<MemoryRow[]> {
  return db.getAllAsync<MemoryRow>(
    'SELECT * FROM memories WHERE couple_id=? AND deleted_at IS NULL ORDER BY memory_date DESC, created_at DESC;',
    coupleId,
  );
}

export async function getMemory(db: AppDatabase, coupleId: string, id: string): Promise<MemoryRow | null> {
  return db.getFirstAsync<MemoryRow>(
    'SELECT * FROM memories WHERE id=? AND couple_id=? AND deleted_at IS NULL;',
    id, coupleId,
  );
}

export async function createMemory(
  db: AppDatabase,
  context: RepositoryContext,
  input: Pick<MemoryRow, 'id'|'title'|'description'|'memory_date'>,
): Promise<void> {
  const payload = { ...input, couple_id: context.coupleId, created_by: context.userId };
  await commitLocalMutation(db, {
    operationId: input.id + ':create',
    entityType: 'memory', entityId: input.id, operation: 'create',
    payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO memories (id,couple_id,title,description,memory_date,created_by,created_at,updated_at,version)
       VALUES (?,?,?,?,?,?,?,?,1);`,
      input.id, context.coupleId, input.title.trim(), input.description.trim(), input.memory_date,
      context.userId, context.now, context.now,
    );
  });
}

export async function updateMemory(
  db: AppDatabase,
  context: RepositoryContext,
  input: Pick<MemoryRow, 'id'|'title'|'description'|'memory_date'>,
): Promise<void> {
  const payload = { ...input, couple_id: context.coupleId };
  await commitLocalMutation(db, {
    operationId: input.id + ':update:' + context.now,
    entityType: 'memory', entityId: input.id, operation: 'update',
    payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `UPDATE memories SET title=?,description=?,memory_date=?,updated_at=?,version=version+1
       WHERE id=? AND couple_id=? AND created_by=? AND deleted_at IS NULL;`,
      input.title.trim(), input.description.trim(), input.memory_date, context.now,
      input.id, context.coupleId, context.userId,
    );
  });
}

export async function deleteMemory(db: AppDatabase, context: RepositoryContext, id: string): Promise<void> {
  await commitLocalMutation(db, {
    operationId: id + ':delete:' + context.now,
    entityType: 'memory', entityId: id, operation: 'delete',
    payload: { id, coupleId: context.coupleId }, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'UPDATE memories SET deleted_at=?,updated_at=?,version=version+1 WHERE id=? AND couple_id=? AND created_by=? AND deleted_at IS NULL;',
      context.now, context.now, id, context.coupleId, context.userId,
    );
  });
}
