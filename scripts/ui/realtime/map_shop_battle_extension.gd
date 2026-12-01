class_name MapShopBattleExtension
extends RefCounted
## 地图商店：Arena 上队伍 + 底栏（刷新 / 离开）。


var _battle: RealtimeBattleController
var _service: MapShopService
var _hud: Control
var _stats_label: Label
var _hint_label: Label
var _btn_refresh: Button
var _btn_leave: Button
var _team_slots: PrepareSlotBoard = PrepareSlotBoard.new()
var _animating: bool = false


func setup(battle: RealtimeBattleController) -> void:
	_battle = battle
	_ensure_hud()


func set_service(service: MapShopService) -> void:
	if _service != null and _service.shop_changed.is_connected(_on_shop_changed):
		_service.shop_changed.disconnect(_on_shop_changed)
	_service = service
	if _service != null and not _service.shop_changed.is_connected(_on_shop_changed):
		_service.shop_changed.connect(_on_shop_changed)


func clear_service() -> void:
	if _service != null and _service.shop_changed.is_connected(_on_shop_changed):
		_service.shop_changed.disconnect(_on_shop_changed)
	_service = null


func get_team_slots() -> PrepareSlotBoard:
	return _team_slots


func set_animating(enabled: bool) -> void:
	_animating = enabled
	_refresh_buttons()


func is_animating() -> bool:
	return _animating


func show_hud() -> void:
	_ensure_hud()
	_hud.visible = true
	_refresh()


func hide_hud() -> void:
	if _hud != null:
		_hud.visible = false


func sync_arena(arena: RealtimeArenaView, deck: DeckState, board_size: Vector2i) -> void:
	if arena == null:
		return
	arena.clear_enchant_mode()
	arena.clear_recruit_mode()
	arena.map_shop_active = true
	_rebuild_team_slots(deck, board_size)
	arena.recruit_team_slots = _team_slots
	arena.map_shop_offers = _build_offer_previews(board_size)
	arena.prepare_slots = null
	arena.enemy_slots = null
	arena.enemy_previews = []
	arena.sim = null
	arena.placement_active = false
	arena.queue_redraw()


func clear_arena(arena: RealtimeArenaView) -> void:
	if arena == null:
		return
	arena.clear_map_shop_mode()


func rebuild_team_slots(deck: DeckState, board_size: Vector2i) -> void:
	_rebuild_team_slots(deck, board_size)


func _rebuild_team_slots(deck: DeckState, board_size: Vector2i) -> void:
	var seat_rows := DeckConfig.DEFAULT_SEAT_ROWS
	var seat_cols := DeckConfig.DEFAULT_SEAT_COLS
	if deck != null:
		var config := deck.get_config()
		if config != null:
			seat_rows = config.get_seat_rows()
			seat_cols = config.get_seat_cols()
	## 与招募一致：上半场敌区几何、行序与我半场前排同向。
	_team_slots.configure_grid(seat_rows, seat_cols, board_size, true, true)
	if deck == null:
		return
	for entry in deck.get_entries():
		if entry == null:
			continue
		var seat_i := entry.seat_index
		if seat_i < 0 or seat_i >= _team_slots.slot_count or not _team_slots.is_empty(seat_i):
			seat_i = -1
			for i in _team_slots.slot_count:
				if _team_slots.is_empty(i) and deck.is_seat_free(i):
					seat_i = i
					break
			if seat_i < 0:
				continue
			deck.assign_seat(entry.entry_id, seat_i)
		_team_slots.try_assign_with_seq(seat_i, entry, entry.seat_assign_seq)


func _build_offer_previews(_board_size: Vector2i) -> Array:
	return []


func _ensure_hud() -> void:
	if _hud != null or _battle == null:
		return
	var dock := _battle.get_dock()
	if dock == null:
		return
	_hud = VBoxContainer.new()
	_hud.name = "MapShopHud"
	_hud.visible = false
	dock.add_child(_hud)
	_stats_label = Label.new()
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_child(_stats_label)
	_hint_label = Label.new()
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.text = "拖队伍换座"
	_hud.add_child(_hint_label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hud.add_child(row)
	_btn_refresh = Button.new()
	_btn_refresh.text = "刷新货架"
	_btn_refresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_refresh.pressed.connect(_on_refresh)
	row.add_child(_btn_refresh)
	_btn_leave = Button.new()
	_btn_leave.text = "离开"
	_btn_leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_leave.pressed.connect(_on_leave)
	row.add_child(_btn_leave)


func _refresh() -> void:
	if _service == null:
		return
	var gold := _service.get_gold()
	var cost := _service.get_refresh_cost()
	_stats_label.text = "%s · 刷新货架 %d 金" % [UiStatIcons.format_gold_label(gold), cost]
	_refresh_buttons()
	if _battle != null:
		_battle.refresh_map_shop_chrome()


func _refresh_buttons() -> void:
	if _btn_refresh != null and _service != null:
		var cost := _service.get_refresh_cost()
		_btn_refresh.text = "刷新货架（%d 金）" % cost
		_btn_refresh.disabled = _animating or not _service.can_refresh()
	if _btn_leave != null:
		_btn_leave.disabled = _animating


func set_hint(text: String) -> void:
	if _hint_label != null:
		_hint_label.text = text


func _on_refresh() -> void:
	if _service == null or _animating:
		return
	var result := _service.try_refresh()
	if int(result.get("result", MapShopService.BuyResult.FAILED)) != MapShopService.BuyResult.OK:
		var reason := String(result.get("reason", ""))
		match reason:
			"cant_afford":
				set_hint("金币不足，无法刷新")
			_:
				set_hint("无法刷新")
		_refresh()
		return
	set_hint("已刷新")
	_refresh()


func _on_leave() -> void:
	if _animating or _battle == null:
		return
	_battle.request_exit_map_shop()


func _on_shop_changed() -> void:
	_refresh()
	if _battle != null:
		_battle.on_map_shop_changed()
