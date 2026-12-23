## 关卡奖杯。默认执行单机存档和通关流程，展示模式由外部控制器确认收取。
extends Node2D
class_name Trophy

## 展示模式的点击请求，不直接发出单机通关事件。
signal pickup_requested
## 入树前指定，仅展示时不读写单机存档或结算。
var presentation_only := false
## 用于判断单机锤子模式的战场。
@onready var main_game: MainGameManager
## 未领取时持续脉动的光圈。
@onready var pick_up_glow: Sprite2D = $PickUpGlow
## 领取后旋转的光芒。
@onready var all_rays: Node2D = $AllRays
## 领取时的全屏亮光。
@onready var glow: Node2D = $Glow


## 初始化循环高光，单机沿用原来的即时保存时机。
func _ready() -> void:
	if not presentation_only:
		main_game = get_tree().current_scene
	var tween := create_tween() # 奖杯在地面等待收取时循环缩放光圈。
	tween.tween_property(pick_up_glow, "scale", Vector2(1.5, 1.5), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(pick_up_glow, "scale", Vector2(1, 1), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.set_loops()  # 无限循环
	if not presentation_only:
		Global.save_service.save_now()


## 展示模式只提交收取意图；单机播放完动画后继续原有通关流程。
func _on_trophy_button_pressed() -> void:
	if presentation_only:
		pickup_requested.emit()
		return
	play_pickup(get_viewport().get_visible_rect().size / 2 + Global.main_game.camera_2d.global_position)
	await get_tree().create_timer(5.0).timeout
	EventBus.push_event("win_main_game")


## 向当前画布的 [param center] 移动并播放五秒胜利特效，不自行切换关卡。
func play_pickup(center: Vector2) -> void:
	SoundManager.play_other_SFX("winmusic")
	$TrophyButton.disabled = true
	var tween := create_tween() # 移到画布中心。
	tween.tween_property(self, "position", center, 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	all_rays.visible = true
	for ray: Node2D in all_rays.get_children(): # 分别驱动每条光线。
		var tween_rays1 := create_tween() # 旋转补间。
		tween_rays1.tween_property(ray, "rotation", ray.rotation + TAU, 5.0) \
			.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)

		var tween_rays2 := create_tween() # 放大补间。
		tween_rays2.tween_property(ray, "scale", Vector2(10, 10), 5.0) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	glow.visible = true
	var tween_glow := create_tween() # 渐亮补间。
	tween_glow.tween_property(glow, "modulate:a", 1, 5.0)


## 单机锤子模式移入奖杯时恢复鼠标显示。
func _on_trophy_button_mouse_entered() -> void:
	if not presentation_only and main_game.game_para.is_hammer:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
