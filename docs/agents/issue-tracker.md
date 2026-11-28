# Issue tracker: Beads

Issues and specs for this repo live in the local Beads database, not in GitHub Issues. Use the `bd` CLI for all operations. Run `bd prime` for the full command reference. Never use `bd edit`: it opens an editor and hangs.

## Conventions

- **Create an issue**: `bd create --title "..." --type task|bug|feature|epic --priority 2 --body-file -` with the description on stdin (use a heredoc for multi-line bodies). Add `--silent` to print only the new id.
- **Read an issue**: `bd show <id> --json --include-comments`.
- **List issues**: `bd list --json`, filtered with `--label`, `--parent`, and `--status`. Add `--all` to include closed issues.
- **Make an issue a child of a parent**: `bd create --parent <parent> ...`, or `bd update <child> --parent <parent>` afterwards.
- **Comment on an issue**: `bd comments add <id> "..."`, or `bd comments add <id> -f <file>`.
- **Apply / remove labels**: `bd update <id> --add-label "..."` / `--remove-label "..."`. Labels need no creation step; they exist once applied.
- **Block one issue on another**: `bd dep add <issue> <depends-on>`.
- **Close**: `bd close <id> --reason "..."`.

Specs are issues of `--type epic`; their tickets are children of the epic.

Do not run `bd dolt push`, or any git commit or push, unless the user asks.

## When a skill says "publish to the issue tracker"

Create a Beads issue with `bd create`.

## When a skill says "fetch the relevant ticket"

Read it as in **Read an issue** above.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single epic with **child** issues as tickets.

- **Map**: one epic labelled `wayfinder:map`, holding the Notes / Decisions-so-far / Fog body. `bd create --type epic --labels wayfinder:map`.
- **Child ticket**: `bd create --parent <map> --labels wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`), with the question in the description.
- **Blocking**: `bd dep add <child> <blocker>`. A ticket is unblocked when every blocker is closed.
- **Frontier query**: `bd ready --parent <map> --unassigned --json`; the first result wins.
- **Claim**: `bd update <id> --claim`, the session's first write.
- **Resolve**: `bd comments add <id> "<answer>"`, then `bd close <id>`, then append a context pointer (gist + link) to the map's Decisions-so-far.
