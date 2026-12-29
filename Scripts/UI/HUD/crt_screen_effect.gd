extends RefCounted

const CRT_SHADER: Shader = preload("res://shaders/crt_screen.gdshader")


static func apply_to(scene_root: Node, layer_index: int = 90, curvature: float = 0.012) -> void:
	if scene_root.get_node_or_null("CRTScreenEffect") != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "CRTScreenEffect"
	layer.layer = layer_index
	scene_root.add_child(layer)

	var effect := ColorRect.new()
	effect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(effect)

	var material := ShaderMaterial.new()
	material.shader = CRT_SHADER
	material.set_shader_parameter("curvature", curvature)
	effect.material = material
