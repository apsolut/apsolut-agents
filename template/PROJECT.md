<!-- apsolut-agents: tier=0 kind=instance -->
# PROJECT — stack facts (fill this in)

The only project-specific file. Every agent reads it every session, so keep it short and
true, and delete rows you don't need.

| | |
|---|---|
| **Project** | `<name — one line what it is>` |
| **Remote** | `<e.g. origin/main>` |
| **Stack** | `<languages, framework, DB, hosting>` |
| **Deploy** | `<the real steps, or "manual">` |

## Commands

| Purpose | Command |
|---|---|
| Install | `<e.g. pnpm i>` |
| Test | `<e.g. pnpm test>` |
| Typecheck, lint | `<e.g. pnpm typecheck && pnpm lint>` |
| Format | `<the formatter this project really uses>` |
| **"Green" =** | `<what must pass before a change is done>` |

## Roster

| Agent | Default lane |
|---|---|
| *(e.g. Claude)* | *(e.g. root-cause fixes, review, tests)* |
| Human | push/deploy, tiebreak, legal/billing, one-way doors |

## Hot files (say so in the log before a large edit)

- `<e.g. src/lib/db.ts — changing it also requires updating scripts/seed.ts or external consumer X>`

## Human gates (an agent proposes, the human decides)

- `<e.g. migrations, auth, anything that spends money, prod deploys, deleting data>`

## Do-not-undo (looks wrong, is deliberate)

- `<e.g. X is uncached because … — see decisions/DECISIONS.md>`
- `<e.g. "Workspace" in UI = Incubator in code; follow src/v2/, src/v1/ is legacy>`
