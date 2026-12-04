import { useState, type ComponentProps } from 'react';
import {
  ActivityIndicator,
  KeyboardAvoidingView,
  Platform,
  ScrollView,
  StyleSheet,
  TextInput,
  View,
} from 'react-native';
import { Redirect, useRouter } from 'expo-router';

import { useAuth } from '@/features/auth';
import { useIdentity } from '@/features/identity';
import { useRelationship } from '@/features/relationship';
import { PrikiText, PrimaryButton, SecondaryButton } from '@/components';
import { colors, radius, spacing, typography } from '@/theme';

type AuthMode = 'signin' | 'signup';

export default function AuthScreen() {
  const router = useRouter();
  const { status: authStatus, signIn, signUp } = useAuth();
  const { status: identityStatus } = useIdentity();
  const { status: relationshipStatus } = useRelationship();

  const [mode, setMode] = useState<AuthMode>('signin');
  const [displayName, setDisplayName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  if (authStatus === 'initializing') {
    return <LoadingScreen />;
  }

  if (authStatus === 'authenticated') {
    if (identityStatus === 'loading' || identityStatus === 'idle') return <LoadingScreen />;
    if (identityStatus === 'error') {
      return <StatusScreen title="We couldn't load your profile" message="Please try again after checking your connection." />;
    }
    if (relationshipStatus === 'loading' || relationshipStatus === 'idle') return <LoadingScreen />;
    if (relationshipStatus === 'error') {
      return <StatusScreen title="We couldn't load your relationship" message="Please try again after checking your connection." />;
    }
    return <Redirect href={relationshipStatus === 'paired' ? '/(tabs)' : '/onboarding'} />;
  }

  async function handleSubmit() {
    setError(null);
    setNotice(null);
    setBusy(true);
    try {
      if (mode === 'signup') {
        const result = await signUp({ displayName, email, password });
        if (result.requiresEmailConfirmation) {
          setNotice('Your account has been created. Check your inbox to verify your email, then come back to sign in.');
          setMode('signin');
          setPassword('');
        } else {
          router.replace('/onboarding');
        }
      } else {
        await signIn({ email, password });
        router.replace('/');
      }
    } catch (submitError) {
      setError(submitError instanceof Error ? submitError.message : 'Something went wrong. Please try again.');
    } finally {
      setBusy(false);
    }
  }

  const canSubmit =
    email.trim().length > 0 &&
    password.length > 0 &&
    (mode === 'signin' || displayName.trim().length > 0);

  return (
    <KeyboardAvoidingView
      style={styles.safeArea}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
    >
      <ScrollView contentContainerStyle={styles.scroll} keyboardShouldPersistTaps="handled">
        <View style={styles.content}>
          <View style={styles.brandMark}>
            <PrikiText style={styles.heart}>♡</PrikiText>
          </View>
          <PrikiText variant="overline" style={styles.eyebrow}>A LITTLE CLOSER, EVERY DAY</PrikiText>
          <PrikiText variant="display" style={styles.title}>
            {mode === 'signin' ? 'Welcome back' : 'Your little world starts here'}
          </PrikiText>
          <PrikiText style={styles.subtitle}>
            {mode === 'signin'
              ? 'Sign in to pick up where the two of you left off.'
              : 'Create your account. You can invite your person once you’re in.'}
          </PrikiText>

          <View style={styles.form}>
            {mode === 'signup' ? (
              <Field label="Your name" value={displayName} onChangeText={setDisplayName} placeholder="What should we call you?" autoCapitalize="words" />
            ) : null}
            <Field label="Email address" value={email} onChangeText={setEmail} placeholder="you@example.com" keyboardType="email-address" autoCapitalize="none" />
            <Field label="Password" value={password} onChangeText={setPassword} placeholder="At least 8 characters" secureTextEntry />
            {error ? <PrikiText style={styles.error}>{error}</PrikiText> : null}
            {notice ? <PrikiText style={styles.notice}>{notice}</PrikiText> : null}
            <PrimaryButton
              title={mode === 'signin' ? 'Sign in' : 'Create account'}
              onPress={handleSubmit}
              loading={busy}
              disabled={!canSubmit}
            />
          </View>

          <View style={styles.switchRow}>
            <PrikiText variant="caption">
              {mode === 'signin' ? "New to Priki? " : 'Already have an account? '}
            </PrikiText>
            <PrikiText
              accessibilityRole="button"
              onPress={() => {
                setMode(mode === 'signin' ? 'signup' : 'signin');
                setError(null);
                setNotice(null);
              }}
              style={styles.switchText}
            >
              {mode === 'signin' ? 'Create an account' : 'Sign in'}
            </PrikiText>
          </View>
        </View>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

function Field({
  label,
  ...props
}: ComponentProps<typeof TextInput> & { label: string }) {
  return (
    <View style={styles.field}>
      <PrikiText variant="caption" style={styles.fieldLabel}>{label}</PrikiText>
      <TextInput
        {...props}
        placeholderTextColor={colors.textTertiary}
        selectionColor={colors.accent}
        style={styles.input}
        autoCorrect={false}
      />
    </View>
  );
}

function LoadingScreen() {
  return (
    <View style={styles.centered}>
      <ActivityIndicator color={colors.accent} />
      <PrikiText variant="caption" style={styles.loadingText}>Getting your little world ready…</PrikiText>
    </View>
  );
}

function StatusScreen({ title, message }: { title: string; message: string }) {
  const { signOut } = useAuth();
  return (
    <View style={styles.centered}>
      <PrikiText variant="h2">{title}</PrikiText>
      <PrikiText style={styles.subtitle}>{message}</PrikiText>
      <SecondaryButton title="Sign out" onPress={() => void signOut()} />
    </View>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: colors.background },
  scroll: { flexGrow: 1, justifyContent: 'center', alignItems: 'center', padding: spacing['2xl'] },
  content: { width: '100%', maxWidth: 440, paddingVertical: spacing['3xl'] },
  brandMark: { width: 64, height: 64, borderRadius: radius.xl, backgroundColor: colors.surfaceMuted, alignItems: 'center', justifyContent: 'center', alignSelf: 'center', marginBottom: spacing.xl },
  heart: { color: colors.accent, fontSize: 42, lineHeight: 48 },
  eyebrow: { textAlign: 'center', marginBottom: spacing.sm },
  title: { textAlign: 'center', marginBottom: spacing.sm },
  subtitle: { ...typography.body, color: colors.textSecondary, textAlign: 'center', marginBottom: spacing['2xl'] },
  form: { gap: spacing.lg },
  field: { gap: spacing.xs },
  fieldLabel: { color: colors.text, fontWeight: '600' },
  input: { minHeight: 54, borderWidth: 1, borderColor: colors.border, borderRadius: radius.md, backgroundColor: colors.surface, paddingHorizontal: spacing.lg, color: colors.text, fontSize: 15 },
  error: { color: '#B54758' },
  notice: { color: colors.success },
  switchRow: { flexDirection: 'row', justifyContent: 'center', alignItems: 'center', marginTop: spacing['2xl'] },
  switchText: { ...typography.bodyMedium, color: colors.accent },
  centered: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: spacing['2xl'], gap: spacing.lg, backgroundColor: colors.background },
  loadingText: { marginTop: spacing.sm },
});
