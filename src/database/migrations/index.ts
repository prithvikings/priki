import type { DatabaseMigration } from '../types';

/**
 * Feature migrations are registered here in a later checkpoint.
 * Keeping the registry explicit makes ordering reviewable and prevents
 * filesystem/import-order-dependent migration execution.
 */
export const migrations: readonly DatabaseMigration[] = [];
