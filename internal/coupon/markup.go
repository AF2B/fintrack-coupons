package coupon

import (
	"html"
	"regexp"
	"strings"
)

// Parts of a page that have no text for a person.
var (
	hiddenPattern    = regexp.MustCompile(`(?is)<script\b.*?</script\s*>|<style\b.*?</style\s*>|<!--.*?-->`)
	tagPattern       = regexp.MustCompile(`<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>`)
	attributePattern = regexp.MustCompile(`(?i)\b(class|id)\s*=\s*(?:"([^"]*)"|'([^']*)')`)
)

// fragment is a text of a page, with the names of the element that it is in.
type fragment struct {
	// names are the classes and the identifier of the element.
	names []string
	text  string
}

// fragments lists the text of every element that has one of the names, in order. An
// element inside a listed one belongs to it.
//
// Parameters:
//   - page: HTML, which does not need to be well formed
//   - isListed: tells whether an element with these names is wanted
func fragments(page string, isListed func(names []string) bool) []fragment {
	tags := tagPattern.FindAllStringSubmatchIndex(page, -1)
	found := make([]fragment, 0, expectedFragments)
	for index := range tags {
		if isClosing(tags[index]) {
			continue
		}
		names := elementNames(page, tags[index])
		if !isListed(names) {
			continue
		}
		found = append(found, fragment{names: names, text: textUntilClosed(page, tags[index:min(index+maxNestedTags, len(tags))])})
	}
	return found
}

// Groups of [tagPattern] and of [attributePattern], as pairs of positions.
const (
	tagEnd        = 1
	closingGroup  = 2
	nameGroup     = 4
	attributes    = 6
	doubleQuoted  = 2
	singleQuoted  = 3
	expectedNames = 2
)

const (
	// expectedFragments fits a purchase of about 40 items.
	expectedFragments = 256
	// maxNestedTags bounds the search for the end of an element: without it, a page
	// that closes nothing would be read once for each element.
	maxNestedTags = 64
	// maxElementBytes is more than any part of a coupon has. Without it, elements inside
	// each other would keep the same long text many times.
	maxElementBytes = 4096
)

func elementNames(page string, place []int) []string {
	names := make([]string, 0, expectedNames)
	for _, match := range attributePattern.FindAllStringSubmatch(page[place[attributes]:place[attributes+1]], -1) {
		names = append(names, strings.Fields(match[doubleQuoted]+match[singleQuoted])...)
	}
	return names
}

// textUntilClosed returns the text of the first element. One that is not closed goes
// to the last tag, and one that is too long has no text.
func textUntilClosed(page string, tags [][]int) string {
	opened := tagName(page, tags[0])
	start, depth := tags[0][tagEnd], 0
	for _, place := range tags {
		if tagName(page, place) != opened {
			continue
		}
		if !isClosing(place) {
			depth++
			continue
		}
		depth--
		if depth == 0 {
			return shortText(page[start:place[0]])
		}
	}
	return shortText(page[start:max(start, tags[len(tags)-1][0])])
}

func shortText(markup string) string {
	if len(markup) > maxElementBytes {
		return ""
	}
	return visibleText(markup)
}

func tagName(page string, place []int) string {
	return strings.ToLower(page[place[nameGroup]:place[nameGroup+1]])
}

func isClosing(place []int) bool {
	return place[closingGroup] < place[closingGroup+1]
}

// visibleText returns what a person reads, with single spaces.
func visibleText(markup string) string {
	text := html.UnescapeString(tagPattern.ReplaceAllString(markup, " "))
	return strings.Join(strings.Fields(text), " ")
}
