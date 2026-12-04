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

function toIdentityError(error: unknown): string {
  return error instanceof Error
    ? error.message
    : 'Unable to load your Priki profile. Please try again.';
}

export function IdentityProvider({ children }: IdentityProviderProps) {
  const { user, status: authStatus } = useAuth();
  const userId = user?.id ?? null;
  const [identityState, setIdentityState] = useState<IdentityState | null>(null);
  const requestId = useRef(0);

  useEffect(() => {
    const currentRequestId = ++requestId.current;
    let cancelled = false;

    if (authStatus === 'authenticated' && userId) {
      const targetUserId = userId;

      async function resolveIdentity() {
        try {
          const profile = await getProfile(targetUserId);
          if (cancelled || requestId.current !== currentRequestId) return;

          setIdentityState({
            userId: targetUserId,
            profile,
            status: 'ready',
            error: null,
          });
        } catch (error) {
          if (cancelled || requestId.current !== currentRequestId) return;

          setIdentityState({
            userId: targetUserId,
            profile: null,
            status: 'error',
            error: toIdentityError(error),
          });
        }
      }

      void resolveIdentity();
    }

    return () => {
      cancelled = true;
    };
  }, [authStatus, userId]);

  const refreshProfile = useCallback(async () => {
    if (!userId || authStatus !== 'authenticated') return;

    const targetUserId = userId;
    const currentRequestId = ++requestId.current;

    try {
      const profile = await getProfile(targetUserId);
      if (requestId.current !== currentRequestId) return;

      setIdentityState({
        userId: targetUserId,
        profile,
        status: 'ready',
        error: null,
      });
    } catch (error) {
      if (requestId.current !== currentRequestId) return;

      setIdentityState({
        userId: targetUserId,
        profile: null,
        status: 'error',
        error: toIdentityError(error),
      });
    }
  }, [authStatus, userId]);

  // Key the cached result by user ID so a previous account's profile is never
  // exposed after sign-out or an account switch.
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
