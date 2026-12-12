extends Node

const BOARD_SCENE: PackedScene = preload("res://scenes/Board3D.tscn")
const RESOLVER_SCRIPT: Script = preload("res://scripts/core/CollisionResolver.gd")
const SPAWNER_SCRIPT: Script = preload("res://scripts/core/Spawner.gd")
const TURN_MANAGER_SCRIPT: Script = preload("res://scripts/core/TurnManager.gd")
const SCORE_MANAGER_SCRIPT: Script = preload("res://scripts/core/ScoreManager.gd")
const TICKS: Array[int] = [60, 120, 240]
const SEEDS: Array[int] = [101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112]
const MAX_TURNS: int = 400
const DETERMINISM_TURNS: int = 120
const WAIT_TIMEOUT_SECONDS: float = 3.5
const DIVERGENCE_SPEED: float = 5000.0
const DIVERGENCE_MARGIN: float = 100.0
const REPORT_PATH: String = "res://artifacts/jolt3d_measurement.json"
const BIN_NAMES: Array[String] = ["0-20", "20-40", "40-60", "60+"]
const DIRECTION_PATTERN: Array[Vector2i] = [
	Vector2i.DOWN,
	Vector2i.RIGHT,
	Vector2i.UP,
	Vector2i.LEFT,
	Vector2i.DOWN,
	Vector2i.LEFT,
	Vector2i.UP,
	Vector2i.RIGHT,
]

var _original_ticks: int = 0
var _had_runner_error: bool = false
var _ticks: Array[int] = []
var _seeds: Array[int] = []
var _max_turns: int = MAX_TURNS
var _determinism_turns: int = DETERMINISM_TURNS
var _report_path: String = REPORT_PATH
var _continuous_cd_enabled: bool = true
var _allow_sleep: bool = false
var _contact_reporting_enabled: bool = true
var _progressive_growth_enabled: bool = false
var _reaction_ghost_enabled: bool = false
var _record_seed_hashes: bool = false
var _scan_pairs_each_frame: bool = false
var _skip_determinism: bool = false
var _turn_progress_enabled: bool = false
var _skill_strategy: String = ""
var _tap_blast_bot_mode: String = "none"
var _jelly_tap_effect_profile: String = "color"
var _measurement_mode: GameConfig.GameMode = GameConfig.GameMode.TURN
var _skill_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _turn_shock_events: Array[Dictionary] = []
var _seed_reactions_by_color: Dictionary = {}
var _seed_max_clear_count: int = 0
var _seed_blast_count: int = 0
var _seed_blast_count_by_level: Dictionary = {}
var _seed_blast_count_by_pair_levels: Dictionary = {}
var _seed_same_level_blast_count_by_level: Dictionary = {}
var _seed_mixed_level_blast_count_by_level: Dictionary = {}
var _seed_blast_moved_ratio_sum_by_level: Dictionary = {}
var _seed_first_blast_turn: int = -1
var _current_measurement_turn: int = 0
var _turn_reaction_count: int = 0
var _turn_merge_count: int = 0
var _turn_blast_count: int = 0
var _turn_tap_blast_count: int = 0
var _turn_tap_split_count: int = 0
var _preview_fixture_serial: int = 0
var _seed_seen_colors: Dictionary = {}
var _seed_merge_count: int = 0
var _seed_absorption_count: int = 0
var _seed_level_seven_creation_count: int = 0
var _seed_level_creation_count_by_level: Dictionary = {}
var _seed_level_up_count: int = 0
var _seed_tap_blast_count: int = 0
var _seed_tap_blast_count_by_level: Dictionary = {}
var _seed_tap_blast_count_by_color: Dictionary = {}
var _seed_tap_clean_count_by_color: Dictionary = {}
var _seed_tap_zero_clean_count_by_color: Dictionary = {}
var _seed_tap_clean_count_total: int = 0
var _seed_tap_clean_count_max: int = 0
var _seed_tap_rest_turn_count: int = 0
var _seed_purple_tap_turns: Dictionary = {}
var _seed_purple_same_turn_blast_count: int = 0
var _seed_blast_reaction_windows: Array[Dictionary] = []
var _seed_score_by_reaction_type: Dictionary = {}
var _seed_spawn_count: int = 0
var _seed_spawn_count_by_level: Dictionary = {}
var _seed_jelly_outline_visible_frames: int = 0
var _seed_jelly_unarmed_outline_visible_frames: int = 0
var _seed_jelly_outline_max_alpha: float = 0.0
var _seed_jelly_visible_mesh_frames: Dictionary = {}
var _seed_timed_stone_ids: Dictionary = {}
var _seed_timed_stone_reaction_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	Config.data.fx_hitstop_enabled = false
	_original_ticks = Engine.physics_ticks_per_second
	_ticks.append_array(TICKS)
	_seeds.append_array(SEEDS)
	_apply_arguments()
	var report: Dictionary = {
		"game_mode": _mode_name(_measurement_mode),
		"engine": Engine.get_version_info(),
		"physics_engine": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"pixels_per_meter": Orb3D.PIXELS_PER_METER,
		"gravity_px_s2": Config.data.gravity_strength,
		"gravity_level_scale": Config.data.gravity_level_scale,
		"gravity_turn_diagonal_time": Config.data.gravity_turn_diagonal_time,
		"orb_friction": Config.data.orb_friction,
		"orb_friction_by_level": Array(Config.data.orb_friction_by_level),
		"wall_friction": Config.data.wall_friction,
		"orb_angular_damp": Config.data.orb_angular_damp,
		"mass_exponent": Config.data.mass_exponent,
		"shock_impulse": Config.data.shock_impulse,
		"shock_radius_factor": Config.data.shock_radius_factor,
		"shock_level_scale": Config.data.shock_level_scale,
		"shock_jackpot_scale": Config.data.shock_jackpot_scale,
		"color_effects_enabled": Config.data.color_effects_enabled,
		"opposite_pairs": Config.data.opposite_pairs.map(
			func(pair: Vector2i) -> Array[int]: return [pair.x, pair.y]
		),
		"shock_color_modes": Array(Config.data.shock_color_modes),
		"shock_color_impulse_scale": Array(Config.data.shock_color_impulse_scale),
		"shock_color_radius_factor": Array(Config.data.shock_color_radius_factor),
		"green_shake_speed": Config.data.green_shake_speed,
		"green_shake_max_speed": Config.data.green_shake_max_speed,
		"blast_enabled": Config.data.blast_enabled,
		"blast_min_level": Config.data.blast_min_level,
		"jelly_blast_min_level": Config.data.jelly_blast_min_level,
		"jelly_blast_requires_same_level": Config.data.jelly_blast_requires_same_level,
		"jelly_blast_pair_top_min_level": Config.data.jelly_blast_pair_top_min_level,
		"jelly_tap_blast_min_level": Config.data.jelly_tap_blast_min_level,
		"jelly_tap_split_level": Config.data.jelly_tap_split_level,
		"jelly_tap_split_count": Config.data.jelly_tap_split_count,
		"jelly_tap_blast_score_factor": Config.data.jelly_tap_blast_score_factor,
		"jelly_tap_blast_uses_turn": Config.data.jelly_tap_blast_uses_turn,
		"jelly_tap_clean_max_level": Config.data.jelly_tap_clean_max_level,
		"jelly_tap_clean_zone_rule": Config.data.jelly_tap_clean_zone_rule,
		"jelly_tap_quake_floor_margin": Config.data.jelly_tap_quake_floor_margin,
		"jelly_tap_rest_clean_count": Config.data.jelly_tap_rest_clean_count,
		"jelly_tap_rest_clean_band_factor": Config.data.jelly_tap_rest_clean_band_factor,
		"jelly_tap_magnet_clean_radius_factor": Config.data.jelly_tap_magnet_clean_radius_factor,
		"jelly_tap_grow_min_clean": Config.data.jelly_tap_grow_min_clean,
		"jelly_tap_effect_profile": _jelly_tap_effect_profile,
		"jelly_tap_effect_modes": Array(Config.data.jelly_tap_effect_modes),
		"jelly_tap_common_push": Config.data.jelly_tap_common_push,
		"jelly_tap_lift_speed": Config.data.jelly_tap_lift_speed,
		"jelly_tap_push_radius_factor": Config.data.jelly_tap_push_radius_factor,
		"jelly_tap_push_speed": Config.data.jelly_tap_push_speed,
		"blast_gravity_pause_time": Config.data.blast_gravity_pause_time,
		"jelly_merge_duration": Config.data.jelly_merge_duration,
		"jelly_merge_level_gap": Config.data.jelly_merge_level_gap,
		"jelly_timed_merge_level_gap": Config.data.jelly_timed_merge_level_gap,
		"jelly_merge_wide_gap_min_level": Config.data.jelly_merge_wide_gap_min_level,
		"blast_push_radius_by_level": Array(Config.data.blast_push_radius_by_level),
		"blast_speed": Config.data.blast_speed,
		"blast_far_factor": Config.data.blast_far_factor,
		"blast_score_factor": Config.data.blast_score_factor,
		"spawn_count_per_turn": Config.data.spawn_count_per_turn,
		"spawn_count_ramp_turns": Config.data.spawn_count_ramp_turns,
		"spawn_count_max": Config.data.spawn_count_max,
		"spawn_level_costs": Array(Config.data.spawn_level_costs),
		"turn_start_colors": Config.data.turn_start_colors,
		"turn_color_unlock_turns": Config.data.turn_color_unlock_turns,
		"preview_turns": Config.data.preview_turns,
		"level_radii_px": Array(Config.data.level_radii),
		"jelly_level_masses": Array(Config.data.jelly_level_masses),
		"orb_max_level": Config.data.orb_max_level,
		"tap_blast_bot_mode": _tap_blast_bot_mode,
		"turn_progress_enabled": _turn_progress_enabled,
		"corrections": {
			"reaction_ghost": _reaction_ghost_enabled,
			"growth": _progressive_growth_enabled,
			"timeout_correction": false,
			"proactive_wall_recovery": false,
			"escape_guard": false,
			"entrance_waiting_rule": true,
		},
		"physics_profile": {
			"contact_reporting": _contact_reporting_enabled,
			"continuous_cd": _continuous_cd_enabled,
			"allow_sleep": _allow_sleep,
		},
		"ticks": [],
	}
	for ticks: int in _ticks:
		Engine.physics_ticks_per_second = ticks
		var tick_report: Dictionary = await _run_tick_suite(ticks)
		report["ticks"].append(tick_report)

	Engine.physics_ticks_per_second = 120
	if _skill_strategy.is_empty():
		report["feel_metrics"] = await _measure_feel_metrics()
		report["determinism"] = (
			{"skipped": true}
			if _skip_determinism
			else await _run_determinism_check(101)
		)
	else:
		report["skill_strategy"] = _skill_strategy
		report["feel_metrics"] = {"skipped": true, "reason": "skill_measurement"}
		report["determinism"] = {"skipped": true, "reason": "skill_measurement"}
	Engine.physics_ticks_per_second = _original_ticks
	_write_report(report)
	print("JOLT3D_REPORT_PATH %s" % _report_path)
	get_tree().quit(1 if _had_runner_error else 0)


func _run_tick_suite(ticks: int) -> Dictionary:
	var bins: Dictionary = _empty_bins()
	var seed_rows: Array[Dictionary] = []
	var physics_ms: Array[float] = []
	var game_over_turns: Array[float] = []
	var game_over_occupancies: Array[float] = []
	var game_over_count: int = 0
	var aborted_count: int = 0
	var ghost_completed_count: int = 0
	var ghost_timeout_count: int = 0
	var ghost_duration_sum: float = 0.0
	var rearrangement_values: Array[float] = []
	var shock_displacements: Dictionary = _empty_shock_displacements()
	for seed: int in _seeds:
		var result: Dictionary = await _run_seed(
			seed,
			_max_turns,
			bins,
			physics_ms,
			_record_seed_hashes,
			rearrangement_values,
			shock_displacements
		)
		seed_rows.append(result)
		if not _skill_strategy.is_empty():
			print(
				"MODE_SKILL_%s strategy=%s seed=%d turns=%d score=%d game_over=%s"
				% [
					_mode_name(_measurement_mode).to_upper(),
					_skill_strategy,
					seed,
					int(result["completed_turns"]),
					int(result["score"]),
					str(result["game_over"]),
				]
			)
		ghost_completed_count += int(result["ghost_completed_count"])
		ghost_timeout_count += int(result["ghost_timeout_count"])
		ghost_duration_sum += float(result["ghost_duration_sum"])
		if bool(result["aborted"]):
			aborted_count += 1
		if bool(result["game_over"]):
			game_over_count += 1
			game_over_turns.append(float(result["completed_turns"]))
			game_over_occupancies.append(float(result["final_occupancy_percent"]))
	var report: Dictionary = {
		"physics_ticks_per_second": ticks,
		"seeds": seed_rows,
		"game_over_count": game_over_count,
		"aborted_count": aborted_count,
		"ghost_completed_count": ghost_completed_count,
		"ghost_timeout_count": ghost_timeout_count,
		"ghost_average_duration": _safe_ratio(ghost_duration_sum, ghost_completed_count),
		"game_over_turn_p50": _percentile(game_over_turns, 0.5),
		"game_over_occupancy_mean_percent": _mean(game_over_occupancies),
		"physics_ms_mean": _mean(physics_ms),
		"physics_ms_p50": _percentile(physics_ms, 0.5),
		"physics_ms_p95": _percentile(physics_ms, 0.95),
		"bins": _finalize_bins(bins),
		"rearrangement_60_plus_mean": _mean(rearrangement_values),
		"rearrangement_60_plus_samples": rearrangement_values.size(),
		"shock_displacement_by_target_level": _finalize_shock_displacements(
			shock_displacements
		),
	}
	print(
		"JOLT3D_TICK ticks=%d game_over=%d/%d aborted=%d turn_p50=%.1f occupancy_mean=%.4f physics_ms_mean=%.5f p95=%.5f" % [
			ticks,
			game_over_count,
			_seeds.size(),
			aborted_count,
			float(report["game_over_turn_p50"]),
			float(report["game_over_occupancy_mean_percent"]),
			float(report["physics_ms_mean"]),
			float(report["physics_ms_p95"]),
		]
	)
	return report


func _run_seed(
	seed: int,
	max_turns: int,
	bins: Dictionary,
	physics_ms: Array[float],
	record_hashes: bool,
	rearrangement_values: Array[float],
	shock_displacements: Dictionary
) -> Dictionary:
	_seed_reactions_by_color = {
		"RED": 0,
		"BLUE": 0,
		"GREEN": 0,
		"YELLOW": 0,
		"PURPLE": 0,
		"CYAN": 0,
	}
	_seed_max_clear_count = 0
	_seed_blast_count = 0
	_seed_blast_count_by_level.clear()
	_seed_blast_count_by_pair_levels.clear()
	_seed_same_level_blast_count_by_level.clear()
	_seed_mixed_level_blast_count_by_level.clear()
	_seed_blast_moved_ratio_sum_by_level.clear()
	_seed_first_blast_turn = -1
	_seed_seen_colors.clear()
	_seed_merge_count = 0
	_seed_absorption_count = 0
	_seed_level_seven_creation_count = 0
	_seed_level_creation_count_by_level.clear()
	_seed_level_up_count = 0
	_seed_tap_blast_count = 0
	_seed_tap_blast_count_by_level.clear()
	_seed_tap_blast_count_by_color.clear()
	_seed_tap_clean_count_by_color.clear()
	_seed_tap_zero_clean_count_by_color.clear()
	_seed_tap_clean_count_total = 0
	_seed_tap_clean_count_max = 0
	_seed_tap_rest_turn_count = 0
	_seed_purple_tap_turns.clear()
	_seed_purple_same_turn_blast_count = 0
	_seed_blast_reaction_windows.clear()
	_seed_score_by_reaction_type = {
		"merge": 0,
		"blast": 0,
		"tap": 0,
		"jackpot": 0,
	}
	_seed_spawn_count = 0
	_seed_spawn_count_by_level.clear()
	_seed_jelly_outline_visible_frames = 0
	_seed_jelly_unarmed_outline_visible_frames = 0
	_seed_jelly_outline_max_alpha = 0.0
	_seed_jelly_visible_mesh_frames.clear()
	_seed_timed_stone_ids.clear()
	_seed_timed_stone_reaction_count = 0
	_current_measurement_turn = 0
	var fixture: Dictionary = await _create_fixture(seed)
	var fixture_root: Node = fixture["root"] as Node
	var board: Board3D = fixture["board"] as Board3D
	var manager: TurnManager = fixture["manager"] as TurnManager
	var score_manager: ScoreManager = fixture["score_manager"] as ScoreManager
	var resolver: CollisionResolver = fixture["resolver"] as CollisionResolver
	_record_seen_colors(board)
	var completed_turns: int = 0
	var aborted: bool = false
	var abort_reason: String = ""
	var hashes: Array[String] = []
	var engine_count_samples: Array[Dictionary] = []
	var turn_performance_samples: Array[Dictionary] = []
	var turn_rows: Array[Dictionary] = []
	var max_active_orbs: int = board.get_orbs().size()
	var max_active_orbs_turn: int = 0
	var max_active_physics_ms_mean: float = 0.0
	var max_active_physics_ms_max: float = 0.0
	var seed_max_pair_end: Dictionary = {"penetration_px": 0.0, "category": "none"}
	var seed_max_pair_end_turn: int = 0
	var seed_max_wall: float = 0.0
	var seed_departures: int = 0
	var entrance_blocked_turns: int = 0
	var blocked_choice_count: int = 0
	var same_direction_input_count: int = 0
	var blocked_direction_game_over: bool = false
	var preview_decision_turns: int = 0
	var preview_fatal_avoidance_turns: int = 0
	var preview_unblocked_spread_sum: float = 0.0
	var preview_score_gain_spreads: Array[float] = []
	var preview_decision_usec_sum: int = 0
	var input_waiting_turn_count: int = 0
	var input_waiting_touching_merge_turn_count: int = 0
	var input_waiting_touching_merge_pair_count_sum: int = 0
	var input_waiting_touching_merge_pair_count_max: int = 0
	_skill_rng.seed = 0x5A110000 + seed * 131 + _skill_strategy.hash()
	var layer_distances: Dictionary = _empty_layer_distances()
	for turn_offset: int in range(max_turns):
		_turn_shock_events.clear()
		_current_measurement_turn = turn_offset + 1
		_turn_reaction_count = 0
		_turn_merge_count = 0
		_turn_blast_count = 0
		_turn_tap_blast_count = 0
		_turn_tap_split_count = 0
		var score_before: int = score_manager.score
		var spawned_before: int = _seed_spawn_count
		var capped_before: int = manager.capped_turn_count
		var tap_turn_orb: Orb3D = null
		if _should_use_tap_blast_bot(manager, board):
			if Config.data.jelly_tap_blast_uses_turn:
				tap_turn_orb = _select_high_level_orb(manager, board)
			else:
				await _use_high_level_orbs_without_turn(manager, board)
		var direction: Vector2i = _next_pattern_direction(turn_offset, manager.gravity)
		var aimed_position: Vector2 = Vector2(INF, INF)
		if tap_turn_orb == null and _skill_strategy in ["ar", "ag"]:
			var aim_decision: Dictionary = _choose_aim_direction(board, manager, _skill_strategy)
			direction = aim_decision["direction"] as Vector2i
			aimed_position = aim_decision["position"] as Vector2
		elif tap_turn_orb == null and _skill_strategy in ["l_space", "l_merge", "al"]:
			var preview_decision: Dictionary = await _choose_preview_direction(
				board,
				manager,
				score_manager,
				_skill_strategy
			)
			direction = preview_decision["direction"] as Vector2i
			aimed_position = preview_decision.get("position", Vector2(INF, INF)) as Vector2
			preview_decision_turns += 1
			preview_fatal_avoidance_turns += int(
				preview_decision["fatal_avoidance"]
			)
			preview_unblocked_spread_sum += float(
				preview_decision["unblocked_direction_spread"]
			)
			preview_score_gain_spreads.append(
				float(preview_decision["score_gain_spread"])
			)
			preview_decision_usec_sum += int(preview_decision["decision_usec"])
		elif tap_turn_orb == null and not _skill_strategy.is_empty():
			direction = _choose_skill_direction(board, manager)
		var chose_blocked_direction: bool = (
			tap_turn_orb == null and manager.blocked_directions.has(direction)
		)
		if chose_blocked_direction:
			blocked_choice_count += 1
		var same_direction: bool = tap_turn_orb == null and direction == manager.gravity
		if same_direction:
			same_direction_input_count += 1
		var before: Dictionary = _snapshot_orbs(board)
		var start_occupancy: float = _snapshot_occupancy(before)
		if tap_turn_orb != null:
			if not manager.try_tap_blast_orb(tap_turn_orb):
				_had_runner_error = true
				aborted = true
				abort_reason = "tap_blast_turn_rejected"
				break
		else:
			manager.on_swipe_at(direction, aimed_position)
		var frame_metrics: Dictionary = await _wait_for_turn_end(manager, board, physics_ms)
		seed_departures += int(frame_metrics.get("departures", 0))
		var entrance_waiting_count: int = board.entrance_waiting_orbs().size()
		var input_waiting_touching_merge_pairs: int = 0
		if manager.state == TurnManager.State.WAITING_INPUT:
			input_waiting_turn_count += 1
			input_waiting_touching_merge_pairs = _count_touching_jelly_merge_pairs(board)
			if input_waiting_touching_merge_pairs > 0:
				input_waiting_touching_merge_turn_count += 1
				input_waiting_touching_merge_pair_count_sum += input_waiting_touching_merge_pairs
				input_waiting_touching_merge_pair_count_max = maxi(
					input_waiting_touching_merge_pair_count_max,
					input_waiting_touching_merge_pairs
				)
		_record_seen_colors(board)
		if entrance_waiting_count > 0:
			entrance_blocked_turns += 1
		if start_occupancy >= 0.60:
			var rearrangement: float = _kendall_rearrangement(before, board, direction)
			if rearrangement >= 0.0:
				rearrangement_values.append(rearrangement)
		_record_shock_displacements(shock_displacements, _turn_shock_events)
		completed_turns = turn_offset + 1
		var active_orbs: int = board.get_orbs().size()
		var turn_physics_ms_mean: float = _safe_ratio(
			float(frame_metrics["physics_ms_sum"]),
			int(frame_metrics["physics_ms_samples"])
		)
		var turn_physics_ms_max: float = float(frame_metrics["physics_ms_max"])
		turn_performance_samples.append({
			"turn": completed_turns,
			"active_orbs": active_orbs,
			"physics_frames": int(frame_metrics["physics_ms_samples"]),
			"physics_ms_mean": turn_physics_ms_mean,
			"physics_ms_max": turn_physics_ms_max,
		})
		if active_orbs > max_active_orbs:
			max_active_orbs = active_orbs
			max_active_orbs_turn = completed_turns
			max_active_physics_ms_mean = turn_physics_ms_mean
			max_active_physics_ms_max = turn_physics_ms_max
		var occupancy: float = _board_occupancy(board)
		turn_rows.append({
			"turn": completed_turns,
			"spawn_count": Config.data.spawn_count_for_turn(completed_turns),
			"spawned_count": _seed_spawn_count - spawned_before,
			"spawned_total": _seed_spawn_count,
			"occupancy": occupancy,
			"reactions": _turn_reaction_count,
			"merges": _turn_merge_count,
			"combo": manager.turn_combo,
			"score_gain": score_manager.score - score_before,
			"blast_count": _turn_blast_count,
			"tap_blast_count": _turn_tap_blast_count,
			"tap_split_count": _turn_tap_split_count,
			"departures": frame_metrics["departures"],
			"forced_settle": manager.capped_turn_count > capped_before,
			"entrance_waiting_count": entrance_waiting_count,
			"input_waiting_touching_merge_pairs": input_waiting_touching_merge_pairs,
		})
		var bin_name: String = _occupancy_bin(occupancy)
		var bin_values: Dictionary = bins[bin_name] as Dictionary
		bin_values["turns"] = int(bin_values["turns"]) + 1
		bin_values["departures"] = int(bin_values["departures"]) + int(frame_metrics["departures"])
		bin_values["divergences"] = int(bin_values["divergences"]) + int(frame_metrics["divergences"])
		bin_values["max_wall_penetration_px"] = maxf(
			float(bin_values["max_wall_penetration_px"]),
			float(frame_metrics["max_wall_penetration_px"])
		)
		var turn_end_pair: Dictionary = _maximum_pair_penetration_details(board)
		turn_rows[-1]["turn_end_pair"] = turn_end_pair
		if (
			float(turn_end_pair["penetration_px"])
			> float(bin_values["max_pair_penetration_px"])
		):
			bin_values["max_pair_penetration_px"] = turn_end_pair["penetration_px"]
			bin_values["max_pair_penetration_details"] = turn_end_pair
			bin_values["max_pair_penetration_seed"] = seed
			bin_values["max_pair_penetration_turn"] = completed_turns
		if float(turn_end_pair["penetration_px"]) > float(seed_max_pair_end["penetration_px"]):
			seed_max_pair_end = turn_end_pair
			seed_max_pair_end_turn = completed_turns
		seed_max_wall = maxf(seed_max_wall, float(frame_metrics["max_wall_penetration_px"]))
		bin_values["physics_ms_sum"] = (
			float(bin_values["physics_ms_sum"])
			+ float(frame_metrics["physics_ms_sum"])
		)
		bin_values["physics_ms_samples"] = (
			int(bin_values["physics_ms_samples"])
			+ int(frame_metrics["physics_ms_samples"])
		)
		bin_values["physics_ms_max"] = maxf(
			float(bin_values["physics_ms_max"]),
			float(frame_metrics["physics_ms_max"])
		)
		if (
			float(frame_metrics["max_pair_penetration_any_frame_px"])
			> float(bin_values["max_pair_penetration_any_frame_px"])
		):
			bin_values["max_pair_penetration_any_frame_px"] = frame_metrics[
				"max_pair_penetration_any_frame_px"
			]
			bin_values["max_pair_penetration_any_frame_details"] = frame_metrics[
				"max_pair_penetration_any_frame_details"
			]
		if not same_direction:
			_record_movement(bin_values, before, board, direction)
		if not bool(frame_metrics["aborted"]):
			_accumulate_layer_distances(board, manager.gravity, layer_distances)
		if record_hashes:
			hashes.append(_state_hash(board))
		if completed_turns % 10 == 0:
			engine_count_samples.append(_engine_counts(completed_turns, board))
		if _turn_progress_enabled:
			var level_ten_count: int = 0
			for progress_orb: Orb3D in board.get_orbs():
				if progress_orb.level >= 10:
					level_ten_count += 1
			print(
				"JOLT3D_PROGRESS strategy=%s seed=%d turn=%d orbs=%d l10=%d score=%d state=%d"
				% [
					_skill_strategy,
					seed,
					completed_turns,
					active_orbs,
					level_ten_count,
					score_manager.score,
					manager.state,
				]
			)
		if bool(frame_metrics["aborted"]):
			aborted = true
			abort_reason = str(frame_metrics["abort_reason"])
			break
		if manager.state == TurnManager.State.GAME_OVER:
			blocked_direction_game_over = chose_blocked_direction
			break
	var result: Dictionary = {
		"seed": seed,
		"completed_turns": completed_turns,
		"game_over": manager.state == TurnManager.State.GAME_OVER,
		"final_occupancy_percent": _board_occupancy(board) * 100.0,
		"final_orb_count": board.get_orbs().size(),
		"score": score_manager.score,
		"spawned_orb_count": _seed_spawn_count,
		"spawned_orb_count_by_level": _seed_spawn_count_by_level.duplicate(true),
		"game_over_spawn_count": (
			Config.data.spawn_count_for_turn(completed_turns)
			if manager.state == TurnManager.State.GAME_OVER
			else 0
		),
		"game_over_spawned_jelly_count": (
			int(turn_rows[-1]["spawned_count"])
			if manager.state == TurnManager.State.GAME_OVER and not turn_rows.is_empty()
			else 0
		),
		"max_active_orbs": max_active_orbs,
		"max_active_orbs_turn": max_active_orbs_turn,
		"max_active_physics_ms_mean": max_active_physics_ms_mean,
		"max_active_physics_ms_max": max_active_physics_ms_max,
		"max_combo": manager.max_combo,
		"merge_delayed_turn_count": manager.merge_delayed_turn_count,
		"merge_delay_seconds_sum": manager.merge_delay_seconds_sum,
		"merge_delay_seconds_max": manager.merge_delay_seconds_max,
		"merge_extension_turn_count": manager.merge_extension_turn_count,
		"merge_extension_seconds_sum": manager.merge_extension_seconds_sum,
		"merge_extension_seconds_max": manager.merge_extension_seconds_max,
		"merge_extension_capped_turn_count": manager.merge_extension_capped_turn_count,
		"max_concurrent_jelly_merges": resolver.max_concurrent_jelly_merges,
		"deferred_jelly_merge_count": resolver.deferred_jelly_merge_count,
		"input_waiting_turn_count": input_waiting_turn_count,
		"input_waiting_touching_merge_turn_count": input_waiting_touching_merge_turn_count,
		"input_waiting_touching_merge_pair_count_sum": input_waiting_touching_merge_pair_count_sum,
		"input_waiting_touching_merge_pair_count_max": input_waiting_touching_merge_pair_count_max,
		"reactions_by_color": _seed_reactions_by_color.duplicate(),
		"max_level_reached": score_manager.max_level_reached,
		"max_clear_count": _seed_max_clear_count,
		"merge_count": _seed_merge_count,
		"one_level_absorption_count": _seed_absorption_count,
		"level_seven_creation_count": _seed_level_seven_creation_count,
		"level_creation_count_by_level": _seed_level_creation_count_by_level.duplicate(true),
		"level_eight_plus_creation_count": _level_creation_count_at_least(8),
		"reached_level_eight_plus": score_manager.max_level_reached >= 8,
		"level_up_count": _seed_level_up_count,
		"tap_blast_count": _seed_tap_blast_count,
		"tap_blast_count_by_level": _seed_tap_blast_count_by_level.duplicate(true),
		"tap_blast_count_by_color": _seed_tap_blast_count_by_color.duplicate(true),
		"tap_clean_count_by_color": _seed_tap_clean_count_by_color.duplicate(true),
		"tap_zero_clean_count_by_color": _seed_tap_zero_clean_count_by_color.duplicate(true),
		"tap_clean_count_total": _seed_tap_clean_count_total,
		"tap_clean_count_max": _seed_tap_clean_count_max,
		"tap_rest_turn_count": _seed_tap_rest_turn_count,
		"purple_same_turn_blast_count": _seed_purple_same_turn_blast_count,
		"reactions_within_one_second_after_blast": _blast_reaction_window_summary(),
		"score_by_reaction_type": _seed_score_by_reaction_type.duplicate(true),
		"same_level_blast_count_by_level": _seed_same_level_blast_count_by_level.duplicate(true),
		"mixed_level_blast_count_by_level": _seed_mixed_level_blast_count_by_level.duplicate(true),
		"one_level_absorption_fraction": (
			float(_seed_absorption_count) / float(_seed_merge_count)
			if _seed_merge_count > 0
			else 0.0
		),
		"jelly_outline_visible_frames": _seed_jelly_outline_visible_frames,
		"jelly_unarmed_outline_visible_frames": _seed_jelly_unarmed_outline_visible_frames,
		"jelly_outline_max_alpha": _seed_jelly_outline_max_alpha,
		"jelly_visible_mesh_frames": _seed_jelly_visible_mesh_frames.duplicate(),
		"reached_level_seven": score_manager.max_level_reached >= Config.data.orb_max_level,
		"final_move_count": manager.final_move_count,
		"final_move_success_count": manager.final_move_success_count,
		"final_move_success_rate": (
			float(manager.final_move_success_count) / float(manager.final_move_count)
			if manager.final_move_count > 0
			else 0.0
		),
		"blast_count": _seed_blast_count,
		"blast_count_by_level": _seed_blast_count_by_level.duplicate(true),
		"blast_count_by_pair_levels": _seed_blast_count_by_pair_levels.duplicate(true),
		"blast_moved_orb_ratio_by_level": _blast_moved_ratio_by_level(),
		"first_blast_turn": _seed_first_blast_turn,
		"entrance_blocked_turns": entrance_blocked_turns,
		"blocked_choice_count": blocked_choice_count,
		"same_direction_input_count": same_direction_input_count,
		"blocked_direction_game_over": blocked_direction_game_over,
		"preview_decision_turns": preview_decision_turns,
		"preview_fatal_avoidance_turns": preview_fatal_avoidance_turns,
		"preview_unblocked_spread_sum": preview_unblocked_spread_sum,
		"preview_score_gain_spreads": preview_score_gain_spreads,
		"preview_decision_usec_sum": preview_decision_usec_sum,
		"early_merge_count": _early_merge_count(turn_rows),
		"early_turn_count": mini(completed_turns, 30),
		"seen_colors": _sorted_seen_colors(),
		"seen_color_count": _seed_seen_colors.size(),
		"reactions_three_turns_after_blast": _reactions_after_blast(turn_rows),
		"turn_rows": turn_rows,
		"aborted": aborted,
		"abort_reason": abort_reason,
		"hashes": hashes,
		"final_state": _state_rows(board),
		"engine_count_samples": engine_count_samples,
		"final_engine_counts": _engine_counts(completed_turns, board),
		"turn_performance_samples": turn_performance_samples,
		"max_turn_end_pair": seed_max_pair_end,
		"max_turn_end_pair_turn": seed_max_pair_end_turn,
		"max_wall_penetration_px": seed_max_wall,
		"departures": seed_departures,
		"capped_turn_count": manager.capped_turn_count,
		"timed_jelly_placed_count": manager.timed_jelly_placed_count,
		"timed_jelly_success_count": manager.timed_jelly_success_count,
		"timed_jelly_failure_count": manager.timed_jelly_failure_count,
		"timed_jelly_remaining_count": _timed_jelly_remaining_count(board),
		"timed_jelly_success_turns_sum": manager.timed_jelly_success_turns_sum,
		"timed_jelly_success_result_levels": manager.timed_jelly_success_result_levels.duplicate(true),
		"timed_stone_created_count": manager.timed_stone_created_count,
		"timed_stone_max_concurrent": manager.timed_stone_max_concurrent,
		"timed_stone_remaining_count": _timed_stone_remaining_count(board),
		"timed_stone_reaction_count": _seed_timed_stone_reaction_count,
		"layer_distance_by_level": _finalize_layer_distances(layer_distances),
		"ghost_completed_count": board.ghost_completed_count,
		"ghost_timeout_count": board.ghost_timeout_count,
		"ghost_duration_sum": board.ghost_total_duration,
	}
	fixture_root.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	InputRouter.set_locked(false)
	return result


func _create_fixture(seed: int) -> Dictionary:
	InputRouter.set_locked(false)
	var fixture_root: Node3D = Node3D.new()
	fixture_root.name = "JoltMeasurementFixture"
	var board: Board3D = BOARD_SCENE.instantiate() as Board3D
	board.name = "Board"
	board.unique_name_in_owner = true
	board.orb_contact_reporting_enabled = _contact_reporting_enabled
	board.orb_continuous_cd_enabled = _continuous_cd_enabled
	board.orb_allow_sleep = _allow_sleep
	board.orb_progressive_growth_enabled = _progressive_growth_enabled
	board.reaction_ghost_enabled = _reaction_ghost_enabled
	fixture_root.add_child(board)
	board.owner = fixture_root
	var resolver: CollisionResolver = RESOLVER_SCRIPT.new() as CollisionResolver
	resolver.name = "CollisionResolver"
	resolver.unique_name_in_owner = true
	fixture_root.add_child(resolver)
	resolver.owner = fixture_root
	var spawner: Spawner = SPAWNER_SCRIPT.new() as Spawner
	spawner.name = "Spawner"
	spawner.unique_name_in_owner = true
	fixture_root.add_child(spawner)
	spawner.owner = fixture_root
	var manager: TurnManager = TURN_MANAGER_SCRIPT.new() as TurnManager
	manager.name = "TurnManager"
	manager.blocked_direction_tracking_enabled = true
	fixture_root.add_child(manager)
	manager.owner = fixture_root
	var score_manager: ScoreManager = SCORE_MANAGER_SCRIPT.new() as ScoreManager
	score_manager.name = "ScoreManager"
	score_manager.save_path = ""
	fixture_root.add_child(score_manager)
	score_manager.owner = fixture_root
	get_tree().root.add_child(fixture_root)
	await get_tree().process_frame
	manager.reaction_ready.connect(score_manager.on_reaction)
	manager.timed_stone_created.connect(
		func(_turns: int) -> void: _record_timed_stone_ids(board)
	)
	resolver.reaction_applied.connect(_record_shock_event)
	spawner.orb_spawned.connect(score_manager.on_orb_spawned)
	spawner.orb_spawned.connect(_record_spawned_orb)
	spawner.init_rng(seed)
	spawner.spawn_initial(board, Vector2i.DOWN)
	manager.start_game()
	var ready: bool = await _wait_for_state(manager, TurnManager.State.WAITING_INPUT)
	if not ready:
		_had_runner_error = true
		push_error("Jolt fixture failed to reach WAITING_INPUT for seed %d" % seed)
	return {
		"root": fixture_root,
		"board": board,
		"manager": manager,
		"resolver": resolver,
		"score_manager": score_manager,
	}


func _wait_for_state(manager: TurnManager, target: TurnManager.State) -> bool:
	var max_frames: int = ceili(float(Engine.physics_ticks_per_second) * WAIT_TIMEOUT_SECONDS)
	for _frame: int in range(max_frames):
		if manager.state == target:
			return true
		await get_tree().physics_frame
	return manager.state == target


func _measure_feel_metrics() -> Dictionary:
	return {
		"fall_time_seconds": {
			"L1": await _measure_fall_time(1),
			"L4": await _measure_fall_time(4),
			"L7": await _measure_fall_time(7),
		},
		"rolling_impact": {
			"L7_into_L1": await _measure_rolling_impact(7, 1),
			"L1_into_L7": await _measure_rolling_impact(1, 7),
		},
	}


func _measure_fall_time(level: int) -> float:
	var board: Board3D = await _create_feel_board()
	var radius: float = Config.data.radius_for_level(level)
	var start_y: float = -board.half_size() + radius + Config.data.spawn_margin
	var floor_y: float = board.half_size() - radius
	var orb: Orb3D = board.spawn_orb(
		OrbTypes.OrbColor.GREEN,
		level,
		Vector2(0.0, start_y)
	)
	var elapsed_frames: int = 0
	var max_frames: int = ceili(float(Engine.physics_ticks_per_second) * 3.0)
	for _frame: int in range(max_frames):
		await get_tree().physics_frame
		elapsed_frames += 1
		if orb.position.y >= floor_y - Config.data.floor_contact_tolerance:
			break
	board.queue_free()
	await get_tree().process_frame
	return float(elapsed_frames) / float(Engine.physics_ticks_per_second)


func _measure_rolling_impact(incoming_level: int, target_level: int) -> Dictionary:
	var board: Board3D = await _create_feel_board()
	var target_radius: float = Config.data.radius_for_level(target_level)
	var incoming_radius: float = Config.data.radius_for_level(incoming_level)
	var target_start: Vector2 = Vector2(
		160.0,
		board.half_size() - target_radius - Config.data.spawn_margin
	)
	var target: Orb3D = board.spawn_orb(
		OrbTypes.OrbColor.GREEN,
		target_level,
		target_start
	)
	var settle_frames: int = ceili(float(Engine.physics_ticks_per_second) * 0.5)
	for _frame: int in range(settle_frames):
		await get_tree().physics_frame
	target_start = target.position
	board.spawn_orb(
		OrbTypes.OrbColor.YELLOW,
		incoming_level,
		Vector2(
			-320.0,
			board.half_size() - incoming_radius - Config.data.spawn_margin
		),
		Vector2(900.0, 0.0)
	)
	var maximum_displacement: float = 0.0
	var observe_frames: int = ceili(float(Engine.physics_ticks_per_second) * 1.5)
	for _frame: int in range(observe_frames):
		await get_tree().physics_frame
		maximum_displacement = maxf(
			maximum_displacement,
			absf(target.position.x - target_start.x)
		)
	var result: Dictionary = {
		"target_displacement_px": absf(target.position.x - target_start.x),
		"target_max_displacement_px": maximum_displacement,
	}
	board.queue_free()
	await get_tree().process_frame
	return result


func _create_feel_board() -> Board3D:
	var board: Board3D = BOARD_SCENE.instantiate() as Board3D
	board.orb_contact_reporting_enabled = false
	board.orb_continuous_cd_enabled = _continuous_cd_enabled
	board.orb_allow_sleep = _allow_sleep
	board.orb_progressive_growth_enabled = false
	get_tree().root.add_child(board)
	await get_tree().process_frame
	board.set_gravity(Vector2i.DOWN)
	return board


func _wait_for_turn_end(
	manager: TurnManager,
	board: Board3D,
	physics_ms: Array[float]
) -> Dictionary:
	var metrics: Dictionary = {
		"departures": 0,
		"divergences": 0,
		"max_wall_penetration_px": 0.0,
		"max_pair_penetration_any_frame_px": 0.0,
		"max_pair_penetration_any_frame_details": {},
		"physics_ms_sum": 0.0,
		"physics_ms_samples": 0,
		"physics_ms_max": 0.0,
		"aborted": false,
		"abort_reason": "",
	}
	var departure_ids: Dictionary = {}
	var divergence_ids: Dictionary = {}
	var max_frames: int = ceili(float(Engine.physics_ticks_per_second) * WAIT_TIMEOUT_SECONDS)
	for _frame: int in range(max_frames):
		var step_started_usec: int = Time.get_ticks_usec()
		await get_tree().physics_frame
		var step_wall_ms: float = float(Time.get_ticks_usec() - step_started_usec) / 1000.0
		var monitor_ms: float = (
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
		)
		physics_ms.append(maxf(step_wall_ms, monitor_ms))
		var measured_ms: float = maxf(step_wall_ms, monitor_ms)
		metrics["physics_ms_sum"] = float(metrics["physics_ms_sum"]) + measured_ms
		metrics["physics_ms_samples"] = int(metrics["physics_ms_samples"]) + 1
		metrics["physics_ms_max"] = maxf(float(metrics["physics_ms_max"]), measured_ms)
		for orb: Orb3D in board.get_orbs():
			if _measurement_mode == GameConfig.GameMode.JELLY:
				for child: Node in orb.get_children():
					if child is MeshInstance3D and (child as MeshInstance3D).visible:
						var mesh_name: String = child.name
						_seed_jelly_visible_mesh_frames[mesh_name] = int(
							_seed_jelly_visible_mesh_frames.get(mesh_name, 0)
						) + 1
			var finite: bool = orb.position.is_finite() and orb.linear_velocity.is_finite()
			var center_extent: float = maxf(absf(orb.position.x), absf(orb.position.y)) if finite else INF
			if finite:
				metrics["max_wall_penetration_px"] = maxf(
					float(metrics["max_wall_penetration_px"]),
					maxf(center_extent + orb.get_radius() - board.half_size(), 0.0)
				)
			var orb_id: int = orb.get_instance_id()
			if finite and center_extent - orb.get_radius() > board.half_size():
				departure_ids[orb_id] = true
			var divergent: bool = (
				not finite
				or orb.linear_velocity.length() > DIVERGENCE_SPEED
				or center_extent > board.half_size() + DIVERGENCE_MARGIN
			)
			if divergent:
				divergence_ids[orb_id] = true
		metrics["departures"] = departure_ids.size()
		metrics["divergences"] = divergence_ids.size()
		if _scan_pairs_each_frame:
			var pair_details: Dictionary = _maximum_pair_penetration_details(board)
			if (
				float(pair_details["penetration_px"])
				> float(metrics["max_pair_penetration_any_frame_px"])
			):
				metrics["max_pair_penetration_any_frame_px"] = pair_details["penetration_px"]
				metrics["max_pair_penetration_any_frame_details"] = pair_details
		if not divergence_ids.is_empty():
			metrics["aborted"] = true
			metrics["abort_reason"] = "divergence"
			_freeze_orbs(board)
			return metrics
		if (
			manager.state == TurnManager.State.WAITING_INPUT
			or manager.state == TurnManager.State.GAME_OVER
		):
			return metrics
	metrics["aborted"] = true
	metrics["abort_reason"] = "turn_timeout"
	_freeze_orbs(board)
	return metrics


func _freeze_orbs(board: Board3D) -> void:
	for orb: Orb3D in board.get_orbs():
		orb.disable_physics()


func _snapshot_orbs(board: Board3D) -> Dictionary:
	var snapshot: Dictionary = {}
	for orb: Orb3D in board.get_orbs():
		snapshot[orb.get_instance_id()] = {
			"position": orb.position,
			"radius": orb.get_radius(),
			"level": orb.level,
		}
	return snapshot


func _empty_layer_distances() -> Dictionary:
	var distances: Dictionary = {}
	for level: int in range(1, 8):
		distances["L%d" % level] = {"sum": 0.0, "samples": 0}
	return distances


func _accumulate_layer_distances(
	board: Board3D,
	gravity: Vector2i,
	distances: Dictionary
) -> void:
	var half: float = board.half_size()
	for orb: Orb3D in board.get_orbs():
		if orb.is_ghost or orb.is_waiting_at_entrance:
			continue
		var key: String = "L%d" % orb.level
		if not distances.has(key):
			distances[key] = {"sum": 0.0, "samples": 0}
		var values: Dictionary = distances[key] as Dictionary
		values["sum"] = float(values["sum"]) + _distance_to_gravity_wall(
			orb.position,
			gravity,
			half
		)
		values["samples"] = int(values["samples"]) + 1


func _distance_to_gravity_wall(
	position: Vector2,
	gravity: Vector2i,
	half: float
) -> float:
	if gravity == Vector2i.DOWN:
		return half - position.y
	if gravity == Vector2i.UP:
		return half + position.y
	if gravity == Vector2i.RIGHT:
		return half - position.x
	return half + position.x


func _finalize_layer_distances(distances: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key_value: Variant in distances.keys():
		var key: String = str(key_value)
		var values: Dictionary = distances[key] as Dictionary
		var samples: int = int(values["samples"])
		result[key] = {
			"mean_px": _safe_ratio(float(values["sum"]), samples),
			"samples": samples,
		}
	return result


func _snapshot_occupancy(snapshot: Dictionary) -> float:
	var occupied_area: float = 0.0
	for item_value: Variant in snapshot.values():
		var item: Dictionary = item_value as Dictionary
		var radius: float = float(item["radius"])
		occupied_area += PI * radius * radius
	return occupied_area / (Config.data.board_size * Config.data.board_size)


func _kendall_rearrangement(
	before: Dictionary,
	board: Board3D,
	direction: Vector2i
) -> float:
	var end_positions: Dictionary = {}
	for orb: Orb3D in board.get_orbs():
		end_positions[orb.get_instance_id()] = orb.position
	var start_items: Array[Dictionary] = []
	var end_items: Array[Dictionary] = []
	var axis: Vector2 = Vector2(direction)
	for id_value: Variant in before:
		var orb_id: int = int(id_value)
		if not end_positions.has(orb_id):
			continue
		var start_item: Dictionary = before[orb_id] as Dictionary
		var start_position: Vector2 = start_item["position"] as Vector2
		var end_position: Vector2 = end_positions[orb_id] as Vector2
		start_items.append({
			"id": orb_id,
			"projection": start_position.dot(axis),
		})
		end_items.append({
			"id": orb_id,
			"projection": end_position.dot(axis),
		})
	if start_items.size() < 2:
		return -1.0
	start_items.sort_custom(_projection_item_less)
	end_items.sort_custom(_projection_item_less)
	var end_ranks: Dictionary = {}
	for index: int in range(end_items.size()):
		end_ranks[int(end_items[index]["id"])] = index
	var inversions: int = 0
	for first_index: int in range(start_items.size()):
		var first_rank: int = int(end_ranks[int(start_items[first_index]["id"])])
		for second_index: int in range(first_index + 1, start_items.size()):
			var second_rank: int = int(end_ranks[int(start_items[second_index]["id"])])
			if first_rank > second_rank:
				inversions += 1
	var pair_count: int = start_items.size() * (start_items.size() - 1) / 2
	return float(inversions) / float(pair_count)


func _projection_item_less(first: Dictionary, second: Dictionary) -> bool:
	var first_projection: float = float(first["projection"])
	var second_projection: float = float(second["projection"])
	if not is_equal_approx(first_projection, second_projection):
		return first_projection < second_projection
	return int(first["id"]) < int(second["id"])


func _record_spawned_orb(level: int) -> void:
	_seed_spawn_count += 1
	var level_key: String = "L%d" % level
	_seed_spawn_count_by_level[level_key] = int(_seed_spawn_count_by_level.get(level_key, 0)) + 1


func _record_shock_event(reaction: Dictionary) -> void:
	var reaction_involves_stone: bool = false
	for id_value: Variant in reaction.get("stable_spawn_ids", []) as Array:
		if _seed_timed_stone_ids.has(int(id_value)):
			reaction_involves_stone = true
			break
	if not reaction_involves_stone:
		for id_value: Variant in reaction.get("clean_stable_spawn_ids", []) as Array:
			if _seed_timed_stone_ids.has(int(id_value)):
				reaction_involves_stone = true
				break
	if reaction_involves_stone:
		_seed_timed_stone_reaction_count += 1
	var reaction_type: ReactionRules.Type = reaction["type"] as ReactionRules.Type
	_record_followup_for_blast_windows(reaction_type)
	var score_key: String = ""
	match reaction_type:
		ReactionRules.Type.MERGE:
			score_key = "merge"
		ReactionRules.Type.BLAST:
			score_key = "blast"
		ReactionRules.Type.TAP_BLAST:
			score_key = "tap"
		ReactionRules.Type.MAX_CLEAR:
			score_key = "jackpot"
	if not score_key.is_empty():
		var points: int = (
			int(reaction["points"])
			if reaction.has("points")
			else ScoreManager.points_for(reaction, Config.data)
		)
		_seed_score_by_reaction_type[score_key] = int(
			_seed_score_by_reaction_type.get(score_key, 0)
		) + points
	_turn_reaction_count += 1
	if reaction_type == ReactionRules.Type.MERGE:
		_turn_merge_count += 1
		_seed_merge_count += 1
		if int(reaction.get("result_level", 0)) == Config.data.orb_max_level:
			_seed_level_seven_creation_count += 1
		var result_level: int = int(reaction.get("result_level", 0))
		if result_level >= 3:
			var level_key: String = "L%d" % result_level
			_seed_level_creation_count_by_level[level_key] = int(
				_seed_level_creation_count_by_level.get(level_key, 0)
			) + 1
		var source_levels: Array = reaction.get("levels", []) as Array
		var previous_level: int = 0
		for level_value: Variant in source_levels:
			previous_level = maxi(previous_level, int(level_value))
		if result_level > previous_level:
			_seed_level_up_count += 1
		if bool(reaction.get("jelly_absorption", false)):
			_seed_absorption_count += 1
	if reaction_type == ReactionRules.Type.TAP_BLAST:
		_seed_blast_reaction_windows.append({
			"kind": "tap",
			"frame": Engine.get_physics_frames(),
			"merges": 0,
			"blasts": 0,
		})
		_seed_tap_blast_count += 1
		_turn_tap_blast_count += 1
		_turn_tap_split_count += int(reaction.get("tap_split_count", 0))
		var tap_levels: Array = reaction.get("levels", []) as Array
		var tap_level: int = int(tap_levels[0]) if not tap_levels.is_empty() else 0
		var tap_key: String = "L%d" % tap_level
		_seed_tap_blast_count_by_level[tap_key] = int(
			_seed_tap_blast_count_by_level.get(tap_key, 0)
		) + 1
		var tap_color: int = int(reaction.get("result_color", -1))
		var color_key: String = _measurement_color_name(tap_color)
		_seed_tap_blast_count_by_color[color_key] = int(
			_seed_tap_blast_count_by_color.get(color_key, 0)
		) + 1
		var clean_count: int = int(reaction.get("clean_count", 0))
		_seed_tap_clean_count_total += clean_count
		_seed_tap_clean_count_max = maxi(_seed_tap_clean_count_max, clean_count)
		_seed_tap_clean_count_by_color[color_key] = int(
			_seed_tap_clean_count_by_color.get(color_key, 0)
		) + clean_count
		if clean_count == 0:
			_seed_tap_zero_clean_count_by_color[color_key] = int(
				_seed_tap_zero_clean_count_by_color.get(color_key, 0)
			) + 1
		if int(reaction.get("tap_effect", -1)) == GameConfig.JellyTapEffect.REST:
			_seed_tap_rest_turn_count += 1
		if tap_color == OrbTypes.OrbColor.PURPLE:
			_seed_purple_tap_turns[_current_measurement_turn] = true
		return
	if reaction_type == ReactionRules.Type.BLAST:
		_seed_blast_reaction_windows.append({
			"kind": "big",
			"frame": Engine.get_physics_frames(),
			"merges": 0,
			"blasts": 0,
		})
		_turn_blast_count += 1
		_seed_blast_count += 1
		if _seed_purple_tap_turns.has(_current_measurement_turn):
			_seed_purple_same_turn_blast_count += 1
		var levels: Array = reaction.get("levels", []) as Array
		var blast_level: int = (
			Config.data.active_blast_min_level()
			if levels.is_empty()
			else maxi(int(levels[0]), int(levels[1]))
		)
		var blast_key: String = "L%d" % blast_level
		var targets: Array = reaction.get("blast_targets", []) as Array
		var moved_count: int = 0
		for target_value: Variant in targets:
			var target: Dictionary = target_value as Dictionary
			var velocity_change: Vector2 = target.get(
				"velocity_change", Vector2.ZERO
			) as Vector2
			if not velocity_change.is_zero_approx():
				moved_count += 1
		var moved_ratio: float = (
			float(moved_count) / float(targets.size())
			if not targets.is_empty()
			else 0.0
		)
		_seed_blast_count_by_level[blast_key] = int(
			_seed_blast_count_by_level.get(blast_key, 0)
		) + 1
		if levels.size() >= 2:
			var lower_level: int = mini(int(levels[0]), int(levels[1]))
			var upper_level: int = maxi(int(levels[0]), int(levels[1]))
			var pair_key: String = "L%d+L%d" % [lower_level, upper_level]
			_seed_blast_count_by_pair_levels[pair_key] = int(
				_seed_blast_count_by_pair_levels.get(pair_key, 0)
			) + 1
		var pair_bucket: Dictionary = (
			_seed_same_level_blast_count_by_level
			if levels.size() >= 2 and int(levels[0]) == int(levels[1])
			else _seed_mixed_level_blast_count_by_level
		)
		pair_bucket[blast_key] = int(pair_bucket.get(blast_key, 0)) + 1
		_seed_blast_moved_ratio_sum_by_level[blast_key] = float(
			_seed_blast_moved_ratio_sum_by_level.get(blast_key, 0.0)
		) + moved_ratio
		if _seed_first_blast_turn < 0:
			_seed_first_blast_turn = _current_measurement_turn
		return
	if (
		reaction_type != ReactionRules.Type.MERGE
		and reaction_type != ReactionRules.Type.MAX_CLEAR
	):
		return
	if reaction_type == ReactionRules.Type.MAX_CLEAR:
		_seed_max_clear_count += 1
	var color: int = int(reaction["result_color"])
	var color_names: Array[String] = [
		"RED",
		"BLUE",
		"GREEN",
		"YELLOW",
		"PURPLE",
		"CYAN",
	]
	if color >= 0 and color < color_names.size():
		var color_name: String = color_names[color]
		_seed_reactions_by_color[color_name] = (
			int(_seed_reactions_by_color.get(color_name, 0)) + 1
		)
	var targets: Array[Dictionary] = reaction["shock_targets"] as Array[Dictionary]
	_turn_shock_events.append({"targets": targets})


func _record_followup_for_blast_windows(reaction_type: ReactionRules.Type) -> void:
	if reaction_type not in [ReactionRules.Type.MERGE, ReactionRules.Type.BLAST]:
		return
	var current_frame: int = Engine.get_physics_frames()
	for window: Dictionary in _seed_blast_reaction_windows:
		var elapsed_frames: int = current_frame - int(window["frame"])
		if elapsed_frames <= 0 or elapsed_frames > Engine.physics_ticks_per_second:
			continue
		if reaction_type == ReactionRules.Type.MERGE:
			window["merges"] = int(window["merges"]) + 1
		else:
			window["blasts"] = int(window["blasts"]) + 1


func _level_creation_count_at_least(minimum_level: int) -> int:
	var total: int = 0
	for property: String in _seed_level_creation_count_by_level:
		var level: int = property.trim_prefix("L").to_int()
		if level >= minimum_level:
			total += int(_seed_level_creation_count_by_level[property])
	return total


func _blast_reaction_window_summary() -> Dictionary:
	var result: Dictionary = {
		"big": {"windows": 0, "merges": 0, "blasts": 0},
		"tap": {"windows": 0, "merges": 0, "blasts": 0},
	}
	for window: Dictionary in _seed_blast_reaction_windows:
		var kind: String = str(window["kind"])
		var bucket: Dictionary = result[kind] as Dictionary
		bucket["windows"] = int(bucket["windows"]) + 1
		bucket["merges"] = int(bucket["merges"]) + int(window["merges"])
		bucket["blasts"] = int(bucket["blasts"]) + int(window["blasts"])
	return result


func _measurement_color_name(color: int) -> String:
	var color_names: Array[String] = [
		"RED", "BLUE", "GREEN", "YELLOW", "PURPLE", "CYAN"
	]
	return color_names[color] if color >= 0 and color < color_names.size() else "UNKNOWN"


func _blast_moved_ratio_by_level() -> Dictionary:
	var result: Dictionary = {}
	for key_value: Variant in _seed_blast_count_by_level.keys():
		var key: String = str(key_value)
		var count: int = int(_seed_blast_count_by_level[key])
		result[key] = (
			float(_seed_blast_moved_ratio_sum_by_level.get(key, 0.0)) / float(count)
			if count > 0
			else 0.0
		)
	return result


func _reactions_after_blast(turn_rows: Array[Dictionary]) -> Dictionary:
	var reaction_sum: int = 0
	var blast_windows: int = 0
	for index: int in range(turn_rows.size()):
		var blast_count: int = int(turn_rows[index]["blast_count"])
		if blast_count <= 0:
			continue
		var following_reactions: int = 0
		for following_index: int in range(index + 1, mini(index + 4, turn_rows.size())):
			following_reactions += int(turn_rows[following_index]["reactions"])
		reaction_sum += following_reactions * blast_count
		blast_windows += blast_count
	return {
		"sum": reaction_sum,
		"windows": blast_windows,
		"mean": _safe_ratio(float(reaction_sum), blast_windows),
	}


func _empty_shock_displacements() -> Dictionary:
	var result: Dictionary = {}
	for level_key: String in ["L1", "L4", "L7"]:
		result[level_key] = {
			"target_displacement_sum_px": 0.0,
			"target_samples": 0,
			"reaction_mean_sum_px": 0.0,
			"reaction_samples": 0,
		}
	return result


func _record_seen_colors(board: Board3D) -> void:
	for orb: Orb3D in board.get_orbs():
		_seed_seen_colors[orb.color] = true


func _sorted_seen_colors() -> Array[int]:
	var result: Array[int] = []
	for color_value: Variant in _seed_seen_colors.keys():
		result.append(int(color_value))
	result.sort()
	return result


func _early_merge_count(turn_rows: Array[Dictionary]) -> int:
	var result: int = 0
	for row: Dictionary in turn_rows:
		if int(row["turn"]) > 30:
			break
		result += int(row.get("merges", 0))
	return result


func _record_shock_displacements(
	totals: Dictionary,
	events: Array[Dictionary]
) -> void:
	for event: Dictionary in events:
		var event_sums: Dictionary = {"L1": 0.0, "L4": 0.0, "L7": 0.0}
		var event_counts: Dictionary = {"L1": 0, "L4": 0, "L7": 0}
		var targets: Array[Dictionary] = event["targets"] as Array[Dictionary]
		for target_info: Dictionary in targets:
			var level_key: String = "L%d" % int(target_info["level"])
			if not event_sums.has(level_key):
				continue
			var orb: Variant = target_info["orb"]
			if not is_instance_valid(orb) or orb.consumed:
				continue
			var start_position: Vector2 = target_info["position"] as Vector2
			var displacement: float = orb.position.distance_to(start_position)
			event_sums[level_key] = float(event_sums[level_key]) + displacement
			event_counts[level_key] = int(event_counts[level_key]) + 1
		for level_key: String in event_sums:
			var count: int = int(event_counts[level_key])
			if count == 0:
				continue
			var values: Dictionary = totals[level_key] as Dictionary
			values["target_displacement_sum_px"] = (
				float(values["target_displacement_sum_px"])
				+ float(event_sums[level_key])
			)
			values["target_samples"] = int(values["target_samples"]) + count
			values["reaction_mean_sum_px"] = (
				float(values["reaction_mean_sum_px"])
				+ float(event_sums[level_key]) / float(count)
			)
			values["reaction_samples"] = int(values["reaction_samples"]) + 1


func _finalize_shock_displacements(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for level_key: String in source:
		var values: Dictionary = source[level_key] as Dictionary
		result[level_key] = {
			"mean_target_displacement_px": _safe_ratio(
				float(values["target_displacement_sum_px"]),
				int(values["target_samples"])
			),
			"mean_surrounding_displacement_per_reaction_px": _safe_ratio(
				float(values["reaction_mean_sum_px"]),
				int(values["reaction_samples"])
			),
			"target_samples": values["target_samples"],
			"reaction_samples": values["reaction_samples"],
		}
	return result


func _record_movement(
	values: Dictionary,
	before: Dictionary,
	board: Board3D,
	direction: Vector2i
) -> void:
	var gravity_axis: Vector2 = Vector2(direction)
	for orb: Orb3D in board.get_orbs():
		var orb_id: int = orb.get_instance_id()
		if not before.has(orb_id):
			continue
		var item: Dictionary = before[orb_id] as Dictionary
		var start_position: Vector2 = item["position"] as Vector2
		var movement: float = (orb.position - start_position).dot(gravity_axis)
		var radius: float = float(item["radius"])
		values["movement_sum_px"] = float(values["movement_sum_px"]) + movement
		values["movement_samples"] = int(values["movement_samples"]) + 1
		if movement < radius:
			values["below_radius_samples"] = int(values["below_radius_samples"]) + 1
		var level_key: String = str(int(item["level"]))
		var level_values: Dictionary = values["levels"] as Dictionary
		if not level_values.has(level_key):
			level_values[level_key] = {"sum_px": 0.0, "samples": 0, "below_radius": 0}
		var per_level: Dictionary = level_values[level_key] as Dictionary
		per_level["sum_px"] = float(per_level["sum_px"]) + movement
		per_level["samples"] = int(per_level["samples"]) + 1
		if movement < radius:
			per_level["below_radius"] = int(per_level["below_radius"]) + 1


func _maximum_pair_penetration_details(board: Board3D) -> Dictionary:
	var maximum: float = 0.0
	var maximum_first: Orb3D = null
	var maximum_second: Orb3D = null
	var orbs: Array[Orb3D] = board.get_orbs()
	for first_index: int in range(orbs.size()):
		var first: Orb3D = orbs[first_index]
		if first.is_waiting_at_entrance:
			continue
		for second_index: int in range(first_index + 1, orbs.size()):
			var second: Orb3D = orbs[second_index]
			if second.is_waiting_at_entrance:
				continue
			var penetration: float = (
				first.get_current_radius()
				+ second.get_current_radius()
				- first.position.distance_to(second.position)
			)
			if penetration > maximum:
				maximum = penetration
				maximum_first = first
				maximum_second = second
	var details: Dictionary = {
		"penetration_px": maxf(maximum, 0.0),
		"category": "none",
	}
	if maximum_first == null or maximum_second == null:
		return details
	var current_frame: int = Engine.get_physics_frames()
	var immediate_frames: int = maxi(ceili(float(Engine.physics_ticks_per_second) * 0.1), 2)
	var first_age: int = maxi(
		current_frame - maximum_first.diagnostic_last_event_physics_frame,
		0
	)
	var second_age: int = maxi(
		current_frame - maximum_second.diagnostic_last_event_physics_frame,
		0
	)
	var category: String = "normal_pile"
	for orb: Orb3D in [maximum_first, maximum_second]:
		var age: int = maxi(current_frame - orb.diagnostic_last_event_physics_frame, 0)
		if age > immediate_frames:
			continue
		if orb.diagnostic_last_event == "merge_result":
			category = "merge_immediate"
			break
		if orb.diagnostic_last_event == "spawn":
			category = "spawn_immediate"
	details["category"] = category
	details["first_event"] = maximum_first.diagnostic_last_event
	details["second_event"] = maximum_second.diagnostic_last_event
	details["first_event_age_frames"] = first_age
	details["second_event_age_frames"] = second_age
	details["first_level"] = maximum_first.level
	details["second_level"] = maximum_second.level
	return details


func _board_occupancy(board: Board3D) -> float:
	var occupied_area: float = 0.0
	for orb: Orb3D in board.get_orbs():
		var radius: float = orb.get_radius()
		occupied_area += PI * radius * radius
	return occupied_area / (Config.data.board_size * Config.data.board_size)


func _occupancy_bin(occupancy: float) -> String:
	if occupancy < 0.2:
		return "0-20"
	if occupancy < 0.4:
		return "20-40"
	if occupancy < 0.6:
		return "40-60"
	return "60+"


func _empty_bins() -> Dictionary:
	var bins: Dictionary = {}
	for bin_name: String in BIN_NAMES:
		bins[bin_name] = {
			"turns": 0,
			"departures": 0,
			"divergences": 0,
			"max_wall_penetration_px": 0.0,
			"max_pair_penetration_px": 0.0,
			"max_pair_penetration_details": {},
			"max_pair_penetration_seed": 0,
			"max_pair_penetration_turn": 0,
			"max_pair_penetration_any_frame_px": 0.0,
			"max_pair_penetration_any_frame_details": {},
			"physics_ms_sum": 0.0,
			"physics_ms_samples": 0,
			"physics_ms_max": 0.0,
			"movement_sum_px": 0.0,
			"movement_samples": 0,
			"below_radius_samples": 0,
			"levels": {},
		}
	return bins


func _finalize_bins(bins: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for bin_name: String in BIN_NAMES:
		var values: Dictionary = bins[bin_name] as Dictionary
		var samples: int = int(values["movement_samples"])
		var levels: Dictionary = {}
		for level_key: String in (values["levels"] as Dictionary):
			var per_level: Dictionary = values["levels"][level_key] as Dictionary
			var level_samples: int = int(per_level["samples"])
			levels[level_key] = {
				"mean_movement_px": _safe_ratio(float(per_level["sum_px"]), level_samples),
				"below_radius_percent": _safe_ratio(float(per_level["below_radius"]) * 100.0, level_samples),
				"samples": level_samples,
			}
		result[bin_name] = {
			"turns": values["turns"],
			"departures": values["departures"],
			"divergences": values["divergences"],
			"max_wall_penetration_px": values["max_wall_penetration_px"],
			"max_pair_penetration_px": values["max_pair_penetration_px"],
			"max_pair_penetration_details": values["max_pair_penetration_details"],
			"max_pair_penetration_seed": values["max_pair_penetration_seed"],
			"max_pair_penetration_turn": values["max_pair_penetration_turn"],
			"max_pair_penetration_any_frame_px": values["max_pair_penetration_any_frame_px"],
			"max_pair_penetration_any_frame_details": values[
				"max_pair_penetration_any_frame_details"
			],
			"physics_ms_mean": _safe_ratio(
				float(values["physics_ms_sum"]),
				int(values["physics_ms_samples"])
			),
			"physics_ms_max": values["physics_ms_max"],
			"physics_ms_samples": values["physics_ms_samples"],
			"mean_movement_px": _safe_ratio(float(values["movement_sum_px"]), samples),
			"below_radius_percent": _safe_ratio(float(values["below_radius_samples"]) * 100.0, samples),
			"movement_samples": samples,
			"levels": levels,
		}
	return result


func _run_determinism_check(seed: int) -> Dictionary:
	var unused_bins_a: Dictionary = _empty_bins()
	var unused_bins_b: Dictionary = _empty_bins()
	var unused_physics_a: Array[float] = []
	var unused_physics_b: Array[float] = []
	var unused_rearrangement_a: Array[float] = []
	var unused_rearrangement_b: Array[float] = []
	var first: Dictionary = await _run_seed(
		seed,
		_determinism_turns,
		unused_bins_a,
		unused_physics_a,
		true,
		unused_rearrangement_a,
		_empty_shock_displacements()
	)
	var second: Dictionary = await _run_seed(
		seed,
		_determinism_turns,
		unused_bins_b,
		unused_physics_b,
		true,
		unused_rearrangement_b,
		_empty_shock_displacements()
	)
	var first_hashes: Array[String] = first["hashes"] as Array[String]
	var second_hashes: Array[String] = second["hashes"] as Array[String]
	var compared_turns: int = mini(first_hashes.size(), second_hashes.size())
	var first_mismatch_turn: int = -1
	for index: int in range(compared_turns):
		if first_hashes[index] != second_hashes[index]:
			first_mismatch_turn = index + 1
			break
	return {
		"seed": seed,
		"requested_turns": _determinism_turns,
		"compared_turns": compared_turns,
		"identical": first_mismatch_turn < 0 and first_hashes.size() == second_hashes.size(),
		"first_mismatch_turn": first_mismatch_turn,
		"run_a_game_over": first["game_over"],
		"run_b_game_over": second["game_over"],
	}


func _state_hash(board: Board3D) -> String:
	var states: Array[String] = []
	for orb: Orb3D in board.get_orbs():
		var format: String = "%d:%d:%.3f:%.3f:%.3f:%.3f:%.3f:%d"
		var values: Array = [
				orb.color,
				orb.level,
				orb.position.x,
				orb.position.y,
				orb.linear_velocity.x,
				orb.linear_velocity.y,
				orb.angular_velocity,
				1 if orb.is_waiting_at_entrance else 0,
			]
		var state: String = format % values
		if _measurement_mode == GameConfig.GameMode.JELLY:
			state += ":%.3f" % orb.jelly_mass
		states.append(state)
	states.sort()
	return "|".join(states).sha256_text()


func _choose_aim_direction(board: Board3D, manager: TurnManager, strategy: String) -> Dictionary:
	var directions: Array[Vector2i] = _directions_except(manager.gravity)
	if strategy == "ag":
		var safe: Array[Vector2i] = []
		for direction: Vector2i in directions:
			if not manager.blocked_directions.has(direction):
				safe.append(direction)
		if not safe.is_empty():
			directions = safe
	var next_batch: Array[Dictionary] = (manager.get_node("%Spawner") as Spawner).peek_next()
	if next_batch.is_empty():
		return {"direction": directions[0], "position": Vector2.ZERO}
	var candidate: Dictionary = next_batch[0]
	var radius: float = Config.data.radius_for_level(int(candidate["level"]))
	var choices: Array[Dictionary] = []
	var best: float = -INF
	for direction: Vector2i in directions:
		var line: Dictionary = board.spawn_line(direction, radius)
		var origin: Vector2 = line["origin"] as Vector2
		var axis: Vector2 = line["axis"] as Vector2
		var extent: float = float(line["extent"])
		if strategy == "ar":
			choices.append({"direction": direction, "position": origin + axis * _skill_rng.randf_range(-extent, extent)})
			continue
		for index: int in range(9):
			var position: Vector2 = origin + axis * lerpf(-extent, extent, float(index) / 8.0)
			var first_distance: float = INF
			var first_orb: Orb3D = null
			var travel: Vector2 = Vector2(direction)
			for orb: Orb3D in board.get_orbs():
				if orb.is_waiting_at_entrance or orb.is_ghost:
					continue
				var delta: Vector2 = orb.position - position
				var along: float = delta.dot(travel)
				var perpendicular: float = absf(delta.dot(axis))
				var contact_radius: float = radius + orb.get_current_radius()
				if along < 0.0 or perpendicular > contact_radius:
					continue
				var collision_distance: float = maxf(0.0, along - sqrt(maxf(contact_radius * contact_radius - perpendicular * perpendicular, 0.0)))
				if collision_distance < first_distance:
					first_distance = collision_distance
					first_orb = orb
			var value: float = 1.0 if first_orb == null else 0.0
			if first_orb != null and first_orb.color == int(candidate["color"]) and ReactionRules.can_react(first_orb.color, first_orb.level, int(candidate["color"]), int(candidate["level"]), Config.data, first_orb.is_timed or bool(candidate.get("timed", false))):
				var outcome: Dictionary = ReactionRules.classify(first_orb.color, first_orb.level, int(candidate["color"]), int(candidate["level"]), Config.data, first_orb.jelly_mass, -1.0, first_orb.is_timed or bool(candidate.get("timed", false)))
				value = 10.0 + float(outcome.get("result_level", maxi(first_orb.level, int(candidate["level"]))))
			if value > best:
				best = value
				choices.clear()
			if is_equal_approx(value, best):
				choices.append({"direction": direction, "position": position})
	return choices[_skill_rng.randi_range(0, choices.size() - 1)]


func _choose_skill_direction(board: Board3D, manager: TurnManager) -> Vector2i:
	var candidates: Array[Vector2i] = _directions_except(manager.gravity)
	if _skill_strategy == "r":
		return _random_direction(candidates)
	var safe_candidates: Array[Vector2i] = []
	for direction: Vector2i in candidates:
		if not manager.blocked_directions.has(direction):
			safe_candidates.append(direction)
	var found_safe_candidate: bool = not safe_candidates.is_empty()
	if not found_safe_candidate:
		safe_candidates = candidates
	if _skill_strategy == "s":
		return _random_direction(safe_candidates)
	var best_count: int = -1
	var best_directions: Array[Vector2i] = []
	for direction: Vector2i in safe_candidates:
		var count: int = _count_skill_reaction_pairs(board, direction)
		if count > best_count:
			best_count = count
			best_directions = [direction]
		elif count == best_count:
			best_directions.append(direction)
	return _random_direction(best_directions)


func _choose_preview_direction(
	board: Board3D,
	manager: TurnManager,
	score_manager: ScoreManager,
	strategy: String
) -> Dictionary:
	var decision_started_usec: int = Time.get_ticks_usec()
	var candidate_directions: Array[Vector2i] = _directions_except(manager.gravity)
	var candidate_positions: Array[Vector2] = []
	if strategy == "al":
		var aimed_directions: Array[Vector2i] = []
		var next_batch: Array[Dictionary] = (manager.get_node("%Spawner") as Spawner).peek_next()
		var radius: float = Config.data.radius_for_level(int(next_batch[0]["level"]))
		for direction: Vector2i in candidate_directions:
			var line: Dictionary = board.spawn_line(direction, radius)
			for fraction: float in [0.1, 0.3, 0.5, 0.7, 0.9]:
				aimed_directions.append(direction)
				candidate_positions.append((line["origin"] as Vector2) + (line["axis"] as Vector2) * lerpf(-float(line["extent"]), float(line["extent"]), fraction))
		candidate_directions = aimed_directions
	var previews: Array[Dictionary] = await _create_preview_fixtures(
		board,
		manager,
		score_manager,
		candidate_directions
	)
	for index: int in range(previews.size()):
		var preview: Dictionary = previews[index]
		var preview_manager: TurnManager = preview["manager"] as TurnManager
		preview_manager.on_swipe_at(candidate_directions[index], candidate_positions[index] if strategy == "al" else Vector2(INF, INF))
	await _wait_for_preview_turns(previews)

	var evaluations: Array[Dictionary] = []
	var best_value: float = -INF
	var best_directions: Array[Vector2i] = []
	var best_indices: Array[int] = []
	var has_fatal: bool = false
	var has_survivor: bool = false
	var minimum_unblocked: int = candidate_directions.size()
	var maximum_unblocked: int = 0
	var minimum_score_gain: int = 2147483647
	var maximum_score_gain: int = -2147483648
	for index: int in range(previews.size()):
		var preview: Dictionary = previews[index]
		var preview_board: Board3D = preview["board"] as Board3D
		var preview_manager: TurnManager = preview["manager"] as TurnManager
		var preview_score: ScoreManager = preview["score_manager"] as ScoreManager
		var game_over: bool = preview_manager.state == TurnManager.State.GAME_OVER
		var final_move_pending: bool = preview_manager.final_move_pending
		var fatal: bool = game_over or final_move_pending
		var unblocked_count: int = _unblocked_selectable_count(preview_manager)
		var score_gain: int = preview_score.score - int(preview["score_before"])
		var space_value: float = (
			float(unblocked_count) * 1000.0
			+ (1.0 - _board_occupancy(preview_board)) * 1000.0
		)
		var value: float = -1000000.0 if game_over else space_value
		if not game_over and preview_manager.final_move_pending:
			value = -500000.0
		if not game_over and strategy in ["l_merge", "al"]:
			value += float(score_gain)
		evaluations.append({
			"direction": candidate_directions[index],
			"game_over": game_over,
			"final_move_pending": final_move_pending,
			"unblocked_direction_count": unblocked_count,
			"score_gain": score_gain,
			"occupancy": _board_occupancy(preview_board),
			"value": value,
		})
		has_fatal = has_fatal or fatal
		has_survivor = has_survivor or not fatal
		minimum_unblocked = mini(minimum_unblocked, unblocked_count)
		maximum_unblocked = maxi(maximum_unblocked, unblocked_count)
		minimum_score_gain = mini(minimum_score_gain, score_gain)
		maximum_score_gain = maxi(maximum_score_gain, score_gain)
		var tie_broken_value: float = value + _skill_rng.randf() * 0.01
		if tie_broken_value > best_value:
			best_value = tie_broken_value
			best_directions = [candidate_directions[index]]
			best_indices = [index]
		elif is_equal_approx(tie_broken_value, best_value):
			best_directions.append(candidate_directions[index])
			best_indices.append(index)

	for preview: Dictionary in previews:
		var viewport: SubViewport = preview["viewport"] as SubViewport
		viewport.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	InputRouter.set_locked(false)
	var chosen_index: int = best_indices[_skill_rng.randi_range(0, best_indices.size() - 1)]
	return {
		"direction": candidate_directions[chosen_index],
		"position": candidate_positions[chosen_index] if strategy == "al" else Vector2(INF, INF),
		"fatal_avoidance": has_fatal and has_survivor,
		"unblocked_direction_spread": maximum_unblocked - minimum_unblocked,
		"score_gain_spread": maximum_score_gain - minimum_score_gain,
		"decision_usec": Time.get_ticks_usec() - decision_started_usec,
		"evaluations": evaluations,
	}


func _create_preview_fixtures(
	source_board: Board3D,
	source_manager: TurnManager,
	source_score: ScoreManager,
	candidate_directions: Array[Vector2i]
) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	for _direction: Vector2i in candidate_directions:
		previews.append(_create_preview_fixture_shell())
	await get_tree().process_frame
	for preview: Dictionary in previews:
		_copy_preview_state(
			source_board,
			source_manager,
			source_score,
			preview
		)
	return previews


func _create_preview_fixture_shell() -> Dictionary:
	_preview_fixture_serial += 1
	var viewport: SubViewport = SubViewport.new()
	viewport.name = "ClassicPreviewWorld%d" % _preview_fixture_serial
	viewport.size = Vector2i.ONE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var fixture_root: Node3D = Node3D.new()
	fixture_root.name = "ClassicPreviewFixture"
	var board: Board3D = BOARD_SCENE.instantiate() as Board3D
	board.name = "Board"
	board.unique_name_in_owner = true
	board.orb_contact_reporting_enabled = _contact_reporting_enabled
	board.orb_continuous_cd_enabled = _continuous_cd_enabled
	board.orb_allow_sleep = _allow_sleep
	board.orb_progressive_growth_enabled = _progressive_growth_enabled
	board.reaction_ghost_enabled = _reaction_ghost_enabled
	fixture_root.add_child(board)
	board.owner = fixture_root
	var resolver: CollisionResolver = RESOLVER_SCRIPT.new() as CollisionResolver
	resolver.name = "CollisionResolver"
	resolver.unique_name_in_owner = true
	fixture_root.add_child(resolver)
	resolver.owner = fixture_root
	var spawner: Spawner = SPAWNER_SCRIPT.new() as Spawner
	spawner.name = "Spawner"
	spawner.unique_name_in_owner = true
	fixture_root.add_child(spawner)
	spawner.owner = fixture_root
	var manager: TurnManager = TURN_MANAGER_SCRIPT.new() as TurnManager
	manager.name = "TurnManager"
	manager.blocked_direction_tracking_enabled = true
	fixture_root.add_child(manager)
	manager.owner = fixture_root
	var score_manager: ScoreManager = SCORE_MANAGER_SCRIPT.new() as ScoreManager
	score_manager.name = "ScoreManager"
	score_manager.unique_name_in_owner = true
	score_manager.save_path = ""
	fixture_root.add_child(score_manager)
	score_manager.owner = fixture_root
	viewport.add_child(fixture_root)
	manager.reaction_ready.connect(score_manager.on_reaction)
	spawner.orb_spawned.connect(score_manager.on_orb_spawned)
	return {
		"viewport": viewport,
		"root": fixture_root,
		"board": board,
		"resolver": resolver,
		"spawner": spawner,
		"manager": manager,
		"score_manager": score_manager,
		"score_before": 0,
	}


func _copy_preview_state(
	source_board: Board3D,
	source_manager: TurnManager,
	source_score: ScoreManager,
	preview: Dictionary
) -> void:
	var target_board: Board3D = preview["board"] as Board3D
	var target_spawner: Spawner = preview["spawner"] as Spawner
	var target_manager: TurnManager = preview["manager"] as TurnManager
	var target_score: ScoreManager = preview["score_manager"] as ScoreManager
	target_board.set_gravity(source_manager.gravity)
	for source_orb: Orb3D in source_board.get_orbs():
		var target_orb: Orb3D = target_board.spawn_orb(
			source_orb.color,
			source_orb.level,
			source_orb.position,
			source_orb.linear_velocity,
			source_orb.generation
		)
		# Preview worlds only need physics and rules. Orb3D._process() updates
		# interpolation, shaders, and meshes without changing the simulation.
		target_orb.set_process(false)
		target_orb.stable_spawn_id = source_orb.stable_spawn_id
		if _measurement_mode == GameConfig.GameMode.JELLY:
			target_orb.set_jelly_mass(source_orb.jelly_mass, Config.data)
		target_orb.get_physics_body().rotation = source_orb.get_physics_body().rotation
		target_orb.angular_velocity = source_orb.angular_velocity
		if source_orb.is_ghost:
			target_orb.enter_ghost_state(Config.data.ghost_alpha)
			target_orb.ghost_elapsed = source_orb.ghost_elapsed
		if source_orb.is_waiting_at_entrance:
			target_orb.enter_entrance_wait(
				source_orb.entrance_preferred_position,
				source_orb.entrance_gravity
			)
	target_board._next_orb_spawn_id = source_board._next_orb_spawn_id
	var source_spawner: Spawner = source_manager.get_node("%Spawner") as Spawner
	target_spawner.seed_used = source_spawner.seed_used
	target_spawner._rng.state = source_spawner._rng.state
	target_spawner._effect_rng.state = source_spawner._effect_rng.state
	target_spawner._bot_rng.state = source_spawner._bot_rng.state
	target_spawner._timed_rng.state = source_spawner._timed_rng.state
	target_spawner._preview_batches.assign(
		source_spawner._preview_batches.duplicate(true)
	)
	target_manager.state = TurnManager.State.WAITING_INPUT
	target_manager.gravity = source_manager.gravity
	target_manager.turn_index = source_manager.turn_index
	target_manager.turn_combo = source_manager.turn_combo
	target_manager.max_combo = source_manager.max_combo
	target_manager.capped_turn_count = source_manager.capped_turn_count
	target_manager.merge_extension_turn_count = source_manager.merge_extension_turn_count
	target_manager.merge_extension_seconds_sum = source_manager.merge_extension_seconds_sum
	target_manager.merge_extension_seconds_max = source_manager.merge_extension_seconds_max
	target_manager.merge_extension_capped_turn_count = (
		source_manager.merge_extension_capped_turn_count
	)
	target_manager.blocked_directions.assign(source_manager.blocked_directions)
	target_manager.game_over_details = source_manager.game_over_details.duplicate(true)
	target_manager.final_move_pending = source_manager.final_move_pending
	target_manager.final_move_active = source_manager.final_move_active
	target_manager.final_move_count = source_manager.final_move_count
	target_manager.final_move_success_count = source_manager.final_move_success_count
	target_manager.settle_elapsed = 0.0
	target_manager._stable_time = 0.0
	target_manager._is_initial_settle = false
	target_score.score = source_score.score
	target_score.best_score = source_score.best_score
	target_score.max_level_reached = source_score.max_level_reached
	preview["score_before"] = source_score.score


func _wait_for_preview_turns(previews: Array[Dictionary]) -> void:
	var max_frames: int = ceili(float(Engine.physics_ticks_per_second) * WAIT_TIMEOUT_SECONDS)
	for _frame: int in range(max_frames):
		await get_tree().physics_frame
		var all_finished: bool = true
		for preview: Dictionary in previews:
			var preview_board: Board3D = preview["board"] as Board3D
			for preview_orb: Orb3D in preview_board.get_orbs():
				preview_orb.set_process(false)
			var manager: TurnManager = preview["manager"] as TurnManager
			if (
				manager.state != TurnManager.State.WAITING_INPUT
				and manager.state != TurnManager.State.GAME_OVER
			):
				all_finished = false
				break
		if all_finished:
			return
	_had_runner_error = true
	push_error("CLASSIC preview fixtures exceeded the turn timeout")
	for preview: Dictionary in previews:
		_freeze_orbs(preview["board"] as Board3D)


func _random_direction(candidates: Array[Vector2i]) -> Vector2i:
	if candidates.is_empty():
		return Vector2i.DOWN
	return candidates[_skill_rng.randi_range(0, candidates.size() - 1)]


func _next_pattern_direction(turn_offset: int, current_gravity: Vector2i) -> Vector2i:
	for pattern_step: int in range(DIRECTION_PATTERN.size()):
		var pattern_index: int = (turn_offset + pattern_step) % DIRECTION_PATTERN.size()
		var direction: Vector2i = DIRECTION_PATTERN[pattern_index]
		if direction != current_gravity:
			return direction
	return Vector2i.ZERO


func _directions_except(current_gravity: Vector2i) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for direction: Vector2i in OrbTypes.DIRECTIONS:
		if direction != current_gravity:
			candidates.append(direction)
	return candidates


func _unblocked_selectable_count(manager: TurnManager) -> int:
	var count: int = 0
	for direction: Vector2i in _directions_except(manager.gravity):
		if not manager.blocked_directions.has(direction):
			count += 1
	return count


func _count_skill_reaction_pairs(board: Board3D, direction: Vector2i) -> int:
	var count: int = 0
	var orbs: Array[Orb3D] = board.get_orbs()
	for first_index: int in range(orbs.size()):
		var first: Orb3D = orbs[first_index]
		if first.is_ghost or first.is_waiting_at_entrance:
			continue
		for second_index: int in range(first_index + 1, orbs.size()):
			var second: Orb3D = orbs[second_index]
			if second.is_ghost or second.is_waiting_at_entrance:
				continue
			var reaction: Dictionary = ReactionRules.classify(
				first.color,
				first.level,
				second.color,
				second.level,
				Config.data,
				first.jelly_mass,
				second.jelly_mass,
				first.is_timed or second.is_timed
			)
			var reaction_type: ReactionRules.Type = reaction["type"] as ReactionRules.Type
			if (
				reaction_type != ReactionRules.Type.MERGE
				and reaction_type != ReactionRules.Type.MAX_CLEAR
				and reaction_type != ReactionRules.Type.BLAST
			):
				continue
			var offset: Vector2 = second.position - first.position
			var maximum_distance: float = (
				first.get_current_radius() + second.get_current_radius()
			) * 3.0
			if offset.is_zero_approx() or offset.length() > maximum_distance:
				continue
			if absf(offset.normalized().dot(Vector2(direction))) >= 0.8:
				count += 1
	return count


func _count_touching_jelly_merge_pairs(board: Board3D) -> int:
	var count: int = 0
	var orbs: Array[Orb3D] = board.get_orbs()
	for first_index: int in range(orbs.size()):
		var first: Orb3D = orbs[first_index]
		if first.consumed or first.is_ghost or first.is_waiting_at_entrance:
			continue
		for second_index: int in range(first_index + 1, orbs.size()):
			var second: Orb3D = orbs[second_index]
			if second.consumed or second.is_ghost or second.is_waiting_at_entrance:
				continue
			var contact_distance: float = (
				first.get_current_radius()
				+ second.get_current_radius()
				+ CollisionResolver.GEOMETRIC_CONTACT_TOLERANCE
			)
			if first.position.distance_squared_to(second.position) > contact_distance * contact_distance:
				continue
			var reaction: Dictionary = ReactionRules.classify(
				first.color,
				first.level,
				second.color,
				second.level,
				Config.data,
				first.jelly_mass,
				second.jelly_mass,
				first.is_timed or second.is_timed
			)
			var reaction_type: ReactionRules.Type = reaction["type"] as ReactionRules.Type
			if reaction_type in [ReactionRules.Type.MERGE, ReactionRules.Type.MAX_CLEAR]:
				count += 1
	return count


func _state_rows(board: Board3D) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for orb: Orb3D in board.get_orbs():
		rows.append({
			"color": orb.color,
			"level": orb.level,
			"position_x": orb.position.x,
			"position_y": orb.position.y,
			"velocity_x": orb.linear_velocity.x,
			"velocity_y": orb.linear_velocity.y,
			"angular_velocity": orb.angular_velocity,
			"waiting": orb.is_waiting_at_entrance,
			"jelly_mass": orb.jelly_mass if _measurement_mode == GameConfig.GameMode.JELLY else 0.0,
		})
	return rows


func _engine_counts(turn: int, board: Board3D) -> Dictionary:
	var orbs_node: Node = board.get_node("Orbs")
	return {
		"turn": turn,
		"active_orbs": board.get_orbs().size(),
		"orb_child_nodes": orbs_node.get_child_count(),
		"object_count": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"node_count": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphan_node_count": int(
			Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		),
		"resource_count": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
	}


func _safe_ratio(numerator: float, denominator: int) -> float:
	return 0.0 if denominator == 0 else numerator / float(denominator)


func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for value: float in values:
		total += value
	return total / float(values.size())


func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	var index: int = clampi(roundi(float(sorted.size() - 1) * ratio), 0, sorted.size() - 1)
	return sorted[index]


func _write_report(report: Dictionary) -> void:
	var absolute_directory: String = ProjectSettings.globalize_path("res://artifacts")
	DirAccess.make_dir_recursive_absolute(absolute_directory)
	var file: FileAccess = FileAccess.open(_report_path, FileAccess.WRITE)
	if file == null:
		_had_runner_error = true
		push_error("Could not write Jolt report to %s" % _report_path)
		return
	file.store_string(JSON.stringify(report, "\t"))


func _should_use_tap_blast_bot(manager: TurnManager, board: Board3D) -> bool:
	if _tap_blast_bot_mode == "all":
		return true
	if _tap_blast_bot_mode != "save":
		return false
	if manager.final_move_pending:
		return true
	for orb: Orb3D in board.get_orbs():
		if orb.is_waiting_at_entrance:
			return true
	return false


func _select_high_level_orb(manager: TurnManager, board: Board3D) -> Orb3D:
	var selected: Orb3D = null
	var selected_clean_count: int = -1
	for orb: Orb3D in board.get_orbs():
		if not manager._collision_resolver.is_jelly_tap_blast_candidate(orb):
			continue
		var clean_count: int = manager._collision_resolver.jelly_tap_clean_count(orb)
		if (
			selected == null
			or clean_count > selected_clean_count
			or (
				clean_count == selected_clean_count
				and (
					orb.level > selected.level
					or (
						orb.level == selected.level
						and orb.stable_spawn_id < selected.stable_spawn_id
					)
				)
			)
		):
			selected = orb
			selected_clean_count = clean_count
	return selected


func _use_high_level_orbs_without_turn(manager: TurnManager, board: Board3D) -> void:
	while manager.state == TurnManager.State.WAITING_INPUT:
		if not _should_use_tap_blast_bot(manager, board):
			return
		var selected: Orb3D = _select_high_level_orb(manager, board)
		if selected == null or not manager.try_tap_blast_orb(selected):
			return
		if not await _wait_for_state(manager, TurnManager.State.WAITING_INPUT):
			_had_runner_error = true
			return


func _apply_jelly_level_profile(profile: String) -> void:
	match profile:
		"D":
			_apply_legacy_score_profile()
		"M":
			Config.data.orb_max_level = 7
			Config.data.jelly_level_masses = PackedFloat32Array()
			Config.data.level_radii = PackedFloat32Array([25, 40, 60, 85, 100, 120, 140])
			Config.data.level_scores = PackedInt32Array([2, 4, 8, 16, 32, 64, 128])
			Config.data.jelly_blast_min_level = 6
			Config.data.jelly_blast_requires_same_level = true
			Config.data.jelly_tap_blast_min_level = 7
			Config.data.orb_friction_by_level = PackedFloat32Array()
			Config.data.blast_push_radius_by_level = PackedFloat32Array([0, 0, 0, 0.3, 0.55, 1, 1])
			Config.data.gravity_level_scale = 0.05
			Config.data.shock_level_scale = 0.3
			Config.data.jelly_merge_level_gap = 1
			_apply_legacy_score_profile()
		"A":
			Config.data.orb_max_level = 10
			Config.data.jelly_level_masses = PackedFloat32Array([1, 2, 4, 8, 16, 32, 64, 128, 256, 512])
			Config.data.level_radii = PackedFloat32Array([25, 40, 47, 55, 64, 75, 88, 102, 120, 140])
			Config.data.level_scores = PackedInt32Array([2, 4, 8, 16, 32, 64, 128, 256, 512, 1024])
			Config.data.jelly_blast_min_level = 10
			Config.data.jelly_blast_requires_same_level = true
			Config.data.jelly_tap_blast_min_level = 10
			Config.data.orb_friction_by_level = PackedFloat32Array()
			Config.data.blast_push_radius_by_level = PackedFloat32Array([0, 0, 0, 0.3, 0.55, 1, 1, 1, 1, 1])
			Config.data.gravity_level_scale = 0.0333
			Config.data.shock_level_scale = 0.2
			Config.data.jelly_merge_level_gap = 1
			_apply_legacy_score_profile()
		"B":
			Config.data.orb_max_level = 10
			Config.data.jelly_level_masses = PackedFloat32Array([1, 2, 3, 5, 7, 11, 17, 27, 42, 64])
			Config.data.level_radii = PackedFloat32Array([25, 40, 52, 68, 80, 92, 102, 115, 128, 140])
			Config.data.level_scores = PackedInt32Array([2, 4, 6, 10, 14, 22, 34, 54, 84, 128])
			Config.data.jelly_blast_min_level = 10
			Config.data.jelly_blast_requires_same_level = true
			Config.data.jelly_tap_blast_min_level = 10
			Config.data.orb_friction_by_level = PackedFloat32Array()
			Config.data.blast_push_radius_by_level = PackedFloat32Array([0, 0, 0, 0.3, 0.55, 1, 1, 1, 1, 1])
			Config.data.gravity_level_scale = 0.0333
			Config.data.shock_level_scale = 0.2
			Config.data.jelly_merge_level_gap = 1
			_apply_legacy_score_profile()
		_:
			_had_runner_error = true
			push_error("Unknown JELLY level profile: %s" % profile)


func _apply_legacy_score_profile() -> void:
	Config.data.blast_score_factor = 5.0
	Config.data.jelly_tap_blast_score_factor = 1.0
	Config.data.jelly_tap_blast_uses_turn = false
	Config.data.jelly_tap_clean_max_level = 0
	Config.data.jelly_tap_effect_modes = PackedInt32Array()
	_jelly_tap_effect_profile = "push"


func _apply_arguments() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument == "--jolt-smoke":
			_ticks = [240]
			_seeds = [101]
			_max_turns = 3
			_determinism_turns = 3
			_report_path = "res://artifacts/jolt3d_smoke.json"
		elif argument.begins_with("--jolt-ticks="):
			_ticks = _parse_int_list(argument.trim_prefix("--jolt-ticks="))
		elif argument.begins_with("--jolt-seeds="):
			_seeds = _parse_int_list(argument.trim_prefix("--jolt-seeds="))
		elif argument.begins_with("--jolt-max-turns="):
			_max_turns = maxi(argument.trim_prefix("--jolt-max-turns=").to_int(), 1)
		elif argument == "--jolt-turn-progress":
			_turn_progress_enabled = true
		elif argument.begins_with("--jolt-determinism-turns="):
			_determinism_turns = maxi(
				argument.trim_prefix("--jolt-determinism-turns=").to_int(),
				1
			)
		elif argument.begins_with("--jolt-output="):
			_report_path = argument.trim_prefix("--jolt-output=")
		elif argument.begins_with("--jelly-level-profile="):
			_apply_jelly_level_profile(argument.trim_prefix("--jelly-level-profile=").to_upper())
		elif argument.begins_with("--jelly-aim="):
			Config.data.jelly_aim_enabled = argument.trim_prefix("--jelly-aim=").to_lower() == "on"
		elif argument.begins_with("--jelly-aim-rain-interval="):
			Config.data.jelly_aim_rain_interval_turns = argument.trim_prefix("--jelly-aim-rain-interval=").to_int()
		elif argument == "--jelly-tap-blast-bot":
			_tap_blast_bot_mode = "all"
		elif argument.begins_with("--jelly-tap-blast-bot="):
			var bot_mode: String = argument.trim_prefix("--jelly-tap-blast-bot=").to_lower()
			if bot_mode in ["none", "save", "all"]:
				_tap_blast_bot_mode = bot_mode
			else:
				_had_runner_error = true
				push_error("Unknown tap blast bot mode: %s" % bot_mode)
		elif argument.begins_with("--spawn-count="):
			Config.data.spawn_count_per_turn = maxi(
				argument.trim_prefix("--spawn-count=").to_int(),
				1
			)
		elif argument.begins_with("--spawn-ramp-turns="):
			Config.data.spawn_count_ramp_turns = maxi(
				argument.trim_prefix("--spawn-ramp-turns=").to_int(),
				0
			)
		elif argument.begins_with("--spawn-count-max="):
			Config.data.spawn_count_max = maxi(
				argument.trim_prefix("--spawn-count-max=").to_int(),
				0
			)
		elif argument.begins_with("--spawn-level-costs="):
			Config.data.spawn_level_costs = PackedInt32Array(
				_parse_int_list(argument.trim_prefix("--spawn-level-costs="))
			)
		elif argument.begins_with("--turn-start-colors="):
			Config.data.turn_start_colors = maxi(
				argument.trim_prefix("--turn-start-colors=").to_int(),
				1
			)
		elif argument.begins_with("--turn-color-unlock-turns="):
			Config.data.turn_color_unlock_turns.assign(
				_parse_int_list(argument.trim_prefix("--turn-color-unlock-turns="))
			)
		elif argument.begins_with("--level-radii="):
			Config.data.level_radii = _parse_float_list(
				argument.trim_prefix("--level-radii=")
			)
		elif argument.begins_with("--mass-exponent="):
			Config.data.mass_exponent = argument.trim_prefix("--mass-exponent=").to_float()
		elif argument.begins_with("--gravity-level-scale="):
			Config.data.gravity_level_scale = argument.trim_prefix(
				"--gravity-level-scale="
			).to_float()
		elif argument.begins_with("--gravity-strength="):
			Config.data.gravity_strength = argument.trim_prefix(
				"--gravity-strength="
			).to_float()
		elif argument.begins_with("--physics-friction="):
			var friction: float = argument.trim_prefix("--physics-friction=").to_float()
			Config.data.orb_friction = friction
			Config.data.wall_friction = friction
		elif argument.begins_with("--orb-friction-by-level="):
			var friction_table: String = argument.trim_prefix("--orb-friction-by-level=")
			Config.data.orb_friction_by_level = (
				PackedFloat32Array()
				if friction_table == "none"
				else _parse_float_list(friction_table)
			)
		elif argument.begins_with("--physics-angular-damp="):
			Config.data.orb_angular_damp = argument.trim_prefix(
				"--physics-angular-damp="
			).to_float()
		elif argument.begins_with("--physics-gravity-turn-diagonal-time="):
			Config.data.gravity_turn_diagonal_time = argument.trim_prefix(
				"--physics-gravity-turn-diagonal-time="
			).to_float()
		elif argument.begins_with("--shock-impulse="):
			Config.data.shock_impulse = argument.trim_prefix("--shock-impulse=").to_float()
		elif argument.begins_with("--shock-radius-factor="):
			Config.data.shock_radius_factor = argument.trim_prefix(
				"--shock-radius-factor="
			).to_float()
		elif argument.begins_with("--shock-level-scale="):
			Config.data.shock_level_scale = argument.trim_prefix(
				"--shock-level-scale="
			).to_float()
		elif argument.begins_with("--shock-jackpot-scale="):
			Config.data.shock_jackpot_scale = argument.trim_prefix(
				"--shock-jackpot-scale="
			).to_float()
		elif argument == "--blast=on":
			Config.data.blast_enabled = true
		elif argument == "--blast=off":
			Config.data.blast_enabled = false
		elif argument.begins_with("--blast-speed="):
			Config.data.blast_speed = argument.trim_prefix("--blast-speed=").to_float()
		elif argument.begins_with("--blast-far-factor="):
			Config.data.blast_far_factor = argument.trim_prefix(
				"--blast-far-factor="
			).to_float()
		elif argument.begins_with("--blast-gravity-pause-time="):
			Config.data.blast_gravity_pause_time = maxf(
				argument.trim_prefix("--blast-gravity-pause-time=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-tap-common-push="):
			Config.data.jelly_tap_common_push = (
				argument.trim_prefix("--jelly-tap-common-push=") == "on"
			)
		elif argument.begins_with("--jelly-tap-lift-speed="):
			Config.data.jelly_tap_lift_speed = maxf(
				argument.trim_prefix("--jelly-tap-lift-speed=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-tap-push-radius-factor="):
			Config.data.jelly_tap_push_radius_factor = maxf(
				argument.trim_prefix("--jelly-tap-push-radius-factor=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-tap-push-speed="):
			Config.data.jelly_tap_push_speed = maxf(
				argument.trim_prefix("--jelly-tap-push-speed=").to_float(),
				0.0
			)
		elif argument.begins_with("--blast-min-level="):
			Config.data.blast_min_level = maxi(
				argument.trim_prefix("--blast-min-level=").to_int(),
				1
			)
		elif argument.begins_with("--jelly-blast-min-level="):
			Config.data.jelly_blast_min_level = clampi(
				argument.trim_prefix("--jelly-blast-min-level=").to_int(),
				0,
				Config.data.orb_max_level
			)
		elif argument.begins_with("--jelly-blast-pair-top-min-level="):
			Config.data.jelly_blast_pair_top_min_level = clampi(
				argument.trim_prefix("--jelly-blast-pair-top-min-level=").to_int(),
				0,
				Config.data.orb_max_level
			)
		elif argument.begins_with("--jelly-tap-blast-min-level="):
			Config.data.jelly_tap_blast_min_level = clampi(
				argument.trim_prefix("--jelly-tap-blast-min-level=").to_int(),
				0,
				Config.data.orb_max_level
			)
		elif argument.begins_with("--jelly-tap-split-level="):
			var level: int = argument.trim_prefix("--jelly-tap-split-level=").to_int()
			if level >= 0:
				Config.data.jelly_tap_split_level = mini(level, Config.data.orb_max_level)
		elif argument.begins_with("--jelly-tap-split-count="):
			var count: int = argument.trim_prefix("--jelly-tap-split-count=").to_int()
			if count >= 0:
				Config.data.jelly_tap_split_count = count
		elif argument.begins_with("--blast-score-factor="):
			Config.data.blast_score_factor = maxf(
				argument.trim_prefix("--blast-score-factor=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-tap-blast-score-factor="):
			Config.data.jelly_tap_blast_score_factor = maxf(
				argument.trim_prefix("--jelly-tap-blast-score-factor=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-tap-blast-uses-turn="):
			Config.data.jelly_tap_blast_uses_turn = (
				argument.trim_prefix("--jelly-tap-blast-uses-turn=") == "on"
			)
		elif argument.begins_with("--jelly-tap-clean-max-level="):
			Config.data.jelly_tap_clean_max_level = clampi(
				argument.trim_prefix("--jelly-tap-clean-max-level=").to_int(),
				0,
				Config.data.orb_max_level
			)
		elif argument.begins_with("--jelly-tap-clean-zone-rule="):
			Config.data.jelly_tap_clean_zone_rule = (
				argument.trim_prefix("--jelly-tap-clean-zone-rule=") == "on"
			)
		elif argument.begins_with("--jelly-tap-rest-clean-count="):
			Config.data.jelly_tap_rest_clean_count = maxi(
				argument.trim_prefix("--jelly-tap-rest-clean-count=").to_int(),
				0
			)
		elif argument.begins_with("--jelly-tap-grow-min-clean="):
			Config.data.jelly_tap_grow_min_clean = maxi(
				argument.trim_prefix("--jelly-tap-grow-min-clean=").to_int(),
				0
			)
		elif argument.begins_with("--jelly-tap-effect-modes="):
			_jelly_tap_effect_profile = argument.trim_prefix(
				"--jelly-tap-effect-modes="
			).to_lower()
			match _jelly_tap_effect_profile:
				"push":
					Config.data.jelly_tap_effect_modes = PackedInt32Array()
				"none":
					Config.data.jelly_tap_effect_modes = PackedInt32Array([1, 1, 1, 1, 1, 1])
				"color":
					Config.data.jelly_tap_effect_modes = PackedInt32Array([2, 3, 4, 5, 6, 7])
				"four":
					Config.data.jelly_tap_effect_modes = PackedInt32Array([2, 3, 7, 6, 1, 1])
				_:
					_had_runner_error = true
					push_error("Unknown jelly tap effect profile: %s" % _jelly_tap_effect_profile)
		elif argument.begins_with("--jelly-blast-requires-same-level="):
			Config.data.jelly_blast_requires_same_level = (
				argument.trim_prefix("--jelly-blast-requires-same-level=") == "on"
			)
		elif argument.begins_with("--jelly-merge-duration="):
			Config.data.jelly_merge_duration = maxf(
				argument.trim_prefix("--jelly-merge-duration=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-merge-extension-max="):
			Config.data.jelly_merge_extension_max = maxf(
				argument.trim_prefix("--jelly-merge-extension-max=").to_float(),
				0.0
			)
		elif argument.begins_with("--jelly-merge-level-gap="):
			Config.data.jelly_merge_level_gap = maxi(
				argument.trim_prefix("--jelly-merge-level-gap=").to_int(),
				0
			)
		elif argument.begins_with("--jelly-merge-wide-gap-min-level="):
			Config.data.jelly_merge_wide_gap_min_level = maxi(
				argument.trim_prefix("--jelly-merge-wide-gap-min-level=").to_int(),
				0
			)
		elif argument.begins_with("--jelly-timed-enabled="):
			Config.data.jelly_timed_enabled = (
				argument.trim_prefix("--jelly-timed-enabled=") == "on"
			)
		elif argument.begins_with("--jelly-timed-turns="):
			Config.data.jelly_timed_turns = maxi(
				argument.trim_prefix("--jelly-timed-turns=").to_int(),
				1
			)
		elif argument.begins_with("--jelly-timed-level="):
			Config.data.jelly_timed_level = clampi(
				argument.trim_prefix("--jelly-timed-level=").to_int(),
				1,
				Config.data.orb_max_level
			)
		elif argument.begins_with("--jelly-timed-burst-count="):
			Config.data.jelly_timed_burst_count = maxi(
				argument.trim_prefix("--jelly-timed-burst-count=").to_int(),
				1
			)
		elif argument.begins_with("--jelly-timed-stone-enabled="):
			Config.data.jelly_timed_stone_enabled = (
				argument.trim_prefix("--jelly-timed-stone-enabled=") == "on"
			)
		elif argument.begins_with("--jelly-timed-stone-turns="):
			Config.data.jelly_timed_stone_turns = maxi(
				argument.trim_prefix("--jelly-timed-stone-turns=").to_int(),
				1
			)
		elif argument.begins_with("--blast-push-radius-by-level="):
			Config.data.blast_push_radius_by_level = _parse_float_list(
				argument.trim_prefix("--blast-push-radius-by-level=")
			)
		elif argument == "--color-effects=on":
			Config.data.color_effects_enabled = true
		elif argument == "--color-effects=off":
			Config.data.color_effects_enabled = false
		elif argument == "--opposites=none":
			Config.data.opposite_pairs = []
		elif argument == "--opposites=red-blue":
			Config.data.opposite_pairs = [
				Vector2i(OrbTypes.OrbColor.RED, OrbTypes.OrbColor.BLUE),
			]
		elif argument == "--jolt-no-ccd":
			_continuous_cd_enabled = false
		elif argument == "--jolt-allow-sleep":
			_allow_sleep = true
		elif argument == "--jolt-no-contact-reporting":
			_contact_reporting_enabled = false
		elif argument == "--jolt-growth":
			_progressive_growth_enabled = true
		elif argument == "--jolt-no-reaction-ghost":
			_reaction_ghost_enabled = false
		elif argument == "--jolt-reaction-ghost":
			_reaction_ghost_enabled = true
		elif argument == "--jolt-record-hashes":
			_record_seed_hashes = true
		elif argument == "--jolt-frame-pair-scan":
			_scan_pairs_each_frame = true
		elif argument == "--jolt-no-determinism":
			_skip_determinism = true
		elif argument.begins_with("--skill-strategy="):
			_skill_strategy = argument.trim_prefix("--skill-strategy=").to_lower()
			if _skill_strategy not in ["r", "s", "g", "l_space", "l_merge", "ar", "ag", "al"]:
				_had_runner_error = true
				push_error("Unknown skill strategy: %s" % _skill_strategy)
		elif argument.begins_with("--game-mode="):
			var mode_name: String = argument.trim_prefix("--game-mode=").to_lower()
			if mode_name == "jelly":
				_measurement_mode = GameConfig.GameMode.JELLY
				Config.data.game_mode = GameConfig.GameMode.JELLY
			elif mode_name == "turn" or mode_name == "classic":
				_measurement_mode = GameConfig.GameMode.TURN
				Config.data.game_mode = GameConfig.GameMode.TURN
			else:
				_had_runner_error = true
				push_error("Unknown measurement game mode: %s" % mode_name)


func _mode_name(mode: GameConfig.GameMode) -> String:
	return "jelly" if mode == GameConfig.GameMode.JELLY else "classic"


func _timed_jelly_remaining_count(board: Board3D) -> int:
	var count: int = 0
	for orb: Orb3D in board.get_orbs():
		if orb.is_timed:
			count += 1
	return count


func _timed_stone_remaining_count(board: Board3D) -> int:
	var count: int = 0
	for orb: Orb3D in board.get_orbs():
		if orb.is_timed_stone:
			count += 1
	return count


func _record_timed_stone_ids(board: Board3D) -> void:
	for orb: Orb3D in board.get_orbs():
		if orb.is_timed_stone:
			_seed_timed_stone_ids[orb.stable_spawn_id] = true


func _parse_int_list(csv: String) -> Array[int]:
	var result: Array[int] = []
	for raw_value: String in csv.split(",", false):
		result.append(raw_value.strip_edges().to_int())
	return result


func _parse_float_list(csv: String) -> PackedFloat32Array:
	var result: PackedFloat32Array = PackedFloat32Array()
	for raw_value: String in csv.split(",", false):
		result.append(raw_value.strip_edges().to_float())
	return result
