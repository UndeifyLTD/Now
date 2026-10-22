import { beforeEach, describe, expect, it, jest } from '@jest/globals';
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as SecureStore from 'expo-secure-store';

import { secureSessionStorage } from '../secure-session';

jest.mock('@react-native-async-storage/async-storage', () =>
  jest.requireActual('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-crypto', () => ({
  getRandomBytes: (n: number) => crypto.getRandomValues(new Uint8Array(n)),
}));
jest.mock('expo-secure-store', () => {
  const items = new Map<string, string>();
  return {
    WHEN_UNLOCKED_THIS_DEVICE_ONLY: 'device-only',
    mockItems: items,
    getItemAsync: (key: string) => Promise.resolve(items.get(key) ?? null),
    setItemAsync: (key: string, value: string) => Promise.resolve(void items.set(key, value)),
    deleteItemAsync: (key: string) => Promise.resolve(void items.delete(key)),
  };
});

const keychain = (SecureStore as unknown as { mockItems: Map<string, string> }).mockItems;
const NAME = 'sb-project-auth-token';
const SESSION = JSON.stringify({ access_token: 'secret-access', refresh_token: 'secret-refresh' });

describe('encrypted session storage (NFR-SEC-13)', () => {
  beforeEach(async () => {
    keychain.clear();
    await AsyncStorage.clear();
  });

  it('gives back what was stored', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    expect(await secureSessionStorage.getItem(NAME)).toBe(SESSION);
  });

  it('keeps only ciphertext on disk and only the key in secure storage', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    const onDisk = JSON.stringify(await AsyncStorage.multiGet(await AsyncStorage.getAllKeys()));
    expect(onDisk).not.toContain('secret-');
    expect(keychain.size).toBe(1);
    for (const value of keychain.values()) expect(value).toMatch(/^[0-9a-f]{64}$/);
  });

  it('cannot be read once the key is gone, even if the ciphertext is left behind', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    keychain.clear();
    expect(await secureSessionStorage.getItem(NAME)).toBeNull();
  });

  it('treats a tampered session as signed out and drops both halves', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    const [key] = await AsyncStorage.getAllKeys();
    const blob = (await AsyncStorage.getItem(key!))!;
    await AsyncStorage.setItem(key!, blob.slice(0, -2) + (blob.endsWith('00') ? '11' : '00'));
    expect(await secureSessionStorage.getItem(NAME)).toBeNull();
    expect(await AsyncStorage.getAllKeys()).toEqual([]);
    expect(keychain.size).toBe(0);
  });

  // The sign-in library reads and refreshes the session without a lock, so these overlap.
  it('a read during overlapping writes never finds the session missing', async () => {
    await secureSessionStorage.setItem(NAME, 'v0');
    const [, firstRead, , secondRead] = await Promise.all([
      secureSessionStorage.setItem(NAME, 'v1'),
      secureSessionStorage.getItem(NAME),
      secureSessionStorage.setItem(NAME, 'v2'),
      secureSessionStorage.getItem(NAME),
    ]);
    expect(firstRead).not.toBeNull();
    expect(secondRead).not.toBeNull();
    expect(await secureSessionStorage.getItem(NAME)).toBe('v2');
  });

  it('ciphertext left by a cut-off sign-out never costs the next session its key', async () => {
    await secureSessionStorage.setItem(NAME, 'old');
    keychain.clear(); // sign-out deleted the key, then stopped before the ciphertext
    const [, read] = await Promise.all([
      secureSessionStorage.setItem(NAME, 'new'),
      secureSessionStorage.getItem(NAME),
    ]);
    expect(read).toBeNull();
    expect(await secureSessionStorage.getItem(NAME)).toBe('new');
  });

  it('a new session after sign-out gets a new key', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    const [first] = keychain.values();
    await secureSessionStorage.removeItem(NAME);
    await secureSessionStorage.setItem(NAME, SESSION);
    const [second] = keychain.values();
    expect(second).toBeDefined();
    expect(second).not.toBe(first);
  });

  it('removes both the ciphertext and the key', async () => {
    await secureSessionStorage.setItem(NAME, SESSION);
    await secureSessionStorage.removeItem(NAME);
    expect(await AsyncStorage.getAllKeys()).toEqual([]);
    expect(keychain.size).toBe(0);
  });
});
