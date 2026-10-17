import { Button } from 'react-native';

import { useSession } from '../../session/session';
import { Placeholder } from '../../ui/placeholder';

// The Following feed needs an account; Near you will not (APP-36, APP-45).
export default function FeedScreen() {
  const { session, requireAccount } = useSession();

  if (session.status === 'member') {
    return <Placeholder title="Feed" note="Posts from people you follow arrive in APP-36." />;
  }
  return (
    <Placeholder title="Feed" note="Posts from people you follow appear here.">
      <Button title="Sign in" onPress={() => requireAccount('following-feed', () => undefined)} />
    </Placeholder>
  );
}
