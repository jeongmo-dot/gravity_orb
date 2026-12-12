extends Node

signal swipe(direction: Vector2i)
signal aim_drag_changed(start: Vector2, direction: Vector2i)
signal swipe_rejected(direction: Vector2i)
signal tap_released(position: Vector2)
signal restart_requested
signal debug_toggle_hud
signal debug_cycle_annihilation_rule
signal debug_cycle_spawn_count
signal debug_toggle_game_mode
signal debug_toggle_sfx_mute

enum PointerSource { NONE, MOUSE, TOUCH }

var _locked: bool = false
var _active_source: PointerSource = PointerSource.NONE
var _start_position: Vector2 = Vector2.ZERO
var _started_locked: bool = false
var _accept_release_after_unlock: bool = false
var last_swipe_start: Vector2 = Vector2(INF, INF)


func set_locked(locked: bool) -> void:
	_locked = locked
	if locked:
		aim_drag_changed.emit(_start_position, Vector2i.ZERO)


func is_locked() -> bool:
	return _locked


func set_accept_release_after_unlock(enabled: bool) -> void:
	_accept_release_after_unlock = enabled


func _unhandled_input(event: InputEvent) -> void:
	_handle_event(event)


func _handle_event(event: InputEvent) -> void:
	if _handle_keyboard(event):
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
	elif event is InputEventMouseMotion and _active_source == PointerSource.MOUSE:
		_update_pointer_drag((event as InputEventMouseMotion).position)
	elif event is InputEventScreenDrag and _active_source == PointerSource.TOUCH and (event as InputEventScreenDrag).index == 0:
		_update_pointer_drag((event as InputEventScreenDrag).position)


func _update_pointer_drag(position: Vector2) -> void:
	var direction: Vector2i = Vector2i.ZERO
	if not _locked and not _started_locked:
		direction = SwipeDetector.classify(position - _start_position, Config.data.swipe_min_distance, Config.data.swipe_dominance_ratio)
	aim_drag_changed.emit(_start_position, direction)


func _handle_keyboard(event: InputEvent) -> bool:
	if event.is_action_pressed(&"restart", false):
		restart_requested.emit()
		return true
	# TEMP(M8): M9 디버그 패널이 이 토글을 대체할 때 제거한다.
	if OS.is_debug_build() and event.is_action_pressed(&"debug_toggle_hud", false):
		debug_toggle_hud.emit()
		return true
	# TEMP(M6): M9 디버그 패널이 규칙 선택을 대체할 때 제거한다.
	if (
		OS.is_debug_build()
		and event.is_action_pressed(&"debug_cycle_annihilation_rule", false)
	):
		debug_cycle_annihilation_rule.emit()
		return true
	# TEMP(M7): M9 디버그 패널이 생성 수 선택을 대체할 때 제거한다.
	if OS.is_debug_build() and event.is_action_pressed(&"debug_cycle_spawn_count", false):
		debug_cycle_spawn_count.emit()
		return true
	# TEMP(M9): 정식 모드 선택 UI가 생기면 제거한다.
	if OS.is_debug_build() and event.is_action_pressed(&"debug_toggle_game_mode", false):
		debug_toggle_game_mode.emit()
		return true
	# TEMP(M8): M9 설정 화면이 SFX 음소거를 대체할 때 제거한다.
	if OS.is_debug_build() and event.is_action_pressed(&"debug_toggle_sfx_mute", false):
		debug_toggle_sfx_mute.emit()
		return true
	var direction: Vector2i = _direction_from_event(event)
	if direction == Vector2i.ZERO:
		return false
	if _locked:
		swipe_rejected.emit(direction)
		return true
	last_swipe_start = Vector2(INF, INF)
	swipe.emit(direction)
	return true


func _direction_from_event(event: InputEvent) -> Vector2i:
	if event.is_action_pressed(&"gravity_up", false):
		return Vector2i.UP
	if event.is_action_pressed(&"gravity_down", false):
		return Vector2i.DOWN
	if event.is_action_pressed(&"gravity_left", false):
		return Vector2i.LEFT
	if event.is_action_pressed(&"gravity_right", false):
		return Vector2i.RIGHT
	return Vector2i.ZERO


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		_begin_pointer_gesture(PointerSource.MOUSE, event.position)
	else:
		_end_pointer_gesture(PointerSource.MOUSE, event.position)


func _handle_screen_touch(event: InputEventScreenTouch) -> void:
	if event.index != 0:
		return
	if event.pressed:
		_begin_pointer_gesture(PointerSource.TOUCH, event.position)
	else:
		_end_pointer_gesture(PointerSource.TOUCH, event.position)


func _begin_pointer_gesture(source: PointerSource, position: Vector2) -> void:
	if _active_source != PointerSource.NONE:
		return
	_active_source = source
	_start_position = position
	_started_locked = _locked


func _end_pointer_gesture(source: PointerSource, position: Vector2) -> void:
	if _active_source != source:
		return
	aim_drag_changed.emit(_start_position, Vector2i.ZERO)

	var delta: Vector2 = position - _start_position
	var gesture_start: Vector2 = _start_position
	var started_locked: bool = _started_locked
	_active_source = PointerSource.NONE
	_start_position = Vector2.ZERO
	_started_locked = false

	var direction: Vector2i = SwipeDetector.classify(
		delta,
		Config.data.swipe_min_distance,
		Config.data.swipe_dominance_ratio
	)
	if direction == Vector2i.ZERO:
		if not _locked and not started_locked:
			tap_released.emit(position)
		return
	if _locked or (started_locked and not _accept_release_after_unlock):
		swipe_rejected.emit(direction)
		return
	last_swipe_start = gesture_start
	swipe.emit(direction)
