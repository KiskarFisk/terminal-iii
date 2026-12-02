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
| Status | Draft 0, outline; loop defined in outline, no ending (§2.1) |
| Date | 2026-11-28 |

Unresolved items are listed in §7.

---

## 1. Scope

### 1.1 Summary

A single-player first-person game set inside a large data archive. The player walks its corridors among a very large number of terminals: a few with special functions, others running applications, and banks of numbered storage terminals holding the archive's data. The terminals are operated by command line, as in TERMINAL and TERMINAL II. The player finds data, moves it between terminals (over the building's links or by carrying a drive), runs it through applications, and sends it out of the building.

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

### 1.4 Principle: diegesis

As much as possible is diegetic: every mechanism exists in the world and makes sense there. Data sits on real storage in a real place, moves over a real link or in a drive the player carries, and is found by asking a terminal or by walking. Mechanisms with no in-world explanation (TERMINAL's money and catalogue are the example to avoid) are not used. A proposed mechanism that cannot be explained in the world is redesigned or dropped.

### 1.5 Decisions recorded

| Subject | Decision |
|---|---|
| Language | GDScript only |
| Perspective | First person |
| Map | Procedurally generated (or a similar method); finite, not infinite |
| Exterior | Never seen |
| Terminals | Very many: special-function terminals, application terminals, and banks of numbered storage terminals (§4) |
| Goal | No ending for now; open-ended job simulator. May change (§2.1) |
| Work | Work orders issued by the building, retrieval requests from outside, and files that grant access (§2.2) |
| Data | All of the archive's data exists from the start, on specific terminals; moving and copying differ (§2.2.1) |
| Diegesis | Everything as diegetic as possible (§1.4) |
| Terminal interaction | In the manner of TERMINAL and TERMINAL II |
| Power | Breaker box per area, switched in person; limited supply; some areas daisy-chained; power terminal shows draw and manages generation (§2.3) |
| Hazards | Breaker and battery room trips, area and sector lockdowns, poison gas leaks, climate faults, each with a warning; death returns the player to the control room without what they carried; some areas locked from the outset (§2.4) |
| Storyteller | An AI storyteller chooses when and where hazards happen, paced by tension and escalating with work orders completed; not seeded (§2.5) |
| File speeds | Accurate and realistic for old, robust equipment, however long that makes things take (§2.2.4) |
| Time while program is closed | Does not pass; running transfers pause and resume on start-up |
| Archipelago | Not supported |
| First-person view | No CRT effect |
| Renderer | Forward+ |
| Layout seed | The building is generated from a seed; the same seed produces the same building |
| Areas | The building is divided into areas; each area's internal layout and the connections between areas are generated and vary per seed (§3.2) |
| Terminal screens | TERMINAL's display pipeline is reused, shown on in-world screens |
| Notepad | A paper notepad on Tab, typed on line by line while it holds the keyboard; fifty pages, kept with the session (§2.2.5) |
| Sectors | The building is divided into self-contained sectors (one plant room, three battery rooms, one per floor, and all they power), joined only through sector gates, some locked (§3.2.3) |
| Climate | Each sector's climate plant cools its areas zone by zone; uncooled machine rooms heat up and their equipment trips; the player is never harmed, seeing only a heat shimmer (`docs/area_design.md` §9.1.1) |

---

## 2. Gameplay

### 2.1 Goal

There is no ending for now. The game is an open-ended job simulator: the work continues for as long as the player chooses. This may change.

### 2.2 Loop

The loop centres on handling data, in the manner of TERMINAL.

**Where work comes from:**

| Source | Description |
|---|---|
| Work orders | The building issues work orders at the base terminal as though an operator were present. The first is waiting when play begins and another arrives every 40 minutes of play; unanswered orders pile up, each showing its time of arrival, so the player can see how far behind they are. Most ask for a run of consecutive parts of one series, 200 KB to 4 MB in all, to be transmitted out of the building, many of them first run through one to three programs at application terminals, in a stated order (`TRANSMIT SERIES HOSP350.DISCHRG.Y1945.A26496, PARTS WEEK08 TO WEEK11, SORTED, THEN VERIFIED`). An order is complete when every one of its files has gone out with exactly the processing it asks for, in that order. Completing one yields nothing, but the count of completed orders is kept and `STATUS` shows it at any terminal. `ORDERS` at the base terminal lists those outstanding. Nobody sent the player; the player answers the queue because they are there |
| Retrieval requests | Requests arrive from outside for particular records. The player finds them, prepares them and sends them out. The requester is never identified |
| Access files | Every locked door carries a plate above its doorway, on both faces, with its serial number, beside a lamp that is red while it is locked and green once released. Its access file lies on some storage terminal, encrypted, its name partly scrambled but carrying the serial (`K7QX2RTM.S85858.ENC`), so `LOCATE *85858*` finds it. The player copies it to a duplication station, decrypts it there with `DECRYPT` (slow: 250 bytes per second, a few minutes for a key), copies the key (`.KEY`) to the base terminal and runs it with `RELEASE`, which opens the door. The file can then be safely deleted |
| Release files | The same, for generating units (§2.3): every unit's control cabinet carries a plate with its number and serial, and each stopped unit's release file, found, decrypted and run the same way, releases that unit for service |

**What the player does:**

1. **Locate.** Find where the data is. The base terminal helps (§4.2), but some files are in places the player would not expect.
2. **Move or copy.** Transfer files between terminals, from small files to massive ones, over the building's links (§2.2.2) or by carrying a drive (§2.2.3). Transfers are timed processes, as in TERMINAL; the player is free to walk away while one runs.
3. **Process.** Run files through applications on application terminals (§4.2). Some files must pass through several terminals in turn before they are ready.
4. **Send out.** Transmit the prepared data out of the building.
5. **Gain access.** Restore power (§2.3) and deliver access files to reach more of the building, its terminals and its data.

#### 2.2.1 The archive's data

All of the archive's data exists from the start of the game: a simulated hundred gigabytes and more, already stored on specific storage terminals, determined by the seed. Nothing is generated on demand when a work order or request appears; the order refers to data that has been sitting in its place all along.

The archive holds everything: it is the archive of one defunct agency, unnamed, that took in records from every source. Its files include government records (census returns, tax ledgers, land registries, court transcripts), the records of corporations and their subsidiaries (payroll, insurance claims, shipping manifests, engineering drawings), scientific telemetry (seismograph, weather station and satellite downlink series), the agency's own project files under code names, partly redacted, and more besides. Every kind of file has its own naming scheme, written as IBM data set names: qualifiers of up to eight letters and digits, each beginning with a letter, joined by full stops, 44 characters at most (`CENSUS.Y1970.REGION14.SCHEDB.A04417.PART003`, `ARGUSMAR.MANIFEST.Y1971.A21551.PART012`, `STN0412.SEISMIC.Y1969.A30873.D187`, `PROJ.KESTREL.ANNEX4.A11902.ROLL07`). A file is one part of a series, and every series carries an accession number, so no two files share a name. Eighteen schemes are drafted (census, tax, land registry, courts, corporations, seismic and weather stations, satellites, the agency's projects with some code names redacted, hospitals, voter rolls, patents, maps, customs, railways, postal service, universities, libraries, meteorology); more can be added.

A storage terminal in the storage halls starts 90–99 % full of its 500 MB, so a building holds some 160 000 to 250 000 files. Every other terminal holding files (§4.1) has 100 MB and starts at most 30 % full. Copies take real space, so making room in the halls means moving or deleting something first.

Every file is in exactly one place unless the player copies it. This makes the difference between moving and copying meaningful: a moved file is gone from where it was, and a copy occupies real capacity on the destination. What further consequences a move has is open (§7).

#### 2.2.2 Physical lines

A minority of transfers within the building run over physical lines, which run through the service tunnels in cable trays (`docs/area_design.md` §7). Before such a transfer can run, the two terminals' lines must be cross-connected by hand with a jumper at a distribution frame in a cable vault (`docs/area_design.md` §12). Such a line follows a route through the areas between the two terminals, and every area on the route must stay powered for the whole transfer. If any area on the route loses power, the transfer breaks, as an aborted operation does in TERMINAL. The player may therefore have to keep a route powered while freeing supply elsewhere (§2.3).

The other transfers run over the building's switched network. Such a transfer needs power only, for its whole duration, in the source and destination terminals' areas and in the transmission room serving each of them, the one nearest to it (`docs/area_design.md` §10). If any of these loses power, the transfer breaks. Physical lines keep the stricter rule above: patched by hand, routed, and fragile along their whole length. A broken transfer of either kind restarts from the beginning.

#### 2.2.3 Portable drives

Tape cartridges from the media vaults are a second medium carried by hand: read by mounting them at a tape drive, slower but larger than drives (`docs/area_design.md` §13).

The player has an inventory of three items, shown plainly at the foot of the screen (not part of the world), and can move data by hand. Disk packs lie on the benches of the media handling rooms; the one the player looks at within reach brightens, and E takes it. At a terminal, `MOUNT` loads a carried pack (one per terminal) and `UNMOUNT` takes it back; while mounted it answers to its own identifier (`P01`) in `DIR`, `COPY` and `MOVE`, at the drive's rate to and from that terminal, and over the network from elsewhere: connect the drive at one terminal, write the files to it, walk it to another terminal and read them off. Writing and reading run at the drive's real rate (§2.2.4); the walk takes as long as the walk. Carrying a drive avoids slow links and unpowered routes. Their capacity and interface are open (§7).

#### 2.2.4 Realistic speeds

Every rate involving files is accurate and realistic. The facility is advanced, but its systems are old and robust, and they run at the speeds such equipment really achieved. This holds even when a transfer takes an obtuse amount of time: the game is a grueling job simulator, and long waits are intended, not a balance problem to be tuned away.

Rules:

1. **Real figures.** Every link, drive and medium is given the rate of a real class of equipment of its kind (not a named product, as in TERMINAL §4.2). Figures are recorded with their source.
2. **Real overheads.** Effective throughput is lower than the nominal rate, as it really is: framing on serial lines (10 bits per byte for asynchronous lines, as in TERMINAL), protocol overhead on networks, seek and rewind time on tape, handshakes before a link carries data.
3. **Bottleneck model.** As in TERMINAL §2.2, a transfer runs at the rate of its slowest stage: source read, link, destination write.
4. **No compression of time.** Durations are never shortened for pacing. If a file takes nine hours to move over the line it is on, the transfer takes nine hours.
5. **Paused while closed.** Time does not pass while the program is closed. Running transfers are saved with their progress, paused at exit and resumed on start-up. There is one session, simply continued: it is saved every two minutes and when the window is closed, and resumed at start-up (`SEED` in the development console starts a new building, which replaces it). Only what has changed since the building was generated is saved: the seed, the player's place and inventory, breakers and generating units, the files of every terminal that has changed, transfers and jobs in progress, work orders, released locks, disk packs and lifts (a lift resumes at its nearest stop). Terminal screens start afresh. On resuming, the base terminal greets the player: `SESSION RESUMED AT 03:12:40`, with the transfers resumed and the orders outstanding.

The facility's equipment is of the 1970s, each item a real class of equipment of its kind:

| Equipment | Class | Effective rate | Capacity |
|---|---|---|---|
| Switched network (§2.2.2) | 50 kbit/s synchronous packet line | about 5 KB/s | — |
| Physical line, patched at a frame | 230.4 kbit/s wideband line | about 26 KB/s | — |
| Line out of the building | 9 600 bit/s leased line | about 960 bytes/s | — |
| Portable drive (§2.2.3) | Removable disk pack, of the 3330 class | about 500 KB/s | 100 MB |
| Tape (`docs/area_design.md` §13) | 9-track reel at 1 600 bit/inch | about 120 KB/s, plus 1–2 minutes to rewind | 40 MB |
| Storage terminal (in the storage halls) | String of drive spindles in a cabinet | about 500 KB/s | 500 MB each |

Files range from about 2 KB (a ledger page) to about 150 MB (a telemetry series); most are 100 KB to 20 MB. A 10 MB file takes about 33 minutes over the network, about 6½ over a patched physical line, about 20 seconds each to write to and read from a disk pack (plus the walk), and about 3 hours to send out of the building. Physical lines are faster but fragile, the network slower but forgiving, and disk packs fastest for the price of carrying them.

For comparison, typical figures for other older equipment:

| Equipment class | Nominal rate | Effective, approximately |
|---|---|---|
| Asynchronous serial line | 9 600 bit/s | 960 bytes/s |
| Asynchronous serial line | 115 200 bit/s | 11.5 KB/s |
| Leased digital line (T1) | 1.544 Mbit/s | 180 KB/s |
| Coaxial Ethernet | 10 Mbit/s | 0.8–1 MB/s |
| Open-reel or cartridge tape | — | 0.2–1.5 MB/s, plus seek and rewind of minutes |
| Older SCSI hard disk | — | 1–5 MB/s sustained |

At these rates, 1 GB over a 115 200 bit/s line takes about 24 hours, and over coaxial Ethernet about 20 minutes.

#### 2.2.5 Notepad

The operator carries a ruled paper notepad for keeping notes: file names, terminal numbers, routes. Tab raises it into the lower right of the view, about three fifths of the screen's height, and Tab or Escape lowers it again. While it is up it has the keyboard and the pointer: the player stands still and types on it, line by line, one line to each of its twenty rules and forty characters to a line, as on paper. It can be raised at a terminal too. It has fifty numbered pages, turned with Page Up and Page Down. The pages written on are kept with the session. (Writing with the mouse was tried and dropped as too slow to use.)

### 2.3 Power

The building has a power system.

| Element | Rule |
|---|---|
| Breaker boxes | Every area has one. A storage set has one for its junctions and corridors (beside its first doorway) and one for each hall: each hall is a circuit of its own, fed through the set's, so a large set can be powered hall by hall (`docs/area_design.md` §2.2) |
| Starting from nothing | Every seed can be started from nothing: with only the first plant room's two starting units on line and the first sector's control room, climate plant and battery rooms on, there is always room for the junctions and one hall of any storage set of that sector, where the release keys of that sector's units lie. The plan is placed again otherwise |
| Supply | Limited: there is only enough power for some of the areas at once. Each plant room is a separate supply for the districts it serves (at most three battery rooms); every unit is rated 500 kW and every plant room has six, and the plan keeps each plant room's districts within its 3 MW, so that with all its units on line a plant room meets the whole load of its districts. Each area draws a load set by its kind and floor area (a storage set comes to about 2 kW per storage terminal). A breaker refuses to close when the load it would bring on would exceed the supply of the plant room serving it: it clunks and its red lamp flashes, and nothing else changes |
| Daisy chains | Some areas are chained together: a downstream area's breaker is fed through an upstream area, so it can be powered only while the upstream area is. A district's battery and switchgear room heads its chains (`docs/area_design.md` §14). The chains are shown, not guessed: every breaker box carries a FED FROM plate naming the area feeding it, and beside its ON lamp (the area's circuit is live) a SUPPLY lamp, lit while the feeding area is live, so a dark area with a lit SUPPLY lamp needs its own breaker closed and one with a dark SUPPLY lamp is cut off further up. CIRCUITS at the power terminal lists them all |
| Breakers | Each breaker box has one switch for the whole area, operated in person with E. Switching it off cuts every powered thing in the area at once: fixtures, indicator lamps, terminals (a terminal restarts from a cleared screen when power returns). Turning on power to more areas is a principal means of reaching more of the building. Because supply is limited, switching areas off to free power for others is necessary at points. The player cannot lock themselves out: an area's breaker is inside that area, so the player is always beside it when switching it off and can switch it back on, and any route walked afterwards was walked without that power and can be walked back |
| Power terminal | Shows power draw and manages power generation (§4.2); it does not switch breakers. One stands in the control room of each plant room, and answers for that plant room alone: its units, supply and load, and the circuits of the districts it serves. Commands: UNITS (each unit's rating and state), LOAD (supply, load, reserve and the load of each district), START (a stopped unit released for service), CIRCUITS (every chain as an indented tree from its battery room, each area's state and the load it draws when on, shown even while it is off; or, given an area, its chain alone) |
| Generation | The plant rooms stand on the plant level, two storeys below ground (`docs/area_design.md` §4.1). Each holds six generator units, numbered through the building; only the first plant room's are running at the start, two of them. Starting a unit from the power terminal raises the supply; a unit cannot be started at will: a stopped unit must first be released for service by its release file, decrypted and run at the base terminal (§2.2), and once started takes two hours to come on line: pre-heating (90 minutes), running up (20 minutes), synchronising (10 minutes). It drones from running up onward. A unit tripping off line is the cause of the storyteller's power outages. The source of the power is unstated and nothing (fuel or otherwise) is tracked. The plant room itself is always powered |

The seed determines the chains and the supply. At the start two units of the first plant room are on line, and every other plant room is stopped, its districts dark; the control room and its chain are live, the battery rooms closed, and further breakers closed in a seeded order, each only where its feeder is live, until the load reaches 85 % of the first plant room's supply. The storage set starts dark: powering it is something to work toward. Districts are drawn by the plan (`docs/area_design.md` §14). In each district, an area is fed directly from the battery room or, at a chance of 35 %, through the nearest area of the district already placed nearer the room.

An unpowered area loses:

| System | Unpowered |
|---|---|
| Lighting | Off; the area is dark (§5.1) |
| Indicator lamps | Off, including the breaker box's own lamp |
| Terminals | Screen and glow off; console stops; restarts when power returns |
| Powered doors | Stay closed but are not locked; the player can open them by hand |
| Doors (all) | Close automatically behind the player once the doorway is clear |
| Lifts | Stop working |

### 2.4 Hazards and locks

| Hazard | Warning | Effect | Resolved by |
|---|---|---|---|
| Breaker trip | The area's lights flicker and the hum dips for 3–5 seconds | One area loses power | Closing the area's breaker again at its breaker box |
| Battery room trip | The lights of the floor flicker and the hum dips for 3–5 seconds | A battery and switchgear room's incoming breaker trips: the room and every area it feeds (that floor of its sector) lose power | Closing the breaker again at the battery room's breaker box (§2.3) |
| Area lockdown | A klaxon; the area's door lamps turn amber for 10 seconds before the doors close | An area's doors close and lock, sealing it off; the player may be shut in or shut out. Lasts 2–4 minutes | Its timer expiring; the timer can be shortened from the base terminal (§4.2) |
| Sector lockdown | As for an area lockdown, at every gate of the sector | Every gate of a sector closes and locks. Lasts 5–8 minutes. Rare | As for an area lockdown |
| Poison gas leak | The pre-discharge alarm: sounder, beacons and a delay of about 30 seconds (`docs/area_design.md` §8) | Carbon dioxide from the fire suppression system (a valve fault or unwanted discharge) fills a specific area. Closed doors hold it in | Purging the area from the environmental terminal in the climate plant (§4.2), which takes minutes and needs power both in the area and at the climate plant (`docs/area_design.md` §8–9) |
| Climate fault | An air handling unit's fans wind down | The unit trips by itself; its zone warms, and at 35 °C the zone's equipment overheats (`docs/area_design.md` §9.1.1). Never harms the player | Restarting it from the environmental terminal (AIR START), which needs power at the climate plant |

**Gas.** After about 10 seconds in the gas the edges of the view darken and the player's breathing labours; after about 40 seconds of exposure in all, the player dies. Out of the gas, the exposure falls back to nothing over about 20 seconds.

**Death.** The player wakes in the control room. The building carries on as it was: transfers keep running and hazards play out. Whatever the player was carrying (disk packs, tapes) is dropped where the player fell, to be fetched again.

As built: exposure builds at 1.5 times the gas's share of a full discharge a second (at least 0.2, at most 1); gas below a tenth of a full discharge does no harm. The darkness closes in from the edges between 10 and 40 seconds, with laboured breathing growing louder and quicker; at death the view goes black and returns over 4 seconds in the control room. Packs carried are laid side by side on the floor where the player fell, kept in the save.

Apart from lockdowns, some areas are locked from the outset, closed off by doors. Media vaults are always among them (`docs/area_design.md` §13). A locked area is opened with its access file, run through the access application on the base terminal (§2.2). The first area's locked door is one of these: it stays locked until access files exist.

### 2.5 Storyteller

An AI storyteller, in the manner of the AI Director of *Left 4 Dead* and the storytellers of *RimWorld*, causes the hazards of §2.4 at moments chosen to be interesting and appropriate, rather than on a fixed schedule or uniformly at random.

Principles:

1. **Pacing.** The storyteller tracks tension, which rises when hazards occur and while the player is in danger, and falls in calm periods. It starts a hazard only when tension has fallen and a cooldown has passed, giving a cycle of build-up, peak and relief.
2. **Fairness.** A hazard is never started when it cannot be survived or resolved. For example, a gas leak is never started where the player cannot reach the environmental terminal, and no two lethal hazards run at once. In particular, a power outage is never started if it would leave the player unable to reach the breaker box needed to undo it, since unpowered lifts stop (§2.3).

   Before starting a hazard, the storyteller applies it to a copy of the building's state and searches the result: from the player's position, treating stopped lifts and lockdown-sealed doors as impassable, every breaker box, terminal or exit the hazard requires must remain reachable. A hazard that fails the check is not started.
3. **Relevance.** The choice of hazard and target area depends on the player's situation: where the player is, which areas are powered, what the player is trying to reach, and which transfers are running. A long transfer in progress is a natural moment for something to go wrong.
4. **Escalation.** The pressure the storyteller applies grows as the game progresses.

| Aspect | Decision |
|---|---|
| Tension | One value from 0 to 100. Each hazard adds to it when it starts; it rises every second the player is in danger (in gas, shut in by a lockdown, or in an unlit area); it decays slowly while all is calm |
| Starting a hazard | Considered only when tension is below about 30 and the cooldown since the last hazard has passed. Among the hazards that pass the fairness check, those on the player's way or on the route of a running transfer are preferred |
| Escalation | Driven by work orders completed, not by time played: wandering makes nothing worse, progress does. As orders are completed the cooldown shortens, larger hazards (unit trips, sector lockdowns) become possible, and late on a non-lethal hazard may overlap another. Two lethal hazards never run at once |
| Warning signs | Every hazard is preceded by a warning in the world (§2.4) |
| Seed | The storyteller's choices are not tied to the building's seed: it reacts to the player. Its state (tension, cooldown, running hazards) is kept in the save |

As built (`source/building/storyteller.gd`):

| Subject | Rule |
|---|---|
| Tension | Added on starting: breaker trip 15, climate fault 10, area lockdown 20, gas 45, battery room trip 30, sector lockdown 35. Each second in danger: in gas +1, shut in +0.1, in an unlit area +0.05. Out of danger it falls by 2 a minute. A new hazard is considered below 30 |
| Cooldown | 15 minutes with no work orders completed, falling evenly to 5 minutes at 10 completed. When nothing fair can be started it looks again after a minute |
| Stages | Breaker trips, climate faults and area lockdowns from the start; gas after 2 work orders completed; battery room trips and sector lockdowns after 3. From 6, a non-lethal hazard may start while one other runs (at most two at once) |
| Relevance | Each candidate is weighted by its kind (breaker 4, lockdown 3, gas 2, climate 2, battery room 1.5, sector lockdown 0.6), and three times over if its area is within three doorways of the player or on a running transfer (its two ends, and for a line every area of its route). Only areas the player can reach are candidates; battery room trips, sector lockdowns and climate faults are in the player's own sector |
| Fairness | The hazard is applied to the power state and the doors; from the player's area, a search through doorways neither locked nor sealed, past gates neither locked nor sealed and never by goods lift (stairs need no power, so lifts are not counted), must reach: the breaker box of each trip; for gas, the sector's climate plant without passing through the gassed area, with the climate plant live and the gassed area's feeder live; for a climate fault, the climate plant. No lockdown seals an area with gas in it, and no gas is started in a sealed area. The test is made when the warning begins and again when it ends; failing at the end, the hazard is dropped |
| Never targeted | Lockdowns: the control room (where lockdowns are released), the plant level, the gates (sealed only with their sector) and the service tunnels. Gas: the control room (where the player wakes) and the climate plants (where it is purged) |
| Base terminal | `LOCKDOWN` lists the lockdowns in force and the time left; `LOCKDOWN RELEASE N` cuts one to 30 seconds |
| Doors | Every door now has its lamp above it: dark on a door never locked, amber flashing with a klaxon through a lockdown's warning, red while sealed. A sealed door will not open; one standing open shuts once the player is clear of it. A sealed gate shuts (opening again rather than close on the player, then trying again) and will not be worked |
| Development console | `HAZARD` reports the tension, cooldown and hazards; `HAZARD ON` / `OFF` turns the storyteller on or off; `HAZARD GAS` (or any kind) starts one now near the player, if fair, whatever the stage |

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

Two seeds therefore differ both in each area's interior and in how the areas join up.

Every area is of a **kind**, and every kind has a reason for being in the archive: office corridors, storage halls, service tunnels, plant rooms, the control room, cable vaults and distribution frames, tape and media vaults, climate plant, fire suppression plant, battery and switchgear rooms, the transmission room, the index and catalogue room, media handling rooms, maintenance workshops and spares stores, stair cores and lift lobbies, and staff facilities. Kinds differ substantially in size, layout, ceiling height, materials, colour and sound; storage halls are far larger than the first area, which is typical of a small one. Most areas are sterile; some have cable runs. Each run contains a required number of each kind plus additional slots filled per seed. There is exactly one control room, where the game starts and the base terminal stands, and exactly one plant room. The building is huge: crossing it takes a long time. Service tunnels form a second network alongside the public routes: short cuts for a player who knows them, cramped, often dark and unsigned for the public. The reasoning and remaining questions are kept in `docs/area_design.md`.

### 3.2.1 Levels

The building has more than one level (storey). Some areas must be on a different level from others, so every seed produces a building of several levels.

Levels are contiguous: every level from the lowest to the highest holds at least one area. No level is left empty.

Every level has the same floor-to-floor height (about 4.5 m), so that cores line up across the building. An area taller than one storey spans two levels; its footprint is reserved on both.

### 3.2.2 Connections

The type of each connection between areas is chosen by the seed:

| Type | Joins areas | Frequency |
|---|---|---|
| Door or doorway | On the same level | Most common |
| Stairwell | On different levels, or on the same level (half-landing) | Less common |
| Lift | On different levels | Less common |

Areas on different levels can only be joined by a stairwell or a lift. A stairwell or lift may span many levels. The proportions of each type are open (§7).

Stairs and lifts are grouped into **cores**: each core is its own area, spanning the levels it serves, with its own breaker box and a lobby on each level. Without power a lift stops and its doors stay shut (shaft doors cannot be opened by hand); stairs need no power. A lift need not stop at every level it passes. Beside each plant room a goods lift with hand-worked gates rises from the plant level, running straight from that plant room's supply while a unit there is on line. No two cores stand next to each other. Details are in `docs/area_design.md` §6.

### 3.2.3 Sectors

Decided and built 2026-12-01. The building is divided into **sectors**, and generation lays the sectors out first and grows each one inside its own part of the building.

| Subject | Decision |
|---|---|
| Content | A sector is one plant room, its three battery and switchgear rooms, and everything they power. It is self-contained: every sector holds its own climate plant (to be developed further), its own fire suppression plants (which never protect areas beyond the sector) and its own cores and service tunnels |
| Extent | A sector runs the full height of the building, its plant room beneath it on the plant level |
| Power | Each battery room feeds one floor of its sector, and the whole of that floor: the three battery rooms stand one on each floor. A core is fed level by level, each level from that floor's battery room, with a breaker box on every level; a lift needs the supply of the level it stands at. The sector's whole load stays within its plant room's supply |
| Connections | Sectors join only through **sector gates** (`docs/area_design.md` §18): no doorway, core or service tunnel crosses from one sector to another. Two sectors that are neighbours are joined by exactly one gate, on a floor chosen by the seed |
| Arrangement | Sectors stand on a grid, and each is joined to at most two others, so the sectors form a chain across the grid. The seed may close the chain into a ring where its ends are neighbours; it need not |
| Locks | Some gates start locked and are opened only with an access file, found on a terminal the player can reach without passing that gate |
| Unique kinds | One control room and one index room in the building. Media vaults in some sectors, never every one. Each sector its own climate plant. Every other kind is placed anywhere, as before |
| Lines | Physical lines between sectors run through the gates; the service tunnels stay within their sectors |
| Count | Two sectors for now. The design is meant to scale: since every sector is self-contained, raising the count repeats the same generation |
| First sector | Besides the control room and index room, the first sector always holds a storage set and the media handling room: what is needed to find and decrypt the first gate's access file. Every lock file is placed in its lock's own sector or one before it |
| Gate locks | The first gate always starts locked; each later one at a chance of one in two |
| Designations | An area is numbered within its sector, after the sector's letter, on its signs and wherever it is named: `OFFICE CORRIDORS A3`, `CORE B1`, `ST-A2`, and its terminal `TRANSA2`. The control room and index room have no number; sector gates, belonging to no sector, are numbered through the building (`SECTOR GATE 1`) |

As built: the sectors are laid out one after another, the next growing from a gate beside the area of the sector before that lies farthest toward its place on the grid; each stands in its own column. Districts follow sector and floor; the power terminal's CIRCUITS names a core's level as `CORE A2 LEVEL 1`. Rings are not built yet: with two sectors there can be none. Placement that fails (a sector boxed in, a load over 3 MW) is tried again with the same seed.

### 3.3 Generation

#### 3.3.1 Requirements

1. The building is finite and fully connected, so every area and every terminal can be reached. From the starting state of power and locks, the player can reach every area by switching on breakers in some order: no area's breaker box lies only beyond a lift that needs that area's own power.
2. Corridors make up most of the space.
2a. Every area can be reached from every other without passing through a service tunnel: the tunnels are alternative routes, never the only one. (It holds by construction, tunnels being placed last as short cuts; a test checks it.)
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

**Streaming.** The building is too large to exist as scene geometry all at once. Stages 1–3 run for the whole building at the start of a game; their data is small. Stage 4 runs per area as the player approaches: an area's geometry, fixtures and terminals are built when the player comes within range and freed when the player is far enough away. The state of every area (power, locks, files, terminal contents) is kept in data, never only in the scene, so freeing an area loses nothing. Where the player can see from one area into another (through a doorway), the neighbour is built before it comes into view.

#### 3.3.3 Building plan

Implemented in `BuildingPlan` (`source/generation/building_plan.gd`). All levels share one grid of cells; each area has a kind, a lowest level, a number of levels spanned and a rectangular footprint, and areas on the same level never overlap. The building grows outward from the control room on level 0: a stair core beside it rising through every level, then every other area attached to the side of one already placed on its level, with a doorway in the shared wall (kept three cells clear of the wall's ends). An area spanning two storeys has its floor, and its doorways, on the lower one. Every level holds at least one area that is not a core, and every core opens onto at least two of its levels. Where two areas on a level touch without a doorway, one is sometimes added, forming loops. One doorway of the control room (not into a core, and never one that would cut off part of the building) is locked until access files exist. Service tunnels are placed last: on each level up to two, each routed through the space between the areas (turns cost extra, so they run in long straight lengths) to join two areas at least three doorways apart, as short cuts. Then the plant level: the battery rooms are grouped among plant rooms and the districts drawn (`docs/area_design.md` §14), and for each group a stair core is attached to an area on the ground floor (the first beside the control room or a neighbour of it, the others as near their battery rooms as will fit), reaching down to level −2, with the group's plant room beside it there. The test building holds three storage sets and 50–60 areas.

The present configuration is a small test building (three levels, a dozen areas), not the intended size. `tests/building_plan_test.gd` checks every rule above over 200 seeds; `source/map/building_viewer.tscn` shows the plan level by level.

#### 3.3.4 Footprints

Each level is a grid of square cells (provisionally 2–3 m). An area's footprint is one or more rectangles of cells, placed without overlap. A stairwell or lift is a shaft: the same column of cells on every level it spans. Shafts are placed first and footprints are placed around them, so shafts align across levels.

#### 3.3.5 Interiors

Within its footprint, each area is carved into corridors and rooms. Connection cells (doorways, shaft entrances) are fixed first and are guaranteed reachable. Areas do not all use the same carving method; the method is chosen per area:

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

**Dead ends.** Short spurs are removed: a dead end two nodes long or shorter, measured from the junction it leaves (a node with three or more ways out, or a room), is closed. Removal repeats until none remain. Longer dead ends are kept.

**Plan viewer.** `source/map/map_viewer.tscn` draws the plan of an area for any seed: corridors, rooms, fixtures, exits, the breaker box, the base terminal and the player's start. It runs interactively or saves the plan as a PNG.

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
| Room signs | A plate at eye height beside every doorway, on both sides, naming the room it opens into; on the left as one faces the doorway (the breaker box is on the right) | Every doorway |
| Floor strips | Coloured strips along the floor, followed around corners to a destination; one colour per destination. So far one: a yellow strip from the plant room to the battery rooms, following the route through the areas between: one strip leaving the plant room and splitting at junctions towards each battery room, running up the stairs where a battery room is on another level (a line on every tread), and avoiding the service tunnels. It starts at the power terminal, goes round furniture, and is painted, not lit, so it is seen in a dark area only by the hand lamp. Further strips and their destinations are to follow | The battery rooms (yellow, from the plant room) |

Directions are always correct. They are computed from the generated data. A route is found on the cell grid (breadth-first search) from the sign or the start of the strip to the destination, across connections where needed. A sign points along the first step of that route; a strip is laid along the whole route within its area. Where two strips share a corridor they run side by side.

Signs carry text without external art: lettering is drawn with the IBM font ROM used by the terminals, and arrows use code page 437's arrow characters (18h–1Bh). Strips are flat coloured geometry on the floor; whether they glow in dark areas is open (§7).

## 4. Terminals

### 4.1 Placement

There are very many terminals in the building. Certain storage areas hold banks of many terminals, each marked only by a number or similar designation. Nothing on a storage terminal's casing says what data it holds, so the player must remember exactly which terminal accesses what. Each terminal answers to an identifier, used in commands: a storage terminal to `S` and its painted number (`S0001`), the others to their kind and, where there are several, their area's number: `BASE`, `INDEX`, `ENVIRONA1`, `TRANSA1` and `TRANSB1`, `MEDIAA1`, `DUPLA1`. Files are worked at any terminal with `DIR`, `COPY`, `MOVE`, `DELETE` and `TRANSFERS`, naming the terminals involved. `DIR` alone lists a terminal's series (a file's name without its last qualifier, which serves as its folder) with their files and sizes; `DIR` and a series lists that series' files; a pattern with `*` or `?` lists the matching files, including the storage terminals in the halls (`docs/area_design.md` §2.4). Listing or deleting a terminal's own files at that terminal needs only its own power; reaching any terminal over the network also needs its transmission room, and a refusal names the room without power. `TYPE` displays a file held on the terminal itself; the records are coded data (`FILE IS NOT IN DISPLAY CODE.`), and the only text in the archive is one personal file, an operators' chat log, `RIB.KF.LOG`, on a storage terminal chosen by the seed.

### 4.2 Kinds

| Kind | Function |
|---|---|
| Special | One of a kind, each with its own function (below) |
| Application | Runs one program that files are processed through, in place, at the program's rate; the processing is recorded against the file (shown by `DIR` as a code) and travels with it through copies, moves and transmission. Two offices of each office corridor area hold one, against the back wall; which program each runs is seeded, every program running somewhere. `APPLICATIONS` at the base and index terminals lists them. The programs: `CONVERT` (recodes from the source character set to the outgoing standard, about 40 KB/s, code C), `SORT` (into key order, about 20 KB/s, S), `VERIFY` (checks and stamps every record, about 60 KB/s, V), `REDACT` (strikes restricted fields before release, about 15 KB/s, R). A program does not run twice on a file |
| Storage | Holds part of the archive's data (§2.2.1). Found in banks in storage areas |

Special terminals:

| Terminal | Function |
|---|---|
| Base | The first terminal in the game. Shows work orders and retrieval requests (§2.2). Helps find where data is. Runs the access application that opens locked areas from their access files (§2.4), and the release files that release generating units for service (§2.3). Can shorten lockdown timers (§2.4) |
| Power | Shows power draw and manages power generation (§2.3) |
| Environmental | In the climate plant. Shows gas detector readings, controls air handling, and purges gas from an area (§2.4) |
| Transmission | One in each of the two transmission rooms. The only place data is sent out of the building, over outgoing lines of different rates (`docs/area_design.md` §10). `TRANSMIT` sends a file held on the terminal out at 960 bytes per second, needing power only in its own room |
| Index | In the index room, near the control room. Queries the archive's index directly, in more detail than the base terminal (`docs/area_design.md` §11) |
| Others | Open (§7) |

The base terminal's location hints come from the index in the index room: while that room is unpowered the base terminal cannot locate anything (`INDEX UNAVAILABLE`), and the player falls back on the printed index ledgers there, which are out of date. `LOCATE` at the base terminal names the area holding a file, and in the storage set its hall; at the index terminal it names the terminal. The search runs through the index a little at a time, reporting matches as it finds them.

### 4.3 Interaction

Operating a terminal works as in TERMINAL and TERMINAL II: commands are typed at a prompt, and `HELP` lists the available commands. Each terminal's screen is drawn by TERMINAL's display pipeline (text buffer, font ROM character generator, phosphor persistence, beam), reused unchanged and shown on the terminal's screen in the world. The first-person view itself carries no CRT effect.

With very many terminals, running a full pipeline for every screen at once is too expensive. Only the terminal in use, and those near the player, run the live pipeline; distant screens show their last frame or update rarely.

The player uses a terminal by facing it within reach and pressing E. The view moves to the front of the screen and locks there; the keyboard goes to the terminal's console. Escape returns the view to the player and resumes walking.

The console is TERMINAL II's, adapted: a status line with the terminal's designation and its time online, a scrolling region with the command line, and an information line. Output is written at an emulated serial rate (9 600 bit/s by default).

---

## 5. Presentation

The first-person view is rendered in 3D with Forward+ and has no CRT effect. The building is intended to feel barren.
Footsteps sound at each footfall of the view bob, louder running and quieter crouching, varied in pitch, by the surface underfoot: the ordinary floor (concrete), the bare concrete of the stair cores and service tunnels (stone), and the steel of a lift car (metal). The sounds are from JDSherbert's free Footstep Foley SFX Pack (`data/sounds/footsteps/SOURCE.txt`).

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
| Dark | No working fixtures; the only light comes from sources within the area (§5.1.1) |

Ambient light is zero in the environment, so darkness is real: a surface with no light reaching it is black, and global illumination only carries light that a fixture actually emits.

#### 5.1.1 Light sources in dark areas

| Source | Notes |
|---|---|
| Terminal screens | The phosphor glow lights the space around a terminal, in its phosphor's colour |
| Emergency fixtures | Dim, sparse lights, such as exit signs |
| Light through connections | Light from a lit neighbouring area through a doorway |

The player carries no light. Nothing lights a dark area but what is in it. Whether darkness has any effect beyond visibility is open (§7).

### 5.2 Area character

Areas are told apart by parameters, not assets: cell size, ceiling height, corridor width, wall colour, light colour and spacing, carving method and ambient sound.

Remaining visual style and sound are open (§7).

## 6. Program structure

```
terminal-iii/
  project.godot
  source/
    main.tscn, main.gd          entry point; seed (`-- --seed=N`), environment, first area, player
    building/
      building.gd               Building: streams the areas of the plan around the player; keeps their state
      sliding_door.gd           SlidingDoor: door of a plan doorway; opened with E, closes itself
      sign.gd                   Sign: lettering and signs drawn with the IBM VGA font ROM
      area.gd                   Area: one area at run time; its power circuit (breaker box)
      wall_clock.gd             WallClock: electric clock; runs while its area is powered
    generation/
      building_plan.gd          BuildingPlan: the whole building's areas, levels, footprints and doorways
      area_layout.gd            AreaLayout: one area's description from a seed (plain data); carving
                                methods: corridor maze, control room suite, office corridors (double-loaded,
                                comb, open-plan), stair core (dog-leg stair in an enclosed well), service
                                tunnel (routed corridor with trays, pipes, lamps, chainage), plain hall
                                (stand-in for the plant room)
      area_builder.gd           AreaBuilder: mesh, collision, fixtures, exits, breaker box, terminal placeholder
    rendering/
      building_surface.gdshader procedural wall, floor and ceiling surfaces
    map/
      area_map.gd               AreaMap: draws an AreaLayout as a plan image
      building_map.gd           BuildingMap: draws one level of a BuildingPlan
      building_viewer.tscn      building plan viewer, level by level (F6, or
                                `godot --path . res://source/map/building_viewer.tscn -- --seed=N [--output=PATH]`)
      map_viewer.tscn           plan viewer (F6 in the editor, or
                                `godot --path . res://source/map/map_viewer.tscn -- --seed=N [--output=PATH]`)
    player/
      player.gd                 Player: first-person controller; terminal use (E, Escape)
    terminal/
      terminal.gd               Terminal: model, screen viewport, console, interpreter; live only near the player
    console/
      console.gd                Console: TERMINAL II's console, adapted
      command_interpreter.gd    CommandInterpreter: HELP, CLS, STATUS, ORDERS
    display/                    TERMINAL II's display pipeline, unchanged
    system/
      settings.gd               Settings autoload: display and output settings
  data/
    fonts/                      IBM font ROM images and sources (SOURCES.md)
    display/phosphor.json       phosphor emission colours
  tools/
    convert_font.py, derive_phosphor.py   from TERMINAL II
  tests/
    generation_test.gd          headless: area layouts (maze, control suite)
    building_plan_test.gd       headless: building plan rules over 200 seeds
    building_areas_test.gd      headless: every area's interior fits its footprint and reaches its doorways
    stair_climb_test.tscn       walks up and down a stair core with physics (`godot --headless --path .
                                res://tests/stair_climb_test.tscn -- --seed=N`)
                                (`godot --headless --path . -s res://tests/generation_test.gd`)
    screenshot.tscn             renders and saves a screenshot
                                (`godot --path . res://tests/screenshot.tscn -- --seed=N --output=PATH --yaw=DEGREES`)
  docs/
    design_specification.md   this document
    naming_conventions.md     vocabulary and form of every name and string
    area_design.md            questions and answers on the building's areas (in discussion)
```

## 7. Open items

| # | Item |
|---|---|
| 1 | Goal: whether an ending is added later |
| 2 | Work: decided (§2.2): work orders, their arrival, form, completion and count. Still open: retrieval requests from outside |
| 3 | Elements shared with TERMINAL and TERMINAL II, beyond terminal interaction |
| 4 | Setting: the archive holds everything, under one defunct agency (§2.2.1, decided). Still open: where data sent out goes; the full list of file kinds and their naming schemes |
| 5 | Whether the player can enter a seed; cell size; room size limits |
| 6 | Size of the building; number of areas and levels. The building is to be very large |
| 7 | Terminals: remaining special terminals; the set of applications is decided (§4.2), more may be added; how much the base terminal reveals about locations |
| 8 | Designation scheme: decided (§4.1). Still open: terminal placement rules; number of terminals |
| 10 | Visual style, lighting, sound |
| 11 | Hazards: decided (§2.4): sizes, durations, warnings, gas exposure, death. Still open: further hazards |
| 12 | Saving: decided (§2.2.4, rule 5) |
| 13 | Areas: what distinguishes them; which areas must be on a different level |
| 14 | Connections: proportions of each type; number of levels |
| 15 | Lighting: effects of darkness beyond visibility; proportion of dark areas |
| 16 | Wayfinding: how many areas have signs or strips; whether strips glow in dark areas; destination names |
| 17 | Power: answered — supply, loads, release files and run-up of units (§2.2, §2.3). Still open: the scheme by which release file names are scrambled |
| 18 | Storyteller: decided (§2.5): tension model, escalation, warning signs, not seeded |
| 19 | Transfers: decided (§2.2.2): the switched network needs power at source, destination and a transmission room; a broken transfer restarts |
| 20 | Equipment: decided (§2.2.4): 1970s classes, their rates and capacities, file sizes |
| 21 | Data: total size; how files and sets are named and catalogued; consequences of moving rather than copying |
| 22 | Portable drives: number, capacity, interface |
