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

## 独立于角色槽位的铲子按钮和单机图标。
const SHOVEL := Rect2(657, 7, 57, 60)
## 仅作视觉提示，实际铲除由主机执行。
const SHOVEL_ICON := preload("res://assets/image/ui/ui_card/Shovel.png")
## 铲子手持状态的特殊下标，不与任何卡槽共用。
const TOOL := -2

## 沿用大厅字体，数字与中文使用相同的度量。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 暖色卡片上的深色文字。
const INK := Color("#402b1e")
## 回合与操作提示的高亮色。
const GOLD := Color("#ffdf75")
## 单行卡槽的起始横坐标，左侧保留资源区。
const CARDS_X := 111.0
## 战斗中确认离开的按钮位置，屏幕采用前院的 1066×600 逻辑分辨率。
const EXIT := Rect2(973, 16, 80, 42)
## 弹窗内返回大厅的按钮。
const ACCEPT := Rect2(437, 336, 192, 46)
## 结算时结束房间的独立按钮。
const QUIT := Rect2(342, 343, 169, 44)
## 结算时申请再来一局的按钮。
const AGAIN := Rect2(532, 343, 191, 44)
## 当前阶段的显示名称，顺序与规则枚举一致。
const PHASE_NAMES := ["布防", "进攻", "清场", "休整", "结束"]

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
## 当前卡槽内容，切波时更新。
var _cards: Array[ResourceCardReference] = []
## 按槽位存放静态角色缩略图，不触发动画或战斗。
var _icons: Array[Node2D] = []
## 选卡时的落点虚影，切换卡牌及取消选择时回收。
var _preview: Node2D
## 已选卡槽下标，-1 代表空手，铲子使用 [constant TOOL]。
var _selected := -1:
	set(value):
		if value == _selected:
			return
		_selected = value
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
## 是否正等待退出确认，弹窗不暂停联机对局。
var _confirm_exit := false
## 仅本机可见的操作反馈。
var _notice := ""
## 操作反馈消失的本机时间，单位为毫秒。
var _notice_end := 0
## 终局再战选择由主机确认，其他阶段保持默认值。
var _mine_again := false
## 对手已同意时显示邀请提示。
var _opponent_again := false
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
	_mine_again = mine
	_opponent_again = other
	queue_redraw()


## 绑定前院 [param field]、规则 [param rules] 和本机阵营 [param plants]，等待第一帧。
func setup(field: LanFrontField, rules: LanDefenseRules, plants: bool) -> void:
	_field = field
	_rules = rules
	_plants = plants
	queue_redraw()


## 用主机确认的 [param state] 和 [param entities] 刷新画面，不自行计算剩余资源。
func refresh(state: Dictionary, entities: PackedInt32Array) -> void:
	if state.phase == LanDefenseRules.Phase.Finished:
		_selected = -1
	if not _state.is_empty() and _state.phase != state.phase:
		if state.phase == LanDefenseRules.Phase.Clearing:
			tell("投放时间已到，剩余僵尸继续进攻" if state.expired[state.wave] > 0 else "本波已全部投放，等待清场")
		elif state.phase == LanDefenseRules.Phase.Resting:
			tell("防守成功，第 %d 波即将开始" % (state.wave + 2))
		elif state.phase == LanDefenseRules.Phase.Deploying:
			tell("第 %d 波开始，僵尸可以投放了" % (state.wave + 1))
	if _state.is_empty() or state.wave != _state.wave:
		_selected = -1
		_cards = _rules.deck(_plants, state.wave)
		# 释放过期卡槽，波间不会再要求玩家选卡。
		for icon: Node2D in _icons:
			icon.queue_free()
		_icons.clear()
		# 使用目录中的角色静态预览，每张牌只创建一次。
		for index: int in range(_cards.size()):
			# 缩略图的中心固定在卡槽上半部。
			var icon: Node2D = AllCards.create_static_preview(_cards[index])
			icon.position = Vector2(_slot(index).get_center().x, 29)
			add_child(icon)
			_icons.append(icon)
	if not _plants and state.phase != LanDefenseRules.Phase.Deploying:
		_selected = -1
	if not _state.is_empty() and state.sun > _state.sun and _plants:
		SoundManager.play_other_SFX("points")
	_state = state
	_entities = entities
	if _finished():
		_confirm_exit = false
		# 清场可能不到两秒就结束，结算后不再保留上一阶段的操作提示。
		_notice_end = 0
	queue_redraw()


## 将操作未成功的 [param reason] 显示两秒，不改变手中资源。
func tell(reason: String) -> void:
	_notice = reason
	_notice_end = Time.get_ticks_msec() + 2000
	queue_redraw()


## 返回当前是否已经收到主机胜负结论。
func _finished() -> bool:
	return not _state.is_empty() and _state.phase == LanDefenseRules.Phase.Finished


## 返回 [param index] 对应的逻辑区域，按可用空间和卡数调整间距。
func _slot(index: int) -> Rect2:
	# 卡槽区右侧保留波次、计时和退出操作。
	var step := minf(66.0, (544.0 if _plants else 604.0) / maxi(1, _cards.size()))
	return Rect2(CARDS_X + step * index, 5, step - 4, 65)


## [param index] 对应的卡槽被再次点击时取消，超出实际卡数时忽略。
func _select(index: int) -> void:
	if index >= 0 and index < _cards.size() and not _confirm_exit and not _finished() and not _stalled:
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
			tell("该兵种本波已用完")
			return
		_selected = -1 if _selected == index else index
		queue_redraw()


## 键盘 [param event] 支持数字键选卡和 Esc 取消或确认离开。
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _selected != -1 and not _finished():
				_selected = -1
			elif _finished():
				leave.emit()
			else:
				_confirm_exit = not _confirm_exit
			queue_redraw()
		elif event.keycode == KEY_S and _plants and not _confirm_exit and not _finished() and not _stalled:
			_selected = -1 if _selected == TOOL else TOOL
			queue_redraw()
		elif event.keycode >= KEY_0 and event.keycode <= KEY_9:
			_select(9 if event.keycode == KEY_0 else event.keycode - KEY_1)
		else:
			return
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
		_confirm_exit = false
		queue_redraw()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		_click(event.position)


## 按逻辑屏幕坐标 [param point] 查找目标。服务器会再次检查阵营、卡组、坐标和资源。
func _click(point: Vector2) -> void:
	if _finished():
		if QUIT.has_point(point) or EXIT.has_point(point):
			leave.emit()
		elif AGAIN.has_point(point) and not _mine_again:
			rematch.emit()
		return
	if _confirm_exit:
		if ACCEPT.has_point(point):
			leave.emit()
		else:
			_confirm_exit = false
			queue_redraw()
		return
	if EXIT.has_point(point):
		_selected = -1
		_confirm_exit = true
		queue_redraw()
		return
	if _state.is_empty() or _stalled:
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


## 兵种 [param id] 同时受到整波名额和单兵种上限限制，返回当前还能投放的次数。
func _remaining(id: int) -> int:
	# 只读取当前波的额度和使用记录。
	var wave := _rules.config.waves[_state.wave]
	return mini(_state.quota, wave.get_rule(id).capacity(wave.quota) - _state.deployed.get(id, 0))


## 绘制 [param index] 的费用或剩余名额，冷却秒数优先显示。
func _draw_card(index: int) -> void:
	# 使用卡牌身份查询本机已校验的配置。
	var id := _cards[index].content_id
	var area := _slot(index) # 当前卡片背景和命中区域。
	var cooldown: float = (_state.plants if _plants else _state.zombies).get(id, 0.0) # 单卡剩余冷却秒数。
	var value: int # 植物的费用或兵种本波还能使用的次数。
	if _plants:
		value = CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.SunCost]
	else:
		value = _remaining(id)
	# 变暗仅为提示，最终能否使用由主机判断。
	var locked: bool = cooldown > 0.0 or (_state.sun < value if _plants else value <= 0 or _state.phase != LanDefenseRules.Phase.Deploying)
	_icons[index].modulate = Color("#929292") if locked else Color.WHITE
	draw_rect(area, Color("#988873") if locked else Color("#f3dda1"))
	draw_rect(area, GOLD if _selected == index else Color("#754d31"), false, 3)
	if _selected == index:
		draw_rect(Rect2(area.position.x, 69, area.size.x, 5), GOLD)
	elif not locked and area.has_point(get_local_mouse_position()):
		draw_rect(area, Color("#fbf4c9"), false, 2)
	_label(Rect2(area.position + Vector2(0, 44), Vector2(area.size.x, 18)),
			"%d秒" % ceili(cooldown) if cooldown > 0.0 else (str(value) if _plants else "×%d" % value), 15, INK)


## 在房屋左侧显示三波实际投放进度。剩余名额与场上存活数分开显示，清场中仍有可能进屋。
func _draw_progress() -> void:
	draw_rect(Rect2(8, 89, 131, 158), Color("#30271be6"))
	_label(Rect2(9, 94, 129, 24), "投放进度", 17, GOLD)
	# 绿色为已经投放的名额，未用或超时收回的部分保持灰色。
	for page: int in range(_rules.config.waves.size()):
		# 进度按该波的固定总额度计算。
		var limit := _rules.config.waves[page].quota
		var top := 119 + page * 29 # 每一行的纵向起点。
		_label(Rect2(11, top, 125, 20), "第%d波    %d/%d" % [page + 1, _state.used[page], limit], 14, GOLD if page == _state.wave else Color.WHITE)
		draw_rect(Rect2(19, top + 21, 109, 4), Color("#897a68"))
		draw_rect(Rect2(19, top + 21, 109.0 * _state.used[page] / limit, 4), Color("#98d55a"))
	_label(Rect2(9, 211, 129, 25), "场上 %d 只" % _state.alive, 17, Color.WHITE)


## 顶栏、场地指示及独立的加载、退出和结算提示。对局结束后保留最终场地。
func _draw() -> void:
	if not _state.is_empty():
		_draw_field()
	draw_rect(Rect2(0, 0, size.x, 75), Color("#38291ff7"))
	draw_rect(Rect2(0, 73, size.x, 3), Color("#996538"))
	_label(Rect2(4, 7, 101, 24), "植物方" if _plants else "僵尸方", 20, Color("#bcf777") if _plants else Color("#d1bdff"))
	_label(EXIT, "离开", 19, GOLD)
	draw_rect(EXIT, Color("#95734e"), false, 2)
	if _state.is_empty():
		_label(Rect2(200, 12, 670, 54), "正在等待双方进入草坪…", 22)
	else:
		_draw_progress()
		_label(Rect2(4, 35, 101, 31), "阳光 %d" % _state.sun if _plants else "名额 %d" % _state.quota, 18, GOLD)
		# 按玩家实际出战顺序显示卡牌。
		for index: int in range(_cards.size()):
			_draw_card(index)
		if _plants:
			draw_rect(SHOVEL, GOLD if _selected == TOOL else Color("#926e45"))
			draw_texture_rect(SHOVEL_ICON, SHOVEL.grow(-4), false)
		# 中途进屋会保留投放剩余时间，结算时只显示终局阶段。
		var clock := "  %d秒" % ceili(_state.seconds) if not _finished() and _state.seconds > 0.0 else ""
		_label(Rect2(722, 5, 242, 32), "第 %d/%d 波   %s%s" % [_state.wave + 1, _rules.config.waves.size(), PHASE_NAMES[_state.phase], clock], 19, GOLD)
		if not _finished():
			_label(Rect2(722, 39, 242, 25), "点格种植 · 点击阳光收取" if _plants else "选择卡牌 · 点击整行投放", 15)
	if _stalled or Time.get_ticks_msec() < _notice_end:
		draw_rect(Rect2(337, 83, 392, 35), Color("#442515ee"))
		_label(Rect2(337, 83, 392, 35), "连接不稳定，等待房主同步…" if _stalled else _notice, 18, GOLD)
	if _finished() or _confirm_exit:
		draw_rect(Rect2(0, 75, size.x, size.y - 75), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(313, 204, 440, 204), Color("#422e22"))
		draw_rect(Rect2(313, 204, 440, 204), Color("#bb8c59"), false, 4)
		# 本机依据同一获胜阵营给出结果，不重新判胜。
		var title := "确定离开房间？"
		var hint := "对战仍在进行，点击窗外继续" # 等待确认期间不暂停。
		if _finished():
			# 胜方固定，双方的标题分别展示胜负。
			var defended: bool = _state.winner == BattleModeBase.Faction.Plant
			title = "你赢了！" if _plants == defended else "你输了"
			hint = "植物守住了全部进攻" if defended else "僵尸突破防线，进入了房子"
		_label(Rect2(323, 228, 420, 48), title, 34, GOLD)
		_label(Rect2(323, 279, 420, 37), hint, 19)
		if _finished():
			draw_rect(QUIT, Color("#89543d"))
			_label(QUIT, "离开房间", 19)
			draw_rect(AGAIN, Color("#65624b") if _mine_again else Color("#61832b"))
			_label(AGAIN, "等待对方…" if _mine_again else ("接受再战" if _opponent_again else "再来一局"), 19)
		else:
			draw_rect(ACCEPT, Color("#61832b"))
			_label(ACCEPT, "离开房间", 20)
