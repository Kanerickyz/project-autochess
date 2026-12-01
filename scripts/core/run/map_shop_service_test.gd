class_name MapShopServiceTest
extends RefCounted

static var _failures: int = 0


static func run_all() -> bool:
	_failures = 0
	_check("open_shop_has_no_shelf", _test_open_shop_has_no_shelf())
	_check("buy_consumable", _test_buy_consumable())
	_check("consumable_destroys_at_zero_hp", _test_consumable_destroys_at_zero_hp())
	_check("cant_afford_keeps_shelf", _test_cant_afford())
	_check("refresh_spends_gold_and_clears_offers", _test_refresh())
	_check("triple_merge_without_equipment", _test_triple_merge_without_equipment())
	if _failures == 0:
		print("MapShopServiceTest: all tests passed")
	else:
		push_error("MapShopServiceTest: %d failure(s)" % _failures)
	return _failures == 0


static func _check(name: String, ok: bool) -> void:
	if not ok:
		_failures += 1
		push_error("MapShopServiceTest FAIL: %s" % name)


static func _make_unit(id: String = "u1") -> UnitData:
	var unit := UnitData.new()
	unit.id = id
	unit.display_name = id
	unit.stats = UnitStats.new()
	unit.stats.attack = 2
	unit.stats.max_hp = 10
	return unit


static func _make_deck(unit: UnitData, count: int = 1) -> DeckState:
	var config := DeckConfig.new()
	config.max_size = 10
	config.starting_units = []
	var deck := DeckState.new()
	deck.configure(config)
	for _i in count:
		deck.add_entry(unit)
	return deck


static func _make_economy(gold: int) -> RunEconomy:
	var econ := RunEconomy.new()
	econ.configure(load("res://resources/economy/default_economy.tres") as EconomyConfig)
	econ.reset()
	## 直接设金，避免依赖起始金。
	while econ.gold < gold:
		econ.grant(gold - econ.gold)
	while econ.gold > gold:
		econ.spend(econ.gold - gold)
	return econ


static func _test_open_shop_has_no_shelf() -> bool:
	var deck := _make_deck(_make_unit())
	var econ := _make_economy(20)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var svc := MapShopService.new()
	svc.configure(MapShopConfig.make_code_defaults(), econ, deck, rng)
	svc.open_shop()
	return svc.get_consumable_offers().is_empty()


static func _test_buy_consumable() -> bool:
	var unit := _make_unit()
	var deck := _make_deck(unit)
	var entry := deck.get_entries()[0]
	var econ := _make_economy(10)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var svc := MapShopService.new()
	var config := MapShopConfig.make_code_defaults()
	## 固定货架：只放大力药水。
	config.consumable_pool = [
		MapShopConfig._make_consumable("big_atk_potion", "大力量魔药", 2, 5, -1),
	]
	config.equipment_pool = []
	svc.configure(config, econ, deck, rng)
	svc.open_shop()
	## 强制第一槽为大力药（open 默认空消耗品）。
	svc._consumable_offers = [config.consumable_pool[0]]
	var atk_before := entry.bonus_attack
	var hp_before := entry.bonus_max_hp
	var gold_before := econ.gold
	var result := svc.try_buy_consumable_on_entry(0, entry.entry_id)
	if int(result.get("result", -1)) != MapShopService.BuyResult.OK:
		return false
	if entry.bonus_attack != atk_before + 5:
		return false
	if entry.bonus_max_hp != hp_before - 1:
		return false
	if econ.gold != gold_before - 2:
		return false
	if svc.get_consumable_offer(0) != null:
		return false
	return true


## 1 血角色吃生命 −1：扣金、货架清空、角色离队（不退出售金）。
static func _test_consumable_destroys_at_zero_hp() -> bool:
	var unit := _make_unit("fragile")
	unit.stats.max_hp = 1
	unit.stats.attack = 1
	var deck := _make_deck(unit)
	var entry := deck.get_entries()[0]
	var entry_id := entry.entry_id
	var econ := _make_economy(10)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var svc := MapShopService.new()
	var config := MapShopConfig.make_code_defaults()
	config.consumable_pool = [
		MapShopConfig._make_consumable("big_atk_potion", "大力量魔药", 2, 5, -1),
	]
	config.equipment_pool = []
	svc.configure(config, econ, deck, rng)
	svc.open_shop()
	svc._consumable_offers = [config.consumable_pool[0]]
	var gold_before := econ.gold
	var result := svc.try_buy_consumable_on_entry(0, entry_id)
	if int(result.get("result", -1)) != MapShopService.BuyResult.OK:
		return false
	if not bool(result.get("destroyed", false)):
		return false
	if result.get("entry", entry) != null:
		return false
	if deck.get_entry(entry_id) != null:
		return false
	if deck.get_entries().size() != 0:
		return false
	if econ.gold != gold_before - 2:
		return false
	if svc.get_consumable_offer(0) != null:
		return false
	return true


static func _test_cant_afford() -> bool:
	var unit := _make_unit()
	var deck := _make_deck(unit)
	var entry := deck.get_entries()[0]
	var econ := _make_economy(1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var svc := MapShopService.new()
	var config := MapShopConfig.make_code_defaults()
	svc.configure(config, econ, deck, rng)
	svc.open_shop()
	svc._consumable_offers = [MapShopConfig._make_consumable("qunbolong", "群伯龙", 5, 10, -5)]
	var offer_before := svc.get_consumable_offer(0)
	var result := svc.try_buy_consumable_on_entry(0, entry.entry_id)
	if int(result.get("result", -1)) != MapShopService.BuyResult.FAILED:
		return false
	if String(result.get("reason", "")) != "cant_afford":
		return false
	if svc.get_consumable_offer(0) != offer_before:
		return false
	if econ.gold != 1:
		return false
	return true


static func _test_refresh() -> bool:
	var deck := _make_deck(_make_unit())
	var econ := _make_economy(5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var svc := MapShopService.new()
	svc.configure(MapShopConfig.make_code_defaults(), econ, deck, rng)
	svc.open_shop()
	var gold_before := econ.gold
	var result := svc.try_refresh()
	if int(result.get("result", -1)) != MapShopService.BuyResult.OK:
		return false
	if econ.gold != gold_before - 2:
		return false
	return svc.get_consumable_offers().is_empty()


static func _test_triple_merge_without_equipment() -> bool:
	var unit := _make_unit("merge_u")
	var deck := _make_deck(unit, 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	deck.set_rng(rng)
	var a := DeckEntry.new()
	a.entry_id = 1
	a.unit = unit
	a.level = 1
	a.seat_index = 0
	a.seat_assign_seq = 1
	var b := DeckEntry.new()
	b.entry_id = 2
	b.unit = unit
	b.level = 1
	b.seat_index = 1
	b.seat_assign_seq = 2
	var c := DeckEntry.new()
	c.entry_id = 3
	c.unit = unit
	c.level = 1
	c.seat_index = 2
	c.seat_assign_seq = 3
	var copies: Array[DeckEntry] = [a, b, c]
	deck.restore_roster({
		"entries": copies,
		"next_entry_id": 4,
		"next_seat_seq": 3,
		"seat_cap_override": -1,
	})
	if not deck.try_auto_merge():
		return false
	if deck.size() != 1:
		return false
	var product: DeckEntry = deck.get_entries()[0]
	return product != null and product.level == 2
