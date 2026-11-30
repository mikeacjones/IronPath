# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on this project.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:1105d646 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->


## Build & Test

Xcode project `IronPath.xcodeproj`, schemes `IronPath` (iPhone app, unit and UI tests) and `IronPathWatch`. Sources are in file-system-synchronised groups: a new file in a target's folder is picked up without editing the project.

```bash
# Everything: unit tests (XCTest and Swift Testing) and UI tests. Keep parallel testing off.
xcodebuild test -project IronPath.xcodeproj -scheme IronPath \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO

# Unit tests only, or one UI test class
xcodebuild test ... -only-testing:IronPathTests
xcodebuild test ... -only-testing:IronPathUITests/EquipmentLoadUITests
```

UI tests launch with `-uiTesting`, which gives the app throwaway storage that starts empty on every launch; `-seedOnboarded` and `-seedHistory` start past onboarding. Use `XCUIApplication.launchSeeded()` and the other steps in `IronPathUITests/UITestHelpers.swift`. `GlassTourUITests` attaches a screenshot of every screen; export them with `xcrun xcresulttool export attachments`.

## Architecture Overview

SwiftUI app with `@Observable` view models. `IronPath/Training/` builds plans and workouts from fixed rules; there is no AI service. `IronPath/Persistence/` stores every value as its own SwiftData record synced through CloudKit (see `docs/adr/0002`). `IronPath/Models/EquipmentLoad/` answers which weights a gym can load, in the unit a screen shows. `Shared/` and `IronPathWatch/` hold the watch app. Each directory has a `CLAUDE.md` index of its files.

## Conventions & Patterns

- Use the words in `GLOSSARY.md`.
- A workout keeps the unit it was created in. Anything that compares a workout's weight with a Gym Profile's equipment goes through `EquipmentLoad`.
- Style custom surfaces with `IronPath/Views/Components/SurfaceStyles.swift`: content cards on the shared fills, Liquid Glass only for controls that float over content.
- A change to a screen is checked in the simulator, not only by building.

## Agent skills

### Issue tracker

Issues live in Beads (`bd`), not GitHub Issues. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary, applied as Beads labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
