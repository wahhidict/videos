-- Safe exposure of static PostGIS reference metadata and lock down unused
-- SECURITY DEFINER extent-estimation helpers exposed by the PostGIS extension.
GRANT SELECT ON TABLE public.spatial_ref_sys TO anon, authenticated;
ALTER TABLE public.spatial_ref_sys ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS spatial_ref_sys_read ON public.spatial_ref_sys;
CREATE POLICY spatial_ref_sys_read
  ON public.spatial_ref_sys
  FOR SELECT
  TO anon, authenticated
  USING (true);

REVOKE EXECUTE ON FUNCTION public.st_estimatedextent(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.st_estimatedextent(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.st_estimatedextent(text, text, text, boolean) FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.prevent_mutation() SET search_path = pg_catalog;
