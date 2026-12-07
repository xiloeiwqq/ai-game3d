extends Node

signal collection_changed(current: int, total: int)
signal toast_requested(message: String)
signal exit_activation_changed(active: bool)
signal world_reset
signal story_opened(stage: Dictionary)
signal discovery_opened(entry: Dictionary)
signal story_changed
signal story_finished

var story_step := 0
var story_ending := ""

var current_world: Dictionary = {}
var current_description := ""
var generation_mode := "offline"
var collected_ids: Dictionary = {}
var level_started_at := 0
var last_completion_seconds := 0.0
var last_save_path := ""

func begin_world(world_data: Dictionary, description: String, mode: String) -> void:
	current_world = world_data.duplicate(true)
	current_description = description
	generation_mode = mode
	collected_ids.clear()
	story_step = 0
	story_ending = ""
	level_started_at = Time.get_ticks_msec()
	last_completion_seconds = 0.0
	world_reset.emit()
	collection_changed.emit(0, required_collectibles())
	exit_activation_changed.emit(can_exit())

func collect(item_id: String) -> bool:
	if collected_ids.has(item_id) or not can_collect():
		return false
	collected_ids[item_id] = true
	collection_changed.emit(collected_ids.size(), required_collectibles())
	if has_story() and collected_ids.size() == required_collectibles():
		toast_requested.emit(current_world.story.stages[story_step].text)
		advance_story()
	if can_exit():
		exit_activation_changed.emit(true)
		toast_requested.emit("Все артефакты найдены — выход активирован!")
	return true

func can_exit() -> bool:
	return current_world.get("exit") is Dictionary and (not has_story() or story_completed()) and collected_ids.size() >= required_collectibles()

func can_collect() -> bool:
	return not has_story() or (not story_completed() and current_world.story.stages[story_step].action == "collect")

func required_collectibles() -> int:
	return current_world.get("collectibles", []).size()

func objective_text() -> String:
	if has_story() and not story_completed():
		var stage: Dictionary = current_world.story.stages[story_step]
		return "%d/%d · %s · %s" % [story_step + 1, current_world.story.stages.size(), stage.objective, stage.location]
	var total := required_collectibles()
	if current_world.get("exit") is Dictionary:
		return "Доберись до выхода" if total == 0 else "Собери предметы и доберись до выхода"
	return "Свободное исследование" if total == 0 else "Найди предметы"

func has_story() -> bool:
	return current_world.has("story")

func story_completed() -> bool:
	return has_story() and story_step >= current_world.story.stages.size()

func advance_story(ending_index: int = -1) -> void:
	if not has_story() or story_completed():
		return
	if story_step + 1 == current_world.story.stages.size():
		var endings: Array = current_world.story.endings
		if not endings.is_empty():
			if ending_index < 0 or ending_index >= endings.size():
				return
			story_ending = endings[ending_index].result
		else:
			story_ending = current_world.story.stages[story_step].text
	story_step += 1
	story_changed.emit()
	if story_completed():
		exit_activation_changed.emit(can_exit())
		story_finished.emit()

func finish_world() -> float:
	last_completion_seconds = maxf(0.0, (Time.get_ticks_msec() - level_started_at) / 1000.0)
	return last_completion_seconds

func elapsed_seconds() -> float:
	if level_started_at <= 0:
		return 0.0
	return maxf(0.0, (Time.get_ticks_msec() - level_started_at) / 1000.0)

func clear_world() -> void:
	current_world.clear()
	current_description = ""
	collected_ids.clear()
	story_step = 0
	story_ending = ""
	level_started_at = 0
	last_completion_seconds = 0.0
	world_reset.emit()

func reset_for_replay() -> void:
	collected_ids.clear()
	story_step = 0
	story_ending = ""
	level_started_at = Time.get_ticks_msec()
	last_completion_seconds = 0.0
	world_reset.emit()
	collection_changed.emit(0, required_collectibles())
	exit_activation_changed.emit(can_exit())
