-- Enforce at most one reversal for each original ledger entry.
-- This migration is intentionally fail-closed: it does not rewrite or delete
-- financial history. Resolve any reported legacy anomalies manually first.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM financial_ledger
     WHERE reversal_of_ledger_id IS NOT NULL
     GROUP BY reversal_of_ledger_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Migration 006 blocked: duplicate reversals already exist. Reconcile ledger history before retrying.';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM financial_ledger reversal
      JOIN financial_ledger original
        ON original.id = reversal.reversal_of_ledger_id
     WHERE reversal.status <> 'REVERSAL'
        OR original.status = 'REVERSAL'
        OR original.reversal_of_ledger_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION
      'Migration 006 blocked: invalid reversal chain found. Reconcile ledger history before retrying.';
  END IF;
END;
$$;

CREATE UNIQUE INDEX uq_financial_ledger_one_reversal_per_original
  ON financial_ledger (reversal_of_ledger_id)
  WHERE reversal_of_ledger_id IS NOT NULL;
