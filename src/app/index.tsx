import { ActivityIndicator, StyleSheet, View } from 'react-native';
import { Redirect } from 'expo-router';

import { PrikiText } from '@/components';
import { useAuth } from '@/features/auth';
import { useIdentity } from '@/features/identity';
import { useRelationship } from '@/features/relationship';
import { colors, spacing } from '@/theme';

export default function IndexRoute() {
  const { status: authStatus } = useAuth();
  const { status: identityStatus } = useIdentity();
  const { status: relationshipStatus } = useRelationship();

  if (authStatus === 'initializing') return <Loading />;
  if (authStatus === 'unauthenticated') return <Redirect href="/auth" />;

  if (identityStatus === 'loading' || identityStatus === 'idle') return <Loading />;
  if (identityStatus === 'error') return <Redirect href="/auth" />;

  if (relationshipStatus === 'loading' || relationshipStatus === 'idle') return <Loading />;
  if (relationshipStatus === 'error') return <Redirect href="/auth" />;

  return <Redirect href={relationshipStatus === 'paired' ? '/(tabs)' : '/onboarding'} />;
}

function Loading() {
  return (
    <View style={styles.container}>
      <ActivityIndicator color={colors.accent} />
      <PrikiText variant="caption">Getting your little world ready…</PrikiText>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: spacing.md, backgroundColor: colors.background },
});
