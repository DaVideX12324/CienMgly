extends StaticBody2D

## Zablokowane schody wyjścia, dopóki żyje strażnik mapy (procedural_level: "boss": {"locks_exit": true, "exit_rubble":
## [sceny]} — wariant losowany z seeda mapy). Warianty: scenes/objects/caves/exit_rubble.tscn (zawał kamieni) i
## exit_overgrowth.tscn (schody zarośnięte grzybami). Elementy układa setup() na prostokącie schodów — głównie
## rock_textures (kolory otoczenia), z domieszką accent_textures. Przy podejściu komunikat; po pokonaniu strażnika
## collapse(): kamienie się osypują albo grzyby więdną (collapse_style), kurz i dźwięk, potem węzeł znika.

## Kamienie w kolorach otoczenia (większość stosu). Kolejność: od największych.
@export var rock_textures: Array[Texture2D] = []
## Drobne kamienie i odłamki (wypełnienie i osyp przed schodami).
@export var small_textures: Array[Texture2D] = []
## Kamienie w innych kolorach — domieszka.
@export var accent_textures: Array[Texture2D] = []
@export_range(0.0, 1.0) var accent_chance := 0.2
## Ile elementów na kratkę (16×16 px) schodów: duże (pierwsze trzy z rock_textures), pozostałe z rock_textures, drobne.
@export var big_per_cell := 0.3
@export var rocks_per_cell := 0.5
@export var smalls_per_cell := 0.7
## Jak blisko mogą stać elementy: 1 = stykają się obrysami, mniej = nachodzą na siebie.
@export_range(0.2, 1.5) var spacing := 0.6
## Jak daleko (px) osyp wychodzi przed schody.
@export var spill_px := 10.0
@export var message_key := "gate.exit_locked"
@export var message_fallback := "Przejście zasypane. Najpierw pokonaj strażnika tej mapy."
@export var collapse_sound := "res://assets/audio/sfx/Helton Yan's Pixel Combat - Single Files/DSGNImpt_EXPLOSION-Bass Hit_HY_PC-003.wav"
## Jak znika po pokonaniu strażnika: CRUMBLE — kamienie osypują się w dół, WITHER — grzyby więdną (kurczą się w miejscu).
enum CollapseStyle { CRUMBLE, WITHER }
@export var collapse_style := CollapseStyle.CRUMBLE

const MESSAGE_COOLDOWN_MSEC := 3000
const DIRECTIONS := {"N": Vector2(0, -1), "E": Vector2(1, 0), "S": Vector2(0, 1), "W": Vector2(-1, 0)}

@onready var _shape: CollisionShape2D = $CollisionShape2D
@onready var _warn: Area2D = $Warn
@onready var _warn_shape: CollisionShape2D = $Warn/CollisionShape2D
@onready var _rocks: Node2D = $Rocks
@onready var _dust: CPUParticles2D = $Dust

var _last_message_msec := -MESSAGE_COOLDOWN_MSEC
var _collapsing := false
var _placed: Array = []  # [punkt, promień] postawionych elementów (odstępy w setup)
## Najniższy punkt sortowania (y-sort) elementów: niżej leżące rysują się pod ścianą, która zasłania dolny rząd schodów W / E.
var _sort_limit_y := INF


func _ready() -> void:
	_warn.body_entered.connect(_on_warn_body_entered)


## Układa gruz na prostokącie schodów (współrzędne rodzica, px). direction = "N" / "E" / "S" / "W" — w którą stronę
## prowadzą schody (osyp wysypuje się w przeciwną, do sali). seed_value — ten sam wygląd przy każdym wejściu.
## visual_rect — gdzie leżą kamienie / grzyby, jeśli inaczej niż kolizja (schody W / E: cała grafika stopni,
## kolizja tylko na rzędach, po których chodzi gracz); pusty = stairs_rect.
func setup(stairs_rect: Rect2, direction: String, seed_value: int, visual_rect := Rect2()) -> void:
	position = stairs_rect.get_center()
	if visual_rect.has_area():
		visual_rect.position -= position
	else:
		visual_rect = Rect2(-stairs_rect.size / 2.0, stairs_rect.size)
	var local_rect := visual_rect
	_dust.position = local_rect.get_center()
	var body_bottom := stairs_rect.size.y / 2.0
	_sort_limit_y = body_bottom - 1.0 if local_rect.end.y > body_bottom else INF
	var toward_room: Vector2 = -DIRECTIONS.get(direction, Vector2(0, -1))

	var body_shape := RectangleShape2D.new()
	body_shape.size = stairs_rect.size
	_shape.shape = body_shape
	var warn_shape := RectangleShape2D.new()
	warn_shape.size = stairs_rect.size + Vector2(40, 40)  # 20 px wokół — komunikat, zanim gracz dotknie gruzu
	_warn_shape.shape = warn_shape

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_placed.clear()
	var cells := local_rect.size.x * local_rect.size.y / 256.0
	var big_count := maxi(2, roundi(cells * big_per_cell))
	var rock_count := maxi(2, roundi(cells * rocks_per_cell))
	var small_count := maxi(3, roundi(cells * smalls_per_cell))
	var inner := local_rect.grow(-4)
	for i in range(big_count):
		_place(_pick_rock(rng, true), inner, rng, spacing)
	for i in range(rock_count):
		_place(_pick_rock(rng, false), inner, rng, spacing)
	for i in range(small_count):
		_place(_pick_small(rng), local_rect.grow(-1), rng, spacing * 0.7)
	# Osyp: drobne elementy przed schodami, od strony sali.
	var spill_rect := _spill_rect(local_rect, toward_room)
	for i in range(maxi(3, small_count / 2)):
		_place(_pick_small(rng), spill_rect, rng, spacing * 0.7)
	_dust.emission_rect_extents = local_rect.size / 2.0


## Stawia element w losowym punkcie prostokąta, z odstępem od już postawionych (kilka prób; brak miejsca — pomija).
func _place(texture: Texture2D, rect: Rect2, rng: RandomNumberGenerator, gap: float) -> void:
	if texture == null:
		return
	var radius := minf(texture.get_width(), texture.get_height()) / 2.0
	for attempt in range(12):
		var point := Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))
		var free := true
		for other: Array in _placed:
			if point.distance_to(other[0]) < (radius + float(other[1])) * gap:
				free = false
				break
		if free:
			_placed.append([point, radius])
			_add_rock(texture, point, rng)
			return


## Pas przed schodami (od strony sali), spill_px głębokości.
func _spill_rect(rect: Rect2, toward_room: Vector2) -> Rect2:
	if toward_room.y > 0:
		return Rect2(rect.position.x, rect.end.y, rect.size.x, spill_px)
	if toward_room.y < 0:
		return Rect2(rect.position.x, rect.position.y - spill_px, rect.size.x, spill_px)
	if toward_room.x > 0:
		return Rect2(rect.end.x, rect.position.y, spill_px, rect.size.y)
	return Rect2(rect.position.x - spill_px, rect.position.y, spill_px, rect.size.y)


func _pick_rock(rng: RandomNumberGenerator, prefer_big: bool) -> Texture2D:
	if not accent_textures.is_empty() and rng.randf() < accent_chance:
		return accent_textures[rng.randi_range(0, accent_textures.size() - 1)]
	if rock_textures.is_empty():
		return null
	var last := rock_textures.size() - 1
	if prefer_big:
		last = mini(last, 2)  # pierwsze trzy to największe głazy — trzon stosu
	return rock_textures[rng.randi_range(0, last)]


func _pick_small(rng: RandomNumberGenerator) -> Texture2D:
	if small_textures.is_empty():
		return null
	return small_textures[rng.randi_range(0, small_textures.size() - 1)]


## Element jako Sprite2D z punktem odniesienia u podstawy (y-sort z graczem). Poniżej _sort_limit_y punkt odniesienia
## podnosi się do limitu, a obrazek zostaje na miejscu (offset) — element rysuje się pod ścianą przed schodami.
func _add_rock(texture: Texture2D, point: Vector2, rng: RandomNumberGenerator) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.offset = Vector2(0, -texture.get_height() / 2.0 + 2)
	sprite.flip_h = rng.randf() < 0.5
	point = point.round()
	if point.y > _sort_limit_y:
		sprite.offset.y += point.y - _sort_limit_y
		point.y = _sort_limit_y
	sprite.position = point
	_rocks.add_child(sprite)


func _on_warn_body_entered(body: Node2D) -> void:
	if _collapsing or not body.is_in_group("player"):
		return
	var now := Time.get_ticks_msec()
	if now - _last_message_msec < MESSAGE_COOLDOWN_MSEC:
		return
	_last_message_msec = now
	var loot := _singleton("LootManager")
	if loot and loot.has_method("show_message_toast"):
		loot.call("show_message_toast", QuizRpgI18n.t(message_key, message_fallback))


## Strażnik pokonany: drżenie, kamienie rozsypują się i znikają, kurz i dźwięk; przejście wolne od razu.
func collapse() -> void:
	if _collapsing or not is_inside_tree() or is_queued_for_deletion():
		return  # boss zniknął razem z całą mapą (zmiana mapy) — nie ma czego animować
	_collapsing = true
	_shape.set_deferred("disabled", true)
	_warn.set_deferred("monitoring", false)
	_play_sound()
	_dust.restart()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var longest := 0.0
	for piece: Sprite2D in _rocks.get_children():
		var delay := rng.randf_range(0.0, 0.45)
		var duration := 0.0
		if collapse_style == CollapseStyle.WITHER:
			duration = _wither(piece, delay, rng)
		else:
			duration = _crumble(piece, delay, rng)
		longest = maxf(longest, delay + duration)
	var finish := create_tween()  # tween ginie razem z węzłem (zmiana mapy w trakcie animacji)
	finish.tween_interval(maxf(longest, _dust.lifetime) + 0.1)
	finish.tween_callback(queue_free)


## Kamień: drży, osuwa się w dół i blednie. Zwraca czas animacji (bez opóźnienia).
func _crumble(rock: Sprite2D, delay: float, rng: RandomNumberGenerator) -> float:
	var start := rock.position
	var tween := create_tween()
	tween.tween_interval(delay)
	for i in range(3):  # drżenie przed osunięciem
		tween.tween_property(rock, "position", start + Vector2(rng.randf_range(-1.5, 1.5), 0), 0.05)
	var fall := start + Vector2(rng.randf_range(-8, 8), rng.randf_range(4, 12))
	tween.tween_property(rock, "position", fall, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(rock, "modulate:a", 0.0, 0.45).set_delay(0.15)
	return 0.15 + 0.45


## Grzyb: ciemnieje, kurczy się do podstawy i blednie. Zwraca czas animacji (bez opóźnienia).
func _wither(mushroom: Sprite2D, delay: float, rng: RandomNumberGenerator) -> float:
	var duration := rng.randf_range(0.5, 0.8)
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_property(mushroom, "modulate", Color(0.55, 0.45, 0.4, 1.0), 0.2)
	tween.tween_property(mushroom, "scale", Vector2(1.15, 0.0), duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(mushroom, "modulate:a", 0.0, duration)
	return 0.2 + duration


func _play_sound() -> void:
	var audio := get_node_or_null("/root/AudioService")
	if audio == null or not audio.has_method("play_sfx") or not ResourceLoader.exists(collapse_sound):
		return
	audio.call("play_sfx", load(collapse_sound), -2.0, 0.8)


func _singleton(singleton_name: String) -> Node:
	var core := get_node_or_null("/root/CoreManager")
	if core and core.has_method("get_singleton"):
		var s: Variant = core.call("get_singleton", singleton_name)
		if s is Node:
			return s
	return get_node_or_null("/root/" + singleton_name)
