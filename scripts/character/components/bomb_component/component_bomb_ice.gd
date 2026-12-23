extends BombComponentBase
class_name BombComponentIce

@onready var bomb_effect: BombEffectBase = $BombEffect

## 未减速普通僵尸的最大冻结时长（游戏秒）；实际按目标状态抽取。
@export var time_ice:float = 6
## 达到最大冻结时长时的剩余减速秒数；实际与冻结合计20秒。
@export var time_decelerate: float = 14

## 爆炸特效
func _start_bomb_fx():
	bomb_effect.activate_bomb_effect()

## 爆炸冰冻所有敌人
func _bomb_all_enemy():
	EventBus.push_event("ice_all_zombie", [time_ice, time_decelerate])
