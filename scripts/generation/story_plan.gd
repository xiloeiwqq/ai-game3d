extends RefCounted

const ACTIONS := ["talk", "read", "use"]

static func is_valid(story: Variant) -> bool:
	if not story is Dictionary or not story.get("stages") is Array or not story.get("endings") is Array:
		return false
	if story.stages.size() > 10 or story.endings.size() > 3 or (story.stages.is_empty() and not story.endings.is_empty()):
		return false
	for stage in story.stages:
		if not stage is Dictionary or stage.get("action") not in ACTIONS:
			return false
		if not (_text(stage, "objective", 84) and _text(stage, "target", 36) and _text(stage, "location", 48) and _text(stage, "text", 300)):
			return false
	for ending in story.endings:
		if not ending is Dictionary or not (_text(ending, "choice", 55) and _text(ending, "result", 250)):
			return false
	return true

static func combine_consecutive_conversations(story: Dictionary) -> void:
	var stages: Array[Dictionary] = []
	for stage in story.stages:
		if not stages.is_empty() and stage.action == "talk":
			var previous := stages[-1]
			if previous.action == "talk" and previous.target.strip_edges().to_lower() == stage.target.strip_edges().to_lower():
				var combined := "%s\n%s" % [previous.text, stage.text]
				if combined.length() <= 300:
					previous.text = combined
					previous.location = stage.location
					continue
		stages.append(stage)
	story.stages = stages

static func _text(entry: Dictionary, key: String, limit: int) -> bool:
	var value = entry.get(key)
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

