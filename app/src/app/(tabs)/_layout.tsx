import { Tabs, useRouter } from 'expo-router';

import { useSession } from '../../session/session';

// Bottom bar from the user walkthrough: Map · Search · + · Feed · Profile.
// Icons arrive with the design kit (APP-02).
export default function TabsLayout() {
  const router = useRouter();
  const { requireAccount } = useSession();

  return (
    <Tabs screenOptions={{ headerShown: false }}>
      <Tabs.Screen name="index" options={{ title: 'Map' }} />
      <Tabs.Screen name="search" options={{ title: 'Search' }} />
      <Tabs.Screen
        name="new"
        options={{ title: '+', tabBarAccessibilityLabel: 'Post about a place' }}
        listeners={{
          // The + never shows its own tab: it opens the posting flow, after sign-in for guests.
          tabPress: (event) => {
            event.preventDefault();
            requireAccount('post', () => router.push('/post'));
          },
        }}
      />
      <Tabs.Screen name="feed" options={{ title: 'Feed' }} />
      <Tabs.Screen name="profile" options={{ title: 'Profile' }} />
    </Tabs>
  );
}
