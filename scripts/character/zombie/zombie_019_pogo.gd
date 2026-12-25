## 跳跳僵尸：连续弹跳由角色本身驱动，不依赖动画循环边界的回调。
extends Zombie000Base
class_name Zombie019Pogo

## 我是僵尸模式中退出跳跃、开始啃食脑子的位置。
@export var eat_brain_glo_pos_x_in_zombie_mode: float = 50

## 跳跃前方的障碍检测器。
@onready var detect_component_pogo: DetectComponent = $DetectComponentPogo
## 身体校正节点，跳跃只改变视觉高度，不改变脚下碰撞基准。
@onready var body_correct: Node2D = $Body/BodyCorrect

## 原弹跳动画的身体基准坐标；弹跳高度叠加在该位置。
const POGO_BODY_POSITION := Vector2(-42.0, -129.0)
## 大跳落点位于当前障碍中心后方约四分之一格，避免固定速度倍率越过下一株；单位为逻辑像素。
const POGO_LANDING_CLEARANCE := 20.0
## 当前一轮弹跳补间，暂停、减速或失杆时跟随角色状态。
var tween_pogo: Tween
## 单次弹跳的基础游戏秒数。
@export var time_pogo_once_default: float = 0.8
## 当前一轮弹跳时长，保持原有基础数值。
var time_pogo_once: float = time_pogo_once_default
## 原普通弹跳高度（逻辑像素）。
@export var pogo_y_defalut: float = 30
## 当前轮弹跳的高度；大跳时为普通弹跳的两倍。
var pogo_y: float = 30
## 当前角色速度倍率，与移动和攻击的速度变化同步。
var speed_scale_pogo: float = 1
## 对同一障碍的连续小跳次数。
var pogo_time_on_plant := 0
## 当前障碍是否能阻止大跳。
var is_jump_stop := false

@export_group("动画状态")
## 是否还持有弹跳杆。
@export var is_pogo := true
## 是否正在越过障碍的大跳阶段。
var is_big_pogo := false


## 只对真实出战角色启动弹跳；联机客机镜像与选卡展示不参与检测或计时。
func ready_norm():
	super()
	time_pogo_once = time_pogo_once_default
	attack_component.disable_component(ComponentNormBase.E_IsEnableFactor.Character)
	detect_component_pogo.signal_can_attack.connect(pogo_ray_enemy)
	body_correct.position = POGO_BODY_POSITION
	# 等初始化速度与场地检测注册完毕后启动第一轮。
	pogo_start.call_deferred()


## 我是僵尸模式中的脑子需要失杆后才能正常啃食。
## [param _delta] 本帧经过的游戏秒数。
func _process(_delta: float) -> void:
	if character_init_type != E_CharacterInitType.IsNorm or is_death:
		return
	if is_zombie_mode and is_pogo and global_position.x < eat_brain_glo_pos_x_in_zombie_mode:
		loss_iron_item()


## 判断当前检测对象是否仍存活并位于运动方向前方。
func _has_pogo_obstacle() -> bool:
	# 检测器的引用可能在前一帧被铲除或消灭。
	var enemy := detect_component_pogo.enemy_can_be_attacked
	return is_instance_valid(enemy) and not enemy.is_death and not enemy.is_queued_for_deletion() \
			and (enemy.global_position.x - global_position.x) * direction_x_root < 0.0


## 检测到前方障碍时，仅普通小跳阶段停住水平移动。
func pogo_ray_enemy():
	if is_pogo and not is_big_pogo and _has_pogo_obstacle():
		move_component.update_only_move_speed(0)


## 初始化出战角色的速度及死亡监听。
func ready_norm_signal_connect():
	super()
	hp_component.signal_hp_component_death.connect(loss_iron_item)
	signal_update_speed.connect(_on_update_speed)


## 丢失弹跳杆后停止循环、恢复正常步行和啃食。死亡时不重新启用战斗行为。
func loss_iron_item():
	super()
	if not is_pogo:
		return
	is_pogo = false
	is_big_pogo = false
	if tween_pogo != null:
		tween_pogo.kill()
		tween_pogo = null
	if is_death:
		return
	move_component.update_move_mode(MoveComponent.E_MoveMode.Ground)
	move_component.update_only_move_speed(1)
	detect_component_pogo.disable_component(ComponentNormBase.E_IsEnableFactor.Character)
	attack_component.enable_component(ComponentNormBase.E_IsEnableFactor.Character)


## 开始下一轮弹跳。小跳两次后尝试大跳；高坚果阻挡时直接失杆。
## 补间完成后驱动下一轮，而不是依赖动画播放器在第零帧重复触发方法轨道。
func pogo_start():
	if character_init_type != E_CharacterInitType.IsNorm or not is_pogo or is_death or not is_inside_tree():
		return
	is_big_pogo = false
	var jump_from := global_position.x # 大跳开始时的权威横坐标；普通弹跳仍由原移动组件行走。
	var jump_to := jump_from # 只越过当前检测到的一个障碍，非固定速度乘时长。
	if _has_pogo_obstacle():
		pogo_time_on_plant += 1
		if pogo_time_on_plant > 2:
			pogo_time_on_plant = 0
			if is_jump_stop:
				loss_iron_item()
				return
			is_big_pogo = true
			# 大跳由与竖直弹跳相同的时钟推进，减速只延长耗时而不改变落点。
			jump_to = detect_component_pogo.enemy_can_be_attacked.global_position.x - direction_x_root * POGO_LANDING_CLEARANCE
			move_component.update_only_move_speed(0)
			pogo_y = pogo_y_defalut * 2
		else:
			move_component.update_only_move_speed(0)
			pogo_y = pogo_y_defalut
	else:
		pogo_time_on_plant = 0
		is_jump_stop = false
		move_component.update_only_move_speed(1)
		pogo_y = pogo_y_defalut

	SoundManager.play_character_SFX(&"pogo_zombie")
	body_correct.position = POGO_BODY_POSITION
	tween_pogo = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_BOUND)
	tween_pogo.set_speed_scale(speed_scale_pogo)
	tween_pogo.tween_method(_pogo_step.bind(jump_from, jump_to), 0.0, 1.0, time_pogo_once)
	tween_pogo.tween_callback(pogo_start)


## 按 [param progress] 当前弹跳进度（0至1）更新实际身体高度；大跳同步从 [param jump_from] 移动至 [param jump_to]。[br]
## 保留原上升40%、下降60%的节奏，并沿用移动组件的屋顶斜面校正；客机不执行此补间。
func _pogo_step(progress: float, jump_from: float, jump_to: float) -> void:
	var lift := progress / 0.4 if progress <= 0.4 else (1.0 - progress) / 0.6 # 原弹跳的相对高度。
	body_correct.position.y = POGO_BODY_POSITION.y - pogo_y * lift
	if is_big_pogo:
		var next_x := lerpf(jump_from, jump_to, progress) # 同一次跳跃精确到达指定落点，不因帧率或冰减速超越目标。
		var move_x := global_position.x - next_x # 与正常速度移动组件一致的横向位移符号。
		global_position.x = next_x
		move_component.move_y_correct(move_x)


## 更新 [param speed_factor_product] 后同步修改弹跳补间速度；零倍率含冻结、停滞。
func _on_update_speed(speed_factor_product: float):
	speed_scale_pogo = speed_factor_product
	if tween_pogo != null and tween_pogo.is_valid():
		tween_pogo.set_speed_scale(speed_scale_pogo)


## 高坚果 [param _plant] 阻止当前越过障碍的尝试。
func jump_be_stop(_plant: Plant000Base):
	is_jump_stop = true


## 持杆弹跳状态只受冰减速，不因寒冰菇冻结或扣血。
func is_ice_slow_only() -> bool:
	return is_pogo


## 失去弹跳杆前不受黄油定身，失去后恢复普通状态。
func is_butter_immune() -> bool:
	return is_pogo
