/*
The vertical slice's level: a finite run built by a seeded generator from
hand-made chunks (the plan: "Squishy vertical slice plan").

A chunk is a small room written here in Odin, in its own coordinates: x
from 0 to its width, y down with 0 = the floor where you come in (so the
floor where you leave is at `rise`: negative = higher). Every chunk starts
and ends with at least CHUNK_EDGE u of ground, so chunks join wherever they
meet. A chunk may be flipped left to right (a step up becomes a step down).

The generator (level_plan) picks chunks for a seed: the start, then the
zone's chunks on a difficulty curve (rising toward the checkpoint, a hard
one always followed by an easier one, never the same one twice running), a
checkpoint, more chunks, then the goal. The same seed always builds the
same level. Ground reaches down to the level's bottom; fall past it (a
pit) and you splat.

The LVL debug button builds a level from a new seed (and again, a new one).
RST rebuilds the same seed; LAB, H2O and WRP go back to the sandbox.
*/
package game

import "core:fmt"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

CHUNK_EDGE :: 3 // u of flat ground at both ends of every chunk
MAX_LEVEL_CHUNKS :: 32

// The zones (the plan: Meadow, Cliffs, Lake, Storm works). A chunk for
// .Any fits every zone.
Zone :: enum u8 {
	Any,
	Meadow,
	Cliffs,
	Lake,
	Storm,
}

Chunk_Kind :: enum u8 {
	Start,
	Plain, // the zone's chunks
	Checkpoint, // a breather with a post
	Goal,
	Intro, // a zone's first chunk, when it has one (the Cliffs: the disc pickup)
}

// Building a chunk: where it goes and which way round.
Chunk_Builder :: struct {
	s:      ^State,
	o:      Vec2, // the world point of the chunk's local (0, 0)
	w:      f32,
	rise:   f32, // the chunk's own rise (unflipped)
	flip:   bool,
	bottom: f32, // world y of the level's bottom: ground reaches down to it
}

Chunk :: struct {
	name:      string,
	kind:      Chunk_Kind,
	zone:      Zone,
	diff:      int, // 1 (easy) .. 5
	w:         f32,
	rise:      f32, // the exit floor's y (local; negative = higher than the entry)
	flippable: bool,
	climb:     f32, // u: the biggest step up it asks for (checked against the jump)
	gap:       f32, // u: the widest gap it asks you to jump (checked against the run)
	build:     proc(c: ^Chunk_Builder),
}

Placed_Chunk :: struct {
	chunk: int, // into CHUNKS
	x, y:  f32, // world: its left edge, and its entry floor
	flip:  bool,
}

Level :: struct {
	on:      bool,
	seed:    u32,
	placed:  [MAX_LEVEL_CHUNKS]Placed_Chunk,
	n:       int,
	goal:    Vec2, // the goal ring's foot
	done:    bool, // reached the goal
	time:    f32,  // s of the run (stops at the goal)
	prev_x:  f32,  // the ball's x last tick (crossing the ring)
	pass_speed: f32, // u/s through the ring
	done_at: f64, // frame_time the ring was gone through (the star burst)
	miss_at: f64, // frame_time of the last bounce off the ring's face
	fixed:   bool, // placed by hand (tests: one chunk between a start and a goal), not from the seed
	disc_at: Vec2, // the disc pickup (0: none in this level)
	has_disc: bool, // picked up: the wiggle makes the disc (until then, in a level, it doesn't)
	disc_got_at: f64, // frame_time it was picked up (the banner)
}

// Local to world, flip included.
cb_point :: proc(c: ^Chunk_Builder, p: Vec2) -> Vec2 {
	x, y := p.x, p.y
	if c.flip do x, y = c.w - x, y - c.rise
	return c.o + {x, y}
}

cb_rect :: proc(c: ^Chunk_Builder, r: Rect) -> Rect {
	a := cb_point(c, {r.x, r.y})
	if c.flip do a.x -= r.w
	return {a.x, a.y, r.w, r.h}
}

// Ground from x0 to x1 (local) with its top at y, reaching down to the
// level's bottom.
cb_ground :: proc(c: ^Chunk_Builder, x0, x1, top: f32) {
	r := cb_rect(c, {x0, top, x1 - x0, 1})
	r.h = c.bottom - r.y
	add_solid(&c.s.room, r)
}

cb_solid :: proc(c: ^Chunk_Builder, r: Rect) {add_solid(&c.s.room, cb_rect(c, r))}
cb_block :: proc(c: ^Chunk_Builder, kind: Block_Kind, r: Rect, hits := 0) {add_block(&c.s.room, kind, cb_rect(c, r), hits)}
cb_breakables :: proc(c: ^Chunk_Builder, r: Rect) {add_breakables(&c.s.room, cb_rect(c, r))}
cb_semi :: proc(c: ^Chunk_Builder, r: Rect) {add_semi(&c.s.room, cb_rect(c, r))}

// Floor spikes from x0, n tiles of 1 u, on the floor at y.
cb_spikes :: proc(c: ^Chunk_Builder, x0: f32, n: int, floor: f32) {
	add_spikes(&c.s.room, cb_rect(c, {x0, floor - 0.45, f32(n), 0.45}), {0, -1})
}

// A walker (Smoothie, or Spiky) standing on the floor at y, pacing x0..x1.
cb_enemy :: proc(c: ^Chunk_Builder, x, floor, x0, x1: f32, spiked := false) {
	p := cb_point(c, {x, floor - 0.55})
	a, b := cb_point(c, {x0, floor}).x, cb_point(c, {x1, floor}).x
	spawn_enemy(c.s, {pos = p, x0 = min(a, b), x1 = max(a, b), spiked = spiked})
}

// The chunks --------------------------------------------------------------

CHUNKS := [?]Chunk {
	{name = "start", kind = .Start, w = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		c.s.room.start = cb_point(c, {3, -0.5})
	}},
	{name = "checkpoint", kind = .Checkpoint, w = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		add_checkpoint(&c.s.room, cb_point(c, {7, 0}))
	}},
	{name = "goal", kind = .Goal, w = 18, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 18, 0)
		c.s.level.goal = cb_point(c, {11, 0})
	}},
	// A walk with a Smoothie pacing it.
	{name = "smoothie walk", kind = .Plain, diff = 1, w = 20, flippable = true, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 20, 0)
		cb_enemy(c, 12, 0, 7, 16)
	}},
	// A hill: up a step and down again.
	{name = "hill", kind = .Plain, diff = 1, w = 24, climb = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 8, 16, -2)
		cb_ground(c, 16, 24, 0)
	}},
	// One step up (flipped: one step down).
	{name = "step", kind = .Plain, diff = 1, w = 18, rise = -3, flippable = true, climb = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 8, 18, -3)
	}},
	// A small gap.
	{name = "small pit", kind = .Plain, diff = 1, w = 20, gap = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 11, 20, 0)
	}},
	// A big step: a full jump.
	{name = "big step", kind = .Plain, diff = 2, w = 18, rise = -4.5, flippable = true, climb = 4.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 9, 0)
		cb_ground(c, 9, 18, -4.5)
	}},
	// A wide gap: a running jump.
	{name = "wide pit", kind = .Plain, diff = 2, w = 22, gap = 6, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 14, 22, 0)
	}},
	// A strip of floor spikes to hop.
	{name = "spike strip", kind = .Plain, diff = 2, w = 20, flippable = true, gap = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 20, 0)
		cb_spikes(c, 8, 3, 0)
	}},
	// Floating steps up over a pit.
	{name = "floating stairs", kind = .Plain, diff = 3, w = 24, rise = -6, flippable = true, climb = 2.5, gap = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_solid(c, {6, -2.5, 4, 1})
		cb_solid(c, {12, -5, 4, 1})
		cb_ground(c, 18, 24, -6)
	}},
	// Semisolid stepping stones over a wide pit.
	{name = "semi bridge", kind = .Plain, diff = 3, w = 26, climb = 2.5, gap = 2.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 6, 0)
		cb_semi(c, {7.5, -2.5, 4, 0.35})
		cb_semi(c, {13.5, -2.5, 4, 0.35})
		cb_ground(c, 20, 26, 0)
	}},
	// A Smoothie on a block between two spike strips.
	{name = "spike moat", kind = .Plain, diff = 3, w = 22, flippable = true, climb = 2.5, gap = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 22, 0)
		cb_spikes(c, 6, 3, 0)
		cb_ground(c, 9, 13, -2.5)
		cb_enemy(c, 11, -2.5, 9.4, 12.6)
		cb_spikes(c, 13, 3, 0)
	}},

	// Zone 1, the Meadow ------------------------------------------------
	// A wall of breakable blocks: kick it, ram it, or jump it.
	{name = "breakable wall", kind = .Plain, zone = .Meadow, diff = 1, w = 20, flippable = true, climb = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 20, 0)
		cb_breakables(c, {10, -3, 1, 3})
	}},
	// Two Smoothies pacing a walk: stomp one and hop onto the next.
	{name = "smoothie pair", kind = .Plain, zone = .Meadow, diff = 2, w = 24, flippable = true, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 24, 0)
		cb_enemy(c, 9, 0, 7, 11.5)
		cb_enemy(c, 15.5, 0, 13.5, 18)
	}},
	// A Smoothie up on a mesa.
	{name = "smoothie mesa", kind = .Plain, zone = .Meadow, diff = 2, w = 22, flippable = true, climb = 2.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 22, 0)
		cb_ground(c, 8, 14, -2.5)
		cb_enemy(c, 11, -2.5, 8.6, 13.4)
	}},
	// A spring at the foot of a cliff too tall to jump: let it throw you up.
	{name = "spring ledge", kind = .Plain, zone = .Meadow, diff = 2, w = 20, rise = -8, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 13, 0)
		cb_block(c, .Spring, {10, -0.5, 2, 0.5})
		cb_ground(c, 13, 20, -8)
	}},
	// Clouds over a pit: keep moving, they poof if you stay.
	{name = "cloud steps", kind = .Plain, zone = .Meadow, diff = 2, w = 24, climb = 2.5, gap = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_block(c, .Cloud, {6.5, -1.5, 2.5, 0.5})
		cb_block(c, .Cloud, {10.75, -2.5, 2.5, 0.5})
		cb_block(c, .Cloud, {15, -1.5, 2.5, 0.5})
		cb_ground(c, 19, 24, 0)
	}},
	// Semisolids up to a higher meadow.
	{name = "semi climb", kind = .Plain, zone = .Meadow, diff = 2, w = 22, rise = -5, flippable = true, climb = 2.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 16, 0)
		cb_semi(c, {7, -2.5, 4, 0.35})
		cb_semi(c, {11, -5, 4, 0.35})
		cb_ground(c, 16, 22, -5)
	}},
	// A cliff too tall to jump, with a pillar beside it: wall-jump up the
	// shaft between them (or climb one wall with down-swipes). Zone 1's
	// wall glow and arrows show how.
	{name = "wall climb", kind = .Plain, zone = .Meadow, diff = 3, w = 22, rise = -9, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 16.5, 0)
		cb_solid(c, {12, -12, 1.5, 9.5})
		cb_ground(c, 16.5, 22, -9)
	}},
	// Cracked stone across a pit: it shakes and falls as you cross.
	{name = "crumble bridge", kind = .Plain, zone = .Meadow, diff = 3, w = 24, gap = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_block(c, .Crumble, {6, 0, 3, 0.5})
		cb_block(c, .Crumble, {10.5, 0, 3, 0.5})
		cb_block(c, .Crumble, {15, 0, 3, 0.5})
		cb_ground(c, 19, 24, 0)
	}},

	// Zone 2, the Cliffs: up, mostly ------------------------------------
	// The disc, on a stone at the zone's door (the zone's Intro).
	{name = "disc shrine", kind = .Intro, zone = .Cliffs, w = 16, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 16, 0)
		c.s.level.disc_at = cb_point(c, {8, -1.3}) // over its stone (drawn only: roll through it)
	}},
	// Two ledges up.
	{name = "ledge hop", kind = .Plain, zone = .Cliffs, diff = 1, w = 20, rise = -5, flippable = true, climb = 2.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 7, 0)
		cb_ground(c, 7, 14, -2.5)
		cb_ground(c, 14, 20, -5)
	}},
	// A spring, a ledge, another spring: up two cliffs.
	{name = "spring tower", kind = .Plain, zone = .Cliffs, diff = 2, w = 24, rise = -12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 10, 0)
		cb_block(c, .Spring, {7, -0.5, 2, 0.5})
		cb_ground(c, 10, 17, -6)
		cb_block(c, .Spring, {14, -6.5, 2, 0.5})
		cb_ground(c, 17, 24, -12)
	}},
	// A spring before a pit: it throws you up and over.
	{name = "spring gap", kind = .Plain, zone = .Cliffs, diff = 2, w = 24, rise = -3, flippable = true, gap = 7, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 9, 0)
		cb_block(c, .Spring, {6, -0.5, 2, 0.5})
		cb_ground(c, 16, 24, -3)
	}},
	// Clouds up a cliff face: don't stop on them.
	{name = "cloud ladder", kind = .Plain, zone = .Cliffs, diff = 2, w = 24, rise = -7.5, flippable = true, climb = 2.5, gap = 1.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_block(c, .Cloud, {6, -2.5, 3, 0.5})
		cb_block(c, .Cloud, {10.5, -5, 3, 0.5})
		cb_ground(c, 15, 24, -7.5)
	}},
	// An updraft up a cliff too tall for any jump: go disc in it and sail.
	{name = "updraft cliff", kind = .Plain, zone = .Cliffs, diff = 3, w = 22, rise = -13, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 13, 0)
		cb_ground(c, 13, 22, -13)
		r := cb_rect(c, {8, -17, 5, 17})
		add_wind(&c.s.room, {r, {0, -11}, 0}) // (no pull to its middle: steer out over the top)
	}},
	// A chimney: wall-jump up between a pillar and the cliff (no glow or
	// arrows here: the Meadow taught it).
	{name = "wall chimney", kind = .Plain, zone = .Cliffs, diff = 3, w = 22, rise = -12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 16.5, 0)
		cb_solid(c, {12, -15, 1.5, 12.5})
		cb_ground(c, 16.5, 22, -12)
	}},
	// Cracked stone steps up: they fall a moment after you land.
	{name = "crumble steps", kind = .Plain, zone = .Cliffs, diff = 3, w = 24, rise = -7.5, climb = 2.5, gap = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_block(c, .Crumble, {6.5, -2.5, 3, 0.5})
		cb_block(c, .Crumble, {11.5, -5, 3, 0.5})
		cb_ground(c, 17, 24, -7.5)
	}},
}

chunk_index :: proc(name: string) -> int {
	for c, i in CHUNKS do if c.name == name do return i
	return -1
}

// The generator ------------------------------------------------------------

// A small fast PRNG (xorshift32), so a seed means the same level everywhere.
Rng :: struct {
	x: u32,
}

rng_next :: proc(g: ^Rng) -> u32 {
	if g.x == 0 do g.x = 0x9E3779B9
	g.x ~= g.x << 13
	g.x ~= g.x >> 17
	g.x ~= g.x << 5
	return g.x
}

rng_int :: proc(g: ^Rng, n: int) -> int {return int(rng_next(g) % u32(max(n, 1)))}

LEVEL_PLAIN_PER_ZONE :: 4 // a zone's chunks, before its checkpoint (the last zone's: the goal)
LEVEL_FLOOR_SPAN :: 20 // u the floor may wander up or down from the start's
ZONE_WEIGHT :: 3 // a zone's own chunks are this much likelier than the generic ones
LEVEL_ZONES :: [?]Zone{.Meadow, .Cliffs} // in order (the Lake and the Storm works come with their chunks)

// The chunks for a seed, placed: the start at x 0 with its floor at y 0.
level_plan :: proc(seed: u32) -> (out: [MAX_LEVEL_CHUNKS]Placed_Chunk, n: int) {
	g := Rng{seed ~ 0xA5A5_1234}
	x, y: f32
	place :: proc(out: ^[MAX_LEVEL_CHUNKS]Placed_Chunk, n: ^int, i: int, flip: bool, x, y: ^f32) {
		c := CHUNKS[i]
		out[n^] = {i, x^, y^, flip}
		n^ += 1
		x^ += c.w
		y^ += flip ? -c.rise : c.rise
	}
	place(&out, &n, chunk_index("start"), false, &x, &y)
	last := -1
	prev_diff := 0
	for zone, zi in LEVEL_ZONES {
		// The zone's door (the Cliffs: the disc), then its chunks.
		for c, i in CHUNKS do if c.kind == .Intro && c.zone == zone {
			place(&out, &n, i, false, &x, &y)
			break
		}
		for k in 0 ..< LEVEL_PLAIN_PER_ZONE {
			// The curve: from 1 up toward 3 across each zone (each zone a
			// step harder than the last), but never two hard ones running.
			step := f32(k) / f32(LEVEL_PLAIN_PER_ZONE - 1)
			want := 1 + int(math.round(step * 2)) + zi
			if prev_diff >= 3 do want = min(want, 2)
			want = clamp(want, 1, 3)
			// The candidates: the zone's (or any zone's), the right
			// difficulty (or one easier), not the last one, and not taking
			// the floor out of its span.
			// The zone's own chunks count ZONE_WEIGHT times over (the
			// generic ones fill in).
			cands: [len(CHUNKS) * ZONE_WEIGHT]int
			cand_flip: [len(CHUNKS) * ZONE_WEIGHT]bool
			m := 0
			for c, i in CHUNKS {
				if c.kind != .Plain || i == last || c.diff > want || c.diff < want - 1 do continue
				if c.zone != .Any && c.zone != zone do continue
				flip := c.flippable && rng_int(&g, 2) == 1
				r := flip ? -c.rise : c.rise
				if abs(y + r) > LEVEL_FLOOR_SPAN {
					if !c.flippable do continue
					flip = !flip // the other way round keeps it in bounds
				}
				for _ in 0 ..< (c.zone == zone ? ZONE_WEIGHT : 1) {
					cands[m], cand_flip[m] = i, flip
					m += 1
				}
			}
			if m == 0 do continue
			j := rng_int(&g, m)
			place(&out, &n, cands[j], cand_flip[j], &x, &y)
			last, prev_diff = cands[j], CHUNKS[cands[j]].diff
		}
		place(&out, &n, chunk_index(zi == len(LEVEL_ZONES) - 1 ? "goal" : "checkpoint"), false, &x, &y)
		prev_diff = 0
	}
	return
}

build_level :: proc(s: ^State) {
	r := &s.room
	lv := &s.level
	r^ = {}
	if !lv.fixed do lv.placed, lv.n = level_plan(lv.seed)
	lv.done, lv.time, lv.pass_speed = false, 0, 0
	lv.disc_at = {}
	// The level's box: from above the highest floor to below the lowest.
	lo_y, hi_y: f32
	end_x: f32
	for p in lv.placed[:lv.n] {
		c := CHUNKS[p.chunk]
		exit := p.y + (p.flip ? -c.rise : c.rise)
		lo_y = min(lo_y, p.y, exit)
		hi_y = max(hi_y, p.y, exit)
		end_x = p.x + c.w
	}
	r.lo = {-2, lo_y - 26}
	bottom := hi_y + 12
	r.size = {end_x + 4, bottom - r.lo.y}
	// Walls at both ends.
	add_solid(r, {-2, r.lo.y, 2, r.size.y})
	add_solid(r, {end_x, r.lo.y, 2, r.size.y})
	for p in lv.placed[:lv.n] {
		c := CHUNKS[p.chunk]
		cb := Chunk_Builder{s = s, o = {p.x, p.y}, w = c.w, rise = c.rise, flip = p.flip, bottom = bottom}
		c.build(&cb)
	}
	// Zone 1 teaches wall jumps: the wall glow and climb/leap arrows, in
	// the Meadow's stretch only.
	r.wall_aids = true
	r.wall_aids_x1 = end_x
	for p in lv.placed[:lv.n] do if CHUNKS[p.chunk].zone != .Any && CHUNKS[p.chunk].zone != .Meadow {
		r.wall_aids_x1 = p.x
		break
	}
	r.warp, r.water_spawn, r.lab, r.lab2, r.lab3 = r.start, r.start, r.start, r.start, r.start
	merge_ground(r)
	refresh_live(r)
	lv.prev_x = r.start.x
}

// Ground pieces side by side at the same height become one (no seam to
// see, or to catch a roll).
merge_ground :: proc(r: ^Room) {
	for merged := true; merged; {
		merged = false
		outer: for i in 0 ..< r.solid_n {
			for j in 0 ..< r.solid_n {
				a, b := r.solids[i], r.solids[j]
				if i == j || abs(a.y - b.y) > 1e-3 || abs(a.h - b.h) > 1e-3 || abs(a.x + a.w - b.x) > 1e-3 do continue
				r.solids[i].w += b.w
				r.solids[j] = r.solids[r.solid_n - 1]
				r.solid_n -= 1
				merged = true
				break outer
			}
		}
	}
}

// A new seed from the old one and the clock.
level_new_seed :: proc(s: ^State) -> u32 {
	g := Rng{s.level.seed ~ u32(s.tick * 2654435761) ~ u32(s.frame_time * 1000)}
	v := rng_next(&g) % 100000 // short enough to read off the screen and type back
	return v == 0 ? 1 : v
}

// Into the level (or a new one), from the LVL button.
start_level :: proc(s: ^State, seed: u32) {
	stats := s.stats
	s.enemies = {}
	s.level.on, s.level.seed = true, seed
	s.level.has_disc = false // (picked up again on each run)
	build_room(s)
	s.life = {}
	reset_ball(s)
	s.stats = stats
	note_input(s, "level: seed %v (%v chunks)", seed, s.level.n)
}

// A level of the given chunks in a row (tests), from the start.
start_level_with :: proc(s: ^State, chunks: []int, flips: []bool) {
	lv := &s.level
	lv.n = 0
	x, y: f32
	for i, k in chunks {
		c := CHUNKS[i]
		lv.placed[lv.n] = {i, x, y, flips[k]}
		lv.n += 1
		x += c.w
		y += flips[k] ? -c.rise : c.rise
	}
	lv.fixed = true
	start_level(s, 0)
	lv.fixed = false
}

// Back to the sandbox, for LAB, H2O and WRP.
leave_level :: proc(s: ^State) {
	if !s.level.on do return
	s.level.on = false
	s.enemies = {}
	build_room(s)
	s.life = {}
}

GOAL_H :: 2.6 // u: the ring floats this high over its foot
GOAL_RING :: 1.0 // u: the ring's radius
GOAL_BOUNCE :: 6 // u/s at least, back off the ring's face
GOAL_EDGE_ON :: 0.45 // the ring counts as edge-on (you can go through) while its drawn width is under this

// How wide the turning ring looks (0 = edge-on, 1 = a full circle), on the
// world's clock (a Hang Tap slows it too).
goal_ring_width :: proc(s: ^State) -> f32 {
	return 0.95 * abs(math.cos(f32(s.world_time) * 1.6)) + 0.12
}

// The goal, the "Lollipop": a ring turning on a stem. Only going through
// the ring counts: cross its middle at its height while it's edge-on (it
// looks like a line, give or take). While it looks like a full circle you
// just pass it by; turn round and try again.
level_tick :: proc(s: ^State, dt: f32) {
	lv := &s.level
	if !lv.on || lv.done do return
	lv.time += dt
	x := s.ball.pos.x
	defer lv.prev_x = x
	if s.life.dying do return
	if lv.disc_at != {} && !lv.has_disc && linalg.length(s.ball.pos - lv.disc_at) < DISC_PICKUP_REACH + ball_radius(s) {
		lv.has_disc, lv.disc_got_at = true, s.frame_time
		look_impact(&s.look, {0, 1}, 10, s.tuning.look)
		buzz(s, .Checkpoint)
		note_input(s, "level: the DISC")
	}
	ring := lv.goal - {0, GOAL_H}
	crossed := (lv.prev_x - ring.x) * (x - ring.x) <= 0 && lv.prev_x != x
	inside := abs(s.ball.pos.y - ring.y) < GOAL_RING - ball_radius(s) * 0.3
	if crossed && inside && goal_ring_width(s) < GOAL_EDGE_ON {
		lv.done = true
		lv.done_at = s.frame_time
		lv.pass_speed = linalg.length(s.ball.vel)
		buzz(s, .Checkpoint)
		note_input(s, "level: GOAL in %.1f s, through at %.1f u/s", lv.time, lv.pass_speed)
	} else if crossed && inside {
		// Into the ring's face: it bounces you back (and you try again).
		b := &s.ball
		back := lv.prev_x < ring.x ? f32(-1) : 1
		b.pos.x = ring.x + back * 0.05
		b.vel = {back * max(abs(b.vel.x) * 0.5, GOAL_BOUNCE), min(b.vel.y, -GOAL_BOUNCE * 0.6)}
		b.grounded = false
		b.burst_t, b.dash_t = 0, 0
		lv.miss_at = s.frame_time
		look_impact(&s.look, {-back, 0}, 12, s.tuning.look)
		buzz(s, .Enemy_Bounce)
		note_input(s, "level: bounced off the ring")
		x = b.pos.x
	}
}

// A pit: below the level's bottom is a splat.
level_fell :: proc(s: ^State) -> bool {
	return s.level.on && s.ball.pos.y > s.room.lo.y + s.room.size.y + 1
}

// The goal: a tall stem with a ring floating over it that slowly turns
// (drawn as an ellipse that narrows and widens). Lit once reached.
draw_goal :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on do return
	k := px_per_u(s)
	foot := world_to_px(s, lv.goal)
	ring := world_to_px(s, lv.goal - {0, GOAL_H})
	col := lv.done ? [4]f32{1, 0.95, 0.55, 1} : [4]f32{0.55, 0.95, 1, 0.95}
	thick_line(r, foot, ring + {0, 1.0 * k}, 0.14 * k, {0.6, 0.65, 0.75, 0.8})
	soft_ellipse(r, ring, {1.4 * k, 0}, {0, 1.4 * k}, {col.r, col.g, col.b, 0.25}, {col.r, col.g, col.b, 0})
	wx := goal_ring_width(s)
	if !lv.done && wx < GOAL_EDGE_ON do col = {0.75, 1, 1, 1} // open: brighter
	if f32(s.frame_time - lv.miss_at) < 0.2 do col = {1, 1, 1, 1} // just bounced off: a flash
	N :: 32
	prev: Vec2
	for i in 0 ..= N {
		a := f32(i) / N * math.TAU
		p := ring + Vec2{math.cos(a) * wx, math.sin(a)} * GOAL_RING * k
		if i > 0 do thick_line(r, prev, p, max(0.14 * k, thin_line(s)), col)
		prev = p
	}
}

DISC_PICKUP_REACH :: 0.8 // u from the pickup's middle to Squishy's surface
DISC_BANNER :: 3.5 // s the "DISC" banner stays up

// The disc, in a level: only once its pickup is taken (a level without one
// has it from the start; so does the sandbox).
disc_unlocked :: proc(s: ^State) -> bool {
	lv := &s.level
	return !lv.on || lv.has_disc || lv.disc_at == {}
}

// The pickup: Squishy's own disc form, floating over its stone, turning
// like a coin, in his colours, with a soft glow. Its sign: a wiggle (the
// gesture that makes it) traced under it.
draw_disc_pickup :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || lv.disc_at == {} || lv.has_disc do return
	k := px_per_u(s)
	t := f32(s.world_time)
	c := world_to_px(s, lv.disc_at + {0, 0.15 * math.sin(t * 2.2)})
	lt := &s.tuning.look
	// Its stone: a low block under it (not solid).
	stone := world_to_px(s, lv.disc_at + {-0.9, 0.9})
	fill_rect(r, stone, {1.8 * k, 0.4 * k}, SOLID)
	fill_rect(r, stone, {1.8 * k, max(k * 0.08, 2)}, SOLID_TOP)
	soft_ellipse(r, c, {1.3 * k, 0}, {0, 1.3 * k}, {0.6, 0.85, 1, 0.22}, {0.6, 0.85, 1, 0})
	wx := max(abs(math.cos(t * 1.8)), 0.12)
	soft_ellipse(r, c, {0.75 * k * wx, 0}, {0, 0.22 * k}, lt.color_rim, lt.color_core)
	// The wiggle: a little zigzag under it, side to side.
	N :: 6
	prev: Vec2
	for i in 0 ..= N {
		x := (f32(i) / N - 0.5) * 1.2
		y: f32 = 0.55 + (i % 2 == 0 ? -0.08 : 0.08)
		p := world_to_px(s, lv.disc_at + {x, y})
		if i > 0 do thick_line(r, prev, p, max(0.06 * k, thin_line(s)), {0.7, 0.9, 1, 0.55 + 0.25 * math.sin(t * 5)})
		prev = p
	}
}

// Just picked up: what it is and how to use it (crisp, over the scene).
draw_disc_banner :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || !lv.has_disc || s.run.mode != .Play do return
	age := f32(s.frame_time - lv.disc_got_at)
	if age > DISC_BANNER do return
	a := clamp((DISC_BANNER - age) / 0.5, 0, 1)
	ts := text_scale(s) * 8
	y := s.screen.y * 0.28
	text_mid(r, s, s.screen.x * 0.5, y, "DISC!", 3, {0.75, 0.9, 1, a})
	text_mid(r, s, s.screen.x * 0.5, y + ts * 3.6, "WIGGLE IN THE AIR", 1.2, {1, 1, 1, a * 0.9})
}

// Through the ring: a burst of the Hang Tap's star from Squishy.
draw_goal_burst :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || !lv.done do return
	age := f32(s.frame_time - lv.done_at)
	T :: 0.6
	if age > T do return
	starburst(r, s, world_to_px(s, s.ball.pos), s.tuning.ball.radius * px_per_u(s), 1.5 * (1 - age / T))
}

// The run's line in the overlay, and the banner at the goal (crisp, over
// the pixelated scene).
draw_level_banner :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || !lv.done || s.run.mode != .Play do return
	// Until the end screen (frame.odin) comes up.
	text_mid(r, s, s.screen.x * 0.5, s.screen.y * 0.3, "GOAL!", 4, {1, 0.95, 0.55, 1})
}

_ :: linalg
