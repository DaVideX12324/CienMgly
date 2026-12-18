extends CanvasLayer

const QuizRpgPaths = preload("../quiz_rpg_paths.gd")

const ITEM_TAB_CATEGORIES: Array[String] = ["item", "hand", "part", "key"]
## Kolumny list umiejętności / przedmiotów (siatka ListVBox w scenach paneli).
const LIST_COLUMNS := 2
const ITEM_ICON_SIZE := 32
## Grupa, po której walka znajduje menu pauzy bez przeszukiwania drzewa (sprawdzane co klatkę i przy każdym zdarzeniu).
const GROUP := &"quiz_pause_menu"

## Koszty w listach umiejętności (jak w walce: combat_list_row.tscn).
@export var sp_cost_color := Color(0.45, 0.75, 1.0)
@export var tp_cost_color := Color(0.55, 0.95, 0.45)
## Miniaturka postaci: zbliżenie na głowę (true) albo cała sylwetka z pierwszej klatki idle (QuizRpgPartyPortrait).
@export var portrait_head_only := true
## Opcje -> Motyw: „Menu pauzy tylko na szerokość treści” — część ekranu zajmowana przez okna menu (reszta to puste tło).
@export_range(0.4, 1.0, 0.01) var compact_width := 0.64
@export_range(0.4, 1.0, 0.01) var compact_height := 0.78
const STATUS_EQUIP_SLOTS: Array[String] = ["weapon", "shield", "head", "body", "accessory"]
static var HOST_OPTIONS_MENU_SCENE: String = QuizRpgPaths.host("res://scenes/ui/options_menu.tscn")

@onready var pause_root: Control = $PauseRoot
@onready var left_panel: PanelContainer = $PauseRoot/MainRow/LeftPanel
@onready var right_panel: PanelContainer = $PauseRoot/MainRow/RightPanel
@onready var menu_list_vbox: VBoxContainer = $PauseRoot/MainRow/LeftPanel/Margin/LeftVBox/MenuListVBox
@onready var toast_label: Label = $PauseRoot/MainRow/LeftPanel/Margin/LeftVBox/ToastLabel
@onready var score_label: Label = $PauseRoot/MainRow/LeftPanel/Margin/LeftVBox/ScoreLabel
@onready var context_title_label: Label = $PauseRoot/MainRow/RightPanel/Margin/RightVBox/ContextTitleLabel
var party_panel: VBoxContainer
var party_hint_label: Label
var party_list_vbox: VBoxContainer
var items_panel: VBoxContainer
var items_tabs_row: HBoxContainer
var items_list_vbox: Container
var items_footer_label: Label
var skills_panel: VBoxContainer
var skills_actor_header: HBoxContainer
var skills_list_vbox: Container
var skills_footer_label: Label
var skills_slots_label: Label
var equipment_panel: VBoxContainer
var equipment_actor_header: HBoxContainer
var equipment_stats_label: Label
var equip_actions_row: HBoxContainer
var equip_slots_vbox: VBoxContainer
var equip_items_vbox: VBoxContainer
var equipment_footer_label: Label
var status_panel: VBoxContainer
var status_actor_header: HBoxContainer
var status_info_label: Label
var status_bars_vbox: VBoxContainer
var status_stats_vbox: Container
var status_equip_vbox: VBoxContainer
var confirm_panel: VBoxContainer
var confirm_label: Label
var confirm_options_vbox: VBoxContainer
var save_panel: VBoxContainer
var save_hint_label: Label
var save_slots_vbox: VBoxContainer
var save_footer_label: Label
var quest_panel: VBoxContainer
var quest_hint_label: Label
var quest_list_vbox: VBoxContainer
var quest_empty_label: Label
var quest_row_template: Control

var _gm: Node = null
var _ps: Node = null
var _paused: bool = false
var _mode: String = "left_menu"
var _left_menu_index: int = 0
var _party_index: int = 0
var _tab_index: int = 0
var _items_index: int = 0
var _skills_index: int = 0
var _equip_action_index: int = 0
var _equip_slot_index: int = 0
var _equip_item_index: int = 0
var _confirm_index: int = 0
var _selected_member_index: int = 0
var _selected_slot_name: String = ""
var _pending_item_id: String = ""
var _pending_skill_id: String = ""
var _menu_rows: Array[Control] = []
var _party_rows: Array[Control] = []
var _item_tab_rows: Array[Control] = []
var _item_rows: Array[Control] = []
var _skill_rows: Array[Control] = []
var _equip_action_rows: Array[Control] = []
var _equip_slot_rows: Array[Control] = []
var _equip_item_rows: Array[Control] = []
var _status_bar_rows: Array[Control] = []
var _status_stat_rows: Array[Control] = []
var _status_equip_rows: Array[Control] = []
var _confirm_rows: Array[Control] = []
var _save_slot_rows: Array[Control] = []
var _current_item_entries: Array[Dictionary] = []
var _current_skill_entries: Array[Dictionary] = []
var _current_equip_entries: Array[Dictionary] = []
var _save_slot_entries: Array[Dictionary] = []
var _toast_reset_text: String = ""
var _party_rows_selectable: bool = false
var _save_slot_index: int = 0
## Usuwanie slotu przytrzymaniem klawisza akcji (interact, E) albo Delete / Backspace przez DELETE_HOLD_SEC s.
const DELETE_HOLD_SEC := 5.0
var _delete_hold := 0.0
## Po usunięciu klawisz trzeba puścić, zanim odliczanie ruszy znowu.
var _delete_hold_done := false
var _formation_pick: int = -1   # szyk: pierwsza wybrana postać (-1 = jeszcze nie wybrano)
var _state_before_pause: int = -1
var _opened_direct_exit: bool = false
var _options_menu: CanvasLayer = null
## Menu otwarte z walki: widoczne tylko wiersze COMBAT_MENU_ROWS (open_combat_menu).
const COMBAT_MENU_ROWS: Array[String] = ["MenuRow5", "MenuRow6"]
var _combat_limited := false


func is_paused() -> bool:
	return _paused


func open_pause_menu() -> void:
	if not _paused:
		_toggle_pause()


## Menu pauzy od razu na zakładce zapisu (karczma NPC: „Zapisać grę?”).
func open_save_menu() -> void:
	if not _paused:
		_toggle_pause()
	_mode = "save_slots"
	_save_slot_index = 0
	_show_save_panel()


## Menu z walki (przycisk „Wyjście” pod „Ucieknij”): tylko Opcje i Zakończ grę — przedmioty / umiejętności /
## ekwipunek leczyłyby i zmieniały drużynę poza turą. Pełne menu wraca przy zamknięciu.
func open_combat_menu() -> void:
	_combat_limited = true
	_menu_rows.clear()
	for row: Control in _collect_rows(menu_list_vbox):
		row.visible = String(row.name) in COMBAT_MENU_ROWS
		if row.visible:
			_menu_rows.append(row)
	if not _paused:
		_toggle_pause()


func _end_combat_limited() -> void:
	if not _combat_limited:
		return
	_combat_limited = false
	_menu_rows = _collect_rows(menu_list_vbox)
	for row: Control in _menu_rows:
		row.visible = true


func open_confirm_exit() -> void:
	if not _paused:
		_toggle_pause()
	_opened_direct_exit = true
	_mode = "confirm_exit"
	_confirm_index = 0
	_show_confirm_panel()


func close_pause_menu() -> void:
	if _paused:
		_toggle_pause()


func _is_in_combat() -> bool:
	if _state_before_pause != -1 and _gm != null:
		if _state_before_pause in [_gm.GameState.QUIZ_COMBAT, _gm.GameState.QUIZ_PUZZLE]:
			return true
	if _gm != null and _gm.has_method("is_in_quiz") and bool(_gm.is_in_quiz()):
		return true
	var current_scn: Node = get_tree().current_scene if get_tree() else null
	if current_scn != null:
		for child: Node in current_scn.get_children():
			if child is CanvasLayer and str(child.name).begins_with("QuizCombatUI"):
				return true
	return false


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	UiLayerScale.attach(self)  # skala UI z opcji na całą warstwę (brakowało — menu pauzy się nie skalowało)
	var core_mgr: Node = get_node_or_null("/root/CoreManager")
	if core_mgr and core_mgr.has_method("get_singleton"):
		_gm = core_mgr.call("get_singleton", "GameManager")
		_ps = core_mgr.call("get_singleton", "PlayerStats")
	else:
		_gm = get_node_or_null("/root/GameManager")
		_ps = get_node_or_null("/root/PlayerStats")
	_cache_panel_nodes()
	pause_root.visible = false
	_cache_scene_rows()
	_bind_mouse_interactions()
	_apply_scaling()
	_apply_compact_layout()
	get_viewport().size_changed.connect(_apply_compact_layout)
	var settings := get_node_or_null("/root/SettingsService")
	if settings and settings.has_signal("module_setting_changed"):
		settings.module_setting_changed.connect(func(module_id: String, key: String, _v: Variant) -> void:
			if module_id == QuizTheme.MODULE_ID and key == QuizTheme.SETTING_PAUSE_COMPACT:
				_apply_compact_layout())
	_resolve_options_menu()
	_show_default_party_panel()
	if _ps:
		if _ps.has_signal("inventory_changed"):
			_ps.inventory_changed.connect(_on_player_data_changed)
		if _ps.has_signal("party_changed"):
			_ps.party_changed.connect(_on_player_data_changed)
		if _ps.has_signal("hp_changed"):
			_ps.hp_changed.connect(_on_player_hp_changed)
		if _ps.has_signal("points_changed"):
			_ps.points_changed.connect(func(_p: int) -> void: _refresh_score())
		if _ps.has_signal("gold_changed"):
			_ps.gold_changed.connect(func(_g: int) -> void: _refresh_score())
		if _ps.has_signal("quests_changed"):
			_ps.quests_changed.connect(_on_player_data_changed)


func _cache_panel_nodes() -> void:
	party_panel = pause_root.find_child("PartyPanel", true, false) as VBoxContainer
	items_panel = pause_root.find_child("ItemsPanel", true, false) as VBoxContainer
	skills_panel = pause_root.find_child("SkillsPanel", true, false) as VBoxContainer
	equipment_panel = pause_root.find_child("EquipmentPanel", true, false) as VBoxContainer
	status_panel = pause_root.find_child("StatusPanel", true, false) as VBoxContainer
	confirm_panel = pause_root.find_child("ConfirmPanel", true, false) as VBoxContainer
	save_panel = pause_root.find_child("SavePanel", true, false) as VBoxContainer
	quest_panel = pause_root.find_child("QuestPanel", true, false) as VBoxContainer

	party_hint_label = party_panel.find_child("PartyHintLabel", true, false) as Label if party_panel else null
	party_list_vbox = party_panel.find_child("PartyListVBox", true, false) as VBoxContainer if party_panel else null
	items_tabs_row = items_panel.find_child("TabsRow", true, false) as HBoxContainer if items_panel else null
	items_list_vbox = items_panel.find_child("ListVBox", true, false) as Container if items_panel else null
	items_footer_label = items_panel.find_child("HelpLabel", true, false) as Label if items_panel else null
	skills_actor_header = skills_panel.find_child("ActorHeader", true, false) as HBoxContainer if skills_panel else null
	skills_list_vbox = skills_panel.find_child("ListVBox", true, false) as Container if skills_panel else null
	skills_footer_label = skills_panel.find_child("HelpLabel", true, false) as Label if skills_panel else null
	skills_slots_label = skills_panel.find_child("SlotsLabel", true, false) as Label if skills_panel else null
	equipment_actor_header = equipment_panel.find_child("ActorHeader", true, false) as HBoxContainer if equipment_panel else null
	equipment_stats_label = equipment_panel.find_child("EquipStatsLabel", true, false) as Label if equipment_panel else null
	equip_actions_row = equipment_panel.find_child("EquipActionRow", true, false) as HBoxContainer if equipment_panel else null
	equip_slots_vbox = equipment_panel.find_child("EquipSlotsVBox", true, false) as VBoxContainer if equipment_panel else null
	equip_items_vbox = equipment_panel.find_child("EquipItemsVBox", true, false) as VBoxContainer if equipment_panel else null
	equipment_footer_label = equipment_panel.find_child("FooterLabel", true, false) as Label if equipment_panel else null
	status_actor_header = status_panel.find_child("ActorHeader", true, false) as HBoxContainer if status_panel else null
	status_info_label = status_panel.find_child("StatusInfoLabel", true, false) as Label if status_panel else null
	status_bars_vbox = status_panel.find_child("StatusBarsVBox", true, false) as VBoxContainer if status_panel else null
	status_stats_vbox = status_panel.find_child("StatusStatsVBox", true, false) as Container if status_panel else null
	status_equip_vbox = status_panel.find_child("StatusEquipVBox", true, false) as VBoxContainer if status_panel else null
	confirm_label = confirm_panel.find_child("ConfirmLabel", true, false) as Label if confirm_panel else null
	confirm_options_vbox = confirm_panel.find_child("OptionsVBox", true, false) as VBoxContainer if confirm_panel else null
	save_hint_label = save_panel.find_child("SaveHintLabel", true, false) as Label if save_panel else null
	save_slots_vbox = save_panel.find_child("SaveSlotsVBox", true, false) as VBoxContainer if save_panel else null
	save_footer_label = save_panel.find_child("FooterLabel", true, false) as Label if save_panel else null
	quest_hint_label = quest_panel.find_child("QuestHintLabel", true, false) as Label if quest_panel else null
	quest_list_vbox = quest_panel.find_child("QuestListVBox", true, false) as VBoxContainer if quest_panel else null
	quest_empty_label = quest_panel.find_child("EmptyLabel", true, false) as Label if quest_panel else null
	quest_row_template = quest_panel.find_child("QuestRow0", true, false) as Control if quest_panel else null


## Otwarte okno nad mapą (grupa quiz_modal_ui, np. pełna minimapa) — Esc zamyka je, nie otwiera pauzy.
func _modal_open() -> bool:
	for n in get_tree().get_nodes_in_group(&"quiz_modal_ui"):
		if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
			return true
	return false


func _input(event: InputEvent) -> void:
	if _options_menu != null and is_instance_valid(_options_menu) and _options_menu.visible:
		return
	if not _paused:
		if _is_cancel(event) and _gm and _gm.is_exploring() and not _modal_open():
			_play_click()
			_toggle_pause()
			get_viewport().set_input_as_handled()
		return
	if _handle_close_input(event):
		_play_click()
		get_viewport().set_input_as_handled()
		return
	if _mode == "confirm_exit":
		if _handle_confirm_input(event):
			get_viewport().set_input_as_handled()
		return
	if _mode == "save_slots" and _handle_save_slots_input(event):
		_play_click()
		get_viewport().set_input_as_handled()
		return
	if _mode == "items_list" and _handle_item_tab_input(event):
		_play_click()
		get_viewport().set_input_as_handled()
		return
	if _mode == "skills_list" and (_is_prev_tab(event) or _is_next_tab(event)):
		_play_click()
		_step_selected_skill_tier(-1 if _is_prev_tab(event) else 1)
		get_viewport().set_input_as_handled()
		return
	var grid_list: bool = _mode == "items_list" or _mode == "skills_list"
	if _is_nav_up(event):
		_move_selection(-LIST_COLUMNS if grid_list else -1)
		get_viewport().set_input_as_handled()
		return
	if _is_nav_down(event):
		_move_selection(LIST_COLUMNS if grid_list else 1)
		get_viewport().set_input_as_handled()
		return
	if grid_list and (_is_nav_left(event) or _is_nav_right(event)):
		_move_selection(-1 if _is_nav_left(event) else 1)
		get_viewport().set_input_as_handled()
		return
	if _mode == "equip_actions":
		if _is_nav_left(event):
			_move_equip_action(-1)
			get_viewport().set_input_as_handled()
			return
		if _is_nav_right(event):
			_move_equip_action(1)
			get_viewport().set_input_as_handled()
			return
	if _is_accept(event):
		_play_click()
		_accept_current()
		get_viewport().set_input_as_handled()


## Dźwięk kliknięcia (zatwierdzenie, cofnięcie, zakładki, sloty, klik myszą) — jak w menu hosta.
## AudioService działa też przy wstrzymanym drzewie (PROCESS_MODE_ALWAYS).
func _play_click() -> void:
	var audio := get_node_or_null("/root/AudioService")
	if audio and audio.has_method("play_sfx_by_name"):
		audio.play_sfx_by_name("click")


func _toggle_pause() -> void:
	_paused = not _paused
	pause_root.visible = _paused
	_opened_direct_exit = false
	if _paused:
		if _gm:
			_state_before_pause = int(_gm.current_state)
			_gm.change_state(_gm.GameState.PAUSED)
		get_tree().paused = true
		_mode = "left_menu"
		_left_menu_index = 0
		_show_default_party_panel()
		_refresh_score()
	else:
		if _options_menu != null and is_instance_valid(_options_menu) and _options_menu.visible:
			_options_menu.visible = false
		_end_combat_limited()
		var in_combat: bool = _is_in_combat()
		if in_combat:
			get_tree().paused = true
			if _gm:
				_gm.change_state(_gm.GameState.QUIZ_COMBAT)
		else:
			get_tree().paused = false
			if _gm:
				_gm.change_state(_state_before_pause if _state_before_pause != -1 else _gm.GameState.EXPLORING)
		_state_before_pause = -1


func _handle_close_input(event: InputEvent) -> bool:
	if not _is_cancel(event):
		return false
	match _mode:
		"left_menu":
			_toggle_pause()
		"save_slots", "quest_log":
			_mode = "left_menu"
			_show_default_party_panel()
		"items_list":
			_mode = "left_menu"
			_show_default_party_panel()
		"item_target_select":
			_mode = "items_list"
			_show_items_panel()
		"skills_party_select", "equip_party_select", "status_party_select":
			_mode = "left_menu"
			_show_default_party_panel()
		"formation_select":
			if _formation_pick >= 0:
				_formation_pick = -1
				_show_formation_panel()
			else:
				_mode = "left_menu"
				_show_default_party_panel()
		"skills_list":
			_mode = "skills_party_select"
			_show_party_select_panel(QuizRpgI18n.t("pause.party_select_skill", "Wybierz postać dla umiejętności"))
		"skill_target_select":
			_pending_skill_id = ""
			_mode = "skills_list"
			_show_skills_panel()
		"equip_actions", "equip_slots", "equip_item_list":
			if _mode == "equip_item_list":
				_mode = "equip_slots"
				_show_equipment_panel()
			elif _mode == "equip_slots":
				_mode = "equip_actions"
				_show_equipment_panel()
			else:
				_mode = "equip_party_select"
				_show_party_select_panel(QuizRpgI18n.t("pause.party_select_equip", "Wybierz postać do ekwipunku"))
		"status_view":
			_mode = "status_party_select"
			_show_party_select_panel(QuizRpgI18n.t("pause.party_select_status", "Wybierz postać do statusu"))
		"confirm_exit":
			if _opened_direct_exit:
				_opened_direct_exit = false
				_toggle_pause()
			else:
				_mode = "left_menu"
				_show_default_party_panel()
		"options":
			if _options_menu != null and is_instance_valid(_options_menu) and _options_menu.visible:
				if _options_menu.has_method("_on_close"):
					_options_menu.call("_on_close")
				else:
					_options_menu.visible = false
			_mode = "left_menu"
			_show_default_party_panel()
		_:
			_mode = "left_menu"
			_show_default_party_panel()
	return true


func _handle_confirm_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_M or key_event.keycode == KEY_T:
				_confirm_index = 0
				_refresh_confirm_rows()
				_play_click()
				_confirm_exit_choice()
				return true
			if key_event.keycode == KEY_Q or key_event.keycode == KEY_W:
				_confirm_index = 1
				_refresh_confirm_rows()
				_play_click()
				_confirm_exit_choice()
				return true
			if key_event.keycode == KEY_N:
				_confirm_index = 2
				_refresh_confirm_rows()
				_play_click()
				_confirm_exit_choice()
				return true
	if _is_nav_up(event) or _is_nav_left(event):
		var count: int = maxi(_confirm_rows.size(), 1)
		_confirm_index = wrapi(_confirm_index - 1, 0, count)
		_refresh_confirm_rows()
		return true
	if _is_nav_down(event) or _is_nav_right(event):
		var count: int = maxi(_confirm_rows.size(), 1)
		_confirm_index = wrapi(_confirm_index + 1, 0, count)
		_refresh_confirm_rows()
		return true
	if _is_accept(event):
		_play_click()
		_confirm_exit_choice()
		return true
	return false


func _handle_item_tab_input(event: InputEvent) -> bool:
	if _is_prev_tab(event):
		_tab_index = (_tab_index - 1 + ITEM_TAB_CATEGORIES.size()) % ITEM_TAB_CATEGORIES.size()
		_items_index = 0
		_show_items_panel()
		return true
	if _is_next_tab(event):
		_tab_index = (_tab_index + 1) % ITEM_TAB_CATEGORIES.size()
		_items_index = 0
		_show_items_panel()
		return true
	return false


## Prawo / D: nowy slot. Usuwanie — przytrzymanie (_process), nie pojedyncze naciśnięcie.
func _handle_save_slots_input(event: InputEvent) -> bool:
	if _is_nav_right(event):
		_add_save_slot()
		return true
	return false


## Usuwanie slotu: klawisz akcji (interact) albo Delete / Backspace trzymany DELETE_HOLD_SEC s (postęp w stopce;
## puszczenie wcześniej anuluje) — klawiatury bez Delete też mogą usuwać, a przypadkowe naciśnięcie nic nie robi.
func _process(delta: float) -> void:
	if not _paused or _mode != "save_slots":
		_delete_hold = 0.0
		_delete_hold_done = false
		return
	var held := Input.is_action_pressed("interact") or Input.is_physical_key_pressed(KEY_DELETE) 			or Input.is_physical_key_pressed(KEY_BACKSPACE)
	if not held:
		if _delete_hold > 0.0 or _delete_hold_done:
			_delete_hold = 0.0
			_delete_hold_done = false
			_refresh_save_slot_rows()
		return
	if _delete_hold_done or _save_slot_index < 0 or _save_slot_index >= _save_slot_entries.size():
		return
	_delete_hold += delta
	if _delete_hold >= DELETE_HOLD_SEC:
		_delete_hold = 0.0
		_delete_hold_done = true
		_delete_selected_save_slot()
		return
	var filled := int(10.0 * _delete_hold / DELETE_HOLD_SEC)
	save_footer_label.text = QuizRpgI18n.tf("pause.delete_slot_hold", {"slot": _save_slot_index + 1, "sec": ceili(DELETE_HOLD_SEC - _delete_hold)}, "Usuwanie slotu {slot} — trzymaj jeszcze {sec} s (puść, aby anulować).") 			+ "
" + "■".repeat(filled) + "□".repeat(10 - filled)


func _move_selection(delta: int) -> void:
	match _mode:
		"left_menu":
			_left_menu_index = wrapi(_left_menu_index + delta, 0, _menu_rows.size())
			_refresh_left_menu_rows()
		"items_list":
			if _current_item_entries.is_empty():
				return
			_items_index = wrapi(_items_index + delta, 0, _current_item_entries.size())
			_refresh_item_rows()
		"item_target_select", "skill_target_select", "skills_party_select", "equip_party_select", "status_party_select", "formation_select":
			var visible_party_count: int = _get_visible_row_count(_party_rows)
			if visible_party_count <= 0:
				return
			_party_index = wrapi(_party_index + delta, 0, visible_party_count)
			_refresh_party_rows()
		"save_slots":
			if _save_slot_entries.is_empty():
				return
			_save_slot_index = wrapi(_save_slot_index + delta, 0, _save_slot_entries.size())
			_refresh_save_slot_rows()
		"skills_list":
			if _current_skill_entries.is_empty():
				return
			_skills_index = wrapi(_skills_index + delta, 0, _current_skill_entries.size())
			_refresh_skill_rows()
		"equip_slots":
			if _equip_slot_rows.is_empty():
				return
			_equip_slot_index = wrapi(_equip_slot_index + delta, 0, _equip_slot_rows.size())
			_refresh_equipment_slot_rows()
			_rebuild_equipment_item_rows()
		"equip_item_list":
			if _current_equip_entries.is_empty():
				return
			_equip_item_index = wrapi(_equip_item_index + delta, 0, _current_equip_entries.size())
			_refresh_equipment_item_rows()


func _move_equip_action(delta: int) -> void:
	_equip_action_index = wrapi(_equip_action_index + delta, 0, _equip_action_rows.size())
	_refresh_equip_action_rows()


func _accept_current() -> void:
	match _mode:
		"left_menu":
			_accept_left_menu()
		"items_list":
			_accept_items_list()
		"item_target_select":
			_use_pending_item_on_member()
		"skill_target_select":
			_use_pending_skill_on_member()
		"skills_party_select":
			_selected_member_index = _party_index
			_mode = "skills_list"
			_skills_index = 0
			_show_skills_panel()
		"skills_list":
			_use_selected_skill()
		"equip_party_select":
			_selected_member_index = _party_index
			_mode = "equip_actions"
			_equip_action_index = 0
			_show_equipment_panel()
		"equip_actions":
			_accept_equip_action()
		"equip_slots":
			_selected_slot_name = _ps.get_equipment_slots()[_equip_slot_index]
			_mode = "equip_item_list"
			_equip_item_index = 0
			_show_equipment_panel()
		"equip_item_list":
			_accept_equip_item()
		"status_party_select":
			_selected_member_index = _party_index
			_mode = "status_view"
			_show_status_panel()
		"formation_select":
			_accept_formation()
		"confirm_exit":
			_confirm_exit_choice()
		"save_slots":
			_save_to_selected_slot()


func _accept_left_menu() -> void:
	if _left_menu_index >= 0 and _left_menu_index < _menu_rows.size():
		var row: Control = _menu_rows[_left_menu_index]
		var label: Label = row.find_child("LeftLabel", true, false) as Label
		var label_text: String = label.text.to_lower() if label else ""
		if label_text.contains("opcj"):
			_open_options_menu()
			return
		if label_text.contains("zako") or label_text.contains("wyj"):
			_mode = "confirm_exit"
			_confirm_index = 0
			_show_confirm_panel()
			return

	var row_name := String(_menu_rows[_left_menu_index].name) if _left_menu_index >= 0 and _left_menu_index < _menu_rows.size() else ""
	match row_name:
		"MenuRow0":
			_mode = "items_list"
			_items_index = 0
			_show_items_panel()
		"MenuRow1":
			_mode = "skills_party_select"
			_party_index = 0
			_show_party_select_panel(QuizRpgI18n.t("pause.party_select_skill", "Wybierz postać dla umiejętności"))
		"MenuRow2":
			_mode = "equip_party_select"
			_party_index = 0
			_show_party_select_panel(QuizRpgI18n.t("pause.party_select_equip", "Wybierz postać do ekwipunku"))
		"MenuRow3":
			_mode = "status_party_select"
			_party_index = 0
			_show_party_select_panel(QuizRpgI18n.t("pause.party_select_status", "Wybierz postać do statusu"))
		"MenuRowFormation":
			_mode = "formation_select"
			_party_index = 0
			_formation_pick = -1
			_show_formation_panel()
		"MenuRowQuests":
			_mode = "quest_log"
			_show_quest_panel()
		"MenuRow4":
			_mode = "save_slots"
			_save_slot_index = 0
			_show_save_panel()
		"MenuRow5":
			_open_options_menu()
		"MenuRow6":
			_mode = "confirm_exit"
			_confirm_index = 0
			_show_confirm_panel()


func _resolve_options_menu() -> CanvasLayer:
	if _options_menu != null and is_instance_valid(_options_menu):
		return _options_menu
	if ResourceLoader.exists(HOST_OPTIONS_MENU_SCENE):
		var host_scene: PackedScene = load(HOST_OPTIONS_MENU_SCENE) as PackedScene
		if host_scene:
			var menu_inst: CanvasLayer = host_scene.instantiate() as CanvasLayer
			if menu_inst:
				menu_inst.layer = layer + 5
				add_child(menu_inst)
				_options_menu = menu_inst
				if _options_menu.has_signal("closed") and not _options_menu.closed.is_connected(_on_options_menu_closed):
					_options_menu.closed.connect(_on_options_menu_closed)
				return _options_menu
	return null


func _open_options_menu() -> void:
	var opt_menu: CanvasLayer = _resolve_options_menu()
	if opt_menu == null:
		_show_toast(QuizRpgI18n.t("pause.options_open_failed", "Nie udało się otworzyć opcji."))
		return
	_mode = "options"
	if opt_menu.has_signal("closed") and not opt_menu.closed.is_connected(_on_options_menu_closed):
		opt_menu.closed.connect(_on_options_menu_closed)
	# Opcje w prawym panelu, jak inne pozycje menu (zamiast osobnego okna) — prośba usera 2026-10-04.
	if opt_menu.has_method("embed_in"):
		opt_menu.call("embed_in", get_node("PauseRoot/MainRow/RightPanel/Margin/RightVBox/ContextBody"))
		_show_panel("options")
		context_title_label.text = QuizRpgI18n.t("pause.title_options", "Opcje")
	if opt_menu.has_method("open"):
		opt_menu.call("open")
	else:
		opt_menu.visible = true


func _on_options_menu_closed() -> void:
	if _mode == "options":
		_mode = "left_menu"
		_show_default_party_panel()


func _accept_items_list() -> void:
	if _items_index < 0 or _items_index >= _current_item_entries.size():
		return
	var entry: Dictionary = _current_item_entries[_items_index]
	if not bool(entry.get("usable_in_menu", true)) or int(entry.get("count", 0)) <= 0:
		_show_toast(QuizRpgI18n.t("pause.cannot_use_item", "Nie można użyć tego przedmiotu."))
		return
	_pending_item_id = str(entry.get("item_id", ""))
	_mode = "item_target_select"
	_party_index = 0
	_show_party_select_panel(QuizRpgI18n.t("pause.party_select_item", "Wybierz postać dla przedmiotu"))


func _use_pending_item_on_member() -> void:
	if _ps == null or not _ps.has_method("use_item_on_member"):
		return
	var result: Dictionary = _ps.use_item_on_member(_pending_item_id, _party_index)
	_show_toast(str(result.get("message", QuizRpgI18n.t("pause.item_used", "Użyto przedmiotu."))))
	# Wielokrotne użycie: dopóki przedmiot jest w plecaku, zostaje wybór postaci (ta sama postać zaznaczona) —
	# kolejne Enter używa go znowu bez ponownego wybierania z listy. Zablokowany (pełne HP itd.) też zostaje.
	if _ps.has_method("get_item_count") and int(_ps.get_item_count(_pending_item_id)) > 0:
		_rebuild_party_rows(true)
		return
	_pending_item_id = ""
	_mode = "items_list"
	_show_items_panel()


func _use_selected_skill() -> void:
	if _skills_index < 0 or _skills_index >= _current_skill_entries.size():
		return
	var entry: Dictionary = _current_skill_entries[_skills_index]
	if not bool(entry.get("usable_in_menu", false)):
		_show_toast(QuizRpgI18n.tf("pause.skill_combat_only", {"name": str(entry.get("name", QuizRpgI18n.t("pause.default_skill_name", "Umiejętność")))}, "{name} — tylko w walce."))
		return
	if bool(entry.get("disabled", false)):
		_show_toast(QuizRpgI18n.t("pause.not_enough_sp_tp", "Za mało SP / TP."))
		return
	_pending_skill_id = str(entry.get("skill_id", ""))
	var res := entry.get("resource") as QuizRpgSkillBase
	if res != null and (res.target == QuizRpgSkillBase.Target.SELF or res.target == QuizRpgSkillBase.Target.ALL_ALLIES):
		_party_index = _selected_member_index  # bez wyboru celu: ja / cała drużyna
		_use_pending_skill_on_member()
		return
	_mode = "skill_target_select"
	_party_index = 0
	_show_party_select_panel(QuizRpgI18n.tf("pause.party_select_target", {"name": str(entry.get("name", ""))}, "Na kogo użyć: {name}"))


func _use_pending_skill_on_member() -> void:
	if _ps == null or not _ps.has_method("use_skill_on_member"):
		return
	var result: Dictionary = _ps.use_skill_on_member(_selected_member_index, _pending_skill_id, _party_index)
	_show_toast(str(result.get("message", "")))
	if bool(result.get("success", false)):
		_play_skill_sfx()
	_pending_skill_id = ""
	_mode = "skills_list"
	_show_skills_panel()


func _play_skill_sfx() -> void:
	var audio := get_node_or_null("/root/AudioService")
	if audio and audio.has_method("play_sfx_by_name"):
		audio.play_sfx_by_name("magic", 0.0, 1.0, "SFX_UI")  # umiejętność z menu Esc — interfejs, nie walka


func _accept_equip_action() -> void:
	match _equip_action_index:
		0:
			_mode = "equip_slots"
			_equip_slot_index = 0
			_show_equipment_panel()
		1:
			if _ps and _ps.has_method("optimize_member_equipment"):
				_ps.optimize_member_equipment(_selected_member_index)
			_show_equipment_panel()
			_show_toast(QuizRpgI18n.t("pause.equipment_optimized", "Zoptymalizowano ekwipunek."))
		2:
			if _ps and _ps.has_method("clear_member_equipment"):
				_ps.clear_member_equipment(_selected_member_index)
			_show_equipment_panel()
			_show_toast(QuizRpgI18n.t("pause.equipment_removed_all", "Zdjęto cały ekwipunek."))


func _accept_equip_item() -> void:
	if _equip_item_index < 0 or _equip_item_index >= _current_equip_entries.size():
		return
	if _ps == null or not _ps.has_method("set_member_equipment"):
		return
	var entry: Dictionary = _current_equip_entries[_equip_item_index]
	var item_id: String = str(entry.get("item_id", ""))
	var success: bool = _ps.set_member_equipment(_selected_member_index, _selected_slot_name, item_id)
	if success:
		_mode = "equip_slots"
		_show_equipment_panel()
		_show_toast(QuizRpgI18n.t("pause.equipment_changed", "Zmieniono wyposażenie."))


func _cleanup_combat_ui() -> void:
	if not get_tree() or not get_tree().root:
		return
	for node: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if str(node.name).begins_with("QuizCombatUI"):
			node.queue_free()


func _confirm_exit_choice() -> void:
	match _confirm_index:
		0:
			_cleanup_combat_ui()
			get_tree().paused = false
			_paused = false
			_state_before_pause = -1
			pause_root.visible = false
			if _gm and _gm.has_method("return_to_main_menu"):
				_gm.return_to_main_menu()
		1:
			_cleanup_combat_ui()
			get_tree().paused = false
			_paused = false
			_state_before_pause = -1
			pause_root.visible = false
			var core_mgr: Node = get_node_or_null("/root/CoreManager")
			if core_mgr and core_mgr.has_method("get_active_module_id") and str(core_mgr.call("get_active_module_id")) != "":
				core_mgr.call("exit_active_module")
				return
			get_tree().quit()
		_:
			if _opened_direct_exit:
				_opened_direct_exit = false
				_toggle_pause()
			else:
				_mode = "left_menu"
				_show_default_party_panel()


func _show_default_party_panel() -> void:
	_formation_pick = -1
	for row in _party_rows:
		row.modulate = Color.WHITE
	_show_panel("party")
	context_title_label.text = QuizRpgI18n.t("pause.title_party", "Drużyna")
	party_hint_label.text = ""
	_party_rows_selectable = false
	_refresh_left_menu_rows()
	_rebuild_party_rows(false)


func _show_party_select_panel(title_text: String) -> void:
	_show_panel("party")
	context_title_label.text = title_text
	party_hint_label.text = QuizRpgI18n.t("pause.hint_confirm_back", "Enter/Z: potwierdź    X/Esc: wróć")
	_party_rows_selectable = true
	_rebuild_party_rows(true)


## Szyk (jak „Formation” w RPG Makerze): pierwsza postać -> druga, zamiana miejsc; pierwsza w drużynie prowadzi na mapie.
func _show_formation_panel() -> void:
	if _formation_pick >= 0:
		var picked: Dictionary = _ps.get_party_member(_formation_pick) if _ps else {}
		_show_party_select_panel(QuizRpgI18n.tf("pause.formation_swap", {"name": str(picked.get("name", "?"))}, "Szyk: z kim zamienić — {name}?"))
	else:
		_show_party_select_panel(QuizRpgI18n.t("pause.formation_select", "Szyk: wybierz postać (pierwsza prowadzi drużynę)"))
	for i in range(_party_rows.size()):
		_party_rows[i].modulate = Color(1.0, 0.85, 0.45) if i == _formation_pick else Color.WHITE


func _accept_formation() -> void:
	if _formation_pick < 0:
		_formation_pick = _party_index
	else:
		if _ps and _ps.has_method("swap_members"):
			_ps.swap_members(_formation_pick, _party_index)
		_formation_pick = -1
	_play_click()
	_show_formation_panel()


func _show_items_panel() -> void:
	_show_panel("items")
	context_title_label.text = QuizRpgI18n.t("pause.title_items", "Przedmioty")
	_rebuild_item_tabs()
	_rebuild_item_rows()


func _get_current_party_member() -> Dictionary:
	if _ps and _ps.has_method("get_party_member"):
		var m: Variant = _ps.get_party_member(_selected_member_index)
		if m is Dictionary:
			return m
	return {}


func _show_skills_panel() -> void:
	_show_panel("skills")
	context_title_label.text = QuizRpgI18n.t("pause.title_skills", "Umiejętności")
	_populate_actor_header(skills_actor_header, _get_current_party_member(), true)
	_rebuild_skill_rows()


func _show_equipment_panel() -> void:
	_show_panel("equipment")
	context_title_label.text = QuizRpgI18n.t("pause.title_equipment", "Ekwipunek")
	var member: Dictionary = _get_current_party_member()
	_populate_actor_header(equipment_actor_header, member, true)
	var atk: int = _ps.get_member_total_atk(_selected_member_index) if _ps and _ps.has_method("get_member_total_atk") else 0
	var def: int = _ps.get_member_total_def(_selected_member_index) if _ps and _ps.has_method("get_member_total_def") else 0
	var mat: int = _ps.get_member_total_mat(_selected_member_index) if _ps and _ps.has_method("get_member_total_mat") else 0
	var mdf: int = _ps.get_member_total_mdf(_selected_member_index) if _ps and _ps.has_method("get_member_total_mdf") else 0
	var agi: int = _ps.get_member_total_agi(_selected_member_index) if _ps and _ps.has_method("get_member_total_agi") else 0
	equipment_stats_label.text = "ATK %d   DEF %d   MAT %d   MDF %d   AGI %d" % [atk, def, mat, mdf, agi]
	_rebuild_equip_action_rows()
	_rebuild_equipment_slots()
	_rebuild_equipment_item_rows()
	if _mode == "equip_item_list":
		equipment_footer_label.text = _equip_footer_text(_equip_item_index)
	else:
		equipment_footer_label.text = QuizRpgI18n.t("pause.hint_select_back", "Enter/Z: wybierz    X/Esc: wróć")


func _show_status_panel() -> void:
	_show_panel("status")
	context_title_label.text = QuizRpgI18n.t("pause.title_status", "Status")
	var member: Dictionary = _get_current_party_member()
	_populate_actor_header(status_actor_header, member, true)
	_rebuild_status_panel(member)


func _show_confirm_panel() -> void:
	_show_panel("confirm")
	context_title_label.text = QuizRpgI18n.t("pause.title_exit", "Wyjście")
	confirm_label.text = QuizRpgI18n.t("pause.confirm_prompt", "Co chcesz zrobić?")
	_rebuild_confirm_rows()


func _show_save_panel() -> void:
	_show_panel("save")
	context_title_label.text = QuizRpgI18n.t("pause.title_save", "Zapis gry")
	if _is_in_combat():
		save_hint_label.text = QuizRpgI18n.t("pause.save_disabled_combat", "Zapisywanie jest niedostępne w trakcie walki.    X/Esc: wróć")
	else:
		save_hint_label.text = QuizRpgI18n.t("pause.save_hint", "Enter/Z: zapisz    D/Right: dodaj slot    trzymaj E (5 s): usuń slot    X/Esc: wróć")
	_rebuild_save_slots()


## Dziennik zadań NPC (QuizRpgQuestLog): gotowe do oddania, w toku, ukończone (przygaszone). Wiersze = kopie QuestRow0.
func _show_quest_panel() -> void:
	_show_panel("quests")
	context_title_label.text = QuizRpgI18n.t("pause.title_quests", "Zadania")
	quest_hint_label.text = QuizRpgI18n.t("pause.quests_hint", "X/Esc: wróć")
	var lsm: Node = null
	var core_mgr := get_node_or_null("/root/CoreManager")
	if core_mgr and core_mgr.has_method("get_singleton"):
		lsm = core_mgr.call("get_singleton", "LevelStateManager")
	var ids: Array[String] = []
	if _ps and "quests" in _ps:
		ids = QuizRpgQuestLog.sorted_ids(_ps, lsm)
	var rows: Array[Control] = []
	for c in quest_list_vbox.get_children():
		if c.name.begins_with("QuestRow"):
			rows.append(c)
	while rows.size() < ids.size():
		var row := quest_row_template.duplicate() as Control
		row.name = "QuestRow%d" % rows.size()
		quest_list_vbox.add_child(row)
		rows.append(row)
	var main_title := quest_panel.find_child("MainGoalTitle", true, false) as Label
	var main_label := quest_panel.find_child("MainGoalLabel", true, false) as Label
	if main_title and main_label:
		main_title.text = QuizRpgI18n.t("quest.main.title", "Cel główny")
		main_label.text = QuizRpgQuestLog.main_goal(lsm, get_parent().get_node_or_null("level_manager") if get_parent() else null)
	quest_empty_label.visible = ids.is_empty()
	quest_empty_label.text = QuizRpgI18n.t("pause.quests_empty", "Brak zadań. Porozmawiaj z mieszkańcami.")
	for i in rows.size():
		var row := rows[i]
		row.visible = i < ids.size()
		if not row.visible:
			continue
		var e: Dictionary = _ps.quests[ids[i]]
		var done := str(e.get("state", "")) == QuizRpgQuestLog.DONE
		var ready := not done and QuizRpgQuestLog.is_complete(_ps, lsm, e)
		var title_label := row.find_child("TitleLabel", true, false) as Label
		var giver_label := row.find_child("GiverLabel", true, false) as Label
		var goal_label := row.find_child("GoalLabel", true, false) as Label
		title_label.text = QuizRpgQuestLog.title(e)
		giver_label.text = QuizRpgQuestLog.giver(e)
		if done:
			goal_label.text = QuizRpgI18n.t("pause.quest_done", "Ukończone")
		elif ready:
			goal_label.text = QuizRpgI18n.tf("pause.quest_ready", {"giver": QuizRpgQuestLog.giver(e)}, "Gotowe — wróć do: {giver}")
		else:
			goal_label.text = QuizRpgQuestLog.goal_line(self, _ps, lsm, e)
		row.modulate = Color(1, 1, 1, 0.5) if done else Color.WHITE
		title_label.add_theme_font_size_override("font_size", QuizTheme.snap(18))
		giver_label.add_theme_font_size_override("font_size", QuizTheme.snap(16))
		goal_label.add_theme_font_size_override("font_size", QuizTheme.snap(16))
		goal_label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.45) if ready else Color.WHITE)


func _show_panel(panel_name: String) -> void:
	# Opcje wbudowane w prawy panel: inna pozycja menu chowa je bez sygnału closed.
	if panel_name != "options" and _options_menu != null and is_instance_valid(_options_menu) \
			and _options_menu.has_method("is_embedded") and _options_menu.call("is_embedded"):
		_options_menu.visible = false
	party_panel.visible = panel_name == "party"
	items_panel.visible = panel_name == "items"
	skills_panel.visible = panel_name == "skills"
	equipment_panel.visible = panel_name == "equipment"
	status_panel.visible = panel_name == "status"
	confirm_panel.visible = panel_name == "confirm"
	save_panel.visible = panel_name == "save"
	quest_panel.visible = panel_name == "quests"


func _cache_scene_rows() -> void:
	_menu_rows = _collect_rows(menu_list_vbox)
	_party_rows = _collect_rows(party_list_vbox)
	_item_tab_rows = _collect_rows(items_tabs_row)
	_item_rows = _collect_rows(items_list_vbox)
	_skill_rows = _collect_rows(skills_list_vbox)
	_equip_action_rows = _collect_rows(equip_actions_row)
	_equip_slot_rows = _collect_rows(equip_slots_vbox)
	_equip_item_rows = _collect_rows(equip_items_vbox)
	_status_bar_rows = _collect_rows(status_bars_vbox)
	_status_stat_rows = _collect_rows(status_stats_vbox)
	_status_equip_rows = _collect_rows(status_equip_vbox)
	_confirm_rows = _collect_rows(confirm_options_vbox)
	_save_slot_rows = _collect_rows(save_slots_vbox)


func _bind_mouse_interactions() -> void:
	_bind_rows_mouse(_menu_rows, "menu")
	_bind_rows_mouse(_party_rows, "party")
	_bind_rows_mouse(_item_tab_rows, "item_tab")
	_bind_rows_mouse(_item_rows, "item")
	_bind_rows_mouse(_skill_rows, "skill")
	_bind_rows_mouse(_equip_action_rows, "equip_action")
	_bind_rows_mouse(_equip_slot_rows, "equip_slot")
	_bind_rows_mouse(_equip_item_rows, "equip_item")
	_bind_rows_mouse(_confirm_rows, "confirm")
	_bind_rows_mouse(_save_slot_rows, "save_slot")


## Kopia wiersza-wzoru bez jego połączeń sygnałów i znacznika mouse_bound — inaczej kopia zostawała przy myszy wzoru
## (hover / klik tylko na wierszach ze sceny, np. pierwsze 3 sloty zapisu).
func _duplicate_row(template: Control) -> Control:
	var row := template.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS | Node.DUPLICATE_USE_INSTANTIATION) as Control
	if row != null:
		row.remove_meta("mouse_bound")
	return row


func _bind_rows_mouse(rows: Array[Control], role: String) -> void:
	for row: Control in rows:
		_bind_row_mouse(row, role)


func _bind_row_mouse(row: Control, role: String) -> void:
	if row == null:
		return
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	if not bool(row.get_meta("mouse_bound", false)):
		var hover_callable: Callable = Callable(self, "_on_mouse_row_hover").bind(role, row)
		if not row.mouse_entered.is_connected(hover_callable):
			row.mouse_entered.connect(hover_callable)
		var input_callable: Callable = Callable(self, "_on_mouse_row_input").bind(role, row)
		if not row.gui_input.is_connected(input_callable):
			row.gui_input.connect(input_callable)
		row.set_meta("mouse_bound", true)


func _on_mouse_row_hover(role: String, row: Control) -> void:
	if not _paused or row == null or not row.visible:
		return
	match role:
		"menu":
			var row_index: int = _menu_rows.find(row)
			if row_index >= 0:
				_left_menu_index = row_index
				_refresh_left_menu_rows()
		"party":
			if not _is_party_selection_mode():
				return
			var row_index: int = _party_rows.find(row)
			if row_index >= 0:
				_party_index = row_index
				_refresh_party_rows()
		"item_tab":
			if _mode != "items_list":
				return
			var row_index: int = _item_tab_rows.find(row)
			if row_index >= 0 and row_index != _tab_index:
				_tab_index = row_index
				_items_index = 0
				_show_items_panel()
		"item":
			if _mode != "items_list":
				return
			var row_index: int = _item_rows.find(row)
			if row_index >= 0 and row_index < _current_item_entries.size():
				_items_index = row_index
				_refresh_item_rows()
		"skill":
			if _mode != "skills_list":
				return
			var row_index: int = _skill_rows.find(row)
			if row_index >= 0 and row_index < _current_skill_entries.size():
				_skills_index = row_index
				_refresh_skill_rows()
		"equip_action":
			if _mode != "equip_actions":
				return
			var row_index: int = _equip_action_rows.find(row)
			if row_index >= 0:
				_equip_action_index = row_index
				_refresh_equip_action_rows()
		"equip_slot":
			if _mode != "equip_slots":
				return
			var row_index: int = _equip_slot_rows.find(row)
			if row_index >= 0 and row_index != _equip_slot_index:
				_equip_slot_index = row_index
				_refresh_equipment_slot_rows()
				_rebuild_equipment_item_rows()
		"equip_item":
			if _mode != "equip_item_list":
				return
			var row_index: int = _equip_item_rows.find(row)
			if row_index >= 0 and row_index < _current_equip_entries.size():
				_equip_item_index = row_index
				_refresh_equipment_item_rows()
		"confirm":
			if _mode != "confirm_exit":
				return
			var row_index: int = _confirm_rows.find(row)
			if row_index >= 0:
				_confirm_index = row_index
				_refresh_confirm_rows()
		"save_slot":
			if _mode != "save_slots":
				return
			var row_index: int = _save_slot_rows.find(row)
			if row_index >= 0 and row_index < _save_slot_entries.size():
				_save_slot_index = row_index
				_refresh_save_slot_rows()


func _on_mouse_row_input(event: InputEvent, role: String, row: Control) -> void:
	if not _paused or row == null or not row.visible:
		return
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_event == null or not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	_play_click()
	_on_mouse_row_hover(role, row)
	match role:
		"menu":
			_accept_left_menu()
		"party":
			if _is_party_selection_mode():
				_accept_current()
		"item_tab":
			pass
		"item":
			if _mode == "items_list":
				_accept_items_list()
		"skill":
			if _mode == "skills_list":
				_use_selected_skill()
		"equip_action":
			if equipment_panel.visible:
				_mode = "equip_actions"
				_refresh_equip_action_rows()
				_accept_equip_action()
		"equip_slot":
			if _mode == "equip_slots":
				var slots: Array = _ps.get_equipment_slots() if _ps and _ps.has_method("get_equipment_slots") else []
				if _equip_slot_index >= 0 and _equip_slot_index < slots.size():
					_selected_slot_name = str(slots[_equip_slot_index])
					_mode = "equip_item_list"
					_equip_item_index = 0
					_show_equipment_panel()
		"equip_item":
			if _mode == "equip_item_list":
				_accept_equip_item()
		"confirm":
			if _mode == "confirm_exit":
				_confirm_exit_choice()
		"save_slot":
			if _mode == "save_slots":
				_save_to_selected_slot()
	get_viewport().set_input_as_handled()


func _is_party_selection_mode() -> bool:
	return _mode == "item_target_select" or _mode == "skill_target_select" or _mode == "skills_party_select" or _mode == "equip_party_select" or _mode == "status_party_select" or _mode == "formation_select"


func _refresh_left_menu_rows() -> void:
	_set_row_selection(_menu_rows, _left_menu_index)


func _rebuild_party_rows(_selectable: bool) -> void:
	_party_rows_selectable = _selectable
	var members: Array[Dictionary] = []
	if _ps and _ps.has_method("get_party_members"):
		var raw_members: Variant = _ps.get_party_members()
		if raw_members is Array:
			for item in raw_members:
				if item is Dictionary:
					members.append(item)
	_ensure_party_row_capacity(members)
	for index: int in range(_party_rows.size()):
		var row: Control = _party_rows[index]
		var has_member: bool = index < members.size()
		row.visible = has_member
		if has_member:
			_populate_party_row(row, members[index])
	if not members.is_empty():
		_party_index = clampi(_party_index, 0, min(members.size(), _party_rows.size()) - 1)
	_refresh_party_rows()


func _refresh_party_rows() -> void:
	_set_row_selection(_party_rows, _party_index if _party_rows_selectable else -1)
	# Więcej członków niż mieści panel: lista się przewija, wybrany wiersz zostaje widoczny.
	var scroll := party_list_vbox.get_parent() as ScrollContainer if party_list_vbox else null
	if scroll and _party_rows_selectable and _party_index >= 0 and _party_index < _party_rows.size():
		scroll.ensure_control_visible.call_deferred(_party_rows[_party_index])


func _rebuild_item_tabs() -> void:
	_set_row_selection(_item_tab_rows, _tab_index)


func _rebuild_item_rows() -> void:
	_current_item_entries.clear()
	var category: String = ITEM_TAB_CATEGORIES[_tab_index] if _tab_index < ITEM_TAB_CATEGORIES.size() else "item"
	var entries: Array[Dictionary] = []
	if _ps and _ps.has_method("get_items_by_category"):
		var raw_entries: Variant = _ps.get_items_by_category(category)
		if raw_entries is Array:
			for item in raw_entries:
				if item is Dictionary:
					entries.append(item)
	for index: int in range(_item_rows.size()):
		var row: Control = _item_rows[index]
		var has_entry: bool = index < entries.size()
		row.visible = has_entry
		if has_entry:
			var entry: Dictionary = entries[index]
			_set_simple_row(row, str(entry.get("name", "---")), "×%s" % str(entry.get("display_count", int(entry.get("count", 0)))), false, true, entry.get("icon") as Texture2D)
			_current_item_entries.append(entry)
	if _current_item_entries.is_empty():
		items_footer_label.text = QuizRpgI18n.t("pause.no_items_tab", "Brak przedmiotów w tej zakładce.")
	else:
		_items_index = clampi(_items_index, 0, _current_item_entries.size() - 1)
		_refresh_item_rows()


func _refresh_item_rows() -> void:
	_set_row_selection(_item_rows, _items_index)
	if _items_index >= 0 and _items_index < _current_item_entries.size():
		items_footer_label.text = str(_current_item_entries[_items_index].get("description", ""))


func _rebuild_skill_rows() -> void:
	_current_skill_entries.clear()
	var member: Dictionary = _get_current_party_member()
	var member_sp: int = int(member.get("sp", 0))
	var member_tp: int = int(member.get("tp", 0))
	var skills: Array = _ps.get_member_skills(_selected_member_index) if _ps and _ps.has_method("get_member_skills") else []
	for index: int in range(_skill_rows.size()):
		var row: Control = _skill_rows[index]
		var has_skill: bool = index < skills.size()
		row.visible = has_skill
		if has_skill:
			var skill: Dictionary = skills[index]
			var cost_text: String = ""
			var cost_color: Color = sp_cost_color
			var disabled: bool = false
			var sp_cost: int = int(skill.get("sp_cost", 0))
			var tp_cost: int = int(skill.get("tp_cost", 0))
			if sp_cost > 0:
				cost_text = "%d SP" % sp_cost
				disabled = member_sp < sp_cost
			if tp_cost > 0:
				cost_text = (cost_text + "  " if cost_text != "" else "") + "%d TP" % tp_cost
				cost_color = tp_cost_color if sp_cost <= 0 else cost_color
				disabled = disabled or member_tp < tp_cost
			disabled = disabled or not bool(skill.get("usable_in_menu", false))  # tylko walka -> przygaszona
			disabled = disabled or (_ps != null and not _ps.member_meets_weapon_requirement(_selected_member_index, skill))
			disabled = disabled or not bool(skill.get("active", true))  # poza slotem
			var tier: int = int(skill.get("tier", 0))
			var tier_text: String = ""
			if not bool(skill.get("free", false)):
				tier_text = "  T%d" % tier if tier > 0 else "  · " + QuizRpgI18n.t("pause.skill_unslotted", "poza slotem")
			_set_simple_row(row, str(skill.get("name", "---")) + tier_text, cost_text, disabled)
			(row.get_node("Margin/ContentRow/RightLabel") as Label).add_theme_color_override("font_color", cost_color)
			var skill_copy: Dictionary = skill.duplicate(true)
			skill_copy["disabled"] = disabled
			_current_skill_entries.append(skill_copy)
	_refresh_slots_label()
	if _current_skill_entries.is_empty():
		skills_footer_label.text = QuizRpgI18n.t("pause.no_skills", "Brak umiejętności.")
		return
	_skills_index = clampi(_skills_index, 0, _current_skill_entries.size() - 1)
	_refresh_skill_rows()


func _refresh_skill_rows() -> void:
	_set_row_selection(_skill_rows, _skills_index)
	if _skills_index >= 0 and _skills_index < _current_skill_entries.size():
		skills_footer_label.text = _skill_footer_text(_current_skill_entries[_skills_index])


## Pasek slotów nad listą: budżet, aktywne, maks. tier członka i podpowiedź klawiszy.
func _refresh_slots_label() -> void:
	if skills_slots_label == null or _ps == null or not _ps.has_method("get_member_slot_info"):
		return
	var info: Dictionary = _ps.get_member_slot_info(_selected_member_index)
	skills_slots_label.text = QuizRpgI18n.tf("pause.slots_info", info, "Sloty: {used}/{budget} · aktywne {active}/{max_active} · maks. tier T{max_tier}") \
		+ "\n" + QuizRpgI18n.t("pause.slots_hint", "Q / E: tier w dół / w górę (zejście poniżej startowego zdejmuje ze slotu).")


## Opis skilla + zakres tierów i to, co daje bieżący tier.
func _skill_footer_text(entry: Dictionary) -> String:
	var text: String = str(entry.get("description", ""))
	if bool(entry.get("free", false)):
		return text + "\n" + QuizRpgI18n.t("pause.skill_free", "Poza budżetem — zawsze dostępna.")
	var tier: int = int(entry.get("tier", 0))
	var now: String = "T%d" % tier if tier > 0 else QuizRpgI18n.t("pause.skill_unslotted", "poza slotem")
	text += "\n" + QuizRpgI18n.tf("pause.skill_tier_range", {"min": int(entry.get("tier_min", 1)), "max": int(entry.get("tier_max", 1)), "now": now}, "Tiery T{min}–T{max}, teraz {now}.")
	var res := entry.get("resource") as QuizRpgSkillData
	var summary: String = res.tier_summary(tier) if res != null and tier > 0 else ""
	return text + (" " + summary if summary != "" else "")


## Q / E na liście umiejętności: tier wybranego skilla w dół / w górę (poniżej startowego = poza slotem).
func _step_selected_skill_tier(delta: int) -> void:
	if _skills_index < 0 or _skills_index >= _current_skill_entries.size() or _ps == null:
		return
	var entry: Dictionary = _current_skill_entries[_skills_index]
	if bool(entry.get("free", false)):
		return
	var tier: int = int(entry.get("tier", 0))
	var lo: int = int(entry.get("tier_min", 1))
	var next: int = (lo if tier <= 0 else tier + 1) if delta > 0 else (0 if tier <= lo else tier - 1)
	if next == tier or (delta < 0 and tier <= 0):
		return
	if not _ps.set_member_skill_tier(_selected_member_index, str(entry.get("skill_id", "")), next):
		_show_toast(QuizRpgI18n.t("pause.slot_failed", "Nie mieści się: budżet slotów, limit aktywnych albo maks. tier."))
		return
	_rebuild_skill_rows()


func _rebuild_equip_action_rows() -> void:
	_refresh_equip_action_rows()


func _refresh_equip_action_rows() -> void:
	var selected_index: int = _equip_action_index if _mode == "equip_actions" else -1
	_set_row_selection(_equip_action_rows, selected_index)


func _rebuild_equipment_slots() -> void:
	var member: Dictionary = _get_current_party_member()
	var equipment: Dictionary = member.get("equipment", {})
	var slots: Array = _ps.get_equipment_slots() if _ps and _ps.has_method("get_equipment_slots") else []
	for index: int in range(_equip_slot_rows.size()):
		var row: Control = _equip_slot_rows[index]
		var has_slot: bool = index < slots.size()
		row.visible = has_slot
		if has_slot:
			var slot_name: String = str(slots[index])
			var equipped_name: String = _get_equipped_item_name(str(equipment.get(slot_name, "")))
			var slot_label: String = _ps.get_equipment_label(slot_name) if _ps and _ps.has_method("get_equipment_label") else slot_name
			_set_simple_row(row, slot_label, equipped_name, false, true, _get_item_icon(str(equipment.get(slot_name, ""))))
	_refresh_equipment_slot_rows()


func _refresh_equipment_slot_rows() -> void:
	var selected_index: int = _equip_slot_index if _mode == "equip_slots" else -1
	_set_row_selection(_equip_slot_rows, selected_index)


func _rebuild_equipment_item_rows() -> void:
	_current_equip_entries.clear()
	var slot_name: String = _get_equipment_preview_slot_name()
	if _ps and _ps.has_method("get_equippable_entries_for_slot") and slot_name != "":
		_current_equip_entries = _ps.get_equippable_entries_for_slot(_selected_member_index, slot_name)
	var items_selectable: bool = _mode == "equip_item_list"
	for index: int in range(_equip_item_rows.size()):
		var row: Control = _equip_item_rows[index]
		var has_entry: bool = index < _current_equip_entries.size()
		row.visible = has_entry
		if has_entry:
			var entry: Dictionary = _current_equip_entries[index]
			_set_simple_row(row, _equip_entry_label(entry), _get_equipment_base_text(entry), not items_selectable, true, entry.get("icon") as Texture2D)
	_refresh_equipment_item_rows()


## Nazwa na liście do slotu: założony — „(założony, w plecaku ×N)”, z plecaka — „×N” przy kilku sztukach.
func _equip_entry_label(entry: Dictionary) -> String:
	var label := str(entry.get("name", "---"))
	if str(entry.get("item_id", "")) == "":
		return label
	if bool(entry.get("equipped", false)):
		var spare := int(entry.get("spare_count", 0))
		if spare > 0:
			return label + " " + QuizRpgI18n.tf("equip.worn_with_spare", {"count": spare}, "(założony, w plecaku ×{count})")
		return label + " " + QuizRpgI18n.t("equip.worn", "(założony)")
	var count := int(entry.get("count", 1))
	return label + (" ×%d" % count if count > 1 else "")


func _refresh_equipment_item_rows() -> void:
	var selected_index: int = _equip_item_index if _mode == "equip_item_list" else -1
	_set_row_selection(_equip_item_rows, selected_index)
	if _mode == "equip_item_list" and _equip_item_index >= 0 and _equip_item_index < _current_equip_entries.size():
		equipment_footer_label.text = _equip_footer_text(_equip_item_index)


func _get_equipment_preview_slot_name() -> String:
	if _mode == "equip_item_list" and _selected_slot_name != "":
		return _selected_slot_name
	var slots: Array = _ps.get_equipment_slots() if _ps and _ps.has_method("get_equipment_slots") else []
	if _mode == "equip_slots" and _equip_slot_index >= 0 and _equip_slot_index < slots.size():
		return str(slots[_equip_slot_index])
	if _selected_slot_name != "":
		return _selected_slot_name
	if not slots.is_empty():
		return str(slots[0])
	return ""


func _rebuild_status_panel(member: Dictionary) -> void:
	var is_hero: bool = _ps != null and _ps.has_method("is_hero") and _ps.is_hero(_selected_member_index)
	var exp_to_next: int = _ps.xp_to_next_level() if is_hero else 0
	var current_xp: int = _ps.xp if is_hero else 0
	status_info_label.text = QuizRpgI18n.tf("pause.status_info", {"level": int(member.get("level", 1)), "xp": current_xp, "next": exp_to_next}, "LV {level}   Exp {xp}   Do następnego poziomu {next}")
	if _status_bar_rows.size() >= 2:
		_populate_bar_row(_status_bar_rows[0] as HBoxContainer, "HP", int(member.get("hp", 0)), int(member.get("max_hp", 1)))
		_populate_bar_row(_status_bar_rows[1] as HBoxContainer, "SP", int(member.get("sp", 0)), int(member.get("max_sp", 1)))
	var stat_names := ["ATK", "DEF", "MAT", "MDF", "AGI"]
	for i in range(mini(_status_stat_rows.size(), stat_names.size())):
		var value: int = _ps.get_member_total_stat(_selected_member_index, stat_names[i].to_lower()) if _ps and _ps.has_method("get_member_total_stat") else 0
		_set_simple_row(_status_stat_rows[i], stat_names[i] + ":", str(value))
	var equipment: Dictionary = member.get("equipment", {})
	for index: int in range(_status_equip_rows.size()):
		var slot_name: String = STATUS_EQUIP_SLOTS[index] if index < STATUS_EQUIP_SLOTS.size() else ""
		var row: Control = _status_equip_rows[index]
		row.visible = slot_name != ""
		if slot_name != "":
			var slot_label: String = _ps.get_equipment_label(slot_name) if _ps and _ps.has_method("get_equipment_label") else slot_name
			_set_simple_row(row, slot_label, _get_equipped_item_name(str(equipment.get(slot_name, ""))), false, true, _get_item_icon(str(equipment.get(slot_name, ""))))


func _rebuild_confirm_rows() -> void:
	if _confirm_rows.size() > 0:
		_set_simple_row(_confirm_rows[0], QuizRpgI18n.t("pause.confirm_main_menu", "M Do menu głównego"), "")
	if _confirm_rows.size() > 1:
		_set_simple_row(_confirm_rows[1], QuizRpgI18n.t("pause.confirm_quit", "Q Wyjście z gry"), "")
	if _confirm_rows.size() > 2:
		_set_simple_row(_confirm_rows[2], QuizRpgI18n.t("pause.confirm_cancel", "N Anuluj"), "")
	_refresh_confirm_rows()


func _refresh_confirm_rows() -> void:
	_set_row_selection(_confirm_rows, _confirm_index)


func _rebuild_save_slots() -> void:
	_save_slot_entries.clear()
	if _gm and _gm.has_method("get_save_slots_summary"):
		_save_slot_entries = _gm.get_save_slots_summary()
	_ensure_save_slot_row_capacity(_save_slot_entries.size())
	for index: int in range(_save_slot_rows.size()):
		var row: Control = _save_slot_rows[index]
		var has_entry: bool = index < _save_slot_entries.size()
		row.visible = has_entry
		if has_entry:
			_populate_save_slot_row(row, _save_slot_entries[index])
	if not _save_slot_entries.is_empty():
		_save_slot_index = clampi(_save_slot_index, 0, _save_slot_entries.size() - 1)
	_refresh_save_slot_rows()


func _refresh_save_slot_rows() -> void:
	_set_row_selection(_save_slot_rows, _save_slot_index)
	if _save_slot_index < 0 or _save_slot_index >= _save_slot_entries.size():
		save_footer_label.text = ""
		return
	var slot_entry: Dictionary = _save_slot_entries[_save_slot_index]
	if bool(slot_entry.get("exists", false)):
		save_footer_label.text = "%s\n%s\n%s" % [
			str(slot_entry.get("title", "")),
			str(slot_entry.get("subtitle", "")),
			str(slot_entry.get("detail", "")),
		]
	else:
		save_footer_label.text = QuizRpgI18n.t("pause.save_slot_empty_hint", "Pusty slot. Enter/Z zapisze aktualną grę do tego miejsca.")


func _populate_save_slot_row(row: Control, slot_entry: Dictionary) -> void:
	var left_text: String = str(slot_entry.get("slot_name", "Slot"))
	var right_text: String = ""
	if bool(slot_entry.get("exists", false)):
		left_text = "%s  %s" % [left_text, str(slot_entry.get("title", ""))]
		right_text = str(slot_entry.get("time_text", ""))
	else:
		left_text = "%s  Pusty slot" % left_text
	_set_simple_row(row, left_text, right_text)


func _save_to_selected_slot() -> void:
	if _is_in_combat():
		_show_toast(QuizRpgI18n.t("pause.cannot_save_in_combat", "Nie można zapisać gry w trakcie walki."))
		return
	if _save_slot_index < 0 or _save_slot_index >= _save_slot_entries.size():
		return
	if _gm and _gm.has_method("save_game") and _gm.save_game(_save_slot_index):
		_show_save_panel()
		_show_toast(QuizRpgI18n.tf("pause.saved_to_slot", {"slot": _save_slot_index + 1}, "Zapisano do slotu {slot}."))


func _add_save_slot() -> void:
	if _is_in_combat():
		_show_toast(QuizRpgI18n.t("pause.cannot_modify_slots_in_combat", "Nie można modyfikować slotów w trakcie walki."))
		return
	if _gm == null or not _gm.has_method("add_save_slot"):
		return
	_save_slot_index = int(_gm.add_save_slot())
	_show_save_panel()
	_show_toast(QuizRpgI18n.tf("pause.slot_added", {"slot": _save_slot_index + 1}, "Dodano slot {slot}."))


func _delete_selected_save_slot() -> void:
	if _is_in_combat():
		_show_toast(QuizRpgI18n.t("pause.cannot_modify_slots_in_combat", "Nie można modyfikować slotów w trakcie walki."))
		return
	if _gm == null or not _gm.has_method("delete_save_slot"):
		return
	if _gm.delete_save_slot(_save_slot_index):
		_save_slot_index = maxi(0, _save_slot_index - 1)
		_show_save_panel()
		_show_toast(QuizRpgI18n.t("pause.slot_deleted", "Usunięto slot."))
	else:
		_show_toast(QuizRpgI18n.t("pause.cannot_delete_slot", "Nie można usunąć tego slotu."))


func _populate_actor_header(target: HBoxContainer, member: Dictionary, show_bars: bool) -> void:
	var portrait: TextureRect = target.get_node("Portrait") as TextureRect
	var name_label: Label = target.get_node("InfoVBox/NameLabel") as Label
	var hp_row: HBoxContainer = target.get_node("InfoVBox/HPRow") as HBoxContainer
	var sp_row: HBoxContainer = target.get_node("InfoVBox/SPRow") as HBoxContainer
	var hp_progress: Range = hp_row.get_node("BarProgress") as Range
	var sp_progress: Range = sp_row.get_node("BarProgress") as Range
	portrait.texture = _portrait_for(member)
	name_label.text = "%s  LV %d%s" % [str(member.get("name", "Bohater")), int(member.get("level", 1)), _status_suffix(member)]
	_populate_bar_row(hp_row, "HP", int(member.get("hp", 0)), int(member.get("max_hp", 1)))
	_populate_bar_row(sp_row, "SP", int(member.get("sp", 0)), int(member.get("max_sp", 1)))
	var tp_row := target.get_node_or_null("InfoVBox/TPRow") as HBoxContainer  # tylko panel umiejętności
	if tp_row:
		_populate_bar_row(tp_row, "TP", int(member.get("tp", 0)), int(member.get("max_tp", 100)))
	if hp_progress:
		(hp_progress as Control).visible = show_bars
	if sp_progress:
		(sp_progress as Control).visible = show_bars


## Statusy członka po nazwie, np. „  [Zatrucie]” (resources/statuses/).
func _status_suffix(member: Dictionary) -> String:
	var names: Array[String] = []
	for sid in (member.get("statuses", {}) as Dictionary).keys():
		names.append(_ps.status_name(str(sid)) if _ps and _ps.has_method("status_name") else str(sid))
	return "" if names.is_empty() else "  [%s]" % ", ".join(names)


func _populate_party_row(row: Control, member: Dictionary) -> void:
	var portrait: TextureRect = row.get_node("Margin/ContentRow/Portrait") as TextureRect
	var name_label: Label = row.get_node("Margin/ContentRow/NameLabel") as Label
	var level_label: Label = row.get_node("Margin/ContentRow/LevelLabel") as Label
	var hp_row: HBoxContainer = row.get_node("Margin/ContentRow/HPRow") as HBoxContainer
	var sp_row: HBoxContainer = row.get_node("Margin/ContentRow/SPRow") as HBoxContainer
	portrait.texture = _portrait_for(member)
	name_label.text = str(member.get("name", "Bohater")) + _status_suffix(member)
	level_label.text = "LV %d" % int(member.get("level", 1))
	_populate_bar_row(hp_row, "HP", int(member.get("hp", 0)), int(member.get("max_hp", 1)))
	_populate_bar_row(sp_row, "SP", int(member.get("sp", 0)), int(member.get("max_sp", 1)))


## Miniaturka członka: portret postaci albo pierwsza klatka idle (QuizRpgPartyPortrait, portrait_head_only).
func _portrait_for(member: Dictionary) -> Texture2D:
	var hero: QuizRpgHeroData = _ps.hero_for_member(member) if _ps and _ps.has_method("hero_for_member") else null
	return QuizRpgPartyPortrait.for_member(member, hero, portrait_head_only)


## show_icon: wiersz rezerwuje po lewej kwadrat na ikonę przedmiotu (pusty, gdy icon == null), żeby nazwy w liście były wyrównane.
func _set_simple_row(row: Control, left_text: String, right_text: String, disabled: bool = false, show_icon: bool = false, icon: Texture2D = null) -> void:
	var left_label: Label = row.get_node("Margin/ContentRow/LeftLabel") as Label
	var right_label: Label = row.get_node("Margin/ContentRow/RightLabel") as Label
	left_label.text = left_text
	right_label.text = right_text
	row.set_meta("disabled", disabled)
	if show_icon:
		_ensure_row_icon(row).texture = icon


func _ensure_row_icon(row: Control) -> TextureRect:
	var content: Node = row.get_node("Margin/ContentRow")
	var icon_rect := content.get_node_or_null("ItemIcon") as TextureRect
	if icon_rect == null:
		icon_rect = TextureRect.new()
		icon_rect.name = "ItemIcon"
		icon_rect.custom_minimum_size = Vector2(ITEM_ICON_SIZE, ITEM_ICON_SIZE)
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(icon_rect)
		content.move_child(icon_rect, 0)
	return icon_rect


func _get_item_icon(item_id: String) -> Texture2D:
	if item_id == "":
		return null
	var inventory_service: Node = _get_inventory_service()
	if inventory_service == null or not inventory_service.has_method("get_item"):
		return null
	var item_data: QuizRpgItemData = inventory_service.call("get_item", item_id)
	return item_data.icon if item_data else null


func _set_row_selection(rows: Array[Control], selected_index: int) -> void:
	for index: int in range(rows.size()):
		var row: Control = rows[index]
		if not row.visible:
			continue
		var underline: CanvasItem = _ensure_row_selection_underline(row)
		var labels: Array = row.find_children("*", "Label", true, false)
		var is_selected: bool = index == selected_index
		# Przygaszone tylko pozostałe wiersze podczas wybierania; bez wyboru (-1, np. podgląd drużyny) — pełne
		# kolory (przygaszony jedyny wiersz wyglądał jak skutek suwaka jasności).
		var target_modulate: Color = Color.WHITE if is_selected or selected_index < 0 else Color(0.65, 0.65, 0.7)
		if bool(row.get_meta("disabled", false)):
			target_modulate = Color(0.55, 0.55, 0.6)
		for label_value: Variant in labels:
			var label: Label = label_value as Label
			label.self_modulate = target_modulate
		var textures: Array = row.find_children("*", "TextureRect", true, false)
		for texture_value: Variant in textures:
			var texture_rect: TextureRect = texture_value as TextureRect
			if texture_rect:
				texture_rect.self_modulate = target_modulate
		var progress_bars: Array = row.find_children("*", "Range", true, false)
		for progress_value: Variant in progress_bars:
			var progress_bar: Range = progress_value as Range
			if progress_bar:
				(progress_bar as Control).self_modulate = target_modulate
		# Zaznaczenie: styl „selected” motywu (QuizMenuItem) za wierszem — w motywie klasycznym linia pod
		# tekstem, w pikselowych podświetlony panel; dawna linia (ColorRect) zostaje ukryta.
		if underline:
			underline.visible = false
		var box: Panel = _ensure_row_selection_box(row)
		if box:
			if is_selected:
				box.add_theme_stylebox_override(&"panel", QuizTheme.theme().get_stylebox(&"selected", QuizTheme.MENU_ITEM))
			box.visible = is_selected


## Panel na całą szerokość wiersza (pod treścią) rysujący styl zaznaczenia z motywu.
func _ensure_row_selection_box(row: Control) -> Panel:
	var host: Control = _get_row_selection_underline(row).get_parent() as Control if _get_row_selection_underline(row) else null
	if host == null:
		return null
	var box := host.get_node_or_null("SelectionBox") as Panel
	if box == null:
		box = Panel.new()
		box.name = "SelectionBox"
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.visible = false
		host.add_child(box)
		host.move_child(box, 0)
	return box


func _hide_rows(rows: Array[Control]) -> void:
	for row: Control in rows:
		row.visible = false


func _get_visible_row_count(rows: Array[Control]) -> int:
	var count: int = 0
	for row: Control in rows:
		if row.visible:
			count += 1
	return count


func _collect_rows(container: Node) -> Array[Control]:
	var rows: Array[Control] = []
	if container == null:
		return rows
	for child: Node in container.get_children():
		if child is Control:
			rows.append(child as Control)
	return rows


func _ensure_party_row_capacity(members: Array[Dictionary]) -> void:
	if members.size() <= _party_rows.size() or _party_rows.is_empty():
		return
	var template: Control = _party_rows[0]
	for index: int in range(_party_rows.size(), members.size()):
		var new_row: Control = _duplicate_row(template)
		if new_row == null:
			continue
		new_row.name = "PartyRow%d" % index
		new_row.visible = false
		party_list_vbox.add_child(new_row)
		_bind_row_mouse(new_row, "party")
		_party_rows.append(new_row)
	_apply_party_rows_scaling(_party_rows)


func _ensure_save_slot_row_capacity(required_count: int) -> void:
	if required_count <= _save_slot_rows.size() or _save_slot_rows.is_empty():
		return
	var template: Control = _save_slot_rows[0]
	for index: int in range(_save_slot_rows.size(), required_count):
		var new_row: Control = _duplicate_row(template)
		if new_row == null:
			continue
		new_row.name = "SaveSlotRow%d" % index
		new_row.visible = false
		save_slots_vbox.add_child(new_row)
		_bind_row_mouse(new_row, "save_slot")
		_save_slot_rows.append(new_row)
	_apply_row_scaling(_save_slot_rows)


func _get_equipped_item_name(item_id: String) -> String:
	if item_id == "":
		return QuizRpgI18n.t("equip.empty_slot_name", "(puste)")
	var inventory_service: Node = _get_inventory_service()
	if inventory_service == null or not inventory_service.has_method("get_item"):
		return item_id
	var item_data: QuizRpgItemData = inventory_service.call("get_item", item_id)
	if item_data == null:
		return item_id
	return item_data.localized_name()


## Statystyki bazowe przedmiotu na liście (bez porównania): „ATK 10  DEF 2”.
func _get_equipment_base_text(entry: Dictionary) -> String:
	var parts: Array[String] = []
	for stat in ["atk", "def", "mat", "mdf", "agi"]:
		var v: int = int(entry.get(stat + "_bonus", 0))
		if v != 0:
			parts.append("%s %d" % [stat.to_upper(), v])
	return "  ".join(parts)


## Stopka listy do slotu: opis + porównanie z założonym (lista pokazuje same statystyki bazowe).
func _equip_footer_text(idx: int) -> String:
	if idx < 0 or idx >= _current_equip_entries.size():
		return ""
	var sel: Dictionary = _current_equip_entries[idx]
	var cmp := _get_equipment_delta_text(sel)
	var text := str(sel.get("description", ""))
	var item_data: QuizRpgItemData = _get_inventory_service().call("get_item", str(sel.get("item_id", ""))) if _get_inventory_service() and str(sel.get("item_id", "")) != "" else null
	if item_data and item_data.classes_text() != "":
		text += "
" + item_data.classes_text()
	if cmp != "" and not bool(sel.get("equipped", false)):
		text += "
" + QuizRpgI18n.tf("equip.compare", {"delta": cmp}, "Względem założonego: {delta}")
	return text


func _get_equipment_delta_text(entry: Dictionary) -> String:
	var member: Dictionary = _ps.get_party_member(_selected_member_index)
	var equipment: Dictionary = member.get("equipment", {})
	var current_item_id: String = str(equipment.get(_get_equipment_preview_slot_name(), ""))
	var parts: Array[String] = []
	for stat in ["atk", "def", "mat", "mdf", "agi"]:
		var delta: int = int(entry.get(stat + "_bonus", 0)) - _get_item_stat(current_item_id, stat + "_bonus")
		if delta != 0 or stat in ["atk", "def"]:
			parts.append("%s %s%d" % [stat.to_upper(), _delta_sign(delta), delta])
	return "  ".join(parts)


func _get_item_stat(item_id: String, stat_name: String) -> int:
	if item_id == "":
		return 0
	var inventory_service: Node = _get_inventory_service()
	if inventory_service == null or not inventory_service.has_method("get_item"):
		return 0
	var item_data: QuizRpgItemData = inventory_service.call("get_item", item_id)
	if item_data == null:
		return 0
	return int(item_data.get(stat_name))


func _delta_sign(value: int) -> String:
	if value >= 0:
		return "+"
	return ""


func _save_game() -> void:
	if _gm and _gm.has_method("save_game"):
		if _gm.save_game():
			_show_toast(QuizRpgI18n.t("pause.saved", "Zapisano."))
		else:
			_mode = "save_slots"
			_save_slot_index = 0
			_show_save_panel()
			_show_toast(QuizRpgI18n.t("pause.select_save_slot", "Wybierz slot zapisu."))


func _show_toast(text: String) -> void:
	_toast_reset_text = text
	toast_label.text = text
	var timer: SceneTreeTimer = get_tree().create_timer(1.5, true, false, true)
	await timer.timeout
	if toast_label.text == _toast_reset_text:
		toast_label.text = ""


func _on_player_data_changed() -> void:
	if not _paused:
		return
	match _mode:
		"left_menu":
			_show_default_party_panel()
		"items_list", "item_target_select":
			if _mode == "items_list":
				_show_items_panel()
			else:
				_show_party_select_panel(QuizRpgI18n.t("pause.party_select_item", "Wybierz postać dla przedmiotu"))
		"skills_party_select", "skills_list":
			if _mode == "skills_list":
				_show_skills_panel()
			else:
				_show_party_select_panel(QuizRpgI18n.t("pause.party_select_skill", "Wybierz postać dla umiejętności"))
		"equip_party_select", "equip_actions", "equip_slots", "equip_item_list":
			if _mode == "equip_party_select":
				_show_party_select_panel(QuizRpgI18n.t("pause.party_select_equip", "Wybierz postać do ekwipunku"))
			else:
				_show_equipment_panel()
		"status_party_select", "status_view":
			if _mode == "status_view":
				_show_status_panel()
			else:
				_show_party_select_panel(QuizRpgI18n.t("pause.party_select_status", "Wybierz postać do statusu"))
		"save_slots":
			_show_save_panel()
		"quest_log":
			_show_quest_panel()


## Punkty i seria (dawniej w HUD) — na dole lewego panelu.
func _refresh_score() -> void:
	if score_label == null:
		return
	score_label.visible = _ps != null
	if _ps:
		score_label.text = QuizRpgI18n.tf("pause.score_summary", {"points": int(_ps.points), "streak": int(_ps.streak), "gold": int(_ps.gold)}, "Punkty {points}\nSeria x{streak}\nDukaty {gold}")


func _on_player_hp_changed(_new_hp: int, _new_max_hp: int) -> void:
	_on_player_data_changed()


## Zwykłe menu: okna na cały ekran (margines 28 px); kompaktowe (opcja): wyśrodkowane, compact_width × compact_height ekranu.
func _apply_compact_layout() -> void:
	var main_row := pause_root.get_node_or_null("MainRow") as Control
	if main_row == null:
		return
	var margin_x := 28.0
	var margin_y := 28.0
	if QuizTheme.pause_ui_compact():
		var vp := UiLayerScale.screen_size(pause_root)
		margin_x = vp.x * (1.0 - compact_width) * 0.5
		margin_y = vp.y * (1.0 - compact_height) * 0.5
	main_row.offset_left = margin_x
	main_row.offset_right = -margin_x
	main_row.offset_top = margin_y
	main_row.offset_bottom = -margin_y


func _apply_scaling() -> void:
	context_title_label.add_theme_font_size_override("font_size", QuizTheme.snap(28))
	var title_label: Label = left_panel.get_node("Margin/LeftVBox/TitleLabel") as Label
	title_label.add_theme_font_size_override("font_size", QuizTheme.snap(26))
	toast_label.add_theme_font_size_override("font_size", QuizTheme.snap(18))
	score_label.add_theme_font_size_override("font_size", QuizTheme.snap(18))
	_apply_row_scaling(_menu_rows)
	_apply_row_scaling(_item_tab_rows)
	_apply_row_scaling(_item_rows)
	_apply_row_scaling(_skill_rows)
	_apply_row_scaling(_equip_action_rows)
	_apply_row_scaling(_equip_slot_rows)
	_apply_row_scaling(_equip_item_rows)
	_apply_row_scaling(_status_stat_rows)
	_apply_row_scaling(_status_equip_rows)
	_apply_row_scaling(_confirm_rows)
	_apply_row_scaling(_save_slot_rows)
	_apply_party_rows_scaling(_party_rows)
	_apply_bar_rows_scaling(_status_bar_rows)
	_apply_actor_header_scaling(skills_actor_header)
	_apply_actor_header_scaling(equipment_actor_header)
	_apply_actor_header_scaling(status_actor_header)


func _apply_row_scaling(rows: Array[Control]) -> void:
	for row: Control in rows:
		var margin: MarginContainer = row.get_node_or_null("Margin") as MarginContainer
		var content: HBoxContainer = row.get_node_or_null("Margin/ContentRow") as HBoxContainer
		var left_label: Label = row.get_node_or_null("Margin/ContentRow/LeftLabel") as Label
		var right_label: Label = row.get_node_or_null("Margin/ContentRow/RightLabel") as Label
		var underline: ColorRect = _ensure_row_selection_underline(row)
		if margin:
			margin.add_theme_constant_override("margin_left", 8)
			margin.add_theme_constant_override("margin_top", 6)
			margin.add_theme_constant_override("margin_right", 8)
			margin.add_theme_constant_override("margin_bottom", 6)
		if content:
			content.add_theme_constant_override("separation", 10)
		if left_label:
			left_label.add_theme_font_size_override("font_size", QuizTheme.snap(18))
		if right_label:
			right_label.add_theme_font_size_override("font_size", QuizTheme.snap(17))
		if underline:
			_configure_selection_underline(underline, row)


func _apply_party_rows_scaling(rows: Array[Control]) -> void:
	for row: Control in rows:
		var margin: MarginContainer = row.get_node("Margin") as MarginContainer
		var content: HBoxContainer = row.get_node("Margin/ContentRow") as HBoxContainer
		var portrait: TextureRect = row.get_node("Margin/ContentRow/Portrait") as TextureRect
		var name_label: Label = row.get_node("Margin/ContentRow/NameLabel") as Label
		var level_label: Label = row.get_node("Margin/ContentRow/LevelLabel") as Label
		var hp_row: HBoxContainer = row.get_node("Margin/ContentRow/HPRow") as HBoxContainer
		var sp_row: HBoxContainer = row.get_node("Margin/ContentRow/SPRow") as HBoxContainer
		var underline: ColorRect = _ensure_row_selection_underline(row)
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_top", 8)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_bottom", 8)
		content.add_theme_constant_override("separation", 12)
		portrait.custom_minimum_size = Vector2(64, 64)
		name_label.custom_minimum_size = Vector2(160, 0)
		level_label.custom_minimum_size = Vector2(70, 0)
		hp_row.custom_minimum_size = Vector2(220, 0)
		sp_row.custom_minimum_size = Vector2(220, 0)
		_apply_bar_row_scaling(hp_row)
		_apply_bar_row_scaling(sp_row)
		if underline:
			_configure_selection_underline(underline, row)


func _apply_bar_rows_scaling(rows: Array[Control]) -> void:
	for row: Control in rows:
		if row is HBoxContainer:
			_apply_bar_row_scaling(row as HBoxContainer)


func _apply_bar_row_scaling(row: HBoxContainer) -> void:
	var label: Label = row.get_node("BarLabel") as Label
	var value_label: Label = row.get_node("BarValue") as Label
	row.add_theme_constant_override("separation", 8)
	label.custom_minimum_size = Vector2(70, 0)
	value_label.custom_minimum_size = Vector2(90, 0)


func _configure_selection_underline(underline: ColorRect, row: Control) -> void:
	var thickness: int = 2
	var side_margin: int = 8
	underline.color = Color.WHITE
	underline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var underline_parent: Control = underline.get_parent() as Control
	if underline_parent and underline_parent != row:
		underline_parent.anchor_left = 0.0
		underline_parent.anchor_top = 0.0
		underline_parent.anchor_right = 1.0
		underline_parent.anchor_bottom = 1.0
		underline_parent.offset_left = 0.0
		underline_parent.offset_top = 0.0
		underline_parent.offset_right = 0.0
		underline_parent.offset_bottom = 0.0
		underline_parent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	underline.anchor_left = 0.0
	underline.anchor_top = 1.0
	underline.anchor_right = 1.0
	underline.anchor_bottom = 1.0
	underline.offset_left = float(side_margin)
	underline.offset_top = float(-thickness)
	underline.offset_right = float(-side_margin)
	underline.offset_bottom = 0.0
	underline.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _ensure_row_selection_underline(row: Control) -> ColorRect:
	var underline: ColorRect = _get_row_selection_underline(row) as ColorRect
	if underline:
		return underline
	var underline_host: Control = row.get_node_or_null("Control") as Control
	if underline_host == null:
		underline_host = Control.new()
		underline_host.name = "SelectionOverlay"
		underline_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		underline_host.anchor_left = 0.0
		underline_host.anchor_top = 0.0
		underline_host.anchor_right = 1.0
		underline_host.anchor_bottom = 1.0
		underline_host.offset_left = 0.0
		underline_host.offset_top = 0.0
		underline_host.offset_right = 0.0
		underline_host.offset_bottom = 0.0
		row.add_child(underline_host)
		row.move_child(underline_host, 0)
		if row.owner:
			underline_host.owner = row.owner
	underline = ColorRect.new()
	underline.name = "SelectionUnderline"
	underline.visible = false
	underline_host.add_child(underline)
	if row.owner:
		underline.owner = row.owner
	return underline


func _get_row_selection_underline(row: Control) -> CanvasItem:
	var direct: CanvasItem = row.get_node_or_null("SelectionUnderline") as CanvasItem
	if direct:
		return direct
	return row.find_child("SelectionUnderline", true, false) as CanvasItem


func _apply_actor_header_scaling(header: HBoxContainer) -> void:
	var portrait: TextureRect = header.get_node("Portrait") as TextureRect
	var info_box: VBoxContainer = header.get_node("InfoVBox") as VBoxContainer
	var name_label: Label = header.get_node("InfoVBox/NameLabel") as Label
	var hp_row: HBoxContainer = header.get_node("InfoVBox/HPRow") as HBoxContainer
	var sp_row: HBoxContainer = header.get_node("InfoVBox/SPRow") as HBoxContainer
	header.add_theme_constant_override("separation", 12)
	portrait.custom_minimum_size = Vector2(128, 128)
	info_box.add_theme_constant_override("separation", 6)
	name_label.add_theme_font_size_override("font_size", QuizTheme.snap(22))
	_apply_bar_row_scaling(hp_row)
	_apply_bar_row_scaling(sp_row)
	var tp_row := header.get_node_or_null("InfoVBox/TPRow") as HBoxContainer
	if tp_row:
		_apply_bar_row_scaling(tp_row)


func _populate_bar_row(row: HBoxContainer, label_text: String, value: int, max_value: int) -> void:
	var label: Label = row.get_node("BarLabel") as Label
	var progress_bar: Range = row.get_node("BarProgress") as Range
	var value_label: Label = row.get_node("BarValue") as Label
	var safe_max: int = maxi(max_value, 1)
	label.text = label_text
	if progress_bar:
		(progress_bar as Control).visible = true
		progress_bar.max_value = safe_max
		progress_bar.value = clampi(value, 0, safe_max)
	value_label.text = "%d/%d" % [value, max_value]


func _get_inventory_service() -> Node:
	var core_manager: Node = get_node_or_null("/root/CoreManager")
	if core_manager and core_manager.has_method("get_singleton"):
		var service: Variant = core_manager.call("get_singleton", "InventoryService")
		if service is Node:
			return service
	return get_node_or_null("/root/InventoryService")


func _is_accept(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or event.is_action_pressed("menu_confirm")


func _is_cancel(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_cancel")


func _is_nav_up(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_up") or event.is_action_pressed("move_up")


func _is_nav_down(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_down") or event.is_action_pressed("move_down")


func _is_nav_left(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_left") or event.is_action_pressed("move_left")


func _is_nav_right(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_right") or event.is_action_pressed("move_right")


func _is_prev_tab(event: InputEvent) -> bool:
	return event.is_action_pressed("tab_prev")


func _is_next_tab(event: InputEvent) -> bool:
	return event.is_action_pressed("tab_next")
