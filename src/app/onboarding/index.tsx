import { useState } from 'react';
import { ActivityIndicator, StyleSheet, View } from 'react-native';
import { Redirect } from 'expo-router';

import { useAuth } from '@/features/auth';
import { useIdentity } from '@/features/identity';
import { useRelationship } from '@/features/relationship';
import { PrikiText, PrimaryButton, SecondaryButton, ScreenContainer } from '@/components';
import { colors, radius, spacing } from '@/theme';

export default function OnboardingScreen() {
  const { status: authStatus, signOut } = useAuth();
  const { profile, status: identityStatus, refreshProfile } = useIdentity();
  const { status: relationshipStatus, relationship, error, refreshRelationship } = useRelationship();
  const [busy, setBusy] = useState(false);

  if (authStatus === 'initializing' || identityStatus === 'loading' || relationshipStatus === 'loading') {
    return (
      <View style={styles.centered}>
        <ActivityIndicator color={colors.accent} />
        <PrikiText variant="caption">Getting things ready…</PrikiText>
      </View>
    );
  }

  if (authStatus !== 'authenticated') return <Redirect href="/auth" />;
  if (identityStatus === 'error' || relationshipStatus === 'error') {
    return (
      <ScreenContainer contentStyle={styles.content}>
        <PrikiText variant="display" style={styles.title}>A little pause</PrikiText>
        <PrikiText style={styles.body}>{error ?? 'We could not load your account details.'}</PrikiText>
        <PrimaryButton title="Try again" onPress={() => void (identityStatus === 'error' ? refreshProfile() : refreshRelationship())} />
        <SecondaryButton title="Sign out" onPress={() => void signOut()} />
      </ScreenContainer>
    );
  }
  if (relationshipStatus === 'paired') return <Redirect href="/(tabs)" />;

  const hasHistory = relationshipStatus === 'archived' ||
    (relationship?.status !== 'paired' && (relationship?.history.length ?? 0) > 0);

  async function handleSignOut() {
    setBusy(true);
    try {
      await signOut();
    } finally {
      setBusy(false);
    }
  }

  return (
    <ScreenContainer contentStyle={styles.content}>
      <View style={styles.illustration}>
        <PrikiText style={styles.heart}>♡</PrikiText>
      </View>
      <PrikiText variant="overline" style={styles.eyebrow}>YOUR NEXT CHAPTER</PrikiText>
      <PrikiText variant="display" style={styles.title}>
        {hasHistory ? 'A new chapter, at your pace' : 'Every little world starts with two'}
      </PrikiText>
      <PrikiText style={styles.body}>
        {hasHistory
          ? 'Your previous relationship history is still preserved. You can start a new pairing when you are ready.'
          : 'Your account is ready. The next step is to connect with your person so you can start building your shared space.'}
      </PrikiText>
      <View style={styles.profileCard}>
        <PrikiText variant="caption">SIGNED IN AS</PrikiText>
        <PrikiText variant="h3">{profile?.display_name || 'Your Priki account'}</PrikiText>
        <PrikiText variant="caption">Your profile is set up and ready.</PrikiText>
      </View>
      <View style={styles.noticeCard}>
        <PrikiText variant="title">Pairing setup is coming next</PrikiText>
        <PrikiText variant="caption">
          Couple creation and invite acceptance will be added in the pairing checkpoint. Nothing has been created automatically.
        </PrikiText>
      </View>
      <SecondaryButton title="Sign out" onPress={handleSignOut} disabled={busy} />
      {busy ? <ActivityIndicator color={colors.accent} /> : null}
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  content: { justifyContent: 'center', gap: spacing.lg },
  centered: { flex: 1, backgroundColor: colors.background, alignItems: 'center', justifyContent: 'center', gap: spacing.md },
  illustration: { width: 76, height: 76, borderRadius: radius['2xl'], backgroundColor: colors.surfaceMuted, alignItems: 'center', justifyContent: 'center', alignSelf: 'center', marginBottom: spacing.sm },
  heart: { color: colors.accent, fontSize: 50, lineHeight: 56 },
  eyebrow: { textAlign: 'center' },
  title: { textAlign: 'center' },
  body: { color: colors.textSecondary, textAlign: 'center', lineHeight: 24 },
  profileCard: { padding: spacing.xl, borderRadius: radius.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, gap: spacing.xs },
  noticeCard: { padding: spacing.xl, borderRadius: radius.lg, backgroundColor: colors.surfaceMuted, gap: spacing.sm },
});
