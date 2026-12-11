/*
Juice pass 2, part 1: impact (Mark's list, 2026-12-11).

Every hit goes through impact(): hit_enemy (whatever Squishy hit it with),
hurt (whatever hit Squishy), a thump landing, an enemy knocked into spikes.
From there, each effect has its own number under `juice` in tuning.json5
(0 turns it off), and juice.on (the JUI debug button) flips the whole pass,
for an A/B on the phone.

- Hit-stop: the world freezes for juice.stop s (stop_kill on a defeat,
  stop_hurt when Squishy is hurt). Touches keep coming in; a swipe during
  the freeze acts as usual.
- Slow-mo: then juice.slow s with the world at juice.slow_scale, much
  shorter than a Hang Tap's.
- Shake: the camera shakes by juice.shake_* u, dying away over shake_time
  (drawing only; the shake snaps to the pixel grid like the camera does).
- Flash: a screen-wide white flash on every hit Squishy is part of (not an
  enemy knocked into spikes).
- Squash: when Squishy is knocked back by a hit (not a wall bump), the whole
  picture stretches along the knockback, around him, for a moment (only with
  the pixel look on: it's done where the low-res picture meets the screen).
- Ring: a quick shockwave ring where a hit knocks something back.
- Pierce: a Hang Tap air dash plowing through an enemy rumbles (Buzz.Pierce).

Timers run on real time; only stop and slow touch the world's clock.
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

Impact_Kind :: enum u8 {
	Hit,    // Squishy hurt an enemy
	Kill,   // ...and defeated it
	Hurt,   // something hurt Squishy
	Thump,  // a thump landed
	Hazard, // an enemy knocked into spikes (Squishy's not in it: no flash, no stop)
}

IMPACT_RINGS :: 8

Impact :: struct {
	stop:       f32, // s of freeze left
	slow:       f32, // s of slow-mo left...
	slow_k:     f32, // ...at this speed (0 = juice.slow_scale)
	shake:      f32, // u now
	shake_full: f32, // ...at its start (it dies away linearly from there)
	flash:      f32, // s left
	squash_t:   f32, // s left
	squash_dir: Vec2,
	rings:      [IMPACT_RINGS]Impact_Ring,
	ring_next:  int,
}

Impact_Ring :: struct {
	at:  Vec2,
	t:   f32, // s since (< 0 = none)
	big: f32, // 1 = a plain hit
}

// A hit happened at `at`; dir is which way it knocks (for the ring).
impact :: proc(s: ^State, kind: Impact_Kind, at: Vec2, dir: Vec2 = {}) {
	jt := &s.tuning.juice
	if !jt.on do return
	im := &s.impact
	stop, shake: f32
	big: f32 = 1
	switch kind {
	case .Hit:    stop, shake = jt.stop, jt.shake_hit
	case .Kill:   stop, shake, big = jt.stop_kill, jt.shake_kill, 1.4
	case .Hurt:   stop, shake, big = jt.stop_hurt, jt.shake_hurt, 1.2
	case .Thump:  stop, shake, big = 0, jt.shake_thump, 0
	case .Hazard: stop, shake, big = 0, jt.shake_hazard, 1
	}
	if stop > 0 && !s.life.dying {
		im.stop = max(im.stop, stop)
		if im.slow < jt.slow do im.slow, im.slow_k = jt.slow, 0
	}
	if shake > im.shake {
		im.shake, im.shake_full = shake, shake
	}
	if kind != .Hazard && kind != .Thump && jt.flash > 0 do im.flash = jt.flash_time
	if big > 0 && jt.ring > 0 {
		im.rings[im.ring_next] = {at = at, t = 0, big = big}
		im.ring_next = (im.ring_next + 1) % IMPACT_RINGS
	}
}

// Through a Lollipop: a slow-mo moment (juice.goal_slow s at goal_slow_scale).
goal_slow_mo :: proc(s: ^State) {
	jt := &s.tuning.juice
	if !jt.on || jt.goal_slow <= 0 do return
	s.impact.slow, s.impact.slow_k = jt.goal_slow, max(jt.goal_slow_scale, 0.01)
}

// Squishy was knocked back by a hit, along dir: the whole picture stretches
// that way for a moment.
impact_knockback :: proc(s: ^State, dir: Vec2) {
	jt := &s.tuning.juice
	if !jt.on || jt.squash <= 0 do return
	d := linalg.normalize0(dir)
	if d == {} do return
	s.impact.squash_t = jt.squash_time
	s.impact.squash_dir = d
}

// Real-time dt, every tick (also while frozen). Returns true while the
// world is frozen (the tick stops there).
impact_tick :: proc(s: ^State, dt: f32) -> bool {
	jt := &s.tuning.juice
	im := &s.impact
	if !jt.on {
		im^ = {}
		return false
	}
	if im.shake > 0 {
		im.shake = max(im.shake - im.shake_full * dt / max(jt.shake_time, 0.01), 0)
	}
	im.flash = max(im.flash - dt, 0)
	im.squash_t = max(im.squash_t - dt, 0)
	for &g in im.rings do if g.big > 0 {
		g.t += dt
		if g.t > jt.ring_time do g = {}
	}
	if im.stop > 0 {
		im.stop = max(im.stop - dt, 0)
		return true
	}
	im.slow = max(im.slow - dt, 0)
	if im.slow == 0 do im.slow_k = 0
	return false
}

// How fast the world runs for the hits (1 = normal, 0 = frozen).
impact_scale :: proc(s: ^State) -> f32 {
	im := &s.impact
	if im.stop > 0 do return 0
	if im.slow > 0 do return clamp(im.slow_k > 0 ? im.slow_k : s.tuning.juice.slow_scale, 0.01, 1)
	return 1
}

// The camera's shake offset now (u).
impact_shake :: proc(s: ^State) -> Vec2 {
	im := &s.impact
	if im.shake <= 0 do return {}
	t := f32(s.frame_time) * s.tuning.juice.shake_hz * math.TAU
	// Two incommensurate wobbles per axis: it doesn't read as a circle.
	x := math.sin(t) * 0.6 + math.sin(t * 2.31 + 1.7) * 0.4
	y := math.sin(t * 1.13 + 0.6) * 0.6 + math.sin(t * 1.87 + 4.1) * 0.4
	k := im.shake / max(im.shake_full, 1e-4)
	return Vec2{x, y} * im.shake * k // (eases out: amplitude times what's left)
}

// The screen's stretch now: scale along x and y, both >= 1 (the picture
// never shrinks, so no edge shows).
impact_squash :: proc(s: ^State) -> Vec2 {
	im := &s.impact
	jt := &s.tuning.juice
	if im.squash_t <= 0 || jt.squash_time <= 0 do return {1, 1}
	k := 1 - im.squash_t / jt.squash_time // 0 → 1
	a := jt.squash * math.sin(k * math.PI) * (1 - k * 0.5)
	d := im.squash_dir
	along := d.x * d.x - d.y * d.y // +1 sideways, -1 up/down
	return {1 + a * (0.5 + 0.5 * along), 1 + a * (0.5 - 0.5 * along)}
}

// Drawing ---------------------------------------------------------------------

draw_impact_rings :: proc(r: ^sdl.Renderer, s: ^State) {
	jt := &s.tuning.juice
	if !jt.on || jt.ring <= 0 do return
	for g in s.impact.rings {
		if g.big <= 0 do continue
		k := clamp(g.t / max(jt.ring_time, 0.01), 0, 1)
		rad := ease_out(k) * jt.ring * g.big * px_per_u(s)
		a := (1 - k) * (1 - k)
		glow_ring(r, world_to_px(s, g.at), rad, max(rad * 0.18, thin_line(s)), {1, 1, 1, 0.9 * a})
	}
}

draw_impact_flash :: proc(r: ^sdl.Renderer, s: ^State) {
	jt := &s.tuning.juice
	if !jt.on || s.impact.flash <= 0 || jt.flash <= 0 do return
	k := s.impact.flash / max(jt.flash_time, 0.01)
	fill_rect(r, {0, 0}, s.screen, {1, 1, 1, jt.flash * k})
}
