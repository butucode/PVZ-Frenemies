## 双人战斗操作层。两端只在本地选择卡片，阳光、冷却和剩余名额均读取房主快照。
extends Control
class_name LanBattleHUD

## 发送 [param action]、卡牌或阳光编号 [param id]、草坪索引 [param target] 及零基 [param wave]。
signal command(action: int, id: int, target: Vector2i, wave: int)
## 确认退出，交给房间关闭连接并移除战场。
signal leave
## 本机在终局确认再战，仅表达意愿，等待双方都确认。
signal rematch

## 战斗操作类型，阵营权限由房主独立校验。
enum Action { Plant, Deploy, Collect, Shovel }

## 原版铲子容器边界，位于十格种子栏右侧。
const SHOVEL := Rect2(730, 0, 76, 79)
## 铲子手持状态的特殊下标，不与任何卡槽共用。
const TOOL := -2

## 沿用大厅字体，数字与中文使用相同的度量。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 暖色卡片上的深色文字。
const INK := Color("#402b1e")
## 回合与操作提示的高亮色。
const GOLD := Color("#ffdf75")
## 与选卡界面共用同一条种子栏。
const BANK := preload("res://scripts/multiplayer/ui/lan_card_bank.gd")
## 只修改本局菜单节点的联机适配器。
const MENU := preload("res://scripts/multiplayer/ui/lan_match_menu.gd")
## 一整局保持固定顺序的卡槽。
var bank := BANK.new()
## 音量、投降、暂停、催促和再战操作。
var menu := MENU.new()
## 单机原版旗帜进度条。
var flags: FlagProgressBar
## 本局原版铲子。
var shovel: Control
## 界面命中检测所用的本地前院。
var _field: LanFrontField
## 当前玩法的卡池与兵种限制。
var _rules: LanDefenseRules
## 本人是否为防守方，决定界面可用的操作。
var _plants: bool
## 最近一次收到的主机状态，空字典表示等待双方加载。
var _state: Dictionary = {}
## 当前可见的实体记录，供阳光拾取和血条定位使用。
var _entities := PackedInt32Array()
## 固定卡槽中的引用，null 表示空槽。
var _cards: Array[ResourceCardReference] = []
## 选卡时的落点虚影，切换卡牌及取消选择时回收。
var _preview: Node2D
## 已选卡槽下标，-1 代表空手，铲子使用 [constant TOOL]。
var _selected := -1:
	set(value):
		if value == _selected:
			return
		_selected = value
		if not _state.is_empty():
			bank.refresh(_state, _rules, value)
		if is_instance_valid(_preview):
			_preview.hide()
			_preview.queue_free()
			_preview = null
		if _selected >= 0:
			_preview = AllCards.create_static_preview(_cards[_selected])
			_preview.modulate.a = 0.62
			_preview.scale = Vector2.ONE * (1.85 if _plants else 2.1)
			add_child(_preview)
			_position_preview()
## 仅本机可见的操作反馈。
var _notice := ""
## 操作反馈消失的本机时间，单位为毫秒。
var _notice_end := 0
## 暂时未收到主机帧时保留原场景，禁止积压陈旧操作。
var _stalled := false


## 按 [param stalled] 显示或取消网络等待提示。掉线时清空手持卡以免恢复后误触。
func show_stall(stalled: bool) -> void:
	if _stalled != stalled:
		_stalled = stalled
		if stalled:
			_selected = -1
		queue_redraw()


## 根据房主确认的本人意愿 [param mine] 以及对手意愿 [param other] 更新结算按钮。
func show_votes(mine: bool, other: bool) -> void:
	menu.votes(mine, other)


## 绑定前院 [param field]、规则 [param rules] 和本机阵营 [param plants]，等待第一帧。
func setup(field: LanFrontField, rules: LanDefenseRules, plants: bool) -> void:
	_field = field
	_rules = rules
	_plants = plants
	_cards = _rules.slots(plants)
	add_child(bank)
	bank.setup(rules, plants, false)
	for index: int in range(_cards.size()): # 原位保留未解锁和未选择的格子。
		if _cards[index] != null:
			bank.place(index, _cards[index])
	shovel = field.get_node("CanvasLayerCardSlot/CardSlotRoot/CardSlotContainer/ShovelContainer/UIShovel")
	shovel.reparent(self, false)
	shovel.position = SHOVEL.position
	shovel.visible = plants
	BANK.ignore_input(shovel)
	flags = preload("res://scenes/ui/flag_progress_bar.tscn").instantiate()
	add_child(flags)
	flags.position = Vector2(890, 567)
	flags.create_flag(rules.config.waves.size())
	BANK.ignore_input(flags)
	menu.z_index = 5
	add_child(menu)
	menu.setup(field)
	menu.request.connect(_request_menu)
	menu.again.connect(rematch.emit)
	menu.leave.connect(leave.emit)
	queue_redraw()


## 发送菜单 [param action] 时不携带额外玩家身份。
func _request_menu(action: int) -> void:
	if not _state.is_empty() and not _finished():
		command.emit(action, 0, Vector2i.ZERO, _state.wave)


## 房主确认后，在植物方从世界位置 [param point] 向阳光槽播放 [param value] 面值的拾取动画。
## 仅创建视觉副本，不触发单机的加阳光事件，槽内数值始终来自快照。
func fly_sun(point: Vector2, value: int) -> void:
	if not _plants or _finished():
		return
	var sun := SceneRegistry.SUN.instantiate() as Sun # 复用单机旋转和缩放。
	sun.allow_auto_collect = false
	sun.collected = true
	sun.init_sun(value, get_viewport().get_canvas_transform() * point)
	sun.get_node("Button").disabled = true
	BANK.ignore_input(sun)
	sun.z_index = 2
	add_child(sun)
	SoundManager.play_other_SFX("points")
	var marker: Marker2D = bank.tray.get_node("SunLabelControl/Marker2DSunTarget") # 单机卡槽上的终点。
	var flight := sun.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_STOP) # 暂停期间保持当前位置。
	flight.tween_property(sun, "global_position", marker.global_position, 0.3).set_ease(Tween.EASE_OUT)
	flight.tween_property(sun, "modulate:a", 0.0, 0.5)
	flight.tween_callback(sun.queue_free)


## 用主机确认的 [param state] 和 [param entities] 刷新画面，不自行计算剩余资源。
func refresh(state: Dictionary, entities: PackedInt32Array) -> void:
	if _state.is_empty() or _state.phase != state.phase or _state.wave != state.wave:
		if state.phase == LanDefenseRules.Phase.Deploying:
			tell("第 %d 波开始" % (state.wave + 1))
		elif state.phase == LanDefenseRules.Phase.Resting:
			tell("稍作休整，下一波即将开始")
		if not _plants and state.phase != LanDefenseRules.Phase.Deploying:
			_selected = -1
	_state = state
	_entities = entities
	if _finished():
		_selected = -1
		_notice_end = 0
		bank.hide()
		flags.hide()
		shovel.hide()
		menu.hide()
		queue_redraw()
		return
	if state.pause_id != 0 or menu.page != MENU.Page.Closed:
		_selected = -1
	menu.set_pause(state.pause_id != 0, state.pause_id == multiplayer.get_unique_id(), state.pause_left)
	bank.refresh(state, _rules, _selected)
	# 波次进度只显示开放阶段，不展示任何投放数字。
	var fraction := 0.0 # 临近下一组时逐渐逼近旗帜。
	var interval := _rules.config.waves[state.wave].unlock_seconds # 最后一组不再倒计时。
	if state.phase in [LanDefenseRules.Phase.Resting, LanDefenseRules.Phase.Clearing]:
		fraction = 1.0
	elif state.phase == LanDefenseRules.Phase.Deploying:
		fraction = clampf(1.0 - state.seconds / interval, 0.0, 1.0) if interval > 0.0 else 0.5
	flags.set_progress((state.wave + fraction) * 100.0 / _rules.config.waves.size())
	for index: int in range(flags.flag_arr.size()): # 已开启的波次升旗。
		if index <= state.wave and state.phase != LanDefenseRules.Phase.Preparing:
			flags.flag_arr[index].up_flag()
	queue_redraw()


## 将操作未成功的 [param reason] 显示两秒，不改变手中资源。
func tell(reason: String) -> void:
	_notice = reason
	_notice_end = Time.get_ticks_msec() + 2000
	queue_redraw()


## 返回当前是否已经收到主机胜负结论。
func _finished() -> bool:
	return not _state.is_empty() and _state.phase == LanDefenseRules.Phase.Finished


## 返回 [param index] 在原版种子栏中的命中矩形。
func _slot(index: int) -> Rect2:
	return bank.slot(index)


## [param index] 对应的卡槽被再次点击时取消，超出实际卡数时忽略。
func _select(index: int) -> void:
	if index >= 0 and index < _cards.size() and _cards[index] != null and not _finished() and not _stalled:
		if not _plants and bank.groups[index] > _state.wave:
			tell("第 %d 波解锁" % (bank.groups[index] + 1))
			return
		if not _plants and _state.phase != LanDefenseRules.Phase.Deploying:
			tell("请等进攻阶段开始后再投放")
			return
		# 预先提示不可用卡牌，主机仍然独立执行同一操作的完整校验。
		var id := _cards[index].content_id
		var cd: float = (_state.plants if _plants else _state.zombies).get(id, 0.0) # 快照中的剩余秒数。
		if cd > 0.0:
			tell("冷却还剩 %d 秒" % ceili(cd))
			return
		if _plants and _state.sun < CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.SunCost]:
			tell("阳光不足")
			return
		if not _plants and _remaining(id) <= 0:
			tell("该兵种当前名额已用完")
			return
		_selected = -1 if _selected == index else index
		queue_redraw()


## 键盘 [param event] 支持数字键选卡，Esc 先取消选中，再切换菜单。
func _input(event: InputEvent) -> void:
	if _state.is_empty() or _finished() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		if _selected != -1:
			_selected = -1
		else:
			menu.toggle()
	elif menu.page != MENU.Page.Closed or _stalled:
		return
	elif event.keycode in [KEY_S, KEY_F] and _plants:
		_selected = -1 if _selected == TOOL else TOOL
	elif event.keycode >= KEY_0 and event.keycode <= KEY_9:
		_select(9 if event.keycode == KEY_0 else event.keycode - KEY_1)
	else:
		return
	queue_redraw()
	get_viewport().set_input_as_handled()


## 将鼠标 [param event] 转换为操作意图。右键取消，左键优先拾取阳光，其次使用选中的卡。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_position_preview()
		queue_redraw()
	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		_selected = -1
		queue_redraw()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		_click(event.position)


## 按逻辑屏幕坐标 [param point] 查找目标。服务器会再次检查阵营、卡组、坐标和资源。
func _click(point: Vector2) -> void:
	if _state.is_empty() or _finished() or _stalled or menu.page != MENU.Page.Closed:
		return
	# 在顶部卡槽选取角色。
	for index: int in range(_cards.size()):
		if _slot(index).has_point(point):
			_select(index)
			return
	if _plants:
		if SHOVEL.has_point(point):
			_selected = -1 if _selected == TOOL else TOOL
			SoundManager.play_other_SFX("shovel")
			queue_redraw()
			return
		# 从后向前选择最上层的阳光，同一编号只能在主机结算一次。
		for offset: int in range(_entities.size() - LanFieldSync.Slot.SIZE, -1, -LanFieldSync.Slot.SIZE):
			if _entities[offset + LanFieldSync.Slot.KIND] != LanFieldSync.Kind.Sunlight:
				continue
			if _entity_position(offset).distance_to(point) <= 38.0:
				command.emit(Action.Collect, _entities[offset + LanFieldSync.Slot.ID], Vector2i.ZERO, _state.wave)
				return
	if _selected == -1 or point.y < 75:
		return
	# 植物需要具体格子，僵尸只取行。
	var target := _field.hit_cell(point, not _plants)
	if target.x >= 0:
		if _selected == TOOL:
			_selected = -1
			command.emit(Action.Shovel, 0, target, _state.wave)
			queue_redraw()
			return
		# 发送前收起卡片，以免同步返回的结果又改变选中下标。
		var id := _cards[_selected].content_id
		_selected = -1
		command.emit(Action.Plant if _plants else Action.Deploy, id, target, _state.wave)
		queue_redraw()


## 预览植物格子或目标行的入场方向，实际出生点及格子占用由主机确认。
func _position_preview() -> void:
	if not is_instance_valid(_preview):
		return
	# 虚影只在有效草坪范围显示，避免遮挡操作区。
	var target := _field.hit_cell(get_local_mouse_position(), not _plants)
	_preview.visible = target.x >= 0
	if _preview.visible:
		_preview.position = _field.screen_rect(target).get_center()
		if not _plants:
			_preview.position.x = size.x - 50


## 将实体记录 [param offset] 的世界位置换算到当前 HUD，兼容前院相机偏移。
func _entity_position(offset: int) -> Vector2:
	return get_viewport().get_canvas_transform() * LanFieldSync.point(_entities, offset)


## 在 [param box] 中居中画出 [param value]，使用 [param pixels] 字号及 [param color]。
func _label(box: Rect2, value: String, pixels: int, color := Color.WHITE) -> void:
	# 基线与字号对齐，卡牌和顶部读数共用。
	var origin := Vector2(box.position.x, box.get_center().y + pixels * 0.35)
	draw_string(FONT, origin, value, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, pixels, color)


## 绘制当前可操作的格子或整行，以及受伤单位的剩余耐久。
func _draw_field() -> void:
	if _selected != -1 and not _finished():
		# 悬停时以同一套命中逻辑显示将要操作的格子或整行。
		var target := _field.hit_cell(get_local_mouse_position(), not _plants)
		if target.x >= 0:
			# 进攻方禁止自行指定出生横坐标。
			var area := _field.screen_rect(target)
			if not _plants:
				area = area.merge(_field.screen_rect(Vector2i(target.x, _field.plant_cell_manager.row_col.y - 1)))
			draw_rect(area, Color(1, 1, 0.68, 0.23))
			draw_rect(area, GOLD, false, 2)
	# 正常满血时不绘制血条，避免遮挡大量角色。
	for offset: int in range(0, _entities.size(), LanFieldSync.Slot.SIZE):
		# 仅包含生命值的记录才参与比例计算。
		var maximum := _entities[offset + LanFieldSync.Slot.MAX_HP]
		var hp := _entities[offset + LanFieldSync.Slot.HP] # 护具与本体的总耐久。
		if maximum <= 0 or hp >= maximum:
			continue
		# 两个阵营按实际落脚位置绘制血条。
		var plant := _entities[offset + LanFieldSync.Slot.KIND] == LanFieldSync.Kind.Plant
		var pos := _entity_position(offset) + Vector2(-20, 4) # 角色底部偏移。
		draw_rect(Rect2(pos, Vector2(40, 5)), INK)
		draw_rect(Rect2(pos + Vector2.ONE, Vector2(38.0 * maxi(0, hp) / maximum, 3)), Color.GREEN_YELLOW if plant else Color.SALMON)


## [param id] 的剩余次数同时受总名额与累计兵种上限约束。
func _remaining(id: int) -> int:
	return _rules.remaining(id, _state.wave, _state.deployed.get(id, 0), _state.quota)


## 显示场地指示与必要的阶段提示，终局演出和菜单由原版控件承担。
func _draw() -> void:
	if _state.is_empty() or _finished():
		return
	_draw_field()
	if _selected == TOOL:
		draw_rect(SHOVEL.grow(2), GOLD, false, 3)
	if _state.phase in [LanDefenseRules.Phase.Preparing, LanDefenseRules.Phase.Resting]:
		_label(Rect2(803, 10, 154, 32), ("布防 %d 秒" if _state.phase == LanDefenseRules.Phase.Preparing else "休整 %d 秒") % ceili(_state.seconds), 18, INK)
	if _stalled or Time.get_ticks_msec() < _notice_end:
		draw_rect(Rect2(337, 108, 392, 35), Color("#442515ee"))
		_label(Rect2(337, 108, 392, 35), "连接不稳定，等待房主同步…" if _stalled else _notice, 18, GOLD)
