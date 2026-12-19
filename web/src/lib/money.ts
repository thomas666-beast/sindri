import type { Currency } from '../api/wallet';
import { api } from '../api';

// Amounts are integers in the currency's minor unit (cents, satoshi, …).
// BTC has 8 decimals and USDT 6, so all parsing/formatting is string based
// to stay exact (no float rounding like 0.1 * 1e8 = 10000000.000000002).

let cachedCurrencies: Currency[] | null = null;
let pendingCurrencies: Promise<Currency[]> | null = null;
// Every currency, including disabled ones, keyed by code. Used as a
// formatting fallback for balances in a currency that was turned off.
const allByCode = new Map<string, Currency>();

// getCurrencies returns the ENABLED currencies (CURRENCIES order; the first
// one is the default). One request per page load; disabled ones are kept
// in allByCode for formatting only.
export async function getCurrencies(): Promise<Currency[]> {
  if (cachedCurrencies) return cachedCurrencies;
  if (pendingCurrencies) return pendingCurrencies;

  pendingCurrencies = api
    .get<{ data: Currency[] }>('/currencies', { params: { all: 1 } })
    .then((res) => {
      const all = res.data.data;
      for (const c of all) allByCode.set(c.code, c);
      cachedCurrencies = all.filter((c) => c.active !== false);
      pendingCurrencies = null;
      return cachedCurrencies;
    })
    .catch((err) => {
      pendingCurrencies = null;
      throw err;
    });

  return pendingCurrencies;
}

/** First enabled currency = the configured default (CURRENCIES[0]). */
export function defaultCurrency(currencies: Currency[]): string {
  return currencies[0]?.code ?? '';
}

function find(currencies: Currency[], code: string): Currency | undefined {
  return currencies.find((x) => x.code === code) ?? allByCode.get(code);
}

// digitsFor returns the number of decimal places for a currency.
//
// Two states are distinguished:
//   - currencies.length === 0 → the list hasn't loaded yet. We return 2
//     (the ISO-4217 majority) so computed previews don't crash during the
//     first paint. The value will be correct once the list arrives.
//   - currencies.length > 0 but code is missing (also from the disabled
//     list) → a real bug: the backend sent us a currency code we don't
//     know. Throw, so the bug surfaces instead of rendering wrong digits.
export function digitsFor(currencies: Currency[], code: string): number {
  if (currencies.length === 0) {
    return 2;
  }
  const c = find(currencies, code);
  if (!c) {
    throw new Error(`money: unknown currency ${code} (backend sent a code we don't know)`);
  }
  return c.decimal_digits;
}

// symbolFor returns the currency's display symbol, or the code itself.
export function symbolFor(currencies: Currency[], code: string): string {
  return find(currencies, code)?.symbol ?? code;
}

// labelFor gives a human label, e.g. "USDT (TRC20)", "BTC", "EUR".
export function labelFor(currencies: Currency[], code: string): string {
  const c = find(currencies, code);
  if (!c) return code;
  if (c.network) return `${code.split('_')[0]} (${c.network})`;
  return c.code;
}

// toDecimalString converts minor units to a decimal string, exactly.
//   (5025, 2) → "50.25"   (1, 8) → "0.00000001"   (-150, 2) → "-1.50"
function toDecimalString(units: number, digits: number): string {
  const neg = units < 0;
  let s = String(Math.abs(Math.trunc(units)));
  if (digits > 0) {
    s = s.padStart(digits + 1, '0');
    s = `${s.slice(0, -digits)}.${s.slice(-digits)}`;
  }
  return neg ? `-${s}` : s;
}

export function fmtAmount(
  currencies: Currency[],
  cents: number,
  code: string,
): string {
  return toDecimalString(cents, digitsFor(currencies, code));
}

export function fmtWithSymbol(
  currencies: Currency[],
  cents: number,
  code: string,
): string {
  return `${symbolFor(currencies, code)} ${fmtAmount(currencies, cents, code)}`;
}

// Parse user-typed amounts into integer minor units, exactly.
//   "50.25"      with 2 digits → 5025
//   "50"         with 2 digits → 5000
//   "50,25"      with 2 digits → 5025 (comma accepted)
//   "5000"       with 0 digits (JPY) → 5000
//   "0.00000001" with 8 digits (BTC) → 1
// More decimals than the currency allows → null (rejected, not rounded).
export function parseAmount(
  input: string | number | null,
  decimalDigits: number,
): number | null {
  if (input == null || input === '') return null;
  const raw = String(input).trim().replace(/,/g, '.');
  const m = /^(\d*)(?:\.(\d*))?$/.exec(raw);
  if (!m || (m[1] === '' && (m[2] ?? '') === '')) return null;
  const whole = m[1] || '0';
  const frac = (m[2] ?? '').replace(/0+$/, '');
  if (frac.length > decimalDigits) return null;
  const units = Number(whole + frac.padEnd(decimalDigits, '0'));
  if (!Number.isSafeInteger(units)) return null;
  return units;
}

// Convert integer cents back to a decimal string for editing.
//   5025 with 2 digits → "50.25"
//   5000 with 0 digits → "5000"
export function formatForInput(cents: number, decimalDigits: number): string {
  return toDecimalString(cents, decimalDigits);
}

// HTML <input step> for a currency: "0.01", "0.00000001", "1".
export function stepFor(decimalDigits: number): string {
  return decimalDigits === 0 ? '1' : `0.${'0'.repeat(decimalDigits - 1)}1`;
}
