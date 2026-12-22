## 经典攻防战的联机入口。房主执行全部战斗逻辑，双方均从同一份已确认的状态刷新界面。
extends Node
class_name LanBattle

## 继承单机前院布局的专用场景，切换时保留大厅子树和网络接口。
const FIELD_SCENE := preload("res://scenes/multiplayer/lan_front_field.tscn")
## 预加载选卡脚本，进入战场前就能解析完整的界面依赖。
const PICKER := preload("res://scripts/multiplayer/ui/lan_loadout_panel.gd")
## 当客机连续收不到快照时停止发送新动作，短时丢包留给下一张完整快照恢复。
const STALL_SECONDS := 2.0
## 两次完整状态同步的目标间隔，单位为游戏秒。
const FRAME_INTERVAL := 1.0 / 15.0
## 等待草坪加载确认的最长秒数，避免对端资源缺失时留在空战场。
const LOAD_TIMEOUT := 20.0
## 单个普通帧分片的内容上限，给 ENet、RPC 路径与参数预留空间，避免超过网络包大小。
const CHUNK_BYTES := 1024
## 普通帧解压前后的大小限制，防止损坏的分片请求分配过大缓冲区。
const MAX_FRAME_BYTES := 256 * 1024

## 已经分配阵营的房间，房主和客机使用相同的相对节点路径。
@onready var _room: LanRoom = $"../Room"
## 操作与显示界面，不参与伤害和胜负计算。
@onready var _hud: LanBattleHUD = $HUD/BattleHUD
## 开局选卡时暂时挂在操作层，锁定后销毁。
var _picker: PICKER
## 此局的前院实例，客机只有地形和展示角色。
var _field: LanFrontField
## 主机使用的战斗规则，客机只读取卡组参数。
var _rules: LanDefenseRules
## 实体编号、捕获和客机插值均限定在当局。
var _sync: LanFieldSync
## 收到加载确认或首帧后开始处理操作。
var _running := false
## 终局可靠帧一经接受即停止推进和接收操作。
var _ended := false
## 下一帧广播或等待加载的剩余游戏秒数。
var _wait := LOAD_TIMEOUT
## 主机已发出或客机已应用的最新完整帧序号。
var _frame := 0
## 客机最新发出或主机最新处理的请求序号，重复请求不执行。
var _request_number := 0
## 两名玩家分别确认再来一局，仅房主统计。
var _host_again := false
## 客机投票只由已经入房的连接本人发出。
var _guest_again := false
## 客机距上一份有效战斗快照经过的游戏秒数；开始和恢复连接时归零。
var _silence := 0.0
## 客机只缓存最新一个尚未拼齐的普通帧；新帧到达时可以直接舍弃旧帧。
var _assembling := 0
## 当前帧各分片按序排列，空字节数组表示尚未收到。
var _parts: Array[PackedByteArray] = []
## 当前帧尚缺的分片数，重复包不重复扣减。
var _missing := 0


## 双方独立选卡，只有本机确认后的编号发给房主，尚未确认的草稿不出本机。
func _ready() -> void:
	# 房主从本局参数副本取值，客机使用握手通过的本地参数。
	var config := _room.mode_config as ClassicDefenseConfig
	if _room.is_host:
		config = (_room.active_match as ClassicDefenseMode).get_config()
	_rules = LanDefenseRules.new(config)
	_hud.hide()
	_hud.set_process_input(false)
	SoundManager.play_bgm_if_changed(preload("res://assets/audio/BGM/choose_card.mp3"))
	_picker = PICKER.new()
	$HUD.add_child(_picker)
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.submitted.connect(_submit_mine)
	_picker.leave.connect(_room.leave_room, CONNECT_DEFERRED)
	_picker.setup(_rules, multiplayer.get_unique_id() == _room.plant_id)


## 提交本人所有 [param pages]，主机也按同一规则校验，不在客户端自行锁定成功。
func _submit_mine(pages: Array) -> void:
	if _room.is_host:
		_accept_deck(LanRoom.HOST_ID, pages)
	else:
		_offer.rpc_id(LanRoom.HOST_ID, pages)


## 只接受房间内客机发送的完整 [param pages]，拒绝在进入草坪后换卡。
@rpc("any_peer", "call_remote", "reliable")
func _offer(pages: Array) -> void:
	if _room.is_host and _field == null and _room.guest_id == multiplayer.get_remote_sender_id():
		_accept_deck(_room.guest_id, pages)


## 主机校验 [param sender] 的 [param pages]，双方均就绪才开始加载计时。
func _accept_deck(sender: int, pages: Array) -> void:
	# 已锁定的席位不能通过重复请求重新编辑阵容。
	if _room.active_match.has_loadout(_room.active_match.get_faction(sender)):
		return
	# 反馈先于开始信号发出，客机可按可靠消息顺序保存已确认的本机手牌。
	var reason := _rules.submit(_room.active_match, sender, pages)
	if sender == LanRoom.HOST_ID:
		_picker.respond(reason)
	else:
		_answer.rpc_id(sender, reason)
	if _room.active_match.is_ready():
		_enter_field()
		_begin_loading.rpc_id(_room.guest_id)


## 主机以 [param reason] 返回选卡结果。被拒绝时原页选择保留，可继续调整。
@rpc("authority", "call_remote", "reliable")
func _answer(reason: String) -> void:
	if is_instance_valid(_picker):
		_picker.respond(reason)


## 双方阵容都已锁定，客机收到房主命令后才进入前院。
@rpc("authority", "call_remote", "reliable")
func _begin_loading() -> void:
	if _field == null:
		_enter_field()


## 进入前院前保存本机手牌并移除选卡界面，两端都就绪后才开始计时。
func _enter_field() -> void:
	print("[LAN] 双方阵容已锁定，正在加载前院")
	_rules.remember(_picker.plants, _picker.pages)
	_picker.hide()
	_picker.queue_free()
	_hud.show()
	_hud.set_process_input(true)
	_field = FIELD_SCENE.instantiate()
	_field.authoritative = _room.is_host
	if _room.is_host:
		_field.game_para = _room.active_match.create_level_data()
	else:
		_field.game_para = ResourceLevelData.new()
		_field.game_para.game_BG = ConstLevelData.GameBg.FrontDay
		_field.game_para.monster_mode = ConstLevelData.E_MonsterMode.Null
		_field.game_para.is_zombie_can_home = false
	add_child(_field)
	SoundManager.play_bgm_if_changed(load(ConstLevelData.GameBGMMap[_field.game_para.game_BGM]) as AudioStream)
	_sync = LanFieldSync.new(_field)
	_hud.setup(_field, _rules, multiplayer.get_unique_id() == _room.plant_id)
	_hud.command.connect(_send_command)
	_hud.leave.connect(_room.leave_room, CONNECT_DEFERRED)
	_hud.rematch.connect(_vote_again)
	if not _room.is_host:
		_loaded.rpc_id(LanRoom.HOST_ID)


## 只接受已入房客机的一次加载确认，重复消息不会重启计时。
@rpc("any_peer", "call_remote", "reliable")
func _loaded() -> void:
	if not _room.is_host or _field == null or _running or _ended or multiplayer.get_remote_sender_id() != _room.guest_id:
		return
	_running = true
	_rules.start(_field)
	_publish(true)


## 主机按物理帧推进 [param delta] 秒，客机仅平滑位置。终局及阶段变化立即可靠发布。
func _physics_process(delta: float) -> void:
	if _ended or _field == null:
		return
	if not _running:
		_wait -= delta
		if _wait <= 0.0:
			_room.leave_room.call_deferred("战场加载超时，已返回大厅。")
		return
	if not _room.is_host:
		_silence += delta
		if _silence >= LOAD_TIMEOUT:
			_room.leave_room.call_deferred("长时间未收到战斗状态，已返回大厅。")
			return
		if _silence >= STALL_SECONDS:
			_hud.show_stall(true)
			return
		_sync.interpolate(delta)
		return
	# 即使在物理帧之间收到进屋事件，也要确保发出可靠终局帧。
	var previous := _rules.phase
	_rules.advance(delta)
	_wait -= delta
	if previous != _rules.phase or _rules.phase == LanDefenseRules.Phase.Finished:
		_publish(true)
	elif _wait <= 0.0:
		_publish(false)


## 从本地操作层接收 [param action]、角色或阳光编号 [param id]、行列 [param target] 和波次 [param wave]。
## 主机也走同一校验路径，客机不在本地扣费或生成角色。
func _send_command(action: int, id: int, target: Vector2i, wave: int) -> void:
	if not _running or _ended or _silence >= STALL_SECONDS:
		return
	if _room.is_host:
		_execute(LanRoom.HOST_ID, action, id, target, wave)
	else:
		_request_number += 1
		_request.rpc_id(LanRoom.HOST_ID, _request_number, action, id, target, wave)


## 只处理客机递增的 [param number]。身份取自连接，校验 [param action]、[param id]、[param target] 与 [param wave]。
@rpc("any_peer", "call_remote", "reliable")
func _request(number: int, action: int, id: int, target: Vector2i, wave: int) -> void:
	if not _room.is_host or not _running or _ended or multiplayer.get_remote_sender_id() != _room.guest_id:
		return
	if number != _request_number + 1:
		return
	_request_number = number
	_execute(_room.guest_id, action, id, target, wave)


## 房主根据 [param sender] 处理 [param action]。使用 [param id]、[param target] 和 [param wave] 重新校验，
## 成功则双方收取相同的新帧，错误只反馈给操作方。
func _execute(sender: int, action: int, id: int, target: Vector2i, wave: int) -> void:
	# 未知操作没有副作用。
	var reason := "未知的战斗操作"
	match action:
		LanBattleHUD.Action.Collect:
			reason = _rules.collect(sender, _sync.find_sun(id))
		LanBattleHUD.Action.Shovel:
			reason = _rules.shovel(sender, target)
		LanBattleHUD.Action.Plant, LanBattleHUD.Action.Deploy:
			reason = _rules.play_card(sender, action == LanBattleHUD.Action.Plant, id, target, wave)
	if reason.is_empty():
		_publish(true)
	elif sender == LanRoom.HOST_ID:
		_hud.tell(reason)
	else:
		_rejected.rpc_id(sender, reason)


## 将房主拒绝本次操作的 [param reason] 显示给客机。
@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	if not _ended:
		_hud.tell(reason)


## 主机采集一帧。重要操作 [param confirmed] 使用可靠通道，普通帧独立传输，避免丢包阻塞后续位置。
func _publish(confirmed: bool) -> void:
	_frame += 1
	_wait = FRAME_INTERVAL
	# 规则与实体来自同一物理时刻，主机界面也使用这份快照。
	var state := _rules.snapshot()
	state.match_number = _room.match_number
	var entities := _sync.capture() # 本帧全部可见实体的定长记录。
	if confirmed:
		_confirm.rpc_id(_room.guest_id, _frame, state, entities)
	else:
		# 规则和实体一次编码，压缩后按传输预算切分。通常一片即可容纳整个前院。
		var raw := var_to_bytes([state, entities])
		var packed := raw.compress(FileAccess.COMPRESSION_FASTLZ) # 同一普通帧的完整压缩内容。
		if packed.is_empty() or maxi(raw.size(), packed.size()) > MAX_FRAME_BYTES:
			# 极端自定义配置交给可靠通道处理分片，不向客机发送超出拼接上限的内容。
			_confirm.rpc_id(_room.guest_id, _frame, state, entities)
		else:
			# 末片可能较短，接收方必须收齐后才能应用。
			var count := ceili(float(packed.size()) / CHUNK_BYTES)
			for index: int in range(count): # 从零开始的分片下标。
				_update.rpc_id(_room.guest_id, _room.match_number, _frame, index, count, raw.size(),
						packed.slice(index * CHUNK_BYTES, (index + 1) * CHUNK_BYTES))
	_show(state, entities)


## 接收可靠帧 [param serial]，其中 [param state] 包含阶段与胜负，[param entities] 为对应实体。
@rpc("authority", "call_remote", "reliable")
func _confirm(serial: int, state: Dictionary, entities: PackedInt32Array) -> void:
	_receive(serial, state, entities)


## 接收第 [param number] 局普通帧 [param serial] 的第 [param index] 片 [param chunk]。
## [param count] 为总片数，[param size_bytes] 为解压后字节数。丢片等待下一帧，不部分更新场地。
@rpc("authority", "call_remote", "unreliable", 1)
func _update(number: int, serial: int, index: int, count: int, size_bytes: int, chunk: PackedByteArray) -> void:
	if _room.is_host or _ended or _field == null or number != _room.match_number or serial <= _frame or serial < _assembling:
		return
	if count <= 0 or count > MAX_FRAME_BYTES / CHUNK_BYTES or index < 0 or index >= count \
			or size_bytes <= 0 or size_bytes > MAX_FRAME_BYTES or chunk.is_empty() or chunk.size() > CHUNK_BYTES:
		return
	if serial > _assembling:
		_assembling = serial
		_parts.clear()
		_parts.resize(count)
		_missing = count
	if count != _parts.size() or not _parts[index].is_empty():
		return
	_parts[index] = chunk
	_missing -= 1
	if _missing != 0:
		return
	# 同一局号、帧号中的分片可以乱序到达，按发送顺序还原。
	var packed := PackedByteArray()
	for part: PackedByteArray in _parts: # 只使用完整的当前帧。
		packed.append_array(part)
	_parts.clear()
	# 仅解码不含对象的基础数据，与可靠帧共用顺序检查和渲染入口。
	var raw := packed.decompress(size_bytes, FileAccess.COMPRESSION_FASTLZ)
	if raw.size() != size_bytes:
		return
	var decoded: Variant = bytes_to_var(raw) # 依次为规则字典和实体整数数组。
	if decoded is Array and decoded.size() == 2 and decoded[0] is Dictionary and decoded[1] is PackedInt32Array:
		_receive(serial, decoded[0], decoded[1])


## 客机按单调序号 [param serial] 应用完整的 [param state] 和 [param entities]，忽略晚到的旧帧。
func _receive(serial: int, state: Dictionary, entities: PackedInt32Array) -> void:
	if _room.is_host or _ended or _field == null or state.match_number != _room.match_number \
			or serial <= _frame or entities.size() % LanFieldSync.Slot.SIZE != 0:
		return
	_silence = 0.0
	_hud.show_stall(false)
	_running = true
	_frame = serial
	_sync.display(entities, state.phase == LanDefenseRules.Phase.Finished)
	_show(state, entities)


## 刷新 [param state] 与 [param entities]。终局只冻结本场草坪，房间网络和退出操作继续可用。
func _show(state: Dictionary, entities: PackedInt32Array) -> void:
	if _frame == 1:
		print("[LAN] 开始同步战场")
	_hud.refresh(state, entities)
	if state.phase == LanDefenseRules.Phase.Finished:
		print("[LAN] 对战结束，局号 ", _room.match_number, "，波次 ", state.wave + 1, "，获胜阵营 ", state.winner)
		_ended = true
		_running = false
		_field.main_game_progress = MainGameManager.E_MainGameProgress.GAME_OVER
		_field.process_mode = Node.PROCESS_MODE_DISABLED


## 本人确认再战。仅结算界面开放，单方确认不会提前清空对局。
func _vote_again() -> void:
	if not _ended:
		return
	if _room.is_host:
		_host_again = true
		_publish_votes()
	else:
		_ask_again.rpc_id(LanRoom.HOST_ID, _room.match_number)


## 客机仅能为已经结束的 [param number] 局表达再战意愿，重复请求无效。
@rpc("any_peer", "call_remote", "reliable")
func _ask_again(number: int) -> void:
	if not _room.is_host or not _ended or _guest_again or number != _room.match_number:
		return
	if multiplayer.get_remote_sender_id() == _room.guest_id:
		_guest_again = true
		_publish_votes()


## 主机发布双方意愿。延迟重置房间，避免在按键或 RPC 的回调栈内卸载当前节点。
func _publish_votes() -> void:
	_hud.show_votes(_host_again, _guest_again)
	_votes.rpc_id(_room.guest_id, _host_again, _guest_again)
	if _host_again and _guest_again:
		_room.restart_match.call_deferred(_room.match_number)


## 客机按自身视角展示房主 [param host] 和客机 [param guest] 的再战确认。
@rpc("authority", "call_remote", "reliable")
func _votes(host: bool, guest: bool) -> void:
	if _ended:
		_hud.show_votes(guest, host)
