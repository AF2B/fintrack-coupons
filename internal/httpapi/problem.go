package httpapi

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/AF2B/fintrack-coupons/internal/coupon"
	"github.com/AF2B/fintrack-coupons/internal/logging"
	"github.com/AF2B/fintrack-coupons/internal/sefaz"
)

const (
	contentTypeHeader  = "Content-Type"
	problemContentType = "application/problem+json"
	// statusClientLeft is the one nginx records for the same case. Nobody reads
	// the answer: it keeps the request out of the failures of the service.
	statusClientLeft = 499
)

// problem is an error the client may see. The code is stable: clients compare
// it, and never the title. Internal details stay in the log.
type problem struct {
	status int
	code   string
	title  string
}

var (
	internalError     = problem{http.StatusInternalServerError, "internal_error", "Something went wrong"}
	unauthenticated   = problem{http.StatusUnauthorized, "unauthenticated", "The request has no owner"}
	invalidRequest    = problem{http.StatusBadRequest, "invalid_request", "The body is not valid"}
	tooLarge          = problem{http.StatusRequestEntityTooLarge, "too_large", "The body is too large"}
	invalidLink       = problem{http.StatusUnprocessableEntity, "invalid_coupon_link", "The link is not the one of a coupon"}
	unreadableCoupon  = problem{http.StatusUnprocessableEntity, "unreadable_coupon", "The content is not a complete coupon"}
	officeUnavailable = problem{http.StatusBadGateway, "tax_office_unavailable", "The tax office does not show the coupon"}
	clientLeft        = problem{statusClientLeft, "client_left", "The client did not wait for the answer"}
)

// problemBody is the RFC 9457 representation of a problem.
type problemBody struct {
	Title     string `json:"title"`
	Status    int    `json:"status"`
	Code      string `json:"code"`
	RequestID string `json:"request_id"`
}

func (a *api) writeProblem(
	w http.ResponseWriter,
	r *http.Request,
	cause problem,
) {
	w.Header().Set(contentTypeHeader, problemContentType)
	a.writeBody(w, r, cause.status, problemBody{
		Title:     cause.title,
		Status:    cause.status,
		Code:      cause.code,
		RequestID: logging.RequestID(r.Context()),
	})
}

func (a *api) writeBody(
	w http.ResponseWriter,
	r *http.Request,
	status int,
	body any,
) {
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(body); err != nil {
		a.logger.WithContext(r.Context()).WithError(err).Warn("response not written")
	}
}

// errInvalidBody reports a body that does not have the agreed format.
var errInvalidBody = errors.New("invalid body")

// writeError chooses the answer of an error. The log never has the link nor the
// content: both tell what a person bought.
func (a *api) writeError(w http.ResponseWriter, r *http.Request, err error) {
	var tooManyBytes *http.MaxBytesError
	switch {
	case r.Context().Err() != nil:
		a.writeProblem(w, r, clientLeft)
	case errors.As(err, &tooManyBytes):
		a.writeProblem(w, r, tooLarge)
	case errors.Is(err, errInvalidBody):
		a.writeProblem(w, r, invalidRequest)
	case errors.Is(err, sefaz.ErrInvalidLink):
		a.writeProblem(w, r, invalidLink)
	case errors.Is(err, sefaz.ErrUnavailable):
		a.logger.WithContext(r.Context()).WithError(err).Warn("coupon not found in the tax office")
		a.writeProblem(w, r, officeUnavailable)
	case errors.Is(err, coupon.ErrUnreadable):
		a.writeProblem(w, r, unreadableCoupon)
	default:
		a.logger.WithContext(r.Context()).WithError(err).Error("request failed")
		a.writeProblem(w, r, internalError)
	}
}
