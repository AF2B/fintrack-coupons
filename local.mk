# How to start the service. The Makefile includes this file.

.PHONY: run

run: ## Start the service on http://127.0.0.1:8084
	clojure -M -m fintrack.coupons.program serve
