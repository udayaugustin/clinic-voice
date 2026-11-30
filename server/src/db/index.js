import pg from 'pg';
import { readFile } from 'node:fs/promises';
import { config } from '../config.js';

// Keep DATE columns as plain YYYY-MM-DD strings, not JS Dates shifted by timezone.
pg.types.setTypeParser(1082, (v) => v);

export const pool = new pg.Pool({ connectionString: config.databaseUrl });

export const q = (text, params) => pool.query(text, params);

export async function tx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

export async function migrate({ reset = false } = {}) {
  const dir = new URL('.', import.meta.url);
  if (reset) {
    await q('DROP SCHEMA public CASCADE; CREATE SCHEMA public;');
  }
  await q(await readFile(new URL('schema.sql', dir), 'utf8'));
  await q(await readFile(new URL('seed.sql', dir), 'utf8'));
}
