import { Stack, usePathname, useRouter } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { useCallback } from 'react';

import { DataProvider } from '../data/query';
import { SessionProvider } from '../session/session';

export default function RootLayout() {
  const router = useRouter();
  const pathname = usePathname();
  // Never stack a second sign-in screen on top of an open one.
  const openSignIn = useCallback(() => {
    if (pathname !== '/sign-in') router.push('/sign-in');
  }, [router, pathname]);
  const closeSignIn = useCallback(() => {
    if (router.canGoBack()) router.back();
  }, [router]);

  return (
    <SessionProvider onSignInNeeded={openSignIn} onSignInDone={closeSignIn}>
      <DataProvider>
        <StatusBar style="auto" />
        <Stack screenOptions={{ headerShown: false }}>
          <Stack.Screen name="(tabs)" />
          <Stack.Screen name="sign-in" options={{ presentation: 'modal' }} />
          <Stack.Screen name="post" options={{ presentation: 'modal' }} />
        </Stack>
      </DataProvider>
    </SessionProvider>
  );
}
