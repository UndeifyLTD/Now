import { Button } from 'react-native';

import { useSession } from '../../session/session';
import { Placeholder } from '../../ui/placeholder';

export default function ProfileScreen() {
  const { session, requireAccount, signOut } = useSession();

  if (session.status === 'member') {
    return (
      <Placeholder title="Profile" note="Your profile arrives in APP-14.">
        <Button title="Sign out" onPress={signOut} />
      </Placeholder>
    );
  }
  return (
    <Placeholder title="Profile" note="Sign in to post, save places and follow people.">
      <Button
        title="Sign up or log in"
        onPress={() => requireAccount('profile', () => undefined)}
      />
    </Placeholder>
  );
}
