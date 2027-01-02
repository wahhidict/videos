type AdminTopupSource = Record<string, any>;
type AdminDriverSource = Record<string, any> | null | undefined;
type AdminProofSource = Record<string, any> | null | undefined;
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
