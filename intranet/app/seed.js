const bcrypt = require('bcryptjs');
const { Pool } = require('pg');

if (!process.env.DATABASE_URL) {
  console.error('请先设置 DATABASE_URL 环境变量');
  process.exit(1);
}
const password = process.env.ADMIN_PASSWORD;
if (!password || password.length < 6) {
  console.error('请设置 ADMIN_PASSWORD（至少 6 位），例如：ADMIN_PASSWORD=xxx npm run seed');
  process.exit(1);
}

const pool = new Pool({ connectionString: process.env.DATABASE_URL });

(async () => {
  const username = process.env.ADMIN_USER || 'admin';
  const hash = await bcrypt.hash(password, 10);
  const { rows } = await pool.query(
    `INSERT INTO users (username, password_hash, role, display_name)
     VALUES ($1, $2, 'admin', '系统管理员')
     ON CONFLICT (username) DO UPDATE SET password_hash = EXCLUDED.password_hash, role = 'admin'
     RETURNING id, username, role`,
    [username, hash]
  );
  console.log('管理员账号已就绪:', rows[0].username, rows[0].role);
  await pool.end();
})().catch(e => {
  console.error('初始化失败:', e.message);
  process.exit(1);
});
