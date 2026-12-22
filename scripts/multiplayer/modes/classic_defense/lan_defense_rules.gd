## 经典攻防战的主机规则。两端从相同配置生成候选，只有主机锁定阵容、推进时间和修改资源。
extends RefCounted
class_name LanDefenseRules

## 布防与休整期间可以种植，清场期间要等最后一只僵尸失去进攻能力。
enum Phase {
	Preparing, ## 首波布防。
	Deploying, ## 当前波可投放。
	Clearing, ## 名额耗尽或超时，场上僵尸继续进攻。
	Resting, ## 进入下一波前的休整。
	Finished, ## 已锁定结果。
}

## 已接入前院基础战斗及客机镜像的植物，实际候选由房间配置限定。
const PLANTS := [
	CharacterRegistry.PlantType.P001PeaShooterSingle,
	CharacterRegistry.PlantType.P002SunFlower,
	CharacterRegistry.PlantType.P003CherryBomb,
	CharacterRegistry.PlantType.P004WallNut,
	CharacterRegistry.PlantType.P005PotatoMine,
	CharacterRegistry.PlantType.P006SnowPea,
	CharacterRegistry.PlantType.P007Chomper,
	CharacterRegistry.PlantType.P008PeaShooterDouble,
	CharacterRegistry.PlantType.P018Squash,
	CharacterRegistry.PlantType.P019ThreePeater,
	CharacterRegistry.PlantType.P021Jalapeno,
	CharacterRegistry.PlantType.P022Caltrop,
	CharacterRegistry.PlantType.P023TorchWood,
	CharacterRegistry.PlantType.P024TallNut,
]
## 各波从这些已支持同步的兵种中开放配置指定的部分。
const ZOMBIES := [
	CharacterRegistry.ZombieType.Z001Norm,
	CharacterRegistry.ZombieType.Z003Cone,
	CharacterRegistry.ZombieType.Z004PoleVaulter,
	CharacterRegistry.ZombieType.Z005Bucket,
	CharacterRegistry.ZombieType.Z006Paper,
	CharacterRegistry.ZombieType.Z007ScreenDoor,
	CharacterRegistry.ZombieType.Z008Football,
	CharacterRegistry.ZombieType.Z022Ladder,
	CharacterRegistry.ZombieType.Z024Gargantuar,
]

## 本局独立配置，规则运行期间不写回资源。
var config: ClassicDefenseConfig
## 玩家身份的唯一来源，客机没有本对象的裁决权。
var _mode: BattleModeBase
## 本机已确认的卡组副本，只供显示，房主校验操作时始终读取对局内的原始阵容。
var _local_decks: Array[Array] = []
## 由主机驱动的场景，实际生成成功才结算资源。
var _field: LanFrontField
## 当前阶段，主机在双方进入前院后开始计时。
var phase: Phase = Phase.Preparing
## 当前配置数组下标，休整时仍指向刚结束的波次。
var wave: int = 0
## 阶段剩余游戏秒数，投放时限为 0 时不倒计时。
var seconds: float = 0.0
## 植物方本局可用阳光。
var sun: int = 0
## 当前波可成功投放的剩余名额。
var quota: int = 0
## 植物卡编号对应的剩余冷却秒数，跨波保留。
var plant_cd: Dictionary[int, float] = {}
## 兵种编号对应的剩余冷却秒数，每波开始清零。
var zombie_cd: Dictionary[int, float] = {}
## 已成功投放的各兵种数量，不含召唤物。
var deployed: Dictionary[int, int] = {}
## 各波已成功入场的主动投放数，召唤物和过期名额不计入。
var used := PackedInt32Array()
## 超时后按波回收的剩余名额，只用于赛况和结算展示。
var expired := PackedInt32Array()
## 获胜阵营，结束前为未分配。
var winner: BattleModeBase.Faction = BattleModeBase.Faction.None


## [param settings] 提供当前房间的防守参数和完整候选池。
func _init(settings: ClassicDefenseConfig) -> void:
	config = settings
	seconds = config.preparation_seconds
	sun = config.starting_sun
	quota = config.waves[0].quota
	used.resize(config.waves.size())
	expired.resize(config.waves.size())


## 生成 [param plants] 阵营零基 [param wave_index] 的可选阵容，只列出已实现同步且在规则池内的角色。
func pool(plants: bool, wave_index: int) -> PackedInt32Array:
	# 模板顺序固定，个别配置可缩小候选池。
	var result := PackedInt32Array()
	if plants:
		# 从配置读取植物显示顺序，整局只选择一次。
		for id: int in config.plant_pool:
			if PLANTS.has(id):
				result.append(id)
	elif wave_index >= 0 and wave_index < config.waves.size():
		# 每波的强力兵种和次数限制由配置决定。
		for rule: ZombieDeploymentRule in config.waves[wave_index].candidates:
			if ZOMBIES.has(rule.zombie_type):
				result.append(rule.zombie_type)
	return result


## [param plants] 为本机阵营，[param choices] 为各页按选择顺序排列的整数编号。
## 依据本地卡池还原引用，非法结构返回空数组，不接受远端资源或脚本。
func decode(plants: bool, choices: Array) -> Array[Array]:
	# 解码时限制页数和候选数量，卡槽上限、空页和重复角色由对局层校验。
	var result: Array[Array] = []
	if choices.size() != (1 if plants else config.waves.size()):
		return []
	# 卡组页号与波次下标一致，植物只有第 0 页。
	for page: int in range(choices.size()):
		# 复制卡牌身份，不能使用未启用的角色。
		var cards: Array[ResourceCardReference] = []
		var allowed := pool(plants, page) # 对应候选池。
		if not choices[page] is PackedInt32Array or choices[page].size() > allowed.size():
			return []
		# 角色编号只由已确认阵营解释。
		for id: int in choices[page]:
			if not allowed.has(id):
				return []
			cards.append(ResourceCardReference.create(ResourceCardReference.CardType.Plant if plants else ResourceCardReference.CardType.Zombie, id))
		result.append(cards)
	return result


## 主机依据 [param mode] 中的真实身份 [param player_id] 校验并一次锁定 [param choices]。返回空字符串表示成功。
func submit(mode: BattleModeBase, player_id: int, choices: Array) -> String:
	_mode = mode
	# 连接身份决定卡牌类型，不接受客机自行声明的阵营。
	var decks := decode(mode.get_faction(player_id) == BattleModeBase.Faction.Plant, choices)
	if decks.is_empty():
		return "阵容不在本局开放范围内"
	return mode.submit_loadout(player_id, decks)


## 仅缓存本人已确认的 [param choices]，用于切波展示。阵营 [param plants] 来自房间抽签。
func remember(plants: bool, choices: Array) -> void:
	_local_decks = decode(plants, choices)


## 从已确认的本地手牌读取 [param plants] 阵营在 [param wave_index] 的卡槽，植物跨波不换牌。
func deck(plants: bool, wave_index: int) -> Array[ResourceCardReference]:
	return _local_decks[0 if plants else wave_index]


## 双端加载完毕后将 [param field] 绑定为主机战场并启动战斗。
func start(field: LanFrontField) -> void:
	_field = field
	_field.house_breached.connect(_finish.bind(BattleModeBase.Faction.Zombie))
	_field.begin()


## 主机推进 [param delta] 个游戏秒。超时仅关闭投放，剩余僵尸仍可突破防线。
func advance(delta: float) -> void:
	if phase == Phase.Finished:
		return
	# 冷却统一使用主机游戏时间，不依赖两台电脑的本地时钟。
	for timers: Dictionary in [plant_cd, zombie_cd]:
		# 每个角色独立冷却。
		for id: int in timers:
			timers[id] = maxf(0.0, timers[id] - delta)
	seconds = maxf(0.0, seconds - delta)
	if (phase == Phase.Preparing or phase == Phase.Resting) and seconds <= 0.0:
		if phase == Phase.Resting:
			wave += 1
		phase = Phase.Deploying
		seconds = config.waves[wave].deployment_seconds
		quota = config.waves[wave].quota
		deployed.clear()
		zombie_cd.clear()
	if phase == Phase.Deploying and (quota == 0 or (config.waves[wave].deployment_seconds > 0.0 and seconds <= 0.0)):
		expired[wave] = quota
		phase = Phase.Clearing
		seconds = 0.0
		quota = 0
	if phase == Phase.Clearing and _field.zombie_manager.curr_zombie_num == 0:
		if wave + 1 == config.waves.size():
			_finish(BattleModeBase.Faction.Plant)
		else:
			phase = Phase.Resting
			seconds = config.intermission_seconds


## 锁定先到的有效结果 [param faction]，后续死亡或进屋事件不能改写它。
func _finish(faction: BattleModeBase.Faction) -> void:
	if phase != Phase.Finished:
		winner = faction
		phase = Phase.Finished


## 处理已确认发送者 [param player_id] 的操作。[param is_plant] 为真时按植物卡解释 [param id]，
## 否则按兵种解释；[param target] 只传零基行列，僵尸忽略列。拒绝迟到的 [param requested_wave]。
## 成功返回空字符串，失败时不会扣费或启动冷却。
func play_card(player_id: int, is_plant: bool, id: int, target: Vector2i, requested_wave: int) -> String:
	if phase == Phase.Finished or wave != requested_wave:
		return "战斗阶段已变化"
	# 卡组读取自房主锁定的阵容，不能由客户端声明自己拥有哪些卡牌。
	var faction := BattleModeBase.Faction.Plant if is_plant else BattleModeBase.Faction.Zombie
	if _mode.get_faction(player_id) != faction:
		return "阵营不符"
	# 校验本局实际携带的角色编号。
	for card: ResourceCardReference in _mode.get_deck(faction, 1 if is_plant else wave + 1):
		if card.content_id == id:
			if is_plant:
				return _plant(id as CharacterRegistry.PlantType, target)
			return _deploy(id as CharacterRegistry.ZombieType, target.x)
	return "当前卡组中没有该角色"


## 校验 [param id] 的费用和冷却后尝试种植到 [param target]，成功扣除阳光，失败返回原因。
func _plant(id: CharacterRegistry.PlantType, target: Vector2i) -> String:
	# 基础卡沿用角色注册表的单机参数。
	var info: Dictionary = CharacterRegistry.PlantInfo[id]
	var cost: int = info[CharacterRegistry.PlantInfoAttribute.SunCost] # 本次种植所需阳光。
	if plant_cd.get(id, 0.0) > 0.0:
		return "植物正在冷却"
	if sun < cost:
		return "阳光不足"
	if not _field.plant_at(id, target):
		return "这里不能种植"
	sun -= cost
	plant_cd[id] = float(info[CharacterRegistry.PlantInfoAttribute.CoolTime])
	return ""


## 只允许防守方 [param player_id] 铲除 [param target] 处的普通植物，不返还阳光或重置冷却。
## 成功返回空字符串，重复、空格或越权操作返回原因。
func shovel(player_id: int, target: Vector2i) -> String:
	if phase == Phase.Finished or _mode.get_faction(player_id) != BattleModeBase.Faction.Plant:
		return "当前不能使用铲子"
	if not _field.valid_cell(target):
		return "请选择草坪内的格子"
	# 从主机当前格子读取植株，避免使用已经离场的对象。
	var cell: PlantCell = _field.plant_cell_manager.all_plant_cells[target.x][target.y]
	if not is_instance_valid(cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]):
		return "这里没有植物"
	# 复用单机铲除入口，取消亡语。
	var plant: Plant000Base = cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]
	if plant.is_death or plant.is_queued_for_deletion():
		return "植物已经消失"
	plant.be_shovel_kill()
	return ""


## 按本波规则向 [param lane] 投放 [param id]，只有生成成功才占用一次总名额和兵种上限。
func _deploy(id: CharacterRegistry.ZombieType, lane: int) -> String:
	if phase != Phase.Deploying or quota <= 0:
		return "当前不能投放"
	# 规则和计数均由房主保存，客户端只发送投放意图。
	var rule := config.waves[wave].get_rule(id)
	var count: int = deployed.get(id, 0) # 本波已投放该兵种的次数。
	if rule == null or count >= rule.capacity(config.waves[wave].quota):
		return "本波该兵种已用完"
	if zombie_cd.get(id, 0.0) > 0.0:
		return "僵尸正在冷却"
	if not _field.deploy(id, lane):
		return "该行无法投放"
	quota -= 1
	used[wave] += 1
	deployed[id] = count + 1
	zombie_cd[id] = rule.cooldown_seconds
	# 最后一个名额在本次可靠回执里就应显示为清场，不能再出现一帧可投放。
	if quota == 0:
		advance(0.0)
	return ""


## [param player_id] 只能收取主机当前仍存在的 [param item]，重复或越权请求不增加阳光。
func collect(player_id: int, item: Sun) -> String:
	if phase == Phase.Finished or _mode.get_faction(player_id) != BattleModeBase.Faction.Plant:
		return "当前不能收取阳光"
	if not is_instance_valid(item) or item.is_queued_for_deletion() or item.collected or item.get_parent() != _field.suns:
		return "阳光已消失"
	item.collected = true
	sun += item.sun_value
	item.queue_free()
	return ""


## 返回资源和阶段快照。复制计数表，避免后续主机帧修改已提交给显示层的内容。
func snapshot() -> Dictionary:
	return {
		"phase": phase, "wave": wave, "seconds": seconds, "quota": quota, "sun": sun,
		"plants": plant_cd.duplicate(), "zombies": zombie_cd.duplicate(), "deployed": deployed.duplicate(),
		"used": used.duplicate(), "expired": expired.duplicate(), "alive": _field.zombie_manager.curr_zombie_num,
		"winner": winner,
	}
