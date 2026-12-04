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

interface IdentityState {
  userId: string;
  profile: Profile | null;
  status: Exclude<IdentityStatus, 'idle'>;
  error: string | null;
}

const IdentityContext = createContext<IdentityContextValue | undefined>(undefined);

interface IdentityProviderProps {
  children: ReactNode;
}

export function IdentityProvider({ children }: IdentityProviderProps) {
  const { user, status: authStatus } = useAuth();
  const userId = user?.id ?? null;
  const [identityState, setIdentityState] = useState<IdentityState | null>(null);
  const requestId = useRef(0);

  const loadProfile = useCallback(async (targetUserId: string) => {
    const currentRequestId = ++requestId.current;

    setIdentityState({
      userId: targetUserId,
      profile: null,
      status: 'loading',
      error: null,
    });

    try {
      const nextProfile = await getProfile(targetUserId);
      if (requestId.current !== currentRequestId) return;

      setIdentityState({
        userId: targetUserId,
        profile: nextProfile,
        status: 'ready',
        error: null,
      });
    } catch (loadError) {
      if (requestId.current !== currentRequestId) return;

      setIdentityState({
        userId: targetUserId,
        profile: null,
        status: 'error',
        error:
          loadError instanceof Error
            ? loadError.message
            : 'Unable to load your Priki profile. Please try again.',
      });
    }
  }, []);

  useEffect(() => {
    // Invalidate in-flight requests whenever the authenticated identity changes.
    requestId.current += 1;

    if (authStatus === 'authenticated' && userId) {
      void loadProfile(userId);
    }
  }, [authStatus, userId, loadProfile]);

  const refreshProfile = useCallback(async () => {
    if (!userId || authStatus !== 'authenticated') return;
    await loadProfile(userId);
  }, [authStatus, loadProfile, userId]);

  // Key the cached result by user ID. This immediately hides a previous user's
  // profile on sign-out or account switch without synchronously setting state
  // inside an effect.
  const currentState =
    authStatus === 'authenticated' && userId && identityState?.userId === userId
      ? identityState
      : null;

  const status: IdentityStatus =
    authStatus !== 'authenticated' || !userId
      ? 'idle'
      : currentState?.status ?? 'loading';

  const value = useMemo<IdentityContextValue>(
    () => ({
      profile: currentState?.profile ?? null,
      status,
      isLoading: status === 'loading',
      error: currentState?.error ?? null,
      refreshProfile,
    }),
    [currentState, status, refreshProfile],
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
