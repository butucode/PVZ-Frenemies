extends Zombie000Base
class_name Zombie014Bobsled

@onready var zombie_bobsled_1: Sprite2D = $ZombieBobsled1
## 雪橇驶离冰道后，按游戏厘秒自损而非按物理帧结算。
var _off_ice_elapsed: float = 0.0

@onready var all_zombie_bobsled_single_body :Array[BodyCharacter]= [
	$Body,
	$Body2,
	$Body3,
	$Body4
]
@onready var all_anim_player:Array[AnimationPlayer] = [
	$Body/AnimationPlayer,
	$Body2/AnimationPlayer,
	$Body3/AnimationPlayer,
	$Body4/AnimationPlayer,
]

func ready_norm():
	super()
	_play_anim("Zombie_bobsled_push")
	await get_tree().create_timer(4.0, false).timeout
	if is_death or is_queued_for_deletion():
		return
	_play_anim("Zombie_bobsled_jump")
	move_component.update_move_mode(MoveComponent.E_MoveMode.Speed)

## 初始化展示角色
func ready_show():
	super()
	_play_anim("Zombie_bobsled_idle")

## 播放动画
func _play_anim(anim_name:StringName):
	for anim_player in all_anim_player:
		anim_player.play(anim_name)

## 原版在冰道外每厘秒自损6HP；展示角色不实际掉血。保持已有车体/冰道坐标关系。
func _physics_process(delta: float) -> void:
	if character_init_type != Character000Base.E_CharacterInitType.IsNorm or is_death:
		return
	# 当前雪橇是否仍处于可滑行的冰道。
	var is_in_road: bool = false
	for ice_road: IceRoad in Global.main_game.zombie_manager.all_ice_roads[lane]:
		if is_instance_valid(ice_road) and ice_road.left_x < global_position.x - 50:
			is_in_road = true
			break
	if is_in_road:
		_off_ice_elapsed = 0.0
		return
	_off_ice_elapsed += delta
	while _off_ice_elapsed + 0.000001 >= 0.01 and not is_death:
		_off_ice_elapsed = maxf(_off_ice_elapsed - 0.01, 0.0)
		hp_component.Hp_loss(6, BulletRegistry.AttackMode.Real, true, false)


## 角色死亡
func character_death():
	super()
	for zombie_bobsled_single_body in all_zombie_bobsled_single_body:
		zombie_bobsled_single_body.visible = false
	await get_tree().create_timer(1, false).timeout
	var tween :Tween= create_tween()
	tween.tween_property(zombie_bobsled_1, "modulate:a", 0, 1)
	tween.tween_callback(queue_free)

## 亡语
func death_language():
	if is_can_death_language:
		var zombie_row:ZombieRow = get_parent()
		# 破车瞬间余伤只转给最前方一名普通队员，其他三人满血。
		var residue: int = hp_component.last_body_overflow
		# 按车身世界坐标确定队员的行进前端，兼顾魅惑方向。
		var front_body: BodyCharacter = all_zombie_bobsled_single_body[0]
		for sub_zombie_body: BodyCharacter in all_zombie_bobsled_single_body:
			if sub_zombie_body.global_position.x * direction_x_root < front_body.global_position.x * direction_x_root:
				front_body = sub_zombie_body
		# 先完整记录散队信息，稍后待管理器完成车体死亡回调后再生成四名队员。
		var members: Array[Vector2] = []
		var front_index: int = -1
		for sub_zombie_body: BodyCharacter in all_zombie_bobsled_single_body:
			if sub_zombie_body == front_body:
				front_index = members.size()
			members.append(Vector2(sub_zombie_body.global_position.x, zombie_row.zombie_create_position.global_position.y))
		_spawn_members.call_deferred(zombie_row, members, front_index, residue)


## 生成普通队员后再结算余伤，避免入树前死亡而遗漏管理器的统计和信号。
## [param zombie_row] 车体原行；[param members] 四名队员位置；[param front_index] 首人下标；[param residue] 余伤HP。
func _spawn_members(zombie_row: ZombieRow, members: Array[Vector2], front_index: int, residue: int) -> void:
	if not is_instance_valid(zombie_row) or not is_instance_valid(Global.main_game) or is_queued_for_deletion():
		return
	# 新队员必须沿用车体的刷新归属及波次。
	var zombie_init_para: Dictionary = {
		Zombie000Base.E_ZInitAttr.CharacterInitType: Character000Base.E_CharacterInitType.IsNorm,
		Zombie000Base.E_ZInitAttr.Lane: lane,
		Zombie000Base.E_ZInitAttr.CurrWave: curr_wave,
		Zombie000Base.E_ZInitAttr.ParticipatesNaturalRefresh: participates_natural_refresh,
	}
	for member_index: int in range(members.size()):
		# 通过正式生成入口登记队员，保证死亡与自然刷新都能正确扣数。
		var member: Zombie000Base = Global.main_game.zombie_manager.create_norm_zombie(
			CharacterRegistry.ZombieType.Z1001BobsledSingle, zombie_row, zombie_init_para.duplicate(), members[member_index])
		if member_index == front_index and residue > 0 and is_instance_valid(member):
			member.hp_component.Hp_loss(residue, BulletRegistry.AttackMode.Real, true, false)

## 调整雪橇车和僵尸的显示顺序
func update_bobsled_order():
	move_child(zombie_bobsled_1, -1)

	for zombie_bobsled_single_body in all_zombie_bobsled_single_body:
		var tween :Tween= create_tween()
		tween.tween_property(zombie_bobsled_single_body, ^"position:y", zombie_bobsled_single_body.position.y-10, 1)

## 装有四位队员的雪橇不受冰减速、寒冰菇冻结或黄油定身（直接子弹伤害仍有效）。
func is_ice_immune() -> bool:
	return true


## 整辆雪橇抵抗黄油定身；雪橇散架后的普通队员使用独立普通场景。
func is_butter_immune() -> bool:
	return true
