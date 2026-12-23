extends Zombie000Base
class_name Zombie006Paper

@export_group("动画状态")
@export var is_gasp:bool = false

## 初始化正常出战角色信号连接
func ready_norm_signal_connect():
	super()
	hp_component = hp_component as HpComponentZombie
	hp_component.signal_armor2_death.connect(drop_paper)
	# 原版破报加快步态但不增加每秒啃食伤害，勿覆盖冰冻速度槽。

## 报纸掉落
func drop_paper():
	is_gasp = true
	SoundManager.play_character_SFX("Rarrgh")
	SoundManager.play_character_SFX("Rip")
