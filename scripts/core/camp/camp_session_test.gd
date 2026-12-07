class_name CampSessionTest
extends RefCounted

static var _failures: int = 0


static func run_all() -> bool:
	_failures = 0
	_test_opening()
	_test_recruit_three_melee_onto_seats()
	_test_cannot_recruit_ranged_before_building()
	_test_win_then_exclusive_choice_and_second_fight_is_boss()
	_test_upgrade_switches_to_stronger_melee()
	_test_bench_when_deploy_full_and_swap()
	_test_loss_with_one_building_ends_run()
	_test_loss_hits_lowest_durability_then_both_down_ends()
	_test_tie_hits_earlier_building_and_survivor_can_recruit()
	_test_new_run_does_not_keep_roster()
	if _failures == 0:
		print("CampSessionTest: all tests passed")
	else:
		push_error("CampSessionTest: %d failure(s)" % _failures)
	return _failures == 0


static func _test_opening() -> void:
	var session := CampSession.create()
	_assert_eq(session.gold, CampSession.START_GOLD, "start gold covers 3 recruits")
	_assert_eq(session.gold, CampSession.RECRUIT_COST * 3, "start gold is 3 recruit costs")
	_assert_eq(session.deck.get_deploy_cap(), CampSession.DEPLOY_CAP, "deploy cap 5")
	_assert_eq(session.deck.get_max_size(), CampSession.DEPLOY_CAP, "seat population cap 5")
	_assert_eq(session.deck.get_bench_capacity(), 5, "bench 5")
	_assert_eq(session.deck.get_seat_rows(), 2, "seat rows 2")
	_assert_eq(session.deck.get_seat_cols(), 5, "seat cols 5")
	var melee := session.get_building(CampSession.Line.MELEE)
	_assert_true(melee != null and melee.standing and melee.level == 1, "opening melee camp")
	_assert_eq(melee.durability, 1, "durability 1")
	_assert_true(session.get_building(CampSession.Line.RANGED) == null, "no ranged camp yet")
	_assert_true(not session.offers_for(CampSession.Line.MELEE).is_empty(), "melee offers exist")
	_assert_true(not session.uses_behead(), "first fight is clear-wave")
	var encounter := session.pending_encounter()
	_assert_true(encounter != null and not encounter.is_boss, "first encounter is normal")
	_assert_eq(encounter.id, "rt_combat_01", "first encounter id")
	_assert_eq(session.pending_node_type(), MapNodeType.Type.COMBAT, "first node is combat")


static func _test_recruit_three_melee_onto_seats() -> void:
	var session := CampSession.create()
	var offers := session.offers_for(CampSession.Line.MELEE)
	_assert_true(offers.size() >= 3, "at least 3 melee offers")
	for i in 3:
		var err := session.recruit(offers[i])
		_assert_eq(err, "", "recruit %d" % i)
	_assert_eq(session.gold, 0, "gold spent on 3 recruits")
	_assert_eq(session.deck.get_seated_population(), 3, "three seated")
	_assert_eq(session.deck.get_bench_count(), 0, "bench still empty")
	_assert_true(session.can_fight(), "can fight with seated melee")
	_assert_eq(session.recruit(offers[3]), "金币不够", "fourth recruit blocked")


static func _test_cannot_recruit_ranged_before_building() -> void:
	var session := CampSession.create()
	var ranged := _first_ranged(session, 1)
	_assert_true(ranged != null, "tier 1 ranged exists in catalog")
	session.gold = 99
	_assert_eq(session.recruit(ranged), "远程营还没盖好", "ranged locked")


static func _test_win_then_exclusive_choice_and_second_fight_is_boss() -> void:
	var session := _session_with_three_melee()
	session.apply_combat_result(true)
	_assert_eq(session.wins, 1, "one win")
	_assert_eq(session.gold, CampSession.WIN_GOLD, "win gold placeholder")
	_assert_true(session.choice_pending, "choice required")
	_assert_true(not session.can_fight(), "cannot fight before choice")
	var melee := session.offers_for(CampSession.Line.MELEE)[0]
	_assert_eq(session.recruit(melee), "先选择升级近战营或盖远程营", "recruit waits for choice")
	var boss := session.pending_encounter()
	_assert_true(boss != null and boss.is_boss, "second fight is boss")
	_assert_eq(boss.id, "rt_boss_01", "existing boss encounter")
	_assert_true(session.uses_behead(), "second fight uses behead")
	_assert_eq(session.pending_node_type(), MapNodeType.Type.BOSS, "boss node type")
	_assert_eq(session.pending_floor_index(), 1, "second fight is a later floor")
	_assert_true(not boss.wave.fixed_entries.is_empty(), "boss wave has a fixed unit")
	_assert_true(boss.wave.fixed_entries[0].unit.is_boss_leader, "fixed unit is boss leader")
	var build_err := session.choose_build_ranged()
	_assert_eq(build_err, "", "build ranged")
	_assert_true(not session.choice_pending, "choice consumed")
	_assert_eq(session.choose_upgrade_melee(), "现在不能升级", "choice is exclusive")
	_assert_eq(session.gold, CampSession.WIN_GOLD - CampSession.BUILD_COST, "gold after build")
	var ranged := session.offers_for(CampSession.Line.RANGED)
	_assert_true(ranged.size() >= 2, "ranged offers")
	_assert_eq(session.recruit(ranged[0]), "", "recruit ranged 1")
	_assert_eq(session.recruit(ranged[1]), "", "recruit ranged 2")
	_assert_eq(session.deck.get_seated_population(), 5, "3 melee + 2 ranged seated")
	_assert_eq(session.gold, 0, "gold after two more recruits")
	_assert_true(session.can_fight(), "can fight boss")


static func _test_upgrade_switches_to_stronger_melee() -> void:
	var session := _session_with_three_melee()
	var before := session.offers_for(CampSession.Line.MELEE)[0]
	session.apply_combat_result(true)
	_assert_eq(session.choose_upgrade_melee(), "", "upgrade melee")
	_assert_eq(session.choose_build_ranged(), "现在不能盖营", "cannot also build")
	var melee := session.get_building(CampSession.Line.MELEE)
	_assert_eq(melee.level, 2, "melee camp level 2")
	var offers := session.offers_for(CampSession.Line.MELEE)
	_assert_true(not offers.is_empty(), "upgraded offers")
	for unit in offers:
		_assert_eq(unit.tier, 2, "upgraded camp recruits tier 2")
		_assert_true(unit.id != before.id, "tier 1 unit leaves the offer")
	_assert_eq(session.recruit(offers[0]), "", "recruit stronger melee")


static func _test_bench_when_deploy_full_and_swap() -> void:
	var session := CampSession.create()
	session.gold = 99
	var offers := session.offers_for(CampSession.Line.MELEE)
	_assert_true(offers.size() >= 6, "enough distinct melee")
	for i in 5:
		_assert_eq(session.recruit(offers[i]), "", "fill seats %d" % i)
	_assert_eq(session.deck.get_seated_population(), 5, "deploy cap filled")
	_assert_eq(session.recruit(offers[5]), "", "sixth goes to bench")
	_assert_eq(session.deck.get_seated_population(), 5, "seat cap holds")
	_assert_eq(session.deck.get_bench_count(), 1, "one benched")
	var benched := session.deck.get_bench_entries()[0]
	var seated := session.deck.get_entries()
	var seat_index := -1
	for entry in seated:
		if entry.seat_index >= 0:
			seat_index = entry.seat_index
			break
	_assert_true(session.swap_bench_with_seat(benched.entry_id, seat_index), "swap bench and seat")
	_assert_true(benched.seat_index == seat_index, "benched unit took the seat")
	_assert_eq(session.deck.get_bench_count(), 1, "swap keeps one on bench")
	_assert_true(session.move_to_bench(benched.entry_id), "seat back to bench")
	var bench_entry := session.deck.get_bench_entries()[0]
	var empty := session.deck.find_first_empty_seat(bench_entry.unit)
	_assert_true(session.move_to_seat(bench_entry.entry_id, empty), "bench back to empty seat")


static func _test_loss_with_one_building_ends_run() -> void:
	var session := _session_with_three_melee()
	session.apply_combat_result(false)
	_assert_true(session.ended, "one building loss ends the run")
	_assert_eq(session.end_reason, CampSession.EndReason.BUILDINGS_DESTROYED, "end reason")
	_assert_true(not session.get_building(CampSession.Line.MELEE).standing, "melee collapsed")
	_assert_true(not session.can_fight(), "cannot fight")
	_assert_eq(session.deck.get_seated_population(), 3, "roster stays on the dead run")
	_assert_true(session.offers_for(CampSession.Line.MELEE).is_empty(), "collapsed camp cannot recruit")


static func _test_loss_hits_lowest_durability_then_both_down_ends() -> void:
	var session := _session_with_ranged_camp()
	var melee := session.get_building(CampSession.Line.MELEE)
	var ranged := session.get_building(CampSession.Line.RANGED)
	melee.durability = 2
	ranged.durability = 1
	session.apply_combat_result(false)
	_assert_true(melee.standing, "higher durability melee stays")
	_assert_eq(melee.durability, 2, "untouched durability")
	_assert_true(not ranged.standing, "lowest durability ranged falls")
	_assert_true(not session.ended, "one building remains")
	melee.durability = 1
	session.apply_combat_result(false)
	_assert_true(not melee.standing, "remaining building falls next")
	_assert_true(session.ended, "both down ends the run")


static func _test_tie_hits_earlier_building_and_survivor_can_recruit() -> void:
	var session := _session_with_ranged_camp()
	session.apply_combat_result(false)
	var melee := session.get_building(CampSession.Line.MELEE)
	var ranged := session.get_building(CampSession.Line.RANGED)
	_assert_true(not melee.standing, "tie hits the earlier melee camp")
	_assert_true(ranged.standing, "ranged camp remains")
	_assert_true(not session.ended, "run continues")
	var offer := session.offers_for(CampSession.Line.RANGED)[0]
	session.gold = CampSession.RECRUIT_COST
	_assert_eq(session.recruit(offer), "", "recruit from the remaining camp")
	_assert_true(session.can_fight(), "can fight again")
	_assert_true(session.uses_behead(), "retry is still the boss fight")
	session.apply_combat_result(false)
	_assert_true(not ranged.standing and session.ended, "second loss ends the run")


static func _test_new_run_does_not_keep_roster() -> void:
	var dead := _session_with_three_melee()
	dead.apply_combat_result(false)
	_assert_true(dead.ended and dead.deck.get_seated_population() == 3, "old run still holds its roster")
	var fresh := CampSession.create()
	_assert_eq(fresh.deck.size(), 0, "new run roster is empty")
	_assert_eq(fresh.gold, CampSession.START_GOLD, "new run gold resets")
	_assert_true(fresh.get_building(CampSession.Line.MELEE).standing, "new run has a melee camp")
	_assert_true(not fresh.ended, "new run is not over")


static func _session_with_three_melee() -> CampSession:
	var session := CampSession.create()
	var offers := session.offers_for(CampSession.Line.MELEE)
	for i in 3:
		var err := session.recruit(offers[i])
		if not err.is_empty():
			_failures += 1
			push_error("CampSessionTest FAIL: setup recruit %s" % err)
	return session


static func _session_with_ranged_camp() -> CampSession:
	var session := _session_with_three_melee()
	session.apply_combat_result(true)
	var err := session.choose_build_ranged()
	if not err.is_empty():
		_failures += 1
		push_error("CampSessionTest FAIL: setup build %s" % err)
	return session


static func _first_ranged(session: CampSession, tier: int) -> UnitData:
	for unit in session._catalog:
		if unit.tier == tier and UnitPowerScore.is_ranged(unit):
			return unit
	return null


static func _assert_eq(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error(
			"CampSessionTest FAIL: %s (expected %s, got %s)"
			% [message, str(expected), str(actual)]
		)


static func _assert_true(value: bool, message: String) -> void:
	if not value:
		_failures += 1
		push_error("CampSessionTest FAIL: %s" % message)
