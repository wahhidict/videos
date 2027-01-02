export function mapAdminTopupRecord(topup, driver, proofUrl, proof) {
  return {
    ...topup,
    id: topup.id,
    topup_request_id: topup.id,
    driver_id: topup.driver_id,
    driver_name: driver?.full_name ?? null,
    phone: driver?.phone ?? null,
    email: driver?.email ?? null,
    status: topup.status,
    created_at: topup.created_at,
    updated_at: topup.updated_at,
    proof_reference: proof?.proof_reference ?? null,
    proof_file_url: proofUrl ?? null,
  };
}
