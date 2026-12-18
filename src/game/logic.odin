package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
Level logic (the third batch of platform types): switches and what they
toggle, ghost blocks, one-way walls and the boss gate.

Channels are level-local: each switch drives one (Red, Green, Purple), and
toggle blocks and movers listen to one.

- Switch box (the "^" block: hit it from below): bonk it from below with a jump, or hit it
  like a breakable (a kick at it, N from below, S standing on it, a dash
  or thump into it), and its channel
  flips ON/OFF; the box shows which (red ON, blue OFF). Red blocks are
  there while it's ON, blue ones while it's OFF (the others are dashed
  outlines). It stays as you left it, also when you respawn.
- Button (a floor plate): step onto it and its channel is on for
  logic.button_time s, or its own time (standing on it doesn't keep it on; step off and on
  again to restart it); the blocks it brings flicker for the last
  logic.button_warn s, then go. Off again when you respawn.
- Thump plate: a heavy plate only a thump presses. Its channel is on for
  good (until you respawn): here it opens a door.
- A toggled block that comes back where you are waits until you're out of
  it (no shoving you out of the way).
- A mover can listen to a channel too: it only runs while that's on.
- Ghost blocks: there for on_frac of each cycle, gone for the rest, in a
  steady rhythm (each block its own offset: a wave across). They flicker
  for logic.ghost_warn s before they go, and fade in as they come.
- Hatch: a ghost block too fast to see (zone 1's Hang Tap lesson), drawn
  as two leaves. In a Hang Tap under it, lamps on the walls count you in
  (tick, tick, tick), the leaves part (pop), and the lamps drain while it's
  open. The Hang Tap sets its rhythm: it first opens logic.hatch_lock s
  into it. A launch while it looks open holds it open (logic.hatch_hold),
  so the window is what you see: without that, it shuts again in the
  first full-speed tick after the launch, 67 ms ahead of the picture.
- One-way wall: you pass through it one way (the arrows), it's a wall the
  other way (you can wall-jump on that side).
- Boss gate (Mega Man X): touch it from the front (west) and it slides up
  (logic.gate_open s); once you're through, it shuts behind you and stays
  shut (until you respawn before it).
*/

Channel :: enum u8 {
	None,
	Red,
	Green,
	Purple,
}

Gate_State :: enum u8 {
	Closed,
	Opening, // and open
	Closing,
	Locked,
}

// Is the channel on right now?
channel_on :: proc(s: ^State, c: Channel) -> bool {
	if c == .None do return true
	return s.room.channel[c]
}

add_switch :: proc(r: ^Room, rect: Rect, c: Channel) {
	add_block(r, .Switch, rect)
	if r.block_n > 0 do r.blocks[r.block_n - 1].chan, r.blocks[r.block_n - 1].t = c, 99
}

// A row (or column) of 1 u toggle tiles filling rect: there while channel
// c is want.
add_toggles :: proc(r: ^Room, rect: Rect, c: Channel, want: bool) {
	for y := rect.y; y < rect.y + rect.h - 0.01; y += 1 {
		for x := rect.x; x < rect.x + rect.w - 0.01; x += 1 {
			add_block(r, .Toggle, {x, y, min(1, rect.x + rect.w - x), min(1, rect.y + rect.h - y)})
			if r.block_n > 0 {
				k := &r.blocks[r.block_n - 1]
				k.chan, k.want = c, want
				k.gone = want // every channel starts off
			}
		}
	}
}

// hold: a button's time on, s (0 = logic.button_time).
add_plate :: proc(r: ^Room, kind: Block_Kind, rect: Rect, c: Channel, hold: f32 = 0) {
	add_block(r, kind, rect)
	if r.block_n > 0 {
		k := &r.blocks[r.block_n - 1]
		k.chan, k.home, k.hold = c, rect, hold
	}
}

add_ghost :: proc(r: ^Room, rect: Rect, cycle, on_frac, offset: f32) {
	add_block(r, .Ghost, rect)
	if r.block_n > 0 {
		k := &r.blocks[r.block_n - 1]
		k.mover.period, k.mover.phase, k.on_frac = cycle, offset, on_frac
		k.flash = 99
	}
}

// dir: the way you can pass (+1 east, -1 west).
add_one_way :: proc(r: ^Room, rect: Rect, dir: f32) {
	add_block(r, .One_Way, rect)
	if r.block_n > 0 do r.blocks[r.block_n - 1].pass = dir
}

add_gate :: proc(r: ^Room, rect: Rect) {
	add_block(r, .Gate, rect)
	if r.block_n > 0 do r.blocks[r.block_n - 1].home = rect
}

// Does the ball (at pos, moving vel) pass through this block right now?
// Top-only blocks from below or rising; one-way walls from their open side.
passes :: proc(s: ^State, block: int, pos, vel: Vec2, drop: bool) -> bool {
	if block < 0 do return false
	k := &s.room.blocks[block]
	if top_only(s, block) do return drop || pos.y >= k.rect.y || vel.y < 0
	if k.kind == .One_Way {
		// Solid only to a ball wholly on its closed side.
		if k.pass > 0 do return pos.x < k.rect.x + k.rect.w
		return pos.x > k.rect.x
	}
	return false
}

// A switch box hit (hit_block): its channel flips.
hit_switch :: proc(s: ^State, k: ^Block) {
	if k.t < s.tuning.logic.switch_cd do return // one hit, one flip
	k.t = 0
	s.room.channel[k.chan] = !s.room.channel[k.chan]
	look_impact(&s.look, {0, -1}, 10, s.tuning.look)
	buzz(s, .Switch)
	note_input(s, "switch: %v %s", k.chan, s.room.channel[k.chan] ? "ON" : "OFF")
}

// A plate under the ball (block_contacts): a button presses at a touch, a
// thump plate only under a thump.
press_plate :: proc(s: ^State, k: ^Block) {
	lt := &s.tuning.logic
	switch k.kind {
	case .Button:
		// Pressed by stepping onto it (standing there doesn't keep it on).
		fresh := k.gone_t > 0.1
		k.gone_t = 0
		if !fresh do return
		s.room.channel[k.chan] = true
		s.room.channel_len[k.chan] = k.hold > 0 ? k.hold : lt.button_time
		s.room.channel_t[k.chan] = s.room.channel_len[k.chan]
		k.t = 0
		buzz(s, .Button)
		note_input(s, "button: %v on", k.chan)
	case .Plate:
		if !s.ball.thump || s.room.channel[k.chan] do return
		s.room.channel[k.chan] = true
		s.room.channel_t[k.chan] = 0 // for good
		k.t = 0
		look_impact(&s.look, {0, -1}, 30, s.tuning.look)
		buzz(s, .Plate)
		note_input(s, "thump plate: %v on", k.chan)
	case .Breakable, .Strong, .Slick, .Crystal, .Crumble, .Cloud, .Storm, .Spring, .Kicker, .Ice, .Mover, .Belt, .Raft, .Switch, .Toggle, .Ghost, .One_Way, .Gate:
	}
}

// After a respawn: buttons and thump plates off, gates shut (switch boxes
// stay as you left them).
reset_logic :: proc(s: ^State) {
	r := &s.room
	r.channel[.Green], r.channel[.Purple] = false, false
	r.channel_t = {}
	for &k in r.blocks[:r.block_n] do if k.kind == .Gate {
		k.gate, k.at, k.rect = .Closed, 0, k.home
	}
	logic_tick(s, 0)
}

// Timers, toggles, ghosts and gates, one (world) tick.
logic_tick :: proc(s: ^State, dt: f32) {
	r := &s.room
	lt := &s.tuning.logic
	t := f32(s.world_time)
	b := &s.ball
	rad := ball_radius(s)
	for c in Channel do if r.channel_t[c] > 0 {
		r.channel_t[c] -= dt
		if r.channel_t[c] <= 0 {
			r.channel_t[c] = 0
			r.channel[c] = false
		}
	}
	changed := false
	for &k in r.blocks[:r.block_n] {
		#partial switch k.kind {
		case .Switch, .Button, .Plate:
			k.t += dt
			k.gone_t += dt // (Button: s since you were on it)
		case .Toggle:
			k.gone_t += dt // (its fade in)
			want := r.channel[k.chan] == k.want
			if want == !k.gone do continue
			if want && circle_hits_rect(b.pos, rad, k.rect) do continue // waits till you're out
			k.gone = !want
			k.gone_t = 0
			changed = true
		case .Ghost:
			k.gone_t += dt
			k.t = max(k.t - dt, 0) // (a hatch: s it's held open for a launch)
			want := ghost_frac(k, t) < k.on_frac
			if is_hatch(k) {
				hatch_cue(s, &k, t)
				hatch_bonk(s, &k, dt)
			}
			if want == !k.gone do continue
			if want && (k.t > 0 || (is_hatch(k) ? hatch_in(s, k) : circle_hits_rect(b.pos, rad, k.rect))) do continue
			k.gone = !want
			k.gone_t = 0
			changed = true
		case .Gate:
			before := k.rect
			switch k.gate {
			case .Closed, .Locked:
			case .Opening:
				k.at = min(k.at + dt / max(lt.gate_open, 0.01), 1)
				if k.at >= 1 && b.pos.x > k.home.x + k.home.w + rad + 0.1 do k.gate = .Closing
			case .Closing:
				k.at = max(k.at - dt / max(lt.gate_open, 0.01), 0)
				if k.at <= 0 {
					k.gate = .Locked
					buzz(s, .Gate_Locks)
				}
			}
			k.rect.y = k.home.y - k.home.h * k.at
			k.rect.h = k.home.h * (1 - k.at) + 0.001
			if k.rect != before do changed = true
		}
	}
	if changed do refresh_live(r)
}

// A hatch: a ghost block too fast to see (only a Hang Tap's slow-mo reads it).
is_hatch :: proc(k: Block) -> bool {return k.kind == .Ghost && k.mover.period < GHOST_FAST}

HATCH_REACH :: 3 // u: Squishy this far under a hatch (and across its mouth) is "under it"
HATCH_HOLD :: 0.15 // s (world) a launch holds it open: you're in long before

// Squishy in its mouth (his middle past its bottom edge), not just touching
// it from below: it can't shut on him. (Touching from below, it shuts and
// he's a ball under a ceiling.)
hatch_in :: proc(s: ^State, k: Block) -> bool {
	b := s.ball.pos
	return circle_hits_rect(b, ball_radius(s), k.rect) && b.y < k.rect.y + k.rect.h + 0.1
}

hatch_under :: proc(s: ^State, k: Block) -> bool {
	b := s.ball.pos
	below := b.y - (k.rect.y + k.rect.h)
	return b.x >= k.rect.x && b.x <= k.rect.x + k.rect.w && below >= 0 && below <= HATCH_REACH
}

// Its count: 0 till a quarter of the way through its shut time, then 1, 2,
// 3 lamps lit; 4 open.
hatch_stage :: proc(k: Block, t: f32) -> u8 {
	f := ghost_frac(k, t)
	if f >= k.on_frac do return 4
	return u8(clamp(int(f / max(k.on_frac, 0.01) * 4), 0, 3))
}

// Its sounds (and haptic ticks): only in a Hang Tap under it, the one time
// you can follow it.
hatch_cue :: proc(s: ^State, k: ^Block, t: f32) {
	st: u8 = 0
	if world_scale(s) < 0.5 && hatch_under(s, k^) do st = hatch_stage(k^, t)
	if st == k.stage do return
	if st >= 1 && st <= 3 && st > k.stage do buzz(s, .Hatch_Tick, f32(st) / 3)
	if st == 4 && k.stage != 0 do buzz(s, .Hatch_Open)
	k.stage = st
}

// Bonked from below while it's shut (rising, then stopped at its seam):
// the seam ripples, the leaves flex, a puff of air, a thwup.
hatch_bonk :: proc(s: ^State, k: ^Block, dt: f32) {
	b := &s.ball
	k.flash += dt
	top := b.pos.y - ball_radius(s)
	under := b.pos.x >= k.rect.x && b.pos.x <= k.rect.x + k.rect.w && abs(top - (k.rect.y + k.rect.h)) < 0.3
	if !k.gone && under && k.seen_vy < -3 && b.vel.y > -0.5 && k.flash > 0.25 {
		k.flash = 0
		k.bonk_at = {b.pos.x, k.rect.y + k.rect.h}
		buzz(s, .Hatch_Bonk, clamp(-k.seen_vy / 20, 0.3, 1))
	}
	k.seen_vy = b.vel.y
}

// A Hang Tap under a hatch: it shuts, and opens logic.hatch_lock s (real)
// in, every time (a rhythm you can learn, not a random wait).
hatch_lock :: proc(s: ^State) {
	lock := s.tuning.logic.hatch_lock
	if lock <= 0 do return
	for &k in s.room.blocks[:s.room.block_n] do if is_hatch(k) && hatch_under(s, k) {
		at := f32(s.world_time) + lock * s.tuning.kick.hang_scale
		ph := k.on_frac - at / max(k.mover.period, 0.1)
		k.mover.phase = ph - math.floor(ph)
		k.stage = 0
		if k.gone && ghost_frac(k, f32(s.world_time)) < k.on_frac && !hatch_in(s, k) {
			k.gone, k.gone_t = false, 0 // (shut, now)
			refresh_live(&s.room)
		}
	}
}

// A launch under a hatch that looks open: it stays open till you're in it
// (and then while you are), so what you see is the window.
hatch_hold :: proc(s: ^State) {
	if !s.tuning.logic.hatch_hold do return
	for &k in s.room.blocks[:s.room.block_n] do if is_hatch(k) && k.gone && hatch_under(s, k) do k.t = HATCH_HOLD
}

// A ball touching a gate from the front opens it.
touch_gate :: proc(s: ^State, k: ^Block, c: Contact) {
	if k.gate != .Closed || c.normal.x > -0.6 do return
	k.gate = .Opening
	buzz(s, .Gate_Opens)
	note_input(s, "gate: opens")
}

CHANNEL_COL := [Channel][4]f32{
	.None   = {0.8, 0.8, 0.8, 1},
	.Red    = {0.9, 0.25, 0.3, 1},
	.Green  = {0.3, 0.85, 0.45, 1},
	.Purple = {0.65, 0.4, 0.95, 1},
}
OFF_BLUE :: [4]f32{0.3, 0.5, 0.95, 1}

// The colour of a toggle block (red ones listen for ON; their partners,
// there while it's OFF, are blue).
toggle_col :: proc(k: Block) -> [4]f32 {
	if k.chan == .Red && !k.want do return OFF_BLUE
	return CHANNEL_COL[k.chan]
}

draw_logic :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	line := thin_line(s)
	t := f32(s.world_time)
	lt := &s.tuning.logic
	for b in s.room.blocks[:s.room.block_n] {
		p := world_to_px(s, {b.rect.x, b.rect.y})
		size := Vec2{b.rect.w, b.rect.h} * k
		#partial switch b.kind {
		case .Switch:
			on := s.room.channel[b.chan]
			col := on ? CHANNEL_COL[b.chan] : OFF_BLUE
			bump := clamp(1 - b.t / 0.15, 0, 1) * k * 0.15
			p.y -= bump
			fill_rect(r, p, size, col)
			fill_rect(r, p, {size.x, k * 0.1}, {1, 1, 1, 0.5})
			fill_rect(r, p + {0, size.y - k * 0.1}, {size.x, k * 0.1}, {0, 0, 0, 0.3})
			// "^": hit it from below.
			tip := p + {size.x * 0.5, size.y * 0.22}
			thick_line(r, tip + {-size.x * 0.3, size.y * 0.42}, tip, size.x * 0.16, {1, 1, 1, 1})
			thick_line(r, tip, tip + {size.x * 0.3, size.y * 0.42}, size.x * 0.16, {1, 1, 1, 1})
			disc_fill(r, tip, size.x * 0.08, {1, 1, 1, 1})
		case .Toggle:
			col := toggle_col(b)
			if b.gone {
				// Where it'll be: a dashed outline, a block thick when
				// pixelated (thin_line), and a faint fill so it reads.
				fill_rect(r, p, size, {col.r, col.g, col.b, 0.1})
				dashed_rect(r, p, size, {col.r, col.g, col.b, 0.6}, line)
				continue
			}
			a: f32 = 1
			// A button's blocks flicker before they go.
			left := s.room.channel_t[b.chan]
			if b.chan == .Green && left > 0 && left < lt.button_warn && math.mod(t * 10, 1) < 0.4 do a = 0.35
			fade := clamp(b.gone_t / 0.15, 0, 1)
			fill_rect(r, p, size, {col.r * 0.8, col.g * 0.8, col.b * 0.8, a * fade})
			fill_rect(r, p, {size.x, k * 0.1}, {1, 1, 1, 0.45 * a * fade})
			fill_rect(r, p + {k * 0.12, k * 0.12}, size - k * 0.24, {col.r, col.g, col.b, a * fade})
		case .Button, .Plate:
			on := s.room.channel[b.chan]
			col := CHANNEL_COL[b.chan]
			h := on ? size.y * 0.4 : size.y
			base := p + {0, size.y - h}
			if b.kind == .Plate {
				// Heavy steel with a down arrow: thump it.
				fill_rect(r, base - {k * 0.1, 0}, {size.x + k * 0.2, h}, {0.55, 0.57, 0.62, 1})
				fill_rect(r, base, {size.x, max(k * 0.12, 4)}, col)
				if !on {
					c := p + {size.x * 0.5, -k * 0.7}
					thick_line(r, c + {0, -k * 0.35}, c, line * 1.5, {col.r, col.g, col.b, 0.7})
					thick_line(r, c, c + {-k * 0.2, -k * 0.2}, line * 1.5, {col.r, col.g, col.b, 0.7})
					thick_line(r, c, c + {k * 0.2, -k * 0.2}, line * 1.5, {col.r, col.g, col.b, 0.7})
				}
			} else {
				fill_rect(r, base, {size.x, h}, col)
				fill_rect(r, base, {size.x, max(k * 0.05, 1.5)}, {1, 1, 1, 0.6})
				// The time left, as a bar shrinking over it.
				if left := s.room.channel_t[b.chan]; left > 0 {
					fill_rect(r, p + {0, -k * 0.3}, {size.x * left / max(s.room.channel_len[b.chan], 0.01), k * 0.1}, {col.r, col.g, col.b, 0.8})
				}
			}
		case .Ghost:
			col := [4]f32{0.75, 0.95, 1, 1}
			if is_hatch(b) {
				draw_hatch(r, s, b, p, size)
				continue
			}
			if b.gone {
				dashed_rect(r, p, size, {col.r, col.g, col.b, 0.25}, line)
				continue
			}
			a := clamp(b.gone_t / 0.25, 0, 1) // fades in
			left := (b.on_frac - ghost_frac(b, t)) * b.mover.period
			if left < lt.ghost_warn && math.mod(t * 12, 1) < 0.5 do a *= 0.3 // about to go
			fill_rect(r, p, size, {col.r, col.g, col.b, 0.55 * a})
			fill_rect(r, p, {size.x, k * 0.1}, {1, 1, 1, 0.8 * a})
			dashed_rect(r, p, size, {1, 1, 1, 0.7 * a}, line)
		case .One_Way:
			// Glassy, with chevrons pointing the way you can go: they stay
			// put, and glow in a slow pulse.
			fill_rect(r, p, size, {0.5, 0.8, 0.9, 0.18})
			fill_rect(r, b.pass > 0 ? p + {size.x - line, 0} : p, {line, size.y}, {0.6, 0.9, 1, 0.8})
			SP :: 1.2
			pulse := 0.5 + 0.5 * math.sin(t * 3)
			for y := f32(SP * 0.5); y < b.rect.h; y += SP {
				c := world_to_px(s, {b.rect.x + b.rect.w * 0.5, b.rect.y + y})
				d := b.pass * k * 0.25
				soft_ellipse(r, c, {k * 0.45, 0}, {0, k * 0.45}, {0.6, 0.95, 1, 0.12 + 0.25 * pulse}, {0.6, 0.95, 1, 0})
				col := [4]f32{0.6 + 0.4 * pulse, 0.9 + 0.1 * pulse, 1, 0.55 + 0.45 * pulse}
				thick_line(r, c + {-d * 0.6, -k * 0.25}, c + {d * 0.6, 0}, line, col)
				thick_line(r, c + {d * 0.6, 0}, c + {-d * 0.6, k * 0.25}, line, col)
			}
		case .Gate:
			// Its light, on the wall over it: green while you're free to go
			// through, red once it's locked behind you.
			led := world_to_px(s, {b.home.x + b.home.w * 0.5, b.home.y - 0.7})
			lc := b.gate == .Locked ? [4]f32{1, 0.25, 0.2, 1} : [4]f32{0.3, 1, 0.45, 1}
			pulse := 0.8 + 0.2 * math.sin(t * 4)
			disc_fill(r, led, k * 0.5, {lc.r, lc.g, lc.b, 0.18 * pulse})
			disc_fill(r, led, k * 0.28, {lc.r, lc.g, lc.b, 0.35 * pulse})
			disc_fill(r, led, k * 0.15, lc)
			disc_fill(r, led - {k * 0.04, k * 0.04}, k * 0.05, {1, 1, 1, 0.8})
			if b.at >= 0.999 do continue
			// A shutter: dark steel slats, yellow-black edge at the bottom.
			fill_rect(r, p, size, {0.3, 0.32, 0.38, 1})
			for y := f32(0.5); y < b.rect.h; y += 0.6 {
				fill_rect(r, world_to_px(s, {b.rect.x, b.rect.y + b.rect.h - y}), {size.x, max(k * 0.05, 1.5)}, {0.18, 0.19, 0.23, 1})
			}
			edge := world_to_px(s, {b.rect.x, b.rect.y + b.rect.h - 0.25})
			for x := f32(0); x < b.rect.w; x += 0.5 {
				col := int(x * 2) % 2 == 0 ? [4]f32{0.95, 0.8, 0.2, 1} : [4]f32{0.1, 0.1, 0.1, 1}
				fill_rect(r, edge + {x * k, 0}, {min(0.5, b.rect.w - x) * k, k * 0.25}, col)
			}
		}
	}
}

// The hatch: two leaves across the shaft. Too fast to read in real time,
// so it's a blur of leaves with bars racing down it; in a Hang Tap's
// slow-mo the leaves tremble, part (they're mostly apart just before it's
// open: their motion is the warning), stay open, and snap shut. Lamps on
// the walls beside it count you in, 3, 2, 1, amber, then drain green while
// it's open: set in the stone behind the waterfall, their light shows
// through and runs down the water.
HATCH_LEAF :: [4]f32{0.3, 0.56, 0.26, 1}
HATCH_LEAF_DARK :: [4]f32{0.2, 0.4, 0.19, 1}
HATCH_VEIN :: [4]f32{0.45, 0.7, 0.36, 1}
HATCH_LIP :: [4]f32{0.73, 0.89, 0.48, 1}
HATCH_AMBER :: [4]f32{1, 0.78, 0.35, 1}
HATCH_GREEN :: [4]f32{0.45, 0.9, 0.55, 1}

// How far apart its leaves are (0 shut, 1 open) at f in its cycle.
hatch_open :: proc(f, on: f32) -> f32 {
	a, b := on * 0.667, on * 0.967 // they start to part, and are mostly apart
	switch {
	case f < a:
		return 0
	case f < b:
		q := (f - a) / (b - a)
		return 0.85 * q * q
	case f < on:
		return 0.85 + 0.15 * (f - b) / (on - b)
	case f < 0.95:
		return 1
	}
	return clamp(1 - (f - 0.95) / 0.05, 0, 1)
}

// Its push (0..1): the leaves slapping shut and shoving the air down,
// swelling through its shut time, nothing while it's open. Its hum, its
// seam's bob and its air ripples all follow it.
hatch_push :: proc(f, on: f32) -> f32 {
	if f >= on do return 0
	q := math.sin(math.PI * f / max(on, 0.01))
	return q * q
}

draw_hatch :: proc(r: ^sdl.Renderer, s: ^State, b: Block, p, size: Vec2) {
	k := px_per_u(s)
	t := f32(s.world_time)
	slow := world_scale(s) < 0.5
	f := ghost_frac(b, t)
	// Held open for a launch (or with you in it): wide open, whatever the clock says.
	held := b.gone && (b.t > 0 || hatch_in(s, b))
	o: f32 = 1
	if !held do o = slow ? hatch_open(f, b.on_frac) : 0
	push: f32 = held ? 0 : hatch_push(f, b.on_frac)
	bottom := p.y + size.y
	// Sky light falling through the gap.
	if (slow || held) && o > 0.05 {
		gap := size.x * o
		lp := Vec2{p.x + (size.x - gap) * 0.5, p.y}
		fill_rect(r, lp, {gap, size.y + k * 2.5}, {1, 0.97, 0.8, 0.12 * o})
		fill_rect(r, lp + {gap * 0.3, 0}, {gap * 0.4, size.y + k * 3}, {1, 0.97, 0.8, 0.1 * o})
	}
	if !slow && !held {
		// The blur: leaves flapping too fast to see, a few see-through
		// ghosts of them at different openings (a fan's blades).
		fill_rect(r, p, size, {HATCH_LEAF.r, HATCH_LEAF.g, HATCH_LEAF.b, 0.22})
		for g in ([3]f32{0, 0.4, 0.75}) do draw_hatch_leaves(r, s, b, p, size, g, 0.3, 0)
	} else if o < 1 {
		// Trembling, just before they part.
		shake: f32 = 0
		if f > b.on_frac * 0.47 && f < b.on_frac * 0.667 do shake = (math.mod(f32(s.frame_time) * 22, 1) < 0.5 ? 1 : -1) * k * 0.08
		draw_hatch_leaves(r, s, b, p, size, o, 1, shake)
	}
	if o < 1 {
		// The seam: see-through, bobbing down with each push.
		bob := k * 0.15 * push
		bright := 0.3 + 0.4 * push
		bonk := clamp(1 - b.flash / 0.35, 0, 1)
		bright = max(bright, bonk)
		segs := 10
		for i in 0 ..< segs {
			x := p.x + size.x * f32(i) / f32(segs)
			wave := bonk * k * 0.18 * math.sin(f32(i) * 1.3 - b.flash * 40) // a bonk ripples along it
			fill_rect(r, {x, bottom - k * 0.08 + bob + wave}, {size.x / f32(segs) + 1, k * 0.16}, {HATCH_LIP.r, HATCH_LIP.g, HATCH_LIP.b, bright})
		}
		// Air shoved down: ripples (one a push, each fading over 3) and pollen.
		rate := 1 / max(b.mover.period, 0.1)
		cyc := t * rate + b.mover.phase
		for j in 0 ..< 3 {
			age := math.mod(cyc - b.on_frac * 0.5, 1) + f32(j) // cycles since its push
			fade := (1 - age / 3) * (slow ? 0.7 : 0.45)
			if fade <= 0 do continue
			y := bottom + k * (0.2 + age * 0.55)
			w := size.x * (0.9 + age * 0.15)
			cx := p.x + size.x * 0.5
			sag := k * (0.1 + age * 0.08) // bowed down in the middle
			col := [4]f32{0.85, 1, 0.75, fade}
			lw := max(thin_line(s), k * 0.05)
			thick_line(r, {cx - w * 0.5, y}, {cx - w * 0.2, y + sag}, lw, col)
			thick_line(r, {cx - w * 0.2, y + sag}, {cx + w * 0.2, y + sag}, lw, col)
			thick_line(r, {cx + w * 0.2, y + sag}, {cx + w * 0.5, y}, lw, col)
		}
		for i in 0 ..< 7 {
			sp := 0.35 + 0.25 * spark_rand(i * 5 + 1) // (in its own cycles)
			ph := math.mod(cyc * sp * 0.4 + spark_rand(i * 5), 1)
			x := p.x + size.x * (0.1 + 0.8 * spark_rand(i * 5 + 2)) + k * 0.2 * math.sin(ph * 9 + f32(i))
			y := bottom + k * (0.15 + ph * 2.8)
			disc_fill(r, {x, y}, k * 0.05, {1, 0.95, 0.6, 0.8 * (1 - ph)})
		}
		// A bonk: a puff of air knocked down off it.
		if bonk > 0 {
			c := world_to_px(s, b.bonk_at)
			rad := k * (0.3 + 1.2 * (1 - bonk))
			for i in 0 ..< 6 {
				a := math.PI * (0.15 + 0.7 * f32(i) / 5) // a fan, downward
				q := c + {math.cos(a), math.sin(a)} * rad
				disc_fill(r, q, k * 0.08 * (0.5 + bonk), {0.9, 1, 0.8, 0.8 * bonk})
			}
		}
	}
	draw_hatch_lamps(r, s, b, f, slow || held, push)
}

// Its two leaves, o apart (0 shut, 1 open), at alpha a.
draw_hatch_leaves :: proc(r: ^sdl.Renderer, s: ^State, b: Block, p, size: Vec2, o, a: f32, shake: f32) {
	k := px_per_u(s)
	al :: proc(c: [4]f32, a: f32) -> [4]f32 {return {c.r, c.g, c.b, c.a * a}}
	half := size.x * 0.5 * (1 - o)
	if half <= 0 do return
	// A bonk flexes them up a little.
	flex := clamp(1 - b.flash / 0.25, 0, 1) * k * 0.2
	h := size.y - flex
	for side in ([2]f32{-1, 1}) {
		x := side < 0 ? p.x : p.x + size.x - half
		fill_rect(r, {x, p.y}, {half, h}, al(HATCH_LEAF, a))
		fill_rect(r, {side < 0 ? x : x + half - k * 0.2, p.y}, {min(k * 0.2, half), h}, al(HATCH_LEAF_DARK, a)) // the root, at the wall
		// Veins: short rising strokes toward the lip.
		inner := side < 0 ? x + half : x
		for y := k * 0.6; y < h - k * 0.3; y += k * 0.9 {
			l := min(k * 0.8, half - k * 0.25)
			if l <= 0 do break
			thick_line(r, {inner - side * k * 0.25, p.y + y}, {inner - side * (k * 0.25 + l), p.y + y + l * 0.5}, max(thin_line(s), k * 0.06), al(HATCH_VEIN, a))
		}
		// The lip: pale, rounded at the bottom.
		lip := Vec2{(side < 0 ? inner - k * 0.2 : inner) + shake, p.y + k * 0.15}
		fill_rect(r, lip, {k * 0.2, h - k * 0.5}, al(HATCH_LIP, a))
		disc_fill(r, lip + {k * 0.1, h - k * 0.4}, k * 0.14, al(HATCH_LIP, a))
		fill_rect(r, {x, p.y + h - k * 0.15}, {half, k * 0.15}, al(HATCH_LEAF_DARK, a))
	}
}

draw_hatch_lamps :: proc(r: ^sdl.Renderer, s: ^State, b: Block, f: f32, live: bool, push: f32) {
	k := px_per_u(s)
	t := f32(s.world_time)
	SHEET :: 0.15 // (the waterfall's: draw_waterfall)
	bottom := b.rect.y + b.rect.h
	for side in ([2]f32{-1, 1}) {
		wx := side < 0 ? b.rect.x - 0.5 : b.rect.x + b.rect.w + 0.5
		wall := false
		for q in s.room.live[:s.room.live_n] do if wx > q.x && wx < q.x + q.w && bottom - 1 > q.y && bottom - 1 < q.y + q.h {
			wall = true
			break
		}
		if !wall do continue
		for i in 0 ..< 3 {
			c := world_to_px(s, {wx, bottom - 0.5 - f32(i) * 0.9})
			col: [4]f32
			lit := false
			if !live {
				// Standing by (too fast to count): a dim amber, breathing with its push.
				disc_fill(r, c, k * 0.3, {HATCH_AMBER.r, HATCH_AMBER.g, HATCH_AMBER.b, 0.15 + 0.2 * push})
				disc_fill(r, c, k * 0.18, {HATCH_AMBER.r * 0.7, HATCH_AMBER.g * 0.6, HATCH_AMBER.b * 0.5, 0.6})
				continue
			}
			if f < b.on_frac {
				lit = int(f / max(b.on_frac, 0.01) * 4) > i
				col = HATCH_AMBER
			} else {
				lit = 1 - (f - b.on_frac) / max(1 - b.on_frac, 0.01) > f32(i) / 3
				col = HATCH_GREEN
			}
			if !lit {
				disc_fill(r, c, k * 0.2, {0.1, 0.18, 0.27, 0.55})
				continue
			}
			// Its light, carried down the falls.
			for j in 0 ..< 6 {
				a := 0.4 * (1 - f32(j) / 6)
				fill_rect(r, {c.x - k * (0.5 + SHEET), c.y + k * (0.2 + f32(j) * 0.2)}, {k * (1 + SHEET * 2), k * 0.2}, {col.r, col.g, col.b, a})
			}
			disc_fill(r, c, k * 0.4, {col.r, col.g, col.b, 0.4})
			disc_fill(r, c, k * 0.24, {col.r, col.g, col.b, 0.9})
			disc_fill(r, c, k * 0.1, {1, 0.98, 0.9, 1})
		}
		// Water still running over them.
		for i in 0 ..< 3 {
			x := wx - 0.3 + f32(i) * 0.3
			y := math.mod(t * (8 + f32(i)) + f32(i) * 0.7, 3.2)
			a := world_to_px(s, {x, bottom - 3 + y})
			thick_line(r, a, a + {0, k * 0.6}, max(thin_line(s), k * 0.05), {0.85, 0.95, 1, 0.6})
		}
	}
}

// Where a ghost block is in its cycle, 0 to 1 (there below on_frac).
GHOST_FAST :: 0.5 // s: a ghost with a cycle shorter than this is drawn as a blur (but true in slow-mo)

ghost_frac :: proc(k: Block, t: f32) -> f32 {
	f := math.mod(t / max(k.mover.period, 0.1) + k.mover.phase, 1)
	return f < 0 ? f + 1 : f
}

dashed_rect :: proc(r: ^sdl.Renderer, p, size: Vec2, col: [4]f32, w: f32) {
	dash := max(size.x, size.y) / 6
	for x := f32(0); x < size.x; x += dash * 2 {
		fill_rect(r, p + {x, 0}, {min(dash, size.x - x), w}, col)
		fill_rect(r, p + {x, size.y - w}, {min(dash, size.x - x), w}, col)
	}
	for y := f32(0); y < size.y; y += dash * 2 {
		fill_rect(r, p + {0, y}, {w, min(dash, size.y - y)}, col)
		fill_rect(r, p + {size.x - w, y}, {w, min(dash, size.y - y)}, col)
	}
}

_ :: linalg
