extends AttackComponentBase
class_name AttackComponentZombieNorm
## 普通僵尸攻击组件；啃咬伤害与动画中的受击闪光相互独立。

## PC原版每4厘秒结算4点，受冰减速时每8厘秒结算4点。
const BiteInterval: float = 0.04
## 单次啃咬伤害（HP）。
const BiteDamage: int = 4

@export_group("每秒伤害值")
## 基础每秒伤害；沿用原场景导出字段名，兼容自定义场景。
@export var init_attack_value_per_min: int = 100

## 当前有效每秒伤害；0 表示暂停啃食。
var curr_attack_value_per_min: float = 100.0
enum E_AttackValueFactor{
	Death, ## 死亡，攻击力置为0
	Speed, ## 冰减速或停滞影响啃食的速率
	PaperDrop, ## 兼容旧自定义脚本的显式攻击倍率
	JacksonEnter, ## 舞王入场时不啃食
}

## 各独立攻击倍率；不包含随机步速及地图外移动加速。
var attack_value_factor: Dictionary[E_AttackValueFactor, float] = {}
## 剩余不足一个啃食周期的游戏秒数；不按渲染或物理帧数取整。
var _bite_elapsed: float = 0.0


func _ready() -> void:
	super()
	curr_attack_value_per_min = init_attack_value_per_min

## [param speed_product] 角色合成行动倍率。仅停滞与冰减速影响普通啃食；
## 出生步速和报纸破损后的动画速度不改变基础伤害。
func owner_update_speed(speed_product: float):
	# 冰减速固定为一半啃食频率；其他正数行动倍率（如出生随机步速）不作用于此时钟。
	var bite_speed: float = owner.influence_speed_factors.get(Character000Base.E_Influence_Speed_Factor.IceDecelerateSpeed, 1.0)
	update_attack_value(bite_speed if speed_product > 0.0 else 0.0, E_AttackValueFactor.Speed)

## [param value] 攻击倍率；[param influence_factor] 该倍率的独立原因。
func update_attack_value(value: float, influence_factor: E_AttackValueFactor):
	attack_value_factor[influence_factor] = value
	# 合成攻击频率，并保留自定义僵尸显式的基础伤害配置。
	var res_product: float = GlobalUtils.get_dic_product(attack_value_factor)
	curr_attack_value_per_min = init_attack_value_per_min * res_product

func _physics_process(delta: float) -> void:
	if not is_enabling or owner.is_death or curr_attack_value_per_min <= 0.0:
		return
	# 用累积游戏时间表示厘秒结算；不同物理帧率不会改变每秒总伤害。
	_bite_elapsed += delta * curr_attack_value_per_min / 100.0
	while _bite_elapsed + 0.000001 >= BiteInterval:
		_bite_elapsed = maxf(_bite_elapsed - BiteInterval, 0.0)
		# 无目标仍经过时钟相位，不积攒伤害；前一口可能已经咬死目标。
		if not is_enabling or owner.is_death or not is_attack_res:
			continue
		# 本次脉冲对应的实际目标，需避免同一物理帧的剩余脉冲击中已死亡实体。
		var target: Character000Base = detect_component.enemy_can_be_attacked
		if is_instance_valid(target) and not target.is_death and not target.is_queued_for_deletion():
			_bite_once(target)

## 结算一次原版4HP啃食脉冲；梯子僵尸在此入口优先搭梯。
## [param target] 本次仍存活的敌方角色。
func _bite_once(target: Character000Base) -> void:
	target.be_zombie_eat(BiteDamage, owner)

## 攻击动画轨道仅负责受击闪光和啃食音效；脑子保留专用扣血规则。
func attack_once():
	if is_instance_valid(detect_component.enemy_can_be_attacked) and not owner.is_death:
		detect_component.enemy_can_be_attacked.be_zombie_eat_once(owner)
		SoundManager.play_character_SFX("Chomp")
	elif is_instance_valid(detect_component.brain):
		detect_component.brain.be_attack_once(25)
		SoundManager.play_character_SFX("Chomp")
