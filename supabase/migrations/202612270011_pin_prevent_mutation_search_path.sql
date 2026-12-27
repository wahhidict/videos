-- Pin the immutable-history trigger function search path.
-- Supabase's PostGIS extension objects are owned by the platform and are
-- intentionally not altered by this migration.
ALTER FUNCTION public.prevent_mutation() SET search_path = pg_catalog;
