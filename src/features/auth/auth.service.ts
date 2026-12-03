import type { AuthError, Session, User } from '@supabase/supabase-js';

import { getSupabaseClient } from '@/lib/supabase/client';

export interface SignUpInput {
  displayName: string;
  email: string;
  password: string;
}

export interface SignInInput {
  email: string;
  password: string;
}

export interface SignUpResult {
  user: User | null;
  session: Session | null;
  requiresEmailConfirmation: boolean;
}

function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

function toUserFacingAuthError(error: AuthError): Error {
  const message = error.message.toLowerCase();

  if (message.includes('invalid login credentials')) {
    return new Error('The email or password you entered is incorrect.');
  }

  if (message.includes('email not confirmed')) {
    return new Error('Please verify your email address before signing in.');
  }

  if (message.includes('user already registered') || message.includes('already been registered')) {
    return new Error('An account with this email already exists. Try signing in instead.');
  }

  if (message.includes('password') && (message.includes('weak') || message.includes('at least'))) {
    return new Error('Your password does not meet the security requirements.');
  }

  if (message.includes('rate limit') || message.includes('too many requests')) {
    return new Error('Too many attempts. Please wait a moment and try again.');
  }

  if (
    message.includes('network request failed') ||
    message.includes('fetch failed') ||
    message.includes('unable to connect')
  ) {
    return new Error('Unable to connect. Check your internet connection and try again.');
  }

  return new Error(error.message || 'Authentication failed. Please try again.');
}

function validateEmail(email: string): string {
  const normalized = normalizeEmail(email);
  if (!normalized || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalized)) {
    throw new Error('Enter a valid email address.');
  }
  return normalized;
}

export async function signUp(input: SignUpInput): Promise<SignUpResult> {
  const displayName = input.displayName.trim();
  if (!displayName) {
    throw new Error('Enter your name to create an account.');
  }
  if (displayName.length > 60) {
    throw new Error('Your name must be 60 characters or fewer.');
  }
  if (input.password.length < 8) {
    throw new Error('Your password must contain at least 8 characters.');
  }

  const { data, error } = await getSupabaseClient().auth.signUp({
    email: validateEmail(input.email),
    password: input.password,
    options: {
      data: {
        display_name: displayName,
      },
    },
  });

  if (error) throw toUserFacingAuthError(error);

  return {
    user: data.user,
    session: data.session,
    requiresEmailConfirmation: Boolean(data.user && !data.session),
  };
}

export async function signIn(input: SignInInput): Promise<{
  user: User;
  session: Session;
}> {
  if (!input.password) {
    throw new Error('Enter your password.');
  }

  const { data, error } = await getSupabaseClient().auth.signInWithPassword({
    email: validateEmail(input.email),
    password: input.password,
  });

  if (error) throw toUserFacingAuthError(error);
  if (!data.user || !data.session) {
    throw new Error('Sign-in completed without an active session. Please try again.');
  }

  return {
    user: data.user,
    session: data.session,
  };
}

export async function signOut(): Promise<void> {
  const { error } = await getSupabaseClient().auth.signOut({ scope: 'local' });
  if (error) throw toUserFacingAuthError(error);
}
