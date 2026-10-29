import { afterEach, beforeEach, describe, expect, it, jest } from '@jest/globals';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useIsRestoring, useQueryClient } from '@tanstack/react-query';
import { act, renderHook, waitFor } from '@testing-library/react-native';
import type { ReactNode } from 'react';

import { SessionProvider, useSession } from '../../session/session';
import { call } from '../api';
import { DataProvider, cacheKey, sweep } from '../query';
import { logUiEvent, sendUiEvents, setUiEventsOwner } from '../ui-events';

process.env.EXPO_PUBLIC_SUPABASE_URL = 'https://project.example';
process.env.EXPO_PUBLIC_SUPABASE_KEY = 'publishable-key';
process.env.EXPO_PUBLIC_EDGE_URL = 'https://edge.example';

jest.mock('@react-native-async-storage/async-storage', () =>
  jest.requireActual('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
const mockImageCache = {
  clearMemory: jest.fn(() => Promise.resolve(true)),
  clearDisk: jest.fn(() => Promise.resolve(true)),
};
jest.mock('expo-image', () => ({
  Image: {
    clearMemoryCache: () => mockImageCache.clearMemory(),
    clearDiskCache: () => mockImageCache.clearDisk(),
  },
}));

// A stand-in for the Supabase client: the session the sign-in library holds, and the server.
const mockAuth = {
  session: null as null | { user: { id: string } },
  getSession: jest.fn(() => Promise.resolve({ data: { session: mockAuth.session } })),
  signOut: jest.fn(() => Promise.resolve({ error: null })),
  onAuthStateChange: jest.fn(() => ({ data: { subscription: { unsubscribe: jest.fn() } } })),
};
const mockRpc = jest.fn<(fn: string) => Promise<unknown>>();
jest.mock('@supabase/supabase-js', () => ({
  createClient: () => ({ auth: mockAuth, rpc: mockRpc }),
}));

const A = 'member-a';
const B = 'member-b';

// Every hook a test makes, so afterEach can empty its cache: a query left behind keeps its
// one-day gcTime timer and Jest never exits.
const hooks: { result: { current: { client: { clear: () => void } } } }[] = [];

function setup() {
  const wrapper = ({ children }: { children: ReactNode }) => (
    <SessionProvider onSignInNeeded={jest.fn()} onSignInDone={jest.fn()}>
      <DataProvider>{children}</DataProvider>
    </SessionProvider>
  );
  const hook = renderHook(
    () => ({ session: useSession(), client: useQueryClient(), restoring: useIsRestoring() }),
    { wrapper },
  );
  hooks.push(hook);
  return hook;
}

type Hook = ReturnType<typeof setup>;

async function signIn(hook: Hook, memberId: string) {
  mockAuth.session = { user: { id: memberId } };
  act(() => hook.result.current.session.completeSignIn(memberId));
  await waitFor(() => expect(hook.result.current.restoring).toBe(false));
}

async function signOut(hook: Hook) {
  mockAuth.session = null;
  act(() => hook.result.current.session.signOut());
  await waitFor(() => expect(mockAuth.signOut).toHaveBeenCalled());
}

/** A's friends-only post (memory only) and a public place (may be stored). */
async function loadAsA(hook: Hook) {
  const client = hook.result.current.client;
  await act(async () => {
    await client.prefetchQuery({
      queryKey: ['place', 'p1'],
      queryFn: () => Promise.resolve({ name: 'Public place' }),
      meta: { persist: 'public' },
    });
    await client.prefetchQuery({
      queryKey: ['post', 'friends-only'],
      queryFn: () => Promise.resolve({ text: 'friends-only secret' }),
    });
  });
  return client;
}

const stored = async () =>
  JSON.stringify(await AsyncStorage.multiGet(await AsyncStorage.getAllKeys()));

describe('shared-phone safety (EC-61, EC-100)', () => {
  beforeEach(async () => {
    jest.clearAllMocks();
    mockAuth.session = null;
    await AsyncStorage.clear();
  });

  afterEach(() => {
    act(() => hooks.splice(0).forEach((hook) => hook.result.current.client.clear()));
    // The app_opened each provider queues waits on a 30-second timer that would keep Jest open.
    setUiEventsOwner(null);
  });

  it('stores only queries marked public; everything else stays in memory', async () => {
    const hook = setup();
    await signIn(hook, A);
    await loadAsA(hook);
    await waitFor(async () => expect(await stored()).toContain('Public place'), { timeout: 3000 });
    expect(await AsyncStorage.getAllKeys()).toContain(cacheKey({ memberId: A }));
    expect(await stored()).not.toContain('friends-only secret');
  });

  it('at sign-out, the next screen sees none of the last member and their data is wiped', async () => {
    const hook = setup();
    await signIn(hook, A);
    const clientA = await loadAsA(hook);
    await waitFor(async () => expect(await stored()).toContain('Public place'), { timeout: 3000 });

    await signOut(hook);

    expect(hook.result.current.client).not.toBe(clientA);
    expect(hook.result.current.client.getQueryData(['post', 'friends-only'])).toBeUndefined();
    expect(hook.result.current.client.getQueryData(['place', 'p1'])).toBeUndefined();
    expect(clientA.getQueryCache().getAll()).toHaveLength(0);
    await waitFor(async () =>
      expect(await AsyncStorage.getAllKeys()).not.toContain(cacheKey({ memberId: A })),
    );
    expect(mockImageCache.clearDisk).toHaveBeenCalled();
    expect(mockImageCache.clearMemory).toHaveBeenCalled();
    expect(mockAuth.signOut).toHaveBeenCalledWith({ scope: 'local' });
  });

  it("a save scheduled before the wipe can't write the last member's cache back", async () => {
    const hook = setup();
    await signIn(hook, A);
    await loadAsA(hook); // schedules a throttled save, not yet written
    await signOut(hook);
    await new Promise((done) => setTimeout(done, 1500)); // past the save's 1 s throttle
    expect(await AsyncStorage.getAllKeys()).not.toContain(cacheKey({ memberId: A }));
    expect(await stored()).not.toContain('Public place');
  });

  it("an answer that arrives after sign-out never reaches the next member", async () => {
    const hook = setup();
    await signIn(hook, A);
    const clientA = hook.result.current.client;
    let answer: (value: { text: string }) => void = () => {};
    act(() => {
      void clientA.prefetchQuery({
        queryKey: ['post', 'late'],
        queryFn: () => new Promise<{ text: string }>((resolve) => (answer = resolve)),
      });
    });
    await signOut(hook);
    await signIn(hook, B);
    await act(() => Promise.resolve(answer({ text: "A's late secret" })));
    expect(hook.result.current.client.getQueryData(['post', 'late'])).toBeUndefined();
    expect(clientA.getQueryData(['post', 'late'])).toBeUndefined();
  });

  // PT401 from our functions; PGRST301 and PGRST303 when PostgREST itself rejects the token.
  it.each(['PT401', 'PGRST301', 'PGRST303'])('when the server ends the session (%s), the phone signs out and wipes', async (code) => {
    const hook = setup();
    await signIn(hook, A);
    const clientA = await loadAsA(hook);
    mockRpc.mockResolvedValueOnce({
      data: null,
      error: { code, message: 'signed out' },
    });

    await act(async () => {
      await expect(call('get_app_config')).rejects.toMatchObject({ code });
    });

    expect(hook.result.current.session.session).toEqual({ status: 'guest' });
    expect(hook.result.current.client).not.toBe(clientA);
    await waitFor(() => expect(mockAuth.signOut).toHaveBeenCalledWith({ scope: 'local' }));
    expect(clientA.getQueryCache().getAll()).toHaveLength(0);
  });

  it("the last member's waiting interface events are dropped, never sent as the next person", async () => {
    const hook = setup();
    await signIn(hook, A);
    logUiEvent({ name: 'share_link_created' }); // A's events wait for the 30-second send
    await signOut(hook); // the guest's own app_opened replaces them
    mockRpc.mockResolvedValueOnce({ data: { accepted: 1 }, error: null });
    await act(() => sendUiEvents());
    const calls = mockRpc.mock.calls as unknown as [string, unknown][];
    expect(calls.filter(([fn]) => fn === 'log_ui_events')).toEqual([
      ['log_ui_events', { p_events: [{ name: 'app_opened' }] }],
    ]);
  });

  it('sweeps caches left by an interrupted wipe, keeping the guest and the signed-in member', async () => {
    await AsyncStorage.multiSet([
      [cacheKey('guest'), '{}'],
      [cacheKey({ memberId: A }), '{}'],
      [cacheKey({ memberId: B }), '{}'],
      ['unrelated', '{}'],
    ]);
    mockAuth.session = { user: { id: A } };
    await sweep('guest');
    expect([...(await AsyncStorage.getAllKeys())].sort()).toEqual(
      [cacheKey('guest'), cacheKey({ memberId: A }), 'unrelated'].sort(),
    );
  });
});
