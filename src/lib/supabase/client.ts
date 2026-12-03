import 'react-native-url-polyfill/auto';
import 'expo-sqlite/localStorage/install';

import { AppState, Platform } from 'react-native';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

import { getSupabaseConfig } from './config';

let supabaseClient: SupabaseClient | null = null;
let appStateSubscription: ReturnType<typeof AppState.addEventListener> | null = null;

/**
 * Lazily creates one Supabase client.
 *
 * Expo SQLite's localStorage adapter is already backed by the SQLite package
 * used by Priki, and avoids placing auth tokens in the feature database or
 * implementing a fragile custom storage adapter.
 */
export function getSupabaseClient(): SupabaseClient {
  if (supabaseClient) {
    return supabaseClient;
  }

  const config = getSupabaseConfig();

  if (!config) {
    throw new Error(
      'Supabase is not configured. Set EXPO_PUBLIC_SUPABASE_URL and EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY in .env.',
    );
  }

  supabaseClient = createClient(config.url, config.publishableKey, {
    auth: {
      storage: globalThis.localStorage,
      autoRefreshToken: true,
      persistSession: true,
      detectSessionInUrl: false,
    },
  });

  if (Platform.OS !== 'web' && !appStateSubscription) {
    appStateSubscription = AppState.addEventListener('change', (state) => {
      if (!supabaseClient) return;

      if (state === 'active') {
        supabaseClient.auth.startAutoRefresh();
      } else {
        supabaseClient.auth.stopAutoRefresh();
      }
    });

    if (AppState.currentState === 'active') {
      supabaseClient.auth.startAutoRefresh();
    }
  }

  return supabaseClient;
}

/** Indicates whether the public Supabase environment is configured correctly. */
export function isSupabaseConfigured(): boolean {
  return getSupabaseConfig() !== null;
}
