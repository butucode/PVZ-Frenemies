extends AttackComponentBase
## 发射子弹攻击行为基础组件
class_name AttackComponentBulletBase

@onready var animation_tree: AnimationTree = $"../AnimationTree"
## 冷却时间计时器
@onready var bullet_attack_cd_timer: SpeedTimer = $BulletAttackCdTimer

## 用检测组件对应的值赋值，仙人掌会修改值更新子弹属性
## 当前发射子弹可以攻击的敌人状态
##("1 正常", "2 悬浮", "4 地刺", "8 低矮")
var can_attack_plant_status:int = 1
##("1 正常", "2 跳跃", "4 水下", "8 空中", "16 地下")
var can_attack_zombie_status:int = 1
## 是否使用行属性进行攻击判断
var is_lane:=true

## 攻击参数,动画攻击一次的参数
@export var attack_para:StringName= &"parameters/OneShot/request"
### TODO:子弹攻击伤害(为正数时可以给子弹赋值,默认为子弹攻击力)
#@export var attack_value_bullet:int = -1
## 射击周期最大值（正常倍率下的游戏秒数）。
@export var attack_cd:float = 1.5
## 每轮独立随机缩短的时间范围（秒）；原版射手、投手均为最多0.14秒。设为0可维持固定间隔。
@export_range(0.0, 1.0, 0.01, "or_greater") var attack_cd_random_span:float = 0.14
## 投篮车用独立固定周期，不随正数行动倍率变化；其他射手保持自身变速时钟。
@export var attack_cd_follows_motion_speed: bool = true
## 攻击子弹类型
@export var attack_bullet_type:BulletRegistry.BulletType = BulletRegistry.BulletType.Bullet001Pea
## 子弹生产位置
@export var markers_2d_bullet: Array[Marker2D]
@export_group("发射子弹音效")
## 攻击音效名字（发射子弹）
@export var attack_sfx:StringName = &"Throw"

## 发射一次子弹信号
signal signal_shoot_bullet

## 主游戏场景子弹父节点
var bullets: Node2D
func _ready() -> void:
	super()
	# 基础周期不含倍率；同步已有速度因素，避免等待下一次速度信号才生效。
	bullet_attack_cd_timer.base_wait_time = attack_cd
	# 每轮重新抽取基础周期，而不是由原生循环重复上一次值。
	bullet_attack_cd_timer.one_shot = true
	owner_update_speed(GlobalUtils.get_dic_product(owner.influence_speed_factors))
	if is_instance_valid(Global.main_game):
		bullets = Global.main_game.bullets
	## 用检测组件对应的值赋值，仙人掌会修改值更新子弹属性
	can_attack_plant_status = detect_component.can_attack_plant_status
	##("1 正常", "2 跳跃", "4 水下", "8 空中", "16 地下")
	can_attack_zombie_status = detect_component.can_attack_zombie_status
	## 是否使用行属性进行攻击判断
	is_lane = detect_component.is_lane
	# 原版植物触发时钟自种植起循环；无敌人时只跳过发射，并不重置时钟相位。
	if _can_tick_without_target():
		_start_clock()


## SpeedTimer 保留当前进度并处理零速，调用方不再换算剩余时间或修改 paused。
func owner_update_speed(speed_product:float):
	bullet_attack_cd_timer.set_speed_scale(speed_product if attack_cd_follows_motion_speed else (1.0 if speed_product > 0.0 else 0.0))

## 植物正常出战且组件未禁用时，攻击触发时钟无需等目标进入范围即可运行。
## 僵尸投手继续沿用既有索敌后计时规则，保持两类角色的平衡互不干扰。
func _can_tick_without_target() -> bool:
	return owner is Plant000Base and owner.character_init_type == Character000Base.E_CharacterInitType.IsNorm and is_enabling


## 以随机初始相位启动触发时钟；原版植物首轮范围0至最大周期，僵尸保持旧首轮短等待。
func _start_clock() -> void:
	if not is_enabling or not bullet_attack_cd_timer.is_stopped():
		return
	# 正常出战植物以厘秒整数抽样初始相位；僵尸仍用原有0至三分之一周期。
	var initial_delay: float = randi_range(0, maxi(roundi(attack_cd * 100.0), 0)) * 0.01 if _can_tick_without_target() else randf_range(0.0, attack_cd / 3.0)
	# 投篮车的第一轮以索敌和投掷动画开始为准，不叠加植物随机相位。
	if not attack_cd_follows_motion_speed:
		initial_delay = 0.001
	bullet_attack_cd_timer.start_scaled(maxf(initial_delay, 0.001))


## 开始攻击。已有正常运行的触发时钟时不重新抽取首发时间。
func attack_start():
	super()
	_start_clock()


## 结束攻击。植物无攻击目标时继续计时；睡眠、死亡等禁用会停止时钟。
func attack_end():
	super()
	if _can_tick_without_target():
		_start_clock()
	else:
		bullet_attack_cd_timer.stop()
	set_cancel_attack()


## 抽取下一次独立触发周期（游戏秒）；原版范围按厘秒离散，兼容小于一厘秒的自定义配置。
func _next_attack_interval() -> float:
	# 本轮周期上限、下限都要求为正数。
	var upper: float = maxf(attack_cd, 0.001)
	var lower: float = maxf(upper - attack_cd_random_span, 0.001)
	if is_equal_approx(lower, upper):
		return upper
	# 整厘秒的取值区间（1cs=0.01s），与原版1.36—1.50、2.86—3.00等分布一致。
	var first_cs: int = ceili(lower * 100.0 - 0.00001)
	var last_cs: int = floori(upper * 100.0 + 0.00001)
	return randi_range(first_cs,last_cs) * 0.01 if first_cs <= last_cs else randf_range(lower,upper)


## 当前一次触发时钟到期：重抽下一周期，并仅在可攻击时发射。
func _on_bullet_attack_cd_timer_timeout() -> void:
	if not is_enabling or (not is_attack_res and not _can_tick_without_target()):
		return
	bullet_attack_cd_timer.start_scaled(_next_attack_interval())
	if is_attack_res:
		_trigger_attack()

## 交由具体攻击子类选择攻击动作；每轮随机周期已由公共入口重新启动。
func _trigger_attack() -> void:
	animation_tree.set(attack_para, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

func set_cancel_attack():
	#animation_tree.set(attack_para, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
	pass

## 发射子弹（动画调用）
func _shoot_bullet():
	signal_shoot_bullet.emit()
	for i in range(markers_2d_bullet.size()):
		var bullet:Bullet000Base = Global.bullet_registry.get_bullet_scenes(attack_bullet_type).instantiate()
		var bullet_paras = get_bullet_paras(markers_2d_bullet[i].global_position, detect_component.ray_area_direction[i])
		#print(bullet_paras)
		bullet.init_bullet(bullet_paras)
		bullets.add_child(bullet)
		play_throw_sfx()


func get_bullet_paras(marker_2d_bullet_glo_pos:Vector2, ray_direction:Vector2) -> Dictionary[Bullet000NormBase.E_InitParasAttr,Variant]:
	return {
		Bullet000NormBase.E_InitParasAttr.IsActivateLane : is_lane,
		Bullet000NormBase.E_InitParasAttr.BulletLane : owner.lane,
		Bullet000NormBase.E_InitParasAttr.Position : bullets.to_local(marker_2d_bullet_glo_pos),
		Bullet000NormBase.E_InitParasAttr.Direction : ray_direction,
		Bullet000NormBase.E_InitParasAttr.CanAttackPlantState : can_attack_plant_status,
		Bullet000NormBase.E_InitParasAttr.CanAttackZombieState : can_attack_zombie_status,
	}


func play_throw_sfx():
	## 播放音效
	SoundManager.play_character_SFX(attack_sfx)
