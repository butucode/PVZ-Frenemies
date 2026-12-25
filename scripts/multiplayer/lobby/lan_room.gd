## 双人局域网房间。房主确认成员、准备状态及阵营，客户端只提交本人的入房和准备请求。
## 独立的多人接口管理大厅及其战场子树，退出时释放连接和对局引用。
extends Node
class_name LanRoom

## 网络状态变化后通知界面重新读取完整房间信息。
signal room_changed
## 两端各在首次收到本局阵营时发出一次，[param plant_player_id] 和 [param zombie_player_id] 分别为攻防双方中的植物和僵尸玩家编号。
signal factions_assigned(plant_player_id: int, zombie_player_id: int)

## 当前连接和准备阶段，阵营确定后不可再次切换准备状态。
enum Phase {
	Offline, ## 未连接，可创建或加入房间。
	Connecting, ## 等待连接建立和房主确认规则。
	Waiting, ## 房间已建立，等待另一名玩家或双方准备。
	Assigned, ## 已锁定阵营，房间保持连接并由当前玩法接管战场。
}

## ENet 服务器固定使用的玩家编号。
const HOST_ID: int = 1
## 默认 UDP 端口，两端可以一同改为其他可用端口。
const DEFAULT_PORT: int = 24567
## 房间消息格式或兼容性发生变化时递增。
const PROTOCOL_VERSION: int = 23
## 通用地图配置独立于玩法。
const MAPS := preload("res://scripts/multiplayer/resources/lan_map_catalog.gd")
## 房主滑杆的最低、最高档位；1 代表正常游戏时间。
const NORMAL_SPEED := 1
## 物理模拟加速的最高档位，超过范围的房间消息不生效。
const MAX_SPEED := 3
## 房间开关的稳定编号与控制台文字。只有登记的开关可同步，未开启的项目默认关闭。
const OPTION_LABELS := {"plant_hp": "显示植物血量", "zombie_hp": "显示僵尸血量"}
## 建连和入房确认的最长等待秒数，防止无响应的连接一直占用房间。
const JOIN_TIMEOUT: float = 10.0

## 在房间场景中指定玩法，网络层不依赖经典模式的波次和卡牌类型。
@export var mode_config: BattleModeConfig

## 本房间启用的开关，连同阵营一起锁定，再战沿用，关闭房间即清空。
var enabled_options := PackedStringArray()
## 房主确定的整数对局速率。仅在布防和战斗生效，再战保留、解散恢复正常。
var match_speed: int = NORMAL_SPEED
## 房主在等待房间内设置的地图选项，-1 表示随机。
var map_choice: int = MAPS.DEFAULT
## 对局开始时由房主锁定，双方准备前没有实际地图。
var active_map_id: int = MAPS.UNSET

## 界面读取的本地房间阶段。
var phase: Phase = Phase.Offline
## 本机是否为正在监听的房主。
var is_host: bool = false
## 自动建房仅建立一个监听所有 IPv4 网卡的服务器；地址仍保存供高级连接参考。
var automatic_host := false
## 本局房主监听的 IPv4 地址。
var address: String = ""
## 当前连接的 UDP 端口。
var port: int = DEFAULT_PORT
## 已完成入房确认的客机编号，0 表示空位。
var guest_id: int = 0
## 显示在房主席位的游戏昵称。
var host_name: String = ""
## 显示在第二个席位的游戏昵称。
var guest_name: String = ""
## 房主本人的准备状态。
var host_ready: bool = false
## 房主已确认的客机准备状态。
var guest_ready: bool = false
## 植物方玩家编号，0 表示尚未抽签。
var plant_id: int = 0
## 仅房主持有负责选卡和战斗裁决的实例，客机使用同步的阵营结果。
var active_match: BattleModeBase
## 当前连接内由主机递增的局号。新一局的控制器据此拒绝上一局的迟到帧。
var match_number := 0
## 返回大厅或对方离开时显示的说明；正常连接时为空。
var notice: String = ""
## 客机是否已完成底层连接，用于区分地址不可达与等待规则确认两类超时。
var checking_rules := false

## 在大厅子树内收发可靠消息，保留场景树默认多人接口。
var _api := SceneMultiplayer.new()
## 已建立传输连接、尚未完成规则校验的客机编号，0 表示无人待确认。
var _pending_id: int = 0
## 本次连接的本地游戏昵称，连接完成后随入房请求送出。
var _nickname: String = ""
## 负责连接和规则握手超时，不限制正常等待玩家准备的时间。
@onready var _timeout: Timer = $JoinTimeout


## 以父节点大厅为网络根，使两端使用相同的相对路径 [code]Room[/code]，关闭不需要的客机间转发。
func _enter_tree() -> void:
	_api.server_relay = false
	get_tree().set_multiplayer(_api, get_parent().get_path())


## 网络回调只绑定一次，房间内退出重连时复用该接口。
func _ready() -> void:
	_api.peer_connected.connect(_on_peer_connected)
	_api.peer_disconnected.connect(_on_peer_disconnected)
	_api.connected_to_server.connect(_on_connected)
	_api.connection_failed.connect(_on_connection_failed)
	_api.server_disconnected.connect(_on_server_disconnected)
	_timeout.timeout.connect(_on_timeout)


## 离开大厅或关闭游戏时移除本子树的接口，避免下次进入仍持有上次的连接。
func _exit_tree() -> void:
	_close()
	get_tree().set_multiplayer(null, get_parent().get_path())


## 检查 [param ip] 是否为可用于单播的 IPv4 地址，允许同机双开使用回环地址。
static func is_valid_address(ip: String) -> bool:
	if not ip.is_valid_ip_address() or ip.contains(":"):
		return false
	# 首段排除未指定、组播及保留地址。
	var first := ip.get_slice(".", 0).to_int()
	return first > 0 and first < 224


## 使用 [param ip] 和 [param udp_port] 为 [param nickname] 建房或申请加入。[br]
## [param host] 为真时最多接纳一名客机；[param listen_all] 仅在自动建房时监听所有 IPv4 网卡。返回空字符串表示已开始，
## 客机仍需等待房主确认。立即失败时返回原因，不占用房间。
func open_room(host: bool, ip: String, udp_port: int, nickname: String, listen_all: bool = false) -> String:
	if phase != Phase.Offline:
		return "请先离开当前房间。"
	if not is_valid_address(ip):
		return "请输入有效的 IPv4 地址。"
	if udp_port < 1 or udp_port > 65535:
		return "端口应在 1 至 65535 之间。"
	if mode_config == null or not mode_config.validate().is_empty():
		return "对战配置无效，请检查本地玩法资源。"
	# 只有底层创建成功后才交给房间接口轮询。
	var peer := ENetMultiplayerPeer.new()
	if host:
		peer.set_bind_ip("0.0.0.0" if listen_all else ip)
		if peer.create_server(udp_port, 1) != OK:
			return "建房失败，请检查本机地址或更换端口。"
	elif peer.create_client(ip, udp_port) != OK:
		return "连接失败，请检查房主地址和端口。"
	notice = ""
	address = ip
	port = udp_port
	is_host = host
	automatic_host = host and listen_all
	_nickname = _display_name(nickname)
	if host:
		host_name = _nickname
		phase = Phase.Waiting
	else:
		phase = Phase.Connecting
		_timeout.start(JOIN_TIMEOUT)
	_api.multiplayer_peer = peer
	print("[LAN] ", "正在监听" if host else "请求连接", "，协议 ", PROTOCOL_VERSION, "，端口 ", port)
	room_changed.emit()
	return ""


## 仅空闲的房主回答局域网发现请求，已占位或正在握手的房间不再展示。
func discovery_info() -> Dictionary:
	if not is_host or phase != Phase.Waiting or guest_id != 0 or _pending_id != 0:
		return {}
	return {
		"nickname": host_name, "port": port, "protocol": PROTOCOL_VERSION,
		"mode": str(mode_config.get_mode_id()), "mode_name": mode_config.display_name
	} if mode_config != null else {}

## 将 [param nickname] 限定为单行游戏昵称，空白名称使用统一占位。
func _display_name(nickname: String) -> String:
	# 限制远端提供的文本长度，避免跨行或影响准备状态栏。
	var clean := nickname.replace("\n", " ").replace("\r", " ").strip_edges().left(12)
	return "玩家" if clean.is_empty() else clean


## 房主为新连接 [param id] 留出规则确认时间，未通过校验前不能参与准备。
func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	if guest_id != 0 or _pending_id != 0:
		_api.disconnect_peer(id)
		return
	_pending_id = id
	_timeout.start(JOIN_TIMEOUT)
	print("[LAN] 客机已连接，等待规则核对")


## 客机建立连接后发送自己的昵称、协议版本和规则，等待首份房间状态。
func _on_connected() -> void:
	if phase == Phase.Connecting:
		checking_rules = true
		_timeout.start(JOIN_TIMEOUT)
		room_changed.emit()
		print("[LAN] 已连接房主，正在核对规则")
		# 传输已连接时仍可能出现消息发送失败，直接返回明确的错误原因。
		var result := rpc_id(HOST_ID, &"_request_join", _nickname, PROTOCOL_VERSION, mode_config.get_mode_id(), _join_rules())
		if result != OK:
			leave_room.call_deferred("无法发送入房请求，请重试。")


## 房主按实际发送者确认 [param nickname]、[param version]、[param mode_id] 和 [param rules]。
## 规则不一致时通知客机退出，未完成握手的连接由超时回调兜底释放。
@rpc("any_peer", "call_remote", "reliable")
func _request_join(nickname: String, version: int, mode_id: StringName, rules: PackedByteArray) -> void:
	# 不允许已入房玩家反复申请加入来重置已分配的阵营。
	var sender := _api.get_remote_sender_id()
	if not is_host or phase != Phase.Waiting or sender != _pending_id or guest_id != 0:
		return
	if version != PROTOCOL_VERSION or mode_id != mode_config.get_mode_id() or rules != _join_rules():
		_reject_join.rpc_id(sender)
		return
	_timeout.stop()
	_pending_id = 0
	guest_id = sender
	guest_name = _display_name(nickname)
	notice = ""
	print("[LAN] 规则核对通过，等待双方准备")
	_publish()


## 仅接受房主发出的入房拒绝，保留提示以便用户调整版本或配置。
@rpc("authority", "call_remote", "reliable")
func _reject_join() -> void:
	if phase == Phase.Connecting:
		leave_room("双方版本或玩法配置不一致，请使用相同的游戏和配置。")


## 核对玩法与地图规则的组合签名；房间地图选择由房主另行同步。
func _join_rules() -> PackedByteArray:
	return var_to_bytes([mode_config.get_room_rules(), MAPS.signature()])


## 房主在等待阶段选择 [param choice]；不取消已有客机的准备状态。
func set_map_choice(choice: int) -> void:
	if not is_host or phase != Phase.Waiting or not can_edit_options() or not MAPS.selection_valid(choice) or choice == map_choice:
		return
	map_choice = choice
	if guest_id != 0:
		_publish()
	else:
		room_changed.emit()


## 建房前可预设选项，建房后仅未准备的房主能调整，客机始终以房主发布的状态为准。
func can_edit_options() -> bool:
	return phase == Phase.Offline or (is_host and phase == Phase.Waiting and not host_ready)


## 按 [param enabled] 切换已注册的 [param key]。只有实际变更才通知当前客机，不写单机配置。
func set_option(key: String, enabled: bool) -> void:
	if not can_edit_options() or not OPTION_LABELS.has(key) or enabled_options.has(key) == enabled:
		return
	if enabled:
		enabled_options.append(key)
	else:
		enabled_options.remove_at(enabled_options.find(key))
	if guest_id != 0:
		_publish()


## 设置对局速率 [param speed]。与房间开关共用权限；未连接客机也能及时更新房主大厅显示。
func set_match_speed(speed: int) -> void:
	if not can_edit_options() or speed < NORMAL_SPEED or speed > MAX_SPEED or speed == match_speed:
		return
	match_speed = speed
	if is_host and guest_id != 0:
		_publish()
	else:
		room_changed.emit()


## 仅在双方已入房且未抽签时接受本机的 [param ready_state]，客机等待房主回传确认。
func set_local_ready(ready_state: bool) -> void:
	if phase != Phase.Waiting or guest_id == 0:
		return
	if is_host:
		host_ready = ready_state
		_resolve_ready()
	else:
		_request_ready.rpc_id(HOST_ID, ready_state)


## 房主只允许已确认的客机修改自己的 [param ready_state]，过期或重复请求不能重抽阵营。
@rpc("any_peer", "call_remote", "reliable")
func _request_ready(ready_state: bool) -> void:
	if not is_host or phase != Phase.Waiting or guest_id == 0 or _api.get_remote_sender_id() != guest_id:
		return
	guest_ready = ready_state
	_resolve_ready()


## 双方准备完成后仅房主创建一次对局。创建失败则撤销双方准备，避免卡在不可操作的状态。
func _resolve_ready() -> void:
	notice = ""
	if host_ready and guest_ready:
		var selected := MAPS.resolve(map_choice) # 随机只在房主这一处执行，每次开局独立。
		active_match = mode_config.create_match(HOST_ID, guest_id, selected)
		if active_match == null:
			host_ready = false
			guest_ready = false
			notice = "创建对局失败，请检查房间配置。"
		else:
			active_map_id = selected
			match_number += 1
			plant_id = active_match.get_player_id(BattleModeBase.Faction.Plant)
			phase = Phase.Assigned
	_publish()


## 房主向唯一的客机可靠发送完整状态，本地直接刷新，不重复执行远程调用。
func _publish() -> void:
	_receive_room.rpc_id(guest_id, guest_id, host_name, guest_name, host_ready, guest_ready, plant_id, match_number, enabled_options, match_speed, map_choice, active_map_id)
	_notify_state()


## 客机只应用房主确认的席位 [param id]、昵称 [param host_label] 和 [param guest_label]、
## 准备状态 [param host_confirmed] 和 [param guest_confirmed]、植物方编号 [param defender] 及局号 [param number]。
## [param options] 仅携带已开启的房间选项，[param speed] 为整数对局速率；分配阵营后忽略迟到的房间消息。
@rpc("authority", "call_remote", "reliable")
func _receive_room(id: int, host_label: String, guest_label: String, host_confirmed: bool,
		guest_confirmed: bool, defender: int, number: int, options: PackedStringArray, speed: int, choice: int, resolved: int) -> void:
	if is_host or phase not in [Phase.Connecting, Phase.Waiting] or id != _api.get_unique_id():
		return
	if speed < NORMAL_SPEED or speed > MAX_SPEED:
		return
	if defender not in [0, HOST_ID, id] or (defender != 0) != (host_confirmed and guest_confirmed):
		return
	if not MAPS.selection_valid(choice):
		return
	if defender == 0 and resolved != MAPS.UNSET:
		return
	if defender != 0 and (not MAPS.concrete_valid(resolved) or (choice != MAPS.RANDOM and resolved != choice)):
		return
	_timeout.stop()
	checking_rules = false
	match_speed = speed
	map_choice = choice
	active_map_id = resolved
	enabled_options.clear()
	for key: String in OPTION_LABELS: # 只接受双方版本支持的房间开关。
		if options.has(key):
			enabled_options.append(key)
	guest_id = id
	host_name = _display_name(host_label)
	guest_name = _display_name(guest_label)
	host_ready = host_confirmed
	guest_ready = guest_confirmed
	plant_id = defender
	match_number = number
	phase = Phase.Waiting if plant_id == 0 else Phase.Assigned
	_notify_state()


## 两端共用状态通知顺序，阵营明确后才允许下一阶段接收本局的两个玩家编号。
func _notify_state() -> void:
	room_changed.emit()
	if phase == Phase.Assigned:
		print("[LAN] 第 ", match_number, " 局阵营已分配，进入选卡")
		factions_assigned.emit(plant_id, guest_id if plant_id == HOST_ID else HOST_ID)


## 当前玩法已确认双方同意再来一局。仅房主能结束指定的 [param number]，复用原连接重新抽签。
func restart_match(number: int) -> void:
	if not is_host or phase != Phase.Assigned or guest_id == 0 or number != match_number:
		return
	_return_to_seats.rpc_id(guest_id, number)
	_return_to_seats(number)
	# 两次同意视为双方再次准备，使用当前配置重新创建独立的对局。
	_resolve_ready()


## 收起局号 [param number] 对应的旧场地，保留座位及已确认的准备状态。
## 同一可靠通道中，下一个房间快照负责装入新场景。
@rpc("authority", "call_remote", "reliable")
func _return_to_seats(number: int) -> void:
	if phase != Phase.Assigned or number != match_number:
		return
	active_match = null
	active_map_id = MAPS.UNSET
	plant_id = 0
	phase = Phase.Waiting
	room_changed.emit()


## 房主回收断开的 [param id] 所占席位，清除旧对局并继续监听原端口。
func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	if id == _pending_id:
		_pending_id = 0
		_timeout.stop()
	elif id == guest_id:
		_clear_seats()
		phase = Phase.Waiting
		notice = "对方已离开，等待新的玩家加入。"
		room_changed.emit()


## 客机未能建立连接时返回可重试的大厅。
func _on_connection_failed() -> void:
	if phase == Phase.Connecting:
		leave_room("无法连接，房间可能已满或房主未开房。")


## 客机失去服务器时结束本局，不在本地继续分配阵营。
func _on_server_disconnected() -> void:
	if not is_host and phase != Phase.Offline:
		leave_room("与房主的连接已断开。")


## 建连超时仅清理未确认的连接，已就绪的房主继续等待新玩家。
func _on_timeout() -> void:
	if phase == Phase.Connecting:
		leave_room("已连上房主，但规则核对超时。" if checking_rules else "未连上房主，请检查 IP、端口和房间空位。")
	elif is_host and _pending_id != 0:
		_api.disconnect_peer(_pending_id)
		_pending_id = 0


## 离开房间并刷新界面；[param message] 为空时表示主动退出或取消连接。
func leave_room(message: String = "") -> void:
	print("[LAN] ", "已离开房间" if message.is_empty() else message)
	_close()
	notice = message
	room_changed.emit()


## 清除与上一位客机相关的全部状态，保留房主昵称和监听地址。
func _clear_seats() -> void:
	checking_rules = false
	match_number = 0
	_pending_id = 0
	guest_id = 0
	guest_name = ""
	host_ready = false
	guest_ready = false
	plant_id = 0
	active_match = null
	active_map_id = MAPS.UNSET


## 先解除回调来源再关闭底层连接，允许同一个大厅再次建房或加入。
func _close() -> void:
	_timeout.stop()
	phase = Phase.Offline
	is_host = false
	automatic_host = false
	# 脱离多人接口后仍需显式关闭 ENet，释放本地监听端口。
	var peer := _api.multiplayer_peer
	_api.multiplayer_peer = null
	if peer != null:
		peer.close()
	_clear_seats()
	enabled_options.clear()
	match_speed = NORMAL_SPEED
	map_choice = MAPS.DEFAULT
	host_name = ""
	address = ""
	_nickname = ""
