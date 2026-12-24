## 双人房间的海报模式选择页。现阶段仅经典攻防已实现，僵王博士预告不进入网络或选卡。
extends Control

## 确认 [param mode_id] 所对应的本地可用玩法；大厅负责校验当前房间权限。
signal confirmed(mode_id: StringName)
## 返回大厅，不更动房间规则。
signal cancelled

## 复用单机挑战页面的完整纸面与标题石框。
const PAPER := preload("res://assets/image/ui/ui_level/Challenge_Background.jpg")
## 预告海报只使用现有的前院和屋顶背景，不加载战斗场景。
const FRONT := preload("res://assets/image/background/background1.jpg")
## 僵王预告用夜间屋顶。
const ROOF := preload("res://assets/image/background/background6boss.jpg")
## 卡片、底部文本与原版选项面板的深色文字一致。
const INK := Color("#51301b")
## 经典攻防的稳定模式编号，与当前房间配置进行核对。
const CLASSIC_ID := &"classic_defense"
## 当前唯一可用的选项；未来加入实现完毕的新模式时才注册可用配置。
var _selected: StringName = CLASSIC_ID
## 确认按钮仅在模式实际存在且匹配时启用。
var _confirm: Button
## 房主当前选择的状态文字。
var _selection: Label


## 构建纸面、两张独立模式海报及底部操作区；所有子节点随大厅销毁。
func build() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	_picture(self, PAPER, Rect2(0, 0, 1066, 600))
	_label(self, "选择对战模式", Rect2(0, 20, 1066, 56), 32, Color("#fff1ae"), true)
	_label(self, "请选择本局对战玩法", Rect2(0, 97, 1066, 39), 20, INK)
	_build_card(true, Rect2(169, 142, 346, 346))
	_build_card(false, Rect2(552, 142, 344, 346))
	_selection = _label(self, "当前选择：经典攻防战", Rect2(145, 518, 450, 45), 19, INK)
	_selection.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var back := _button(self, "返回", Rect2(631, 515, 136, 50)) # 只关闭海报页。
	back.name = "Back"
	back.pressed.connect(cancelled.emit)
	_confirm = _button(self, "确认", Rect2(785, 515, 136, 50))
	_confirm.name = "Confirm"
	_confirm.pressed.connect(func() -> void: confirmed.emit(_selected))


## 只展示本房间 [param config] 已注册且可用的玩法。未实现的预告永远不可确认。
func open(config: BattleModeConfig) -> void:
	_selected = config.get_mode_id() if config != null else &""
	_confirm.disabled = _selected != CLASSIC_ID
	_selection.text = "当前选择：" + config.display_name if config != null else "当前玩法配置缺失"
	show()


## 在 [param parent] 的 [param rect] 中创建 [param texture] 的非交互显示层。[param covered] 保留原图比例并裁切海报背景。
func _picture(parent: Control, texture: Texture2D, rect: Rect2, covered := false) -> TextureRect:
	var image := TextureRect.new() # 纹理节点不会消耗卡片或按钮输入。
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if covered else TextureRect.STRETCH_SCALE
	image.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(image)
	image.position = rect.position
	image.size = rect.size
	return image


## 在 [param parent] 内按 [param rect] 添加 [param text]，使用 [param pixels] 和 [param color]；[param outlined] 为大厅原版风格描边。
func _label(parent: Control, text: String, rect: Rect2, pixels: int, color: Color, outlined := false) -> Label:
	var label := Label.new() # 固定逻辑坐标的文字，不拦截鼠标。
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	if outlined:
		label.add_theme_color_override("font_outline_color", Color("#302522"))
		label.add_theme_constant_override("outline_size", 4)
	parent.add_child(label)
	label.position = rect.position
	label.size = rect.size
	return label


## 在 [param parent] 内创建 [param text] 石质按钮，范围为 [param rect]；继承大厅同一个 Theme。
func _button(parent: Control, text: String, rect: Rect2) -> Button:
	var button := Button.new() # 使用大厅默认石框与悬停颜色。
	button.text = text
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 24)
	parent.add_child(button)
	button.position = rect.position
	button.size = rect.size
	return button


## 创建一张 [param available] 对应的可用卡或预告卡，位置为 [param rect]；预告卡不会发出确认操作。
func _build_card(available: bool, rect: Rect2) -> void:
	var card := Panel.new() # 卡片底框，独立于海报内部的美术裁切。
	card.name = "ClassicPoster" if available else "BossPoster"
	var frame := StyleBoxFlat.new() # 按确认稿使用经典金色边框与预告灰石色调。
	frame.bg_color = Color("#915c30") if available else Color("#696778")
	frame.border_color = Color("#eac55d") if available else Color("#575564")
	frame.set_border_width_all(3)
	frame.set_corner_radius_all(9)
	frame.shadow_color = Color(0.2, 0.1, 0.07, 0.45)
	frame.shadow_size = 5
	card.add_theme_stylebox_override("panel", frame)
	card.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(card)
	card.position = rect.position
	card.size = rect.size
	var art := Control.new() # 海报组合使用已存在的背景与角色部件。
	art.clip_contents = true
	art.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(art)
	art.position = Vector2(10, 10)
	art.size = Vector2(326, 246)
	if available:
		_picture(art, FRONT, Rect2(-126, -12, 573, 257), true)
		_classic_art(art)
	else:
		_picture(art, ROOF, Rect2(-109, -5, 573, 250), true)
		_boss_art(art)
		art.modulate = Color("#b9b9c5")
	_label(card, "经典攻防战" if available else "僵王博士模式", Rect2(8, 263, 328, 39), 28, Color("#fff1ae") if available else Color("#dfd4ad"), true)
	_label(card, "植物防守 · 僵尸进攻" if available else "操控僵王 · 挑战植物防线", Rect2(8, 300, 328, 32), 18, Color("#ffedc9"))
	var badge := Panel.new() # 标记置于海报右上，不盖住标题。
	var badge_style := StyleBoxFlat.new() # 已选与预告区分状态。
	badge_style.bg_color = Color("#436b22") if available else Color("#4a4751")
	badge_style.border_color = Color("#d0e7a6") if available else Color("#aeabbd")
	badge_style.set_border_width_all(1)
	badge_style.set_corner_radius_all(4)
	badge.add_theme_stylebox_override("panel", badge_style)
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(badge)
	badge.position = Vector2(232, 14)
	badge.size = Vector2(100, 32)
	_label(badge, "已选择" if available else "开发中", Rect2(0, 0, 100, 32), 17, Color("#e8ffc7") if available else Color("#eee2ca"))
	var hit := Button.new() # 整张海报允许点击，视觉由底下原版素材组合负责；博士预告无事件。
	hit.name = "Select"
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_FORBIDDEN
	hit.disabled = not available
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]: # 不让透明交互层覆盖海报。
		hit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	card.add_child(hit)
	hit.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if available:
		hit.pressed.connect(func() -> void:
			_selected = CLASSIC_ID
			_confirm.disabled = false)
	else:
		hit.tooltip_text = "该模式尚未开发完成"


## 在 [param art] 内组合本地已有的植物与僵尸部件，作为经典攻防的海报。
func _classic_art(art: Control) -> void:
	_picture(art, preload("res://assets/reanim/SunFlower_double_petals.png"), Rect2(12, 39, 119, 94))
	_picture(art, preload("res://assets/reanim/SunFlower_head.png"), Rect2(37, 65, 70, 58))
	_picture(art, preload("res://assets/reanim/PeaShooter_backleaf.png"), Rect2(20, 186, 110, 58))
	_picture(art, preload("res://assets/reanim/PeaShooter_stalk_top.png"), Rect2(59, 172, 31, 61))
	_picture(art, preload("res://assets/reanim/PeaShooter_Head.png"), Rect2(20, 121, 119, 113))
	_picture(art, preload("res://assets/reanim/PeaShooter_mouth.png"), Rect2(106, 139, 47, 65))
	_picture(art, preload("res://assets/reanim/Wallnut_body.png"), Rect2(145, 160, 70, 78))
	_picture(art, preload("res://assets/reanim/Zombie_body.png"), Rect2(217, 112, 134, 141))
	_picture(art, preload("res://assets/reanim/Zombie_head.png"), Rect2(217, 39, 99, 96))
	_picture(art, preload("res://assets/reanim/Zombie_jaw.png"), Rect2(229, 114, 65, 29))
	_label(art, "VS", Rect2(118, 70, 88, 64), 38, Color("#fff0b5"), true)


## 在 [param art] 内组合已有的僵王机甲部件与夜屋顶，仅作为未来模式的预告。
func _boss_art(art: Control) -> void:
	_picture(art, preload("res://assets/reanim/Zombie_boss_upperbody.png"), Rect2(145, 60, 254, 229))
	_picture(art, preload("res://assets/reanim/Zombie_boss_jaw.png"), Rect2(85, 109, 149, 145))
	_picture(art, preload("res://assets/reanim/Zombie_boss_eyeglow.png"), Rect2(54, 68, 141, 64))
	_picture(art, preload("res://assets/reanim/Zombie_boss_head.png"), Rect2(44, 23, 193, 161))
	_picture(art, preload("res://assets/reanim/Zombie_boss_head2.png"), Rect2(75, 13, 105, 40))
