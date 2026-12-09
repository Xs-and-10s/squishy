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
	for g in gestures.take(&s.recognizer) do handle_gesture(s, g)
}

cancel_touches :: proc(s: ^State) {
	gestures.cancel_all(&s.recognizer)
}

handle_gesture :: proc(s: ^State, g: gestures.Gesture) {
	switch g.kind {
	case .Swipe:
		swipe(s, g.dir, g.finger) // logs the kick, or "swipe" when nothing was in reach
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
		dead := s.tuning.ball.radius * px_per_u(s) / s.px_per_pt
		for &f in s.recognizer.fingers {
			if !gestures.is_move_finger(&f) do continue
			dx := f.pos.x - ball_pt
			if dx > dead do sum += 1
			else if dx < -dead do sum -= 1
		}
	}
	return clamp(sum, -1, 1)
}
