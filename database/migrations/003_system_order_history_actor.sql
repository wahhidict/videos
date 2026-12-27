-- WASEL migration 003: allow system-generated order history events.
-- A NULL actor denotes an automated lifecycle event (for example offer expiry).

ALTER TABLE order_status_history
  ALTER COLUMN changed_by_user_id DROP NOT NULL;
