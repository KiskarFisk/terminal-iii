# Design Specification

| Field | Value |
|---|---|
| Document | Design Specification |
| Project directory | `terminal-iii` |
| Program name | TERMINAL III |
| Related programs | TERMINAL (`Documents\terminal`), TERMINAL II (`Documents\terminal-ii`); separate games, related by a few elements only (§1.3) |
| Engine | Godot 4.7, GDScript, Forward+ renderer |
| Author | Kiskar Fisk |
| Target platform | Windows 11 (64-bit) |
| Status | Draft 0, outline; goal and gameplay loop not yet defined |
| Date | 2026-11-28 |

Unresolved items are listed in §7.

---

## 1. Scope

### 1.1 Summary

A single-player first-person game set inside a large building. The player walks its corridors and finds a small number of terminals, each with a different function. The terminals are operated by command line, as in TERMINAL and TERMINAL II.

### 1.2 Setting

The player is always inside the building and never sees the outside. Nothing else about the setting has been decided yet.

### 1.3 Relation to TERMINAL and TERMINAL II

TERMINAL III is a separate game, not a sequel. It shares only a few elements with its predecessors:

| Element | Shared |
|---|---|
| Terminal interaction (command line, timed processes) | Yes (§4) |
| Further shared elements | Open (§7) |
| Archipelago support | No |
| CRT presentation of the first-person view | No |

### 1.4 Decisions recorded

| Subject | Decision |
|---|---|
| Language | GDScript only |
| Perspective | First person |
| Map | Procedurally generated (or a similar method); finite, not infinite |
| Exterior | Never seen |
| Terminals | About six, each with a different function |
| Terminal interaction | In the manner of TERMINAL and TERMINAL II |
| Archipelago | Not supported |
| First-person view | No CRT effect |
| Renderer | Forward+ |
| Layout seed | The building is generated from a seed; the same seed produces the same building |
| Terminal screens | TERMINAL's display pipeline is reused, shown on in-world screens |

---

## 2. Gameplay

### 2.1 Goal

Open (§7).

### 2.2 Loop

Open (§7).

---

## 3. Building

### 3.1 Structure

A large building made of corridors. Its size is finite, and its layout is generated from a seed rather than authored by hand. The same seed always produces the same building.

### 3.2 Generation

The method is open (§7). Requirements so far:

1. The building is finite and fully connected, so every terminal can be reached.
2. Corridors make up most of the space.

---

## 4. Terminals

### 4.1 Placement

There are about six terminals in the building. How they are placed relative to the generated layout is open (§7).

### 4.2 Functions

Each terminal has its own function. The functions themselves are open (§7).

| # | Function |
|---|---|
| 1–6 | Open |

### 4.3 Interaction

Operating a terminal works as in TERMINAL and TERMINAL II: commands are typed at a prompt, and `HELP` lists the available commands. Each terminal's screen is drawn by TERMINAL's display pipeline (text buffer, font ROM character generator, phosphor persistence, beam), reused unchanged and shown on the terminal's screen in the world. The first-person view itself carries no CRT effect.

How the player switches between walking and using a terminal is open (§7).

---

## 5. Presentation

The first-person view is rendered in 3D with Forward+ and has no CRT effect. Visual style, lighting and sound are open (§7).

## 6. Program structure

```
terminal-iii/
  project.godot
  docs/
    design_specification.md   this document
```

## 7. Open items

| # | Item |
|---|---|
| 1 | Goal |
| 2 | Gameplay loop |
| 3 | Elements shared with TERMINAL and TERMINAL II, beyond terminal interaction |
| 4 | Setting: what the building is and who the player is |
| 5 | Generation method; whether the player can enter a seed |
| 6 | Size of the building |
| 7 | Function of each terminal |
| 8 | Terminal placement rules |
| 9 | Switching between walking and terminal use |
| 10 | Visual style, lighting, sound |
| 11 | Hazards or threats in the corridors, if any |
| 12 | Saving |
