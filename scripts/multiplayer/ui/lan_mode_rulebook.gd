## 玩法说明的通用纸面；只显示当前本地配置提供的文案，不写网络或准备状态。
extends Control

## 关闭说明，回到打开前的页面。
signal closed

## 沿用海报选择界面的原版石质标题与纸张背景。
const PAPER := preload("res://assets/image/ui/ui_level/Challenge_Background.jpg")
## 与其他大厅按钮一致的文字配色。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 标题、正文沿用联机约定字体。
const TYPOGRAPHY := preload("res://scripts/multiplayer/ui/lan_dialog_typography.gd")
## 纸面正文的深棕色。
const INK := Color("#51301b")
## 当前动态说明的父控件，打开时重新从配置渲染。
var _content: Control
## 固定关闭按钮，复用大厅按键声音及主题。
var _close_button: Button


## 建立本地说明层；文字在打开时根据当局玩法生成。
func build() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_ALL
	var paper := TextureRect.new() # 全幅原版挑战纸面，不拦截内容控件。
	paper.texture = PAPER
	paper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paper.stretch_mode = TextureRect.STRETCH_SCALE
	paper.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(paper)
	paper.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_content = Control.new()
	_content.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_content)
	_content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_close_button = Button.new()
	_close_button.name = "Close"
	_close_button.text = "关闭"
	_close_button.focus_mode = FOCUS_NONE
	_close_button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_close_button.add_theme_font_size_override("font_size", 24)
	add_child(_close_button)
	_close_button.position = Vector2(820, 515)
	_close_button.size = Vector2(170, 50)
	CAPTION.set_role(_close_button, CAPTION.Role.Primary)
	_close_button.pressed.connect(closed.emit)
	hide()


## 根据 [param book] 的本地模式说明刷新纸面。两栏优先呈现各阵营如何操作及获胜。
func open(book: Dictionary) -> void:
	if book.is_empty():
		return
	for previous: Node in _content.get_children(): # 只销毁旧文案，不重建按钮和信号。
		previous.free()
	_label(_content, book.title, Rect2(0, 20, 1066, 55), 30, Color("#fff1ae"), true, true)
	_label(_content, book.intro, Rect2(55, 96, 956, 32), 20, INK, false, true)
	var roles: Array = book.roles # 本模式双方各一栏。
	for index: int in range(roles.size()): # 用阵营色的标题和胜利条件区分两种体验。
		var role: Dictionary = roles[index] # 每栏包含玩法及获胜条件。
		var bounds := Rect2(68 + index * 480, 134, 450, 365) # 两栏等宽，留出充足阅读空间。
		var card := _box(bounds, Color(1, 0.94, 0.76, 0.45), Color("#b78a56")) # 沿用纸面暖色背景。
		_label(card, role.title, Rect2(13, 7, 424, 39), 26, role.color, true, true, false)
		_label(card, role.body, Rect2(17, 55, 416, 198), 19, INK, false, false)
		var line := ColorRect.new() # 将胜利条件与玩法正文分开，不新增美术资源。
		line.color = Color("#b78a5699")
		line.mouse_filter = MOUSE_FILTER_IGNORE
		card.add_child(line)
		line.position = Vector2(17, 256)
		line.size = Vector2(416, 1)
		_label(card, "怎样算赢？", Rect2(17, 263, 416, 32), 22, role.color, true, true, false)
		_label(card, role.win, Rect2(17, 300, 416, 57), 18, INK, false, false)
	_label(_content, book.flow, Rect2(73, 512, 725, 55), 17, INK, false, false)
	show()
	grab_focus()




## 在 [param bounds] 内创建浅色纸面分区，[param bg]、[param edge] 控制温和的边界，不新增美术资源。
func _box(bounds: Rect2, bg: Color, edge: Color) -> Panel:
	var panel := Panel.new() # 仅视觉分区，不接管任何点击。
	var style := StyleBoxFlat.new() # 与现有海报纸面色调统一。
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	_content.add_child(panel)
	panel.position = bounds.position
	panel.size = bounds.size
	return panel


## 创建 [param parent] 内的 [param value] 文字；[param bounds]、[param pixels] 和 [param color] 指定排版。
## [param heading] 选择标题字体，[param centered] 是否居中，[param outlined] 为顶端石质标题提供描边。
func _label(parent: Control, value: String, bounds: Rect2, pixels: int, color: Color, heading: bool, centered: bool, outlined := true) -> Label:
	var label := Label.new() # 说明文字不会拦截关闭按钮与输入。
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_OFF if centered else TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if centered else VERTICAL_ALIGNMENT_TOP
	label.add_theme_font_override("font", TYPOGRAPHY.TITLE if heading else TYPOGRAPHY.body_font())
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	if heading and outlined and color == Color("#fff1ae"):
		label.add_theme_color_override("font_outline_color", Color("#302522"))
		label.add_theme_constant_override("outline_size", 4)
	parent.add_child(label)
	label.position = bounds.position
	label.size = bounds.size
	# 先分配实际行宽，再赋值，避免 Godot 以零宽计算自动换行导致最小高度膨胀。
	label.text = value
	label.size = bounds.size
	return label
