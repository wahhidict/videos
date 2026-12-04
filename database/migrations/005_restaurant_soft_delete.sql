-- Preserve restaurant history while removing deleted restaurants from public discovery.
ALTER TABLE restaurants
  ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS deleted_by_user_id UUID NULL REFERENCES users(id);

CREATE INDEX IF NOT EXISTS idx_restaurants_not_deleted
  ON restaurants(status, created_at DESC)
  WHERE deleted_at IS NULL;
