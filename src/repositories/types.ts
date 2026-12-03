export interface VersionedRow {
  created_at: string;
  updated_at: string;
  version: number;
}

export interface ProfileRow extends VersionedRow {
  id: string;
  display_name: string;
  avatar_path: string | null;
}

export interface CoupleRow extends VersionedRow {
  id: string;
  created_by: string | null;
  status: 'active' | 'archived';
  archived_at: string | null;
}

export interface ImportantDateRow extends VersionedRow {
  id: string;
  couple_id: string;
  title: string;
  date_value: string;
  date_type: 'anniversary' | 'birthday' | 'custom';
  notes: string | null;
  created_by: string;
}

export interface MeetingRow extends VersionedRow {
  id: string;
  couple_id: string;
  title: string;
  status: 'upcoming' | 'completed' | 'cancelled';
  starts_at: string;
  ends_at: string | null;
  location: string | null;
  notes: string | null;
  created_by: string;
}

export interface ManualMilestoneRow extends VersionedRow {
  id: string;
  couple_id: string;
  title: string;
  milestone_date: string;
  description: string | null;
  created_by: string;
}

export interface MemoryRow extends VersionedRow {
  id: string;
  couple_id: string;
  title: string;
  description: string;
  memory_date: string;
  created_by: string;
  deleted_at: string | null;
}

export interface LoveNoteRow extends VersionedRow {
  id: string;
  couple_id: string;
  sender_id: string;
  recipient_id: string;
  title: string;
  body: string;
  status: 'draft' | 'scheduled' | 'sent' | 'delivered' | 'opened' | 'cancelled';
  scheduled_for: string | null;
  sent_at: string | null;
  delivered_at: string | null;
  opened_at: string | null;
}

export interface DailyPromptRow {
  id: string;
  couple_id: string;
  question_id: string;
  local_date: string;
  timezone: string;
  question_text: string;
  category: string;
  cycle_number: number;
  assigned_at: string;
}

export interface OwnDailyAnswerRow {
  id: string;
  prompt_id: string;
  couple_id: string;
  user_id: string;
  answer_text: string;
  submitted_at: string;
  updated_at: string;
  version: number;
}

export interface NotificationRow {
  id: string;
  couple_id: string;
  recipient_id: string;
  actor_id: string | null;
  notification_type: 'love_note' | 'daily_us' | 'affection' | 'meeting' | 'milestone' | 'system';
  title: string;
  body: string;
  entity_type: string | null;
  entity_id: string | null;
  dedupe_key: string;
  read_at: string | null;
  dismissed_at: string | null;
  created_at: string;
}

export interface RepositoryContext {
  coupleId: string;
  userId: string;
  now: string;
}
