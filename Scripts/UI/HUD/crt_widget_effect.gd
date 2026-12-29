extends RefCounted

const CRT_SHADER: Shader = preload("res://shaders/crt_widget_scanlines.gdshader")


static func apply_to(control: Control) -> void:
	if control.get_node_or_null("CRTScanlineOverlay") != null:
		return

	var overlay := ColorRect.new()
	overlay.name = "CRTScanlineOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 100

	var material := ShaderMaterial.new()
	material.shader = CRT_SHADER
	overlay.material = material
	control.add_child(overlay)
