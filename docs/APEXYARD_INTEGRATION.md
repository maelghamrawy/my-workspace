# ApexYard Integration with Cursor

This document explains how ApexYard governance is integrated with Cursor in the my-workspace project.

## Table of Contents

1. [Overview](#overview)
2. [What is ApexYard?](#what-is-apexyard)
3. [Integration Mode](#integration-mode)
4. [Project Structure](#project-structure)
5. [Daily Workflow](#daily-workflow)
6. [Cursor Setup](#cursor-setup)
7. [Conventions & Gates](#conventions--gates)
8. [Testing & Quality](#testing--quality)
9. [References](#references)

---

## Overview

This project uses **ApexYard** governance conventions to ensure high-quality, well-documented AI-assisted development. We use ApexYard in **embedded mode**, which means we follow ApexYard's workflow and conventions without maintaining a separate ops fork.

**Key Benefits:**
- ✅ Structured workflow from idea to production
- ✅ Clear branch naming and PR conventions
- ✅ Ticket-first development (every change has a GitHub issue)
- ✅ Quality gates (design → build → review → merge → done)
- ✅ Consistent code review practices
- ✅ Documentation standards

---

## What is ApexYard?

**ApexYard** is an SDLC framework for AI-assisted software development. It adds gates, reviews, and records to each change.

> "Your AI engineering org, governed. Ship agent-built code safely to production."

**Key Features:**
- Automatic code review workflows
- Launch-readiness checks
- Multi-project portfolio management
- Mechanical enforcement of best practices
- Integration with Claude Code, Cursor, and other AI coding tools

**Learn More:**
- Website: https://apexyard.ai
- Repository: https://github.com/me2resh/apexyard
- Documentation: https://github.com/me2resh/apexyard/tree/main/docs

---

## Integration Mode

This project uses **embedded mode** ApexYard integration:

| Feature | Embedded Mode (This Project) | Full Ops Fork |
|---------|------------------------------|---------------|
| Conventions | ✅ Yes | ✅ Yes |
| Workflow gates | ✅ Yes (advisory) | ✅ Yes (enforced) |
| Mechanical enforcement | ⚠️ No (manual) | ✅ Yes (automated) |
| Multi-project management | ❌ No | ✅ Yes |
| Upstream sync | ⚠️ Manual reference | ✅ Via `/update` |

**Embedded mode** means:
- We follow ApexYard conventions and workflows
- We reference upstream ApexYard documentation
- Gates are advisory (not automatically enforced)
- Suitable for single projects or small teams
- No separate ops repository needed

**When to upgrade to full ops fork:**
- Managing multiple projects
- Need mechanical enforcement (hooks block bad commands)
- Want `/setup`, `/handover`, and other ApexYard skills
- Running as a team with structured governance needs

---

## Project Structure

### ApexYard Integration Files

```
my-workspace/
├── .apexyard.yml              # Project configuration
├── .apexyard-fork             # Marker file
├── AGENTS.md                  # Entry point for AI agents
├── .cursor/
│   └── rules/
│       └── apexyard.mdc       # Cursor rules (alwaysApply: true)
├── .claude/
│   ├── settings.json          # ApexYard metadata
│   ├── hooks/README.md        # Reference to upstream hooks
│   ├── rules/README.md        # Reference to upstream rules
│   └── README.md              # Integration overview
└── docs/
    └── APEXYARD_INTEGRATION.md  # This file
```

### Application Structure

```
my-workspace/
├── backend/                   # Go API + worker
│   ├── cmd/
│   │   ├── api/              # REST API server
│   │   └── worker/           # Cron jobs
│   ├── internal/
│   │   ├── domain/           # Entities & business rules
│   │   ├── application/      # Use cases
│   │   └── adapter/          # HTTP, DB, Firebase, etc.
│   └── migrations/           # Database migrations
├── mobile/                    # Flutter app
│   ├── lib/
│   │   ├── core/             # Shared infrastructure
│   │   └── features/         # Feature modules
│   └── test/
└── docs/                      # Architecture & contracts
    ├── ARCHITECTURE.md
    ├── API_CONTRACT.md
    └── DB_SCHEMA.sql
```

---

## Daily Workflow

### 1. Starting New Work

```bash
# 1. Create a GitHub issue
gh issue create --title "Add CSV export to reports" --body "..."
# → Creates issue #42

# 2. Create a feature branch
git checkout -b feature/GH-42-csv-export

# 3. Make changes
# ... edit files ...

# 4. Run tests
cd backend && go test ./...
cd mobile && flutter test

# 5. Stage files explicitly (never use git add -A)
git add backend/internal/domain/exporter.go
git add backend/internal/adapter/http/export_handler.go
git add backend/internal/adapter/http/export_handler_test.go

# 6. Commit with clear message
git commit -m "feat: add CSV exporter service"

# 7. Push
git push -u origin feature/GH-42-csv-export

# 8. Open PR
gh pr create --title "feat(#42): add CSV export to reports" \
             --body "..."
```

### 2. Branch Naming Convention

Format: `{type}/{GH-ISSUE}-{description}`

**Types:**
- `feature/` - New features
- `fix/` - Bug fixes
- `refactor/` - Code refactoring
- `docs/` - Documentation changes
- `test/` - Test additions/fixes
- `chore/` - Maintenance tasks

**Examples:**
- `feature/GH-42-csv-export`
- `fix/GH-58-login-timeout`
- `refactor/GH-73-workspace-service`
- `docs/GH-89-api-contract-update`

### 3. PR Title Convention

Format: `type(#ISSUE): description`

**Examples:**
- `feat(#42): add CSV export to reports`
- `fix(#58): resolve login timeout on slow networks`
- `refactor(#73): extract workspace service layer`
- `docs(#89): update API contract with new endpoints`

### 4. Commit Messages

Format: `type: subject`

**Examples:**
```
feat: add CSV exporter service
fix: handle empty workspace list
refactor: extract auth middleware
test: add integration tests for purchase flow
docs: update DB schema with new columns
```

---

## Cursor Setup

### 1. Enable Third-Party Configs

In Cursor:
1. Open Settings (⌘+, or Ctrl+,)
2. Navigate to: **Rules, Skills, Subagents**
3. Enable: **Include third-party Plugins, Skills, and other configs**

This allows Cursor to load `.cursor/rules/apexyard.mdc` and other configuration.

### 2. Verify Rules Load

The file `.cursor/rules/apexyard.mdc` has `alwaysApply: true`, so ApexYard conventions are always active.

### 3. Using Cursor with ApexYard

When you open this project in Cursor:
- ApexYard rules are automatically applied
- Branch naming conventions are suggested
- Ticket-first workflow is recommended
- Quality standards are highlighted

**What Cursor provides:**
- ✅ Convention awareness (through `.cursor/rules/apexyard.mdc`)
- ✅ Workflow guidance (through `AGENTS.md`)
- ✅ Documentation access (through `.claude/` references)

**What Cursor does NOT provide (in embedded mode):**
- ❌ Mechanical enforcement (no hooks blocking bad commands)
- ❌ Automatic code review (no Rex agent)
- ❌ Portfolio management (no `/inbox`, `/projects` skills)

For full mechanical enforcement, fork ApexYard and register this project:
```bash
gh repo fork me2resh/apexyard --clone
cd apexyard
# Then use /handover to register my-workspace
```

---

## Conventions & Gates

### Workflow Gates

```
Planning → Design → Build → Review → QA → Deploy → Monitor
```

#### Gate 1: Design → Build
**Before starting implementation:**
- ✅ GitHub issue created
- ✅ Requirements clear
- ✅ Acceptance criteria defined

#### Gate 2: Build → Review
**Before requesting review:**
- ✅ Tests pass (`go test`, `flutter test`)
- ✅ Linting passes (`go vet`, `flutter analyze`)
- ✅ Code coverage acceptable (>80% for domain logic)
- ✅ No hardcoded secrets

#### Gate 3: Review → Merge
**Before merging:**
- ✅ Code review approved
- ✅ CI checks pass
- ✅ PR description complete with:
  - Summary of changes
  - Testing performed
  - Breaking changes (if any)

#### Gate 4: Merge → Done
**Before closing issue:**
- ✅ Merged to main
- ✅ Deployed (if applicable)
- ✅ QA verified (for user-facing changes)
- ✅ Documentation updated

### Never Do

🚫 **Git anti-patterns:**
- Never push directly to `main`
- Never use `git add -A` or `git add .` (stage files explicitly)
- Never commit secrets or credentials
- Never force-push to shared branches

🚫 **Workflow anti-patterns:**
- Never start coding without a GitHub issue
- Never merge without code review
- Never skip tests
- Never deploy without verification

---

## Testing & Quality

### Backend (Go)

```bash
cd backend

# Linting
go vet ./...

# Tests (requires PostgreSQL)
docker compose up -d  # Start DB
DATABASE_URL='postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable' \
  go test ./...

# Coverage
go test -cover ./...
```

**Standards:**
- ✅ All tests must pass before commit
- ✅ Domain logic coverage > 80%
- ✅ No `go vet` warnings

### Mobile (Flutter)

```bash
cd mobile

# Linting
flutter analyze

# Tests
flutter test

# Coverage
flutter test --coverage
```

**Standards:**
- ✅ All tests must pass before commit
- ✅ No analyzer warnings
- ✅ Widget tests for critical UI flows

### Integration Tests

For end-to-end testing:
1. Start backend: `cd backend && go run ./cmd/api`
2. Start mobile: `cd mobile && flutter run`
3. Test critical flows manually or with integration tests

---

## References

### ApexYard Upstream

- **Main repository:** https://github.com/me2resh/apexyard
- **Website:** https://apexyard.ai
- **Documentation:** https://github.com/me2resh/apexyard/tree/main/docs
- **Cursor adapter:** https://github.com/me2resh/apexyard/blob/main/docs/cursor-adapter.md
- **Getting started:** https://github.com/me2resh/apexyard/blob/main/docs/getting-started.md

### ApexYard Core Concepts

- **CLAUDE.md:** https://github.com/me2resh/apexyard/blob/main/CLAUDE.md
- **AGENTS.md:** https://github.com/me2resh/apexyard/blob/main/AGENTS.md
- **Hooks:** https://github.com/me2resh/apexyard/tree/main/.claude/hooks
- **Rules:** https://github.com/me2resh/apexyard/tree/main/.claude/rules
- **Skills:** https://github.com/me2resh/apexyard/tree/main/.claude/skills

### Project Documentation

- **Architecture:** `docs/ARCHITECTURE.md`
- **API Contract:** `docs/API_CONTRACT.md`
- **DB Schema:** `docs/DB_SCHEMA.sql`
- **Main README:** `README.md`

### Key Files in This Integration

- **AGENTS.md** - Entry point for all AI coding agents
- **.cursor/rules/apexyard.mdc** - Cursor-specific rules
- **.claude/settings.json** - ApexYard metadata
- **.apexyard.yml** - Project configuration

---

## Questions & Support

### Common Questions

**Q: Why embedded mode instead of full ops fork?**
A: Embedded mode is simpler for single projects. Upgrade to ops fork when managing multiple projects or needing mechanical enforcement.

**Q: Can I use ApexYard with other AI tools (Claude Code, Aider, etc.)?**
A: Yes! `AGENTS.md` is the universal entry point. Each tool may have different levels of integration.

**Q: Do I need to follow every convention?**
A: Yes, for consistency. If a convention doesn't fit, discuss with the team first.

**Q: What if I accidentally push to main?**
A: Create a revert commit, then redo the work properly with an issue and PR.

### Getting Help

1. **Project questions:** Check `docs/` or ask the team
2. **ApexYard questions:** See https://github.com/me2resh/apexyard/issues
3. **Integration issues:** Review this document or `.claude/README.md`

---

## Upgrading to Full ApexYard Ops Fork

If you need mechanical enforcement or multi-project management:

```bash
# 1. Fork ApexYard
gh repo fork me2resh/apexyard --clone
cd apexyard

# 2. Run setup
# (In Claude Code or compatible tool)
/setup

# 3. Register this project
/handover https://github.com/maelghamrawy/my-workspace

# 4. Install Cursor adapter (if using Cursor)
bash bin/install-cursor-adapter.sh
```

See: https://github.com/me2resh/apexyard/blob/main/docs/getting-started.md

---

**Version:** 1.0  
**Last Updated:** December 4, 2026  
**ApexYard Version:** v5.10.0  
**Integration Mode:** Embedded
