## 经典攻防的本地波次演出。只消费房主确认的快照，不影响投放、伤害或胜负。
extends Node

## 前两波和末波等待进攻期间保持同一条前院音乐时间线。
const FRONT := preload("res://assets/audio/BGM/front_day.mp3")
## 所选地图的原版主题；前院仅为默认值。
var _theme: AudioStream = FRONT
## 公共地图主题映射。
const MAPS := preload("res://scripts/multiplayer/resources/lan_map_catalog.gd")
## 第三波实际投出首只僵尸时才进入决战曲。
const FINALE := preload("res://assets/audio/BGM/boss.mp3")
## 使用单机「一大波僵尸即将来袭」警报；第二波只继续背景音乐，不另播提示音。
const WARNING := preload("res://assets/audio/SFX/progress/hugewave.ogg")
## 双轨等功率交叠的真实时长，不因游戏加速而变成硬切。
const FADE_SECONDS := 1.0
## 末波提示仅用于预警，不锁住鼠标或延迟进攻。
const WARNING_SECONDS := 1.8
## 已表现的最高波号；负值代表尚未开战。
var _wave := -1
## 已发生真正的末波进攻，重复快照不得重启音乐。
var _climax := false
## 保存交叠前播放器自身的增益，不改用户设置的 BGM 总线。
var _gain := 1.0
## 交叠期间保存正在淡出的前院曲，音量与全局曲一起受 BGM 总线控制。
var _tail := AudioStreamPlayer.new()
## 独立的本局提示播放器，不向对手重复广播音效。
var _cue := AudioStreamPlayer.new()
## 此局的末波红字控件借自已移入 HUD 的原版提示面板。
var _words: UIRemindWord
## 在暂停或提前离开时需一起冻结、清除的交叠与红字计时。
var _fade: Tween
## 末波红字的独立隐藏计时。
var _banner: Tween


## 根据 [param id] 加载实际地图原版主题，不改变第三波过渡规则。
func configure_map(id: int) -> void:
	_theme = load(ConstLevelData.GameBGMMap[MAPS.bgm(id)]) as AudioStream


## 绑定到普通战斗暂停状态；网络控制器本身不会暂停。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_tail.bus = SoundManager.bgm_play.bus
	_cue.bus = &"SFX"
	add_child(_tail)
	add_child(_cue)


## 根据 [param state] 的解锁波号和实际用量展示演出；[param words] 仍归本局 HUD 管理。
func present(state: Dictionary, words: UIRemindWord) -> void:
	var wave: int = state.wave # 从零计数，跳帧时只提示最新波次。
	if _wave < 0:
		SoundManager.play_bgm_if_changed(_theme)
	if wave > _wave:
		_wave = wave
		if wave == 2:
			_words = words
			_words.final_wave.show()
			_words.show()
			_cue.stream = WARNING
			_cue.play()
			_banner = create_tween().set_ignore_time_scale(true)
			_banner.tween_interval(WARNING_SECONDS)
			_banner.tween_callback(_hide_banner)
	if wave == 2 and not _climax and state.used.size() > 2 and state.used[2] > 0:
		_climax = true
		_start_fade()


## 从前院曲的当前播放位置继续其尾音，主播放器播放决战曲，以免从头重播前院曲。
func _start_fade() -> void:
	var lead := SoundManager.bgm_play # 后续奖杯与大厅仍控制同一个全局主播放器。
	if _theme == FINALE or lead.stream != _theme or not lead.playing:
		SoundManager.play_bgm_if_changed(FINALE)
		return
	_gain = lead.volume_linear
	_tail.stream = _theme
	_tail.volume_linear = _gain
	_tail.play(fposmod(lead.get_playback_position() + AudioServer.get_time_since_last_mix(), _theme.get_length()))
	lead.volume_linear = 0.0
	SoundManager.play_bgm(FINALE)
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_method(_mix, 0.0, 1.0, FADE_SECONDS)
	_fade.tween_callback(_finish_fade)


## [param progress] 为 0 至 1 的交叠进度，使用正弦/余弦避免中间同时接近静音。
func _mix(progress: float) -> void:
	_tail.volume_linear = _gain * cos(progress * PI * 0.5)
	SoundManager.bgm_play.volume_linear = _gain * sin(progress * PI * 0.5)


## 自然走完或中途取消都恢复主播放器增益，不改动音量滑块。
func _finish_fade() -> void:
	if _tail.stream != null:
		_tail.stop()
		_tail.stream = null
		SoundManager.bgm_play.volume_linear = _gain


## 隐藏本局末波图片，不干扰之后单机面板复用的僵尸获胜字样。
func _hide_banner() -> void:
	if is_instance_valid(_words) and _words.final_wave.visible:
		_words.final_wave.hide()
		_words.hide()


## 结算开始时移除红字及短提示；防守方获胜时，背景音乐仍按原奖杯收取时机停止。
func finish_cues() -> void:
	if _banner != null:
		_banner.kill()
	_cue.stop()
	_cue.stream = null
	_hide_banner()


## 奖杯收取、投降、入屋或离开时停止本局双轨音乐，避免干扰后续大厅或再战。
func stop_music() -> void:
	if _fade != null:
		_fade.kill()
	_finish_fade()
	if _wave >= 0 and SoundManager.bgm_play.stream in [_theme, FINALE]:
		SoundManager.bgm_play.stop()


## 退场不保留延时回调、淡出轨或本局警报。
func _exit_tree() -> void:
	finish_cues()
	stop_music()
