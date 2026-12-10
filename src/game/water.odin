package game

import "core:math"
import sdl "vendor:sdl3"

/*
Water: Super Mario World-style swimming that looks like a jellyfish.

In water gravity is weak, you sink slowly (water.sink_max), the water drags
on you, and holding left or right swims that way. Every swipe is a stroke
in its own direction (unlimited, water.stroke_cd apart): N/NE/NW push up
like an SMW stroke, S dives, E/W dart. The air moves (double jump, air
dash) don't exist underwater; kicking an enemy still works; the Hang Tap is
left in for testing. Near the surface an up-stroke is a surface hop: out
of the water with about a jump. Entering the water damps your speed (the
splash). The disc keeps most of its speed (water.disc_drag) and hardly
sinks: the way to glide far underwater. Each stroke is a jellyfish bell
pulse (the goo pushes out the back); sinking, the bell flattens a little.
*/

// Called every tick before the forces: entering and leaving the water.
water_tick :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	_, in_water := water_at(s, b.pos)
	if in_water && !b.in_water {
		// The splash: the water takes most of the speed.
		look_impact(&s.look, {0, -1}, abs(b.vel.y), s.tuning.look)
		b.vel *= Vec2{wt.entry_keep_x, wt.entry_keep_y}
		b.burst_t = 0
		b.used_hang = false // a fresh hang tap in the water (testing)
		if abs(b.vel.y) > 4 do haptic(s, 0.5, 0.2)
	}
	b.in_water = in_water
	if in_water {
		b.used_double, b.used_dash = false, false
		b.stroke_cd = max(b.stroke_cd - dt, 0)
	} else {
		b.stroke_cd = 0
	}
}

// The ball in water (form Ball, no burst).
water_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	b.vel.y += s.tuning.ball.gravity * wt.gravity * dt
	// Swim: holding a direction eases toward swim_speed that way.
	if b.move != 0 && b.vel.x * b.move < wt.swim_speed {
		b.vel.x += b.move * wt.swim_accel * dt
	}
	b.vel *= 1 - min(wt.drag * dt, 1)
	b.vel.y = min(b.vel.y, wt.sink_max)
	// On the bottom: no rolling at land speed, but a held direction still swims.
	if b.grounded && b.move == 0 do b.vel.x -= b.vel.x * min(wt.drag * 2 * dt, 1)
}

// The disc in water: the usual plate, then the water's (light) drag and
// most of its gravity taken back.
water_disc :: proc(s: ^State, dt: f32) {
	b := &s.ball
	wt := &s.tuning.water
	b.vel.y -= s.tuning.ball.gravity * s.tuning.disc.gravity_scale * (1 - wt.disc_gravity) * dt
	b.vel *= 1 - min(wt.disc_drag * dt, 1)
	b.vel.y = min(b.vel.y, wt.sink_max)
}

// A swipe in the water: a stroke that way (or a surface hop). Returns
// false while the last stroke's cooldown runs (the swipe is buffered).
stroke :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	wt := &s.tuning.water
	if b.stroke_cd > 0 do return false
	w, _ := water_at(s, b.pos)
	b.stroke_cd = wt.stroke_cd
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
	b.grounded = false
	finish_kick(s, .Stroke, b.pos, -dir, dir)
	return true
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
		gradient_rect(r, p, size, {0.2, 0.5, 0.9, 0.28}, {0.05, 0.15, 0.45, 0.45})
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
