package coupon

import (
	"html"
	"regexp"
	"strings"
)

// Parts of a page that have no text for a person.
var (
	hiddenPattern    = regexp.MustCompile(`(?is)<script\b.*?</script\s*>|<style\b.*?</style\s*>|<!--.*?-->`)
	tagPattern       = regexp.MustCompile(`</?[a-zA-Z][a-zA-Z0-9]*[^>]*>`)
	attributePattern = regexp.MustCompile(`(?i)\b(class|id)\s*=\s*(?:"([^"]*)"|'([^']*)')`)
)

// fragment is a text of a page, with the names of the element that it is in.
type fragment struct {
	// names are the classes and the identifier of the element.
	names []string
	text  string
}

// tag is where an element starts or ends.
type tag struct {
	// start and end are the places of its first character and of what comes after it.
	start, end       int
	name, attributes string
	isClosing        bool
}

// Groups of [attributePattern].
const (
	doubleQuoted = 2
	singleQuoted = 3
)

const (
	// expectedNames fits most elements.
	expectedNames = 2
	// expectedFragments fits a purchase of about 40 items.
	expectedFragments = 256
	// maxFragments is more than the largest coupon has. Without it, a page that is only
	// listed elements would take seconds to read.
	maxFragments = 10 * maxItems
	// maxNestedTags bounds the search for the end of an element: without it, a page
	// that closes nothing would be read once for each element.
	maxNestedTags = 64
	// maxElementBytes is more than any part of a coupon has. Without it, elements inside
	// each other would keep the same long text many times.
	maxElementBytes = 4096
)

// fragments lists the text of every element that has one of the names, in order. An
// element inside a listed one belongs to it. The tags are read one by one: a page can
// have a million of them.
//
// Parameters:
//   - page: HTML, which does not need to be well formed
//   - isListed: tells whether an element with these names is wanted
func fragments(page string, isListed func(names []string) bool) []fragment {
	found := make([]fragment, 0, expectedFragments)
	next, isTag := nextTag(page, 0)
	for ; isTag && len(found) < maxFragments; next, isTag = nextTag(page, next.end) {
		if next.isClosing {
			continue
		}
		names := elementNames(next.attributes)
		if isListed(names) {
			found = append(found, fragment{names: names, text: textUntilClosed(page, &next)})
		}
	}
	return found
}

// nextTag finds the first tag from a place on, as [tagPattern] does. It is written by
// hand because it runs for every tag of a page: 20 times faster, and without memory.
func nextTag(page string, from int) (tag, bool) {
	for {
		offset := strings.IndexByte(page[from:], '<')
		if offset < 0 {
			return tag{}, false
		}
		start := from + offset
		from = start + 1
		inside, isClosing := strings.CutPrefix(page[from:], "/")
		nameLength := lengthOfName(inside)
		if nameLength == 0 {
			continue // a sign of less than, or a comment
		}
		length := strings.IndexByte(inside, '>')
		if length < 0 {
			return tag{}, false
		}
		return tag{
			start:      start,
			end:        len(page) - len(inside) + length + 1,
			name:       inside[:nameLength],
			attributes: inside[nameLength:length],
			isClosing:  isClosing,
		}, true
	}
}

// lengthOfName counts the letters and digits at the start. A name starts with a letter.
func lengthOfName(text string) int {
	for index := range len(text) {
		character := text[index]
		isLetter := 'a' <= character && character <= 'z' || 'A' <= character && character <= 'Z'
		isDigit := '0' <= character && character <= '9'
		if !isLetter && (!isDigit || index == 0) {
			return index
		}
	}
	return len(text)
}

func elementNames(attributes string) []string {
	names := make([]string, 0, expectedNames)
	for _, match := range attributePattern.FindAllStringSubmatch(attributes, -1) {
		names = append(names, strings.Fields(match[doubleQuoted]+match[singleQuoted])...)
	}
	return names
}

// textUntilClosed returns the text of an element. One that is not closed goes to the
// last tag, and one that is too long has no text.
func textUntilClosed(page string, opening *tag) string {
	// Twice the limit has the end of every element that is not too long.
	inside := page[opening.end:min(opening.end+2*maxElementBytes, len(page))]
	end, from, depth := 0, 0, 1
	for range maxNestedTags {
		next, isTag := nextTag(inside, from)
		if !isTag {
			break
		}
		end, from = next.start, next.end
		if !strings.EqualFold(next.name, opening.name) {
			continue
		}
		if !next.isClosing {
			depth++
			continue
		}
		depth--
		if depth == 0 {
			break
		}
	}
	if end > maxElementBytes {
		return ""
	}
	return visibleText(inside[:end])
}

// visibleText returns what a person reads, with single spaces.
func visibleText(markup string) string {
	text := html.UnescapeString(tagPattern.ReplaceAllString(markup, " "))
	return oneLine(text)
}
