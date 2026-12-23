extends ResourcePlantCondition
class_name ResourcePlantConditionCobCannon

## 玉米加农炮判定是否可以种植
func judge_special_plants_condition(plant_cell:PlantCell) -> bool:
	if get_preplant_purple(plant_cell, CharacterRegistry.PlantType.P048CobCannon) != null:
		return true
	return false

## 判段是否存在紫卡预种植植物,并且不存在南瓜壳
func _judge_pre_plant(plant_cell:PlantCell) -> bool:
	return is_instance_valid(plant_cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]) \
	and plant_cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm].plant_type == CharacterRegistry.PlantType.P035CornPult \
	and not is_instance_valid(plant_cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Shell])

## 获取当前格子紫卡预种植植物
## 返回预种植植物,若当前植物格子可以种植紫卡,返回预种植紫卡,
func get_preplant_purple(plant_cell:PlantCell, _curr_plant_type:CharacterRegistry.PlantType) ->Plant000Base:
	# 左侧为本体，右侧是前轮；不得把场景反向列号直接当数组索引。
	var neighbor := plant_cell.right_neighbor() # 最右一列没有邻格。
	if is_instance_valid(neighbor) and _judge_pre_plant(plant_cell) and _judge_pre_plant(neighbor):
		return plant_cell.plant_in_cell[CharacterRegistry.PlacePlantInCell.Norm]
	else:
		return null
