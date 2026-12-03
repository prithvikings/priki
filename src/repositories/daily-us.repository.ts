import type { AppDatabase } from '../database/types';
import { commitLocalMutation } from '../sync/outbox.repository';
import type { DailyPromptRow, OwnDailyAnswerRow, RepositoryContext } from './types';

export async function getDailyPromptForDate(
  db: AppDatabase,
  coupleId: string,
  localDate: string,
): Promise<DailyPromptRow | null> {
  return db.getFirstAsync<DailyPromptRow>(
    'SELECT * FROM daily_prompts WHERE couple_id=? AND local_date=?;',
    coupleId, localDate,
  );
}

/** Reads only the authenticated member's own answer; never fetches partner text. */
export async function getOwnDailyAnswer(
  db: AppDatabase,
  promptId: string,
  userId: string,
): Promise<OwnDailyAnswerRow | null> {
  return db.getFirstAsync<OwnDailyAnswerRow>(
    'SELECT * FROM daily_answers WHERE prompt_id=? AND user_id=?;',
    promptId, userId,
  );
}

export async function submitOwnDailyAnswer(
  db: AppDatabase,
  context: RepositoryContext,
  input: { id: string; promptId: string; answerText: string },
): Promise<void> {
  const text = input.answerText.trim();
  if (!text) throw new Error('Daily Us answers cannot be empty.');
  const payload = {
    id: input.id, prompt_id: input.promptId, couple_id: context.coupleId,
    user_id: context.userId, answer_text: text,
  };
  await commitLocalMutation(db, {
    operationId: input.id + ':submit',
    entityType: 'daily_answer', entityId: input.id,
    operation: 'create', payload, createdAt: context.now,
  }, async ({ database }) => {
    await database.runAsync(
      `INSERT INTO daily_answers (id,prompt_id,couple_id,user_id,answer_text,submitted_at,updated_at,version)
       VALUES (?,?,?,?,?,?,?,1)
       ON CONFLICT(prompt_id,user_id) DO UPDATE SET answer_text=excluded.answer_text,
        updated_at=excluded.updated_at,version=daily_answers.version+1
       WHERE daily_answers.user_id=excluded.user_id;`,
      input.id, input.promptId, context.coupleId, context.userId, text, context.now, context.now,
    );
  });
}

export async function setDailyPromptSkipped(
  db: AppDatabase,
  context: RepositoryContext,
  promptId: string,
  skipped: boolean,
): Promise<void> {
  await commitLocalMutation(db, {
    operationId: promptId + ':skip:' + context.userId + ':' + context.now,
    entityType: 'daily_prompt_skip', entityId: promptId,
    operation: skipped ? 'create' : 'delete',
    payload: { promptId, coupleId: context.coupleId, userId: context.userId, skipped },
    createdAt: context.now,
  }, async ({ database }) => {
    if (skipped) {
      await database.runAsync(
        'INSERT INTO daily_prompt_skips(prompt_id,couple_id,user_id,skipped_at) VALUES(?,?,?,?) ON CONFLICT(prompt_id,user_id) DO NOTHING;',
        promptId, context.coupleId, context.userId, context.now,
      );
    } else {
      await database.runAsync('DELETE FROM daily_prompt_skips WHERE prompt_id=? AND user_id=?;', promptId, context.userId);
    }
  });
}
