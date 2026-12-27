-- Efficiently fetch the latest GPS sample for an assigned driver.
-- This is a source migration only; production Neon application is a separate verified step.
CREATE INDEX IF NOT EXISTS idx_driver_locations_driver_recorded_at
    ON driver_locations (driver_id, recorded_at DESC);
