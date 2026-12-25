## 独立联机地图选择页，使用原版六张背景而非新绘制地图。
extends Control

## 确认 [param choice] 房间地图选项。
signal confirmed(choice: int)
## 返回当前房间，不更改选项。
signal cancelled
## 公共地图表。
const MAPS := preload("res://scripts/multiplayer/resources/lan_map_catalog.gd")
## 原有菜单纸面背景。
const PAPER := preload("res://assets/image/ui/ui_level/Challenge_Background.jpg")
## 原有大厅按钮语义色。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 纸面正文颜色。
const INK := Color("#51301b")
## 本地候选选项。
var _selected := MAPS.DEFAULT
## 六张地图的选中框。
var _frames: Dictionary[int, Panel] = {}
## 当前选择与地图机制提示。
var _description: Label
## 随机选项按钮。
var _random: Button


## 一次构建全部地图缩略图及底部操作。
func build() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	_picture(self, PAPER, Rect2(0, 0, 1066, 600), false)
	_label(self, "选择对战地图", Rect2(0, 18, 1066, 59), 32, Color("#fff1ae"))
	for id: int in MAPS.IDS:
		var rect := Rect2(139 + (id % 3) * 266, 106 + floori(id / 3.0) * 170, 256, 160) # 两行三列对称布局。
		_build_card(id, rect)
	_description = _label(self, "", Rect2(115, 447, 836, 50), 18, INK)
	_random = _button("随机地图", Rect2(145, 515, 210, 50))
	_random.pressed.connect(_select.bind(MAPS.RANDOM))
	var back := _button("返回", Rect2(630, 515, 136, 50)) # 不提交临时选择。
	back.pressed.connect(cancelled.emit)
	var confirm := _button("确认地图", Rect2(780, 515, 141, 50)) # 由房主确认选项。
	CAPTION.set_role(confirm, CAPTION.Role.Primary)
	confirm.pressed.connect(func() -> void: confirmed.emit(_selected))


## 以房间已确认的 [param choice] 打开。
func open(choice: int) -> void:
	_select(choice)
	show()


## 临时选择 [param id]，确认前不修改房间。
func _select(id: int) -> void:
	_selected = id
	for key: int in _frames:
		var style := _frames[key].get_theme_stylebox("panel") as StyleBoxFlat # 原位更新卡框，保持大小不变。
		style.border_color = Color("#f6d96b") if key == id else Color("#8f6946")
		style.bg_color = Color("#5a7538") if key == id else Color("#725239")
	_description.text = "当前选择：%s    ·    %s" % [MAPS.title(id), MAPS.description(id)]
	_random.text = "随机地图（已选）" if id == MAPS.RANDOM else "随机地图"
	CAPTION.set_role(_random, CAPTION.Role.Primary if id == MAPS.RANDOM else CAPTION.Role.Secondary)


## 构建 [param id] 的单个原版地图海报，显示在 [param rect]。
func _build_card(id: int, rect: Rect2) -> void:
	var frame := Panel.new() # 使用模式海报页相同的金色边框。
	var style := StyleBoxFlat.new() # 选中状态只改变边框及底色。
	style.set_border_width_all(3)
	style.set_corner_radius_all(7)
	style.shadow_size = 4
	style.shadow_color = Color(0.2, 0.1, 0.07, 0.4)
	frame.add_theme_stylebox_override("panel", style)
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.position = rect.position
	frame.size = rect.size
	_frames[id] = frame
	_picture(frame, MAPS.preview(id), Rect2(7, 7, 242, 115), true)
	_label(frame, MAPS.title(id), Rect2(4, 123, 248, 33), 22, Color("#fff1ae"))
	var hit := Button.new() # 透明点击层覆盖完整预览。
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hit.tooltip_text = MAPS.description(id)
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		hit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	frame.add_child(hit)
	hit.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hit.pressed.connect(_select.bind(id))


## 在 [param parent] 下将 [param texture] 显示于 [param rect]；[param covered] 保持等比裁切。
func _picture(parent: Control, texture: Texture2D, rect: Rect2, covered: bool) -> void:
	var image := TextureRect.new() # 不拦截海报点击。
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if covered else TextureRect.STRETCH_SCALE
	image.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(image)
	image.position = rect.position
	image.size = rect.size


## 在 [param parent] 的 [param rect] 内居中显示 [param text]，使用 [param pixels] 和 [param color]。
func _label(parent: Control, text: String, rect: Rect2, pixels: int, color: Color) -> Label:
	var label := Label.new() # 不遮挡海报输入。
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	if color != INK:
		label.add_theme_color_override("font_outline_color", Color("#302522"))
		label.add_theme_constant_override("outline_size", 4)
	parent.add_child(label)
	label.position = rect.position
	label.size = rect.size
	return label


## 使用大厅石质样式在 [param rect] 构建 [param text] 按钮。
func _button(text: String, rect: Rect2) -> Button:
	var button := Button.new() # 继承大厅主题，不新增美术。
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 22)
	add_child(button)
	button.position = rect.position
	button.size = rect.size
	CAPTION.set_role(button, CAPTION.Role.Secondary)
	return button
