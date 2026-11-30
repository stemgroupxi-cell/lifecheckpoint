-- LifeCheckpoint Supabase PostgreSQL Schema
-- Multi-Platform Application in Emergency Monitoring and Disaster Preparedness
-- Apply in Supabase SQL Editor (or let server/lib/db.ts auto-bootstrap on first API call).

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS households (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL DEFAULT 'My Household',
  invite_code TEXT NOT NULL UNIQUE,
  profile_json JSONB NOT NULL DEFAULT '{"adults":2,"children":0,"infants":0,"seniors":0,"pets":0,"isFloodProne":true,"isEarthquakeZone":true,"hasChronicMedicalNeeds":false}'::jsonb,
  expiry_alert_days INTEGER NOT NULL DEFAULT 30,
  plan_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'household' CHECK (role IN ('household', 'admin')),
  household_id UUID REFERENCES households(id) ON DELETE SET NULL,
  password_reset_code_hash TEXT NULL,
  password_reset_expires_at TIMESTAMPTZ NULL,
  password_reset_attempts INTEGER NOT NULL DEFAULT 0,
  password_reset_sent_at TIMESTAMPTZ NULL,
  token_version INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_users_household
  ON users (household_id);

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
);

CREATE INDEX IF NOT EXISTS idx_kit_items_household
  ON kit_items (household_id, deleted);

CREATE TABLE IF NOT EXISTS safety_checkins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  household_id UUID NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  user_id UUID REFERENCES users(id) ON DELETE SET NULL,
  author_name TEXT NOT NULL DEFAULT 'Household Member',
  status TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  latitude DOUBLE PRECISION NULL,
  longitude DOUBLE PRECISION NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  acknowledged_at TIMESTAMPTZ NULL,
  acknowledged_by TEXT NULL
);

CREATE INDEX IF NOT EXISTS idx_safety_checkins_household
  ON safety_checkins (household_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_safety_checkins_user
  ON safety_checkins (user_id);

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
);

CREATE INDEX IF NOT EXISTS idx_evacuation_centers_household
  ON evacuation_centers (created_by_household_id);

CREATE TABLE IF NOT EXISTS telemetry_cache (
  cache_key TEXT PRIMARY KEY,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  payload_json JSONB NOT NULL,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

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
);

CREATE INDEX IF NOT EXISTS idx_iso_evaluations_created
  ON iso_evaluations (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_iso_evaluations_household
  ON iso_evaluations (household_id);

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
);

CREATE TABLE IF NOT EXISTS push_vapid_keys (
  id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  public_key TEXT NOT NULL,
  private_key TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS push_subscriptions (
  endpoint TEXT PRIMARY KEY,
  p256dh TEXT NOT NULL,
  auth TEXT NOT NULL,
  user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user
  ON push_subscriptions (user_id);

CREATE INDEX IF NOT EXISTS idx_push_subscriptions_updated
  ON push_subscriptions (updated_at DESC);

CREATE TABLE IF NOT EXISTS flood_corridors (
  id TEXT PRIMARY KEY,
  corridor TEXT NOT NULL,
  district TEXT NOT NULL,
  nearest_shelter TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'passable' CHECK (status IN ('passable', 'gutter_deep', 'knee_deep', 'impassable')),
  notes TEXT NOT NULL DEFAULT '',
  updated_by TEXT NOT NULL DEFAULT 'Manila DRRMO',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS api_rate_limits (
  rate_key TEXT PRIMARY KEY,
  window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  hit_count INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_api_rate_limits_window
  ON api_rate_limits (window_start);

CREATE TABLE IF NOT EXISTS admin_audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_name TEXT NOT NULL DEFAULT 'DRRM Admin',
  actor_email TEXT NOT NULL DEFAULT '',
  action TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id TEXT NOT NULL DEFAULT '',
  summary TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_created
  ON admin_audit_logs (created_at DESC);

-- Enable RLS & revoke direct anon/authenticated PostgREST privileges;
-- server-side API functions connect securely using SUPABASE_DB_URL.
ALTER TABLE households ENABLE ROW LEVEL SECURITY;
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE kit_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE safety_checkins ENABLE ROW LEVEL SECURITY;
ALTER TABLE evacuation_centers ENABLE ROW LEVEL SECURITY;
ALTER TABLE telemetry_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE iso_evaluations ENABLE ROW LEVEL SECURITY;
ALTER TABLE drrm_advisories ENABLE ROW LEVEL SECURITY;
ALTER TABLE push_vapid_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE push_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE flood_corridors ENABLE ROW LEVEL SECURITY;
ALTER TABLE api_rate_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_audit_logs ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE households FROM anon, authenticated;
REVOKE ALL ON TABLE users FROM anon, authenticated;
REVOKE ALL ON TABLE kit_items FROM anon, authenticated;
REVOKE ALL ON TABLE safety_checkins FROM anon, authenticated;
REVOKE ALL ON TABLE evacuation_centers FROM anon, authenticated;
REVOKE ALL ON TABLE telemetry_cache FROM anon, authenticated;
REVOKE ALL ON TABLE iso_evaluations FROM anon, authenticated;
REVOKE ALL ON TABLE drrm_advisories FROM anon, authenticated;
REVOKE ALL ON TABLE push_vapid_keys FROM anon, authenticated;
REVOKE ALL ON TABLE push_subscriptions FROM anon, authenticated;
REVOKE ALL ON TABLE flood_corridors FROM anon, authenticated;
REVOKE ALL ON TABLE api_rate_limits FROM anon, authenticated;
REVOKE ALL ON TABLE admin_audit_logs FROM anon, authenticated;

-- Seed Official City of Manila Evacuation Centers
INSERT INTO evacuation_centers (
  id, name, address, city, latitude, longitude,
  contact_person, contact_number, capacity_people, is_open, facilities, is_official
) VALUES
  (
    'manila_rizal_memorial',
    'Rizal Memorial Sports Complex (Official City Shelter)',
    'Pablo Ocampo Sr. St. (Vito Cruz), Malate, Manila',
    'Manila',
    14.5633, 120.9922,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 3000, TRUE,
    'Large Indoor Arena, Medical Staging Area, Relief Distribution Hub', TRUE
  ),
  (
    'manila_paco_arena',
    'Paco Arena & Sports Complex (City Evacuation Center)',
    'Paz St. cor. Perdigon St., Paco, Manila',
    'Manila',
    14.5794, 120.9936,
    'Manila DRRMO Dispatch', '(02) 8568-6909', 1000, TRUE,
    'Multi-Purpose Covered Arena, Community Assembly & Relief Staging', TRUE
  ),
  (
    'manila_delpan_complex',
    'Delpan Sports Complex Evacuation Center',
    'Delpan St., San Nicolas / Tondo, Manila',
    'Manila',
    14.5988, 120.9647,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 1200, TRUE,
    'Designated City of Manila Typhoon & Fire Evacuation Complex', TRUE
  ),
  (
    'manila_baseco_center',
    'Baseco Evacuation Center',
    'Baseco Compound, Port Area, Manila',
    'Manila',
    14.5889, 120.9622,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
    'Coastal Surge & Flood Evacuation Facility, Relief Staging', TRUE
  ),
  (
    'manila_san_andres_complex',
    'San Andres Sports Complex (Manila Evacuation Center)',
    'San Andres St., Malate / San Andres, Manila',
    'Manila',
    14.5701, 120.9918,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 2000, TRUE,
    'Indoor Sports Arena, Medical Triage & Relief Distribution Hub', TRUE
  ),
  (
    'manila_paraiso_complex',
    'Paraiso ng Batang Maynila Evacuation Complex',
    'Quirino Ave. cor. Adriatico St., Malate, Manila',
    'Manila',
    14.5661, 120.9896,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 1200, TRUE,
    'Covered Assembly Grounds, First-Aid & Community Relief Post', TRUE
  ),
  (
    'manila_dapitan_complex',
    'Dapitan Sports Complex Evacuation Center',
    'Instruccion St. cor. Dapitan St., Sampaloc, Manila',
    'Manila',
    14.6158, 120.9950,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
    'Covered Multi-Purpose Court, Sampaloc District Evacuation Hub', TRUE
  ),
  (
    'manila_patricia_complex',
    'Patricia Sports Complex Evacuation Center',
    'Gagalangin, Tondo, Manila',
    'Manila',
    14.6260, 120.9735,
    'Manila DRRMO Operations Center', '(02) 8568-6909', 1500, TRUE,
    'Covered Gymnasium, Tondo District Typhoon & Fire Evacuation Center', TRUE
  )
ON CONFLICT (id) DO NOTHING;

-- Seed Official City of Manila Flood-Watch Corridors
INSERT INTO flood_corridors (id, corridor, district, nearest_shelter, status, notes, updated_by) VALUES
  (
    'manila_espana_dapitan',
    'España Blvd & Dapitan St.',
    'Sampaloc',
    'Dapitan Sports Complex',
    'passable',
    'All lanes passable to all types of vehicles.',
    'Manila DRRMO'
  ),
  (
    'manila_taft_un_quirino',
    'Taft Ave., UN Ave. & Quirino Ave.',
    'Ermita / Malate',
    'Rizal Memorial / Paraiso Complex',
    'passable',
    'Roadway clear and passable.',
    'Manila DRRMO'
  ),
  (
    'manila_pedro_gil_paco',
    'Pedro Gil, Quirino & San Andres',
    'Paco / San Andres',
    'Paco Arena / San Andres Complex',
    'passable',
    'Normal drainage flow.',
    'Manila DRRMO'
  ),
  (
    'manila_rizal_delpan_tondo',
    'Rizal Ave., Delpan & Gagalangin',
    'Tondo / San Nicolas',
    'Delpan / Patricia Sports Complex',
    'passable',
    'Passable to all vehicles.',
    'Manila DRRMO'
  ),
  (
    'manila_baseco_roxas',
    'Baseco Compound & Roxas Blvd.',
    'Port Area',
    'Baseco Evacuation Center',
    'passable',
    'Coastal monitoring normal.',
    'Manila DRRMO'
  )
ON CONFLICT (id) DO NOTHING;
