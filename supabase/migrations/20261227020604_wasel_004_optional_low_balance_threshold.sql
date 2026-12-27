-- WASEL migration 004: remove the unapproved currency-dependent warning default.
-- Existing seed rows holding the old implicit value are reset to unconfigured.
ALTER TABLE platform_settings
  ALTER COLUMN low_balance_warning_threshold DROP NOT NULL,
  ALTER COLUMN low_balance_warning_threshold DROP DEFAULT;

UPDATE platform_settings
   SET low_balance_warning_threshold = NULL
 WHERE id = 1
   AND low_balance_warning_threshold = 5000.00;
