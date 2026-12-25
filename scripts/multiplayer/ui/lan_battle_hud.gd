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
enum Action { Plant, Deploy, Collect, Shovel, Cannon, CollectCoin }

## 原版铲子容器边界，位于十格种子栏右侧。
const SHOVEL := Rect2(730, 0, 76, 79)
## 铲子手持状态的特殊下标，不与任何卡槽共用。
const TOOL := -2
## 玉米炮瞄准使用独立状态，不占用植物卡槽。
const CANNON := -3
## 原版瞄准准星贴图，联机只显示图像，不调用单机输入脚本。
const CANNON_TARGET := preload("res://assets/image/main_game_item/CobCannon_target.png")

## 沿用大厅字体，数字与中文使用相同的度量。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 暖色卡片上的深色文字。
const INK := Color("#402b1e")
## 回合与操作提示的高亮色。
const GOLD := Color("#ffdf75")
## 僵尸阵营使用与阵营揭晓一致的淡紫色，最后五秒仍用红色警告。
const ZOMBIE_ACCENT := Color("#e0c4ff")
## 无效部署的短暂反馈目标；负数表示没有有效草坪格。
var _invalid_cell := Vector2i(-1, -1)
## 错误格轮廓结束的真实毫秒时间。
var _invalid_until := 0
## 与选卡界面共用同一条种子栏。
const BANK := preload("res://scripts/multiplayer/ui/lan_card_bank.gd")
## 原版战斗卡槽的木框贴图，布防倒计时复用边框而非绘制新风格矩形。
const COUNTDOWN_WOOD := preload("res://assets/image/ui/ui_card/SeedBank.png")
## 去掉阳光标牌后的九宫格木框，创建一次并随战斗界面释放。
var _countdown_wood: StyleBoxTexture
## 原版石质按钮外框，僵尸方布防及脑力牌共用。
const COUNTDOWN_STONE := preload("res://assets/image/ui/ui_main_game_menu/UI_BG/button_BG.png")
## 复用我是僵尸模式真实脑子图像。
const BRAIN_ICON := preload("res://assets/image/main_game_item/brain.png")
## 石牌九宫格，保留原图边角。
var _countdown_stone: StyleBoxTexture
## 脑力余额变动的真实时间，用于读数弹跳。
var _brain_change_ms := -1000
## 当前加点特效所用的增量与起始时间。
var _brain_added := 0
## 当前加点特效起始的真实毫秒。
var _brain_added_ms := -2000
## 倒计时切换到脑力余额的真实时间。
var _brain_switch_ms := -1000
## 只修改本局菜单节点的联机适配器。
const MENU := preload("res://scripts/multiplayer/ui/lan_match_menu.gd")
## 一整局保持固定顺序的卡槽；草坪加载前保持空引用，避免退出选卡时遗留游离节点。
var bank: BANK
## 音量、投降、暂停、催促和再战操作；草坪加载时才创建。
var menu: MENU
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
## 当前可见的实体记录，供阳光拾取使用。
var _entities := PackedInt32Array()
## 固定卡槽中的引用，null 表示空槽。
var _cards: Array[ResourceCardReference] = []
## 最近一次指针事件在本层的坐标；同步帧刷新预览时不重新查询系统鼠标。
var _pointer := Vector2.ZERO
## 当前随鼠标移动的原版角色静态图，植物和僵尸均共用。
var _held: Node2D
## 单机铲子随鼠标移动时的实际图形。
var _spade: RealShovel
## 当前高亮的预铲目标，移出格子或取消时恢复。
var _highlight: Plant000Base
## 选卡时的落点虚影，切换卡牌及取消选择时回收。
var _preview: Node2D
## 本次瞄准的玉米炮所在格，发送给房主重新检查是否已装填。
var _cannon_source := Vector2i(-1, -1)
## 已选卡槽下标，-1 代表空手，铲子与炮击使用负数专用状态。
var _selected := -1:
	set(value):
		if value == _selected:
			return
		_selected = value
		if not _state.is_empty():
			bank.refresh(_state, _rules, value)
		_change_hand()
## 仅本机可见的操作反馈。
var _notice := ""
## 操作反馈消失的本机时间，单位为毫秒。
var _notice_end := 0
## 暂时未收到主机帧时保留原场景，禁止积压陈旧操作。
var _stalled := false


## 按 [param stalled] 显示或取消网络等待提示。植物清空手持，僵尸暂时隐藏持卡并禁止积压操作。
func show_stall(stalled: bool) -> void:
	if _stalled != stalled:
		_stalled = stalled
		if stalled and _plants:
			_selected = -1
		_position_preview()
		queue_redraw()


## 根据房主确认的本人意愿 [param mine] 以及对手意愿 [param other] 更新结算按钮。
func show_votes(mine: bool, other: bool) -> void:
	menu.votes(mine, other)


## 绑定前院 [param field]、规则 [param rules] 和本机阵营 [param plants]，等待第一帧。
func setup(field: LanFrontField, rules: LanDefenseRules, plants: bool) -> void:
	_field = field
	_rules = rules
	_plants = plants
	_pointer = get_local_mouse_position()
	if not plants:
		# 原版出生标记在屏幕右侧之外。只平移进攻方镜头，保留与房主相同的出生点和行走距离。
		var spawn := field.zombie_manager.all_zombie_rows[0].zombie_create_position # 前院各行共享出生横坐标。
		field.camera_2d.global_position.x = maxf(field.camera_2d.global_position.x, spawn.global_position.x - size.x + 84.0)
		field.camera_2d.force_update_scroll()
	_cards = _rules.slots(plants)
	bank = BANK.new()
	add_child(bank)
	bank.setup(rules, plants, false)
	_countdown_wood = StyleBoxTexture.new()
	_countdown_wood.texture = COUNTDOWN_WOOD
	_countdown_wood.region_rect = Rect2(70, 0, COUNTDOWN_WOOD.get_width() - 70, COUNTDOWN_WOOD.get_height()) # 只使用卡片区域，避免重复阳光标牌。
	_countdown_wood.texture_margin_left = 14.0
	_countdown_wood.texture_margin_right = 12.0
	_countdown_wood.texture_margin_top = 10.0
	_countdown_wood.texture_margin_bottom = 10.0
	_countdown_stone = StyleBoxTexture.new()
	_countdown_stone.texture = COUNTDOWN_STONE
	_countdown_stone.texture_margin_left = 14.0
	_countdown_stone.texture_margin_right = 14.0
	_countdown_stone.texture_margin_top = 10.0
	_countdown_stone.texture_margin_bottom = 10.0
	for index: int in range(_cards.size()): # 原位保留未解锁和未选择的格子。
		if _cards[index] != null:
			bank.place(index, _cards[index])
	shovel = field.get_node("CanvasLayerCardSlot/CardSlotRoot/CardSlotContainer/ShovelContainer/UIShovel")
	shovel.reparent(self, false)
	shovel.position = SHOVEL.position
	shovel.visible = plants
	BANK.ignore_input(shovel)
	_spade = field.get_node("CanvasLayerTemp/RealShovel")
	_spade.reparent(self, false)
	_spade.z_index = 3
	_spade.set_process(false) # 与虚影共用同一指针事件，避免多视口下使用窗口外的坐标。
	_spade.change_is_using(false)
	flags = preload("res://scenes/ui/flag_progress_bar.tscn").instantiate()
	add_child(flags)
	flags.position = Vector2(890, 567)
	flags.create_flag(rules.config.waves.size())
	BANK.ignore_input(flags)
	menu = MENU.new()
	menu.z_index = 5
	add_child(menu)
	menu.setup(field, plants)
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
func fly_sun(point: Vector2, value: int, visual_value: int = 0) -> void:
	if not _plants or _finished():
		return
	var sun := SceneRegistry.SUN.instantiate() as Sun # 复用单机旋转和缩放。
	sun.allow_auto_collect = false
	sun.collected = true
	sun.visual_sun_value = visual_value # 飞行演出与地面阳光尺寸相同。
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
	if not _plants and not _state.is_empty():
		if _state.phase == LanDefenseRules.Phase.Preparing and state.phase != LanDefenseRules.Phase.Preparing:
			_brain_switch_ms = Time.get_ticks_msec()
		if _state.quota != state.quota:
			_brain_change_ms = Time.get_ticks_msec()
		if state.wave > _state.wave:
			_brain_added = _rules.config.waves[state.wave].quota
			_brain_added_ms = Time.get_ticks_msec()
	if _state.is_empty() or _state.phase != state.phase or _state.wave != state.wave:
		if state.phase == LanDefenseRules.Phase.Deploying:
			if not _state.is_empty() and _state.wave == state.wave and _state.phase == LanDefenseRules.Phase.Clearing:
				tell("可以继续进攻了")
			else:
				tell("第 %d 波开始" % (state.wave + 1))
		elif state.phase == LanDefenseRules.Phase.Clearing and not _plants:
			tell("暂时没有可投放的僵尸，等待战斗继续")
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
	if _plants and (state.pause_id != 0 or menu.page != MENU.Page.Closed):
		_selected = -1
	elif not _plants and _selected >= 0:
		# 名额以房主确认的当前累计剩余次数为准，连点发送期间不预扣。
		if _remaining(_cards[_selected].content_id) <= 0:
			_selected = -1
	menu.set_pause(state.pause_id != 0, state.pause_id == multiplayer.get_unique_id())
	if _selected != -1:
		_position_preview()
	bank.refresh(state, _rules, _selected)
	# 波次进度只显示开放阶段，不展示任何投放数字。
	var fraction := 0.0 # 临近下一组时逐渐逼近旗帜。
	var interval := _rules.config.waves[state.wave].unlock_seconds # 最后一组不再倒计时。
	if state.phase == LanDefenseRules.Phase.Clearing:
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


## 当前房主确认的末波允许僵尸连点；其他波次与植物卡一样单次投放后收卡。
func _keep_zombie_card() -> bool:
	return not _plants and _state.wave == 2


## [param index] 对应普通卡再次点击时取消；末波僵尸可在冷却时切换并持续持卡，越界忽略。
func _select(index: int) -> void:
	if index >= 0 and index < _cards.size() and _cards[index] != null and not _finished() and not _stalled:
		if not _plants and bank.groups[index] > _state.wave:
			tell("第 %d 波解锁" % (bank.groups[index] + 1))
			return
		if not _plants and _state.phase != LanDefenseRules.Phase.Deploying:
			tell("请等进攻阶段开始后再投放")
			return
		# 预先提示不可用卡牌，主机仍然独立执行同一操作的完整校验。
		var id := LanDefenseRules.card_key(_cards[index])
		var cd: float = (_state.plants if _plants else _state.zombies).get(id, 0.0) # 快照中的剩余秒数。
		if not _keep_zombie_card() and cd > 0.0:
			tell("冷却还剩 %d 秒" % ceili(cd))
			return
		if _plants and _state.sun < _state.get("plant_costs", {}).get(id, CharacterRegistry.PlantInfo[_cards[index].content_id][CharacterRegistry.PlantInfoAttribute.SunCost]):
			tell("阳光不足")
			return
		if not _plants and _remaining(id) <= 0:
			tell("免费库存已用完，脑力不足")
			return
		_selected = -1 if not _keep_zombie_card() and _selected == index else index
		SoundManager.play_other_SFX("tap2" if _selected == -1 else "seedlift")
		queue_redraw()


## 根据项目的单机卡槽动作解析 [param event]，未绑定时返回 -1。卡槽 10 对应主键盘的 0。
func _shortcut(event: InputEventKey) -> int:
	for index: int in range(mini(_cards.size(), 10)): # 空槽也占据固定按键，后组不会前移。
		if event.is_action_pressed("ShortcutKeys_Card%d" % (index + 1)):
			return index
	return -1


## 键盘 [param event] 沿用单机数字键和铲子映射，Esc 切换游戏菜单并取消当前手持，绝不离房。
func _input(event: InputEvent) -> void:
	if _state.is_empty() or _finished() or not event is InputEventKey or not event.pressed or event.echo:
		return
	_pointer = get_local_mouse_position()
	if event.keycode == KEY_ESCAPE:
		_selected = -1
		menu.toggle()
	elif menu.page != MENU.Page.Closed or _stalled or _state.pause_id != 0:
		return
	elif _plants and (event.is_action_pressed("ShortcutKeys_Shovel") or event.keycode == KEY_S):
		_selected = -1 if _selected == TOOL else TOOL
	else:
		var index := _shortcut(event) # 与鼠标点击共用阳光、冷却、波次和名额检查。
		if index < 0:
			return
		_select(index)
	queue_redraw()
	get_viewport().set_input_as_handled()


## 将鼠标 [param event] 转换为操作意图。右键取消，左键优先拾取阳光，其次使用选中的卡。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer = event.position
	if event is InputEventMouseMotion:
		_position_preview()
		queue_redraw()
	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if _selected != -1:
			SoundManager.play_other_SFX("tap2")
		_selected = -1
		queue_redraw()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		_click(event.position)


## 按逻辑屏幕坐标 [param point] 查找目标。服务器会再次检查阵营、卡组、坐标和资源。
func _click(point: Vector2) -> void:
	if _state.is_empty() or _finished() or _stalled or _state.pause_id != 0 or menu.page != MENU.Page.Closed:
		return
	# 在顶部卡槽选取角色。
	for index: int in range(_cards.size()):
		if _slot(index).has_point(point):
			_select(index)
			return
	if _plants:
		if SHOVEL.has_point(point):
			_selected = -1 if _selected == TOOL else TOOL
			queue_redraw()
			return
		if _selected == CANNON:
			var target := _field.hit_cell(point, false) # 调用方只能在真实草坪内瞄准。
			if target.x >= 0:
				var source_id := _cannon_source.x * _field.plant_cell_manager.row_col.y + _cannon_source.y # 编码炮的零基格子。
				_selected = -1
				command.emit(Action.Cannon, source_id, target, _state.wave)
				queue_redraw()
			return
		# 从后向前选择最上层的阳光或金币，同一编号只能由房主结算一次。
		for offset: int in range(_entities.size() - LanFieldSync.Slot.SIZE, -1, -LanFieldSync.Slot.SIZE):
			var kind := _entities[offset + LanFieldSync.Slot.KIND] # 区分阳光与未拾取的本局金币。
			if kind == LanFieldSync.Kind.Sunlight and _entity_position(offset).distance_to(point) <= 38.0:
				command.emit(Action.Collect, _entities[offset + LanFieldSync.Slot.ID], Vector2i.ZERO, _state.wave)
				return
			if kind == LanFieldSync.Kind.Coin and _entities[offset + LanFieldSync.Slot.SHIELD] == 0 and _entity_position(offset).distance_to(point) <= 24.0:
				command.emit(Action.CollectCoin, _entities[offset + LanFieldSync.Slot.ID], Vector2i.ZERO, _state.wave)
				return
		if _selected == -1:
			var source := _field.hit_cell(point, false) # 点任一炮轮均会返回同一玉米炮。
			var cannon := _field.plant_for_preview(source) as Plant048CobCannon
			if cannon != null:
				if cannon.is_bullet:
					_cannon_source = source
					_selected = CANNON
					tell("请选择玉米炮轰炸目标")
				else:
					tell("玉米炮正在装填")
				queue_redraw()
				return
	if _selected == -1 or point.y < 75:
		return
	# 植物需要具体格子，僵尸只取行。
	var target := _field.hit_cell(point, _zombie_lane_only())
	if target.x >= 0:
		if _selected == TOOL:
			var layer := _field.shovel_layer(target, point) # 该指针所在的层位，房主还会独立验证。
			if layer < 0:
				return
			_selected = -1
			command.emit(Action.Shovel, layer, target, _state.wave)
			queue_redraw()
			return
		if _plants and not _can_preview(target):
			_invalid_cell = target
			_invalid_until = Time.get_ticks_msec() + 380
			tell(_field.plant_rejection(_cards[_selected].content_id, target))
			return
		# 植物及前两波僵尸单次落地后收卡，末波由权威快照决定名额是否耗尽。
		var id := LanDefenseRules.card_key(_cards[_selected]) # 普通/模仿卡使用独立网络键。
		if not _plants:
			if not _zombie_can_input():
				return
			if not _field.can_deploy_lane(id, target.x):
				tell("该僵尸不能在此水陆线路部署")
				return
			if id == CharacterRegistry.ZombieType.Z014Bobsled and not _field.can_sled(target.x):
				tell("雪橇需要该行已经有冰道")
				return
			if id == CharacterRegistry.ZombieType.Z021Bungi and not _field.has_bungi_target(target):
				tell("请选择要偷取的植物")
				return
			if _remaining(id) <= 0:
				_selected = -1
				return
			var cd: float = _state.zombies.get(id, 0.0) # 主机确认的剩余冷却秒数。
			if cd > 0.0:
				tell("冷却还剩 %.1f 秒" % cd)
				return
		if not _keep_zombie_card():
			_selected = -1
		command.emit(Action.Plant if _plants else Action.Deploy, id, target, _state.wave)
		queue_redraw()


## 复用单机手持静态图的原始比例和半透明落点。切换手持物时一并清理上一次预铲高亮。
func _change_hand() -> void:
	_set_highlight(null)
	for visual: Node2D in [_held, _preview]: # 已有的随鼠标图和落点虚影。
		if is_instance_valid(visual):
			visual.hide()
			visual.queue_free()
	_held = null
	_preview = null
	if not is_instance_valid(_spade):
		return
	_spade.change_is_using(_selected == TOOL)
	shovel.get_node("Shovel").visible = _selected != TOOL
	if _selected == TOOL:
		SoundManager.play_other_SFX("shovel")
	elif _selected >= 0:
		var art := AllCards.create_static_preview(_cards[_selected]) # 使用独立副本，保持模板不变。
		if art == null or art.get_child_count() == 0:
			if art != null:
				art.free()
			return
		var character := art.get_child(0) as Node2D # 与单机 HM_Character 使用同一锚点和比例。
		character.scale = Vector2.ONE
		_preview = character.duplicate() as Node2D
		_preview.modulate.a = 0.5
		add_child(_preview)
		_held = art
		_held.z_index = 3
		if not _plants:
			# 随鼠标的小图避免挡住整行，出生点仍保留原比例预览。
			_held.scale = Vector2(0.65, 0.65)
		add_child(_held)
	_position_preview()


## 仅在预铲目标 [param plant] 改变时切换单机高亮，避免重复抬升层级。
func _set_highlight(plant: Plant000Base) -> void:
	if is_instance_valid(_highlight):
		if _highlight == plant:
			return
		_highlight.be_shovel_look_end()
	_highlight = plant
	if plant != null:
		plant.be_shovel_look()


## 从当前快照的占位及单机地形判断 [param target] 是否显示落点，真实种植由主机复核。
func _can_preview(target: Vector2i) -> bool:
	if _selected < 0 or not _field.valid_cell(target):
		return false
	var reference := _cards[_selected] # 模仿者目标、普通/紫卡及叠层均复用原版种植条件。
	return _field.can_plant_at(reference.content_id, target, reference.is_imitater)


## 普通僵尸按行投放；蹦极锁定草坪中的实际格子，植物与铲子仍选择格子。
func _zombie_lane_only() -> bool:
	return not _plants and (_selected < 0 or _cards[_selected].content_id != CharacterRegistry.ZombieType.Z021Bungi)


## [param target] 是否满足僵尸专属的目标要求；房主再次复核实际冰道及植株。
func _zombie_valid_target(target: Vector2i) -> bool:
	if target.x < 0 or not _zombie_can_input() or _selected < 0:
		return false
	var id := _cards[_selected].content_id # 选中僵尸的注册编号。
	if not _field.can_deploy_lane(id, target.x):
		return false
	if id == CharacterRegistry.ZombieType.Z014Bobsled:
		return _field.can_sled(target.x)
	if id == CharacterRegistry.ZombieType.Z021Bungi:
		return _field.has_bungi_target(target)
	return true


## 返回目前允许僵尸发送投放请求的阶段及连接状态；短暂停顿保留持卡，但隐藏虚影且不积压命令。
func _zombie_can_input() -> bool:
	return not _state.is_empty() and not _stalled and _state.pause_id == 0 \
			and menu.page == MENU.Page.Closed and _state.phase == LanDefenseRules.Phase.Deploying


## 移动时只读取本地状态。植物对齐格子锚点，僵尸预览与正式投放共用同行的出生标记。
func _position_preview() -> void:
	var point := _pointer # HUD 画布坐标。
	var target := _field.hit_cell(point, _zombie_lane_only()) # 越界时返回负下标。
	if _selected == TOOL:
		_spade.position = point
		_set_highlight(_field.plant_for_preview(target, _field.shovel_layer(target, point)))
		return
	if not is_instance_valid(_preview):
		return
	if is_instance_valid(_held):
		_held.position = point
		if not _plants:
			_held.visible = _zombie_can_input()
			var cooling := float(_state.zombies.get(_cards[_selected].content_id, 0.0)) > 0.0 # 冷却期仍持卡并灰显。
			_held.modulate = Color(0.6, 0.6, 0.6, 0.85) if cooling else Color.WHITE
			_preview.modulate = Color(0.6, 0.6, 0.6, 0.35) if cooling else Color(1, 1, 1, 0.5)
	_preview.visible = _can_preview(target) if _plants else _zombie_valid_target(target)
	if not _preview.visible:
		return
	if _plants:
		_preview.position = get_viewport().get_canvas_transform() * _field.plant_preview_position(_cards[_selected].content_id, target)
	else:
		if not _zombie_lane_only():
			var cell: PlantCell = _field.plant_cell_manager.all_plant_cells[target.x][target.y] # 原版实际目标格（包含屋顶斜面）。
			var point_world := Vector2(cell.global_position.x + cell.size.x / 2.0, _field.zombie_manager.all_zombie_rows[target.x].zombie_create_position.global_position.y)
			if is_instance_valid(_field.main_game_slope):
				point_world.y += _field.main_game_slope.get_all_slope_y(point_world.x)
			_preview.position = get_viewport().get_canvas_transform() * point_world
			return
		var row := _field.zombie_manager.all_zombie_rows[target.x] # 预览和生成都从行右侧入场。
		_preview.position = row.zombie_create_position.get_global_transform_with_canvas().origin


## 将实体记录 [param offset] 的世界位置换算到当前 HUD，兼容前院相机偏移。
func _entity_position(offset: int) -> Vector2:
	return get_viewport().get_canvas_transform() * LanFieldSync.point(_entities, offset)


## 在 [param box] 中居中画出 [param value]，使用 [param pixels] 字号及 [param color]。
func _label(box: Rect2, value: String, pixels: int, color := Color.WHITE) -> void:
	# 基线与字号对齐，卡牌和顶部读数共用。
	var origin := Vector2(box.position.x, box.get_center().y + pixels * 0.35)
	draw_string(FONT, origin, value, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, pixels, color)


## 在石牌或木牌的实际内框 [param box] 中绘制 [param value]，按真实字体度量限制 [param pixels] 字号。
## [param color] 为阵营文字色；使用真实基线而非估算偏移，避免字形与边框相交。
func _plaque_text(box: Rect2, value: String, pixels: int, color: Color) -> void:
	var font_size := pixels # 在安全区内向下适配字号，尤其是三位数和中文单位。
	while font_size > 10 and (FONT.get_height(font_size) > box.size.y or FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > box.size.x):
		font_size -= 1
	var origin := Vector2(box.position.x, box.get_center().y - FONT.get_height(font_size) * 0.5 + FONT.get_ascent(font_size)) # 真实文字行基线。
	draw_string(FONT, origin, value, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, color)


## 绘制进攻方目标行。血量由角色自带的血量组件根据房间选项显示。
func _draw_field() -> void:
	if _plants and _field.valid_cell(_invalid_cell) and Time.get_ticks_msec() < _invalid_until:
		var fade := clampf(float(_invalid_until - Time.get_ticks_msec()) / 380.0, 0.0, 1.0) # 错误轮廓轻闪后淡出，不修改落点。
		var box := _field.screen_rect(_invalid_cell) # 真实格子边界。
		draw_rect(box, Color(1.0, 0.35, 0.30, 0.16 * fade))
		draw_rect(box, Color(1.0, 0.35, 0.30, fade), false, 2.0)
	if not _plants and _selected >= 0 and _zombie_can_input():
		# 悬停时与投放共用同一行判定。
		var target := _field.hit_cell(_pointer, _zombie_lane_only())
		if _zombie_valid_target(target):
			# 进攻方禁止自行指定普通僵尸的出生横坐标。
			if _zombie_lane_only() and is_instance_valid(_field.main_game_slope):
				for column: int in range(_field.plant_cell_manager.row_col.y): # 斜坡逐格高亮，与点击区域一致。
					var box := _field.screen_rect(Vector2i(target.x, column)) # 单格边缘。
					draw_rect(box, Color(1, 1, 0.68, 0.23))
					draw_rect(box, GOLD, false, 1.5)
			else:
				var area := _field.screen_rect(target) # 平地保留原版整条路线描边。
				if _zombie_lane_only():
					area = _field.screen_rect(Vector2i(target.x, 0)).merge(_field.screen_rect(Vector2i(target.x, _field.plant_cell_manager.row_col.y - 1)))
				draw_rect(area, Color(1, 1, 0.68, 0.23))
				draw_rect(area, GOLD, false, 2)


## [param id] 的剩余可投放次数等于免费库存与可额外购买次数之和。
func _remaining(id: int) -> int:
	return _rules.remaining(id, _state.wave, _state.stock_used.get(id, 0), _state.quota)


## 显示场地指示与必要的阶段提示，终局演出和菜单由原版控件承担。
func _draw() -> void:
	if _state.is_empty() or _finished():
		return
	_draw_field()
	if _plants and _selected == CANNON:
		draw_texture(CANNON_TARGET, _pointer - CANNON_TARGET.get_size() * 0.5)
	if _plants and int(_state.get("coins", 0)) > 0:
		_label(Rect2(10, 560, 130, 28), "本局金币 %d" % _state.coins, 16, GOLD)
	if not _plants and _selected >= 0 and _zombie_can_input():
		var cd: float = _state.zombies.get(_cards[_selected].content_id, 0.0) # 当前持卡的实际剩余秒数。
		if cd > 0.0:
			var at := Vector2(clampf(_pointer.x + 12.0, 0.0, size.x - 92.0), clampf(_pointer.y + 18.0, 0.0, size.y - 26.0)) # 避开屏幕边缘的计时标签。
			var box := Rect2(at, Vector2(92, 26)) # 小型冷却提示。
			draw_rect(box, Color("#442515dd"))
			_label(box, "%.1f 秒" % cd, 15, GOLD)
	if _state.phase == LanDefenseRules.Phase.Preparing:
		# 开局在铲子与菜单之间的空位突出显示剩余时间，不遮住草坪与种子栏。
		var countdown := Rect2(809, 6, 146, 65) # 原有顶部提示区域，扩大读数高度。
		var seconds := maxi(0, ceili(_state.seconds)) # 主机权威剩余游戏秒，倍速与暂停沿用现有规则。
		var faction_color := GOLD if _plants else ZOMBIE_ACCENT # 阵营色只用于本地倒计时。
		var accent := Color("#ff7770") if seconds <= 5 else faction_color # 最后五秒使用红色提醒。
		draw_style_box(_countdown_wood if _plants else _countdown_stone, countdown)
		_plaque_text(Rect2(countdown.position + Vector2(13, 9), Vector2(120, 19)), "布防倒计时" if _plants else "进攻倒计时", 15, faction_color)
		_plaque_text(Rect2(countdown.position + Vector2(13, 29), Vector2(120, 27)), "%d 秒" % seconds, 24, accent)
	elif not _plants:
		var plaque := Rect2(809, 6, 146, 65) # 与进攻倒计时同一位置和尺寸。
		draw_style_box(_countdown_stone, plaque)
		var switched := clampf(float(Time.get_ticks_msec() - _brain_switch_ms) / 280.0, 0.0, 1.0) # 倒计时到读数渐显。
		var pulse := maxf(0.0, 1.0 - float(Time.get_ticks_msec() - _brain_change_ms) / 250.0) # 每次脑力变化轻跳。
		var color := Color(ZOMBIE_ACCENT, switched) # 仅透明度渐变，阵营紫色不变。
		var value := str(_state.quota) # 与图标组成居中的整体。
		var font_size := 28 + roundi(pulse) # 去除标题后增大读数，保持轻跳。
		var value_width := FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x # 数字真实测量宽度。
		var row_width := 32.0 + 8.0 + value_width # 大脑图标、间距及读数的组合宽度。
		var left := plaque.get_center().x - row_width * 0.5 # 整组在石牌中居中。
		var center_y := plaque.get_center().y # 图标与读数的共同垂直中心。
		draw_texture_rect(BRAIN_ICON, Rect2(left, center_y - 14, 32, 28), false, Color(1, 1, 1, switched))
		_plaque_text(Rect2(left + 40, center_y - 20 - pulse, value_width + 1, 40), value, font_size, color)
		var added_age := float(Time.get_ticks_msec() - _brain_added_ms) / 1000.0 # 波次新增资源提示的真实时间。
		if _brain_added > 0 and added_age < 1.1:
			var alpha := clampf((1.1 - added_age) * 3.0, 0.0, 1.0) # 末段淡出，同时保留深色描边。
			var origin := Vector2(809, 88 - added_age * 9.0) # 数字在石牌下方轻轻上浮。
			draw_string_outline(FONT, origin, "+%d" % _brain_added, HORIZONTAL_ALIGNMENT_CENTER, 146, 22, 4, Color(0.16, 0.10, 0.23, alpha))
			draw_string(FONT, origin, "+%d" % _brain_added, HORIZONTAL_ALIGNMENT_CENTER, 146, 22, Color(ZOMBIE_ACCENT, alpha))
	if _stalled or Time.get_ticks_msec() < _notice_end:
		draw_rect(Rect2(337, 108, 392, 35), Color("#442515ee"))
		_label(Rect2(337, 108, 392, 35), "连接不稳定，等待房主同步…" if _stalled else _notice, 18, GOLD)
