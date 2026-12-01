extends RefCounted

const DESIGN_SIZE := Vector2(5001, 2753)
const BACKGROUND := Color("1f1f1f")
const PANEL := Color("151515")
const BORDER := Color("d1d1d1")
const TEXT := Color("f2f2f2")
const MUTED := Color("d1d1d1")
const LIME := Color("e0ff00")
const ORANGE := Color("ff5a0a")
const VIOLET := Color("826cff")

const JOST := preload("res://assets/figma/Jost.ttf")
const JOST_ITALIC := preload("res://assets/figma/Jost-Italic.ttf")
const PREVIEW := preload("res://assets/figma/game-preview.png")

static func font(weight := 400, italic := false) -> FontVariation:
	var variant := FontVariation.new()
	variant.base_font = JOST_ITALIC if italic else JOST
	variant.variation_opentype = {0x77676874: weight}
	return variant

static func label(text: String, size: int, color := TEXT, weight := 400, italic := false) -> Label:
	var result := UIFactory.label(text, size, color)
	result.add_theme_font_override("font", font(weight, italic))
	result.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	return result

static func style(fill: Color, radius: int, border := false, padding_x := 14, padding_y := 5) -> StyleBoxFlat:
	var result := UIFactory.style(fill, radius, BORDER, 1 if border else 0)
	result.content_margin_left = padding_x
	result.content_margin_right = padding_x
	result.content_margin_top = padding_y
	result.content_margin_bottom = padding_y
	return result

static func button(text: String, height: int, size: int, fill := PANEL, outline := true, radius := 8, weight := 500) -> Button:
	var result := UIFactory.button(text, height)
	result.add_theme_font_override("font", font(weight))
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", TEXT)
	result.add_theme_color_override("font_hover_color", Color.WHITE)
	result.add_theme_color_override("font_pressed_color", Color.WHITE)
	result.add_theme_stylebox_override("normal", style(fill, radius, outline))
	result.add_theme_stylebox_override("hover", style(fill.lightened(0.13), radius, outline))
	result.add_theme_stylebox_override("pressed", style(fill.darkened(0.16), radius, outline))
	var focus := style(Color.TRANSPARENT, radius, true)
	focus.border_color = LIME
	result.add_theme_stylebox_override("focus", focus)
	return result

static func art(parent: Control, texture: Texture2D, slot: Rect2, turn := 0.0, flip_y := false) -> TextureRect:
	var result := TextureRect.new()
	result.texture = texture
	result.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result.stretch_mode = TextureRect.STRETCH_SCALE
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.rotation = turn
	result.flip_v = flip_y
	parent.add_child(result)
	var fit := func():
		var scale_factor := parent.size.x / DESIGN_SIZE.x
		var scaled := slot.size * scale_factor
		result.size = Vector2(scaled.y, scaled.x) if absf(sin(turn)) > 0.9 else scaled
		result.pivot_offset = result.size * 0.5
		result.position = (slot.get_center() * scale_factor) - result.pivot_offset + Vector2(0, (parent.size.y - DESIGN_SIZE.y * scale_factor) * 0.5)
	parent.resized.connect(fit)
	fit.call()
	return result

static func backdrop(parent: Control, color := BACKGROUND) -> Control:
	var result := ColorRect.new()
	result.color = color
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.clip_contents = true
	UIFactory.full_rect(result)
	parent.add_child(result)
	return result

static func gameplay_scrim(parent: Control, visible_world: bool) -> void:
	if not visible_world:
		var preview := TextureRect.new()
		preview.texture = PREVIEW
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIFactory.full_rect(preview)
		parent.add_child(preview)
	backdrop(parent, Color(0, 0, 0, 0.5))

static func dialog(parent: Control, width: int, height: int) -> VBoxContainer:
	var center := CenterContainer.new()
	UIFactory.full_rect(center)
	parent.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style(PANEL, 11, true, 0, 0))
	center.add_child(panel)
	var resize := func(): panel.custom_minimum_size = Vector2(minf(width, maxf(260.0, parent.size.x - 32.0)), height)
	parent.resized.connect(resize)
	resize.call()
	var margin := UIFactory.make_margin(24, 24, 24, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	return box
