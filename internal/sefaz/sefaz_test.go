package sefaz_test

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/AF2B/fintrack-coupons/internal/coupon"
	"github.com/AF2B/fintrack-coupons/internal/sefaz"
)

const office = "https://www.nfce.fazenda.sp.gov.br/qrcode"

// roundTrip answers in the place of a tax office.
type roundTrip func(*http.Request) (*http.Response, error)

func (r roundTrip) RoundTrip(request *http.Request) (*http.Response, error) { return r(request) }

func TestParseLinkAcceptsOnlyCoupons(t *testing.T) {
	key := validKey(t)
	link, err := sefaz.ParseLink(" " + office + "?p=" + key + "|2|1|1|abc ")
	require.NoError(t, err)
	require.Equal(t, key, link.Key().String())
	_, err = sefaz.ParseLink("http://www.fazenda.pr.gov.br/nfce/qrcode?chNFe=" + key + "&nVersao=100")
	require.NoError(t, err, "the first version of the QR code")

	refused := map[string]string{
		"another site":      "https://example.com/?p=" + key,
		"a similar site":    "https://sp.gov.br.example.com/?p=" + key,
		"no dot":            "https://evilgov.br/?p=" + key,
		"another port":      "https://www.nfce.fazenda.sp.gov.br:22/?p=" + key,
		"a user":            "https://a:b@www.nfce.fazenda.sp.gov.br/?p=" + key,
		"another protocol":  "file://x.gov.br/etc/passwd?p=" + key,
		"an address":        "http://169.254.169.254/?p=" + key,
		"no key":            office,
		"a wrong digit":     office + "?p=" + key[:43] + string('0'+(key[43]-'0'+1)%10),
		"not an address":    "::",
		"only the key":      key,
		"nothing":           "",
		"key in the path":   "https://x.gov.br/" + key,
		"space in the name": "https://x .gov.br/?p=" + key,
	}
	for name, text := range refused {
		t.Run(name, func(t *testing.T) {
			_, err := sefaz.ParseLink(text)
			require.ErrorIs(t, err, sefaz.ErrInvalidLink)
		})
	}
}

func TestPageSendsWhatTheOfficesAccept(t *testing.T) {
	var got *http.Request
	client := sefaz.New(roundTrip(func(request *http.Request) (*http.Response, error) {
		got = request
		return answer(request, http.StatusOK, "page"), nil
	}))

	page, err := client.Page(t.Context(), linkOf(t, office+"?p="+validKey(t)+"|2|1"))

	require.NoError(t, err)
	require.Equal(t, "page", string(page))
	require.Equal(t, "p="+validKey(t)+"%7C2%7C1", got.URL.RawQuery, "a raw | is refused")
}

func TestPageFollowsOnlyTheGovernment(t *testing.T) {
	tests := []struct {
		name, location string
		want           error
	}{
		{"the same office", "https://www.nfce.fazenda.sp.gov.br/page", nil},
		{"another place", "http://169.254.169.254/latest", sefaz.ErrUnavailable},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			client := sefaz.New(roundTrip(func(request *http.Request) (*http.Response, error) {
				if request.URL.String() == test.location {
					return answer(request, http.StatusOK, "page"), nil
				}
				response := answer(request, http.StatusFound, "")
				response.Header.Set("Location", test.location)
				return response, nil
			}))
			_, err := client.Page(t.Context(), linkOf(t, office+"?p="+validKey(t)))
			require.ErrorIs(t, err, test.want)
		})
	}
}

func TestPageNeverRepeatsTheKeyInAnError(t *testing.T) {
	failures := map[string]roundTrip{
		"no connection": func(*http.Request) (*http.Response, error) { return nil, errors.New("refused") },
		"an error":      func(r *http.Request) (*http.Response, error) { return answer(r, http.StatusBadGateway, ""), nil },
		"no more time":  func(*http.Request) (*http.Response, error) { return nil, context.DeadlineExceeded },
	}
	for name, transport := range failures {
		t.Run(name, func(t *testing.T) {
			_, err := sefaz.New(transport).Page(t.Context(), linkOf(t, office+"?p="+validKey(t)))
			require.ErrorIs(t, err, sefaz.ErrUnavailable)
			require.NotContains(t, err.Error(), validKey(t))
		})
	}
}

func TestTransportReachesOnlyPublicAddresses(t *testing.T) {
	transport := sefaz.NewTransport()
	for _, address := range []string{"127.0.0.1:80", "10.0.0.1:80", "169.254.169.254:80", "[::1]:80", "[::ffff:127.0.0.1]:80"} {
		t.Run(address, func(t *testing.T) {
			_, err := transport.DialContext(t.Context(), "tcp", address)
			require.ErrorContains(t, err, "address is not public")
		})
	}
}

func answer(request *http.Request, status int, body string) *http.Response {
	return &http.Response{
		StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body)), Request: request,
	}
}

func linkOf(t *testing.T, text string) sefaz.Link {
	t.Helper()
	link, err := sefaz.ParseLink(text)
	require.NoError(t, err)
	return link
}

func validKey(t *testing.T) string {
	t.Helper()
	for digit := range 10 {
		text := fmt.Sprint("3526040000000000019165001000000042100000001", digit)
		if _, err := coupon.ParseKey(text); err == nil {
			return text
		}
	}
	t.Fatal("no check digit")
	return ""
}
