package game

import "core:math"

/*
The camera.

Sideways it leads where Squishy is going: the lead eases toward his
velocity (so a turnaround swings the view across instead of snapping), and
a small dead zone keeps tiny moves from shifting the screen. Up and down it
works like Super Mario World: in the air it holds the height of the last
floor (jumps don't bob the screen) unless Squishy leaves a window around
the middle; landing eases it to the new floor. Falling fast, the window's
bottom rises so you see where you'll land. The farther Squishy is from
where the camera wants him, the faster it follows (bursts and dashes).
Last-resort guards keep him off the sides (camera_edge_margin) and the
bottom (camera_ball_max_y, iOS Reachability).
*/

Camera :: struct {
	lead:      f32,  // u ahead of the ball the camera aims, eased
	floor_y:   f32,  // the camera y that the last floor wants
	has_floor: bool,
	floor_frac: f32, // how far down the screen the ball sat on that floor (0..1)
	floor_ball: f32, // the ball's y on that floor (a fall is measured from it)
	vy:        f32, // u/s: the camera's up-down speed (its changes are capped: camera_accel_y)
}

camera_reset :: proc(s: ^State, at: Vec2) {
	s.cam = {}
	s.camera = at
}

// The view's size in u; a nominal phone before the first frame is drawn
// (tests without a screen).
camera_view :: proc(s: ^State) -> Vec2 {
	return s.screen.x > 0 ? view_size(s) : {s.tuning.view_short, s.tuning.view_short * 2.17}
}

// Held sideways (the screen wider than tall)?
landscape :: proc(s: ^State) -> bool {
	return s.screen.x > s.screen.y
}

// The framing for how the phone is held: upright the camera_* numbers,
// sideways camera_land.
camera_shape :: proc(s: ^State) -> Camera_Shape {
	t := &s.tuning
	if landscape(s) do return t.camera_land
	return {t.camera_lookahead, t.camera_lead_max, t.camera_ground_y, t.camera_window_top, t.camera_window_bottom, t.camera_ball_max_y}
}

// Where the lead wants to be for a sideways speed.
camera_lead_for :: proc(s: ^State, vx: f32) -> f32 {
	shape := camera_shape(s)
	m := shape.lead_max
	return clamp(vx * shape.lookahead, -m, m)
}

// How far behind its target the camera settles when the target moves at
// speed v (dead zone plus the follow's lag; the follow rate grows with
// the distance, so it's the root of v = (follow + catchup*e) * e).
camera_lag_for :: proc(s: ^State, v: f32) -> f32 {
	v := abs(v)
	if v < 0.01 do return 0
	k, c := max(s.tuning.camera_follow, 0.1), s.tuning.camera_catchup
	e := c > 0 ? (-k + math.sqrt(k * k + 4 * c * v)) / (2 * c) : v / k
	return e + s.tuning.camera_dead_zone * min(v, 1) // (no jump in the fence at a crawl)
}

// Where Squishy settles relative to the screen's center at sideways speed
// vx with the lead as it is now, in u (negative = left of it). The thumb
// fence measures from here.
camera_rest_offset :: proc(s: ^State, vx: f32) -> f32 {
	return math.sign(vx) * camera_lag_for(s, vx) - s.cam.lead
}

// Eases x toward target: past the dead zone, at follow + catchup per u of
// distance (1/s).
camera_ease :: proc(x: ^f32, target, dead, follow, catchup, dt: f32) {
	err := target - x^
	e := abs(err) - dead
	if e <= 0 do return
	x^ += math.sign(err) * e * min((follow + catchup * e) * dt, 1)
}

camera_tick :: proc(s: ^State, dt: f32) {
	t := &s.tuning
	b := &s.ball
	c := &s.cam
	view := camera_view(s)
	// The targets stay inside the room when it's bigger than the view (the
	// camera itself isn't clamped, so a guard below never fights it).
	room :: proc(s: ^State, view: Vec2, i: int, x: f32) -> f32 {
		if s.screen.x <= 0 do return x
		lo, hi := s.room.lo[i] + view[i] * 0.5, s.room.lo[i] + s.room.size[i] - view[i] * 0.5
		return (lo + hi) * 0.5 if lo > hi else clamp(x, lo, hi)
	}
	// Keeps the ball off the bottom of the screen, even if that shows a
	// little below the floor. On iPhone a downward swipe that starts near
	// the bottom edge triggers Reachability (the screen drops by half),
	// and no app can opt out of it.
	shape := camera_shape(s)
	lowest := b.pos.y - (shape.ball_max_y - 0.5) * view.y

	// Sideways: ease the lead, then the camera toward ball + lead.
	c.lead += (camera_lead_for(s, b.vel.x) - c.lead) * min(t.camera_lead_rate * dt, 1)
	tx := room(s, view, 0, b.pos.x + c.lead)
	camera_ease(&s.camera.x, tx, t.camera_dead_zone, t.camera_follow, t.camera_catchup, dt)
	if abs(b.vel.x) < 0.5 && b.grounded {
		// At rest it slowly centers him again, so a thumb measures its
		// distance from the same spot every time (the thumb fence).
		camera_ease(&s.camera.x, tx, 0, t.camera_recenter, 0, dt)
	}

	// Up and down: a floor (or a wall Squishy is on) sets the height;
	// in the air it holds, inside the window.
	on_something := b.grounded || b.wall_side != 0
	if on_something || !c.has_floor {
		ground_y := b.pos.y - (shape.ground_y - 0.5) * view.y
		c.floor_y, c.has_floor = max(room(s, view, 1, ground_y), lowest), true
		c.floor_frac = 0.5 + (b.pos.y - c.floor_y) / view.y
		c.floor_ball = b.pos.y
	}
	// (Near the room's bottom the floor may already put him lower than the
	// window's bottom: a jump from there mustn't drag the view down.)
	top, bottom := shape.window_top, max(shape.window_bottom, c.floor_frac + 0.01)
	// (Measured from the floor he left, not from the held height: that's
	// dragged down as he falls, and measuring from it switched the lead
	// off and on every few frames, so the view lurched down in steps:
	// Mark's stutter thumping through the Meadow's breakables.)
	below_floor := b.pos.y > c.floor_ball + 1
	if b.vel.y > t.camera_fall_speed && !on_something && below_floor {
		// Falling fast, past the floor he left (not just coming down from
		// a jump): raise the window's bottom, so the view leads down.
		k := clamp((b.vel.y - t.camera_fall_speed) / max(t.camera_fall_full - t.camera_fall_speed, 0.1), 0, 1)
		bottom = math.lerp(bottom, t.camera_fall_y, k)
		top = min(top, bottom)
	}
	want := clamp(c.floor_y, b.pos.y - (bottom - 0.5) * view.y, b.pos.y - (top - 0.5) * view.y)
	if !on_something do c.floor_y = want // leaving the window drags the held height along
	// (The held floor height already allows for the room and the guard:
	// don't let the room's clamp pull a jump's view up.)
	ty := max(room(s, view, 1, want), min(want, c.floor_y), lowest)
	// Under a hatch (logic.odin): look up at it, so it and its lamps sit
	// clear of the HUD (it was right under the clock).
	if hy, ok := hatch_over(s); ok do ty = max(min(ty, hy + (0.5 - HATCH_SCREEN_Y) * view.y), lowest)
	y0 := s.camera.y
	camera_ease(&s.camera.y, ty, 0, t.camera_follow_y, t.camera_catchup, dt)
	// The ease's speed jumps when its target does (a landing sets a new
	// floor, a drop-through or a thump starts a fall): in one frame the view
	// went from still to 0.4..1.4 u a refresh, a lurch (Mark's hitch report,
	// 2026-12-18). Its speed eases in and out instead.
	if a := t.camera_accel_y; a > 0 && dt > 0 {
		// Falling faster than the view toward the bottom guard (a thump at
		// 32 u/s): brake in time to match him before the guard has to snap
		// (Mark's 4th report: the one lurch left, at the thump pit).
		if gap, closing := y0 - lowest, b.vel.y - c.vy; closing > 0 && s.screen.x > 0 {
			a = max(a, closing * closing / (2 * max(gap, 0.05)) * 1.25)
		}
		v := (s.camera.y - y0) / dt
		c.vy += clamp(v - c.vy, -a * dt, a * dt)
		s.camera.y = y0 + c.vy * dt
	}

	if s.screen.x <= 0 do return
	// Last-resort guards. Keep the ball off either side, so the move zone
	// on that side is never squeezed against the screen's edge (past the
	// room's edge is drawn solid)...
	if m := t.camera_edge_margin; m > 0 {
		reach := (0.5 - min(m, 0.5)) * view.x
		s.camera.x = clamp(s.camera.x, b.pos.x - reach, b.pos.x + reach)
	}
	// ...and off the bottom.
	if s.camera.y < lowest {
		c.vy = max(c.vy, (lowest - y0) / max(dt, 1e-4))
		s.camera.y = lowest
	}
}

HATCH_SCREEN_Y :: 0.36 // how far down the screen a hatch's bottom sits, looking up at it

// The bottom of a hatch over Squishy, near enough to look up at.
hatch_over :: proc(s: ^State) -> (y: f32, ok: bool) {
	b := s.ball.pos
	for k in s.room.blocks[:s.room.block_n] do if is_hatch(k) {
		bot := k.rect.y + k.rect.h
		if b.x >= k.rect.x - 1 && b.x <= k.rect.x + k.rect.w + 1 && b.y > bot - 1 && b.y < bot + 9 do return bot, true
	}
	return 0, false
}
