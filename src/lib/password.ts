import crypto from 'crypto';

const SCRYPT_PREFIX = 'scrypt$';
const KEY_LEN = 64;
const DEFAULT_WEAK_PASSWORDS = new Set(['123456', 'admin123', 'giarno123', 'password']);

/**
 * Hash kata sandi menggunakan Node.js native crypto.scryptSync dengan salt acak 16-byte.
 * Format tersimpan: scrypt$<saltHex>$<derivedKeyHex>
 */
export function hashPassword(plain: string): string {
  const clean = plain.trim();
  if (!clean) {
    throw new Error('Kata sandi tidak boleh kosong');
  }
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(clean, salt, KEY_LEN).toString('hex');
  return `${SCRYPT_PREFIX}${salt}$${derived}`;
}

export function isPasswordHashed(stored: string | null | undefined): boolean {
  return typeof stored === 'string' && stored.startsWith(SCRYPT_PREFIX) && stored.split('$').length === 3;
}

/**
 * Verifikasi kata sandi: mendukung hash scrypt sekaligus teks biasa lama (auto-upgrade aman).
 */
export function verifyPassword(input: string, stored: string | null | undefined): boolean {
  const expected = stored || '123456';
  if (isPasswordHashed(expected)) {
    const parts = expected.split('$');
    const salt = parts[1];
    const hashHex = parts[2];
    if (!salt || !hashHex) return false;
    try {
      const derived = crypto.scryptSync(input, salt, KEY_LEN);
      const storedBuf = Buffer.from(hashHex, 'hex');
      if (derived.length !== storedBuf.length) return false;
      return crypto.timingSafeEqual(derived, storedBuf);
    } catch {
      return false;
    }
  }
  // Kompatibilitas akun lama sebelum migrasi hash
  return input === expected;
}

/**
 * Deteksi apakah akun masih menggunakan kata sandi standar/lemah (seperti 123456).
 */
export function isDefaultWeakPassword(stored: string | null | undefined, verifiedPlain?: string): boolean {
  if (verifiedPlain && DEFAULT_WEAK_PASSWORDS.has(verifiedPlain.trim())) {
    return true;
  }
  if (!stored) return true;
  if (!isPasswordHashed(stored)) {
    return DEFAULT_WEAK_PASSWORDS.has(stored.trim());
  }
  return verifyPassword('123456', stored);
}
