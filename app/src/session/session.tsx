import { createContext, useCallback, useContext, useMemo, useRef, useState } from 'react';
import type { ReactNode } from 'react';

// Actions a guest can start but only a member can finish (FR-AUTH-02).
export type MemberAction =
  'save' | 'like' | 'comment' | 'follow' | 'post' | 'ai-search' | 'following-feed' | 'profile';

// The short explanation the sign-in screen shows for each action (APP-03).
export const SIGN_IN_REASONS: Record<MemberAction, string> = {
  save: 'Sign in to save places. Your saves stay private.',
  like: 'Sign in to like posts.',
  comment: 'Sign in to comment.',
  follow: 'Sign in to follow people.',
  post: 'Sign in to post about a place.',
  'ai-search': 'Sign in to use AI search.',
  'following-feed': 'Sign in to see posts from people you follow.',
  profile: 'Sign in to set up your profile.',
};

// What the app shows, never proof of identity: the server takes the member from the
// session token on every request and never trusts a member ID the app sends (NFR-SEC-01).
// APP-10 replaces completeSignIn's argument with the session the auth library returns.
export type Session = { status: 'guest' } | { status: 'member'; memberId: string };

type PendingAction = { action: MemberAction; run: () => void };

export interface SessionContextValue {
  session: Session;
  /** The action waiting for sign-in, if any: the sign-in screen shows its reason. */
  pendingAction: MemberAction | null;
  /** Runs `run` now for a member; for a guest, opens sign-in and runs it afterwards. */
  requireAccount: (action: MemberAction, run: () => void) => void;
  /** Called by sign-in (APP-10) once the server has started a session. */
  completeSignIn: (memberId: string) => void;
  /** The guest left sign-in without finishing: the waiting action is dropped. */
  cancelSignIn: () => void;
  signOut: () => void;
}

const SessionContext = createContext<SessionContextValue | null>(null);

export interface SessionProviderProps {
  children: ReactNode;
  /** Opens the sign-in screen. */
  onSignInNeeded: () => void;
  /** Closes the sign-in screen, before the waiting action runs. */
  onSignInDone: () => void;
}

export function SessionProvider({ children, onSignInNeeded, onSignInDone }: SessionProviderProps) {
  const [session, setSession] = useState<Session>({ status: 'guest' });
  const [pendingAction, setPendingAction] = useState<MemberAction | null>(null);
  // Held in memory only: a waiting action never outlives the app or a sign-out.
  const pending = useRef<PendingAction | null>(null);

  const clearPending = useCallback(() => {
    pending.current = null;
    setPendingAction(null);
  }, []);

  const requireAccount = useCallback(
    (action: MemberAction, run: () => void) => {
      if (session.status === 'member') {
        run();
        return;
      }
      // A newer request replaces an older one that was never finished.
      pending.current = { action, run };
      setPendingAction(action);
      onSignInNeeded();
    },
    [session.status, onSignInNeeded],
  );

  const completeSignIn = useCallback(
    (memberId: string) => {
      const waiting = pending.current;
      clearPending();
      setSession({ status: 'member', memberId });
      onSignInDone();
      waiting?.run();
    },
    [clearPending, onSignInDone],
  );

  const signOut = useCallback(() => {
    clearPending();
    setSession({ status: 'guest' });
  }, [clearPending]);

  const value = useMemo<SessionContextValue>(
    () => ({
      session,
      pendingAction,
      requireAccount,
      completeSignIn,
      cancelSignIn: clearPending,
      signOut,
    }),
    [session, pendingAction, requireAccount, completeSignIn, clearPending, signOut],
  );

  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): SessionContextValue {
  const value = useContext(SessionContext);
  if (!value) {
    throw new Error('useSession must be used inside SessionProvider');
  }
  return value;
}
