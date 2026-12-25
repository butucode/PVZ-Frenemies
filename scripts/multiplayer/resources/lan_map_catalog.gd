## 联机所有玩法共用的六张原版地图、原版地形数据及地图选择规则。
extends RefCounted

## 房间随机选项，不是具体地图编号。
const RANDOM := -1
## 等待房间尚未锁定地图的标记。
const UNSET := -2
## 默认地图对应原版白天前院。
const DEFAULT := ConstLevelData.GameBg.FrontDay
## 顺序固定，编号沿用原版背景枚举。
const IDS := [0, 1, 2, 3, 4, 5]
## 面向玩家的地图名称。
const TITLES := ["白天前院", "夜间前院", "白天泳池", "夜间泳池迷雾", "白天屋顶", "夜间屋顶"]
## 原版关卡背景对应原版战场场景，不复制玩法逻辑。
const SCENES := [
	MainSceneRegistry.MainScenes.MainGameFront, MainSceneRegistry.MainScenes.MainGameFront,
	MainSceneRegistry.MainScenes.MainGameBack, MainSceneRegistry.MainScenes.MainGameBack,
	MainSceneRegistry.MainScenes.MainGameRoof, MainSceneRegistry.MainScenes.MainGameRoof
]
## 各原版场景的联机适配场景路径，所有未来玩法共用此映射。
const FIELD_PATHS := [
	"res://scenes/multiplayer/lan_front_field.tscn",
	"res://scenes/multiplayer/lan_back_field.tscn",
	"res://scenes/multiplayer/lan_roof_field.tscn"
]
## 无僵王的夜间屋顶沿用屋顶主题；其余地图沿用对应单机原版主题。
const THEMES := [
	ConstLevelData.GameBGM.FrontDay, ConstLevelData.GameBGM.FrontNight, ConstLevelData.GameBGM.Pool,
	ConstLevelData.GameBGM.Fog, ConstLevelData.GameBGM.Roof, ConstLevelData.GameBGM.Roof
]
## 原版夜间前院初始墓碑数。
const NIGHT_TOMBSTONES := 5
## 原版泳池在背景图片上是单独的两个精灵，预览按原坐标合成，避免留白。
const POOL_BASE_ART := [preload("res://assets/image/background/pool_base.jpg"), preload("res://assets/image/background/pool_base_night.jpg")]
const POOL_WATER_ART := [preload("res://assets/image/background/pool.jpg"), preload("res://assets/image/background/pool_night.jpg")]
## 仅缓存两张地图的静态预览，不替换原版战场纹理。
static var _previews: Dictionary[int, Texture2D] = {}


## 判断 [param id] 是否为具体地图。
static func concrete_valid(id: int) -> bool:
	return id in IDS


## 判断 [param id] 是否为合法房间选项。
static func selection_valid(id: int) -> bool:
	return id == RANDOM or concrete_valid(id)


## 房主解析 [param choice] 为实际地图；非法选择返回未锁定标记。
static func resolve(choice: int) -> int:
	if choice == RANDOM:
		return IDS[randi_range(0, IDS.size() - 1)]
	return choice if concrete_valid(choice) else UNSET


## 返回 [param id] 的中文名称。
static func title(id: int) -> String:
	return TITLES[id] if concrete_valid(id) else ("随机" if id == RANDOM else "未确定")


## 返回 [param id] 的原版背景，不在网络中传路径。
static func base_background(id: int) -> Texture2D:
	return ConstLevelData.GameBgTextureMap[id] if concrete_valid(id) else null


## [param id] 对应的完整静态预览；泳池按原版精灵坐标合成原始水面贴图，不生成新美术文件。
static func preview(id: int) -> Texture2D:
	if not concrete_valid(id) or not has_pool(id):
		return base_background(id)
	if not _previews.has(id):
		var image: Image = base_background(id).get_image() # 原版完整泳池地图底图。
		image.convert(Image.FORMAT_RGBA8)
		var variant_id := 0 if id == ConstLevelData.GameBg.Pool else 1 # 白天与夜间原版水面。
		var base: Image = POOL_BASE_ART[variant_id].get_image() # 原版 PoolBase 精灵尺寸721×162。
		base.convert(Image.FORMAT_RGBA8)
		image.blit_rect(base, Rect2i(Vector2i.ZERO, base.get_size()), Vector2i(250, 276))
		var water: Image = POOL_WATER_ART[variant_id].get_image() # 原版 Pool 节点的比例约1.00531×1.02405。
		water.convert(Image.FORMAT_RGBA8)
		water.resize(724, 163)
		image.blit_rect(water, Rect2i(Vector2i.ZERO, water.get_size()), Vector2i(247, 276))
		_previews[id] = ImageTexture.create_from_image(image)
	return _previews[id]


## [param id] 对应的原版场景编号。
static func scene_id(id: int) -> MainSceneRegistry.MainScenes:
	return SCENES[id] as MainSceneRegistry.MainScenes


## [param id] 对应的通用联机战场，按实际原版场景装载，不从网络接收资源路径。
static func field_scene(id: int) -> PackedScene:
	return load(FIELD_PATHS[scene_id(id)]) as PackedScene if concrete_valid(id) else null


## [param id] 对应的联机原版主题。
static func bgm(id: int) -> ConstLevelData.GameBGM:
	return THEMES[id] as ConstLevelData.GameBGM


## [param id] 是否存在泳池水域。
static func has_pool(id: int) -> bool:
	return id in [2, 3]


## [param id] 是否有浓雾。
static func has_fog(id: int) -> bool:
	return id == 3


## [param id] 是否是屋顶。
static func has_roof(id: int) -> bool:
	return id in [4, 5]


## [param id] 是否生成墓碑。
static func has_tombstones(id: int) -> bool:
	return id == 1


## [param id] 是否为日间；昼夜与天降阳光一致。
static func is_day(id: int) -> bool:
	return id in [0, 2, 4]


## 返回 [param id] 对应的简短地图机制说明。
static func description(id: int) -> String:
	match id:
		0: return "白天有天降阳光，蘑菇需要咖啡豆。"
		1: return "没有天降阳光，蘑菇醒着，草坪有墓碑。"
		2: return "六条水陆线路，水域需适用植物和僵尸。"
		3: return "六条水陆线路，有浓雾，无天降阳光。"
		4: return "屋顶斜坡，需花盆及适合屋顶的攻击方式。"
		5: return "屋顶斜坡，需花盆；无天降阳光，蘑菇醒着。"
	return "每局准备完成后随机揭晓地图，再选择适用卡牌。"


## 使用 [param id] 创建独立原版关卡地形数据；不启动单机自然出怪或僵王。
static func create_level(id: int) -> ResourceLevelData:
	if not concrete_valid(id):
		return null
	var level := ResourceLevelData.new() # 只复制原版地图的地形和环境机制。
	level.game_sences = scene_id(id)
	level.game_BG = id as ConstLevelData.GameBg
	level.game_BGM = bgm(id)
	level.is_day = is_day(id)
	level.is_day_sun = level.is_day
	level.is_fog = has_fog(id)
	level.is_have_tombston = has_tombstones(id)
	level.init_tombstone_num = NIGHT_TOMBSTONES if level.is_have_tombston else 0
	level.monster_mode = ConstLevelData.E_MonsterMode.Null
	level.look_show_zombie = false
	level.can_choosed_card = false
	return level


## 地图地形与规则的有序签名，用于入房核对；不包含显示名称。
static func signature() -> PackedByteArray:
	var data := [] # 与地图编号顺序一致。
	for id: int in IDS:
		data.append([id, scene_id(id), bgm(id), is_day(id), has_fog(id), has_tombstones(id), NIGHT_TOMBSTONES if has_tombstones(id) else 0])
	return var_to_bytes(data)


## [param id] 植物在 [param map_id] 的提示；不限制选择。
static func plant_warning(id: int, map_id: int) -> String:
	if map_id == RANDOM:
		return ""
	if id == 12 and not has_tombstones(map_id):
		return "不推荐用于本关：当前没有墓碑"
	if id in [17, 20, 25, 44] and not has_pool(map_id):
		return "不推荐用于本关：需要水域"
	if id == 26 and not has_fog(map_id):
		return "不推荐用于本关：当前没有浓雾"
	if id == 34 and not has_roof(map_id):
		return "不推荐用于本关：当前不是屋顶"
	if id in [22, 47] and has_roof(map_id):
		return "不推荐用于本关：需要草地"
	if id == 36 and not is_day(map_id):
		return "不推荐用于本关：夜间蘑菇无需唤醒"
	if id in [9, 10, 11, 13, 14, 15, 16, 25, 32, 43] and is_day(map_id):
		return "白天会睡觉，需要咖啡豆唤醒"
	return ""


## 根据 [param map_id] 和无模仿编码的已选植物 [param plant_ids] 返回阵容风险；空字符串表示无需提醒。[br]
## 屋顶的普通植物需要花盆，泳池至少携带一种可直接种在水格的植物；本提示不作为卡组合法性限制。
static func plant_lineup_warning(map_id: int, plant_ids: PackedInt32Array) -> String:
	if has_roof(map_id) and not plant_ids.has(CharacterRegistry.PlantType.P034FlowerPot):
		return "你没有选择花盆！\n没有花盆，大多数植物无法种在屋顶。\n仍然要开始游戏吗？"
	if has_pool(map_id):
		for id: int in [CharacterRegistry.PlantType.P017LilyPad, CharacterRegistry.PlantType.P020TangleKelp, CharacterRegistry.PlantType.P025SeaShroom]: # 三种原版可直接种植于水格的植物；猫尾草需要睡莲作为升级前置。
			if plant_ids.has(id):
				return ""
		return "你没有选择能直接种在水中的植物！\n可以选择睡莲或其他水生植物。\n仍然要开始游戏吗？"
	return ""


## [param id] 僵尸能否在 [param map_id] 的任意路线部署。
static func zombie_selectable(id: int, map_id: int) -> bool:
	return CharacterRegistry.ZombieInfo.has(id) and id != 1001 and (has_pool(map_id) or CharacterRegistry.ZombieInfo[id][CharacterRegistry.ZombieInfoAttribute.ZombieRowType] != CharacterRegistry.ZombieRowType.Pool)


## [param id] 僵尸在 [param map_id] 不适用的原因。
static func zombie_warning(id: int, map_id: int) -> String:
	if not has_pool(map_id) and id in [12, 15]:
		return "不适用：当前地图没有泳池"
	return "不适用：特殊玩法角色"
