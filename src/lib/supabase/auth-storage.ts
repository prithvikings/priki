import 'react-native-get-random-values';

import AsyncStorage from '@react-native-async-storage/async-storage';
import * as SecureStore from 'expo-secure-store';
import * as aesjs from 'aes-js';
import { Platform } from 'react-native';

const ENCRYPTION_KEY_SUFFIX = ':encryption-key';
const SECURE_STORE_OPTIONS: SecureStore.SecureStoreOptions = {
  keychainAccessible: SecureStore.WHEN_UNLOCKED,
};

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

/**
 * Supabase auth storage for native platforms.
 *
 * The session payload lives in AsyncStorage encrypted with a fresh AES-256
 * key for each write. The key itself is kept in the OS-backed SecureStore.
 * This avoids SecureStore's platform payload-size limits.
 *
 * On web, use browser localStorage because Expo SecureStore is native-only.
 */
class EncryptedSessionStorage {
  async getItem(key: string): Promise<string | null> {
    if (Platform.OS === 'web') {
      return globalThis.localStorage.getItem(key);
    }

    const encryptedValue = await AsyncStorage.getItem(key);
    if (encryptedValue === null) return null;

    const encryptionKeyHex = await SecureStore.getItemAsync(
      `${key}${ENCRYPTION_KEY_SUFFIX}`,
      SECURE_STORE_OPTIONS,
    );

    if (!encryptionKeyHex) {
      throw new Error(
        'The Supabase session encryption key is missing. The stored session cannot be decrypted safely.',
      );
    }

    const cipher = new aesjs.ModeOfOperation.ctr(
      fromHex(encryptionKeyHex),
      new aesjs.Counter(1),
    );
    const decryptedBytes = cipher.decrypt(fromHex(encryptedValue));
    return aesjs.utils.utf8.fromBytes(decryptedBytes);
  }

  async setItem(key: string, value: string): Promise<void> {
    if (Platform.OS === 'web') {
      globalThis.localStorage.setItem(key, value);
      return;
    }

    const encryptionKey = globalThis.crypto.getRandomValues(new Uint8Array(32));
    const cipher = new aesjs.ModeOfOperation.ctr(
      encryptionKey,
      new aesjs.Counter(1),
    );
    const encryptedBytes = cipher.encrypt(aesjs.utils.utf8.toBytes(value));
    const encryptedValue = toHex(encryptedBytes);

    // Store the key first. If writing the ciphertext fails, remove the new key
    // so a stale ciphertext is never paired with the wrong key.
    const secureKey = `${key}${ENCRYPTION_KEY_SUFFIX}`;
    await SecureStore.setItemAsync(secureKey, toHex(encryptionKey), SECURE_STORE_OPTIONS);

    try {
      await AsyncStorage.setItem(key, encryptedValue);
    } catch (error) {
      await SecureStore.deleteItemAsync(secureKey, SECURE_STORE_OPTIONS).catch(() => undefined);
      throw error;
    }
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
  }
}

export const authStorage = new EncryptedSessionStorage();
