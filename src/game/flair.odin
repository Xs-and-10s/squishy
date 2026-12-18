/*
Juice pass 2, part 3: kicks and speed (Mark's list, 2026-12-11).

- Exaggerated kicks: a kick that strikes something (an enemy, a wall, the
  ceiling, a block, a switch) sends the goo foot past the target's edge and
  into it, by juice.kick_into radii. This is drawing only; the kick itself
  isn't changed.
- Kick star: a little of the Hang Tap's bright star flashes where such a
  kick lands (juice.kick_star u, for juice.kick_star_time s).
- Speed trails: past juice.trail_speed u/s, fading after-images of Squishy
  are left behind him (juice.trail images, juice.trail_gap s apart).
- Chain tones: in one airtime, each air attack that hits an enemy (a
  stomp, an air kick, a thump, a dash, a double jump's ram) plays a tone a
  step higher than the last, rising up the major scale (SMW-like). Landing
  ends the chain. The water's Shock doesn't count.
- Skid turns (Mark, 2026-12-18): turning round faster than ball.skid_speed
  already dug in (a squash, a bump, a sound). Now a quick puff of dust
  (juice.skid_dust puffs) sprays out at his foot, ahead of him, the way he
  was going: he's not going there any more. A few grains of grit fly
  low and fast. A fast skid (past juice.skid_slow_speed) also gets a split
  second of slow motion as he digs in (juice.skid_slow s at skid_slow_scale).
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

TRAIL_N :: 8

Flair :: struct {
	star_at:   Vec2, // the last kick star (world)...
	star_left: f32,  // ...s it has left (0 = none)
	trail:     [TRAIL_N]Vec2, // after-images, newest first...
	trail_r:   [TRAIL_N]f32,  // ...their age (s; > trail life = gone)
	trail_acc: f32,
	chain:     int, // air attacks that hit, this airtime
}

// The foot's reach for a kick at point (radii), or 0 for the usual. Only
// kicks that strike something reach into it.
kick_reach_into :: proc(s: ^State, kind: Kick_Kind, point, dir: Vec2) -> f32 {
	jt := &s.tuning.juice
	if !jt.on || jt.kick_into <= 0 do return 0
	#partial switch kind {
	case .Enemy, .Oppo_Wall_Jump, .Wall_Bounce, .Ceiling, .Break, .Switch, .Same_Wall_Jump:
	case:
		return 0
	}
	// From his center to its near edge (an enemy's and a block's point is
	// their center; a wall's, the surface), then on into it.
	r := ball_radius(s)
	d := linalg.length(point - s.ball.pos)
	#partial switch kind {
	case .Enemy:         d -= s.tuning.enemy.radius
	case .Break, .Switch: d -= 0.5
	}
	return clamp(d / max(r, 0.01) + jt.kick_into, 0, 4)
}

// A kick landed: the star there.
kick_flair :: proc(s: ^State, kind: Kick_Kind, point: Vec2) {
	jt := &s.tuning.juice
	if !jt.on || jt.kick_star <= 0 do return
	#partial switch kind {
	case .Enemy, .Oppo_Wall_Jump, .Wall_Bounce, .Ceiling, .Break, .Switch, .Same_Wall_Jump:
	case:
		return
	}
	// Where the foot meets it: between Squishy and the point, at his skin.
	r := ball_radius(s)
	d := linalg.normalize0(point - s.ball.pos)
	at := s.ball.pos + d * min(linalg.length(point - s.ball.pos), r * 1.3)
	s.flair.star_at, s.flair.star_left = at, jt.kick_star_time
}

// An enemy was hit (enemy.odin): in the air, the chain's next tone.
chain_hit :: proc(s: ^State) {
	b := &s.ball
	if b.grounded || b.in_water || !s.tuning.juice.on || !s.tuning.juice.chain do return
	s.flair.chain += 1
	buzz(s, .Chain, chain_scale(s.flair.chain))
}

// The chain's link n (1 = the first) as a Buzz scale: n / 16.
chain_scale :: proc(n: int) -> f32 {
	return f32(n) / 16
}

// ...and back: the link from a Buzz scale.
chain_link :: proc(scale: f32) -> int {
	return max(int(scale * 16 + 0.5), 1)
}

// The chain's tone for link n: up the major scale from C5, an octave per 7.
chain_hz :: proc(n: int) -> f32 {
	MAJOR :: [7]f32{0, 2, 4, 5, 7, 9, 11}
	steps := MAJOR
	i := max(n - 1, 0)
	semi := steps[i % 7] + 12 * f32(i / 7)
	return 523.25 * math.pow(2, semi / 12)
}

// Real dt (drawing state; the trail is real-time so it shows in slow-mo).
flair_tick :: proc(s: ^State, dt: f32) {
	fl := &s.flair
	jt := &s.tuning.juice
	if !jt.on {
		fl^ = {}
		return
	}
	if s.ball.grounded do fl.chain = 0
	fl.star_left = max(fl.star_left - dt, 0)
	for &a in fl.trail_r do a += dt
	fl.trail_acc += dt
	fast := jt.trail > 0 && jt.trail_speed > 0 && speed(s.ball.vel) >= jt.trail_speed && !s.life.dying
	if fast && fl.trail_acc >= jt.trail_gap {
		fl.trail_acc = 0
		for i := TRAIL_N - 1; i > 0; i -= 1 {
			fl.trail[i], fl.trail_r[i] = fl.trail[i - 1], fl.trail_r[i - 1]
		}
		fl.trail[0], fl.trail_r[0] = s.ball.pos, 0
	}
}

// Drawing ---------------------------------------------------------------------

draw_trail :: proc(r: ^sdl.Renderer, s: ^State) {
	jt := &s.tuning.juice
	if !jt.on || jt.trail <= 0 || s.life.dying do return
	fl := &s.flair
	n := min(int(jt.trail), TRAIL_N)
	life := jt.trail_gap * f32(n)
	_, rad, _ := ball_look(s)
	k := px_per_u(s)
	rim := s.tuning.look.color_rim
	for i := n - 1; i >= 0; i -= 1 {
		age := fl.trail_r[i]
		if fl.trail[i] == {} || age >= life do continue
		f := 1 - age / life
		col := [4]f32{rim.r, rim.g, rim.b, 0.35 * f * f}
		disc_fill(r, world_to_px(s, fl.trail[i]), rad * k * (0.55 + 0.4 * f), col)
	}
}

draw_kick_star :: proc(r: ^sdl.Renderer, s: ^State) {
	jt := &s.tuning.juice
	fl := &s.flair
	if !jt.on || fl.star_left <= 0 || jt.kick_star_time <= 0 || s.life.dying do return
	k := 1 - fl.star_left / jt.kick_star_time
	strength := (1 - k) * (1 - k) * 0.9
	if strength < 0.02 do return
	starburst(r, s, world_to_px(s, fl.star_at), jt.kick_star * px_per_u(s), strength)
}

// A skid turn digs in (physics.odin roll), at speed u/s: dust and grit
// spray out at his foot, the way he was going, low along the ground; the
// faster he was, the bigger. And, past juice.skid_slow_speed, a beat of
// slow motion.
skid_dust :: proc(s: ^State, speed: f32) {
	jt := &s.tuning.juice
	if !jt.on do return
	b := &s.ball
	if _, wet := water_at(s, b.pos); wet do return
	n := b.ground_n == {} ? Vec2{0, -1} : linalg.normalize0(b.ground_n)
	along := Vec2{-n.y, n.x}
	if along.x * b.vel.x < 0 do along = -along // (the way he was going)
	rad := ball_radius(s)
	foot := b.pos - n * rad * 0.9
	big := 0.6 + 0.4 * clamp((speed - s.tuning.ball.skid_speed) / 8, 0, 1)
	seed := int(s.tick) * 31
	if jt.skid_dust > 0 {
		dust := b.on_ice ? [4]f32{0.88, 0.96, 1, 0.8} : [4]f32{0.93, 0.88, 0.78, 0.75}
		cnt := max(int(jt.skid_dust * big + 0.5), 1)
		for i in 0 ..< cnt {
			r1 := spark_rand(seed + i * 7)
			r2 := spark_rand(seed + i * 13 + 5)
			f := f32(i) / f32(max(cnt - 1, 1)) // 0: low and far .. 1: up and close
			// Out ahead of him faster than he's sliding (he's stopping;
			// the dust isn't), low ones far, high ones close.
			vel := along * (speed * 0.5 + (2 + 7 * (1 - f)) * big + r1) + n * (0.5 + 2.5 * f + r2)
			add_bit(s, {kind = .Dust, pos = foot + along * rad * (0.4 + 0.3 * r2) + n * 0.1, vel = vel, life = jt.skid_dust_time * (0.75 + 0.5 * r1), size = 0.2 * big * (0.8 + 0.4 * r2), col = dust})
		}
		// Grit: a few grains skipping off low and fast (ice: glints).
		grit := b.on_ice ? [4]f32{1, 1, 1, 1} : [4]f32{0.62, 0.5, 0.36, 1}
		for i in 0 ..< 3 {
			r1 := spark_rand(seed + i * 17 + 3)
			add_bit(s, {kind = .Spark, pos = foot + along * rad * 0.5 + n * 0.05, vel = along * (speed * 0.5 + (6 + 5 * r1) * big) + n * (1 + 2.5 * spark_rand(seed + i * 23)), life = 0.15 + 0.08 * r1, size = 0.06, col = grit})
		}
	}
	if jt.skid_slow > 0 && speed >= jt.skid_slow_speed && s.impact.slow <= 0 && s.impact.stop <= 0 {
		s.impact.slow, s.impact.slow_k = jt.skid_slow, clamp(jt.skid_slow_scale, 0.01, 1)
	}
}
