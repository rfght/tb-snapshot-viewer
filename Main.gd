extends Control

const MAX_SEARCH_RESULTS: int = 300
const FAVORITES_PATH: String = "user://favorites.json"
const DOUBLE_TAP_MAX_SEC: float = 0.38
const DOUBLE_TAP_MAX_DIST: float = 28.0

enum TypeFilter { ALL, DIRS, ARCHIVES, FILES }

onready var file_list = get_node_or_null("VBox/FileList")
onready var search_box = get_node_or_null("VBox/TopBar/SearchBox")
onready var clear_btn = get_node_or_null("VBox/TopBar/ClearBtn")
onready var back_btn = get_node_or_null("VBox/TopBar/BackBtn")
onready var path_label = get_node_or_null("VBox/PathLabel")
onready var status = get_node_or_null("VBox/StatusLabel")

var all_paths = PoolStringArray()
var _searchable_paths = [] # {"raw": String, "lower": String}
var filtered = []
var _total_matches: int = 0
var current_dir: String = ""
var dir_contents = {}
var _search_timer: Timer

var _type_filter: int = TypeFilter.ALL
var _search_in_current_dir: bool = false
# Элемент избранного: {"path": String, "is_dir": bool}
var _favorites = []
var _showing_favorites_view: bool = false

# Для надёжного двойного тапа на телефоне
var _last_tap_idx: int = -1
var _last_tap_time: float = -10.0
var _last_tap_pos: Vector2 = Vector2.ZERO
var _touch_down_pos: Vector2 = Vector2.ZERO
var _touch_moved: bool = false

# Шрифты и палитра
var _font_data: DynamicFontData
var _list_font: DynamicFont
var _ui_font: DynamicFont
var _small_font: DynamicFont
var _btn_normal: StyleBoxFlat
var _btn_hover: StyleBoxFlat
var _btn_active: StyleBoxFlat
var _empty_focus: StyleBoxEmpty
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
var _filter_btn: Button
var _more_btn: Button

var _crumb_panel: PanelContainer
var _crumb_scroll: ScrollContainer
var _crumb_box: HBoxContainer
var _crumb_count_label: Label

var _filter_popup: PanelContainer
var _filter_buttons := {}
var _scope_btn: Button

var _more_popup: PanelContainer
var _more_fav_view_btn: Button
var _more_add_current_btn: Button
var _more_clear_favs_btn: Button

func _ready():
	OS.set_screen_orientation(OS.SCREEN_ORIENTATION_PORTRAIT)
	print("--- ЗАПУСК ПРИЛОЖЕНИЯ ---")
	
	if file_list == null:
		printerr("ОШИБКА: Узел 'VBox/FileList' не найден!")
		return
	if search_box == null or clear_btn == null or back_btn == null or path_label == null or status == null:
		printerr("ОШИБКА: Один из узлов в TopBar или VBox не найден!")
		return
	
	_build_clean_ui()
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
	file_list.connect("gui_input", self, "_on_file_list_gui_input")
	connect("resized", self, "_on_root_resized")
	
	_load_snapshot("res://structure.json")

func _build_clean_ui():
	var vbox = $VBox
	var top_bar = $VBox/TopBar
	
	_filter_btn = Button.new()
	_filter_btn.name = "FilterBtn"
	_filter_btn.text = "Фильтры"
	_filter_btn.toggle_mode = true
	_filter_btn.connect("pressed", self, "_on_toggle_filter_popup")
	
	_more_btn = Button.new()
	_more_btn.name = "MoreBtn"
	_more_btn.text = "•••"
	_more_btn.flat = true
	_more_btn.toggle_mode = true
	_more_btn.connect("pressed", self, "_on_toggle_more_popup")
	
	var clear_idx: int = clear_btn.get_index()
	top_bar.add_child(_filter_btn)
	top_bar.move_child(_filter_btn, clear_idx)
	top_bar.add_child(_more_btn)
	
	# Окошко фильтров (скрыто по умолчанию)
	_filter_popup = PanelContainer.new()
	_filter_popup.name = "FilterPopup"
	_filter_popup.visible = false
	_filter_popup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var f_vbox = VBoxContainer.new()
	f_vbox.add_constant_override("separation", 6)
	
	var f_row = HBoxContainer.new()
	f_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f_row.add_constant_override("separation", 6)
	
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
		f_row.add_child(b)
		_filter_buttons[t_id] = b
	
	var f_bottom = HBoxContainer.new()
	f_bottom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f_bottom.add_constant_override("separation", 6)
	
	var f_hint = Label.new()
	f_hint.text = "Область поиска:"
	f_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f_hint.valign = Label.VALIGN_CENTER
	
	_scope_btn = Button.new()
	_scope_btn.text = "Везде"
	_scope_btn.connect("pressed", self, "_on_toggle_scope")
	
	f_bottom.add_child(f_hint)
	f_bottom.add_child(_scope_btn)
	
	f_vbox.add_child(f_row)
	f_vbox.add_child(f_bottom)
	_filter_popup.add_child(f_vbox)
	
	# Меню "•••" (скрыто по умолчанию)
	_more_popup = PanelContainer.new()
	_more_popup.name = "MorePopup"
	_more_popup.visible = false
	_more_popup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var m_vbox = VBoxContainer.new()
	m_vbox.add_constant_override("separation", 6)
	
	_more_fav_view_btn = Button.new()
	_more_fav_view_btn.text = "★ Избранное (0)"
	_more_fav_view_btn.connect("pressed", self, "_on_toggle_favorites_view")
	
	_more_add_current_btn = Button.new()
	_more_add_current_btn.text = "+ Добавить текущую папку в избранное"
	_more_add_current_btn.connect("pressed", self, "_on_toggle_current_dir_favorite")
	
	_more_clear_favs_btn = Button.new()
	_more_clear_favs_btn.text = "Очистить все закладки"
	_more_clear_favs_btn.connect("pressed", self, "_on_clear_favorites")
	
	m_vbox.add_child(_more_fav_view_btn)
	m_vbox.add_child(_more_add_current_btn)
	m_vbox.add_child(_more_clear_favs_btn)
	_more_popup.add_child(m_vbox)
	
	# Кликабельные крошки пути вместо PathLabel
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
	
	var path_idx: int = path_label.get_index()
	vbox.add_child(_filter_popup)
	vbox.move_child(_filter_popup, path_idx)
	vbox.add_child(_more_popup)
	vbox.move_child(_more_popup, path_idx + 1)
	vbox.add_child(_crumb_panel)
	vbox.move_child(_crumb_panel, path_idx + 2)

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
	file_list.set_custom_minimum_size(Vector2(0, 200))
	file_list.focus_mode = Control.FOCUS_NONE
	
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
		
		path_label.add_font_override("font", _ui_font)
		back_btn.add_font_override("font", _ui_font)
		clear_btn.add_font_override("font", _ui_font)
		_filter_btn.add_font_override("font", _ui_font)
		_more_btn.add_font_override("font", _ui_font)
		
		status.add_font_override("font", _small_font)
		_crumb_count_label.add_font_override("font", _small_font)
		_scope_btn.add_font_override("font", _small_font)
		_more_fav_view_btn.add_font_override("font", _small_font)
		_more_add_current_btn.add_font_override("font", _small_font)
		_more_clear_favs_btn.add_font_override("font", _small_font)
		
		for b in _filter_buttons.values():
			b.add_font_override("font", _small_font)
		
		_apply_font_recursive(_filter_popup, _small_font)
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

func _apply_font_recursive(node: Node, f: Font):
	if node is Label or node is Button:
		node.add_font_override("font", f)
	for c in node.get_children():
		_apply_font_recursive(c, f)

func _on_root_resized():
	_apply_responsive_sizes()
	if file_list != null and file_list.get_item_count() > 0:
		_refresh_list()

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
		_ui_font.size = int(round(13.5 * scale))
	if _small_font != null:
		_small_font.size = int(round(12.5 * scale))
	
	var top_h: int = int(round(42.0 * scale))
	var small_h: int = int(round(34.0 * scale))
	
	$VBox/TopBar.set_custom_minimum_size(Vector2(0, top_h))
	search_box.set_custom_minimum_size(Vector2(60, top_h))
	back_btn.set_custom_minimum_size(Vector2(int(round(66.0 * scale)), top_h))
	_filter_btn.set_custom_minimum_size(Vector2(int(round(74.0 * scale)), top_h))
	clear_btn.set_custom_minimum_size(Vector2(int(round(42.0 * scale)) if w < 380.0 else int(round(80.0 * scale)), top_h))
	clear_btn.text = "✕" if w < 380.0 else "Очистить"
	_more_btn.set_custom_minimum_size(Vector2(int(round(34.0 * scale)), top_h))
	
	_crumb_panel.set_custom_minimum_size(Vector2(0, small_h))
	status.set_custom_minimum_size(Vector2(0, int(round(32.0 * scale))))
	
	for b in _filter_buttons.values():
		b.set_custom_minimum_size(Vector2(0, small_h))
	_scope_btn.set_custom_minimum_size(Vector2(int(round(92.0 * scale)), small_h))
	_more_fav_view_btn.set_custom_minimum_size(Vector2(0, small_h))
	_more_add_current_btn.set_custom_minimum_size(Vector2(0, small_h))
	_more_clear_favs_btn.set_custom_minimum_size(Vector2(0, small_h))
	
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
	_empty_focus = StyleBoxEmpty.new()
	
	var bg_style = StyleBoxFlat.new()
	bg_style.bg_color = bg_color
	var bg_panel = Panel.new()
	bg_panel.add_stylebox_override("panel", bg_style)
	bg_panel.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	bg_panel.show_behind_parent = true
	add_child(bg_panel)
	move_child(bg_panel, 0)
	
	var input_normal = _make_box(_surface_color, _border_color, 9, 1, 10, 6)
	var input_focus = _make_box(_elevated_color, _accent_color, 9, 1, 10, 6)
	search_box.add_stylebox_override("normal", input_normal)
	search_box.add_stylebox_override("focus", input_focus)
	search_box.add_color_override("font_color", _text_color)
	search_box.add_color_override("font_color_placeholder", _muted_text)
	search_box.add_color_override("cursor_color", _accent_color)
	
	_btn_normal = _make_box(_surface_color, _border_color, 9, 1, 8, 6)
	_btn_hover = _make_box(_elevated_color, _border_color, 9, 1, 8, 6)
	_btn_active = _make_box(_selected_bg, _border_color, 9, 1, 8, 6)
	
	for btn in [back_btn, clear_btn]:
		_style_button(btn, false)
	_style_button(_filter_btn, _filter_popup.visible or _type_filter != TypeFilter.ALL or _search_in_current_dir)
	_style_more_button(_more_popup.visible or _showing_favorites_view)
	
	_filter_popup.add_stylebox_override("panel", _make_box(_surface_color, _border_color, 10, 1, 8, 8))
	_more_popup.add_stylebox_override("panel", _make_box(_surface_color, _border_color, 10, 1, 8, 8))
	
	for child in _filter_popup.get_children():
		_color_labels_recursive(child, _muted_text)
	
	for b in _filter_buttons.values():
		_style_button(b, b.pressed)
	_style_button(_scope_btn, _search_in_current_dir)
	_style_button(_more_fav_view_btn, _showing_favorites_view)
	_style_button(_more_add_current_btn, _is_favorite(current_dir, true))
	_style_button(_more_clear_favs_btn, false)
	
	_crumb_panel.add_stylebox_override("panel", _make_box(_surface_color, _border_color, 9, 1, 10, 4))
	_crumb_count_label.add_color_override("font_color", _muted_text)
	
	var list_bg = _make_box(_surface_color, _border_color, 11, 1, 6, 6)
	var list_item_selected = _make_box(_selected_bg, _border_color, 7, 1, 10, 8)
	var list_cursor = _make_box(_elevated_color, _border_color, 7, 1, 10, 8)
	
	file_list.add_stylebox_override("bg", list_bg)
	file_list.add_stylebox_override("bg_focus", list_bg)
	file_list.add_stylebox_override("selected", list_item_selected)
	file_list.add_stylebox_override("selected_focus", list_item_selected)
	file_list.add_stylebox_override("cursor", list_cursor)
	file_list.add_stylebox_override("cursor_unfocused", list_cursor)
	file_list.add_color_override("font_color", _text_color)
	file_list.add_color_override("font_color_selected", Color("#FFFFFF"))
	file_list.add_color_override("guide_color", Color(0, 0, 0, 0))
	file_list.add_constant_override("vseparation", 6)
	file_list.add_constant_override("hseparation", 8)
	
	var status_box = _make_box(_surface_color, _border_color, 9, 1, 12, 5)
	status.add_stylebox_override("normal", status_box)
	status.add_color_override("font_color", _muted_text)
	status.valign = Label.VALIGN_CENTER

func _color_labels_recursive(node: Node, col: Color):
	if node is Label:
		node.add_color_override("font_color", col)
	for c in node.get_children():
		_color_labels_recursive(c, col)

func _style_button(btn: Button, active: bool):
	if btn == null or _btn_normal == null:
		return
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_stylebox_override("normal", _btn_active if active else _btn_normal)
	btn.add_stylebox_override("hover", _btn_hover)
	btn.add_stylebox_override("pressed", _btn_active)
	btn.add_stylebox_override("focus", _empty_focus)
	btn.add_color_override("font_color", Color("#FFFFFF") if active else _text_color)
	btn.add_color_override("font_color_hover", Color("#FFFFFF"))
	btn.add_color_override("font_color_pressed", Color("#FFFFFF"))

func _style_more_button(active: bool):
	if _more_btn == null:
		return
	_more_btn.flat = true
	_more_btn.focus_mode = Control.FOCUS_NONE
	_more_btn.add_stylebox_override("normal", _empty_focus)
	_more_btn.add_stylebox_override("hover", _empty_focus)
	_more_btn.add_stylebox_override("pressed", _empty_focus)
	_more_btn.add_stylebox_override("focus", _empty_focus)
	_more_btn.add_color_override("font_color", _accent_color if active else _text_color)
	_more_btn.add_color_override("font_color_hover", _accent_color)
	_more_btn.add_color_override("font_color_pressed", _accent_color)

func _on_toggle_filter_popup():
	_filter_btn.release_focus()
	_filter_popup.visible = _filter_btn.pressed
	if _filter_popup.visible:
		_more_popup.visible = false
		_more_btn.pressed = false
	_style_button(_filter_btn, _filter_popup.visible or _type_filter != TypeFilter.ALL or _search_in_current_dir)
	_style_more_button(_more_popup.visible or _showing_favorites_view)

func _on_toggle_more_popup():
	_more_btn.release_focus()
	_more_popup.visible = _more_btn.pressed
	if _more_popup.visible:
		_filter_popup.visible = false
		_filter_btn.pressed = false
	_refresh_more_menu_labels()
	_style_more_button(_more_popup.visible or _showing_favorites_view)
	_style_button(_filter_btn, _filter_popup.visible or _type_filter != TypeFilter.ALL or _search_in_current_dir)

func _refresh_breadcrumbs(visible_count: int, is_searching: bool):
	for child in _crumb_box.get_children():
		child.queue_free()
	
	if _showing_favorites_view:
		var fav_lbl = Label.new()
		fav_lbl.text = "★ Избранное"
		fav_lbl.valign = Label.VALIGN_CENTER
		if _ui_font != null:
			fav_lbl.add_font_override("font", _ui_font)
		fav_lbl.add_color_override("font_color", _gold_color)
		_crumb_box.add_child(fav_lbl)
		_crumb_count_label.text = "%d эл." % visible_count
		return
	
	var root_btn = Button.new()
	root_btn.text = "/"
	root_btn.flat = true
	root_btn.focus_mode = Control.FOCUS_NONE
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
			part_btn.focus_mode = Control.FOCUS_NONE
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
	_showing_favorites_view = false
	current_dir = target_dir
	_search_timer.stop()
	if search_box.text != "":
		search_box.text = ""
	filtered = []
	_total_matches = 0
	_refresh_more_menu_labels()
	_refresh_list()
	status.text = "Папка: /" + current_dir

func _on_filter_selected(t_id: int):
	_type_filter = t_id
	for k in _filter_buttons.keys():
		var b = _filter_buttons[k]
		b.release_focus()
		b.pressed = (k == _type_filter)
		_style_button(b, k == _type_filter)
	_style_button(_filter_btn, _filter_popup.visible or _type_filter != TypeFilter.ALL or _search_in_current_dir)
	
	if not _showing_favorites_view:
		if search_box.text.strip_edges() != "":
			_execute_search()
		else:
			_refresh_list()

func _on_toggle_scope():
	_scope_btn.release_focus()
	_search_in_current_dir = not _search_in_current_dir
	_scope_btn.text = "В папке" if _search_in_current_dir else "Везде"
	_style_button(_scope_btn, _search_in_current_dir)
	_style_button(_filter_btn, _filter_popup.visible or _type_filter != TypeFilter.ALL or _search_in_current_dir)
	if not _showing_favorites_view and search_box.text.strip_edges() != "":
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

# --- ИЗБРАННОЕ (ПАПКИ И ФАЙЛЫ) ---
func _find_favorite_index(target_path: String, is_dir: bool) -> int:
	for i in range(_favorites.size()):
		var entry = _favorites[i]
		if typeof(entry) == TYPE_DICTIONARY:
			if entry.get("path", "") == target_path and bool(entry.get("is_dir", false)) == is_dir:
				return i
	return -1

func _is_favorite(target_path: String, is_dir: bool) -> bool:
	return _find_favorite_index(target_path, is_dir) != -1

func _load_favorites():
	_favorites = []
	var f = File.new()
	if f.file_exists(FAVORITES_PATH) and f.open(FAVORITES_PATH, File.READ) == OK:
		var parsed = JSON.parse(f.get_as_text())
		f.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_ARRAY:
			for item in parsed.result:
				if typeof(item) == TYPE_DICTIONARY and item.has("path"):
					var p: String = str(item["path"])
					var d: bool = bool(item.get("is_dir", p.ends_with("/")))
					if not _is_favorite(p, d):
						_favorites.append({"path": p, "is_dir": d})
				elif typeof(item) == TYPE_STRING:
					if not _is_favorite(item, true):
						_favorites.append({"path": item, "is_dir": true})
	_refresh_more_menu_labels()

func _save_favorites():
	var f = File.new()
	if f.open(FAVORITES_PATH, File.WRITE) == OK:
		f.store_string(JSON.print(_favorites))
		f.close()

func _refresh_more_menu_labels():
	_more_fav_view_btn.text = ("← Назад к каталогу" if _showing_favorites_view else "★ Избранное (%d)" % _favorites.size())
	var in_favs: bool = _is_favorite(current_dir, true)
	_more_add_current_btn.text = ("✓ Текущая папка в избранном (убрать)" if in_favs else "+ Добавить текущую папку в избранное")
	_style_button(_more_fav_view_btn, _showing_favorites_view)
	_style_button(_more_add_current_btn, in_favs)
	_style_more_button(_more_popup.visible or _showing_favorites_view)

func _toggle_favorite_item(target_path: String, is_dir: bool):
	var idx: int = _find_favorite_index(target_path, is_dir)
	var kind_name: String = "папка" if is_dir else "файл"
	var display_p: String = "/" + target_path.trim_prefix("/")
	if idx != -1:
		_favorites.remove(idx)
		status.text = "Убрано из избранного (%s): %s" % [kind_name, display_p]
	else:
		_favorites.append({"path": target_path, "is_dir": is_dir})
		status.text = "Добавлено в избранное (%s): %s" % [kind_name, display_p]
	_save_favorites()
	_refresh_more_menu_labels()
	_refresh_list()

func _on_toggle_current_dir_favorite():
	_more_add_current_btn.release_focus()
	_toggle_favorite_item(current_dir, true)
	_more_popup.visible = false
	_more_btn.pressed = false
	_style_more_button(_showing_favorites_view)

func _on_toggle_favorites_view():
	_more_fav_view_btn.release_focus()
	_showing_favorites_view = not _showing_favorites_view
	_more_popup.visible = false
	_more_btn.pressed = false
	_refresh_more_menu_labels()
	_refresh_list()
	status.text = ("Избранное: 2x тап — открыть/копировать, тап по - — убрать" if _showing_favorites_view else "Папка: /" + current_dir)

func _on_clear_favorites():
	_more_clear_favs_btn.release_focus()
	_favorites.clear()
	_save_favorites()
	_more_popup.visible = false
	_more_btn.pressed = false
	_refresh_more_menu_labels()
	_refresh_list()
	status.text = "Закладки очищены"

func _on_clear():
	clear_btn.release_focus()
	_search_timer.stop()
	search_box.text = ""
	filtered = []
	_total_matches = 0
	_refresh_list()
	if not _showing_favorites_view:
		status.text = "Загружено: %d путей" % all_paths.size()

func _on_back():
	back_btn.release_focus()
	if _showing_favorites_view:
		_showing_favorites_view = false
		_refresh_more_menu_labels()
		_refresh_list()
		status.text = "Папка: /" + current_dir
		return
	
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
	_refresh_more_menu_labels()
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
	_refresh_more_menu_labels()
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

func _format_right_aligned_row(left_text: String, right_marker: String) -> String:
	if _list_font == null:
		return left_text + "   " + right_marker
	var avail_w: float = max(120.0, file_list.rect_size.x - 42.0)
	var left_w: float = _list_font.get_string_size(left_text).x
	var marker_w: float = _list_font.get_string_size(right_marker).x
	var space_w: float = max(4.0, _list_font.get_string_size(" ").x)
	var gap_w: float = avail_w - left_w - marker_w
	var spaces: int = int(floor(gap_w / space_w))
	if spaces < 2:
		spaces = 2
	var pad: String = ""
	for _i in range(spaces):
		pad += " "
	return left_text + pad + right_marker

func _refresh_list():
	_last_tap_idx = -1
	file_list.clear()
	
	if _showing_favorites_view:
		_refresh_breadcrumbs(_favorites.size(), false)
		for entry in _favorites:
			var f_path: String = str(entry.get("path", ""))
			var f_is_dir: bool = bool(entry.get("is_dir", false))
			var icon: String = "📁  " if f_is_dir else ("📦  " if (f_path.ends_with(".dvpl") or f_path.ends_with(".pak")) else "📄  ")
			var col: Color = _folder_color if f_is_dir else (_gold_color if (f_path.ends_with(".dvpl") or f_path.ends_with(".pak")) else _text_color)
			var disp_path: String = "/" if f_path == "" else "/" + f_path
			var line: String = _format_right_aligned_row(icon + disp_path, "-")
			file_list.add_item(line)
			var idx: int = file_list.get_item_count() - 1
			file_list.set_item_metadata(idx, {
				"kind": "fav",
				"path": f_path,
				"is_dir": f_is_dir
			})
			file_list.set_item_custom_fg_color(idx, col)
		return
	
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
		var full_target: String
		if is_dir:
			full_target = item_name.trim_prefix("/") if is_searching else current_dir + item_name
		else:
			full_target = item_name if is_searching else current_dir + item_name
		
		var is_saved: bool = _is_favorite(full_target, is_dir)
		var marker: String = "-" if is_saved else "+"
		
		var icon: String = "📄  "
		var col: Color = _text_color
		if is_dir:
			icon = "📁  "
			col = _folder_color
		elif item_name.ends_with(".dvpl") or item_name.ends_with(".pak"):
			icon = "📦  "
			col = _gold_color
		
		var line: String = _format_right_aligned_row(icon + item_name, marker)
		file_list.add_item(line)
		var idx: int = file_list.get_item_count() - 1
		file_list.set_item_metadata(idx, {
			"kind": "entry",
			"item_name": item_name,
			"was_searching": is_searching,
			"fav_path": full_target,
			"is_dir": is_dir
		})
		file_list.set_item_custom_fg_color(idx, col)

func _sort_items(a: String, b: String):
	var a_is_dir: bool = a.ends_with("/")
	var b_is_dir: bool = b.ends_with("/")
	if a_is_dir and not b_is_dir:
		return true
	if not a_is_dir and b_is_dir:
		return false
	return a.nocasecmp_to(b) < 0

func _handle_list_tap(local_pos: Vector2, force_activate: bool = false):
	var idx: int = file_list.get_item_at_position(local_pos, true)
	if idx < 0:
		return
	
	# Тап по правому краю (+ / -) — добавить/убрать из избранного
	if not force_activate and local_pos.x >= file_list.rect_size.x - 56.0:
		var meta = file_list.get_item_metadata(idx)
		if typeof(meta) == TYPE_DICTIONARY:
			if meta.get("kind") == "fav":
				_toggle_favorite_item(str(meta.get("path", "")), bool(meta.get("is_dir", false)))
				return
			elif meta.get("kind") == "entry":
				_toggle_favorite_item(str(meta.get("fav_path", "")), bool(meta.get("is_dir", false)))
				return
	
	file_list.select(idx, true)
	var now_sec: float = OS.get_ticks_msec() / 1000.0
	var is_double_tap: bool = force_activate or (
		idx == _last_tap_idx and
		(now_sec - _last_tap_time) <= DOUBLE_TAP_MAX_SEC and
		local_pos.distance_to(_last_tap_pos) <= DOUBLE_TAP_MAX_DIST
	)
	
	if is_double_tap:
		_last_tap_idx = -1
		_last_tap_time = -10.0
		_on_item_activated(idx)
	else:
		_last_tap_idx = idx
		_last_tap_time = now_sec
		_last_tap_pos = local_pos

func _on_file_list_gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		_handle_list_tap(event.position, event.doubleclick)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touch_down_pos = event.position
			_touch_moved = false
		else:
			if not _touch_moved and event.position.distance_to(_touch_down_pos) <= DOUBLE_TAP_MAX_DIST:
				_handle_list_tap(event.position, false)
	elif event is InputEventScreenDrag:
		if event.position.distance_to(_touch_down_pos) > DOUBLE_TAP_MAX_DIST:
			_touch_moved = true

func _on_item_activated(index: int):
	var meta = file_list.get_item_metadata(index)
	if typeof(meta) != TYPE_DICTIONARY:
		return
	
	if meta.get("kind") == "fav":
		var f_path: String = str(meta.get("path", ""))
		var f_is_dir: bool = bool(meta.get("is_dir", false))
		if f_is_dir:
			current_dir = f_path
			_showing_favorites_view = false
			_refresh_more_menu_labels()
			_refresh_list()
			status.text = "Папка: /" + current_dir
		else:
			OS.clipboard = f_path
			status.text = "Скопировано: " + f_path
		return
	
	var item_name: String = str(meta.get("item_name", ""))
	var was_searching: bool = bool(meta.get("was_searching", false))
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
		_refresh_more_menu_labels()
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
			_refresh_more_menu_labels()
			_refresh_list()
			status.text = "Скопировано и открыта папка: /" + current_dir
		else:
			status.text = "Скопировано: " + full_path

func _on_search(_new_text: String):
	if _showing_favorites_view:
		_showing_favorites_view = false
		_refresh_more_menu_labels()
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
