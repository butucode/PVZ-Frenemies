## 经典攻防开局选卡面板。阵容仅在本局有效，双方都确认后才创建草坪。
extends Control
class_name LanLoadoutPanel

## 提交 [param pages] 中各页的已选角色编号，每页按点击顺序排列。
signal submitted(pages: Array)
## 主动放弃本局并离开房间。
signal leave

## 前院底图与大厅一致。
const LAWN := preload("res://assets/image/background/background1.jpg")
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
## 当前错误、提示或锁定状态。
var _message := ""


## 使用 [param rules] 配置 [param is_plant] 对应阵营。新对局始终空槽，无单机存档读写。
func setup(rules: LanDefenseRules, is_plant: bool) -> void:
	_rules = rules
	plants = is_plant
	Global.global_read_data.ensure_almanac_loaded()
	add_child(_bank)
	_bank.setup(rules, plants, true)
	_bank.chooser.get_node("TextureButton").pressed.connect(_submit)
	_bank.chooser.get_node("ReCardButton").pressed.connect(leave.emit)
	_bank.chooser.get_node("CancalCardButton").pressed.connect(_clear)
	for group: int in range(1 if plants else rules.config.waves.size()): # 同屏展示全部候选。
		pages.append(PackedInt32Array())
		_pool.append_array(rules.pool(plants, group))
	if not plants or _pool.size() > COLUMNS * PLANT_STATIC_ROWS:
		_layout_candidates()
	for index: int in range(_pool.size()): # 实例化可供选择的卡片。
		# 本地引用只携带所属阵营与候选编号。
		var ref := ResourceCardReference.create(ResourceCardReference.CardType.Plant if plants else ResourceCardReference.CardType.Zombie, _pool[index])
		var card := _bank.make_card(ref, true) # 候选始终原位，选中后变暗。
		if _scroll == null:
			# 小卡池保留原版父节点、坐标及点击方式。
			card.position = _area(index).position - _bank.position
		else:
			card.reparent(_board, false)
			card.position = _candidate_position(index)
		if not plants:
			var group := rules.config.group_for(_pool[index]) # 兵种首次可用的波次。
			var wave := rules.config.waves[group] # 候选与上栏都显示首次解锁时的数量。
			card.get_node("Stock").text = "×%d" % wave.get_rule(_pool[index]).capacity(wave.quota)
		_candidates.append(card)
	# 按钮使用原生按下效果，点击候选由面板处理。
	_bank.chooser.mouse_filter = MOUSE_FILTER_IGNORE
	_bank.chooser.get_node("CancalCardButton").position = Vector2(20, 467)
	_bank.chooser.get_node("ReCardButton").position = Vector2(335, 467)
	queue_redraw()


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
		var count := _rules.pool(false, group).size() # 本波可供选择的所有新兵种。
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
	var group := _rules.config.group_for(_pool[index]) # 首次解锁波次。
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


## 使用 [param reason] 显示主机或本地校验结果；空字符串表示成功锁定。
func respond(reason: String) -> void:
	_locked = reason.is_empty()
	_message = "已锁定，等待对方…" if _locked else reason
	queue_redraw()


## 开始仅提交一次，主机仍会重新核对候选、分组及数量。
func _submit() -> void:
	if _locked:
		return
	if pages[0].is_empty():
		respond("请至少选择一张植物卡" if plants else "请至少选择一种第一波僵尸")
		return
	if not plants:
		var error := _rules.config.validate_attack(_rules.decode(false, pages)) # 预先提示阵容错误。
		if not error.is_empty():
			respond(error)
			return
	_locked = true
	_message = "正在确认…"
	queue_redraw()
	submitted.emit(pages.duplicate(true))


## 清空所有组的本地草稿，等待确认期间不可撤回。
func _clear() -> void:
	if not _locked:
		for group: int in range(pages.size()): # 独立重置每组。
			pages[group] = PackedInt32Array()
		_refresh()


## 点击 [param id] 切换选择，后续卡向本组最左侧空格靠拢。
func _toggle(id: int) -> void:
	var group := 0 if plants else _rules.config.group_for(id) # 每个兵种唯一的分组。
	var chosen: PackedInt32Array = pages[group] # 当前组内的选择顺序。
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
	var source := _pool.find(id) # 原候选位置不随上栏顺序变化。
	var candidate := _candidates[source] # 下方保留的底卡。
	var home := _area(source).position - _bank.position # 考虑候选区的滚动偏移。
	if not _moving.has(id):
		var copy := _bank.make_card(candidate.card_reference, true) # 本轮选卡只创建一次。
		copy.position = home
		if not plants:
			copy.get_node("Stock").text = candidate.get_node("Stock").text
		_moving[id] = copy
	var card := _moving[id] # 在原位置继续移动，避免重新从候选区飞入。
	if _flights.has(id):
		_flights[id].kill()
		_flights.erase(id)
	var selected := slot_index >= 0 # 负数表示撤回。
	if not selected and not _area(source).intersects(_candidate_viewport()):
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
	if selected or _scroll == null:
		var target := _bank.slot(slot_index).position - _bank.position if selected else home # 固定槽位或无滚动候选局部位置。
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
				var previous := old.card_reference.content_id # 仍留在组内的角色由新位置负责移动。
				if previous == id:
					continue
				if not chosen.has(previous):
					_move_card(previous, -1)
			_bank.cards[index] = null
			if id >= 0:
				_move_card(id, index)
				_bank.cards[index] = _moving[id]
	queue_redraw()


## 处理 [param event] 的退出快捷键，即使已锁定也可以离开。
func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		leave.emit()


## [param event] 只处理候选及已选卡片，按钮沿用原版点击动画。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		queue_redraw()
	if _locked or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	for index: int in range(_bank.cards.size()): # 顶部点击取消。
		if _bank.cards[index] != null and _bank.slot(index).has_point(event.position):
			_toggle(_bank.cards[index].card_reference.content_id)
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
	draw_texture_rect(LAWN, Rect2(-330, 0, 1400, 600), false)
	if _rules == null:
		return
	_caption(Vector2(723, 56), "植物方 · 选择植物" if plants else "僵尸方 · 选择僵尸", 326, 26)
	_caption(Vector2(620, 520), _message if not _message.is_empty() else "点击选择或取消，选好后点击一起摇滚吧", 442, 18)
