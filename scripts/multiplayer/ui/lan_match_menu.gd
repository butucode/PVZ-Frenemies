## 复用单机菜单与音量滑轨，替换单机的切场景、倍速和全局暂停动作。
extends Control

## 发送联机操作 [param action]，房主按发送人校验。
signal request(action: int)
## 结算后主动离开。
signal leave
## 结算后同意在原房间再战。
signal again

## 联机复用按钮的全幅标题布局。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 联机弹窗标题、正文及胜负标题的字体分工。
const TYPOGRAPHY := preload("res://scripts/multiplayer/ui/lan_dialog_typography.gd")
## 植物木框与僵尸石框共享原版按钮交互。
const SKIN := preload("res://scripts/multiplayer/ui/lan_faction_dialog.gd")
## 两种阵营完整窗口使用一致的逻辑尺寸与留白。
const DIALOG_SIZE := Vector2(480, 460)

## 与种植、投放等卡片操作分开的菜单请求编号。
enum Request { Pause = 10, Resume, Urge, Surrender }
## 同一窗口互斥显示设置、确认、暂停或结算。
enum Page { Closed, Options, Confirm, Paused, Result }

## 当前可见页面，关闭时只保留右上菜单入口。
var page := Page.Closed
## 单机菜单入口。
var opener: BaseButton
## 单机墓碑窗口，保留原版交互音效与滑轨连接。
var dialog: TextureRect
## 仅设置页显示音量滑轨。
var sliders: Control
## 单机重新开始按钮，在设置页改为申请暂停。
var pause_button: BaseButton
## 单机返回主菜单按钮，按场景用于投降、确认或离开。
var secondary: BaseButton
## 单机底部大按钮，暂停时只有申请人能继续。
var primary: BaseButton
## 对话框标题；暂停时显示发起状态，不显示倒计时。
var title: Label
## 二次确认、催促短句及结算原因；绑定窗口时才创建。
var detail: Label
## 遮住战场输入，打开设置时不影响另一方；绑定窗口时才创建。
var shade: ColorRect
## 当前客户端是否为暂停发起人。
var owner_pause := false
## 暂停期间的轻微摇动，重复催促时先还原窗口。
var _shake: Tween
## 对话框正常位置，单位为画布像素。
var _origin := Vector2.ZERO
## 本局专用暂停提示播放器，暂停时仍处理；避免全局音池的帧去重和无限扩容。
var _pause_cue: AudioStreamPlayer


## 只移除 [param button] 的原单机跳转，保留按下和松开反馈，改由 [param callback] 响应。
func _bind(button: BaseButton, callback: Callable) -> void:
	for link: Dictionary in button.pressed.get_connections(): # 原先指向单机菜单的动作。
		button.pressed.disconnect(link.callable)
	button.pressed.connect(callback)
	button.focus_mode = FOCUS_NONE
	CAPTION.apply_style(button, 32 if button == primary else (22 if button == opener else 24))


## 将 [param field] 当前局的入口和窗口移动到联机层，[param plants] 决定木框或石框，原场景资源不受影响。
func setup(field: LanFrontField, plants: bool) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var ui := field.get_node("CanvasLayerUI/All_UI") # 仅使用本局原生节点。
	theme = ui.theme # 恢复原父节点提供的字体、按钮与滑轨主题。
	opener = ui.get_node("MainGameMenuButton")
	dialog = ui.get_node("MainGameMenuOptionDialog")
	opener.reparent(self, false)
	SKIN.skin_button(opener, plants)
	opener.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	opener.size = Vector2(104, 42)
	opener.position = Vector2(size.x - 104, 0)
	opener.show()
	_bind(opener, toggle)
	shade = ColorRect.new()
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0.46)
	dialog.reparent(self, false)
	dialog.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	dialog.custom_minimum_size = Vector2.ZERO
	dialog.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dialog.stretch_mode = TextureRect.STRETCH_SCALE
	dialog.texture = SKIN.board(plants)
	dialog.size = DIALOG_SIZE
	dialog.position = (size - dialog.size) * 0.5
	_origin = dialog.position
	sliders = dialog.get_node("Option/VBoxContainer")
	sliders.get_node("TimeScale").hide()
	for path: String in ["Music/Label", "SoundEffect/Label"]: # 保留原滑轨和信号，替换低对比度石色文字。
		var caption: Label = sliders.get_node(path)
		caption.add_theme_font_override("font", TYPOGRAPHY.body_font())
		caption.add_theme_font_size_override("font_size", 20)
		caption.add_theme_color_override("font_color", Color("#fff0ce"))
		caption.add_theme_color_override("font_outline_color", Color("#32261d"))
		caption.add_theme_constant_override("outline_size", 2)
	dialog.get_node("Option/Button1").hide()
	dialog.get_node("Option/Button4").hide()
	pause_button = dialog.get_node("Option/Button2")
	secondary = dialog.get_node("Option/Button3")
	primary = dialog.get_node("Return")
	# 将原生控件移动到装饰框内，保留现有音量信号与联机动作。
	sliders.reparent(dialog, false)
	sliders.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	sliders.position = Vector2(130, 179)
	sliders.size = Vector2(220, 70)
	pause_button.reparent(dialog, false)
	secondary.reparent(dialog, false)
	for button: BaseButton in [pause_button, secondary, primary]: # 均沿用原本的基础按钮类型。
		SKIN.skin_button(button, plants, true) # 窗口内的僵尸按钮使用浅凸立体皮肤，顶栏菜单和植物方不变。
		button.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	pause_button.get_node("Label").text = "申请暂停"
	_bind(pause_button, _pause)
	_bind(secondary, _secondary)
	_bind(primary, _primary)
	title = Label.new()
	detail = Label.new()
	for label: Label in [title, detail]: # 文字置于原窗口空白区，不遮挡按钮。
		dialog.add_child(label)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.theme_type_variation = &"Label2"
		label.add_theme_font_override("font", TYPOGRAPHY.TITLE if label == title else TYPOGRAPHY.body_font())
		label.add_theme_color_override("font_outline_color", Color("#221e32"))
		label.add_theme_constant_override("outline_size", 5 if label == title else 2)
		label.add_theme_font_size_override("font_size", 29 if label == title else 20)
		label.add_theme_color_override("font_color", Color("#ffdd80") if label == title else Color("#fff0ce"))
		label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		label.position = Vector2(71, 128 if label == title else 191)
		label.size = Vector2(338, 58 if label == title else 102)
	_pause_cue = AudioStreamPlayer.new()
	_pause_cue.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_cue.bus = AudioServer.get_bus_name(SoundManager.Bus.SFX)
	_pause_cue.stream = SoundManager.SFXOtherMap[&"pause"]
	_pause_cue.max_polyphony = 6 # 连点可重叠播放，超过声部上限只替换最早声部而不丢弃新点击。
	add_child(_pause_cue)
	_show_page(Page.Closed)


## 将 [param button] 设置为新框内的 [param rect]，重置单机复用按钮的按压基准，避免换页后回到旧位置。
func _place_button(button: BaseButton, rect: Rect2) -> void:
	if button is PVZButtonBase or button.get_script() == preload("res://scripts/ui/PVZ_button_base.gd"):
		if button.current_tween != null:
			button.current_tween.kill()
		button.original_pos = rect.position
	button.position = rect.position
	button.size = rect.size


## 由 [param current] 决定底部操作区布局：菜单上下两行，暂停单按钮，其余左右双按钮。
func _layout_page(current: Page) -> void:
	if current == Page.Options:
		_place_button(pause_button, Rect2(48, 314, 184, 57))
		_place_button(secondary, Rect2(248, 314, 184, 57))
		_place_button(primary, Rect2(95, 372, 290, 60))
	elif current == Page.Paused:
		_place_button(primary, Rect2(100, 350, 280, 67))
	else:
		_place_button(secondary, Rect2(48, 343, 184, 67))
		_place_button(primary, Rect2(248, 343, 184, 67))


## 设置窗口 [param next]，离开暂停页后清除抖动偏移和临时消息。
func _show_page(next: Page) -> void:
	if _shake != null:
		_shake.kill()
	dialog.position = _origin
	page = next
	opener.visible = page == Page.Closed
	shade.visible = not opener.visible
	dialog.visible = shade.visible
	sliders.visible = page == Page.Options
	pause_button.visible = sliders.visible
	title.visible = shade.visible
	detail.visible = shade.visible and not sliders.visible
	title.position = Vector2(71, 133 if page == Page.Options else 144)
	title.size = Vector2(338, 42 if page == Page.Options else 58)
	title.text = "菜单" if page == Page.Options else ""
	title.add_theme_font_override("font", TYPOGRAPHY.TITLE)
	title.add_theme_font_size_override("font_size", 29)
	title.add_theme_constant_override("outline_size", 5)
	title.add_theme_color_override("font_color", Color("#ffdd80"))
	title.add_theme_color_override("font_outline_color", Color("#221e32"))
	detail.position = Vector2(60, 199)
	detail.size = Vector2(360, 100)
	detail.add_theme_font_size_override("font_size", 19)
	_layout_page(page)
	primary.get_node("Label").add_theme_font_size_override("font_size", 28 if page in [Page.Confirm, Page.Result] else 32)
	secondary.visible = page != Page.Paused
	secondary.get_node("Label").text = "离开房间" if page == Page.Result else ("确认投降" if page == Page.Confirm else "投降")
	primary.get_node("Label").text = "取消" if page == Page.Confirm else "返回游戏"
	primary.disabled = false
	# 投降/确认投降为危险操作，结算的离房入口仍是次要操作。
	CAPTION.set_role(secondary, CAPTION.Role.Secondary if page == Page.Result else CAPTION.Role.Danger)
	CAPTION.set_role(primary, CAPTION.Role.Primary)
	detail.text = ""


## 仅本机切换音量设置，不暂停战斗，确认页可退回。
func toggle() -> void:
	if page in [Page.Paused, Page.Result]:
		return
	_show_page(Page.Options if page != Page.Options else Page.Closed)


## 申请暂停按钮只在设置页生效。
func _pause() -> void:
	if page == Page.Options:
		request.emit(Request.Pause)


## 处理投降二次确认及终局退出。
func _secondary() -> void:
	match page:
		Page.Options:
			_show_page(Page.Confirm)
			title.text = "确定投降？"
			detail.text = "本局将判对方获胜。"
		Page.Confirm:
			request.emit(Request.Surrender)
		Page.Result:
			leave.emit()


## 在暂停页严格区分双方可用的按钮。
func _primary() -> void:
	match page:
		Page.Paused:
			if owner_pause:
				request.emit(Request.Resume)
			else:
				request.emit(Request.Urge)
		Page.Result:
			again.emit()
		_:
			toggle()


## 根据 [param active] 更新无限时暂停页，[param mine] 区分继续与催促操作。
func set_pause(active: bool, mine: bool) -> void:
	if active:
		if page != Page.Paused:
			owner_pause = mine
			_show_page(Page.Paused)
			primary.get_node("Label").text = "继续游戏" if mine else "催促"
			CAPTION.set_role(primary, CAPTION.Role.Primary if mine else CAPTION.Role.Secondary)
			detail.text = "不限时，点击「继续游戏」即可恢复。" if mine else "等待对方继续，你可以点击「催促」。"
			_pause_cue.play()
			title.text = "已暂停" if mine else "对方已暂停"
	elif page == Page.Paused:
		_show_page(Page.Closed)


## 每次催促经主机确认后播放与暂停相同的音效，保留可连点按钮及发送提示。
func urge_confirmed() -> void:
	if page != Page.Paused or owner_pause:
		return
	detail.text = "已催促，等待对方继续游戏。"
	_pause_cue.play()


## 仅在自己的暂停窗口展示主机挑选的 [param line]，抖动结束时还原位置。
func nudge(line: String) -> void:
	if page != Page.Paused or not owner_pause:
		return
	detail.text = line
	_pause_cue.play() # 接收端每条确认同样播放原有暂停音效。
	if _shake != null:
		_shake.kill()
	_shake = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	for shift: int in [-8, 7, -6, 5, -3, 0]: # 横向像素，逐次衰减。
		_shake.tween_property(dialog, "position", _origin + Vector2(shift, 0), 0.045)


## [param won] 表示本地胜负，[param reason] 描述结束方式，[param report] 为双方共享的三行战报。
func result(won: bool, reason: String, report: String = "") -> void:
	_show_page(Page.Result)
	title.text = "你赢了" if won else "你输了"
	title.position = Vector2(70, 123)
	title.size = Vector2(340, 76)
	title.add_theme_font_override("font", TYPOGRAPHY.result_font()) # 华文琥珀只用于胜负大标题。
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_constant_override("outline_size", 6) # 粗圆字形无需过厚描边。
	title.add_theme_color_override("font_color", Color("#ffe463") if won else Color("#ff8275"))
	title.add_theme_color_override("font_outline_color", Color("#5b360e") if won else Color("#570d21"))
	detail.position = Vector2(70, 198)
	detail.size = Vector2(340, 96)
	if won:
		for side: int in [-1, 1]: # 复用奖杯演出的星光，点缀胜利标题两侧。
			var star := Sprite2D.new() # 仅在结算后创建，随本局窗口销毁。
			star.texture = preload("res://assets/image/ui/ui_trophy/AwardRays_star.png")
			star.modulate = Color("#ffe885")
			star.scale = Vector2(0.58, 0.58)
			star.position = Vector2(240 + side * 118, 161)
			dialog.add_child(star)
	detail.text = reason
	if not report.is_empty():
		detail.position = Vector2(59, 198)
		detail.size = Vector2(362, 106)
		detail.add_theme_font_size_override("font_size", 17)
		detail.text = reason + "\n" + report
	votes(false, false)


## 结算中显示 [param mine] 与 [param other] 的再战确认情况，自己确认后禁用重复点击。
func votes(mine: bool, other: bool) -> void:
	primary.get_node("Label").text = "等待对方" if mine else ("接受再战" if other else "再来一局")
	primary.disabled = mine
