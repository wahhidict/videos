# WASEL — Reliability & Data Integrity Phase 1

**Date:** 2026-12-05  
**Branch:** `wasel-delivery`  
**Scope:** order-creation idempotency, bounded PostgreSQL transaction retries, deployment/migration documentation alignment.  
**Production database:** not modified.

## Implemented

### 1. Order creation idempotency

- `POST /api/v1/orders` requires an `Idempotency-Key` UUID v4 header.
- The key is scoped to the authenticated customer by a composite primary key.
- The server computes a SHA-256 fingerprint from normalized order input (restaurant, zone, address, coordinates, phone, notes, item quantities, selected options and item notes).
- The idempotency reservation, order, order items, initial order-history event, and stored response are committed in one PostgreSQL transaction.
- Repeating the same key with the same request returns the stored original response and does not create another order.
- Reusing the same key with different input returns HTTP 409 with code `IDEMPOTENCY_KEY_REUSED`.
- The Flutter client stores the key and SHA-256 request fingerprint (not the raw request body) in encrypted `flutter_secure_storage` until a successful response is received. On network failure, the key remains available for a retry, including after app restart.

### 2. Serializable transaction retries

- The transaction wrapper retries PostgreSQL SQLSTATE `40001` (serialization failure) and `40P01` (deadlock detected).
- Default maximum: 3 attempts; environment variable `DB_TX_MAX_ATTEMPTS` can set 1–5.
- Non-retryable errors (validation, unique violations, foreign keys, business exceptions and other SQLSTATEs) are not retried.
- Backoff is bounded and jittered.
- Transaction callbacks may execute more than once. They must contain database work only; external notifications or provider calls must happen after commit or through a transactional outbox.

### 3. Migration and operating docs

- Added `database/migrations/007_order_idempotency.sql`.
- Updated deployment instructions to include migrations 001–007 and to explicitly warn operators not to reapply migrations.
- Aligned the first operating city in the README and master specification with Damascus; additional cities remain configurable.

## Validation

- Unit tests cover retry on 40001, retry on 40P01, no retry for 23505, and the maximum attempt limit.
- CI must pass after this commit before considering the code change validated.
- A PostgreSQL integration test is still required to prove concurrent duplicate requests return one order and the same response.
- Migration 007 has not been executed against Neon or any production database.

## Rollout order

1. Take and verify a restorable database backup.
2. Confirm the current production schema is at migration 006.
3. Apply migration 007 exactly once.
4. Deploy the backend requiring `Idempotency-Key`.
5. Publish a Flutter build that persists and sends the key.
6. Run two concurrent identical requests and confirm one order ID and one stored response.

Do not deploy the new backend before migration 007 is present. Older clients that omit the header will receive a validation error, so coordinate the backend and mobile rollout.
