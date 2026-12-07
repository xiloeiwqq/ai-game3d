extends RefCounted

# The constrained layout decoder can choose only scenery justified by the user's
# description. Primitives stay available to assemble subjects without a special mesh.
const PRIMITIVES := ["box", "cylinder", "cone", "sphere", "ring", "boulder"]
const OTHER := ["water", "lava", "terrain", "composition"]
const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const Animals := preload("res://scripts/generation/builtin_animals.gd")
const Characters := preload("res://scripts/generation/builtin_characters.gd")
const DESIGNED := GeneratedModel.KINDS + ["pickup"]
const MAX_REPLY_MOTIFS := 12
const QUANTITIES := {
	"один": 1, "одна": 1, "одно": 1, "одного": 1, "одну": 1, "одним": 1, "одной": 1,
	"два": 2, "две": 2, "двумя": 2, "двух": 2, "три": 3, "тремя": 3, "трёх": 3, "трех": 3,
	"четыре": 4, "четырьмя": 4, "четырёх": 4, "четырех": 4, "пять": 5, "пятью": 5, "пяти": 5,
	"шесть": 6, "семь": 7, "восемь": 8, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8
}
const SCENERY_NAMES := {"crab": "краб\\p{L}*|crabs?", "rabbit": "зайц\\p{L}*|заяц|кролик\\p{L}*|rabbits?", "stump": "пень|пеньк\\p{L}*|пни|stumps?", "dune": "дюн\\p{L}*|dunes?"}
const FOREST_BIOME := "(*UCP)(?i)^(?:создай\\s+|сделай\\s+|create\\s+)?(?:(?:волшебн|сказочн|туманн|густ|соснов|осенн|древн|зел[её]н|enchanted|magic|magical|misty|dense|pine|ancient)\\p{L}*\\s+){0,3}(?:лес(?:а|у|ом)?|forest)(?:\\s+(?:размером\\s+)?\\d+\\s*(?:[×xх*]|на|by)\\s*\\d+\\s*(?:м|m))?(?:\\s+(?:на рассвете|на закате|ночью|at dawn|at dusk))?$"
# Directly named structures survive mistakes by smaller local models. The visual
# planner still handles unfamiliar places and compositions outside this vocabulary.
const NAMED := {
	"building": "\\b(?:дом(?:ик)?(?:а|ов|ом|ами|е|у|ы)?|здани[еяйюя]+|архив\\p{L}*|мастерск(?:ая|ой|ую)|храм\\p{L}*|houses?|cottages?|cabins?|temples?)\\b",
	"pyramid": "\\b(?:пирамид\\p{L}*|pyramids?)\\b",
	"castle": "\\b(?:зам(?:ок|к\\p{L}*)|крепост\\p{L}*|castles?|fortress(?:es)?)\\b",
	"tower": "\\b(?:маяк\\p{L}*|башн\\p{L}*|вышк\\p{L}*|lighthouses?|towers?)\\b",
	"observatory": "\\b(?:обсерватор\\p{L}*|observator(?:y|ies))\\b",
	"greenhouse": "\\b(?:оранжере\\p{L}*|теплиц\\p{L}*|greenhouses?)\\b",
	"station": "\\b(?:депо|вокзал\\p{L}*|станционн\\p{L}* корпус\\p{L}*|depots?|railway stations?)\\b",
	"market": "\\b(?:рынок|рынк\\p{L}*|markets?)\\b",
}

static func passages(description: String) -> PackedStringArray:
	var split := RegEx.new()
	split.compile("[^.,;!?\\n]+")
	var parts := PackedStringArray()
	for found in split.search_all(description):
		var part := found.get_string().strip_edges()
		if not part.is_empty():
			parts.append(part)
	if parts.is_empty():
		parts.append(description)
	return parts

static func schema(scope: Vector2i, limit: int) -> Dictionary:
	var reference := {"type": "integer", "minimum": scope.x + 1, "maximum": scope.y}
	var story_parts := [0]
	story_parts.append_array(range(scope.x + 1, scope.y + 1))
	var motif := {
		"type": "object", "additionalProperties": false, "required": ["part", "subject", "kind", "minimum", "exact"],
		"properties": {"part": reference, "subject": {"type": "string"}, "kind": {"enum": GeneratedWorldPlan.SHAPES + OTHER + DESIGNED + ["human"]},
			"variant": {"type": "string", "maxLength": 48},
			"site": {"type": "string", "maxLength": 96},
			"placement": {"enum": ["any", "outside", "inside", "enterable", "passage"]},
			"minimum": {"type": "integer", "minimum": 1, "maximum": 100}, "exact": {"type": "boolean"}}
	}
	return {"type": "object", "additionalProperties": false, "required": ["motifs", "story_part"],
		"properties": {"motifs": {"type": "array", "maxItems": limit, "items": motif}, "story_part": {"enum": story_parts}}}

static func prompt(parts: PackedStringArray, scope: Vector2i) -> String:
	var numbered := PackedStringArray()
	for i in range(scope.x, scope.y):
		numbered.append("%d. %s" % [i + 1, parts[i]])
	var instructions := """Выдели каждый конкретный видимый объект и место из запроса, даже если такого объекта нет среди готовых форм. Для каждого верни motif. part — номер исходной фразы. Одна фраза может содержать несколько разных предметов или персонажей. kind — настоящий тип: tree для дерева или леса, pine для хвойных, mushroom для грибов, crystal для кристалла, boulder для отдельных скал, island_sea для моря вокруг острова, water для другой воды, lava для лавы, tower для обычной башни или маяка, building для обычного дома. Используй готовый силуэт только если он действительно соответствует предмету. Для любого незнакомого или необычно устроенного объекта выбери категорию генерации: creature — животное или фантастическое существо, character — робот или иной нечеловеческий персонаж, structure — необычная постройка, мост или архитектурная конструкция, furniture — мебель и интерьерное оборудование, terrain_form — скальный навес, водопад или другая особая форма ландшафта, prop — предмет, машина или наружная деталь. Для буквальных примитивов из запроса используй их форму. Для простого поля, цвета земли или неба используй terrain.
Для людей выбирай human, включая жителей, путников и собеседников, названных только по имени. В subject сохрани имя и роль, если они указаны. Для разумного нечеловеческого персонажа используй character, для зверя используй creature. Не объединяй разные роли и имена в одну запись.
В subject выпиши название и отличительный признак дословно из фразы. Для неизвестных объектов будет отдельно создана 3D-модель. Выписывай только объекты, которые существуют отдельно в мире. Принадлежащие объекту лапы, колёса, лицо, башенки, крышу и прочие части не выноси в отдельные motif: они появятся в геометрии самой модели. Если объекты одного вида явно различаются именем, цветом, формой или оснащением, верни отдельный motif для каждого варианта. При общем существительном («красный и синий стимпанк-роботы») у каждого motif повтори subject и укажи свой отличительный фрагмент в variant («красный», «синий»). minimum тогда относится к этому варианту. Если запрошены персонажи, включи их даже без диалога. Для мебели и вещей внутри комнаты укажи placement=inside. Для здания, куда нужно войти, placement=enterable. Для арки или конструкции, под которой можно пройти, placement=passage. Для наружного, outside, иначе any. Учитывай отрицания. minimum — названное количество, для рощи или скопления 3, для одиночного объекта 1. exact=true только для явно точного количества. story_part — номер фразы с заказанным сюжетом, разговором или сюжетным действием, иначе 0.
Предметы, которые игрок должен собрать или подобрать, запиши с kind=pickup. Для каждого вида укажи отдельно количество и визуальные признаки в subject. Например, «собери два стеклянных кораблика и один бронзовый медальон» даёт два motif: «два стеклянных кораблика», minimum=2, и «один бронзовый медальон», minimum=1. Эти предметы появятся в целях сбора, поэтому не повторяй их как декорации. Записки, которые нужно только прочитать, уже обрабатываются игровыми целями.
Когда одинаковые объекты явно запрошены в разных помещениях, на разных этажах или у разных ориентиров, верни отдельный motif для каждого размещения. В subject повтори имя объекта, в site процитируй только фрагмент с местом из той же фразы. Например, поставь два одинаковых торшера по одному на первом и втором этаже — два motif с subject «торшера», minimum=1 и разными site. Не используй variant для места, имени всего предмета или слов об одинаковой форме. Повторное упоминание уже размещённого предмета само по себе экземпляра не добавляет.
Для явно названных простых объектов используй их форму: crab — обычный краб, rabbit — обычный заяц или кролик, stump — пень, dune — дюна, box — куб, cylinder — цилиндр, sphere — шар, ring — кольцо. Указание обычного цвета или материала само по себе форму не меняет. Лес как место — terrain, населяющие его деревья — tree или pine. Пустыня как фон — terrain. Количество комнат и этажей, назначение помещений, внутренняя лестница и расположение входа задают планировку. Такие фрагменты отмечай как composition. Конкретную мебель, предметы и персонажей внутри выделяй отдельно. Если для знакомого объекта заданы необычное строение, дополнительные части, фантастические или механические детали, выбери категорию генерации и включи эти признаки в subject. Например, краба с механическими ногами запиши как creature, а пень с встроенным механизмом как prop.
Для обычных животных доступны готовые модели: fox — лиса, wolf — волк, deer — олень, stag — олень с рогами, cow — корова, bull — бык, horse — лошадь или конь, white_horse — белая лошадь, donkey — осёл, alpaca — альпака, husky — хаски, shiba_inu — сиба-ину или собака без указанной породы. В subject сохрани точное название, количество и отличительную внешность из запроса. Для нестандартной внешности, другого вида, другой породы, говорящего животного или животного внутри конкретного помещения используй creature.
"""
	if scope != Vector2i(0, parts.size()):
		var context := [parts[0].left(300)]
		if scope.x > 1:
			context.append(parts[scope.x - 1].left(300))
		if scope.y < parts.size():
			context.append(parts[scope.y].left(300))
		instructions += "Контекст мира для ссылок и уточнений: %s. Выделяй объекты и сюжет только в пронумерованных фразах.\n" % " / ".join(context)
	return instructions + "Исходные фразы:\n" + "\n".join(numbered)

static func bind(raw: Dictionary, parts: PackedStringArray, scope := Vector2i.ZERO, limit := MAX_REPLY_MOTIFS) -> Dictionary:
	var full := scope == Vector2i.ZERO
	if full:
		scope = Vector2i(0, parts.size())
	if not raw.get("motifs") is Array or raw.motifs.size() > limit or not _index(raw.get("story_part"), 0, scope.y):
		return {}
	if raw.story_part != 0 and raw.story_part <= scope.x:
		return {}
	var motifs := []
	var description := " ".join(parts)
	var has_building := NAMED.values().any(func(pattern): return RegEx.create_from_string("(*UCP)(?i)" + pattern).search(description) != null)
	var trees := RegEx.create_from_string("(*UCP)(?i)\\b(?:дерево|деревья|деревьев|деревьями|trees?)\\b")
	var ordinary_beach := RegEx.create_from_string("(*UCP)(?i)^(?:(?:песчан\\p{L}*|галечн\\p{L}*|sandy|pebble)\\s+)?(?:пляж\\p{L}*|beach)(?:\\s+(?:размером\\s+)?[0-9]+\\s*[×xх*]\\s*[0-9]+\\s*(?:м|m))?$")
	var courtyard := RegEx.create_from_string("(*UCP)(?i)^(?:(?:с|у|во)\\s+)?(?:(?:открыт\\p{L}*|внутренн\\p{L}*|open|inner)\\s+)?(?:двор(?:а|е|ом|у)?|courtyard)$")
	var sky_setting := RegEx.create_from_string("(*UCP)(?i)^(?:(?:[\\p{L}-]+(?:ое|ее)|dark|clear|night|blue|orange)\\s+){0,3}(?:небо|sky)$")
	var entry_direction := RegEx.create_from_string("(*UCP)(?i)^(?:игрок\\s+)?(?:вход|дверь|входит|войди|войти|зайди|зайти)\\s+с\\s+(?:юга|севера|запада|востока)$")
	var stairs_between_floors := RegEx.create_from_string("(*UCP)(?i)\\b(?:соедин[её]н\\p{L}*|соединя\\p{L}*|связан\\p{L}*)\\s+(?:\\p{L}+\\s+){0,4}лестниц\\p{L}*\\b")
	var staircase := RegEx.create_from_string("(*UCP)(?i)\\bлестниц\\p{L}*\\b")
	var map_size := RegEx.create_from_string("(*UCP)(?i)\\b(?:карт[аеуы]|map)\\s+(?:размером\\s+|size\\s+)?[0-9]+\\s*(?:[×xх*]|на|by)\\s*[0-9]+\\s*(?:м|m)\\b")
	var room_count := RegEx.create_from_string("(*UCP)(?i)^(?:(?:внутри|в)\\s+)?(?:(?:две|три|четыре|two|three|four|[1-8])\\s+)?(?:комнат\\p{L}*|rooms?|камер\\p{L}*)(?:\\s+(?:на\\s+каждом\\s+этаже|на\\s+этаж|on\\s+each\\s+floor|per\\s+floor))?$")
	var interior_element := RegEx.create_from_string("(*UCP)(?i)^(?:(?:одна|одну|one)\\s+)?(?:(?:внутренн|прям|винтов|кругов|спиральн)\\p{L}*\\s+лестниц\\p{L}*|(?:interior|internal|straight|spiral) stair\\p{L}*)(?:\\s+(?:внутри|наверх|между этажами|inside|upstairs))?$|^лестниц\\p{L}*\\s+(?:внутри|между этажами)$|^(?:вход|дверь)\\s+с\\s+(?:юга|севера|запада|востока)$")
	var room_purpose := RegEx.create_from_string("(*UCP)(?i)^(?:на\\s+\\S+\\s+этаже\\s+[—-]?\\s*)?(?:гостин(?:ая|ой|ую)|кухн\\p{L}*|спальн\\p{L}*|living room|kitchen|bedroom)$")
	var room_context := RegEx.create_from_string("(*UCP)(?i)\\b(?:(?:вход|дверь)\\s+вед[её]т|(?:внутри|за\\s+входом)\\s+(?:буд(?:ет|ут)\\s+)?(?:две|три|[1-8])|(?:entry|entrance|door)\\s+leads)\\b")
	var desert_setting := RegEx.create_from_string("(*UCP)(?i)\\b(?:среди\\s+(?:песчан\\p{L}*\\s+)?пустын\\p{L}*|вместе\\s+с\\s+(?:окружающ\\p{L}*\\s+)?пустын\\p{L}*)(?:\\s+и\\s+дюн\\p{L}*)?$")
	var ordinary_desert := RegEx.create_from_string("(*UCP)(?i)^(?:(?:окружающ\\p{L}*|песчан\\p{L}*|sandy)\\s+)?(?:пустын\\p{L}*|desert)$")
	var collect_command := RegEx.create_from_string("(*UCP)(?i)^(?:(?:сначала|затем|потом|then)\\s+)?(?:собери|подбери|collect|pick up)\\s+")
	var next_action := RegEx.create_from_string("(*UCP)(?i)\\s+(?:и|and|затем|потом|then)\\s+(?:поговори|пообщайся|прочитай|прочти|активируй|включи|найди|собери|talk|speak|read|activate|collect)\\b")
	var character_name := RegEx.create_from_string("(*UCP)^\\s+([\\p{Lu}][\\p{L}-]+)\\b")
	var exterior := RegEx.create_from_string("(*UCP)(?i)\\s+(снаружи|outside|outdoors)$")
	for item in raw.motifs:
		if not item is Dictionary or not _index(item.get("part"), scope.x + 1, scope.y):
			return {}
		var part := parts[int(item.part) - 1]
		var subject = item.get("subject", "")
		var quote := str(subject) if subject is String and not subject.strip_edges().is_empty() and part.to_lower().contains(subject.to_lower()) else part
		var source_kind = item.get("kind")
		var kind = "character" if source_kind == "human" else source_kind
		if kind in DESIGNED and subject is String and not subject.strip_edges().is_empty() and not part.to_lower().contains(subject.to_lower()):
			quote = _find_subject(subject, part, parts)
		var continuation := next_action.search(quote)
		if continuation:
			quote = quote.left(continuation.get_start()).strip_edges()
		var interlocutor := _dialogue_target(part)
		if not interlocutor.is_empty():
			var shorthand: bool = kind in ["character", "creature"] and interlocutor.to_lower().ends_with(" " + quote.to_lower())
			if quote == part or shorthand or _matches_dialogue_target(quote, interlocutor):
				quote = interlocutor
				if kind != "creature":
					kind = "character"
		var human_role := Characters.is_human(quote) and not Characters.is_nonhuman(quote)
		if kind == "creature" and human_role:
			kind = "character"
		if kind not in ["terrain", "water", "lava", "character", "creature", "structure"] and _pickup_mention(quote, part):
			kind = "pickup"
		if kind == "pickup":
			var command := collect_command.search(quote)
			if command:
				quote = quote.substr(command.get_end()).strip_edges()
		if kind == "character":
			var offset := part.to_lower().find(quote.to_lower())
			if offset >= 0:
				var after := offset + quote.length()
				var name := character_name.search(part.substr(after))
				if name:
					quote = part.substr(offset, quote.length() + name.get_end())
		if kind in ["prop", "structure"] and quote.to_lower() in ["выход", "выхода", "выходу", "exit"]:
			kind = "composition"
		var floor_layout := (room_count.search(quote) and (has_building or room_context.search(part))) or (room_purpose.search(quote) and mentioned_floor(part) > 0)
		var connecting_stairs := staircase.search(quote) != null and stairs_between_floors.search(part) != null
		var building_element: bool = has_building and (entry_direction.search(quote) != null or connecting_stairs or (item.get("placement") != "outside" and interior_element.search(quote) != null))
		if (floor_layout or building_element) and kind in ["prop", "terrain_form", "structure", "furniture"] + GeneratedWorldPlan.LANDMARKS:
			kind = "composition"
		if kind in ["prop", "terrain_form", "structure", "furniture"]:
			var dimensions := map_size.search(part)
			if sky_setting.search(quote) or (dimensions and dimensions.get_string().to_lower().contains(quote.to_lower())):
				kind = "terrain"
			elif ordinary_desert.search(quote):
				kind = "terrain"
			elif quote == part and desert_setting.search(part):
				var building := NAMED.values().any(func(pattern):
					return RegEx.create_from_string("(*UCP)(?i)" + pattern).search(quote) != null
				)
				if building and not RegEx.create_from_string("(*UCP)(?i)\\b(?:в форме|в виде|shaped|in the shape)\\b").search(quote):
					kind = "terrain"
		if kind in ["prop", "terrain_form", "structure"] and courtyard.search(quote):
			kind = "composition"
		if kind in ["prop", "terrain_form"] and (ordinary_beach.search(quote) or quote.to_lower() in ["площадь", "площади", "поляна", "поляну", "поляне", "равнина", "равнине", "берег", "берега", "берегу", "plaza", "meadow", "plain", "shore"]):
			kind = "terrain"
		if kind == "composition" and trees.search(quote) != null:
			kind = "tree"
		if kind == "creature" or kind == "composition" or kind in Animals.KINDS:
			var animal := _ready_animal(quote, part, item) if interlocutor.is_empty() else ""
			if not animal.is_empty():
				kind = animal
			elif kind in Animals.KINDS:
				kind = "creature"
		var motif := {"quote": quote, "kind": kind, "minimum": item.get("minimum"), "exact": item.get("exact") == true}
		if kind in Animals.KINDS:
			var amount := _initial_quantity(quote)
			if amount.is_empty():
				amount = _pickup_quantity(quote, part)
			if not amount.is_empty():
				motif.merge({"minimum": amount.count, "exact": true}, true)
			motif.animal_action = Animals.requested_action(part)
		if kind in DESIGNED:
			var placement = item.get("placement", "any")
			motif.placement = placement if placement in ["any", "outside", "inside", "enterable", "passage"] else "any"
			if motif.placement == "any" and kind in ["prop", "furniture", "character"] and RegEx.create_from_string("(*UCP)(?i)\\b(?:внутри|в комнате|в зале|indoors)\\b").search(part):
				motif.placement = "inside"
			var site = item.get("site", "")
			if site is String and not site.strip_edges().is_empty() and site.length() <= 96 and part.to_lower().contains(site.to_lower()):
				motif.site = site
			if kind not in ["pickup", "structure"]:
				var outside := exterior.search(quote)
				if outside:
					motif.quote = quote.left(outside.get_start()).strip_edges()
				else:
					var offset := part.to_lower().find(quote.to_lower())
					if offset >= 0:
						outside = exterior.search(part.substr(offset + quote.length()))
				if outside:
					motif.site = outside.get_string(1)
					motif.placement = "outside"
			if kind in ["character", "creature"]:
				var indoors := RegEx.create_from_string("(*UCP)(?i)\\s+(в(?:нутри)?\\s+(?:дом(?:ик)?е|комнате|зале|храме|обсерватории|теплице)|inside\\s+(?:the\\s+)?(?:house|cabin|room|hall|temple|observatory|greenhouse))$").search(quote)
				if indoors:
					motif.quote = quote.left(indoors.get_start()).strip_edges()
					if not motif.has("site"):
						motif.site = indoors.get_string(1)
					motif.placement = "inside"
			if kind in ["character", "creature", "furniture", "prop", "pickup"]:
				var building := _named_interior(motif.get("site", ""))
				if building.is_empty() and motif.placement != "outside":
					building = _named_interior(part)
				if not building.is_empty():
					motif.native_anchor = building.anchor
					motif.site = building.site
					motif.placement = "inside"
			var location: String = motif.get("site", part)
			if kind in ["prop", "furniture", "character", "creature", "pickup"]:
				var floor := mentioned_floor(location)
				var room := mentioned_room(location)
				if floor == 0:
					floor = mentioned_floor(part)
				if room.is_empty():
					room = mentioned_room(part)
				if not room.is_empty():
					motif.room = room
				if floor > 0:
					motif.floor = floor
				if motif.has("room") or motif.has("floor"):
					motif.placement = "inside"
			if motif.has("site") or motif.has("room") or motif.has("floor"):
				motif.context = part
			var qualifier = item.get("variant", "")
			if qualifier is String and not qualifier.strip_edges().is_empty() and qualifier.length() <= 48 and not (" и " in qualifier.to_lower() or " and " in qualifier.to_lower()) and part.to_lower().contains(qualifier.to_lower()):
				var value := str(qualifier).to_lower()
				var place := str(motif.get("site", "")).to_lower()
				var action := RegEx.create_from_string("(*UCP)\\b(?:поговори|пообщайся|прочитай|открой|собери|подбери|talk|read|open|collect)\\b").search(value)
				if not action and not place.contains(value) and individual_subject(value) != individual_subject(motif.quote).to_lower() and mentioned_floor(value) == 0 and mentioned_room(value).is_empty() and not value.begins_with("одинаков"):
					motif.variant = qualifier
			var amount := _initial_quantity(quote)
			var directed_dialogue := not interlocutor.is_empty() and _matches_dialogue_target(motif.quote, interlocutor)
			if kind == "character" and not Characters.is_nonhuman(quote) and (source_kind == "human" or human_role or directed_dialogue):
				motif.avatar = Characters.role("%s %s" % [motif.quote, motif.get("variant", "")])
				motif.motion = "walk" if Animals.requested_action(part) in ["walk", "run"] else "breathe"
			if (kind == "pickup" or motif.has("avatar")) and amount.is_empty():
				amount = _pickup_quantity(quote, part)
			var distributed := motif.has("site") and RegEx.create_from_string("(*UCP)(?i)\\b(?:по одному|по одной|по 1|one each)\\b").search(part) != null
			if not amount.is_empty() and not motif.has("variant") and not distributed:
				motif.merge({"minimum": amount.count, "exact": true}, true)
		if kind == "furniture" and _split_room_objects(motifs, motif):
			continue
		motifs.append(motif)
	var brief := {"motifs": motifs, "story_requested": raw.story_part > 0}
	if full:
		finish(brief, parts)
	return brief

static func _ready_animal(quote: String, part: String, raw: Dictionary) -> String:
	var kind := Animals.matching_kind(individual_subject(quote))
	var variant: String = str(raw.get("variant", "")).strip_edges()
	if kind.is_empty() or raw.get("placement") in ["inside", "enterable", "passage"] or (not variant.is_empty() and not quote.to_lower().contains(variant.to_lower())):
		return ""
	if not _named_interior(part).is_empty() or mentioned_floor(part) > 0 or not mentioned_room(part).is_empty():
		return ""
	var source := part.to_lower()
	var offset := source.find(quote.to_lower())
	if offset < 0:
		return ""
	var altered := RegEx.create_from_string("(*UCP)\\b(?:без|нет|никаких|стату\\p{L}*|фигур\\p{L}*|механическ\\p{L}*|робот\\p{L}*|гигантск\\p{L}*|син\\p{L}*|зел[её]н\\p{L}*|фиолет\\p{L}*|прозрачн\\p{L}*|говорящ\\p{L}*|no|without|mechanical|robotic|giant|blue|green|purple|talking)\\s+(?:[\\p{L}-]+\\s+){0,2}$")
	var suffix := RegEx.create_from_string("(*UCP)^\\s+(?:(?:с|со|with)\\s+(?!семь[её]й\\b|a herd\\b)|(?:без|without)\\s+)")
	if altered.search(source.left(offset)) or suffix.search(source.substr(offset + quote.length())):
		return ""
	return kind

static func finish(brief: Dictionary, parts: PackedStringArray) -> void:
	var motifs: Array = brief.motifs
	var forest := RegEx.create_from_string(FOREST_BIOME)
	for motif in motifs:
		if motif.kind in DESIGNED + PRIMITIVES and forest.search(str(motif.quote).get_slice(":", 0).strip_edges()):
			motif.kind = "terrain"
	var dialogue := false
	for index in parts.size():
		var target := _dialogue_target(parts[index])
		if target.is_empty():
			continue
		dialogue = true
		if motifs.any(func(item): return item.kind in ["character", "creature"] and _matches_dialogue_target(item.quote, target)):
			continue
		var source := {"motifs": [{"part": index + 1, "subject": target, "kind": "character", "minimum": 1, "exact": true}], "story_part": index + 1}
		var grounded := bind(source, parts, Vector2i(index, index + 1))
		motifs.append_array(grounded.motifs)
	brief.story_requested = brief.story_requested or dialogue
	_ground_structures(motifs, parts)
	_ground_forest(motifs, parts)
	_ground_scenery(motifs, parts)
	var island := RegEx.create_from_string("(*UCP)(?i)\\b(?:остров|архипелаг|island|archipelago)")
	if island.search(" ".join(parts)) == null:
		for motif in motifs:
			if motif.kind == "island_sea":
				motif.kind = "water"

static func _dialogue_target(part: String) -> String:
	var command := RegEx.create_from_string("(*UCP)(?i)^(?:(?:сначала|затем|потом|then|next)\\s+)?(?:лично\\s+)?(?:(?:поговори|пообщайся)\\s+со?|(?:talk|speak)\\s+(?:to|with))\\s+([\\p{L}\\d].*)$").search(part)
	if not command:
		return ""
	var target := command.get_string(1)
	var site := RegEx.create_from_string("(*UCP)(?i)\\s+(?:у|возле|около|рядом\\s+с|внутри|в\\s+(?:дом\\p{L}*|комнат\\p{L}*|зале|храме)|на\\s+(?:берегу|площади|поляне|лугу)|near|beside|inside|at\\s+the)\\b").search(target)
	return (target.left(site.get_start()) if site else target).strip_edges()

static func _matches_dialogue_target(subject: String, target: String) -> bool:
	var quote := subject.to_lower()
	var direct := target.to_lower()
	return direct == quote or direct.begins_with(quote + " ")

static func mentioned_floor(part: String) -> int:
	return preload("res://scripts/generation/interior_plan.gd").mentioned_floor(part)

static func _named_interior(part: String) -> Dictionary:
	var prefix := "(*UCP)(?i)\\b(?:в|внутри|inside|in)\\s+(?:(?:[\\p{L}-]+(?:ом|ем|ой)|the|wooden|stone|old)\\s+){0,2}"
	var selected := {}
	var first := part.length()
	for kind in NAMED:
		var found := RegEx.create_from_string(prefix + NAMED[kind]).search(part)
		if found and found.get_start() < first:
			first = found.get_start()
			selected = {"anchor": "shape/" + kind, "site": found.get_string()}
	return selected

static func mentioned_room(part: String) -> String:
	var prefixes := {
		"ближ": "front_room", "перед": "front_room", "front": "front_room",
		"даль": "back_room", "зад": "back_room", "back": "back_room",
		"перв": "room_1", "first": "room_1", "втор": "room_2", "second": "room_2",
		"трет": "room_3", "third": "room_3", "четв": "room_4", "fourth": "room_4",
		"пят": "room_5", "fifth": "room_5", "шест": "room_6", "sixth": "room_6"
	}
	var ordinal := RegEx.create_from_string("(*UCP)(?i)\\b(" + "|".join(prefixes.keys()) + ")\\p{L}*\\s+(?:комнат\\p{L}*|room)\\b").search(part)
	if ordinal:
		return prefixes[ordinal.get_string(1).to_lower()]
	var number := RegEx.create_from_string("(*UCP)(?i)\\b(?:комнат\\p{L}*|room)\\s*(?:№|#)?\\s*([1-6])\\b").search(part)
	return "room_" + number.get_string(1) if number else ""

static func distinct_placements(first: Dictionary, second: Dictionary) -> bool:
	var first_position: String = first.get("placement", "any")
	var second_position: String = second.get("placement", "any")
	if first_position != second_position and first_position in ["inside", "outside"] and second_position in ["inside", "outside"]:
		return true
	var first_room: String = first.get("room", "")
	var second_room: String = second.get("room", "")
	if not first_room.is_empty() and not second_room.is_empty() and first_room != second_room:
		return true
	var first_floor: int = first.get("floor", 0)
	var second_floor: int = second.get("floor", 0)
	if first_floor > 0 and second_floor > 0 and first_floor != second_floor:
		return true
	var first_site := str(first.get("site", "")).to_lower()
	var second_site := str(second.get("site", "")).to_lower()
	return not first_site.is_empty() and not second_site.is_empty() and not first_site.contains(second_site) and not second_site.contains(first_site)

static func _split_room_objects(motifs: Array, motif: Dictionary) -> bool:
	var room := RegEx.create_from_string("(*UCP)(?i)\\b(?:зал|комнат\\p{L}*|интерьер\\p{L}*|помещени\\p{L}*|room|hall)\\s+(?:с|со|with)\\s+")
	var found := room.search(motif.quote)
	if not found:
		return false
	var separator := RegEx.create_from_string("(*UCP)(?i)\\s+(?:и|and)\\s+")
	var phrase: String = motif.quote.substr(found.get_end())
	var objects := separator.sub(phrase, "\n", true).split("\n", false)
	if objects.is_empty():
		return false
	for object in objects:
		var amount := _initial_quantity(object)
		var placed := motif.duplicate()
		placed.erase("variant")
		placed.merge({"quote": object.strip_edges(), "minimum": amount.get("count", 1), "exact": true}, true)
		motifs.append(placed)
	return true

static func _initial_quantity(phrase: String) -> Dictionary:
	var words := "|".join(QUANTITIES.keys())
	var pattern := RegEx.create_from_string("(*UCP)(?i)^(?:ровно\\s+|exactly\\s+)?([1-9][0-9]?|" + words + ")\\s+(?!(?:м|m|метр\\p{L}*|meters?|metres?|×|x|х)\\b)")
	var found := pattern.search(phrase)
	if not found:
		return {}
	var value := found.get_string(1).to_lower()
	return {"count": int(QUANTITIES.get(value, value.to_int())), "subject": phrase.substr(found.get_end()).strip_edges()}

static func individual_subject(phrase: String) -> String:
	return str(_initial_quantity(phrase).get("subject", phrase))

static func _pickup_mention(quote: String, part: String) -> bool:
	var lower := part.to_lower()
	var command := RegEx.create_from_string("(*UCP)^(?:(?:сначала|затем|потом|then)\\s+)?(?:собери|подбери|collect|pick up)\\s+").search(lower)
	if not command:
		return false
	var clause := lower.substr(command.get_end())
	var boundary := RegEx.create_from_string("(*UCP)\\b(?:возле|около|рядом с|у|внутри|near|beside|inside|доберись|дойди|поговори|открой)\\b").search(clause)
	if boundary:
		clause = clause.left(boundary.get_start())
	return clause.contains(quote.to_lower())

static func _pickup_quantity(quote: String, part: String) -> Dictionary:
	var lower := part.to_lower()
	var start := lower.find(quote.to_lower())
	if start < 1:
		return {}
	var pattern := RegEx.create_from_string("(*UCP)\\b([1-9][0-9]?|" + "|".join(QUANTITIES.keys()) + ")\\s+(?:(?!(?:и|and)\\b)[\\p{L}-]+\\s+){0,2}$")
	var found := pattern.search(lower.left(start))
	if not found:
		return {}
	var value := found.get_string(1)
	return {"count": int(QUANTITIES.get(value, value.to_int()))}

static func _find_subject(subject: String, preferred: String, parts: PackedStringArray) -> String:
	var words := RegEx.create_from_string("(*UCP)\\p{L}{4,}")
	var terms := words.search_all(subject.to_lower())
	var best := preferred
	var best_score := 0
	for part in parts:
		if part.to_lower().contains(subject.to_lower()):
			var start := part.to_lower().find(subject.to_lower())
			return part.substr(start, subject.length())
		var score := 0
		var start := part.length()
		var end := 0
		for term in words.search_all(part.to_lower()):
			var prefix := term.get_string().left(4)
			if terms.any(func(candidate): return candidate.get_string().begins_with(prefix)):
				score += 1
				start = mini(start, term.get_start())
				end = maxi(end, term.get_end())
		if score > best_score or (score == best_score and score > 0 and part == preferred):
			best = part.substr(start, end - start)
			best_score = score
	return best

static func merge_missing(brief: Dictionary, review: Dictionary, include_native := false) -> void:
	for motif in review.motifs:
		var subject := individual_subject(motif.quote).to_lower()
		if motif.kind not in DESIGNED:
			if include_native and motif.kind in GeneratedWorldPlan.SHAPES + ["water", "lava"] and not brief.motifs.any(func(previous):
				return previous.kind == motif.kind or (previous.kind in DESIGNED and individual_subject(previous.quote).to_lower() == subject)
			):
				brief.motifs.append(motif)
			continue
		var covered := false
		for index in range(brief.motifs.size() - 1, -1, -1):
			var previous: Dictionary = brief.motifs[index]
			if distinct_placements(previous, motif):
				continue
			if previous.kind == "pickup" and motif.kind != "pickup" and individual_subject(previous.quote).to_lower() == subject:
				covered = true
				continue
			var qualifier := str(motif.get("variant", "")).to_lower()
			var previous_qualifier := str(previous.get("variant", "")).to_lower()
			if not qualifier.is_empty() and not previous_qualifier.is_empty() and qualifier != previous_qualifier:
				continue
			var other := individual_subject(previous.quote).to_lower()
			if previous.kind in SCENERY_NAMES and (other.contains(subject) or subject.contains(other)):
				var noun := RegEx.create_from_string("(*UCP)(?i)\\b(?:" + SCENERY_NAMES[previous.kind] + ")\\b")
				if noun.search(subject):
					brief.motifs.remove_at(index)
					continue
			if other != subject and not subject.contains(other):
				continue
			var generic: bool = previous.kind in ["composition", "box", "cone", "sphere", "cylinder"]
			generic = generic or (previous.kind == "building" and motif.kind == "structure")
			generic = generic or (previous.kind == "terrain" and motif.kind != "terrain_form")
			if motif.kind == "pickup" and previous.kind != "pickup":
				brief.motifs[index] = motif
				covered = true
			elif generic:
				brief.motifs.remove_at(index)
			else:
				if previous.kind == "creature" and motif.kind == "character":
					previous.kind = motif.kind
				if not qualifier.is_empty() and previous_qualifier.is_empty() and previous.kind in GeneratedModel.KINDS:
					brief.motifs[index] = motif
				elif previous.kind in DESIGNED:
					for key in ["site", "context", "room", "floor", "native_anchor", "avatar", "motion"]:
						if motif.has(key) and not previous.has(key):
							previous[key] = motif[key]
					if previous.has("floor") or previous.has("room") or previous.has("native_anchor"):
						previous.placement = "inside"
				covered = true
		if not covered:
			brief.motifs.append(motif)
	brief.story_requested = brief.story_requested or review.story_requested

static func _ground_scenery(motifs: Array, parts: PackedStringArray) -> void:
	var negative := RegEx.create_from_string("(*UCP)(?i)\\b(?:без|нет|никаких|no|without)\\s+(?:[\\p{L}-]+\\s+){0,2}$")
	var count_pattern := RegEx.create_from_string("(*UCP)(?i)\\b([1-9][0-9]?|" + "|".join(QUANTITIES.keys()) + ")\\s+(?!(?:м|m|метр\\p{L}*|meters?|metres?)\\b)(?:[\\p{L}-]+\\s+){0,2}$")
	var custom_details := RegEx.create_from_string("(*UCP)(?i)\\b(?:механическ\\p{L}*|робот\\p{L}*|киборг\\p{L}*|крылат\\p{L}*|говорящ\\p{L}*|гигант\\p{L}*|двухголов\\p{L}*|стеклянн\\p{L}*|встроенн\\p{L}*|механизм\\p{L}*|с\\s+(?:крыл|антенн|металлическ)\\p{L}*|(?:в форме|в виде|размером с)|mechanical|robotic|cyborg|winged|talking|giant|two-headed|glass|built-in|mechanism|shaped like|with wings)\\b")
	var exact_site := RegEx.create_from_string("(*UCP)(?i)\\b(?:рядом\\s+с|возле|около|внутри|к\\s+(?:северу|югу|западу|востоку)\\s+от|севернее|южнее|западнее|восточнее|inside|beside|near|north of|south of|west of|east of)\\b")
	var plain_prefix := "(?:(?:[1-9][0-9]?|" + "|".join(QUANTITIES.keys()) + ")\\s+)?(?:(?:обычн|рыж|бел|сер|ч[её]рн|бур|коричнев|фиолетов|красн|зел[её]н|син|маленьк|небольш|old|small|white|grey|gray|brown|black|purple|red|green|blue)\\p{L}*\\s+){0,3}"
	for kind in SCENERY_NAMES:
		var noun := RegEx.create_from_string("(*UCP)(?i)\\b(?:" + SCENERY_NAMES[kind] + ")\\b")
		var plain := RegEx.create_from_string("(*UCP)(?i)^" + plain_prefix + "(?:" + SCENERY_NAMES[kind] + ")$")
		var native_added := false
		for part in parts:
			var noun_match := noun.search(part)
			if not noun_match:
				continue
			var before := part.left(noun_match.get_start())
			if negative.search(before):
				continue
			var quantity := count_pattern.search(before)
			var singular := noun_match.get_string().to_lower() in ["краб", "крабом", "crab", "заяц", "зайцем", "кролик", "rabbit", "пень", "stump", "дюна", "dune"]
			var minimum := 1 if singular else (3 if kind == "crab" else 2)
			if quantity:
				var value := quantity.get_string(1).to_lower()
				minimum = mini(60, int(QUANTITIES.get(value, value.to_int())))
			var qualifier := before.left(quantity.get_start()).strip_edges().to_lower() if quantity else ""
			var capped := qualifier.ends_with("до") or qualifier.ends_with("не больше") or qualifier.ends_with("не более") or qualifier.ends_with("up to")
			var source := part.to_lower()
			var stock_allowed := custom_details.search(part) == null and exact_site.search(part) == null and _dialogue_target(part).is_empty()
			if stock_allowed:
				for index in range(motifs.size() - 1, -1, -1):
					var proposed: Dictionary = motifs[index]
					if proposed.kind in DESIGNED and source.contains(proposed.quote.to_lower()) and plain.search(individual_subject(proposed.quote)) \
						and not proposed.has("variant") and not proposed.has("room") and not proposed.has("floor") and not proposed.has("native_anchor"):
						motifs.remove_at(index)
			var designed := motifs.filter(func(item): return item.kind in DESIGNED and source.contains(item.quote.to_lower()) and noun.search(item.quote) != null)
			for index in range(motifs.size() - 1, -1, -1):
				var item: Dictionary = motifs[index]
				if source.contains(item.quote.to_lower()) and item.kind in PRIMITIVES + [kind, "composition"] and noun.search(item.quote):
					motifs.remove_at(index)
			if not designed.is_empty():
				if quantity and designed.size() == 1 and not designed[0].has("variant"):
					designed[0].merge({"minimum": 1 if capped else minimum, "exact": not capped}, true)
					if capped:
						designed[0].maximum = minimum
				continue
			if native_added:
				continue
			if capped:
				minimum = 1
			var motif := {"quote": part, "kind": kind, "minimum": minimum, "exact": (quantity != null and not capped) or singular}
			if capped:
				var value := quantity.get_string(1).to_lower()
				motif.maximum = int(QUANTITIES.get(value, value.to_int()))
			motifs.append(motif)
			native_added = true

static func _ground_forest(motifs: Array, parts: PackedStringArray) -> void:
	var quantities := {
		"tree": "([0-9]{1,3})\\s+(?:высоких\\s+)?(?:деревьев|trees)\\b",
		"pine": "([0-9]{1,3})\\s+(?:сосен|елей|pines)\\b",
		"building": "(два|две|три|[2345])\\s+(?:деревянных\\s+)?(?:домика|дома|здания|домиков|домов|cabins|houses)\\b"
	}
	for kind in quantities:
		var pattern := RegEx.create_from_string("(*UCP)(?i)\\b" + quantities[kind])
		for part in parts:
			var match_count := pattern.search(part)
			if not match_count:
				continue
			var prefix := part.left(match_count.get_start()).strip_edges().to_lower()
			if prefix.ends_with("до") or prefix.ends_with("не более") or prefix.ends_with("без") or prefix.ends_with("максимум"):
				continue
			var quantity := match_count.get_string(1).to_lower()
			var count: int = mini(100, {"два": 2, "две": 2, "три": 3}.get(quantity, quantity.to_int()))
			if count > 0:
				for index in range(motifs.size() - 1, -1, -1):
					if motifs[index].kind == kind:
						motifs.remove_at(index)
				motifs.append({"quote": part, "kind": kind, "minimum": count, "exact": true})
			break
	if not motifs.any(func(item): return item.kind in ["tree", "pine"]):
		var forest := RegEx.create_from_string(FOREST_BIOME)
		for part in parts:
			if forest.search(part.get_slice(":", 0).strip_edges()):
				motifs.append({"quote": part, "kind": "tree", "minimum": 4, "exact": false})
				break

static func _ground_structures(motifs: Array, parts: PackedStringArray) -> void:
	var named := {}
	var single := {}
	var non_building := RegEx.create_from_string("(*UCP)(?i)\\b(?:остров|скал|пустын|лес(?:а|у|ом|ной)?\\b|сосн|равнин|полян|берег|кратер|лагун|каньон|долин|пещер|колонн|столб|настил|грядк|троп|дюн|лестниц|island|forest|plain|desert|canyon|valley|shore|meadow|cave|columns?|pillars?|stairs|staircase|garden beds?)")
	var negative := RegEx.create_from_string("(*UCP)(?i)\\b(?:никаких|без|нет|no|without)\\s+(?:[\\p{L}-]+\\s+){0,2}$")
	var direct_count := RegEx.create_from_string("(*UCP)(?i)\\b(?:один|одна|одно|одну|одной|одного|one|single|1)\\s+(?:[\\p{L}-]+\\s+){0,2}$")
	var minimum_count := RegEx.create_from_string("(*UCP)(?i)хотя бы|как минимум|не менее|at least")
	var custom_outline := RegEx.create_from_string("(*UCP)(?i)в\\s+(?:форме|виде)|вместо\\s+(?:крыши|купола)|shaped|in\\s+the\\s+shape")
	var recognized_shapes := {}
	for kind in NAMED:
		var noun := RegEx.create_from_string("(*UCP)(?i)" + NAMED[kind])
		recognized_shapes[kind] = noun
		for part in parts:
			for found in noun.search_all(part):
				var before := part.left(found.get_start())
				if negative.search(before) != null or part.substr(found.get_end()).strip_edges().to_lower().begins_with("нет"):
					continue
				named[kind] = part
				var singular := found.get_string().to_lower() in ["пирамида", "пирамиду", "pyramid", "замок", "castle"]
				if (singular or direct_count.search(before) != null) and minimum_count.search(before) == null:
					single[kind] = true
	for index in range(motifs.size() - 1, -1, -1):
		var kind = motifs[index].kind
		var quote: String = motifs[index].quote
		# A named silhouette wins over a generic building or a wrong primitive.
		var native_candidate: bool = kind == "structure" and not motifs[index].has("variant") and not custom_outline.search(quote)
		if native_candidate or kind in GeneratedWorldPlan.LANDMARKS or kind in ["box", "cone", "composition", "boulder"]:
			for specific in named:
				if specific != "building" and recognized_shapes[specific].search(quote) != null:
					if not named.has(kind) or kind == "building":
						kind = specific
						motifs[index].kind = specific
						if not motifs[index].exact:
							motifs[index].minimum = 1
					break
		if kind in GeneratedWorldPlan.LANDMARKS:
			var names_kind: bool = named.has(kind) and recognized_shapes[kind].search(quote) != null
			var other_architecture: bool = (named.has("pyramid") or named.has("castle")) and kind != "building" and not named.has(kind)
			if not names_kind and (non_building.search(quote) != null or other_architecture or (kind in ["pyramid", "castle"] and not named.has(kind))):
				motifs.remove_at(index)
			elif single.has(kind) and names_kind:
				motifs[index].merge({"minimum": 1, "exact": true}, true)
	for kind in named:
		if motifs.any(func(item): return item.kind == "structure" and recognized_shapes[kind].search(item.quote) != null):
			continue
		if not motifs.any(func(item): return item.kind == kind):
			var noun := RegEx.create_from_string("(*UCP)(?i)" + NAMED[kind])
			var quantities := motifs.filter(func(item): return item.kind == "composition" and item.exact and noun.search(item.quote) != null)
			var motif := {"quote": named[kind], "kind": kind, "minimum": 1}
			if single.has(kind):
				motif.exact = true
			elif not quantities.is_empty():
				motif.merge({"minimum": quantities[0].minimum, "exact": true}, true)
			motifs.append(motif)

static func _index(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value == floor(value) and value >= low and value <= high

static func valid(brief: Dictionary, description: String) -> bool:
	if not brief.get("motifs") is Array:
		return false
	var source := description.to_lower()
	for motif in brief.motifs:
		if not motif is Dictionary or not motif.get("quote") is String or motif.quote.strip_edges().is_empty() or not source.contains(motif.quote.to_lower()):
			return false
		var count = motif.get("minimum")
		var limit := 100 if motif.get("kind") in ["tree", "pine"] + DESIGNED else 60
		if motif.get("kind") not in GeneratedWorldPlan.SHAPES + OTHER + DESIGNED or not _index(count, 1, limit):
			return false
	return true

static func shapes(brief: Dictionary, rules: Dictionary) -> Array:
	var allowed := PRIMITIVES.duplicate()
	for motif in brief.motifs:
		if motif.kind in GeneratedWorldPlan.SHAPES and motif.kind not in allowed:
			allowed.append(motif.kind)
	for feature in rules.get("features", []):
		if feature.shape not in allowed:
			allowed.append(feature.shape)
	if rules.has("landmark") and rules.landmark not in allowed:
		allowed.append(rules.landmark)
	var designed_building: bool = brief.motifs.any(func(motif): return motif.kind == "structure" and motif.get("placement") != "passage")
	if rules.get("interior", false) and not designed_building and not allowed.any(func(shape): return shape in GeneratedWorldPlan.LANDMARKS):
		allowed.append("building")
	if rules.get("island", false) and "island_sea" not in allowed:
		allowed.append("island_sea")
	if rules.get("forbid_buildings", false):
		allowed = allowed.filter(func(shape): return shape not in GeneratedWorldPlan.LANDMARKS)
	if rules.get("only_sculptures", false):
		allowed = allowed.filter(func(shape): return shape in ["sphere", "cylinder", "box", "ring"])
	if rules.get("crater_rim", false):
		allowed = allowed.filter(func(shape): return shape in ["cone", "box", "boulder"])
	return allowed

# Give each requested silhouette its own required array. With a single shared
# enum a constrained decoder can satisfy every JSON rule by repeating one shape.
static func groups(brief: Dictionary, allowed: Array, rules: Dictionary) -> Dictionary:
	var counts := {}
	for motif in brief.motifs:
		var kind: String = motif.kind
		if kind in allowed or kind in ["water", "lava"]:
			counts[kind] = maxi(counts.get(kind, 0), int(motif.minimum))
	if rules.get("island", false) or counts.has("island_sea"):
		counts.island_sea = 1
		if rules.get("coast", false):
			counts.erase("water")
	elif rules.get("beach", false):
		counts.water = 1
	return counts

static func accessible_groups(brief: Dictionary) -> Dictionary:
	var groups := {}
	var access := RegEx.create_from_string("(*UCP)(?i)^\\s+(?:с\\s+(?:(?:открыт\\p{L}*|доступн\\p{L}*)\\s+)?интерьер\\p{L}*|with\\s+(?:(?:open|accessible)\\s+)?interiors?|are\\s+enterable)\\b")
	for motif in brief.motifs:
		if motif.kind not in NAMED or int(motif.minimum) < 2:
			continue
		var noun := RegEx.create_from_string("(*UCP)(?i)" + NAMED[motif.kind]).search(motif.quote)
		if not noun or not access.search(motif.quote.substr(noun.get_end())):
			continue
		var group := {"count": int(motif.minimum)}
		var before: String = motif.quote.left(noun.get_start()).strip_edges().to_lower()
		if RegEx.create_from_string("(*UCP)\\b(?:деревянн\\p{L}*|wooden)$").search(before):
			group.surface = "wood"
		elif RegEx.create_from_string("(*UCP)\\b(?:каменн\\p{L}*|stone)$").search(before):
			group.surface = "stone"
		if int(groups.get(motif.kind, {}).get("count", 0)) <= group.count:
			groups[motif.kind] = group
	return groups

static func group_schema(schema: Dictionary, counts: Dictionary, motifs: Array = [], accessible: Dictionary = {}) -> void:
	if counts.is_empty():
		return
	var source: Dictionary = schema.properties.forms
	var properties := {}
	var minimum_total := 0
	for kind in counts:
		var group: Dictionary = source.duplicate(true)
		var dense_trees: bool = kind in ["tree", "pine"] and counts[kind] > 24
		group.minItems = 4 if dense_trees else counts[kind]
		minimum_total += int(group.minItems)
		var exact := motifs.any(func(item): return item.kind == kind and item.get("exact", false))
		group.maxItems = group.minItems if exact or kind == "island_sea" else maxi(group.minItems, mini(24, int(source.maxItems)))
		if dense_trees:
			group.maxItems = 8
		elif kind in ["crab", "rabbit", "stump", "dune"] + Animals.KINDS and not exact:
			group.maxItems = group.minItems + 2
		for motif in motifs:
			if motif.kind == kind and motif.has("maximum"):
				group.maxItems = maxi(group.minItems, mini(group.maxItems, int(motif.maximum)))
		var fields: Dictionary = group.items.properties
		fields.erase("shape")
		group.items.required.erase("shape")
		if kind in ["water", "lava", "island_sea"]:
			fields.erase("surface")
			group.items.required.erase("surface")
		else:
			fields.surface.enum = ["stone", "matte", "wood", "metal"]
		if kind not in GeneratedWorldPlan.LANDMARKS:
			fields.erase("interior")
			group.items.required.erase("interior")
		elif accessible.has(kind) and int(accessible[kind].count) >= int(group.maxItems):
			if fields.interior.has("anyOf"):
				fields.interior = fields.interior.anyOf[0]
			if accessible[kind].has("surface"):
				fields.surface = {"const": accessible[kind].surface}
		properties[kind] = group
	var details: Dictionary = source.duplicate(true)
	details.minItems = 0
	details.maxItems = maxi(0, mini(12, int(source.maxItems) - minimum_total))
	var other_shapes: Array = details.items.properties.shape.enum.filter(func(shape): return not counts.has(shape))
	if not other_shapes.is_empty():
		details.items.properties.shape.enum = other_shapes
		properties.details = details
	schema.properties.forms = {"type": "object", "additionalProperties": false, "required": counts.keys(), "properties": properties}

static func unpack(world: Dictionary, counts: Dictionary) -> void:
	if not world.get("forms") is Dictionary:
		return
	var by_kind: Dictionary = world.forms
	var forms := []
	for kind in by_kind:
		if (not counts.has(kind) and kind != "details") or not by_kind[kind] is Array:
			return
		for form in by_kind[kind]:
			if not form is Dictionary:
				return
			if kind != "details":
				form.shape = "box" if kind in ["water", "lava"] else kind
				if kind in ["island_sea", "water", "lava"]:
					form.surface = "lava" if kind == "lava" else "water"
			forms.append(form)
	world.forms = forms

static func apply_animal_actions(world: Dictionary, brief: Dictionary) -> void:
	if not world.get("forms") is Array:
		return
	var actions := {}
	for motif in brief.motifs:
		if motif.kind in Animals.KINDS and motif.has("animal_action"):
			actions[motif.kind] = motif.animal_action
	for form in world.forms:
		if form is Dictionary and actions.has(form.get("shape")):
			form.animal_action = actions[form.shape]

static func errors(world: Dictionary, brief: Dictionary, allowed: Array) -> Array[String]:
	var result: Array[String] = []
	for form in world.forms:
		if form.shape not in allowed and not form.has("model"):
			result.append("Форма %s не следует из описания. Используй только %s." % [form.shape, ", ".join(allowed)])
			break
	for motif in brief.motifs:
		var kind: String = motif.kind
		# Terrain and composite silhouettes are expressed by the palette and free geometry.
		if kind in ["terrain", "composition"] + DESIGNED or (kind in GeneratedWorldPlan.SHAPES and kind not in allowed):
			continue
		var locations := {}
		for form in world.forms:
			if form.shape == kind or (kind in ["water", "lava"] and form.get("surface") == kind):
				locations[Vector2i(form.x, form.z)] = true
		if locations.size() < int(motif.minimum):
			result.append("Для «%s» размести %s хотя бы в %d отдельных позициях." % [motif.quote, kind, motif.minimum])
		elif motif.get("exact", false) and locations.size() > int(motif.minimum):
			result.append("Для «%s» требуется ровно %d объектов %s." % [motif.quote, motif.minimum, kind])
		elif motif.has("maximum") and locations.size() > int(motif.maximum):
			result.append("Для «%s» допустимо не более %d объектов %s." % [motif.quote, motif.maximum, kind])
	return result
