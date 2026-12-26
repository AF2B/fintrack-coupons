// Package sefaz reads the public page that the QR code of a coupon opens, in the site
// of the tax office of each state.
package sefaz

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/cookiejar"
	"net/netip"
	"net/url"
	"regexp"
	"strings"
	"syscall"
	"time"

	"github.com/AF2B/fintrack-coupons/internal/coupon"
)

const (
	// governmentSuffix ends the address of every tax office. Only a public body can
	// register one, so no link takes the service anywhere else.
	governmentSuffix = ".gov.br"
	maxPageBytes     = 4 << 20
	maxRedirects     = 5
	connectTimeout   = 5 * time.Second
	pageTimeout      = 15 * time.Second
	// connectionsPerOffice keeps the service a polite visitor.
	connectionsPerOffice = 4
	userAgent            = "coupon-reader/1.0"
)

// Errors of a link.
var (
	// ErrInvalidLink reports an address that is not the one of a coupon.
	ErrInvalidLink = errors.New("not the link of a coupon")
	// ErrUnavailable reports a tax office that does not answer.
	ErrUnavailable = errors.New("tax office does not answer")

	errPrivateAddress = errors.New("address is not public")
)

var linkKeyPattern = regexp.MustCompile(`[0-9A-Z]{44}`)

// Link is the address of a coupon, already checked.
type Link struct {
	address *url.URL
	key     coupon.Key
}

// ParseLink reads the address that the QR code of a coupon has.
//
// Parameters:
//   - text: the address, with the access key in it
//
// The error is [ErrInvalidLink] when it leaves the sites of the government, or has no
// valid key.
func ParseLink(text string) (Link, error) {
	address, err := url.Parse(strings.TrimSpace(text))
	if err != nil || !isGovernment(address) {
		return Link{}, ErrInvalidLink
	}
	query := address.Query()
	for _, values := range query {
		for _, value := range values {
			key, err := coupon.ParseKey(linkKeyPattern.FindString(value))
			if err != nil {
				continue
			}
			// Written again because the QR code has a raw "|", which some offices refuse.
			address.RawQuery = query.Encode()
			return Link{address: address, key: key}, nil
		}
	}
	return Link{}, ErrInvalidLink
}

// Key returns the access key of the coupon.
func (l Link) Key() coupon.Key { return l.key }

func isGovernment(address *url.URL) bool {
	return (address.Scheme == "https" || address.Scheme == "http") && address.Port() == "" &&
		address.User == nil && strings.HasSuffix(strings.ToLower(address.Hostname()), governmentSuffix)
}

// Client reads consultation pages.
type Client struct {
	transport http.RoundTripper
}

// New builds a client.
//
// Parameters:
//   - transport: how to reach the tax offices; [NewTransport] in the service
func New(transport http.RoundTripper) *Client {
	return &Client{transport: transport}
}

// NewTransport reaches only public addresses, whatever a name resolves to.
func NewTransport() *http.Transport {
	dialer := &net.Dialer{Timeout: connectTimeout, Control: refusePrivate}
	return &http.Transport{
		DialContext:         dialer.DialContext,
		TLSHandshakeTimeout: connectTimeout,
		MaxConnsPerHost:     connectionsPerOffice,
		IdleConnTimeout:     pageTimeout,
	}
}

func refusePrivate(_, address string, _ syscall.RawConn) error {
	target, err := netip.ParseAddrPort(address)
	if err != nil {
		return fmt.Errorf("%w: %w", errPrivateAddress, err)
	}
	ip := target.Addr().Unmap()
	if !ip.IsGlobalUnicast() || ip.IsPrivate() {
		return errPrivateAddress
	}
	return nil
}

// Page returns the page of a coupon, as the tax office wrote it.
//
// Parameters:
//   - ctx: bounds the visit
//   - link: address of the coupon
//
// The error is [ErrUnavailable] when there is no page, whatever the reason.
func (c *Client) Page(ctx context.Context, link Link) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, pageTimeout)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, link.address.String(), http.NoBody)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	request.Header.Set("User-Agent", userAgent)
	visitor, err := c.newVisitor()
	if err != nil {
		return nil, err
	}
	response, err := visitor.Do(request)
	if err != nil {
		return nil, unavailable(ctx, err)
	}
	defer func() { _ = response.Body.Close() }() //nolint:errcheck // only read
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%w: status %d", ErrUnavailable, response.StatusCode)
	}
	page, err := io.ReadAll(io.LimitReader(response.Body, maxPageBytes))
	if err != nil {
		return nil, unavailable(ctx, err)
	}
	return page, nil
}

// newVisitor keeps the cookies of one visit only: some offices redirect with one.
func (c *Client) newVisitor() (*http.Client, error) {
	jar, err := cookiejar.New(nil)
	if err != nil {
		return nil, fmt.Errorf("create cookie jar: %w", err)
	}
	return &http.Client{Transport: c.transport, Jar: jar, CheckRedirect: checkRedirect}, nil
}

func checkRedirect(next *http.Request, visited []*http.Request) error {
	if len(visited) >= maxRedirects || !isGovernment(next.URL) {
		return ErrInvalidLink
	}
	return nil
}

// unavailable never repeats the address, which has the key of the purchase.
func unavailable(ctx context.Context, cause error) error {
	if ctx.Err() != nil {
		return fmt.Errorf("%w: %w", ErrUnavailable, ctx.Err())
	}
	if visit, isVisit := errors.AsType[*url.Error](cause); isVisit {
		cause = visit.Err
	}
	return fmt.Errorf("%w: %w", ErrUnavailable, cause)
}
