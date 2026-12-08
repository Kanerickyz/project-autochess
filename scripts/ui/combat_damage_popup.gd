class_name CombatDamagePopup
extends RefCounted
## 战斗伤害弹出的唯一规格。
## 卡面 Label、屏幕层 Label、即时战场绘制共用：同一字体、同一缩放/上浮/淡出、锚在单位头顶正中并直线上浮。


const FONT := preload("res://resources/ui/combat_feedback_font.tres")
const FILL := Color(1.0, 1.0, 1.0, 1.0)
const OUTLINE := Color(0.50, 0.07, 0.06, 1.0)
const FONT_SIZE := 28
const FONT_SIZE_MIN := 16
const SCALE_START := 1.35
const SCALE_END := 0.82
const FADE_START := 0.15
const FLOAT_PX := 36.0
## 即时战场：锚在单位中心上方，再沿同一直线上浮（格为单位）。
const ANCHOR_UP_TILES := 0.35
const FLOAT_TILES := 0.55
const OUTLINE_PX := 2


static func format_text(amount: int) -> String:
	return "-%d" % amount


static func font_size_for(surface_scale: float) -> int:
	return maxi(FONT_SIZE_MIN, int(round(float(FONT_SIZE) * maxf(0.5, surface_scale))))


static func popup_size_for(font_size: int) -> Vector2:
	return Vector2(float(font_size) * 3.2, float(font_size) * 1.45)


static func scale_at(t: float) -> float:
	return lerpf(SCALE_START, SCALE_END, clampf(t, 0.0, 1.0))


static func alpha_at(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	if u <= FADE_START:
		return 1.0
	return clampf(1.0 - (u - FADE_START) / (1.0 - FADE_START), 0.0, 1.0)


static func anchor_offset(cell_px: float, t: float) -> Vector2:
	var up := cell_px * (ANCHOR_UP_TILES + FLOAT_TILES * clampf(t, 0.0, 1.0))
	return Vector2(0.0, -up)


static func configure_label(label: Label, amount: int, font_size: int) -> void:
	label.text = format_text(amount)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", FILL)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("outline_size", maxi(OUTLINE_PX, int(float(font_size) * 0.14)))
	label.modulate = Color.WHITE
	label.rotation = 0.0
	label.visible = true


static func play_on_label(
	label: Label,
	amount: int,
	anchor_center: Vector2,
	float_px: float,
	duration: float,
	font_size: int,
	free_when_done: bool = false,
) -> Tween:
	var popup_size := popup_size_for(font_size)
	configure_label(label, amount, font_size)
	label.size = popup_size
	label.pivot_offset = popup_size * 0.5
	label.position = anchor_center - label.pivot_offset
	label.scale = Vector2(SCALE_START, SCALE_START)
	var end_pos := label.position + Vector2(0.0, -float_px)
	var end_scale := Vector2(SCALE_END, SCALE_END)
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", end_pos, duration)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "scale", end_scale, duration)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(label, "modulate:a", 0.0, duration * (1.0 - FADE_START))\
		.set_delay(duration * FADE_START).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void:
		if not is_instance_valid(label):
			return
		if free_when_done:
			label.queue_free()
			return
		label.visible = false
		label.modulate = Color.WHITE
		label.scale = Vector2.ONE
		label.rotation = 0.0
	)
	return tween


static func draw_text(
	canvas: CanvasItem,
	center: Vector2,
	text: String,
	t: float,
	font_size: int,
	fill_color: Color = FILL,
	outline_color: Color = OUTLINE,
) -> void:
	if canvas == null or text.is_empty():
		return
	var alpha := alpha_at(t)
	if alpha <= 0.01:
		return
	var size := maxi(8, int(round(float(font_size) * scale_at(t))))
	var text_size := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var baseline := center + Vector2(
		-text_size.x * 0.5,
		FONT.get_ascent(size) * 0.5 - FONT.get_descent(size) * 0.25,
	)
	var outline := Color(outline_color.r, outline_color.g, outline_color.b, outline_color.a * alpha)
	var fill := Color(fill_color.r, fill_color.g, fill_color.b, fill_color.a * alpha)
	var radius := float(OUTLINE_PX)
	for ox in [-radius, 0.0, radius]:
		for oy in [-radius, 0.0, radius]:
			if is_zero_approx(ox) and is_zero_approx(oy):
				continue
			canvas.draw_string(
				FONT, baseline + Vector2(ox, oy), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline,
			)
	canvas.draw_string(FONT, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, fill)
