/*
The test room: one closed box with a floor, walls and a ceiling, a
staircase of platforms one jump apart, a narrow shaft (same-wall and
opposite-wall jumps), a dais with a one-kick enemy, a clear runway to build
up to critical speed, a low overhang (kick the ceiling), an updraft (the
disc sails up it) and a two-kick spiked enemy up high.

Coordinates in u, y down. Edit the numbers here to reshape the room.
*/
package game

Rect :: struct {
	x, y, w, h: f32,
}

MAX_SOLIDS :: 32
MAX_UPDRAFTS :: 4

Updraft :: struct {
	area:  Rect,
	speed: f32, // u/s of air moving up
}

Room :: struct {
	size:       Vec2,
	start:      Vec2,
	solids:     [MAX_SOLIDS]Rect,
	solid_n:    int,
	updrafts:   [MAX_UPDRAFTS]Updraft,
	updraft_n:  int,
	wall_aids:  bool, // show the wall learning aids (glow, climb/leap arrows): early levels only
}

build_room :: proc(s: ^State) {
	r := &s.room
	r^ = {}
	r.size = {64, 32}
	r.start = {20, 29.5}
	r.wall_aids = true // the sandbox teaches wall jumps

	// Shell. The floor's top is at y = 30.
	add_solid(r, {0, 30, 64, 2})  // floor
	add_solid(r, {0, 0, 64, 2})   // ceiling (underside at y = 2)
	add_solid(r, {0, 0, 2, 32})   // left wall
	add_solid(r, {62, 0, 2, 32})  // right wall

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

	// A low overhang on the runway: kick its ceiling from below (or bonk
	// on it with a high jump).
	add_solid(r, {39, 25, 5, 1})

	// The right: a wall to bounce or wall-jump between, and an updraft past
	// it for the disc.
	add_solid(r, {48, 18, 4, 1})
	add_solid(r, {52, 6, 1, 18})
	add_updraft(r, {{55, 4, 5, 26}, 11})

	spawn_enemy(s, {pos = {28, 28.45}, x0 = 25.6, x1 = 30.4, spiked = false})
	spawn_enemy(s, {pos = {31, 11.45}, x0 = 28, x1 = 35, spiked = true})
}

add_solid :: proc(r: ^Room, rect: Rect) {
	if r.solid_n >= MAX_SOLIDS do return
	r.solids[r.solid_n] = rect
	r.solid_n += 1
}

add_updraft :: proc(r: ^Room, u: Updraft) {
	if r.updraft_n >= MAX_UPDRAFTS do return
	r.updrafts[r.updraft_n] = u
	r.updraft_n += 1
}

in_rect :: proc(rect: Rect, p: Vec2) -> bool {
	return p.x >= rect.x && p.x <= rect.x + rect.w && p.y >= rect.y && p.y <= rect.y + rect.h
}

// The air's velocity at p (u/s): updrafts blow up (negative y).
wind_at :: proc(s: ^State, p: Vec2) -> Vec2 {
	w: Vec2
	for u in s.room.updrafts[:s.room.updraft_n] {
		if in_rect(u.area, p) do w.y -= u.speed
	}
	return w
}

// The point of a rect closest to p.
closest_point :: proc(rect: Rect, p: Vec2) -> Vec2 {
	return {clamp(p.x, rect.x, rect.x + rect.w), clamp(p.y, rect.y, rect.y + rect.h)}
}
