import { Injectable, OnModuleDestroy } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';

// eslint-disable-next-line @typescript-eslint/no-var-requires
const { withRetryableTransaction } = require('../../../shared/transaction-retry.mjs');

@Injectable()
export class DatabaseService implements OnModuleDestroy {
  private readonly pool: Pool;
  private readonly transactionMaxAttempts: number;

  constructor() {
    const connectionString = process.env.DATABASE_URL;
    if (!connectionString) {
      throw new Error('DATABASE_URL environment variable is required for PostgreSQL.');
    }
    const configuredAttempts = Number(process.env.DB_TX_MAX_ATTEMPTS || 3);
    this.transactionMaxAttempts = Number.isInteger(configuredAttempts)
      ? Math.max(1, Math.min(configuredAttempts, 5))
      : 3;
    this.pool = new Pool({
      connectionString,
      max: Number(process.env.DB_POOL_MAX || 20),
      idleTimeoutMillis: 30000,
    });
  }

  async query<T extends Record<string, any> = Record<string, any>>(
    text: string,
    params: unknown[] = [],
  ): Promise<{ rows: T[]; rowCount: number | null }> {
    return this.pool.query<T>(text, params);
  }

  async withSerializableTx<T>(fn: (client: PoolClient) => Promise<T>): Promise<T> {
    // The callback must contain database work only: it may run again after a
    // PostgreSQL serialization failure or deadlock.
    return withRetryableTransaction(async () => {
      const client = await this.pool.connect();
      let releaseError: Error | undefined;
      try {
        await client.query('BEGIN ISOLATION LEVEL SERIALIZABLE');
        const result = await fn(client);
        await client.query('COMMIT');
        return result;
      } catch (err) {
        try {
          await client.query('ROLLBACK');
        } catch (rollbackError) {
          releaseError = rollbackError as Error;
        }
        throw err;
      } finally {
        client.release(releaseError);
      }
    }, { maxAttempts: this.transactionMaxAttempts });
  }

  async onModuleDestroy(): Promise<void> {
    await this.pool.end();
  }
}
