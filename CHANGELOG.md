# Changelog

What each version brought. The newest one comes first.

## v8 (2027-01-01)

- The service is written in Clojure, over the Borba framework, with the same routes and the same answers
- A route and a setting are data, in one file

## v7 (2027-01-01)

- The official inflation of the last months, as the central bank publishes it, to compare with the prices that a person pays

## v6 (2026-12-31)

- A file above the limit is always answered with its reason: before, the connection could break and the person saw a network error
- A program that cannot start tells the reason in one line, such as the setting that is missing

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
