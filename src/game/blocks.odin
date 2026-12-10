package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
Platforms with a behavior (the first batch of platform types):

- Breakable: tight 1 u blocks. Whatever hurts a plain enemy breaks one: a
  kick at it (E/W at a wall of them (SE/SW stay wall jumps), N from below in the air, S standing on
  one), an air or ground dash into it (you plow on through), ramming it at
  speed_hit, a thump (you dig straight down through), an attacking double
  jump or Hang Tap jump rising into it (you keep climbing), and the shock
  underwater.
- Crumble: stand on it and it shakes for blocks.crumble_shake s, then falls
  away; it grows back blocks.crumble_regrow s later (not while you're in
  the way).
- Spring: landing on it bounces you to about blocks.spring_speed. An
  up-swipe just before landing (the jump buffer) or just after the bounce
  (blocks.spring_window) sends you to blocks.spring_boost instead, like
  holding jump on SMW's springboard.
- Ice: a floor you hardly grip: braking, turning round and friction take
  blocks.ice_grip of their usual strength, speeding up blocks.ice_accel.
- Bumpers (round, not blocks): touch one and it knocks you straight away
  from its middle at blocks.bumper_speed, whatever you were doing.

Blocks are solid like any other (kicks, walls, enemies all see them);
Room.live holds the solids and blocks that are there right now.
*/

Block_Kind :: enum {
	Breakable,
	Crumble,
	Spring,
	Ice,
}

Block :: struct {
	kind: Block_Kind,
	rect: Rect,
	gone: bool,
	t:    f32, // Crumble: s shaking (> 0) or s until it grows back (gone); Spring: s since a bounce
}

Bumper :: struct {
	pos: Vec2,
	r:   f32,
	t:   f32, // s since it last knocked you (its flash)
}

add_block :: proc(r: ^Room, kind: Block_Kind, rect: Rect) {
	if r.block_n >= MAX_BLOCKS do return
	r.blocks[r.block_n] = {kind = kind, rect = rect, t = kind == .Spring ? 99 : 0}
	r.block_n += 1
}

// A row (or column) of 1 u breakable tiles filling rect.
add_breakables :: proc(r: ^Room, rect: Rect) {
	for y := rect.y; y < rect.y + rect.h - 0.01; y += 1 {
		for x := rect.x; x < rect.x + rect.w - 0.01; x += 1 {
			add_block(r, .Breakable, {x, y, 1, 1})
		}
	}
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

break_block :: proc(s: ^State, i: int) {
	k := &s.room.blocks[i]
	if k.gone || k.kind != .Breakable do return
	k.gone = true
	refresh_live(&s.room)
	s.stats.broken += 1
	c := Vec2{k.rect.x + k.rect.w * 0.5, k.rect.y + k.rect.h * 0.5}
	shards_burst(s, c)
	haptic(s, 0.8, 1)
}

// Crumbling timers and the springs' bounce animation.
blocks_tick :: proc(s: ^State, dt: f32) {
	bt := &s.tuning.blocks
	changed := false
	for &k in s.room.blocks[:s.room.block_n] {
		switch k.kind {
		case .Crumble:
			if !k.gone && k.t > 0 {
				k.t += dt
				if k.t >= bt.crumble_shake {
					k.gone, k.t = true, bt.crumble_regrow
					changed = true
				}
			} else if k.gone {
				k.t -= dt
				if k.t <= 0 {
					k.t = 0
					if !circle_hits_rect(s.ball.pos, ball_radius(s), k.rect) {
						k.gone = false
						changed = true
					}
				}
			}
		case .Spring:
			k.t += dt
		case .Breakable, .Ice:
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

// Is Squishy attacking right now, the way that breaks blocks (and hurts
// plain enemies)?
attacking :: proc(s: ^State) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	if b.dash_t > 0 || b.burst_t > 0 || b.thump do return true
	if b.double_attack && b.vel.y < 0 && kt.double_jump_attacks do return true
	return s.tuning.ball.speed_hit > 0 && speed(b.vel) >= s.tuning.ball.speed_hit
}

// After the ball's collision: what the blocks it touched do. Breaks the
// breakables an attack ran into (and gives back the speed they took: you
// plow on through), wakes crumbling ones you stand on, bounces you off
// springs, and notes ice underfoot. Returns how many contacts remain
// (broken blocks' contacts are dropped).
block_contacts :: proc(s: ^State, contacts: []Contact, before: Vec2, attack: bool) -> int {
	b := &s.ball
	bt := &s.tuning.blocks
	b.on_ice = false
	broke := false
	bounced := false
	n := 0
	for c in contacts {
		if c.block < 0 {
			contacts[n] = c
			n += 1
			continue
		}
		k := &s.room.blocks[c.block]
		switch k.kind {
		case .Breakable:
			if attack {
				break_block(s, c.block)
				broke = true
				continue
			}
		case .Crumble:
			if c.normal.y < -0.6 && k.t == 0 && !k.gone {
				k.t = 0.0001 // starts shaking
				haptic(s, 0.3, 0.3)
			}
		case .Spring:
			if c.normal.y < -0.6 && !bounced {
				bounced = true
				boost := b.pending_t > 0 && b.pending_kick.y < -0.5
				if boost do b.pending_t = 0
				b.vel.y = -(boost ? bt.spring_boost : bt.spring_speed)
				b.vel.x = before.x
				b.spring_t = boost ? 0 : bt.spring_window
				b.grounded, b.coyote_t = false, 0
				k.t = 0
				start_jump(s)
				refresh_air_moves(s)
				log_event(s, boost ? Kick_Kind.Spring_Boost : Kick_Kind.Spring, {b.pos.x, k.rect.y}, {0, -1})
				look_impact(&s.look, {0, -1}, abs(before.y) + 8, s.tuning.look)
				haptic(s, boost ? 1 : 0.6, 0.5)
				continue // not a floor: you're off again
			}
		case .Ice:
			if c.normal.y < -0.6 do b.on_ice = true
		}
		contacts[n] = c
		n += 1
	}
	if broke {
		// Through it, at the speed you had.
		b.vel = before
	}
	return n
}

// An up-swipe just after a spring's bounce: the boost.
spring_kick :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	if b.spring_t <= 0 || dir.y > -0.5 do return false
	b.spring_t = 0
	b.vel.y = min(b.vel.y, -s.tuning.blocks.spring_boost)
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
			if k.gone || k.kind != .Breakable do continue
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
	if hit < 0 && dir.y < -0.5 && !b.grounded do hit = try(s, {0, 1})
	if hit < 0 && dir.y > 0.5 && b.grounded do hit = try(s, {0, -1})
	if hit < 0 do return false
	k := s.room.blocks[hit].rect
	break_block(s, hit)
	if dir.y < -0.5 && dir.x == 0 {
		b.vel.y = max(b.vel.y, 0) // a bonk: the rise ends
	} else if dir.x != 0 && dir.y == 0 {
		b.vel.x = -dir.x * kt.enemy_recoil * 0.5
	}
	if !b.grounded && kt.enemy_refresh do refresh_air_moves(s)
	finish_kick(s, .Break, {k.x + k.w * 0.5, k.y + k.h * 0.5}, -dir, dir)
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
		b.vel = n * s.tuning.blocks.bumper_speed
		b.burst_t, b.dash_t, b.thump = 0, 0, false
		b.grounded = false
		u.t = 0
		log_event(s, Kick_Kind.Bumper, u.pos + n * u.r, n)
		look_impact(&s.look, n, s.tuning.blocks.bumper_speed, s.tuning.look)
		haptic(s, 0.9, 0.8)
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
		if k.gone || k.kind != .Breakable do continue
		if linalg.length(closest_point(k.rect, s.ball.pos) - s.ball.pos) <= radius do break_block(s, i)
	}
}

// Bits of a broken block flying off.
SHARD_N :: 24
SHARD_LIFE :: 0.6

Shard :: struct {
	pos, vel: Vec2,
	t:        f32,
}

shards_burst :: proc(s: ^State, c: Vec2) {
	for i in 0 ..< 6 {
		j := (s.shard_next + i) % SHARD_N
		a := f32(i) / 6 * math.TAU + 0.4
		s.shards[j] = {c + Vec2{math.cos(a), math.sin(a)} * 0.25, Vec2{math.cos(a) * 5, math.sin(a) * 5 - 6}, 0}
	}
	s.shard_next = (s.shard_next + 6) % SHARD_N
}

BRICK :: [4]f32{0.62, 0.45, 0.32, 1}
ICE :: [4]f32{0.65, 0.88, 0.98, 0.9}

draw_blocks :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	bt := &s.tuning.blocks
	t := f32(s.world_time)
	line := max(k * 0.04, 1.5)
	for b in s.room.blocks[:s.room.block_n] {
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
		case .Crumble:
			if b.gone {
				// Growing back: a faint outline filling in.
				g := 1 - clamp(b.t / max(bt.crumble_regrow, 0.01), 0, 1)
				if g > 0.5 {
					p := world_to_px(s, {rect.x, rect.y})
					fill_rect(r, p, Vec2{rect.w, rect.h} * k, {0.6, 0.5, 0.4, 0.25 * (g - 0.5) * 2})
				}
				continue
			}
			shake: Vec2
			if b.t > 0 do shake = {math.sin(t * 90) * 0.06, math.cos(t * 77) * 0.03}
			p := world_to_px(s, {rect.x, rect.y} + shake)
			size := Vec2{rect.w, rect.h} * k
			fill_rect(r, p, size, {0.55, 0.47, 0.38, 1})
			// Cracks.
			for i in 0 ..< int(rect.w) + 1 {
				x := p.x + (f32(i) + 0.35) * k
				if x > p.x + size.x - 2 do break
				thick_line(r, {x, p.y}, {x + k * 0.15, p.y + size.y * 0.6}, line, {0.25, 0.2, 0.15, 0.9})
			}
			fill_rect(r, p, {size.x, k * 0.06}, {0.75, 0.66, 0.55, 1})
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
		case .Ice:
			p := world_to_px(s, {rect.x, rect.y})
			size := Vec2{rect.w, rect.h} * k
			fill_rect(r, p, size, SOLID)
			fill_rect(r, p, {size.x, min(k * 0.4, size.y)}, ICE) // a sheet of ice on top
			fill_rect(r, p, {size.x, k * 0.07}, {1, 1, 1, 0.9})
			// Glints.
			for i in 0 ..< int(rect.w) {
				x := p.x + (f32(i) + 0.5 + 0.3 * math.sin(f32(i) * 1.7)) * k
				thick_line(r, {x, p.y + k * 0.28}, {x + k * 0.3, p.y + k * 0.16}, line, {1, 1, 1, 0.7})
			}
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
		fill_rect(r, p - sz * 0.5, {sz, sz}, BRICK)
	}
}
