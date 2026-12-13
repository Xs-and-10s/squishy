package game

/*
Feel targets (movement constants pass). Instead of 62 raw numbers, about
15 things you can feel: how high each jump goes, how long a jump takes to
peak, how quickly you get up to speed, how far you slide when you let go.
The TUN panel's first page, FEEL, shows each as it is now, measured by
running the real physics on a flat floor. Press − or + and the constants
behind it are solved so the game hits the new value:

	jump height        kick.full_jump_speed
	jump time          ball.gravity (every jump height kept)
	fall weight        ball.fall_gravity (every jump height kept)
	hop height         kick.ground_speed (a short flick)
	double height      kick.double_jump_speed
	super height       kick.super_jump
	critical height    ball.critical_jump
	hang height        kick.hang_high_carry (the Hang Tap's N jump)
	climb height       kick.samewall_up (one same-wall jump)
	roll speed, time   ball.roll_max, ball.roll_accel (time to roll speed)
	run speed, time    ball.run_max, ball.run_accel (time to run speed)
	stop distance      ball.ground_friction (letting go at run speed)
	turn time          ball.air_brake (air turnaround at air_max)
	swing reach        ball.air_accel (the wall swing: off a wall's bottom end,
	                   holding into it, how far under it you get by 3 u down)

A change keeps everything else you can feel where it was: a floatier jump
time re-solves gravity and then every launch speed, so all the heights
stay put. The solved constants show (yellow) on their own pages, and COPY
lists them as usual.
*/

Feel :: enum u8 {
	Jump_Height,
	Jump_Time,
	Fall_Weight,
	Hop_Height,
	Double_Height,
	Super_Height,
	Critical_Height,
	Hang_Height,
	Climb_Height,
	Roll_Speed,
	Roll_Time,
	Run_Speed,
	Run_Time,
	Stop_Distance,
	Turn_Time,
	Swing_Reach,
}

FEEL_NAMES := [Feel]string {
	.Jump_Height     = "jump height",
	.Jump_Time       = "jump time",
	.Fall_Weight     = "fall weight",
	.Hop_Height      = "hop height",
	.Double_Height   = "double height",
	.Super_Height    = "super height",
	.Critical_Height = "critical height",
	.Hang_Height     = "hang height",
	.Climb_Height    = "climb height",
	.Roll_Speed      = "roll speed",
	.Roll_Time       = "roll time",
	.Run_Speed       = "run speed",
	.Run_Time        = "run time",
	.Stop_Distance   = "stop distance",
	.Turn_Time       = "turn time",
	.Swing_Reach     = "swing reach",
}

// Units, as shown.
FEEL_UNITS := [Feel]string {
	.Jump_Height = "u", .Jump_Time = "s", .Fall_Weight = "x", .Hop_Height = "u", .Double_Height = "u",
	.Super_Height = "u", .Critical_Height = "u", .Hang_Height = "u", .Climb_Height = "u",
	.Roll_Speed = "u/s", .Roll_Time = "s", .Run_Speed = "u/s", .Run_Time = "s", .Stop_Distance = "u", .Turn_Time = "s",
	.Swing_Reach = "u",
}

// − / + steps.
FEEL_STEPS := [Feel]f32 {
	.Jump_Height = 0.25, .Jump_Time = 0.02, .Fall_Weight = 0.05, .Hop_Height = 0.25,
	.Double_Height = 0.25, .Super_Height = 0.25, .Critical_Height = 0.25, .Hang_Height = 0.25,
	.Climb_Height = 0.1, .Roll_Speed = 0.5, .Roll_Time = 0.02, .Run_Speed = 0.5, .Run_Time = 0.05,
	.Stop_Distance = 0.25, .Turn_Time = 0.02, .Swing_Reach = 0.1,
}

@(private = "file")
dt_of :: proc(t: Tuning) -> f32 {return 1.0 / f32(t.sim_hz)}

// A straight-up launch at vy from the floor: how high, and when it peaks.
jump_rise :: proc(t: Tuning, vy: f32) -> (rise, apex_t: f32) {
	f := flat_state(t)
	defer free(f)
	f.ball.vel, f.ball.grounded = {0, -vy}, false
	y0 := f.ball.pos.y
	tt: f32
	for i in 0 ..< 1200 {
		tick(f, dt_of(t))
		tt += dt_of(t)
		if y0 - f.ball.pos.y > rise {
			rise, apex_t = y0 - f.ball.pos.y, tt
		}
		if i > 5 && (f.ball.grounded || f.ball.vel.y > 0 && tt > apex_t + 0.05) do break
	}
	return
}

// What you feel now (measured with tuning t).
feel_measure :: proc(t: Tuning, f: Feel) -> f32 {
	kt, bt := t.kick, t.ball
	switch f {
	case .Jump_Height:
		r, _ := jump_rise(t, kt.full_jump_speed)
		return r
	case .Jump_Time:
		_, at := jump_rise(t, kt.full_jump_speed)
		return at
	case .Fall_Weight:
		return bt.fall_gravity
	case .Hop_Height:
		r, _ := jump_rise(t, kt.ground_speed)
		return r
	case .Double_Height:
		r, _ := jump_rise(t, kt.double_jump_speed)
		return r
	case .Super_Height:
		r, _ := jump_rise(t, kt.super_jump)
		return r
	case .Critical_Height:
		r, _ := jump_rise(t, kt.full_jump_speed * bt.critical_jump)
		return r
	case .Climb_Height:
		r, _ := jump_rise(t, kt.samewall_up)
		return r
	case .Hang_Height:
		s := flat_state(t)
		defer free(s)
		s.ball.pos, s.ball.grounded = {0, 18}, false
		tick(s, dt_of(t))
		start_hang(s)
		hang_move(s, {0, -1})
		y0 := s.ball.pos.y
		h: f32
		for _ in 0 ..< 1200 {
			tick(s, dt_of(t))
			h = max(h, y0 - s.ball.pos.y)
			if s.ball.vel.y > 0 do break
		}
		return h
	case .Roll_Speed:
		return bt.roll_max
	case .Run_Speed:
		return bt.run_max
	case .Roll_Time, .Run_Time:
		s := flat_state(t)
		defer free(s)
		s.key_move = 1
		goal := f == .Roll_Time ? bt.roll_max : bt.run_max
		tt: f32
		for _ in 0 ..< t.sim_hz * 20 {
			tick(s, dt_of(t))
			tt += dt_of(t)
			if s.ball.vel.x >= goal - 0.05 do return tt
		}
		return tt
	case .Stop_Distance:
		s := flat_state(t)
		defer free(s)
		s.ball.vel.x = bt.run_max
		x0 := s.ball.pos.x
		for _ in 0 ..< t.sim_hz * 20 {
			tick(s, dt_of(t))
			if s.ball.vel.x <= 0.05 do break
		}
		return s.ball.pos.x - x0
	case .Turn_Time:
		s := flat_state(t)
		defer free(s)
		s.ball.pos, s.ball.vel, s.ball.grounded = {0, 5}, {bt.air_max, 0}, false
		s.key_move = -1
		tt: f32
		for _ in 0 ..< t.sim_hz * 5 {
			tick(s, dt_of(t))
			tt += dt_of(t)
			if s.ball.vel.x <= -bt.air_max + 0.05 do break
		}
		return tt
	case .Swing_Reach:
		// Sliding down a wall that ends in mid-air (its face at x 0, its
		// end at y 10), holding into it: how far under it you've swung by
		// 3 u below its end.
		s := flat_state(t)
		defer free(s)
		add_solid(&s.room, {-4, 0, 4, 10})
		refresh_live(&s.room)
		s.ball.pos, s.ball.vel, s.ball.grounded = {bt.radius, 6}, {0, bt.wall_slide}, false
		s.key_move = -1
		for _ in 0 ..< t.sim_hz * 5 {
			tick(s, dt_of(t))
			if s.ball.pos.y >= 13 || s.ball.grounded do break
		}
		return -s.ball.pos.x
	}
	return 0
}

// The constant a feel is solved through, and its range.
@(private = "file")
feel_knob :: proc(t: ^Tuning, f: Feel) -> (p: ^f32, lo, hi: f32) {
	switch f {
	case .Jump_Height:     return &t.kick.full_jump_speed, 1, 80
	case .Hop_Height:      return &t.kick.ground_speed, 1, 80
	case .Double_Height:   return &t.kick.double_jump_speed, 0.5, 80
	case .Super_Height:    return &t.kick.super_jump, 1, 100
	case .Critical_Height: return &t.ball.critical_jump, 1, 4
	case .Hang_Height:     return &t.kick.hang_high_carry, 0, 80
	case .Climb_Height:    return &t.kick.samewall_up, 0.5, 60
	case .Roll_Time:       return &t.ball.roll_accel, 1, 1000
	case .Run_Time:        return &t.ball.run_accel, 0.05, 400
	case .Stop_Distance:   return &t.ball.ground_friction, 0.5, 1000
	case .Turn_Time:       return &t.ball.air_brake, 1, 3000
	case .Swing_Reach:     return &t.ball.air_accel, 1, 400
	case .Jump_Time:       return &t.ball.gravity, 5, 300
	case .Fall_Weight:     return &t.ball.fall_gravity, 0.1, 5
	case .Roll_Speed:      return &t.ball.roll_max, 0.5, 60
	case .Run_Speed:       return &t.ball.run_max, 0.5, 80
	}
	return nil, 0, 0
}

// Bisects f's knob until f measures target (the knob's range clamps it).
// keep: for jump time, the jump height to hold while gravity changes.
@(private = "file")
solve_feel :: proc(t: ^Tuning, f: Feel, target: f32, keep: f32 = 0) {
	p, lo, hi := feel_knob(t, f)
	measure :: proc(t: ^Tuning, f: Feel, keep: f32) -> f32 {
		if f != .Jump_Time do return feel_measure(t^, f)
		// Gravity just changed: the jump keeps its height; when does it peak?
		solve_feel(t, .Jump_Height, keep)
		_, at := jump_rise(t^, t.kick.full_jump_speed)
		return at
	}
	p^ = lo
	at_lo := measure(t, f, keep)
	p^ = hi
	at_hi := measure(t, f, keep)
	up := at_hi > at_lo
	for _ in 0 ..< 18 {
		mid := (lo + hi) * 0.5
		p^ = mid
		if (measure(t, f, keep) < target) == up do lo = mid
		else do hi = mid
	}
	p^ = (lo + hi) * 0.5
	measure(t, f, keep) // (and the jump speed for it)
}

// Sets one feel to value, keeping every other where it was.
feel_set :: proc(t: ^Tuning, f: Feel, value: f32) {
	before: [Feel]f32
	for g in Feel do before[g] = feel_measure(t^, g)
	switch f {
	case .Fall_Weight, .Roll_Speed, .Run_Speed:
		p, lo, hi := feel_knob(t, f)
		p^ = clamp(value, lo, hi)
	case .Jump_Time:
		solve_feel(t, .Jump_Time, value, before[.Jump_Height])
	case .Jump_Height, .Hop_Height, .Double_Height, .Super_Height, .Critical_Height, .Hang_Height,
	     .Climb_Height, .Roll_Time, .Run_Time, .Stop_Distance, .Turn_Time, .Swing_Reach:
		solve_feel(t, f, value)
		before[f] = value
	}
	// Everything else back where it was.
	keep := [?]Feel{.Jump_Height, .Hop_Height, .Double_Height, .Super_Height, .Critical_Height, .Hang_Height, .Climb_Height, .Roll_Time, .Run_Time, .Stop_Distance, .Swing_Reach}
	for g in keep {
		if g == f do continue
		if abs(feel_measure(t^, g) - before[g]) > 0.01 do solve_feel(t, g, before[g])
	}
}

// The feels with the default tuning (measured once).
feel_default :: proc(f: Feel) -> f32 {
	@(static) vals: [Feel]f32
	@(static) done: bool
	if !done {
		for g in Feel do vals[g] = feel_measure(DEFAULT_TUNING, g)
		done = true
	}
	return vals[f]
}

// Is this panel value (by name) one a feel is solved through?
feel_solved :: proc(name: string) -> bool {
	switch name {
	case "kick.full_jump_speed", "ball.gravity", "ball.fall_gravity", "kick.ground_speed", "kick.double_jump_speed",
	     "kick.super_jump", "ball.critical_jump", "kick.hang_high_carry", "kick.samewall_up", "ball.roll_max",
	     "ball.roll_accel", "ball.run_max", "ball.run_accel", "ball.ground_friction", "ball.air_brake", "ball.air_accel":
		return true
	}
	return false
}
