package coupon

import (
	"errors"
	"regexp"
	"strings"
)

const (
	keyLength = 44
	// The check digit of a key: each character has a weight, from 2 to 9 and over
	// again, starting from the last one.
	firstWeight = 2
	lastWeight  = 9
	checkModule = 11
	// maxCandidates bounds the search in a page that is only digits.
	maxCandidates = 1000
	// firstDigit is what the character of a number, or of a letter, is counted from.
	firstDigit = '0'
)

// ErrInvalidKey reports a text that is not the access key of a fiscal document.
var ErrInvalidKey = errors.New("invalid access key")

var (
	// keyPattern accepts the letters that the number of a company has since 2026.
	keyPattern = regexp.MustCompile(`^\d{6}[0-9A-Z]{12}\d{26}$`)
	// writtenKeyPattern finds a key as a page writes it, in groups of four.
	writtenKeyPattern = regexp.MustCompile(`[0-9A-Z]{4}(?: ?[0-9A-Z]{4}){10}`)
)

// Key identifies a fiscal document in the whole country.
type Key string

// ParseKey reads an access key, with or without spaces.
//
// Parameters:
//   - text: the 44 characters
//
// The error is [ErrInvalidKey] when the text has another format, or a wrong digit.
func ParseKey(text string) (Key, error) {
	compact := strings.ReplaceAll(text, " ", "")
	if !keyPattern.MatchString(compact) || checkDigit(compact[:keyLength-1]) != compact[keyLength-1] {
		return "", ErrInvalidKey
	}
	return Key(compact), nil
}

// String returns the 44 characters.
func (k Key) String() string { return string(k) }

// findKey returns the first valid key of a text, or an empty one. Candidates overlap: a
// year right before the key looks like its first group.
func findKey(text string) Key {
	for range maxCandidates {
		place := writtenKeyPattern.FindStringIndex(text)
		if place == nil {
			return ""
		}
		if key, err := ParseKey(text[place[0]:place[1]]); err == nil {
			return key
		}
		text = text[place[0]+1:]
	}
	return ""
}

func checkDigit(body string) byte {
	sum, weight := 0, firstWeight
	for index := len(body) - 1; index >= 0; index-- {
		sum += int(body[index]-firstDigit) * weight
		weight++
		if weight > lastWeight {
			weight = firstWeight
		}
	}
	rest := sum % checkModule
	if rest <= 1 {
		return firstDigit
	}
	return firstDigit + byte(checkModule-rest)
}
