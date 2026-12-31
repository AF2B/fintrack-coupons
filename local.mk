# How to start the service. The Makefile includes this file.

.PHONY: run

run: ## Start the service on http://127.0.0.1:8084
	cabal run --verbose=1 fintrack-coupons -- serve
