const RETRYABLE_POSTGRES_CODES = new Set(['40001', '40P01']);

export function isRetryableTransactionError(error) {
  return RETRYABLE_POSTGRES_CODES.has(String(error?.code ?? ''));
}

export async function withRetryableTransaction(operation, options = {}) {
  const configuredAttempts = Number(options.maxAttempts ?? 3);
  const maxAttempts = Number.isInteger(configuredAttempts)
    ? Math.max(1, Math.min(configuredAttempts, 5))
    : 3;
  const baseDelayMs = Math.max(0, Number(options.baseDelayMs ?? 20));
  const sleep = options.sleep ?? ((milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds)));
  const random = options.random ?? Math.random;

  for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
    try {
      return await operation(attempt);
    } catch (error) {
      if (!isRetryableTransactionError(error) || attempt === maxAttempts) {
        throw error;
      }
      const jitter = Math.floor(random() * Math.max(1, baseDelayMs));
      await sleep(baseDelayMs * attempt + jitter);
    }
  }

  throw new Error('Transaction retry loop exited unexpectedly.');
}
