## 联机阵营弹窗共享美术，仅影响本局复用控件；单机场景保持原状。
extends RefCounted

## 植物方生成的向日葵木框，保留完整透明纹理。
const PLANT_FRAME := preload("res://resources/multiplayer/ui/LanPlantDialog.png")
## 植物方与木框同材质的按钮。
const PLANT_BUTTON := preload("res://resources/multiplayer/ui/LanPlantButton.png")
## 僵尸方重绘的骷髅墓碑，与植物方尺寸和画风统一。
const ZOMBIE_FRAME := preload("res://resources/multiplayer/ui/LanZombieDialog.png")
## 僵尸方与重绘墓碑同材质的石质按钮。
const ZOMBIE_BUTTON := preload("res://resources/multiplayer/ui/LanZombieButton.png")


## 返回 [param plants] 阵营的完整弹窗纹理。
static func board(plants: bool) -> Texture2D:
	return PLANT_FRAME if plants else ZOMBIE_FRAME


## 将 [param button] 的背景替换为 [param plants] 阵营皮肤，不改动原信号、标题与点击区域；已创建的背景可重复换肤。
static func skin_button(button: BaseButton, plants: bool) -> void:
	var art := PLANT_BUTTON if plants else ZOMBIE_BUTTON # 同一阵营的入口、菜单及结算保持材质一致。
	if button is TextureButton:
		button.ignore_texture_size = true
		button.stretch_mode = TextureButton.STRETCH_SCALE
		button.texture_normal = art
		button.texture_pressed = art
		button.texture_hover = art
		button.texture_disabled = art
		button.texture_click_mask = null
		button.draw.connect(_tone.bind(button, button))
	else:
		var existing := button.get_node_or_null("FactionButtonArt") as TextureRect # 离房确认跨阵营复用时直接更新纹理。
		if existing != null:
			existing.texture = art
			return
		var old := button.get_node_or_null("Panel") as Control # 原版 BaseButton 的石质背景节点。
		if old != null:
			old.hide()
		var panel := TextureRect.new() # 只替换显示层，不替换实际按钮。
		panel.name = "FactionButtonArt"
		panel.texture = art
		panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		panel.stretch_mode = TextureRect.STRETCH_SCALE
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(panel)
		button.move_child(panel, 0)
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button.draw.connect(_tone.bind(button, panel))


## 根据 [param button] 的实际绘制状态，仅改变 [param visual] 的背景亮度，标题仍由按钮语义样式管理。
static func _tone(button: BaseButton, visual: CanvasItem) -> void:
	var tint := Color.WHITE # 普通状态保留原图色彩。
	match button.get_draw_mode():
		BaseButton.DRAW_HOVER:
			tint = Color(1.13, 1.13, 1.13)
		BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
			tint = Color(0.82, 0.82, 0.82)
		BaseButton.DRAW_DISABLED:
			tint = Color(0.62, 0.62, 0.62)
	if visual.self_modulate != tint:
		visual.self_modulate = tint
