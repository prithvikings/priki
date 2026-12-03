import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { NotificationRow, RepositoryContext } from './types';

export async function listNotifications(
  db: AppDatabase, coupleId: string, recipientId: string,
): Promise<NotificationRow[]> {
  return db.getAllAsync<NotificationRow>(
    'SELECT * FROM notifications WHERE couple_id=? AND recipient_id=? AND dismissed_at IS NULL ORDER BY created_at DESC;',
    coupleId, recipientId,
  );
}

export async function markNotificationRead(
  db: AppDatabase, context: RepositoryContext, notificationId: string,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: notificationId + ':read:' + context.userId,
    entityType: 'notification_read', entityId: notificationId,
    operation: 'update', payload: { notificationId, recipientId: context.userId, readAt: context.now },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'UPDATE notifications SET read_at=COALESCE(read_at,?) WHERE id=? AND couple_id=? AND recipient_id=?;',
      context.now, notificationId, context.coupleId, context.userId,
    );
  });
}

export async function markAllNotificationsRead(db: AppDatabase, context: RepositoryContext): Promise<void> {
  await commitLocalMutation(db, {
    operationId: 'notifications:read-all:' + context.userId + ':' + context.now,
    entityType: 'notification_read_all', entityId: context.userId,
    operation: 'update', payload: { coupleId: context.coupleId, recipientId: context.userId, readAt: context.now },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'UPDATE notifications SET read_at=COALESCE(read_at,?) WHERE couple_id=? AND recipient_id=? AND read_at IS NULL;',
      context.now, context.coupleId, context.userId,
    );
  });
}

export async function dismissAllNotifications(db: AppDatabase, context: RepositoryContext): Promise<void> {
  await commitLocalMutation(db, {
    operationId: 'notifications:dismiss-all:' + context.userId + ':' + context.now,
    entityType: 'notification_dismiss_all', entityId: context.userId,
    operation: 'update', payload: { coupleId: context.coupleId, recipientId: context.userId, dismissedAt: context.now },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      'UPDATE notifications SET dismissed_at=? WHERE couple_id=? AND recipient_id=? AND dismissed_at IS NULL;',
      context.now, context.coupleId, context.userId,
    );
  });
}
