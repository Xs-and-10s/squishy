/*
Saved progress (Mark, 2026-12-13, before the alpha testers): each seed's
best time and most Lollipops, kept between launches.

The game only packs and unpacks the bytes (save_bytes, load_save) and
marks when there's something new (run.save_dirty); the app writes the file
(SDL's pref path, save.bin, written to a temp file and renamed so a crash
mid-write never leaves half a file) and reads it at launch. A file from
another version, or a broken one, is ignored: a fresh start.
*/
package game

import "core:mem"

SAVE_MAGIC :: [4]u8{'S', 'Q', 'S', 'V'}
SAVE_VERSION :: 1

Save_Entry :: struct #packed {
	seed:  u32,
	time:  f32, // s (0: never finished)
	rings: u8,  // the most Lollipops gone through in one run
	_:     [3]u8,
}

Save_File :: struct #packed {
	magic:   [4]u8,
	version: u32,
	next:    u32,
	entries: [MENU_BEST_N]Save_Entry,
}

save_bytes :: proc(s: ^State) -> Save_File {
	f := Save_File{magic = SAVE_MAGIC, version = SAVE_VERSION, next = u32(s.run.best_next)}
	for b, i in s.run.best do f.entries[i] = {seed = b.seed, time = b.time, rings = u8(b.rings)}
	return f
}

// Loads saved progress; false (and nothing changed) if it isn't ours.
load_save :: proc(s: ^State, data: []u8) -> bool {
	if len(data) != size_of(Save_File) do return false
	f: Save_File
	mem.copy(&f, raw_data(data), size_of(f))
	if f.magic != SAVE_MAGIC || f.version != SAVE_VERSION do return false
	for e, i in f.entries do s.run.best[i] = {seed = e.seed, time = e.time, rings = int(min(e.rings, GOAL_RINGS))}
	s.run.best_next = int(f.next) % MENU_BEST_N
	return true
}
