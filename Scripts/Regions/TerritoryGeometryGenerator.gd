extends RefCounted
class_name TerritoryGeometryGenerator

const NEUTRAL_OWNER: int = -1
const NEUTRAL_REGION_ID: String = "__neutral__"


func generate(
	definitions: Array[RegionDefinition],
	anchors_by_region: Dictionary,
	generation_seed: int,
	requested_cell_size: float,
	maximum_samples: int,
	map_margin: float,
	neutral_border_width: float,
	large_warp_strength: float,
	medium_warp_strength: float
) -> Dictionary:
	if definitions.is_empty():
		return {}

	var anchors: Array[Array] = []
	var world_bounds := _get_generation_bounds(
		definitions,
		anchors_by_region,
		map_margin,
		large_warp_strength,
		medium_warp_strength
	)
	for definition in definitions:
		var region_anchors: Variant = anchors_by_region.get(str(definition.region_id), [])
		anchors.append(region_anchors if region_anchors is Array else [])

	var cell_size := maxf(requested_cell_size, 50.0)
	var sample_count: float = (
		(ceil(world_bounds.size.x / cell_size) + 1.0)
		* (ceil(world_bounds.size.y / cell_size) + 1.0)
	)
	if sample_count > float(maximum_samples):
		cell_size = maxf(
			cell_size,
			sqrt(world_bounds.size.x * world_bounds.size.y / float(maximum_samples))
		)

	var columns := maxi(ceili(world_bounds.size.x / cell_size) + 1, 2)
	var rows := maxi(ceili(world_bounds.size.y / cell_size) + 1, 2)
	var grid_size := Vector2((columns - 1) * cell_size, (rows - 1) * cell_size)
	world_bounds.size = grid_size

	var warp_large := _make_noise(generation_seed + 173, 0.000075)
	var warp_medium := _make_noise(generation_seed + 389, 0.00031)
	var large_noise: Array[FastNoiseLite] = []
	var medium_noise: Array[FastNoiseLite] = []
	var fine_noise: Array[FastNoiseLite] = []
	for index in range(definitions.size()):
		var definition := definitions[index]
		var base_seed := (
			definition.territory_seed
			+ generation_seed
			+ str(definition.region_id).hash()
		)
		large_noise.append(_make_noise(base_seed + 101, 0.000065))
		medium_noise.append(_make_noise(base_seed + 307, 0.00029))
		fine_noise.append(_make_noise(base_seed + 503, 0.00088))

	var owner_grid := PackedInt32Array()
	owner_grid.resize(columns * rows)
	for y in range(rows):
		for x in range(columns):
			var world_point := world_bounds.position + Vector2(
				float(x) * cell_size,
				float(y) * cell_size
			)
			owner_grid[y * columns + x] = _sample_owner(
				world_point,
				definitions,
				anchors,
				warp_large,
				warp_medium,
				large_noise,
				medium_noise,
				fine_noise,
				neutral_border_width,
				large_warp_strength,
				medium_warp_strength
			)

	var mesh_data: Array[Dictionary] = []
	for _definition in definitions:
		mesh_data.append({
			"vertices": PackedVector3Array(),
			"indices": PackedInt32Array(),
			"has_bounds": false,
			"bounds": Rect2()
		})
	var border_data: Dictionary = {}
	var border_seen: Dictionary = {}

	for y in range(rows - 1):
		for x in range(columns - 1):
			var top_left := world_bounds.position + Vector2(
				float(x) * cell_size,
				float(y) * cell_size
			)
			var top_right := top_left + Vector2(cell_size, 0.0)
			var bottom_right := top_left + Vector2(cell_size, cell_size)
			var bottom_left := top_left + Vector2(0.0, cell_size)
			var top_left_owner := owner_grid[y * columns + x]
			var top_right_owner := owner_grid[y * columns + x + 1]
			var bottom_left_owner := owner_grid[(y + 1) * columns + x]
			var bottom_right_owner := owner_grid[(y + 1) * columns + x + 1]

			_process_triangle(
				[top_left, top_right, bottom_right],
				[top_left_owner, top_right_owner, bottom_right_owner],
				definitions,
				mesh_data,
				border_data,
				border_seen
			)
			_process_triangle(
				[top_left, bottom_right, bottom_left],
				[top_left_owner, bottom_right_owner, bottom_left_owner],
				definitions,
				mesh_data,
				border_data,
				border_seen
			)

	var region_geometry: Dictionary = {}
	for index in range(definitions.size()):
		var definition := definitions[index]
		var source: Dictionary = mesh_data[index]
		var mesh := ArrayMesh.new()
		var vertices: PackedVector3Array = source["vertices"]
		var indices: PackedInt32Array = source["indices"]
		if not vertices.is_empty() and not indices.is_empty():
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_INDEX] = indices
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

		var region_id := str(definition.region_id)
		var geometry := {
			"region_id": region_id,
			"mesh": mesh,
			"bounds": source["bounds"] if bool(source["has_bounds"]) else Rect2(),
			"label_position": Vector2.INF,
			"anchors": anchors[index]
		}
		region_geometry[region_id] = geometry

	var borders := _build_border_results(border_data)
	for index in range(definitions.size()):
		var definition := definitions[index]
		var region_id := str(definition.region_id)
		var geometry: Dictionary = region_geometry[region_id]
		geometry["label_position"] = _find_label_position(
			index,
			region_id,
			anchors[index],
			world_bounds,
			cell_size,
			columns,
			rows,
			owner_grid,
			borders
		)
		region_geometry[region_id] = geometry

	return {
		"regions": region_geometry,
		"borders": borders,
		"owner_grid": owner_grid,
		"origin": world_bounds.position,
		"cell_size": cell_size,
		"columns": columns,
		"rows": rows,
		"generation_seed": generation_seed,
		"definitions": definitions
	}


func get_owner_at(cache: Dictionary, world_point: Vector2) -> String:
	if cache.is_empty():
		return ""
	var origin: Vector2 = cache["origin"]
	var cell_size: float = float(cache["cell_size"])
	var columns: int = int(cache["columns"])
	var rows: int = int(cache["rows"])
	var owner_grid: PackedInt32Array = cache["owner_grid"]
	var local := (world_point - origin) / cell_size
	if local.x < 0.0 or local.y < 0.0:
		return ""
	var cell_x := floori(local.x)
	var cell_y := floori(local.y)
	if cell_x >= columns - 1 or cell_y >= rows - 1:
		return ""
	var fraction := Vector2(local.x - float(cell_x), local.y - float(cell_y))
	var top_left := origin + Vector2(float(cell_x), float(cell_y)) * cell_size
	var top_right := top_left + Vector2(cell_size, 0.0)
	var bottom_right := top_left + Vector2(cell_size, cell_size)
	var bottom_left := top_left + Vector2(0.0, cell_size)
	var top_left_owner := owner_grid[cell_y * columns + cell_x]
	var top_right_owner := owner_grid[cell_y * columns + cell_x + 1]
	var bottom_left_owner := owner_grid[(cell_y + 1) * columns + cell_x]
	var bottom_right_owner := owner_grid[(cell_y + 1) * columns + cell_x + 1]
	var points: Array[Vector2]
	var labels: Array[int]
	if fraction.y <= fraction.x:
		points = [top_left, top_right, bottom_right]
		labels = [top_left_owner, top_right_owner, bottom_right_owner]
	else:
		points = [top_left, bottom_right, bottom_left]
		labels = [top_left_owner, bottom_right_owner, bottom_left_owner]
	var owner_index := _owner_for_triangle(world_point, points, labels)
	if owner_index == NEUTRAL_OWNER:
		return ""
	var definitions: Array = cache.get("definitions", [])
	if owner_index < 0 or owner_index >= definitions.size():
		return ""
	return str((definitions[owner_index] as RegionDefinition).region_id)


func _get_generation_bounds(
	definitions: Array[RegionDefinition],
	anchors_by_region: Dictionary,
	map_margin: float,
	large_warp_strength: float,
	medium_warp_strength: float
) -> Rect2:
	var points: Array[Vector2] = []
	var largest_influence := 0.0
	for definition in definitions:
		var values: Variant = anchors_by_region.get(str(definition.region_id), [])
		if values is Array:
			for anchor in values:
				if anchor is Vector2:
					points.append(anchor)
		largest_influence = maxf(
			largest_influence,
			definition.territory_expansion
			+ definition.territorial_influence
			+ definition.corridor_width
			+ definition.boundary_roughness
		)
	if points.is_empty():
		return Rect2()
	var margin := largest_influence + map_margin + large_warp_strength + medium_warp_strength
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	bounds = bounds.grow(margin)
	return bounds


func _make_noise(seed_value: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 2
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.45
	return noise


func _sample_owner(
	world_point: Vector2,
	definitions: Array[RegionDefinition],
	anchors: Array[Array],
	warp_large: FastNoiseLite,
	warp_medium: FastNoiseLite,
	large_noise: Array[FastNoiseLite],
	medium_noise: Array[FastNoiseLite],
	fine_noise: Array[FastNoiseLite],
	neutral_border_width: float,
	large_warp_strength: float,
	medium_warp_strength: float
) -> int:
	var large_warp := Vector2(
		warp_large.get_noise_2d(world_point.x, world_point.y),
		warp_large.get_noise_2d(world_point.x + 1931.0, world_point.y - 2879.0)
	) * large_warp_strength
	var medium_warp := Vector2(
		warp_medium.get_noise_2d(world_point.x - 541.0, world_point.y + 1093.0),
		warp_medium.get_noise_2d(world_point.x + 3257.0, world_point.y + 1877.0)
	) * medium_warp_strength
	var warped_point := world_point + large_warp + medium_warp

	var best_owner := NEUTRAL_OWNER
	var best_score := neutral_border_width
	for index in range(definitions.size()):
		var definition := definitions[index]
		var region_anchors: Array = anchors[index]
		var score := -INF
		for anchor_index in range(region_anchors.size()):
			var anchor: Vector2 = region_anchors[anchor_index]
			score = maxf(
				score,
				definition.territory_expansion
				+ definition.territorial_influence
				- warped_point.distance_to(anchor)
			)
		if region_anchors.size() > 1 and definition.corridor_width > 0.0:
			var primary: Vector2 = region_anchors[0]
			for anchor_index in range(1, region_anchors.size()):
				score = maxf(
					score,
					definition.corridor_width
					+ definition.territorial_influence
					- _distance_to_segment(
						warped_point,
						primary,
						region_anchors[anchor_index]
					)
				)

		var noise_large: float = large_noise[index].get_noise_2d(
			warped_point.x,
			warped_point.y
		)
		var noise_medium: float = medium_noise[index].get_noise_2d(
			warped_point.x,
			warped_point.y
		)
		var noise_fine: float = fine_noise[index].get_noise_2d(
			warped_point.x,
			warped_point.y
		)
		score += definition.boundary_roughness * (
			noise_large + noise_medium * 0.30 + noise_fine * 0.10
		)
		score += float(posmod(definition.territory_seed, 17)) * 0.01
		if score > best_score:
			best_score = score
			best_owner = index
	return best_owner


func _process_triangle(
	points: Array[Vector2],
	labels: Array[int],
	definitions: Array[RegionDefinition],
	mesh_data: Array[Dictionary],
	border_data: Dictionary,
	border_seen: Dictionary
) -> void:
	var unique_labels: Array[int] = []
	for label in labels:
		if not unique_labels.has(label):
			unique_labels.append(label)

	if unique_labels.size() == 1:
		_append_region_polygon(mesh_data, unique_labels[0], points)
		return

	if unique_labels.size() == 2:
		for label in unique_labels:
			_append_region_polygon(
				mesh_data,
				label,
				_clip_triangle_to_owner(points, labels, label)
			)
		var crossings: Array[Vector2] = []
		for edge_index in range(3):
			var next_index := (edge_index + 1) % 3
			if labels[edge_index] != labels[next_index]:
				crossings.append((points[edge_index] + points[next_index]) * 0.5)
		if crossings.size() == 2:
			_add_border_segment(
				unique_labels[0],
				unique_labels[1],
				crossings[0],
				crossings[1],
				definitions,
				border_data,
				border_seen
			)
		return

	var center := (points[0] + points[1] + points[2]) / 3.0
	for index in range(3):
		var next_index := (index + 1) % 3
		var previous_index := (index + 2) % 3
		var next_midpoint := (points[index] + points[next_index]) * 0.5
		var previous_midpoint := (points[previous_index] + points[index]) * 0.5
		_append_region_polygon(
			mesh_data,
			labels[index],
			[points[index], next_midpoint, center, previous_midpoint]
		)
		_add_border_segment(
			labels[index],
			labels[next_index],
			next_midpoint,
			center,
			definitions,
			border_data,
			border_seen
		)


func _clip_triangle_to_owner(
	points: Array[Vector2],
	labels: Array[int],
	owner: int
) -> Array[Vector2]:
	var polygon: Array[Vector2] = []
	for index in range(3):
		var next_index := (index + 1) % 3
		var current_inside := labels[index] == owner
		var next_inside := labels[next_index] == owner
		if current_inside:
			polygon.append(points[index])
		if current_inside != next_inside:
			polygon.append((points[index] + points[next_index]) * 0.5)
	return polygon


func _append_region_polygon(
	mesh_data: Array[Dictionary],
	owner: int,
	polygon: Array[Vector2]
) -> void:
	if owner == NEUTRAL_OWNER or owner < 0 or owner >= mesh_data.size():
		return
	if polygon.size() < 3:
		return
	var entry: Dictionary = mesh_data[owner]
	var vertices: PackedVector3Array = entry["vertices"]
	var indices: PackedInt32Array = entry["indices"]
	var start_index := vertices.size()
	var bounds: Rect2 = entry["bounds"]
	var has_bounds: bool = bool(entry["has_bounds"])
	for point in polygon:
		vertices.append(Vector3(point.x, point.y, 0.0))
		if has_bounds:
			bounds = bounds.expand(point)
		else:
			bounds = Rect2(point, Vector2.ZERO)
			has_bounds = true
	for index in range(1, polygon.size() - 1):
		indices.append(start_index)
		indices.append(start_index + index)
		indices.append(start_index + index + 1)
	entry["vertices"] = vertices
	entry["indices"] = indices
	entry["bounds"] = bounds
	entry["has_bounds"] = has_bounds
	mesh_data[owner] = entry


func _add_border_segment(
	owner_a: int,
	owner_b: int,
	point_a: Vector2,
	point_b: Vector2,
	definitions: Array[RegionDefinition],
	border_data: Dictionary,
	border_seen: Dictionary
) -> void:
	if owner_a == owner_b or point_a.distance_squared_to(point_b) < 0.01:
		return
	var id_a := _owner_id(owner_a, definitions)
	var id_b := _owner_id(owner_b, definitions)
	var owner_pair: Array[String] = [id_a, id_b]
	owner_pair.sort()
	var group_key := owner_pair[0] + "|" + owner_pair[1]
	var key_a := "%d,%d" % [roundi(point_a.x * 2.0), roundi(point_a.y * 2.0)]
	var key_b := "%d,%d" % [roundi(point_b.x * 2.0), roundi(point_b.y * 2.0)]
	var segment_key := group_key + "|" + (key_a + "|" + key_b if key_a < key_b else key_b + "|" + key_a)
	if border_seen.has(segment_key):
		return
	border_seen[segment_key] = true

	var group: Dictionary = border_data.get(group_key, {
		"owner_a": owner_pair[0],
		"owner_b": owner_pair[1],
		"points": PackedVector2Array()
	})
	var line_points: PackedVector2Array = group["points"]
	line_points.append(point_a)
	line_points.append(point_b)
	group["points"] = line_points
	border_data[group_key] = group


func _owner_id(owner: int, definitions: Array[RegionDefinition]) -> String:
	if owner == NEUTRAL_OWNER:
		return NEUTRAL_REGION_ID
	return str(definitions[owner].region_id)


func _build_border_results(border_data: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for group_key in border_data.keys():
		var group: Dictionary = border_data[group_key]
		if (group["points"] as PackedVector2Array).is_empty():
			continue
		result.append(group)
	return result


func _find_label_position(
	owner_index: int,
	region_id: String,
	anchors: Array,
	world_bounds: Rect2,
	cell_size: float,
	columns: int,
	rows: int,
	owner_grid: PackedInt32Array,
	borders: Array[Dictionary]
) -> Vector2:
	var relevant_border_points: Array[PackedVector2Array] = []
	for border in borders:
		if border["owner_a"] == region_id or border["owner_b"] == region_id:
			relevant_border_points.append(border["points"])
	var best_position := Vector2.INF
	var best_clearance := -1.0
	var stride := maxi(roundi(1400.0 / cell_size), 1)
	for y in range(0, rows, stride):
		for x in range(0, columns, stride):
			if owner_grid[y * columns + x] != owner_index:
				continue
			var candidate := world_bounds.position + Vector2(
				float(x) * cell_size,
				float(y) * cell_size
			)
			var clearance := _distance_to_borders(candidate, relevant_border_points)
			if clearance > best_clearance:
				best_clearance = clearance
				best_position = candidate
	if best_position == Vector2.INF and not anchors.is_empty():
		best_position = anchors[0]
	return best_position


func _distance_to_borders(
	point: Vector2,
	border_points: Array[PackedVector2Array]
) -> float:
	var nearest_distance_squared := INF
	for line_points in border_points:
		for index in range(0, line_points.size(), 2):
			var distance_squared := _distance_to_segment_squared(
				point,
				line_points[index],
				line_points[index + 1]
			)
			nearest_distance_squared = minf(nearest_distance_squared, distance_squared)
	return sqrt(nearest_distance_squared) if is_finite(nearest_distance_squared) else 0.0


func _distance_to_segment(point: Vector2, start: Vector2, end: Vector2) -> float:
	return sqrt(_distance_to_segment_squared(point, start, end))


func _distance_to_segment_squared(point: Vector2, start: Vector2, end: Vector2) -> float:
	var segment := end - start
	var length_squared := segment.length_squared()
	if length_squared <= 0.001:
		return point.distance_squared_to(start)
	var projection := clampf((point - start).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_squared_to(start + segment * projection)


func _owner_for_triangle(
	point: Vector2,
	triangle: Array[Vector2],
	labels: Array[int]
) -> int:
	var unique_labels: Array[int] = []
	for label in labels:
		if not unique_labels.has(label):
			unique_labels.append(label)
	if unique_labels.size() == 1:
		return unique_labels[0]
	if unique_labels.size() == 2:
		for label in unique_labels:
			var polygon := _clip_triangle_to_owner(triangle, labels, label)
			if polygon.size() >= 3 and Geometry2D.is_point_in_polygon(point, polygon):
				return label
		return unique_labels[0]

	var center := (triangle[0] + triangle[1] + triangle[2]) / 3.0
	for index in range(3):
		var next_index := (index + 1) % 3
		var previous_index := (index + 2) % 3
		var polygon: PackedVector2Array = PackedVector2Array([
			triangle[index],
			(triangle[index] + triangle[next_index]) * 0.5,
			center,
			(triangle[previous_index] + triangle[index]) * 0.5
		])
		if Geometry2D.is_point_in_polygon(point, polygon):
			return labels[index]
	return labels[0]
