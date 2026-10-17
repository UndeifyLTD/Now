import { describe, expect, it, jest } from '@jest/globals';
import { act, renderHook } from '@testing-library/react-native';
import type { ReactNode } from 'react';

import { SessionProvider, useSession } from '../session';

function setup() {
  const onSignInNeeded = jest.fn();
  const onSignInDone = jest.fn();
  const wrapper = ({ children }: { children: ReactNode }) => (
    <SessionProvider onSignInNeeded={onSignInNeeded} onSignInDone={onSignInDone}>
      {children}
    </SessionProvider>
  );
  const hook = renderHook(() => useSession(), { wrapper });
  return { hook, onSignInNeeded, onSignInDone };
}

describe('requireAccount (FR-AUTH-02)', () => {
  it('starts every visitor as a guest', () => {
    const { hook } = setup();
    expect(hook.result.current.session).toEqual({ status: 'guest' });
  });

  it('asks a guest to sign in and holds the action instead of running it', () => {
    const { hook, onSignInNeeded } = setup();
    const run = jest.fn();
    act(() => hook.result.current.requireAccount('save', run));
    expect(run).not.toHaveBeenCalled();
    expect(onSignInNeeded).toHaveBeenCalledTimes(1);
    expect(hook.result.current.pendingAction).toBe('save');
  });

  it('closes sign-in, then finishes the interrupted action once', () => {
    const { hook, onSignInDone } = setup();
    const calls: string[] = [];
    onSignInDone.mockImplementation(() => calls.push('closed'));
    act(() => hook.result.current.requireAccount('post', () => calls.push('ran')));
    act(() => hook.result.current.completeSignIn('member-1'));
    expect(calls).toEqual(['closed', 'ran']);
    expect(hook.result.current.session).toEqual({ status: 'member', memberId: 'member-1' });
    expect(hook.result.current.pendingAction).toBeNull();
  });

  it('runs at once for a member, without sign-in', () => {
    const { hook, onSignInNeeded } = setup();
    act(() => hook.result.current.completeSignIn('member-1'));
    onSignInNeeded.mockClear();
    const run = jest.fn();
    act(() => hook.result.current.requireAccount('like', run));
    expect(run).toHaveBeenCalledTimes(1);
    expect(onSignInNeeded).not.toHaveBeenCalled();
  });

  it('drops the action when the guest leaves sign-in', () => {
    const { hook } = setup();
    const run = jest.fn();
    act(() => hook.result.current.requireAccount('follow', run));
    act(() => hook.result.current.cancelSignIn());
    act(() => hook.result.current.completeSignIn('member-1'));
    expect(run).not.toHaveBeenCalled();
  });

  it('keeps only the newest waiting action', () => {
    const { hook } = setup();
    const first = jest.fn();
    const second = jest.fn();
    act(() => hook.result.current.requireAccount('save', first));
    act(() => hook.result.current.requireAccount('comment', second));
    act(() => hook.result.current.completeSignIn('member-1'));
    expect(first).not.toHaveBeenCalled();
    expect(second).toHaveBeenCalledTimes(1);
  });

  it('signing out returns to guest and forgets any waiting action', () => {
    const { hook } = setup();
    act(() => hook.result.current.completeSignIn('member-1'));
    act(() => hook.result.current.signOut());
    expect(hook.result.current.session).toEqual({ status: 'guest' });
    expect(hook.result.current.pendingAction).toBeNull();
  });
});
