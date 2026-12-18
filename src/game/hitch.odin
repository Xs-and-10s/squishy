/*
The hitch recorder (debug overlay only): find the stutters from data, not
guesses (Mark, 2026-12-17: "not sure if this stutter fixing is too much like
whack a mole").

Every frame the app hands over what it measured (hitch_frame): the frame's
length, and how long the update, the draw, the present (the GPU and vsync
wait), the audio hand-off and the save took; the heap allocations; and the
audio thread's worst render and longest gap between callbacks. The recorder
keeps a record of any frame that is

	Slow     longer than 1.5 refreshes (a dropped frame)
	Uneven   ran a whole tick more or fewer than its length is worth, without
	         being slow (the frame-time jitter beat the vsync snap: snap_frame)
	Cam      the camera's step changed by more than HITCH_CAM_JERK u in one
	         refresh (a visible lurch, like PR 54's fall look-down)
	Ball     Squishy's drawn step changed by more than HITCH_BALL_JERK u (a
	         snap or warp that isn't eased)
	Audio    the audio thread came late (a gap over twice its usual period) or
	         rendered slowly

with where he was and what he was doing: the zone, the chunk, the position
and speed, the move, slow-mo, and the last thing the touches were read as.
LAG (a debug button) puts the report on the clipboard: totals, what the
hitches have in common, then each one.

Nothing is recorded with the overlay off, or outside play.

Memory (Mark, 2026-12-18: iOS killed the app once for using too much
memory, and it hasn't happened since) is watched always, overlay or not,
in play or in a menu: a kill can come from anywhere. The report's memory
lines: the footprint now and at its peak (and where), how close it came to
the limit, the biggest one-frame jump (and where, doing what), iOS's
low-memory warnings, and the footprint every 30 s since launch. The
overlay's status line shows the footprint too ("mem 68").
*/
package game

import "core:fmt"
import "core:math"
import "core:strings"

HITCH_N          :: 160  // records kept (the oldest go first)...
HITCH_SLOW_N     :: 64   // ...and slow frames, kept apart too (a flood of lurches can't push them out)
HITCH_AUDIO_WARM :: 120  // frames of the audio thread's rhythm learned before it can be late
HITCH_CAM_JERK   :: 0.12 // u per refresh: the camera's step changing this much in one frame
HITCH_BALL_JERK  :: 0.8  // u per refresh: Squishy's drawn step (a burst's launch is ~0.55)
HITCH_TELEPORT   :: 4    // u in one frame: a warp or respawn, not a hitch

Hitch_Kind :: enum u8 {
	Slow,
	Uneven,
	Cam,
	Ball,
	Audio,
}

// What the app measured this frame (ms, except dt).
Hitch_Probe :: struct {
	dt:       f64, // s since the last frame began (unclamped)
	between:  f64, // from the end of the last frame's work to this one's start (events, the OS)
	update:   f64,
	draw:     f64, // building the frame (draw's CPU side, the present not counted)
	present:  f64, // RenderPresent: the GPU catching up and the vsync wait
	audio:    f64, // handing the sounds to the audio thread (and the latency check)
	save:     f64,
	allocs:   int, // heap allocations this frame (main thread)
	bytes:    int,
	ticks:    int,
	// The audio thread, since the last frame:
	feed_max: f64, // its slowest callback (ms of rendering)
	feed_gap: f64, // the longest gap between its callbacks (ms)
	feed_buf: f64, // how much sound one callback asked for (ms)
	feed_allocs: int, // heap allocations on the audio thread (any is bad)
	// The app's memory (MB; 0 = unknown, desktop):
	mem:      f64, // footprint, as iOS counts it toward the limit
	mem_avail: f64, // how much more before iOS kills the app
}

MEM_TREND_N  :: 40   // footprint samples kept...
MEM_TREND_DT :: 30.0 // ...one every this many s (20 min)
MEM_JUMP_MB  :: 20   // a one-frame rise this big is listed on its own...
MEM_JUMPS_N  :: 8    // ...the last this many

// Where a memory moment happened.
Mem_Mark :: struct {
	at:       f64, // s since launch
	mb:       f64, // the footprint then...
	by:       f64, // ...and (a jump) how much it rose that frame
	mode:     Mode,
	zone:     Zone,
	chunk:    int,
	in_level: bool,
	action:   [48]u8,
	action_n: int,
	input:    [40]u8,
	input_n:  int,
}

Mem_Log :: struct {
	now, first:    f64,
	peak:          Mem_Mark,
	least_avail:   f64, // the closest it came to the limit (MB left; 0 = unknown)
	least_avail_at: Mem_Mark,
	biggest:       Mem_Mark, // the biggest one-frame rise
	jumps:         [MEM_JUMPS_N]Mem_Mark, // rises over MEM_JUMP_MB, the last few
	jump_n:        int,
	warnings:      int, // iOS's low-memory warnings
	warned_at:     Mem_Mark,
	trend:         [MEM_TREND_N]f64,
	trend_n:       int,
	trend_next_at: f64,
}

Hitch :: struct {
	kinds:    bit_set[Hitch_Kind; u8],
	at:       f64, // s of play since the recorder started
	probe:    Hitch_Probe,
	prev:     Hitch_Probe, // the frame before (a long frame is often the last one's work)
	cam_jerk, ball_jerk: f32,
	cam_step: Vec2, // the camera's step that frame (u per refresh): which way it lurched
	frames:   int,  // a lurch's ease-out runs on: the frames in a row it covers
	zone:     Zone,
	chunk:    int,
	pos, vel: Vec2,
	scale:    f32, // world_scale: slow-mo
	action:   [48]u8,
	action_n: int,
	input:    [40]u8, // the last thing the touches were read as
	input_n:  int,
}

Hitch_Log :: struct {
	hitches:   [HITCH_N]Hitch,
	next:      int,
	total:     int, // ever recorded (more than HITCH_N: the oldest are gone)
	slow:      [HITCH_SLOW_N]Hitch, // every slow one again, in a ring of its own
	slow_next, slow_total: int,
	feed_seen: int, // frames with audio callbacks seen (HITCH_AUDIO_WARM)
	counts:    [Hitch_Kind]int,
	frames:    int, // frames watched
	played:    f64, // s watched
	worst_dt:  f64,
	allocs:    int, // main-thread heap allocations while watching
	alloc_frames: int, // frames with any
	feed_allocs: int,
	present_ns: u64, // (draw fills it in: RenderPresent's time)
	// The last frames' steps, for the jerk checks.
	prev:      Hitch_Probe,
	cam0, ball0: Vec2,
	cam_step, ball_step: Vec2, // u per refresh, last frame
	have:      int, // frames of history (the checks need 2)
	last_rec:  int, // the frame (h.frames) of the newest record
	scale0:    f32, // last frame's world_scale
	feed_gap_avg: f64, // ms: the audio thread's usual longest gap per frame (its real period)
	mem:       Mem_Log, // (always watched, overlay or not)
}

// Where Squishy is and what he's doing, for a memory moment.
mem_mark :: proc(s: ^State, mb, by: f64) -> (m: Mem_Mark) {
	m = {at = s.frame_time, mb = mb, by = by, mode = s.run.mode, in_level = s.level.on}
	if s.level.on {
		m.zone = current_zone(s)
		m.chunk = chunk_at(s, s.ball.pos.x)
	}
	m.action_n = len(hitch_action(s, m.action[:]))
	for &l in s.input_log {
		if l.n == 0 do continue
		if s.frame_time - l.at < 3 do m.input_n = copy(m.input[:], l.buf[:l.n])
		break
	}
	return
}

// Each frame (from hitch_frame, before anything else): the footprint.
mem_frame :: proc(s: ^State, p: Hitch_Probe) {
	m := &s.hitch.mem
	if p.mem <= 0 do return // (unknown: desktop)
	if m.first == 0 {
		m.first, m.now = p.mem, p.mem
		m.peak = mem_mark(s, p.mem, 0)
	}
	rise := p.mem - m.now
	m.now = p.mem
	if p.mem > m.peak.mb do m.peak = mem_mark(s, p.mem, 0)
	if rise > m.biggest.by do m.biggest = mem_mark(s, p.mem, rise)
	if rise >= MEM_JUMP_MB {
		m.jumps[m.jump_n % MEM_JUMPS_N] = mem_mark(s, p.mem, rise)
		m.jump_n += 1
	}
	if p.mem_avail > 0 && (m.least_avail == 0 || p.mem_avail < m.least_avail) {
		m.least_avail = p.mem_avail
		m.least_avail_at = mem_mark(s, p.mem, 0)
	}
	if s.frame_time >= m.trend_next_at {
		m.trend[m.trend_n % MEM_TREND_N] = p.mem
		m.trend_n += 1
		m.trend_next_at = s.frame_time + MEM_TREND_DT
	}
}

// iOS says memory is low (the app's LOW_MEMORY event).
mem_warning :: proc(s: ^State) {
	m := &s.hitch.mem
	m.warnings += 1
	m.warned_at = mem_mark(s, m.now, 0)
	note_input(s, "iOS: low memory (%.0f MB)", m.now)
}

mem_mark_text :: proc(sb: ^strings.Builder, s: ^State, m: ^Mem_Mark) {
	fmt.sbprintf(sb, "at %.0f s, %v", m.at, m.mode)
	if m.in_level {
		chunk := "-"
		if m.chunk >= 0 && m.chunk < s.level.n do chunk = CHUNKS[s.level.placed[m.chunk].chunk].name
		fmt.sbprintf(sb, " %s %s", zone_short(m.zone), chunk)
	}
	fmt.sbprintf(sb, " | %s", string(m.action[:m.action_n]))
	if m.input_n > 0 do fmt.sbprintf(sb, " | %s", string(m.input[:m.input_n]))
}

mem_report :: proc(sb: ^strings.Builder, s: ^State) {
	m := &s.hitch.mem
	if m.first == 0 {
		fmt.sbprintln(sb, "memory: unknown here (iOS only)")
		return
	}
	fmt.sbprintf(sb, "memory: now %.0f MB (at launch %.0f), peak %.0f MB ", m.now, m.first, m.peak.mb)
	mem_mark_text(sb, s, &m.peak)
	fmt.sbprintln(sb)
	if m.least_avail > 0 {
		fmt.sbprintf(sb, "memory: closest to the limit %.0f MB to spare ", m.least_avail)
		mem_mark_text(sb, s, &m.least_avail_at)
		fmt.sbprintln(sb)
	}
	if m.biggest.by > 0 {
		fmt.sbprintf(sb, "memory: biggest one-frame rise +%.1f MB (to %.0f) ", m.biggest.by, m.biggest.mb)
		mem_mark_text(sb, s, &m.biggest)
		fmt.sbprintln(sb)
	}
	if m.jump_n > 0 {
		fmt.sbprintfln(sb, "memory: rises over %d MB in one frame: %d", MEM_JUMP_MB, m.jump_n)
		n := min(m.jump_n, MEM_JUMPS_N)
		for i in 0 ..< n {
			j := &m.jumps[(m.jump_n - n + i) % MEM_JUMPS_N]
			fmt.sbprintf(sb, "  +%.0f MB to %.0f ", j.by, j.mb)
			mem_mark_text(sb, s, j)
			fmt.sbprintln(sb)
		}
	}
	if m.warnings > 0 {
		fmt.sbprintf(sb, "memory: iOS low-memory warnings %d, last ", m.warnings)
		mem_mark_text(sb, s, &m.warned_at)
		fmt.sbprintln(sb)
	}
	fmt.sbprintf(sb, "memory every %.0f s (MB):", MEM_TREND_DT)
	n := min(m.trend_n, MEM_TREND_N)
	if m.trend_n > MEM_TREND_N do fmt.sbprint(sb, " ...")
	for i in 0 ..< n do fmt.sbprintf(sb, " %.0f", m.trend[(m.trend_n - n + i) % MEM_TREND_N])
	fmt.sbprintln(sb)
}

// The app calls this after the frame's draw, with what it measured.
hitch_frame :: proc(s: ^State, p: Hitch_Probe) {
	h := &s.hitch
	mem_frame(s, p)
	if !s.tuning.debug_overlay || s.run.mode != .Play {
		h.have = 0 // (history is stale after a menu)
		return
	}
	hz := s.display_hz > 0 ? s.display_hz : 60
	refresh := 1 / hz
	h.frames += 1
	h.played += p.dt
	h.worst_dt = max(h.worst_dt, p.dt)
	h.allocs += p.allocs
	if p.allocs > 0 do h.alloc_frames += 1
	h.feed_allocs += p.feed_allocs

	kinds: bit_set[Hitch_Kind; u8]
	refreshes := max(p.dt / refresh, 1e-3)
	slow := p.dt > 1.5 * refresh
	if slow do kinds += {.Slow}
	// Uneven: a whole tick more or fewer than the frame's length is worth
	// (1 or 3 at 60 Hz, not 2): the jitter beat the vsync snap.
	if !slow && abs(f64(p.ticks) - p.dt * f64(s.tuning.sim_hz)) >= 1 do kinds += {.Uneven}
	// Audio: a gap well past the device's usual rhythm. (Not one callback's
	// ask: on iOS each asks for 5.3 ms, but they come in bursts every
	// ~21 ms, the hardware's real period; Mark's first report, 2026-12-17,
	// flagged every frame.) The usual gap is learned as it plays.
	// (A frame between two bursts sees only their short in-burst gaps, so
	// the average always learns, late or not; and it rises fast, falls
	// slowly: it tracks the period, not the bursts. Mark's second report
	// learned 0.2 ms and flagged every period.)
	if p.feed_gap > 0 {
		h.feed_seen += 1
		late := h.feed_seen > HITCH_AUDIO_WARM && p.feed_gap > 2 * h.feed_gap_avg && p.feed_gap > 3 * p.feed_buf
		k := p.feed_gap > h.feed_gap_avg ? 0.2 : 0.01
		h.feed_gap_avg += (p.feed_gap - h.feed_gap_avg) * k
		if late || (p.feed_buf > 0 && p.feed_max > 0.5 * p.feed_buf) do kinds += {.Audio}
	}
	if p.feed_allocs > 0 do kinds += {.Audio}

	// The jerk checks: how much the per-refresh step changed (a steady
	// pan or roll changes little; a lurch, a lot).
	cam := s.camera
	ball := s.ball.pos + s.ball.snap
	cam_step := (cam - h.cam0) / f32(refreshes)
	ball_step := (ball - h.ball0) / f32(refreshes)
	cam_jerk, ball_jerk: f32
	if h.have >= 1 {
		far := linalg_len(ball - h.ball0) > HITCH_TELEPORT || linalg_len(cam - h.cam0) > HITCH_TELEPORT
		// (A hit-stop or slow-mo starting or ending stops or starts the
		// camera on purpose: not a lurch.)
		scale := world_scale(s)
		if h.have >= 2 && !far && abs(scale - h.scale0) < 0.01 {
			cam_jerk = linalg_len(cam_step - h.cam_step)
			ball_jerk = linalg_len(ball_step - h.ball_step)
			if cam_jerk > HITCH_CAM_JERK do kinds += {.Cam}
			if ball_jerk > HITCH_BALL_JERK do kinds += {.Ball}
		}
		if far do h.have = 0 // (a warp: start the history over)
	}

	LURCH :: bit_set[Hitch_Kind; u8]{.Cam, .Ball}
	newest := &h.hitches[(h.next + HITCH_N - 1) % HITCH_N]
	if kinds != {} && kinds <= LURCH && h.total > 0 && h.last_rec == h.frames - 1 && newest.kinds <= LURCH {
		// The same lurch easing out: one record, its worst.
		for k in kinds do if k not_in newest.kinds do h.counts[k] += 1
		newest.kinds += kinds
		newest.frames += 1
		newest.cam_jerk = max(newest.cam_jerk, cam_jerk)
		newest.ball_jerk = max(newest.ball_jerk, ball_jerk)
		h.last_rec = h.frames
	} else if kinds != {} {
		r := &h.hitches[h.next]
		r^ = {
			kinds     = kinds,
			at        = h.played,
			probe     = p,
			prev      = h.prev,
			cam_jerk  = cam_jerk,
			ball_jerk = ball_jerk,
			cam_step  = cam_step,
			frames    = 1,
			zone      = current_zone(s),
			chunk     = chunk_at(s, s.ball.pos.x),
			pos       = s.ball.pos,
			vel       = s.ball.vel,
			scale     = world_scale(s),
		}
		r.action_n = len(hitch_action(s, r.action[:]))
		for &l in s.input_log {
			if l.n == 0 do continue
			if s.frame_time - l.at < 1.5 { // (only if it's recent)
				r.input_n = copy(r.input[:], l.buf[:l.n])
			}
			break
		}
		if .Slow in kinds {
			h.slow[h.slow_next] = r^
			h.slow_next = (h.slow_next + 1) % HITCH_SLOW_N
			h.slow_total += 1
		}
		h.next = (h.next + 1) % HITCH_N
		h.total += 1
		h.last_rec = h.frames
		for k in kinds do h.counts[k] += 1
	}

	h.prev = p
	h.cam_step, h.ball_step = cam_step, ball_step
	h.cam0, h.ball0 = cam, ball
	h.scale0 = world_scale(s)
	h.have = min(h.have + 1, 2)
}

linalg_len :: proc(v: Vec2) -> f32 {
	return math.sqrt(v.x * v.x + v.y * v.y)
}

// What Squishy is up to, in a few words, into buf (no allocation).
hitch_action :: proc(s: ^State, buf: []u8) -> string {
	b := &s.ball
	sb := strings.builder_from_bytes(buf)
	form := [Form]string{.Ball = "ball", .Disc = "disc", .Duck = "duck"}
	strings.write_string(&sb, form[b.form])
	where_ := b.in_water ? " water" : (b.grounded ? " ground" : (b.sliding ? " wallslide" : " air"))
	strings.write_string(&sb, where_)
	if s.life.dying do strings.write_string(&sb, " splat")
	if b.hang_t > 0 do strings.write_string(&sb, " hang")
	if b.burst_t > 0 do strings.write_string(&sb, " burst")
	if b.dash_t > 0 do strings.write_string(&sb, " dash")
	if b.thump do strings.write_string(&sb, " thump")
	if b.charge_finger != 0 do strings.write_string(&sb, " charge")
	if b.vortex != 0 do strings.write_string(&sb, " vortex")
	if b.whirl != 0 do strings.write_string(&sb, " whirl")
	if b.ride != 0 || b.ride_saw != 0 do strings.write_string(&sb, " riding")
	if s.impact.stop > 0 do strings.write_string(&sb, " hitstop")
	if s.level.show.on do strings.write_string(&sb, " show")
	if s.boss.seen && !s.boss.cleared do strings.write_string(&sb, " boss")
	return strings.to_string(sb)
}

HITCH_KIND_NAME := [Hitch_Kind]string{.Slow = "SLOW", .Uneven = "UNEVEN", .Cam = "CAM", .Ball = "BALL", .Audio = "AUDIO"}

// Which part of the frame most likely made it slow (a guess from the
// timings; the numbers are in the line too).
hitch_cause :: proc(h: ^Hitch, hz: f64) -> string {
	p, q := h.probe, h.prev
	budget := 1000 / hz
	if .Slow not_in h.kinds do return "-"
	work := max(p.update + p.draw + p.audio + p.save, q.update + q.draw + q.audio + q.save)
	if p.update > budget * 0.5 || q.update > budget * 0.5 do return "update"
	if p.draw > budget * 0.5 || q.draw > budget * 0.5 do return "draw-cpu"
	if p.audio > budget * 0.3 || q.audio > budget * 0.3 do return "audio-handoff"
	if p.save > budget * 0.3 || q.save > budget * 0.3 do return "save"
	if p.between > budget * 0.5 || q.between > budget * 0.5 do return "between-frames(os/events)"
	if p.present > budget * 1.2 || q.present > budget * 1.2 do return "present(gpu/vsync)"
	if work < budget * 0.5 do return "unknown(os?)"
	return "busy"
}

// The report LAG copies: totals, what the hitches share, then each one,
// newest last. Allocates (it's a button press, not a frame).
hitch_report :: proc(s: ^State) -> string {
	h := &s.hitch
	hz := s.display_hz > 0 ? s.display_hz : 60
	sb := strings.builder_make()
	fmt.sbprintfln(&sb, "SQUISHY HITCH REPORT  %.0f Hz  %s  pixel %v  lights %v  juice %v",
		hz, landscape(s) ? "landscape" : "portrait", s.tuning.look.pixel, s.tuning.look.lights, s.tuning.juice.on)
	fmt.sbprintfln(&sb, "watched %.0f s, %d frames, worst frame %.1f ms", h.played, h.frames, h.worst_dt * 1000)
	fmt.sbprintfln(&sb, "heap allocs: %d in %d frames (main), %d on the audio thread", h.allocs, h.alloc_frames, h.feed_allocs)
	fmt.sbprintfln(&sb, "audio thread: usual gap %.1f ms", h.feed_gap_avg)
	mem_report(&sb, s)
	fmt.sbprintf(&sb, "hitches: %d", h.total)
	for k in Hitch_Kind do fmt.sbprintf(&sb, "  %s %d", HITCH_KIND_NAME[k], h.counts[k])
	fmt.sbprintln(&sb)

	// The records: the slow ones (their own ring), then the rest, each
	// oldest first.
	recs: [dynamic]^Hitch
	defer delete(recs)
	{
		n := min(h.slow_total, HITCH_SLOW_N)
		start := h.slow_total > HITCH_SLOW_N ? h.slow_next : 0
		for i in 0 ..< n do append(&recs, &h.slow[(start + i) % HITCH_SLOW_N])
		n = min(h.total, HITCH_N)
		start = h.total > HITCH_N ? h.next : 0
		for i in 0 ..< n {
			r := &h.hitches[(start + i) % HITCH_N]
			if .Slow not_in r.kinds do append(&recs, r)
		}
	}
	// What they have in common: by zone, by move, by likely cause.
	Tally :: struct {key: string, n: int}
	tally :: proc(list: ^[dynamic]Tally, key: string) {
		for &t in list do if t.key == key {
			t.n += 1
			return
		}
		append(list, Tally{key, 1})
	}
	zones, actions, causes, chunks: [dynamic]Tally
	defer delete(zones)
	defer delete(actions)
	defer delete(causes)
	defer delete(chunks)
	for r in recs {
		tally(&zones, zone_short(r.zone))
		tally(&actions, string(r.action[:r.action_n]))
		if .Slow in r.kinds do tally(&causes, hitch_cause(r, hz))
		if s.level.n > 0 && r.chunk >= 0 do tally(&chunks, CHUNKS[s.level.placed[r.chunk].chunk].name)
	}
	show :: proc(sb: ^strings.Builder, name: string, list: [dynamic]Tally) {
		if len(list) == 0 do return
		// (most first)
		for i in 1 ..< len(list) {
			for j := i; j > 0 && list[j].n > list[j - 1].n; j -= 1 do list[j], list[j - 1] = list[j - 1], list[j]
		}
		fmt.sbprintf(sb, "by %s:", name)
		for t, i in list {
			if i >= 8 do break
			fmt.sbprintf(sb, "  %s %d", t.key, t.n)
		}
		fmt.sbprintln(sb)
	}
	show(&sb, "zone", zones)
	show(&sb, "chunk", chunks)
	show(&sb, "move", actions)
	show(&sb, "cause (slow)", causes)
	fmt.sbprintln(&sb, "--- each: t(s) kinds | frame ms (refreshes) ticks | upd draw present audio save between | prev frame same | allocs | audio-thread max/gap/buf ms | cam/ball jerk u, cam step u/refresh, frames in a row | zone chunk pos vel scale | move | last input")
	if len(recs) < h.total do fmt.sbprintfln(&sb, "(listed: the last %d slow frames, then the last of the rest; %d older ones dropped)", min(h.slow_total, HITCH_SLOW_N), h.total - len(recs))
	for r in recs {
		p, q := r.probe, r.prev
		fmt.sbprintf(&sb, "%.1f ", r.at)
		first := true
		for k in r.kinds {
			fmt.sbprintf(&sb, "%s%s", first ? "" : "+", HITCH_KIND_NAME[k])
			first = false
		}
		if .Slow in r.kinds do fmt.sbprintf(&sb, "(%s)", hitch_cause(r, hz))
		fmt.sbprintf(&sb, " | %.1f (%.1f) t%d", p.dt * 1000, p.dt * hz, p.ticks)
		fmt.sbprintf(&sb, " | %.1f %.1f %.1f %.1f %.1f %.1f", p.update, p.draw, p.present, p.audio, p.save, p.between)
		fmt.sbprintf(&sb, " | prev %.1f: %.1f %.1f %.1f %.1f %.1f %.1f", q.dt * 1000, q.update, q.draw, q.present, q.audio, q.save, q.between)
		fmt.sbprintf(&sb, " | a%d/%dB", p.allocs, p.bytes)
		fmt.sbprintf(&sb, " | au %.1f/%.1f/%.1f", p.feed_max, p.feed_gap, p.feed_buf)
		if p.feed_allocs > 0 do fmt.sbprintf(&sb, " AUDIO-ALLOC %d", p.feed_allocs)
		fmt.sbprintf(&sb, " | %.2f/%.2f cam(%.2f,%.2f)", r.cam_jerk, r.ball_jerk, r.cam_step.x, r.cam_step.y)
		if r.frames > 1 do fmt.sbprintf(&sb, " x%df", r.frames)
		chunk := "-"
		if s.level.n > 0 && r.chunk >= 0 do chunk = CHUNKS[s.level.placed[r.chunk].chunk].name
		fmt.sbprintf(&sb, " | %s %s (%.1f,%.1f) v(%.1f,%.1f) x%.2f", zone_short(r.zone), chunk, r.pos.x, r.pos.y, r.vel.x, r.vel.y, r.scale)
		fmt.sbprintf(&sb, " | %s | %s", string(r.action[:r.action_n]), string(r.input[:r.input_n]))
		fmt.sbprintln(&sb)
	}
	return strings.to_string(sb)
}

// LAG: the report to the clipboard (the app takes it: take_clipboard).
hitch_copy :: proc(s: ^State) {
	delete(s.tune.clipboard)
	s.tune.clipboard = hitch_report(s)
	note_input(s, "debug: hitch report copied (%d hitches)", s.hitch.total)
}

// The overlay's count: "lag 3/5" = slow frames / all hitches.
hitch_note :: proc(s: ^State) -> string {
	m := &s.hitch.mem
	if m.now > 0 do return fmt.tprintf("  lag %d/%d  mem %.0f", s.hitch.counts[.Slow], s.hitch.total, m.now)
	return fmt.tprintf("  lag %d/%d", s.hitch.counts[.Slow], s.hitch.total)
}
