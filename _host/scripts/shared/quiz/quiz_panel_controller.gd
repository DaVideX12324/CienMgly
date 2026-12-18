extends RefCounted

signal answered(result: Dictionary, submitted_answer: Dictionary)
## Gracz zamknął wyjaśnienie (Enter / klik) — kontroler może przejść dalej (is_awaiting_continue()).
signal continued

## Tryby explanation_mode (kiedy pokazać wyjaśnienie, pole "explanation") i wait_mode (kiedy po odpowiedzi czekać
## na Enter / klik): zawsze, tylko po złej odpowiedzi / czasie, nigdy.
const EXPLAIN_ALWAYS := "always"
const EXPLAIN_WRONG := "wrong"
const EXPLAIN_NEVER := "never"
## Najkrótszy czas po odpowiedzi, zanim Enter / klik przejdzie dalej (żeby nie przeklikać razem z odpowiedzią).
const CONTINUE_MIN_MSEC := 500
## Bez czekania na gracza: dodatkowy czas na przeczytanie wyjaśnienia (na znak) i górna granica całej pauzy.
const EXPLANATION_SEC_PER_CHAR := 0.05
const EXPLANATION_MAX_DELAY := 8.0

const TEXT_PRIMARY := Color(0.95, 0.95, 0.98)
const TEXT_SECONDARY := Color(0.65, 0.65, 0.72)
## Ramka kursora klawiatury (karta pary, luka) i kolor wybranego słowa.
const CURSOR_FRAME := Color(1.0, 0.85, 0.2)
const FEEDBACK_CORRECT_FILL := Color(0.12, 0.42, 0.18, 0.95)
const FEEDBACK_CORRECT_BORDER := Color(0.3, 1.0, 0.4, 1.0)
const FEEDBACK_WRONG_FILL := Color(0.42, 0.12, 0.12, 0.95)
const FEEDBACK_WRONG_BORDER := Color(1.0, 0.3, 0.3, 1.0)
const MATCH_COLORS: Array[Color] = [
	Color(0.28, 0.70, 0.98),
	Color(0.96, 0.78, 0.22),
	Color(0.80, 0.50, 0.96),
	Color(0.96, 0.54, 0.28),
	Color(0.32, 0.82, 0.88),
	Color(0.58, 0.64, 0.96),
]
const MATCH_TAGS: Array[String] = ["[A]", "[B]", "[C]", "[D]", "[E]", "[F]"]
## Najszersza lewa kolumna par (część szerokości ekranu) — dłuższe lewe pozycje się zawijają.
const MATCH_LEFT_MAX_SHARE := 0.35

var command_vbox: VBoxContainer
var quiz_panel: VBoxContainer
var result_label: Label
var correct_answer_label: Label
## Wyjaśnienie i podpowiedź „Enter / klik — dalej” po odpowiedzi — opcjonalne (scena bez ExplanationLabel =
## bez wyjaśnień i bez czekania na gracza).
var explanation_label: Label
var explanation_mode := EXPLAIN_WRONG
var wait_mode := EXPLAIN_NEVER
var _shown_explanation := ""
var question_label: Label
var hint_label: Label
var timer_label: Label
var timer_bar: ProgressBar
var mc_box: Control
var mc_buttons: Array[Button] = []
var tf_box: Control
var tf_buttons: Array[Button] = []
var fill_text_box: VBoxContainer
var pattern_label: Label
var fill_input: LineEdit
var fill_confirm: Button
var fill_tiles_box: VBoxContainer
var gap_row: HFlowContainer
var tile_row: HFlowContainer
var tiles_confirm: Button
var matching_box: VBoxContainer
var match_left: VBoxContainer
var match_right: VBoxContainer
var match_confirm: Button

## > 0: rozmiar tekstu kafelków, luk i przycisków par (moduł z własną czcionką, np. pikselową);
## 0 = dotychczasowe rozmiary.
var text_size := 0
var _current_question: Dictionary = {}
var _answering := false
var _time_left := 0.0
var _total_time := 0.0
var _tile_slots: Array[String] = []
var _tile_buttons: Array[Button] = []
var _gap_buttons: Array[Button] = []
var _tile_texts: Array[String] = []
## Luki: najpierw wybór luki albo słowa, potem tylko druga strona (luka -> słowo, słowo -> luka).
var _sel_gap := -1
var _sel_tile := -1
var _tile_row := 1  # kursor klawiatury: 0 = wiersz luk, 1 = kafelki (+ „Potwierdź” na końcu)
var _gap_cursor := 0
var _tile_cursor := 0  # kafelek 0..n-1, n = „Potwierdź”
var _match_cursor := Vector2i.ZERO  # kursor klawiatury w parach: x 0 = lewa, 1 = prawa, 2 = „Potwierdź”; y = wiersz
## Pary: wybrana karta (strona 0 = lewa, 1 = prawa; -1 = brak) — potem tylko karta z przeciwnej strony.
var _match_sel_side := -1
var _match_sel_idx := -1
var _match_pairs: Dictionary = {}
var _match_left_buttons: Array[Button] = []
var _match_right_buttons: Array[Button] = []
var _mc_selected_idx: int = 0
## Własny wygląd zaznaczenia odpowiedzi (np. linia pod pozycją jak w RPG Makerze):
## selection_styler.call(btn, selected). Bez niego — strzałka „► ” i żółty tekst.
var selection_styler: Callable
## Numery „[1] ” przed odpowiedziami (klawisze 1–4 działają także bez nich).
var show_index_prefix := true
var _tf_selected_idx: int = 0
var _awaiting_continue := false
var _continue_ready_msec := 0


## `nodes`: węzły przeniesione poza panel quizu (np. pytanie i czas w oknie u góry ekranu) —
## question_label, timer_label, timer_bar, result_label, correct_answer_label, explanation_label; brak klucza =
## ścieżka domyślna w command_vbox / QuizPanel (explanation_label: ExplanationLabel, może go nie być).
## Tłumaczenia przez autoload I18nService pobrany z drzewa (identyfikator autoloadu nie kompiluje się, gdy skrypt ładuje się przed autoloadami, np. w testach -s).
static func _i18n_service() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("I18nService")
	return null


static func _i18n_t(key: String) -> String:
	var svc := _i18n_service()
	return str(svc.call("t", key)) if svc else key


static func _i18n_tf(key: String, args: Dictionary) -> String:
	var svc := _i18n_service()
	return str(svc.call("tf", key, args)) if svc else key


func setup(p_command_vbox: VBoxContainer, nodes: Dictionary = {}) -> void:
	command_vbox = p_command_vbox
	quiz_panel = command_vbox.get_node("QuizPanel") as VBoxContainer
	result_label = _pick(nodes, "result_label", command_vbox, "ResultLabel") as Label
	correct_answer_label = _pick(nodes, "correct_answer_label", command_vbox, "CorrectAnswerLabel") as Label
	if nodes.get("explanation_label") != null:
		explanation_label = nodes["explanation_label"] as Label
	else:
		explanation_label = command_vbox.get_node_or_null("ExplanationLabel") as Label
	question_label = _pick(nodes, "question_label", quiz_panel, "QuestionLabel") as Label
	hint_label = quiz_panel.get_node("HintLabel") as Label
	timer_label = _pick(nodes, "timer_label", quiz_panel, "TimerLabel") as Label
	timer_bar = _pick(nodes, "timer_bar", quiz_panel, "TimerBar") as ProgressBar
	mc_box = quiz_panel.get_node("MC_Box") as Control
	mc_buttons = [
		mc_box.get_node("Btn0") as Button,
		mc_box.get_node("Btn1") as Button,
		mc_box.get_node("Btn2") as Button,
		mc_box.get_node("Btn3") as Button,
	]
	tf_box = quiz_panel.get_node("TF_Box") as Control
	tf_buttons = [
		tf_box.get_node("BtnTrue") as Button,
		tf_box.get_node("BtnFalse") as Button,
	]
	fill_text_box = quiz_panel.get_node("FillText_Box") as VBoxContainer
	pattern_label = fill_text_box.get_node("PatternHint") as Label
	fill_input = fill_text_box.get_node("Input") as LineEdit
	fill_confirm = fill_text_box.get_node("Confirm") as Button
	fill_tiles_box = quiz_panel.get_node("FillTiles_Box") as VBoxContainer
	gap_row = fill_tiles_box.get_node("GapRow") as HFlowContainer
	tile_row = fill_tiles_box.get_node("TileRow") as HFlowContainer
	tiles_confirm = fill_tiles_box.get_node("Confirm") as Button
	matching_box = quiz_panel.get_node("Matching_Box") as VBoxContainer
	match_left = matching_box.get_node("MatchGrid/LeftCol") as VBoxContainer
	match_right = matching_box.get_node("MatchGrid/RightCol") as VBoxContainer
	match_confirm = matching_box.get_node("Confirm") as Button

	for i in range(mc_buttons.size()):
		var index := i
		mc_buttons[i].pressed.connect(func(): _submit_answer(answer_multiple_choice(index)))
	tf_buttons[0].pressed.connect(func(): _submit_answer(answer_true_false(true)))
	tf_buttons[1].pressed.connect(func(): _submit_answer(answer_true_false(false)))
	fill_confirm.pressed.connect(func(): _submit_answer(answer_fill_text()))
	fill_input.text_submitted.connect(func(_value: String): _submit_answer(answer_fill_text()))
	tiles_confirm.pressed.connect(func(): _submit_answer(answer_fill_tiles()))
	match_confirm.pressed.connect(func():
		if _answering:
			_submit_answer(answer_matching())
	)


func _ts(default_size: int) -> int:
	return text_size if text_size > 0 else default_size


func _pick(nodes: Dictionary, key: String, parent: Node, path: String) -> Node:
	return nodes[key] if nodes.has(key) and nodes[key] != null else parent.get_node(path)


func apply_visual_style(button_styler: Callable) -> void:
	question_label.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	question_label.add_theme_font_size_override("font_size", 20)
	hint_label.add_theme_color_override("font_color", TEXT_SECONDARY)
	hint_label.add_theme_font_size_override("font_size", 14)
	correct_answer_label.add_theme_color_override("font_color", Color(0.35, 0.95, 0.45))
	correct_answer_label.add_theme_font_size_override("font_size", 16)
	if explanation_label:
		explanation_label.add_theme_color_override("font_color", TEXT_SECONDARY)
		explanation_label.add_theme_font_size_override("font_size", 15)
	for btn in mc_buttons:
		button_styler.call(btn, 17)
	for btn in tf_buttons:
		button_styler.call(btn, 18)
	button_styler.call(fill_confirm, 17)
	button_styler.call(tiles_confirm, 17)
	button_styler.call(match_confirm, 17)
	_style_progress_bar(timer_bar, Color(0.92, 0.74, 0.24), Color(0.2, 0.18, 0.1), 2)


func _style_progress_bar(bar: ProgressBar, fill_color: Color, bg_color: Color, corner: int) -> void:
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.corner_radius_top_left = corner
	fill.corner_radius_top_right = corner
	fill.corner_radius_bottom_left = corner
	fill.corner_radius_bottom_right = corner
	bar.add_theme_stylebox_override("fill", fill)

	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = bg_color
	bg.corner_radius_top_left = corner
	bg.corner_radius_top_right = corner
	bg.corner_radius_bottom_left = corner
	bg.corner_radius_bottom_right = corner
	bar.add_theme_stylebox_override("background", bg)


## Etykieta czasu ma stałą szerokość (jak na starcie pytania — czas tylko maleje, więc to najszerszy tekst), inaczej
## pasek obok niej skacze przy każdej zmianie liczby cyfr (np. „10.0 s” -> „9.9 s”). Tylko rośnie, nie kurczy się.
func _reserve_timer_label_width() -> void:
	var font := timer_label.get_theme_font("font")
	if font == null:
		return
	var w := font.get_string_size(timer_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, timer_label.get_theme_font_size("font_size")).x
	timer_label.custom_minimum_size.x = maxf(timer_label.custom_minimum_size.x, ceilf(w))
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func tick(delta: float) -> void:
	if not _answering:
		return
	_time_left = maxf(_time_left - delta, 0.0)
	timer_bar.value = (_time_left / maxf(_total_time, 0.001)) * 100.0
	timer_label.text = _i18n_tf("host.quiz.time", {"seconds": "%.1f" % _time_left})
	if _time_left <= 0.0:
		_submit_timeout()


func handle_input(event: InputEvent) -> bool:
	if _awaiting_continue:
		return _handle_continue_input(event)
	if not _answering:
		return false
	if not (event is InputEventKey) or not event.pressed or event.is_echo():
		return false
	var key_event: InputEventKey = event as InputEventKey
	var key: int = int(key_event.keycode)

	match str(_current_question.get("type", "multiple_choice")):
		"multiple_choice":
			# Direct number keys [1] - [4] (main keyboard & numpad)
			if _answer_index(event) == 0 and mc_buttons.size() > 0 and mc_buttons[0].visible and not mc_buttons[0].disabled:
				_mc_selected_idx = 0
				_refresh_mc_selection()
				_submit_answer(answer_multiple_choice(0))
				return true
			if _answer_index(event) == 1 and mc_buttons.size() > 1 and mc_buttons[1].visible and not mc_buttons[1].disabled:
				_mc_selected_idx = 1
				_refresh_mc_selection()
				_submit_answer(answer_multiple_choice(1))
				return true
			if _answer_index(event) == 2 and mc_buttons.size() > 2 and mc_buttons[2].visible and not mc_buttons[2].disabled:
				_mc_selected_idx = 2
				_refresh_mc_selection()
				_submit_answer(answer_multiple_choice(2))
				return true
			if _answer_index(event) == 3 and mc_buttons.size() > 3 and mc_buttons[3].visible and not mc_buttons[3].disabled:
				_mc_selected_idx = 3
				_refresh_mc_selection()
				_submit_answer(answer_multiple_choice(3))
				return true

			# Nawigacja po siatce odpowiedzi wg faktycznej liczby kolumn MC_Box (1 kolumna = lista,
			# 2 kolumny = siatka 2x2); góra / dół przeskakują o jeden wiersz, nie o stałe 2 pozycje.
			var cols: int = _mc_columns()
			if event.is_action_pressed("ui_left") or _act(event, &"move_left"):
				if cols > 1 and _mc_selected_idx % cols > 0 and mc_buttons[_mc_selected_idx - 1].visible:
					_mc_selected_idx -= 1
					_refresh_mc_selection()
					return true
			elif event.is_action_pressed("ui_right") or _act(event, &"move_right"):
				if cols > 1 and _mc_selected_idx % cols < cols - 1 and _mc_selected_idx + 1 < mc_buttons.size() and mc_buttons[_mc_selected_idx + 1].visible:
					_mc_selected_idx += 1
					_refresh_mc_selection()
					return true
			elif event.is_action_pressed("ui_up") or _act(event, &"move_up"):
				if _mc_selected_idx >= cols and mc_buttons[_mc_selected_idx - cols].visible:
					_mc_selected_idx -= cols
					_refresh_mc_selection()
				else:
					_move_mc_selection(-1)
				return true
			elif event.is_action_pressed("ui_down") or _act(event, &"move_down"):
				if _mc_selected_idx + cols < mc_buttons.size() and mc_buttons[_mc_selected_idx + cols].visible:
					_mc_selected_idx += cols
					_refresh_mc_selection()
				else:
					_move_mc_selection(1)
				return true

			if _is_choice_accept(event):
				_submit_answer(answer_multiple_choice(_mc_selected_idx))
				return true

		"true_false":
			if _answer_index(event) == 0:
				_tf_selected_idx = 0
				_refresh_tf_selection()
				_submit_answer(answer_true_false(true))
				return true
			if _answer_index(event) == 1:
				_tf_selected_idx = 1
				_refresh_tf_selection()
				_submit_answer(answer_true_false(false))
				return true
			if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") or _act(event, &"move_left") or _act(event, &"move_right"):
				_tf_selected_idx = 1 - _tf_selected_idx
				_refresh_tf_selection()
				return true
			if _is_choice_prev(event) or _is_choice_next(event):
				_move_tf_selection(1)
				return true
			if _is_choice_accept(event):
				_submit_answer(answer_true_false(_tf_selected_idx == 0))
				return true

		"fill_tiles":
			# Klawiatura: najpierw luka albo słowo, potem druga strona. Góra / dół / Tab — wiersz luk / kafelków (gdy nic
			# nie wybrano), lewo / prawo — w wierszu, Enter / Z / spacja — wybór (albo „Potwierdź”), 1–9 — kafelek wprost,
			# Backspace / Delete — anuluje wybór albo opróżnia lukę pod kursorem.
			var tile_key := _answer_index(event)  # kafelki 1–4: akcje odpowiedzi, 5–9: cyfry
			if tile_key < 0 and key >= KEY_5 and key <= KEY_9:
				tile_key = key - KEY_1
			if tile_key >= 0 and tile_key < _tile_buttons.size():
				_on_tile_clicked(tile_key)
				return true
			if event.is_action_pressed("ui_left") or _act(event, &"move_left"):
				_move_fill_cursor(-1)
				return true
			if event.is_action_pressed("ui_right") or _act(event, &"move_right"):
				_move_fill_cursor(1)
				return true
			var to_gaps := event.is_action_pressed("ui_up") or _act(event, &"move_up")
			var to_tiles := event.is_action_pressed("ui_down") or _act(event, &"move_down")
			if to_gaps or to_tiles or key == KEY_TAB:
				if _sel_gap < 0 and _sel_tile < 0:   # wybór blokuje wiersz: luka -> tylko słowa, słowo -> tylko luki
					_tile_row = 0 if to_gaps else (1 if to_tiles else 1 - _tile_row)
					if _tile_row == 1 and (_tile_cursor < _tile_buttons.size() and _tile_buttons[_tile_cursor].disabled):
						_tile_cursor = _next_free_tile(_tile_cursor, 1, true)
				_refresh_fill_tiles()
				return true
			if key in [KEY_BACKSPACE, KEY_DELETE]:
				if _sel_gap >= 0 or _sel_tile >= 0:
					_cancel_fill_selection()
				elif _tile_row == 0:
					_clear_gap(_gap_cursor)
				return true
			if _is_choice_accept(event):
				if _tile_row == 0:
					_on_gap_clicked(_gap_cursor)
				elif _tile_cursor >= _tile_buttons.size():
					_submit_answer(answer_fill_tiles())
				else:
					_on_tile_clicked(_tile_cursor)
				return true

		"matching":
			# Klawiatura: najpierw karta z dowolnej strony, potem tylko karta z przeciwnej (kursor przechodzi tam sam).
			# Góra / dół — wiersz (pod ostatnim „Potwierdź”), lewo / prawo — kolumna (gdy nic nie wybrano), Enter / Z /
			# spacja — wybór karty albo potwierdzenie, Backspace / Delete — anuluje wybór albo rozłącza parę pod kursorem.
			var locked := _match_sel_side >= 0
			if event.is_action_pressed("ui_up") or _act(event, &"move_up"):
				_move_match_cursor(Vector2i(0, -1))
				return true
			if event.is_action_pressed("ui_down") or _act(event, &"move_down"):
				_move_match_cursor(Vector2i(0, 1))
				return true
			if event.is_action_pressed("ui_left") or _act(event, &"move_left"):
				if not locked:
					_move_match_cursor(Vector2i(-1, 0))
				return true
			if event.is_action_pressed("ui_right") or _act(event, &"move_right"):
				if not locked:
					_move_match_cursor(Vector2i(1, 0))
				return true
			if key in [KEY_BACKSPACE, KEY_DELETE]:
				if locked:
					_match_cursor = Vector2i(_match_sel_side, _match_sel_idx)
					_match_sel_side = -1
					_match_sel_idx = -1
				elif _match_cursor.x < 2:
					_unpair(_match_cursor.x, _match_cursor.y)
				_refresh_match_cursor()
				return true
			if _is_choice_accept(event):
				if _match_cursor.x == 2:
					_submit_answer(answer_matching())
				else:
					_on_match_card(_match_cursor.x, _match_cursor.y)
				return true
	return false


func _get_quiz_manager() -> Node:
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and main_loop.root and main_loop.root.has_node("QuizManager"):
		return main_loop.root.get_node("QuizManager")
	return null


func start_question(question: Dictionary, base_difficulty: int) -> void:
	_current_question = question.duplicate(true)
	_answering = true
	quiz_panel.visible = true
	result_label.visible = false
	correct_answer_label.visible = false
	_hide_explanation()
	hide_quiz_modes()
	var qm := _get_quiz_manager()
	if qm and qm.has_method("get_question_display_text"):
		question_label.text = qm.get_question_display_text(_current_question)
	else:
		question_label.text = str(_current_question.get("question", _current_question.get("prompt", "")))

	if qm and qm.has_method("get_question_hint"):
		hint_label.text = qm.get_question_hint(_current_question)
	else:
		hint_label.text = str(_current_question.get("hint", ""))

	if qm and qm.has_method("get_question_time_limit"):
		_time_left = qm.get_question_time_limit(_current_question, 16.0, base_difficulty)
	else:
		_time_left = float(_current_question.get("time_limit", 16.0))
	_total_time = _time_left
	timer_label.text = _i18n_tf("host.quiz.time", {"seconds": "%.1f" % _time_left})
	_reserve_timer_label_width()
	timer_bar.value = 100.0

	match str(_current_question.get("type", "multiple_choice")):
		"multiple_choice":
			_build_mc(_current_question)
		"true_false":
			_build_tf()
		"fill_text":
			_build_fill_text(_current_question)
		"fill_tiles":
			_build_fill_tiles(_current_question)
		"matching":
			_build_matching(_current_question)
		_:
			_build_mc(_current_question)


func reset_question() -> void:
	_current_question = {}
	_answering = false
	_time_left = 0.0
	_total_time = 0.0
	_match_sel_side = -1
	_match_sel_idx = -1
	_sel_gap = -1
	_sel_tile = -1
	_match_pairs.clear()
	_tile_slots.clear()
	_tile_texts.clear()
	_tile_buttons.clear()
	_gap_buttons.clear()
	_match_left_buttons.clear()
	_match_right_buttons.clear()
	_mc_selected_idx = 0
	_tf_selected_idx = 0
	if quiz_panel:
		quiz_panel.visible = false
	if correct_answer_label:
		correct_answer_label.visible = false
	_hide_explanation()


func hide_quiz() -> void:
	_answering = false
	if quiz_panel:
		quiz_panel.visible = false
	_hide_explanation()


func get_desired_panel_width() -> float:
	if quiz_panel == null:
		return 0.0
	var desired_width := 0.0
	# Pytanie i czas tylko, gdy stoją w panelu (moduł może je trzymać w osobnym oknie, np. logu walki).
	if question_label and quiz_panel.is_ancestor_of(question_label):
		desired_width = maxf(desired_width, _measure_label_width(question_label))
	if timer_label and quiz_panel.is_ancestor_of(timer_label):
		desired_width = maxf(desired_width, _measure_label_width(timer_label))
	desired_width = maxf(desired_width, _measure_label_width(hint_label))
	desired_width = maxf(desired_width, _measure_result_width())

	if mc_box and mc_box.visible:
		# Siatka (MC_Box.columns > 1): kolumny obok siebie — najszersza odpowiedź × kolumny + odstępy.
		var cols := _mc_columns()
		var widest := 0.0
		for btn in mc_buttons:
			if btn.visible:
				widest = maxf(widest, _measure_button_width(btn))
		var sep := float(mc_box.get_theme_constant("h_separation")) if cols > 1 else 0.0
		desired_width = maxf(desired_width, widest * cols + sep * (cols - 1))
	elif tf_box and tf_box.visible:
		for btn in tf_buttons:
			if btn.visible:
				desired_width = maxf(desired_width, _measure_button_width(btn))
	elif fill_text_box and fill_text_box.visible:
		desired_width = maxf(desired_width, _measure_label_width(pattern_label))
		if fill_input:
			desired_width = maxf(desired_width, fill_input.get_combined_minimum_size().x)
		if fill_confirm:
			desired_width = maxf(desired_width, _measure_button_width(fill_confirm))
	elif fill_tiles_box and fill_tiles_box.visible:
		desired_width = maxf(desired_width, _measure_flow_container_width(gap_row))
		desired_width = maxf(desired_width, _measure_flow_container_width(tile_row))
		if tiles_confirm:
			desired_width = maxf(desired_width, _measure_button_width(tiles_confirm))
	elif matching_box and matching_box.visible:
		desired_width = maxf(desired_width, _measure_matching_width())
		if match_confirm:
			desired_width = maxf(desired_width, _measure_button_width(match_confirm))

	return desired_width


func show_feedback(result: Dictionary, submitted_answer: Dictionary) -> void:
	result_label.visible = true
	correct_answer_label.visible = false
	_show_correct_answer()
	_show_explanation_and_wait(result)
	if bool(result.get("correct", false)):
		result_label.text = _i18n_t("host.quiz.correct")
		result_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	else:
		result_label.text = _i18n_t("host.quiz.wrong_answer")
		if bool(result.get("timed_out", false)):
			result_label.text = _i18n_t("host.quiz.time_out")
		result_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))

	match str(_current_question.get("type", "multiple_choice")):
		"multiple_choice":
			var correct_index := int(result.get("correct_index", -1))
			if correct_index >= 0 and correct_index < mc_buttons.size():
				_apply_choice_feedback(mc_buttons[correct_index], true)
			var picked := int(submitted_answer.get("index", -1))
			if not bool(result.get("correct", false)) and picked >= 0 and picked < mc_buttons.size():
				_apply_choice_feedback(mc_buttons[picked], false)
		"true_false":
			var correct_tf_index := int(result.get("correct_index", -1))
			if correct_tf_index >= 0 and correct_tf_index < tf_buttons.size():
				_apply_choice_feedback(tf_buttons[correct_tf_index], true)
			if not bool(result.get("correct", false)) and submitted_answer.has("value"):
				var picked_tf_index: int = 0 if bool(submitted_answer.get("value", false)) else 1
				if picked_tf_index >= 0 and picked_tf_index < tf_buttons.size():
					_apply_choice_feedback(tf_buttons[picked_tf_index], false)
		"matching":
			var correct_pairs: Array = _current_question.get("pairs", [])
			var matched_right_indices: Dictionary = {}
			for left_idx in range(_match_left_buttons.size()):
				var btn_left: Button = _match_left_buttons[left_idx]
				if _match_pairs.has(left_idx):
					var right_idx: int = int(_match_pairs[left_idx])
					matched_right_indices[right_idx] = left_idx
					var is_pair_correct := false
					for cp in correct_pairs:
						if int(cp.get("left_index", -1)) == left_idx and int(cp.get("right_index", -1)) == right_idx:
							is_pair_correct = true
							break
					_apply_choice_feedback(btn_left, is_pair_correct)
					if right_idx >= 0 and right_idx < _match_right_buttons.size():
						_apply_choice_feedback(_match_right_buttons[right_idx], is_pair_correct)
				else:
					_apply_choice_feedback(btn_left, false)

			for right_idx in range(_match_right_buttons.size()):
				if not matched_right_indices.has(right_idx):
					_apply_choice_feedback(_match_right_buttons[right_idx], false)


func answer_multiple_choice(index: int) -> Dictionary:
	return {"index": index}


func answer_true_false(value: bool) -> Dictionary:
	return {"value": value}


func answer_fill_text() -> Dictionary:
	return {"text": fill_input.text if fill_input else ""}


func answer_fill_tiles() -> Dictionary:
	var placements: Dictionary = {}
	for i in range(_tile_slots.size()):
		placements[str(i)] = _tile_slots[i]
	return {"placements": placements}


func answer_matching() -> Dictionary:
	var pairs: Array = []
	for left_index in _match_pairs.keys():
		pairs.append({
			"left_index": left_index,
			"right_index": _match_pairs[left_index],
		})
	return {"pairs": pairs}


func hide_quiz_modes() -> void:
	mc_box.visible = false
	tf_box.visible = false
	fill_text_box.visible = false
	fill_tiles_box.visible = false
	matching_box.visible = false


func _submit_answer(player_answer: Dictionary) -> void:
	if not _answering:
		return
	_answering = false
	var qm := _get_quiz_manager()
	var result: Dictionary = {}
	if qm and qm.has_method("answer_current"):
		result = qm.answer_current(player_answer)
	else:
		result = {"correct": false}
	answered.emit(result, player_answer)


func _submit_timeout() -> void:
	if not _answering:
		return
	_answering = false
	var qm := _get_quiz_manager()
	var timeout_ans: Dictionary = {"type": "timeout"}
	if qm and qm.has_method("get_timeout_answer"):
		timeout_ans = qm.get_timeout_answer(_current_question)
	var result: Dictionary = {}
	if qm and qm.has_method("answer_current"):
		result = qm.answer_current(timeout_ans)
	else:
		result = {"correct": false}
	result["timed_out"] = true
	answered.emit(result, {})


func _build_mc(question: Dictionary) -> void:
	mc_box.visible = true
	var answers: Array = question.get("answers", [])
	_mc_selected_idx = 0
	for i in range(mc_buttons.size()):
		var btn: Button = mc_buttons[i]
		if i < answers.size():
			var prefix := "[%d] " % (i + 1) if show_index_prefix else ""
			var ans_str := str(answers[i])
			btn.text = prefix + ans_str
			btn.visible = true
			btn.disabled = false
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			btn.set_meta("base_text", prefix + ans_str)
			_clear_choice_feedback(btn)
			if not btn.mouse_entered.is_connected(_on_mc_button_hover.bind(i)):
				btn.mouse_entered.connect(_on_mc_button_hover.bind(i))
		else:
			btn.visible = false
	_refresh_mc_selection()


func _build_tf() -> void:
	tf_box.visible = true
	_tf_selected_idx = 0
	var tf_texts := ["[1] " + _i18n_t("host.quiz.true"), "[2] " + _i18n_t("host.quiz.false")] if show_index_prefix else [_i18n_t("host.quiz.true"), _i18n_t("host.quiz.false")]
	for i in range(2):
		tf_buttons[i].text = tf_texts[i]
		tf_buttons[i].set_meta("base_text", tf_texts[i])
	for i in range(tf_buttons.size()):
		var btn: Button = tf_buttons[i]
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		_clear_choice_feedback(btn)
		if not btn.mouse_entered.is_connected(_on_tf_button_hover.bind(i)):
			btn.mouse_entered.connect(_on_tf_button_hover.bind(i))
	_refresh_tf_selection()


func _is_choice_prev(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_up") or _act(event, &"move_up") or _act(event, &"move_left")


func _is_choice_next(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_down") or _act(event, &"move_down") or _act(event, &"move_right")


func _is_choice_accept(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or _act(event, &"menu_confirm")


## Akcja z InputMap (klawisze zmienialne w Sterowaniu); bez akcji w projekcie (np. inny moduł) — false.
func _act(event: InputEvent, action: StringName) -> bool:
	return InputMap.has_action(action) and event.is_action_pressed(action)


## Klawisz odpowiedzi 1–4 (akcje answer_1..answer_4) -> 0..3; inaczej -1.
func _answer_index(event: InputEvent) -> int:
	for i in 4:
		if _act(event, StringName("answer_%d" % (i + 1))):
			return i
	return -1



func _mc_columns() -> int:
	var grid := mc_box as GridContainer
	return maxi(grid.columns, 1) if grid else 1


func _move_mc_selection(delta: int) -> void:
	var visible_indices: Array[int] = []
	for i in range(mc_buttons.size()):
		if mc_buttons[i].visible and not mc_buttons[i].disabled:
			visible_indices.append(i)
	if visible_indices.is_empty():
		return
	var current_pos: int = maxi(visible_indices.find(_mc_selected_idx), 0)
	current_pos = (current_pos + delta + visible_indices.size()) % visible_indices.size()
	_mc_selected_idx = visible_indices[current_pos]
	_refresh_mc_selection()


func _move_tf_selection(delta: int) -> void:
	_tf_selected_idx = (_tf_selected_idx + delta + tf_buttons.size()) % tf_buttons.size()
	_refresh_tf_selection()


func _refresh_mc_selection() -> void:
	for i in range(mc_buttons.size()):
		var btn: Button = mc_buttons[i]
		var base_text: String = str(btn.get_meta("base_text", btn.text)).trim_prefix("► ").trim_prefix("   ")
		if selection_styler.is_valid():
			btn.text = base_text
			if btn.visible:
				selection_styler.call(btn, i == _mc_selected_idx)
			continue
		btn.text = ("► " if i == _mc_selected_idx and btn.visible else "   ") + base_text
		if btn.visible:
			btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45) if i == _mc_selected_idx else TEXT_PRIMARY)


func _refresh_tf_selection() -> void:
	for i in range(tf_buttons.size()):
		var btn: Button = tf_buttons[i]
		var base_text: String = str(btn.get_meta("base_text", btn.text)).trim_prefix("► ").trim_prefix("   ")
		if selection_styler.is_valid():
			btn.text = base_text
			selection_styler.call(btn, i == _tf_selected_idx)
			continue
		btn.text = ("► " if i == _tf_selected_idx else "   ") + base_text
		btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45) if i == _tf_selected_idx else TEXT_PRIMARY)


func _on_mc_button_hover(index: int) -> void:
	if not _answering:  # po odpowiedzi zostaje podświetlenie dobrej / złej odpowiedzi
		return
	if index < 0 or index >= mc_buttons.size():
		return
	if not mc_buttons[index].visible or mc_buttons[index].disabled:
		return
	_mc_selected_idx = index
	_refresh_mc_selection()


func _on_tf_button_hover(index: int) -> void:
	if not _answering:  # po odpowiedzi zostaje podświetlenie dobrej / złej odpowiedzi
		return
	if index < 0 or index >= tf_buttons.size():
		return
	_tf_selected_idx = index
	_refresh_tf_selection()
	for btn in tf_buttons:
		btn.disabled = false
		btn.remove_theme_color_override("font_color")


func _build_fill_text(question: Dictionary) -> void:
	fill_text_box.visible = true
	var pattern := str(question.get("prefilled_pattern", ""))
	pattern_label.text = _i18n_tf("host.quiz.pattern_hint", {"pattern": pattern})
	pattern_label.visible = pattern != ""
	fill_input.text = ""
	fill_input.grab_focus()


func _build_fill_tiles(question: Dictionary) -> void:
	fill_tiles_box.visible = true
	for child in gap_row.get_children():
		child.queue_free()
	for child in tile_row.get_children():
		child.queue_free()
	_tile_slots.clear()
	_tile_buttons.clear()
	_tile_texts.clear()
	_gap_buttons.clear()
	_sel_gap = -1
	_sel_tile = -1
	var text_with_gaps := str(question.get("text_with_gaps", ""))
	var gaps: Array = question.get("gaps", [])
	var tiles: Array = question.get("tiles", [])
	_tile_slots.resize(gaps.size())
	_tile_slots.fill("")
	var parts := text_with_gaps.split("___")
	# Tekst między lukami po jednym słowie na etykietę — wiersz luk zawija się jak zwykły tekst (cały fragment
	# w jednej etykiecie bywał szerszy niż ekran i wypychał okno). Odstęp w wierszu = szerokość spacji.
	var font := gap_row.get_theme_font("font", "Label")
	if font:
		gap_row.add_theme_constant_override("h_separation", ceili(font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, _ts(18)).x))
	for i in range(parts.size()):
		for word in parts[i].split(" ", false):
			var label := Label.new()
			label.text = word
			label.autowrap_mode = TextServer.AUTOWRAP_OFF
			label.add_theme_font_size_override("font_size", _ts(18))
			label.add_theme_color_override("font_color", TEXT_PRIMARY)
			gap_row.add_child(label)
		if i < gaps.size():
			var gap_button := Button.new()
			gap_button.text = "[ ___ ]"
			gap_button.focus_mode = Control.FOCUS_NONE
			gap_button.custom_minimum_size = Vector2(120, 36)
			gap_button.add_theme_font_size_override("font_size", _ts(16))
			var gap_index := _gap_buttons.size()
			gap_button.pressed.connect(func(): _on_gap_clicked(gap_index))
			gap_row.add_child(gap_button)
			_gap_buttons.append(gap_button)
	for tile in tiles:
		var tile_button := Button.new()
		tile_button.text = str(tile)
		tile_button.focus_mode = Control.FOCUS_NONE
		tile_button.custom_minimum_size = Vector2(90, 36)
		tile_button.add_theme_font_size_override("font_size", _ts(16))
		var tile_index := _tile_buttons.size()
		tile_button.pressed.connect(func(): _on_tile_clicked(tile_index))
		tile_row.add_child(tile_button)
		_tile_buttons.append(tile_button)
		_tile_texts.append(str(tile))
	_tile_row = 1
	_gap_cursor = 0
	_tile_cursor = 0
	_refresh_fill_tiles()


func _build_matching(question: Dictionary) -> void:
	matching_box.visible = true
	for child in match_left.get_children():
		child.queue_free()
	for child in match_right.get_children():
		child.queue_free()
	_match_sel_side = -1
	_match_sel_idx = -1
	_match_pairs.clear()
	_match_left_buttons.clear()
	_match_right_buttons.clear()
	var left_items: Array = question.get("left_items", [])
	var right_items: Array = question.get("right_items", [])
	for i in range(left_items.size()):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var index := i
		button.pressed.connect(func(): _on_match_card(0, index))
		match_left.add_child(button)
		_match_left_buttons.append(button)
	for i in range(right_items.size()):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var index := i
		button.pressed.connect(func(): _on_match_card(1, index))
		match_right.add_child(button)
		_match_right_buttons.append(button)
	_match_cursor = Vector2i.ZERO
	_refresh_match_cursor()


func _show_correct_answer() -> void:
	var qm := _get_quiz_manager()
	var text := ""
	if qm and qm.has_method("get_correct_answer_text"):
		text = qm.get_correct_answer_text(_current_question)  # już z przedrostkiem („Poprawne: …”, „Poprawna kolejność: …”)
	else:
		var answer := str(_current_question.get("answer", ""))
		if answer != "":
			text = _i18n_tf("host.quiz.correct_answer_revealed", {"answer": answer})
	if text == "":
		return
	correct_answer_label.text = text
	correct_answer_label.visible = true


## Tekst wyjaśnienia z wyniku odpowiedzi (QuizService / QuizManager), a bez niego — z samego pytania.
func _explanation_text(result: Dictionary) -> String:
	var text := str(result.get("explanation", "")).strip_edges()
	if text == "":
		text = str(_current_question.get("explanation", "")).strip_edges()
	return text


## Tryb "always" / "wrong" / "never" dla danej odpowiedzi.
static func _mode_applies(mode: String, correct: bool) -> bool:
	if mode == EXPLAIN_ALWAYS:
		return true
	if mode == EXPLAIN_WRONG:
		return not correct
	return false


## Pod poprawną odpowiedzią: wyjaśnienie (explanation_mode) i podpowiedź „Enter / klik — dalej”, gdy panel czeka na
## gracza (wait_mode) — wtedy kontroler czeka na sygnał continued.
func _show_explanation_and_wait(result: Dictionary) -> void:
	if explanation_label == null:
		return
	var correct := bool(result.get("correct", false))
	var lines: Array[String] = []
	var text := _explanation_text(result)
	if text != "" and _mode_applies(explanation_mode, correct):
		_shown_explanation = text
		lines.append(_i18n_tf("host.quiz.explanation", {"text": text}))
	if _mode_applies(wait_mode, correct):
		_awaiting_continue = true
		_continue_ready_msec = Time.get_ticks_msec() + CONTINUE_MIN_MSEC
		lines.append(_i18n_t("host.quiz.explanation_continue"))
	if lines.is_empty():
		return
	explanation_label.text = "\n".join(lines)
	explanation_label.visible = true


func _hide_explanation() -> void:
	_awaiting_continue = false
	_shown_explanation = ""
	if explanation_label:
		explanation_label.visible = false


## Czy panel czeka, aż gracz przejdzie dalej (wtedy kontroler czeka na sygnał continued zamiast stałego czasu).
func is_awaiting_continue() -> bool:
	return _awaiting_continue


## Pauza po odpowiedzi bez czekania na gracza: base_delay, a z widocznym wyjaśnieniem — dłużej, wg długości tekstu.
func feedback_delay(base_delay: float) -> float:
	if _shown_explanation == "":
		return base_delay
	var delay := base_delay + EXPLANATION_SEC_PER_CHAR * _shown_explanation.length()
	return minf(delay, maxf(EXPLANATION_MAX_DELAY, base_delay))


## Po odpowiedzi: czeka na Enter / klik (wait_mode) albo feedback_delay(base_delay). Wywołanie: await panel.wait_after_feedback(tree, 1.2).
func wait_after_feedback(tree: SceneTree, base_delay: float) -> void:
	if _awaiting_continue:
		await continued
	else:
		await tree.create_timer(feedback_delay(base_delay)).timeout


## Enter / Z / spacja albo lewy klik przechodzi dalej (po CONTINUE_MIN_MSEC); inne klawisze w tym czasie są
## zjadane, żeby nie trafiły do gry.
func _handle_continue_input(event: InputEvent) -> bool:
	var is_click: bool = event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	var is_key: bool = event is InputEventKey and event.pressed and not event.is_echo()
	if not (is_click or is_key):
		return false
	if not (is_click or _is_choice_accept(event)):
		return true
	if Time.get_ticks_msec() < _continue_ready_msec:
		return true
	_awaiting_continue = false
	continued.emit()
	return true


func _apply_choice_feedback(button: Button, is_correct: bool) -> void:
	if button == null:
		return
	var fill_color: Color = FEEDBACK_CORRECT_FILL if is_correct else FEEDBACK_WRONG_FILL
	var border_color: Color = FEEDBACK_CORRECT_BORDER if is_correct else FEEDBACK_WRONG_BORDER
	var font_color: Color = Color.WHITE if is_correct else Color(1.0, 0.92, 0.92)
	button.add_theme_color_override("font_color", font_color)
	for state_name in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state_name, _make_feedback_stylebox(fill_color, border_color))


func _clear_choice_feedback(button: Button) -> void:
	if button == null:
		return
	button.remove_theme_color_override("font_color")
	for state_name in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.remove_theme_stylebox_override(state_name)


func _make_feedback_stylebox(fill_color: Color, border_color: Color) -> StyleBoxFlat:
	var style_box := StyleBoxFlat.new()
	style_box.bg_color = fill_color
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.border_color = border_color
	style_box.corner_radius_top_left = 3
	style_box.corner_radius_top_right = 3
	style_box.corner_radius_bottom_left = 3
	style_box.corner_radius_bottom_right = 3
	return style_box


func _measure_label_width(label: Label) -> float:
	if label == null or not label.visible:
		return 0.0
	var font := label.get_theme_font("font")
	if font == null:
		return label.get_combined_minimum_size().x
	var font_size := label.get_theme_font_size("font_size")
	return font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func _measure_button_width(button: Button) -> float:
	if button == null or not button.visible:
		return 0.0
	var font := button.get_theme_font("font")
	var base_width := button.custom_minimum_size.x
	if font == null:
		return maxf(base_width, button.get_combined_minimum_size().x)
	var font_size := button.get_theme_font_size("font_size")
	var text_width := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	# Zapas na marginesy stylu przycisku (np. linia zaznaczenia), co najmniej 28 px.
	var style := button.get_theme_stylebox("normal")
	var pad := maxf(28.0, style.get_minimum_size().x + 8.0) if style else 28.0
	return maxf(base_width, text_width + pad)


func _measure_flow_container_width(container: HFlowContainer) -> float:
	if container == null or not container.visible:
		return 0.0
	var width := 0.0
	var separation := float(container.get_theme_constant("h_separation"))
	for child in container.get_children():
		if child is Control and (child as Control).visible:
			width += (child as Control).get_combined_minimum_size().x
			width += separation
	if width > 0.0:
		width -= separation
	return width


## Szerokość lewej kolumny par: najdłuższa lewa pozycja w wersji z zaznaczeniem („[A] ▶ tekst”), najwyżej
## MATCH_LEFT_MAX_SHARE ekranu (dłuższa się zawija).
func _match_left_width() -> float:
	var left_items: Array = _current_question.get("left_items", [])
	var w := 0.0
	for i in range(mini(left_items.size(), _match_left_buttons.size())):
		var btn: Button = _match_left_buttons[i]
		var font := btn.get_theme_font("font")
		if font == null:
			continue
		var text := "%s ▶ %s" % [MATCH_TAGS[i % MATCH_TAGS.size()], str(left_items[i])]
		w = maxf(w, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, btn.get_theme_font_size("font_size")).x + 28.0)
	# Szerokość ekranu w jednostkach warstwy UI (warstwa może być skalowana skalą UI).
	var vp := quiz_panel.get_viewport_rect().size.x / quiz_panel.get_canvas_transform().get_scale().x if quiz_panel and quiz_panel.is_inside_tree() else 1920.0
	return minf(w, vp * MATCH_LEFT_MAX_SHARE)


func _measure_matching_width() -> float:
	if match_left == null or match_right == null:
		return 0.0
	var left_width := _match_left_width()
	var right_width := 0.0
	for child in match_right.get_children():
		if child is Button and (child as Button).visible:
			right_width = maxf(right_width, _measure_button_width(child as Button))
	return left_width + right_width + 24.0


func _measure_result_width() -> float:
	var width := 0.0
	width = maxf(width, _measure_label_width(result_label))
	width = maxf(width, _measure_label_width(correct_answer_label))
	return width


## Klik / Enter na luce: wybrane słowo -> wstawia je; inaczej wybiera lukę (potem tylko słowa), ponownie — anuluje.
func _on_gap_clicked(gap: int) -> void:
	if not _answering or gap < 0 or gap >= _tile_slots.size():
		return
	_gap_cursor = gap
	if _sel_tile >= 0:
		_put_tile(gap, _sel_tile)
		return
	if _sel_gap == gap:
		_sel_gap = -1
	else:
		_sel_gap = gap
		_tile_row = 1
		_tile_cursor = _next_free_tile(-1, 1, false)
	_refresh_fill_tiles()


## Klik / Enter / cyfra na kafelku: wybrana luka -> wstawia słowo; inaczej wybiera słowo (potem tylko luki).
func _on_tile_clicked(tile: int) -> void:
	if not _answering or tile < 0 or tile >= _tile_buttons.size() or _tile_buttons[tile].disabled:
		return
	_tile_cursor = tile
	if _sel_gap >= 0:
		_put_tile(_sel_gap, tile)
		return
	if _sel_tile == tile:
		_sel_tile = -1
	else:
		_sel_tile = tile
		_tile_row = 0
		var empty := _tile_slots.find("")
		_gap_cursor = empty if empty >= 0 else clampi(_gap_cursor, 0, maxi(_tile_slots.size() - 1, 0))
	_refresh_fill_tiles()


## Słowo `tile` do luki `gap` (słowo, które tam było, wraca do kafelków). Kursor: następny wolny kafelek, a gdy
## wszystkie luki pełne — „Potwierdź”.
func _put_tile(gap: int, tile: int) -> void:
	_release_gap_tile(gap)
	_tile_slots[gap] = _tile_texts[tile]
	_tile_buttons[tile].disabled = true
	_sel_gap = -1
	_sel_tile = -1
	_tile_row = 1
	_tile_cursor = _tile_buttons.size() if not _tile_slots.has("") else _next_free_tile(tile, 1, false)
	_refresh_fill_tiles()


func _clear_gap(gap: int) -> void:
	if gap < 0 or gap >= _tile_slots.size() or _tile_slots[gap] == "":
		return
	_release_gap_tile(gap)
	_tile_slots[gap] = ""
	_refresh_fill_tiles()


## Kafelek ze słowem z luki znów do wzięcia.
func _release_gap_tile(gap: int) -> void:
	if _tile_slots[gap] == "":
		return
	for i in _tile_buttons.size():
		if _tile_texts[i] == _tile_slots[gap] and _tile_buttons[i].disabled:
			_tile_buttons[i].disabled = false
			return


func _cancel_fill_selection() -> void:
	if _sel_gap >= 0:
		_tile_row = 0
		_gap_cursor = _sel_gap
	elif _sel_tile >= 0:
		_tile_row = 1
		_tile_cursor = _sel_tile
	_sel_gap = -1
	_sel_tile = -1
	_refresh_fill_tiles()


## Lewo / prawo w bieżącym wierszu: luki z zawinięciem; kafelki z pominięciem użytych, „Potwierdź” na końcu (nie,
## gdy wybrana jest luka — wtedy tylko słowa).
func _move_fill_cursor(step: int) -> void:
	if _tile_row == 0:
		if not _tile_slots.is_empty():
			_gap_cursor = posmod(_gap_cursor + step, _tile_slots.size())
	else:
		_tile_cursor = _next_free_tile(_tile_cursor, step, _sel_gap < 0)
	_refresh_fill_tiles()


## Następny od `from` (o step, z zawinięciem) wolny kafelek; with_confirm — także „Potwierdź” (indeks n).
func _next_free_tile(from: int, step: int, with_confirm: bool) -> int:
	var n := _tile_buttons.size() + 1
	var i := from
	for _k in n:
		i = posmod(i + step, n)
		if i == _tile_buttons.size():
			if with_confirm:
				return i
		elif not _tile_buttons[i].disabled:
			return i
	return _tile_buttons.size()


## Wygląd luk i kafelków: wybrana luka / słowo (▶, żółty tekst), kursor klawiatury (ramka na luce, zaznaczenie kafelka).
func _refresh_fill_tiles() -> void:
	for g in _gap_buttons.size():
		var btn := _gap_buttons[g]
		var word := _tile_slots[g] if g < _tile_slots.size() else ""
		var selected := g == _sel_gap
		btn.text = ("▶ " if selected else "") + (word if word != "" else "[ ___ ]")
		_style_slot(btn, word != "", selected, _tile_row == 0 and g == _gap_cursor)
	var targets: Array[Button] = _tile_buttons.duplicate()
	targets.append(tiles_confirm)
	for i in targets.size():
		var btn := targets[i]
		var on := _tile_row == 1 and i == _tile_cursor
		var selected := i == _sel_tile
		if i < _tile_texts.size():
			btn.text = ("▶ " if selected else "") + _tile_texts[i]
		if selection_styler.is_valid():
			selection_styler.call(btn, on)
			if selected:
				btn.add_theme_color_override("font_color", CURSOR_FRAME)
			elif not on:
				btn.remove_theme_color_override("font_color")
		else:
			btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45) if on or selected else TEXT_PRIMARY)


## Luka: pusta / z wyrazem, wybrana (biała ramka, żółty tekst), pod kursorem klawiatury (żółta ramka).
func _style_slot(btn: Button, filled: bool, selected: bool, cursor: bool) -> void:
	btn.add_theme_color_override("font_color", CURSOR_FRAME if selected else (TEXT_PRIMARY if filled else TEXT_SECONDARY))
	for state in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.1, 0.12, 0.18, 0.95) if filled else Color(0.04, 0.05, 0.08, 0.9)
		box.border_color = CURSOR_FRAME if cursor else (Color.WHITE if selected else Color(0.3, 0.34, 0.45, 0.9))
		box.set_border_width_all(3 if cursor or selected else 1)
		if state == "hover":
			box.bg_color = box.bg_color.lightened(0.08)
		box.set_corner_radius_all(6)
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 4
		box.content_margin_bottom = 4
		btn.add_theme_stylebox_override(state, box)


## Klik / Enter na karcie pary: bez wyboru — wybiera ją (kursor przechodzi na przeciwną kolumnę); ta sama strona —
## zmienia wybór (ta sama karta — anuluje); przeciwna strona — łączy parę (istniejąca ta sama para — rozłącza).
func _on_match_card(side: int, index: int) -> void:
	if not _answering:
		return
	var buttons := _match_left_buttons if side == 0 else _match_right_buttons
	if index < 0 or index >= buttons.size():
		return
	if _match_sel_side < 0 or _match_sel_side == side:
		if _match_sel_side == side and _match_sel_idx == index:
			_match_sel_side = -1
			_match_sel_idx = -1
			_match_cursor = Vector2i(side, index)
		else:
			_match_sel_side = side
			_match_sel_idx = index
			_match_cursor = Vector2i(1 - side, _partner_row(side, index))
		_refresh_match_cursor()
		return
	var left := index if side == 0 else _match_sel_idx
	var right := index if side == 1 else _match_sel_idx
	var from_side := _match_sel_side
	var from_idx := _match_sel_idx
	if _match_pairs.has(left) and int(_match_pairs[left]) == right:
		_match_pairs.erase(left)
	else:
		_unpair(1, right)
		_match_pairs[left] = right
	_match_sel_side = -1
	_match_sel_idx = -1
	_match_cursor = _next_unpaired(from_side, from_idx)
	_refresh_match_cursor()


## Rozłącza parę z kartą (strona, indeks), jeśli jest połączona.
func _unpair(side: int, index: int) -> void:
	if side == 0:
		_match_pairs.erase(index)
		return
	for k in _match_pairs.keys():
		if int(_match_pairs[k]) == index:
			_match_pairs.erase(k)


## Wiersz kursora po wyborze karty: jej obecna para po drugiej stronie, inaczej pierwsza wolna karta tam (od wiersza
## wybranej), inaczej ten sam wiersz.
func _partner_row(side: int, index: int) -> int:
	var other := _match_right_buttons if side == 0 else _match_left_buttons
	if other.is_empty():
		return 0
	if side == 0 and _match_pairs.has(index):
		return int(_match_pairs[index])
	if side == 1:
		for k in _match_pairs.keys():
			if int(_match_pairs[k]) == index:
				return int(k)
	for k in other.size():
		var j := (index + k) % other.size()
		if not _is_paired(1 - side, j):
			return j
	return mini(index, other.size() - 1)


func _is_paired(side: int, index: int) -> bool:
	if side == 0:
		return _match_pairs.has(index)
	for k in _match_pairs.keys():
		if int(_match_pairs[k]) == index:
			return true
	return false


## Kursor po parze: następna (w dół, z zawinięciem) niepołączona karta po stronie, od której zaczęto; wszystkie lewe
## połączone — „Potwierdź”.
func _next_unpaired(side: int, from: int) -> Vector2i:
	if _match_pairs.size() >= _match_left_buttons.size():
		return Vector2i(2, 0)
	var buttons := _match_left_buttons if side == 0 else _match_right_buttons
	for k in buttons.size():
		var i := (from + 1 + k) % buttons.size()
		if not _is_paired(side, i):
			return Vector2i(side, i)
	return Vector2i(2, 0)


## Góra / dół: wiersz (pod ostatnim „Potwierdź”; gdy wybrana jest karta — z zawinięciem w kolumnie); lewo / prawo:
## kolumna.
func _move_match_cursor(d: Vector2i) -> void:
	var c := _match_cursor
	var locked := _match_sel_side >= 0
	if c.x == 2:
		if d.y < 0 or d.x != 0:
			c = Vector2i(0 if d.x <= 0 else 1, maxi(_match_left_buttons.size() - 1, 0))
	else:
		c.x = clampi(c.x + d.x, 0, 1)
		var rows := (_match_left_buttons if c.x == 0 else _match_right_buttons).size()
		c.y += d.y
		if c.y >= rows:
			c = Vector2i(c.x, 0) if locked else Vector2i(2, 0)
		elif c.y < 0:
			c.y = rows - 1 if locked else 0
		if c.x < 2:
			c.y = clampi(c.y, 0, maxi(rows - 1, 0))
	_match_cursor = c
	_refresh_match_cursor()


## Wygląd par z kursorem klawiatury: karta w żółtej ramce albo zaznaczone „Potwierdź”.
func _refresh_match_cursor() -> void:
	_refresh_matching_display()
	if selection_styler.is_valid():
		selection_styler.call(match_confirm, _match_cursor.x == 2)
	else:
		match_confirm.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45) if _match_cursor.x == 2 else TEXT_PRIMARY)


func _refresh_matching_display() -> void:
	var left_items: Array = _current_question.get("left_items", [])
	var right_items: Array = _current_question.get("right_items", [])

	for i in range(_match_left_buttons.size()):
		var btn: Button = _match_left_buttons[i]
		var tag: String = MATCH_TAGS[i % MATCH_TAGS.size()]
		var raw_left: String = str(left_items[i]) if i < left_items.size() else ""
		var pair_color: Color = MATCH_COLORS[i % MATCH_COLORS.size()]
		var is_matched: bool = _match_pairs.has(i)
		var is_selected: bool = _match_sel_side == 0 and i == _match_sel_idx

		# Para widoczna po tej samej literze i kolorze po obu stronach — bez dopisywania prawej pozycji do lewej.
		btn.text = ("%s ▶ %s" if is_selected else "%s  %s") % [tag, raw_left]
		_apply_match_card_style(btn, pair_color, is_matched, is_selected)

	var reverse_map: Dictionary = {}
	for left_idx in _match_pairs.keys():
		reverse_map[int(_match_pairs[left_idx])] = int(left_idx)

	for j in range(_match_right_buttons.size()):
		var btn: Button = _match_right_buttons[j]
		var raw_right: String = str(right_items[j]) if j < right_items.size() else ""

		if reverse_map.has(j):
			var left_idx: int = int(reverse_map[j])
			var tag: String = MATCH_TAGS[left_idx % MATCH_TAGS.size()]
			var pair_color: Color = MATCH_COLORS[left_idx % MATCH_COLORS.size()]
			btn.text = ("◀ %s  %s" if j == _right_selected() else "%s  %s") % [tag, raw_right]
			_apply_match_card_style(btn, pair_color, true, j == _right_selected())
		else:
			btn.text = ("◀ [ — ]  %s" if j == _right_selected() else "[ — ]  %s") % [raw_right]
			_apply_match_card_style(btn, Color(0.4, 0.45, 0.55), false, j == _right_selected())

	# Lewa kolumna na szerokość najdłuższej pozycji (bez rozciągania), prawa bierze resztę — GridContainer dzieli
	# rozciągane kolumny po równo, a prawe pozycje są zwykle dużo dłuższe.
	var left_w := _match_left_width()
	match_left.size_flags_horizontal = Control.SIZE_FILL
	match_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for btn in _match_left_buttons:
		btn.custom_minimum_size.x = left_w
	if _match_cursor.x < 2:
		var col := _match_left_buttons if _match_cursor.x == 0 else _match_right_buttons
		if _match_cursor.y < col.size():
			_frame_cursor(col[_match_cursor.y])


func _right_selected() -> int:
	return _match_sel_idx if _match_sel_side == 1 else -1


## Żółta ramka kursora klawiatury na karcie pary (na jej świeżo nadanym tle — _apply_match_card_style).
func _frame_cursor(btn: Button) -> void:
	for state in ["normal", "hover"]:
		var cur := btn.get_theme_stylebox(state)
		if cur is StyleBoxFlat:
			var box := (cur as StyleBoxFlat).duplicate() as StyleBoxFlat
			box.border_color = CURSOR_FRAME
			box.set_border_width_all(3)
			btn.add_theme_stylebox_override(state, box)


func _apply_match_card_style(btn: Button, color: Color, is_matched: bool, is_selected: bool) -> void:
	var font_color: Color
	var bg_color: Color
	var border_color: Color
	var border_width := 2

	if is_selected:
		font_color = Color(1.0, 0.96, 0.6)
		bg_color = Color(color.r * 0.25, color.g * 0.25, color.b * 0.25, 0.95)
		border_color = Color.WHITE
	elif is_matched:
		font_color = color.lightened(0.25)
		bg_color = Color(color.r * 0.14, color.g * 0.14, color.b * 0.14, 0.95)
		border_color = color
	else:
		font_color = TEXT_PRIMARY
		bg_color = Color(0.04, 0.05, 0.08, 0.9)
		border_color = Color(0.2, 0.24, 0.32, 0.9)
		border_width = 1

	btn.add_theme_color_override("font_color", font_color)
	btn.add_theme_font_size_override("font_size", _ts(16))
	btn.custom_minimum_size = Vector2(0, 42)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = bg_color if state != "hover" else bg_color.lightened(0.08)
		box.border_color = border_color if state != "hover" else border_color.lightened(0.2)
		box.set_border_width_all(border_width)
		box.set_corner_radius_all(6)
		box.content_margin_left = 16
		box.content_margin_right = 16
		box.content_margin_top = 8
		box.content_margin_bottom = 8
		btn.add_theme_stylebox_override(state, box)
