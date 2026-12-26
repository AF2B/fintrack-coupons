package coupon

import (
	"bytes"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"strings"
	"unicode"

	"github.com/AF2B/fintrack-domain/calendar"
	"github.com/AF2B/fintrack-domain/money"
)

const (
	documentElement = "infNFe"
	keyPrefix       = "NFe"
	dayLength       = len("2026-04-15")
)

// document is what the XML of a fiscal document says about a purchase. It also has who
// bought it, which is never read.
type document struct {
	ID       string            `xml:"Id,attr"`
	IssuedAt string            `xml:"ide>dhEmi"`
	Store    string            `xml:"emit>xNome"`
	Products []documentProduct `xml:"det>prod"`
	Total    string            `xml:"total>ICMSTot>vNF"`
}

type documentProduct struct {
	Code        string `xml:"cProd"`
	Description string `xml:"xProd"`
	Unit        string `xml:"uCom"`
	Quantity    string `xml:"qCom"`
	UnitPrice   string `xml:"vUnCom"`
	Total       string `xml:"vProd"`
	Discount    string `xml:"vDesc"`
}

// readDocument reads the XML that a store sends, or that a tax office returns.
func readDocument(content []byte) (*Coupon, error) {
	source, err := findDocument(content)
	if err != nil {
		return nil, err
	}
	key, err := ParseKey(strings.TrimPrefix(source.ID, keyPrefix))
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	date, err := calendar.ParseDate(source.IssuedAt[:min(dayLength, len(source.IssuedAt))])
	if err != nil {
		return nil, fmt.Errorf("%w: day of the purchase", ErrUnreadable)
	}
	total, isNumber := parseCents(source.Total)
	if !isNumber {
		return nil, fmt.Errorf("%w: total", ErrUnreadable)
	}
	items := make([]Item, 0, len(source.Products))
	for index := range source.Products {
		item, err := source.Products[index].item()
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return &Coupon{
		Key: key, Store: oneLine(source.Store), Date: date, Total: total, Items: items,
	}, nil
}

// findDocument skips what is around the document, such as the authorization.
func findDocument(content []byte) (*document, error) {
	decoder := xml.NewDecoder(bytes.NewReader(content))
	// The content is already in UTF-8, whatever its first line says.
	decoder.CharsetReader = func(_ string, input io.Reader) (io.Reader, error) { return input, nil }
	for {
		token, err := decoder.Token()
		if errors.Is(err, io.EOF) {
			return nil, ErrUnreadable
		}
		if err != nil {
			return nil, fmt.Errorf("%w: %w", ErrUnreadable, err)
		}
		start, isStart := token.(xml.StartElement)
		if !isStart || start.Name.Local != documentElement {
			continue
		}
		var found document
		if err := decoder.DecodeElement(&found, &start); err != nil {
			return nil, fmt.Errorf("%w: %w", ErrUnreadable, err)
		}
		return &found, nil
	}
}

func (p *documentProduct) item() (Item, error) {
	quantity, isQuantity := parseQuantity(p.Quantity)
	unitPrice, isPrice := parseCents(p.UnitPrice)
	total, isTotal := parseCents(p.Total)
	discount, isDiscount := money.Cents(0), true
	if p.Discount != "" {
		discount, isDiscount = parseCents(p.Discount)
	}
	if !isQuantity || !isPrice || !isTotal || !isDiscount {
		return Item{}, fmt.Errorf("%w: number of an item", ErrUnreadable)
	}
	return Item{
		Description: oneLine(p.Description),
		Code:        oneLine(p.Code),
		Quantity:    quantity,
		Unit:        oneLine(p.Unit),
		UnitPrice:   unitPrice,
		Total:       total - discount,
	}, nil
}

// oneLine writes a text with single spaces. A control character counts as one: nobody
// sees it, and the ledger does not keep it.
func oneLine(text string) string {
	visible := strings.Map(func(character rune) rune {
		if unicode.IsControl(character) {
			return ' '
		}
		return character
	}, text)
	return strings.Join(strings.Fields(visible), " ")
}
