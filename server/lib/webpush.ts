import {
  createCipheriv,
  createECDH,
  createPrivateKey,
  generateKeyPairSync,
  hkdfSync,
  randomBytes,
  sign,
  type KeyObject,
} from 'node:crypto';
import type { PushSubscriptionRecord, VapidKeyPair } from './types.js';

function b64urlEncode(buf: Buffer | Uint8Array): string {
  return Buffer.from(buf)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

export function b64urlDecode(input: string): Buffer {
  const normalized = input.trim().replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (normalized.length % 4)) % 4;
  return Buffer.from(normalized + '='.repeat(padLen), 'base64');
}

/**
 * Generates an RFC 8292 P-256 VAPID keypair encoded as base64url raw keys
 * (65-byte uncompressed public key + 32-byte private scalar).
 */
export function generateVapidKeyPair(): VapidKeyPair {
  const { publicKey, privateKey } = generateKeyPairSync('ec', {
    namedCurve: 'prime256v1',
  });
  const pubJwk = publicKey.export({ format: 'jwk' }) as { x: string; y: string };
  const privJwk = privateKey.export({ format: 'jwk' }) as { d: string };
  const x = b64urlDecode(pubJwk.x);
  const y = b64urlDecode(pubJwk.y);
  const uncompressed = Buffer.concat([Buffer.from([0x04]), x, y]);
  return {
    publicKey: b64urlEncode(uncompressed),
    privateKey: privJwk.d,
  };
}

/**
 * Validates that a browser push subscription endpoint is a public HTTPS URL
 * (prevents SSRF against localhost / private RFC1918 / metadata IPs).
 */
export function isValidPushEndpoint(raw: string): boolean {
  if (!raw || raw.length > 1000) return false;
  try {
    const url = new URL(raw);
    if (url.protocol !== 'https:') return false;
    const host = url.hostname.toLowerCase();
    if (
      host === 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.internal') ||
      host === '0.0.0.0' ||
      host === '::1' ||
      /^127\./.test(host) ||
      /^10\./.test(host) ||
      /^192\.168\./.test(host) ||
      /^169\.254\./.test(host) ||
      /^172\.(1[6-9]|2\d|3[0-1])\./.test(host) ||
      /^\[?(fe80|fc|fd)/i.test(host)
    ) {
      return false;
    }
    return host.includes('.');
  } catch {
    return false;
  }
}

export function isValidPushKeys(p256dh: string, auth: string): boolean {
  try {
    const pub = b64urlDecode(p256dh);
    const sec = b64urlDecode(auth);
    return pub.length === 65 && pub[0] === 0x04 && sec.length === 16;
  } catch {
    return false;
  }
}

function buildVapidPrivateKeyObject(vapid: VapidKeyPair): KeyObject {
  const pubBytes = b64urlDecode(vapid.publicKey);
  if (pubBytes.length !== 65 || pubBytes[0] !== 0x04) {
    throw new Error('Invalid VAPID public key format.');
  }
  const x = b64urlEncode(pubBytes.subarray(1, 33));
  const y = b64urlEncode(pubBytes.subarray(33, 65));
  return createPrivateKey({
    key: {
      kty: 'EC',
      crv: 'P-256',
      x,
      y,
      d: vapid.privateKey.trim(),
    },
    format: 'jwk',
  });
}

export function createVapidAuthorizationHeader(
  endpoint: string,
  vapid: VapidKeyPair,
  subject = 'mailto:lifecheckpoint.app@gmail.com',
): string {
  const aud = new URL(endpoint).origin;
  const exp = Math.floor(Date.now() / 1000) + 12 * 3600;
  const header = b64urlEncode(Buffer.from(JSON.stringify({ typ: 'JWT', alg: 'ES256' })));
  const payload = b64urlEncode(Buffer.from(JSON.stringify({ aud, exp, sub: subject })));
  const signingInput = `${header}.${payload}`;
  const keyObj = buildVapidPrivateKeyObject(vapid);
  const sig = sign('sha256', Buffer.from(signingInput, 'utf8'), {
    key: keyObj,
    dsaEncoding: 'ieee-p1363',
  });
  return `vapid t=${signingInput}.${b64urlEncode(sig)}, k=${vapid.publicKey.trim()}`;
}

/**
 * Encrypts a Web Push payload strictly according to RFC 8291 & RFC 8188 (aes128gcm).
 */
export function encryptWebPushPayload(
  plaintext: Buffer,
  p256dhB64: string,
  authB64: string,
): Buffer {
  const uaPublic = b64urlDecode(p256dhB64);
  const authSecret = b64urlDecode(authB64);
  if (uaPublic.length !== 65 || uaPublic[0] !== 0x04 || authSecret.length !== 16) {
    throw new Error('Invalid subscriber encryption keys.');
  }

  const ecdh = createECDH('prime256v1');
  ecdh.generateKeys();
  const asPublic = ecdh.getPublicKey();
  const ecdhSecret = ecdh.computeSecret(uaPublic);

  const keyInfo = Buffer.concat([
    Buffer.from('WebPush: info\x00', 'ascii'),
    uaPublic,
    asPublic,
  ]);
  const ikm = Buffer.from(hkdfSync('sha256', ecdhSecret, authSecret, keyInfo, 32));

  const salt = randomBytes(16);
  const cek = Buffer.from(
    hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: aes128gcm\x00', 'ascii'), 16),
  );
  const nonce = Buffer.from(
    hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: nonce\x00', 'ascii'), 12),
  );

  // Final record delimiter 0x02 (RFC 8188 section 2)
  const padded = Buffer.concat([plaintext, Buffer.from([0x02])]);
  const cipher = createCipheriv('aes-128-gcm', cek, nonce);
  const encrypted = Buffer.concat([cipher.update(padded), cipher.final(), cipher.getAuthTag()]);

  const header = Buffer.alloc(16 + 4 + 1 + asPublic.length);
  salt.copy(header, 0);
  header.writeUInt32BE(4096, 16);
  header.writeUInt8(asPublic.length, 20);
  asPublic.copy(header, 21);

  return Buffer.concat([header, encrypted]);
}

export async function sendWebPushNotification(
  sub: PushSubscriptionRecord,
  payload: Record<string, unknown>,
  vapid: VapidKeyPair,
  opts?: { urgency?: 'high' | 'normal'; ttlSeconds?: number; subject?: string },
): Promise<{ ok: boolean; status: number; expired: boolean }> {
  if (!isValidPushEndpoint(sub.endpoint) || !isValidPushKeys(sub.p256dh, sub.auth)) {
    return { ok: false, status: 400, expired: true };
  }

  const body = encryptWebPushPayload(
    Buffer.from(JSON.stringify(payload), 'utf8'),
    sub.p256dh,
    sub.auth,
  );
  const authHeader = createVapidAuthorizationHeader(
    sub.endpoint,
    vapid,
    opts?.subject ?? 'mailto:lifecheckpoint.app@gmail.com',
  );

  const resp = await fetch(sub.endpoint, {
    method: 'POST',
    headers: {
      Authorization: authHeader,
      'Content-Encoding': 'aes128gcm',
      'Content-Type': 'application/octet-stream',
      TTL: String(opts?.ttlSeconds ?? 3600),
      Urgency: opts?.urgency ?? 'high',
    },
    body: new Uint8Array(body),
    signal: AbortSignal.timeout(4500),
  });

  return {
    ok: resp.status >= 200 && resp.status < 300,
    status: resp.status,
    expired: resp.status === 404 || resp.status === 410,
  };
}
