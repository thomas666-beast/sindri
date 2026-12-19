-- name: ListCurrencies :many
SELECT code, name, symbol, decimal_digits, is_active, kind, network, sort_order
FROM currencies
WHERE is_active = TRUE
ORDER BY sort_order, code;

-- name: GetCurrency :one
SELECT code, name, symbol, decimal_digits, is_active, kind, network, sort_order
FROM currencies
WHERE code = $1;

-- name: CountCurrencies :one
SELECT count(*) FROM currencies;

-- name: ListAllCurrencyCodes :many
SELECT code FROM currencies ORDER BY code;

-- name: SyncActiveCurrencies :exec
-- Enables exactly the given codes (in the given order) and disables the rest.
-- array_position gives the 1-based index used for sort_order.
UPDATE currencies
SET is_active  = (code = ANY(sqlc.arg('codes')::text[])),
    sort_order = COALESCE(array_position(sqlc.arg('codes')::text[], code::text), 0)::smallint;

-- name: DefaultCurrency :one
SELECT code FROM currencies
WHERE is_active = TRUE
ORDER BY sort_order, code
LIMIT 1;

-- name: ListAllCurrencies :many
-- Every currency, including disabled ones (for formatting old balances).
SELECT code, name, symbol, decimal_digits, is_active, kind, network, sort_order
FROM currencies
ORDER BY is_active DESC, sort_order, code;
