extends SceneTree
## Per-tier building cost probe. Not part of the suite.
##   godot --headless --path . --script tools/probe_building_cost.gd

const PortTown = preload("res://scripts/render/port_town.gd")
const Buildings = preload("res://scripts/render/buildings.gd")


func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for kind in ["house", "warehouse", "tavern"]:
		var plot := {"pos": Vector2.ZERO, "size": Vector2(6.0, 7.0), "rot": 0.0, "kind": kind}
		var spec: Dictionary = PortTown.spec_for(plot, rng, 1, 0, 0, 0.0)
		spec["slope"] = 0.0
		var line: PackedStringArray = []
		for tier in 4:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var n: int = PortTown.timber_building(st, Transform3D.IDENTITY, spec, {"detail": tier})
			st.generate_normals()
			var m: ArrayMesh = st.commit()
			var actual: int = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
			line.append("t%d=%d(declared %d)" % [tier, actual, n])
			if actual != n:
				print("   !! tier %d declared %d actual %d" % [tier, n, actual])
		print("%-10s w=%.2f d=%.2f h=%.2f ov=%.2f | %s" % [kind, spec["w"], spec["d"],
			spec["h"], spec["overhang"], ", ".join(line)])
	# also check the declared constants
	print("COST_DETAIL = " + str(PortTown.COST_DETAIL))
	quit(0)
