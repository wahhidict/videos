import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const mobile = resolve(root, 'apps/mobile');
const shell = true;

function run(command, cwd) {
  console.log(`\n> ${command}\n`);
  const result = spawnSync(command, {
    cwd,
    stdio: 'inherit',
    shell,
    env: process.env,
  });
  if (result.error) throw result.error;
  if (result.status !== 0) {
    process.exit(result.status ?? 1);
  }
}

run('npm ci', root);
if (process.env.WASEL_TEST_DATABASE_URL) {
  const testDatabaseHost = new URL(process.env.WASEL_TEST_DATABASE_URL).hostname;
  if (!['localhost', '127.0.0.1', '::1'].includes(testDatabaseHost)) {
    throw new Error('WASEL_TEST_DATABASE_URL must point to a local isolated PostGIS test database; remote databases are blocked.');
  }
  process.env.DATABASE_URL = process.env.WASEL_TEST_DATABASE_URL;
  run('npm run test:db', root);
} else {
  console.log('WASEL_TEST_DATABASE_URL is not set; isolated PostGIS database integration tests are skipped.');
}
run('npm run test:domain', root);
run('npm run test:topup', root);
run('npm run test:wave-a', root);
run('npm run build:web', root);
run('npm run build:api', root);
run('flutter pub get', mobile);
run('dart format lib test', mobile);
run('flutter analyze --no-fatal-infos', mobile);
run('flutter test --dart-define=WASEL_USE_SUPABASE=false', mobile);
const supabaseUrl = process.env.SUPABASE_URL || 'https://tvylfueqtysgwroeoanm.supabase.co';
const publishableKey = process.env.SUPABASE_PUBLISHABLE_KEY || process.env.VITE_SUPABASE_PUBLISHABLE_KEY;
if (!publishableKey) {
  throw new Error('Set SUPABASE_PUBLISHABLE_KEY (or VITE_SUPABASE_PUBLISHABLE_KEY) from your existing Supabase public configuration before building the connected APK.');
}
run(
  `flutter build apk --debug --dart-define=WASEL_USE_SUPABASE=true --dart-define=SUPABASE_URL="${supabaseUrl}" --dart-define=SUPABASE_PUBLISHABLE_KEY="${publishableKey}"`,
  mobile,
);
console.log('\nWave A verification completed.');
