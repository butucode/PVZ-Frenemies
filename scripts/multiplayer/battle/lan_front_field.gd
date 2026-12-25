## 联机前院复用单机草坪、行、角色及碰撞。选卡和菜单由联机层接管，不启动单机刷怪与存档。
extends MainGameManager
class_name LanFrontField

## 仅房主接收真实进屋检测，交给当前玩法判胜。
signal house_breached
## 房主在 [param zombie] 仍保有动画和部件时记录死亡表现。
signal zombie_fell(zombie: Zombie000Base)
## [param plant] 的原生爆炸组件实际触发，铲除和未出土的雷不会误报。
signal detonated(plant: Plant000Base)
## 初始地图场景物件全部创建后通知房主开始演出。
signal scenery_loaded
## 初始墓碑等异步地形是否已经建立。
var scenery_ready := false
## 客机墓碑在当前快照中存在的格子。
var _tombstones_present: Dictionary[Vector2i, bool] = {}

## 最后一只敌人倒下的世界位置，极端情况下以草坪中央作为初始值。
var last_fall := Vector2(400, 315)
## 进屋者只用于终局镜头，不改变原僵尸的碰撞和计数归属。
var intruder: Zombie000Base

## 客机最新快照中每格普通植物，兼容原有查询；完整层位同步到只读展示格子的引用。
var plant_views: Dictionary[Vector2i, Plant000Base] = {}
## 客机坑洞的纯视觉节点，未启动单机坑洞计时器。
var crater_views: Dictionary[Vector2i, Node2D] = {}
## 本次完整快照仍有坑洞的格子索引，用来清理已经恢复的坑洞。
var _craters_present: Dictionary[Vector2i, bool] = {}
## 当前对局收集的金币总面值，离开对局即销毁，不修改单机银行。
var match_coins: int = 0
## 入树前由战场设置，仅房主创建能参与碰撞和伤害结算的角色。
var authoritative: bool = false
## 仅权威前院在开始时绑定经典攻防经济配置，退出场景即释放。
var _sun_config: ClassicDefenseConfig
## 客机冰道的同步区间，行号对应每条冰道的最左坐标和右端坐标。
var ice_view_ranges: Dictionary[int, Array] = {}


## 子管理器入树时读取独立的 [member MainGameManager.game_para]，不使用单机关卡或测试参数。
func set_game_para() -> void:
	Global.main_game = self


## 在双方加载阶段只初始化场地。客机保留背景和格子几何，不启动单机战斗流程。
func _ready() -> void:
	# 仅保留场地和角色的绘制，联机操作栏独立于这些单机画布。
	for layer: CanvasLayer in [$CanvasLayerUI, $CanvasLayerCardSlot, $CanvasLayerDropItem, $CanvasLayerTemp]:
		# 单机输入和对话框不能绕过联机阵营权限或单独暂停。
		layer.hide()
		layer.process_mode = Node.PROCESS_MODE_DISABLED
	hand_manager.process_mode = Node.PROCESS_MODE_DISABLED
	detect_component_global.disable_component(ComponentNormBase.E_IsEnableFactor.Global)
	background_manager.init_manager()
	# 原版初始化规范列编号；两端以真实数组坐标为唯一列号，避免屋顶坑洞等用反列。
	plant_cell_manager.tomb_stone_manager.init_tomb_stone_manager(game_para)
	# 金盏花和吸金磁使用本局金币，单机花园植物、银行及关卡进度仍与联机隔离。
	EventBus.unsubscribe("create_garden_plant", drop_item_manager.dim_garden_plant.create_garden_plant)
	var coins: Node2D = drop_item_manager.dim_coin.all_drop_coin_parent # 金币需要与草坪共用世界坐标及暂停时钟。
	coins.reparent(self, false)
	coins.z_index = 4001
	coins.child_entered_tree.connect(_prepare_coin)
	bombs.child_entered_tree.connect(_keep_effect)
	for row: ZombieRow in zombie_manager.all_zombie_rows: # 终局只冻结逻辑，已经抛出的部件可继续落地。
		row.child_entered_tree.connect(_keep_effect)
	if not authoritative:
		scenery_ready = true
		scenery_loaded.emit()
		return
	EventBus.subscribe("zombie_go_home", _on_breach)
	suns.child_entered_tree.connect(_prepare_sun)
	for row: Array in plant_cell_manager.all_plant_cells: # 模仿者变身等单机关联创建也监听引爆信号。
		for cell: PlantCell in row:
			cell.signal_plant_create.connect(_watch_plant)
	zombie_manager.init_manager()
	for row: ZombieRow in zombie_manager.all_zombie_rows: # 同时捕获技能产生的小鬼。
		row.child_entered_tree.connect(_watch_zombie)
	# 静态场地快照使用原位小推车；尚无战斗帧供客机同步开场滑入的临时坐标。
	game_item_manager.gim_lawn_mover.set_meta(&"lan_initial_mowers_static", true)
	game_item_manager.init_manager()
	game_item_manager.gim_lawn_mover.remove_meta(&"lan_initial_mowers_static")
	if game_para.is_have_tombston and game_para.init_tombstone_num > 0:
		await plant_cell_manager.tomb_stone_manager.create_tombstone(game_para.init_tombstone_num)
		# 首帧场景演出必须包含已完全升起的墓碑，避免客机初次看到地下墓碑。
		await get_tree().create_timer(1.2, false).timeout
	scenery_ready = true
	scenery_loaded.emit()


## 双方加载完毕后由主机启动一次正常攻击、移动和天降阳光；[param config] 仅本场经典攻防使用。
func begin(config: ClassicDefenseConfig = null) -> void:
	_sun_config = config
	if config != null:
		day_suns_manager.configure_sun_intervals(config.first_day_sun_interval, config.repeat_day_sun_interval)
	main_game_progress = E_MainGameProgress.MAIN_GAME
	if game_para.is_day_sun:
		day_suns_manager.start_day_sun()
	if authoritative and is_instance_valid(background_manager.fog):
		background_manager.fog.start_round()


## [param effect] 是已经脱离战斗的特效。跟随全局暂停，终局冻结草坪时仍可播放。
func _keep_effect(effect: Node) -> void:
	if effect is BombEffectBase or effect is ZombieDropBase or effect is CharredComponent or effect is ZombieDeathBomb:
		effect.process_mode = PROCESS_MODE_PAUSABLE


## 记录 [param unit] 的死亡回调，跟踪奖杯真实掉落位置。
func _watch_zombie(unit: Node) -> void:
	if unit is Zombie000Base and not unit.signal_character_death.is_connected(_remember_fall.bind(unit)):
		unit.signal_character_death.connect(_remember_fall.bind(unit), CONNECT_ONE_SHOT)


## 在 [param zombie] 离场前保存其脚下位置，不引用已经移除的角色。
func _remember_fall(zombie: Zombie000Base) -> void:
	if not zombie.is_hypno:
		last_fall = zombie.global_position
		zombie_fell.emit(zombie)


## 仅允许场上仍存活的敌方 [param zombie] 触发进屋，避开单机失败演出及重开写档。
func _on_breach(zombie: Zombie000Base) -> void:
	if zombie_manager.is_game_running() and is_instance_valid(zombie) and not zombie.is_death \
			and not zombie.is_hypno and zombie_manager.all_zombies_1d.has(zombie):
		intruder = zombie
		house_breached.emit()


## 天降和植物产出的 [param item] 均由房主按网络编号结算，不读取本机的自动拾取偏好。
func _prepare_sun(item: Node) -> void:
	if item is Sun:
		# 在入树 ready 前保留原始图形尺寸，仅将真实奖励切换为本局配置。
		if _sun_config != null:
			item.visual_sun_value = item.get_visual_sun_value()
			item.sun_value = _sun_config.sun_reward(item.sun_value)
		item.allow_auto_collect = false
		item.get_node("Button").disabled = true


## [param item] 是本局掉落金币；移除单机自动拾取行为，所有面值仅计入本局。
func _prepare_coin(item: Node) -> void:
	if item is Coin:
		item.allow_auto_collect = false
		item.local_credit = _credit_coin
		item.get_node("Button").disabled = true


## 将本局拾取/吸取的 [param value] 计入临时金币总数。
func _credit_coin(value: int) -> void:
	if authoritative:
		match_coins += value


## 监听 [param cell] 新创建的 [param plant_type]（包括模仿者转化结果），转发真实爆炸。
func _watch_plant(cell: PlantCell, plant_type: CharacterRegistry.PlantType) -> void:
	for unit: Variant in cell.plant_in_cell.values(): # 只能监听这次真正种下的一株。
		if not is_instance_valid(unit) or unit.plant_type != plant_type or unit.is_death:
			continue
		var bomb := unit.get_node_or_null("BombComponent") as BombComponentBase # 无爆炸组件的植物无需注册。
		if bomb != null and not bomb.signal_bomb_once.is_connected(detonated.emit.bind(unit)):
			bomb.signal_bomb_once.connect(detonated.emit.bind(unit), CONNECT_ONE_SHOT)


## 返回 [param index] 的 [param layer] 种植层；越界、空位、死亡和待移除都返回空。
func plant_for_preview(index: Vector2i, layer: int = CharacterRegistry.PlacePlantInCell.Norm) -> Plant000Base:
	if not valid_cell(index) or layer < 0 or layer > CharacterRegistry.PlacePlantInCell.Float:
		return null
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 客机同样只填入无碰撞的展示引用。
	var plant: Variant = cell.plant_in_cell.get(layer) # 每层有独立占位。
	if not is_instance_valid(plant) or plant.is_death or plant.is_queued_for_deletion():
		return null
	return plant


## [param index] 是否存在原版蹦极可偷的任意植物层位，主客机共用同一规则。
func has_bungi_target(index: Vector2i) -> bool:
	if not valid_cell(index):
		return false
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 客机层位引用由快照填入。
	return cell.get_bungi_target() != null


## [param index] 内铲子按照 [param point] 的位置选择浮层、普通层或壳，最后回退至花盆。
func shovel_layer(index: Vector2i, point: Vector2) -> int:
	if not valid_cell(index):
		return -1
	var box := screen_rect(index) # 使用同一可见草坪矩形，不复制主机鼠标状态。
	var y := (point.y - box.position.y) / box.size.y # 格子内纵向比例。
	var layers := [CharacterRegistry.PlacePlantInCell.Float, CharacterRegistry.PlacePlantInCell.Norm, CharacterRegistry.PlacePlantInCell.Shell, CharacterRegistry.PlacePlantInCell.Down] # 顶部优先浮层，中部优先主体。
	if y >= 2.0 / 3.0:
		layers = [CharacterRegistry.PlacePlantInCell.Shell, CharacterRegistry.PlacePlantInCell.Norm, CharacterRegistry.PlacePlantInCell.Down, CharacterRegistry.PlacePlantInCell.Float]
	elif y >= 1.0 / 3.0:
		layers = [CharacterRegistry.PlacePlantInCell.Norm, CharacterRegistry.PlacePlantInCell.Shell, CharacterRegistry.PlacePlantInCell.Down, CharacterRegistry.PlacePlantInCell.Float]
	for layer: int in layers: # 无首选层时才回退。
		if plant_for_preview(index, layer) != null:
			return layer
	return -1


## [param plant_type] 在 [param index] 的真实种植条件由原版资源裁决。
## 花盆、睡莲、紫卡及保龄球使用各自原生条件；花园幼苗和空白模仿入口不允许落地。
func can_plant_at(plant_type: int, index: Vector2i, imitater: bool = false) -> bool:
	if not valid_cell(index) or not CharacterRegistry.PlantInfo.has(plant_type) or plant_type in [CharacterRegistry.PlantType.P999Imitater, CharacterRegistry.PlantType.P1000Sprout]:
		return false
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 真实格子或完整客机占位。
	var condition: ResourcePlantCondition = CharacterRegistry.PlantInfo[plant_type][CharacterRegistry.PlantInfoAttribute.PlantConditionResource]
	if imitater and (condition.is_purple_card or plant_type >= CharacterRegistry.PlantType.P999Imitater):
		return false
	return condition.judge_is_can_plant(cell, plant_type)


## 为已被原版条件拒绝的 [param plant_type] 和 [param index] 提供简短本地解释，不代替实际裁决。
func plant_rejection(plant_type: int, index: Vector2i) -> String:
	if not valid_cell(index):
		return "请选择草坪内的格子"
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 使用本地已同步的占位与地形。
	var condition: ResourcePlantCondition = CharacterRegistry.PlantInfo[plant_type][CharacterRegistry.PlantInfoAttribute.PlantConditionResource] # 复用角色原生条件。
	if condition.is_purple_card:
		return "需要对应前置植物" if condition.get_preplant_purple(cell, plant_type) == null else "这里不能升级"
	if is_instance_valid(cell.plant_in_cell[condition.place_plant_in_cell]):
		return "该位置已有植物"
	if plant_type == CharacterRegistry.PlantType.P036CoffeeBean:
		return "请选择正在睡觉的植物"
	if plant_type == CharacterRegistry.PlantType.P012GraveBuster:
		return "请选择墓碑"
	if not cell.can_common_plant:
		return "这格暂时无法种植"
	if not (condition.plant_condition & cell.curr_condition):
		if cell.curr_condition & 8 and condition.plant_condition & 16:
			return "需要先放睡莲"
		if cell.curr_condition & 32 and condition.plant_condition & 4:
			return "需要先放花盆"
		return "该植物不适合此地形"
	return "这里不能种植"


## 主机将 [param plant_type] 种到 [param cell_index]，可按 [param imitater] 先生成模仿者。
## 非法或已占用时返回 false，由房主规则避免扣费。
func plant_at(plant_type: CharacterRegistry.PlantType, cell_index: Vector2i, imitater: bool = false) -> bool:
	if not authoritative or not zombie_manager.is_game_running() or not can_plant_at(plant_type, cell_index, imitater):
		return false
	var cell: PlantCell = plant_cell_manager.all_plant_cells[cell_index.x][cell_index.y] # 已按原版判断确实可种植。
	var plant := cell.create_plant(plant_type, imitater, true, false, false, false) as Plant000Base # 种植粒子静音，确认后只为操作者播放。
	return plant != null


## [param plant_type] 在 [param index] 的种植虚影锚点，与真实层位及花盆抬高一致。
func plant_preview_position(plant_type: int, index: Vector2i) -> Vector2:
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 调用方已检查格子有效。
	var condition: ResourcePlantCondition = CharacterRegistry.PlantInfo[plant_type][CharacterRegistry.PlantInfoAttribute.PlantConditionResource]
	var layer := condition.place_plant_in_cell # 真实植物占用的位置。
	var point: Vector2 = cell.get_new_plant_static_shadow_global_position(layer) # 房主的底部植物已抬高中层。
	if not authoritative and layer in [CharacterRegistry.PlacePlantInCell.Norm, CharacterRegistry.PlacePlantInCell.Shell]:
		var bottom := plant_for_preview(index, CharacterRegistry.PlacePlantInCell.Down) as Plant000DownBase # 展示对象不重新挂载原生碰撞容器。
		if bottom != null:
			point -= bottom.plant_up_position
	return point


## 在应用完整客机快照前清空上一帧层位、地形及坑洞存在标记。
func reset_plant_views() -> void:
	plant_views.clear()
	_craters_present.clear()
	_tombstones_present.clear()
	for row: Array in plant_cell_manager.all_plant_cells: # 恢复空白草坪，再按本帧重复填入。
		for cell: PlantCell in row:
			for layer: int in cell.plant_in_cell:
				cell.plant_in_cell[layer] = null
			cell.curr_condition = cell.ori_condition
			cell.can_common_plant = true


## 将无战斗逻辑的 [param plant] 写入 [param index] 的 [param layer] 展示占位。
func mirror_plant(index: Vector2i, layer: int, plant: Plant000Base) -> void:
	if not valid_cell(index):
		return
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 不插入碰撞树，只填引用。
	cell.plant_in_cell[layer] = plant
	if layer == CharacterRegistry.PlacePlantInCell.Norm:
		plant_views[index] = plant
	plant.plant_cell = cell
	if plant is Plant048CobCannon:
		var next := cell.right_neighbor() # 玉米炮的前轮使用同一个实体，不加第二次编号。
		if is_instance_valid(next):
			next.plant_in_cell[layer] = plant
			plant_views[index + Vector2i(0, 1)] = plant


## 镜像 [param index] 的原始条件、[param can_plant] 和 [param crater_stage]（0 无，1/2 两阶段）。
## [param tombstone_frame] 为0表示无墓碑，其余为原版贴图帧编号加1；[param tomb_mask]、[param tomb_y]、[param mound_y] 为原版动画位置。
func mirror_cell_state(index: Vector2i, condition: int, can_plant: bool, crater_stage: int, tombstone_frame: int = 0, tomb_mask: float = 0.0, tomb_y: float = 0.0, mound_y: float = 0.0) -> void:
	if not valid_cell(index):
		return
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 无碰撞和单机生成行为。
	cell.curr_condition = condition
	cell.can_common_plant = can_plant
	if crater_stage > 0:
		_craters_present[index] = true
		if not crater_views.has(index):
			var crater := SceneRegistry.DOOM_SHROOM_CRATER.instantiate() as Node2D # 仅保留原版对应地形的坑洞贴图。
			crater.set_script(null)
			cell.add_child(crater)
			crater_views[index] = crater
		var art: Node2D = crater_views[index].get_child(cell._get_crater_type()) # 原版地图对应坑洞组。
		art.visible = true
		art.get_child(0).visible = crater_stage == 1
		art.get_child(1).visible = crater_stage == 2
	if tombstone_frame > 0:
		_tombstones_present[index] = true
		if not is_instance_valid(cell.tombstone):
			cell.tombstone = SceneRegistry.TOMBSTONE.instantiate()
			cell.tombstone.set_meta(&"lan_mirror", true)
			cell.tombstone.init_tombstone(cell)
			cell.add_child(cell.tombstone)
			cell.tombstone.position = Vector2(cell.size.x / 2.0, cell.size.y)
		cell.tombstone.tombstone.frame = tombstone_frame - 1
		cell.tombstone.mound.frame = tombstone_frame - 1
		cell.tombstone.tombstone_mask.position.y = tomb_mask
		cell.tombstone.tombstone.position.y = tomb_y
		cell.tombstone.mound.position.y = mound_y


## 移除已经从最新快照消失的客机坑洞。
func finish_plant_views() -> void:
	for index: Vector2i in crater_views.keys(): # 遍历副本，容许解除阻塞。
		if not _craters_present.has(index):
			crater_views[index].queue_free()
			crater_views.erase(index)
	for row: Array in plant_cell_manager.all_plant_cells: # 移除已被墓碑吞噬者清理的镜像。
		for cell: PlantCell in row:
			if is_instance_valid(cell.tombstone) and not _tombstones_present.has(cell.row_col):
				cell.tombstone.queue_free()
				cell.tombstone = null


## 依据本机格子中的 [param source] 玉米炮和 [param target] 目标格，主机只在充能完成时开炮。
func fire_cannon(source: Vector2i, target: Vector2i) -> bool:
	if not authoritative or not valid_cell(target):
		return false
	var cannon := plant_for_preview(source) as Plant048CobCannon # 双格任一格可选同一炮。
	if cannon == null or not cannon.is_bullet:
		return false
	var cell: PlantCell = plant_cell_manager.all_plant_cells[target.x][target.y] # 炮击命中草坪上的目标格中心。
	cannon.attack_start(cell.global_position + cell.size * 0.5)
	return true


## [param lane] 为目标行；[param column] 仅蹦极僵尸需要合法目标列，其他角色仍在行右侧入场。
## 雪橇必须有可滑行冰道；生成失败不消耗兵种冷却或名额。
func deploy(zombie_type: CharacterRegistry.ZombieType, lane: int, column: int = -1) -> bool:
	if not authoritative or not can_deploy_lane(zombie_type, lane):
		return false
	if zombie_type == CharacterRegistry.ZombieType.Z021Bungi:
		var target := Vector2i(lane, column) # 目标格的权威数组下标。
		if not valid_cell(target):
			return false
		var cell: PlantCell = plant_cell_manager.all_plant_cells[lane][column] # 实际偷取对象由单机蹦极逻辑再次确认。
		if cell.get_bungi_target() == null:
			return false
		var row: ZombieRow = zombie_manager.all_zombie_rows[lane] # 使用真实出生行，避免绕开计数。
		var pos := Vector2(cell.global_position.x + cell.size.x / 2.0, row.zombie_create_position.global_position.y) # 原版普通蹦极落点。
		var init := { # 普通蹦极保留下降前预警，且不计单机自然波次。
			Zombie000Base.E_ZInitAttr.CharacterInitType: Character000Base.E_CharacterInitType.IsNorm,
			Zombie000Base.E_ZInitAttr.Lane: lane,
			Zombie000Base.E_ZInitAttr.CurrWave: -1,
			Zombie000Base.E_ZInitAttr.ParticipatesNaturalRefresh: false,
		}
		return zombie_manager.create_norm_zombie(zombie_type, row, init, pos, GlobalUtils.create_bungi.bind(cell)) != null
	if zombie_type == CharacterRegistry.ZombieType.Z014Bobsled and not can_sled(lane):
		return false
	# 使用现有非自然刷新入口，保留普通移动、攻击、死亡和存活统计。
	var start_x := zombie_manager.all_zombie_rows[lane].zombie_create_position.global_position.x # 同行右侧出生点。
	var spawned := zombie_manager.create_skill_zombie(zombie_type, lane, start_x) # 本地角色场景可能继承普僵根节点的编号。
	if spawned == null:
		return false
	spawned.zombie_type = zombie_type # 联机必须保留投放卡的身份，特别是11号鸭圈继承1号的情况。
	return true


## [param lane] 是否已有覆盖雪橇出生点的冰道；客机仅使用快照判断虚影，房主重新复核。
func can_sled(lane: int) -> bool:
	if lane < 0 or lane >= zombie_manager.all_zombie_rows.size():
		return false
	var start := zombie_manager.all_zombie_rows[lane].zombie_create_position.global_position.x # 雪橇车体判定的行入口。
	if authoritative:
		for road: IceRoad in zombie_manager.all_ice_roads[lane]: # 单机冰道系统实际注册的对象。
			if is_instance_valid(road) and not road.is_queued_for_deletion() and road.texture_rect.global_position.x - road.texture_rect.size.x < start - 50.0:
				return true
	else:
		for extent: Vector2 in ice_view_ranges.get(lane, []): # 只读房主最近发布的冰道范围。
			if extent.x < start - 50.0:
				return true
	return false

## 返回 [param index] 是否落在实际草坪内，行列均从 0 开始。
func valid_cell(index: Vector2i) -> bool:
	return index.x >= 0 and index.y >= 0 and index.x < plant_cell_manager.row_col.x \
			and index.y < plant_cell_manager.row_col.y


## 返回 [param index] 对应的屏幕矩形。超出草坪时返回空矩形，宽屏相机偏移由画布变换处理。
func screen_rect(index: Vector2i) -> Rect2:
	if not valid_cell(index):
		return Rect2()
	# 使用可视格子的实际布局，不依赖关卡内部列号方向。
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y]
	return cell.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, cell.size)


## [param zombie_type] 能否从 [param lane] 出生，两端共享原生水陆判定。
func can_deploy_lane(zombie_type: int, lane: int) -> bool:
	return zombie_manager.can_spawn_skill_zombie(zombie_type, lane)


## 将 [param point] 屏幕坐标映射到草坪，僵尸方 [param lane_only] 可以点击整行，未命中返回负行列。
func hit_cell(point: Vector2, lane_only: bool) -> Vector2i:
	# 完整匹配实际格子矩形，屋顶斜坡各列并非同一高度。
	for lane: int in range(plant_cell_manager.row_col.x):
		for column: int in range(plant_cell_manager.row_col.y):
			if screen_rect(Vector2i(lane, column)).has_point(point):
				return Vector2i(lane, column)
	if lane_only:
		# 草坪外沿仍可选择对应行，屋顶左右两侧分别取真实边缘格子的高度。
		for lane: int in range(plant_cell_manager.row_col.x):
			var first := screen_rect(Vector2i(lane, 0)) # 屋顶斜坡的左端。
			var last := screen_rect(Vector2i(lane, plant_cell_manager.row_col.y - 1)) # 右端。
			var edge := first if point.x < first.position.x else last # 只用于两侧草坪外部。
			if (point.x < first.position.x or point.x >= last.end.x) and point.y >= edge.position.y and point.y < edge.end.y:
				return Vector2i(lane, 0)
	return Vector2i(-1, -1)


## 离开时主动退订进屋检测并释放本局全局引用，允许原房间再次开始对战。
func _exit_tree() -> void:
	if authoritative:
		EventBus.unsubscribe("zombie_go_home", _on_breach)
	super()
