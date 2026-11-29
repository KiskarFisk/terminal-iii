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

A single-player first-person game set inside a large data archive. The player walks its corridors and finds a small number of terminals, each with a different function. The terminals are operated by command line, as in TERMINAL and TERMINAL II, and are used to move data between terminals and send it out of the building.

### 1.2 Setting

The building is an operating data archive. It is not being shut down or abandoned; it holds a very large amount of data, and the player handles it.

The player is simply there. No reason is given for the player's presence: nobody sent them, and nothing explains how they arrived. The player is always inside the building and never sees the outside.

### 1.3 Relation to TERMINAL and TERMINAL II

TERMINAL III is a separate game, not a sequel. It shares only a few elements with its predecessors:

| Element | Shared |
|---|---|
| Terminal interaction (command line, timed processes) | Yes (§4) |
| File transfers and sending data out | Yes; the closest link is to TERMINAL (§2.2) |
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
| Power | Breaker box per area, switched in person; limited supply; some areas daisy-chained; power terminal shows draw and manages generation (§2.3) |
| Hazards | Power outages, lockdowns, poison gas leaks; some areas locked from the outset (§2.4) |
| Storyteller | An AI storyteller chooses when and where hazards happen (§2.5) |
| File speeds | Accurate and realistic for old, robust equipment, however long that makes things take (§2.2.2) |
| Time while program is closed | Does not pass; running transfers pause and resume on start-up |
| Archipelago | Not supported |
| First-person view | No CRT effect |
| Renderer | Forward+ |
| Layout seed | The building is generated from a seed; the same seed produces the same building |
| Areas | The building is divided into areas; each area's internal layout and the connections between areas are generated and vary per seed (§3.2) |
| Terminal screens | TERMINAL's display pipeline is reused, shown on in-world screens |

---

## 2. Gameplay

### 2.1 Goal

Open (§7).

### 2.2 Loop

The loop centres on handling data, in the manner of TERMINAL:

1. **Transfers between terminals.** The player starts file transfers between terminals, from small files to massive ones. Transfers are timed processes, as in TERMINAL. The player is free to walk away while one runs.
2. **Sending data out.** Data is transmitted out of the building.
3. **Access.** Restoring power (§2.3) gives access to more of the building, its terminals and its data.

Further details are open (§7).

#### 2.2.1 Physical lines

A minority of transfers within the building run over physical lines. Such a line follows a route through the areas between the two terminals, and every area on the route must stay powered for the whole transfer. If any area on the route loses power, the transfer breaks, as an aborted operation does in TERMINAL. The player may therefore have to keep a route powered while freeing supply elsewhere (§2.3).

How the other transfers travel, and what can interrupt them, is open (§7).

#### 2.2.2 Realistic speeds

Every rate involving files is accurate and realistic. The facility is advanced, but its systems are old and robust, and they run at the speeds such equipment really achieved. This holds even when a transfer takes an obtuse amount of time: the game is a grueling job simulator, and long waits are intended, not a balance problem to be tuned away.

Rules:

1. **Real figures.** Every link, drive and medium is given the rate of a real class of equipment of its kind (not a named product, as in TERMINAL §4.2). Figures are recorded with their source.
2. **Real overheads.** Effective throughput is lower than the nominal rate, as it really is: framing on serial lines (10 bits per byte for asynchronous lines, as in TERMINAL), protocol overhead on networks, seek and rewind time on tape, handshakes before a link carries data.
3. **Bottleneck model.** As in TERMINAL §2.2, a transfer runs at the rate of its slowest stage: source read, link, destination write.
4. **No compression of time.** Durations are never shortened for pacing. If a file takes nine hours to move over the line it is on, the transfer takes nine hours.
5. **Paused while closed.** Time does not pass while the program is closed. Running transfers are saved with their progress, paused at exit and resumed on start-up.

Which equipment the facility has, and so its rates, is open (§7). For scale, typical figures for older robust equipment:

| Equipment class | Nominal rate | Effective, approximately |
|---|---|---|
| Asynchronous serial line | 9 600 bit/s | 960 bytes/s |
| Asynchronous serial line | 115 200 bit/s | 11.5 KB/s |
| Leased digital line (T1) | 1.544 Mbit/s | 180 KB/s |
| Coaxial Ethernet | 10 Mbit/s | 0.8–1 MB/s |
| Open-reel or cartridge tape | — | 0.2–1.5 MB/s, plus seek and rewind of minutes |
| Older SCSI hard disk | — | 1–5 MB/s sustained |

At these rates, 1 GB over a 115 200 bit/s line takes about 24 hours, and over coaxial Ethernet about 20 minutes.

### 2.3 Power

The building has a power system.

| Element | Rule |
|---|---|
| Breaker boxes | Every area has one |
| Supply | Limited: there is only enough power for some of the areas at once |
| Daisy chains | Some areas are chained together: a downstream area's breaker is fed through an upstream area, so it can be powered only while the upstream area is |
| Breakers | Switched on and off in person at the area's breaker box. Turning on power to more areas is a principal means of reaching more of the building. Because supply is limited, switching areas off to free power for others is necessary at points. The player cannot lock themselves out: an area's breaker is inside that area, so the player is always beside it when switching it off and can switch it back on, and any route walked afterwards was walked without that power and can be walked back |
| Power terminal | Shows power draw and manages power generation (§4.2); it does not switch breakers |

The seed determines the chains and the supply.

An unpowered area loses:

| System | Unpowered |
|---|---|
| Lighting | Off; the area is dark (§5.1) |
| Powered doors | Stay closed but are not locked; the player can open them by hand |
| Lifts | Stop working |

### 2.4 Hazards and locks

| Hazard | Effect | Resolved by |
|---|---|---|
| Power outage | One or more areas suddenly lose power | Restoring power at each area's breaker box |
| Lockdown | An area's doors close, sealing it off; the player may be shut in or shut out | Ends when its timer expires; the timer can be shortened from the base terminal (§4.2) |
| Poison gas leak | Gas fills a specific area. Contact kills the player after a short time | The environmental terminal (§4.2) |

Apart from lockdowns, some areas are locked from the outset, closed off by doors. How a locked area is opened is open (§7).

### 2.5 Storyteller

An AI storyteller, in the manner of the AI Director of *Left 4 Dead* and the storytellers of *RimWorld*, causes the hazards of §2.4 at moments chosen to be interesting and appropriate, rather than on a fixed schedule or uniformly at random.

Principles:

1. **Pacing.** The storyteller tracks tension, which rises when hazards occur and while the player is in danger, and falls in calm periods. It starts a hazard only when tension has fallen and a cooldown has passed, giving a cycle of build-up, peak and relief.
2. **Fairness.** A hazard is never started when it cannot be survived or resolved. For example, a gas leak is never started where the player cannot reach the environmental terminal, and no two lethal hazards run at once. In particular, a power outage is never started if it would leave the player unable to reach the breaker box needed to undo it, since unpowered lifts stop (§2.3).

   Before starting a hazard, the storyteller applies it to a copy of the building's state and searches the result: from the player's position, treating stopped lifts and lockdown-sealed doors as impassable, every breaker box, terminal or exit the hazard requires must remain reachable. A hazard that fails the check is not started.
3. **Relevance.** The choice of hazard and target area depends on the player's situation: where the player is, which areas are powered, what the player is trying to reach, and which transfers are running. A long transfer in progress is a natural moment for something to go wrong.
4. **Escalation.** The pressure the storyteller applies grows as the game progresses.

Warning signs before a hazard (sounds, flickering lights), the tension model's details, and whether the storyteller's choices are seeded are open (§7).

---

## 3. Building

### 3.1 Structure

A large building made of corridors. Its size is finite, and its layout is generated from a seed rather than authored by hand. The same seed always produces the same building.

### 3.2 Areas

The building is divided into **areas**. Generation works at two levels, both driven by the seed:

| Level | Generated per seed |
|---|---|
| Building | Which areas connect to which, and where the connections are |
| Area | The area's internal layout of corridors |

Two seeds therefore differ both in each area's interior and in how the areas join up. Number of areas and what distinguishes one area from another are open (§7).

### 3.2.1 Levels

The building has more than one level (storey). Some areas must be on a different level from others, so every seed produces a building of several levels.

Levels are contiguous: every level from the lowest to the highest holds at least one area. No level is left empty.

### 3.2.2 Connections

The type of each connection between areas is chosen by the seed:

| Type | Joins areas | Frequency |
|---|---|---|
| Door or doorway | On the same level | Most common |
| Stairwell | On different levels, or on the same level (half-landing) | Less common |
| Lift | On different levels | Less common |

Areas on different levels can only be joined by a stairwell or a lift. A stairwell or lift may span many levels. The proportions of each type are open (§7).

### 3.3 Generation

#### 3.3.1 Requirements

1. The building is finite and fully connected, so every area and every terminal can be reached. From the starting state of power and locks, the player can reach every area by switching on breakers in some order: no area's breaker box lies only beyond a lift that needs that area's own power.
2. Corridors make up most of the space.
3. Generation is deterministic: the same seed produces the same areas, interiors and connections.
4. No external art or 3D assets. All geometry is generated by code and all surfaces are shaded procedurally (§5).

#### 3.3.2 Stages

| Stage | Output |
|---|---|
| 1 Building plan | Areas, their levels, and the connection graph with a type for each connection |
| 2 Footprints | Each area's cells on its level's grid; shaft columns for stairwells and lifts |
| 3 Interiors | Each area's corridors and rooms |
| 4 Geometry | Meshes and collision |

Stages 1–3 produce plain data with no scene nodes, so they can be tested headless. Stage 4 builds the scene from that data.

#### 3.3.3 Building plan

The seed chooses the number of areas and levels and assigns each area a level, leaving no level empty (§3.2.1). A spanning tree over the areas guarantees connectivity; a few extra edges add loops. Each edge receives a connection type by the rules of §3.2.2.

#### 3.3.4 Footprints

Each level is a grid of square cells (provisionally 2–3 m). An area's footprint is one or more rectangles of cells, placed without overlap. A stairwell or lift is a shaft: the same column of cells on every level it spans. Shafts are placed first and footprints are placed around them, so shafts align across levels.

#### 3.3.5 Interiors

Within its footprint, each area is carved into corridors and rooms. Connection cells (doorways, shaft entrances) are fixed first and are guaranteed reachable. The carving method may differ per area:

| Method | Character |
|---|---|
| Maze with loops | Narrow, winding corridors; a maze with extra passages opened so it is not a perfect maze |
| Rooms and corridors | Rooms placed first, then joined by corridors |
| Halls | Few long, wide corridors |

**Rooms.** A room is a block of cells reserved during carving and opened as one space.

| Shape | Construction |
|---|---|
| Rectangular | The block's cells are opened together; walls only on its boundary |
| Circular | The block is a square of cells; its geometry is generated separately as a polygonal wall (enough segments to read as round) inscribed in the square. Corridors meet it at the midpoints of the square's sides, where the wall has an opening and a short transition piece fills the gap to the corridor. The corner cells outside the circle are solid |

Further shapes (such as octagonal rooms or rooms with columns) can be added the same way: a reserved block with its own geometry and fixed entry points.

#### 3.3.6 Geometry

Each area becomes one mesh built with `SurfaceTool`: for every open cell, a floor quad, a ceiling quad, and a wall quad on each side facing a closed cell. Rooms with their own shape (circular) contribute their own geometry in place of their cells. Collision is generated from the same data. Details such as skirting, door frames, stairs and lift cars are built from boxes.

#### 3.3.7 Determinism

Each stage uses its own `RandomNumberGenerator`, seeded from the building seed; each area's stages are seeded from the building seed and the area's identifier. Godot's global random functions are not used. Changing one area's generator therefore leaves every other area unchanged for the same seed.

A headless test generates a seed twice and verifies identical output, and verifies that every area and terminal is reachable.

---

### 3.4 Wayfinding

Some areas give directions. Which areas, and to what, is chosen per seed.

| Kind | Description | Usual destinations |
|---|---|---|
| Wall signage | Signs on walls with a destination name and an arrow | Certain places, such as terminals, areas, stairwells and lifts |
| Floor strips | Coloured strips along the floor, followed around corners to a destination; one colour per destination | Mostly terminals and other areas |

Directions are always correct. They are computed from the generated data. A route is found on the cell grid (breadth-first search) from the sign or the start of the strip to the destination, across connections where needed. A sign points along the first step of that route; a strip is laid along the whole route within its area. Where two strips share a corridor they run side by side.

Signs carry text without external art: lettering is drawn with the IBM font ROM used by the terminals, and arrows use code page 437's arrow characters (18h–1Bh). Strips are flat coloured geometry on the floor; whether they glow in dark areas is open (§7).

## 4. Terminals

### 4.1 Placement

There are about six terminals in the building. How they are placed relative to the generated layout is open (§7).

### 4.2 Functions

Each terminal has its own function.

| Terminal | Function |
|---|---|
| Base | The first terminal in the game. Can shorten lockdown timers (§2.4); other functions open |
| Power | Shows power draw and manages power generation (§2.3) |
| Environmental | Deals with poison gas leaks (§2.4) |
| Remaining (about three) | Open (§7) |

### 4.3 Interaction

Operating a terminal works as in TERMINAL and TERMINAL II: commands are typed at a prompt, and `HELP` lists the available commands. Each terminal's screen is drawn by TERMINAL's display pipeline (text buffer, font ROM character generator, phosphor persistence, beam), reused unchanged and shown on the terminal's screen in the world. The first-person view itself carries no CRT effect.

How the player switches between walking and using a terminal is open (§7).

---

## 5. Presentation

The first-person view is rendered in 3D with Forward+ and has no CRT effect. The building is intended to feel barren.

No external art is used:

| Subject | Method |
|---|---|
| Surfaces | Shaders: ceiling tile grid lines, concrete noise (`NoiseTexture2D`), grime toward the floor; triplanar mapping, so no UV unwrapping |
| Lights | Fluorescent strips: an emissive box with a light; some flicker, some are dead |
| Atmosphere | Volumetric fog, SSAO and SDFGI (Forward+) |
| Terminals | The one detailed prop: built from boxes, with TERMINAL's display pipeline rendered to the screen surface |

### 5.1 Lighting

Lighting is a principal part of the presentation and varies per area. Some areas are dark.

| Condition | Description |
|---|---|
| Lit | Regular fluorescent strips |
| Failing | Strips flicker, are dead or are widely spaced; pools of light with darkness between |
| Dark | No working fixtures; the only light comes from sources within the area (§5.1.1) or carried by the player |

Ambient light is zero in the environment, so darkness is real: a surface with no light reaching it is black, and global illumination only carries light that a fixture actually emits.

#### 5.1.1 Light sources in dark areas

| Source | Notes |
|---|---|
| Terminal screens | The phosphor glow lights the space around a terminal, in its phosphor's colour |
| Emergency fixtures | Dim, sparse lights, such as exit signs |
| Light through connections | Light from a lit neighbouring area through a doorway |

Whether the player carries a light, and whether darkness has any effect beyond visibility, are open (§7).

### 5.2 Area character

Areas are told apart by parameters, not assets: cell size, ceiling height, corridor width, wall colour, light colour and spacing, carving method and ambient sound.

Remaining visual style and sound are open (§7).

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
| 4 | Setting: what the archive's data is; where data sent out goes |
| 5 | Whether the player can enter a seed; cell size; room size limits |
| 6 | Size of the building; number of areas |
| 7 | Function of each terminal |
| 8 | Terminal placement rules |
| 9 | Switching between walking and terminal use |
| 10 | Visual style, lighting, sound |
| 11 | Hazards: lockdown durations; how a locked area is opened; how gas is dealt with at the environmental terminal; time to death in gas; further hazards |
| 12 | Saving |
| 13 | Areas: what distinguishes them; which areas must be on a different level |
| 14 | Connections: proportions of each type; number of levels |
| 15 | Lighting: whether the player carries a light; effects of darkness beyond visibility; proportion of dark areas |
| 16 | Wayfinding: how many areas have signs or strips; whether strips glow in dark areas; destination names |
| 17 | Power: supply size; what managing generation involves at the power terminal |
| 18 | Storyteller: tension model; warning signs; whether its choices are seeded |
| 19 | Transfers: how non-physical transfers travel and what interrupts them; whether a broken transfer loses all progress |
| 20 | Equipment: the facility's links, drives and media, and hence its rates; the era they belong to; file sizes |
