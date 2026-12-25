## 经典攻防战的联机入口。房主执行全部战斗逻辑，双方均从同一份已确认的状态刷新界面。
extends Node
class_name LanBattle

## 本地玩家请求离房；由大厅统一显示确认窗，不直接断开网络。
signal leave_requested
## 双方选卡完成后通知大厅关闭可能尚未确认的离房窗口。
signal selection_closed

## 单机菜单的联机操作适配。
const MENU := preload("res://scripts/multiplayer/ui/lan_match_menu.gd")
## 两端从房主确认的实际投放同步本地音乐与末波警告，不发送额外网络事件。
const WAVE_MUSIC := preload("res://scripts/multiplayer/battle/lan_wave_music.gd")
## 当前比赛的演出播放器，结束后和战场一起释放。
var _wave_music: WAVE_MUSIC
## 两端从本地角色和命中音效表生成相同的列表，网络只传索引。
var _sounds: Array[AudioStream] = []
## 仅房主积累自上一帧以来实际播放的战斗音效，下一次发布时成批发送。
var _pending_sounds := PackedInt32Array()
## 当前暂停请求者的连接编号，0 表示未暂停。
var _pause_id := 0
## 首次触发小推车所处的波次（零基，-1 表示未触发）。
var _first_mower_wave := -1
## 首次触发小推车的行号（零基）。
var _first_mower_lane := -1
## 发给客机用于插值的本局累计战斗秒数，暂停时不增加。
var _elapsed := 0.0
## 公共地图元数据。
const MAPS := preload("res://scripts/multiplayer/resources/lan_map_catalog.gd")
## 预加载选卡脚本，进入战场前就能解析完整的界面依赖。
const PICKER := preload("res://scripts/multiplayer/ui/lan_loadout_panel.gd")
## 开场展示只读取双方已经确认的卡片编号。
const INTRO := preload("res://scripts/multiplayer/ui/lan_intro.gd")
## 两端都完成前院和卡片资源加载后才播放开场。
var _intro: INTRO
## 本局只响应一次开场通知，迟到的加载回执不会重新播放。
var _opening := false
## 本机已经播放完阵营提示，等待房主发布首个可操作帧。
var _local_finished := false
## 仅由房主记录本局客机的开场完成回执。
var _guest_finished := false
## 每个开场步骤允许的最长真实等待时间点，单位为毫秒，独立于战斗倍速。
var _load_deadline := 0
## 当客机连续收不到快照时停止发送新动作，短时丢包留给下一张完整快照恢复。
const STALL_SECONDS := 2.0
## 普通快照的目标间隔，真实微秒。无论几倍速都维持约每秒 15 次，关键操作仍即时发布。
const SNAPSHOT_USEC := 66667
## 暂停时只需每秒四次心跳，不消耗游戏时间。
const HEARTBEAT_USEC := 250000
## 等待草坪加载确认的最长秒数，避免对端资源缺失时留在空战场。
const LOAD_TIMEOUT := 20.0
## 单个普通帧分片的内容上限，给 ENet、RPC 路径与参数预留空间，避免超过网络包大小。
const CHUNK_BYTES := 1024
## 普通帧解压前后的大小限制，防止损坏的分片请求分配过大缓冲区。
const MAX_FRAME_BYTES := 256 * 1024

## 结算短音效随本局一起释放，防止快速再战时上一局音效延续到新一局。
var _ending_sound := AudioStreamPlayer.new()
## 原版奖杯只在防守成功时生成，每局至多一个。
var _trophy: Trophy
## 奖杯下落与收取动画必须互斥。
var _drop: Tween
## 房主已确认收取，拒绝手动点击与超时的重复请求。
var _collected := false
## 演出完成后才允许参与再战表决。
var _result_ready := false

## 已经分配阵营的房间，房主和客机使用相同的相对节点路径。
@onready var _room: LanRoom = $"../Room"
## 操作与显示界面，不参与伤害和胜负计算。
@onready var _hud: LanBattleHUD = $HUD/BattleHUD
## 开局选卡时暂时挂在操作层，双方完成加载后销毁。
var _picker: PICKER
## 此局的前院实例，客机只有地形和展示角色。
var _field: LanFrontField
## 主机使用的战斗规则，客机只读取卡组参数。
var _rules: LanDefenseRules
## 实体编号、捕获和客机插值均限定在当局。
var _sync: LanFieldSync
## 双方完成开场、房主发出首帧后才开始处理操作。
var _running := false
## 终局可靠帧一经接受即停止推进和接收操作。
var _ended := false
## 下一次广播的单调实际时钟期限，单位为微秒，不随暂停或对局速率变化。
var _next_frame_usec := 0
## 本局已临时接管引擎时钟；在结算、断线或离开场景时只恢复一次。
var _clock_active := false
## 进入战斗前的时间倍率、物理频率与单渲染帧补算上限，恢复时不覆盖个人设置。
var _previous_scale := 1.0
## 进入战斗前每个真实秒的物理步数。
var _previous_ticks := 60
## 进入战斗前单个渲染帧允许补算的最大物理步数。
var _previous_steps := 8
## 主机已发出或客机已应用的最新完整帧序号。
var _frame := 0
## 客机最新发出或主机最新处理的请求序号，重复请求不执行。
var _request_number := 0
## 两名玩家分别确认再来一局，仅房主统计。
var _host_again := false
## 客机投票只由已经入房的连接本人发出。
var _guest_again := false
## 客机最后一次应用有效快照的单调时间戳，0 表示本局尚未收到过快照。
var _last_packet_usec := 0
## 客机距最新有效快照的真实秒数；高倍速不会提前触发卡顿或断线提示。
var _silence: float:
	get:
		return (Time.get_ticks_usec() - _last_packet_usec) / 1000000.0 if _last_packet_usec != 0 else 0.0
## 客机只缓存最新一个尚未拼齐的普通帧；新帧到达时可以直接舍弃旧帧。
var _assembling := 0
## 当前帧各分片按序排列，空字节数组表示尚未收到。
var _parts: Array[PackedByteArray] = []
## 当前帧尚缺的分片数，重复包不重复扣减。
var _missing := 0


## 双方独立选卡，本机确认后提交编号，双方都锁定后才公开阵容。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ending_sound.bus = &"SFX"
	add_child(_ending_sound)
	_wave_music = WAVE_MUSIC.new()
	add_child(_wave_music)
	# 房主从本局参数副本取值，客机使用握手通过的本地参数。
	var config := _room.mode_config.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as ClassicDefenseConfig
	if _room.is_host:
		config = (_room.active_match as ClassicDefenseMode).get_config()
	config.map_id = _room.active_map_id
	_wave_music.configure_map(config.map_id)
	_rules = LanDefenseRules.new(config)
	_hud.hide()
	_hud.set_process_input(false)
	SoundManager.play_bgm_if_changed(preload("res://assets/audio/BGM/choose_card.mp3"))
	_picker = PICKER.new()
	$HUD.add_child(_picker)
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.submitted.connect(_submit_mine)
	_picker.leave.connect(leave_requested.emit)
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
		var plants := _rules.roster(true) # 只在双方都锁定后公开角色编号。
		var zombies := _rules.roster(false) # 保留空组，不携带每种可投放次数。
		_begin_loading.rpc_id(_room.guest_id, _room.match_number, plants, zombies)
		_begin_loading(_room.match_number, plants, zombies)


## 主机以 [param reason] 返回选卡结果。被拒绝时原页选择保留，可继续调整。
@rpc("authority", "call_remote", "reliable")
func _answer(reason: String) -> void:
	if is_instance_valid(_picker):
		_picker.respond(reason)


## 按房主锁定的 [param number] 局植物阵容 [param plants] 和僵尸分组 [param zombies] 同步加载前院。
@rpc("authority", "call_remote", "reliable")
func _begin_loading(number: int, plants: Array, zombies: Array) -> void:
	if _field != null or number != _room.match_number:
		return
	print("[LAN] 双方阵容已锁定，正在加载", MAPS.title(_room.active_map_id))
	_rules.remember(true, plants)
	_rules.remember(false, zombies)
	_field = MAPS.field_scene(_room.active_map_id).instantiate()
	_field.process_mode = Node.PROCESS_MODE_PAUSABLE
	_field.authoritative = _room.is_host
	if _room.is_host:
		_field.game_para = _room.active_match.create_level_data()
	else:
		_field.game_para = _rules.config.create_map_level_data()
		_field.game_para.is_zombie_can_home = false
	add_child(_field)
	for bank: Dictionary in [SoundManager.SFXCharacterMap, SoundManager.SFXBeAttackMap, SoundManager.SFXBulletMap]: # 不同步菜单和结算音效。
		for entry: Variant in bank.values(): # 随机组展开为单个音频编号。
			for clip: AudioStream in (entry if entry is Array else [entry]): # 只使用本地预载资源。
				# 碾压肢体声随两端的原版动作各自触发，无需再次转发。
				if clip != null and clip != SoundManager.SFXCharacterMap[&"limbs_pop"] and not _sounds.has(clip):
					_sounds.append(clip)
	for option: StringName in [&"plant2", &"lawnmower", &"plant1", &"pool_cleaner", &"zombie_entering_water"]: # 铲除、原版清洁车与入水音效、操作者专属部署音效。
		_sounds.append(SoundManager.SFXOtherMap[option])
	if _room.is_host:
		SoundManager.sfx_played.connect(_remember_sound)
	_sync = LanFieldSync.new(_field, _room.enabled_options, _room.match_speed)
	_hud.setup(_field, _rules, multiplayer.get_unique_id() == _room.plant_id)
	_hud.command.connect(_send_command)
	_hud.leave.connect(leave_requested.emit)
	_hud.rematch.connect(_vote_again)
	_intro = INTRO.new()
	$HUD.add_child(_intro)
	_intro.setup(_rules)
	_load_deadline = Time.get_ticks_msec() + int(LOAD_TIMEOUT * 1000)
	if not _room.is_host:
		_loaded.rpc_id(LanRoom.HOST_ID, number)


## 只接受已入房客机对 [param number] 局的一次加载确认。两端收到同一开始指令后展示阵容。
@rpc("any_peer", "call_remote", "reliable")
func _loaded(number: int) -> void:
	if not _room.is_host or _field == null or _opening or number != _room.match_number or multiplayer.get_remote_sender_id() != _room.guest_id:
		return
	if not _field.scenery_ready:
		await _field.scenery_loaded
	if not is_inside_tree() or number != _room.match_number or _opening:
		return
	var scenery := _sync.capture() # 开局小车、墓碑和迷雾初态，没有玩家投放数据。
	if not _sync.capture_completed() or scenery.size() % LanFieldSync.Slot.SIZE != 0:
		return # 不完整的地形不可作为有效开场发布。
	_start_intro.rpc_id(_room.guest_id, number, scenery)
	_start_intro(number, scenery)


## 以静态场地 [param scenery] 播放 [param number] 局开场，期间没有可操作的卡槽或运行中的战斗时钟。
@rpc("authority", "call_remote", "reliable")
func _start_intro(number: int, scenery: PackedInt32Array) -> void:
	if _field == null or _opening or number != _room.match_number or scenery.size() % LanFieldSync.Slot.SIZE != 0:
		return
	_opening = true
	if not _room.is_host:
		_sync.display(scenery, true, 0.0)
	_load_deadline = Time.get_ticks_msec() + int(LOAD_TIMEOUT * 1000)
	_picker.hide()
	selection_closed.emit() # 选卡权限结束后不将旧退出确认窗带入正式对局。
	_picker.queue_free()
	await _intro.play(_field, _hud._plants)
	if not is_inside_tree() or number != _room.match_number:
		return
	_intro.queue_free()
	_local_finished = true
	if _room.is_host:
		_try_start()
	else:
		_intro_finished.rpc_id(LanRoom.HOST_ID, number)


## 房主核验客机对 [param number] 局的开场回执，客机先播完也必须等本机完成。
@rpc("any_peer", "call_remote", "reliable")
func _intro_finished(number: int) -> void:
	if not _room.is_host or not _opening or number != _room.match_number or multiplayer.get_remote_sender_id() != _room.guest_id:
		return
	_guest_finished = true
	_try_start()


## 仅在可操作阶段临时接管全局游戏时间；同步提升物理频率，避免三倍速时每步位移或伤害结算变粗。
func _start_clock() -> void:
	if _clock_active:
		return
	_clock_active = true
	_previous_scale = Engine.time_scale
	_previous_ticks = Engine.physics_ticks_per_second
	_previous_steps = Engine.max_physics_steps_per_frame
	var speed := _room.match_speed # 阵营锁定后的房间档位；两端取同一值，不写单机配置。
	Engine.physics_ticks_per_second = _previous_ticks * speed
	Engine.max_physics_steps_per_frame = _previous_steps * speed
	Engine.time_scale = float(speed)


## 结算演出或离开场景前立即恢复菜单与单机时钟；未进入战斗的提前离场不更改任何设置。
func _restore_clock() -> void:
	if _clock_active:
		Engine.time_scale = _previous_scale
		Engine.physics_ticks_per_second = _previous_ticks
		Engine.max_physics_steps_per_frame = _previous_steps
		_clock_active = false


## 仅房主在两端都结束提示后启动一次布防、天降阳光及战斗快照。
func _try_start() -> void:
	if _running or _ended or not _local_finished or not _guest_finished:
		return
	_start_clock()
	_running = true
	_rules.start(_field)
	_publish(true)


## 主机按物理帧推进 [param delta] 秒，客机仅平滑位置。终局及阶段变化立即可靠发布。
func _physics_process(delta: float) -> void:
	if _ended or _field == null:
		return
	if not _running:
		if Time.get_ticks_msec() >= _load_deadline:
			_room.leave_room.call_deferred("战场加载超时，已返回大厅。")
		return
	if not _room.is_host:
		if _silence >= LOAD_TIMEOUT:
			_room.leave_room.call_deferred("长时间未收到战斗状态，已返回大厅。")
			return
		if _silence >= STALL_SECONDS:
			_hud.show_stall(true)
			return
		return
	if _pause_id != 0:
		# 暂停不自动结束；只发真实时间心跳，断线检测和菜单操作不受影响。
		if Time.get_ticks_usec() >= _next_frame_usec:
			_publish(false)
		return
	_elapsed += delta
	# 即使在物理帧之间收到进屋事件，也要确保发出可靠终局帧。
	_record_mower()
	var previous := _rules.phase
	var previous_wave := _rules.wave # 自动解锁可能不改变投放阶段。
	_rules.advance(delta)
	if previous_wave != _rules.wave or previous != _rules.phase or _rules.phase == LanDefenseRules.Phase.Finished:
		_publish(true)
	elif Time.get_ticks_usec() >= _next_frame_usec:
		_publish(false)


## 客机按渲染帧间隔 [param delta] 移动显示实例，不受物理帧率限制。
func _process(delta: float) -> void:
	if _running and not _room.is_host and _pause_id == 0 and _silence < STALL_SECONDS:
		_sync.interpolate(delta)


## 由房主快照切换暂停发起人 [param player]。只暂停普通游戏节点，房间与联机菜单继续处理。
func _set_pause(player: int) -> void:
	if _pause_id != player:
		_pause_id = player
		get_tree().paused = player != 0


## 断线或切场景时停止本局开场音效，并恢复单机和大厅的暂停状态。
func _exit_tree() -> void:
	_restore_clock()
	if _opening:
		# 原版开场提示使用全局音效池；离开本局后不再保留其 Ogg 播放实例。
		var cue: AudioStream = SoundManager.SFXOtherMap[&"readysetplant"] # 本局开场音频资源。
		for player: AudioStreamPlayer in SoundManager.sfx_bullet_pool: # 只释放当前仍持有开场音效的播放器，不影响其他音效。
			if is_instance_valid(player) and player.stream == cue:
				player.stop()
				player.stream = null
	if SoundManager.sfx_played.is_connected(_remember_sound):
		SoundManager.sfx_played.disconnect(_remember_sound)
	if _pause_id != 0:
		_set_pause(0)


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
	if _rules.phase == LanDefenseRules.Phase.Finished:
		return
	if _pause_id != 0:
		if action == MENU.Request.Resume and sender == _pause_id:
			_set_pause(0)
			_publish(true)
		elif action == MENU.Request.Urge and sender != _pause_id:
			# 朋友局允许连续催促，不限频；每个可靠请求仍由房主校验身份和暂停状态。
			if sender == LanRoom.HOST_ID:
				_hud.menu.urge_confirmed()
			else:
				_urge_ack.rpc_id(sender, _room.match_number)
			var lines := _rules.config.reminders # 文案由房主配置，客机只发送催促请求。
			var line := "快回来，草坪等你呢！" if lines.is_empty() else lines[randi_range(0, lines.size() - 1)].left(60) # 限制显示长度。
			if _pause_id == LanRoom.HOST_ID:
				_hud.menu.nudge(line)
			else:
				_nudge.rpc_id(_pause_id, line)
		return
	if action == MENU.Request.Pause:
		_set_pause(sender)
		_publish(true)
		return
	if action == MENU.Request.Surrender:
		_rules.surrender(sender)
		_publish(true)
		return
	# 未知操作没有副作用。
	var reason := "未知的战斗操作"
	match action:
		LanBattleHUD.Action.Collect:
			var item := _sync.find_sun(id) # 收取成功后本帧结束才会释放，仍可读取位置和面值。
			reason = _rules.collect(sender, item)
			if reason.is_empty():
				if sender == LanRoom.HOST_ID:
					_hud.fly_sun(item.global_position, item.sun_value, item.get_visual_sun_value())
				else:
					_pickup.rpc_id(sender, _room.match_number, item.global_position, item.sun_value, item.get_visual_sun_value())
		LanBattleHUD.Action.Shovel:
			reason = _rules.shovel(sender, target, id)
		LanBattleHUD.Action.Cannon:
			var columns := _field.plant_cell_manager.row_col.y # 真实草坪宽度，解码炮轮所在格。
			if id >= 0 and id < _field.plant_cell_manager.row_col.x * columns:
				reason = _rules.cannon(sender, Vector2i(floori(float(id) / columns), id % columns), target)
		LanBattleHUD.Action.CollectCoin:
			reason = _rules.collect_coin(sender, _sync.find_coin(id))
		LanBattleHUD.Action.Plant, LanBattleHUD.Action.Deploy:
			reason = _rules.play_card(sender, action == LanBattleHUD.Action.Plant, id, target, wave)
	if reason.is_empty():
		if action in [LanBattleHUD.Action.Plant, LanBattleHUD.Action.Deploy]:
			# 两边的种植粒子保持静音，只有房主确认成功的操作才向本人播放；不写全体广播队列。
			if sender == LanRoom.HOST_ID:
				SoundManager.play_sfx_with_pool(SoundManager.SFXOtherMap[&"plant1"], true)
			else:
				_hear.rpc_id(sender, _room.match_number, PackedInt32Array([_sounds.find(SoundManager.SFXOtherMap[&"plant1"])]))
		_publish(true)
	elif sender == LanRoom.HOST_ID:
		_hud.tell(reason)
	else:
		_rejected.rpc_id(sender, reason)



## 记录房主战斗中的 [param stream]；种植和僵尸投放只在确认入口定向播放，不广播。
func _remember_sound(stream: AudioStream) -> void:
	if _running and _pause_id == 0 and stream != SoundManager.SFXOtherMap[&"plant1"]:
		var index := _sounds.find(stream) # UI 点击等非角色音效不在表内。
		if index >= 0:
			_pending_sounds.append(index)


## 按 [param number] 过滤旧局的声音，[param sounds] 只解析本地白名单中的音效编号。
@rpc("authority", "call_remote", "reliable")
func _hear(number: int, sounds: PackedInt32Array) -> void:
	if number == _room.match_number and not _ended:
		for index: int in sounds: # 无需在客机再次发起攻击或伤害判定。
			if index >= 0 and index < _sounds.size():
				var clip := _sounds[index] # plant1 只会定向发给房主确认操作成功的客机本人。
				SoundManager.play_sfx_with_pool(clip, clip == SoundManager.SFXOtherMap[&"plant1"])


## [param number] 局的植物方收到拾取确认，从 [param point] 播放 [param value] 实际面值、[param visual_value] 原图形基准的飞行动画。
@rpc("authority", "call_remote", "reliable")
func _pickup(number: int, point: Vector2, value: int, visual_value: int) -> void:
	if number == _room.match_number and _running:
		_hud.fly_sun(point, value, visual_value)


## 只允许房主向暂停申请人转发选出的 [param line]，普通消息无法触发抖动。
@rpc("authority", "call_remote", "reliable")
func _nudge(line: String) -> void:
	if _running and _pause_id == multiplayer.get_unique_id():
		_hud.menu.nudge(line)


## 房主确认 [param number] 局的单次催促，操作方播放一次暂停提示音。
@rpc("authority", "call_remote", "reliable")
func _urge_ack(number: int) -> void:
	if _running and number == _room.match_number:
		_hud.menu.urge_confirmed()


## 将房主拒绝本次操作的 [param reason] 显示给客机。
@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	if not _ended:
		_hud.tell(reason)


## 从权威小车记录首次触发的波次和行，不改变小车原有行为。
func _record_mower() -> void:
	if _first_mower_wave >= 0:
		return
	for mower: Variant in _field.game_item_manager.gim_lawn_mover.all_lawn_movers: # 只记录已实际出动的小车。
		if is_instance_valid(mower) and mower.is_moving:
			_first_mower_wave = _rules.wave
			_first_mower_lane = mower.lane
			return


## 主机采集一帧。重要操作 [param confirmed] 使用可靠通道，普通帧独立传输，避免丢包阻塞后续位置。
func _publish(confirmed: bool) -> void:
	_record_mower()
	_frame += 1
	# 可靠操作帧不能推迟下一次例行采样，避免连续收光时运动快照节奏被打断。
	var now := Time.get_ticks_usec() # 单调真实时钟，掉帧后不集中补发积压的网络包。
	var period := HEARTBEAT_USEC if _pause_id != 0 else SNAPSHOT_USEC # 暂停改用稀疏心跳。
	if _frame == 1 or _next_frame_usec > now + period:
		_next_frame_usec = now + period
	elif now >= _next_frame_usec:
		_next_frame_usec += period
		if _next_frame_usec <= now:
			_next_frame_usec = now + period
	# 规则与实体来自同一物理时刻，主机界面也使用这份快照。
	var state := _rules.snapshot()
	state.match_number = _room.match_number
	state.pause_id = _pause_id
	state.elapsed = _elapsed
	var entities := _sync.capture() # 本帧全部可见实体的定长记录。
	if not _sync.capture_completed():
		return # 采集中断的默认空数组不是合法空场，也不消费尚未发送的演出事件。
	if state.get("phase", -1) == LanDefenseRules.Phase.Finished:
		state.first_mower_wave = _first_mower_wave
		state.first_mower_lane = _first_mower_lane
		state.remaining_mowers = 0
		for mower: Variant in _field.game_item_manager.gim_lawn_mover.all_lawn_movers: # 尚未触发的小车才算剩余防线。
			if is_instance_valid(mower) and not mower.is_moving and not mower.is_destroyed and not mower.is_queued_for_deletion():
				state.remaining_mowers += 1
		state.fall = _field.last_fall
		if is_instance_valid(_field.intruder):
			state.intruder = _field.intruder.get_meta(LanFieldSync.ID_KEY, 0)
			state.intruder_type = _field.intruder.zombie_type
			state.intruder_lane = _field.intruder.lane
	if not _valid_snapshot_payload(state, entities):
		return # 非完整规则或非定长实体数据不得离开权威端。
	if _sync.take_magnet_change():
		confirmed = true # 磁吸物首次出现和消化/移除不可依赖偶然收到的普通帧。
	var effects := _sync.take_effects() # 同一批次只在一个可靠消息中发送。
	if not effects.is_empty():
		state.effects = effects
		if not _valid_snapshot_payload(state, entities):
			return
		confirmed = true
	if not _pending_sounds.is_empty():
		_hear.rpc_id(_room.guest_id, _room.match_number, _pending_sounds)
		_pending_sounds.clear()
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


## 检查 [param state] 的现有协议必需字段、类型与波次边界，以及 [param entities] 的定长结构。[br]
## 完整空棋盘是合法数据；字段缺失、非有限时钟或不完整记录则不得刷新、清空或触发旧演出。
static func _valid_snapshot_payload(state: Dictionary, entities: PackedInt32Array) -> bool:
	if entities.size() % LanFieldSync.Slot.SIZE != 0:
		return false
	for key: String in ["match_number", "pause_id", "phase", "wave", "quota", "sun", "alive", "winner", "coins"]: # 规则快照与网络控制的整数必需字段。
		if not state.get(key) is int:
			return false
	for key: String in ["seconds", "wave_elapsed", "elapsed"]: # 时钟必须是有限、非负的游戏秒。
		var value: Variant = state.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) < 0.0:
			return false
	for key: String in ["plants", "zombies", "plant_costs", "deployed", "stock_used"]: # 卡槽、冷却、费用及库存的必需映射。
		if not state.get(key) is Dictionary:
			return false
	if not state.get("used") is PackedInt32Array or state.used.size() != ClassicDefenseConfig.WAVE_COUNT or not state.get("surrendered") is bool:
		return false
	if state.wave < 0 or state.wave >= state.used.size() or state.phase not in [LanDefenseRules.Phase.Preparing, LanDefenseRules.Phase.Deploying, LanDefenseRules.Phase.Clearing, LanDefenseRules.Phase.Finished]:
		return false
	if state.winner not in [BattleModeBase.Faction.None, BattleModeBase.Faction.Plant, BattleModeBase.Faction.Zombie]:
		return false
	if state.phase == LanDefenseRules.Phase.Finished:
		if not state.get("fall") is Vector2 or not state.fall.is_finite():
			return false
		for key: String in ["first_mower_wave", "first_mower_lane", "remaining_mowers"]: # 终局统计同一权威帧产生。
			if not state.get(key) is int:
				return false
	if state.has("effects"):
		if not state.effects is Array:
			return false
		for event: Variant in state.effects: # 可靠消息的爆炸或死亡须是已有协议允许的基本记录。
			if not event is Array or event.size() < 5 or not event[0] is int or not event[1] is int or not event[2] is int or not event[3] is int or not event[4] is Vector2 or not event[4].is_finite():
				return false
			if event[0] == LanFieldSync.Kind.Zombie:
				if event.size() < 7 or not event[5] is int or not event[6] is int or (event.size() > 7 and not event[7] is bool):
					return false
			elif event[0] != LanFieldSync.Kind.Plant:
				return false
	return true


## 接收可靠帧 [param serial]，其中 [param state] 包含阶段与胜负，[param entities] 为对应实体。
@rpc("authority", "call_remote", "reliable")
func _confirm(serial: int, state: Dictionary, entities: PackedInt32Array) -> void:
	if not _valid_snapshot_payload(state, entities):
		return # 无效消息不可先执行死亡或爆炸再丢弃位置帧。
	# 位置快照即便被更新的普通帧超越，同一可靠通道中的一次性演出仍需按序播放。
	if not _ended and _sync != null and state.match_number == _room.match_number and state.has("effects"):
		_sync.replay(state.effects)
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
	if _room.is_host or _ended or _field == null or serial <= _frame or not _valid_snapshot_payload(state, entities) \
			or state.match_number != _room.match_number:
		return
	_last_packet_usec = Time.get_ticks_usec()
	_start_clock()
	_hud.show_stall(false)
	_running = true
	_frame = serial
	_set_pause(state.pause_id)
	_sync.display(entities, state.phase == LanDefenseRules.Phase.Finished or _pause_id != 0, state.elapsed)
	_show(state, entities)


## 刷新 [param state] 与 [param entities]。终局只冻结本场草坪，房间网络和退出操作继续可用。
func _show(state: Dictionary, entities: PackedInt32Array) -> void:
	if _hud._state.is_empty():
		print("[LAN] 开始同步战场")
		_hud.show()
		_hud.set_process_input(true)
	if state.phase != LanDefenseRules.Phase.Finished:
		_wave_music.present(state, _field.ui_remind_word)
	_hud.refresh(state, entities)
	if state.phase == LanDefenseRules.Phase.Finished:
		print("[LAN] 对战结束，局号 ", _room.match_number, "，波次 ", state.wave + 1, "，获胜阵营 ", state.winner)
		_ended = true
		_running = false
		_restore_clock()
		_field.main_game_progress = MainGameManager.E_MainGameProgress.GAME_OVER
		_field.process_mode = Node.PROCESS_MODE_DISABLED
		_present_end(state)


## 按可靠终局 [param state] 选择演出路径，房主已确定胜方，不再推进战斗。
func _present_end(state: Dictionary) -> void:
	if not is_inside_tree():
		return
	_wave_music.finish_cues()
	if state.surrendered:
		_show_result()
		return
	if state.winner == BattleModeBase.Faction.Zombie:
		_wave_music.stop_music()
		_sync.enter_house(state.get("intruder", 0), state.get("intruder_type", 1))
		_field.camera_2d.process_mode = Node.PROCESS_MODE_ALWAYS
		await get_tree().create_timer(1.0).timeout
		_field.camera_2d.move_to(Vector2(-200, 0), 2.0)
		_play_ending(preload("res://assets/audio/SFX/progress/losemusic.ogg"))
		await get_tree().create_timer(3.0).timeout
		_play_ending(preload("res://assets/audio/SFX/progress/scream.ogg"))
		_field.ui_remind_word.reparent(_hud, false)
		_field.ui_remind_word.zombie_won_word_appear()
		await get_tree().create_timer(2.0).timeout
		_field.ui_remind_word.hide()
		_show_result()
	else:
		_drop_trophy(state.fall)


## 在最后一个敌人的世界坐标 [param point] 掉落奖杯。两端使用同一抛物线，边缘奖杯落回可点区域。
func _drop_trophy(point: Vector2) -> void:
	_trophy = SceneRegistry.TROPHY.instantiate()
	_trophy.presentation_only = true
	_hud.add_child(_trophy)
	_trophy.position = get_viewport().get_canvas_transform() * point
	var landing := _trophy.position.clamp(Vector2(165, 130), Vector2(910, 537)) # 逻辑屏幕内落点。
	_drop = _trophy.create_tween().set_parallel()
	_drop.tween_property(_trophy, "position:x", landing.x, 1.0)
	_drop.tween_property(_trophy, "position:y", landing.y - 55.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_drop.tween_property(_trophy, "position:y", landing.y, 0.5).set_delay(0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_trophy.get_node("TrophyButton").disabled = not _hud._plants
	_trophy.pickup_requested.connect(_claim_trophy)
	if _room.is_host:
		get_tree().create_timer(5.0, true, false, true).timeout.connect(_award)


## 植物方手动收取，客机只上报局号。
func _claim_trophy() -> void:
	if _hud._plants and not _collected:
		if _room.is_host:
			_award()
		else:
			_claim.rpc_id(LanRoom.HOST_ID, _room.match_number)


## 房主校验请求的 [param number] 和发送者的阵营，攻击方不能代领。
@rpc("any_peer", "call_remote", "reliable")
func _claim(number: int) -> void:
	if _room.is_host and number == _room.match_number and multiplayer.get_remote_sender_id() == _room.plant_id:
		_award()


## 手动收取和五秒超时共用此入口，只发送一次可靠确认。
func _award() -> void:
	if not _collected and is_instance_valid(_trophy) and _room.guest_id != 0:
		_collect.rpc_id(_room.guest_id, _room.match_number)
		_collect(_room.match_number)


## 展示第 [param number] 局奖杯收取动画，仅播放单机特效，不发送单机通关事件。
@rpc("authority", "call_remote", "reliable")
func _collect(number: int) -> void:
	if _collected or not _ended or number != _room.match_number or _hud._state.surrendered:
		return
	if not is_instance_valid(_trophy):
		return
	_collected = true
	_wave_music.stop_music()
	_drop.kill()
	_trophy.play_pickup(get_viewport().get_visible_rect().size * 0.5)
	await get_tree().create_timer(5.0).timeout
	_trophy.queue_free()
	_show_result()


## 通过原版音效总线播放本局的 [param stream]，再战或离开会自动停止。
func _play_ending(stream: AudioStream) -> void:
	_ending_sound.stream = stream
	_ending_sound.play()


## 显示各自视角的结果，停止背景音乐。投降不触发草坪动画，仅使用对应阵营的本地音效。
func _show_result() -> void:
	if _result_ready:
		return
	_result_ready = true
	var state := _hud._state # 已冻结的终局快照。
	var defended: bool = state.winner == BattleModeBase.Faction.Plant # 共用获胜阵营。
	var won := defended == _hud._plants # 本人胜负。
	var reason := "植物守住了全部进攻" if defended else "僵尸突破防线，进入了房子" # 双方共享自然终局原因。
	if state.surrendered:
		reason = "对方已投降" if won else "你已投降"
	_hud.menu.show()
	var first := "小推车：未触发" # 双方读取同一份终局统计。
	if state.get("first_mower_wave", -1) >= 0:
		first = "首辆小车：第%d波 · 第%d行" % [state.first_mower_wave + 1, state.first_mower_lane + 1]
	var counts := PackedStringArray() # 逐波实际主动部署量，不含召唤物。
	for count: int in state.used:
		counts.append(str(count))
	var last := "剩余小车：%d" % state.get("remaining_mowers", 0) # 投降和守住时均报告当前剩余。
	if not state.surrendered and not defended and state.has("intruder_lane"):
		last = "突破路线：第%d行" % (state.intruder_lane + 1)
	_hud.menu.result(won, reason, "\n".join([first, "三波投放：" + " / ".join(counts), last]))
	_wave_music.stop_music()
	if state.surrendered:
		if not won:
			_play_ending(preload("res://assets/audio/SFX/progress/losemusic.ogg"))
		elif defended:
			_play_ending(preload("res://assets/audio/SFX/progress/winmusic.ogg"))
		else:
			_play_ending(preload("res://assets/audio/sounds/evillaugh.ogg"))


## 本人确认再战。仅结算界面开放，单方确认不会提前清空对局。
func _vote_again() -> void:
	if not _result_ready:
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
