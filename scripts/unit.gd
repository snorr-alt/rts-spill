class_name Unit
extends Node2D
## Felles grunnlag for alle enheter: liv, bevegelse langs sti, angrep og død.
## Arbeideren (worker.gd) legger til samling og bygging. Soldater bruker denne klassen direkte.

enum S { IDLE, MOVE, ATTACK, TO_RES, GATHER, TO_TOWN, TO_BUILD, BUILD }

const MELEE_REACH := 18.0
const BUILDING_REACH := 26.0
const PICK_RADIUS := 20.0

var main: Node
var map: GameMap
var player: Player
var type := "sword"
var def: Dictionary
var hp := 1.0
var max_hp := 1.0
var state := S.IDLE
var selected := false
var dead := false

var target_unit: Unit = null
var target_building: Building = null
## Angrepsmarsj: gå mot et mål, men slåss med fiender underveis (brukes av AI-en)
var attack_move := false
var attack_dest := Vector2.ZERO

var _path := PackedVector2Array()
var _path_i := 0
var _cool := 0.0
var _repath_t := 0.0
var _scan_t := 0.0
var _anim := 0.0
var _flash := 0.0
var _guard_pos := Vector2.ZERO
var _guarding := false  # jakter på en fiende den fikk øye på selv (ikke en ordre)
## Ordren som venter mens enheten hugger seg gjennom en mur (tom når den ikke gjør det)
var _pending := {}
var facing := Vector2.RIGHT
var form := ""  # hva enheten er blitt etter oppgraderinger (f.eks. «longsword»)


func setup(m: Node, p: Player, t: String) -> void:
	main = m
	map = m.map
	player = p
	type = t
	def = p.unit_stats(t)
	form = p.unit_form(t)
	max_hp = def.hp
	hp = max_hp
	_scan_t = randf() * 0.5
	_anim = randf() * 10.0


## Oppdater statistikken etter ny forskning (beholder samme andel liv)
func refresh_stats() -> void:
	var frac := hp / max_hp
	def = player.unit_stats(type)
	form = player.unit_form(type)
	max_hp = def.hp
	hp = max_hp * frac


func is_military() -> bool:
	return type != "worker"


func cell() -> Vector2i:
	return map.tile_of(position)


func is_idle() -> bool:
	return state == S.IDLE


func display_name() -> String:
	return def.name


func _start_cell() -> Vector2i:
	var c := cell()
	return c if map.is_walkable(c, player.team) else map.nearest_walkable(c, player.team)


func _set_path_to_cell(goal: Vector2i) -> bool:
	_path = map.path_between(_start_cell(), goal, player.team)
	_path_i = 1 if _path.size() > 1 else 0
	return not _path.is_empty()


func _set_path_to_rect(r: Rect2i) -> bool:
	_path = map.path_to_rect(_start_cell(), r, player.team)
	_path_i = 1 if _path.size() > 1 else 0
	return not _path.is_empty()


# ------------------------------------------------------------------ ordre

func cmd_move(to: Vector2, attack := false) -> void:
	_clear_targets()
	_pending = {}
	attack_move = attack
	attack_dest = to
	_guarding = false
	var goal := map.nearest_walkable(map.tile_of(to), player.team)
	if _set_path_to_cell(goal):
		if map.tile_of(to) == goal:
			_path[_path.size() - 1] = to
		state = S.MOVE
	elif attack and _try_breach(map.tile_of(to)):
		pass  # ingen vei rundt: hugger seg gjennom fiendens mur først
	else:
		state = S.IDLE


func cmd_attack_unit(u: Unit) -> void:
	# Rambukken angriper bare bygninger; den kjører bort til enheten i stedet
	if def.get("only_buildings", false):
		cmd_move(u.position)
		return
	_clear_targets()
	_pending = {}
	attack_move = false
	_guarding = false
	target_unit = u
	state = S.ATTACK
	_repath_t = 0.0


func cmd_attack_building(b: Building) -> void:
	_clear_targets()
	_pending = {}
	attack_move = false
	_guarding = false
	target_building = b
	state = S.ATTACK
	_repath_t = 0.0


func cmd_stop() -> void:
	_clear_targets()
	_pending = {}
	attack_move = false
	_guarding = false
	_path = PackedVector2Array()
	state = S.IDLE


func _clear_targets() -> void:
	target_unit = null
	target_building = null


## Kalles når en ny bygning dukker opp: går stien gjennom den, finnes en ny vei til samme sted
func repath_if_blocked(r: Rect2) -> void:
	if _path_i >= _path.size():
		return
	for i in range(_path_i, _path.size()):
		if r.has_point(_path[i]):
			var last := _path[_path.size() - 1]
			if _set_path_to_cell(map.nearest_walkable(map.tile_of(last), player.team)):
				if map.is_walkable(map.tile_of(last), player.team):
					_path[_path.size() - 1] = last
			return


# ------------------------------------------------------------------ hver fysikkramme

func _physics_process(delta: float) -> void:
	if dead:
		return
	_anim += delta
	_cool = maxf(0.0, _cool - delta)
	_flash = maxf(0.0, _flash - delta)
	_scan_t -= delta
	match state:
		S.IDLE:
			if is_military() and _scan_t <= 0.0:
				_scan_t = 0.5
				_look_for_enemy(false)
		S.MOVE:
			if attack_move and _scan_t <= 0.0:
				_scan_t = 0.4
				if _look_for_enemy(true):
					return
			if _follow(delta):
				state = S.IDLE
				attack_move = false
		S.ATTACK:
			_attack(delta)
		_:
			_worker_state(delta)
	# Tegn bare på nytt når enheten er på skjermen (sparer mye på telefonen)
	if main.view_rect.has_point(position):
		queue_redraw()


## Overstyres av arbeideren
func _worker_state(_delta: float) -> void:
	pass


func _follow(delta: float) -> bool:
	if _path_i >= _path.size():
		return true
	var p := _path[_path_i]
	var to := p - position
	var step: float = def.speed * delta
	if to.length() > 0.01:
		facing = to.normalized()
	if to.length() <= step:
		position = p
		_path_i += 1
		return _path_i >= _path.size()
	position += to.normalized() * step
	return false


# ------------------------------------------------------------------ kamp

func _look_for_enemy(include_buildings: bool) -> bool:
	var sight: float = def.sight * GameMap.TILE
	var only_b: bool = def.get("only_buildings", false)
	if only_b:
		include_buildings = true
	var e: Unit = null if only_b else main.nearest_enemy_unit(position, sight, player.team)
	if e != null:
		var was_idle := state == S.IDLE
		var keep_move := attack_move
		var keep_dest := attack_dest
		cmd_attack_unit(e)
		attack_move = keep_move
		attack_dest = keep_dest
		if was_idle and not keep_move:
			_guarding = true
			_guard_pos = position
		return true
	if include_buildings:
		var b: Building = main.nearest_enemy_building(position, sight, player.team, only_b)
		if b != null:
			var keep_dest := attack_dest
			cmd_attack_building(b)
			attack_move = true
			attack_dest = keep_dest
			return true
	return false


## Ingen vei fram: finn den første fiendemuren på veien (via gjennombruddskartet, der fiendens
## mur regnes som åpen) og angrip den. Ordren den hadde, huskes og tas opp igjen etterpå.
func _try_breach(goal: Vector2i) -> bool:
	var g := goal
	if not map.is_walkable(g, player.team, true):
		var found := false
		for rr in range(1, 4):
			for y in range(-rr, rr + 1):
				for x in range(-rr, rr + 1):
					if not found and map.is_walkable(goal + Vector2i(x, y), player.team, true):
						g = goal + Vector2i(x, y)
						found = true
			if found:
				break
		if not found:
			return false
	var path := map.path_between(_start_cell(), g, player.team, true)
	for pt in path:
		var c := map.tile_of(pt)
		if map.is_walkable(c, player.team):
			continue
		var w = main.walls.get(c)
		if w == null or not is_instance_valid(w) or w.dead or w.player == player:
			return false
		var keep := {"unit": target_unit, "building": target_building, "dest": attack_dest, "attack": attack_move}
		cmd_attack_building(w)
		_pending = keep
		breaches += 1
		return true
	return false


var breaches := 0  # hvor mange ganger enheten har gått løs på en mur (brukes i testen)


func _in_range() -> bool:
	var reach: float = def.range * GameMap.TILE
	if target_unit != null:
		return position.distance_to(target_unit.position) <= maxf(reach, MELEE_REACH)
	return target_building.distance_to(position) <= maxf(reach, BUILDING_REACH)


func _target_valid() -> bool:
	if target_unit != null:
		return is_instance_valid(target_unit) and not target_unit.dead
	if target_building != null:
		return is_instance_valid(target_building) and not target_building.dead
	return false


func _attack(delta: float) -> void:
	if not _target_valid():
		_clear_targets()
		_after_fight()
		return
	# Gir opp jakten hvis fienden lokker den for langt hjemmefra
	if _guarding and position.distance_to(_guard_pos) > def.sight * GameMap.TILE * 2.0:
		var home := _guard_pos
		cmd_move(home)
		return
	var tpos: Vector2 = target_unit.position if target_unit != null else target_building.center()
	if _in_range():
		_path = PackedVector2Array()
		facing = (tpos - position).normalized() if tpos != position else facing
		if _cool <= 0.0:
			_cool = def.cooldown
			_hit()
		return
	# Gå nærmere. Finn ny sti av og til, siden målet kan flytte seg.
	_repath_t -= delta
	if _repath_t <= 0.0 or _path_i >= _path.size():
		_repath_t = 0.6
		var ok := false
		if target_unit != null:
			ok = _set_path_to_cell(map.nearest_walkable(target_unit.cell(), player.team))
			if ok:
				_path[_path.size() - 1] = target_unit.position
		else:
			ok = _set_path_to_rect(target_building.rect())
		if not ok:
			# Ingen vei: er det fiendens mur som stenger, hugger den seg gjennom
			var goal: Vector2i = target_unit.cell() if target_unit != null else target_building.cell
			if _try_breach(goal):
				return
			_clear_targets()
			_after_fight()
			return
	_follow(delta)


func _hit() -> void:
	if target_unit != null:
		var dmg := Defs.damage(def, target_unit.def)
		if def.range > 0.0:
			main.add_arrow(position + Vector2(0, -6), target_unit.position + Vector2(0, -4))
		target_unit.take_damage(dmg, self)
	else:
		var dmg: float = maxf(1.0, def.atk * def.vs_building)
		if def.range > 0.0:
			main.add_arrow(position + Vector2(0, -6), target_building.center())
		target_building.take_damage(dmg, self)


## Hva enheten gjør når målet er borte
func _after_fight() -> void:
	# Var dette et gjennombrudd, tas den opprinnelige ordren opp igjen
	if not _pending.is_empty():
		var p := _pending
		_pending = {}
		var u = p.unit
		var b = p.building
		if u != null and is_instance_valid(u) and not u.dead:
			cmd_attack_unit(u)
		elif b != null and is_instance_valid(b) and not b.dead:
			cmd_attack_building(b)
		elif p.attack:
			cmd_move(p.dest, true)
			return
		else:
			state = S.IDLE
			return
		attack_move = p.attack
		attack_dest = p.dest
		return
	if attack_move:
		cmd_move(attack_dest, true)
	elif _guarding:
		var home := _guard_pos
		if is_military() and _look_for_enemy(false):
			_guarding = true
			_guard_pos = home
			return
		_guarding = false
		cmd_move(home)
	else:
		state = S.IDLE
		if is_military():
			_scan_t = 0.0


func take_damage(amount: float, from: Node2D) -> void:
	if dead:
		return
	hp -= amount
	_flash = 0.15
	main.on_damaged(self, from)
	if hp <= 0.0:
		if from != null and is_instance_valid(from):
			from.player.stats.kills += 1
		die()
		return
	# Soldater som står i ro, slår tilbake
	if from != null and is_instance_valid(from) and is_military() and state == S.IDLE:
		_guard_pos = position
		if from is Unit:
			cmd_attack_unit(from)
		else:
			cmd_attack_building(from)
		_guarding = true


func die() -> void:
	if dead:
		return
	dead = true
	main.on_unit_died(self)
	queue_free()


# ------------------------------------------------------------------ tegning

func _draw() -> void:
	draw_set_transform(Vector2(0, 7), 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 8.0, Color(0, 0, 0, 0.3))
	if selected:
		draw_arc(Vector2.ZERO, 12.0, 0.0, TAU, 28, Color(0.4, 1.0, 0.4), 3.0)
	draw_set_transform(Vector2.ZERO)
	var moving := state in [S.MOVE, S.TO_RES, S.TO_TOWN, S.TO_BUILD] or (state == S.ATTACK and not _path.is_empty())
	var o := Vector2(0, -absf(sin(_anim * 14.0)) * 2.0 if moving else 0.0)
	_draw_body(o)
	if _flash > 0.0:
		draw_circle(o, 7.0, Color(1, 0.2, 0.1, 0.6))
	if selected or hp < max_hp:
		var w := 18.0
		draw_rect(Rect2(-w * 0.5, -19, w, 4), Color(0, 0, 0, 0.6))
		var f := hp / max_hp
		draw_rect(Rect2(-w * 0.5 + 1, -18, (w - 2) * f, 2), Color(0.3, 0.9, 0.3).lerp(Color(0.95, 0.2, 0.15), 1.0 - f))


func _draw_body(o: Vector2) -> void:
	var col := player.color
	var dir := facing
	match type:
		"sword":
			draw_circle(o, 7.0, col)
			draw_circle(o + Vector2(0, -8), 4.5, Color(0.93, 0.78, 0.62))
			draw_arc(o + Vector2(0, -9), 4.5, PI, TAU, 10, Color(0.6, 0.6, 0.65), 3.0)  # hjelm
			var swing := 0.0
			if state == S.ATTACK and _cool > def.cooldown - 0.25:
				swing = -1.2
			var hand := o + dir.orthogonal() * 6.0
			var blade := 17.0 if form == "longsword" else 12.0
			draw_line(hand, hand + dir.rotated(swing) * blade, Color(0.85, 0.85, 0.9), 2.5)
			draw_circle(o - dir.orthogonal() * 6.0, 4.0, col.darkened(0.35))  # skjold
			if form == "longsword":
				draw_line(o + Vector2(0, -13), o + Vector2(-3, -18), Color(0.85, 0.15, 0.15), 3.0)  # fjærbusk
		"archer":
			draw_circle(o, 6.0, col)
			draw_circle(o + Vector2(0, -7), 4.0, Color(0.93, 0.78, 0.62))
			draw_arc(o + Vector2(0, -8), 4.5, PI, TAU, 10, Color(0.25, 0.45, 0.2), 2.5)  # hette
			var bc := o + dir * 7.0
			if form == "crossbow":
				# Armbrøst: stokk framover og bue på tvers
				draw_line(o, o + dir * 12.0, Color(0.45, 0.30, 0.15), 2.5)
				draw_line(o + dir * 10.0 + dir.orthogonal() * 6.0, o + dir * 10.0 - dir.orthogonal() * 6.0, Color(0.5, 0.32, 0.15), 2.0)
			else:
				draw_arc(bc, 7.0, dir.angle() - 1.2, dir.angle() + 1.2, 10, Color(0.5, 0.32, 0.15), 2.0)
		"spear":
			draw_circle(o, 6.5, col)
			draw_circle(o + Vector2(0, -8), 4.2, Color(0.93, 0.78, 0.62))
			draw_arc(o + Vector2(0, -9), 4.2, PI, TAU, 10, Color(0.55, 0.45, 0.3), 2.5)  # lærhette
			var thrust := 4.0 if state == S.ATTACK and _cool > def.cooldown - 0.25 else 0.0
			var base := o + dir.orthogonal() * 5.0 - dir * 6.0
			var tip := base + dir * (22.0 + thrust)
			draw_line(base, tip, Color(0.50, 0.34, 0.18), 2.0)
			draw_colored_polygon(PackedVector2Array([tip + dir * 5.0, tip + dir.orthogonal() * 2.5, tip - dir.orthogonal() * 2.5]), Color(0.8, 0.8, 0.85))
		"scout", "knight":
			_draw_horse(o, dir, col)
		"ram":
			_draw_ram(o, dir, col)
		_:
			draw_circle(o, 6.0, col)
			draw_circle(o + Vector2(0, -7), 4.0, Color(0.93, 0.78, 0.62))


## Rytter: hest sett ovenfra-skrått, med rytteren oppå
func _draw_horse(o: Vector2, dir: Vector2, col: Color) -> void:
	var horse := Color(0.45, 0.30, 0.18) if type == "scout" else (Color(0.25, 0.25, 0.28) if form == "heavyknight" else Color(0.85, 0.85, 0.85))
	var side := 1.0 if dir.x >= 0.0 else -1.0
	var gallop := sin(_anim * 16.0) * 2.0 if state in [S.MOVE, S.ATTACK] and not _path.is_empty() else 0.0
	# Bein
	for k in 4:
		var x := -8.0 + k * 5.0
		draw_line(o + Vector2(x * side, 2), o + Vector2(x * side + (gallop if k % 2 == 0 else -gallop), 9), horse.darkened(0.4), 2.0)
	# Kropp og hode
	draw_set_transform(o + Vector2(0, 1), 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, 11.0, horse)
	draw_set_transform(Vector2.ZERO)
	draw_circle(o + Vector2(11 * side, -5), 4.0, horse)
	draw_line(o + Vector2(-11 * side, -1), o + Vector2(-15 * side, 5), horse.darkened(0.3), 2.0)  # hale
	if type == "knight":
		draw_rect(Rect2(o + Vector2(-7, -3), Vector2(14, 5)), col)  # skabrak i lagfargen
	# Rytter
	draw_circle(o + Vector2(0, -7), 5.0, col)
	draw_circle(o + Vector2(0, -14), 3.8, Color(0.93, 0.78, 0.62))
	if type == "knight":
		draw_arc(o + Vector2(0, -14), 4.0, PI, TAU, 10, Color(0.7, 0.7, 0.75), 3.0)
		var swing := -1.0 if state == S.ATTACK and _cool > def.cooldown - 0.25 else 0.0
		var hand := o + Vector2(5 * side, -8)
		draw_line(hand, hand + dir.rotated(swing) * 13.0, Color(0.85, 0.85, 0.9), 2.5)
	else:
		var hand := o + Vector2(5 * side, -8)
		draw_line(hand, hand + dir * 9.0, Color(0.55, 0.40, 0.25), 2.0)


## Rambukk: hjul, tak av planker og en tømmerstokk som støter fram
func _draw_ram(o: Vector2, dir: Vector2, col: Color) -> void:
	var side := 1.0 if dir.x >= 0.0 else -1.0
	var hit := 5.0 if state == S.ATTACK and _cool > def.cooldown - 0.4 else 0.0
	for k in [-1, 1]:
		draw_circle(o + Vector2(k * 9, 8), 4.0, Color(0.30, 0.20, 0.10))
	draw_rect(Rect2(o + Vector2(-14, -4), Vector2(28, 12)), Color(0.50, 0.34, 0.18))
	draw_colored_polygon(PackedVector2Array([o + Vector2(-16, -2), o + Vector2(0, -14), o + Vector2(16, -2)]), Color(0.42, 0.28, 0.14))
	draw_line(o + Vector2(-16, -2), o + Vector2(16, -2), col, 2.5)
	var tip := o + Vector2((18 + hit) * side, 2)
	draw_line(o + Vector2(-10 * side, 2), tip, Color(0.35, 0.22, 0.1), 5.0)
	draw_circle(tip, 3.5, Color(0.55, 0.55, 0.6))
