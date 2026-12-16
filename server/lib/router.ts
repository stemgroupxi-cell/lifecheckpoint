import { timingSafeEqual } from 'node:crypto';
import {
  generateInviteCode,
  generateNumericOtp,
  hashPassword,
  signJwt,
  verifyJwt,
  verifyPassword,
  type JwtClaims,
} from './crypto.js';
import { getEnv, getRequiredEnv } from './env.js';
import {
  isEmailResetConfigured,
  sendPasswordResetEmail,
  type ResetEmailPayload,
} from './mailer.js';
import type { DataStore } from './repository.js';
import type {
  AdvisorySeverity,
  EvacuationCenterRecord,
  FloodCorridorStatus,
  HouseholdProfileData,
  IsoEvaluationRecord,
  KitAssistanceStatus,
  KitItemRecord,
  PushSubscriptionRecord,
  RespondentRole,
  RtcIceCandidateData,
  RtcSessionDescriptionData,
  UserRecord,
  UserRole,
} from './types.js';
import {
  isValidPushEndpoint,
  isValidPushKeys,
  sendWebPushNotification,
} from './webpush.js';

const TELEMETRY_TTL_MS = 10 * 60 * 1000;
const MAX_OTP_ATTEMPTS = 5;
const RESET_RESEND_COOLDOWN_MS = 60 * 1000;
const MAX_PLAN_JSON_BYTES = 32_768;
const MAX_REQUEST_BODY_BYTES = 131_072; // 128 KB global JSON safety cap

class PayloadTooLargeError extends Error {
  constructor() {
    super('Request payload exceeds maximum allowed size.');
    this.name = 'PayloadTooLargeError';
  }
}
const EMAIL_REGEX = /^[^\s@<>\r\n]+@[^\s@<>\r\n]+\.[^\s@<>\r\n]+$/;
const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isValidEmail(email: string): boolean {
  return (
    email.length > 0 &&
    email.length <= 254 &&
    !/[\r\n<>]/.test(email) &&
    EMAIL_REGEX.test(email)
  );
}

function normalizePhoneNumber(raw: unknown): string {
  return typeof raw === 'string' ? raw.trim().slice(0, 40) : '';
}

function isUniqueViolationError(err: unknown): boolean {
  if (!err || typeof err !== 'object') return false;
  const rec = err as Record<string, unknown>;
  if (rec.code === '23505') return true;
  const msg = typeof rec.message === 'string' ? rec.message.toLowerCase() : '';
  return msg.includes('duplicate key') || msg.includes('unique constraint');
}

function isValidPhoneNumber(phone: string): boolean {
  return /^09\d{9}$/.test(phone);
}

function isValidCheckinContactPhone(phone: string): boolean {
  return /^[0-9+\-()\s]{3,24}$/.test(phone);
}

function parseCoord(raw: unknown, min: number, max: number): number | null {
  if (typeof raw !== 'number' || !Number.isFinite(raw)) return null;
  if (raw < min || raw > max) return null;
  return raw;
}

async function createHouseholdWithRetry(store: DataStore, displayName: string) {
  for (let attempt = 0; attempt < 4; attempt++) {
    try {
      return await store.createHousehold(displayName, generateInviteCode(6));
    } catch (err) {
      if (!isUniqueViolationError(err) || attempt === 3) {
        throw err;
      }
    }
  }
  return null;
}

const DEFAULT_RTC_ICE_SERVERS: Array<Record<string, unknown>> = [
  { urls: 'stun:stun.l.google.com:19302' },
  { urls: 'stun:stun1.l.google.com:19302' },
  { urls: 'stun:stun2.l.google.com:19302' },
  { urls: 'stun:stun.cloudflare.com:3478' },
];

let cachedMeteredIce: {
  servers: Array<Record<string, unknown>>;
  fetchedAtMs: number;
} | null = null;

function parseTurnIceServersEnv(raw: string): Array<Record<string, unknown>> | null {
  const candidates = [raw.trim()];
  // Also tolerate JS snippet format (e.g. `iceServers: [...]`, single quotes, unquoted keys, trailing commas)
  const stripped = raw
    .trim()
    .replace(/^(?:const|let|var)\s+\w+\s*=\s*/i, '')
    .replace(/;\s*$/, '')
    .replace(/([{,]\s*)(urls|username|credential|iceServers)\s*:/g, '$1"$2":')
    .replace(/'([^'\\]*(\\.[^'\\]*)*)'/g, '"$1"')
    .replace(/,\s*([}\]])/g, '$1');
  if (stripped !== candidates[0]) candidates.push(stripped);

  for (const text of candidates) {
    try {
      const parsed = JSON.parse(text);
      if (Array.isArray(parsed) && parsed.length > 0) {
        return parsed as Array<Record<string, unknown>>;
      }
      if (
        parsed &&
        typeof parsed === 'object' &&
        Array.isArray((parsed as Record<string, unknown>).iceServers) &&
        ((parsed as Record<string, unknown>).iceServers as unknown[]).length > 0
      ) {
        return (parsed as Record<string, unknown>).iceServers as Array<
          Record<string, unknown>
        >;
      }
    } catch {
      // Try next normalized form
    }
  }
  return null;
}

async function resolveVoiceIceServers(): Promise<Array<Record<string, unknown>>> {
  const customJson = getEnv('TURN_ICE_SERVERS_JSON')?.trim();
  if (customJson) {
    const parsed = parseTurnIceServersEnv(customJson);
    if (parsed) return parsed;
  }

  const turnUser = getEnv('TURN_USERNAME')?.trim();
  const turnCred = getEnv('TURN_CREDENTIAL')?.trim();
  if (turnUser && turnCred) {
    const host = (getEnv('TURN_HOST')?.trim() || 'global.relay.metered.ca')
      .replace(/^https?:\/\//i, '')
      .replace(/\/.*$/, '');
    // Keep ICE server list compact (<= 4 entries) so Chromium discovers the lowest-latency path cleanly
    return [
      { urls: 'stun:stun.l.google.com:19302' },
      { urls: `stun:${host}:80` },
      {
        urls: [
          `turn:${host}:80`,
          `turn:${host}:80?transport=tcp`,
          `turn:${host}:443`,
          `turns:${host}:443?transport=tcp`,
        ],
        username: turnUser,
        credential: turnCred,
      },
    ];
  }

  const meteredDomain = getEnv('METERED_TURN_DOMAIN')?.trim();
  const meteredKey = getEnv('METERED_TURN_API_KEY')?.trim();
  if (meteredDomain && meteredKey) {
    const now = Date.now();
    if (cachedMeteredIce && now - cachedMeteredIce.fetchedAtMs < 10 * 60 * 1000) {
      return cachedMeteredIce.servers;
    }
    try {
      const cleanDomain = meteredDomain
        .replace(/^https?:\/\//i, '')
        .replace(/\/.*$/, '');
      const url = `https://${cleanDomain}/api/v1/turn/credentials?apiKey=${encodeURIComponent(meteredKey)}`;
      const resp = await fetch(url, { signal: AbortSignal.timeout(4000) });
      if (resp.ok) {
        const data = await resp.json();
        if (Array.isArray(data) && data.length > 0) {
          cachedMeteredIce = {
            servers: data as Array<Record<string, unknown>>,
            fetchedAtMs: now,
          };
          return cachedMeteredIce.servers;
        }
      }
    } catch {
      // Non-fatal: fall back to Open Relay TURN + Google/Cloudflare STUN
    }
  }

  return DEFAULT_RTC_ICE_SERVERS;
}

function parseRtcSdp(
  raw: unknown,
  expectedType: 'offer' | 'answer',
): RtcSessionDescriptionData | null {
  if (!raw || typeof raw !== 'object') return null;
  const obj = raw as Record<string, unknown>;
  const rawSdp = typeof obj.sdp === 'string' ? obj.sdp : '';
  const cleaned = rawSdp.replace(/\r\n/g, '\n').replace(/\r/g, '\n').trim();
  const type =
    typeof obj.type === 'string' ? obj.type.trim().toLowerCase() : expectedType;
  if (!cleaned || cleaned.length > 32_768 || type !== expectedType) return null;
  // RFC 4566 / Chromium WebRTC strictly require every SDP line—including the final line—to end with CRLF (\r\n).
  const sdp = `${cleaned.replace(/\n/g, '\r\n')}\r\n`;
  return { type: expectedType, sdp };
}

function parseRtcIceCandidates(raw: unknown): RtcIceCandidateData[] {
  if (!Array.isArray(raw)) return [];
  const out: RtcIceCandidateData[] = [];
  for (const item of raw) {
    if (out.length >= 25) break;
    if (!item || typeof item !== 'object') continue;
    const obj = item as Record<string, unknown>;
    const candidate =
      typeof obj.candidate === 'string' ? obj.candidate.trim() : '';
    if (!candidate || candidate.length > 1024) continue;
    const sdpMid =
      typeof obj.sdpMid === 'string' ? obj.sdpMid.slice(0, 64) : null;
    const sdpMLineIndex =
      typeof obj.sdpMLineIndex === 'number' &&
      Number.isFinite(obj.sdpMLineIndex)
        ? Math.max(0, Math.min(32, Math.round(obj.sdpMLineIndex)))
        : null;
    out.push({ candidate, sdpMid, sdpMLineIndex });
  }
  return out;
}

async function authorizeVoiceCallParticipant(
  req: Request,
  store: DataStore,
  claims: JwtClaims | null,
  callHouseholdId: string,
): Promise<
  { ok: true; side: 'caller' | 'callee' } | { ok: false; response: Response }
> {
  if (claims?.role === 'admin') {
    return { ok: true, side: 'caller' };
  }
  const providedCode = req.headers.get('x-admin-code')?.trim() ?? '';
  if (providedCode) {
    const denied = await verifyAdminCodeWithRateLimit(
      req,
      store,
      claims,
      providedCode,
      'Invalid admin authorization for voice call.',
    );
    if (denied) return { ok: false, response: denied };
    return { ok: true, side: 'caller' };
  }
  if (claims && claims.householdId === callHouseholdId) {
    return { ok: true, side: 'callee' };
  }
  return {
    ok: false,
    response: json({ error: 'Not authorized to access this voice call.' }, 403),
  };
}

function json(
  data: unknown,
  status = 200,
  extraHeaders?: Record<string, string>,
): Response {
  return Response.json(data, {
    status,
    headers: { 'cache-control': 'no-store', ...extraHeaders },
  });
}

function getClientIp(req: Request): string {
  const xff = req.headers.get('x-forwarded-for');
  if (xff) {
    const first = xff.split(',')[0]?.trim();
    if (first) return first.slice(0, 64);
  }
  const realIp = req.headers.get('x-real-ip')?.trim();
  if (realIp) return realIp.slice(0, 64);
  return 'unknown';
}

async function checkRateLimitOrReject(
  store: DataStore,
  key: string,
  maxRequests: number,
  windowMs: number,
): Promise<Response | null> {
  try {
    const res = await store.checkRateLimit(key, maxRequests, windowMs);
    if (!res.allowed) {
      return json(
        {
          error: `Too many requests. Please wait ${res.retryAfterSeconds} second(s) and try again.`,
          retryAfterSeconds: res.retryAfterSeconds,
        },
        429,
        { 'retry-after': String(res.retryAfterSeconds) },
      );
    }
  } catch (err) {
    console.warn('[LifeCheckpoint RateLimit Warning]', err);
  }
  return null;
}

async function dispatchWebPushBatches(
  subs: PushSubscriptionRecord[],
  payload: Record<string, unknown>,
  store: DataStore,
  sender: typeof sendWebPushNotification,
  opts: { urgency: 'high' | 'normal'; ttlSeconds: number; deadlineMs: number },
): Promise<{ sent: number; expired: number }> {
  if (subs.length === 0) return { sent: 0, expired: 0 };
  const vapid = await store.getOrCreateVapidKeys();
  const startedAt = Date.now();
  const batchSize = 50;
  let sentCount = 0;
  let expiredCount = 0;

  for (let i = 0; i < subs.length; i += batchSize) {
    const remainingMs = opts.deadlineMs - (Date.now() - startedAt);
    if (remainingMs <= 150) break;

    const batch = subs.slice(i, i + batchSize);
    const fanout = Promise.allSettled(
      batch.map(async (sub) => {
        const res = await sender(sub, payload, vapid, {
          urgency: opts.urgency,
          ttlSeconds: opts.ttlSeconds,
        });
        if (res.expired) {
          await store.deletePushSubscription(sub.endpoint).catch(() => {});
        }
        return res;
      }),
    );

    let timer: ReturnType<typeof setTimeout> | undefined;
    const results = await Promise.race([
      fanout,
      new Promise<null>((resolve) => {
        timer = setTimeout(() => resolve(null), remainingMs);
      }),
    ]);
    if (timer) clearTimeout(timer);
    if (!Array.isArray(results)) break;
    for (const r of results) {
      if (r.status === 'fulfilled') {
        if (r.value.ok) sentCount++;
        if (r.value.expired) expiredCount++;
      }
    }
  }

  return { sent: sentCount, expired: expiredCount };
}

function normalizeApiPath(rawUrl: string): string {
  const url = new URL(rawUrl, 'http://localhost');
  const rewritten = url.searchParams.get('__route');
  if (rewritten !== null && rewritten.trim() !== '') {
    const clean = rewritten.trim();
    return clean.startsWith('/') ? clean : `/${clean}`;
  }
  const { pathname } = url;
  if (pathname.startsWith('/api')) {
    return pathname.slice('/api'.length) || '/';
  }
  return pathname;
}

async function parseJsonBody(req: Request): Promise<Record<string, unknown>> {
  const contentLength = Number(req.headers.get('content-length') ?? 0);
  if (Number.isFinite(contentLength) && contentLength > MAX_REQUEST_BODY_BYTES) {
    throw new PayloadTooLargeError();
  }
  let rawText = '';
  try {
    rawText = await req.text();
  } catch {
    return {};
  }
  if (Buffer.byteLength(rawText, 'utf8') > MAX_REQUEST_BODY_BYTES) {
    throw new PayloadTooLargeError();
  }
  if (!rawText.trim()) return {};
  try {
    const body = JSON.parse(rawText);
    return body && typeof body === 'object' ? (body as Record<string, unknown>) : {};
  } catch {
    return {};
  }
}

function getBearerClaims(req: Request): JwtClaims | null {
  const header = req.headers.get('authorization');
  if (!header || !header.toLowerCase().startsWith('bearer ')) return null;
  const token = header.slice(7).trim();
  if (!token) return null;
  try {
    return verifyJwt(token, getRequiredEnv('JWT_SECRET'));
  } catch {
    return null;
  }
}

async function getActiveSession(
  req: Request,
  store: DataStore,
): Promise<JwtClaims | null> {
  const claims = getBearerClaims(req);
  if (!claims) return null;
  const user = await store.getUserById(claims.sub);
  if (!user) return null;
  if (claims.tv !== undefined && claims.tv !== user.tokenVersion) {
    return null;
  }
  return {
    ...claims,
    role: user.role,
    householdId: user.householdId || claims.householdId,
    fullName: user.fullName || claims.fullName,
    tv: user.tokenVersion,
  };
}

const ADMIN_CODE_MAX_FAILS = 10;
const ADMIN_CODE_LOCKOUT_MS = 15 * 60 * 1000;

function hasValidAdminCode(provided: string | null | undefined): boolean {
  const configured = getEnv('ADMIN_INVITE_CODE');
  if (!configured || !provided) return false;
  const a = Buffer.from(configured.trim());
  const b = Buffer.from(provided.trim());
  return a.length === b.length && timingSafeEqual(a, b);
}

async function verifyAdminCodeWithRateLimit(
  req: Request,
  store: DataStore,
  claims: JwtClaims | null,
  providedCode: string,
  deniedMessage: string,
): Promise<Response | null> {
  const ip = getClientIp(req);
  const key = `admin_code_fail:${ip}`;

  try {
    const peek = await store.peekRateLimit(
      key,
      ADMIN_CODE_MAX_FAILS,
      ADMIN_CODE_LOCKOUT_MS,
    );
    if (!peek.allowed) {
      return json(
        {
          error: `Too many failed admin access code attempts. Please wait ${peek.retryAfterSeconds} second(s) and try again.`,
          retryAfterSeconds: peek.retryAfterSeconds,
        },
        429,
        { 'retry-after': String(peek.retryAfterSeconds) },
      );
    }
  } catch (err) {
    console.warn('[LifeCheckpoint RateLimit Warning]', err);
  }

  if (hasValidAdminCode(providedCode)) {
    return null;
  }

  const limited = await checkRateLimitOrReject(
    store,
    key,
    ADMIN_CODE_MAX_FAILS - 1,
    ADMIN_CODE_LOCKOUT_MS,
  );
  if (limited) return limited;

  await logAdminAction(
    store,
    claims,
    'FAILED_ADMIN_CODE',
    'security',
    ip,
    `Rejected invalid admin access code attempt from ${ip}`,
  );
  return json({ error: deniedMessage }, 403);
}

async function authorizeAdminOrReject(
  req: Request,
  store: DataStore,
  claims: JwtClaims | null,
  deniedMessage: string,
): Promise<Response | null> {
  if (claims?.role === 'admin') return null;
  const provided = req.headers.get('x-admin-code')?.trim() ?? '';
  if (!provided) {
    return json({ error: deniedMessage }, 403);
  }
  return verifyAdminCodeWithRateLimit(
    req,
    store,
    claims,
    provided,
    deniedMessage,
  );
}

function decodeWmoWeather(code: number): string {
  if (code === 0) return 'Clear Sky';
  if (code <= 3) return 'Partly Cloudy / Overcast';
  if (code <= 48) return 'Fog / Haze';
  if (code <= 57) return 'Light Drizzle';
  if (code <= 67) return 'Moderate to Heavy Rain';
  if (code <= 82) return 'Heavy Rain Showers';
  if (code >= 95) return 'Thunderstorm / Squall';
  return 'Active Weather';
}

function csvCell(value: unknown): string {
  let str = String(value ?? '');
  if (/^[=+\-@\t\r]/.test(str)) {
    str = `'${str}`;
  }
  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

function isStrongPassword(password: string): boolean {
  return (
    password.length >= 8 &&
    password.length <= 128 &&
    /[A-Za-z]/.test(password) &&
    /\d/.test(password)
  );
}

function likertVerbalInterpretation(score: number): string {
  if (score <= 0) return 'No Data';
  if (score >= 4.5) return 'Highly Acceptable';
  if (score >= 3.5) return 'Acceptable';
  if (score >= 2.5) return 'Moderately Acceptable';
  if (score >= 1.5) return 'Fairly Acceptable';
  return 'Needs Improvement';
}

function sampleStandardDeviation(values: number[], mean: number): number {
  if (values.length <= 1) return 0;
  let sumSq = 0;
  for (const v of values) {
    const diff = v - mean;
    sumSq += diff * diff;
  }
  return Number(Math.sqrt(sumSq / (values.length - 1)).toFixed(2));
}

function logAdminAction(
  store: DataStore,
  claims: JwtClaims | null,
  action: string,
  targetType: string,
  targetId: string,
  summary: string,
): Promise<void> {
  return store
    .recordAdminAudit({
      actorName: claims?.fullName || 'DRRM Admin (Access Code)',
      actorEmail: claims?.email || '',
      action,
      targetType,
      targetId,
      summary,
    })
    .then(() => undefined)
    .catch(() => undefined);
}

function buildEvaluationSummary(rows: IsoEvaluationRecord[]) {
  const total = rows.length;
  if (total === 0) {
    return {
      totalRespondents: 0,
      means: {
        functionality: 0,
        usability: 0,
        offlineReliability: 0,
        effectiveness: 0,
        overallMean: 0,
        averageReadinessPct: 0,
      },
      standardDeviations: {
        functionality: 0,
        usability: 0,
        offlineReliability: 0,
        effectiveness: 0,
        overall: 0,
      },
      interpretations: {
        functionality: 'No Data',
        usability: 'No Data',
        offlineReliability: 'No Data',
        effectiveness: 'No Data',
        overall: 'No Data',
      },
      scoreDistributions: {
        functionality: [0, 0, 0, 0, 0],
        usability: [0, 0, 0, 0, 0],
        offlineReliability: [0, 0, 0, 0, 0],
        effectiveness: [0, 0, 0, 0, 0],
      },
      byPlatform: {},
      byRole: {},
      recent: [],
    };
  }

  let fnSum = 0;
  let usSum = 0;
  let relSum = 0;
  let effSum = 0;
  let readySum = 0;
  const fnVals: number[] = [];
  const usVals: number[] = [];
  const relVals: number[] = [];
  const effVals: number[] = [];
  const compVals: number[] = [];
  const fnDist = [0, 0, 0, 0, 0];
  const usDist = [0, 0, 0, 0, 0];
  const relDist = [0, 0, 0, 0, 0];
  const effDist = [0, 0, 0, 0, 0];
  const byPlatform: Record<string, number> = {};
  const byRole: Record<string, number> = {};

  for (const r of rows) {
    fnSum += r.functionalityScore;
    usSum += r.usabilityScore;
    relSum += r.reliabilityScore;
    effSum += r.effectivenessScore;
    readySum += r.readinessPercentage;

    fnVals.push(r.functionalityScore);
    usVals.push(r.usabilityScore);
    relVals.push(r.reliabilityScore);
    effVals.push(r.effectivenessScore);
    compVals.push(
      (r.functionalityScore +
        r.usabilityScore +
        r.reliabilityScore +
        r.effectivenessScore) /
        4,
    );

    if (r.functionalityScore >= 1 && r.functionalityScore <= 5) {
      fnDist[r.functionalityScore - 1] += 1;
    }
    if (r.usabilityScore >= 1 && r.usabilityScore <= 5) {
      usDist[r.usabilityScore - 1] += 1;
    }
    if (r.reliabilityScore >= 1 && r.reliabilityScore <= 5) {
      relDist[r.reliabilityScore - 1] += 1;
    }
    if (r.effectivenessScore >= 1 && r.effectivenessScore <= 5) {
      effDist[r.effectivenessScore - 1] += 1;
    }

    byPlatform[r.platform] = (byPlatform[r.platform] ?? 0) + 1;
    const roleKey = r.respondentRole || 'resident';
    byRole[roleKey] = (byRole[roleKey] ?? 0) + 1;
  }

  const fnMean = fnSum / total;
  const usMean = usSum / total;
  const relMean = relSum / total;
  const effMean = effSum / total;
  const overallMean = (fnMean + usMean + relMean + effMean) / 4;

  return {
    totalRespondents: total,
    means: {
      functionality: Number(fnMean.toFixed(2)),
      usability: Number(usMean.toFixed(2)),
      offlineReliability: Number(relMean.toFixed(2)),
      effectiveness: Number(effMean.toFixed(2)),
      overallMean: Number(overallMean.toFixed(2)),
      averageReadinessPct: Number((readySum / total).toFixed(1)),
    },
    standardDeviations: {
      functionality: sampleStandardDeviation(fnVals, fnMean),
      usability: sampleStandardDeviation(usVals, usMean),
      offlineReliability: sampleStandardDeviation(relVals, relMean),
      effectiveness: sampleStandardDeviation(effVals, effMean),
      overall: sampleStandardDeviation(compVals, overallMean),
    },
    interpretations: {
      functionality: likertVerbalInterpretation(fnMean),
      usability: likertVerbalInterpretation(usMean),
      offlineReliability: likertVerbalInterpretation(relMean),
      effectiveness: likertVerbalInterpretation(effMean),
      overall: likertVerbalInterpretation(overallMean),
    },
    scoreDistributions: {
      functionality: fnDist,
      usability: usDist,
      offlineReliability: relDist,
      effectiveness: effDist,
    },
    byPlatform,
    byRole,
    recent: rows.slice(0, 50),
  };
}

export async function handleApiRequest(
  req: Request,
  store: DataStore,
  opts?: {
    sendResetEmail?: (payload: ResetEmailPayload) => Promise<void>;
    sendWebPush?: typeof sendWebPushNotification;
  },
): Promise<Response> {
  try {
    const path = normalizeApiPath(req.url);
    const method = req.method.toUpperCase();

    if (method === 'GET' && path === '/health') {
      const dbOk = await store.ping();
      return json({
        ok: true,
        service: 'lifecheckpoint-api',
        database: dbOk ? 'connected' : 'unavailable',
        timestamp: new Date().toISOString(),
      });
    }

    if (method === 'POST' && path === '/auth/register') {
      const body = await parseJsonBody(req);
      const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
      const password = typeof body.password === 'string' ? body.password : '';
      const fullName =
        typeof body.fullName === 'string' ? body.fullName.trim().slice(0, 100) : '';
      const phoneNumber = normalizePhoneNumber(body.phoneNumber);
      const householdName =
        typeof body.householdName === 'string'
          ? body.householdName.trim().slice(0, 100)
          : '';
      const inviteCode =
        typeof body.inviteCode === 'string' ? body.inviteCode.trim().toUpperCase().slice(0, 16) : '';
      const adminCode =
        typeof body.adminCode === 'string' ? body.adminCode.trim() : '';

      // Validate input BEFORE spending the shared-Wi-Fi IP rate limit so typos never block classmates
      if (!isValidEmail(email) || !isStrongPassword(password) || !fullName) {
        return json(
          {
            error:
              'Provide a valid email, full name, and password (min 8 chars with at least 1 letter and 1 number).',
          },
          400,
        );
      }
      if (phoneNumber.length > 0 && !isValidPhoneNumber(phoneNumber)) {
        return json(
          {
            error:
              'Provide a valid 11-digit Philippine mobile number starting with 09 (e.g., 09171234567).',
          },
          400,
        );
      }

      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `register:${ip}`,
        120,
        60 * 60 * 1000,
      );
      if (limited) return limited;

      const existing = await store.getUserByEmail(email);
      if (existing) {
        return json({ error: 'An account with this email already exists.' }, 409);
      }

      let role: UserRole = 'household';
      if (adminCode.length > 0) {
        const denied = await verifyAdminCodeWithRateLimit(
          req,
          store,
          null,
          adminCode,
          'Invalid researcher/admin invite code.',
        );
        if (denied) return denied;
        role = 'admin';
      }

      let household = inviteCode
        ? await store.getHouseholdByInviteCode(inviteCode)
        : null;
      if (inviteCode && !household) {
        return json({ error: 'Household invite code not found.' }, 404);
      }

      let createdNewHousehold = false;
      if (!household) {
        const hhDisplayName = householdName || `${fullName.split(' ')[0]}'s Household`;
        household = await createHouseholdWithRetry(store, hhDisplayName);
        if (household) createdNewHousehold = true;
      }
      if (!household) {
        return json({ error: 'Could not initialize household. Please try again.' }, 503);
      }

      let user: UserRecord;
      try {
        user = await store.createUser({
          email,
          passwordHash: hashPassword(password),
          fullName,
          phoneNumber,
          role,
          householdId: household.id,
        });
      } catch (err) {
        if (createdNewHousehold) {
          await store.deleteHouseholdIfEmpty(household.id).catch(() => {});
        }
        if (isUniqueViolationError(err)) {
          return json({ error: 'An account with this email already exists.' }, 409);
        }
        throw err;
      }

      if (createdNewHousehold && role === 'household' && phoneNumber.length > 0) {
        const existingContacts = Array.isArray(household.plan?.personalContacts)
          ? household.plan.personalContacts
          : [];
        if (existingContacts.length === 0) {
          await store.updateEmergencyPlan(household.id, {
            ...(household.plan ?? {}),
            householdName:
              typeof household.plan?.householdName === 'string' &&
              household.plan.householdName.trim().length > 0
                ? household.plan.householdName
                : household.name,
            personalContacts: [
              {
                id: 'account_mobile',
                name: user.fullName,
                agencyOrRelationship: 'Registered Resident Mobile',
                phoneNumber: user.phoneNumber,
                category: 5,
                isDefault: false,
              },
            ],
          });
        }
      }

      const token = signJwt(
        {
          sub: user.id,
          email: user.email,
          fullName: user.fullName,
          role: user.role,
          householdId: household.id,
          tv: user.tokenVersion,
        },
        getRequiredEnv('JWT_SECRET'),
      );

      return json(
        {
          token,
          user: {
            id: user.id,
            email: user.email,
            fullName: user.fullName,
            phoneNumber: user.phoneNumber,
            role: user.role,
          },
          household: {
            id: household.id,
            name: household.name,
            inviteCode: household.inviteCode,
          },
        },
        201,
      );
    }

    if (method === 'POST' && path === '/auth/login') {
      const body = await parseJsonBody(req);
      const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
      const password = typeof body.password === 'string' ? body.password : '';
      // Validate format BEFORE spending shared-Wi-Fi IP quota so typos never lock out a classroom
      if (!isValidEmail(email) || !password || password.length > 128) {
        return json({ error: 'Email and password are required.' }, 400);
      }

      const ip = getClientIp(req);
      const ipLimited = await checkRateLimitOrReject(
        store,
        `login:${ip}`,
        180,
        15 * 60 * 1000,
      );
      if (ipLimited) return ipLimited;

      const emailLimited = await checkRateLimitOrReject(
        store,
        `login:${ip}:${email}`,
        15,
        15 * 60 * 1000,
      );
      if (emailLimited) return emailLimited;

      const user = await store.getUserByEmail(email);
      if (!user || !verifyPassword(password, user.passwordHash)) {
        return json({ error: 'Invalid email or password.' }, 401);
      }

      let household = await store.getHouseholdById(user.householdId);
      if (!household) {
        household = await createHouseholdWithRetry(
          store,
          `${user.fullName.split(' ')[0]}'s Household`,
        );
        if (!household) {
          return json({ error: 'Could not initialize household. Please try again.' }, 503);
        }
        await store.updateUserHousehold(user.id, household.id);
      }

      const token = signJwt(
        {
          sub: user.id,
          email: user.email,
          fullName: user.fullName,
          role: user.role,
          householdId: household.id,
          tv: user.tokenVersion,
        },
        getRequiredEnv('JWT_SECRET'),
      );

      return json({
        token,
        user: {
          id: user.id,
          email: user.email,
          fullName: user.fullName,
          phoneNumber: user.phoneNumber,
          role: user.role,
        },
        household: {
          id: household.id,
          name: household.name,
          inviteCode: household.inviteCode,
        },
      });
    }

    if (method === 'GET' && path === '/auth/me') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      const user = await store.getUserById(claims.sub);
      const household = await store.getHouseholdById(claims.householdId);
      if (!user || !household) return json({ error: 'Session not found' }, 401);

      return json({
        user: {
          id: user.id,
          email: user.email,
          fullName: user.fullName,
          phoneNumber: user.phoneNumber,
          role: user.role,
        },
        household: {
          id: household.id,
          name: household.name,
          inviteCode: household.inviteCode,
        },
      });
    }

    if (method === 'PATCH' && path === '/auth/profile') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const body = await parseJsonBody(req);
      const phoneNumber = normalizePhoneNumber(body.phoneNumber);
      if (!isValidPhoneNumber(phoneNumber)) {
        return json(
          {
            error:
              'Please enter a valid 11-digit Philippine mobile number starting with 09 (e.g., 09171234567).',
          },
          400,
        );
      }

      const updated = await store.updateUserPhone(claims.sub, phoneNumber);
      if (!updated) return json({ error: 'Account not found.' }, 404);

      if (updated.role === 'household' && updated.householdId) {
        const hh = await store.getHouseholdById(updated.householdId);
        if (hh) {
          const existingContacts = Array.isArray(hh.plan?.personalContacts)
            ? hh.plan.personalContacts
            : [];
          const hasAutoSeed = existingContacts.some(
            (ct) =>
              ct &&
              typeof ct === 'object' &&
              (ct as Record<string, unknown>).id === 'account_mobile',
          );
          if (existingContacts.length === 0) {
            await store.updateEmergencyPlan(hh.id, {
              ...(hh.plan ?? {}),
              householdName:
                typeof hh.plan?.householdName === 'string' &&
                hh.plan.householdName.trim().length > 0
                  ? hh.plan.householdName
                  : hh.name,
              personalContacts: [
                {
                  id: 'account_mobile',
                  name: updated.fullName,
                  agencyOrRelationship: 'Registered Resident Mobile',
                  phoneNumber: updated.phoneNumber,
                  category: 5,
                  isDefault: false,
                },
              ],
            });
          } else if (hasAutoSeed) {
            const nextContacts = existingContacts.map((ct) => {
              if (
                ct &&
                typeof ct === 'object' &&
                (ct as Record<string, unknown>).id === 'account_mobile'
              ) {
                return {
                  ...(ct as Record<string, unknown>),
                  name: updated.fullName,
                  phoneNumber: updated.phoneNumber,
                };
              }
              return ct;
            });
            await store.updateEmergencyPlan(hh.id, {
              ...(hh.plan ?? {}),
              personalContacts: nextContacts,
            });
          }
        }
      }

      return json({
        ok: true,
        user: {
          id: updated.id,
          email: updated.email,
          fullName: updated.fullName,
          phoneNumber: updated.phoneNumber,
          role: updated.role,
        },
      });
    }

    if (method === 'DELETE' && path === '/auth/me') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      if (claims.role === 'admin') {
        return json(
          { error: 'Admin accounts cannot be self-deleted from the household menu.' },
          403,
        );
      }

      const result = await store.deleteUserAccount(claims.sub);
      if (!result.deleted) {
        return json({ error: 'Account not found.' }, 404);
      }
      return json({
        deleted: true,
        householdDeleted: result.householdDeleted,
      });
    }

    if (method === 'PATCH' && path === '/auth/password') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const body = await parseJsonBody(req);
      const currentPassword =
        typeof body.currentPassword === 'string' ? body.currentPassword : '';
      const newPassword =
        typeof body.newPassword === 'string' ? body.newPassword : '';

      if (!currentPassword || !isStrongPassword(newPassword)) {
        return json(
          {
            error:
              'Enter your current password and a new password (min 8 chars with at least 1 letter and 1 number).',
          },
          400,
        );
      }

      const user = await store.getUserById(claims.sub);
      if (!user || !verifyPassword(currentPassword, user.passwordHash)) {
        return json({ error: 'Current password is incorrect.' }, 401);
      }

      const nextTv = await store.updateUserPassword(user.id, hashPassword(newPassword));
      const refreshedToken = signJwt(
        {
          sub: user.id,
          email: user.email,
          fullName: user.fullName,
          role: user.role,
          householdId: user.householdId,
          tv: nextTv,
        },
        getRequiredEnv('JWT_SECRET'),
      );
      return json({
        ok: true,
        token: refreshedToken,
        message: 'Password updated successfully.',
      });
    }

    if (method === 'POST' && path === '/auth/forgot-password') {
      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `forgot:${ip}`,
        8,
        15 * 60 * 1000,
      );
      if (limited) return limited;

      const body = await parseJsonBody(req);
      const email =
        typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
      if (!isValidEmail(email)) {
        return json({ error: 'Please enter a valid email address.' }, 400);
      }

      const sender = opts?.sendResetEmail ?? sendPasswordResetEmail;
      if (!opts?.sendResetEmail && !isEmailResetConfigured()) {
        return json(
          {
            error: 'Email password reset is temporarily unavailable.',
          },
          503,
        );
      }

      const user = await store.getUserByEmail(email);
      if (user && user.role !== 'admin') {
        const lastSentMs = user.passwordResetSentAt
          ? new Date(user.passwordResetSentAt).getTime()
          : 0;
        const withinCooldown =
          Number.isFinite(lastSentMs) &&
          Date.now() - lastSentMs < RESET_RESEND_COOLDOWN_MS;

        if (!withinCooldown) {
          const otp = generateNumericOtp(6);
          const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
          await store.setPasswordResetCode(email, hashPassword(otp), expiresAt);
          try {
            await sender({
              to: user.email,
              fullName: user.fullName,
              code: otp,
            });
          } catch (err) {
            console.error('[LifeCheckpoint Mailer Error]', err);
            return json(
              {
                error:
                  'Unable to send reset email right now. Please try again in a moment.',
              },
              502,
            );
          }
        }
      }

      // Generic 200 response prevents email enumeration attacks
      return json({
        ok: true,
        message:
          'If an account exists for that email, a 6-digit reset code has been sent to your inbox.',
      });
    }

    if (method === 'POST' && path === '/auth/reset-password') {
      const body = await parseJsonBody(req);
      const email =
        typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
      const rawCode =
        typeof body.code === 'string'
          ? body.code
          : typeof body.recoveryCode === 'string'
            ? body.recoveryCode
            : '';
      const code = rawCode.replace(/[\s-]+/g, '');
      const newPassword =
        typeof body.newPassword === 'string' ? body.newPassword : '';

      if (
        !isValidEmail(email) ||
        !/^\d{6}$/.test(code) ||
        !isStrongPassword(newPassword)
      ) {
        return json(
          {
            error:
              'Provide your email, 6-digit email reset code, and a new password (min 8 chars with at least 1 letter and 1 number).',
          },
          400,
        );
      }

      const user = await store.getUserByEmail(email);
      if (
        !user ||
        user.role === 'admin' ||
        !user.passwordResetCodeHash ||
        !user.passwordResetExpiresAt
      ) {
        return json(
          {
            error:
              'Invalid or expired 6-digit reset code. Please request a new code.',
          },
          400,
        );
      }

      const expiresMs = new Date(user.passwordResetExpiresAt).getTime();
      if (!Number.isFinite(expiresMs) || expiresMs <= Date.now()) {
        return json(
          {
            error:
              'Invalid or expired 6-digit reset code. Please request a new code.',
          },
          400,
        );
      }

      if (!verifyPassword(code, user.passwordResetCodeHash)) {
        const attemptState = await store.incrementPasswordResetAttempts(
          user.id,
          MAX_OTP_ATTEMPTS,
        );
        if (attemptState.locked) {
          return json(
            {
              error:
                'Too many incorrect reset attempts. Please request a new 6-digit code.',
            },
            429,
          );
        }
        return json(
          {
            error:
              'Invalid or expired 6-digit reset code. Please request a new code.',
          },
          400,
        );
      }

      await store.updateUserPassword(user.id, hashPassword(newPassword));
      return json({
        ok: true,
        message: 'Password reset! You can now sign in with your new password.',
      });
    }

    if (method === 'POST' && path === '/households/join') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const joinLimited = await checkRateLimitOrReject(
        store,
        `join:${claims.sub}`,
        20,
        15 * 60 * 1000,
      );
      if (joinLimited) return joinLimited;

      const body = await parseJsonBody(req);
      const inviteCode =
        typeof body.inviteCode === 'string'
          ? body.inviteCode.trim().toUpperCase().slice(0, 16)
          : '';
      if (!inviteCode) {
        return json({ error: 'Household inviteCode is required.' }, 400);
      }

      const target = await store.getHouseholdByInviteCode(inviteCode);
      if (!target) {
        return json({ error: 'Invalid household invite code.' }, 404);
      }

      await store.updateUserHousehold(claims.sub, target.id);
      const token = signJwt(
        {
          sub: claims.sub,
          email: claims.email,
          fullName: claims.fullName,
          role: claims.role,
          householdId: target.id,
          tv: claims.tv,
        },
        getRequiredEnv('JWT_SECRET'),
      );

      return json({
        token,
        household: {
          id: target.id,
          name: target.name,
          inviteCode: target.inviteCode,
        },
      });
    }

    if (method === 'GET' && path === '/households/members') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const household = await store.getHouseholdById(claims.householdId);
      if (!household) return json({ error: 'Household not found.' }, 404);
      const members = await store.getHouseholdMembers(claims.householdId);

      return json({
        household: {
          id: household.id,
          name: household.name,
          inviteCode: household.inviteCode,
        },
        members: members.map((m) => ({
          ...m,
          isCurrentUser: m.id === claims.sub,
        })),
      });
    }

    if (method === 'GET' && path === '/households/export') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const [bundle, members] = await Promise.all([
        store.getSyncBundle(claims.householdId),
        store.getHouseholdMembers(claims.householdId),
      ]);
      if (!bundle) return json({ error: 'Household not found.' }, 404);

      const exportPayload = {
        schemaVersion: 1,
        application: 'LifeCheckpoint (City of Manila)',
        complianceNotice:
          'Exported under Republic Act No. 10173 (Philippine Data Privacy Act of 2012, Section 18 — Right to Data Portability).',
        exportedAt: new Date().toISOString(),
        account: {
          id: claims.sub,
          fullName: claims.fullName,
          email: claims.email,
          role: claims.role,
        },
        household: {
          id: bundle.household.id,
          name: bundle.household.name,
          inviteCode: bundle.household.inviteCode,
          expiryAlertDays: bundle.household.expiryAlertDays,
          profile: bundle.household.profile,
          members,
        },
        emergencyPlan: bundle.household.plan,
        kitItems: bundle.kitItems,
        safetyCheckins: bundle.checkins,
        customShelters: bundle.shelters.filter(
          (s) => !s.isOfficial && s.createdByHouseholdId === claims.householdId,
        ),
      };

      return new Response(JSON.stringify(exportPayload, null, 2), {
        status: 200,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'content-disposition':
            'attachment; filename="lifecheckpoint_household_data_export.json"',
          'cache-control': 'no-store',
        },
      });
    }

    if (method === 'POST' && path === '/households/invite-code/regenerate') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      if (claims.role === 'admin') {
        return json({ error: 'Only household accounts can rotate family invite codes.' }, 403);
      }

      let nextCode = generateInviteCode(6);
      for (let attempt = 0; attempt < 5; attempt++) {
        const collision = await store.getHouseholdByInviteCode(nextCode);
        if (!collision) break;
        nextCode = generateInviteCode(6);
      }

      const updated = await store.regenerateHouseholdInviteCode(
        claims.householdId,
        nextCode,
      );
      if (!updated) return json({ error: 'Household not found.' }, 404);

      return json({
        inviteCode: updated.inviteCode,
        household: {
          id: updated.id,
          name: updated.name,
          inviteCode: updated.inviteCode,
        },
      });
    }

    if (method === 'POST' && path === '/households/leave') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      if (claims.role === 'admin') {
        return json({ error: 'Admin accounts cannot leave a household.' }, 403);
      }

      const members = await store.getHouseholdMembers(claims.householdId);
      if (members.length <= 1) {
        return json(
          { error: 'You are the only member of this household. Use another Family Code to join a different household.' },
          400,
        );
      }

      const freshHousehold = await createHouseholdWithRetry(
        store,
        `${claims.fullName.split(' ')[0]}'s Household`,
      );
      if (!freshHousehold) {
        return json({ error: 'Could not initialize new household. Please try again.' }, 503);
      }
      await store.updateUserHousehold(claims.sub, freshHousehold.id);
      const token = signJwt(
        {
          sub: claims.sub,
          email: claims.email,
          fullName: claims.fullName,
          role: claims.role,
          householdId: freshHousehold.id,
          tv: claims.tv,
        },
        getRequiredEnv('JWT_SECRET'),
      );

      return json({
        token,
        household: {
          id: freshHousehold.id,
          name: freshHousehold.name,
          inviteCode: freshHousehold.inviteCode,
        },
      });
    }

    if (method === 'GET' && path === '/sync/bundle') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const bundle = await store.getSyncBundle(claims.householdId);
      if (!bundle) return json({ error: 'Household not found' }, 404);
      return json(bundle);
    }

    if (method === 'PUT' && path === '/kit') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const body = await parseJsonBody(req);
      let items: KitItemRecord[] | undefined;
      if (Array.isArray(body.items)) {
        items = [];
        for (const raw of body.items.slice(0, 200)) {
          if (!raw || typeof raw !== 'object') continue;
          const obj = raw as Record<string, unknown>;
          const id = typeof obj.id === 'string' ? obj.id.trim().slice(0, 80) : '';
          const name = typeof obj.name === 'string' ? obj.name.trim().slice(0, 140) : '';
          if (!id || !name) continue;
          const catNum = typeof obj.category === 'number' && Number.isFinite(obj.category)
            ? Math.max(0, Math.min(6, Math.round(obj.category)))
            : 0;
          const qtyNum = typeof obj.quantity === 'number' && Number.isFinite(obj.quantity)
            ? Math.max(0, Math.min(100000, Math.round(obj.quantity)))
            : 0;
          const targetNum =
            typeof obj.targetQuantity === 'number' && Number.isFinite(obj.targetQuantity)
              ? Math.max(1, Math.min(100000, Math.round(obj.targetQuantity)))
              : 1;
          items.push({
            id,
            name,
            category: catNum,
            quantity: qtyNum,
            targetQuantity: targetNum,
            unit:
              typeof obj.unit === 'string' && obj.unit.trim()
                ? obj.unit.trim().slice(0, 32)
                : 'pcs',
            expirationDate:
              typeof obj.expirationDate === 'string' && obj.expirationDate.trim()
                ? obj.expirationDate.trim().slice(0, 40)
                : null,
            isPacked: Boolean(obj.isPacked),
            notes: typeof obj.notes === 'string' ? obj.notes.trim().slice(0, 400) : '',
            lastUpdated:
              typeof obj.lastUpdated === 'string' && obj.lastUpdated.trim()
                ? obj.lastUpdated.trim().slice(0, 40)
                : new Date().toISOString(),
            deleted: Boolean(obj.deleted),
          });
        }
      }
      const profile =
        body.profile && typeof body.profile === 'object'
          ? (body.profile as HouseholdProfileData)
          : undefined;
      const expiryAlertDays =
        typeof body.expiryAlertDays === 'number'
          ? Math.min(365, Math.max(1, Math.round(body.expiryAlertDays)))
          : undefined;

      const merged = await store.upsertKitBatch(claims.householdId, {
        items,
        profile,
        expiryAlertDays,
      });
      return json({ items: merged });
    }

    if (method === 'DELETE' && path.startsWith('/kit/')) {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const itemId = decodeURIComponent(path.slice('/kit/'.length)).trim();
      if (!itemId) return json({ error: 'Item id is required.' }, 400);

      await store.markKitItemDeleted(
        claims.householdId,
        itemId,
        new Date().toISOString(),
      );
      return json({ deleted: true, id: itemId });
    }

    if (method === 'PUT' && path === '/plan') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const body = await parseJsonBody(req);
      if (JSON.stringify(body).length > MAX_PLAN_JSON_BYTES) {
        return json({ error: 'Emergency plan payload is too large.' }, 413);
      }
      const saved = await store.updateEmergencyPlan(claims.householdId, body);
      return json({ plan: saved });
    }

    if (method === 'GET' && path === '/checkins') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const checkins = await store.getCheckins(claims.householdId, 25);
      return json({ checkins });
    }

    if (method === 'POST' && path === '/checkins') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const checkinLimited = await checkRateLimitOrReject(
        store,
        `checkins:${claims.sub}`,
        10,
        5 * 60 * 1000,
      );
      if (checkinLimited) return checkinLimited;

      const body = await parseJsonBody(req);
      const status =
        typeof body.status === 'string' ? body.status.trim().slice(0, 40) : '';
      const note =
        typeof body.note === 'string' ? body.note.trim().slice(0, 500) : '';
      const contactPhone =
        typeof body.contactPhone === 'string'
          ? body.contactPhone.trim().slice(0, 40)
          : '';
      if (!status) return json({ error: 'status is required.' }, 400);
      if (contactPhone.length > 0 && !isValidCheckinContactPhone(contactPhone)) {
        return json({ error: 'Provide a valid contact phone number.' }, 400);
      }

      // Duplicate burst guard: block identical status repeats within 15s (status changes like SOS -> SAFE always pass)
      const upperStatus = status.toUpperCase();
      const recentCheckins = await store.getCheckins(claims.householdId, 5);
      const lastByUser = recentCheckins.find((c) => c.userId === claims.sub);
      if (lastByUser && lastByUser.status.toUpperCase() === upperStatus) {
        const ageMs = Date.now() - new Date(lastByUser.timestamp).getTime();
        if (Number.isFinite(ageMs) && ageMs >= 0 && ageMs < 15_000) {
          const retryAfter = Math.max(1, Math.ceil((15_000 - ageMs) / 1000));
          return json(
            {
              error: `Your ${status} check-in was already received just now. Please wait ${retryAfter}s before sending another identical alert.`,
              retryAfterSeconds: retryAfter,
            },
            429,
            { 'retry-after': String(retryAfter) },
          );
        }
      }

      // If resident confirms SAFE, auto-resolve any prior unacknowledged SOS/Evac alerts for their household
      let resolvedPendingCount = 0;
      if (upperStatus === 'SAFE') {
        resolvedPendingCount = await store.resolveHouseholdActiveSos(
          claims.householdId,
          `${claims.fullName} (Confirmed Safe)`,
        );
      }

      const record = await store.addCheckin({
        householdId: claims.householdId,
        userId: claims.sub,
        authorName: claims.fullName,
        status,
        note,
        contactPhone,
        latitude: parseCoord(body.latitude, -90, 90),
        longitude: parseCoord(body.longitude, -180, 180),
      });

      // Dispatch high-urgency Web Push alerts to household relatives & DRRM admins on distress/evacuation check-ins
      let pushSent = 0;
      const isUrgentCheckin =
        upperStatus.includes('ASSIST') ||
        upperStatus.includes('HELP') ||
        upperStatus.includes('SOS') ||
        upperStatus.includes('EVAC');
      if (isUrgentCheckin) {
        try {
          const targetSubs = await store.getHouseholdAndAdminPushSubscriptions(
            claims.householdId,
            claims.sub,
          );
          if (targetSubs.length > 0) {
            const hh = await store.getHouseholdById(claims.householdId);
            const sender = opts?.sendWebPush ?? sendWebPushNotification;
            const gpsText =
              record.latitude != null && record.longitude != null
                ? ` • GPS: ${record.latitude.toFixed(4)}, ${record.longitude.toFixed(4)}`
                : '';
            const phoneText = record.contactPhone
              ? ` • Callback: ${record.contactPhone}`
              : '';
            const householdLabel = hh?.name ? ` (${hh.name})` : '';
            const isSos =
              upperStatus.includes('ASSIST') ||
              upperStatus.includes('HELP') ||
              upperStatus.includes('SOS');
            const pushPayload = {
              title: isSos
                ? `FAMILY SOS: ${record.authorName}${householdLabel}`
                : `FAMILY EVACUATING: ${record.authorName}${householdLabel}`,
              body: `${note || status}${phoneText}${gpsText}`,
              severity: isSos ? 'critical' : 'warning',
              tag: `checkin-${record.id}`,
              url: './',
            };
            const dispatchResult = await dispatchWebPushBatches(
              targetSubs,
              pushPayload,
              store,
              sender,
              {
                urgency: 'high',
                ttlSeconds: 1800,
                deadlineMs: 4000,
              },
            );
            pushSent = dispatchResult.sent;
          }
        } catch {
          // Non-fatal: check-in is already persisted in PostgreSQL
        }
      }

      return json({ checkin: record, pushSent, resolvedPendingCount }, 201);
    }

    if (method === 'GET' && path === '/shelters') {
      const claims = await getActiveSession(req, store);
      const shelters = await store.getShelters(claims?.householdId ?? null);
      return json({ shelters });
    }

    if (method === 'POST' && path === '/shelters') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const body = await parseJsonBody(req);
      const name =
        typeof body.name === 'string' ? body.name.trim().slice(0, 140) : '';
      if (!name) return json({ error: 'Shelter name is required.' }, 400);

      const rawId =
        typeof body.id === 'string' && body.id.trim() ? body.id.trim().slice(0, 80) : '';
      const isAdminOfficial = claims.role === 'admin' && body.isOfficial === true;
      const safeId = isAdminOfficial
        ? rawId || `official_${Date.now()}`
        : rawId.startsWith('custom_')
          ? rawId
          : `custom_${Date.now()}`;

      const shelter: EvacuationCenterRecord = {
        id: safeId,
        name,
        address:
          typeof body.address === 'string' && body.address.trim()
            ? body.address.trim().slice(0, 240)
            : 'Local Barangay Site, City of Manila',
        city:
          typeof body.city === 'string' && body.city.trim()
            ? body.city.trim().slice(0, 60)
            : 'Manila',
        latitude: parseCoord(body.latitude, -90, 90) ?? 14.5822,
        longitude: parseCoord(body.longitude, -180, 180) ?? 120.9882,
        contactPerson:
          typeof body.contactPerson === 'string' && body.contactPerson.trim()
            ? body.contactPerson.trim().slice(0, 100)
            : 'Barangay DRRM Officer',
        contactNumber:
          typeof body.contactNumber === 'string' && body.contactNumber.trim()
            ? body.contactNumber.trim().slice(0, 60)
            : '(02) 8568-6909',
        capacityPeople:
          typeof body.capacityPeople === 'number'
            ? Math.max(0, Math.min(100000, Math.round(body.capacityPeople)))
            : 400,
        currentOccupancy:
          typeof body.currentOccupancy === 'number' && Number.isFinite(body.currentOccupancy)
            ? Math.max(0, Math.min(100000, Math.round(body.currentOccupancy)))
            : 0,
        isOpen: typeof body.isOpen === 'boolean' ? body.isOpen : true,
        facilities:
          typeof body.facilities === 'string' && body.facilities.trim()
            ? body.facilities.trim().slice(0, 300)
            : 'Community Saved Evacuation Shelter',
        isOfficial: isAdminOfficial,
      };

      const saved = await store.addShelter(
        isAdminOfficial ? null : claims.householdId,
        shelter,
      );
      if (!saved) {
        return json(
          { error: 'Cannot overwrite an official or another household shelter.' },
          403,
        );
      }
      return json({ shelter: saved }, 201);
    }

    if (method === 'DELETE' && path.startsWith('/shelters/')) {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);

      const id = decodeURIComponent(path.slice('/shelters/'.length)).trim();
      if (!id) return json({ error: 'Shelter id is required.' }, 400);
      const deleted = await store.deleteHouseholdShelter(claims.householdId, id);
      if (!deleted) {
        return json(
          { error: 'Custom household shelter not found or cannot delete official shelter.' },
          404,
        );
      }
      return json({ deleted: true, id });
    }

    if (method === 'PATCH' && path.startsWith('/shelters/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin access required to update shelter status.',
      );
      if (denied) return denied;

      const id = decodeURIComponent(path.slice('/shelters/'.length)).trim();
      const body = await parseJsonBody(req);
      const updated = await store.updateShelterStatus(id, {
        isOpen: typeof body.isOpen === 'boolean' ? body.isOpen : undefined,
        capacityPeople:
          typeof body.capacityPeople === 'number' && Number.isFinite(body.capacityPeople)
            ? Math.max(0, Math.min(100000, Math.round(body.capacityPeople)))
            : undefined,
        currentOccupancy:
          typeof body.currentOccupancy === 'number' && Number.isFinite(body.currentOccupancy)
            ? Math.max(0, Math.min(100000, Math.round(body.currentOccupancy)))
            : undefined,
        name:
          typeof body.name === 'string' && body.name.trim()
            ? body.name.trim().slice(0, 140)
            : undefined,
        address:
          typeof body.address === 'string' && body.address.trim()
            ? body.address.trim().slice(0, 240)
            : undefined,
        city:
          typeof body.city === 'string' && body.city.trim()
            ? body.city.trim().slice(0, 60)
            : undefined,
        latitude: parseCoord(body.latitude, -90, 90) ?? undefined,
        longitude: parseCoord(body.longitude, -180, 180) ?? undefined,
        contactPerson:
          typeof body.contactPerson === 'string'
            ? body.contactPerson.trim().slice(0, 100)
            : undefined,
        contactNumber:
          typeof body.contactNumber === 'string'
            ? body.contactNumber.trim().slice(0, 60)
            : undefined,
        facilities:
          typeof body.facilities === 'string'
            ? body.facilities.trim().slice(0, 300)
            : undefined,
      });

      if (!updated) return json({ error: 'Shelter not found.' }, 404);
      const changes: string[] = [];
      if (typeof body.isOpen === 'boolean') {
        changes.push(`status=${updated.isOpen ? 'OPEN' : 'STANDBY'}`);
      }
      if (typeof body.currentOccupancy === 'number') {
        changes.push(`occupancy=${updated.currentOccupancy}/${updated.capacityPeople}`);
      }
      if (typeof body.capacityPeople === 'number') {
        changes.push(`capacity=${updated.capacityPeople}`);
      }
      if (typeof body.name === 'string' && body.name.trim()) {
        changes.push(`name="${updated.name}"`);
      }
      await logAdminAction(
        store,
        claims,
        'UPDATE_SHELTER',
        'shelter',
        updated.id,
        `Updated shelter "${updated.name}"${changes.length > 0 ? ` (${changes.join(', ')})` : ''}`,
      );
      return json({ shelter: updated });
    }

    if (method === 'PATCH' && path.startsWith('/admin/checkins/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;
      const id = decodeURIComponent(path.slice('/admin/checkins/'.length)).trim();
      if (!id || !UUID_REGEX.test(id)) {
        return json({ error: 'Valid check-in id is required.' }, 400);
      }
      const body = await parseJsonBody(req);
      const acknowledged =
        typeof body.acknowledged === 'boolean' ? body.acknowledged : undefined;
      const dispatchReply =
        typeof body.dispatchReply === 'string'
          ? body.dispatchReply.trim().slice(0, 400)
          : undefined;
      if (acknowledged === undefined && (!dispatchReply || dispatchReply.length === 0)) {
        return json(
          { error: 'Provide either acknowledged (boolean) or dispatchReply (message).' },
          400,
        );
      }
      const actorName = claims?.fullName || 'Manila DRRMO Admin';
      const updated = await store.acknowledgeCheckin(
        id,
        actorName,
        acknowledged,
        dispatchReply,
      );
      if (!updated) return json({ error: 'Check-in not found.' }, 404);

      // Targeted W3C Web Push back to the distressed household's subscribed devices
      let pushSent = 0;
      if ((dispatchReply && dispatchReply.length > 0) || acknowledged === true) {
        try {
          const hhSubs = await store.getHouseholdPushSubscriptions(updated.householdId);
          if (hhSubs.length > 0) {
            const sender = opts?.sendWebPush ?? sendWebPushNotification;
            const hasReply = Boolean(dispatchReply && dispatchReply.length > 0);
            const pushPayload = {
              title: hasReply
                ? 'MANILA DRRMO RESCUE UPDATE'
                : 'MANILA DRRMO — SOS ACKNOWLEDGED',
              body: hasReply
                ? `${dispatchReply} — ${actorName}`
                : `${actorName} acknowledged your ${updated.status} check-in and is coordinating assistance.`,
              severity: 'critical',
              tag: `dispatch-${updated.id}`,
              url: './',
            };
            const pushRes = await dispatchWebPushBatches(
              hhSubs,
              pushPayload,
              store,
              sender,
              {
                urgency: 'high',
                ttlSeconds: 1800,
                deadlineMs: 4000,
              },
            );
            pushSent = pushRes.sent;
          }
        } catch {
          // Non-fatal: dispatch reply & acknowledgement are already persisted in PostgreSQL
        }
      }

      const auditAction =
        dispatchReply && acknowledged === true
          ? 'DISPATCH_AND_ASSIST_CHECKIN'
          : dispatchReply
            ? 'DISPATCH_REPLY_CHECKIN'
            : acknowledged === true
              ? 'ACKNOWLEDGE_CHECKIN'
              : 'REOPEN_CHECKIN';
      const auditSummary = dispatchReply
        ? `Sent DRRM rescue update to ${updated.authorName}${acknowledged === true ? ' & marked assisted' : ''}: "${dispatchReply.slice(0, 120)}" (push sent: ${pushSent})`
        : `${acknowledged ? 'Marked assisted' : 'Reopened'} ${updated.status} check-in from ${updated.authorName}`;

      await logAdminAction(
        store,
        claims,
        auditAction,
        'checkin',
        updated.id,
        auditSummary,
      );
      return json({ checkin: updated, pushSent });
    }

    if (method === 'GET' && path === '/push/public-key') {
      const vapid = await store.getOrCreateVapidKeys();
      return json({ publicKey: vapid.publicKey });
    }

    if (method === 'POST' && path === '/push/subscribe') {
      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `push_sub:${ip}`,
        150,
        15 * 60 * 1000,
      );
      if (limited) return limited;

      const body = await parseJsonBody(req);
      const endpoint =
        typeof body.endpoint === 'string' ? body.endpoint.trim() : '';
      const rawKeys =
        body.keys && typeof body.keys === 'object'
          ? (body.keys as Record<string, unknown>)
          : {};
      const p256dh =
        typeof rawKeys.p256dh === 'string'
          ? rawKeys.p256dh.trim()
          : typeof body.p256dh === 'string'
            ? body.p256dh.trim()
            : '';
      const auth =
        typeof rawKeys.auth === 'string'
          ? rawKeys.auth.trim()
          : typeof body.auth === 'string'
            ? body.auth.trim()
            : '';

      if (!isValidPushEndpoint(endpoint) || !isValidPushKeys(p256dh, auth)) {
        return json(
          { error: 'Valid HTTPS push subscription endpoint and P-256 keys are required.' },
          400,
        );
      }

      const claims = await getActiveSession(req, store);
      await store.upsertPushSubscription({
        endpoint,
        p256dh,
        auth,
        userId: claims?.sub ?? null,
      });
      return json({ subscribed: true }, 201);
    }

    if (
      (method === 'POST' && path === '/push/unsubscribe') ||
      (method === 'DELETE' && path === '/push/subscribe')
    ) {
      const body = await parseJsonBody(req);
      const endpoint =
        typeof body.endpoint === 'string' ? body.endpoint.trim() : '';
      if (!endpoint) {
        return json({ error: 'Push subscription endpoint is required.' }, 400);
      }
      await store.deletePushSubscription(endpoint);
      return json({ unsubscribed: true });
    }

    if (method === 'GET' && path === '/advisories') {
      const advisories = await store.getAdvisories(true);
      return json({ advisories });
    }

    if (method === 'POST' && path === '/admin/advisories') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to post advisories.',
      );
      if (denied) return denied;
      const body = await parseJsonBody(req);
      const title = typeof body.title === 'string' ? body.title.trim() : '';
      const message = typeof body.message === 'string' ? body.message.trim() : '';
      if (!title || !message) {
        return json({ error: 'Advisory title and message are required.' }, 400);
      }
      const rawSev = typeof body.severity === 'string' ? body.severity.toLowerCase() : 'warning';
      const severity: AdvisorySeverity =
        rawSev === 'critical' || rawSev === 'info' ? rawSev : 'warning';
      const area =
        typeof body.area === 'string' && body.area.trim()
          ? body.area.trim().slice(0, 80)
          : 'City of Manila';

      const advisory = await store.createAdvisory({
        title: title.slice(0, 140),
        message: message.slice(0, 600),
        severity,
        area,
        authorName: claims?.fullName || 'DRRM Admin',
      });

      // Best-effort W3C Web Push fanout across all subscribed devices (paginated, bounded deadline)
      let pushSent = 0;
      try {
        const sender = opts?.sendWebPush ?? sendWebPushNotification;
        const prefix =
          advisory.severity === 'critical'
            ? 'EMERGENCY ALERT'
            : advisory.severity === 'warning'
              ? 'DRRM WARNING'
              : 'DRRM ADVISORY';
        const pushPayload = {
          title: `${prefix}: ${advisory.title}`,
          body: `${advisory.area} — ${advisory.message}`,
          severity: advisory.severity,
          area: advisory.area,
          tag: `advisory-${advisory.id}`,
          url: './',
        };

        const startedAt = Date.now();
        const totalDeadlineMs = 8000;
        const pageSize = 250;
        let offset = 0;
        const seenEndpoints = new Set<string>();

        while (Date.now() - startedAt < totalDeadlineMs - 200) {
          const page = await store.getPushSubscriptions(pageSize, offset);
          if (page.length === 0) break;
          const fresh = page.filter((s) => {
            if (seenEndpoints.has(s.endpoint)) return false;
            seenEndpoints.add(s.endpoint);
            return true;
          });
          let deletedOnPage = 0;
          if (fresh.length > 0) {
            const remainingMs = totalDeadlineMs - (Date.now() - startedAt);
            const batchRes = await dispatchWebPushBatches(
              fresh,
              pushPayload,
              store,
              sender,
              {
                urgency: advisory.severity === 'critical' ? 'high' : 'normal',
                ttlSeconds: 3600,
                deadlineMs: remainingMs,
              },
            );
            pushSent += batchRes.sent;
            deletedOnPage = batchRes.expired;
          }
          if (page.length < pageSize) break;
          if (fresh.length === 0) break;
          offset += Math.max(0, page.length - deletedOnPage);
        }
      } catch {
        // Non-fatal: advisory is already persisted in PostgreSQL
      }

      await logAdminAction(
        store,
        claims,
        'PUBLISH_ADVISORY',
        'advisory',
        advisory.id,
        `Published [${advisory.severity.toUpperCase()}] advisory "${advisory.title}" for ${advisory.area} (push sent: ${pushSent})`,
      );

      return json({ advisory, pushSent }, 201);
    }

    if (method === 'PATCH' && path.startsWith('/admin/advisories/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;
      const id = decodeURIComponent(path.slice('/admin/advisories/'.length)).trim();
      if (!id || !UUID_REGEX.test(id)) {
        return json({ error: 'Valid advisory id is required.' }, 400);
      }
      const body = await parseJsonBody(req);
      const rawSev = typeof body.severity === 'string' ? body.severity.toLowerCase() : undefined;
      const severity: AdvisorySeverity | undefined =
        rawSev === 'critical' || rawSev === 'warning' || rawSev === 'info'
          ? rawSev
          : undefined;
      const updated = await store.updateAdvisory(id, {
        isActive: typeof body.isActive === 'boolean' ? body.isActive : undefined,
        title: typeof body.title === 'string' && body.title.trim() ? body.title.trim().slice(0, 140) : undefined,
        message: typeof body.message === 'string' && body.message.trim() ? body.message.trim().slice(0, 600) : undefined,
        severity,
        area: typeof body.area === 'string' && body.area.trim() ? body.area.trim().slice(0, 80) : undefined,
      });
      if (!updated) return json({ error: 'Advisory not found.' }, 404);
      await logAdminAction(
        store,
        claims,
        'UPDATE_ADVISORY',
        'advisory',
        updated.id,
        `Updated advisory "${updated.title}" (active=${updated.isActive ? 'YES' : 'NO'}, severity=${updated.severity})`,
      );
      return json({ advisory: updated });
    }

    if (method === 'DELETE' && path.startsWith('/admin/advisories/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;
      const id = decodeURIComponent(path.slice('/admin/advisories/'.length)).trim();
      if (!id || !UUID_REGEX.test(id)) {
        return json({ error: 'Valid advisory id is required.' }, 400);
      }
      const deleted = await store.deleteAdvisory(id);
      if (!deleted) return json({ error: 'Advisory not found.' }, 404);
      await logAdminAction(
        store,
        claims,
        'DELETE_ADVISORY',
        'advisory',
        id,
        `Deleted DRRM advisory ${id}`,
      );
      return json({ deleted: true, id });
    }

    if (method === 'GET' && path === '/admin/audit-logs/export') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;
      const logs = await store.getAdminAuditLogs(500);
      const header = [
        'id',
        'timestamp_utc',
        'actor_name',
        'actor_email',
        'action',
        'target_type',
        'target_id',
        'summary',
      ].join(',');
      const lines = logs.map((l) =>
        [
          l.id,
          l.createdAt,
          l.actorName,
          l.actorEmail,
          l.action,
          l.targetType,
          l.targetId,
          l.summary,
        ]
          .map(csvCell)
          .join(','),
      );
      return new Response([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition':
            'attachment; filename="lifecheckpoint_admin_audit_logs.csv"',
          'cache-control': 'no-store',
        },
      });
    }

    if (method === 'GET' && path === '/admin/households/export') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;

      const overview = await store.getAdminOverview();
      const header = [
        'household_name',
        'invite_code',
        'primary_resident_name',
        'resident_emails',
        'home_address',
        'emergency_contacts',
        'readiness_pct',
        'packed_items',
        'total_items',
        'household_size',
        'adults',
        'children',
        'infants',
        'seniors',
        'pets',
        'chronic_medical_needs',
        'flood_prone',
        'earthquake_zone',
        'primary_meeting_point',
        'secondary_meeting_point',
        'last_synced_utc',
      ].join(',');

      const lines = overview.households.map((h) => {
        const primaryName = h.accounts[0]?.fullName || '';
        const emails =
          h.accounts.length > 0
            ? h.accounts.map((a) => `${a.fullName} <${a.email}>`).join('; ')
            : h.memberEmails.join('; ');
        const contacts = h.emergencyContacts
          .map((ct) =>
            ct.relationship
              ? `${ct.name} (${ct.relationship}): ${ct.phoneNumber}`
              : `${ct.name}: ${ct.phoneNumber}`,
          )
          .join('; ');
        const accountPhones = h.accounts
          .filter((a) => a.phoneNumber && a.phoneNumber.trim().length > 0)
          .map((a) => `${a.fullName}: ${a.phoneNumber}`)
          .join('; ');
        const combinedContacts = contacts || accountPhones;
        return [
          h.name,
          h.inviteCode,
          primaryName,
          emails,
          h.homeAddress,
          combinedContacts,
          h.readinessPct,
          h.packedCount,
          h.itemCount,
          h.memberCount,
          h.profile.adults,
          h.profile.children,
          h.profile.infants,
          h.profile.seniors,
          h.profile.pets,
          h.profile.hasChronicMedicalNeeds ? 'YES' : 'NO',
          h.profile.isFloodProne ? 'YES' : 'NO',
          h.profile.isEarthquakeZone ? 'YES' : 'NO',
          h.primaryMeetingPoint,
          h.secondaryMeetingPoint,
          h.updatedAt,
        ]
          .map(csvCell)
          .join(',');
      });

      await logAdminAction(
        store,
        claims,
        'EXPORT_HOUSEHOLDS_CSV',
        'household',
        'all',
        `Exported ${overview.households.length} synced household record(s) to SitRep CSV`,
      );

      return new Response([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition':
            'attachment; filename="lifecheckpoint_households_sitrep.csv"',
          'cache-control': 'no-store',
        },
      });
    }

    if (method === 'GET' && path === '/admin/checkins/export') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;

      const overview = await store.getAdminOverview();
      const header = [
        'id',
        'timestamp_utc',
        'status',
        'acknowledged',
        'acknowledged_by',
        'acknowledged_at_utc',
        'author_name',
        'author_email',
        'household_name',
        'home_address',
        'contact_phone',
        'note',
        'latitude',
        'longitude',
        'dispatch_reply',
        'dispatch_replied_by',
        'dispatch_replied_at_utc',
      ].join(',');

      const lines = overview.recentCheckins.map((c) =>
        [
          c.id,
          c.timestamp,
          c.status,
          c.acknowledgedAt ? 'YES' : 'NO',
          c.acknowledgedBy ?? '',
          c.acknowledgedAt ?? '',
          c.authorName,
          c.authorEmail,
          c.householdName,
          c.homeAddress,
          c.contactPhone,
          c.note,
          c.latitude ?? '',
          c.longitude ?? '',
          c.dispatchReply ?? '',
          c.dispatchRepliedBy ?? '',
          c.dispatchRepliedAt ?? '',
        ]
          .map(csvCell)
          .join(','),
      );

      await logAdminAction(
        store,
        claims,
        'EXPORT_CHECKINS_CSV',
        'checkin',
        'all',
        `Exported ${overview.recentCheckins.length} household check-in / SOS record(s) to SitRep CSV`,
      );

      return new Response([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition':
            'attachment; filename="lifecheckpoint_sos_checkins_sitrep.csv"',
          'cache-control': 'no-store',
        },
      });
    }

    if (method === 'GET' && path === '/admin/overview') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required.',
      );
      if (denied) return denied;
      const overview = await store.getAdminOverview();
      const evaluations = await store.getEvaluations();
      return json({
        ...overview,
        evaluationSummary: buildEvaluationSummary(evaluations),
      });
    }

    if (method === 'POST' && path === '/admin/shelters') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to add official shelters.',
      );
      if (denied) return denied;

      const body = await parseJsonBody(req);
      const name = typeof body.name === 'string' ? body.name.trim() : '';
      if (!name) return json({ error: 'Shelter name is required.' }, 400);

      const shelter: EvacuationCenterRecord = {
        id:
          typeof body.id === 'string' && body.id.trim()
            ? body.id.trim().slice(0, 80)
            : `official_${Date.now()}`,
        name: name.slice(0, 140),
        address:
          typeof body.address === 'string' && body.address.trim()
            ? body.address.trim().slice(0, 240)
            : 'City of Manila',
        city:
          typeof body.city === 'string' && body.city.trim()
            ? body.city.trim().slice(0, 60)
            : 'Manila',
        latitude: parseCoord(body.latitude, -90, 90) ?? 14.5822,
        longitude: parseCoord(body.longitude, -180, 180) ?? 120.9882,
        contactPerson:
          typeof body.contactPerson === 'string' && body.contactPerson.trim()
            ? body.contactPerson.trim().slice(0, 100)
            : 'Manila DRRMO',
        contactNumber:
          typeof body.contactNumber === 'string' && body.contactNumber.trim()
            ? body.contactNumber.trim().slice(0, 60)
            : '(02) 8568-6909',
        capacityPeople:
          typeof body.capacityPeople === 'number' && Number.isFinite(body.capacityPeople)
            ? Math.max(0, Math.min(100000, Math.round(body.capacityPeople)))
            : 500,
        currentOccupancy:
          typeof body.currentOccupancy === 'number' && Number.isFinite(body.currentOccupancy)
            ? Math.max(0, Math.min(100000, Math.round(body.currentOccupancy)))
            : 0,
        isOpen: typeof body.isOpen === 'boolean' ? body.isOpen : true,
        facilities:
          typeof body.facilities === 'string' && body.facilities.trim()
            ? body.facilities.trim().slice(0, 300)
            : 'Official Emergency Evacuation Center',
        isOfficial: true,
      };

      const saved = await store.addShelter(null, shelter);
      if (!saved) {
        return json({ error: 'Unable to save shelter.' }, 500);
      }
      await logAdminAction(
        store,
        claims,
        'CREATE_SHELTER',
        'shelter',
        saved.id,
        `Added official shelter "${saved.name}" (capacity ${saved.capacityPeople})`,
      );
      return json({ shelter: saved }, 201);
    }

    if (method === 'DELETE' && path.startsWith('/admin/shelters/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to remove shelters.',
      );
      if (denied) return denied;
      const id = decodeURIComponent(path.slice('/admin/shelters/'.length)).trim();
      if (!id) return json({ error: 'Shelter id is required.' }, 400);
      const deleted = await store.deleteShelter(id);
      if (!deleted) return json({ error: 'Shelter not found.' }, 404);
      await logAdminAction(
        store,
        claims,
        'DELETE_SHELTER',
        'shelter',
        id,
        `Removed evacuation shelter ${id}`,
      );
      return json({ deleted: true, id });
    }

    if (method === 'GET' && path === '/telemetry') {
      const url = new URL(req.url, 'http://localhost');
      const rawLat = Number(url.searchParams.get('lat') ?? 14.5822);
      const rawLng = Number(url.searchParams.get('lng') ?? 120.9882);
      const lat = Number.isFinite(rawLat) && rawLat >= -90 && rawLat <= 90 ? rawLat : 14.5822;
      const lng =
        Number.isFinite(rawLng) && rawLng >= -180 && rawLng <= 180 ? rawLng : 120.9882;

      const cacheKey = `${lat.toFixed(2)},${lng.toFixed(2)}`;
      const cached = await store.getTelemetryCache(cacheKey);
      if (cached) {
        const ageMs = Date.now() - new Date(cached.fetchedAt).getTime();
        if (ageMs < TELEMETRY_TTL_MS) {
          return json({ ...cached.payload, cached: true, lastUpdated: cached.fetchedAt });
        }
      }

      const fetched = await fetchUpstreamTelemetry(lat, lng);
      if (fetched) {
        await store.setTelemetryCache(cacheKey, lat, lng, fetched);
        return json({
          ...fetched,
          cached: false,
          lastUpdated: new Date().toISOString(),
        });
      }

      if (cached) {
        return json({
          ...cached.payload,
          cached: true,
          stale: true,
          lastUpdated: cached.fetchedAt,
        });
      }

      return json({ error: 'Upstream telemetry temporarily unavailable.' }, 503);
    }

    if (method === 'GET' && path === '/flood-status') {
      const corridors = await store.getFloodCorridors();
      return json({ corridors });
    }

    if (method === 'PATCH' && path.startsWith('/admin/flood-status/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to update flood status.',
      );
      if (denied) return denied;
      const id = decodeURIComponent(path.slice('/admin/flood-status/'.length)).trim();
      if (!id) return json({ error: 'Corridor id is required.' }, 400);

      const body = await parseJsonBody(req);
      const rawStatus =
        typeof body.status === 'string' ? body.status.trim().toLowerCase() : undefined;
      const validStatuses: FloodCorridorStatus[] = [
        'passable',
        'gutter_deep',
        'knee_deep',
        'impassable',
      ];
      if (rawStatus !== undefined && !validStatuses.includes(rawStatus as FloodCorridorStatus)) {
        return json(
          { error: 'Status must be passable, gutter_deep, knee_deep, or impassable.' },
          400,
        );
      }
      const updated = await store.updateFloodCorridor(id, {
        status: rawStatus as FloodCorridorStatus | undefined,
        notes:
          typeof body.notes === 'string' ? body.notes.trim().slice(0, 300) : undefined,
        updatedBy: claims?.fullName || 'Manila DRRMO Admin',
      });
      if (!updated) return json({ error: 'Flood corridor not found.' }, 404);
      await logAdminAction(
        store,
        claims,
        'UPDATE_FLOOD_CORRIDOR',
        'flood_corridor',
        updated.id,
        `Updated "${updated.corridor}" flood status to ${updated.status.toUpperCase()}${updated.notes ? ` — ${updated.notes}` : ''}`,
      );
      return json({ corridor: updated });
    }

    if (method === 'POST' && path === '/evaluations') {
      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `eval:${ip}`,
        60,
        60 * 60 * 1000,
      );
      if (limited) return limited;

      const claims = await getActiveSession(req, store);
      const body = await parseJsonBody(req);

      const functionalityScore = clampLikert(body.functionalityScore);
      const usabilityScore = clampLikert(body.usabilityScore);
      const reliabilityScore = clampLikert(body.reliabilityScore);
      const effectivenessScore = clampLikert(body.effectivenessScore);

      if (
        functionalityScore === null ||
        usabilityScore === null ||
        reliabilityScore === null ||
        effectivenessScore === null
      ) {
        return json(
          { error: 'All four ISO/IEC 25010 scores must be integers from 1 to 5.' },
          400,
        );
      }

      const rawRole =
        typeof body.respondentRole === 'string'
          ? body.respondentRole.trim().toLowerCase()
          : 'resident';
      const respondentRole: RespondentRole =
        rawRole === 'drrm' || rawRole === 'it_expert' || rawRole === 'other'
          ? rawRole
          : 'resident';

      const saved = await store.createEvaluation({
        householdId: claims?.householdId ?? null,
        respondentLabel:
          typeof body.respondentLabel === 'string' && body.respondentLabel.trim()
            ? body.respondentLabel.trim().slice(0, 80)
            : claims?.fullName || 'Anonymous Household',
        respondentRole,
        platform:
          typeof body.platform === 'string' && body.platform.trim()
            ? body.platform.trim().toLowerCase().slice(0, 24)
            : 'web',
        functionalityScore,
        usabilityScore,
        reliabilityScore,
        effectivenessScore,
        readinessPercentage:
          typeof body.readinessPercentage === 'number'
            ? Number(body.readinessPercentage.toFixed(1))
            : 0,
        rawCompletionPercentage:
          typeof body.rawCompletionPercentage === 'number'
            ? Number(body.rawCompletionPercentage.toFixed(1))
            : 0,
        comments:
          typeof body.comments === 'string' ? body.comments.trim().slice(0, 500) : '',
      });

      return json({ evaluation: saved }, 201);
    }

    if (method === 'GET' && path === '/evaluations/summary') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Researcher/Admin authorization required to view Chapter 4 dataset.',
      );
      if (denied) return denied;
      const rows = await store.getEvaluations();
      return json(buildEvaluationSummary(rows));
    }

    if (method === 'GET' && path === '/evaluations/export') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Researcher/Admin authorization required to export CSV.',
      );
      if (denied) return denied;

      const rows = await store.getEvaluations();
      const header = [
        'id',
        'created_at',
        'respondent_label',
        'respondent_role',
        'platform',
        'functionality_score',
        'usability_score',
        'offline_reliability_score',
        'effectiveness_score',
        'weighted_mean',
        'verbal_interpretation',
        'readiness_percentage',
        'raw_completion_percentage',
        'comments',
      ].join(',');

      const lines = rows.map((r) => {
        const meanNum =
          (r.functionalityScore +
            r.usabilityScore +
            r.reliabilityScore +
            r.effectivenessScore) /
          4;
        const mean = meanNum.toFixed(2);
        return [
          r.id,
          r.createdAt,
          r.respondentLabel,
          r.respondentRole || 'resident',
          r.platform,
          r.functionalityScore,
          r.usabilityScore,
          r.reliabilityScore,
          r.effectivenessScore,
          mean,
          likertVerbalInterpretation(meanNum),
          r.readinessPercentage,
          r.rawCompletionPercentage,
          r.comments,
        ]
          .map(csvCell)
          .join(',');
      });

      return new Response([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition':
            'attachment; filename="lifecheckpoint_iso25010_evaluations.csv"',
          'cache-control': 'no-store',
        },
      });
    }

    // ─── In-App WebRTC Voice Call Signaling (Free App-to-App Rescue Audio) ───

    if (method === 'POST' && path === '/admin/calls') {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to start an in-app voice call.',
      );
      if (denied) return denied;

      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `admin_call:${ip}`,
        20,
        5 * 60 * 1000,
      );
      if (limited) return limited;

      const body = await parseJsonBody(req);
      const householdId =
        typeof body.householdId === 'string' ? body.householdId.trim() : '';
      if (!UUID_REGEX.test(householdId)) {
        return json({ error: 'Valid target householdId is required.' }, 400);
      }

      const offer = parseRtcSdp(body.offer, 'offer');
      if (!offer) {
        return json({ error: 'Valid WebRTC SDP offer is required.' }, 400);
      }

      const household = await store.getHouseholdById(householdId);
      if (!household) {
        return json({ error: 'Target household not found.' }, 404);
      }

      const callerName =
        (typeof body.callerName === 'string' && body.callerName.trim()) ||
        claims?.fullName ||
        'Manila DRRMO';

      const call = await store.createVoiceCall({
        householdId: household.id,
        callerName: callerName.slice(0, 100),
        callerRole: 'admin',
        callerUserId: claims?.sub ?? null,
        offer,
      });

      const initialIce = parseRtcIceCandidates(body.candidates);
      const finalCall =
        initialIce.length > 0
          ? (await store.appendVoiceCallIceCandidates(
              call.id,
              'caller',
              initialIce,
            )) ?? call
          : call;

      let pushSent = 0;
      try {
        const hhSubs = await store.getHouseholdPushSubscriptions(household.id);
        if (hhSubs.length > 0) {
          const sender = opts?.sendWebPush ?? sendWebPushNotification;
          const pushRes = await dispatchWebPushBatches(
            hhSubs,
            {
              title: '📞 Incoming Manila DRRMO Voice Call',
              body: `${callerName} is calling ${household.name} in-app. Open LifeCheckpoint to answer!`,
              severity: 'critical',
              tag: `voice-call-${finalCall.id}`,
              url: './',
            },
            store,
            sender,
            { urgency: 'high', ttlSeconds: 90, deadlineMs: 3000 },
          );
          pushSent = pushRes.sent;
        }
      } catch {
        // Non-fatal: call record is already live for in-app polling
      }

      await logAdminAction(
        store,
        claims,
        'INITIATE_VOICE_CALL',
        'household',
        household.id,
        `Initiated in-app WebRTC voice call to ${household.name} (push sent: ${pushSent})`,
      );

      return json({ call: finalCall, pushSent }, 201);
    }

    if (method === 'GET' && path === '/calls/ice-config') {
      const claims = await getActiveSession(req, store);
      const providedCode = req.headers.get('x-admin-code')?.trim() ?? '';
      if (!claims) {
        if (!providedCode) {
          return json({ error: 'Authentication required.' }, 401);
        }
        const denied = await verifyAdminCodeWithRateLimit(
          req,
          store,
          null,
          providedCode,
          'Invalid admin authorization.',
        );
        if (denied) return denied;
      }
      const iceServers = await resolveVoiceIceServers();
      const hasTurn = iceServers.some((s) => {
        const u = s.urls;
        if (typeof u === 'string') return /^turns?:/i.test(u);
        if (Array.isArray(u)) return u.some((x) => /^turns?:/i.test(String(x)));
        return false;
      });
      return json({ iceServers, hasTurn });
    }

    if (method === 'GET' && path === '/calls/incoming') {
      const claims = await getActiveSession(req, store);
      if (!claims) {
        return json({ error: 'Authentication required.' }, 401);
      }
      if (!claims.householdId || claims.role === 'admin') {
        return json({ call: null });
      }
      const call = await store.getIncomingVoiceCallForHousehold(
        claims.householdId,
        90,
      );
      return json({ call });
    }

    if (method === 'GET' && path.startsWith('/calls/')) {
      const callId = path.slice('/calls/'.length).trim();
      if (!UUID_REGEX.test(callId)) {
        return json({ error: 'Invalid voice call ID.' }, 400);
      }
      const call = await store.getVoiceCallById(callId);
      if (!call) {
        return json({ error: 'Voice call not found.' }, 404);
      }
      const claims = await getActiveSession(req, store);
      const authz = await authorizeVoiceCallParticipant(
        req,
        store,
        claims,
        call.householdId,
      );
      if (!authz.ok) return authz.response;
      return json({ call });
    }

    if (
      method === 'POST' &&
      path.startsWith('/calls/') &&
      path.endsWith('/answer')
    ) {
      const callId = path
        .slice('/calls/'.length, -'/answer'.length)
        .trim();
      if (!UUID_REGEX.test(callId)) {
        return json({ error: 'Invalid voice call ID.' }, 400);
      }
      const claims = await getActiveSession(req, store);
      if (!claims) {
        return json({ error: 'Authentication required.' }, 401);
      }
      const existing = await store.getVoiceCallById(callId);
      if (!existing) {
        return json({ error: 'Voice call not found.' }, 404);
      }
      if (existing.householdId !== claims.householdId) {
        return json(
          { error: 'Not authorized to answer this voice call.' },
          403,
        );
      }
      const body = await parseJsonBody(req);
      const answer = parseRtcSdp(body.answer, 'answer');
      if (!answer) {
        return json({ error: 'Valid WebRTC SDP answer is required.' }, 400);
      }
      const answered = await store.answerVoiceCall(
        callId,
        answer,
        claims.fullName || 'Household Member',
      );
      if (!answered) {
        return json(
          { error: 'This call is no longer ringing or was already answered.' },
          409,
        );
      }
      const initialIce = parseRtcIceCandidates(body.candidates);
      const finalCall =
        initialIce.length > 0
          ? (await store.appendVoiceCallIceCandidates(
              callId,
              'callee',
              initialIce,
            )) ?? answered
          : answered;
      return json({ call: finalCall });
    }

    if (
      method === 'POST' &&
      path.startsWith('/calls/') &&
      path.endsWith('/ice')
    ) {
      const callId = path.slice('/calls/'.length, -'/ice'.length).trim();
      if (!UUID_REGEX.test(callId)) {
        return json({ error: 'Invalid voice call ID.' }, 400);
      }
      const existing = await store.getVoiceCallById(callId);
      if (!existing) {
        return json({ error: 'Voice call not found.' }, 404);
      }
      const claims = await getActiveSession(req, store);
      const authz = await authorizeVoiceCallParticipant(
        req,
        store,
        claims,
        existing.householdId,
      );
      if (!authz.ok) return authz.response;

      const body = await parseJsonBody(req);
      const candidates = parseRtcIceCandidates(body.candidates);
      if (candidates.length === 0) {
        return json({ call: existing, added: 0 });
      }
      const updated = await store.appendVoiceCallIceCandidates(
        callId,
        authz.side,
        candidates,
      );
      return json({ call: updated ?? existing, added: candidates.length });
    }

    if (
      method === 'POST' &&
      path.startsWith('/calls/') &&
      path.endsWith('/end')
    ) {
      const callId = path.slice('/calls/'.length, -'/end'.length).trim();
      if (!UUID_REGEX.test(callId)) {
        return json({ error: 'Invalid voice call ID.' }, 400);
      }
      const existing = await store.getVoiceCallById(callId);
      if (!existing) {
        return json({ error: 'Voice call not found.' }, 404);
      }
      const claims = await getActiveSession(req, store);
      const authz = await authorizeVoiceCallParticipant(
        req,
        store,
        claims,
        existing.householdId,
      );
      if (!authz.ok) return authz.response;

      const body = await parseJsonBody(req);
      const rawReason =
        typeof body.reason === 'string' ? body.reason.trim().toLowerCase() : '';
      const reason: 'ended' | 'declined' | 'missed' =
        rawReason === 'declined' || rawReason === 'missed'
          ? rawReason
          : 'ended';
      const ended = await store.endVoiceCall(callId, reason);
      return json({ call: ended ?? existing });
    }

    // Manila LGU / Barangay Go-Bag Replenishment & Kit Assistance Requests
    if (method === 'GET' && path === '/kit-assistance') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      if (!claims.householdId) return json({ requests: [] });

      const requests = await store.getKitAssistanceRequestsForHousehold(
        claims.householdId,
        20,
      );
      return json({ requests });
    }

    if (method === 'POST' && path === '/kit-assistance') {
      const claims = await getActiveSession(req, store);
      if (!claims) return json({ error: 'Unauthorized' }, 401);
      if (!claims.householdId) {
        return json({ error: 'Household session is required.' }, 400);
      }

      const limited = await checkRateLimitOrReject(
        store,
        `kit_assist:${claims.sub}`,
        6,
        60 * 60 * 1000,
      );
      if (limited) return limited;

      const body = await parseJsonBody(req);
      const district =
        typeof body.district === 'string' && body.district.trim()
          ? body.district.trim().slice(0, 80)
          : 'City of Manila';
      const barangay =
        typeof body.barangay === 'string' ? body.barangay.trim().slice(0, 120) : '';
      if (barangay.length < 2) {
        return json(
          { error: 'Please enter your Manila Barangay / address.' },
          400,
        );
      }
      const contactPhone =
        typeof body.contactPhone === 'string'
          ? body.contactPhone.trim().slice(0, 40)
          : '';
      if (contactPhone.length > 0 && !isValidCheckinContactPhone(contactPhone)) {
        return json(
          { error: 'Provide a valid 11-digit PH mobile number (e.g. 09171234567).' },
          400,
        );
      }
      const rawItems = Array.isArray(body.requestedItems)
        ? body.requestedItems
        : [];
      const requestedItems = rawItems
        .map((x) => (typeof x === 'string' ? x.trim().slice(0, 100) : ''))
        .filter((x) => x.length > 0)
        .slice(0, 25);
      if (requestedItems.length === 0) {
        return json(
          { error: 'Select at least one Go-Bag item needed for assistance.' },
          400,
        );
      }
      const rawTier =
        typeof body.budgetTier === 'string'
          ? body.budgetTier.trim().toLowerCase()
          : 'budget';
      const budgetTier =
        rawTier === 'standard' || rawTier === 'comprehensive'
          ? rawTier
          : 'budget';
      const notes =
        typeof body.notes === 'string' ? body.notes.trim().slice(0, 500) : '';

      const requesterName = claims.fullName || 'Household Member';
      const record = await store.createKitAssistanceRequest({
        householdId: claims.householdId,
        userId: claims.sub,
        requesterName,
        contactPhone,
        district,
        barangay,
        budgetTier,
        requestedItems,
        notes,
      });

      // Notify subscribed DRRM Admins via Web Push (non-fatal)
      try {
        const subs = await store.getHouseholdAndAdminPushSubscriptions(
          claims.householdId,
          claims.sub,
        );
        if (subs.length > 0) {
          const sender = opts?.sendWebPush ?? sendWebPushNotification;
          await dispatchWebPushBatches(
            subs,
            {
              title: `BARANGAY KIT REQUEST: ${barangay} (${district})`,
              body: `${requesterName} requested ${requestedItems.slice(0, 3).join(', ')}${requestedItems.length > 3 ? ` +${requestedItems.length - 3} more` : ''}`,
              severity: 'info',
              tag: `kit-assist-${record.id}`,
              url: './',
            },
            store,
            sender,
            { urgency: 'normal', ttlSeconds: 3600, deadlineMs: 3000 },
          );
        }
      } catch {
        // Non-fatal
      }

      return json({ request: record }, 201);
    }

    if (method === 'PATCH' && path.startsWith('/admin/kit-assistance/')) {
      const claims = await getActiveSession(req, store);
      const denied = await authorizeAdminOrReject(
        req,
        store,
        claims,
        'Admin authorization required to update LGU kit assistance requests.',
      );
      if (denied) return denied;

      const reqId = decodeURIComponent(
        path.slice('/admin/kit-assistance/'.length),
      ).trim();
      if (!UUID_REGEX.test(reqId)) {
        return json({ error: 'Invalid kit assistance request ID.' }, 400);
      }

      const body = await parseJsonBody(req);
      const rawStatus =
        typeof body.status === 'string' ? body.status.trim().toLowerCase() : '';
      const validStatuses: KitAssistanceStatus[] = [
        'pending',
        'approved',
        'ready_for_pickup',
        'fulfilled',
        'declined',
      ];
      if (!validStatuses.includes(rawStatus as KitAssistanceStatus)) {
        return json(
          {
            error:
              'status must be pending, approved, ready_for_pickup, fulfilled, or declined.',
          },
          400,
        );
      }
      const status = rawStatus as KitAssistanceStatus;
      const lguReply =
        typeof body.lguReply === 'string'
          ? body.lguReply.trim().slice(0, 500)
          : '';
      const handledBy = claims?.fullName || 'Manila DRRMO Admin';

      const updated = await store.updateKitAssistanceRequest(reqId, {
        status,
        lguReply,
        handledBy,
      });
      if (!updated) {
        return json({ error: 'Kit assistance request not found.' }, 404);
      }

      await logAdminAction(
        store,
        claims,
        'UPDATE_KIT_ASSISTANCE',
        'kit_assistance',
        reqId,
        `Marked ${updated.barangay} (${updated.district}) kit request as ${status}${lguReply ? ` — "${lguReply.slice(0, 120)}"` : ''}`,
      );

      // Push status update back to the requesting household (non-fatal)
      let pushSent = 0;
      try {
        const hhSubs = await store.getHouseholdPushSubscriptions(
          updated.householdId,
        );
        if (hhSubs.length > 0) {
          const sender = opts?.sendWebPush ?? sendWebPushNotification;
          const label =
            status === 'ready_for_pickup'
              ? 'READY FOR PICKUP'
              : status.toUpperCase();
          const result = await dispatchWebPushBatches(
            hhSubs,
            {
              title: `MANILA DRRMO KIT REQUEST: ${label}`,
              body:
                lguReply ||
                `Your Barangay Go-Bag assistance request (${updated.barangay}) is now ${label}.`,
              severity: 'info',
              tag: `kit-assist-reply-${updated.id}`,
              url: './',
            },
            store,
            sender,
            { urgency: 'normal', ttlSeconds: 3600, deadlineMs: 3000 },
          );
          pushSent = result.sent;
        }
      } catch {
        // Non-fatal
      }

      return json({ request: updated, pushSent });
    }

    // Free Real-Product Barcode Lookup (Open Food Facts / Open Beauty Facts / Open Products Facts)
    if (method === 'GET' && path.startsWith('/barcode/')) {
      const code = decodeURIComponent(path.slice('/barcode/'.length)).trim();
      if (!/^\d{6,14}$/.test(code)) {
        return json(
          { error: 'Barcode must be 6 to 14 numeric digits.' },
          400,
        );
      }
      const ip = getClientIp(req);
      const limited = await checkRateLimitOrReject(
        store,
        `barcode:${ip}`,
        80,
        5 * 60 * 1000,
      );
      if (limited) return limited;

      const product = await lookupProductBarcode(code);
      if (!product) {
        return json({ found: false, barcode: code });
      }
      return json(product, 200, { 'cache-control': 'public, max-age=86400' });
    }

    return json({ error: `Route not found: ${method} ${path}` }, 404);
  } catch (err) {
    if (err instanceof PayloadTooLargeError) {
      return json(
        { error: 'Request payload exceeds the 128 KB safety limit.' },
        413,
      );
    }
    console.error('[LifeCheckpoint API Error]', err);
    return json(
      { error: 'Temporary server error. Please try again shortly.' },
      500,
    );
  }
}

function clampLikert(val: unknown): number | null {
  if (typeof val !== 'number' || !Number.isFinite(val)) return null;
  const rounded = Math.round(val);
  if (rounded < 1 || rounded > 5) return null;
  return rounded;
}

function classifyBarcodeProduct(
  fullText: string,
  source: string,
): {
  matchedItemId: string | null;
  category: number;
  unit: string;
  shelfLifeDays: number;
} {
  const lower = fullText.toLowerCase();
  if (
    /\b(water|mineral|distilled|purified|drinking water|wilkins|nature'?s spring|absolute|summit|le minerale|tubig|waters)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'water_bottles',
      category: 0,
      unit: 'gallons',
      shelfLifeDays: 365,
    };
  }
  if (
    /\b(tuna|sardine|sardinas|corned beef|meat ?loaf|luncheon|mackerel|pork and beans|canned|tinned|century tuna|555|mega|ligo|argentina|san marino|cdo|purefoods|vienna sausage)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'canned_goods',
      category: 0,
      unit: 'cans',
      shelfLifeDays: 540,
    };
  }
  if (
    /\b(biscuit|cracker|skyflakes|fita|rebisco|hansel|magic flakes|oats|granola|energy bar|peanut|nuts|cookie|noodle|pancit canton|lucky me|ramen|wafer|bread|snack)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'energy_biscuits',
      category: 0,
      unit: 'packs',
      shelfLifeDays: 180,
    };
  }
  if (
    /\b(paracetamol|biogesic|tempra|ibuprofen|advil|alaxan|neozep|bioflu|medicol|loperamide|diatabs|hydrite|ors|rehydration|vitamin|tablet|capsule|medicine|syrup)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'paracetamol',
      category: 1,
      unit: 'tablets',
      shelfLifeDays: 365,
    };
  }
  if (
    /\b(alcohol|betadine|povidone|antiseptic|peroxide|sanitizer|band-?aid|bandage|gauze|cotton|green cross|casino|wound|first aid)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'antiseptic_solution',
      category: 1,
      unit: 'bottle',
      shelfLifeDays: 730,
    };
  }
  if (
    /\b(diaper|pampers|huggies|eq dry|infant|formula|lactum|bonna|cerelac|baby milk)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'rec_infant_kit',
      category: 6,
      unit: 'packs',
      shelfLifeDays: 365,
    };
  }
  if (/\b(dog food|cat food|pedigree|whiskas|aozi|pet food)\b/.test(lower)) {
    return {
      matchedItemId: 'rec_pet_kit',
      category: 6,
      unit: 'packs',
      shelfLifeDays: 365,
    };
  }
  if (
    /\b(battery|batteries|alkaline|energizer|eveready|duracell|flashlight|torch|lantern)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'spare_batteries',
      category: 2,
      unit: 'packs',
      shelfLifeDays: 1095,
    };
  }
  if (
    source === 'openbeautyfacts' ||
    /\b(soap|safeguard|bioderm|dove|wipes|sanicare|tissue|toothpaste|colgate|toothbrush|shampoo|deodorant|napkin|sanitary|modess|whisper|hygiene|cleanser|lotion|body wash)\b/.test(
      lower,
    )
  ) {
    return {
      matchedItemId: 'wet_wipes',
      category: 4,
      unit: 'packs',
      shelfLifeDays: 730,
    };
  }
  return {
    matchedItemId: null,
    category: 0,
    unit: 'pcs',
    shelfLifeDays: 365,
  };
}

async function lookupProductBarcode(
  code: string,
): Promise<Record<string, unknown> | null> {
  const sources = [
    {
      name: 'openfoodfacts',
      url: `https://world.openfoodfacts.org/api/v2/product/${code}.json?fields=product_name,product_name_en,product_name_tl,generic_name,brands,quantity,categories,categories_tags`,
    },
    {
      name: 'openbeautyfacts',
      url: `https://world.openbeautyfacts.org/api/v2/product/${code}.json?fields=product_name,product_name_en,product_name_tl,generic_name,brands,quantity,categories,categories_tags`,
    },
    {
      name: 'openproductsfacts',
      url: `https://world.openproductsfacts.org/api/v2/product/${code}.json?fields=product_name,product_name_en,product_name_tl,generic_name,brands,quantity,categories,categories_tags`,
    },
  ];

  for (const src of sources) {
    try {
      const resp = await fetch(src.url, {
        headers: {
          'user-agent': 'LifeCheckpoint/1.0 (https://lifecheckpoint.vercel.app)',
          accept: 'application/json',
        },
        signal: AbortSignal.timeout(3000),
      });
      if (!resp.ok) continue;
      const data = (await resp.json()) as {
        status?: number;
        product?: {
          product_name?: string;
          product_name_en?: string;
          product_name_tl?: string;
          generic_name?: string;
          brands?: string;
          quantity?: string;
          categories?: string;
          categories_tags?: string[];
        };
      };
      if (data.status !== 1 || !data.product) continue;
      const p = data.product;
      const rawName = (
        p.product_name_en ||
        p.product_name ||
        p.product_name_tl ||
        p.generic_name ||
        ''
      ).trim();
      const rawBrand = (p.brands || '').split(',')[0].trim();
      const rawQty = (p.quantity || '').trim();
      if (!rawName && !rawBrand) continue;

      let displayName = rawName || rawBrand;
      if (
        rawBrand &&
        rawName &&
        !rawName.toLowerCase().includes(rawBrand.toLowerCase())
      ) {
        displayName = `${rawBrand} ${rawName}`;
      }
      if (
        rawQty &&
        !displayName.toLowerCase().includes(rawQty.toLowerCase())
      ) {
        displayName = `${displayName} (${rawQty})`;
      }
      displayName = displayName.slice(0, 120);

      const classifyText = [
        displayName,
        p.categories || '',
        ...(Array.isArray(p.categories_tags) ? p.categories_tags : []),
      ].join(' ');
      const classified = classifyBarcodeProduct(classifyText, src.name);

      return {
        found: true,
        barcode: code,
        name: displayName,
        brand: rawBrand.slice(0, 60),
        matchedItemId: classified.matchedItemId,
        category: classified.category,
        unit: classified.unit,
        shelfLifeDays: classified.shelfLifeDays,
        source: src.name,
      };
    } catch {
      // Try next open catalog source gracefully
    }
  }

  // 4th free fallback: UPCitemdb public lookup (great for non-food: batteries, meds, toiletries, hardware)
  try {
    const upcResp = await fetch(
      `https://api.upcitemdb.com/prod/trial/lookup?upc=${encodeURIComponent(code)}`,
      {
        headers: {
          'user-agent': 'LifeCheckpoint/1.0 (https://lifecheckpoint.vercel.app)',
          accept: 'application/json',
        },
        signal: AbortSignal.timeout(3200),
      },
    );
    if (upcResp.ok) {
      const upcData = (await upcResp.json()) as {
        code?: string;
        items?: Array<{
          title?: string;
          brand?: string;
          category?: string;
          size?: string;
        }>;
      };
      const first =
        Array.isArray(upcData.items) && upcData.items.length > 0
          ? upcData.items[0]
          : null;
      if (first) {
        const rawTitle = (first.title || '').trim();
        const rawBrand = (first.brand || '').trim();
        const rawSize = (first.size || '').trim();
        if (rawTitle || rawBrand) {
          let displayName = rawTitle || rawBrand;
          if (
            rawBrand &&
            rawTitle &&
            !rawTitle.toLowerCase().includes(rawBrand.toLowerCase())
          ) {
            displayName = `${rawBrand} ${rawTitle}`;
          }
          if (
            rawSize &&
            !displayName.toLowerCase().includes(rawSize.toLowerCase())
          ) {
            displayName = `${displayName} (${rawSize})`;
          }
          displayName = displayName.slice(0, 120);
          const classifyText = `${displayName} ${first.category || ''}`;
          const classified = classifyBarcodeProduct(classifyText, 'upcitemdb');
          return {
            found: true,
            barcode: code,
            name: displayName,
            brand: rawBrand.slice(0, 60),
            matchedItemId: classified.matchedItemId,
            category: classified.category,
            unit: classified.unit,
            shelfLifeDays: classified.shelfLifeDays,
            source: 'upcitemdb',
          };
        }
      }
    }
  } catch {
    // Non-fatal fallback
  }

  return null;
}

async function fetchUpstreamTelemetry(
  lat: number,
  lng: number,
): Promise<Record<string, unknown> | null> {
  let weather: Record<string, unknown> | null = null;
  let earthquakes: Array<Record<string, unknown>> = [];

  try {
    const wUrl = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lng}&current=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,wind_speed_10m,weather_code&hourly=precipitation_probability,precipitation&forecast_hours=6&timezone=Asia%2FManila`;
    const resp = await fetch(wUrl, { signal: AbortSignal.timeout(6000) });
    if (resp.ok) {
      const data = (await resp.json()) as {
        current?: Record<string, unknown>;
        hourly?: {
          precipitation_probability?: number[];
          precipitation?: number[];
        };
      };
      const cur = data.current;
      if (cur) {
        const code = Number(cur.weather_code ?? 0);
        const tempC = Number(cur.temperature_2m ?? 29);
        const probs = Array.isArray(data.hourly?.precipitation_probability)
          ? data.hourly!.precipitation_probability!.map((n) => Number(n ?? 0))
          : [];
        const rainVals = Array.isArray(data.hourly?.precipitation)
          ? data.hourly!.precipitation!.map((n) => Number(n ?? 0))
          : [];
        const maxRainChance = probs.length > 0 ? Math.max(...probs) : 0;
        const rainSum6h = rainVals.reduce((acc, v) => acc + v, 0);
        weather = {
          temperatureC: tempC,
          apparentTemperatureC: Number(cur.apparent_temperature ?? tempC),
          humidityPct: Math.round(Number(cur.relative_humidity_2m ?? 70)),
          windSpeedKmh: Number(cur.wind_speed_10m ?? 10),
          precipitationMm: Number(cur.precipitation ?? 0),
          rainChance6hPct: Math.round(maxRainChance),
          rainExpected6hMm: Number(rainSum6h.toFixed(1)),
          weatherCode: code,
          conditionText: decodeWmoWeather(code),
        };
      }
    }
  } catch {
    // Graceful upstream weather fallback
  }

  try {
    // Prioritize Luzon / City of Manila bounding box first; fall back to full PH if empty
    const luzonUrl =
      'https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson&minlatitude=11.5&maxlatitude=18.8&minlongitude=118.5&maxlongitude=124.5&limit=6&orderby=time';
    const phUrl =
      'https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson&minlatitude=4.5&maxlatitude=21.5&minlongitude=116.0&maxlongitude=127.0&limit=5&orderby=time';

    const fetchQuakes = async (url: string) => {
      const resp = await fetch(url, { signal: AbortSignal.timeout(6000) });
      if (!resp.ok) return [];
      const data = (await resp.json()) as {
        features?: Array<{
          id?: string;
          properties?: Record<string, unknown>;
          geometry?: { coordinates?: number[] };
        }>;
      };
      return (data.features ?? []).map((f) => {
        const props = f.properties ?? {};
        const coords = f.geometry?.coordinates ?? [120.9882, 14.5822, 10];
        const ms = Number(props.time ?? Date.now());
        return {
          id: String(f.id ?? ''),
          magnitude: Number(props.mag ?? 0),
          place: String(props.place ?? 'Philippines'),
          time: new Date(ms).toISOString(),
          depthKm: Number(coords[2] ?? 10),
          longitude: typeof coords[0] === 'number' ? coords[0] : null,
          latitude: typeof coords[1] === 'number' ? coords[1] : null,
        };
      });
    };

    earthquakes = await fetchQuakes(luzonUrl);
    if (earthquakes.length === 0) {
      earthquakes = await fetchQuakes(phUrl);
    }
  } catch {
    // Graceful upstream seismic fallback
  }

  if (!weather && earthquakes.length === 0) return null;
  return { weather, earthquakes, latitude: lat, longitude: lng };
}
