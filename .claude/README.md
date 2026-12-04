# .claude/ Directory

This directory contains ApexYard integration configuration for Claude Code and compatible AI coding tools.

## Purpose

This project follows **ApexYard** governance conventions in **embedded mode**:
- We adopt ApexYard's workflow and conventions
- We reference upstream ApexYard documentation
- We do not duplicate the full ApexYard framework here
- Mechanical enforcement is advisory (not automated hooks)

For full ApexYard enforcement, consider setting up an ops fork: https://github.com/me2resh/apexyard

## Contents

- `settings.json` - Project configuration and ApexYard metadata
- `hooks/` - Placeholder for custom hooks (references upstream)
- `rules/` - Placeholder for custom rules (references upstream)
- `skills/` - Placeholder for custom skills (references upstream)

## ApexYard Integration Mode

**Embedded mode** means:
- ✅ Follow ApexYard conventions (branch naming, PR format, ticket-first, etc.)
- ✅ Use ApexYard workflow gates (Design → Build → Review → Merge → Done)
- ✅ Reference upstream ApexYard documentation
- ⚠️ No automatic hook enforcement (manual adherence)
- ⚠️ No multi-project portfolio management

For the full ApexYard experience with mechanical gates, fork ApexYard:
```bash
gh repo fork me2resh/apexyard --clone
cd apexyard
# Then register this project
```

## Key Conventions

From ApexYard (see `.cursor/rules/apexyard.mdc` and `AGENTS.md`):

1. **Ticket-first**: Create GitHub issue before code changes
2. **Branch naming**: `{type}/{GH-ISSUE}-{description}`
3. **PR titles**: `type(#ISSUE): description`
4. **No direct main push**: All changes via PR
5. **Explicit staging**: No `git add -A` or `git add .`
6. **Tests required**: Run before committing
7. **Code review**: Required before merge

## Upstream References

- Main repo: https://github.com/me2resh/apexyard
- Cursor adapter: https://github.com/me2resh/apexyard/blob/main/docs/cursor-adapter.md
- Getting started: https://github.com/me2resh/apexyard/blob/main/docs/getting-started.md
- Full hooks: https://github.com/me2resh/apexyard/tree/main/.claude/hooks
- Full rules: https://github.com/me2resh/apexyard/tree/main/.claude/rules
- Full skills: https://github.com/me2resh/apexyard/tree/main/.claude/skills

## Documentation

For this project's ApexYard integration workflow, see `docs/APEXYARD_INTEGRATION.md`.
