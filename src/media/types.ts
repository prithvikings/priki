export interface MediaFileMetadata {
  exists: boolean;
  name: string;
  size: number | null;
}

export type MediaUploadStatus = 'queued' | 'uploading' | 'uploaded' | 'failed' | 'cancelled';

export interface MediaUploadQueueRow {
  id: string;
  entity_type: 'memory' | 'love_note' | 'profile';
  entity_id: string;
  local_uri: string;
  destination_path: string;
  mime_type: string;
  byte_size: number | null;
  width: number | null;
  height: number | null;
  status: MediaUploadStatus;
  attempt_count: number;
  max_attempts: number;
  last_error: string | null;
  created_at: string;
  updated_at: string;
  uploaded_at: string | null;
}

export interface EnqueueMediaUploadInput {
  id: string;
  entityType: MediaUploadQueueRow['entity_type'];
  entityId: string;
  localUri: string;
  destinationPath: string;
  mimeType: string;
  byteSize?: number | null;
  width?: number | null;
  height?: number | null;
  maxAttempts?: number;
}
