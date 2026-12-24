## 房间可选的对战规则模板。由主机为每局创建独立实例，模板不保存玩家或战斗进度。
@abstract
extends Resource
class_name BattleModeConfig

## 供房间界面显示的模式名称，可随配置调整，不作为模式标识。
@export var display_name: String


## 返回模式的稳定标识。不同规则实现使用不同标识，同一模式的平衡参数可以不同。
@abstract func get_mode_id() -> StringName


## 返回本地战场场景路径。大厅保留连接并挂载该场景，路径不从网络读取。
@abstract func get_battle_scene_path() -> String


## 返回已通过 [method validate] 的玩法参数，用于入房时逐字节比较两端规则。
## 只包含决定对战行为的有序数据，不包含本地路径、资源实例或界面文案。
@abstract func get_room_rules() -> PackedByteArray


## 返回此模式的本地玩法说明；空字典表示尚无说明。不参与规则握手，子类按需要覆盖。
func get_rulebook() -> Dictionary:
	return {}


## 返回配置中的全部问题；空数组表示可以创建对局。子类应保留公共检查。
func validate() -> PackedStringArray:
	# 收集可在创建房间前一次展示的配置错误。
	var errors := PackedStringArray()
	if get_mode_id().is_empty():
		errors.append("对战模式标识不能为空。")
	if display_name.strip_edges().is_empty():
		errors.append("对战模式名称不能为空。")
	return errors


## 为房间中的 [param first_player_id] 和 [param second_player_id] 创建一局对战。[br]
## 仅主机调用；两个编号须为不同的正整数。编号或配置无效时报错并返回 null。
func create_match(first_player_id: int, second_player_id: int) -> BattleModeBase:
	if first_player_id <= 0 or second_player_id <= 0 or first_player_id == second_player_id:
		push_error("双人对战需要两个不同的正整数玩家编号。")
		return null
	# 在分配阵营前拒绝不完整的规则，避免双方拿到无法开战的卡池。
	var errors := validate()
	if not errors.is_empty():
		push_error("对战配置无效：\n" + "\n".join(errors))
		return null
	# 连同数组中的外部子资源一起复制，编辑模板或开始下一局都不会更改本局规则。
	var snapshot := duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as BattleModeConfig
	return snapshot._create_mode(first_player_id, second_player_id)


## 在本局配置副本上为 [param first_player_id] 和 [param second_player_id] 分配阵营并返回模式实例。
@abstract func _create_mode(first_player_id: int, second_player_id: int) -> BattleModeBase
