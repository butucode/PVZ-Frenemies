extends MainGameSubManager
class_name DropItemManager
## 掉落道具管理器, 管理掉落金币、花盆
## 主游戏场景和花园场景使用

@onready var dim_garden_plant: DIM_GardenPlant = $DIM_GardenPlant
@onready var dim_coin: DIM_Coin = $DIM_Coin


func _ready() -> void:
	EventBus.subscribe("gold_magnet_attract_once", gold_magnet_attract_once)

func init_manager() -> void:
	pass

## [param target_pos] 吸金磁的世界坐标；每轮至多吸取五枚尚未收集的硬币或钻石。
func gold_magnet_attract_once(target_pos:Vector2):
	# 已启动收集的硬币不能占用本轮名额。
	var attracted: int = 0
	# 当前仍在场的掉落物，以其生成顺序遍历。
	for c in dim_coin.all_drop_coin_parent.get_children():
		if c is Coin and not c.is_get and not c.is_queued_for_deletion():
			c.be_attract_gold_magnet(target_pos)
			attracted += 1
			if attracted == 5:
				break


