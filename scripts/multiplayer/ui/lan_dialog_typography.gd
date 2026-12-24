## 联机弹窗字体体系：日常标题复用方正少儿，正文采用华文细黑，胜负标题才采用华文琥珀。
## 系统字体按当前机器可用性选择，不复制或分发 Windows 字体文件。
extends RefCounted

## 原工程方正少儿字体，兼作缺少系统字体时的确定性回退。
const TITLE := preload("res://assets/fonts/方正少儿_GBK.ttf")
## 华文细黑的中英文系统字体名称。
const BODY_NAMES := ["华文细黑", "STXihei"]
## 华文琥珀的中英文系统字体名称。
const RESULT_NAMES := ["华文琥珀", "STHupo"]

## 当前进程中的正文资源缓存，避免多次创建系统字体。
static var _body: Font
## 当前进程中的胜负标题资源缓存。
static var _result: Font


## 返回正文所用的华文细黑；本机缺失时使用工程内方正少儿。
static func body_font() -> Font:
	if _body == null:
		_body = _system_face(BODY_NAMES)
	return _body


## 仅供胜负大标题使用；本机没有华文琥珀时回退到方正少儿。
static func result_font() -> Font:
	if _result == null:
		_result = _system_face(RESULT_NAMES)
	return _result


## 在本机字体列表中查找 [param names] 对应的已安装字体，避免将系统字体复制进工程。
## 缺失时安全回退到原工程字体，不影响跨设备运行。
static func _system_face(names: Array) -> Font:
	var available := OS.get_system_fonts() # 当前系统实际报告的字体家族列表。
	for requested: String in names: # 优先中文名，并兼容英文家族名。
		for family: String in available: # 用不区分大小写的精确家族匹配避免系统任意替代。
			if family.nocasecmp_to(requested) == 0:
				var face := SystemFont.new() # 仅运行时引用已安装字体。
				face.font_names = PackedStringArray([family])
				face.fallbacks = [TITLE]
				return face
	return TITLE
