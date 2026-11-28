extends Control

const MAX_SEARCH_RESULTS: int = 300
const FAVORITES_PATH: String = "user://favorites.json"

enum TypeFilter { ALL, DIRS, ARCHIVES, FILES }

onready var file_list = get_node_or_null("VBox/FileList")
onready var search_box = get_node_or_null("VBox/TopBar/SearchBox")
onready var clear_btn = get_node_or_null("VBox/TopBar/ClearBtn")
onready var back_btn = get_node_or_null("VBox/TopBar/BackBtn")
onready var path_label = get_node_or_null("VBox/PathLabel")
onready var status = get_node_or_null("VBox/StatusLabel")

var all_paths = PoolStringArray()
var _searchable_paths = [] # Массив словарей: {"raw": String, "lower": String}
var filtered = []
var _total_matches: int = 0
var current_dir = ""
var dir_contents = {}
var _search_timer: Timer

var _type_filter: int = TypeFilter.ALL
var _search_in_current_dir: bool = false
var _favorites = []

# Шрифты и стили
var _font_data: DynamicFontData
var _list_font: DynamicFont
var _ui_font: DynamicFont
var _small_font: DynamicFont
var _btn_normal: StyleBoxFlat
var _btn_hover: StyleBoxFlat
var _btn_active: StyleBoxFlat
var _surface_color: Color = Color("#161A22")
var _elevated_color: Color = Color("#202633")
var _border_color: Color = Color("#283040")
var _accent_color: Color = Color("#6396FF")
var _selected_bg: Color = Color("#233558")
var _text_color: Color = Color("#E8EDF5")
var _muted_text: Color = Color("#8E99AD")
var _folder_color: Color = Color("#7CB0FF")
var _gold_color: Color = Color("#F5C97B")

# Динамические UI-элементы
var _crumb_panel: PanelContainer
var _crumb_scroll: ScrollContainer
var _crumb_box: HBoxContainer
var _crumb_count_label: Label

var _controls_box: VBoxContainer
var _filter_row: HBoxContainer
var _action_row: HBoxContainer
var _filter_buttons := {}
var _scope_btn: Button
var _fav_add_btn: Button
var _fav_toggle_btn: Button

var _fav_panel: PanelContainer
var _fav_title_label: Label
var _fav_remove_btn: Button
var _fav_list: ItemList

func _ready():
	OS.set_screen_orientation(OS.SCREEN_ORIENTATION_PORTRAIT)
	print("--- ЗАПУСК ПРИЛОЖЕНИЯ (ПОРТРЕТНЫЙ РЕЖИМ) ---")
	
	if file_list == null:
		printerr("ОШИБКА: Узел 'VBox/FileList' не найден!")
		return
	if search_box == null or clear_btn == null or back_btn == null or path_label == null or status == null:
		printerr("ОШИБКА: Один из узлов в TopBar или VBox не найден!")
		return
	
	_build_extra_ui()
	_setup_layout()
	
	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.wait_time = 0.08
	_search_timer.connect("timeout", self, "_execute_search")
	add_child(_search_timer)
	
	_init_fonts()
	_apply_modern_theme()
	_apply_responsive_sizes()
	_load_favorites()
	
	clear_btn.connect("pressed", self, "_on_clear")
	back_btn.connect("pressed", self, "_on_back")
	search_box.connect("text_changed", self, "_on_search")
	file_list.connect("item_activated", self, "_on_item_activated")
	connect("resized", self, "_apply_responsive_sizes")
	
	_load_snapshot("res://structure.json")

func _build_extra_ui():
	path_label.visible = false
	
	_crumb_panel = PanelContainer.new()
	_crumb_panel.name = "CrumbBar"
	_crumb_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var crumb_hbox = HBoxContainer.new()
	crumb_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crumb_hbox.add_constant_override("separation", 4)
	
	_crumb_scroll = ScrollContainer.new()
	_crumb_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crumb_scroll.scroll_vertical_enabled = false
	
	_crumb_box = HBoxContainer.new()
	_crumb_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_crumb_box.add_constant_override("separation", 2)
	_crumb_scroll.add_child(_crumb_box)
	
	_crumb_count_label = Label.new()
	_crumb_count_label.valign = Label.VALIGN_CENTER
	
	crumb_hbox.add_child(_crumb_scroll)
	crumb_hbox.add_child(_crumb_count_label)
	_crumb_panel.add_child(crumb_hbox)
	
	var vbox = $VBox
	var path_idx: int = path_label.get_index()
	vbox.add_child(_crumb_panel)
	vbox.move_child(_crumb_panel, path_idx)
	
	_controls_box = VBoxContainer.new()
	_controls_box.name = "ControlsBox"
	_controls_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_box.add_constant_override("separation", 6)
	
	_filter_row = HBoxContainer.new()
	_filter_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_row.add_constant_override("separation", 6)
	
	var filter_defs = [
		[TypeFilter.ALL, "Все"],
		[TypeFilter.DIRS, "Папки"],
		[TypeFilter.ARCHIVES, "Архивы"],
		[TypeFilter.FILES, "Файлы"]
	]
	for entry in filter_defs:
		var t_id: int = entry[0]
		var t_label: String = entry[1]
		var b = Button.new()
		b.text = t_label
		b.toggle_mode = true
		b.pressed = (t_id == _type_filter)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.connect("pressed", self, "_on_filter_selected", [t_id])
		_filter_row.add_child(b)
		_filter_buttons[t_id] = b
	
	_action_row = HBoxContainer.new()
	_action_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_row.add_constant_override("separation", 6)
	
	_scope_btn = Button.new()
	_scope_btn.text = "Поиск: Везде"
	_scope_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope_btn.connect("pressed", self, "_on_toggle_scope")
	
	_fav_add_btn = Button.new()
	_fav_add_btn.text = "☆ В закладки"
	_fav_add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fav_add_btn.connect("pressed", self, "_on_toggle_current_favorite")
	
	_fav_toggle_btn = Button.new()
	_fav_toggle_btn.text = "★ Закладки (0)"
	_fav_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fav_toggle_btn.connect("pressed", self, "_on_toggle_fav_panel")
	
	_action_row.add_child(_scope_btn)
	_action_row.add_child(_fav_add_btn)
	_action_row.add_child(_fav_toggle_btn)
	
	_controls_box.add_child(_filter_row)
	_controls_box.add_child(_action_row)
	
	var file_idx: int = file_list.get_index()
	vbox.add_child(_controls_box)
	vbox.move_child(_controls_box, file_idx)
	
	_fav_panel = PanelContainer.new()
	_fav_panel.name = "FavoritesPanel"
	_fav_panel.visible = false
	_fav_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fav_panel.set_custom_minimum_size(Vector2(0, 150))
	
	var fav_vbox = VBoxContainer.new()
	fav_vbox.add_constant_override("separation", 6)
	
	var fav_header = HBoxContainer.new()
	fav_header.add_constant_override("separation", 6)
	
	_fav_title_label = Label.new()
	_fav_title_label.text = "Закладки (двойной тап — открыть)"
	_fav_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fav_title_label.clip_text = true
	
	_fav_remove_btn = Button.new()
	_fav_remove_btn.text = "Удалить"
	_fav_remove_btn.connect("pressed", self, "_on_remove_selected_favorite")
	
	fav_header.add_child(_fav_title_label)
	fav_header.add_child(_fav_remove_btn)
	
	_fav_list = ItemList.new()
	_fav_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fav_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fav_list.connect("item_activated", self, "_on_favorite_activated")
	
	fav_vbox.add_child(fav_header)
	fav_vbox.add_child(_fav_list)
	_fav_panel.add_child(fav_vbox)
	
	vbox.add_child(_fav_panel)
	vbox.move_child(_fav_panel, file_idx + 1)

func _setup_layout():
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	
	$VBox.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	$VBox.add_constant_override("separation", 8)
	
	if $VBox/TopBar.has_constant("separation") or $VBox/TopBar is BoxContainer:
		$VBox/TopBar.add_constant_override("separation", 6)
	
	$VBox/TopBar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_box.placeholder_text = "Поиск..."
	
	file_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	file_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_list.set_custom_minimum_size(Vector2(0, 180))
	
	status.clip_text = true
	
	back_btn.text = "Назад"
	clear_btn.text = "Очистить"

func _init_fonts():
	var font_path: String = "res://Opel Sans Bold.ttf"
	if File.new().file_exists(font_path):
		_font_data = DynamicFontData.new()
		_font_data.font_path = font_path
		
		_list_font = DynamicFont.new()
		_list_font.font_data = _font_data
		_list_font.use_filter = true
		
		_ui_font = DynamicFont.new()
		_ui_font.font_data = _font_data
		_ui_font.use_filter = true
		
		_small_font = DynamicFont.new()
		_small_font.font_data = _font_data
		_small_font.use_filter = true
		
		search_box.add_font_override("font", _list_font)
		search_box.add_font_override("placeholder_font", _list_font)
		file_list.add_font_override("font", _list_font)
		_fav_list.add_font_override("font", _list_font)
		
		path_label.add_font_override("font", _ui_font)
		back_btn.add_font_override("font", _ui_font)
		clear_btn.add_font_override("font", _ui_font)
		
		status.add_font_override("font", _small_font)
		_crumb_count_label.add_font_override("font", _small_font)
		_scope_btn.add_font_override("font", _small_font)
		_fav_add_btn.add_font_override("font", _small_font)
		_fav_toggle_btn.add_font_override("font", _small_font)
		_fav_title_label.add_font_override("font", _small_font)
		_fav_remove_btn.add_font_override("font", _small_font)
		
		for b in _filter_buttons.values():
			b.add_font_override("font", _small_font)
		
		print("Шрифт Opel Sans Bold успешно загружен.")
	else:
		print("ВНИМАНИЕ: Файл шрифта 'res://Opel Sans Bold.ttf' не найден в корне проекта!")

	var arrow_path: String = "res://Arrows.ttf"
	if File.new().file_exists(arrow_path):
		var arrow_data = DynamicFontData.new()
		arrow_data.font_path = arrow_path
		var arrow_font = DynamicFont.new()
		arrow_font.font_data = arrow_data
		arrow_font.size = 20
		print("Шрифт Arrows успешно загружен.")

func _apply_responsive_sizes():
	var w: float = rect_size.x
	if w <= 1.0:
		w = get_viewport().size.x
	
	var is_narrow: bool = w < 540.0
	var pad_x: int = 10 if is_narrow else 20
	var pad_y: int = 10 if is_narrow else 16
	
	$VBox.margin_left = pad_x
	$VBox.margin_right = -pad_x
	$VBox.margin_top = pad_y
	$VBox.margin_bottom = -pad_y
	
	var scale: float = clamp(w / 412.0, 0.9, 1.35)
	if _list_font != null:
		_list_font.size = int(round(16.0 * scale))
	if _ui_font != null:
		_ui_font.size = int(round(14.0 * scale))
	if _small_font != null:
		_small_font.size = int(round(12.5 * scale))
	
	var top_h: int = int(round(44.0 * scale))
	var small_h: int = int(round(34.0 * scale))
	
	$VBox/TopBar.set_custom_minimum_size(Vector2(0, top_h))
	search_box.set_custom_minimum_size(Vector2(80, top_h))
	back_btn.set_custom_minimum_size(Vector2(int(round(74.0 * scale)), top_h))
	clear_btn.set_custom_minimum_size(Vector2(int(round(88.0 * scale)), top_h))
	
	_crumb_panel.set_custom_minimum_size(Vector2(0, small_h))
	status.set_custom_minimum_size(Vector2(0, int(round(32.0 * scale))))
	
	for b in _filter_buttons.values():
		b.set_custom_minimum_size(Vector2(0, small_h))
	
	_scope_btn.set_custom_minimum_size(Vector2(0, small_h))
	_fav_add_btn.set_custom_minimum_size(Vector2(0, small_h))
	_fav_toggle_btn.set_custom_minimum_size(Vector2(0, small_h))
	_fav_remove_btn.set_custom_minimum_size(Vector2(int(round(82.0 * scale)), int(round(30.0 * scale))))
	
	var very_narrow: bool = w < 360.0
	if very_narrow:
		_scope_btn.text = "В папке" if _search_in_current_dir else "Везде"
		_fav_add_btn.text = "★ Есть" if _favorites.has(current_dir) else "☆ +"
		_fav_toggle_btn.text = "★ (%d)" % _favorites.size()
	else:
		_scope_btn.text = "В папке" if _search_in_current_dir else "Везде"
		_fav_add_btn.text = "★ В закладках" if _favorites.has(current_dir) else "☆ В закладки"
		_fav_toggle_btn.text = "★ Закладки (%d)" % _favorites.size()
	
	_refresh_breadcrumbs_fonts()

func _refresh_breadcrumbs_fonts():
	if _crumb_box == null:
		return
	for child in _crumb_box.get_children():
		if child is Button and _ui_font != null:
			child.add_font_override("font", _ui_font)
		elif child is Label and _small_font != null:
			child.add_font_override("font", _small_font)

func _make_box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 8, border_px: int = 0, mx: int = 10, my: int = 6) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	if border_px > 0:
		box.border_width_left = border_px
		box.border_width_right = border_px
		box.border_width_top = border_px
		box.border_width_bottom = border_px
		box.border_color = border
	box.content_margin_left = mx
	box.content_margin_right = mx
	box.content_margin_top = my
	box.content_margin_bottom = my
	return box

func _apply_modern_theme():
	if file_list == null or search_box == null:
		return
	
	var bg_color: Color = Color("#0D1015")
	
	var bg_style = StyleBoxFlat.new()
	bg_style.bg_color = bg_color
	var bg_panel = Panel.new()
	bg_panel.add_stylebox_override("panel", bg_style)
	bg_panel.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	bg_panel.show_behind_parent = true
	add_child(bg_panel)
	move_child(bg_panel, 0)
	
	var input_normal = _make_box(_surface_color, _border_color, 9, 1, 12, 6)
	var input_focus = _make_box(_elevated_color, _accent_color, 9, 1, 12, 6)
	search_box.add_stylebox_override("normal", input_normal)
	search_box.add_stylebox_override("focus", input_focus)
	search_box.add_color_override("font_color", _text_color)
	search_box.add_color_override("font_color_placeholder", _muted_text)
	search_box.add_color_override("cursor_color", _accent_color)
	
	_btn_normal = _make_box(_surface_color, _border_color, 9, 1, 8, 6)
	_btn_hover = _make_box(_elevated_color, _accent_color, 9, 1, 8, 6)
	_btn_active = _make_box(_selected_bg, _accent_color, 9, 1, 8, 6)
	
	for btn in [back_btn, clear_btn]:
		_style_button(btn, false)
	
	_crumb_panel.add_stylebox_override("panel", _make_box(_surface_color, _border_color, 9, 1, 10, 4))
	_crumb_count_label.add_color_override("font_color", _muted_text)
	_fav_title_label.add_color_override("font_color", _text_color)
	
	for b in _filter_buttons.values():
		_style_button(b, b.pressed)
	
	_style_button(_scope_btn, _search_in_current_dir)
	_style_button(_fav_add_btn, false)
	_style_button(_fav_toggle_btn, _fav_panel.visible)
	_style_button(_fav_remove_btn, false)
	
	_fav_panel.add_stylebox_override("panel", _make_box(_surface_color, _accent_color, 10, 1, 8, 8))
	
	var list_bg = _make_box(_surface_color, _border_color, 11, 1, 6, 6)
	var list_item_selected = _make_box(_selected_bg, _accent_color, 7, 1, 10, 8)
	var list_cursor = _make_box(_elevated_color, _border_color, 7, 1, 10, 8)
	
	for lst in [file_list, _fav_list]:
		lst.add_stylebox_override("bg", list_bg)
		lst.add_stylebox_override("bg_focus", list_bg)
		lst.add_stylebox_override("selected", list_item_selected)
		lst.add_stylebox_override("selected_focus", list_item_selected)
		lst.add_stylebox_override("cursor", list_cursor)
		lst.add_stylebox_override("cursor_unfocused", list_cursor)
		lst.add_color_override("font_color", _text_color)
		lst.add_color_override("font_color_selected", Color("#FFFFFF"))
		lst.add_color_override("guide_color", Color(0, 0, 0, 0))
		lst.add_constant_override("vseparation", 6)
		lst.add_constant_override("hseparation", 8)
	
	var status_box = _make_box(_surface_color, _border_color, 9, 1, 12, 5)
	status.add_stylebox_override("normal", status_box)
	status.add_color_override("font_color", _muted_text)
	status.valign = Label.VALIGN_CENTER

func _style_button(btn: Button, active: bool):
	if btn == null or _btn_normal == null:
		return
	btn.add_stylebox_override("normal", _btn_active if active else _btn_normal)
	btn.add_stylebox_override("hover", _btn_hover)
	btn.add_stylebox_override("pressed", _btn_active)
	btn.add_stylebox_override("focus", _btn_hover)
	btn.add_color_override("font_color", Color("#FFFFFF") if active else _text_color)
	btn.add_color_override("font_color_hover", Color("#FFFFFF"))
	btn.add_color_override("font_color_pressed", Color("#FFFFFF"))

func _refresh_breadcrumbs(visible_count: int, is_searching: bool):
	for child in _crumb_box.get_children():
		child.queue_free()
	
	var root_btn = Button.new()
	root_btn.text = "/"
	root_btn.flat = true
	root_btn.set_custom_minimum_size(Vector2(0, 26))
	if _ui_font != null:
		root_btn.add_font_override("font", _ui_font)
	root_btn.add_color_override("font_color", _folder_color)
	root_btn.add_color_override("font_color_hover", Color("#FFFFFF"))
	root_btn.connect("pressed", self, "_on_crumb_clicked", [""])
	_crumb_box.add_child(root_btn)
	
	var clean_dir: String = current_dir.trim_suffix("/")
	if clean_dir != "":
		var parts = clean_dir.split("/", false)
		var acc: String = ""
		for i in range(parts.size()):
			var sep = Label.new()
			sep.text = "›"
			sep.valign = Label.VALIGN_CENTER
			if _small_font != null:
				sep.add_font_override("font", _small_font)
			sep.add_color_override("font_color", _muted_text)
			_crumb_box.add_child(sep)
			
			acc += parts[i] + "/"
			var target_dir: String = acc
			var part_btn = Button.new()
			part_btn.text = parts[i]
			part_btn.flat = true
			part_btn.set_custom_minimum_size(Vector2(0, 26))
			if _ui_font != null:
				part_btn.add_font_override("font", _ui_font)
			var is_last: bool = (i == parts.size() - 1)
			part_btn.add_color_override("font_color", _text_color if is_last else _folder_color)
			part_btn.add_color_override("font_color_hover", Color("#FFFFFF"))
			part_btn.connect("pressed", self, "_on_crumb_clicked", [target_dir])
			_crumb_box.add_child(part_btn)
	
	if is_searching:
		var scope_tag: String = "в папке" if _search_in_current_dir else "везде"
		_crumb_count_label.text = "%s • %d" % [scope_tag, visible_count]
	else:
		_crumb_count_label.text = "%d эл." % visible_count

func _on_crumb_clicked(target_dir: String):
	current_dir = target_dir
	_search_timer.stop()
	if search_box.text != "":
		search_box.text = ""
	filtered = []
	_total_matches = 0
	_update_fav_button_state()
	_refresh_list()
	status.text = "Папка: /" + current_dir

func _on_filter_selected(t_id: int):
	_type_filter = t_id
	for k in _filter_buttons.keys():
		var b = _filter_buttons[k]
		b.pressed = (k == _type_filter)
		_style_button(b, k == _type_filter)
	
	if search_box.text.strip_edges() != "":
		_execute_search()
	else:
		_refresh_list()

func _on_toggle_scope():
	_search_in_current_dir = not _search_in_current_dir
	_style_button(_scope_btn, _search_in_current_dir)
	_apply_responsive_sizes()
	if search_box.text.strip_edges() != "":
		_execute_search()

func _matches_type_filter(item_name: String) -> bool:
	var is_dir: bool = item_name.ends_with("/")
	var is_archive: bool = (not is_dir) and (item_name.ends_with(".dvpl") or item_name.ends_with(".pak"))
	var is_file: bool = (not is_dir) and (not is_archive)
	
	match _type_filter:
		TypeFilter.DIRS:
			return is_dir
		TypeFilter.ARCHIVES:
			return is_archive
		TypeFilter.FILES:
			return is_file
		_:
			return true

# --- ИЗБРАННОЕ ---
func _load_favorites():
	_favorites = []
	var f = File.new()
	if not f.file_exists(FAVORITES_PATH):
		_refresh_favorites_ui()
		return
	if f.open(FAVORITES_PATH, File.READ) == OK:
		var parsed = JSON.parse(f.get_as_text())
		f.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_ARRAY:
			for p in parsed.result:
				if typeof(p) == TYPE_STRING and not _favorites.has(p):
					_favorites.append(p)
	_refresh_favorites_ui()

func _save_favorites():
	var f = File.new()
	if f.open(FAVORITES_PATH, File.WRITE) == OK:
		f.store_string(JSON.print(_favorites))
		f.close()

func _refresh_favorites_ui():
	_fav_list.clear()
	for fav_path in _favorites:
		var label: String = "/" if fav_path == "" else "/" + fav_path
		_fav_list.add_item("★  " + label)
		var idx: int = _fav_list.get_item_count() - 1
		_fav_list.set_item_metadata(idx, fav_path)
		_fav_list.set_item_custom_fg_color(idx, _gold_color)
	_update_fav_button_state()

func _update_fav_button_state():
	var is_fav: bool = _favorites.has(current_dir)
	_style_button(_fav_add_btn, is_fav)
	var w: float = rect_size.x if rect_size.x > 1.0 else get_viewport().size.x
	if w < 360.0:
		_fav_add_btn.text = "★ Есть" if is_fav else "☆ +"
		_fav_toggle_btn.text = "★ (%d)" % _favorites.size()
	else:
		_fav_add_btn.text = "★ В закладках" if is_fav else "☆ В закладки"
		_fav_toggle_btn.text = "★ Закладки (%d)" % _favorites.size()

func _on_toggle_current_favorite():
	if _favorites.has(current_dir):
		_favorites.erase(current_dir)
		status.text = "Убрано из закладок: /" + current_dir
	else:
		_favorites.append(current_dir)
		status.text = "Добавлено в закладки: /" + current_dir
	_save_favorites()
	_refresh_favorites_ui()

func _on_toggle_fav_panel():
	_fav_panel.visible = not _fav_panel.visible
	_style_button(_fav_toggle_btn, _fav_panel.visible)

func _on_favorite_activated(index: int):
	var fav_path = _fav_list.get_item_metadata(index)
	if fav_path == null:
		return
	current_dir = fav_path
	_fav_panel.visible = false
	_style_button(_fav_toggle_btn, false)
	_search_timer.stop()
	if search_box.text != "":
		search_box.text = ""
	filtered = []
	_total_matches = 0
	_update_fav_button_state()
	_refresh_list()
	status.text = "Закладка: /" + current_dir

func _on_remove_selected_favorite():
	var selected = _fav_list.get_selected_items()
	if selected.size() == 0:
		return
	var fav_path = _fav_list.get_item_metadata(selected[0])
	if fav_path != null and _favorites.has(fav_path):
		_favorites.erase(fav_path)
		_save_favorites()
		_refresh_favorites_ui()
		status.text = "Удалено из закладок: /" + fav_path

func _on_clear():
	_search_timer.stop()
	search_box.text = ""
	filtered = []
	_total_matches = 0
	_refresh_list()
	status.text = "Загружено: %d путей" % all_paths.size()

func _on_back():
	if current_dir == "":
		return
	
	var dir_no_slash: String = current_dir.trim_suffix("/")
	var parts = dir_no_slash.split("/", false)
	if parts.size() > 0:
		parts.remove(parts.size() - 1)
	
	current_dir = "/".join(parts)
	if current_dir != "":
		current_dir += "/"
	
	print("Возврат назад в папку: ", current_dir)
	_update_fav_button_state()
	_refresh_list()

func _load_snapshot(path: String):
	print("Загрузка файла: ", path)
	if not File.new().file_exists(path):
		status.text = "Не найден: " + path
		printerr("ОШИБКА: Файл не найден по пути: ", path)
		return
	
	var f = File.new()
	var err: int = f.open(path, File.READ) 
	if err != OK:
		status.text = "Ошибка открытия: " + str(err)
		printerr("ОШИБКА: Не удалось открыть файл. Код ошибки: ", err)
		return
		
	var text: String = f.get_as_text()
	f.close()
	
	var parsed = JSON.parse(text)
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY or not parsed.result.has("paths"):
		status.text = "Плохой формат JSON"
		printerr("ОШИБКА: JSON не прошел валидацию. Ошибка: ", parsed.error)
		return
		
	all_paths = PoolStringArray(parsed.result["paths"])
	print("Успешно загружено путей: ", all_paths.size())
	
	_build_search_index()
	_build_directory_cache()
	_update_fav_button_state()
	_refresh_list()
	status.text = "Загружено: %d путей" % all_paths.size()

func _build_search_index():
	_searchable_paths.clear()
	_searchable_paths.resize(all_paths.size())
	var idx: int = 0
	for p in all_paths:
		if p.begins_with(".") or p.find("/.") != -1:
			continue
		_searchable_paths[idx] = {
			"raw": p,
			"lower": p.to_lower()
		}
		idx += 1
	_searchable_paths.resize(idx)

func _build_directory_cache():
	dir_contents.clear()
	dir_contents[""] = []
	
	for p in all_paths:
		if p.begins_with(".") or p.find("/.") != -1:
			continue
			
		var parts = p.split("/", false)
		if parts.size() == 0:
			continue
		
		var current_path: String = ""
		var is_path_dir: bool = p.ends_with("/")
		
		for i in range(parts.size()):
			var part: String = parts[i]
			var is_last: bool = (i == parts.size() - 1)
			
			var this_is_dir: bool = (not is_last) or is_path_dir
			var parent_path: String = current_path
			
			if current_path == "":
				current_path = part + ("/" if this_is_dir else "")
			else:
				current_path = current_path + part + ("/" if this_is_dir else "")
			
			if not dir_contents.has(current_path):
				dir_contents[current_path] = []
			
			if dir_contents.has(parent_path):
				var item_name: String = part + ("/" if this_is_dir else "")
				if not dir_contents[parent_path].has(item_name):
					dir_contents[parent_path].append(item_name)
					
	print("Кэш построен. Всего ключей: ", dir_contents.size())

func _get_parent_dir(full_path: String) -> String:
	var clean: String = full_path.trim_prefix("/").trim_suffix("/")
	var last_slash: int = clean.rfind("/")
	if last_slash == -1:
		return ""
	return clean.substr(0, last_slash + 1)

func _refresh_list():
	file_list.clear()
	
	var is_searching: bool = search_box.text.strip_edges() != ""
	var raw_items = []
	if is_searching:
		raw_items = filtered.duplicate()
	else:
		if dir_contents.has(current_dir):
			raw_items = dir_contents[current_dir].duplicate()
		else:
			printerr("ВНИМАНИЕ: Папка '", current_dir, "' отсутствует в кэше!")
			raw_items = []
	
	var items = []
	for item_name in raw_items:
		if _matches_type_filter(item_name):
			items.append(item_name)
	
	items.sort_custom(self, "_sort_items")
	_refresh_breadcrumbs(items.size(), is_searching)
	
	for item_name in items:
		var is_dir: bool = item_name.ends_with("/")
		var display_name: String = item_name
		
		if is_dir:
			display_name = "📁  " + display_name
		else:
			if item_name.ends_with(".dvpl") or item_name.ends_with(".pak"):
				display_name = "📦  " + display_name
			else:
				display_name = "📄  " + display_name
				
		file_list.add_item(display_name)
		var idx: int = file_list.get_item_count() - 1
		file_list.set_item_metadata(idx, item_name)
		
		if is_dir:
			file_list.set_item_custom_fg_color(idx, _folder_color)
		elif item_name.ends_with(".dvpl") or item_name.ends_with(".pak"):
			file_list.set_item_custom_fg_color(idx, _gold_color)
		else:
			file_list.set_item_custom_fg_color(idx, _text_color)

func _sort_items(a: String, b: String):
	var a_is_dir: bool = a.ends_with("/")
	var b_is_dir: bool = b.ends_with("/")
	if a_is_dir and not b_is_dir:
		return true
	if not a_is_dir and b_is_dir:
		return false
	return a.nocasecmp_to(b) < 0

func _on_item_activated(index: int):
	var item_name = file_list.get_item_metadata(index)
	if item_name == null:
		printerr("ОШИБКА: У элемента нет метаданных!")
		return
		
	var was_searching: bool = search_box.text.strip_edges() != ""
	var is_dir: bool = item_name.ends_with("/")
	
	if is_dir:
		if was_searching:
			current_dir = item_name.trim_prefix("/")
		else:
			current_dir = current_dir + item_name
		
		_search_timer.stop()
		search_box.text = ""
		filtered = []
		_total_matches = 0
		print("Открываем папку: ", current_dir)
		_update_fav_button_state()
		_refresh_list()
		status.text = "Папка: /" + current_dir
	else:
		var full_path: String = item_name if was_searching else current_dir + item_name
		OS.clipboard = full_path
		print("Нажат файл: ", full_path)
		
		if was_searching:
			var parent_dir: String = _get_parent_dir(full_path)
			current_dir = parent_dir
			_search_timer.stop()
			search_box.text = ""
			filtered = []
			_total_matches = 0
			_update_fav_button_state()
			_refresh_list()
			status.text = "Скопировано и открыта папка: /" + current_dir
		else:
			status.text = "Скопировано: " + full_path

func _on_search(_new_text: String):
	_search_timer.start()

func _execute_search():
	var t: String = search_box.text.strip_edges().to_lower()
	if t == "":
		filtered = []
		_total_matches = 0
		_refresh_list()
		status.text = "Загружено: %d путей" % all_paths.size()
		return
		
	filtered = []
	_total_matches = 0
	var scope_prefix: String = current_dir if _search_in_current_dir else ""
	
	for entry in _searchable_paths:
		var raw_path: String = entry["raw"]
		if scope_prefix != "" and not raw_path.begins_with(scope_prefix):
			continue
		if not _matches_type_filter(raw_path):
			continue
		if entry["lower"].find(t) != -1:
			_total_matches += 1
			if filtered.size() < MAX_SEARCH_RESULTS:
				filtered.append(raw_path)
	
	if _total_matches > MAX_SEARCH_RESULTS:
		status.text = "Найдено: %d (показано %d)" % [_total_matches, MAX_SEARCH_RESULTS]
	else:
		status.text = "Найдено: %d" % _total_matches
	
	_refresh_list()
