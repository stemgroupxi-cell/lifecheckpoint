import postgres from 'postgres';
import { getRequiredEnv } from './env.js';

export type SqlClient = ReturnType<typeof postgres>;

let sqlInstance: SqlClient | null = null;
let schemaReadyPromise: Promise<void> | null = null;
let schemaVerified = false;
let lastHealthyAt = 0;
let livenessPromise: Promise<void> | null = null;

const STALE_IDLE_MS = 4_000;
const PROBE_TIMEOUT_MS = 2_500;

export function resetSql(): void {
  const stale = sqlInstance;
  sqlInstance = null;
  lastHealthyAt = 0;
  if (!schemaVerified) {
    schemaReadyPromise = null;
  }
  if (stale) {
    stale.end({ timeout: 1 }).catch(() => {});
  }
}

export function getSql(): SqlClient {
  if (!sqlInstance) {
    const connectionString = getRequiredEnv('SUPABASE_DB_URL', ['DATABASE_URL']);
    const isLocal =
      connectionString.includes('localhost') || connectionString.includes('127.0.0.1');

    sqlInstance = postgres(connectionString, {
      ssl: isLocal ? false : 'require',
      max: 5,
      idle_timeout: 10,
      max_lifetime: 120,
      connect_timeout: 8,
      keep_alive: 15,
      prepare: false,
      fetch_types: false,
    });
    lastHealthyAt = Date.now();
  }
  return sqlInstance;
}

export async function ensureSchema(): Promise<SqlClient> {
  const now = Date.now();

  // On Vercel Fluid Compute, warm containers can be frozen between invocations while
  // Supabase's pooler or NAT drops idle TCP sockets. Probe once after >4s idle and
  // immediately recycle the pool if half-open so the incoming request succeeds cleanly.
  if (sqlInstance && schemaVerified && now - lastHealthyAt > STALE_IDLE_MS) {
    if (!livenessPromise) {
      const candidate = sqlInstance;
      livenessPromise = (async () => {
        let timer: ReturnType<typeof setTimeout> | undefined;
        try {
          const probe = candidate`SELECT 1`;
          probe.catch(() => {});
          await Promise.race([
            probe,
            new Promise<never>((_, reject) => {
              timer = setTimeout(
                () => reject(new Error('Database liveness probe timed out')),
                PROBE_TIMEOUT_MS,
              );
            }),
          ]);
          lastHealthyAt = Date.now();
        } catch (err) {
          console.warn('[LifeCheckpoint DB] Recycling stale pool after failed probe:', err);
          if (sqlInstance === candidate) {
            resetSql();
          }
        } finally {
          if (timer) clearTimeout(timer);
          livenessPromise = null;
        }
      })();
    }
    await livenessPromise;
  }

  const sql = getSql();
  if (!schemaVerified) {
    if (!schemaReadyPromise) {
      schemaReadyPromise = (async () => {
        const fastCheck = await sql`
          SELECT
            to_regclass('public.drrm_advisories') AS ready,
            to_regclass('public.push_subscriptions') AS has_push_tables,
            to_regclass('public.flood_corridors') AS has_flood_corridors,
            to_regclass('public.api_rate_limits') AS has_rate_limits,
            to_regclass('public.admin_audit_logs') AS has_audit_logs,
            to_regclass('public.voice_calls') AS has_voice_calls,
            to_regclass('public.kit_assistance_requests') AS has_kit_assistance,
            EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'users'
                AND column_name = 'token_version'
            ) AS has_auth_hardening_cols,
            EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'evacuation_centers'
                AND column_name = 'current_occupancy'
            ) AS has_occupancy_col,
            EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'iso_evaluations'
                AND column_name = 'respondent_role'
            ) AS has_eval_role_col,
            EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'safety_checkins'
                AND column_name = 'dispatch_reply'
            ) AS has_checkin_dispatch_cols,
            EXISTS (
              SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'users'
                AND column_name = 'phone_number'
            ) AS has_user_phone_col
        `;

        const c0 = fastCheck[0];
        const allReady = Boolean(
          c0?.ready &&
          c0?.has_push_tables &&
          c0?.has_flood_corridors &&
          c0?.has_rate_limits &&
          c0?.has_audit_logs &&
          c0?.has_voice_calls &&
          c0?.has_kit_assistance &&
          c0?.has_auth_hardening_cols &&
          c0?.has_occupancy_col &&
          c0?.has_eval_role_col &&
          c0?.has_checkin_dispatch_cols &&
          c0?.has_user_phone_col,
        );

        if (!allReady) {
          // Serialize DDL across concurrent serverless cold starts via transaction advisory lock
          await sql.begin(async (tx) => {
            const q = tx as unknown as SqlClient;
            await q`SELECT pg_advisory_xact_lock(48291037)`;
            const check = await q`
              SELECT
                to_regclass('public.drrm_advisories') AS ready,
                to_regclass('public.push_subscriptions') AS has_push_tables,
                to_regclass('public.flood_corridors') AS has_flood_corridors,
                to_regclass('public.api_rate_limits') AS has_rate_limits,
                to_regclass('public.admin_audit_logs') AS has_audit_logs,
                to_regclass('public.voice_calls') AS has_voice_calls,
                to_regclass('public.kit_assistance_requests') AS has_kit_assistance,
                EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'users'
                    AND column_name = 'token_version'
                ) AS has_auth_hardening_cols,
                EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'evacuation_centers'
                    AND column_name = 'current_occupancy'
                ) AS has_occupancy_col,
                EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'iso_evaluations'
                    AND column_name = 'respondent_role'
                ) AS has_eval_role_col,
                EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'safety_checkins'
                    AND column_name = 'dispatch_reply'
                ) AS has_checkin_dispatch_cols,
                EXISTS (
                  SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'users'
                    AND column_name = 'phone_number'
                ) AS has_user_phone_col
            `;
            if (!check[0]?.ready) {
              await runBootstrap(q);
            } else {
              if (!check[0]?.has_auth_hardening_cols) {
                await q`
                  ALTER TABLE users
                    ADD COLUMN IF NOT EXISTS password_reset_code_hash TEXT NULL,
                    ADD COLUMN IF NOT EXISTS password_reset_expires_at TIMESTAMPTZ NULL,
                    ADD COLUMN IF NOT EXISTS password_reset_attempts INTEGER NOT NULL DEFAULT 0,
                    ADD COLUMN IF NOT EXISTS password_reset_sent_at TIMESTAMPTZ NULL,
                    ADD COLUMN IF NOT EXISTS phone_number TEXT NOT NULL DEFAULT '',
      ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1
                `;
              }
              if (!check[0]?.has_occupancy_col) {
                await q`
                  ALTER TABLE evacuation_centers
                    ADD COLUMN IF NOT EXISTS current_occupancy INTEGER NOT NULL DEFAULT 0 CHECK (current_occupancy >= 0)
                `;
              }
              if (!check[0]?.has_eval_role_col) {
                await q`
                  ALTER TABLE iso_evaluations
                    ADD COLUMN IF NOT EXISTS respondent_role TEXT NOT NULL DEFAULT 'resident'
                `;
              }
              if (!check[0]?.has_checkin_dispatch_cols) {
                await q`
                  ALTER TABLE safety_checkins
                    ADD COLUMN IF NOT EXISTS contact_phone TEXT NOT NULL DEFAULT '',
                    ADD COLUMN IF NOT EXISTS dispatch_reply TEXT NOT NULL DEFAULT '',
                    ADD COLUMN IF NOT EXISTS dispatch_replied_at TIMESTAMPTZ NULL,
                    ADD COLUMN IF NOT EXISTS dispatch_replied_by TEXT NULL
                `;
              }
              if (!check[0]?.has_user_phone_col) {
                await q`
                  ALTER TABLE users
                    ADD COLUMN IF NOT EXISTS phone_number TEXT NOT NULL DEFAULT ''
                `;
              }
              if (!check[0]?.has_push_tables) {
                await ensurePushTables(q);
              } else {
                await q`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user ON push_subscriptions (user_id)`;
                await q`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_updated ON push_subscriptions (updated_at DESC)`;
              }
              if (!check[0]?.has_flood_corridors) {
                await ensureFloodCorridorsTable(q);
              }
              if (!check[0]?.has_rate_limits) {
                await ensureRateLimitsTable(q);
              }
              if (!check[0]?.has_audit_logs) {
                await ensureAdminAuditTable(q);
              }
              if (!check[0]?.has_voice_calls) {
                await ensureVoiceCallsTable(q);
              }
              if (!check[0]?.has_kit_assistance) {
                await ensureKitAssistanceTable(q);
              }
              await syncOfficialShelterCoordinates(q);
            }
          });
        } else {
          await syncOfficialShelterCoordinates(sql);
        }
        schemaVerified = true;
        lastHealthyAt = Date.now();
      })().catch((err) => {
        schemaReadyPromise = null;
        resetSql();
        throw err;
      });
    }
    await schemaReadyPromise;
  } else {
    lastHealthyAt = Date.now();
  }
  return sql;
}

async function syncOfficialShelterCoordinates(sql: SqlClient): Promise<void> {
  // Tighten legacy approximate seed coordinates to verified OSM building locations
  // without overwriting occupancy, open status, or manually relocated pins.
  await sql`
    UPDATE evacuation_centers AS ec
    SET
      latitude = v.new_lat,
      longitude = v.new_lng,
      updated_at = NOW()
    FROM (
      VALUES
        ('manila_rizal_memorial', 14.5633::double precision, 120.9922::double precision, 14.5634::double precision, 120.9920::double precision),
        ('manila_paco_arena', 14.5794::double precision, 120.9936::double precision, 14.5810::double precision, 120.9943::double precision),
        ('manila_delpan_complex', 14.5988::double precision, 120.9647::double precision, 14.5986::double precision, 120.9659::double precision),
        ('manila_baseco_center', 14.5889::double precision, 120.9622::double precision, 14.5903::double precision, 120.9592::double precision),
        ('manila_san_andres_complex', 14.5701::double precision, 120.9918::double precision, 14.5690::double precision, 120.9877::double precision),
        ('manila_paraiso_complex', 14.5661::double precision, 120.9896::double precision, 14.5662::double precision, 120.9893::double precision),
        ('manila_dapitan_complex', 14.6158::double precision, 120.9950::double precision, 14.6179::double precision, 120.9960::double precision),
        ('manila_patricia_complex', 14.6260::double precision, 120.9735::double precision, 14.6343::double precision, 120.9741::double precision)
    ) AS v(id, old_lat, old_lng, new_lat, new_lng)
    WHERE ec.id = v.id
      AND ec.is_official = TRUE
      AND ABS(ec.latitude - v.old_lat) < 0.0002
      AND ABS(ec.longitude - v.old_lng) < 0.0002
  `;
}

async function safeRevokeTable(sql: SqlClient, tableName: string): Promise<void> {
  await sql.unsafe(
    `DO $$ BEGIN REVOKE ALL ON TABLE ${tableName} FROM anon, authenticated; EXCEPTION WHEN undefined_object THEN NULL; END $$;`,
  );
}

async function ensurePushTables(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS push_vapid_keys (
      id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
      public_key TEXT NOT NULL,
      private_key TEXT NOT NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS push_subscriptions (
      endpoint TEXT PRIMARY KEY,
      p256dh TEXT NOT NULL,
      auth TEXT NOT NULL,
      user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`ALTER TABLE push_vapid_keys ENABLE ROW LEVEL SECURITY`;
  await sql`ALTER TABLE push_subscriptions ENABLE ROW LEVEL SECURITY`;
  await sql`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user ON push_subscriptions (user_id)`;
  await sql`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_updated ON push_subscriptions (updated_at DESC)`;
  await safeRevokeTable(sql, 'push_vapid_keys');
  await safeRevokeTable(sql, 'push_subscriptions');
}

async function ensureFloodCorridorsTable(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS flood_corridors (
      id TEXT PRIMARY KEY,
      corridor TEXT NOT NULL,
      district TEXT NOT NULL,
      nearest_shelter TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'passable' CHECK (status IN ('passable', 'gutter_deep', 'knee_deep', 'impassable')),
      notes TEXT NOT NULL DEFAULT '',
      updated_by TEXT NOT NULL DEFAULT 'Manila DRRMO',
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;
  await sql`ALTER TABLE flood_corridors ENABLE ROW LEVEL SECURITY`;
  await safeRevokeTable(sql, 'flood_corridors');
  await sql`
    INSERT INTO flood_corridors (id, corridor, district, nearest_shelter, status, notes, updated_by) VALUES
      ('manila_espana_dapitan', 'España Blvd & Dapitan St.', 'Sampaloc', 'Dapitan Sports Complex', 'passable', 'All lanes passable to all types of vehicles.', 'Manila DRRMO'),
      ('manila_taft_un_quirino', 'Taft Ave., UN Ave. & Quirino Ave.', 'Ermita / Malate', 'Rizal Memorial / Paraiso Complex', 'passable', 'Roadway clear and passable.', 'Manila DRRMO'),
      ('manila_pedro_gil_paco', 'Pedro Gil, Quirino & San Andres', 'Paco / San Andres', 'Paco Arena / San Andres Complex', 'passable', 'Normal drainage flow.', 'Manila DRRMO'),
      ('manila_rizal_delpan_tondo', 'Rizal Ave., Delpan & Gagalangin', 'Tondo / San Nicolas', 'Delpan / Patricia Sports Complex', 'passable', 'Passable to all vehicles.', 'Manila DRRMO'),
      ('manila_baseco_roxas', 'Baseco Compound & Roxas Blvd.', 'Port Area', 'Baseco Evacuation Center', 'passable', 'Coastal monitoring normal.', 'Manila DRRMO')
    ON CONFLICT (id) DO NOTHING
  `;
}

async function ensureRateLimitsTable(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS api_rate_limits (
      rate_key TEXT PRIMARY KEY,
      window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      hit_count INTEGER NOT NULL DEFAULT 1
    )
  `;
  await sql`CREATE INDEX IF NOT EXISTS idx_api_rate_limits_window ON api_rate_limits (window_start)`;
  await sql`ALTER TABLE api_rate_limits ENABLE ROW LEVEL SECURITY`;
  await safeRevokeTable(sql, 'api_rate_limits');
}

async function ensureAdminAuditTable(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS admin_audit_logs (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      actor_name TEXT NOT NULL DEFAULT 'DRRM Admin',
      actor_email TEXT NOT NULL DEFAULT '',
      action TEXT NOT NULL,
      target_type TEXT NOT NULL,
      target_id TEXT NOT NULL DEFAULT '',
      summary TEXT NOT NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;
  await sql`CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_created ON admin_audit_logs (created_at DESC)`;
  await sql`ALTER TABLE admin_audit_logs ENABLE ROW LEVEL SECURITY`;
  await safeRevokeTable(sql, 'admin_audit_logs');
}

async function ensureVoiceCallsTable(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS voice_calls (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      household_id UUID NOT NULL REFERENCES households(id) ON DELETE CASCADE,
      caller_name TEXT NOT NULL DEFAULT 'Manila DRRMO',
      caller_role TEXT NOT NULL DEFAULT 'admin' CHECK (caller_role IN ('admin', 'household')),
      caller_user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
      status TEXT NOT NULL DEFAULT 'ringing' CHECK (status IN ('ringing', 'connected', 'ended', 'declined', 'missed')),
      offer_sdp JSONB NOT NULL,
      answer_sdp JSONB NULL,
      caller_candidates JSONB NOT NULL DEFAULT '[]'::jsonb,
      callee_candidates JSONB NOT NULL DEFAULT '[]'::jsonb,
      answered_by TEXT NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      ended_at TIMESTAMPTZ NULL
    )
  `;
  await sql`
    CREATE INDEX IF NOT EXISTS idx_voice_calls_household_active
    ON voice_calls (household_id, created_at DESC)
    WHERE status IN ('ringing', 'connected')
  `;
  await sql`CREATE INDEX IF NOT EXISTS idx_voice_calls_created ON voice_calls (created_at DESC)`;
  await sql`ALTER TABLE voice_calls ENABLE ROW LEVEL SECURITY`;
  await safeRevokeTable(sql, 'voice_calls');
}

async function ensureKitAssistanceTable(sql: SqlClient): Promise<void> {
  await sql`
    CREATE TABLE IF NOT EXISTS kit_assistance_requests (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      household_id UUID NOT NULL REFERENCES households(id) ON DELETE CASCADE,
      user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
      requester_name TEXT NOT NULL DEFAULT 'Household Member',
      contact_phone TEXT NOT NULL DEFAULT '',
      district TEXT NOT NULL DEFAULT 'City of Manila',
      barangay TEXT NOT NULL DEFAULT '',
      budget_tier TEXT NOT NULL DEFAULT 'budget',
      requested_items JSONB NOT NULL DEFAULT '[]'::jsonb,
      notes TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'ready_for_pickup', 'fulfilled', 'declined')),
      lgu_reply TEXT NOT NULL DEFAULT '',
      handled_by TEXT NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;
  await sql`
    CREATE INDEX IF NOT EXISTS idx_kit_assistance_household_created
    ON kit_assistance_requests (household_id, created_at DESC)
  `;
  await sql`
    CREATE INDEX IF NOT EXISTS idx_kit_assistance_status_created
    ON kit_assistance_requests (status, created_at DESC)
  `;
  await sql`ALTER TABLE kit_assistance_requests ENABLE ROW LEVEL SECURITY`;
  await safeRevokeTable(sql, 'kit_assistance_requests');
}

async function runBootstrap(sql: SqlClient): Promise<void> {
  await sql`CREATE EXTENSION IF NOT EXISTS pgcrypto`;

  await sql`
    CREATE TABLE IF NOT EXISTS households (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      name TEXT NOT NULL DEFAULT 'My Household',
      invite_code TEXT NOT NULL UNIQUE,
      profile_json JSONB NOT NULL DEFAULT '{"adults":2,"children":0,"infants":0,"seniors":0,"pets":0,"isFloodProne":true,"isEarthquakeZone":true,"hasChronicMedicalNeeds":false}'::jsonb,
      expiry_alert_days INTEGER NOT NULL DEFAULT 30,
      plan_json JSONB NOT NULL DEFAULT '{}'::jsonb,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS users (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      email TEXT NOT NULL UNIQUE,
      password_hash TEXT NOT NULL,
      full_name TEXT NOT NULL,
      phone_number TEXT NOT NULL DEFAULT '',
      role TEXT NOT NULL DEFAULT 'household' CHECK (role IN ('household', 'admin')),
      household_id UUID REFERENCES households(id) ON DELETE SET NULL,
      password_reset_code_hash TEXT NULL,
      password_reset_expires_at TIMESTAMPTZ NULL,
      password_reset_attempts INTEGER NOT NULL DEFAULT 0,
      password_reset_sent_at TIMESTAMPTZ NULL,
      token_version INTEGER NOT NULL DEFAULT 1,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    ALTER TABLE users
      ADD COLUMN IF NOT EXISTS password_reset_code_hash TEXT NULL,
      ADD COLUMN IF NOT EXISTS password_reset_expires_at TIMESTAMPTZ NULL,
      ADD COLUMN IF NOT EXISTS password_reset_attempts INTEGER NOT NULL DEFAULT 0,
      ADD COLUMN IF NOT EXISTS password_reset_sent_at TIMESTAMPTZ NULL,
      ADD COLUMN IF NOT EXISTS phone_number TEXT NOT NULL DEFAULT '',
      ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS kit_items (
      household_id UUID NOT NULL REFERENCES households(id) ON DELETE CASCADE,
      id TEXT NOT NULL,
      name TEXT NOT NULL,
      category_index INTEGER NOT NULL DEFAULT 0,
      quantity INTEGER NOT NULL DEFAULT 0,
      target_quantity INTEGER NOT NULL DEFAULT 1,
      unit TEXT NOT NULL DEFAULT 'pcs',
      expiration_date TIMESTAMPTZ NULL,
      is_packed BOOLEAN NOT NULL DEFAULT FALSE,
      notes TEXT NOT NULL DEFAULT '',
      last_updated TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      deleted BOOLEAN NOT NULL DEFAULT FALSE,
      PRIMARY KEY (household_id, id)
    )
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS safety_checkins (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      household_id UUID NOT NULL REFERENCES households(id) ON DELETE CASCADE,
      user_id UUID REFERENCES users(id) ON DELETE SET NULL,
      author_name TEXT NOT NULL DEFAULT 'Household Member',
      status TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      contact_phone TEXT NOT NULL DEFAULT '',
      latitude DOUBLE PRECISION NULL,
      longitude DOUBLE PRECISION NULL,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      acknowledged_at TIMESTAMPTZ NULL,
      acknowledged_by TEXT NULL,
      dispatch_reply TEXT NOT NULL DEFAULT '',
      dispatch_replied_at TIMESTAMPTZ NULL,
      dispatch_replied_by TEXT NULL
    )
  `;

  await sql`
    ALTER TABLE safety_checkins
      ADD COLUMN IF NOT EXISTS contact_phone TEXT NOT NULL DEFAULT '',
      ADD COLUMN IF NOT EXISTS acknowledged_at TIMESTAMPTZ NULL,
      ADD COLUMN IF NOT EXISTS acknowledged_by TEXT NULL,
      ADD COLUMN IF NOT EXISTS dispatch_reply TEXT NOT NULL DEFAULT '',
      ADD COLUMN IF NOT EXISTS dispatch_replied_at TIMESTAMPTZ NULL,
      ADD COLUMN IF NOT EXISTS dispatch_replied_by TEXT NULL
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS evacuation_centers (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      address TEXT NOT NULL,
      city TEXT NOT NULL,
      latitude DOUBLE PRECISION NOT NULL,
      longitude DOUBLE PRECISION NOT NULL,
      contact_person TEXT NOT NULL,
      contact_number TEXT NOT NULL,
      capacity_people INTEGER NOT NULL DEFAULT 500 CHECK (capacity_people >= 0),
      current_occupancy INTEGER NOT NULL DEFAULT 0 CHECK (current_occupancy >= 0),
      is_open BOOLEAN NOT NULL DEFAULT TRUE,
      facilities TEXT NOT NULL DEFAULT '',
      is_official BOOLEAN NOT NULL DEFAULT FALSE,
      created_by_household_id UUID REFERENCES households(id) ON DELETE SET NULL,
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    ALTER TABLE evacuation_centers
      ADD COLUMN IF NOT EXISTS current_occupancy INTEGER NOT NULL DEFAULT 0 CHECK (current_occupancy >= 0)
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS telemetry_cache (
      cache_key TEXT PRIMARY KEY,
      latitude DOUBLE PRECISION NOT NULL,
      longitude DOUBLE PRECISION NOT NULL,
      payload_json JSONB NOT NULL,
      fetched_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS iso_evaluations (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      household_id UUID REFERENCES households(id) ON DELETE SET NULL,
      respondent_label TEXT NOT NULL DEFAULT 'Anonymous Household',
      respondent_role TEXT NOT NULL DEFAULT 'resident',
      platform TEXT NOT NULL DEFAULT 'web',
      functionality_score INTEGER NOT NULL CHECK (functionality_score BETWEEN 1 AND 5),
      usability_score INTEGER NOT NULL CHECK (usability_score BETWEEN 1 AND 5),
      reliability_score INTEGER NOT NULL CHECK (reliability_score BETWEEN 1 AND 5),
      effectiveness_score INTEGER NOT NULL CHECK (effectiveness_score BETWEEN 1 AND 5),
      readiness_percentage DOUBLE PRECISION NOT NULL DEFAULT 0,
      raw_completion_percentage DOUBLE PRECISION NOT NULL DEFAULT 0,
      comments TEXT NOT NULL DEFAULT '',
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  await sql`
    CREATE TABLE IF NOT EXISTS drrm_advisories (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      title TEXT NOT NULL,
      message TEXT NOT NULL,
      severity TEXT NOT NULL DEFAULT 'warning' CHECK (severity IN ('info', 'warning', 'critical')),
      area TEXT NOT NULL DEFAULT 'City of Manila',
      author_name TEXT NOT NULL DEFAULT 'DRRM Admin',
      is_active BOOLEAN NOT NULL DEFAULT TRUE,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `;

  const coreTables = [
    'households',
    'users',
    'kit_items',
    'safety_checkins',
    'evacuation_centers',
    'telemetry_cache',
    'iso_evaluations',
    'drrm_advisories',
  ] as const;
  for (const table of coreTables) {
    await sql.unsafe(`ALTER TABLE ${table} ENABLE ROW LEVEL SECURITY`);
    await safeRevokeTable(sql, table);
  }

  await ensurePushTables(sql);
  await ensureFloodCorridorsTable(sql);
  await ensureRateLimitsTable(sql);
  await ensureAdminAuditTable(sql);
  await ensureVoiceCallsTable(sql);
  await ensureKitAssistanceTable(sql);

  await sql`
    INSERT INTO evacuation_centers (
      id, name, address, city, latitude, longitude,
      contact_person, contact_number, capacity_people, is_open, facilities, is_official
    ) VALUES
      (
        'manila_rizal_memorial',
        'Rizal Memorial Sports Complex (Official City Shelter)',
        'Pablo Ocampo Sr. St. (Vito Cruz), Malate, Manila',
        'Manila', 14.5634, 120.9920,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 3000, TRUE,
        'Large Indoor Arena, Medical Staging Area, Relief Distribution Hub', TRUE
      ),
      (
        'manila_paco_arena',
        'Paco Arena & Sports Complex (City Evacuation Center)',
        'Paz St. cor. Perdigon St., Paco, Manila',
        'Manila', 14.5810, 120.9943,
        'Manila DRRMO Dispatch', '(02) 8568-6909', 1000, TRUE,
        'Multi-Purpose Covered Arena, Community Assembly & Relief Staging', TRUE
      ),
      (
        'manila_delpan_complex',
        'Delpan Sports Complex Evacuation Center',
        'Delpan St., San Nicolas / Tondo, Manila',
        'Manila', 14.5986, 120.9659,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 1200, TRUE,
        'Designated City of Manila Typhoon & Fire Evacuation Complex', TRUE
      ),
      (
        'manila_baseco_center',
        'Baseco Evacuation Center',
        'Baseco Compound, Port Area, Manila',
        'Manila', 14.5903, 120.9592,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
        'Coastal Surge & Flood Evacuation Facility, Relief Staging', TRUE
      ),
      (
        'manila_san_andres_complex',
        'San Andres Sports Complex (Manila Evacuation Center)',
        'San Andres St., Malate / San Andres, Manila',
        'Manila', 14.5690, 120.9877,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 2000, TRUE,
        'Indoor Sports Arena, Medical Triage & Relief Distribution Hub', TRUE
      ),
      (
        'manila_paraiso_complex',
        'Paraiso ng Batang Maynila Evacuation Complex',
        'Quirino Ave. cor. Adriatico St., Malate, Manila',
        'Manila', 14.5662, 120.9893,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 1200, TRUE,
        'Covered Assembly Grounds, First-Aid & Community Relief Post', TRUE
      ),
      (
        'manila_dapitan_complex',
        'Dapitan Sports Complex Evacuation Center',
        'Instruccion St. cor. Dapitan St., Sampaloc, Manila',
        'Manila', 14.6179, 120.9960,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
        'Covered Multi-Purpose Court, Sampaloc District Evacuation Hub', TRUE
      ),
      (
        'manila_patricia_complex',
        'Patricia Sports Complex Evacuation Center',
        'Gagalangin, Tondo, Manila',
        'Manila', 14.6343, 120.9741,
        'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
        'Covered Gymnasium, Tondo District Typhoon & Fire Evacuation Center', TRUE
      )
    ON CONFLICT (id) DO NOTHING
  `;
}
