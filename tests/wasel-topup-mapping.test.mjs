import test from 'node:test';
import assert from 'node:assert/strict';
import { mapAdminTopupRecord } from '../apps/web/src/api/admin-topup-mapper.mjs';

test('admin topup mapping keeps request id and request status/timestamps separate from driver data', () => {
  const topup = {
    id: 'topup-request-uuid',
    driver_id: 'driver-uuid',
    status: 'PENDING',
    created_at: '2027-01-02T10:00:00Z',
    updated_at: '2027-01-02T10:05:00Z',
    amount: 12500,
    method: 'CASH_AT_OFFICE',
  };
  const driver = {
    id: 'driver-uuid',
    status: 'ACTIVE',
    created_at: '2026-12-01T10:00:00Z',
    updated_at: '2026-12-02T10:00:00Z',
    full_name: 'Driver Test',
    phone: '+963900000000',
    email: 'driver@example.invalid',
  };
  const mapped = mapAdminTopupRecord(topup, driver, null, { proof_reference: 'cash-01' });

  assert.equal(mapped.id, 'topup-request-uuid');
  assert.equal(mapped.topup_request_id, 'topup-request-uuid');
  assert.equal(mapped.driver_id, 'driver-uuid');
  assert.equal(mapped.status, 'PENDING');
  assert.equal(mapped.created_at, topup.created_at);
  assert.equal(mapped.updated_at, topup.updated_at);
  assert.equal(mapped.driver_name, 'Driver Test');
  assert.equal(mapped.phone, '+963900000000');
  assert.equal(mapped.proof_reference, 'cash-01');
});
