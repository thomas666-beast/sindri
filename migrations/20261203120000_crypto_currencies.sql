-- +goose Up
-- +goose StatementBegin

-- ═══════════════════════════════════════════════════════════════════════════
-- Crypto-ready currencies (ADR-018)
--
--   * code widened from CHAR(3) to VARCHAR(16) so network-specific tokens
--     fit: BTC, USDT_TRC20, USDT_ERC20.
--   * decimal_digits widened to 0..8 (BTC = 8 / satoshi, USDT = 6).
--   * kind / network / sort_order describe the currency for the UI.
--     sort_order and is_active are rewritten on every API boot from the
--     CURRENCIES env var (see internal/currency.Sync).
-- ═══════════════════════════════════════════════════════════════════════════

-- FKs must be dropped while the referenced column changes type.
ALTER TABLE users               DROP CONSTRAINT users_preferred_currency_fkey;
ALTER TABLE products            DROP CONSTRAINT products_currency_code_fkey;
ALTER TABLE wallets             DROP CONSTRAINT wallets_currency_code_fkey;
ALTER TABLE orders              DROP CONSTRAINT orders_currency_code_fkey;
ALTER TABLE wallet_transactions DROP CONSTRAINT wallet_transactions_currency_code_fkey;
ALTER TABLE withdrawal_requests DROP CONSTRAINT withdrawal_requests_currency_code_fkey;

ALTER TABLE currencies          ALTER COLUMN code               TYPE VARCHAR(16);
ALTER TABLE users               ALTER COLUMN preferred_currency TYPE VARCHAR(16);
ALTER TABLE products            ALTER COLUMN currency_code      TYPE VARCHAR(16);
ALTER TABLE wallets             ALTER COLUMN currency_code      TYPE VARCHAR(16);
ALTER TABLE orders              ALTER COLUMN currency_code      TYPE VARCHAR(16);
ALTER TABLE wallet_transactions ALTER COLUMN currency_code      TYPE VARCHAR(16);
ALTER TABLE withdrawal_requests ALTER COLUMN currency_code      TYPE VARCHAR(16);

ALTER TABLE users               ADD CONSTRAINT users_preferred_currency_fkey     FOREIGN KEY (preferred_currency) REFERENCES currencies(code);
ALTER TABLE products            ADD CONSTRAINT products_currency_code_fkey       FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE wallets             ADD CONSTRAINT wallets_currency_code_fkey        FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE orders              ADD CONSTRAINT orders_currency_code_fkey         FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE wallet_transactions ADD CONSTRAINT wallet_transactions_currency_code_fkey FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE withdrawal_requests ADD CONSTRAINT withdrawal_requests_currency_code_fkey FOREIGN KEY (currency_code) REFERENCES currencies(code);

ALTER TABLE currencies DROP CONSTRAINT currencies_decimal_digits_check;
ALTER TABLE currencies ADD CONSTRAINT currencies_decimal_digits_check CHECK (decimal_digits BETWEEN 0 AND 8);
ALTER TABLE currencies ADD CONSTRAINT currencies_code_format_check CHECK (code ~ '^[A-Z0-9_]{2,16}$');

ALTER TABLE currencies ADD COLUMN kind       TEXT     NOT NULL DEFAULT 'fiat' CHECK (kind IN ('fiat','crypto'));
ALTER TABLE currencies ADD COLUMN network    TEXT     NULL;
ALTER TABLE currencies ADD COLUMN sort_order SMALLINT NOT NULL DEFAULT 0;

INSERT INTO currencies (code, name, symbol, decimal_digits, kind, network) VALUES
    ('BTC',        'Bitcoin',                 '₿',    8, 'crypto', 'BTC'),
    ('USDT_TRC20', 'Tether USD (TRC20)',      '₮',    6, 'crypto', 'TRC20'),
    ('USDT_ERC20', 'Tether USD (ERC20)',      '₮',    6, 'crypto', 'ERC20')
ON CONFLICT (code) DO NOTHING;

-- Sensible order until the API boots and applies CURRENCIES.
UPDATE currencies SET sort_order = CASE code WHEN 'USD' THEN 1 WHEN 'EUR' THEN 2 ELSE 100 END;

-- Validation target for "exists:active_currencies,code". New deposits,
-- products and invoices must use an enabled currency; withdrawals keep
-- using the base table so users can always take money out of a currency
-- that was switched off.
CREATE VIEW active_currencies AS
    SELECT code, name, symbol, decimal_digits, kind, network, sort_order
    FROM currencies
    WHERE is_active = TRUE;

CREATE INDEX currencies_active_sort_idx ON currencies (sort_order, code) WHERE is_active;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DROP INDEX IF EXISTS currencies_active_sort_idx;
DROP VIEW IF EXISTS active_currencies;

-- Fails loudly if any wallet/order still uses a crypto currency — that is
-- intended: rolling back must not silently destroy balances.
DELETE FROM currencies WHERE code IN ('BTC','USDT_TRC20','USDT_ERC20');

ALTER TABLE currencies DROP COLUMN sort_order;
ALTER TABLE currencies DROP COLUMN network;
ALTER TABLE currencies DROP COLUMN kind;
ALTER TABLE currencies DROP CONSTRAINT currencies_code_format_check;
ALTER TABLE currencies DROP CONSTRAINT currencies_decimal_digits_check;
ALTER TABLE currencies ADD CONSTRAINT currencies_decimal_digits_check CHECK (decimal_digits BETWEEN 0 AND 4);

ALTER TABLE users               DROP CONSTRAINT users_preferred_currency_fkey;
ALTER TABLE products            DROP CONSTRAINT products_currency_code_fkey;
ALTER TABLE wallets             DROP CONSTRAINT wallets_currency_code_fkey;
ALTER TABLE orders              DROP CONSTRAINT orders_currency_code_fkey;
ALTER TABLE wallet_transactions DROP CONSTRAINT wallet_transactions_currency_code_fkey;
ALTER TABLE withdrawal_requests DROP CONSTRAINT withdrawal_requests_currency_code_fkey;

ALTER TABLE currencies          ALTER COLUMN code               TYPE CHAR(3);
ALTER TABLE users               ALTER COLUMN preferred_currency TYPE CHAR(3);
ALTER TABLE products            ALTER COLUMN currency_code      TYPE CHAR(3);
ALTER TABLE wallets             ALTER COLUMN currency_code      TYPE CHAR(3);
ALTER TABLE orders              ALTER COLUMN currency_code      TYPE CHAR(3);
ALTER TABLE wallet_transactions ALTER COLUMN currency_code      TYPE CHAR(3);
ALTER TABLE withdrawal_requests ALTER COLUMN currency_code      TYPE CHAR(3);

ALTER TABLE users               ADD CONSTRAINT users_preferred_currency_fkey     FOREIGN KEY (preferred_currency) REFERENCES currencies(code);
ALTER TABLE products            ADD CONSTRAINT products_currency_code_fkey       FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE wallets             ADD CONSTRAINT wallets_currency_code_fkey        FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE orders              ADD CONSTRAINT orders_currency_code_fkey         FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE wallet_transactions ADD CONSTRAINT wallet_transactions_currency_code_fkey FOREIGN KEY (currency_code) REFERENCES currencies(code);
ALTER TABLE withdrawal_requests ADD CONSTRAINT withdrawal_requests_currency_code_fkey FOREIGN KEY (currency_code) REFERENCES currencies(code);
-- +goose StatementEnd
