## 局域网大厅。沿用开始菜单的玩家昵称和音效，网络状态与阵营结果统一读取自房间节点。
extends Control

## 等待玩家或尚未准备时的席位文字颜色。
const WAIT_COLOR := Color("#ffe6aa")
## 玩家准备完成或分配为植物方时使用的颜色。
const GREEN_COLOR := Color("#bbf471")

## 僵尸方的阵营颜色。
const ZOMBIE_COLOR := Color("#cec0ff")

## 负责联机、准备状态和开局抽签的房间。
@onready var _room: LanRoom = $Room
## 当前玩法挂载的战场，保持大厅网络根和房间节点在树中。
var _battle: Node
## 连接前显示的地址及端口输入区。
@onready var _setup: Control = $Board/Setup
## 房主可选择的本机 IPv4 地址。
@onready var _local_ip: OptionButton = %LocalIP
## 客机填写的房主 IPv4 地址，失败重试时保留输入。
@onready var _remote_ip: LineEdit = %RemoteIP
## 创建和加入共用的端口输入框。
@onready var _port: LineEdit = %Port
## 使用选中网卡建立监听的按钮。
@onready var _host: Button = %Host
## 使用输入地址加入房间的按钮。
@onready var _join: Button = %Join
## 连接前的三种本地页面：快捷入口、房间发现和手动高级连接。
enum ConnectionPage { Quick, Browse, Advanced }
## 默认显示无需 IP 或端口知识的快捷入口。
var _connection_page: ConnectionPage = ConnectionPage.Quick
## 负责局域网发现的独立组件。
const DISCOVERY := preload("res://scripts/multiplayer/lobby/lan_discovery.gd")
## 当前页面拥有的发现组件。
var _discovery: DISCOVERY
## 自动发现失败不影响已建立的游戏服务器。
var _discovery_unavailable := false
## 房间列表。
@onready var _room_list: ItemList = %RoomList
## 加入房间按钮。
@onready var _browse_join: Button = %BrowseJoin
## 房间列表的选中标识，列表刷新时尽量保留。
var _selected_room := ""
## 入房后展示地址、双方身份、准备状态和阵营的区域。
@onready var _seats: Control = $Board/Seats
## 房间地址及端口，方便两台电脑核对。
@onready var _endpoint: Label = %Endpoint
## 左侧房主席位的昵称。
@onready var _host_name: Label = %HostName
## 右侧加入者席位的昵称。
@onready var _guest_name: Label = %GuestName
## 房主的准备状态或最终阵营。
@onready var _host_state: Label = %HostState
## 加入者的准备状态或最终阵营。
@onready var _guest_state: Label = %GuestState
## 操作提示、错误原因或本机阵营。
@onready var _status: Label = $Board/Status
## 本人的准备和取消准备共用按钮。
@onready var _ready_button: Button = %ReadyButton
## 根据当前阶段返回主菜单、取消连接或离开房间。
@onready var _back: Button = $Board/Back
## 建房入口及房主等待区共用的房间设置按钮。
@onready var _options: Button = $Board/Options
## 房主席位上方的玩法按钮，仅在已建房且尚未准备时可以打开。
@onready var _mode_button: Button = $Board/ModeButton
## 双方等待区都可查看的玩法说明入口。
@onready var _rules_button: Button = $Board/RulesButton
## 本地说明层，使用模式配置提供的说明数据。
const RULEBOOK := preload("res://scripts/multiplayer/ui/lan_mode_rulebook.gd")
## 规则说明不更改当前大厅或海报页的可见状态。
var _rulebook: RULEBOOK
## 复用原版纸面和石框的独立模式选择页。
const MODE_PICKER := preload("res://scripts/multiplayer/ui/lan_mode_picker.gd")
## 选择页由本地房主控制，不接管网络和阵营。
var _mode_picker: MODE_PICKER
## 独立地图选择页，所有当前和未来玩法共用。
const MAP_PICKER := preload("res://scripts/multiplayer/ui/lan_map_picker.gd")
## 等待房间中的地图按钮与客机只读标签。
var _map_button: Button
var _map_label: Label
## 当前房主的地图选择层。
var _map_picker: MAP_PICKER
## 从单机控制台取出的背景与关闭按钮，独立于个人配置服务。
var _console: Control
## 按房间选项编号索引复选框，每次打开时读取本房间的值。
var _switches: Dictionary[String, CheckBox] = {}
## 仅在房间选项面板中显示的离散速率滑杆，不写入单机设置。
var _speed_slider: HSlider
## 同步显示当前档位，拖动或重新打开选项时都会更新。
var _speed_label: Label
## 阵营揭晓只覆盖本地视口，不改变 Battle 的 RPC 节点生命周期。
var _role_layer: CanvasLayer
## 当前抽签、定格和淡出共用的动画；断线或再战时必须先终止。
var _role_tween: Tween
## 抽签每次切换的真实秒间隔，从快到慢，总计1.46秒；最后一次切换锁定权威阵营。
const ROLE_DRAW_INTERVALS := [0.075, 0.081, 0.089, 0.100, 0.115, 0.135, 0.160, 0.190, 0.230, 0.285]
## 定格后提供完整阅读时间（实秒），不随房间战斗倍速改变。
const ROLE_RESULT_HOLD := 1.5
## 原有按钮短提示音（58毫秒）；独立播放以避免25帧音效池去重。
const ROLE_DRAW_TICK := preload("res://assets/audio/SFX/button/bleep.ogg")
## 最终定格时的原有按钮确认声（719毫秒）。
const ROLE_DRAW_CONFIRM := preload("res://assets/audio/SFX/button/buttonclick.ogg")
## 抽签层生命周期内唯一的SFX声源；逐次切换，避免叠播或退出后拖尾。
var _role_audio: AudioStreamPlayer
## 下一拍最早触发的系统单调时钟（毫秒），防止首次载入的大帧间隔压缩音效。
var _role_next_draw_at := 0
## 复用单机确认窗口，不让原场景的延迟回调接管退出流程。
const LEAVE_DIALOG := preload("res://scenes/ui/dialog_confirm.tscn")
## 原版可变按钮标题全幅居中工具。
const CAPTION := preload("res://scripts/multiplayer/ui/lan_button_caption.gd")
## 联机弹窗的统一标题、正文与胜负字体资源。
const TYPOGRAPHY := preload("res://scripts/multiplayer/ui/lan_dialog_typography.gd")
## 揭晓与战斗窗口使用同一阵营皮肤。
const SKIN := preload("res://scripts/multiplayer/ui/lan_faction_dialog.gd")
## 高于角色揭晓和战斗 HUD 的本地退出确认层。
var _leave_confirm: Control
## 记录弹窗创建时的房间状态，避免迟到确认作用于新房间或新对局。
var _leave_context := Vector3i(-1, -1, -1)


## 填充地址列表并连接本地操作。只有主动创建或加入房间才会打开网络连接。
func _ready() -> void:
	$Board/Mode.text = _room.mode_config.display_name if _room.mode_config != null else "玩法配置缺失"
	# 创建/加入均为首页的并列主操作，其余非破坏性入口维持普通配色。
	for button: Button in [_host, _join, %QuickHost, %QuickJoin, _browse_join]:
		CAPTION.set_role(button, CAPTION.Role.Primary)
	for button: Button in [_back, _options, _mode_button, _rules_button, %CopyAddress, %Advanced, %BrowseRefresh, %BrowseAdvanced]:
		CAPTION.set_role(button, CAPTION.Role.Secondary)
	CAPTION.skin_room_selector(_mode_button)
	_mode_button.add_theme_font_size_override("font_size", 18)
	_port.text = str(LanRoom.DEFAULT_PORT)
	_fill_addresses()
	_discovery = DISCOVERY.new()
	add_child(_discovery)
	_discovery.rooms_changed.connect(_refresh_room_list)
	%QuickHost.pressed.connect(_quick_host)
	%QuickJoin.pressed.connect(_show_browse)
	%Advanced.pressed.connect(_show_advanced)
	%BrowseAdvanced.pressed.connect(_show_advanced)
	%BrowseRefresh.pressed.connect(_show_browse)
	_browse_join.pressed.connect(_join_discovered)
	_room_list.item_selected.connect(_select_room)
	_room_list.item_activated.connect(_activate_room)
	_host.pressed.connect(_open.bind(true))
	_join.pressed.connect(_open.bind(false))
	_remote_ip.text_submitted.connect(_join_from_input)
	_ready_button.pressed.connect(_toggle_ready)
	_back.pressed.connect(_go_back)
	_build_console()
	_build_mode_picker()
	_build_map_picker()
	_build_rulebook()
	_build_leave_dialog()
	_mode_button.pressed.connect(_open_mode_picker)
	_rules_button.pressed.connect(_open_rulebook)
	_options.pressed.connect(_open_console)
	%CopyAddress.pressed.connect(_copy_address)
	_room.room_changed.connect(_refresh)
	_room.factions_assigned.connect(_enter_battle)
	SoundManager.setup_ui_start_menu_sound(self)
	_refresh()


## 在入树前移除原控制台的单机脚本和信号接收者，复用背景、字体、复选框与关闭按钮；倍速行与单机暂停菜单共享纯界面场景。
func _build_console() -> void:
	var source := preload("res://scenes/main/control_canvas_layer.tscn").instantiate() # 不让单机控制台执行初始化。
	_console = source.get_node("OptionBG")
	source.remove_child(_console)
	source.free()
	var columns: HBoxContainer = _console.get_node("HBoxContainer") # 沿用原控制台的排版区域。
	var section: VBoxContainer = columns.get_child(0) # 当前只有一组房间开关。
	var template: CheckBox = section.get_node("CheckBox5") # 以原版血量选项为样式模板。
	columns.get_child(1).free()
	section.remove_child(template)
	for child: Node in section.get_children(): # 单机的全屏、自动拾取等设置不进入房间。
		child.free()
	for key: String in LanRoom.OPTION_LABELS: # 新增开关只需在房间层登记并实现对应的战斗逻辑。
		var box := template.duplicate(0) as CheckBox # 独立控件，不复制单机信号。
		box.text = LanRoom.OPTION_LABELS[key]
		box.tooltip_text = box.text
		box.toggled.connect(_toggle_option.bind(key))
		section.add_child(box)
		_switches[key] = box
	template.free()
	var speed_row := preload("res://scenes/ui/time_scale_row.tscn").instantiate() as Control # 复用原版滑轨皮肤、宽度与同一行的标签布局。
	section.add_child(speed_row)
	_speed_label = speed_row.get_node("Label")
	_speed_label.add_theme_color_override("font_color", Color.BLACK)
	# 浅色大厅纸面不需要单机墓碑菜单上的阴影与粗描边。
	_speed_label.add_theme_constant_override("outline_size", 0)
	_speed_label.add_theme_constant_override("shadow_offset_x", 0)
	_speed_label.add_theme_constant_override("shadow_offset_y", 0)
	_speed_label.mouse_filter = MOUSE_FILTER_IGNORE
	_speed_slider = speed_row.get_node("HSlider")
	_speed_slider.min_value = LanRoom.NORMAL_SPEED
	_speed_slider.max_value = LanRoom.MAX_SPEED
	_speed_slider.step = 1.0
	_speed_slider.value_changed.connect(_change_speed)
	_speed_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_speed_slider.tooltip_text = "拖动选择 1、2 或 3 倍速；只影响本房间的对战。"
	var heading: Label = _console.get_node("Label") # 清除控制台标题遗留的单机绿色宋体。
	heading.text = "对战选项"
	heading.add_theme_font_override("font", CAPTION.FONT)
	heading.add_theme_font_size_override("font_size", 26)
	heading.add_theme_color_override("font_color", CAPTION.NORMAL)
	heading.add_theme_color_override("font_outline_color", CAPTION.OUTLINE)
	heading.add_theme_constant_override("outline_size", CAPTION.OUTLINE_SIZE)
	heading.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_console.get_node("TextureButton").pressed.connect(_close_console)
	CAPTION.apply_style(_console.get_node("TextureButton"), 18) # 保留原控制台窄按钮尺寸。
	_console.get_node("TextureButton/Label").offset_right = -24.0 # 原贴图右侧红色关闭图标保留独立空间。
	_console.hide()
	var layer := CanvasLayer.new() # 隔离大厅石质按钮主题，保持单机复选框的透明背景。
	add_child(layer)
	layer.add_child(_console)


## 构建一次本地海报页，退出大厅时随场景释放。
func _build_mode_picker() -> void:
	_mode_picker = MODE_PICKER.new()
	_mode_picker.name = "ModePicker"
	add_child(_mode_picker)
	_mode_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mode_picker.build()
	_mode_picker.confirmed.connect(_confirm_mode)
	_mode_picker.cancelled.connect(_close_mode_picker)
	_mode_picker.rules_requested.connect(_open_rulebook_for_mode)
	_mode_picker.hide()


## 构建对称的地图入口和独立预览层；只复制大厅控件样式。
func _build_map_picker() -> void:
	_map_button = Button.new()
	_map_button.name = "MapButton"
	$Board.add_child(_map_button)
	_map_button.position = Vector2(344, 99)
	_map_button.size = Vector2(246, 52)
	_map_button.focus_mode = Control.FOCUS_NONE
	_map_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_map_button.add_theme_font_size_override("font_size", 20)
	CAPTION.set_role(_map_button, CAPTION.Role.Secondary)
	CAPTION.skin_room_selector(_map_button)
	_map_button.pressed.connect(_open_map_picker)
	_map_label = Label.new()
	_map_label.name = "MapLabel"
	$Board.add_child(_map_label)
	_map_label.position = _map_button.position
	_map_label.size = _map_button.size
	_map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_map_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_map_label.add_theme_font_size_override("font_size", 20)
	_map_label.add_theme_color_override("font_color", Color("#49311f"))
	_map_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_picker = MAP_PICKER.new()
	_map_picker.name = "MapPicker"
	add_child(_map_picker)
	_map_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_picker.build()
	_map_picker.confirmed.connect(_confirm_map)
	_map_picker.cancelled.connect(_close_map_picker)
	_map_picker.hide()


## 未准备的房主可独立选择地图，不改变玩法。
func _open_map_picker() -> void:
	if _room.phase != LanRoom.Phase.Waiting or not _room.is_host or not _room.can_edit_options():
		return
	$Board.hide()
	_map_picker.open(_room.map_choice)


## 提交 [param choice] 前再次检查房间权限。
func _confirm_map(choice: int) -> void:
	_room.set_map_choice(choice)
	_close_map_picker()


## 关闭地图选择层，不改变已准备状态。
func _close_map_picker() -> void:
	_map_picker.hide()
	$Board.show()


## 构建高于大厅和海报选择页的本地说明层，开局时自动撤下。
func _build_rulebook() -> void:
	var layer := CanvasLayer.new() # 独立纸面覆盖全部原有操作，低于阵营揭晓和离房确认。
	layer.layer = 110
	add_child(layer)
	_rulebook = RULEBOOK.new()
	_rulebook.name = "Rulebook"
	_rulebook.theme = theme
	layer.add_child(_rulebook)
	_rulebook.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_rulebook.build()
	_rulebook.closed.connect(_close_rulebook)


## 查看当前房间玩法的说明，双方即使已准备也可打开。
func _open_rulebook() -> void:
	if _room.phase != LanRoom.Phase.Waiting or _room.mode_config == null:
		return
	_rulebook.open(_room.mode_config.get_rulebook_for_map(_room.map_choice))


## 海报页按 [param mode_id] 查阅当前已注册模式，仅本地读取说明。
func _open_rulebook_for_mode(mode_id: StringName) -> void:
	if _room.mode_config != null and _room.mode_config.get_mode_id() == mode_id:
		_open_rulebook()


## 关闭说明，不更改房间、已准备状态或当前海报页。
func _close_rulebook() -> void:
	_rulebook.release_focus()
	_rulebook.hide()


## 仅未准备的房主可在已建房阶段选择玩法，客机只能查看同步的房间模式。
func _open_mode_picker() -> void:
	if _room.phase != LanRoom.Phase.Waiting or not _room.is_host or not _room.can_edit_options():
		return
	$Board.hide()
	_mode_picker.open(_room.mode_config)


## 确认 [param mode_id]。当前只有经典攻防可用，选择相同模式不重置准备或网络状态。
## 新模式真正可用时再增加配置注册和权威切换协议，不把未实现的预告发给客机。
func _confirm_mode(mode_id: StringName) -> void:
	if _room.phase != LanRoom.Phase.Waiting or not _room.is_host or not _room.can_edit_options():
		_close_mode_picker()
		return
	if _room.mode_config != null and mode_id == _room.mode_config.get_mode_id():
		_close_mode_picker()


## 关闭海报选择页，保留房间设置及对方的准备状态。
func _close_mode_picker() -> void:
	_mode_picker.hide()
	$Board.show()


## 复用确认面板交互，使用联机新美术和全宽按钮，遮挡当前页面但不改变网络、阵容或战斗时间。
func _build_leave_dialog() -> void:
	var layer := CanvasLayer.new() # 高于 HUD 100 层与阵营揭晓 120 层，只在本地显示。
	layer.layer = 130
	add_child(layer)
	_leave_confirm = LEAVE_DIALOG.instantiate()
	_leave_confirm.name = "LeaveConfirm"
	_leave_confirm.set_script(null) # 仅取原版美术和按钮，本地操作不使用单机的异步确认回调。
	layer.add_child(_leave_confirm)
	_leave_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_leave_confirm.mouse_filter = Control.MOUSE_FILTER_STOP
	_leave_confirm.focus_mode = Control.FOCUS_ALL
	var shade := ColorRect.new() # 阻止背景点击且保留当前场景作为上下文。
	shade.color = Color(0, 0, 0, 0.48)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_leave_confirm.add_child(shade)
	_leave_confirm.move_child(shade, 0)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel: Panel = _leave_confirm.get_node("Panel") # 与战斗弹窗保持一致的框体比例。
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -240
	panel.offset_right = 240
	panel.offset_top = -230
	panel.offset_bottom = 230
	var body: Control = panel.get_node("BoxContainer") # 在框体深色正文区重新居中。
	body.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	body.position = Vector2(60, 135)
	body.size = Vector2(360, 165)
	var label: Label = panel.get_node("BoxContainer/Label") # 原版文本框居中显示当前退出后果。
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 退出后果正文也去掉继承的纯绿宋体，与其他联机提示保持可读。
	label.add_theme_font_override("font", TYPOGRAPHY.body_font())
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color("#fff0ce"))
	label.add_theme_color_override("font_outline_color", CAPTION.OUTLINE)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	for button: BaseButton in [panel.get_node("confirm"), panel.get_node("cancel")]: # 不允许 Enter 或手柄意外确认断线。
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		CAPTION.apply_style(button, 28, CAPTION.Role.Danger if button.name == &"confirm" else CAPTION.Role.Primary) # 退出确认突出危险，取消突出安全。
		button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		button.position = Vector2(48 if button.name == &"confirm" else 248, 343)
		button.size = Vector2(184, 67)
	_skin_leave_dialog()
	panel.get_node("confirm").pressed.connect(_confirm_leave)
	panel.get_node("cancel").pressed.connect(_close_leave_dialog)
	_leave_confirm.hide()


## 根据房间是否已分配阵营更新本地离房确认；分配前使用中性的石框。
func _skin_leave_dialog() -> void:
	var plants := _room.plant_id != 0 and multiplayer.get_unique_id() == _room.plant_id # 尚未分配时不暗示玩家阵营。
	var panel: Panel = _leave_confirm.get_node("Panel") # 离房层只替换底图，不替换确认信号。
	var background := StyleBoxTexture.new() # 整张源图按与战斗菜单一致的框体大小显示。
	background.texture = SKIN.board(plants)
	panel.add_theme_stylebox_override("panel", background)
	for button: BaseButton in [panel.get_node("confirm"), panel.get_node("cancel")]: # 两个操作沿用相同阵营按钮美术。
		SKIN.skin_button(button, plants, _room.plant_id != 0) # 未分配阵营仍沿用旧皮肤，仅实际僵尸方弹窗使用凸起按钮。


## 返回当前房间/局号/对方编号，任何一项变化后旧确认窗口失效。
func _current_leave_context() -> Vector3i:
	return Vector3i(int(_room.phase), _room.match_number, _room.guest_id)


## 大厅、揭晓、选卡与结算的显式离房操作共用新阵营确认窗口。
## 关闭窗体只取消请求，真正退出由 [method _confirm_leave] 完成。
func _request_leave() -> void:
	if _room.phase not in [LanRoom.Phase.Waiting, LanRoom.Phase.Assigned] or _leave_confirm.visible:
		return
	_leave_context = _current_leave_context()
	_skin_leave_dialog()
	var panel: Panel = _leave_confirm.get_node("Panel") # 仅更改本地对话框文字。
	var label: Label = panel.get_node("BoxContainer/Label") # 说明房主解散和客机离开的区别。
	if _room.is_host:
		label.text = "确定解散房间？\n" + ("对方也将断开连接。" if _room.guest_id != 0 else "当前房间将被关闭。")
	else:
		label.text = "确定离开房间？\n当前联机连接将断开。"
	panel.get_node("confirm/Label").text = "确认解散" if _room.is_host else "确认离开"
	# 清除背景按钮的键盘焦点，确认只能主动点击确认按钮。
	var focus := get_viewport().gui_get_focus_owner() # 模仿弹层和房间按钮可能持有焦点。
	if is_instance_valid(focus):
		focus.release_focus()
	_leave_confirm.show()
	_leave_confirm.grab_focus()


## 关闭退出确认，不影响当前场景、房间以及已选阵容。
func _close_leave_dialog() -> void:
	_leave_confirm.release_focus()
	_leave_confirm.hide()
	_leave_context = Vector3i(-1, -1, -1)


## 只有点击确认且仍在原房间/同一局时才执行退出，避免事件分发期间销毁界面。
func _confirm_leave() -> void:
	if not _leave_confirm.visible or _leave_context != _current_leave_context():
		_close_leave_dialog()
		return
	var context := _leave_context # 保留确认时上下文，检查延迟调用前是否发生重连或再战。
	_close_leave_dialog()
	_finish_leave.call_deferred(context)


## [param context] 与确认时一致才真正关闭房间。
func _finish_leave(context: Vector3i) -> void:
	if context == _current_leave_context() and _room.phase in [LanRoom.Phase.Waiting, LanRoom.Phase.Assigned]:
		_room.leave_room()


## 每次从房间重新读取开关，重建房间时不会沿用旧复选框的状态。
func _open_console() -> void:
	if not _room.can_edit_options():
		return
	for key: String in _switches: # 回填不触发网络发布。
		_switches[key].set_pressed_no_signal(_room.enabled_options.has(key))
	_speed_slider.set_value_no_signal(_room.match_speed)
	_speed_label.text = "倍速 %.1f 倍" % float(_room.match_speed)
	$Board.hide()
	_console.show()


## 将 [param key] 的新状态 [param enabled] 即时交给房间验证和同步。
func _toggle_option(enabled: bool, key: String) -> void:
	_room.set_option(key, enabled)


## 将滑杆的离散档位 [param value] 交房间校验；始终回显实际生效值，不以拖动结果代替权威状态。
func _change_speed(value: float) -> void:
	_room.set_match_speed(roundi(value))
	_speed_slider.set_value_no_signal(_room.match_speed)
	_speed_label.text = "倍速 %.1f 倍" % float(_room.match_speed)


## 关闭控制台并恢复建房或等待界面。
func _close_console() -> void:
	_console.hide()
	$Board.show()


## 收到房主确认的 [param plant_player_id] 和 [param _zombie_player_id] 后立即挂载玩法场景。
## 先显示本机阵营再渐变到已挂载的选卡界面，避免因本机演出时间不同而错过对方的联机请求。
func _enter_battle(plant_player_id: int, _zombie_player_id: int) -> void:
	if is_instance_valid(_battle):
		return
	# 只装载本机已配置的场景，固定节点名使双方 RPC 相对路径一致。
	var scene := load(_room.mode_config.get_battle_scene_path()) as PackedScene
	if scene == null or not scene.can_instantiate():
		_room.leave_room("无法加载战场，请检查游戏资源。")
		return
	_battle = scene.instantiate()
	_battle.name = "Battle"
	_close_leave_dialog() # 大厅确认框不能跨阶段影响已分配的对局。
	_close_rulebook() # 双方都准备后直接进入阵营揭晓，不让说明遮挡开局。
	# 玩法发出本地退出请求和选卡结束通知，不直接依赖大厅的 UI 节点。
	if _battle.has_signal("leave_requested"):
		_battle.connect("leave_requested", _request_leave)
	if _battle.has_signal("selection_closed"):
		_battle.connect("selection_closed", _close_leave_dialog)
	_mode_picker.hide()
	_map_picker.hide()
	$Board.hide()
	$Lawn.hide()
	_show_role_reveal(multiplayer.get_unique_id() == plant_player_id)
	add_child(_battle)


## 以本地动画揭晓 [param plants] 所代表的房主权威结果。在选卡层之上临时覆盖地图、抽签和定格，不参与 RPC 或重新随机。
func _show_role_reveal(plants: bool) -> void:
	_clear_role_reveal()
	_role_layer = CanvasLayer.new()
	_role_layer.layer = 120 # 高于战场 HUD 的 100 层。
	add_child(_role_layer)
	var veil := Control.new() # 遮罩完全退出前拦截候选卡、确认按钮的鼠标点击。
	veil.theme = theme
	_role_layer.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	var lawn := TextureRect.new() # 与大厅共用的草坪纹理，淡出时才逐渐露出已经挂载的选卡画面。
	lawn.texture = LanRoom.MAPS.preview(_room.active_map_id)
	lawn.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lawn.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	lawn.modulate = Color("#626662")
	lawn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(lawn)
	lawn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new() # 降低背景亮度，突出玩家阵营卡片。
	shade.color = Color(0.06, 0.08, 0.06, 0.58)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new() # 两种同尺寸阵营卡在同一中心位置轮换。
	center.name = "DrawCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var plant_card := _build_role_card(center, true) # 候选卡不提前宣称实际阵营。
	var zombie_card := _build_role_card(center, false) # 骷髅与向日葵随候选交替。
	_role_audio = AudioStreamPlayer.new()
	_role_audio.name = "RoleDrawSound"
	_role_audio.bus = &"SFX"
	_role_audio.max_polyphony = 1
	_role_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	_role_layer.add_child(_role_audio)
	# 两端从同一候选开始，只有定格时才呈现自己真正被分配的阵营。
	center.modulate.a = 0.35
	plant_card.show()
	zombie_card.hide()
	_role_tween = create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_role_tween.tween_callback(_advance_role_draw.bind(veil, center, plant_card, zombie_card, plants, 0)) # 战场挂载完成后才开始第一拍。


## 逐拍推进 [param index]，在 [param veil] 覆盖层和 [param center] 中切换两张 [param plant_card]、[param zombie_card]。
## [param plants] 是最终权威阵营。每拍新建独立计时 Tween，卡顿时略延迟而不赶进度、合并或跳过抽签音。
func _advance_role_draw(veil: Control, center: Control, plant_card: Control, zombie_card: Control, plants: bool, index: int) -> void:
	_role_tween = create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var remaining_ms := _role_next_draw_at - Time.get_ticks_msec() # Tween 新建时可能收到上一帧加载耗时，故用系统时钟守住实际间隔。
	if remaining_ms > 0:
		_role_tween.tween_interval(float(remaining_ms) / 1000.0)
		_role_tween.tween_callback(_advance_role_draw.bind(veil, center, plant_card, zombie_card, plants, index))
		return
	if index == ROLE_DRAW_INTERVALS.size():
		# 最后一拍从候选直接锁到房主决定的阵营，不依据动画的奇偶性分配。
		var result_card := plant_card if plants else zombie_card # 战场的真实本机阵营。
		var role_label := result_card.get_node("Content/Rows/Role") as Label # 只弹动最终身份文字。
		_finish_role_draw(plant_card, zombie_card, plants)
		_role_tween.tween_property(role_label, "scale", Vector2.ONE, 0.24).from(Vector2.ONE * 0.88).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_role_tween.tween_interval(ROLE_RESULT_HOLD - 0.24)
		_role_tween.tween_property(veil, "modulate:a", 0.0, 0.52).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_role_tween.finished.connect(_clear_role_reveal)
		return
	var interval: float = ROLE_DRAW_INTERVALS[index] # 每拍使用实秒，与1/2/3倍战斗速度无关。
	_show_draw_candidate(plant_card, zombie_card, index % 2 == 0, interval)
	_role_next_draw_at = Time.get_ticks_msec() + ceili(interval * 1000.0)
	if index == 0:
		_role_tween.tween_property(center, "modulate:a", 1.0, interval).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		_role_tween.tween_interval(interval)
	_role_tween.tween_callback(_advance_role_draw.bind(veil, center, plant_card, zombie_card, plants, index + 1))


## 在 [param center] 内构建 [param plants] 阵营的候选卡；复用原有木框、墓碑和正文区域。
func _build_role_card(center: CenterContainer, plants: bool) -> Control:
	var texture := SKIN.board(plants) # 植物木框与僵尸墓碑对应各阵营。
	var original_size := texture.get_size() # 两张源图均保留各自完整分辨率。
	var compact_size := Vector2(original_size.x, original_size.y * 264.0 / 310.0) # 只缩短底部空白按钮区。
	var reveal_scale := 436.0 / original_size.x # 两端显示相同的逻辑宽度，不受源分辨率影响。
	var card := Control.new() # 两种阵营卡的同尺寸紧凑布局。
	card.name = "PlantCandidate" if plants else "ZombieCandidate"
	card.custom_minimum_size = compact_size * reveal_scale
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var stone := NinePatchRect.new() # 上部骷髅、内框和底部石座均不拉伸，只压缩中间空白区。
	stone.texture = texture
	stone.patch_margin_top = roundi(original_size.y * 0.71) # 保留正文内框及其下缘。
	stone.patch_margin_bottom = roundi(original_size.y * 0.10) # 保留底部边框及阴影。
	stone.size = compact_size
	stone.scale = Vector2.ONE * reveal_scale
	stone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stone)
	var accent := GREEN_COLOR if plants else ZOMBIE_COLOR # 使用房间阵营标记的同款色彩。
	var content := CenterContainer.new() # 将文字置于既有阵营贴图的正文内框，避开顶部图标和底部边框。
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(content)
	content.anchor_left = 0.12
	content.anchor_right = 0.87
	# 以原贴图的正文区域换算新高度，避免压缩石板时改变文字位置和字号。
	content.anchor_top = original_size.y * 0.25 / compact_size.y
	content.anchor_bottom = original_size.y * 0.68 / compact_size.y
	var rows := VBoxContainer.new() # 地图、候选身份、提示和状态统一居中。
	rows.name = "Rows"
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 7)
	content.add_child(rows)
	_add_reveal_label(rows, "地图 · " + LanRoom.MAPS.title(_room.active_map_id), 22, Color("#f2d8ac")).name = "Map"
	_add_reveal_label(rows, "植物方" if plants else "僵尸方", 37, accent).name = "Role"
	_add_reveal_label(rows, "阵营随机抽签中", 19, Color.WHITE, true).name = "Mission"
	_add_reveal_label(rows, "即将揭晓…", 17, Color("#d6cfc4"), true).name = "Hint"
	return card


## 展示 [param plant_card] 或 [param zombie_card] 候选，根据 [param plants] 切换同一位置的阵营。
## [param interval] 为本拍持续的实秒；短间隔略高音、长间隔略低音，声音与画面同一回调。
func _show_draw_candidate(plant_card: Control, zombie_card: Control, plants: bool, interval: float) -> void:
	plant_card.visible = plants
	zombie_card.visible = not plants
	var progress := inverse_lerp(float(ROLE_DRAW_INTERVALS.front()), float(ROLE_DRAW_INTERVALS.back()), interval) # 抽签音调随节拍放缓。
	_play_role_draw_sound(ROLE_DRAW_TICK, lerpf(1.22, 0.86, progress), -6.0)


## 定格房主确认的 [param plants] 阵营，更新对应 [param plant_card] 或 [param zombie_card] 的实际身份和任务。
func _finish_role_draw(plant_card: Control, zombie_card: Control, plants: bool) -> void:
	plant_card.visible = plants
	zombie_card.visible = not plants
	var rows := (plant_card if plants else zombie_card).get_node("Content/Rows") as VBoxContainer # 只更新胜出的候选卡。
	var role := rows.get_node("Role") as Label # 最终身份从“候选”变为“你是”。
	role.text = "你是植物方" if plants else "你是僵尸方"
	role.pivot_offset = role.size * 0.5
	rows.get_node("Mission").text = "布置防线，守住你的房子" if plants else "率领僵尸，突破对手的防线"
	rows.get_node("Hint").text = "即将进入选卡…"
	_play_role_draw_sound(ROLE_DRAW_CONFIRM, 1.0, -4.0)


## 单声部播放 [param stream]，按 [param pitch] 调音及 [param volume]（dB）调节响度；任何新拍立即终止上一拍。
func _play_role_draw_sound(stream: AudioStream, pitch: float, volume: float) -> void:
	_role_audio.stop()
	_role_audio.stream = stream
	_role_audio.pitch_scale = pitch
	_role_audio.volume_db = volume
	_role_audio.play()


## 向 [param rows] 添加并返回居中文案 [param title]，字号 [param pixels] 和颜色 [param color] 仅作用于阵营揭晓；[param body] 为真时使用正文细黑。
func _add_reveal_label(rows: VBoxContainer, title: String, pixels: int, color: Color, body := false) -> Label:
	var label := Label.new() # 每条文案都不接管遮罩的输入。
	label.text = title
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", TYPOGRAPHY.body_font() if body else TYPOGRAPHY.TITLE)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	rows.add_child(label)
	return label


## 立即移除过渡层并终止动画及音效。结束、断线或客机重新加入时绝不保留上一局遮罩。
func _clear_role_reveal() -> void:
	_role_next_draw_at = 0
	if _role_tween != null:
		_role_tween.kill()
		_role_tween = null
	if is_instance_valid(_role_audio):
		_role_audio.stop()
		_role_audio = null
	if is_instance_valid(_role_layer):
		remove_child(_role_layer)
		_role_layer.queue_free()
		_role_layer = null


## 对方断开或主动退出时立即撤下战场，避免旧节点继续收发消息或占用全局战场引用。
func _exit_battle() -> void:
	_close_leave_dialog()
	_clear_role_reveal()
	_battle.queue_free()
	remove_child(_battle)
	get_viewport().canvas_transform = Transform2D.IDENTITY
	_battle = null
	$Board.show()
	$Lawn.show()
	SoundManager.play_bgm_if_changed(preload("res://assets/audio/BGM/start_menu_bgm.mp3"))


## 多网卡机器可手动选择监听地址，优先展示常见家庭网络，末尾保留同机双开选项。
func _fill_addresses() -> void:
	_local_ip.clear()
	# 只展示去重 IPv4 网卡地址，并带上友好名称，原始地址保存在元数据。
	for item: Dictionary in DISCOVERY.local_interfaces():
		var title := str(item.ip) + " · " + str(item.name).left(12) # 与地址配套的网卡名称。
		if item.virtual:
			title += "（虚拟）"
		elif item.rank == 2:
			title += "（直连）"
		_local_ip.add_item(title)
		_local_ip.set_item_metadata(_local_ip.item_count - 1, item.ip)
		_local_ip.set_item_tooltip(_local_ip.item_count - 1, "%s · %s" % [item.ip, item.name])
	_local_ip.select(0)


## 默认端口上创建唯一的 IPv4 服务器，不为各网卡重复创建房间。
func _quick_host() -> void:
	if _room.phase != LanRoom.Phase.Offline:
		return
	_fill_addresses()
	var address: String = _local_ip.get_selected_metadata() # 显示一个便于手动连接的参考地址。
	var error := _room.open_room(true, address, LanRoom.DEFAULT_PORT, Global.user_manager.curr_user_name, true) # 自动模式监听所有 IPv4。
	if not error.is_empty():
		_show_status(error, true)


## 打开房间列表并重启一次搜索，离开时停止发现。
func _show_browse() -> void:
	if _room.phase != LanRoom.Phase.Offline:
		return
	_connection_page = ConnectionPage.Browse
	_selected_room = ""
	_room_list.clear()
	_discovery.start_search()
	_refresh()


## 高级连接保留完整手动 IP、端口与同机测试。
func _show_advanced() -> void:
	if _room.phase != LanRoom.Phase.Offline:
		return
	_discovery.stop()
	_connection_page = ConnectionPage.Advanced
	_fill_addresses()
	_refresh()


## 选择 [param index] 对应的房间，之后仍需点击加入或双击。
func _select_room(index: int) -> void:
	_selected_room = str(_room_list.get_item_metadata(index))
	_browse_join.disabled = _room.phase != LanRoom.Phase.Offline


## 双击/确认选中 [param index] 的房间。
func _activate_room(index: int) -> void:
	_select_room(index)
	_join_discovered()


## 只使用发现包实际来源的 IPv4 地址及房间端口，入房仍执行现有权威握手。
func _join_discovered() -> void:
	if _room.phase != LanRoom.Phase.Offline:
		return
	for item: Dictionary in _discovery.get_rooms():
		if item.id != _selected_room:
			continue
		_remote_ip.text = item.ip
		_port.text = str(item.port)
		var error := _room.open_room(false, item.ip, item.port, Global.user_manager.curr_user_name) # 启动原有连接流程。
		if not error.is_empty():
			_show_status(error, true)
		return
	_show_status("该房间已不可用，请刷新列表。", true)


## 展示去重后的空闲房间，保留当前选中项；IP 仅放在悬停提示中。
func _refresh_room_list() -> void:
	_room_list.clear()
	var selected := -1 # 元数据匹配刷新前的选择。
	for item: Dictionary in _discovery.get_rooms():
		var index := _room_list.add_item("%s 的房间    ·    %s    ·    1/2" % [item.nickname, item.mode_name]) # 当前房间列表位置。
		_room_list.set_item_metadata(index, item.id)
		_room_list.set_item_tooltip(index, "%s:%d" % [item.ip, item.port])
		if item.id == _selected_room:
			selected = index
	if selected >= 0:
		_room_list.select(selected)
	else:
		_selected_room = ""
	%EmptyRooms.visible = _room_list.item_count == 0
	_browse_join.disabled = selected < 0 or _room.phase != LanRoom.Phase.Offline
	if _connection_page == ConnectionPage.Browse and _room.phase == LanRoom.Phase.Offline:
		_show_status("找到 %d 个房间，选择后加入。" % _room_list.item_count if _room_list.item_count > 0 else "正在搜索附近房间…找不到时可使用高级连接。")


## 更新发现套接字与连接前页面可见性，不影响已连接的对战节点。
func _refresh_connection() -> void:
	# 当前阶段与显示模式分别用于决定网络和页面状态。
	var offline := _room.phase == LanRoom.Phase.Offline
	var connecting := _room.phase == LanRoom.Phase.Connecting
	if _room.is_host and _room.phase == LanRoom.Phase.Waiting:
		if not _discovery.is_hosting():
			_discovery_unavailable = not _discovery.start_host(_room.discovery_info, "" if _room.automatic_host else _room.address)
	elif offline and _connection_page == ConnectionPage.Browse:
		if not _discovery.is_searching():
			_discovery.start_search()
		_refresh_room_list()
	else:
		_discovery.stop()
	var advanced := _connection_page == ConnectionPage.Advanced # 高级模式才展示手动控件。
	$Board/Setup/Quick.visible = _connection_page == ConnectionPage.Quick
	$Board/Setup/Browse.visible = _connection_page == ConnectionPage.Browse
	for node_name: String in ["HostTitle", "LocalIP", "Host", "JoinTitle", "RemoteIP", "Join", "PortLabel", "Port"]:
		_setup.get_node(node_name).visible = advanced
	for button: Button in [%QuickHost, %QuickJoin, %Advanced, %BrowseRefresh, %BrowseAdvanced]:
		button.disabled = connecting
	_browse_join.disabled = connecting or _selected_room.is_empty()


## [param host] 决定读取本机网卡还是目标房主地址，校验错误留在当前页面。
func _open(host: bool) -> void:
	if _room.phase != LanRoom.Phase.Offline:
		return
	# 端口必须完整解析，避免将错误输入的数字前缀当成目标端口。
	var port_text := _port.text.strip_edges()
	if not port_text.is_valid_int():
		_show_status("请输入 1 至 65535 之间的端口号。", true)
		return
	# 同一端口输入框同时用于建房和加入，避免让用户在地址中拼接端口。
	var ip: String = _local_ip.get_selected_metadata() if host else _remote_ip.text.strip_edges()
	# 只共享当前游戏昵称，不传输单机用户数据。
	var error := _room.open_room(host, ip, port_text.to_int(), Global.user_manager.curr_user_name)
	if not error.is_empty():
		_show_status(error, true)


## 在 IP 输入框按回车时加入，控件中的正文与 [param _text] 一致。
func _join_from_input(_text: String) -> void:
	_open(false)


## 复制纯 IP，加入者可直接粘贴到地址栏，端口在房间中另行显示。
func _copy_address() -> void:
	DisplayServer.clipboard_set(_room.address)
	_show_status("已复制房主 IP，连接端口为 %d。" % _room.port)


## 根据房主已确认的状态请求切换，确认返回前不提前改变席位状态。
func _toggle_ready() -> void:
	_room.set_local_ready(not (_room.host_ready if _room.is_host else _room.guest_ready))


## 尚未入房时返回主菜单或取消连接；已入房后任何离开入口均需二次确认。
func _go_back() -> void:
	if _room.phase == LanRoom.Phase.Offline:
		if _connection_page != ConnectionPage.Quick:
			_discovery.stop()
			_connection_page = ConnectionPage.Quick
			_refresh()
		else:
			get_tree().change_scene_to_file(Global.main_scene_registry.MainScenesMap[MainSceneRegistry.MainScenes.StartMenu])
	elif _room.phase == LanRoom.Phase.Connecting:
		_room.leave_room()
	else:
		_request_leave()


## [param event] 优先处理退出确认窗的键盘输入；Esc 只取消弹窗，阵营揭晓时 Esc 只请求确认。
## 禁止 Enter 或手柄确认穿透遮罩，避免误提交阵容或误离开房间。
func _input(event: InputEvent) -> void:
	if _rulebook.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_rulebook()
		elif event is InputEventKey or event is InputEventJoypadButton:
			get_viewport().set_input_as_handled()
		return
	if _leave_confirm.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_leave_dialog()
		elif event is InputEventKey or event is InputEventJoypadButton:
			get_viewport().set_input_as_handled()
		return
	if not is_instance_valid(_role_layer):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_request_leave()
	elif event.is_action("ui_accept"):
		get_viewport().set_input_as_handled()


## 键盘返回与界面按钮使用同一清理流程，仅处理尚未被输入框消耗的 [param event]。
func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_battle):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _map_picker.visible:
			_close_map_picker()
		elif _mode_picker.visible:
			_close_mode_picker()
		elif _console.visible:
			_close_console()
		else:
			_go_back()


## 根据房间完整状态刷新入口、席位与提示，重连时不沿用上一局的准备或阵营显示。
func _refresh() -> void:
	if _leave_confirm.visible and _leave_context != _current_leave_context():
		_close_leave_dialog()
	if is_instance_valid(_battle) and _room.phase != LanRoom.Phase.Assigned:
		_exit_battle()
	# 建连期间保留地址供核对，锁定重复提交，只允许取消。
	var connecting := _room.phase == LanRoom.Phase.Connecting
	_options.visible = _room.phase == LanRoom.Phase.Offline or (_room.is_host and _room.phase == LanRoom.Phase.Waiting)
	_options.disabled = not _room.can_edit_options()
	# 已实现的玩法说明可以在等待房间中独立打开，保留双方准备状态。
	var has_rules := _room.mode_config != null and not _room.mode_config.get_rulebook().is_empty() # 未来未实现模式不展示入口。
	var show_rules := _room.phase == LanRoom.Phase.Waiting and has_rules # 仅房间等待阶段展示。
	_rules_button.visible = show_rules
	if not show_rules and _rulebook.visible:
		_close_rulebook()
	var mode_label: Label = $Board/Mode # 与房主的可点模式按钮保持同一对称布局。
	var waiting := _room.phase == LanRoom.Phase.Waiting # 地图、玩法及说明统一位于一行，不挡住两个席位。
	mode_label.position.x = (72 if show_rules else 120) if waiting else 108
	mode_label.size.x = 260 if waiting else 584
	mode_label.add_theme_font_size_override("font_size", 19 if waiting else 28)
	_mode_button.position.x = mode_label.position.x
	_mode_button.size.x = 260
	_map_button.position.x = 344 if show_rules else 392
	_map_button.size.x = 246
	_map_label.position = _map_button.position
	_map_label.size = _map_button.size
	_rules_button.position.x = 602
	_rules_button.size.x = 126
	# 仅房主等待区显示海报选择入口，其余状态沿用原来的房间模式文字。
	_mode_button.visible = _room.is_host and _room.phase == LanRoom.Phase.Waiting
	_mode_button.disabled = not _room.can_edit_options()
	$Board/Mode.visible = not _mode_button.visible
	_map_button.visible = waiting and _room.is_host
	_map_button.disabled = not _room.can_edit_options()
	_map_label.visible = waiting and not _room.is_host
	_map_button.text = "地图 · %s  ▸" % LanRoom.MAPS.title(_room.map_choice)
	_map_label.text = "地图 · " + LanRoom.MAPS.title(_room.map_choice)
	if _map_picker.visible and (not _map_button.visible or _map_button.disabled):
		_close_map_picker()
	if _mode_picker.visible and (not _mode_button.visible or _mode_button.disabled):
		_close_mode_picker()
	if _room.mode_config != null:
		_mode_button.text = "模式 · %s · %d倍 ▸" % [_room.mode_config.display_name, _room.match_speed]
		$Board/Mode.text = _room.mode_config.display_name if _room.phase in [LanRoom.Phase.Offline, LanRoom.Phase.Connecting] \
				else "模式 · %s · %d倍" % [_room.mode_config.display_name, _room.match_speed]
	if _console.visible and _options.disabled:
		_close_console()
	_refresh_connection()
	_setup.visible = _room.phase == LanRoom.Phase.Offline or connecting
	_seats.visible = not _setup.visible
	_host.disabled = connecting
	_join.disabled = connecting
	_local_ip.disabled = connecting
	_remote_ip.editable = not connecting
	_port.editable = not connecting
	_ready_button.disabled = _room.phase != LanRoom.Phase.Waiting or _room.guest_id == 0
	if _setup.visible:
		_back.text = "取消连接" if connecting else ("返回主菜单" if _connection_page == ConnectionPage.Quick else "返回")
		if connecting and _room.checking_rules:
			_show_status("已连接，正在核对双方的玩法配置…")
		elif connecting:
			_show_status("正在连接 %s:%d …" % [_room.address, _room.port])
		elif not _room.notice.is_empty():
			_show_status(_room.notice, true)
		elif _connection_page == ConnectionPage.Browse:
			_refresh_room_list()
		else:
			_show_status("正在搜索附近房间…找不到时可使用高级连接。" if _connection_page == ConnectionPage.Browse else ("请选择本机 IPv4 或输入房主地址。" if _connection_page == ConnectionPage.Advanced else "连接同一局域网即可创建或加入房间。"))
		return

	_back.text = "解散房间" if _room.is_host else "离开房间"
	_endpoint.text = ("备用连接  %s:%d" if _room.automatic_host else "房主 IP   %s     端口   %d") % [_room.address, _room.port]
	# 把本机标记放在固定席位标题中，长昵称被截断时仍能分辨自己。
	$Board/Seats/HostSeat.text = "房主（我）" if _room.is_host else "房主"
	$Board/Seats/GuestSeat.text = "加入者" if _room.is_host else "加入者（我）"
	_host_name.text = _room.host_name
	_guest_name.text = _room.guest_name
	_ready_button.visible = _room.phase == LanRoom.Phase.Waiting
	# 本机所在席位的确认状态，只有双方未锁定时可以取消准备。
	var confirmed := _room.host_ready if _room.is_host else _room.guest_ready
	_ready_button.text = "取消准备" if confirmed else "准备就绪"
	# 使用同一按钮的状态样式，避免改变准备与房间协议；缺少对手时仍用主题禁用色。
	CAPTION.set_role(_ready_button, CAPTION.Role.Secondary if confirmed else CAPTION.Role.Primary)
	_render_seat(_host_state, LanRoom.HOST_ID, _room.host_ready)
	_render_seat(_guest_state, _room.guest_id, _room.guest_ready)
	if _room.phase == LanRoom.Phase.Assigned:
		# 客机使用与房主相同的唯一植物方编号，不在本地抽签。
		var local_id := LanRoom.HOST_ID if _room.is_host else _room.guest_id
		_show_status("阵营已确定，你是植物方，负责防守。" if local_id == _room.plant_id else "阵营已确定，你是僵尸方，负责进攻。")
	elif not _room.notice.is_empty():
		_show_status(_room.notice)
	elif _room.guest_id == 0:
		_show_status("自动发现不可用，请使用上方 IP 和端口。" if _discovery_unavailable else "等待好友在附近房间列表中加入。")
	elif confirmed:
		_show_status("你已准备，正在等待对方。")
	else:
		_show_status("双方准备后揭晓地图，随机分配植物方和僵尸方。")


## 在 [param label] 中显示 [param id] 的状态，[param confirmed] 表示已准备，编号 0 表示空位。
func _render_seat(label: Label, id: int, confirmed: bool) -> void:
	if id == 0:
		label.text = "等待加入"
		label.modulate = WAIT_COLOR
	elif _room.phase == LanRoom.Phase.Assigned:
		label.text = "植物方" if id == _room.plant_id else "僵尸方"
		label.modulate = GREEN_COLOR if id == _room.plant_id else ZOMBIE_COLOR
	else:
		var became_ready := confirmed and label.text != "已准备" and id != (LanRoom.HOST_ID if _room.is_host else _room.guest_id) # 只高亮对方首次准备，不在每次同步重播。
		label.text = "已准备" if confirmed else "未准备"
		label.modulate = GREEN_COLOR if confirmed else WAIT_COLOR
		if became_ready:
			label.modulate = GREEN_COLOR.lightened(0.45)
			var glow := label.create_tween().set_ignore_time_scale(true) # 准备取消或阵营改变时旧动画不覆盖新颜色。
			glow.tween_method(func(progress: float) -> void:
				if label.text == "已准备":
					label.modulate = GREEN_COLOR.lightened(0.45 * (1.0 - progress))
			, 0.0, 1.0, 0.16)


## 替换底部的 [param message]，[param failed] 为真时以深红色强调连接错误。
func _show_status(message: String, failed: bool = false) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#92291d") if failed else Color("#49311f"))
