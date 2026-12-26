// Package coupon reads the fiscal coupon of a purchase: what was bought, where and
// for how much. It never returns anything about who bought it.
package coupon

import (
	"bytes"
	"errors"
	"unicode/utf8"

	"github.com/AF2B/fintrack-domain/calendar"
	"github.com/AF2B/fintrack-domain/money"
)

const (
	// maxItems is more than any purchase has.
	maxItems = 1000
	// The largest values of an item, which are the ones that the ledger accepts.
	maxTextLength             = 200
	maxQuantity   Quantity    = 100_000 * 10_000
	maxUnitPrice  money.Cents = 100_000_000
	// expectedItems fits most purchases without growing.
	expectedItems = 64
)

// ErrUnreadable reports a content that is not a coupon, or that misses a part of it.
var ErrUnreadable = errors.New("not a fiscal coupon")

// Quantity is how much was bought, in ten-thousandths of the unit: the most precise
// that a coupon has.
type Quantity int64

// Coupon is a purchase, as the store declared it.
type Coupon struct {
	Key   Key           `json:"access_key"`
	Store string        `json:"store"`
	Date  calendar.Date `json:"date"`
	// Total is what was paid, after every discount.
	Total money.Cents `json:"total_cents"`
	Items []Item      `json:"items"`
}

// Item is a line of the coupon.
type Item struct {
	Description string `json:"description"`
	// Code is the one of the store: another store has another for the same product.
	Code     string   `json:"code"`
	Quantity Quantity `json:"quantity_e4"`
	Unit     string   `json:"unit"`
	// UnitPrice is rounded to the cent: fuel, for instance, has a third digit.
	UnitPrice money.Cents `json:"unit_price_cents"`
	Total     money.Cents `json:"total_cents"`
}

// Read finds the coupon in a consultation page of a tax office, or in the XML of a
// fiscal document.
//
// Parameters:
//   - content: the page or the XML, in UTF-8 or in Latin-1
//   - known: key that the link already told, which wins, or an empty one
//
// The error is [ErrUnreadable] when a part of the coupon is missing.
func Read(content []byte, known Key) (*Coupon, error) {
	text := toUTF8(content)
	read := readPage
	if bytes.Contains(text, []byte("<"+documentElement)) { // a script may have the word alone
		read = readDocument
	}
	found, err := read(text)
	if err != nil {
		return nil, err
	}
	if known != "" {
		found.Key = known
	}
	if !found.isComplete() {
		return nil, ErrUnreadable
	}
	return found, nil
}

func (c *Coupon) isComplete() bool {
	if c.Key == "" || !isName(c.Store) || c.Date.IsZero() || c.Total <= 0 || c.Total > money.MaxAmount ||
		len(c.Items) == 0 || len(c.Items) > maxItems {
		return false
	}
	for index := range c.Items {
		if !c.Items[index].isComplete() {
			return false
		}
	}
	return true
}

// isComplete accepts an item for nothing, such as a gift.
func (i *Item) isComplete() bool {
	return isName(i.Description) &&
		utf8.RuneCountInString(i.Code) <= maxTextLength && utf8.RuneCountInString(i.Unit) <= maxTextLength &&
		i.Quantity > 0 && i.Quantity <= maxQuantity &&
		i.UnitPrice >= 0 && i.UnitPrice <= maxUnitPrice &&
		i.Total >= 0 && i.Total <= money.MaxAmount
}

func isName(text string) bool {
	return text != "" && utf8.RuneCountInString(text) <= maxTextLength
}

// toUTF8 converts a Latin-1 content, where every byte is the number of its character.
func toUTF8(content []byte) []byte {
	if utf8.Valid(content) {
		return content
	}
	converted := make([]byte, 0, len(content)+len(content)/utf8.UTFMax)
	for _, character := range content {
		converted = utf8.AppendRune(converted, rune(character))
	}
	return converted
}
