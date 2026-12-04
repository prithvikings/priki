import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from 'react';

import { useAuth } from '@/features/auth';
import { getProfile, type Profile } from './identity.service';

export type IdentityStatus = 'idle' | 'loading' | 'ready' | 'error';

interface IdentityContextValue {
  profile: Profile | null;
  status: IdentityStatus;
  isLoading: boolean;
  error: string | null;
  refreshProfile: () => Promise<void>;
}

const IdentityContext = createContext<IdentityContextValue | undefined>(undefined);

interface IdentityProviderProps {
  children: ReactNode;
}

export function IdentityProvider({ children }: IdentityProviderProps) {
  const { user, status: authStatus } = useAuth();
  const userId = user?.id ?? null;
  const [profile, setProfile] = useState<Profile | null>(null);
  const [status, setStatus] = useState<IdentityStatus>('idle');
  const [error, setError] = useState<string | null>(null);
  const requestId = useRef(0);

  const loadProfile = useCallback(async (targetUserId: string) => {
    const currentRequestId = ++requestId.current;
    setStatus('loading');
    setError(null);

    try {
      const nextProfile = await getProfile(targetUserId);
      if (requestId.current !== currentRequestId) return;

      setProfile(nextProfile);
      setStatus('ready');
    } catch (loadError) {
      if (requestId.current !== currentRequestId) return;

      setProfile(null);
      setError(
        loadError instanceof Error
          ? loadError.message
          : 'Unable to load your Priki profile. Please try again.',
      );
      setStatus('error');
    }
  }, []);

  useEffect(() => {
    // Invalidate in-flight requests whenever the authenticated identity changes.
    requestId.current += 1;

    if (authStatus === 'initializing') {
      setProfile(null);
      setError(null);
      setStatus('idle');
      return;
    }

    if (!userId) {
      setProfile(null);
      setError(null);
      setStatus('idle');
      return;
    }

    void loadProfile(userId);
  }, [authStatus, userId, loadProfile]);

  const refreshProfile = useCallback(async () => {
    if (!userId || authStatus !== 'authenticated') return;
    await loadProfile(userId);
  }, [authStatus, loadProfile, userId]);

  const value = useMemo<IdentityContextValue>(
    () => ({
      profile,
      status,
      isLoading: status === 'loading',
      error,
      refreshProfile,
    }),
    [profile, status, error, refreshProfile],
  );

  return <IdentityContext.Provider value={value}>{children}</IdentityContext.Provider>;
}

export function useIdentity(): IdentityContextValue {
  const context = useContext(IdentityContext);
  if (!context) {
    throw new Error('useIdentity must be used within an IdentityProvider.');
  }
  return context;
}
