## 联机界面复用单机美术时，把可变文字居中于整个按钮，不改动原始场景。
extends RefCounted

## 大厅「创建房间」使用的方正少儿字体；联机复用单机弹窗时只覆盖文字，不改原美术和单机主题。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 仅供房主的玩法及地图选择入口使用的金边绿色按钮。
const ROOM_SELECTOR_ART := preload("res://assets/frenemies/ui/LanRoomSelectorButton.png")
## 凸起石钮正文避开底边的逻辑像素标记，仅联机僵尸阵营弹窗使用。
const FACE_FOOT_KEY := &"lan_button_face_foot"
## 按钮语义，独立于按钮类型、显示文案和网络状态。
enum Role { Secondary, Primary, Danger }
## 普通操作的浅金色文字。
const NORMAL := Color("#fff0ad")
## 推进流程及安全取消操作的草绿色文字。
const PRIMARY := Color("#a2ff58")
## 投降及确认退出等危险操作的暖红色文字。
const DANGER := Color("#ff9990")
## 禁用状态始终使用灰色文字，不受操作语义影响。
const DISABLED := Color("#b3adaf")
## 悬停时向白色提亮的比例，保持原有色相。
const HOVER_AMOUNT := 0.24
## 按下时轻微压暗的比例，仍保持原有色相。
const PRESSED_AMOUNT := 0.12
## 复用单机 BaseButton 时记录当前操作语义，状态切换即时更新。
const ROLE_KEY := &"lan_button_role"
## 大厅按钮深色描边颜色，避免单机绿字和阴影混入联机窗口。
const OUTLINE := Color(0.12, 0.11, 0.18, 1)
## 大厅按钮描边宽度（逻辑像素）。
const OUTLINE_SIZE := 5


## 将复用的 [param button] 文字改为大厅创建房间按钮风格，[param pixels] 保留字号层级，[param role] 指定操作语义。
## 原按钮贴图、点击区域、信号与按压动画完全保留；没有独立标题的字图按钮不改变。
static func apply_style(button: BaseButton, pixels: int = 22, role: Role = Role.Secondary) -> void:
	center(button)
	var caption := button.get_node_or_null("Label") as Label # 原版按钮的独立文字节点。
	if caption == null:
		return
	caption.add_theme_font_override("font", FONT)
	caption.add_theme_font_size_override("font_size", pixels)
	caption.add_theme_color_override("font_outline_color", OUTLINE)
	caption.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	caption.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	caption.add_theme_constant_override("shadow_offset_x", 0)
	caption.add_theme_constant_override("shadow_offset_y", 0)
	caption.add_theme_constant_override("shadow_outline_size", 0)
	# BaseButton 的普通视觉状态变化和代码设置 disabled 都触发重绘；统一由实际绘制状态同步颜色。
	button.draw.connect(_refresh_color.bind(button, caption))
	set_role(button, role)


## 为房主的普通 [param button] 设置专用选择皮肤，不替换点击信号或普通石钮主题。[br]
## 悬停、按下和锁定分别提亮、压暗及灰显；按下时文字轻微下移。
static func skin_room_selector(button: Button) -> void:
	var colors := {&"normal": Color.WHITE, &"hover": Color(1.12, 1.12, 1.07),
		&"pressed": Color(0.87, 0.87, 0.83), &"hover_pressed": Color(0.87, 0.87, 0.83),
		&"disabled": Color(0.52, 0.52, 0.52), &"focus": Color.WHITE} # 使用同一美术，状态只改变颜色。
	for state: StringName in colors: # 局部主题覆盖，不影响旁边的玩法说明按钮。
		var style := StyleBoxTexture.new() # 每种状态独立资源，避免改变其他按钮。
		style.texture = ROOM_SELECTOR_ART
		style.modulate_color = colors[state]
		var pressed := state in [&"pressed", &"hover_pressed"] # 按下时正文向下两个像素。
		style.set_content_margin(SIDE_LEFT, 12.0)
		style.set_content_margin(SIDE_RIGHT, 12.0)
		style.set_content_margin(SIDE_TOP, 7.0 if pressed else 5.0)
		style.set_content_margin(SIDE_BOTTOM, 7.0 if pressed else 9.0)
		button.add_theme_stylebox_override(state, style)


## 返回 [param role] 的普通状态颜色，未知语义回退到浅金色。
static func base_color(role: Role) -> Color:
	match role:
		Role.Primary:
			return PRIMARY
		Role.Danger:
			return DANGER
		_:
			return NORMAL


## 为 [param button] 设置 [param role]，普通 Button 使用主题色，复用单机按钮则更新独立标题。
## 在暂停、确认、再战等页面切换时可重复调用，不重新连接信号或改变布局。
static func set_role(button: BaseButton, role: Role) -> void:
	button.set_meta(ROLE_KEY, role)
	var color := base_color(role) # 本次操作语义的基础色。
	if button is Button:
		button.add_theme_color_override("font_color", color)
		button.add_theme_color_override("font_focus_color", color)
		button.add_theme_color_override("font_hover_color", color.lightened(HOVER_AMOUNT))
		button.add_theme_color_override("font_pressed_color", color.darkened(PRESSED_AMOUNT))
		button.add_theme_color_override("font_hover_pressed_color", color.darkened(PRESSED_AMOUNT))
		button.add_theme_color_override("font_disabled_color", DISABLED)
	else:
		var caption := button.get_node_or_null("Label") as Label # 原版按钮的独立标题。
		if caption != null:
			_refresh_color(button, caption)


## 按 [param button] 的实际绘制状态更新 [param caption]，各语义悬停/按下保持色相，禁用统一灰色。
static func _refresh_color(button: BaseButton, caption: Label) -> void:
	var role := int(button.get_meta(ROLE_KEY, Role.Secondary)) as Role # 当前页面赋予的操作语义。
	var color := base_color(role) # 普通或聚焦时使用语义基础色。
	match button.get_draw_mode():
		BaseButton.DRAW_HOVER:
			color = color.lightened(HOVER_AMOUNT)
		BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
			color = color.darkened(PRESSED_AMOUNT)
		BaseButton.DRAW_DISABLED:
			color = DISABLED
	if caption.get_theme_color("font_color") != color:
		caption.add_theme_color_override("font_color", color)



## 将 [param button] 的现有标题铺满点击区域；仅有预绘字图的按钮维持原图。
static func center(button: BaseButton) -> void:
	var caption := button.get_node_or_null("Label") as Label # 纹理按钮可能已经将文字绘在图中。
	if caption == null:
		return
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var foot := float(button.get_meta(FACE_FOOT_KEY, 0.0)) # 旧按钮无底部偏移，新石钮文字对齐凸起的顶面。
	if foot > 0.0:
		caption.offset_top = 2.0
		caption.offset_bottom = -foot
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
