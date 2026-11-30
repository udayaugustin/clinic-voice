CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS clinics (
  id text PRIMARY KEY,
  name text NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id text PRIMARY KEY,
  clinic_id text NOT NULL REFERENCES clinics(id),
  name text NOT NULL,
  role text NOT NULL CHECK (role IN ('assistant','doctor','staff'))
);

CREATE TABLE IF NOT EXISTS patients (
  id text PRIMARY KEY,
  clinic_id text NOT NULL REFERENCES clinics(id),
  name text NOT NULL,
  dob date,
  age integer,
  gender text,
  phone text,
  mrn text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS fee_list (
  code text PRIMARY KEY,
  clinic_id text NOT NULL REFERENCES clinics(id),
  name text NOT NULL,
  amount integer NOT NULL,
  keywords text[] NOT NULL
);

CREATE TABLE IF NOT EXISTS encounters (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  clinic_id text NOT NULL REFERENCES clinics(id),
  patient_id text REFERENCES patients(id),
  doctor_id text NOT NULL REFERENCES users(id),
  assistant_id text NOT NULL REFERENCES users(id),
  visit_date date NOT NULL,
  language text NOT NULL,
  consent jsonb NOT NULL,
  manual_note text,
  status text NOT NULL DEFAULT 'intake'
    CHECK (status IN ('intake','intake_extracting','intake_review','waiting','consulting','extracting','review','signed')),
  signed_at timestamptz,
  signed_by text REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS turns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id uuid NOT NULL REFERENCES encounters(id) ON DELETE CASCADE,
  phase text NOT NULL DEFAULT 'consult' CHECK (phase IN ('intake','consult')),
  chunk integer,
  seq integer NOT NULL,
  speaker_role text NOT NULL CHECK (speaker_role IN ('attendant','doctor','patient','relative','unknown')),
  original_text text,
  original_lang text,
  translation_en text,
  translation_edited text,
  status text NOT NULL DEFAULT 'ok' CHECK (status IN ('ok','failed')),
  error text,
  audio_path text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS draft_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id uuid NOT NULL REFERENCES encounters(id) ON DELETE CASCADE,
  phase text NOT NULL DEFAULT 'consult' CHECK (phase IN ('intake','consult')),
  category text NOT NULL CHECK (category IN
    ('name','age','gender','phone','allergy','current_medication','reason','vitals',
     'chief_complaint','history','examination','diagnosis','treatment_given','medication','advice','test','concern','follow_up')),
  subject text NOT NULL DEFAULT 'patient' CHECK (subject IN ('patient','relative')),
  subject_label text NOT NULL DEFAULT 'Patient',
  text text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  source_turn_id uuid REFERENCES turns(id),
  original_phrase text,
  translation_phrase text,
  flagged boolean NOT NULL DEFAULT false,
  flag_reason text,
  review_status text NOT NULL DEFAULT 'pending'
    CHECK (review_status IN ('pending','accepted','edited','omitted')),
  edited_text text,
  clinician_added boolean NOT NULL DEFAULT false,
  sort integer NOT NULL DEFAULT 0
);

-- Signed note versions; corrections after signing become new amendment versions.
CREATE TABLE IF NOT EXISTS notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  encounter_id uuid NOT NULL REFERENCES encounters(id),
  version integer NOT NULL,
  kind text NOT NULL DEFAULT 'signed' CHECK (kind IN ('signed','amendment')),
  content jsonb NOT NULL,
  signed_by text NOT NULL REFERENCES users(id),
  signed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (encounter_id, version)
);

-- One row per approved output; the id is stable so retries never duplicate work.
CREATE TABLE IF NOT EXISTS actions (
  id text PRIMARY KEY,
  encounter_id uuid NOT NULL REFERENCES encounters(id),
  kind text NOT NULL CHECK (kind IN ('note','followup','billing')),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','done','failed')),
  error text,
  attempts integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS followups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  action_id text NOT NULL UNIQUE REFERENCES actions(id),
  encounter_id uuid NOT NULL REFERENCES encounters(id),
  draft_item_id uuid REFERENCES draft_items(id),
  interval_text text,
  proposed_date date,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','booked')),
  slot timestamptz,
  booked_by text REFERENCES users(id),
  booked_at timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS followups_slot_unique ON followups (slot) WHERE slot IS NOT NULL;

CREATE TABLE IF NOT EXISTS invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  action_id text NOT NULL UNIQUE REFERENCES actions(id),
  encounter_id uuid NOT NULL REFERENCES encounters(id),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','unpaid')),
  issued_at timestamptz,
  issued_by text REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS invoice_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  draft_item_id uuid REFERENCES draft_items(id),
  fee_code text REFERENCES fee_list(code),
  description text NOT NULL,
  amount integer,
  confirmed boolean NOT NULL DEFAULT false,
  flag text,
  UNIQUE (invoice_id, draft_item_id)
);

-- Pre-booked slots so the demo can show "slot unavailable".
CREATE TABLE IF NOT EXISTS blocked_slots (
  slot timestamptz PRIMARY KEY
);

-- Who viewed/edited/approved. Never stores transcript or audio content.
CREATE TABLE IF NOT EXISTS audit_log (
  id bigserial PRIMARY KEY,
  at timestamptz NOT NULL DEFAULT now(),
  user_id text,
  role text,
  action text NOT NULL,
  encounter_id uuid,
  ref text
);

-- Medical record numbers for patients registered at the front desk.
CREATE SEQUENCE IF NOT EXISTS mrn_seq START 1201;
