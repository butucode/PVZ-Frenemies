## 爆炸开始后脱离施放者，允许关卡作为大厅的子场景运行。
extends Node2D
class_name BombEffectBase


## 保留特效的世界位置和原有层级，图鉴等不属于当前战场的节点不迁移。
func activate_bomb_effect() -> void:
	visible = true
	var game := Global.main_game as MainGameManager # 只有当前战场可以接收脱离施放者的特效。
	if is_inside_tree() and is_instance_valid(game) and game.is_ancestor_of(self) and get_parent() != game.bombs:
		reparent(game.bombs, true)
