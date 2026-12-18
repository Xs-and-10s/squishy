/*
Touches to actions.

	Move   hold anywhere left of the ball (on screen) to roll left, right of
	       it to roll right. Every finger that is still a move finger
	       (gestures.is_move_finger) votes; a finger right on top of the ball
	       doesn't.
	Swipe  kick (kick.odin).
	Spin   (the retired wiggle, gestures.spin_on) disc in the air, duck on
	       the ground (physics.odin).
	Spread two fingers spread apart (zoom in): the same as Spin, tilted
	       along the line between them as they lift.
	Drag   a held move thumb pulled down: duck on solid ground, drop through
	       a semisolid; eased back up: stand (drag_gesture, physics.odin).
	Tap    back to a ball.

A finger counts as a move finger the moment it lands, so rolling has no
delay; if it turns into a swipe or spin in its first move_lock seconds it
stops moving the ball. The cost is a nudge of a few frames toward wherever
a swipe started.
*/
package game

import "core:math"
import "core:math/linalg"

import "../gestures"

Touch_Phase :: gestures.Touch_Phase
Touch_Event :: gestures.Touch

touch :: proc(s: ^State, e: Touch_Event) {
	if s.run.mode != .Play {
		menu_touch(s, e) // (frame.odin)
		return
	}
	// Debug buttons in the overlay's top-right corner (warp, restart). The
	// touch is never fed to the recognizer, so its moves and lift are
	// ignored too.
	if s.tuning.debug_overlay && tune_touch(s, e) do return // the tuning panel's
	if frame_touch(s, e) do return // the pause button, the timer (frame.odin)
	if e.phase == .Down && s.tuning.debug_overlay {
		for b in Debug_Button do if debug_button_shown(b) && in_rect(debug_button_rect(s, b), e.pos) {
			debug_press(s, b)
			return
		}
	}
	if s.life.dying do return // splatting: touches wait for the respawn
	if s.level.show.on do return // the disc's show has the controls
	// A spreading pair's fingers are neither a column touch (hang tap,
	// shock, dash charge) nor anything else. Checked before the feed too:
	// once a finger lifts the recognizer forgets it.
	drop_paired(s)
	gestures.feed(&s.recognizer, e)
	drop_paired(s)
	// iOS reuses touch ids (SDL's id is the UITouch object, which UIKit
	// recycles): a new touch can carry the id of the tap that began the
	// hang. It's a different touch, so it's not the hang's finger.
	if e.phase == .Down && e.id == s.ball.hang_finger do s.ball.hang_finger = 0
	if e.phase == .Down && in_neutral(s, e.pos) {
		// Squishy's own column: never moves the ball. In the air it's a
		// hang tap; on the ground it charges a dash; in water it's the shock.
		gestures.set_charge(&s.recognizer, e.id)
		if s.ball.in_water {
			// The shock charges (invisibly) while the finger is down and
			// fires on its lift, unless it became a swipe or a wiggle.
			s.ball.shock_finger, s.ball.shock_t0, s.ball.shock_shown = e.id, s.frame_time, false
			note_input(s, "col touch: shock armed")
		} else if s.ball.grounded {
			s.ball.charge_finger, s.ball.charge_t = e.id, 0
			note_input(s, "col touch: charge")
		} else if s.ball.hang_t > 0 {
			note_input(s, "col touch: in hang")
		} else if s.ball.used_hang {
			note_input(s, "col touch: hang used up")
		} else if !s.tuning.kick.hang_on_wall && on_wall(s) {
			note_input(s, "col touch: wall, no hang")
		} else if s.tuning.kick.hang_wait > 0 && (s.tuning.kick.hang_on_wall || !on_wall(s)) {
			// The hang waits a beat: it starts once the finger rests
			// (kick.hang_wait) or taps. A swipe straight away is a plain
			// swipe (a plain double jump: no slow motion, no burst), even
			// one that starts right on Squishy.
			s.ball.hang_wait_finger, s.ball.hang_wait_t0 = e.id, s.frame_time
			note_input(s, "col touch: hang waits")
		} else if s.tuning.kick.hang_on_wall || !on_wall(s) {
			// (On a wall it's just where a wall-jump swipe starts.) Only the
			// touch that actually begins a hang is its finger: a later touch
			// on the column during the hang is a hang move's swipe.
			if start_hang(s) {
				s.ball.hang_finger = e.id
				note_input(s, "col touch: HANG")
			}
		}
	}
	for g in gestures.take(&s.recognizer) {
		if g.finger == s.ball.shock_finger && (g.kind == .Swipe || g.kind == .Spin) do s.ball.shock_finger = 0
		if g.finger == s.ball.hang_wait_finger && g.kind != .Tap {
			s.ball.hang_wait_finger = 0 // it was a swipe (or a wiggle): no hang
		}
		handle_gesture(s, g)
	}
	if e.phase == .Up && e.id == s.ball.hang_wait_finger {
		// Lifted without a swipe: a tap on the column is a hang tap.
		s.ball.hang_wait_finger = 0
		begin_waiting_hang(s, 0)
	}
	if e.phase == .Cancel && e.id == s.ball.hang_wait_finger do s.ball.hang_wait_finger = 0
	if (e.phase == .Up || e.phase == .Cancel) && e.id == s.ball.shock_finger {
		s.ball.shock_finger = 0
		if e.phase == .Up && s.ball.in_water {
			if shock(s) do note_input(s, "col lift: SHOCK")
			else do note_input(s, "col lift: shock recharging")
		}
	}
	// Its own swipe (fired on the lift) has been handled; once it's off the
	// screen no later touch is the hang's finger, whatever its id.
	if (e.phase == .Up || e.phase == .Cancel) && e.id == s.ball.hang_finger do s.ball.hang_finger = 0
}

// Fingers that turned out to be spreading apart: not column touches.
drop_paired :: proc(s: ^State) {
	b := &s.ball
	r := &s.recognizer
	if b.hang_wait_finger != 0 && gestures.paired(r, b.hang_wait_finger) do b.hang_wait_finger = 0
	if b.shock_finger != 0 && gestures.paired(r, b.shock_finger) do b.shock_finger = 0
	if b.charge_finger != 0 && gestures.paired(r, b.charge_finger) do b.charge_finger, b.charge_t = 0, 0
}

// A column touch in the air that has rested long enough (or tapped): now
// it's a hang tap. finger: its id if it's still down (it
// becomes the hang's finger), 0 if lifted.
begin_waiting_hang :: proc(s: ^State, finger: u64) {
	b := &s.ball
	if b.grounded || b.in_water || b.hang_t > 0 || b.used_hang do return
	if !s.tuning.kick.hang_on_wall && on_wall(s) do return
	if start_hang(s) {
		b.hang_finger = finger
		note_input(s, finger != 0 ? "col rest: HANG" : "col tap: HANG")
	}
}

// Each tick: a waiting column touch that has stayed still for
// kick.hang_wait starts the hang.
hang_wait_tick :: proc(s: ^State) {
	b := &s.ball
	if b.hang_wait_finger == 0 do return
	pos, start, ok := gestures.finger_pos(&s.recognizer, b.hang_wait_finger)
	if !ok || b.grounded {
		b.hang_wait_finger = 0
		return
	}
	if linalg.length(pos - start) > s.tuning.gestures.move_slop do return // moving: a swipe's on its way
	if f32(s.frame_time - b.hang_wait_t0) >= s.tuning.kick.hang_wait {
		id := b.hang_wait_finger
		b.hang_wait_finger = 0
		begin_waiting_hang(s, id)
	}
}

// Is a point (pt) in Squishy's column, for a touch landing there? At speed
// the column is wider (neutral_speed_pt per u/s) and centered a moment
// ahead of the ball (neutral_lead s), where a thumb aiming at a moving
// Squishy actually lands.
in_neutral :: proc(s: ^State, p: Vec2) -> bool {
	if s.screen.x <= 0 do return false
	c, half := column_pt(s)
	return abs(p.x - c) <= half
}

// The column a touch can land in: center x and half width, in pt.
column_pt :: proc(s: ^State) -> (center, half: f32) {
	// The span from the ball to where it will be, padded each side.
	b := &s.ball
	now := world_to_px(s, b.pos).x / s.px_per_pt
	ahead := world_to_px(s, b.pos + {b.vel.x * s.tuning.neutral_lead, 0}).x / s.px_per_pt
	pad := neutral_half(s) + abs(b.vel.x) * s.tuning.neutral_speed_pt * 0.5
	return (now + ahead) * 0.5, abs(ahead - now) * 0.5 + pad
}

neutral_half :: proc(s: ^State) -> f32 {
	return max(s.tuning.neutral_pt, s.tuning.ball.radius * px_per_u(s) / s.px_per_pt)
}

cancel_touches :: proc(s: ^State) {
	gestures.cancel_all(&s.recognizer)
}

handle_gesture :: proc(s: ^State, g: gestures.Gesture) {
	switch g.kind {
	case .Swipe:
		swipe(s, g.dir, {finger = g.finger, from = g.pos, len = g.len, hold = g.hold, charge = g.charge}) // logs the kick, or "swipe" when nothing was in reach
	case .Spin:
		log_event(s, g.kind)
		note_input(s, "wiggle %.0f: %s", g.angle, tilt_name(gestures.snap_tilt(g.angle)))
		spin(s, g.angle, g.finger)
	case .Spread:
		log_event(s, g.kind)
		tilt := gestures.snap_spread(g.angle, s.tuning.gestures.spread_flat_deg)
		note_input(s, "spread %.0f: %s", g.angle, tilt_name(tilt))
		// (If either finger began a hang, the hang is given back, as for a wiggle.)
		spin(s, tilt, g.finger2 == s.ball.hang_finger ? g.finger2 : g.finger)
	case .Drag:
		drag_gesture(s, g.dir)
	case .Tap:
		if s.ball.form != .Ball {
			log_event(s, g.kind)
			cancel_form(s)
			buzz(s, .Back_To_Ball)
		}
	case .None:
	}
}

// -1, 0 or +1 from the fingers and (desktop) the keys.
// Also sets ball.move_far: how far (0 to 1, over brake_reach_pt) beyond
// Squishy's column the farthest finger pushing that way is. Braking scales
// with it. Keys count as all the way.
move_intent :: proc(s: ^State) -> f32 {
	if s.level.show.on {
		s.ball.move_far, s.ball.fence_pt = 1, 0
		return s.level.show.move
	}
	sum := s.key_move
	far: [2]f32 // left, right
	fence: [2]f32 // pt to the farthest thumb each way
	if s.key_move < 0 do far[0] = 1
	if s.key_move > 0 do far[1] = 1
	if s.screen.x > 0 {
		ball_pt := world_to_px(s, s.ball.pos).x / s.px_per_pt
		// The fence is measured from where the camera means to put Squishy,
		// not where he is: at speed the camera leads him, so he drifts back
		// on screen, and a fixed thumb would seem farther and farther away
		// (he'd keep speeding up).
		// Steady state, he sits camera_rest_offset from the screen's center;
		// the anchor is where he'd be with the camera settled on him.
		anchor := ball_pt - camera_rest_offset(s, s.ball.vel.x) * px_per_u(s) / s.px_per_pt
		dead := neutral_half(s)
		reach := max(s.tuning.ball.brake_reach_pt, 1)
		for &f in s.recognizer.fingers {
			if !gestures.is_move_finger(&f) do continue
			dx := f.pos.x - ball_pt
			k := clamp((abs(dx) - dead) / reach, 0, 1)
			if dx > dead {
				sum += 1
				far[1] = max(far[1], k)
				fence[1] = max(fence[1], f.pos.x - anchor)
			} else if dx < -dead {
				sum -= 1
				far[0] = max(far[0], k)
				fence[0] = max(fence[0], anchor - f.pos.x)
			}
		}
	}
	m := clamp(sum, -1, 1)
	s.ball.move_far = m < 0 ? far[0] : (m > 0 ? far[1] : 0)
	// Keys have no thumb to fence the column: no cap.
	s.ball.fence_pt = s.key_move != 0 ? 0 : (m < 0 ? fence[0] : (m > 0 ? fence[1] : 0))
	return m
}

// The thumb fences Squishy's column. The column grows toward where he's
// going as he speeds up (column_pt: its leading edge is neutral_half plus
// pt_per_speed per u/s out); the thumb pushing him is a wall it can't grow
// past. So the thumb's distance caps his speed: near the column a steady
// roll, farther out a run, and pulling the thumb back in eases him down to
// match (ball.fence_ease). 0 = no cap.
fence_speed :: proc(s: ^State) -> f32 {
	bt := &s.tuning.ball
	if !bt.thumb_fence || s.ball.fence_pt <= 0 do return 0
	room := s.ball.fence_pt - neutral_half(s) - bt.fence_margin_pt
	return max(room / pt_per_speed(s), bt.fence_min_speed)
}

// How far (pt) the column's leading edge moves out per u/s of speed.
pt_per_speed :: proc(s: ^State) -> f32 {
	lead := px_per_u(s) / max(s.px_per_pt, 0.01) * s.tuning.neutral_lead
	return max(lead + s.tuning.neutral_speed_pt * 0.5, 0.1)
}

// The overlay's debug buttons, right to left from the top-right corner.
Debug_Button :: enum {
	Restart, // the room as it started: ball at the start, enemies back
	Warp,    // drop into the sidewind's upwind end, at rest, Hang Tap ready
	Water,   // drop onto the east bank, by the water
	Lab,     // drop into the platform lab (left of the island); from there the next lab, and the next
	Tune,    // open the live tuning panel (tune.odin)
	Pixel,   // cycle the pixelated look's block size (pixel.odin; 0 = smooth)
	Crush,   // cycle the synth's bit-crusher (sound.crush; 0 = clean)
	Ring,    // cycle the shock's release ring (water.shock_ring: spreading, edge, none)
	Tint,    // flip the wind/fountain zones' tinted backdrop (look.zone_tint)
	Level,   // build the vertical slice's level from a new seed (level.odin)
	Juice,   // flip juice pass 2 on and off (juice.on), for an A/B
	Zone,    // in a level: skip to the next zone's checkpoint (testing; the clock starts over)
	Teach,   // cycle the teach aids (teach.odin): murals and ghost, murals, ghost, neither
	Lights,  // flip the light map (look.lights, color.odin)
	Boss,    // in the main run: to the storm arena's post, Saggy waiting past the gate
	Lag,     // the hitch recorder's report to the clipboard (hitch.odin)
}

DEBUG_BUTTON_PT :: 44

// A debug button's rect, in pt: in the strip beside the notch / Dynamic
// Island (above the overlay's status line), where play touches don't go.
// A tap there is fine; only a swipe down from the corner opens Control
// Center.
debug_button_rect :: proc(s: ^State, b: Debug_Button) -> Rect {
	w := s.screen.x / s.px_per_pt
	gap: f32 = 8
	// The six shown (Mark, 2026-12-17): LVL ZON / BOS on the left, RST /
	// LAG TUN on the right, clear of each other and of the middle.
	if b == .Level do return {s.safe[0] + 72, 4, DEBUG_BUTTON_PT, 32} // past the health pips
	if b == .Zone do return {s.safe[0] + 72 + DEBUG_BUTTON_PT + gap, 4, DEBUG_BUTTON_PT, 32} // right of LVL
	if b == .Boss do return {s.safe[0] + 72, 40, DEBUG_BUTTON_PT, 32} // under LVL
	if b == .Lag do return {w - s.safe[2] - 2 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // left of TUN
	// (Retired, hidden: their old places.)
	if b == .Lab do return {s.safe[0] + 72, 4, DEBUG_BUTTON_PT, 32}
	if b == .Teach do return {s.safe[0] + 72 + 3 * (DEBUG_BUTTON_PT + gap), 4, DEBUG_BUTTON_PT, 32} // right of ZON
	if b == .Juice do return {s.safe[0] + 72, 40, DEBUG_BUTTON_PT, 32} // under LAB
	if b == .Lights do return {s.safe[0] + 72 + 3 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // under TCH
	if b == .Tune do return {w - s.safe[2] - (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // under RST
	if b == .Pixel do return {w - s.safe[2] - 2 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // under WRP
	if b == .Crush do return {w - s.safe[2] - 3 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // under H2O
	if b == .Ring do return {w - s.safe[2] - 4 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // left of CRU
	if b == .Tint do return {w - s.safe[2] - 5 * (DEBUG_BUTTON_PT + gap), 40, DEBUG_BUTTON_PT, 32} // left of RNG
	return {w - s.safe[2] - f32(int(b) + 1) * (DEBUG_BUTTON_PT + gap), 4, DEBUG_BUTTON_PT, 32}
}

// Shown in the overlay. Mark kept six (2026-12-17: LIT sat over LAG);
// the rest are settled picks or the sandbox's, retired (the code stays,
// and the TUN panel still has their values).
debug_button_shown :: proc(b: Debug_Button) -> bool {
	#partial switch b {
	case .Restart, .Zone, .Boss, .Level, .Tune, .Lag: return true
	}
	return false
}

debug_press :: proc(s: ^State, b: Debug_Button) {
	if b == .Tune {
		s.tune.open = !s.tune.open
		return
	}
	if b == .Pixel {
		cycle_pixel(s)
		note_input(s, "debug: pixel %v pt", s.tuning.look.pixel)
		return
	}
	if b == .Crush {
		// 0 (clean), 0.25, 0.5, 0.75, 1 (the crunchiest), and round.
		c := &s.tuning.sound.crush
		c^ = c^ >= 0.99 ? 0 : math.round(c^ * 4 + 1) / 4
		note_input(s, "debug: crush %v", c^)
		buzz(s, .Spring) // a sound to hear it on
		return
	}
	if b == .Lag {
		hitch_copy(s)
		return
	}
	if b == .Teach {
		teach_cycle(s)
		return
	}
	if b == .Lights {
		s.tuning.look.lights = !s.tuning.look.lights
		note_input(s, "debug: lights %s", s.tuning.look.lights ? "ON" : "off")
		return
	}
	if b == .Juice {
		s.tuning.juice.on = !s.tuning.juice.on
		note_input(s, "debug: juice %s", s.tuning.juice.on ? "ON" : "off")
		return
	}
	if b == .Tint {
		s.tuning.look.zone_tint = s.tuning.look.zone_tint > 0 ? 0 : 1
		note_input(s, "debug: zone tint %v", s.tuning.look.zone_tint)
		return
	}
	if b == .Ring {
		// 1 (a shockwave spreading out), 2 (at the reach's edge), 0 (none).
		g := &s.tuning.water.shock_ring
		g^ = f32((int(g^) + 1) % 3)
		note_input(s, "debug: shock ring %v", g^)
		return
	}
	// Every finger starts over: a held move thumb is let go.
	gestures.init(&s.recognizer, s.tuning.gestures)
	switch b {
	case .Tune, .Pixel, .Crush, .Ring, .Tint, .Juice, .Teach, .Lights, .Lag:
	case .Level:
		begin_run(s, level_new_seed(s))
	case .Zone:
		skip_zone(s)
	case .Boss:
		warp_boss(s)
	case .Restart:
		stats := s.stats
		s.enemies = {}
		build_room(s)
		reset_ball(s)
		s.life = {}
		s.stats = stats
		if s.level.on do s.run.splats, s.run.defeated0 = 0, s.stats.defeated // the run starts over
		note_input(s, "debug: restart")
	case .Warp:
		leave_level(s)
		s.life.dying, s.life.fade_in = false, 0
		reset_ball(s)
		s.ball.pos = s.room.warp
		camera_reset(s, s.room.warp)
		note_input(s, "debug: warp to sidewind")
	case .Water:
		leave_level(s)
		s.life.dying, s.life.fade_in = false, 0
		reset_ball(s)
		s.ball.pos = s.room.water_spawn
		camera_reset(s, s.room.water_spawn)
		note_input(s, "debug: warp to the water")
	case .Lab:
		leave_level(s)
		// In the first lab, on to the second (the moving platforms);
		// anywhere else, the first.
		x := s.ball.pos.x
		at, which := s.room.lab, "the platform lab"
		if x >= s.room.lab.x - 4 && x < s.room.lab2.x - 2 do at, which = s.room.lab2, "the moving-platform lab"
		else if x >= s.room.lab2.x - 2 && x < s.room.lab3.x - 2 do at, which = s.room.lab3, "the logic lab"
		s.life.dying, s.life.fade_in = false, 0
		reset_ball(s)
		s.ball.pos = at
		camera_reset(s, at)
		note_input(s, "debug: warp to %s", which)
	}
}

// ZON: in a level, on to the next zone (the checkpoint between zones past
// Squishy), as if you'd just touched it: it's your respawn, the disc's in
// hand if its shrine is behind you, and the clock starts over. For testing
// a zone without playing the ones before it. Past the last zone: nothing.
skip_zone :: proc(s: ^State) {
	lv := &s.level
	if !lv.on || lv.done do return
	x := s.ball.pos.x
	for p in lv.placed[:lv.n] {
		if CHUNKS[p.chunk].kind != .Checkpoint || p.x <= x + 1 do continue
		best, d := -1, f32(1e9)
		for f, i in s.room.checkpoints[:s.room.checkpoint_n] {
			if dd := abs(f.x - (p.x + CHUNKS[p.chunk].w * 0.5)); dd < d do best, d = i, dd
		}
		if best < 0 do return
		s.life = {checkpoint = best + 1}
		reset_ball(s)
		s.ball.pos = respawn_point(s)
		camera_reset(s, s.ball.pos)
		if lv.disc_at != {} && lv.disc_at.x < s.ball.pos.x do lv.has_disc = true
		lv.time, lv.time_up, lv.show = 0, false, {}
		note_input(s, "debug: skip to the next zone")
		return
	}
}

// BOS: to the storm arena's post (the main run's, started if need be), as
// if you'd just touched it, disc in hand, the clock from 0. Saggy waits
// past the gate.
warp_boss :: proc(s: ^State) {
	if !s.level.on || !s.boss.on do begin_run(s, MAIN_RUN)
	if !s.boss.on do return
	best := -1
	for f, i in s.room.checkpoints[:s.room.checkpoint_n] {
		if f.x < s.boss.trigger && (best < 0 || f.x > s.room.checkpoints[best].x) do best = i
	}
	if best < 0 do return
	s.boss.cleared = false
	boss_reset(s)
	reset_logic(s) // (the gate shut again, not locked)
	s.life = {checkpoint = best + 1}
	reset_ball(s)
	s.ball.pos = respawn_point(s)
	camera_reset(s, s.ball.pos)
	lv := &s.level
	if lv.disc_at != {} do lv.has_disc = true
	lv.time, lv.time_up, lv.show = 0, false, {}
	note_input(s, "debug: to the boss")
}
