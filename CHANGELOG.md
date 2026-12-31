# Changelog

What each version brought. The newest one comes first.

## v5 (2026-12-31)

- The service is written in Haskell, with the same routes and the same answers
- A page or a file has up to 2 MB, instead of 4: a real coupon has less than 0.5 MB, and a hostile page of 4 MB took too much memory
- Settings only come from the environment: the YAML file of `--config` is gone
- Four pipelines check the format, the tests, the documentation and the security

## v4 (2026-12-26)

- Memory of a hostile page is bounded

## v3 (2026-12-26)

- Control characters of a coupon are spaces

## v2 (2026-12-26)

- Coupon reader accepts only what the ledger can keep

## v1 (2026-12-26)

- Reader of fiscal coupons
