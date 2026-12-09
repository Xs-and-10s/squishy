/*
The ball's movement: rolling, air control, gravity, the disc's frisbee
flight, the ducked slide, and collision against the room's rectangles.

The collider is always a circle (smaller while ducked). The disc's shape is
only drawn; flying it through a gap narrower than the ball doesn't work yet.
*/
package game

import "core:math"
import "core:math/linalg"

import "../gestures"

Contact :: struct {
	normal: Vec2, // from the surface toward the circle
	impact: f32,  // closing speed along the normal before the hit
}

MAX_CONTACTS :: 8

ball_tick :: proc(s: ^State, dt: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	prev_vel := b.vel
	was_grounded := b.grounded

	b.kick_cd = max(b.kick_cd - dt, 0)
	b.hit_flash = max(b.hit_flash - dt, 0)
	b.dash_t = max(b.dash_t - dt, 0)
	b.jump_t += dt
	if b.move != 0 && abs(b.vel.x) >= s.tuning.ball.roll_max * 0.95 {
		b.coast_t = s.tuning.kick.coast // only at speed: small moves stop crisply
	} else if b.move == 0 {
		b.coast_t = max(b.coast_t - dt, 0)
	} else {
		b.coast_t = 0
	}
	// A charge finger held on Squishy's column, on the ground.
	if b.charge_finger != 0 {
		_, _, down := gestures.finger_pos(&s.recognizer, b.charge_finger)
		if down && b.grounded do b.charge_t += dt
		else do b.charge_finger, b.charge_t = 0, 0
	}
	grow_jump(s)

	// Hang tap: heavy slow motion. The ball's own clock runs at hang_scale.
	sdt := dt
	if b.hang_t > 0 {
		b.hang_t = max(b.hang_t - dt, 0)
		sdt *= s.tuning.kick.hang_scale
	}

	switch b.form {
	case .Ball:
		ball_forces(s, sdt)
	case .Disc:
		disc_forces(s, sdt)
	case .Duck:
		duck_forces(s, sdt)
	}

	// Move and collide.
	b.pos += b.vel * sdt
	contacts: [MAX_CONTACTS]Contact
	n := collide_circle(s, &b.pos, &b.vel, ball_radius(s), contacts[:], bt.bounce, bt.bounce_min)

	b.grounded, b.ceiling, b.wall_side = false, false, 0
	for c in contacts[:n] {
		if c.normal.y < -0.6 {
			b.grounded = true
			b.ground_n = c.normal
		} else if c.normal.y > 0.6 {
			b.ceiling = true
		} else if abs(c.normal.x) > 0.6 {
			b.wall_side = c.normal.x > 0 ? -1 : 1 // wall on the left pushes right
		}
		if c.impact > 1 do look_impact(&s.look, c.normal, c.impact, s.tuning.look)
		if c.impact > 6 do haptic(s, min(c.impact / 30, 1), 0.4)
	}
	if b.grounded || b.wall_side != 0 do refresh_air_moves(s)
	// Coyote time: just rolled off an edge, a ground jump still works.
	if b.grounded do b.coyote_t = s.tuning.kick.coyote
	else do b.coyote_t = max(b.coyote_t - dt, 0)
	// Wall slide: in the air, holding into a wall, stick and slide down slowly.
	b.sliding = !b.grounded && b.form == .Ball && b.wall_side != 0 && b.move == f32(b.wall_side)

	// Landing ends a flight; ducking ends when there's room to stand.
	if b.form == .Disc && b.grounded && !was_grounded {
		set_form(s, .Ball)
	}

	// Roll angle, for drawing: rolling without slipping on the ground.
	if b.grounded do b.roll += b.vel.x / ball_radius(s) * dt
	else do b.roll += b.vel.x * 0.3 * dt

	b.accel = (b.vel - prev_vel) / dt

	// A buffered kick fires once a target comes in reach.
	if b.pending_t > 0 {
		b.pending_t -= dt
		if b.kick_cd == 0 && try_kick(s, b.pending_kick, false) do b.pending_t = 0
	}
}

// Super Mario World-style gravity: heavier falling than rising. None while
// dashing or hanging.
gravity_scale :: proc(s: ^State) -> f32 {
	b := &s.ball
	if b.dash_t > 0 do return 0
	if b.vel.y < 0 do return 1
	return s.tuning.ball.fall_gravity
}

ball_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	b.vel.y += bt.gravity * gravity_scale(s) * dt
	// The round ball feels a little of an updraft.
	w := wind_at(s, b.pos)
	if w != {} {
		rel := b.vel - w
		b.vel -= rel * min(bt.updraft_push * dt * 4, 1) * Vec2{0.2, 1}
	}

	if b.dash_t > 0 {
		// Dashing: no gravity, no control, just go.
	} else if b.grounded {
		// Let go of a direction: a short coast before friction, so lifting the
		// move thumb to swipe doesn't lose critical speed.
		roll(s, dt, bt.roll_accel, bt.roll_max, b.coast_t > 0 ? 0 : bt.ground_friction)
		// Keep holding at top speed and it keeps building, slowly, to run_max.
		if b.move != 0 && b.vel.x * b.move >= bt.roll_max - 0.01 && abs(b.vel.x) < bt.run_max {
			b.vel.x += b.move * bt.run_accel * dt
		}
		// Faster than that (a dash, a kick): ease back down.
		if abs(b.vel.x) > bt.run_max do b.vel.x -= math.sign(b.vel.x) * min(bt.ground_friction * dt, abs(b.vel.x) - bt.run_max)
	} else {
		if b.move != 0 {
			if b.vel.x * b.move < bt.air_max do b.vel.x += b.move * bt.air_accel * dt
		}
		b.vel *= 1 - min(bt.air_drag * dt, 1)
	}
	b.vel.y = min(b.vel.y, bt.max_fall)
	if b.sliding do b.vel.y = min(b.vel.y, bt.wall_slide)
}

roll :: proc(s: ^State, dt, accel, top, friction: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	if b.move != 0 {
		if b.vel.x * b.move < 0 {
			// Turning round: harder the farther from Squishy the finger is.
			b.vel.x += b.move * bt.brake * math.lerp(bt.brake_near, f32(1), b.move_far) * dt
		} else if abs(b.vel.x) < top {
			b.vel.x = clamp(b.vel.x + b.move * accel * dt, -top, top)
		}
	} else {
		dv := friction * dt
		b.vel.x = abs(b.vel.x) <= dv ? 0 : b.vel.x - math.sign(b.vel.x) * dv
	}
}

// The frisbee: a flat plate at the tilt. Air moving across its face is
// resisted hard (normal_drag), along its edge barely (plane_drag), and some
// of the across-face speed it loses turns into along-edge speed downhill
// (lift, strongest at 45°). So: horizontal floats and keeps its speed, 15°
// glides, 45° dives along its slope, vertical drops like a knife and kills
// sideways drift.
// Updrafts push on its face, so it sails up them.
disc_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	dc := &s.tuning.disc
	b.vel.y += s.tuning.ball.gravity * dc.gravity_scale * dt
	b.vel.x += b.move * dc.air_control * dt

	a := b.tilt * math.RAD_PER_DEG
	t := Vec2{math.cos(a), math.sin(a)} // along the plate; y down, so 15° has its right end lower
	n := Vec2{-t.y, t.x}               // across it
	rel := b.vel - wind_at(s, b.pos)
	vn := linalg.dot(rel, n)
	vt := linalg.dot(rel, t)
	dvn := -vn * min(dc.normal_drag * dt, 1)
	dvt := -vt * min(dc.plane_drag * dt, 1)

	// Lift comes from the slope: none flat (it just floats) or upright (it
	// just drops), most at 45°.
	downhill := t if t.y >= 0 else -t
	slope := abs(math.sin(2 * a))
	b.vel += n * dvn + t * dvt + downhill * abs(dvn) * dc.lift * slope

	if sp := speed(b.vel); sp > dc.max_speed do b.vel *= dc.max_speed / sp
}

duck_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	b.vel.y += s.tuning.ball.gravity * dt
	if b.grounded {
		// A slide: hardly any grip, so holding a direction barely steers.
		roll(s, dt, s.tuning.disc.air_control, s.tuning.ball.roll_max, s.tuning.disc.duck_friction)
	}
	b.vel.y = min(b.vel.y, s.tuning.ball.max_fall)
}

set_form :: proc(s: ^State, f: Form) {
	b := &s.ball
	if b.form == f do return
	if b.form == .Duck && f != .Duck {
		// Stand up only where there's room: a full-size ball must fit, its
		// bottom staying where the ducked one's is.
		rise := s.tuning.ball.radius - ball_radius(s)
		p := b.pos - {0, rise}
		if overlaps_any(s, p, s.tuning.ball.radius - 0.02) do return
		b.pos = p
	}
	b.form = f
}

// Spin gesture: in the air, become a disc at the snapped tilt (again: retilt).
// On the ground, duck.
spin :: proc(s: ^State, angle: f32) {
	b := &s.ball
	tilt := gestures.snap_tilt(angle)
	s.last_tilt = tilt
	if b.grounded && b.form != .Disc {
		if s.tuning.disc.duck_on_ground do set_form(s, .Duck)
	} else {
		if b.form != .Disc do b.vel *= s.tuning.disc.enter_keep
		set_form(s, .Disc)
		b.tilt = tilt
	}
	haptic(s, 0.6, 0.8)
}

// Tap: back to a ball.
cancel_form :: proc(s: ^State) {
	set_form(s, .Ball)
}

overlaps_any :: proc(s: ^State, p: Vec2, r: f32) -> bool {
	for rect in s.room.solids[:s.room.solid_n] {
		if linalg.length(closest_point(rect, p) - p) < r do return true
	}
	return false
}

// Pushes a circle out of every solid it overlaps and takes the velocity
// into each surface away (with a little bounce on hard hits). Returns the
// contacts, including surfaces it is resting against.
collide_circle :: proc(s: ^State, pos, vel: ^Vec2, r: f32, out: []Contact, bounce, bounce_min: f32) -> int {
	n := 0
	SKIN :: 0.02 // count surfaces this close as touching (resting contact)
	for _ in 0 ..< 3 {
		for rect in s.room.solids[:s.room.solid_n] {
			q := closest_point(rect, pos^)
			d := pos^ - q
			dist := linalg.length(d)
			normal: Vec2
			pen: f32
			if dist > 1e-5 {
				if dist >= r + SKIN do continue
				normal = d / dist
				pen = r - dist
			} else {
				// Center inside the rect: out the nearest side.
				left := pos.x - rect.x
				right := rect.x + rect.w - pos.x
				top := pos.y - rect.y
				bottom := rect.y + rect.h - pos.y
				m := min(left, right, top, bottom)
				switch m {
				case left:   normal = {-1, 0}
				case right:  normal = {1, 0}
				case top:    normal = {0, -1}
				case:        normal = {0, 1}
				}
				pen = m + r
			}
			if pen > 0 do pos^ += normal * pen
			vn := linalg.dot(vel^, normal)
			impact := f32(0)
			if vn < 0 {
				impact = -vn
				e := impact > bounce_min ? bounce : 0
				vel^ -= (1 + e) * vn * normal
			}
			// Record once per surface direction.
			dup := false
			for &c in out[:n] {
				if linalg.dot(c.normal, normal) > 0.95 {
					c.impact = max(c.impact, impact)
					dup = true
				}
			}
			if !dup && n < len(out) {
				out[n] = {normal, impact}
				n += 1
			}
		}
	}
	return n
}
