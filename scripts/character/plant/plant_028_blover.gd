extends Plant000Base
class_name Plant028Blover

## 吹风生效之后仍保留的时间（游戏秒）。
@export var blover_time:float = 2.0

## 每株只吹散一次；动画回调与受啃食提前生效共用。
var is_blow_away_once:=false

## 正常种植后半秒吹风；动画事件也调用同一入口。
func ready_norm():
	super()
	await get_tree().create_timer(0.5, false).timeout
	if not is_death and not is_queued_for_deletion():
		blow_away_fog()


## [param _attack_value] 普通啃食伤害；三叶草免疫，提前吹风而不是掉血。[br]
## [param _attack_zombie] 发起啃食的僵尸。
func be_zombie_eat(_attack_value:int, _attack_zombie:Zombie000Base):
	blow_away_fog()


## 短命一次性植物在吹风期间免受碾压。
func be_flattened():
	pass


## 吹散浓雾及飞行气球；已经生效后等待2秒才消失。
func blow_away_fog():
	if is_blow_away_once or is_death or is_queued_for_deletion():
		return
	is_blow_away_once = true
	if is_instance_valid(Global.main_game.background_manager.fog):
		Global.main_game.background_manager.fog.be_flow_away()

	EventBus.push_event("blover_blow_away_in_sky_zombie")
	await get_tree().create_timer(blover_time, false).timeout
	if not is_death and not is_queued_for_deletion():
		hp_component.Hp_loss_death()

