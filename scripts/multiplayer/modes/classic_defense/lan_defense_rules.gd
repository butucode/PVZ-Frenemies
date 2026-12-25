## 经典攻防战的主机规则。两端从相同配置生成候选，只有主机锁定阵容、推进时间和修改资源。
extends RefCounted
class_name LanDefenseRules

## 布防期间可以种植；资源耗尽时清场，清完直接进入下一波。
enum Phase {
	Preparing, ## 首波布防。
	Deploying, ## 当前波可投放。
	Clearing, ## 没有可支付且合法的投放，场上僵尸继续进攻。
	Finished, ## 已锁定结果。
}

## 允许从本地注册表解析的植物实体；普通候选另由房间资源限制，模仿者只作为场上实体。
const PLANTS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24,
	25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49,
	999, 1001, 1002, 1003]
## 允许从本地注册表解析的普通僵尸及雪橇分裂实体；后者不作为普通候选。
const ZOMBIES := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 1001]
## 模仿卡网络键为偏移加目标植物编号，与具体植物本身的冷却独立。
const IMITATER_OFFSET := 10000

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
## 当前配置数组下标，从第一波开始递增。
var wave: int = 0
## 阶段剩余游戏秒数，进攻时表示距离下一组解锁的时间，末波不计时。
var seconds: float = 0.0
## 当前波次已经过的进攻游戏秒数，布防期间不推进，切波归零。
var wave_elapsed: float = 0.0
## 植物方本局可用阳光。
var sun: int = 0
## 当前及此前各波结转的共享剩余脑力。
var quota: int = 0
## 植物卡编号对应的剩余冷却秒数，跨波保留。
var plant_cd: Dictionary[int, float] = {}
## 兵种编号对应的剩余冷却秒数，跨波保留。
var zombie_cd: Dictionary[int, float] = {}
## 已成功投放的各兵种数量，不含召唤物。
var deployed: Dictionary[int, int] = {}
## 已免费使用的各兵种库存次数；脑力购买不占后续波次补充库存。
var stock_used: Dictionary[int, int] = {}
## 按实际入场波次统计主动投放数，召唤物不扣脑力、不占独立库存。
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


## 从 [param reference] 编码普通卡或模仿卡，只有真实目标编号及修饰，不传远端资源。
static func card_key(reference: ResourceCardReference) -> int:
	return reference.content_id + IMITATER_OFFSET if reference.is_imitater else reference.content_id


## 返回 [param key] 对应的真实植物编号；模仿卡不以独立植物身份参与费用/种植条件查询。
static func plant_id(key: int) -> int:
	return key - IMITATER_OFFSET if is_imitater_key(key) else key


## [param key] 是否为模仿修饰的网络键；具体目标仍须通过房间候选校验。
static func is_imitater_key(key: int) -> bool:
	return key >= IMITATER_OFFSET


## 按 [param plants] 和经过校验的 [param key] 还原本地卡片资源引用。
static func make_reference(plants: bool, key: int) -> ResourceCardReference:
	return ResourceCardReference.create(ResourceCardReference.CardType.Plant, plant_id(key), is_imitater_key(key)) if plants \
			else ResourceCardReference.create(ResourceCardReference.CardType.Zombie, key)


## 按配置返回可以作为模仿目标的基础植物编号，紫卡及保龄球卡不模仿。
func imitater_pool() -> PackedInt32Array:
	var result := PackedInt32Array() # 模仿入口展示普通目标而非编码后的重复卡。
	if config.allow_imitater:
		for id: int in pool(true, 0): # 仍受房间植物池限制。
			if id in range(1, 41) or id == 49:
				result.append(id)
	return result


## 生成 [param plants] 阵营零基 [param wave_index] 的展示候选，地图不适用僵尸也可见但不可提交。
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
		if not choices[page] is PackedInt32Array or choices[page].size() > allowed.size() + int(plants and config.allow_imitater):
			return []
		# 角色编号只由已确认阵营解释。
		for id: int in choices[page]:
			if plants and is_imitater_key(id):
				if not imitater_pool().has(plant_id(id)):
					return []
			elif not allowed.has(id) or (not plants and not config.zombie_selectable(id)):
				return []
			cards.append(make_reference(plants, id))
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
			ids.append(card_key(card))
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


## 返回 [param id] 到 [param current] 波累计的免费库存，扣除 [param spent] 已使用的免费次数；0 表示未开放或免费库存耗尽。
func stock_remaining(id: int, current: int, spent: int) -> int:
	var capacity := 0 # 有限的新增库存跨波累加，不受脑力余额影响。
	for group: int in range(current + 1): # 只累加已经开放的规则。
		var rule := config.waves[group].get_rule(id) # 未开放的兵种没有库存。
		if rule != null:
			capacity += rule.max_deployments
	return maxi(0, capacity - spent)


## 返回 [param id] 在 [param current] 波的脑力价格；未开放时为 0。
func brain_cost(id: int, current: int) -> int:
	var rule := config.waves[current].get_rule(id) # 价格来自双方匹配后的同一房间配置。
	return rule.brain_cost if rule != null else 0


## 返回 [param id] 的当前可部署总数，结合 [param spent] 已使用免费库存与 [param left] 脑力可购买数量，不考虑冷却。
func remaining(id: int, current: int, spent: int, left: int) -> int:
	var cost := brain_cost(id, current) # 单次消耗。
	if cost <= 0:
		return 0
	var affordable := floori(float(left) / cost) # 只允许支付完整价格。
	var stock := stock_remaining(id, current, spent) # 自带库存与脑力购买是两种独立来源。
	return stock + affordable


## 是否存在有免费库存或脑力可购买的已选兵种；忽略冷却，特殊兵种仍须有实际合法目标。
func _has_affordable_deployment() -> bool:
	if _mode == null or not _decks.has(false):
		return false
	for group: int in range(wave + 1): # 以前开放的组仍可投放。
		for card: ResourceCardReference in _decks[false][group]: # 只检查本局锁定阵容缓存，避免每帧复制资源。
			var id := card.content_id # 独立费用与库存的兵种键。
			if remaining(id, wave, stock_used.get(id, 0), quota) <= 0:
				continue
			if id == CharacterRegistry.ZombieType.Z014Bobsled:
				for lane: int in range(_field.plant_cell_manager.row_col.x): # 雪橇只能走有效冰道。
					if _field.can_sled(lane):
						return true
			elif id == CharacterRegistry.ZombieType.Z021Bungi:
				for lane: int in range(_field.plant_cell_manager.row_col.x): # 蹦极必须有可偷取的格。
					for column: int in range(_field.plant_cell_manager.row_col.y): # 逐格检查真实目标。
						if _field.can_deploy_lane(id, lane) and _field.has_bungi_target(Vector2i(lane, column)):
							return true
			else:
				return true
	return false


## 双端加载完毕后将 [param field] 绑定为主机战场并启动战斗。
func start(field: LanFrontField) -> void:
	_field = field
	_field.house_breached.connect(_finish.bind(BattleModeBase.Faction.Zombie))
	_field.begin(config)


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


## 进入下一波时追加脑力、保留旧兵种及存活角色，按新倍率换算剩余冷却。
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


## 推进 [param delta] 游戏秒，提前投完并清场立即进入下一波，第三波不限时。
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
	var last := wave + 1 == config.waves.size() # 最后一组开放后只看可投放性和存活数。
	if not last and config.waves[wave].unlock_seconds > 0.0 and seconds <= 0.0:
		_unlock()
		return
	if not _has_affordable_deployment():
		phase = Phase.Clearing
		if _field.zombie_manager.curr_zombie_num == 0:
			if last:
				_finish(BattleModeBase.Faction.Plant)
			else:
				# 提前耗尽可部署资源且清场时立即解锁，无人为停顿。
				_unlock()
	elif phase == Phase.Clearing:
		# 已有僵尸可能制造新冰道，重新有合法目标时允许继续消耗脑力。
		phase = Phase.Deploying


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
## 否则按兵种解释；[param target] 传零基行列，普通僵尸忽略列，蹦极需指定格。拒绝迟到的 [param requested_wave]。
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
		if card_key(card) == id:
			if is_plant:
				return _plant(id, target)
			return _deploy(id as CharacterRegistry.ZombieType, target.x, target.y)
	return "当前卡组中没有该角色"


## 校验 [param id] 的费用和冷却后尝试种植到 [param target]，成功扣除阳光，失败返回原因。
func _plant(id: int, target: Vector2i) -> String:
	var type_id := plant_id(id) # 普通卡与模仿卡使用同一目标种类的基础数值。
	var cost := plant_cost(id) # 紫卡费用包含场上同种存活植株数量。
	if plant_cd.get(id, 0.0) > 0.0:
		return "植物正在冷却"
	if sun < cost:
		return "阳光不足"
	if not _field.plant_at(type_id, target, is_imitater_key(id)):
		return "这里不能种植"
	sun -= cost
	plant_cd[id] = config.plant_base_cooldown(type_id)
	return ""


## 返回卡牌键 [param id] 当前阳光费用，紫卡每株已经存在的同种植物增加 50 阳光。
func plant_cost(id: int) -> int:
	var type_id := plant_id(id) # 模仿者费用取目标植物而非空白模仿入口。
	var info: Dictionary = CharacterRegistry.PlantInfo[type_id]
	var condition: ResourcePlantCondition = info[CharacterRegistry.PlantInfoAttribute.PlantConditionResource]
	var existing: int = _field.plant_cell_manager.curr_plant_num.get(type_id, 0) if condition.is_purple_card and _field != null else 0 # 玉米炮在管理器中只记一株。
	return config.plant_base_cost(type_id) + 50 * existing


## 只允许防守方 [param player_id] 铲除 [param target] 处的普通植物，不返还阳光或重置冷却。
## 成功返回空字符串，重复、空格或越权操作返回原因。
func shovel(player_id: int, target: Vector2i, layer: int = CharacterRegistry.PlacePlantInCell.Norm) -> String:
	if phase == Phase.Finished or _mode.get_faction(player_id) != BattleModeBase.Faction.Plant:
		return "当前不能使用铲子"
	if not _field.valid_cell(target):
		return "请选择草坪内的格子"
	var plant := _field.plant_for_preview(target, layer) # 房主从指定格层独立校验目标，不能按客机状态猜测。
	if plant == null:
		return "这里没有植物"
	# 复用单机铲除入口，取消亡语；双格玉米炮的任意轮都引用同一株。
	SoundManager.play_other_SFX("plant2")
	plant.be_shovel_kill()
	return ""


## [param player_id] 仅允许植物方控制炮击，[param source] 是玉米炮格子，[param target] 是受击格子。
func cannon(player_id: int, source: Vector2i, target: Vector2i) -> String:
	if phase == Phase.Finished or _mode.get_faction(player_id) != BattleModeBase.Faction.Plant:
		return "当前不能使用玉米加农炮"
	return "" if _field.fire_cannon(source, target) else "玉米炮未装填完成或目标无效"


## [param player_id] 只允许植物方收取房主已确认仍有效的 [param coin]。
func collect_coin(player_id: int, coin: Coin) -> String:
	if phase == Phase.Finished or _mode.get_faction(player_id) != BattleModeBase.Faction.Plant or not is_instance_valid(coin) or coin.is_get:
		return "金币不可收取"
	coin._on_button_pressed()
	return ""


## 按本波规则向 [param lane] 投放 [param id]，[param column] 供格目标兵种使用；成功后优先扣免费库存，否则扣脑力，并记录一次投放。
func _deploy(id: CharacterRegistry.ZombieType, lane: int, column: int = -1) -> String:
	if phase != Phase.Deploying:
		return "当前不能投放"
	# 规则和计数均由房主保存，客户端只发送投放意图。
	var rule := config.waves[wave].get_rule(id) # 当前波次的投放规则。
	if rule == null:
		return "该兵种尚未解锁"
	var count: int = deployed.get(id, 0) # 整局已投放该兵种的次数，包含免费和付费。
	var spent: int = stock_used.get(id, 0) # 只累计已使用的免费库存。
	var free := stock_remaining(id, wave, spent) > 0 # 自带库存优先使用，不需要脑力。
	if not free and quota < rule.brain_cost:
		return "脑力不足"
	if zombie_cd.get(id, 0.0) > 0.0:
		return "僵尸正在冷却"
	if not config.zombie_selectable(id):
		return "该兵种不适用当前地图"
	if not _field.deploy(id, lane, column):
		return "该位置无法投放"
	if free:
		stock_used[id] = spent + 1
	else:
		quota -= rule.brain_cost
	used[wave] += 1
	deployed[id] = count + 1
	zombie_cd[id] = zombie_cooldown_duration(id, wave, wave_elapsed)
	# 没有可免费投放或购买的合法兵种时，本次可靠回执立即进入清场。
	if not _has_affordable_deployment():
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
	var costs: Dictionary[int, int] = {} # 同一房主给双方提供真实卡费，避免客机估算紫卡数量。
	for id: int in plant_cd:
		costs[id] = plant_cost(id)
	for refs: Array in _decks.get(true, []):
		for reference: ResourceCardReference in refs:
			var key := card_key(reference) # 尚未种下的卡也有基础费用。
			costs[key] = plant_cost(key)
	return {
		"plant_costs": costs, "coins": _field.match_coins,
		"phase": phase, "wave": wave, "seconds": seconds, "wave_elapsed": wave_elapsed, "quota": quota, "sun": sun,
		"plants": plant_cd.duplicate(), "zombies": zombie_cd.duplicate(), "deployed": deployed.duplicate(), "stock_used": stock_used.duplicate(),
		"used": used.duplicate(), "surrendered": surrendered, "alive": _field.zombie_manager.curr_zombie_num,
		"winner": winner,
	}
