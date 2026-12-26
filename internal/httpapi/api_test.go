package httpapi_test

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/sirupsen/logrus"
	"github.com/stretchr/testify/require"

	"github.com/AF2B/fintrack-coupons/internal/httpapi"
	"github.com/AF2B/fintrack-coupons/internal/logging"
	"github.com/AF2B/fintrack-coupons/internal/sefaz"
)

type observation struct {
	Route  string
	Status int
}

type fakeObserver struct {
	observations []observation
}

func (o *fakeObserver) ObserveRequest(route string, status int, _ time.Duration) {
	o.observations = append(o.observations, observation{Route: route, Status: status})
}

const (
	owner = "01a2a7c3-347e-7a42-9fc8-8a14e124e088"
	key   = "35260400000000000191650010000000421000000018"
	link  = "https://www.nfce.fazenda.sp.gov.br/qrcode?p=" + key
	page  = `<div class="txtTopo">MERCADO</div><table id="tabResult"><tr><td><span class="txtTit">CAFE</span>
<span class="Rqtd">Qtde.:1</span><span class="RUN">UN: UN</span><span class="RvlUnit">Vl. Unit.: 18,90</span></td>
<td><span class="valor">18,90</span></td></tr></table><span class="totalNumb txtMax">18,90</span> Emissão: 15/04/2026 `
)

// fakeOffices answers in the place of the tax offices.
type fakeOffices struct {
	page string
	err  error
}

func (o *fakeOffices) Page(context.Context, sefaz.Link) ([]byte, error) {
	return []byte(o.page), o.err
}

type fixture struct {
	handler  http.Handler
	observer *fakeObserver
	logs     *bytes.Buffer
	offices  *fakeOffices
}

func newFixture() fixture {
	logs, observer, offices := &bytes.Buffer{}, &fakeObserver{}, &fakeOffices{page: page}
	return fixture{
		handler: httpapi.New(&httpapi.Dependencies{
			Logger: logging.New(logs, logrus.InfoLevel), Observer: observer, Offices: offices,
		}),
		observer: observer,
		logs:     logs,
		offices:  offices,
	}
}

func (f fixture) send(t *testing.T, method, path, body, sender string) *httptest.ResponseRecorder {
	t.Helper()
	recorder := httptest.NewRecorder()
	request := httptest.NewRequestWithContext(t.Context(), method, path, strings.NewReader(body))
	request.Header.Set("X-Owner-ID", sender)
	f.handler.ServeHTTP(recorder, request)
	return recorder
}

func TestRoutes(t *testing.T) {
	tests := []struct {
		name, method, path, body, sender string
		wantStatus                       int
		wantRoute                        string
	}{
		{"alive", http.MethodGet, "/healthz", "", "", http.StatusNoContent, "GET /healthz"},
		{"ready", http.MethodGet, "/readyz", "", "", http.StatusNoContent, "GET /readyz"},
		{"unknown path", http.MethodGet, "/nope", "", owner, http.StatusNotFound, "unmatched"},
		{"link", http.MethodPost, "/coupons/link", `{"link":"` + link + `"}`, owner, http.StatusOK, "POST /coupons/link"},
		{"link of nobody", http.MethodPost, "/coupons/link", "{}", "", http.StatusUnauthorized, "POST /coupons/link"},
		{"no JSON", http.MethodPost, "/coupons/link", "x", owner, http.StatusBadRequest, "POST /coupons/link"},
		{"other link", http.MethodPost, "/coupons/link", `{"link":"https://example.com"}`, owner, http.StatusUnprocessableEntity, "POST /coupons/link"},
		{"file", http.MethodPost, "/coupons/file", page + key, owner, http.StatusOK, "POST /coupons/file"},
		{"other file", http.MethodPost, "/coupons/file", "x", owner, http.StatusUnprocessableEntity, "POST /coupons/file"},
		{"huge file", http.MethodPost, "/coupons/file", strings.Repeat("x", 5<<20), owner, http.StatusRequestEntityTooLarge, "POST /coupons/file"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			fixture := newFixture()

			response := fixture.send(t, test.method, test.path, test.body, test.sender)

			require.Equal(t, test.wantStatus, response.Code, response.Body)
			want := []observation{{Route: test.wantRoute, Status: test.wantStatus}}
			if diff := cmp.Diff(want, fixture.observer.observations); diff != "" {
				t.Fatalf("observations (-want +got):\n%s", diff)
			}
		})
	}
}

func TestLinkAnswersThePurchase(t *testing.T) {
	response := newFixture().send(t, http.MethodPost, "/coupons/link", `{"link":"`+link+`"}`, owner)

	require.JSONEq(t, `{
		"access_key": "`+key+`", "store": "MERCADO", "date": "2026-04-15", "total_cents": 1890,
		"items": [{"description": "CAFE", "code": "", "quantity_e4": 10000, "unit": "UN", "unit_price_cents": 1890, "total_cents": 1890}]
	}`, response.Body.String())
}

func TestAnOfficeThatHidesTheCouponIsNotAWrongLink(t *testing.T) {
	failures := map[string]*fakeOffices{
		"no answer": {err: sefaz.ErrUnavailable},
		"captcha":   {page: "<html>Digite os caracteres da imagem</html>"},
	}
	for name, offices := range failures {
		t.Run(name, func(t *testing.T) {
			fixture := newFixture()
			*fixture.offices = *offices

			response := fixture.send(t, http.MethodPost, "/coupons/link", `{"link":"`+link+`"}`, owner)

			require.Equal(t, http.StatusBadGateway, response.Code)
			require.Contains(t, response.Body.String(), "tax_office_unavailable")
			require.NotContains(t, fixture.logs.String(), key, "the log tells nothing about the purchase")
		})
	}
}
