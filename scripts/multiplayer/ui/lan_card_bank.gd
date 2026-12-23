## 单机选卡和战斗共用的卡槽外观。只取场景控件与卡片副本，费用和冷却由联机快照驱动。
extends Control

## 单机普通卡槽，包含阳光标牌、空槽、候选底板和开始按钮。
const NATIVE := preload("res://scenes/card_slot/card_slot_norm.tscn")
## 卡片在单机卡槽中的宽度及高度。
const CARD_SIZE := Vector2(50, 70)
## 候选板三块红框的纵向间距，单位为画布像素。
const ROW_STEP := 146
## 组框下方的波号字体。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 单机出战栏和资源数字。
var tray: PanelContainer
## 只在选角时挂载，战斗中为 null。
var chooser: TextureRect
## 固定槽位上的实际卡片，未选位置为空。
var cards: Array[Card] = []
## 当前阵营，植物保留阳光标牌，僵尸改用兵种头像。
var plants := false
## 固定槽位对应的解锁波次，植物全部为 0。
var groups := PackedInt32Array()
## 分组文字在解锁后点亮。
var titles: Array[Label] = []


## 从 [param rules] 读取槽位与分组，[param defense] 为植物方，[param choosing] 指定是否挂载候选板。
func setup(rules: LanDefenseRules, defense: bool, choosing: bool) -> void:
	plants = defense
	position = Vector2(133, 0)
	mouse_filter = MOUSE_FILTER_IGNORE
	var source := NATIVE.instantiate() # 入树前取出美术节点，避免注册单机存档及阳光事件。
	theme = source.theme
	tray = source.get_node("CardSlotBattle")
	source.remove_child(tray)
	tray.set_script(null)
	tray.position = Vector2.ZERO
	var list: HBoxContainer = tray.get_node("CardUiList") # 原场景使用连续等宽占位。
	var placeholder: Control = list.get_child(0) # 保留首个格子。
	for group: int in range(1 if plants else rules.config.waves.size()): # 每个分组宽度独立配置。
		var width := rules.config.plant_slots if plants else rules.config.waves[group].card_slots # 含空格。
		for column: int in range(width): # 新增格子始终向右追加。
			if not groups.is_empty():
				list.add_child(placeholder.duplicate())
			groups.append(group)
	cards.resize(groups.size())
	tray.size = Vector2(90 + 50 * groups.size(), 90)
	if choosing:
		chooser = source.get_node("CardSlotCandidate")
		source.remove_child(chooser)
		chooser.set_script(null)
		chooser.position = Vector2(0, 87)
		# 保留普通候选底板、清空与开始按钮，无翻页、读档及模仿卡。
		for child: Node in chooser.get_children():
			if child.name not in [&"CancalCardButton", &"TextureButton", &"ReCardButton"]:
				child.free()
		chooser.get_node("ReCardButton/Label").text = "离开房间"
	source.free()
	add_child(tray)
	if choosing:
		add_child(chooser)
	ignore_input(tray)
	if not plants:
		# 头像取自首张普通僵尸卡，用于区别于植物方的阳光。
		var avatar := AllCards.create_static_preview(ResourceCardReference.create(ResourceCardReference.CardType.Zombie, 1))
		var cover := Panel.new() # 覆盖原阳光标志，保留原卡槽边缘。
		var style := StyleBoxFlat.new() # 深色圆底。
		style.bg_color = Color("#472413")
		style.set_corner_radius_all(25)
		cover.add_theme_stylebox_override("panel", style)
		cover.position = Vector2(13, 8)
		cover.size = Vector2(51, 51)
		cover.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(cover)
		avatar.position = Vector2(25, 25)
		cover.add_child(avatar)
		for group: int in range(rules.config.waves.size()): # 波号和细红框在两种界面保持一致。
			_frame(group)
	set_amount(rules.config.starting_sun if plants else (0 if choosing else rules.config.waves[0].quota))


## 禁止 [param node] 及其子控件自行消耗指针事件，统一由联机操作层按真实卡槽判定。
static func ignore_input(node: Node) -> void:
	if node is Control:
		node.mouse_filter = MOUSE_FILTER_IGNORE
	for child: Node in node.get_children(): # 包括原卡牌上的透明按钮。
		ignore_input(child)


## 为零基组号 [param group] 添加不拦截鼠标的分组框。
func _frame(group: int) -> void:
	var frame := Panel.new() # 组框只占卡片四周的留白。
	var style := StyleBoxFlat.new() # 细红边，不挡头像与费用。
	style.draw_center = false
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.border_color = Color("#d33922")
	frame.add_theme_stylebox_override("panel", style)
	frame.position = slot(groups.find(group)).position - position - Vector2(0, 3)
	frame.size = Vector2(groups.count(group) * CARD_SIZE.x, 76)
	var label := Label.new() # 波号标签。
	label.text = ["第一波", "第二波", "第三波"][group]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(frame.size.x, 16)
	label.position.y = 73
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color("#ffe29c"))
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_color_override("font_outline_color", Color("#692219"))
	frame.add_child(label)
	ignore_input(frame)
	frame.z_index = 1
	add_child(frame)
	titles.append(label)


## 在候选板画出 [param group] 的横向分区，标题与上方对应，左上方留出卡面间距。
func frame_candidates(group: int) -> void:
	var frame := Panel.new() # 分区框不拦截候选卡点击。
	var style := StyleBoxFlat.new() # 保留原版木板纹理。
	style.draw_center = false
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.border_color = Color("#d33922")
	frame.add_theme_stylebox_override("panel", style)
	frame.position = Vector2(9, 14 + group * ROW_STEP)
	frame.size = Vector2(447, ROW_STEP - 7)
	var label := Label.new() # 小标题独立于卡片，不随选择变暗。
	label.text = titles[group].text
	label.position = Vector2(7, 4)
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color("#ffdf91"))
	label.add_theme_color_override("font_outline_color", Color("#4d2010"))
	label.add_theme_constant_override("outline_size", 4)
	frame.add_child(label)
	ignore_input(frame)
	chooser.add_child(frame)


## [param amount] 为本人的阳光、选卡时已选种数或战斗时累计可投放名额。
func set_amount(amount: int) -> void:
	tray.get_node("SunLabelControl/CurrSunValue").text = str(amount)


## 返回第 [param index] 格在上层选卡或战斗面板中的矩形。
func slot(index: int) -> Rect2:
	return Rect2(position + Vector2(78 + CARD_SIZE.x * index, 10), CARD_SIZE)


## 按 [param reference] 创建原版卡片，并按 [param choosing] 决定上下文。点击始终由上层处理。
func make_card(reference: ResourceCardReference, choosing: bool) -> Card:
	var card := AllCards.create_card(reference, Card.CardContext.Selection if choosing else Card.CardContext.Battle) # 独立副本。
	add_child(card)
	card.show()
	card.size = CARD_SIZE
	card.set_process(false)
	card.get_node("ProgressBar").hide()
	card.short_cut.hide()
	card.cost.visible = plants
	if not plants:
		# 覆盖普通卡面自带的阳光符号，僵尸方只显示数量或解锁提示。
		var strip := ColorRect.new() # 复用原费用区，避免误认为僵尸消耗阳光。
		strip.position = Vector2(3, 53)
		strip.size = Vector2(44, 15)
		strip.color = Color("#fffce1")
		card.add_child(strip)
		var count := Label.new() # 按兵种标出可用名额。
		count.name = "Stock"
		count.position = strip.position - Vector2(0, 2)
		count.size = strip.size
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count.add_theme_font_override("font", card.cost.get_theme_font("font"))
		count.add_theme_font_size_override("font_size", 14)
		count.add_theme_constant_override("outline_size", 0)
		count.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		count.add_theme_color_override("font_outline_color", Color.TRANSPARENT)
		count.add_theme_color_override("font_color", Color("#321e0b"))
		card.add_child(count)
	ignore_input(card)
	return card


## 把 [param reference] 的战斗卡固定在 [param index] 格，选卡移动由选卡面板管理。
func place(index: int, reference: ResourceCardReference) -> void:
	var card := make_card(reference, false) # 复用原版角色图与费用。
	cards[index] = card
	card.position = slot(index).position - position


## 根据 [param state] 的权威资源、[param rules] 的累计次数和 [param selected] 选中位刷新卡片。
func refresh(state: Dictionary, rules: LanDefenseRules, selected: int) -> void:
	set_amount(state.sun if plants else state.quota)
	for group: int in range(titles.size()): # 只高亮已开放的组。
		titles[group].modulate = Color("#ffde72") if group <= state.wave else Color("#c3bab3")
	for index: int in range(cards.size()): # 留空的格子没有遮罩。
		var card := cards[index] # 本机的显示副本。
		if card == null:
			continue
		var id := card.card_reference.content_id # 角色编号。
		var cd: float = (state.plants if plants else state.zombies).get(id, 0.0) # 剩余秒数。
		var duration := card.cool_time # 原版植物冷却。
		var disabled: bool = state.sun < card.sun_cost # 植物需费用足够。
		if not plants:
			var locked: bool = groups[index] > state.wave # 未解锁组不显示虚假的可用数字。
			var left := rules.remaining(id, state.wave, state.deployed.get(id, 0), state.quota) # 含结转。
			var stock: Label = card.get_node("Stock") # 小字号用于三字提示。
			stock.add_theme_font_size_override("font_size", 12 if locked else 14)
			stock.text = "未解锁" if locked else "×%d" % left
			disabled = locked or left <= 0 or state.phase != LanDefenseRules.Phase.Deploying
			if not locked:
				duration = rules.config.waves[state.wave].get_rule(id).cooldown_seconds
		var mask: ProgressBar = card.get_node("ProgressBar") # 单机冷却遮罩，由快照更新。
		mask.max_value = maxf(duration, 0.01)
		mask.value = cd
		mask.visible = cd > 0.0
		card.modulate = Color("#858585") if disabled or selected == index else Color.WHITE
