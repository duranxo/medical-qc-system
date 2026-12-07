-- 病历质控系统数据库结构（PostgreSQL 12+）
-- 执行：sudo -u postgres psql -d qcdb -f schema.sql

CREATE TABLE IF NOT EXISTS users (
  id           serial PRIMARY KEY,
  username     text NOT NULL UNIQUE,
  password_hash text NOT NULL,
  role         text NOT NULL DEFAULT 'doctor' CHECK (role IN ('admin','qc','doctor')),
  display_name text NOT NULL DEFAULT '',
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS records (
  id            text PRIMARY KEY,
  admission_no  text NOT NULL,
  patient_name  text NOT NULL,
  department    text NOT NULL DEFAULT '',
  discharge_date text NOT NULL DEFAULT '',
  doctor        text NOT NULL DEFAULT '',
  qc_person     text NOT NULL DEFAULT '',
  feedback      text NOT NULL DEFAULT '',
  rectify       text NOT NULL DEFAULT '',
  defects       jsonb NOT NULL DEFAULT '[]'::jsonb,
  quality       jsonb NOT NULL DEFAULT '{}'::jsonb,
  note          text NOT NULL DEFAULT '',
  created_by    int REFERENCES users(id) ON DELETE SET NULL,
  updated_by    int REFERENCES users(id) ON DELETE SET NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_records_department ON records(department);
CREATE INDEX IF NOT EXISTS idx_records_doctor ON records(doctor);
CREATE INDEX IF NOT EXISTS idx_records_discharge ON records(discharge_date);
CREATE INDEX IF NOT EXISTS idx_records_created ON records(created_at DESC);

CREATE TABLE IF NOT EXISTS audit_log (
  id         bigserial PRIMARY KEY,
  record_id  text,
  user_id    int REFERENCES users(id) ON DELETE SET NULL,
  action     text NOT NULL,
  detail     jsonb NOT NULL DEFAULT '{}'::jsonb,
  at         timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_audit_at ON audit_log(at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_record ON audit_log(record_id);
