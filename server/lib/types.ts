export type UserRole = 'household' | 'admin';

export type KitBudgetTierValue = 'budget' | 'standard' | 'comprehensive';

export interface HouseholdProfileData {
  adults: number;
  children: number;
  infants: number;
  seniors: number;
  pets: number;
  isFloodProne: boolean;
  isEarthquakeZone: boolean;
  hasChronicMedicalNeeds: boolean;
  budgetTier?: KitBudgetTierValue;
}

export interface HouseholdRecord {
  id: string;
  name: string;
  inviteCode: string;
  profile: HouseholdProfileData;
  expiryAlertDays: number;
  plan: Record<string, unknown>;
  createdAt: string;
  updatedAt: string;
}

export interface UserRecord {
  id: string;
  email: string;
  passwordHash: string;
  fullName: string;
  phoneNumber: string;
  role: UserRole;
  householdId: string;
  passwordResetCodeHash?: string | null;
  passwordResetExpiresAt?: string | null;
  passwordResetAttempts?: number;
  passwordResetSentAt?: string | null;
  tokenVersion: number;
  createdAt: string;
}

export interface KitItemRecord {
  id: string;
  name: string;
  category: number;
  quantity: number;
  targetQuantity: number;
  unit: string;
  expirationDate: string | null;
  isPacked: boolean;
  notes: string;
  lastUpdated: string;
  deleted?: boolean;
}

export interface SafetyCheckinRecord {
  id: string;
  householdId: string;
  userId: string | null;
  authorName: string;
  status: string;
  note: string;
  contactPhone: string;
  latitude: number | null;
  longitude: number | null;
  timestamp: string;
  acknowledgedAt: string | null;
  acknowledgedBy: string | null;
  dispatchReply: string;
  dispatchRepliedAt: string | null;
  dispatchRepliedBy: string | null;
}

export type AdvisorySeverity = 'info' | 'warning' | 'critical';

export interface DrrmAdvisoryRecord {
  id: string;
  title: string;
  message: string;
  severity: AdvisorySeverity;
  area: string;
  authorName: string;
  isActive: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface EvacuationCenterRecord {
  id: string;
  name: string;
  address: string;
  city: string;
  latitude: number;
  longitude: number;
  contactPerson: string;
  contactNumber: string;
  capacityPeople: number;
  currentOccupancy: number;
  isOpen: boolean;
  facilities: string;
  isOfficial: boolean;
  createdByHouseholdId?: string | null;
  updatedAt?: string;
}

export type FloodCorridorStatus =
  | 'passable'
  | 'gutter_deep'
  | 'knee_deep'
  | 'impassable';

export interface FloodCorridorRecord {
  id: string;
  corridor: string;
  district: string;
  nearestShelter: string;
  status: FloodCorridorStatus;
  notes: string;
  updatedBy: string;
  updatedAt: string;
}

export interface HouseholdMemberInfo {
  id: string;
  fullName: string;
  email: string;
  phoneNumber: string;
  role: UserRole;
  createdAt: string;
}

export interface RateLimitResult {
  allowed: boolean;
  remaining: number;
  retryAfterSeconds: number;
}

export interface TelemetryCacheRecord {
  cacheKey: string;
  latitude: number;
  longitude: number;
  payload: Record<string, unknown>;
  fetchedAt: string;
}

export type RespondentRole = 'resident' | 'drrm' | 'it_expert' | 'other';

export interface IsoEvaluationInput {
  householdId: string | null;
  respondentLabel: string;
  respondentRole?: RespondentRole;
  platform: string;
  functionalityScore: number;
  usabilityScore: number;
  reliabilityScore: number;
  effectivenessScore: number;
  readinessPercentage: number;
  rawCompletionPercentage: number;
  comments: string;
}

export interface IsoEvaluationRecord extends IsoEvaluationInput {
  id: string;
  respondentRole: RespondentRole;
  createdAt: string;
}

export interface AdminAuditLogRecord {
  id: string;
  actorName: string;
  actorEmail: string;
  action: string;
  targetType: string;
  targetId: string;
  summary: string;
  createdAt: string;
}

export interface SystemHealthSnapshot {
  databaseConnected: boolean;
  dbLatencyMs: number;
  pgVersion: string;
  rlsEnabledTables: number;
  totalTables: number;
  pushSubscribersCount: number;
  rateLimitActive: boolean;
  auditLogCount: number;
  serverTime: string;
}

export interface SyncBundle {
  household: HouseholdRecord;
  kitItems: KitItemRecord[];
  checkins: SafetyCheckinRecord[];
  shelters: EvacuationCenterRecord[];
}

export interface AdminHouseholdMemberAccount {
  id: string;
  fullName: string;
  email: string;
  phoneNumber: string;
  createdAt: string;
}

export interface AdminFamilyMedicalMember {
  name: string;
  roleOrAge: string;
  bloodType: string;
  medicalConditions: string;
}

export interface AdminPersonalContact {
  name: string;
  relationship: string;
  phoneNumber: string;
}

export interface AdminHouseholdSummary {
  id: string;
  name: string;
  inviteCode: string;
  accountCount: number;
  memberCount: number;
  itemCount: number;
  packedCount: number;
  readinessPct: number;
  updatedAt: string;
  profile: HouseholdProfileData;
  homeAddress: string;
  primaryMeetingPoint: string;
  secondaryMeetingPoint: string;
  memberEmails?: string[];
  accounts: AdminHouseholdMemberAccount[];
  familyMembers: AdminFamilyMedicalMember[];
  emergencyContacts: AdminPersonalContact[];
}

export interface AdminCheckinItem extends SafetyCheckinRecord {
  householdName: string;
  authorEmail: string;
  homeAddress: string;
  contactPhone: string;
}

export interface VapidKeyPair {
  publicKey: string;
  privateKey: string;
}

export interface PushSubscriptionRecord {
  endpoint: string;
  p256dh: string;
  auth: string;
  userId: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface AdminOverviewData {
  counts: {
    households: number;
    users: number;
    openShelters: number;
    totalShelters: number;
    checkinsTotal: number;
    checkinsNeedingHelp: number;
    evaluationsTotal: number;
    activeAdvisories: number;
    pendingKitAssistance: number;
  };
  households: AdminHouseholdSummary[];
  recentCheckins: AdminCheckinItem[];
  shelters: EvacuationCenterRecord[];
  advisories: DrrmAdvisoryRecord[];
  floodCorridors: FloodCorridorRecord[];
  kitAssistanceRequests: KitAssistanceRequestRecord[];
  auditLogs: AdminAuditLogRecord[];
  systemHealth: SystemHealthSnapshot;
}

export type KitAssistanceStatus =
  | 'pending'
  | 'approved'
  | 'ready_for_pickup'
  | 'fulfilled'
  | 'declined';

export interface KitAssistanceRequestRecord {
  id: string;
  householdId: string;
  householdName?: string;
  userId: string | null;
  requesterName: string;
  contactPhone: string;
  district: string;
  barangay: string;
  budgetTier: string;
  requestedItems: string[];
  notes: string;
  status: KitAssistanceStatus;
  lguReply: string;
  handledBy: string | null;
  createdAt: string;
  updatedAt: string;
}

export type VoiceCallStatus =
  | 'ringing'
  | 'connected'
  | 'ended'
  | 'declined'
  | 'missed';

export interface RtcSessionDescriptionData {
  type: 'offer' | 'answer';
  sdp: string;
}

export interface RtcIceCandidateData {
  candidate: string;
  sdpMid?: string | null;
  sdpMLineIndex?: number | null;
}

export interface VoiceCallRecord {
  id: string;
  householdId: string;
  callerName: string;
  callerRole: UserRole;
  callerUserId: string | null;
  status: VoiceCallStatus;
  offer: RtcSessionDescriptionData;
  answer: RtcSessionDescriptionData | null;
  callerCandidates: RtcIceCandidateData[];
  calleeCandidates: RtcIceCandidateData[];
  answeredBy: string | null;
  createdAt: string;
  updatedAt: string;
  endedAt: string | null;
}
