## 一局双人对战的阵营与开局选卡状态。由房间持有，不挂入单机场景，也不读写玩家存档。
@abstract
extends RefCounted
class_name BattleModeBase

## 对战身份与连接顺序无关，未参战的玩家没有操作权限。
enum Faction {
	None, ## 不属于本局。
	Plant, ## 防守方。
	Zombie, ## 进攻方。
}

## 双方阵容均已锁定时发出一次；监听者可据此准备战场。
signal loadouts_locked

## 本局防守方玩家编号，整局不变。
var _plant_player_id: int
## 本局进攻方玩家编号，整局不变。
var _zombie_player_id: int
## 按阵营保存已确认的有序卡组列表；各卡组只保存独立卡牌引用。
var _loadouts: Dictionary[Faction, Array] = {}


## 使用模式已分配的 [param plant_player_id] 和 [param zombie_player_id] 初始化空对局。
## 房间应通过 [method BattleModeConfig.create_match] 创建实例。
func _init(plant_player_id: int, zombie_player_id: int) -> void:
	_plant_player_id = plant_player_id
	_zombie_player_id = zombie_player_id


## 返回 [param player_id] 在本局的阵营；未知编号返回 [code]Faction.None[/code]。
func get_faction(player_id: int) -> Faction:
	if player_id == _plant_player_id:
		return Faction.Plant
	if player_id == _zombie_player_id:
		return Faction.Zombie
	return Faction.None


## 返回 [param faction] 对应的玩家编号；无效阵营返回 0。
func get_player_id(faction: Faction) -> int:
	match faction:
		Faction.Plant:
			return _plant_player_id
		Faction.Zombie:
			return _zombie_player_id
	return 0


## 返回 [param faction] 是否已确认整套阵容；可用于展示对手的准备状态而不公开卡组。
func has_loadout(faction: Faction) -> bool:
	return _loadouts.has(faction)


## 返回双方是否均已提交有效阵容。
func is_ready() -> bool:
	return has_loadout(Faction.Plant) and has_loadout(Faction.Zombie)


## 一次性锁定 [param player_id] 的全部 [param decks]，每项为按槽位排序的卡牌引用数组。[br]
## 成功返回空字符串，双方就绪时发出 [signal loadouts_locked]。失败返回原因，不保留部分提交。
func submit_loadout(player_id: int, decks: Array) -> String:
	# 由房间提供发送者编号，不接受选卡数据自行指定阵营。
	var faction := get_faction(player_id)
	if faction == Faction.None:
		return "玩家不属于本局。"
	if has_loadout(faction):
		return "本局阵容已经锁定。"
	# 先检查嵌套数组及引用，具体卡组数量与卡池由模式决定。
	for deck: Variant in decks:
		if not deck is Array:
			return "每套卡组必须是卡牌数组。"
		# 拒绝空引用、未配置角色及非法模仿修饰。
		for reference: Variant in deck:
			if not reference is ResourceCardReference or not reference.is_valid():
				return "阵容中存在无效卡牌。"
	# 模式校验通过前不改写本局状态。
	var error := _validate_loadout(faction, decks)
	if not error.is_empty():
		return error
	# 确认后与选卡界面的可编辑引用分离。
	var locked: Array[Array] = []
	# 保留模式约定的卡组顺序。
	for deck: Array in decks:
		locked.append(_copy_deck(deck))
	_loadouts[faction] = locked
	if is_ready():
		loadouts_locked.emit()
	return ""


## 返回 [param faction] 的第 [param deck_number] 套卡组副本，编号从 1 开始。
## 未提交或编号越界时返回空数组；主机按接收者权限分发，避免泄露对手阵容。
func get_deck(faction: Faction, deck_number: int = 1) -> Array[ResourceCardReference]:
	if not has_loadout(faction) or deck_number < 1 or deck_number > _loadouts[faction].size():
		return []
	return _copy_deck(_loadouts[faction][deck_number - 1])


## 按原顺序复制已校验的 [param deck]，避免调用方改写本局锁定的卡牌身份。
func _copy_deck(deck: Array) -> Array[ResourceCardReference]:
	# 只复制身份，不携带卡槽费用、冷却或场景节点。
	var result: Array[ResourceCardReference] = []
	# 每张卡由已有的引用接口按正确属性顺序构造。
	for reference: ResourceCardReference in deck:
		result.append(reference.copy_reference())
	return result


## 校验 [param faction] 的完整 [param decks]。每张引用已通过身份检查，成功返回空字符串。
@abstract func _validate_loadout(faction: Faction, decks: Array) -> String


## 双方就绪后返回独立的战场参数，未就绪返回 null；由后续战场接入层负责加载场景。
@abstract func create_level_data() -> ResourceLevelData
