class_name Main
extends Node2D
## Hovedscenen: kart, spillere, enheter, bygninger, kamera, valg, ordre, bygging og seier/tap.
##
## Berøring:  trykk = velg / gi ordre,  dra = flytt kartet,  knip = zoom,
##            hold stille og dra = velg flere,  dobbelttrykk på enhet = alle av typen på skjermen.
## PC:        venstreklikk = velg / gi ordre,  høyreklikk = ordre,  dra = flytt,  hjul = zoom.

const START_WORKERS := 3
const TAP_SLOP := 14.0
const LONG_PRESS := 0.4
const DOUBLE_TAP := 0.4
const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.6
const MOUSE_ID := 1000
const BUCKET := 128.0  # størrelse på rutene i oppslagstabellen for enheter (piksler)
const SEPARATION := 11.0
const SEP_CELL := 16.0  # finere rutenett bare for å skyve enheter fra hverandre

## Valg som overlever «Ny kamp» (scenen lastes på nytt)
static var difficulty := 1
static var ai_both := false  # brukes av testen: begge lag styres av AI
static var seed_override := -1
static var skip_menu := false
static var fog_on := true  # fog of war, kan slås av i startmenyen

var map: GameMap
var players: Array[Player] = []
var me: Player
var ais: Array[AIController] = []
var units_root: Node2D
var fog: Fog
var overlay: Node2D
var cam: Camera2D
var hud: Hud
var game_time := 0.0
var game_over := false
var winner := -1

var selected: Array[Unit] = []
var selected_building: Building = null
var selected_enemy: Unit = null
var selected_res := Vector2i(-1, -1)
var build_menu := false
var build_page := 0  # 0 = økonomi, 1 = militær
var placing := ""  # bygningstype som plasseres, eller ""
var wall_start := Vector2i(-1, -1)  # mur: første trykk
var wall_end := Vector2i(-1, -1)  # mur: andre trykk
var place_cell := Vector2i.ZERO

var _buckets := {}
var _sep_grid := {}
## Det kameraet ser (med litt margin), i verdenskoordinater. Enheter utenfor tegnes ikke på nytt.
var view_rect := Rect2()
var _sep_frame := 0
var _pointers := {}  # id -> {"start", "pos", "t"}
var _mode := ""  # "", "pan", "box", "pinch"
var _pinch_dist := 0.0
var _pinch_mid := Vector2.ZERO
var _box_a := Vector2.ZERO
var _box_b := Vector2.ZERO
var _last_tap_unit: Unit = null
var _last_tap_building: Building = null
var _last_tap_time := -10.0
var _markers: Array = []  # [world_pos, age, color]
var _arrows: Array = []  # [from, to, age]
var _marks: Array = []  # [world_pos, age, size] – rester etter døde enheter og bygninger
var _clock := 0.0
var _alert_t := -100.0
var _victory_t := 0.0
var _ghost_world := Vector2.INF


func _ready() -> void:
	if seed_override >= 0:
		seed(seed_override)
	else:
		randomize()
	map = GameMap.new()
	add_child(map)
	map.generate(randi())

	units_root = Node2D.new()
	units_root.y_sort_enabled = true
	add_child(units_root)

	fog = Fog.new()
	add_child(fog)

	overlay = Node2D.new()
	overlay.z_index = 50
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)

	for t in 2:
		var p := Player.new(t)
		players.append(p)
		var tc := _add_building(p, "town", map.bases[t], true)
		for i in START_WORKERS:
			spawn_unit(p, "worker", tc)
	me = players[0]
	var diff: Dictionary = Defs.DIFFICULTY[difficulty]
	players[1].is_ai = true
	players[1].gather_mult = diff.gather
	ais.append(AIController.new(self, players[1], diff))
	if ai_both:
		players[0].is_ai = true
		ais.append(AIController.new(self, players[0], Defs.DIFFICULTY[1]))
	for a in ais:
		add_child(a)
	fog.setup(self, fog_on)

	cam = Camera2D.new()
	cam.position = me.town().center()
	cam.zoom = Vector2(1.4, 1.4)
	add_child(cam)
	cam.make_current()

	hud = Hud.new()
	hud.main = self
	add_child(hud)
	if not skip_menu and not ai_both:
		hud.show_menu()


# ---------------------------------------------------------------- enheter og bygninger

func _add_building(p: Player, type: String, c: Vector2i, built: bool) -> Building:
	var b := Building.new()
	if Defs.BUILDINGS[type].get("wall", false):
		walls[c] = b
	b.setup(self, p, type, c, built)
	units_root.add_child(b)
	p.buildings.append(b)
	if fog.ready_ and fog.enabled and p != me:
		b.visible = fog.building_known(me.team, b)
	# Flytt enheter som står der bygningen kommer
	var wr := b.world_rect()
	for q in players:
		for u in q.units:
			if b.has_cell(u.cell()):
				u.position = map.center_of(map.nearest_walkable(u.cell(), u.player.team))
			u.repath_if_blocked(wr)
	return b


## Plasser en byggeplass og send arbeiderne dit. Gir bygningen, eller null hvis det ikke gikk.
func place_building(p: Player, type: String, c: Vector2i, builders: Array) -> Building:
	var def: Dictionary = Defs.BUILDINGS[type]
	if p.build_block_reason(type) != "" or not map.can_place(c, def.size) or not p.can_afford(def.cost):
		return null
	p.pay(def.cost)
	var b := _add_building(p, type, c, false)
	for w in builders:
		if w is Worker and is_instance_valid(w) and not w.dead:
			w.cmd_build(b)
	return b


func spawn_unit(p: Player, type: String, from: Building) -> Unit:
	var u: Unit = Worker.new() if type == "worker" else Unit.new()
	u.setup(self, p, type)
	# Ut på siden av bygningen som vender mot midten av kartet
	var mid := Vector2(GameMap.W, GameMap.H) * 0.5
	var best := Vector2i(-1, -1)
	var best_d := INF
	var r := from.rect()
	for y in range(r.position.y - 1, r.end.y + 1):
		for x in range(r.position.x - 1, r.end.x + 1):
			var c := Vector2i(x, y)
			if r.has_point(c) or not map.is_walkable(c):
				continue
			var d := Vector2(c).distance_squared_to(mid) + randf() * 30.0
			if d < best_d:
				best_d = d
				best = c
	if best.x < 0:
		best = map.nearest_walkable(from.cell)
	u.position = map.center_of(best) + Vector2(randf_range(-6, 6), randf_range(-6, 6))
	units_root.add_child(u)
	p.units.append(u)
	if fog.ready_ and fog.enabled and p != me:
		u.visible = fog.sees(me.team, map.tile_of(u.position))
	p.stats.trained += 1
	p.stats.types[type] = p.stats.types.get(type, 0) + 1
	if from.rally != Vector2.INF:
		_go_to_rally(u, from.rally)
	elif type == "worker" and from.type == "town" and not p.is_ai:
		# Nye arbeidere samler det det er minst av (av mat og tre), så økonomien holdes i gang
		(u as Worker).cmd_auto_gather("food" if p.res.food <= p.res.wood else "wood")
	return u


## Ny enhet går til samlingspunktet. Arbeidere begynner å jobbe hvis punktet er en ressurs eller gård.
func _go_to_rally(u: Unit, at: Vector2) -> void:
	if u is Worker:
		var w := u as Worker
		var c := map.tile_of(at)
		if map.is_resource(c):
			w.cmd_gather(c)
			return
		var b := building_at(at)
		if b != null and b.player == u.player:
			if b.type == "farm" and b.complete:
				w.cmd_farm(b)
				return
			if not b.complete:
				w.cmd_build(b)
				return
	u.cmd_move(at)


func set_rally(b: Building, at: Vector2) -> void:
	var c := map.tile_of(at)
	b.rally = map.center_of(c) if map.is_resource(c) else at
	_markers.append([b.rally, 0.0, Color(1, 1, 1)])


func on_tech_done(p: Player, id: String) -> void:
	var t: Dictionary = Defs.TECHS[id]
	p.techs[id] = true
	for u in p.units:
		u.refresh_stats()
	if not t.has("gives_age") and p == me and not me.is_ai:
		hud.message("%s er ferdig" % t.name)
	if t.has("gives_age"):
		p.age = maxi(p.age, t.gives_age)
		for b in p.buildings:
			b.queue_redraw()
		if p == me and not me.is_ai:
			hud.message("Du har nådd %s!" % Defs.AGES[p.age].to_lower())
		elif p != me and not me.is_ai:
			hud.message("Fienden har nådd %s" % Defs.AGES[p.age].to_lower())


func on_building_complete(b: Building) -> void:
	if b.player == me and not me.is_ai:
		hud.message("%s er ferdig" % b.display_name())


func on_unit_died(u: Unit) -> void:
	u.player.units.erase(u)
	u.player.stats.lost += 1
	selected.erase(u)
	if _last_tap_unit == u:
		_last_tap_unit = null
	if selected_enemy == u:
		selected_enemy = null
	_marks.append([u.position, 0.0, 6.0])


## Mur per rute, for raskt oppslag (tegning, port, gjennombrudd)
var walls := {}
var _wall_msg_t := -100.0


func redraw_walls_around(c: Vector2i) -> void:
	for y in range(-1, 2):
		for x in range(-1, 2):
			var w = walls.get(c + Vector2i(x, y))
			if w != null and is_instance_valid(w):
				w.queue_redraw()


func on_building_died(b: Building) -> void:
	b.player.buildings.erase(b)
	if b.is_wall() and walls.get(b.cell) == b:
		walls.erase(b.cell)
	if _last_tap_building == b:
		_last_tap_building = null
	if selected_building == b:
		selected_building = null
	if b.silent:
		return
	_marks.append([b.center(), 0.0, b.size * 14.0])
	if b.player == me and not me.is_ai:
		if b.is_wall():
			if _clock - _wall_msg_t > 10.0:
				_wall_msg_t = _clock
				hud.message("Muren er brutt!")
		else:
			hud.message("%s ble ødelagt!" % b.display_name())


func on_damaged(target: Node2D, from: Node2D) -> void:
	if from == null or not is_instance_valid(from):
		return
	var victim: Player = target.player
	for a in ais:
		if a.player == victim:
			a.on_attacked(target, from)
	if victim == me and not me.is_ai and _clock - _alert_t > 10.0:
		_alert_t = _clock
		hud.alert("Du blir angrepet!", target.position)


var arrows_fired := 0


func add_arrow(from: Vector2, to: Vector2) -> void:
	_arrows.append([from, to, 0.0])
	arrows_fired += 1


# ---------------------------------------------------------------- oppslag

func _rebuild_buckets() -> void:
	_buckets.clear()
	for p in players:
		for u in p.units:
			var k := Vector2i(floori(u.position.x / BUCKET), floori(u.position.y / BUCKET))
			if _buckets.has(k):
				_buckets[k].append(u)
			else:
				_buckets[k] = [u]


func nearest_enemy_unit(pos: Vector2, radius: float, team: int) -> Unit:
	var best: Unit = null
	var best_d := radius * radius
	var r := ceili(radius / BUCKET)
	var k0 := Vector2i(floori(pos.x / BUCKET), floori(pos.y / BUCKET))
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			var list = _buckets.get(k0 + Vector2i(x, y))
			if list == null:
				continue
			for u in list:
				# Tabellen bygges i fysikksteget; en enhet kan ha blitt fjernet siden
				if not is_instance_valid(u) or u.dead or u.player.team == team:
					continue
				var d: float = pos.distance_squared_to(u.position)
				if d > radius * radius:
					continue
				# Soldater foretrekkes framfor arbeidere
				if u.type == "worker":
					d *= 1.6
				if d < best_d:
					best_d = d
					best = u
	return best


## Nærmeste fiendebygning. Mur og porter tas bare med når include_walls er satt (rambukker);
## ellers angripes mur bare når den stenger veien (gjennombrudd) eller du ber om det.
func nearest_enemy_building(pos: Vector2, radius: float, team: int, include_walls := false) -> Building:
	var best: Building = null
	var best_d := radius
	for p in players:
		if p.team == team:
			continue
		for b in p.buildings:
			if b.is_wall() and not include_walls:
				continue
			var d := b.distance_to(pos)
			if d < best_d:
				best_d = d
				best = b
	return best


func unit_at(world: Vector2) -> Unit:
	var best: Unit = null
	var best_d := Unit.PICK_RADIUS / clampf(cam.zoom.x, 0.8, 2.0) * 1.4
	for p in players:
		for u in p.units:
			if p != me and not u.visible:
				continue  # skjult i tåken
			var d := u.position.distance_to(world + Vector2(0, 3))
			if p == me:
				d *= 0.8  # egne enheter er lettere å treffe
			if d < best_d:
				best_d = d
				best = u
	return best


func building_at(world: Vector2) -> Building:
	for p in players:
		for b in p.buildings:
			if b.contains(world) and (p == me or b.visible):
				return b
	return null


# ---------------------------------------------------------------- hver ramme

func _physics_process(_delta: float) -> void:
	_rebuild_buckets()
	_sep_frame += 1
	if _sep_frame % 3 == 0:
		_separate()


## Skyv enheter som står oppå hverandre litt fra hverandre. Bruker et fint rutenett
## (16 px), så hver enhet bare sammenlignes med de få som står helt inntil.
func _separate() -> void:
	var team_grids := map.grids
	_sep_grid.clear()
	for p in players:
		for u in p.units:
			var k := Vector2i(floori(u.position.x / SEP_CELL), floori(u.position.y / SEP_CELL))
			var list = _sep_grid.get(k)
			if list == null:
				_sep_grid[k] = [u]
			else:
				list.append(u)
	for p in players:
		for a in p.units:
			var k := Vector2i(floori(a.position.x / SEP_CELL), floori(a.position.y / SEP_CELL))
			var push := Vector2.ZERO
			for y in range(-1, 2):
				for x in range(-1, 2):
					var list = _sep_grid.get(k + Vector2i(x, y))
					if list == null:
						continue
					for b: Unit in list:
						if a == b:
							continue
						var d := a.position - b.position
						var l2 := d.length_squared()
						if l2 < SEPARATION * SEPARATION:
							var l := sqrt(l2)
							if l < 0.01:
								d = Vector2.from_angle(randf() * TAU)
								l = 0.01
							push += d / l * (SEPARATION - l) * 0.5
			if push != Vector2.ZERO:
				# Enheter som jobber står mer stødig
				if a.state == Unit.S.GATHER or a.state == Unit.S.BUILD:
					push *= 0.3
				var np := a.position + push.limit_length(3.0)
				var nc := Vector2i(floori(np.x / GameMap.TILE), floori(np.y / GameMap.TILE))
				if nc.x >= 0 and nc.y >= 0 and nc.x < GameMap.W and nc.y < GameMap.H and not team_grids[a.player.team].is_point_solid(nc):
					a.position = np


func _process(delta: float) -> void:
	_clock += delta
	game_time += delta
	var vs := get_viewport_rect().size / cam.zoom.x
	view_rect = Rect2(cam.position - vs * 0.5, vs).grow(48.0)
	# Langt trykk uten bevegelse starter valgboks
	if _pointers.size() == 1 and _mode == "":
		var p: Dictionary = _pointers.values()[0]
		if _clock - p.t > LONG_PRESS and placing == "":
			_mode = "box"
			_box_a = p.start
			_box_b = p.pos
	for m in _markers:
		m[1] += delta
	_markers = _markers.filter(func(m: Array) -> bool: return m[1] < 0.6)
	for a in _arrows:
		a[2] += delta
	_arrows = _arrows.filter(func(a: Array) -> bool: return a[2] < 0.25)
	for m in _marks:
		m[1] += delta
	_marks = _marks.filter(func(m: Array) -> bool: return m[1] < 8.0)
	if placing != "":
		place_cell = _ghost_cell()
	if selected_enemy != null and (not is_instance_valid(selected_enemy) or selected_enemy.dead):
		selected_enemy = null
	if selected_building != null and (not is_instance_valid(selected_building) or selected_building.dead):
		selected_building = null
	_victory_t -= delta
	if _victory_t <= 0.0 and not game_over:
		_victory_t = 1.0
		_check_victory()
	overlay.queue_redraw()


func _check_victory() -> void:
	for p in players:
		if not p.defeated and p.units.is_empty() and p.town() == null:
			p.defeated = true
	var alive := players.filter(func(p: Player) -> bool: return not p.defeated)
	if alive.size() <= 1:
		game_over = true
		winner = alive[0].team if alive.size() == 1 else -1
		if not ai_both:
			hud.show_end(winner == me.team)


func new_game() -> void:
	get_tree().paused = false
	skip_menu = false
	get_tree().reload_current_scene()


func start_game(diff: int) -> void:
	difficulty = diff
	skip_menu = true
	get_tree().paused = false
	get_tree().reload_current_scene()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and hud != null:
		hud.toggle_pause()


# ---------------------------------------------------------------- valg

func _set_selection(list: Array[Unit]) -> void:
	for u in selected:
		if is_instance_valid(u):
			u.selected = false
	selected = list
	for u in selected:
		u.selected = true
	if selected_building != null and is_instance_valid(selected_building):
		selected_building.selected = false
	selected_building = null
	selected_enemy = null
	selected_res = Vector2i(-1, -1)
	build_menu = false


func clear_selection() -> void:
	_set_selection([] as Array[Unit])


func select_building(b: Building) -> void:
	_set_selection([] as Array[Unit])
	selected_building = b
	b.selected = true


func idle_workers() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in me.units:
		if u.type == "worker" and u.is_idle():
			out.append(u)
	return out


var _idle_i := 0
var _idle_tap_t := -10.0


## «Ledige»-knappen: hvert trykk velger neste ledige arbeider og flytter kameraet dit.
## Dobbelttrykk på knappen velger alle ledige arbeidere.
func select_idle() -> void:
	var idle := idle_workers()
	if idle.is_empty():
		return
	if _clock - _idle_tap_t < DOUBLE_TAP:
		_idle_tap_t = -10.0
		_set_selection(idle)
		look_at_world(idle[0].position)
		return
	_idle_tap_t = _clock
	# Sorter etter avstand fra rådhuset, så rekkefølgen er stabil mellom trykkene
	var home := me.town().center() if me.town() != null else Vector2.ZERO
	idle.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.distance_squared_to(home) < b.position.distance_squared_to(home))
	_idle_i = _idle_i % idle.size()
	if selected.size() == 1 and selected[0] == idle[_idle_i]:
		_idle_i = (_idle_i + 1) % idle.size()
	var w := idle[_idle_i]
	_idle_i += 1
	_set_selection([w] as Array[Unit])
	look_at_world(w.position)


func select_army() -> void:
	var army := me.military()
	if army.is_empty():
		return
	_set_selection(army)
	var c := Vector2.ZERO
	for u in army:
		c += u.position
	look_at_world(c / army.size())


func selected_workers() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in selected:
		if u.type == "worker":
			out.append(u)
	return out


func auto_gather_selected(kind: String) -> void:
	for u in selected_workers():
		(u as Worker).cmd_auto_gather(kind)


func stop_selected() -> void:
	for u in selected:
		u.cmd_stop()


func _units_on_screen(type: String) -> Array[Unit]:
	var out: Array[Unit] = []
	var r := Rect2(_to_world(Vector2.ZERO), get_viewport_rect().size / cam.zoom.x)
	for u in me.units:
		if u.type == type and r.has_point(u.position):
			out.append(u)
	return out


# ---------------------------------------------------------------- bygging

func open_build_menu(open: bool, page := 0) -> void:
	build_menu = open
	build_page = page


func start_placing(type: String) -> void:
	var why := me.build_block_reason(type)
	if why != "":
		hud.message(why)
		return
	if not me.can_afford(Defs.BUILDINGS[type].cost):
		hud.message("Ikke nok ressurser")
		return
	placing = type
	build_menu = false
	_ghost_world = Vector2.INF
	wall_start = Vector2i(-1, -1)
	wall_end = Vector2i(-1, -1)
	place_cell = _ghost_cell()


func cancel_placing() -> void:
	placing = ""


func is_placing_wall() -> bool:
	return placing != "" and Defs.BUILDINGS[placing].get("wall", false) and not Defs.BUILDINGS[placing].get("gate", false)


func is_placing_gate() -> bool:
	return placing != "" and Defs.BUILDINGS[placing].get("gate", false)


func restart_wall() -> void:
	wall_start = Vector2i(-1, -1)
	wall_end = Vector2i(-1, -1)


## Rutene i murlinja som vises nå: fra startpunktet til sluttpunktet (eller midten av skjermen
## før sluttpunktet er valgt). Hver er [rute, kan bygges]. Egen mur som alt står der, hoppes over.
func wall_preview() -> Array:
	if wall_start.x < 0:
		return [[map.tile_of(cam.position), map.can_place(map.tile_of(cam.position), 1)]]
	var end := wall_end if wall_end.x >= 0 else map.tile_of(cam.position)
	var out: Array = []
	for c in line_cells(wall_start, end):
		if walls.has(c) and walls[c].player == me:
			continue
		out.append([c, map.can_place(c, 1)])
	return out


## Rette linje mellom to ruter (Bresenham), høyst WALL_MAX ruter
func line_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := Vector2i(absi(b.x - a.x), -absi(b.y - a.y))
	var st := Vector2i(1 if a.x < b.x else -1, 1 if a.y < b.y else -1)
	var err := d.x + d.y
	var c := a
	while out.size() < Defs.WALL_MAX:
		out.append(c)
		if c == b:
			break
		var e2 := 2 * err
		if e2 >= d.y:
			err += d.y
			c.x += st.x
		if e2 <= d.x:
			err += d.x
			c.y += st.y
	return out


## Legg en murlinje: én byggeplass per ledig rute. Gir rutene som ble plassert.
func place_wall_line(p: Player, type: String, a: Vector2i, b: Vector2i, builders: Array) -> Array[Building]:
	var placed: Array[Building] = []
	for c in line_cells(a, b):
		if walls.has(c) and walls[c].player == p:
			continue
		var w := place_building(p, type, c, [])
		if w != null:
			placed.append(w)
	if not placed.is_empty():
		for u in builders:
			if u is Worker and is_instance_valid(u) and not u.dead:
				# Hver arbeider begynner på byggeplassen nærmest seg, og fortsetter langs muren
				var best: Building = placed[0]
				for w in placed:
					if w.center().distance_squared_to(u.position) < best.center().distance_squared_to(u.position):
						best = w
				u.cmd_build(best)
	return placed


## Port: settes i egen mur (den gamle murbiten fjernes) eller på en ledig rute
func place_gate(p: Player, c: Vector2i, builders: Array) -> Building:
	var old = walls.get(c)
	if old != null and is_instance_valid(old) and old.player == p and not old.is_gate():
		if not p.can_afford(Defs.BUILDINGS.gate.cost):
			return null
		old.silent = true
		old.die()
	return place_building(p, "gate", c, builders)


func confirm_placing() -> void:
	if placing == "":
		return
	if is_placing_wall():
		if wall_start.x < 0:
			return
		var end := wall_end if wall_end.x >= 0 else map.tile_of(cam.position)
		var n := 0
		for item in wall_preview():
			if item[1]:
				n += 1
		if not me.can_afford(_times(Defs.BUILDINGS[placing].cost, n)):
			hud.message("Ikke nok ressurser til %d ruter" % n)
			return
		var placed := place_wall_line(me, placing, wall_start, end, selected_workers())
		if placed.is_empty():
			hud.message("Kan ikke bygge mur her")
			return
		placing = ""
		return
	if is_placing_gate():
		var g := place_gate(me, place_cell, selected_workers())
		if g == null:
			hud.message("Porten må stå på en ledig rute eller i din egen mur")
			return
		placing = ""
		return
	var b := place_building(me, placing, place_cell, selected_workers())
	if b == null:
		hud.message("Kan ikke bygge her" if me.can_afford(Defs.BUILDINGS[placing].cost) else "Ikke nok ressurser")
		return
	_markers.append([b.center(), 0.0, Color(0.4, 1.0, 0.4)])
	placing = ""


## Byggeplassen følger midten av skjermen, eller stedet du sist trykket. Er det opptatt der,
## hopper den til nærmeste ledige plass (med én rute luft rundt), så den sjelden står rødt.
func _ghost_cell() -> Vector2i:
	var size: int = Defs.BUILDINGS[placing].size
	if is_placing_gate():
		var gw := _ghost_world if _ghost_world != Vector2.INF else cam.position
		var gc := map.tile_of(gw)
		# Porten hopper til nærmeste egne murbit hvis den står like ved
		if walls.has(gc) and walls[gc].player == me:
			return gc
		for rr in range(1, 3):
			for y in range(-rr, rr + 1):
				for x in range(-rr, rr + 1):
					var c := gc + Vector2i(x, y)
					if walls.has(c) and walls[c].player == me and not walls[c].is_gate():
						return c
		return gc
	var w := _ghost_world if _ghost_world != Vector2.INF else cam.position
	var base := map.tile_of(w - Vector2(size, size) * GameMap.TILE * 0.5 + Vector2(GameMap.TILE, GameMap.TILE) * 0.5)
	if map.can_place(base, size):
		return base
	for r in range(1, 5):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var c := base + Vector2i(x, y)
				if map.can_place(c - Vector2i(1, 1), size + 2):
					var d := Vector2(x, y).length()
					if d < best_d:
						best_d = d
						best = c
		if best.x >= 0:
			return best
	return base


# ---------------------------------------------------------------- kommandoer

## Et trykk på kartet: velger noe, eller gir ordre til de valgte enhetene.
func tap_world(world: Vector2) -> void:
	hud.dismiss_hint()
	if placing != "":
		if is_placing_wall():
			if wall_start.x < 0:
				wall_start = map.tile_of(world)
			else:
				wall_end = map.tile_of(world)
			return
		_ghost_world = world
		return
	var u := unit_at(world)
	if u != null and u.player == me:
		if u == _last_tap_unit and _clock - _last_tap_time < DOUBLE_TAP:
			_set_selection(_units_on_screen(u.type))
		else:
			_set_selection([u] as Array[Unit])
		_last_tap_unit = u
		_last_tap_time = _clock
		return
	_last_tap_unit = null
	var b := building_at(world)
	if not selected.is_empty():
		# Egen bygning: velg den, med mindre trykket gir arbeiderne en tydelig jobb der.
		# Dobbelttrykk på bygningen velger den alltid.
		var double := b != null and b == _last_tap_building and _clock - _last_tap_time < DOUBLE_TAP
		_last_tap_building = b
		_last_tap_time = _clock
		if b != null and b.player == me and (double or not _is_job_for_selection(b)):
			select_building(b)
			return
		command_at(world)
		return
	_last_tap_building = b
	_last_tap_time = _clock
	var sb := selected_building
	if b != null and b != sb:
		select_building(b)
	elif sb != null and sb.player == me and sb.complete and sb.trains_anything() and (b == null or b == sb):
		# Bygning valgt: trykk på kartet setter samlingspunkt (trykk på bygningen fjerner det)
		if b == sb:
			sb.rally = Vector2.INF
		else:
			set_rally(sb, world)
	elif b != null:
		select_building(b)
	elif u != null:
		_set_selection([] as Array[Unit])
		selected_enemy = u
	elif map.is_resource(map.tile_of(world)):
		clear_selection()
		selected_res = map.tile_of(world)
	else:
		clear_selection()


## Gir et trykk på denne egne bygningen en jobb til de valgte arbeiderne?
## (bygge ferdig, dyrke gården, eller levere det de bærer på en leveringsplass som tar det)
func _is_job_for_selection(b: Building) -> bool:
	for u in selected_workers():
		var w := u as Worker
		if not b.complete:
			return true
		if b.type == "farm":
			return true
		if w.carry > 0 and b.accepts(w.carry_kind):
			return true
	return false


func command_at(world: Vector2) -> void:
	if selected.is_empty():
		return
	var c := map.tile_of(world)
	var enemy := unit_at(world)
	if enemy != null and enemy.player != me:
		for u in selected:
			u.cmd_attack_unit(enemy)
		_markers.append([enemy.position, 0.0, Color(1.0, 0.25, 0.2)])
		return
	var b := building_at(world)
	if b != null and b.player != me:
		for u in selected:
			u.cmd_attack_building(b)
		_markers.append([b.center(), 0.0, Color(1.0, 0.25, 0.2)])
		return
	var movers: Array[Unit] = []
	for u in selected:
		if u.type == "worker":
			var w := u as Worker
			if b != null and not b.complete:
				w.cmd_build(b)
			elif b != null and b.type == "farm":
				w.cmd_farm(b)
			elif b != null and not b.def.get("drop", []).is_empty():
				w.cmd_return()
			elif map.is_resource(c):
				w.cmd_gather(c)
			else:
				movers.append(u)
		else:
			movers.append(u)
	if b != null:
		_markers.append([b.center(), 0.0, Color(1.0, 0.9, 0.3)])
	elif map.is_resource(c):
		_markers.append([map.center_of(c), 0.0, Worker.CARRY_COLOR[map.kind_at(c)]])
	if movers.is_empty():
		return
	# Spre enhetene litt, så de ikke står oppå hverandre
	var n := movers.size()
	var cols := ceili(sqrt(n))
	for i in n:
		var off := Vector2(i % cols - (cols - 1) * 0.5, i / cols - (cols - 1) * 0.5) * 16.0
		movers[i].cmd_move(world + off)
	_markers.append([world, 0.0, Color(0.4, 1.0, 0.4)])


# ---------------------------------------------------------------- inndata

func _unhandled_input(e: InputEvent) -> void:
	if get_tree().paused:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_down(e.index, e.position)
		else:
			_up(e.index, e.position)
	elif e is InputEventScreenDrag:
		_move(e.index, e.position)
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION:
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					_down(MOUSE_ID, e.position)
				else:
					_up(MOUSE_ID, e.position)
			MOUSE_BUTTON_RIGHT:
				if e.pressed and not hud.blocks(e.position):
					command_at(_to_world(e.position))
			MOUSE_BUTTON_WHEEL_UP:
				if e.pressed:
					_zoom_at(e.position, 1.1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					_zoom_at(e.position, 1.0 / 1.1)
	elif e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION:
		_move(MOUSE_ID, e.position)
	elif e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		hud.toggle_pause()


func _down(id: int, pos: Vector2) -> void:
	if hud.blocks(pos):
		return
	_pointers[id] = {"start": pos, "pos": pos, "t": _clock}
	if _pointers.size() == 2:
		_mode = "pinch"
		var ps := _pointers.values()
		_pinch_dist = ps[0].pos.distance_to(ps[1].pos)
		_pinch_mid = (ps[0].pos + ps[1].pos) * 0.5
	elif _pointers.size() == 1:
		_mode = ""


func _move(id: int, pos: Vector2) -> void:
	if not _pointers.has(id):
		return
	var p: Dictionary = _pointers[id]
	var prev: Vector2 = p.pos
	p.pos = pos
	match _mode:
		"pinch":
			if _pointers.size() < 2:
				return
			var ps := _pointers.values()
			var a: Vector2 = ps[0].pos
			var b: Vector2 = ps[1].pos
			var d := a.distance_to(b)
			var mid := (a + b) * 0.5
			cam.position -= (mid - _pinch_mid) / cam.zoom.x
			if _pinch_dist > 1.0:
				_zoom_at(mid, d / _pinch_dist)
			_pinch_dist = d
			_pinch_mid = mid
			_clamp_cam()
		"box":
			_box_b = pos
		"pan":
			_pan(pos - prev)
		_:
			if pos.distance_to(p.start) > TAP_SLOP:
				_mode = "pan"
				_pan(pos - p.start)


func _pan(screen_delta: Vector2) -> void:
	cam.position -= screen_delta / cam.zoom.x
	_clamp_cam()
	# Når du plasserer en bygning, følger den midten av skjermen mens du drar
	if placing != "":
		_ghost_world = Vector2.INF


func _up(id: int, pos: Vector2) -> void:
	if not _pointers.has(id):
		return
	_pointers.erase(id)
	match _mode:
		"pinch":
			_mode = "pan" if not _pointers.is_empty() else ""
		"box":
			_select_box()
			_mode = ""
		"pan":
			if _pointers.is_empty():
				_mode = ""
		_:
			tap_world(_to_world(pos))


func _select_box() -> void:
	var r := Rect2(_to_world(_box_a), Vector2.ZERO).expand(_to_world(_box_b))
	var list: Array[Unit] = []
	for u in me.units:
		if r.grow(6).has_point(u.position):
			list.append(u)
	# Er det soldater i boksen, velges bare de (som i Age of Empires)
	var army: Array[Unit] = []
	for u in list:
		if u.is_military():
			army.append(u)
	_set_selection(army if not army.is_empty() else list)
	hud.dismiss_hint()


# ---------------------------------------------------------------- kamera

func _to_world(screen: Vector2) -> Vector2:
	return cam.position + (screen - get_viewport_rect().size * 0.5) / cam.zoom.x


func _zoom_at(screen: Vector2, factor: float) -> void:
	var before := _to_world(screen)
	var z := clampf(cam.zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
	cam.zoom = Vector2(z, z)
	cam.position = before - (screen - get_viewport_rect().size * 0.5) / z
	_clamp_cam()


func _clamp_cam() -> void:
	var half := get_viewport_rect().size * 0.5 / cam.zoom.x
	var s := map.size_px()
	var margin := 96.0
	cam.position.x = clampf(cam.position.x, minf(half.x - margin, s.x * 0.5), maxf(s.x - half.x + margin, s.x * 0.5))
	cam.position.y = clampf(cam.position.y, minf(half.y - margin, s.y * 0.5), maxf(s.y - half.y + margin, s.y * 0.5))


func look_at_world(p: Vector2) -> void:
	cam.position = p
	_clamp_cam()
	if placing != "":
		_ghost_world = Vector2.INF


# ---------------------------------------------------------------- tegning oppå alt

func _draw_overlay() -> void:
	for m in _marks:
		var a: float = 1.0 - m[1] / 8.0
		var s: float = m[2]
		overlay.draw_circle(m[0], s, Color(0.25, 0.18, 0.12, 0.45 * a))
		if s < 10.0:
			overlay.draw_line(m[0] + Vector2(-4, -4), m[0] + Vector2(4, 4), Color(0.6, 0.1, 0.1, a), 2.0)
			overlay.draw_line(m[0] + Vector2(4, -4), m[0] + Vector2(-4, 4), Color(0.6, 0.1, 0.1, a), 2.0)
	for ar in _arrows:
		var t: float = ar[2] / 0.25
		var p: Vector2 = ar[0].lerp(ar[1], t)
		var dir: Vector2 = (ar[1] - ar[0]).normalized()
		overlay.draw_line(p - dir * 7.0, p, Color(0.3, 0.2, 0.1), 1.5)
	for m in _markers:
		var t: float = m[1] / 0.6
		var col: Color = m[2]
		col.a = 1.0 - t
		overlay.draw_arc(m[0], 6.0 + 14.0 * t, 0.0, TAU, 24, col, 3.0)
	if map.is_resource(selected_res):
		overlay.draw_arc(map.center_of(selected_res), 18.0, 0.0, TAU, 28, Color(1, 1, 1, 0.8), 2.0)
	elif selected_res.x >= 0:
		selected_res = Vector2i(-1, -1)
	if selected_enemy != null:
		overlay.draw_arc(selected_enemy.position + Vector2(0, 7), 12.0, 0.0, TAU, 24, Color(1, 0.3, 0.3), 2.0)
	if is_placing_wall():
		for item in wall_preview():
			var rr := Rect2(Vector2(item[0] * GameMap.TILE), Vector2(GameMap.TILE, GameMap.TILE))
			var cc := Color(0.3, 1.0, 0.3) if item[1] else Color(1.0, 0.25, 0.2)
			overlay.draw_rect(rr, Color(cc, 0.35))
			overlay.draw_rect(rr, cc, false, 2.0)
		if wall_start.x >= 0:
			overlay.draw_circle(map.center_of(wall_start), 6.0, Color(1, 1, 1))
	elif is_placing_gate():
		var ok: bool = map.can_place(place_cell, 1) or (walls.has(place_cell) and walls[place_cell].player == me and not walls[place_cell].is_gate())
		var rr := Rect2(Vector2(place_cell * GameMap.TILE), Vector2(GameMap.TILE, GameMap.TILE))
		var cc := Color(0.3, 1.0, 0.3) if ok else Color(1.0, 0.25, 0.2)
		overlay.draw_rect(rr, Color(cc, 0.35))
		overlay.draw_rect(rr, cc, false, 3.0)
	elif placing != "":
		var size: int = Defs.BUILDINGS[placing].size
		var ok := map.can_place(place_cell, size)
		var r := Rect2(Vector2(place_cell * GameMap.TILE), Vector2(size, size) * GameMap.TILE)
		var col := Color(0.3, 1.0, 0.3) if ok else Color(1.0, 0.25, 0.2)
		overlay.draw_rect(r, Color(col, 0.3))
		overlay.draw_rect(r, col, false, 3.0)
		for y in size:
			for x in size:
				var c := place_cell + Vector2i(x, y)
				if not map.is_walkable(c):
					overlay.draw_rect(Rect2(Vector2(c * GameMap.TILE), Vector2(GameMap.TILE, GameMap.TILE)), Color(1, 0, 0, 0.35))
	if _mode == "box":
		var r := Rect2(_to_world(_box_a), Vector2.ZERO).expand(_to_world(_box_b))
		overlay.draw_rect(r, Color(0.4, 1.0, 0.4, 0.15))
		overlay.draw_rect(r, Color(0.4, 1.0, 0.4, 0.9), false, 2.0 / cam.zoom.x)


func _times(cost: Dictionary, n: int) -> Dictionary:
	var out := {}
	for k: String in cost:
		out[k] = cost[k] * n
	return out
