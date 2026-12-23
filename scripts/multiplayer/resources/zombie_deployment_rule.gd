## 单种僵尸在一波中的投放规则。仅用于玩家投放，不修改角色注册表中的单机费用或冷却。
extends Resource
class_name ZombieDeploymentRule

## 作为卡池中的唯一身份；空类型不能出战。
@export var zombie_type: CharacterRegistry.ZombieType = CharacterRegistry.ZombieType.Null
## 成功投放后到再次使用同一兵种的间隔，单位为游戏秒，0 表示无冷却。
@export_range(0.0, 300.0, 0.1, "or_greater") var cooldown_seconds: float = 0.0
## 首次解锁后第一次可投放前的等待（游戏秒），不会在每次投放或后续波次重复触发。
@export_range(0.0, 60.0, 0.1, "or_greater") var opening_delay_seconds: float = 0.0
## 本波可主动投放该兵种的次数；0 表示只受本波总量限制，技能召唤物不占名额。
@export_range(0, 1000, 1, "or_greater") var max_deployments: int = 0


## 返回在 [param wave_quota] 个总名额内该兵种最多能占的名额，只计算次数，不预测操作时机。
func capacity(wave_quota: int) -> int:
	return wave_quota if max_deployments == 0 else mini(max_deployments, wave_quota)
