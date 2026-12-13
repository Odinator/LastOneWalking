class_name RoadMap
extends Node3D
## Test map: a long curved road with alternating barricades. The road is a smoothed centreline built
## from CONTROL_POINTS; everything (ground, road surface, barricades) is generated in _ready so the
## same code runs on the server and on clients. Road bounds are queryable through is_on_road().

## Centreline control points (x, z). The road starts behind the start line (+Z) and runs toward -Z.
const CONTROL_POINTS: Array[Vector2] = [
	Vector2(0, 30), Vector2(0, 0), Vector2(0, -60), Vector2(45, -120), Vector2(45, -200),
	Vector2(-30, -260), Vector2(-30, -340), Vector2(35, -400), Vector2(35, -480), Vector2(35, -520),
]
const BARRICADE_HEIGHT := 1.2
const BARRICADE_DEPTH := 0.6
const GROUND_MARGIN := 80.0

@export var config: WalkConfig = preload("res://config/walk_config.tres")

var _points := PackedVector2Array()   # sampled centreline (x, z)
var _lengths := PackedFloat32Array()  # arc length at each sample


func _ready() -> void:
	_build_centerline()
	_build_ground()
	_build_road_surface()
	_build_barricades()


## True when the XZ position is within the road bounds (half road width of the centreline).
func is_on_road(pos: Vector3) -> bool:
	return distance_from_centerline(pos) <= config.road_width * 0.5


## Horizontal distance in metres from the centreline. Positions are world space.
func distance_from_centerline(pos: Vector3) -> float:
	var p := _to_local_xz(pos)
	var best := INF
	for i in range(_points.size() - 1):
		var closest := Geometry2D.get_closest_point_to_segment(p, _points[i], _points[i + 1])
		best = minf(best, p.distance_to(closest))
	return best


## Distance travelled along the road of the centreline point nearest to pos.
func progress_at(pos: Vector3) -> float:
	var p := _to_local_xz(pos)
	var best := INF
	var best_len := 0.0
	for i in range(_points.size() - 1):
		var closest := Geometry2D.get_closest_point_to_segment(p, _points[i], _points[i + 1])
		var d := p.distance_to(closest)
		if d < best:
			best = d
			best_len = _lengths[i] + _points[i].distance_to(closest)
	return best_len


func road_length() -> float:
	return _lengths[_lengths.size() - 1]


## World position on the centreline at an arc length (clamped to the road).
func point_at(distance: float) -> Vector3:
	var p := _sample(clampf(distance, 0.0, road_length()))
	return to_global(Vector3(p.x, 0, p.y))


func _to_local_xz(pos: Vector3) -> Vector2:
	var l := to_local(pos)
	return Vector2(l.x, l.z)


func _build_centerline() -> void:
	var n := CONTROL_POINTS.size()
	var step := maxf(config.road_sample_step, 0.5)
	for i in range(n - 1):
		var p0 := CONTROL_POINTS[maxi(i - 1, 0)]
		var p1 := CONTROL_POINTS[i]
		var p2 := CONTROL_POINTS[i + 1]
		var p3 := CONTROL_POINTS[mini(i + 2, n - 1)]
		var count := maxi(int(p1.distance_to(p2) / step), 1)
		for k in count:
			_points.append(p1.cubic_interpolate(p2, p0, p3, float(k) / count))
	_points.append(CONTROL_POINTS[n - 1])
	_lengths.resize(_points.size())
	_lengths[0] = 0.0
	for i in range(1, _points.size()):
		_lengths[i] = _lengths[i - 1] + _points[i - 1].distance_to(_points[i])


func _sample(distance: float) -> Vector2:
	for i in range(1, _points.size()):
		if _lengths[i] >= distance:
			var seg := _lengths[i] - _lengths[i - 1]
			var t := 0.0 if seg <= 0.0 else (distance - _lengths[i - 1]) / seg
			return _points[i - 1].lerp(_points[i], t)
	return _points[_points.size() - 1]


func _tangent(distance: float) -> Vector2:
	var a := _sample(maxf(distance - 1.0, 0.0))
	var b := _sample(minf(distance + 1.0, road_length()))
	return (b - a).normalized()


func _build_ground() -> void:
	var rect := Rect2(_points[0], Vector2.ZERO)
	for p in _points:
		rect = rect.expand(p)
	rect = rect.grow(GROUND_MARGIN)
	var body := StaticBody3D.new()
	body.name = "Ground"
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(rect.size.x, 1, rect.size.y)
	shape.shape = box
	shape.position = Vector3(rect.get_center().x, -0.5, rect.get_center().y)
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = rect.size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.42, 0.3)
	plane.material = mat
	mesh.mesh = plane
	mesh.position = Vector3(rect.get_center().x, 0, rect.get_center().y)
	body.add_child(mesh)


func _build_road_surface() -> void:
	var half := config.road_width * 0.5
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in _points.size():
		var t := _tangent(_lengths[i])
		var right := Vector2(-t.y, t.x) * half
		verts.append(Vector3(_points[i].x - right.x, 0.02, _points[i].y - right.y))
		verts.append(Vector3(_points[i].x + right.x, 0.02, _points[i].y + right.y))
		if i > 0:
			var b := (i - 1) * 2
			indices.append_array([b, b + 1, b + 2, b + 1, b + 3, b + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.22, 0.24)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var inst := MeshInstance3D.new()
	inst.name = "Road"
	inst.mesh = mesh
	add_child(inst)


func _build_barricades() -> void:
	var holder := Node3D.new()
	holder.name = "Barricades"
	add_child(holder)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.45, 0.1)
	var side := 1.0
	var d := config.barricade_first
	while d < road_length() - config.road_width:
		var t := _tangent(d)
		var right := Vector2(-t.y, t.x)
		var c := _sample(d) + right * side * (config.road_width - config.barricade_length) * 0.5
		var body := StaticBody3D.new()
		body.name = "Barricade%d" % holder.get_child_count()
		body.transform = Transform3D(Basis(Vector3.UP, atan2(-t.x, -t.y)),
				Vector3(c.x, BARRICADE_HEIGHT * 0.5, c.y))
		var size := Vector3(config.barricade_length, BARRICADE_HEIGHT, BARRICADE_DEPTH)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		mesh.mesh = bm
		body.add_child(mesh)
		holder.add_child(body)
		side = -side
		d += config.barricade_interval
