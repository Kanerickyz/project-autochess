class_name CombatStatusTest
extends RefCounted

static var _failures: int = 0


static func run_all() -> bool:
	_failures = 0
	_check("stack_cap", _test_stack_cap())
	_check("weak_before_armor", _test_weak_before_armor())
	_check("berserk_attack_only", _test_berserk_attack_only())
	_check("poison_tick_lethal", _test_poison_tick_lethal())
	_check("burn_tick_lethal", _test_burn_tick_lethal())
	_check("volatile_doubles_burn_tick", _test_volatile_doubles_burn_tick())
	_check("apply_status_via_resolver", _test_apply_via_resolver())
	_check("weak_skip_dead_on_deal_damage", _test_weak_skip_dead_on_deal_damage())
	_check("status_attachments_ui", _test_status_attachments())
	_check("revive_on_death", _test_revive_on_death())
	if _failures == 0:
		print("CombatStatusTest: all tests passed")
	else:
		push_error("CombatStatusTest: %d failure(s)" % _failures)
	return _failures == 0


static func _check(name: String, ok: bool) -> void:
	if not ok:
		_failures += 1
		push_error("CombatStatusTest FAIL: %s" % name)


static func _test_stack_cap() -> bool:
	var stack := CombatStatusStack.new()
	stack.add_stacks(CombatStatusStack.ID_POISON, 20)
	return stack.get_stacks(CombatStatusStack.ID_POISON) == CombatStatusStack.MAX_STACKS


static func _test_weak_before_armor() -> bool:
	var grid := BoardGrid.new()
	grid.configure(Vector2i(8, 8))
	var bus := CombatEventBus.new()
	var pipeline := DamagePipeline.new(bus, grid)
	var target := UnitInstance.new("t", Vector2i(0, 0), UnitInstance.Team.ENEMY)
	target.stats = UnitStats.new()
	target.stats.max_hp = 10
	target.current_hp = 10
	target.grant_combat_temp_armor(5)
	target.combat_statuses.add_stacks(CombatStatusStack.ID_WEAK, 2)
	grid.place(target, Vector2i(0, 0))
	pipeline.apply_damage(null, target, 3, false)
	## 3 + 2 虚弱 = 5，全额护甲抵挡，不扣血。
	return target.current_hp == 10 and target.get_armor_block() == 0


static func _test_berserk_attack_only() -> bool:
	var grid := BoardGrid.new()
	grid.configure(Vector2i(8, 8))
	var bus := CombatEventBus.new()
	var pipeline := DamagePipeline.new(bus, grid)
	var atk := UnitInstance.new("a", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	var def := UnitInstance.new("d", Vector2i(1, 0), UnitInstance.Team.ENEMY)
	atk.stats = UnitStats.new()
	def.stats = UnitStats.new()
	def.stats.max_hp = 20
	def.current_hp = 20
	atk.combat_statuses.add_stacks(CombatStatusStack.ID_BERSERK, 3)
	grid.place(atk, Vector2i(0, 0))
	grid.place(def, Vector2i(1, 0))
	pipeline.apply_damage(atk, def, 2, false)
	if def.current_hp != 18:
		return false
	def.current_hp = 20
	pipeline.apply_damage(atk, def, 2, true)
	return def.current_hp == 15


static func _test_poison_tick_lethal() -> bool:
	var sim := RealtimeCombatSim.new()
	sim.configure(Vector2i(18, 32), 99)
	var unit := UnitInstance.new("p", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	unit.stats = UnitStats.new()
	unit.stats.max_hp = 2
	unit.current_hp = 2
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_POISON, 2)
	var rt := sim.add_unit(unit, Vector2(2.5, 6.5))
	if rt == null:
		return false
	var still_alive := sim._apply_dot_ticks_before_round_start(rt)
	sim.dispose()
	return not still_alive and not unit.is_alive()


static func _test_volatile_doubles_burn_tick() -> bool:
	var sim := RealtimeCombatSim.new()
	sim.configure(Vector2i(18, 32), 992)
	var unit := UnitInstance.new("v", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	unit.stats = UnitStats.new()
	unit.stats.max_hp = 20
	unit.current_hp = 20
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_VOLATILE, 1)
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_BURN, 3)
	var rt := sim.add_unit(unit, Vector2(2.5, 6.5))
	if rt == null:
		return false
	var hp0 := unit.current_hp
	sim._apply_dot_ticks_before_round_start(rt)
	var drop := hp0 - unit.current_hp
	sim.dispose()
	return drop == 6


static func _test_burn_tick_lethal() -> bool:
	var sim := RealtimeCombatSim.new()
	sim.configure(Vector2i(18, 32), 991)
	var unit := UnitInstance.new("b", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	unit.stats = UnitStats.new()
	unit.stats.max_hp = 2
	unit.current_hp = 2
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_BURN, 2)
	var rt := sim.add_unit(unit, Vector2(2.5, 6.5))
	if rt == null:
		return false
	var still_alive := sim._apply_dot_ticks_before_round_start(rt)
	sim.dispose()
	return not still_alive and not unit.is_alive()


static func _test_weak_skip_dead_on_deal_damage() -> bool:
	var grid := BoardGrid.new()
	grid.configure(Vector2i(8, 8))
	var bus := CombatEventBus.new()
	var pipeline := DamagePipeline.new(bus, grid)
	var resolver := EffectResolver.new(grid, bus, pipeline)
	var archer_data := load("res://resources/units/realtime/archer.tres") as UnitData
	if archer_data == null or archer_data.ability == null:
		return false
	var archer := UnitInstance.from_unit_data(archer_data, Vector2i(0, 0), UnitInstance.Team.PLAYER)
	var enemy := UnitInstance.new("e", Vector2i(1, 0), UnitInstance.Team.ENEMY)
	enemy.stats = UnitStats.new()
	enemy.stats.max_hp = 1
	enemy.current_hp = 0
	grid.place(archer, Vector2i(0, 0))
	grid.place(enemy, Vector2i(1, 0))
	var payload := CombatEventPayload.new()
	payload.source = archer
	payload.target = enemy
	payload.amount = 3
	resolver.on_event(CombatEvents.ON_DEAL_DAMAGE, payload)
	if resolver.has_pending_steps():
		return false
	resolver.clear_pending()
	enemy.current_hp = 1
	resolver.on_event(CombatEvents.ON_DEAL_DAMAGE, payload)
	return resolver.has_pending_steps()


static func _test_apply_via_resolver() -> bool:
	var grid := BoardGrid.new()
	grid.configure(Vector2i(8, 8))
	var bus := CombatEventBus.new()
	var pipeline := DamagePipeline.new(bus, grid)
	var resolver := EffectResolver.new(grid, bus, pipeline)
	var target := UnitInstance.new("t", Vector2i(0, 0), UnitInstance.Team.ENEMY)
	target.stats = UnitStats.new()
	target.stats.max_hp = 10
	target.current_hp = 10
	grid.place(target, Vector2i(0, 0))
	var action := EffectAction.new()
	action.action_type = EffectAction.Type.APPLY_COMBAT_STATUS
	action.stat_name = CombatStatusStack.ID_BERSERK
	action.value = 2
	var spec := EffectSpec.new()
	resolver._execute_action(action, target, CombatEventPayload.new(), 0, target, spec)
	return target.combat_statuses.get_stacks(CombatStatusStack.ID_BERSERK) == 2


static func _test_status_attachments() -> bool:
	var unit := UnitInstance.new("u", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_WEAK, 2)
	var attachments := UnitInfoText.collect_combat_status_attachments(unit, false)
	if attachments.size() != 1:
		return false
	var info: Dictionary = attachments[0]
	return (
		String(info.get("name", "")) == "虚弱"
		and String(info.get("attachment_kind", "")) == String(UnitInfoText.INFO_ATTACHMENT_KIND_STATUS)
	)


static func _test_revive_on_death() -> bool:
	var sim := RealtimeCombatSim.new()
	sim.configure(Vector2i(18, 32), 991)
	var unit := UnitInstance.new("rev", Vector2i(0, 0), UnitInstance.Team.PLAYER)
	unit.stats = UnitStats.new()
	unit.stats.max_hp = 1
	unit.stats.attack = 9
	unit.current_hp = 1
	unit.combat_statuses.add_stacks(CombatStatusStack.ID_REVIVE, 4)
	var rt := sim.add_unit(unit, Vector2(2.5, 6.5))
	if rt == null:
		sim.dispose()
		return false
	var killer_u := UnitInstance.new("k", Vector2i(0, 0), UnitInstance.Team.ENEMY)
	killer_u.stats = UnitStats.new()
	killer_u.stats.attack = 5
	killer_u.stats.max_hp = 10
	killer_u.current_hp = 10
	var killer := sim.add_unit(killer_u, Vector2(2.5, 5.5))
	if killer == null:
		sim.dispose()
		return false
	var died_count: Array[int] = [0]
	sim.unit_died.connect(func(_u: RtUnit) -> void: died_count[0] += 1)
	sim.begin_combat()
	killer.skip_deploy()
	sim._resolve_hit(killer, rt, 5, 0.0)
	while sim.has_pending_effects():
		sim.resolve_next_pending_effect()
	sim.flush_idle_death_presentations()
	var ok := (
		rt.is_alive()
		and rt.unit.get_effective_attack() == 4
		and rt.unit.get_effective_max_hp() == 20
		and rt.unit.current_hp == 20
		and rt.unit.combat_abilities_suppressed
		and rt.unit.combat_statuses.get_stacks(CombatStatusStack.ID_REVIVE) == 0
		and rt.unit.get_main_ability() == null
		and died_count[0] == 0
	)
	sim.dispose()
	return ok
