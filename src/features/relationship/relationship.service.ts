import { getSupabaseClient } from '@/lib/supabase/client';

export interface Couple {
  id: string;
  created_by: string | null;
  status: 'active' | 'archived';
  archived_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface RelationshipHistoryItem {
  coupleId: string;
  coupleStatus: 'active' | 'archived';
  joinedAt: string;
  endedAt: string | null;
  archivedAt: string | null;
}

export interface ActiveRelationship {
  couple: Couple;
  memberIds: string[];
  currentUserId: string;
}

export type RelationshipResolution =
  | {
      status: 'paired';
      activeRelationship: ActiveRelationship;
      history: RelationshipHistoryItem[];
    }
  | {
      status: 'unpaired' | 'archived';
      activeRelationship: null;
      history: RelationshipHistoryItem[];
    };

interface CoupleRecord {
  id: string;
  created_by: string | null;
  status: 'active' | 'archived';
  archived_at: string | null;
  created_at: string;
  updated_at: string;
}

interface MembershipRecord {
  couple_id: string;
  user_id: string;
  status: 'active' | 'ended';
  joined_at: string;
  ended_at: string | null;
  couples: CoupleRecord | CoupleRecord[] | null;
}

function getJoinedCouple(
  relation: MembershipRecord['couples'],
): CoupleRecord | null {
  if (Array.isArray(relation)) return relation[0] ?? null;
  return relation;
}

/**
 * Resolves the authenticated user's current couple and retained membership
 * history. This is read-only: pairing and couple creation use explicit RPCs
 * in a later checkpoint, never as a side effect of resolution.
 */
export async function getRelationship(
  userId: string,
): Promise<RelationshipResolution> {
  const { data, error } = await getSupabaseClient()
    .from('couple_members')
    .select(
      'couple_id, user_id, status, joined_at, ended_at, couples!inner(id, created_by, status, archived_at, created_at, updated_at)',
    )
    .eq('user_id', userId)
    .order('joined_at', { ascending: false });

  if (error) {
    throw new Error(error.message || 'Unable to load your relationship.');
  }

  const memberships = (data ?? []) as unknown as MembershipRecord[];
  const normalized = memberships
    .map((membership) => ({
      membership,
      couple: getJoinedCouple(membership.couples),
    }))
    .filter(
      (item): item is { membership: MembershipRecord; couple: CoupleRecord } =>
        item.couple !== null,
    );

  const active = normalized.find(
    ({ membership, couple }) =>
      membership.status === 'active' && couple.status === 'active',
  );

  const history: RelationshipHistoryItem[] = normalized
    .filter(({ membership, couple }) =>
      active
        ? membership.couple_id !== active.membership.couple_id
        : membership.status !== 'active' || couple.status !== 'active',
    )
    .map(({ membership, couple }) => ({
      coupleId: couple.id,
      coupleStatus: couple.status,
      joinedAt: membership.joined_at,
      endedAt: membership.ended_at,
      archivedAt: couple.archived_at,
    }));

  if (!active) {
    return {
      status: history.some((item) => item.coupleStatus === 'archived')
        ? 'archived'
        : 'unpaired',
      activeRelationship: null,
      history,
    };
  }

  const { data: memberRows, error: membersError } = await getSupabaseClient()
    .from('couple_members')
    .select('user_id')
    .eq('couple_id', active.couple.id)
    .eq('status', 'active');

  if (membersError) {
    throw new Error(membersError.message || 'Unable to load couple members.');
  }

  const memberIds = [...new Set((memberRows ?? []).map((member) => member.user_id))];

  if (!memberIds.includes(userId)) {
    throw new Error('Your active relationship membership could not be verified.');
  }

  return {
    status: 'paired',
    activeRelationship: {
      couple: active.couple,
      memberIds,
      currentUserId: userId,
    },
    history,
  };
}
