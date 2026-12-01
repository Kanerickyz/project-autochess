class_name MapShopService
extends RefCounted
## 地图商店规则：消耗品购买、刷新、换座写回。货架默认不预填消耗品。

signal shop_changed

enum BuyResult { FAILED, OK }

var _config: MapShopConfig
var _economy: RunEconomy
var _deck: DeckState
var _rng: RandomNumberGenerator
var _open: bool = false
var _consumable_offers: Array = []


func configure(
	config: MapShopConfig,
	economy: RunEconomy,
	deck: DeckState,
	rng: RandomNumberGenerator = null,
) -> void:
	_config = config if config != null else MapShopConfig.make_code_defaults()
	_economy = economy
	_deck = deck
	_rng = rng if rng != null else RandomNumberGenerator.new()
	if rng == null:
		_rng.randomize()
	_open = false
	_consumable_offers.clear()


func is_open() -> bool:
	return _open


func open_shop() -> void:
	_open = true
	_consumable_offers.clear()
	shop_changed.emit()


func close_shop() -> void:
	_open = false
	_consumable_offers.clear()
	shop_changed.emit()


func get_refresh_cost() -> int:
	if _config == null:
		return MapShopConfig.DEFAULT_REFRESH_COST
	return _config.get_refresh_cost()


func get_gold() -> int:
	return _economy.gold if _economy != null else 0


func get_consumable_offers() -> Array:
	return _consumable_offers.duplicate()


func get_consumable_offer(index: int) -> MapShopConsumableData:
	if index < 0 or index >= _consumable_offers.size():
		return null
	return _consumable_offers[index] as MapShopConsumableData


func can_afford(cost: int) -> bool:
	if _economy == null:
		return false
	return _economy.can_afford(maxi(0, cost))


func can_refresh() -> bool:
	return _open and can_afford(get_refresh_cost())


func roll_consumables() -> void:
	_consumable_offers.clear()
	if _config == null:
		return
	var pool := _config.get_consumable_pool()
	var slots := _config.get_consumable_slot_count()
	for _i in slots:
		if pool.is_empty():
			_consumable_offers.append(null)
			continue
		var pick: MapShopConsumableData = pool[_rng.randi_range(0, pool.size() - 1)]
		_consumable_offers.append(pick)


## 刷新货架：扣费后清空当前消耗品货架（默认不预填）。
func try_refresh_consumables() -> Dictionary:
	return try_refresh()


func try_refresh() -> Dictionary:
	var failed := {"result": BuyResult.FAILED, "reason": "failed"}
	if not _open or _economy == null:
		failed["reason"] = "shop_closed"
		return failed
	var cost := get_refresh_cost()
	if not _economy.spend(cost):
		failed["reason"] = "cant_afford"
		return failed
	_consumable_offers.clear()
	shop_changed.emit()
	return {"result": BuyResult.OK, "reason": ""}


## 拖消耗品到角色：扣金、永久改攻血、槽空。金不足/非法目标失败且货架保留。
func try_buy_consumable_on_entry(slot_index: int, entry_id: int) -> Dictionary:
	var failed := {"result": BuyResult.FAILED, "reason": "failed", "entry": null}
	if not _open or _deck == null or _economy == null:
		failed["reason"] = "shop_closed"
		return failed
	var item := get_consumable_offer(slot_index)
	if item == null:
		failed["reason"] = "empty_slot"
		return failed
	var entry := _deck.get_entry(entry_id)
	if entry == null:
		failed["reason"] = "no_target"
		return failed
	var cost := maxi(0, item.cost)
	if not _economy.spend(cost):
		failed["reason"] = "cant_afford"
		return failed
	entry.bonus_attack += item.bonus_attack
	if item.bonus_max_hp > 0:
		_deck.add_bonus_max_hp(entry, item.bonus_max_hp)
	elif item.bonus_max_hp < 0:
		entry.bonus_max_hp += item.bonus_max_hp
	## 永久生命降至 ≤0：角色销毁离队（不退金、不出售）。
	var destroyed := false
	if DeckUpgradeService.get_display_max_hp(entry) <= 0:
		var doomed_id := entry.entry_id
		destroyed = _deck.remove_entry(doomed_id)
		entry = null
	_consumable_offers[slot_index] = null
	if not destroyed:
		_deck.deck_changed.emit()
	shop_changed.emit()
	return {
		"result": BuyResult.OK,
		"reason": "",
		"entry": entry,
		"destroyed": destroyed,
	}


func try_swap_seat(entry_id: int, target_seat: int) -> bool:
	if not _open or _deck == null:
		return false
	return _deck.swap_seats(entry_id, target_seat)
