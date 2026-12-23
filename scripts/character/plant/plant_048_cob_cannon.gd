extends Plant000Base
class_name Plant048CobCannon

## 前轮的植物格子
var plant_cell_next:PlantCell

## 加农炮子弹,设置其明暗交替
@onready var cob_cannon_cob: Sprite2D = $Body/BodyCorrect/CobCannon_cob
@onready var area_2d_mouse: Area2D = $Body/Area2DMouse

## 瞄准准星
@onready var cob_cannon_target: CobCannonTarget = $CobCannonTarget
## 子弹位置
@onready var marker_2d_bullet: Marker2D = $Body/BodyCorrect/Marker2DBullet

## 目标位置
var attack_target_global_pos:Vector2

## 发射到再次可用的基础充能总时长（秒），含装填动画。
@export var charge_cd:float = 34.75
## 初次种植到可发射的基础游戏秒数。
@export var first_charge_cd:float = 6.25
## 当前资源 CobCannon_charge 的装填时间；独立计时只负责动画前的等待。
const CHARGE_ANIMATION_SECONDS: float = 1.16667
## 一次装填前等待计时器，始终使用正常倍率下的游戏秒数。
var charge_cd_timer:SpeedTimer
## 独立的总充能计时器，防止动画混合/帧边界提前允许发射。
var charge_ready_timer:SpeedTimer
## 当前装填动画是否已经走完；只有它与总计时均完成才允许手动发射。
var _charge_animation_finished: bool = false

@export_group("动画状态")
## 是否有子弹
@export var is_bullet:= true
## 是否攻击
@export var is_attack:= false
## 是否充能
@export var is_charge := false

func ready_norm():
	super()
	cob_cannon_bright_dark()

	## 玉米加农炮种植时删除前轮的植物格子的玉米投手,同时更新前轮的植物格子的数据
	plant_cell_next = plant_cell.right_neighbor()
	if not is_instance_valid(plant_cell_next):
		return
	if is_instance_valid(plant_cell_next.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]):
		plant_cell_next.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm].character_death_disappear()
	plant_cell_next.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm] = self
	signal_character_death.connect(plant_cell_next.one_plant_free.bind(self))


	charge_cd_timer = SpeedTimer.new()
	charge_cd_timer.one_shot = true
	charge_cd_timer.autostart = false
	add_child(charge_cd_timer)
	charge_ready_timer = SpeedTimer.new()
	charge_ready_timer.one_shot = true
	charge_ready_timer.autostart = false
	add_child(charge_ready_timer)
	# 初始种植先进入空仓状态，展示/花园版本不经过 ready_norm。
	is_bullet = false
	is_charge = false
	# 战斗动画状态机由空仓等待开始，不播放发射动画。
	var playback: AnimationNodeStateMachinePlayback = $AnimationTree.get("parameters/StateMachine/playback")
	playback.start(&"CobCannon_unarmed_idle")
	charge_cd_timer.timeout.connect(_on_charge_cd_timer_timeout)
	charge_ready_timer.timeout.connect(_try_mark_charged)
	signal_update_speed.connect(charge_cd_timer.set_speed_scale)
	signal_update_speed.connect(charge_ready_timer.set_speed_scale)
	# 进入战场时两套计时器使用同一角色速度，避免视觉与可发射时间漂移。
	var speed_product: float = GlobalUtils.get_dic_product(influence_speed_factors)
	charge_cd_timer.set_speed_scale(speed_product)
	charge_ready_timer.set_speed_scale(speed_product)
	_begin_charge_wait(first_charge_cd)

	# 联机瞄准统一经过房主命令，不启用单机直接输入。
	area_2d_mouse.visible = not Global.main_game.has_method(&"fire_cannon")
	if Global.main_game.has_method(&"fire_cannon"):
		area_2d_mouse.input_pickable = false
	print("创建加农炮")
	print("加农炮位置:", row_col)

func cob_cannon_bright_dark():
	# 你希望变到的 “暗” 颜色或透明度
	var bright_modulate: Color = Color(1.5, 1.5, 1.5)
	var dark_modulate: Color = Color(0.6, 0.6, 0.6)

	var tween: Tween
	# 创建并添加 Tween
	tween = create_tween()
	# 设置循环播放（往返）
	tween.set_loops()
	# Tween 属性：从 bright_modulate 到 dark_modulate，用时 1 秒
	tween.tween_property(cob_cannon_cob, "modulate", dark_modulate, 0.5)
	# 然后从 dark_modulate 回到 bright_modulate，用时 1 秒
	tween.tween_property(cob_cannon_cob, "modulate", bright_modulate, 0.5)


## [param total_seconds] 从现在到可使用的总游戏秒数，扣除装填动画自身所占时间。
func _begin_charge_wait(total_seconds: float) -> void:
	_charge_animation_finished = false
	charge_ready_timer.start_scaled(total_seconds)
	charge_cd_timer.start_scaled(maxf(total_seconds - CHARGE_ANIMATION_SECONDS, 0.001))


## 等待计时后启动装填动画；充能完成回调才允许再次点击。
func _on_charge_cd_timer_timeout():
	is_charge = true

## 初始化正常出战角色信号连接
func ready_norm_signal_connect():
	super()
	cob_cannon_target.signal_cannon_fire.connect(attack_start)

## [param target_global_pos] 本次炮击的世界坐标；未装填时忽略请求。
func attack_start(target_global_pos:Vector2):
	if not is_bullet:
		return
	self.attack_target_global_pos = target_global_pos
	is_bullet = false
	is_attack = true
	is_charge = false
	_begin_charge_wait(charge_cd)

## 发射子弹
func shoot_bullet():
	is_attack = false

	var bullet_cob_cannon :Bullet016CobCannon =  Global.bullet_registry.get_bullet_scenes(BulletRegistry.BulletType.Bullet016CobCannon).instantiate()
	bullet_cob_cannon.init_cannon(attack_target_global_pos)
	Global.main_game.bullets.add_child(bullet_cob_cannon)
	bullet_cob_cannon.global_position = marker_2d_bullet.global_position

	SoundManager.play_character_SFX("coblaunch")

## 充能动画结束；视觉动作完成不代表总充能时长已经满足。
func charge_end():
	_charge_animation_finished = true
	is_charge = false
	_try_mark_charged()


## 动画与总时长均满足时才开放下一次瞄准；未入战的展示植物没有计时器。
func _try_mark_charged() -> void:
	if _charge_animation_finished and is_instance_valid(charge_ready_timer) and charge_ready_timer.is_stopped():
		is_bullet = true

#region 鼠标交互
func _on_area_2d_mouse_entered() -> void:
	if is_bullet:
		body.body_light_and_dark()


func _on_area_2d_mouse_exited() -> void:
	body.body_light_and_dark_end()


@warning_ignore("unused_parameter")
func _on_area_2d_input_event(viewport: Node, event: InputEvent, shape_idx: int) -> void:
	## 有子弹时左键点击,准备发射
	if not Global.main_game.has_method(&"fire_cannon") and is_bullet and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		cob_cannon_target.activate_it()
#endregion
