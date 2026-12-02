-- ============================================================================
-- WASEL (واصل) — Production PostgreSQL + PostGIS Schema (Migration 001)
-- City launch: Al-Nabk, Syria | Scalable to multi-city service zones
-- Financial Rule: ALL money columns use NUMERIC(14,2), NEVER floating point.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS postgis;

-- 1. Users, Roles & RBAC
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name VARCHAR(120) NOT NULL,
    email VARCHAR(160) NOT NULL UNIQUE,
    phone VARCHAR(32) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    two_factor_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    two_factor_secret_enc TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE roles (
    id SMALLSERIAL PRIMARY KEY,
    code VARCHAR(40) NOT NULL UNIQUE, -- CUSTOMER, DRIVER, RESTAURANT_OWNER, RESTAURANT_STAFF, ADMIN, SUPER_ADMIN
    name_ar VARCHAR(80) NOT NULL
);

CREATE TABLE permissions (
    id SMALLSERIAL PRIMARY KEY,
    code VARCHAR(80) NOT NULL UNIQUE,
    description_ar VARCHAR(160) NOT NULL
);

CREATE TABLE user_roles (
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role_id SMALLINT NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, role_id)
);

CREATE TABLE refresh_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL UNIQUE,
    revoked_at TIMESTAMPTZ NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Service Zones & Geographic Coverage (PostGIS)
CREATE TABLE service_zones (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    city_name VARCHAR(80) NOT NULL DEFAULT 'النبك',
    name_ar VARCHAR(120) NOT NULL,
    coverage_polygon GEOGRAPHY(Polygon, 4326) NULL,
    center_point GEOGRAPHY(Point, 4326) NOT NULL,
    base_delivery_fee NUMERIC(14,2) NOT NULL CHECK (base_delivery_fee >= 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Customer, Driver, Vehicles & Addresses
CREATE TABLE customer_profiles (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    default_zone_id UUID NULL REFERENCES service_zones(id),
    notes TEXT NULL
);

CREATE TABLE addresses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    zone_id UUID NOT NULL REFERENCES service_zones(id),
    label VARCHAR(60) NOT NULL,
    street_details TEXT NOT NULL,
    location GEOGRAPHY(Point, 4326) NOT NULL,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_addresses_user ON addresses(user_id);

CREATE TABLE driver_profiles (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    zone_id UUID NULL REFERENCES service_zones(id),
    national_id_hash TEXT NOT NULL,
    is_online BOOLEAN NOT NULL DEFAULT FALSE,
    is_available_for_dispatch BOOLEAN NOT NULL DEFAULT TRUE,
    rating_avg NUMERIC(3,2) NOT NULL DEFAULT 5.00
);

CREATE TABLE vehicles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id) ON DELETE CASCADE,
    vehicle_type VARCHAR(40) NOT NULL,
    plate_number VARCHAR(40) NOT NULL UNIQUE,
    model_name VARCHAR(80) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE driver_locations (
    id BIGSERIAL PRIMARY KEY,
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id) ON DELETE CASCADE,
    location GEOGRAPHY(Point, 4326) NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_driver_locations_geo ON driver_locations USING GIST (location);

-- 4. Restaurants, Staff & Menu
CREATE TABLE restaurants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_user_id UUID NOT NULL REFERENCES users(id),
    zone_id UUID NOT NULL REFERENCES service_zones(id),
    name_ar VARCHAR(140) NOT NULL,
    description_ar TEXT NOT NULL,
    address_text TEXT NOT NULL,
    location GEOGRAPHY(Point, 4326) NOT NULL,
    logo_url TEXT NULL,
    cover_image_url TEXT NULL,
    status VARCHAR(24) NOT NULL CHECK (status IN ('PENDING_REVIEW', 'ACTIVE', 'SUSPENDED')),
    is_temporarily_closed BOOLEAN NOT NULL DEFAULT FALSE,
    working_hours_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    holiday_notes TEXT NULL,
    min_order_amount NUMERIC(14,2) NOT NULL CHECK (min_order_amount >= 0),
    delivery_fee NUMERIC(14,2) NOT NULL CHECK (delivery_fee >= 0),
    delivery_fee_paid_by VARCHAR(16) NOT NULL CHECK (delivery_fee_paid_by IN ('CUSTOMER', 'RESTAURANT')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_restaurants_zone ON restaurants(zone_id);

CREATE TABLE restaurant_staff (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    user_id UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
    staff_title VARCHAR(80) NOT NULL,
    permissions_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name_ar VARCHAR(100) NOT NULL,
    sort_order INT NOT NULL DEFAULT 0
);

CREATE TABLE products (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
    name_ar VARCHAR(140) NOT NULL,
    description_ar TEXT NOT NULL DEFAULT '',
    price NUMERIC(14,2) NOT NULL CHECK (price > 0),
    is_available BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE product_options (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    option_name_ar VARCHAR(100) NOT NULL,
    extra_price NUMERIC(14,2) NOT NULL DEFAULT 0.00 CHECK (extra_price >= 0)
);

CREATE TABLE product_images (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    image_url TEXT NOT NULL,
    sort_order INT NOT NULL DEFAULT 0
);

-- 5. Orders & Deliveries (With Immutable Product Price Snapshots)
CREATE TABLE orders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_number VARCHAR(32) NOT NULL UNIQUE,
    customer_id UUID NOT NULL REFERENCES users(id),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id),
    driver_id UUID NULL REFERENCES driver_profiles(user_id),
    zone_id UUID NOT NULL REFERENCES service_zones(id),
    delivery_address_text TEXT NOT NULL,
    delivery_location GEOGRAPHY(Point, 4326) NOT NULL,
    customer_phone VARCHAR(32) NOT NULL,
    delivery_notes TEXT NULL,
    status VARCHAR(24) NOT NULL CHECK (status IN (
        'PENDING','ACCEPTED','REJECTED','PREPARING','READY',
        'DRIVER_ASSIGNED','PICKED_UP','ON_THE_WAY','DELIVERED','CANCELLED'
    )),
    food_amount_f NUMERIC(14,2) NOT NULL CHECK (food_amount_f >= 0),
    delivery_fee_d NUMERIC(14,2) NOT NULL CHECK (delivery_fee_d >= 0),
    delivery_fee_paid_by VARCHAR(16) NOT NULL CHECK (delivery_fee_paid_by IN ('CUSTOMER', 'RESTAURANT')),
    total_customer_due NUMERIC(14,2) NOT NULL CHECK (total_customer_due >= 0),
    cash_collected_from_customer NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    commission_amount_c NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    commission_rate_snapshot NUMERIC(5,2) NULL,
    is_commission_deducted BOOLEAN NOT NULL DEFAULT FALSE,
    is_delivery_completed BOOLEAN NOT NULL DEFAULT FALSE,
    prep_minutes_estimate INT NULL,
    rejection_or_cancel_reason TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    delivered_at TIMESTAMPTZ NULL
);
CREATE INDEX idx_orders_customer ON orders(customer_id);
CREATE INDEX idx_orders_restaurant ON orders(restaurant_id);
CREATE INDEX idx_orders_driver ON orders(driver_id);
CREATE INDEX idx_orders_status ON orders(status);

CREATE TABLE order_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id UUID NOT NULL REFERENCES products(id),
    product_name_snapshot VARCHAR(140) NOT NULL,
    unit_price_snapshot NUMERIC(14,2) NOT NULL CHECK (unit_price_snapshot > 0),
    selected_options_snapshot JSONB NOT NULL DEFAULT '[]'::jsonb,
    quantity INT NOT NULL CHECK (quantity > 0),
    item_notes TEXT NULL,
    line_total NUMERIC(14,2) NOT NULL CHECK (line_total > 0)
);

CREATE TABLE order_status_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    from_status VARCHAR(24) NULL,
    to_status VARCHAR(24) NOT NULL,
    changed_by_user_id UUID NOT NULL REFERENCES users(id),
    note TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE deliveries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL UNIQUE REFERENCES orders(id) ON DELETE CASCADE,
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    picked_up_at TIMESTAMPTZ NULL,
    delivered_at TIMESTAMPTZ NULL,
    offer_expires_at TIMESTAMPTZ NOT NULL
);

-- 6. Wallets, Topups, Commission Settings, Ledger, Receivables & Settlements
CREATE TABLE driver_wallets (
    driver_id UUID PRIMARY KEY REFERENCES driver_profiles(user_id) ON DELETE CASCADE,
    prepaid_balance_p NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    total_cash_collected NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    total_commissions_deducted NUMERIC(14,2) NOT NULL DEFAULT 0.00,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE wallet_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    driver_id UUID NOT NULL REFERENCES driver_wallets(driver_id),
    order_id UUID NULL REFERENCES orders(id),
    tx_type VARCHAR(48) NOT NULL,
    amount NUMERIC(14,2) NOT NULL,
    balance_before NUMERIC(14,2) NOT NULL,
    balance_after NUMERIC(14,2) NOT NULL,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE topup_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id),
    amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    method VARCHAR(24) NOT NULL CHECK (method IN ('CASH_AT_OFFICE', 'BANK_OR_TRANSFER')),
    status VARCHAR(16) NOT NULL CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
    reviewed_by_user_id UUID NULL REFERENCES users(id),
    review_reason TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    reviewed_at TIMESTAMPTZ NULL
);

CREATE TABLE topup_proofs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    topup_request_id UUID NOT NULL REFERENCES topup_requests(id) ON DELETE CASCADE,
    proof_reference VARCHAR(120) NOT NULL,
    proof_file_url TEXT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE commission_settings (
    id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    commission_rate_percent NUMERIC(5,2) NULL CHECK (commission_rate_percent >= 0 AND commission_rate_percent <= 100),
    updated_by_user_id UUID NULL REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE commission_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    previous_rate_percent NUMERIC(5,2) NULL,
    new_rate_percent NUMERIC(5,2) NULL,
    changed_by_user_id UUID NOT NULL REFERENCES users(id),
    reason TEXT NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE financial_ledger (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NULL REFERENCES orders(id),
    driver_id UUID NULL REFERENCES driver_profiles(user_id),
    restaurant_id UUID NULL REFERENCES restaurants(id),
    entry_type VARCHAR(48) NOT NULL,
    amount NUMERIC(14,2) NOT NULL,
    balance_before NUMERIC(14,2) NULL,
    balance_after NUMERIC(14,2) NULL,
    actor_user_id UUID NOT NULL REFERENCES users(id),
    reason TEXT NOT NULL,
    status VARCHAR(24) NOT NULL DEFAULT 'POSTED',
    reversal_of_ledger_id UUID NULL REFERENCES financial_ledger(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_ledger_order ON financial_ledger(order_id);

CREATE TABLE driver_receivables (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL UNIQUE REFERENCES orders(id),
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id),
    amount_d NUMERIC(14,2) NOT NULL CHECK (amount_d > 0),
    status VARCHAR(16) NOT NULL CHECK (status IN ('UNPAID', 'PAID')),
    settlement_id UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    settled_at TIMESTAMPTZ NULL
);

CREATE TABLE restaurant_settlements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id),
    driver_id UUID NOT NULL REFERENCES driver_profiles(user_id),
    amount_paid NUMERIC(14,2) NOT NULL CHECK (amount_paid > 0),
    reference_number VARCHAR(100) NOT NULL,
    notes TEXT NOT NULL,
    recorded_by_user_id UUID NOT NULL REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. Complaints, Reviews, Favorites, Promotions, Notifications, Audit Logs, Platform Settings
CREATE TABLE complaints (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NULL REFERENCES orders(id),
    customer_id UUID NOT NULL REFERENCES users(id),
    category VARCHAR(80) NOT NULL,
    priority VARCHAR(16) NOT NULL CHECK (priority IN ('LOW', 'MEDIUM', 'HIGH', 'CRITICAL')),
    description TEXT NOT NULL,
    status VARCHAR(16) NOT NULL CHECK (status IN ('OPEN', 'IN_REVIEW', 'RESOLVED', 'CLOSED')),
    assigned_admin_id UUID NULL REFERENCES users(id),
    resolution_note TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE reviews (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL UNIQUE REFERENCES orders(id),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id),
    customer_id UUID NOT NULL REFERENCES users(id),
    rating SMALLINT NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE favorites (
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, restaurant_id)
);

CREATE TABLE promotions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    title_ar VARCHAR(140) NOT NULL,
    details_ar TEXT NOT NULL,
    discount_label VARCHAR(48) NOT NULL,
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL,
    status VARCHAR(24) NOT NULL CHECK (status IN ('DRAFT', 'PENDING_APPROVAL', 'APPROVED', 'REJECTED')),
    created_by_user_id UUID NOT NULL REFERENCES users(id),
    reviewed_by_user_id UUID NULL REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title VARCHAR(140) NOT NULL,
    body TEXT NOT NULL,
    related_order_id UUID NULL REFERENCES orders(id),
    channel VARCHAR(24) NOT NULL DEFAULT 'IN_APP',
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_user_id UUID NOT NULL REFERENCES users(id),
    action_type VARCHAR(80) NOT NULL,
    entity_type VARCHAR(60) NOT NULL,
    entity_id VARCHAR(80) NOT NULL,
    previous_value TEXT NULL,
    new_value TEXT NULL,
    reason TEXT NOT NULL,
    request_reference VARCHAR(120) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_audit_actor ON audit_logs(actor_user_id);

CREATE TABLE platform_settings (
    id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    official_currency_label VARCHAR(24) NULL,
    low_balance_warning_threshold NUMERIC(14,2) NOT NULL DEFAULT 5000.00,
    driver_offer_timeout_seconds INT NOT NULL DEFAULT 30 CHECK (driver_offer_timeout_seconds BETWEEN 10 AND 300),
    settlement_schedule_policy TEXT NULL,
    refund_policy TEXT NULL,
    cancellation_policy TEXT NULL,
    ban_policy TEXT NULL,
    otp_provider_mode VARCHAR(40) NOT NULL DEFAULT 'UNCONFIGURED',
    maps_provider_mode VARCHAR(40) NOT NULL DEFAULT 'UNCONFIGURED',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Enforce immutability of financial_ledger & audit_logs at DB level!
CREATE OR REPLACE FUNCTION prevent_mutation() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'Direct UPDATE or DELETE on immutable table % is forbidden. Post a reversal entry instead.', TG_TABLE_NAME;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_immutable_financial_ledger
    BEFORE UPDATE OR DELETE ON financial_ledger
    FOR EACH ROW EXECUTE FUNCTION prevent_mutation();

CREATE TRIGGER trg_immutable_audit_logs
    BEFORE UPDATE OR DELETE ON audit_logs
    FOR EACH ROW EXECUTE FUNCTION prevent_mutation();

-- Seed static RBAC roles & empty platform/commission configuration rows
INSERT INTO roles (code, name_ar) VALUES
    ('CUSTOMER', 'زبون'),
    ('DRIVER', 'سائق'),
    ('RESTAURANT_OWNER', 'مالك مطعم'),
    ('RESTAURANT_STAFF', 'موظف مطعم'),
    ('ADMIN', 'مشرف إدارة'),
    ('SUPER_ADMIN', 'مدير عام')
ON CONFLICT (code) DO NOTHING;

INSERT INTO commission_settings (id, commission_rate_percent) VALUES (1, NULL) ON CONFLICT (id) DO NOTHING;
INSERT INTO platform_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
