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

## 2. Open questions

| # | Question |
|---|---|
| 1 | Required count of each kind; number of additional slots (§1.3) |
| 2 | Number of areas and levels; target time to cross the building (§1.4) |
| 3 | Size range for each kind (§1.5) |
| 4 | Fittings for each kind (§1.6) |
| 5 | Whether some kinds start without power, or dark |
| 6 | Which carving method each kind uses |
