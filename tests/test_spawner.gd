extends TestCase


func test_aim_rain_count_and_clamped_spawn_position() -> void:
	var spawner: Spawner = Spawner.new()
	for turn_index: int in [4, 5, 10, 25, 26, 30, 101, 105]:
		var expected: Dictionary = {4: 0, 5: 2, 10: 2, 25: 2, 26: 0, 30: 3, 101: 0, 105: 6}
		assert_eq(spawner.aim_rain_count(turn_index), expected[turn_index], "rain count at turn %d" % turn_index)
	var line: Dictionary = {"origin": Vector2(0, -100), "axis": Vector2.RIGHT, "extent": 80.0}
	assert_eq(Spawner.aimed_spawn_position(line, Vector2(120, 20)), Vector2(80, -100), "aim clamps to line")
	assert_eq(Spawner.aimed_spawn_position(line, Vector2(INF, INF)), Vector2(0, -100), "keyboard centers aim")
	spawner.free()


func test_aim_batch_has_one_player_and_rain_with_timed_first() -> void:
	var original_mode: GameConfig.GameMode = Config.data.game_mode
	var original_aim: bool = Config.data.jelly_aim_enabled
	Config.data.game_mode = GameConfig.GameMode.JELLY
	Config.data.jelly_aim_enabled = true
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(111)
	var normal: Array[Dictionary] = spawner._draw_batch(4)
	var rain: Array[Dictionary] = spawner._draw_batch(5)
	var timed: Array[Dictionary] = spawner._draw_batch(20)
	assert_eq(normal.size(), 1, "ordinary turn has one player jelly")
	assert_eq(rain.size(), 3, "fifth turn has player and two rain jellies")
	assert_true(int(normal[0]["level"]) in [1, 2, 3, 4], "player level is L1 to L4")
	for index: int in range(1, rain.size()):
		assert_eq(rain[index]["level"], 1, "rain jellies are L1")
	assert_true(bool(timed[0].get("timed", false)), "first jelly becomes timed")
	spawner.free()
	Config.data.game_mode = original_mode
	Config.data.jelly_aim_enabled = original_aim


func test_aim_seeded_player_level_distribution() -> void:
	var original_mode: GameConfig.GameMode = Config.data.game_mode
	var original_aim: bool = Config.data.jelly_aim_enabled
	Config.data.game_mode = GameConfig.GameMode.JELLY
	Config.data.jelly_aim_enabled = true
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(169)
	var counts: Array[int] = [0, 0, 0, 0]
	for index: int in range(4000):
		var batch: Array[Dictionary] = spawner._draw_batch(1)
		counts[int(batch[0]["level"]) - 1] += 1
	for level_index: int in range(4):
		assert_near(float(counts[level_index]) / 4000.0, Config.data.jelly_aim_level_weights[level_index], 0.03, "seeded level %d distribution" % (level_index + 1))
	spawner.free()
	Config.data.jelly_aim_enabled = original_aim
	Config.data.game_mode = original_mode

const BOARD_SCENE: PackedScene = preload("res://scenes/Board.tscn")
const SEQUENCE_COUNT: int = 50
const DISTRIBUTION_COUNT: int = 10000
const DISTRIBUTION_TOLERANCE: float = 0.02
const LEGACY_SEQUENCE_TOLERANCE: float = 1.0e-9


func test_turn_sequence_matches_six_color_baseline_for_three_seeds() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var expected_by_seed: Dictionary = {
		101: [
			[1, 3, 0.391725897789],
			[1, 1, 0.46784633398056],
			[1, 3, 0.41243773698807],
			[1, 2, 0.08886755257845],
			[1, 0, 0.40030378103256],
			[1, 2, 0.18263983726501],
			[1, 2, 0.32996472716331],
			[1, 2, 0.04768922179937],
		],
		777: [
			[1, 0, 0.80851691961288],
			[1, 5, 0.75154829025269],
			[1, 0, 0.9190845489502],
			[1, 2, 0.16851322352886],
			[1, 4, 0.45896261930466],
			[1, 3, 0.65874481201172],
			[1, 4, 0.17010578513145],
			[2, 0, 0.87970560789108],
		],
		4242: [
			[1, 5, 0.31177765130997],
			[1, 0, 0.31287559866905],
			[1, 3, 0.48825904726982],
			[1, 1, 0.06588395684958],
			[1, 2, 0.20683698356152],
			[1, 1, 0.91876804828644],
			[1, 5, 0.10133952647448],
			[1, 1, 0.609992146492],
		],
	}
	for seed_value: Variant in expected_by_seed:
		var seed: int = int(seed_value)
		var actual: Array[Dictionary] = _draw_sequence(
			seed,
			8,
			GameConfig.SpawnPositionMode.RANDOM
		)
		var expected: Array = expected_by_seed[seed] as Array
		for index: int in range(expected.size()):
			var item: Array = expected[index] as Array
			assert_eq(actual[index]["level"], item[0], "seed %d level %d" % [seed, index])
			assert_eq(actual[index]["color"], item[1], "seed %d color %d" % [seed, index])
			assert_near(
				float(actual[index]["t"]),
				float(item[2]),
				LEGACY_SEQUENCE_TOLERANCE,
				"seed %d position %d" % [seed, index]
			)
	_restore_spawn_config(snapshot)


func test_same_seed_produces_identical_fifty_item_sequence() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var first: Array[Dictionary] = _draw_sequence(
		1234,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.RANDOM
	)
	var second: Array[Dictionary] = _draw_sequence(
		1234,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.RANDOM
	)
	assert_eq(first, second, "same seed level, color, and position sequence")
	_restore_spawn_config(snapshot)


func test_different_seeds_produce_different_sequence() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var first: Array[Dictionary] = _draw_sequence(
		1234,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.RANDOM
	)
	var second: Array[Dictionary] = _draw_sequence(
		1235,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.RANDOM
	)
	assert_true(first != second, "different seeds must diverge")
	_restore_spawn_config(snapshot)


func test_weighted_distribution_matches_config() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(42)
	var level_one_count: int = 0
	var color_counts: Array[int] = []
	color_counts.resize(Config.data.spawn_color_weights.size())
	color_counts.fill(0)
	for _index: int in range(DISTRIBUTION_COUNT):
		var candidate: Dictionary = spawner._draw_candidate()
		if int(candidate["level"]) == 1:
			level_one_count += 1
		color_counts[int(candidate["color"])] += 1

	var level_one_ratio: float = float(level_one_count) / float(DISTRIBUTION_COUNT)
	assert_near(level_one_ratio, 0.9, DISTRIBUTION_TOLERANCE, "level 1 ratio")
	var total_color_weight: float = 0.0
	for weight: float in Config.data.spawn_color_weights:
		total_color_weight += weight
	for color: int in range(color_counts.size()):
		var color_ratio: float = float(color_counts[color]) / float(DISTRIBUTION_COUNT)
		assert_near(
			color_ratio,
			Config.data.spawn_color_weights[color] / total_color_weight,
			DISTRIBUTION_TOLERANCE,
			"color %d ratio" % color
		)
	for color: int in range(color_counts.size()):
		assert_true(color_counts[color] > 0, "TURN spawns color %d" % color)
	print("TURN Spawner distribution: level1=%.4f colors=%s" % [level_one_ratio, str(color_counts)])
	spawner.free()
	_restore_spawn_config(snapshot)


func test_center_mode_consumes_position_and_preserves_item_sequence() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var random_sequence: Array[Dictionary] = _draw_sequence(
		1234,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.RANDOM
	)
	var center_sequence: Array[Dictionary] = _draw_sequence(
		1234,
		SEQUENCE_COUNT,
		GameConfig.SpawnPositionMode.CENTER
	)
	for index: int in range(SEQUENCE_COUNT):
		assert_eq(
			random_sequence[index]["level"],
			center_sequence[index]["level"],
			"level at index %d" % index
		)
		assert_eq(
			random_sequence[index]["color"],
			center_sequence[index]["color"],
			"color at index %d" % index
		)
	_restore_spawn_config(snapshot)


func test_zero_seed_randomizes_and_reports_actual_seed() -> void:
	var spawner: Spawner = Spawner.new()
	var actual_seed: int = spawner.init_rng(0)
	assert_true(actual_seed >= 1, "randomized seed must be positive")
	assert_true(
		actual_seed <= Spawner.MAX_DISPLAY_SEED,
		"randomized seed fits the displayed replay range"
	)
	assert_eq(spawner.seed_used, actual_seed, "reported seed")
	var random_sequence: Array[Dictionary] = []
	for _index: int in range(12):
		random_sequence.append(spawner._draw_candidate())
	var replay: Spawner = Spawner.new()
	assert_eq(replay.init_rng(actual_seed), actual_seed, "displayed seed is reusable")
	var replay_sequence: Array[Dictionary] = []
	for _index: int in range(12):
		replay_sequence.append(replay._draw_candidate())
	assert_eq(replay_sequence, random_sequence, "displayed seed reproduces generated candidates")
	spawner.free()
	replay.free()


func test_count_two_batch_sequence_matches_continuous_count_one_sequence() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.spawn_level_costs = PackedInt32Array([1, 1])
	var count_one: Array[Dictionary] = _draw_batched_sequence(2468, 1, 6)
	var count_two: Array[Dictionary] = _draw_batched_sequence(2468, 2, 3)
	assert_eq(count_two, count_one, "count 2 preserves level, color, t RNG order")
	_restore_spawn_config(snapshot)


func test_ramp_draws_next_turn_batch_sizes_at_boundaries() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 20
	Config.data.spawn_count_max = 0
	Config.data.spawn_level_costs = PackedInt32Array([1, 1])
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(8642)
	var expected: Dictionary = {
		1: 1,
		20: 1,
		21: 2,
		40: 2,
		41: 3,
	}
	for turn_value: Variant in expected:
		var turn_index: int = int(turn_value)
		assert_eq(
			spawner._draw_batch(turn_index).size(),
			int(expected[turn_index]),
			"batch size at turn %d" % turn_index
		)
	spawner.free()
	_restore_spawn_config(snapshot)


func test_ten_turn_ramp_caps_at_configured_four_and_three() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 10
	Config.data.spawn_count_max = 4
	var expected: Dictionary = {
		30: 3,
		31: 4,
		40: 4,
		41: 4,
		100: 4,
	}
	for turn_value: Variant in expected:
		var turn_index: int = int(turn_value)
		assert_eq(
			Config.data.spawn_count_for_turn(turn_index),
			int(expected[turn_index]),
			"four-cap batch size at turn %d" % turn_index
		)
	Config.data.spawn_count_max = 3
	assert_eq(Config.data.spawn_count_for_turn(20), 2, "three-cap stays at two through turn 20")
	assert_eq(Config.data.spawn_count_for_turn(21), 3, "three-cap begins at turn 21")
	assert_eq(Config.data.spawn_count_for_turn(100), 3, "three-cap remains capped")
	_restore_spawn_config(snapshot)


func test_preview_turns_one_keeps_single_next_batch() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.preview_turns = 1
	Config.data.spawn_count_per_turn = 1
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(9753)
	spawner.sync_next_batch_size(1)
	var preview: Array = spawner.peek_preview()
	assert_eq(preview.size(), 1, "single preview batch")
	assert_eq(preview[0], spawner.peek_next(), "single preview matches next batch")
	spawner.free()
	_restore_spawn_config(snapshot)


func test_ramp_preview_batches_use_each_future_turn_number() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.preview_turns = 2
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 20
	Config.data.spawn_count_max = 0
	Config.data.spawn_level_costs = PackedInt32Array([1, 1])
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(8642)
	spawner.sync_next_batch_size(20)
	var first_boundary: Array = spawner.peek_preview()
	assert_eq(first_boundary.size(), 2, "two preview turns")
	assert_eq((first_boundary[0] as Array).size(), 1, "turn 20 preview size")
	assert_eq((first_boundary[1] as Array).size(), 2, "turn 21 preview size")
	spawner.sync_next_batch_size(40)
	var second_boundary: Array = spawner.peek_preview()
	assert_eq((second_boundary[0] as Array).size(), 2, "turn 40 preview size")
	assert_eq((second_boundary[1] as Array).size(), 3, "turn 41 preview size")
	spawner.free()
	_restore_spawn_config(snapshot)


func test_turn_color_preview_uses_target_turn_and_forces_new_color_first() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.preview_turns = 2
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 50
	Config.data.turn_start_colors = 4
	Config.data.turn_color_unlock_turns = [30, 60]
	var spawner := Spawner.new()
	spawner.init_rng(9105)
	spawner.sync_next_batch_size(29)
	var before_unlock: Array = spawner.peek_preview()
	for candidate: Dictionary in before_unlock[0] as Array:
		assert_true(int(candidate["color"]) < 4, "turn 29 only uses starting colors")
	var unlock_batch: Array = before_unlock[1] as Array
	assert_eq(int((unlock_batch[0] as Dictionary)["color"]), 4, "turn 30 first orb is Neptune")
	for candidate: Dictionary in unlock_batch:
		assert_true(int(candidate["color"]) <= 4, "turn 30 excludes Mercury")
	spawner.free()
	var second_spawner := Spawner.new()
	second_spawner.init_rng(9105)
	second_spawner.sync_next_batch_size(59)
	var second_unlock_preview: Array = second_spawner.peek_preview()
	var second_unlock_batch: Array = second_unlock_preview[1] as Array
	assert_eq(
		int((second_unlock_batch[0] as Dictionary)["color"]),
		5,
		"turn 60 first orb is Mercury"
	)
	second_spawner.free()
	_restore_spawn_config(snapshot)


func test_default_spawn_batches_never_draw_fifth_or_sixth_color() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var spawner := Spawner.new()
	spawner.init_rng(9139)
	for turn_index: int in range(1, 601):
		for candidate: Dictionary in spawner._draw_batch(turn_index):
			assert_true(int(candidate["color"]) < 4, "default turn %d stays four-color" % turn_index)
	spawner.free()
	_restore_spawn_config(snapshot)


func test_default_classic_progression_hash() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	var spawner := Spawner.new()
	spawner.init_rng(9200)
	var rows: Array[Dictionary] = []
	for turn_index: int in range(1, 81):
		var candidates: Array[Dictionary] = []
		for candidate: Dictionary in spawner._draw_batch(turn_index):
			candidates.append({
				"color": int(candidate["color"]),
				"level": int(candidate["level"]),
				"t": float(candidate["t"]),
			})
		rows.append({"turn": turn_index, "candidates": candidates})
	var hash_value: String = JSON.stringify(rows).sha256_text()
	print("STAGED_DIFFICULTY_HASH classic=%s" % hash_value)
	assert_eq(
		hash_value,
		"e9fa5d7fd401779fd2f791c986bd4c6584408eef1d0d00e7aa36743fe480f23a",
		"CLASSIC staged progression hash"
	)
	spawner.free()
	Config.data.spawn_count_ramp_turns = 40
	Config.data.turn_start_colors = 6
	Config.data.turn_color_unlock_turns = []
	var legacy_spawner := Spawner.new()
	legacy_spawner.init_rng(9200)
	var legacy_rows: Array[Dictionary] = []
	for turn_index: int in range(1, 81):
		var legacy_candidates: Array[Dictionary] = []
		for candidate: Dictionary in legacy_spawner._draw_batch(turn_index):
			legacy_candidates.append({
				"color": int(candidate["color"]),
				"level": int(candidate["level"]),
				"t": float(candidate["t"]),
			})
		legacy_rows.append({"turn": turn_index, "candidates": legacy_candidates})
	var legacy_hash: String = JSON.stringify(legacy_rows).sha256_text()
	print("STAGED_DIFFICULTY_HASH classic_previous=%s" % legacy_hash)
	assert_true(
		hash_value != legacy_hash,
		"CLASSIC default changed from the six-color schedule"
	)
	legacy_spawner.free()
	_restore_spawn_config(snapshot)


func test_sync_next_batch_size_updates_all_preview_batches() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.preview_turns = 2
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 0
	Config.data.spawn_level_costs = PackedInt32Array([1, 1])
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(6420)
	spawner.sync_next_batch_size(1)
	var before: Array = spawner.peek_preview()
	Config.data.spawn_count_per_turn = 3
	spawner.sync_next_batch_size(1)
	var after: Array = spawner.peek_preview()
	for index: int in range(after.size()):
		assert_eq((after[index] as Array).size(), 3, "expanded batch %d" % index)
		assert_eq(
			(after[index] as Array)[0],
			(before[index] as Array)[0],
			"existing candidate preserved in batch %d" % index
		)
	spawner.free()
	_restore_spawn_config(snapshot)


func test_equal_level_costs_reproduce_previous_candidate_sequence() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.spawn_level_costs = PackedInt32Array([1, 1])
	Config.data.spawn_count_per_turn = 5
	Config.data.spawn_count_ramp_turns = 0
	var batched_spawner := Spawner.new()
	batched_spawner.init_rng(12601)
	var actual: Array[Dictionary] = batched_spawner._draw_batch(1)
	var reference_spawner := Spawner.new()
	reference_spawner.init_rng(12601)
	var expected: Array[Dictionary] = []
	for index: int in range(5):
		expected.append(reference_spawner._draw_candidate_for_turn(1, index == 0))
	assert_eq(actual, expected, "[1, 1] preserves level, color, and position RNG sequence")
	batched_spawner.free()
	reference_spawner.free()
	_restore_spawn_config(snapshot)


func test_weighted_level_cost_batches_fill_exact_budget() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.spawn_count_per_turn = 1
	Config.data.spawn_count_ramp_turns = 10
	Config.data.spawn_count_max = 5
	for costs: PackedInt32Array in [PackedInt32Array([1, 2]), PackedInt32Array([1, 3])]:
		Config.data.spawn_level_costs = costs
		var spawner := Spawner.new()
		spawner.init_rng(12602)
		for turn_index: int in [1, 11, 21, 41, 100]:
			var budget: int = Config.data.spawn_count_for_turn(turn_index)
			var batch: Array[Dictionary] = spawner._draw_batch(turn_index)
			assert_eq(_candidate_batch_cost(batch), budget, "batch cost at turn %d" % turn_index)
			for candidate: Dictionary in batch:
				assert_true(
					Config.data.spawn_cost_for_level(int(candidate["level"])) <= budget,
					"candidate fits turn %d budget" % turn_index
				)
			if budget == 1:
				assert_eq(int(batch[0]["level"]), 1, "budget one permits only L1")
		spawner.free()
	_restore_spawn_config(snapshot)


func test_sync_next_batch_size_shrinks_and_grows_to_exact_budget() -> void:
	var snapshot: Dictionary = _snapshot_spawn_config()
	Config.data.preview_turns = 2
	Config.data.spawn_level_costs = PackedInt32Array([1, 2])
	Config.data.spawn_count_per_turn = 5
	Config.data.spawn_count_ramp_turns = 0
	Config.data.spawn_count_max = 5
	var spawner := Spawner.new()
	spawner.init_rng(12603)
	spawner.sync_next_batch_size(1)
	var initial_preview: Array = spawner.peek_preview()
	for batch: Array in initial_preview:
		assert_eq(_candidate_batch_cost(batch), 5, "initial preview budget")
	Config.data.spawn_count_per_turn = 2
	spawner.sync_next_batch_size(1)
	var shrunk_preview: Array = spawner.peek_preview()
	for batch_index: int in range(shrunk_preview.size()):
		var batch: Array = shrunk_preview[batch_index] as Array
		assert_eq(_candidate_batch_cost(batch), 2, "shrunk preview budget")
		var retained_prefix: Array = (initial_preview[batch_index] as Array).duplicate(true)
		while not retained_prefix.is_empty() and _candidate_batch_cost(retained_prefix) > 2:
			retained_prefix.pop_back()
		for candidate_index: int in range(retained_prefix.size()):
			assert_eq(
				batch[candidate_index],
				retained_prefix[candidate_index],
				"shrink removes only from batch %d end" % batch_index
			)
	Config.data.spawn_count_per_turn = 4
	spawner.sync_next_batch_size(1)
	for batch: Array in spawner.peek_preview():
		assert_eq(_candidate_batch_cost(batch), 4, "grown preview budget")
	spawner.free()
	_restore_spawn_config(snapshot)


func _draw_batched_sequence(seed: int, batch_size: int, batch_count: int) -> Array[Dictionary]:
	Config.data.spawn_count_per_turn = batch_size
	Config.data.spawn_count_ramp_turns = 0
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(seed)
	var sequence: Array[Dictionary] = []
	for _batch_index: int in range(batch_count):
		sequence.append_array(spawner._draw_batch())
	spawner.free()
	return sequence


func _candidate_batch_cost(batch: Array) -> int:
	var total: int = 0
	for candidate: Dictionary in batch:
		total += Config.data.spawn_cost_for_level(int(candidate["level"]))
	return total


func _draw_sequence(seed: int, count: int, mode: GameConfig.SpawnPositionMode) -> Array[Dictionary]:
	Config.data.spawn_position_mode = mode
	var spawner: Spawner = Spawner.new()
	spawner.init_rng(seed)
	var sequence: Array[Dictionary] = []
	for _index: int in range(count):
		sequence.append(spawner._draw_candidate())
	spawner.free()
	return sequence


func _snapshot_spawn_config() -> Dictionary:
	return {
		"spawn_level_weights": Config.data.spawn_level_weights.duplicate(),
		"spawn_level_costs": Config.data.spawn_level_costs.duplicate(),
		"spawn_color_weights": Config.data.spawn_color_weights.duplicate(),
		"spawn_position_mode": Config.data.spawn_position_mode,
		"spawn_count_per_turn": Config.data.spawn_count_per_turn,
		"preview_turns": Config.data.preview_turns,
		"spawn_count_ramp_turns": Config.data.spawn_count_ramp_turns,
		"spawn_count_max": Config.data.spawn_count_max,
		"turn_start_colors": Config.data.turn_start_colors,
		"turn_color_unlock_turns": Config.data.turn_color_unlock_turns.duplicate(),
	}


func _restore_spawn_config(snapshot: Dictionary) -> void:
	Config.data.spawn_level_weights = snapshot["spawn_level_weights"] as PackedFloat32Array
	Config.data.spawn_level_costs = snapshot["spawn_level_costs"] as PackedInt32Array
	Config.data.spawn_color_weights = snapshot["spawn_color_weights"] as PackedFloat32Array
	Config.data.spawn_position_mode = int(snapshot["spawn_position_mode"]) as GameConfig.SpawnPositionMode
	Config.data.spawn_count_per_turn = int(snapshot["spawn_count_per_turn"])
	Config.data.preview_turns = int(snapshot["preview_turns"])
	Config.data.spawn_count_ramp_turns = int(snapshot["spawn_count_ramp_turns"])
	Config.data.spawn_count_max = int(snapshot["spawn_count_max"])
	Config.data.turn_start_colors = int(snapshot["turn_start_colors"])
	Config.data.turn_color_unlock_turns.assign(snapshot["turn_color_unlock_turns"])
