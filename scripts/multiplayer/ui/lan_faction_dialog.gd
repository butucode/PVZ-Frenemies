## 联机阵营弹窗共享美术，仅影响本局复用控件；单机场景保持原状。
extends RefCounted

## 植物方生成的向日葵木框，保留完整透明纹理。
const PLANT_FRAME := preload("res://assets/frenemies/ui/LanPlantDialog.png")
## 植物方与木框同材质的按钮。
const PLANT_BUTTON := preload("res://assets/frenemies/ui/LanPlantButton.png")
## 僵尸方重绘的骷髅墓碑，与植物方尺寸和画风统一。
const ZOMBIE_FRAME := preload("res://assets/frenemies/ui/LanZombieDialog.png")
## 僵尸方普通石质按钮，用于顶栏和未分配阵营的窗口。
const ZOMBIE_BUTTON := preload("res://assets/frenemies/ui/LanZombieButton.png")
## 僵尸方实际阵营弹窗内使用的浅凸石质按钮。
const ZOMBIE_RAISED_BUTTON := preload("res://assets/frenemies/ui/LanZombieRaisedButton.png")
## 浅凸石钮的冷灰基色，让凸起表面略深、更贴合墓碑框；只乘在独立背景层，不改变标题。
const RAISED_STONE_TINT := Color(0.82, 0.84, 0.86)
## 复用文字居中工具，为浅凸石钮留出底边。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 浅凸石钮纹理像素比逻辑像素高两倍，细节保持清晰。
const ART_SCALE := 0.5
## 植物木钮原始图像 2172×724 的可见轮廓（alpha≥32），按按钮逻辑矩形归一化；保留原植物透明留边。
const PLANT_BUTTON_VISIBLE := Rect2(55.0 / 2172.0, 79.0 / 724.0, 2060.0 / 2172.0, 552.0 / 724.0)
## 浅凸石钮图像裁切余量：左右各1纹理像素、上下各2纹理像素，固定九宫格像素倍数。
const STONE_EDGE_PADDING := Vector2(1.0, 2.0) * ART_SCALE
## 凸起顶面的文字与原有全幅标题相比向上居中。
const FACE_FOOT := 8.0
## 透明占位纹理，保留原生 TextureButton 的点击区域，实际美术由九宫格绘制。
static var _blank_art: Texture2D


## 返回 [param plants] 阵营的完整弹窗纹理。
static func board(plants: bool) -> Texture2D:
	return PLANT_FRAME if plants else ZOMBIE_FRAME


## 将 [param button] 的背景替换为 [param plants] 阵营皮肤；[param raised_popup] 表示实际阵营弹窗，只有僵尸方使用浅凸石钮。[br]
## 不改信号、点击区域和既有按压动作；已经创建的背景可以重复换肤。
static func skin_button(button: BaseButton, plants: bool, raised_popup: bool = false) -> void:
	var raised := raised_popup and not plants # 未确定阵营及普通顶栏不换新美术。
	var art := PLANT_BUTTON if plants else ZOMBIE_BUTTON # 两种普通皮肤保持原样。
	button.set_meta(CAPTION.FACE_FOOT_KEY, FACE_FOOT if raised else 0.0)
	CAPTION.center(button)
	# 每个按钮只连接一次状态刷新，无论它是否跨阵营换肤或改变视觉节点类型。
	var callback := _tone_current.bind(button) # 只绑定按钮，重绘时取当前可见美术。
	if not button.draw.is_connected(callback):
		button.draw.connect(callback)
	var old_art := button.get_node_or_null("FactionButtonArt") as TextureRect # 旧普通按钮皮肤。
	var raised_art := button.get_node_or_null("FactionRaisedButtonArt") as NinePatchRect # 浅凸石钮。
	var old_panel := button.get_node_or_null("Panel") as Control # 原版 BaseButton 的石质背景节点。
	if old_panel != null:
		old_panel.hide()
	if raised:
		if old_art != null:
			old_art.hide()
		if button is TextureButton:
			# 底部返回游戏按钮原本是 TextureButton，仍保留其鼠标区域和原始信号。
			_set_texture_button(button, _blank_texture())
			button.self_modulate = Color.WHITE
		if raised_art == null:
			raised_art = NinePatchRect.new()
			raised_art.name = "FactionRaisedButtonArt"
			raised_art.texture = ZOMBIE_RAISED_BUTTON
			raised_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			raised_art.scale = Vector2.ONE * ART_SCALE
			# 裁切后的双倍纹理保留石质左右切角、顶边和较薄底边。
			raised_art.patch_margin_left = 56
			raised_art.patch_margin_right = 56
			raised_art.patch_margin_top = 25
			raised_art.patch_margin_bottom = 28
			button.add_child(raised_art)
			button.move_child(raised_art, 0)
			button.resized.connect(_resize_raised.bind(button, raised_art))
		_resize_raised(button, raised_art)
		raised_art.show()
	else:
		if raised_art != null:
			raised_art.hide()
		if button is TextureButton:
			_set_texture_button(button, art)
		else:
			if old_art == null:
				old_art = TextureRect.new()
				old_art.name = "FactionButtonArt"
				old_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				old_art.stretch_mode = TextureRect.STRETCH_SCALE
				old_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.add_child(old_art)
				button.move_child(old_art, 0)
				old_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			old_art.texture = art
			old_art.show()
	_tone_current(button)


## 将 [param art] 设置为原生纹理 [param button] 的各状态背景；保留矩形点击范围。
static func _set_texture_button(button: TextureButton, art: Texture2D) -> void:
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	button.texture_normal = art
	button.texture_pressed = art
	button.texture_hover = art
	button.texture_disabled = art
	button.texture_click_mask = null


## 返回单像素透明占位图纹理，实际按钮美术及点击区域分别由九宫格与原控件承担。
static func _blank_texture() -> Texture2D:
	if _blank_art == null:
		var blank := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8) # 只需一个完全透明像素。
		blank.fill(Color.TRANSPARENT)
		_blank_art = ImageTexture.create_from_image(blank)
	return _blank_art


## 将 [param art] 的可见轮廓按植物原图透明留边对齐 [param button]；两阵营保持同一交互矩形。[br]
## 双倍九宫格仍固定保留石钮边缘像素、厚度与配色，仅调整实际可见外轮廓。
static func _resize_raised(button: BaseButton, art: NinePatchRect) -> void:
	var visible_position := button.size * PLANT_BUTTON_VISIBLE.position # 原植物按钮实际可见起点。
	var visible_size := button.size * PLANT_BUTTON_VISIBLE.size # 原植物按钮实际可见跨度。
	art.position = visible_position - STONE_EDGE_PADDING
	art.size = (visible_size + STONE_EDGE_PADDING * 2.0) / ART_SCALE


## 根据 [param button] 当前可见皮肤及实际绘制状态更新背景，标题仍由语义样式管理。[br]
## 同一个按钮跨阵营反复换肤时不产生额外信号连接。
static func _tone_current(button: BaseButton) -> void:
	var raised_art := button.get_node_or_null("FactionRaisedButtonArt") as NinePatchRect # 优先实际显示的九宫格。
	var visual: CanvasItem = null # 当前需要变色的对象，可能是原生纹理按钮。
	var raised := raised_art != null and raised_art.visible
	if raised:
		visual = raised_art
	elif button is TextureButton:
		visual = button
	else:
		visual = button.get_node_or_null("FactionButtonArt") as TextureRect
	if visual == null:
		return
	var tint := Color.WHITE # 普通状态系数为1，凸起石钮另乘局部基色。
	match button.get_draw_mode():
		BaseButton.DRAW_HOVER:
			tint = Color(1.07, 1.07, 1.07) if raised else Color(1.13, 1.13, 1.13)
		BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
			tint = Color(0.88, 0.88, 0.88) if raised else Color(0.82, 0.82, 0.82)
		BaseButton.DRAW_DISABLED:
			tint = Color(0.62, 0.62, 0.62)
	if raised:
		tint *= RAISED_STONE_TINT # 悬停、按压和禁用保留相对强度，只统一石质背景基色。
	if visual.self_modulate != tint:
		visual.self_modulate = tint
