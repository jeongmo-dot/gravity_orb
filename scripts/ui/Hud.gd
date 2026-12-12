class_name Hud
extends Control

const MAX_PREVIEW_COUNT: int = 6
const PREVIEW_WELL_PADDING_X: float = 12.0
const PREVIEW_GAP: float = 16.0
const DANGER_REFRESH_INTERVAL: float = 0.25
const SCORE_ROLL_DURATION: float = 0.30
const BADGE_PUNCH_DURATION: float = 0.15
const BEST_FLASH_DURATION: float = 0.42
const POPUP_MERGE_DISTANCE: float = 40.0
const GOLD_COLOR: Color = Color("#FFC233")
const B_TEXT_COLOR: Color = Color("#5B2A3C")
const B_LABEL_COLOR: Color = Color("#A8405F")
const B_CALLOUT_COLOR: Color = Color("#FF5D8F")
const B_DEPTH_COLOR: Color = Color("#D9718F")
const B_GOLD_OUTLINE_COLOR: Color = Color("#A86200")
const B_GOLD_SHADOW_COLOR: Color = Color("#7A4500")
const B_DANGER_COLOR: Color = Color("#FF5A6E")
const CALLOUT_TOTAL_DURATION: float = 0.80
const CALLOUT_COSMIC_DURATION: float = 1.00
const PLANET_UNLOCK_CALLOUT_DURATION: float = 1.20
const PREVIEW_UNLOCK_FLASH_DURATION: float = 0.60
const PLANET_UNLOCK_ORB_LEVEL: int = 2
const CALLOUT_RISE_DISTANCE: float = 8.0
const CALLOUT_SIDE_MARGIN: float = 40.0
const CALLOUT_GAP_PADDING: float = 12.0
const CALLOUT_FONT_MAX: int = 64
const CALLOUT_FONT_MIN: int = 28
const CALLOUT_OUTLINE_RATIO: float = 0.05
const CALLOUT_SHADOW_RATIO: float = 0.13
const POPUP_ORB_GAP: float = 12.0
const JELLY_FACE_RADIUS_RATIO: float = 0.45
const TURN_CALLOUT_STEPS: Array[int] = [3, 5, 8, 12]
const CALLOUT_WORDS: Array[String] = [
	"NICE!", "GREAT!", "AMAZING!", "INCREDIBLE!", "UNSTOPPABLE!"
]
const CALLOUT_COLORS: Array[Color] = [
	Color("#FF7AA2"),
	Color("#FF5D8F"),
	Color("#F2557F"),
	Color("#FFC233"),
	Color("#FFC233"),
]
const PLANET_NAMES: Dictionary = {
	OrbTypes.OrbColor.PURPLE: "해왕성",
	OrbTypes.OrbColor.CYAN: "수성",
}
const JELLY_NAMES: Dictionary = {
	OrbTypes.OrbColor.RED: "분홍",
	OrbTypes.OrbColor.BLUE: "파랑",
	OrbTypes.OrbColor.GREEN: "초록",
	OrbTypes.OrbColor.YELLOW: "노랑",
	OrbTypes.OrbColor.PURPLE: "보라",
	OrbTypes.OrbColor.CYAN: "주황",
}
const JELLY_TAP_EFFECT_NAMES: Dictionary = {
	GameConfig.JellyTapEffect.PUSH: "청소",
	GameConfig.JellyTapEffect.NONE: "청소",
	GameConfig.JellyTapEffect.BOMB: "폭탄",
	GameConfig.JellyTapEffect.QUAKE: "지진",
	GameConfig.JellyTapEffect.BONUS: "보너스",
	GameConfig.JellyTapEffect.MAGNET: "자석",
	GameConfig.JellyTapEffect.REST: "휴식",
}
const HUD_ACCENT_COLOR: Color = Color("#FFD75E")
const SCORE_FONT_MAX: int = 68
const SCORE_FONT_MIN: int = 40
const BEST_FONT_MAX: int = 52
const BEST_FONT_MIN: int = 24
const TURN_FONT_MAX: int = 60
const TURN_FONT_MIN: int = 40
const NUMERIC_SIDE_PADDING: float = 8.0
const HUD_MARGIN: float = 24.0
const PREVIEW_SHELF_HEIGHT: float = 340.0
const HUD_THEME: Theme = preload("res://assets/ui/gravity_orb_theme.tres")
const SPEAKER_ON_ICON: Texture2D = preload("res://assets/ui/speaker_on.svg")
const SPEAKER_OFF_ICON: Texture2D = preload("res://assets/ui/speaker_off.svg")

@onready var _next_preview: Node2D = %NextPreview
@onready var _then_preview: Node2D = %ThenPreview
@onready var _next_label: Label = %NextLabel
@onready var _then_label: Label = %ThenLabel
@onready var _next_preview_region: Control = %NextPreviewRegion
@onready var _then_preview_region: Control = %ThenPreviewRegion
@onready var _next_count_label: Label = %NextCountLabel
@onready var _then_count_label: Label = %ThenCountLabel
@onready var _score_title_label: Label = %ScoreTitleLabel
@onready var _score_label: Label = %ScoreLabel
@onready var _turn_title_label: Label = %TurnTitleLabel
@onready var _turn_label: Label = %TurnLabel
@onready var _best_title_label: Label = %BestTitleLabel
@onready var _best_label: Label = %BestLabel
@onready var _max_combo_label: Label = %MaxComboLabel
@onready var _multiplier_label: Label = %MultiplierLabel
@onready var _combo_label: Label = %ComboLabel
@onready var _danger_label: Label = %DangerLabel
@onready var _score_popup_layer: Control = %ScorePopupLayer
@onready var _callout_label: Label = %CalloutLabel
@onready var _game_over_panel: GameOverPanel = %GameOverPanel
@onready var _sound_button: Button = %HudSoundButton
@onready var _score_panel: PanelContainer = %ScorePanel
@onready var _turn_panel: PanelContainer = %TurnPanel
@onready var _best_panel: PanelContainer = %BestPanel
@onready var _danger_panel: PanelContainer = %DangerPanel
@onready var _preview_shelf: PanelContainer = %PreviewShelf
@onready var _next_preview_well: Panel = %NextPreviewWell
@onready var _then_preview_well: Panel = %ThenPreviewWell

var _spawner: Spawner
var _score_manager: ScoreManager
var _turn_manager: TurnManager
var _callout_tween: Tween
var _next_preview_flash_tween: Tween
var _then_preview_flash_tween: Tween
var _sfx_bank: SfxBank
var _board: Variant
var _active_popups: Array[ScorePopup] = []
var _popup_pool: Array[ScorePopup] = []
var _next_preview_pool: Array[OrbVisual] = []
var _then_preview_pool: Array[OrbVisual] = []
var _score_tween: Tween
var _score_punch_tween: Tween
var _best_flash_tween: Tween
var _badge_punch_tween: Tween
var _displayed_score: int = 0
var _score_target: int = 0
var _best_target: int = 0
var _best_initialized: bool = false
var _best_flash_count: int = 0
var _current_multiplier: float = 1.0
var _danger_multiplier: float = 1.0
var _timed_jelly_callout_seen: bool = false
var _timed_jelly_callout_pending: bool = false
var _timed_jelly_callout_turns: int = -1
var _timed_jelly_callout_bonus: int = -1
var _timed_jelly_callout_history: Array[String] = []
var _timed_stone_callout_seen: bool = false
var _timed_stone_callout_pending: bool = false
var _timed_stone_callout_history: Array[String] = []
var _danger_refresh_elapsed: float = 0.0
var _pulse_elapsed: float = 0.0
var _badge_punching: bool = false
var _current_combo: int = 0
var _callout_seen: Dictionary = {}
var _callout_history: Array[int] = []
var _planet_unlock_seen: Dictionary = {}
var _planet_unlock_history: Array[int] = []
var _pending_planet_unlocks: Array[int] = []
var _jelly_tap_effect_history: Array[int] = []
var _pending_jelly_tap_effects: Array[int] = []
var _showing_jelly_tap_effect: bool = false
var _defer_jelly_tap_effect_until_next_wait: bool = false
var _preview_unlock_seen: Dictionary = {}
var _preview_unlock_flash_history: Array[int] = []
var _preview_batches: Array = []
var _callout_base_position: Vector2 = Vector2.ZERO
var _planet_callout_visual: OrbVisual
var _planet_callout_base_position: Vector2 = Vector2.ZERO
var _next_preview_flash: ReferenceRect
var _then_preview_flash: ReferenceRect
var _callout_sparkles: Array[CosmicSparkle] = []
var _jelly_final_move_banner: JellyFinalMoveBanner


func _ready() -> void:
	_create_v4_ui_effects()
	_prewarm_score_popups()
	_sound_button.pressed.connect(_on_sound_pressed)
	_sound_button.text = ""
	_sound_button.icon = SPEAKER_ON_ICON
	if not get_viewport().size_changed.is_connected(_apply_responsive_layout):
		get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	set_process(true)


func _exit_tree() -> void:
	if get_viewport().size_changed.is_connected(_apply_responsive_layout):
		get_viewport().size_changed.disconnect(_apply_responsive_layout)
	for tween: Tween in [
		_callout_tween,
		_next_preview_flash_tween,
		_then_preview_flash_tween,
	]:
		if tween != null and tween.is_valid():
			tween.kill()
	_stop_sparkles(_callout_sparkles)
	_free_preview_pool(_next_preview_pool)
	_free_preview_pool(_then_preview_pool)


func _create_v4_ui_effects() -> void:
	_jelly_final_move_banner = JellyFinalMoveBanner.new()
	_jelly_final_move_banner.name = "JellyFinalMoveBanner"
	_jelly_final_move_banner.z_index = 29
	add_child(_jelly_final_move_banner)
	_jelly_final_move_banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_planet_callout_visual = OrbVisual.new()
	_planet_callout_visual.name = "PlanetUnlockVisual"
	_planet_callout_visual.z_index = 31
	_planet_callout_visual.visible = false
	add_child(_planet_callout_visual)
	_next_preview_flash = _create_preview_flash("NextUnlockFlash", _next_preview_region)
	_then_preview_flash = _create_preview_flash("ThenUnlockFlash", _then_preview_region)
	for index: int in range(5):
		var callout_sparkle: CosmicSparkle = CosmicSparkle.new()
		callout_sparkle.name = "CalloutSparkle%d" % index
		callout_sparkle.z_index = 32
		add_child(callout_sparkle)
		_callout_sparkles.append(callout_sparkle)


func _create_preview_flash(flash_name: String, region: Control) -> ReferenceRect:
	var flash: ReferenceRect = ReferenceRect.new()
	flash.name = flash_name
	flash.editor_only = false
	flash.border_width = float(_callout_label.get_theme_constant("outline_size"))
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.visible = false
	region.add_child(flash)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return flash


func _prewarm_score_popups() -> void:
	for index: int in range(maxi(Config.data.fx_popup_max, 0)):
		_popup_pool.append(_create_score_popup(index))


func _create_score_popup(index: int) -> ScorePopup:
	var popup: ScorePopup = ScorePopup.new()
	popup.name = "ScorePopup%d" % index
	popup.finished.connect(_on_score_popup_finished)
	_score_popup_layer.add_child(popup)
	return popup


func _apply_responsive_layout() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var layout: Dictionary = hud_layout(viewport_size, _logical_safe_area(viewport_size))
	_set_control_rect(_score_panel, layout["score_panel"] as Rect2)
	_set_control_rect(_score_title_label, layout["score_title"] as Rect2)
	_set_control_rect(_score_label, layout["score"] as Rect2)
	_set_control_rect(_turn_panel, layout["turn_panel"] as Rect2)
	_set_control_rect(_turn_title_label, layout["turn_title"] as Rect2)
	_set_control_rect(_turn_label, layout["turn"] as Rect2)
	_set_control_rect(_best_panel, layout["best_panel"] as Rect2)
	_set_control_rect(_best_title_label, layout["best_title"] as Rect2)
	_set_control_rect(_best_label, layout["best"] as Rect2)
	_set_control_rect(_sound_button, layout["sound"] as Rect2)
	_set_control_rect(_danger_panel, layout["danger_panel"] as Rect2)
	_set_control_rect(_danger_label, layout["danger"] as Rect2)
	_set_control_rect(_multiplier_label, layout["multiplier"] as Rect2)
	_set_control_rect(_combo_label, layout["combo"] as Rect2)
	_set_control_rect(_max_combo_label, layout["max_combo"] as Rect2)
	_set_control_rect(_preview_shelf, layout["preview_shelf"] as Rect2)
	_set_control_rect(_next_label, layout["next_label"] as Rect2)
	_set_control_rect(_next_preview_well, layout["next"] as Rect2)
	_set_control_rect(_next_preview_region, layout["next"] as Rect2)
	_set_control_rect(_next_count_label, layout["next_count"] as Rect2)
	_set_control_rect(_then_label, layout["then_label"] as Rect2)
	_set_control_rect(_then_preview_well, layout["then"] as Rect2)
	_set_control_rect(_then_preview_region, layout["then"] as Rect2)
	_set_control_rect(_then_count_label, layout["then_count"] as Rect2)
	_next_preview.position = (layout["next"] as Rect2).get_center() + Vector2(0.0, 8.0)
	_then_preview.position = (layout["then"] as Rect2).get_center() + Vector2(0.0, 8.0)
	if not _preview_batches.is_empty():
		_render_preview_batches(_preview_batches)
	var callout_rect: Rect2 = _callout_layout_rect(viewport_size, layout)
	_set_control_rect(_callout_label, callout_rect)
	_callout_label.add_theme_font_size_override(
		"font_size",
		clampi(roundi(callout_rect.size.y * 0.48), CALLOUT_FONT_MIN, CALLOUT_FONT_MAX)
	)
	_callout_label.pivot_offset = _callout_label.size * 0.5
	_callout_base_position = _callout_label.position
	_score_label.pivot_offset = _score_label.size * 0.5
	_turn_label.pivot_offset = _turn_label.size * 0.5
	_best_label.pivot_offset = _best_label.size * 0.5
	_multiplier_label.pivot_offset = _multiplier_label.size * 0.5
	_combo_label.pivot_offset = _combo_label.size * 0.5
	_danger_label.pivot_offset = _danger_label.size * 0.5
	_fit_numeric_label(_score_label, _displayed_score, SCORE_FONT_MAX, SCORE_FONT_MIN)
	_refresh_turn_number()
	_fit_numeric_label(_best_label, _best_target, BEST_FONT_MAX, BEST_FONT_MIN)


func _set_control_rect(control: Control, rect: Rect2) -> void:
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.size = rect.size
	# Some full-width controls grow from both sides. Set the final position after size so
	# their grow direction cannot shift a responsive rect away from its requested origin.
	control.position = rect.position


func _logical_safe_area(viewport_size: Vector2) -> Rect2:
	var viewport_rect: Rect2 = Rect2(Vector2.ZERO, viewport_size)
	if not OS.has_feature("mobile"):
		return viewport_rect
	var window_size: Vector2i = DisplayServer.window_get_size()
	var pixel_safe_area: Rect2i = DisplayServer.get_display_safe_area()
	if window_size.x <= 0 or window_size.y <= 0 or pixel_safe_area.size == Vector2i.ZERO:
		return viewport_rect
	var scale: Vector2 = viewport_size / Vector2(window_size)
	var logical_safe_area: Rect2 = Rect2(
		Vector2(pixel_safe_area.position) * scale,
		Vector2(pixel_safe_area.size) * scale
	)
	return logical_safe_area.intersection(viewport_rect)


static func hud_layout(viewport_size: Vector2, safe_area: Rect2 = Rect2()) -> Dictionary:
	var viewport_rect: Rect2 = Rect2(Vector2.ZERO, viewport_size)
	var safe: Rect2 = safe_area.intersection(viewport_rect)
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		safe = viewport_rect
	var center_x: float = safe.get_center().x
	var top: float = safe.position.y + HUD_MARGIN
	var bottom: float = safe.end.y - 40.0
	var shelf_top: float = bottom - PREVIEW_SHELF_HEIGHT
	var shelf: Rect2 = Rect2(
		safe.position.x + 40.0,
		shelf_top,
		maxf(safe.size.x - 80.0, 1.0),
		PREVIEW_SHELF_HEIGHT
	)
	var well_w: float = (shelf.size.x - 60.0) * 0.5
	var next_rect: Rect2 = Rect2(shelf.position.x + 20.0, shelf_top + 110.0, well_w, 200.0)
	var then_rect: Rect2 = Rect2(shelf.position.x + 40.0 + well_w, shelf_top + 110.0, well_w, 200.0)
	var next_tag: Rect2 = Rect2(next_rect.get_center().x - 80.0, shelf_top + 62.0, 160.0, 48.0)
	var then_tag: Rect2 = Rect2(then_rect.get_center().x - 70.0, shelf_top + 68.0, 140.0, 42.0)
	var score_panel: Rect2 = Rect2(center_x - 240.0, top, 480.0, 150.0)
	var sound_rect: Rect2 = Rect2(safe.position.x + HUD_MARGIN, top + 8.0, 120.0, 120.0)
	var turn_left: float = sound_rect.end.x + 12.0
	var turn_right: float = score_panel.position.x - 12.0
	var turn_panel: Rect2 = Rect2(turn_left, top, turn_right - turn_left, 150.0)
	return {
		"safe": safe,
		"score_panel": score_panel,
		"score_title": Rect2(center_x - 224.0, top + 12.0, 448.0, 30.0),
		"score": Rect2(center_x - 224.0, top + 42.0, 448.0, 96.0),
		"turn_panel": turn_panel,
		"turn_title": Rect2(turn_left + 12.0, top + 12.0, turn_panel.size.x - 24.0, 30.0),
		"turn": Rect2(turn_left + 12.0, top + 42.0, turn_panel.size.x - 24.0, 94.0),
		"best_panel": Rect2(safe.end.x - HUD_MARGIN - 236.0, top, 236.0, 150.0),
		"best_title": Rect2(safe.end.x - HUD_MARGIN - 224.0, top + 12.0, 212.0, 30.0),
		"best": Rect2(safe.end.x - HUD_MARGIN - 224.0, top + 42.0, 212.0, 94.0),
		"sound": sound_rect,
		"danger_panel": Rect2(safe.position.x + HUD_MARGIN, top + 166.0, 256.0, 62.0),
		"danger": Rect2(safe.position.x + HUD_MARGIN + 12.0, top + 172.0, 232.0, 50.0),
		"multiplier": Rect2(center_x - 220.0, top + 160.0, 440.0, 66.0),
		"combo": Rect2(center_x - 220.0, top + 226.0, 440.0, 46.0),
		"max_combo": Rect2(safe.end.x - HUD_MARGIN - 236.0, top + 162.0, 236.0, 46.0),
		"preview_shelf": shelf,
		"next_label": next_tag,
		"next": next_rect,
		"next_count": Rect2(
			next_tag.end.x + 8.0,
			shelf_top + 66.0,
			80.0,
			40.0
		),
		"then_label": then_tag,
		"then": then_rect,
		"then_count": Rect2(then_tag.end.x + 8.0, shelf_top + 69.0, 80.0, 40.0),
	}


func _callout_layout_rect(viewport_size: Vector2, layout: Dictionary) -> Rect2:
	var combo_rect: Rect2 = layout["combo"] as Rect2
	var board_rect: Rect2 = _projected_board_rect()
	var board_top: float = (
		board_rect.position.y
		if board_rect.has_area()
		else viewport_size.y * 0.32
	)
	var top: float = combo_rect.end.y + CALLOUT_GAP_PADDING + CALLOUT_RISE_DISTANCE
	var bottom: float = board_top - CALLOUT_GAP_PADDING
	if bottom <= top:
		bottom = top + float(CALLOUT_FONT_MIN) * 1.35
	return Rect2(
		CALLOUT_SIDE_MARGIN,
		top,
		maxf(viewport_size.x - CALLOUT_SIDE_MARGIN * 2.0, 1.0),
		bottom - top
	)


func _callout_text_width(font_size: int = -1) -> float:
	var resolved_font_size: int = (
		_callout_label.get_theme_font_size("font_size")
		if font_size < 0
		else font_size
	)
	var font: Font = _callout_label.get_theme_font("font")
	var outline_size: int = callout_outline_size(resolved_font_size)
	return font.get_string_size(
		_callout_label.text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		resolved_font_size
	).x + float(outline_size * 2)


func _fit_callout_font_to_rect(callout_rect: Rect2) -> void:
	var current_size: int = _callout_label.get_theme_font_size("font_size")
	var measured_width: float = _callout_text_width(current_size)
	if measured_width > callout_rect.size.x and measured_width > 0.0:
		var fitted_size: int = maxi(
			CALLOUT_FONT_MIN,
			floori(float(current_size) * callout_rect.size.x / measured_width)
		)
		while (
			fitted_size > CALLOUT_FONT_MIN
			and _callout_text_width(fitted_size) > callout_rect.size.x
		):
			fitted_size -= 1
		_callout_label.add_theme_font_size_override("font_size", fitted_size)
	_apply_callout_edge_metrics()
	# Assigning a long string can expand a Label to its new minimum size. Restore the
	# responsive rect after fitting so its center and animation path remain unchanged.
	_set_control_rect(_callout_label, callout_rect)
	_callout_label.pivot_offset = _callout_label.size * 0.5
	_callout_base_position = _callout_label.position


func _fit_callout_font_to_layout() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var layout: Dictionary = hud_layout(viewport_size, _logical_safe_area(viewport_size))
	_fit_callout_font_to_rect(_callout_layout_rect(viewport_size, layout))


static func callout_outline_size(font_size: int) -> int:
	return maxi(2, roundi(float(font_size) * CALLOUT_OUTLINE_RATIO))


static func callout_shadow_offset(font_size: int) -> int:
	return roundi(float(font_size) * CALLOUT_SHADOW_RATIO)


func _apply_callout_edge_metrics() -> void:
	var font_size: int = _callout_label.get_theme_font_size("font_size")
	_callout_label.add_theme_constant_override("outline_size", callout_outline_size(font_size))
	_callout_label.add_theme_constant_override("shadow_offset_x", 0)
	_callout_label.add_theme_constant_override("shadow_offset_y", callout_shadow_offset(font_size))
	_callout_label.add_theme_constant_override("shadow_outline_size", 0)


func _projected_board_rect() -> Rect2:
	if _board is Board3D:
		var camera: Camera3D = get_viewport().get_camera_3d()
		var board_3d: Board3D = _board as Board3D
		if camera == null:
			return Rect2()
		var half_m: float = board_3d.half_size() / Board3D.PIXELS_PER_METER
		var minimum: Vector2 = Vector2(INF, INF)
		var maximum: Vector2 = Vector2(-INF, -INF)
		for corner: Vector2 in [
			Vector2(-half_m, -half_m),
			Vector2(half_m, -half_m),
			Vector2(half_m, half_m),
			Vector2(-half_m, half_m),
		]:
			var projected: Vector2 = camera.unproject_position(
				board_3d.to_global(Vector3(corner.x, corner.y, 0.0))
			)
			minimum = minimum.min(projected)
			maximum = maximum.max(projected)
		return Rect2(minimum, maximum - minimum)
	if _board is Board:
		var board_2d: Board = _board as Board
		var half_px: float = board_2d.half_size()
		var board_transform: Transform2D = board_2d.get_global_transform_with_canvas()
		var minimum_2d: Vector2 = Vector2(INF, INF)
		var maximum_2d: Vector2 = Vector2(-INF, -INF)
		for corner: Vector2 in [
			Vector2(-half_px, -half_px),
			Vector2(half_px, -half_px),
			Vector2(half_px, half_px),
			Vector2(-half_px, half_px),
		]:
			var projected_2d: Vector2 = board_transform * corner
			minimum_2d = minimum_2d.min(projected_2d)
			maximum_2d = maximum_2d.max(projected_2d)
		return Rect2(minimum_2d, maximum_2d - minimum_2d)
	return Rect2()


func _process(delta: float) -> void:
	_danger_refresh_elapsed += delta
	_pulse_elapsed += delta
	if not Config.data.fx_callouts_enabled:
		_hide_callout_visuals()
	if _board != null and _danger_refresh_elapsed >= DANGER_REFRESH_INTERVAL:
		_danger_refresh_elapsed = fmod(_danger_refresh_elapsed, DANGER_REFRESH_INTERVAL)
		_refresh_danger_badge()
	if not Config.data.fx_score_popups_enabled:
		_multiplier_label.scale = Vector2.ONE
		_combo_label.scale = Vector2.ONE
		_danger_label.scale = Vector2.ONE
		return
	if not _badge_punching and _current_multiplier >= 8.0:
		var multiplier_pulse: float = 1.0 + 0.03 * sin(_pulse_elapsed * TAU * 2.0)
		_multiplier_label.scale = Vector2.ONE * multiplier_pulse
	elif not _badge_punching:
		_multiplier_label.scale = Vector2.ONE
	_combo_label.scale = Vector2.ONE
	if _danger_label.visible:
		var danger_pulse: float = 1.0 + 0.04 * sin(
			_pulse_elapsed * TAU * maxf(_danger_multiplier, 1.0)
		)
		_danger_label.scale = Vector2.ONE * danger_pulse
	else:
		_danger_label.scale = Vector2.ONE


func bind_sfx_bank(sfx_bank: SfxBank) -> void:
	_sfx_bank = sfx_bank
	if not _sfx_bank.mute_changed.is_connected(_on_mute_changed):
		_sfx_bank.mute_changed.connect(_on_mute_changed)
	_on_mute_changed(_sfx_bank.is_muted())


func bind_spawner(spawner: Spawner) -> void:
	_spawner = spawner
	_spawner.preview_changed.connect(_on_preview_changed)
	_on_preview_changed(_spawner.peek_preview())


func bind_score_manager(score_manager: ScoreManager) -> void:
	_score_manager = score_manager
	_score_manager.score_changed.connect(_on_score_changed)
	_score_manager.reaction_scored.connect(_on_reaction_scored)
	_on_score_changed(_score_manager.score, _score_manager.best_score)


func bind_game_state(
	game_manager: Variant,
	board: Variant,
	score_manager: ScoreManager
) -> void:
	_board = board
	_turn_manager = game_manager as TurnManager
	_apply_responsive_layout()
	_reset_callout_tracking()
	var turn_manager: TurnManager = _turn_manager
	if not turn_manager.state_changed.is_connected(_on_turn_state_changed):
		turn_manager.state_changed.connect(_on_turn_state_changed)
	if not turn_manager.planet_unlocked.is_connected(_on_planet_unlocked):
		turn_manager.planet_unlocked.connect(_on_planet_unlocked)
	if not turn_manager.jelly_tap_effect_unlocked.is_connected(_on_jelly_tap_effect_unlocked):
		turn_manager.jelly_tap_effect_unlocked.connect(_on_jelly_tap_effect_unlocked)
	if not turn_manager.timed_jelly_placed.is_connected(_on_timed_jelly_placed):
		turn_manager.timed_jelly_placed.connect(_on_timed_jelly_placed)
	if not turn_manager.timed_stone_created.is_connected(_on_timed_stone_created):
		turn_manager.timed_stone_created.connect(_on_timed_stone_created)
	if not turn_manager.final_move_changed.is_connected(_on_final_move_changed):
		turn_manager.final_move_changed.connect(_on_final_move_changed)
	if not turn_manager.game_started.is_connected(_reset_callout_tracking):
		turn_manager.game_started.connect(_reset_callout_tracking)
	_on_final_move_changed(
		turn_manager.final_move_pending or turn_manager.final_move_active,
		TurnManager.FINAL_MOVE_MESSAGE
	)
	game_manager.combo_changed.connect(_on_combo_changed)
	_game_over_panel.bind(game_manager, score_manager)
	_refresh_turn_number()
	_on_combo_changed(
		game_manager.turn_combo,
		game_manager.current_combo_multiplier(),
		game_manager.max_combo
	)
	board.set_warning_directions(game_manager.blocked_directions)
	_refresh_danger_badge()


func _on_turn_state_changed(state: int) -> void:
	_refresh_turn_number()
	if state == int(TurnManager.State.WAITING_INPUT):
		_defer_jelly_tap_effect_until_next_wait = false
		_show_next_jelly_tap_effect()
		_show_next_timed_jelly_callout()
		_show_next_timed_stone_callout()


func _refresh_turn_number() -> void:
	if _turn_manager == null or not is_instance_valid(_turn_label):
		return
	var value: int = turn_number_for_state(
		_turn_manager.turn_index,
		int(_turn_manager.state)
	)
	_turn_label.text = str(value)
	_fit_numeric_label(_turn_label, value, TURN_FONT_MAX, TURN_FONT_MIN)


static func turn_number_for_state(turn_index: int, state: int) -> int:
	if turn_index <= 0:
		return 1
	if state == int(TurnManager.State.WAITING_INPUT):
		return turn_index + 1
	return turn_index


func _on_final_move_changed(visible: bool, message: String) -> void:
	if not is_instance_valid(_jelly_final_move_banner):
		return
	if visible and Config.data.game_mode == GameConfig.GameMode.JELLY:
		_jelly_final_move_banner.show_final_move(message)
	else:
		_jelly_final_move_banner.hide_final_move()


func _on_preview_changed(batches: Array) -> void:
	_preview_batches = batches.duplicate(true)
	_render_preview_batches(_preview_batches)
	_track_preview_unlocks(batches)


func _render_preview_batches(batches: Array) -> void:
	var next_batch: Array = batches[0] if not batches.is_empty() else []
	_render_preview(_next_preview, next_batch)
	_next_count_label.visible = next_batch.size() > _max_preview_count()
	_next_count_label.text = "x%d" % next_batch.size()
	var has_then: bool = batches.size() > 1
	_then_label.visible = has_then
	_then_preview.visible = has_then
	var then_batch: Array = batches[1] if has_then else []
	_render_preview(_then_preview, then_batch)
	_then_count_label.visible = has_then and then_batch.size() > _max_preview_count()
	_then_count_label.text = "x%d" % then_batch.size()


func _track_preview_unlocks(batches: Array) -> void:
	if Config.data.game_mode not in [GameConfig.GameMode.TURN, GameConfig.GameMode.JELLY]:
		return
	for batch_index: int in range(mini(batches.size(), 2)):
		var batch: Array = batches[batch_index] as Array
		for candidate: Dictionary in batch:
			var color_index: int = int(candidate.get("color", -1))
			if color_index < Config.data.turn_start_colors:
				continue
			if _preview_unlock_seen.has(color_index):
				continue
			_preview_unlock_seen[color_index] = true
			_preview_unlock_flash_history.append(color_index)
			if Config.data.fx_callouts_enabled:
				_flash_preview_slot(
					batch_index,
					color_index,
					int(candidate.get("level", 1))
				)
			break


func _flash_preview_slot(batch_index: int, color_index: int, level: int) -> void:
	var flash: ReferenceRect = (
		_next_preview_flash if batch_index == 0 else _then_preview_flash
	)
	var active_tween: Tween = (
		_next_preview_flash_tween if batch_index == 0 else _then_preview_flash_tween
	)
	if active_tween != null and active_tween.is_valid():
		active_tween.kill()
	flash.border_color = (
		JellyOrbArt.color_for(color_index, level)
		if Config.data.game_mode == GameConfig.GameMode.JELLY
		else Config.data.color_display[color_index]
	)
	flash.modulate = Color.WHITE
	flash.visible = true
	var tween: Tween = create_tween()
	tween.tween_property(
		flash, "modulate:a", 0.0, PREVIEW_UNLOCK_FLASH_DURATION
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(flash.hide)
	if batch_index == 0:
		_next_preview_flash_tween = tween
	else:
		_then_preview_flash_tween = tween


func _render_preview(preview_root: Node2D, batch: Array) -> void:
	var preview_count: int = mini(batch.size(), _max_preview_count())
	while preview_root.get_child_count() > preview_count:
		var visual_to_pool: OrbVisual = preview_root.get_child(
			preview_root.get_child_count() - 1
		) as OrbVisual
		preview_root.remove_child(visual_to_pool)
		visual_to_pool.visible = false
		_preview_pool_for(preview_root).append(visual_to_pool)
	if preview_count == 0:
		return

	var radii: Array[float] = []
	for index: int in range(preview_count):
		var candidate: Dictionary = batch[index] as Dictionary
		var level: int = int(candidate["level"])
		var radius: float = Config.data.radius_for_level(level)
		radii.append(radius)

	var region: Control = (
		_next_preview_region if preview_root == _next_preview else _then_preview_region
	)
	var preview_scale: float = preview_scale_for_width(
		_projected_board_rect().size.x,
		Config.data.board_size
	)
	var centers: PackedFloat32Array = preview_item_centers(
		radii,
		preview_scale,
		region.size.x - 2.0 * PREVIEW_WELL_PADDING_X
	)
	for index: int in range(preview_count):
		var candidate: Dictionary = batch[index] as Dictionary
		var radius: float = radii[index]
		var visual: OrbVisual
		if index < preview_root.get_child_count():
			visual = preview_root.get_child(index) as OrbVisual
		else:
			visual = _acquire_preview_visual(preview_root)
			preview_root.add_child(visual)
		visual.visible = true
		var preview_level: int = int(candidate["level"])
		var preview_color: int = int(candidate["color"])
		if Config.data.game_mode == GameConfig.GameMode.JELLY:
			visual.setup_jelly_preview(
				preview_color,
				radius,
				preview_level,
				Config.data.orb_symbols_enabled
			)
			visual.set_timed_turns(int(candidate.get("timed_turns", 0)))
		else:
			visual.setup_celestial_preview(
				Config.data.color_display[preview_color],
				radius,
				preview_level,
				preview_color,
				Config.data.orb_symbols_enabled
			)
		visual.set_blast_armed(
			Config.data.blast_enabled
			and preview_level >= Config.data.active_blast_min_level(),
			Config.data.blast_blink_period
		)
		visual.scale = Vector2.ONE * preview_scale
		visual.position = Vector2(centers[index], 0.0)


func _max_preview_count() -> int:
	if Config.data.game_mode == GameConfig.GameMode.JELLY and Config.data.jelly_aim_enabled:
		return 1 + Config.data.jelly_aim_rain_count_max
	return MAX_PREVIEW_COUNT


static func preview_scale_for_width(projected_board_width: float, board_size: float) -> float:
	if projected_board_width <= 0.0 or board_size <= 0.0:
		return 1.0
	return projected_board_width / board_size


static func preview_item_spacing(
	radii: Array[float],
	preview_scale: float,
	region_width: float
) -> float:
	if radii.size() <= 1:
		return 0.0
	var diameter_total: float = 0.0
	for radius: float in radii:
		diameter_total += radius * 2.0 * preview_scale
	var preferred_gap: float = PREVIEW_GAP * preview_scale
	return minf(
		preferred_gap,
		(region_width - diameter_total) / float(radii.size() - 1)
	)


static func preview_item_centers(
	radii: Array[float],
	preview_scale: float,
	region_width: float
) -> PackedFloat32Array:
	var centers: PackedFloat32Array = PackedFloat32Array()
	if radii.is_empty():
		return centers
	var spacing: float = preview_item_spacing(radii, preview_scale, region_width)
	var total_width: float = spacing * float(radii.size() - 1)
	for radius: float in radii:
		total_width += radius * 2.0 * preview_scale
	var cursor_x: float = -total_width * 0.5
	for radius: float in radii:
		var scaled_radius: float = radius * preview_scale
		centers.append(cursor_x + scaled_radius)
		cursor_x += scaled_radius * 2.0 + spacing
	return centers


func set_symbols_enabled(enabled: bool) -> void:
	for preview_root: Node2D in [_next_preview, _then_preview]:
		for child: Node in preview_root.get_children():
			var visual: OrbVisual = child as OrbVisual
			if visual != null:
				visual.set_symbols_enabled(enabled)


func _preview_pool_for(preview_root: Node2D) -> Array[OrbVisual]:
	return _next_preview_pool if preview_root == _next_preview else _then_preview_pool


func _acquire_preview_visual(preview_root: Node2D) -> OrbVisual:
	var pool: Array[OrbVisual] = _preview_pool_for(preview_root)
	if not pool.is_empty():
		return pool.pop_back()
	return OrbVisual.new()


func _free_preview_pool(pool: Array[OrbVisual]) -> void:
	for visual: OrbVisual in pool:
		if is_instance_valid(visual):
			visual.free()
	pool.clear()


func _on_score_changed(score: int, best: int) -> void:
	_best_label.text = str(best)
	_fit_numeric_label(_best_label, best, BEST_FONT_MAX, BEST_FONT_MIN)
	if _best_initialized and best > _best_target:
		_flash_best_label()
	_best_target = best
	_best_initialized = true
	var gained: int = score - _score_target
	_score_target = score
	if (
		not Config.data.fx_score_popups_enabled
		or score <= _displayed_score
		or not is_inside_tree()
	):
		if _score_tween != null and _score_tween.is_valid():
			_score_tween.kill()
		_displayed_score = score
		_set_displayed_score(score)
	else:
		if _score_tween != null and _score_tween.is_valid():
			_score_tween.kill()
		_score_tween = create_tween()
		_score_tween.tween_method(
			_set_displayed_score,
			_displayed_score,
			score,
			SCORE_ROLL_DURATION
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if (
		(gained >= 1000 or _current_multiplier >= 8.0)
		and Config.data.fx_score_popups_enabled
	):
		_punch_score_label()


func _set_displayed_score(value: int) -> void:
	_displayed_score = value
	_score_label.text = str(value)
	_fit_numeric_label(_score_label, value, SCORE_FONT_MAX, SCORE_FONT_MIN)


func _fit_numeric_label(label: Label, value: int, preferred_size: int, minimum_size: int) -> void:
	var available_width: float = maxf(label.size.x - NUMERIC_SIDE_PADDING * 2.0, 1.0)
	var font: Font = label.get_theme_font(&"font")
	var fitted_size: int = numeric_font_size_for_width(
		value,
		available_width,
		preferred_size,
		minimum_size,
		font
	)
	label.add_theme_font_size_override("font_size", fitted_size)


static func numeric_font_size_for_width(
	value: int,
	available_width: float,
	preferred_size: int,
	minimum_size: int,
	font: Font
) -> int:
	var text: String = str(value)
	for font_size: int in range(preferred_size, minimum_size - 1, -1):
		var text_width: float = font.get_string_size(
			text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			font_size
		).x
		if text_width <= available_width:
			return font_size
	return minimum_size


func _on_combo_changed(combo: int, multiplier: float, max_combo: int) -> void:
	_max_combo_label.text = "%s %d" % [
		"MAX COMBO",
		max_combo,
	]
	var previous_multiplier: float = _current_multiplier
	_current_combo = combo
	_current_multiplier = multiplier
	_update_callout(combo)
	_refresh_combo_badge()
	if combo <= 0:
		_multiplier_label.scale = Vector2.ONE
		_combo_label.scale = Vector2.ONE
		return
	_multiplier_label.text = "x%s" % _format_multiplier(multiplier)
	if multiplier > previous_multiplier and Config.data.fx_score_popups_enabled:
		_punch_multiplier_badge()


func _refresh_combo_badge() -> void:
	_multiplier_label.visible = _current_combo > 0
	_combo_label.visible = _current_combo > 0
	if not _combo_label.visible:
		return
	_combo_label.text = "COMBO %d" % _current_combo


func _on_reaction_scored(reaction: Dictionary) -> void:
	var occupancy: float = float(reaction.get("occupancy", 0.0))
	_set_danger_badge(
		occupancy,
		float(reaction.get(
			"danger_multiplier",
			ScoreManager.danger_multiplier_for(occupancy, Config.data)
		))
	)
	if not Config.data.fx_score_popups_enabled:
		return
	_show_score_popup(reaction)


func _show_score_popup(reaction: Dictionary) -> void:
	var points: int = int(reaction.get("points", 0))
	if points <= 0 or Config.data.fx_popup_max <= 0:
		return
	var local_position: Vector2 = reaction.get("position", Vector2.ZERO) as Vector2
	var reaction_position: Vector2 = _reaction_screen_position(local_position)
	var process_frame: int = Engine.get_process_frames()
	for popup: ScorePopup in _active_popups:
		if (
			popup.started_process_frame == process_frame
			and popup.source_position.distance_to(reaction_position) <= POPUP_MERGE_DISTANCE
		):
			popup.merge_score(points)
			return
	while _active_popups.size() >= Config.data.fx_popup_max:
		_active_popups[0].deactivate()
	var popup: ScorePopup = _acquire_popup()
	var formula: String = _popup_formula(reaction)
	var screen_position: Vector2 = _popup_anchor_for_reaction(
		reaction,
		local_position,
		reaction_position,
		popup,
		points,
		formula
	)
	var appearance: Dictionary = _popup_appearance(reaction)
	popup.activate(
		screen_position,
		points,
		formula,
		appearance["color"] as Color,
		appearance["outline_color"] as Color,
		int(appearance["outline_size"]),
		process_frame,
		bool(appearance["cosmic"])
	)
	popup.source_position = reaction_position
	_active_popups.append(popup)


func _acquire_popup() -> ScorePopup:
	if not _popup_pool.is_empty():
		return _popup_pool.pop_back()
	return _create_score_popup(_active_popups.size() + _popup_pool.size())


func _on_score_popup_finished(popup: ScorePopup) -> void:
	_active_popups.erase(popup)
	if not _popup_pool.has(popup):
		_popup_pool.append(popup)


func _popup_formula(reaction: Dictionary) -> String:
	var combo_multiplier: float = float(reaction.get("combo_multiplier", 1.0))
	var danger_multiplier: float = float(reaction.get("danger_multiplier", 1.0))
	if combo_multiplier < 4.0 and danger_multiplier < 2.0:
		return ""
	var factors: Array[String] = [
		ScorePopup.format_number(int(reaction.get("base_points", 0)))
	]
	if combo_multiplier > 1.0:
		factors.append("x%s" % _format_multiplier(combo_multiplier))
	if danger_multiplier > 1.0:
		factors.append("x%s" % _format_multiplier(danger_multiplier))
	return " ".join(factors)


func _popup_appearance(reaction: Dictionary) -> Dictionary:
	var reaction_type: ReactionRules.Type = reaction.get(
		"type", ReactionRules.Type.NONE
	) as ReactionRules.Type
	var cosmic: bool = (
		bool(reaction.get("finale", false))
		or reaction_type in [
			ReactionRules.Type.BLAST,
			ReactionRules.Type.TAP_BLAST,
			ReactionRules.Type.MAX_CLEAR,
		]
		or float(reaction.get("combo_multiplier", 1.0)) >= 8.0
	)
	if cosmic:
		return {
			"color": GOLD_COLOR,
			"outline_color": B_GOLD_OUTLINE_COLOR,
			"outline_size": ScorePopup.popup_outline_size(int(reaction.get("points", 0))),
			"cosmic": true,
		}
	return {
		"color": B_CALLOUT_COLOR,
		"outline_color": Color.WHITE,
		"outline_size": ScorePopup.popup_outline_size(int(reaction.get("points", 0))),
		"cosmic": false,
	}


func _popup_anchor_for_reaction(
	reaction: Dictionary,
	local_position: Vector2,
	reaction_position: Vector2,
	popup: ScorePopup,
	points: int,
	formula: String
) -> Vector2:
	var board_rect: Rect2 = _projected_board_rect()
	if not board_rect.has_area():
		board_rect = get_viewport_rect()
	var radius_px: float = _reaction_screen_radius(local_position, reaction)
	var motion_offset: Rect2 = popup.motion_offset_rect_for(points, formula)
	var motion_center: Vector2 = motion_offset.get_center()
	var anchors: Array[Vector2] = [
		Vector2(
			reaction_position.x + radius_px + POPUP_ORB_GAP - motion_offset.position.x,
			reaction_position.y - motion_center.y
		),
		Vector2(
			reaction_position.x - radius_px - POPUP_ORB_GAP - motion_offset.end.x,
			reaction_position.y - motion_center.y
		),
		Vector2(
			reaction_position.x - motion_center.x,
			reaction_position.y - radius_px - POPUP_ORB_GAP - motion_offset.end.y
		),
		Vector2(
			reaction_position.x - motion_center.x,
			reaction_position.y + radius_px + POPUP_ORB_GAP - motion_offset.position.y
		),
	]
	var face_rects: Array[Rect2] = _orb_face_rects()
	var candidates: Array[Dictionary] = []
	for index: int in range(anchors.size()):
		var anchor: Vector2 = anchors[index]
		var motion_rect: Rect2 = Rect2(
			anchor + motion_offset.position,
			motion_offset.size
		)
		var board_intersection: Rect2 = motion_rect.intersection(board_rect)
		var outside_area: float = maxf(
			motion_rect.get_area() - board_intersection.get_area(),
			0.0
		)
		var face_overlap_area: float = 0.0
		for face_rect: Rect2 in face_rects:
			face_overlap_area += motion_rect.intersection(face_rect).get_area()
		candidates.append({
			"anchor": anchor,
			"outside": outside_area,
			"overlap": face_overlap_area,
		})

	var minimum_valid_overlap: float = INF
	for candidate: Dictionary in candidates:
		if float(candidate["outside"]) <= 0.01:
			minimum_valid_overlap = minf(
				minimum_valid_overlap,
				float(candidate["overlap"])
			)
	var right: Dictionary = candidates[0]
	if (
		float(right["outside"]) <= 0.01
		and float(right["overlap"]) <= minimum_valid_overlap + 0.01
	):
		return right["anchor"] as Vector2

	var best: Dictionary = candidates[0]
	for candidate: Dictionary in candidates:
		var candidate_valid: bool = float(candidate["outside"]) <= 0.01
		var best_valid: bool = float(best["outside"]) <= 0.01
		if candidate_valid != best_valid:
			if candidate_valid:
				best = candidate
			continue
		if not candidate_valid:
			if (
				float(candidate["outside"]) < float(best["outside"]) - 0.01
				or (
					absf(float(candidate["outside"]) - float(best["outside"])) <= 0.01
					and float(candidate["overlap"]) < float(best["overlap"]) - 0.01
				)
			):
				best = candidate
			continue
		if float(candidate["overlap"]) < float(best["overlap"]) - 0.01:
			best = candidate
	return best["anchor"] as Vector2


func _reaction_screen_radius(local_position: Vector2, reaction: Dictionary) -> float:
	var level: int = int(reaction.get("result_level", 0))
	if level <= 0:
		var levels: Array = reaction.get("levels", []) as Array
		for source_level: Variant in levels:
			level = maxi(level, int(source_level))
	level = clampi(level if level > 0 else 1, 1, Config.data.orb_max_level)
	var radius: float = Config.data.radius_for_level(level)
	var center_position: Vector2 = _reaction_screen_position(local_position)
	var edge_position: Vector2 = _reaction_screen_position(
		local_position + Vector2.RIGHT * radius
	)
	return maxf(center_position.distance_to(edge_position), 1.0)


func _orb_face_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	if _board is Board3D:
		var camera: Camera3D = get_viewport().get_camera_3d()
		if camera == null:
			return result
		for orb: Orb3D in (_board as Board3D).get_orbs():
			if orb.consumed or not orb._face.visible:
				continue
			var center: Vector2 = camera.unproject_position(orb._face.global_position)
			var edge: Vector2 = camera.unproject_position(
				orb._face.global_position
				+ Vector3.RIGHT * (
					orb.get_current_radius()
					* JELLY_FACE_RADIUS_RATIO
					/ Orb3D.PIXELS_PER_METER
				)
			)
			var half_size: float = maxf(center.distance_to(edge), 1.0)
			result.append(Rect2(
				center - Vector2.ONE * half_size,
				Vector2.ONE * half_size * 2.0
			))
	elif _board is Board:
		var board_2d: Board = _board as Board
		var board_transform: Transform2D = board_2d.get_global_transform_with_canvas()
		for orb: Orb in board_2d.get_orbs():
			if orb.consumed:
				continue
			var center_2d: Vector2 = board_transform * orb.position
			var edge_2d: Vector2 = board_transform * (
				orb.position + Vector2.RIGHT * orb.get_current_radius() * JELLY_FACE_RADIUS_RATIO
			)
			var half_size_2d: float = maxf(center_2d.distance_to(edge_2d), 1.0)
			result.append(Rect2(
				center_2d - Vector2.ONE * half_size_2d,
				Vector2.ONE * half_size_2d * 2.0
			))
	return result


func _reaction_screen_position(local_position: Vector2) -> Vector2:
	if _board is Node3D:
		var camera: Camera3D = get_viewport().get_camera_3d()
		if camera != null:
			var world_position: Vector3 = (_board as Node3D).to_global(
				Orb3D.plane_position_to_world(local_position)
			)
			return camera.unproject_position(world_position)
	elif _board is Node2D:
		return (_board as Node2D).get_global_transform_with_canvas() * local_position
	return get_viewport_rect().size * 0.5


func _refresh_danger_badge() -> void:
	var occupancy: float = _board_occupancy()
	_set_danger_badge(
		occupancy,
		ScoreManager.danger_multiplier_for(occupancy, Config.data)
	)


func _board_occupancy() -> float:
	if _board == null or not _board.has_method("get_orbs"):
		return 0.0
	var occupied_area: float = 0.0
	var orbs: Array = _board.call("get_orbs") as Array
	for orb: Variant in orbs:
		if is_instance_valid(orb):
			var radius: float = Config.data.radius_for_level(int(orb.level))
			occupied_area += PI * radius * radius
	return occupied_area / (Config.data.board_size * Config.data.board_size)


func _set_danger_badge(occupancy: float, multiplier: float) -> void:
	_danger_multiplier = multiplier
	_danger_label.visible = occupancy >= Config.data.danger_start
	_danger_panel.visible = _danger_label.visible
	if _danger_label.visible:
		_danger_label.text = "DANGER x%s" % _format_multiplier(multiplier)
		_danger_label.add_theme_color_override("font_color", Color("#C2334A"))
		_apply_danger_panel_color(B_DANGER_COLOR)
	if _board != null and _board.has_method("set_danger_state"):
		_board.call("set_danger_state", occupancy, multiplier)


func _apply_danger_panel_color(border_color: Color) -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#FFF1F1")
	style.border_color = border_color
	style.set_border_width_all(8)
	style.set_corner_radius_all(31)
	style.shadow_color = Color("#C2334A")
	style.shadow_size = 1
	style.shadow_offset = Vector2(0.0, 10.0)
	_danger_panel.add_theme_stylebox_override("panel", style)


func _punch_multiplier_badge() -> void:
	if _badge_punch_tween != null and _badge_punch_tween.is_valid():
		_badge_punch_tween.kill()
	_badge_punching = true
	_multiplier_label.scale = Vector2.ONE
	_badge_punch_tween = create_tween()
	_badge_punch_tween.tween_property(
		_multiplier_label, "scale", Vector2.ONE * 1.35, BADGE_PUNCH_DURATION * 0.5
	)
	_badge_punch_tween.tween_property(
		_multiplier_label, "scale", Vector2.ONE, BADGE_PUNCH_DURATION * 0.5
	)
	_badge_punch_tween.tween_callback(func() -> void: _badge_punching = false)


func _punch_score_label() -> void:
	if _score_punch_tween != null and _score_punch_tween.is_valid():
		_score_punch_tween.kill()
	_score_label.pivot_offset = _score_label.size * 0.5
	_score_label.scale = Vector2.ONE
	_score_punch_tween = create_tween()
	_score_punch_tween.tween_property(
		_score_label, "scale", Vector2.ONE * 1.15, BADGE_PUNCH_DURATION * 0.5
	)
	_score_punch_tween.tween_property(
		_score_label, "scale", Vector2.ONE, BADGE_PUNCH_DURATION * 0.5
	)


func _flash_best_label() -> void:
	if _best_flash_tween != null and _best_flash_tween.is_valid():
		_best_flash_tween.kill()
	_best_flash_count += 1
	_best_label.pivot_offset = _best_label.size * 0.5
	_best_label.scale = Vector2.ONE
	_best_label.modulate = HUD_ACCENT_COLOR
	_best_flash_tween = create_tween()
	_best_flash_tween.set_parallel(true)
	_best_flash_tween.tween_property(
		_best_label,
		"scale",
		Vector2.ONE * 1.10,
		BEST_FLASH_DURATION * 0.45
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_best_flash_tween.tween_property(
		_best_label,
		"modulate",
		Color.WHITE,
		BEST_FLASH_DURATION
	)
	_best_flash_tween.chain().tween_property(
		_best_label,
		"scale",
		Vector2.ONE,
		BEST_FLASH_DURATION * 0.55
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func best_flash_count() -> int:
	return _best_flash_count


func active_score_popup_count() -> int:
	return _active_popups.size()


func active_score_popups() -> Array[ScorePopup]:
	return _active_popups.duplicate()


static func multiplier_stage_color(multiplier: float) -> Color:
	if multiplier >= 8.0:
		return Color.RED
	if multiplier >= 4.0:
		return Color.ORANGE
	if multiplier >= 2.0:
		return Color.YELLOW
	return Color.WHITE


func _format_multiplier(multiplier: float) -> String:
	if is_equal_approx(multiplier, float(roundi(multiplier))):
		return str(roundi(multiplier))
	return "%.2f" % multiplier


func _update_callout(combo: int) -> void:
	if combo <= 0:
		_callout_seen.clear()
		return
	if not Config.data.fx_callouts_enabled:
		return
	var stage_index: int = TURN_CALLOUT_STEPS.find(combo)
	if stage_index < 0 or _callout_seen.has(combo):
		return
	_callout_seen[combo] = true
	_callout_history.append(combo)
	if _showing_jelly_tap_effect:
		_defer_jelly_tap_effect_until_next_wait = true
	_show_callout(CALLOUT_WORDS[stage_index], stage_index)
	if _sfx_bank != null:
		_sfx_bank.play_callout_chime(stage_index)


func _show_callout(text: String, stage_index: int = 0, informational: bool = false) -> void:
	_apply_responsive_layout()
	_showing_jelly_tap_effect = false
	if _callout_tween != null and _callout_tween.is_valid():
		_callout_tween.kill()
	_stop_sparkles(_callout_sparkles)
	_planet_callout_visual.visible = false
	var clamped_stage: int = clampi(stage_index, 0, CALLOUT_WORDS.size() - 1)
	var cosmic: bool = clamped_stage >= 3 and not informational
	var duration: float = CALLOUT_COSMIC_DURATION if cosmic else CALLOUT_TOTAL_DURATION
	_callout_label.text = text
	_fit_callout_font_to_layout()
	_callout_label.add_theme_color_override(
		"font_color", B_TEXT_COLOR if informational else CALLOUT_COLORS[clamped_stage]
	)
	_callout_label.add_theme_color_override(
		"font_outline_color",
		B_GOLD_OUTLINE_COLOR if cosmic else Color.WHITE
	)
	_callout_label.add_theme_color_override(
		"font_shadow_color", B_GOLD_SHADOW_COLOR if cosmic else B_DEPTH_COLOR
	)
	_apply_callout_edge_metrics()
	_callout_label.visible = true
	_callout_label.modulate = Color.WHITE
	_callout_label.position = _callout_base_position
	_callout_label.scale = Vector2.ONE * 0.90
	if cosmic:
		_show_callout_sparkles(clamped_stage, duration)
	_callout_tween = create_tween()
	_callout_tween.set_parallel(true)
	_callout_tween.tween_property(
		_callout_label, "scale", Vector2.ONE, duration * 0.45
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label,
		"position",
		_callout_base_position + Vector2.UP * CALLOUT_RISE_DISTANCE,
		duration * 0.72
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label, "modulate:a", 0.0, 0.25
	).set_delay(duration - 0.25)
	_callout_tween.chain().tween_callback(_complete_callout)


func _on_planet_unlocked(color_index: int) -> void:
	var names: Dictionary = (
		JELLY_NAMES
		if Config.data.game_mode == GameConfig.GameMode.JELLY
		else PLANET_NAMES
	)
	if not names.has(color_index) or _planet_unlock_seen.has(color_index):
		return
	_planet_unlock_seen[color_index] = true
	_planet_unlock_history.append(color_index)
	if not Config.data.fx_callouts_enabled:
		return
	_pending_planet_unlocks.append(color_index)
	if not _callout_label.visible:
		_show_next_planet_unlock()


func _show_next_planet_unlock() -> void:
	if _pending_planet_unlocks.is_empty() or _callout_label.visible:
		return
	var color_index: int = _pending_planet_unlocks.pop_front()
	_show_planet_unlock(color_index)


func _show_planet_unlock(color_index: int) -> void:
	_apply_responsive_layout()
	if _callout_tween != null and _callout_tween.is_valid():
		_callout_tween.kill()
	_stop_sparkles(_callout_sparkles)
	var jelly_mode: bool = Config.data.game_mode == GameConfig.GameMode.JELLY
	var names: Dictionary = JELLY_NAMES if jelly_mode else PLANET_NAMES
	var noun: String = "젤리" if jelly_mode else "행성"
	var text: String = "새 %s — %s" % [noun, str(names[color_index])]
	var display_color: Color = (
		JellyOrbArt.color_for(color_index, PLANET_UNLOCK_ORB_LEVEL)
		if jelly_mode
		else Config.data.color_display[color_index]
	)
	_callout_label.text = text
	_fit_callout_font_to_layout()
	_callout_label.add_theme_color_override("font_color", B_TEXT_COLOR)
	_callout_label.add_theme_color_override(
		"font_outline_color", Color.WHITE
	)
	_callout_label.add_theme_color_override("font_shadow_color", B_DEPTH_COLOR)
	_apply_callout_edge_metrics()
	_callout_label.visible = true
	_callout_label.modulate = Color.WHITE
	_callout_label.position = _callout_base_position
	_callout_label.scale = Vector2.ONE * 0.90
	if jelly_mode:
		_planet_callout_visual.setup_jelly_preview(
			color_index,
			Config.data.radius_for_level(PLANET_UNLOCK_ORB_LEVEL),
			PLANET_UNLOCK_ORB_LEVEL,
			Config.data.orb_symbols_enabled
		)
	else:
		_planet_callout_visual.setup_celestial_preview(
			display_color,
			Config.data.radius_for_level(PLANET_UNLOCK_ORB_LEVEL),
			PLANET_UNLOCK_ORB_LEVEL,
			color_index,
			Config.data.orb_symbols_enabled
		)
	_layout_planet_callout_visual(text)
	_planet_callout_visual.visible = true
	_planet_callout_visual.modulate = Color.WHITE
	_planet_callout_visual.scale = Vector2.ONE * 0.90
	if _sfx_bank != null:
		_sfx_bank.play_callout_chime(0)
	_callout_tween = create_tween()
	_callout_tween.set_parallel(true)
	_callout_tween.tween_property(
		_callout_label, "scale", Vector2.ONE, PLANET_UNLOCK_CALLOUT_DURATION * 0.45
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_planet_callout_visual,
		"scale",
		Vector2.ONE,
		PLANET_UNLOCK_CALLOUT_DURATION * 0.45
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label,
		"position",
		_callout_base_position + Vector2.UP * CALLOUT_RISE_DISTANCE,
		PLANET_UNLOCK_CALLOUT_DURATION * 0.72
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_planet_callout_visual,
		"position",
		_planet_callout_base_position + Vector2.UP * CALLOUT_RISE_DISTANCE,
		PLANET_UNLOCK_CALLOUT_DURATION * 0.72
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label, "modulate:a", 0.0, 0.25
	).set_delay(PLANET_UNLOCK_CALLOUT_DURATION - 0.25)
	_callout_tween.tween_property(
		_planet_callout_visual, "modulate:a", 0.0, 0.25
	).set_delay(PLANET_UNLOCK_CALLOUT_DURATION - 0.25)
	_callout_tween.chain().tween_callback(_complete_callout)


func _on_jelly_tap_effect_unlocked(color_index: int) -> void:
	if not JELLY_NAMES.has(color_index):
		return
	_jelly_tap_effect_history.append(color_index)
	if not Config.data.fx_callouts_enabled:
		return
	_pending_jelly_tap_effects.append(color_index)


func _show_next_jelly_tap_effect() -> void:
	if (
		_pending_jelly_tap_effects.is_empty()
		or _callout_label.visible
		or _defer_jelly_tap_effect_until_next_wait
		or _turn_manager == null
		or _turn_manager.state != TurnManager.State.WAITING_INPUT
	):
		return
	_show_jelly_tap_effect(_pending_jelly_tap_effects.pop_front())


func _jelly_tap_effect_callout_text(color_index: int) -> String:
	var color_name: String = str(JELLY_NAMES.get(color_index, "젤리"))
	var minimum_level: int = Config.data.jelly_tap_blast_min_level
	var tap_effect: GameConfig.JellyTapEffect = Config.data.jelly_tap_effect_for_color(
		color_index
	)
	if tap_effect == GameConfig.JellyTapEffect.GROW:
		return "%s L%d: 작은 %s %d개면 성장" % [
			color_name,
			minimum_level,
			color_name,
			Config.data.jelly_tap_grow_min_clean,
		]
	var effect_name: String = str(JELLY_TAP_EFFECT_NAMES.get(tap_effect, "청소"))
	if Config.data.jelly_tap_clean_zone_rule:
		var clean_condition: String = ""
		match tap_effect:
			GameConfig.JellyTapEffect.BOMB:
				clean_condition = "주변"
			GameConfig.JellyTapEffect.QUAKE:
				clean_condition = "바닥 %s" % color_name
			GameConfig.JellyTapEffect.REST:
				if Config.data.jelly_tap_rest_clean_count > 0:
					return "%s L%d: %s · 위쪽 %s L%d %d개 청소" % [
						color_name,
						minimum_level,
						effect_name,
						color_name,
						Config.data.jelly_tap_clean_max_level,
						Config.data.jelly_tap_rest_clean_count,
					]
				clean_condition = "입구 쪽 %s" % color_name
			GameConfig.JellyTapEffect.MAGNET:
				clean_condition = "끌린 %s" % color_name
		if not clean_condition.is_empty():
			return "%s L%d: %s · %s L%d 청소" % [
				color_name,
				minimum_level,
				effect_name,
				clean_condition,
				Config.data.jelly_tap_clean_max_level,
			]
	return "%s L%d: 터치하면 %s" % [color_name, minimum_level, effect_name]


func _show_jelly_tap_effect(color_index: int) -> void:
	_apply_responsive_layout()
	_showing_jelly_tap_effect = true
	if _callout_tween != null and _callout_tween.is_valid():
		_callout_tween.kill()
	_stop_sparkles(_callout_sparkles)
	_planet_callout_visual.visible = false
	var callout_text: String = _jelly_tap_effect_callout_text(color_index)
	_callout_label.text = callout_text
	_fit_callout_font_to_layout()
	_callout_label.add_theme_color_override(
		"font_color", B_TEXT_COLOR
	)
	_callout_label.add_theme_color_override(
		"font_outline_color", Color.WHITE
	)
	_callout_label.add_theme_color_override("font_shadow_color", B_DEPTH_COLOR)
	_apply_callout_edge_metrics()
	_callout_label.visible = true
	_callout_label.modulate = Color.WHITE
	_callout_label.position = _callout_base_position
	_callout_label.scale = Vector2.ONE * 0.90
	_callout_tween = create_tween()
	_callout_tween.set_parallel(true)
	_callout_tween.tween_property(
		_callout_label, "scale", Vector2.ONE, PLANET_UNLOCK_CALLOUT_DURATION * 0.45
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label,
		"position",
		_callout_base_position + Vector2.UP * CALLOUT_RISE_DISTANCE,
		PLANET_UNLOCK_CALLOUT_DURATION * 0.72
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(
		_callout_label, "modulate:a", 0.0, 0.25
	).set_delay(PLANET_UNLOCK_CALLOUT_DURATION - 0.25)
	_callout_tween.chain().tween_callback(_complete_callout)


func _layout_planet_callout_visual(text: String) -> void:
	var font: Font = _callout_label.get_theme_font("font")
	var font_size: int = _callout_label.get_theme_font_size("font_size")
	var text_width: float = font.get_string_size(
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_size
	).x
	var radius: float = Config.data.radius_for_level(PLANET_UNLOCK_ORB_LEVEL)
	_planet_callout_base_position = Vector2(
		_callout_label.position.x + (_callout_label.size.x - text_width) * 0.5
		- radius - PREVIEW_GAP,
		_callout_label.position.y + _callout_label.size.y * 0.5
	)
	_planet_callout_visual.position = _planet_callout_base_position


func _complete_callout() -> void:
	_hide_callout_label()
	_callout_tween = null
	if not _pending_planet_unlocks.is_empty():
		call_deferred("_show_next_planet_unlock")
	elif not _pending_jelly_tap_effects.is_empty():
		call_deferred("_show_next_jelly_tap_effect")
	elif _timed_jelly_callout_pending:
		call_deferred("_show_next_timed_jelly_callout")
	elif _timed_stone_callout_pending:
		call_deferred("_show_next_timed_stone_callout")


func _on_timed_jelly_placed(turns: int, bonus_levels: int) -> void:
	if _timed_jelly_callout_seen:
		return
	_timed_jelly_callout_seen = true
	if not Config.data.fx_callouts_enabled:
		return
	_timed_jelly_callout_pending = true
	_timed_jelly_callout_turns = turns
	_timed_jelly_callout_bonus = bonus_levels
	if not _callout_label.visible:
		_show_next_timed_jelly_callout(turns, bonus_levels)


func _show_next_timed_jelly_callout(
	turns: int = -1,
	bonus_levels: int = -1
) -> void:
	if (
		not _timed_jelly_callout_pending
		or _callout_label.visible
		or not _pending_planet_unlocks.is_empty()
		or not _pending_jelly_tap_effects.is_empty()
	):
		return
	_timed_jelly_callout_pending = false
	var placed_turns: int = _timed_jelly_callout_turns if turns < 0 else turns
	var placed_bonus: int = _timed_jelly_callout_bonus if bonus_levels < 0 else bonus_levels
	var configured_turns: int = Config.data.jelly_timed_turns if placed_turns < 0 else placed_turns
	var configured_bonus: int = (
		Config.data.jelly_timed_bonus_levels if placed_bonus < 0 else placed_bonus
	)
	var bonus_text: String = (
		"한 단계 더" if configured_bonus == 1 else "%d단계 더" % configured_bonus
	)
	var text: String = "시한 젤리: %d턴 안에 합치면 %s" % [
		configured_turns,
		bonus_text,
	]
	_timed_jelly_callout_history.append(text)
	_show_callout(text, 0, true)


func _on_timed_stone_created(turns: int) -> void:
	if _timed_stone_callout_seen:
		return
	_timed_stone_callout_seen = true
	if not Config.data.fx_callouts_enabled:
		return
	_timed_stone_callout_pending = true
	if not _callout_label.visible:
		_show_next_timed_stone_callout(turns)


func _show_next_timed_stone_callout(turns: int = -1) -> void:
	if (
		not _timed_stone_callout_pending
		or _callout_label.visible
		or not _pending_planet_unlocks.is_empty()
		or not _pending_jelly_tap_effects.is_empty()
		or _timed_jelly_callout_pending
	):
		return
	_timed_stone_callout_pending = false
	var text: String = ""
	match Config.data.jelly_timed_fail_mode:
		1:
			text = "회색 공: 폭발로만 깰 수 있음"
		2:
			text = "굳은 젤리: 폭발로만 깰 수 있음"
		_:
			var configured_turns: int = (
				Config.data.jelly_timed_stone_turns if turns < 0 else turns
			)
			text = "굳은 젤리: %d턴 동안 합칠 수 없음" % configured_turns
	_timed_stone_callout_history.append(text)
	_show_callout(text, 0, true)


func _show_callout_sparkles(stage_index: int, duration: float) -> void:
	var center: Vector2 = _callout_label.position + _callout_label.size * 0.5
	var horizontal_span: float = minf(_callout_label.size.x * 0.27, 270.0)
	var vertical_span: float = maxf(_callout_label.size.y * 0.28, 12.0)
	var offsets: Array[Vector2] = [
		Vector2(-horizontal_span, -vertical_span * 0.50),
		Vector2(-horizontal_span * 0.54, vertical_span * 0.82),
		Vector2(horizontal_span * 0.07, -vertical_span),
		Vector2(horizontal_span * 0.61, vertical_span * 0.74),
		Vector2(horizontal_span, -vertical_span * 0.34),
	]
	var count: int = 5 if stage_index >= 4 else 3
	for index: int in range(count):
		var turns: float = 1.0 if stage_index >= 4 else 0.0
		var end_offset: Vector2 = offsets[index] * (1.38 if stage_index >= 4 else 1.10)
		end_offset.x = clampf(end_offset.x, -horizontal_span, horizontal_span)
		end_offset.y = clampf(end_offset.y, -vertical_span, vertical_span)
		_callout_sparkles[index].play(
			center,
			[Color("#FFD75E"), Color("#FF8FB0"), Color.WHITE][index % 3],
			duration,
			offsets[index],
			end_offset,
			turns,
			14.0 + float(index % 2) * 3.0
		)


func _stop_sparkles(sparkles: Array[CosmicSparkle]) -> void:
	for sparkle: CosmicSparkle in sparkles:
		sparkle.stop()


func _reset_callout_tracking() -> void:
	_callout_seen.clear()
	_callout_history.clear()
	_planet_unlock_seen.clear()
	_planet_unlock_history.clear()
	_pending_planet_unlocks.clear()
	_jelly_tap_effect_history.clear()
	_pending_jelly_tap_effects.clear()
	_timed_jelly_callout_seen = false
	_timed_jelly_callout_pending = false
	_timed_jelly_callout_turns = -1
	_timed_jelly_callout_bonus = -1
	_timed_jelly_callout_history.clear()
	_timed_stone_callout_seen = false
	_timed_stone_callout_pending = false
	_timed_stone_callout_history.clear()
	_showing_jelly_tap_effect = false
	_defer_jelly_tap_effect_until_next_wait = false
	_preview_unlock_seen.clear()
	_preview_unlock_flash_history.clear()
	_hide_callout_visuals()


func _hide_callout_visuals() -> void:
	_hide_callout_label()


func _hide_callout_label() -> void:
	_showing_jelly_tap_effect = false
	_callout_label.visible = false
	_callout_label.scale = Vector2.ONE
	_callout_label.position = _callout_base_position
	_planet_callout_visual.visible = false
	_planet_callout_visual.scale = Vector2.ONE
	_planet_callout_visual.position = _planet_callout_base_position
	_stop_sparkles(_callout_sparkles)


func callout_history() -> Array[int]:
	return _callout_history.duplicate()


func planet_unlock_history() -> Array[int]:
	return _planet_unlock_history.duplicate()


func jelly_tap_effect_history() -> Array[int]:
	return _jelly_tap_effect_history.duplicate()


func preview_unlock_flash_history() -> Array[int]:
	return _preview_unlock_flash_history.duplicate()


func timed_jelly_callout_history() -> Array[String]:
	return _timed_jelly_callout_history.duplicate()


func timed_stone_callout_history() -> Array[String]:
	return _timed_stone_callout_history.duplicate()


func active_ui_sparkle_count() -> int:
	return CosmicSparkle.visible_count(get_tree())


func _on_sound_pressed() -> void:
	if _sfx_bank != null:
		_sfx_bank.toggle_mute()


func _on_mute_changed(muted: bool) -> void:
	_sound_button.text = ""
	_sound_button.icon = SPEAKER_OFF_ICON if muted else SPEAKER_ON_ICON
	_sound_button.tooltip_text = "소리 켜기" if muted else "소리 끄기"
