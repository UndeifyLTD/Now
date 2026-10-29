import AsyncStorage from '@react-native-async-storage/async-storage';
import { createAsyncStoragePersister } from '@tanstack/query-async-storage-persister';
import { QueryClient, defaultShouldDehydrateQuery } from '@tanstack/react-query';
import { PersistQueryClientProvider } from '@tanstack/react-query-persist-client';
import { Image } from 'expo-image';
import { useEffect, useMemo, useRef } from 'react';
import type { ReactNode } from 'react';
import { AppState } from 'react-native';

import { useSession } from '../session/session';
import { ApiError, auth, isSignedOut, onSignedOut } from './api';
import { logUiEvent, sendUiEvents, setUiEventsOwner } from './ui-events';

// Shared-phone safety (EC-61, EC-100, NFR-SEC-13). Each member, and the guest, gets their own
// QueryClient and their own stored cache (`now-cache-<member>`). A new client is made in the same
// render that the member changes, so the next person never sees the last one's data, and a
// request still running for the old member lands in a client nobody reads.

const CACHE_PREFIX = 'now-cache-';
const DAY = 24 * 60 * 60 * 1000;
// Bump to drop every stored cache when the shape of stored data changes.
const CACHE_VERSION = '1';

export type Owner = 'guest' | { memberId: string };
export const cacheKey = (owner: Owner) =>
  CACHE_PREFIX + (owner === 'guest' ? 'guest' : owner.memberId);

declare module '@tanstack/react-query' {
  interface Register {
    // Only a query marked `meta: { persist: 'public' }` is stored on the phone; everything else
    // (friends' posts, saves, anything non-public) is held in memory only (EC-100).
    queryMeta: { persist?: 'public' };
  }
}

// The server's refusals are final: retrying a "signed out" or "not found" changes nothing.
const retry = (failures: number, error: Error) =>
  !(error instanceof ApiError && error.code.startsWith('PT4')) && !isSignedOut(error) && failures < 3;

/** AsyncStorage for one owner's cache that refuses writes once closed, so a throttled save
 * scheduled before a wipe can't write the cache back after it. */
function ownerStorage() {
  let closed = false;
  return {
    close: () => (closed = true),
    getItem: (key: string) => (closed ? Promise.resolve(null) : AsyncStorage.getItem(key)),
    setItem: (key: string, value: string) =>
      closed ? Promise.resolve() : AsyncStorage.setItem(key, value),
    removeItem: (key: string) => AsyncStorage.removeItem(key),
  };
}

function makeStore(owner: Owner) {
  const storage = ownerStorage();
  const client = new QueryClient({
    defaultOptions: { queries: { gcTime: DAY, retry }, mutations: { retry: false } },
  });
  const persister = createAsyncStoragePersister({ storage, key: cacheKey(owner) });
  return { owner, client, persister, storage };
}
type Store = ReturnType<typeof makeStore>;

/** Wipes one member's data from memory, the phone's storage, the image cache and the session. */
export async function wipe(store: Store): Promise<void> {
  store.storage.close();
  await store.client.cancelQueries();
  store.client.clear();
  if (store.owner === 'guest') return;
  await Promise.all([
    AsyncStorage.removeItem(cacheKey(store.owner)),
    Image.clearMemoryCache(),
    Image.clearDiskCache(),
    // Deletes the stored session and its key. A server-side sign-out is APP-10's job.
    auth().signOut({ scope: 'local' }),
  ]);
}

/** Removes every stored member cache except the current owner's and the member whose session is
 * on this phone: anything else was left by a wipe that was cut off. */
export async function sweep(current: Owner): Promise<void> {
  const keep = new Set([cacheKey('guest'), cacheKey(current)]);
  const { data } = await auth().getSession();
  if (data.session) keep.add(cacheKey({ memberId: data.session.user.id }));
  const keys = await AsyncStorage.getAllKeys();
  const stale = keys.filter((key) => key.startsWith(CACHE_PREFIX) && !keep.has(key));
  if (stale.length) await AsyncStorage.multiRemove(stale);
}

export function DataProvider({ children }: { children: ReactNode }) {
  const { session, signOut } = useSession();
  const memberId = session.status === 'member' ? session.memberId : null;
  const store = useMemo(() => makeStore(memberId ? { memberId } : 'guest'), [memberId]);

  // When the member changes (sign-out, or the server ended the session), the old store is wiped.
  // Compared with a ref, not in an effect cleanup, so React's dev double-run can't wipe the live one.
  const previous = useRef(store);
  useEffect(() => {
    const old = previous.current;
    previous.current = store;
    // A failed wipe is retried by the sweep on the next start.
    if (old !== store) wipe(old).catch(() => undefined);
  }, [store]);

  // Interface events (APP-06): each owner starts with an empty queue, so the last owner's waiting
  // events are dropped, never sent as the next person. Repeat use (analytics plan §2): an open for
  // each owner and when the app comes to the front, the day's first only. Waiting events go when
  // the app leaves the front.
  useEffect(() => {
    setUiEventsOwner(store.owner === 'guest' ? null : store.owner.memberId);
    logUiEvent({ name: 'app_opened' });
    const subscription = AppState.addEventListener('change', (state) => {
      if (state === 'active') logUiEvent({ name: 'app_opened' });
      else if (state === 'background') void sendUiEvents();
    });
    return () => subscription.remove();
  }, [store]);

  // The server ended the session: on a PT401 from any call, or when the sign-in library
  // finds its session revoked or expired.
  useEffect(() => {
    const stopApi = onSignedOut(signOut);
    let stopAuth = () => {};
    try {
      const { data } = auth().onAuthStateChange((event) => {
        if (event === 'SIGNED_OUT') signOut();
      });
      stopAuth = () => data.subscription.unsubscribe();
    } catch {
      // Not configured (tests, or a build without EXPO_PUBLIC_SUPABASE_URL): PT401 still works.
    }
    return () => {
      stopApi();
      stopAuth();
    };
  }, [signOut]);

  return (
    <PersistQueryClientProvider
      key={cacheKey(store.owner)}
      client={store.client}
      persistOptions={{
        persister: store.persister,
        maxAge: DAY,
        buster: CACHE_VERSION,
        dehydrateOptions: {
          shouldDehydrateQuery: (query) =>
            query.meta?.persist === 'public' && defaultShouldDehydrateQuery(query),
          shouldDehydrateMutation: () => false,
        },
      }}
      onSuccess={() => sweep(store.owner)}
    >
      {children}
    </PersistQueryClientProvider>
  );
}
