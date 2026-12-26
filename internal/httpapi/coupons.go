package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/google/uuid"

	"github.com/AF2B/fintrack-coupons/internal/coupon"
	"github.com/AF2B/fintrack-coupons/internal/sefaz"
)

const (
	ownerHeader     = "X-Owner-ID"
	jsonContentType = "application/json"
)

// Offices reads the page of a coupon in the site of a tax office.
type Offices interface {
	Page(ctx context.Context, link sefaz.Link) ([]byte, error)
}

func (a *api) couponRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /coupons/link", a.owned(a.handleLink))
	mux.HandleFunc("POST /coupons/file", a.owned(a.handleFile))
}

// owned answers 401 without an owner. The gateway sets the header, and nobody
// else reaches the service.
func (a *api) owned(read func(*http.Request) (*coupon.Coupon, error)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		owner, err := uuid.Parse(r.Header.Get(ownerHeader))
		if err != nil || owner == uuid.Nil {
			a.writeProblem(w, r, unauthenticated)
			return
		}
		found, err := read(r)
		if err != nil {
			a.writeError(w, r, err)
			return
		}
		w.Header().Set(contentTypeHeader, jsonContentType)
		a.writeBody(w, r, http.StatusOK, found)
	}
}

// handleLink follows the address of a QR code.
func (a *api) handleLink(r *http.Request) (*coupon.Coupon, error) {
	var body struct {
		Link string `json:"link"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		return nil, errors.Join(errInvalidBody, err)
	}
	link, err := sefaz.ParseLink(body.Link)
	if err != nil {
		return nil, err
	}
	page, err := a.offices.Page(r.Context(), link)
	if err != nil {
		return nil, err
	}
	found, err := coupon.Read(page, link.Key())
	if err != nil {
		// The page may ask for a captcha or for a login: a person has to open it.
		return nil, errors.Join(sefaz.ErrUnavailable, err)
	}
	return found, nil
}

// handleFile reads a page that a person saved, or the XML of the purchase.
func (*api) handleFile(r *http.Request) (*coupon.Coupon, error) {
	content, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, errors.Join(errInvalidBody, err)
	}
	return coupon.Read(content, "")
}
