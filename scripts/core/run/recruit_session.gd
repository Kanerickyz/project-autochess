class_name RecruitSession
extends RefCounted
## 招募阶段逻辑：进门快照、抽候选人、招募/替换、刷新、重置、跳过/完成。
## 不拥有 UI；只改 DeckState（队伍 As-Is）与 RunEconomy 金币。
## 候选人货架默认 5 **列**（RecruitConfig.candidate_count）；每名候选人占 footprint_w 列。
## 每个可招募角色本局 9 份：招募成功才扣除，拿光后不再出现。

signal session_changed
signal session_finished(kept_changes: bool)

const CANDIDATE_COUNT := 5
## 每个可招募角色在本局卡池中的份数。拿光后不再抽到。
const COPIES_PER_CHARACTER := 9

var config: RecruitConfig
var deck: DeckState
var economy: RunEconomy
var _rng: RandomNumberGenerator

var candidates: Array[UnitData] = []
## 与 candidates 同长：货架锚格列宽（买走后空槽仍占位，避免邻格左移）。
var candidate_column_spans: Array[int] = []
## 与 candidates 同长：锁定槽刷新时保留角色。
var candidate_locked: Array[bool] = []
var is_active: bool = false
var progress_ratio: float = 0.0
## 地图层号（1-based）；>0 时品阶解锁走 TierUnlock（T2 自第 4 层；T3 自倒数 6 层）。
var map_floor: int = 0
## 本幕普通层数；与 map_floor 一起算倒数 6 层档。
var map_floor_count: int = TierUnlock.DEFAULT_FLOOR_COUNT
## 无尽：品阶随 F 单向放开，不用「倒数层」假设。
var forward_tier_unlock: bool = false
## 开局招募：完成须队伍 ≥1，且禁用跳过；胜后招募保持 false。
var require_nonempty_roster: bool = false

var _snapshot_gold: int = 0
var _snapshot_entries: Array[DeckEntry] = []
var _snapshot_next_entry_id: int = 0
var _snapshot_candidates: Array[UnitData] = []
var _snapshot_column_spans: Array[int] = []
var _snapshot_locked: Array[bool] = []
## 跨场招募保留：上一场结束时仍锁定的候选人（按槽）。
var _persisted_candidates: Array[UnitData] = []
var _persisted_locked: Array[bool] = []
## 本 Run 已播过的队伍羁绊台词 id；招募重置不清除。
var played_party_bark_ids: PackedStringArray = PackedStringArray()
## 本局已招募拿走的份数（unit id → 次数）。出售 / 替换离队不退回。
var _taken_copies: Dictionary = {}
var _snapshot_taken_copies: Dictionary = {}


func configure(
	p_config: RecruitConfig,
	p_deck: DeckState,
	p_economy: RunEconomy,
	rng: RandomNumberGenerator = null,
) -> void:
	config = p_config
	deck = p_deck
	economy = p_economy
	if rng != null:
		_rng = rng
	else:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()


func begin(
	p_progress_ratio: float = 0.0,
	p_map_floor: int = 0,
	p_map_floor_count: int = TierUnlock.DEFAULT_FLOOR_COUNT,
) -> void:
	if deck == null or economy == null:
		push_error("RecruitSession.begin: deck/economy missing")
		return
	progress_ratio = clampf(p_progress_ratio, 0.0, 1.0)
	map_floor = maxi(0, p_map_floor)
	map_floor_count = maxi(1, p_map_floor_count)
	## 开局招募不继承上一场锁定。
	if require_nonempty_roster:
		clear_persisted_locks()
	candidates.clear()
	_roll_candidates()
	_capture_snapshot()
	is_active = true
	session_changed.emit()


## 清空跨场锁定（新 Run / 开局招募）。
func clear_persisted_locks() -> void:
	_persisted_candidates.clear()
	_persisted_locked.clear()


## 新 Run：清空队伍台词已播标记（与进门快照/重置无关）。
func clear_party_bark_flags() -> void:
	played_party_bark_ids = PackedStringArray()


## 新 Run：卡池份数重新装满。
func clear_taken_copies() -> void:
	_taken_copies.clear()
	_snapshot_taken_copies.clear()


## 该角色本局还没被拿走的份数（货架上未买的仍算在内）。
func get_copies_remaining(unit_id: String) -> int:
	return maxi(0, COPIES_PER_CHARACTER - _copies_taken(unit_id))


func get_candidates() -> Array[UnitData]:
	return candidates.duplicate()


## 若货架全空（异常池/导出资源），重抽一次并通知 UI。
func ensure_candidates_filled() -> bool:
	if not is_active:
		return false
	for unit in candidates:
		if unit != null:
			return false
	var pool := _player_pool()
	if pool.is_empty():
		push_warning("RecruitSession.ensure_candidates_filled: player unit pool is empty")
		return false
	_roll_candidates()
	for unit in candidates:
		if unit != null:
			session_changed.emit()
			return true
	push_warning("RecruitSession.ensure_candidates_filled: roll produced no candidates")
	return false


## 候选人货架总列宽（默认 5 格；非「最多 5 个条目」）。
func get_candidate_slot_count() -> int:
	if config != null:
		return config.get_candidate_count()
	return CANDIDATE_COUNT


func get_candidate_column_budget() -> int:
	return get_candidate_slot_count()


func get_candidate(index: int) -> UnitData:
	if index < 0 or index >= candidates.size():
		return null
	return candidates[index]


## 货架第 index 槽锚点占用的列宽（买走后空槽仍用原宽度，布局不左移）。
func get_candidate_column_span(index: int) -> int:
	_ensure_column_spans()
	if index < 0 or index >= candidates.size():
		return 1
	if index < candidate_column_spans.size() and candidate_column_spans[index] > 0:
		return candidate_column_spans[index]
	var unit := candidates[index]
	if unit != null:
		return unit.get_recruit_shelf_columns()
	return 1


func _ensure_column_spans() -> void:
	while candidate_column_spans.size() < candidates.size():
		var i := candidate_column_spans.size()
		var unit: UnitData = candidates[i]
		candidate_column_spans.append(
			unit.get_recruit_shelf_columns() if unit != null else 1
		)


func _pin_column_span(index: int) -> void:
	if index < 0 or index >= candidates.size():
		return
	_ensure_column_spans()
	var unit := candidates[index]
	if unit == null:
		return
	candidate_column_spans[index] = unit.get_recruit_shelf_columns()


func is_candidate_locked(index: int) -> bool:
	if index < 0 or index >= candidate_locked.size():
		return false
	return candidate_locked[index]


## 有候选人的槽可切换锁定；空槽强制解锁。返回切换后是否锁定。
func toggle_candidate_lock(index: int) -> bool:
	_ensure_lock_slots()
	if index < 0 or index >= candidates.size():
		return false
	if candidates[index] == null:
		candidate_locked[index] = false
		session_changed.emit()
		return false
	candidate_locked[index] = not candidate_locked[index]
	session_changed.emit()
	return candidate_locked[index]


func get_refresh_cost() -> int:
	if config == null:
		return RecruitConfig.DEFAULT_REFRESH_COST
	return config.get_refresh_cost()


func get_recruit_cost(unit: UnitData) -> int:
	if config == null:
		if unit != null and unit.cost > 0:
			return unit.cost
		return RecruitConfig.DEFAULT_UNIT_COST
	return config.get_recruit_cost(unit)


func get_seat_cap() -> int:
	## 队伍席位上限：取牌库 max_size 与座位网格总数的较小值。
	## 本版主路径 max_size=10、座位 4×5=20 → 上场 cap≈10；不用 deploy_cap。
	if deck == null:
		return 0
	var deck_cap := deck.get_max_size()
	var seat_grid := deck.get_slot_count()
	if deck_cap <= 0 and seat_grid <= 0:
		return 0
	if deck_cap <= 0:
		return seat_grid
	if seat_grid <= 0:
		return deck_cap
	return mini(deck_cap, seat_grid)


## 总拥有已满：已入座达上场席位上限且备战满（点买无法再招，除非可三合一溢出）。
func is_roster_full() -> bool:
	if deck == null:
		return true
	return not deck.can_add()


func get_preferred_tier() -> int:
	## 主路径：按地图层解锁（T2 自第 4 层；T3 自倒数 6 层）。无层号时回退旧进度三段。
	if map_floor > 0:
		return TierUnlock.get_max_unlocked_tier(map_floor, map_floor_count, forward_tier_unlock)
	if progress_ratio < 1.0 / 3.0:
		return 1
	if progress_ratio < 2.0 / 3.0:
		return 2
	return 3


func get_min_tier() -> int:
	if map_floor > 0:
		return TierUnlock.get_min_unlocked_tier(map_floor, map_floor_count, forward_tier_unlock)
	## 进度三段回退：后段踢出 T1，与倒数档一致。
	if progress_ratio >= 2.0 / 3.0:
		return 2
	return 1


func can_afford_recruit(candidate_index: int) -> bool:
	var unit := get_candidate(candidate_index)
	if unit == null or economy == null:
		return false
	return economy.can_afford(get_recruit_cost(unit))


func can_refresh() -> bool:
	if not is_active or economy == null:
		return false
	return economy.can_afford(get_refresh_cost())


## 总拥有已满时点买不可用；替换仅通过拖到已占座（见 try_recruit replace_entry_id）。
func needs_replace() -> bool:
	return is_roster_full()


## 满员时若买入会使「同 id 同 1 星」凑满 3 只并自动三合一，则无需换人。
func can_recruit_via_merge(unit: UnitData) -> bool:
	if unit == null or deck == null:
		return false
	return deck.would_complete_triple_on_add(unit, 1)


## 点买不强制选替换；总拥有满且不可三合一时为 true（UI 提示拖替换/先出售）。
func needs_replace_for_candidate(candidate_index: int) -> bool:
	if not is_roster_full():
		return false
	var unit := get_candidate(candidate_index)
	if can_recruit_via_merge(unit):
		return false
	return true


## 点买（seat_index<0、bench_slot<0 且无 replace）：上场未满→首空座；上场满且备战未满→备战；都满→失败。
## 拖到空座：seat_index≥0 落到该座。
## 拖到备战空格：bench_slot≥0 落到该格（不改点买优先上场）。
## 点选替换：replace_entry_id≥0，旧人不退金、继承座位（UI 拖候选人盖到已占座须拒绝，勿走本路径）。
## 例外：总拥有满但可三合一时允许短暂溢出买入。
func try_recruit(
	candidate_index: int,
	replace_entry_id: int = -1,
	seat_index: int = -1,
	bench_slot: int = -1,
) -> Dictionary:
	var result := {
		"ok": false,
		"reason": "inactive",
		"entry": null,
		"replaced": false,
		"seat_index": -1,
	}
	if not is_active or deck == null or economy == null:
		return result
	var unit := get_candidate(candidate_index)
	if unit == null:
		result["reason"] = "no_candidate"
		return result
	var cost := get_recruit_cost(unit)
	if not economy.can_afford(cost):
		result["reason"] = "no_gold"
		return result

	## 拖到已占座：随时可替换（旧人不退金）。
	if replace_entry_id >= 0:
		if deck.get_entry(replace_entry_id) == null:
			result["reason"] = "bad_replace"
			return result
		if not economy.spend(cost):
			result["reason"] = "no_gold"
			return result
		var replaced := deck.replace_entry(replace_entry_id, unit)
		if replaced == null:
			economy.grant(cost)
			result["reason"] = "replace_failed"
			return result
		_note_copy_taken(unit)
		_pin_column_span(candidate_index)
		candidates[candidate_index] = null
		_set_candidate_locked(candidate_index, false)
		result["ok"] = true
		result["reason"] = "replaced"
		result["entry"] = replaced
		result["replaced"] = true
		result["seat_index"] = replaced.seat_index
		session_changed.emit()
		return result

	if bench_slot >= 0:
		return _try_recruit_onto_bench(candidate_index, unit, cost, bench_slot, result)

	var merge_overflow := is_roster_full() and can_recruit_via_merge(unit)
	if is_roster_full() and not merge_overflow:
		result["reason"] = "roster_full"
		return result

	## 指定空座（拖上区）；占用则回退为点买优先上场（满则备战）。
	var preferred := seat_index
	## 点买与回退路径一律 prefer_bench=false：先空座，席位满再进备战。
	var prefer_bench := false
	if preferred >= 0:
		if not deck.can_seat_unit(unit) and not merge_overflow:
			result["reason"] = "seat_cap_full"
			return result
		if not deck.is_seat_free_for_unit(preferred, unit):
			result["reason"] = "seat_occupied"
			return result

	if not economy.spend(cost):
		result["reason"] = "no_gold"
		return result
	var entry := deck.add_entry(unit, 0, preferred, prefer_bench)
	if entry == null:
		economy.grant(cost)
		result["reason"] = "add_failed"
		return result
	_note_copy_taken(unit)
	_pin_column_span(candidate_index)
	candidates[candidate_index] = null
	_set_candidate_locked(candidate_index, false)
	result["ok"] = true
	result["reason"] = "merged" if merge_overflow else "added"
	result["entry"] = entry
	result["seat_index"] = entry.seat_index
	session_changed.emit()
	return result


## 拖候选人到指定备战格：扣费后落到该格。放不下则不扣费。
func _try_recruit_onto_bench(
	candidate_index: int,
	unit: UnitData,
	cost: int,
	bench_slot: int,
	result: Dictionary,
) -> Dictionary:
	if bench_slot >= DeckState.BENCH_CAPACITY:
		result["reason"] = "bad_bench"
		return result
	var merge_overflow := is_roster_full() and can_recruit_via_merge(unit)
	if is_roster_full() and not merge_overflow:
		result["reason"] = "roster_full"
		return result
	if not merge_overflow and not deck.can_bench_more():
		result["reason"] = "bench_full"
		return result
	if not merge_overflow and not deck.is_bench_free_for_unit(bench_slot, unit):
		result["reason"] = "bench_occupied"
		return result
	if not economy.spend(cost):
		result["reason"] = "no_gold"
		return result
	var entry := deck.add_entry(unit, 0, -1, true)
	if entry == null:
		economy.grant(cost)
		result["reason"] = "add_failed"
		return result
	## 新买的人还没有备战格：直接写目标格。不要先经布局收成第 0 格。
	if entry.seat_index < 0 and entry.bench_slot_index < 0:
		entry.bench_slot_index = bench_slot
	elif (
		entry.seat_index < 0
		and entry.bench_slot_index != bench_slot
		and deck.is_bench_free_for_unit(bench_slot, entry.unit, entry.entry_id)
	):
		deck.try_place_on_bench(entry.entry_id, bench_slot)
	_note_copy_taken(unit)
	_pin_column_span(candidate_index)
	candidates[candidate_index] = null
	_set_candidate_locked(candidate_index, false)
	result["ok"] = true
	result["reason"] = "merged" if merge_overflow else "benched"
	result["entry"] = entry
	result["seat_index"] = entry.seat_index
	session_changed.emit()
	return result


## 招募上区换座：写回 DeckState 持久占位（与准备换座同一规则）。
func try_swap_seat(entry_id: int, target_seat: int) -> bool:
	if not is_active or deck == null:
		return false
	if deck.get_entry(entry_id) == null:
		return false
	if not deck.swap_seats(entry_id, target_seat):
		return false
	session_changed.emit()
	return true


## 招募：备战成员与已入座成员互换（双方换到对方原来的席位）。
func try_swap_bench_with_seat(entry_id: int, target_seat: int) -> bool:
	if not is_active or deck == null:
		return false
	if deck.get_entry(entry_id) == null:
		return false
	if not deck.try_swap_bench_with_seat(entry_id, target_seat):
		return false
	session_changed.emit()
	return true


## 招募：入座↔备战 / 备战换格；备战满且无交换目标时失败。
func try_move_to_bench(entry_id: int, target_bench_slot: int = -1) -> bool:
	if not is_active or deck == null:
		return false
	if deck.get_entry(entry_id) == null:
		return false
	if not deck.try_place_on_bench(entry_id, target_bench_slot):
		return false
	session_changed.emit()
	return true


func try_refresh() -> bool:
	if not can_refresh():
		return false
	var cost := get_refresh_cost()
	if not economy.spend(cost):
		return false
	_roll_unlocked_candidates()
	session_changed.emit()
	return true


## 出售上区队伍成员：正常退金并腾位；变动计入快照，可 reset。
func try_sell(entry_id: int) -> Dictionary:
	var result := {"ok": false, "reason": "inactive", "gold": 0, "entry_id": entry_id}
	if not is_active or deck == null or economy == null:
		return result
	var entry := deck.get_entry(entry_id)
	if entry == null:
		result["reason"] = "bad_entry"
		return result
	var price := DeckUpgradeService.get_sell_price(entry)
	if not deck.remove_entry(entry_id):
		result["reason"] = "remove_failed"
		return result
	economy.grant(price)
	result["ok"] = true
	result["reason"] = "sold"
	result["gold"] = price
	session_changed.emit()
	return result


func reset() -> void:
	if not is_active or deck == null or economy == null:
		return
	_restore_snapshot()
	session_changed.emit()


func can_finish() -> bool:
	if not is_active:
		return false
	if require_nonempty_roster:
		return deck != null and deck.size() >= 1
	return true


func can_skip() -> bool:
	if not is_active:
		return false
	## 开局禁用跳过（空队不可离开）。
	if require_nonempty_roster:
		return false
	return true


func skip() -> void:
	if not can_skip():
		return
	## 先记下当前锁定，再 reset 队伍/金币；锁定跨场保留，本场养成改动仍丢弃。
	_persist_locks_for_next_session()
	reset()
	is_active = false
	session_finished.emit(false)


func finish() -> void:
	if not can_finish():
		return
	_persist_locks_for_next_session()
	is_active = false
	session_finished.emit(true)


func should_offer_recruit(node_type: MapNodeType.Type, won: bool) -> bool:
	if not won:
		return false
	if node_type == MapNodeType.Type.BOSS:
		return false
	return node_type == MapNodeType.Type.COMBAT or node_type == MapNodeType.Type.ELITE


func _capture_snapshot() -> void:
	_snapshot_gold = economy.gold if economy != null else 0
	_snapshot_entries.clear()
	_snapshot_next_entry_id = 0
	if deck != null:
		var roster := deck.capture_roster()
		var source: Array = roster.get("entries", [])
		for item in source:
			if item is DeckEntry:
				_snapshot_entries.append(item as DeckEntry)
		_snapshot_next_entry_id = int(roster.get("next_entry_id", 0))
	_snapshot_candidates = candidates.duplicate()
	_snapshot_column_spans = candidate_column_spans.duplicate()
	_snapshot_locked = candidate_locked.duplicate()
	_snapshot_taken_copies = _taken_copies.duplicate()


func _restore_snapshot() -> void:
	if economy != null:
		var delta := _snapshot_gold - economy.gold
		if delta > 0:
			economy.grant(delta)
		elif delta < 0:
			economy.spend(-delta)
	if deck != null:
		deck.restore_roster({
			"entries": _snapshot_entries,
			"next_entry_id": _snapshot_next_entry_id,
		})
	candidates = _snapshot_candidates.duplicate()
	candidate_column_spans = _snapshot_column_spans.duplicate()
	candidate_locked = _snapshot_locked.duplicate()
	_taken_copies = _snapshot_taken_copies.duplicate()
	_ensure_lock_slots()


func _roll_candidates() -> void:
	candidates.clear()
	candidate_column_spans.clear()
	candidate_locked.clear()
	## 先放回跨场锁定，再按剩余列宽补抽。
	_apply_persisted_locks()
	_fill_candidates_by_column_budget(get_preferred_tier(), _candidate_columns_used())


## 离开招募时写入跨场锁定；下一场 begin 时套回锁定槽。
func _persist_locks_for_next_session() -> void:
	_persisted_candidates.clear()
	_persisted_locked.clear()
	_ensure_lock_slots()
	var max_slots := CANDIDATE_COUNT
	for i in max_slots:
		var locked := i < candidate_locked.size() and candidate_locked[i]
		var unit: UnitData = candidates[i] if i < candidates.size() else null
		if locked and unit != null:
			_persisted_candidates.append(unit)
			_persisted_locked.append(true)
		else:
			_persisted_candidates.append(null)
			_persisted_locked.append(false)


func _apply_persisted_locks() -> void:
	if _persisted_locked.is_empty():
		return
	var budget := get_candidate_column_budget()
	var preferred := get_preferred_tier()
	var min_tier := get_min_tier()
	var col := _candidate_columns_used()
	var max_slots := CANDIDATE_COUNT
	for i in max_slots:
		if i >= _persisted_locked.size() or not _persisted_locked[i]:
			continue
		var unit: UnitData = _persisted_candidates[i] if i < _persisted_candidates.size() else null
		if unit == null:
			continue
		if unit.tier > preferred or unit.tier < min_tier:
			continue
		if _copies_remaining_for_roll(unit) <= 0:
			continue
		var w := unit.get_recruit_shelf_columns()
		if col + w > budget:
			continue
		candidates.append(unit)
		candidate_column_spans.append(w)
		candidate_locked.append(true)
		col += w


## 刷新：锁定槽保留角色；未锁定槽重抽。
func _roll_unlocked_candidates() -> void:
	var preferred := get_preferred_tier()
	var budget := get_candidate_column_budget()
	var kept_units: Array[UnitData] = []
	var kept_spans: Array[int] = []
	var kept_locked: Array[bool] = []
	var col := 0
	for i in candidates.size():
		var unit := candidates[i]
		var locked := i < candidate_locked.size() and candidate_locked[i]
		if locked and unit != null:
			var w := get_candidate_column_span(i)
			if col + w <= budget:
				kept_units.append(unit)
				kept_spans.append(w)
				kept_locked.append(true)
				col += w
	candidates = kept_units
	candidate_column_spans = kept_spans
	candidate_locked = kept_locked
	_fill_candidates_by_column_budget(preferred, col)


func _ensure_lock_slots() -> void:
	while candidate_locked.size() < candidates.size():
		candidate_locked.append(false)
	while candidate_locked.size() > candidates.size() and candidate_locked.size() > 0:
		candidate_locked.pop_back()


func _candidate_columns_used() -> int:
	var col := 0
	for i in candidates.size():
		col += get_candidate_column_span(i)
	return col


## 在已有 col_start 列占用下，用剩余货架列宽补抽候选人。
func _fill_candidates_by_column_budget(preferred_tier: int, col_start: int = 0) -> void:
	var budget := get_candidate_column_budget()
	var col := col_start
	var tries := 0
	while col < budget and tries < 96:
		tries += 1
		var unit := _pick_one(preferred_tier)
		if unit == null:
			break
		var w := unit.get_recruit_shelf_columns()
		if col + w > budget:
			continue
		candidates.append(unit)
		candidate_column_spans.append(w)
		candidate_locked.append(false)
		col += w


func _set_candidate_locked(index: int, locked: bool) -> void:
	_ensure_lock_slots()
	if index < 0 or index >= candidate_locked.size():
		return
	candidate_locked[index] = locked


func _pick_one(preferred_tier: int) -> UnitData:
	var pool := _player_pool()
	if pool.is_empty():
		return null
	## 解锁到 T 时：把 [min, T] 并入可抽池（倒数 6 层起 min=2，不再出 T1）。
	## 已拿走的份数，加上当前货架上还没买的，不能超过每角色 9 份。
	var min_tier := get_min_tier()
	var tier_matched: Array[UnitData] = []
	var unlocked: Array[UnitData] = []
	for unit in pool:
		if unit == null:
			continue
		if unit.tier < min_tier or unit.tier > preferred_tier:
			continue
		tier_matched.append(unit)
		if _copies_remaining_for_roll(unit) > 0:
			unlocked.append(unit)
	if not unlocked.is_empty():
		return unlocked[_rng.randi_range(0, unlocked.size() - 1)]
	if not tier_matched.is_empty():
		return null
	var fallback: Array[UnitData] = []
	for unit in pool:
		if unit == null:
			continue
		if _copies_remaining_for_roll(unit) > 0:
			fallback.append(unit)
	if fallback.is_empty():
		return null
	return fallback[_rng.randi_range(0, fallback.size() - 1)]


func _copies_taken(unit_id: String) -> int:
	return int(_taken_copies.get(unit_id, 0))


func _copies_on_shelf(unit_id: String) -> int:
	if unit_id.is_empty():
		return 0
	var count := 0
	for unit in candidates:
		if unit != null and unit.id == unit_id:
			count += 1
	return count


## 还能再摆上货架的份数。无名单位不设库存上限。
func _copies_remaining_for_roll(unit: UnitData) -> int:
	if unit == null:
		return 0
	if unit.id.is_empty():
		return COPIES_PER_CHARACTER
	return COPIES_PER_CHARACTER - _copies_taken(unit.id) - _copies_on_shelf(unit.id)


func _note_copy_taken(unit: UnitData) -> void:
	if unit == null or unit.id.is_empty():
		return
	_taken_copies[unit.id] = _copies_taken(unit.id) + 1


func _player_pool() -> Array[UnitData]:
	var raw: Array[UnitData] = []
	if config != null:
		raw = config.get_unit_pool()
	var result: Array[UnitData] = []
	for unit in raw:
		if unit == null:
			continue
		if unit.team_default != UnitInstance.Team.PLAYER:
			continue
		result.append(unit)
	return result
