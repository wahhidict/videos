-- WASEL migration 002: distinguish driver offer acceptance from pickup.
-- The status constraint is replaced because the initial schema used an inline CHECK.

ALTER TABLE orders
  DROP CONSTRAINT IF EXISTS orders_status_check;

ALTER TABLE orders
  ADD CONSTRAINT orders_status_check
  CHECK (status IN (
    'PENDING',
    'ACCEPTED',
    'REJECTED',
    'PREPARING',
    'READY',
    'DRIVER_ASSIGNED',
    'DRIVER_ACCEPTED',
    'PICKED_UP',
    'ON_THE_WAY',
    'DELIVERED',
    'CANCELLED'
  ));

ALTER TABLE deliveries
  ADD COLUMN IF NOT EXISTS accepted_at TIMESTAMPTZ NULL;

CREATE INDEX IF NOT EXISTS idx_orders_driver_active_status
  ON orders (driver_id, status)
  WHERE status IN ('DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', 'PICKED_UP', 'ON_THE_WAY');
