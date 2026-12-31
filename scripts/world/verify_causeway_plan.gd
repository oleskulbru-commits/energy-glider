extends SceneTree
const Planner := preload("res://scripts/world/causeway_plan.gd")
func _init() -> void:
	for kind in 4:
		var counts := {}
		var linked := 0
		for n in 500:
			var p := Planner.generate(n,kind)
			var again := Planner.generate(n,kind)
			if not p or not Planner.valid(p) or p.lines != again.lines or p.widths != again.widths or p.ramp_sides != again.ramp_sides:
				push_error("Invalid layout %s seed %s" % [kind,n])
				quit(1)
				return
			if p.connector_target>=0:
				linked += 1
			var shortest := INF
			var narrowest := INF
			for i in p.lines.size():
				var line := p.lines[i]
				var width := p.widths[i]
				shortest = minf(shortest,Vector2(line.x,line.y).distance_to(Vector2(line.z,line.w)))
				narrowest = minf(narrowest,width)
				if not Planner.WIDTHS.has(width) or ((i>=p.safe_count or line.x==0 or line.z>=p.length_m-0.1) and width<48):
					push_error("Invalid width")
					quit(1)
					return
			if shortest>=180 or narrowest>=48:
				push_error("Missing short or narrow link")
				quit(1)
				return
			for path in p.paths:
				for j in 4:
					for step in 21:
						var point: Vector2 = path[j].lerp(path[j+1],step/20.0)
						if path==p.paths[0] and j==0 and point.x>p.lines[0].z and point.x<p.lines[1].x:
							continue
						if path==p.paths[1] and j==0 and point.distance_to(path[0].lerp(path[1],0.5))<Planner.DETOUR_HALF:
							continue
						var distance := INF
						for i in p.safe_count:
							var line := p.lines[i]
							var nearest := Geometry2D.get_closest_point_to_segment(point,Vector2(line.x,line.y),Vector2(line.z,line.w))
							distance = minf(distance,point.distance_to(nearest))
						if distance>0.01:
							push_error("Broken safe route")
							quit(1)
							return
			counts[p.gaps.size()] = counts.get(p.gaps.size(),0)+1
		print(Planner.NAMES[kind],counts," connectors ",linked)
	print("Causeway generation passed")
	quit()
