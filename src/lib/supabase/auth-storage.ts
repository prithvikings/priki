import 'react-native-get-random-values';

import AsyncStorage from '@react-native-async-storage/async-storage';
import { gcm } from '@noble/ciphers/aes';
import { bytesToUtf8, utf8ToBytes } from '@noble/ciphers/utils';
import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';

const ENCRYPTION_KEY_SUFFIX = '__encryption_key';
const NONCE_LENGTH = 12;
const SECURE_STORE_OPTIONS: SecureStore.SecureStoreOptions = {
  keychainAccessible: SecureStore.WHEN_UNLOCKED,
};

const encryptionKeyPromises = new Map<string, Promise<Uint8Array>>();

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

function fromHex(value: string): Uint8Array {
  if (value.length % 2 !== 0 || !/^[0-9a-f]+$/i.test(value)) {
    throw new Error('Stored Supabase session data is malformed.');
  }

  const bytes = new Uint8Array(value.length / 2);
  for (let index = 0; index < bytes.length; index += 1) {
    bytes[index] = Number.parseInt(value.slice(index * 2, index * 2 + 2), 16);
  }
  return bytes;
}

async function getOrCreateEncryptionKey(storageKey: string): Promise<Uint8Array> {
  const secureKeyName = `${storageKey}${ENCRYPTION_KEY_SUFFIX}`;
  const existingKey = await SecureStore.getItemAsync(secureKeyName, SECURE_STORE_OPTIONS);

  if (existingKey) {
    const keyBytes = fromHex(existingKey);
    if (keyBytes.length !== 32) {
      throw new Error('The stored Supabase session encryption key is invalid.');
    }
    return keyBytes;
  }

  const newKey = globalThis.crypto.getRandomValues(new Uint8Array(32));
  await SecureStore.setItemAsync(secureKeyName, toHex(newKey), SECURE_STORE_OPTIONS);
  return newKey;
}

/**
 * Supabase Auth storage.
 *
 * Native: session payloads are encrypted with AES-256-GCM and stored in
 * AsyncStorage. The encryption key is stored separately in the OS-backed
 * SecureStore, avoiding SecureStore's payload-size limits.
 *
 * Web: browser localStorage is used because SecureStore is native-only.
 */
class EncryptedSessionStorage {
  private getEncryptionKey(storageKey: string): Promise<Uint8Array> {
    const pending = encryptionKeyPromises.get(storageKey);
    if (pending) return pending;

    const next = getOrCreateEncryptionKey(storageKey).catch((error: unknown) => {
      encryptionKeyPromises.delete(storageKey);
      throw error;
    });
    encryptionKeyPromises.set(storageKey, next);
    return next;
  }

  async getItem(key: string): Promise<string | null> {
    if (Platform.OS === 'web') {
      return globalThis.localStorage.getItem(key);
    }

    const encryptedValue = await AsyncStorage.getItem(key);
    if (encryptedValue === null) return null;

    const separatorIndex = encryptedValue.indexOf(':');
    if (separatorIndex <= 0) {
      throw new Error('Stored Supabase session data has an invalid format.');
    }

    const nonce = fromHex(encryptedValue.slice(0, separatorIndex));
    const ciphertext = fromHex(encryptedValue.slice(separatorIndex + 1));

    if (nonce.length !== NONCE_LENGTH) {
      throw new Error('Stored Supabase session nonce is invalid.');
    }

    const encryptionKey = await this.getEncryptionKey(key);
    const plaintext = gcm(encryptionKey, nonce).decrypt(ciphertext);
    return bytesToUtf8(plaintext);
  }

  async setItem(key: string, value: string): Promise<void> {
    if (Platform.OS === 'web') {
      globalThis.localStorage.setItem(key, value);
      return;
    }

    const encryptionKey = await this.getEncryptionKey(key);
    const nonce = globalThis.crypto.getRandomValues(new Uint8Array(NONCE_LENGTH));
    const ciphertext = gcm(encryptionKey, nonce).encrypt(utf8ToBytes(value));

    await AsyncStorage.setItem(key, `${toHex(nonce)}:${toHex(ciphertext)}`);
  }

  async removeItem(key: string): Promise<void> {
    if (Platform.OS === 'web') {
      globalThis.localStorage.removeItem(key);
      return;
    }

    await AsyncStorage.removeItem(key);
    await SecureStore.deleteItemAsync(
      `${key}${ENCRYPTION_KEY_SUFFIX}`,
      SECURE_STORE_OPTIONS,
    );
    encryptionKeyPromises.delete(key);
  }
}

export const authStorage = new EncryptedSessionStorage();
