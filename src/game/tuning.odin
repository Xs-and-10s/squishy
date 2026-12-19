/*
Every feel number, in one struct. Systems read s.tuning and never hardcode a
value. Defaults live here; tuning.json5 at the repo root overrides them and
is compiled in (#load), so on a phone you edit it and press Run again.

Units: distances in u (world units; the ball is a little under 1 u across),
speeds in u/s, accelerations in u/s², times in seconds, angles in degrees.
Gesture distances are in points (pt) on the screen.

All values are first guesses until they've been felt on a phone.
*/
package game

import "core:encoding/json"
import "core:log"

import "../gestures"

TUNING_FILE :: #load("../../tuning.json5")

// The camera's framing held sideways: only 12 u of height, more width, and
// no iOS Reachability to keep clear of.
Camera_Shape :: struct {
	lookahead:     f32, // s (camera_lookahead)
	lead_max:      f32, // u (camera_lead_max)
	ground_y:      f32, // camera_ground_y
	window_top:    f32, // camera_window_top
	window_bottom: f32, // camera_window_bottom
	ball_max_y:    f32, // camera_ball_max_y
}

Tuning :: struct {
	sim_hz:           int, // fixed physics ticks per second
	view_short:       f32, // u of world across the screen's short side
	camera_follow:    f32, // how quickly the camera catches up (1/s), sideways
	camera_lookahead: f32, // s of velocity the camera looks ahead...
	camera_lead_max:  f32, // ...at most this many u...
	camera_lead_rate: f32, // ...and the lead eases this fast (1/s): a turnaround swings the view
	camera_dead_zone: f32, // u the target can wander sideways before the camera moves
	camera_recenter:  f32, // at rest on a floor, it centers the ball again this fast (1/s)
	camera_catchup:   f32, // the follow is this much faster per u the camera is off its target (1/s/u)
	camera_follow_y:  f32, // how quickly the camera catches up (1/s), up and down
	camera_accel_y:   f32, // u/s/s: the most its up-down speed changes (0 = no limit)
	camera_ground_y:  f32, // on a floor or a wall the ball sits this far down the screen (0 top, 1 bottom)
	camera_window_top: f32, // in the air the camera holds its height while the ball stays below this...
	camera_window_bottom: f32, // ...and above this
	camera_fall_speed: f32, // falling faster than this (u/s), the window's bottom rises...
	camera_fall_full: f32, // ...until at this speed...
	camera_fall_y:    f32, // ...it's here: the view leads down to where you'll land
	camera_ball_max_y: f32, // the ball never sits lower than this fraction of the screen (0 top, 1 bottom)
	camera_edge_margin: f32, // the ball never sits closer than this fraction of the width to a side (shows solid beyond the room)
	camera_land:      Camera_Shape, // held sideways (landscape) these replace the camera_* above
	neutral_pt:       f32, // pt each side of the ball's x: Squishy's own column (no move; hang tap, dash charge)
	neutral_speed_pt: f32, // ...wider by this many pt per u/s of speed, for touches landing there...
	neutral_lead:     f32, // ...and stretched this many s ahead of a moving ball
	debug_overlay:    bool, // touches, gestures, kick targets (F1 on desktop)
	haptics:          bool, // iPhone only
	haptic:           Haptic_Tuning,
	sounds:           bool,
	sound:            Sound_Tuning,

	gestures: gestures.Config,
	ball:     Ball_Tuning,
	kick:     Kick_Tuning,
	disc:     Disc_Tuning,
	enemy:    Enemy_Tuning,
	look:     Look_Tuning,
	abilities: Abilities,
	assist:   Assist_Tuning,
	health:   Health_Tuning,
	water:    Water_Tuning,
	blocks:   Block_Tuning,
	movers:   Mover_Tuning,
	logic:    Logic_Tuning,
	juice:    Juice_Tuning,
	boss:     Boss_Tuning, // Saggy (boss.odin)
}

// Platforms with a behavior (blocks.odin).
Block_Tuning :: struct {
	crumble_shake:  f32, // s cracked stone shakes once you're on it before it falls (for good)
	cloud_wait:     f32, // s a cloud holds you before it poofs...
	cloud_regrow:   f32, // ...and s until it's back
	spring_burst:   f32, // u/s a spring launches you at, at once (like a hang move)...
	spring_burst_time: f32, // ...for this many s...
	spring_speed:   f32, // ...then carries on at this (a bounce of about 9 u)...
	spring_boost:   f32, // ...or this with an up-swipe just before landing or just after (about 13 u)...
	spring_thump:   f32, // ...or this when a thump lands on it (about 20 u; Mark's idea)...
	spring_window:  f32, // ...within this many s after the bounce
	ice_grip:       f32, // on ice braking, turning and friction have this much of their strength...
	ice_accel:      f32, // ...and speeding up this much
	bumper_burst:   f32, // u/s a bumper knocks you away at, at once, however lightly you touch it...
	bumper_burst_time: f32, // ...for this many s...
	bumper_speed:   f32, // ...then carrying on at this
	rain_time:      f32, // s a dark cloud rains after you land on it (and while you stand there)...
	rain_speed:     f32, // ...a downdraft this fast (u/s) down to the first solid below
	kicker_up:      f32, // u/s up a kicker pad throws you (at critical speed; level.odin's runway shelf is built for it)
	strong_pop:     f32, // u/s a strong block pops you back off it when an attack breaks it (the attack ends)
}

// Moving platforms (movers.odin).
Mover_Tuning :: struct {
	carry_x:        f32, // how much of a platform's sideways speed you keep when you leave it (1 = all)...
	carry_up:       f32, // ...and of its upward speed (a jump off a rising platform goes higher)
	ride_delay:     f32, // s a ride platform waits once you're on it before it sets off...
	ride_speed:     f32, // ...u/s it goes (on average: it eases off and in)...
	ride_return:    f32, // ...and s after you get off before it heads home
	raft_float:     f32, // how much of a raft is under the surface
	raft_sink:      f32, // u a raft sinks under you...
	raft_sink_rate: f32, // ...at this many u/s (and comes back up as fast)
	raft_bob:       f32, // u a raft bobs up and down...
	raft_bob_period: f32, // ...every this many s
	raft_drift:     f32, // how much of the current's speed a raft drifts at
	seesaw_weight:  f32, // how hard your weight tips a seesaw (rad/s^2, standing at its end)...
	seesaw_spring:  f32, // ...how hard it rights itself...
	seesaw_damp:    f32, // ...how quickly its swing dies down...
	seesaw_max:     f32, // ...degrees it tips at most...
	seesaw_thump:   f32, // ...and rad/s a thump at its end slams it with
	seesaw_slide:   f32, // gravity already pulls you down a tipped seesaw; this adds that much again, times this (enemies too)...
	seesaw_grip:    f32, // ...and your roll's friction on it is times this (so at rest you slide)...
	seesaw_thump_stick: f32, // ...except for this many s after you thump it (planted: wait there for the throw back)
	seesaw_enemy:   f32, // an enemy's weight on a seesaw, as a share of yours
	seesaw_slip:    f32, // degrees of tip past which a walker (plain enemy) loses its footing and slides (a Spiky hovers: never)
	seesaw_fling_omega: f32, // rad/s: a plank swinging faster than this throws what's on its rising end (a thump's slam, not a tip)...
	seesaw_fling:   f32, // ...at this many u/s up (mass 1, a thump's slam: weight.odin)...
	seesaw_fling_max: f32, // ...at most this fast...
	seesaw_mass_power: f32, // ...slower for heavier things: divided by mass to this power...
	seesaw_slam:    f32, // a weight landing on an end swings it by mass × landing speed × this (rad/s per unit)
	weight_home_time: f32, // s a weight lies off its seesaw before it goes home
	seesaw_fling_out: f32, // ...and out, away from the pivot: seesaw_fling × sin(how far its end was tipped down) × this (level: straight up)
	raft_thump:     f32, // u/s a thump landing on a raft pushes it under with...
	raft_land:      f32, // ...and a plain landing, this times its impact (u/s)
	raft_spring:    f32, // how hard it bobs back up...
	raft_damp:      f32, // ...how quickly the bobbing dies...
	raft_dip_max:   f32, // ...and u it goes under at most
}

// The sounds (sound.odin, synth.odin).
Sound_Tuning :: struct {
	volume:       f32, // everything times this (into a soft limiter)
	roll:         f32, // the rolling bed (and the ice hiss) times this
	air:          f32, // air rushing past times this
	drone:        f32, // the Hang Tap's slow-motion drone, this loud
	rain:         f32, // rain (the hiss and the drops) times this...
	rain_drops:   f32, // ...with this many drops a second, in it
	rain_near:    f32, // u: rain is heard from this far away (fading out)
	slow_muffle:  f32, // Hz: in slow motion the mix is low-passed to this...
	slow_pitch:   f32, // ...and new sounds play at this pitch
	water_muffle: f32, // Hz: underwater the mix is low-passed to this
	crush:        f32, // 0..1: bit-crush the mix (fewer levels and samples), for a pixel look
	music:        f32, // the zone tunes (music.odin) this loud (0 = off)
}

// The haptic vocabulary (haptics.odin).
Haptic_Tuning :: struct {
	strength:        f32, // everything times this
	roll:            f32, // rolling texture: a tick this strong at full speed...
	roll_speed:      f32, // ...from this speed (u/s)...
	roll_tick:       f32, // ...one every this many u rolled (none on ice)
	heartbeat:       f32, // the Hang Tap's slow motion: a heartbeat this strong...
	heartbeat_every: f32, // ...every this many s (real time)
	tick:            f32, // a button's countdown: a tick this strong each second (4 a second at the end)
}

// Level logic (logic.odin).
Logic_Tuning :: struct {
	switch_cd:   f32, // s after a switch box flips before another hit flips it again
	button_time: f32, // s a button keeps its channel on (a button can have its own: add_plate's hold)...
	button_warn: f32, // ...its blocks flickering for the last this many s
	ghost_warn:  f32, // s a ghost block flickers before it goes
	hatch_lock:  f32, // s (real) into a Hang Tap under a hatch (a fast ghost) that it first opens (0 = its own rhythm)
	hatch_hold:  bool, // a Hang Tap launch while a hatch looks open holds it open till you're in (the window matches the picture)
	gate_open:   f32, // s a boss gate takes to open (and to shut)
	time_limit:  f32, // s a level run gets (the clock counts down; 0 = no limit, counts up); time up = back to the start
	hurry_at:    f32, // s left when it hurries: the clock turns red...
	hurry_tempo: f32, // ...and the music plays this much faster
	disc_show:   bool, // taking the disc plays its show (show.odin): the controls go away for a moment
	murals:      bool, // move murals (teach.odin): a pictogram of the move before each teach spot
	ghost:       bool, // the ghost demo (teach.odin): a see-through Squishy acts the move out...
	ghost_fails: int,  // ...after this many splats at a teach spot...
	ghost_idle:  f32,  // ...or this many s there without getting past it
}

// Juice pass 2: impact (juice.odin). 0 turns an effect off.
Juice_Tuning :: struct {
	on:           bool, // the whole pass (the JUI debug button flips it)
	stop:         f32,  // s the world freezes on a hit (hit-stop)...
	stop_kill:    f32,  // ...on a defeat...
	stop_hurt:    f32,  // ...when Squishy is hurt
	slow:         f32,  // s of slow motion after the freeze...
	slow_scale:   f32,  // ...with the world at this speed
	shake_hit:    f32,  // u the screen shakes on a hit...
	shake_kill:   f32,  // ...a defeat...
	shake_hurt:   f32,  // ...Squishy hurt...
	shake_thump:  f32,  // ...a thump landing...
	shake_hazard: f32,  // ...an enemy knocked into spikes
	shake_time:   f32,  // s a shake takes to die away
	shake_hz:     f32,  // how fast it shakes
	flash:        f32,  // the screen flash's strength (alpha) on hits Squishy is in...
	flash_time:   f32,  // ...over this many s
	squash:       f32,  // the whole picture stretches this much along Squishy's knockback (pixel look only)...
	squash_time:  f32,  // ...over this many s
	ring:         f32,  // u the knockback ring spreads to...
	ring_time:    f32,  // ...in this many s, fading
	bits:         f32,  // bits a hit throws off an enemy (deaths.odin)
	pop_bits:     f32,  // drops of juice a defeated enemy bursts into...
	corpses:      bool, // ...leaving its skin, flattened (they outlast its respawn, not Squishy's)...
	corpse_flat:  f32,  // ...s it takes to flatten once it lands
	fish_float:   f32,  // u/s a frozen Nibbly floats up, belly-up (0 = stays put, upright)
	bubbles:      f32,  // s between Nibbly's breaths of bubbles (0 = none)
	zap:          f32,  // s a shocked Nibbly is electrocuted (shakes, x-ray bones) before it rolls belly-up (0 = none)
	kick_into:    f32,  // radii a kick's goo foot reaches past what it kicks, into it (flair.odin; 0 = the plain foot)
	kick_star:    f32,  // u: the little star where a kick lands...
	kick_star_time: f32, // ...for this many s
	trail_speed:  f32,  // u/s past which Squishy leaves after-images...
	trail:        f32,  // ...this many (0 = none)...
	trail_gap:    f32,  // ...this many s apart
	chain:        bool, // air attacks in one airtime play rising tones (SMW-like)
	goal_slow:    f32,  // s of slow motion going through a Lollipop...
	goal_slow_scale: f32, // ...at this speed
	glint:        f32,  // a Lollipop's glint as its open moment comes round (0 = none; level.odin)
	flag:         bool, // a checkered race-flag strip on the ground from the run-up to past the Lollipops
	splash:       f32,  // drops thrown going into or out of the water (water.odin)
	water_wave:   f32,  // pt the picture waves side to side while Squishy is underwater (pixel look only)
	skid_dust:    f32,  // puffs of dust a skid turn kicks up, the way Squishy was going (flair.odin; 0 = none)...
	skid_dust_time: f32, // ...lasting about this many s
	skid_slow:    f32,  // s of slow motion as a fast skid turn digs in (0 = none)...
	skid_slow_scale: f32, // ...at this speed...
	skid_slow_speed: f32, // ...only when turning round faster than this (u/s)
}

// Swimming (water.odin).
Water_Tuning :: struct {
	gravity:      f32, // gravity times this in water
	sink_max:     f32, // u/s: the fastest you sink
	drag:         f32, // 1/s: the water's drag on the ball
	swim_speed:   f32, // u/s: holding a direction swims up to this...
	swim_accel:   f32, // ...this fast
	stroke_speed: f32, // u/s: a stroke N/NE/NW/SE/SW adds this along it...
	stroke_dart:  f32, // ...E/W this...
	stroke_dive:  f32, // ...S this
	dive_time:    f32, // s a downward stroke may sink faster than sink_max
	stroke_keep:  f32, // the speed you had keeps this much at a stroke
	stroke_cd:    f32, // s between strokes...
	stroke_queue_max: int, // ...and how many a chained swipe can queue
	shock_radius: f32, // u beyond Squishy's surface the shock reaches
	shock_cd:     f32, // s between shocks
	shock_show:   f32, // s the column finger must rest still before the build-up shows (stage 2)...
	shock_ramp:   f32, // ...and s more to full
	shock_stun:   f32, // s a spiked enemy is stunned
	shock_push:   f32, // u/s a spiked enemy is shoved away
	shock_ring:   f32, // the release ring: 0 none, 1 a shockwave spreading out (in shock_ring_time), 2 at the reach's edge
	shock_ring_time: f32, // s the shockwave takes to spread to the reach
	hop_depth:    f32, // u: an up-stroke with your center this close under the surface hops out...
	hop_speed:    f32, // ...this fast (u/s up)
	entry_keep_x: f32, // the splash: sideways speed kept entering the water...
	entry_keep_y: f32, // ...and vertical
	disc_drag:    f32, // 1/s: the water's drag on the disc (it glides far)...
	disc_gravity: f32, // ...and how much of its gravity it keeps
	bell:         f32, // sinking, the goo flattens this much (the jellyfish bell)
	pulse:        f32, // a stroke's goo pulse, as strong as a kick times this
	fountain_grip:   f32, // 1/s: a fountain's spray takes over your speed this fast...
	fountain_center: f32, // ...and pulls you to its middle (1/s²)
	whirl_grip_top:    f32, // 1/s: a whirlpool eases you into its swing this fast at the top (strokes get out)...
	whirl_grip_bottom: f32, // ...and this fast at the spout (no way out)
	whirl_track:       f32, // 1/s: pulls you back onto the swing's line
	whirl_margin:      f32, // u: past the funnel's side before it lets go
	vortex_blow:  f32, // s a vortex blows out instead of pulling in after a Shock inside it
	vortex_hold:  f32, // a vortex's eye's extra drag (/s): strokes die in it
	vortex_flush: f32, // s in a vortex's eye and it flushes you back to the checkpoint, like a pit (0 = never)
	vortex_shot:  f32, // u/s a Shock in the eye blasts you out, on the way you came in
	vortex_orbit: f32, // u: caught, you circle the eye this far out (no stroke or swim gets you out)
	whirl_depth_cue:   f32, // on the back of the swing Squishy looks this much smaller (and darker)
}

// Getting hurt (health.odin).
Health_Tuning :: struct {
	hits:        int, // hits you can take: the last one sends you back to the checkpoint
	mercy:       f32, // s after a hit when nothing hurts you (you pass through enemies)
	wound_scale: f32, // wounded, the goo is drawn this big (the hitbox stays the same)
	checkpoint_reach: f32, // u from a checkpoint post's foot that touches it
	splat_time:  f32, // s the goo bursts, sticks and runs before it flies back...
	splat_scale: f32, // ...the world's clock times this at first (slow motion)...
	splat_slow:  f32, // ...for this many s, then it eases back to full speed
	drip_speed:  f32, // u/s goo on a wall runs down it
	fly_speed:   f32, // u/s the drops fly back to the checkpoint at (on average)...
	fly_min:     f32, // ...taking at least this many s...
	fly_max:     f32, // ...and at most this many
	fly_stagger: f32, // how much of the flight the drops' starts are spread over (a swarm, not a block)
	fly_far:     f32, // u: a checkpoint farther than this: the screen fades instead of flying
	fade_time:   f32, // s the screen fades out, then in again (a far checkpoint)
	respawn_mercy: f32, // s of mercy after reforming
	spike_knock: f32, // u/s you're thrown off spikes
	checkpoint_heals_once: bool, // each checkpoint heals once (no backtracking to heal); false = every touch heals
	spikes_kill: bool, // spikes kill in one hit (Mega Man X); false = an ordinary hit (Sonic)
}

// Platformer forgiveness: small helps you don't notice, only miss when gone.
Assist_Tuning :: struct {
	jump_buffer:      f32, // s a swipe S/SE/SW with no floor waits for one (swipe just before landing)
	kick_buffer:      f32, // s any other swipe with no target waits for a wall/enemy/ceiling
	apex_band:        f32, // u/s: near the top of a jump (|vertical speed| below this)...
	apex_gravity:     f32, // ...gravity times this (a little hang time; 1 = off)
	corner_nudge:     f32, // u: rising into a ledge's corner by at most this, slip round it (0 = off)
	corner_absorb:    bool, // corners squish and keep only the speed along them, never bounce or fling
	step_up:          f32,  // u: a step this low (a plate's edge) isn't a corner to squish on: you roll up over it
	ledge_pop:        f32, // u: hitting a platform's side with your center at most this below its top
	                       // (moving toward it) rolls you up onto it (0 = off)
	ledge_pop_knock:  f32, // a plain enemy at the top gets shoved back this fast...
	ledge_pop_damage: bool, // ...and, if true, also hurt (a full implicit kick). Spiked ones block the pop.
	ledge_hold:   f32, // u: resting on a ledge's corner with the center this far past it at most, sit still...
	ledge_roll:   f32, // ...further out, roll off at least this fast (u/s), never creep
}

// Moves that will be unlocks (Mega Man X style); on here to try them together.
Abilities :: struct {
	double_jump: bool, // swipe N/NE/NW in the air
	air_dash:    bool, // swipe E/W in the air
	ground_dash: bool, // hold a finger on Squishy's column, then flick E/W
	hang:        bool, // touch Squishy's column in the air: hang, then N / NE / NW / E / W / S
	super_jump:  bool, // hold a finger on Squishy's column (on the ground), then swipe N/NE/NW
}

Ball_Tuning :: struct {
	radius:          f32,
	gravity:         f32,
	max_fall:        f32,
	roll_accel:      f32, // holding left/right on the ground
	roll_max:        f32, // top speed from rolling at first...
	run_accel:       f32, // ...then keep holding and it builds slowly...
	run_max:         f32, // ...up to this
	critical_speed:  f32, // rolling this fast, jumps are higher (and you glow); 0 = off
	critical_jump:   f32, // jump speed times this at critical speed
	fall_gravity:    f32, // gravity times this while falling (SMW: heavier down than up)
	wall_slide:      f32, // in the air, holding into a wall: slide down it no faster than this
	thumb_fence:     bool, // the thumb pushing you is a wall Squishy's column can't grow past: its distance caps your speed
	fence_margin_pt: f32, // ...the column stops this short of the thumb
	fence_min_speed: f32, // ...but you always roll at least this fast
	fence_ease:      f32, // ...slowing to the cap this hard when the thumb comes in (u/s^2)
	brake:           f32, // decel when holding against your motion, finger far from Squishy...
	brake_near:      f32, // ...times this with the finger just outside Squishy's column
	brake_reach_pt:  f32, // pt beyond the column at which braking is full
	skid:            f32, // turning round faster than skid_speed: braking times this (a skid that kills momentum)
	skid_speed:      f32,
	ground_friction: f32, // decel with nothing held
	air_accel:       f32,
	air_brake:       f32, // in the air, holding against your sideways motion: decel this hard (a turnaround)
	air_max:         f32, // air control won't push past this (kicks can)
	air_drag:        f32, // fraction of speed lost per second in the air
	bounce:          f32, // restitution on hard impacts (0 = none, 1 = perfect)
	bounce_min:      f32, // impacts slower than this don't bounce
	speed_hit:       f32, // ramming an enemy at least this fast hurts it (0 = off)
	wall_splat:      f32, // s Squishy sticks to a wall he flies into (no bounce; 0 = off)...
	wall_splat_speed: f32, // ...hitting it at least this fast
	bump:            f32, // knock-back from touching an enemy without hurting it
	updraft_push:    f32, // fraction of the updraft the round ball feels (the disc feels all of it)
}

Kick_Tuning :: struct {
	reach:          f32, // u from the ball's surface to a kickable surface
	enemy_reach:    f32, // u from the ball's surface to an enemy's surface
	dash_aim:       f32, // deg: a Hang Tap dash with a boss piece or a Flit this close to its line bends onto it...
	dash_aim_reach: f32, // ...within this many u (0 = off)
	stomp_aim:      f32, // u: in the smoothie ladder, a near-miss fall onto a Smoothie (this far past its edge) is drawn onto it (0 = off)
	cone:           f32, // deg: an enemy must lie within this of the (8-way) swipe
	cooldown:       f32, // s between kicks
	swipe_up_jumps: bool, // a swipe up with nothing above, while grounded, jumps anyway
	swipe_down_jumps: bool, // a swipe down (S/SE/SW) on the ground jumps too (kicks the ground)
	drag_duck:       bool, // a held move thumb pulled down ducks (semisolid: drops), eased back up stands (gestures.drag_*); a swipe S/SE/SW on solid ground ducks too
	semi_drop:       f32, // s a swipe S on a semisolid platform ignores semisolids (drop through; 0 = off)...
	semi_drop_speed: f32, // ...starting down at least this fast (u/s)...
	semi_drop_side:  f32, // ...and for SE/SW, sideways at least this fast that way (u/s)

	ground_speed:   f32, // kick the ground: upward speed (the jump)
	ground_lateral: f32, // ...plus sideways push away from a diagonal swipe

	full_jump_speed: f32, // launch speed when the swipe is full length (ground_speed is a short flick's)
	full_jump_in:   f32, // inches of swipe for a full jump (physical, on the glass)
	pt_per_inch:    f32, // screen points per inch the jump lengths were tuned with...
	pt_per_inch_ref: f32, // ...on a device with this many real ones (scaled to each device's real value; device.odin)
	jump_grow_time: f32, // s after launch the jump keeps growing while the swipe goes on
	coyote:         f32, // s after rolling off an edge that a ground jump still works
	coast:          f32, // s after letting go of a direction before friction starts (keeps speed for a swipe)
	super_jump:     f32, // u/s: charged, then N/NE/NW on the ground (higher than a full jump)
	dash_charge:    f32, // s to hold a finger on Squishy's column (on the ground) before a flick E/W dashes

	hang_time:      f32, // s (real time) the hang tap lasts
	hang_scale:     f32, // how fast time runs for Squishy meanwhile (heavy slow motion)
	hang_arm:       f32, // s the finger that began the hang must rest before its swipe is a hang move
	hang_wait:      f32, // s a column touch in the air must rest (or tap) before it's a hang; a swipe sooner
	                     // is a plain swipe (Mark, 2026-12-11). 0 = the hang starts on touch-down
	hang_quick_up:  bool, // with hang_arm > 0: N/NE/NW in one motion still count (the hang's big jump)
	hang_dash_arm:  f32, // s the same for dashes (E/W/SE/SW) only: a quicker sideways swipe that began on the
	                     // column is a plain swipe (no dash, hang given back); jumps and thump stay one-motion
	hang_burst_time: f32, // s every hang move flies at its full (burst) speed, no gravity, then eases to its carry
	hang_high:      f32, // after a hang: N = straight-up high jump, burst speed...
	hang_high_carry: f32, // ...then this
	hang_oblique:   f32, // ...NE/NW = an oblique jump this fast along the diagonal...
	hang_oblique_carry: f32,
	hang_dash:      f32, // ...E/W (and SE/SW) = a dash...
	hang_dash_carry: f32,
	thump_speed:    f32, // ...S = ground thump: straight down this fast, sideways speed killed
	thump_radius:   f32, // u: landing a thump hurts enemies this near (0 = only the one you land on)
	attack_pop:     f32, // thumping or down-dashing onto an enemy pops you up this fast (about a full jump)
	stomp_pop:      f32, // landing on a plain enemy from a jump or a fall: it's hurt and you pop up this fast (a hop)
	dash_pop_side:  f32, // ...a down-dash's pop also goes this fast sideways
	plow_refreshes_hang: bool, // a sideways air dash through an enemy gives back the hang
	double_jump_attacks: bool, // a double jump rising into an enemy hurts it (and gives back hang + double jump)
	double_jump_attacks_need_hang: bool, // ...only the hang's jumps (N/NE/NW after a hang tap), not a plain double jump
	air_dash_needs_hang: bool, // air dashes (E/W/SE/SW) only during a hang tap; a plain sideways swipe in the air does nothing
	thump_hits_spiked: bool, // spiked enemies are hurt by a thump too (else you bounce off them unhurt)

	samewall_up:    f32, // S on a wall: up the same wall...
	samewall_in:    f32, // ...pressed into it this fast
	oppo_up:        f32, // SE/SW into a wall: leap up...
	oppo_out:       f32, // ...and away, to the wall across
	wall_bounce:    f32, // E/W into a wall: speed away, vertical speed kept
	wall_coyote:    f32, // s after leaving a wall (not by jumping) that a wall jump still works
	wall_stick:     f32, // s a wall holds you while you hold away from it (in the air)
	wall_snap:      bool, // a same-wall jump puts you right against the wall first
	up_climbs:      bool, // on a wall in the air, N climbs it too (a same-wall jump, like S), instead of the double jump
	wall_flicks:    bool, // on a wall, a held thumb can flick S/SE/SW (wall jumps without lifting)
	wall_hints:     bool, // on a wall, faint arrows show the wall-jump swipes (rooms that allow it)
	wall_aid_height: f32, // u: the glow and arrows only beside walls at least this tall (not platform edges)
	ground_band_waits: bool, // on the ground, a swipe from Squishy's column fires on lift (room for the slide wiggle)
	hang_on_wall:   bool, // touching Squishy's column on a wall starts a hang (else it's just a swipe start)

	double_jump_speed: f32,
	double_jump_side: f32, // NE/NW double jump: sideways speed (at least)
	dash_hits:      bool, // an air dash hurts plain enemies it hits (any speed)
	enemy_refresh:  bool, // kicking an enemy in the air gives back double jump, air dash and hang
	dash_speed:     f32,
	dash_time:      f32, // s with no gravity

	ceiling_speed:  f32, // kick the ceiling: downward speed

	enemy_knock:    f32, // speed the enemy flies along the swipe
	enemy_recoil:   f32, // speed back toward you
	enemy_pop:      f32, // in the air, at least this much upward speed after a hit
	ram_recoil:     f32, // ramming an enemy at speed bounces you back this fast...
	ram_pop:        f32, // ...and up at least this fast
	slide_pop_speed: f32, // a duck slide at least this fast under a plain enemy pops it up...
	slide_pop:      f32, // ...at this speed (u/s up); a hit on it before it lands does 1 extra HP (a head-butt from below counts)
}

Disc_Tuning :: struct {
	gravity_scale:   f32, // gravity in disc form, times the ball's
	normal_drag:     f32, // 1/s: how hard the disc resists moving across its face
	plane_drag:      f32, // 1/s: ...and along its edge
	lift:            f32, // fraction of the across-face speed it loses that becomes along-edge speed
	max_speed:       f32,
	air_control:     f32, // accel from holding left/right in disc form
	wall_slide:      f32, // flying into a wall: back to a ball, wall sliding this many s without holding (0 = off)
	hang_any_wiggle: bool, // during a hang tap a wiggle anywhere makes the disc (else only from Squishy's column)
	wind_refreshes_hang: bool, // going disc (or re-tilting) in an updraft or sidewind gives the hang tap back
	hits_enemies:    bool, // flying into an enemy: back to a ball; plain ones take a hit, spiked ones hurt you
	ride_gravity:    f32, // in a sidewind, tilted downwind side down (riding): gravity times this...
	ride_speed:      f32, // ...carried along at this times the wind's speed...
	ride_grip:       f32, // ...1/s, how fast it takes that speed...
	ride_damp:       f32, // ...1/s, and bobbing up and down there dies away this fast
	exit_push:       f32, // in a sidewind, tilted upwind side down: pushed down out of it this hard (u/s^2)
	enter_keep:      f32, // fraction of velocity kept on turning into a disc
	duck_on_ground:  bool, // spin on the ground: duck into a flat slide
	duck_radius:     f32, // collider radius while ducked, times the ball's
	duck_friction:   f32, // decel while sliding ducked
}

Enemy_Tuning :: struct {
	radius:     f32,
	hp_plain:   int, // kicks to defeat the plain (ground) enemy
	hp_spiked:  int,
	speed:      f32,
	stun:       f32, // s after a hit
	respawn:    f32, // s after defeat
	contact_cd: f32, // s between bumps
	fish_speed: f32, // u/s Nibbly (the Lake fish) swims after Squishy (in its water)...
	fish_turn:  f32, // ...1/s, how quickly it turns toward him (low: it overshoots)...
	fish_home:  f32, // ...and u/s it drifts home when he's out of its water
	fish_stun:  f32, // s the Shock freezes one (it can't be defeated: escape)
	flit_radius: f32, // u: a Flit's body (a bit smaller than Squishy)
	flit_bob:    f32, // u it bobs up and down as it hovers
	flit_home:   f32, // 1/s: how quickly a knocked Flit eases back to its spot
	red_speed:   f32, // u/s a red Flit chases at (Squishy rolls faster: outrun it, or turn and kick)
	red_turn:    f32, // 1/s: how quickly it turns after you (low: a quick dodge makes it overshoot)
	red_wake:    f32, // u: it wakes and gives chase once you're this close...
	red_leash:   f32, // u: ...and gives up and flies home past this
	red_space:   f32, // u: a swarm keeps its members at least this far apart (middle to middle)
	red_respawn: f32, // s till a popped red Flit is back (asleep in its spot): longer than the others'
}

Look_Tuning :: struct {
	color_rim:       [4]f32, // goo at its edge (denser, like a meniscus)
	color_core:      [4]f32, // goo deep inside
	wall_glow:       f32, // on a wall, the goo glows this much (0 = off)
	hang_ring_far:   f32, // hang tap: the white ring starts this many radii out...
	hang_ring_near:  f32, // ...and closes to this as the hang runs out
	hang_glow_size:  f32, // the core glow grows by this many radii as it closes
	hang_star_len:   f32, // the starburst's long rays reach this many radii past the goo at full charge
	launch_fx_time:  f32, // s the launch's shockwave lasts (its flash half that)
	streak_len:      f32, // the launch streak trails this many radii behind
	kick_stretch:    f32, // a kick snaps the goo this far out toward it (squash spring, so it rebounds)
	kick_foot_reach: f32, // ...and a foot of goo shoots this many radii out toward it...
	kick_foot_size:  f32, // ...this fat (times a satellite blob)...
	kick_foot_time:  f32, // ...out and back in this many s
	kick_hang:       f32, // hang moves kick this much harder (stretch and foot)
	detail:          int, // texels across the blob's texture (sharper edge, more CPU)
	blobs:           int, // satellite blobs around the core (more = rounder, wobblier)
	wobble_stiff:    f32, // satellites' spring back to shape
	wobble_damp:     f32,
	wobble_inertia:  f32, // how much the body's acceleration shoves the satellites
	squash_stiff:    f32, // squash spring
	squash_damp:     f32,
	squash_impact:   f32, // squash per u/s of impact
	squash_max:      f32,
	stretch:         f32, // stretch per u/s of speed in the air
	stretch_max:     f32,
	disc_long:       f32, // disc length, times the ball's diameter
	disc_thin:       f32, // disc thickness, times the ball's diameter
	morph:           f32, // 1/s: ball <-> disc morph speed
	snap_time:       f32, // s: a snap (ledge pop, corner nudge) is drawn easing over: up with this time constant, sideways twice it
	pixel:           f32, // the pixelated look: block size in points (pixel.odin; 0 = smooth)
	zone_tint:       f32, // 1: wind and fountain zones get a tinted backdrop; 0: only their particles show them (the BG debug button)
	lights:          bool, // the light map (color.odin): the dark Storm works and the deep lit by what glows (the LIT debug button)
}

DEFAULT_TUNING :: Tuning {
	sim_hz           = 120,
	view_short       = 12,
	camera_follow    = 6,
	camera_lookahead = 0.3,
	camera_lead_max  = 3,
	camera_lead_rate = 4,
	camera_dead_zone = 0.4,
	camera_recenter  = 2,
	camera_catchup   = 1.5,
	camera_follow_y  = 5,
	camera_accel_y   = 200,
	camera_ground_y  = 0.6,
	camera_window_top = 0.3,
	camera_window_bottom = 0.65,
	camera_fall_speed = 9,
	camera_fall_full = 18,
	camera_fall_y    = 0.4,
	camera_ball_max_y = 0.7,
	camera_edge_margin = 0.25,
	camera_land = {lookahead = 0.45, lead_max = 5, ground_y = 0.65, window_top = 0.25, window_bottom = 0.72, ball_max_y = 0.8},
	neutral_pt       = 30,
	neutral_speed_pt = 3,
	neutral_lead     = 0.15,
	debug_overlay    = false,
	haptics          = true,
	sounds           = true,
	sound            = {volume = 0.8, roll = 0.5, air = 1, drone = 0.09, rain = 1, rain_drops = 30, rain_near = 10, slow_muffle = 1400, slow_pitch = 0.85, water_muffle = 900, crush = 0.5, music = 0.5},
	haptic           = {strength = 1, roll = 0.18, roll_speed = 4, roll_tick = 1.4, heartbeat = 0.4, heartbeat_every = 0.45, tick = 0.3},
	gestures         = gestures.DEFAULT_CONFIG,
	ball = {
		radius = 0.45, gravity = 38, max_fall = 18,
		roll_accel = 37, roll_max = 9, run_accel = 3.25, run_max = 14,
		critical_speed = 12.5, critical_jump = 1.29,
		fall_gravity = 2.07, wall_slide = 2,
		thumb_fence = true, fence_margin_pt = 4, fence_min_speed = 3, fence_ease = 40, brake = 80, brake_near = 0.6, brake_reach_pt = 120, skid = 1.5, skid_speed = 4, ground_friction = 32,
		air_accel = 42, air_brake = 1, air_max = 9, air_drag = 0.15,
		bounce = 0.35, bounce_min = 9,
		speed_hit = 12.5, wall_splat = 0.15, wall_splat_speed = 9, bump = 7, updraft_push = 0.25,
	},
	kick = {
		reach = 0.6, enemy_reach = 1.3, cone = 50, dash_aim = 30, dash_aim_reach = 6, stomp_aim = 0.8,
		cooldown = 0.12, swipe_up_jumps = true, swipe_down_jumps = false, drag_duck = true, semi_drop = 0.25, semi_drop_speed = 3, semi_drop_side = 3,
		ground_speed = 8.6, ground_lateral = 5,
		full_jump_speed = 22.1, full_jump_in = 0.75, pt_per_inch = 160, pt_per_inch_ref = 153.33, jump_grow_time = 0.25,
		coyote = 0.1, coast = 0.3, dash_charge = 0.2, super_jump = 29.5,
		hang_time = 1.0, hang_scale = 0.12, hang_arm = 0, hang_wait = 0.08, hang_quick_up = true, hang_dash_arm = 0.15, hang_burst_time = 0.12, hang_high = 32, hang_high_carry = 20.75, hang_oblique = 32, hang_oblique_carry = 11, hang_dash = 32, hang_dash_carry = 12,
		thump_speed = 32, thump_radius = 1.5, thump_hits_spiked = false,
		attack_pop = 20, stomp_pop = 14, dash_pop_side = 7, plow_refreshes_hang = true, double_jump_attacks = true, double_jump_attacks_need_hang = true, air_dash_needs_hang = true,
		samewall_up = 10.6, samewall_in = 2, oppo_up = 14, oppo_out = 10, wall_bounce = 12,
		wall_coyote = 0.1, wall_stick = 0.15, wall_snap = true, up_climbs = true, wall_flicks = true, wall_hints = true, wall_aid_height = 3, hang_on_wall = false, ground_band_waits = true,
		double_jump_speed = 18.8, double_jump_side = 8, dash_hits = true, enemy_refresh = true, dash_speed = 15, dash_time = 0.2,
		ceiling_speed = 18,
		enemy_knock = 14, enemy_recoil = 0, enemy_pop = 0, ram_recoil = 5, ram_pop = 9, slide_pop_speed = 3, slide_pop = 14,
	},
	disc = {
		gravity_scale = 1, normal_drag = 7, plane_drag = 0.25, lift = 0.55, wall_slide = 1, hits_enemies = true, wind_refreshes_hang = true, hang_any_wiggle = true, ride_gravity = 0.1, ride_speed = 1.1, ride_grip = 2.5, ride_damp = 6, exit_push = 40,
		max_speed = 22, air_control = 6, enter_keep = 1,
		duck_on_ground = true, duck_radius = 0.6, duck_friction = 4,
	},
	enemy = {radius = 0.55, hp_plain = 1, hp_spiked = 2, speed = 2.5, stun = 0.5, respawn = 2.0, contact_cd = 0.4, fish_speed = 3.5, fish_turn = 2.5, fish_home = 1.5, fish_stun = 7, flit_radius = 0.4, flit_bob = 0.12, flit_home = 6, red_speed = 4, red_turn = 2.5, red_wake = 15, red_leash = 22, red_space = 1.5, red_respawn = 12},
	look = {
		color_rim = {0.55, 0.85, 1.0, 0.9}, color_core = {0.1, 0.35, 0.95, 0.62}, wall_glow = 0.5, hang_ring_far = 3.2, hang_ring_near = 1.25, hang_glow_size = 1.6, hang_star_len = 3, launch_fx_time = 0.3, streak_len = 6, kick_stretch = 0.3, kick_foot_reach = 1.25, kick_foot_size = 2.5, kick_foot_time = 0.2, kick_hang = 1.4,
		detail = 96, blobs = 8,
		wobble_stiff = 260, wobble_damp = 14, wobble_inertia = 0.012,
		squash_stiff = 220, squash_damp = 13, squash_impact = 0.022, squash_max = 0.45,
		stretch = 0.012, stretch_max = 0.25,
		disc_long = 1.6, disc_thin = 0.38, morph = 14, snap_time = 0.035, pixel = 3, zone_tint = 0, lights = true,
	},
	abilities = {double_jump = true, air_dash = true, ground_dash = true, hang = true, super_jump = true},
	assist = {
		jump_buffer = 0.15, kick_buffer = 0.12,
		apex_band = 3, apex_gravity = 0.5,
		corner_nudge = 0.3, corner_absorb = true, step_up = 0.3,
		ledge_pop = 0.5, ledge_pop_knock = 8, ledge_pop_damage = false, ledge_hold = 0.2, ledge_roll = 3,
	},
	water = {
		gravity = 0.22, sink_max = 3, drag = 2.2, swim_speed = 5, swim_accel = 18,
		stroke_speed = 7, stroke_dart = 8, stroke_dive = 11, dive_time = 0.35, stroke_keep = 0.3, stroke_cd = 0.15, stroke_queue_max = 8,
		shock_radius = 2.5, shock_cd = 0.8, shock_show = 0.1, shock_ramp = 0.15, shock_stun = 1.5, shock_push = 6, shock_ring = 1, shock_ring_time = 0.1,
		hop_depth = 1, hop_speed = 13, entry_keep_x = 0.6, entry_keep_y = 0.35,
		disc_drag = 0.29, disc_gravity = 0.3, bell = 0.12, pulse = 0.8,
		fountain_grip = 8, fountain_center = 6,
		whirl_grip_top = 1.5, whirl_grip_bottom = 12, whirl_track = 3, whirl_margin = 0.6, vortex_blow = 1.2, vortex_flush = 2.5, vortex_hold = 8, vortex_shot = 16, vortex_orbit = 0.35, whirl_depth_cue = 0.15,
	},
	blocks = {crumble_shake = 0.5, cloud_wait = 0.8, cloud_regrow = 3, spring_burst = 40, spring_burst_time = 0.12, spring_speed = 18, spring_boost = 25, spring_thump = 34, spring_window = 0.15, ice_grip = 0.06, ice_accel = 0.4, bumper_burst = 35, bumper_burst_time = 0.07, bumper_speed = 15, rain_time = 4, rain_speed = 8, strong_pop = 9, kicker_up = 32},
	movers = {
		carry_x = 1, carry_up = 1, ride_delay = 0.25, ride_speed = 4, ride_return = 1,
		raft_float = 0.4, raft_sink = 0.35, raft_sink_rate = 1.2, raft_bob = 0.08, raft_bob_period = 2.2, raft_drift = 0.8,
		seesaw_weight = 6, seesaw_spring = 3, seesaw_damp = 3, seesaw_max = 22, seesaw_thump = 4,
		seesaw_slide = 0.5, seesaw_grip = 0.25, seesaw_thump_stick = 1.2, seesaw_enemy = 0.4, seesaw_slip = 18, seesaw_fling_omega = 2.5, seesaw_fling = 20, seesaw_fling_max = 30, seesaw_mass_power = 0.15, seesaw_slam = 0.16, weight_home_time = 3, seesaw_fling_out = 1.15,
		raft_thump = 6, raft_land = 0.05, raft_spring = 80, raft_damp = 5, raft_dip_max = 0.6,
	},
	boss = DEFAULT_BOSS,
	logic = {switch_cd = 0.3, button_time = 12, button_warn = 1.5, ghost_warn = 0.4, hatch_lock = 0.45, hatch_hold = true, gate_open = 0.5, time_limit = 900, hurry_at = 60, hurry_tempo = 1.25, disc_show = true, murals = true, ghost = true, ghost_fails = 3, ghost_idle = 10},
	juice = {
		on = true, stop = 0.05, stop_kill = 0.08, stop_hurt = 0.1, slow = 0.12, slow_scale = 0.35,
		shake_hit = 0.12, shake_kill = 0.2, shake_hurt = 0.3, shake_thump = 0.25, shake_hazard = 0.1, shake_time = 0.25, shake_hz = 18,
		flash = 0.3, flash_time = 0.06, squash = 0.05, squash_time = 0.2, ring = 1.6, ring_time = 0.15,
		bits = 6, pop_bits = 14, corpses = true, corpse_flat = 0.12, fish_float = 0.8, bubbles = 2.5, zap = 0.7,
		kick_into = 0.5, kick_star = 0.22, kick_star_time = 0.14, trail_speed = 13, trail = 5, trail_gap = 0.03, chain = true,
		goal_slow = 0.6, goal_slow_scale = 0.3, glint = 1, flag = true, splash = 10, water_wave = 1.5,
		skid_dust = 7, skid_dust_time = 0.3, skid_slow = 0.08, skid_slow_scale = 0.4, skid_slow_speed = 7,
	},
	health = {
		hits = 2, mercy = 1.2, wound_scale = 0.75, checkpoint_reach = 0.9,
		splat_time = 1.2, splat_scale = 0.3, splat_slow = 0.35, drip_speed = 0.6,
		fly_speed = 30, fly_min = 0.5, fly_max = 1.1, fly_stagger = 0.35, fly_far = 30, fade_time = 0.4, respawn_mercy = 0.6, spike_knock = 12, checkpoint_heals_once = true, spikes_kill = true,
	},
}

load_tuning :: proc() -> Tuning {
	t := DEFAULT_TUNING
	from_file := t
	if err := json.unmarshal(TUNING_FILE, &from_file, .JSON5); err != nil {
		log.errorf("tuning.json5: %v; using defaults", err)
	} else {
		t = from_file
	}
	t.sim_hz = clamp(t.sim_hz, 30, 480)
	t.view_short = max(t.view_short, 4)
	t.look.detail = clamp(t.look.detail, 16, 256)
	t.look.blobs = clamp(t.look.blobs, 3, MAX_BLOBS)
	return t
}
