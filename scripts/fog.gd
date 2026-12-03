class_name Fog
extends Sprite2D
## Fog of war. Hvert lag har to tabeller med én verdi per rute:
##   explored – ruta er sett minst én gang (terreng og bygninger huskes, men ikke soldater)
##   visible  – ruta ses akkurat nå av en enhet eller bygning
## Regnes ut 5 ganger i sekundet. Tåken tegnes som ett lite bilde (én piksel per rute) som
## forstørres med utjevning, så kantene blir myke. Svart = aldri sett, mørk = sett før, klar = ses nå.
## Når fog of war er slått av i menyen, er alt synlig for begge lag.

const UPDATE := 0.2
const BUILDING_SIGHT := 5.0

var main: Node
var map: GameMap
var enabled := true
var ready_ := false  # satt opp (spillere og baser finnes)
var explored: Array[PackedByteArray] = []
var visible_now: Array[PackedByteArray] = []
var img: Image
var tex: ImageTexture
var _t := 0.0
var _circles := {}  # radius (ruter) -> halv bredde per rad
var _bytes := PackedByteArray()


func setup(m: Node, on: bool) -> void:
	main = m
	map = m.map
	enabled = on
	for t in 2:
		var e := PackedByteArray()
		e.resize(GameMap.W * GameMap.H)
		e.fill(0 if on else 1)
		explored.append(e)
		var v := PackedByteArray()
		v.resize(GameMap.W * GameMap.H)
		v.fill(0 if on else 1)
		visible_now.append(v)
	img = Image.create(GameMap.W, GameMap.H, false, Image.FORMAT_LA8)
	_bytes.resize(GameMap.W * GameMap.H * 2)
	tex = ImageTexture.create_from_image(img)
	texture = tex
	centered = false
	scale = Vector2(GameMap.TILE, GameMap.TILE)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	z_index = 40
	visible = on
	ready_ = true
	if on:
		refresh()


func sees(team: int, c: Vector2i) -> bool:
	if not enabled:
		return true
	if c.x < 0 or c.y < 0 or c.x >= GameMap.W or c.y >= GameMap.H:
		return false
	return visible_now[team][c.y * GameMap.W + c.x] != 0


func knows(team: int, c: Vector2i) -> bool:
	if not enabled:
		return true
	if c.x < 0 or c.y < 0 or c.x >= GameMap.W or c.y >= GameMap.H:
		return false
	return explored[team][c.y * GameMap.W + c.x] != 0


## Er noen av rutene til en bygning sett (eller sett før)?
func building_known(team: int, b: Building) -> bool:
	if not enabled:
		return true
	for y in b.size:
		for x in b.size:
			if knows(team, b.cell + Vector2i(x, y)):
				return true
	return false


func _process(delta: float) -> void:
	if not enabled:
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = UPDATE
	refresh()


var _tick := 0


## Ditt lag regnes ut hver gang (det er det du ser). AI-lagene trenger det sjeldnere,
## for AI-en tenker bare én gang i sekundet.
func refresh() -> void:
	_tick += 1
	for p in main.players:
		if p == main.me or _tick % 3 == 0 or _tick == 1:
			_compute(p)
	_apply_to_view()


## Hva laget ser akkurat nå: en sirkel rundt hver enhet og bygning.
## Enheter som står på samme rute med samme synsvidde regnes bare én gang, og sirkelen
## fylles rad for rad (raskere enn rute for rute med forskyvninger).
func _compute(p: Player) -> void:
	var vis := visible_now[p.team]
	var exp := explored[p.team]
	vis.fill(0)
	var w := GameMap.W
	var h := GameMap.H
	var done := {}
	for u in p.units:
		var c := map.tile_of(u.position)
		var r := int(u.def.sight)
		var key := (c.y * w + c.x) * 32 + r
		if not done.has(key):
			done[key] = true
			_stamp(vis, exp, c.x, c.y, r, w, h)
	for b in p.buildings:
		var c: Vector2i = b.cell + Vector2i(b.size / 2, b.size / 2)
		_stamp(vis, exp, c.x, c.y, int(b.def.get("sight", BUILDING_SIGHT)) + b.size / 2, w, h)


func _stamp(vis: PackedByteArray, exp: PackedByteArray, cx: int, cy: int, r: int, w: int, h: int) -> void:
	var spans := _spans(r)
	for dy in range(-r, r + 1):
		var y := cy + dy
		if y < 0 or y >= h:
			continue
		var half: int = spans[dy + r]
		var x0 := maxi(0, cx - half)
		var x1 := mini(w - 1, cx + half)
		var row := y * w
		for x in range(x0, x1 + 1):
			vis[row + x] = 1
			exp[row + x] = 1


## Halv bredde på hver rad i en sirkel med radius r
func _spans(r: int) -> PackedInt32Array:
	if _circles.has(r):
		return _circles[r]
	var out := PackedInt32Array()
	for dy in range(-r, r + 1):
		out.append(int(floor(sqrt(float(r * r + r - dy * dy)))))
	_circles[r] = out
	return out


## Oppdater tåkebildet og skjul fiender du ikke ser (bare for deg, lag 0)
func _apply_to_view() -> void:
	var me: Player = main.me
	var vis := visible_now[me.team]
	var exp := explored[me.team]
	var n := GameMap.W * GameMap.H
	for i in n:
		_bytes[i * 2] = 0
		_bytes[i * 2 + 1] = 0 if vis[i] != 0 else (130 if exp[i] != 0 else 255)
	img.set_data(GameMap.W, GameMap.H, false, Image.FORMAT_LA8, _bytes)
	tex.update(img)
	for p in main.players:
		if p == me:
			continue
		for u in p.units:
			u.visible = sees(me.team, map.tile_of(u.position))
		for b in p.buildings:
			b.visible = building_known(me.team, b)
