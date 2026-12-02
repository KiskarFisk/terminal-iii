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

As built so far: three storeys of 50–60 areas, three storage sets among them, over a plant level two storeys below ground (§4.1); a step toward the full size, which is still open.

Open: number of areas and levels at full size; target time to cross the building.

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
| Dimensions | 62.5 × 10 m (50 × 8 cells), ceiling 3 m. Terminals at 3 m centres, 2.75 m clear at each end; a terminal and its standing space take 2.5 m on each side, leaving a 5 m aisle. The aisle (5 m) opens into the junction at each end |
| Junctions and gaps | Junctions 5 m wide (4 cells), running across the whole set; 2.5 m of wall between columns of halls and outside the outer columns |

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
| Halls per set | Varies by seed: three or four columns, two or three rows (6 to 12 halls) |
| Connection to the building | Through the ends of the junctions at the edge of the set; on the long walls a doorway opens only there |
| Side corridors | Just long enough to give the next hall room |
| Power | Each hall is a circuit of its own, with its own breaker box on the wall beside the aisle at its first end, across the aisle from its HALL sign; it is fed through the set's own circuit, which keeps the junctions and corridors and has its box beside the set's first doorway. The halls share 85 % of the set's load equally (about 80–170 kW each), the junctions the rest. A hall's lights, dim screens and storage terminals work only while its circuit is live, so a set too large for the supply is powered one hall at a time. CIRCUITS names a hall `STORAGE SET A1 HALL 3` |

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
| Terminal screens | A set holds several hundred terminals; one display pipeline each (about 5 MB of video memory) is too much. Storage terminals share a small pool of live pipelines, assigned to the terminals nearest the player; the others show a dim phosphor glow until approached. As built: a pool of six working terminals is moved onto the storage terminals nearest the player, each starting afresh as the terminal it stands at, its instanced dim screen hidden meanwhile; the terminal in use is never moved, and pressing E at any storage terminal brings a pool terminal to it at once |
| Terminal models | Instanced hall by hall (one mesh per part of the casing for each hall), so several hundred cost a few dozen draw calls |
| Streaming unit | The hall, not the whole set. Built so far: the whole set at once, which the instancing keeps cheap; streaming by hall is to follow if building a set causes a hitch |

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

As built: three of the four, chosen by the seed in equal shares. Double-loaded: a corridor two cells wide down the long axis, offices three cells square on both sides. Comb: a main corridor two cells wide along one long wall, and dead-end branches two cells wide across the area, each lined on both sides with offices three cells square. Open-plan: one room of desk bays three cells square, in pods of two rows back to back, between aisles two cells wide along the area, along the long walls and across both ends; partitions 1.2 m high, a desk in every bay. The two application terminals stand in an office or bay against its back wall. The ring around a core waits on the plan placing a stair core inside an office area.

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

Plant rooms stand on their own on the plant level below ground: the generator hall's floor is two storeys down (level −2), its height filling both basement storeys. Nothing else is on the plant level but the ways down: each plant room has a stair core beside it, rising from the plant level to the ground floor, its lobby on the plant level opening into the hall (the core passes the storey between without a lobby). Plant rooms are not joined to each other underground; each is reached from above through its own core, or by its goods lift (§6.4), which opens into the hall.

Each plant room serves at most three battery and switchgear rooms (§14), and only those: the plant rooms are separate supplies. A building has as many plant rooms as its battery rooms and load need: one for every three battery rooms, and more if the load needs it, so that every plant room can carry the whole load of the districts it serves with all its units on line. The first plant room is beneath the area around the control room, reached by a core from beside it; it serves the district of the control room.

### 4.2 Generation

Generation is physical. The plant holds several generator units, of which only some are running at the start. Starting a further unit from the power terminal raises the supply, so that more areas can be powered (design specification §2.3).

| Subject | Rule |
|---|---|
| Start-up | Realistic: a unit takes minutes to start, run up and synchronise before it can take load |
| Visibility | Each unit has status lamps, and a running unit drones; the state of the plant can be seen and heard before reaching the terminal, and heard from neighbouring areas |
| Trips | A unit tripping off line is the in-world cause of the storyteller's power outages (design specification §2.5) |
| Source | Unstated. Fuel or any other input is not tracked |
| Station supply | The plant room itself is always powered. The separate supply that makes this so is not shown. The plant room therefore has no breaker box |
| Units | Six in every plant room, each rated 500 kW: 3 MW a plant room. Numbered through the building (the second plant room's are units 7 to 12). In the first plant room two are running at the start; every other plant room starts with all six stopped |
| Power terminal | A working terminal in each plant room, reporting and starting that plant room's units and the circuits it serves (design specification §2.3) |

### 4.3 Layout

One layout only, made of three parts:

| Part | Description |
|---|---|
| Generator hall | A very tall room (6–8 m, the tallest space in the building) with the units in a row on plinths |
| Switchgear room | A long room lined on both sides with distribution cabinets, one per circuit, each labelled with the areas it feeds |
| Control room | A small room holding the power terminal |

As built: the switchgear room and control room form a band 7.5 m deep along one long side, under a slab at 3 m; each opens into the hall, and they open into each other. The hall rises to 8 m. The units stand across the hall in a row, their control cabinets facing a 3.5 m walkway along the band. Each cabinet has three lamps: green while the unit is on line, amber while it is starting, red while it is stopped. Until circuits are designed, each other area of the building has a circuit of its own; where there are more areas than cabinets, a cabinet feeds several, and cabinets left over are marked SPARE.

### 4.4 Character

| Subject | Treatment |
|---|---|
| Floor | Grey painted concrete with yellow walkway and hazard lines |
| Light | High-bay lamps hanging from the ceiling, in the cold blue-green of mercury-vapour lamps, distinct from the fluorescent light elsewhere |
| Overhead | Cable trays and pipework: the principal place for cable runs |
| Sound | The generators' drone, rising with load, and silence when they are stopped. Built so far: one fixed drone per running unit, synthesised (shaft, mains hum and harmonics, rumble), audible to about 70 m; rising with load comes with power chains |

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

Vertical circulation. Stairs and lifts are grouped into **cores**: vertical towers passing through the levels they serve. Each core is its own area, spanning those levels, with its own breaker box. On each level it serves, a small lobby opens onto that level's areas. No two cores stand next to each other, not even corner to corner, on any level they share.

### 6.2 Kinds of core

| Kind | Description |
|---|---|
| Stair core | Stairs only. The most common kind; needs no power |
| Lift core | One or two lifts, with a small lobby on each level served |
| Combined core | Stairs and lifts together, as in most real buildings; the main routes |
| Goods lift | A large, slow lift with a plain steel car and hand-worked lattice gates; one beside each plant room |

A lift need not stop at every level it passes: some serve only certain levels.

### 6.3 Stairs

| Subject | Treatment |
|---|---|
| Dimensions | Real stair dimensions: risers of about 17 cm, goings of about 28 cm; two flights per storey with a half landing between them |
| Signage | A large stencilled level number on the wall of each landing; each core has a designation (for example `CORE B2`) |
| Character | Bare concrete, painted steel handrails, push-bar doors; reverberant, so footsteps echo |

### 6.4 Lifts

| Subject | Treatment |
|---|---|
| Speed | Realistic for old lifts: about 1–1.5 m/s, plus the door cycle at each stop |
| Controls | Diegetic: a call button in each lobby, floor buttons in the car (operated with E), and a lamp above each lobby door showing the car's position |
| Power | From the core's own breaker box. Without power the lift stops and its doors stay shut: unlike other doors, shaft doors cannot be opened by hand. The stairs are always the alternative |
| Character | Lobbies a little better finished than the stairwells; a plain steel car with an indicator panel |
As built: about half the stair cores spanning two or more levels hold lifts beside the stair, one or (less often) a pair: each a shaft of 2 × 2 cells (2.5 m square) with its back against a wall of the core and its doors facing the lobby, placed the same way on every level, clear of the stair, its approach and the doorways. There are no lift-only cores, so the stairs are always the alternative. A lift stops at its core's lowest and highest levels and at each level between at a chance of 70 %, but only where the core has a doorway, so never at the storey a plant room's core passes without a lobby; at a level it does not serve, its shaft front is a blank wall and the car has no button for it. The player rides the car itself, at 1.25 m/s; the doors take 2 s to open or close and stay open 5 s, and reopen rather than close on the player. Each landing has a call button beside the doors and above them a row of amber numerals, one per stop, the car's level lit; the car has a button per stop on its side wall. Calls are answered in the order made, not collected by direction. Without power the lift stops where it is, its lamps and car light out.

As built, goods lifts: one beside each plant room, its own area of 10 × 10 cells: a shaft of 4 × 4 cells (5 m square) in the middle and a lobby two cells wide round it, with no breaker box. It rises from the plant level, opening into the plant hall, through every level its footprint is free on, with a landing on each where it meets an area (always the ground floor), and stops at those landings only; it passes the storey between the plant level and the ground floor without one. Like a core, it never stands next to another core or goods lift, its own plant room's core included. The landing opening, 3 m wide and 2.5 m high, is on the same side of the shaft on every level, under a sign with the level and the lift's designation (`GOODS LIFT A1`). The car is plain steel, 4.6 m square inside, and rides at 0.5 m/s. The car and each landing have a collapsible lattice gate, worked by hand with E: the two at a landing open and shut together, taking 2.5 s, and only while the car stands there; they are not drawn shut across the player. The car will not move with its gates open, and on arriving it waits with them shut until someone opens them. Calls (a button beside each landing, a button per stop in the car) are answered in the order made, so a gate left open elsewhere keeps the car from coming. It is for transport only, so far. It runs straight from its plant room's supply, not through a district: while any unit of that plant room is on line, whatever the breakers; with every unit stopped it does not answer calls, though the gates can still be worked by hand.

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
| Designation | Each tunnel has one, for example `ST-A4` |
| Chainage | Distance markers painted on the walls |
| Junctions | Small plates naming the areas each branch reaches, in terse engineering style |
| Floor strips | None; they belong to the public routes |
| Doors | A heavy door at each end where the tunnel meets an area, opened by hand. Some tunnels are locked, and can be opened with an access file |

## 8. Fire suppression plant

### 8.1 Purpose

Water would destroy the archive's data, so fires are fought with a gaseous total-flooding system: a protected area is filled with gas until the fire goes out. The gas is **carbon dioxide**, which at extinguishing concentrations kills within minutes. This is the in-world cause of the poison gas hazard (design specification §2.4): a leak is a valve fault or an unwanted discharge, delivered through the pipe network into a protected area.

There are several fire suppression plants, each serving a district of the building.

### 8.2 Warning before discharge

As on real CO₂ systems, a discharge is preceded by a pre-discharge alarm in the protected area: a sounder, flashing beacons and a signed delay of about 30 seconds before the gas is released. This is the storyteller's warning for a gas hazard (design specification §2.5).

### 8.3 Layout

| Part | Description |
|---|---|
| Cylinder room | Rows of tall red cylinders in racks, with a manifold pipe overhead |
| Selector valve wall | One valve per protected zone, each labelled with the area it serves; reading the labels tells the player which areas the plant can flood |
| Zone panel | A lamp per zone showing its state (armed, released). Indication only, not a terminal |
| Pipework | Distribution pipes leaving through the walls toward the zones |

As built: one room, 3.5 m high. The selector valves stand along one long wall, fed from a header pipe at 2.8 m; each valve's distribution pipe rises and leaves through the wall, and its label (zone number, areas and levels) is on the wall below it. The cylinders stand in banks of ten across and two deep, on a plinth with a strap, in rows across the rest of the floor; each row's manifold rises at its end and joins the header. The zone panel is on a short wall, and a yellow WARNING / CARBON DIOXIDE board beside each doorway.

| Subject | Rule |
|---|---|
| Districts | Until districts are defined, each plant protects the areas nearer to it than to any other plant (a storey counting as four cells) |
| Protected areas | Every area except stair cores, service tunnels and the fire suppression plants themselves |
| Zones | One per protected area; where there are more zones than room for valves along the wall, a valve serves several |
| State at the start | Every zone armed; none released |

### 8.4 Character

| Subject | Treatment |
|---|---|
| Colour | Red cylinders against grey walls; yellow and black warning signage |
| Light | Cold, bright |
| Sound | A faint hiss |

## 9. Climate plant

### 9.1 Purpose

The archive needs stable temperature. The climate plant holds its sector's air handling, and the extract system that purges gas from an area. It is the home of the environmental terminal. There is one climate plant in every sector (design specification §3.2.3), serving that sector alone.

### 9.1.1 Climate control

Decided and built 2026-12-01.

| Subject | Decision |
|---|---|
| What it does | The air handling units feed conditioned air through ducts to the areas of the sector, holding them at about 20 °C. A unit runs only while the climate plant has power; the plant is a load on the sector's plant room like any other area |
| Zones | Each air handling unit serves a zone: a share of the sector's areas, those nearest it by duct run. A unit can be started or stopped on its own at the environmental terminal, so the player chooses which zones to cool, and pays for each in load |
| Chillers | The units need chilled water. A chiller restarted takes some minutes to come back to temperature, as a generating set takes its run-up (shorter) |
| Heat | An uncooled area warms at a rate set by the heat of its own equipment: the load it draws while powered. Machine rooms heat fast (a powered storage set from 20 °C to its trip point in about a quarter of an hour), corridors and offices barely. An unpowered area makes no heat and cools back toward the building's own temperature. A cooled area is brought back down |
| Equipment | About 30 °C: a hot terminal shows `THERMAL WARNING`. About 35 °C: equipment trips on its thermal protection; storage terminals shut down, and transfers to or from them break and restart later, as at a power loss. Tripped equipment comes back once the area has cooled |
| The player | Never harmed by heat. The one effect: a faint heat shimmer over the view in a hot area, strongest near the equipment making the heat |
| Means | Power the climate plant (its breaker, or the chain feeding it); start units and chillers at the environmental terminal; shed heat by switching hot areas off. The choice it makes: keep the work running, or keep the equipment safe |
| Shown | The environmental terminal lists every area's temperature and each unit's state; every breaker box carries a small dial thermometer for its area; the fans fall silent when a unit stops |
| Faults | An air handling unit may also trip by itself, as a climate fault caused by the storyteller (design specification §2.4–2.5), its fans winding down for 5 seconds as the warning. AIR shows it TRIPPED; AIR START restarts it |
| At the start | The first sector's climate plant is running, part of the first plant room's starting load. The second sector is dark, so it makes no heat until the player powers it |
| Humidity | Not modelled |

As built: a zone is a run of the sector's areas by their bearing from the climate plant, one run to each air handling unit (cores, tunnels, gates and the plant level are not cooled and stay at 20 °C). An uncooled area warms by 0.1667 °C a second for each kW per m² it draws, loses 0.03 % of its difference from 20 °C a second, and a cooled one is brought back at 2 °C a minute; a tripped area keeps a tenth of its heat (its lighting), so it cools and comes back by itself, and heats again if still uncooled. A powered storage set trips in about 17 minutes, the control room in about 4. Each unit started adds an equal share of the climate plant's load; with none, it draws a tenth. The chillers take 5 minutes to come back. At the environmental terminal: `AIR` lists the units (with `AIR 2`, unit 2's zone; `AIR START 2`, `AIR STOP 2`), `CHILLERS` reports them (`CHILLERS START`), `TEMPERATURES` lists every area of the sector. A tripped terminal answers `TERMINAL S0403 SHUT DOWN: OVERHEATED.`; a tripped transmission room takes down the network it serves. The dial is at the foot of each breaker box, its red mark at 35 °C. The first sector's control room and climate plant are both fed straight from their battery rooms and live from the start. The shimmer begins at 28 °C and is strongest at 43 °C, stronger toward the foot of the view.

### 9.2 The environmental terminal and purging

| Function | Description |
|---|---|
| Gas detection | Shows the CO₂ concentration reported by the detectors in each area |
| Air handling | Controls the sector's air handling: each unit's zone, started and stopped (§9.1.1), and every area's temperature |
| Purge | Starts the purge of a chosen area. **Purging is the only way to deal with gas**: there is no lock-off at the fire suppression plant |

A purge is physical:

| Rule | Description |
|---|---|
| Duration | Real minutes, depending on the area's volume |
| Power | Needs power at the climate plant and in the area purged: an unpowered area's dampers stay shut. A gas leak can therefore become a power task: restore the area's breaker, then purge |

As built: a discharge floods its area over 20 seconds. The extract draws 25 m³ a second from an area taken as 3.5 m high, so a full discharge takes the area's volume divided by 25 seconds to clear, never under 2 minutes (a large storage set about 5). A purge without power is held, and runs on when power returns. At the environmental terminal, `GAS` lists every protected area of the sector with its detectors' reading (0.04 percent in normal air, 34 percent at a full discharge) and its state (NORMAL, DISCHARGE, DANGER, PURGING with the time left, PURGE HELD); `PURGE AREA` starts a purge. In the gassed area, from the pre-discharge warning until the discharge is over, a red beacon turns at the ceiling and the sounder pulses; the beacon turns as long as gas remains, and a cold white haze hangs in the area, thinning as it is purged.

### 9.3 Layout

| Part | Description |
|---|---|
| Plant hall | Air handling units the size of shipping containers, ducts rising into the ceiling, chillers and pumps |
| Control booth | A small room holding the environmental terminal |

As built: one hall, 4.2 m high, with the booth (6.25 × 3.75 m) walled off in one corner and opening into it. Two to four air handling units (12.2 × 2.44 × 2.59 m, on plinths, access panels down their sides) lie along the long axis at the far end, each with a duct rising into a main duct across the hall; a painted walkway runs along their ends. Up to three chillers, each with its pump on a skid and chilled-water pipes rising to the ceiling, stand beside the booth. The environmental terminal starts up naming its commands. The fans drone while the climate plant has power and fall silent when its breaker is off.

### 9.4 Character

| Subject | Treatment |
|---|---|
| Sound | A constant drone of fans |
| Overhead | Ductwork |
| Floor | Painted walkways, as in the plant room |

## 10. Transmission room

### 10.1 Purpose

Data leaves the building through a transmission room and nowhere else. The player brings data here, over a link or on a drive, and sends it out from the room's **transmission terminal**. Every transmission in the loop (design specification §2.2) therefore ends with a journey to one of these rooms.

There are two transmission rooms in every building.

### 10.2 Outgoing lines

Each room terminates several outgoing lines of different classes and realistic rates (design specification §2.2.4): a few slow asynchronous serial lines through modems (9 600 bit/s), and one faster leased digital line (about 180 KB/s). Each line has a lamp on a line status panel showing idle, busy or fault; a line in fault cannot be used. Choosing the line for a large transmission is a decision: on a slow line it takes hours.

### 10.3 Layout

| Part | Description |
|---|---|
| Equipment room | Rows of racks holding the line equipment and modems, with blinking status lamps |
| Cable entry | The outside lines come up through a duct in the floor: the only physical sign of a world beyond the building |
| Operator desk | The transmission terminal, with the line status panel above it |

As built: one room, 3 m high. The operator desk with the transmission terminal stands at the end with no doorway before it, under the line status panel (a lamp each for idle, busy and fault on four modem lines and one leased line, all idle). Rows of racks carry blinking status lamps. At the far end the cable entry is a floor duct with the cables rising to a tray, marked INCOMING LINES. Until transmissions exist, the terminal starts up listing the lines, all idle.

## 11. Index and catalogue room

### 11.1 Purpose

Holds the archive's index, which the base terminal consults to locate data (design specification §4.2). The location hints are physical: the index runs on drive cabinets in this room, and while the room is unpowered the base terminal cannot look anything up (`INDEX UNAVAILABLE`).

There is one index room in every building, placed not far from the control room.

### 11.2 Printed ledgers

Beside the index system is a reading room of printed **index ledgers**: bound volumes on shelves. When the index is unavailable the player can still find a terminal by reading them, but they were printed when the session began: data moved since does not match them.

Decided and built 2026-12-01:

| Subject | Decision |
|---|---|
| Entries | One line per series (a file's name without its last qualifier), alphabetical: the series, the exact terminal holding it, and its number of files (`COURT.CIRC28.TRANSCR.Y1952.A06816   S0403   412 FILES`). Every series is held on one terminal, so the line gives the terminal of every file in it. Everything held at the start is listed, lock files and the operators' log included |
| Edition | Printed from the archive as it stood when the session began, headed `CURRENT EDITION`. Exact at first; a file moved, deleted or transmitted out since is still listed where it was |
| Volumes | About forty lines to a page, bound in volumes of about ten pages (some eight volumes in a building of about 3,000 series), each spine giving its range (`VOLUME 3  FIN.ARGUSMAR - GOV.CENSUS`). The first page of each volume is a contents page: the first series on each of its pages |
| Coverage | The whole building, every sector, in the one index room |
| Reading | One shelf bay of the reading room, signed `INDEX LEDGERS - CURRENT EDITION`, holds the volumes; the rest of the shelving holds earlier editions, not read. E at a spine opens that volume as a printed page shown large, like the notepad; Page Up and Page Down turn the pages, Escape puts it back. A volume is read at the shelf, not carried. Tab raises the notepad beside the page |
| Power | None needed: the ledgers are paper, read by the room's light or the hand lamp |

As built: eight volumes stand on a low case at reading height at the start of a reading-room wall, numbered from the left on the case edge, under a board listing each volume's range by the first two qualifiers of its first and last series. The ledgers are printed on a worker thread when the index room is first built (about a second), the board lettered once they are. A page holds forty lines; a volume of about 375 series runs to about ten pages after its contents page. While the notepad is up beside a volume it has the page keys, and the scroll wheel turns the ledger.

### 11.3 Layout

| Part | Description |
|---|---|
| Index equipment room | The drive cabinets holding the index |
| Reading room | Shelves of ledgers, a reading table, and the **index terminal**, which queries the index directly, in more detail than the base terminal |

As built: two rooms. The equipment room holds rows of drive cabinets with status lamps. The reading room has shelving of ledgers along both long walls (the current edition in its own bay, §11.2), a reading table with chairs, and the index terminal at its far end under an INDEX LEDGERS board. Until the index exists, the terminal starts up reporting INDEX ONLINE.

## 12. Cable vaults and distribution frames

### 12.1 Purpose

The physical lines that run through the service tunnels (§7.3) end here and are cross-connected. Each cable vault holds a **distribution frame**: long iron frames of labelled terminal blocks on which lines are joined by short jumper wires.

There are several cable vaults, one for each district, where the tunnels' cables converge.

### 12.2 Patching

Before a physical-line transfer can run between two terminals, their lines must be cross-connected at the frame. The player walks to the frame, finds the two blocks by their labels (which use the terminals' designations) and patches a jumper between them with E. Only then does the transfer run over the line. Lamps on the frame show which lines are patched and which are carrying a transfer.

Decided and built 2026-12-01:

| Subject | Decision |
|---|---|
| Lines | Every terminal (storage, special and application) has one line, ending on a labelled block at its home frame: the frame in the cable vault of its sector nearest to it. Every sector has at least one cable vault |
| Ties | Tie lines join the frames: each frame to every other frame of its sector, and to the nearest frame of each neighbouring sector, through the gate between them. Each end of a tie has its block (`TIE A2-B1`) |
| Patching | Two terminals on one frame: one jumper between their blocks. On different frames: at each frame a jumper from the terminal's block to the block of the tie between them. E at a block picks up a jumper, E at a second block completes it, E at a patched block takes it out. Jumpers stay until taken out, kept with the session |
| Finding a block | The blocks in order of identifier, each row of a frame plated with the range it holds (`FRAME C  S0241 - S0360`), the tie blocks together at its end |
| Choice of path | Automatic: `COPY` and `MOVE` run over the line when the two terminals are patched end to end, and over the network otherwise. `TRANSFERS` shows which each uses |
| Route | From each terminal's area to its frame's cable vault, and along each tie from vault to vault: the shortest way through the doorways, by the service tunnels where they serve. Every area on it must stay powered for the whole transfer, or it breaks and restarts (design specification §2.2.2). A gate counts as always powered |
| Shown | The route is visible: `ROUTE` at any terminal, given two terminals, lists the frames and ties between them, whether each end is patched, and every area of the route with its power, the dead ones marked. Amber lamps at a frame show its patched blocks, green while one carries a transfer |

As built: each face of a frame row is a row of 8 levels of 8 blocks to each metre of frame, read section by section from the left, each from its top level down; a storage terminal's block shows its number (its row plate gives the S), others their identifier. The plate at the end of each face reads `FRAME A1  S1001 - S1128` (or SPARE). Patching works without power; the block lamps light only while the cable vault has power. A line runs at 26 KB/s. A line patched end to end whose route is not all powered is not used: the transfer goes by network, and `ROUTE` names the dead area. `TRANSFERS` marks each copy or move BY LINE, BY NETWORK or LOCAL. A frame may have no terminals of its own and serve only as a junction of ties.

### 12.3 Layout

| Part | Description |
|---|---|
| Cable vault | Where the tunnels' cable trays converge and drop into cable pits |
| Frame room | Rows of double-sided distribution frames, dense with jumper wires |

### 12.4 Character

Dim, cool and cramped: the densest cabling in the building, with a faint electrical hum.

As built: two rooms, dim, under a plain soffit. In the cable vault, trays from three walls converge overhead and their cables drop into two cable pits. The frame room holds rows of double-sided frames (FRAME A, B, ...), each face dense with terminal blocks and a few jumper wires, with line lamps along the top, all unlit until patching exists.

## 13. Tape and media vaults

### 13.1 Purpose

Long-term storage on removable media: tape cartridges, slower than storage terminals. The vaults are climate-controlled (by the climate plant, §9) and secured: a media vault is a **locked area**, opened with an access file (design specification §2.4).

There are one or two media vaults in every building.

### 13.2 Tapes

Tapes are physical objects. Each cartridge stands on a shelf labelled with its volume number. To read one, the player carries it to a tape drive at the vault's **media terminal** and mounts it. Loading and threading take seconds; seeking and rewinding take minutes, at the rates of real tape (design specification §2.2.4). Tapes are a second way of moving data by hand, beside portable drives: they hold more, but are slower to read.

### 13.3 Layout

| Part | Description |
|---|---|
| Vault | Rows of steel shelving holding thousands of cartridges, behind a heavy vault door |
| Reading station | Tape drives and the media terminal |

### 13.4 Character

Cold and still: the hum of the air handling, even dim light, and every cartridge alike.

As built: the vault holds rows of double-sided steel shelving, each row labelled at its end with its number and the range of volumes it holds (tens of thousands of cartridges in all), with a line of tubes down every aisle so no row stands in shadow. The reading station at the far end holds three tape drives and the media terminal, which starts up reporting the drives ready and no volume mounted. The vault door is for now the ordinary sliding door, locked; a heavy vault door is to follow.

## 14. Battery and switchgear rooms

*Sections 14 to 17 were drafted by Claude at the user's request, following the principles of the others; they stand until revised.*

### 14.1 Purpose

Each district's power is distributed from its battery and switchgear room. The switchgear feeds the district's areas, so it is the natural head of a **daisy chain** (design specification §2.3): the areas it feeds can be powered only while the switchgear room itself is. The batteries are the standby supply for the switchgear's own controls, so the room can always switch, but they light nothing and power no area.

There is one battery and switchgear room in each district.

### 14.2 Layout

| Part | Description |
|---|---|
| Battery room | Rows of large lead-acid cells on low racks, joined by heavy bus bars; an eyewash station by the door |
| Switchgear room | A line of cabinets, one per feeder, each labelled with the area it feeds and a lamp showing whether the feeder is live |

### 14.3 Character

| Subject | Treatment |
|---|---|
| Colour | Grey cabinets, black cells with red and black terminals; warning signage (acid, high voltage, no naked flames) |
| Ventilation | Extract grilles high on the walls, as battery rooms need to vent hydrogen |
| Sound | The hum of the switchgear |

As built: the battery room holds rows of cells on low racks, with red and black terminals and a copper bus bar along each rack; warning boards (battery acid, high voltage, no naked flames), extract grilles high on both long walls, and an eyewash station beside the first doorway. The switchgear room holds a cabinet per feeder, labelled with the area it feeds, with a lit lamp. Districts: every area but the plant rooms and the battery rooms belongs to one battery room. The battery rooms are first grouped among the plant rooms, at most three to a plant room, near one another; each area is then given to the nearest group with load to spare (the largest areas first, so that a plant room's districts never draw more than its 3 MW), and within its group to the nearest battery room. A building has about one battery room for each megawatt of load. Where there are more feeders than cabinets, a cabinet feeds several.

## 15. Media handling rooms

### 15.1 Purpose

Clean rooms where drives and tapes are inspected, cleaned and duplicated. This is where the player finds **portable drives** (design specification §2.2.3): spare drives stand in racks here. The room's **duplication station** is an application terminal (§4.2) that copies between a drive and a tape and verifies the copy.

There is at least one media handling room in every building.

### 15.2 Layout

| Part | Description |
|---|---|
| Anteroom | A small room between two doors, with a bench and shoe-cover dispenser, as at the entrance of a real clean room |
| Clean room | Benches with duplication stations; racks of spare portable drives; shelves of blank tapes |

### 15.3 Character

| Subject | Treatment |
|---|---|
| Surfaces | Smooth white walls and a pale, seamless floor: the cleanest-looking place in the building |
| Light | Bright, even and white |
| Sound | The steady flow of filtered air |

As built: the room has one doorway only (the plan attaches nothing else to it, as to a locked area), and the anteroom (a bench, a shoe-cover dispenser) lies against the wall that doorway is in. The anteroom opens into the clean room through a sliding door, interlocked with the doorway's door: neither opens while the other is open, and a lamp above each, on both faces, shows red while it is held shut and green when it can be opened. The clean room has benches of duplicating units along one long wall, racks of spare portable drives and shelves of blank tapes along the other, and the duplication station at the far end.

## 16. Maintenance workshops and spares stores

### 16.1 Purpose

Equipment is repaired here, and spare parts kept: cables, connectors, drive mechanisms, lamps, fuses. It is the one working space that looks used: tools in their places, parts in labelled bins. It holds no terminal; it is a place to find things, and a landmark.

Workshops fill additional slots (§1.3).

### 16.2 Layout

| Part | Description |
|---|---|
| Workshop | Heavy workbenches with vices; tool boards on the walls with painted outlines of each tool |
| Spares store | Steel shelving of labelled parts bins, behind a wire-mesh partition with a counter |

### 16.3 Character

| Subject | Treatment |
|---|---|
| Floor | Painted concrete, worn along the walkways |
| Light | Fluorescent over the benches; the store dimmer |

As built: one room divided by a see-through wire-mesh partition with a counter and a gate, placed where its line crosses no doorway. The workshop has heavy benches with vices along both long walls and tool boards above them, each tool's outline painted and a few tools out; a worn walkway runs down the middle. The store holds rows of shelving of blue and yellow parts bins with white labels, more dimly lit.

## 17. Staff facilities

### 17.1 Purpose

Rest rooms, a canteen, lockers and washrooms, long unused: the only sign that people once worked in the building. Nothing explains where they went; nothing is written about them. The facilities are simply there, in good order.

Staff facilities fill additional slots (§1.3).

### 17.2 Layout

| Part | Description |
|---|---|
| Canteen | Rows of plain tables with chairs pushed in; a serving counter, shuttered |
| Locker room | Rows of steel lockers, all closed, with benches between them |
| Washrooms | Plain, tiled, with a row of basins |

### 17.3 Character

| Subject | Treatment |
|---|---|
| Light | Warmer than elsewhere; a few tubes dead |
| Surfaces | Vinyl floor, painted walls in a softer colour than the offices |
| Sound | Nearly silent |

As built: three rooms. The canteen has tables with their chairs pushed in and a serving counter under a closed shutter; the locker room, rows of closed lockers with benches beside them; the washroom, basins and mirrors along one wall and closed cubicles along the other. Warm light, about one tube in five dead; no sound.

## 18. Sector gates

Decided and built 2026-12-01 (design specification §3.2.3).

### 18.1 Purpose

The only way between two sectors: a heavy checkpoint where one sector ends and the next begins. Two sectors that are neighbours are joined by exactly one gate, on a floor the seed chooses.

### 18.2 Decided

| Subject | Decision |
|---|---|
| Power | Self-powered: a gate works whatever the state of either sector's supply |
| Locks | Some gates start locked, opened only with an access file. The file is always on a terminal the player can reach without passing that gate. With two sectors, their one gate starts locked and its file is in the first sector |
| Lines | The physical lines between the sectors run through the gate, in cable trays along its passage |
| Kind | A gate is an area of its own kind, belonging to neither sector |
| Layout | A long room, not overly long, entered at each end through an ordinary sliding door from its sector. Across the middle stands the gate door itself: one large, heavy door dividing the room into a half on each sector's side |
| Operation | A control panel on each side of the large door opens and closes it. The door moves slowly |
| Locked gate | The large door carries the locked doors' serial plate and red lamp (design specification §2.4); its access file is found the same way |

As built: the room is 21 m by 12.5 m with its walls (about 19 m by 10 m inside), 4.2 m high. The large door is two steel leaves with a yellow hazard band, parting from the middle of an opening 5 m wide and 4 m high into the wall either side; it takes 12 s to open or close, with a motor's drone and a clunk as it stops, and while closing it opens again rather than close on the player. The panel beside the opening on each face has a button and a lamp: red while locked, amber while moving, green while it can be worked. A locked gate carries its serial on a plate above each panel, and RELEASE at the base terminal answers GATE UNLOCKED. Above the door on each face is the name of the sector beyond. The room was made wider than first proposed (7.5 m) so the leaves have wall to part into: a storey is too low for a door that rises.

### 18.3 Open

| Subject | Question |
|---|---|
| Signage | The sign naming the sectors on either side, and the designation of the gate |
| Dimensions | The sizes and door time as built, to be confirmed in play |
| Lockdowns | A sector lockdown (design specification §2.4) closes and locks every gate of the sector for 5–8 minutes, after a klaxon and 10 seconds of amber lamps |

## 19. Open questions

| # | Question |
|---|---|
| 1 | Required count of each kind; number of additional slots (§1.3). Fixed so far: plant rooms by load and battery rooms, on the plant level (§4), one control room (§5), one climate plant (§9); several fire suppression plants, one per district (§8); two transmission rooms (§10); one index room, near the control room (§11); several cable vaults, one per district (§12); one or two media vaults (§13); one battery and switchgear room per district (§14); at least one media handling room (§15). Workshops and staff facilities fill additional slots (§16, §17) |
| 2 | Number of areas and levels; target time to cross the building (§1.4) |
| 3 | Size range for each kind (§1.5) |
| 4 | Fittings for each kind (§1.6) |
| 5 | Whether some kinds start without power, or dark |
| 6 | Which carving method each kind uses |
| 7 | ~~Storage halls: exact spacing and dimensions (§2)~~ Answered: §2.1 |
| 8 | ~~Storage halls: what a terminal far from the player shows on its screen (§2.4)~~ Answered: a dim glow, §2.4 |
| 9 | ~~Index ledgers: how much detail they give, and when they were printed (§11.2)~~ Answered: the exact terminal of every series, printed at the start, §11.2 |
| 10 | Index terminal: what it shows beyond the base terminal's hints (§11.3) |
| 11 | ~~Distribution frames: labelling of blocks; whether patches persist and can be undone (§12.2)~~ Answered: §12.2 |
| 12 | Tapes: capacity per cartridge; how many the player can carry; where a tape's data is listed (§13.2) |
| 13 | Review of the designs drafted by Claude (§14 to §17) |
