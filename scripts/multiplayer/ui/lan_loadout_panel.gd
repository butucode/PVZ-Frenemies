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
## 选卡页主标题和按钮文字颜色。
const GOLD := Color("#ffdf75")
## 卡牌内容的深色文字。
const INK := Color("#392717")
## 确认卡组按钮位置，基于 1066×600 逻辑屏幕。
const LOCK := Rect2(726, 472, 236, 58)
## 离开大厅按钮位置。
const EXIT := Rect2(105, 476, 122, 48)
## 本人阵营，确定候选池、费用和页数。
var plants := false
## 各页已选角色，保存有序编号而非节点或资源。
var pages: Array = []
## 当前玩法参数和可同步角色白名单。
var _rules: LanDefenseRules
## 当前页下标，从 0 开始。
var _page := 0
## 当前页候选角色编号。
var _pool := PackedInt32Array()
## 当前页的角色缩略图，换页时销毁。
var _icons: Array[Node2D] = []
## 提交等待期间禁止改动阵容；主机明确拒绝后恢复。
var _locked := false
## 阵容不足、超出卡槽或等待对方的反馈。
var _message := ""


## 从 [param rules] 初始化 [param is_plant] 阵营的候选和推荐阵容，玩家可按顺序重新选择。
func setup(rules: LanDefenseRules, is_plant: bool) -> void:
	_rules = rules
	plants = is_plant
	Global.global_read_data.ensure_almanac_loaded()
	# 默认推荐射手、向日葵与坚果，卡池调整后优先保留可选项。
	for page: int in range(1 if plants else rules.config.waves.size()):
		# 进攻方按每波候选顺序推荐基础角色。
		var candidates := rules.pool(plants, page)
		var initial := candidates.slice(0, mini(3, _limit(page))) # 最多预选三种，提交前可取消。
		if plants and initial.size() == 3 and candidates.has(CharacterRegistry.PlantType.P004WallNut) \
				and not initial.has(CharacterRegistry.PlantType.P004WallNut):
			initial[2] = CharacterRegistry.PlantType.P004WallNut
		pages.append(initial)
	_open(0)


## 返回 [param page] 的最大卡槽数，防守方共享唯一牌组。
func _limit(page: int) -> int:
	return _rules.config.plant_slots if plants else _rules.config.waves[page].card_slots


## 返回第 [param index] 个候选的矩形，每行七张。
func _area(index: int) -> Rect2:
	return Rect2(103 + (index % 7) * 124, 163 + floori(index / 7.0) * 137, 114, 127)


## 返回第 [param page] 波的开局选卡页签区域，三页均可反复编辑到锁定为止。
func _tab(page: int) -> Rect2:
	return Rect2(104 + page * 292, 101, 274, 45)


## 切换到 [param page] 并重建静态预览，未提交的选择仍保留。
func _open(page: int) -> void:
	_page = page
	_message = ""
	_pool = _rules.pool(plants, page)
	# 上一页所有预览均为独立实例。
	for icon: Node2D in _icons:
		icon.queue_free()
	_icons.clear()
	# 根据本地卡牌身份生成缩略图，不使用单机解锁或存档。
	for index: int in range(_pool.size()):
		# 卡片类型由本人阵营决定。
		var reference := ResourceCardReference.create(ResourceCardReference.CardType.Plant if plants else ResourceCardReference.CardType.Zombie, _pool[index])
		var icon: Node2D = AllCards.create_static_preview(reference) # 每张候选的静态头像。
		icon.scale = Vector2.ONE * 1.5
		icon.position = _area(index).position + Vector2(57, 42)
		add_child(icon)
		_icons.append(icon)
	queue_redraw()


## [param reason] 为空表示主机已接受并等待对手，有错误时允许修改后重新提交。
func respond(reason: String) -> void:
	_locked = reason.is_empty()
	_message = "已锁定阵容，等待对方确认…" if _locked else reason
	queue_redraw()


## 锁住本地界面，等待房主返回完整校验结果。
func _submit() -> void:
	if _locked or not is_inside_tree():
		return
	if not plants:
		# 本地快速定位有问题的波次，提交后房主仍会独立校验全部阵容。
		var decks := _rules.decode(false, pages)
		if decks.is_empty():
			respond("本局候选列表无效")
			return
		# 所有页面同时确认，任何一页不足都不提交部分卡组。
		for page: int in range(decks.size()):
			# 次数之和必须能覆盖该波总名额。
			var reason := _rules.config.waves[page].validate_deck(decks[page])
			if not reason.is_empty():
				_open(page)
				respond(reason)
				return
	_locked = true
	_message = "正在确认阵容…"
	queue_redraw()
	submitted.emit(pages.duplicate(true))


## 选卡期间按 [param event] 中的 Esc 返回大厅，不把按键交给隐藏的房间界面。
func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		leave.emit()


## 处理 [param event] 中的点选和确认。等待期间仍可主动离开房间。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		queue_redraw()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_click(event.position)


## 根据 [param point] 命中当前页角色，重复点击即移除，新增按顺序追加。
func _click(point: Vector2) -> void:
	if EXIT.has_point(point):
		leave.emit()
		return
	if _locked:
		return
	if LOCK.has_point(point):
		_submit()
		return
	if not plants:
		# 切页不提交也不清除其他波已经选好的角色。
		for page: int in range(pages.size()):
			if _tab(page).has_point(point):
				_open(page)
				return
	# 命中候选卡后只修改本地草稿。
	for index: int in range(_pool.size()):
		if not _area(index).has_point(point):
			continue
		# 从当前页移除或追加同一角色，重新写回值数组。
		var chosen: PackedInt32Array = pages[_page]
		var slot := chosen.find(_pool[index]) # -1 表示尚未选中。
		_message = ""
		if slot >= 0:
			chosen.remove_at(slot)
		elif chosen.size() < _limit(_page):
			chosen.append(_pool[index])
		else:
			_message = "本页卡槽已满，请先取消一张"
		pages[_page] = chosen
		queue_redraw()
		return


## 从图鉴取得 [param id] 的本地名称，未编写条目时回退到注册表键名。
func _name_of(id: int) -> String:
	# 注册表名称是图鉴数据的索引。
	var key: String = CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.PlantName] if plants else CharacterRegistry.ZombieInfo[id][CharacterRegistry.ZombieInfoAttribute.ZombieName]
	return Global.global_read_data.data_almanac.get("Plant" if plants else "Zombie", {}).get(key, {}).get("名字", key)


## 在 [param box] 中绘制 [param value]，字号为 [param pixels]，颜色为 [param color]。
func _label(box: Rect2, value: String, pixels: int, color: Color) -> void:
	draw_string(FONT, Vector2(box.position.x, box.get_center().y + pixels * 0.35), value, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, pixels, color)


## 绘制本页候选、选择顺序和费用，提交期间显示等待信息。
func _draw() -> void:
	if _rules == null:
		return
	draw_texture_rect(LAWN, Rect2(-330, 0, 1400, 600), false)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(70, 31, 926, 536), Color("#3d2c21f9"))
	draw_rect(Rect2(70, 31, 926, 536), Color("#b28952"), false, 5)
	_label(Rect2(100, 47, 866, 50), "植物方 · 选择防守阵容" if plants else "僵尸方 · 进攻阵容", 32, GOLD)
	if plants:
		_label(Rect2(103, 104, 860, 38), "整局共用一套卡组，点击卡片选择或取消    已选 %d/%d" % [pages[0].size(), _limit(0)], 20, Color.WHITE)
	else:
		# 页面同时展示槽位和名额，避免把角色种类数误认为可投放数量。
		for page: int in range(pages.size()):
			draw_rect(_tab(page), Color("#745993") if _page == page else Color("#5c4836"))
			_label(_tab(page), "第 %d 波   已选 %d/%d   共 %d 只" % [page + 1, pages[page].size(), _limit(page), _rules.config.waves[page].quota], 18, Color.WHITE)
	# 高亮当前阵容，左上角显示最终卡槽顺序。
	for index: int in range(_pool.size()):
		# 当前卡片的角色和选中状态。
		var id := _pool[index]
		var area := _area(index) # 角色卡的屏幕矩形。
		var slot: int = pages[_page].find(id) # 当前卡片在本页出战卡组的位置。
		draw_rect(area, Color("#e2efb0") if slot >= 0 else Color("#beab8e"))
		draw_rect(area, Color("#94c94d") if slot >= 0 else Color("#85664d"), false, 3)
		if not _locked and area.has_point(get_local_mouse_position()):
			draw_rect(area.grow(2), GOLD, false, 2)
		if slot >= 0:
			draw_circle(area.position + Vector2(14, 14), 12, Color("#507520"))
			_label(Rect2(area.position, Vector2(28, 28)), str(slot + 1), 15, Color.WHITE)
		_label(Rect2(area.position + Vector2(0, 77), Vector2(114, 23)), _name_of(id), 17, INK)
		# 植物展示费用，僵尸显示当前波独立冷却。
		var detail: String
		if plants:
			detail = "阳光 %d" % CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.SunCost]
		else:
			# 上限为零表示只受整波名额限制。
			var rule := _rules.config.waves[_page].get_rule(id)
			detail = "%s秒  %s" % [str(rule.cooldown_seconds), "不限次" if rule.max_deployments == 0 else "限%d只" % rule.max_deployments]
		_label(Rect2(area.position + Vector2(0, 99), Vector2(114, 20)), detail, 14, INK)
	draw_rect(EXIT, Color("#79513c"))
	_label(EXIT, "离开房间", 18, Color.WHITE)
	draw_rect(LOCK, Color("#716457") if _locked else Color("#628831"))
	_label(LOCK, "已提交" if _locked else ("锁定阵容" if plants else "锁定全部三波"), 23, Color.WHITE)
	_label(Rect2(231, 466, 489, 64), _message if not _message.is_empty() or plants else "切换波次调整阵容，开战后不能再改", 17, GOLD)
