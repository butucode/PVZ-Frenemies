## 经典攻防战的一波进攻配置。每波持有完整候选池，允许相同兵种在不同波次使用不同规则。
extends Resource
class_name DefenseWaveConfig

## 本波追加的脑力预算，至少为 1；并非投放只数。
@export_range(1, 1000, 1, "or_greater") var quota: int = 20
## 此组新增兵种的固定槽位数，允许空位。
@export_range(1, 15) var card_slots: int = 3
## 自动开放下一组的间隔（游戏秒），0 表示仅清场推进。解锁不清空未用脑力。
@export_range(0.0, 600.0, 1.0, "or_greater") var unlock_seconds: float = 0.0
## 本波开始时的冷却时长倍率，0 表示该波初始无冷却。
@export_range(0.0, 10.0, 0.05, "or_greater") var cooldown_start_multiplier: float = 1.0
## 本波逐渐达到的冷却时长倍率；0 表示解除兵种冷却。
@export_range(0.0, 10.0, 0.05, "or_greater") var cooldown_end_multiplier: float = 1.0
## 从开始倍率过渡到结束倍率所用的游戏秒数；0 表示立即采用结束倍率。
@export_range(0.0, 600.0, 1.0, "or_greater") var cooldown_ramp_seconds: float = 0.0
## 按候选界面展示顺序排列，同一波中每种僵尸只能出现一次。
@export var candidates: Array[ZombieDeploymentRule] = []


## 返回 [param zombie_type] 的只读投放规则，未开放的兵种返回 null。
func get_rule(zombie_type: int) -> ZombieDeploymentRule:
	# 卡池规模较小，直接查找以兼容编辑器修改后的最新配置。
	for rule: ZombieDeploymentRule in candidates:
		if rule != null and rule.zombie_type == zombie_type:
			return rule
	return null


## 按 [param elapsed] 波内已经过的游戏秒数计算当前冷却时长倍率，达到过渡时间后保持结束倍率。
func cooldown_multiplier(elapsed: float) -> float:
	if cooldown_ramp_seconds <= 0.0:
		return cooldown_end_multiplier
	return lerpf(cooldown_start_multiplier, cooldown_end_multiplier, clampf(elapsed / cooldown_ramp_seconds, 0.0, 1.0))


## 返回本波配置错误；同时检查是否存在可用兵种。
func validate() -> PackedStringArray:
	# 错误由上层配置统一补充波次编号。
	var errors := PackedStringArray()
	if quota < 1:
		errors.append("脑力预算必须为正数。")
	if card_slots < 1 or card_slots > 15:
		errors.append("卡槽数必须在 1 至 15 之间。")
	if not is_finite(unlock_seconds) or unlock_seconds < 0.0:
		errors.append("解锁间隔必须为非负有限秒数。")
	# 两个端点和过渡时长都必须可安全参与冷却计算。
	for value: float in [cooldown_start_multiplier, cooldown_end_multiplier, cooldown_ramp_seconds]:
		if not is_finite(value) or value < 0.0:
			errors.append("冷却倍率及过渡时长必须为非负有限数值。")
			break

	# 兵种编号只登记一次，重复条目不能增加投放能力。
	var seen: Dictionary[int, bool] = {}
	# 本波至少有一个可利用新增库存或脑力投放的候选。
	var available := false
	# 候选下标用于在编辑器中定位错误条目。
	for index: int in range(candidates.size()):
		# 当前兵种及其本波独立限制。
		var rule := candidates[index]
		if rule == null or not CharacterRegistry.ZombieInfo.has(rule.zombie_type):
			errors.append("第 %d 个候选僵尸未配置或未注册。" % (index + 1))
			continue
		if seen.has(rule.zombie_type):
			errors.append("僵尸编号 %d 重复。" % rule.zombie_type)
			continue
		seen[rule.zombie_type] = true
		if not is_finite(rule.cooldown_seconds) or rule.cooldown_seconds < 0.0 or rule.max_deployments < 0 or rule.brain_cost < 1 \
				or not is_finite(rule.opening_delay_seconds) or rule.opening_delay_seconds < 0.0:
			errors.append("僵尸编号 %d 的冷却或次数上限无效。" % rule.zombie_type)
			continue
		available = available or rule.has_deployment(quota)
	if not available:
		errors.append("本波没有可使用新增库存或脑力投放的兵种。")
	return errors


## 检查已通过引用身份校验的 [param deck] 是否至少包含一个稳定可投放兵种；成功返回空字符串。
func validate_deck(deck: Array) -> String:
	if deck.is_empty():
		return "请至少选择一种基础僵尸。"
	# 检查本波已选择的不同兵种。
	var selected: Dictionary[int, bool] = {}
	# 至少一个不依赖冰道或植物目标的兵种可投放。
	var available := false
	# 每张卡必须属于本波僵尸池；不能提交植物、僵王或重复卡牌。
	for reference: ResourceCardReference in deck:
		if reference.card_type != ResourceCardReference.CardType.Zombie:
			return "僵尸方只能选择普通僵尸类别的卡牌。"
		# 身份编号与投放规则一一对应。
		var rule := get_rule(reference.content_id)
		if rule == null or selected.has(reference.content_id):
			return "所选僵尸未在本波开放或已重复选择。"
		selected[reference.content_id] = true
		# 冰道与有植物目标并不能保证始终存在，不将雪橇和蹦极视为稳定投放兵种。
		if reference.content_id not in [14, 21]:
			available = available or rule.has_deployment(quota)
	if not available:
		return "请选择至少一种具有免费库存或能用新增脑力购买的稳定投放兵种。"
	return ""
