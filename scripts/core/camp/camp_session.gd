class_name CampSession
extends RefCounted
## 营地自走棋最小一局。金币为占位。不改战斗内核，只决定打哪一场现有遭遇。
## 不恢复羁绊、装备、徽章、禁移。

signal state_changed

enum Line { MELEE, RANGED }
enum EndReason { NONE, BUILDINGS_DESTROYED }

const RECRUIT_COST := 3
const START_GOLD := 9
const WIN_GOLD := 9
const UPGRADE_COST := 3
const BUILD_COST := 3
const BUILDING_DURABILITY := 1
const DEPLOY_CAP := 5
const SEAT_ROWS := 2
const SEAT_COLS := 5
const UNIT_DIR := "res://resources/units/realtime"
const NORMAL_ENCOUNTER_PATH := "res://resources/encounters/realtime/rt_combat_01.tres"
const BOSS_ENCOUNTER_PATH := "res://resources/encounters/realtime/rt_boss_01.tres"

var gold: int = START_GOLD
var wins: int = 0
var choice_pending: bool = false
var branch_taken: String = ""
var ended: bool = false
var end_reason: EndReason = EndReason.NONE
var last_report: String = ""
var deck: DeckState

var _buildings: Array = []
var _next_built_order: int = 0
var _catalog: Array[UnitData] = []


class CampBuilding:
	var line: int = 0
	var level: int = 1
	var durability: int = 1
	var standing: bool = true
	var built_order: int = 0


static func create() -> CampSession:
	var session := CampSession.new()
	session._setup_fresh()
	return session


func get_building(line: Line) -> CampBuilding:
	for item in _buildings:
		var building := item as CampBuilding
		if building != null and building.line == line:
			return building
	return null


func standing_buildings() -> Array:
	var result: Array = []
	for item in _buildings:
		var building := item as CampBuilding
		if building != null and building.standing:
			result.append(building)
	return result


func offers_for(line: Line) -> Array[UnitData]:
	var building := get_building(line)
	if building == null or not building.standing:
		return []
	return _offers_for_level(line, building.level)


func can_fight() -> bool:
	if ended or choice_pending or deck == null:
		return false
	if standing_buildings().is_empty():
		return false
	return deck.get_seated_population() >= 1


func uses_behead() -> bool:
	return wins >= 1


func pending_floor_index() -> int:
	return wins


func pending_node_type() -> int:
	if uses_behead():
		return MapNodeType.Type.BOSS
	return MapNodeType.Type.COMBAT


func pending_encounter() -> EncounterData:
	var path := BOSS_ENCOUNTER_PATH if uses_behead() else NORMAL_ENCOUNTER_PATH
	return load(path) as EncounterData


func recruit(unit: UnitData) -> String:
	if ended:
		return "本局已结束"
	if choice_pending:
		return "先选择升级近战营或盖远程营"
	if unit == null:
		return "没有这个兵"
	if gold < RECRUIT_COST:
		return "金币不够"
	if deck == null or not deck.can_add():
		return "上场和备战都满了"
	if not _catalog_has(unit):
		return "不是可征的现有单位"
	var line := _line_of(unit)
	var building := get_building(line)
	if building == null or not building.standing:
		return "%s还没盖好" % line_label(line)
	if unit.tier != building.level:
		return "这座营现在征的不是这一档"
	gold -= RECRUIT_COST
	var entry := deck.add_entry(unit)
	if entry == null:
		gold += RECRUIT_COST
		return "上场和备战都满了"
	last_report = "征到%s，花费 %d 金币" % [_unit_label(unit), RECRUIT_COST]
	state_changed.emit()
	return ""


func choose_upgrade_melee() -> String:
	if ended:
		return "本局已结束"
	if not choice_pending:
		return "现在不能升级"
	if gold < UPGRADE_COST:
		return "金币不够"
	var melee := get_building(Line.MELEE)
	if melee == null or not melee.standing:
		return "近战营已倒塌"
	if melee.level >= 2:
		return "近战营已经升过"
	gold -= UPGRADE_COST
	melee.level = 2
	branch_taken = "upgrade"
	choice_pending = false
	last_report = "近战营升到第 2 档，之后征更强的近战"
	state_changed.emit()
	return ""


func choose_build_ranged() -> String:
	if ended:
		return "本局已结束"
	if not choice_pending:
		return "现在不能盖营"
	if gold < BUILD_COST:
		return "金币不够"
	if get_building(Line.RANGED) != null:
		return "远程营已经在了"
	gold -= BUILD_COST
	_add_building(Line.RANGED, 1)
	branch_taken = "build_ranged"
	choice_pending = false
	last_report = "盖好远程营，可以征远程"
	state_changed.emit()
	return ""


func apply_combat_result(won: bool) -> void:
	if ended:
		last_report = "本局已经结束"
		state_changed.emit()
		return
	if won:
		gold += WIN_GOLD
		wins += 1
		if branch_taken.is_empty():
			choice_pending = true
			last_report = "胜利。金币 +%d。二选一：升级近战营，或盖远程营。" % WIN_GOLD
		else:
			last_report = "胜利。金币 +%d。" % WIN_GOLD
		state_changed.emit()
		return
	var hit := _damage_lowest_building()
	if hit == null:
		ended = true
		end_reason = EndReason.BUILDINGS_DESTROYED
		last_report = "失败。没有还站着的建筑，本局结束。"
	elif ended:
		last_report = "失败。%s倒塌。两座都倒了，本局结束。队伍不带去下一局。" % line_label(hit.line)
	else:
		last_report = "失败。%s倒塌。还剩建筑，可以再征再战。" % line_label(hit.line)
	state_changed.emit()


func move_to_bench(entry_id: int, bench_slot: int = -1) -> bool:
	if ended or deck == null:
		return false
	var ok := deck.try_move_seat_to_bench(entry_id, bench_slot)
	if ok:
		state_changed.emit()
	return ok


func move_to_seat(entry_id: int, seat_index: int) -> bool:
	if ended or deck == null:
		return false
	var ok := deck.assign_seat(entry_id, seat_index)
	if ok:
		state_changed.emit()
	return ok


func swap_bench_with_seat(bench_entry_id: int, seat_index: int) -> bool:
	if ended or deck == null:
		return false
	var ok := deck.try_swap_bench_with_seat(bench_entry_id, seat_index)
	if ok:
		state_changed.emit()
	return ok


static func line_label(line: int) -> String:
	if line == Line.RANGED:
		return "远程营"
	return "近战营"


func _setup_fresh() -> void:
	gold = START_GOLD
	wins = 0
	choice_pending = false
	branch_taken = ""
	ended = false
	end_reason = EndReason.NONE
	last_report = "开局一座近战营。金币够征 3 人。上场上限 5，备战 5。"
	_buildings.clear()
	_next_built_order = 0
	_catalog = _load_catalog()
	_add_building(Line.MELEE, 1)
	deck = _make_deck()


func _make_deck() -> DeckState:
	var config := DeckConfig.new()
	config.max_size = DEPLOY_CAP
	config.max_board_units = DEPLOY_CAP
	config.seat_rows = SEAT_ROWS
	config.seat_cols = SEAT_COLS
	config.starting_count = 0
	config.starting_units = []
	config.hand_width = 0
	var state := DeckState.new()
	state.configure(config)
	return state


func _add_building(line: int, level: int) -> CampBuilding:
	var building := CampBuilding.new()
	building.line = line
	building.level = level
	building.durability = BUILDING_DURABILITY
	building.standing = true
	building.built_order = _next_built_order
	_next_built_order += 1
	_buildings.append(building)
	return building


func _damage_lowest_building() -> CampBuilding:
	var alive: Array = standing_buildings()
	if alive.is_empty():
		ended = true
		end_reason = EndReason.BUILDINGS_DESTROYED
		return null
	alive.sort_custom(func(a: CampBuilding, b: CampBuilding) -> bool:
		if a.durability != b.durability:
			return a.durability < b.durability
		return a.built_order < b.built_order
	)
	var hit := alive[0] as CampBuilding
	hit.durability -= 1
	if hit.durability <= 0:
		hit.durability = 0
		hit.standing = false
	if standing_buildings().is_empty():
		ended = true
		end_reason = EndReason.BUILDINGS_DESTROYED
	return hit


func _offers_for_level(line: Line, level: int) -> Array[UnitData]:
	var tier := maxi(1, level)
	var result: Array[UnitData] = []
	for unit in _catalog:
		if unit.tier != tier:
			continue
		if _line_of(unit) != line:
			continue
		result.append(unit)
	return result


func _catalog_has(unit: UnitData) -> bool:
	for item in _catalog:
		if item.id == unit.id:
			return true
	return false


func _line_of(unit: UnitData) -> Line:
	if UnitPowerScore.is_ranged(unit):
		return Line.RANGED
	return Line.MELEE


func _load_catalog() -> Array[UnitData]:
	var result: Array[UnitData] = []
	var dir := DirAccess.open(UNIT_DIR)
	if dir == null:
		push_error("CampSession: cannot open %s" % UNIT_DIR)
		return result
	var names := dir.get_files()
	names.sort()
	for file_name in names:
		if not file_name.ends_with(".tres"):
			continue
		var unit := load("%s/%s" % [UNIT_DIR, file_name]) as UnitData
		if not _is_recruitable(unit):
			continue
		result.append(unit)
	result.sort_custom(func(a: UnitData, b: UnitData) -> bool:
		return a.id < b.id
	)
	return result


func _is_recruitable(unit: UnitData) -> bool:
	if unit == null or unit.id.is_empty() or unit.stats == null:
		return false
	if unit.team_default != UnitInstance.Team.PLAYER:
		return false
	if unit.is_boss_leader:
		return false
	if unit.id.begins_with("boss_") or unit.id.begins_with("token_") or unit.id.begins_with("enemy_"):
		return false
	return true


static func _unit_label(unit: UnitData) -> String:
	if unit == null:
		return "单位"
	if not unit.display_name.is_empty():
		return unit.display_name
	return unit.id
