/*
Hang tap effects, all additive-blended triangles (SDL_RenderGeometry with
BLENDMODE_ADD): no shader needed.

	charging   a glowing white ring closes in on Squishy as the hang runs
	           down (or a ground-dash charge fills: the same light, no slow
	           motion); the tighter it gets, the brighter and wider a sharp,
	           pointed starburst grows from the goo (behind it a hot core
	           glow, over it the spikes, so they pierce the goo's edge).
	launch     a hang move or a ground dash fires: a flash, a shockwave ring where it left
	           from, and a hot streak trailing it for the burst.

Every size and strength is under `look.hang_*` in tuning.json5.
*/
package game

import "core:c"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

// How "charged" Squishy looks, 0 to 1: a hang tap from its start to its
// end, or a ground-dash charge (a thumb held on the column) filling up.
// active is false when neither is going on.
hang_charge :: proc(s: ^State) -> (g: f32, active: bool) {
	b := &s.ball
	if b.hang_t > 0 do return 1 - b.hang_t / max(s.tuning.kick.hang_time, 0.001), true
	if b.charge_finger != 0 && b.grounded && s.tuning.abilities.ground_dash {
		return clamp(b.charge_t / max(s.tuning.kick.dash_charge, 0.001), 0, 1), true
	}
	return 0, false
}

// Behind the goo: the closing ring and the hot core glow.
draw_hang_glow :: proc(r: ^sdl.Renderer, s: ^State) {
	lt := &s.tuning.look
	b := &s.ball
	c_px := world_to_px(s, b.pos)
	rad := s.tuning.ball.radius * px_per_u(s)
	if g, on := hang_charge(s); on {
		// The ring closes from hang_ring_far to hang_ring_near radii.
		rr := rad * math.lerp(lt.hang_ring_far, lt.hang_ring_near, ease_in(g))
		glow_ring(r, c_px, rr, rad * (0.25 + 0.2 * g), {1, 1, 1, 0.55 + 0.45 * g})
		glow_ring(r, c_px, rr, rad * 0.06, {1, 1, 1, 0.9})
		// Core glow: wider and brighter as the ring tightens.
		add_ellipse(r, c_px, rad * (1.1 + lt.hang_glow_size * g), {0.75, 0.9, 1, 0.35 + 0.5 * g}, {0.4, 0.7, 1, 0})
	}
	// The launch's shockwave, left behind where it fired.
	age := f32(s.frame_time - b.burst_at)
	if b.burst_at > 0 && age < lt.launch_fx_time {
		k := age / lt.launch_fx_time
		p := world_to_px(s, b.burst_from)
		glow_ring(r, p, rad * (1 + 4 * ease_out(k)), rad * 0.35 * (1 - k), {0.85, 0.95, 1, 1 - k})
	}
}

// Over the goo: the starburst spikes and the launch streak.
draw_hang_burst :: proc(r: ^sdl.Renderer, s: ^State) {
	lt := &s.tuning.look
	b := &s.ball
	c_px := world_to_px(s, b.pos)
	rad := s.tuning.ball.radius * px_per_u(s)

	strength: f32
	if g, on := hang_charge(s); on do strength = 0.15 + 0.85 * ease_in(g)
	// A flash on launch: the star at full strength, fading fast.
	age := f32(s.frame_time - b.burst_at)
	flash_t := lt.launch_fx_time * 0.5
	if b.burst_at > 0 && age < flash_t do strength = max(strength, 1.2 * (1 - age / flash_t))
	if strength > 0.01 do starburst(r, s, c_px, rad, strength)

	// The streak: a hot tapered tail behind Squishy while the burst lasts,
	// fading out after.
	if b.burst_at > 0 && age < b.burst_len + 0.15 && b.burst_vel != {} {
		fade := age < b.burst_len ? 1 : 1 - (age - b.burst_len) / 0.15
		d := linalg.normalize0(b.burst_vel)
		n := Vec2{-d.y, d.x}
		tail_len := rad * lt.streak_len
		tail := c_px - d * tail_len
		w := rad * 0.95
		hot := sdl.FColor{0.9, 0.97, 1, 0.85 * fade}
		cold := sdl.FColor{0.4, 0.7, 1, 0}
		verts := [3]sdl.Vertex{
			{position = to_fp(c_px + n * w), color = hot},
			{position = to_fp(c_px - n * w), color = hot},
			{position = to_fp(tail), color = cold},
		}
		sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_ADD)
		sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
		// Speed lines alongside.
		for i in 0 ..< 4 {
			side := (f32(i) - 1.5) * w * 0.9
			off := f32(i % 2) * tail_len * 0.25
			a := c_px + n * side - d * (rad * 0.6 + off)
			z := a - d * tail_len * 0.7
			add_line(r, a, z, max(rad * 0.06, 1.5), {0.9, 0.97, 1, 0.7 * fade})
		}
	}
}

// Sharp, pointed rays: long and short ones alternating, slowly turning
// (on the world's clock, so slow motion slows it too), each one hot white
// at the root and gone at the tip.
starburst :: proc(r: ^sdl.Renderer, s: ^State, ctr: Vec2, rad, strength: f32) {
	lt := &s.tuning.look
	N :: 16
	turn := f32(s.world_time) * 0.8
	verts: [N * 3]sdl.Vertex
	for i in 0 ..< N {
		long := i % 2 == 0
		a := f32(i) / N * math.TAU + (long ? turn : -turn * 1.3)
		d := Vec2{math.cos(a), math.sin(a)}
		side := Vec2{-d.y, d.x}
		// A little flicker per ray, so it reads as piercing light.
		flick := 0.85 + 0.15 * math.sin(f32(s.world_time) * 40 + f32(i) * 2.1)
		reach := rad * (long ? lt.hang_star_len : lt.hang_star_len * 0.5) * strength * flick
		root := rad * 0.5
		width := rad * (long ? 0.16 : 0.1)
		root_col := sdl.FColor{1, 1, 1, min(0.95 * strength, 1)}
		tip_col := sdl.FColor{0.6, 0.85, 1, 0}
		verts[i * 3 + 0] = {position = to_fp(ctr + d * root + side * width), color = root_col}
		verts[i * 3 + 1] = {position = to_fp(ctr + d * root - side * width), color = root_col}
		verts[i * 3 + 2] = {position = to_fp(ctr + d * (root + rad * 0.6 + reach)), color = tip_col}
	}
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_ADD)
	sdl.RenderGeometry(r, nil, &verts[0], N * 3, nil, 0)
	// A hot white center, so the rays seem to come out of the goo.
	add_ellipse(r, ctr, rad * (0.7 + 0.5 * strength), {1, 1, 1, 0.5 * min(strength, 1)}, {0.7, 0.9, 1, 0})
}

// A soft glowing band: transparent at both edges, col along radius rad.
glow_ring :: proc(r: ^sdl.Renderer, ctr: Vec2, rad, width: f32, col: [4]f32) {
	N :: 48
	verts: [N * 3]sdl.Vertex
	idx: [N * 12]c.int
	mid := sdl.FColor{col.r, col.g, col.b, col.a}
	edge := sdl.FColor{col.r, col.g, col.b, 0}
	for i in 0 ..< N {
		a := f32(i) / N * math.TAU
		d := Vec2{math.cos(a), math.sin(a)}
		verts[i * 3 + 0] = {position = to_fp(ctr + d * max(rad - width, 0)), color = edge}
		verts[i * 3 + 1] = {position = to_fp(ctr + d * rad), color = mid}
		verts[i * 3 + 2] = {position = to_fp(ctr + d * (rad + width)), color = edge}
		j := (i + 1) % N
		for k in 0 ..< 2 {
			a0, a1 := c.int(i * 3 + k), c.int(i * 3 + k + 1)
			b0, b1 := c.int(j * 3 + k), c.int(j * 3 + k + 1)
			q := i * 12 + k * 6
			idx[q + 0], idx[q + 1], idx[q + 2] = a0, a1, b1
			idx[q + 3], idx[q + 4], idx[q + 5] = a0, b1, b0
		}
	}
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_ADD)
	sdl.RenderGeometry(r, nil, &verts[0], N * 3, &idx[0], N * 12)
}

// soft_ellipse, but additive (light, not paint).
add_ellipse :: proc(r: ^sdl.Renderer, ctr: Vec2, rad: f32, inner, outer: [4]f32) {
	N :: 24
	verts: [N + 1]sdl.Vertex
	idx: [N * 3]c.int
	verts[0] = {position = to_fp(ctr), color = {inner.r, inner.g, inner.b, inner.a}}
	for i in 0 ..< N {
		a := f32(i) / N * math.TAU
		verts[i + 1] = {position = to_fp(ctr + Vec2{math.cos(a), math.sin(a)} * rad), color = {outer.r, outer.g, outer.b, outer.a}}
		idx[i * 3 + 0] = 0
		idx[i * 3 + 1] = c.int(i + 1)
		idx[i * 3 + 2] = c.int((i + 1) % N + 1)
	}
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_ADD)
	sdl.RenderGeometry(r, nil, &verts[0], N + 1, &idx[0], N * 3)
}

// A line that fades from a to b, additive.
add_line :: proc(r: ^sdl.Renderer, a, b: Vec2, width: f32, col: [4]f32) {
	d := linalg.normalize0(b - a)
	n := Vec2{-d.y, d.x} * width * 0.5
	on := sdl.FColor{col.r, col.g, col.b, col.a}
	off := sdl.FColor{col.r, col.g, col.b, 0}
	verts := [4]sdl.Vertex{
		{position = to_fp(a + n), color = on},
		{position = to_fp(b + n), color = off},
		{position = to_fp(b - n), color = off},
		{position = to_fp(a - n), color = on},
	}
	idx := [6]c.int{0, 1, 2, 0, 2, 3}
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_ADD)
	sdl.RenderGeometry(r, nil, &verts[0], 4, &idx[0], 6)
}

to_fp :: proc(p: Vec2) -> sdl.FPoint {
	return {p.x, p.y}
}

ease_in :: proc(k: f32) -> f32 {
	return k * k
}

ease_out :: proc(k: f32) -> f32 {
	return 1 - (1 - k) * (1 - k)
}
