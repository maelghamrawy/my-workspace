# AGENTS.md

Entry point for AI coding agents (Cursor, Claude Code, Aider, Cline, etc.) working in this repository.

## Project Overview

**My Workspace (Bayt)** is a collaborative household shopping, monthly budget, and product consumption tracker.

### Tech Stack

- **Backend**: Go 1.26+ (Gin, pgx, JWT, WebSocket, cron)
- **Mobile**: Flutter 3.50+ (Riverpod, go_router, easy_localization)
- **Database**: PostgreSQL 16

### Project Structure

```
my-workspace/
├── backend/          # Go API (cmd/api) + cron worker (cmd/worker)
│   ├── cmd/
│   │   ├── api/      # REST API server
│   │   └── worker/   # Cron renewal job
│   ├── internal/     # Domain, application, adapter layers
│   └── migrations/   # Database migrations
├── mobile/           # Flutter client
│   ├── lib/
│   │   ├── core/     # Shared infrastructure
│   │   └── features/ # Feature modules
│   └── test/
└── docs/             # Architecture, API contract, DB schema
```

## ApexYard Governance Integration

This project follows **ApexYard** governance conventions for AI-assisted development.

**What is ApexYard?** An SDLC framework that adds gates, reviews, and records to AI-built code.
- Site: https://apexyard.ai
- Repo: https://github.com/me2resh/apexyard

### Core Workflow

```
Planning → Design → Build → Review → QA → Deploy → Monitor
```

### Key Rules

1. **Ticket-first**: Every code change starts with a GitHub issue
2. **Branch naming**: `{type}/{GH-ISSUE}-{description}` (e.g., `feature/GH-42-csv-export`)
3. **PR titles**: `type(#ISSUE): description` (e.g., `feat(#42): add CSV export`)
4. **Never** push directly to `main`
5. **Never** use `git add -A` or `git add .` (stage files explicitly)
6. **Always** run tests before committing
7. **Always** get code review before merging
8. **Never** commit secrets

### Quality Gates

| Gate | Before | Verify |
|------|--------|--------|
| 1 | Design → Build | Requirements clear, ticket exists |
| 2 | Build → Review | Tests pass, lints pass, >80% coverage where applicable |
| 3 | Review → Merge | Code review approved, CI green |
| 4 | Merge → Done | QA verified (for user-facing changes) |

## Development Setup

### Backend

```bash
cd backend
cp .env.example .env
docker compose up -d           # Start PostgreSQL
go run ./cmd/api               # Start API server
```

### Mobile

```bash
cd mobile
flutter pub get
flutter run
```

### Tests & Checks

```bash
# Backend (requires PostgreSQL)
cd backend
go vet ./...
DATABASE_URL='postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable' go test ./...

# Mobile
cd mobile
flutter analyze
flutter test
```

## Working with This Project

### Starting New Work

1. Create a GitHub issue describing the work
2. Create a feature branch: `git checkout -b feature/GH-{ISSUE}-{description}`
3. Make changes following the architecture in `docs/ARCHITECTURE.md`
4. Run tests and linters
5. Commit with clear messages
6. Open PR with format: `type(#ISSUE): description`

### Key Documents

- `README.md` - Quick start guide
- `docs/ARCHITECTURE.md` - System architecture and design principles
- `docs/API_CONTRACT.md` - REST API specification
- `docs/DB_SCHEMA.sql` - Database schema
- `docs/APEXYARD_INTEGRATION.md` - ApexYard workflow details

### Backend Architecture

Clean Architecture with three layers:
- **Domain** (`internal/domain/`) - Entities and business rules
- **Application** (`internal/application/`) - Use cases and ports
- **Adapter** (`internal/adapter/`) - HTTP, WebSocket, SQL, Firebase, cron

Layer rule: Adapters depend inward. Domain never imports adapters.

### Mobile Architecture

Feature-first Clean Architecture:
- **Core** (`lib/core/`) - Shared theme, l10n, network, routing, widgets
- **Features** (`lib/features/`) - Feature modules (auth, home, workspace_detail, etc.)

Each feature has its own `data/`, `domain/`, and `presentation/` layers.

## Cursor-Specific Notes

This project uses Cursor with ApexYard conventions:

1. **Rules load automatically**: `.cursor/rules/apexyard.mdc` is set to `alwaysApply: true`
2. **Third-party configs**: Enable in Settings → Rules, Skills, Subagents → Include third-party configs
3. **Skills available**: ApexYard skills can be referenced via `.claude/` conventions

For detailed Cursor + ApexYard setup, see `docs/APEXYARD_INTEGRATION.md`.

## References

- ApexYard main docs: https://github.com/me2resh/apexyard/tree/main/docs
- Cursor adapter: https://github.com/me2resh/apexyard/blob/main/docs/cursor-adapter.md
- ApexYard harnesses: https://github.com/me2resh/apexyard/tree/main/docs/harnesses

## Questions?

- Project questions: See docs in `docs/`
- ApexYard questions: See https://github.com/me2resh/apexyard
- Code architecture: Read `docs/ARCHITECTURE.md`
