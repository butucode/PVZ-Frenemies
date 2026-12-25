extends ComponentNormBase
class_name MagnetComponent

## 当前持有铁器容器
@export var curr_iron_container: Node2D
@onready var attack_cd_timer: SpeedTimer = $AttackCdTimer
@onready var area_2d: Area2D = $Area2D

## 吸附铁器后恢复至可再次吸附的基础游戏秒数。
@export var attack_cd:float = 15

## 当前持有铁器
var curr_iron : Node2D
## 是否已攻击
var is_attack_cd:=false

## 开始攻击
signal signal_attack_start
## 攻击完毕(冷却完成)
signal signal_attack_cd_end

func _ready() -> void:
	super()
	# 基础冷却与倍率分开，防止多次速度变化累计缩放周期。
	attack_cd_timer.base_wait_time = attack_cd
	owner_update_speed(GlobalUtils.get_dic_product(owner.influence_speed_factors))

## 启用组件
func enable_component(is_enable_factor:E_IsEnableFactor):
	super(is_enable_factor)
	if is_enabling:
		for area in area_2d.get_overlapping_areas():
			_on_area_2d_area_entered(area)

## 磁力菇从 [param source] 吸取 [param iron_node]；复制真实铁器并保留来源种类与损伤阶段，供联机只读表现。
func attack_once(iron_node:IronNode, source:Node2D):
	SoundManager.play_character_SFX("magnetshroom")

	is_attack_cd = true
	signal_attack_start.emit()

	iron_node.preprocessing_be_magnet()

	## 创建一个新铁器，避免原始铁器动画控制
	var ori_iron_global_position = iron_node.global_position
	var new_iron_node = iron_node.duplicate()
	# 保存原生铁器的美术身份；不更改吸铁计时、碰撞或普通单机行为。
	var source_type: int = source.zombie_type if source is Zombie000Base else 0 # 0为已放置的梯子。
	var armor_stage := -1 # -1表示完整防具或非耐久型铁器。
	if source is Zombie000Base:
		if source.iron_type == Zombie000Base.IronType.IronArmor1:
			armor_stage = source.hp_stage_change_component.curr_hp_armor1_stage
		elif source.iron_type == Zombie000Base.IronType.IronArmor2:
			armor_stage = source.hp_stage_change_component.curr_hp_armor2_stage
	new_iron_node.set_meta(&"magnet_source_type", source_type)
	new_iron_node.set_meta(&"magnet_armor_stage", armor_stage)
	curr_iron_container.add_child(new_iron_node)
	new_iron_node.global_position = ori_iron_global_position

	new_iron_node.visible = true
	curr_iron = new_iron_node
	var tween = get_tree().create_tween()
	tween.tween_property(new_iron_node, "position", Vector2.ZERO, 0.5)

	attack_cd_timer.start_scaled()

## 消化铁器完成
func _on_attack_cd_timer_timeout() -> void:
	signal_attack_cd_end.emit()
	is_attack_cd = false
	# 清除句柄与释放铁器属于同一次消化操作；下次攻击即使没有目标也绝不保留已释放引用。
	if is_instance_valid(curr_iron):
		curr_iron.queue_free()
	curr_iron = null
	for area in area_2d.get_overlapping_areas():
		_on_area_2d_area_entered(area)

## 有僵尸进入到吸铁范围内
func _on_area_2d_area_entered(area: Area2D) -> void:
	## 禁用组件\冷却中
	if not is_enabling or is_attack_cd:
		return
	var area_owner = area.owner
	if area_owner is Zombie000Base:
		## 如果没有铁器
		if area_owner.iron_type == Zombie000Base.IronType.Null:
			return
		else:
			## 僵尸身上的铁器节点
			var iron_node:IronNode = area_owner.iron_node
			if iron_node.is_be_magnet:
				return
			else:
				iron_node.is_be_magnet = true
				attack_once(iron_node, area_owner)
				## 僵尸调用被删除铁器函数
				area_owner.be_magnet_iron()

	elif area_owner is Ladder:
		## 梯子身上的铁器节点
		var iron_node:IronNode = area_owner.iron_node
		if iron_node.is_be_magnet:
			return
		else:
			iron_node.is_be_magnet = true
		attack_once(iron_node, area_owner)
		area_owner.ladder_death()


## 只同步倍率，冷却进度和零速暂停由 SpeedTimer 维护。
func owner_update_speed(speed_product:float):
	attack_cd_timer.set_speed_scale(speed_product)
