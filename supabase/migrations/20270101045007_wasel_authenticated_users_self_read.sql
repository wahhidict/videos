-- The mobile driver profile embeds its own public.users row.
-- Keep RLS enabled: users_self_read limits this grant to the signed-in app user
-- (and administrators), while the table privilege allows PostgREST to perform
-- the underlying SELECT at all.
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON TABLE public.users TO authenticated;