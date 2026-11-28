extends Control

onready var tree: Tree = $VBox/FileTree
onready var search_box: LineEdit = $VBox/TopBar/SearchBox
onready var clear_btn: Button = $VBox/TopBar/ClearBtn
onready var status: Label = $VBox/StatusLabel

var all_paths = PoolStringArray()
var filtered = PoolStringArray()

func _ready():
	# --- ПРИНУДИТЕЛЬНЫЕ РАЗМЕРЫ ИЗ КОДА ---
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	
	var vbox = $VBox
	vbox.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	
	var topbar = $VBox/TopBar
	topbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# ---------------------------------------

	# --- НАСТРОЙКИ КАК В ПРОВОДНИКЕ ---
	tree.hide_root = true        # Скрываем невидимый корень, чтобы верхние папки были в начале списка
	tree.select_mode = Tree.SELECT_ROW # Выделяем строку целиком, а не только текст
	tree.column_titles_visible = false # Убираем заголовок колонки
	tree.allow_reselect = true
	tree.connect("item_mouse_selected", self, "_on_item_mouse_selected")
	# ---------------------------------------

	clear_btn.connect("pressed", self, "_on_clear")
	search_box.connect("text_changed", self, "_on_search")
	
	# ВАЖНО: Убедись, что путь правильный!
	_load_snapshot("res://structure.json")

func _on_clear():
	search_box.text = ""

func _load_snapshot(path: String):
	if not File.new().file_exists(path):
		status.text = "Не найден: " + path
		return
	
	var f = File.new()
	var err = f.open(path, File.READ) 
	if err != OK:
		status.text = "Ошибка открытия: " + str(err)
		return
		
	var text = f.get_as_text()
	f.close()
	
	var parsed = JSON.parse(text)
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY or not parsed.result.has("paths"):
		status.text = "Плохой формат JSON"
		return
		
	all_paths = PoolStringArray(parsed.result["paths"])
	filtered = all_paths
	_rebuild_tree()
	status.text = "Загружено: %d путей" % all_paths.size()

func _on_search(t: String):
	t = t.strip_edges().to_lower()
	if t == "":
		filtered = all_paths
	else:
		var out = PoolStringArray()
		for p in all_paths:
			if p.to_lower().find(t) != -1:
				out.append(p)
		filtered = out
	_rebuild_tree()

func _rebuild_tree():
	tree.clear()
	var root = tree.create_item()
	var nodes = {"": root}
	var count = 0
	for p in filtered:
		var parts = p.split("/", false)
		var cur_path = ""
		var parent = root
		var is_dir_last = p.ends_with("/")
		for i in range(parts.size()):
			var part = parts[i]
			cur_path = part if cur_path == "" else cur_path + "/" + part
			var is_dir = is_dir_last and i == parts.size() - 1
			if not nodes.has(cur_path):
				var item = tree.create_item(parent)
				item.set_text(0, part + ("/" if is_dir else ""))
				item.set_metadata(0, cur_path)
				
				# Закрываем папки по умолчанию
				item.collapsed = true 
				
				nodes[cur_path] = item
			parent = nodes[cur_path]
		count += 1
	status.text = "Показано: %d / %d" % [count, all_paths.size()]

# Копирование пути по правому клику мыши
func _on_item_mouse_selected(pos, mouse_button_index):
	if mouse_button_index == BUTTON_RIGHT: # Проверяем, что нажата именно правая кнопка
		var item = tree.get_selected()
		if item:
			var path = item.get_metadata(0)
			if path != "":
				OS.clipboard = path
				status.text = "Скопировано в буфер: " + path
