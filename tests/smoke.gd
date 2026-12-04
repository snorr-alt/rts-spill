extends Node
## Fast test som kjøres ved hver bygging (se ci/build_apk.sh). Spiller uten skjerm.
##
## Del A – du mot en fiende som står stille (AI-en er slått av):
##  1. kartet: begge lag har rådhus og 3 arbeidere, alle fire ressurser ligger nær basen
##  2. trykk velger en arbeider, trykk på en ressurs setter den i arbeid
##  3. tre, mat, gull og stein kommer inn i telleren
##  4. folketallet stopper på 5 til det finnes hus
##  5. bygge hus via byggemenyen (plasser + bekreft) – folketallet går til 10
##  5b. sagbruk ved skogen: veden leveres der i stedet for i rådhuset
##  5c. mølle og gård: arbeideren som bygger gården, dyrker den; tom gård blir liggende,
##      bonden bruker tid på å så den på nytt, og så høstes den igjen
##  5d. samlingspunkt: ny arbeider fra rådhuset går rett til ressursen punktet står på
## (Sett miljøvariabelen ONLY_D=1 for å kjøre bare del D.)
##  6. bygge brakker; skytebane, stall, tårn og spydmann er låst i mørketiden
##  6b. føydaltid i rådhuset (krever to av sagbruk/gruveleir/mølle/brakker), så låses alt opp
##  6c. trene sverdmann, spydmann, bueskytter, speider og ridder
##  6d. styrketrekanten: spydmann mot rytter, rytter mot bueskytter, bueskytter mot fotfolk
##  7. sverdmannen angriper av seg selv en fiende som kommer nær, bueskytteren skyter på avstand
##  7b. tårnet skyter fiender innen rekkevidde
##  8. soldater river en fiendebygning, og rutene blir gangbare igjen
##  9. en soldat som blir angrepet, slår tilbake
## 11. mur stenger, port slipper egne gjennom men ikke fienden, låst port stenger alle
## 11b. fienden hugger seg gjennom muren for å nå et mål på innsiden
## 11c. verksted og rambukk: river bygninger, angriper ikke enheter, tåler piler
## 10. seier når fienden har mistet rådhuset og alle enheter
##
## Del B – AI mot AI på normal: begge bygger hus, leveringsplasser og brakker, går opp i
## føydaltid, bygger skytebane, trener flere typer soldater og angriper.
## Skriver også ut hvor fort spillet går (sekunder spilltid per sekund), som mål på ytelsen.

const SPEED := 8.0

var main: Main
var _failed := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Main.skip_menu = true
	Main.seed_override = int(Time.get_unix_time_from_system()) % 100000
	print("Frø: ", Main.seed_override)
	_speed(SPEED)
	# Vakt: stopper testen med en feilmelding hvis den henger (f.eks. etter en skriptfeil)
	get_tree().create_timer(480.0, true, false, true).timeout.connect(func() -> void: _fail("testen brukte over 8 minutter og ble stoppet"))
	_run()


func _speed(s: float) -> void:
	Engine.physics_ticks_per_second = int(60 * s)
	Engine.max_physics_steps_per_frame = 16
	Engine.time_scale = s


func _fail(msg: String) -> void:
	if _failed:
		return
	_failed = true
	printerr("SMOKE FEIL: ", msg)
	get_tree().quit(1)


func _wait(game_seconds: float) -> void:
	await get_tree().create_timer(game_seconds, true, true).timeout


func _wait_until(cond: Callable, game_seconds: float) -> bool:
	var t := 0.0
	while t < game_seconds:
		if cond.call():
			return true
		await _wait(0.25)
		t += 0.25
	return cond.call()


## Gjør en bygning ferdig med en gang (for å spare tid i testen; byggingen er testet i 5)
func _finish(b: Building) -> void:
	if b != null and not b.complete:
		b.build(999.0)


func _spot(size: int, near: Vector2i) -> Vector2i:
	for r in range(3, 26):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var c := near + Vector2i(x, y)
				if main.map.can_place(c - Vector2i(1, 1), size + 2):
					return c
	return Vector2i(-1, -1)


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	main = get_tree().current_scene as Main
	if main == null:
		_fail("fant ikke hovedscenen")
		return
	for a in main.ais:
		a.set_process(false)
	if OS.get_environment("ONLY_D") == "1":
		await _part_d()
		get_tree().quit(0)
		return
	if not await _part_a():
		return
	if not await _part_b():
		return
	if not await _part_c():
		return
	if not await _part_d():
		return
	print("SMOKE OK")
	get_tree().quit(0)


func _part_a() -> bool:
	var map := main.map
	var me := main.me
	var foe := main.players[1]
	var tc := me.town()

	# 1
	if tc == null or foe.town() == null or me.units.size() != 3 or foe.units.size() != 3:
		_fail("feil oppstart")
		return false
	var near := {}
	for k: String in Defs.RES_ORDER:
		var r := map.nearest_adjacent(map.nearest_walkable(tc.cell + Vector2i(1, 3)), func(c: Vector2i) -> bool: return map.kind_at(c) == k)
		if r.is_empty() or Vector2(r.target).distance_to(Vector2(tc.cell)) > 16.0:
			_fail("fant ikke %s nær basen" % k)
			return false
		near[k] = r.target
	print("1 ok: ressurser ved basen ", near)

	# 1b: fog of war
	await _wait(0.5)
	var fog := main.fog
	if not fog.enabled:
		_fail("fog of war skulle være på som standard")
		return false
	if not fog.sees(0, tc.cell) or fog.knows(0, foe.town().cell):
		_fail("feil sikt ved start: ser egen base %s, kjenner fiendens %s" % [fog.sees(0, tc.cell), fog.knows(0, foe.town().cell)])
		return false
	for u in foe.units:
		if u.visible:
			_fail("fiendens arbeidere skulle vært skjult i tåken")
			return false
	if foe.town().visible:
		_fail("fiendens rådhus skulle vært skjult før det er oppdaget")
		return false
	if main.unit_at(foe.units[0].position) != null:
		_fail("kunne velge en fiende som er skjult i tåken")
		return false
	print("1b ok: fog of war skjuler fienden")

	# 2
	var w: Worker = me.units[0]
	main.tap_world(w.position)
	if main.selected.size() != 1:
		_fail("trykk på arbeider valgte den ikke")
		return false
	w = main.selected[0]
	main.tap_world(map.center_of(near.wood))
	if w.state != Unit.S.TO_RES or w.kind != "wood":
		_fail("arbeideren gikk ikke til treet")
		return false
	main.clear_selection()
	print("2 ok")

	# 3
	(me.units[1] as Worker).cmd_gather(near.food)
	(me.units[2] as Worker).cmd_gather(near.gold)
	var before: Dictionary = me.res.duplicate()
	if not await _wait_until(func() -> bool: return me.res.wood >= before.wood + 10 and me.res.food >= before.food + 10 and me.res.gold >= before.gold + 10, 90.0):
		_fail("ressursene kom ikke hjem: %s" % str(me.res))
		return false
	(me.units[2] as Worker).cmd_gather(near.stone)
	if not await _wait_until(func() -> bool: return me.res.stone >= before.stone + 10, 60.0):
		_fail("steinen kom ikke hjem")
		return false
	(me.units[2] as Worker).cmd_auto_gather("wood")
	print("3 ok: ", me.res)

	# 4
	me.res.food = 500
	if me.pop_cap() != 5:
		_fail("folketallet skulle starte på 5, er %d" % me.pop_cap())
		return false
	if not tc.train("worker") or not tc.train("worker"):
		_fail("kunne ikke trene to arbeidere")
		return false
	if tc.can_train("worker"):
		_fail("kunne trene forbi folketallet")
		return false
	if not await _wait_until(func() -> bool: return me.units.size() == 5, 40.0):
		_fail("arbeiderne ble ikke ferdige")
		return false
	print("4 ok: folk %d/%d" % [me.pop(), me.pop_cap()])

	# 5
	me.res.wood = 1000
	var spot := _spot(2, tc.cell + Vector2i(-4, 0))
	var builders: Array[Unit] = [me.units[3], me.units[4]]
	main._set_selection(builders)
	main.open_build_menu(true)
	main.start_placing("house")
	main._ghost_world = map.center_of(spot) + Vector2(GameMap.TILE, GameMap.TILE) * 0.5
	await get_tree().process_frame
	await get_tree().process_frame
	if main.place_cell != spot:
		_fail("spøkelseshuset står feil: %s, ville %s" % [main.place_cell, spot])
		return false
	main.confirm_placing()
	if me.count_buildings("house") != 1:
		_fail("huset ble ikke plassert")
		return false
	main.clear_selection()
	if not await _wait_until(func() -> bool: return me.pop_cap() == 10, 40.0):
		_fail("huset ble ikke ferdig")
		return false
	await _wait(1.0)
	for b in builders:
		if b.is_idle():
			_fail("bygger gikk ikke tilbake til arbeid")
			return false
	print("5 ok: folk %d/%d" % [me.pop(), me.pop_cap()])

	# 5b
	var wood_worker := me.units[0] as Worker
	var forest := map.nearest_adjacent_tile(map.nearest_walkable(tc.cell + Vector2i(1, 3)), GameMap.T.TREE)
	var lspot := Vector2i(-1, -1)
	for rr in range(1, 6):
		for y in range(-rr, rr + 1):
			for x in range(-rr, rr + 1):
				if lspot.x < 0 and map.can_place(forest.goal + Vector2i(x, y), 2) and Vector2(x, y).length() > 1.5:
					lspot = forest.goal + Vector2i(x, y)
	var lumber := main.place_building(me, "lumber", lspot, [wood_worker])
	if lumber == null:
		_fail("sagbruket ble ikke plassert")
		return false
	if not await _wait_until(func() -> bool: return lumber.complete, 60.0):
		_fail("sagbruket ble ikke ferdig")
		return false
	wood_worker.cmd_auto_gather("wood")
	if not await _wait_until(func() -> bool: return lumber.received >= 10, 60.0):
		_fail("ingen ved ble levert på sagbruket (rådhuset fikk %d)" % tc.received)
		return false
	print("5b ok: leverer ved på sagbruket")

	# 5c
	var farmer := me.units[1] as Worker
	var mill := main.place_building(me, "mill", _spot(2, tc.cell + Vector2i(0, -5)), [farmer])
	_finish(mill)
	var fspot := _spot(2, mill.cell + Vector2i(0, -3))
	var farm := main.place_building(me, "farm", fspot, [farmer])
	if farm == null:
		_fail("gården ble ikke plassert")
		return false
	if map.is_walkable(fspot) == false:
		_fail("gården skal kunne gås over")
		return false
	if not await _wait_until(func() -> bool: return farmer.farm == farm and farmer.state == Unit.S.GATHER, 60.0):
		_fail("byggeren begynte ikke å dyrke gården")
		return false
	var food0: int = me.res.food
	if not await _wait_until(func() -> bool: return me.res.food >= food0 + 10, 40.0):
		_fail("maten fra gården kom ikke hjem")
		return false
	# Tom gård blir liggende og må sås på nytt; bonden blir og sår
	farm.food = 2
	if not await _wait_until(func() -> bool: return farm.needs_sowing(), 20.0):
		_fail("gården ble aldri tom")
		return false
	if not is_instance_valid(farm) or farm.dead:
		_fail("tom gård forsvant")
		return false
	await _wait(1.0)
	if farmer.farm != farm or not farmer.is_sowing():
		_fail("bonden sår ikke den tomme gården (tilstand %d)" % farmer.state)
		return false
	var sow_start := main.game_time
	if not await _wait_until(func() -> bool: return farm.food == Defs.BUILDINGS.farm.food, 30.0):
		_fail("gården ble ikke sådd ferdig (%d %%)" % int(farm.sow_progress * 100))
		return false
	var sow_used := main.game_time - sow_start + 1.0
	if sow_used < Defs.BUILDINGS.farm.sow_time * 0.8:
		_fail("såingen gikk for fort (%.1f s)" % sow_used)
		return false
	if not await _wait_until(func() -> bool: return farm.food < Defs.BUILDINGS.farm.food, 10.0):
		_fail("bonden begynte ikke å høste igjen etter såingen")
		return false
	print("5c ok: gård dyrkes, tom gård blir sådd på nytt (%.0f s) og høstes igjen" % sow_used)

	# 5d
	me.res.food += 200
	main.select_building(tc)
	main.tap_world(map.center_of(near.gold))
	if tc.rally == Vector2.INF:
		_fail("samlingspunktet ble ikke satt")
		return false
	main.clear_selection()
	var n_before := me.units.size()
	if not tc.train("worker"):
		_fail("kunne ikke trene arbeider til samlingspunktet")
		return false
	if not await _wait_until(func() -> bool: return me.units.size() > n_before, 20.0):
		_fail("arbeideren ble ikke ferdig")
		return false
	var newbie := me.units[-1] as Worker
	if newbie.kind != "gold" or not newbie.is_gathering():
		_fail("ny arbeider gikk ikke til gullet ved samlingspunktet")
		return false
	tc.rally = Vector2.INF
	print("5d ok: samlingspunkt")

	# 5e: trykk på egen bygning med en arbeider valgt
	var tw := me.units[2] as Worker
	tw.carry = 0
	main._set_selection([tw] as Array[Unit])
	main.tap_world(tc.center())
	if main.selected_building != tc or not main.selected.is_empty():
		_fail("trykk på rådhuset med en arbeider valgt valgte ikke rådhuset")
		return false
	var site := main.place_building(me, "house", _spot(2, tc.cell + Vector2i(-6, -6)), [])
	main._set_selection([tw] as Array[Unit])
	main.tap_world(site.center())
	if tw.target_building != site or main.selected_building == site:
		_fail("trykk på byggeplassen skulle sende arbeideren for å bygge")
		return false
	main._set_selection([tw] as Array[Unit])
	main.tap_world(site.center())
	main.tap_world(site.center())
	if main.selected_building != site:
		_fail("dobbelttrykk på byggeplassen valgte den ikke")
		return false
	main.clear_selection()
	_finish(site)
	print("5e ok: trykk på egen bygning velger den, byggeplass gir jobb, dobbelttrykk velger")

	# 5f: knappen for ledige arbeidere – ett trykk = én arbeider, neste trykk = neste, dobbelttrykk = alle
	var idlers: Array[Unit] = [me.units[3], me.units[4]]
	for u in idlers:
		u.cmd_stop()
	main.select_idle()
	if main.selected.size() != 1 or not main.selected[0].is_idle():
		_fail("knappen valgte ikke én ledig arbeider")
		return false
	var first_idle: Unit = main.selected[0]
	await _wait(1.0)
	main.select_idle()
	if main.selected.size() != 1 or main.selected[0] == first_idle:
		_fail("andre trykk valgte ikke neste ledige arbeider")
		return false
	main.select_idle()
	if main.selected.size() != main.idle_workers().size():
		_fail("dobbelttrykk valgte ikke alle ledige (%d av %d)" % [main.selected.size(), main.idle_workers().size()])
		return false
	for u in idlers:
		(u as Worker).cmd_auto_gather("wood")
	main.clear_selection()
	print("5f ok: ledig arbeider – én om gangen, dobbelttrykk velger alle")

	# 6
	var bspot := _spot(3, tc.cell + Vector2i(4, 0))
	var bk := main.place_building(me, "barracks", bspot, [me.units[3], me.units[4]])
	if bk == null:
		_fail("brakkene ble ikke plassert")
		return false
	if not await _wait_until(func() -> bool: return bk.complete, 60.0):
		_fail("brakkene ble ikke ferdige")
		return false
	me.res = {"wood": 3000, "food": 3000, "gold": 3000, "stone": 3000}
	for t: String in ["range", "stable", "tower"]:
		if me.build_block_reason(t) == "":
			_fail("%s skulle vært låst i mørketiden" % t)
			return false
	if bk.can_train("spear"):
		_fail("spydmann skulle vært låst i mørketiden")
		return false
	print("6 ok: brakker, føydale ting er låst")

	# 6b
	for h in 4:
		_finish(main.place_building(me, "house", _spot(2, tc.cell + Vector2i(-8, 6 - h * 3)), []))
	if not tc.train("feudal"):
		_fail("kunne ikke starte føydaltid: %s" % me.feudal_block_reason())
		return false
	if tc.can_train("worker") or tc.can_train("feudal"):
		_fail("rådhuset skulle vært opptatt med forskningen")
		return false
	if not await _wait_until(func() -> bool: return me.age == 1, 70.0):
		_fail("føydaltid ble ikke ferdig")
		return false
	for t: String in ["range", "stable", "tower"]:
		if me.build_block_reason(t) != "":
			_fail("%s er fortsatt låst: %s" % [t, me.build_block_reason(t)])
			return false
	print("6b ok: føydaltid")

	# 6c
	var rg := main.place_building(me, "range", _spot(3, tc.cell + Vector2i(8, 0)), [])
	var st := main.place_building(me, "stable", _spot(3, tc.cell + Vector2i(8, 6)), [])
	_finish(rg)
	_finish(st)
	var ok_train := bk.train("sword") and bk.train("spear") and rg.train("archer") and st.train("scout") and st.train("knight")
	if not ok_train:
		_fail("kunne ikke trene alle soldattypene")
		return false
	if not await _wait_until(func() -> bool: return me.military().size() == 5, 60.0):
		_fail("soldatene ble ikke ferdige (%d)" % me.military().size())
		return false
	var sword: Unit = null
	var archer: Unit = null
	for u in me.military():
		if u.type == "sword":
			sword = u
		elif u.type == "archer":
			archer = u
	# De andre soldatene sendes bort, så de ikke tar fiendene i del 7
	for u in me.military():
		if u != sword and u != archer:
			u.cmd_move(map.center_of(map.nearest_walkable(tc.cell + Vector2i(-12, -10))))
	print("6c ok: alle soldattyper")

	# 6d
	var D := Defs.UNITS
	var checks := [
		["spydmann mot ridder", Defs.damage(D.spear, D.knight), Defs.damage(D.sword, D.knight)],
		["ridder mot bueskytter", Defs.damage(D.knight, D.archer), Defs.damage(D.knight, D.sword)],
		["bueskytter mot sverdmann", Defs.damage(D.archer, D.sword), Defs.damage(D.archer, D.knight)],
	]
	for c in checks:
		if c[1] <= c[2]:
			_fail("styrketrekanten stemmer ikke: %s gir %d, sammenlignet med %d" % c)
			return false
	print("6d ok: styrketrekant ", checks)

	# 6e: smie
	me.res = {"wood": 5000, "food": 5000, "gold": 5000, "stone": 5000}
	var smithy := main.place_building(me, "smithy", _spot(3, tc.cell + Vector2i(0, 8)), [])
	if smithy == null:
		_fail("smia ble ikke plassert")
		return false
	_finish(smithy)
	var atk0: float = sword.def.atk
	var range0: float = archer.def.range
	if not smithy.train("melee_atk1"):
		_fail("kunne ikke forske smiing: %s" % smithy.train_block_reason("melee_atk1"))
		return false
	if smithy.can_train("melee_atk2"):
		_fail("nivå 2 skulle vært låst")
		return false
	if not await _wait_until(func() -> bool: return me.techs.has("melee_atk1"), 40.0):
		_fail("smiing ble ikke ferdig")
		return false
	smithy.train("arch_atk1")
	if not await _wait_until(func() -> bool: return me.techs.has("arch_atk1"), 40.0):
		_fail("fjærpiler ble ikke ferdig")
		return false
	if sword.def.atk != atk0 + 1 or archer.def.range != range0 + 1:
		_fail("oppgraderingene virket ikke på soldatene som finnes (angrep %d, rekkevidde %.1f)" % [sword.def.atk, archer.def.range])
		return false
	print("6e ok: smie – angrep %d→%d, rekkevidde %.1f→%.1f" % [atk0, sword.def.atk, range0, archer.def.range])

	# 6f: økonomi, borgtid og enhetsoppgraderinger
	var rate0: float = me.gather_rate("wood")
	if not lumber.train("double_axe"):
		_fail("kunne ikke forske dobbeløks: %s" % lumber.train_block_reason("double_axe"))
		return false
	if not await _wait_until(func() -> bool: return me.techs.has("double_axe"), 40.0):
		_fail("dobbeløks ble ikke ferdig")
		return false
	if me.gather_rate("wood") <= rate0:
		_fail("dobbeløks ga ikke raskere hogst")
		return false
	if not tc.train("castle"):
		_fail("kunne ikke starte borgtid: %s" % tc.train_block_reason("castle"))
		return false
	if not await _wait_until(func() -> bool: return me.age == 2, 100.0):
		_fail("borgtid ble ikke ferdig")
		return false
	var hp0: float = sword.max_hp
	if not bk.train("up_longsword"):
		_fail("kunne ikke forske langsverd: %s" % bk.train_block_reason("up_longsword"))
		return false
	if not await _wait_until(func() -> bool: return me.techs.has("up_longsword"), 60.0):
		_fail("langsverd ble ikke ferdig")
		return false
	if sword.form != "longsword" or sword.max_hp <= hp0 or sword.display_name() != "Langsverdmann":
		_fail("sverdmannen ble ikke langsverdmann (%s, liv %d)" % [sword.display_name(), sword.max_hp])
		return false
	print("6f ok: dobbeløks, borgtid, langsverdmann (liv %d→%d)" % [hp0, sword.max_hp])

	# 7
	var foe_tc := foe.town()
	var victim := main.spawn_unit(foe, "worker", foe_tc)
	victim.position = map.center_of(map.nearest_walkable(sword.cell() + Vector2i(3, 0)))
	victim.cmd_stop()
	var victim_ref: WeakRef = weakref(victim)
	if not await _wait_until(func() -> bool: return victim_ref.get_ref() == null, 30.0):
		_fail("sverdmannen angrep ikke fienden ved siden av")
		return false
	await _wait(3.0)  # la sverdmannen gå hjem
	var target := main.spawn_unit(foe, "worker", foe_tc)
	target.position = map.center_of(map.nearest_walkable(archer.cell() + Vector2i(0, -4)))
	target.cmd_stop()
	var target_ref: WeakRef = weakref(target)
	sword.cmd_move(map.center_of(map.nearest_walkable(tc.cell + Vector2i(-12, -10))))
	archer.cmd_attack_unit(target)
	var arrows0 := main.arrows_fired
	if not await _wait_until(func() -> bool: return target_ref.get_ref() == null, 30.0):
		_fail("bueskytteren drepte ikke målet")
		return false
	if main.arrows_fired - arrows0 < 3:
		_fail("bueskytteren skjøt bare %d piler" % (main.arrows_fired - arrows0))
		return false
	print("7 ok: nærkamp og bueskyting")

	# 7b
	var tspot := _spot(1, tc.cell + Vector2i(-4, -4))
	var tower := main.place_building(me, "tower", tspot, [])
	_finish(tower)
	var tv := main.spawn_unit(foe, "worker", foe_tc)
	tv.position = map.center_of(map.nearest_walkable(tspot + Vector2i(4, 0)))
	tv.cmd_stop()
	var tv_ref: WeakRef = weakref(tv)
	if not await _wait_until(func() -> bool: return tv_ref.get_ref() == null, 30.0):
		_fail("tårnet skjøt ikke fienden")
		return false
	print("7b ok: tårnet skyter")

	# 7c: borgen
	var cspot := _spot(4, tc.cell + Vector2i(0, -9))
	var castle := main.place_building(me, "castle", cspot, [])
	if castle == null:
		_fail("borgen ble ikke plassert: %s" % me.build_block_reason("castle"))
		return false
	_finish(castle)
	var cap_with := me.pop_cap()
	var arrows_before := main.arrows_fired
	var cv := main.spawn_unit(foe, "knight", foe_tc)
	cv.position = map.center_of(map.nearest_walkable(cspot + Vector2i(6, 1)))
	cv.cmd_stop()
	var cv_ref: WeakRef = weakref(cv)
	if not await _wait_until(func() -> bool: return cv_ref.get_ref() == null, 40.0):
		_fail("borgen drepte ikke ridderen")
		return false
	if main.arrows_fired - arrows_before < 3:
		_fail("borgen skjøt for få piler")
		return false
	print("7c ok: borgen skyter (%d piler), folketall %d" % [main.arrows_fired - arrows_before, cap_with])

	# 8
	# Soldatene kan ha falt i borgtesten (ridderen rekker iblant et slag); lag nye i så fall
	if not is_instance_valid(sword) or sword.dead:
		sword = main.spawn_unit(me, "sword", bk)
	if not is_instance_valid(archer) or archer.dead:
		archer = main.spawn_unit(me, "archer", rg)
	sword.position = archer.position + Vector2(0, 12)
	sword.cmd_stop()
	var hspot := _spot(2, map.tile_of(sword.position) + Vector2i(0, 4))
	var fh := main._add_building(foe, "house", hspot, true)
	var fh_ref: WeakRef = weakref(fh)
	sword.cmd_attack_building(fh)
	archer.cmd_attack_building(fh)
	if not await _wait_until(func() -> bool: return fh_ref.get_ref() == null, 200.0):
		_fail("fiendehuset ble ikke revet ")
		return false
	if not map.is_walkable(hspot):
		_fail("rutene under det revne huset er fortsatt stengt")
		return false
	print("8 ok: bygning revet")

	# 9
	await _wait(2.0)
	sword.cmd_stop()
	var foe_bk := main._add_building(foe, "barracks", _spot(3, foe_tc.cell + Vector2i(-6, 0)), true)
	var enemy := main.spawn_unit(foe, "sword", foe_bk)
	enemy.position = map.center_of(map.nearest_walkable(sword.cell() + Vector2i(-1, 0)))
	enemy.cmd_attack_unit(sword)
	var sref: WeakRef = weakref(sword)
	var eref: WeakRef = weakref(enemy)
	if not await _wait_until(func() -> bool: return sref.get_ref() == null or eref.get_ref() == null or sref.get_ref().state == Unit.S.ATTACK, 6.0):
		_fail("soldaten slo ikke tilbake")
		return false
	await _wait_until(func() -> bool: return sref.get_ref() == null or eref.get_ref() == null, 40.0)
	print("9 ok: slo tilbake")

	# 11: mur og port
	me.res = {"wood": 5000, "food": 5000, "gold": 5000, "stone": 5000}
	var sq := _spot(7, tc.cell + Vector2i(0, 12))
	var lo := sq
	var hi := sq + Vector2i(6, 6)
	var builders2: Array[Unit] = [me.units[0], me.units[1]]
	# Én side legges via menyen (startpunkt, sluttpunkt, Plasser), resten direkte
	main._set_selection(builders2)
	main.start_placing("palisade")
	main.tap_world(map.center_of(lo))
	main.tap_world(map.center_of(Vector2i(hi.x, lo.y)))
	var before_walls := main.walls.size()
	main.confirm_placing()
	if main.walls.size() - before_walls != 7:
		_fail("murlinja via menyen ga %d ruter, ventet 7" % (main.walls.size() - before_walls))
		return false
	main.clear_selection()
	main.place_wall_line(me, "palisade", Vector2i(hi.x, lo.y), hi, [])
	main.place_wall_line(me, "palisade", hi, Vector2i(lo.x, hi.y), [])
	main.place_wall_line(me, "palisade", Vector2i(lo.x, hi.y), lo, [])
	for c in main.walls:
		_finish(main.walls[c])
	var inside := lo + Vector2i(3, 3)
	var outside := lo + Vector2i(3, 10)
	outside = map.nearest_walkable(outside)
	if not map.path_between(inside, outside, 0).is_empty() or not map.path_between(inside, outside, 1).is_empty():
		_fail("muren stenger ikke")
		return false
	var gate_cell := Vector2i(lo.x + 3, hi.y)
	main.start_placing("gate")
	main._ghost_world = map.center_of(gate_cell)
	await get_tree().process_frame
	await get_tree().process_frame
	main.confirm_placing()
	var gate: Building = main.walls.get(gate_cell)
	if gate == null or not gate.is_gate():
		_fail("porten ble ikke satt i muren")
		return false
	_finish(gate)
	if map.path_between(inside, outside, 0).is_empty():
		_fail("egne kommer seg ikke gjennom porten")
		return false
	if not map.path_between(inside, outside, 1).is_empty():
		_fail("fienden kommer seg gjennom porten")
		return false
	gate.set_locked(true)
	if not map.path_between(inside, outside, 0).is_empty():
		_fail("låst port slipper egne gjennom")
		return false
	gate.set_locked(false)
	print("11 ok: mur stenger, port slipper egne gjennom, låst port stenger alle")

	# 11b: fienden hugger seg gjennom muren for å nå en enhet inni
	# (egne soldater fjernes, så de ikke dreper angriperen før den har gjort jobben)
	for u in me.military():
		u.die()
	var prisoner := main.spawn_unit(me, "worker", tc)
	prisoner.position = map.center_of(inside)
	prisoner.cmd_stop()
	gate.set_locked(true)
	var raider := main.spawn_unit(foe, "sword", foe_bk if is_instance_valid(foe_bk) else foe_tc)
	raider.position = map.center_of(map.nearest_walkable(outside + Vector2i(0, 2)))
	raider.cmd_attack_unit(prisoner)
	await _wait(2.0)
	if raider.breaches == 0 or raider.target_building == null or not raider.target_building.is_wall():
		_fail("fienden gikk ikke løs på muren (gjennombrudd %d)" % raider.breaches)
		return false
	var walls0 := main.walls.size()
	var pr_ref: WeakRef = weakref(prisoner)
	var rd_ref: WeakRef = weakref(raider)
	if raider.target_building.is_gate():
		_fail("fienden valgte porten i stedet for den svakere palisaden")
		return false
	if not await _wait_until(func() -> bool: return main.walls.size() < walls0, 120.0):
		_fail("fienden kom seg ikke gjennom muren")
		return false
	if not await _wait_until(func() -> bool: return pr_ref.get_ref() == null or rd_ref.get_ref() == null or rd_ref.get_ref().target_unit == prisoner, 20.0):
		_fail("fienden gikk ikke videre mot målet etter gjennombruddet")
		return false
	if rd_ref.get_ref() != null:
		rd_ref.get_ref().die()
	print("11b ok: gjennombrudd – muren ble hogd ned, og angrepet fortsatte")

	# 11c: verksted og rambukk
	var ws := main.place_building(me, "workshop", _spot(3, tc.cell + Vector2i(10, 8)), [])
	if ws == null:
		_fail("verkstedet ble ikke plassert: %s" % me.build_block_reason("workshop"))
		return false
	_finish(ws)
	if not ws.train("ram"):
		_fail("kunne ikke trene rambukk: %s" % ws.train_block_reason("ram"))
		return false
	if not await _wait_until(func() -> bool: return me.count_units("ram") == 1, 50.0):
		_fail("rambukken ble ikke ferdig")
		return false
	var ram: Unit = null
	for u in me.units:
		if u.type == "ram":
			ram = u
	if Defs.damage(Defs.BUILDINGS.tower, ram.def) > 1.0:
		_fail("rambukken tar for mye skade av piler")
		return false
	var dummy := main.spawn_unit(foe, "worker", foe_tc)
	dummy.position = ram.position + Vector2(40, 0)
	dummy.cmd_stop()
	ram.cmd_attack_unit(dummy)
	if ram.state == Unit.S.ATTACK:
		_fail("rambukken skal ikke angripe enheter")
		return false
	dummy.die()
	var rh := main._add_building(foe, "house", _spot(2, map.tile_of(ram.position) + Vector2i(3, 0)), true)
	var rh_ref: WeakRef = weakref(rh)
	ram.cmd_attack_building(rh)
	if not await _wait_until(func() -> bool: return rh_ref.get_ref() == null, 60.0):
		_fail("rambukken rev ikke huset")
		return false
	print("11c ok: rambukk river bygninger, angriper ikke enheter, tåler piler")

	# 10
	for u in foe.units.duplicate():
		u.die()
	for b in foe.buildings.duplicate():
		b.die()
	main.hud.process_mode = Node.PROCESS_MODE_DISABLED  # sluttskjermen skal ikke pause testen
	if not await _wait_until(func() -> bool: return main.game_over, 5.0):
		_fail("seieren ble ikke registrert")
		return false
	if main.winner != 0:
		_fail("feil vinner: %d" % main.winner)
		return false
	get_tree().paused = false
	print("10 ok: seier")
	return true


func _part_b() -> bool:
	Main.ai_both = true
	Main.difficulty = 1
	get_tree().paused = false
	get_tree().reload_current_scene()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	main = get_tree().current_scene as Main
	_speed(12.0)
	var start_real := Time.get_ticks_msec()
	var limit := 24.0 * 60.0
	var next_report := 120.0
	while main.game_time < limit and not main.game_over:
		await _wait(1.0)
		if main.game_time > 660.0 and _b_ok():
			break
		if main.game_time >= next_report:
			next_report += 120.0
			var line := "  %s:" % _time(main.game_time)
			for p in main.players:
				var ai: AIController = null
				for a in main.ais:
					if a.player == p:
						ai = a
				line += "  [%s %s arb %d hær %d hus %d gård %d mil.bygg %d bølger %d]" % [Defs.TEAM_NAMES[p.team], Defs.AGES[p.age], p.count_units("worker"), p.military().size(),
					p.count_buildings("house", false), p.count_buildings("farm", false),
					p.count_buildings("barracks", false) + p.count_buildings("range", false) + p.count_buildings("stable", false), ai.waves_sent]
			var real := (Time.get_ticks_msec() - start_real) / 1000.0
			print(line, "  (%.1fx)" % (main.game_time / real))
	var real := (Time.get_ticks_msec() - start_real) / 1000.0
	print("B: %s spilltid på %.0f s (%.1fx). Vinner: %s" % [_time(main.game_time), real, main.game_time / real, str(main.winner)])
	for p in main.players:
		print("   ", Defs.TEAM_NAMES[p.team], " ", p.stats)
	var waves := 0
	for a in main.ais:
		waves += a.waves_sent
	for p in main.players:
		if p.stats.built < 3 and not p.defeated:
			_fail("%s bygde for lite (%d)" % [Defs.TEAM_NAMES[p.team], p.stats.built])
			return false
		if p.stats.trained < 15:
			_fail("%s trente for lite (%d)" % [Defs.TEAM_NAMES[p.team], p.stats.trained])
			return false
	if waves == 0:
		_fail("ingen AI angrep")
		return false
	if main.players[0].stats.kills + main.players[1].stats.kills < 5:
		_fail("nesten ingen kamp")
		return false
	for p in main.players:
		print("   %s: %s, forskning %s" % [Defs.TEAM_NAMES[p.team], Defs.AGES[p.age], p.techs.keys()])
	for p in main.players:
		if p.defeated:
			continue
		# Vant den før 11 minutter, rakk den kanskje ikke alt det sene – det er ingen feil
		if main.game_over and main.winner == p.team and main.game_time < 660.0:
			print("   %s vant tidlig (%s) – hopper over kravene til sen utvikling" % [Defs.TEAM_NAMES[p.team], _time(main.game_time)])
			continue
		if p.techs.size() < 3:
			_fail("%s forsket for lite: %s" % [Defs.TEAM_NAMES[p.team], p.techs.keys()])
			return false
		if p.age < 1:
			_fail("%s nådde ikke føydaltid" % Defs.TEAM_NAMES[p.team])
			return false
		for t: String in ["lumber", "mill", "range"]:
			if p.stats.built_types.get(t, 0) == 0:
				_fail("%s bygde ikke %s" % [Defs.TEAM_NAMES[p.team], Defs.BUILDINGS[t].name.to_lower()])
				return false
		var mil_types := 0
		for k: String in p.stats.types:
			if k != "worker":
				mil_types += 1
		if mil_types < 2:
			_fail("%s trente bare %d soldattyper" % [Defs.TEAM_NAMES[p.team], mil_types])
			return false
	print("B ok")
	return true


func _time(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


## Har begge lag bygd, trent og kjempet nok til at del B er bestått?
func _b_ok() -> bool:
	var waves := 0
	for a in main.ais:
		waves += a.waves_sent
	for p in main.players:
		if p.stats.built < 3 or p.stats.trained < 15 or p.age < 1 or p.stats.built_types.get("range", 0) == 0 or p.techs.size() < 3:
			return false
	return waves > 0 and main.players[0].stats.kills + main.players[1].stats.kills >= 5


## Del C – fog of war slått av i menyen: alt er synlig fra start
func _part_c() -> bool:
	Main.ai_both = false
	Main.fog_on = false
	get_tree().paused = false
	get_tree().reload_current_scene()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	main = get_tree().current_scene as Main
	var foe := main.players[1]
	if main.fog.enabled or main.fog.visible:
		_fail("fog of war ble ikke slått av")
		return false
	if not main.fog.sees(0, foe.town().cell) or not foe.town().visible or not foe.units[0].visible:
		_fail("med fog of war av skulle fienden synes")
		return false
	Main.fog_on = true
	print("C ok: fog of war kan slås av")
	return true


## Del D – Vanskelig (rød, mur rundt basen) mot Normal (blå, mur mot fienden).
## Sjekker at begge bygger mur og porter, og at muren ikke stenger deres egne arbeidere inne.
func _part_d() -> bool:
	Main.ai_both = true
	Main.difficulty = 2
	Main.fog_on = true
	get_tree().paused = false
	get_tree().reload_current_scene()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	main = get_tree().current_scene as Main
	_speed(12.0)
	var start_real := Time.get_ticks_msec()
	var gathered_at_6 := [0, 0]
	var max_walls := [0, 0]
	var max_gates := [0, 0]
	while main.game_time < 600.0 and not main.game_over:
		await _wait(5.0)
		for p in main.players:
			var nw := 0
			var ng := 0
			for b in p.buildings:
				if b.is_gate():
					ng += 1
				elif b.is_wall():
					nw += 1
			max_walls[p.team] = maxi(max_walls[p.team], nw)
			max_gates[p.team] = maxi(max_gates[p.team], ng)
		if main.game_time >= 360.0 and gathered_at_6[0] == 0:
			gathered_at_6 = [main.players[0].stats.gathered, main.players[1].stats.gathered]
		if int(main.game_time) % 60 < 5:
			var line := "  D %s:" % _time(main.game_time)
			for p in main.players:
				var nw := 0
				for b in p.buildings:
					if b.is_wall():
						nw += 1
				line += "  [%s %s arb %d (ledige %d) hær %d mur %d tre %d mat %d samlet %d]" % [Defs.TEAM_NAMES[p.team], Defs.AGES[p.age], p.count_units("worker"), main.idle_workers().size() if p == main.me else -1, p.military().size(), nw, p.res.wood, p.res.food, p.stats.gathered]
			print(line)
	var real := (Time.get_ticks_msec() - start_real) / 1000.0
	for p in main.players:
		var walls := 0
		var gates := 0
		var idle := 0
		for b in p.buildings:
			if b.is_gate():
				gates += 1
			elif b.is_wall():
				walls += 1
		for u in p.workers():
			if u.is_idle():
				idle += 1
		var breaches := 0
		for u in p.units:
			breaches += u.breaches
		print("D %s (%s): mur %d, porter %d, ledige arbeidere %d av %d, samlet %d, gjennombrudd-forsøk hos levende %d" % [
			Defs.TEAM_NAMES[p.team], "vanskelig" if p.team == 1 else "normal", walls, gates, idle, p.count_units("worker"), p.stats.gathered, breaches])
		var ai: AIController = null
		for a in main.ais:
			if a.player == p:
				ai = a
		var plan := ai.wall_plan.size()
		print("   %s: planlagt mur %d ruter, høyst %d bygd, porter høyst %d" % [Defs.TEAM_NAMES[p.team], plan, max_walls[p.team], max_gates[p.team]])
		if plan < 5 or max_walls[p.team] < int(plan * 0.6) or max_gates[p.team] < (2 if p.team == 1 else 1):
			_fail("%s bygde for lite mur (høyst %d av %d planlagt) eller for få porter (høyst %d)" % [Defs.TEAM_NAMES[p.team], max_walls[p.team], plan, max_gates[p.team]])
			return false
		if p.defeated or p.count_units("worker") < 8:
			continue  # knust i kamp – da sier ikke samlingen noe om muren
		if idle > p.count_units("worker") / 3:
			_fail("%s har for mange ledige arbeidere (%d) – stengt inne av muren?" % [Defs.TEAM_NAMES[p.team], idle])
			return false
		if p.stats.gathered - gathered_at_6[p.team] < 800:
			_fail("%s samlet nesten ingenting etter at muren kom opp" % Defs.TEAM_NAMES[p.team])
			return false
	print("D ok: %s spilltid på %.0f s (%.1fx)" % [_time(main.game_time), real, main.game_time / real])
	Main.ai_both = false
	Main.difficulty = 1
	return true
