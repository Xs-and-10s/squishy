package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

import "../gestures"

/*
Health and the fail loop.

A hit (a bad bump off an enemy) wounds Squishy: the goo is
drawn smaller and dimmer, and for health.mercy s nothing hurts him (he
flickers and passes through enemies). The last hit (health.hits) splats
him: goo droplets in slow motion, a fade, and he reforms at the last
checkpoint he touched, healed, with Hang Tap ready. No lives, no game over.
Spikes (floor, ceiling, wall) kill in one hit, Mega Man X style
(health.spikes_kill; off = an ordinary hit), except during mercy.
Touching a checkpoint post makes it the respawn point and heals (once per
checkpoint: health.checkpoint_heals_once).
*/

SPLAT_DROPS :: 12

Life :: struct {
	wounds:     int,
	mercy_t:    f32, // s left of mercy (no hurt)
	checkpoint: int, // 1 + the room checkpoint to respawn at; 0 = the room's start
	healed_at:  [MAX_CHECKPOINTS]bool, // checkpoints that have given their heal
	dying:      bool,
	dead_t:     f32, // s since the splat (real time)
	fade_in:    f32, // s left of the fade back in after reforming
	shrink:     f32, // drawn size = 1 - shrink (a spring: grows back with a wobble)
	shrink_v:   f32,
	drops:      [SPLAT_DROPS]struct {
		pos, vel: Vec2,
		r:        f32,
	},
}

can_hurt :: proc(s: ^State) -> bool {
	return !s.life.dying && s.life.mercy_t <= 0
}

wounded :: proc(s: ^State) -> bool {
	return s.life.wounds > 0 && !s.life.dying
}

// One hit. The knockback is the caller's.
hurt :: proc(s: ^State) {
	ht := &s.tuning.health
	s.life.wounds += 1
	s.life.mercy_t = ht.mercy
	s.ball.hit_flash = 0.3
	s.stats.ouches += 1
	if s.life.wounds >= max(ht.hits, 1) {
		splat(s)
		return
	}
	haptic(s, 1, 0.9)
	note_input(s, "hurt: wounded")
}

// The last hit: goo everywhere, then back to the checkpoint.
splat :: proc(s: ^State) {
	b := &s.ball
	l := &s.life
	l.dying, l.dead_t = true, 0
	for &d, i in l.drops {
		a := f32(i) / SPLAT_DROPS * math.TAU + 0.3 * math.sin(f32(i) * 7.1)
		speed := 6 + 3 * (0.5 + 0.5 * math.sin(f32(i) * 3.7))
		d.pos = b.pos
		d.vel = Vec2{math.cos(a), math.sin(a) - 0.6} * speed + b.vel * 0.3
		d.r = s.tuning.ball.radius * (0.25 + 0.15 * (0.5 + 0.5 * math.cos(f32(i) * 5.3)))
	}
	b.vel, b.burst_t, b.hang_t = {}, 0, 0
	haptic(s, 1, 0.4)
	note_input(s, "hurt: SPLAT")
}

respawn_point :: proc(s: ^State) -> Vec2 {
	r := s.tuning.ball.radius
	i := s.life.checkpoint - 1
	if i >= 0 && i < s.room.checkpoint_n do return s.room.checkpoints[i] - {0, r + 0.001}
	return s.room.start
}

respawn :: proc(s: ^State) {
	ht := &s.tuning.health
	p := respawn_point(s)
	cp := s.life.checkpoint
	s.ball = {pos = p, shock_fx = -1}
	camera_reset(s, p)
	healed := s.life.healed_at
	s.life = {checkpoint = cp, healed_at = healed, mercy_t = ht.respawn_mercy, fade_in = ht.fade_time}
	// Every finger starts over (the touches during the splat were ignored).
	gestures.init(&s.recognizer, s.tuning.gestures)
	restore_crumbled(s)
	reset_movers(s)
	reset_logic(s)
	note_input(s, "respawn")
}

// Real-time dt.
health_tick :: proc(s: ^State, dt: f32) {
	ht := &s.tuning.health
	l := &s.life
	b := &s.ball
	l.mercy_t = max(l.mercy_t - dt, 0)
	l.fade_in = max(l.fade_in - dt, 0)
	if l.dying {
		l.dead_t += dt
		wdt := dt * world_scale(s)
		for &d in l.drops {
			d.vel.y += s.tuning.ball.gravity * 0.6 * wdt
			d.pos += d.vel * wdt
		}
		if l.dead_t >= ht.splat_time + ht.fade_time do respawn(s)
		return
	}

	// The wound's size: a spring, so healing grows him back with a wobble.
	want: f32 = l.wounds > 0 ? 1 - ht.wound_scale : 0
	l.shrink_v += ((want - l.shrink) * 220 - l.shrink_v * 14) * dt
	l.shrink = clamp(l.shrink + l.shrink_v * dt, -0.15, 0.6)

	// Spikes: one hit kills (health.spikes_kill, Mega Man X), else a hit
	// that throws you off them. Mercy protects you from them too.
	rad := s.tuning.ball.radius
	for i in 0 ..< s.room.spike_n {
		sp := s.room.spikes[i]
		q := closest_point(sp.area, b.pos)
		if linalg.length(q - b.pos) >= rad do continue
		if !can_hurt(s) do break
		c := sp.area
		side := b.pos.x < c.x + c.w * 0.5 ? f32(-1) : 1
		b.burst_t = 0
		if sp.point.y != 0 {
			b.vel = {side * ht.spike_knock * 0.35, sp.point.y * ht.spike_knock}
		} else {
			b.vel = {sp.point.x * ht.spike_knock, -ht.spike_knock * 0.5}
		}
		b.grounded = false
		if ht.spikes_kill do l.wounds = max(l.wounds, max(ht.hits, 1) - 1)
		hurt(s)
		break
	}

	// Checkpoints: touch a post (anywhere along it) to respawn there; it heals.
	for i in 0 ..< s.room.checkpoint_n {
		foot := s.room.checkpoints[i]
		dx := abs(b.pos.x - foot.x)
		dy := foot.y - b.pos.y // the post stands CHECKPOINT_POST_H tall
		if dx > ht.checkpoint_reach || dy < -0.2 || dy > CHECKPOINT_POST_H + rad do continue
		if l.checkpoint != i + 1 {
			l.checkpoint = i + 1
			haptic(s, 0.5, 0.6)
			note_input(s, "checkpoint")
		}
		if l.wounds > 0 && !(ht.checkpoint_heals_once && l.healed_at[i]) {
			l.wounds = 0
			l.healed_at[i] = true
			note_input(s, "healed")
		}
	}
}

CHECKPOINT_POST_H :: 1.6

// Drawing --------------------------------------------------------------------

draw_spikes :: proc(r: ^sdl.Renderer, s: ^State) {
	for i in 0 ..< s.room.spike_n {
		sp := s.room.spikes[i]
		c := sp.area
		// Teeth along the base (the side they sit on), tips the other way.
		along := sp.point.y != 0 ? Vec2{1, 0} : Vec2{0, 1}
		length := sp.point.y != 0 ? c.w : c.h
		depth := sp.point.y != 0 ? c.h : c.w
		mid := Vec2{c.x + c.w * 0.5, c.y + c.h * 0.5}
		base := mid - sp.point * depth * 0.5 - along * length * 0.5
		// Two teeth per 1 u tile: thin at the base, steel, razor tips.
		n := max(int(math.round(length / SPIKE_TOOTH)), 1)
		w := length / f32(n)
		ppu := px_per_u(s)
		for k in 0 ..< n {
			p0 := base + along * (f32(k) * w + w * 0.14)
			p1 := base + along * (f32(k) * w + w * 0.86)
			tip_w := base + along * (f32(k) * w + w * 0.5) + sp.point * depth
			a, b, tip := world_to_px(s, p0), world_to_px(s, p1), world_to_px(s, tip_w)
			tri(r, a, tip, b, {0.32, 0.36, 0.42, 1}, {0.88, 0.92, 0.97, 1})
			// The lit edge and a cold-white glint at the point.
			thick_line(r, a, tip, max(ppu * 0.025, 1), {0.92, 0.96, 1, 0.85})
			soft_ellipse(r, tip, {ppu * 0.06, 0}, {0, ppu * 0.06}, {1, 1, 1, 0.9}, {1, 1, 1, 0})
		}
	}
}

SPIKE_TOOTH :: 0.5 // u: two teeth per 1 u tile

tri :: proc(r: ^sdl.Renderer, a, tip, b: Vec2, base, top: [4]f32) {
	fb := sdl.FColor{base.r, base.g, base.b, base.a}
	ft := sdl.FColor{top.r, top.g, top.b, top.a}
	verts := [3]sdl.Vertex{{position = {a.x, a.y}, color = fb}, {position = {tip.x, tip.y}, color = ft}, {position = {b.x, b.y}, color = fb}}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
}

draw_checkpoints :: proc(r: ^sdl.Renderer, s: ^State) {
	ppu := px_per_u(s)
	for i in 0 ..< s.room.checkpoint_n {
		foot := s.room.checkpoints[i]
		on := s.life.checkpoint == i + 1
		col := on ? [4]f32{0.6, 1, 0.95, 0.95} : [4]f32{0.6, 0.65, 0.75, 0.5}
		a := world_to_px(s, foot)
		top := world_to_px(s, foot - {0, CHECKPOINT_POST_H})
		thick_line(r, a, top, 0.12 * ppu, col)
		glow := on ? 0.35 + 0.08 * math.sin(f32(s.frame_time) * 4) : 0.2
		orb := col
		if s.tuning.health.checkpoint_heals_once && s.life.healed_at[i] {
			// Its heal is spent: the orb dims (the post still saves).
			orb.a *= 0.35
			glow *= 0.6
		}
		soft_ellipse(r, top, {glow * ppu, 0}, {0, glow * ppu}, orb, {orb.r, orb.g, orb.b, 0})
	}
}

// Squishy's drawn size and how visible he is (mercy flicker).
ball_look :: proc(s: ^State) -> (center: Vec2, radius, alpha: f32) {
	rad := s.tuning.ball.radius * (1 - s.tuning.water.whirl_depth_cue * whirl_back(s)) // the back of a whirlpool's swing
	k := 1 - s.life.shrink
	alpha = 1
	if s.life.mercy_t > 0 && math.mod(f32(s.frame_time), 0.14) < 0.07 do alpha = 0.35
	// Smaller, but still sitting on what he sits on.
	return s.ball.pos + {0, rad * (1 - k)}, rad * k, alpha
}

draw_splat :: proc(r: ^sdl.Renderer, s: ^State) {
	if !s.life.dying do return
	ppu := px_per_u(s)
	lt := &s.tuning.look
	a := 1 - clamp(s.life.dead_t / max(s.tuning.health.splat_time, 0.01), 0, 1) * 0.5
	for d in s.life.drops {
		p := world_to_px(s, d.pos)
		soft_ellipse(r, p, {d.r * ppu, 0}, {0, d.r * ppu}, {lt.color_core.r, lt.color_core.g, lt.color_core.b, 0.8 * a}, {lt.color_rim.r, lt.color_rim.g, lt.color_rim.b, 0.6 * a})
	}
}

// The fade to and from the checkpoint, over everything but the overlay.
draw_fade :: proc(r: ^sdl.Renderer, s: ^State) {
	ht := &s.tuning.health
	k: f32
	if s.life.dying do k = clamp((s.life.dead_t - ht.splat_time) / max(ht.fade_time, 0.01), 0, 1)
	else if s.life.fade_in > 0 do k = s.life.fade_in / max(ht.fade_time, 0.01)
	if k > 0 do fill_rect(r, {0, 0}, s.screen, {0.02, 0.03, 0.06, k})
}

// Health pips, top left beside the notch: full goo per hit left.
draw_health :: proc(r: ^sdl.Renderer, s: ^State) {
	ht := &s.tuning.health
	pt := s.px_per_pt
	lt := &s.tuning.look
	left := s.life.dying ? 0 : max(ht.hits - s.life.wounds, 0)
	for i in 0 ..< max(ht.hits, 1) {
		c := Vec2{(24 + s.safe[0] + f32(i) * 26) * pt, 20 * pt} // sideways, in from the island's side
		if i < left {
			soft_ellipse(r, c, {9 * pt, 0}, {0, 9 * pt}, lt.color_rim, lt.color_core)
		} else {
			ring(r, c, 9 * pt, {1, 1, 1, 0.35})
		}
	}
}
