-- READ-ONLY preflight for migration 006.
-- Run this in the Neon SQL Editor against the production database.
-- It reports anomalies only; it does not modify data.

-- 1) Multiple reversal rows pointing to the same original entry.
SELECT
  'duplicate_reversal_target' AS issue,
  reversal_of_ledger_id AS original_ledger_id,
  COUNT(*)::bigint AS affected_rows
FROM financial_ledger
WHERE reversal_of_ledger_id IS NOT NULL
GROUP BY reversal_of_ledger_id
HAVING COUNT(*) > 1

UNION ALL

-- 2) A reversal row whose status is not REVERSAL, or whose target is itself
-- a reversal (direct reversal chain).
SELECT
  CASE
    WHEN reversal.status <> 'REVERSAL' THEN 'linked_row_not_marked_reversal'
    ELSE 'reversal_chain'
  END AS issue,
  reversal.reversal_of_ledger_id AS original_ledger_id,
  COUNT(*)::bigint AS affected_rows
FROM financial_ledger reversal
JOIN financial_ledger original
  ON original.id = reversal.reversal_of_ledger_id
WHERE reversal.status <> 'REVERSAL'
   OR original.status = 'REVERSAL'
   OR original.reversal_of_ledger_id IS NOT NULL
GROUP BY
  CASE
    WHEN reversal.status <> 'REVERSAL' THEN 'linked_row_not_marked_reversal'
    ELSE 'reversal_chain'
  END,
  reversal.reversal_of_ledger_id

UNION ALL

-- 3) A row marked REVERSAL without a source reference.
SELECT
  'reversal_missing_source' AS issue,
  NULL::uuid AS original_ledger_id,
  COUNT(*)::bigint AS affected_rows
FROM financial_ledger
WHERE status = 'REVERSAL'
  AND reversal_of_ledger_id IS NULL
HAVING COUNT(*) > 0

ORDER BY issue, original_ledger_id;

-- 4) Overall ledger counts for context.
SELECT
  COUNT(*)::bigint AS total_ledger_entries,
  COUNT(*) FILTER (WHERE status = 'REVERSAL')::bigint AS reversal_entries,
  COUNT(*) FILTER (WHERE reversal_of_ledger_id IS NOT NULL)::bigint AS linked_reversal_entries
FROM financial_ledger;
