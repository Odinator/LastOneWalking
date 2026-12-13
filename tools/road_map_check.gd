extends SceneTree
## Headless check of the test map's road bounds and barricade gaps:
##   godot --headless --path . -s tools/road_map_check.gd
## (run `godot --headless --path . --import` once on a fresh checkout). Exit 0 = pass, 1 = failure.

const WORLD_SCENE := preload("res://scenes/world/world.tscn")
const WALKER_SCENE := preload("res://scenes/walker/walker.tscn")
const STEP := 1.0

var _failures := 0
var _world: Node


# _init runs before root joins the tree, so _ready (and @onready vars) fire only later:
# add the world here and run the checks on the first frame.
func _init() -> void:
	_world = WORLD_SCENE.instantiate()
	root.add_child(_world)
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	# Watchdog: a script error aborts _run before quit(), so never let the check hang.
	create_timer(30.0).timeout.connect(_on_timeout)
	var world := _world
	if world == null or not world.is_inside_tree() or world.map == null or world.config == null:
		printerr("ROAD_CHECK failed: world scene did not become ready")
		print("ROAD_CHECK FAIL (setup)")
		quit(1)
		return
	var map: RoadMap = world.map
	var cfg: WalkConfig = world.config
	var half := cfg.road_width * 0.5

	# is_on_road is true along the whole centreline.
	var d := 0.0
	var off_centre := 0
	while d <= map.road_length():
		if not world.is_on_road(map.point_at(d)):
			off_centre += 1
		d += STEP
	_check(off_centre == 0, "centreline points off the road: %d" % off_centre)

	# Edge tests along the normal at several distances (the road bends, so pick short offsets).
	for dist in [20.0, 100.0, 200.0, 300.0, 400.0]:
		var p := map.point_at(dist)
		var ahead := map.point_at(dist + 1.0) - map.point_at(dist - 1.0)
		var normal := Vector3(-ahead.z, 0, ahead.x).normalized()
		_check(world.is_on_road(p + normal * (half - 0.5)), "inside edge at %.0f m should be on road" % dist)
		_check(not world.is_on_road(p + normal * (half + 1.0)), "outside edge at %.0f m should be off road" % dist)
		_check(not world.is_on_road(p - normal * (half + 1.0)), "outside left edge at %.0f m should be off road" % dist)

	# All start slots are on the road.
	for slot in cfg.max_players:
		_check(world.is_on_road(world.start_slot_position(slot)), "start slot %d off the road" % slot)

	# Every barricade leaves a gap wide enough for the walker capsule, inside the road bounds.
	var walker: Node = WALKER_SCENE.instantiate()
	var radius := 0.35
	for shape in walker.find_children("*", "CollisionShape3D", true, false):
		if shape.shape is CapsuleShape3D:
			radius = shape.shape.radius
	walker.free()
	var gap := cfg.road_width - cfg.barricade_length
	_check(gap >= radius * 2.0, "barricade gap %.2f m narrower than walker %.2f m" % [gap, radius * 2.0])
	var barricades: Array[Node] = map.get_node("Barricades").get_children()
	_check(barricades.size() >= 2, "expected at least 2 barricades, found %d" % barricades.size())
	for b: Node3D in barricades:
		var c := b.global_position
		c.y = 0.0
		var cp := map.point_at(map.progress_at(c))
		var axis := b.global_transform.basis.x
		var s := signf((c - cp).dot(axis))
		var gap_centre := cp - axis * s * cfg.barricade_length * 0.5
		_check(map.is_on_road(c), "%s is not on the road" % b.name)
		_check(map.is_on_road(gap_centre), "%s gap centre off the road" % b.name)
		_check((gap_centre - c).length() >= cfg.barricade_length * 0.5 + radius,
				"%s gap centre blocked by the barricade" % b.name)

	print("ROAD_CHECK %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(0 if _failures == 0 else 1)


func _on_timeout() -> void:
	printerr("ROAD_CHECK failed: checks did not finish (script error?)")
	print("ROAD_CHECK FAIL (timeout)")
	quit(1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("ROAD_CHECK failed: " + message)
