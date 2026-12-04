# ApexYard Hooks Reference

This directory serves as a pointer to upstream ApexYard hooks.

## Embedded Mode (Advisory)

This project uses ApexYard in **embedded mode**, which means:
- Hooks are not mechanically enforced
- Conventions are followed manually
- For full enforcement, use an ApexYard ops fork

## Upstream Hooks

ApexYard provides ~60 shell hooks that mechanically enforce SDLC rules:

**Git workflow hooks:**
- `block-main-push.sh` - No direct pushes to main
- `block-git-add-all.sh` - No `git add -A` or `git add .`
- `validate-commit-message.sh` - Enforce commit format
- `validate-pr-create.sh` - Enforce PR title format

**Quality gates:**
- `require-active-ticket.sh` - Ticket-first editing
- `check-secrets.sh` - Secrets scanning
- `block-unreviewed-merge.sh` - Two-marker merge gate
- `require-agdr-for-arch-changes.sh` - Architecture decisions

**Reference:**
https://github.com/me2resh/apexyard/tree/main/.claude/hooks

## Cursor Integration

For Cursor with mechanical enforcement, install the ApexYard adapter:

```bash
# In an ApexYard ops fork
bash bin/install-cursor-adapter.sh
```

See: https://github.com/me2resh/apexyard/blob/main/docs/cursor-adapter.md

## This Project

For this project's conventions (advisory, not enforced), see:
- `AGENTS.md` - Core workflow
- `.cursor/rules/apexyard.mdc` - Conventions
- `docs/APEXYARD_INTEGRATION.md` - Full guide
