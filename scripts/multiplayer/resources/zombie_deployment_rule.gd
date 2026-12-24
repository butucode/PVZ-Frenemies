## 单种僵尸在一波中的投放规则。仅用于玩家投放，不修改角色注册表中的单机费用或冷却。
extends Resource
class_name ZombieDeploymentRule

## 作为卡池中的唯一身份；空类型不能出战。
@export var zombie_type: CharacterRegistry.ZombieType = CharacterRegistry.ZombieType.Null
## 成功投放后到再次使用同一兵种的间隔，单位为游戏秒，0 表示无冷却。
@export_range(0.0, 300.0, 0.1, "or_greater") var cooldown_seconds: float = 0.0
## 首次解锁后第一次可投放前的等待（游戏秒），不会在每次投放或后续波次重复触发。
@export_range(0.0, 60.0, 0.1, "or_greater") var opening_delay_seconds: float = 0.0
## 免费库存耗尽后每次额外投放消耗的脑力，至少为 1；技能召唤物不额外收费。
@export_range(1, 1000, 1) var brain_cost: int = 1
## 本波新增的免费投放库存；0 表示没有新增免费库存，技能召唤物不占次数。
@export_range(0, 1000, 1, "or_greater") var max_deployments: int = 0


## [param wave_quota] 为本波新增脑力；检查该兵种至少可使用一份新库存或脑力投放。
func has_deployment(wave_quota: int) -> bool:
	return max_deployments > 0 or brain_cost <= wave_quota
