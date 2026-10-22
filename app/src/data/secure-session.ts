import AsyncStorage from '@react-native-async-storage/async-storage';
import { gcm } from '@noble/ciphers/aes.js';
import { bytesToHex, bytesToUtf8, hexToBytes, utf8ToBytes } from '@noble/ciphers/utils.js';
import { getRandomBytes } from 'expo-crypto';
import * as SecureStore from 'expo-secure-store';

// The session storage the sign-in library uses (NFR-SEC-13, EC-27). Secure storage holds only
// about 2 KB, too little for a session, so the session is encrypted with AES-256-GCM and kept in
// AsyncStorage, and only the key goes into secure storage (Keychain on iOS, Keystore on Android).
// Deleting the key is enough to make a left-behind copy unreadable.

// Never copied to another device or restored from a backup.
const KEY_OPTIONS: SecureStore.SecureStoreOptions = {
  keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY,
};

// Secure storage accepts only letters, numbers, ".", "-" and "_" in a key name.
const keyName = (name: string) => `now-key-${name.replace(/[^A-Za-z0-9._-]/g, '_')}`;
const blobName = (name: string) => `now-session-${name}`;

// One key per session, made at its first write and deleted at sign-out, so every later write
// changes only the ciphertext: one storage write, which a read can never catch half done. The
// sign-in library reads and refreshes without a lock (auth-js 2.117), so a new key on each write
// let a read pair the new key with the old ciphertext and sign the member out. The key is read
// from secure storage each time; only a key being made is shared, so two first writes can't
// each make their own.
const creating = new Map<string, Promise<Uint8Array>>();

async function sessionKey(name: string): Promise<Uint8Array> {
  const stored = await SecureStore.getItemAsync(keyName(name), KEY_OPTIONS);
  if (stored) return hexToBytes(stored);
  let key = creating.get(name);
  if (!key) {
    const fresh = getRandomBytes(32);
    // Drop ciphertext a cut-off sign-out left behind first, so a read can't pair it with the
    // new key, fail, and delete the key this write is about to use.
    key = AsyncStorage.removeItem(blobName(name))
      .then(() => SecureStore.setItemAsync(keyName(name), bytesToHex(fresh), KEY_OPTIONS))
      .then(() => fresh);
    creating.set(name, key);
    key.finally(() => creating.delete(name)).catch(() => undefined);
  }
  return key;
}

async function remove(name: string): Promise<void> {
  await SecureStore.deleteItemAsync(keyName(name), KEY_OPTIONS);
  await AsyncStorage.removeItem(blobName(name));
}

export const secureSessionStorage = {
  async getItem(name: string): Promise<string | null> {
    const blob = await AsyncStorage.getItem(blobName(name));
    const key = await SecureStore.getItemAsync(keyName(name), KEY_OPTIONS);
    if (!blob || !key) return null;
    try {
      const [nonce = '', sealed = ''] = blob.split(':');
      return bytesToUtf8(gcm(hexToBytes(key), hexToBytes(nonce)).decrypt(hexToBytes(sealed)));
    } catch {
      // Tampered with or half-written: treat as signed out, and drop both halves, unless a write
      // has replaced the ciphertext since it was read (a new session, under its new key).
      if ((await AsyncStorage.getItem(blobName(name))) === blob) await remove(name);
      return null;
    }
  },

  async setItem(name: string, value: string): Promise<void> {
    // A fresh random nonce on every write; a session is written far fewer than the 2^32 times
    // one AES-GCM key allows with random nonces.
    const key = await sessionKey(name);
    const nonce = getRandomBytes(12);
    const sealed = gcm(key, nonce).encrypt(utf8ToBytes(value));
    await AsyncStorage.setItem(blobName(name), `${bytesToHex(nonce)}:${bytesToHex(sealed)}`);
  },

  removeItem: remove,
};
