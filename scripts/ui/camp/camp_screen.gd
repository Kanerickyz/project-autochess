class_name CampScreen
extends Control
## 营地最小一局界面。战斗调用现有 RealtimeBattleController，不改战斗内核。

const MAIN_MENU_PATH := "res://scenes/main/main_menu.tscn"
const BATTLE_SCENE := preload("res://scenes/combat/realtime/realtime_battle.tscn")
const LEVEL_PATH := "res://resources/levels/board_act1.tres"
const ECONOMY_PATH := "res://resources/economy/default_economy.tres"

const COLOR_BG := Color(0.11, 0.13, 0.16, 1.0)
const COLOR_TEXT := Color(0.97, 0.95, 0.90, 1.0)
const COLOR_MUTED := Color(0.78, 0.74, 0.66, 1.0)
const COLOR_MELEE := Color(0.46, 0.32, 0.18, 1.0)
const COLOR_RANGED := Color(0.18, 0.32, 0.46, 1.0)
const COLOR_DOWN := Color(0.28, 0.28, 0.30, 1.0)
const COLOR_SEAT := Color(0.33, 0.40, 0.30, 1.0)
const COLOR_EMPTY := Color(0.18, 0.20, 0.24, 1.0)
const COLOR_SELECTED := Color(0.62, 0.48, 0.22, 1.0)

var session: CampSession
var _battle: RealtimeBattleController
var _economy: RunEconomy
var _level: LevelData
var _in_battle: bool = false
var _selected_entry_id: int = -1

var _camp_root: Control
var _battle_host: Control
var _gold_label: Label
var _status_label: Label
var _hint_label: Label
var _melee_panel: PanelContainer
var _ranged_panel: PanelContainer
var _melee_label: Label
var _ranged_label: Label
var _fight_button: Button
var _seat_grid: GridContainer
var _bench_row: HBoxContainer
var _recruit_box: GridContainer
var _choice_overlay: Control
var _end_overlay: Control
var _end_label: Label


func _ready() -> void:
	session = CampSession.create()
	_level = load(LEVEL_PATH) as LevelData
	var economy_config := load(ECONOMY_PATH) as EconomyConfig
	_economy = RunEconomy.new()
	if economy_config != null:
		_economy.configure(economy_config)
	_economy.reset()
	_economy.gold = 0
	_build_ui()
	refresh_view()


func refresh_view() -> void:
	if session == null:
		return
	_gold_label.text = "营地金币 %d（占位）" % session.gold
	_status_label.text = _status_text()
	_hint_label.text = session.last_report
	_style_building(_melee_panel, _melee_label, CampSession.Line.MELEE)
	_style_building(_ranged_panel, _ranged_label, CampSession.Line.RANGED)
	_fight_button.disabled = _in_battle or not session.can_fight()
	_fight_button.text = "打首领（斩首）" if session.uses_behead() else "打普通遭遇（清波）"
	_refresh_slots()
	_refresh_recruits()
	_choice_overlay.visible = session.choice_pending and not session.ended and not _in_battle
	_end_overlay.visible = session.ended and not _in_battle
	if session.ended:
		_end_label.text = session.last_report


func _status_text() -> String:
	var seated := session.deck.get_seated_population()
	var benched := session.deck.get_bench_count()
	var rule := "清波" if not session.uses_behead() else "斩首"
	return "已胜 %d 场 · 下一场%s · 上场 %d/%d · 备战 %d/5" % [
		session.wins, rule, seated, CampSession.DEPLOY_CAP, benched,
	]


func _building_text(line: int) -> String:
	var building := session.get_building(line)
	var title := CampSession.line_label(line)
	if building == null:
		return "%s\n还没盖" % title
	if not building.standing:
		return "%s\n倒塌" % title
	return "%s\n完好 · 第 %d 档 · 耐久 %d" % [title, building.level, building.durability]


func _style_building(panel: PanelContainer, label: Label, line: int) -> void:
	label.text = _building_text(line)
	var building := session.get_building(line)
	var color := COLOR_DOWN
	if building != null and building.standing:
		color = COLOR_MELEE if line == CampSession.Line.MELEE else COLOR_RANGED
	panel.add_theme_stylebox_override("panel", _flat(color, Color(0.90, 0.82, 0.62, 1.0)))


func _refresh_slots() -> void:
	_fill_seat_buttons()
	_fill_bench_buttons()


func _fill_seat_buttons() -> void:
	var count := session.deck.get_slot_count()
	while _seat_grid.get_child_count() < count:
		var index := _seat_grid.get_child_count()
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 52)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(_on_seat_pressed.bind(index))
		_seat_grid.add_child(button)
	for index in count:
		var button := _seat_grid.get_child(index) as Button
		var entry := _entry_at_seat(index)
		_paint_slot(button, entry, "空座")


func _fill_bench_buttons() -> void:
	var count := session.deck.get_bench_capacity()
	while _bench_row.get_child_count() < count:
		var index := _bench_row.get_child_count()
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 48)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(_on_bench_pressed.bind(index))
		_bench_row.add_child(button)
	for index in count:
		var button := _bench_row.get_child(index) as Button
		var entry := session.deck.get_entry_at_bench_slot(index)
		_paint_slot(button, entry, "空")


func _paint_slot(button: Button, entry: DeckEntry, empty_text: String) -> void:
	var selected := entry != null and entry.entry_id == _selected_entry_id
	if entry == null:
		button.text = empty_text
		button.add_theme_color_override("font_color", COLOR_MUTED)
		button.add_theme_stylebox_override("normal", _flat(COLOR_EMPTY, Color(0.45, 0.42, 0.36, 1.0)))
	else:
		var prefix := "▶ " if selected else ""
		button.text = "%s%s" % [prefix, _entry_label(entry)]
		button.add_theme_color_override("font_color", COLOR_TEXT)
		var fill := COLOR_SELECTED if selected else COLOR_SEAT
		button.add_theme_stylebox_override("normal", _flat(fill, Color(0.86, 0.78, 0.52, 1.0)))


func _refresh_recruits() -> void:
	for child in _recruit_box.get_children():
		child.hide()
		child.queue_free()
	if session.choice_pending or session.ended:
		return
	for line in [CampSession.Line.MELEE, CampSession.Line.RANGED]:
		for unit in session.offers_for(line):
			var button := Button.new()
			button.text = "%s  %d金" % [_unit_label(unit), CampSession.RECRUIT_COST]
			button.custom_minimum_size = Vector2(0, 44)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.focus_mode = Control.FOCUS_ALL
			button.disabled = session.gold < CampSession.RECRUIT_COST or not session.deck.can_add()
			button.add_theme_font_size_override("font_size", 16)
			button.add_theme_color_override("font_color", COLOR_TEXT)
			button.add_theme_color_override("font_disabled_color", Color(0.90, 0.86, 0.78, 1.0))
			var fill := COLOR_MELEE if line == CampSession.Line.MELEE else COLOR_RANGED
			var border := Color(0.90, 0.82, 0.62, 1.0)
			_paint_button(button, fill, border)
			button.pressed.connect(_on_recruit_pressed.bind(unit))
			_recruit_box.add_child(button)


func _on_recruit_pressed(unit: UnitData) -> void:
	var err := session.recruit(unit)
	if not err.is_empty():
		session.last_report = err
	refresh_view()


func _on_seat_pressed(seat_index: int) -> void:
	if session.ended:
		return
	var occupant := _entry_at_seat(seat_index)
	if _try_drop_on_seat(seat_index, occupant):
		_selected_entry_id = -1
		refresh_view()
		return
	_selected_entry_id = occupant.entry_id if occupant != null else -1
	refresh_view()


func _on_bench_pressed(bench_slot: int) -> void:
	if session.ended:
		return
	var occupant := session.deck.get_entry_at_bench_slot(bench_slot)
	if _try_drop_on_bench(bench_slot, occupant):
		_selected_entry_id = -1
		refresh_view()
		return
	_selected_entry_id = occupant.entry_id if occupant != null else -1
	refresh_view()


func _try_drop_on_seat(seat_index: int, occupant: DeckEntry) -> bool:
	if _selected_entry_id < 0:
		return false
	var selected := session.deck.get_entry(_selected_entry_id)
	if selected == null or (occupant != null and occupant.entry_id == selected.entry_id):
		return false
	if selected.seat_index < 0 and occupant != null:
		if session.swap_bench_with_seat(selected.entry_id, seat_index):
			return true
		session.last_report = "不能对调"
		return true
	if occupant != null:
		return false
	if session.move_to_seat(selected.entry_id, seat_index):
		return true
	session.last_report = "不能放到这个座位"
	return true


func _try_drop_on_bench(bench_slot: int, occupant: DeckEntry) -> bool:
	if _selected_entry_id < 0:
		return false
	var selected := session.deck.get_entry(_selected_entry_id)
	if selected == null or (occupant != null and occupant.entry_id == selected.entry_id):
		return false
	if selected.seat_index >= 0 and occupant != null:
		if session.swap_bench_with_seat(occupant.entry_id, selected.seat_index):
			return true
		session.last_report = "不能对调"
		return true
	if occupant != null:
		return false
	if selected.seat_index < 0:
		return false
	if session.move_to_bench(selected.entry_id, bench_slot):
		return true
	session.last_report = "备战已满"
	return true


func _on_fight_pressed() -> void:
	if session == null or _in_battle or not session.can_fight():
		if session != null:
			session.last_report = "现在不能开战"
			refresh_view()
		return
	if _level == null:
		session.last_report = "关卡资源缺失"
		refresh_view()
		return
	_in_battle = true
	_ensure_battle()
	_show_battle()
	if not _battle.is_node_ready():
		await _battle.ready
	_begin_fight()


func _on_choice_upgrade() -> void:
	var err := session.choose_upgrade_melee()
	if not err.is_empty():
		session.last_report = err
	refresh_view()


func _on_choice_build() -> void:
	var err := session.choose_build_ranged()
	if not err.is_empty():
		session.last_report = err
	refresh_view()


func _on_restart_pressed() -> void:
	session = CampSession.create()
	_selected_entry_id = -1
	_in_battle = false
	refresh_view()


func _on_back_pressed() -> void:
	if _in_battle:
		return
	# class_name 脚本编译早于 Autoload 注册，不能直接写 SceneTransition。
	var transition = get_node_or_null("/root/SceneTransition")
	if transition == null or transition.is_busy():
		return
	await transition.change_scene_to_file(MAIN_MENU_PATH)


func _on_encounter_completed(won: bool) -> void:
	_in_battle = false
	session.apply_combat_result(won)
	_show_camp()
	refresh_view()


func _ensure_battle() -> void:
	if _battle != null and is_instance_valid(_battle):
		return
	_battle = BATTLE_SCENE.instantiate() as RealtimeBattleController
	_battle.name = "CampBattle"
	_battle.half_exit_seconds = 0.0
	_battle.set_camp_spectator_mode(true)
	_battle.encounter_completed.connect(_on_encounter_completed)
	_battle_host.add_child(_battle)


func _begin_fight() -> void:
	_battle.set_camp_spectator_mode(true)
	_battle.half_exit_seconds = 0.0
	_economy.gold = 0
	_battle.setup(session.deck, _economy, _level)
	var encounter := session.pending_encounter()
	_battle.start_encounter(
		encounter,
		0,
		session.pending_floor_index(),
		session.pending_node_type(),
	)


func _show_battle() -> void:
	_camp_root.visible = false
	_choice_overlay.visible = false
	_end_overlay.visible = false
	_battle_host.visible = true


func _show_camp() -> void:
	_battle_host.visible = false
	_camp_root.visible = true


func _entry_at_seat(seat_index: int) -> DeckEntry:
	for entry in session.deck.get_entries():
		if entry.seat_index == seat_index:
			return entry
	return null


func _entry_label(entry: DeckEntry) -> String:
	if entry == null or entry.unit == null:
		return "?"
	return _unit_label(entry.unit)


func _unit_label(unit: UnitData) -> String:
	if unit == null:
		return "?"
	if not unit.display_name.is_empty():
		return unit.display_name
	return unit.id


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = COLOR_BG
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	_battle_host = Control.new()
	_battle_host.name = "BattleHost"
	_battle_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_battle_host.visible = false
	add_child(_battle_host)

	_camp_root = MarginContainer.new()
	_camp_root.name = "CampRoot"
	_camp_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_camp_root.add_theme_constant_override("margin_left", 12)
	_camp_root.add_theme_constant_override("margin_top", 12)
	_camp_root.add_theme_constant_override("margin_right", 12)
	_camp_root.add_theme_constant_override("margin_bottom", 12)
	add_child(_camp_root)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_camp_root.add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)

	var title := _label("营地", 22, COLOR_TEXT)
	column.add_child(title)
	_gold_label = _label("", 20, COLOR_TEXT)
	column.add_child(_gold_label)
	_status_label = _label("", 15, COLOR_MUTED)
	column.add_child(_status_label)

	var buildings := HBoxContainer.new()
	buildings.add_theme_constant_override("separation", 8)
	column.add_child(buildings)
	_melee_panel = _building_panel()
	_ranged_panel = _building_panel()
	_melee_label = _melee_panel.get_child(0) as Label
	_ranged_label = _ranged_panel.get_child(0) as Label
	buildings.add_child(_melee_panel)
	buildings.add_child(_ranged_panel)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)
	_fight_button = _action_button("开战")
	_fight_button.pressed.connect(_on_fight_pressed)
	actions.add_child(_fight_button)
	var back := _action_button("返回")
	back.pressed.connect(_on_back_pressed)
	actions.add_child(back)

	column.add_child(_label("上场座位 2×5。点角色，再点空位或另一侧对调。", 14, COLOR_MUTED))
	_seat_grid = GridContainer.new()
	_seat_grid.columns = CampSession.SEAT_COLS
	_seat_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seat_grid.add_theme_constant_override("h_separation", 4)
	_seat_grid.add_theme_constant_override("v_separation", 4)
	column.add_child(_seat_grid)

	column.add_child(_label("备战 5", 16, COLOR_TEXT))
	_bench_row = HBoxContainer.new()
	_bench_row.add_theme_constant_override("separation", 4)
	column.add_child(_bench_row)

	column.add_child(_label("从还站着的营征兵", 16, COLOR_TEXT))
	_recruit_box = GridContainer.new()
	_recruit_box.columns = 2
	_recruit_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recruit_box.add_theme_constant_override("h_separation", 6)
	_recruit_box.add_theme_constant_override("v_separation", 6)
	column.add_child(_recruit_box)

	_hint_label = _label("", 15, COLOR_TEXT)
	column.add_child(_hint_label)

	_choice_overlay = _overlay()
	var choice_card := _card(_choice_overlay)
	var choice_text := _label("胜利。二选一", 22, COLOR_TEXT)
	choice_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	choice_card.add_child(choice_text)
	choice_card.add_child(_label("升级近战营，或盖一座远程营。然后再征一两个人。", 16, COLOR_MUTED))
	var upgrade := _action_button("升级近战营")
	upgrade.pressed.connect(_on_choice_upgrade)
	choice_card.add_child(upgrade)
	var build := _action_button("盖远程营")
	build.pressed.connect(_on_choice_build)
	choice_card.add_child(build)
	add_child(_choice_overlay)

	_end_overlay = _overlay()
	var end_card := _card(_end_overlay)
	var end_title := _label("本局结束", 22, COLOR_TEXT)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_card.add_child(end_title)
	_end_label = _label("", 16, COLOR_TEXT)
	end_card.add_child(_end_label)
	var restart := _action_button("再来一局")
	restart.pressed.connect(_on_restart_pressed)
	end_card.add_child(restart)
	var end_back := _action_button("返回主菜单")
	end_back.pressed.connect(_on_back_pressed)
	end_card.add_child(end_back)
	add_child(_end_overlay)


func _building_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 78)
	var label := _label("", 16, COLOR_TEXT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return panel


func _overlay() -> Control:
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.06, 0.08, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.visible = false
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	return dim


func _card(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -210
	panel.offset_top = -150
	panel.offset_right = 210
	panel.offset_bottom = 160
	panel.add_theme_stylebox_override(
		"panel",
		_flat(Color(0.16, 0.18, 0.22, 0.98), Color(0.90, 0.78, 0.46, 1.0)),
	)
	parent.add_child(panel)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 10)
	panel.add_child(card)
	return card


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _action_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_disabled_color", Color(0.82, 0.80, 0.74, 1.0))
	_paint_button(button, Color(0.24, 0.36, 0.52, 1.0), Color(0.93, 0.80, 0.46, 1.0))
	return button


func _paint_button(button: Button, fill: Color, border: Color) -> void:
	var normal := _flat(fill, border)
	var disabled_fill := Color(fill.r * 0.55, fill.g * 0.55, fill.b * 0.55, 1.0)
	var disabled_border := Color(border.r * 0.6, border.g * 0.6, border.b * 0.6, 1.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)
	button.add_theme_stylebox_override("pressed", normal)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _flat(disabled_fill, disabled_border))


func _flat(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style
