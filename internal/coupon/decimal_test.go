package coupon

import (
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestParseDecimalRoundsHalfUp(t *testing.T) {
	tests := []struct {
		text string
		want int64
		ok   bool
	}{
		{"0", 0, true},
		{"12", 1200, true},
		{"12.3", 1230, true},
		{"5.894", 589, true},
		{"5.895", 590, true},
		{"0.999", 100, true},
		{"99999999999.99", 9999999999999, true},
		{"100000000000", 0, false},
		{"", 0, false},
		{".5", 0, false},
		{"1,5", 0, false},
		{"-1", 0, false},
		{"1e3", 0, false},
	}
	for _, test := range tests {
		t.Run(test.text, func(t *testing.T) {
			got, ok := parseDecimal(test.text, centDigits)
			require.Equal(t, test.ok, ok)
			require.Equal(t, test.want, got)
		})
	}
}

func TestPagePointKeepsTheDecimals(t *testing.T) {
	tests := map[string]string{
		"2": "2", "0,558": "0.558", "1.0000": "1.0000", "2.5": "2.5",
		"1.234": "1234", "1.234,5": "1234.5", "1.234.567,89": "1234567.89", "1234,5": "1234.5",
	}
	for text, want := range tests {
		t.Run(text, func(t *testing.T) { require.Equal(t, want, pagePoint(text)) })
	}
}

// Every amount in cents is read back from its text, in a page and in a document.
func FuzzAmountsAreReadBack(f *testing.F) {
	f.Add(uint32(123456789))
	f.Fuzz(func(t *testing.T, cents uint32) {
		text := fmt.Sprintf("%d.%02d", cents/100, cents%100)

		got, ok := parseCents(text)
		require.True(t, ok)
		require.EqualValues(t, cents, got)

		got, ok = parseCents(pagePoint(strings.Replace(text, ".", ",", 1)))
		require.True(t, ok)
		require.EqualValues(t, cents, got)
	})
}
