extends SceneTree
const Planner := preload("res://scripts/world/causeway_plan.gd")

func _init() -> void:
	for level in [1,2,3]:
		var counts := {}
		var low := INF
		var high := 0.0
		for seed_index in 400:
			var p := Planner.playtest(seed_index,level,seed_index%4)
			var starts: Array[float] = []
			var left := INF
			var right := -INF
			for line in p.lines:
				left = minf(left,minf(line.y,line.w))
				right = maxf(right,maxf(line.y,line.w))
				if line.x==0:
					starts.append(line.y)
			var spread: float = starts.max()-starts.min()
			low = minf(low,spread)
			high = maxf(high,spread)
			if starts.size()!=3 or spread<800 or right-left>1000 or p.length_m<[1000,1200,1400][level-1] or p.length_m>[1250,1400,1700][level-1]:
				push_error("Dimensions outside level %s rules at seed %s" % [level,seed_index])
				quit(1)
				return
			counts[p.recovery.size()] = counts.get(p.recovery.size(),0)+1
			for gap in p.gaps:
				for i in p.lines.size():
					var line := p.lines[i]
					var a := Vector2(line.x,line.y)
					var b := Vector2(line.z,line.w)
					var d := gap-a
					var axis := a.direction_to(b)
					if d.dot(axis)>0 and d.dot(axis)<a.distance_to(b) and absf(d.cross(axis))<p.widths[i]*0.5:
						push_error("Blocked gap %s seed %s" % [level,seed_index])
						quit(1)
						return
		print("Level ",level," entrance spread ",low," to ",high," recovery counts ",counts)
	quit()
