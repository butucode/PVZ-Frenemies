## 前院的完整实体快照。主机生成局内编号，客机只更新展示实例，缺失实体以最新一帧为准。
extends RefCounted
class_name LanFieldSync

## 每个实体的固定字段顺序。坐标以世界像素为单位，生命值包含护具，状态位按种类解释。
enum Slot {
	ID, ## 本局唯一正整数，不传递引擎对象编号。
	KIND, ## 视觉实例种类。
	TYPE, ## 角色注册表编号，非角色为 0。
	X, ## 世界横坐标。
	Y, ## 世界纵坐标。
	LANE, ## 零基行号，阳光为 -1。
	HP, ## 当前总耐久。
	MAX_HP, ## 满耐久。
	ARMOR, ## 头盔等一类护具耐久。
	ACTION, ## 僵尸啃食或小推车已启动。
	SHIELD, ## 报纸、铁栅门等二类护具耐久。
	SIZE, ## 每条记录占用的整数个数。
}

## 各种类只允许使用本地预先确定的视觉资源。
enum Kind { Plant, Zombie, Pea, Sunlight, Mower }

## 基础豌豆的视觉纹理，客机无需创建能触发碰撞的子弹。
const PEA_TEXTURE := preload("res://assets/image/projectile/ProjectilePea.png")
## 小推车在客机只显示车身和动画。
const MOWER_SCENE := preload("res://scenes/item/game_scenes_item/lawn_mover/lawn_mower.tscn")
## 主机场景对象上的局内标识，随本局实例销毁。
const ID_KEY: StringName = &"lan_entity_id"

## 当前对局的场地与镜头，生命周期由控制器管理。
var _field: LanFrontField
## 单调递增的局内编号，删除后不复用。
var _next_id: int = 1
## 主机当前可收取的阳光，旧快照中的已失效对象不能重复结算。
var _suns: Dictionary[int, Sun] = {}
## 客机编号到视觉节点的映射，主机不创建这份镜像。
var _views: Dictionary[int, Node2D] = {}
## 客机上一帧位置更新后的目标点，平滑显示连续移动的对象。
var _targets: Dictionary[int, Vector2] = {}


## [param field] 为本机当前场地，双方使用相同的世界坐标系。
func _init(field: LanFrontField) -> void:
	_field = field


## 返回 [param entity] 在本局中的稳定编号，只在首次采集时分配。
func _id(entity: Node2D) -> int:
	if not entity.has_meta(ID_KEY):
		entity.set_meta(ID_KEY, _next_id)
		_next_id += 1
	return entity.get_meta(ID_KEY)


## 按收到的 [param id] 查找仍有效的主机阳光；过期、已收取或未知时返回 null。
func find_sun(id: int) -> Sun:
	if not _suns.has(id) or not is_instance_valid(_suns[id]):
		return null
	return _suns[id]


## 主机采集当前存活角色、飞行中的豌豆、可收取阳光及小推车，不包含纯死亡特效。
func capture() -> PackedInt32Array:
	# 单帧只传整数记录，不序列化节点、资源和场景路径。
	var data := PackedInt32Array()
	# 植物格子按行枚举，基础卡组只占用普通植物层。
	for row: Array in _field.plant_cell_manager.all_plant_cells:
		# 已被吃掉的植物引用可能尚未从格子中清除。
		for cell: PlantCell in row:
			if not is_instance_valid(cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]):
				continue
			# 普通层有效植株。
			var plant: Plant000Base = cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]
			if is_instance_valid(plant) and not plant.is_death and not plant.is_queued_for_deletion():
				_append(data, plant, Kind.Plant, plant.plant_type, plant.lane,
						plant.hp_component.curr_hp, plant.hp_component.max_hp)
	# 僵尸只从战斗管理器的存活列表采集，伤害和死亡以该列表为准。
	for zombie: Zombie000Base in _field.zombie_manager.all_zombies_1d:
		if not is_instance_valid(zombie) or zombie.is_death or zombie.is_queued_for_deletion():
			continue
		# 受击顺序由单机组件处理，网络分别记录两类护具。
		var hp := zombie.hp_component as HpComponentZombie
		_append(data, zombie, Kind.Zombie, zombie.zombie_type, zombie.lane, hp.get_all_hp(),
				hp.max_hp + hp.max_hp_armor1 + hp.max_hp_armor2, hp.curr_hp_armor1, int(zombie.is_attack), hp.curr_hp_armor2)
	# 击中后隐藏的豌豆只剩溅射特效，不再当作飞行物发送。
	for bullet: Node in _field.bullets.get_children():
		if bullet is Bullet000Base and bullet.body.is_visible_in_tree() and not bullet.is_queued_for_deletion():
			_append(data, bullet, Kind.Pea, 0, -1)
	_suns.clear()
	# 天降与植物生产的阳光共用同一套拾取编号。
	for item: Node in _field.suns.get_children():
		if item is Sun and not item.collected and not item.is_queued_for_deletion():
			_suns[_id(item)] = item
			_append(data, item, Kind.Sunlight, 0, -1)
	# 已出界的小推车可能仍在管理器数组中保留失效引用。
	for mower: Variant in _field.game_item_manager.gim_lawn_mover.all_lawn_movers:
		if is_instance_valid(mower) and not mower.is_queued_for_deletion() and not mower.is_destroyed:
			_append(data, mower, Kind.Mower, 0, mower.lane, 0, 0, 0, int(mower.is_moving))
	return data


## 将 [param entity] 的 [param kind]、[param type_id]、[param lane] 和位置写入 [param data]。
## 非角色可省略 [param hp]、[param max_hp]、[param armor]、[param action] 和 [param shield]。
func _append(data: PackedInt32Array, entity: Node2D, kind: Kind, type_id: int, lane: int,
		hp: int = 0, max_hp: int = 0, armor: int = 0, action: int = 0, shield: int = 0) -> void:
	data.append_array(PackedInt32Array([_id(entity), kind, type_id, roundi(entity.global_position.x),
			roundi(entity.global_position.y), lane, hp, max_hp, armor, action, shield]))


## 从 [param data] 读取起始位置为 [param offset] 的实体世界坐标。
static func point(data: PackedInt32Array, offset: int) -> Vector2:
	return Vector2(data[offset + Slot.X], data[offset + Slot.Y])


## 客机根据完整快照 [param data] 增删和校正展示对象；[param final_frame] 为真时立即对齐终局位置。
func display(data: PackedInt32Array, final_frame: bool) -> void:
	if data.size() % Slot.SIZE != 0:
		return
	# 只保留最新快照包含的目标，下一帧可自行纠正丢包造成的缺失。
	_targets.clear()
	# 固定步长依次取出每个实体的记录。
	for offset: int in range(0, data.size(), Slot.SIZE):
		# 局内编号使同类同时出现的多只僵尸仍能分别更新。
		var id := data[offset + Slot.ID]
		var target := point(data, offset) # 当前主机位置。
		if not _views.has(id) or not is_instance_valid(_views[id]):
			# 只为首次看到的实体实例化本地视觉节点。
			var view := _create_view(data[offset + Slot.KIND], data[offset + Slot.TYPE], data[offset + Slot.LANE])
			if view == null:
				continue
			_views[id] = view
			view.global_position = target
		_targets[id] = target
		_update_view(_views[id], data, offset)
		if final_frame:
			_views[id].global_position = target
	# 遍历键副本，安全移除本帧消失的对象。
	for id: int in _views.keys():
		if not _targets.has(id):
			if is_instance_valid(_views[id]):
				_views[id].queue_free()
			_views.erase(id)


## 客机在相邻快照之间按 [param delta] 游戏秒平滑移动，不预测攻击、扣血或死亡。
func interpolate(delta: float) -> void:
	# 仅移动仍有目标的视觉实例，不执行角色逻辑。
	for id: int in _targets:
		if is_instance_valid(_views[id]):
			_views[id].global_position = _views[id].global_position.lerp(_targets[id], minf(1.0, delta * 30.0))


## 按 [param kind] 和 [param type_id] 创建 [param lane] 对应的无战斗能力表现，未知类型返回 null。
func _create_view(kind: int, type_id: int, lane: int) -> Node2D:
	# 只从阶段支持的本地角色白名单和固定资源中实例化。
	var view: Node2D
	match kind:
		Kind.Plant:
			if not LanDefenseRules.PLANTS.has(type_id):
				return null
			view = CharacterRegistry.PlantInfo[type_id][CharacterRegistry.PlantInfoAttribute.PlantScenes].instantiate()
		Kind.Zombie:
			if not LanDefenseRules.ZOMBIES.has(type_id):
				return null
			view = CharacterRegistry.ZombieInfo[type_id][CharacterRegistry.ZombieInfoAttribute.ZombieScenes].instantiate()
		Kind.Sunlight:
			view = SceneRegistry.SUN.instantiate()
		Kind.Mower:
			view = MOWER_SCENE.instantiate()
		Kind.Pea:
			# 只绘制弹丸，命中由主机的真实碰撞体决定。
			var sprite := Sprite2D.new()
			sprite.texture = PEA_TEXTURE
			view = sprite
		_:
			return null
	if view is Character000Base:
		view.character_init_type = Character000Base.E_CharacterInitType.IsShow
		view.lane = lane
	# 展示角色沿用动画，禁止检测区触发实际伤害、进屋或小推车。
	for area: Area2D in view.find_children("*", "Area2D", true, false):
		area.monitoring = false
		area.monitorable = false
	_field.add_child(view)
	view.z_index = lane * 50 + 10 if kind == Kind.Plant else lane * 50 + 30
	if view is Zombie000Base:
		view.is_idle = false
	elif view is Sun:
		view.get_node("Button").disabled = true
		view.z_index = 4002
	elif view is LawnMover:
		view.set_process(false)
		view.z_index += 10
	elif kind == Kind.Pea:
		view.z_index = 4000
	return view


## 根据 [param data] 中 [param offset] 处的生命值与动作标记校正 [param view]，不调用伤害接口。
func _update_view(view: Node2D, data: PackedInt32Array, offset: int) -> void:
	# 同一标记在不同行为对象上分别表示啃食或小推车移动。
	var active := data[offset + Slot.ACTION] != 0
	if view is Zombie000Base:
		view.is_attack = active
		# 维护头盔和身体受损外观，伤害只由主机快照决定。
		var armor := data[offset + Slot.ARMOR]
		var shield := data[offset + Slot.SHIELD] # 二类护具与头盔分开更新。
		var health := data[offset + Slot.HP] - armor - shield # 扣除两种防具后的本体血量。
		view.hp_stage_change_component.judge_body_change(health)
		view.hp_stage_change_component.judge_body_change_armor(armor, health)
		view.hp_stage_change_component.judge_body_change_armor(shield, health, true, false)
		if view is Zombie006Paper and shield == 0:
			view.is_gasp = true
	elif view is Plant004WallNut:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant024TallNut:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is LawnMover and active and not view.is_moving:
		view.is_moving = true
		view.animation_player.play("LawnMower_normal")
