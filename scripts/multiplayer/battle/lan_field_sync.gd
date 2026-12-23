## 前院的完整实体快照。主机生成局内编号，客机只更新展示实例，缺失实体以最新一帧为准。
extends RefCounted
class_name LanFieldSync

## 每个实体的固定字段顺序。坐标以 1/100 世界像素为单位，生命值包含护具，状态位按种类解释。
enum Slot {
	ID, ## 本局唯一正整数，不传递引擎对象编号。
	KIND, ## 视觉实例种类。
	TYPE, ## 角色或弹丸注册表编号，其他种类为 0。
	X, ## 世界横坐标。
	Y, ## 世界纵坐标。
	LANE, ## 零基行号，阳光为 -1。
	HP, ## 当前总耐久。
	MAX_HP, ## 满耐久。
	ARMOR, ## 僵尸的一类护具耐久；植物此处为场景子节点原始零基列号（与草坪数组方向相反）。
	ACTION, ## 角色动作位或小推车启动标记。
	SHIELD, ## 报纸、铁栅门等二类护具耐久。
	RATE, ## 僵尸实际动画倍率的千分值，或直线弹丸的水平速度（百分之一像素每秒）。
	STRIDE, ## 行走动画当前毫秒数，负数表示不做步态校正。
	SHADOW_Y, ## 影子相对角色的纵向偏移，单位同坐标。
	SIZE, ## 每条记录占用的整数个数。
}

## 各种类只允许使用本地预先确定的视觉资源。
enum Kind { Plant, Zombie, Pea, Sunlight, Mower, PlacedLadder, Impact }

## 同一角色同时出现的动作标记；特殊动作按角色类型解释。
enum Motion {
	Attack = 1, ## 近战啃食、射击、咬合或地刺攻击。
	Skill = 2, ## 跳跃、投掷、搭梯、咀嚼或土豆雷就绪。
	Changed = 4, ## 梯子失去、小鬼离身、倭瓜朝右或报纸掉落。
	Slow = 8, ## 当前处于寒冰减速状态。
	WalkAlt = 16, ## 普通僵尸家族的第二套随机步态。
	HiddenShadow = 32, ## 腾空等演出中临时隐藏影子。
	Bitten = 64, ## 植物被咬的单次闪白，区别于持续掉血。
}

## 小数位保留到百分之一像素，慢速行走时避免整像素阶梯。
const PRECISION := 100.0
## 只从单机注册表取这三种豌豆的图形节点，禁止在客机运行子弹逻辑。
const PEAS := [BulletRegistry.BulletType.Bullet001Pea, BulletRegistry.BulletType.Bullet002PeaSnow, BulletRegistry.BulletType.Bullet006PeaFire]
## 命中特效会从子弹脱离，房主在脱离前标记来源，避免把弹丸飞出屏幕当作命中。
const EFFECT_KEY := &"lan_impact_type"
## 已搭好的梯子，客机只画静态纹理，不启用爬梯碰撞。
const LADDER_TEXTURE := preload("res://assets/reanim/Zombie_ladder_5.png")
## 小推车在客机只显示车身和动画。
const MOWER_SCENE := preload("res://scenes/item/game_scenes_item/lawn_mover/lawn_mower.tscn")
## 主机场景对象上的局内标识，随本局实例销毁。
const ID_KEY: StringName = &"lan_entity_id"

## 当前对局的场地与镜头，生命周期由控制器管理。
var _field: LanFrontField
## 同步节拍按真实时间计算，而插值使用游戏秒；上限需随房主选择的倍速换算。
var _match_speed: int = 1
## 单调递增的局内编号，删除后不复用。
var _next_id: int = 1
## 仅房主收集的一次性表现事件，每个可靠批次只发送一次。
var _events: Array = []
## 主机当前可收取的阳光，旧快照中的已失效对象不能重复结算。
var _suns: Dictionary[int, Sun] = {}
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
	if bullet is Bullet000NormBase and bullet.bullet_type in PEAS:
		bullet.get_node("BulletEffect").set_meta(EFFECT_KEY, bullet.bullet_type)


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


## 取得自上次发布后实际发生的爆炸和死亡，交由可靠帧一次性送达。
func take_effects() -> Array:
	var batch := _events # 将已提交批次和下一帧收集区分开。
	_events = []
	return batch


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
		return
	var variant: int = zombie.death_status if zombie is Zombie001Norm else 0 # 普僵家族在出生时随机的倒地姿势。
	_events.append([Kind.Zombie, _id(zombie), zombie.zombie_type, zombie.lane, zombie.global_position, style, variant])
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
				view.global_position = event[4]
				_play_death(view, event[5], event[6])


## 为 [param type_id] 在 [param lane] 和 [param point] 复用单机表现。优先取出 [param view] 内的原始特效节点。
func _play_bomb(type_id: int, lane: int, point: Vector2, view: Node2D) -> void:
	if type_id == CharacterRegistry.PlantType.P021Jalapeno:
		_field.plant_cell_manager.jalapeno_bomb_effect(lane)
	elif type_id in [CharacterRegistry.PlantType.P003CherryBomb, CharacterRegistry.PlantType.P005PotatoMine]:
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
			if zombie is Zombie001Norm:
				zombie.death_status = variant
				zombie.anim_death_start()
			var stages := zombie.hp_stage_change_component # 补上致命一击跨过的掉手、掉头和破甲阶段。
			stages.judge_body_change_armor(0, 0)
			stages.judge_body_change_armor(0, 0, true, false)
			stages.judge_body_change(0)
			# 展示库移除了方法轨道，需要在倒地片段结束后自行释放，特殊动画另有最长等待时间。
			var tree: AnimationTree = zombie.get_node("AnimationTree") # 禁止重新启用原始伤害轨道。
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


## 主机采集当前存活角色、飞行中的豌豆、可收取阳光及小推车，不包含纯死亡特效。
func capture() -> PackedInt32Array:
	# 单帧只传整数记录，不序列化节点、资源和场景路径。
	var data := PackedInt32Array()
	# 植物格子按行枚举，前院卡组占用普通植物层，梯子单独记录。
	for row: Array in _field.plant_cell_manager.all_plant_cells:
		# 已被吃掉的植物引用可能尚未从格子中清除。
		for cell: PlantCell in row:
			if is_instance_valid(cell.ladder) and not cell.ladder.is_queued_for_deletion():
				_append(data, cell.ladder, Kind.PlacedLadder, 0, cell.ladder.lane)
			if not is_instance_valid(cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]):
				continue
			# 普通层有效植株。
			var plant: Plant000Base = cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]
			if is_instance_valid(plant) and not plant.is_death and not plant.is_queued_for_deletion():
				_append(data, plant, Kind.Plant, plant.plant_type, plant.lane,
						plant.hp_component.curr_hp, plant.hp_component.max_hp, cell.row_col.y, _plant_motion(plant) | _bite_flash(plant))
	# 僵尸只从战斗管理器的存活列表采集，伤害和死亡以该列表为准。
	for zombie: Zombie000Base in _field.zombie_manager.all_zombies_1d:
		if not is_instance_valid(zombie) or zombie.is_death or zombie.is_queued_for_deletion():
			continue
		# 受击顺序由单机组件处理，网络分别记录两类护具。
		var hp := zombie.hp_component as HpComponentZombie
		_append(data, zombie, Kind.Zombie, zombie.zombie_type, zombie.lane, hp.get_all_hp(),
				hp.max_hp + hp.max_hp_armor1 + hp.max_hp_armor2, hp.curr_hp_armor1, _zombie_motion(zombie), hp.curr_hp_armor2)
	# 击中后隐藏的豌豆只剩溅射特效，不再当作飞行物发送。
	for bullet: Node in _field.bullets.get_children():
		if bullet is Bullet000Base and bullet.body.is_visible_in_tree() and not bullet.is_queued_for_deletion():
			_append(data, bullet, Kind.Pea, bullet.bullet_type, -1)
		elif bullet is BulletEffect000Base and bullet.has_meta(EFFECT_KEY) and not bullet.is_queued_for_deletion():
			_append(data, bullet, Kind.Impact, bullet.get_meta(EFFECT_KEY), -1)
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


## [param plant] 的单机受击动画与啃咬声音同时触发，持续扣血本身不应反复闪白。
static func _bite_flash(plant: Plant000Base) -> int:
	var effect := plant.body.hit_tween # 未受击时没有补间。
	return Motion.Bitten if effect != null and effect.is_running() else 0


## 提取 [param plant] 的可见动作。只查询动画与组件，不再次触发技能。
func _plant_motion(plant: Plant000Base) -> int:
	if plant is Plant005PotatoMine:
		return Motion.Skill if plant.is_prepare_end else 0
	if plant is Plant007Chomper:
		return int(plant.is_bite) * Motion.Attack | int(plant.is_chewing) * Motion.Skill
	if plant is Plant018Squash:
		return int(plant.is_attack) * Motion.Attack | int(plant.is_right) * Motion.Changed
	if plant is Plant022Caltrop:
		return Motion.Attack if plant.is_attack else 0
	# 射手共用单次发射动画参数，读动画实际活动状态。
	var attack := plant.get_node_or_null("AttackComponent") as AttackComponentBulletBase
	if attack != null and attack.animation_tree.get("parameters/OneShot/active") == true:
		return Motion.Attack
	return 0


## 返回 [param zombie] 当前的啃食、减速和兵种专属状态，各位可以组合。
func _zombie_motion(zombie: Zombie000Base) -> int:
	# 公共状态不会覆盖兵种技能。
	var flags := int(zombie.is_attack) * Motion.Attack
	if zombie is Zombie001Norm and zombie.walk_status == 2:
		flags |= Motion.WalkAlt
	if not zombie.shadow.visible:
		flags |= Motion.HiddenShadow
	if zombie.influence_speed_factors.get(Character000Base.E_Influence_Speed_Factor.IceDecelerateSpeed, 1.0) < 1.0:
		flags |= Motion.Slow
	if zombie is Zombie004PoleVaulter and zombie.is_jumping:
		flags |= Motion.Skill
	elif zombie is Zombie006Paper and zombie.is_gasp:
		flags |= Motion.Changed
	elif zombie is Zombie022Ladder:
		flags |= int(zombie.is_place_ladder) * Motion.Skill | int(zombie.is_drop_ladder) * Motion.Changed
	elif zombie is Zombie024Gargantuar:
		flags |= int(zombie.is_throw) * Motion.Skill | int(zombie.is_throw_once and not zombie.is_throw) * Motion.Changed
	elif zombie is Zombie025Imp and zombie.is_thrown:
		flags |= Motion.Skill
	return flags


## 将 [param entity] 的 [param kind]、[param type_id]、[param lane] 和位置写入 [param data]。
## 非角色可省略 [param hp]、[param max_hp]、[param armor]、[param action] 和 [param shield]。
func _append(data: PackedInt32Array, entity: Node2D, kind: Kind, type_id: int, lane: int,
		hp: int = 0, max_hp: int = 0, armor: int = 0, action: int = 0, shield: int = 0) -> void:
	var rate := 0 # 僵尸动画倍率或豌豆横向速度。
	var stride := -1 # 只有循环行走状态需要脚步对齐。
	var shadow_y := 0 # 梯子上的身体和地面影子高度不同。
	if entity is BulletLinear000Base:
		rate = roundi(entity.direction.x * entity.speed * PRECISION)
	elif entity is Zombie000Base:
		var tree: AnimationTree = entity.get_node("AnimationTree") # 主机动画已合成随机速度、入场和减速效果。
		rate = roundi(float(tree.get("parameters/TimeScale/scale")) * 1000.0)
		shadow_y = roundi(entity.shadow.position.y * PRECISION)
		var playback := _walk_cycle(tree) # 非行走动作仍按各自状态切换。
		if playback != null:
			stride = roundi(playback.get_current_play_position() * 1000.0)
	data.append_array(PackedInt32Array([_id(entity), kind, type_id, roundi(entity.global_position.x * PRECISION),
			roundi(entity.global_position.y * PRECISION), lane, hp, max_hp, armor, action, shield, rate, stride, shadow_y]))


## 从 [param tree] 读取当前走路循环。普通僵尸的两种步态位于嵌套状态机，技能和攻击返回空。
static func _walk_cycle(tree: AnimationTree) -> AnimationNodeStateMachinePlayback:
	var state := tree.get("parameters/StateMachine/playback") as AnimationNodeStateMachinePlayback # 当前兵种的主状态机。
	if state == null:
		return null
	if state.get_current_node() == &"Walk":
		state = tree.get("parameters/StateMachine/Walk/playback") as AnimationNodeStateMachinePlayback
	if state == null or (state.get_current_node() != &"run" and not String(state.get_current_node()).to_lower().contains("walk")):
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
	var tree: AnimationTree = zombie.get_node("AnimationTree") # 与原版动画走速共用同一参数。
	var rate := data[offset + Slot.RATE] / 1000.0 # 基准速度，零表示冻结。
	var stride := data[offset + Slot.STRIDE] # 房主当前循环毫秒位置。
	var playback := _walk_cycle(tree) # 切换状态时不跨动画比较时间。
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
	_field.plant_views.clear()
	var step := stamp - _stamp # 同一战斗时间可能收到多次操作确认，不重置飞行时间。
	if step > 0.0 or final_frame:
		_interval = clampf(step, 1.0 / 60.0, 0.1 * _match_speed)
		_stamp = stamp
		_age = 0.0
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
		if data[offset + Slot.KIND] == Kind.Plant:
			var column := _field.plant_cell_manager.row_col.y - 1 - data[offset + Slot.ARMOR] # 场景列号转为草坪数组列号。
			var index := Vector2i(data[offset + Slot.LANE], column) # 倭瓜跳跃仍保留原格。
			_field.plant_views[index] = _views[id]
		_targets[id] = target
		_update_view(_views[id], data, offset)
		if final_frame or _views[id].global_position.distance_to(target) > 100.0:
			_views[id].global_position = target
		if data[offset + Slot.KIND] == Kind.Pea:
			_velocity[id] = Vector2(data[offset + Slot.RATE] / PRECISION, 0.0)
		_origins[id] = _views[id].global_position
	# 遍历键副本，安全移除本帧消失的对象。
	for id: int in _views.keys():
		if not _targets.has(id):
			if is_instance_valid(_views[id]):
				_views[id].queue_free()
			_views.erase(id)
			_velocity.erase(id)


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
			# 巨人投出的小鬼仅允许作为场上实体，不在玩家可投放列表里。
			if not LanDefenseRules.ZOMBIES.has(type_id) and type_id != CharacterRegistry.ZombieType.Z025Imp:
				return null
			view = CharacterRegistry.ZombieInfo[type_id][CharacterRegistry.ZombieInfoAttribute.ZombieScenes].instantiate()
		Kind.Sunlight:
			view = SceneRegistry.SUN.instantiate()
		Kind.Mower:
			view = MOWER_SCENE.instantiate()
			view.lane = lane
		Kind.PlacedLadder:
			# 与梯子场景内的精灵偏移和比例保持相同。
			var ladder := Sprite2D.new()
			ladder.texture = LADDER_TEXTURE
			ladder.centered = false
			ladder.scale = Vector2(0.85, 0.85)
			ladder.offset = Vector2(16, -12) / 0.85
			view = ladder
		Kind.Pea, Kind.Impact:
			if type_id not in PEAS:
				return null
			view = _pea_visual(type_id, kind == Kind.Impact)
		_:
			return null
	if view is Character000Base:
		view.character_init_type = Character000Base.E_CharacterInitType.IsShow
		view.lane = lane
		_prepare_animation(view)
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
		view.hp_component.visible = _show_plants if view is Plant000Base else _show_zombies
		if view is Plant000Base:
			var effect := SceneRegistry.PLANT_START_EFFECT.instantiate() as PlantStartEffect # 镜像粒子不播放种植音，避免对手或操作方重复听到。
			effect.play_sound = false
			view.body.add_child(effect)
	elif view is Sun:
		view.get_node("Button").disabled = true
		view.z_index = 4002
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
		var carrier := view.get_child(0) # 去掉碰撞和脚本的临时载体。
		carrier.get_node("BulletEffect").activate_bullet_effect()
		carrier.queue_free()
	return view


## 从 [param type_id] 对应的单机弹丸取飞行图形或 [param impact] 命中特效。
## 在入树前去掉攻击、移动和检测节点，保留原动画、影子及一次性粒子。
static func _pea_visual(type_id: int, impact: bool) -> Node2D:
	var scene: PackedScene = Global.bullet_registry.BulletTypeMap[type_id] # 调用方已限制在豌豆白名单。
	var source := scene.instantiate() as Node2D # 根节点只作图形容器。
	source.set_script(null)
	for child: Node in source.get_children(): # 两种表现分别只保留所需节点。
		if child.name not in ([&"BulletEffect"] if impact else [&"Body", &"BulletShadow"]):
			child.free()
	if not impact:
		return source
	var anchor := Node2D.new() # 与原版子弹容器一样，承接脱离后独立播放的特效。
	anchor.add_child(source)
	return anchor


## 为客机 [param view] 替换动画库。方法轨道可生成豌豆、投出小鬼或引爆植物，
## 展示实例仅播放属性轨道。只复制含方法轨道的动画，绝不修改共享资源。
func _prepare_animation(view: Character000Base) -> void:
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


## 根据 [param data] 中 [param offset] 处的生命值与动作标记校正 [param view]，不调用伤害接口。
func _update_view(view: Node2D, data: PackedInt32Array, offset: int) -> void:
	# 同一整数打包攻击、技能、携带物和减速标记。
	var flags := data[offset + Slot.ACTION]
	var active := (flags & Motion.Attack) != 0 # 攻击或已启动的小推车。
	var skill := (flags & Motion.Skill) != 0 # 兵种或植物专属动作。
	var changed := (flags & Motion.Changed) != 0 # 携带物变化或攻击方向。
	if view is Plant000Base:
		if _show_plants:
			var hp := view.hp_component as HpComponent # 效果仅用于客机的场上植物，手持和预览不显示。
			_health_value(hp.progress_bar_hp, hp.label_hp, data[offset + Slot.HP], hp.max_hp)
		var bitten := (flags & Motion.Bitten) != 0 # 同一次啃咬只播放一次。
		if bitten and not view.get_meta(&"lan_bitten", false):
			view.body.body_light()
		view.set_meta(&"lan_bitten", bitten)
	if view is Zombie000Base:
		var total := data[offset + Slot.HP] # 包含护具，只在真实扣血时播放单机闪白。
		if total < int(view.get_meta(&"lan_hp", total)):
			view.body.body_light()
		view.set_meta(&"lan_hp", total)
		view.is_attack = active
		_match_stride(view, data, offset)
		# 维护头盔和身体受损外观，伤害只由主机快照决定。
		var armor := data[offset + Slot.ARMOR]
		var shield := data[offset + Slot.SHIELD] # 二类护具与头盔分开更新。
		var health := data[offset + Slot.HP] - armor - shield # 扣除两种防具后的本体血量。
		if _show_zombies:
			var hp := view.hp_component as HpComponentZombie # 与房主一样分开显示本体和两类护具。
			_health_value(hp.progress_bar_hp, hp.label_hp, health, hp.max_hp)
			hp.armor_1_control.visible = armor > 0
			hp.armor_2_control.visible = shield > 0
			_health_value(hp.progress_bar_hp_armor_1, hp.label_hp_armor_1, armor, hp.max_hp_armor1)
			_health_value(hp.progress_bar_hp_armor_2, hp.label_hp_armor_2, shield, hp.max_hp_armor2)
		view.hp_stage_change_component.judge_body_change(health)
		view.hp_stage_change_component.judge_body_change_armor(armor, health)
		view.hp_stage_change_component.judge_body_change_armor(shield, health, true, false)
		view.body.set_other_color(BodyCharacter.E_ChangeColors.IceColor, Color(0.5, 1, 1) if flags & Motion.Slow else Color.WHITE)
		if view is Zombie006Paper:
			view.is_gasp = changed
		elif view is Zombie004PoleVaulter:
			view.is_jumping = skill
		elif view is Zombie022Ladder:
			view.is_place_ladder = skill
			view.is_drop_ladder = changed
		elif view is Zombie024Gargantuar:
			view.is_throw = skill
			# 小鬼离开背部后，独立小鬼由另一条实体记录表现。
			for part: Node2D in view.body_imp:
				part.visible = not changed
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
	elif view is Plant022Caltrop:
		view.is_attack = active
	elif view is Plant004WallNut:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant024TallNut:
		view.hp_stage_change_component.judge_body_change(data[offset + Slot.HP])
	elif view is Plant000Base:
		# 仅在攻击上升沿驱动去除方法轨道的视觉动画，不会在客机生成子弹。
		if active and not view.get_meta(&"lan_firing", false):
			# 所有基础射手共用子弹攻击组件。
			var attack := view.get_node_or_null("AttackComponent") as AttackComponentBulletBase
			if attack != null:
				attack.animation_tree.set(attack.attack_para, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		view.set_meta(&"lan_firing", active)
	elif view is LawnMover and active and not view.is_moving:
		view.is_moving = true
		view.animation_player.play("LawnMower_normal")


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
