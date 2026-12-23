## 经典攻防双方共享的五秒阵容展示，随后复用单机镜头与开场提示，本层不接受战斗操作。
extends Control

## 草坪进度走满时唤醒本机的镜头移动。
signal countdown_finished

## 开场固定使用真实毫秒，不受战斗倍速影响。
const DURATION_MS := 5000
## 单机标题界面的泥土底板。
const DIRT := preload("res://assets/image/main_game_item/LoadBar_dirt.png")
## 草皮只裁切已经走过的区间，避免整幅图随进度压扁。
const GRASS := preload("res://assets/image/main_game_item/LoadBar_grass.png")
## 使用与选卡相同的卡片和木框。
const BANK := preload("res://scripts/multiplayer/ui/lan_card_bank.gd")
## 阵容标题及倒计时共用选卡字体。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 本机开始展示的单调时间戳，单位为毫秒。
var _start := 0
## 当前已展示比例，范围为 0 至 1。
var _progress := 0.0


## 预先按 [param rules] 的锁定阵容排版；两端都完成加载后才由房主通知开始。
func setup(rules: LanDefenseRules) -> void:
	hide()
	set_process(false)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for plants: bool in [true, false]: # 两端均为上方植物、下方僵尸。
		var bank := BANK.new() # 展示专用的空木框，不复用本机战斗栏上的名额。
		add_child(bank)
		bank.setup(rules, plants, false, true)
		bank.scale = Vector2.ONE * 1.2
		bank.position = Vector2(roundf((size.x - bank.tray.size.x * bank.scale.x) * 0.5), 91 if plants else 399)
		var cards := rules.slots(plants) # 空位不填卡，波次仍按实际槽号对齐。
		for index: int in range(cards.size()): # 只展示卡面，不启用战斗遮罩、快捷键和库存。
			if cards[index] != null:
				var card := bank.make_card(cards[index], true) # 卡面与下方候选一致。
				card.position = bank.slot(index).position - bank.position


## 从原版查看僵尸的位置移回 [param field] 的本方战斗视角，[param plants] 决定最后一张提示。
## 本机播完原版三段开场音效后返回，控制器仍需等待另一端完成。
func play(field: LanFrontField, plants: bool) -> void:
	var camera := field.camera_2d # 战斗栏已按本机阵营确定最终视点。
	var target := camera.global_position # 保留僵尸方的行预览与实际出生点对齐。
	camera.global_position = Vector2(120, 0)
	camera.force_update_scroll()
	_start = Time.get_ticks_msec()
	show()
	set_process(true)
	await countdown_finished
	hide()
	SoundManager.bgm_play.stop()
	await camera.move_to(target, 2.0)
	var words := field.ui_remind_word # 从已停用的单机画布移到联机画布，保留原节点和动画节奏。
	words.reparent(get_parent(), false)
	if not plants:
		# 工程只有“植物！”原图，僵尸方在同一提示节点内显示匹配的红字黑边。
		words.plant.texture = null
		var last := Label.new() # 跟随原版第三段的显示、隐藏与居中布局。
		words.plant.add_child(last)
		last.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		last.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		last.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var bold := FontVariation.new() # 使用独立字重，避免修改全局字体或原开场图。
		bold.base_font = FONT
		bold.variation_embolden = 0.38
		last.add_theme_font_override("font", bold)
		last.add_theme_font_size_override("font_size", 94)
		last.add_theme_color_override("font_color", Color.RED)
		last.add_theme_color_override("font_outline_color", Color.BLACK)
		last.add_theme_constant_override("outline_size", 25)
		last.text = "僵尸 !"
	await words.ready_set_plant()


## [param _delta] 是渲染帧间隔，实际进度由单调时钟计算，掉帧时不会延长倒计时。
func _process(_delta: float) -> void:
	_progress = clampf(float(Time.get_ticks_msec() - _start) / DURATION_MS, 0.0, 1.0)
	queue_redraw()
	if _progress >= 1.0:
		set_process(false)
		countdown_finished.emit()


## 在距顶部 [param y] 像素的基线绘制居中标题 [param text]，使用阵营色 [param color] 和 [param pixels] 字号。
func _caption(y: float, text: String, color: Color, pixels: int) -> void:
	draw_string_outline(FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, pixels, 8, Color("#321f15"))
	draw_string(FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, pixels, color)


## 在真实前院上压暗背景，中间按比例铺开草皮并显示剩余整秒。
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#101c21aa"))
	_caption(76, "植物方阵容", Color("#c3f678"), 32)
	_caption(384, "僵尸方阵容", Color("#e0c4ff"), 32)
	var center := size.x * 0.5 # 进度条相对两行卡槽居中。
	draw_texture_rect(DIRT, Rect2(center - 225, 267, 450, 74), false)
	if _progress > 0:
		var region := Rect2(0, 0, GRASS.get_width() * _progress, GRASS.get_height()) # 按原图像素裁切。
		draw_texture_rect_region(GRASS, Rect2(center - 224, 240, 444 * _progress, 46), region)
	_caption(311, "%d 秒" % ceili((1.0 - _progress) * DURATION_MS * 0.001), Color("#fff2b0"), 24)
