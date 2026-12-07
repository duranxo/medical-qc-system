const express = require('express');
const { Pool } = require('pg');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');

const {
  DATABASE_URL,
  JWT_SECRET,
  PORT = 3000,
  JWT_EXPIRES = '8h',
  DB_SSL
} = process.env;

if (!DATABASE_URL || !JWT_SECRET) {
  console.error('缺少环境变量 DATABASE_URL 或 JWT_SECRET');
  process.exit(1);
}

const pool = new Pool({
  connectionString: DATABASE_URL,
  ssl: DB_SSL === 'true' ? { rejectUnauthorized: false } : undefined
});

const app = express();
app.disable('x-powered-by');
app.use(express.json({ limit: '5mb' }));

const wrap = fn => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

function uid() {
  return Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
}

function normalize(input) {
  const r = input || {};
  const quality = (r.quality && typeof r.quality === 'object' && !Array.isArray(r.quality)) ? r.quality : {};
  return {
    id: String(r.id || '').trim() || uid(),
    admissionNo: String(r.admissionNo || '').trim(),
    patientName: String(r.patientName || '').trim(),
    department: String(r.department || '').trim(),
    dischargeDate: String(r.dischargeDate || '').trim(),
    doctor: String(r.doctor || '').trim(),
    qcPerson: String(r.qcPerson || '').trim(),
    feedback: String(r.feedback || '').trim(),
    rectify: String(r.rectify || '').trim(),
    defects: Array.isArray(r.defects) ? r.defects.map(String) : [],
    quality,
    note: String(r.note || ''),
    createdAt: r.createdAt || new Date().toISOString()
  };
}

function rowToRecord(row) {
  return {
    id: row.id,
    admissionNo: row.admission_no,
    patientName: row.patient_name,
    department: row.department,
    dischargeDate: row.discharge_date,
    doctor: row.doctor,
    qcPerson: row.qc_person,
    feedback: row.feedback,
    rectify: row.rectify,
    defects: row.defects || [],
    quality: row.quality || {},
    note: row.note,
    createdBy: row.created_by,
    updatedBy: row.updated_by,
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : '',
    updatedAt: row.updated_at ? new Date(row.updated_at).toISOString() : ''
  };
}

function sign(user) {
  return jwt.sign(
    { id: user.id, username: user.username, role: user.role, displayName: user.display_name || '' },
    JWT_SECRET,
    { expiresIn: JWT_EXPIRES }
  );
}

function auth(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return res.status(401).json({ error: '请先登录' });
  try {
    req.user = jwt.verify(token, JWT_SECRET);
    next();
  } catch (e) {
    res.status(401).json({ error: '登录状态已过期，请重新登录' });
  }
}

function canEdit(req, res, next) {
  if (!['admin', 'qc'].includes(req.user.role)) {
    return res.status(403).json({ error: '当前账号为只读权限，不能修改数据' });
  }
  next();
}

function isAdmin(req, res, next) {
  if (req.user.role !== 'admin') {
    return res.status(403).json({ error: '仅管理员可执行此操作' });
  }
  next();
}

async function audit(req, recordId, action, detail) {
  await pool.query(
    'INSERT INTO audit_log (record_id, user_id, action, detail) VALUES ($1, $2, $3, $4)',
    [recordId || null, req.user.id, action, JSON.stringify(detail || {})]
  );
}

const UPSERT_SQL = `
  INSERT INTO records
    (id, admission_no, patient_name, department, discharge_date, doctor, qc_person,
     feedback, rectify, defects, quality, note, created_by, updated_by, created_at, updated_at)
  VALUES
    ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $13, NOW(), NOW())
  ON CONFLICT (id) DO UPDATE SET
    admission_no = EXCLUDED.admission_no,
    patient_name = EXCLUDED.patient_name,
    department = EXCLUDED.department,
    discharge_date = EXCLUDED.discharge_date,
    doctor = EXCLUDED.doctor,
    qc_person = EXCLUDED.qc_person,
    feedback = EXCLUDED.feedback,
    rectify = EXCLUDED.rectify,
    defects = EXCLUDED.defects,
    quality = EXCLUDED.quality,
    note = EXCLUDED.note,
    updated_by = EXCLUDED.updated_by,
    updated_at = NOW()
  RETURNING *`;

function valuesOf(r, userId) {
  return [
    r.id, r.admissionNo, r.patientName, r.department, r.dischargeDate, r.doctor, r.qcPerson,
    r.feedback, r.rectify, JSON.stringify(r.defects), JSON.stringify(r.quality), r.note, userId
  ];
}

/* ---------- 认证 ---------- */
app.post('/api/auth/login', wrap(async (req, res) => {
  const { username, password } = req.body || {};
  if (!username || !password) return res.status(400).json({ error: '请输入账号和密码' });
  const { rows } = await pool.query('SELECT * FROM users WHERE username = $1', [String(username).trim()]);
  if (!rows.length || !(await bcrypt.compare(String(password), rows[0].password_hash))) {
    return res.status(401).json({ error: '账号或密码错误' });
  }
  const u = rows[0];
  res.json({
    token: sign(u),
    user: { id: u.id, username: u.username, role: u.role, displayName: u.display_name }
  });
}));

app.get('/api/auth/me', auth, (req, res) => res.json({ user: req.user }));

/* ---------- 用户管理（管理员） ---------- */
app.get('/api/users', auth, isAdmin, wrap(async (req, res) => {
  const { rows } = await pool.query(
    'SELECT id, username, role, display_name, created_at FROM users ORDER BY id'
  );
  res.json(rows);
}));

app.post('/api/users', auth, isAdmin, wrap(async (req, res) => {
  const { username, password, role, displayName } = req.body || {};
  const name = String(username || '').trim();
  const pass = String(password || '');
  const userRole = String(role || 'doctor');
  if (!name || pass.length < 6) return res.status(400).json({ error: '账号必填，密码至少 6 位' });
  if (!['admin', 'qc', 'doctor'].includes(userRole)) return res.status(400).json({ error: '角色无效' });
  const hash = await bcrypt.hash(pass, 10);
  try {
    const { rows } = await pool.query(
      `INSERT INTO users (username, password_hash, role, display_name)
       VALUES ($1, $2, $3, $4) RETURNING id, username, role, display_name`,
      [name, hash, userRole, String(displayName || '')]
    );
    res.status(201).json(rows[0]);
  } catch (e) {
    if (e.code === '23505') return res.status(409).json({ error: '账号已存在' });
    throw e;
  }
}));

// 修改用户密码
app.patch('/api/users/:id/password', auth, isAdmin, wrap(async (req, res) => {
  const id = Number(req.params.id);
  const password = String((req.body || {}).password || '');
  if (!Number.isInteger(id) || id <= 0) return res.status(400).json({ error: '用户 ID 无效' });
  if (password.length < 6) return res.status(400).json({ error: '新密码至少 6 位' });
  const { rows } = await pool.query('SELECT id, username FROM users WHERE id = $1', [id]);
  if (!rows.length) return res.status(404).json({ error: '用户不存在' });
  const hash = await bcrypt.hash(password, 10);
  await pool.query('UPDATE users SET password_hash = $1 WHERE id = $2', [hash, id]);
  await audit(req, null, 'user_password', { userId: id, username: rows[0].username });
  res.json({ ok: true, username: rows[0].username });
}));

// 删除用户（禁止删除自己和最后一个管理员）
app.delete('/api/users/:id', auth, isAdmin, wrap(async (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) return res.status(400).json({ error: '用户 ID 无效' });
  if (id === req.user.id) return res.status(400).json({ error: '不能删除当前登录的账号' });
  const { rows } = await pool.query('SELECT id, username, role FROM users WHERE id = $1', [id]);
  if (!rows.length) return res.status(404).json({ error: '用户不存在' });
  if (rows[0].role === 'admin') {
    const { rows: admins } = await pool.query("SELECT COUNT(*)::int AS n FROM users WHERE role = 'admin'");
    if (Number(admins[0].n) <= 1) return res.status(400).json({ error: '不能删除最后一个管理员账号' });
  }
  await pool.query('DELETE FROM users WHERE id = $1', [id]);
  await audit(req, null, 'user_delete', { userId: id, username: rows[0].username, role: rows[0].role });
  res.json({ ok: true, username: rows[0].username });
}));

/* ---------- 病历记录 ---------- */
app.get('/api/records', auth, wrap(async (req, res) => {
  const { start, end, department, doctor, feedback, rectify, q } = req.query;
  const where = [];
  const params = [];
  const add = (cond, value) => { params.push(value); where.push(cond.replace('?', `$${params.length}`)); };
  if (start) add('discharge_date >= ?', String(start));
  if (end) add('discharge_date <= ?', String(end));
  if (department) add('department = ?', String(department));
  if (doctor) add('doctor = ?', String(doctor));
  if (feedback) add('feedback = ?', String(feedback));
  if (rectify) add('rectify = ?', String(rectify));
  if (q) {
    const like = `%${String(q)}%`;
    params.push(like);
    where.push(`(admission_no ILIKE $${params.length} OR patient_name ILIKE $${params.length} OR department ILIKE $${params.length} OR doctor ILIKE $${params.length})`);
  }
  const sql = `SELECT * FROM records${where.length ? ' WHERE ' + where.join(' AND ') : ''} ORDER BY created_at DESC`;
  const { rows } = await pool.query(sql, params);
  res.json(rows.map(rowToRecord));
}));

app.post('/api/records', auth, canEdit, wrap(async (req, res) => {
  const r = normalize(req.body);
  if (!r.admissionNo || !r.patientName) return res.status(400).json({ error: '住院号和患者姓名必填' });
  const dup = await pool.query('SELECT 1 FROM records WHERE id = $1', [r.id]);
  if (dup.rowCount) return res.status(409).json({ error: '该记录已存在，请使用更新' });
  const { rows } = await pool.query(UPSERT_SQL, valuesOf(r, req.user.id));
  await audit(req, r.id, 'create', { admissionNo: r.admissionNo, patientName: r.patientName });
  res.status(201).json(rowToRecord(rows[0]));
}));

app.put('/api/records/:id', auth, canEdit, wrap(async (req, res) => {
  const r = normalize({ ...(req.body || {}), id: req.params.id });
  if (!r.admissionNo || !r.patientName) return res.status(400).json({ error: '住院号和患者姓名必填' });
  const { rows } = await pool.query(UPSERT_SQL, valuesOf(r, req.user.id));
  if (!rows.length) return res.status(404).json({ error: '记录不存在' });
  await audit(req, r.id, 'update', { admissionNo: r.admissionNo, patientName: r.patientName });
  res.json(rowToRecord(rows[0]));
}));

app.delete('/api/records/:id', auth, canEdit, wrap(async (req, res) => {
  const result = await pool.query('DELETE FROM records WHERE id = $1', [req.params.id]);
  if (!result.rowCount) return res.status(404).json({ error: '记录不存在' });
  await audit(req, req.params.id, 'delete', {});
  res.json({ ok: true });
}));

app.post('/api/records/import', auth, canEdit, wrap(async (req, res) => {
  const list = req.body;
  if (!Array.isArray(list)) return res.status(400).json({ error: '导入内容必须是数组' });
  const client = await pool.connect();
  let count = 0;
  try {
    await client.query('BEGIN');
    for (const item of list) {
      const r = normalize(item);
      if (!r.admissionNo || !r.patientName) continue;
      await client.query(UPSERT_SQL, valuesOf(r, req.user.id));
      await client.query(
        'INSERT INTO audit_log (record_id, user_id, action, detail) VALUES ($1,$2,$3,$4)',
        [r.id, req.user.id, 'import', { admissionNo: r.admissionNo }]
      );
      count++;
    }
    await client.query('COMMIT');
    res.json({ imported: count });
  } catch (e) {
    await client.query('ROLLBACK');
    throw e;
  } finally {
    client.release();
  }
}));

app.delete('/api/records', auth, isAdmin, wrap(async (req, res) => {
  const result = await pool.query('DELETE FROM records');
  await audit(req, null, 'clear_all', { count: result.rowCount });
  res.json({ deleted: result.rowCount });
}));

app.get('/api/audit', auth, isAdmin, wrap(async (req, res) => {
  const { rows } = await pool.query(
    'SELECT a.id, a.record_id, a.action, a.detail, a.at, u.username FROM audit_log a LEFT JOIN users u ON u.id = a.user_id ORDER BY a.at DESC LIMIT 200'
  );
  res.json(rows);
}));

app.get('/api/health', (req, res) => res.json({ ok: true, time: new Date().toISOString() }));

app.use((err, req, res, next) => {
  console.error('[API ERROR]', err.message);
  res.status(500).json({ error: '服务器内部错误：' + err.message });
});

app.listen(PORT, '127.0.0.1', () => {
  console.log(`病历质控 API 已启动: http://127.0.0.1:${PORT}`);
});
