# WASEL visual review automation

The Android emulator workflow runs the Maestro review flow and saves real device screenshots under `artifacts/screenshots/`. GitHub Actions uploads them as the `wasel-ui-screenshots` artifact for each mobile UI change.

The current automated flow captures the fresh-install login screen and the customer guest home screen. Screens that require account-specific data or a seeded restaurant will be added only with safe deterministic test fixtures.
