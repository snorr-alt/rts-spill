class_name AIController
extends Node
## Datamotstanderen. Tenker én gang i sekundet:
##  1. økonomi: setter ledige arbeidere på den ressursen det mangler mest folk på, trener arbeidere
##  2. bygger hus før folketallet er fullt, sagbruk/gruveleir/mølle ved ressursene, gårder når
##     bærene tar slutt, og brakker når økonomien er i gang
##  3. går opp i føydaltid og bygger skytebane, stall og tårn
##  4. trener soldater som slår det motstanderen har (styrketrekanten), men aldri flere enn
##     neste bølge pluss en hjemmestyrke
##  5. forsvarer basen når den blir angrepet (arbeiderne hjelper til hvis det ikke finnes soldater)
##  6. angriper i bølger som blir større for hver gang
##  7. forsker: trillebår, økonomi, smie og enhetsoppgraderinger, og går opp i borgtid
## Med fog of war vet AI-en bare det den selv har sett (fiendens bygninger den har oppdaget og
## soldatene den ser). Før den har funnet deg, gjetter den på motsatt side av kartet.
## Vanskelighetsgraden styrer samlefart, når første angrep kommer, bølgestørrelse og antall arbeidere.

const BASE_RADIUS := 14.0 * GameMap.TILE

var main: Main
var player: Player
var diff: Dictionary
var wave_size := 5
var next_attack := 360.0
var waves_sent := 0
var attacking: Array[Unit] = []

var _think_t := 0.0
var _threat_pos := Vector2.INF
var _threat_t := -100.0
var _rebalance_t := 0.0
var _camp_t := 20.0


func _init(m: Main, p: Player, d: Dictionary) -> void:
	main = m
	player = p
	diff = d
	wave_size = d.wave
	next_attack = d.first_attack
	_think_t = randf()


func _process(delta: float) -> void:
	_think_t -= delta
	if _think_t > 0.0:
		return
	_think_t = 1.0
	if player.defeated or main.game_over:
		return
	_remember_enemies()
	_economy()
	_build()
	_walls()
	_research()
	_military()
	_defend()
	_attack()


func on_attacked(_target: Node2D, from: Node2D) -> void:
	_threat_pos = from.position
	_threat_t = main.game_time


# ---------------------------------------------------------------- økonomi

func _targets() -> Dictionary:
	var t := {"food": 0.5, "wood": 0.42, "gold": 0.08, "stone": 0.0}
	if player.count_buildings("barracks", true) > 0 or player.age >= 1:
		t = {"food": 0.42, "wood": 0.28, "gold": 0.3, "stone": 0.0}
	# Litt stein når den skal bygge tårn, mer når den skal bygge borg
	if player.age >= 1 and player.count_buildings("tower") < diff.towers and player.res.stone < 150:
		t.stone = 0.08
		t.wood -= 0.08
	if player.age >= 1 and diff.castle_age and player.count_buildings("castle") < diff.castles and player.res.stone < 650:
		t.stone = 0.14
		t.food -= 0.06
		t.wood -= 0.08
	return t


func _economy() -> void:
	var workers := player.workers()
	var counts := {"food": 0, "wood": 0, "gold": 0, "stone": 0}
	for u in workers:
		var w := u as Worker
		if w.is_gathering():
			counts[w.kind] += 1
	var targets := _targets()
	for u in workers:
		var w := u as Worker
		if not w.is_idle():
			continue
		var kind := _most_needed(counts, targets, workers.size())
		w.cmd_auto_gather(kind)
		counts[kind] += 1
	# Flytt en arbeider av og til hvis fordelingen har skjeve seg
	_rebalance_t -= 1.0
	if _rebalance_t <= 0.0:
		_rebalance_t = 15.0
		var need := _most_needed(counts, targets, workers.size())
		var too_many := ""
		var worst := 0.5
		for k: String in counts:
			var extra: float = counts[k] - targets[k] * workers.size()
			if extra > worst:
				worst = extra
				too_many = k
		if too_many != "" and too_many != need:
			for u in workers:
				var w := u as Worker
				if w.is_gathering() and w.kind == too_many:
					w.cmd_auto_gather(need)
					break
	var town := player.town()
	if town != null and town.queue.is_empty() and workers.size() < diff.workers and not _saving_for_age():
		town.train("worker")
	# Ny tidsalder når økonomien er stor nok
	if town != null and town.queue.is_empty():
		if player.age == 0 and workers.size() >= diff.feudal_workers:
			town.train("feudal")
		elif player.age == 1 and diff.castle_age and workers.size() >= diff.workers - 2:
			town.train("castle")


## Sparer den mat til føydaltid? Da trener den verken arbeidere eller soldater som koster mat.
## Bare maten holdes igjen (mangler den gull, hjelper det ikke å la være å bruke mat),
## og aldri når basen nylig er angrepet – da går forsvaret først.
func _saving_for_age() -> bool:
	if main.game_time - _threat_t < 30.0:
		return false
	var w := player.count_units("worker")
	if player.age == 0 and not player.researching("feudal"):
		return w >= diff.feudal_workers and player.res.food < 500
	if player.age == 1 and diff.castle_age and not player.researching("castle") and player.tech_block_reason("castle") == "":
		return w >= diff.workers - 2 and player.res.food < 800
	return false


func _most_needed(counts: Dictionary, targets: Dictionary, total: int) -> String:
	var best := "food"
	var best_gap := -INF
	for k: String in targets:
		if targets[k] <= 0.0:
			continue
		var gap: float = targets[k] * maxi(total, 1) - counts[k]
		if gap > best_gap:
			best_gap = gap
			best = k
	return best


# ---------------------------------------------------------------- bygging

func _build() -> void:
	var town := player.town()
	if town == null:
		return
	# Uferdig mur teller ikke – den bygges ved siden av alt annet
	var unfinished := 0
	for b in player.buildings:
		if not b.complete and not b.is_wall():
			unfinished += 1
	# Hus før det blir fullt
	var room := player.pop_cap() - player.pop_with_queue()
	var margin := 3 + 2 * player.count_buildings("barracks", false)
	if player.pop_cap() < Defs.POP_MAX and room <= margin and _unfinished_of("house") == 0:
		if player.can_afford(Defs.BUILDINGS.house.cost):
			_place("house", 1)
		return
	var wcount := player.count_units("worker")
	# Gårder kan bygges samtidig med andre ting
	if _farm_needed() and player.can_afford(Defs.BUILDINGS.farm.cost) and _unfinished_of("farm") == 0:
		_place_farm()
	if unfinished - _unfinished_of("farm") > 0:
		return
	# Leveringsplasser ved ressursene
	if wcount >= 5 and player.count_buildings("lumber") == 0 and player.can_afford(Defs.BUILDINGS.lumber.cost):
		_place_near_resource("lumber", GameMap.T.TREE)
		return
	if wcount >= 7 and player.count_buildings("mill") == 0 and player.can_afford(Defs.BUILDINGS.mill.cost):
		if not _place_near_resource("mill", GameMap.T.BERRY):
			_place("mill", 1)
		return
	var barracks := player.count_buildings("barracks", true)
	if barracks < diff.barracks and wcount >= 9 + barracks * 6 and player.can_afford(Defs.BUILDINGS.barracks.cost):
		_place("barracks", 3)
		return
	if wcount >= 10 and player.count_buildings("mining") == 0 and player.can_afford(Defs.BUILDINGS.mining.cost):
		_place_near_resource("mining", GameMap.T.GOLD)
		return
	# Nye leveringsplasser når ressursene har flyttet seg langt unna
	_camp_t -= 1.0
	if _camp_t <= 0.0:
		_camp_t = 25.0
		for pair in [["lumber", GameMap.T.TREE], ["mining", GameMap.T.GOLD]]:
			if player.count_buildings(pair[0]) < 4 and player.can_afford(Defs.BUILDINGS[pair[0]].cost) and _resource_far(pair[0], pair[1]):
				_place_near_resource(pair[0], pair[1])
				return
	if player.age < 1:
		return
	# Føydaltid: skytebane, stall og tårn
	if player.count_buildings("range") == 0 and player.can_afford(Defs.BUILDINGS.range.cost):
		_place("range", 2)
		return
	if diff.stable and player.count_buildings("stable") == 0 and player.can_afford(Defs.BUILDINGS.stable.cost):
		_place("stable", 2)
		return
	if player.count_buildings("smithy") == 0 and player.can_afford(Defs.BUILDINGS.smithy.cost):
		_place("smithy", 2)
		return
	if player.count_buildings("tower") < diff.towers and player.can_afford(Defs.BUILDINGS.tower.cost):
		_place("tower", 2)
		return
	if player.age >= 2 and player.count_buildings("castle") < diff.castles and player.can_afford(Defs.BUILDINGS.castle.cost):
		_place("castle", 4)
		return
	if player.age >= 2 and diff.rams > 0 and player.count_buildings("workshop") == 0 and player.can_afford(Defs.BUILDINGS.workshop.cost):
		_place("workshop", 2)
		return
	# Har den mye ubrukte ressurser, bygger den én brakke ekstra (ikke på lett)
	if diff.name != "Lett" and barracks < diff.barracks + 1 and player.res.food > 500 and player.res.gold > 300 and player.res.wood > 300:
		_place("barracks", 2)


## Trengs det flere gårder? Når bærene nær basen er borte, skal matsankerne ha hver sin gård.
func _farm_needed() -> bool:
	if not player.has_complete("mill"):
		return false
	var targets := _targets()
	var food_workers := int(round(targets.food * player.count_units("worker")))
	var town := player.town()
	if town == null:
		return false
	var berries := main.map.nearest_adjacent_tile(main.map.nearest_walkable(town.cell + Vector2i(1, 3)), GameMap.T.BERRY, 900)
	var berry_room := 0 if berries.is_empty() else 5
	return player.count_buildings("farm") < food_workers - berry_room


func _place_farm() -> void:
	var mill: Building = null
	for b in player.buildings:
		if b.type == "mill" and b.complete:
			mill = b
			break
	var town := player.town()
	# Gårdene legges rundt møllen eller rådhuset
	for anchor: Building in [mill, town]:
		if anchor == null:
			continue
		var best := Vector2i(-1, -1)
		var best_d := INF
		for y in range(anchor.cell.y - 3, anchor.cell.y + anchor.size + 2):
			for x in range(anchor.cell.x - 3, anchor.cell.x + anchor.size + 2):
				var c := Vector2i(x, y)
				if main.map.can_place(c, 2):
					var d := Vector2(c).distance_squared_to(Vector2(anchor.cell))
					if d < best_d:
						best_d = d
						best = c
		if best.x >= 0:
			var builder := _pick_food_worker(main.map.center_of(best))
			main.place_building(player, "farm", best, [builder] if builder != null else [])
			return


func _pick_food_worker(near: Vector2) -> Worker:
	var best: Worker = null
	var best_d := INF
	for u in player.workers():
		var w := u as Worker
		if w.is_building() or (w.kind != "food" and best != null):
			continue
		var d := w.position.distance_squared_to(near) * (1.0 if w.kind == "food" else 4.0)
		if d < best_d:
			best_d = d
			best = w
	return best


## Ligger nærmeste ressurs av denne typen langt fra leveringsplassene?
func _resource_far(camp: String, tile: int) -> bool:
	var nearest := INF
	for b in player.buildings:
		if b.type != camp:
			continue
		var r := main.map.nearest_adjacent_tile(main.map.nearest_walkable(b.cell + Vector2i(0, b.size)), tile, 1500)
		if not r.is_empty():
			nearest = minf(nearest, Vector2(r.target).distance_to(Vector2(b.cell)))
	return nearest > 9.0


## Plasser en leveringsplass like ved nærmeste ressurs av en type. Gir false hvis det ikke gikk.
func _place_near_resource(type: String, tile: int) -> bool:
	var town := player.town()
	if town == null:
		return false
	var r := main.map.nearest_adjacent_tile(main.map.nearest_walkable(town.cell + Vector2i(1, 3)), tile)
	if r.is_empty():
		return false
	var goal: Vector2i = r.goal
	var size: int = Defs.BUILDINGS[type].size
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(-4, 5):
		for x in range(-4, 5):
			var c := goal + Vector2i(x, y)
			if not main.map.can_place(c, size):
				continue
			# Ikke helt inntil rådhuset, og la det være en vei rundt
			if Vector2(c).distance_to(Vector2(town.cell)) < 5.0:
				continue
			var d := Vector2(c).distance_to(Vector2(r.target)) + randf()
			if d < best_d:
				best_d = d
				best = c
	if best.x < 0:
		return false
	var chosen := _pick_builders(1, main.map.center_of(best))
	return main.place_building(player, type, best, chosen) != null


func _unfinished_of(type: String) -> int:
	var n := 0
	for b in player.buildings:
		if b.type == type and not b.complete:
			n += 1
	return n


func _place(type: String, builders: int) -> void:
	var town := player.town()
	var size: int = Defs.BUILDINGS[type].size
	var center := town.cell + Vector2i(1, 1)
	var enemy_dir := Vector2(main.map.bases[1 - player.team] - town.cell).normalized()
	var best := Vector2i(-1, -1)
	var best_score := INF
	for r in range(4, 13):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var c := center + Vector2i(x, y)
				# Én rute luft rundt, så bygningene ikke stenger veier
				if not main.map.can_place(c - Vector2i(1, 1), size + 2):
					continue
				var off := Vector2(x, y)
				# Hus bak basen, militære bygninger og tårn mot fienden
				var toward := off.normalized().dot(enemy_dir)
				var score := off.length() + (toward * 3.0 if type in ["house", "mill"] else -toward * 3.0) + randf() * 2.0
				if score < best_score:
					best_score = score
					best = c
		if best.x >= 0 and r >= 6:
			break
	if best.x < 0:
		return
	var chosen := _pick_builders(builders, main.map.center_of(best))
	main.place_building(player, type, best, chosen)


func _pick_builders(n: int, near: Vector2) -> Array:
	var cands: Array = []
	for u in player.workers():
		var w := u as Worker
		if not w.is_building():
			cands.append(w)
	cands.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.distance_squared_to(near) < b.position.distance_squared_to(near))
	return cands.slice(0, n)


# ---------------------------------------------------------------- hær

var _mil_started := false


func _military() -> void:
	# Når den først har begynt med soldater, fortsetter den – også om den mister arbeidere
	if player.count_units("worker") >= diff.mil_workers:
		_mil_started = true
	if not _mil_started and main.game_time - _threat_t > 30.0:
		return
	# Ikke bygg opp en større hær enn neste bølge pluss en liten hjemmestyrke
	var army := player.military().size()
	for b in player.buildings:
		if b.type != "town":
			army += b.queue.size()
	if army >= wave_size + diff.extra:
		return
	if _saving_for_age():
		return
	var want := _unit_wants()
	for b in player.buildings:
		if not b.complete or not b.trains_anything() or b.type == "town" or b.queue.size() >= 2:
			continue
		# Venter den på en oppgradering her, får køen tømmes først
		if _upgrade_waiting(b):
			continue
		# Velg det som gir best mottiltak av det denne bygningen kan trene
		var best := ""
		var best_w := -INF
		for u: String in b.def.trains:
			if Defs.is_tech(u) or not b.can_train(u):
				continue
			if u == "ram" and player.count_units("ram") >= diff.rams:
				continue
			var w: float = want.get(u, 1.0) + randf() * 0.6
			if w > best_w:
				best_w = w
				best = u
		if best != "":
			b.train(best)
			army += 1
			if army >= wave_size + diff.extra:
				return


## Hvor mye den vil ha av hver soldattype, ut fra hva motstanderen har (styrketrekanten)
func _unit_wants() -> Dictionary:
	# Bare fiender AI-en har sett (husket i _seen)
	var inf := 0
	var arch := 0
	var cav := 0
	for cls: String in _seen.values():
		match cls:
			"inf": inf += 1
			"arch": arch += 1
			"cav": cav += 1
	var total := maxf(1.0, inf + arch + cav)
	return {
		"sword": 1.0 + 1.5 * cav / total * 0.3 + 0.5 * inf / total,
		"spear": 0.4 + 3.0 * cav / total,
		"archer": 1.0 + 2.5 * inf / total,
		"scout": 0.3 + 1.5 * arch / total,
		"knight": 0.8 + 2.5 * arch / total,
		"ram": 2.0 if _enemy_walls_known() else 0.8,
	}


func _enemy_walls_known() -> bool:
	for p in main.players:
		if p == player:
			continue
		for b in p.buildings:
			if (b.is_wall() or b.type in ["castle", "tower"]) and main.fog.building_known(player.team, b):
				return true
	return false


# ---------------------------------------------------------------- mur

## Mur rundt basen. «ring» (vanskelig): en firkant rundt rådhuset med en port på hver side.
## «front» (normal): bare de sidene som vender mot fienden, med én port. Bygges litt om gangen,
## ødelagte biter bygges opp igjen, og på vanskelig byttes palisaden ut med stein i føydaltid.
const WALL_RADIUS := 11
var wall_plan: Array[Vector2i] = []
var gate_plan: Array[Vector2i] = []
var _wall_t := 0.0


func _walls() -> void:
	if diff.walls == "none":
		return
	var town := player.town()
	if town == null:
		return
	_wall_t -= 1.0
	if _wall_t > 0.0:
		return
	_wall_t = 4.0
	if wall_plan.is_empty() and gate_plan.is_empty():
		if main.game_time < 150.0 or player.count_buildings("house", false) < 2:
			return
		_plan_walls(town)
	var pending: Array[Building] = []
	for b in player.buildings:
		if b.is_wall() and not b.complete:
			pending.append(b)
	# Står det uferdig mur uten noen som bygger, sendes to arbeidere dit
	if not pending.is_empty():
		var busy := false
		for u in player.workers():
			if (u as Worker).is_building() and u.target_building != null and is_instance_valid(u.target_building) and u.target_building.is_wall():
				busy = true
				break
		if not busy:
			for wk in _pick_builders(2, pending[0].center()):
				(wk as Worker).cmd_build(pending[0])
	if pending.size() > 12:
		return
	var placed: Array[Building] = []
	for c in gate_plan:
		if placed.size() >= 2:
			break
		var w = main.walls.get(c)
		if (w == null or not w.is_gate()) and player.can_afford(Defs.BUILDINGS.gate.cost) and (w != null or main.map.can_place(c, 1)):
			var g: Building = main.place_gate(player, c, [])
			if g != null:
				placed.append(g)
	var stone_ok: bool = player.age >= 1 and player.res.stone >= 150
	for c in wall_plan:
		if placed.size() >= 10:
			break
		if main.walls.has(c) or not main.map.can_place(c, 1):
			continue
		var t := "stonewall" if stone_ok else "palisade"
		if not player.can_afford(Defs.BUILDINGS[t].cost):
			break
		var w := main.place_building(player, t, c, [])
		if w != null:
			placed.append(w)
	# Vanskelig: bytt palisade med steinmur når den har stein
	if diff.walls == "ring" and stone_ok and placed.is_empty():
		var swapped := 0
		for c in wall_plan:
			var w = main.walls.get(c)
			if w != null and w.type == "palisade" and w.complete and swapped < 6 and player.res.stone >= 60:
				w.silent = true
				w.die()
				var s: Building = main.place_building(player, "stonewall", c, [])
				if s != null:
					placed.append(s)
					swapped += 1
	if placed.is_empty():
		return
	for wk in _pick_builders(2, placed[0].center()):
		(wk as Worker).cmd_build(placed[0])


func _plan_walls(town: Building) -> void:
	var c0 := town.cell + Vector2i(1, 1)
	var enemy_dir := Vector2(main.map.bases[1 - player.team] - town.cell).normalized()
	var r := WALL_RADIUS
	var ring: Array[Vector2i] = []
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if maxi(absi(x), absi(y)) != r:
				continue
			var off := Vector2(x, y)
			if diff.walls == "front" and off.normalized().dot(enemy_dir) < 0.35:
				continue
			var c := c0 + Vector2i(x, y)
			if c.x < 2 or c.y < 2 or c.x >= GameMap.W - 2 or c.y >= GameMap.H - 2:
				continue
			ring.append(c)
	# Porter: midt på hver side (ring) eller rett mot fienden (front)
	var gate_spots: Array[Vector2] = []
	if diff.walls == "ring":
		gate_spots = [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]
	else:
		gate_spots = [enemy_dir * r]
	for gs in gate_spots:
		var best := Vector2i(-1, -1)
		var best_d := INF
		for c in ring:
			if not main.map.can_place(c, 1):
				continue
			var d := Vector2(c - c0).distance_to(gs)
			if d < best_d:
				best_d = d
				best = c
		if best.x >= 0:
			gate_plan.append(best)
			ring.erase(best)
	for c in ring:
		if main.map.can_place(c, 1):
			wall_plan.append(c)


func _defend() -> void:
	var town := player.town()
	if town == null:
		return
	var home := town.center()
	# Fiender nær basen?
	var threat: Unit = main.nearest_enemy_unit(home, BASE_RADIUS, player.team)
	var threat_pos := threat.position if threat != null else Vector2.INF
	if threat == null and main.game_time - _threat_t < 4.0 and _threat_pos.distance_to(home) < BASE_RADIUS * 1.3:
		threat_pos = _threat_pos
	if threat_pos == Vector2.INF:
		return
	var army := player.military()
	var defenders := 0
	for u in army:
		if u in attacking and u.position.distance_to(home) > BASE_RADIUS * 2.0:
			continue
		defenders += 1
		if u.state == Unit.S.IDLE or (u.state == Unit.S.MOVE and not u.attack_move):
			u.cmd_move(threat_pos, true)
	# Ingen soldater hjemme: arbeiderne nærmest slår tilbake mot små angrep
	if defenders == 0 and threat != null:
		var enemies := 0
		for p in main.players:
			if p == player:
				continue
			for e in p.units:
				if e.position.distance_to(home) < BASE_RADIUS:
					enemies += 1
		if enemies <= 4:
			var ws := _pick_builders(mini(enemies * 3, 8), threat.position)
			for w in ws:
				if w.state != Unit.S.ATTACK:
					w.cmd_attack_unit(threat)


func _attack() -> void:
	var alive: Array[Unit] = []
	for u in attacking:
		if is_instance_valid(u) and not u.dead:
			alive.append(u)
	attacking = alive
	var town := player.town()
	var home := town.center() if town != null else Vector2.ZERO
	# Bølgen som er ute: gi nye mål til dem som står ledige
	for u in attacking:
		if u.state == Unit.S.IDLE:
			var t := _enemy_target(u.position)
			if t != Vector2.INF:
				u.cmd_move(t, true)
	if main.game_time < next_attack:
		return
	var ready: Array[Unit] = []
	for u in player.military():
		if u in attacking:
			continue
		if u.state == Unit.S.IDLE or town == null or u.position.distance_to(home) < BASE_RADIUS:
			ready.append(u)
	if ready.size() < wave_size:
		return
	# Send bølgen; resten blir hjemme som forsvar
	ready.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.distance_squared_to(home) > b.position.distance_squared_to(home))
	ready = ready.slice(0, wave_size)
	var target := _enemy_target(home)
	if target == Vector2.INF:
		return
	for u in ready:
		u.cmd_move(target + Vector2(randf_range(-40, 40), randf_range(-40, 40)), true)
		attacking.append(u)
	waves_sent += 1
	wave_size = mini(wave_size + 2, 24)
	next_attack = main.game_time + 75.0


## Nærmeste kjente fiendebygning (helst rådhuset), ellers en fiende den ser, ellers en
## gjetning: kartet er speilet, så fiendens base ligger trolig rett overfor sin egen.
func _enemy_target(from: Vector2) -> Vector2:
	var best := Vector2.INF
	var best_d := INF
	var fog: Fog = main.fog
	for p in main.players:
		if p == player:
			continue
		for b in p.buildings:
			if b.is_wall() or not fog.building_known(player.team, b):
				continue
			var d := from.distance_to(b.center()) * (0.6 if b.type == "town" else 1.0)
			if d < best_d:
				best_d = d
				best = b.center()
		if best == Vector2.INF:
			for u in p.units:
				if not fog.sees(player.team, u.cell()):
					continue
				var d := from.distance_to(u.position)
				if d < best_d:
					best_d = d
					best = u.position
	if best == Vector2.INF:
		var other: Vector2i = main.map.bases[1 - player.team]
		var guess := main.map.center_of(other + Vector2i(1, 1))
		# Er den gjettede basen alt undersøkt uten funn, leter den et annet sted
		if fog.knows(player.team, other):
			guess = main.map.center_of(Vector2i(randi_range(6, GameMap.W - 7), randi_range(6, GameMap.H - 7)))
		best = guess
	return best


## Husk hvilke typer fiendesoldater AI-en har sett (brukes til å velge mottiltak)
var _seen := {}


func _remember_enemies() -> void:
	for id in _seen.keys():
		if not is_instance_valid(instance_from_id(id)):
			_seen.erase(id)
	for p in main.players:
		if p == player:
			continue
		for u in p.units:
			if u.is_military() and main.fog.sees(player.team, u.cell()):
				_seen[u.get_instance_id()] = u.def["class"]


# ---------------------------------------------------------------- forskning

## Forsker det som passer: økonomi når den har folk på ressursen, smie etter hva hæren består av,
## enhetsoppgraderinger når den har noen av typen. Sparer når den skal opp i ny tidsalder.
func _research() -> void:
	if _saving_for_age():
		return
	var counts := {"food": 0, "wood": 0, "gold": 0, "stone": 0}
	for u in player.workers():
		counts[(u as Worker).kind if (u as Worker).kind != "" else "food"] += 1
	var army := {"inf": player.count_class("inf"), "arch": player.count_class("arch"), "cav": player.count_class("cav")}
	for b in player.buildings:
		if not b.complete or not b.queue.is_empty():
			continue
		for id: String in b.def.trains:
			if not Defs.is_tech(id) or Defs.TECHS[id].has("gives_age") or not b.can_train(id):
				continue
			if _worth(id, counts, army):
				b.train(id)
				break


## Finnes det en enhetsoppgradering i denne bygningen som AI-en vil ha og har råd til?
func _upgrade_waiting(b: Building) -> bool:
	for id: String in b.def.trains:
		if Defs.is_tech(id) and Defs.TECHS[id].has("upgrade") and player.tech_block_reason(id) == "" \
				and player.can_afford(Defs.TECHS[id].cost) and player.count_units(Defs.TECHS[id].upgrade[0]) >= 3:
			return true
	return false


func _worth(id: String, counts: Dictionary, army: Dictionary) -> bool:
	var t: Dictionary = Defs.TECHS[id]
	if t.has("upgrade"):
		return player.count_units(t.upgrade[0]) >= 3
	if t.has("stats"):
		var n := 0
		for cls: String in t.stats.classes:
			n += army[cls]
		return n >= 3
	if t.has("gather"):
		return counts[t.gather.keys()[0]] >= 4
	if t.has("farm_food"):
		return player.count_buildings("farm") >= 4
	if t.has("capacity"):
		return player.count_units("worker") >= 15
	return false
