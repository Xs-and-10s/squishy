package game

import "core:math"

/*
The haptic vocabulary: every event has its own feel, a short pattern of
taps (transients) and buzzes (continuous), so you can tell a jump from a
kick from a landing with your eyes shut. Intensity and sharpness are Core
Haptics' 0 to 1 (sharpness: 0 a dull thud, 1 a crisp click). haptic.strength
scales them all.

Ongoing ones (haptics_tick): a rolling texture of light ticks, one per
haptic.roll_tick u rolled on stone at speed (none on ice: smooth); a
heartbeat through the Hang Tap's slow motion; a button's countdown ticking
(faster at the end); a gate's rumble while it moves.

A frame's haptics go to the phone together, as one pattern (iOS:
platform.m sq_haptic_events).
*/

Haptic :: struct {
	intensity, sharpness: f32,
	at:  f32, // s after now
	dur: f32, // s: 0 = a tap (transient), else a buzz (continuous)
}

MAX_HAPTICS :: 48

Buzz :: enum u8 {
	Land,         // scaled by the impact
	Jump,
	Double_Jump,
	Wall_Jump,
	Kick,         // a kick at a wall or the ceiling
	Enemy_Hit,    // a kick, dash or burst that hurts an enemy
	Enemy_Bounce, // off a spiked one, or a plain one stood on
	Ledge_Pop,
	Skid,
	Hang,         // the Hang Tap begins
	Hang_Move,    // its burst
	Dash,
	Thump_Land,
	Disc,
	Duck,
	Back_To_Ball,
	Hurt,
	Splat,
	Checkpoint,
	Water_In,
	Shock_Ready,
	Shock,
	Spring,
	Bumper,
	Crack,
	Break,
	Crumble_Wake,
	Switch,
	Button,
	Plate,
	Gate_Opens,
	Gate_Locks,
	Timer_Tick,
	Heartbeat,
	Roll_Tick,
	Stroke,       // a swim stroke
	Break_Ice,    // floating ice shatters
	Rain_Start,   // a dark cloud starts raining
	Pierce,       // a Hang Tap dash plows through an enemy (juice.odin)
	Fruit_Pop,    // a defeated enemy pops like a fruit (deaths.odin)
	Chain,        // an air-attack chain's next link (flair.odin; scale = link / 16)
	Fanfare,      // through a Lollipop: a trumpet trill (scale = Lollipops / 3)
	Cue_Tick,     // the takeoff cue's countdown (scale 1/3, 2/3, then 1 on the mark: the TOCK)
	Boss_Land,    // Saggy lands (scale: 1 Big, 0.5 Medium) (boss.odin)
	Boss_Split,   // ...splits in two: goo tearing
	Boss_Merge,   // ...two twins merge back: a slurp
	Stem_Up,      // a Lollipop's stem springs up after the win (scale = 1/3, 2/3, 1)
	Boss_Thump,   // a thump goes into Saggy (scale: 1 Big, 0.6 Medium): a heavy hit and a deep rumble
	Boss_Wave,    // his landing's shockwave runs close by you: a low rumble
	Vortex_Caught, // a vortex's eye takes Squishy: a gulp, then it spins him (water.odin)
	Hatch_Tick,   // a hatch's count-in lamp lights, in a Hang Tap under it (scale 1/3, 2/3, 1) (logic.odin)
	Hatch_Open,   // ...and its leaves part: a pop
	Hatch_Bonk,   // bonked on a shut hatch: a thwup (scale: how hard)
}

// One tap or buzz, at strength.
haptic :: proc(s: ^State, intensity, sharpness: f32, at: f32 = 0, dur: f32 = 0) {
	if !s.tuning.haptics || s.haptic_n >= MAX_HAPTICS do return
	k := s.tuning.haptic.strength
	s.haptics[s.haptic_n] = {clamp(intensity * k, 0, 1), clamp(sharpness, 0, 1), at, dur}
	s.haptic_n += 1
}

// The pattern for an event. scale: how hard (a landing's impact, 0 to 1).
buzz :: proc(s: ^State, kind: Buzz, scale: f32 = 1) {
	sfx(s, kind, scale) // (and its sound: sound.odin)
	ht := &s.tuning.haptic
	k := clamp(scale, 0, 1)
	switch kind {
	case .Land:
		// A soft landing: one dull tap; a hard one adds a short buzz.
		haptic(s, 0.25 + 0.65 * k, 0.35 - 0.2 * k)
		if k > 0.5 do haptic(s, 0.5 * k, 0.1, 0.01, 0.05 * k)
	case .Jump:
		haptic(s, 0.35, 0.75)
	case .Double_Jump:
		haptic(s, 0.35, 0.8)
		haptic(s, 0.5, 0.9, 0.05)
	case .Wall_Jump:
		// The goo grips, then springs off.
		haptic(s, 0.4, 0.4)
		haptic(s, 0.7, 0.85, 0.04)
	case .Kick:
		haptic(s, 0.6, 0.6)
	case .Enemy_Hit:
		haptic(s, 1, 0.9)
		haptic(s, 0.6, 0.2, 0.01, 0.07)
	case .Enemy_Bounce:
		haptic(s, 0.7, 0.5)
		haptic(s, 0.4, 0.7, 0.06)
	case .Ledge_Pop:
		haptic(s, 0.35, 0.6)
	case .Skid:
		haptic(s, 0.35, 0.15, 0, 0.08)
	case .Hang:
		// The world drops into slow motion: a deep, soft swell.
		haptic(s, 0.45, 0.15, 0, 0.12)
		haptic(s, 0.5, 0.7, 0.12)
	case .Hang_Move:
		haptic(s, 1, 1)
		haptic(s, 0.55, 0.5, 0.01, 0.1)
	case .Dash:
		haptic(s, 0.8, 0.9)
		haptic(s, 0.4, 0.6, 0.01, 0.08)
	case .Thump_Land:
		haptic(s, 1, 0.2)
		haptic(s, 0.8, 0.05, 0.01, 0.18)
	case .Disc:
		haptic(s, 0.3, 0.5, 0, 0.06)
		haptic(s, 0.45, 0.8, 0.07)
	case .Duck:
		haptic(s, 0.3, 0.3, 0, 0.05)
	case .Back_To_Ball:
		haptic(s, 0.35, 0.6)
	case .Hurt:
		haptic(s, 1, 0.8)
		haptic(s, 0.7, 0.1, 0.02, 0.22)
	case .Splat:
		// Big and wet, dying away.
		haptic(s, 1, 0.3)
		for i in 0 ..< 4 do haptic(s, 0.8 - f32(i) * 0.18, 0.1, 0.02 + f32(i) * 0.12, 0.12)
	case .Checkpoint:
		haptic(s, 0.4, 0.7)
		haptic(s, 0.6, 0.9, 0.09)
	case .Water_In:
		haptic(s, 0.5 * k + 0.2, 0.1, 0, 0.12)
	case .Shock_Ready:
		haptic(s, 0.3, 0.9)
	case .Shock:
		// The discharge: a hard crack, then a buzzing rumble dying away.
		haptic(s, 1, 1)
		haptic(s, 0.8, 0.9, 0.01, 0.12)
		for i in 0 ..< 5 do haptic(s, 0.7 - f32(i) * 0.12, 0.6, 0.14 + f32(i) * 0.06, 0.05)
	case .Spring:
		// A plunger: rising taps, then the launch.
		haptic(s, 0.4, 0.5)
		haptic(s, 0.7, 0.7, 0.025)
		haptic(s, 1, 0.9, 0.05)
	case .Bumper:
		haptic(s, 1, 1)
	case .Crack:
		haptic(s, 0.5, 1)
		haptic(s, 0.3, 1, 0.03)
	case .Break:
		// A crunch: three fast, fading taps.
		haptic(s, 0.9, 1)
		haptic(s, 0.65, 0.9, 0.025)
		haptic(s, 0.4, 0.8, 0.05)
	case .Crumble_Wake:
		haptic(s, 0.3, 0.3, 0, 0.1)
	case .Switch:
		haptic(s, 0.75, 1)
		haptic(s, 0.4, 0.8, 0.05)
	case .Button:
		haptic(s, 0.5, 0.65)
	case .Plate:
		haptic(s, 1, 0.15)
		haptic(s, 0.7, 0.6, 0.08)
	case .Gate_Opens:
		haptic(s, 0.5, 0.4)
	case .Gate_Locks:
		haptic(s, 0.9, 0.35)
		haptic(s, 0.5, 0.2, 0.01, 0.1)
	case .Timer_Tick:
		haptic(s, ht.tick, 1)
	case .Cue_Tick:
		if k >= 0.99 do haptic(s, 0.8, 0.9)
		else do haptic(s, 0.3 + 0.2 * k, 1)
	case .Heartbeat:
		haptic(s, ht.heartbeat, 0.15)
		haptic(s, ht.heartbeat * 0.7, 0.15, 0.13)
	case .Roll_Tick:
		haptic(s, ht.roll * k, 0.55)
	case .Stroke:
		haptic(s, 0.25, 0.5)
	case .Break_Ice:
		// A shatter: crisp, fast, lighter than stone.
		haptic(s, 0.8, 1)
		haptic(s, 0.5, 1, 0.02)
		haptic(s, 0.35, 1, 0.045)
		haptic(s, 0.2, 1, 0.08)
	case .Rain_Start:
		// Far thunder.
		haptic(s, 0.3, 0.05, 0.05, 0.4)
	case .Fanfare:
		// Ta-da: three quick taps and a held swell.
		haptic(s, 0.5, 0.8)
		haptic(s, 0.6, 0.85, 0.09)
		haptic(s, 0.8, 0.9, 0.18)
		haptic(s, 0.5 + 0.4 * k, 0.4, 0.27, 0.2)
	case .Chain:
		// A bright tick, crisper up the chain.
		haptic(s, 0.3 + 0.3 * k, 0.95)
		haptic(s, 0.25, 1, 0.045)
	case .Fruit_Pop:
		// A soft wet squelch, under the hit's crack.
		haptic(s, 0.45, 0.3, 0.04, 0.06)
	case .Boss_Land:
		// A heavy body coming down: a dull thud (Big's carries).
		haptic(s, 0.35 + 0.4 * k, 0.15)
		if k > 0.75 do haptic(s, 0.4, 0.05, 0.02, 0.12)
	case .Boss_Split:
		// Goo tearing: a stretch, then the snap.
		haptic(s, 0.4, 0.2, 0, 0.12)
		haptic(s, 0.9, 0.7, 0.14)
	case .Boss_Merge:
		haptic(s, 0.35, 0.2, 0, 0.15)
	case .Boss_Thump:
		// In: a hard crack, then a deep rumble that sags away.
		haptic(s, 1, 0.85)
		haptic(s, 1, 0.1, 0.01, 0.12 + 0.12 * k)
		haptic(s, 0.6, 0.05, 0.14 + 0.12 * k, 0.15)
	case .Boss_Wave:
		haptic(s, 0.45, 0.1, 0, 0.12)
	case .Hatch_Tick:
		haptic(s, 0.3 + 0.2 * k, 1)
	case .Hatch_Open:
		haptic(s, 0.75, 0.85)
	case .Hatch_Bonk:
		haptic(s, 0.4 + 0.4 * k, 0.3)
	case .Vortex_Caught:
		// Grabbed: a soft thud, then a churning rumble.
		haptic(s, 0.7, 0.3)
		haptic(s, 0.45, 0.1, 0.05, 0.3)
	case .Stem_Up:
		haptic(s, 0.3 + 0.3 * k, 0.8)
	case .Pierce:
		// Tearing through: a deep rumble under the hit, dying away.
		haptic(s, 0.9, 0.25, 0.02, 0.16)
		haptic(s, 0.5, 0.1, 0.18, 0.12)
	}
}

// The ongoing ones, each (real-time) tick.
haptics_tick :: proc(s: ^State, dt: f32) {
	b := &s.ball
	ht := &s.tuning.haptic
	h := &s.haptic_state
	// Rolling on a hard floor at speed: a light tick every roll_tick u.
	if b.grounded && b.form == .Ball && !b.on_ice && abs(b.vel.x) >= ht.roll_speed && ht.roll > 0 {
		h.rolled += abs(b.vel.x) * dt * (b.hang_t > 0 ? s.tuning.kick.hang_scale : 1)
		if h.rolled >= ht.roll_tick {
			h.rolled -= ht.roll_tick
			buzz(s, .Roll_Tick, abs(b.vel.x) / max(s.tuning.ball.roll_max, 1))
		}
	} else {
		h.rolled = 0
	}
	// The Hang Tap's slow motion: a slow heartbeat.
	if b.hang_t > 0 {
		h.beat -= dt
		if h.beat <= 0 {
			h.beat = ht.heartbeat_every
			buzz(s, .Heartbeat)
		}
	} else {
		h.beat = ht.heartbeat_every * 0.5 // the first comes half a beat in
	}
	// A button's countdown: a tick a second, then faster at the end.
	left := f32(0)
	for c in Channel do if s.room.channel_t[c] > 0 do left = max(left, s.room.channel_t[c])
	if left > 0 {
		every: f32 = left < s.tuning.logic.button_warn ? 0.25 : 1
		h.tick = min(h.tick, every) - dt // (into the last stretch: faster at once)
		if h.tick <= 0 {
			h.tick = every
			buzz(s, .Timer_Tick)
		}
	} else {
		h.tick = 1
	}
	// The shock charging: a buzzing rumble, stronger as it builds.
	if k := shock_build(s); k > 0 {
		h.shock -= dt
		if h.shock <= 0 {
			h.shock = 0.07
			haptic(s, 0.15 + 0.45 * k, 0.75, 0, 0.07)
		}
	} else {
		h.shock = 0
	}
	// A gate on the move: a low rumble.
	moving := false
	for k in s.room.blocks[:s.room.block_n] do if k.kind == .Gate && (k.gate == .Opening && k.at < 1 || k.gate == .Closing) do moving = true
	if moving {
		h.rumble -= dt
		if h.rumble <= 0 {
			h.rumble = 0.1
			haptic(s, 0.35, 0.05, 0, 0.1)
		}
	} else {
		h.rumble = 0
	}
}

Haptic_State :: struct {
	rolled: f32, // u rolled since the last roll tick
	beat:   f32, // s to the next heartbeat
	tick:   f32, // s to the next timer tick
	rumble: f32, // s to the next gate rumble
	shock:  f32, // s to the next shock-charge buzz
}

_ :: math
