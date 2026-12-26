package coupon

import (
	"regexp"
	"strconv"
	"strings"

	"github.com/AF2B/fintrack-domain/money"
)

const (
	centDigits     = 2
	quantityDigits = 4
	// maxWholeDigits keeps every number far from the limit of an int64.
	maxWholeDigits = 11
	decimalBase    = 10
	// roundUpFrom is the first digit that rounds the one before it up.
	roundUpFrom = '5'
)

// decimalPattern is a number with a point before the decimals.
var decimalPattern = regexp.MustCompile(`^\d+(?:\.\d+)?$`)

// groupedPattern is a number of a page whose points separate thousands: 1.234,5.
var groupedPattern = regexp.MustCompile(`^\d{1,3}(?:\.\d{3})+(?:,\d+)?$`)

// pagePoint writes a number of a page with a point before the decimals. A few pages
// already have it, as in 1.0000.
func pagePoint(text string) string {
	if groupedPattern.MatchString(text) {
		text = strings.ReplaceAll(text, ".", "")
	}
	return strings.Replace(text, ",", ".", 1)
}

// parseCents reads an amount with a point before the decimals. What is after the
// cents is rounded, half up.
func parseCents(text string) (money.Cents, bool) {
	units, isNumber := parseDecimal(text, centDigits)
	return money.Cents(units), isNumber
}

func parseQuantity(text string) (Quantity, bool) {
	units, isNumber := parseDecimal(text, quantityDigits)
	return Quantity(units), isNumber
}

// parseDecimal reads a number as a whole one of its smallest units, digit by digit: no
// binary fraction is ever involved.
//
// Parameters:
//   - text: number with a point before the decimals
//   - digits: how many decimals to keep, rounding half up
func parseDecimal(text string, digits int) (int64, bool) {
	if !decimalPattern.MatchString(text) {
		return 0, false
	}
	whole, decimals, _ := strings.Cut(text, ".")
	if len(whole) > maxWholeDigits {
		return 0, false
	}
	padded := decimals + strings.Repeat("0", digits+1)
	units, err := strconv.ParseInt(whole+padded[:digits], decimalBase, 64)
	if err != nil {
		return 0, false
	}
	if padded[digits] >= roundUpFrom {
		units++
	}
	return units, true
}
