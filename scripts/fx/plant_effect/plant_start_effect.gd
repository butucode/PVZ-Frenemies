extends Node2D
class_name PlantStartEffect

## 种植植物时的特效，泥土或水粒子效果
@onready var gpu_particles_2d: GPUParticles2D = $GPUParticles2D
@export var is_pool:=false
## 是否随粒子播放种植音；联机由房主确认操作后单独通知操作者。
@export var play_sound: bool = true
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	play_and_wait_particles(gpu_particles_2d)
	

## 粒子特效完成后，删除该节点
func play_and_wait_particles(particles: GPUParticles2D) -> void:
	particles.restart()  # 重启粒子播放
	if play_sound:
		if is_pool:
			SoundManager.play_other_SFX("plant_water")
		else:
			SoundManager.play_other_SFX("plant1")
	await get_tree().create_timer(particles.lifetime + 0.1).timeout
	queue_free()
