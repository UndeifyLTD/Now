import { useEffect, useRef } from 'react';
import { Button, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { SIGN_IN_REASONS, useSession } from '../session/session';

// The short explanation before sign-in (FR-AUTH-02). Phone sign-in itself is APP-10.
export default function SignInScreen() {
  const { pendingAction, completeSignIn, cancelSignIn } = useSession();
  const finished = useRef(false);

  // Leaving without signing in drops the waiting action.
  useEffect(
    () => () => {
      if (!finished.current) cancelSignIn();
    },
    [cancelSignIn],
  );

  const reason = pendingAction ? SIGN_IN_REASONS[pendingAction] : 'Sign in to NOW.';

  return (
    <SafeAreaView style={styles.screen}>
      <View style={styles.body}>
        <Text style={styles.title}>Sign in</Text>
        <Text style={styles.reason}>{reason}</Text>
        <Button title="Continue with phone" disabled onPress={() => undefined} />
        <Text style={styles.note}>Phone sign-in arrives in APP-10.</Text>
        {__DEV__ ? (
          // Development builds only: Metro removes this branch from preview and store builds.
          <Button
            title="Continue as test member (development only)"
            onPress={() => {
              finished.current = true;
              completeSignIn('dev-member');
            }}
          />
        ) : null}
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1 },
  body: { flex: 1, justifyContent: 'center', gap: 16, padding: 24 },
  title: { fontSize: 28, fontWeight: '700' },
  reason: { fontSize: 17 },
  note: { fontSize: 13, opacity: 0.7 },
});
