class_name UnitInfoAttachmentsTest
extends RefCounted


static func run_all() -> bool:
	var passed := true
	passed = _check("entry_has_no_equipment_attachments", _test_entry_has_no_equipment_attachments()) and passed
	passed = _check("bold_skill_trigger_bbcode", _test_bold_skill_trigger_bbcode()) and passed
	return passed


static func _check(label: String, ok: bool) -> bool:
	if not ok:
		push_error("UnitInfoAttachmentsTest: %s failed" % label)
	return ok


static func _test_entry_has_no_equipment_attachments() -> bool:
	var entry := DeckEntry.new()
	var unit := UnitData.new()
	unit.id = "test_unit"
	entry.unit = unit
	var skills := UnitInfoText.get_skills_block_from_entry(entry, false)
	if skills.contains("【装备】") or skills.contains("转职"):
		return false
	return UnitInfoText.collect_info_attachments_from_entry(entry, false).is_empty()


static func _test_bold_skill_trigger_bbcode() -> bool:
	var out := UnitInfoText.bold_skill_trigger_bbcode("击杀时 对全场 造成 2 点伤害")
	if out != "[b]击杀时[/b] 对全场 造成 2 点伤害":
		return false
	var multi := UnitInfoText.bold_skill_trigger_bbcode(
		"攻击击杀时 对随机敌人造成 1 点伤害；死亡时 对全场造成 2 点伤害"
	)
	return multi.begins_with("[b]攻击击杀时[/b]") and multi.contains("；[b]死亡时[/b]")
