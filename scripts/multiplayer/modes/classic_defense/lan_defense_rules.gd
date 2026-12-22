## 经典攻防战的主机规则。两端从相同配置生成基础卡组，只有主机推进时间和修改资源。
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

## 基础对战暂用固定候选顺序，实际出战仍受房间卡池和卡槽限制。
const PLANTS := [
	CharacterRegistry.PlantType.P001PeaShooterSingle,
	CharacterRegistry.PlantType.P002SunFlower,
	CharacterRegistry.PlantType.P004WallNut,
]
## 仅启用已支持同步的普通行进兵种，后两波按配置解锁铁桶。
const ZOMBIES := [
	CharacterRegistry.ZombieType.Z001Norm,
	CharacterRegistry.ZombieType.Z003Cone,
	CharacterRegistry.ZombieType.Z005Bucket,
]

## 本局独立配置，规则运行期间不写回资源。
var config: ClassicDefenseConfig
## 玩家身份的唯一来源，客机没有本对象的裁决权。
var _mode: BattleModeBase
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
## 获胜阵营，结束前为未分配。
var winner: BattleModeBase.Faction = BattleModeBase.Faction.None


## [param settings] 提供当前房间的防守参数和完整候选池。
func _init(settings: ClassicDefenseConfig) -> void:
	config = settings
	seconds = config.preparation_seconds
	sun = config.starting_sun
	quota = config.waves[0].quota


## 返回 [param plants] 指定阵营的基础卡组。僵尸按零基 [param wave_index] 取卡，越界返回空数组。
func deck(plants: bool, wave_index: int) -> Array[ResourceCardReference]:
	# 卡组只复制身份，费用和冷却不写入卡片模板。
	var cards: Array[ResourceCardReference] = []
	if plants:
		# 防守方整局使用同一套植物。
		for plant_type: int in PLANTS:
			if config.plant_pool.has(plant_type) and cards.size() < config.plant_slots:
				cards.append(ResourceCardReference.create(ResourceCardReference.CardType.Plant, plant_type))
	elif wave_index >= 0 and wave_index < config.waves.size():
		# 本波卡池决定实际可投放的兵种。
		var settings := config.waves[wave_index]
		# 只携带已开放的基础僵尸。
		for zombie_type: int in ZOMBIES:
			if settings.get_rule(zombie_type) != null and cards.size() < settings.card_slots:
				cards.append(ResourceCardReference.create(ResourceCardReference.CardType.Zombie, zombie_type))
	return cards


## 房主在 [param mode] 中一次锁定双方全部基础卡组，失败返回原因，成功返回空字符串。
func lock_decks(mode: BattleModeBase) -> String:
	_mode = mode
	# 使用对局层的统一身份、卡池和数量校验，与后续手选卡组共用入口。
	var error := mode.submit_loadout(mode.get_player_id(BattleModeBase.Faction.Plant), [deck(true, 0)])
	if not error.is_empty():
		return error
	# 僵尸方开局一次性提交全部波次。
	var decks: Array[Array] = []
	# 卡组下标与波次资源一一对应。
	for index: int in range(config.waves.size()):
		decks.append(deck(false, index))
	return mode.submit_loadout(mode.get_player_id(BattleModeBase.Faction.Zombie), decks)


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
	deployed[id] = count + 1
	zombie_cd[id] = rule.cooldown_seconds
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
		"winner": winner,
	}
