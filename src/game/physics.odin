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
	block:  int,  // the block it is (Room.blocks), -1 for a plain solid or a semisolid
	saw:    int,  // the seesaw it is (Room.seesaws), -1 for none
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

	carry(s) // along with the platform under us (movers.odin)
	water_tick(s, dt)
	switch b.form {
	case .Ball:
		if b.burst_t > 0 {
			b.vel = b.burst_vel // the burst: full speed, nothing else
		} else if b.in_water {
			water_forces(s, sdt)
		} else {
			ball_forces(s, sdt)
		}
	case .Disc:
		disc_forces(s, sdt)
		if b.in_water do water_disc(s, sdt)
	case .Duck:
		duck_forces(s, sdt)
	}
	fountain_forces(s, sdt)
	whirl_forces(s, sdt)
	vortex_grip(s, sdt)

	// Move and collide.
	x0 := b.pos.x
	b.pos += b.vel * sdt
	corner_nudge(s)
	ledge_pop(s)
	contacts: [MAX_CONTACTS]Contact
	b.drop_t = max(b.drop_t - dt, 0)
	adir, attack := attack_dir(s)
	before := b.vel
	moved := b.pos
	n := collide_circle(s, &b.pos, &b.vel, ball_radius(s), contacts[:], bt.bounce, bt.bounce_min, s.tuning.assist.corner_absorb, b.drop_t > 0)
	n = block_contacts(s, contacts[:n], before, moved, adir, attack)
	bumpers_tick(s)
	b.spring_t = max(b.spring_t - dt, 0)

	b.grounded, b.ceiling, b.wall_side = false, false, 0
	if b.burst_t > 0 {
		b.burst_t = max(b.burst_t - dt, 0)
		hit := false
		for c in contacts[:n] do if linalg.dot(c.normal, b.burst_vel) < 0 do hit = true
		if hit || b.form != .Ball {
			b.burst_t = 0 // ran into something: the collision has the say
		} else if b.burst_t == 0 {
			b.vel = linalg.normalize0(b.burst_vel) * b.burst_carry
		}
	}
	for c in contacts[:n] {
		if c.normal.y < -0.6 {
			// (The flattest floor under us, if on a ledge's corner and a floor.)
			if !b.grounded || c.normal.y < b.ground_n.y do b.ground_n = c.normal
			b.grounded = true
		} else if c.normal.y > 0.6 {
			b.ceiling = true
		} else if abs(c.normal.x) > 0.6 && !slick(s, c.block) {
			b.wall_side = c.normal.x > 0 ? -1 : 1 // wall on the left pushes right (a slick side isn't a wall)
		}
		if c.impact > 1 do look_impact(&s.look, c.normal, c.impact, s.tuning.look)
		if c.impact > 6 do buzz(s, .Land, c.impact / 30)
	}
	wall_splat(s, contacts[:n], before, dt)
	update_ride(s, contacts[:n])
	ledge_rest(s, x0)
	if b.grounded || b.wall_side != 0 do refresh_air_moves(s)
	// Coyote time: just rolled off an edge, a ground jump still works.
	if b.grounded do b.coyote_t = s.tuning.kick.coyote
	else do b.coyote_t = max(b.coyote_t - dt, 0)
	// Wall coyote: drifted off a wall, a wall jump still works for a moment.
	// Not refreshed during a kick's cooldown, so a wall you just jumped off
	// doesn't count.
	if b.grounded {
		b.wall_coyote_t = 0
	} else if side, w := wall_near(s); side != 0 && b.kick_cd == 0 {
		b.wall_last, b.wall_x, b.wall_coyote_t = side, w.point.x, s.tuning.kick.wall_coyote
	} else {
		b.wall_coyote_t = max(b.wall_coyote_t - dt, 0)
	}
	// On a wall a resting thumb may flick down too (a wall jump).
	s.recognizer.down_flicks = s.tuning.kick.wall_flicks && on_wall(s)
	// On the ground a column swipe waits for its lift, so a slide wiggle
	// can't be cut short by a jump.
	s.recognizer.hold_band_swipes = s.tuning.kick.ground_band_waits && b.grounded
	// During a hang tap a wiggle anywhere makes (or re-tilts) the disc: the
	// slow motion is for lining up, not for finding Squishy's column again.
	s.recognizer.any_spin = s.tuning.disc.hang_any_wiggle && b.hang_t > 0
	// Wall slide: in the air, holding into a wall, stick and slide down slowly.
	// A disc flown into a wall: back to a ball, straight into a wall slide
	// (held there for disc.wall_slide s without holding toward the wall).
	if b.form == .Disc && !b.grounded && b.wall_side != 0 && s.tuning.disc.wall_slide > 0 {
		set_form(s, .Ball)
		b.disc_slide_t = s.tuning.disc.wall_slide
		b.wall_stick_t = 0
	}
	b.disc_slide_t = max(b.disc_slide_t - dt, 0)
	if b.grounded || b.move == -f32(b.wall_side) || b.kick_cd > 0 do b.disc_slide_t = 0
	if b.disc_slide_t > 0 && b.wall_side != 0 do b.vel.x = f32(b.wall_side) * 0.5 // stay pressed on
	b.sliding = !b.grounded && b.form == .Ball && b.wall_side != 0 && (b.move == f32(b.wall_side) || b.disc_slide_t > 0)

	if b.grounded || b.vel.y >= 0 do b.double_attack, b.super_rise = false, false
	// A thump lands: sideways speed gone, enemies close by hurt.
	if b.thump && b.grounded {
		b.thump = false
		b.vel.x = 0
		thump_land(s)
	}

	// A duck in the air (jumped or fell from a slide) stands up as soon as
	// there's room.
	// (Not the first instant: ducking itself leaves a hair of air below.)
	if b.form == .Duck && !b.grounded && b.coyote_t == 0 do set_form(s, .Ball)

	// Landing ends a flight; ducking ends when there's room to stand.
	if b.form == .Disc && b.grounded && !was_grounded {
		set_form(s, .Ball)
	}

	// Roll angle, for drawing: rolling without slipping on the ground.
	if b.grounded do b.roll += b.vel.x / ball_radius(s) * dt
	else do b.roll += b.vel.x * 0.3 * dt

	b.accel = (b.vel - prev_vel) / dt

	// A held thumb pulled down just before landing: duck (or drop) on landing.
	if b.drag_t > 0 {
		b.drag_t -= dt
		if b.grounded {
			b.drag_t = 0
			drag_down_ground(s, b.drag_dir)
		}
	}

	// A buffered kick fires once a target comes in reach.
	if b.pending_t > 0 {
		b.pending_t -= dt
		if b.kick_cd == 0 && try_kick(s, b.pending_kick, false) do b.pending_t = 0
	}
}

// Super Mario World-style gravity: heavier falling than rising, lighter
// round the top of a jump (apex hang). None while dashing.
gravity_scale :: proc(s: ^State) -> f32 {
	b := &s.ball
	at := &s.tuning.assist
	if b.dash_t > 0 || b.burst_t > 0 do return 0
	apex := !b.grounded && !b.sliding && b.coyote_t == 0 && abs(b.vel.y) < at.apex_band
	g := b.vel.y < 0 ? 1 : s.tuning.ball.fall_gravity
	return apex ? min(g, at.apex_gravity) : g
}

// Corner correction: rising past a ledge's underside corner by a hair, slip
// round it instead of bonking. Moves x only; speed is kept.
corner_nudge :: proc(s: ^State) {
	b := &s.ball
	most := s.tuning.assist.corner_nudge
	if most <= 0 || b.vel.y >= 0 do return
	r := ball_radius(s)
	for rect in s.room.live[:s.room.live_n] {
		if b.pos.y <= rect.y + rect.h do continue // not below it
		if b.pos.x >= rect.x && b.pos.x <= rect.x + rect.w do continue // head-on: a real bonk
		q := closest_point(rect, b.pos)
		if linalg.length(b.pos - q) >= r do continue
		side := b.pos.x < rect.x ? f32(-1) : 1 // which way is out
		nudge := r - abs(b.pos.x - q.x) + 0.01
		if nudge > most do continue
		p := b.pos + {side * nudge, 0}
		if overlaps_any(s, p, r - 0.02) do continue
		snap_to(s, p)
		return
	}
}

// Moves Squishy to p at once (the physics snaps), but he's drawn easing
// over from where he was (look.snap_time), so it reads as a quick scramble,
// not a jump cut.
snap_to :: proc(s: ^State, p: Vec2) {
	b := &s.ball
	b.snap += b.pos - p
	b.pos = p
}

// Resting on a ledge's corner (nothing pressed, not moving): with the
// center still over the ledge, or only assist.ledge_hold past it, he sits
// still (a ball would creep round the corner); further out he rolls off
// at once, at least assist.ledge_roll.
ledge_rest :: proc(s: ^State, x0: f32) {
	b := &s.ball
	at := &s.tuning.assist
	if !b.grounded || b.form != .Ball || b.ground_n.y < -0.999 do return
	if b.move != 0 || b.burst_t > 0 || b.dash_t > 0 do return
	if b.ride_saw > 0 do return // a tipped seesaw isn't a corner: you slide (seesaw_slide)
	out := abs(b.ground_n.x) * ball_radius(s) // center past the corner
	side := math.sign(b.ground_n.x)
	if out <= at.ledge_hold {
		if abs(b.vel.x) < at.ledge_roll {
			b.pos.x, b.vel.x = x0, 0
		}
	} else if b.vel.x * side < at.ledge_roll {
		b.vel.x = side * at.ledge_roll
	}
}

// The semisolid platform Squishy is standing on, if any.
on_semi :: proc(s: ^State) -> (Rect, bool) {
	b := &s.ball
	if !b.grounded do return {}, false
	r := ball_radius(s)
	for rect in s.room.semis[:s.room.semi_n] {
		if b.pos.x < rect.x - r * 0.7 || b.pos.x > rect.x + rect.w + r * 0.7 do continue
		if abs(b.pos.y + r - rect.y) < 0.06 do return rect, true
	}
	if on_top_only(s) do return {}, true // a cloud, a moving platform, a raft, a seesaw
	return {}, false
}

// Ledge pop: hitting a platform's side with your center just below its top,
// moving toward it, rolls you up onto it. A plain enemy standing there is
// shoved back (hurt too with assist.ledge_pop_damage); a spiked one blocks
// the pop and bumps you off.
ledge_pop :: proc(s: ^State) {
	b := &s.ball
	at := &s.tuning.assist
	if at.ledge_pop <= 0 || b.form != .Ball do return
	r := ball_radius(s)
	for rect in s.room.live[:s.room.live_n] {
		// Center just below the top (hitting the side), or a little above it
		// (clipping the top corner, which would otherwise soak up your speed).
		below := b.pos.y - rect.y
		if below <= -r * 0.5 || below > at.ledge_pop do continue
		for toward in ([2]f32{1, -1}) {
			edge := toward > 0 ? rect.x : rect.x + rect.w
			gap := (edge - b.pos.x) * toward // center to the side, outside
			if gap < 0 || linalg.length(Vec2{gap, min(below, 0)}) > r + 0.05 do continue
			if b.vel.x * toward <= 0.5 && b.move != toward do continue
			target := Vec2{edge + toward * 0.1, rect.y - r - 0.001}
			if overlaps_any(s, target, r - 0.02) do continue
			for &e, i in s.enemies {
				if !e.alive || e.fish || linalg.length(e.pos - target) > r + s.tuning.enemy.radius + 0.2 do continue
				if e.spiked {
					if e.contact_cd == 0 {
						e.contact_cd = s.tuning.enemy.contact_cd
						bump_off(s, {-toward, 0})
					}
					return
				}
				if at.ledge_pop_damage {
					hit_enemy(s, i, {toward, 0})
				} else {
					e.stun = s.tuning.enemy.stun
					e.contact_cd = s.tuning.enemy.contact_cd
					e.flash = 0.1
				}
				e.vel = {toward * at.ledge_pop_knock, -3}
			}
			snap_to(s, target)
			b.vel.y = min(b.vel.y, 0)
			log_event(s, Kick_Kind.Ledge_Pop, {edge, rect.y}, {toward, -1})
			look_impact(&s.look, {0, -1}, 4, s.tuning.look)
			buzz(s, .Ledge_Pop)
			return
		}
	}
}

ball_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	b.vel.y += bt.gravity * gravity_scale(s) * dt
	// The round ball feels a little of an updraft.
	w := wind_at(s, b.pos, ball = true) + rain_at(s, b.pos)
	if w != {} {
		rel := b.vel - w
		b.vel -= rel * min(bt.updraft_push * dt * 4, 1) * Vec2{0.2, 1}
	}

	if b.dash_t > 0 {
		// Dashing: no gravity, no control, just go.
	} else if b.grounded {
		// Let go of a direction: a short coast before friction, so lifting the
		// move thumb to swipe doesn't lose critical speed.
		// The thumb's fence also caps what rolling builds to, so a quick roll
		// can't out-push the fence easing you down.
		top := bt.roll_max
		if cap := fence_speed(s); cap > 0 && b.move != 0 do top = min(top, cap)
		friction := b.coast_t > 0 ? 0 : bt.ground_friction * ground_grip(s)
		b.saw_stick = max(b.saw_stick - dt, 0)
		planted := b.saw_stick > 0 // just thumped it: no slide yet
		if b.ride_saw > 0 && !planted do friction *= s.tuning.movers.seesaw_grip
		roll(s, dt, bt.roll_accel * ground_grip(s, true), top, friction)
		// The goo slick (after Saggy): past roll speed it builds fast, up to its own top.
		slick := slick_top(s)
		if slick > 0 && b.move != 0 && b.vel.x * b.move >= bt.roll_max - 0.01 && b.vel.x * b.move < slick {
			b.vel.x += b.move * min(s.tuning.boss.slick_accel * dt, slick - b.vel.x * b.move)
		}
		if b.ride_saw > 0 && !planted {
			// A tipped seesaw: gravity along it pulls you downhill (after the
			// roll, so a turnaround's stop isn't undone), and it grips less,
			// so sitting still you slide. Rolling uphill wins.
			a := s.room.seesaws[b.ride_saw - 1].angle
			b.vel.x += math.sin(a) * bt.gravity * s.tuning.movers.seesaw_slide * dt
		}
		// Keep holding at top speed and it keeps building, slowly, to run_max.
		if b.move != 0 && b.vel.x * b.move >= bt.roll_max - 0.01 && abs(b.vel.x) < (slick > 0 ? slick : bt.run_max) { // (the slick: its own top)
			b.vel.x += b.move * bt.run_accel * dt
		}
		// Faster than that (a dash, a kick): ease back down.
		run_max := max(bt.run_max, slick)
		if abs(b.vel.x) > run_max do b.vel.x -= math.sign(b.vel.x) * min(bt.ground_friction * dt, abs(b.vel.x) - run_max)
		// The thumb fences the column: no faster than its distance allows,
		// easing down quickly when it's pulled in (not while dashing).
		if cap := fence_speed(s); cap > 0 && b.move != 0 && b.dash_t == 0 && b.vel.x * b.move > cap {
			b.vel.x -= b.move * min(bt.fence_ease * dt, b.vel.x * b.move - cap)
		}
	} else {
		// Wall stick: holding away from a wall you're on, it holds you a
		// moment first (a thumb resting on the far side doesn't peel you off).
		away := b.move != 0 && !b.thump && b.wall_side != 0 && b.move == -f32(b.wall_side)
		if away && b.wall_stick_t < s.tuning.kick.wall_stick {
			b.wall_stick_t += dt
		} else if b.move != 0 && !b.thump {
			if b.vel.x * b.move < 0 {
				// Against your motion: a quick turnaround.
				b.vel.x += b.move * max(bt.air_brake, bt.air_accel) * dt
			} else if b.vel.x * b.move < bt.air_max {
				b.vel.x = b.move * min(b.vel.x * b.move + bt.air_accel * dt, bt.air_max)
			}
		}
		if !away do b.wall_stick_t = 0
		b.vel *= 1 - min(bt.air_drag * dt, 1)
	}
	b.vel.y = min(b.vel.y, b.thump ? max(bt.max_fall, s.tuning.kick.thump_speed) : bt.max_fall)
	if b.sliding do b.vel.y = min(b.vel.y, bt.wall_slide)
}

roll :: proc(s: ^State, dt, accel, top, friction: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	if b.move != 0 {
		if b.vel.x * b.move < -0.25 {
			// Turning round (a hair the other way, as a slope gives, isn't one): harder the farther from Squishy the finger is,
			// and a skid at speed.
			k := bt.brake * math.lerp(bt.brake_near, f32(1), b.move_far) * ground_grip(s)
			if abs(b.vel.x) > bt.skid_speed {
				k *= bt.skid
				if !b.skidding {
					// Digging in: a squash against the motion, a bump, a puff
					// of dust the way he was going (flair.odin).
					b.skidding = true
					look_impact(&s.look, {b.move, 0}, abs(b.vel.x), s.tuning.look)
					buzz(s, .Skid)
					skid_dust(s, abs(b.vel.x))
				}
			}
			b.vel.x += b.move * k * dt
			if b.vel.x * b.move > 0 do b.vel.x = 0 // stop, then accelerate next tick
		} else if abs(b.vel.x) < top {
			b.vel.x = clamp(b.vel.x + b.move * accel * dt, -top, top)
		}
		if b.vel.x * b.move >= 0 do b.skidding = false
	} else {
		b.skidding = false
		dv := friction * dt
		b.vel.x = abs(b.vel.x) <= dv ? 0 : b.vel.x - math.sign(b.vel.x) * dv
	}
}

// The frisbee: a flat plate at the tilt. Air moving across its face is
// resisted hard (normal_drag), along its edge barely (plane_drag), and some
// of the across-face speed it loses turns into along-edge speed downhill
// (lift, strongest at 45°). So: flat floats and keeps its speed, 45° dives
// along its slope, vertical drops like a knife and kills sideways drift.
// Updrafts push on its face, so it sails up them.
disc_forces :: proc(s: ^State, dt: f32) {
	b := &s.ball
	dc := &s.tuning.disc
	if ride_sidewind(s, dt) do return
	b.vel.y += s.tuning.ball.gravity * dc.gravity_scale * dt
	b.vel.x += b.move * dc.air_control * dt

	a := b.tilt * math.RAD_PER_DEG
	t := Vec2{math.cos(a), math.sin(a)} // along the plate; y down, so 45° has its right end lower
	n := Vec2{-t.y, t.x}               // across it
	rel := b.vel - wind_at(s, b.pos) - rain_at(s, b.pos)
	if b.in_water do rel -= water_flow(s, b.pos) // the plate rides the current too
	vn := linalg.dot(rel, n)
	vt := linalg.dot(rel, t)
	dvn := -vn * min(dc.normal_drag * dt, 1)
	dvt := -vt * min(dc.plane_drag * dt, 1)

	// Lift comes from the slope: none flat (it just floats) or upright (it
	// just drops), most at 45°.
	downhill := t if t.y >= 0 else -t
	slope := abs(math.sin(2 * a))
	b.vel += n * dvn + t * dvt + downhill * abs(dvn) * dc.lift * slope

	// An updraft with a middle pulls the disc toward it, so it works as a
	// lift and you don't drift out sideways (leave on purpose: tilt, or tap).
	if z, ok := updraft_at(s, b.pos); ok && z.pull > 0 && b.tilt != 45 && b.tilt != 135 {
		mid := z.area.x + z.area.w * 0.5
		b.vel.x += ((mid - b.pos.x) * z.pull - b.vel.x * dc.ride_damp) * dt
	}

	if sp := speed(b.vel); sp > dc.max_speed do b.vel *= dc.max_speed / sp
}

// Sidewinds. A plate in the wind is pushed along its face's normal: blowing
// right, a disc tilted right side down (45°) is pushed right and up, the
// other 45° right and down, on edge straight right (no lift), flat hardly
// at all. Real physics only holds a sail up while it's moving against the
// air, so the riding pose is helped to feel light: gravity mostly off,
// carried at about the wind's speed, and pulled softly toward the band's
// middle so a wobble doesn't knock you out. The other 45° is pushed down
// and out. Returns true when riding (the plate forces are replaced).
ride_sidewind :: proc(s: ^State, dt: f32) -> bool {
	b := &s.ball
	dc := &s.tuning.disc
	z, ok := sidewind_at(s, b.pos)
	if !ok do return false
	side := math.sign(z.vel.x)
	down_right := b.tilt == 45
	down_left := b.tilt == 135
	riding := (side > 0 && down_right) || (side < 0 && down_left)
	exiting := (side > 0 && down_left) || (side < 0 && down_right)
	if exiting {
		b.vel.y += dc.exit_push * dt
		return false // and the plate forces as usual (blown along)
	}
	if !riding do return false
	target := z.vel.x * dc.ride_speed
	b.vel.x += (target - b.vel.x) * min(dc.ride_grip * dt, 1)
	b.vel.x += b.move * dc.air_control * dt
	if z.pull > 0 {
		b.vel.y += s.tuning.ball.gravity * dc.ride_gravity * dt
		mid := z.area.y + z.area.h * 0.5
		b.vel.y += ((mid - b.pos.y) * z.pull - b.vel.y * dc.ride_damp) * dt
	} else {
		// A wind with no middle (level-wide): hold the height you're at.
		b.vel.y -= b.vel.y * min(dc.ride_damp * dt, 1)
	}
	return true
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
		// Pressed against a wall (slid into a step's side), move out from it
		// just enough to fit.
		R := s.tuning.ball.radius
		rise := R - ball_radius(s)
		p := b.pos - {0, rise}
		found := false
		for dx in ([]f32{0, 0.1, -0.1, 0.2, -0.2, 0.3, -0.3, rise + 0.02, -rise - 0.02}) {
			q := p + {dx, 0}
			if !overlaps_any(s, q, R - 0.02) {
				p, found = q, true
				break
			}
		}
		if !found do return
		b.pos = p
	}
	if f == .Duck && b.grounded {
		// Duck down onto the floor: the bottom stays put.
		b.pos.y += s.tuning.ball.radius * (1 - s.tuning.disc.duck_radius)
	}
	b.form = f
}

// Spread (or the retired wiggle): in the air, become a disc at the snapped tilt (again: retilt).
// On the ground, duck. finger is the wiggling touch (0: unknown).
spin :: proc(s: ^State, angle: f32, finger: u64 = 0) {
	b := &s.ball
	tilt := gestures.snap_tilt(angle)
	s.last_tilt = tilt
	if b.grounded && b.form != .Disc {
		if s.tuning.disc.duck_on_ground do set_form(s, .Duck)
	} else if !disc_unlocked(s) {
		note_input(s, "disc: not picked up yet")
		return
	} else {
		// A wiggle during a hang ends it (normal time). If the wiggle's own
		// touch began the hang (it landed on the column), the hang was never
		// meant: it's given back.
		if b.hang_t > 0 {
			b.hang_t = 0
			if finger == 0 || finger == b.hang_finger do b.used_hang = false
		}
		if b.form != .Disc do b.vel *= s.tuning.disc.enter_keep
		set_form(s, .Disc)
		b.tilt = tilt
		// Going disc in moving air (an updraft, a sidewind) gives the hang
		// tap back, so wind is where flights chain: disc, hang tap, disc...
		// (Only in wind: anywhere, hang jump + disc would fly forever.)
		if s.tuning.disc.wind_refreshes_hang && wind_at(s, b.pos) != {} do b.used_hang = false
	}
	buzz(s, b.form == .Duck ? .Duck : .Disc)
}

// On the ground, out of the disc: duck (the flat slide). Already ducked
// counts. False where there's no ducking (air, water, the disc).
duck :: proc(s: ^State) -> bool {
	b := &s.ball
	if !b.grounded || b.in_water || !s.tuning.disc.duck_on_ground || b.form == .Disc do return false
	if b.form == .Duck do return true
	set_form(s, .Duck)
	b.vel.y = max(b.vel.y, 0) // flat on the floor: no landing bounce to stand it back up
	log_event(s, gestures.Kind.Drag)
	buzz(s, .Duck)
	return true
}

// A held move thumb dragged (gestures: Drag). Down: on a semisolid, drop
// through it; on solid ground, duck; just before landing, the same on
// landing. Back up: stand up from a duck (where there's room). The thumb
// keeps moving Squishy either way, so a run slides straight into the duck.
// Not in water, on a wall (there a thumb's flick down is a wall jump) or
// in a hang (the thump is a swipe).
drag_gesture :: proc(s: ^State, raw: Vec2) {
	b := &s.ball
	if !s.tuning.kick.drag_duck || b.in_water || b.hang_t > 0 do return
	if raw.y < 0 {
		if b.form == .Duck && b.grounded {
			set_form(s, .Ball)
			if b.form == .Ball {
				buzz(s, .Back_To_Ball)
				note_input(s, "drag up: stand")
			} else do note_input(s, "drag up: no room to stand")
		}
		return
	}
	if on_wall(s) do return
	dir := snap8(raw)
	if b.grounded {
		drag_down_ground(s, dir)
	} else {
		b.drag_dir, b.drag_t = dir, s.tuning.assist.jump_buffer
		note_input(s, "drag down: waits to land")
	}
}

drag_down_ground :: proc(s: ^State, dir: Vec2) {
	if semi_drop(s, dir) {
		note_input(s, "drag down: drop through")
	} else if duck(s) {
		note_input(s, "drag down: duck")
	}
}

// Tap: back to a ball.
cancel_form :: proc(s: ^State) {
	set_form(s, .Ball)
}

overlaps_any :: proc(s: ^State, p: Vec2, r: f32) -> bool {
	for rect in s.room.live[:s.room.live_n] {
		if linalg.length(closest_point(rect, p) - p) < r do return true
	}
	return false
}

// Pushes a circle out of every solid it overlaps and takes the velocity
// into each surface away (with a little bounce on hard hits). Returns the
// contacts, including surfaces it is resting against.
//
// absorb: a corner (not a flat face) never bounces, and taking the speed into
// it away may not turn or grow either axis: the goo squishes onto the corner
// and keeps only what it had along it.
//
// Semisolid platforms count only from above: center over the top and not
// rising (and not while dropping through one: drop).
collide_circle :: proc(s: ^State, pos, vel: ^Vec2, r: f32, out: []Contact, bounce, bounce_min: f32, absorb := false, drop := false) -> int {
	n := 0
	SKIN :: 0.02 // count surfaces this close as touching (resting contact)
	n_solid := s.room.live_n
	for _ in 0 ..< 3 {
		for k in 0 ..< n_solid + s.room.semi_n {
			rect: Rect
			block := -1
			if k < n_solid {
				rect = s.room.live[k]
				block = s.room.live_block[k]
				// A cloud is top-only, like a semisolid.
				if passes(s, block, pos^, vel^, drop) do continue // top only, one way (logic.odin)
			} else {
				rect = s.room.semis[k - n_solid]
				if drop || pos.y >= rect.y || vel.y < 0 do continue
			}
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
				corner := abs(normal.x) > 0.05 && abs(normal.y) > 0.05
				// A low step's edge under you (a plate): roll up over it.
				// (Rolling into it, not dropping onto it.)
				step := normal.y < 0 && pos.y + r - q.y <= s.tuning.assist.step_up && abs(vel.x) > 2 * abs(vel.y)
				if absorb && corner && !step {
					before := vel^
					vel^ -= vn * normal
					for i in 0 ..< 2 {
						if vel[i] * before[i] <= 0 do vel[i] = 0 // turned round (or pushed from rest)
						else if abs(vel[i]) > abs(before[i]) do vel[i] = before[i]
					}
				} else {
					e := impact > bounce_min ? bounce : 0
					vel^ -= (1 + e) * vn * normal
				}
			}
			// Record once per surface direction.
			dup := false
			for &c in out[:n] {
				if linalg.dot(c.normal, normal) > 0.95 && c.block == block && c.saw < 0 {
					c.impact = max(c.impact, impact)
					dup = true
				}
			}
			if !dup && n < len(out) {
				out[n] = {normal = normal, impact = impact, block = block, saw = -1}
				n += 1
			}
		}
		n = collide_seesaws(s, pos, vel, r, out, n, drop)
	}
	return n
}

// Sticky wall splat (Mark): flying into a wall fast, Squishy sticks to it
// for ball.wall_splat s instead of bouncing off, flattened against it, so a
// wall kick out of it (wall to wall) is easy to time. A kick ends it.
// Only flying mostly sideways into a flat face: a jump rising past a
// ledge's lip isn't stopped.
wall_splat :: proc(s: ^State, contacts: []Contact, before: Vec2, dt: f32) {
	b := &s.ball
	bt := &s.tuning.ball
	if bt.wall_splat <= 0 || b.grounded || b.in_water || b.form != .Ball {
		b.wall_splat_t = 0
		return
	}
	for c in contacts {
		// A flat wall face, flown into mostly sideways (rising past a ledge's
		// lip keeps its climb).
		if abs(c.normal.x) <= 0.9 || c.impact < bt.wall_splat_speed || b.wall_splat_t > 0 || slick(s, c.block) do continue
		if abs(before.y) > abs(before.x) do continue
		b.wall_splat_t = bt.wall_splat
		b.dash_t, b.burst_t, b.kick_cd = 0, 0, 0 // (a kick from here on unsticks)
		look_impact(&s.look, c.normal, c.impact * 1.5, s.tuning.look)
		note_input(s, "wall splat at %.1f u/s", c.impact)
	}
	if b.wall_splat_t <= 0 do return
	if b.kick_cd > 0 || b.wall_side == 0 && b.wall_splat_t < bt.wall_splat {
		b.wall_splat_t = 0 // kicked off (or slid off the wall's end)
		return
	}
	b.wall_splat_t = max(b.wall_splat_t - dt, 0)
	// Stuck: no bounce, no fall, pressed on.
	side := b.wall_side != 0 ? f32(b.wall_side) : 0
	b.vel = {side * 0.5, 0}
}
