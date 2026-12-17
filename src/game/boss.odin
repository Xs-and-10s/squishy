/*
Saggy, the vertical slice's boss (Mark's design, the boss fight plan).

A big, fat, saggy blob like Squishy, 4x wider, darker blue, with beady eyes.
He lives in the storm arena, the last room before the Lollipops: through
its boss gate (which locks behind you) he drops from the sky.

He hops, lands and rests, again and again. Before each hop he squashes
down and his eyes slide to the side he's about to go: the tell.

Only a thump (Hang Tap, then S; or a SW/SE air dash down onto him) on
his middle hurts him (a thump that
starts over him is drawn onto his middle: boss.thump_magnet). A thump off his
middle, or a plain landing on top, bounces you off unhurt (and gives your
air moves back, so you can try the thump from there); kicks and dashes
only wobble him. Touching his side hurts you.

Sizes (boss.* in tuning.json5, indexed Big, Medium, Small):
  Big:    3 thumps, then he splits into 2 Medium
  Medium: 2 thumps each, then each splits into 2 Small
  Small:  1 hit of anything, like a Smoothie (a kick, a stomp, a dash...)
Each size hops quicker than the last. Smalls are scared: they hop away
from you (boss.small_flee). A thump landing on the floor pops any Small
close by, as it would an enemy. Each split heals a wound (split_heal).
When the last piece is gone the Lollipops spring up (level.odin:
goal_open): the run's end opens.

A splat during the fight sends him back past the gate as Big (Mark: the
full reset; keep_stage brings him back at the stage you'd reached).

Boss PR 3, the music and juice: Blue Signal plays from his drop (the Storm
song cut short), a step faster at each split (boss.tempo; music.odin), and
ends on a ringing A major chord when he's beaten. His landings shake the
screen by size and kick up dust; the first, from the sky, with thunder. A
good thump spins his eyes; a split tears a goo strand that snaps, in a
moment of slow-mo; twins merging back slurp. The last Small's pop sprays
goo that runs out into a GOO SLICK over the runway: rolling on it lifts
your top speed to boss.slick_speed, and it lasts boss.slick_hold s after
you leave it (the triple's ~13.5 u/s from the short runway). The ring
stems spring up one by one, each with a rising boing.
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

MAX_BOSS :: 8 // pieces at once (1 Big, 2 Medium, 4 Small: never more than 4)
MAX_RIPPLES :: 8

// A landing's shockwave: a bump running along the floor, one each way.
Ripple :: struct {
	alive:  bool,
	x, y:   f32, // world: its foot (y: the floor's top)
	dir:    f32, // -1 / +1
	gone:   f32, // u travelled
	reach:  f32, // u it runs before it's spent
}

Boss_Size :: enum u8 {Big, Medium, Small}

Boss_Phase :: enum u8 {
	Rest,   // sitting, between hops
	Windup, // squashing down, eyes sliding to the next hop's side: the tell
	Air,    // hopping (or dropping in, or flung out by a split)
}

Boss_Piece :: struct {
	alive:      bool,
	size:       Boss_Size,
	pos, vel:   Vec2,
	hp:         int,
	phase:      Boss_Phase,
	t:          f32, // s left of Rest or Windup
	face:       f32, // -1 / +1: the next hop's way
	eye:        f32, // -1 .. +1: where the eyes are (they slide to face in the windup)
	hops:       int,
	age:        f32, // s since it was made (a split)
	flash:      f32, // s of hit flash
	contact_cd: f32, // s before touching it counts again
	squash:     f32, // 0..1: flattened (a thump, a landing) or crouched (the windup); drawing
	wobble:     f32, // s of jiggle left (a landing, a kick, a bounce); drawing
	ground:     bool,
	spin:       f32, // s of dizzy eyes left (a good thump)
	strand:     f32, // s left of the goo strand to its twin (a split)...
	twin:       i8,  // ...that twin's index + 1 (0: none)
}

Boss :: struct {
	on:         bool, // this level has an arena
	x0, x1:     f32,  // world x: the arena's floor, wall to the takeoff mark
	floor:      f32,  // world y of the floor's top
	trigger:    f32,  // world x: past it (through the gate) he drops in
	door:       f32,  // world x: the arena chunk's start (its post); from just before it, the music hushes
	seen:       bool, // he's dropped into view (the music starts; it plays on through splats till he's beaten)
	started:    bool,
	cleared:    bool,
	cleared_at: f64, // frame_time (when he was beaten)
	since:      f32, // s of world time since (the Lollipops spring up)
	time:       f32, // s of the fight so far
	diving:     bool, // a SW/SE air dash down is under way: it counts as a thump till you land (or hit)
	stage:      Boss_Size, // the smallest size reached (boss.keep_stage: a splat brings him back at it)
	pieces:     [MAX_BOSS]Boss_Piece,
	ripples:    [MAX_RIPPLES]Ripple,
	last_pop:   Vec2, // where the last Small popped (the slick runs out from there)
	// The goo slick (after the win): world x it covers so far (it spreads).
	slick:      bool,
	slick_l, slick_r: f32,
	slick_t:    f32, // s of slick speed left (boss.slick_hold after you roll off it)
	stems:      int, // ring stems sprung so far (a boing each)
}

Boss_Tuning :: struct {
	radius:     [Boss_Size]f32, // u
	hp:         [Boss_Size]int, // thumps (Small: hits) to split it (Small: to pop it)
	hop_dist:   [Boss_Size]f32, // u along the floor a hop covers
	hop_high:   [Boss_Size]f32, // u high a hop goes
	rest:       [Boss_Size]f32, // s sat between hops
	windup:     [Boss_Size]f32, // s of the tell before a hop
	long_rest:  f32, // s: Big rests this long after every 2nd hop
	middle:     f32, // a thump this close to his middle (x, as a share of his radius) hurts him
	drop_high:  f32, // u over the floor he drops in from
	split_out:  f32, // u/s the two pieces of a split fly apart...
	split_up:   f32, // ...and up
	split_mercy: f32, // s of mercy for Squishy after a split (no piece can land on you)
	kick_push:  f32, // u/s a kick (or a shoulder bounce) on Big or Medium pushes you back
	contact_cd: f32, // s between counted touches of one piece
	ripple:     [Boss_Size]f32, // u a landing's shockwave runs along the floor, each way (0: none)
	ripple_high: f32, // u: its height (on the floor, lower than this: it hurts)
	ripple_speed: f32, // u/s
	merge_time: f32, // s: two pieces of one size left alone this long hop together and merge (0 = never)
	small_flee: bool, // Smalls hop away from you (scared), not at you
	split_heal: int,  // wounds a split heals (a reward for the right move)
	thump_magnet: f32, // u: a thump starting over a piece (its radius + this, either side) is drawn onto its middle (0 = off)
	keep_stage: bool, // a splat brings him back at the stage you'd reached (Big, the 2 Medium, the 4 Small), not Big
	tempo:      [Boss_Size]f32, // the music's speed while the biggest left is this size
	land_shake: [Boss_Size]f32, // u of screen shake for a landing (his drop in: twice Big's)
	split_slow: f32, // s of slow-mo at a split
	slick_speed: f32, // u/s: top speed on the goo slick (0: no slick); the triple's speed, so holding on is enough
	slick_accel: f32, // u/s² it builds past roll speed (to slick_speed)
	slick_hold: f32, // s it lasts after you roll off it
	slick_spread: f32, // u/s the goo runs out along the floor
}

DEFAULT_BOSS :: Boss_Tuning {
	radius = {.Big = 2, .Medium = 1.3, .Small = 0.8},
	hp = {.Big = 3, .Medium = 2, .Small = 1},
	hop_dist = {.Big = 5, .Medium = 4, .Small = 2.5},
	hop_high = {.Big = 2, .Medium = 2.5, .Small = 2},
	rest = {.Big = 1.2, .Medium = 0.8, .Small = 0.8},
	windup = {.Big = 0.4, .Medium = 0.3, .Small = 0.3},
	long_rest = 2, middle = 0.4, drop_high = 24,
	split_out = 6, split_up = 9, split_mercy = 1.2, kick_push = 6, contact_cd = 0.25,
	ripple = {.Big = 6, .Medium = 3, .Small = 0}, ripple_high = 0.4, ripple_speed = 10, merge_time = 8,
	small_flee = true, split_heal = 1, keep_stage = false, thump_magnet = 1.5,
	tempo = {.Big = 1, .Medium = 1.06, .Small = 1.12}, land_shake = {.Big = 0.3, .Medium = 0.15, .Small = 0.05},
	split_slow = 0.3, slick_speed = 13.5, slick_accel = 12, slick_hold = 2, slick_spread = 24,
}

boss_radius :: proc(s: ^State, p: Boss_Piece) -> f32 {return s.tuning.boss.radius[p.size]}

// Through the gate: he drops in.
boss_start :: proc(s: ^State) {
	bs := &s.boss
	bt := &s.tuning.boss
	bs.started, bs.time = true, 0
	s.run.boss_tries += 1
	bs.pieces = {}
	size := bt.keep_stage ? bs.stage : .Big
	n := 1 << uint(size) // (1 Big, 2 Medium, 4 Small)
	r := bt.radius[size]
	for i in 0 ..< n {
		// Spread over the arena's far side (one: its middle).
		x := (bs.x0 + bs.x1) * 0.5
		if n > 1 do x = bs.x0 + (bs.x1 - bs.x0) * (0.35 + 0.6 * f32(i) / f32(n - 1))
		face: f32 = s.ball.pos.x < x ? -1 : 1
		bs.pieces[i] = {alive = true, size = size, hp = bt.hp[size], pos = {x, bs.floor - r - bt.drop_high - f32(i) * 1.5}, phase = .Air, face = face, eye = face}
	}
	note_input(s, "boss: Saggy drops in (%v x%v)", size, n)
}

// A splat in the fight (or a restart): back to Big, waiting past the gate.
boss_reset :: proc(s: ^State) {
	bs := &s.boss
	if bs.cleared do return
	bs.started, bs.pieces, bs.time, bs.ripples = false, {}, 0, {}
	if !s.tuning.boss.keep_stage do bs.stage = .Big
}

boss_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	if !bs.on do return
	if bs.cleared {
		cleared_tick(s, dt)
		return
	}
	if s.life.dying {
		if bs.started {
			boss_reset(s)
			note_input(s, "boss: reset")
		}
		return
	}
	if !bs.started {
		if s.ball.pos.x > bs.trigger do boss_start(s)
		return
	}
	bs.time += dt
	if down_dash(s) do bs.diving = true
	if s.ball.grounded || s.ball.form != .Ball || s.ball.dash_t > 0 && s.ball.dash_dir.y <= 0.5 do bs.diving = false
	thump_magnet(s, dt)
	ripples_tick(s, dt)
	merge_tick(s)
	alive := 0
	top := s.camera.y - camera_view(s).y * 0.5 // (the view's top edge: y is down)
	for &p in bs.pieces {
		if !p.alive do continue
		piece_tick(s, &p, dt)
		if p.alive do alive += 1
		if p.alive && p.pos.y + boss_radius(s, p) > top do bs.seen = true // (dropping into view: the music)
	}
	if alive == 0 {
		bs.cleared, bs.cleared_at = true, s.frame_time
		s.run.boss_time = bs.time
		buzz(s, .Fanfare, 1)
		if s.tuning.boss.slick_speed > 0 do bs.slick, bs.slick_l, bs.slick_r = true, bs.last_pop.x, bs.last_pop.x
		note_input(s, "boss: beaten in %.1f s", bs.time)
	}
}

// A downward air dash (SW, SE; Mark: they thump him too).
down_dash :: proc(s: ^State) -> bool {
	b := &s.ball
	return b.dash_t > 0 && !b.grounded && b.dash_dir.y > 0.5 && s.tuning.kick.dash_hits
}

// The thump's aim assist: falling in a thump over a piece (Big or
// Medium), you're drawn onto its middle, so a thump that's close counts.
@(private = "file")
thump_magnet :: proc(s: ^State, dt: f32) {
	b := &s.ball
	bt := &s.tuning.boss
	if !(b.thump || s.boss.diving) || bt.thump_magnet <= 0 do return
	best: ^Boss_Piece
	for &p in s.boss.pieces {
		if !p.alive || p.size == .Small || p.pos.y < b.pos.y do continue
		dx := abs(p.pos.x - b.pos.x)
		if dx > bt.radius[p.size] + bt.thump_magnet do continue
		if best == nil || dx < abs(best.pos.x - b.pos.x) do best = &p
	}
	if best == nil do return
	b.pos.x += (best.pos.x - b.pos.x) * min(12 * dt, 1)
	b.vel.x = 0
}

@(private = "file")
piece_tick :: proc(s: ^State, p: ^Boss_Piece, dt: f32) {
	bs := &s.boss
	bt := &s.tuning.boss
	g := s.tuning.ball.gravity
	r := bt.radius[p.size]
	p.age += dt
	p.flash = max(p.flash - dt, 0)
	p.contact_cd = max(p.contact_cd - dt, 0)
	p.wobble = max(p.wobble - dt, 0)
	p.spin = max(p.spin - dt, 0)
	p.strand = max(p.strand - dt, 0)
	if p.phase != .Windup do p.squash = max(p.squash - dt * 2.5, 0)

	was_ground := p.ground
	p.vel.y += g * dt
	p.pos += p.vel * dt
	contacts: [MAX_CONTACTS]Contact
	n := collide_circle(s, &p.pos, &p.vel, r, contacts[:], 0, 0, drop = true) // (through the planks: they're yours)
	p.ground = false
	for c in contacts[:n] do if c.normal.y < -0.6 do p.ground = true
	// The arena's walls (the gate on the left, the takeoff mark on the right).
	if p.pos.x < bs.x0 + r {
		p.pos.x = bs.x0 + r
		p.vel.x = max(p.vel.x, 0)
	} else if p.pos.x > bs.x1 - r {
		p.pos.x = bs.x1 - r
		p.vel.x = min(p.vel.x, 0)
	}

	switch p.phase {
	case .Air:
		if p.ground && !was_ground && p.vel.y >= 0 {
			p.phase = .Rest
			p.t = bt.rest[p.size]
			if p.size == .Big && p.hops > 0 && p.hops % 2 == 0 do p.t = bt.long_rest
			p.vel.x = 0
			p.squash = max(p.squash, 0.5)
			p.wobble = 0.5
			boss_landing(s, p^)
			if reach := bt.ripple[p.size]; reach > 0 {
				for dir in ([2]f32{-1, 1}) do for &w in bs.ripples do if !w.alive {
					w = {alive = true, x = p.pos.x + dir * r * 0.8, y = p.pos.y + r, dir = dir, reach = reach}
					break
				}
			}
		}
	case .Rest:
		p.vel.x *= 1 - min(10 * dt, 1)
		p.t -= dt
		if p.t <= 0 && p.ground {
			// Toward Squishy, unless the wall's right there.
			p.face = s.ball.pos.x < p.pos.x ? -1 : 1
			if p.size == .Small && bt.small_flee do p.face = -p.face // (scared: away from you)
			if q := merge_twin(s, p); q != nil do p.face = q.pos.x < p.pos.x ? -1 : 1 // (left alone: back together)
			room := p.face < 0 ? p.pos.x - r - bs.x0 : bs.x1 - r - p.pos.x
			if room < 0.5 do p.face = -p.face
			p.phase, p.t = .Windup, bt.windup[p.size]
		}
	case .Windup:
		w := max(bt.windup[p.size], 0.01)
		p.t -= dt
		k := 1 - max(p.t, 0) / w
		p.squash = 0.6 * k
		p.eye += (p.face - p.eye) * min(14 * dt, 1)
		if p.t <= 0 {
			vy := math.sqrt(2 * g * max(bt.hop_high[p.size], 0.1))
			air := 2 * vy / g
			p.vel = {p.face * bt.hop_dist[p.size] / air, -vy}
			p.phase = .Air
			p.ground = false
			p.hops += 1
			p.eye = p.face
		}
	}
	piece_touch(s, p)
}

// The ball touching a piece's body.
@(private = "file")
piece_touch :: proc(s: ^State, p: ^Boss_Piece) {
	b := &s.ball
	bt := &s.tuning.boss
	kt := &s.tuning.kick
	r := bt.radius[p.size]
	v := b.pos - p.pos
	d := linalg.length(v)
	if d >= ball_radius(s) + r || d < 1e-5 || p.contact_cd > 0 do return
	n := v / d
	p.contact_cd = bt.contact_cd
	above := n.y < -0.5
	if b.thump || (s.boss.diving && p.size != .Small) {
		b.thump, b.dash_t, s.boss.diving = false, 0, false
		middle := abs(b.pos.x - p.pos.x) <= r * bt.middle
		if above && (middle || p.size == .Small) {
			boss_hurt(s, p, {0, 1})
			b.vel = {0, -kt.attack_pop}
			start_jump(s)
			if kt.enemy_refresh do refresh_air_moves(s)
			log_event(s, Kick_Kind.Thump, p.pos, {0, 1})
			buzz(s, .Enemy_Hit)
			if p.size != .Small do buzz(s, .Thump_Land) // (heavy: it went in)
		} else {
			shoulder_bounce(s, p, n)
		}
		return
	}
	if p.size == .Small {
		// Like a Smoothie: anything with some force pops it.
		dashing := b.dash_t > 0 && !b.grounded
		stomp := above && b.vel.y > 0 && !b.grounded
		ram := b.form == .Disc || (s.tuning.ball.speed_hit > 0 && speed(b.vel) >= s.tuning.ball.speed_hit)
		if stomp || dashing || ram {
			boss_hurt(s, p, linalg.normalize0(-n))
			if stomp || (dashing && b.dash_dir.y > 0.5) {
				b.vel = {b.vel.x, -kt.stomp_pop}
				start_jump(s)
				if kt.enemy_refresh do refresh_air_moves(s)
			}
			if b.form == .Disc do set_form(s, .Ball)
			log_event(s, Kick_Kind.Enemy, p.pos, linalg.normalize0(-n))
			buzz(s, .Enemy_Hit)
			return
		}
		bump_off(s, n)
		return
	}
	if above && b.vel.y >= 0 {
		// Landing on him without a thump: off his top, unhurt (both).
		shoulder_bounce(s, p, n)
		return
	}
	bump_off(s, n) // his side: that hurts
}

// Off his shoulder (or top): a bounce, no harm done either way; your air
// moves come back, so the thump can be tried from there.
@(private = "file")
shoulder_bounce :: proc(s: ^State, p: ^Boss_Piece, n: Vec2) {
	b := &s.ball
	kt := &s.tuning.kick
	side := math.sign(n.x) // (off whichever side you're on: clear of him)
	if abs(n.x) < 0.05 do side = -p.face // (dead on top: off his back)
	b.vel = {side * s.tuning.boss.kick_push, -kt.stomp_pop}
	b.burst_t, b.dash_t = 0, 0
	start_jump(s)
	if kt.enemy_refresh do refresh_air_moves(s)
	p.wobble = 0.5
	look_impact(&s.look, {0, 1}, 12, s.tuning.look)
	buzz(s, .Enemy_Bounce)
	log_event(s, Kick_Kind.Enemy, p.pos, {0, 1})
}

// A hit that counts: a thump on Big or Medium, anything on a Small.
boss_hurt :: proc(s: ^State, p: ^Boss_Piece, dir: Vec2) {
	bt := &s.tuning.boss
	p.hp -= 1
	p.flash = 0.15
	p.squash = 1 // a pancake, slowly filling back out
	p.wobble = 0.6
	if p.size != .Small do p.spin = 0.9
	if p.hp > 0 {
		impact(s, .Hit, p.pos, dir)
		note_input(s, "boss: %v hit (%v left)", p.size, p.hp)
		return
	}
	if p.size == .Small {
		p.alive = false
		s.stats.defeated += 1
		s.boss.last_pop = p.pos
		impact(s, .Kill, p.pos, dir)
		goo_spray(s, p.pos, bt.radius[p.size], dir, last_small(s) ? 3 : 1)
		note_input(s, "boss: a Small popped")
		return
	}
	// The split: two of the next size, flung apart.
	old := p^
	next := Boss_Size(int(old.size) + 1)
	nr := bt.radius[next]
	p.alive = false
	made: [2]int = {-1, -1}
	for side, k in ([2]f32{-1, 1}) {
		for &q, i in s.boss.pieces do if !q.alive {
			q = {alive = true, size = next, hp = bt.hp[next], phase = .Air, face = side, eye = side, squash = 0.4, wobble = 0.5, contact_cd = 0.3}
			q.pos = {old.pos.x + side * nr * 0.6, old.pos.y + bt.radius[old.size] - nr}
			q.vel = {side * bt.split_out, -bt.split_up}
			made[k] = i
			break
		}
	}
	if made[0] >= 0 && made[1] >= 0 {
		// The goo strand between them stretches, then snaps (drawn).
		s.boss.pieces[made[0]].strand, s.boss.pieces[made[0]].twin = SPLIT_STRAND, i8(made[1] + 1)
	}
	s.life.mercy_t = max(s.life.mercy_t, bt.split_mercy)
	s.life.wounds = max(s.life.wounds - bt.split_heal, 0)
	if next > s.boss.stage do s.boss.stage = next
	impact(s, .Kill, old.pos, dir)
	if s.tuning.juice.on && bt.split_slow > 0 do s.impact.slow, s.impact.slow_k = max(s.impact.slow, bt.split_slow), 0
	goo_spray(s, old.pos, bt.radius[old.size], dir, 1)
	buzz(s, .Boss_Split)
	note_input(s, "boss: split into 2 %v", next)
}

// The shockwaves: they run out along the floor and fade; one reaching you
// on the floor (lower than ripple_high) hurts, so jump them, or wait on a
// plank. (It pushes you into the air: where the thump starts.)
@(private = "file")
ripples_tick :: proc(s: ^State, dt: f32) {
	bt := &s.tuning.boss
	b := &s.ball
	for &w in s.boss.ripples {
		if !w.alive do continue
		step := bt.ripple_speed * dt
		w.x += w.dir * step
		w.gone += step
		if w.gone >= w.reach {
			w.alive = false
			continue
		}
		low := b.pos.y + ball_radius(s) > w.y - bt.ripple_high
		if low && abs(b.pos.x - w.x) < ball_radius(s) * 0.8 && can_hurt(s) {
			bump_off(s, linalg.normalize0(Vec2{w.dir, -1.5}))
			w.alive = false
			note_input(s, "boss: a shockwave got you")
		}
	}
}

// Another piece of p's size that's been about as long as merge_time (and p
// too): its twin to hop back to (nil: none, or merging's off).
merge_twin :: proc(s: ^State, p: ^Boss_Piece) -> ^Boss_Piece {
	mt := s.tuning.boss.merge_time
	if mt <= 0 || p.size == .Big || p.age < mt do return nil
	best: ^Boss_Piece
	for &q in s.boss.pieces {
		if !q.alive || &q == p || q.size != p.size || q.age < mt do continue
		if best == nil || abs(q.pos.x - p.pos.x) < abs(best.pos.x - p.pos.x) do best = &q
	}
	return best
}

// Two twins touching: they merge into one of the next size up, whole.
@(private = "file")
merge_tick :: proc(s: ^State) {
	bt := &s.tuning.boss
	for &p in s.boss.pieces {
		if !p.alive do continue
		q := merge_twin(s, &p)
		if q == nil do continue
		r := bt.radius[p.size]
		if linalg.length(q.pos - p.pos) > r * 2 do continue
		up := Boss_Size(int(p.size) - 1)
		nr := bt.radius[up]
		mid := (p.pos + q.pos) * 0.5
		floor := max(p.pos.y, q.pos.y) + r
		q.alive = false
		p = {alive = true, size = up, hp = bt.hp[up], phase = .Air, face = p.face, eye = p.face, squash = 0.5, wobble = 0.6, contact_cd = 0.3}
		p.pos = {mid.x, floor - nr - 0.2}
		p.vel = {0, -4}
		sfx(s, .Boss_Merge)
		note_input(s, "boss: two merged back into a %v", up)
	}
}

// A thump landed on the floor (thump_land): Smalls this close pop, like
// any enemy near a thump (Big and Medium only take one on the middle).
boss_thump_land :: proc(s: ^State) {
	bs := &s.boss
	if !bs.on || !bs.started || bs.cleared do return
	kt := &s.tuning.kick
	for &p in bs.pieces {
		if !p.alive || p.size != .Small do continue
		gap := linalg.length(p.pos - s.ball.pos) - ball_radius(s) - boss_radius(s, p)
		if gap > kt.thump_radius do continue
		boss_hurt(s, &p, linalg.normalize0(p.pos - s.ball.pos + {0, -0.5}))
	}
}

// A kick's target among the pieces (like find_enemy): the nearest in the
// swipe's cone and reach, or -1.
find_boss_piece :: proc(s: ^State, dir: Vec2) -> int {
	bs := &s.boss
	if !bs.on || !bs.started || bs.cleared do return -1
	b := &s.ball
	kt := &s.tuning.kick
	cos_cone := math.cos(kt.cone * math.RAD_PER_DEG)
	best, best_gap := -1, f32(math.F32_MAX)
	for p, i in bs.pieces {
		if !p.alive do continue
		v := p.pos - b.pos
		d := linalg.length(v)
		if d < 1e-5 do continue
		gap := d - ball_radius(s) - boss_radius(s, p)
		if gap > kt.enemy_reach do continue
		if linalg.dot(dir, v / d) < cos_cone do continue
		if gap < best_gap do best, best_gap = i, gap
	}
	return best
}

// A kick on a piece: a Small pops; Big and Medium just wobble, and you're
// pushed back (only a thump hurts them).
kick_boss_piece :: proc(s: ^State, i: int, dir: Vec2) {
	b := &s.ball
	kt := &s.tuning.kick
	p := &s.boss.pieces[i]
	if p.size == .Small {
		boss_hurt(s, p, dir)
		if b.grounded && b.vel.x * dir.x > 0 do b.vel.x = 0
		if !b.grounded && dir.y > 0.5 do b.vel.y = min(b.vel.y, -kt.stomp_pop)
	} else {
		p.wobble = 0.5
		b.vel = -dir * s.tuning.boss.kick_push
		if !b.grounded do b.vel.y = min(b.vel.y, -kt.stomp_pop * 0.5)
		note_input(s, "boss: kick on %v (only a thump hurts)", p.size)
	}
	if !b.grounded && kt.enemy_refresh do refresh_air_moves(s)
	finish_kick(s, .Enemy, p.pos, -dir, dir)
}

// A piece landing: the floor shakes (by size) and dust flies; his drop in
// from the sky lands with thunder and a flash.
@(private = "file")
boss_landing :: proc(s: ^State, p: Boss_Piece) {
	bt := &s.tuning.boss
	jt := &s.tuning.juice
	shake := bt.land_shake[p.size]
	if p.size == .Big && p.hops == 0 {
		shake *= 2
		sfx(s, .Rain_Start, 1) // (thunder)
		if jt.on do s.flash = 1
	}
	if p.size != .Small do buzz(s, .Boss_Land, p.size == .Big ? 1 : 0.5)
	if !jt.on do return
	if shake > s.impact.shake do s.impact.shake, s.impact.shake_full = shake, shake
	r := bt.radius[p.size]
	n := p.size == .Big ? 10 : p.size == .Medium ? 6 : 3
	for i in 0 ..< n {
		side: f32 = i % 2 == 0 ? -1 : 1
		k := spark_rand(i * 7 + int(s.tick))
		add_bit(s, {kind = .Spark, pos = p.pos + {side * r * (0.6 + 0.4 * k), r * 0.9}, vel = {side * (3 + 4 * k), -(1 + 2 * spark_rand(i * 3 + int(s.tick) + 5))}, life = 0.35 + 0.2 * k, size = 0.12 + 0.1 * k, col = {0.72, 0.74, 0.82, 0.7}})
	}
}

// His goo flying (a split, a Small's pop; more for the last).
@(private = "file")
goo_spray :: proc(s: ^State, at: Vec2, r: f32, dir: Vec2, more: int) {
	jt := &s.tuning.juice
	if !jt.on do return
	d := linalg.normalize0(dir)
	n := int(f32(jt.pop_bits) * f32(more))
	for i in 0 ..< n {
		a := f32(i) / f32(max(n, 1)) * math.TAU + spark_rand(i * 5 + int(s.tick)) * 0.5
		v := Vec2{math.cos(a), math.sin(a)}
		sp := 4 + 5 * spark_rand(i * 13 + int(s.tick) + 1)
		add_bit(s, {kind = .Juice, pos = at + v * r * 0.6, vel = v * sp + d * 3 + {0, -4}, life = 0.5 + 0.3 * spark_rand(i * 3 + int(s.tick)), size = 0.08 + 0.08 * spark_rand(i + 17), col = {0.35, 0.55, 0.95, 0.9}})
	}
	if more > 1 do buzz(s, .Fruit_Pop)
}

// None left (the one just hurt was the last).
@(private = "file")
last_small :: proc(s: ^State) -> bool {
	for p in s.boss.pieces do if p.alive do return false
	return true
}

SPLIT_STRAND :: 0.25 // s the goo strand between a split's twins lasts before it snaps
STEM_DELAY :: 0.6 // s after the win before the first ring stem springs up...
STEM_GAP :: 0.25 // ...and between stems

// After the win: the ring stems spring up (a boing each), and the goo slick
// runs out along the floor; rolling on it keeps its speed going.
@(private = "file")
cleared_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	bt := &s.tuning.boss
	bs.since += dt
	for i in bs.stems ..< 3 {
		if bs.since < STEM_DELAY + f32(i) * STEM_GAP do break
		bs.stems = i + 1
		sfx(s, .Stem_Up, f32(i + 1) / 3)
	}
	if !bs.slick {
		bs.slick_t = 0
		return
	}
	bs.slick_l = max(bs.slick_l - bt.slick_spread * dt, bs.x0)
	bs.slick_r = min(bs.slick_r + bt.slick_spread * dt, bs.x1 + 0.5)
	if on_slick(s) do bs.slick_t = bt.slick_hold
	else do bs.slick_t = max(bs.slick_t - dt, 0)
}

on_slick :: proc(s: ^State) -> bool {
	bs := &s.boss
	b := &s.ball
	return bs.slick && b.grounded && b.pos.x >= bs.slick_l && b.pos.x <= bs.slick_r && abs(b.pos.y + ball_radius(s) - bs.floor) < 0.3
}

// The slick's top speed while it lasts (physics.odin), else 0.
slick_top :: proc(s: ^State) -> f32 {
	return s.boss.slick_t > 0 ? s.tuning.boss.slick_speed : 0
}

// Blue Signal (TITLE_SONGS[1]): the boss song.
BOSS_TUNE :: len(Zone) + 1
BOSS_HUSH :: 2 // u before the arena's door where the Storm song starts fading to silence (Mark: ominous)

// The fight's music (music.odin). on: you're at the arena (the Storm song
// hushes); playing: he's dropped into view (Mark: a surprise, but one a keen
// player can see coming): Blue Signal, a step faster for each size down
// (the biggest piece left), on through splats (a surprise only once);
// beaten, its chord rings (end).
boss_music :: proc(s: ^State) -> (on: bool, tempo: f32, end: bool, playing: bool) {
	bs := &s.boss
	if !bs.on || (s.run.boss_tries == 0 && s.ball.pos.x < bs.door - BOSS_HUSH) do return
	biggest := Boss_Size.Small
	some := false
	for p in bs.pieces do if p.alive {
		some = true
		if p.size < biggest do biggest = p.size
	}
	if !some do biggest = bs.cleared ? .Small : .Big
	return true, s.tuning.boss.tempo[biggest], bs.cleared, bs.seen || bs.cleared
}

// The Lollipops are folded down until the boss is beaten (no boss: always up).
goal_open :: proc(s: ^State) -> bool {return !s.boss.on || s.boss.cleared}

// 0..1: how far ring i's stem has sprung up (one after another, with an
// overshoot).
goal_rise :: proc(s: ^State, i: int) -> f32 {
	if !s.boss.on do return 1
	if !s.boss.cleared do return 0
	t := clamp((s.boss.since - STEM_DELAY - f32(i) * STEM_GAP) / 0.35, 0, 1)
	return 1 + math.sin(t * math.PI) * 0.25 * (1 - t) - (1 - t) * (1 - t) * (1 - t) // (ease out, a little bounce)
}

// Saggy: a murky blue blob, wide at the bottom (he sags), squashed by a
// thump or crouched for a hop, jiggling after; beady eyes high on his front.
draw_boss :: proc(r: ^sdl.Renderer, s: ^State) {
	bs := &s.boss
	if !bs.on || !bs.started do return
	k := px_per_u(s)
	t := f32(s.world_time)
	bt := &s.tuning.boss
	if bs.slick && bs.slick_r > bs.slick_l {
		// The goo slick: a glossy blue skin on the floor, a highlight
		// sliding along it, brighter while its speed is yours.
		a := world_to_px(s, {bs.slick_l, bs.floor})
		w := (bs.slick_r - bs.slick_l) * k
		h := max(0.14 * k, 2)
		glow: f32 = bs.slick_t > 0 ? 1 : 0.75
		fill_rect(r, a - {0, h * 0.6}, {w, h}, {0.3 * glow, 0.5 * glow, 0.95 * glow, 0.75})
		fill_rect(r, a - {0, h * 0.6}, {w, max(h * 0.3, 1)}, {0.75, 0.88, 1, 0.6 * glow})
		sx := bs.slick_l + math.mod(t * 9, max(bs.slick_r - bs.slick_l, 0.01))
		g := world_to_px(s, {sx, bs.floor})
		soft_ellipse(r, g - {0, h * 0.5}, {0.8 * k, 0}, {0, h * 0.5}, {1, 1, 1, 0.55 * glow}, {0.75, 0.88, 1, 0})
	}
	// The shockwaves: a bump of dust and goo running along the floor, fading.
	for w in bs.ripples {
		if !w.alive do continue
		fade := 1 - w.gone / max(w.reach, 0.01)
		h := bt.ripple_high * (0.6 + 0.4 * fade) * k
		foot := world_to_px(s, {w.x, w.y})
		soft_ellipse(r, foot, {0.45 * k, 0}, {0, h}, {0.75, 0.85, 1, 0.85 * fade}, {0.4, 0.55, 0.9, 0.2 * fade})
		soft_ellipse(r, foot - {w.dir * 0.5 * k, 0}, {0.3 * k, 0}, {0, h * 0.6}, {0.6, 0.7, 0.95, 0.4 * fade}, {0.4, 0.55, 0.9, 0})
	}
	for p in bs.pieces {
		if !p.alive do continue
		rad := s.tuning.boss.radius[p.size] * k
		jig := math.sin(t * 22) * min(p.wobble, 0.5) * 0.12
		wide := 1 + p.squash * 0.45 + jig
		tall := 1 - p.squash * 0.55 - jig
		if p.phase == .Air do wide, tall = wide * 0.92, tall * 1.08 // (stretched in the air)
		foot := world_to_px(s, p.pos + {0, s.tuning.boss.radius[p.size]})
		c := foot - {0, rad * tall}
		body := [4]f32{0.16, 0.3, 0.62, 0.9}
		core := [4]f32{0.3, 0.5, 0.88, 0.92}
		if p.flash > 0 do body, core = {1, 1, 1, 1}, {1, 1, 1, 1}
		if p.strand > 0 && p.twin > 0 {
			// A split's goo strand to its twin: thinning in the middle, then gone.
			q := bs.pieces[p.twin - 1]
			if q.alive {
				fade := p.strand / SPLIT_STRAND
				qr := s.tuning.boss.radius[q.size] * k
				a, b := world_to_px(s, p.pos), world_to_px(s, q.pos)
				for i in 0 ..= 8 {
					u := f32(i) / 8
					pinch := 0.25 + 0.75 * abs(2 * u - 1)
					disc_fill(r, a + (b - a) * u, max(qr * 0.45 * pinch * fade, 1), body)
				}
			}
		}
		// The sag: a wide low belly under a narrower dome.
		soft_ellipse(r, c + {0, rad * tall * 0.35}, {rad * wide * 1.12, 0}, {0, rad * tall * 0.65}, body, body)
		soft_ellipse(r, c, {rad * wide * 0.92, 0}, {0, rad * tall}, body, body)
		soft_ellipse(r, c + {-rad * 0.2, -rad * 0.25 * tall}, {rad * wide * 0.55, 0}, {0, rad * tall * 0.55}, core, {core.r, core.g, core.b, 0})
		// The eyes: little, high, slid toward the next hop.
		eye_r := max(rad * (p.size == .Small ? 0.16 : 0.09), 1.5)
		for side in ([2]f32{-1, 1}) {
			e := c + {p.eye * rad * wide * 0.42 + side * rad * 0.2, -rad * tall * 0.45}
			disc_fill(r, e, eye_r * 1.5, {0.9, 0.95, 1, 1})
			look := Vec2{p.eye * eye_r * 0.5, 0}
			if p.spin > 0 {
				// Dizzy (a good thump): the pupils go round, each its own way.
				a := t * 16 * side
				look = {math.cos(a), math.sin(a)} * eye_r * 0.55
			}
			disc_fill(r, e + look, eye_r, {0.03, 0.03, 0.08, 1})
		}
	}
}
