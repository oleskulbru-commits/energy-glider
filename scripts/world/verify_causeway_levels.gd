extends SceneTree
const Planner := preload("res://scripts/world/causeway_plan.gd")

func _init() -> void:
	for level in [1,2,3]:
		var counts := {}
		var low := INF
		var high := 0.0
		var bridges := 0
		var total := 0
		for seed_index in 400:
			var p := Planner.playtest(seed_index,level,seed_index%4)
			var racing: bool = level>=2 and p.personality==Planner.Style.RACEWAY
			if (level==1 and p.bridges.is_empty()) or (level>1 and p.bridges.size()!=(0 if racing else level)):
				push_error("Missing crossing")
				quit(1)
				return
			total += p.bridges.size()
			bridges += p.bridges.values().count(true)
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
				var landing := -1
				for i in p.lines.size():
					var line := p.lines[i]
					if line.y==gap.y and line.x>gap.x and line.x-gap.x<33:
						landing = i
						break
				if landing<0 or not p.recovery.has(landing) or (level>1 and not p.paired_recovery.has(landing)):
					push_error("No recovery landing at %s seed %s" % [gap,seed_index])
					quit(1)
					return
				var start := Vector2(lerpf(p.lines[landing].x,p.lines[landing].z,p.recovery[landing]),gap.y)
				var sides := [p.ramp_sides[landing]] if level==1 else [-1,1]
				for i in p.lines.size():
					var line := p.lines[i]
					var a := Vector2(line.x,line.y)
					var b := Vector2(line.z,line.w)
					if i!=landing:
						for side in sides:
							var pair := Geometry2D.get_closest_points_between_segments(start,start+Vector2(0,116*side),a,b)
							if pair[0].distance_to(pair[1])<p.widths[i]*0.5+3:
								push_error("Blocked recovery level %s seed %s gap %s" % [level,seed_index,gap])
								quit(1)
								return
					var d := gap-a
					var axis := a.direction_to(b)
					if d.dot(axis)>0 and d.dot(axis)<a.distance_to(b) and absf(d.cross(axis))<p.widths[i]*0.5:
						push_error("Blocked gap %s seed %s" % [level,seed_index])
						quit(1)
						return
		print("Level ",level," bridges ",bridges," / ",total," entrance spread ",low," to ",high," recovery counts ",counts)
		if absf(float(bridges)/total-0.5)>0.08:
			push_error("Unexpected crossing distribution")
			quit(1)
			return
	quit()
