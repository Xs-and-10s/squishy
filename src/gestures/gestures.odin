/*
The gesture recognizer: touches in, named gestures out. No SDL, no game
state, so tests drive it with synthetic touch sequences.

Every finger gets a role as it moves:

	Undecided  just landed. It already counts as a move finger (no delay
	           before rolling), and it can still turn into a stroke.
	Move       stayed within move_slop for move_lock seconds: a held
	           move finger. A fast flick of it still fires a swipe.
	Stroke     left move_slop within move_lock: a swipe or a spin in
	           progress. It no longer moves the ball.
	Spent      fired its gesture; ignored until it lifts, or (spent_slides)
	           until it slides sideways: then it's a move finger (steer a jump).

Gestures:

	Tap    lifted quickly without moving (cancels the disc).
	Swipe  a quick straight stroke: fires on lift, or mid-stroke once it is
	       swipe_early long. dir is the stroke's unit direction (y down).
	Drag   a held move finger pulled down (drag_pt within drag_time, within
	       drag_deg of straight down: a duck, or a drop through a
	       semisolid), or eased back up (drag_up_pt within drag_up_time:
	       stand up). dir is its unit direction, y down. The finger stays a
	       move finger. Sideways slides (the thumb fence) never count.
	Spin   RETIRED (spin_on false; Mark, 2026-12-18: the Spread replaced it).
	       a quick back-and-forth (the pizza-dough wiggle): spin_reversals
	       reversals of legs at least spin_leg_min long, within spin_window.
	       With spin_band_only, only a charge finger (one that landed on
	       Squishy's column, set_charge) can spin: a wiggle anywhere else is
	       nothing, so it's never mistaken for a swipe or a move.
	       angle is the wiggle's axis in degrees, 0 to 180, y down
	       (0 horizontal, 90 vertical, 15 = right end lower).
	Spread two fingers that land together (within spread_window) and move
	       apart (zoom in): the disc, like Spin. Once their gap has grown
	       spread_start_pt, with each finger moving away from the other,
	       they're a pair: neither moves the ball, swipes or wiggles any
	       more. When the first of them lifts, a gap grown by spread_pt or
	       more fires a Spread; angle is the line between the two fingers
	       right then, like Spin's (y down, [0, 180): 0 flat, 45 = right end
	       lower). A pinch, or too small a spread, is nothing.
*/
package gestures

import "core:math"
import "core:math/linalg"

Vec2 :: [2]f32

Touch_Phase :: enum u8 {
	Down,
	Move,
	Up,
	Cancel,
}

Touch :: struct {
	id:    u64,
	phase: Touch_Phase,
	pos:   Vec2, // points
	time:  f64,  // seconds
}

Config :: struct {
	move_slop:      f32, // pt: drifting less than this keeps a finger a move finger
	move_lock:      f64, // s: after this a finger that hasn't left the slop is a move finger for good
	tap_max:        f64, // s
	swipe_min:      f32, // pt: shortest swipe
	swipe_max_time: f64, // s from landing to lifting; slower is a drag, not a swipe
	swipe_early:    f32, // pt: a straight stroke this long fires before the lift (0 = only on lift)
	band_swipe_early: f32, // pt: the same for a charge finger: longer, leaving room for a wiggle (spin_on only)
	flick_min:      f32, // pt: a held move finger that travels this far within swipe_max_time fires a swipe (0 = off)
	flick_up_only:  bool, // ...only upward flicks (jump while rolling); sideways slides stay moves
	spent_slides:   bool, // a finger whose swipe already fired, slid sideways, becomes a move finger (steer a jump)
	chain_pt:       f32, // pt: with chain_swipes on (in water), a fired swipe that keeps going fires again every this far (0 = off)
	spin_on:        bool, // the wiggle makes Spins at all (retired: off; the Spread makes the disc)
	spin_leg_min:   f32, // pt: each leg of the wiggle is at least this long
	spin_reversals: int, // direction reversals that make a spin (2 = there, back, there)
	spin_window:    f64, // s: the whole wiggle within this
	reversal_deg:   f32, // a turn sharper than this many degrees is a reversal
	spin_band_only: bool, // only charge fingers (landed on Squishy's column) can spin
	sample_step:    f32, // pt between direction samples
	drag_pt:        f32, // pt: a held move finger pulled down this far...
	drag_time:      f32, // ...within this many s...
	drag_deg:       f32, // ...and within this many degrees of straight down is a Drag (0 pt = off)
	drag_up_pt:     f32, // pt: eased back up this far (same angle)...
	drag_up_time:   f32, // ...within this many s is an up Drag (stand up from a duck; 0 pt = off)
	spread_pt:       f32, // pt: two fingers' gap grown this much by the first lift is a Spread (0 = off)
	spread_start_pt: f32, // pt: grown this much (each finger moving away) they're a pair
	spread_each_pt:  f32, // pt: ...each finger moving at least this far away from the other
	spread_window:   f32, // s: the two fingers land within this of each other
	spread_flat_deg: f32, // a spread within this many degrees of level is disc- (snap_spread; the wiggle's was 22.5)
}

DEFAULT_CONFIG :: Config {
	move_slop      = 14,
	move_lock      = 0.14,
	tap_max        = 0.22,
	swipe_min      = 28,
	swipe_max_time = 0.35,
	swipe_early    = 40,
	band_swipe_early = 70,
	flick_min      = 40,
	flick_up_only  = true,
	spent_slides   = true,
	chain_pt       = 40,
	spin_on        = false,
	spin_leg_min   = 12,
	spin_reversals = 1,
	spin_window    = 0.8,
	reversal_deg   = 110,
	spin_band_only = true,
	sample_step    = 4,
	drag_pt        = 30,
	drag_time      = 0.3,
	drag_deg       = 45,
	drag_up_pt     = 30,
	drag_up_time   = 1.0,
	spread_pt      = 40,
	spread_start_pt = 12,
	spread_each_pt = 3,
	spread_window  = 0.25,
	spread_flat_deg = 35,
}

Kind :: enum u8 {
	None,
	Tap,
	Swipe,
	Spin,
	Drag,
	Spread,
}

Gesture :: struct {
	kind:  Kind,
	pos:   Vec2, // where the finger landed
	dir:   Vec2, // Swipe, Drag: unit direction, y down
	angle: f32,  // Spin, Spread: axis in degrees, [0, 180), y down
	time:  f64,
	finger: u64, // the touch id; finger_down says if it's still on the screen
	finger2: u64, // Spread: the other finger (finger is the one that lifted)
	len:   f32, // Swipe: pt from where the stroke started to where it fired
	hold:  f64, // Swipe: s a charge finger was held still before the stroke
	charge: bool, // the finger landed on Squishy's column (set_charge)
}

Role :: enum u8 {
	Undecided,
	Move,
	Stroke,
	Spent,
	Pair, // one of two fingers spreading apart (Spread)
}

HISTORY :: 128 // recent samples, for flicks and drags from a held finger

Finger :: struct {
	active:    bool,
	id:        u64,
	role:      Role,
	start:     Vec2,
	pos:       Vec2,
	t0:        f64,
	land:      Vec2, // where and when it landed (start and t0 move on for a charge finger)
	landed:    f64,
	mate:      u64, // Pair: the other finger...
	gap0:      f32, // ...and their gap when they landed
	paired:    bool, // was ever a Pair (stays set till it lifts)
	charge:    bool, // never a move finger: holds still, then swipes (set_charge)
	held:      f64, // charge finger: s held still before its stroke began
	travel:    f32, // pt moved in all since the stroke (or touch) began...
	far:       Vec2, // ...and the point farthest from its start (a there-and-back on lift)
	spent_at:  Vec2, // where its early swipe fired...
	spent_dir: Vec2, // ...which way (chained swipes keep to it)...
	can_slide: bool, // ...so a sideways slide can turn it back into a move finger
	// Direction sampling.
	sample:    Vec2, // last sample point
	// Spin legs.
	leg_start: Vec2,
	leg_dir:   Vec2, // unit, zero until the leg has a direction
	reversals: int,
	axis:      Vec2, // legs folded onto one half-plane and summed
	// Drags: after one fires, that way is off until the finger comes back
	// the other way by move_slop from where it fired (y, pt).
	down_off:  bool,
	down_y:    f32,
	up_off:    bool,
	up_y:      f32,
	// Recent positions (ring), for flicks.
	hist_pos:  [HISTORY]Vec2,
	hist_t:    [HISTORY]f64,
	hist_n:    int,
}

MAX_FINGERS :: 10
MAX_OUT :: 16

Recognizer :: struct {
	cfg:     Config,
	fingers: [MAX_FINGERS]Finger,
	out:     [MAX_OUT]Gesture,
	out_n:   int,
	// Set by the game each tick: held move fingers may also flick S/SE/SW
	// (the ball is on a wall, where a down swipe is a wall jump).
	down_flicks: bool,
	// Set by the game each tick (in water): a fired swipe that keeps going
	// the same way fires again every chain_pt (more strokes the longer you
	// hold the swipe).
	chain_swipes: bool,
	// Set by the game each tick: a charge finger's swipe waits for its lift
	// (on the ground, where a column wiggle is a duck slide and an early
	// swipe would jump before the wiggle could come back).
	hold_band_swipes: bool,
	// Set by the game each tick: any finger may wiggle into a disc, not only
	// one that landed on Squishy's column (during a hang tap).
	any_spin: bool,
}

init :: proc(r: ^Recognizer, cfg: Config) {
	r^ = {}
	r.cfg = cfg
}

// The gestures recognized since the last call.
take :: proc(r: ^Recognizer) -> []Gesture {
	n := r.out_n
	r.out_n = 0
	return r.out[:n]
}

// Lift every finger without firing anything (app went to the background).
cancel_all :: proc(r: ^Recognizer) {
	for &f in r.fingers do f.active = false
}

// Is this touch still on the screen?
finger_down :: proc(r: ^Recognizer, id: u64) -> bool {
	return find(r, id) != nil
}

// Fingers that move the ball: just landed, or held still (not charge fingers).
is_move_finger :: proc(f: ^Finger) -> bool {
	return f.active && !f.charge && (f.role == .Undecided || f.role == .Move)
}

// Marks a finger (just landed) as a charge finger: it never moves the ball
// and never locks into a move finger, so after holding still for as long as
// it likes it can still swipe. The game uses this for fingers that land on
// Squishy's own column (hang tap, ground-dash charge).
set_charge :: proc(r: ^Recognizer, id: u64) {
	if f := find(r, id); f != nil do f.charge = true
}

// Is this touch one of a spreading pair (now or earlier in its life)?
paired :: proc(r: ^Recognizer, id: u64) -> bool {
	f := find(r, id)
	return f != nil && f.paired
}

// Where a finger is now, and whether it's down.
finger_pos :: proc(r: ^Recognizer, id: u64) -> (pos: Vec2, start: Vec2, ok: bool) {
	f := find(r, id)
	if f == nil do return
	return f.pos, f.start, true
}

feed :: proc(r: ^Recognizer, t: Touch) {
	switch t.phase {
	case .Down:
		f := find(r, t.id)
		if f == nil do f = free_slot(r)
		if f == nil do return
		f^ = {
			far       = t.pos,
			active    = true,
			id        = t.id,
			start     = t.pos,
			pos       = t.pos,
			t0        = t.time,
			land      = t.pos,
			landed    = t.time,
			sample    = t.pos,
			leg_start = t.pos,
		}
		push_history(f, t.pos, t.time)
	case .Move:
		f := find(r, t.id)
		if f == nil do return
		moved(r, f, t.pos, t.time)
	case .Up:
		f := find(r, t.id)
		if f == nil do return
		moved(r, f, t.pos, t.time)
		lifted(r, f, t.time)
		f.active = false
	case .Cancel:
		f := find(r, t.id)
		if f != nil do f.active = false
	}
}

// Snaps a spin axis (degrees, [0, 180), y down) to the four disc tilts:
// flat, 45 down-right, vertical, 45 down-left. Each owns a 45° sector, so a
// wiggle within 22.5° of level is flat.
DISC_TILTS :: [4]f32{0, 45, 90, 135}

snap_tilt :: proc(angle: f32) -> f32 {
	a := math.mod(angle, 180)
	if a < 0 do a += 180
	best, best_d := f32(0), f32(1e9)
	for tilt in DISC_TILTS {
		d := abs(a - tilt)
		d = min(d, 180 - d) // 179 is next to 0
		if d < best_d {
			best, best_d = tilt, d
		}
	}
	return best
}

// Snaps a spread's line (degrees, y down) to a disc tilt like snap_tilt,
// but flat owns flat_deg either side of level: a near-flat spread is the
// awkward one for a hand, so it's the most forgiving (Mark, 2026-12-18).
// Vertical keeps its 22.5° either side; the diagonals get what's between.
snap_spread :: proc(angle, flat_deg: f32) -> f32 {
	a := math.mod(angle, 180)
	if a < 0 do a += 180
	if min(a, 180 - a) <= flat_deg do return 0
	if abs(a - 90) <= 22.5 do return 90
	return a < 90 ? 45 : 135
}

@(private)
find :: proc(r: ^Recognizer, id: u64) -> ^Finger {
	for &f in r.fingers do if f.active && f.id == id do return &f
	return nil
}

@(private)
free_slot :: proc(r: ^Recognizer) -> ^Finger {
	for &f in r.fingers do if !f.active do return &f
	return nil
}

@(private)
emit :: proc(r: ^Recognizer, g: Gesture) {
	if r.out_n < MAX_OUT {
		r.out[r.out_n] = g
		r.out_n += 1
	}
}

@(private)
push_history :: proc(f: ^Finger, p: Vec2, t: f64) {
	i := f.hist_n % HISTORY
	f.hist_pos[i] = p
	f.hist_t[i] = t
	f.hist_n += 1
}

@(private)
moved :: proc(r: ^Recognizer, f: ^Finger, p: Vec2, t: f64) {
	cfg := &r.cfg
	f.travel += linalg.length(p - f.pos)
	if linalg.length(p - f.start) > linalg.length(f.far - f.start) do f.far = p
	f.pos = p
	push_history(f, p, t)

	if pair_up(r, f) do return

	switch f.role {
	case .Undecided:
		if f.charge {
			if linalg.length(p - f.start) > cfg.move_slop {
				// The stroke starts now, however long it was held first.
				f.held = t - f.t0
				f.t0 = t
				f.role = .Stroke
				stroke(r, f, p, t)
			}
			return
		}
		if linalg.length(p - f.start) > cfg.move_slop {
			if t - f.t0 <= cfg.move_lock {
				f.role = .Stroke
			} else {
				// Slow drift after the lock: still a move finger.
				f.role = .Move
			}
		} else if t - f.t0 > cfg.move_lock {
			f.role = .Move
		}
		if f.role == .Stroke do stroke(r, f, p, t)
	case .Move:
		if !(cfg.flick_min > 0 && flick(r, f, t)) do drag(r, f, t)
	case .Spent:
		if r.chain_swipes && cfg.chain_pt > 0 && f.spent_dir != {} {
			// Kept going the same way: another swipe.
			d := p - f.spent_at
			if linalg.length(d) >= cfg.chain_pt && linalg.dot(linalg.normalize0(d), f.spent_dir) > 0.7 {
				emit(r, {finger = f.id, kind = .Swipe, pos = f.spent_at, dir = linalg.normalize0(d), time = t, len = linalg.length(d), charge = f.charge})
				f.spent_at = p
				return
			}
			// Only a mostly sideways slide turns it back into a move finger.
			if abs(d.x) < 2 * abs(d.y) do return
		}
		// Swiped, still down, now sliding sideways: steer with it.
		if cfg.spent_slides && f.can_slide && abs(p.x - f.spent_at.x) >= cfg.move_slop {
			f.role, f.charge = .Move, false
			f.hist_n = 0
			push_history(f, p, t)
		}
	case .Pair:
	case .Stroke:
		stroke(r, f, p, t)
		// Too slow for a swipe and not wiggling: it was a slide, so it's a
		// move finger again (sliding between left, neutral and right works).
		if f.role == .Stroke && t - f.t0 > cfg.swipe_max_time && f.reversals == 0 {
			if f.charge {
				// A charge finger that drifted: start over from here.
				f.role, f.start, f.t0, f.sample, f.leg_start, f.leg_dir = .Undecided, p, t, p, p, {}
				f.travel, f.far = 0, p
			} else {
				f.role = .Move
			}
		}
	}
}

// A held move finger that suddenly travels flick_min within swipe_max_time
// fires a swipe, so one thumb can roll and then kick.
@(private)
flick :: proc(r: ^Recognizer, f: ^Finger, t: f64) -> bool {
	cfg := &r.cfg
	n := min(f.hist_n, HISTORY)
	for k in 1 ..< n {
		i := (f.hist_n - 1 - k) % HISTORY
		if t - f.hist_t[i] > cfg.swipe_max_time do break
		d := f.pos - f.hist_pos[i]
		if linalg.length(d) >= cfg.flick_min {
			dir := linalg.normalize0(d)
			if cfg.flick_up_only && dir.y > -0.5 && !(r.down_flicks && dir.y > 0.5) do continue
			emit(r, {finger = f.id, kind = .Swipe, pos = f.hist_pos[i], dir = dir, time = t, len = linalg.length(d)})
			// Still a move finger (keep rolling after the jump); forget the
			// path so this flick doesn't fire again.
			f.hist_n = 0
			push_history(f, f.pos, t)
			return true
		}
	}
	return false
}

DRAG_STRAIGHT :: 1.5 // a Drag's path is at most this many times as long as its straight line

// A held move finger pulled down (or eased back up): a Drag. Looks back
// through the finger's recent path for a point it has come far enough from
// (vertically), steeply enough. Fires once per pull. The path is kept, so a
// flick up from the bottom of a pull still jumps; and on a wall
// (down_flicks) a pull down is left to the flick (a wall jump).
@(private)
drag :: proc(r: ^Recognizer, f: ^Finger, t: f64) {
	cfg := &r.cfg
	if f.down_off && f.pos.y < f.down_y - cfg.move_slop do f.down_off = false
	if f.up_off && f.pos.y > f.up_y + cfg.move_slop do f.up_off = false
	if cfg.drag_pt <= 0 && cfg.drag_up_pt <= 0 do return
	cos_max := math.cos(cfg.drag_deg * math.RAD_PER_DEG)
	n := min(f.hist_n, HISTORY)
	window := f64(max(cfg.drag_time, cfg.drag_up_time))
	path: f32 // pt travelled from sample i to now
	for k in 1 ..< n {
		i := (f.hist_n - 1 - k) % HISTORY
		age := t - f.hist_t[i]
		if age > window do break
		path += linalg.length(f.hist_pos[(i + 1) % HISTORY] - f.hist_pos[i])
		d := f.pos - f.hist_pos[i]
		l := linalg.length(d)
		if l <= 0 do continue
		// A pull is straight-ish: a zigzag (the thumb sliding out and back
		// along the fence) that happens to end lower isn't one.
		if path > l * DRAG_STRAIGHT do break
		down := d.y > 0
		if down && (f.down_off || r.down_flicks) do continue
		if !down && f.up_off do continue
		need := down ? cfg.drag_pt : cfg.drag_up_pt
		limit := f64(down ? cfg.drag_time : cfg.drag_up_time)
		if need <= 0 || age > limit || abs(d.y) < need do continue
		if abs(d.y) / l < cos_max do continue // too sideways
		emit(r, {finger = f.id, kind = .Drag, pos = f.hist_pos[i], dir = d / l, time = t, len = l})
		if down do f.down_off, f.down_y = true, f.pos.y
		else do f.up_off, f.up_y = true, f.pos.y
		return
	}
}

@(private)
stroke :: proc(r: ^Recognizer, f: ^Finger, p: Vec2, t: f64) {
	cfg := &r.cfg
	// Sample the path every sample_step points.
	for linalg.length(p - f.sample) >= cfg.sample_step {
		seg := p - f.sample
		step := linalg.normalize0(seg) * cfg.sample_step
		next := f.sample + step
		if linalg.length(seg) < cfg.sample_step * 2 do next = p
		sample_segment(r, f, next, t)
		f.sample = next
		if f.role != .Stroke do return
	}

	if f.role != .Stroke do return
	if t - f.t0 > cfg.spin_window && f.reversals > 0 {
		// Too slow for a spin: forget the wiggle so far, keep the last leg.
		f.reversals = 0
		f.axis = {}
	}
	// Early swipe: a long straight stroke fires without waiting for the lift.
	// (A charge finger's swipe only waits, or goes long, to leave room for a wiggle.)
	early := f.charge && cfg.spin_on ? (r.hold_band_swipes ? 0 : cfg.band_swipe_early) : cfg.swipe_early
	if early > 0 && f.reversals == 0 && t - f.t0 <= cfg.swipe_max_time {
		d := p - f.start
		if linalg.length(d) >= early {
			emit(r, {finger = f.id, kind = .Swipe, pos = f.start, dir = linalg.normalize0(d), time = t, len = linalg.length(d), hold = f.held, charge = f.charge})
			f.role = .Spent
			f.spent_at, f.spent_dir, f.can_slide = p, linalg.normalize0(d), true
		}
	}
}

@(private)
sample_segment :: proc(r: ^Recognizer, f: ^Finger, next: Vec2, t: f64) {
	cfg := &r.cfg
	if !cfg.spin_on do return // no wiggles: no legs or reversals to track
	seg := linalg.normalize0(next - f.sample)
	leg := f.sample - f.leg_start
	leg_len := linalg.length(leg)
	if f.leg_dir == {} {
		if leg_len >= cfg.sample_step * 2 do f.leg_dir = linalg.normalize0(leg)
		return
	}
	f.leg_dir = linalg.normalize0(leg) if leg_len > 0 else f.leg_dir
	cos_rev := math.cos(cfg.reversal_deg * math.RAD_PER_DEG)
	if linalg.dot(seg, f.leg_dir) < cos_rev && leg_len >= cfg.spin_leg_min {
		// The finger doubled back: a leg ends here.
		add_axis(f, leg)
		f.reversals += 1
		f.leg_start = f.sample
		f.leg_dir = seg
		quick := t - f.t0 <= cfg.spin_window
		if f.reversals >= cfg.spin_reversals && quick && (f.charge || !cfg.spin_band_only || r.any_spin) {
			a := math.atan2(f.axis.y, f.axis.x) * math.DEG_PER_RAD
			if a < 0 do a += 180
			if a >= 180 do a -= 180
			emit(r, {finger = f.id, kind = .Spin, pos = f.start, angle = a, time = f.t0, charge = f.charge})
			f.role = .Spent
		}
	}
}

@(private)
add_axis :: proc(f: ^Finger, leg: Vec2) {
	l := leg
	ref := f.axis if f.axis != {} else leg
	if linalg.dot(l, ref) < 0 do l = -l
	f.axis += l
}

@(private)
lifted :: proc(r: ^Recognizer, f: ^Finger, t: f64) {
	cfg := &r.cfg
	dur := t - f.t0
	switch f.role {
	case .Undecided:
		if dur <= cfg.tap_max do emit(r, {finger = f.id, kind = .Tap, pos = f.start, time = t})
	case .Stroke:
		d := f.pos - f.start
		// A charge finger that went out and came most of the way back, even
		// with round ends the sampler didn't call a reversal: a wiggle.
		reach := f.far - f.start
		out := linalg.length(reach)
		if cfg.spin_on && f.charge && f.reversals == 0 && dur <= cfg.spin_window && out >= cfg.spin_leg_min &&
		   f.travel >= out * 1.6 && linalg.length(d) <= out * 0.6 {
			a := math.atan2(reach.y, reach.x) * math.DEG_PER_RAD
			for a < 0 do a += 180
			for a >= 180 do a -= 180
			emit(r, {finger = f.id, kind = .Spin, pos = f.start, angle = a, time = t, charge = true})
			return
		}
		if f.reversals == 0 && dur <= cfg.swipe_max_time && linalg.length(d) >= cfg.swipe_min {
			emit(r, {finger = f.id, kind = .Swipe, pos = f.start, dir = linalg.normalize0(d), time = t, len = linalg.length(d), hold = f.held, charge = f.charge})
		}
	case .Pair:
		spread_lifted(r, f, t)
	case .Move, .Spent:
	}
}

// Two fingers that landed together and are moving apart become a Pair.
@(private)
pair_up :: proc(r: ^Recognizer, f: ^Finger) -> bool {
	cfg := &r.cfg
	if cfg.spread_pt <= 0 do return f.role == .Pair
	if f.role == .Pair do return true
	if f.role == .Spent do return false
	for &o in r.fingers {
		if !o.active || o.id == f.id || o.role == .Spent || o.role == .Pair do continue
		if abs(o.landed - f.landed) > f64(cfg.spread_window) do continue
		sep0 := o.land - f.land
		gap0 := linalg.length(sep0)
		if gap0 <= 0 do continue
		u := sep0 / gap0 // from f toward o
		f_away := linalg.dot(f.pos - f.land, -u)
		o_away := linalg.dot(o.pos - o.land, u)
		if f_away < cfg.spread_each_pt || o_away < cfg.spread_each_pt do continue
		if linalg.length(o.pos - f.pos) - gap0 < cfg.spread_start_pt do continue
		f.role, f.mate, f.gap0, f.paired = .Pair, o.id, gap0, true
		o.role, o.mate, o.gap0, o.paired = .Pair, f.id, gap0, true
		return true
	}
	return false
}

// The first of a Pair to lift ends the spread: wide enough, it's a Spread
// at the angle between the fingers right now. Either way the other finger
// is spent (it neither moves the ball nor swipes till it lifts).
@(private)
spread_lifted :: proc(r: ^Recognizer, f: ^Finger, t: f64) {
	o := find(r, f.mate)
	if o == nil || o.role != .Pair do return // its mate already ended it
	o.role, o.can_slide = .Spent, false
	d := o.pos - f.pos
	if linalg.length(d) - f.gap0 < r.cfg.spread_pt do return
	a := math.atan2(d.y, d.x) * math.DEG_PER_RAD
	for a < 0 do a += 180
	for a >= 180 do a -= 180
	emit(r, {finger = f.id, finger2 = o.id, kind = .Spread, pos = (f.pos + o.pos) * 0.5, angle = a, time = t, len = linalg.length(d)})
}
