package game

import "core:math"
import "core:math/linalg"

import "../gestures"
import sdl "vendor:sdl3"

/*
Water: Super Mario World-style swimming that looks like a jellyfish.

In water gravity is weak, you sink slowly (water.sink_max), the water drags
on you, and holding left or right swims that way. Every swipe is a stroke
in its own direction (unlimited, water.stroke_cd apart): N/NE/NW push up
like an SMW stroke, S dives, E/W dart; a swipe that keeps going strokes
again every gestures.chain_pt (queued, stroke_cd apart). No kicks, jumps or
air moves underwater, and no Hang Tap or dash charge: a column touch is
the shock (an electric ring that hurts plain enemies, stuns spiked ones).
S on a semisolid still drops through. Near the surface an up-stroke is a surface hop: out
of the water with about a jump. Entering the water damps your speed (the
splash). The disc keeps most of its speed (water.disc_drag) and hardly
sinks: the way to glide far underwater. Each stroke is a jellyfish bell
pulse (the goo pushes out the back); sinking, the bell flattens a little.
*/

// Called every tick before the forces: entering and leaving the water.
water_tick :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	wr, in_water := water_at(s, b.pos)
	if in_water != b.in_water && !s.life.dying {
		// The splash, in or out, at whichever side of the water he crossed
		// (the top, mostly; the side, at an air pocket).
		if !in_water do wr, _ = water_at(s, b.pos - b.vel * dt * 2)
		water_splash(s, wr, b.pos, b.vel)
		if !in_water && speed(b.vel) > 4 do buzz(s, .Water_In, speed(b.vel) / 40) // (a lighter one out)
	}
	if in_water && !b.in_water {
		// The splash: the water takes most of the speed.
		look_impact(&s.look, {0, -1}, abs(b.vel.y), s.tuning.look)
		b.vel *= Vec2{wt.entry_keep_x, wt.entry_keep_y}
		b.burst_t, b.hang_t = 0, 0 // no hang tap in water (the shock instead)
		b.charge_finger, b.charge_t = 0, 0
		if abs(b.vel.y) > 4 do buzz(s, .Water_In, abs(b.vel.y) / 15)
		else if abs(b.vel.x) > 4 do buzz(s, .Water_In, abs(b.vel.x) / 20) // (sideways, into an air pocket's wall of water)
	}
	b.in_water = in_water
	for &f in s.room.flows[:s.room.flow_n] do f.blow = max(f.blow - dt, 0)
	// A swipe that keeps going strokes again (gestures.chain_pt).
	s.recognizer.chain_swipes = in_water
	b.shock_cd = max(b.shock_cd - dt, 0)
	if !b.shock_shown && shock_build(s) > 0 {
		// Stage 2 begins: a light tick, so you know it fires on the lift.
		b.shock_shown = true
		buzz(s, .Shock_Ready)
	}
	if b.shock_fx >= 0 do b.shock_fx += dt
	if in_water {
		b.used_double, b.used_dash, b.used_hang = false, false, false
		b.charge_finger, b.charge_t = 0, 0
		b.stroke_cd = max(b.stroke_cd - dt, 0)
		if b.stroke_cd == 0 && b.stroke_queue > 0 {
			b.stroke_queue -= 1
			stroke(s, b.stroke_dir)
		}
	} else {
		b.stroke_cd, b.stroke_queue = 0, 0
	}
}

// The ball in water (form Ball, no burst).
water_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	flow := water_flow(s, b.pos)
	if b.whirl == 0 do b.vel.y += s.tuning.ball.gravity * wt.gravity * dt // a whirlpool sets your sinking
	// Swim: holding a direction eases toward swim_speed that way (through
	// the water, so a current carries you while you swim).
	if b.move != 0 && (b.vel.x - flow.x) * b.move < wt.swim_speed {
		b.vel.x += b.move * wt.swim_accel * dt
	}
	// The drag pulls you toward the water's own speed (still water: rest).
	if b.whirl == 0 { // in a whirlpool its grip is the drag (whirl_forces)
		b.vel -= (b.vel - flow) * min(wt.drag * dt, 1)
		// A vortex's eye holds you: strokes die there (a Shock gets you out).
		if vortex_eye(s) do b.vel -= (b.vel - flow) * min(wt.vortex_hold * dt, 1)
		// Sinking tops out at sink_max, but a dive (a downward stroke) goes
		// faster for a moment (Mark: S sank no faster than letting go).
		most := flow.y + wt.sink_max
		if b.dive_t > 0 do most = max(most, flow.y + wt.stroke_dive)
		b.vel.y = min(b.vel.y, most)
	}
	b.dive_t = max(b.dive_t - dt, 0)
	// On the bottom: no rolling at land speed, but a held direction still swims.
	if b.grounded && b.move == 0 do b.vel.x -= (b.vel.x - flow.x) * min(wt.drag * 2 * dt, 1)
}

// The disc in water: the usual plate, then the water's (light) drag and
// most of its gravity taken back.
water_disc :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	b.vel.y -= s.tuning.ball.gravity * s.tuning.disc.gravity_scale * (1 - wt.disc_gravity) * dt
	flow := water_flow(s, b.pos)
	if b.whirl != 0 do return
	b.vel -= (b.vel - flow) * min(wt.disc_drag * dt, 1)
	if vortex_eye(s) do b.vel -= (b.vel - flow) * min(wt.vortex_hold * dt, 1)
	b.vel.y = min(b.vel.y, flow.y + wt.sink_max)
}

// A swipe in the water: a stroke that way (or a surface hop). Returns
// false while the last stroke's cooldown runs (the swipe is buffered).
stroke :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	wt := &s.tuning.water
	if b.stroke_cd > 0 {
		// Mid-stroke: queue it (a chained swipe gives one stroke per link,
		// stroke_cd apart).
		b.stroke_queue = min(b.stroke_queue + 1, wt.stroke_queue_max)
		b.stroke_dir = dir
		return true
	}
	w, _ := water_at(s, b.pos)
	b.stroke_cd = wt.stroke_cd
	if b.vortex > 0 {
		// Caught: the stroke's goo pulse, and nothing (only a Shock gets
		// you out).
		finish_kick(s, .Stroke, b.pos, -dir, dir)
		return true
	}
	if dir.y < -0.5 && b.pos.y - w.y < wt.hop_depth {
		// At the surface: hop out.
		b.vel.y = -wt.hop_speed
		b.vel.x = b.vel.x * 0.5 + dir.x * wt.stroke_speed * 0.6
		b.grounded = false
		finish_kick(s, .Surface_Hop, b.pos, {0, -1}, dir)
		return true
	}
	speed := wt.stroke_speed
	if dir.y == 0 do speed = wt.stroke_dart
	if dir.y > 0.5 && dir.x == 0 do speed = wt.stroke_dive
	b.vel = b.vel * wt.stroke_keep + dir * speed
	if dir.y > 0.3 do b.dive_t = wt.dive_time
	b.grounded = false
	finish_kick(s, .Stroke, b.pos, -dir, dir)
	return true
}

// The shock (a column touch in water): an electric ring that hurts plain
// enemies within water.shock_radius of Squishy's surface, and stuns and
// shoves spiked ones. False while it recharges (water.shock_cd).
shock :: proc(s: ^State) -> bool {
	b := &s.ball
	wt := &s.tuning.water
	if b.shock_cd > 0 do return false
	b.shock_cd, b.shock_fx = wt.shock_cd, 0
	r := ball_radius(s) + wt.shock_radius
	for &e, i in s.enemies {
		if !e.alive do continue
		d := e.pos - b.pos
		if linalg.length(d) - s.tuning.enemy.radius > r do continue
		away := linalg.normalize0(d)
		if e.fish {
			// Frozen for a while (it can't be defeated: escape).
			e.stun = max(e.stun, s.tuning.enemy.fish_stun)
			e.vel = away * 1.5
			e.flash = 0.15
		} else if e.spiked {
			e.stun = max(e.stun, wt.shock_stun)
			e.vel += away * wt.shock_push
		} else {
			hit_enemy(s, i, away)
		}
	}
	shock_blocks(s, r)
	// Shocked from inside, a vortex blows out instead of pulling in, for a
	// moment: the way out once it has you (Mark).
	for &f in s.room.flows[:s.room.flow_n] {
		if f.kind != .Vortex do continue
		c := Vec2{f.area.x + f.area.w * 0.5, f.area.y + f.area.h * 0.5}
		if linalg.length(b.pos - c) < f.area.w * 0.5 do f.blow = wt.vortex_blow
	}
	vortex_shot(s)
	s.stats.kicks[.Shock] += 1
	log_event(s, Kick_Kind.Shock, b.pos, {})
	look_impact(&s.look, {0, -1}, 8, s.tuning.look)
	buzz(s, .Shock)
	return true
}

// The shock's visible build-up, 0..1 (stage 2): only once the column
// finger has stayed still (within the move slop) for water.shock_show s,
// so a tap, a swipe or a wiggle never shows it; full after shock_ramp more.
shock_build :: proc(s: ^State) -> f32 {
	b := &s.ball
	wt := &s.tuning.water
	if b.shock_finger == 0 || !b.in_water || b.shock_cd > 0 do return 0
	pos, start, ok := gestures.finger_pos(&s.recognizer, b.shock_finger)
	if !ok || linalg.length(pos - start) > s.tuning.gestures.move_slop do return 0
	held := f32(s.frame_time - b.shock_t0)
	return clamp((held - wt.shock_show) / max(wt.shock_ramp, 0.01), 0, 1)
}

// A cheap hash to 0..1 (for flickering sparks that look random).
spark_rand :: proc(n: int) -> f32 {
	x := u32(n) * 2654435761
	x ~= x >> 15
	x *= 2246822519
	x ~= x >> 13
	return f32(x & 0xffff) / 65535
}

// A jagged bolt from a to b: segs pieces, each knee knocked sideways.
bolt :: proc(r: ^sdl.Renderer, a, b: Vec2, segs, seed: int, jag, width: f32, col: [4]f32) {
	d := b - a
	side := linalg.normalize0(Vec2{-d.y, d.x}) * linalg.length(d) * jag
	prev := a
	for j in 1 ..= segs {
		t := f32(j) / f32(segs)
		off: f32 = j == segs ? 0 : spark_rand(seed * 31 + j) * 2 - 1
		p := a + d * t + side * off
		thick_line(r, prev, p, width, col)
		prev = p
	}
}

draw_shock :: proc(r: ^sdl.Renderer, s: ^State) {
	b := &s.ball
	wt := &s.tuning.water
	ppu := px_per_u(s)
	line := max(ppu * 0.04, s.pixel.block > 0 ? s.pixel.block : 1.5) // at least a block wide
	ELECTRIC :: [4]f32{0.8, 0.97, 1, 1}
	if k := shock_build(s); k > 0 && !s.life.dying {
		// Storing it: Squishy fills with light, sparks jump about inside
		// him, and arcs crawl round his skin, all busier as it builds.
		c := world_to_px(s, b.pos)
		br := ball_radius(s) * ppu
		flick := int(s.frame_time * 24) // sparks re-jump 24 times a second
		soft_ellipse(r, c, {br * (0.35 + 0.55 * k), 0}, {0, br * (0.35 + 0.55 * k)}, {0.85, 0.98, 1, 0.25 + 0.5 * k}, {0.6, 0.9, 1, 0})
		for i in 0 ..< 2 + int(k * 5) {
			seed := flick * 17 + i
			a0 := spark_rand(seed) * math.TAU
			p := c + Vec2{math.cos(a0), math.sin(a0)} * br * 0.75 * spark_rand(seed + 5)
			a1 := a0 + math.PI * (0.6 + 0.8 * spark_rand(seed + 9))
			q := c + Vec2{math.cos(a1), math.sin(a1)} * br * 0.7 * spark_rand(seed + 13)
			bolt(r, p, q, 3, seed, 0.25, line, {1, 1, 1, 0.5 + 0.5 * k})
		}
		rad := br * (1.2 + 0.15 * k)
		ft := f32(s.frame_time)
		for i in 0 ..< 3 + int(k * 4) {
			a0 := f32(i) / f32(3 + int(k * 4)) * math.TAU + ft * 7 + math.sin(ft * 31 + f32(i) * 2.3)
			prev := c + Vec2{math.cos(a0), math.sin(a0)} * rad
			for j in 1 ..= 4 {
				a := a0 + f32(j) * 0.22
				jag := 1 + (j % 2 == 0 ? 0.12 : -0.08) * (0.6 + 0.4 * math.sin(ft * 53 + f32(i * 7 + j)))
				p := c + Vec2{math.cos(a), math.sin(a)} * rad * jag
				thick_line(r, prev, p, line, {0.8, 0.97, 1, 0.35 + 0.6 * k})
				prev = p
			}
		}
	}
	T :: 0.3
	if b.shock_fx < 0 || b.shock_fx > T || s.life.dying do return
	// Releasing it: a flash and lightning out to the reach (and into every
	// enemy it reaches), and a smooth ring (water.shock_ring): a shockwave
	// spreading out quickly, or one at the reach's edge. (Mark dropped the
	// zigzag ring: it read as a star.)
	k := b.shock_fx / T
	c := world_to_px(s, b.pos)
	reach := (ball_radius(s) + wt.shock_radius) * ppu
	fade := 1 - k
	if k < 0.35 do soft_ellipse(r, c, {reach * 0.8, 0}, {0, reach * 0.8}, {0.9, 1, 1, 0.45 * (1 - k / 0.35)}, {0.6, 0.9, 1, 0})
	flick := int(s.frame_time * 30)
	for i in 0 ..< 8 {
		a := (f32(i) + spark_rand(i * 7 + flick) * 0.6) / 8 * math.TAU
		tip := c + Vec2{math.cos(a), math.sin(a)} * reach * (0.75 + 0.25 * spark_rand(i + flick * 3))
		bolt(r, c, tip, 5, i + flick * 11, 0.18, line, {ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, fade})
	}
	for e, i in s.enemies {
		if !e.alive && e.respawn < s.tuning.enemy.respawn - T do continue
		if linalg.length(e.pos - b.pos) - s.tuning.enemy.radius > wt.shock_radius + ball_radius(s) do continue
		bolt(r, c, world_to_px(s, e.pos), 6, i * 5 + flick, 0.15, line * 1.5, {1, 1, 0.85, fade})
	}
	switch int(wt.shock_ring) {
	case 1:
		// A shockwave: out from his skin to the reach in shock_ring_time,
		// easing out, then it fades over the rest.
		u := clamp(b.shock_fx / max(wt.shock_ring_time, 0.01), 0, 1)
		u = 1 - (1 - u) * (1 - u)
		rad := (ball_radius(s) + wt.shock_radius * u) * ppu
		circle_line(r, c, rad, line * (2 - u), {0.8, 0.97, 1, 0.95 * fade})
	case 2:
		// At the edge: the ring is there at once, marking the reach.
		circle_line(r, c, reach, line * 1.5, {0.8, 0.97, 1, 0.95 * fade})
	}
}

// A smooth circle outline, segment count from its size.
circle_line :: proc(r: ^sdl.Renderer, c: Vec2, rad, w: f32, col: [4]f32) {
	n := clamp(int(rad * 0.25), 24, 96)
	prev := c + Vec2{rad, 0}
	for i in 1 ..= n {
		a := f32(i) / f32(n) * math.TAU
		p := c + Vec2{math.cos(a), math.sin(a)} * rad
		thick_line(r, prev, p, w, col)
		prev = p
	}
}

// Where an upwelling breaks the surface under a fountain: the water domes
// up and boils with foam, a jet of drops shoots up the column, and at the
// top they spill out over both sides and fall back, like a fountain's
// plume.
draw_fountain_jet :: proc(r: ^sdl.Renderer, s: ^State, f: Flow) {
	k := px_per_u(s)
	t := f32(s.world_time)
	a := f.area
	cx := a.x + a.w * 0.5
	base := a.y + a.h // the surface
	h := a.h
	dot := max(k * 0.18, s.pixel.block * 2)
	// The dome: the surface humps up over the upwelling, bobbing, with a
	// bright rim like the surface line.
	bob := 0.15 * math.sin(t * 9) + 0.07 * math.sin(t * 23)
	dh := 0.8 + bob
	hw := a.w * 0.5
	// Drawn after Squishy and see-through like the water itself, so when he
	// rides up through it he's inside the bulge, not behind or in front.
	ROWS :: 16
	verts: [ROWS * 3]sdl.Vertex
	wc := sdl.FColor{0.2, 0.5, 0.9, 0.28} // the water's top colour (draw_water)
	foot := world_to_px(s, {cx, base})
	prev: Vec2
	for j in 0 ..= ROWS {
		u := f32(j) / ROWS * 2 - 1 // -1..1 across
		q := world_to_px(s, {cx + u * hw, base - dh * (1 - u * u)})
		if j > 0 {
			verts[(j - 1) * 3 + 0] = {position = to_fp(foot), color = wc}
			verts[(j - 1) * 3 + 1] = {position = to_fp(prev), color = wc}
			verts[(j - 1) * 3 + 2] = {position = to_fp(q), color = wc}
		}
		prev = q
	}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], ROWS * 3, nil, 0)
	for j in 1 ..= ROWS {
		u0 := f32(j - 1) / ROWS * 2 - 1
		u1 := f32(j) / ROWS * 2 - 1
		p0 := world_to_px(s, {cx + u0 * hw, base - dh * (1 - u0 * u0)})
		p1 := world_to_px(s, {cx + u1 * hw, base - dh * (1 - u1 * u1)})
		thick_line(r, p0, p1, thin_line(s) * 1.5, {0.8, 0.95, 1, 0.9})
	}
	// Foam: white blobs churning on the dome.
	for i in 0 ..< 12 {
		fi := f32(i)
		u := math.mod(fi * 0.37 + t * (0.3 + 0.1 * math.mod(fi, 3)), 1) * 1.8 - 0.9
		y := base - dh * (1 - u * u) + 0.05 - 0.15 * math.abs(math.sin(t * 7 + fi))
		p := world_to_px(s, {cx + u * hw, y})
		fill_rect(r, p - dot * 0.5, {dot, dot}, {1, 1, 1, 0.85})
	}
	// The jet: drops racing up the middle, thinning out as they rise...
	N :: 36
	for i in 0 ..< N {
		fi := f32(i)
		life := 0.55 + 0.25 * spark_rand(i * 3)
		ph := math.mod(t / life + fi * 0.618, 1) // 0 at the surface, 1 back down
		side: f32 = (i % 2 == 0) ? 1 : -1
		x0 := cx + (spark_rand(i * 7) - 0.5) * a.w * 0.35
		up := h * (0.85 + 0.2 * spark_rand(i * 11)) // how high it goes
		// Up fast and straight, then at the top out over the side and down.
		yy := base - up * (1 - (1 - ph) * (1 - ph) * (1 - ph)) // eases into the top
		xx := x0
		al: f32 = 0.8
		if ph > 0.6 {
			q := (ph - 0.6) / 0.4
			xx = x0 + side * (a.w * 0.35 + 1.5 * spark_rand(i * 13)) * q
			yy = base - up + up * 0.55 * q * q // spills back down outside the column
			al = 0.8 * (1 - q)
		}
		p := world_to_px(s, {xx, yy})
		sz := dot * (ph < 0.6 ? 1 : 0.8)
		fill_rect(r, p - sz * 0.5, {sz, sz * (ph < 0.5 ? 2 : 1)}, {0.9, 0.98, 1, al})
	}
	// ...and a frothy crest where the jet tops out.
	for i in 0 ..< 5 {
		fi := f32(i)
		c := Vec2{cx + (fi - 2) * a.w * 0.12, a.y + 0.6 + 0.25 * math.sin(t * 11 + fi * 1.7)}
		rr := (0.5 + 0.15 * math.sin(t * 13 + fi)) * k
		soft_ellipse(r, world_to_px(s, c), {rr, 0}, {0, rr * 0.8}, {1, 1, 1, 0.75}, {0.8, 0.95, 1, 0})
	}
}

// The jellyfish bell: sinking flattens it a little (a target for the
// squash spring, along the vertical).
water_bell :: proc(s: ^State) -> f32 {
	b := &s.ball
	if !b.in_water || b.grounded || b.form != .Ball do return 0
	return s.tuning.water.bell * clamp(b.vel.y / max(s.tuning.water.sink_max, 0.1), 0, 1)
}

draw_water :: proc(r: ^sdl.Renderer, s: ^State) {
	ppu := px_per_u(s)
	t := f32(s.world_time)
	for w in s.room.waters[:s.room.water_n] {
		p := world_to_px(s, {w.x, w.y})
		size := Vec2{w.w, w.h} * ppu
		gradient_rect(r, p, size, {0.25, 0.72, 0.85, 0.32}, {0.06, 0.32, 0.55, 0.5}) // (turquoise, deepening: the color pass)
		// The surface: a bright line with a slow wave.
		N :: 48
		prev: Vec2
		for i in 0 ..= N {
			x := w.x + w.w * f32(i) / N
			y := w.y + 0.06 * math.sin(x * 1.7 + t * 2.2)
			q := world_to_px(s, {x, y})
			if i > 0 do thick_line(r, prev, q, max(ppu * 0.05, 1.5), {0.7, 0.9, 1, 0.7})
			prev = q
		}
	}
}

/*
Moving water (Room.flows), four kinds of water in the water room:
- placid: no flow at all.
- Current: the water in its area moves at vel (west through the middle, or
  up from the seabed: an upwelling). Water drag pulls you toward the
  water's speed, not toward stillness, so you're carried; swimming and
  strokes are relative to the water.
- Fountain: above the surface over an upwelling, a column of spray that
  lifts you (any form) toward vel, and keeps you in its middle.
- Vortex: a spiral round the area's center (radius area.w/2), in the
  screen's plane. Spins at up to spin u/s at the core's edge (slower inside,
  fading to nothing at the rim) and draws you in at inflow u/s. Not placed
  in the sandbox (kept for later water levels, maybe in clusters).
- Whirlpool: a funnel seen from the side, from its area's top (wide,
  area.w/2 each side) down to a spout at its bottom (core each side). It
  spins you round its axis, which from the side is a swing side to side:
  slow and wide at the top (period swing_top), quick and narrow at the
  bottom (swing_bottom), while it pulls you down (pull_top..pull_bottom).
  Near the top it holds you loosely (strokes get you out); deep down it
  doesn't let go. Below the spout a current spits you out. On the back half
  of the swing Squishy looks smaller and darker (whirl_back).
*/

Flow_Kind :: enum {
	Current,
	Fountain,
	Vortex,
	Whirlpool,
}

Flow :: struct {
	kind:   Flow_Kind,
	area:   Rect,
	vel:    Vec2, // Current / Fountain: the water's (spray's) velocity
	spin:   f32,  // Vortex: u/s round at the core's edge (clockwise on screen)
	core:   f32,  // Vortex: u: the core's radius
	inflow: f32,  // Vortex: u/s drawn toward the middle...
	blow:   f32,  // ...except for this many s after a Shock inside it: it pushes out instead (water.vortex_blow)
	// Whirlpool: core = the spout's half-width; seconds per swing at the
	// top and bottom; u/s pulled down at the top and bottom.
	swing_top, swing_bottom: f32,
	pull_top, pull_bottom:   f32,
}

// A splash of drops (juice.splash) where Squishy crosses water w's edge
// at p, thrown back out of the water: a crown, wider the faster he went.
water_splash :: proc(s: ^State, w: Rect, p, vel: Vec2) {
	jt := &s.tuning.juice
	if !jt.on || jt.splash <= 0 || w.w <= 0 do return
	// The nearest side of the water: its normal, pointing out of the water.
	d := [4]f32{abs(p.y - w.y), abs(w.y + w.h - p.y), abs(p.x - w.x), abs(w.x + w.w - p.x)}
	nrm := [4]Vec2{{0, -1}, {0, 1}, {-1, 0}, {1, 0}}
	best := 0
	for i in 1 ..< 4 do if d[i] < d[best] do best = i
	out := nrm[best]
	at := p
	switch best {
	case 0: at.y = w.y
	case 1: at.y = w.y + w.h
	case 2: at.x = w.x
	case 3: at.x = w.x + w.w
	}
	sp := clamp(speed(vel), 3, 18)
	n := int(jt.splash * clamp(sp / 10, 0.5, 1.5))
	side := Vec2{-out.y, out.x}
	for i in 0 ..< n {
		f := (f32(i) + 0.5) / f32(n) * 2 - 1 // -1 .. 1 across the crown
		r := spark_rand(i * 7 + int(s.tick))
		dir := linalg.normalize0(out * (1 - 0.6 * abs(f)) + side * f * 0.9)
		v := dir * sp * (0.35 + 0.35 * r) + Vec2{vel.x, 0} * 0.15
		add_bit(s, {kind = .Juice, pos = at + side * f * 0.4, vel = v, life = 0.45 + 0.25 * r, size = 0.06 + 0.05 * spark_rand(i + 3), col = {0.75, 0.9, 1, 0.85}})
	}
}

// The water's velocity at p (u/s, y down). Zero outside the water.
water_flow :: proc(s: ^State, p: Vec2) -> Vec2 {
	if _, ok := water_at(s, p); !ok do return {}
	v: Vec2
	for f in s.room.flows[:s.room.flow_n] {
		switch f.kind {
		case .Current:
			if in_rect(f.area, p) do v += f.vel
		case .Fountain, .Whirlpool:
		case .Vortex:
			v += vortex_vel(f, p)
		}
	}
	return v
}

// Caught in a vortex's eye.
vortex_eye :: proc(s: ^State) -> bool {
	return s.ball.vortex > 0
}

vortex_center :: proc(f: Flow) -> Vec2 {
	return {f.area.x + f.area.w * 0.5, f.area.y + f.area.h * 0.5}
}

// A vortex's grip (Mark, 2026-12-17: he swam straight through it). Into its
// eye (the core), and it has you: you circle there, strokes and swimming
// do nothing, and it flushes you back to the checkpoint (health.odin)
// unless a Shock blasts you out (shock). Called after the forces, before
// the move.
vortex_grip :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	if b.vortex > 0 {
		f := s.room.flows[b.vortex - 1]
		if !b.in_water || s.life.dying || f.kind != .Vortex || f.blow > 0 {
			b.vortex = 0
			return
		}
	} else {
		if !b.in_water || s.life.dying || b.burst_t > 0 do return
		for f, i in s.room.flows[:s.room.flow_n] {
			if f.kind != .Vortex || f.blow > 0 do continue
			if linalg.length(b.pos - vortex_center(f)) >= max(f.core, 0.5) do continue
			b.vortex = i + 1
			d := linalg.normalize0(b.vel)
			b.vortex_dir = d != {} ? d : {1, 0}
			b.stroke_queue = 0
			if b.form == .Disc do set_form(s, .Ball)
			note_input(s, "vortex: caught")
			buzz(s, .Vortex_Caught)
			look_impact(&s.look, linalg.normalize0(b.vel), 10, s.tuning.look)
			break
		}
		if b.vortex == 0 do return
	}
	// Round the eye, clockwise like the water, quicker the longer it has
	// you; and spun (drawn rolling).
	f := s.room.flows[b.vortex - 1]
	c := vortex_center(f)
	held := s.life.swirl
	rate := 4 + 3 * held
	ang := math.atan2(b.pos.y - c.y, b.pos.x - c.x) + rate * dt
	want := c + Vec2{math.cos(ang), math.sin(ang)} * wt.vortex_orbit * (1 - 0.5 * min(held / max(wt.vortex_flush, 0.1), 1))
	b.vel = (want - b.pos) / max(dt, 1e-4) * 0.25
	b.roll += rate * 1.5 * dt
	b.grounded = false
}

// A Shock while caught: out of the eye, fast, the way you came in (or the
// way you hold).
vortex_shot :: proc(s: ^State) {
	b := &s.ball
	if b.vortex == 0 do return
	dir := b.vortex_dir
	if b.move != 0 do dir = {b.move, 0}
	else if abs(dir.x) >= 0.3 do dir = {math.sign(dir.x), 0} // (level: through a doorway, not into its wall)
	b.vel = linalg.normalize0(dir) * s.tuning.water.vortex_shot
	b.vortex = 0
	note_input(s, "vortex: shot out")
}

vortex_vel :: proc(f: Flow, p: Vec2) -> Vec2 {
	c := Vec2{f.area.x + f.area.w * 0.5, f.area.y + f.area.h * 0.5}
	rim := f.area.w * 0.5
	d := p - c
	dist := linalg.length(d)
	if dist >= rim || dist < 0.001 do return {}
	core := clamp(f.core, 0.01, rim * 0.99)
	k := dist < core ? dist / core : (rim - dist) / (rim - core)
	u := d / dist
	tangent := Vec2{-u.y, u.x} // y down: clockwise on screen
	if f.blow > 0 do return tangent * f.spin * k * 0.5 + u * f.inflow * 1.3 * min(dist / core + 0.5, 1) // blowing out (a Shock)
	return tangent * f.spin * k - u * f.inflow * min(dist / core, 1) * min(k * 3, 1)
}

// The fountain spray at p, if any (above the water).
fountain_at :: proc(s: ^State, p: Vec2) -> (Flow, bool) {
	for f in s.room.flows[:s.room.flow_n] {
		if f.kind == .Fountain && in_rect(f.area, p) do return f, true
	}
	return {}, false
}

// Out of the water, in a fountain: lifted toward its speed (gravity still
// pulls, so you rise a little slower), and pulled to its middle. Any form.
fountain_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	if b.in_water || b.burst_t > 0 do return
	f, ok := fountain_at(s, b.pos)
	if !ok do return
	wt := &s.tuning.water
	b.vel += (f.vel - b.vel) * Vec2{0.3, 1} * min(wt.fountain_grip * dt, 1)
	mid := f.area.x + f.area.w * 0.5
	b.vel.x += (mid - b.pos.x) * wt.fountain_center * dt
	b.grounded = false
}

draw_flows :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	t := f32(s.world_time)
	line := max(k * 0.05, thin_line(s))
	for f in s.room.flows[:s.room.flow_n] {
		a := f.area
		switch f.kind {
		case .Current, .Fountain:
			spd := linalg.length(f.vel)
			if spd <= 0 do continue
			d := f.vel / spd
			up := abs(f.vel.y) >= abs(f.vel.x)
			span := up ? a.h : a.w
			n := int(max(a.w * a.h / (f.kind == .Fountain ? 2 : 6), 8))
			col := f.kind == .Fountain ? [4]f32{0.85, 0.95, 1, 0.45} : [4]f32{0.7, 0.9, 1, 0.3}
			if f.kind == .Fountain && s.tuning.look.zone_tint > 0 do fill_rect(r, world_to_px(s, {a.x, a.y}), Vec2{a.w, a.h} * k, {0.6, 0.85, 1, 0.07})
			for i in 0 ..< n {
				fi := f32(i)
				along := math.mod(t * spd * (0.7 + math.mod(fi * 0.31, 0.6)) + fi * 3.1, span)
				across := math.mod(fi * 2.37, up ? a.w : a.h)
				q: Vec2
				if up {
					q = {a.x + across, f.vel.y < 0 ? a.y + a.h - along : a.y + along}
				} else {
					q = {f.vel.x > 0 ? a.x + along : a.x + a.w - along, a.y + across}
				}
				p0 := world_to_px(s, q)
				thick_line(r, p0, p0 - d * 0.9 * k, line, col)
			}
			if f.kind == .Fountain do draw_fountain_jet(r, s, f)
		case .Whirlpool:
			draw_whirlpool(r, s, f)
		case .Vortex: // (draw_vortices: under Squishy and the rock)
		}
	}
}

// How deep in the funnel p is (0 top .. 1 spout), its half-width there,
// and whether p is inside it (with a little margin).
whirl_at :: proc(f: Flow, p: Vec2, margin: f32 = 0) -> (depth, half: f32, inside: bool) {
	a := f.area
	depth = (p.y - a.y) / max(a.h, 0.01)
	half = math.lerp(a.w * 0.5, f.core, clamp(depth, 0, 1))
	c := a.x + a.w * 0.5
	inside = depth >= 0 && depth <= 1 && abs(p.x - c) <= half + margin
	return
}

// The whirlpool's hold on you (any form, in water): eases your speed
// toward the swing and the pull, loosely at the top, tightly deep down.
whirl_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	if !b.in_water || b.burst_t > 0 {
		b.whirl = 0
		return
	}
	if b.whirl != 0 {
		// Still in it? (A margin so the swing's lag doesn't drop you.)
		_, _, inside := whirl_at(s.room.flows[b.whirl - 1], b.pos, wt.whirl_margin)
		if !inside do b.whirl = 0
	}
	if b.whirl == 0 {
		for f, i in s.room.flows[:s.room.flow_n] {
			if f.kind != .Whirlpool do continue
			_, half, inside := whirl_at(f, b.pos)
			if !inside do continue
			// Join the swing where you are, going the way you're going.
			c := f.area.x + f.area.w * 0.5
			th := math.asin(clamp((b.pos.x - c) / max(half, 0.01), -1, 1))
			if b.vel.x < 0 do th = math.PI - th
			b.whirl, b.whirl_phase = i + 1, th
			break
		}
		if b.whirl == 0 do return
	}
	f := s.room.flows[b.whirl - 1]
	depth, half, _ := whirl_at(f, b.pos)
	depth = clamp(depth, 0, 1)
	period := math.lerp(f.swing_top, f.swing_bottom, depth)
	w := math.TAU / max(period, 0.05)
	b.whirl_phase = math.mod(b.whirl_phase + w * dt, math.TAU)
	c := f.area.x + f.area.w * 0.5
	want := Vec2{
		half * w * math.cos(b.whirl_phase) + (c + half * math.sin(b.whirl_phase) - b.pos.x) * wt.whirl_track,
		math.lerp(f.pull_top, f.pull_bottom, depth),
	}
	grip := math.lerp(wt.whirl_grip_top, wt.whirl_grip_bottom, depth * depth)
	b.vel += (want - b.vel) * min(grip * dt, 1)
	b.grounded = false
}

// 0 in front .. 1 at the back of the whirlpool's swing.
whirl_back :: proc(s: ^State) -> f32 {
	b := &s.ball
	if b.whirl == 0 do return 0
	return max(-math.cos(b.whirl_phase), 0)
}

draw_whirlpool :: proc(r: ^sdl.Renderer, s: ^State, f: Flow) {
	k := px_per_u(s)
	t := f32(s.world_time)
	line := max(k * 0.05, 1.5)
	a := f.area
	c := a.x + a.w * 0.5
	// The funnel's walls.
	for side in ([2]f32{-1, 1}) {
		p0 := world_to_px(s, {c + side * a.w * 0.5, a.y})
		p1 := world_to_px(s, {c + side * f.core, a.y + a.h})
		thick_line(r, p0, p1, line, {0.7, 0.9, 1, 0.2})
	}
	// Rings at a few depths, seen a little from above (flat ellipses),
	// with bright streaks going round: the back half faint, the front bright.
	RINGS :: 7
	N :: 24
	for i in 0 ..< RINGS {
		d := (f32(i) + 0.5) / RINGS
		half := math.lerp(a.w * 0.5, f.core, d)
		y := a.y + a.h * d
		tilt := half * 0.18
		period := math.lerp(f.swing_top, f.swing_bottom, d)
		spin := t * math.TAU / max(period, 0.05)
		prev: Vec2
		for j in 0 ..= N {
			th := f32(j) / N * math.TAU
			q := world_to_px(s, {c + half * math.sin(th), y - tilt * math.cos(th)})
			front := math.cos(th) > 0
			if j > 0 do thick_line(r, prev, q, line, {0.7, 0.9, 1, front ? 0.22 : 0.08})
			prev = q
		}
		for m in 0 ..< 3 {
			th0 := spin + f32(m) / 3 * math.TAU + f32(i) * 0.9
			prev = world_to_px(s, {c + half * math.sin(th0), y - tilt * math.cos(th0)})
			for j in 1 ..= 5 {
				th := th0 - f32(j) * 0.12
				q := world_to_px(s, {c + half * math.sin(th), y - tilt * math.cos(th)})
				front := math.cos(th) > 0
				thick_line(r, prev, q, line * 1.3, {0.85, 0.97, 1, front ? 0.55 : 0.2})
				prev = q
			}
		}
	}
}

// The vortices: the hollow and the eye under Squishy (caught, he's seen
// in the eye; front = false), the arms, foam and rim over the water's
// tint (front = true). Both under the rock (drawn again over the water), so
// a big one stays in its water.
draw_vortices :: proc(r: ^sdl.Renderer, s: ^State, front: bool) {
	for f in s.room.flows[:s.room.flow_n] do if f.kind == .Vortex do draw_vortex(r, s, f, front)
}

// A vortex (Mark, 2026-12-17: stronger, and looking it): a dark hollow
// in the water, thick spiral arms turning (always visibly, however gently
// the water itself turns), a ring of streaks marking its reach, foam and
// bubbles drawn in faster near the eye, and the eye pulsing (racing when it
// has Squishy). After a Shock it all runs outward, bright.
draw_vortex :: proc(r: ^sdl.Renderer, s: ^State, f: Flow, front: bool) {
	k := px_per_u(s)
	t := f32(s.world_time)
	line := max(k * 0.05, thin_line(s))
	c := vortex_center(f)
	cp := world_to_px(s, c)
	rim := f.area.w * 0.5
	blow := f.blow > 0
	caught := s.ball.vortex > 0 && s.room.flows[s.ball.vortex - 1].area == f.area
	spin := max(f.spin, 4) // (what you see turn: even a vortex that barely moves you visibly churns)
	turn := t * spin / max(f.core * 2, 1) * (caught ? 1.8 : 1)
	if blow do turn = -turn * 0.5
	if !front {
		// The hollow, darker toward the eye; the eye pulsing in it.
		hollow := blow ? [4]f32{0.8, 0.95, 1, 0.3 * min(f.blow * 2, 1)} : [4]f32{0, 0.02, 0.08, caught ? 0.8 : 0.65}
		soft_ellipse(r, cp, {rim * k, 0}, {0, rim * k}, hollow, {hollow.r, hollow.g, hollow.b, 0})
		pulse := math.sin(t * (caught ? 18 : 6))
		eye := blow ? [4]f32{0.85, 0.97, 1, 0.7 * min(f.blow * 2, 1)} : [4]f32{0, 0, 0.03, 0.85 + 0.1 * pulse}
		er := f.core * k * (blow ? 1.6 : 1.1 + 0.1 * pulse)
		soft_ellipse(r, cp, {er, 0}, {0, er}, eye, {eye.r, eye.g, eye.b, 0})
		return
	}
	// Its reach: short streaks round the rim, turning with it.
	RIM_N :: 24
	for i in 0 ..< RIM_N {
		a0 := f32(i) / RIM_N * math.TAU + turn * 0.5
		a1 := a0 + 0.12
		q0 := world_to_px(s, c + Vec2{math.cos(a0), math.sin(a0)} * rim * 0.97)
		q1 := world_to_px(s, c + Vec2{math.cos(a1), math.sin(a1)} * rim * 0.97)
		thick_line(r, q0, q1, line, {0.75, 0.92, 1, 0.3})
	}
	// Spiral arms, thick at the rim and thinning into the eye.
	ARMS :: 6
	N :: 24
	for arm in 0 ..< ARMS {
		prev: Vec2
		for j in 0 ..= N {
			fj := f32(j) / N
			rad := rim * (0.95 - 0.85 * fj)
			ang := f32(arm) / ARMS * math.TAU + turn + fj * 3.2
			q := world_to_px(s, c + Vec2{math.cos(ang), math.sin(ang)} * rad)
			if j > 0 {
				col := blow ? [4]f32{0.9, 0.98, 1, 0.75 * (1 - fj * 0.5)} : [4]f32{0.6, 0.86, 1, 0.8 * (0.35 + 0.65 * math.sin(fj * math.PI))}
				thick_line(r, prev, q, line * (2.4 - 1.5 * fj), col)
			}
			prev = q
		}
	}
	if !s.tuning.juice.on do return
	// Foam and bubbles drawn in (faster near the eye), starting over at
	// the rim; out from the eye after a Shock.
	for i in 0 ..< 36 {
		life := 1.6 + spark_rand(i * 5) * 1.2
		ph := math.mod(t / life + spark_rand(i * 3 + 1), 1)
		ease := ph * ph // (speeding up as it nears the eye)
		rad := rim * (1.05 - 0.95 * ease)
		if blow do rad = rim * (0.1 + 0.95 * ph)
		ang := spark_rand(i * 11) * math.TAU + turn * 1.5 + ease * 4
		q := world_to_px(s, c + Vec2{math.cos(ang), math.sin(ang)} * rad)
		a := 0.9 * math.sin(ph * math.PI)
		size := max((i % 3 == 0 ? 0.13 : 0.07) * k * (1.2 - 0.6 * ease), s.pixel.block * 0.5)
		if i % 3 == 0 {
			disc_fill(r, q, size, {0.85, 0.95, 1, a * 0.55}) // a bubble: a ring with a bright spot
			disc_fill(r, q, size * 0.6, {0.1, 0.25, 0.45, a * 0.45})
			disc_fill(r, q - Vec2{size, size} * 0.3, size * 0.3, {1, 1, 1, a})
		} else {
			disc_fill(r, q, size, {0.85, 0.95, 1, a})
		}
	}
}
