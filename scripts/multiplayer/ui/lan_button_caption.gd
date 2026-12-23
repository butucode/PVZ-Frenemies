## 联机界面复用单机美术时，把可变文字居中于整个按钮，不改动原始场景。
extends RefCounted


## 将 [param button] 的现有标题铺满点击区域；仅有预绘字图的按钮维持原图。
static func center(button: BaseButton) -> void:
	var caption := button.get_node_or_null("Label") as Label # 纹理按钮可能已经将文字绘在图中。
	if caption == null:
		return
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
