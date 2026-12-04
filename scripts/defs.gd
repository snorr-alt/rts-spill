class_name Defs
## Alle tall for enheter, bygninger og tidsaldre samlet på ett sted, så det er lett å justere balansen.
## Kostnad er en ordbok med ressurser. Tid er i sekunder. Rekkevidde er i ruter (0 = nærkamp).
##
## Enhetsklasser og styrketrekanten (som i Age of Empires):
##   bueskytter ("arch") slår fotfolk ("inf"), rytter ("cav") slår bueskytter, spydmann slår rytter.
## «armor» tar av for nærkampslag, «parmor» for piler. «bonus» er ekstra skade mot en klasse.

const POP_MAX := 200
const RES_ORDER := ["wood", "food", "gold", "stone"]
const RES_NAMES := {"wood": "Tre", "food": "Mat", "gold": "Gull", "stone": "Stein"}

const AGES := ["Mørketid", "Føydaltid", "Borgtid"]

const UNITS := {
	"worker": {
		"name": "Arbeider", "class": "worker", "cost": {"food": 50}, "time": 10.0, "age": 0,
		"hp": 25, "atk": 3, "range": 0.0, "cooldown": 1.5, "armor": 0, "parmor": 0, "speed": 80.0, "sight": 5.0,
		"vs_building": 1.0, "bonus": {},
	},
	"sword": {
		"name": "Sverdmann", "class": "inf", "cost": {"food": 60, "gold": 20}, "time": 13.0, "age": 0,
		"hp": 45, "atk": 6, "range": 0.0, "cooldown": 1.2, "armor": 1, "parmor": 1, "speed": 72.0, "sight": 6.0,
		"vs_building": 2.0, "bonus": {},
	},
	"spear": {
		"name": "Spydmann", "class": "inf", "cost": {"food": 35, "wood": 25}, "time": 11.0, "age": 1,
		"hp": 45, "atk": 3, "range": 0.0, "cooldown": 1.5, "armor": 0, "parmor": 0, "speed": 74.0, "sight": 6.0,
		"vs_building": 1.0, "bonus": {"cav": 12},
	},
	"archer": {
		"name": "Bueskytter", "class": "arch", "cost": {"wood": 25, "gold": 45}, "time": 13.0, "age": 1,
		"hp": 30, "atk": 4, "range": 4.5, "cooldown": 1.6, "armor": 0, "parmor": 0, "speed": 80.0, "sight": 7.0,
		"vs_building": 0.4, "bonus": {"inf": 2},
	},
	"scout": {
		"name": "Speider", "class": "cav", "cost": {"food": 80}, "time": 15.0, "age": 1,
		"hp": 45, "atk": 4, "range": 0.0, "cooldown": 1.5, "armor": 0, "parmor": 2, "speed": 125.0, "sight": 10.0,
		"vs_building": 0.5, "bonus": {"arch": 3},
	},
	"knight": {
		"name": "Ridder", "class": "cav", "cost": {"food": 60, "gold": 75}, "time": 22.0, "age": 1,
		"hp": 100, "atk": 10, "range": 0.0, "cooldown": 1.8, "armor": 2, "parmor": 2, "speed": 105.0, "sight": 6.0,
		"vs_building": 1.0, "bonus": {"arch": 4},
	},
	# Oppgraderte utgaver (borgtid). Trenes ikke direkte: forskningen gjør om alle av typen.
	"longsword": {
		"name": "Langsverdmann", "class": "inf", "cost": {"food": 60, "gold": 20}, "time": 13.0, "age": 2,
		"hp": 60, "atk": 9, "range": 0.0, "cooldown": 1.2, "armor": 1, "parmor": 1, "speed": 72.0, "sight": 6.0,
		"vs_building": 2.0, "bonus": {},
	},
	"crossbow": {
		"name": "Armbrøstskytter", "class": "arch", "cost": {"wood": 25, "gold": 45}, "time": 13.0, "age": 2,
		"hp": 35, "atk": 5, "range": 5.0, "cooldown": 1.6, "armor": 0, "parmor": 0, "speed": 80.0, "sight": 8.0,
		"vs_building": 0.4, "bonus": {"inf": 3},
	},
	"ram": {
		"name": "Rambukk", "class": "siege", "cost": {"wood": 160, "gold": 75}, "time": 30.0, "age": 2,
		"hp": 175, "atk": 2, "range": 0.0, "cooldown": 3.0, "armor": 0, "parmor": 25, "speed": 45.0, "sight": 4.0,
		"vs_building": 22.0, "bonus": {}, "only_buildings": true,
	},
	"heavyknight": {
		"name": "Tung ridder", "class": "cav", "cost": {"food": 60, "gold": 75}, "time": 22.0, "age": 2,
		"hp": 120, "atk": 12, "range": 0.0, "cooldown": 1.8, "armor": 2, "parmor": 2, "speed": 105.0, "sight": 6.0,
		"vs_building": 1.0, "bonus": {"arch": 5},
	},
}

## Forskning. Settes i kø i en bygning som en enhet, men bare når køen er tom.
## age: tidsalderen som trengs. needs: forskning som må være ferdig først.
## Virkninger:
##   gives_age   – ny tidsalder
##   stats       – {"classes": [...], "atk": 1, "armor": 1, "parmor": 1, "range": 1} legges til enhetene
##   upgrade     – [fra, til]: alle enheter av typen blir den nye (også de som finnes)
##   gather      – {"wood": 0.2} gir 20 % raskere samling
##   capacity    – arbeiderne bærer mer;  worker_speed – arbeiderne går fortere
##   farm_food   – gårdene gir mer mat
const TECHS := {
	"feudal": {"name": "Føydaltid", "cost": {"food": 500}, "time": 60.0, "age": 0, "gives_age": 1},
	"castle": {"name": "Borgtid", "cost": {"food": 800, "gold": 200}, "time": 80.0, "age": 1, "gives_age": 2},
	# Rådhuset
	"wheelbarrow": {"name": "Trillebår", "cost": {"food": 175, "wood": 50}, "time": 30.0, "age": 1,
		"capacity": 3, "worker_speed": 0.1, "info": "arbeidere bærer 3 mer og går 10 % fortere"},
	# Smia
	"melee_atk1": {"name": "Smiing", "cost": {"food": 150}, "time": 30.0, "age": 1,
		"stats": {"classes": ["inf", "cav"], "atk": 1}, "info": "+1 angrep for fotfolk og ryttere"},
	"melee_atk2": {"name": "Jernstøping", "cost": {"food": 220, "gold": 120}, "time": 45.0, "age": 2, "needs": "melee_atk1",
		"stats": {"classes": ["inf", "cav"], "atk": 1}, "info": "+1 angrep for fotfolk og ryttere"},
	"inf_armor1": {"name": "Skjellbrynje", "cost": {"food": 100}, "time": 30.0, "age": 1,
		"stats": {"classes": ["inf"], "armor": 1, "parmor": 1}, "info": "+1 rustning for fotfolk"},
	"inf_armor2": {"name": "Ringbrynje", "cost": {"food": 200, "gold": 100}, "time": 45.0, "age": 2, "needs": "inf_armor1",
		"stats": {"classes": ["inf"], "armor": 1, "parmor": 1}, "info": "+1 rustning for fotfolk"},
	"arch_atk1": {"name": "Fjærpiler", "cost": {"food": 100, "gold": 50}, "time": 30.0, "age": 1,
		"stats": {"classes": ["arch"], "atk": 1, "range": 1}, "info": "+1 angrep og rekkevidde for bueskyttere"},
	"arch_atk2": {"name": "Spisse piler", "cost": {"food": 200, "gold": 100}, "time": 45.0, "age": 2, "needs": "arch_atk1",
		"stats": {"classes": ["arch"], "atk": 1, "range": 1}, "info": "+1 angrep og rekkevidde for bueskyttere"},
	"cav_armor1": {"name": "Skjellbarding", "cost": {"food": 150}, "time": 30.0, "age": 1,
		"stats": {"classes": ["cav"], "armor": 1, "parmor": 1}, "info": "+1 rustning for ryttere"},
	"cav_armor2": {"name": "Ringbarding", "cost": {"food": 250, "gold": 150}, "time": 45.0, "age": 2, "needs": "cav_armor1",
		"stats": {"classes": ["cav"], "armor": 1, "parmor": 1}, "info": "+1 rustning for ryttere"},
	# Økonomi
	"double_axe": {"name": "Dobbeløks", "cost": {"food": 100, "wood": 50}, "time": 25.0, "age": 1,
		"gather": {"wood": 0.2}, "info": "20 % raskere vedhogst"},
	"bow_saw": {"name": "Buesag", "cost": {"food": 150, "wood": 100}, "time": 40.0, "age": 2, "needs": "double_axe",
		"gather": {"wood": 0.2}, "info": "20 % raskere vedhogst"},
	"gold_mining": {"name": "Gullgruvedrift", "cost": {"food": 100, "wood": 75}, "time": 30.0, "age": 1,
		"gather": {"gold": 0.15}, "info": "15 % raskere gullgraving"},
	"stone_mining": {"name": "Steinbrudd", "cost": {"food": 100, "wood": 75}, "time": 30.0, "age": 1,
		"gather": {"stone": 0.15}, "info": "15 % raskere steinhogging"},
	"horse_collar": {"name": "Hestesele", "cost": {"food": 75, "wood": 75}, "time": 20.0, "age": 1,
		"farm_food": 75, "info": "gårdene gir 75 mer mat"},
	"heavy_plow": {"name": "Tung plog", "cost": {"food": 125, "wood": 125}, "time": 40.0, "age": 2, "needs": "horse_collar",
		"farm_food": 125, "gather": {"food": 0.1}, "info": "gårdene gir 125 mer mat, 10 % raskere matsanking"},
	# Enhetsoppgraderinger (borgtid)
	"up_longsword": {"name": "Langsverd", "cost": {"food": 200, "gold": 65}, "time": 45.0, "age": 2,
		"upgrade": ["sword", "longsword"], "info": "sverdmenn blir langsverdmenn"},
	"up_crossbow": {"name": "Armbrøst", "cost": {"food": 125, "gold": 75}, "time": 35.0, "age": 2,
		"upgrade": ["archer", "crossbow"], "info": "bueskyttere blir armbrøstskyttere"},
	"up_heavyknight": {"name": "Tung ridder", "cost": {"food": 300, "gold": 200}, "time": 60.0, "age": 2,
		"upgrade": ["knight", "heavyknight"], "info": "riddere blir tunge riddere"},
}

## drop: hvilke ressurser som kan leveres der. walkable: kan gås over (gården).
## requires: bygninger som må stå ferdig først. age: tidsalderen som trengs.
const BUILDINGS := {
	"town": {"name": "Rådhus", "size": 3, "hp": 2400, "cost": {}, "time": 60.0, "pop": 5, "age": 0, "sight": 8.0,
		"trains": ["worker", "wheelbarrow", "feudal", "castle"], "drop": ["wood", "food", "gold", "stone"]},
	"house": {"name": "Hus", "size": 2, "hp": 550, "cost": {"wood": 25}, "time": 15.0, "pop": 5, "age": 0, "trains": []},
	"lumber": {"name": "Sagbruk", "size": 2, "hp": 600, "cost": {"wood": 100}, "time": 20.0, "pop": 0, "age": 0,
		"trains": ["double_axe", "bow_saw"], "drop": ["wood"]},
	"mining": {"name": "Gruveleir", "size": 2, "hp": 600, "cost": {"wood": 100}, "time": 20.0, "pop": 0, "age": 0,
		"trains": ["gold_mining", "stone_mining"], "drop": ["gold", "stone"]},
	"mill": {"name": "Mølle", "size": 2, "hp": 600, "cost": {"wood": 100}, "time": 20.0, "pop": 0, "age": 0,
		"trains": ["horse_collar", "heavy_plow"], "drop": ["food"]},
	"farm": {"name": "Gård", "size": 2, "hp": 300, "cost": {"wood": 60}, "time": 10.0, "pop": 0, "age": 0,
		"trains": [], "walkable": true, "food": 250, "sow_time": 15.0, "requires": ["mill"]},
	"barracks": {"name": "Brakker", "size": 3, "hp": 1200, "cost": {"wood": 175}, "time": 35.0, "pop": 0, "age": 0,
		"trains": ["sword", "spear", "up_longsword"]},
	"range": {"name": "Skytebane", "size": 3, "hp": 1200, "cost": {"wood": 175}, "time": 35.0, "pop": 0, "age": 1,
		"trains": ["archer", "up_crossbow"], "requires": ["barracks"]},
	"stable": {"name": "Stall", "size": 3, "hp": 1200, "cost": {"wood": 175}, "time": 35.0, "pop": 0, "age": 1,
		"trains": ["scout", "knight", "up_heavyknight"], "requires": ["barracks"]},
	"smithy": {"name": "Smie", "size": 3, "hp": 1200, "cost": {"wood": 150}, "time": 35.0, "pop": 0, "age": 1,
		"trains": ["melee_atk1", "inf_armor1", "arch_atk1", "cav_armor1", "melee_atk2", "inf_armor2", "arch_atk2", "cav_armor2"]},
	"tower": {"name": "Tårn", "size": 1, "hp": 700, "cost": {"wood": 25, "stone": 125}, "time": 40.0, "pop": 0, "age": 1,
		"trains": [], "atk": 5, "range": 7.0, "cooldown": 2.0, "sight": 9.0, "bonus": {}, "arrows": 1, "damage_taken": 0.8},
	"workshop": {"name": "Verksted", "size": 3, "hp": 1200, "cost": {"wood": 200}, "time": 40.0, "pop": 0, "age": 2,
		"trains": ["ram"]},
	# Mur og port er én rute hver. Muren bygges som en linje fra et startpunkt til et sluttpunkt.
	"palisade": {"name": "Palisade", "size": 1, "hp": 250, "cost": {"wood": 2}, "time": 5.0, "pop": 0, "age": 0,
		"trains": [], "wall": true, "sight": 1.0},
	"stonewall": {"name": "Steinmur", "size": 1, "hp": 1800, "cost": {"stone": 5}, "time": 8.0, "pop": 0, "age": 1,
		"trains": [], "wall": true, "sight": 1.0, "damage_taken": 0.6},
	"gate": {"name": "Port", "size": 1, "hp": 1200, "cost": {"wood": 25}, "time": 15.0, "pop": 0, "age": 0,
		"trains": [], "wall": true, "gate": true, "sight": 2.0, "damage_taken": 0.7},
	"castle": {"name": "Borg", "size": 4, "hp": 4800, "cost": {"stone": 650}, "time": 120.0, "pop": 20, "age": 2,
		"trains": [], "atk": 8, "range": 8.0, "cooldown": 2.0, "sight": 10.0, "bonus": {}, "arrows": 3, "damage_taken": 0.5},
}
## Byggemenyen har to sider, i denne rekkefølgen
const BUILD_ECO := ["house", "lumber", "mining", "mill", "farm"]
const BUILD_MIL := ["barracks", "range", "stable", "smithy", "workshop"]
const BUILD_DEF := ["palisade", "stonewall", "gate", "tower", "castle"]
const BUILD_PAGES := [["Økonomi", BUILD_ECO], ["Militært", BUILD_MIL], ["Forsvar", BUILD_DEF]]
## Lengste mur som kan legges i én omgang (ruter)
const WALL_MAX := 40
## En ny tidsalder krever to ulike av disse bygningene fra tidsalderen før (som i Age of Empires II)
const AGE_NEEDS := [[], ["lumber", "mining", "mill", "barracks"], ["range", "stable", "smithy"]]

const TEAM_COLORS := [Color(0.20, 0.42, 0.92), Color(0.88, 0.20, 0.18)]
const TEAM_NAMES := ["Blå", "Rød"]

## Vanskelighetsgrader for fiende-AI-en
## gather: samlefart, first_attack: sekunder før første angrep, wave: soldater i første bølge
## (øker med 2 for hver bølge), extra: hvor mange flere soldater enn bølgen den holder hjemme,
## workers: maks arbeidere, mil_workers: arbeidere før den begynner med soldater,
## feudal_workers: arbeidere før den går opp i føydaltid, towers: tårn den bygger,
## castle_age: om den går opp i borgtid, castles: borger den bygger,
## walls: "none", "front" (mur mot fienden) eller "ring" (mur rundt hele basen), rams: maks rambukker
const DIFFICULTY := [
	{"name": "Lett", "gather": 0.8, "first_attack": 540.0, "wave": 3, "extra": 1, "workers": 16, "mil_workers": 10,
		"barracks": 1, "feudal_workers": 14, "towers": 0, "stable": false, "castle_age": false, "castles": 0, "walls": "none", "rams": 0},
	{"name": "Normal", "gather": 1.0, "first_attack": 420.0, "wave": 5, "extra": 3, "workers": 22, "mil_workers": 12,
		"barracks": 1, "feudal_workers": 16, "towers": 1, "stable": true, "castle_age": true, "castles": 1, "walls": "front", "rams": 2},
	{"name": "Vanskelig", "gather": 1.2, "first_attack": 300.0, "wave": 7, "extra": 6, "workers": 26, "mil_workers": 12,
		"barracks": 2, "feudal_workers": 16, "towers": 2, "stable": true, "castle_age": true, "castles": 1, "walls": "ring", "rams": 3},
]


static func cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: String in RES_ORDER:
		if cost.has(k):
			parts.append("%d %s" % [cost[k], RES_NAMES[k].to_lower()])
	return ", ".join(parts)


## Enhet eller forskning – samme oppslag for begge, så bygningskøen kan holde begge deler
static func item(id: String) -> Dictionary:
	return UNITS[id] if UNITS.has(id) else TECHS[id]


static func is_tech(id: String) -> bool:
	return TECHS.has(id)


## Skade fra en angriper (enhet eller tårn) mot en enhet: angrep + bonus – rustning, minst 1
static func damage(attacker: Dictionary, target: Dictionary) -> float:
	# Bygninger som skyter (tårn, borg) har ingen klasse
	var atk: float = attacker.atk + attacker.get("bonus", {}).get(target["class"], 0)
	var arm: float = target.parmor if attacker.get("range", 0.0) > 0.0 else target.armor
	return maxf(1.0, atk - arm)
