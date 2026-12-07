extends SceneTree

const CampSessionTestScript := preload("res://scripts/core/camp/camp_session_test.gd")
const CAMP_SCENE := "res://scenes/main/camp_game.tscn"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := CampSessionTestScript.run_all()
	if not await _boot_screen():
		ok = false
	if not await _boot_battle_entry():
		ok = false
	if ok:
		print("CampSessionTestRunner: all passed")
	quit(0 if ok else 1)


func _boot_screen() -> bool:
	var packed := load(CAMP_SCENE) as PackedScene
	if packed == null:
		push_error("CampScreen boot: scene missing")
		return false
	var screen := packed.instantiate() as CampScreen
	if screen == null:
		push_error("CampScreen boot: script missing")
		return false
	root.add_child(screen)
	await process_frame
	await process_frame
	if screen.session == null or screen.session.gold != CampSession.START_GOLD:
		push_error("CampScreen boot: fresh session missing")
		screen.queue_free()
		return false
	var offers := screen.session.offers_for(CampSession.Line.MELEE)
	if offers.size() < 3:
		push_error("CampScreen boot: melee offers missing")
		screen.queue_free()
		return false
	var err := screen.session.recruit(offers[0])
	if not err.is_empty():
		push_error("CampScreen boot: recruit failed %s" % err)
		screen.queue_free()
		return false
	screen.refresh_view()
	await process_frame
	if screen.session.deck.get_seated_population() != 1:
		push_error("CampScreen boot: recruit did not seat")
		screen.queue_free()
		return false
	var seat_button := screen.find_child("CampRoot", true, false)
	if seat_button == null:
		push_error("CampScreen boot: camp root missing")
		screen.queue_free()
		return false
	print("CampScreen boot: ok")
	screen.queue_free()
	await process_frame
	return true


func _boot_battle_entry() -> bool:
	var session := CampSession.create()
	var offers := session.offers_for(CampSession.Line.MELEE)
	for i in 3:
		var err := session.recruit(offers[i])
		if not err.is_empty():
			push_error("Camp battle entry: recruit %s" % err)
			return false
	var battle := (load("res://scenes/combat/realtime/realtime_battle.tscn") as PackedScene).instantiate() as RealtimeBattleController
	battle.auto_start_combat_on_encounter = false
	battle.half_exit_seconds = 0.0
	battle.set_camp_spectator_mode(true)
	root.add_child(battle)
	await process_frame
	var level := load("res://resources/levels/board_act1.tres") as LevelData
	var economy := RunEconomy.new()
	economy.configure(load("res://resources/economy/default_economy.tres") as EconomyConfig)
	economy.reset()
	battle.setup(session.deck, economy, level)
	battle.start_encounter(
		session.pending_encounter(),
		0,
		session.pending_floor_index(),
		session.pending_node_type(),
	)
	await process_frame
	if battle.get_phase() != RealtimeBattleController.Phase.PREPARE:
		push_error("Camp battle entry: normal fight did not enter prepare")
		battle.queue_free()
		return false
	if battle.get_slot_board().seat_rows != 2 or battle.get_slot_board().seat_cols != 5:
		push_error("Camp battle entry: seats are not 2x5")
		battle.queue_free()
		return false
	if battle.get_pending_enemy_positions().is_empty():
		push_error("Camp battle entry: normal encounter spawned no enemies")
		battle.queue_free()
		return false
	if battle.get_deploy_cap() != CampSession.DEPLOY_CAP:
		push_error("Camp battle entry: deploy cap is not 5")
		battle.queue_free()
		return false
	session.apply_combat_result(true)
	if not session.choose_build_ranged().is_empty():
		push_error("Camp battle entry: could not build ranged camp")
		battle.queue_free()
		return false
	battle.start_encounter(
		session.pending_encounter(),
		0,
		session.pending_floor_index(),
		session.pending_node_type(),
	)
	await process_frame
	var saw_boss := false
	for spawn in battle._enemy_spawns:
		var unit: UnitInstance = spawn.get("unit")
		if unit != null and unit.is_boss_leader():
			saw_boss = true
	if not saw_boss:
		push_error("Camp battle entry: boss fight has no leader, behead would not apply")
		battle.queue_free()
		return false
	print("Camp battle entry: normal enemies and boss leader ok")
	battle.queue_free()
	await process_frame
	return true
