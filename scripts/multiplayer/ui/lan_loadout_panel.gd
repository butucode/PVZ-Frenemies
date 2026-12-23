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
	for index: int in range(_pool.size()): # 实例化可供选择的卡片。
		# 本地引用只携带所属阵营与候选编号。
		var ref := ResourceCardReference.create(ResourceCardReference.CardType.Plant if plants else ResourceCardReference.CardType.Zombie, _pool[index])
		var card := _bank.make_card(ref, true) # 候选始终原位，选中后变暗。
		card.position = _area(index).position - _bank.position
		if not plants:
			var group := rules.config.group_for(_pool[index]) # 选卡时标注首次解锁组。
			card.get_node("Stock").text = ["第一波", "第二波", "第三波"][group]
		_candidates.append(card)
	if not plants:
		for group: int in range(pages.size()): # 候选板左侧与上方组名对应。
			var heading := Label.new() # 使用游戏中文字体。
			heading.text = ["第一波", "第二波", "第三波"][group]
			heading.add_theme_font_override("font", FONT)
			heading.add_theme_font_size_override("font_size", 20)
			heading.add_theme_color_override("font_color", Color("#ffdd80"))
			heading.position = Vector2(46, 80 + group * 113)
			_bank.chooser.add_child(heading)
	# 按钮使用原生按下效果，点击候选由面板处理。
	_bank.chooser.mouse_filter = MOUSE_FILTER_IGNORE
	_bank.chooser.get_node("CancalCardButton").position = Vector2(20, 467)
	_bank.chooser.get_node("ReCardButton").position = Vector2(335, 467)
	queue_redraw()


## 返回 [param index] 候选的屏幕位置，植物每行八张，僵尸按首次解锁分行。
func _area(index: int) -> Rect2:
	if plants:
		return Rect2(147 + index % 8 * 55, 132 + floori(index / 8.0) * 71, 50, 70)
	var group := _rules.config.group_for(_pool[index]) # 同组从左到右排列。
	var first := _pool.find(_rules.pool(false, group)[0]) # 本行第一种兵。
	return Rect2(270 + (index - first) * 63, 146 + group * 113, 50, 70)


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


## 保留未动的卡片，只补充发生变化的槽位。
func _refresh() -> void:
	_message = ""
	for index: int in range(_bank.cards.size()): # 全部物理卡位，包括末尾空格。
		var group := _bank.groups[index] # 零基解锁组。
		var offset := index - _bank.groups.find(group) # 组内物理位置。
		var id: int = pages[group][offset] if offset < pages[group].size() else -1 # 空位不创建卡。
		var old := _bank.cards[index] # 即将替换的本地副本。
		if old != null:
			if old.card_reference.content_id == id:
				continue
			old.queue_free()
			_bank.cards[index] = null
		if id >= 0:
			var source := _pool.find(id) # 飞入动画起点。
			_bank.place(index, _candidates[source].card_reference, true, _area(source).position)
			if not plants:
				var rule := _rules.config.waves[group].get_rule(id) # 卡槽中标注首次开放时的上限。
				_bank.cards[index].get_node("Stock").text = "×%d" % rule.capacity(_rules.config.waves[group].quota)
	for card: Card in _candidates: # 已入槽的候选保留在原位置。
		var id := card.card_reference.content_id # 本地角色编号。
		card.modulate = Color("#777777") if pages[0 if plants else _rules.config.group_for(id)].has(id) else Color.WHITE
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
