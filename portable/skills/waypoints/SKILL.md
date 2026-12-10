---
name: waypoints
description: Use to manage the user's persistent open-items reminder ("waypoints") — the SessionStart banner that lists unfinished tasks/follow-ups and stays until each is marked done. Invoke when adding a follow-up you want surfaced next session, marking one done, listing what's open, or reconciling the store during a session wrap-up. Also invoke on generic open-item language even when the user doesn't say "waypoint" — "add this to my to-do list", "track this as a loose end", "remind me about X next time", "don't let me forget this", "keep this on my radar". Also read this when you see the "waypoints:" startup banner and want to know how to act on or clear its items.
---

# waypoints — persistent open-items reminder

## Rule zero: never hand-edit the store file

- NEVER open `~/.claude/waypoints.json` in an editor.
- NEVER write it with `cat >`, `sed`, `python -c`, `jq`, or a heredoc.
- NEVER "fix" it by hand, even when it already looks broken.
- Make EVERY change with `python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py` — `add`, `edit`, `done`, `rm`, `triage`, `reopen`.
- Reason: the file is ONE JSON document. One bad quote makes `json.load` fail for the whole
  file, so ALL items become unreadable at once — not the one you touched.
- This happened on 2026-09-03. A hand-edit spliced unescaped prose into an item and the entire
  store went unreadable.
- If the file IS broken: run `python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py recover`. It puts the newest backup that actually
  parses back in place, keeps the damaged file, and records the recovery in the journal.
- If a command seems awkward, run `python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py --help`. Do not fall back to editing the file.
- If the reason to reach for an editor is "I do not remember the command", run `waypoints` with
  no arguments **on a terminal**: it prints the dashboard and then an interactive selector over
  the whole command surface, echoing each real invocation before running it. It composes an argv
  and hands it to this same CLI, so nothing about the guards or the journal changes. That is the
  sanctioned answer to not remembering a flag — hand-editing never is.

A "waypoint" is a point still **ahead** of you on the journey — an unfinished task/follow-up you
want surfaced at the start of every session **until you reach (complete) it**. Unlike Claude Code's
native *checkpoints* (`/rewind` — an undo/restore snapshot you go *backward* to), waypoints are
**forward-looking** and **persist until marked done**. And unlike anything that detects an
*accidentally* cut-off session — which self-denoises once you've had a clean one — waypoints track
**deliberate** open items and do **not** self-denoise.

## The store

`~/.claude/waypoints.json` (override with `$WAYPOINTS_FILE`), a user file **outside** this plugin so
updates never touch it. The shape below is documentation for reading — **not** an invitation to
write it (see rule zero); to read it programmatically use `python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --json`:
```json
{ "version": 1, "items": [
  { "id": "kebab-slug", "title": "one-line headline (banner)",
    "summary": ["key point", "another"], "detail": "full continuity dump (on-demand only)",
    "surface_on": "YYYY-MM-DD or null", "created": "YYYY-MM-DD", "done": false } ] }
```
`surface_on` is the **earliest** date an item appears — NOT an expiry. Undated items show every
session; dated ones show on and after that date, and both persist until done.

**Optional verdict fields.** An item may also carry `tier` (`do-now` | `heavy` | `gated` |
`waiting`) and, when gated, `gate_reason`; when waiting, `waiting_on` — a LIST of
`"<item-id> @ <milestone>"` strings (one shape on disk, even for a single target). Both are **absent unless set** — an untriaged item has neither key, so nothing
written before verdicts existed needs migrating, and `untriaged` stays a real third state rather
than a silent synonym for "actionable". An item nobody has assessed is not thereby known to be
unblocked.

**Optional repo category.** An item may also carry `repos` — a LIST of bare repo directory
names, **absent unless set** (`add --repo NAME`, repeatable; `edit <id> --repo NAME` APPENDS and
dedupes; `--clear-repo` removes). `list --repo NAME` / `search --repo NAME` filter to one repo's
items and compose with the views. The value is a directory NAME, not a path — a `/` is refused
at write, as are blank names, surrounding whitespace and duplicates.

**Recency filter.** `list --since YYYY-MM-DD` / `--age Nd` (and the same on `search`) filter by
the item's `created` date and compose with everything above — for a plain "waypoints from the
last 7 days" prompt, run `python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --open --age 7d` instead of reading the store.

## Reading the queue programmatically

`python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --json` emits a **documented contract** — use it instead of parsing the store
file, which is free to change shape:

```json
{ "contract": 3, "generated": "YYYY-MM-DD",
  "counts": { "total": 0, "open": 0, "done": 0, "surfaceable": 0,
              "gated": 0, "waiting": 0, "actionable": 0, "untriaged": 0, "pinned": 0 },
  "items": [ { "id": "…", "title": "…", "summary": [], "detail": "…",
               "created": "YYYY-MM-DD", "surface_on": null, "done": false, "priority": 0,
               "surfaceable": true, "tier": null, "gate_reason": null,
               "waiting_on": null, "pinned": false, "pin_reason": null, "repos": null } ] }
```

- `contract` versions the **output**, independently of the store's `version`.
- `tier`/`gate_reason`/`repos` are always present here and `null` when unset — a consumer never has
  to tell a missing key from a null one, even though the store itself omits them.
- `gated + waiting + actionable + untriaged == open`, so you can verify nothing was dropped.
  (Contract **2** added `waiting` and `waiting_on`; the version moved because this very sum
  changed, so a consumer auditing the old three-way sum would fail its own audit. Contract **3**
  added `pinned`/`pin_reason`; `repos` rides 3 **unchanged** — purely additive, no invariant moved.)
- A filtered view adds `"view"` and narrows `items`, but `counts` still describe the **whole**
  store — a subset should never be mistakable for the total.

**Symmetric views, equal citizens:** `--gated`, `--waiting`, `--actionable`, `--untriaged` (add `--open` to drop
done items). None is the default and none is privileged. In particular the store does **not** sort
gated items last: a gate reason is a question you owe yourself, and burying it would assume some
*other* tool is consuming the rest of the list.

**Three tiers, so the banner stays tidy without discarding context:** `title` (headline, always
shown) + `summary` (a few short bullets, shown under the title) + `detail` (the full dump, **never**
in the banner — read on demand with `show`). Keep `title` short and push specifics into `--point`
bullets; put the long "reconstitute this after a /clear" context in `--detail`. `id` and `created`
are immutable across edits — a stable id is why `edit` exists.

## Managing waypoints

The user manages waypoints **by talking to you** — they do not type a console command. You add and
close items on their behalf and surface the open ones in conversation. Use the bundled CLI:
```sh
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list                       # Claude Code v2.1.91+ puts the plugin's bin/ on the Bash-tool PATH
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --json                # the documented contract above (for reading, not parsing the store)
waypoints                            # bare = dashboard; `waypoints` is on PATH (so is python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py)
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list                    # ONE LINE per item, grouped; --verbose restores the rest
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --gated|--waiting|--actionable|--untriaged [--open]   # symmetric views
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list [--limit N] [--page N] [--max-chars N] [--all]        # bounded output
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py list --repo NAME [--open] # one repo's items; composes with the views above
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py triage <id> --tier do-now|heavy|gated|waiting
                 [--gate-reason "…"] [--waiting-on "<id> @ <milestone>"]... | --clear
                 # --waiting-on is REPEATABLE; releases only when ALL targets land
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py resolve                 # release waiting items whose target landed
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py add "Title" [--point "key pt" ...] [--detail "…"] [--surface-on YYYY-MM-DD] [--id slug] [--repo NAME ...] [--print-id]
#   --id picks the id up front (kebab-case; refused if any open OR archived item has it).
#   --print-id prints ONLY the minted id, for capture: id=$(python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py add … --print-id).
#   Linking several new items: create them ALL first, take each id from its `added [id]`
#   line (or --print-id), NEVER type a guessed slug — a link written before the item exists
#   dangles when the guess is wrong (done/edit warn on `waypoint <slug>` refs that match
#   nothing). add also warns (without blocking) when the title overlaps an open item's.
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py edit <id> [--title "…"] [--add-point "…" ...] [--clear-summary] [--detail "…"] [--surface-on YYYY-MM-DD] [--clear-surface-on] [--repo NAME ...] [--clear-repo]
#   --add-point APPENDS a bullet, keeping the existing ones — this is what you want when recording new information.
#   --point APPENDS a bullet, keeping the existing ones (--add-point is an alias). Only
#   --replace-points discards the whole list, and it echoes what it dropped. To fix a single
#   wrong bullet use --set-point N "…" or --rm-point N (1-based, as `show` numbers them).
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py show <id>                  # print title + summary + full detail (the "pick it up" view)
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py search "kw" [--all] [--repo NAME]   # find items by keyword: title, bullets AND detail.
                                         # ALWAYS use this to answer "is this already tracked?" --
                                         # `list | grep` misses matches past the view's 96-char
                                         # title truncation and reads as a genuine absence (it
                                         # caused a real duplicate). --all includes archived, which
                                         # is what answers "was this EVER tracked?". --repo scopes
                                         # the search to one repo's items.
                                         # Search, READ the result, THEN add — never chain
                                         # search and add in one command; a search chained
                                         # before a write is not a check.
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py done <id> --evidence "…commit <sha>, tests N/N"  # REQUIRED: what was achieved + a
#                                         concrete reference. An off-hand comment is REFUSED.
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py done <id> --no-evidence "superseded by <id>"     # closes without work evidence
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py done <id> [--as "outcome"] # --as rewrites the title to the resolution
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py reopen <id>                # undo done (inverse of `done`)
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py toggle <id>                # flip an item's done state in one call
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py priority <id> <level>      # int; higher sorts earlier in the banner (default 0)
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py reorder <id> <position>    # move to an explicit 0-based position in the list
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py prune                      # MOVE all done items to the archive (destroys nothing)
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py rm <id>                    # remove ONE item from the live store, into the archive
#   Works on an OPEN item too (that is what it is for — clearing a stray probe without a hand-edit);
#   it closes it on the way out and says so. Bare `rm` NEVER deletes.
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py restore <id>               # archive -> live store, still done
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py archive list [--json]      # the closed-item paper trail
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py archive show <id>          # an archived item's full record
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py journal [--id <id>] [--since YYYY-MM-DD]
#   The append-only mutation history: which command changed what, when, with the before/after of
#   each item it touched. Never pruned. Use it INSTEAD OF speculating when something looks wrong —
#   "when did this lose its bullets" is a lookup, not a guess.
python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py rm <id> --delete --confirm # PERMANENT deletion. Archive-only, both flags required,
#   one exact id. Refuses with exit 2 if either flag is missing or the item is still live.
```
Item lifecycle: `open` → `done` (live, out of the banner) → `archived` (separate file, readable and
restorable) → `deleted` (gone). The closed trail is how the user reconstructs where an error slipped
in, so **nothing routine destroys it** — and `reopen <id>` auto-restores from the archive in one
step, so a premature close is always recoverable. Prefer `rm` over hand-editing the store file.

Three records, three jobs — do not substitute one for another: `journal` = every mutation, permanent
(*where did this go wrong*); `archive list` = closed items, human-readable (*how did this resolve*);
`~/.claude/waypoints-backups/` = a bounded ring of whole-file snapshots (*put it back*). The ring is
deliberately small **because** the journal is permanent.
Prefer **`edit`** to fix or enrich an existing item — it keeps the `id` and `created`. Never
`done`+re-`add` to "update" (that regenerates the id, drops `created`, and leaves a false ✓). When
picking an item back up, `show <id>` to read its full `detail` (the banner only carries title +
summary bullets). If the user says "actually that's not done" (marked done in error, or the fix
didn't hold), use `reopen` rather than re-`add`ing — same reason as `edit`: keeps the id.
`toggle` is a one-call convenience when you don't know or care which state it's currently in.
Use `priority` when an item should consistently jump the queue (urgent/blocking); use `reorder`
only for a one-off manual ordering that doesn't fit the priority model.

**Record a blocker as a blocker.** When you find that an item can't move — it needs a decision only
the user can make, a credential, them to be physically present, or an external system to be up —
`triage <id> --tier gated --gate-reason "<what it's waiting on>"` instead of leaving it looking
actionable. Write the reason as *the thing that would unblock it*, not as a restatement of the task
("needs the user to choose between A and B", not "blocked"). When the blocker clears, retier it
(`--tier do-now`) — that drops the stale reason in the same call.

**Tag the repo when there is one.** Most items belong to a repo or project. When adding an item
that clearly belongs to one, pass `--repo <the bare directory name of its checkout>` (repeatable
for umbrella items); `edit <id> --repo NAME` appends later and is a safe no-op if the item already
has it. The value is what `list --repo` / `search --repo` join against, so it is a directory NAME,
not a path to it (`free-agents`, never `…/free-agents`) — a `/`, blank name, surrounding
whitespace or a duplicate is refused rather than repaired. Items that belong to no repo just get no
flag; the field stays absent.

**Blocked on another ITEM, not on a person?** Use `--tier waiting --waiting-on "<id> @ <milestone>"`
instead of `gated`. It is the one block this store can clear by itself: closing the target releases
the dependent automatically (to `untriaged`, since its own weight was never assessed while it
waited). Give the milestone — "when that item is done" is often not the real trigger. Repeat `--waiting-on`
if it waits on more than one item; it then releases only when they have ALL landed, and one missing
target makes the whole spec stale rather than partly satisfied. Do NOT also
leave a `WAIT:` prefix in a gate reason afterwards: that is two records of one fact, and the store
refuses a gate reason on a non-gated item anyway, so a half-migration silently drops the prose.
Move tier and target in the SAME call. Past a few gated items the banner
collapses them into one counted line with `/waypoints-gated` to expand, so the reason is what makes
that line worth expanding.

**Resolve before you close.** When a waypoint's title reads as an open question or pending decision
("Confirm X works", "Decide + open the PRs", "Test whether Y…"), a bare `done` leaves the ✓ next to
an unanswered question — the record then contradicts itself and the *outcome* is lost. Close it with
`done <id> --as "what actually happened"` so the title states the resolution in one atomic call
(keeps the `id`/`created`, no separate `edit` needed). Plain task imperatives ("Fix the bug",
"Publish the PR") read fine as done and need no `--as`. If you `done` an open-question title without
`--as`, the CLI prints a non-blocking ⚠️ reminder with the exact `--as` re-run — heed it rather than
leaving the stale question closed.
The bare command is **`python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py`** — that's the shipped filename; note the `.py` (bare
`waypoints` will not resolve). If it isn't on PATH (older Claude Code), fall back to
`python3 "$CLAUDE_PLUGIN_ROOT/scripts/waypoints.py"` while a skill/hook is running, or edit
`~/.claude/waypoints.json` directly.

## When to act

- **You see the `waypoints:` startup banner** → those are the user's open items. Help progress the
  relevant one(s); when one is genuinely finished, mark it done (`python3 $CLAUDE_PLUGIN_ROOT/scripts/waypoints.py done <id> --evidence "…"` — evidence is required and must point at something concrete).
- **You create a follow-up** the user should not lose (a deferred task, a blocked item, a "later"
  decision) → `add` it, with a `--surface-on` date if it only becomes relevant later.
- **Session wrap-up** → reconcile the store *against itself*: `done` what's finished, `edit` titles
  that no longer describe reality, `add` follow-ups this session created, and re-`triage` anything
  whose blocker has cleared. The question this answers is **"is my queue accurate?"**

  **Scope note:** this is store-local. Scanning *other* surfaces — memories, project notes, plan
  files — for pending markers that were never tracked here is a different job: it belongs to
  whatever cross-surface reconciliation discipline you have, not to this store. Keeping the two
  apart is deliberate; a queue that also claims to audit everything else ends up doing both badly.
  If nothing in your setup owns that sweep, do it deliberately and feed the results in via `add`.

## Keep it the single source of truth for the *reminder*

When an open item also has a detailed memory (the how-to, rationale), keep the **reminder** in the
waypoints store and the **detail** in the memory, with the store item's `detail`/title pointing at
the memory — don't duplicate the full content in both.

## Branding (🧭)

This feature has a visual identity — the compass **🧭**. When you refer to the waypoints *feature*
in prose, mark genuine references to it with 🧭 on the first/prominent mention in a message (not
incidental uses of the word "waypoint"). The SessionStart banner leads with 🧭 for the same reason,
and the model-facing context re-states this each session, so the mark ships with the plugin for
every user rather than depending on any one machine's config.

## Disabling

It's a plugin — if the banner is ever too naggy, disable or uninstall it via `/plugin`. Your store
file is left intact.
