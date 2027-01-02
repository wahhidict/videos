type AdminTopupSource = Record<string, unknown> & { id: string; driver_id: string; status: string; created_at: string; updated_at: string };
type AdminDriverSource = { full_name?: string | null; phone?: string | null; email?: string | null } | null | undefined;
type AdminProofSource = { proof_reference?: string | null } | null | undefined;
export function mapAdminTopupRecord(
  topup: AdminTopupSource,
  driver: AdminDriverSource,
  proofUrl: string | null,
  proof: AdminProofSource,
): AdminTopupSource & {
  topup_request_id: string;
  driver_name: string | null;
  phone: string | null;
  email: string | null;
  proof_reference: string | null;
  proof_file_url: string | null;
};
