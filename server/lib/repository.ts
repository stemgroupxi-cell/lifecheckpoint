import { randomUUID } from 'node:crypto';
import { ensureSchema } from './db.js';
import { getEnv } from './env.js';
import type {
  AdminAuditLogRecord,
  AdminCheckinItem,
  AdminHouseholdSummary,
  AdminOverviewData,
  AdvisorySeverity,
  DrrmAdvisoryRecord,
  EvacuationCenterRecord,
  FloodCorridorRecord,
  FloodCorridorStatus,
  HouseholdMemberInfo,
  HouseholdProfileData,
  HouseholdRecord,
  IsoEvaluationInput,
  IsoEvaluationRecord,
  KitAssistanceRequestRecord,
  KitAssistanceStatus,
  KitItemRecord,
  PushSubscriptionRecord,
  RateLimitResult,
  RespondentRole,
  RtcIceCandidateData,
  RtcSessionDescriptionData,
  SafetyCheckinRecord,
  SyncBundle,
  TelemetryCacheRecord,
  UserRecord,
  UserRole,
  VapidKeyPair,
  VoiceCallRecord,
  VoiceCallStatus,
} from './types.js';
import { generateVapidKeyPair } from './webpush.js';

export const DEFAULT_HOUSEHOLD_PROFILE: HouseholdProfileData = {
  adults: 2,
  children: 0,
  infants: 0,
  seniors: 0,
  pets: 0,
  isFloodProne: true,
  isEarthquakeZone: true,
  hasChronicMedicalNeeds: false,
};

export interface DataStore {
  ping(): Promise<boolean>;
  getUserByEmail(email: string): Promise<UserRecord | null>;
  getUserById(id: string): Promise<UserRecord | null>;
  createUser(input: {
    email: string;
    passwordHash: string;
    fullName: string;
    phoneNumber?: string;
    role: UserRole;
    householdId: string;
  }): Promise<UserRecord>;
  updateUserPhone(userId: string, phoneNumber: string): Promise<UserRecord | null>;
  updateUserHousehold(userId: string, householdId: string): Promise<void>;
  updateUserPassword(userId: string, passwordHash: string): Promise<number>;
  setPasswordResetCode(
    email: string,
    codeHash: string,
    expiresAtIso: string,
  ): Promise<{ id: string; email: string; fullName: string; role: UserRole } | null>;
  incrementPasswordResetAttempts(
    userId: string,
    maxAttempts: number,
  ): Promise<{ attempts: number; locked: boolean }>;
  deleteUserAccount(
    userId: string,
  ): Promise<{ deleted: boolean; householdDeleted: boolean }>;

  createHousehold(name: string, inviteCode: string): Promise<HouseholdRecord>;
  deleteHouseholdIfEmpty(householdId: string): Promise<boolean>;
  getHouseholdById(id: string): Promise<HouseholdRecord | null>;
  getHouseholdByInviteCode(code: string): Promise<HouseholdRecord | null>;
  getHouseholdMembers(householdId: string): Promise<HouseholdMemberInfo[]>;
  regenerateHouseholdInviteCode(
    householdId: string,
    newCode: string,
  ): Promise<HouseholdRecord | null>;

  getSyncBundle(householdId: string): Promise<SyncBundle | null>;
  upsertKitBatch(
    householdId: string,
    input: {
      items?: KitItemRecord[];
      profile?: HouseholdProfileData;
      expiryAlertDays?: number;
    },
  ): Promise<KitItemRecord[]>;
  markKitItemDeleted(
    householdId: string,
    itemId: string,
    deletedAtIso: string,
  ): Promise<void>;

  updateEmergencyPlan(
    householdId: string,
    plan: Record<string, unknown>,
  ): Promise<Record<string, unknown>>;

  addCheckin(input: {
    householdId: string;
    userId: string | null;
    authorName: string;
    status: string;
    note: string;
    contactPhone?: string;
    latitude: number | null;
    longitude: number | null;
  }): Promise<SafetyCheckinRecord>;
  getCheckins(householdId: string, limit?: number): Promise<SafetyCheckinRecord[]>;
  acknowledgeCheckin(
    id: string,
    acknowledgedBy: string,
    acknowledged?: boolean,
    dispatchReply?: string,
  ): Promise<SafetyCheckinRecord | null>;
  resolveHouseholdActiveSos(
    householdId: string,
    resolvedBy: string,
  ): Promise<number>;

  getShelters(householdId?: string | null): Promise<EvacuationCenterRecord[]>;
  addShelter(
    householdId: string | null,
    shelter: EvacuationCenterRecord,
  ): Promise<EvacuationCenterRecord | null>;
  updateShelterStatus(
    id: string,
    patch: {
      isOpen?: boolean;
      capacityPeople?: number;
      currentOccupancy?: number;
      name?: string;
      address?: string;
      city?: string;
      latitude?: number;
      longitude?: number;
      contactPerson?: string;
      contactNumber?: string;
      facilities?: string;
    },
  ): Promise<EvacuationCenterRecord | null>;
  deleteShelter(id: string): Promise<boolean>;
  deleteHouseholdShelter(householdId: string, id: string): Promise<boolean>;

  getAdvisories(activeOnly?: boolean): Promise<DrrmAdvisoryRecord[]>;
  createAdvisory(input: {
    title: string;
    message: string;
    severity: AdvisorySeverity;
    area: string;
    authorName: string;
  }): Promise<DrrmAdvisoryRecord>;
  updateAdvisory(
    id: string,
    patch: {
      isActive?: boolean;
      title?: string;
      message?: string;
      severity?: AdvisorySeverity;
      area?: string;
    },
  ): Promise<DrrmAdvisoryRecord | null>;
  deleteAdvisory(id: string): Promise<boolean>;

  getTelemetryCache(cacheKey: string): Promise<TelemetryCacheRecord | null>;
  setTelemetryCache(
    cacheKey: string,
    latitude: number,
    longitude: number,
    payload: Record<string, unknown>,
  ): Promise<void>;

  createEvaluation(input: IsoEvaluationInput): Promise<IsoEvaluationRecord>;
  getEvaluations(): Promise<IsoEvaluationRecord[]>;
  getAdminOverview(): Promise<AdminOverviewData>;

  getOrCreateVapidKeys(): Promise<VapidKeyPair>;
  upsertPushSubscription(sub: {
    endpoint: string;
    p256dh: string;
    auth: string;
    userId: string | null;
  }): Promise<PushSubscriptionRecord>;
  deletePushSubscription(endpoint: string): Promise<boolean>;
  getPushSubscriptions(limit?: number, offset?: number): Promise<PushSubscriptionRecord[]>;
  getHouseholdAndAdminPushSubscriptions(
    householdId: string,
    excludeUserId: string | null,
  ): Promise<PushSubscriptionRecord[]>;
  getHouseholdPushSubscriptions(
    householdId: string,
  ): Promise<PushSubscriptionRecord[]>;

  getFloodCorridors(): Promise<FloodCorridorRecord[]>;
  updateFloodCorridor(
    id: string,
    patch: {
      status?: FloodCorridorStatus;
      notes?: string;
      updatedBy?: string;
    },
  ): Promise<FloodCorridorRecord | null>;

  checkRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult>;
  peekRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult>;

  recordAdminAudit(input: {
    actorName: string;
    actorEmail: string;
    action: string;
    targetType: string;
    targetId: string;
    summary: string;
  }): Promise<AdminAuditLogRecord>;
  getAdminAuditLogs(limit?: number): Promise<AdminAuditLogRecord[]>;

  createVoiceCall(input: {
    householdId: string;
    callerName: string;
    callerRole: UserRole;
    callerUserId: string | null;
    offer: RtcSessionDescriptionData;
  }): Promise<VoiceCallRecord>;
  getVoiceCallById(id: string): Promise<VoiceCallRecord | null>;
  getIncomingVoiceCallForHousehold(
    householdId: string,
    maxAgeSeconds?: number,
  ): Promise<VoiceCallRecord | null>;
  answerVoiceCall(
    id: string,
    answer: RtcSessionDescriptionData,
    answeredBy: string,
  ): Promise<VoiceCallRecord | null>;
  appendVoiceCallIceCandidates(
    id: string,
    side: 'caller' | 'callee',
    candidates: RtcIceCandidateData[],
  ): Promise<VoiceCallRecord | null>;
  endVoiceCall(
    id: string,
    reason: Extract<VoiceCallStatus, 'ended' | 'declined' | 'missed'>,
  ): Promise<VoiceCallRecord | null>;

  createKitAssistanceRequest(input: {
    householdId: string;
    userId: string | null;
    requesterName: string;
    contactPhone: string;
    district: string;
    barangay: string;
    budgetTier: string;
    requestedItems: string[];
    notes: string;
  }): Promise<KitAssistanceRequestRecord>;
  getKitAssistanceRequestsForHousehold(
    householdId: string,
    limit?: number,
  ): Promise<KitAssistanceRequestRecord[]>;
  updateKitAssistanceRequest(
    id: string,
    patch: {
      status: KitAssistanceStatus;
      lguReply: string;
      handledBy: string;
    },
  ): Promise<KitAssistanceRequestRecord | null>;
}

function toIso(val: unknown): string {
  if (val instanceof Date) return val.toISOString();
  if (typeof val === 'string' && val.length > 0) return val;
  return new Date().toISOString();
}

function parseJsonObject<T>(val: unknown, fallback: T): T {
  if (val && typeof val === 'object') return val as T;
  if (typeof val === 'string' && val.trim().length > 0) {
    try {
      return JSON.parse(val) as T;
    } catch {
      return fallback;
    }
  }
  return fallback;
}

function parseJsonArray<T>(val: unknown): T[] {
  if (Array.isArray(val)) return val as T[];
  if (typeof val === 'string' && val.trim().length > 0) {
    try {
      const parsed = JSON.parse(val);
      return Array.isArray(parsed) ? (parsed as T[]) : [];
    } catch {
      return [];
    }
  }
  return [];
}

function mapHouseholdRow(row: Record<string, unknown>): HouseholdRecord {
  return {
    id: String(row.id),
    name: String(row.name ?? 'My Household'),
    inviteCode: String(row.invite_code),
    profile: parseJsonObject<HouseholdProfileData>(
      row.profile_json,
      DEFAULT_HOUSEHOLD_PROFILE,
    ),
    expiryAlertDays: Number(row.expiry_alert_days ?? 30),
    plan: parseJsonObject<Record<string, unknown>>(row.plan_json, {}),
    createdAt: toIso(row.created_at),
    updatedAt: toIso(row.updated_at),
  };
}

function mapUserRow(row: Record<string, unknown>): UserRecord {
  return {
    id: String(row.id),
    email: String(row.email),
    passwordHash: String(row.password_hash),
    fullName: String(row.full_name),
    phoneNumber: String(row.phone_number ?? '').trim(),
    role: row.role === 'admin' ? 'admin' : 'household',
    householdId: String(row.household_id ?? ''),
    passwordResetCodeHash: row.password_reset_code_hash
      ? String(row.password_reset_code_hash)
      : null,
    passwordResetExpiresAt: row.password_reset_expires_at
      ? toIso(row.password_reset_expires_at)
      : null,
    passwordResetAttempts: Number(row.password_reset_attempts ?? 0),
    passwordResetSentAt: row.password_reset_sent_at
      ? toIso(row.password_reset_sent_at)
      : null,
    tokenVersion: Number(row.token_version ?? 1),
    createdAt: toIso(row.created_at),
  };
}

function mapKitRow(row: Record<string, unknown>): KitItemRecord {
  return {
    id: String(row.id),
    name: String(row.name),
    category: Number(row.category_index ?? 0),
    quantity: Number(row.quantity ?? 0),
    targetQuantity: Number(row.target_quantity ?? 1),
    unit: String(row.unit ?? 'pcs'),
    expirationDate: row.expiration_date ? toIso(row.expiration_date) : null,
    isPacked: Boolean(row.is_packed),
    notes: String(row.notes ?? ''),
    lastUpdated: toIso(row.last_updated),
    deleted: Boolean(row.deleted ?? false),
  };
}

function mapCheckinRow(row: Record<string, unknown>): SafetyCheckinRecord {
  return {
    id: String(row.id),
    householdId: String(row.household_id),
    userId: row.user_id ? String(row.user_id) : null,
    authorName: String(row.author_name ?? 'Household Member'),
    status: String(row.status),
    note: String(row.note ?? ''),
    contactPhone: String(row.contact_phone ?? '').trim(),
    latitude: row.latitude != null ? Number(row.latitude) : null,
    longitude: row.longitude != null ? Number(row.longitude) : null,
    timestamp: toIso(row.created_at),
    acknowledgedAt: row.acknowledged_at ? toIso(row.acknowledged_at) : null,
    acknowledgedBy: row.acknowledged_by ? String(row.acknowledged_by) : null,
    dispatchReply: String(row.dispatch_reply ?? '').trim(),
    dispatchRepliedAt: row.dispatch_replied_at ? toIso(row.dispatch_replied_at) : null,
    dispatchRepliedBy: row.dispatch_replied_by ? String(row.dispatch_replied_by) : null,
  };
}

function mapAdvisoryRow(row: Record<string, unknown>): DrrmAdvisoryRecord {
  const sev = String(row.severity ?? 'warning').toLowerCase();
  return {
    id: String(row.id),
    title: String(row.title ?? ''),
    message: String(row.message ?? ''),
    severity: sev === 'critical' || sev === 'info' ? sev : 'warning',
    area: String(row.area ?? 'City of Manila'),
    authorName: String(row.author_name ?? 'DRRM Admin'),
    isActive: Boolean(row.is_active ?? true),
    createdAt: toIso(row.created_at),
    updatedAt: toIso(row.updated_at),
  };
}

function mapShelterRow(row: Record<string, unknown>): EvacuationCenterRecord {
  return {
    id: String(row.id),
    name: String(row.name),
    address: String(row.address),
    city: String(row.city),
    latitude: Number(row.latitude),
    longitude: Number(row.longitude),
    contactPerson: String(row.contact_person),
    contactNumber: String(row.contact_number),
    capacityPeople: Number(row.capacity_people ?? 500),
    currentOccupancy: Math.max(0, Number(row.current_occupancy ?? 0)),
    isOpen: Boolean(row.is_open ?? true),
    facilities: String(row.facilities ?? ''),
    isOfficial: Boolean(row.is_official ?? false),
    createdByHouseholdId: row.created_by_household_id
      ? String(row.created_by_household_id)
      : null,
    updatedAt: toIso(row.updated_at),
  };
}

function mapFloodCorridorRow(row: Record<string, unknown>): FloodCorridorRecord {
  const rawStatus = String(row.status ?? 'passable').toLowerCase();
  const status: FloodCorridorStatus =
    rawStatus === 'gutter_deep' ||
    rawStatus === 'knee_deep' ||
    rawStatus === 'impassable'
      ? rawStatus
      : 'passable';
  return {
    id: String(row.id),
    corridor: String(row.corridor ?? ''),
    district: String(row.district ?? ''),
    nearestShelter: String(row.nearest_shelter ?? ''),
    status,
    notes: String(row.notes ?? ''),
    updatedBy: String(row.updated_by ?? 'Manila DRRMO'),
    updatedAt: toIso(row.updated_at),
  };
}

function normalizeRespondentRole(raw: unknown): RespondentRole {
  const val = String(raw ?? 'resident').trim().toLowerCase();
  if (val === 'drrm' || val === 'it_expert' || val === 'other') return val;
  return 'resident';
}

function mapEvaluationRow(row: Record<string, unknown>): IsoEvaluationRecord {
  return {
    id: String(row.id),
    householdId: row.household_id ? String(row.household_id) : null,
    respondentLabel: String(row.respondent_label ?? 'Anonymous Household'),
    respondentRole: normalizeRespondentRole(row.respondent_role),
    platform: String(row.platform ?? 'web'),
    functionalityScore: Number(row.functionality_score),
    usabilityScore: Number(row.usability_score),
    reliabilityScore: Number(row.reliability_score),
    effectivenessScore: Number(row.effectiveness_score),
    readinessPercentage: Number(row.readiness_percentage ?? 0),
    rawCompletionPercentage: Number(row.raw_completion_percentage ?? 0),
    comments: String(row.comments ?? ''),
    createdAt: toIso(row.created_at),
  };
}

function mapAuditLogRow(row: Record<string, unknown>): AdminAuditLogRecord {
  return {
    id: String(row.id),
    actorName: String(row.actor_name ?? 'DRRM Admin'),
    actorEmail: String(row.actor_email ?? ''),
    action: String(row.action ?? ''),
    targetType: String(row.target_type ?? ''),
    targetId: String(row.target_id ?? ''),
    summary: String(row.summary ?? ''),
    createdAt: toIso(row.created_at),
  };
}

function normalizeKitAssistanceStatus(raw: unknown): KitAssistanceStatus {
  const val = String(raw ?? 'pending').trim().toLowerCase();
  if (
    val === 'approved' ||
    val === 'ready_for_pickup' ||
    val === 'fulfilled' ||
    val === 'declined'
  ) {
    return val;
  }
  return 'pending';
}

function mapKitAssistanceRow(
  row: Record<string, unknown>,
): KitAssistanceRequestRecord {
  const items = parseJsonArray<unknown>(row.requested_items)
    .map((x) => String(x ?? '').trim())
    .filter((x) => x.length > 0)
    .slice(0, 25);
  return {
    id: String(row.id),
    householdId: String(row.household_id),
    householdName: row.household_name ? String(row.household_name) : undefined,
    userId: row.user_id ? String(row.user_id) : null,
    requesterName: String(row.requester_name ?? 'Household Member'),
    contactPhone: String(row.contact_phone ?? ''),
    district: String(row.district ?? 'City of Manila'),
    barangay: String(row.barangay ?? ''),
    budgetTier: String(row.budget_tier ?? 'budget'),
    requestedItems: items,
    notes: String(row.notes ?? ''),
    status: normalizeKitAssistanceStatus(row.status),
    lguReply: String(row.lgu_reply ?? ''),
    handledBy: row.handled_by ? String(row.handled_by) : null,
    createdAt: toIso(row.created_at),
    updatedAt: toIso(row.updated_at),
  };
}

function normalizeVoiceCallStatus(raw: unknown): VoiceCallStatus {
  const val = String(raw ?? 'ringing').trim().toLowerCase();
  if (
    val === 'connected' ||
    val === 'ended' ||
    val === 'declined' ||
    val === 'missed'
  ) {
    return val;
  }
  return 'ringing';
}

function mapVoiceCallRow(row: Record<string, unknown>): VoiceCallRecord {
  const offerObj = parseJsonObject<Record<string, unknown>>(row.offer_sdp, {});
  const answerRaw = row.answer_sdp
    ? parseJsonObject<Record<string, unknown>>(row.answer_sdp, {})
    : null;
  const answerSdp =
    answerRaw && typeof answerRaw.sdp === 'string' && answerRaw.sdp.length > 0
      ? ({
          type: 'answer',
          sdp: answerRaw.sdp,
        } as RtcSessionDescriptionData)
      : null;

  return {
    id: String(row.id),
    householdId: String(row.household_id),
    callerName: String(row.caller_name ?? 'Manila DRRMO'),
    callerRole: row.caller_role === 'household' ? 'household' : 'admin',
    callerUserId: row.caller_user_id ? String(row.caller_user_id) : null,
    status: normalizeVoiceCallStatus(row.status),
    offer: {
      type: 'offer',
      sdp: typeof offerObj.sdp === 'string' ? offerObj.sdp : '',
    },
    answer: answerSdp,
    callerCandidates: parseJsonArray<RtcIceCandidateData>(row.caller_candidates),
    calleeCandidates: parseJsonArray<RtcIceCandidateData>(row.callee_candidates),
    answeredBy: row.answered_by ? String(row.answered_by) : null,
    createdAt: toIso(row.created_at),
    updatedAt: toIso(row.updated_at),
    endedAt: row.ended_at ? toIso(row.ended_at) : null,
  };
}

export class PostgresStore implements DataStore {
  async ping(): Promise<boolean> {
    const sql = await ensureSchema();
    await sql`SELECT 1`;
    return true;
  }

  async getUserByEmail(email: string): Promise<UserRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM users WHERE LOWER(email) = LOWER(${email.trim()}) LIMIT 1
    `;
    return rows.length > 0 ? mapUserRow(rows[0]) : null;
  }

  async getUserById(id: string): Promise<UserRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`SELECT * FROM users WHERE id = ${id} LIMIT 1`;
    return rows.length > 0 ? mapUserRow(rows[0]) : null;
  }

  async createUser(input: {
    email: string;
    passwordHash: string;
    fullName: string;
    phoneNumber?: string;
    role: UserRole;
    householdId: string;
  }): Promise<UserRecord> {
    const sql = await ensureSchema();
    const cleanPhone = (input.phoneNumber ?? '').trim().slice(0, 40);
    const rows = await sql`
      INSERT INTO users (email, password_hash, full_name, phone_number, role, household_id)
      VALUES (
        ${input.email.trim().toLowerCase()},
        ${input.passwordHash},
        ${input.fullName.trim()},
        ${cleanPhone},
        ${input.role},
        ${input.householdId}
      )
      RETURNING *
    `;
    return mapUserRow(rows[0]);
  }

  async updateUserPhone(userId: string, phoneNumber: string): Promise<UserRecord | null> {
    const sql = await ensureSchema();
    const cleanPhone = phoneNumber.trim().slice(0, 40);
    const rows = await sql`
      UPDATE users
      SET phone_number = ${cleanPhone}
      WHERE id = ${userId}
      RETURNING *
    `;
    return rows.length > 0 ? mapUserRow(rows[0]) : null;
  }

  async updateUserHousehold(userId: string, householdId: string): Promise<void> {
    const sql = await ensureSchema();
    await sql`
      UPDATE users SET household_id = ${householdId} WHERE id = ${userId}
    `;
  }

  async updateUserPassword(userId: string, passwordHash: string): Promise<number> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE users
      SET password_hash = ${passwordHash},
          password_reset_code_hash = NULL,
          password_reset_expires_at = NULL,
          password_reset_attempts = 0,
          token_version = COALESCE(token_version, 1) + 1
      WHERE id = ${userId}
      RETURNING token_version
    `;
    return Number(rows[0]?.token_version ?? 1);
  }

  async setPasswordResetCode(
    email: string,
    codeHash: string,
    expiresAtIso: string,
  ): Promise<{ id: string; email: string; fullName: string; role: UserRole } | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE users
      SET password_reset_code_hash = ${codeHash},
          password_reset_expires_at = ${expiresAtIso},
          password_reset_attempts = 0,
          password_reset_sent_at = NOW()
      WHERE LOWER(email) = LOWER(${email.trim()})
      RETURNING id, email, full_name, role
    `;
    if (rows.length === 0) return null;
    const r = rows[0];
    return {
      id: String(r.id),
      email: String(r.email),
      fullName: String(r.full_name),
      role: r.role === 'admin' ? 'admin' : 'household',
    };
  }

  async incrementPasswordResetAttempts(
    userId: string,
    maxAttempts: number,
  ): Promise<{ attempts: number; locked: boolean }> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE users
      SET password_reset_attempts = COALESCE(password_reset_attempts, 0) + 1,
          password_reset_code_hash = CASE
            WHEN COALESCE(password_reset_attempts, 0) + 1 >= ${maxAttempts} THEN NULL
            ELSE password_reset_code_hash
          END,
          password_reset_expires_at = CASE
            WHEN COALESCE(password_reset_attempts, 0) + 1 >= ${maxAttempts} THEN NULL
            ELSE password_reset_expires_at
          END
      WHERE id = ${userId}
      RETURNING password_reset_attempts
    `;
    const attempts = Number(rows[0]?.password_reset_attempts ?? maxAttempts);
    return { attempts, locked: attempts >= maxAttempts };
  }

  async deleteUserAccount(
    userId: string,
  ): Promise<{ deleted: boolean; householdDeleted: boolean }> {
    const sql = await ensureSchema();
    const deletedUsers = await sql`
      DELETE FROM users
      WHERE id = ${userId}
      RETURNING household_id
    `;
    if (deletedUsers.length === 0) {
      return { deleted: false, householdDeleted: false };
    }

    const householdId = deletedUsers[0].household_id
      ? String(deletedUsers[0].household_id)
      : null;
    let householdDeleted = false;

    if (householdId) {
      const remaining = await sql`
        SELECT COUNT(*)::int AS cnt FROM users WHERE household_id = ${householdId}
      `;
      if (Number(remaining[0]?.cnt ?? 0) === 0) {
        await sql`
          DELETE FROM evacuation_centers
          WHERE is_official = FALSE AND created_by_household_id = ${householdId}
        `;
        await sql`DELETE FROM households WHERE id = ${householdId}`;
        householdDeleted = true;
      }
    }

    return { deleted: true, householdDeleted };
  }

  async createHousehold(name: string, inviteCode: string): Promise<HouseholdRecord> {
    const sql = await ensureSchema();
    const rows = await sql`
      INSERT INTO households (name, invite_code, profile_json, expiry_alert_days, plan_json)
      VALUES (
        ${name.trim() || 'My Household'},
        ${inviteCode.toUpperCase()},
        ${JSON.stringify(DEFAULT_HOUSEHOLD_PROFILE)}::jsonb,
        30,
        ${JSON.stringify({ householdName: name.trim() || 'My Household' })}::jsonb
      )
      RETURNING *
    `;
    return mapHouseholdRow(rows[0]);
  }

  async deleteHouseholdIfEmpty(householdId: string): Promise<boolean> {
    const sql = await ensureSchema();
    const rows = await sql`
      DELETE FROM households h
      WHERE h.id = ${householdId}
        AND NOT EXISTS (
          SELECT 1 FROM users u WHERE u.household_id = h.id
        )
      RETURNING h.id
    `;
    return rows.length > 0;
  }

  async getHouseholdById(id: string): Promise<HouseholdRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`SELECT * FROM households WHERE id = ${id} LIMIT 1`;
    return rows.length > 0 ? mapHouseholdRow(rows[0]) : null;
  }

  async getHouseholdByInviteCode(code: string): Promise<HouseholdRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM households WHERE UPPER(invite_code) = UPPER(${code.trim()}) LIMIT 1
    `;
    return rows.length > 0 ? mapHouseholdRow(rows[0]) : null;
  }

  async getHouseholdMembers(householdId: string): Promise<HouseholdMemberInfo[]> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT id, full_name, email, phone_number, role, created_at
      FROM users
      WHERE household_id = ${householdId} AND role = 'household'
      ORDER BY created_at ASC
    `;
    return rows.map((row) => ({
      id: String(row.id),
      fullName: String(row.full_name ?? 'Member'),
      email: String(row.email ?? ''),
      phoneNumber: String(row.phone_number ?? '').trim(),
      role: row.role === 'admin' ? 'admin' : 'household',
      createdAt: toIso(row.created_at),
    }));
  }

  async regenerateHouseholdInviteCode(
    householdId: string,
    newCode: string,
  ): Promise<HouseholdRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE households
      SET invite_code = ${newCode.trim().toUpperCase()}, updated_at = NOW()
      WHERE id = ${householdId}
      RETURNING *
    `;
    return rows.length > 0 ? mapHouseholdRow(rows[0]) : null;
  }

  async getSyncBundle(householdId: string): Promise<SyncBundle | null> {
    const sql = await ensureSchema();
    const householdRows = await sql`SELECT * FROM households WHERE id = ${householdId} LIMIT 1`;
    if (householdRows.length === 0) return null;
    const household = mapHouseholdRow(householdRows[0]);

    const [kitRows, checkinRows, shelterRows] = await Promise.all([
      sql`
        SELECT * FROM kit_items
        WHERE household_id = ${householdId} AND deleted = FALSE
        ORDER BY category_index ASC, name ASC
      `,
      sql`
        SELECT * FROM safety_checkins
        WHERE household_id = ${householdId}
        ORDER BY created_at DESC
        LIMIT 20
      `,
      sql`
        SELECT * FROM evacuation_centers
        WHERE is_official = TRUE OR created_by_household_id = ${householdId}
        ORDER BY is_official DESC, updated_at DESC
      `,
    ]);

    return {
      household,
      kitItems: kitRows.map(mapKitRow),
      checkins: checkinRows.map(mapCheckinRow),
      shelters: shelterRows.map(mapShelterRow),
    };
  }

  async upsertKitBatch(
    householdId: string,
    input: {
      items?: KitItemRecord[];
      profile?: HouseholdProfileData;
      expiryAlertDays?: number;
    },
  ): Promise<KitItemRecord[]> {
    const sql = await ensureSchema();

    if (input.profile !== undefined || input.expiryAlertDays !== undefined) {
      await sql`
        UPDATE households
        SET
          profile_json = COALESCE(${input.profile ? JSON.stringify(input.profile) : null}::jsonb, profile_json),
          expiry_alert_days = COALESCE(${input.expiryAlertDays ?? null}, expiry_alert_days),
          updated_at = NOW()
        WHERE id = ${householdId}
      `;
    }

    if (input.items && input.items.length > 0) {
      for (const item of input.items) {
        const expDate = item.expirationDate ? new Date(item.expirationDate) : null;
        const lastUpdated = new Date(item.lastUpdated || Date.now());
        await sql`
          INSERT INTO kit_items (
            household_id, id, name, category_index, quantity, target_quantity,
            unit, expiration_date, is_packed, notes, last_updated, deleted
          ) VALUES (
            ${householdId},
            ${item.id},
            ${item.name},
            ${item.category},
            ${Math.max(0, item.quantity)},
            ${Math.max(1, item.targetQuantity)},
            ${item.unit || 'pcs'},
            ${expDate && !Number.isNaN(expDate.getTime()) ? expDate.toISOString() : null},
            ${Boolean(item.isPacked)},
            ${item.notes || ''},
            ${Number.isNaN(lastUpdated.getTime()) ? new Date().toISOString() : lastUpdated.toISOString()},
            ${Boolean(item.deleted ?? false)}
          )
          ON CONFLICT (household_id, id) DO UPDATE SET
            name = EXCLUDED.name,
            category_index = EXCLUDED.category_index,
            quantity = EXCLUDED.quantity,
            target_quantity = EXCLUDED.target_quantity,
            unit = EXCLUDED.unit,
            expiration_date = EXCLUDED.expiration_date,
            is_packed = EXCLUDED.is_packed,
            notes = EXCLUDED.notes,
            last_updated = EXCLUDED.last_updated,
            deleted = EXCLUDED.deleted
          WHERE EXCLUDED.last_updated >= kit_items.last_updated
        `;
      }
    }

    const rows = await sql`
      SELECT * FROM kit_items
      WHERE household_id = ${householdId} AND deleted = FALSE
      ORDER BY category_index ASC, name ASC
    `;
    return rows.map(mapKitRow);
  }

  async markKitItemDeleted(
    householdId: string,
    itemId: string,
    deletedAtIso: string,
  ): Promise<void> {
    const sql = await ensureSchema();
    await sql`
      UPDATE kit_items
      SET deleted = TRUE, last_updated = ${deletedAtIso}
      WHERE household_id = ${householdId} AND id = ${itemId}
        AND last_updated <= ${deletedAtIso}
    `;
  }

  async updateEmergencyPlan(
    householdId: string,
    plan: Record<string, unknown>,
  ): Promise<Record<string, unknown>> {
    const sql = await ensureSchema();
    const householdName =
      typeof plan.householdName === 'string' && plan.householdName.trim()
        ? plan.householdName.trim()
        : undefined;

    const rows = await sql`
      UPDATE households
      SET
        plan_json = ${JSON.stringify(plan)}::jsonb,
        name = COALESCE(${householdName ?? null}, name),
        updated_at = NOW()
      WHERE id = ${householdId}
      RETURNING plan_json
    `;
    return rows.length > 0
      ? parseJsonObject<Record<string, unknown>>(rows[0].plan_json, plan)
      : plan;
  }

  async addCheckin(input: {
    householdId: string;
    userId: string | null;
    authorName: string;
    status: string;
    note: string;
    contactPhone?: string;
    latitude: number | null;
    longitude: number | null;
  }): Promise<SafetyCheckinRecord> {
    const sql = await ensureSchema();
    const cleanPhone = (input.contactPhone ?? '').trim().slice(0, 40);
    const rows = await sql`
      INSERT INTO safety_checkins (
        household_id, user_id, author_name, status, note, contact_phone, latitude, longitude
      ) VALUES (
        ${input.householdId},
        ${input.userId},
        ${input.authorName},
        ${input.status},
        ${input.note},
        ${cleanPhone},
        ${input.latitude},
        ${input.longitude}
      )
      RETURNING *
    `;
    return mapCheckinRow(rows[0]);
  }

  async getCheckins(householdId: string, limit = 20): Promise<SafetyCheckinRecord[]> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM safety_checkins
      WHERE household_id = ${householdId}
      ORDER BY created_at DESC
      LIMIT ${limit}
    `;
    return rows.map(mapCheckinRow);
  }

  async acknowledgeCheckin(
    id: string,
    acknowledgedBy: string,
    acknowledged?: boolean,
    dispatchReply?: string,
  ): Promise<SafetyCheckinRecord | null> {
    const sql = await ensureSchema();
    const cleanReply =
      typeof dispatchReply === 'string' && dispatchReply.trim().length > 0
        ? dispatchReply.trim().slice(0, 400)
        : null;
    let rows: Record<string, unknown>[];
    if (acknowledged === true && cleanReply) {
      rows = await sql`
        UPDATE safety_checkins
        SET acknowledged_at = NOW(),
            acknowledged_by = ${acknowledgedBy},
            dispatch_reply = ${cleanReply},
            dispatch_replied_at = NOW(),
            dispatch_replied_by = ${acknowledgedBy}
        WHERE id = ${id}
        RETURNING *
      `;
    } else if (acknowledged === true) {
      rows = await sql`
        UPDATE safety_checkins
        SET acknowledged_at = NOW(), acknowledged_by = ${acknowledgedBy}
        WHERE id = ${id}
        RETURNING *
      `;
    } else if (acknowledged === false && cleanReply) {
      rows = await sql`
        UPDATE safety_checkins
        SET acknowledged_at = NULL,
            acknowledged_by = NULL,
            dispatch_reply = ${cleanReply},
            dispatch_replied_at = NOW(),
            dispatch_replied_by = ${acknowledgedBy}
        WHERE id = ${id}
        RETURNING *
      `;
    } else if (acknowledged === false) {
      rows = await sql`
        UPDATE safety_checkins
        SET acknowledged_at = NULL, acknowledged_by = NULL
        WHERE id = ${id}
        RETURNING *
      `;
    } else if (cleanReply) {
      rows = await sql`
        UPDATE safety_checkins
        SET dispatch_reply = ${cleanReply},
            dispatch_replied_at = NOW(),
            dispatch_replied_by = ${acknowledgedBy}
        WHERE id = ${id}
        RETURNING *
      `;
    } else {
      rows = await sql`
        SELECT * FROM safety_checkins WHERE id = ${id} LIMIT 1
      `;
    }
    return rows.length > 0 ? mapCheckinRow(rows[0]) : null;
  }

  async resolveHouseholdActiveSos(
    householdId: string,
    resolvedBy: string,
  ): Promise<number> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE safety_checkins
      SET acknowledged_at = NOW(),
          acknowledged_by = ${resolvedBy}
      WHERE household_id = ${householdId}
        AND acknowledged_at IS NULL
        AND (
          UPPER(status) LIKE '%ASSIST%'
          OR UPPER(status) LIKE '%HELP%'
          OR UPPER(status) LIKE '%SOS%'
          OR UPPER(status) LIKE '%EVAC%'
        )
      RETURNING id
    `;
    return rows.length;
  }

  async getShelters(householdId?: string | null): Promise<EvacuationCenterRecord[]> {
    const sql = await ensureSchema();
    const rows = householdId
      ? await sql`
          SELECT * FROM evacuation_centers
          WHERE is_official = TRUE OR created_by_household_id = ${householdId}
          ORDER BY is_official DESC, updated_at DESC
        `
      : await sql`
          SELECT * FROM evacuation_centers
          WHERE is_official = TRUE
          ORDER BY updated_at DESC
        `;
    return rows.map(mapShelterRow);
  }

  async addShelter(
    householdId: string | null,
    shelter: EvacuationCenterRecord,
  ): Promise<EvacuationCenterRecord | null> {
    const sql = await ensureSchema();
    const rows =
      householdId !== null
        ? await sql`
            INSERT INTO evacuation_centers (
              id, name, address, city, latitude, longitude,
              contact_person, contact_number, capacity_people, current_occupancy, is_open, facilities,
              is_official, created_by_household_id, updated_at
            ) VALUES (
              ${shelter.id},
              ${shelter.name},
              ${shelter.address},
              ${shelter.city},
              ${shelter.latitude},
              ${shelter.longitude},
              ${shelter.contactPerson},
              ${shelter.contactNumber},
              ${shelter.capacityPeople},
              ${Math.max(0, Math.round(shelter.currentOccupancy ?? 0))},
              ${shelter.isOpen},
              ${shelter.facilities},
              FALSE,
              ${householdId},
              NOW()
            )
            ON CONFLICT (id) DO UPDATE SET
              name = EXCLUDED.name,
              address = EXCLUDED.address,
              city = EXCLUDED.city,
              latitude = EXCLUDED.latitude,
              longitude = EXCLUDED.longitude,
              contact_person = EXCLUDED.contact_person,
              contact_number = EXCLUDED.contact_number,
              capacity_people = EXCLUDED.capacity_people,
              current_occupancy = EXCLUDED.current_occupancy,
              is_open = EXCLUDED.is_open,
              facilities = EXCLUDED.facilities,
              updated_at = NOW()
            WHERE evacuation_centers.is_official = FALSE
              AND evacuation_centers.created_by_household_id = ${householdId}
            RETURNING *
          `
        : await sql`
            INSERT INTO evacuation_centers (
              id, name, address, city, latitude, longitude,
              contact_person, contact_number, capacity_people, current_occupancy, is_open, facilities,
              is_official, created_by_household_id, updated_at
            ) VALUES (
              ${shelter.id},
              ${shelter.name},
              ${shelter.address},
              ${shelter.city},
              ${shelter.latitude},
              ${shelter.longitude},
              ${shelter.contactPerson},
              ${shelter.contactNumber},
              ${shelter.capacityPeople},
              ${Math.max(0, Math.round(shelter.currentOccupancy ?? 0))},
              ${shelter.isOpen},
              ${shelter.facilities},
              ${Boolean(shelter.isOfficial)},
              NULL,
              NOW()
            )
            ON CONFLICT (id) DO UPDATE SET
              name = EXCLUDED.name,
              address = EXCLUDED.address,
              city = EXCLUDED.city,
              latitude = EXCLUDED.latitude,
              longitude = EXCLUDED.longitude,
              contact_person = EXCLUDED.contact_person,
              contact_number = EXCLUDED.contact_number,
              capacity_people = EXCLUDED.capacity_people,
              current_occupancy = EXCLUDED.current_occupancy,
              is_open = EXCLUDED.is_open,
              facilities = EXCLUDED.facilities,
              is_official = EXCLUDED.is_official,
              updated_at = NOW()
            RETURNING *
          `;
    return rows.length > 0 ? mapShelterRow(rows[0]) : null;
  }

  async updateShelterStatus(
    id: string,
    patch: {
      isOpen?: boolean;
      capacityPeople?: number;
      currentOccupancy?: number;
      name?: string;
      address?: string;
      city?: string;
      latitude?: number;
      longitude?: number;
      contactPerson?: string;
      contactNumber?: string;
      facilities?: string;
    },
  ): Promise<EvacuationCenterRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE evacuation_centers
      SET
        is_open = COALESCE(${patch.isOpen ?? null}, is_open),
        capacity_people = COALESCE(${patch.capacityPeople ?? null}, capacity_people),
        current_occupancy = COALESCE(${patch.currentOccupancy ?? null}, current_occupancy),
        name = COALESCE(${patch.name ?? null}, name),
        address = COALESCE(${patch.address ?? null}, address),
        city = COALESCE(${patch.city ?? null}, city),
        latitude = COALESCE(${patch.latitude ?? null}, latitude),
        longitude = COALESCE(${patch.longitude ?? null}, longitude),
        contact_person = COALESCE(${patch.contactPerson ?? null}, contact_person),
        contact_number = COALESCE(${patch.contactNumber ?? null}, contact_number),
        facilities = COALESCE(${patch.facilities ?? null}, facilities),
        updated_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;
    return rows.length > 0 ? mapShelterRow(rows[0]) : null;
  }

  async deleteShelter(id: string): Promise<boolean> {
    const sql = await ensureSchema();
    const rows = await sql`
      DELETE FROM evacuation_centers WHERE id = ${id} RETURNING id
    `;
    return rows.length > 0;
  }

  async deleteHouseholdShelter(householdId: string, id: string): Promise<boolean> {
    const sql = await ensureSchema();
    const rows = await sql`
      DELETE FROM evacuation_centers
      WHERE id = ${id}
        AND is_official = FALSE
        AND created_by_household_id = ${householdId}
      RETURNING id
    `;
    return rows.length > 0;
  }

  async getAdvisories(activeOnly = false): Promise<DrrmAdvisoryRecord[]> {
    const sql = await ensureSchema();
    const rows = activeOnly
      ? await sql`
          SELECT * FROM drrm_advisories
          WHERE is_active = TRUE
          ORDER BY created_at DESC
          LIMIT 20
        `
      : await sql`
          SELECT * FROM drrm_advisories
          ORDER BY is_active DESC, created_at DESC
          LIMIT 50
        `;
    return rows.map(mapAdvisoryRow);
  }

  async createAdvisory(input: {
    title: string;
    message: string;
    severity: AdvisorySeverity;
    area: string;
    authorName: string;
  }): Promise<DrrmAdvisoryRecord> {
    const sql = await ensureSchema();
    const rows = await sql`
      INSERT INTO drrm_advisories (title, message, severity, area, author_name, is_active)
      VALUES (${input.title}, ${input.message}, ${input.severity}, ${input.area}, ${input.authorName}, TRUE)
      RETURNING *
    `;
    return mapAdvisoryRow(rows[0]);
  }

  async updateAdvisory(
    id: string,
    patch: {
      isActive?: boolean;
      title?: string;
      message?: string;
      severity?: AdvisorySeverity;
      area?: string;
    },
  ): Promise<DrrmAdvisoryRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE drrm_advisories
      SET
        is_active = COALESCE(${patch.isActive ?? null}, is_active),
        title = COALESCE(${patch.title ?? null}, title),
        message = COALESCE(${patch.message ?? null}, message),
        severity = COALESCE(${patch.severity ?? null}, severity),
        area = COALESCE(${patch.area ?? null}, area),
        updated_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;
    return rows.length > 0 ? mapAdvisoryRow(rows[0]) : null;
  }

  async deleteAdvisory(id: string): Promise<boolean> {
    const sql = await ensureSchema();
    const rows = await sql`
      DELETE FROM drrm_advisories WHERE id = ${id} RETURNING id
    `;
    return rows.length > 0;
  }

  async getTelemetryCache(cacheKey: string): Promise<TelemetryCacheRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM telemetry_cache WHERE cache_key = ${cacheKey} LIMIT 1
    `;
    if (rows.length === 0) return null;
    const row = rows[0];
    return {
      cacheKey: String(row.cache_key),
      latitude: Number(row.latitude),
      longitude: Number(row.longitude),
      payload: parseJsonObject<Record<string, unknown>>(row.payload_json, {}),
      fetchedAt: toIso(row.fetched_at),
    };
  }

  async setTelemetryCache(
    cacheKey: string,
    latitude: number,
    longitude: number,
    payload: Record<string, unknown>,
  ): Promise<void> {
    const sql = await ensureSchema();
    await sql`
      INSERT INTO telemetry_cache (cache_key, latitude, longitude, payload_json, fetched_at)
      VALUES (${cacheKey}, ${latitude}, ${longitude}, ${JSON.stringify(payload)}::jsonb, NOW())
      ON CONFLICT (cache_key) DO UPDATE SET
        latitude = EXCLUDED.latitude,
        longitude = EXCLUDED.longitude,
        payload_json = EXCLUDED.payload_json,
        fetched_at = NOW()
    `;
  }

  async createEvaluation(input: IsoEvaluationInput): Promise<IsoEvaluationRecord> {
    const sql = await ensureSchema();
    const role = normalizeRespondentRole(input.respondentRole);
    const rows = await sql`
      INSERT INTO iso_evaluations (
        household_id, respondent_label, respondent_role, platform,
        functionality_score, usability_score, reliability_score, effectiveness_score,
        readiness_percentage, raw_completion_percentage, comments
      ) VALUES (
        ${input.householdId},
        ${input.respondentLabel},
        ${role},
        ${input.platform},
        ${input.functionalityScore},
        ${input.usabilityScore},
        ${input.reliabilityScore},
        ${input.effectivenessScore},
        ${input.readinessPercentage},
        ${input.rawCompletionPercentage},
        ${input.comments}
      )
      RETURNING *
    `;
    return mapEvaluationRow(rows[0]);
  }

  async getEvaluations(): Promise<IsoEvaluationRecord[]> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM iso_evaluations ORDER BY created_at DESC LIMIT 500
    `;
    return rows.map(mapEvaluationRow);
  }

  async getAdminOverview(): Promise<AdminOverviewData> {
    const startedAt = Date.now();
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT
        (SELECT COUNT(*)::int FROM households h WHERE EXISTS (SELECT 1 FROM users u WHERE u.household_id = h.id AND u.role = 'household')) AS households,
        (SELECT COUNT(*)::int FROM users WHERE role = 'household') AS users,
        (SELECT COUNT(*)::int FROM evacuation_centers WHERE is_open = TRUE AND (is_official = TRUE OR created_by_household_id IS NOT NULL)) AS open_shelters,
        (SELECT COUNT(*)::int FROM evacuation_centers WHERE is_official = TRUE OR created_by_household_id IS NOT NULL) AS total_shelters,
        (SELECT COUNT(*)::int FROM safety_checkins c LEFT JOIN users u ON u.id = c.user_id WHERE COALESCE(u.role, 'household') = 'household') AS checkins_total,
        (SELECT COUNT(*)::int FROM safety_checkins c LEFT JOIN users u ON u.id = c.user_id WHERE COALESCE(u.role, 'household') = 'household' AND c.acknowledged_at IS NULL AND (UPPER(c.status) LIKE '%ASSIST%' OR UPPER(c.status) LIKE '%HELP%')) AS checkins_needing_help,
        (SELECT COUNT(*)::int FROM iso_evaluations) AS evaluations_total,
        (SELECT COUNT(*)::int FROM drrm_advisories WHERE is_active = TRUE) AS active_advisories,
        (SELECT COUNT(*)::int FROM kit_assistance_requests WHERE status IN ('pending', 'approved', 'ready_for_pickup')) AS pending_kit_assistance,
        (SELECT COUNT(*)::int FROM push_subscriptions) AS push_subscribers_count,
        (SELECT COUNT(*)::int FROM admin_audit_logs) AS audit_log_count,
        (SELECT COUNT(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relkind = 'r') AS total_tables,
        (SELECT COUNT(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity = TRUE) AS rls_enabled_tables,
        (to_regclass('public.api_rate_limits') IS NOT NULL) AS rate_limit_table_ready,
        split_part(current_setting('server_version'), ' ', 1) AS pg_version,
        COALESCE((
          SELECT json_agg(row_to_json(t))
          FROM (
            SELECT
              h.id,
              h.name,
              h.invite_code,
              h.profile_json,
              h.plan_json,
              h.updated_at,
              COALESCE(u_cnt.account_count, 0)::int AS account_count,
              COALESCE(u_cnt.member_emails, '[]'::json) AS member_emails,
              COALESCE(u_cnt.member_accounts, '[]'::json) AS member_accounts,
              COALESCE(k.item_count, 0)::int AS item_count,
              COALESCE(k.packed_count, 0)::int AS packed_count,
              COALESCE(k.total_weight, 0)::double precision AS total_weight,
              COALESCE(k.ready_weight, 0)::double precision AS ready_weight
            FROM households h
            INNER JOIN (
              SELECT
                household_id,
                COUNT(*)::int AS account_count,
                json_agg(email ORDER BY created_at ASC) AS member_emails,
                json_agg(
                  json_build_object(
                    'id', id,
                    'fullName', full_name,
                    'email', email,
                    'phoneNumber', COALESCE(phone_number, ''),
                    'createdAt', created_at
                  )
                  ORDER BY created_at ASC
                ) AS member_accounts
              FROM users
              WHERE role = 'household'
              GROUP BY household_id
            ) u_cnt ON u_cnt.household_id = h.id
            LEFT JOIN (
              SELECT
                household_id,
                COUNT(*)::int AS item_count,
                COUNT(*) FILTER (
                  WHERE is_packed = TRUE
                    AND quantity >= target_quantity
                    AND (
                      expiration_date IS NULL
                      OR (expiration_date AT TIME ZONE 'Asia/Manila')::date >= (NOW() AT TIME ZONE 'Asia/Manila')::date
                    )
                )::int AS packed_count,
                COALESCE(SUM(
                  CASE
                    WHEN category_index IN (0, 1) THEN 3.0
                    WHEN category_index IN (2, 3, 6) THEN 2.0
                    ELSE 1.0
                  END
                ), 0)::double precision AS total_weight,
                COALESCE(SUM(
                  CASE
                    WHEN expiration_date IS NOT NULL
                      AND (expiration_date AT TIME ZONE 'Asia/Manila')::date < (NOW() AT TIME ZONE 'Asia/Manila')::date THEN 0.0
                    WHEN is_packed = TRUE AND quantity >= target_quantity THEN (
                      CASE
                        WHEN category_index IN (0, 1) THEN 3.0
                        WHEN category_index IN (2, 3, 6) THEN 2.0
                        ELSE 1.0
                      END
                    )
                    WHEN quantity > 0 AND target_quantity > 0 THEN (
                      CASE
                        WHEN category_index IN (0, 1) THEN 3.0
                        WHEN category_index IN (2, 3, 6) THEN 2.0
                        ELSE 1.0
                      END
                    ) * LEAST(0.85, quantity::double precision / target_quantity::double precision)
                    ELSE 0.0
                  END
                ), 0)::double precision AS ready_weight
              FROM kit_items
              WHERE deleted = FALSE
              GROUP BY household_id
            ) k ON k.household_id = h.id
            ORDER BY h.updated_at DESC
            LIMIT 50
          ) t
        ), '[]'::json) AS households_json,
        COALESCE((
          SELECT json_agg(row_to_json(c_row))
          FROM (
            SELECT
              c.*,
              COALESCE(h.name, 'Household') AS household_name,
              COALESCE(u.email, '') AS author_email,
              COALESCE(u.phone_number, '') AS author_phone,
              COALESCE(h.plan_json->>'homeAddress', '') AS home_address,
              COALESCE(h.plan_json->'personalContacts'->0->>'phoneNumber', '') AS plan_contact_phone
            FROM safety_checkins c
            LEFT JOIN households h ON h.id = c.household_id
            LEFT JOIN users u ON u.id = c.user_id
            WHERE COALESCE(u.role, 'household') = 'household'
            ORDER BY c.created_at DESC
            LIMIT 50
          ) c_row
        ), '[]'::json) AS checkins_json,
        COALESCE((
          SELECT json_agg(row_to_json(s_row))
          FROM (
            SELECT * FROM evacuation_centers
            WHERE is_official = TRUE OR created_by_household_id IS NOT NULL
            ORDER BY is_official DESC, city ASC, name ASC
          ) s_row
        ), '[]'::json) AS shelters_json,
        COALESCE((
          SELECT json_agg(row_to_json(a_row))
          FROM (
            SELECT * FROM drrm_advisories
            ORDER BY is_active DESC, created_at DESC
            LIMIT 50
          ) a_row
        ), '[]'::json) AS advisories_json,
        COALESCE((
          SELECT json_agg(row_to_json(f_row))
          FROM (
            SELECT * FROM flood_corridors
            ORDER BY corridor ASC
          ) f_row
        ), '[]'::json) AS flood_corridors_json,
        COALESCE((
          SELECT json_agg(row_to_json(k_row))
          FROM (
            SELECT
              kr.*,
              COALESCE(h.name, 'Household') AS household_name
            FROM kit_assistance_requests kr
            LEFT JOIN households h ON h.id = kr.household_id
            ORDER BY
              CASE kr.status
                WHEN 'pending' THEN 0
                WHEN 'approved' THEN 1
                WHEN 'ready_for_pickup' THEN 2
                ELSE 3
              END ASC,
              kr.created_at DESC
            LIMIT 50
          ) k_row
        ), '[]'::json) AS kit_assistance_json,
        COALESCE((
          SELECT json_agg(row_to_json(l_row))
          FROM (
            SELECT * FROM admin_audit_logs
            ORDER BY created_at DESC
            LIMIT 60
          ) l_row
        ), '[]'::json) AS audit_logs_json
    `;

    const dbLatencyMs = Math.max(1, Date.now() - startedAt);
    const c = (rows[0] ?? {}) as Record<string, unknown>;
    const hhRows = parseJsonArray<Record<string, unknown>>(c.households_json);
    const checkinRows = parseJsonArray<Record<string, unknown>>(c.checkins_json);
    const shelterRows = parseJsonArray<Record<string, unknown>>(c.shelters_json);
    const advisoryRows = parseJsonArray<Record<string, unknown>>(c.advisories_json);
    const floodRows = parseJsonArray<Record<string, unknown>>(c.flood_corridors_json);
    const kitAssistanceRows = parseJsonArray<Record<string, unknown>>(
      c.kit_assistance_json,
    );
    const auditRows = parseJsonArray<Record<string, unknown>>(c.audit_logs_json);

    const households: AdminHouseholdSummary[] = hhRows.map((row) => {
      const profile = parseJsonObject<HouseholdProfileData>(
        row.profile_json,
        DEFAULT_HOUSEHOLD_PROFILE,
      );
      const plan = parseJsonObject<Record<string, unknown>>(row.plan_json, {});
      const memberCount =
        (Number(profile.adults) || 0) +
        (Number(profile.children) || 0) +
        (Number(profile.infants) || 0) +
        (Number(profile.seniors) || 0);
      const itemCount = Number(row.item_count ?? 0);
      const packedCount = Number(row.packed_count ?? 0);
      const totalWeight = Number(row.total_weight ?? 0);
      const readyWeight = Number(row.ready_weight ?? 0);
      const readinessPct =
        totalWeight > 0
          ? Number(((readyWeight / totalWeight) * 100).toFixed(1))
          : 0;
      const rawAccounts = parseJsonArray<Record<string, unknown>>(row.member_accounts);
      const accounts = rawAccounts
        .map((a) => ({
          id: String(a.id ?? ''),
          fullName: String(a.fullName ?? 'Resident').trim() || 'Resident',
          email: String(a.email ?? '').trim(),
          phoneNumber: String(a.phoneNumber ?? '').trim().slice(0, 40),
          createdAt: toIso(a.createdAt),
        }))
        .filter((a) => a.email.length > 0 || a.fullName.length > 0);
      const rawMembers = Array.isArray(plan.members) ? plan.members : [];
      const familyMembers = rawMembers
        .filter((m): m is Record<string, unknown> => Boolean(m && typeof m === 'object'))
        .slice(0, 15)
        .map((m) => ({
          name: String(m.name ?? '').trim().slice(0, 80),
          roleOrAge: String(m.roleOrAge ?? '').trim().slice(0, 60),
          bloodType: String(m.bloodType ?? 'Unknown').trim().slice(0, 16),
          medicalConditions: String(m.medicalConditions ?? 'None').trim().slice(0, 160),
        }))
        .filter((m) => m.name.length > 0);
      const rawContacts = Array.isArray(plan.personalContacts)
        ? plan.personalContacts
        : [];
      const emergencyContacts = rawContacts
        .filter((ct): ct is Record<string, unknown> => Boolean(ct && typeof ct === 'object'))
        .slice(0, 10)
        .map((ct) => ({
          name: String(ct.name ?? '').trim().slice(0, 80),
          relationship: String(ct.agencyOrRelationship ?? ct.relationship ?? '')
            .trim()
            .slice(0, 60),
          phoneNumber: String(ct.phoneNumber ?? '').trim().slice(0, 40),
        }))
        .filter((ct) => ct.phoneNumber.length > 0);
      return {
        id: String(row.id),
        name: String(row.name ?? 'My Household'),
        inviteCode: String(row.invite_code ?? ''),
        accountCount: Number(row.account_count ?? 1),
        memberCount: Math.max(1, memberCount),
        itemCount,
        packedCount,
        readinessPct,
        updatedAt: toIso(row.updated_at),
        profile,
        homeAddress: String(plan.homeAddress ?? '').trim().slice(0, 200),
        primaryMeetingPoint: String(plan.primaryMeetingPoint ?? ''),
        secondaryMeetingPoint: String(
          plan.secondaryEvacuationSite ?? plan.secondaryMeetingPoint ?? '',
        ),
        memberEmails: parseJsonArray<string>(row.member_emails).map(String),
        accounts,
        familyMembers,
        emergencyContacts,
      };
    });

    const recentCheckins: AdminCheckinItem[] = checkinRows.map((row) => {
      const base = mapCheckinRow(row);
      const authorPhone = String(row.author_phone ?? '').trim();
      const fallbackPhone = String(row.plan_contact_phone ?? '').trim();
      return {
        ...base,
        householdName: String(row.household_name ?? 'Household'),
        authorEmail: String(row.author_email ?? '').trim(),
        homeAddress: String(row.home_address ?? '').trim().slice(0, 200),
        contactPhone: (base.contactPhone || authorPhone || fallbackPhone).slice(0, 40),
      };
    });

    return {
      counts: {
        households: Number(c.households ?? 0),
        users: Number(c.users ?? 0),
        openShelters: Number(c.open_shelters ?? 0),
        totalShelters: Number(c.total_shelters ?? 0),
        checkinsTotal: Number(c.checkins_total ?? 0),
        checkinsNeedingHelp: Number(c.checkins_needing_help ?? 0),
        evaluationsTotal: Number(c.evaluations_total ?? 0),
        activeAdvisories: Number(c.active_advisories ?? 0),
        pendingKitAssistance: Number(c.pending_kit_assistance ?? 0),
      },
      households,
      recentCheckins,
      shelters: shelterRows.map(mapShelterRow),
      advisories: advisoryRows.map(mapAdvisoryRow),
      floodCorridors: floodRows.map(mapFloodCorridorRow),
      kitAssistanceRequests: kitAssistanceRows.map(mapKitAssistanceRow),
      auditLogs: auditRows.map(mapAuditLogRow),
      systemHealth: {
        databaseConnected: true,
        dbLatencyMs,
        pgVersion: String(c.pg_version ?? '').split('.')[0] || '17',
        rlsEnabledTables: Number(c.rls_enabled_tables ?? 0),
        totalTables: Number(c.total_tables ?? 0),
        pushSubscribersCount: Number(c.push_subscribers_count ?? 0),
        rateLimitActive: Boolean(c.rate_limit_table_ready ?? false),
        auditLogCount: Number(c.audit_log_count ?? auditRows.length),
        serverTime: new Date().toISOString(),
      },
    };
  }

  private cachedVapid: VapidKeyPair | null = null;

  async getOrCreateVapidKeys(): Promise<VapidKeyPair> {
    const envPub = getEnv('VAPID_PUBLIC_KEY')?.trim();
    const envPriv = getEnv('VAPID_PRIVATE_KEY')?.trim();
    if (envPub && envPriv) {
      return { publicKey: envPub, privateKey: envPriv };
    }
    if (this.cachedVapid) return this.cachedVapid;

    const sql = await ensureSchema();
    const existing = await sql`
      SELECT public_key, private_key FROM push_vapid_keys WHERE id = 1 LIMIT 1
    `;
    if (existing.length > 0 && existing[0].public_key && existing[0].private_key) {
      this.cachedVapid = {
        publicKey: String(existing[0].public_key),
        privateKey: String(existing[0].private_key),
      };
      return this.cachedVapid;
    }

    const generated = generateVapidKeyPair();
    await sql`
      INSERT INTO push_vapid_keys (id, public_key, private_key)
      VALUES (1, ${generated.publicKey}, ${generated.privateKey})
      ON CONFLICT (id) DO NOTHING
    `;
    const stored = await sql`
      SELECT public_key, private_key FROM push_vapid_keys WHERE id = 1 LIMIT 1
    `;
    this.cachedVapid =
      stored.length > 0
        ? {
            publicKey: String(stored[0].public_key),
            privateKey: String(stored[0].private_key),
          }
        : generated;
    return this.cachedVapid;
  }

  async upsertPushSubscription(sub: {
    endpoint: string;
    p256dh: string;
    auth: string;
    userId: string | null;
  }): Promise<PushSubscriptionRecord> {
    const sql = await ensureSchema();
    const rows = await sql`
      INSERT INTO push_subscriptions (endpoint, p256dh, auth, user_id)
      VALUES (${sub.endpoint}, ${sub.p256dh}, ${sub.auth}, ${sub.userId})
      ON CONFLICT (endpoint) DO UPDATE
        SET p256dh = EXCLUDED.p256dh,
            auth = EXCLUDED.auth,
            user_id = COALESCE(EXCLUDED.user_id, push_subscriptions.user_id),
            updated_at = NOW()
      RETURNING *
    `;
    const row = rows[0] ?? {};
    return {
      endpoint: String(row.endpoint ?? sub.endpoint),
      p256dh: String(row.p256dh ?? sub.p256dh),
      auth: String(row.auth ?? sub.auth),
      userId: row.user_id ? String(row.user_id) : null,
      createdAt: toIso(row.created_at),
      updatedAt: toIso(row.updated_at),
    };
  }

  async deletePushSubscription(endpoint: string): Promise<boolean> {
    const sql = await ensureSchema();
    const rows = await sql`
      DELETE FROM push_subscriptions WHERE endpoint = ${endpoint} RETURNING endpoint
    `;
    return rows.length > 0;
  }

  async getPushSubscriptions(
    limit = 200,
    offset = 0,
  ): Promise<PushSubscriptionRecord[]> {
    const sql = await ensureSchema();
    const safeLimit = Math.max(1, Math.min(1000, Math.round(limit)));
    const safeOffset = Math.max(0, Math.round(offset));
    const rows = await sql`
      SELECT endpoint, p256dh, auth, user_id, created_at, updated_at
      FROM push_subscriptions
      ORDER BY updated_at DESC
      LIMIT ${safeLimit}
      OFFSET ${safeOffset}
    `;
    return rows.map((row) => ({
      endpoint: String(row.endpoint),
      p256dh: String(row.p256dh),
      auth: String(row.auth),
      userId: row.user_id ? String(row.user_id) : null,
      createdAt: toIso(row.created_at),
      updatedAt: toIso(row.updated_at),
    }));
  }

  async getHouseholdAndAdminPushSubscriptions(
    householdId: string,
    excludeUserId: string | null,
  ): Promise<PushSubscriptionRecord[]> {
    const sql = await ensureSchema();
    const rows = excludeUserId
      ? await sql`
          SELECT ps.endpoint, ps.p256dh, ps.auth, ps.user_id, ps.created_at, ps.updated_at
          FROM push_subscriptions ps
          INNER JOIN users u ON u.id = ps.user_id
          WHERE (u.household_id = ${householdId} AND u.id <> ${excludeUserId})
             OR u.role = 'admin'
          ORDER BY ps.updated_at DESC
          LIMIT 200
        `
      : await sql`
          SELECT ps.endpoint, ps.p256dh, ps.auth, ps.user_id, ps.created_at, ps.updated_at
          FROM push_subscriptions ps
          INNER JOIN users u ON u.id = ps.user_id
          WHERE u.household_id = ${householdId}
             OR u.role = 'admin'
          ORDER BY ps.updated_at DESC
          LIMIT 200
        `;
    return rows.map((row) => ({
      endpoint: String(row.endpoint),
      p256dh: String(row.p256dh),
      auth: String(row.auth),
      userId: row.user_id ? String(row.user_id) : null,
      createdAt: toIso(row.created_at),
      updatedAt: toIso(row.updated_at),
    }));
  }

  async getHouseholdPushSubscriptions(
    householdId: string,
  ): Promise<PushSubscriptionRecord[]> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT ps.endpoint, ps.p256dh, ps.auth, ps.user_id, ps.created_at, ps.updated_at
      FROM push_subscriptions ps
      INNER JOIN users u ON u.id = ps.user_id
      WHERE u.household_id = ${householdId}
        AND u.role = 'household'
      ORDER BY ps.updated_at DESC
      LIMIT 100
    `;
    return rows.map((row) => ({
      endpoint: String(row.endpoint),
      p256dh: String(row.p256dh),
      auth: String(row.auth),
      userId: row.user_id ? String(row.user_id) : null,
      createdAt: toIso(row.created_at),
      updatedAt: toIso(row.updated_at),
    }));
  }

  async getFloodCorridors(): Promise<FloodCorridorRecord[]> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM flood_corridors ORDER BY corridor ASC
    `;
    return rows.map(mapFloodCorridorRow);
  }

  async updateFloodCorridor(
    id: string,
    patch: {
      status?: FloodCorridorStatus;
      notes?: string;
      updatedBy?: string;
    },
  ): Promise<FloodCorridorRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE flood_corridors
      SET
        status = COALESCE(${patch.status ?? null}, status),
        notes = COALESCE(${patch.notes ?? null}, notes),
        updated_by = COALESCE(${patch.updatedBy ?? null}, updated_by),
        updated_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;
    return rows.length > 0 ? mapFloodCorridorRow(rows[0]) : null;
  }

  private lastRateLimitPruneAt = 0;

  async checkRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult> {
    const sql = await ensureSchema();
    const windowSeconds = Math.max(1, Math.ceil(windowMs / 1000));
    const rows = await sql`
      INSERT INTO api_rate_limits (rate_key, window_start, hit_count)
      VALUES (${key}, NOW(), 1)
      ON CONFLICT (rate_key) DO UPDATE SET
        hit_count = CASE
          WHEN api_rate_limits.window_start + (${windowSeconds} * INTERVAL '1 second') <= NOW() THEN 1
          ELSE api_rate_limits.hit_count + 1
        END,
        window_start = CASE
          WHEN api_rate_limits.window_start + (${windowSeconds} * INTERVAL '1 second') <= NOW() THEN NOW()
          ELSE api_rate_limits.window_start
        END
      RETURNING hit_count, EXTRACT(EPOCH FROM (window_start + (${windowSeconds} * INTERVAL '1 second') - NOW()))::int AS retry_after
    `;

    // Opportunistic non-blocking prune of expired rate-limit rows (max once per 10 mins per warm instance)
    const nowMs = Date.now();
    if (nowMs - this.lastRateLimitPruneAt > 10 * 60 * 1000) {
      this.lastRateLimitPruneAt = nowMs;
      sql`DELETE FROM api_rate_limits WHERE window_start < NOW() - INTERVAL '24 hours'`.catch(
        () => {},
      );
    }

    const count = Number(rows[0]?.hit_count ?? 1);
    const retryAfter = Math.max(1, Number(rows[0]?.retry_after ?? windowSeconds));
    const allowed = count <= maxRequests;
    return {
      allowed,
      remaining: Math.max(0, maxRequests - count),
      retryAfterSeconds: allowed ? 0 : retryAfter,
    };
  }

  async peekRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult> {
    const sql = await ensureSchema();
    const windowSeconds = Math.max(1, Math.ceil(windowMs / 1000));
    const rows = await sql`
      SELECT
        hit_count,
        EXTRACT(EPOCH FROM (window_start + (${windowSeconds} * INTERVAL '1 second') - NOW()))::int AS retry_after
      FROM api_rate_limits
      WHERE rate_key = ${key}
        AND window_start + (${windowSeconds} * INTERVAL '1 second') > NOW()
      LIMIT 1
    `;
    if (rows.length === 0) {
      return { allowed: true, remaining: maxRequests, retryAfterSeconds: 0 };
    }
    const count = Number(rows[0]?.hit_count ?? 0);
    const retryAfter = Math.max(1, Number(rows[0]?.retry_after ?? windowSeconds));
    const allowed = count < maxRequests;
    return {
      allowed,
      remaining: Math.max(0, maxRequests - count),
      retryAfterSeconds: allowed ? 0 : retryAfter,
    };
  }

  async recordAdminAudit(input: {
    actorName: string;
    actorEmail: string;
    action: string;
    targetType: string;
    targetId: string;
    summary: string;
  }): Promise<AdminAuditLogRecord> {
    const sql = await ensureSchema();
    const rows = await sql`
      INSERT INTO admin_audit_logs (
        actor_name, actor_email, action, target_type, target_id, summary
      ) VALUES (
        ${input.actorName.slice(0, 100)},
        ${input.actorEmail.slice(0, 160)},
        ${input.action.slice(0, 60)},
        ${input.targetType.slice(0, 40)},
        ${input.targetId.slice(0, 120)},
        ${input.summary.slice(0, 400)}
      )
      RETURNING *
    `;
    return mapAuditLogRow(rows[0]);
  }

  async getAdminAuditLogs(limit = 100): Promise<AdminAuditLogRecord[]> {
    const sql = await ensureSchema();
    const safeLimit = Math.max(1, Math.min(500, Math.round(limit)));
    const rows = await sql`
      SELECT * FROM admin_audit_logs
      ORDER BY created_at DESC
      LIMIT ${safeLimit}
    `;
    return rows.map(mapAuditLogRow);
  }

  async createVoiceCall(input: {
    householdId: string;
    callerName: string;
    callerRole: UserRole;
    callerUserId: string | null;
    offer: RtcSessionDescriptionData;
  }): Promise<VoiceCallRecord> {
    const sql = await ensureSchema();
    // End any stale ringing calls to the same household so only one call rings at a time
    await sql`
      UPDATE voice_calls
      SET status = 'missed', ended_at = NOW(), updated_at = NOW()
      WHERE household_id = ${input.householdId}
        AND status = 'ringing'
    `;
    const rows = await sql`
      INSERT INTO voice_calls (
        household_id, caller_name, caller_role, caller_user_id, status, offer_sdp
      ) VALUES (
        ${input.householdId},
        ${input.callerName.slice(0, 100)},
        ${input.callerRole},
        ${input.callerUserId},
        'ringing',
        ${JSON.stringify(input.offer)}::jsonb
      )
      RETURNING *
    `;
    return mapVoiceCallRow(rows[0]);
  }

  async getVoiceCallById(id: string): Promise<VoiceCallRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      SELECT * FROM voice_calls WHERE id = ${id} LIMIT 1
    `;
    return rows.length > 0 ? mapVoiceCallRow(rows[0]) : null;
  }

  async getIncomingVoiceCallForHousehold(
    householdId: string,
    maxAgeSeconds = 90,
  ): Promise<VoiceCallRecord | null> {
    const sql = await ensureSchema();
    const safeAge = Math.max(15, Math.min(300, Math.round(maxAgeSeconds)));
    const rows = await sql`
      SELECT * FROM voice_calls
      WHERE household_id = ${householdId}
        AND status = 'ringing'
        AND created_at >= NOW() - (${safeAge} * INTERVAL '1 second')
      ORDER BY created_at DESC
      LIMIT 1
    `;
    return rows.length > 0 ? mapVoiceCallRow(rows[0]) : null;
  }

  async answerVoiceCall(
    id: string,
    answer: RtcSessionDescriptionData,
    answeredBy: string,
  ): Promise<VoiceCallRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE voice_calls
      SET
        status = 'connected',
        answer_sdp = ${JSON.stringify(answer)}::jsonb,
        answered_by = ${answeredBy.slice(0, 100)},
        updated_at = NOW()
      WHERE id = ${id}
        AND status = 'ringing'
      RETURNING *
    `;
    return rows.length > 0 ? mapVoiceCallRow(rows[0]) : null;
  }

  async appendVoiceCallIceCandidates(
    id: string,
    side: 'caller' | 'callee',
    candidates: RtcIceCandidateData[],
  ): Promise<VoiceCallRecord | null> {
    const sql = await ensureSchema();
    if (candidates.length === 0) {
      return this.getVoiceCallById(id);
    }
    const payload = JSON.stringify(candidates);
    const rows =
      side === 'caller'
        ? await sql`
            UPDATE voice_calls
            SET
              caller_candidates = (
                SELECT COALESCE(jsonb_agg(elem), '[]'::jsonb)
                FROM (
                  SELECT elem
                  FROM jsonb_array_elements(caller_candidates || ${payload}::jsonb) WITH ORDINALITY AS t(elem, ord)
                  ORDER BY ord ASC
                  LIMIT 40
                ) sub
              ),
              updated_at = NOW()
            WHERE id = ${id}
              AND status IN ('ringing', 'connected')
            RETURNING *
          `
        : await sql`
            UPDATE voice_calls
            SET
              callee_candidates = (
                SELECT COALESCE(jsonb_agg(elem), '[]'::jsonb)
                FROM (
                  SELECT elem
                  FROM jsonb_array_elements(callee_candidates || ${payload}::jsonb) WITH ORDINALITY AS t(elem, ord)
                  ORDER BY ord ASC
                  LIMIT 40
                ) sub
              ),
              updated_at = NOW()
            WHERE id = ${id}
              AND status IN ('ringing', 'connected')
            RETURNING *
          `;
    return rows.length > 0 ? mapVoiceCallRow(rows[0]) : null;
  }

  async endVoiceCall(
    id: string,
    reason: Extract<VoiceCallStatus, 'ended' | 'declined' | 'missed'>,
  ): Promise<VoiceCallRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE voice_calls
      SET
        status = CASE
          WHEN status IN ('ended', 'declined', 'missed') THEN status
          ELSE ${reason}
        END,
        ended_at = COALESCE(ended_at, NOW()),
        updated_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;
    return rows.length > 0 ? mapVoiceCallRow(rows[0]) : null;
  }

  async createKitAssistanceRequest(input: {
    householdId: string;
    userId: string | null;
    requesterName: string;
    contactPhone: string;
    district: string;
    barangay: string;
    budgetTier: string;
    requestedItems: string[];
    notes: string;
  }): Promise<KitAssistanceRequestRecord> {
    const sql = await ensureSchema();
    const itemsPayload = JSON.stringify(input.requestedItems.slice(0, 25));
    const rows = await sql`
      INSERT INTO kit_assistance_requests (
        household_id, user_id, requester_name, contact_phone,
        district, barangay, budget_tier, requested_items, notes
      ) VALUES (
        ${input.householdId},
        ${input.userId},
        ${input.requesterName.slice(0, 100)},
        ${input.contactPhone.slice(0, 40)},
        ${input.district.slice(0, 80)},
        ${input.barangay.slice(0, 120)},
        ${input.budgetTier.slice(0, 32)},
        ${itemsPayload}::jsonb,
        ${input.notes.slice(0, 500)}
      )
      RETURNING *
    `;
    return mapKitAssistanceRow(rows[0]);
  }

  async getKitAssistanceRequestsForHousehold(
    householdId: string,
    limit = 20,
  ): Promise<KitAssistanceRequestRecord[]> {
    const sql = await ensureSchema();
    const safeLimit = Math.max(1, Math.min(50, Math.round(limit)));
    const rows = await sql`
      SELECT * FROM kit_assistance_requests
      WHERE household_id = ${householdId}
      ORDER BY created_at DESC
      LIMIT ${safeLimit}
    `;
    return rows.map(mapKitAssistanceRow);
  }

  async updateKitAssistanceRequest(
    id: string,
    patch: {
      status: KitAssistanceStatus;
      lguReply: string;
      handledBy: string;
    },
  ): Promise<KitAssistanceRequestRecord | null> {
    const sql = await ensureSchema();
    const rows = await sql`
      UPDATE kit_assistance_requests
      SET
        status = ${patch.status},
        lgu_reply = ${patch.lguReply.slice(0, 500)},
        handled_by = ${patch.handledBy.slice(0, 100)},
        updated_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;
    return rows.length > 0 ? mapKitAssistanceRow(rows[0]) : null;
  }
}

export class InMemoryStore implements DataStore {
  private households = new Map<string, HouseholdRecord>();
  private users = new Map<string, UserRecord>();
  private kitByHousehold = new Map<string, Map<string, KitItemRecord>>();
  private checkinsByHousehold = new Map<string, SafetyCheckinRecord[]>();
  private shelters = new Map<string, EvacuationCenterRecord>();
  private telemetry = new Map<string, TelemetryCacheRecord>();
  private evaluations: IsoEvaluationRecord[] = [];
  private advisories = new Map<string, DrrmAdvisoryRecord>();
  private vapidKeys: VapidKeyPair | null = null;
  private pushSubscriptions = new Map<string, PushSubscriptionRecord>();
  private floodCorridors = new Map<string, FloodCorridorRecord>();
  private rateLimits = new Map<string, { count: number; windowStartMs: number }>();
  private auditLogs: AdminAuditLogRecord[] = [];
  private voiceCalls = new Map<string, VoiceCallRecord>();
  private kitAssistanceRequests = new Map<string, KitAssistanceRequestRecord>();

  constructor() {
    const seeds: EvacuationCenterRecord[] = [
      {
        id: 'manila_rizal_memorial',
        name: 'Rizal Memorial Sports Complex (Official City Shelter)',
        address: 'Pablo Ocampo Sr. St. (Vito Cruz), Malate, Manila',
        city: 'Manila',
        latitude: 14.5634,
        longitude: 120.9920,
        contactPerson: 'Manila DRRMO Operations Center',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 3000,
        currentOccupancy: 0,
        isOpen: true,
        facilities: 'Large Indoor Arena, Medical Staging Area, Relief Distribution Hub',
        isOfficial: true,
      },
      {
        id: 'manila_paco_arena',
        name: 'Paco Arena & Sports Complex (City Evacuation Center)',
        address: 'Paz St. cor. Perdigon St., Paco, Manila',
        city: 'Manila',
        latitude: 14.5810,
        longitude: 120.9943,
        contactPerson: 'Manila DRRMO Dispatch',
        contactNumber: '(02) 8568-6909',
        capacityPeople: 1000,
        currentOccupancy: 0,
        isOpen: true,
        facilities: 'Multi-Purpose Covered Arena, Community Assembly & Relief Staging',
        isOfficial: true,
      },
    ];
    for (const s of seeds) this.shelters.set(s.id, s);

    const nowIso = new Date().toISOString();
    const corridorSeeds: FloodCorridorRecord[] = [
      {
        id: 'manila_espana_dapitan',
        corridor: 'España Blvd & Dapitan St.',
        district: 'Sampaloc',
        nearestShelter: 'Dapitan Sports Complex',
        status: 'passable',
        notes: 'All lanes passable to all types of vehicles.',
        updatedBy: 'Manila DRRMO',
        updatedAt: nowIso,
      },
      {
        id: 'manila_taft_un_quirino',
        corridor: 'Taft Ave., UN Ave. & Quirino Ave.',
        district: 'Ermita / Malate',
        nearestShelter: 'Rizal Memorial / Paraiso Complex',
        status: 'passable',
        notes: 'Roadway clear and passable.',
        updatedBy: 'Manila DRRMO',
        updatedAt: nowIso,
      },
      {
        id: 'manila_pedro_gil_paco',
        corridor: 'Pedro Gil, Quirino & San Andres',
        district: 'Paco / San Andres',
        nearestShelter: 'Paco Arena / San Andres Complex',
        status: 'passable',
        notes: 'Normal drainage flow.',
        updatedBy: 'Manila DRRMO',
        updatedAt: nowIso,
      },
      {
        id: 'manila_rizal_delpan_tondo',
        corridor: 'Rizal Ave., Delpan & Gagalangin',
        district: 'Tondo / San Nicolas',
        nearestShelter: 'Delpan / Patricia Sports Complex',
        status: 'passable',
        notes: 'Passable to all vehicles.',
        updatedBy: 'Manila DRRMO',
        updatedAt: nowIso,
      },
      {
        id: 'manila_baseco_roxas',
        corridor: 'Baseco Compound & Roxas Blvd.',
        district: 'Port Area',
        nearestShelter: 'Baseco Evacuation Center',
        status: 'passable',
        notes: 'Coastal monitoring normal.',
        updatedBy: 'Manila DRRMO',
        updatedAt: nowIso,
      },
    ];
    for (const f of corridorSeeds) this.floodCorridors.set(f.id, f);
  }

  async ping(): Promise<boolean> {
    return true;
  }

  async getUserByEmail(email: string): Promise<UserRecord | null> {
    const target = email.trim().toLowerCase();
    for (const u of this.users.values()) {
      if (u.email.toLowerCase() === target) return u;
    }
    return null;
  }

  async getUserById(id: string): Promise<UserRecord | null> {
    return this.users.get(id) ?? null;
  }

  async createUser(input: {
    email: string;
    passwordHash: string;
    fullName: string;
    phoneNumber?: string;
    role: UserRole;
    householdId: string;
  }): Promise<UserRecord> {
    const normalizedEmail = input.email.trim().toLowerCase();
    for (const existing of this.users.values()) {
      if (existing.email.toLowerCase() === normalizedEmail) {
        const dupErr = Object.assign(
          new Error('duplicate key value violates unique constraint "users_email_key"'),
          { code: '23505', constraint_name: 'users_email_key' },
        );
        throw dupErr;
      }
    }
    const user: UserRecord = {
      id: randomUUID(),
      email: normalizedEmail,
      passwordHash: input.passwordHash,
      fullName: input.fullName.trim(),
      phoneNumber: (input.phoneNumber ?? '').trim().slice(0, 40),
      role: input.role,
      householdId: input.householdId,
      passwordResetAttempts: 0,
      passwordResetSentAt: null,
      tokenVersion: 1,
      createdAt: new Date().toISOString(),
    };
    this.users.set(user.id, user);
    return user;
  }

  async updateUserPhone(userId: string, phoneNumber: string): Promise<UserRecord | null> {
    const user = this.users.get(userId);
    if (!user) return null;
    user.phoneNumber = phoneNumber.trim().slice(0, 40);
    return user;
  }

  async updateUserHousehold(userId: string, householdId: string): Promise<void> {
    const user = this.users.get(userId);
    if (user) {
      user.householdId = householdId;
    }
  }

  async updateUserPassword(userId: string, passwordHash: string): Promise<number> {
    const user = this.users.get(userId);
    if (!user) return 1;
    user.passwordHash = passwordHash;
    user.passwordResetCodeHash = null;
    user.passwordResetExpiresAt = null;
    user.passwordResetAttempts = 0;
    user.tokenVersion = (user.tokenVersion ?? 1) + 1;
    return user.tokenVersion;
  }

  async setPasswordResetCode(
    email: string,
    codeHash: string,
    expiresAtIso: string,
  ): Promise<{ id: string; email: string; fullName: string; role: UserRole } | null> {
    const user = await this.getUserByEmail(email);
    if (!user) return null;
    user.passwordResetCodeHash = codeHash;
    user.passwordResetExpiresAt = expiresAtIso;
    user.passwordResetAttempts = 0;
    user.passwordResetSentAt = new Date().toISOString();
    return {
      id: user.id,
      email: user.email,
      fullName: user.fullName,
      role: user.role,
    };
  }

  async incrementPasswordResetAttempts(
    userId: string,
    maxAttempts: number,
  ): Promise<{ attempts: number; locked: boolean }> {
    const user = this.users.get(userId);
    if (!user) return { attempts: maxAttempts, locked: true };
    const next = (user.passwordResetAttempts ?? 0) + 1;
    user.passwordResetAttempts = next;
    const locked = next >= maxAttempts;
    if (locked) {
      user.passwordResetCodeHash = null;
      user.passwordResetExpiresAt = null;
    }
    return { attempts: next, locked };
  }

  async deleteUserAccount(
    userId: string,
  ): Promise<{ deleted: boolean; householdDeleted: boolean }> {
    const user = this.users.get(userId);
    if (!user) return { deleted: false, householdDeleted: false };
    this.users.delete(userId);

    const hhId = user.householdId;
    let householdDeleted = false;
    if (hhId) {
      const hasOthers = [...this.users.values()].some(
        (u) => u.householdId === hhId,
      );
      if (!hasOthers) {
        this.households.delete(hhId);
        this.kitByHousehold.delete(hhId);
        this.checkinsByHousehold.delete(hhId);
        for (const [krId, kr] of this.kitAssistanceRequests.entries()) {
          if (kr.householdId === hhId) this.kitAssistanceRequests.delete(krId);
        }
        for (const [sid, shelter] of this.shelters.entries()) {
          if (!shelter.isOfficial && shelter.createdByHouseholdId === hhId) {
            this.shelters.delete(sid);
          }
        }
        householdDeleted = true;
      }
    }
    return { deleted: true, householdDeleted };
  }

  async createHousehold(name: string, inviteCode: string): Promise<HouseholdRecord> {
    const upperCode = inviteCode.toUpperCase();
    for (const existing of this.households.values()) {
      if (existing.inviteCode.toUpperCase() === upperCode) {
        const dupErr = Object.assign(
          new Error('duplicate key value violates unique constraint "households_invite_code_key"'),
          { code: '23505', constraint_name: 'households_invite_code_key' },
        );
        throw dupErr;
      }
    }
    const now = new Date().toISOString();
    const household: HouseholdRecord = {
      id: randomUUID(),
      name: name.trim() || 'My Household',
      inviteCode: upperCode,
      profile: { ...DEFAULT_HOUSEHOLD_PROFILE },
      expiryAlertDays: 30,
      plan: { householdName: name.trim() || 'My Household' },
      createdAt: now,
      updatedAt: now,
    };
    this.households.set(household.id, household);
    return household;
  }

  async deleteHouseholdIfEmpty(householdId: string): Promise<boolean> {
    const hasUsers = [...this.users.values()].some(
      (u) => u.householdId === householdId,
    );
    if (hasUsers) return false;
    return this.households.delete(householdId);
  }

  async getHouseholdById(id: string): Promise<HouseholdRecord | null> {
    return this.households.get(id) ?? null;
  }

  async getHouseholdByInviteCode(code: string): Promise<HouseholdRecord | null> {
    const upper = code.trim().toUpperCase();
    for (const h of this.households.values()) {
      if (h.inviteCode.toUpperCase() === upper) return h;
    }
    return null;
  }

  async getHouseholdMembers(householdId: string): Promise<HouseholdMemberInfo[]> {
    return [...this.users.values()]
      .filter((u) => u.householdId === householdId && u.role === 'household')
      .sort((a, b) => a.createdAt.localeCompare(b.createdAt))
      .map((u) => ({
        id: u.id,
        fullName: u.fullName,
        email: u.email,
        phoneNumber: u.phoneNumber ?? '',
        role: u.role,
        createdAt: u.createdAt,
      }));
  }

  async regenerateHouseholdInviteCode(
    householdId: string,
    newCode: string,
  ): Promise<HouseholdRecord | null> {
    const hh = this.households.get(householdId);
    if (!hh) return null;
    hh.inviteCode = newCode.trim().toUpperCase();
    hh.updatedAt = new Date().toISOString();
    return hh;
  }

  async getSyncBundle(householdId: string): Promise<SyncBundle | null> {
    const household = this.households.get(householdId);
    if (!household) return null;
    const itemsMap = this.kitByHousehold.get(householdId) ?? new Map();
    const kitItems = [...itemsMap.values()].filter((i) => !i.deleted);
    return {
      household,
      kitItems,
      checkins: await this.getCheckins(householdId, 20),
      shelters: await this.getShelters(householdId),
    };
  }

  async upsertKitBatch(
    householdId: string,
    input: {
      items?: KitItemRecord[];
      profile?: HouseholdProfileData;
      expiryAlertDays?: number;
    },
  ): Promise<KitItemRecord[]> {
    const household = this.households.get(householdId);
    if (household) {
      if (input.profile) household.profile = input.profile;
      if (input.expiryAlertDays !== undefined) {
        household.expiryAlertDays = input.expiryAlertDays;
      }
      household.updatedAt = new Date().toISOString();
    }

    const map = this.kitByHousehold.get(householdId) ?? new Map<string, KitItemRecord>();
    this.kitByHousehold.set(householdId, map);

    for (const item of input.items ?? []) {
      const existing = map.get(item.id);
      if (
        !existing ||
        new Date(item.lastUpdated).getTime() >= new Date(existing.lastUpdated).getTime()
      ) {
        map.set(item.id, { ...item });
      }
    }
    return [...map.values()].filter((i) => !i.deleted);
  }

  async markKitItemDeleted(
    householdId: string,
    itemId: string,
    deletedAtIso: string,
  ): Promise<void> {
    const map = this.kitByHousehold.get(householdId);
    const existing = map?.get(itemId);
    if (existing && new Date(existing.lastUpdated).getTime() <= new Date(deletedAtIso).getTime()) {
      existing.deleted = true;
      existing.lastUpdated = deletedAtIso;
    }
  }

  async updateEmergencyPlan(
    householdId: string,
    plan: Record<string, unknown>,
  ): Promise<Record<string, unknown>> {
    const household = this.households.get(householdId);
    if (household) {
      household.plan = plan;
      if (typeof plan.householdName === 'string' && plan.householdName.trim()) {
        household.name = plan.householdName.trim();
      }
      household.updatedAt = new Date().toISOString();
    }
    return plan;
  }

  async addCheckin(input: {
    householdId: string;
    userId: string | null;
    authorName: string;
    status: string;
    note: string;
    contactPhone?: string;
    latitude: number | null;
    longitude: number | null;
  }): Promise<SafetyCheckinRecord> {
    const rec: SafetyCheckinRecord = {
      id: randomUUID(),
      householdId: input.householdId,
      userId: input.userId,
      authorName: input.authorName,
      status: input.status,
      note: input.note,
      contactPhone: (input.contactPhone ?? '').trim().slice(0, 40),
      latitude: input.latitude,
      longitude: input.longitude,
      timestamp: new Date().toISOString(),
      acknowledgedAt: null,
      acknowledgedBy: null,
      dispatchReply: '',
      dispatchRepliedAt: null,
      dispatchRepliedBy: null,
    };
    const list = this.checkinsByHousehold.get(input.householdId) ?? [];
    list.unshift(rec);
    this.checkinsByHousehold.set(input.householdId, list);
    return rec;
  }

  async getCheckins(householdId: string, limit = 20): Promise<SafetyCheckinRecord[]> {
    return (this.checkinsByHousehold.get(householdId) ?? []).slice(0, limit);
  }

  async acknowledgeCheckin(
    id: string,
    acknowledgedBy: string,
    acknowledged?: boolean,
    dispatchReply?: string,
  ): Promise<SafetyCheckinRecord | null> {
    const cleanReply =
      typeof dispatchReply === 'string' && dispatchReply.trim().length > 0
        ? dispatchReply.trim().slice(0, 400)
        : null;
    for (const list of this.checkinsByHousehold.values()) {
      const found = list.find((c) => c.id === id);
      if (found) {
        if (acknowledged === true) {
          found.acknowledgedAt = new Date().toISOString();
          found.acknowledgedBy = acknowledgedBy;
        } else if (acknowledged === false) {
          found.acknowledgedAt = null;
          found.acknowledgedBy = null;
        }
        if (cleanReply) {
          found.dispatchReply = cleanReply;
          found.dispatchRepliedAt = new Date().toISOString();
          found.dispatchRepliedBy = acknowledgedBy;
        }
        return found;
      }
    }
    return null;
  }

  async resolveHouseholdActiveSos(
    householdId: string,
    resolvedBy: string,
  ): Promise<number> {
    const list = this.checkinsByHousehold.get(householdId) ?? [];
    const nowIso = new Date().toISOString();
    let count = 0;
    for (const c of list) {
      if (c.acknowledgedAt) continue;
      const st = c.status.toUpperCase();
      if (
        st.includes('ASSIST') ||
        st.includes('HELP') ||
        st.includes('SOS') ||
        st.includes('EVAC')
      ) {
        c.acknowledgedAt = nowIso;
        c.acknowledgedBy = resolvedBy;
        count++;
      }
    }
    return count;
  }

  async getShelters(householdId?: string | null): Promise<EvacuationCenterRecord[]> {
    return [...this.shelters.values()].filter(
      (s) => s.isOfficial || (householdId && s.createdByHouseholdId === householdId),
    );
  }

  async addShelter(
    householdId: string | null,
    shelter: EvacuationCenterRecord,
  ): Promise<EvacuationCenterRecord | null> {
    const existing = this.shelters.get(shelter.id);
    if (
      householdId !== null &&
      existing &&
      (existing.isOfficial || existing.createdByHouseholdId !== householdId)
    ) {
      return null;
    }
    const saved: EvacuationCenterRecord = {
      ...shelter,
      currentOccupancy: Math.max(0, Math.round(shelter.currentOccupancy ?? 0)),
      isOfficial: householdId === null ? Boolean(shelter.isOfficial) : false,
      createdByHouseholdId: householdId,
      updatedAt: new Date().toISOString(),
    };
    this.shelters.set(saved.id, saved);
    return saved;
  }

  async updateShelterStatus(
    id: string,
    patch: {
      isOpen?: boolean;
      capacityPeople?: number;
      currentOccupancy?: number;
      name?: string;
      address?: string;
      city?: string;
      latitude?: number;
      longitude?: number;
      contactPerson?: string;
      contactNumber?: string;
      facilities?: string;
    },
  ): Promise<EvacuationCenterRecord | null> {
    const existing = this.shelters.get(id);
    if (!existing) return null;
    if (patch.isOpen !== undefined) existing.isOpen = patch.isOpen;
    if (patch.capacityPeople !== undefined) existing.capacityPeople = patch.capacityPeople;
    if (patch.currentOccupancy !== undefined) {
      existing.currentOccupancy = Math.max(0, Math.round(patch.currentOccupancy));
    }
    if (patch.name !== undefined) existing.name = patch.name;
    if (patch.address !== undefined) existing.address = patch.address;
    if (patch.city !== undefined) existing.city = patch.city;
    if (patch.latitude !== undefined) existing.latitude = patch.latitude;
    if (patch.longitude !== undefined) existing.longitude = patch.longitude;
    if (patch.contactPerson !== undefined) existing.contactPerson = patch.contactPerson;
    if (patch.contactNumber !== undefined) existing.contactNumber = patch.contactNumber;
    if (patch.facilities !== undefined) existing.facilities = patch.facilities;
    existing.updatedAt = new Date().toISOString();
    return existing;
  }

  async deleteShelter(id: string): Promise<boolean> {
    return this.shelters.delete(id);
  }

  async deleteHouseholdShelter(householdId: string, id: string): Promise<boolean> {
    const existing = this.shelters.get(id);
    if (!existing || existing.isOfficial || existing.createdByHouseholdId !== householdId) {
      return false;
    }
    return this.shelters.delete(id);
  }

  async getAdvisories(activeOnly = false): Promise<DrrmAdvisoryRecord[]> {
    const list = [...this.advisories.values()]
      .filter((a) => !activeOnly || a.isActive)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return list.slice(0, activeOnly ? 20 : 50);
  }

  async createAdvisory(input: {
    title: string;
    message: string;
    severity: AdvisorySeverity;
    area: string;
    authorName: string;
  }): Promise<DrrmAdvisoryRecord> {
    const now = new Date().toISOString();
    const rec: DrrmAdvisoryRecord = {
      id: randomUUID(),
      title: input.title,
      message: input.message,
      severity: input.severity,
      area: input.area,
      authorName: input.authorName,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    };
    this.advisories.set(rec.id, rec);
    return rec;
  }

  async updateAdvisory(
    id: string,
    patch: {
      isActive?: boolean;
      title?: string;
      message?: string;
      severity?: AdvisorySeverity;
      area?: string;
    },
  ): Promise<DrrmAdvisoryRecord | null> {
    const existing = this.advisories.get(id);
    if (!existing) return null;
    if (patch.isActive !== undefined) existing.isActive = patch.isActive;
    if (patch.title !== undefined) existing.title = patch.title;
    if (patch.message !== undefined) existing.message = patch.message;
    if (patch.severity !== undefined) existing.severity = patch.severity;
    if (patch.area !== undefined) existing.area = patch.area;
    existing.updatedAt = new Date().toISOString();
    return existing;
  }

  async deleteAdvisory(id: string): Promise<boolean> {
    return this.advisories.delete(id);
  }

  async getTelemetryCache(cacheKey: string): Promise<TelemetryCacheRecord | null> {
    return this.telemetry.get(cacheKey) ?? null;
  }

  async setTelemetryCache(
    cacheKey: string,
    latitude: number,
    longitude: number,
    payload: Record<string, unknown>,
  ): Promise<void> {
    this.telemetry.set(cacheKey, {
      cacheKey,
      latitude,
      longitude,
      payload,
      fetchedAt: new Date().toISOString(),
    });
  }

  async createEvaluation(input: IsoEvaluationInput): Promise<IsoEvaluationRecord> {
    const rec: IsoEvaluationRecord = {
      ...input,
      respondentRole: normalizeRespondentRole(input.respondentRole),
      id: randomUUID(),
      createdAt: new Date().toISOString(),
    };
    this.evaluations.unshift(rec);
    return rec;
  }

  async getEvaluations(): Promise<IsoEvaluationRecord[]> {
    return [...this.evaluations];
  }

  async getAdminOverview(): Promise<AdminOverviewData> {
    const allShelters = [...this.shelters.values()];
    const openShelters = allShelters.filter((s) => s.isOpen).length;
    const allAdvisories = await this.getAdvisories(false);
    const activeAdvisories = allAdvisories.filter((a) => a.isActive).length;

    const householdUsers = [...this.users.values()].filter(
      (u) => u.role === 'household',
    );
    const accountCountByHh = new Map<string, number>();
    for (const u of householdUsers) {
      accountCountByHh.set(
        u.householdId,
        (accountCountByHh.get(u.householdId) ?? 0) + 1,
      );
    }

    const allCheckins: AdminCheckinItem[] = [];
    for (const [hhId, list] of this.checkinsByHousehold.entries()) {
      const hh = this.households.get(hhId);
      const hhName = hh?.name ?? 'Household';
      const hhPlan = hh?.plan ?? {};
      const hhAddress = String(hhPlan.homeAddress ?? '').trim().slice(0, 200);
      const rawContacts = Array.isArray(hhPlan.personalContacts)
        ? hhPlan.personalContacts
        : [];
      const firstContact =
        rawContacts.length > 0 && rawContacts[0] && typeof rawContacts[0] === 'object'
          ? (rawContacts[0] as Record<string, unknown>)
          : null;
      const contactPhone = String(firstContact?.phoneNumber ?? '').trim().slice(0, 40);
      for (const c of list) {
        const author = c.userId ? this.users.get(c.userId) : null;
        if (author && author.role === 'admin') continue;
        allCheckins.push({
          ...c,
          householdName: hhName,
          authorEmail: author?.email ?? '',
          homeAddress: hhAddress,
          contactPhone: (c.contactPhone || author?.phoneNumber || contactPhone)
            .trim()
            .slice(0, 40),
        });
      }
    }
    allCheckins.sort((a, b) => b.timestamp.localeCompare(a.timestamp));

    const checkinsNeedingHelp = allCheckins.filter((c) => {
      if (c.acknowledgedAt) return false;
      const st = c.status.toUpperCase();
      return st.includes('ASSIST') || st.includes('HELP');
    }).length;

    const realHouseholds = [...this.households.values()].filter(
      (h) => (accountCountByHh.get(h.id) ?? 0) > 0,
    );

    const households: AdminHouseholdSummary[] = realHouseholds
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
      .slice(0, 50)
      .map((h) => {
        const itemsMap = this.kitByHousehold.get(h.id) ?? new Map<string, KitItemRecord>();
        const activeItems = [...itemsMap.values()].filter((i) => !i.deleted);
        const manilaDayKey = (d: Date) =>
          new Date(d.getTime() + 8 * 60 * 60 * 1000).toISOString().slice(0, 10);
        const todayManila = manilaDayKey(new Date());
        const isExpiredItem = (i: KitItemRecord) => {
          if (!i.expirationDate) return false;
          const exp = new Date(i.expirationDate);
          if (Number.isNaN(exp.getTime())) return false;
          return manilaDayKey(exp) < todayManila;
        };
        const weightOf = (cat: number) =>
          cat === 0 || cat === 1 ? 3 : cat === 2 || cat === 3 || cat === 6 ? 2 : 1;

        let totalWeight = 0;
        let readyWeight = 0;
        let packedCount = 0;
        for (const i of activeItems) {
          const w = weightOf(i.category);
          totalWeight += w;
          if (!isExpiredItem(i)) {
            if (i.isPacked && i.quantity >= i.targetQuantity) {
              readyWeight += w;
              packedCount++;
            } else if (i.quantity > 0 && i.targetQuantity > 0) {
              readyWeight += w * Math.min(0.85, i.quantity / i.targetQuantity);
            }
          }
        }
        const itemCount = activeItems.length;
        const readinessPct =
          totalWeight > 0
            ? Number(((readyWeight / totalWeight) * 100).toFixed(1))
            : 0;
        const p = h.profile;
        const memberCount = Math.max(
          1,
          (p.adults || 0) + (p.children || 0) + (p.infants || 0) + (p.seniors || 0),
        );
        const hhAccounts = householdUsers
          .filter((u) => u.householdId === h.id)
          .sort((a, b) => a.createdAt.localeCompare(b.createdAt));
        const rawMembers = Array.isArray(h.plan.members) ? h.plan.members : [];
        const familyMembers = rawMembers
          .filter((m): m is Record<string, unknown> => Boolean(m && typeof m === 'object'))
          .slice(0, 15)
          .map((m) => ({
            name: String(m.name ?? '').trim().slice(0, 80),
            roleOrAge: String(m.roleOrAge ?? '').trim().slice(0, 60),
            bloodType: String(m.bloodType ?? 'Unknown').trim().slice(0, 16),
            medicalConditions: String(m.medicalConditions ?? 'None').trim().slice(0, 160),
          }))
          .filter((m) => m.name.length > 0);
        const rawContacts = Array.isArray(h.plan.personalContacts)
          ? h.plan.personalContacts
          : [];
        const emergencyContacts = rawContacts
          .filter((ct): ct is Record<string, unknown> => Boolean(ct && typeof ct === 'object'))
          .slice(0, 10)
          .map((ct) => ({
            name: String(ct.name ?? '').trim().slice(0, 80),
            relationship: String(ct.agencyOrRelationship ?? ct.relationship ?? '')
              .trim()
              .slice(0, 60),
            phoneNumber: String(ct.phoneNumber ?? '').trim().slice(0, 40),
          }))
          .filter((ct) => ct.phoneNumber.length > 0);
        return {
          id: h.id,
          name: h.name,
          inviteCode: h.inviteCode,
          accountCount: accountCountByHh.get(h.id) ?? 1,
          memberCount,
          itemCount,
          packedCount,
          readinessPct,
          updatedAt: h.updatedAt,
          profile: p,
          homeAddress: String(h.plan.homeAddress ?? '').trim().slice(0, 200),
          primaryMeetingPoint: String(h.plan.primaryMeetingPoint ?? ''),
          secondaryMeetingPoint: String(
            h.plan.secondaryEvacuationSite ?? h.plan.secondaryMeetingPoint ?? '',
          ),
          memberEmails: hhAccounts.map((u) => u.email),
          accounts: hhAccounts.map((u) => ({
            id: u.id,
            fullName: u.fullName,
            email: u.email,
            phoneNumber: u.phoneNumber ?? '',
            createdAt: u.createdAt,
          })),
          familyMembers,
          emergencyContacts,
        };
      });

    const allKitRequests = [...this.kitAssistanceRequests.values()]
      .map((kr) => ({
        ...kr,
        householdName: this.households.get(kr.householdId)?.name ?? 'Household',
      }))
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    const pendingKitAssistance = allKitRequests.filter(
      (kr) =>
        kr.status === 'pending' ||
        kr.status === 'approved' ||
        kr.status === 'ready_for_pickup',
    ).length;

    return {
      counts: {
        households: realHouseholds.length,
        users: householdUsers.length,
        openShelters,
        totalShelters: allShelters.length,
        checkinsTotal: allCheckins.length,
        checkinsNeedingHelp,
        evaluationsTotal: this.evaluations.length,
        activeAdvisories,
        pendingKitAssistance,
      },
      households,
      recentCheckins: allCheckins.slice(0, 50),
      shelters: allShelters,
      advisories: allAdvisories,
      floodCorridors: await this.getFloodCorridors(),
      kitAssistanceRequests: allKitRequests.slice(0, 50),
      auditLogs: this.auditLogs.slice(0, 60),
      systemHealth: {
        databaseConnected: true,
        dbLatencyMs: 1,
        pgVersion: 'in-memory',
        rlsEnabledTables: 15,
        totalTables: 15,
        pushSubscribersCount: this.pushSubscriptions.size,
        rateLimitActive: true,
        auditLogCount: this.auditLogs.length,
        serverTime: new Date().toISOString(),
      },
    };
  }

  async getOrCreateVapidKeys(): Promise<VapidKeyPair> {
    const envPub = getEnv('VAPID_PUBLIC_KEY')?.trim();
    const envPriv = getEnv('VAPID_PRIVATE_KEY')?.trim();
    if (envPub && envPriv) {
      return { publicKey: envPub, privateKey: envPriv };
    }
    if (!this.vapidKeys) {
      this.vapidKeys = generateVapidKeyPair();
    }
    return this.vapidKeys;
  }

  async upsertPushSubscription(sub: {
    endpoint: string;
    p256dh: string;
    auth: string;
    userId: string | null;
  }): Promise<PushSubscriptionRecord> {
    const now = new Date().toISOString();
    const existing = this.pushSubscriptions.get(sub.endpoint);
    const record: PushSubscriptionRecord = {
      endpoint: sub.endpoint,
      p256dh: sub.p256dh,
      auth: sub.auth,
      userId: sub.userId ?? existing?.userId ?? null,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    };
    this.pushSubscriptions.set(sub.endpoint, record);
    return record;
  }

  async deletePushSubscription(endpoint: string): Promise<boolean> {
    return this.pushSubscriptions.delete(endpoint);
  }

  async getPushSubscriptions(
    limit = 200,
    offset = 0,
  ): Promise<PushSubscriptionRecord[]> {
    const safeLimit = Math.max(1, Math.min(1000, Math.round(limit)));
    const safeOffset = Math.max(0, Math.round(offset));
    return [...this.pushSubscriptions.values()]
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
      .slice(safeOffset, safeOffset + safeLimit);
  }

  async getHouseholdAndAdminPushSubscriptions(
    householdId: string,
    excludeUserId: string | null,
  ): Promise<PushSubscriptionRecord[]> {
    const targetUserIds = new Set<string>();
    for (const u of this.users.values()) {
      if (u.role === 'admin') {
        targetUserIds.add(u.id);
      } else if (u.householdId === householdId && u.id !== excludeUserId) {
        targetUserIds.add(u.id);
      }
    }
    return [...this.pushSubscriptions.values()]
      .filter((s) => s.userId != null && targetUserIds.has(s.userId))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }

  async getHouseholdPushSubscriptions(
    householdId: string,
  ): Promise<PushSubscriptionRecord[]> {
    const targetUserIds = new Set<string>();
    for (const u of this.users.values()) {
      if (u.role === 'household' && u.householdId === householdId) {
        targetUserIds.add(u.id);
      }
    }
    return [...this.pushSubscriptions.values()]
      .filter((s) => s.userId != null && targetUserIds.has(s.userId))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }

  async getFloodCorridors(): Promise<FloodCorridorRecord[]> {
    return [...this.floodCorridors.values()].sort((a, b) =>
      a.corridor.localeCompare(b.corridor),
    );
  }

  async updateFloodCorridor(
    id: string,
    patch: {
      status?: FloodCorridorStatus;
      notes?: string;
      updatedBy?: string;
    },
  ): Promise<FloodCorridorRecord | null> {
    const existing = this.floodCorridors.get(id);
    if (!existing) return null;
    if (patch.status !== undefined) existing.status = patch.status;
    if (patch.notes !== undefined) existing.notes = patch.notes;
    if (patch.updatedBy !== undefined) existing.updatedBy = patch.updatedBy;
    existing.updatedAt = new Date().toISOString();
    return existing;
  }

  async checkRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult> {
    const now = Date.now();
    if (this.rateLimits.size > 500) {
      const cutoff = now - 24 * 60 * 60 * 1000;
      for (const [k, v] of this.rateLimits.entries()) {
        if (v.windowStartMs < cutoff) this.rateLimits.delete(k);
      }
    }
    const existing = this.rateLimits.get(key);
    if (!existing || now - existing.windowStartMs >= windowMs) {
      this.rateLimits.set(key, { count: 1, windowStartMs: now });
      return {
        allowed: 1 <= maxRequests,
        remaining: Math.max(0, maxRequests - 1),
        retryAfterSeconds: 0,
      };
    }
    existing.count += 1;
    const allowed = existing.count <= maxRequests;
    const retryAfterSeconds = allowed
      ? 0
      : Math.max(1, Math.ceil((existing.windowStartMs + windowMs - now) / 1000));
    return {
      allowed,
      remaining: Math.max(0, maxRequests - existing.count),
      retryAfterSeconds,
    };
  }

  async peekRateLimit(
    key: string,
    maxRequests: number,
    windowMs: number,
  ): Promise<RateLimitResult> {
    const now = Date.now();
    const existing = this.rateLimits.get(key);
    if (!existing || now - existing.windowStartMs >= windowMs) {
      return { allowed: true, remaining: maxRequests, retryAfterSeconds: 0 };
    }
    const allowed = existing.count < maxRequests;
    const retryAfterSeconds = allowed
      ? 0
      : Math.max(1, Math.ceil((existing.windowStartMs + windowMs - now) / 1000));
    return {
      allowed,
      remaining: Math.max(0, maxRequests - existing.count),
      retryAfterSeconds,
    };
  }

  async recordAdminAudit(input: {
    actorName: string;
    actorEmail: string;
    action: string;
    targetType: string;
    targetId: string;
    summary: string;
  }): Promise<AdminAuditLogRecord> {
    const rec: AdminAuditLogRecord = {
      id: randomUUID(),
      actorName: input.actorName.slice(0, 100),
      actorEmail: input.actorEmail.slice(0, 160),
      action: input.action.slice(0, 60),
      targetType: input.targetType.slice(0, 40),
      targetId: input.targetId.slice(0, 120),
      summary: input.summary.slice(0, 400),
      createdAt: new Date().toISOString(),
    };
    this.auditLogs.unshift(rec);
    return rec;
  }

  async getAdminAuditLogs(limit = 100): Promise<AdminAuditLogRecord[]> {
    const safeLimit = Math.max(1, Math.min(500, Math.round(limit)));
    return this.auditLogs.slice(0, safeLimit);
  }

  async createVoiceCall(input: {
    householdId: string;
    callerName: string;
    callerRole: UserRole;
    callerUserId: string | null;
    offer: RtcSessionDescriptionData;
  }): Promise<VoiceCallRecord> {
    const now = new Date().toISOString();
    for (const existing of this.voiceCalls.values()) {
      if (existing.householdId === input.householdId && existing.status === 'ringing') {
        existing.status = 'missed';
        existing.endedAt = now;
        existing.updatedAt = now;
      }
    }
    const rec: VoiceCallRecord = {
      id: randomUUID(),
      householdId: input.householdId,
      callerName: input.callerName.slice(0, 100),
      callerRole: input.callerRole,
      callerUserId: input.callerUserId,
      status: 'ringing',
      offer: input.offer,
      answer: null,
      callerCandidates: [],
      calleeCandidates: [],
      answeredBy: null,
      createdAt: now,
      updatedAt: now,
      endedAt: null,
    };
    this.voiceCalls.set(rec.id, rec);
    return { ...rec };
  }

  async getVoiceCallById(id: string): Promise<VoiceCallRecord | null> {
    const rec = this.voiceCalls.get(id);
    return rec ? { ...rec } : null;
  }

  async getIncomingVoiceCallForHousehold(
    householdId: string,
    maxAgeSeconds = 90,
  ): Promise<VoiceCallRecord | null> {
    const cutoff = Date.now() - Math.max(15, Math.min(300, maxAgeSeconds)) * 1000;
    const matches = Array.from(this.voiceCalls.values())
      .filter(
        (c) =>
          c.householdId === householdId &&
          c.status === 'ringing' &&
          new Date(c.createdAt).getTime() >= cutoff,
      )
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return matches.length > 0 ? { ...matches[0] } : null;
  }

  async answerVoiceCall(
    id: string,
    answer: RtcSessionDescriptionData,
    answeredBy: string,
  ): Promise<VoiceCallRecord | null> {
    const rec = this.voiceCalls.get(id);
    if (!rec || rec.status !== 'ringing') return null;
    rec.status = 'connected';
    rec.answer = answer;
    rec.answeredBy = answeredBy.slice(0, 100);
    rec.updatedAt = new Date().toISOString();
    return { ...rec };
  }

  async appendVoiceCallIceCandidates(
    id: string,
    side: 'caller' | 'callee',
    candidates: RtcIceCandidateData[],
  ): Promise<VoiceCallRecord | null> {
    const rec = this.voiceCalls.get(id);
    if (!rec || (rec.status !== 'ringing' && rec.status !== 'connected')) {
      return null;
    }
    if (side === 'caller') {
      rec.callerCandidates = [...rec.callerCandidates, ...candidates].slice(0, 40);
    } else {
      rec.calleeCandidates = [...rec.calleeCandidates, ...candidates].slice(0, 40);
    }
    rec.updatedAt = new Date().toISOString();
    return { ...rec };
  }

  async endVoiceCall(
    id: string,
    reason: Extract<VoiceCallStatus, 'ended' | 'declined' | 'missed'>,
  ): Promise<VoiceCallRecord | null> {
    const rec = this.voiceCalls.get(id);
    if (!rec) return null;
    const now = new Date().toISOString();
    if (rec.status === 'ringing' || rec.status === 'connected') {
      rec.status = reason;
    }
    rec.endedAt = rec.endedAt ?? now;
    rec.updatedAt = now;
    return { ...rec };
  }

  async createKitAssistanceRequest(input: {
    householdId: string;
    userId: string | null;
    requesterName: string;
    contactPhone: string;
    district: string;
    barangay: string;
    budgetTier: string;
    requestedItems: string[];
    notes: string;
  }): Promise<KitAssistanceRequestRecord> {
    const now = new Date().toISOString();
    const rec: KitAssistanceRequestRecord = {
      id: randomUUID(),
      householdId: input.householdId,
      userId: input.userId,
      requesterName: input.requesterName.slice(0, 100),
      contactPhone: input.contactPhone.slice(0, 40),
      district: input.district.slice(0, 80),
      barangay: input.barangay.slice(0, 120),
      budgetTier: input.budgetTier.slice(0, 32),
      requestedItems: input.requestedItems.slice(0, 25),
      notes: input.notes.slice(0, 500),
      status: 'pending',
      lguReply: '',
      handledBy: null,
      createdAt: now,
      updatedAt: now,
    };
    this.kitAssistanceRequests.set(rec.id, rec);
    return { ...rec };
  }

  async getKitAssistanceRequestsForHousehold(
    householdId: string,
    limit = 20,
  ): Promise<KitAssistanceRequestRecord[]> {
    const safeLimit = Math.max(1, Math.min(50, Math.round(limit)));
    return [...this.kitAssistanceRequests.values()]
      .filter((r) => r.householdId === householdId)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
      .slice(0, safeLimit)
      .map((r) => ({ ...r }));
  }

  async updateKitAssistanceRequest(
    id: string,
    patch: {
      status: KitAssistanceStatus;
      lguReply: string;
      handledBy: string;
    },
  ): Promise<KitAssistanceRequestRecord | null> {
    const rec = this.kitAssistanceRequests.get(id);
    if (!rec) return null;
    rec.status = patch.status;
    rec.lguReply = patch.lguReply.slice(0, 500);
    rec.handledBy = patch.handledBy.slice(0, 100);
    rec.updatedAt = new Date().toISOString();
    return { ...rec };
  }
}

let cachedPgStore: PostgresStore | null = null;
export function getPostgresStore(): PostgresStore {
  if (!cachedPgStore) cachedPgStore = new PostgresStore();
  return cachedPgStore;
}
