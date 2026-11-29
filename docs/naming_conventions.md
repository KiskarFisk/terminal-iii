# Naming Conventions

| Field | Value |
|---|---|
| Document | Naming Conventions |
| Project directory | `terminal-iii` |
| Program name | TERMINAL III |
| Applies to | Every name in the project |
| Status | Draft 1 |
| Date | 2026-11-28 |

---

## 1. Principle

Every name uses precise, professional vocabulary: the word a 1972 IBM engineer would write in a specification. No slang, no casual shorthand, no cute or clever names, no terms from chat culture.

This is a universal principle, not a fixed list. The examples in §3 show the direction; they do not limit it.

If a word feels approachable or conversational, it is probably wrong: take the more formal, more specific one. The convention is kin to ASD-STE100 (Simplified Technical English) in spirit, but does not adopt it whole.

## 2. Scope

The principle applies to every name and every piece of text, without exception:

| Subject | Examples |
|---|---|
| Files and directories | `deploy_dashboards.sh`, `source/simulation/` |
| Scripts, classes, functions, variables, constants | `TransferProcess`, `compute_effective_rate()`, `breaker_state` |
| Signals and enumerations | `transfer_completed`, `ConnectionType.STAIRWELL` |
| Command-line flags and terminal commands | `--seed`, `TRANSMIT` |
| Commits and branches | `Implement breaker state model`, `building-generation` |
| Text shown to the player | Terminal output, signage, work orders, error reports |
| Documentation | Section titles, table headings, prose |

## 3. Direction

Take the term on the left, not the one on the right.

| Correct | Avoid |
|---|---|
| `deploy_dashboards.sh` | `push_dashboards.sh` |
| Transfer Funds | Move Money |
| Registration Complete | You're in! |
| Restore | Put back |
| Error / A fatal error has occurred | Oops! / Something went wrong |
| Confirm | Yes |
| Program | App |
| Annotate | Comments |

The same direction, applied to this project:

| Correct | Avoid |
|---|---|
| Initiate transfer | Start copy, kick off |
| Terminate | Kill, nuke |
| Designation | Label, tag, name tag |
| Storage terminal | Data box |
| Work order | Quest, mission, job ticket |
| Access file | Key, keycard |
| Lockdown | Lockout, trap |
| Breaker box | Fuse thing, power switch |
| Retrieval request | Ask, ping |
| `generate_building_plan()` | `make_map()`, `do_gen()` |
| `is_powered` | `has_juice`, `lit` |
| `transfer_progress_bytes` | `prog`, `amt` |

## 4. Rules

1. **Precise over approachable.** Where two words fit, use the more formal and more specific one.
2. **Literal over figurative.** Name a thing for what it is or does, never by metaphor, pun or joke.
3. **Whole words.** Abbreviate only where the abbreviation is itself standard technical usage (`id`, `rng`, `mb`, `io`). No invented contractions.
4. **No chat culture.** No exclamation marks in player-facing text, no emoji, no internet idiom, no second-person cheerfulness.
5. **Specific verbs.** `initiate`, `terminate`, `transmit`, `allocate`, `verify`, `restore`, not `do`, `handle`, `run stuff`, `fix up`.
6. **Consistency.** One term per concept throughout code, interface and documentation. Once a term is chosen (for example "storage terminal"), synonyms are not used for the same thing.

## 5. Form

The vocabulary rule governs the words; the following govern their form.

| Subject | Form | Example |
|---|---|---|
| Files and directories | `snake_case`, lower case | `building_plan.gd`, `docs/naming_conventions.md` |
| Classes (`class_name`) | `PascalCase` | `BuildingPlan` |
| Functions, variables, signals | `snake_case` | `compute_route()`, `transfer_completed` |
| Constants and enumeration values | `CONSTANT_CASE` | `MAXIMUM_LEVELS`, `ConnectionType.LIFT` |
| Branches | `kebab-case` | `breaker-state-model` |
| Commit subjects | Imperative mood, capitalised, no full stop | `Implement area footprint placement` |
| Terminal commands | Upper case single verbs, as in TERMINAL | `TRANSMIT`, `LOCATE` |
| Player-facing terminal output | Upper case system output, as in TERMINAL; never narration | `TRANSFER COMPLETE` |

GDScript forms follow the Godot style guide. Where this document and the Godot style guide differ on vocabulary, this document governs.
