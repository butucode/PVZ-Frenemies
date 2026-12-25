## 经典攻防开局选卡面板。阵容仅在本局有效，双方都确认后才创建草坪。
extends Control
class_name LanLoadoutPanel

## 统一联机石质操作按钮语义色。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 原版确认窗口场景，保留其按钮节点和输入反馈。
const CONFIRM_SCENE := preload("res://scenes/ui/dialog_confirm.tscn")
## 联机植物阵营确认窗的木框和木钮。
const SKIN := preload("res://scripts/multiplayer/ui/lan_faction_dialog.gd")
## 复用联机确认窗口字体规范。
const TYPOGRAPHY := preload("res://scripts/multiplayer/ui/lan_dialog_typography.gd")

## 提交 [param pages] 中各页的已选角色编号，每页按点击顺序排列。
signal submitted(pages: Array)
## 请求显示离房确认窗口，由大厅处理；不直接断开连接。
signal leave

## 前院底图与大厅一致。
const MAPS := preload("res://scripts/multiplayer/resources/lan_map_catalog.gd")
## 战斗界面的共用中文字体。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 单机种子栏及选卡板的联机适配器。
const BANK := preload("res://scripts/multiplayer/ui/lan_card_bank.gd")
## 候选行宽沿用单机八列，行高包含一像素间隔。
const COLUMNS := 8
## 原版底板无需滚动即可完整展示的植物行数。
const PLANT_STATIC_ROWS := 5
## 候选卡左上角之间的水平和垂直间距。
const STEP := Vector2(55, 71)
## 植物候选超过五行时与僵尸共用滚动视口，底部操作按钮不参与滚动。
var _scroll: ScrollContainer
## 滚动内容中的候选卡；僵尸另有首次解锁波次的红框。
var _board: Control
## 每个组的首张卡在候选内容中的位置，单位为像素。
var _starts := PackedVector2Array()
## 组内第一张在候选池中的下标。
var _first := PackedInt32Array()
## 本人的防守身份来自房间抽签。
var plants := false
## 按分组保存有序编号，僵尸同时锁定三组，植物只选一组。
var pages: Array = []
## 双方相同的候选规则。
var _rules: LanDefenseRules
## 本地候选列表，每个兵种只出现一次。
var _pool := PackedInt32Array()
## 和候选编号一一对应的原版卡片。
var _candidates: Array[Card] = []
## 卡槽和候选共用原版场景。
var _bank := BANK.new()
## 每种角色复用同一个移动副本，候选底卡始终留在原位。
var _moving: Dictionary[int, Card] = {}
## 正在飞行的卡片及其位移动画，快速撤销时从当前位置改道。
var _flights: Dictionary[int, Tween] = {}
## 提交后等待房主，拒绝时重新开放选角。
var _locked := false
## 植物方提交前的阵容风险确认，仅在本机显示且不锁定阵容。
var _lineup_confirm: Control
## 选卡底板内的清空按钮，提交后必须在视觉和输入上同步锁定。
var _clear_button: TextureButton
## 右下角独立的离开房间按钮，远离卡片与确认区。
var _leave_button: Button
## 当前错误、提示或锁定状态。
var _message := ""
## 模仿者原版独立入口和遮住普通候选的弹层，仅适用于启用模仿的植物卡池。
var _imitater_entry: CardImitater
## 复用原版模仿选种子面板的模态层，打开时拦截背后普通卡与按钮。
var _imitater_modal: Control
## 原版模仿目标卡，键为规则编码的模仿身份，普通植物和其模仿卡不会相互覆盖。
var _imitater_cards: Dictionary[int, Card] = {}
## 原版风格的紧凑中文提示字体，复用项目已有的宋体而非选卡标题的大字。
const HINT_FONT := preload("res://assets/fonts/SIMSUN.TTC")
## 提示框自适应的最小逻辑像素宽度，短说明也保留可读边距。
const HINT_MIN_WIDTH := 100.0
## 提示框自适应的最大逻辑像素宽度，限制长标题或警告遮挡的范围。
const HINT_MAX_WIDTH := 184.0
## 普通说明的目标宽度，长描述在原版大小的纸框内换行。
const HINT_BODY_WIDTH := 138.0
## 各普通植物在选卡时展示的精简功能；区别于图鉴长文，不包含单机费用或失效数值。
const PLANT_HINTS := {
	1: "发射豌豆攻击前方僵尸", 2: "持续生产阳光", 3: "炸毁周围的僵尸",
	4: "坚硬的外壳阻挡僵尸", 5: "埋伏一段时间后爆炸", 6: "发射减速豌豆",
	7: "吞食僵尸，咀嚼时较脆弱", 8: "每次发射两颗豌豆", 9: "发射短程孢子",
	10: "先产生小阳光，长大后产量增加", 11: "喷射可穿透铁栅门的烟雾", 12: "吞掉墓碑",
	13: "让吃下它的僵尸为你战斗", 14: "远程喷射孢子，敌人靠近时躲藏", 15: "冻结全场僵尸",
	16: "大范围爆炸并留下弹坑", 17: "让普通植物能种在水面上", 18: "压扁靠近的僵尸",
	19: "向三条路线发射豌豆", 20: "将水中的僵尸拖入水底", 21: "烧毁一整行僵尸",
	22: "刺伤经过的僵尸，扎破轮胎", 23: "把经过的豌豆变成火球", 24: "高大的障碍物，阻挡跳跃",
	25: "在水中发射短程孢子", 26: "照亮附近并驱散迷雾", 27: "发射尖刺，可攻击气球僵尸",
	28: "吹走迷雾与气球僵尸", 29: "向前后两个方向发射豌豆", 30: "向五个方向发射星星",
	31: "为格内其他植物提供外壳保护", 32: "吸走僵尸的金属物品", 33: "投掷卷心菜越过障碍",
	34: "允许植物种植在屋顶上", 35: "投掷玉米粒和能定住僵尸的黄油", 36: "唤醒睡眠中的蘑菇",
	37: "让咬它的僵尸转入其他行", 38: "保护周围植物免受蹦极与投石攻击", 39: "产生金币",
	40: "投掷造成范围伤害的西瓜", 41: "每次发射四颗豌豆", 42: "生产双倍阳光",
	43: "向周围喷射多股烟雾", 44: "攻击各行僵尸，包括气球僵尸", 45: "范围伤害并减速僵尸",
	46: "自动收集附近金币", 47: "持续刺伤僵尸，可扎破多次轮胎", 48: "装填后点击发射玉米炮弹",
	49: "向后发射两颗豌豆", 1001: "滚动撞击僵尸并反弹", 1002: "滚动碰撞后爆炸", 1003: "滚过整行，碾压僵尸"
}
## 各普通僵尸的简短功能说明，采用实际玩法用语而非图鉴角色故事。
const ZOMBIE_HINTS := {
	1: "向前行走并啃食植物", 2: "举旗带领僵尸进攻", 3: "路障提供额外保护",
	4: "利用撑杆跃过首个障碍", 5: "铁桶能抵挡大量伤害", 6: "报纸被打碎后加速",
	7: "铁栅门可抵挡正面攻击", 8: "速度快且防御力高", 9: "召唤伴舞僵尸协同进攻",
	10: "跟随舞王的伴舞僵尸", 11: "可在陆地和水中移动", 12: "在水下躲避普通攻击",
	13: "碾压植物并制造冰道", 14: "乘雪橇沿冰道滑行", 15: "骑海豚跃过水中障碍",
	16: "玩偶匣会突然爆炸", 17: "从空中飞过大多数防御", 18: "挖掘地道绕到植物后方",
	19: "不断跳过普通植物", 20: "罕见的雪人僵尸", 21: "从空中夺走指定植物",
	22: "架梯越过高大的障碍", 23: "投掷篮球并碾压植物", 24: "挥击植物并投掷小鬼", 25: "体型小，快速接近防线"
}
## 悬停时覆盖在卡片下方且不接管鼠标的说明面板。
var _hint_panel: Panel
## 图鉴角色名称。
var _hint_title: Label
## 地图禁选、不推荐或特殊部署限制的红色提示。
var _hint_label: Label
## 图鉴中的简短能力描述，不读取角色背景故事。
var _hint_description: Label
## 最新鼠标位置，单位为选卡面板逻辑像素；滚动后也据此刷新提示。
var _hovered := Vector2(-1, -1)


## 使用 [param rules] 配置 [param is_plant] 对应阵营。新对局始终空槽，无单机存档读写。
func setup(rules: LanDefenseRules, is_plant: bool) -> void:
	_rules = rules
	plants = is_plant
	Global.global_read_data.ensure_almanac_loaded()
	add_child(_bank)
	_bank.setup(rules, plants, true)
	_bank.chooser.get_node("TextureButton").pressed.connect(_submit)
	_clear_button = _bank.chooser.get_node("CancalCardButton")
	_clear_button.pressed.connect(_clear)
	_build_leave_button()
	for group: int in range(1 if plants else rules.config.waves.size()): # 同屏展示全部候选。
		pages.append(PackedInt32Array())
		_pool.append_array(rules.pool(plants, group))
	if not plants or _pool.size() > COLUMNS * PLANT_STATIC_ROWS:
		_layout_candidates()
	for index: int in range(_pool.size()): # 实例化可供选择的卡片。
		var key := _pool[index] # 本玩法的普通角色编号，不混入其他模式类别。
		var ref := LanDefenseRules.make_reference(plants, key) # 从当前规则还原原版普通卡片引用。
		var card := _bank.make_card(ref, true) # 候选始终原位，选中后变暗。
		if _scroll == null:
			# 小卡池保留原版父节点、坐标及点击方式。
			card.position = _area(index).position - _bank.position
		else:
			card.reparent(_board, false)
			card.position = _candidate_position(index)
		if plants:
			if not rules.config.plant_warning(key).is_empty():
				_bank.warn_candidate(card, false)
		elif not rules.config.zombie_selectable(key):
			_bank.warn_candidate(card, true)
		_candidates.append(card)
	if plants and rules.config.allow_imitater:
		_setup_imitater()
	_setup_hint()
	if plants:
		_build_lineup_confirm()
	# 按钮使用原生按下效果，点击候选由面板处理。
	_bank.chooser.mouse_filter = MOUSE_FILTER_IGNORE
	_clear_button.position = Vector2(20, 467)
	_sync_lock()
	queue_redraw()


## 在视口右下创建原版石质离开按钮，不放在候选板内，从而避免误触确认旁的退出操作。
func _build_leave_button() -> void:
	_leave_button = Button.new()
	_leave_button.name = "LeaveRoomButton"
	_leave_button.text = "离开房间"
	_leave_button.focus_mode = Control.FOCUS_NONE
	_leave_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_leave_button.add_theme_font_override("font", FONT)
	_leave_button.add_theme_font_size_override("font_size", 22)
	CAPTION.set_role(_leave_button, CAPTION.Role.Secondary)
	_leave_button.add_theme_color_override("font_outline_color", Color("#221e32"))
	_leave_button.add_theme_constant_override("outline_size", 5)
	var stone := StyleBoxTexture.new() # 与大厅相同的石质九宫格及边距。
	stone.texture = preload("res://assets/image/ui/ui_main_game_menu/UI_BG/button_BG.png")
	stone.texture_margin_left = 16
	stone.texture_margin_right = 16
	stone.texture_margin_top = 16
	stone.texture_margin_bottom = 20
	stone.content_margin_left = 15
	stone.content_margin_top = 4
	stone.content_margin_right = 17
	stone.content_margin_bottom = 9
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]: # 统一使用已有石框。
		_leave_button.add_theme_stylebox_override(state, stone)
	add_child(_leave_button)
	_leave_button.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	_leave_button.offset_left = -165
	_leave_button.offset_right = -12
	_leave_button.offset_top = -58
	_leave_button.offset_bottom = -8
	_leave_button.pressed.connect(leave.emit)
	SoundManager.setup_ui_main_game_sound(_leave_button)


## 初始化仅用于植物方的阵容确认窗，复用单机场景与已有联机植物方皮肤，不改变正常选卡节点。
func _build_lineup_confirm() -> void:
	_lineup_confirm = CONFIRM_SCENE.instantiate()
	_lineup_confirm.name = "PlantLineupConfirm"
	_lineup_confirm.set_script(null) # 由选卡层直接处理确认与取消，避免原场景延迟回调重复提交。
	_lineup_confirm.z_index = 120
	add_child(_lineup_confirm)
	_lineup_confirm.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_lineup_confirm.mouse_filter = Control.MOUSE_FILTER_STOP
	_lineup_confirm.focus_mode = Control.FOCUS_ALL
	var shade := ColorRect.new() # 复用其它联机确认窗的暗色全屏遮罩。
	shade.color = Color(0, 0, 0, 0.48)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_lineup_confirm.add_child(shade)
	_lineup_confirm.move_child(shade, 0)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := _lineup_confirm.get_node("Panel") as Panel # 与现有离房确认尺寸一致。
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -240
	panel.offset_right = 240
	panel.offset_top = -230
	panel.offset_bottom = 230
	var background := StyleBoxTexture.new() # 植物方已经验收过的木框。
	background.texture = SKIN.board(true)
	panel.add_theme_stylebox_override("panel", background)
	var body := panel.get_node("BoxContainer") as Control # 使用原版正文容器。
	body.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	body.position = Vector2(60, 135)
	body.size = Vector2(360, 165)
	var label := body.get_node("Label") as Label # 按其它确认窗相同的正文字体、颜色与居中布局。
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", TYPOGRAPHY.body_font())
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color("#fff0ce"))
	label.add_theme_color_override("font_outline_color", CAPTION.OUTLINE)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	var back := panel.get_node("cancel") as BaseButton # 安全操作返回选卡，不丢失现有选择。
	var start := panel.get_node("confirm") as BaseButton # 明确接受风险后才继续提交。
	for button: BaseButton in [back, start]: # 保留原版按钮的鼠标和按压行为。
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		CAPTION.apply_style(button, 28, CAPTION.Role.Primary if button == back else CAPTION.Role.Secondary)
		SKIN.skin_button(button, true)
		button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		button.position = Vector2(48 if button == back else 248, 343)
		button.size = Vector2(184, 67)
	back.get_node("Label").text = "重新选卡"
	start.get_node("Label").text = "仍然开始"
	back.pressed.connect(_close_lineup_warning)
	start.pressed.connect(_confirm_lineup_warning)
	SoundManager.setup_ui_main_game_sound(_lineup_confirm)
	_lineup_confirm.hide()


## 当前阵容确认是否已显示，防止键鼠穿透和重复提交。
func _lineup_warning_open() -> bool:
	return is_instance_valid(_lineup_confirm) and _lineup_confirm.visible


## 显示 [param warning] 的阵容风险；在明确接受前不发送提交请求。
func _show_lineup_warning(warning: String) -> void:
	_lineup_confirm.get_node("Panel/BoxContainer/Label").text = warning
	var focus := get_viewport().gui_get_focus_owner() # 避免此前的卡牌或模仿弹层保留键盘焦点。
	if is_instance_valid(focus):
		focus.release_focus()
	_hovered = Vector2(-1, -1)
	_clear_hint()
	_lineup_confirm.show()
	_lineup_confirm.grab_focus()


## 返回选卡，保留原阵容且不发送任何网络消息。
func _close_lineup_warning() -> void:
	if not _lineup_warning_open():
		return
	_lineup_confirm.release_focus()
	_lineup_confirm.hide()
	_hovered = Vector2(-1, -1)
	_clear_hint()


## 玩家主动接受提示后直接走与无警告卡组相同的锁定路径。
func _confirm_lineup_warning() -> void:
	if not _lineup_warning_open() or _locked:
		return
	_close_lineup_warning()
	_submit_selected()


## 等待房主确认或锁定后，同时禁用并灰化原版确认、清空按钮；拒绝阵容后恢复原样。
func _sync_lock() -> void:
	_clear_button.disabled = _locked
	_clear_button.modulate = Color("#858585") if _locked else Color.WHITE
	var confirm := _bank.chooser.get_node("TextureButton") as TextureButton # 保留原版带字贴图及按下动画。
	confirm.disabled = _locked
	confirm.modulate = Color("#858585") if _locked else Color.WHITE


## 复用原版候选底板的内部空间，超出视口才显示纵向滚动条，按钮仍固定在底板上。
func _layout_candidates() -> void:
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(0, 14)
	_scroll.size = Vector2(465, 441)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.clip_contents = true
	_scroll.mouse_filter = MOUSE_FILTER_PASS
	if plants:
		# 不覆盖原版底板纹理，仅在原有空间内裁剪候选。
		_scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_bank.chooser.add_child(_scroll)
	_board = Control.new()
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board.mouse_filter = MOUSE_FILTER_IGNORE
	_scroll.add_child(_board)
	if plants:
		var rows := ceili(float(_pool.size()) / COLUMNS) # 每八张候选形成一行。
		# 旧版首行位于底板 (14, 45)，视口自身已从顶部偏移 14 像素。
		_board.custom_minimum_size = Vector2(0, 31.0 + rows * STEP.y + 4.0)
		return
	var top := 0.0 # 当前分区上边缘。
	var first := 0 # 当前组首张在候选池中的下标。
	for group: int in range(pages.size()): # 按首次解锁的兵种数量计算，和出战格数量无关。
		var count := _rules.pool(false, group).size() # 本波首次展示的普通僵尸数量。
		var rows := ceili(float(count) / COLUMNS) # 空组仍显示波号。
		var height := 36.0 + STEP.y * rows # 标题 31 像素，下边缘保留 5 像素。
		_bank.frame_candidates(_board, group, Rect2(9, top, 446, height))
		_starts.append(Vector2(14, top + 31))
		_first.append(first)
		first += count
		top += height + 7.0
	_board.custom_minimum_size = Vector2(0, top - 7.0)


## 返回 [param index] 在滚动内容内的起点，植物为连续八列，僵尸仍按组换行。
func _candidate_position(index: int) -> Vector2:
	if plants:
		return Vector2(14, 31) + Vector2(index % COLUMNS, floori(float(index) / COLUMNS)) * STEP
	var group := _rules.config.group_for(_pool[index]) # 普通僵尸首次解锁的波次。
	var offset := index - _first[group] # 组内序号。
	return _starts[group] + Vector2(offset % COLUMNS, floori(float(offset) / COLUMNS)) * STEP


## 返回 [param index] 候选在选卡面板内的实际矩形，点击及飞行动画共用最新滚动位置。
func _area(index: int) -> Rect2:
	if _scroll == null:
		return Rect2(Vector2(147, 132) + Vector2(index % COLUMNS, floori(float(index) / COLUMNS)) * STEP, BANK.CARD_SIZE)
	return get_global_transform().affine_inverse() * _candidates[index].get_global_rect()


## 返回选卡面板内可见的候选视口矩形，排除滚动条与底板按钮。
func _candidate_viewport() -> Rect2:
	if _scroll == null:
		return Rect2(133, 101, 465, 441) # 原版无滚动布局中可容纳候选的区域。
	var bounds := _scroll.get_global_rect() # 实际裁剪区的全局矩形。
	var bar := _scroll.get_v_scroll_bar() # 垂直滚动条占用右缘，不作为卡片点击区。
	if bar.visible:
		bounds.size = Vector2(maxf(0.0, bar.get_global_rect().position.x - bounds.position.x), bounds.size.y)
	return get_global_transform().affine_inverse() * bounds


## 挂载原版模仿者入口及选种弹层。模仿目标来自本局规则，不读取本机单机解锁存档。
func _setup_imitater() -> void:
	_imitater_entry = _bank.chooser.get_node("ImitaterBG/CardImitater")
	_imitater_entry.signal_card_click.connect(_open_imitater)
	var popup: Control = _bank.chooser.get_node("AllImitaterCard") # 单机已制作好的面板、标题、占位和翻页美术。
	var panel: Panel = popup.get_node("Panel") # 保留原版选种窗口，不新增画风。
	var grid: GridContainer = panel.get_node("AllCardPageImitater/GridContainerPlantImitater") # 原版每页 48 格布局。
	var targets := _rules.imitater_pool() # 当前规则限定为普通可模仿植物，不生成特殊玩法或紫卡。
	for index: int in range(targets.size()): # 模仿目标沿用单机八列顺序。
		var reference := ResourceCardReference.create(ResourceCardReference.CardType.Plant, targets[index], true) # 同一植物的独立模仿身份。
		var key := LanDefenseRules.card_key(reference) # 网络传输的编码键。
		var card := _bank.make_card(reference, true) # 自带原版灰色模仿背景及静态材质。
		card.reparent(grid.get_child(index), false)
		card.position = Vector2.ZERO
		if not _rules.config.plant_warning(targets[index]).is_empty():
			_bank.warn_candidate(card, false)
		_imitater_cards[key] = card
	# 当前目标最多 41 张，原版 48 格单页完整容纳，不保留无效翻页按钮。
	panel.get_node("ImitaterLastPageButton").hide()
	panel.get_node("ImitaterNextPageButton").hide()
	BANK.ignore_input(popup)
	_imitater_modal = Control.new()
	_imitater_modal.mouse_filter = MOUSE_FILTER_STOP
	_imitater_modal.focus_mode = FOCUS_ALL
	_imitater_modal.z_index = 100
	add_child(_imitater_modal)
	_imitater_modal.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	popup.reparent(_imitater_modal, true)
	popup.show()
	_imitater_modal.gui_input.connect(_imitater_input)
	_imitater_modal.hide()


## [param _entry] 是原版入口发出的卡片引用。最多一张模仿卡，满槽时不给弹层无效操作。
func _open_imitater(_entry: Card) -> void:
	if _locked or _lineup_warning_open() or _imitater_entry.is_be_choosed_imitater:
		return
	if pages[0].size() >= _rules.config.plant_slots:
		respond("卡槽已满，请先取消一张")
		return
	_imitater_modal.show()
	_imitater_modal.grab_focus()
	_hovered = Vector2(-1, -1)
	_update_hint()


## 关闭模仿选种窗口，普通候选和按钮恢复可操作。
func _close_imitater() -> void:
	_imitater_modal.release_focus()
	_imitater_modal.hide()
	_hovered = Vector2(-1, -1)
	_update_hint()


## [param event] 在原版模仿面板范围内选择具体目标；点击空白处关闭，不穿透普通选卡。
func _imitater_input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	var point: Vector2 = get_global_transform().affine_inverse() * (_imitater_modal.get_global_transform() * (event as InputEventMouse).position) # 转换到选卡面板坐标。
	_hovered = point
	_update_hint()
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	for key: int in _imitater_cards: # 只由被点击的确切目标创建模仿引用。
		if _source_area(key).has_point(point):
			_toggle(key)
			_close_imitater()
			return
	var panel_rect: Rect2 = get_global_transform().affine_inverse() * _imitater_modal.get_node("AllImitaterCard/Panel").get_global_rect() # 原版窗口边界。
	if not panel_rect.has_point(point):
		_close_imitater()


## 查询 [param key] 的当前候选位置；模仿窗口关闭后，模仿卡返回原版独立入口。
func _source_area(key: int) -> Rect2:
	if plants and LanDefenseRules.is_imitater_key(key):
		var source: Card = _imitater_cards[key] if _imitater_modal.visible else _imitater_entry # 弹层隐去时不向隐藏的目标格飞回。
		return get_global_transform().affine_inverse() * source.get_global_rect()
	return _area(_pool.find(key))


## 模仿卡占用的是一个独立槽位；取消模仿卡立即解锁原版入口。
func _update_imitater_entry() -> void:
	if not is_instance_valid(_imitater_entry):
		return
	for key: int in pages[0]: # 任何一个已选模仿身份即锁住入口。
		if LanDefenseRules.is_imitater_key(key):
			_imitater_entry.imitater_card_be_choosed()
			_imitater_entry._cool_mask.max_value = 1.0
			_imitater_entry._cool_mask.value = 1.0
			return
	_imitater_entry.imitater_card_be_choosed_cancal()


## 复刻原版悬停提示的淡黄纸底、黑边与红色限制文字，中文沿用本项目原有字体。
func _setup_hint() -> void:
	_hint_panel = Panel.new()
	_hint_panel.mouse_filter = MOUSE_FILTER_IGNORE
	_hint_panel.z_index = 101 # 高于模仿者弹层，但不拦截候选点击。
	var style := StyleBoxFlat.new() # 原版提示的纯色背景和细黑边框。
	style.bg_color = Color("#ffffc8")
	style.border_color = Color.BLACK
	style.set_border_width_all(1)
	_hint_panel.add_theme_stylebox_override("panel", style)
	add_child(_hint_panel)
	_hint_title = _make_hint_label(14, Color.BLACK, true)
	_hint_label = _make_hint_label(12, Color.RED)
	_hint_description = _make_hint_label(12, Color.BLACK)
	_hint_panel.hide()
	if is_instance_valid(_scroll):
		_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _update_hint.call_deferred())
	get_viewport().mouse_exited.connect(_clear_hint)


## 创建以 [param pixels] 字号、[param color] 显示的居中文字行；[param bold] 为原版式粗标题。
func _make_hint_label(pixels: int, color: Color, bold := false) -> Label:
	var label := Label.new() # 标题、限制和描述使用相同的布局规则。
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var font: Font = HINT_FONT # 正文与红字沿用同一款常规细字。
	if bold:
		var title_font := FontVariation.new() # 标题独立加粗，不影响正文或项目主题。
		title_font.base_font = HINT_FONT
		title_font.variation_embolden = 0.45
		font = title_font
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 0)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_hint_panel.add_child(label)
	return label


## 将 [param value] 按 [param font]、[param pixels] 字号和 [param width] 排版成短行，适用于中英文。
func _wrap_hint(value: String, font: Font, pixels: int, width: float) -> String:
	var lines := PackedStringArray() # 保留原有换行，按实际字宽分行。
	var line := "" # 正在构建的当前行。
	for character: String in value: # 中文无空格，按字符测量避免横向溢出。
		if character == "\n":
			lines.append(line)
			line = ""
		elif not line.is_empty() and font.get_string_size(line + character, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
			# 行首禁则：标点随上一个字符换行，避免句号等独占一行。
			if "，。！？；：、）》】…".contains(character) and line.length() > 1:
				lines.append(line.left(line.length() - 1))
				line = line.right(1) + character
			else:
				lines.append(line)
				line = character
		else:
			line += character
	if not line.is_empty():
		lines.append(line)
	return "\n".join(lines)


## 返回 [param key] 对应的图鉴名称和简短描述；额外玩法卡没有原图鉴条目时使用本模式的实际能力。
func _hint_content(key: int) -> Dictionary:
	var id := LanDefenseRules.plant_id(key) if plants else key # 模仿卡使用目标的资料。
	var section := "Plant" if plants else "Zombie" # 复用图鉴已加载的 JSON。
	var registry_key: String = Global.character_registry.get_plant_info(id, CharacterRegistry.PlantInfoAttribute.PlantName) if plants else Global.character_registry.get_zombie_info(id, CharacterRegistry.ZombieInfoAttribute.ZombieName)
	var entry: Dictionary = Global.global_read_data.data_almanac.get(section, {}).get(registry_key, {}) # 未编写的额外角色使用下面的补充资料。
	var title: String = entry.get("名字", registry_key)
	var description: String = (PLANT_HINTS if plants else ZOMBIE_HINTS).get(id, entry.get("描述", "")) # 使用简短中文能力说明。
	if plants:
		match id:
			49:
				title = "反向双发射手"
			1001:
				title = "保龄球坚果"
			1002:
				title = "爆炸保龄球坚果"
			1003:
				title = "巨型保龄球坚果"
		if LanDefenseRules.is_imitater_key(key):
			title = "模仿者 · " + title
	elif id == 13:
		title = "冰车僵尸（雪橇车僵尸）"
	return {"title": title, "description": description}


## 把 [param label] 的 [param value] 放在面板距顶端 [param top] 像素处，[param width] 为纸框宽度；返回下一行起点。
func _layout_hint_line(label: Label, value: String, top: float, width: float) -> float:
	var pixels := label.get_theme_font_size("font_size") # 使用真实标签度量决定换行与行高。
	label.text = _wrap_hint(value, label.get_theme_font("font"), pixels, width - 12.0)
	label.visible = not value.is_empty()
	if not label.visible:
		return top
	var height := label.get_minimum_size().y # 已显式换行，最小高度包含所有文本行。
	label.position = Vector2(6, top)
	label.size = Vector2(width - 12.0, height)
	return top + height + 1.0


## 在 [param area] 下方显示角色 [param key] 的信息；接近下缘时翻到上方，始终保持在视口内。
func _show_card_hint(key: int, area: Rect2) -> void:
	var content := _hint_content(key) # 只展示简短资料，避免图鉴大段数值干扰选卡。
	var warning := _warning(key) # 非推荐或地形限制以红字独立呈现。
	var title_width := _hint_title.get_theme_font("font").get_string_size(content.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x # 粗标题测量宽度。
	var warning_width := HINT_FONT.get_string_size(warning, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x # 红字长度。
	var description_width := HINT_FONT.get_string_size(content.description, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x # 正文一行所需宽度。
	var width := clampf(maxf(maxf(title_width, warning_width), minf(description_width, HINT_BODY_WIDTH)) + 12.0, HINT_MIN_WIDTH, HINT_MAX_WIDTH) # 短提示自然变窄，长提示自动换行。
	var top := _layout_hint_line(_hint_title, content.title, 3.0, width) # 标题在第一行。
	top = _layout_hint_line(_hint_label, warning, top, width)
	top = _layout_hint_line(_hint_description, content.description, top, width)
	_hint_panel.size = Vector2(width, top + 2.0)
	var bounds := Rect2(Vector2.ZERO, size) # 逻辑选卡画布，与鼠标命中坐标一致。
	var x := clampf(area.get_center().x - width * 0.5, bounds.position.x + 2.0, bounds.end.x - width - 2.0) # 靠边时限制横坐标。
	var y := area.end.y + 2.0 # 原版提示紧贴卡片下方。
	if y + _hint_panel.size.y > bounds.end.y - 2.0:
		y = maxf(bounds.position.y + 2.0, area.position.y - _hint_panel.size.y - 2.0)
	_hint_panel.position = Vector2(x, y)
	_hint_panel.show()


## 鼠标离开卡片或窗口后清空全部提示，不影响选择状态。
func _clear_hint() -> void:
	if not is_instance_valid(_hint_panel):
		return
	_hint_title.text = ""
	_hint_label.text = ""
	_hint_description.text = ""
	_hint_panel.hide()

## 获取 [param key] 的当前玩法限制说明。
func _warning(key: int) -> String:
	if plants:
		var reason := _effective_plant_warning(LanDefenseRules.plant_id(key)) # 模仿卡和目标普通卡共享实际种植条件。
		if reason.is_empty():
			return ""
		if reason.contains("咖啡豆"):
			return "夜间植物，白天睡觉"
		return "不推荐用于本关"
	var reason := _rules.config.zombie_warning(key) # 地图限制或有条件的僵尸玩法说明。
	if key == 14:
		return "需携带冰车并沿冰道部署"
	if key == 21:
		return "需选择植物所在格"
	return reason


## 查询 [param id] 的最终植物用途提示；白天睡觉的蘑菇在选入普通或模仿咖啡豆后取消灰罩。
func _effective_plant_warning(id: int) -> String:
	var reason := _rules.config.plant_warning(id) # 地形或特殊玩法警告不受咖啡豆影响。
	if reason.contains("咖啡豆"):
		for key: int in pages[0]: # 普通和模仿咖啡豆均可唤醒睡眠植物。
			if LanDefenseRules.plant_id(key) == CharacterRegistry.PlantType.P036CoffeeBean:
				return ""
	return reason


## 植物阵容变化后同步普通候选和模仿目标的警告。恢复警告时不会重复创建提示控件。
func _refresh_plant_warnings() -> void:
	if not plants:
		return
	for card: Card in _candidates: # 普通植物候选均保留原始植物编号。
		if _effective_plant_warning(card.card_reference.content_id).is_empty():
			_bank.clear_candidate_warning(card)
		else:
			_bank.warn_candidate(card, false)
	for card: Card in _imitater_cards.values(): # 模仿卡共享目标植物的地图限制。
		if _effective_plant_warning(card.card_reference.content_id).is_empty():
			_bank.clear_candidate_warning(card)
		else:
			_bank.warn_candidate(card, false)
	_update_hint()


## 按最新悬停坐标显示可见候选或已选卡片的图鉴资料及条件，不响应隐藏或视口外卡片。
func _update_hint() -> void:
	if not is_instance_valid(_hint_panel):
		return
	if is_instance_valid(_imitater_modal) and _imitater_modal.visible:
		for key: int in _imitater_cards: # 模仿弹层打开时只响应其中的候选。
			var area := _source_area(key) # 模仿目标的实际矩形。
			if area.has_point(_hovered):
				_show_card_hint(key, area)
				return
	else:
		for index: int in range(_bank.cards.size()): # 已选卡片也允许查看名称与能力。
			var card := _bank.cards[index] # 空槽不显示提示。
			var area := _bank.slot(index) # 固定已选卡槽位置。
			if card != null and area.has_point(_hovered):
				_show_card_hint(LanDefenseRules.card_key(card.card_reference), area)
				return
		var viewport := _candidate_viewport() # 候选可见区域，排除滚动条。
		if viewport.has_point(_hovered):
			for index: int in range(_pool.size()): # 只响应实际可见区域中的候选。
				var area := _area(index).intersection(viewport) # 裁切后的真实卡片区域。
				if area.has_point(_hovered):
					_show_card_hint(_pool[index], area)
					return
	_clear_hint()

## 使用 [param reason] 显示主机或本地校验结果；空字符串表示成功锁定。
func respond(reason: String) -> void:
	_locked = reason.is_empty()
	_sync_lock()
	_message = "已锁定，等待对方…" if _locked else reason
	queue_redraw()


## 开始仅提交一次，主机仍会重新核对候选、分组及数量。
func _submit() -> void:
	if _locked or _lineup_warning_open():
		return
	if pages[0].is_empty():
		respond("请至少选择一张植物卡" if plants else "请至少选择一种第一波僵尸")
		return
	if not plants:
		var error := _rules.config.validate_attack(_rules.decode(false, pages)) # 预先提示阵容错误。
		if not error.is_empty():
			respond(error)
			return
	if plants:
		var selected := PackedInt32Array() # 提示按真实目标植物编号判定，模仿花盆、模仿睡莲与原卡等价。
		for key: int in pages[0]:
			selected.append(LanDefenseRules.plant_id(key))
		var warning := MAPS.plant_lineup_warning(_rules.config.map_id, selected) # 仅本地提醒，不是主机卡组规则。
		if not warning.is_empty():
			_show_lineup_warning(warning)
			return
	_submit_selected()


## 玩家直接提交或明确确认风险后，沿用原房间锁定及RPC提交路径。
func _submit_selected() -> void:
	if _locked:
		return
	_locked = true
	_sync_lock()
	_message = "正在确认…"
	queue_redraw()
	submitted.emit(pages.duplicate(true))


## 清空所有组的本地草稿，等待确认期间不可撤回。
func _clear() -> void:
	if not _locked and not _lineup_warning_open():
		for group: int in range(pages.size()): # 独立重置每组。
			pages[group] = PackedInt32Array()
		_refresh()


## 点击 [param id] 切换选择，后续卡向本组最左侧空格靠拢。
func _toggle(id: int) -> void:
	var imitate := plants and LanDefenseRules.is_imitater_key(id) # 模仿卡身份不同于目标普通植物。
	if _locked or _lineup_warning_open() or (not _pool.has(id) and (not imitate or not _imitater_cards.has(id))):
		return
	if not plants and not _rules.config.zombie_selectable(id):
		# 禁选候选仅供查看，绝不进入选卡页或消耗槽位。
		SoundManager.play_other_SFX("buzzer")
		return
	var group := 0 if plants else _rules.config.group_for(id) # 每个兵种唯一的分组。
	var chosen: PackedInt32Array = pages[group] # 当前组内的选择顺序。
	if imitate and not chosen.has(id):
		for selected: int in chosen: # 已经选了另一种模仿卡时保持原先阵容。
			if LanDefenseRules.is_imitater_key(selected):
				return
	if chosen.has(id):
		chosen.remove_at(chosen.find(id))
	elif chosen.size() < _bank.groups.count(group):
		chosen.append(id)
	else:
		respond("卡槽已满，请先取消一张")
		return
	pages[group] = chosen
	SoundManager.play_other_SFX("seedlift")
	_refresh()


## 沿用单机的 0.2 秒移卡方式。[param id] 未选时返回候选区，否则移向 [param slot_index] 对应的格子。
func _move_card(id: int, slot_index: int) -> void:
	var imitate := plants and LanDefenseRules.is_imitater_key(id) # 判断模仿卡的单独候选来源。
	var source := _pool.find(id) # 普通候选索引；模仿目标保存在独立字典。
	var candidate: Card = _imitater_cards[id] if imitate else _candidates[source] # 下方保留的底卡。
	var home := _source_area(id).position - _bank.position # 考虑候选区滚动与模仿弹层。
	if not _moving.has(id):
		var copy := _bank.make_card(candidate.card_reference, true) # 本轮选卡只创建一次。
		copy.position = home
		_moving[id] = copy
	var card := _moving[id] # 在原位置继续移动，避免重新从候选区飞入。
	if _flights.has(id):
		_flights[id].kill()
		_flights.erase(id)
	var selected := slot_index >= 0 # 负数表示撤回。
	if not selected and not imitate and not _area(source).intersects(_candidate_viewport()):
		# 候选已滚出视口时直接恢复底卡，避免副本飞到种子栏或底部按钮外。
		card.hide()
		candidate.modulate = Color.WHITE
		return
	if not card.visible:
		# 再次选择之前已撤回的卡，从当前滚动后的真实位置出发。
		card.position = home
	candidate.modulate = Color("#777777")
	card.show()
	card.move_to_front()
	var tween := card.create_tween() # 只驱动这一张卡。
	_flights[id] = tween
	if selected or imitate or _scroll == null:
		var target := _bank.slot(slot_index).position - _bank.position if selected else home # 固定槽位或模仿入口及无滚动候选位置。
		tween.tween_property(card, "position", target, 0.2)
	else:
		tween.tween_method(_return_step.bind(card, source, card.position), 0.0, 1.0, 0.2)
	tween.tween_callback(func() -> void:
		_flights.erase(id)
		if not selected:
			card.hide()
			candidate.modulate = Color.WHITE
	)


## 按 [param progress]（0 至 1）驱动 [param card] 从 [param origin] 撤回候选 [param source]。
## 滚动期间持续读取落点；候选滚出可见区时隐藏副本，最终由底卡接替显示。
func _return_step(progress: float, card: Card, source: int, origin: Vector2) -> void:
	var area := _area(source) # 当前候选矩形，不使用开始撤回时的旧偏移。
	card.position = origin.lerp(area.position - _bank.position, progress)
	card.visible = area.intersects(_candidate_viewport())


## 只移动归属格发生变化的角色，撤销时同组后续卡片依次左移。
func _refresh() -> void:
	_message = ""
	for group: int in range(pages.size()): # 每组从本组首格开始补位。
		var start := _bank.groups.find(group) # 分组固定起点。
		var chosen: PackedInt32Array = pages[group] # 组内按选择先后排序。
		for offset: int in range(_bank.groups.count(group)): # 未使用的位置保持空白。
			var index := start + offset # 全栏的物理格子。
			var old := _bank.cards[index] # 之前占据该格的角色。
			var id := chosen[offset] if offset < chosen.size() else -1 # 新角色或空位。
			if old != null:
				var previous := LanDefenseRules.card_key(old.card_reference) # 用完整模仿编码识别仍留在组内的卡。
				if previous == id:
					continue
				if not chosen.has(previous):
					_move_card(previous, -1)
			_bank.cards[index] = null
			if id >= 0:
				_move_card(id, index)
				_bank.cards[index] = _moving[id]
	_update_imitater_entry()
	_refresh_plant_warnings()
	_update_hint()
	queue_redraw()


## 处理 [param event] 的返回快捷键；先关闭模仿者弹层，否则请求离房确认，不直接退出。
func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _lineup_warning_open():
			_close_lineup_warning()
		elif is_instance_valid(_imitater_modal) and _imitater_modal.visible:
			_close_imitater()
		else:
			leave.emit()


## 统一观察鼠标移动 [param event]，即使按钮或滚动条先消耗该事件也会清除过时的候选悬停提示。
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _lineup_warning_open():
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_lineup_warning()
		elif event is InputEventKey or event is InputEventJoypadButton:
			get_viewport().set_input_as_handled() # 禁止键盘确认穿透或误提交，必须明确点击按钮。
		return
	if event is InputEventMouseMotion:
		_hovered = get_global_transform().affine_inverse() * event.position
		_update_hint()


## [param event] 只处理候选及已选卡片，按钮沿用原版点击动画。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		queue_redraw()
	if _locked or _lineup_warning_open() or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	for index: int in range(_bank.cards.size()): # 顶部点击取消。
		if _bank.cards[index] != null and _bank.slot(index).has_point(event.position):
			_toggle(LanDefenseRules.card_key(_bank.cards[index].card_reference))
			return
	if _scroll != null and not _candidate_viewport().has_point(event.position):
		return
	for index: int in range(_pool.size()): # 候选点击选择或取消。
		if _area(index).has_point(event.position):
			_toggle(_pool[index])
			return


## 在 [param pos] 处绘制 [param value]，按 [param width] 居中并以 [param pixels] 指定字号。
func _caption(pos: Vector2, value: String, width: float, pixels: int) -> void:
	draw_string_outline(FONT, pos, value, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, 6, Color("#3f2111"))
	draw_string(FONT, pos, value, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, Color("#ffdf91"))


## 背景保留单机草坪，卡槽与候选均由实际控件绘制。
func _draw() -> void:
	if _rules != null:
		draw_texture_rect(MAPS.preview(_rules.config.map_id), Rect2(-330, 0, 1400, 600), false)
	if _rules == null:
		return
	_caption(Vector2(723, 56), "植物方 · 选择植物" if plants else "僵尸方 · 选择僵尸", 326, 26)
	_caption(Vector2(620, 520), _message if not _message.is_empty() else "点击选择或取消，选好后点击一起摇滚吧", 442, 18)
