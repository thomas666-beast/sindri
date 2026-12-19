package currency

import (
	"context"
	"fmt"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/thomas666-beast/sindri/internal/db/dbgen"
)

type Currency struct {
	Code          string `json:"code"`
	Name          string `json:"name"`
	Symbol        string `json:"symbol"`
	DecimalDigits int16  `json:"decimal_digits"`
	Kind          string `json:"kind"`
	Network       string `json:"network,omitempty"`
	Active        bool   `json:"active"`
}

// Service serves currency metadata. The active list changes only when the
// API restarts with a different CURRENCIES value, so it is cached in memory
// for cacheTTL — GET /currencies is hit on almost every page load.
type Service struct {
	q dbgen.Querier

	mu        sync.RWMutex
	cached    []Currency
	cachedAll []Currency
	cachedAt  time.Time
}

const cacheTTL = time.Minute

func NewService(q dbgen.Querier) *Service {
	return &Service{q: q}
}

// List returns the enabled currencies in CURRENCIES order.
func (s *Service) List(ctx context.Context) ([]Currency, error) {
	active, _, err := s.load(ctx)
	return active, err
}

// ListAll returns every currency (enabled first). Disabled ones are needed
// to format balances users still hold after a currency was turned off.
func (s *Service) ListAll(ctx context.Context) ([]Currency, error) {
	_, all, err := s.load(ctx)
	return all, err
}

func (s *Service) load(ctx context.Context) ([]Currency, []Currency, error) {
	s.mu.RLock()
	if s.cachedAll != nil && time.Since(s.cachedAt) < cacheTTL {
		a, b := s.cached, s.cachedAll
		s.mu.RUnlock()
		return a, b, nil
	}
	s.mu.RUnlock()

	rows, err := s.q.ListAllCurrencies(ctx)
	if err != nil {
		return nil, nil, fmt.Errorf("list currencies: %w", err)
	}

	all := make([]Currency, 0, len(rows))
	active := make([]Currency, 0, len(rows))
	for _, r := range rows {
		c := Currency{
			Code:          r.Code,
			Name:          r.Name,
			Symbol:        r.Symbol,
			DecimalDigits: r.DecimalDigits,
			Kind:          r.Kind,
			Network:       deref(r.Network),
			Active:        r.IsActive,
		}
		all = append(all, c)
		if c.Active {
			active = append(active, c)
		}
	}

	s.mu.Lock()
	s.cached, s.cachedAll, s.cachedAt = active, all, time.Now()
	s.mu.Unlock()
	return active, all, nil
}

func (s *Service) Get(ctx context.Context, code string) (*Currency, error) {
	row, err := s.q.GetCurrency(ctx, code)
	if err != nil {
		return nil, fmt.Errorf("get currency %q: %w", code, err)
	}
	return &Currency{
		Code:          row.Code,
		Name:          row.Name,
		Symbol:        row.Symbol,
		DecimalDigits: row.DecimalDigits,
		Kind:          row.Kind,
		Network:       deref(row.Network),
		Active:        row.IsActive,
	}, nil
}

// Default returns the first enabled currency (first entry of CURRENCIES).
func (s *Service) Default(ctx context.Context) (string, error) {
	return s.q.DefaultCurrency(ctx)
}

// Sync enables exactly the given codes (in that order) and disables every
// other currency. Unknown codes are an error so a typo in CURRENCIES fails
// the boot instead of silently hiding a currency.
//
// Wallets in a disabled currency are kept; users can still see and withdraw
// them, but new deposits, products and invoices are rejected.
func (s *Service) Sync(ctx context.Context, codes []string) error {
	if len(codes) == 0 {
		return fmt.Errorf("currency sync: no codes given")
	}
	known, err := s.q.ListAllCurrencyCodes(ctx)
	if err != nil {
		return fmt.Errorf("currency sync: list codes: %w", err)
	}
	set := make(map[string]struct{}, len(known))
	for _, k := range known {
		set[k] = struct{}{}
	}
	var unknown []string
	for _, c := range codes {
		if _, ok := set[c]; !ok {
			unknown = append(unknown, c)
		}
	}
	if len(unknown) > 0 {
		sort.Strings(known)
		return fmt.Errorf("CURRENCIES contains unknown code(s) %s; available: %s",
			strings.Join(unknown, ","), strings.Join(known, ","))
	}
	if err := s.q.SyncActiveCurrencies(ctx, codes); err != nil {
		return fmt.Errorf("currency sync: %w", err)
	}

	s.mu.Lock()
	s.cached, s.cachedAll = nil, nil
	s.mu.Unlock()
	return nil
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}
