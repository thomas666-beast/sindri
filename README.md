# sindri

A marketplace for makers. Buy and sell code, design, and tech services with
**escrow protection**: the seller doesn't get paid until the buyer confirms the
work, or a dispute window passes.

Sindri is free and open-source software (MIT).

- **Backend:** Go 1.26, chi, pgx/v5, sqlc, goose, PostgreSQL 15+
- **Frontend:** Vue 3 + TypeScript, Vite, Pinia, vue-i18n
- **Realtime:** one WebSocket per user for chat, typing, read receipts and notifications
- **Money:** integer minor units everywhere, fiat and crypto (BTC, USDT TRC20, USDT ERC20)

---

## Table of contents

- [Quick start](#quick-start)
- [Installation](#installation)
  - [Alpine Linux](#alpine-linux)
  - [Debian / Ubuntu](#debian--ubuntu)
  - [macOS](#macos)
  - [goose and sqlc](#goose-and-sqlc)
- [Configuration (.env)](#configuration-env)
- [Currencies and crypto](#currencies-and-crypto)
- [Admin panel](#admin-panel)
- [Chat](#chat)
- [Makefile reference](#makefile-reference)
- [Production deployment](#production-deployment)
- [Project layout](#project-layout)
- [Testing](#testing)
- [Seed data](#seed-data)
- [Brand name and logo](#brand-name-and-logo)
- [Architecture decisions](#architecture-decisions)
- [Contributing](#contributing)
- [Status and known gaps](#status-and-known-gaps)
- [License](#license)

---

## Quick start

If Go, Node, PostgreSQL and make are already installed:

```sh
make env            # creates .env and web/.env from the examples
make db-create      # creates role "sindri" + databases sindri and sindri_test
make setup          # installs goose + sqlc into ./bin, npm deps, checks the DB
make migrate        # applies migrations to dev + test databases
make seed-named     # optional: creates pitrucci / romeo / james accounts
make run            # terminal 1: API on http://localhost:8080
make web-dev        # terminal 2: frontend on http://localhost:5173
```

Open http://localhost:5173 and log in with:

| Email                  | Password         |
|------------------------|------------------|
| pitrucci@example.com   | hunter2hunter2   |
| romeo@example.com      | hunter2hunter2   |
| james@example.com      | hunter2hunter2   |

To open the admin panel, promote one of them and go to
http://localhost:5173/admin:

```sh
make promote EMAIL=pitrucci@example.com
```

Not sure where to start? Follow the section for your OS below, step by step.

---

## Installation

You need:

| Tool        | Version | Why                                   |
|-------------|---------|---------------------------------------|
| Go          | 1.26.8+ | backend (older Go downloads it, see note) |
| Node + npm  | 20+     | frontend                              |
| PostgreSQL  | 15+     | database (needs `citext` + `pg_trgm`, from the *contrib* package) |
| make, git   | any     | build commands                        |

> **Go version note.** `go.mod` asks for Go 1.26.8. If your distro ships an
> older Go (Alpine 3.23 ships 1.25), the Makefile exports `GOTOOLCHAIN=auto`
> so Go downloads the right toolchain automatically the first time. You don't
> have to do anything. If you run `go` commands by hand outside `make`, prefix
> them with `GOTOOLCHAIN=auto`.

First get the code:

```sh
git clone <your-repo-url> sindri
cd sindri
```

### Alpine Linux

Tested on Alpine 3.23 (busybox `sh`, no bash needed). Run as root (or prefix
with `doas`).

**1. Install system packages** (go, nodejs, npm, make, git, build-base, postgresql18 + contrib + client):

```sh
apk add make
make deps-alpine
```

**2. Start PostgreSQL.**

On a normal Alpine system (OpenRC):

```sh
rc-service postgresql setup     # first time only: initdb
rc-service postgresql start
rc-update add postgresql        # start at boot
```

In a container / chroot without OpenRC:

```sh
mkdir -p /run/postgresql /var/lib/postgresql/data
chown -R postgres:postgres /run/postgresql /var/lib/postgresql
su postgres -c 'initdb -D /var/lib/postgresql/data'
su postgres -c 'pg_ctl -D /var/lib/postgresql/data -l /var/lib/postgresql/pg.log start'
```

**3. Create the database role and databases.** Alpine has no `sudo` by
default, so tell make how to run psql as the `postgres` user:

```sh
make db-create PSQL_ADMIN="su postgres -c psql"
```

**4. Install tools, npm deps, apply migrations, run:**

```sh
make env
make setup
make migrate
make run        # terminal 1
make web-dev    # terminal 2
```

### Debian / Ubuntu

```sh
sudo apt-get install -y make
make deps-debian
sudo service postgresql start     # or: sudo systemctl enable --now postgresql
make db-create                    # uses: sudo -u postgres psql
make env
make setup
make migrate
make run        # terminal 1
make web-dev    # terminal 2
```

> Debian/Ubuntu's `golang-go` and `nodejs` may be old. Go is fine
> (`GOTOOLCHAIN=auto`), but if `node --version` is below 20, install Node
> from [NodeSource](https://github.com/nodesource/distributions) or `nvm`.

### macOS

With [Homebrew](https://brew.sh):

```sh
make deps-macos
brew services start postgresql@18
make db-create PSQL_ADMIN="psql postgres"
make env
make setup
make migrate
make run        # terminal 1
make web-dev    # terminal 2
```

### goose and sqlc

You **don't** install goose (migrations) or sqlc (SQL → Go code generator)
globally. `make tools` (part of `make setup`) installs the pinned versions
into the project's `./bin` folder, and every make target uses them from there:

```sh
make tools
./bin/goose -version   # v3.30.2
./bin/sqlc version     # v1.31.1
```

goose is built with only the PostgreSQL driver (smaller and faster to build).
The first `make tools` takes about a minute; after that it's instant.

If you prefer them on your PATH anyway:

```sh
go install github.com/pressly/goose/v3/cmd/goose@v3.30.2
go install github.com/sqlc-dev/sqlc/cmd/sqlc@v1.31.1
# binaries land in $(go env GOPATH)/bin, add it to PATH
```

To use a different version: `make tools GOOSE_VERSION=v3.x.y` (delete
`./bin/goose` first).

### Custom database credentials

`make db-create` defaults to role `sindri` / password `sindri` and databases
`sindri` + `sindri_test`. Override any of them, and update `.env` to match:

```sh
make db-create DB_USER=me DB_PASS=secret DB_NAME=shop DB_TEST=shop_test
```

It's idempotent: running it again does nothing if everything exists. The app
role does **not** need superuser: `citext` and `pg_trgm` are trusted
extensions, so the database owner can create them during `make migrate`.

`make db-check` verifies that both URLs in `.env` are reachable.

---

## Configuration (.env)

`make env` copies `.env.example` → `.env` and `web/.env.example` → `web/.env`
(it never overwrites existing files). The Makefile reads `.env`
automatically, so you never need to `export` anything.

### Backend (`.env`)

| Variable              | Required    | Default      | Description |
|-----------------------|-------------|--------------|-------------|
| `APP_ENV`             | no          | development  | `production` enables strict checks (secrets must be set, secure cookies) |
| `HTTP_PORT`           | no          | 8080         | API port |
| `DATABASE_URL`        | **yes**     |              | Dev/prod database URL. Optional pool size: `&pool_max_conns=50` (default `max(10, 4×CPU)`) |
| `DATABASE_URL_TEST`   | **yes** (tests) |          | Test database. `make test` always uses it, never your dev DB |
| `APP_ALLOWED_ORIGINS` | **yes**     |              | Comma-separated WebSocket origin allowlist, e.g. `http://localhost:5173` |
| `CURRENCIES`          | **yes**     |              | Enabled currencies, comma-separated, first one is the default. See [Currencies](#currencies-and-crypto) |
| `JWT_SECRET`          | prod        | dev fallback | Signs session JWTs. Use a long random string |
| `CHAT_ENCRYPTION_KEY` | prod        | dev fallback | Base64 of 32 random bytes (AES-256-GCM). `openssl rand -base64 32` |
| `UPLOADS_DIR`         | no          | ./uploads    | Where product images and chat attachments are stored |
| `COOKIE_SECURE`       | no          | auto         | Force `Secure` cookies (automatically on in production) |
| `WEB_DIST_DIR`        | no          | empty        | If set (e.g. `web/dist`), the API also serves the built frontend with SPA fallback |

### Frontend (`web/.env`)

| Variable                       | Required | Description |
|--------------------------------|----------|-------------|
| `VITE_API_URL`                 | dev      | Backend URL the Vite dev server proxies `/api` and `/uploads` to |
| `VITE_APP_BRAND_NAME`          | no       | Brand name in the top bar (default `sindri`) |
| `VITE_APP_BRAND_TAGLINE`       | no       | Tagline under the brand |
| `VITE_MATRIX_RAIN_WITH_CANVAS` | no       | `true` = canvas background animation, otherwise DOM |

---

## Currencies and crypto

Currencies are configured in `.env`:

```ini
CURRENCIES=USD,EUR,BTC,USDT_TRC20,USDT_ERC20
```

- The **first** code is the default: new users get it as their wallet
  currency, and forms preselect it.
- Every time the API starts, this list is applied to the database: listed
  codes are enabled (in this order), all others are disabled.
- An unknown code makes the API refuse to start, with a clear error.
- Disabling a currency never hides money: balances in a disabled currency are
  still shown and can still be withdrawn. You just can't create new products,
  invoices or deposits in it.

Available codes (`SELECT code, name FROM currencies;`):

| Code         | Name                   | Decimals    | Kind   | `network` |
|--------------|------------------------|-------------|--------|-----------|
| `USD` `EUR` `GBP` `CNY` `INR` `BRL` `KES` `MAD` `NGN` | fiat currencies | 2 | fiat | |
| `JPY`        | Japanese yen           | 0           | fiat   | |
| `BTC`        | Bitcoin                | 8 (satoshi) | crypto | `BTC` (Bitcoin) |
| `USDT_TRC20` | Tether USD (TRC20)     | 6           | crypto | `TRC20` (Tron) |
| `USDT_ERC20` | Tether USD (ERC20)     | 6           | crypto | `ERC20` (Ethereum) |

The UI shows the USDT codes as "USDT (TRC20)" and "USDT (ERC20)". They are
separate currencies on purpose: a TRC20 deposit can't be withdrawn as ERC20.

To add a new currency, write a migration that inserts a row in `currencies`
(`code`, `name`, `symbol`, `decimal_digits`, `kind`, `network`), then add the
code to `CURRENCIES`.

All amounts are `BIGINT` in minor units (cents, satoshis, micro-USDT), never
floats. The frontend converts with exact string arithmetic
(`web/src/lib/money.ts`), and an amount with too many decimals is rejected,
not rounded.

### Deposits (dev mode)

Deposits are in **dev mode**: `POST /api/v1/wallet/deposit` credits the
wallet instantly, in any enabled currency, including BTC and USDT. There is no
real payment provider or blockchain watcher yet. This is intentional: replace
the deposit handler when real payments are ready. Withdrawals are always
reviewed by an admin (ADR-003).

### API

```
GET /api/v1/currencies          enabled currencies, in CURRENCIES order
GET /api/v1/currencies?all=1    all currencies, each with "active": true/false
```

---

## Admin panel

The admin panel is a **separate area** of the app with its own layout, at
**`/admin`**:

| URL                 | Page |
|---------------------|------|
| `/admin/login`      | Admin login (own page, no user chrome) |
| `/admin`            | Dashboard |
| `/admin/users`      | Users (search, KYC, warnings, disable) |
| `/admin/lookup`     | Order lookup |
| `/admin/orders`     | Disputes |
| `/admin/withdrawals`| Withdrawal review |
| `/admin/tickets`    | Support tickets |
| `/admin/transactions` | Ledger |
| `/admin/settings`   | Commission, escrow days, KYC gates |

How it works:

- Going to any `/admin/...` URL while logged out redirects to `/admin/login`,
  then back to the page you asked for.
- Logged in as a non-admin? The login page says so and lets you switch
  account.
- Admins see an "admin panel →" link in the normal sidebar. The panel has a
  "back to site" link.
- Admin rights are always checked on the server (every `/api/v1/admin/*`
  route); the frontend guard is just for navigation.
- Disabling a user from the panel also closes their open WebSocket
  connections immediately.

Make someone an admin:

```sh
make promote EMAIL=you@example.com
```

---

## Chat

Encrypted at rest (AES-256-GCM, server-side key, see ADR-007). Direct messages
and groups, attachments, typing indicators, read receipts, unread badges and
live notifications, all over **one WebSocket per browser tab**.

Features:

- **Optimistic sending:** messages appear instantly. If sending fails they're
  marked "failed" with a retry button.
- **Paginated everywhere:** conversations load 30 at a time ("load more"),
  messages load older pages on scroll up. Nothing is loaded all at once.
- **Read receipts:** "delivered", "seen", or "seen by N" in groups.
- **Typing indicator**, throttled, expires after 6 seconds.
- **Auto reconnect** with backoff, also when the tab becomes visible again or
  the network comes back. Missed messages are refetched.
- **Attachments** up to 10 MB, streamed (not buffered in memory), filenames
  sanitized, served only to conversation members, never from `/uploads`.

### Slash commands

Type them in the message box:

| Command          | Where   | Who          | Effect |
|------------------|---------|--------------|--------|
| `/clear`         | any     | anyone       | Clears the conversation on your screen |
| `/leave`         | groups  | any member   | Leave the group |
| `/invite @user`  | groups  | any member   | Add a user to the group |
| `/remove @user`  | groups  | group creator| Remove a member (not yourself, use `/leave`) |

Command confirmations are only shown to you, not sent to other members.

### WebSocket protocol

Endpoint: `GET /api/v1/ws/chat`, authenticated with the session cookie (no
token in the URL, ADR-005). The `Origin` must be in `APP_ALLOWED_ORIGINS`.

Client → server:

```jsonc
{"type":"subscribe",   "conversation_id":"…"}
{"type":"unsubscribe", "conversation_id":"…"}
{"type":"message",     "conversation_id":"…", "body":"hi", "client_id":"tmp-123"}
{"type":"read",        "conversation_id":"…"}
{"type":"typing",      "conversation_id":"…", "is_typing":true}
{"type":"ping"}
```

Server → client:

```jsonc
{"type":"subscribed",   "conversation_id":"…"}
{"type":"message",      "conversation_id":"…", "message":{…}, "client_id":"tmp-123"}
{"type":"chat.unread",  "conversation_id":"…", "user_id":"<author>", "message":{…}}
{"type":"read",         "conversation_id":"…", "user_id":"…", "read_at_unix":1765000000}
{"type":"typing",       "conversation_id":"…", "user_id":"…", "is_typing":true}
{"type":"notification", "notification":{…}}
{"type":"unsubscribed", "conversation_id":"…"}   // you left / were removed
{"type":"error",        "error":"…", "client_id":"tmp-123"}
{"type":"pong"}
```

`client_id` is echoed back so the sender can match its optimistic message.

Limits per connection: 64 KB per frame, 10 messages/second (burst 30), 200
subscriptions. A client that can't keep up (64 queued frames) is
disconnected and reconnects automatically. The server pings every ~54 s.

---

## Makefile reference

Run `make` or `make help` for the list. All targets are POSIX `sh` (work with
busybox on Alpine, dash on Debian, zsh/bash on macOS).

**Setup**

| Target | Description |
|--------|-------------|
| `make deps-alpine` / `deps-debian` / `deps-macos` | Install system packages |
| `make tools`      | Install pinned goose + sqlc into `./bin` |
| `make env`        | Create `.env` and `web/.env` from examples (never overwrites) |
| `make db-create`  | Create DB role + dev/test databases (idempotent). `PSQL_ADMIN=…` to change how psql runs |
| `make db-check`   | Check both database URLs are reachable |
| `make setup`      | `env` + `tools` + `web-install` + `db-check` |

**Run**

| Target | Description |
|--------|-------------|
| `make run`        | API server (dev) |
| `make worker`     | Auto-release worker (releases escrow, runs every 5 min) |
| `make web-dev`    | Vite dev server |
| `make start`      | Production-style: build everything, API serves `web/dist` |

**Database**

| Target | Description |
|--------|-------------|
| `make migrate`         | Apply migrations to dev + test DB |
| `make migrate-status`  | Show migration status (dev DB) |
| `make migrate-create NAME=add_x` | New SQL migration |
| `make migrate-down`    | Roll back the last migration (dev + test) |
| `make sqlc`            | Regenerate Go code from `db/queries/*.sql` |

**Build and quality**

| Target | Description |
|--------|-------------|
| `make build`      | Static binaries into `./bin`: `sindri-api`, `sindri-worker`, `sindri-admin`, `sindri-seed` |
| `make build-api`  | Compile-check every package (`go build ./...`) |
| `make web-build`  | Build the frontend into `web/dist` |
| `make test` / `test-verbose` | Tests against `DATABASE_URL_TEST` (`-v -race` for verbose) |
| `make lint` / `fmt` / `tidy` | `go vet`, `gofmt`, `go mod tidy` |
| `make clean`      | Remove build output (keeps tools in `./bin`) |

**Data**

| Target | Description |
|--------|-------------|
| `make promote EMAIL=…` | Make a user admin |
| `make seed`       | 1000 users + products + funded wallets |
| `make seed-named` | Only the 3 named accounts |
| `make seed-clean` | Remove generated `sindri_*` users |

---

## Production deployment

Build:

```sh
make build        # bin/sindri-api, bin/sindri-worker, ... (CGO_ENABLED=0, static)
make web-build    # web/dist
```

Required in production `.env`: `APP_ENV=production`, real `JWT_SECRET`,
`CHAT_ENCRYPTION_KEY`, `DATABASE_URL`, `APP_ALLOWED_ORIGINS=https://your.domain`,
`CURRENCIES`.

Run two processes (systemd, OpenRC, supervisord…):

```sh
make migrate
WEB_DIST_DIR=web/dist ./bin/sindri-api
./bin/sindri-worker
```

Or simply `make start`, which builds and runs the API serving the frontend.

With `WEB_DIST_DIR` set, one process serves everything:

- `/api/v1/...` is the API, gzip-compressed.
- `/assets/...` is hashed JS/CSS, cached forever (`immutable`).
- Any other path (`/admin`, `/chat`, …) returns `index.html` (no-cache), so
  reloading any page works.
- `/uploads/...` serves public product images (7-day cache, no directory
  listing). `uploads/secure/` (chat attachments) is **never** public; it's
  only available through the authenticated download endpoint.

Put a TLS reverse proxy in front. It **must** forward WebSocket upgrades.
nginx:

```nginx
server {
    listen 443 ssl http2;
    server_name your.domain;
    client_max_body_size 12m;

    location /api/v1/ws/ {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_read_timeout 120s;
    }

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Caddy (handles WebSockets and TLS automatically):

```
your.domain {
    reverse_proxy 127.0.0.1:8080
}
```

Back up the database **and** `UPLOADS_DIR`. Keep `CHAT_ENCRYPTION_KEY` safe:
without it, chat history can't be decrypted.

Single instance only: the WebSocket hub and rate limits live in memory
(ADR-008).

---

## Project layout

```
cmd/
  api/            HTTP server entrypoint
  worker/         Auto-release worker (runs every 5 min)
  admin-cli/      Promote a user to admin
  seed/           Fake users, products, wallets for local testing

internal/
  admin/          Admin operations (users, warnings, tickets, settings)
  auth/           JWT manager, middleware, DB-backed user checker
  category/       Category tree (parent + child)
  chat/           Encrypted chat, WebSocket hub, slash commands, attachments
  config/         .env loading and validation (CURRENCIES, WEB_DIST_DIR, …)
  crypto/         AES-256-GCM for chat at rest
  currency/       Currency metadata, CURRENCIES sync, cache
  db/             Connection pool + sqlc-generated query package
  httpapi/        HTTP handlers, router, static/SPA serving
  notification/   In-app notifications (DB + WebSocket push)
  order/          Orders, invoices, escrow, disputes
  product/        Product listings, images, search
  profile/        Public user profiles, geek stats
  review/         Buyer-to-seller reviews
  settings/       Platform settings (commission, escrow days, KYC gates)
  user/           Registration, auth, search
  wallet/         Balances, deposits, ledger
  withdrawal/     Withdrawal requests + admin review

db/queries/       SQL for sqlc
migrations/       goose SQL migrations

web/              Vue 3 + TypeScript frontend
  public/         Static assets (logo.svg, logo-badge.svg, …)
  src/
    api/          Typed API clients
    components/   Reusable components (SideNav, TopBar, NotificationsBell, …)
    composables/  Composition helpers (useBrand, …)
    config/       Runtime config (brand, API URLs)
    i18n/         Translations
    layouts/      AdminLayout (the separate admin panel)
    lib/          money.ts (exact amounts), ws.ts (shared WebSocket)
    pages/        Page components (user app + Admin*Page + AdminLoginPage)
    stores/       Pinia stores (auth, chat, notifications)
```

---

## Testing

```sh
make test                 # everything, against DATABASE_URL_TEST
make test-verbose         # with -v -race
```

`make test` overrides `DATABASE_URL` with `DATABASE_URL_TEST`, so tests never
touch your dev database. Run `make migrate` first (it migrates both).

One package or one test:

```sh
DATABASE_URL=$DATABASE_URL_TEST go test ./internal/admin/... -v
DATABASE_URL=$DATABASE_URL_TEST go test ./internal/admin/... -run TestSetKYC -v
```

Conventions (see DECISIONS.md):

- **DB cleanup before any assert** (ADR-014): register `t.Cleanup` right
  after a resource ID exists, before any `t.Fatal`.
- **Integration tests, no browser E2E** (ADR-013): `httptest.Server` against
  a real DB.

Frontend type-check and build: `cd web && npm run build`.

---

## Seed data

`cmd/seed` fills the database with fake users, each with 10–20 products and a
funded wallet. Three named accounts always exist: `pitrucci@example.com`,
`romeo@example.com`, `james@example.com`, all with password `hunter2hunter2`.
Generated users are `sindri_NNNN@example.com`, same password.

```sh
make seed                                          # 1000 users
go run ./cmd/seed -users 100 -products-min 3 -products-max 8
make seed-named                                    # only the 3 named accounts
make seed-clean                                    # remove sindri_* users
```

The seed is idempotent: re-running resets the named users' passwords and
skips generated users that exist. Products and wallets use the currencies
from `CURRENCIES`.

---

## Brand name and logo

The brand name is runtime config, not code and not i18n. To rebrand:

1. Change `VITE_APP_BRAND_NAME` in `web/.env` (or `.env.local`).
2. Restart the dev server.
3. If the accent color changes, update `--accent` and `--accent-hover` in the
   theme CSS. The inline `>_` mark uses `currentColor`, so it recolors itself.
4. To change the mark, replace `web/public/logo.svg` (transparent,
   currentColor) and `web/public/logo-badge.svg` (favicon).

The `>_` mark reads as "shell / coding / terminal" and survives a rename. The
name Sindri comes from Norse mythology: the master smith who forged Mjolnir
and Draupnir. See `BRAND.md` for the full contract.

---

## Architecture decisions

`DECISIONS.md` records every policy-level decision: how escrow works, why
withdrawals are admin-reviewed, why passwords are Argon2id, why chat is not
E2EE, how currencies and the admin panel work, and so on. Read it before
changing anything that looks like a rule. New decisions are appended as
ADR-NNN; history is never rewritten.

---

## Contributing

1. Fork and create a branch.
2. `make test` and `make lint` must pass; `cd web && npm run build` too.
3. One logical change per commit.
4. Read `DECISIONS.md` before changing policy. For bigger changes, open an
   issue first.

---

## Status and known gaps

MVP, single-instance deployment (no horizontal scaling, in-memory WebSocket
hub, per-instance rate limits). See ADR-008.

- **Deposits are dev mode:** instant credit, no real payment provider or
  blockchain watcher yet (fiat, BTC and USDT alike).
- **KYC** is partial: admin override exists, no user-facing submission flow
  (ADR-016).
- **No refresh tokens:** JWT lifetime is 24 h. Every request is DB-checked, so
  a disabled user loses access immediately (and their WebSocket is closed),
  but a demoted admin keeps a normal session until it expires.

---

## License

MIT. You are free to use, copy, modify, merge, publish, distribute,
sublicense and/or sell copies of the software, under the conditions of the
MIT License.
