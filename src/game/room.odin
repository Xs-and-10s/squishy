/*
The test room: one closed box with a floor, walls and a ceiling, a few
platforms, a low overhang (kick the ceiling), a narrow shaft (wall-jumps
and ricochets), an updraft (the disc sails up it) and two dummy enemies,
one of them spiked.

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
}

build_room :: proc(s: ^State) {
	r := &s.room
	r^ = {}
	r.size = {64, 32}
	r.start = {26, 29}

	// Shell.
	add_solid(r, {0, 30, 64, 2}) // floor (top at y = 30)
	add_solid(r, {0, 0, 64, 2})  // ceiling (bottom at y = 2)
	add_solid(r, {0, 0, 2, 32})  // left wall
	add_solid(r, {62, 0, 2, 32}) // right wall

	// The shaft: a pillar 5 u from the left wall. Drop in from the ledge
	// above, climb out with wall-jumps or ricochets, or roll out under it.
	add_solid(r, {7, 10, 1.5, 17})
	add_solid(r, {10, 10, 9, 1}) // ledge over the shaft's mouth

	// A low overhang: room to kick its ceiling from below.
	add_solid(r, {20, 25, 10, 1})

	// Platforms up to the right.
	add_solid(r, {34, 22, 6, 1})
	add_solid(r, {43, 17, 6, 1})
	add_solid(r, {28, 13, 9, 1}) // the spiked enemy patrols here
	add_solid(r, {19, 18, 5, 1})

	// A wall pair on the right for bouncing between, with the updraft
	// between them.
	add_solid(r, {52, 6, 1, 18})
	add_updraft(r, {{55, 4, 5, 26}, 11})

	spawn_enemy(s, {pos = {40, 29.45}, x0 = 33, x1 = 50, spiked = false})
	spawn_enemy(s, {pos = {32, 12.45}, x0 = 29, x1 = 36, spiked = true})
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
