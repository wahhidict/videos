import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import pg from 'pg';

const { Client } = pg;
const root = dirname(fileURLToPath(import.meta.url));
const migrationsDir = join(root, '..', 'database', 'migrations');
const db = new Client({ connectionString: process.env.DATABASE_URL });

before(async () => {
  assert.ok(process.env.DATABASE_URL, 'DATABASE_URL must point to an isolated test database');
  await db.connect();
  const files = (await readdir(migrationsDir))
    .filter((name) => /^\d+_.*\.sql$/.test(name))
    .sort();
  assert.ok(files.length >= 7, 'expected the complete WASEL migration set');
  for (const file of files) {
    await db.query(await readFile(join(migrationsDir, file), 'utf8'));
  }
  const idempotencyTable = await db.query("SELECT to_regclass('public.order_idempotency_keys') AS table_name");
  assert.equal(idempotencyTable.rows[0].table_name, 'order_idempotency_keys');
});

after(async () => {
  await db.end();
});

test('PostGIS is enabled and migration 003/005/006 schema invariants are present', async () => {
  const postgis = await db.query('SELECT PostGIS_Version() AS version');
  assert.ok(postgis.rows[0].version);

  const historyActor = await db.query(
    `SELECT is_nullable FROM information_schema.columns
      WHERE table_schema = 'public'
        AND table_name = 'order_status_history'
        AND column_name = 'changed_by_user_id'`,
  );
  assert.equal(historyActor.rows[0]?.is_nullable, 'YES');

  const softDelete = await db.query(
    `SELECT is_nullable FROM information_schema.columns
      WHERE table_schema = 'public'
        AND table_name = 'restaurants'
        AND column_name = 'deleted_at'`,
  );
  assert.equal(softDelete.rows[0]?.is_nullable, 'YES');

  const reversalIndex = await db.query(
    `SELECT 1 FROM pg_indexes
      WHERE schemaname = 'public'
        AND indexname = 'uq_financial_ledger_one_reversal_per_original'`,
  );
  assert.equal(reversalIndex.rowCount, 1);
});

test('PostGIS service-zone coverage distinguishes points inside and outside the polygon', async () => {
  const result = await db.query(`
    SELECT
      ST_Covers(
        ST_GeomFromText('POLYGON((36 33, 37 33, 37 34, 36 34, 36 33))', 4326),
        ST_SetSRID(ST_MakePoint(36.5, 33.5), 4326)
      ) AS inside,
      ST_Covers(
        ST_GeomFromText('POLYGON((36 33, 37 33, 37 34, 36 34, 36 33))', 4326),
        ST_SetSRID(ST_MakePoint(38, 35), 4326)
      ) AS outside
  `);
  assert.equal(result.rows[0].inside, true);
  assert.equal(result.rows[0].outside, false);
});

test('financial ledger and audit history reject mutation; reversal uniqueness is enforced', async () => {
  const user = await db.query(
    `INSERT INTO users (full_name, email, phone, password_hash, is_active, is_verified)
     VALUES ('WASEL Integration Test', 'integration@example.invalid', '+00000000000', 'test-only-hash', TRUE, TRUE)
     RETURNING id`,
  );
  const actorId = user.rows[0].id;

  const original = await db.query(
    `INSERT INTO financial_ledger (entry_type, amount, actor_user_id, reason, status)
     VALUES ('TEST_ENTRY', 100.00, $1, 'integration test only', 'POSTED')
     RETURNING id`,
    [actorId],
  );
  const originalId = original.rows[0].id;

  await assert.rejects(
    db.query('UPDATE financial_ledger SET amount = 0 WHERE id = $1', [originalId]),
    /Direct UPDATE or DELETE on immutable table financial_ledger is forbidden/,
  );

  await db.query(
    `INSERT INTO financial_ledger
       (entry_type, amount, actor_user_id, reason, status, reversal_of_ledger_id)
     VALUES ('REVERSAL_TEST_ENTRY', -100.00, $1, 'integration reversal', 'REVERSAL', $2)`,
    [actorId, originalId],
  );

  await assert.rejects(
    db.query(
      `INSERT INTO financial_ledger
         (entry_type, amount, actor_user_id, reason, status, reversal_of_ledger_id)
       VALUES ('REVERSAL_TEST_ENTRY_2', -100.00, $1, 'duplicate integration reversal', 'REVERSAL', $2)`,
      [actorId, originalId],
    ),
    (error) => error.code === '23505',
  );

  const audit = await db.query(
    `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, reason, request_reference)
     VALUES ($1, 'INTEGRATION_TEST', 'test', 'test-1', 'integration test only', 'ci') RETURNING id`,
    [actorId],
  );
  await assert.rejects(
    db.query('UPDATE audit_logs SET reason = $1 WHERE id = $2', ['tamper', audit.rows[0].id]),
    /Direct UPDATE or DELETE on immutable table audit_logs is forbidden/,
  );
});
