export interface SupabaseConfig {
  url: string;
  publishableKey: string;
}

const URL_VARIABLE = 'EXPO_PUBLIC_SUPABASE_URL';
const KEY_VARIABLE = 'EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY';

function readEnvironment(): SupabaseConfig {
  return {
    url: process.env.EXPO_PUBLIC_SUPABASE_URL?.trim() ?? '',
    publishableKey: process.env.EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY?.trim() ?? '',
  };
}

/**
 * Returns a validated public Supabase configuration.
 * A missing configuration is handled explicitly instead of crashing during
 * module import, so the existing prototype can still boot before setup.
 */
export function getSupabaseConfig(): SupabaseConfig | null {
  const config = readEnvironment();

  if (!config.url || !config.publishableKey) {
    return null;
  }

  const isLocalUrl =
    config.url.startsWith('http://localhost') ||
    config.url.startsWith('http://127.0.0.1');

  if (!config.url.startsWith('https://') && !isLocalUrl) {
    throw new Error(
      `${URL_VARIABLE} must be an HTTPS URL (HTTP is allowed only for localhost).`,
    );
  }

  try {
    const parsedUrl = new URL(config.url);
    if (!parsedUrl.hostname || parsedUrl.pathname !== '/' || parsedUrl.search || parsedUrl.hash) {
      throw new Error('Invalid Supabase project URL.');
    }
  } catch {
    throw new Error(
      `${URL_VARIABLE} must be a valid Supabase project URL, for example https://your-project.supabase.co.`,
    );
  }

  if (
    config.publishableKey === 'your-supabase-publishable-key' ||
    config.publishableKey.length < 20
  ) {
    throw new Error(
      `${KEY_VARIABLE} must contain your Supabase publishable key, not a placeholder.`,
    );
  }

  return config;
}

export function getSupabaseConfigurationError(): string | null {
  const config = readEnvironment();

  if (!config.url || !config.publishableKey) {
    const missing = [
      !config.url ? URL_VARIABLE : null,
      !config.publishableKey ? KEY_VARIABLE : null,
    ].filter(Boolean);

    return `Supabase is not configured. Add ${missing.join(' and ')} to your local .env file.`;
  }

  try {
    getSupabaseConfig();
    return null;
  } catch (error) {
    return error instanceof Error ? error.message : 'Supabase configuration is invalid.';
  }
}
