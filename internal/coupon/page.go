package coupon

import (
	"regexp"
	"slices"
	"strings"

	"github.com/AF2B/fintrack-domain/calendar"
	"github.com/AF2B/fintrack-domain/money"
)

// Names of the elements of a consultation page. The tax offices of most states share
// the same page.
const (
	storeName       = "txtTopo"
	descriptionName = "txtTit"
	codeName        = "RCod"
	quantityName    = "Rqtd"
	unitName        = "RUN"
	unitPriceName   = "RvlUnit"
	itemTotalName   = "valor"
	paidName        = "txtMax"
	// amountHeading is on the cell of an amount that also has [descriptionName].
	amountHeading = "noWrap"
)

// issuedPattern finds the day of the purchase, after "Emissão:".
var issuedPattern = regexp.MustCompile(`Emiss\S*\s*:?\s*(\d{2})/(\d{2})/(\d{4})`)

// readPage reads a consultation page. What is missing stays empty.
func readPage(content []byte) (*Coupon, error) {
	page := hiddenPattern.ReplaceAllString(string(content), " ")
	text := visibleText(page)
	found := &Coupon{Key: findKey(text), Date: issuedOn(text), Items: make([]Item, 0, expectedItems)}
	for _, part := range fragments(page, isPart) {
		if err := found.add(part); err != nil {
			return nil, err
		}
	}
	return found, nil
}

func isPart(names []string) bool {
	return partOf(names) != ""
}

// partOf returns the name that tells what an element is, or an empty text.
func partOf(names []string) string {
	if slices.Contains(names, amountHeading) {
		return ""
	}
	for _, name := range names {
		switch name {
		case storeName, descriptionName, codeName, quantityName, unitName, unitPriceName, itemTotalName, paidName:
			return name
		}
	}
	return ""
}

// add keeps a part of the page. The description starts an item, and what comes next
// belongs to it.
func (c *Coupon) add(part fragment) error {
	name := partOf(part.names)
	switch name {
	case storeName:
		c.Store = part.text
		return nil
	case paidName:
		return readAmount(part.text, &c.Total)
	case descriptionName:
		c.Items = append(c.Items, Item{Description: part.text})
		return nil
	}
	if len(c.Items) == 0 {
		return nil // the same name, outside the list of items
	}
	return c.Items[len(c.Items)-1].add(name, part.text)
}

func (i *Item) add(name, text string) error {
	value := afterLabel(text)
	switch name {
	case codeName:
		i.Code = value
	case unitName:
		i.Unit = value
	case unitPriceName:
		return readAmount(value, &i.UnitPrice)
	case itemTotalName:
		return readAmount(value, &i.Total)
	case quantityName:
		quantity, isNumber := parseQuantity(pageNumber.Replace(value))
		if !isNumber {
			return ErrUnreadable
		}
		i.Quantity = quantity
	}
	return nil
}

func readAmount(text string, amount *money.Cents) error {
	cents, isNumber := parseCents(pageNumber.Replace(text))
	if !isNumber {
		return ErrUnreadable
	}
	*amount = cents
	return nil
}

// afterLabel returns 123 from "(Código: 123 )".
func afterLabel(text string) string {
	if _, value, isLabelled := strings.Cut(text, ":"); isLabelled {
		text = value
	}
	return strings.Trim(text, " ()")
}

func issuedOn(text string) calendar.Date {
	match := issuedPattern.FindStringSubmatch(text)
	if match == nil {
		return calendar.Date{}
	}
	day, month, year := match[1], match[2], match[3]
	date, err := calendar.ParseDate(year + "-" + month + "-" + day)
	if err != nil {
		return calendar.Date{} // a day that does not exist
	}
	return date
}
