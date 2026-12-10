/*
The central game state and the fixed-tick clock.

State is plain data; nothing in it points at SDL. Physics runs in fixed
ticks of 1/sim_hz seconds whatever the frame rate; drawing runs every frame.

World coordinates are in u with y pointing down, the same way up as the
screen, so a swipe's direction is used as-is.
*/
package game

import "core:fmt"
import "core:math/linalg"

import "../gestures"

Vec2 :: [2]f32

MAX_TICKS_PER_FRAME :: 16 // after a long stall, drop time rather than spiral

Form :: enum u8 {
	Ball,
	Disc, // airborne frisbee: tilt steers
	Duck, // spin on the ground: a flat slide
}

Ball :: struct {
	pos, vel:     Vec2,
	form:         Form,
	tilt:         f32, // disc tilt in degrees (gestures.DISC_TILTS)
	grounded:     bool,
	ground_n:     Vec2, // the surface we're on, normal pointing at us
	wall_side:    int, // -1 touching a wall on the left, +1 right, 0 none
	ceiling:      bool,
	move:         f32, // -1, 0, +1: what the fingers (or keys) ask for
	move_far:     f32, // 0 to 1: how far from Squishy that finger is (braking strength)
	skidding:     bool, // turning round at speed (for the squash, once)
	fence_pt:     f32, // pt from Squishy to the farthest thumb pushing the way he goes (0 = none, keys)
	coyote_t:     f32, // s left in which a ground jump still works after rolling off an edge
	wall_coyote_t: f32, // s left in which a wall jump still works after leaving a wall...
	wall_last:    int,  // ...that wall's side (-1 left, +1 right)...
	wall_x:       f32,  // ...and its surface's x
	wall_stick_t: f32,  // s spent holding away from a wall while stuck to it
	kick_cd:      f32,
	pending_kick: Vec2, // a swipe waiting for a target (buffer)
	pending_t:    f32,
	kick:         Swipe_Info, // the swipe being acted on
	jump:         Swipe_Info, // the swipe that launched the current jump: while
	                          // its finger keeps going, the jump grows (kick.odin)
	jump_t:       f32, // s since the jump started
	jump_v:       f32, // launch speed given so far (grows with the swipe)
	jump_base:    f32, // the launch speed's base (hop), before swipe length
	coast_t:      f32, // s of no friction left after letting go of a direction
	hang_t:       f32, // s of hang left (hang tap)
	used_hang:    bool,
	hang_finger:  u64, // the touch that began the hang
	charge_finger: u64, // a finger held on Squishy's column on the ground (dash charge)
	charge_t:     f32,
	dash_t:       f32, // s of dash left (no gravity)
	burst_t:      f32, // s left of a hang move's burst: held at full speed, no gravity...
	burst_vel:    Vec2, // ...this velocity...
	burst_carry:  f32,  // ...then it eases to this speed along it
	burst_len:    f32,  // the burst's whole length (s), for drawing the streak
	burst_from:   Vec2, // where the last burst launched (drawing: the shockwave)...
	burst_at:     f64,  // ...and when (frame_time)
	used_double:  bool, // air moves spent this airtime
	used_dash:    bool,
	sliding:      bool, // wall slide
	disc_slide_t: f32,  // s left of the wall slide a disc flown into a wall turns into (no holding needed)
	thump:        bool, // ground thump under way (until it lands or hits an enemy)
	double_attack: bool, // rising from a double jump: hurts enemies it meets
	dash_dir:     Vec2, // the last dash's direction
	roll:         f32, // radians rolled, for drawing
	accel:        Vec2, // last tick's acceleration, for the wobble
	hit_flash:    f32, // s left of the "ouch" tint
}

Kick_Kind :: enum u8 {
	None,
	Ground,
	Jump_Fallback, // swipe up on the ground
	Same_Wall_Jump,
	Oppo_Wall_Jump,
	Wall_Bounce,
	Ceiling,
	Enemy,
	Double_Jump,
	Air_Dash,
	Ground_Dash,
	Hang,
	Hang_High_Jump,
	Hang_Oblique_Jump,
	Hang_Dash,
	Thump,
	Ledge_Pop,
}

// What a swipe was: where its finger started, which way, how far, and which
// finger (0 = gone or not a real touch).
Swipe_Info :: struct {
	finger: u64,
	from:   Vec2, // pt
	dir:    Vec2, // unit, as swiped (not snapped)
	len:    f32,  // pt when it fired
	hold:   f64,  // s held still before the stroke (charge fingers)
	charge: bool, // started on Squishy's column
}

INPUT_LOG_N :: 4

// One line of the overlay's input readout, newest first.
Input_Line :: struct {
	buf: [96]u8,
	n:   int,
	at:  f64,
}

// Notes what a touch was read as, for the overlay ("swipe N 85pt column
// hold 0.04s -> double jump"), so a playtest shows why a move did or
// didn't happen.
note_input :: proc(s: ^State, format: string, args: ..any) {
	for i := INPUT_LOG_N - 1; i > 0; i -= 1 do s.input_log[i] = s.input_log[i - 1]
	l := &s.input_log[0]
	l.n = len(fmt.bprintf(l.buf[:], format, ..args))
	l.at = s.frame_time
}

Kick_Log :: struct {
	kind:  Kind_Or_Kick,
	at:    f64, // frame_time
	point: Vec2, // where the kick landed, u
	dir:   Vec2,
}

Kind_Or_Kick :: union {
	Kick_Kind,
	gestures.Kind,
}

Haptic :: struct {
	intensity, sharpness: f32,
}

MAX_HAPTICS :: 8
LOG_N :: 6

State :: struct {
	tuning:      Tuning,
	room:        Room,
	ball:        Ball,
	enemies:     [MAX_ENEMIES]Enemy,
	look:        Look, // metaball body (metaball.odin); drawing only
	camera:      Vec2, // world point at the screen's center, u

	// Clock.
	tick:        u64,
	accumulator: f64,
	frame_time:  f64,
	world_time:  f64, // the world's clock: slows with the hang tap (world_scale)

	// Input.
	recognizer:  gestures.Recognizer,
	key_move:    f32, // desktop: arrow keys / A, D
	px_per_pt:   f32, // render pixels per point
	screen:      Vec2, // render pixels; draw() fills it in
	log:         [LOG_N]Kick_Log, // recent gestures and kicks, newest first
	input_log:   [INPUT_LOG_N]Input_Line, // what the touches were read as (debug overlay)
	last_tilt:   f32,
	haptics:     [MAX_HAPTICS]Haptic,
	haptic_n:    int,
	stats:       struct {
		kicks:     [Kick_Kind]int,
		defeated:  int,
		ouches:    int,
	},
}

init :: proc(s: ^State, t: Tuning) {
	s^ = {}
	s.tuning = t
	s.px_per_pt = 1
	gestures.init(&s.recognizer, t.gestures)
	build_room(s)
	reset_ball(s)
	look_init(&s.look, s.tuning.look)
}

reset_ball :: proc(s: ^State) {
	s.ball = {pos = s.room.start}
	s.camera = s.room.start
}

update :: proc(s: ^State, dt: f64) {
	s.frame_time += dt
	step := 1.0 / f64(s.tuning.sim_hz)
	s.accumulator += dt
	n := 0
	for s.accumulator >= step {
		tick(s, f32(step))
		s.accumulator -= step
		n += 1
		if n >= MAX_TICKS_PER_FRAME {
			s.accumulator = 0
			break
		}
	}
	look_update(s, f32(dt) * world_scale(s))
}

// How fast the world's clock runs: kick.hang_scale during a hang tap (heavy
// slow motion for everything, The Matrix style), else 1.
world_scale :: proc(s: ^State) -> f32 {
	return s.ball.hang_t > 0 ? s.tuning.kick.hang_scale : 1
}

tick :: proc(s: ^State, dt: f32) {
	s.tick += 1
	s.ball.move = move_intent(s)
	// Hang tap slow motion is the whole world's (enemies, wind, the goo),
	// not just Squishy's. Touch timing stays in real time.
	w := world_scale(s)
	s.world_time += f64(dt * w)
	ball_tick(s, dt)
	enemies_tick(s, dt * w)
	camera_tick(s, dt)
}

// Simple follow camera: eases toward the ball plus a little lookahead, and
// stays inside the room when the room is bigger than the view.
camera_tick :: proc(s: ^State, dt: f32) {
	b := &s.ball
	target := b.pos + b.vel * s.tuning.camera_lookahead
	k := min(s.tuning.camera_follow * dt, 1)
	s.camera += (target - s.camera) * k
	if s.screen.x > 0 {
		half := view_size(s) * 0.5
		for i in 0 ..< 2 {
			lo, hi := half[i], s.room.size[i] - half[i]
			s.camera[i] = (lo + hi) * 0.5 if lo > hi else clamp(s.camera[i], lo, hi)
		}
		// Keep the ball off the bottom of the screen, even if that shows a
		// little below the floor. On iPhone a downward swipe that starts near
		// the bottom edge triggers Reachability (the screen drops by half),
		// and no app can opt out of it; the jump is a swipe down, so keep
		// the thumb's natural spot well clear of that edge.
		// Keep the ball off either side too, so the move zone on that side
		// is never squeezed against the screen's edge (past the room's edge
		// is drawn solid).
		if m := s.tuning.camera_edge_margin; m > 0 {
			reach := (0.5 - min(m, 0.5)) * view_size(s).x
			s.camera.x = clamp(s.camera.x, b.pos.x - reach, b.pos.x + reach)
		}
		lowest := b.pos.y - (s.tuning.camera_ball_max_y - 0.5) * view_size(s).y
		s.camera.y = max(s.camera.y, lowest)
	}
}

// Pixels per u: the screen's short side shows view_short u. Held upright
// (portrait) you see more height; sideways (landscape), more width.
px_per_u :: proc(s: ^State) -> f32 {
	return min(s.screen.x, s.screen.y) / s.tuning.view_short
}

view_size :: proc(s: ^State) -> Vec2 {
	return s.screen / px_per_u(s)
}

world_to_px :: proc(s: ^State, p: Vec2) -> Vec2 {
	return (p - s.camera) * px_per_u(s) + s.screen * 0.5
}

haptic :: proc(s: ^State, intensity, sharpness: f32) {
	if !s.tuning.haptics || s.haptic_n >= MAX_HAPTICS do return
	s.haptics[s.haptic_n] = {intensity, sharpness}
	s.haptic_n += 1
}

take_haptics :: proc(s: ^State) -> []Haptic {
	n := s.haptic_n
	s.haptic_n = 0
	return s.haptics[:n]
}

log_event :: proc(s: ^State, k: Kind_Or_Kick, point: Vec2 = {}, dir: Vec2 = {}) {
	for i := LOG_N - 1; i > 0; i -= 1 do s.log[i] = s.log[i - 1]
	s.log[0] = {kind = k, at = s.frame_time, point = point, dir = dir}
}

ball_radius :: proc(s: ^State) -> f32 {
	r := s.tuning.ball.radius
	if s.ball.form == .Duck do r *= s.tuning.disc.duck_radius
	return r
}

speed :: proc(v: Vec2) -> f32 {
	return linalg.length(v)
}
