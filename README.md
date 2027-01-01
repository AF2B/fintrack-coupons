# fintrack-coupons

Reads the fiscal coupon of a purchase: the store, the day and every item, with its
price. It keeps nothing, and never returns who bought it. Clojure, over the
[Borba framework](https://github.com/AF2B/be-boilerplate).

[![Quality](https://github.com/AF2B/fintrack-coupons/actions/workflows/quality.yml/badge.svg?branch=main)](https://github.com/AF2B/fintrack-coupons/actions/workflows/quality.yml)
[![Tests](https://github.com/AF2B/fintrack-coupons/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/AF2B/fintrack-coupons/actions/workflows/test.yml)
[![Documentation](https://github.com/AF2B/fintrack-coupons/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/AF2B/fintrack-coupons/actions/workflows/docs.yml)
[![Security](https://github.com/AF2B/fintrack-coupons/actions/workflows/security.yml/badge.svg?branch=main)](https://github.com/AF2B/fintrack-coupons/actions/workflows/security.yml)
[![Version](https://img.shields.io/github/v/tag/AF2B/fintrack-coupons?label=version)](https://github.com/AF2B/fintrack-coupons/tags)

- [Run](#run)
- [Architecture](#architecture)
- [API](#api)
- [Limits](#limits)
- [Development](#development)
- [Versions](#versions)

## Run

```bash
make run   # http://127.0.0.1:8084
```

`make` lists every target.

| Setting | What it is | Default |
|---|---|---|
| `LISTEN_ADDRESS` | where it answers | `:8084` |
| `ADMIN_ADDRESS` | where the metrics are | `127.0.0.1:9094` |
| `LOG_LEVEL` | `debug`, `info`, `warning` or `error` | `info` |

## Architecture

An arrow means "uses". `reading` only understands a content; it does not know where it
comes from. The routes and the settings are data, in `config.edn`.

```mermaid
flowchart TD
  main["program<br/>command line"] --> config["config.edn<br/>routes and settings"]
  config --> api["api<br/>requests and answers"]
  config --> bank["central-bank<br/>official inflation"]
  config --> office["tax-office<br/>visits the tax office"]
  api --> office
  office --> government["government<br/>opens only public sites of .gov.br"]
  bank --> government
  api --> reading["reading<br/>content to purchase"]
  office --> key["access-key<br/>44 characters"]
  reading --> page["page<br/>saved page"]
  reading --> document["document<br/>fiscal document"]
  page --> parts
  document --> parts
  subgraph parts [Parts]
    direction LR
    markup["markup<br/>HTML and XML"]
    number["number<br/>amounts as they are written"]
    coupon["coupon<br/>store, day and items"]
  end
  page --> key
  document --> key
  parts --> domain["fintrack-domain<br/>money and dates"]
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
| `POST /coupons/file` | the saved page (HTML) or the fiscal document (XML), up to 2 MB | the purchase |
| `GET /coupons/official-inflation` | | the IPCA of the last 15 months, from the oldest to the newest |

Money is in cents. `quantity_e4` is in ten-thousandths of the unit: `5580` is 0.558 kg.

| Code | Status | Meaning |
|---|---|---|
| `unauthenticated` | 401 | the request has no owner |
| `invalid_request` | 400 | the body cannot be read |
| `too_large` | 413 | the body is above 2 MB |
| `invalid_coupon_link` | 422 | another site, or a wrong access key |
| `unreadable_coupon` | 422 | the file has no complete coupon |
| `tax_office_unavailable` | 502 | the office does not answer, or asks for a captcha |
| `index_unavailable` | 502 | the central bank does not answer, and never did since the start |

## Limits

- It opens only sites that end in `.gov.br`, on public addresses, and follows redirects
  only among them.
- It never solves a captcha nor signs in: some states ask for it, and there the file is
  the way.
- It reads the page that most states share. A state with a page of its own needs the XML.
- The link and the content never go to the log.
- The official inflation is the [series 433](https://api.bcb.gov.br/dados/serie/bcdata.sgs.433/dados/ultimos/15?formato=json)
  of the central bank. The visit has nothing about who asks, and its answer serves everybody
  for six hours.

## Development

It needs Java 25, the [Clojure CLI](https://clojure.org/guides/install_clojure),
[babashka](https://babashka.org) and, for the security checks, Docker.

Run `make` to list the targets. `make ci` runs what the pipelines run.

| Pipeline | What it does |
|---|---|
| [Quality](.github/workflows/quality.yml) | format, lint, conventions and no reflection |
| [Tests](.github/workflows/test.yml) | every test |
| [Documentation](.github/workflows/docs.yml) | links |
| [Security](.github/workflows/security.yml) | secrets in the history and known vulnerabilities |

They are written once, in [`fintrack`](https://github.com/AF2B/fintrack/tree/main/.github/workflows).
The same repository builds the image and the final program, which has every service inside.

## Versions

Tags are `v1`, `v2`, `v3`... The [changelog](CHANGELOG.md) says what each one
brought. The implementation before `v5` was written in Go, and the one from `v5`
to `v7` in Haskell.
