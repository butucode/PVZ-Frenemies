extends Zombie000Base
class_name Zombie016Jackbox

@onready var bomb_component_jackbox: BombComponentJackbox = $BombComponentJackbox

@export_group("动画状态")
@export var is_pop:=false

func ready_norm():
	super()
	## 罐子僵尸，直接爆炸
	if is_pot_zombie:
		_strigger_bomb()

## 初始化正常出战角色信号连接
func ready_norm_signal_connect():
	super()
	bomb_component_jackbox.signal_trigger_bomb.connect(_strigger_bomb)
	hp_component.signal_hp_component_death.connect(bomb_component_jackbox.disable_component.bind(ComponentNormBase.E_IsEnableFactor.Death))

	signal_update_speed.connect(bomb_component_jackbox.owner_update_speed)


## 触发爆炸
func _strigger_bomb():
	if is_pop or is_death:
		return
	# 开盒动作固定1.1秒，不继承开盒前的冰减速、随机步速或战场外移动加速。
	cancel_ice()
	update_speed_factor(1.0, E_Influence_Speed_Factor.InitRandomSpeed)
	update_speed_factor(1.0, E_Influence_Speed_Factor.OutBattlefield)
	is_pop = true
	attack_component.disable_component(ComponentNormBase.E_IsEnableFactor.Character)
	SoundManager.play_character_SFX(&"boing")
	_stop_sfx_enter()

## 失去铁器道具
func loss_iron_item():
	# 已开盒的爆炸不能再由磁力菇取消。
	if is_pop:
		return
	super()
	bomb_component_jackbox.disable_component(ComponentNormBase.E_IsEnableFactor.Lose)
	_stop_sfx_enter()

func sfx_jack_suprise():
	SoundManager.play_character_SFX(&"jack_suprise")

## 开盒后免受冰效，在爆炸前保持动作时钟。
func is_ice_immune() -> bool:
	return is_pop


## 开盒已经进入不可停滞动画阶段。
func is_butter_immune() -> bool:
	return is_pop


## [param attack_value] 子弹或地刺伤害；[param bullet_mode] 伤害类型；
## [param is_drop] 掉落表现开关；[param trigger_be_attack_SFX] 受击声音。
## 已经开盒则不再承受普通场地输出；灰烬伤害经各自的爆炸入口处理。
func be_attacked_bullet(attack_value: int, bullet_mode: BulletRegistry.AttackMode = BulletRegistry.AttackMode.Norm, is_drop: bool = true, trigger_be_attack_SFX := true):
	if not is_pop:
		super.be_attacked_bullet(attack_value, bullet_mode, is_drop, trigger_be_attack_SFX)


## [param attack_value] 爆炸伤害；[param is_cherry_bomb] 真正灰烬炸弹为true，土豆雷为false。
## 开盒后仅灰烬炸弹可致死，仍走原有灰烬与死亡信号。
func be_bomb(attack_value: int, is_cherry_bomb: bool = false):
	if not is_pop or is_cherry_bomb:
		super.be_bomb(attack_value, is_cherry_bomb)


## [param attack_value] 倭瓜压击伤害；开盒后免疫。
func be_squash(attack_value: int = 1800):
	if not is_pop:
		super.be_squash(attack_value)
