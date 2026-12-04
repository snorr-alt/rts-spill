class_name Player
extends RefCounted
## Én spiller (lag): ressurser, enheter og bygninger. Lag 0 er deg, lag 1 er fienden.

var team := 0
var color := Color.WHITE
var is_ai := false
var res := {"wood": 200, "food": 200, "gold": 100, "stone": 200}
var units: Array[Unit] = []
var buildings: Array[Building] = []
var gather_mult := 1.0
var defeated := false
var age := 0  # 0 = mørketid, 1 = føydaltid, 2 = borgtid
var techs := {}  # ferdig forskning: id -> true
## Statistikk (brukes i testen og på sluttskjermen). «types» teller trente enheter per type.
var stats := {"gathered": 0, "trained": 0, "built": 0, "kills": 0, "lost": 0, "types": {}, "built_types": {}}


func _init(t: int) -> void:
	team = t
	color = Defs.TEAM_COLORS[t]


func can_afford(cost: Dictionary) -> bool:
	for k: String in cost:
		if res[k] < cost[k]:
			return false
	return true


func pay(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for k: String in cost:
		res[k] -= cost[k]
	return true


func refund(cost: Dictionary) -> void:
	for k: String in cost:
		res[k] += cost[k]


func pop() -> int:
	return units.size()


## Folk som er under trening teller også, så du ikke kan sette flere i kø enn det er plass til
func pop_with_queue() -> int:
	var n := units.size()
	for b in buildings:
		for q in b.queue:
			if not Defs.is_tech(q):
				n += 1
	return n


func pop_cap() -> int:
	var cap := 0
	for b in buildings:
		if b.complete:
			cap += b.def.pop
	return mini(cap, Defs.POP_MAX)


func town() -> Building:
	for b in buildings:
		if b.type == "town":
			return b
	return null


func count_units(type: String) -> int:
	var n := 0
	for u in units:
		if u.type == type:
			n += 1
	return n


func count_buildings(type: String, include_unfinished := true) -> int:
	var n := 0
	for b in buildings:
		if b.type == type and (include_unfinished or b.complete):
			n += 1
	return n


func military() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in units:
		if u.type != "worker":
			out.append(u)
	return out


func workers() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in units:
		if u.type == "worker":
			out.append(u)
	return out


func has_complete(type: String) -> bool:
	for b in buildings:
		if b.type == type and b.complete and not b.dead:
			return true
	return false


## Hvorfor en bygning ikke kan bygges ennå ("" hvis den kan)
func build_block_reason(type: String) -> String:
	var d: Dictionary = Defs.BUILDINGS[type]
	if age < d.age:
		return Defs.AGES[d.age]
	for need: String in d.get("requires", []):
		if not has_complete(need):
			return "Krever " + Defs.BUILDINGS[need].name.to_lower()
	return ""


## Er tidsalderen allerede forsket på eller i kø?
func researching(tech: String) -> bool:
	for b in buildings:
		if tech in b.queue:
			return true
	return false


## Hvorfor føydaltid ikke kan forskes ennå ("" hvis den kan)
func feudal_block_reason() -> String:
	return tech_block_reason("feudal")


## Hvorfor en forskning ikke kan startes ennå ("" hvis den kan)
func tech_block_reason(id: String) -> String:
	var t: Dictionary = Defs.TECHS[id]
	if techs.has(id):
		return "Ferdig"
	if researching(id):
		return "Forskes"
	if t.has("gives_age"):
		if age >= t.gives_age:
			return "Ferdig"
		if age < t.gives_age - 1:
			return Defs.AGES[t.gives_age - 1]
		var needs: Array = Defs.AGE_NEEDS[t.gives_age]
		var kinds := 0
		var names: PackedStringArray = []
		for b: String in needs:
			names.append(Defs.BUILDINGS[b].name.to_lower())
			if has_complete(b):
				kinds += 1
		if kinds < 2:
			return "Krever 2 av: " + ", ".join(names)
		return ""
	if age < t.age:
		return Defs.AGES[t.age]
	if t.has("needs") and not techs.has(t.needs):
		return "Krever " + Defs.TECHS[t.needs].name.to_lower()
	return ""


# ------------------------------------------------------------------ oppgraderinger

## Hvilken enhet en type er blitt etter oppgraderinger (sverdmann → langsverdmann osv.)
func unit_form(type: String) -> String:
	var t := type
	for id: String in techs:
		var up = Defs.TECHS[id].get("upgrade")
		if up != null and up[0] == t:
			t = up[1]
	return t


## Statistikken til en enhetstype for denne spilleren, med alle oppgraderinger
func unit_stats(type: String) -> Dictionary:
	var d: Dictionary = Defs.UNITS[unit_form(type)].duplicate(true)
	for id: String in techs:
		var t: Dictionary = Defs.TECHS[id]
		var st = t.get("stats")
		if st != null and d["class"] in st.classes:
			for k: String in ["atk", "armor", "parmor", "range"]:
				if st.has(k) and (k != "range" or d.range > 0.0):
					d[k] += st[k]
		if type == "worker" and t.has("worker_speed"):
			d.speed *= 1.0 + t.worker_speed
	return d


## Samlefart for en ressurs: vanskelighetsgrad × forskning
func gather_rate(kind: String) -> float:
	var m := gather_mult
	for id: String in techs:
		var g = Defs.TECHS[id].get("gather")
		if g != null and g.has(kind):
			m *= 1.0 + g[kind]
	return m


func carry_capacity() -> int:
	var c := 10
	for id: String in techs:
		c += Defs.TECHS[id].get("capacity", 0)
	return c


func farm_food() -> int:
	var f: int = Defs.BUILDINGS.farm.food
	for id: String in techs:
		f += Defs.TECHS[id].get("farm_food", 0)
	return f


func count_class(cls: String) -> int:
	var n := 0
	for u in units:
		if u.def["class"] == cls:
			n += 1
	return n
