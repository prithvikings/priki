import { getSupabaseClient } from '@/lib/supabase/client';

export interface Profile {
  id: string;
  display_name: string;
  avatar_path: string | null;
  created_at: string;
  updated_at: string;
}

export class ProfileNotFoundError extends Error {
  constructor(userId: string) {
    super(`No Priki profile exists for authenticated user ${userId}.`);
    this.name = 'ProfileNotFoundError';
  }
}

/**
 * Loads the profile created by the database's auth.users trigger.
 * This deliberately never inserts or upserts a profile from the client.
 */
export async function getProfile(userId: string): Promise<Profile> {
  const { data, error } = await getSupabaseClient()
    .from('profiles')
    .select('id, display_name, avatar_path, created_at, updated_at')
    .eq('id', userId)
    .maybeSingle();

  if (error) {
    throw new Error(error.message || 'Unable to load your Priki profile.');
  }

  if (!data) {
    throw new ProfileNotFoundError(userId);
  }

  return data as Profile;
}
