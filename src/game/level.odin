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

Seed 0 is the main run: the hand-built level (LEVEL_RUN), where every
zone's lessons come in a set order. Any other seed is a REMIX from the
generator, for replays and tests.

The LVL debug button builds a level from a new seed (and again, a new one).
RST rebuilds the same seed; LAB, H2O and WRP go back to the sandbox.
*/
package game

import "core:fmt"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

CHUNK_EDGE :: 3 // u of flat ground at both ends of every chunk
MAX_LEVEL_CHUNKS :: 64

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
	Intro, // a zone's first chunk, when it has one (the Cliffs: the disc pickup; the Lake: its shore)
	Outro, // a zone's last chunk, when it has one (the Lake: its far shore)
	Lesson, // the main run's own (a teach spot, a mid-zone post): never in a remix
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
	wet:       bool, // water at both ends, surface to LAKE_BED (a lake room: they join into one lake)
	deep:      f32, // its lowest ground (local y), if below both its floors (the level's bottom goes under it)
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
	time_up: bool, // ran out of logic.time_limit (frame_tick starts the run over)
	prev_x:  f32,  // the ball's x last tick (crossing the ring)
	pass_speed: f32, // u/s through the ring
	done_at: f64, // frame_time the first ring was gone through
	miss_at: f64, // frame_time of the last bounce off a ring's face
	ring_feet: [GOAL_RINGS]Vec2, // the three Lollipops' feet
	passed:  [GOAL_RINGS]bool, // gone through (while it was open)
	rings:   int, // how many
	pass_at: f64, // frame_time of the last one (its star burst)
	fixed:   bool, // placed by hand (tests: one chunk between a start and a goal), not from the seed
	disc_at: Vec2, // the disc pickup (0: none in this level)
	has_disc: bool, // picked up: the spread makes the disc (until then, in a level, it doesn't)
	disc_got_at: f64, // frame_time it was picked up (the banner)
	show: Show, // the disc's show, after the pickup (show.odin)
	// The Lollipops' race start (goal_sync): the turn's clock, synced to
	// you on the checkered runway so the openings meet your jump.
	race_at: f64,  // world_time the rings' turn counts from
	yield:   f32,  // 0..1: ring 3 turning edge-on for a roller on the ground
	// The takeoff cue (draw_goal_cue): the arrow on the checkered ground.
	cue_t:     f32, // s to the mark at your speed (< 0: past it or not coming)
	cue_lit:   bool, // at critical speed, coming
	cue_ticks: int,  // countdown ticks given this approach
	cue_at:    f64,  // frame_time it sprang (0: not yet this approach)
	// Practice Lollipops: one at each zone's end. Going through one plays a
	// little fanfare; it doesn't end the run.
	practice:   [MAX_PRACTICE]Practice,
	practice_n: int,
	practice_skip: bool, // (building: the lake exit has its own, so the next checkpoint doesn't)
	teach:   Teach_State, // move murals and the ghost demo (teach.odin)
}

MAX_PRACTICE :: 4

Practice :: struct {
	center: Vec2,
	foot:   Vec2,
	passed: bool,
	pass_at, miss_at: f64,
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

// Slick stone (glazed: its sides aren't walls, so no climbing it; a teach
// spot's lock), placed like a rect.
cb_slick :: proc(c: ^Chunk_Builder, r: Rect) {add_block(&c.s.room, .Slick, cb_rect(c, r))}
cb_strongs :: proc(c: ^Chunk_Builder, r: Rect) {add_strongs(&c.s.room, cb_rect(c, r))}
cb_block :: proc(c: ^Chunk_Builder, kind: Block_Kind, r: Rect, hits := 0) {add_block(&c.s.room, kind, cb_rect(c, r), hits)}
cb_breakables :: proc(c: ^Chunk_Builder, r: Rect) {add_breakables(&c.s.room, cb_rect(c, r))}
cb_semi :: proc(c: ^Chunk_Builder, r: Rect) {add_semi(&c.s.room, cb_rect(c, r))}

// Floor spikes from x0, n tiles of 1 u, on the floor at y.
cb_spikes :: proc(c: ^Chunk_Builder, x0: f32, n: int, floor: f32) {
	add_spikes(&c.s.room, cb_rect(c, {x0, floor - 0.45, f32(n), 0.45}), {0, -1})
}

// A walker (Smoothie, or Spiky) standing on the floor at y, pacing x0..x1.
cb_enemy :: proc(c: ^Chunk_Builder, x, floor, x0, x1: f32, spiked := false, aim := false) {
	p := cb_point(c, {x, floor - 0.55})
	a, b := cb_point(c, {x0, floor}).x, cb_point(c, {x1, floor}).x
	spawn_enemy(c.s, {pos = p, x0 = min(a, b), x1 = max(a, b), spiked = spiked, aim = aim})
}

// A Flit hovering with its middle at (x, y) (local). tier: its colour.
// to: up to two more points (local) it flies through and back again, a
// round trip every period s (eased at each end); none: it hovers.
// hunt (a red one): the stretch (local x) where it wakes and chases you.
cb_flit :: proc(c: ^Chunk_Builder, x, y: f32, aim := false, tier := Flit_Tier.Green, to: []Vec2 = nil, period: f32 = 0, hunt := [2]f32{}) {
	p := cb_point(c, {x, y})
	e := Enemy{pos = p, x0 = p.x, x1 = p.x, flit = true, aim = aim, tier = tier, period = period}
	if hunt != {} {
		a, b := cb_point(c, {hunt[0], y}).x, cb_point(c, {hunt[1], y}).x
		e.x0, e.x1 = min(a, b), max(a, b)
	}
	e.path[0] = p
	e.path_n = 1
	for q in to {
		if e.path_n == len(e.path) do break
		e.path[e.path_n] = cb_point(c, q)
		e.path_n += 1
	}
	spawn_enemy(c.s, e)
}

// Water (its top is the surface).
cb_water :: proc(c: ^Chunk_Builder, r: Rect) {add_water(&c.s.room, cb_rect(c, r))}
cb_crystals :: proc(c: ^Chunk_Builder, r: Rect) {add_crystals(&c.s.room, cb_rect(c, r))}

// Moving water: its area placed like a rect, its sideways speed mirrored
// when the chunk is flipped.
cb_flow :: proc(c: ^Chunk_Builder, f: Flow) {
	g := f
	g.area = cb_rect(c, f.area)
	if c.flip do g.vel.x, g.spin = -g.vel.x, -g.spin // (a mirrored spiral turns the other way)
	add_flow(&c.s.room, g)
}

LAKE_BED :: 26.5 // the Lake's seabed (local y; the surface is at 0.5)

// A lake room's water and seabed (wet at both ends).
lake_room :: proc(c: ^Chunk_Builder) {
	cb_ground(c, 0, c.w, LAKE_BED)
	cb_water(c, {0, 0.5, c.w, LAKE_BED - 0.5})
}

// A Lake fish (Nibbly) at home at (x, y) (local), in the water there.
cb_fish :: proc(c: ^Chunk_Builder, x, y: f32) {
	spawn_enemy(c.s, {pos = cb_point(c, {x, y}), fish = true})
}

// The Storm works' machinery (logic.odin, movers.odin), placed like rects;
// the things with a direction turn round when the chunk is flipped.
cb_switch :: proc(c: ^Chunk_Builder, r: Rect, ch: Channel) {add_switch(&c.s.room, cb_rect(c, r), ch)}
cb_toggles :: proc(c: ^Chunk_Builder, r: Rect, ch: Channel, want: bool) {add_toggles(&c.s.room, cb_rect(c, r), ch, want)}
cb_plate :: proc(c: ^Chunk_Builder, kind: Block_Kind, r: Rect, ch: Channel, hold: f32 = 0) {add_plate(&c.s.room, kind, cb_rect(c, r), ch, hold)}
cb_ghost :: proc(c: ^Chunk_Builder, r: Rect, cycle, on_frac, offset: f32) {add_ghost(&c.s.room, cb_rect(c, r), cycle, on_frac, offset)}
cb_gate :: proc(c: ^Chunk_Builder, r: Rect) {add_gate(&c.s.room, cb_rect(c, r))}
cb_one_way :: proc(c: ^Chunk_Builder, r: Rect, dir: f32) {add_one_way(&c.s.room, cb_rect(c, r), c.flip ? -dir : dir)}
cb_belt :: proc(c: ^Chunk_Builder, r: Rect, speed: f32) {add_belt(&c.s.room, cb_rect(c, r), c.flip ? -speed : speed)}
cb_wind :: proc(c: ^Chunk_Builder, area: Rect, vel: Vec2, pull: f32 = 0, disc_only := false) {
	add_wind(&c.s.room, {cb_rect(c, area), {c.flip ? -vel.x : vel.x, vel.y}, pull, disc_only})
}
// A mover: its rect at a; a and b are its top-left at each end (Shuttle, Ride).
cb_mover :: proc(c: ^Chunk_Builder, r: Rect, m: Mover) {
	g := m
	q := cb_rect(c, r)
	g.a = {cb_rect(c, {m.a.x, m.a.y, r.w, r.h}).x, cb_rect(c, {m.a.x, m.a.y, r.w, r.h}).y}
	g.b = {cb_rect(c, {m.b.x, m.b.y, r.w, r.h}).x, cb_rect(c, {m.b.x, m.b.y, r.w, r.h}).y}
	add_mover(&c.s.room, q, g)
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
		// The zone's practice Lollipop, past the post: the first on the
		// ground (roll through it when it's edge-on), the next up a jump.
		lv := &c.s.level
		if lv.practice_skip do lv.practice_skip = false
		else {
			h: f32 = lv.practice_n == 0 ? GOAL_RING : PRACTICE_HIGH
			add_practice(c, {11.5, 0}, h)
		}
	}},
	{name = "goal", kind = .Goal, w = GOAL_W, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, GOAL_W, 0)
		arc := GOAL_ARC
		for i in 0 ..< GOAL_RINGS do c.s.level.ring_feet[i] = cb_point(c, {GOAL_TAKEOFF + arc[i].x, 0})
		c.s.level.goal = c.s.level.ring_feet[GOAL_RINGS - 1] // (the last one: past it, the level's run)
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

	// Zone 1, the main run's lessons (the playtest plan) ------------------
	// One teach spot per move, in the order a run meets them; each is safe
	// to fail, and locked so only its move gets you on (tests/kick/
	// zone1_test.odin proves each with a pair of bots).

	// [1 roll] You start in a low burrow (1.3 u roof, shut on the left):
	// rolling right is the only way out. [2 jump] A 2.5 u mesa outside it,
	// then [1, twist] a rock you roll in under (1.3 u gap), not over.
	{name = "burrow", kind = .Start, zone = .Meadow, w = 30, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 13, 0)
		cb_ground(c, 13, 17, -2.5)
		cb_ground(c, 17, 30, 0)
		cb_solid(c, {0, -9, 9, 7.7}) // the burrow's roof
		cb_solid(c, {21, -14, 4, 12.7}) // the rock
		c.s.room.start = cb_point(c, {2.5, -0.5})
	}},
	// [2 jump: swipe length] A 0.8 u kerb under a low roof (a flick gets you
	// up; a big jump just bonks), then a floating ledge 5 u up (only a
	// full-length swipe) with the way on 1.5 u above it, behind a slick
	// face (no climbing it).
	{name = "kerb ledge", kind = .Lesson, zone = .Meadow, w = 30, rise = -7.3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 7, 0)
		cb_ground(c, 7, 22, -0.8)
		cb_slick(c, {21, -7.3, 1, 6.5})
		cb_ground(c, 22, 30, -7.3)
		cb_solid(c, {3, -14, 9, 11.4}) // the low roof (2.6 u over the floor)
		cb_semi(c, {15, -5.8, 4, 0.35})
	}},
	// [13 ground dash] A spiked gap under a low roof (Mark's idea): spikes
	// on its floor, on its far wall and hanging from the roof over it. Roll
	// off and you fall in; jump (or double jump) and you rise into the roof's
	// spikes. Only the charged dash, flying flat, gets across. A post right
	// before it (it isn't safe to fail).
	{name = "dash pit", kind = .Lesson, zone = .Meadow, w = 26, deep = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 12, 0)
		cb_ground(c, 12, 12 + DASH_GAP, 2)
		cb_spikes(c, 12, int(DASH_GAP), 2)
		cb_ground(c, 12 + DASH_GAP, 26, 0)
		add_spikes(&c.s.room, cb_rect(c, {12 + DASH_GAP - 0.45, 0.1, 0.45, 1.45}), {c.flip ? 1 : -1, 0}) // the far wall's
		add_spikes(&c.s.room, cb_rect(c, {12, -DASH_ROOF, DASH_GAP, 0.45}), {0, 1}) // the roof's, over the gap
		cb_slick(c, {6, -16, 1, 16 - DASH_ROOF}) // the roof's face (no climbing over it)
		cb_solid(c, {7, -16, 15, 16 - DASH_ROOF})
	}},
	// [14 super jump] A plank under a low roof (no jumping): drop through it
	// into a closed room, slick on every side, its way out 13.5 u up. A
	// double jump or a super jump alone falls short; a super jump and a
	// double jump at its top get there (Mark's idea). (No run-up in there:
	// no critical jump.)
	{name = "charge shaft", kind = .Lesson, zone = .Meadow, w = 22, rise = -10.5, deep = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 4, 0)
		cb_semi(c, {4, 0, 3, 0.35}) // the plank
		cb_ground(c, 4, 13, 3) // the room's floor
		cb_slick(c, {0, -20, 1, 18}) // the roof (2 u over the plank), slick both ends...
		cb_solid(c, {1, -20, 6, 18})
		cb_slick(c, {7, -20, 1, 21}) // ...its far end down past the plank (into the room only through it)
		cb_slick(c, {12, -10.5, 1, 13.5}) // the far wall, up to the way out
		cb_ground(c, 13, 22, -10.5)
	}},
	// [4 kick] A Smoothie walking at you down a low corridor: no room to
	// jump it, so kick it (or ram it at speed).
	{name = "smoothie corridor", kind = .Lesson, zone = .Meadow, w = 26, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 26, 0)
		cb_slick(c, {4, -16, 1, 14})
		cb_solid(c, {5, -16, 17, 14}) // 2 u over the floor
		cb_enemy(c, 17, 0, 8, 21)
	}},
	// A checkpoint partway through a zone (no Lollipop).
	{name = "post", kind = .Lesson, zone = .Meadow, w = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		add_checkpoint(&c.s.room, cb_point(c, {7, 0}))
	}},
	// [5 S drop] You roll in onto a plank in a shut room (a wall to the
	// roof): the way on is down through it, and out under the wall.
	{name = "plank room", kind = .Lesson, zone = .Meadow, w = 26, rise = 5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 4, 0)
		cb_ground(c, 4, 26, 5)
		cb_semi(c, {4, 0, 10, 0.35})
		cb_solid(c, {14, -5, 2, 8}) // the wall (a doorway under it)
		cb_slick(c, {0, -20, 1, 15})
		cb_solid(c, {1, -20, 15, 15}) // the roof, 5 u up
	}},
	// [6 wall jumps] A narrow well, in through a low door: the only way out
	// is up its walls (14 u: past any double jump). Zone 1's wall glow and
	// arrows show how.
	{name = "well", kind = .Lesson, zone = .Meadow, w = 20, rise = -14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 11, 0)
		cb_solid(c, {6, -14, 2, 12}) // its near wall (the door under it)
		cb_ground(c, 11, 20, -14)
	}},
	// [wall swing] Off the edge, onto the face of an overhang: slide down
	// it holding in, and at its end you swing under it onto the ledge
	// tucked beneath (air control does it). Miss, and the shaft's floor is
	// safe: climb back up.
	{name = "swing ledge", kind = .Lesson, zone = .Meadow, w = 26, rise = 5.5, deep = 16, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 8, 11.5, 16) // the shaft's floor
		cb_ground(c, 11.5, 26, 5.5) // the tucked ledge (1.5 u under the overhang)
		cb_solid(c, {10, -30, 16, 32.5}) // the overhang (its face from the edge down to 2.5)
	}},
	// [7 double jump] A floating island 8 u up (past a full jump), and the
	// way on 4 u above that, behind a slick face.
	{name = "island", kind = .Lesson, zone = .Meadow, w = 24, rise = -12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 15, 0)
		cb_semi(c, {7, -8, 5, 0.35})
		cb_slick(c, {14, -12, 1, 12})
		cb_ground(c, 15, 24, -12)
	}},
	// [8 critical speed] A long runway to a shelf 13.5 u up. Cross the
	// kicker pad at critical speed and it throws you up there (or: a
	// critical jump and a double jump); any slower, it's just floor. Then
	// a Spiky (kicks only).
	{name = "runway shelf", kind = .Lesson, zone = .Meadow, w = 58, rise = -13.5, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 41, 0)
		cb_block(c, .Kicker, {KICKER_X, 0, 3, 0.3})
		cb_semi(c, {31, -13.5, 9, 0.35})
		cb_slick(c, {40, -13.5, 1, 13.5})
		cb_ground(c, 41, 58, -13.5)
		cb_enemy(c, 50, -13.5, 45, 55, true)
	}},
	// [9 Hang Tap] A short slick shaft, shut by a hatch that's open a
	// blink at a time (too fast to time). Jump, Hang Tap under it (the
	// world slows 8x: it's open a while), and swipe up through when it
	// opens. It's too deep to jump through, even while it's open.
	{name = "hatch", kind = .Lesson, zone = .Meadow, w = 20, rise = -13, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 9, 0)
		cb_slick(c, {4, -15, 1, 13}) // the near wall (a door under it)
		cb_slick(c, {8, -13, 1, 13})
		cb_ground(c, 9, 20, -13)
		cb_ghost(c, {5, -13, 3, 5.9}, HATCH_CYCLE, HATCH_SHUT, 0)
	}},
	// [10 thump] The zone's practice Lollipop (on the ground), then a pit
	// floored with breakable blocks under a slick wall: thump through it
	// and drop into zone 2.
	{name = "thump pit", kind = .Lesson, zone = .Meadow, w = 28, rise = 14, deep = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 16, 0)
		add_practice(c, {8, 0}, GOAL_RING)
		c.s.level.practice_skip = true // (the zone's checkpoint, after the drop, has none)
		cb_breakables(c, {16, 0, 4, 2})
		cb_slick(c, {20, -20, 1, 22})
		cb_ground(c, 16, 28, 14)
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
	// The cliff's face is slick (no climbing round the lesson).
	{name = "updraft cliff", kind = .Plain, zone = .Cliffs, diff = 3, w = 22, rise = -13, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		cb_slick(c, {13, -13, 1, 13})
		cb_ground(c, 14, 22, -13)
		r := cb_rect(c, {8, -17, 5, 17})
		add_wind(&c.s.room, {r, {0, -11}, 0, false}) // (no pull to its middle: steer out over the top)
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

	// Zone 2, the main run's lessons: the disc and dash zone --------------

	// [15 disc] The disc shrine at the foot of a slick well with an
	// updraft: take the disc, go flat, ride it out (17 u: past a Hang Tap
	// jump). In through a cave, its roof slick too.
	{name = "shrine well", kind = .Intro, zone = .Cliffs, w = 30, rise = -17, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 15, 0)
		cb_slick(c, {0, -26, 1, 22}) // the cave's roof (4 u up), slick both ends
		cb_solid(c, {1, -26, 6, 22})
		cb_slick(c, {7, -26, 1, 22})
		cb_slick(c, {14, -17, 1, 17})
		cb_ground(c, 15, 30, -17)
		c.s.level.disc_at = cb_point(c, {11, -1.3})
		cb_wind(c, {8, -26, 6, 26}, {0, -11})
	}},
	// [16 duck] A tall wall: climb over it (wall jumps), or duck (pull the move
	// thumb down, or spread on the ground) and slide through the crawlway at its foot (0.7 u): the
	// shortcut.
	{name = "crawl wall", kind = .Lesson, zone = .Cliffs, w = 28, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 28, 0)
		cb_solid(c, {10, -14, 5, 14 - CRAWL_H})
	}},
	// [11 air dash] A canyon under a low roof with spikes hanging over it
	// (on past the far lip, and down the far wall under it: Mark found a
	// fast roll off and a double jump threaded under them):
	// jumps and double jumps rise into them. Hop on the near side, Hang
	// Tap, and dash E: it flies flat under them. Fall in and it's safe:
	// climb the near wall back out (the far one is slick).
	{name = "low roof canyon", kind = .Lesson, zone = .Cliffs, w = 44, deep = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		cb_ground(c, 14, 15 + CANYON_W, 14)
		cb_slick(c, {14 + CANYON_W, 0, 1, 14})
		cb_ground(c, 15 + CANYON_W, 44, 0)
		cb_slick(c, {6, -18, 1, 18 - CANYON_ROOF})
		cb_solid(c, {7, -18, 14 + CANYON_W, 18 - CANYON_ROOF})
		add_spikes(&c.s.room, cb_rect(c, {14, -CANYON_ROOF, CANYON_W + 3, 0.45}), {0, 1}) // on past the far lip: a double jump from down in it tops out there
		add_spikes(&c.s.room, cb_rect(c, {14 + CANYON_W - 0.45, 0.45, 0.45, CANYON_LIP}), {c.flip ? 1 : -1, 0}) // under the far lip: a double jump from down in it arrives low
		// A yellow Flit (Mark, 2026-12-19) rising and sinking N-S through
		// the canyon, across the dash's line: the Hang Tap dash E pierces
		// it (only special attacks pop a yellow one); other ways over meet it.
		cb_flit(c, 17.5, CANYON_FLIT_TOP, tier = .Yellow, to = {{17.5, CANYON_FLIT_LOW}}, period = 3.2)
	}},
	// A checkpoint partway through the Cliffs.
	{name = "cliff post", kind = .Lesson, zone = .Cliffs, w = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		add_checkpoint(&c.s.room, cb_point(c, {7, 0}))
	}},
	// [17 disc glide] A canyon 60 u across, its far side 12 u down: only
	// the flat disc's glide gets there (the best ball moves reach ~40).
	// A post right before it (falling in splats).
	{name = "canyon glide", kind = .Lesson, zone = .Cliffs, w = 80, rise = 12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 10, 0)
		cb_ground(c, 70, 80, 12)
	}},
	// [13 ground dash, twist] The dash pit again, its far side walled with
	// breakable blocks: the dash flies flat across and plows through them.
	{name = "dash wall", kind = .Lesson, zone = .Cliffs, w = 26, deep = 2, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 10, 0)
		cb_ground(c, 10, 10 + DASH_GAP, 2)
		cb_spikes(c, 10, int(DASH_GAP), 2)
		cb_ground(c, 10 + DASH_GAP, 26, 0)
		add_spikes(&c.s.room, cb_rect(c, {10 + DASH_GAP - 0.45, 0.1, 0.45, 1.45}), {c.flip ? 1 : -1, 0})
		add_spikes(&c.s.room, cb_rect(c, {10, -DASH_ROOF, DASH_GAP, 0.45}), {0, 1})
		cb_breakables(c, {11 + DASH_GAP, -1, 2, 1}) // one row, 1 u in: the dash lands, then rams through at its speed (the roof leaves a 0.6 u slot over it)
		cb_slick(c, {4, -16, 1, 16 - DASH_ROOF})
		cb_solid(c, {5, -16, 15, 16 - DASH_ROOF})
	}},
	// [12 down dash] Under a low roof, a ledge over a spiked pit; a
	// Flit hovering down in it (it was a Smoothie on a post: Mark, 2026-12-18),
	// the way on high over the far side
	// (slick walls both sides: nothing to climb). A jump bonks the roof, and
	// a stomp on it and a double jump fall short. A Hang Tap dash SE
	// into the Flit pops you up and gives the Hang Tap back: Hang Tap N
	// (or NE) reaches the top. Eased (Mark, 2026-12-18): the top is 1 u
	// lower (12 over the post), so a Hang Tap N a little before the pop's
	// top makes it too, and the spot has a ghost demo. (A full-speed roll
	// off the lip that lands on the Flit, then Hang Tap N, also gets out:
	// it uses the Flit. Lower still and a Hang Tap N off the lip alone
	// would.)
	{name = "smoothie drop", kind = .Lesson, zone = .Cliffs, w = 32, rise = -DROP_UP, deep = DROP_PIT, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 7, 0)
		cb_slick(c, {7, 0, 1, DROP_PIT})
		cb_slick(c, {0, -16, 1, 16 - DASH_ROOF})
		cb_solid(c, {1, -16, 9, 16 - DASH_ROOF}) // on past the lip: no jump (or coyote jump) at speed off it
		cb_slick(c, {10, -16, 1, 16 - DASH_ROOF})
		cb_spikes(c, 8, 10, DROP_PIT)
		cb_ground(c, 8, 18, DROP_PIT)
		cb_flit(c, DROP_X + 0.5, DROP_POST - 0.55) // (where the Smoothie on its post stood)
		cb_slick(c, {18, -DROP_UP, 1, DROP_UP + DROP_PIT})
		cb_ground(c, 19, 32, -DROP_UP)
	}},
	// [19 sidewind ride] The finale: a spiked corridor over a chasm with a
	// sidewind through it. The ride (disc 45, its downwind side down) holds
	// the band's middle across; a flat glide sinks into the floor's spikes,
	// a ball drops. Then up the updraft at its end (disc, Hang Tap, disc).
	{name = "wind bridge", kind = .Lesson, zone = .Cliffs, w = 56, rise = -18, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_spikes(c, 8, 32, BRIDGE_FLOOR)
		cb_ground(c, 8, 40, BRIDGE_FLOOR)
		cb_slick(c, {8, -40, 1, 40 - BRIDGE_ROOF}) // tall and glazed: no way over the top
		cb_solid(c, {9, -40, 31, 40 - BRIDGE_ROOF})
		add_spikes(&c.s.room, cb_rect(c, {9, -BRIDGE_ROOF, 31, 0.45}), {0, 1}) // (not the first tile: a disc\ jump in from the ledge clears it, Mark)
		cb_wind(c, {8, -BRIDGE_ROOF, 32, BRIDGE_ROOF + BRIDGE_FLOOR}, {12, 0}, 14)
		// Its breath out over the ledge (Mark): a disc\ at the lip rides in
		// under the roof's face. Disc only: a ball on the ledge isn't blown in.
		cb_wind(c, {BRIDGE_LEAD, -BRIDGE_ROOF, 8 - BRIDGE_LEAD, BRIDGE_ROOF}, {12, 0}, 14, disc_only = true)
		cb_ground(c, 40, 46, BRIDGE_FLOOR) // under the updraft
		cb_wind(c, {40, -30, 6, 30 + BRIDGE_FLOOR}, {0, -11})
		cb_slick(c, {45, -18, 1, 18 + BRIDGE_FLOOR})
		cb_ground(c, 46, 56, -18)
	}},

	// Zone 3, the Lake: one big body of water ----------------------------
	// The shore (the zone's door): a bank, then shelves stepping down into
	// the deep water. Every lake room after it is wet at both ends (water
	// from the surface at y 0.5 down to the seabed at LAKE_BED), so they
	// join into one lake; the lake exit's fountain throws you out.
	{name = "lake shore", kind = .Intro, zone = .Lake, w = 26, rise = 6, deep = 6 + LAKE_BED, build = proc(c: ^Chunk_Builder) {
		// (Down 6 to the beach, as the exit's fountain goes up 6.)
		cb_ground(c, 0, 6, 0)
		cb_ground(c, 6, 10, 6)
		cb_ground(c, 10, 14, 10)
		cb_ground(c, 14, 19, 16)
		cb_ground(c, 19, 26, 6 + LAKE_BED)
		cb_water(c, {10, 6.5, 16, LAKE_BED - 0.5})
	}},
	// Zone 3's lessons (main run only): caves round the lake, and Shock.
	// [21 Shock, teach] The sealed grotto: a current carries you down a
	// tunnel into a cave (you can't swim back against it), its only way
	// out plugged with shock crystals. No enemy, no clock; strokes bounce
	// off. The crystals hum and brighten while a Shock charges.
	{name = "sealed grotto", kind = .Lesson, zone = .Lake, wet = true, w = 32, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {4, -40, 24, 54}) // the rock over it all (down to y 14)
		cb_solid(c, {4, 19, 10, LAKE_BED - 19}) // the tunnel's floor (it runs y 14..19)
		cb_flow(c, {kind = .Current, area = {4, 14, 10, 5}, vel = {GROTTO_FLOW, 0}})
		cb_solid(c, {26, 14, 2, 8}) // the cave's far wall...
		cb_crystals(c, {26, 22, 2, LAKE_BED - 22}) // ...plugged at its foot
	}},
	// A breather: open water, a rock mound, two Nibblies.
	{name = "lake basin", kind = .Lesson, zone = .Lake, wet = true, w = 34, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_ground(c, 14, 21, 18)
		cb_fish(c, 9, 10)
		cb_fish(c, 27, 15)
	}},
	// [21 Shock, test] The Nibbly tunnel: 2 u high, a Nibbly in it coming
	// at you, no way round. Freeze it and slip past (a frozen one is
	// harmless); a touch is a wound.
	{name = "nibbly tunnel", kind = .Lesson, zone = .Lake, wet = true, w = 34, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {4, -40, 26, 40 + NIBBLY_TOP})
		cb_solid(c, {4, NIBBLY_TOP + 2, 26, LAKE_BED - NIBBLY_TOP - 2})
		cb_fish(c, 22, NIBBLY_TOP + 1)
	}},
	// A checkpoint in the lake: a rock island just out of the water.
	{name = "lake post", kind = .Lesson, zone = .Lake, wet = true, w = 20, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {6, 0, 8, 7})
		add_checkpoint(&c.s.room, cb_point(c, {10, 0}))
	}},
	// [21 Shock, twist] The vortex at the door: a corridor through the
	// rock with a vortex filling it, the doorway on past it. It pulls you
	// into its eye (stay and it flushes you back to the checkpoint); a
	// Shock inside it blows you out, and on through the door.
	{name = "vortex door", kind = .Lesson, zone = .Lake, wet = true, w = 32, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {4, -40, 24, 40 + DOOR_TOP})
		cb_solid(c, {4, DOOR_TOP + DOOR_H, 24, LAKE_BED - DOOR_TOP - DOOR_H})
		cb_flow(c, {kind = .Vortex, area = {DOOR_VX - DOOR_REACH, DOOR_TOP + DOOR_H * 0.5 - DOOR_REACH, DOOR_REACH * 2, DOOR_REACH * 2}, spin = DOOR_SPIN, core = 1.8, inflow = DOOR_PULL})
		cb_solid(c, {21, DOOR_TOP, 2, 1.5}) // the doorway: a wall with a gap in its middle
		cb_solid(c, {21, DOOR_TOP + DOOR_H - 1.5, 2, 1.5})
	}},
	// The far shore: an upwelling and its fountain throw you up onto a
	// high bank.
	{name = "lake exit", kind = .Outro, zone = .Lake, w = 26, rise = -6, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, LAKE_BED)
		cb_ground(c, 14, 26, -6)
		cb_water(c, {0, 0.5, 14, LAKE_BED - 0.5})
		cb_flow(c, {kind = .Current, area = {9, 0.5, 5, LAKE_BED - 0.5}, vel = {0, -10}})
		cb_flow(c, {kind = .Fountain, area = {9, -8, 5, 8.5}, vel = {0, -16}})
		// The Lake's practice Lollipop, at the bank's lip, where the
		// fountain throws you over (so the checkpoint after it has none).
		add_practice(c, {15, -6}, LAKE_PRACTICE_H)
		c.s.level.practice_skip = true
	}},
	// A rock wall stands in the lake, up out of the water too tall to jump:
	// dive under it. A Nibbly waits beyond.
	{name = "rock gate", kind = .Plain, zone = .Lake, wet = true, diff = 2, w = 34, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_ground(c, 6, 12, 21)
		cb_solid(c, {16, -40, 3, 59}) // (down to y 19)
		cb_fish(c, 25, 20)
	}},
	// A rock shelf splits the lake in two layers: the river below runs
	// fast your way (a Sonic tube), two Nibblies patrol the still water
	// above. Flipped, the river runs against you: go over the top.
	{name = "river tunnel", kind = .Plain, zone = .Lake, wet = true, diff = 2, w = 40, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {6, 12, 28, 2})
		cb_flow(c, {kind = .Current, area = {4, 14, 32, LAKE_BED - 14}, vel = {8, 0}})
		cb_fish(c, 14, 6)
		cb_fish(c, 26, 8)
	}},
	// Three vortices in a chain down to the gap under a rock wall: ride
	// them, or swim between them.
	{name = "vortex garden", kind = .Plain, zone = .Lake, wet = true, diff = 2, w = 40, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_ground(c, 10, 17, 22)
		cb_solid(c, {30, -40, 2, 58}) // (down to y 18)
		// (Mark: far stronger than at first, 6 / 1.2 / 1.2: he swam straight
		// through. Pull 6: it can trap you; a Shock inside blows you out.)
		cb_flow(c, {kind = .Vortex, area = {3, 4, 8, 8}, spin = 10, core = 1.5, inflow = 6})
		cb_flow(c, {kind = .Vortex, area = {14, 9, 8, 8}, spin = 10, core = 1.5, inflow = 6})
		cb_flow(c, {kind = .Vortex, area = {21, 15, 7, 7}, spin = 10, core = 1.5, inflow = 6})
		cb_fish(c, 36, 22)
	}},
	// A whirlpool swings you down to its spout, under the rock wall it
	// guards; an upwelling past the wall takes you back up.
	{name = "whirlpool drop", kind = .Plain, zone = .Lake, wet = true, diff = 2, w = 36, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {20, -40, 3, 62}) // (down to y 22)
		cb_flow(c, {kind = .Whirlpool, area = {6, 0.5, 8, 14}, core = 0.6, swing_top = 2.2, swing_bottom = 0.6, pull_top = 1, pull_bottom = 3.5})
		cb_flow(c, {kind = .Current, area = {9, 14.5, 2, 6}, vel = {0, 12}}) // the spout
		cb_flow(c, {kind = .Current, area = {26, 0.5, 4, LAKE_BED - 0.5}, vel = {0, -9}}) // the way back up
	}},
	// A rock wall all the way down, plugged with breakable blocks at the
	// bottom: Shock it open (kicks don't work underwater). A Nibbly guards
	// the plug; one Shock freezes it and breaks the wall.
	{name = "shock gate", kind = .Plain, zone = .Lake, wet = true, diff = 3, w = 34, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		lake_room(c)
		cb_solid(c, {16, -40, 3, 62}) // (down to y 22)
		cb_breakables(c, {16, 22, 3, 5})
		cb_fish(c, 12, 21)
		cb_fish(c, 25, 8)
	}},
	// A diving bell: swim under its wall into the air pocket inside, hop
	// out of the water and double jump to the doorway in the rock wall
	// (the only way on). A Nibbly lurks over the bell.
	{name = "diving bell", kind = .Plain, zone = .Lake, wet = true, diff = 3, w = 40, flippable = true, deep = LAKE_BED, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 40, LAKE_BED)
		cb_water(c, {0, 0.5, 12, LAKE_BED - 0.5})
		cb_water(c, {12, 0.5, 18, 5.5}) // over the bell
		cb_water(c, {12, 18, 18, LAKE_BED - 18}) // under it (its water line at 18)
		cb_water(c, {30, 0.5, 10, LAKE_BED - 0.5})
		cb_solid(c, {12, 6, 18, 2}) // the bell's roof...
		cb_solid(c, {12, 8, 2, 12}) // ...its wall (down to y 20)
		cb_solid(c, {28, -40, 2, 50}) // the rock wall, down to the doorway (y 10)...
		cb_solid(c, {28, 13, 2, LAKE_BED - 13}) // ...and on from its sill (y 13)
		cb_fish(c, 21, 3)
	}},

	// Zone 4, the Storm works: tall rooms of machinery, climbed ----------
	// The door: the boss gate (it shuts behind you). Rain from here on.
	{name = "storm gate", kind = .Intro, zone = .Storm, w = 18, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 18, 0)
		cb_solid(c, {11, -30, 1, 22})
		cb_gate(c, {11, -8, 1, 8})
	}},
	// The way out: a lift. Stand on it and it rides up to the top deck.
	{name = "storm lift", kind = .Outro, zone = .Storm, w = 22, rise = -12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 8, 0)
		cb_ground(c, 8, 13, 6)
		cb_mover(c, {9, -0.5, 3, 0.5}, {mode = .Ride, a = {9, -0.5}, b = {9, -12.5}, speed = 2}) // (slow: a ride long enough to fight the red Flits on)
		cb_ground(c, 13, 22, -12)
		cb_solid(c, {8, -30, 1, 26}) // (no jumping round it: a wall over the lift)
		// A swarm of three red Flits (Mark, 2026-12-19) asleep up the lift's
		// shaft: they wake as the lift sets off and dive at you on it (kick
		// or stomp them; the lift rides at 2 u/s for it, half the usual).
		// They hunt over the lift and the deck only, not into the arena.
		for p in ([3]Vec2{{10.5, -16.5}, {12.5, -15}, {14.5, -17}}) do cb_flit(c, p.x, p.y, tier = .Red, hunt = {8.5, 22})
	}},
	// The storm arena (the boss fight plan): Saggy's room, and the
	// Lollipops' run-up. A post, then a boss gate that locks behind you;
	// he drops in, and fights you on the floor that runs on into the goal's
	// runway. The Lollipops stay folded down till he's beaten (goal_open).
	// Two planks over his head (5 u: clear of Big) to wait on, or hop from.
	{name = "storm arena", kind = .Lesson, zone = .Storm, w = ARENA_W, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, ARENA_W, 0)
		add_checkpoint(&c.s.room, cb_point(c, {2.5, 0}))
		cb_solid(c, {ARENA_GATE, -30, 1, 22})
		cb_gate(c, {ARENA_GATE, -8, 1, 8})
		cb_semi(c, {12, -5, 4, 0.35})
		cb_semi(c, {22, -5, 4, 0.35})
		bs := &c.s.boss
		bs.on = true
		bs.x0 = cb_point(c, {ARENA_GATE + 1, 0}).x
		bs.x1 = cb_point(c, {ARENA_W + GOAL_TAKEOFF - 0.5, 0}).x // (on into the goal's runway, up to the takeoff mark)
		bs.floor = cb_point(c, {0, 0}).y
		bs.trigger = cb_point(c, {ARENA_GATE + 2.5, 0}).x
		bs.door = cb_point(c, {0, 0}).x
	}},
	// A switch tower: stand on the blue step and jump into the switch box
	// over it: red comes, blue goes (your step too), so double jump on to
	// the red step, and up to the ledge.
	{name = "switch tower", kind = .Plain, zone = .Storm, diff = 2, w = 26, rise = -14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 18, 0)
		cb_ground(c, 18, 26, -14)
		cb_toggles(c, {6, -3, 4, 1}, .Red, false) // blue: there at the start
		cb_switch(c, {7.5, -8.5, 1, 1}, .Red)
		cb_toggles(c, {12, -9, 4, 1}, .Red, true) // red
		cb_enemy(c, 13, 0, 11, 16.5)
	}},
	// A button sprint: step on the button, then up the green steps before
	// they go (6 s).
	{name = "button sprint", kind = .Plain, zone = .Storm, diff = 3, w = 28, rise = -12, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 20, 0)
		cb_ground(c, 20, 28, -12)
		cb_plate(c, .Button, {3, -0.15, 2, 0.15}, .Green, 6)
		cb_toggles(c, {8, -3, 2, 1}, .Green, true)
		cb_toggles(c, {12, -6, 2, 1}, .Green, true)
		cb_toggles(c, {16, -9, 2, 1}, .Green, true)
	}},
	// A thump door: a purple lid covers the spring at the cliff's foot (flush
	// on it: no standing on it for a higher jump). Thump the plate (Hang Tap,
	// then S) and the lid goes for good; the spring's boost (swipe up on it)
	// and a Hang Tap up get you up the slick cliff, past any jump and double
	// jump (a critical one too).
	{name = "thump door", kind = .Plain, zone = .Storm, diff = 3, w = 28, rise = -THUMP_UP, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 20.5, 0)
		cb_ground(c, 20.5, 28, -THUMP_UP)
		cb_slick(c, {19.5, -THUMP_UP, 1, THUMP_UP})
		cb_plate(c, .Plate, {5, -0.15, 2, 0.15}, .Purple)
		cb_block(c, .Spring, {16.5, -0.5, 2, 0.5})
		cb_toggles(c, {15.5, -1.5, 4, 1}, .Purple, false) // the lid
		cb_spikes(c, 10, 3, 0)
	}},
	// A wind shaft: an updraft up a cliff too tall to jump, with a gust
	// across it pushing you back: sail it as the disc. A Spiky paces the top.
	// (Its cliff's face is slick.)
	{name = "wind shaft", kind = .Plain, zone = .Storm, diff = 3, w = 26, rise = -14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 15, 0)
		cb_slick(c, {14, -14, 1, 14})
		cb_ground(c, 15, 26, -14)
		cb_wind(c, {8, -19, 6, 19}, {0, -11})
		cb_wind(c, {0, -11, 14, 3}, {-5, 0})
		cb_enemy(c, 21, -14, 19, 24, true)
	}},
	// Belt works: over a spike floor, a belt that runs at you, one that
	// runs your way, and a shuttle to the far side.
	{name = "belt works", kind = .Plain, zone = .Storm, diff = 2, w = 34, flippable = true, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 6, 0)
		cb_ground(c, 6, 28, 4)
		cb_spikes(c, 6, 22, 4)
		cb_ground(c, 28, 34, 0)
		cb_belt(c, {7, -0.5, 6, 0.8}, -4)
		cb_belt(c, {15, -1.5, 5, 0.8}, 6)
		cb_mover(c, {21.5, -1, 3, 0.5}, {mode = .Shuttle, a = {21.5, -1}, b = {24.5, -1}, period = 3})
	}},
	// Ghost stairs: ghost blocks up a slick cliff in a wave; a one-way wall
	// shuts the way back, and a Spiky paces the floor under them.
	{name = "ghost stairs", kind = .Plain, zone = .Storm, diff = 2, w = 26, rise = -10, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 18, 0)
		cb_ground(c, 18, 26, -10)
		cb_one_way(c, {3, -12, 1, 12}, 1)
		cb_slick(c, {17.5, -10, 0.5, 10}) // (no climbing the cliff past them)
		for i in 0 ..< 3 do cb_ghost(c, {6 + f32(i) * 4, -2.5 - f32(i) * 2.5, 2.5, 1}, 3, 0.6, -f32(i) * 0.3)
		cb_enemy(c, 12, 0, 8, 16, true)
	}},
	// The storm deck: dark clouds over a pit (rest stops: they stay; land
	// on one and it rains under it).
	{name = "storm deck", kind = .Plain, zone = .Storm, diff = 2, w = 30, flippable = true, gap = 3, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 5, 0)
		cb_block(c, .Storm, {6.5, -2, 4, 0.5})
		cb_block(c, .Storm, {13, -4, 4, 0.5})
		cb_block(c, .Storm, {19.5, -2, 4, 0.5})
		cb_ground(c, 25, 30, 0)
		cb_enemy(c, 15, -4, 13.4, 16.6) // (on the middle cloud: stomp it or hop it)
		// A yellow Flit (Mark, 2026-12-19) flying W-E over the hop to the last
		// cloud, clear of the Smoothie's beat: bounce off its top (a stomp or
		// an S swipe), or Hang Tap dash through it.
		cb_flit(c, 18.2, -4.8, tier = .Yellow, to = {{23, -4.8}}, period = 3)
	}},

	// Zone 4's exam (the main run): each room asks for two moves you
	// learned, and most have a machine. Slick wet metal stops wall-climb skips.
	// A checkpoint partway through the Storm works.
	{name = "storm post", kind = .Lesson, zone = .Storm, w = 14, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 14, 0)
		add_checkpoint(&c.s.room, cb_point(c, {7, 0}))
	}},
	// [exam: S drop, switch, double jump] Under a low roof, a plank: drop
	// through it into a slick pit. Jump into the switch box: red steps
	// come, and they (and a double jump) climb out. Without them the way
	// on is past a jump and a double jump, even a critical one.
	{name = "switch drop", kind = .Lesson, zone = .Storm, w = 30, rise = -SWITCH_UP, deep = SWITCH_PIT, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 4, 0)
		cb_semi(c, {4, 0, 5, 0.35}) // the plank
		cb_slick(c, {0, -20, 1, 18}) // the low roof (2 u over the plank)...
		cb_solid(c, {1, -20, 8, 18})
		cb_slick(c, {9, -20, 1, 21}) // ...its far end down past the plank (into the pit only through it)
		cb_ground(c, 4, 25, SWITCH_PIT)
		cb_switch(c, {10.5, SWITCH_PIT - 5, 1, 1}, .Red)
		cb_toggles(c, {14, SWITCH_PIT - 4, 2.5, 1}, .Red, true)
		cb_toggles(c, {17.5, SWITCH_PIT - 8, 2.5, 1}, .Red, true)
		cb_toggles(c, {21, SWITCH_PIT - 12, 2.5, 1}, .Red, true)
		cb_slick(c, {24, -SWITCH_UP, 1, SWITCH_UP + SWITCH_PIT})
		cb_ground(c, 25, 30, -SWITCH_UP)
	}},
	// [exam: Hang Tap dashes on enemies] A ledge under a low roof over a
	// spiked pit; two Flits hovering down and across (they were Smoothies
	// on posts: Mark, 2026-12-18). Hang Tap dash
	// SE into the first (the pop gives the Hang Tap back), dash SE into
	// the second, then Hang Tap up and over to the way on.
	{name = "smoothie ladder", kind = .Lesson, zone = .Storm, w = 40, rise = -LADDER_UP, deep = LADDER_PIT, build = proc(c: ^Chunk_Builder) {
		cb_ground(c, 0, 7, 0)
		cb_slick(c, {7, 0, 1, LADDER_PIT})
		cb_slick(c, {0, -16, 1, 16 - DASH_ROOF})
		cb_solid(c, {1, -16, 9, 16 - DASH_ROOF})
		cb_slick(c, {10, -16, 1, 16 - DASH_ROOF})
		cb_spikes(c, 8, int(LADDER_WALL) - 8, LADDER_PIT)
		cb_ground(c, 8, LADDER_WALL, LADDER_PIT)
		cb_flit(c, LADDER_A.x + 0.5, LADDER_A.y - 0.55, aim = true) // (where the Smoothies on their posts stood)
		cb_flit(c, LADDER_B.x + 0.5, LADDER_B.y - 0.55, aim = true)
		cb_slick(c, {LADDER_WALL, -LADDER_UP, 1, LADDER_UP + LADDER_PIT})
		cb_ground(c, LADDER_WALL + 1, 40, -LADDER_UP)
	}},
	// [exam: wall swing] A well with a spiked floor, and slick metal across
	// it. The way on is back under the ledge you came off: drop off it, hold
	// back into its face, slide down it and swing under its end onto the
	// floor tucked beneath, then roll on under the well.
	{name = "spike well", kind = .Lesson, zone = .Storm, w = 26, rise = WELL_FLOOR, deep = WELL_FLOOR, build = proc(c: ^Chunk_Builder) {
		cb_solid(c, {0, 0, WELL_X, WELL_ROCK}) // the ledge (its face down to WELL_ROCK)
		cb_ground(c, 0, 26, WELL_FLOOR) // the tucked floor, on under the well
		cb_solid(c, {WELL_X, WELL_SPIKES, WELL_W, 1}) // the well's floor...
		cb_spikes(c, WELL_X, int(WELL_W), WELL_SPIKES) // ...spiked
		cb_slick(c, {WELL_X + WELL_W, -20, 1, 20 + WELL_SPIKES + 1}) // across the well: slick, down to its floor
		cb_enemy(c, 20, WELL_FLOOR, 18, 24)
	}},
	// [exam: thump, strong blocks] A floor of banded stone three rows deep
	// under a slick wall: thump, pop, Hang Tap, thump, three times, and drop
	// through to the floor below.
	{name = "strong dig", kind = .Lesson, zone = .Storm, w = 26, rise = DIG_FLOOR, deep = DIG_FLOOR, build = proc(c: ^Chunk_Builder) {
		cb_solid(c, {0, 0, 8, DIG_FLOOR})
		cb_strongs(c, {8, 0, 6, 3})
		cb_slick(c, {14, -20, 1, 20 + DIG_FLOOR - 3}) // the wall (a doorway 3 u high under it)
		cb_ground(c, 8, 26, DIG_FLOOR)
		cb_enemy(c, 20, DIG_FLOOR, 17, 24)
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
ZONE_WEIGHT :: 3 // a zone's own chunks are this much likelier than the generic ones...
STORM_CLIMB :: 60 // u the Storm works may climb over its door
LEVEL_GENERIC_MAX :: 1 // ...and a zone has at most this many generic ones (so the Lake is mostly water)
LEVEL_ZONES :: [?]Zone{.Meadow, .Cliffs, .Lake, .Storm} // in order

// The main run: seed 0 is the hand-built level (every chunk in a set
// order, one teach spot after another), any other seed a REMIX from the
// generator. The zones get rebuilt one by one (the playtest plan); until
// then the main run is the slice's chunks in the order that teaches best,
// so the lessons (the disc, the Shock, the thump) are never skipped.
MAIN_RUN :: u32(0)

// Zone 1's lesson numbers.
KICKER_X :: 21 // u into the runway: the kicker pad
DASH_ROOF :: 1.6 // u from the dash pit's floor to its roof (its spikes reach down to 1.15: the dash flies under them)
DASH_GAP :: 3.0 // u across the dash pit
// Zone 2's.
CRAWL_H :: 0.7 // u: the crawlway under the crawl wall
CANYON_W :: 6 // u across the low-roof canyon (Mark: 8 was too hard)
CANYON_ROOF :: 2.7 // u from its floors to its roof (the spikes reach down to 2.25)
CANYON_LIP :: 3.0 // u of spikes down its far wall from the lip
CANYON_FLIT_TOP :: -1.4 // its yellow Flit's path: from just under the roof's spikes (the dash's line)...
CANYON_FLIT_LOW :: 5.0 // ...down into the canyon, and back
DROP_X :: 12 // u into the smoothie drop: its Flit (the left of its spot)...
DROP_POST :: 5 // ...and how far down its spot's floor is (the Flit's middle 0.55 u over it)
DROP_PIT :: 12 // u down to its spikes
DROP_UP :: 12 - DROP_POST // u up to the way on (12 over the post: more than a jump and a double jump, or one Hang Tap; was 13, eased for Mark)
BRIDGE_ROOF :: 3 // u over the ledge: the wind bridge's roof
BRIDGE_FLOOR :: 4 // u under it: its floor
BRIDGE_LEAD :: 4 // u into the ledge where the wind's disc-only breath starts
// Zone 4's.
THUMP_UP :: 16 // u up the thump door's cliff (the spring's boost and a Hang Tap N)
SWITCH_PIT :: 5 // u down the switch drop's plank to its pit
SWITCH_UP :: 12 // u up from its entry to the way on (17 over the pit: past a critical jump and a double jump)
LADDER_PIT :: 16 // u down to the smoothie ladder's spikes
LADDER_A :: Vec2{12, 5} // its first Flit's spot (top left; its middle 0.55 u over this)...
LADDER_B :: Vec2{20, 8} // ...and its second's
LADDER_WALL :: 28 // u in: its far wall (slick)...
LADDER_UP :: 4.5 // ...and up from the entry to its top (12.5 over the second spot: past the first Flit's pop and a Hang Tap)
WELL_X :: 10 // u in: the spike well's near lip (the ledge's face)...
WELL_ROCK :: 6 // ...down to here
WELL_W :: 6 // u across the well
WELL_SPIKES :: 12 // its spiked floor (6 u under the ledge's face: room to swing in)
WELL_FLOOR :: 15.5 // the floor tucked under the ledge (and on under the well)
DIG_FLOOR :: 8 // u down: the strong dig's floor
// Zone 3's.
GROTTO_FLOW :: 14 // u/s: the sealed grotto's current (no stroking back against it)
NIBBLY_TOP :: 20 // y of the Nibbly tunnel's roof (it's 2 u high)
DOOR_TOP :: 15 // y of the vortex door corridor's roof...
DOOR_H :: 6 // ...and its height
DOOR_VX :: 12 // x of its vortex's middle
DOOR_REACH :: 6 // u: its vortex's reach (Mark swam straight through the 4 u one)...
DOOR_PULL :: 10 // u/s ...it draws you in this fast...
DOOR_SPIN :: 0 // ...and turns you round (slow: it holds you, it doesn't fling you on)
HATCH_CYCLE :: 0.1 // s (world) of the hatch's blink: shut, then open...
HATCH_SHUT :: 0.6 // ...for this much of it (0.06 s shut, 0.04 s open: 0.5 s and 0.33 s in a Hang Tap)

Run_Step :: struct {
	name: string,
	flip: bool,
}

LEVEL_RUN := [?]Run_Step{
	// Zone 1, the Meadow: a teach spot for each move.
	{name = "burrow"}, {name = "kerb ledge"}, {name = "smoothie corridor"},
	{name = "post"}, {name = "plank room"}, {name = "well"}, {name = "swing ledge"}, {name = "island"}, {name = "runway shelf"},
	{name = "post"}, {name = "dash pit"}, {name = "charge shaft"}, {name = "hatch"}, {name = "thump pit"},
	{name = "checkpoint"},
	// Zone 2, the Cliffs: the disc and the dashes.
	{name = "shrine well"}, {name = "crawl wall"}, {name = "cliff post"}, {name = "low roof canyon"},
	{name = "cliff post"}, {name = "canyon glide"},
	{name = "cliff post"}, {name = "dash wall"}, {name = "smoothie drop"},
	{name = "cliff post"}, {name = "wind bridge"},
	{name = "checkpoint"},
	// Zone 3, the Lake.
	{name = "lake shore"}, {name = "sealed grotto"}, {name = "lake basin"}, {name = "nibbly tunnel"},
	{name = "lake post"}, {name = "shock gate"}, {name = "diving bell"}, {name = "vortex door"},
	{name = "lake exit"},
	{name = "checkpoint"},
	// Zone 4, the Storm works.
	{name = "storm gate"}, {name = "switch drop"}, {name = "smoothie ladder"},
	{name = "storm post"}, {name = "thump door"}, {name = "spike well"}, {name = "strong dig"},
	{name = "storm post"}, {name = "wind shaft"}, {name = "ghost stairs"}, {name = "storm deck"},
	{name = "storm lift"}, {name = "storm arena"},
	{name = "goal"},
}

place_chunk :: proc(out: ^[MAX_LEVEL_CHUNKS]Placed_Chunk, n: ^int, i: int, flip: bool, x, y: ^f32) {
	c := CHUNKS[i]
	out[n^] = {i, x^, y^, flip}
	n^ += 1
	x^ += c.w
	y^ += flip ? -c.rise : c.rise
}

// The main run's chunks, placed.
run_plan :: proc() -> (out: [MAX_LEVEL_CHUNKS]Placed_Chunk, n: int) {
	x, y: f32
	for st in LEVEL_RUN {
		i := chunk_index(st.name)
		assert(i >= 0, st.name)
		place_chunk(&out, &n, i, st.flip, &x, &y)
	}
	return
}

// The chunks for a seed, placed: the start at x 0 with its floor at y 0.
// Seed 0 (MAIN_RUN) is the main run; any other is a remix.
level_plan :: proc(seed: u32) -> (out: [MAX_LEVEL_CHUNKS]Placed_Chunk, n: int) {
	if seed == MAIN_RUN do return run_plan()
	g := Rng{seed ~ 0xA5A5_1234}
	x, y: f32
	place := place_chunk
	place(&out, &n, chunk_index("start"), false, &x, &y)
	last := -1
	prev_diff := 0
	for zone, zi in LEVEL_ZONES {
		// The zone's door (the Cliffs: the disc), then its chunks.
		for c, i in CHUNKS do if c.kind == .Intro && c.zone == zone {
			place(&out, &n, i, false, &x, &y)
			break
		}
		generic := 0
		zone_y := y
		used: bit_set[0 ..< 128] // (the Lake and the Storm works never repeat a room)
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
			// (Nothing fits the curve, say the Storm's climbs out of the
			// floor's span: any difficulty.)
			for pass in 0 ..< 2 do if m == 0 do for c, i in CHUNKS {
				if c.kind != .Plain || i == last || (zone == .Lake || zone == .Storm) && i in used || pass == 0 && (c.diff > want || c.diff < want - 1) do continue
				if c.zone != .Any && c.zone != zone do continue
				if c.zone == .Any && (generic >= LEVEL_GENERIC_MAX || zone == .Storm) do continue // (the Storm works: its own rooms only)
				if c.wet != (zone == .Lake) do continue // (the Lake: lake rooms only, so it's one body of water)
				flip := c.flippable && rng_int(&g, 2) == 1
				r := flip ? -c.rise : c.rise
				// (The Storm works is a climb: up to STORM_CLIMB over its door.)
				out_of_span := zone == .Storm ? y + r < zone_y - STORM_CLIMB || y + r > zone_y : abs(y + r) > LEVEL_FLOOR_SPAN
				if out_of_span {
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
			if CHUNKS[cands[j]].zone == .Any do generic += 1
			used += {cands[j]}
		}
		for c, i in CHUNKS do if c.kind == .Outro && c.zone == zone {
			place(&out, &n, i, false, &x, &y)
			break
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
	lv.done, lv.time, lv.pass_speed, lv.time_up = false, 0, 0, false
	lv.passed, lv.rings, lv.pass_at, lv.miss_at = {}, 0, 0, 0
	lv.disc_at = {}
	lv.race_at, lv.yield = 0, 0
	lv.cue_t, lv.cue_lit, lv.cue_ticks, lv.cue_at = -1, false, 0, 0
	lv.practice, lv.practice_n, lv.practice_skip = {}, 0, false
	// The level's box: from above the highest floor to below the lowest.
	lo_y, hi_y: f32
	end_x: f32
	for p in lv.placed[:lv.n] {
		c := CHUNKS[p.chunk]
		exit := p.y + (p.flip ? -c.rise : c.rise)
		lo_y = min(lo_y, p.y, exit)
		hi_y = max(hi_y, p.y, exit, p.y + c.deep)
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
	teach_build(s)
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

// A new remix seed from the old one and the clock (never 0: that's the
// main run).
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

// The goal: three Lollipops, rings turning on stems. Going through any one
// of them (while it's open) ends the level; all three in one jump is the
// bonus. They sit on the arc of a full jump at critical speed taken
// GOAL_TAKEOFF u into the goal chunk: the first near its top, the second
// on the way down, the third (on a nub of a stem) just before landing.
// Each turns a little behind the one before, so the openings run down the
// row at the speed you fly it: time the jump to the first, and the others
// open as you get to them.
GOAL_RINGS :: 3
ARENA_W :: 30 // u: the storm arena (Saggy's room), before the goal
ARENA_GATE :: 5 // u into it: the boss gate (the post's before it)
GOAL_W :: 44 // u: the goal chunk (a runway, the rings, room to land)
GOAL_TAKEOFF :: 10 // u into the chunk: where that jump leaves the ground
// (Ring 3 sits on the ground, its middle a ring's radius up: rolling
// through it counts. Measured on the critical jump at 13.5 u/s.)
GOAL_ARC :: [GOAL_RINGS]Vec2{{10, 10.35}, {15.5, 6.4}, {19.0, GOAL_RING}} // each ring: u past the takeoff, and its middle's height over the floor
GOAL_ARRIVE :: [GOAL_RINGS]f32{0.78, 1.26, 1.53} // s after the takeoff that jump reaches each
GOAL_SYNC_RATE :: 6 // 1/s: how fast the rings' turn eases onto your run
GOAL_YIELD_REACH :: 2.5 // u: ring 3 turns edge-on for a roller this close
GOAL_YIELD_RATE :: 12 // 1/s
PRACTICE_HIGH :: 4 // u: a practice Lollipop's middle, up a jump
LAKE_PRACTICE_H :: 2.6 // u over the bank: where the fountain throws you across
GOAL_TURN :: 1.6 // rad/s of turn (the open moments come every pi / GOAL_TURN s)
GOAL_RING :: 1.0 // u: a ring's radius
GOAL_BOUNCE :: 6 // u/s at least, back off a ring's face
GOAL_EDGE_ON :: 0.45 // a ring counts as edge-on (you can go through) while its drawn width is under this

goal_ring_center :: proc(s: ^State, i: int) -> Vec2 {
	arc := GOAL_ARC
	return s.level.ring_feet[i] - {0, arc[i].y}
}

// How wide ring i looks (0 = edge-on, 1 = a full circle), on the world's
// clock (a Hang Tap slows it too). Each is behind the first by its arrival.
goal_ring_width :: proc(s: ^State, i := 0) -> f32 {
	arrive := GOAL_ARRIVE
	phase := -GOAL_TURN * (arrive[i] - arrive[0])
	w := ring_width(f32(s.world_time - s.level.race_at) * GOAL_TURN + phase)
	if i == GOAL_RINGS - 1 do w = math.lerp(w, f32(0.12), s.level.yield)
	return w
}

// A turning ring's drawn width at turn angle a. (Cubed: it lingers
// edge-on, open about half the time, and snaps through its face; Mark: a
// plain turn was blocked most of the time.)
ring_width :: proc(a: f32) -> f32 {
	c := abs(math.cos(a))
	return 0.95 * c * c * c + 0.12
}

// A practice Lollipop's width (each turns on its own phase).
practice_width :: proc(s: ^State, i: int) -> f32 {
	return ring_width(f32(s.world_time) * GOAL_TURN + f32(i) * 1.1)
}

add_practice :: proc(c: ^Chunk_Builder, foot: Vec2, h: f32) {
	lv := &c.s.level
	if lv.practice_n >= MAX_PRACTICE do return
	f := cb_point(c, foot)
	lv.practice[lv.practice_n] = {center = f - {0, h}, foot = f}
	lv.practice_n += 1
}

// The race start: on the goal's runway, before the takeoff mark, heading
// for it, the rings' turn eases onto your run, so that if you keep your
// speed and jump at the mark, each one opens as you get to it. And ring 3
// turns edge-on for a roller on the ground, so rolling through it always
// finishes.
goal_sync :: proc(s: ^State, dt: f32) {
	lv := &s.level
	b := &s.ball
	if lv.ring_feet[0] == {} || !goal_open(s) do return
	arc := GOAL_ARC
	arrive := GOAL_ARRIVE
	mark := lv.ring_feet[0].x - arc[0].x
	strip := mark - GOAL_TAKEOFF
	d := mark - b.pos.x
	if b.grounded && b.vel.x > 1 && b.pos.x > strip - 4 && d > 0 && !lv.done {
		// Ring 1 edge-on (its turn at pi/2) when you'd reach it.
		want := s.world_time + f64(d / b.vel.x + arrive[0]) - f64(math.PI / 2 / GOAL_TURN)
		// (Its turn repeats every pi / GOAL_TURN: ease toward the nearest
		// one, so it never spins round to catch up.)
		period := f64(math.PI / GOAL_TURN)
		diff := want - lv.race_at
		diff -= period * math.round(diff / period)
		lv.race_at += diff * f64(min(GOAL_SYNC_RATE * dt, 1))
	}
	// Ring 3 yields to a roller.
	r3 := goal_ring_center(s, GOAL_RINGS - 1)
	near := b.grounded && b.vel.x * (r3.x - b.pos.x) > 0 && abs(r3.x - b.pos.x) < GOAL_YIELD_REACH
	target: f32 = near ? 1 : 0
	lv.yield += (target - lv.yield) * min(GOAL_YIELD_RATE * dt, 1)
}

// The takeoff cue: how long till you reach the mark, and the countdown
// ticks (3, rising, the last on the mark) while you're at critical speed.
goal_cue :: proc(s: ^State) {
	lv := &s.level
	b := &s.ball
	if lv.ring_feet[0] == {} do return
	if !goal_open(s) {
		lv.cue_t, lv.cue_lit = -1, false
		return
	}
	arc := GOAL_ARC
	mark := lv.ring_feet[0].x - arc[0].x
	d := mark - b.pos.x
	coming := b.grounded && b.vel.x > 1 && d > -0.3 && d < GOAL_TAKEOFF + 4 && !lv.done
	lv.cue_lit = coming && is_critical(s)
	if !coming {
		if d > GOAL_TAKEOFF + 4 || b.vel.x < 0 do lv.cue_ticks, lv.cue_at = 0, 0 // (away: the next approach starts over)
		lv.cue_t = -1
		return
	}
	lv.cue_t = max(d, 0) / b.vel.x
	if !lv.cue_lit do return
	TICKS :: [3]f32{0.4, 0.2, 0}
	ticks := TICKS
	for lv.cue_ticks < 3 && lv.cue_t <= ticks[lv.cue_ticks] + 0.001 {
		lv.cue_ticks += 1
		buzz(s, .Cue_Tick, f32(lv.cue_ticks) / 3)
		if lv.cue_ticks == 3 do lv.cue_at = s.frame_time
	}
	if d <= 0 && lv.cue_at == 0 do lv.cue_at = s.frame_time
}

level_tick :: proc(s: ^State, dt: f32) {
	lv := &s.level
	if !lv.on do return
	if !lv.done && !lv.show.on {
		lv.time += dt // (the show stops the clock)
		if !s.run.stage do s.run.zone_time[current_zone(s)] += dt
	}
	teach_tick(s, dt)
	if lim := s.tuning.logic.time_limit; lim > 0 && !lv.done && lv.time >= lim && !lv.time_up {
		lv.time_up = true
		note_input(s, "level: time up")
	}
	x := s.ball.pos.x
	defer lv.prev_x = x
	if s.life.dying do return
	if lv.disc_at != {} && !lv.has_disc && linalg.length(s.ball.pos - lv.disc_at) < DISC_PICKUP_REACH + ball_radius(s) {
		lv.has_disc, lv.disc_got_at = true, s.frame_time
		look_impact(&s.look, {0, 1}, 10, s.tuning.look)
		buzz(s, .Checkpoint)
		note_input(s, "level: the DISC")
		if s.tuning.logic.disc_show do show_start(s)
	}
	goal_sync(s, dt)
	goal_cue(s)
	for &p, i in lv.practice[:lv.practice_n] {
		cross := (lv.prev_x - p.center.x) * (x - p.center.x) <= 0 && lv.prev_x != x
		if !cross || p.passed || abs(s.ball.pos.y - p.center.y) >= GOAL_RING - ball_radius(s) * 0.3 do continue
		if practice_width(s, i) < GOAL_EDGE_ON {
			p.passed, p.pass_at = true, s.frame_time
			buzz(s, .Fanfare, 1.0 / GOAL_RINGS)
			note_input(s, "level: practice Lollipop %v", i + 1)
		} else {
			b := &s.ball
			back := lv.prev_x < p.center.x ? f32(-1) : 1
			b.pos.x = p.center.x + back * 0.05
			b.vel = {back * max(abs(b.vel.x) * 0.5, GOAL_BOUNCE), min(b.vel.y, -GOAL_BOUNCE * 0.6)}
			b.grounded = false
			b.burst_t, b.dash_t = 0, 0
			p.miss_at = s.frame_time
			look_impact(&s.look, {-back, 0}, 12, s.tuning.look)
			buzz(s, .Enemy_Bounce)
			note_input(s, "level: bounced off practice Lollipop %v", i + 1)
			x = b.pos.x
		}
	}
	for i in 0 ..< GOAL_RINGS {
		if !goal_open(s) do break // (folded down: Saggy's still about)
		ring := goal_ring_center(s, i)
		crossed := (lv.prev_x - ring.x) * (x - ring.x) <= 0 && lv.prev_x != x
		inside := abs(s.ball.pos.y - ring.y) < GOAL_RING - ball_radius(s) * 0.3
		if !crossed || !inside || lv.passed[i] do continue
		if goal_ring_width(s, i) < GOAL_EDGE_ON {
			lv.passed[i] = true
			lv.rings += 1
			lv.pass_at = s.frame_time
			if !lv.done {
				lv.done, lv.done_at = true, s.frame_time
				lv.pass_speed = linalg.length(s.ball.vel)
			}
			buzz(s, .Fanfare, f32(lv.rings) / GOAL_RINGS) // (a bigger one for each)
			goal_slow_mo(s)
			note_input(s, "level: Lollipop %v (%v) in %.1f s at %.1f u/s", i + 1, lv.rings, lv.time, linalg.length(s.ball.vel))
		} else if !lv.done {
			// Into a ring's face: it bounces you back (and you try again).
			// (Once you've finished, a closed one just lets you by.)
			b := &s.ball
			back := lv.prev_x < ring.x ? f32(-1) : 1
			b.pos.x = ring.x + back * 0.05
			b.vel = {back * max(abs(b.vel.x) * 0.5, GOAL_BOUNCE), min(b.vel.y, -GOAL_BOUNCE * 0.6)}
			b.grounded = false
			b.burst_t, b.dash_t = 0, 0
			lv.miss_at = s.frame_time
			look_impact(&s.look, {-back, 0}, 12, s.tuning.look)
			buzz(s, .Enemy_Bounce)
			note_input(s, "level: bounced off Lollipop %v", i + 1)
			x = b.pos.x
			break
		}
	}
}

// A pit: below the level's bottom is a splat.
level_fell :: proc(s: ^State) -> bool {
	return s.level.on && s.ball.pos.y > s.room.lo.y + s.room.size.y + 1
}

// The Lollipops: stems with rings over them that turn (drawn as ellipses
// that narrow and widen). Brighter while open; gold once gone through.
draw_goal :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on do return
	for i in 0 ..< GOAL_RINGS {
		up := goal_rise(s, i) // (folded down while Saggy's about, then springing up)
		if up <= 0.01 do continue
		foot := lv.ring_feet[i]
		draw_lollipop(r, s, foot + (goal_ring_center(s, i) - foot) * up, foot, goal_ring_width(s, i), lv.passed[i], lv.miss_at)
	}
	for p, i in lv.practice[:lv.practice_n] {
		draw_lollipop(r, s, p.center, p.foot, practice_width(s, i), p.passed, p.miss_at)
	}
}

// One Lollipop: its stem (if its ring is off the ground), a glow, and the
// ring at its width; brighter while open, gold once gone through.
draw_lollipop :: proc(r: ^sdl.Renderer, s: ^State, center, foot_w: Vec2, wx: f32, passed: bool, miss_at: f64) {
	k := px_per_u(s)
	foot := world_to_px(s, foot_w)
	ring := world_to_px(s, center)
	col := passed ? [4]f32{1, 0.95, 0.55, 1} : [4]f32{0.55, 0.95, 1, 0.95}
	if ring.y + GOAL_RING * k < foot.y - 1 do thick_line(r, foot, ring + {0, GOAL_RING * k}, 0.14 * k, {0.6, 0.65, 0.75, 0.8})
	soft_ellipse(r, ring, {1.4 * k, 0}, {0, 1.4 * k}, {col.r, col.g, col.b, 0.25}, {col.r, col.g, col.b, 0})
	if !passed && wx < GOAL_EDGE_ON do col = {0.75, 1, 1, 1} // open: brighter
	if f32(s.frame_time - miss_at) < 0.2 do col = {1, 1, 1, 1} // just bounced off: a flash
	// The glint: as its open moment comes round, a star flashes on it.
	if g := s.tuning.juice.glint; s.tuning.juice.on && g > 0 && !passed && wx < GOAL_EDGE_ON {
		k2 := 1 - (wx - 0.12) / (GOAL_EDGE_ON - 0.12) // (0.12: its narrowest)
		starburst(r, s, ring + {0, -GOAL_RING * k * 0.7}, 0.45 * k * g, 1.2 * k2 * k2)
	}
	N :: 32
	prev: Vec2
	for j in 0 ..= N {
		a := f32(j) / N * math.TAU
		p := ring + Vec2{math.cos(a) * wx, math.sin(a)} * GOAL_RING * k
		if j > 0 do thick_line(r, prev, p, max(0.14 * k, thin_line(s)), col)
		prev = p
	}
}

// What's painted on the goal's ground (drawn after the rock, which is
// drawn again over the water): the race flag, a black and white checkered
// strip along the whole goal platform, and the takeoff cue, a ghost
// up-arrow where the triple's jump leaves (at critical speed).
draw_goal_ground :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || lv.ring_feet[0] == {} do return
	arc := GOAL_ARC
	k := px_per_u(s)
	defer draw_goal_cue(r, s, lv.ring_feet[0] - {arc[0].x, 0})
	if !s.tuning.juice.on || !s.tuning.juice.flag do return
	x0 := lv.ring_feet[0].x - arc[0].x - GOAL_TAKEOFF // the whole goal platform (Mark)
	x1 := x0 + GOAL_W
	y := lv.ring_feet[0].y
	SQ :: 0.5 // u: a square
	n := int((x1 - x0) / SQ)
	for i in 0 ..< n do for row in 0 ..< 2 {
		col := (i + row) % 2 == 0 ? [4]f32{0.95, 0.95, 0.95, 1} : [4]f32{0.08, 0.08, 0.1, 1}
		fill_rect(r, world_to_px(s, {x0 + f32(i) * SQ, y + f32(row) * SQ}), {SQ * k + 0.5, SQ * k + 0.5}, col)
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
// like a coin, in his colours, with a soft glow. Its sign: the two-finger
// spread (the gesture that makes it), pulsing under it.
draw_disc_pickup :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || lv.disc_at == {} || lv.has_disc do return
	k := px_per_u(s)
	t := f32(s.world_time)
	c := world_to_px(s, lv.disc_at + {0, 0.15 * math.sin(t * 2.2)})
	lt := &s.tuning.look
	// Its altar: a low slab under it (not solid).
	stone := world_to_px(s, lv.disc_at + {-0.6, 1.0})
	fill_rect(r, stone, {1.2 * k, 0.3 * k}, STONE * 0.6 + {0, 0, 0, 0.4})
	soft_ellipse(r, c, {1.3 * k, 0}, {0, 1.3 * k}, {0.6, 0.85, 1, 0.22}, {0.6, 0.85, 1, 0})
	wx := max(abs(math.cos(t * 1.8)), 0.12)
	soft_ellipse(r, c, {0.75 * k * wx, 0}, {0, 0.22 * k}, lt.color_rim, lt.color_core)
	// The spread: two arrows pushed apart under it, side to side, again and again.
	grow := min(math.mod(t, 1.4) / 0.6, 1)
	spread_sign(r, world_to_px(s, lv.disc_at + {0, 0.6}), {1, 0}, 0.65 * k, max(0.06 * k, thin_line(s)), {0.7, 0.9, 1, 0.55 + 0.25 * math.sin(t * 5)}, grow)
}

// The shrine: a ring of stone doorways (the checkpoint's, in a circle),
// seen from the side. Roll in through the left doorway and out the right;
// the middle doorway faces you, so you see the disc through it, and the
// far one shows behind. Drawn in two parts: the far stones (before
// Squishy) and the near ones (after him), so he goes inside the ring.
SHRINE_H :: 2.2 // u: post height
SHRINE_SIDE :: 2.5 // u from the middle to a side doorway

shrine_foot :: proc(s: ^State) -> (Vec2, bool) {
	lv := &s.level
	if !lv.on || lv.disc_at == {} do return {}, false
	return lv.disc_at + {0, 1.3}, true
}

shrine_stone :: proc(shade: f32) -> [4]f32 {
	c := STONE * shade
	c.a = 1
	return c
}

// A post (x the middle, w wide) standing on foot.y, h tall.
shrine_post :: proc(r: ^sdl.Renderer, s: ^State, foot: Vec2, x, w, h, shade: f32) {
	p := world_to_px(s, {x - w * 0.5, foot.y - h})
	fill_rect(r, p, Vec2{w, h} * px_per_u(s), shrine_stone(shade))
}

shrine_lintel :: proc(r: ^sdl.Renderer, s: ^State, foot: Vec2, x0, x1, h, shade: f32) {
	k := px_per_u(s)
	p := world_to_px(s, {x0, foot.y - h - LINTEL_H})
	fill_rect(r, p, Vec2{x1 - x0, LINTEL_H} * k, shrine_stone(shade * 0.9))
	fill_rect(r, p, Vec2{x1 - x0, 0.08} * k, shrine_stone(shade * 1.15)) // its lit top
}

draw_shrine_back :: proc(r: ^sdl.Renderer, s: ^State) {
	foot, ok := shrine_foot(s)
	if !ok do return
	k := px_per_u(s)
	cx := foot.x
	// The far doorway (smaller, higher: further off) and the far ring's posts.
	far := foot - {0, 0.35}
	fh: f32 = SHRINE_H * 0.8
	for dx in ([?]f32{-1.6, -0.55, 0.55, 1.6}) do shrine_post(r, s, far, cx + dx, POST_W * 0.8, fh, 0.45)
	shrine_lintel(r, s, far, cx - 0.85, cx + 0.85, fh, 0.45)
	// Inside: a glow while the disc is there.
	if !s.level.has_disc {
		gl := 0.25 + 0.08 * math.sin(f32(s.frame_time) * 3)
		soft_ellipse(r, world_to_px(s, foot - {0, SHRINE_H * 0.5}), {2.2 * k, 0}, {0, 1.6 * k}, {0.6, 0.85, 1, gl}, {0.6, 0.85, 1, 0})
	}
	// The side doorways' back posts (as a checkpoint's).
	for side in ([?]f32{-1, 1}) {
		x := cx + side * SHRINE_SIDE
		shrine_post(r, s, foot - {0, 0.05}, x - side * POST_OFF, POST_W, SHRINE_H - 0.12, 0.7)
	}
}

draw_shrine_front :: proc(r: ^sdl.Renderer, s: ^State) {
	foot, ok := shrine_foot(s)
	if !ok do return
	cx := foot.x
	// The side doorways: near post and lintel.
	for side in ([?]f32{-1, 1}) {
		x := cx + side * SHRINE_SIDE
		shrine_post(r, s, foot, x + side * POST_OFF, POST_W, SHRINE_H, 1)
		shrine_lintel(r, s, foot, x - LINTEL_W * 0.5, x + LINTEL_W * 0.5, SHRINE_H, 1)
	}
	// The near doorway, facing you: the disc shows through it.
	for dx in ([?]f32{-1.05, 1.05}) do shrine_post(r, s, foot + {0, 0.2}, cx + dx, POST_W * 1.4, SHRINE_H + 0.2, 1.05)
	shrine_lintel(r, s, foot + {0, 0.2}, cx - 1.45, cx + 1.45, SHRINE_H + 0.2, 1.05)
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
	text_mid(r, s, s.screen.x * 0.5, y + ts * 3.6, "STRETCH TWO FINGERS", 1.2, {1, 1, 1, a * 0.9})
	text_mid(r, s, s.screen.x * 0.5, y + ts * 5.2, "APART IN THE AIR", 1.2, {1, 1, 1, a * 0.9})
}

// Through the ring: a burst of the Hang Tap's star from Squishy.
draw_goal_burst :: proc(r: ^sdl.Renderer, s: ^State) {
	lv := &s.level
	if !lv.on || !lv.done do return
	age := f32(s.frame_time - lv.pass_at)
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
	if lv.rings > 1 do text_mid(r, s, s.screen.x * 0.5, s.screen.y * 0.3 + text_scale(s) * 8 * 4.8, fmt.ctprintf("x%d", lv.rings), 2.5, {1, 0.95, 0.55, 1})
}

_ :: linalg

CUE_REST :: 1.2 // u: the arrow's height, lit and waiting
CUE_LOW :: 0.35 // u: squashed down, on the mark
CUE_FULL :: 2.6 // u: sprung
CUE_SQUASH :: 0.7 // s before the mark it starts squashing
CUE_W :: 0.9 // u wide

// The takeoff cue: a ghost up-arrow standing on the checkered ground at
// the mark. Too slow: flat, grey and still. At critical speed and coming:
// lit, squashing down and shaking harder as you near the mark, then on
// the mark it springs to full height (a small overshoot, then settles):
// jump. Gold after a triple.
draw_goal_cue :: proc(r: ^sdl.Renderer, s: ^State, mark: Vec2) {
	lv := &s.level
	k := px_per_u(s)
	t := f32(s.frame_time)
	h: f32 = 0.3
	shake: f32
	col := [4]f32{0.7, 0.72, 0.78, 0.35} // grey: too slow
	if lv.rings >= GOAL_RINGS {
		h, col = CUE_FULL, {1, 0.9, 0.5, 0.7}
	} else if lv.cue_at > 0 {
		// Sprung: a damped spring from the squash to full, overshooting.
		u := f32(s.frame_time - lv.cue_at)
		h = CUE_FULL + (CUE_LOW - CUE_FULL) * math.exp(-u * 9) * math.cos(u * 26)
		col = {0.85, 1, 1, 0.75}
	} else if lv.cue_lit {
		q := clamp(lv.cue_t / CUE_SQUASH, 0, 1) // 1 far, 0 on the mark
		h = CUE_LOW + (CUE_REST - CUE_LOW) * q
		shake = (1 - q) * (1 - q) * 0.12 * math.sin(t * (40 + 50 * (1 - q)))
		col = {0.75, 1, 1, 0.45 + 0.3 * (1 - q)}
	}
	base := mark + {shake, 0}
	// The arrow: a shaft, and a head on top (the head keeps its size).
	head := min(h, 0.8)
	shaft := h - head
	sw := f32(CUE_W * 0.36)
	if shaft > 0 do fill_rect(r, world_to_px(s, base + {-sw * 0.5, -shaft}), {sw * k, shaft * k}, col)
	tip := world_to_px(s, base + {0, -h})
	l := world_to_px(s, base + {-CUE_W * 0.5, -shaft})
	rr := world_to_px(s, base + {CUE_W * 0.5, -shaft})
	thick_line(r, l, tip, max(0.12 * k, thin_line(s)), col)
	thick_line(r, rr, tip, max(0.12 * k, thin_line(s)), col)
	thick_line(r, l, rr, max(0.12 * k, thin_line(s)), col)
}
