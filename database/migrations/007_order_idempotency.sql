-- Make customer order creation safe to retry after timeouts or lost responses.
-- A key is scoped to its customer and stores the exact response committed with the order.
CREATE TABLE order_idempotency_keys (
    customer_id UUID NOT NULL REFERENCES users(id),
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
    order_id UUID NULL REFERENCES orders(id) ON DELETE RESTRICT,
    response_json JSONB NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (customer_id, idempotency_key),
    CONSTRAINT order_idempotency_response_pair CHECK (
        (order_id IS NULL AND response_json IS NULL)
        OR (order_id IS NOT NULL AND response_json IS NOT NULL)
    )
);

CREATE INDEX idx_order_idempotency_created_at
    ON order_idempotency_keys (created_at);
