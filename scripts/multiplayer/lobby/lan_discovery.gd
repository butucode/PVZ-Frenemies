## 局域网空房查询。独立 UDP 小报文，不建立对局连接，也不进行地址扫描。
extends Node

## 房间列表新增、更新或过期时通知大厅刷新。
signal rooms_changed

## 与 ENet 对战端口独立的固定发现端口。
const DISCOVERY_PORT := 24568
## 发现协议独立于对战握手的版本号。
const MAGIC := "PVZF-LAN-1"
## 查询间隔及房间过期时间（真实毫秒）。
const QUERY_INTERVAL := 1000
## 房间在此时限内没有回应就从列表移除（真实毫秒）。
const ROOM_TTL := 3500
## 限制报文和每帧处理量，避免无效数据占用界面。
const MAX_PACKET := 512
## 单个套接字每帧最多处理的报文数。
const MAX_PER_FRAME := 32
## 限制列表容量。
const MAX_ROOMS := 32

## 房主接收查询的监听套接字。
var _listener: PacketPeerUDP
## 高级手动建房时使用指定地址回复，避免公布未监听的网卡。
var _reply: PacketPeerUDP
## 由房间提供其最新状态；空字典表示暂不可加入。
var _advertise: Callable
## 同一房间的随机标识，用来合并多网卡响应。
var _room_id := ""
## 每张网卡各有一个短报文查询套接字。
var _searchers: Array[PacketPeerUDP] = []
## 查询目标，与搜索套接字一一对应。
var _targets := PackedStringArray()
## 当前搜索的随机标识，用来拒绝旧查询的迟到响应。
var _nonce := ""
## 当前发现端口及下一次查询的真实时间。
var _query_port := DISCOVERY_PORT
## 下一次查询的真实毫秒时间。
var _next_query := 0
## 按房间标识索引的发现信息。
var _rooms: Dictionary = {}


## 枚举有效 IPv4 及网卡名称，真实网卡优先，回环始终保留供同机双开。
static func local_interfaces() -> Array[Dictionary]:
	# 按地址去重，保留操作系统提供的网卡友好名称。
	var result: Array[Dictionary] = []
	var seen := PackedStringArray()
	for info: Dictionary in IP.get_local_interfaces():
		var friendly := str(info.get("friendly", info.get("name", "网卡"))) # Windows 和其他平台名称字段可能不同。
		var lower := friendly.to_lower() + " " + str(info.get("name", "")).to_lower() # 用于识别虚拟网卡。
		var virtual := false # 虚拟网卡仍可手动选；自动查询不向 VPN/TUN 发广播。
		for word: String in ["tun", "tap", "singbox", "v2ray", "vpn", "virtual", "vmware", "hyper-v", "wsl", "docker", "loopback"]:
			if lower.contains(word):
				virtual = true
				break
		for ip: String in info.get("addresses", []):
			if not LanRoom.is_valid_address(ip) or ip.begins_with("127.") or seen.has(ip):
				continue
			seen.append(ip)
			var link_local := ip.begins_with("169.254.") # 未从 DHCP 获取地址的网卡仍可能用于直连。
			result.append({"ip": ip, "name": friendly, "virtual": virtual, "rank": 2 if link_local else (1 if virtual else 0)})
	# 个别平台的接口列表缺少名称，仍提供地址列表中的未登记 IPv4。
	for ip: String in IP.get_local_addresses():
		if LanRoom.is_valid_address(ip) and not ip.begins_with("127.") and not seen.has(ip):
			seen.append(ip)
			result.append({"ip": ip, "name": "网卡", "virtual": false, "rank": 2 if ip.begins_with("169.254.") else 1})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank < b.rank)
	result.append({"ip": "127.0.0.1", "name": "同机", "virtual": false, "rank": 3})
	return result


## 开始回答发现请求。[param provider] 返回当前房间信息；[param source_ip] 不为空表示手动单网卡监听。
## [param discovery_port] 与 [param bind_ip] 可用于独立的回环测试。
func start_host(provider: Callable, source_ip: String = "", discovery_port: int = DISCOVERY_PORT, bind_ip: String = "0.0.0.0") -> bool:
	stop()
	_listener = PacketPeerUDP.new()
	if _listener.bind(discovery_port, bind_ip) != OK:
		stop()
		return false
	# 高级建房从实际绑定的游戏 IP 回复，而非由路由选择可能不可达的地址。
	if not source_ip.is_empty():
		_reply = PacketPeerUDP.new()
		if _reply.bind(0, source_ip) != OK:
			stop()
			return false
	_advertise = provider
	_room_id = Crypto.new().generate_random_bytes(16).hex_encode()
	set_process(true)
	return true


## 开始主动发现。默认按非虚拟 IPv4 网卡发送一次有限广播并搜索同机房间。
## [param addresses] 非空时只查询指定地址，供独立回环测试；[param discovery_port] 指定监听端口。
func start_search(addresses: PackedStringArray = PackedStringArray(), discovery_port: int = DISCOVERY_PORT) -> bool:
	stop()
	_query_port = discovery_port
	_nonce = Crypto.new().generate_random_bytes(16).hex_encode()
	if addresses.is_empty():
		for item: Dictionary in local_interfaces():
			if not item.virtual:
				addresses.append(item.ip)
	for ip: String in addresses:
		if not LanRoom.is_valid_address(ip):
			continue
		var peer := PacketPeerUDP.new() # 绑定源地址，向对应网卡发出有限广播。
		if peer.bind(0, ip) != OK:
			continue
		peer.set_broadcast_enabled(true)
		_searchers.append(peer)
		_targets.append("127.0.0.1" if ip.begins_with("127.") else "255.255.255.255")
	_next_query = 0
	set_process(not _searchers.is_empty())
	return not _searchers.is_empty()


## 关闭所有网络套接字；离页、建连、离房或场景退出时都调用，释放端口。
func stop() -> void:
	if _listener != null:
		_listener.close()
	if _reply != null:
		_reply.close()
	_listener = null
	_reply = null
	_advertise = Callable()
	for peer: PacketPeerUDP in _searchers:
		peer.close()
	_searchers.clear()
	_targets.clear()
	_rooms.clear()
	_nonce = ""
	set_process(false)


## 当前是否在等待询问。
func is_hosting() -> bool:
	return _listener != null


## 当前是否正在搜索。
func is_searching() -> bool:
	return not _searchers.is_empty()


## 返回当前发现的房间副本，界面单击前重新获取以避免过期房间。
func get_rooms() -> Array:
	return _rooms.values().duplicate(true)


## 场景离开时显式关闭 UDP。
func _exit_tree() -> void:
	stop()


## 使用真实时间处理搜索和过期，不受对战倍速影响。[param _delta] 未使用。
func _process(_delta: float) -> void:
	if _listener != null:
		_answer_queries()
	if _searchers.is_empty():
		return
	var now := Time.get_ticks_msec() # 搜索时间使用单调时钟。
	if now >= _next_query:
		_next_query = now + QUERY_INTERVAL
		var packet := JSON.stringify({"magic": MAGIC, "type": "query", "nonce": _nonce}).to_utf8_buffer() # 查询不携带玩家个人信息。
		for index: int in _searchers.size():
			var peer := _searchers[index] # 对应当前网卡的已绑定查询套接字。
			if peer.set_dest_address(_targets[index], _query_port) == OK:
				peer.put_packet(packet)
	var changed := _receive_rooms(now) # 有新增、变化或过期才刷新 UI。
	for key: String in _rooms.keys():
		if now - int(_rooms[key].seen) > ROOM_TTL:
			_rooms.erase(key)
			changed = true
	if changed:
		rooms_changed.emit()


## 只解析小型 JSON 字典，不允许数据包实例化对象。[param bytes] 为原始 UDP 数据。
func _decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() > MAX_PACKET or bytes.is_empty():
		return {}
	var parser := JSON.new() # 单独检查解析结果，垃圾报文直接丢弃。
	if parser.parse(bytes.get_string_from_utf8()) != OK:
		return {}
	var value: Variant = parser.data
	return value if value is Dictionary and value.get("magic") == MAGIC else {}


## 空闲房主只响应有效查询，回复到包的实际来源而不是报文内的地址。
func _answer_queries() -> void:
	for _index: int in mini(_listener.get_available_packet_count(), MAX_PER_FRAME):
		var data := _decode(_listener.get_packet()) # 当前已检查报文大小及格式。
		var ip := _listener.get_packet_ip() # 查询的实际来源地址。
		var reply_port := _listener.get_packet_port() # 查询的实际来源端口。
		var nonce: Variant = data.get("nonce") # 原样返回查询随机标识。
		if data.get("type") != "query" or not nonce is String or nonce.length() != 32 or not LanRoom.is_valid_address(ip):
			continue
		var info: Dictionary = _advertise.call() if _advertise.is_valid() else {} # 即时读取空闲房间信息。
		if info.is_empty():
			continue
		info.merge({"magic": MAGIC, "type": "room", "nonce": nonce, "id": _room_id}, true)
		var peer := _reply if _reply != null else _listener # 手动房间从实际 ENet 绑定地址回复。
		if peer.set_dest_address(ip, reply_port) == OK:
			peer.put_packet(JSON.stringify(info).to_utf8_buffer())


## 接收匹配本轮查询且对战协议兼容的房间列表；多网卡用同一房间 ID 去重。
## [param now] 为真实毫秒时间；返回是否需要更新列表 UI。
func _receive_rooms(now: int) -> bool:
	var changed := false # 是否新增房间或更换失效地址。
	for peer: PacketPeerUDP in _searchers:
		for _index: int in mini(peer.get_available_packet_count(), MAX_PER_FRAME):
			var data := _decode(peer.get_packet()) # 当前响应。
			var ip := peer.get_packet_ip() # 不信任报文自报的地址。
			var id: Variant = data.get("id") # 唯一房间标识。
			var nickname: Variant = data.get("nickname") # 房主游戏昵称。
			var mode_name: Variant = data.get("mode_name") # 房间当前模式名称。
			var port_value: Variant = data.get("port") # ENet 游戏端口。
			if data.get("type") != "room" or data.get("nonce") != _nonce or data.get("protocol") != LanRoom.PROTOCOL_VERSION:
				continue
			if not id is String or id.length() != 32 or not nickname is String or not mode_name is String:
				continue
			if not (port_value is float or port_value is int) or int(port_value) < 1 or int(port_value) > 65535 or not LanRoom.is_valid_address(ip):
				continue
			if _rooms.has(id):
				var row: Dictionary = _rooms[id] # 同一房间只保留一个当前可达的连接地址。
				row.seen = now
				if row.ip == ip:
					row.ip_seen = now
				elif now - int(row.ip_seen) > ROOM_TTL:
					row.ip = ip
					row.ip_seen = now
					changed = true
				continue
			if _rooms.size() >= MAX_ROOMS:
				continue
			_rooms[id] = {"id": id, "nickname": nickname.replace("\n", " ").replace("\r", " ").left(12), "mode_name": mode_name.left(20), "ip": ip, "port": int(port_value), "seen": now, "ip_seen": now}
			changed = true
	return changed