-- 0001_initial_schema.sql
-- Relational schema for the grey capability apps (Balance Enquiry, Transaction
-- Details, Statement Request, Change of Address, Cheque Book Request, KYC Update).
-- No raw Aadhaar/PAN values are stored: only last-4 digits or tokens.
-- Target: PostgreSQL 16 (Amazon RDS). Contains no seed data.
-- Source of truth: apps/capability/migrations/0001_initial_schema.sql. Keep this copy identical.

BEGIN;

CREATE TABLE customers (
    customer_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name       text        NOT NULL,
    date_of_birth   date,
    email           text,
    mobile_number   text,
    status          text        NOT NULL DEFAULT 'ACTIVE'
                    CHECK (status IN ('ACTIVE', 'SUSPENDED', 'CLOSED')),
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE kyc_records (
    kyc_id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id         uuid        NOT NULL REFERENCES customers (customer_id),
    kyc_status          text        NOT NULL DEFAULT 'PENDING'
                        CHECK (kyc_status IN ('PENDING', 'VERIFIED', 'REJECTED', 'EXPIRED')),
    id_type             text        NOT NULL
                        CHECK (id_type IN ('AADHAAR', 'PAN', 'PASSPORT', 'DRIVING_LICENCE', 'VOTER_ID')),
    id_number_last4     varchar(4),
    id_number_token     text,
    verified_at         timestamptz,
    expires_at          timestamptz,
    created_at          timestamptz NOT NULL DEFAULT now(),
    CHECK (id_number_last4 IS NULL OR id_number_last4 ~ '^[0-9A-Za-z]{4}$'),
    CHECK (verified_at IS NULL OR kyc_status = 'VERIFIED')
);
CREATE INDEX kyc_records_customer_idx ON kyc_records (customer_id);

CREATE TABLE accounts (
    account_id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id         uuid           NOT NULL REFERENCES customers (customer_id),
    account_number      varchar(20)    NOT NULL UNIQUE,
    account_type        text           NOT NULL
                        CHECK (account_type IN ('SAVINGS', 'CURRENT')),
    currency            char(3)        NOT NULL DEFAULT 'INR',
    status              text           NOT NULL DEFAULT 'ACTIVE'
                        CHECK (status IN ('ACTIVE', 'DORMANT', 'FROZEN', 'CLOSED')),
    -- Snapshot maintained by the transaction pipeline; balance enquiry reads these.
    ledger_balance      numeric(18,2)  NOT NULL DEFAULT 0,
    available_balance   numeric(18,2)  NOT NULL DEFAULT 0,
    balance_as_of       timestamptz    NOT NULL DEFAULT now(),
    opened_at           date           NOT NULL DEFAULT current_date,
    created_at          timestamptz    NOT NULL DEFAULT now(),
    updated_at          timestamptz    NOT NULL DEFAULT now()
);
CREATE INDEX accounts_customer_idx ON accounts (customer_id);

CREATE TABLE addresses (
    address_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id     uuid        NOT NULL REFERENCES customers (customer_id),
    address_type    text        NOT NULL
                    CHECK (address_type IN ('RESIDENTIAL', 'MAILING', 'PERMANENT')),
    line1           text        NOT NULL,
    line2           text,
    city            text        NOT NULL,
    state           text        NOT NULL,
    postal_code     varchar(10) NOT NULL,
    country         char(2)     NOT NULL DEFAULT 'IN',
    is_current      boolean     NOT NULL DEFAULT true,
    effective_from  timestamptz NOT NULL DEFAULT now(),
    effective_to    timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now(),
    CHECK (effective_to IS NULL OR effective_to > effective_from),
    CHECK (is_current = (effective_to IS NULL))
);
-- Only one current address per customer and type. Change of Address closes the old row.
CREATE UNIQUE INDEX addresses_one_current_idx
    ON addresses (customer_id, address_type) WHERE is_current;

CREATE TABLE transactions (
    transaction_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id          uuid           NOT NULL REFERENCES accounts (account_id),
    posted_at           timestamptz    NOT NULL DEFAULT now(),
    value_date          date           NOT NULL DEFAULT current_date,
    direction           text           NOT NULL CHECK (direction IN ('CREDIT', 'DEBIT')),
    amount              numeric(18,2)  NOT NULL CHECK (amount > 0),
    balance_after       numeric(18,2)  NOT NULL,
    channel             text           NOT NULL
                        CHECK (channel IN ('UPI', 'NEFT', 'RTGS', 'IMPS', 'CARD', 'CHEQUE', 'CASH', 'INTERNAL')),
    counterparty_name   text,
    reference           varchar(64),
    description         text,
    created_at          timestamptz    NOT NULL DEFAULT now()
);
CREATE INDEX transactions_account_posted_idx ON transactions (account_id, posted_at DESC);

CREATE TABLE statement_requests (
    request_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id      uuid        NOT NULL REFERENCES accounts (account_id),
    period_from     date        NOT NULL,
    period_to       date        NOT NULL,
    delivery_mode   text        NOT NULL CHECK (delivery_mode IN ('EMAIL', 'POST', 'PORTAL')),
    status          text        NOT NULL DEFAULT 'REQUESTED'
                    CHECK (status IN ('REQUESTED', 'PROCESSING', 'READY', 'DELIVERED', 'FAILED')),
    requested_at    timestamptz NOT NULL DEFAULT now(),
    completed_at    timestamptz,
    CHECK (period_to >= period_from)
);
CREATE INDEX statement_requests_account_idx ON statement_requests (account_id);

CREATE TABLE cheque_book_requests (
    request_id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id          uuid        NOT NULL REFERENCES accounts (account_id),
    leaves              smallint    NOT NULL CHECK (leaves IN (10, 20, 50)),
    delivery_address_id uuid        REFERENCES addresses (address_id),
    status              text        NOT NULL DEFAULT 'REQUESTED'
                        CHECK (status IN ('REQUESTED', 'DISPATCHED', 'DELIVERED', 'CANCELLED')),
    requested_at        timestamptz NOT NULL DEFAULT now(),
    dispatched_at       timestamptz
);
CREATE INDEX cheque_book_requests_account_idx ON cheque_book_requests (account_id);

CREATE TABLE audit_log (
    audit_id        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    occurred_at     timestamptz NOT NULL DEFAULT now(),
    actor           text        NOT NULL,
    action          text        NOT NULL,
    entity_type     text        NOT NULL,
    entity_id       uuid,
    details         jsonb       NOT NULL DEFAULT '{}'::jsonb
);
CREATE INDEX audit_log_entity_idx ON audit_log (entity_type, entity_id);

COMMIT;
