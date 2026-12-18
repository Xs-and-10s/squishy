/*
Teach aids (the playtest plan's last PR), built as fallbacks for Mark to try
and keep some, all or none of:

- Move murals: a stone tablet of pictograms just before a teach spot, no
  words. A circle is Squishy, a dot is a touch (a dot in a ring: hold it),
  an arrow is a swipe (a double chevron: again, or fast), a zigzag is the
  spread (two arrows pushed apart), rings are the slow motion, a bolt is the Shock, a bar is a wall,
  a dashed line a plank. Panels read left to right, a dot between them for
  "then". (logic.murals)
- The ghost demo: after logic.ghost_fails splats at a teach spot, or
  logic.ghost_idle s there without getting past it, a see-through Squishy
  acts the move out from the spot's start, over and over while you're
  there, with a touch ripple where the finger goes. It's recorded by
  playing the move's script on a copy of the world (the same calls a
  player's gestures make), then played back. (logic.ghost)

The TCH debug button cycles both on, murals only, ghost only, neither.
*/
package game

import "core:time"
import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

import "../gestures"

Glyph :: enum u8 {
	Ball,   // Squishy
	Touch,  // a tap on him
	Hold,   // a finger held on him (a charge, or a Shock in water)
	Rings,  // slow motion
	Arrow,  // a swipe toward deg
	Arrow2, // a double chevron toward deg: again (a double jump), or fast
	Spread, // the two-finger spread (the disc in the air, a duck on the ground), along deg
	Bolt,   // the Shock
	Wall,   // a wall on the panel's east side
	Plank,  // a plank under him
}

Panel :: struct {
	g:   bit_set[Glyph],
	deg: f32, // y down: 0 E, 90 S, 270 N, 315 NE
}

// A ghost script step: an act, or a wait. Waits hold the script till they
// pass; Hold, Cap and Hover set how the ghost's roll is held from then on.
Ghost_Op :: enum u8 {
	Stop_At, // roll gently to local x v and stop
	Hold,    // hold the roll at v (-1, 0, 1)
	Cap,     // hold right while slower than v u/s
	Hover,   // steer to stay over local x v
	Swipe,   // toward deg, len v (1000 a full one; 0 a hop)
	Charge,  // a charged swipe toward deg (the ground dash, the super jump)
	Hang,    // a Hang Tap
	Spin,    // the spread at deg (the disc's tilt)
	Tap,     // back to a ball
	Wait,    // v s
	Apex,    // till rising slower than 1 u/s (the top of a jump)
	Falling, // till falling
	Slowing, // till rising slower than 8 u/s
	Ground,  // till on the ground
	Past,    // till past local x v
	Past_Ground, // till past local x v, on the ground
	Above,   // till above local y v
	Open,    // till the spot's ghost block (the hatch) is open
	Climb,   // up a wall: swipe N on the ground or a wall, holding right, till above local y v
}

Ghost_Step :: struct {
	op:  Ghost_Op,
	v:   f32,
	deg: f32,
}

Teach_Spot :: struct {
	chunk:  string,
	mural:  []Panel,
	at:     Vec2, // the mural's foot (its middle), chunk-local
	script: []Ghost_Step, // none: a mural only
}

D_N :: f32(270) // (swipe directions, y down)
D_S :: f32(90)
D_E :: f32(0)
D_NE :: f32(315)
D_SE :: f32(45)

TEACH_SPOTS := [?]Teach_Spot{
	// Zone 1.
	{chunk = "plank room", at = {-5, -1}, mural = {{g = {.Ball, .Plank, .Arrow}, deg = D_S}},
	 script = {{.Stop_At, 9, 0}, {.Swipe, 1000, D_S}, {.Hold, 1, 0}}},
	{chunk = "well", at = {3, -1}, mural = {{g = {.Ball, .Wall, .Arrow}, deg = D_N}},
	 script = {{.Hold, 1, 0}, {.Past, 7, 0}, {.Climb, -14.5, 0}, {.Hold, 1, 0}}},
	{chunk = "swing ledge", at = {4, -1}, mural = {{g = {.Ball, .Wall, .Arrow}, deg = D_E}, {g = {.Wall, .Arrow}, deg = D_SE}},
	 script = {{.Hold, 1, 0}}},
	{chunk = "island", at = {3.5, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Ball, .Arrow2}, deg = D_N}},
	 script = {{.Stop_At, 9.5, 0}, {.Swipe, 1000, D_N}, {.Apex, 0, 0}, {.Swipe, 1000, D_N}, {.Ground, 0, 0}, {.Wait, 0.2, 0}, {.Swipe, 1000, D_NE}, {.Apex, 0, 0}, {.Swipe, 1000, D_NE}, {.Hold, 1, 0}}},
	{chunk = "runway shelf", at = {4, -1}, mural = {{g = {.Ball, .Arrow2}, deg = D_E}},
	 script = {{.Hold, 1, 0}}},
	{chunk = "dash pit", at = {3, -1}, mural = {{g = {.Ball, .Hold}}, {g = {.Arrow}, deg = D_E}},
	 script = {{.Stop_At, 11.5, 0}, {.Charge, 0, D_E}, {.Hold, 1, 0}}},
	{chunk = "charge shaft", at = {8, 3}, mural = {{g = {.Ball, .Hold}}, {g = {.Arrow}, deg = D_N}, {g = {.Arrow2}, deg = D_N}},
	 script = {{.Stop_At, 5.5, 0}, {.Swipe, 1000, D_S}, {.Wait, 0.6, 0}, {.Stop_At, 10, 0}, {.Charge, 0, D_N}, {.Apex, 0, 0}, {.Swipe, 1000, D_N}, {.Hold, 1, 0}}},
	{chunk = "hatch", at = {-1.8, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Ball, .Touch, .Rings}}, {g = {.Arrow}, deg = D_N}},
	 script = {{.Stop_At, 6.5, 0}, {.Swipe, 1000, D_N}, {.Apex, 0, 0}, {.Hang, 0, 0}, {.Open, 0, 0}, {.Swipe, 1000, D_N}, {.Hold, 1, 0}}},
	{chunk = "thump pit", at = {12.3, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Ball, .Touch, .Rings}}, {g = {.Arrow}, deg = D_S}},
	 script = {{.Stop_At, 18, 0}, {.Swipe, 0, D_N}, {.Apex, 0, 0}, {.Hang, 0, 0}, {.Swipe, 1000, D_S}, {.Hold, 1, 0}}},
	// Zone 2 (the disc's own lesson is its show, show.odin).
	// (Pull the thumb down while running: a duck, no stop. Mark, 2026-12-18.)
	{chunk = "crawl wall", at = {3, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_S}},
	 script = {{.Hold, 1, 0}, {.Past_Ground, 7, 0}, {.Swipe, 200, D_S}, {.Hold, 1, 0}}},
	{chunk = "low roof canyon", at = {4, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Ball, .Touch, .Rings}}, {g = {.Arrow}, deg = D_E}},
	 script = {{.Cap, 9, 0}, {.Past_Ground, 12, 0}, {.Swipe, 0, D_N}, {.Apex, 0, 0}, {.Hang, 0, 0}, {.Wait, 0.05, 0}, {.Swipe, 200, D_E}, {.Hold, 1, 0}}},
	{chunk = "canyon glide", at = {3, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Spread}, deg = 0}},
	 script = {{.Hold, 1, 0}, {.Past_Ground, 8, 0}, {.Swipe, 1000, D_N}, {.Falling, 0, 0}, {.Spin, 0, 0}, {.Hold, 1, 0}}},
	// (Hang Tap N at the pop's top: a Hang Tap move starts from your speed's
	// top, so one too soon throws the rest of the pop's rise away.)
	{chunk = "smoothie drop", at = {13, 2}, mural = {{g = {.Ball, .Touch, .Rings}}, {g = {.Arrow}, deg = D_SE}, {g = {.Ball, .Touch, .Rings}}, {g = {.Arrow}, deg = D_N}},
	 script = {{.Cap, 9, 0}, {.Past, 8.6, 0}, {.Hang, 0, 0}, {.Wait, 0.05, 0}, {.Swipe, 200, D_SE}, {.Wait, 0.4, 0}, {.Apex, 0, 0}, {.Hang, 0, 0}, {.Swipe, 1000, D_N}, {.Hold, 1, 0}}},
	{chunk = "wind bridge", at = {3.5, -1}, mural = {{g = {.Ball, .Arrow}, deg = D_N}, {g = {.Spread}, deg = 45}},
	 script = {{.Cap, 9, 0}, {.Past_Ground, 6, 0}, {.Swipe, 0, D_N}, {.Apex, 0, 0}, {.Spin, 0, 45}, {.Hold, 0, 0}, {.Past, 41, 0}, {.Spin, 0, 0}, {.Hover, 43, 0}, {.Above, -19.5, 0}, {.Hold, 1, 0}, {.Past, 45, 0}, {.Tap, 0, 0}}},
	// Zone 3.
	{chunk = "sealed grotto", at = {2, -1}, mural = {{g = {.Ball, .Hold, .Bolt}}}},
}

MURAL_PANEL :: 2.0 // u: a mural panel's side
MAX_MURALS :: 24
GHOST_FRAMES :: 1800 // 15 s at 120 Hz
GHOST_RIPPLES :: 24
GHOST_REST :: 1.0 // s between plays

Mural :: struct {
	foot: Vec2, // world: its middle, at its bottom
	spot: int,  // into TEACH_SPOTS
}

Ghost_Frame :: struct {
	pos:  Vec2,
	form: Form,
	tilt: f32,
	hang: bool,
}

Ghost_Ripple :: struct {
	frame: int,
	op:    Ghost_Op,
	deg:   f32,
}

Teach_State :: struct {
	murals:   [MAX_MURALS]Mural,
	mural_n:  int,
	fails:    [len(TEACH_SPOTS)]int, // splats at each spot, this run
	here:     int, // the spot the ball's in (+1; 0 none)...
	idle:     f32, // ...and s in it
	was_dying: bool,
	unlocked: bit_set[0 ..< len(TEACH_SPOTS)], // ghosts shown (they play whenever you're there)
	// The ghost: recorded for one spot, played back in a loop.
	sim:      bool, // (this state is the copy the ghost is recorded in)
	ghost:    int,  // the spot recorded (+1; 0 none)
	frames:   [GHOST_FRAMES]Ghost_Frame,
	frame_n:  int,
	ripples:  [GHOST_RIPPLES]Ghost_Ripple,
	ripple_n: int,
	play_t:   f32, // s into the playback
	made_it:  bool, // the recording got past the spot (tests)
	// A recording under way, a little each tick (so it never stalls a frame,
	// Mark's stutter hunt, 2026-12-13): the world's copy it plays in, owned
	// by the State whose address is rec_owner (a copied State leaves it be).
	rec:       ^State,
	rec_owner: ^State,
	rec_spot:  int, // (+1)
	rec_frame: f64, // the frame (frame_time) whose budget rec_ms counts...
	rec_ms:    f64, // ...and the ms of it spent recording
	run:       Ghost_Run, // (in the copy: where its script is)
}

// The recording's pace: as many sim ticks as fit in GHOST_BUDGET_MS of
// each frame, and at least GHOST_MIN_STEPS a game tick. (It was 24 every
// tick: ~0.5 ms each on an iPhone 15, so 23 ms a frame; the slow frames
// then ran more ticks, each recording 24 more: a spiral to 110 ms frames
// at the dash pit and the hatch. Mark's hitch report, 2026-12-18.)
GHOST_BUDGET_MS :: 3
GHOST_MIN_STEPS :: 2
GHOST_HEADLESS_STEPS :: 24 // a tick, when no frames run (tests)
GHOST_CHUNK     :: 1 // sim ticks between clock checks (one is ~0.5 ms on a phone)

// Drops a recording under way (this State's own only).
ghost_drop :: proc(s: ^State) {
	t := &s.level.teach
	if t.rec != nil && t.rec_owner == s do free(t.rec)
	t.rec, t.rec_owner, t.rec_spot = nil, nil, 0
}

teach_spot_of :: proc(name: string) -> int {
	for sp, i in TEACH_SPOTS do if sp.chunk == name do return i
	return -1
}

// Building the level: the murals (in the main run's lessons only).
teach_build :: proc(s: ^State) {
	t := &s.level.teach
	sim := t.sim
	ghost_drop(s)
	t^ = {}
	t.sim = sim
	for p in s.level.placed[:s.level.n] {
		c := CHUNKS[p.chunk]
		if c.kind != .Lesson do continue
		i := teach_spot_of(c.name)
		if i < 0 || t.mural_n >= MAX_MURALS do continue
		t.murals[t.mural_n] = {foot = {p.x, p.y} + TEACH_SPOTS[i].at, spot = i}
		t.mural_n += 1
	}
}

// The teach spot (placed chunk) the ball's in: its spot (+1) and placed index.
teach_here :: proc(s: ^State) -> (spot, placed: int) {
	x := s.ball.pos.x
	for p, i in s.level.placed[:s.level.n] {
		if x < p.x || x >= p.x + CHUNKS[p.chunk].w do continue
		c := CHUNKS[p.chunk]
		if c.kind != .Lesson do return 0, i
		return teach_spot_of(c.name) + 1, i
	}
	return 0, -1
}

// Each tick (real time): fails and idle time at the spot you're in, and
// the ghost once they're enough.
teach_tick :: proc(s: ^State, dt: f32) {
	t := &s.level.teach
	if t.rec != nil && t.rec_owner != s do t.rec, t.rec_owner, t.rec_spot = nil, nil, 0 // (a copy: the recording's the original's)
	if t.sim || !s.level.on || s.level.done do return
	lt := &s.tuning.logic
	here, placed := teach_here(s)
	if s.life.dying {
		if !t.was_dying && t.here > 0 do t.fails[t.here - 1] += 1
		t.was_dying = true
		return
	}
	t.was_dying = false
	if here != t.here {
		t.here, t.idle = here, 0
	}
	if here == 0 do return
	t.idle += dt
	i := here - 1
	if (t.fails[i] >= lt.ghost_fails && lt.ghost_fails > 0) || (t.idle >= lt.ghost_idle && lt.ghost_idle > 0) do t.unlocked += {i}
	if t.rec != nil && t.rec_spot != here do ghost_drop(s) // (moved on)
	if !lt.ghost || i not_in t.unlocked || len(TEACH_SPOTS[i].script) == 0 do return
	if t.ghost != here {
		if t.rec == nil {
			p := s.level.placed[placed]
			t.rec, t.rec_owner, t.rec_spot = new(State), s, here
			t.rec^ = s^
			t.rec.level.teach.rec, t.rec.level.teach.rec_owner = nil, nil
			ghost_start(t.rec, i, {p.x, p.y}, CHUNKS[p.chunk].w)
		}
		if done, ok := ghost_budgeted(s); done {
			g := &t.rec.level.teach
			t.frames, t.frame_n = g.frames, g.frame_n
			t.ripples, t.ripple_n = g.ripples, g.ripple_n
			t.ghost, t.made_it = here, ok
			note_input(s, "teach: ghost for the %v (%v frames, %s)", TEACH_SPOTS[i].chunk, t.frame_n, ok ? "made it" : "fell short")
			ghost_drop(s)
			t.play_t = 0
		}
		return
	}
	t.play_t += dt
}

// A little more of the recording under way: what's left of this frame's
// budget, or the minimum.
ghost_budgeted :: proc(s: ^State) -> (done, ok: bool) {
	t := &s.level.teach
	// (No frame clock, ticks only (tests): the old steady pace.)
	if s.frame_time == 0 do return ghost_steps(t.rec, GHOST_HEADLESS_STEPS)
	if t.rec_frame != s.frame_time do t.rec_frame, t.rec_ms = s.frame_time, 0
	steps := 0
	for {
		t0 := time.tick_now()
		done, ok = ghost_steps(t.rec, GHOST_CHUNK)
		t.rec_ms += time.duration_milliseconds(time.tick_since(t0))
		steps += GHOST_CHUNK
		if done do return
		if t.rec_ms >= GHOST_BUDGET_MS && steps >= GHOST_MIN_STEPS do return
	}
}

// Records the spot's ghost: its script played on a copy of the world,
// from the spot's entry.
ghost_record :: proc(s: ^State, spot, placed: int) {
	t := &s.level.teach
	g := new(State)
	defer free(g)
	g^ = s^
	p := s.level.placed[placed]
	c := CHUNKS[p.chunk]
	g.level.teach.rec, g.level.teach.rec_owner = nil, nil
	ok := ghost_play(g, spot, {p.x, p.y}, c.w)
	t.frames, t.frame_n = g.level.teach.frames, g.level.teach.frame_n
	t.ripples, t.ripple_n = g.level.teach.ripples, g.level.teach.ripple_n
	t.ghost, t.made_it = spot + 1, ok
	note_input(s, "teach: ghost for the %v (%v frames, %s)", c.name, t.frame_n, ok ? "made it" : "fell short")
}

// Plays a spot's script on g (a copy of the world; its chunk's left edge
// and entry floor at o, w wide), recording the ghost into g's own teach
// state. Returns true if it got past the chunk.
ghost_play :: proc(g: ^State, spot: int, o: Vec2, w: f32) -> bool {
	ghost_start(g, spot, o, w)
	for {
		if done, ok := ghost_steps(g, GHOST_FRAMES); done do return ok
	}
}

// Where a recording's script is (between ghost_steps).
Ghost_Run :: struct {
	spot:          int,
	o:             Vec2,
	w:             f32,
	k:             int,
	move, cap, hover: f32,
	climb_cool, waited: f32,
	after:         int, // frames left once past (-1: not yet)
}

// Sets g (a copy of the world) up to record spot's ghost from its chunk's
// left edge and entry floor at o (w wide).
ghost_start :: proc(g: ^State, spot: int, o: Vec2, w: f32) {
	t := &g.level.teach
	t.run = {spot = spot, o = o, w = w, cap = -1, hover = -9999, after = -1}
	t.sim = true
	t.frame_n, t.ripple_n = 0, 0
	g.level.show = {}
	if g.level.disc_at != {} && o.x > g.level.disc_at.x do g.level.has_disc = true // (past the shrine: in hand)
	g.life = {checkpoint = g.life.checkpoint, healed_at = g.life.healed_at}
	g.ball = {pos = o + {0.6, -0.45}, shock_fx = -1}
	g.key_move = 0
	gestures.init(&g.recognizer, g.tuning.gestures)
	g.camera = g.ball.pos
}

// Plays up to n ticks of g's recording. done once it's over: ok if it got
// past the spot (it's recorded into g's own teach state).
ghost_steps :: proc(g: ^State, n: int) -> (done, ok: bool) {
	t := &g.level.teach
	rn := &t.run
	o, w := rn.o, rn.w
	script := TEACH_SPOTS[rn.spot].script
	dt := 1 / f32(g.tuning.sim_hz)
	k, move, cap, hover := rn.k, rn.move, rn.cap, rn.hover
	climb_cool, waited, after := rn.climb_cool, rn.waited, rn.after
	defer rn^ = {rn.spot, o, w, k, move, cap, hover, climb_cool, waited, after}
	for _ in 0 ..< n {
		if t.frame_n >= GHOST_FRAMES do return true, false
		b := &g.ball
		if g.life.dying do return true, false
		past := b.pos.x > o.x + w + 0.5
		if past && after < 0 do after = int(0.4 / dt)
		if after == 0 do return true, true
		if after > 0 do after -= 1
		// The script: acts at once, waits till they pass.
		for k < len(script) {
			st := script[k]
			a := st.deg * math.RAD_PER_DEG
			dir := Vec2{math.cos(a), math.sin(a)}
			done := true
			#partial switch st.op {
			case .Stop_At:
				dx := o.x + st.v - b.pos.x
				want := clamp(dx * 2, -4, 4)
				move, cap, hover = abs(dx) < 0.3 ? 0 : (b.vel.x < want ? 1 : -1), -1, -9999
				done = abs(dx) < 0.3 && b.grounded && abs(b.vel.x) < 0.3
				if done do move = 0
			case .Hold:
				move, cap, hover = st.v, -1, -9999
			case .Cap:
				cap, hover = st.v, -9999
			case .Hover:
				hover, cap = st.v, -1
			case .Swipe:
				handle_gesture(g, {kind = .Swipe, dir = dir, len = st.v})
			case .Charge:
				swipe(g, dir, {hold = 0.3, charge = true, len = 1000})
			case .Hang:
				start_hang(g)
			case .Spin:
				spin(g, st.deg)
			case .Tap:
				handle_gesture(g, {kind = .Tap})
			case .Wait:
				waited += dt
				done = waited >= st.v
				if done do waited = 0
			case .Apex:
				done = !b.grounded && b.vel.y > -1
			case .Falling:
				done = !b.grounded && b.vel.y > 0
			case .Slowing:
				done = b.vel.y > -8
			case .Ground:
				done = b.grounded
			case .Past:
				done = b.pos.x > o.x + st.v
			case .Past_Ground:
				done = b.grounded && b.pos.x > o.x + st.v
			case .Above:
				done = b.pos.y < o.y + st.v
			case .Open:
				done = false
				for q in g.room.blocks[:g.room.block_n] do if q.kind == .Ghost && q.gone && q.rect.x >= o.x && q.rect.x < o.x + w do done = true
			case .Climb:
				move, cap, hover = 1, -1, -9999
				climb_cool = max(climb_cool - dt, 0)
				if climb_cool == 0 && (b.grounded || on_wall(g)) {
					handle_gesture(g, {kind = .Swipe, dir = {0, -1}, len = 1000})
					climb_cool = 0.15
					if t.ripple_n < GHOST_RIPPLES {
						t.ripples[t.ripple_n] = {t.frame_n, .Swipe, D_N}
						t.ripple_n += 1
					}
				}
				done = b.pos.y < o.y + st.v
			}
			if !done do break
			switch st.op {
			case .Swipe, .Charge, .Hang, .Spin, .Tap:
				if t.ripple_n < GHOST_RIPPLES {
					t.ripples[t.ripple_n] = {t.frame_n, st.op, st.deg}
					t.ripple_n += 1
				}
			case .Stop_At, .Hold, .Cap, .Hover, .Wait, .Apex, .Falling, .Slowing, .Ground, .Past, .Past_Ground, .Above, .Open, .Climb:
			}
			k += 1
		}
		if cap >= 0 do move = b.vel.x < cap ? 1 : 0
		if hover > -9999 {
			dx := o.x + hover - b.pos.x
			move = abs(dx) < 0.5 ? 0 : math.sign(dx)
		}
		g.key_move = move
		tick(g, dt)
		t.frames[t.frame_n] = {g.ball.pos, g.ball.form, g.ball.tilt, g.ball.hang_t > 0}
		t.frame_n += 1
	}
	return t.frame_n >= GHOST_FRAMES, false
}

// The TCH debug button: both, murals only, ghost only, neither, and round.
teach_cycle :: proc(s: ^State) {
	lt := &s.tuning.logic
	switch {
	case lt.murals && lt.ghost:   lt.ghost = false
	case lt.murals:               lt.murals, lt.ghost = false, true
	case lt.ghost:                lt.ghost = false
	case:                         lt.murals, lt.ghost = true, true
	}
	note_input(s, "debug: murals %v, ghost %v", lt.murals, lt.ghost)
}

// The murals: carved stone tablets, behind Squishy.
draw_murals :: proc(r: ^sdl.Renderer, s: ^State) {
	if !s.level.on || !s.tuning.logic.murals do return
	t := &s.level.teach
	k := px_per_u(s)
	for m in t.murals[:t.mural_n] {
		panels := TEACH_SPOTS[m.spot].mural
		n := f32(len(panels))
		gap := f32(0.5)
		wide := n * MURAL_PANEL + (n - 1) * gap + 0.4
		tl := m.foot - {wide * 0.5, MURAL_PANEL + 0.4}
		p := world_to_px(s, tl)
		if p.x > s.screen.x || p.y > s.screen.y || p.x + wide * k < 0 || p.y + (MURAL_PANEL + 0.4) * k < 0 do continue
		fill_rect(r, p, Vec2{wide, MURAL_PANEL + 0.4} * k, {0.28, 0.30, 0.36, 0.85})
		fill_rect(r, p, Vec2{wide, 0.12} * k, {0.42, 0.45, 0.52, 0.9}) // its lit top edge
		for pn, i in panels {
			c := tl + {0.2 + f32(i) * (MURAL_PANEL + gap) + MURAL_PANEL * 0.5, 0.2 + MURAL_PANEL * 0.5}
			draw_panel(r, s, c, pn, {0.85, 0.88, 0.95, 0.75})
			if i > 0 do disc_fill(r, world_to_px(s, c - {MURAL_PANEL * 0.5 + gap * 0.5, 0}), 0.08 * k, {0.85, 0.88, 0.95, 0.5}) // "then"
		}
	}
}

// A ring as thick as a line (a plain ring is lost to the pixel look).
thick_ring :: proc(r: ^sdl.Renderer, c: Vec2, rad, w: f32, col: [4]f32) {
	SEG :: 16
	prev := c + Vec2{rad, 0}
	for i in 1 ..= SEG {
		a := f32(i) / SEG * math.TAU
		q := c + Vec2{math.cos(a), math.sin(a)} * rad
		thick_line(r, prev, q, w, col)
		prev = q
	}
}

// One panel's glyphs, centered at c (world), in col.
draw_panel :: proc(r: ^sdl.Renderer, s: ^State, c: Vec2, pn: Panel, col: [4]f32) {
	k := px_per_u(s)
	w := max(0.16 * k, thin_line(s))
	cp := world_to_px(s, c)
	a := pn.deg * math.RAD_PER_DEG
	dir := Vec2{math.cos(a), math.sin(a)}
	ball := .Ball in pn.g
	R := f32(0.32)
	if ball do thick_ring(r, cp, R * k, w, col)
	if .Plank in pn.g {
		for i in 0 ..< 3 {
			x := -0.6 + f32(i) * 0.45
			thick_line(r, cp + Vec2{x, R + 0.12} * k, cp + Vec2{x + 0.3, R + 0.12} * k, w, col)
		}
	}
	if .Wall in pn.g do thick_line(r, cp + Vec2{0.75, -0.8} * k, cp + Vec2{0.75, 0.8} * k, w * 1.6, col)
	if .Touch in pn.g do disc_fill(r, cp, 0.13 * k, col)
	if .Hold in pn.g {
		disc_fill(r, cp, 0.1 * k, col)
		thick_ring(r, cp, 0.2 * k, w * 0.7, col)
	}
	if .Rings in pn.g {
		thick_ring(r, cp, 0.58 * k, w * 0.7, col * {1, 1, 1, 0.8})
		thick_ring(r, cp, 0.8 * k, w * 0.7, col * {1, 1, 1, 0.5})
	}
	if .Arrow in pn.g || .Arrow2 in pn.g {
		from := ball ? dir * (R + 0.12) : -dir * 0.45
		to := ball ? dir * 0.8 : dir * 0.45
		thick_line(r, cp + from * k, cp + to * k, w, col)
		side := Vec2{-dir.y, dir.x}
		heads := .Arrow2 in pn.g ? 2 : 1
		for h in 0 ..< heads {
			tip := to - dir * f32(h) * 0.22
			thick_line(r, cp + tip * k, cp + (tip - dir * 0.22 + side * 0.18) * k, w, col)
			thick_line(r, cp + tip * k, cp + (tip - dir * 0.22 - side * 0.18) * k, w, col)
		}
	}
	if .Spread in pn.g {
		// Along the tilt (0 flat), under him if he's there.
		mid := ball ? Vec2{0, R + 0.3} : Vec2{}
		spread_sign(r, cp + mid * k, {math.cos(a), math.sin(a)}, 0.7 * k, w, col)
	}
	if .Bolt in pn.g {
		pts := [?]Vec2{{0.55, -0.7}, {0.4, -0.2}, {0.65, -0.15}, {0.45, 0.45}}
		for i in 1 ..< len(pts) do thick_line(r, cp + pts[i - 1] * k, cp + pts[i] * k, w, {1, 0.9, 0.3, col.a})
	}
}

// The ghost: a see-through Squishy playing the recording, with the touch
// ripples where the finger would go.
draw_ghost :: proc(r: ^sdl.Renderer, s: ^State) {
	t := &s.level.teach
	if !s.level.on || !s.tuning.logic.ghost || t.ghost == 0 || t.ghost != t.here || t.frame_n == 0 do return
	hz := f32(s.tuning.sim_hz)
	loop := f32(t.frame_n) / hz + GHOST_REST
	pt := math.mod(t.play_t, loop)
	f := min(int(pt * hz), t.frame_n - 1)
	fr := t.frames[f]
	k := px_per_u(s)
	c := world_to_px(s, fr.pos)
	rad := ball_radius(s) * k
	col := [4]f32{0.75, 0.9, 1, 0.6}
	if pt * hz > f32(t.frame_n) do col.a *= max(1 - (pt * hz - f32(t.frame_n)) / (GHOST_REST * hz * 0.5), 0) // fading out at the end
	switch fr.form {
	case .Ball:
		disc_fill(r, c, rad, col * {1, 1, 1, 0.5})
		thick_ring(r, c, rad, max(0.08 * k, thin_line(s)), col)
	case .Disc, .Duck:
		a := (fr.form == .Duck ? 0 : fr.tilt) * math.RAD_PER_DEG
		along := Vec2{math.cos(a), math.sin(a)}
		thick_line(r, c - along * rad * 1.5, c + along * rad * 1.5, rad * 0.7, col)
	}
	if fr.hang do thick_ring(r, c, rad * 2.2, max(0.06 * k, thin_line(s)), col * {1, 1, 1, 0.6})
	// The ripple of the last act within 0.5 s.
	for rp in t.ripples[:t.ripple_n] {
		age := (f32(f) - f32(rp.frame)) / hz
		if age < 0 || age > 0.5 do continue
		fa := 1 - age / 0.5
		rc := col * {1, 1, 1, fa}
		#partial switch rp.op {
		case .Swipe, .Charge:
			a := rp.deg * math.RAD_PER_DEG
			dir := Vec2{math.cos(a), math.sin(a)}
			start := c + Vec2{0, 1.4} * k // (the finger's below him, in his column)
			thick_line(r, start, start + dir * (1.6 * min(age / 0.2, 1)) * k, max(0.12 * k, thin_line(s)), rc)
			if rp.op == .Charge do thick_ring(r, start, 0.35 * k, max(0.06 * k, thin_line(s)), rc)
		case .Hang, .Tap:
			thick_ring(r, c + Vec2{0, 1.4} * k, (0.3 + age) * k, max(0.06 * k, thin_line(s)), rc)
		case .Spin:
			a := rp.deg * math.RAD_PER_DEG
			spread_sign(r, c + Vec2{0, 1.4} * k, {math.cos(a), math.sin(a)}, 0.9 * k, max(0.08 * k, thin_line(s)), rc, age / 0.25)
		}
	}
}

_ :: linalg
