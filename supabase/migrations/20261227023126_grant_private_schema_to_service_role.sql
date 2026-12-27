-- Allow trusted Edge Functions using service_role to manage one-time claim invitations.
-- Table privileges remain explicitly scoped to auth_claim_invites.
GRANT USAGE ON SCHEMA private TO service_role;
