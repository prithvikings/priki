export type JsonPrimitive = string | number | boolean | null;
export type JsonValue = JsonPrimitive | JsonValue[] | { [key: string]: JsonValue };

export type SyncOperationKind = 'create' | 'update' | 'delete';
export type SyncOperationStatus = 'pending' | 'processing' | 'failed' | 'blocked';

export interface SyncOperationInput {
  /** Stable UUID generated once by the caller and reused for retries. */
  operationId: string;
  entityType: string;
  entityId: string;
  operation: SyncOperationKind;
  payload: JsonValue;
  baseVersion?: number | null;
  createdAt: string;
}

export interface SyncOutboxRow {
  operation_id: string;
  entity_type: string;
  entity_id: string;
  operation: SyncOperationKind;
  payload_json: string;
  base_version: number | null;
  status: SyncOperationStatus;
  attempt_count: number;
  created_at: string;
  updated_at: string;
  last_error: string | null;
}
