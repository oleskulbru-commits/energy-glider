extends "res://scripts/test/terraforming/kit.gd"

## Dried plants rooted in the biodome's nursery beds.
const DRIFT := Vector3(-0.86, 0, 0.48)
const BLEACHED := Color("e8cda3")
const BARK := Color("785340")


func radial(angle: float) -> Vector3:
	return Vector3(cos(angle),0,sin(angle))


# A bleached wind-bent crown in the missing sector of each geodesic roof.
func skeleton(base: Vector3, side: float) -> void:
	var height: float = [25.0,23.0,17.5][version]
	var points := PackedVector3Array()
	var widths := PackedFloat32Array()
	for j in 13:
		var t := j/12.0
		var drift := Vector3(side*(5.33*t*t+0.51*sin(j*0.89)),height*t,1.82*t+0.43*sin(j*1.3))
		var p := base+drift
		var r := lerpf(1.05,0.17,t)
		points.append(p)
		widths.append(r)
		if j>=3:
			var heading := (radial(2.4*j)+UP*roll(0.28,1.27)).normalized()
			branch(p,heading,roll(5.6,8.6),0.62*r,BARK.lerp(BLEACHED,0.51),1)
	sweep(points,widths,BARK.lerp(BLEACHED,0.47),9,WOOD,true)


func snag(base: Vector3, size: float, snapped: bool) -> void:
	var bark := BARK.lerp(BLEACHED, roll(0.06,0.92))
	var lean := DRIFT*roll(-0.15,1.8) + radial(roll(0,TAU))*roll(0.4,1.8)
	if version == 1:
		lean += Vector3(-0.74, 0, -2.1) * roll(0.55, 1.65)
	var bend := radial(roll(0,TAU))
	var length := roll(6.2,10.7) * size
	var radius := roll(0.34,0.62) * size
	var line := PackedVector3Array()
	var widths := PackedFloat32Array()
	var top_index := rng.randi_range(1,5) if snapped else 10
	var phase := roll(0,TAU)
	for i in top_index+1:
		var t := i/10.0
		var p := base + UP * lerpf(-0.66, length, t) + lean*t*t*size
		p += bend*(sin(6.2*t+phase)-sin(phase))*0.38*size + radial(i*2.2)*t*size*0.25
		line.append(p)
		widths.append(radius * (1.0 - 0.78*t + 0.72*exp(-t*12.0)) * roll(0.93,1.10))
	sweep(line, widths, bark, 8, WOOD, true)
	if snapped or rng.randf() < 0.6:
		for j in 5:
			var r := widths[-1]
			var v := radial(phase + 1.2566 * j)
			sweep([line[-1]+v*r*0.51, line[-1]+v*r*roll(0.8,1.5)+UP*r*roll(0.5,3.1)],
				[r*0.44,0.011], BLEACHED,5,WOOD)
	var start := rng.randi_range(2,5)
	for k in range(start, top_index+1):
		if k < top_index and rng.randf() < 0.17:
			continue
		var reach := roll(2.9,5.1)*size
		if k == start:
			reach *= 1.14
		var bearing := phase + 2.39996*k + roll(-0.53,0.53)
		var heading := (radial(bearing) + UP*roll(0.1,1.18) + DRIFT*0.22).normalized()
		if k == 10:
			heading = (UP+lean*0.26).normalized()
		branch(line[k], heading, reach, widths[k]*roll(0.55,0.86), bark, 1)


func branch(base: Vector3, heading: Vector3, length: float, radius: float, bark: Color, depth: int) -> void:
	var broken := rng.randf() < 0.085
	var n := 2 if broken else 5
	var line := PackedVector3Array([base - heading * radius * 0.13])
	var widths := PackedFloat32Array([radius*1.24])
	var dir := heading
	for k in n:
		var twitch := radial(roll(0,TAU))*roll(0.15,0.62)
		dir = (dir + UP*roll(-0.21,0.52) + twitch + DRIFT*0.092).normalized()
		line.append(line[-1] + dir * length * roll(0.145,0.245))
		var taper := 0.159 if depth > 0 else 0.191
		widths.append(radius * (1.0 - taper*(k+1)))
	sweep(line, widths, bark, 7 if depth > 0 else 4, WOOD)
	if broken:
		return
	if depth == 0:
		if radius > 0.027:
			var spur := dir.rotated(UP, 1.4) + DRIFT*0.23
			sweep([line[2],line[2]+spur*0.29,line[2]+spur*0.47+UP*0.29], [radius*0.51,radius*0.23,0.005], bark,4,WOOD)
		return
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	for k in range(rng.randi_range(1,2),6,2):
		var fork := (line[k]-line[k-1]).normalized()
		var split := fork.rotated(UP, side*roll(0.49,1.21)) + UP*roll(-0.28,0.9)
		side = -side
		split += radial(roll(0,TAU))*0.36
		branch(line[k], split.normalized(), length*roll(0.45,0.78),
				maxf(widths[k]*0.65, radius*0.16), bark.lerp(BLEACHED,0.13), depth-1)
