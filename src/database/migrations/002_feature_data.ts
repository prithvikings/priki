import type { DatabaseMigration } from '../types';

const sql = `
  CREATE TABLE memories (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
    description TEXT NOT NULL DEFAULT '',
    memory_date TEXT NOT NULL,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    deleted_at TEXT,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  );
  CREATE INDEX memories_couple_date_idx ON memories(couple_id, memory_date DESC);

  CREATE TABLE memory_media (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    memory_id TEXT NOT NULL UNIQUE REFERENCES memories(id) ON DELETE CASCADE,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    bucket_id TEXT NOT NULL DEFAULT 'priki-private-media',
    object_path TEXT NOT NULL UNIQUE,
    mime_type TEXT NOT NULL,
    byte_size INTEGER NOT NULL CHECK (byte_size BETWEEN 1 AND 10485760),
    width INTEGER,
    height INTEGER,
    created_at TEXT NOT NULL
  );

  CREATE TABLE love_notes (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    sender_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    recipient_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    title TEXT NOT NULL DEFAULT '',
    body TEXT NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 1200),
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'scheduled', 'sent', 'delivered', 'opened')),
    scheduled_for TEXT,
    sent_at TEXT,
    delivered_at TEXT,
    opened_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    CHECK (sender_id <> recipient_id),
    CHECK ((status = 'scheduled' AND scheduled_for IS NOT NULL) OR (status <> 'scheduled' AND scheduled_for IS NULL)),
    CHECK (
      (status IN ('draft', 'scheduled') AND sent_at IS NULL AND delivered_at IS NULL AND opened_at IS NULL)
      OR (status = 'sent' AND sent_at IS NOT NULL AND delivered_at IS NULL AND opened_at IS NULL)
      OR (status = 'delivered' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NULL)
      OR (status = 'opened' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NOT NULL)
    )
  );
  CREATE INDEX love_notes_couple_created_idx ON love_notes(couple_id, created_at DESC);
  CREATE INDEX love_notes_recipient_status_idx ON love_notes(recipient_id, status, created_at DESC);

  CREATE TABLE love_note_media (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    note_id TEXT NOT NULL UNIQUE REFERENCES love_notes(id) ON DELETE CASCADE,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    bucket_id TEXT NOT NULL DEFAULT 'priki-private-media',
    object_path TEXT NOT NULL UNIQUE,
    mime_type TEXT NOT NULL,
    byte_size INTEGER NOT NULL CHECK (byte_size BETWEEN 1 AND 10485760),
    width INTEGER,
    height INTEGER,
    created_at TEXT NOT NULL
  );

  CREATE TABLE love_note_reactions (
    note_id TEXT NOT NULL REFERENCES love_notes(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    reaction TEXT NOT NULL DEFAULT 'heart' CHECK (reaction = 'heart'),
    created_at TEXT NOT NULL,
    PRIMARY KEY (note_id, user_id)
  );
  CREATE TABLE love_note_favorites (
    note_id TEXT NOT NULL REFERENCES love_notes(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    created_at TEXT NOT NULL,
    PRIMARY KEY (note_id, user_id)
  );

  CREATE TABLE daily_questions (
    id TEXT PRIMARY KEY NOT NULL,
    category TEXT NOT NULL,
    question_text TEXT NOT NULL,
    is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    created_at TEXT NOT NULL
  );
  CREATE TABLE daily_prompts (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    question_id TEXT NOT NULL REFERENCES daily_questions(id) ON DELETE RESTRICT,
    local_date TEXT NOT NULL,
    timezone TEXT NOT NULL,
    question_text TEXT NOT NULL,
    category TEXT NOT NULL,
    cycle_number INTEGER NOT NULL CHECK (cycle_number > 0),
    assigned_at TEXT NOT NULL,
    UNIQUE (couple_id, local_date),
    UNIQUE (couple_id, cycle_number, question_id)
  );
  CREATE TABLE daily_answers (
    id TEXT PRIMARY KEY NOT NULL,
    prompt_id TEXT NOT NULL REFERENCES daily_prompts(id) ON DELETE CASCADE,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    answer_text TEXT NOT NULL CHECK (length(trim(answer_text)) BETWEEN 1 AND 2000),
    submitted_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    UNIQUE (prompt_id, user_id)
  );
  CREATE INDEX daily_answers_user_prompt_idx ON daily_answers(user_id, prompt_id);
  CREATE TABLE daily_prompt_skips (
    prompt_id TEXT NOT NULL REFERENCES daily_prompts(id) ON DELETE CASCADE,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    skipped_at TEXT NOT NULL,
    PRIMARY KEY (prompt_id, user_id)
  );
  CREATE TABLE daily_reactions (
    prompt_id TEXT NOT NULL REFERENCES daily_prompts(id) ON DELETE CASCADE,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    from_user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    to_user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    reaction TEXT NOT NULL DEFAULT 'heart' CHECK (reaction = 'heart'),
    created_at TEXT NOT NULL,
    PRIMARY KEY (prompt_id, from_user_id),
    CHECK (from_user_id <> to_user_id)
  );

  CREATE TABLE affection_events (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    sender_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    recipient_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    event_type TEXT NOT NULL CHECK (event_type IN ('hug', 'kiss')),
    created_at TEXT NOT NULL,
    CHECK (sender_id <> recipient_id)
  );
  CREATE INDEX affection_events_recipient_idx ON affection_events(recipient_id, created_at DESC);
  CREATE TABLE affection_event_reads (
    event_id TEXT PRIMARY KEY NOT NULL REFERENCES affection_events(id) ON DELETE CASCADE,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    recipient_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    read_at TEXT NOT NULL
  );

  CREATE TABLE love_reasons (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT REFERENCES couples(id) ON DELETE CASCADE,
    text TEXT NOT NULL CHECK (length(trim(text)) BETWEEN 1 AND 240),
    created_by TEXT REFERENCES profiles(id) ON DELETE RESTRICT,
    is_curated INTEGER NOT NULL DEFAULT 0 CHECK (is_curated IN (0, 1)),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    CHECK ((is_curated = 1 AND couple_id IS NULL AND created_by IS NULL)
      OR (is_curated = 0 AND couple_id IS NOT NULL AND created_by IS NOT NULL))
  );
  CREATE TABLE love_reason_favorites (
    reason_id TEXT NOT NULL REFERENCES love_reasons(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    created_at TEXT NOT NULL,
    PRIMARY KEY (reason_id, user_id)
  );

  CREATE TABLE notification_preferences (
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
    gentle_mode INTEGER NOT NULL DEFAULT 1 CHECK (gentle_mode IN (0, 1)),
    love_notes_enabled INTEGER NOT NULL DEFAULT 1 CHECK (love_notes_enabled IN (0, 1)),
    daily_us_enabled INTEGER NOT NULL DEFAULT 1 CHECK (daily_us_enabled IN (0, 1)),
    affection_enabled INTEGER NOT NULL DEFAULT 1 CHECK (affection_enabled IN (0, 1)),
    dates_enabled INTEGER NOT NULL DEFAULT 1 CHECK (dates_enabled IN (0, 1)),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (couple_id, user_id),
    FOREIGN KEY (couple_id, user_id) REFERENCES couple_members(couple_id, user_id) ON DELETE RESTRICT
  );
  CREATE TABLE notifications (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    recipient_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    actor_id TEXT REFERENCES profiles(id) ON DELETE SET NULL,
    notification_type TEXT NOT NULL CHECK (notification_type IN ('love_note', 'daily_us', 'affection', 'meeting', 'milestone', 'system')),
    title TEXT NOT NULL,
    body TEXT NOT NULL DEFAULT '',
    entity_type TEXT,
    entity_id TEXT,
    dedupe_key TEXT NOT NULL,
    read_at TEXT,
    dismissed_at TEXT,
    created_at TEXT NOT NULL,
    UNIQUE (recipient_id, dedupe_key)
  );
  CREATE INDEX notifications_recipient_created_idx ON notifications(recipient_id, created_at DESC);
`;

export const featureDataMigration: DatabaseMigration = {
  version: 2,
  name: 'feature_data',
  up: async (database) => database.execAsync(sql),
};
