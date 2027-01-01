extends SceneTree
const Planner := preload("res://scripts/world/causeway_plan.gd")

func _init() -> void:
	var random_styles := {}
	for style in Planner.Style.size():
		var layouts := {}
		for n in 200:
			var p := Planner.generate(n,-1,style)
			if not p or p.personality!=style or not Planner.valid(p):
				push_error("Invalid personality %d seed %d" % [style,n])
				quit(1)
				return
			for tier in [1,2,3]:
				var route := p if tier==1 else Planner.playtest(n,tier,-1,style)
				if not Planner.requires_steering(route):
					push_error("Straight route in tier %d personality %d seed %d" % [tier,style,n])
					quit(1)
					return
			layouts[hash(p.lines)] = true
			if style==Planner.Style.RACEWAY:
				var first := p.lines[p.safe_count+1].w
				var second := p.lines[p.safe_count+3].w
				if first*second>=0 or minf(absf(first),absf(second))<60:
					push_error("Missing race bends")
					quit(1)
					return
			var auto := Planner.generate(n)
			random_styles[auto.personality] = true
			if auto.personality==style and auto.lines!=p.lines:
				push_error("God Mode disagrees with seeded encounter")
				quit(1)
				return
		print(Planner.PERSONALITIES[style]," distinct layouts ",layouts.size())
		if layouts.size()<180:
			quit(1)
			return
	if random_styles.size()!=Planner.Style.size():
		quit(1)
		return
	print("Personality plans passed.")
	quit()
