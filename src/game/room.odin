/*
The test room: one closed box with a floor, walls and a ceiling, a
staircase of platforms one jump apart, a narrow shaft (same-wall and
opposite-wall jumps), a dais with a one-kick enemy, a clear runway to build
up to critical speed, a low overhang (kick the ceiling), an updraft floor to
ceiling (the disc sails up it and is pinned to the ceiling), a sidewind
across the top (a vertical disc sails right on it), a two-kick spiked
enemy up high, spikes on the overhang, a checkpoint and two semisolid platforms. West of the shaft: the water
room.

Coordinates in u, y down. Edit the numbers here to reshape the room.
*/
package game

Rect :: struct {
	x, y, w, h: f32,
}

MAX_SOLIDS :: 256
MAX_WINDS :: 12
MAX_CHECKPOINTS :: 24
MAX_SPIKES :: 64
MAX_SEMIS :: 48
MAX_WATERS :: 24
MAX_FLOWS :: 24
MAX_BLOCKS :: 256
MAX_BUMPERS :: 6
MAX_LIVE :: MAX_SOLIDS + MAX_BLOCKS

// A zone of moving air: an updraft (vel up) or a sidewind (vel sideways).
// The disc feels all of it (it sails); the round ball a little.
Wind :: struct {
	area: Rect,
	vel:  Vec2, // u/s of the air, y down (an updraft is {0, -speed})
	pull: f32,  // a disc riding it is pulled toward its middle line this hard (1/s^2 per u): an
	            // updraft's x, a sidewind's y. 0 = no middle (a level-wide wind): an updraft
	            // lets you steer freely, a sidewind ride holds the height you're at
	disc_only: bool, // a breath only a sail catches: the ball (and a duck) feel nothing
}

Room :: struct {
	lo:         Vec2, // the room's top-left corner (the water room reaches west past x 0)
	size:       Vec2,
	start:      Vec2,
	warp:       Vec2, // the debug warp's drop point (overlay corner button)
	water_spawn: Vec2, // the H2O debug button's drop point, by the water
	solids:     [MAX_SOLIDS]Rect,
	solid_n:    int,
	semis:      [MAX_SEMIS]Rect, // semisolid (jump-through) platforms: only their top is solid, from above
	semi_n:     int,
	waters:     [MAX_WATERS]Rect, // water: its top is the surface
	water_n:    int,
	flows:      [MAX_FLOWS]Flow, // moving water: currents, upwellings, fountains, vortices (water.odin)
	flow_n:     int,
	winds:      [MAX_WINDS]Wind,
	wind_n:     int,
	checkpoints: [MAX_CHECKPOINTS]Vec2, // a post's foot, on a floor: touch it to respawn there (heals)
	checkpoint_n: int,
	spikes:     [MAX_SPIKES]Spikes, // touching them hurts (health.spikes_kill: kills)
	spike_n:    int,
	wall_aids:  bool, // show the wall learning aids (glow, climb/leap arrows): early levels only...
	wall_aids_x1: f32, // ...west of this x (0: everywhere; a level: the Meadow's stretch)
	lab:        Vec2, // the LAB debug button's drop point: the platform lab
	blocks:     [MAX_BLOCKS]Block, // platforms with a behavior: breakable, crumbling, springs, ice (blocks.odin)
	block_n:    int,
	bumpers:    [MAX_BUMPERS]Bumper,
	bumper_n:   int,
	seesaws:    [MAX_SEESAWS]Seesaw, // (movers.odin)
	seesaw_n:   int,
	weights:    [MAX_WEIGHTS]Weight, // (weight.odin)
	weight_n:   int,
	lab2:       Vec2, // the LAB button's second drop point: the moving platforms
	lab3:       Vec2, // ...and third: level logic
	channel:    [Channel]bool, // level logic: which channels are on (logic.odin)...
	channel_t:  [Channel]f32,  // ...s left on a button's...
	channel_len: [Channel]f32, // ...out of this many
	// Everything solid right now: the solids, then the blocks that are
	// there (live_block: which block, -1 for a plain solid). Rebuilt when a
	// block breaks, falls or grows back (refresh_live).
	live:       [MAX_LIVE]Rect,
	live_block: [MAX_LIVE]int,
	live_n:     int,
}

build_room :: proc(s: ^State) {
	s.remains = {} // (corpses don't outlast the room)
	s.boss = {} // (an arena chunk sets him up)
	if s.run.stage {
		build_stage(s) // the title's (demo.odin)
		return
	}
	if s.level.on {
		build_level(s)
		return
	}
	r := &s.room
	r^ = {}
	r.lo = {-64, 0}
	r.size = {304, 32} // the platform labs reach east past x 64, to x 240
	r.start = {20, 29.5}
	r.warp = {16, 5} // in the sidewind's band, at its upwind end
	r.wall_aids = true // the sandbox teaches wall jumps

	// Shell. The floor's top is at y = 30. The main room is x 0..64; the
	// water room is x -64..0, through an opening at the top of the shaft.
	add_solid(r, {-64, 30, 129, 2}) // floor (the lab's ice is the next bit of it)
	add_solid(r, {-64, 0, 304, 2})  // ceiling (underside at y = 2)
	add_solid(r, {0, 8, 2, 24})     // the main room's left wall, open above y 8
	add_solid(r, {62, 0, 2, 22})    // right wall, open at the floor: the way into the lab
	add_solid(r, {-64, 0, 2, 32})   // the water room's far wall

	build_water_room(r)

	// The shaft at the far left: a pillar 3 u from the left wall, for
	// same-wall and opposite-wall jumps. Roll in under it (a 3 u gap), climb
	// out the top onto the ledge.
	add_solid(r, {5, 8, 1.5, 19})
	add_solid(r, {6.5, 8, 4, 1}) // ledge at the shaft's top

	// A staircase of platforms, each 3 u above the last: one full jump
	// (swipe and hold) apiece, no double jump needed.
	add_solid(r, {9, 27, 4, 1})
	add_solid(r, {14, 24, 4, 1})
	add_solid(r, {19, 21, 4, 1})
	add_solid(r, {13, 18, 4, 1})
	add_solid(r, {19, 15, 5, 1})
	add_solid(r, {27, 12, 9, 1}) // the spiked enemy's beat

	// A one-step dais just left of the middle, with the plain enemy on it.
	// From the middle, the floor runs clear to the right: room to roll up to
	// critical speed for a higher jump.
	add_solid(r, {25, 29, 6, 1})

	// Semisolid platforms over the runway: jump up through them from below,
	// land on top, swipe S on them to drop through.
	add_semi(r, {32.5, 27, 5, 0.35})
	add_semi(r, {33.5, 24, 4, 0.35})

	// A low overhang on the runway: kick its ceiling from below (or bonk
	// on it with a high jump).
	add_solid(r, {39, 25, 5, 1})
	// Spikes on its top: land on it and you're hurt (the fail loop's test).
	add_spikes(r, {39.5, 24.55, 4, 0.45}, {0, -1})

	// The right: a wall to bounce or wall-jump between, and an updraft past
	// it for the disc.
	add_solid(r, {48, 18, 4, 1})
	add_spikes(r, {48.5, 19, 3, 0.45}, {0, 1}) // ceiling spikes under it
	add_solid(r, {52, 6, 1, 18})
	// It runs floor to ceiling, so a flat disc riding it up is pressed onto
	// the ceiling and stays a disc.
	add_wind(r, {{55, 2, 5, 28}, {0, -11}, 8, false})

	// A sidewind across the top of the room, blowing right: from the spiked
	// enemy's platform, jump up into it and go disc tilted right side down
	// (the riding pose): it carries you right, over the wall's top and into
	// the updraft. Tilt the other way to drop out of it.
	add_wind(r, {{12, 2, 42, 6}, {10, 0}, 14, false})

	// A checkpoint on the step under the spiked enemy's ledge (retry the
	// sidewind from there). The level's start is the implicit first
	// checkpoint: no post there.
	add_checkpoint(r, {21.5, 15})

	spawn_enemy(s, {pos = {28, 28.45}, x0 = 25.6, x1 = 30.4, spiked = false})
	spawn_enemy(s, {pos = {31, 11.45}, x0 = 28, x1 = 35, spiked = true})
	// Underwater: a plain one on the seabed (shock it) and a spiked one
	// (the shock only stuns it).
	spawn_enemy(s, {pos = {-28, 29.45}, x0 = -31, x1 = -25, spiked = false})
	spawn_enemy(s, {pos = {-17, 29.45}, x0 = -20, x1 = -14, spiked = true})
	build_lab(r) // (after the rest: the checkpoints keep their numbers)
	refresh_live(r)
}

// A strip of spikes, in whole 1 u tiles (a block's size), two teeth each:
// area, and the way they point (away from the floor,
// ceiling or wall they sit on: {0,-1} on a floor, {0,1} under a ceiling,
// {±1,0} on a wall).
Spikes :: struct {
	area:  Rect,
	point: Vec2,
}

add_spikes :: proc(r: ^Room, rect: Rect, point: Vec2) {
	if r.spike_n >= MAX_SPIKES do return
	r.spikes[r.spike_n] = {rect, point}
	r.spike_n += 1
}

add_checkpoint :: proc(r: ^Room, foot: Vec2) {
	if r.checkpoint_n >= MAX_CHECKPOINTS do return
	r.checkpoints[r.checkpoint_n] = foot
	r.checkpoint_n += 1
	add_semi(r, checkpoint_lintel(foot)) // you can stand on its lintel (land on it from above)
}

// The water room, west of the shaft: climb the shaft, go left through the
// opening onto a short ledge, drop to the east bank (at the waterline),
// then into the water. Banks at the waterline at both ends (getting in and
// hopping out at the corner), semisolids above it (water to air and back).
build_water_room :: proc(r: ^Room) {
	add_solid(r, {-4, 8, 6, 1})      // the ledge through the opening
	add_solid(r, {-12, 14, 10, 16})  // east bank, top at the waterline
	r.water_spawn = {-7, 13.5}
	add_semi(r, {-9.5, 11, 3, 0.35}) // a step back up to the ledge
	add_solid(r, {-62, 14, 8, 16})   // west bank, top at the waterline
	add_water(r, {-54, 14, 42, 16})  // the water: surface at y 14
	add_semi(r, {-44, 10.5, 6, 0.35})
	add_semi(r, {-29, 10.5, 6, 0.35})
	add_semi(r, {-35, 7.5, 6, 0.35}) // beside the fountain (it throws you up past it)

	// Four kinds of water, east to west (the way you swim in):
	// placid by the east bank, with a semisolid underwater to stand on...
	add_semi(r, {-21, 23, 5, 0.35})
	// ...a current flowing west through the middle (swim under or over it)...
	add_flow(r, {kind = .Current, area = {-34, 17, 12, 7}, vel = {-6, 0}})
	// ...an upwelling from the seabed to the surface, and a fountain above
	// it that throws you up (onto the semisolid at y 7.5)...
	add_flow(r, {kind = .Current, area = {-40, 14, 5, 16}, vel = {0, -10}})
	add_flow(r, {kind = .Fountain, area = {-40, 6, 5, 8}, vel = {0, -16}})
	// ...and a whirlpool in the west end: a funnel from the surface down to
	// a spout in a shelf, swinging you side to side as it pulls you down,
	// then spitting you out into a chamber under the shelf. Near the top a
	// few strokes get you out; deeper, there's no way back. From the
	// chamber an upwelling at its east end takes you back up.
	add_flow(r, {kind = .Whirlpool, area = {-51.5, 14, 7, 10}, core = 0.6, swing_top = 2.2, swing_bottom = 0.6, pull_top = 1, pull_bottom = 3.5})
	add_solid(r, {-54, 24, 4.8, 1})   // the shelf, west of the spout...
	add_solid(r, {-46.8, 24, 4.3, 1}) // ...and east of it (a gap for the way back up)
	add_solid(r, {-41, 24, 1, 6})     // the chamber's east wall
	add_flow(r, {kind = .Current, area = {-49.2, 24, 2.4, 2.5}, vel = {0, 12}}) // the spout spits you down
	add_flow(r, {kind = .Current, area = {-42.5, 22, 1.5, 8}, vel = {0, -9}}) // the way back up
	// (A Vortex, a spiral in the screen's plane, is kept for later levels.)
}

add_flow :: proc(r: ^Room, f: Flow) {
	if r.flow_n >= MAX_FLOWS do return
	r.flows[r.flow_n] = f
	r.flow_n += 1
}

add_water :: proc(r: ^Room, rect: Rect) {
	if r.water_n >= MAX_WATERS do return
	r.waters[r.water_n] = rect
	r.water_n += 1
}

// The water p is in, if any.
water_at :: proc(s: ^State, p: Vec2) -> (Rect, bool) {
	for w in s.room.waters[:s.room.water_n] do if in_rect(w, p) do return w, true
	return {}, false
}

add_semi :: proc(r: ^Room, rect: Rect) {
	if r.semi_n >= MAX_SEMIS do return
	r.semis[r.semi_n] = rect
	r.semi_n += 1
}

add_solid :: proc(r: ^Room, rect: Rect) {
	if r.solid_n >= MAX_SOLIDS do return
	r.solids[r.solid_n] = rect
	r.solid_n += 1
}

add_wind :: proc(r: ^Room, w: Wind) {
	if r.wind_n >= MAX_WINDS do return
	r.winds[r.wind_n] = w
	r.wind_n += 1
}

in_rect :: proc(rect: Rect, p: Vec2) -> bool {
	return p.x >= rect.x && p.x <= rect.x + rect.w && p.y >= rect.y && p.y <= rect.y + rect.h
}

// The sidewind zone p is in (the strongest sideways one), if any.
sidewind_at :: proc(s: ^State, p: Vec2) -> (z: Wind, ok: bool) {
	for w in s.room.winds[:s.room.wind_n] {
		if !in_rect(w.area, p) || abs(w.vel.x) <= abs(w.vel.y) do continue
		if !ok || abs(w.vel.x) > abs(z.vel.x) do z, ok = w, true
	}
	return
}

// The updraft (or downdraft) zone p is in, if any.
updraft_at :: proc(s: ^State, p: Vec2) -> (z: Wind, ok: bool) {
	for w in s.room.winds[:s.room.wind_n] {
		if in_rect(w.area, p) && abs(w.vel.y) > abs(w.vel.x) do return w, true
	}
	return
}

// The air's velocity at p (u/s, y down). ball: as the round ball feels it
// (not the disc-only breaths).
wind_at :: proc(s: ^State, p: Vec2, ball := false) -> Vec2 {
	w: Vec2
	for z in s.room.winds[:s.room.wind_n] {
		if in_rect(z.area, p) && !(ball && z.disc_only) do w += z.vel
	}
	return w
}

// The point of a rect closest to p.
closest_point :: proc(rect: Rect, p: Vec2) -> Vec2 {
	return {clamp(p.x, rect.x, rect.x + rect.w), clamp(p.y, rect.y, rect.y + rect.h)}
}

// The platform lab, east of the main room through the gap at the bottom of
// its right wall: the platform types, one after another.
build_lab :: proc(r: ^Room) {
	r.lab = {67, 29.5}
	add_solid(r, {108, 0, 2, 22}) // the wall between the two labs, open at the floor
	// Ice: the floor's next 10 u. Roll on, try to stop. Above it a floating
	// ice block: kick it N from below (or S standing on it, or thump it):
	// it cracks, and the third hit breaks it.
	add_block(r, .Ice, {65, 30, 10, 2})
	add_block(r, .Ice, {69, 25.5, 3, 1}, hits = 3)
	add_solid(r, {75, 30, 165, 2}) // on under the other two labs
	// A wall of breakable blocks across the way (kick E, dash or ram it;
	// or jump over), and a shelf overhead, two rows deep: kick N from
	// below, or thump down from on top. Its left half is weak (a thump
	// digs through both rows), its right half strong (banded: one row a
	// thump, and a pop back up).
	add_breakables(r, {78, 27, 1, 3})
	add_breakables(r, {81, 24, 2, 2})
	add_strongs(r, {83, 24, 2, 2})
	// Over a spike pit (the checkpoint's before it): two clouds that poof
	// away and come back, and between them cracked stone that crumbles for
	// good (back when you respawn).
	add_checkpoint(r, {86, 30})
	add_spikes(r, {88, 29.55, 10, 0.45}, {0, -1})
	add_block(r, .Cloud, {88.5, 26, 2.5, 0.5})
	add_block(r, .Crumble, {92, 25, 2.5, 0.5})
	add_block(r, .Cloud, {95.5, 26, 2.5, 0.5})
	// A spring: a plain bounce is about 9 u; with an up-swipe as you land
	// (or just after), about 13, enough for the ledge on the far wall.
	add_block(r, .Spring, {100, 29.5, 2, 0.5})
	add_solid(r, {104, 18, 4, 1})
	// From that ledge a climb on clouds (keep moving: they poof) up to a
	// dark cloud that stays: rest there (a checkpoint). Landing on it makes
	// it rain beneath: a downdraft that pushes you down.
	add_block(r, .Cloud, {99, 14.5, 2.5, 0.5})
	add_block(r, .Cloud, {94.5, 11.5, 2.5, 0.5})
	add_block(r, .Cloud, {99, 8.5, 2.5, 0.5})
	add_block(r, .Storm, {91, 6, 4, 0.5})
	add_checkpoint(r, {92, 6}) // (its lintel clear of where you land, coming from the right)
	// Bumpers over the pit: jump into one from a crumbling platform.
	add_bumper(r, {91, 20}, 0.8)
	add_bumper(r, {96.5, 18.5}, 0.8)
	build_lab2(r)
	build_lab3(r)
}

// The moving-platform lab, through the gap under the first lab's far wall:
// belts, a seesaw, a pool with a raft, then movers up to the top.
build_lab2 :: proc(r: ^Room) {
	r.lab2 = {111, 29.5}
	add_solid(r, {170, 0, 2, 22}) // the wall to the logic lab, open at the floor
	// Belts: the floor runs back at you (push through it), then a raised
	// belt runs your way (ride it, or roll with it: faster).
	add_belt(r, {112, 30, 7, 0.8}, -4)
	add_belt(r, {120, 26.5, 6, 1}, 7)
	// A seesaw: your weight tips it toward you; jump from it to the shelf.
	// Thump an end to slam it.
	add_seesaw(r, {131, 27}, 3.5)
	add_solid(r, {140, 20.5, 2.5, 1}) // high, so a thrown enemy passes under it
	// The kettlebell on its right end (weight.odin): thump the left end and
	// stay on it; the bell pops up, drops back and throws you up and out to
	// the high ledge on the left.
	add_weight(r, {133.8, 27 - WEIGHT_RADIUS - 0.001}, 4) // resting on it
	add_solid(r, {111, 19.5, 8, 1})
	// A pool: a raft floats on it, and the current near the top carries it
	// (and you) across. Or ride the shuttle over it.
	add_solid(r, {141, 26, 1, 4})
	add_solid(r, {157, 26, 1, 4})
	add_water(r, {142, 26.5, 15, 3.5})
	add_flow(r, {kind = .Current, area = {142, 26.5, 15, 1.5}, vel = {2, 0}})
	add_raft(r, {143, 26, 3, 0.6})
	add_mover(r, {143, 21, 3, 0.5}, {mode = .Shuttle, a = {143, 21}, b = {152, 21}, period = 8})
	add_checkpoint(r, {163.5, 30})
	// Up: an elevator, a ledge, a Ferris wheel of three planks, then a ride
	// platform that carries you back west over the pool to the top ledge.
	add_mover(r, {158.5, 29.5, 2.5, 0.5}, {mode = .Shuttle, a = {158.5, 29.5}, b = {158.5, 17}, period = 7})
	add_solid(r, {165, 17, 5, 1})
	for i in 0 ..< 3 {
		add_mover(r, {0, 0, 2.5, 0.5}, {mode = .Loop, a = {161.5, 10}, radius = 3, period = 9, phase = f32(i) / 3})
	}
	add_mover(r, {152, 7, 3, 0.5}, {mode = .Ride, a = {152, 7}, b = {141, 7}}) // stops 1 u short of the ledge: roll straight on
	add_solid(r, {135, 7, 5, 1})
	add_checkpoint(r, {137.5, 7})
}

// The level-logic lab, through the gap under the moving-platform lab's far
// wall: a one-way wall, a switch box and its red/blue blocks, ghost blocks,
// a timed button, a thump plate and its door, and a boss gate.
build_lab3 :: proc(r: ^Room) {
	r.lab3 = {174, 29.5}
	add_solid(r, {238, 0, 2, 32}) // the far wall
	// A one-way wall: through it east, not back (the arrows).
	add_one_way(r, {177, 2, 1, 28}, 1)
	// A switch box over the floor: bonk it from below (or kick it) and
	// red/blue flip. ON: a red bridge over the spikes, and the blue wall
	// past them is gone.
	add_switch(r, {181, 26, 1, 1}, .Red)
	add_toggles(r, {179, 21, 5, 1}, .Red, false) // blue, out of reach: shows OFF at a glance
	add_spikes(r, {184, 29.55, 10, 0.45}, {0, -1})
	add_toggles(r, {184, 27, 10, 1}, .Red, true)
	add_toggles(r, {195, 22, 1, 8}, .Red, false)
	add_checkpoint(r, {196.8, 30})
	// Ghost blocks over spikes, in a wave: wait for one to come, hop on,
	// keep going before it goes. ON, a red shuttle runs over them too.
	add_spikes(r, {198, 29.55, 14, 0.45}, {0, -1})
	for i in 0 ..< 4 do add_ghost(r, {199 + f32(i) * 3.5, 27, 2, 1}, 3, 0.55, -f32(i) * 0.25)
	add_mover(r, {199, 23, 2.5, 0.5}, {mode = .Shuttle, a = {199, 23}, b = {209.5, 23}, period = 7, chan = .Red})
	// A button: for 12 s green steps lead up to a ledge. There a thump
	// plate opens the purple door below for good.
	add_plate(r, .Button, {213.5, 29.85, 2, 0.15}, .Green)
	add_toggles(r, {216.5, 27, 2, 1}, .Green, true)
	add_toggles(r, {219, 24, 2, 1}, .Green, true)
	add_toggles(r, {221.5, 21, 2, 1}, .Green, true) // (add_plate's hold sets a button's own time)
	add_solid(r, {224, 18, 5, 1})
	add_plate(r, .Plate, {225.5, 17.85, 2, 0.15}, .Purple)
	add_solid(r, {230, 2, 1, 20}) // over the door
	add_toggles(r, {230, 22, 1, 8}, .Purple, false)
	// The boss gate: walk into it, it opens; once you're through it shuts.
	add_solid(r, {234, 2, 1, 20})
	add_gate(r, {234, 22, 1, 8})
	add_checkpoint(r, {236.5, 30})
}
