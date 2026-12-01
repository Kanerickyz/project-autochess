class_name DeckEntry
extends RefCounted

var entry_id: int = -1
var unit: UnitData
var attached_buffs: Array[BuffCardData] = []
var attached_abilities: Array[AbilityData] = []
var rule_flags: Dictionary = {}
var level: int = 1
var experience: int = 0
var bonus_attack: int = 0
var bonus_max_hp: int = 0
## 友方持久占位：座位下标（0 .. seat_grid-1）；-1 表示未入座。
var seat_index: int = -1
## 备战区格位（0 .. DeckState.BENCH_CAPACITY-1）；仅 seat_index < 0 时有效；-1 表示未分配。
var bench_slot_index: int = -1
## 落座时间序：越大越晚；0 表示从未成功落座。开战生成序 / 三合一最早座用。
var seat_assign_seq: int = 0
## 附魔熔印者等 runtime 主技能；优先于 unit.ability。
var runtime_main_ability: AbilityData = null
## Run 持久附魔：下场开战施加的战斗状态 id（空 = 无）。
var enchant_combat_status_id: StringName = &""
## 开战施加层数。
var enchant_status_stacks: int = 0


func get_unit_id() -> String:
	if unit == null:
		return ""
	return unit.id


func get_display_name() -> String:
	if is_fused_enchant():
		return FusedEnchantIds.DISPLAY_NAME
	if unit != null and not unit.display_name.is_empty():
		return unit.display_name
	if unit != null:
		return unit.id
	return "未知"


func is_fused_enchant() -> bool:
	return FusedEnchantIds.is_fused_unit_id(get_unit_id())


func get_main_ability() -> AbilityData:
	if runtime_main_ability != null:
		return runtime_main_ability
	if unit != null:
		return unit.ability
	return null


## 0 = 无星展示（熔印者）；否则 1～3。
func get_star_display_level() -> int:
	if is_fused_enchant():
		return 0
	return clampi(level, 1, 3)


## 【已停用】号令费用；保留兼容旧调用。
func get_command_cost() -> int:
	if unit == null:
		return 1
	return unit.get_command_cost()


func get_roster_population() -> int:
	if unit == null:
		return 1
	return unit.get_roster_population()


func get_buff_summary() -> String:
	if attached_buffs.is_empty():
		return ""
	var names: PackedStringArray = []
	for buff in attached_buffs:
		if buff != null and not buff.display_name.is_empty():
			names.append(buff.display_name)
		elif buff != null:
			names.append(buff.id)
	return ", ".join(names)


func get_enchant_combat_status_id() -> StringName:
	return enchant_combat_status_id


func get_enchant_status_stacks() -> int:
	return maxi(0, enchant_status_stacks)


func set_enchant_trait(status_id: StringName, stacks: int) -> void:
	if not EnchantTraitCatalog.is_allowed(status_id):
		enchant_combat_status_id = &""
		enchant_status_stacks = 0
		return
	enchant_combat_status_id = status_id
	enchant_status_stacks = maxi(1, stacks)


func clear_enchant_trait() -> void:
	enchant_combat_status_id = &""
	enchant_status_stacks = 0


func has_enchant_trait() -> bool:
	return enchant_combat_status_id != StringName() and enchant_status_stacks > 0
