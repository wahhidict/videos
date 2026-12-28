-- WASEL Supabase security baseline.
-- Default-deny: application tables stay inaccessible to anon/authenticated
-- until table-specific, role-aware RLS policies are reviewed and added.
-- Backend service_role / trusted server connections remain the only interim path.
DO $$
DECLARE t record;
BEGIN
  FOR t IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relname <> 'spatial_ref_sys'
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t.relname);
  END LOOP;
END $$;
