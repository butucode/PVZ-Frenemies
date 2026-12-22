## 经典攻防战的单局规则。开局锁定一套植物卡组和三套进攻卡组，三波使用同一份战场参数。
extends BattleModeBase
class_name ClassicDefenseMode

## 创建本局时复制的规则，运行中的费用、冷却及剩余名额不写入此资源。
var _config: ClassicDefenseConfig


## 保存已抽取的 [param plant_player_id]、[param zombie_player_id] 和本局独立的 [param config]。
func _init(plant_player_id: int, zombie_player_id: int, config: ClassicDefenseConfig) -> void:
	super(plant_player_id, zombie_player_id)
	_config = config


## 返回当前对局的规则副本，供选卡界面或战场读取；修改副本不影响主机后续校验。
func get_config() -> ClassicDefenseConfig:
	return _config.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as ClassicDefenseConfig


## 校验 [param faction] 提交的全部 [param decks]。僵尸方须一次提交三波，任一波无效都不能锁定。
## 返回首个错误的说明，空字符串表示可以确认。
func _validate_loadout(faction: Faction, decks: Array) -> String:
	if faction == Faction.Plant:
		if decks.size() != 1:
			return "植物方只能提交一套卡组。"
		return _validate_plant_deck(decks[0])
	if decks.size() != _config.waves.size():
		return "僵尸方须一次提交三波卡组。"
	# 每波分别检查候选池、卡槽和可投放总量，跨波可重复使用同一兵种。
	for index: int in range(_config.waves.size()):
		# 首个未通过的波次用于引导玩家回到对应的选卡页。
		var error := _config.waves[index].validate_deck(decks[index])
		if not error.is_empty():
			return "第 %d 波：%s" % [index + 1, error]
	return ""


## 按房间植物池校验 [param deck]，普通卡与同种模仿卡可共存；成功返回空字符串。
func _validate_plant_deck(deck: Array) -> String:
	if deck.is_empty() or deck.size() > _config.plant_slots:
		return "请选择 1 至 %d 张植物卡牌。" % _config.plant_slots
	# 完整选卡键包含模仿修饰，遵循现有卡牌系统的身份约定。
	var selected: Dictionary[Vector3i, bool] = {}
	# 模仿者只有一个选卡入口，即便目标植物不同也不能携带两张。
	var has_imitater := false
	# 每张卡必须属于本局允许的植物池。
	for reference: ResourceCardReference in deck:
		if reference.card_type != ResourceCardReference.CardType.Plant or not _config.plant_pool.has(reference.content_id):
			return "植物方只能选择本局开放的植物。"
		if selected.has(reference.get_selection_key()):
			return "不能重复选择相同的植物卡牌。"
		selected[reference.get_selection_key()] = true
		if reference.is_imitater:
			if not _config.allow_imitater or has_imitater:
				return "本局未开放模仿者或已有模仿卡。"
			has_imitater = true
	return ""


## 双方锁定阵容后，返回全新的前院战场参数；未就绪返回 null。[br]
## 对战波次独立于单机轮次，跳过自动刷怪、单机选卡与多轮读档，保留普通产光和进屋检测。
func create_level_data() -> ResourceLevelData:
	if not is_ready():
		return null
	# 不复制单机关卡资源，也不写入 Global.game_para 或触发切场景。
	var level := ResourceLevelData.new()
	level.game_sences = MainSceneRegistry.MainScenes.MainGameFront
	level.game_BG = ConstLevelData.GameBg.FrontDay
	level.game_BGM = ConstLevelData.GameBGM.FrontDay
	level.game_round = 1
	level.monster_mode = ConstLevelData.E_MonsterMode.Null
	level.is_zombie_mode = false
	level.is_zombie_can_home = true
	level.is_lawn_mover = _config.lawn_mowers
	level.look_show_zombie = false
	level.can_choosed_card = false
	level.max_choosed_card_num = _config.plant_slots
	level.start_sun = _config.starting_sun
	level.prechosen_cards = get_deck(Faction.Plant)
	return level
