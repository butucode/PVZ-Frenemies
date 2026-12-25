## 白天前院的经典三波攻防规则。三波共用一块草坪，植物方只在开局选卡一次。
extends BattleModeConfig
class_name ClassicDefenseConfig

## 经典模式要求开局一次提交三组进攻卡片，其他对战模式不受此限制。
const WAVE_COUNT: int = 3

@export_group("防守方")
## 植物方开局可用阳光，波间不重置。
@export_range(0, 9999, 25, "or_greater") var starting_sun: int = 50
## 普通阳光的本模式实际面值，视觉仍采用原单机 25 阳光尺寸。
@export_range(1, 9999, 1, "or_greater") var normal_sun_value: int = 25
## 阳光菇幼年小阳光的本模式实际面值，视觉仍为原单机 15 阳光尺寸。
@export_range(1, 9999, 1, "or_greater") var small_sun_value: int = 15
## 首枚天降阳光的随机间隔（游戏秒，最短、最长）。
@export var first_day_sun_interval: Vector2 = Vector2(3.0, 5.0)
## 后续天降阳光的随机间隔（游戏秒，最短、最长）。
@export var repeat_day_sun_interval: Vector2 = Vector2(8.0, 10.0)
## 每行开局是否有一辆小推车，消耗后不随波次补充。
@export var lawn_mowers: bool = true
## 整局共用的植物卡槽数上限，与普通卡槽的容量范围一致。
@export_range(1, 15) var plant_slots: int = 10
## 双方使用相同的房间配置，不从各自的单机解锁记录中推导候选植物。
@export var plant_pool: Array[CharacterRegistry.PlantType] = []
## 是否允许额外用一个槽位携带候选植物的模仿卡；最多一张。
@export var allow_imitater: bool = false
## 本模式的独立植物阳光与冷却覆盖；没有登记的卡都沿用单机注册原值。
@export var plant_cost_overrides: Dictionary[int, int] = {}
## 仅登记特别需要试验平衡的卡，单位游戏秒。
@export var plant_cooldown_overrides: Dictionary[int, float] = {}

@export_group("进攻节奏")
## 开局植物可以布防、僵尸尚不能投放的游戏秒数，0 表示直接开放首波。
@export_range(0.0, 300.0, 1.0, "or_greater") var preparation_seconds: float = 15.0
## 按进攻顺序排列的三波配置，下标 0 对应第一波。
@export var waves: Array[DefenseWaveConfig] = []
## 暂停时由房主随机抽取并发送短句，空列表使用默认提醒。文案不影响规则握手。
@export var reminders := PackedStringArray()


## 将 [param original] 的单机原始阳光面值映射为本模式实际奖励。
## 未配置的特殊面值保持原值，不修改植物生产间隔、数量或单机资源。
func sun_reward(original: int) -> int:
	match original:
		25: return normal_sun_value
		15: return small_sun_value
	return original


## 返回经典攻防战面向新手的玩法说明。只动态插入玩家需要的当前规则数值。
func get_rulebook() -> Dictionary:
	if waves.size() < 2 or waves[0] == null or waves[1] == null:
		return {} # 不完整配置不展示误导性的玩法说明。
	var mower := "每条路尽头的小推车只能救场一次。" if lawn_mowers else "" # 反映本局是否有小推车。
	var first := _wave_time_text(waves[0].unlock_seconds) # 第一波的自动解锁时限。
	var second := _wave_time_text(waves[1].unlock_seconds) # 第二波的自动解锁时限。
	return {
		"title": display_name + " · 玩法说明",
		"intro": "两人准备好后，随机分为植物方和僵尸方。植物守屋，僵尸分三波进攻。",
		"roles": [
			{"title": "植物方 · 守住房子", "color": Color("#416121"),
				"body": "开局选好最多%d张植物卡，有%d点阳光和%d秒布防时间。\n点击阳光收集（普通阳光%d点），再选植物卡，点击草坪上的格子种下。向日葵能产阳光，豌豆射手能打同一路的僵尸。\n%s" % [plant_slots, starting_sun, roundi(preparation_seconds), normal_sun_value, mower],
				"win": "守到第三波。等对手再也派不出僵尸，并消灭场上全部僵尸，你就赢了。"},
			{"title": "僵尸方 · 闯进房子", "color": Color("#584278"),
				"body": "开局一次选好三波要用的僵尸，后两组随波次解锁。等植物方布防结束，选一张僵尸卡，点击想进攻的那一路。\n卡上的 ×N 是这种僵尸还能免费派出的数量，用完后才会按卡底的价格扣脑力。每波都有新补给，没用完的免费次数和脑力都能留到下一波。",
				"win": "不论第几波，只要一只僵尸从任意一路闯进房子，你就立刻获胜。"},
		],
		"flow": "前两波分别最多%s、%s；无兵可派且场上清空时也会提前进入下一波。第三波不限时。" % [first, second],
	}


## 将 [param seconds] 的游戏秒转换为玩家容易理解的波次时间。
func _wave_time_text(seconds: float) -> String:
	var minutes := floori(seconds / 60.0) # 整分钟部分。
	var rest := roundi(seconds) % 60 # 不满一分钟的剩余秒数。
	if minutes == 0:
		return "%d秒" % rest if rest > 0 else "不限时"
	return "%d分钟" % minutes if rest == 0 else "%d分%d秒" % [minutes, rest]




## 返回兵种 [param id] 首次开放的零基组号，未配置时返回 -1。
func group_for(id: int) -> int:
	for index: int in range(waves.size()): # 已按进攻先后排列。
		if waves[index].get_rule(id) != null:
			return index
	return -1


## 返回 [param id] 在白天前院不推荐选择的原因；植物仍可选，落地使用原版逐格条件。
func plant_warning(id: int) -> String:
	match id:
		12:
			return "不推荐用于本关：当前没有墓碑"
		17, 20, 25, 44:
			return "不推荐用于本关：需要水域"
		26:
			return "不推荐用于本关：当前没有浓雾"
		34:
			return "不推荐用于本关：当前不是屋顶"
		9, 10, 11, 13, 14, 15, 16, 32, 43:
			return "白天会睡觉，需要咖啡豆唤醒"
	return ""


## 返回 [param id] 在本模式的基础阳光消耗；保留注册表默认值，只覆盖显式配置卡。
func plant_base_cost(id: int) -> int:
	return int(plant_cost_overrides.get(id, CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.SunCost]))


## 返回 [param id] 的独立基础冷却（游戏秒）；未设置的普通卡继续使用单机值。
func plant_base_cooldown(id: int) -> float:
	return float(plant_cooldown_overrides.get(id, CharacterRegistry.PlantInfo[id][CharacterRegistry.PlantInfoAttribute.CoolTime]))


## 判断普通僵尸 [param id] 是否适合当前白天草坪；水路专属兵种不进入阵容。
## 按真实注册的行属性判断，雪橇与蹦极的动态条件由落地处理。
func zombie_selectable(id: int) -> bool:
	return CharacterRegistry.ZombieInfo.has(id) and id != 1001 \
			and CharacterRegistry.ZombieInfo[id][CharacterRegistry.ZombieInfoAttribute.ZombieRowType] != CharacterRegistry.ZombieRowType.Pool


## 返回 [param id] 的地形禁止或特殊部署提示；空串表示没有额外提示。
func zombie_warning(id: int) -> String:
	if not zombie_selectable(id):
		return "不适用：当前地图没有泳池" if id in [12, 15] else "不适用：特殊玩法角色"
	match id:
		11:
			return "鸭圈僵尸可在陆地行走"
		14:
			return "需要冰车制造的冰道，并携带冰车"
		21:
			return "需要选择一个有效植物所在格"
	return ""


## 校验 [param decks] 的固定分组及每次累积解锁后的可用兵种，返回首个错误或空串。
func validate_attack(decks: Array) -> String:
	if decks.size() != waves.size():
		return "请一次提交三组僵尸。"
	var unlocked: Array[ResourceCardReference] = [] # 前面已选的兵种继续参与后续波次。
	for index: int in range(waves.size()): # 槽位限制只作用于这一组的新增卡。
		if decks[index].size() > waves[index].card_slots:
			return "第 %d 组已满。" % (index + 1)
		for card: ResourceCardReference in decks[index]: # 不接受跨组重复、地图不适用或提前解锁。
			if card.card_type != ResourceCardReference.CardType.Zombie or not zombie_selectable(card.content_id):
				return "所选僵尸不适用当前地图。"
			if group_for(card.content_id) != index:
				return "僵尸须放入首次解锁的分组。"
			unlocked.append(card)
		var reason := waves[index].validate_deck(unlocked) # 还会检查同组重复、身份和容量。
		if not reason.is_empty():
			return "第 %d 波：%s" % [index + 1, reason]
	var selected_ids := PackedInt32Array() # 用完整锁定阵容核对冰道依赖关系。
	for card: ResourceCardReference in unlocked:
		selected_ids.append(card.content_id)
	if selected_ids.has(14) and not selected_ids.has(13):
		return "选择雪橇僵尸时请同时携带冰车僵尸。"
	return ""


## 返回经典三波攻防的固定标识，供房间区分不同玩法。
func get_mode_id() -> StringName:
	return &"classic_defense"


## 使用前院攻防战控制器，其他玩法可挂载自己的战场和同步逻辑。
func get_battle_scene_path() -> String:
	return "res://scenes/multiplayer/lan_battle.tscn"


## 按候选卡和波次顺序编码本局规则。仅在配置校验通过后调用，不解码远端资源。
func get_room_rules() -> PackedByteArray:
	# 双方共同使用的防守设置与进攻节奏。
	var rules := [starting_sun, normal_sun_value, small_sun_value, first_day_sun_interval, repeat_day_sun_interval, lawn_mowers, plant_slots, plant_pool, allow_imitater,
			preparation_seconds]
	var plant_overrides := [] # 按相同候选顺序写入真实的独立费用与冷却覆盖。
	for id: int in plant_pool:
		plant_overrides.append([id, plant_base_cost(id), plant_base_cooldown(id)])
	rules.append(plant_overrides)
	# 每波独立比较名额、槽位、解锁间隔和完整兵种池。
	for wave: DefenseWaveConfig in waves:
		# 保持兵种与其独立限制的对应关系。
		var pool := []
		# 同一兵种跨波出现时分别写入各波参数。
		for rule: ZombieDeploymentRule in wave.candidates:
			pool.append([rule.zombie_type, rule.cooldown_seconds, rule.opening_delay_seconds, rule.max_deployments, rule.brain_cost])
		rules.append([wave.quota, wave.card_slots, wave.unlock_seconds, wave.cooldown_start_multiplier,
				wave.cooldown_end_multiplier, wave.cooldown_ramp_seconds, pool])
	return var_to_bytes(rules)


## 校验前院卡池和三波配置；返回全部问题，不读取场景树、存档或本地解锁状态。
func validate() -> PackedStringArray:
	# 保留公共规则的校验结果。
	var errors := super.validate()
	if starting_sun < 0:
		errors.append("初始阳光不能为负数。")
	if normal_sun_value <= 0 or small_sun_value <= 0 or small_sun_value > normal_sun_value:
		errors.append("普通和小阳光面值必须为正，小阳光不能大于普通阳光。")
	# 天降随机间隔必须为有限正数，且最大值不小于最小值。
	for interval: Vector2 in [first_day_sun_interval, repeat_day_sun_interval]:
		if not interval.is_finite() or interval.x <= 0.0 or interval.y < interval.x:
			errors.append("天降阳光间隔必须是有效的正数范围。")
	if plant_slots < 1 or plant_slots > 15 or plant_slots > plant_pool.size():
		errors.append("植物卡槽数必须在 1 至 15 之间，且不能超过候选植物数。")
	# 候选池只存具体角色，模仿修饰在玩家选卡时确定。
	var plants: Dictionary[int, bool] = {}
	# 逐个核对静态注册表，排除模仿入口及花园幼苗。
	for plant_type: CharacterRegistry.PlantType in plant_pool:
		if not CharacterRegistry.PlantInfo.has(plant_type) or plant_type in [
			CharacterRegistry.PlantType.P999Imitater, CharacterRegistry.PlantType.P1000Sprout
		]:
			errors.append("植物编号 %d 不能作为出战植物。" % plant_type)
		elif plants.has(plant_type):
			errors.append("植物编号 %d 重复。" % plant_type)
		plants[plant_type] = true
	for id: int in plant_cost_overrides: # 所有覆盖必须指向实际开放的植物。
		if not plant_pool.has(id) or plant_cost_overrides[id] < 0:
			errors.append("植物编号 %d 的联机阳光覆盖无效。" % id)
	for id: int in plant_cooldown_overrides: # 冷却必须是非负有限游戏秒。
		if not plant_pool.has(id) or not is_finite(plant_cooldown_overrides[id]) or plant_cooldown_overrides[id] < 0:
			errors.append("植物编号 %d 的联机冷却覆盖无效。" % id)
	if not is_finite(preparation_seconds) or preparation_seconds < 0.0:
		errors.append("布防时间必须为非负有限秒数。")
	if waves.size() != WAVE_COUNT:
		errors.append("经典攻防战需要配置三波进攻。")
	# 波次按资源中的顺序编号，错误提示使用从 1 开始的显示编号。
	for index: int in range(waves.size()):
		# 当前波次的完整候选列表与投放限制。
		var wave := waves[index]
		if wave == null:
			errors.append("第 %d 波缺少配置。" % (index + 1))
			continue
		# 补充波次信息，以便区分不同卡池中的同类错误。
		for message: String in wave.validate():
			errors.append("第 %d 波：%s" % [index + 1, message])
		# 水路专属卡仍显示为不适用，但绝不能贡献到合法可投放容量。
		var available := false # 至少有一个不依赖额外场地条件的候选可投放。
		for rule: ZombieDeploymentRule in wave.candidates:
			if rule != null and zombie_selectable(rule.zombie_type) and rule.zombie_type not in [14, 21]:
				available = available or rule.has_deployment(wave.quota)
		if not available:
			errors.append("第 %d 波：没有稳定可投放的合法候选兵种。" % (index + 1))
	return errors


## 在 [param first_player_id] 和 [param second_player_id] 之间等概率分配攻守方。
## 仅在主机创建本局时抽取一次，使用独立随机源，不改变战斗中的全局随机序列。
func _create_mode(first_player_id: int, second_player_id: int) -> BattleModeBase:
	# 两种排列分别对应两名玩家担任植物方。
	var first_is_plant := RandomNumberGenerator.new().randi_range(0, 1) == 0
	if first_is_plant:
		return ClassicDefenseMode.new(first_player_id, second_player_id, self)
	return ClassicDefenseMode.new(second_player_id, first_player_id, self)
