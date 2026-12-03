import type { DatabaseMigration } from '../types';
import { initialSchemaMigration } from './001_initial_schema';
import { featureDataMigration } from './002_feature_data';
import { syncFoundationMigration } from './003_sync_foundation';
import { mediaUploadQueueMigration } from './004_media_upload_queue';

/**
 * Ordered, explicit local schema history. Never edit an already-released
 * migration; add a new version for subsequent schema changes.
 */
export const migrations: readonly DatabaseMigration[] = [
  initialSchemaMigration,
  featureDataMigration,
  syncFoundationMigration,
  mediaUploadQueueMigration,
];
