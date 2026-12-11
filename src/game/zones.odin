package game

import "core:math"

import sdl "vendor:sdl3"

/*
Zone looks (slice PR 7): each zone of a level has its own sky, its own rock
and its own air.

- The Meadow: a green dusk, grass on the rock's top, fireflies.
- The Cliffs: a warm sandstone dusk, dust blowing past.
- The Lake: deep blue, bubbles rising.
- The Storm works: near-black and violet, iron-grey rock, rain driving
  across everything and lightning (with far thunder) now and then.

Across a checkpoint between zones (the buffer stretch, also where the music
fades out and in) the look blends from one zone to the next. The sandbox and
the title keep the plain night look.
*/

Zone_Look :: struct {
	sky_top, sky_bottom: [4]f32,
	rock, rock_top:      [4]f32,
}

zone_look :: proc(z: Zone) -> Zone_Look {
	switch z {
	case .Meadow:
		return {{0.06, 0.10, 0.12, 1}, {0.12, 0.21, 0.18, 1}, {0.19, 0.23, 0.20, 1}, {0.42, 0.64, 0.36, 1}}
	case .Cliffs:
		return {{0.10, 0.08, 0.13, 1}, {0.26, 0.16, 0.17, 1}, {0.27, 0.21, 0.20, 1}, {0.66, 0.50, 0.40, 1}}
	case .Lake:
		return {{0.04, 0.07, 0.14, 1}, {0.08, 0.15, 0.26, 1}, {0.15, 0.19, 0.27, 1}, {0.38, 0.52, 0.62, 1}}
	case .Storm:
		return {{0.04, 0.04, 0.06, 1}, {0.12, 0.10, 0.17, 1}, {0.21, 0.21, 0.24, 1}, {0.52, 0.52, 0.50, 1}}
	case .Any:
	}
	return {BG_TOP, BG_BOTTOM, SOLID, SOLID_TOP}
}

// The zones at world x, and how far across a buffer from a to b (0..1;
// 0 = all a).
zone_blend :: proc(s: ^State, x: f32) -> (a, b: Zone, t: f32) {
	lv := &s.level
	if !lv.on do return .Any, .Any, 0
	a = .Meadow
	for p, i in lv.placed[:lv.n] {
		c := CHUNKS[p.chunk]
		if p.x > x do break
		if c.zone != .Any do a = c.zone
		if c.kind == .Checkpoint && x < p.x + c.w {
			// The buffer: on to the next zone's look.
			b = a
			for q in lv.placed[i + 1:lv.n] do if CHUNKS[q.chunk].zone != .Any {
				b = CHUNKS[q.chunk].zone
				break
			}
			return a, b, clamp((x - p.x) / c.w, 0, 1)
		}
	}
	return a, a, 0
}

mix4 :: proc(a, b: [4]f32, t: f32) -> [4]f32 {return a + (b - a) * t}

// The look at the camera.
look_now :: proc(s: ^State) -> Zone_Look {
	if s.run.stage || !s.level.on do return zone_look(.Any)
	a, b, t := zone_blend(s, s.camera.x)
	la, lb := zone_look(a), zone_look(b)
	return {mix4(la.sky_top, lb.sky_top, t), mix4(la.sky_bottom, lb.sky_bottom, t), mix4(la.rock, lb.rock, t), mix4(la.rock_top, lb.rock_top, t)}
}

// How much of each zone's air shows at the camera (0..1).
zone_weight :: proc(s: ^State, z: Zone) -> f32 {
	if s.run.stage || !s.level.on do return 0
	a, b, t := zone_blend(s, s.camera.x)
	w: f32
	if a == z do w += 1 - t
	if b == z do w += t
	return w
}

// Lightning in the Storm works: a flash now and then (with far thunder),
// every 5 to 11 s of world time.
storm_tick :: proc(s: ^State, dt: f32) {
	s.flash = max(s.flash - dt * 5, 0)
	if zone_weight(s, .Storm) < 0.5 {
		s.flash_at = s.world_time + 3
		return
	}
	if s.world_time >= s.flash_at {
		s.flash = 1
		s.flash_at = s.world_time + 5 + 6 * f64(spark_rand(int(s.tick)))
		sfx(s, .Rain_Start, 0.8) // (its far thunder)
	}
}

// The zone's air, behind everything: fireflies, dust, bubbles.
draw_zone_air :: proc(r: ^sdl.Renderer, s: ^State) {
	t := f32(s.world_time)
	k := px_per_u(s)
	w, h := s.screen.x, s.screen.y
	dot := max(k * 0.12, thin_line(s))
	// A field of points tied loosely to the world (a little parallax).
	field :: proc(s: ^State, i: int, par: f32, w, h: f32) -> Vec2 {
		px := spark_rand(i * 3 + 1) * (w + 200) - s.camera.x * par * px_per_u(s)
		py := spark_rand(i * 3 + 2) * (h + 200) - s.camera.y * par * px_per_u(s)
		return {math.mod(math.mod(px, w + 200) + w + 200, w + 200) - 100, math.mod(math.mod(py, h + 200) + h + 200, h + 200) - 100}
	}
	if a := zone_weight(s, .Meadow); a > 0 {
		for i in 0 ..< 26 {
			p := field(s, i, 0.4, w, h) + Vec2{math.sin(t * 0.7 + f32(i)) * k * 0.8, math.cos(t * 0.5 + f32(i) * 1.7) * k * 0.6}
			glow := 0.5 + 0.5 * math.sin(t * 2.3 + f32(i) * 2.1)
			fill_rect(r, p - dot, {dot * 3, dot * 3}, {0.85, 1, 0.45, a * 0.12 * glow}) // (its glow)
			fill_rect(r, p, {dot * 1.4, dot * 1.4}, {0.9, 1, 0.5, a * 0.85 * glow})
		}
	}
	if a := zone_weight(s, .Cliffs); a > 0 {
		for i in 0 ..< 30 {
			p := field(s, i + 100, 0.5, w, h)
			p.x = math.mod(p.x + t * k * (2 + spark_rand(i) * 3) + 100, w + 200) - 100
			fill_rect(r, p, {dot * 3, dot}, {1, 0.85, 0.7, a * 0.45})
		}
	}
	if a := zone_weight(s, .Lake); a > 0 {
		for i in 0 ..< 40 {
			p := field(s, i + 200, 0.3, w, h)
			p.y = math.mod(p.y - t * k * (0.8 + spark_rand(i + 7) * 1.2) + h + 300, h + 200) - 100
			p.x += math.sin(t * 1.3 + f32(i)) * k * 0.2
			if _, wet := water_at(s, s.camera + (p - s.screen * 0.5) / k); !wet do continue // (bubbles only in the water)
			circle_line(r, p, dot * 1.2, thin_line(s), {0.7, 0.9, 1, a * 0.3})
		}
	}
}

// The Storm works' rain, over everything (and the lightning's flash).
draw_zone_weather :: proc(r: ^sdl.Renderer, s: ^State) {
	a := zone_weight(s, .Storm)
	if a <= 0 do return
	t := f32(s.world_time)
	k := px_per_u(s)
	w, h := s.screen.x, s.screen.y
	slant := Vec2{-0.35, 1}
	for i in 0 ..< 70 {
		sp := 0.9 + spark_rand(i + 300) * 0.5
		x := spark_rand(i + 400) * (w + 200) - s.camera.x * k * 0.2
		y := spark_rand(i + 500) * (h + 200) + t * k * 22 * sp - s.camera.y * k * 0.2
		x = math.mod(math.mod(x + y * slant.x, w + 200) + w + 200, w + 200) - 100
		y = math.mod(math.mod(y, h + 200) + h + 200, h + 200) - 100
		thick_line(r, {x, y}, Vec2{x, y} + slant * k * 0.9 * sp, thin_line(s), {0.75, 0.8, 0.95, a * 0.35})
	}
	if s.flash > 0 do fill_rect(r, {0, 0}, s.screen, {0.85, 0.85, 1, a * 0.22 * s.flash * s.flash})
}
