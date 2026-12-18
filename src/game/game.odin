/*
The central game state and the fixed-tick clock.

State is plain data; nothing in it points at SDL. Physics runs in fixed
ticks of 1/sim_hz seconds whatever the frame rate; drawing runs every frame.

World coordinates are in u with y pointing down, the same way up as the
screen, so a swipe's direction is used as-is.
*/
package game

import "core:fmt"
import "core:math"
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
	snap:         Vec2, // u: drawn this far from pos, easing to 0 (a snap like a ledge pop slides instead of jumping)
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
	drag_dir:     Vec2, // a held thumb's pull down in the air, waiting to land (duck or drop)...
	drag_t:       f32,  // ...for this many more s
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
	hang_wait_finger: u64, // a column touch in the air, waiting to rest (or tap) into a hang...
	hang_wait_t0: f64,     // ...since then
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
	wall_splat_t: f32,  // s left stuck to a wall flown into (ball.wall_splat)
	dive_t:       f32,  // s left a downward stroke may sink faster than sink_max
	disc_slide_t: f32,  // s left of the wall slide a disc flown into a wall turns into (no holding needed)
	thump:        bool, // ground thump under way (until it lands or hits an enemy)
	double_attack: bool, // rising from a double jump: hurts enemies it meets
	super_rise:   bool, // rising from a super jump: breaks the breakables it hits
	dash_dir:     Vec2, // the last dash's direction
	roll:         f32, // radians rolled, for drawing
	accel:        Vec2, // last tick's acceleration, for the wobble
	hit_flash:    f32, // s left of the "ouch" tint
	drop_t:       f32, // s left dropping through semisolid platforms (they're ignored)
	in_water:     bool, // center in water (water.odin)
	stroke_cd:    f32,  // s until the next stroke...
	stroke_queue: int,  // ...strokes waiting for it (a chained swipe)...
	stroke_dir:   Vec2, // ...and which way
	shock_cd:     f32,  // s until the next shock (water.odin)
	shock_finger: u64,  // a finger on Squishy's column in water: shocks on its lift...
	shock_t0:     f64,  // ...down since (frame time)...
	shock_shown:  bool, // ...and its build-up has shown (the haptic tick)
	shock_fx:     f32,  // s since the last shock (its ring), < 0 = none
	spring_t:     f32,  // s left to boost a spring's bounce with an up-swipe
	on_ice:       bool, // standing on ice (blocks.ice_grip)
	bumped:       bool, // the burst under way is a bumper's (not an attack)
	vortex:       int,  // caught in a vortex's eye: its flow index + 1 (0 = none)...
	vortex_dir:   Vec2, // ...the way he was going when it caught him (a Shock blows him on that way)
	whirl:        int,  // in a whirlpool: its flow index + 1 (0 = none)...
	whirl_phase:  f32,  // ...where in the swing (sin = side, cos < 0 = the back half)
	ride:         int,  // standing on a moving block (mover, belt, raft): its index + 1 (0 = none)...
	ride_saw:     int,  // ...or a seesaw: its index + 1
	saw_stick:    f32,  // s a thump on a seesaw keeps you planted (no slide)
	on_top:       bool, // standing on a top-only block (S drops through)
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
	Drop, // swipe S on a semisolid platform: drop through
	Stroke,      // a swipe in water
	Surface_Hop, // an up-stroke at the surface: out of the water
	Shock,       // a column touch in water: the jellyfish sting
	Super_Jump,  // charged, then N/NE/NW on the ground
	Break,        // a kick broke a breakable block
	Spring,       // bounced off a spring
	Spring_Boost, // ...with an up-swipe: higher
	Bumper,       // knocked away by a bumper
	Switch,       // a kick flipped a switch box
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

LOG_N :: 6

State :: struct {
	tuning:      Tuning,
	room:        Room,
	ball:        Ball,
	enemies:     [MAX_ENEMIES]Enemy,
	boss:        Boss, // Saggy, in the storm arena (boss.odin)
	look:        Look, // metaball body (metaball.odin); drawing only
	camera:      Vec2, // world point at the screen's center, u
	cam:         Camera, // the camera's own state (camera.odin)
	life:        Life,   // health, checkpoint, the splat (health.odin)
	impact:      Impact, // hit-stop, shake, flash (juice.odin)
	remains:     Remains, // hit bits, popped juice, corpses, bubbles (deaths.odin)
	flair:       Flair,   // kick stars, speed trails, chain tones (flair.odin)
	shards:      [SHARD_N]Shard, // bits of broken blocks (blocks.odin)
	shard_next:  int,

	// Clock.
	tick:        u64,
	accumulator: f64,
	frame_stats: Frame_Stats,
	hitch:       Hitch_Log, // slow frames and lurches, with what was going on (hitch.odin; debug overlay)
	display_hz:  f64, // the screen's refresh rate (the app sets it; 0 = unknown): frame times snap to it
	frame_time:  f64,
	world_time:  f64, // the world's clock: slows with the hang tap (world_scale)
	flash:       f32, // the Storm works' lightning, 1 at the strike, fading (zones.odin)
	flash_at:    f64, // world_time of the next strike

	// Input.
	recognizer:  gestures.Recognizer,
	key_move:    f32, // desktop: arrow keys / A, D
	px_per_pt:   f32, // render pixels per point
	screen:      Vec2, // render pixels; draw() fills it in
	safe:        [4]f32, // pt the system needs at the left, top, right, bottom (notch, rounded corners, home bar); the app fills it in
	log:         [LOG_N]Kick_Log, // recent gestures and kicks, newest first
	input_log:   [INPUT_LOG_N]Input_Line, // what the touches were read as (debug overlay)
	last_tilt:   f32,
	haptics:     [MAX_HAPTICS]Haptic,
	haptic_n:    int,
	haptic_state: Haptic_State, // the ongoing ones (haptics.odin)
	sfx:         [MAX_SFX]Sfx, // this frame's sounds (sound.odin)...
	sfx_n:       int,
	bed:         Sound_Bed, // ...and what the continuous ones should be doing
	audio_latency: f32,  // s from a sound to the ears (the app fills it in; debug overlay)
	audio_bluetooth: bool,
	tune:        Tune, // the live tuning panel (tune.odin)
	pixel:       Pixel_Target,
	light:       Light_Target, // the light map (color.odin) // the pixelated look's low-res target (pixel.odin)
	level:       Level, // the vertical slice's generated level (level.odin); off = the sandbox
	run:         Run,   // the frame around it: title, pause, end screen (frame.odin)
	stats:       struct {
		kicks:     [Kick_Kind]int,
		defeated:  int,
		broken:    int, // breakable blocks
		ouches:    int,
	},
}

init :: proc(s: ^State, t: Tuning) {
	s^ = {}
	s.tuning = t
	s.px_per_pt = 1
	s.accumulator = 0.5 / f64(t.sim_hz) // (half a tick: see snap_frame)
	gestures.init(&s.recognizer, t.gestures)
	build_room(s)
	reset_ball(s)
	look_init(&s.look, s.tuning.look)
}

reset_ball :: proc(s: ^State) {
	s.ball = {pos = s.room.start, shock_fx = -1}
	camera_reset(s, s.room.start)
}

// A frame's measured time, snapped to a whole number of the screen's
// refreshes when it's within VSYNC_SNAP of one. The clock's jitter (a frame
// of 16.5 ms, then 16.8) otherwise tips the fixed step's leftover over a
// tick's edge every so often: 1 tick one frame, 3 the next, a visible
// stutter (Mark, 2026-12-13). Snapped, a 60 Hz screen gets exactly 2 ticks
// a frame; a really slow frame still counts as 2 (or 3...) refreshes.
VSYNC_SNAP :: 0.25 // of a refresh: a frame measured within this of a whole number of them snaps
// (on a phone the frame callback itself wanders by a ms or two: Mark still
// saw hitches with 0.5 ms, 2026-12-13)

snap_frame :: proc(dt, hz: f64) -> f64 {
	if hz <= 0 do return dt
	n := math.round(dt * hz)
	if n >= 1 && abs(dt - n / hz) < VSYNC_SNAP / hz do return n / hz
	return dt
}

// Frame pacing, for the debug overlay: what the last few seconds' frames
// looked like.
Frame_Stats :: struct {
	window:    f64, // s into this window (FRAME_WINDOW)
	jitter:    f64, // the most a frame's measured time was off its snapped time (s)
	hitches:   int, // frames longer than 1.5 refreshes (dropped)
	uneven:    int, // frames that ran a different number of ticks than the one before
	last_ticks: int,
	shown:     [3]f64, // the last full window's jitter, hitches, uneven
	worst:     f64, // the longest frame in the window (s)
	shown_worst: f64,
}

FRAME_WINDOW :: 5 // s

frame_stats_tick :: proc(s: ^State, dt_in, dt: f64, ticks: int) {
	f := &s.frame_stats
	f.window += dt_in
	f.jitter = max(f.jitter, abs(dt_in - dt))
	f.worst = max(f.worst, dt_in)
	if s.display_hz > 0 && dt_in > 1.5 / s.display_hz do f.hitches += 1
	if ticks != f.last_ticks do f.uneven += 1
	f.last_ticks = ticks
	if f.window >= FRAME_WINDOW {
		f.shown = {f.jitter, f64(f.hitches), f64(f.uneven)}
		f.shown_worst = f.worst
		f.window, f.jitter, f.hitches, f.uneven, f.worst = 0, 0, 0, 0, 0
	}
}

update :: proc(s: ^State, dt_in: f64) {
	dt := snap_frame(dt_in, s.display_hz)
	s.frame_time += dt
	if s.run.mode == .Title do s.run.hush += min(f32(dt), f32(HUSH_DT))
	step := 1.0 / f64(s.tuning.sim_hz)
	if s.run.mode != .Play && s.run.mode != .Title {
		// A menu is up: the world waits (and goes quiet). (Its leftover
		// waits half a tick from either edge: see snap_frame.)
		s.accumulator = step * 0.5
		s.bed = {}
		tune_tick(s, f32(dt))
		return
	}
	s.accumulator += dt
	n := 0
	for s.accumulator >= step {
		tick(s, f32(step))
		s.accumulator -= step
		n += 1
		if n >= MAX_TICKS_PER_FRAME {
			s.accumulator = step * 0.5
			break
		}
	}
	frame_stats_tick(s, dt_in, dt, n)
	look_update(s, max(f32(dt) * world_scale(s), 1e-5)) // (a hit's freeze: the goo holds, but a kick's foot still shows)
	tune_tick(s, f32(dt))
	if s.run.mode == .Title {
		demo_tick(s, f32(dt)) // Squishy's moves (demo.odin)
		if s.run.mode == .Title do s.camera = stage_camera(s)
	}
	frame_tick(s)
}

// How fast the world's clock runs: kick.hang_scale during a hang tap (heavy
// slow motion for everything, The Matrix style), else 1. A hit's freeze
// and slow-mo (juice.odin) slow it too.
world_scale :: proc(s: ^State) -> f32 {
	if s.life.dying && !s.life.flying do return splat_scale(s)
	return (s.ball.hang_t > 0 ? s.tuning.kick.hang_scale : 1) * impact_scale(s) * show_scale(s)
}

tick :: proc(s: ^State, dt: f32) {
	s.tick += 1
	show_tick(s, dt) // the disc's show (show.odin): its moves first
	s.ball.move = move_intent(s)
	flair_tick(s, dt)
	// A hit's freeze (hit-stop): the world waits; the effects run on.
	if impact_tick(s, dt) {
		sound_tick(s)
		return
	}
	hit := impact_scale(s) * show_scale(s) // (and the slow-mo after it: Squishy too; and the show's)
	// Hang tap slow motion is the whole world's (enemies, wind, the goo),
	// not just Squishy's. Touch timing stays in real time.
	w := world_scale(s)
	s.world_time += f64(dt * w)
	hang_wait_tick(s)
	blocks_tick(s, dt * w)
	logic_tick(s, dt * w)
	movers_tick(s, dt * w)
	if !s.life.dying do ball_tick(s, dt * hit)
	enemies_tick(s, dt * w)
	boss_tick(s, dt * w)
	remains_tick(s, dt * w)
	weights_tick(s, dt * w)
	health_tick(s, dt)
	level_tick(s, dt)
	if !s.life.dying do haptics_tick(s, dt)
	if !s.life.dying do camera_tick(s, dt)
	storm_tick(s, dt)
	sound_tick(s)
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
