class_name ArchiveNames
extends RefCounted
## The archive's files: everything one defunct agency took in (design specification section
## 2.2.1). Each kind of record has its own naming scheme, written as IBM data set names: qualifiers
## of up to eight letters and digits, joined by full stops, 44 characters at most.
##
## A terminal holds a few series, each a run of numbered parts of one record (a census schedule, a
## company's payroll, a station's seismograph days). Each series carries an accession number,
## unique to the terminal and the series' place on it, so no two files anywhere share a name.

## Each scheme: qualifiers before the accession number (a list of choices or a pattern, "#" a
## digit), the part qualifier's pattern, the size range of a part in bytes, and the most parts.
const COMPANIES := ["ARGUSMAR", "BELMARK", "CORVANE", "DUNSTAN", "FENWICK", "GALTREE", "HARROWAY", "IRONVALE",
	"JUNIPER", "KESSLER", "LOWMARSH", "MORRELL", "NETHERBY", "OAKSHOTT", "PRENTICE", "QUILLON"]
const CODE_NAMES := ["KESTREL", "LANTERN", "MERIDIAN", "NIGHTJAR", "OSPREY", "PALISADE", "QUARRY", "RAVELIN",
	"SEXTANT", "TALISMAN", "UMBRA", "VESPER", "WARDEN", "CINDER", "HALBERD", "GLASSMAN"]
const SATELLITES := ["AURIGA", "BOREAS", "CYGNET", "DRACO", "ELARA", "FORNAX", "GEMMA", "HYDRUS"]
const KB := 1024
const MB := 1024 * 1024
const SCHEMES := [
	{"stem": [["CENSUS"], ["Y1950", "Y1960", "Y1970"], "REGION##", ["SCHEDA", "SCHEDB", "SCHEDC", "SCHEDD", "SCHEDE"]], "part": "PART###", "size": [200 * KB, 8 * MB], "parts": 400},
	{"stem": [["TAX"], ["LEDGER"], "Y19##", "DIST###"], "part": "VOL###", "size": [50 * KB, 2 * MB], "parts": 300},
	{"stem": [["LANDREG"], "CTY###", ["PARCELS", "TITLES", "SURVEYS"]], "part": "SHEET###", "size": [20 * KB, 1 * MB], "parts": 900},
	{"stem": [["COURT"], "CIRC##", ["TRANSCR", "DOCKET", "RULINGS"], "Y19##"], "part": "CASE####", "size": [30 * KB, 3 * MB], "parts": 600},
	{"stem": [COMPANIES, ["PAYROLL", "CLAIMS", "MANIFEST", "DRAWINGS", "LEDGER", "INVOICES", "PERSONNL"], "Y19##"], "part": "PART###", "size": [100 * KB, 20 * MB], "parts": 250},
	{"stem": ["STN####", ["SEISMIC", "WEATHER", "TIDAL", "MAGNETIC"], "Y19##"], "part": "D###", "size": [2 * MB, 60 * MB], "parts": 365},
	{"stem": [["SAT"], SATELLITES, ["DOWNLINK", "TELEMTRY"]], "part": "REV#####", "size": [10 * MB, 150 * MB], "parts": 500},
	{"stem": [["PROJ"], CODE_NAMES, "ANNEX#"], "part": "ROLL##", "size": [50 * KB, 5 * MB], "parts": 99},
	{"stem": ["HOSP###", ["ADMISSN", "DISCHRG", "CASENOTE"], "Y19##"], "part": "WEEK##", "size": [30 * KB, 1 * MB], "parts": 52},
	{"stem": [["VOTERS"], "WARD###", "Y19##"], "part": "PAGE####", "size": [10 * KB, 500 * KB], "parts": 900},
	{"stem": [["PATENTS"], "CLASS###"], "part": "P#######", "size": [100 * KB, 4 * MB], "parts": 400},
	{"stem": [["MAPS"], "SERIES#", "SHEET###"], "part": "REV##", "size": [1 * MB, 30 * MB], "parts": 40},
	{"stem": [["CUSTOMS"], "PORT##", ["DECLS", "MANIFEST", "SEIZURES"], "Y19##"], "part": "LOT###", "size": [50 * KB, 3 * MB], "parts": 500},
	{"stem": [["RAIL"], "DIV##", ["TIMETBL", "WAYBILLS", "ROSTERS"]], "part": "ED###", "size": [20 * KB, 800 * KB], "parts": 300},
	{"stem": [["POSTAL"], ["ROUTES", "REGISTER", "DEADLTR"], "REGION##"], "part": "PART###", "size": [20 * KB, 2 * MB], "parts": 300},
	{"stem": [["UNIV"], "CAMPUS##", ["ENROL", "GRADES", "THESES"], "Y19##"], "part": "PART###", "size": [40 * KB, 6 * MB], "parts": 300},
	{"stem": [["LIBRARY"], ["CATALOG", "ACCESSN"], "SECT###"], "part": "CARD####", "size": [5 * KB, 200 * KB], "parts": 900},
	{"stem": [["METEO"], ["CHARTS", "SOUNDING", "RADAR"], "Y19##"], "part": "DAY###", "size": [500 * KB, 25 * MB], "parts": 365},
]
## Chance that a project file's code name is redacted.
const REDACTED_CHANCE := 0.2
const PROJECT_SCHEME := 7


## Files for one terminal: series after series until the terminal is as full as its fill range
## says. `serial` is unique to the terminal (its number, for a storage terminal).
static func fill(seed_value: int, capacity: int, fill_range: Vector2, serial: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var target := int(capacity * rng.randf_range(fill_range.x, fill_range.y))
	var names := PackedStringArray()
	var sizes := PackedInt64Array()
	var used := 0
	var series := 0
	while series < 64 and target - used >= 5 * KB:
		var scheme: Dictionary = SCHEMES[rng.randi_range(0, SCHEMES.size() - 1)]
		var low: int = scheme["size"][0]
		var high: int = scheme["size"][1]
		if target - used < low:
			# Too little room left for this kind; try another, but not for ever.
			series += 1
			continue
		var stem := _stem(rng, scheme)
		var accession := "A%05d" % (((serial * 64 + series) * 7919) % 100000)
		var parts := rng.randi_range(maxi(1, scheme["parts"] / 10), scheme["parts"])
		for part in parts:
			var room := target - used
			if room < low:
				break
			var size := mini(int(exp(rng.randf_range(log(low), log(high)))), room)
			names.append("%s.%s.%s" % [stem, accession, _pattern(rng, scheme["part"], part + 1)])
			sizes.append(size)
			used += size
		series += 1
	return {"names": names, "sizes": sizes}


static func _stem(rng: RandomNumberGenerator, scheme: Dictionary) -> String:
	var qualifiers := PackedStringArray()
	for entry: Variant in scheme["stem"]:
		if entry is Array:
			qualifiers.append(entry[rng.randi_range(0, entry.size() - 1)])
		else:
			qualifiers.append(_pattern(rng, entry, -1))
	if qualifiers[0] == "PROJ" and rng.randf() < REDACTED_CHANCE:
		qualifiers[1] = "XXXXXXXX"
	return ".".join(qualifiers)


## A qualifier from its pattern: each "#" a digit. Where `number` is given, the digits spell it
## (a part number); otherwise they are random, and a year pattern ("Y19##") stays within 1940-1972.
static func _pattern(rng: RandomNumberGenerator, pattern: String, number: int) -> String:
	var digits := pattern.count("#")
	var prefix := pattern.left(pattern.length() - digits)
	if number >= 0:
		return prefix + str(number).pad_zeros(digits)
	if prefix == "Y19":
		return "Y19%02d" % rng.randi_range(40, 72)
	return prefix + str(rng.randi_range(1, int(pow(10, digits)) - 1)).pad_zeros(digits)
