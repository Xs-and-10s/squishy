package game

import "core:fmt"
import "core:log"
import "core:strings"

import sdl "vendor:sdl3"

import "../gestures"

/*
The live tuning panel (movement constants pass). It's a debug overlay
button, TUN, that opens a panel over the top of the screen. The panel
has pages of movement numbers, each with − and + buttons (hold one to
repeat), and the change takes effect at once, so you can nudge a value and
feel it straight away. Changed values show yellow.

Under the page title, the numbers those values produce: jump heights in u,
a full jump's length at top speed, and the time to reach speed. These come
from real runs of the game's own physics on a flat floor, so apex hang,
fall gravity and the rest are all in them.

COPY puts every changed value on the clipboard as tuning.json5 lines (it's
also logged), ready to paste into a message. RESET puts the page back to
its defaults. Nothing is saved: a relaunch starts from tuning.json5.
*/

Tune_Param :: struct {
	name:   string,
	offset: uintptr, // into Tuning
	step:   f32,
	min:    f32,
	is_feel: bool, // a feel target (feel.odin), not a raw value...
	feel:   Feel,  // ...this one
}

Tune_Page :: struct {
	name:   string,
	params: []Tune_Param,
}

@(private = "file")
B :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "ball." + f, offset = offset_of(Tuning, ball) + offset_of_by_string(Ball_Tuning, f), step = step, min = mn}
}
@(private = "file")
K :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "kick." + f, offset = offset_of(Tuning, kick) + offset_of_by_string(Kick_Tuning, f), step = step, min = mn}
}
@(private = "file")
A :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "assist." + f, offset = offset_of(Tuning, assist) + offset_of_by_string(Assist_Tuning, f), step = step, min = mn}
}
@(private = "file")
D :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "disc." + f, offset = offset_of(Tuning, disc) + offset_of_by_string(Disc_Tuning, f), step = step, min = mn}
}

@(private = "file")
G :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "gestures." + f, offset = offset_of(Tuning, gestures) + offset_of_by_string(gestures.Config, f), step = step, min = mn}
}

@(private = "file")
J :: proc($f: string, step: f32, mn: f32 = 0) -> Tune_Param {
	return {name = "juice." + f, offset = offset_of(Tuning, juice) + offset_of_by_string(Juice_Tuning, f), step = step, min = mn}
}

tune_pages :: proc() -> []Tune_Page {
	@(static) pages: [11]Tune_Page
	@(static) feel: [len(Feel)]Tune_Param
	@(static) built: bool
	if built do return pages[:]
	built = true
	@(static) run: [10]Tune_Param
	@(static) jump: [10]Tune_Param
	@(static) fall: [7]Tune_Param
	@(static) air: [6]Tune_Param
	@(static) walls: [8]Tune_Param
	@(static) hang: [11]Tune_Param
	@(static) other: [10]Tune_Param
	@(static) juice: [40]Tune_Param
	@(static) duck: [7]Tune_Param
	@(static) spread: [5]Tune_Param
	run = {
		B("roll_accel", 1), B("roll_max", 0.5), B("run_accel", 0.25), B("run_max", 0.5),
		B("critical_speed", 0.5), B("brake", 5), B("skid", 0.1), B("ground_friction", 2),
		K("coast", 0.05), B("fence_min_speed", 0.5),
	}
	jump = {
		K("ground_speed", 0.5), K("full_jump_speed", 0.5), K("full_jump_in", 0.05, 0.1),
		K("jump_grow_time", 0.02), B("critical_jump", 0.05), K("super_jump", 0.5),
		K("double_jump_speed", 0.5), K("double_jump_side", 0.5), K("coyote", 0.02), A("jump_buffer", 0.02),
	}
	fall = {
		B("gravity", 1, 1), B("fall_gravity", 0.05, 0.1), B("max_fall", 1, 1),
		A("apex_band", 0.5), A("apex_gravity", 0.05), A("corner_nudge", 0.05), A("ledge_pop", 0.05),
	}
	air = {
		B("air_accel", 2), B("air_brake", 5), B("air_max", 0.5), B("air_drag", 0.05),
		B("wall_slide", 0.25), B("bounce", 0.05),
	}
	walls = {
		K("samewall_up", 0.5), K("samewall_in", 0.5), K("oppo_up", 0.5), K("oppo_out", 0.5),
		K("wall_bounce", 0.5), K("wall_stick", 0.02), K("wall_coyote", 0.02), K("ceiling_speed", 0.5),
	}
	hang = {
		K("hang_time", 0.05, 0.1), K("hang_scale", 0.02, 0.02), K("hang_wait", 0.01),
		K("hang_burst_time", 0.01), K("hang_high", 1), K("hang_high_carry", 0.5),
		K("hang_oblique", 1), K("hang_oblique_carry", 0.5), K("hang_dash", 1), K("hang_dash_carry", 0.5),
		K("thump_speed", 1),
	}
	other = {
		K("dash_speed", 0.5), K("dash_time", 0.02), K("dash_charge", 0.02), K("attack_pop", 0.5),
		K("enemy_pop", 0.5), D("lift", 0.05), D("normal_drag", 0.5), D("plane_drag", 0.05),
		D("max_speed", 1), D("air_control", 0.5),
	}
	spread = {
		G("spread_pt", 2, 0), G("spread_start_pt", 1, 2), G("spread_each_pt", 1, 0), G("spread_window", 0.02, 0.02), G("spread_flat_deg", 2.5, 0),
	}
	juice = {
		J("stop", 0.01), J("stop_kill", 0.01), J("stop_hurt", 0.01), J("slow", 0.02), J("slow_scale", 0.05, 0.05),
		J("shake_hit", 0.02), J("shake_kill", 0.02), J("shake_hurt", 0.02), J("shake_thump", 0.02), J("shake_hazard", 0.02),
		J("shake_time", 0.05, 0.05), J("shake_hz", 2, 2), J("flash", 0.05), J("flash_time", 0.01, 0.01),
		J("squash", 0.01), J("squash_time", 0.02, 0.02), J("ring", 0.2), J("ring_time", 0.02, 0.02),
		J("bits", 1), J("pop_bits", 1), J("corpse_flat", 0.02, 0.01), J("fish_float", 0.1), J("bubbles", 0.25), J("zap", 0.05),
		J("kick_into", 0.1), J("kick_star", 0.02), J("kick_star_time", 0.02, 0.02), J("trail_speed", 0.5), J("trail", 1), J("trail_gap", 0.005, 0.01),
		J("goal_slow", 0.1), J("goal_slow_scale", 0.05, 0.05), J("glint", 0.25), J("splash", 1), J("water_wave", 0.5),
		J("skid_dust", 1), J("skid_dust_time", 0.05, 0.05), J("skid_slow", 0.02), J("skid_slow_scale", 0.05, 0.05), J("skid_slow_speed", 0.5),
	}
	duck = {
		G("drag_pt", 2, 4), G("drag_time", 0.02, 0.05), G("drag_deg", 5, 5), G("drag_up_pt", 2, 4),
		G("drag_up_time", 0.05, 0.1), D("duck_friction", 0.5), D("duck_radius", 0.05, 0.3),
	}
	for f in Feel do feel[f] = {name = FEEL_NAMES[f], step = FEEL_STEPS[f], is_feel = true, feel = f}
	pages = {
		{"FEEL", feel[:]},
		{"RUN", run[:]}, {"JUMP", jump[:]}, {"GRAVITY", fall[:]}, {"AIR", air[:]},
		{"WALLS", walls[:]}, {"HANG TAP", hang[:]}, {"DASH + DISC", other[:]},
		{"DUCK", duck[:]}, {"SPREAD", spread[:]}, {"JUICE", juice[:]},
	}
	return pages[:]
}

// The pages as shown: TUNE_ROWS rows at a time (a long page is split, "HANG
// TAP 2/2").
Tune_View :: struct {
	page:  int,
	first: int, // its first row
	part, parts: int,
}

tune_views :: proc() -> []Tune_View {
	@(static) views: [32]Tune_View
	@(static) n: int
	if n > 0 do return views[:n]
	for page, i in tune_pages() {
		parts := (len(page.params) + TUNE_ROWS - 1) / TUNE_ROWS
		for part in 0 ..< parts {
			views[n] = {i, part * TUNE_ROWS, part + 1, parts}
			n += 1
		}
	}
	return views[:n]
}

tune_value :: proc(t: ^Tuning, p: Tune_Param) -> ^f32 {
	return (^f32)(uintptr(t) + p.offset)
}

Tune_Button :: enum u8 {
	None,
	Prev,
	Next,
	Minus,
	Plus,
	Copy,
	Reset,
	AB,     // A/B mode on / off
	Close,
	Flip,   // A/B: switch to the other one
	Keep_A, // A/B: this one's better
	Keep_B,
}

Tune :: struct {
	open:     bool,
	view:     int, // which tune_views() is shown
	finger:   u64, // the finger on a panel button...
	held:     Tune_Button, // ...this one...
	held_row: int,
	held_t:   f32, // ...for this long (repeats after a moment)
	dirty_t:  f32, // > 0: values changed; predict again when it runs out
	predict:  [2]string, // what the values give (tune_predict)
	feel_now: [Feel]f32, // ...and every feel, measured
	clipboard: string,   // COPY's text, for the app to put on the clipboard (take_clipboard)
	ab:       AB_Test,   // A/B mode (ab.odin)
}

// COPY's text, once.
take_clipboard :: proc(s: ^State) -> string {
	c := s.tune.clipboard
	s.tune.clipboard = ""
	return c
}

TUNE_ROW_PT :: 40
TUNE_ROWS :: 7
TUNE_BTN_PT :: 52

// The panel, in pt: the top of the screen, under the debug buttons, so
// Squishy and the play area below stay in view (and playable).
// Held sideways (landscape) it takes the left half, rows squeezed to fit.
tune_rect :: proc(s: ^State) -> Rect {
	w, h := s.screen.x / s.px_per_pt, s.screen.y / s.px_per_pt
	if w > h {
		top: f32 = 40
		return {s.safe[0] + 6, top, max((w - s.safe[0] - s.safe[2]) * 0.42, 360), h - top - s.safe[3] - 6}
	}
	return {s.safe[0] + 6, 78, w - s.safe[0] - s.safe[2] - 12, f32(TUNE_ROWS + 3) * TUNE_ROW_PT}
}

// A row's height (pt).
tune_row :: proc(s: ^State) -> f32 {
	return tune_rect(s).h / f32(TUNE_ROWS + 3)
}

// What's under p (pt): a button and, for − / +, its row.
tune_hit :: proc(s: ^State, p: Vec2) -> (Tune_Button, int) {
	r := tune_rect(s)
	if !in_rect(r, p) do return .None, -1
	row := int((p.y - r.y) / tune_row(s))
	x := p.x - r.x
	switch {
	case row == 0:
		if x < TUNE_BTN_PT do return .Prev, -1
		if x > r.w - TUNE_BTN_PT do return .Next, -1
	case s.tune.ab.on && row >= 2 && row < 2 + TUNE_ROWS:
		// A/B: rows 4-5 flip, rows 7-8 keep A | keep B.
		if row == 4 || row == 5 do return .Flip, -1
		if row == 7 || row == 8 do return x < r.w * 0.5 ? .Keep_A : .Keep_B, -1
	case row >= 2 && row < 2 + TUNE_ROWS:
		i := tune_views()[s.tune.view].first + row - 2
		if x > r.w - TUNE_BTN_PT do return .Plus, i
		if x > r.w - 2 * TUNE_BTN_PT do return .Minus, i
	case row == 2 + TUNE_ROWS:
		quarter := r.w / 4
		if x < quarter do return .Copy, -1
		if x < 2 * quarter do return .Reset, -1
		if x < 3 * quarter do return .AB, -1
		return .Close, -1
	}
	return .None, -1
}

// A touch for the panel (pt). True if the panel takes it (the game never
// sees it).
tune_touch :: proc(s: ^State, e: Touch_Event) -> bool {
	tu := &s.tune
	if !tu.open do return false
	if e.id == tu.finger && tu.finger != 0 {
		if e.phase == .Up || e.phase == .Cancel do tu.finger, tu.held = 0, .None
		return true
	}
	if e.phase != .Down || !in_rect(tune_rect(s), e.pos) do return false
	btn, row := tune_hit(s, e.pos)
	tu.finger, tu.held, tu.held_row, tu.held_t = e.id, btn, row, 0
	tune_press(s, btn, row)
	return true
}

tune_press :: proc(s: ^State, btn: Tune_Button, row: int) {
	tu := &s.tune
	views := tune_views()
	page := tune_pages()[views[tu.view].page]
	switch btn {
	case .None:
	case .AB:
		if tu.ab.on do ab_stop(s)
		else do ab_start(s)
	case .Flip:
		ab_flip(s)
	case .Keep_A, .Keep_B:
		ab_keep(s, btn == .Keep_B)
	case .Prev, .Next:
		if tu.ab.on do return
		n := len(views)
		tu.view = (tu.view + (btn == .Next ? 1 : n - 1)) % n
	case .Minus, .Plus:
		if tu.ab.on do return
		if row < 0 || row >= len(page.params) do return
		p := page.params[row]
		if p.is_feel {
			// Solve the constants behind it (feel.odin). Taps only: a solve
			// takes a moment, so holding doesn't repeat.
			if tu.held_t > 0 do return
			cur := tu.feel_now[p.feel]
			feel_set(&s.tuning, p.feel, max(round_to(cur + (btn == .Plus ? p.step : -p.step), p.step), p.step))
			tune_predict(s)
			note_input(s, "tune: %s %g", p.name, tu.feel_now[p.feel])
			return
		}
		v := tune_value(&s.tuning, p)
		v^ = max(round_to(v^ + (btn == .Plus ? p.step : -p.step), p.step), p.min)
		tu.dirty_t = 0.15
	case .Copy:
		out := tune_changes(s)
		delete(tu.clipboard)
		tu.clipboard = strings.clone(out) // (the app puts it on the clipboard)
		log.infof("tuning changes:\n%s", out)
		note_input(s, "tune: copied %d change(s)", strings.count(out, "\n"))
	case .Reset:
		if tu.ab.on do return
		def := DEFAULT_TUNING
		if page.name == "FEEL" {
			// Every constant a feel is solved through.
			for pg in tune_pages() do for p in pg.params do if !p.is_feel && feel_solved(p.name) do tune_value(&s.tuning, p)^ = tune_value(&def, p)^
		}
		for p in page.params do if !p.is_feel do tune_value(&s.tuning, p)^ = tune_value(&def, p)^
		tu.dirty_t = 0.01
		note_input(s, "tune: %s reset", page.name)
	case .Close:
		if tu.ab.on do ab_stop(s)
		tu.open = false
		tu.finger, tu.held = 0, .None
	}
}

@(private = "file")
round_to :: proc(v, step: f32) -> f32 {
	if step <= 0 do return v
	n := v / step
	return f32(int(n + (n >= 0 ? 0.5 : -0.5))) * step
}

// Every changed value, as tuning.json5 lines.
tune_changes :: proc(s: ^State) -> string {
	def := DEFAULT_TUNING
	sb := strings.builder_make(context.temp_allocator)
	for page in tune_pages() do for p in page.params {
		if p.is_feel do continue
		v, d := tune_value(&s.tuning, p)^, tune_value(&def, p)^
		if abs(v - d) < 1e-5 do continue
		fmt.sbprintfln(&sb, "%s: %g, // was %g", p.name, v, d)
	}
	return strings.to_string(sb)
}

// Each frame (real time): held buttons repeat; changed values are predicted
// again once they settle.
tune_tick :: proc(s: ^State, dt: f32) {
	tu := &s.tune
	if tu.held == .Minus || tu.held == .Plus {
		before := tu.held_t
		tu.held_t += dt
		// After 0.4 s, 12 steps a second.
		if tu.held_t > 0.4 && int((tu.held_t - 0.4) * 12) != int(max(before - 0.4, -1) * 12) do tune_press(s, tu.held, tu.held_row)
	}
	if tu.dirty_t > 0 {
		tu.dirty_t -= dt
		if tu.dirty_t <= 0 do tune_predict(s)
	}
	if tu.open && tu.predict[0] == "" do tune_predict(s)
}

// What the values give, from runs of the real physics on a flat floor.
tune_predict :: proc(s: ^State) {
	t := s.tuning
	kt, bt := t.kick, t.ball
	rise :: proc(t: Tuning, vy, vx: f32, hold: f32 = 0) -> (r, dist: f32) {
		f := flat_state(t)
		defer free(f)
		f.ball.vel, f.ball.grounded = {vx, -vy}, false
		f.key_move = hold
		y0, x0 := f.ball.pos.y, f.ball.pos.x
		for i in 0 ..< 1200 {
			tick(f, 1.0 / f32(t.sim_hz))
			r = max(r, y0 - f.ball.pos.y)
			if i > 5 && f.ball.grounded do break
		}
		return r, f.ball.pos.x - x0
	}
	flick, _ := rise(t, kt.ground_speed, 0)
	full, _ := rise(t, kt.full_jump_speed, 0)
	_, run_len := rise(t, kt.full_jump_speed, bt.run_max, 1)
	crit, _ := rise(t, kt.full_jump_speed * bt.critical_jump, bt.run_max, 1)
	super, _ := rise(t, kt.super_jump, 0)
	dbl, _ := rise(t, kt.double_jump_speed, 0)
	// The Hang Tap's N jump, from rest in the air.
	hang_n: f32
	{
		f := flat_state(t)
		defer free(f)
		f.ball.pos, f.ball.grounded = {0, 18}, false
		tick(f, 1.0 / f32(t.sim_hz))
		start_hang(f)
		hang_move(f, {0, -1})
		y0 := f.ball.pos.y
		for _ in 0 ..< 1200 {
			tick(f, 1.0 / f32(t.sim_hz))
			hang_n = max(hang_n, y0 - f.ball.pos.y)
			if f.ball.vel.y > 0 do break
		}
	}
	// Rolling up to speed.
	t_roll, t_run: f32 = -1, -1
	{
		f := flat_state(t)
		defer free(f)
		f.key_move = 1
		tt: f32
		for _ in 0 ..< t.sim_hz * 6 {
			tick(f, 1.0 / f32(t.sim_hz))
			tt += 1.0 / f32(t.sim_hz)
			if t_roll < 0 && f.ball.vel.x >= bt.roll_max - 0.05 do t_roll = tt
			if f.ball.vel.x >= bt.run_max - 0.05 {t_run = tt; break}
		}
	}
	for f in Feel do s.tune.feel_now[f] = feel_measure(s.tuning, f)
	delete(s.tune.predict[0])
	delete(s.tune.predict[1])
	s.tune.predict[0] = fmt.aprintf("flick %.1f full %.1f crit %.1f super %.1f dbl %.1f hang %.1f u", flick, full, crit, super, dbl, hang_n)
	s.tune.predict[1] = fmt.aprintf("top-speed full jump %.1f u; to %g u/s %.2fs, to %g %.2fs", run_len, bt.roll_max, t_roll, bt.run_max, t_run)
}

// A copy of the game with only a long, flat floor (for tune_predict).
flat_state :: proc(t: Tuning) -> ^State {
	f := new(State)
	f.tuning = t
	f.tuning.sounds, f.tuning.haptics = false, false
	f.px_per_pt = 1
	r := &f.room
	r.lo, r.size = {-400, -40}, {800, 72}
	r.solids[0] = {-400, 30, 800, 2}
	r.solid_n = 1
	refresh_live(r)
	f.ball = {pos = {0, 30 - t.ball.radius - 0.001}, grounded = true, shock_fx = -1}
	return f
}

draw_tune :: proc(r: ^sdl.Renderer, s: ^State) {
	tu := &s.tune
	if !tu.open do return
	pt := s.px_per_pt
	q := tune_rect(s)
	o := Vec2{q.x, q.y} * pt
	w := q.w * pt
	row := tune_row(s) * pt
	btn := f32(TUNE_BTN_PT) * pt
	fill_rect(r, o, {w, q.h * pt}, {0.03, 0.04, 0.08, 0.86})
	cw := f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE) * text_scale(s)
	mid := (row - cw) * 0.5
	views := tune_views()
	view := views[tu.view]
	page := tune_pages()[view.page]
	// Title row: ‹ PAGE (n/N) ›
	if !tu.ab.on {
		fill_rect(r, o, {btn, row}, {1, 1, 1, 0.1})
		fill_rect(r, o + {w - btn, 0}, {btn, row}, {1, 1, 1, 0.1})
		text(r, s, o.x + (btn - cw) * 0.5, o.y + mid, "<", {1, 1, 1, 0.9})
		text(r, s, o.x + w - btn + (btn - cw) * 0.5, o.y + mid, ">", {1, 1, 1, 0.9})
	}
	title := tu.ab.on ? fmt.ctprintf("A/B  pick %d", tu.ab.picks + 1) : view.parts > 1 ? fmt.ctprintf("%s %d/%d", page.name, view.part, view.parts) : fmt.ctprintf("%s", page.name)
	text(r, s, o.x + (w - f32(len(title)) * cw) * 0.5, o.y + mid, title, {0.6, 0.85, 1, 1})
	// What the values give (smaller).
	small := max(text_scale(s) * 0.6, 1)
	for line, i in tu.predict do if !tu.ab.on { // (A/B is blind: no numbers)
		sdl.SetRenderScale(r, small, small)
		set_color(r, {1, 0.95, 0.7, 0.85})
		sdl.RenderDebugText(r, (o.x + 8 * pt) / small, (o.y + row + 6 * pt + f32(i) * 13 * pt) / small, strings.clone_to_cstring(line, context.temp_allocator))
		sdl.SetRenderScale(r, 1, 1)
	}
	if tu.ab.on {
		draw_ab(r, s, o, w, row, cw)
	} else {
		draw_tune_rows(r, s, o, w, row, btn, cw, mid, view, page)
	}
	// Footer: COPY RESET A/B CLOSE.
	y := o.y + f32(TUNE_ROWS + 2) * row
	labels := [4]cstring{"COPY", "RESET", tu.ab.on ? "END" : "A/B", "CLOSE"}
	quarter := w / 4
	for l, i in labels {
		x := o.x + f32(i) * quarter
		fill_rect(r, {x + 3 * pt, y + 3 * pt}, {quarter - 6 * pt, row - 6 * pt}, {1, 1, 1, i == 2 && tu.ab.on ? 0.3 : 0.12})
		text(r, s, x + (quarter - f32(len(l)) * cw) * 0.5, y + mid, l, {1, 1, 1, 0.9})
	}
}

draw_tune_rows :: proc(r: ^sdl.Renderer, s: ^State, o: Vec2, w, row, btn, cw, mid: f32, view: Tune_View, page: Tune_Page) {
	tu := &s.tune
	pt := s.px_per_pt
	// The rows.
	def := DEFAULT_TUNING
	for i in 0 ..< TUNE_ROWS {
		pi := view.first + i
		if pi >= len(page.params) do break
		p := page.params[pi]
		y := o.y + f32(i + 2) * row
		if i % 2 == 0 do fill_rect(r, {o.x, y}, {w, row}, {1, 1, 1, 0.03})
		v, d: f32
		if p.is_feel {
			v, d = tu.feel_now[p.feel], feel_default(p.feel)
		} else {
			v, d = tune_value(&s.tuning, p)^, tune_value(&def, p)^
		}
		changed := abs(v - d) > (p.is_feel ? p.step * 0.5 : 1e-5)
		short := p.name[strings.index_byte(p.name, '.') + 1:]
		col: [4]f32 = changed ? {1, 0.85, 0.3, 1} : {1, 1, 1, 0.85}
		if p.is_feel do text(r, s, o.x + 8 * pt, y + mid, fmt.ctprintf("%-16s %.2f %s", short, v, FEEL_UNITS[p.feel]), col)
		else do text(r, s, o.x + 8 * pt, y + mid, fmt.ctprintf("%-18s %g", short, v), col)
		for b in 0 ..< 2 {
			bx := o.x + w - f32(2 - b) * btn
			held := tu.held == (b == 0 ? .Minus : .Plus) && tu.held_row == pi
			fill_rect(r, {bx + 3 * pt, y + 3 * pt}, {btn - 6 * pt, row - 6 * pt}, {1, 1, 1, held ? 0.3 : 0.12})
			text(r, s, bx + (btn - cw) * 0.5, y + mid, b == 0 ? "-" : "+", {1, 1, 1, 0.9})
		}
	}
}
