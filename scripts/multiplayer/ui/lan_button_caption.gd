## 联机界面复用单机美术时，把可变文字居中于整个按钮，不改动原始场景。
extends RefCounted

## 大厅「创建房间」使用的方正少儿字体；联机复用单机弹窗时只覆盖文字，不改原美术和单机主题。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 大厅石质按钮普通文字颜色，与 LanLobby 的 Theme_lobby 保持一致。
const NORMAL := Color(1, 0.94, 0.68, 1)
## 大厅悬停时的浅绿色反馈。
const HOVER := Color(0.75, 1, 0.43, 1)
## 大厅按下时的暖金色反馈。
const PRESSED := Color(1, 0.74, 0.3, 1)
## 禁用按钮的灰色文字。
const DISABLED := Color(0.7, 0.68, 0.69, 1)
## 大厅按钮深色描边颜色，避免单机绿字和阴影混入联机窗口。
const OUTLINE := Color(0.12, 0.11, 0.18, 1)
## 大厅按钮描边宽度（逻辑像素）。
const OUTLINE_SIZE := 5


## 将复用的 [param button] 文字改为大厅创建房间按钮风格，[param pixels] 根据已有按钮尺寸保留字号层级。
## 原按钮贴图、点击区域、信号与按压动画完全保留；没有独立标题的字图按钮不改变。
static func apply_style(button: BaseButton, pixels: int = 22) -> void:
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
	_refresh_color(button, caption)


## 按 [param button] 的实际绘制状态更新 [param caption]，保持大厅按钮的悬停、按下与禁用反馈。
static func _refresh_color(button: BaseButton, caption: Label) -> void:
	var color := NORMAL # 普通及聚焦状态均为浅金色。
	match button.get_draw_mode():
		BaseButton.DRAW_HOVER:
			color = HOVER
		BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
			color = PRESSED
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
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
