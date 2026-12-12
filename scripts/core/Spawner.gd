class_name Spawner
extends Node

signal next_batch_changed(batch: Array[Dictionary])
signal preview_changed(batches: Array)
signal orb_spawned(level: int)

const EFFECT_SEED_SALT: int = 0x25C01A
const BOT_SEED_SALT: int = 0x31B117
const TIMED_SEED_SALT: int = 0x71A1ED
const MAX_DISPLAY_SEED: int = 2147483647

var seed_used: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _effect_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _bot_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _timed_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _preview_batches: Array[Array] = []


func init_rng(seed: int) -> int:
	_preview_batches.clear()
	if seed == 0:
		_rng.randomize()
		seed_used = _rng.randi_range(1, MAX_DISPLAY_SEED)
	else:
		seed_used = _normalize_seed(seed)
	_rng.seed = seed_used
	_effect_rng.seed = seed_used ^ EFFECT_SEED_SALT
	_bot_rng.seed = seed_used ^ BOT_SEED_SALT
	_timed_rng.seed = seed_used ^ TIMED_SEED_SALT
	return seed_used


func _normalize_seed(seed: int) -> int:
	if seed > 0:
		return seed
	var normalized: int = seed & MAX_DISPLAY_SEED
	return normalized if normalized > 0 else 1


func next_shake_direction() -> Vector2:
	var angle: float = _effect_rng.randf_range(-PI, PI)
	return Vector2.from_angle(angle)


func spawn_initial(board: Variant, gravity: Vector2i) -> void:
	board.set_gravity(gravity)
	var colors: Array[int] = []
	for color_index: int in range(Config.data.color_count_for_turn(1)):
		colors.append(color_index)
	for index: int in range(colors.size() - 1, 0, -1):
		var swap_index: int = _rng.randi_range(0, index)
		var color: int = colors[index]
		colors[index] = colors[swap_index]
		colors[swap_index] = color
	var count: int = colors.size()
	var half: float = board.half_size()
	for index: int in range(count):
		var level: int = 1
		var radius: float = Config.data.radius_for_level(level)
		var fraction: float = float(index + 1) / float(count + 1)
		var position: Vector2 = Vector2(
			lerpf(-half, half, fraction),
			half - radius - Config.data.spawn_margin
		)
		var orb: Variant = board.spawn_orb(colors[index], level, position)
		orb.exit_ghost_state()
		orb_spawned.emit(level)
	_sync_preview_count(1)
	_publish_preview()


func try_spawn(board: Variant, gravity: Vector2i, turn_index: int = 1, aim_position: Vector2 = Vector2(INF, INF)) -> Array:
	_sync_preview_count(turn_index)
	var next_batch: Array = _preview_batches[0]

	var spawned: Array = []
	var placed: Array[Dictionary] = []
	for candidate_index: int in range(next_batch.size()):
		var candidate: Dictionary = next_batch[candidate_index] as Dictionary
		var timed: bool = bool(candidate.get("timed", false))
		var level: int = (
			Config.data.jelly_timed_level if timed else int(candidate["level"])
		)
		var radius: float = Config.data.radius_for_level(level)
		var line: Dictionary = board.spawn_line(gravity, radius)
		var offset: float = 0.0
		if Config.data.spawn_position_mode == GameConfig.SpawnPositionMode.RANDOM:
			offset = lerpf(
				-float(line["extent"]),
				float(line["extent"]),
				float(candidate["t"])
			)
		var preferred_position: Vector2 = (
			line["origin"] as Vector2
			+ (line["axis"] as Vector2) * offset
		)
		if _aim_enabled() and candidate_index == 0:
			preferred_position = aimed_spawn_position(line, aim_position)
		var slot: Dictionary = board.find_free_spawn_slot(
			gravity,
			radius,
			placed,
			preferred_position
		)
		var has_free_slot: bool = bool(slot["found"])
		var position: Vector2 = (
			slot["position"] as Vector2
			if has_free_slot
			else preferred_position
		)
		var orb: Variant = board.spawn_orb(
			int(candidate["color"]),
			level,
			position,
			Vector2.ZERO,
			0
		)
		if has_free_slot:
			placed.append({"position": position, "radius": radius})
		else:
			orb.enter_entrance_wait(preferred_position, gravity)
		if timed:
			orb.set_timed(int(candidate["timed_turns"]), turn_index)
		spawned.append(orb)
		orb_spawned.emit(level)
	_preview_batches.pop_front()
	_sync_preview_count(turn_index + 1)
	_publish_preview()
	return spawned


func peek_next() -> Array[Dictionary]:
	if _preview_batches.is_empty():
		return []
	return _public_batch(_preview_batches[0])


func peek_preview() -> Array:
	var result: Array = []
	for batch: Array in _preview_batches:
		result.append(_public_batch(batch))
	return result


func sync_next_batch_size(next_turn_index: int = 1) -> void:
	_sync_preview_count(next_turn_index)
	if _aim_enabled():
		for turn_offset: int in range(_preview_batches.size()):
			var batch: Array = _preview_batches[turn_offset]
			var turn_index: int = next_turn_index + turn_offset
			var desired: int = 1 + aim_rain_count(turn_index)
			while batch.size() > desired:
				batch.pop_back()
			while batch.size() < desired:
				var rain: Dictionary = _draw_candidate_for_turn(turn_index)
				rain["level"] = 1
				batch.append(rain)
			var was_timed: bool = bool((batch[0] as Dictionary).get("timed", false))
			if was_timed != _is_timed_turn(turn_index):
				_apply_timed_marker(batch, turn_index)
		_publish_preview()
		return
	for turn_offset: int in range(_preview_batches.size()):
		var batch: Array = _preview_batches[turn_offset]
		var turn_index: int = next_turn_index + turn_offset
		var target_budget: int = _batch_size_for_index(turn_index)
		while not batch.is_empty() and _batch_cost(batch) > target_budget:
			batch.pop_back()
		var remaining_budget: int = target_budget - _batch_cost(batch)
		while remaining_budget > 0:
			var candidate: Dictionary = _draw_candidate_for_turn(
				turn_index,
				batch.is_empty(),
				remaining_budget
			)
			batch.append(candidate)
			remaining_budget -= Config.data.spawn_cost_for_level(int(candidate["level"]))
		_apply_timed_marker(batch, turn_index)
	_publish_preview()


func _draw_candidate() -> Dictionary:
	var level: int = _rng.rand_weighted(Config.data.spawn_level_weights) + 1
	var color: int = _rng.rand_weighted(Config.data.spawn_color_weights)
	var position_t: float = _rng.randf()
	return {"level": level, "color": color, "t": position_t}


func _draw_candidate_for_turn(
	turn_index: int,
	first_in_batch: bool = false,
	remaining_budget: int = -1
) -> Dictionary:
	var level: int = _draw_level_for_budget(remaining_budget)
	var active_color_count: int = Config.data.color_count_for_turn(turn_index)
	var color_weights: PackedFloat32Array = Config.data.spawn_color_weights
	if active_color_count < color_weights.size():
		color_weights = color_weights.duplicate()
		for color_index: int in range(active_color_count, color_weights.size()):
			color_weights[color_index] = 0.0
	var color: int = _rng.rand_weighted(color_weights)
	var position_t: float = _rng.randf()
	var forced_color: int = Config.data.newly_unlocked_color_for_turn(turn_index)
	if first_in_batch and forced_color >= 0:
		color = forced_color
	return {"level": level, "color": color, "t": position_t}


func _draw_batch(turn_index: int = 1) -> Array[Dictionary]:
	var batch: Array[Dictionary] = []
	if _aim_enabled():
		var player: Dictionary = _draw_candidate_for_turn(turn_index, true)
		player["level"] = _rng.rand_weighted(Config.data.jelly_aim_level_weights) + 1
		batch.append(player)
		for _index: int in range(aim_rain_count(turn_index)):
			var rain: Dictionary = _draw_candidate_for_turn(turn_index)
			rain["level"] = 1
			batch.append(rain)
		_apply_timed_marker(batch, turn_index)
		return batch
	var remaining_budget: int = _batch_size_for_index(turn_index)
	while remaining_budget > 0:
		var candidate: Dictionary = _draw_candidate_for_turn(
			turn_index,
			batch.is_empty(),
			remaining_budget
		)
		batch.append(candidate)
		remaining_budget -= Config.data.spawn_cost_for_level(int(candidate["level"]))
	_apply_timed_marker(batch, turn_index)
	return batch


func _aim_enabled() -> bool:
	return Config.data.game_mode == GameConfig.GameMode.JELLY and Config.data.jelly_aim_enabled


func aim_rain_count(turn_index: int) -> int:
	var first: int = Config.data.jelly_aim_rain_first_turn
	var interval: int = Config.data.jelly_aim_rain_interval_turns
	if interval <= 0 or turn_index < first or (turn_index - first) % interval != 0:
		return 0
	var steps: int = maxi(turn_index - 1, 0) / maxi(Config.data.jelly_aim_rain_count_step_turns, 1)
	return mini(Config.data.jelly_aim_rain_count_start + steps, Config.data.jelly_aim_rain_count_max)


static func aimed_spawn_position(line: Dictionary, aim_position: Vector2) -> Vector2:
	var origin: Vector2 = line["origin"] as Vector2
	var axis: Vector2 = line["axis"] as Vector2
	var extent: float = float(line["extent"])
	if not is_finite(aim_position.x) or not is_finite(aim_position.y):
		return origin
	return origin + axis * clampf((aim_position - origin).dot(axis), -extent, extent)


func _apply_timed_marker(batch: Array, turn_index: int) -> void:
	for candidate: Dictionary in batch:
		candidate.erase("timed")
		candidate.erase("timed_turns")
	if not _is_timed_turn(turn_index) or batch.is_empty():
		return
	var first: Dictionary = batch[0] as Dictionary
	first["timed"] = true
	first["timed_turns"] = _draw_timed_turns(turn_index)


func _draw_timed_turns(turn_index: int) -> int:
	var minimum: int = Config.data.jelly_timed_turns_min
	if minimum <= 0:
		return Config.data.jelly_timed_turns
	var maximum: int = maxi(Config.data.jelly_timed_turns_max, minimum)
	if (
		Config.data.jelly_timed_early_turn_limit > 0
		and turn_index < Config.data.jelly_timed_early_turn_limit
		and Config.data.jelly_timed_early_turns_min > 0
	):
		minimum = Config.data.jelly_timed_early_turns_min
		maximum = maxi(Config.data.jelly_timed_early_turns_max, minimum)
	return _timed_rng.randi_range(minimum, maximum)


func _is_timed_turn(turn_index: int) -> bool:
	if (
		not Config.data.jelly_timed_enabled
		or Config.data.game_mode != GameConfig.GameMode.JELLY
		or Config.data.jelly_timed_interval_turns <= 0
		or turn_index < Config.data.jelly_timed_first_turn
	):
		return false
	return (
		(turn_index - Config.data.jelly_timed_first_turn)
		% Config.data.jelly_timed_interval_turns
	) == 0


func _draw_level_for_budget(remaining_budget: int) -> int:
	var level_weights: PackedFloat32Array = Config.data.spawn_level_weights
	if remaining_budget < 0:
		return _rng.rand_weighted(level_weights) + 1
	var filtered_weights: PackedFloat32Array = level_weights.duplicate()
	var all_levels_fit: bool = true
	var has_eligible_weight: bool = false
	for index: int in range(filtered_weights.size()):
		if Config.data.spawn_cost_for_level(index + 1) > remaining_budget:
			filtered_weights[index] = 0.0
			all_levels_fit = false
		elif filtered_weights[index] > 0.0:
			has_eligible_weight = true
	if all_levels_fit:
		return _rng.rand_weighted(level_weights) + 1
	if has_eligible_weight:
		return _rng.rand_weighted(filtered_weights) + 1
	return 1


func _batch_cost(batch: Array) -> int:
	var total_cost: int = 0
	for candidate: Dictionary in batch:
		total_cost += Config.data.spawn_cost_for_level(int(candidate["level"]))
	return total_cost


func _sync_preview_count(next_turn_index: int) -> void:
	var target_count: int = maxi(Config.data.preview_turns, 1)
	if _preview_batches.size() > target_count:
		_preview_batches.resize(target_count)
	while _preview_batches.size() < target_count:
		var turn_offset: int = _preview_batches.size()
		_preview_batches.append(_draw_batch(next_turn_index + turn_offset))


func _batch_size_for_index(turn_index: int) -> int:
	return maxi(Config.data.spawn_count_for_turn(turn_index), 1)


func _publish_preview() -> void:
	_emit_preview()


func _emit_preview() -> void:
	next_batch_changed.emit(peek_next())
	preview_changed.emit(peek_preview())


func _public_batch(batch: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for candidate: Dictionary in batch:
		var public_candidate: Dictionary = {
			"color": int(candidate["color"]),
			"level": (
				Config.data.jelly_timed_level
				if bool(candidate.get("timed", false))
				else int(candidate["level"])
			),
		}
		if bool(candidate.get("timed", false)):
			public_candidate["timed"] = true
			public_candidate["timed_turns"] = int(candidate["timed_turns"])
		result.append(public_candidate)
	return result
