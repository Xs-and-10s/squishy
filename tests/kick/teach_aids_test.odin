// The teach aids (teach.odin): move murals before the teach spots, and the
// ghost demo after fails or idling there.
package kick_test

import "core:fmt"
import "core:testing"

import game "../../src/game"

// [teach aids] Every teach spot is a lesson in the main run, and each
// gets its mural there.
@(test)
teach_aids_murals :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	tt := &s.level.teach
	testing.expectf(t, tt.mural_n == len(game.TEACH_SPOTS), "a mural per spot (%v of %v)", tt.mural_n, len(game.TEACH_SPOTS))
	for sp in game.TEACH_SPOTS {
		i := game.chunk_index(sp.chunk)
		testing.expectf(t, i >= 0 && game.CHUNKS[i].kind == .Lesson, "%v is a lesson", sp.chunk)
		testing.expectf(t, len(sp.mural) > 0 && len(sp.mural) <= 4, "%v: 1 to 4 panels", sp.chunk)
	}
}

// [teach aids] Every ghost script gets past its spot: the ghost never
// shows a way that doesn't work.
@(test)
teach_aids_ghosts_make_it :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	for sp, i in game.TEACH_SPOTS {
		if len(sp.script) == 0 do continue
		placed := -1
		for p, j in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == sp.chunk do placed = j
		game.ghost_record(s, i, placed)
		testing.expectf(t, s.level.teach.made_it, "the %v's ghost gets past (%v frames, last at %v)", sp.chunk, s.level.teach.frame_n, s.level.teach.frames[max(s.level.teach.frame_n - 1, 0)].pos - {s.level.placed[placed].x, s.level.placed[placed].y})
		testing.expectf(t, s.level.teach.ripple_n > 0 || sp.chunk == "swing ledge" || sp.chunk == "runway shelf", "the %v's ghost shows its touches", sp.chunk)
	}
}

// [teach aids] The ghost comes after 3 splats at a spot, or 10 s there;
// not before. It plays while you're at the spot.
@(test)
teach_aids_ghost_comes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	hatch := -1
	for p, j in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "hatch" do hatch = j
	p := s.level.placed[hatch]
	// Idle at the hatch's foot.
	s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
	run(s, 5)
	testing.expect(t, s.level.teach.ghost == 0, "5 s: no ghost yet")
	run(s, 6.5) // (and its recording: a little each tick)
	spot := game.teach_spot_of("hatch")
	testing.expect(t, s.level.teach.ghost == spot + 1 && s.level.teach.made_it, "10 s: the hatch's ghost")
	// Three splats at the thump pit.
	game.start_level(s, game.MAIN_RUN)
	for q, j in s.level.placed[:s.level.n] do if game.CHUNKS[q.chunk].name == "thump pit" do hatch = j
	p = s.level.placed[hatch]
	for n in 0 ..< 3 {
		testing.expect(t, s.level.teach.ghost == 0, "no ghost before 3 splats")
		s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
		run(s, 0.2)
		s.life.mercy_t = 0
		for !s.life.dying do game.hurt(s)
		for s.life.dying do game.tick(s, DT)
		_ = n
	}
	s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
	run(s, 1.2)
	testing.expect(t, s.level.teach.ghost == game.teach_spot_of("thump pit") + 1, "3 splats: the thump pit's ghost")
	// Off: nothing.
	game.start_level(s, game.MAIN_RUN)
	s.tuning.logic.ghost = false
	s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
	run(s, 12)
	testing.expect(t, s.level.teach.ghost == 0, "logic.ghost off: no ghost")
}

_ :: fmt




// Mark's stutter hunt (2026-12-13): the ghost's recording runs a little each
// tick, never all 15 s in one frame; a copied State leaves the recording be.
@(test)
teach_aids_ghost_records_in_steps :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	s.tuning.logic.ghost_idle = 0.01
	hatch := -1
	for p, j in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "hatch" do hatch = j
	p := s.level.placed[hatch]
	s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
	run(s, 0.1)
	testing.expect(t, s.level.teach.rec != nil && s.level.teach.ghost == 0, "recording, not done in one go")
	c := new(game.State)
	c^ = s^
	game.tick(c, DT) // (a copy ticking lets go of the original's recording: its own, if any, is its own)
	testing.expect(t, c.level.teach.rec != s.level.teach.rec && s.level.teach.rec != nil, "the copy let go; the original records on")
	game.ghost_drop(c)
	free(c)
	run(s, 1.5)
	testing.expect(t, s.level.teach.rec == nil && s.level.teach.ghost == game.teach_spot_of("hatch") + 1 && s.level.teach.made_it, "then done")
}
