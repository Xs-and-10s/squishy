package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
Platforms with a behavior (the first batch of platform types):

- Breakable: tight 1 u blocks, broken on purpose only: by an attack aimed
  at one. A kick at it (E/W at a wall of them, N from below in the air, S
  standing on one; SE/SW at a wall stay wall jumps), a dash or a Hang Tap
  move driving into it, ramming it on the ground at speed_hit, a thump
  onto it (you dig straight down), an attacking jump rising into it, and
  the shock underwater. Only the one block the attack is aimed at breaks,
  never its neighbours (a thump: every one under you); landing, rolling
  and plain jumps never break one.
- Strong (banded stone): a breakable that holds. An attack breaks only
  the block it hits (a thump: the row under you), then it ends: no plowing
  on. You pop back off at strong_pop and your air moves come back, so a
  strong floor three rows deep is three thumps (thump, pop, Hang Tap,
  thump). Weak (plain) breakables let an attack plow through every block
  in its path while it lasts.
- Slick (a waterfall over stone; Mark picked it, 2026-12-17, so it shows
  why): solid, but its sides aren't walls: no wall slide, wall jumps,
  wall bounces or wall aids. Teach spots use it so a
  cliff can't be climbed past the lesson.
- Floating ice (Ice with hits): cracks when hit N or S the same ways, and
  breaks on the last hit (3). Ice on the ground never breaks.
- Crumble: cracked stone. Stand on it and it shakes for crumble_shake s,
  then falls for good (it's back when you respawn).
- Cloud: top only (jump up through). Stand on it and it holds you
  cloud_wait s, then poofs away; it's back cloud_regrow s later.
- Storm (dark cloud): top only like a cloud, but it stays: a rest stop on
  a climb (a checkpoint can sit on one). Landing on it starts rain beneath
  it for rain_time s (kept going while you stand there): a downdraft of
  rain_speed down to the first solid below, which pushes the disc and a
  rising ball down.
- Spring: a pinball plunger. Landing launches you at spring_burst at once
  for spring_burst_time (like a hang move), then you carry on at
  spring_speed (about 9 u up). An up-swipe just before landing (the jump
  buffer: it isn't a jump off the spring) or within spring_window after the
  bounce carries on at spring_boost instead (about 13 u). A thump onto it
  carries on at spring_thump (about 20 u, straight up), and like every
  bounce it gives your air moves back (the Hang Tap too).
- Ice floor: braking, turning round and friction take ice_grip of their
  usual strength, speeding up ice_accel.
- Kicker (Meadow, the speed lesson): a pad set in the floor, flush with it.
  Roll over it at critical speed (or faster) and it throws you up and on
  at kicker_up (the same way you were going); any slower, it's just
  floor. Its chevrons light up when you're fast enough.
- Bumpers (round): touch one, however lightly, and it launches you
  straight away from its middle at bumper_burst, then bumper_speed.

Blocks are solid like any other (kicks, walls, enemies all see them);
Room.live holds the solids and blocks that are there right now.
*/

Block_Kind :: enum {
	Breakable,
	Strong,  // banded stone: breaks one block per hit, ends the attack and pops you back
	Slick,   // a waterfall over stone: solid, but no wall slide, wall jumps or wall bounces on its sides
	Crystal, // shock crystal (yellow glass): solid; only a Shock breaks it (it hums and brightens while one charges)
	Crumble, // cracked stone: shakes, then falls for good (back when you respawn)
	Cloud,   // top only (jump up through): wobbles, poofs away, comes back
	Storm,   // a dark cloud: top only, stays; landing on it starts rain below
	Spring,
	Kicker, // a speed pad on the floor: cross it at critical speed and it throws you up an arc (not a floor: the ground under it is)
	Ice,
	Mover, // movers.odin: top only, moves (shuttle, loop, ride)
	Belt,  // a conveyor: solid, its top carries you
	Raft,  // top only, floats on water
	// Level logic (logic.odin).
	Switch,  // the "^" box: hit it, its channel flips
	Toggle,  // there while its channel is want
	Button,  // floor plate: its channel on for a while
	Plate,   // thump plate: its channel on for good
	Ghost,   // there and gone in a rhythm
	One_Way, // a wall you pass one way
	Gate,    // the boss gate: opens from the front, shuts behind you
}

Block :: struct {
	kind:   Block_Kind,
	rect:   Rect,
	gone:   bool,
	t:      f32, // Crumble/Cloud: s shaking (> 0), or (Cloud, gone) s until it's back; Spring: s since a bounce
	hits:   int, // Ice: direct hits (N/S) it takes to break, 0 = never (floor ice)
	cracks: int, // ...and how many it has had
	gone_t: f32, // s since it went (its poof, its fall)
	// Moving platforms (movers.odin).
	mover:   Mover,
	home:    Rect, // where it starts (Mover, Raft)
	belt:    f32,  // Belt: u/s its top runs (+ = right)
	raft_vx: f32,  // Raft: drifting
	sink:    f32,  // Raft: u it's sunk under you
	dip, dip_v: f32, // Raft: u (and u/s) a landing has pushed it under; it bobs back
	delta:   Vec2, // this tick's move (what's on it moves the same)...
	vel:     Vec2, // ...and that as a velocity
	// Level logic (logic.odin).
	chan:    Channel, // Switch/Button/Plate: drives it; Toggle: listens to it
	want:    bool,    // Toggle: there while the channel is this
	on_frac: f32,     // Ghost: how much of its cycle (mover.period, offset mover.phase) it's there
	pass:    f32,     // One_Way: the way you pass (+1 east, -1 west)
	gate:    Gate_State,
	at:      f32,     // Gate: 0 shut to 1 open
	hold:    f32,     // Button: s it keeps its channel on (0 = logic.button_time)
	stage:   u8,      // Ghost (a hatch): lamps lit (1-3) while shut, 4 open, 0 not counting (logic.odin)...
	flash:   f32,     // ...s since you bonked it...
	bonk_at: Vec2,    // ...where...
	seen_vy: f32,     // ...and your rise last tick (how a bonk is told)
}

Bumper :: struct {
	pos: Vec2,
	r:   f32,
	t:   f32, // s since it last knocked you (its flash)
}

add_block :: proc(r: ^Room, kind: Block_Kind, rect: Rect, hits := 0) {
	if r.block_n >= MAX_BLOCKS do return
	r.blocks[r.block_n] = {kind = kind, rect = rect, t = kind == .Spring || kind == .Kicker ? 99 : 0, hits = hits, gone_t = 99}
	r.block_n += 1
}

// Crumbled stone comes back when you respawn (a pit can't be left
// uncrossable).
restore_crumbled :: proc(s: ^State) {
	for &k in s.room.blocks[:s.room.block_n] do if k.kind == .Crumble && (k.gone || k.t > 0) {
		k.gone, k.t, k.gone_t = false, 0, 99
	}
	refresh_live(&s.room)
}

// A top-only block (like a semisolid)?
top_only :: proc(s: ^State, block: int) -> bool {
	if block < 0 do return false
	#partial switch s.room.blocks[block].kind {
	case .Cloud, .Storm, .Mover, .Raft: return true
	}
	return false
}

// A row (or column) of 1 u breakable tiles filling rect.
add_breakables :: proc(r: ^Room, rect: Rect) {
	for y := rect.y; y < rect.y + rect.h - 0.01; y += 1 {
		for x := rect.x; x < rect.x + rect.w - 0.01; x += 1 {
			add_block(r, .Breakable, {x, y, 1, 1})
		}
	}
}

// The same in shock crystals.
add_crystals :: proc(r: ^Room, rect: Rect) {
	for y := rect.y; y < rect.y + rect.h - 0.01; y += 1 {
		for x := rect.x; x < rect.x + rect.w - 0.01; x += 1 {
			add_block(r, .Crystal, {x, y, 1, 1})
		}
	}
}

// The same in strong blocks.
add_strongs :: proc(r: ^Room, rect: Rect) {
	for y := rect.y; y < rect.y + rect.h - 0.01; y += 1 {
		for x := rect.x; x < rect.x + rect.w - 0.01; x += 1 {
			add_block(r, .Strong, {x, y, 1, 1})
		}
	}
}

// A slick block's side: not a wall (block: Room.live_block's, -1 for a plain solid).
slick :: proc(s: ^State, block: int) -> bool {
	return block >= 0 && s.room.blocks[block].kind == .Slick
}

add_bumper :: proc(r: ^Room, pos: Vec2, radius: f32) {
	if r.bumper_n >= MAX_BUMPERS do return
	r.bumpers[r.bumper_n] = {pos = pos, r = radius, t = 99}
	r.bumper_n += 1
}

refresh_live :: proc(r: ^Room) {
	n := 0
	for rect in r.solids[:r.solid_n] {
		r.live[n], r.live_block[n] = rect, -1
		n += 1
	}
	for b, i in r.blocks[:r.block_n] {
		if b.gone do continue
		r.live[n], r.live_block[n] = b.rect, i
		n += 1
	}
	r.live_n = n
}

// A direct hit on a block: a breakable one breaks; floating ice cracks
// (blocks hits in all to break). Returns true if it broke.
hit_block :: proc(s: ^State, i: int) -> bool {
	k := &s.room.blocks[i]
	if k.gone do return false
	c := Vec2{k.rect.x + k.rect.w * 0.5, k.rect.y + k.rect.h * 0.5}
	#partial switch k.kind {
	case .Breakable, .Strong, .Crystal:
	case .Switch:
		hit_switch(s, k)
		return false
	case .Ice:
		if k.hits <= 0 do return false
		k.cracks += 1
		if k.cracks < k.hits {
			look_impact(&s.look, {0, -1}, 6, s.tuning.look)
			buzz(s, .Crack)
			return false
		}
	case:
		return false
	}
	k.gone, k.gone_t = true, 0
	refresh_live(&s.room)
	s.stats.broken += 1
	shards_burst(s, c, k.kind == .Ice ? ICE : k.kind == .Strong ? BANDED : k.kind == .Crystal ? CRYSTAL : BRICK)
	buzz(s, k.kind == .Ice || k.kind == .Crystal ? .Break_Ice : .Break)
	return true
}

// Can a block be hit (cracked or broken) from this side? side: the way
// the hit goes (into the block).
hittable :: proc(k: Block, side: Vec2) -> bool {
	if k.gone do return false
	#partial switch k.kind {
	case .Breakable, .Strong, .Switch: return true
	case .Ice:       return k.hits > 0 && side.x == 0 // floating ice: only N/S
	}
	return false
}

// Crumbling timers and the springs' bounce animation.
blocks_tick :: proc(s: ^State, dt: f32) {
	bt := &s.tuning.blocks
	changed := false
	for &k in s.room.blocks[:s.room.block_n] {
		switch k.kind {
		case .Crumble, .Cloud:
			k.gone_t += dt
			shake := k.kind == .Cloud ? bt.cloud_wait : bt.crumble_shake
			if !k.gone && k.t > 0 {
				k.t += dt
				if k.t >= shake {
					k.gone, k.gone_t = true, 0
					k.t = k.kind == .Cloud ? bt.cloud_regrow : 0
					if k.kind == .Crumble do shards_burst(s, {k.rect.x + k.rect.w * 0.5, k.rect.y}, CRACKED)
					changed = true
				}
			} else if k.gone && k.kind == .Cloud {
				k.t -= dt
				if k.t <= 0 {
					k.t = 0
					if !circle_hits_rect(s.ball.pos, ball_radius(s), k.rect) {
						k.gone = false
						changed = true
					}
				}
			}
		case .Spring, .Kicker:
			k.t += dt
		case .Storm:
			k.t = max(k.t - dt, 0) // rain left
			k.gone_t += dt         // (rain's age, for drawing)
		case .Breakable, .Strong, .Slick, .Crystal, .Ice, .Mover, .Belt, .Raft, .Switch, .Toggle, .Button, .Plate, .Ghost, .One_Way, .Gate: // (movers.odin, logic.odin)
		}
	}
	for &u in s.room.bumpers[:s.room.bumper_n] do u.t += dt
	for &d in s.shards do if d.t < SHARD_LIFE {
		d.t += dt
		d.vel.y += 30 * dt
		d.pos += d.vel * dt
	}
	if changed do refresh_live(&s.room)
}

circle_hits_rect :: proc(p: Vec2, r: f32, rect: Rect) -> bool {
	return linalg.length(closest_point(rect, p) - p) < r
}

// The way Squishy is attacking right now, if he is: a dash or a Hang Tap
// move's burst (its direction), a thump (down), an attacking jump or a
// super jump rising (up), or rolling at ramming speed (sideways). Only a block that way can
// be hit by it.
attack_dir :: proc(s: ^State) -> (dir: Vec2, ok: bool) {
	b := &s.ball
	kt := &s.tuning.kick
	if b.thump do return {0, 1}, true
	if b.dash_t > 0 && b.dash_dir != {} do return linalg.normalize0(b.dash_dir), true
	if b.burst_t > 0 && b.burst_vel != {} && !b.bumped do return linalg.normalize0(b.burst_vel), true
	if b.double_attack && b.vel.y < 0 && kt.double_jump_attacks do return {0, -1}, true
	if b.super_rise && b.vel.y < 0 do return {0, -1}, true // a super jump head-butts through
	if (b.grounded || b.coyote_t > 0) && s.tuning.ball.speed_hit > 0 && abs(b.vel.x) >= s.tuning.ball.speed_hit do return {math.sign(b.vel.x), 0}, true
	return {}, false
}

// After the ball's collision: what the blocks it touched do. Breaks the
// breakables an attack ran into (and gives back the speed they took: you
// plow on through), wakes crumbling ones you stand on, bounces you off
// springs, and notes ice underfoot. Returns how many contacts remain
// (broken blocks' contacts are dropped).
// moved: where the ball got to before the collision pushed it back.
block_contacts :: proc(s: ^State, contacts: []Contact, before, moved: Vec2, adir: Vec2, attack: bool) -> int {
	b := &s.ball
	bt := &s.tuning.blocks
	b.on_ice = false
	// The one block the attack is aimed at, if any (never its neighbours).
	aim, aim_dot := -1, f32(0.6)
	if attack {
		for c, i in contacts {
			if c.block < 0 do continue
			d := linalg.dot(-c.normal, adir)
			if d > aim_dot && hittable(s.room.blocks[c.block], -c.normal) do aim, aim_dot = i, d
		}
	}
	broke, strong := false, false
	if aim >= 0 {
		broke = hit_block(s, contacts[aim].block)
		if broke && s.room.blocks[contacts[aim].block].kind == .Strong do strong = true
	}
	if attack && b.thump {
		// A thump slams down on everything under you (two blocks, if you
		// sit between them).
		// Every block your width lands on, not only the ones touched: so
		// you dig a hole you fit (in a hole one block wide you'd snag on
		// its sides).
		landed := aim >= 0 && contacts[aim].normal.y < -0.6 // (the aimed one's broken already)
		for c in contacts do if c.block >= 0 && c.normal.y < -0.6 && hittable(s.room.blocks[c.block], {0, 1}) do landed = true
		if landed {
			r := ball_radius(s)
			foot := b.pos.y + r
			for &k, i in s.room.blocks[:s.room.block_n] {
				if !hittable(k, {0, 1}) || abs(k.rect.y - foot) > 0.3 do continue
				if k.rect.x >= b.pos.x + r || k.rect.x + k.rect.w <= b.pos.x - r do continue
				if hit_block(s, i) {
					broke = true
					if k.kind == .Strong do strong = true
				}
			}
		}
	}
	bounced := false
	n := 0
	for c in contacts {
		if c.block < 0 {
			contacts[n] = c
			n += 1
			continue
		}
		k := &s.room.blocks[c.block]
		if k.gone do continue // broken just now
		switch k.kind {
		case .Switch:
			if c.normal.y > 0.6 && before.y < -1 do hit_switch(s, k) // bonked from below
		case .Breakable, .Strong, .Slick, .Crystal, .Mover, .Belt, .Raft, .Toggle, .Ghost, .One_Way:
		case .Button, .Plate:
			if c.normal.y < -0.6 do press_plate(s, k)
		case .Gate:
			touch_gate(s, k, c)
		case .Crumble, .Cloud:
			if c.normal.y < -0.6 && k.t == 0 {
				k.t = 0.0001 // starts shaking
				buzz(s, .Crumble_Wake)
			}
		case .Spring:
			if c.normal.y < -0.6 && !bounced {
				bounced = true
				boost := b.pending_t > 0 && b.pending_kick.y < -0.5
				if boost do b.pending_t = 0
				// A thump onto it: the super spring (Mark's idea), higher than the boost.
				thumped := b.thump
				// Like a pinball plunger: full speed at once, then the carry.
				b.grounded, b.coyote_t = false, 0
				b.thump = false
				start_jump(s)
				carry := thumped ? bt.spring_thump : boost ? bt.spring_boost : bt.spring_speed
				burst(s, {thumped ? 0 : before.x, -max(bt.spring_burst, carry)}, carry, bt.spring_burst_time)
				b.spring_t = boost || thumped ? 0 : bt.spring_window
				k.t = 0
				refresh_air_moves(s)
				log_event(s, boost ? Kick_Kind.Spring_Boost : Kick_Kind.Spring, {b.pos.x, k.rect.y}, {0, -1})
				look_impact(&s.look, {0, -1}, 30, s.tuning.look)
				buzz(s, .Spring)
				continue // not a floor: you're off again
			}
		case .Ice:
			if c.normal.y < -0.6 do b.on_ice = true
		case .Kicker:
			// Fast enough: up and on (it's floor otherwise).
			ct := s.tuning.ball.critical_speed
			if c.normal.y < -0.6 && !bounced && ct > 0 && abs(before.x) >= ct && k.t > 0.3 {
				bounced = true
				b.grounded, b.coyote_t = false, 0
				start_jump(s)
				v := Vec2{before.x, -bt.kicker_up}
				burst(s, v, linalg.length(v), bt.spring_burst_time)
				k.t = 0
				refresh_air_moves(s)
				log_event(s, Kick_Kind.Spring, {b.pos.x, k.rect.y}, {0, -1})
				look_impact(&s.look, {0, -1}, 30, s.tuning.look)
				buzz(s, .Spring)
				continue
			}
		case .Storm:
			if c.normal.y < -0.6 {
				if k.t == 0 {
					k.gone_t = 0 // a fresh shower
					buzz(s, .Rain_Start)
				}
				k.t = bt.rain_time          // raining while you're on it, and a while after
			}
		}
		contacts[n] = c
		n += 1
	}
	if strong && !bounced {
		// A strong block holds the attack: it ends, and you pop back off
		// (your air moves come back: dig on with another Hang Tap).
		b.thump, b.dash_t, b.burst_t = false, 0, 0
		b.super_rise, b.double_attack = false, false
		b.vel = -adir * bt.strong_pop
		if adir.y > 0.5 do b.vel.x = 0
		b.grounded = false
		refresh_air_moves(s)
		look_impact(&s.look, -adir, 14, s.tuning.look)
	} else if broke && !bounced {
		// Through it, at the speed you had, and the way you'd have gone
		// (the collision's push back out along the attack is undone: it
		// cost a few frames a short step, a hitch thumping down a pit).
		b.vel = before
		b.pos += adir * max(linalg.dot(moved - b.pos, adir), 0)
	}
	return n
}

// An up-swipe just after a spring's bounce: the boost.
spring_kick :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	if b.spring_t <= 0 || dir.y > -0.5 do return false
	b.spring_t = 0
	if b.burst_t > 0 do b.burst_carry = s.tuning.blocks.spring_boost // still launching: it carries on faster
	else do b.vel.y = min(b.vel.y, -s.tuning.blocks.spring_boost)
	finish_kick(s, .Spring_Boost, b.pos + {0, ball_radius(s)}, {0, -1}, dir)
	return true
}

// A kick at a breakable block (enemies come first): E/W at a wall of them,
// N under one in the air, S standing on one. Returns true if one broke.
kick_block :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	try :: proc(s: ^State, facing: Vec2) -> int {
		b := &s.ball
		r := ball_radius(s)
		best, best_gap := -1, f32(math.F32_MAX)
		for k, i in s.room.blocks[:s.room.block_n] {
			if !hittable(k, -facing) do continue
			q := closest_point(k.rect, b.pos)
			v := b.pos - q
			d := linalg.length(v)
			if d < 1e-5 || linalg.dot(v / d, facing) < 0.7 do continue
			gap := d - r
			if gap <= s.tuning.kick.reach && gap < best_gap do best, best_gap = i, gap
		}
		return best
	}
	hit := -1
	if dir.x != 0 && dir.y == 0 do hit = try(s, {-dir.x, 0}) // (SE/SW at a wall stay wall jumps)
	if hit < 0 && dir == {0, -1} && !b.grounded do hit = try(s, {0, 1})
	if hit < 0 && dir == {0, 1} && b.grounded do hit = try(s, {0, -1})
	if hit < 0 do return false
	k := s.room.blocks[hit].rect
	hit_block(s, hit)
	if dir.y < -0.5 && dir.x == 0 {
		b.vel.y = max(b.vel.y, 0) // a bonk: the rise ends
	} else if dir.x != 0 && dir.y == 0 {
		b.vel.x = -dir.x * 2.5 // a little push back off the block (enemy kicks have none)
	}
	if !b.grounded && kt.enemy_refresh do refresh_air_moves(s)
	kind := s.room.blocks[hit].kind == .Switch ? Kick_Kind.Switch : Kick_Kind.Break
	finish_kick(s, kind, {k.x + k.w * 0.5, k.y + k.h * 0.5}, -dir, dir)
	return true
}

// Bumpers knock the ball straight away from their middle.
bumpers_tick :: proc(s: ^State) {
	b := &s.ball
	r := ball_radius(s)
	for &u in s.room.bumpers[:s.room.bumper_n] {
		d := b.pos - u.pos
		dist := linalg.length(d)
		if dist >= u.r + r do continue
		n := dist > 1e-4 ? d / dist : Vec2{0, -1}
		b.pos = u.pos + n * (u.r + r + 0.01)
		b.dash_t, b.thump = 0, false
		b.grounded = false
		// Full force however lightly you touch it: a burst, like a hang move.
		bt := &s.tuning.blocks
		burst(s, n * bt.bumper_burst, bt.bumper_speed, bt.bumper_burst_time)
		b.bumped = true
		u.t = 0
		log_event(s, Kick_Kind.Bumper, u.pos + n * u.r, n)
		look_impact(&s.look, n, 30, s.tuning.look)
		buzz(s, .Bumper)
	}
}

// How well the floor grips (1 = normal; ice less): for stopping and
// turning, and (accel) for speeding up.
ground_grip :: proc(s: ^State, accel := false) -> f32 {
	if !s.ball.on_ice || !s.ball.grounded do return 1
	return accel ? s.tuning.blocks.ice_accel : s.tuning.blocks.ice_grip
}

// Breakables in reach of the shock (underwater).
shock_blocks :: proc(s: ^State, radius: f32) {
	for k, i in s.room.blocks[:s.room.block_n] {
		if k.gone || (k.kind != .Breakable && k.kind != .Crystal) do continue
		if linalg.length(closest_point(k.rect, s.ball.pos) - s.ball.pos) <= radius do hit_block(s, i)
	}
}

// Bits of a broken block flying off.
SHARD_N :: 24
SHARD_LIFE :: 0.6

Shard :: struct {
	pos, vel: Vec2,
	t:        f32,
	col:      [4]f32,
}

shards_burst :: proc(s: ^State, c: Vec2, col: [4]f32) {
	for i in 0 ..< 6 {
		j := (s.shard_next + i) % SHARD_N
		a := f32(i) / 6 * math.TAU + 0.4
		s.shards[j] = {c + Vec2{math.cos(a), math.sin(a)} * 0.25, Vec2{math.cos(a) * 5, math.sin(a) * 5 - 6}, 0, col}
	}
	s.shard_next = (s.shard_next + 6) % SHARD_N
}

BRICK :: [4]f32{0.62, 0.45, 0.32, 1}
BANDED :: [4]f32{0.34, 0.33, 0.38, 1}
SLICK :: [4]f32{0.2, 0.3, 0.36, 1}
CRYSTAL :: [4]f32{1, 0.88, 0.2, 1}
ICE :: [4]f32{0.65, 0.88, 0.98, 0.9}
CRACKED :: [4]f32{0.5, 0.52, 0.58, 1}

draw_blocks :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	bt := &s.tuning.blocks
	t := f32(s.world_time)
	line := thin_line(s)
	for b, i in s.room.blocks[:s.room.block_n] {
		rect := b.rect
		switch b.kind {
		case .Breakable:
			if b.gone do continue
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			fill_rect(r, p, size, BRICK)
			// Tight square blocks: a light top-left bevel, a dark bottom-right.
			inset := k * 0.08
			fill_rect(r, p, {size.x, inset}, {0.85, 0.7, 0.55, 1})
			fill_rect(r, p, {inset, size.y}, {0.8, 0.65, 0.5, 1})
			fill_rect(r, p + {0, size.y - inset}, {size.x, inset}, {0.35, 0.24, 0.17, 1})
			fill_rect(r, p + {size.x - inset, 0}, {inset, size.y}, {0.38, 0.26, 0.18, 1})
		case .Strong:
			if b.gone do continue
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			// Dark stone with a steel band round its middle and two rivets.
			fill_rect(r, p, size, BANDED)
			inset := k * 0.08
			fill_rect(r, p, {size.x, inset}, {0.52, 0.5, 0.56, 1})
			fill_rect(r, p + {0, size.y - inset}, {size.x, inset}, {0.18, 0.17, 0.2, 1})
			fill_rect(r, p + {size.x - inset, 0}, {inset, size.y}, {0.2, 0.19, 0.22, 1})
			band := Vec2{0, size.y * 0.38}
			fill_rect(r, p + band, {size.x, size.y * 0.24}, {0.62, 0.68, 0.76, 1})
			fill_rect(r, p + band + {0, size.y * 0.2}, {size.x, size.y * 0.04}, {0.3, 0.33, 0.4, 1})
			for f in ([2]f32{0.22, 0.78}) do disc_fill(r, p + {size.x * f, size.y * 0.5}, k * 0.06, {0.85, 0.88, 0.95, 1})
		case .Crystal:
			if b.gone do continue
			draw_crystal(r, s, rect, i)
		case .Slick:
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			draw_waterfall(r, s, rect, p, size)
		case .Crumble:
			if b.gone do continue // (its pieces are shards)
			shake: Vec2
			if b.t > 0 do shake = {math.sin(t * 90) * 0.06, math.cos(t * 77) * 0.03}
			p := world_to_px(s, {rect.x, rect.y} + shake)
			size := Vec2{rect.w, rect.h} * k
			// Cracked stone: the solids' stone, lighter, with dark cracks.
			fill_rect(r, p, size, {0.36, 0.38, 0.45, 1})
			fill_rect(r, p, {size.x, k * 0.07}, {0.62, 0.65, 0.74, 1})
			cracks := [?][4]f32{{0.2, 0.1, 0.45, 0.55}, {0.45, 0.0, 0.62, 0.8}, {0.7, 0.2, 0.85, 0.5}, {0.62, 0.5, 0.78, 1.0}}
			for c in cracks {
				a := p + {c[0] * size.x, c[1] * size.y}
				m := p + {c[2] * size.x, c[3] * size.y}
				thick_line(r, a, m, line, {0.12, 0.12, 0.16, 1})
			}
		case .Storm:
			draw_rain(r, s, b)
			n := max(int(rect.w / 0.45), 3)
			for i in 0 ..< n {
				fi := (f32(i) + 0.5) / f32(n)
				bump := math.sin(fi * math.PI)
				c := world_to_px(s, {rect.x + rect.w * fi, rect.y + 0.3 - 0.2 * bump + 0.04 * math.sin(f32(i) * 2.1)})
				disc_fill(r, c, (0.28 + 0.24 * bump) * k, {0.38, 0.42, 0.55, 1})
			}
			fill_rect(r, world_to_px(s, {rect.x + 0.15, rect.y + 0.3}), {(rect.w - 0.3) * k, 0.24 * k}, {0.38, 0.42, 0.55, 1})
		case .Cloud:
			// A white cloud of puffs; it wobbles before it goes, then poofs
			// (puffs swell and fade), and fades back in.
			a: f32 = 1
			swell: f32 = 1
			if b.gone {
				pf := clamp(b.gone_t / 0.3, 0, 1)
				a, swell = 1 - pf, 1 + 0.6 * pf
				back := 1 - clamp(b.t / 0.5, 0, 1) // fading back in over its last 0.5 s
				if pf >= 1 do a, swell = back * 0.6, 1
			}
			if a <= 0.01 do continue
			wob: f32 = 0
			if !b.gone && b.t > 0 do wob = math.sin(t * 40) * 0.05
			// Puffs, biggest in the middle and riding higher, on a flat base.
			n := max(int(rect.w / 0.45), 3)
			for i in 0 ..< n {
				fi := (f32(i) + 0.5) / f32(n)
				bump := math.sin(fi * math.PI)
				cx := rect.x + rect.w * fi
				cy := rect.y + 0.3 - 0.18 * bump + 0.04 * math.sin(f32(i) * 2.1) + wob
				rad := (0.26 + 0.22 * bump) * swell
				disc_fill(r, world_to_px(s, {cx, cy}), rad * k, {0.97, 0.98, 1, 0.92 * a})
			}
			base := world_to_px(s, {rect.x + 0.15, rect.y + 0.3 + wob})
			fill_rect(r, base, {(rect.w - 0.3) * k, 0.22 * k * swell}, {0.97, 0.98, 1, 0.92 * a})
		case .Spring:
			// A pad on a coil; it squashes right after a bounce.
			squash := 1 - 0.5 * clamp(1 - b.t / 0.15, 0, 1)
			base := world_to_px(s, {rect.x, rect.y + rect.h})
			h := rect.h * k * squash
			w := rect.w * k
			N :: 6
			prev := base + {w * 0.5, 0}
			for i in 1 ..= N {
				q := base + {w * (i % 2 == 0 ? 0.3 : 0.7), -h * f32(i) / N}
				thick_line(r, prev, q, line * 1.5, {0.85, 0.85, 0.9, 1})
				prev = q
			}
			fill_rect(r, base + {0, -h - k * 0.12}, {w, k * 0.16}, {0.95, 0.35, 0.4, 1})
		case .Kicker:
			// A steel plate set in the floor, with up chevrons: grey while
			// you're slow, lit gold (and climbing) at critical speed, a
			// flash as it throws you.
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			fill_rect(r, p, size, {0.42, 0.45, 0.52, 1})
			fill_rect(r, p, {size.x, max(k * 0.06, 1)}, {0.85, 0.88, 0.95, 1})
			ct := s.tuning.ball.critical_speed
			lit := ct > 0 && abs(s.ball.vel.x) >= ct && s.ball.grounded
			flash := clamp(1 - b.t / 0.3, 0, 1)
			N :: 3
			for i in 0 ..< N {
				fi := f32(i)
				rise := lit ? math.mod(t * 2 + fi / N, 1) * 0.25 : 0
				cx := rect.x + rect.w * (fi + 0.5) / N
				y := rect.y - 0.25 - fi * 0.35 - rise
				col := [4]f32{0.8, 0.82, 0.88, 0.35}
				if lit do col = {1, 0.85, 0.35, 0.95}
				if flash > 0 do col = {1, 1, 0.85, 0.6 + 0.4 * flash}
				a := world_to_px(s, {cx - 0.3, y + 0.25})
				m := world_to_px(s, {cx, y})
				e := world_to_px(s, {cx + 0.3, y + 0.25})
				thick_line(r, a, m, line * 1.5, col)
				thick_line(r, m, e, line * 1.5, col)
			}
		case .Ice:
			if b.gone do continue
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			if b.hits > 0 {
				// Floating ice: a clear block, cracking with each hit.
				// Clear, then clouding over as it cracks: one small crack on
				// the first hit, a web right across it on the second.
				cloud := f32(b.cracks) / f32(max(b.hits - 1, 1))
				fill_rect(r, p, size, {0.6 + 0.3 * cloud, 0.85 + 0.1 * cloud, 0.97, 0.8 + 0.15 * cloud})
				W :: [4]f32{1, 1, 1, 0.95}
				if b.cracks >= 1 {
					c := p + {size.x * 0.5, 0}
					thick_line(r, c, c + {-k * 0.15, size.y * 0.45}, line, W)
					thick_line(r, c + {-k * 0.15, size.y * 0.45}, c + {k * 0.05, size.y * 0.7}, line, W)
				}
				if b.cracks >= 2 {
					// The web: from the first crack's end out to every side.
					hub := p + {size.x * 0.5 - k * 0.15, size.y * 0.45}
					ends := [?]Vec2{{0, 0.1}, {0.12, 1}, {0.35, 1}, {0.75, 1}, {1, 0.8}, {1, 0.15}, {0.8, 0}, {0.2, 0}, {0, 0.6}}
					for e in ends {
						q := p + {e.x * size.x, e.y * size.y}
						mid := (hub + q) * 0.5 + Vec2{k * 0.08, -k * 0.06}
						thick_line(r, hub, mid, line, W)
						thick_line(r, mid, q, line, W)
					}
				}
			} else {
				fill_rect(r, p, size, SOLID)
			}
			fill_rect(r, p, {size.x, min(k * 0.4, size.y)}, ICE) // a sheet of ice on top
			fill_rect(r, p, {size.x, k * 0.07}, {1, 1, 1, 0.9})
			// Glints.
			for i in 0 ..< int(rect.w) {
				x := p.x + (f32(i) + 0.5 + 0.3 * math.sin(f32(i) * 1.7)) * k
				thick_line(r, {x, p.y + k * 0.28}, {x + k * 0.3, p.y + k * 0.16}, line, {1, 1, 1, 0.7})
			}
		case .Mover, .Belt, .Raft: // draw_movers
		case .Switch, .Toggle, .Button, .Plate, .Ghost, .One_Way, .Gate: // draw_logic
		}
	}
	for u in s.room.bumpers[:s.room.bumper_n] {
		c := world_to_px(s, u.pos)
		flash := clamp(1 - u.t / 0.2, 0, 1)
		rad := u.r * k * (1 + 0.15 * flash)
		disc_fill(r, c, rad, {0.95, 0.75 + 0.25 * flash, 0.25 + 0.75 * flash, 1})
		disc_fill(r, c, rad * 0.6, {1, 0.95, 0.7, 1})
		ring(r, c, rad, {1, 1, 1, 0.5 + 0.5 * flash})
	}
	for d in s.shards do if d.t < SHARD_LIFE {
		p := world_to_px(s, d.pos)
		sz := k * 0.22 * (1 - d.t / SHARD_LIFE)
		fill_rect(r, p - sz * 0.5, {sz, sz}, d.col)
	}
}

// The rain under a storm cloud: from its underside down to the first solid
// top below (clouds don't stop it).
rain_area :: proc(s: ^State, k: Block) -> Rect {
	top := k.rect.y + k.rect.h
	bottom := s.room.lo.y + s.room.size.y
	for rect, i in s.room.live[:s.room.live_n] {
		if top_only(s, s.room.live_block[i]) do continue
		if rect.x + rect.w <= k.rect.x || rect.x >= k.rect.x + k.rect.w || rect.y < top do continue
		bottom = min(bottom, rect.y)
	}
	return {k.rect.x, top, k.rect.w, bottom - top}
}

// The rain's velocity at p (u/s, y down): zero outside a shower.
rain_at :: proc(s: ^State, p: Vec2) -> Vec2 {
	for k in s.room.blocks[:s.room.block_n] {
		if k.kind != .Storm || k.t <= 0 do continue
		if in_rect(rain_area(s, k), p) do return {0, s.tuning.blocks.rain_speed}
	}
	return {}
}

draw_rain :: proc(r: ^sdl.Renderer, s: ^State, k: Block) {
	if k.t <= 0 do return
	ppu := px_per_u(s)
	a := rain_area(s, k)
	spd := s.tuning.blocks.rain_speed * 2.5 // drops fall faster than the air they push
	fade := min(k.t, 1) * min(k.gone_t * 3, 1)
	n := int(max(a.w * a.h / 1.5, 6))
	t := f32(s.world_time)
	for i in 0 ..< n {
		fi := f32(i)
		along := math.mod(t * spd * (0.8 + math.mod(fi * 0.37, 0.4)) + fi * 2.3, a.h)
		x := a.x + math.mod(fi * 0.731 + fi * fi * 0.013, a.w)
		p0 := world_to_px(s, {x, a.y + along})
		thick_line(r, p0, p0 - Vec2{0, 0.5 * ppu}, max(ppu * 0.03, 1), {0.6, 0.75, 1, 0.45 * fade})
	}
}

// How lit the shock crystals are, 0..1: a Shock charging (a finger on
// Squishy's column in the water) lights them a little at once and fully
// as it builds, so even a stray touch shows the link. (Their hum, in
// sound.odin, follows it.)
crystal_glow :: proc(s: ^State) -> f32 {
	b := &s.ball
	if b.shock_finger == 0 || !b.in_water do return 0
	return 0.35 + 0.65 * shock_build(s)
}

// A shock crystal: yellow glass, a jagged bolt frozen inside it (the
// Shock's own sign), brighter and flickering while a Shock charges.
draw_crystal :: proc(r: ^sdl.Renderer, s: ^State, rect: Rect, i: int) {
	k := px_per_u(s)
	p := world_to_px(s, {rect.x, rect.y})
	size := Vec2{rect.w, rect.h} * k
	g := crystal_glow(s)
	t := f32(s.frame_time)
	flick: f32 = g > 0 ? 0.85 + 0.15 * spark_rand(int(t * 30) + i) : 1
	col := linalg.lerp(CRYSTAL, [4]f32{1, 1, 0.8, 1}, g * flick)
	fill_rect(r, p, size, col)
	inset := k * 0.08
	fill_rect(r, p, {size.x, inset}, {1, 0.97, 0.75, 0.9})
	fill_rect(r, p + {0, size.y - inset}, {size.x, inset}, {0.6, 0.48, 0.12, 0.9})
	c := p + size * 0.5
	bolt(r, c + {-size.x * 0.25, -size.y * 0.35}, c + {size.x * 0.25, size.y * 0.35}, 3, i, 0.25, max(k * 0.06, thin_line(s)), {1, 1, 1, 0.45 + 0.5 * g})
	if g > 0 do soft_ellipse(r, c, {size.x * (0.8 + 0.4 * g), 0}, {0, size.y * (0.8 + 0.4 * g)}, {1, 0.95, 0.5, 0.25 * g}, {1, 0.95, 0.5, 0})
}

// A slick block: a waterfall pouring down a stone face (Mark, 2026-12-17:
// the glazed stone didn't say why you can't climb it; water rushing down
// it washes you off). A sheet of water a little wider than the stone,
// streaks racing down it, a curl over the lip, and where it lands on
// something, boiling foam; where it ends in the air, it spills on as a
// thinning curtain of drops. Spray flicks off both faces.
draw_waterfall :: proc(r: ^sdl.Renderer, s: ^State, rect: Rect, p, size: Vec2) {
	k := px_per_u(s)
	t := f32(s.world_time)
	line := max(thin_line(s), k * 0.05)
	SHEET :: 0.15 // u the water stands proud of the stone each side
	fill_rect(r, p, size, SLICK)
	fill_rect(r, p - {k * SHEET, 0}, size + {k * SHEET * 2, 0}, {0.3, 0.6, 0.9, 0.85})
	// Streaks racing down, each lane its own speed.
	for x: f32 = 0.08; x < rect.w + SHEET * 2 - 0.05; x += 0.22 {
		n := int((rect.x + x) * 100)
		sp := 7 + 4 * spark_rand(n)
		for j in 0 ..< int(rect.h / 1.8) + 1 {
			y := math.mod(t * sp + f32(j) * 1.8 + spark_rand(n + j) * 1.8, max(rect.h, 0.1))
			l := 0.5 + 0.6 * spark_rand(n + j + 1)
			a := Vec2{rect.x - SHEET + x, rect.y + y}
			b := Vec2{a.x, min(a.y + l, rect.y + rect.h)}
			thick_line(r, world_to_px(s, a), world_to_px(s, b), line, {0.85, 0.95, 1, 0.75})
		}
	}
	// The curl over the lip.
	fill_rect(r, p - {k * (SHEET + 0.05), k * 0.12}, {size.x + k * (SHEET + 0.05) * 2, k * 0.22}, {0.75, 0.9, 1, 1})
	bottom := rect.y + rect.h
	landed := false
	for q in s.room.live[:s.room.live_n] {
		if q == rect do continue
		if q.y <= bottom + 0.05 && q.y + q.h > bottom + 0.05 && q.x < rect.x + rect.w && q.x + q.w > rect.x {
			landed = true
			break
		}
	}
	if landed {
		// Foam boiling where it lands.
		for i in 0 ..< 7 {
			fx := rect.x - 0.3 + (rect.w + 0.6) * f32(i) / 6
			bob := 0.12 * math.sin(t * 9 + f32(i) * 2.1)
			disc_fill(r, world_to_px(s, {fx, bottom - 0.15 + bob}), k * (0.22 + 0.08 * spark_rand(i)), {0.95, 0.98, 1, 0.95})
		}
	} else {
		// Off the end into the air: a curtain of drops, thinning as it falls.
		for i in 0 ..< 14 {
			ph := math.mod(t * 1.6 + spark_rand(i * 7), 1)
			x := rect.x - SHEET + (rect.w + SHEET * 2) * spark_rand(i * 3 + 1)
			q := Vec2{x, bottom + ph * 2.5}
			disc_fill(r, world_to_px(s, q), k * 0.07, {0.8, 0.93, 1, 0.85 * (1 - ph)})
		}
	}
	// Spray flicking off the faces.
	for i in 0 ..< 8 {
		ph := math.mod(t * 1.3 + spark_rand(i * 3), 1)
		side: f32 = i % 2 == 0 ? -1 : 1
		x := side < 0 ? rect.x - SHEET : rect.x + rect.w + SHEET
		q := Vec2{x + side * ph * 0.6, rect.y + rect.h * spark_rand(i * 5) + ph * 1.2}
		if q.y < bottom do disc_fill(r, world_to_px(s, q), k * 0.06, {0.85, 0.95, 1, 0.8 * (1 - ph)})
	}
}
