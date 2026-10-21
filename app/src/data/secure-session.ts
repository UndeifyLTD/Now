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
      // Tampered with or half-written: treat as signed out, and drop both halves.
      await remove(name);
      return null;
    }
  },

  async setItem(name: string, value: string): Promise<void> {
    // A fresh key and nonce on every write, so a nonce is never reused under one key.
    const key = getRandomBytes(32);
    const nonce = getRandomBytes(12);
    const sealed = gcm(key, nonce).encrypt(utf8ToBytes(value));
    await SecureStore.setItemAsync(keyName(name), bytesToHex(key), KEY_OPTIONS);
    await AsyncStorage.setItem(blobName(name), `${bytesToHex(nonce)}:${bytesToHex(sealed)}`);
  },

  removeItem: remove,
};
