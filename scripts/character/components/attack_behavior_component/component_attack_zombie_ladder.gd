extends AttackComponentZombieNorm
class_name AttackComponentZombieLadder

## 是否可以搭梯子
var is_can_ladder:=true
## 发射搭梯子信号
signal signal_ladder(plant:Plant000Base)

## 共享普通僵尸的啃食时钟；持梯时只在有效植物上转入搭梯动画。
## [param target] 当前啃食目标。
func _bite_once(target: Character000Base) -> void:
	if is_can_ladder:
		# 目标格可能含南瓜壳或高坚果，沿用已有搭梯判定。
		var plant_ladder: Plant000Base = get_plant_can_ladder(target)
		if is_instance_valid(plant_ladder):
			is_can_ladder = false
			signal_ladder.emit(plant_ladder)
			return
	super._bite_once(target)


## 判断是否可以给敌人挂梯子
func get_plant_can_ladder(enemy:Character000Base) -> Plant000Base:
	if enemy is Plant000Base:
		## 挂载梯子的植物
		var plant_ladder:Plant000Base= enemy.plant_cell.get_plant_ladder()
		if is_instance_valid(plant_ladder):
			return plant_ladder

	return null
