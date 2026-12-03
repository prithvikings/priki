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
import type { Session, User } from '@supabase/supabase-js';

import { getSupabaseClient } from '@/lib/supabase/client';

import {
  signIn as signInWithPassword,
  signOut as signOutCurrentSession,
  signUp as registerWithEmail,
  type SignInInput,
  type SignUpInput,
  type SignUpResult,
} from './auth.service';

export type AuthStatus = 'initializing' | 'authenticated' | 'unauthenticated';

interface AuthContextValue {
  session: Session | null;
  user: User | null;
  status: AuthStatus;
  isLoading: boolean;
  initializationError: string | null;
  signUp: (input: SignUpInput) => Promise<SignUpResult>;
  signIn: (input: SignInInput) => Promise<void>;
  signOut: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | undefined>(undefined);

interface AuthProviderProps {
  children: ReactNode;
}

export function AuthProvider({ children }: AuthProviderProps) {
  const [session, setSession] = useState<Session | null>(null);
  const [status, setStatus] = useState<AuthStatus>('initializing');
  const [initializationError, setInitializationError] = useState<string | null>(null);
  const authEventReceived = useRef(false);

  useEffect(() => {
    let isMounted = true;
    let unsubscribe: (() => void) | undefined;

    async function initializeAuth() {
      try {
        const supabase = getSupabaseClient();
        const {
          data: { subscription },
        } = supabase.auth.onAuthStateChange((_event, nextSession) => {
          authEventReceived.current = true;
          if (!isMounted) return;

          setSession(nextSession);
          setStatus(nextSession ? 'authenticated' : 'unauthenticated');
          setInitializationError(null);
        });
        unsubscribe = () => subscription.unsubscribe();

        const { data, error } = await supabase.auth.getSession();
        if (error) throw error;

        // The auth listener can receive a newer state while getSession is pending.
        if (!isMounted || authEventReceived.current) return;

        setSession(data.session);
        setStatus(data.session ? 'authenticated' : 'unauthenticated');
      } catch (error) {
        if (!isMounted || authEventReceived.current) return;

        setSession(null);
        setStatus('unauthenticated');
        setInitializationError(
          error instanceof Error
            ? error.message
            : 'Unable to restore your session. Please try again.',
        );
      }
    }

    void initializeAuth();

    return () => {
      isMounted = false;
      unsubscribe?.();
    };
  }, []);

  const signUp = useCallback((input: SignUpInput) => registerWithEmail(input), []);

  const signIn = useCallback(async (input: SignInInput) => {
    await signInWithPassword(input);
  }, []);

  const signOut = useCallback(async () => {
    await signOutCurrentSession();
  }, []);

  const value = useMemo<AuthContextValue>(
    () => ({
      session,
      user: session?.user ?? null,
      status,
      isLoading: status === 'initializing',
      initializationError,
      signUp,
      signIn,
      signOut,
    }),
    [session, status, initializationError, signUp, signIn, signOut],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth must be used within an AuthProvider.');
  }
  return context;
}
