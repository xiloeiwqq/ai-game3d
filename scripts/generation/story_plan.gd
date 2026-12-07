extends RefCounted

const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const ACTIONS := ["talk", "read", "use", "collect"]

static func after_gate(stages: Array, opened_after: int) -> int:
	for index in range(opened_after, stages.size()):
		if stages[index].action == "talk":
			return index
	return opened_after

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
		if stage.has("model") and not GeneratedModel.valid(stage.model, story.stages.size()):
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

static func requested_actions(description: String) -> Array[String]:
	var actions: Array[String] = []
	var commands := RegEx.create_from_string("(*UCP)(?i)(?:^\\s*|[.!?;,:\\n]\\s*|\\b(?:сначала|затем|потом|и|then|next|and)\\s+)(?:лично\\s+)?(?:(?<read>прочитай|прочти|read)|(?<use>включи|активируй|настрой|нажми|используй|открой|turn on|activate|press|open)|(?<talk>поговори|пообщайся|(?:talk|speak)\\s+(?:to|with))|(?<collect>собери|подбери|collect|pick up)(?!\\s+(?:[\\p{L}-]+\\s+){0,3}(?:мир|миры|карту|уровень|игру)\\b))\\b")
	for command in commands.search_all(description):
		for action in ACTIONS:
			if not command.get_string(action).is_empty():
				actions.append(action)
				break
	return actions

static func allows_additional_actions(description: String) -> bool:
	var extra := RegEx.create_from_string("(*UCP)(?i)\\b(?:придумай|добавь|нужн\\p{L}*|пусть\\s+будет|come up with|add|include)\\s+(?:[\\p{L}\\d-]+\\s+){0,6}(?:квест\\p{L}*|задани\\p{L}*|испытани\\p{L}*|этап\\p{L}*|quests?|objectives?|stages?)\\b")
	return extra.search(description) != null

static func apply_requested_order(story: Dictionary, actions: Array[String]) -> bool:
	if actions.is_empty():
		return true
	var pending: Array = story.stages.duplicate()
	var ordered: Array[Dictionary] = []
	for action in actions:
		for index in pending.size():
			if pending[index].action == action:
				ordered.append(pending.pop_at(index))
				break
	if ordered.size() != actions.size():
		return false
	story.stages = ordered
	return true

static func _text(entry: Dictionary, key: String, limit: int) -> bool:
	var value = entry.get(key)
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

