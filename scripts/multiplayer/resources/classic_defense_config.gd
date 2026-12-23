## 白天前院的经典三波攻防规则。三波共用一块草坪，植物方只在开局选卡一次。
extends BattleModeConfig
class_name ClassicDefenseConfig

## 经典模式要求开局一次提交三组进攻卡片，其他对战模式不受此限制。
const WAVE_COUNT: int = 3

@export_group("防守方")
## 植物方开局可用阳光，波间不重置。
@export_range(0, 9999, 25, "or_greater") var starting_sun: int = 50
## 每行开局是否有一辆小推车，消耗后不随波次补充。
@export var lawn_mowers: bool = true
## 整局共用的植物卡槽数上限，与普通卡槽的容量范围一致。
@export_range(1, 15) var plant_slots: int = 10
## 双方使用相同的房间配置，不从各自的单机解锁记录中推导候选植物。
@export var plant_pool: Array[CharacterRegistry.PlantType] = []
## 是否允许额外用一个槽位携带候选植物的模仿卡；最多一张。
@export var allow_imitater: bool = false

@export_group("进攻节奏")
## 开局植物可以布防、僵尸尚不能投放的游戏秒数，0 表示直接开放首波。
@export_range(0.0, 300.0, 1.0, "or_greater") var preparation_seconds: float = 15.0
## 前两波提前清场后最多休整的游戏秒数，若自动解锁更早则以解锁时间为准。
@export_range(0.0, 300.0, 1.0, "or_greater") var intermission_seconds: float = 10.0
## 按进攻顺序排列的三波配置，下标 0 对应第一波。
@export var waves: Array[DefenseWaveConfig] = []
## 暂停时由房主随机抽取并发送短句，空列表使用默认提醒。文案不影响规则握手。
@export var reminders := PackedStringArray()


## 返回兵种 [param id] 首次开放的零基组号，未配置时返回 -1。
func group_for(id: int) -> int:
	for index: int in range(waves.size()): # 已按进攻先后排列。
		if waves[index].get_rule(id) != null:
			return index
	return -1


## 校验 [param decks] 的固定分组及每次累积解锁后的可用兵种，返回首个错误或空串。
func validate_attack(decks: Array) -> String:
	if decks.size() != waves.size():
		return "请一次提交三组僵尸。"
	var unlocked: Array[ResourceCardReference] = [] # 前面已选的兵种继续参与后续波次。
	for index: int in range(waves.size()): # 槽位限制只作用于这一组的新增卡。
		if decks[index].size() > waves[index].card_slots:
			return "第 %d 组已满。" % (index + 1)
		for card: ResourceCardReference in decks[index]: # 不接受跨组重复或提前解锁。
			if group_for(card.content_id) != index:
				return "僵尸须放入首次解锁的分组。"
			unlocked.append(card)
		var reason := waves[index].validate_deck(unlocked) # 还会检查同组重复、身份和容量。
		if not reason.is_empty():
			return "第 %d 波：%s" % [index + 1, reason]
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
	var rules := [starting_sun, lawn_mowers, plant_slots, plant_pool, allow_imitater,
			preparation_seconds, intermission_seconds]
	# 每波独立比较名额、槽位、解锁间隔和完整兵种池。
	for wave: DefenseWaveConfig in waves:
		# 保持兵种与其独立限制的对应关系。
		var pool := []
		# 同一兵种跨波出现时分别写入各波参数。
		for rule: ZombieDeploymentRule in wave.candidates:
			pool.append([rule.zombie_type, rule.cooldown_seconds, rule.opening_delay_seconds, rule.max_deployments])
		rules.append([wave.quota, wave.card_slots, wave.unlock_seconds, wave.cooldown_start_multiplier,
				wave.cooldown_end_multiplier, wave.cooldown_ramp_seconds, pool])
	return var_to_bytes(rules)


## 校验前院卡池和三波配置；返回全部问题，不读取场景树、存档或本地解锁状态。
func validate() -> PackedStringArray:
	# 保留公共规则的校验结果。
	var errors := super.validate()
	if starting_sun < 0:
		errors.append("初始阳光不能为负数。")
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
	if not is_finite(preparation_seconds) or preparation_seconds < 0.0 \
			or not is_finite(intermission_seconds) or intermission_seconds < 0.0:
		errors.append("布防和休整时间必须为非负有限秒数。")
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
		# 首版只提供前院各行右侧的出生点，不能投放水路或需要指定目标格的兵种。
		for rule: ZombieDeploymentRule in wave.candidates:
			if rule == null or not CharacterRegistry.ZombieInfo.has(rule.zombie_type):
				continue
			# 注册表中的水陆属性决定能否在前院生成。
			var info: Dictionary = CharacterRegistry.ZombieInfo[rule.zombie_type]
			if info[CharacterRegistry.ZombieInfoAttribute.ZombieRowType] == CharacterRegistry.ZombieRowType.Pool \
					or rule.zombie_type == CharacterRegistry.ZombieType.Z021Bungi:
				errors.append("第 %d 波：僵尸编号 %d 不支持前院按行投放。" % [index + 1, rule.zombie_type])
	return errors


## 在 [param first_player_id] 和 [param second_player_id] 之间等概率分配攻守方。
## 仅在主机创建本局时抽取一次，使用独立随机源，不改变战斗中的全局随机序列。
func _create_mode(first_player_id: int, second_player_id: int) -> BattleModeBase:
	# 两种排列分别对应两名玩家担任植物方。
	var first_is_plant := RandomNumberGenerator.new().randi_range(0, 1) == 0
	if first_is_plant:
		return ClassicDefenseMode.new(first_player_id, second_player_id, self)
	return ClassicDefenseMode.new(second_player_id, first_player_id, self)
