# fintrack-coupons

Reads the fiscal coupon of a purchase: the store, the day and every item, with its
price. It keeps nothing, and never returns who bought it.

[![CI](https://github.com/AF2B/fintrack-coupons/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AF2B/fintrack-coupons/actions/workflows/ci.yml)
[![Version](https://img.shields.io/github/v/tag/AF2B/fintrack-coupons?label=version)](https://github.com/AF2B/fintrack-coupons/tags)

- [Run](#run)
- [Architecture](#architecture)
- [API](#api)
- [Limits](#limits)
- [Versions](#versions)

## Run

```bash
make run   # http://127.0.0.1:8084
```

`make` lists every target; `make ci` is what the pipeline runs.

## Architecture

An arrow means "imports". `coupon` only understands a content; it does not know where
it comes from. The packages of support (`httpserver`, `logging` and `telemetry`) are
left out.

```mermaid
flowchart TD
  cmd["cmd<br/>settings and start"] --> httpapi["httpapi<br/>routes and answers"]
  cmd --> sefaz["sefaz<br/>visits the tax office"]
  httpapi --> sefaz
  httpapi --> coupon["coupon<br/>page or XML to purchase"]
  sefaz --> coupon
  coupon --> domain["fintrack-domain<br/>money and dates"]
```

From the QR code to the items:

```mermaid
%%{init: {"sequence": {"actorMargin": 15, "width": 120, "mirrorActors": false}}}%%
sequenceDiagram
  participant G as gateway
  participant C as coupons
  participant S as tax office
  G->>C: POST /coupons/link
  C->>C: checks the site<br/>and the access key
  C->>S: opens the public page
  alt the page has the coupon
    S-->>C: page
    C-->>G: store, day and items
  else captcha, login or no answer
    S-->>C: anything else
    C-->>G: 502 tax_office_unavailable
    Note over G,C: the person opens the link<br/>and sends the page or the XML
    G->>C: POST /coupons/file
    C-->>G: store, day and items
  end
```

## API

Every request carries `X-Owner-ID`, set by the
[gateway](https://github.com/AF2B/fintrack-gateway).

| Path | Body | Answer |
|---|---|---|
| `POST /coupons/link` | `{"link": "..."}`, the address of the QR code | the purchase |
| `POST /coupons/file` | the saved page (HTML) or the fiscal document (XML), up to 4 MB | the purchase |

Money is in cents. `quantity_e4` is in ten-thousandths of the unit: `5580` is 0.558 kg.

| Code | Status | Meaning |
|---|---|---|
| `unauthenticated` | 401 | the request has no owner |
| `invalid_request` | 400 | the body cannot be read |
| `too_large` | 413 | the body is above 4 MB |
| `invalid_coupon_link` | 422 | another site, or a wrong access key |
| `unreadable_coupon` | 422 | the file has no complete coupon |
| `tax_office_unavailable` | 502 | the office does not answer, or asks for a captcha |

## Limits

- It opens only sites that end in `.gov.br`, on public addresses, and follows redirects
  only among them.
- It never solves a captcha nor signs in: some states ask for it, and there the file is
  the way.
- It reads the page that most states share. A state with a page of its own needs the XML.
- The link and the content never go to the log.

## Versions

Tags are `v1`, `v2`, `v3`...
