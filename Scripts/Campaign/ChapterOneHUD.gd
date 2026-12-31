extends Control
class_name ChapterOneHUD

signal return_requested

const PANEL_COLOR := Color("#100D24")
const BORDER_COLOR := Color("#4B3B7A")
const TEXT_COLOR := Color("#E9E5FF")
const MUTED_COLOR := Color("#AAA4C8")
const ICE_COLOR := Color("#55DDF2")
const PURPLE_COLOR := Color("#9A83FF")
const SCANLINE_COLOR := Color("#B8A8FF")
const ALARM_COLOR := Color("#FF304F")
const AMBER_COLOR := Color("#F2C16F")
const CENTERED_TEXT_MARGIN: float = 48.0
const NAVIGATION_EDGE_MARGIN: float = 34.0
const PANEL_MARGIN: float = 24.0
const PANEL_GAP: float = 10.0
const MISSION_PANEL_HEIGHT: float = 132.0
const RADIO_PANEL_HEIGHT: float = 128.0
const CRT_SCANLINE_SPACING: float = 4.0

var mission_number: int = 0
var mission_title: String = ""
var objective_text: String = ""
var objective_urgent: bool = false
var mission_progress: String = ""
var timer_seconds: int = -1
var objective_distance: float = -1.0
var navigation_target: Node2D
var navigation_urgent: bool = false
var radio_speaker: String = ""
var radio_subtitle: String = ""
var radio_signal_damaged: bool = false
var intro_title: String = ""
var intro_body: String = ""
var blackout_alpha: float = 0.0
var navigation_failed: bool = false
var _intro_visible: bool = false
var _final_screen: bool = false
var _status_text: String = ""
var _status_urgent: bool = false
var _status_alpha: float = 0.0
var _damage_flash: float = 0.0
var _pulse_time: float = 0.0
var _black_fade_tween: Tween
var _status_tween: Tween
var _return_button: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_return_button = Button.new()
	_return_button.name = "ReturnToMenu"
	_return_button.text = "RETURN TO MAIN MENU"
	_return_button.custom_minimum_size = Vector2(280.0, 48.0)
	_return_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_return_button.position = Vector2(-140.0, -88.0)
	_return_button.visible = false
	_return_button.focus_mode = Control.FOCUS_ALL
	_return_button.add_theme_font_size_override("font_size", 14)
	_return_button.add_theme_color_override("font_color", TEXT_COLOR)
	var normal := StyleBoxFlat.new()
	normal.bg_color = PANEL_COLOR
	normal.border_color = PURPLE_COLOR
	normal.set_border_width_all(1)
	normal.set_content_margin_all(12.0)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("#191536")
	hover.border_color = TEXT_COLOR
	hover.set_border_width_all(2)
	hover.set_content_margin_all(12.0)
	_return_button.add_theme_stylebox_override("normal", normal)
	_return_button.add_theme_stylebox_override("hover", hover)
	_return_button.add_theme_stylebox_override("focus", hover)
	_return_button.pressed.connect(func() -> void: return_requested.emit())
	add_child(_return_button)


func _process(delta: float) -> void:
	_pulse_time = fmod(_pulse_time + delta, TAU)
	if (
		_intro_visible
		or _final_screen
		or _status_alpha > 0.0
		or _damage_flash > 0.0
		or radio_speaker != ""
		or is_instance_valid(navigation_target)
	):
		queue_redraw()


func set_mission(number: int, title: String, objective: String, urgent: bool = false) -> void:
	mission_number = number
	mission_title = title
	objective_text = objective
	objective_urgent = urgent
	timer_seconds = -1
	objective_distance = -1.0
	mission_progress = ""
	queue_redraw()


func set_objective_text(text: String) -> void:
	objective_text = text
	queue_redraw()


func set_progress_text(text: String) -> void:
	mission_progress = text
	queue_redraw()


func set_timer(seconds: int) -> void:
	timer_seconds = seconds
	queue_redraw()


func set_objective_distance(distance: float) -> void:
	objective_distance = distance
	queue_redraw()


func set_navigation_target(target: Node2D, urgent: bool = false) -> void:
	navigation_target = target
	navigation_urgent = urgent
	queue_redraw()


func clear_navigation_target() -> void:
	navigation_target = null
	navigation_urgent = false
	queue_redraw()


func show_radio(speaker_id: String, subtitle: String, damaged_signal: bool = false) -> void:
	radio_speaker = speaker_id
	radio_subtitle = subtitle
	radio_signal_damaged = damaged_signal
	queue_redraw()


func clear_radio() -> void:
	radio_speaker = ""
	radio_subtitle = ""
	radio_signal_damaged = false
	queue_redraw()


func show_intro_page(title: String, body: String) -> void:
	_intro_visible = true
	intro_title = title
	intro_body = body
	queue_redraw()


func clear_intro() -> void:
	_intro_visible = false
	intro_title = ""
	intro_body = ""
	queue_redraw()


func show_status(message: String, urgent: bool = false, duration: float = 2.5) -> void:
	_status_text = message
	_status_urgent = urgent
	_status_alpha = 1.0
	if is_instance_valid(_status_tween):
		_status_tween.kill()
	_status_tween = create_tween()
	_status_tween.tween_interval(maxf(duration - 0.35, 0.0))
	_status_tween.tween_property(self, "_status_alpha", 0.0, 0.35)
	queue_redraw()


func show_damage_flash() -> void:
	_damage_flash = 1.0
	var flash: Tween = create_tween()
	flash.tween_property(self, "_damage_flash", 0.0, 0.45)
	queue_redraw()


func set_navigation_failed(failed: bool) -> void:
	navigation_failed = failed
	queue_redraw()


func fade_black_to(alpha: float, duration: float) -> void:
	if is_instance_valid(_black_fade_tween):
		_black_fade_tween.kill()
	_black_fade_tween = create_tween()
	_black_fade_tween.tween_property(self, "blackout_alpha", clampf(alpha, 0.0, 1.0), maxf(duration, 0.0))
	await _black_fade_tween.finished


func show_end_of_chapter() -> void:
	_final_screen = true
	_intro_visible = false
	blackout_alpha = 1.0
	_return_button.visible = true
	_return_button.grab_focus()
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var viewport_size: Vector2 = size

	if mission_number > 0 and not _final_screen:
		_draw_mission_panel(font, viewport_size)
		if not _intro_visible and blackout_alpha < 0.98:
			_draw_navigation_arrow(viewport_size)
	if timer_seconds >= 0 and not _final_screen:
		_draw_timer(font, viewport_size)
	if radio_speaker != "" and not _final_screen:
		_draw_radio_panel(font, viewport_size)
	if _status_alpha > 0.0 and not _final_screen:
		_draw_status(font, viewport_size)
	if navigation_failed and not _final_screen:
		_draw_navigation_failure(font, viewport_size)
	if _damage_flash > 0.0 and not _final_screen:
		draw_rect(Rect2(Vector2.ZERO, viewport_size), Color(ALARM_COLOR, 0.12 * _damage_flash))
	if blackout_alpha > 0.0:
		draw_rect(Rect2(Vector2.ZERO, viewport_size), Color.BLACK * blackout_alpha)
	if _intro_visible:
		_draw_intro(font, viewport_size)
	if _final_screen:
		_draw_ending(font, viewport_size)


func _draw_navigation_arrow(viewport_size: Vector2) -> void:
	if not is_instance_valid(navigation_target):
		return
	var viewport: Viewport = get_viewport()
	if not is_instance_valid(viewport):
		return

	var target_screen_position: Vector2 = (
		get_global_transform_with_canvas().affine_inverse()
		* (viewport.get_canvas_transform() * navigation_target.global_position)
	)
	var geometry: Dictionary = _get_navigation_arrow_geometry(
		target_screen_position,
		viewport_size
	)
	if not bool(geometry.get("visible", false)):
		return

	var arrow_position: Vector2 = geometry["position"]
	var direction: Vector2 = geometry["direction"]
	var color: Color = ALARM_COLOR if navigation_urgent else ICE_COLOR
	var tip: Vector2 = arrow_position + direction * 13.0
	var tail: Vector2 = arrow_position - direction * 9.0
	var wing: Vector2 = direction.orthogonal() * 8.0
	draw_colored_polygon(
		PackedVector2Array([tip, tail + wing, tail - wing]),
		color
	)
	draw_arc(
		arrow_position,
		18.0,
		0.0,
		TAU,
		24,
		Color(color, 0.42 + 0.18 * absf(sin(_pulse_time * 2.5))),
		1.5
	)


func _get_navigation_arrow_geometry(
	target_position: Vector2,
	viewport_size: Vector2
) -> Dictionary:
	var center: Vector2 = viewport_size * 0.5
	var direction: Vector2 = target_position - center
	if direction.length_squared() <= 0.001:
		return {"visible": false}

	var safe_half_size: Vector2 = Vector2(
		maxf(center.x - NAVIGATION_EDGE_MARGIN, 0.0),
		maxf(center.y - NAVIGATION_EDGE_MARGIN, 0.0)
	)
	if safe_half_size.x <= 0.0 or safe_half_size.y <= 0.0:
		return {"visible": false}

	var safe_rect := Rect2(
		Vector2(NAVIGATION_EDGE_MARGIN, NAVIGATION_EDGE_MARGIN),
		viewport_size - Vector2.ONE * NAVIGATION_EDGE_MARGIN * 2.0
	)
	if safe_rect.has_point(target_position):
		return {"visible": false}

	var x_scale: float = (
		safe_half_size.x / absf(direction.x)
		if absf(direction.x) > 0.001
		else INF
	)
	var y_scale: float = (
		safe_half_size.y / absf(direction.y)
		if absf(direction.y) > 0.001
		else INF
	)
	var edge_position: Vector2 = center + direction * minf(x_scale, y_scale)
	return {
		"visible": true,
		"position": edge_position,
		"direction": direction.normalized()
	}


func _draw_mission_panel(font: Font, viewport_size: Vector2) -> void:
	var panel_rect := _get_mission_panel_rect(viewport_size)
	var panel_width: float = panel_rect.size.x
	draw_rect(panel_rect, Color(PANEL_COLOR, 0.93))
	draw_rect(panel_rect, Color(BORDER_COLOR, 0.9), false, 1.0)
	draw_rect(Rect2(panel_rect.position, Vector2(3.0, panel_rect.size.y)), PURPLE_COLOR)

	var title_color: Color = ALARM_COLOR if objective_urgent else PURPLE_COLOR
	draw_string(font, panel_rect.position + Vector2(18.0, 24.0), "CHAPTER ONE  /  MISSION %02d" % mission_number, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, title_color)
	draw_string(font, panel_rect.position + Vector2(18.0, 51.0), mission_title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, panel_width - 32.0, 19, TEXT_COLOR)
	draw_line(panel_rect.position + Vector2(18.0, 63.0), panel_rect.position + Vector2(panel_width - 14.0, 63.0), BORDER_COLOR, 1.0)
	var objective_lines: PackedStringArray = _wrap_text(objective_text, 47)
	for line_index: int in range(mini(objective_lines.size(), 2)):
		draw_string(font, panel_rect.position + Vector2(18.0, 87.0 + line_index * 20.0), objective_lines[line_index], HORIZONTAL_ALIGNMENT_LEFT, panel_width - 36.0, 15, AMBER_COLOR if objective_urgent else MUTED_COLOR)
	if not mission_progress.is_empty():
		draw_string(font, panel_rect.position + Vector2(panel_width - 90.0, 116.0), mission_progress, HORIZONTAL_ALIGNMENT_RIGHT, 72.0, 14, title_color)
	if objective_distance >= 0.0 and is_finite(objective_distance):
		var distance_label: String = "DISTANCE  %d" % roundi(objective_distance)
		draw_string(font, panel_rect.position + Vector2(18.0, 116.0), distance_label, HORIZONTAL_ALIGNMENT_LEFT, panel_width - 120.0, 12, MUTED_COLOR)
	_draw_panel_crt(panel_rect)


func _get_mission_panel_rect(viewport_size: Vector2) -> Rect2:
	var panel_width: float = minf(
		420.0,
		maxf(viewport_size.x - PANEL_MARGIN * 2.0, 220.0)
	)
	return Rect2(
		Vector2(viewport_size.x - panel_width - PANEL_MARGIN, PANEL_MARGIN),
		Vector2(panel_width, MISSION_PANEL_HEIGHT)
	)


func _get_radio_panel_rect(viewport_size: Vector2) -> Rect2:
	var panel_width: float = minf(
		420.0,
		maxf(viewport_size.x - PANEL_MARGIN * 2.0, 220.0)
	)
	var top: float = PANEL_MARGIN
	if mission_number > 0 and not _final_screen:
		var mission_rect := _get_mission_panel_rect(viewport_size)
		top = mission_rect.end.y + PANEL_GAP
	return Rect2(
		Vector2(viewport_size.x - panel_width - PANEL_MARGIN, top),
		Vector2(panel_width, RADIO_PANEL_HEIGHT)
	)


func _draw_panel_crt(panel_rect: Rect2) -> void:
	var y: float = panel_rect.position.y + 2.0
	while y < panel_rect.end.y:
		draw_line(
			Vector2(panel_rect.position.x + 1.0, y),
			Vector2(panel_rect.end.x - 1.0, y),
			Color(SCANLINE_COLOR, 0.045),
			1.0
		)
		y += CRT_SCANLINE_SPACING


func _draw_timer(font: Font, viewport_size: Vector2) -> void:
	var timer_color: Color = ALARM_COLOR if timer_seconds <= 20 else AMBER_COLOR
	var timer_text: String = "%02d:%02d" % [floori(float(timer_seconds) / 60.0), timer_seconds % 60]
	var rect := Rect2(Vector2(PANEL_MARGIN, PANEL_MARGIN), Vector2(142.0, 54.0))
	draw_rect(rect, Color(PANEL_COLOR, 0.9))
	draw_rect(rect, Color(timer_color, 0.8), false, 1.0)
	draw_string(font, rect.position + Vector2(12.0, 34.0), timer_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 24.0, 26, timer_color)


func _draw_radio_panel(font: Font, viewport_size: Vector2) -> void:
	var panel_rect := _get_radio_panel_rect(viewport_size)
	var panel_width: float = panel_rect.size.x
	draw_rect(panel_rect, Color(PANEL_COLOR, 0.95))
	draw_rect(panel_rect, Color(BORDER_COLOR, 0.95), false, 1.0)
	draw_rect(Rect2(panel_rect.position, Vector2(3.0, panel_rect.size.y)), PURPLE_COLOR)
	var indicator_color: Color = AMBER_COLOR if radio_signal_damaged else PURPLE_COLOR
	var blink: float = 0.45 + 0.55 * absf(sin(_pulse_time * 5.5))
	draw_circle(panel_rect.position + Vector2(20.0, 22.0), 4.0, Color(indicator_color, blink))
	draw_string(font, panel_rect.position + Vector2(34.0, 26.0), radio_speaker.replace("_", " ").to_upper(), HORIZONTAL_ALIGNMENT_LEFT, panel_width - 50.0, 12, indicator_color)
	var subtitle_lines: PackedStringArray = _wrap_text(radio_subtitle, maxi(25, floori((panel_width - 34.0) / 9.0)))
	for line_index: int in range(mini(subtitle_lines.size(), 3)):
		draw_string(font, panel_rect.position + Vector2(18.0, 58.0 + line_index * 20.0), subtitle_lines[line_index], HORIZONTAL_ALIGNMENT_LEFT, panel_width - 36.0, 15, TEXT_COLOR)
	_draw_panel_crt(panel_rect)


func _draw_status(font: Font, viewport_size: Vector2) -> void:
	var tint: Color = ALARM_COLOR if _status_urgent else PURPLE_COLOR
	var rect := Rect2(Vector2((viewport_size.x - 520.0) * 0.5, viewport_size.y * 0.76), Vector2(520.0, 46.0))
	draw_rect(rect, Color(PANEL_COLOR, 0.88 * _status_alpha))
	draw_rect(rect, Color(tint, 0.75 * _status_alpha), false, 1.0)
	draw_string(font, rect.position + Vector2(12.0, 29.0), _status_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 24.0, 16, Color(TEXT_COLOR, _status_alpha))


func _draw_navigation_failure(font: Font, viewport_size: Vector2) -> void:
	var alpha: float = 0.65 + 0.35 * absf(sin(_pulse_time * 7.0))
	var position := Vector2(viewport_size.x - 350.0, 105.0)
	draw_string(font, position, "NAVIGATION SIGNAL LOST", HORIZONTAL_ALIGNMENT_RIGHT, 320.0, 13, Color(ALARM_COLOR, alpha))


func _draw_intro(font: Font, viewport_size: Vector2) -> void:
	var text_area: Rect2 = _get_centered_text_area(viewport_size)
	var title_baseline: float = viewport_size.y * 0.2
	draw_string(
		font,
		Vector2(text_area.position.x, title_baseline),
		intro_title,
		HORIZONTAL_ALIGNMENT_CENTER,
		text_area.size.x,
		30,
		TEXT_COLOR
	)
	var lines: PackedStringArray = _wrap_text_to_width(font, intro_body, text_area.size.x, 16)
	for line_index: int in range(lines.size()):
		draw_string(
			font,
			Vector2(text_area.position.x, title_baseline + 34.0 + line_index * 23.0),
			lines[line_index],
			HORIZONTAL_ALIGNMENT_CENTER,
			text_area.size.x,
			16,
			MUTED_COLOR
		)


func _draw_ending(font: Font, viewport_size: Vector2) -> void:
	var text_area: Rect2 = _get_centered_text_area(viewport_size)
	var text_position_x: float = text_area.position.x
	var center_x: float = text_area.get_center().x
	draw_string(
		font,
		Vector2(text_position_x, viewport_size.y * 0.39),
		"CHAPTER ONE",
		HORIZONTAL_ALIGNMENT_CENTER,
		text_area.size.x,
		18,
		ICE_COLOR
	)
	draw_string(
		font,
		Vector2(text_position_x, viewport_size.y * 0.47),
		"A BATTLE WITHOUT RETURN",
		HORIZONTAL_ALIGNMENT_CENTER,
		text_area.size.x,
		34,
		TEXT_COLOR
	)
	draw_line(Vector2(center_x - 180.0, viewport_size.y * 0.51), Vector2(center_x + 180.0, viewport_size.y * 0.51), BORDER_COLOR, 1.0)
	draw_string(
		font,
		Vector2(text_position_x, viewport_size.y * 0.57),
		"END OF CHAPTER ONE",
		HORIZONTAL_ALIGNMENT_CENTER,
		text_area.size.x,
		16,
		MUTED_COLOR
	)


func _get_centered_text_area(viewport_size: Vector2) -> Rect2:
	var margin: float = minf(CENTERED_TEXT_MARGIN, viewport_size.x * 0.05)
	var width: float = maxf(viewport_size.x - margin * 2.0, 1.0)
	return Rect2(Vector2(margin, 0.0), Vector2(width, viewport_size.y))


func _wrap_text_to_width(
	font: Font,
	text: String,
	maximum_width: float,
	font_size: int
) -> PackedStringArray:
	var result := PackedStringArray()
	var current_line: String = ""
	var available_width: float = maxf(maximum_width, 1.0)
	for word: String in text.split(" ", false):
		var candidate: String = word if current_line.is_empty() else current_line + " " + word
		var candidate_width: float = font.get_string_size(
			candidate,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			font_size
		).x
		if candidate_width > available_width and not current_line.is_empty():
			result.append(current_line)
			current_line = word
		else:
			current_line = candidate
	if not current_line.is_empty():
		result.append(current_line)
	return result


func _wrap_text(text: String, maximum_characters: int) -> PackedStringArray:
	var result := PackedStringArray()
	var current_line: String = ""
	for word: String in text.split(" ", false):
		var candidate: String = word if current_line.is_empty() else current_line + " " + word
		if candidate.length() > maximum_characters and not current_line.is_empty():
			result.append(current_line)
			current_line = word
		else:
			current_line = candidate
	if not current_line.is_empty():
		result.append(current_line)
	return result
