extends Node3D
## Passengers walking a skyway's gallery: each paces from one end to the other and turns back.
## Scenery only (SkywayBuilder adds them). Each is a passer-by from the pedestrians' manifest; one
## further than AWAKE_M from the camera is hidden and stops animating.

const AWAKE_M := 26.0

var _walkers: Array = []   # [node, x0, x1, speed (signed)]


func add_walker(n: Node3D, x0: float, x1: float, speed: float) -> void:
	_walkers.append([n, x0, x1, speed])
	n.rotation.y = 0.0 if speed > 0.0 else PI
	n.call("set_walking", absf(speed))


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var cam_x := cam.global_position.x if cam else 0.0
	for w in _walkers:
		var n: Node3D = w[0]
		n.position.x += w[3] * delta
		if n.position.x > w[2] and w[3] > 0.0 or n.position.x < w[1] and w[3] < 0.0:
			w[3] = -w[3]
			n.rotation.y = 0.0 if w[3] > 0.0 else PI
		var awake := cam == null or absf(n.position.x - cam_x) < AWAKE_M
		if awake != n.visible:
			n.visible = awake
			n.process_mode = Node.PROCESS_MODE_INHERIT if awake else Node.PROCESS_MODE_DISABLED
