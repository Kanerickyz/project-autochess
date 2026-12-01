extends SceneTree

const KNIGHT := "res://resources/units/realtime/knight.tres"

var _failures: int = 0


func _initialize() -> void:
	_run()
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, label: String) -> void:
	if condition:
		print("  PASS %s" % label)
	else:
		_failures += 1
		push_error("CatalogFootprintLayoutTest: FAIL %s" % label)


func _run() -> void:
	var wide := UnitData.new()
	wide.footprint_w = 2
	wide.footprint_h = 1
	var knight := load(KNIGHT) as UnitData
	_expect(wide.footprint_w >= 2, "2-wide footprint")
	var units: Array = [wide, knight, knight]
	var layout := RealtimeArenaView.layout_catalog_cells_for_units(units, 5)
	_expect(layout.size() == 3, "layout keeps three entries")
	if layout.size() >= 1:
		var g: Dictionary = layout[0]
		_expect((g.get("cell") as Vector2i) == Vector2i(0, 0), "wide unit at col0")
		_expect(g.get("source_index") == 0, "wide source_index")
	if layout.size() >= 2:
		var k0: Dictionary = layout[1]
		_expect((k0.get("cell") as Vector2i) == Vector2i(2, 0), "knight0 skips col1 (wide span)")
	if layout.size() >= 3:
		var k1: Dictionary = layout[2]
		_expect((k1.get("cell") as Vector2i) == Vector2i(3, 0), "knight1 at col3")
	var tile := RealtimeArenaView.new().footprint_center_tile(Vector2i(0, 0), wide)
	_expect(is_equal_approx(tile.x, 1.0) and is_equal_approx(tile.y, 0.5), "draw center spans 2 cols")
	if _failures == 0:
		print("CatalogFootprintLayoutTest: all passed")