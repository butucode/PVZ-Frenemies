## 单机选卡和战斗共用的卡槽外观。只取场景控件与卡片副本，费用和冷却由联机快照驱动。
extends Control

## 联机选卡操作按钮的全幅标题布局。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 单机普通卡槽，包含阳光标牌、空槽、候选底板和开始按钮。
const NATIVE := preload("res://scenes/card_slot/card_slot_norm.tscn")
## 卡片在单机卡槽中的宽度及高度。
const CARD_SIZE := Vector2(50, 70)
## 无资源牌的木框边缘宽度，左上卡片与候选列对齐。
const EDGE := 14
## 组框下方的波号字体。
const FONT := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 原版我是僵尸的脑子素材，不引入额外美术。
const BRAIN := preload("res://assets/image/main_game_item/brain.png")
## 阵容揭晓只展示角色，不公开进攻价格与库存。
var _showcase := false
## 当前卡槽第一张卡距木框的横向偏移，单位为逻辑像素。
var _inset := EDGE
## 单机出战栏和资源数字。
var tray: PanelContainer
## 只在选角时挂载，战斗中为 null。
var chooser: TextureRect
## 固定槽位上的实际卡片，未选位置为空。
var cards: Array[Card] = []
## 只有植物方保留阳光图标、数字与收取落点。
var plants := false
## 本局用于卡面基础费用、冷却的配置；不修改单机卡模板。
var _match_config: ClassicDefenseConfig
## 固定槽位对应的解锁波次，植物全部为 0。
var groups := PackedInt32Array()
## 分组文字在解锁后点亮。
var titles: Array[Label] = []


## 从 [param rules] 读取槽位与分组，[param defense] 为植物方，[param choosing] 指定是否挂载候选板。
## [param showcase] 为双方共看的开场阵容，隐藏资源牌，仅展示角色和解锁分组。
func setup(rules: LanDefenseRules, defense: bool, choosing: bool, showcase := false) -> void:
	plants = defense
	_showcase = showcase
	_match_config = rules.config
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
	var show_sun := plants and not showcase # 公开展示时两行木框使用相同左边距。
	if not show_sun:
		tray.get_node("SunLabelControl").free()
		var wood := tray.get_theme_stylebox("panel").duplicate() as StyleBoxTexture # 仅裁切本局背景，保留原有九宫格拉伸。
		var texture_size := wood.texture.get_size() # 避开资源图标，使用卡片区自带的左边框。
		var cut := 70 # 从原图分隔木条处裁切，完整去掉阳光铭牌。
		wood.region_rect = Rect2(cut, 0, texture_size.x - cut, texture_size.y)
		wood.texture_margin_left = EDGE
		tray.add_theme_stylebox_override("panel", wood)
	_inset = 78 if show_sun else EDGE
	tray.size = Vector2(_inset + 12 + CARD_SIZE.x * groups.size(), 90)
	if choosing:
		chooser = source.get_node("CardSlotCandidate")
		source.remove_child(chooser)
		chooser.set_script(null)
		chooser.position = Vector2(0, 87)
		# 保留原版底板和基础按钮；启用模仿者时保留单机独立入口与选种弹层，实际逻辑由联机选卡接管。
		var keep := [&"CancalCardButton", &"TextureButton"] # 仅允许本局所需的控件入树。
		if plants and rules.config.allow_imitater:
			keep.append_array([&"ImitaterBG", &"AllImitaterCard"])
		for child: Node in chooser.get_children(): # 未启用的单机功能不入树。
			if child.name not in keep:
				child.free()
		for child: Node in chooser.get_children(): # 带独立标题的按钮按实际尺寸居中。
			if child is BaseButton:
				CAPTION.center(child)
	source.free()
	add_child(tray)
	if choosing:
		add_child(chooser)
	ignore_input(tray)
	if not plants:
		for group: int in range(rules.config.waves.size()): # 波号和细红框在两种界面保持一致。
			_frame(group)
	elif show_sun:
		set_amount(rules.config.starting_sun)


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


## 在 [param board] 的 [param bounds] 内画出 [param group] 的分区，标题和候选随同一容器滚动。
func frame_candidates(board: Control, group: int, bounds: Rect2) -> void:
	var frame := Panel.new() # 分区框不拦截候选卡点击。
	var style := StyleBoxFlat.new() # 保留原版木板纹理。
	style.draw_center = false
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.border_color = Color("#d33922")
	frame.add_theme_stylebox_override("panel", style)
	frame.position = bounds.position
	frame.size = bounds.size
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
	board.add_child(frame)


## 仅植物方更新阳光槽中的 [param amount]。
func set_amount(amount: int) -> void:
	tray.get_node("SunLabelControl/CurrSunValue").text = str(amount)


## 返回第 [param index] 格在上层选卡或战斗面板中的矩形。
func slot(index: int) -> Rect2:
	return Rect2(position + Vector2(_inset + CARD_SIZE.x * index, 10), CARD_SIZE)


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
	if plants:
		card.sun_cost = _match_config.plant_base_cost(reference.content_id)
		card.cool_time = _match_config.plant_base_cooldown(reference.content_id)
	if not plants and not _showcase:
		# 底部原有价格区保留快捷键空间，使用脑子图标与价格区分阳光。
		var strip := ColorRect.new() # 原版种子卡价格栏的底色。
		strip.name = "BrainStrip"
		strip.position = Vector2(3, 53)
		strip.size = Vector2(44, 15)
		strip.color = Color("#f3f1e5")
		card.add_child(strip)
		var icon := TextureRect.new() # 脑力币种标志。
		icon.texture = BRAIN
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.position = Vector2(17, 53)
		icon.size = Vector2(14, 14)
		card.add_child(icon)
		var price := Label.new() # 价格始终与共享余额分开。
		price.name = "BrainPrice"
		price.position = Vector2(30, 51)
		price.size = Vector2(17, 19)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price.add_theme_font_override("font", card.cost.get_theme_font("font"))
		price.add_theme_font_size_override("font_size", 14)
		price.add_theme_constant_override("outline_size", 0)
		price.add_theme_color_override("font_color", Color("#321e0b"))
		card.add_child(price)
		var count := Label.new() # 右上独立库存角标，遮罩上层始终可读。
		count.name = "Stock"
		count.position = Vector2(20, 3)
		count.size = Vector2(27, 15)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count.add_theme_font_override("font", FONT)
		count.add_theme_font_size_override("font_size", 12)
		var settings := LabelSettings.new() # 独立标签样式，避免继承单机卡面的绿色字体。
		settings.font = card.cost.get_theme_font("font")
		settings.font_size = 13
		settings.font_color = Color("#fff0d9")
		settings.outline_size = 3 # 使用原版风格的深色描边而不是遮挡立绘的矩形背景。
		settings.outline_color = Color("#4b3021")
		count.label_settings = settings
		card.add_child(count)
		var first := _match_config.group_for(reference.content_id) # 候选先显示首次解锁价格和库存。
		var rule := _match_config.waves[first].get_rule(reference.content_id) # 仅从本局配置读取。
		price.text = str(rule.brain_cost)
		count.text = "×%d" % rule.max_deployments
		count.visible = true
	ignore_input(card)
	return card


## 在 [param card] 的原版不可用遮罩上显示候选警告；[param blocked] 为真时显示「不适用」。
## 植物仅提示不推荐，选卡许可仍由联机面板及主机规则判定。
func warn_candidate(card: Card, blocked: bool) -> void:
	var mask: ProgressBar = card.get_node("ProgressBar") # 原版卡片冷却及不可用灰罩。
	mask.max_value = 1.0
	mask.value = 1.0
	mask.show()
	if blocked and card.has_node("Stock"):
		var stock: Label = card.get_node("Stock") # 禁选提示占用顶部，隐藏独立库存角标。
		stock.hide()
		card.get_node("BrainStrip").modulate = Color("#858585")
		# 不适用时遮罩覆盖价格区，但文字仍可辨认。
		card.move_child(mask, -1)
	var text := "不适用" if blocked else "不推荐" # 两个阵营共用顶部醒目提示，只区分语义。
	if card.has_node("CandidateWarning"):
		var existing: Label = card.get_node("CandidateWarning") # 已存在的提示只需更新内容和可见性。
		existing.text = text
		existing.show()
		return
	var warning := Label.new() # 共用顶部提示样式，不覆盖费用或数量栏。
	warning.name = "CandidateWarning"
	warning.text = text
	warning.position = Vector2(0, 1)
	warning.size = Vector2(CARD_SIZE.x, 17)
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning.add_theme_font_override("font", FONT)
	warning.add_theme_font_size_override("font_size", 11)
	warning.add_theme_color_override("font_color", Color("#ffdf91"))
	warning.add_theme_constant_override("outline_size", 3)
	warning.add_theme_color_override("font_outline_color", Color("#4d2010"))
	warning.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(warning)


## 消除 [param card] 的植物用途提示；已选择状态仍由候选本身的变暗效果表达。
func clear_candidate_warning(card: Card) -> void:
	card.get_node("ProgressBar").hide()
	if card.has_node("CandidateWarning"):
		card.get_node("CandidateWarning").hide()


## 把 [param reference] 的战斗卡固定在 [param index] 格，选卡移动由选卡面板管理。
func place(index: int, reference: ResourceCardReference) -> void:
	var card := make_card(reference, false) # 复用原版角色图与费用。
	if index < 10:
		card.set_shortcut((index + 1) % 10)
	if not plants:
		# 快捷键在价格条左侧独立显示。
		card.move_child(card.short_cut, -1)
	cards[index] = card
	card.position = slot(index).position - position


## 根据 [param state] 的权威资源、[param rules] 的累计次数和 [param selected] 选中位刷新卡片。
func refresh(state: Dictionary, rules: LanDefenseRules, selected: int) -> void:
	if plants:
		set_amount(state.sun)
	for group: int in range(titles.size()): # 只高亮已开放的组。
		titles[group].modulate = Color("#ffde72") if group <= state.wave else Color("#c3bab3")
	for index: int in range(cards.size()): # 留空的格子没有遮罩。
		var card := cards[index] # 本机的显示副本。
		if card == null:
			continue
		var id := LanDefenseRules.card_key(card.card_reference) # 普通卡、模仿卡独立缓存冷却。
		var cd: float = (state.plants if plants else state.zombies).get(id, 0.0) # 剩余秒数。
		var duration := card.cool_time # 原版植物冷却。
		if plants:
			card.sun_cost = int(state.get("plant_costs", {}).get(id, card.sun_cost)) # 紫卡费用由房主逐帧确定。
		var disabled: bool = state.sun < card.sun_cost # 植物需费用足够。
		if not plants:
			var locked: bool = groups[index] > state.wave # 未解锁组不显示虚假的可用数字。
			var spent: int = state.stock_used.get(id, 0) # 主机累计已使用的免费次数。
			var left := rules.stock_remaining(id, state.wave, spent) # 额外脑力购买不影响免费库存。
			var stock: Label = card.get_node("Stock") # 未解锁提示占满顶部，解锁后恢复右上角。
			stock.position.x = 3 if locked else 20
			stock.size.x = 44 if locked else 27
			stock.label_settings.font = FONT if locked else card.cost.get_theme_font("font")
			stock.label_settings.font_size = 11 if locked else 13
			stock.label_settings.font_color = Color("#ffdf91") if locked else Color("#fff0d9")
			stock.text = "未解锁" if locked else "×%d" % left
			stock.visible = true
			var price := rules.brain_cost(id, groups[index] if locked else state.wave) # 未开放也显示未来价格。
			card.get_node("BrainPrice").text = str(price)
			disabled = locked or rules.remaining(id, state.wave, spent, state.quota) <= 0 or state.phase != LanDefenseRules.Phase.Deploying
			if not locked:
				duration = rules.zombie_cooldown_duration(id, state.wave, state.wave_elapsed)
		var mask: ProgressBar = card.get_node("ProgressBar") # 单机冷却遮罩，由快照更新。
		mask.max_value = maxf(duration, 0.01)
		mask.value = cd
		mask.visible = cd > 0.0
		card.modulate = Color("#858585") if disabled or selected == index else Color.WHITE
