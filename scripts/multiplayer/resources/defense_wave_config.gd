## 经典攻防战的一波进攻配置。每波持有完整候选池，允许相同兵种在不同波次使用不同规则。
extends Resource
class_name DefenseWaveConfig

## 本波可成功投放的僵尸总数，至少为 1。
@export_range(1, 1000, 1, "or_greater") var quota: int = 15
## 本波开局选卡时可携带的不同兵种数上限。
@export_range(1, 15) var card_slots: int = 3
## 从本波可投放时起计算的游戏秒数；0 不限时，超时收回未用名额，已入场僵尸继续进攻。
@export_range(0.0, 600.0, 1.0, "or_greater") var deployment_seconds: float = 0.0
## 按候选界面展示顺序排列，同一波中每种僵尸只能出现一次。
@export var candidates: Array[ZombieDeploymentRule] = []


## 返回 [param zombie_type] 的只读投放规则，未开放的兵种返回 null。
func get_rule(zombie_type: int) -> ZombieDeploymentRule:
	# 卡池规模较小，直接查找以兼容编辑器修改后的最新配置。
	for rule: ZombieDeploymentRule in candidates:
		if rule != null and rule.zombie_type == zombie_type:
			return rule
	return null


## 返回本波配置错误；同时检查在卡槽数限制下是否至少存在一套能用完名额的阵容。
func validate() -> PackedStringArray:
	# 错误由上层配置统一补充波次编号。
	var errors := PackedStringArray()
	if quota < 1:
		errors.append("投放名额必须为正数。")
	if card_slots < 1 or card_slots > 15 or card_slots > candidates.size():
		errors.append("卡槽数必须在 1 至 15 之间，且不能超过候选兵种数。")
	if not is_finite(deployment_seconds) or deployment_seconds < 0.0:
		errors.append("投放时限必须为非负有限秒数。")

	# 兵种编号只登记一次，重复条目不能增加投放能力。
	var seen: Dictionary[int, bool] = {}
	# 容量按降序选取前若干项，不改变资源中的卡池顺序。
	var capacities: Array[int] = []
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
		if not is_finite(rule.cooldown_seconds) or rule.cooldown_seconds < 0.0 or rule.max_deployments < 0:
			errors.append("僵尸编号 %d 的冷却或次数上限无效。" % rule.zombie_type)
			continue
		capacities.append(rule.capacity(quota))
	if errors.is_empty():
		capacities.sort()
		capacities.reverse()
		# 满槽且选择次数上限最高的兵种时，理论上能使用的总名额。
		var available := 0
		# 每个槽位最多携带一个不同兵种。
		for slot: int in range(card_slots):
			available += capacities[slot]
		if available < quota:
			errors.append("所有可选阵容的兵种次数上限之和都小于投放名额。")
	return errors


## 检查已通过引用身份校验的 [param deck] 能否作为本波卡组；成功返回空字符串。
func validate_deck(deck: Array) -> String:
	if deck.is_empty() or deck.size() > card_slots:
		return "请选择 1 至 %d 种僵尸。" % card_slots
	# 仅以本波已选择的不同兵种计算可用名额。
	var selected: Dictionary[int, bool] = {}
	# 投放次数不足的阵容会使不限时波次无法结束。
	var available := 0
	# 每张卡必须属于本波僵尸池；不能提交植物、僵王或重复卡牌。
	for reference: ResourceCardReference in deck:
		if reference.card_type != ResourceCardReference.CardType.Zombie:
			return "僵尸方只能选择普通僵尸类别的卡牌。"
		# 身份编号与投放规则一一对应。
		var rule := get_rule(reference.content_id)
		if rule == null or selected.has(reference.content_id):
			return "所选僵尸未在本波开放或已重复选择。"
		selected[reference.content_id] = true
		available += rule.capacity(quota)
	if available < quota:
		return "所选兵种最多可投放 %d 只，少于本波的 %d 个名额。" % [available, quota]
	return ""
