/*
Touches to actions.

	Move   hold anywhere left of the ball (on screen) to roll left, right of
	       it to roll right. Every finger that is still a move finger
	       (gestures.is_move_finger) votes; a finger right on top of the ball
	       doesn't.
	Swipe  kick (kick.odin).
	Spin   disc in the air, duck on the ground (physics.odin).
	Tap    back to a ball.

A finger counts as a move finger the moment it lands, so rolling has no
delay; if it turns into a swipe or spin in its first move_lock seconds it
stops moving the ball. The cost is a nudge of a few frames toward wherever
a swipe started.
*/
package game

import "../gestures"

Touch_Phase :: gestures.Touch_Phase
Touch_Event :: gestures.Touch

touch :: proc(s: ^State, e: Touch_Event) {
	gestures.feed(&s.recognizer, e)
	if e.phase == .Down && in_neutral(s, e.pos) {
		// Squishy's own column: never moves the ball. In the air it's a
		// hang tap; on the ground it charges a dash.
		gestures.set_charge(&s.recognizer, e.id)
		if s.ball.grounded {
			s.ball.charge_finger, s.ball.charge_t = e.id, 0
		} else {
			start_hang(s)
		}
	}
	for g in gestures.take(&s.recognizer) do handle_gesture(s, g)
}

// Is a point (pt) in Squishy's column: within neutral_pt of the ball's x?
in_neutral :: proc(s: ^State, p: Vec2) -> bool {
	if s.screen.x <= 0 do return false
	ball_pt := world_to_px(s, s.ball.pos).x / s.px_per_pt
	return abs(p.x - ball_pt) <= neutral_half(s)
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
		swipe(s, g.dir, {finger = g.finger, from = g.pos, len = g.len, hold = g.hold}) // logs the kick, or "swipe" when nothing was in reach
	case .Spin:
		log_event(s, g.kind)
		spin(s, g.angle)
	case .Tap:
		if s.ball.form != .Ball {
			log_event(s, g.kind)
			cancel_form(s)
			haptic(s, 0.4, 0.6)
		}
	case .None:
	}
}

// -1, 0 or +1 from the fingers and (desktop) the keys.
move_intent :: proc(s: ^State) -> f32 {
	sum := s.key_move
	if s.screen.x > 0 {
		ball_pt := world_to_px(s, s.ball.pos).x / s.px_per_pt
		dead := neutral_half(s)
		for &f in s.recognizer.fingers {
			if !gestures.is_move_finger(&f) do continue
			dx := f.pos.x - ball_pt
			if dx > dead do sum += 1
			else if dx < -dead do sum -= 1
		}
	}
	return clamp(sum, -1, 1)
}
