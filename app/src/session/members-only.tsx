import { useRouter } from 'expo-router';
import type { Href } from 'expo-router';
import { useEffect, useRef } from 'react';
import type { ReactNode } from 'react';

import { useSession } from './session';
import type { MemberAction } from './session';

// Guards a members-only screen however it is reached: the + tab, a link such as
// now://post, or a typed URL (security review of APP-03). Guests are sent home and
// asked to sign in; after sign-in they come back here. The server still checks
// membership on every request: this guard only decides what the app shows.
export function MembersOnly({
  action,
  href,
  children,
}: {
  action: MemberAction;
  href: Href;
  children: ReactNode;
}) {
  const router = useRouter();
  const { session, requireAccount } = useSession();
  const asked = useRef(false);

  useEffect(() => {
    if (session.status === 'member' || asked.current) return;
    asked.current = true;
    router.replace('/');
    requireAccount(action, () => router.push(href));
  }, [session.status, action, href, router, requireAccount]);

  return session.status === 'member' ? children : null;
}
