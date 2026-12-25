## 多地图完整实体快照。主机生成局内编号，客机只更新展示实例，缺失实体以最新一帧为准。
extends RefCounted
class_name LanFieldSync

## 每个实体的固定字段顺序。坐标以 1/100 世界像素为单位，生命值包含护具，状态位按种类解释。
enum Slot {
	ID, ## 本局唯一正整数，不传递引擎对象编号。
	KIND, ## 视觉实例种类。
	TYPE, ## 角色或弹丸注册表编号；阳光和金币为真实面值。
	X, ## 世界横坐标。
	Y, ## 世界纵坐标。
	LANE, ## 零基行号，阳光为 -1。
	HP, ## 当前总耐久；阳光为视觉基准面值。
	MAX_HP, ## 满耐久。
	ARMOR, ## 僵尸的一类护具耐久；植物此处为原版草坪数组实际零基列号。
	ACTION, ## 角色动作位或小推车启动标记。
	SHIELD, ## 报纸、铁栅门等二类护具耐久。
	RATE, ## 僵尸实际动画倍率的千分值，或直线弹丸的水平速度（百分之一像素每秒）。
	STRIDE, ## 行走动画当前毫秒数，负数表示不做步态校正。
	SHADOW_Y, ## 影子相对角色的纵向偏移，单位同坐标。
	SIZE, ## 每条记录占用的整数个数。
}

## 各种类只允许使用本地预先确定的视觉资源。
enum Kind { Plant, Zombie, Pea, Sunlight, Mower, PlacedLadder, Impact, IceRoad, ZombieVisual, PlantVisual, ProjectileVisual, CellState = 100, Coin = 101, FogState = 102, Splash = 103, MagnetIron = 104 }

## 同一角色同时出现的动作标记；特殊动作按角色类型解释。
enum Motion {
	Attack = 1, ## 近战啃食、射击、咬合或地刺攻击。
	Skill = 2, ## 跳跃、投掷、搭梯、咀嚼或土豆雷就绪。
	Changed = 4, ## 梯子失去、小鬼离身、倭瓜朝右或报纸掉落。
	Slow = 8, ## 当前处于寒冰减速状态。
	WalkAlt = 16, ## 普通僵尸家族的第二套随机步态。
	HiddenShadow = 32, ## 腾空等演出中临时隐藏影子。
	Bitten = 64, ## 植物被咬的单次闪白，区别于持续掉血。
	MagnetTaken = 512, ## 僵尸原生铁器已经被磁力菇取走，不能按普通破甲重播掉落。
}

## 植物独占的动作标志；与僵尸动作记录互不解释。
enum PlantMotion {
	Sleeping = 128, ## 白天尚未唤醒。
	Imitated = 256, ## 模仿完毕后的灰色材质。
	CobReady = 512, ## 玉米炮可瞄准。
	Fume0 = 1024, ## 原版孢子粒子组，后续组依次左移一位。
}

## 小数位保留到百分之一像素，慢速行走时避免整像素阶梯。
const PRECISION := 100.0
## 三类经典豌豆沿用连续横向外推；曲线、斜射以及炮弹则在房主位置之间插值。
const PEAS := [BulletRegistry.BulletType.Bullet001Pea, BulletRegistry.BulletType.Bullet002PeaSnow, BulletRegistry.BulletType.Bullet006PeaFire]
## 命中特效会从子弹脱离，房主在脱离前标记来源，避免把弹丸飞出屏幕当作命中。
const EFFECT_KEY := &"lan_impact_type"
## 单机保龄球植物直接持有的资源不在普通弹丸表内；联机只额外开放这三个固定场景。
const BOWLING_SCENES := {
	BulletRegistry.BulletType.Bullet1001Bowling: preload("res://scenes/bullet/bullet_1001_bowling.tscn"),
	BulletRegistry.BulletType.Bullet1002BowlingBomb: preload("res://scenes/bullet/bullet_1002_bowling_bomb.tscn"),
	BulletRegistry.BulletType.Bullet1003BowlingBig: preload("res://scenes/bullet/bullet_1003_bowling_big.tscn"),
}
## 已搭好的梯子，客机只画静态纹理，不启用爬梯碰撞。
const LADDER_TEXTURE := preload("res://assets/reanim/Zombie_ladder_5.png")
## 小推车在客机只显示车身和动画。
const MOWER_SCENES := GIM_LawnMover.LawnMoverSecneMap
## 泳池清洁车特有的水中及吸入状态位。
const MOWER_WATER := 2
const MOWER_SUCKING := 4
## 主机场景对象上的局内标识，随本局实例销毁。
const ID_KEY: StringName = &"lan_entity_id"
## 僵尸专属附属状态位，不与植物动作位共用含义。
const ZV_ROOT_REVERSE := 1
## 身体朝向（舞王可独立于行进方向转身）。
const ZV_BODY_REVERSE := 2
## 魅惑状态，客机染色但不更改受击阵营。
const ZV_HYPNO := 4
## 地下升起的遮罩状态。
const ZV_RISE := 8
## 黄油定身的头部附着物。
const ZV_BUTTER := 16
## 矿工被吸走铁镐后的问号；蹦极靶点；车辆烟雾。
const ZV_EXTRA := 32
## 蹦极绳子已换至抓取身体，雪橇车体已切换层级。
const ZV_CHANGED := 64
## 黄油/寒冰冻结独立于普通减速时钟。
const ZV_FROZEN := 128
## 入水转换时泳圈及肢体的原版精灵状态，独立于稍后的游泳标记。
const ZV_SWIM_BODY := 256
## 特殊僵尸不使用通用动画树，编码允许的原单机动画（编号 0 表示无）。
const ZOMBIE_CLIPS := [&"", &"moonwalk", &"point", &"walk", &"armraise", &"eat", &"pose_be_call", &"death", &"Zombie_bobsled_idle", &"Zombie_bobsled_push", &"Zombie_bobsled_jump"]
## 冰道的客机纹理，与原单机场景完全相同。
const ICE_TEXTURE := preload("res://assets/image/main_game_item/ice.png")

## 当前对局的场地与镜头，生命周期由控制器管理。
var _field: LanFrontField
## 同步节拍按真实时间计算，而插值使用游戏秒；上限需随房主选择的倍速换算。
var _match_speed: int = 1
## 单调递增的局内编号，删除后不复用。
var _next_id: int = 1
## 仅房主收集的一次性表现事件，每个可靠批次只发送一次。
var _events: Array = []
## 最近采集的磁吸物编号，出现或消失时需要可靠快照。
var _magnet_ids: PackedInt32Array = []
## 权威磁吸物增删的单次可靠发布标志。
var _magnet_changed := false
## 只有完成全部实体采集才可发布快照；运行时异常返回的默认空数组与真实空场不同。
var _capture_complete := false
## 主机当前可收取的阳光，旧快照中的已失效对象不能重复结算。
var _suns: Dictionary[int, Sun] = {}
## 房主局内金币编号；已启动手动或吸金磁收集的金币不再次结算。
var _coins: Dictionary[int, Coin] = {}
## 客机编号到视觉节点的映射，主机不创建这份镜像。
var _views: Dictionary[int, Node2D] = {}
## 客机上一帧位置更新后的目标点，平滑显示连续移动的对象。
var _targets: Dictionary[int, Vector2] = {}
## 每次快照到达时的本地起点。线性插值避免追赶目标时周期性减速。
var _origins: Dictionary[int, Vector2] = {}
## 上一份应用的房主战斗时间，单位为游戏秒。
var _stamp := -1.0
## 这一段快照间隔和已经渲染的游戏秒数。
var _interval := 0.0
## 上一份快照到达后的渲染时长，收到新帧后归零。
var _age := 0.0
## 弹丸首帧起按主机真实速度运动，短时间无新包时仍能平滑飞行。
var _velocity: Dictionary[int, Vector2] = {}
## 按原动画库缓存去掉方法调用轨道的展示副本，释放本局时一起清除。
var _visual_libraries: Dictionary[AnimationLibrary, AnimationLibrary] = {}


## 此局是否显示植物血条，独立于个人设置。
var _show_plants := false
## 此局是否显示僵尸本体和护具血条，包括技能召唤的僵尸。
var _show_zombies := false


## [param field] 为本机场地，[param options] 决定血条显示，[param speed] 将真实网络采样窗口换算为游戏秒。
func _init(field: LanFrontField, options := PackedStringArray(), speed: int = 1) -> void:
	_field = field
	_match_speed = speed
	_show_plants = options.has("plant_hp")
	_show_zombies = options.has("zombie_hp")
	if field.authoritative:
		field.bullets.child_entered_tree.connect(_mark_effect)
		field.zombie_fell.connect(_record_death)
		field.detonated.connect(_record_bomb)


## 记录 [param bullet] 所携特效的来源编号。只有命中后独立挂到场地的特效会进入快照。
func _mark_effect(bullet: Node) -> void:
	if bullet is Bullet1002BowlingBomb:
		# 红色保龄球真实命中后会把 BombEffect 挂到独立爆炸层，与植物樱桃炸弹使用同一个特效脚本。
		bullet.get_node("BombComponent/BombEffect").set_meta(EFFECT_KEY, bullet.bullet_type)
	if bullet is Bullet000NormBase and _projectile_scene(bullet.bullet_type) != null:
		var effect := bullet.get_node("BulletEffect") as BulletEffect000Base # 只标记原场景确实启用的命中表现。
		if effect.is_bullet_effect:
			effect.set_meta(EFFECT_KEY, bullet.bullet_type)


## 返回 [param entity] 在本局中的稳定编号，只在首次采集时分配。
func _id(entity: Node2D) -> int:
	if not entity.has_meta(ID_KEY):
		entity.set_meta(ID_KEY, _next_id)
		_next_id += 1
		if entity is Character000Base and not entity.is_death:
			# 首次纳入快照就用房间配置覆盖单机偏好，后续掉血仍由原生组件刷新。
			entity.hp_component.visible = _show_plants if entity is Plant000Base else _show_zombies
	return entity.get_meta(ID_KEY)


## 按收到的 [param id] 查找仍有效的主机阳光；过期、已收取或未知时返回 null。
func find_sun(id: int) -> Sun:
	if not _suns.has(id) or not is_instance_valid(_suns[id]):
		return null
	return _suns[id]


## 根据 [param id] 取得尚未收取的房主金币，已失效或吸取中的编号返回 null。
func find_coin(id: int) -> Coin:
	var coin: Variant = _coins.get(id) # 先检查对象有效性再读属性。
	if not is_instance_valid(coin) or coin.is_get or coin.is_queued_for_deletion():
		return null
	return coin


## 取得自上次发布后实际发生的爆炸和死亡，交由可靠帧一次性送达。
func take_effects() -> Array:
	var batch := _events # 将已提交批次和下一帧收集区分开。
	_events = []
	return batch


## 取走本帧磁吸物增删标记，使初次吸取及消化移除沿可靠通道同步。
func take_magnet_change() -> bool:
	var changed := _magnet_changed # 每次采集只可靠发布一次变化。
	_magnet_changed = false
	return changed


## 记录 [param plant] 的真实爆点；辣椒效果按种植行复用整行火焰。
func _record_bomb(plant: Plant000Base) -> void:
	var point := plant.global_position # 辣椒只有行号，其他炸弹保留各自的粒子偏移。
	var component := plant.get_node_or_null("BombComponent") as BombComponentNorm # 触发时特效已从植物脱离。
	if component != null and is_instance_valid(component.bomb_effect):
		point = component.bomb_effect.global_position
	_events.append([Kind.Plant, _id(plant), plant.plant_type, plant.lane, point])


## 在 [param zombie] 被移出存活列表时保留动作和姿势，死亡与消失不再等同。
func _record_death(zombie: Zombie000Base) -> void:
	zombie.hp_component.hide()
	var style := zombie.defeat # 爆炸、碾压与普通倒地使用各自的原版表现。
	if style == Zombie000Base.Defeat.Fall and not zombie.is_can_death_language:
		style = Zombie000Base.Defeat.Vanish
	if style == Zombie000Base.Defeat.Vanish:
		if zombie is Zombie016Jackbox and zombie.get_meta(&"lan_jack_exploded", false):
			_events.append([Kind.Zombie, _id(zombie), zombie.zombie_type, zombie.lane, zombie.global_position, style, 1])
		return
	var variant: int = zombie.death_status if zombie is Zombie001Norm else 0 # 普僵家族在出生时随机的倒地姿势。
	var stolen := is_instance_valid(zombie.iron_node) and zombie.iron_node.is_be_magnet # 磁吸与死亡同帧也不能重播破甲。
	_events.append([Kind.Zombie, _id(zombie), zombie.zombie_type, zombie.lane, zombie.global_position, style, variant, stolen])
	# 最后一只死亡后草坪会冻结，已失去战斗能力的倒地动画仍需继续。
	if style == Zombie000Base.Defeat.Fall or style == Zombie000Base.Defeat.Mower:
		zombie.process_mode = Node.PROCESS_MODE_PAUSABLE


## 按顺序播放 [param events] 中的独立演出。只消费局内编号和本地场景，不触发任何攻击或掉落结算。
func replay(events: Array) -> void:
	for event: Array in events: # 可靠通道按发生顺序送达，不依赖前一普通快照是否完整。
		var id: int = event[1] # 同一角色从战场镜像转交给临时演出。
		var view: Node2D = _views.get(id) # 短命实体可能从未出现在普通快照里。
		_views.erase(id)
		_targets.erase(id)
		if event[0] == Kind.Plant:
			_play_bomb(event[2], event[3], event[4], view)
		else:
			if not is_instance_valid(view):
				view = _create_view(Kind.Zombie, event[2], event[3])
			if view is Zombie000Base:
				_sync_zombie_lane(view, event[3])
				view.global_position = event[4]
				if event.size() > 7 and event[7]:
					_apply_magnet_taken(view)
				_play_death(view, event[5], event[6])


## 为 [param type_id] 在 [param lane] 和 [param point] 复用单机表现。优先取出 [param view] 内的原始特效节点。
func _play_bomb(type_id: int, lane: int, point: Vector2, view: Node2D) -> void:
	if type_id == CharacterRegistry.PlantType.P021Jalapeno:
		_field.plant_cell_manager.jalapeno_bomb_effect(lane)
	elif type_id in [CharacterRegistry.PlantType.P003CherryBomb, CharacterRegistry.PlantType.P005PotatoMine, CharacterRegistry.PlantType.P015IceShroom, CharacterRegistry.PlantType.P016DoomShroom]:
		if not is_instance_valid(view):
			view = _create_view(Kind.Plant, type_id, lane)
		var effect := view.get_node("BombComponent/BombEffect") as BombEffectBase # 单独脱离施放者，不调用爆炸伤害组件。
		effect.global_position = point
		effect.activate_bomb_effect()
	if is_instance_valid(view):
		view.queue_free()


## 播放 [param zombie] 的 [param style] 死亡演出；[param variant] 仅对普通僵尸家族生效。
func _play_death(zombie: Zombie000Base, style: Zombie000Base.Defeat, variant: int) -> void:
	zombie.hp_component.hide()
	zombie.process_mode = Node.PROCESS_MODE_PAUSABLE
	zombie.is_attack = false
	zombie.is_death = true
	match style:
		Zombie000Base.Defeat.Vanish:
			if zombie is Zombie016Jackbox and variant == 1:
				var effect: BombEffectBase = zombie.bomb_component_jackbox.bomb_effect # 只播放小丑真实引爆留下的表现，不调用爆炸伤害组件。
				effect.activate_bomb_effect()
			zombie.queue_free()
		Zombie000Base.Defeat.Burn:
			zombie.charred_component.play_charred_anim()
			zombie.charred_component.process_mode = Node.PROCESS_MODE_PAUSABLE
			zombie.charred_component.z_index = zombie.z_index
			zombie.queue_free()
		Zombie000Base.Defeat.Mower:
			zombie.anim_component.stop_anim()
			var burst := zombie.get_node_or_null("Body/ZombieDeathBomb") as ZombieDeathBomb # 部分兵种用粒子替代肢体。
			if burst != null:
				burst.activate_it()
				burst.process_mode = Node.PROCESS_MODE_PAUSABLE
			else:
				await zombie.be_mowered_run_anim_norm(_mower_in_lane(zombie.lane))
			zombie.queue_free()
		_:
			if zombie is Zombie013Zamboni or zombie is Zombie023Catapult:
				zombie.death_bomb.activate_it() # 车型摧毁爆炸仅作视觉，不修改客机地形。
				zombie.queue_free()
				return
			if zombie is Zombie014Bobsled:
				for member: BodyCharacter in zombie.all_zombie_bobsled_single_body: # 四个独立队员由房主另发实体记录。
					member.hide()
				zombie._fade_and_remove()
				return
			if zombie is Zombie001Norm:
				zombie.death_status = variant
				zombie.anim_death_start()
			var stages := zombie.hp_stage_change_component # 补上致命一击跨过的掉手、掉头和破甲阶段。
			var magnet_kind := int(zombie.get_meta(&"lan_magnet_kind", Zombie000Base.IronType.Null)) # 原已吸走的防具不能在死亡时再次落地。
			stages.judge_body_change_armor(0, 0, true, true, magnet_kind != Zombie000Base.IronType.IronArmor1)
			stages.judge_body_change_armor(0, 0, true, false, magnet_kind != Zombie000Base.IronType.IronArmor2)
			stages.judge_body_change(0)
			# 展示库移除了方法轨道，需要在倒地片段结束后自行释放，特殊动画另有最长等待时间。
			var tree := zombie.get_node_or_null("AnimationTree") as AnimationTree # 舞王与雪橇没有统一动画树。
			if zombie is Zombie009Jackson:
				zombie.animation_player.play(&"death")
			if tree == null:
				zombie.create_tween().tween_interval(3.0).finished.connect(zombie.queue_free)
				return
			tree.animation_finished.connect(func(clip: StringName) -> void:
				if String(clip).to_lower().contains("death"):
					zombie._fade_and_remove()
			)
			zombie.create_tween().tween_interval(5.0).finished.connect(zombie.queue_free)


## 返回 [param lane] 行正在碾压的展示小推车，已出界时返回空并按僵尸脚下位置掉落。
func _mower_in_lane(lane: int) -> LawnMover:
	for view: Node2D in _views.values(): # 小推车有独立编号，不假设它与僵尸相邻。
		if view is LawnMover and view.lane == lane:
			return view
	return null


## 返回本次采集是否实际执行至末尾；合法空场也返回真，异常的默认空数据返回假。
func capture_completed() -> bool:
	return _capture_complete


## 主机采集当前存活角色、飞行中的豌豆、可收取阳光及小推车，不包含纯死亡特效。
func capture() -> PackedInt32Array:
	_capture_complete = false # 防止任何中途脚本错误返回的默认空数组被当作整局清场。
	# 单帧只传整数记录，不序列化节点、资源和场景路径。
	var data := PackedInt32Array()
	var magnet_ids := PackedInt32Array() # 真实在途或仍被磁力菇持有的铁器。
	# 全部植物层位、原生地形修改和独立梯子；玉米炮前后轮只发送本体一次。
	for row: Array in _field.plant_cell_manager.all_plant_cells:
		for cell: PlantCell in row:
			if is_instance_valid(cell.ladder) and not cell.ladder.is_queued_for_deletion():
				_append(data, cell.ladder, Kind.PlacedLadder, 0, cell.ladder.lane)
			if cell.curr_condition != cell.ori_condition or not cell.can_common_plant or is_instance_valid(cell.tombstone):
				var crater_stage := 0 # 0 无坑洞、1 完整图、2 消退图。
				if is_instance_valid(cell.crater):
					crater_stage = 1 if cell.crater.curr_crater_0.visible else 2
				var cell_id := -1 - cell.row_col.x * _field.plant_cell_manager.row_col.y - cell.row_col.y # 负数格子记录不是实体编号。
				var tomb := cell.tombstone as TombStone # 同步原生墓碑外观和吞噬裁切，客机不自行抽取。
				var has_tomb := is_instance_valid(tomb) and not tomb.is_queued_for_deletion() # 被吞噬后的墓碑不再同步。
				data.append_array(PackedInt32Array([cell_id, Kind.CellState, tomb.tombstone.frame + 1 if has_tomb else 0,
					roundi(tomb.tombstone_mask.position.y * PRECISION) if has_tomb else 0,
					roundi(tomb.tombstone.position.y * PRECISION) if has_tomb else 0,
					cell.row_col.x, cell.curr_condition, 0, cell.row_col.y, int(cell.can_common_plant), crater_stage,
					roundi(tomb.mound.position.y * PRECISION) if has_tomb else 0, 0, 0]))
			for layer: int in cell.plant_in_cell:
				var plant: Variant = cell.plant_in_cell[layer] # 已吃掉的植物可能还保留失效引用。
				if not is_instance_valid(plant) or plant.is_death or plant.is_queued_for_deletion() or plant.plant_cell != cell:
					continue
				var imitation_target: int = plant.imitater_plant_type if plant is Plant999Imitater else 0 # 模仿者暂占目标植物层。
				_append(data, plant, Kind.Plant, plant.plant_type, plant.lane,
						plant.hp_component.curr_hp, plant.hp_component.max_hp, cell.row_col.y, _plant_motion(plant) | _bite_flash(plant), imitation_target)
				if plant is Plant032MagnetShroom:
					var iron: Variant = plant.magnet_component.curr_iron # 先使用 Variant 接受可能刚被释放的句柄，不能在判空前强制赋给 Node2D。
					if is_instance_valid(iron) and iron is Node2D and not iron.is_queued_for_deletion() and iron.has_meta(&"magnet_source_type"):
						magnet_ids.append(_append_magnet_iron(data, iron, plant.lane))
	magnet_ids.sort()
	_magnet_changed = _magnet_changed or magnet_ids != _magnet_ids
	_magnet_ids = magnet_ids
	# 僵尸只从战斗管理器的存活列表采集，伤害和死亡以该列表为准。
	for zombie: Zombie000Base in _field.zombie_manager.all_zombies_1d:
		if not is_instance_valid(zombie) or zombie.is_death or zombie.is_queued_for_deletion():
			continue
		# 受击顺序由单机组件处理，网络分别记录两类护具。
		var hp := zombie.hp_component as HpComponentZombie
		_append(data, zombie, Kind.Zombie, zombie.zombie_type, zombie.lane, hp.get_all_hp(),
				hp.max_hp + hp.max_hp_armor1 + hp.max_hp_armor2, hp.curr_hp_armor1, _zombie_motion(zombie), hp.curr_hp_armor2)
		_append_zombie_visual(data, zombie)
	# 冰道独立于冰车继续存在至自然消失或火焰清除。
	# 水花本身是原版短时实体；按实际对象位置镜像，入水音效另走房主白名单。
	for lane: int in range(_field.zombie_manager.all_zombie_rows.size()):
		for splash: Node in _field.zombie_manager.all_zombie_rows[lane].get_children():
			if splash is Splash and not splash.is_queued_for_deletion():
				_append(data, splash, Kind.Splash, 0, lane)
	for splash: Node in _field.game_item_manager.gim_lawn_mover.lawn_movers.get_children():
		if splash is Splash and not splash.is_queued_for_deletion():
			_append(data, splash, Kind.Splash, 0, -1)
	for lane: int in range(_field.zombie_manager.all_ice_roads.size()): # 实际道路登记按行组织。
		for road: IceRoad in _field.zombie_manager.all_ice_roads[lane]: # 道路的右侧锚点固定，宽度实时扩展。
			if is_instance_valid(road) and not road.is_queued_for_deletion():
				var left := road.texture_rect.global_position.x - road.texture_rect.size.x # 即便车刚生成也有真实左界。
				_append(data, road, Kind.IceRoad, 0, lane, roundi(road.texture_rect.size.x * PRECISION), roundi(left * PRECISION))
	# 飞行物和从弹丸脱离的真实命中粒子分别编号；不从扣血或消失推断命中。
	for bullet: Node in _field.bullets.get_children():
		if bullet is Bullet000Base and bullet.body.is_visible_in_tree() and not bullet.is_queued_for_deletion():
			if _projectile_scene(bullet.bullet_type) != null:
				_append_projectile(data, bullet)
		elif bullet is BulletEffect000Base and bullet.has_meta(EFFECT_KEY) and not bullet.is_queued_for_deletion():
			_append(data, bullet, Kind.Impact, bullet.get_meta(EFFECT_KEY), -1, bullet.z_index)
	# 玉米炮和红色保龄球击中后的爆心挂到炸弹特效层，而非普通子弹层。
	for explosion: Node in _field.bombs.get_children(): # 只有真实起爆后的脱离特效进入快照；植物的爆炸沿既有可靠事件处理。
		if explosion is BombEffectCobCannon and explosion.visible and not explosion.is_queued_for_deletion():
			_append(data, explosion, Kind.Impact, BulletRegistry.BulletType.Bullet016CobCannon, -1, _field.bombs.z_index + explosion.z_index)
		elif explosion is BombEffectCherryBomb and explosion.get_meta(EFFECT_KEY, 0) == BulletRegistry.BulletType.Bullet1002BowlingBomb and explosion.visible and not explosion.is_queued_for_deletion():
			_append(data, explosion, Kind.Impact, BulletRegistry.BulletType.Bullet1002BowlingBomb, -1,
					_field.bombs.z_index + explosion.z_index, int(explosion.has_node("ExplosiveFont")))
	_suns.clear()
	# 天降与植物生产的阳光共用同一套拾取编号。
	for item: Node in _field.suns.get_children():
		if item is Sun and not item.collected and not item.is_queued_for_deletion():
			_suns[_id(item)] = item
			_append(data, item, Kind.Sunlight, item.sun_value, -1, item.get_visual_sun_value())
	# 金币使用独立局内编号，原版抛物线与被吸取的位置照常同步。
	_coins.clear()
	for coin: Node in _field.drop_item_manager.dim_coin.all_drop_coin_parent.get_children():
		if coin is Coin and not coin.is_queued_for_deletion():
			_coins[_id(coin)] = coin
			_append(data, coin, Kind.Coin, coin.coin_value, -1, 0, 0, 0, int(coin.is_anim), int(coin.is_get))
	# 已出界的小推车可能仍在管理器数组中保留失效引用。
	for mower: Variant in _field.game_item_manager.gim_lawn_mover.all_lawn_movers:
		if is_instance_valid(mower) and not mower.is_queued_for_deletion() and not mower.is_destroyed:
			var flags := int(mower.is_moving) # 原版的三种清洁车各自播放实际动作。
			if mower is PoolCleaner:
				flags |= MOWER_WATER * int(mower.is_water) | MOWER_SUCKING * int(mower.is_zombie)
			var type_id: int = _field.game_item_manager.gim_lawn_mover.all_lawn_movers_type[mower.lane] # 按原版地图行类型选择。
			_append(data, mower, Kind.Mower, type_id, mower.lane, 0, 0, 0, flags)
	if is_instance_valid(_field.background_manager.fog):
		var fog := _field.background_manager.fog # 三叶草吹散和回归位置只由主机计算。
		data.append_array(PackedInt32Array([-100000, Kind.FogState, 0, roundi(fog.global_position.x * PRECISION), 0, -1, 0, 0, 0, 0, 0, 0, 0, 0]))
	_capture_complete = true # 所有角色、格子、铁器及地形完成后才承认本帧有效。
	return data


## [param plant] 的单机受击动画与啃咬声音同时触发，持续扣血本身不应反复闪白。
static func _bite_flash(plant: Plant000Base) -> int:
	var effect := plant.body.hit_tween # 未受击时没有补间。
	return Motion.Bitten if effect != null and effect.is_running() else 0


## 提取 [param plant] 的可见动作。只查询动画与组件，不再次触发技能。
func _plant_motion(plant: Plant000Base) -> int:
	var flags := int(plant.is_sleeping) * PlantMotion.Sleeping | int(plant.is_imitater_material) * PlantMotion.Imitated # 独立于攻击动作。
	if plant is Plant005PotatoMine:
		flags |= Motion.Skill if plant.is_prepare_end else 0
	elif plant is Plant007Chomper:
		flags |= int(plant.is_bite) * Motion.Attack | int(plant.is_chewing) * Motion.Skill
	elif plant is Plant018Squash:
		flags |= int(plant.is_attack) * Motion.Attack | int(plant.is_right) * Motion.Changed
	elif plant is Plant022Caltrop or plant is Plant047SpikeRock or plant is Plant032MagnetShroom:
		flags |= Motion.Attack if plant.is_attack else 0
	elif plant is Plant048CobCannon:
		var playback := plant.get_node("AnimationTree").get("parameters/StateMachine/playback") as AnimationNodeStateMachinePlayback # 发射动画在真实出弹后仍会继续后半段。
		var state := playback.get_current_node()
		flags |= int(state == &"CobCannon_shooting") * Motion.Attack | int(state == &"CobCannon_charge") * Motion.Skill | int(plant.is_bullet) * PlantMotion.CobReady
	elif plant is Plant038UmbrellaLeaf:
		flags |= Motion.Attack if plant.is_activate_umbrella else 0
	elif plant is Plant046GoldMagnet:
		flags |= Motion.Attack if plant.animation_tree.get("parameters/OneShot/active") == true else 0
	elif plant is Plant010SunShroom:
		flags |= Motion.Changed if plant.is_grow else 0
	elif plant is Plant014ScaredyShroom:
		flags |= Motion.Changed if plant.is_scared else 0
	elif plant is Plant027Cactus:
		flags |= Motion.Changed if plant.is_rise else 0
	# 读取真实单次发射状态，而非在客机重作检测判定。
	var attack := plant.get_node_or_null("AttackComponent") as AttackComponentBulletBase
	if attack != null and attack.animation_tree.get(String(attack.attack_para).replace("/request", "/active")) == true:
		flags |= Motion.Attack
	var emitters := _plant_emitters(plant) # 大喷菇及忧郁菇自身承载的原生孢子组。
	for index: int in range(emitters.size()): # 每组只需同步是否正在喷射。
		for particle: Node in emitters[index].get_children():
			if particle is GPUParticles2D and particle.emitting:
				flags |= PlantMotion.Fume0 << index
				break
	return flags


## 返回 [param plant] 身上的可见孢子组，其他植物返回空数组。
func _plant_emitters(plant: Plant000Base) -> Array[Node2D]:
	var groups: Array[Node2D] = [] # 组序一致，避免从视觉命中猜测攻击。
	if plant is Plant011FumeShroom:
		groups.append(plant.bullet_fx)
	elif plant is Plant043GloomShroom:
		groups.append_array(plant.all_bullet_fx)
	return groups


## 将 [param iron] 的真实位置与原生美术身份写入 [param data]，并返回其局内编号；[param lane] 为持有铁器的磁力菇所在行。
func _append_magnet_iron(data: PackedInt32Array, iron: Node2D, lane: int) -> int:
	var id := _id(iron) # 同一个铁器在完整飞行和消化期间保持同一编号。
	var source_type := int(iron.get_meta(&"magnet_source_type", 0)) # 0为放在草坪上的梯子；其余为现有僵尸注册编号。
	var stage := int(iron.get_meta(&"magnet_armor_stage", -1)) # 原防具受击阶段，用于选择对应受损美术。
	data.append_array(PackedInt32Array([id, Kind.MagnetIron, source_type, roundi(iron.global_position.x * PRECISION),
			roundi(iron.global_position.y * PRECISION), lane, stage, roundi(iron.global_rotation * 1000.0),
			roundi(iron.global_scale.x * 1000.0), roundi(iron.global_scale.y * 1000.0), 0, 0, 0, 0]))
	return id


## 返回 [param zombie] 当前的啃食、减速和兵种专属状态，各位可以组合。
func _zombie_motion(zombie: Zombie000Base) -> int:
	# 公共状态不会覆盖兵种技能。
	var flags := int(zombie.is_attack) * Motion.Attack | int(zombie.is_swimming) * 128 # 水域动作与攻击独立。
	if is_instance_valid(zombie.iron_node) and zombie.iron_node.is_be_magnet:
		flags |= Motion.MagnetTaken # 原生只在磁力菇真正取走时置位，普通破甲不置位。
	if zombie is Zombie001Norm and zombie.walk_status == 2:
		flags |= Motion.WalkAlt
	if not zombie.shadow.visible:
		flags |= Motion.HiddenShadow
	if zombie.influence_speed_factors.get(Character000Base.E_Influence_Speed_Factor.IceDecelerateSpeed, 1.0) < 1.0:
		flags |= Motion.Slow
	if zombie is Zombie004PoleVaulter and zombie.is_jumping:
		flags |= Motion.Skill
	elif zombie is Zombie015Dolphinrider:
		flags |= int(zombie.is_jumping) * Motion.Skill | int(not zombie.is_ride) * Motion.Changed
	elif zombie is Zombie006Paper and zombie.is_gasp:
		flags |= Motion.Changed
	elif zombie is Zombie022Ladder:
		flags |= int(zombie.is_place_ladder) * Motion.Skill | int(zombie.is_drop_ladder) * Motion.Changed
	elif zombie is Zombie024Gargantuar:
		flags |= int(zombie.is_throw) * Motion.Skill | int(zombie.is_throw_once and not zombie.is_throw) * Motion.Changed
	elif zombie is Zombie016Jackbox:
		flags |= int(zombie.is_pop) * Motion.Skill
	elif zombie is Zombie017Balloon:
		flags |= int(zombie.is_pop) * Motion.Changed
	elif zombie is Zombie018Digger:
		flags |= int(zombie.is_dig) * Motion.Skill | int(zombie.is_up_end) * Motion.Changed | int(zombie.is_norm_end) * 256
	elif zombie is Zombie019Pogo:
		flags |= int(zombie.is_pogo) * Motion.Skill | int(zombie.is_big_pogo) * Motion.Changed
	elif zombie is Zombie021Bungi:
		flags |= int(zombie.is_drop_end) * Motion.Skill | int(zombie.is_grab) * Motion.Changed | int(zombie.is_umbrella_raise) * 256
	elif zombie is Zombie013Zamboni or zombie is Zombie023Catapult:
		flags |= int(zombie.is_caltrop) * Motion.Changed
	elif zombie is Zombie025Imp and zombie.is_thrown:
		flags |= Motion.Skill
	return flags


## 返回 [param type_id] 的本地预注册弹丸场景；未知编号不能实例化。
static func _projectile_scene(type_id: int) -> PackedScene:
	if BOWLING_SCENES.has(type_id):
		return BOWLING_SCENES[type_id]
	return Global.bullet_registry.BulletTypeMap.get(type_id)


## 写入 [param bullet] 的权威图形到 [param data]；仍占一条 14 整数记录，不传碰撞体或技能。
## X/Y 为弹头，SHADOW_Y 为影子世界高度。其余复用字段仅在 Kind.Pea 内解释，无战斗数值。
func _append_projectile(data: PackedInt32Array, bullet: Bullet000Base) -> void:
	var body := bullet.body # 加农炮根节点固定时弹头仍真实升空，不应把根坐标当作弹头。
	var shadow := bullet.bullet_shadow # 单机的抛物线地影、仙人掌高度及加农炮瞄准影子。
	var rate: int = roundi(bullet.direction.x * bullet.speed * PRECISION) if bullet is BulletLinear000Base else 0 # 豌豆为横向速度（百分之一像素/秒）。
	if BOWLING_SCENES.has(bullet.bullet_type):
		var wheel := body.get_node("BodyCorrect") as Node2D # 保龄球独立绕自身中心转动，不能用外层根节点角度替代。
		rate = roundi(wrapf(wheel.rotation, -PI, PI) * 1000.0) # 该种类复用 RATE 为千分弧度。
	data.append_array(PackedInt32Array([_id(bullet), Kind.Pea, bullet.bullet_type,
			roundi(body.global_position.x * PRECISION), roundi(body.global_position.y * PRECISION), -1,
			roundi(wrapf(body.global_rotation, -PI, PI) * 1000), roundi(shadow.scale.x * 1000), roundi(shadow.scale.y * 1000),
			int(shadow.visible), roundi(shadow.modulate.a * 1000), rate, bullet.z_index,
			roundi(shadow.global_position.y * PRECISION)]))


## 附属记录使用实体原编号；不产生另一份僵尸实例。记录身体偏移、方向、动作播放器和专属外观量。
## [param data] 为主机快照；[param zombie] 为存活僵尸，仅读取本机表现节点。
func _append_zombie_visual(data: PackedInt32Array, zombie: Zombie000Base) -> void:
	var correct := zombie.get_node_or_null("Body/BodyCorrect") as Node2D # 腾跃和蹦极身体的局部根。
	var local := correct.position if correct != null else Vector2.ZERO # 身体校正节点真实偏移。
	var flags := int(zombie.direction_x_root < 0) * ZV_ROOT_REVERSE | int(zombie.body.transform.x.x < 0) * ZV_BODY_REVERSE | int(zombie.is_hypno) * ZV_HYPNO # 各类独立朝向和阵营效果。
	flags |= int(zombie.is_body_up_from_ground) * ZV_RISE
	if zombie.curr_zombie_row_type == CharacterRegistry.ZombieRowType.Pool:
		var swim := zombie.swim_box_component # 部分两栖僵尸入水时切换手臂等精灵。
		if is_instance_valid(swim) and swim.body_change_swim != null:
			var change := swim.body_change_swim # 原版入水前后要切换的贴图集合。
			for path: NodePath in change.sprite_disappear:
				var sprite := swim.get_node_or_null(path) as CanvasItem # 原版组件相对路径。
				if sprite != null and not sprite.visible:
					flags |= ZV_SWIM_BODY
					break
			for path: NodePath in change.sprite_appear:
				var sprite := swim.get_node_or_null(path) as CanvasItem # 任一已切换的贴图证明真实状态。
				if sprite != null and sprite.visible:
					flags |= ZV_SWIM_BODY
					break
	flags |= int(is_instance_valid(zombie.butter_splat) and zombie.butter_splat.visible) * ZV_BUTTER
	flags |= int(zombie.influence_speed_factors.get(Character000Base.E_Influence_Speed_Factor.IceFreezeSpeed, 1.0) == 0.0) * ZV_FROZEN
	var player: AnimationPlayer # 舞王与雪橇直接使用播放器而非动画树。
	var extra := 0 # 按兵种解释的外观参数，例如车载篮球余量。
	var stolen := 0 # 蹦极抓走的植物注册编号，未抓取时为0。
	if zombie is Zombie009Jackson:
		player = zombie.animation_player
	elif zombie is Zombie014Bobsled:
		player = zombie.all_anim_player[0]
		flags |= int(zombie.zombie_bobsled_1.get_index() == zombie.get_child_count() - 1) * ZV_CHANGED
	elif zombie is Zombie018Digger:
		flags |= int(zombie.zombie_questionmark.visible) * ZV_EXTRA
	elif zombie is Zombie021Bungi:
		flags |= int(zombie.bungee_target.visible) * ZV_EXTRA
		flags |= int(zombie.bungee_cords.get_parent() == zombie.zombie_bungi_body_2) * ZV_CHANGED
		extra = roundi(zombie.bungee_target.position.y * PRECISION)
		stolen = int(zombie.get_meta(&"lan_stolen_type", 0))
	elif zombie is Zombie023Catapult:
		extra = zombie.curr_num_shoot_bullet
		flags |= int(zombie.smoke.emitting) * ZV_EXTRA
	elif zombie is Zombie013Zamboni:
		flags |= int(zombie.smoke.emitting) * ZV_EXTRA
	var clip := 0 if player == null else maxi(0, ZOMBIE_CLIPS.find(player.assigned_animation)) # 仅允许固定名称，不从网络加载资源。
	var time := 0 if player == null else roundi(player.current_animation_position * 1000.0) # 当前动作已播放的毫秒。
	var rate := 0 if player == null else roundi(player.get_playing_speed() * 1000.0) # 主机实际动作倍率。
	data.append_array(PackedInt32Array([_id(zombie), Kind.ZombieVisual, zombie.zombie_type, roundi(zombie.body.position.x * PRECISION), roundi(zombie.body.position.y * PRECISION), zombie.lane, roundi(local.x * PRECISION), roundi(local.y * PRECISION), flags, clip, time, rate, extra, stolen]))


## [param player] 使用房主发送的允许动画编号、时刻和播放倍率对齐舞王或雪橇的图像。
func _match_special_player(player: AnimationPlayer, clip: int, time: float, rate: float) -> void:
	if clip <= 0 or clip >= ZOMBIE_CLIPS.size():
		return
	var name: StringName = ZOMBIE_CLIPS[clip] # 本地固定名称，不能通过网络提供路径。
	if not player.has_animation(name):
		return
	if player.assigned_animation != name or not player.is_playing():
		player.play(name)
		player.seek(time, true)
	elif absf(player.current_animation_position - time) > 0.25:
		player.seek(time, true)
	player.speed_scale = rate


## 根据 [param data] 中 [param offset] 处的附属记录重现 [param zombie] 的纯视觉状态，禁止运行攻击和位移逻辑。[br]
## [param final_frame] 为暂停、结算精确同步；[param new_interval] 仅正常新时刻开始一次插值。
func _apply_zombie_visual(zombie: Zombie000Base, data: PackedInt32Array, offset: int, final_frame: bool, new_interval: bool) -> void:
	if zombie.zombie_type != data[offset + Slot.TYPE]:
		return
	var flags := data[offset + Slot.ARMOR] # 专属视觉状态位。
	var direction := -1 if flags & ZV_ROOT_REVERSE else 1 # 原版根方向，保留血条的文字朝向。
	if zombie.direction_x_root != direction:
		zombie.update_direction_x_root(direction)
		for counter: Node2D in zombie.node_no_change_direction: # 展示初始化未连接单机方向信号。
			counter.scale.x = absf(counter.scale.x) * direction
	var body_direction := -1 if flags & ZV_BODY_REVERSE else 1 # 舞王舞步可独立转身。
	if signf(zombie.body.transform.x.x) != body_direction:
		zombie.body.scale.x = absf(zombie.body.scale.x) * body_direction
	zombie.body.position = Vector2(data[offset + Slot.X], data[offset + Slot.Y]) / PRECISION
	var swim_body := bool(flags & ZV_SWIM_BODY) # 真实入水精灵切换，不启用客机泳池碰撞。
	var swim := zombie.swim_box_component # 某些僵尸没有水中特殊贴图。
	if is_instance_valid(swim) and swim.body_change_swim != null and bool(zombie.get_meta(&"lan_swim_body", false)) != swim_body:
		zombie.set_meta(&"lan_swim_body", swim_body)
		for path: NodePath in swim.body_change_swim.sprite_disappear:
			var sprite := swim.get_node_or_null(path) as CanvasItem # 本地已注册的原版贴图。
			if sprite != null:
				sprite.visible = not swim_body
		for path: NodePath in swim.body_change_swim.sprite_appear:
			var sprite := swim.get_node_or_null(path) as CanvasItem # 本地已注册的原版贴图。
			if sprite != null:
				sprite.visible = swim_body
	var correct := zombie.get_node_or_null("Body/BodyCorrect") as Node2D # 跳跳、蹦极和小鬼的局部偏移。
	if correct != null:
		var sample := Vector2(data[offset + Slot.HP], data[offset + Slot.MAX_HP]) / PRECISION # 房主实际身体偏移，跳跃不预测伤害或落点。
		if zombie is Zombie019Pogo:
			# 此兵种的身体高度来自房主补间，每个渲染帧与根位置用同一比例插值，不能按15Hz快照直接跳变。
			if final_frame or not zombie.has_meta(&"lan_pogo_target"):
				correct.position = sample
				zombie.set_meta(&"lan_pogo_origin", sample)
			elif new_interval:
				zombie.set_meta(&"lan_pogo_origin", correct.position)
			zombie.set_meta(&"lan_pogo_target", sample)
		else:
			correct.position = sample
	zombie.body.set_other_color(BodyCharacter.E_ChangeColors.HypnoColor, Color(1, 0.5, 1) if flags & ZV_HYPNO else Color.WHITE)
	if flags & ZV_FROZEN:
		zombie.body.set_other_color(BodyCharacter.E_ChangeColors.IceColor, Color(0.5, 1, 1))
		if not is_instance_valid(zombie.ice_effect):
			zombie.ice_effect = SceneRegistry.ICE_EFFECT.instantiate()
			zombie.add_child(zombie.ice_effect)
			zombie.ice_effect.global_position = zombie.shadow.global_position # 冰块跟随落脚点，但不启用冻结计时或伤害。
	elif is_instance_valid(zombie.ice_effect):
		zombie.ice_effect.queue_free()
		zombie.ice_effect = null
	var rise := bool(flags & ZV_RISE) # 只有地下升起阶段需要裁切，展示结束恢复原身体材质。
	if rise != bool(zombie.get_meta(&"lan_rise", false)):
		if rise:
			zombie.body.body_mask_start()
		else:
			zombie.body.body_mask_end()
		zombie.set_meta(&"lan_rise", rise)
	if flags & ZV_BUTTER:
		if not is_instance_valid(zombie.butter_splat):
			zombie.butter_splat = SceneRegistry.BUTTER_SPLAT.instantiate()
			zombie.add_child(zombie.butter_splat)
		# 展示僵尸未初始化头部指针，从原版候选路径获取，避免执行定身或计时器。
		for path: NodePath in zombie.head1_path_candidate: # 各兵种的头饰位置。
			var head := zombie.get_node_or_null(path) as Node2D # 仅定位当前存在的头部精灵。
			if head != null:
				zombie.butter_splat.global_position = head.to_global(Vector2(20, 10))
				break
		zombie.butter_splat.visible = true
	elif is_instance_valid(zombie.butter_splat):
		zombie.butter_splat.visible = false
	var clip := data[offset + Slot.ACTION] # 舞王及雪橇的当前动作编号。
	var time := data[offset + Slot.SHIELD] / 1000.0 # 当前动作时刻。
	var rate := data[offset + Slot.RATE] / 1000.0 # 当前动作真实倍率。
	if zombie is Zombie009Jackson:
		_match_special_player(zombie.animation_player, clip, time, rate)
	elif zombie is Zombie014Bobsled:
		for player: AnimationPlayer in zombie.all_anim_player: # 四位雪橇成员共用动作进度。
			_match_special_player(player, clip, time, rate)
		if flags & ZV_CHANGED and not zombie.get_meta(&"lan_sled_order", false):
			zombie.update_bobsled_order()
			zombie.set_meta(&"lan_sled_order", true)
	elif zombie is Zombie018Digger:
		zombie.zombie_questionmark.visible = bool(flags & ZV_EXTRA)
	elif zombie is Zombie021Bungi:
		zombie.bungee_target.visible = bool(flags & ZV_EXTRA)
		zombie.bungee_target.position.y = data[offset + Slot.STRIDE] / PRECISION
		if flags & ZV_CHANGED and zombie.bungee_cords.get_parent() != zombie.zombie_bungi_body_2:
			zombie.update_bungee_cords_parent()
		var stolen := data[offset + Slot.SHADOW_Y] # 本机偷取植物的注册编号，镜像仅创建静态图。
		if stolen != 0 and zombie.bungi_container.get_child_count() == 0 and LanDefenseRules.PLANTS.has(stolen):
			var card := ResourceCardReference.create(ResourceCardReference.CardType.Plant, stolen) # 用本地已注册美术表现被偷植物。
			var art := AllCards.create_static_preview(card) # 与选卡和手持预览共用的无逻辑节点。
			if art != null:
				if art.get_child_count() > 0 and art.get_child(0) is Node2D:
					art.get_child(0).scale = Vector2.ONE
				zombie.bungi_container.add_child(art)
	elif zombie is Zombie023Catapult:
		zombie.smoke.emitting = bool(flags & ZV_EXTRA)
		var shot := data[offset + Slot.STRIDE] # 真实累计已发射篮球数。
		if not zombie.node_bullet.is_empty():
			var per_sprite := ceili(float(zombie.MaxNumBullet) / zombie.node_bullet.size()) # 每幅篮球纹理代表几枚实际球。
			for index: int in range(zombie.node_bullet.size()): # 与房主车载篮球余量保持一致。
				zombie.node_bullet[index].visible = shot < (index + 1) * per_sprite
	elif zombie is Zombie013Zamboni:
		zombie.smoke.emitting = bool(flags & ZV_EXTRA)


## 将 [param entity] 的 [param kind]、[param type_id]、[param lane] 和位置写入 [param data]。
## 非角色可省略 [param hp]、[param max_hp]、[param armor]、[param action] 和 [param shield]。
func _append(data: PackedInt32Array, entity: Node2D, kind: Kind, type_id: int, lane: int,
		hp: int = 0, max_hp: int = 0, armor: int = 0, action: int = 0, shield: int = 0) -> void:
	var rate := 0 # 僵尸动画倍率或豌豆横向速度。
	var stride := -1 # 只有循环行走状态需要脚步对齐。
	var shadow_y := 0 # 梯子上的身体和地面影子高度不同。
	if entity is Zombie000Base:
		var tree := entity.get_node_or_null("AnimationTree") as AnimationTree # 舞王、雪橇没有统一动画树。
		shadow_y = roundi(entity.shadow.position.y * PRECISION)
		if tree != null:
			rate = roundi(float(tree.get("parameters/TimeScale/scale")) * 1000.0)
			var playback := _walk_cycle(tree) # 非行走动作仍按各自状态切换。
			if playback != null:
				stride = roundi(playback.get_current_play_position() * 1000.0)
	data.append_array(PackedInt32Array([_id(entity), kind, type_id, roundi(entity.global_position.x * PRECISION),
			roundi(entity.global_position.y * PRECISION), lane, hp, max_hp, armor, action, shield, rate, stride, shadow_y]))


## 从 [param tree] 读取当前走路或跳跳连续弹跳循环。普通僵尸的两种步态位于嵌套状态机，非连续技能和攻击返回空。
static func _walk_cycle(tree: AnimationTree) -> AnimationNodeStateMachinePlayback:
	var state := tree.get("parameters/StateMachine/playback") as AnimationNodeStateMachinePlayback # 当前兵种的主状态机。
	if state == null:
		return null
	if state.get_current_node() == &"Walk":
		state = tree.get("parameters/StateMachine/Walk/playback") as AnimationNodeStateMachinePlayback
	if state == null or (state.get_current_node() not in [&"run", &"Zombie_pogo_pogo"] and not String(state.get_current_node()).to_lower().contains("walk")):
		return null
	return state


## 读取 [param tree] 中 [param playback] 当前行走状态的内部倍率。梯子行走和撑杆助跑另有一层变速。
static func _walk_multiplier(tree: AnimationTree, playback: AnimationNodeStateMachinePlayback) -> float:
	var node := playback.get_current_node() # 普通行走直接播放动画，没有内部倍率。
	if node in [&"BlendTree_ladderwalk", &"run"]:
		return float(tree.get("parameters/StateMachine/%s/TimeScale/scale" % node))
	return 1.0


## 以 [param data] 内 [param offset] 对应的房主步态和播放倍率校正 [param zombie]，不在客机启用移动组件。
func _match_stride(zombie: Zombie000Base, data: PackedInt32Array, offset: int) -> void:
	var flags := data[offset + Slot.ACTION] # 选择与主机相同的随机步态和影子状态。
	if zombie is Zombie001Norm:
		zombie.walk_status = 2 if flags & Motion.WalkAlt else 1
	zombie.shadow.visible = not (flags & Motion.HiddenShadow)
	zombie.shadow.position.y = data[offset + Slot.SHADOW_Y] / PRECISION
	var tree := zombie.get_node_or_null("AnimationTree") as AnimationTree # 特殊播放器由附属记录校正。
	if tree == null:
		return
	var rate := data[offset + Slot.RATE] / 1000.0 # 基准速度，零表示冻结。
	var stride := data[offset + Slot.STRIDE] # 房主当前循环毫秒位置。
	var playback := _walk_cycle(tree) # 切换状态时不跨动画比较时间。
	if zombie is Zombie019Pogo and playback != null and (playback.get_current_node() == &"Zombie_pogo_pogo") != bool(flags & Motion.Skill):
		playback = null # 失杆时等待原状态机完成切换，避免用步行相位校正弹跳或反之。
	if rate > 0.0 and stride >= 0 and playback != null:
		var length := playback.get_current_length() # 走路循环长度，单位为秒。
		var inner := _walk_multiplier(tree, playback) # 子树的时间轴以实际动画秒数计量。
		if length > 0.0 and is_finite(length) and inner > 0.0:
			# 身体坐标插值落后一个快照间隔，脚步也对齐同一渲染时刻；跨循环取最短方向。
			var drift := stride / 1000.0 - _interval * rate * inner - playback.get_current_play_position()
			var error := wrapf(drift, -length * 0.5, length * 0.5) # 循环边界两侧相邻的脚步只差很短时间。
			if absf(error) > rate * inner * 0.16:
				# 集中入场或网络停顿超过约两个快照周期时，直接对齐循环，避免连续几秒滑步。
				tree.set("parameters/TimeScale/scale", rate)
				tree.advance(fposmod(error, length) / (rate * inner))
			else:
				# 正常帧之间只小幅变速，不跳过中间姿势。
				rate += clampf(error * 5.0 / inner, -rate * 0.25, rate * 0.25)
	tree.set("parameters/TimeScale/scale", rate)


## 从 [param data] 读取起始位置为 [param offset] 的实体世界坐标。
static func point(data: PackedInt32Array, offset: int) -> Vector2:
	return Vector2(data[offset + Slot.X], data[offset + Slot.Y]) / PRECISION


## 客机根据完整快照 [param data] 增删和校正展示对象；[param final_frame] 为真时立即对齐暂停或终局位置。[param stamp] 为主机模拟秒数。
func display(data: PackedInt32Array, final_frame: bool, stamp: float) -> void:
	if data.size() % Slot.SIZE != 0:
		return
	# 只保留最新快照包含的目标，下一帧可自行纠正丢包造成的缺失。
	_targets = {}
	_origins.clear()
	_field.reset_plant_views()
	_field.ice_view_ranges.clear()
	var fog_x := INF # 有雾地图才随快照发送真实雾层位置。
	var step := stamp - _stamp # 同一战斗时间可能收到多次操作确认，不重置飞行时间。
	if step > 0.0 or final_frame:
		_interval = clampf(step, 1.0 / 60.0, 0.1 * _match_speed)
		_stamp = stamp
		_age = 0.0
	# 固定步长依次取出每个实体的记录。
	for offset: int in range(0, data.size(), Slot.SIZE):
		# 局内编号使同类同时出现的多只僵尸仍能分别更新。
		var id := data[offset + Slot.ID]
		if data[offset + Slot.KIND] == Kind.CellState:
			var index := _plant_index(data, offset) # 地形记录不进入实体镜像。
			_field.mirror_cell_state(index, data[offset + Slot.HP], data[offset + Slot.ACTION] != 0, data[offset + Slot.SHIELD],
				data[offset + Slot.TYPE], data[offset + Slot.X] / PRECISION, data[offset + Slot.Y] / PRECISION, data[offset + Slot.RATE] / PRECISION)
			continue
		if data[offset + Slot.KIND] == Kind.FogState:
			fog_x = data[offset + Slot.X] / PRECISION
			continue
		if data[offset + Slot.KIND] == Kind.ZombieVisual:
			if _views.has(id) and _views[id] is Zombie000Base:
				_apply_zombie_visual(_views[id], data, offset, final_frame, step > 0.0)
			continue
		if data[offset + Slot.KIND] == Kind.IceRoad:
			var lane := data[offset + Slot.LANE] # 客机雪橇预览仅查询该行真实冰道范围。
			if not _field.ice_view_ranges.has(lane):
				_field.ice_view_ranges[lane] = []
			var left := data[offset + Slot.MAX_HP] / PRECISION # 道路左端的世界坐标。
			_field.ice_view_ranges[lane].append(Vector2(left, left + data[offset + Slot.HP] / PRECISION))
		var target := point(data, offset) # 当前主机位置。
		if not _views.has(id) or not is_instance_valid(_views[id]):
			# 只为首次看到的实体实例化本地视觉节点。
			var view := _create_view(data[offset + Slot.KIND], data[offset + Slot.TYPE], data[offset + Slot.LANE], data[offset + Slot.HP] if data[offset + Slot.KIND] == Kind.Sunlight else 0, data[offset + Slot.HP] if data[offset + Slot.KIND] == Kind.MagnetIron else -1)
			if view == null:
				continue
			_views[id] = view
			view.global_position = target
		if data[offset + Slot.KIND] == Kind.Plant:
			_mirror_plant(_views[id], data, offset)
		_targets[id] = target
		_update_view(_views[id], data, offset)
		if final_frame or (_views[id].global_position.distance_to(target) > 100.0 and data[offset + Slot.KIND] != Kind.MagnetIron):
			_views[id].global_position = target
		if data[offset + Slot.KIND] == Kind.MagnetIron:
			# 铁器沿用权威真实吸引位置的逐帧插值，不再生成本地拾取或碎裂。
			_views[id].global_rotation = data[offset + Slot.MAX_HP] / 1000.0
			_views[id].global_scale = Vector2(data[offset + Slot.ARMOR], data[offset + Slot.ACTION]) / 1000.0
		if data[offset + Slot.KIND] == Kind.Impact:
			_views[id].z_index = clampi(data[offset + Slot.HP], -4096, 4095) # 弹着粒子沿用命中层。
			if data[offset + Slot.TYPE] == BulletRegistry.BulletType.Bullet1002BowlingBomb:
				_views[id].get_node("BombEffect/ExplosiveFont").visible = data[offset + Slot.MAX_HP] != 0 # 爆炸文字的结束时间以房主为准。
		if data[offset + Slot.KIND] == Kind.Pea:
			var flight := _views[id] # 从最新房主姿态取得方向和影子，不执行本地弹道或目标检测。
			var shadow := flight.get_node("BulletShadow") as Sprite2D # 始终位于真实草坪高度，而非贴着抛射物升空。
			var body := flight.get_node("Body") as Node2D # 跟踪刺和旋转的星星用权威旋转角。
			var angle := data[offset + Slot.HP] / 1000.0 # 已归一化的弧度。
			flight.set_meta(&"lan_start_angle", body.rotation if flight.has_meta(&"lan_angle") and not final_frame else angle)
			flight.set_meta(&"lan_angle", angle)
			flight.set_meta(&"lan_ground", data[offset + Slot.SHADOW_Y] / PRECISION)
			flight.z_index = clampi(data[offset + Slot.STRIDE], -4096, 4095)
			shadow.visible = data[offset + Slot.ACTION] != 0
			shadow.scale = Vector2(data[offset + Slot.MAX_HP], data[offset + Slot.ARMOR]) / 1000.0
			shadow.modulate.a = data[offset + Slot.SHIELD] / 1000.0
			shadow.global_position.y = flight.get_meta(&"lan_ground")
			body.rotation = flight.get_meta(&"lan_start_angle")
			if data[offset + Slot.TYPE] in PEAS:
				_velocity[id] = Vector2(data[offset + Slot.RATE] / PRECISION, 0.0)
			elif BOWLING_SCENES.has(data[offset + Slot.TYPE]):
				var wheel := body.get_node("BodyCorrect") as Node2D # 仅内层转动，原影子仍在草坪。
				var roll := data[offset + Slot.RATE] / 1000.0 # 房主真实转角。
				flight.set_meta(&"lan_roll_start", wheel.rotation if flight.has_meta(&"lan_roll") and not final_frame else roll)
				flight.set_meta(&"lan_roll", roll)
				wheel.rotation = flight.get_meta(&"lan_roll_start")
				shadow.position.y = 0.0 # 保龄球原影子在脚下，应随跨行移动而不是悬浮。
		_origins[id] = _views[id].global_position
	_field.finish_plant_views()
	# 遍历键副本，安全移除本帧消失的对象。
	for id: int in _views.keys():
		if not _targets.has(id):
			if is_instance_valid(_views[id]):
				_views[id].queue_free()
			_views.erase(id)
			_velocity.erase(id)
	if is_finite(fog_x) and is_instance_valid(_field.background_manager.fog):
		_field.background_manager.fog._set_fog_x(fog_x) # 此时灯笼草已镜像到正确位置。


## 根据 [param data] 的 [param offset] 处原始格子列号返回统一草坪数组索引。
func _plant_index(data: PackedInt32Array, offset: int) -> Vector2i:
	var column := data[offset + Slot.ARMOR] # 双端使用原版初始化后的真实列编号。
	return Vector2i(data[offset + Slot.LANE], column)


## [param view] 为植物展示实例，将 [param data] 的 [param offset] 层位与视觉状态写入客机。
func _mirror_plant(view: Plant000Base, data: PackedInt32Array, offset: int) -> void:
	var type_id := data[offset + Slot.TYPE] # 模仿者通过附加整数保存其目标种类。
	if view is Plant999Imitater:
		type_id = data[offset + Slot.SHIELD]
		view.imitater_plant_type = type_id
	if not CharacterRegistry.PlantInfo.has(type_id):
		return
	var condition: ResourcePlantCondition = CharacterRegistry.PlantInfo[type_id][CharacterRegistry.PlantInfoAttribute.PlantConditionResource]
	var layer := condition.place_plant_in_cell # 普通、壳、底或浮层。
	_field.mirror_plant(_plant_index(data, offset), layer, view)
	if not view.has_meta(&"lan_plant_layer"):
		view.set_meta(&"lan_plant_layer", layer)
		var depth := 0 # 同一行内底部在下，主体和南瓜前壳在上。
		match layer:
			CharacterRegistry.PlacePlantInCell.Down: depth = -1
			CharacterRegistry.PlacePlantInCell.Shell: depth = 1
			CharacterRegistry.PlacePlantInCell.Float: depth = 2
		view.z_index += depth
		if view is Plant031Pumpkin:
			view.pumpkin_back.z_index = -2 # 背壳必须位于普通植物身后。


## 客机在相邻快照之间按 [param delta] 游戏秒平滑移动，不预测攻击、扣血或死亡。
func interpolate(delta: float) -> void:
	_age += delta
	var horizon := 0.16 * _match_speed # 只允许弹丸在缺包后的约 160 真实毫秒内延续原速度。
	var fraction := minf(1.0, _age / maxf(0.001, _interval)) # 等速走完本次快照之间的路径。
	for id: int in _targets: # 只移动尚存在的展示节点。
		if is_instance_valid(_views[id]):
			var pos := _origins[id].lerp(_targets[id], fraction) # 不反复从当帧位置做指数追赶。
			if _velocity.has(id):
				# 横向运动独立于快照间隔，三线射手纵向变道仍使用主机位置。
				var speed := _velocity[id].x # 像素每秒，来自单机直线弹丸运动组件。
				var dt := clampf(horizon - _age + delta, 0.0, delta) # 短暂抖动继续飞，断网不无限外推。
				var travel := speed * dt # 本渲染帧的自然位移。
				var next_x := _views[id].global_position.x + travel # 不以操作确认到达时刻重新起步。
				var drift := _targets[id].x + speed * minf(_age, horizon) - next_x # 小误差分多帧消化。
				var limit := absf(travel) * 0.2 # 修正不超过正常步长的两成，避免倒退和停顿。
				pos.x = next_x + clampf(drift * minf(dt * 10.0, 1.0), -limit, limit)
			_views[id].global_position = pos
			if _views[id] is Zombie019Pogo and _views[id].has_meta(&"lan_pogo_target"):
				var pogo := _views[id] as Zombie019Pogo # 身体和根位移对应同一对权威快照，避免上下跳动卡顿。
				var origin: Vector2 = pogo.get_meta(&"lan_pogo_origin")
				var target: Vector2 = pogo.get_meta(&"lan_pogo_target")
				pogo.body_correct.position = origin.lerp(target, fraction)
			if _views[id].has_meta(&"lan_angle"):
				var flight := _views[id] # 弹头沿相邻快照运动，影子固定在房主地面而非随着弹头上下抖动。
				flight.get_node("BulletShadow").global_position.y = float(flight.get_meta(&"lan_ground"))
				flight.get_node("Body").rotation = lerp_angle(flight.get_meta(&"lan_start_angle"), flight.get_meta(&"lan_angle"), fraction)
				if flight.has_meta(&"lan_roll"):
					flight.get_node("BulletShadow").position.y = 0.0
					flight.get_node("Body/BodyCorrect").rotation = lerp_angle(flight.get_meta(&"lan_roll_start"), flight.get_meta(&"lan_roll"), fraction)


## 按 [param kind] 和 [param type_id] 创建 [param lane] 对应的无战斗能力表现，未知类型返回 null。[br]
## [param sun_visual_value] 为原太阳尺寸，[param magnet_stage] 为磁吸铁器原耐久美术阶段。
func _create_view(kind: int, type_id: int, lane: int, sun_visual_value: int = 0, magnet_stage: int = -1) -> Node2D:
	# 只从阶段支持的本地角色白名单和固定资源中实例化。
	var view: Node2D
	match kind:
		Kind.Plant:
			if not LanDefenseRules.PLANTS.has(type_id) and type_id != CharacterRegistry.PlantType.P999Imitater:
				return null
			view = CharacterRegistry.PlantInfo[type_id][CharacterRegistry.PlantInfoAttribute.PlantScenes].instantiate()
		Kind.Zombie:
			# 雪橇散队和召唤角色可以显示，即使不属于独立卡组。
			if not LanDefenseRules.ZOMBIES.has(type_id) and type_id not in [CharacterRegistry.ZombieType.Z010Dancer, CharacterRegistry.ZombieType.Z025Imp, CharacterRegistry.ZombieType.Z1001BobsledSingle]:
				return null
			view = CharacterRegistry.ZombieInfo[type_id][CharacterRegistry.ZombieInfoAttribute.ZombieScenes].instantiate()
			view.zombie_type = type_id # 继承普僵场景的鸭圈也必须保留注册表卡牌身份。
		Kind.IceRoad:
			var anchor := Node2D.new() # 与原冰道相同的固定右侧锚点。
			var strip := TextureRect.new() # 客机只画原冰道纹理，不运行地形改变或计时逻辑。
			strip.name = &"TextureRect"
			strip.texture = ICE_TEXTURE
			strip.position.y = -37.0
			strip.size = Vector2(28, 72)
			strip.scale = Vector2(-1, 1)
			strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			strip.stretch_mode = TextureRect.STRETCH_TILE
			anchor.add_child(strip)
			view = anchor
		Kind.Sunlight:
			view = SceneRegistry.SUN.instantiate()
			view.sun_value = type_id # 实际拾取奖励。
			view.visual_sun_value = sun_visual_value # 按权威原尺寸显示，50 点仍是普通阳光。
			view.allow_auto_collect = false
			view.collected = true # 展示寿命由房主快照控制，禁止客机独立消失。
		Kind.Coin:
			var resource: PackedScene = SceneRegistry.COIN_SILVER if type_id == 10 else SceneRegistry.COIN_GOLD if type_id == 50 else SceneRegistry.COIN_DIAMOND # 仅三种原版硬币视觉资源。
			view = resource.instantiate()
			view.set_script(null)
			view.get_node("Button").free() # 客机点击由联机操作层处理，不调用单机银行。
		Kind.Splash:
			view = SceneRegistry.SPLASH.instantiate()
			view.set_script(null) # 不单独播放入水音效或启动第二套事件逻辑。
		Kind.Mower:
			if not MOWER_SCENES.has(type_id):
				return null
			view = MOWER_SCENES[type_id].instantiate()
			view.lane = lane
			_prepare_animation(view) # 去除吸入结束等会修改本地逻辑的方法轨道。
		Kind.MagnetIron:
			view = _magnet_iron_visual(type_id, magnet_stage)
			if view == null:
				return null
			view.set_meta(&"lan_magnet_source_type", type_id) # 实际铁器身份，仅供展示。
		Kind.PlacedLadder:
			# 与梯子场景内的精灵偏移和比例保持相同。
			var ladder := Sprite2D.new()
			ladder.texture = LADDER_TEXTURE
			ladder.centered = false
			ladder.scale = Vector2(0.85, 0.85)
			ladder.offset = Vector2(16, -12) / 0.85
			view = ladder
		Kind.Pea, Kind.Impact:
			if _projectile_scene(type_id) == null:
				return null
			view = _pea_visual(type_id, kind == Kind.Impact)
			if view == null:
				return null
		_:
			return null
	if view is Character000Base:
		view.character_init_type = Character000Base.E_CharacterInitType.IsShow
		view.lane = lane
		_prepare_animation(view)
		if view is Zombie000Base:
			view.set_meta(&"lan_mirror", true) # 特殊展示动作由房主播放器记录驱动。
			if lane >= 0 and lane < _field.zombie_manager.all_zombie_rows.size():
				view.curr_zombie_row_type = _field.zombie_manager.all_zombie_rows[lane].zombie_row_type
	# 展示角色沿用动画，禁止检测区触发实际伤害、进屋或小推车。
	for area: Area2D in view.find_children("*", "Area2D", true, false):
		area.monitoring = false
		area.monitorable = false
	_field.add_child(view)
	view.z_index = lane * 50 + 10 if kind == Kind.Plant else lane * 50 + 30
	if view is Character000Base:
		# 展示初始化已经禁用攻击、产光和移动，切换外观标记允许播放战斗姿势。
		view.is_show = false
		view.is_idle = false
		if view is Zombie000Base:
			view.set_process(false) # 冰车、矿工、气球和投篮车的本机 _process 不得运行战斗逻辑。
			view.set_physics_process(false) # 特别阻止客机雪橇检查本地冰道并自损。
			if view.body_change_on_pool != null:
				view.zombie_row_type_both_body_update()
			if view is Zombie013Zamboni:
				view.ice_road.hide() # 冰车本体的初始冰道在客机不可扩展，实际道路由独立快照显示。
		view.hp_component.visible = _show_plants if view is Plant000Base else _show_zombies
		if view is Plant000Base:
			var water := lane >= 0 and lane < _field.zombie_manager.all_zombie_rows.size() and _field.zombie_manager.all_zombie_rows[lane].zombie_row_type == CharacterRegistry.ZombieRowType.Pool # 原版泳池行使用水花粒子。
			var effect := (SceneRegistry.PLANT_START_EFFECT_WATER if water else SceneRegistry.PLANT_START_EFFECT).instantiate() as PlantStartEffect # 镜像粒子不播放种植音。
			effect.play_sound = false
			view.body.add_child(effect)
	elif kind == Kind.Splash:
		view.z_index = lane * 50 + 45 if lane >= 0 else 300 # 水花覆盖入水角色或清洁车。
		view.get_node("AnimLib").play("ALL_ANIMS")
	elif kind == Kind.IceRoad:
		view.z_index = 1 # 铺在草地之上而非植物或僵尸之上。
	elif view is Sun:
		view.get_node("Button").disabled = true
		view.z_index = 4002
	elif kind == Kind.Coin:
		view.z_index = 4001
	elif kind == Kind.MagnetIron:
		view.z_index = lane * 50 + 15 # 在磁力菇顶部描绘真实铁器，不覆盖前排行的僵尸。
	elif view is LawnMover:
		view.set_process(false)
		view.z_index += 10
	elif kind == Kind.Pea:
		view.z_index = 4000
		if type_id == BulletRegistry.BulletType.Bullet006PeaFire:
			view.get_node("Body/AnimLib").play(&"ALL_ANIMS")
	elif kind == Kind.Impact:
		view.z_index = 4000
		# 激活后特效从原载体脱离，随当前位置锚点或自身动画结束释放。
		if type_id in [BulletRegistry.BulletType.Bullet016CobCannon, BulletRegistry.BulletType.Bullet1002BowlingBomb]:
			# 只启动独立的原生爆花，不调用攻击或在客机重挂到战斗管理器。
			for particle: Node in view.get_node("BombEffect").get_children(): # 红色保龄球有两个原生发射器。
				if particle is GPUParticles2D:
					particle.emitting = true
		else:
			var carrier := view.get_child(0) # 去掉碰撞和脚本的临时载体。
			carrier.get_node("BulletEffect").activate_bullet_effect()
			carrier.queue_free()
	return view


## 从 [param source_type] 的本地原版场景提取磁力菇使用的隐藏铁器美术；[param stage] 表示磁吸前的防具损伤阶段。[br]
## 先在未入树的模板还原受损纹理，再只复制铁器图形，绝不启用源僵尸或梯子的逻辑。
static func _magnet_iron_visual(source_type: int, stage: int) -> Node2D:
	var source: Node2D # 仅用于读取现有场景组件，不入树。
	var original: IronNode # 单机 MagnetComponent 复制的同一个节点。
	if source_type == 0:
		source = SceneRegistry.LADDER.instantiate()
		original = source.get_node_or_null("IronNode") as IronNode
	elif LanDefenseRules.ZOMBIES.has(source_type):
		source = CharacterRegistry.ZombieInfo[source_type][CharacterRegistry.ZombieInfoAttribute.ZombieScenes].instantiate()
		var zombie := source as Zombie000Base # 已注册本地僵尸。
		original = zombie.iron_node
		if original is IronNodeArmor:
			var stages := zombie.get_node("HpStageChangeComponent") as HpStageChangeComponent # 原美术阶段资源，与普通破甲共用。
			var changes := stages.body_change_armor1 if zombie.iron_type == Zombie000Base.IronType.IronArmor1 else stages.body_change_armor2
			for i: int in range(mini(stage + 1, changes.size())):
				if changes[i] != null:
					changes[i].update_body(stages, false) # 未入树、只改纹理和可见性，禁止掉落。
	if not is_instance_valid(source):
		return null
	if not is_instance_valid(original):
		source.free()
		return null
	original.preprocessing_be_magnet() # 复用单机铁器的受损纹理复制逻辑。
	var visual := original.duplicate() as Node2D # 仅独立铁器，不附带源角色或攻击能力。
	visual.set_script(null)
	visual.show()
	source.free()
	return visual


## 从 [param type_id] 对应的单机弹丸取飞行图形或 [param impact] 命中特效。
## 在入树前去掉攻击、移动和检测节点，保留原动画、影子及一次性粒子。
static func _pea_visual(type_id: int, impact: bool) -> Node2D:
	var scene := _projectile_scene(type_id) # 调用方已限制在预先登记的本地弹丸资源。
	var source := scene.instantiate() as Node2D # 根节点只作图形容器。
	source.set_script(null)
	if impact and type_id in [BulletRegistry.BulletType.Bullet016CobCannon, BulletRegistry.BulletType.Bullet1002BowlingBomb]:
		var explosion := source.get_node("BombComponent/BombEffect") as Node2D # 独立提取原爆花，不让炸弹或范围检测器入树。
		explosion.get_parent().remove_child(explosion)
		explosion.set_script(null)
		source.free()
		var anchor := Node2D.new() # 网络坐标已是脱离后的真实爆心，不重复应用炮弹内部偏移。
		anchor.add_child(explosion)
		explosion.position = Vector2.ZERO
		explosion.show()
		return anchor
	if impact:
		var hit := source.get_node_or_null("BulletEffect") as BulletEffect000Base # 玉米粒、篮球、仙人掌等原版没有命中特效。
		if hit == null or not hit.is_bullet_effect:
			source.free()
			return null
	for child: Node in source.get_children(): # 入树前只留下美术节点；寒冰、蘑菇的根级拖尾粒子也是纯视觉。
		if child.name not in ([&"BulletEffect"] if impact else [&"Body", &"BulletShadow"]) and (impact or not child is GPUParticles2D):
			child.free()
	if not impact:
		source.get_node("Body").position = Vector2.ZERO
		return source
	var anchor := Node2D.new() # 与原版子弹容器一样，承接脱离后独立播放的特效。
	anchor.add_child(source)
	return anchor


## 为客机 [param view] 替换动画库。方法轨道可生成豌豆、投出小鬼或引爆植物，
## 展示实例仅播放属性轨道。只复制含方法轨道的动画，绝不修改共享资源。
func _prepare_animation(view: Node2D) -> void:
	# 每个播放器独立替换引用，同类角色共用已经处理的动画。
	for player: AnimationPlayer in view.find_children("*", "AnimationPlayer", true, false):
		# 空字符串也可能是有效的默认动画库名。
		for key: StringName in player.get_animation_library_list():
			# 原库保持只读，单机或下局房主仍能使用原始方法轨道。
			var source := player.get_animation_library(key)
			if not _visual_libraries.has(source):
				_visual_libraries[source] = _visual_library(source)
			player.remove_animation_library(key)
			player.add_animation_library(key, _visual_libraries[source])


## 从 [param source] 构建仅在本局客机使用的无方法回调动画库。
func _visual_library(source: AnimationLibrary) -> AnimationLibrary:
	# 保持所有动画名与状态机引用一致。
	var library := AnimationLibrary.new()
	# 遍历库的原始动画名，复制有方法轨道的动画。
	for key: StringName in source.get_animation_list():
		# 无方法调用的动画可以共享。
		var original := source.get_animation(key)
		var clip := original # 第一次遇到方法轨道才复制。
		# 倒序移除以确保后续下标有效。
		for track: int in range(original.get_track_count() - 1, -1, -1):
			if original.track_get_type(track) == Animation.TYPE_METHOD:
				if clip == original:
					clip = original.duplicate() as Animation
				clip.remove_track(track)
		library.add_animation(key, clip)
	return library


## 将 [param value] 和 [param maximum] 写到单机血条 [param bar] 和数字 [param label]。
## 客机只刷新显示，不写生命组件的属性，避免重复触发死亡、掉甲与技能。
static func _health_value(bar: ProgressBar, label: Label, value: int, maximum: int) -> void:
	if maximum > 0 and label.text != str(value):
		label.text = str(value)
		bar.set_value_no_signal(float(value) / maximum)


## 将展示 [param zombie] 的行号与 [param lane] 对齐，只更新视觉层级，不调用原版换行战斗逻辑。
func _sync_zombie_lane(zombie: Zombie000Base, lane: int) -> void:
	if zombie.lane != lane:
		zombie.lane = lane
		zombie.z_index = lane * 50 + 30
		if lane >= 0 and lane < _field.zombie_manager.all_zombie_rows.size():
			zombie.curr_zombie_row_type = _field.zombie_manager.all_zombie_rows[lane].zombie_row_type
			if zombie.body_change_on_pool != null:
				zombie.zombie_row_type_both_body_update()


## 在展示 [param zombie] 上记录权威铁器已吸走，隐藏原道具和掉落节点但不调用战斗失杆、移动或攻击接口。
static func _apply_magnet_taken(zombie: Zombie000Base) -> void:
	if zombie.has_meta(&"lan_magnet_kind") or not is_instance_valid(zombie.iron_node):
		return
	zombie.set_meta(&"lan_magnet_kind", zombie.iron_type) # 保存原一类、二类或铁器道具身份，供后续破甲/死亡表现判断。
	zombie.iron_node.is_be_magnet = true
	zombie.iron_node.preprocessing_be_magnet()
	zombie.iron_node.hide()
	zombie.iron_type = Zombie000Base.IronType.Null


## 根据 [param data] 中 [param offset] 处的生命值与动作标记校正 [param view]，不调用伤害接口。
func _update_view(view: Node2D, data: PackedInt32Array, offset: int) -> void:
	# 同一整数打包攻击、技能、携带物和减速标记。
	var flags := data[offset + Slot.ACTION]
	var active := (flags & Motion.Attack) != 0 # 攻击或已启动的小推车。
	var skill := (flags & Motion.Skill) != 0 # 兵种或植物专属动作。
	var changed := (flags & Motion.Changed) != 0 # 携带物变化或攻击方向。
	if view is Plant000Base:
		var asleep := bool(flags & PlantMotion.Sleeping) # 展示实例只播放原版 Zzz，不影响碰撞。
		if view.is_sleeping != asleep:
			view.is_sleeping = asleep
			if asleep:
				view.sleep_component.start_sleep()
			else:
				view.sleep_component.end_sleep()
		if bool(flags & PlantMotion.Imitated) and not view.is_imitater_material:
			view.is_imitater_material = true
			view.plant_imitater_update_body()
		var emitters := _plant_emitters(view) # 孢子组仅同步发射状态，绝不重复伤害判定。
		for index: int in range(emitters.size()):
			for particle: Node in emitters[index].get_children():
				if particle is GPUParticles2D:
					particle.emitting = bool(flags & (PlantMotion.Fume0 << index))
		if _show_plants:
			var hp := view.hp_component as HpComponent # 效果仅用于客机的场上植物，手持和预览不显示。
			_health_value(hp.progress_bar_hp, hp.label_hp, data[offset + Slot.HP], hp.max_hp)
		var bitten := (flags & Motion.Bitten) != 0 # 同一次啃咬只播放一次。
		if bitten and not view.get_meta(&"lan_bitten", false):
			view.body.body_light()
		view.set_meta(&"lan_bitten", bitten)
	if view is Zombie000Base:
		_sync_zombie_lane(view, data[offset + Slot.LANE])
		var total := data[offset + Slot.HP] # 包含护具，只在真实攻击扣血时播放单机闪白。
		var armor := data[offset + Slot.ARMOR] # 一级防具耐久。
		var shield := data[offset + Slot.SHIELD] # 二级防具耐久。
		var health := total - armor - shield # 扣除两种防具后的本体血量。
		var newly_taken := bool(flags & Motion.MagnetTaken) and not view.has_meta(&"lan_magnet_kind") # 首次磁吸不能假装被子弹击破。
		if newly_taken:
			_apply_magnet_taken(view)
		var magnet_kind := int(view.get_meta(&"lan_magnet_kind", Zombie000Base.IronType.Null)) # 原被磁吸的对应防具种类。
		# 磁吸与真实攻击同帧发生时，仍保留本体或其他护具实际受伤的闪白。
		var real_hit := health < int(view.get_meta(&"lan_body_hp", health)) \
			or (magnet_kind != Zombie000Base.IronType.IronArmor1 and armor < int(view.get_meta(&"lan_armor_hp", armor))) \
			or (magnet_kind != Zombie000Base.IronType.IronArmor2 and shield < int(view.get_meta(&"lan_shield_hp", shield)))
		if total < int(view.get_meta(&"lan_hp", total)) and (not newly_taken or real_hit):
			view.body.body_light()
		view.set_meta(&"lan_hp", total)
		view.set_meta(&"lan_body_hp", health)
		view.set_meta(&"lan_armor_hp", armor)
		view.set_meta(&"lan_shield_hp", shield)
		view.is_attack = active
		view.is_swimming = bool(flags & 128)
		_match_stride(view, data, offset)
		# 维护头盔和身体受损外观，伤害只由主机快照决定。
		if _show_zombies:
			var hp := view.hp_component as HpComponentZombie # 与房主一样分开显示本体和两类护具。
			_health_value(hp.progress_bar_hp, hp.label_hp, health, hp.max_hp)
			hp.armor_1_control.visible = armor > 0
			hp.armor_2_control.visible = shield > 0
			_health_value(hp.progress_bar_hp_armor_1, hp.label_hp_armor_1, armor, hp.max_hp_armor1)
			_health_value(hp.progress_bar_hp_armor_2, hp.label_hp_armor_2, shield, hp.max_hp_armor2)
		view.hp_stage_change_component.judge_body_change(health)
		# 只禁止已经被磁力菇取走的对应防具演出。
		view.hp_stage_change_component.judge_body_change_armor(armor, health, true, true, magnet_kind != Zombie000Base.IronType.IronArmor1)
		view.hp_stage_change_component.judge_body_change_armor(shield, health, true, false, magnet_kind != Zombie000Base.IronType.IronArmor2)
		view.body.set_other_color(BodyCharacter.E_ChangeColors.IceColor, Color(0.5, 1, 1) if flags & Motion.Slow else Color.WHITE)
		if view is Zombie006Paper:
			view.is_gasp = changed
		elif view is Zombie004PoleVaulter:
			view.is_jumping = skill
		elif view is Zombie015Dolphinrider:
			view.is_jumping = skill
			view.is_ride = not changed
		elif view is Zombie022Ladder:
			view.is_place_ladder = skill
			view.is_drop_ladder = changed
		elif view is Zombie024Gargantuar:
			view.is_throw = skill
			# 小鬼离开背部后，独立小鬼由另一条实体记录表现。
			for part: Node2D in view.body_imp:
				part.visible = not changed
		elif view is Zombie016Jackbox:
			view.is_pop = skill
		elif view is Zombie017Balloon:
			view.is_pop = changed
		elif view is Zombie018Digger:
			view.is_dig = skill
			view.is_up_end = changed
			view.is_norm_end = bool(flags & 256)
			view.gpu_particles_dirt.emitting = skill
		elif view is Zombie019Pogo:
			view.is_pogo = skill
			view.is_big_pogo = changed
		elif view is Zombie021Bungi:
			view.is_drop_end = skill
			view.is_grab = changed
			view.is_umbrella_raise = bool(flags & 256)
		elif view is Zombie013Zamboni or view is Zombie023Catapult:
			view.is_caltrop = changed
		elif view is Zombie025Imp:
			view.is_thrown = skill
	elif view is Plant005PotatoMine:
		view.is_prepare_end = skill
	elif view is Plant007Chomper:
		view.is_bite = active
		view.is_chewing = skill
	elif view is Plant018Squash:
		view.is_right = changed
		view.is_attack = active
	elif view is Plant022Caltrop or view is Plant032MagnetShroom:
		view.is_attack = active
	elif view is Plant047SpikeRock:
		view.is_attack = active
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant048CobCannon:
		view.is_bullet = bool(flags & PlantMotion.CobReady)
		view.is_attack = active
		view.is_charge = skill
		var playback := view.get_node("AnimationTree").get("parameters/StateMachine/playback") as AnimationNodeStateMachinePlayback # 客机无原版充能计时器，状态由房主决定。
		var state := &"CobCannon_shooting" if active else &"CobCannon_charge" if skill else &"CobCannon_idle" if view.is_bullet else &"CobCannon_unarmed_idle"
		if playback.get_current_node() != state:
			playback.start(state)
	elif view is Plant038UmbrellaLeaf:
		view.is_activate_umbrella = active
	elif view is Plant046GoldMagnet:
		if active and not view.get_meta(&"lan_firing", false):
			view.animation_tree.set("parameters/OneShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		view.set_meta(&"lan_firing", active)
	elif view is Plant010SunShroom:
		view.is_grow = changed
	elif view is Plant004WallNut or view is Plant031Pumpkin or view is Plant037Garlic:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant024TallNut:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant000Base:
		if view is Plant014ScaredyShroom:
			view.is_scared = changed
		elif view is Plant027Cactus:
			view.is_rise = changed
		# 仅在攻击上升沿驱动去除方法轨道的视觉动画，不会在客机生成子弹。
		if active and not view.get_meta(&"lan_firing", false):
			# 所有基础射手共用子弹攻击组件。
			var attack := view.get_node_or_null("AttackComponent") as AttackComponentBulletBase
			if attack != null:
				attack.animation_tree.set(attack.attack_para, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		view.set_meta(&"lan_firing", active)
	elif data[offset + Slot.KIND] == Kind.Coin:
		var player := view.get_node("AnimLib") as AnimationPlayer # 在地面旋转；飞行时停止。
		if active and not player.is_playing():
			player.play(&"ALL_ANIMS")
		elif not active and player.is_playing():
			player.stop(true)
	elif data[offset + Slot.KIND] == Kind.IceRoad:
		var strip := view.get_node("TextureRect") as TextureRect # 冰道宽度随房主行进和清除变化。
		strip.size.x = data[offset + Slot.HP] / PRECISION
	elif view is LawnMover:
		var started: bool = active and not view.is_moving # 仅普通及屋顶清洁车首次启动播放动画。
		view.is_moving = active
		if view is PoolCleaner:
			view.is_water = bool(flags & MOWER_WATER)
			view.is_zombie = bool(flags & MOWER_SUCKING)
		elif started:
			view.animation_player.play("RoofCleaner" if view is RoofCleaner else "LawnMower_normal")


## 用 [param id] 隐藏战场上的进屋者，在单机房门遮罩内播放同一 [param type_id] 的行走演出。
func enter_house(id: int, type_id: int) -> void:
	if is_instance_valid(_field.intruder):
		_field.intruder.hide()
	elif _views.has(id):
		_views[id].hide()
	var walker := _create_view(Kind.Zombie, type_id, 0) # 使用禁用技能和碰撞的展示实例。
	if walker == null:
		return
	walker.reparent(_field.panel_zombie_go_home, false)
	# 必须与室内背景同层，沿用门框遮罩，不让战场行号的 z_index 穿过墙壁。
	walker.z_index = 0
	walker.process_mode = Node.PROCESS_MODE_ALWAYS
	walker.position = _field.marker_2d_zombie_go_home.position
	# 留出镜头转向房门的时间，在尖叫前走入门内。
	walker.create_tween().tween_property(walker, "position:x", -8.0, 3.0).set_delay(1.0)
