## 联机前院复用单机草坪、行、角色及碰撞。选卡和菜单由联机层接管，不启动单机刷怪与存档。
extends MainGameManager
class_name LanFrontField

## 仅房主接收真实进屋检测，交给当前玩法判胜。
signal house_breached
## 房主在 [param zombie] 仍保有动画和部件时记录死亡表现。
signal zombie_fell(zombie: Zombie000Base)
## [param plant] 的原生爆炸组件实际触发，铲除和未出土的雷不会误报。
signal detonated(plant: Plant000Base)

## 最后一只敌人倒下的世界位置，极端情况下以草坪中央作为初始值。
var last_fall := Vector2(400, 315)
## 进屋者只用于终局镜头，不改变原僵尸的碰撞和计数归属。
var intruder: Zombie000Base

## 客机最新快照中每格的植物展示节点，供铲子和预览查询，不写入单机格子。
var plant_views: Dictionary[Vector2i, Plant000Base] = {}
## 入树前由战场设置，仅房主创建能参与碰撞和伤害结算的角色。
var authoritative: bool = false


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
	# 战场不产生单机金币、花园植物或关卡进度。
	EventBus.unsubscribe("create_coin", drop_item_manager.dim_coin.create_coin)
	EventBus.unsubscribe("create_garden_plant", drop_item_manager.dim_garden_plant.create_garden_plant)
	bombs.child_entered_tree.connect(_keep_effect)
	for row: ZombieRow in zombie_manager.all_zombie_rows: # 终局只冻结逻辑，已经抛出的部件可继续落地。
		row.child_entered_tree.connect(_keep_effect)
	if not authoritative:
		return
	EventBus.subscribe("zombie_go_home", _on_breach)
	suns.child_entered_tree.connect(_prepare_sun)
	zombie_manager.init_manager()
	for row: ZombieRow in zombie_manager.all_zombie_rows: # 同时捕获技能产生的小鬼。
		row.child_entered_tree.connect(_watch_zombie)
	game_item_manager.init_manager()


## 双方加载完毕后由主机启动一次正常攻击、移动和天降阳光。
func begin() -> void:
	main_game_progress = E_MainGameProgress.MAIN_GAME
	if game_para.is_day_sun:
		day_suns_manager.start_day_sun()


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
		item.allow_auto_collect = false
		item.get_node("Button").disabled = true


## 返回 [param index] 对应的可见植物，越界、空位和待移除的对象都返回空。
func plant_for_preview(index: Vector2i) -> Plant000Base:
	if not valid_cell(index):
		return null
	var cell: PlantCell = plant_cell_manager.all_plant_cells[index.x][index.y] # 房主直接查询本局草坪。
	var plant: Variant = cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm] if authoritative else plant_views.get(index) # 客机读镜像。
	if not is_instance_valid(plant) or plant.is_death or plant.is_queued_for_deletion():
		return null
	return plant


## 主机将 [param plant_type] 种到 [param cell_index] 对应的零基行列，非法或已占用时不扣费。
func plant_at(plant_type: CharacterRegistry.PlantType, cell_index: Vector2i) -> bool:
	if not authoritative or not zombie_manager.is_game_running() or not valid_cell(cell_index):
		return false
	# 阵容已校验，落地时还要重新检查该格的实际种植条件。
	var cell: PlantCell = plant_cell_manager.all_plant_cells[cell_index.x][cell_index.y]
	var condition: ResourcePlantCondition = CharacterRegistry.PlantInfo[plant_type][CharacterRegistry.PlantInfoAttribute.PlantConditionResource] # 本种植物的地形和占用要求。
	if not condition.judge_is_can_plant(cell, plant_type):
		return false
	var plant := cell.create_plant(plant_type, false, true, false, false, false) as Plant000Base # 保留种植粒子，声音由房主确认入口通知操作者。
	if plant == null:
		return false
	var bomb := plant.get_node_or_null("BombComponent") as BombComponentBase # 使用爆炸信号，避免按消失位置猜测。
	if bomb != null:
		bomb.signal_bomb_once.connect(detonated.emit.bind(plant), CONNECT_ONE_SHOT)
	return true


## 主机仅接受 [param lane] 行号；[param zombie_type] 在该行右侧的场景出生点入场，成功返回 true。
func deploy(zombie_type: CharacterRegistry.ZombieType, lane: int) -> bool:
	if not authoritative or not zombie_manager.can_spawn_skill_zombie(zombie_type, lane):
		return false
	# 使用现有非自然刷新入口，保留普通移动、攻击、死亡和存活统计。
	var start_x := zombie_manager.all_zombie_rows[lane].zombie_create_position.global_position.x
	return zombie_manager.create_skill_zombie(zombie_type, lane, start_x) != null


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


## 将 [param point] 屏幕坐标映射到草坪，僵尸方 [param lane_only] 可以点击整行，未命中返回负行列。
func hit_cell(point: Vector2, lane_only: bool) -> Vector2i:
	# 按场景实际行高判断，保留相邻行之间的边界。
	for lane: int in range(plant_cell_manager.row_col.x):
		# 首个格子确定这一行的纵向范围。
		var row_rect := screen_rect(Vector2i(lane, 0))
		if point.y < row_rect.position.y or point.y >= row_rect.end.y:
			continue
		if lane_only:
			return Vector2i(lane, 0)
		# 列顺序使用草坪管理器的数组索引，两端相同。
		for column: int in range(plant_cell_manager.row_col.y):
			if screen_rect(Vector2i(lane, column)).has_point(point):
				return Vector2i(lane, column)
	return Vector2i(-1, -1)


## 离开时主动退订进屋检测并释放本局全局引用，允许原房间再次开始对战。
func _exit_tree() -> void:
	if authoritative:
		EventBus.unsubscribe("zombie_go_home", _on_breach)
	super()
