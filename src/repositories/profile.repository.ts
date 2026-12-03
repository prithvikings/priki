import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { CoupleRow, ProfileRow, RepositoryContext } from './types';

export async function getProfile(db: AppDatabase, userId: string): Promise<ProfileRow | null> {
  return db.getFirstAsync<ProfileRow>('SELECT * FROM profiles WHERE id=?;', userId);
}

export async function saveProfile(
  db: AppDatabase,
  input: { id: string; displayName: string; avatarPath: string|null },
  now: string,
): Promise<void> {
  const payload = { id: input.id, display_name: input.displayName.trim(), avatar_path: input.avatarPath };
  await commitLocalMutation(db, {
    operationId: input.id + ':profile:' + now, entityType: 'profile', entityId: input.id,
    operation: 'update', payload, createdAt: now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO profiles(id,display_name,avatar_path,created_at,updated_at,version)
       VALUES(?,?,?,?,?,1)
       ON CONFLICT(id) DO UPDATE SET display_name=excluded.display_name,avatar_path=excluded.avatar_path,
        updated_at=excluded.updated_at,version=profiles.version+1;`,
      input.id, input.displayName.trim(), input.avatarPath, now, now,
    );
  });
}

export async function getActiveCoupleForUser(db: AppDatabase, userId: string): Promise<CoupleRow | null> {
  return db.getFirstAsync<CoupleRow>(
    `SELECT c.* FROM couples c
     INNER JOIN couple_members cm ON cm.couple_id=c.id
     WHERE cm.user_id=? AND cm.status='active' AND c.status='active'
     LIMIT 1;`,
    userId,
  );
}

export async function getCoupleTimezone(db: AppDatabase, coupleId: string): Promise<string> {
  const row = await db.getFirstAsync<{ timezone: string }>(
    'SELECT timezone FROM couple_settings WHERE couple_id=?;', coupleId,
  );
  return row?.timezone ?? 'UTC';
}

export async function setCoupleTimezone(
  db: AppDatabase, context: RepositoryContext, timezone: string,
): Promise<void> {
  if (!timezone.trim()) throw new Error('Couple timezone is required.');
  await commitLocalMutation(db, {
    operationId: context.coupleId + ':timezone:' + context.now,
    entityType: 'couple_settings', entityId: context.coupleId,
    operation: 'update', payload: { coupleId: context.coupleId, timezone },
    createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO couple_settings(couple_id,timezone,created_at,updated_at,version)
       VALUES(?,?,?,?,1)
       ON CONFLICT(couple_id) DO UPDATE SET timezone=excluded.timezone,
        updated_at=excluded.updated_at,version=couple_settings.version+1;`,
      context.coupleId, timezone, context.now, context.now,
    );
  });
}

export async function setMemberPreferences(
  db: AppDatabase,
  context: RepositoryContext,
  input: { dateFormat: 'DD MMM YYYY'|'DD/MM/YYYY'|'MM/DD/YYYY'|'YYYY-MM-DD'; clockFormat: '12h'|'24h' },
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: context.userId + ':preferences:' + context.now,
    entityType: 'member_preferences', entityId: context.userId,
    operation: 'update', payload: input, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO member_preferences(couple_id,user_id,date_format,clock_format,created_at,updated_at,version)
       VALUES(?,?,?,?,?,?,1)
       ON CONFLICT(couple_id,user_id) DO UPDATE SET date_format=excluded.date_format,
        clock_format=excluded.clock_format,updated_at=excluded.updated_at,version=member_preferences.version+1;`,
      context.coupleId, context.userId, input.dateFormat, input.clockFormat, context.now, context.now,
    );
  });
}

export async function setOwnMood(
  db: AppDatabase,
  context: RepositoryContext,
  input: { mood: 'happy'|'loved'|'calm'|'okay'|'low'|'stressed'|'sad'|'angry'|'tired'|'miss_you'; note: string|null },
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: context.userId + ':mood:' + context.now,
    entityType: 'member_mood', entityId: context.userId,
    operation: 'update', payload: input, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO member_moods(couple_id,user_id,mood,note,recorded_at,updated_at,version)
       VALUES(?,?,?,?,?,?,1)
       ON CONFLICT(couple_id,user_id) DO UPDATE SET mood=excluded.mood,note=excluded.note,
        recorded_at=excluded.recorded_at,updated_at=excluded.updated_at,version=member_moods.version+1;`,
      context.coupleId, context.userId, input.mood, input.note, context.now, context.now,
    );
  });
}
