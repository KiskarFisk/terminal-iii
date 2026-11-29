# Area Design

| Field | Value |
|---|---|
| Document | Area Design |
| Project directory | `terminal-iii` |
| Program name | TERMINAL III |
| Purpose | Working record of questions about the building's areas, and the answers given. Settled answers are carried into the design specification |
| Status | In discussion |
| Date | 2026-11-29 |

---

## 1. Questions and answers

### 1.1 Kinds of area

**Question.** What kinds of area are there, and does each have a reason to exist in the archive?

**Answer.** Every kind of area has a reason for being in the building. All of the following are adopted:

| Kind | Reason |
|---|---|
| Office corridors | Administration and operation of the archive |
| Storage halls | Hold the archive's data on banks of numbered storage terminals |
| Service tunnels | Carry services (power, lines, ventilation) between parts of the building, and give maintenance access |
| Plant rooms | House the power supply and its distribution |
| Control room | Where the building is operated from; a natural home for the base terminal and the first area |
| Cable vaults and distribution frames | Where the building's physical lines (design specification §2.2.2) are terminated and cross-connected between areas |
| Tape and media vaults | Long-term storage on removable media, slower than storage terminals; climate-controlled and secured |
| Climate plant | Keeps storage halls and media vaults at a stable temperature and humidity, as real archives require; the natural home of the environmental terminal |
| Fire suppression plant | Gas cylinders and valves of an inert-gas suppression system. Such systems flood a sealed space with gas that is lethal to breathe, which gives the poison gas hazard (design specification §2.4) an in-world cause |
| Battery and switchgear rooms | Standby power and the switching between supplies; part of the power system, and a source of daisy-chained circuits |
| Transmission room | The line equipment that sends data out of the building |
| Index and catalogue room | Holds the archive's index, which the base terminal consults to locate data |
| Media handling rooms | Clean rooms where drives and media are inspected and duplicated; a place to find portable drives |
| Maintenance workshops and spares stores | Repair of equipment; spare drives, cables and parts |
| Stair cores and lift lobbies | Vertical circulation between levels; the areas that stairwells and lifts open into |
| Staff facilities | Rest rooms and a canteen, long unused; the only hint that people once worked here |

### 1.2 How areas differ

**Question.** Do areas differ only in layout, or also in size, ceiling height, materials, light colour, ambient sound and starting darkness?

**Answer.** They differ fairly substantially: size, layout, ceiling height, materials, colour and sound.

### 1.3 Fixed and variable kinds

**Question.** Which kinds are always present, and which vary by seed?

**Answer.** Each run has a required number of each kind, plus additional slots filled per seed.

Open: the required count of each kind; the number of additional slots and which kinds may fill them.

### 1.4 Size of the building

**Question.** How large is the building, and how many levels does it have?

**Answer.** Huge. Travelling from one end to the other should take a long time. No figures are set; it is to be considerably larger than a building of 60–80 areas on six levels.

Consequence: the building is streamed. The whole plan is generated as data at the start; each area's geometry is built as the player approaches and freed when far away (design specification §3.3.2).

Open: number of areas and levels; target time to cross the building.

### 1.5 Size of an area

**Question.** Is the first area's size (about 50 m across) typical?

**Answer.** It is typical for a small area. Some kinds are far larger: storage halls are huge by comparison.

Open: size range for each kind.

### 1.6 Contents of an area

**Question.** Besides terminals and breaker boxes, what fills an area: furniture, shelving, machinery, cable runs?

**Answer.** Cable runs in some areas. Most areas are sterile.

Open: which kinds have cable runs; whether any kind has other fittings (machinery in plant rooms, racks in storage halls).

## 2. Storage halls

### 2.1 Hall

A storage hall is a long room lined on both sides with storage terminals, with a wide aisle down the middle leaving plenty of room to walk.

| Property | Value |
|---|---|
| Terminals | 20 on each side, 40 in all, with good space between them |
| Uniformity | Most halls are completely identical. One or two terminals may be missing, and these gaps are the halls' only landmarks |
| Indicative dimensions | About 3 m per terminal gives a hall about 60–70 m long; a terminal and its standing space take about 2 m on each side, and a 4–6 m aisle gives a hall about 9–10 m wide. Not fixed |

### 2.2 Storage set

Halls are grouped into a **storage set**, which is one area in the building plan. Within a set, halls are joined very simply by corridors on a grid:

```
   [hall]     [hall]     [hall]
     │          │          │
   ──┼──────────┼──────────┼──    four-way junctions, joined by side corridors
     │          │          │
   [hall]     [hall]     [hall]
     │          │          │
   ──┼──────────┼──────────┼──
     │          │          │
   [hall]     [hall]     [hall]
```

Each end of a hall opens into a four-way junction. Straight ahead lies the next hall in the column; to either side a corridor runs for a short distance to the next junction, which opens onto two more halls.

| Property | Value |
|---|---|
| Halls per set | Varies by seed; about nine |
| Connection to the building | Through the outer side corridors at the edge of the set |
| Side corridors | Just long enough to give the next hall room |

The regularity is deliberate: the player is lost not because the geometry is complicated but because every hall looks the same, so remembering which terminal holds what is the challenge. For the same reason, the base terminal's location hints matter more here; exact designations (hall and terminal number) suit this layout (design specification §4.2).

### 2.2.1 Designations and signage

| Subject | Marking |
|---|---|
| Hall | Signage in the hall gives its number |
| Junction | Wall signs at each junction show, for each hall it opens onto, which terminals that hall holds (a range of terminal numbers) |
| Terminal | Its number is written on the terminal itself. Numbers run on across the halls of a set (hall 1 holds terminals 1–40, hall 2 holds 41–80, and so on), so each hall holds one range |

Together these let the player navigate by number: read the junction sign to find the hall holding a terminal, then walk the hall to the number.

### 2.3 Sightlines and fog

Hall, junction and hall lie in a straight line, so a column of halls is one long sightline. It is cut off by fog rather than by doors or offsets:

- Storage sets have denser fog than other areas, set by a fog volume, so the view ends at roughly 80–100 m (a density of about 0.04, against 0.012 elsewhere).
- With no ambient light, fog shows only where a fixture lights it: a lit column fades into haze, an unlit one into black.
- Fixture lights in storage sets fade out at about the fog distance, not at the general 22 m, so the far end of a hall does not go dark before the fog closes it.
- Halls beyond the fog distance are invisible and need not be built, which bounds what streaming loads at once.

### 2.4 Technical consequences

| Subject | Consequence |
|---|---|
| Terminal screens | A set holds several hundred terminals; one display pipeline each (about 5 MB of video memory) is too much. Storage terminals share a small pool of live pipelines, assigned to the terminals nearest the player; the others show a cheaper screen until approached |
| Streaming unit | The hall, not the whole set |

## 3. Office corridors

### 3.1 Purpose

The administration of the archive: scheduling, records administration, correspondence. People worked here, so it is the most human-scaled kind of area. It is also where files turn up in places the player would not expect: left on an office terminal rather than in storage.

### 3.2 Layouts

All four are used; the seed chooses one per area. Each is a carving method.

| Layout | Description |
|---|---|
| Double-loaded corridor | A central corridor with small offices on both sides behind numbered doors. Long rows of identical doors repeat the storage halls on a smaller scale |
| Ring around a core | A corridor loops around a central block of stairs, lifts and toilets, with offices on the outer side, as real office floors are built. It contains a stair core |
| Comb | One main corridor with dead-end branch corridors, each lined with offices |
| Open-plan floor | A large room divided by partitions about 1.2 m high: the player sees over them but cannot pass through. The one layout with long views at head height |

### 3.3 Character

| Subject | Treatment |
|---|---|
| Ceiling | Lower than elsewhere, about 2.4 m |
| Floor | Carpet tiles (a further pattern in the surface shader) |
| Walls and doors | Walls in a dull institutional paint; doors in a contrasting colour |
| Light | Warmer fluorescent light, evenly spaced |
| Sound | The hiss of ventilation and the faint buzz of the fittings |

### 3.4 Contents

Sterile. Offices are mostly empty: perhaps a desk, and in some a terminal. Some office terminals are application terminals, so a processing step may send the player to a particular office. Office doors are ordinary doors opened by hand.

### 3.5 Signage

| Subject | Marking |
|---|---|
| Office | A room number on its door |
| Entrance | A directory board listing the offices by function, for example `RECORDS ADMINISTRATION 3-01 TO 3-12` |

## 4. Plant room

### 4.1 Purpose

Generation and distribution of the building's power. The plant room is the physical side of what the power terminal reports, and the power terminal is in it.

There is exactly one plant room in every building.

### 4.2 Generation

Generation is physical. The plant holds several generator units, of which only some are running at the start. Starting a further unit from the power terminal raises the supply, so that more areas can be powered (design specification §2.3).

| Subject | Rule |
|---|---|
| Start-up | Realistic: a unit takes minutes to start, run up and synchronise before it can take load |
| Visibility | Each unit has status lamps, and a running unit drones; the state of the plant can be seen and heard before reaching the terminal, and heard from neighbouring areas |
| Trips | A unit tripping off line is the in-world cause of the storyteller's power outages (design specification §2.5) |
| Source | Unstated. Fuel or any other input is not tracked |
| Station supply | The plant room itself is always powered. The separate supply that makes this so is not shown |

### 4.3 Layout

One layout only, made of three parts:

| Part | Description |
|---|---|
| Generator hall | A very tall room (6–8 m, the tallest space in the building) with the units in a row on plinths |
| Switchgear room | A long room lined on both sides with distribution cabinets, one per circuit, each labelled with the areas it feeds |
| Control room | A small room holding the power terminal |

### 4.4 Character

| Subject | Treatment |
|---|---|
| Floor | Grey painted concrete with yellow walkway and hazard lines |
| Light | High-bay lamps hanging from the ceiling, in the cold blue-green of mercury-vapour lamps, distinct from the fluorescent light elsewhere |
| Overhead | Cable trays and pipework: the principal place for cable runs |
| Sound | The generators' drone, rising with load, and silence when they are stopped |

### 4.5 Contents

The exception to the building's sterility: the machinery is the point. Generator units, tanks and pipes built from boxes and cylinders; control cabinets; warning signage on the equipment.

## 5. Control room

### 5.1 Purpose

The building is operated from here. The game starts in the control room, and it holds the base terminal. There is exactly one control room in every building.

### 5.2 Layout

A compact, structured suite rather than a maze. It replaces the maze of the present first area, which suits a generic small area better.

| Part | Description |
|---|---|
| Control room | One room with an arc of console desks facing a wall. The base terminal stands at the centre of the arc; the other consoles are dead terminals, so the base terminal is the only one that works |
| Equipment room | Behind the control room, lined with racks of the control system's equipment |
| Shift office | A small office beside the control room, with a desk |
| Corridor ring | A short corridor around the suite; the area's exits lead off it to the rest of the building |

### 5.3 Character

| Subject | Treatment |
|---|---|
| Light | Dimmer than elsewhere, as real control rooms are kept so that screens can be read: light falls on the consoles, and the edges of the room are dark |
| Floor | Raised access floor: 600 mm tiles with visible seams (a further pattern in the surface shader) |
| Sound | The hum of equipment fans, and now and then the click of a relay from the equipment room |
| Clock | A wall clock showing time passing |

### 5.4 Contents

Console desks, the dead terminals, the clock and the equipment racks. Otherwise bare. There is no mimic board or other overview of the building's state.

## 6. Stair cores and lift lobbies

### 6.1 Purpose

Vertical circulation. Stairs and lifts are grouped into **cores**: vertical towers passing through the levels they serve. Each core is its own area, spanning those levels, with its own breaker box. On each level it serves, a small lobby opens onto that level's areas.

### 6.2 Kinds of core

| Kind | Description |
|---|---|
| Stair core | Stairs only. The most common kind; needs no power |
| Lift core | One or two lifts, with a small lobby on each level served |
| Combined core | Stairs and lifts together, as in most real buildings; the main routes |
| Goods lift | A large, slow lift with a plain steel car, serving the plant and storage levels |

A lift need not stop at every level it passes: some serve only certain levels.

### 6.3 Stairs

| Subject | Treatment |
|---|---|
| Dimensions | Real stair dimensions: risers of about 17 cm, goings of about 28 cm; two flights per storey with a half landing between them |
| Signage | A large stencilled level number on the wall of each landing; each core has a designation (for example `CORE B`) |
| Character | Bare concrete, painted steel handrails, push-bar doors; reverberant, so footsteps echo |

### 6.4 Lifts

| Subject | Treatment |
|---|---|
| Speed | Realistic for old lifts: about 1–1.5 m/s, plus the door cycle at each stop |
| Controls | Diegetic: a call button in each lobby, floor buttons in the car (operated with E), and a lamp above each lobby door showing the car's position |
| Power | From the core's own breaker box. Without power the lift stops and its doors stay shut: unlike other doors, shaft doors cannot be opened by hand. The stairs are always the alternative |
| Character | Lobbies a little better finished than the stairwells; a plain steel car with an indicator panel |

### 6.5 Storey height

Every level has the same floor-to-floor height, so that stairs and lifts line up across the building: about 4.5 m. This leaves space above lower ceilings for ducts and cable runs, as in real buildings. An area taller than one storey (such as the plant room's generator hall) spans two levels: its footprint is reserved on both, and the upper level has no area there.

## 7. Service tunnels

### 7.1 Purpose

They carry services between parts of the building (power feeds, the physical data lines, ventilation and pipes) and give maintenance access to them. They were built for services first and people second.

### 7.2 Role in the building plan

Service tunnels form a **second network** alongside the public routes. They link areas that are far apart by corridor, so they are short cuts for a player who knows them, but they are cramped, often dark and not signed for the public. The public routes remain the signed, lit and safer way.

### 7.3 Physical lines

The building's physical data lines (design specification §2.2.2) run along the tunnel walls in cable trays. A physical-line transfer follows cables the player can see, and a tunnel that loses power breaks any transfer whose route passes through it. Tunnels are the principal home of cable runs.

### 7.4 Power

A tunnel is an area like any other: it has its own breaker box.

### 7.5 Layout

| Feature | Description |
|---|---|
| Section | Long and narrow, about 1.5–2 m wide |
| Plan | Straight runs with right-angle turns; occasional junctions where branches leave |
| Height changes | Short ladders or ramps where the tunnel changes height, within one level |
| Dead ends | Real ones: a tunnel ends at a valve, a sealed hatch or a riser going up |

### 7.6 Character

| Subject | Treatment |
|---|---|
| Height | Low, about 2.2 m, lowered further by pipes and trays overhead |
| Surfaces | Bare concrete walls and floor; chainage (distance along the tunnel) painted on the walls |
| Light | Sparse caged bulkhead lamps on the walls rather than ceiling fluorescents: pools of light with dark stretches between |
| Sound | Ventilation flow, the occasional tick of pipes; close, dead acoustics |

### 7.7 Signage and doors

| Subject | Treatment |
|---|---|
| Designation | Each tunnel has one, for example `ST-4` |
| Chainage | Distance markers painted on the walls |
| Junctions | Small plates naming the areas each branch reaches, in terse engineering style |
| Floor strips | None; they belong to the public routes |
| Doors | A heavy door at each end where the tunnel meets an area, opened by hand. Some tunnels are locked, and can be opened with an access file |

## 8. Open questions

| # | Question |
|---|---|
| 1 | Required count of each kind; number of additional slots (§1.3). Fixed so far: one plant room (§4), one control room (§5) |
| 2 | Number of areas and levels; target time to cross the building (§1.4) |
| 3 | Size range for each kind (§1.5) |
| 4 | Fittings for each kind (§1.6) |
| 5 | Whether some kinds start without power, or dark |
| 6 | Which carving method each kind uses |
| 7 | Storage halls: exact spacing and dimensions (§2) |
| 8 | Storage halls: what a terminal far from the player shows on its screen (§2.4) |
