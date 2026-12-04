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
import { useIdentity } from '@/features/identity';
import {
  getRelationship,
  type RelationshipResolution,
} from './relationship.service';

export type RelationshipStatus =
  | 'idle'
  | 'loading'
  | 'paired'
  | 'unpaired'
  | 'archived'
  | 'error';

interface RelationshipContextValue {
  relationship: RelationshipResolution | null;
  status: RelationshipStatus;
  isLoading: boolean;
  error: string | null;
  refreshRelationship: () => Promise<void>;
}

interface RelationshipState {
  userId: string;
  result: RelationshipResolution | null;
  status: Exclude<RelationshipStatus, 'idle' | 'loading'>;
  error: string | null;
}

const RelationshipContext = createContext<RelationshipContextValue | undefined>(
  undefined,
);

interface RelationshipProviderProps {
  children: ReactNode;
}

function toRelationshipError(error: unknown): string {
  return error instanceof Error
    ? error.message
    : 'Unable to load your relationship. Please try again.';
}

export function RelationshipProvider({ children }: RelationshipProviderProps) {
  const { user, status: authStatus } = useAuth();
  const { status: identityStatus } = useIdentity();
  const userId = user?.id ?? null;
  const [relationshipState, setRelationshipState] =
    useState<RelationshipState | null>(null);
  const requestId = useRef(0);

  useEffect(() => {
    const currentRequestId = ++requestId.current;
    let cancelled = false;

    if (
      authStatus === 'authenticated' &&
      userId &&
      identityStatus === 'ready'
    ) {
      const targetUserId = userId;

      async function resolveRelationship() {
        try {
          const result = await getRelationship(targetUserId);
          if (cancelled || requestId.current !== currentRequestId) return;

          setRelationshipState({
            userId: targetUserId,
            result,
            status: result.status,
            error: null,
          });
        } catch (error) {
          if (cancelled || requestId.current !== currentRequestId) return;

          setRelationshipState({
            userId: targetUserId,
            result: null,
            status: 'error',
            error: toRelationshipError(error),
          });
        }
      }

      void resolveRelationship();
    }

    return () => {
      cancelled = true;
    };
  }, [authStatus, identityStatus, userId]);

  const refreshRelationship = useCallback(async () => {
    if (
      !userId ||
      authStatus !== 'authenticated' ||
      identityStatus !== 'ready'
    ) {
      return;
    }

    const targetUserId = userId;
    const currentRequestId = ++requestId.current;

    try {
      const result = await getRelationship(targetUserId);
      if (requestId.current !== currentRequestId) return;

      setRelationshipState({
        userId: targetUserId,
        result,
        status: result.status,
        error: null,
      });
    } catch (error) {
      if (requestId.current !== currentRequestId) return;

      setRelationshipState({
        userId: targetUserId,
        result: null,
        status: 'error',
        error: toRelationshipError(error),
      });
    }
  }, [authStatus, identityStatus, userId]);

  const currentState =
    authStatus === 'authenticated' &&
    identityStatus === 'ready' &&
    userId &&
    relationshipState?.userId === userId
      ? relationshipState
      : null;

  const status: RelationshipStatus =
    authStatus !== 'authenticated' || !userId
      ? 'idle'
      : identityStatus === 'error'
        ? 'error'
        : identityStatus !== 'ready'
          ? 'loading'
          : currentState?.status ?? 'loading';

  const value = useMemo<RelationshipContextValue>(
    () => ({
      relationship: currentState?.result ?? null,
      status,
      isLoading: status === 'loading',
      error:
        identityStatus === 'error'
          ? 'Your profile could not be loaded, so your relationship could not be resolved.'
          : currentState?.error ?? null,
      refreshRelationship,
    }),
    [currentState, identityStatus, status, refreshRelationship],
  );

  return (
    <RelationshipContext.Provider value={value}>
      {children}
    </RelationshipContext.Provider>
  );
}

export function useRelationship(): RelationshipContextValue {
  const context = useContext(RelationshipContext);
  if (!context) {
    throw new Error(
      'useRelationship must be used within a RelationshipProvider.',
    );
  }
  return context;
}
