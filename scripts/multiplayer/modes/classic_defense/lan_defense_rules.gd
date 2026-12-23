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
## 两边已锁定的展示卡组，以是否为植物方区分。实际投放仍由房主按原始阵容裁决。
var _decks: Dictionary[bool, Array] = {}
## 由主机驱动的场景，实际生成成功才结算资源。
var _field: LanFrontField
## 当前阶段，主机在双方进入前院后开始计时。
var phase: Phase = Phase.Preparing
## 当前配置数组下标，休整时仍指向刚结束的波次。
var wave: int = 0
## 阶段剩余游戏秒数，进攻时表示距离下一组解锁的时间，末波不计时。
var seconds: float = 0.0
## 当前波次已经过的进攻游戏秒数，布防及休整期间不推进，切波归零。
var wave_elapsed: float = 0.0
## 植物方本局可用阳光。
var sun: int = 0
## 当前及此前各波可成功投放的剩余总名额。
var quota: int = 0
## 植物卡编号对应的剩余冷却秒数，跨波保留。
var plant_cd: Dictionary[int, float] = {}
## 兵种编号对应的剩余冷却秒数，跨波保留。
var zombie_cd: Dictionary[int, float] = {}
## 已成功投放的各兵种数量，不含召唤物。
var deployed: Dictionary[int, int] = {}
## 按实际入场波次统计主动投放数，召唤物不占名额。
var used := PackedInt32Array()
## 是否由一方主动投降结束，用于跳过进屋、奖杯演出。
var surrendered := false
## 获胜阵营，结束前为未分配。
var winner: BattleModeBase.Faction = BattleModeBase.Faction.None


## [param settings] 提供当前房间的防守参数和完整候选池。
func _init(settings: ClassicDefenseConfig) -> void:
	config = settings
	seconds = config.preparation_seconds
	sun = config.starting_sun
	quota = config.waves[0].quota
	used.resize(config.waves.size())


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
			if ZOMBIES.has(rule.zombie_type) and config.group_for(rule.zombie_type) == wave_index:
				result.append(rule.zombie_type)
	return result


## [param plants] 为本机阵营，[param choices] 为各页按选择顺序排列的整数编号。
## 依据本地卡池还原引用，非法结构返回空数组，不接受远端资源或脚本。
func decode(plants: bool, choices: Array) -> Array[Array]:
	# 解码时限制页数和候选数量，卡槽上限、首组非空和重复角色由对局层校验。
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


## 双方锁定后，房主只公开 [param plants] 对应阵营各组的角色编号，不含兵种名额等战斗数据。
func roster(plants: bool) -> Array:
	var pages: Array = [] # 按选卡分组顺序发送，与提交时的格式相同。
	if _mode == null or not _mode.is_ready():
		return pages
	var faction := BattleModeBase.Faction.Plant if plants else BattleModeBase.Faction.Zombie # 已锁定的阵营。
	for group: int in range(1 if plants else config.waves.size()): # 对局接口的页号从 1 开始。
		var ids := PackedInt32Array() # 空组保留页号。
		for card: ResourceCardReference in _mode.get_deck(faction, group + 1): # 只传卡片身份。
			ids.append(card.content_id)
		pages.append(ids)
	return pages


## 仅缓存房主已确认的 [param choices]，用于阵容和整局固定位置展示。[param plants] 区分攻防。
func remember(plants: bool, choices: Array) -> void:
	_decks[plants] = decode(plants, choices)


## 返回 [param plants] 阵营固定卡槽，未选择的位置以 null 占位，切波时只更新锁定状态。
func slots(plants: bool) -> Array[ResourceCardReference]:
	var result: Array[ResourceCardReference] = [] # 每组独立补空，禁止后组向前挤占位置。
	var decks: Array = _decks.get(plants, []) # 尚未收到确认时没有可用卡槽。
	for group: int in range(decks.size()): # 植物只有一组。
		var capacity := config.plant_slots if plants else config.waves[group].card_slots # 当前组容量。
		var end := result.size() + capacity # 固定的右边界。
		result.append_array(decks[group])
		result.resize(end)
	return result


## 计算 [param id] 在 [param current] 波时的累计可用次数，扣除 [param spent] 并受共享 [param left] 限制。
func remaining(id: int, current: int, spent: int, left: int) -> int:
	var capacity := 0 # 未用的受限次数随共享名额一起结转。
	for group: int in range(current + 1): # 只计已经开放的波次。
		var rule := config.waves[group].get_rule(id) # 未解锁的兵种没有可用次数。
		if rule != null:
			capacity += rule.capacity(config.waves[group].quota)
	return clampi(capacity - spent, 0, left)


## 双端加载完毕后将 [param field] 绑定为主机战场并启动战斗。
func start(field: LanFrontField) -> void:
	_field = field
	_field.house_breached.connect(_finish.bind(BattleModeBase.Faction.Zombie))
	_field.begin()


## 返回兵种 [param id] 在 [param current] 波经 [param elapsed] 游戏秒后的完整冷却时长；未开放为 0。
func zombie_cooldown_duration(id: int, current: int, elapsed: float) -> float:
	var settings := config.waves[current] # 当前波次配置。
	var rule := settings.get_rule(id) # 本波兵种基础冷却与次数。
	return rule.cooldown_seconds * settings.cooldown_multiplier(elapsed) if rule != null else 0.0


## 将剩余冷却从 [param previous] 波的 [param elapsed] 时点平滑换算到当前时点，保持已完成比例。
## 进入零冷却波时立即清空所有旧兵种的剩余冷却，不影响植物冷却。
func _retime_zombie_cooldowns(previous: int, elapsed: float) -> void:
	for id: int in zombie_cd: # 已解锁且具有冷却记录的兵种编号。
		var old_duration := zombie_cooldown_duration(id, previous, elapsed) # 旧时点完整冷却。
		var new_duration := zombie_cooldown_duration(id, wave, wave_elapsed) # 当前时点完整冷却。
		if new_duration <= 0.0 or old_duration <= 0.0:
			zombie_cd[id] = 0.0
		elif old_duration != new_duration:
			zombie_cd[id] = clampf(zombie_cd[id] * new_duration / old_duration, 0.0, new_duration)


## 首次进入本波时初始化新解锁兵种的等待；[param previous] 小于 0 表示第一波开始。
## 零冷却波不加任何首次等待，老兵种的冷却进度保持不变。
func _open_new_zombies(previous: int) -> void:
	for rule: ZombieDeploymentRule in config.waves[wave].candidates: # 本波开放的兵种。
		if previous >= 0 and config.waves[previous].get_rule(rule.zombie_type) != null:
			continue
		var duration := zombie_cooldown_duration(rule.zombie_type, wave, wave_elapsed) # 当前有效完整冷却时长。
		zombie_cd[rule.zombie_type] = minf(rule.opening_delay_seconds, duration)


## 进入下一波时追加名额、保留旧兵种及存活角色，按新倍率换算剩余冷却。
func _unlock() -> void:
	var previous := wave # 切波前的波次索引。
	var elapsed := wave_elapsed # 切波前的进攻时长。
	wave += 1
	wave_elapsed = 0.0
	_retime_zombie_cooldowns(previous, elapsed)
	_open_new_zombies(previous)
	quota += config.waves[wave].quota
	seconds = config.waves[wave].unlock_seconds if wave + 1 < config.waves.size() else 0.0
	phase = Phase.Deploying


## 推进 [param delta] 游戏秒，提前投完并清场可缩短等待，第三波不限时。
func advance(delta: float) -> void:
	if phase == Phase.Finished:
		return
	for timers: Dictionary in [plant_cd, zombie_cd]: # 两方都按主机时间计算冷却。
		for id: int in timers: # 本局具有冷却记录的角色编号。
			timers[id] = maxf(0.0, timers[id] - delta)
	if phase in [Phase.Deploying, Phase.Clearing]:
		var previous_elapsed := wave_elapsed # 本次倍率推进前的时点。
		wave_elapsed += delta
		_retime_zombie_cooldowns(wave, previous_elapsed)
	seconds = maxf(0.0, seconds - delta)
	if phase == Phase.Preparing:
		if seconds <= 0.0:
			phase = Phase.Deploying
			seconds = config.waves[0].unlock_seconds
			_open_new_zombies(-1)
		return
	if phase == Phase.Resting:
		if seconds <= 0.0:
			_unlock()
		return
	var last := wave + 1 == config.waves.size() # 最后一组开放后只看名额和存活数。
	if not last and config.waves[wave].unlock_seconds > 0.0 and seconds <= 0.0:
		_unlock()
		return
	if quota == 0:
		phase = Phase.Clearing
		if _field.zombie_manager.curr_zombie_num == 0:
			if last:
				_finish(BattleModeBase.Faction.Plant)
			else:
				phase = Phase.Resting
				seconds = minf(seconds, config.intermission_seconds) if seconds > 0.0 else config.intermission_seconds


## 从连接身份 [param player_id] 判定投降方，不允许无关玩家或终局重复改判。
func surrender(player_id: int) -> void:
	var faction := _mode.get_faction(player_id) # 胜方固定为另一席位。
	if faction == BattleModeBase.Faction.None or phase == Phase.Finished:
		return
	surrendered = true
	_finish(BattleModeBase.Faction.Zombie if faction == BattleModeBase.Faction.Plant else BattleModeBase.Faction.Plant)


## 锁定先到的有效结果 [param faction]，后续死亡或进屋事件不能改写它。
func _finish(faction: BattleModeBase.Faction) -> void:
	if phase != Phase.Finished:
		winner = faction
		phase = Phase.Finished
		seconds = 0.0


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
	var group := 0 if is_plant else config.group_for(id) # 僵尸只查首次开放时锁定的组。
	if group < 0 or group > wave:
		return "该兵种尚未解锁"
	for card: ResourceCardReference in _mode.get_deck(faction, group + 1): # 仍需实际携带。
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
	SoundManager.play_other_SFX("plant2")
	plant.be_shovel_kill()
	return ""


## 按本波规则向 [param lane] 投放 [param id]，只有生成成功才消耗一次总名额和兵种次数。
func _deploy(id: CharacterRegistry.ZombieType, lane: int) -> String:
	if phase != Phase.Deploying or quota <= 0:
		return "当前不能投放"
	# 规则和计数均由房主保存，客户端只发送投放意图。
	var rule := config.waves[wave].get_rule(id)
	var count: int = deployed.get(id, 0) # 整局已投放该兵种的次数。
	if rule == null or remaining(id, wave, count, quota) == 0:
		return "该兵种当前名额已用完"
	if zombie_cd.get(id, 0.0) > 0.0:
		return "僵尸正在冷却"
	if not _field.deploy(id, lane):
		return "该行无法投放"
	# 只在房主确认生成成功后播放原有僵尸出土音效，由联机音效索引可靠转发给客机。
	SoundManager.play_other_SFX(&"dirt_rise")
	quota -= 1
	used[wave] += 1
	deployed[id] = count + 1
	zombie_cd[id] = zombie_cooldown_duration(id, wave, wave_elapsed)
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
		"phase": phase, "wave": wave, "seconds": seconds, "wave_elapsed": wave_elapsed, "quota": quota, "sun": sun,
		"plants": plant_cd.duplicate(), "zombies": zombie_cd.duplicate(), "deployed": deployed.duplicate(),
		"used": used.duplicate(), "surrendered": surrendered, "alive": _field.zombie_manager.curr_zombie_num,
		"winner": winner,
	}
