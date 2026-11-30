import { migrate, pool } from './index.js';

await migrate({ reset: true });
console.log('Database reset and seeded.');
await pool.end();
