package kick_test

import "core:mem"
import "core:testing"

import game "../../src/game"

// Saved progress (save.odin): best time and most Lollipops per seed, packed
// and unpacked; the main run (seed 0) counts too.
@(test)
save_progress :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	_, dirty := game.take_save(s)
	testing.expect(t, !dirty, "nothing new: nothing to write")
	game.note_best(s, game.MAIN_RUN, 400, 1)
	game.note_best(s, game.MAIN_RUN, 450, 3) // (slower, but all three Lollipops)
	game.note_best(s, 4242, 120, 0)
	testing.expect_value(t, game.best_time(s, game.MAIN_RUN), 400)
	testing.expect_value(t, game.best_rings(s, game.MAIN_RUN), 3)
	f, ok := game.take_save(s)
	testing.expect(t, ok, "something new to write")
	_, again := game.take_save(s)
	testing.expect(t, !again, "written: clean")

	// A fresh launch reads it back.
	l := setup({20, 29.5})
	defer free(l)
	bytes := mem.ptr_to_bytes(&f)
	testing.expect(t, game.load_save(l, bytes), "loads")
	testing.expect_value(t, game.best_time(l, game.MAIN_RUN), 400)
	testing.expect_value(t, game.best_rings(l, game.MAIN_RUN), 3)
	testing.expect_value(t, game.best_time(l, 4242), 120)
	testing.expect_value(t, game.best_time(l, 7), 0)

	// Not ours (another version, cut short): a fresh start.
	bad := f
	bad.version += 1
	n := setup({20, 29.5})
	defer free(n)
	testing.expect(t, !game.load_save(n, mem.ptr_to_bytes(&bad)), "another version: ignored")
	testing.expect(t, !game.load_save(n, bytes[:10]), "cut short: ignored")
	testing.expect_value(t, game.best_time(n, game.MAIN_RUN), 0)
}
