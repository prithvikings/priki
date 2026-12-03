import type { AppDatabase } from '../database/types';
import type { SyncOperationInput, SyncOutboxRow } from './types';

export interface LocalMutationContext {
  database: AppDatabase;
  now: string;
}

function assertOperation(input: SyncOperationInput): void {
  if (!input.operationId.trim() || !input.entityType.trim() || !input.entityId.trim()) {
    throw new Error('Outbox operation ID, entity type, and entity ID are required.');
  }
  if (!Number.isFinite(input.baseVersion ?? 0) || (input.baseVersion ?? 0) < 0) {
    throw new Error('Outbox baseVersion must be a non-negative number when provided.');
  }
}

/**
 * Persists a feature mutation and its outbox record in the same SQLite
 * transaction. A failure in either write rolls back both writes.
 */
export async function commitLocalMutation<T>(
  database: AppDatabase,
  input: SyncOperationInput,
  mutate: (context: LocalMutationContext) => Promise<T>,
): Promise<T> {
  assertOperation(input);
  let result!: T;

  await database.withTransactionAsync(async () => {
    result = await mutate({ database, now: input.createdAt });
    await database.runAsync(
      `INSERT INTO sync_outbox (
        operation_id, entity_type, entity_id, operation, payload_json,
        base_version, status, attempt_count, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?)
      ON CONFLICT(operation_id) DO NOTHING;`,
      input.operationId,
      input.entityType,
      input.entityId,
      input.operation,
      JSON.stringify(input.payload),
      input.baseVersion ?? null,
      input.createdAt,
      input.createdAt,
    );
  });

  return result;
}

export async function listPendingOperations(
  database: AppDatabase,
  limit = 50,
): Promise<SyncOutboxRow[]> {
  if (!Number.isInteger(limit) || limit < 1 || limit > 500) {
    throw new Error('Outbox page size must be an integer between 1 and 500.');
  }

  return database.getAllAsync<SyncOutboxRow>(
    `SELECT operation_id, entity_type, entity_id, operation, payload_json,
      base_version, status, attempt_count, created_at, updated_at, last_error
     FROM sync_outbox
     WHERE status = 'pending'
     ORDER BY created_at ASC, operation_id ASC
     LIMIT ?;`,
    limit,
  );
}

export async function markOperationFailed(
  database: AppDatabase,
  operationId: string,
  errorMessage: string,
  now: string,
): Promise<void> {
  await database.runAsync(
    `UPDATE sync_outbox
     SET status = 'failed', attempt_count = attempt_count + 1,
         last_error = ?, updated_at = ?
     WHERE operation_id = ? AND status IN ('pending', 'processing');`,
    errorMessage.slice(0, 1000),
    now,
    operationId,
  );
}

export async function retryOperation(
  database: AppDatabase,
  operationId: string,
  now: string,
): Promise<void> {
  await database.runAsync(
    `UPDATE sync_outbox
     SET status = 'pending', last_error = NULL, updated_at = ?
     WHERE operation_id = ? AND status IN ('failed', 'blocked');`,
    now,
    operationId,
  );
}
