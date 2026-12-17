/*
Saggy, the vertical slice's boss (Mark's design, the boss fight plan).

A big, fat, saggy blob, 4x wider than Squishy: murky blue-violet going muddy
at the bottom, pooled on the floor with jowls, round as a ball in the air,
jiggling slowly after each landing. Beady eyes under heavy lids, a wobbly
frown that opens into a gulp before each hop, a squeezed-shut hit face.
Each thump leaves a dent and a crack (they sag back, never all the way: your
progress, with no health bar). He leaves mud wherever he sits and drips it
in the air (drawing only). What you touch is his body as drawn
(saggy_touch), not a circle.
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

import "core:c"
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
	warned: bool, // its rumble went off (running close by you)
}

Boss_Size :: enum u8 {Big, Medium, Small}

Boss_Phase :: enum u8 {
	Rest,   // sitting, between hops
	Windup, // squashing down, eyes sliding to the next hop's side: the tell
	Air,    // hopping (or dropping in, or flung out by a split)
	Lunge,  // Big's lunge along the floor, mouth wide (the swallow)
}

// What the windup is for (Mark, 2026-12-17: more than the hop).
Boss_Move :: enum u8 {
	Hop,   // a hop toward you (Smalls: away); landing sends the shockwaves
	Quake, // you've sat on a plank too long: a low, heavy belly flop that shakes you off it
	Lunge, // Big, you on the floor close in front: a lunge, mouth wide, to swallow you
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
	// The look (drawing only):
	sag:        f32, // 0 round (in the air) .. 1 pooled on the floor
	jiggle:     f32, // 0..1: the slow jiggle after a landing, dying away...
	jig_t:      f32, // ...and its clock
	hurt:       f32, // s of the hit face left (a thump)
	scars:      [3]Scar, // a dent (and crack) per thump taken
	nscar:      int,
	drip_t:     f32, // s to the next mud drip (in the air)
	move:       Boss_Move, // what the windup (and the air or lunge after it) is for
	lunge_left: f32, // u of the lunge left
	full:       bool, // Squishy's inside him (cheeks full)
}

// A thump's mark on his top: a dent that sags back slowly (never all the
// way) with a crack down from it. The hits so far, without a health bar.
Scar :: struct {
	x:    f32, // across his top, as a share of his half-width
	dent: f32, // 0..1: how deep (1 fresh; it eases back to SCAR_REST)
	seed: f32,
}

// His trademark: the mud he leaves on the floor (a puddle where he sits, a
// spot where a drip lands). Drawing only.
Mud :: struct {
	alive: bool,
	x, y:  f32, // world: the middle of it, on the floor's top
	w:     f32, // u half-width
	age:   f32,
	life:  f32,
}

Drip :: struct {
	alive:    bool,
	pos, vel: Vec2,
	size:     f32, // u
}

MAX_MUD :: 48
MAX_DRIPS :: 32
MUD_LIFE :: 7.0   // s a puddle lasts (it fades over its last 2)
SCAR_REST :: 0.35 // how deep a dent stays once it's sagged back
SCAR_EASE :: 0.5  // 1/s: how quickly it sags back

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
	mud:        [MAX_MUD]Mud,
	drips:      [MAX_DRIPS]Drip,
	mud_next:   int,
	look:       Zone, // whose colors he wears (saggy_look): the zone his arena's in
	perch_t:    f32,  // s you've been up on the planks (boss.quake_perch: he quakes)
	swallowed:  int,  // the piece holding Squishy inside it + 1 (0: none)...
	swallow_t:  f32,  // ...and s till it spits him out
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
	thump_stop: f32,  // s of hit-stop for a thump that hurts Big or Medium...
	split_stop: f32,  // ...and for the thump that splits one
	thump_shake: f32, // u of screen shake for both
	apart:      bool, // pieces don't overlap: they bump off each other (twins ready to merge still merge)
	quake_perch: f32, // s up on a plank before Big or Medium quakes instead of hopping (0 = never)
	quake_high: f32,  // u: the quake's little hop
	quake_shake: f32, // u of screen shake when it lands
	lunge_range: f32, // u past his side: you on the floor this close in front, Big lunges (0 = never)
	lunge_windup: f32, // s of its tell (the gulp, wide)
	lunge_speed: f32, // u/s
	lunge_dist: f32,  // u it runs
	swallow_hold: f32, // s you're held inside him...
	spit_out:   f32,  // ...then spat out this fast...
	spit_up:    f32,  // ...and up, with a wound
}

DEFAULT_BOSS :: Boss_Tuning {
	radius = {.Big = 2, .Medium = 1.3, .Small = 0.8},
	hp = {.Big = 3, .Medium = 2, .Small = 1},
	hop_dist = {.Big = 5, .Medium = 4, .Small = 2.5},
	hop_high = {.Big = 2, .Medium = 2.5, .Small = 2},
	rest = {.Big = 1.2, .Medium = 0.8, .Small = 0.5},
	windup = {.Big = 0.4, .Medium = 0.3, .Small = 0.25},
	long_rest = 2, middle = 0.4, drop_high = 24,
	split_out = 6, split_up = 9, split_mercy = 1.2, kick_push = 6, contact_cd = 0.25,
	ripple = {.Big = 6, .Medium = 3, .Small = 0}, ripple_high = 0.4, ripple_speed = 10, merge_time = 8,
	small_flee = true, split_heal = 1, keep_stage = false, thump_magnet = 1.5,
	tempo = {.Big = 1, .Medium = 1.06, .Small = 1.12}, land_shake = {.Big = 0.3, .Medium = 0.15, .Small = 0.05},
	split_slow = 0.3, slick_speed = 13.5, slick_accel = 12, slick_hold = 2, slick_spread = 24,
	thump_stop = 0.12, split_stop = 0.18, thump_shake = 0.45,
	apart = true, quake_perch = 1.5, quake_high = 0.6, quake_shake = 0.35,
	lunge_range = 3, lunge_windup = 0.55, lunge_speed = 11, lunge_dist = 5, swallow_hold = 0.8, spit_out = 9, spit_up = 9,
}

boss_radius :: proc(s: ^State, p: Boss_Piece) -> f32 {return s.tuning.boss.radius[p.size]}

// Through the gate: he drops in.
boss_start :: proc(s: ^State) {
	bs := &s.boss
	bt := &s.tuning.boss
	bs.started, bs.time = true, 0
	bs.look = current_zone(s)
	bs.perch_t, bs.swallowed = 0, 0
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
	bs.mud, bs.drips = {}, {}
	bs.perch_t, bs.swallowed = 0, 0
	if !s.tuning.boss.keep_stage do bs.stage = .Big
}

boss_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	if !bs.on do return
	mud_tick(s, dt)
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
	perch_tick(s, dt)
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
	if s.tuning.boss.apart do pieces_apart(s)
	swallow_tick(s, dt)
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
	look_tick(s, p, dt)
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
			p.jiggle, p.jig_t = 1, 0 // (a slow jiggle, not the kick's quick wobble)
			mud_spot(s, p.pos.x, r * 0.9, MUD_LIFE)
			boss_landing(s, p^)
			quake := p.move == .Quake
			p.move = .Hop
			if quake {
				boss_quake(s, p)
			} else if reach := bt.ripple[p.size]; reach > 0 {
				for dir in ([2]f32{-1, 1}) do for &w in bs.ripples do if !w.alive {
					w = {alive = true, x = p.pos.x + dir * r * 1.2, y = p.pos.y + r, dir = dir, reach = reach} // (from his pooled edge)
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
			p.move = pick_move(s, p)
			if p.move == .Lunge do p.face = s.ball.pos.x < p.pos.x ? -1 : 1
			p.phase, p.t = .Windup, move_windup(s, p^)
		}
	case .Lunge:
		// Along the floor, mouth wide; done when it's run its distance (or hit a wall).
		p.vel.x = p.face * bt.lunge_speed
		p.lunge_left -= bt.lunge_speed * dt
		room := p.face < 0 ? p.pos.x - r - bs.x0 : bs.x1 - r - p.pos.x
		if p.lunge_left <= 0 || room < 0.05 {
			p.phase, p.t, p.vel.x = .Rest, bt.rest[p.size], 0
			p.jiggle, p.jig_t = 0.6, 0
			p.move = .Hop
		} else if int(p.lunge_left * 3) != int((p.lunge_left + bt.lunge_speed * dt) * 3) {
			mud_spot(s, p.pos.x - p.face * r, r * 0.5, MUD_LIFE * 0.7) // (a smear behind)
		}
	case .Windup:
		w := max(move_windup(s, p^), 0.01)
		p.t -= dt
		k := 1 - max(p.t, 0) / w
		p.squash = (p.move == .Quake ? 0.8 : 0.6) * k
		p.eye += (p.face - p.eye) * min(14 * dt, 1)
		if p.t <= 0 && p.move == .Quake {
			p.vel = {0, -math.sqrt(2 * g * max(bt.quake_high, 0.05))}
			p.phase, p.ground = .Air, false
		} else if p.t <= 0 && p.move == .Lunge {
			p.phase, p.lunge_left = .Lunge, bt.lunge_dist
			p.eye = p.face
		} else if p.t <= 0 {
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

// The next move, at the end of a rest: a hop, unless you've perched on a
// plank too long (Big or Medium quake you off it) or you're on the floor
// close in front of Big (he lunges to swallow you; not twice running).
@(private = "file")
pick_move :: proc(s: ^State, p: ^Boss_Piece) -> Boss_Move {
	bs := &s.boss
	bt := &s.tuning.boss
	if p.size == .Small do return .Hop
	if bt.quake_perch > 0 && bs.perch_t >= bt.quake_perch {
		bs.perch_t = 0
		return .Quake
	}
	b := &s.ball
	r := bt.radius[p.size]
	on_floor := b.grounded && b.pos.y + ball_radius(s) > bs.floor - 0.3
	if p.size == .Big && bt.lunge_range > 0 && on_floor && p.hops > 0 && p.move != .Lunge && abs(b.pos.x - p.pos.x) < r * 1.3 + bt.lunge_range {
		return .Lunge
	}
	return .Hop
}

move_windup :: proc(s: ^State, p: Boss_Piece) -> f32 {
	bt := &s.tuning.boss
	switch p.move {
	case .Quake: return bt.windup[p.size] * 1.5
	case .Lunge: return bt.lunge_windup
	case .Hop:
	}
	return bt.windup[p.size]
}

// Up on the planks: the clock to his quake (it runs while you're up there,
// in the air too; back on the floor, it starts over).
@(private = "file")
perch_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	b := &s.ball
	high := b.pos.y + ball_radius(s) < bs.floor - 0.6
	if !high || b.pos.x < bs.x0 || b.pos.x > bs.x1 {
		bs.perch_t = 0
		return
	}
	bs.perch_t += dt
}

// The quake lands: the planks shake and you drop through the one you're on.
@(private = "file")
boss_quake :: proc(s: ^State, p: ^Boss_Piece) {
	bt := &s.tuning.boss
	kt := &s.tuning.kick
	b := &s.ball
	if s.tuning.juice.on && bt.quake_shake > s.impact.shake do s.impact.shake, s.impact.shake_full = bt.quake_shake, bt.quake_shake
	p.squash, p.jiggle, p.jig_t = 1, 1, 0
	buzz(s, .Boss_Land, 1)
	if _, ok := on_semi(s); ok {
		b.drop_t = max(kt.semi_drop, 0.25)
		b.vel.y = max(b.vel.y, 4)
		b.grounded, b.coyote_t = false, 0
		b.pos.y += 0.05
		buzz(s, .Boss_Wave)
		note_input(s, "boss: the quake shook you off the plank")
	}
}

// Caught in the lunge: in you go.
@(private = "file")
swallow :: proc(s: ^State, p: ^Boss_Piece) {
	bs := &s.boss
	b := &s.ball
	for &q, i in bs.pieces do if &q == p do bs.swallowed = i + 1
	bs.swallow_t = s.tuning.boss.swallow_hold
	bs.diving = false
	p.phase, p.t, p.vel.x, p.move = .Rest, s.tuning.boss.swallow_hold + 0.4, 0, .Hop
	p.full, p.jiggle, p.jig_t, p.squash = true, 1, 0, 0.3
	b.vel, b.thump, b.dash_t, b.burst_t = {}, false, 0, 0
	sfx(s, .Boss_Merge)
	buzz(s, .Boss_Thump, 0.5)
	note_input(s, "boss: swallowed!")
}

// Inside him: held, wobbling with him, then spat out with a wound.
@(private = "file")
swallow_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	if bs.swallowed == 0 do return
	p := &bs.pieces[bs.swallowed - 1]
	b := &s.ball
	r := s.tuning.boss.radius[p.size]
	if !p.alive {
		bs.swallowed = 0
		return
	}
	bs.swallow_t -= dt
	t := f32(s.world_time)
	b.pos = p.pos + {math.sin(t * 9) * r * 0.15, r * 0.25}
	b.vel, b.grounded, b.thump, b.dash_t = {}, false, false, 0
	if bs.swallow_t > 0 do return
	bs.swallowed = 0
	p.full = false
	p.squash, p.jiggle, p.jig_t = 0.6, 1, 0
	b.pos = p.pos + {p.face * (r * 1.3 + ball_radius(s)), -r * 0.2}
	b.vel = {p.face * s.tuning.boss.spit_out, -s.tuning.boss.spit_up}
	p.contact_cd = 0.5
	hurt(s)
	sfx(s, .Boss_Split)
	note_input(s, "boss: spat out")
}

// Pieces don't overlap (boss.apart): two touching are pushed apart side to
// side, and one in the air moving into the other bounces back off it (only
// away from it: a bounce never aims at you). Twins ready to merge still meet.
@(private = "file")
pieces_apart :: proc(s: ^State) {
	bs := &s.boss
	bt := &s.tuning.boss
	for i in 0 ..< MAX_BOSS do for j in i + 1 ..< MAX_BOSS {
		p, q := &bs.pieces[i], &bs.pieces[j]
		if !p.alive || !q.alive do continue
		if merge_twin(s, p) == q || merge_twin(s, q) == p do continue
		rp, rq := bt.radius[p.size] * 1.15, bt.radius[q.size] * 1.15
		dx := q.pos.x - p.pos.x
		if abs(dx) >= rp + rq || abs(q.pos.y - p.pos.y) >= (rp + rq) * 0.9 do continue
		side: f32 = dx >= 0 ? 1 : -1
		push := (rp + rq - abs(dx)) * 0.5
		p.pos.x -= side * push
		q.pos.x += side * push
		if p.phase == .Air && p.vel.x * side > 0 do p.vel.x = -side * max(abs(p.vel.x) * 0.7, 1.5)
		if q.phase == .Air && q.vel.x * side < 0 do q.vel.x = side * max(abs(q.vel.x) * 0.7, 1.5)
		if p.phase == .Lunge do p.lunge_left = 0
		if q.phase == .Lunge do q.lunge_left = 0
		p.wobble, q.wobble = max(p.wobble, 0.3), max(q.wobble, 0.3)
	}
}

// The ball touching a piece's body.
@(private = "file")
piece_touch :: proc(s: ^State, p: ^Boss_Piece) {
	b := &s.ball
	bt := &s.tuning.boss
	kt := &s.tuning.kick
	r := bt.radius[p.size]
	if p.contact_cd > 0 || s.boss.swallowed > 0 do return
	gap, n, above := saggy_touch(s, p^, b.pos, ball_radius(s))
	if gap >= 0 do return
	p.contact_cd = bt.contact_cd
	if p.phase == .Lunge && can_hurt(s) && (b.pos.x - p.pos.x) * p.face > 0 && b.pos.y > p.pos.y - r * 0.5 {
		swallow(s, p)
		return
	}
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
			if p.size != .Small do buzz(s, .Boss_Thump, p.size == .Big ? 1 : 0.6) // (heavy: it went in)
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

// A thump going into him: a longer hit-stop and a bigger shake than an
// enemy's (juice.odin's impact gives those; this tops them up).
boss_hit_stop :: proc(s: ^State, stop: f32) {
	if !s.tuning.juice.on || s.life.dying do return
	im := &s.impact
	im.stop = max(im.stop, stop)
	sh := s.tuning.boss.thump_shake
	if sh > im.shake do im.shake, im.shake_full = sh, sh
}

// A hit that counts: a thump on Big or Medium, anything on a Small.
boss_hurt :: proc(s: ^State, p: ^Boss_Piece, dir: Vec2) {
	bt := &s.tuning.boss
	chain_hit(s) // in the air: the chain's next tone, as for enemies (flair.odin)
	p.hp -= 1
	p.flash = 0.15
	p.squash = 1 // a pancake, slowly filling back out
	p.wobble = 0.6
	p.hurt = 0.5
	if p.size != .Small do p.spin = 0.9
	if p.hp > 0 && p.nscar < len(p.scars) {
		// A dent where it went in (spread out: the magnet pulls thumps to his middle).
		spots := [3]f32{-0.32, 0.3, -0.02}
		x := spots[p.nscar] + clamp((s.ball.pos.x - p.pos.x) / bt.radius[p.size], -1, 1) * 0.08
		p.scars[p.nscar] = {x = x, dent = 1, seed = spark_rand(int(s.tick) + p.nscar * 31)}
		p.nscar += 1
	}
	if p.hp > 0 {
		impact(s, .Hit, p.pos, dir)
		if p.size != .Small do boss_hit_stop(s, bt.thump_stop)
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
	boss_hit_stop(s, bt.split_stop)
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
		if !w.warned && abs(b.pos.x - w.x) < 3 && (b.pos.x - w.x) * w.dir > 0 {
			w.warned = true
			buzz(s, .Boss_Wave)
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
		gap, _, _ := saggy_touch(s, p, b.pos, ball_radius(s))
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
	// The shockwaves: a wave of mud with a foam crest, leaning the way it
	// runs, spray flying off it, a wake behind and a bright crack running
	// along the floor ahead of it. It reaches ripple_high (what hurts) and
	// its spray goes higher, so you see it coming.
	MUD_COL := saggy_look(bs.look).mud
	for w in bs.ripples {
		if !w.alive do continue
		left := 1 - w.gone / max(w.reach, 0.01)
		fade := min(left / 0.3, 1) // (full till its last 30%)
		hi := max(bt.ripple_high * 2.2, 0.8) * (0.75 + 0.25 * left) * k // (drawn taller than what hurts: you see it coming)
		foot := world_to_px(s, {w.x, w.y})
		d := w.dir
		// The wake: churned mud fading out behind.
		for j in 1 ..= 4 {
			back := foot - {d * f32(j) * 0.35 * k, 0}
			a := fade * (1 - f32(j) / 5)
			soft_ellipse(r, back, {0.4 * k, 0}, {0, hi * (0.5 - 0.08 * f32(j))}, {MUD_COL.r, MUD_COL.g, MUD_COL.b, 0.8 * a}, {MUD_COL.r, MUD_COL.g, MUD_COL.b, 0})
		}
		// The crack ahead: a hot line on the floor, flickering.
		flick := 0.7 + 0.3 * math.sin(t * 40 + w.x)
		fill_rect(r, foot + {d > 0 ? 0.3 * k : -1.5 * k, -max(0.04 * k, 2)}, {1.2 * k, max(0.08 * k, 3)}, {1, 0.85, 0.45, 0.85 * fade * flick})
		// The wave: a dark rim, the mud, leaning forward.
		lean := Vec2{d * hi * 0.25, 0}
		soft_ellipse(r, foot + lean * 0.5, {0.75 * k + 4, 0}, {0, hi + 4}, {0.12, 0.08, 0.07, fade}, {0.12, 0.08, 0.07, fade})
		soft_ellipse(r, foot + lean * 0.5, {0.75 * k, 0}, {0, hi}, {0.72, 0.54, 0.36, fade}, {MUD_COL.r, MUD_COL.g, MUD_COL.b, fade})
		// The foam crest, curling over the front.
		for j in 0 ..< 4 {
			u := f32(j) / 3
			c := foot + {d * (u - 0.3) * 0.7 * k, -hi * (0.85 + 0.15 * math.sin(u * math.PI))} + lean * u
			disc_fill(r, c, max(0.14 * k * (1 - 0.3 * u), 2), {1, 0.96, 0.85, fade})
		}
		// Spray off the top.
		for j in 0 ..< 5 {
			ph := math.mod(w.gone * 1.7 + f32(j) * 0.2, 1)
			c := foot + {-d * (0.1 + ph * 0.5) * k + f32(j - 2) * 0.08 * k, -hi - ph * (1 - ph) * 2.4 * k}
			disc_fill(r, c, max(0.08 * k, 1.5), {0.95, 0.9, 0.8, fade * (1 - ph)})
		}
	}
	draw_mud(r, s)
	for p in bs.pieces {
		if !p.alive do continue
		draw_saggy(r, s, bs, p, t)
	}
}

// Squishy inside him (swallowed): his body again over Squishy, see-through,
// and his face on top (draw.odin calls this after Squishy).
draw_boss_front :: proc(r: ^sdl.Renderer, s: ^State) {
	bs := &s.boss
	if !bs.on || !bs.started || bs.swallowed == 0 do return
	p := bs.pieces[bs.swallowed - 1]
	if p.alive do draw_saggy(r, s, bs, p, f32(s.world_time), front = true)
}

// The look: sagging, jiggling, scarring, dripping (drawing only; nothing
// here touches the fight).
@(private = "file")
look_tick :: proc(s: ^State, p: ^Boss_Piece, dt: f32) {
	bs := &s.boss
	r := s.tuning.boss.radius[p.size]
	p.hurt = max(p.hurt - dt, 0)
	p.jig_t += dt
	p.jiggle *= math.exp(-1.3 * dt)
	// Pooled on the floor; nearly round in the air (rounding up fast as he
	// leaves the floor, pooling out a bit slower as he lands).
	if p.phase == .Air {
		p.sag += (0.05 - p.sag) * min(9 * dt, 1)
	} else {
		p.sag += (1 - p.sag) * min(5 * dt, 1)
	}
	for &c in p.scars[:p.nscar] do c.dent += (SCAR_REST - c.dent) * min(SCAR_EASE * dt, 1)
	// Mud drips off him in the air.
	if p.phase == .Air {
		p.drip_t -= dt
		if p.drip_t <= 0 {
			gap := [Boss_Size]f32{.Big = 0.06, .Medium = 0.11, .Small = 0.22}
			p.drip_t = gap[p.size] * (0.7 + 0.6 * spark_rand(int(s.tick) * 3 + 1))
			for &d in bs.drips do if !d.alive {
				off := (spark_rand(int(s.tick) * 7 + int(p.size)) - 0.5) * 1.2 * r
				d = {alive = true, pos = p.pos + {off, r * 0.8}, vel = {p.vel.x * 0.25, max(p.vel.y, 0) * 0.5 + 1}, size = (0.08 + 0.07 * spark_rand(int(s.tick) + 5)) * (r / 2 + 0.5)}
				break
			}
		}
	}
}

// A puddle (or a drip's spot) on the arena floor at x.
mud_spot :: proc(s: ^State, x, w, life: f32) {
	bs := &s.boss
	bs.mud[bs.mud_next] = {alive = true, x = x, y = bs.floor, w = w, life = life}
	bs.mud_next = (bs.mud_next + 1) % MAX_MUD
}

@(private = "file")
mud_tick :: proc(s: ^State, dt: f32) {
	bs := &s.boss
	for &m in bs.mud {
		if !m.alive do continue
		m.age += dt
		if m.age >= m.life do m.alive = false
	}
	g := s.tuning.ball.gravity
	for &d in bs.drips {
		if !d.alive do continue
		d.vel.y += g * dt
		d.pos += d.vel * dt
		if d.pos.y >= bs.floor {
			d.alive = false
			if d.pos.x > bs.x0 && d.pos.x < bs.x1 do mud_spot(s, d.pos.x, d.size * 2.2, MUD_LIFE * 0.6)
		} else if d.pos.y > bs.floor + 30 {
			d.alive = false
		}
	}
}

// His colors: murky, muddier toward the bottom. The slice's Saggy is the
// Storm one (blue-violet); the others are for reusing him as zone
// mini-bosses in the real game (Mark's idea), each in his zone's muck.
Saggy_Look :: struct {
	top, mid, low, lid: [4]f32, // body (top, middle, bottom), eyelids
	mud:                [4]f32, // what he drips and leaves
	sheen:              [4]f32,
}

saggy_look :: proc(z: Zone) -> Saggy_Look {
	switch z {
	case .Any, .Meadow: // mossy olive, peat mud
		return {top = {0.44, 0.52, 0.28, 0.95}, mid = {0.42, 0.48, 0.27, 0.95}, low = {0.42, 0.34, 0.22, 0.96}, lid = {0.3, 0.37, 0.18, 1}, mud = {0.36, 0.27, 0.16, 1}, sheen = {0.7, 0.78, 0.5, 0.35}}
	case .Cliffs: // rust and ochre, clay
		return {top = {0.68, 0.42, 0.25, 0.95}, mid = {0.63, 0.39, 0.24, 0.95}, low = {0.48, 0.3, 0.2, 0.96}, lid = {0.5, 0.28, 0.17, 1}, mud = {0.62, 0.44, 0.27, 1}, sheen = {0.92, 0.7, 0.5, 0.35}}
	case .Lake: // algae teal, green silt
		return {top = {0.22, 0.52, 0.5, 0.95}, mid = {0.23, 0.47, 0.45, 0.95}, low = {0.3, 0.37, 0.28, 0.96}, lid = {0.14, 0.36, 0.34, 1}, mud = {0.3, 0.37, 0.26, 1}, sheen = {0.55, 0.85, 0.8, 0.35}}
	case .Storm: // blue-violet, brown mud
	}
	return {top = {0.4, 0.33, 0.66, 0.95}, mid = {0.42, 0.36, 0.62, 0.95}, low = {0.44, 0.34, 0.3, 0.96}, lid = {0.3, 0.24, 0.5, 1}, mud = {0.45, 0.33, 0.24, 1}, sheen = {0.55, 0.5, 0.78, 0.35}}
}

SAGGY_INK :: [4]f32{0.07, 0.05, 0.11, 1}

@(private = "file")
draw_mud :: proc(r: ^sdl.Renderer, s: ^State) {
	bs := &s.boss
	MUD_COL := saggy_look(bs.look).mud
	k := px_per_u(s)
	for m in bs.mud {
		if !m.alive do continue
		fade := clamp((m.life - m.age) / 2, 0, 1)
		grow := min(m.age / 0.15, 1) // (it splats out)
		at := world_to_px(s, {m.x, m.y})
		w := m.w * (0.6 + 0.4 * grow) * k
		h := max(min(m.w * 0.22, 0.34) * k, 3) // (a low mound of sludge)
		col := MUD_COL
		col.a *= fade
		edge := [4]f32{0.12, 0.08, 0.07, 0.9 * fade}
		soft_ellipse(r, at, {w + 2, 0}, {0, h + 2}, edge, edge)
		soft_ellipse(r, at, {w, 0}, {0, h}, col, col)
		if m.w > 0.5 {
			// Lumps in it, and a wet shine.
			for j in 0 ..< 3 {
				lx := (f32(j) - 1) * w * 0.5 + (spark_rand(j + int(m.x * 10)) - 0.5) * w * 0.2
				soft_ellipse(r, at + {lx, -h * 0.75}, {w * 0.2, 0}, {0, h * 0.6}, col, col)
			}
		}
		soft_ellipse(r, at - {w * 0.25, h * 0.75}, {w * 0.35, 0}, {0, max(h * 0.2, 1)}, {0.7, 0.6, 0.55, 0.5 * fade}, {0.7, 0.6, 0.55, 0})
	}
	for d in bs.drips {
		if !d.alive do continue
		at := world_to_px(s, d.pos)
		rad := max(d.size * k, 1.5)
		disc_fill(r, at, rad, MUD_COL)
		disc_fill(r, at - {0, rad * 1.2}, rad * 0.6, MUD_COL) // (a tail: a drop)
	}
}

// A filled polygon (a fan from its first point, which should see them all).
@(private = "file")
fan_fill :: proc(r: ^sdl.Renderer, pts: []Vec2, cols: [][4]f32) {
	n := len(pts)
	if n < 3 do return
	verts := make([]sdl.Vertex, n, context.temp_allocator)
	idx := make([]c.int, (n - 2) * 3, context.temp_allocator)
	for p, i in pts {
		col := cols[min(i, len(cols) - 1)]
		verts[i] = {position = {p.x, p.y}, color = {col.r, col.g, col.b, col.a}}
	}
	for i in 1 ..< n - 1 {
		idx[(i - 1) * 3 + 0] = 0
		idx[(i - 1) * 3 + 1] = c.int(i)
		idx[(i - 1) * 3 + 2] = c.int(i + 1)
	}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], c.int(n), &idx[0], c.int(len(idx)))
}

@(private = "file")
polyline :: proc(r: ^sdl.Renderer, pts: []Vec2, width: f32, col: [4]f32) {
	for i in 0 ..< len(pts) - 1 do thick_line(r, pts[i], pts[i + 1], width, col)
	for p in pts[1:len(pts) - 1] do disc_fill(r, p, width * 0.5, col) // (round joints)
}

// His body's size now, in u: half-width W, height H (from his foot), the
// jowls' puff and the gulp (0..1 through the windup). The drawing and the
// touches both go by it, so what you see is what you hit.
saggy_dims :: proc(s: ^State, p: Boss_Piece, t: f32) -> (W, H, jowl, gulp: f32) {
	bt := &s.tuning.boss
	r := bt.radius[p.size]
	if p.phase == .Windup do gulp = 1 - clamp(p.t / max(move_windup(s, p), 0.01), 0, 1)
	if p.phase == .Lunge do gulp = 0.8
	// Squash, the slow landing jiggle, a kick's quick wobble.
	jig := p.jiggle * math.sin(p.jig_t * 7.5) * 0.13 + math.sin(t * 22) * min(p.wobble, 0.5) * 0.06
	wide := 1 + p.squash * 0.4 + jig
	tall := 1 - p.squash * 0.45 - jig
	if p.phase == .Air do wide, tall = wide * 0.96, tall * 1.04
	W = r * wide
	H = 2 * r * tall * (1 - 0.22 * p.sag)
	jowl = 1 + gulp * 0.9 // (cheeks puff as he gulps)
	if p.full do jowl = 2.2
	return
}

// A ball (at at, radius rad) against piece p's body as drawn: the gap
// between them (< 0: touching), the way out of him toward the ball, and
// whether that's off his top.
saggy_touch :: proc(s: ^State, p: Boss_Piece, at: Vec2, rad: f32) -> (gap: f32, n: Vec2, top: bool) {
	W, H, jowl, _ := saggy_dims(s, p, f32(s.world_time))
	foot := p.pos + {0, s.tuning.boss.radius[p.size]}
	N :: 16
	best := f32(math.F32_MAX)
	best_h: f32
	near: Vec2
	for side in ([2]f32{-1, 1}) do for i in 0 ..< N {
		a := math.sin(f32(i) / N * math.PI * 0.5)
		b := math.sin(f32(i + 1) / N * math.PI * 0.5)
		pa := foot + {side * W * saggy_width(a, p.sag, jowl), -H * a}
		pb := foot + {side * W * saggy_width(b, p.sag, jowl), -H * b}
		// Nearest point on the segment.
		ab := pb - pa
		u := clamp(linalg.dot(at - pa, ab) / max(linalg.dot(ab, ab), 1e-6), 0, 1)
		q := pa + ab * u
		d := linalg.length(at - q)
		if d < best do best, near, best_h = d, q, a + (b - a) * u
	}
	// Inside him: between his sides at that height, over the floor.
	h := (foot.y - at.y) / max(H, 1e-3)
	inside := h >= 0 && h <= 1 && abs(at.x - foot.x) < W * saggy_width(h, p.sag, jowl)
	n = linalg.normalize0(at - near)
	if inside {
		n = linalg.normalize0(at - (foot - {0, H * 0.42}))
		best = -best
	}
	if n == {} do n = {0, -1}
	top = best_h > 0.55 && n.y < -0.4
	return best - rad, n, top
}

// His half-width at height h (0 the floor, 1 his top), as a share of his
// radius: a ball (sag 0) or a heavy pooled pear with jowls (sag 1).
@(private = "file")
saggy_width :: proc(h, sag, jowl: f32) -> f32 {
	ball := math.sqrt(max(1 - (2 * h - 1) * (2 * h - 1), 0))
	pear := math.pow(max(1 - math.pow(h, 2.6), 0), 0.5) * (1.28 - 0.4 * h)
	pool := 0.28 * math.pow(max(1 - h / 0.14, 0), 3) // (the lip where he pools onto the floor)
	cheek := 0.16 * jowl * math.exp(-((h - 0.36) / 0.09) * ((h - 0.36) / 0.09))
	return ball + (pear + pool + cheek - ball) * sag
}

@(private = "file")
draw_saggy :: proc(r: ^sdl.Renderer, s: ^State, bs: ^Boss, piece: Boss_Piece, t: f32, front := false) {
	p := piece
	lk := saggy_look(bs.look)
	SAGGY_TOP, SAGGY_MID, SAGGY_LOW, SAGGY_LID := lk.top, lk.mid, lk.low, lk.lid
	bt := &s.tuning.boss
	k := px_per_u(s)
	rad := bt.radius[p.size] * k
	small := p.size == .Small
	// The gulp before a hop (0..1 through the windup).
	wu, hu, jowl, gulp := saggy_dims(s, p, t)
	W, H := wu * k, hu * k
	foot := world_to_px(s, p.pos + {0, bt.radius[p.size]})
	if p.phase == .Windup && p.move == .Quake do foot.x += math.sin(t * 70) * 0.06 * k // (the quake's tell: a shiver)
	flash := p.flash > 0

	// A shadow under him, on the floor.
	if p.ground && !front do soft_ellipse(r, foot, {W * 1.2, 0}, {0, max(0.1 * k, 2)}, {0, 0, 0, 0.35}, {0, 0, 0, 0})

	// The goo strand to a split twin: thinning in the middle, then gone.
	if p.strand > 0 && p.twin > 0 && !front {
		q := bs.pieces[p.twin - 1]
		if q.alive {
			fade := p.strand / SPLIT_STRAND
			qr := bt.radius[q.size] * k
			a, b := world_to_px(s, p.pos), world_to_px(s, q.pos)
			for i in 0 ..= 8 {
				u := f32(i) / 8
				pinch := 0.25 + 0.75 * abs(2 * u - 1)
				disc_fill(r, a + (b - a) * u, max(qr * 0.45 * pinch * fade, 1), flash ? [4]f32{1, 1, 1, 1} : SAGGY_MID)
			}
		}
	}

	// The outline: up his right side, down his left; the dents pushed into his top.
	N :: 28
	pts: [2 * N + 4]Vec2
	cols: [2 * N + 4][4]f32
	ctr := foot - {0, H * 0.42}
	pts[0], cols[0] = ctr, SAGGY_MID
	top_y :: proc(x, W, H, sag, jowl: f32) -> f32 {
		// Height of his top over x (a share of H), by search from the top down.
		h: f32 = 1
		for h > 0 && W * saggy_width(h, sag, jowl) < abs(x) do h -= 0.01
		return h
	}
	wave := p.jiggle * 0.05
	n := 1
	for side in ([2]f32{1, -1}) {
		for i in 0 ..= N {
			u := f32(i) / N
			if side < 0 do u = 1 - u
			h := math.sin(u * math.PI * 0.5) // (dense near the top, where the dents go)
			w := saggy_width(h, p.sag, jowl) + wave * math.sin(h * 9 - p.jig_t * 6)
			x := side * W * w
			y := -H * h
			for sc in p.scars[:p.nscar] {
				dx := sc.x * W * 0.8
				near := (x - dx) / (W * 0.2)
				up := clamp((h - 0.5) / 0.35, 0, 1)
				y += sc.dent * 0.14 * H * math.exp(-near * near) * up
			}
			col := SAGGY_LOW + (SAGGY_TOP - SAGGY_LOW) * clamp(h * 1.4, 0, 1)
			if flash do col = {1, 1, 1, 1}
			pts[n], cols[n] = foot + {x, y}, col
			n += 1
		}
	}
	pts[n], cols[n] = pts[1], cols[1]
	n += 1
	if flash do cols[0] = {1, 1, 1, 1}
	if !flash && !front {
		// A dark rim, so he stands off the storm.
		rim: [2 * N + 4]Vec2
		rc: [2 * N + 4][4]f32
		bw := max(rad * 0.05, 3)
		for i in 0 ..< n {
			d := pts[i] - ctr
			l := max(linalg.length(d), 1e-3)
			rim[i], rc[i] = i == 0 ? ctr : pts[i] + d / l * bw, {0.1, 0.07, 0.16, 0.95}
		}
		fan_fill(r, rim[:n], rc[:n])
	}
	if front do for &c in cols[:n] do c.a *= 0.6 // (over Squishy, inside him: see-through)
	fan_fill(r, pts[:n], cols[:n])
	if flash do return

	// A dull sheen, and mud caked on his lower half.
	if !front do soft_ellipse(r, foot + {-W * 0.32, -H * 0.72}, {W * 0.3, 0}, {0, H * 0.13}, lk.sheen, {lk.sheen.r, lk.sheen.g, lk.sheen.b, 0})
	CAKE :: [3][3]f32{{-0.55, 0.16, 0.13}, {0.35, 0.1, 0.1}, {0.62, 0.3, 0.07}}
	cake := lk.mud * {0.8, 0.8, 0.8, 0.7}
	if !front do for m in CAKE do soft_ellipse(r, foot + {m.x * W, -m.y * H}, {m.z * W, 0}, {0, m.z * W * 0.6}, cake, {cake.r, cake.g, cake.b, 0})

	// The scars: each a dark dent with a crack running down from it.
	cw := max(rad * 0.045, 2)
	for sc in p.scars[:p.nscar] {
		if front do break
		dx := sc.x * W * 0.8
		h := top_y(dx, W, H, p.sag, jowl)
		a := foot + {dx, -H * h + sc.dent * 0.14 * H + cw}
		soft_ellipse(r, a + {0, H * 0.03}, {W * 0.14, 0}, {0, H * 0.05}, {0.1, 0.08, 0.18, 0.25 + 0.3 * sc.dent}, {0.1, 0.08, 0.18, 0})
		crack: [4]Vec2
		crack[0] = a
		for j in 1 ..< 4 {
			zig := (j % 2 == 0 ? 1 : -1) * (0.3 + sc.seed * 0.4) * W * 0.07
			crack[j] = a + {zig + (sc.seed - 0.5) * W * 0.05 * f32(j), H * 0.07 * f32(j)}
		}
		polyline(r, crack[:], cw, {0.09, 0.07, 0.15, 0.9})
	}

	// The face: beady eyes under heavy lids, slid toward the next hop; a wide frown.
	fx := p.eye * W * 0.33
	eye_y := -H * (small ? 0.62 : 0.64)
	eye_r := max(rad * (small ? 0.12 : 0.075), 1.5)
	gap := W * (small ? 0.3 : 0.22)
	lw := max(eye_r * 0.45, 1.5)
	for side in ([2]f32{-1, 1}) {
		e := foot + {fx + side * gap, eye_y}
		if p.hurt > 0 {
			// Squeezed shut: > <
			d := -side
			pts := [3]Vec2{e + {-d * eye_r * 1.3, -eye_r * 1.1}, e + {d * eye_r * 1.1, 0}, e + {-d * eye_r * 1.3, eye_r * 1.1}}
			polyline(r, pts[:], lw * 1.3, SAGGY_INK)
			continue
		}
		sr := eye_r * 1.6
		disc_fill(r, e, sr, {0.82, 0.8, 0.68, 1})
		look := Vec2{p.eye * eye_r * 0.5, eye_r * 0.35}
		if p.spin > 0 {
			// Dizzy (a good thump): the pupils go round, each its own way.
			a := t * 16 * side
			look = {math.cos(a), math.sin(a)} * eye_r * 0.6
		}
		disc_fill(r, e + look, eye_r * 0.75, SAGGY_INK)
		disc_fill(r, e + look + {-eye_r * 0.25, -eye_r * 0.25}, max(eye_r * 0.22, 1), {1, 1, 1, 0.9})
		// The lid: down past halfway, drooping to the outside (wider open in the gulp).
		drop := 0.15 - gulp * 0.45 // (the lid line, a share of sr below the eye's middle)
		tilt := side * 0.35
		lid: [26]Vec2
		lc: [26][4]f32
		lid[0], lc[0] = e + {0, -sr * 0.6}, SAGGY_LID
		for i in 0 ..< 25 {
			a := f32(i) / 24 * math.TAU
			q := Vec2{math.cos(a), math.sin(a)} * sr * 1.08
			q.y = min(q.y, (drop + tilt * q.x / sr) * sr)
			lid[i + 1], lc[i + 1] = e + q, SAGGY_LID
		}
		fan_fill(r, lid[:], lc[:])
		edge := [2]Vec2{e + {-sr, (drop - tilt) * sr}, e + {sr, (drop + tilt) * sr}}
		thick_line(r, edge[0], edge[1], lw, SAGGY_INK)
	}

	// The mouth.
	my := -H * (small ? 0.4 : 0.44)
	mw := W * (small ? 0.36 : 0.34)
	mc := foot + {fx, my}
	open := gulp < 0.8 ? gulp / 0.8 : (1 - gulp) / 0.2 * 0.6 + 0.4 // (it swallows as he goes)
	if p.hurt > 0 {
		// Thumped: a wide, jagged grimace.
		g: [9]Vec2
		for i in 0 ..< 9 {
			u := f32(i) / 8 * 2 - 1
			g[i] = mc + {u * mw * 1.1, (i % 2 == 0 ? -1 : 1) * H * 0.025 + H * 0.02}
		}
		polyline(r, g[:], lw * 1.2, SAGGY_INK)
	} else if gulp > 0.05 {
		// The gulp: the frown opens into a round, dark mouth.
		oh := H * 0.11 * open
		ow := mw * (0.75 - 0.25 * open)
		soft_ellipse(r, mc + {0, oh * 0.4}, {ow, 0}, {0, max(oh, lw)}, {0.08, 0.03, 0.08, 1}, {0.08, 0.03, 0.08, 1})
		soft_ellipse(r, mc + {0, oh * 1.0}, {ow * 0.5, 0}, {0, oh * 0.35}, {0.42, 0.2, 0.3, 1}, {0.42, 0.2, 0.3, 1})
	} else {
		// The frown: corners down, wobbling.
		f: [11]Vec2
		for i in 0 ..< 11 {
			u := f32(i) / 10 * 2 - 1
			f[i] = mc + {u * mw, -H * 0.06 * (1 - u * u) + math.sin(u * 4 + t * 5) * H * 0.012}
		}
		polyline(r, f[:], lw, SAGGY_INK)
	}
}
