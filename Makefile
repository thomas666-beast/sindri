# POSIX sh so it works on Alpine (busybox ash), Debian/Ubuntu and macOS.
SHELL := /bin/sh
.DEFAULT_GOAL := help

-include .env
export DATABASE_URL
export DATABASE_URL_TEST

# Project-local tools: installed into ./bin, never touches your PATH.
BIN           := $(CURDIR)/bin
GOOSE         := $(BIN)/goose
SQLC          := $(BIN)/sqlc
GOOSE_VERSION ?= v3.30.2
SQLC_VERSION  ?= v1.31.1
# go.mod needs Go 1.26.8; distro Go (e.g. Alpine's) may be older and pinned
# to GOTOOLCHAIN=local. "auto" downloads the right toolchain when needed.
GOTOOLCHAIN   ?= auto
export GOTOOLCHAIN

# How to run psql as the postgres superuser (only for `make db-create`).
#   Debian/Ubuntu/Alpine as root:  make db-create PSQL_ADMIN="su postgres -c psql"
#   macOS (Homebrew):              make db-create PSQL_ADMIN="psql postgres"
PSQL_ADMIN ?= sudo -u postgres psql
DB_USER    ?= sindri
DB_PASS    ?= sindri
DB_NAME    ?= sindri
DB_TEST    ?= sindri_test

.PHONY: help deps-alpine deps-debian deps-macos tools setup env db-create db-check \
        run worker start test test-verbose migrate migrate-status migrate-create \
        migrate-down sqlc build build-api lint fmt tidy clean promote \
        web-install web-dev web-build seed seed-clean seed-named

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(firstword $(MAKEFILE_LIST)) | awk 'BEGIN{FS=":.*?## "};{printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

# ── system packages ──────────────────────────────────────────────────────────

deps-alpine: ## Install system packages on Alpine (run as root)
	@apk add --no-cache go nodejs npm make git build-base \
		postgresql18 postgresql18-contrib postgresql18-client

deps-debian: ## Install system packages on Debian/Ubuntu (uses sudo)
	@sudo apt-get update
	@sudo apt-get install -y golang-go nodejs npm make git build-essential \
		postgresql postgresql-contrib postgresql-client

deps-macos: ## Install system packages on macOS (Homebrew)
	@brew install go node postgresql@18 make git

# ── tools & setup ────────────────────────────────────────────────────────────

tools: $(GOOSE) $(SQLC) ## Install pinned goose + sqlc into ./bin

$(GOOSE):
	@mkdir -p $(BIN)
	@GOBIN=$(BIN) go install -tags='no_mysql no_sqlite3 no_ydb no_libsql no_mssql no_vertica no_clickhouse' \
		github.com/pressly/goose/v3/cmd/goose@$(GOOSE_VERSION)
	@echo "✓ goose $(GOOSE_VERSION) installed in ./bin"

$(SQLC):
	@mkdir -p $(BIN)
	@GOBIN=$(BIN) go install github.com/sqlc-dev/sqlc/cmd/sqlc@$(SQLC_VERSION)
	@echo "✓ sqlc $(SQLC_VERSION) installed in ./bin"

env: ## Create .env and web/.env from the examples (never overwrites)
	@test -f .env || { cp .env.example .env && echo "✓ created .env"; }
	@test -f web/.env || { cp web/.env.example web/.env && echo "✓ created web/.env"; }

db-create: ## Create DB role + dev/test databases (idempotent, needs superuser)
	@printf '%s\n' \
	  "\\set ON_ERROR_STOP on" \
	  "DO \$$\$$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '$(DB_USER)') THEN CREATE ROLE $(DB_USER) LOGIN PASSWORD '$(DB_PASS)'; END IF; END \$$\$$;" \
	  "SELECT 'CREATE DATABASE $(DB_NAME) OWNER $(DB_USER)' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = '$(DB_NAME)')\\gexec" \
	  "SELECT 'CREATE DATABASE $(DB_TEST) OWNER $(DB_USER)' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = '$(DB_TEST)')\\gexec" \
	  | $(PSQL_ADMIN) >/dev/null
	@echo "✓ role $(DB_USER) and databases $(DB_NAME), $(DB_TEST) ready"

db-check: ## Verify DATABASE_URL and DATABASE_URL_TEST are reachable
	@command -v psql >/dev/null || { echo "✗ psql not found — install the postgres client"; exit 1; }
	@psql "$(DATABASE_URL)" -c "SELECT 1" >/dev/null 2>&1 || { echo "✗ cannot connect with DATABASE_URL — is postgres running? check .env"; exit 1; }
	@psql "$(DATABASE_URL_TEST)" -c "SELECT 1" >/dev/null 2>&1 || { echo "✗ cannot connect with DATABASE_URL_TEST — check .env"; exit 1; }
	@echo "✓ database reachable"

setup: env tools web-install ## One-time: .env files, tools, npm deps, verify DB
	@$(MAKE) --no-print-directory db-check
	@echo "✓ setup complete — next: make migrate && make run (and make web-dev)"

# ── run ──────────────────────────────────────────────────────────────────────

run: ## Run the API server
	@go run ./cmd/api

worker: ## Run the auto-release worker
	@go run ./cmd/worker

start: build web-build ## Production-style: built API serving web/dist
	@WEB_DIST_DIR=$${WEB_DIST_DIR:-web/dist} $(BIN)/sindri-api

# ── tests ────────────────────────────────────────────────────────────────────

test: ## Run all tests (against DATABASE_URL_TEST)
	@DATABASE_URL="$(DATABASE_URL_TEST)" go test ./... -count=1

test-verbose: ## Run tests with -v and -race (against DATABASE_URL_TEST)
	@DATABASE_URL="$(DATABASE_URL_TEST)" go test ./... -count=1 -v -race

# ── database ─────────────────────────────────────────────────────────────────

migrate: $(GOOSE) ## Apply pending migrations (dev + test DB)
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL)" up
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL_TEST)" up
	@echo "✓ dev and test databases migrated"

migrate-status: $(GOOSE) ## Show migration status (dev DB)
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL)" status

migrate-create: $(GOOSE) ## Create migration: make migrate-create NAME=create_users
	@test -n "$(NAME)" || { echo "usage: make migrate-create NAME=<name>"; exit 1; }
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL)" create $(NAME) sql

migrate-down: $(GOOSE) ## Roll back the last migration (dev + test DB)
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL)" down
	@$(GOOSE) -dir migrations postgres "$(DATABASE_URL_TEST)" down
	@echo "✓ last migration rolled back (dev + test)"

sqlc: $(SQLC) ## Generate type-safe Go from SQL
	@$(SQLC) generate
	@echo "✓ sqlc code generated in internal/db/dbgen"

# ── build ────────────────────────────────────────────────────────────────────

build: ## Build binaries into ./bin (sindri-api, sindri-worker, sindri-admin, sindri-seed)
	@mkdir -p $(BIN)
	@CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o $(BIN)/sindri-api    ./cmd/api
	@CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o $(BIN)/sindri-worker ./cmd/worker
	@CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o $(BIN)/sindri-admin  ./cmd/admin-cli
	@CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o $(BIN)/sindri-seed   ./cmd/seed
	@echo "✓ binaries in ./bin: sindri-api sindri-worker sindri-admin sindri-seed"

build-api: ## Compile-check every package (go build ./...)
	@go build ./...
	@echo "✓ all packages compile"

lint: ## go vet
	@go vet ./...
	@echo "✓ go vet clean"

fmt: ## Format Go code
	@gofmt -w .

tidy: ## Tidy go.mod
	@go mod tidy

clean: ## Remove build artifacts (keeps ./bin tools)
	@rm -f $(BIN)/sindri-api $(BIN)/sindri-worker $(BIN)/sindri-admin $(BIN)/sindri-seed
	@rm -rf dist/ web/dist/ coverage.out coverage.html
	@echo "✓ build output removed"

promote: ## Promote a user to admin: make promote EMAIL=foo@bar.com
	@test -n "$(EMAIL)" || { echo "usage: make promote EMAIL=<email>"; exit 1; }
	@go run ./cmd/admin-cli "$(EMAIL)"

# ── frontend ─────────────────────────────────────────────────────────────────

web-install: ## Install frontend dependencies (npm ci)
	@cd web && npm ci --no-audit --no-fund --silent
	@echo "✓ frontend dependencies installed"

web-dev: ## Run frontend dev server
	@cd web && npm run dev

web-build: ## Build the frontend into web/dist
	@cd web && npm run build

# ── seed ─────────────────────────────────────────────────────────────────────

seed: ## Seed 1000 users + products + wallets (uses DATABASE_URL)
	@go run ./cmd/seed

seed-clean: ## Remove seeded sindri_* users and their data
	@go run ./cmd/seed -clean

seed-named: ## Re-create only the three named accounts (pitrucci, romeo, james)
	@go run ./cmd/seed -users 0
