package config

import (
	"reflect"
	"testing"
)

func TestParseCurrencies(t *testing.T) {
	got, err := ParseCurrencies(" usd , btc,USDT_TRC20,usd ,,")
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"USD", "BTC", "USDT_TRC20"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v want %v", got, want)
	}
	for _, bad := range []string{"", " , ", "US-D", "X"} {
		if _, err := ParseCurrencies(bad); err == nil {
			t.Fatalf("expected error for %q", bad)
		}
	}
}
