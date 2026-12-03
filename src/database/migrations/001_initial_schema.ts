import type { DatabaseMigration } from '../types';

const sql = `
  CREATE TABLE profiles (
    id TEXT PRIMARY KEY NOT NULL,
    display_name TEXT NOT NULL DEFAULT '',
    avatar_path TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  );

  CREATE TABLE couples (
    id TEXT PRIMARY KEY NOT NULL,
    created_by TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
    archived_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    CHECK ((status = 'active' AND archived_at IS NULL) OR (status = 'archived' AND archived_at IS NOT NULL))
  );

  CREATE TABLE couple_members (
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'ended')),
    joined_at TEXT NOT NULL,
    ended_at TEXT,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    PRIMARY KEY (couple_id, user_id),
    CHECK ((status = 'active' AND ended_at IS NULL) OR (status = 'ended' AND ended_at IS NOT NULL))
  );
  CREATE UNIQUE INDEX couple_members_one_active_couple_per_user_idx
    ON couple_members(user_id) WHERE status = 'active';
  CREATE INDEX couple_members_user_history_idx ON couple_members(user_id, joined_at DESC);

  CREATE TABLE pairing_invitations (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    created_by TEXT REFERENCES profiles(id) ON DELETE SET NULL,
    token_hash TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'revoked')),
    expires_at TEXT NOT NULL,
    accepted_by TEXT REFERENCES profiles(id) ON DELETE SET NULL,
    accepted_at TEXT,
    revoked_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    CHECK ((status = 'pending' AND accepted_by IS NULL AND accepted_at IS NULL AND revoked_at IS NULL)
      OR (status = 'accepted' AND accepted_by IS NOT NULL AND accepted_at IS NOT NULL AND revoked_at IS NULL)
      OR (status = 'revoked' AND accepted_by IS NULL AND accepted_at IS NULL AND revoked_at IS NOT NULL))
  );
  CREATE UNIQUE INDEX pairing_invitations_one_pending_per_couple_idx
    ON pairing_invitations(couple_id) WHERE status = 'pending';
  CREATE INDEX pairing_invitations_couple_created_idx ON pairing_invitations(couple_id, created_at DESC);

  CREATE TABLE couple_settings (
    couple_id TEXT PRIMARY KEY NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    timezone TEXT NOT NULL DEFAULT 'UTC',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  );

  CREATE TABLE member_preferences (
    couple_id TEXT NOT NULL,
    user_id TEXT NOT NULL,
    date_format TEXT NOT NULL DEFAULT 'DD MMM YYYY'
      CHECK (date_format IN ('DD MMM YYYY', 'DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD')),
    clock_format TEXT NOT NULL DEFAULT '12h' CHECK (clock_format IN ('12h', '24h')),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    PRIMARY KEY (couple_id, user_id),
    FOREIGN KEY (couple_id, user_id) REFERENCES couple_members(couple_id, user_id) ON DELETE CASCADE
  );

  CREATE TABLE important_dates (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 80),
    date_value TEXT NOT NULL,
    date_type TEXT NOT NULL DEFAULT 'custom' CHECK (date_type IN ('anniversary', 'birthday', 'custom')),
    notes TEXT,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  );
  CREATE INDEX important_dates_couple_date_idx ON important_dates(couple_id, date_value);

  CREATE TABLE meetings (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    title TEXT NOT NULL DEFAULT 'Our meeting' CHECK (length(trim(title)) BETWEEN 1 AND 100),
    status TEXT NOT NULL DEFAULT 'upcoming' CHECK (status IN ('upcoming', 'completed', 'cancelled')),
    starts_at TEXT NOT NULL,
    ends_at TEXT,
    location TEXT,
    notes TEXT,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    CHECK (ends_at IS NULL OR ends_at >= starts_at)
  );
  CREATE INDEX meetings_couple_starts_idx ON meetings(couple_id, starts_at);

  CREATE TABLE member_moods (
    couple_id TEXT NOT NULL,
    user_id TEXT NOT NULL,
    mood TEXT NOT NULL CHECK (mood IN ('happy', 'loved', 'calm', 'okay', 'low', 'stressed', 'sad', 'angry', 'tired', 'miss_you')),
    note TEXT,
    recorded_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    PRIMARY KEY (couple_id, user_id),
    FOREIGN KEY (couple_id, user_id) REFERENCES couple_members(couple_id, user_id) ON DELETE CASCADE
  );

  CREATE TABLE manual_milestones (
    id TEXT PRIMARY KEY NOT NULL,
    couple_id TEXT NOT NULL REFERENCES couples(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
    milestone_date TEXT NOT NULL,
    description TEXT,
    created_by TEXT NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  );
  CREATE INDEX manual_milestones_couple_date_idx ON manual_milestones(couple_id, milestone_date);
`;

export const initialSchemaMigration: DatabaseMigration = {
  version: 1,
  name: 'initial_schema',
  up: async (database) => database.execAsync(sql),
};
