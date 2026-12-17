/*
The color pass (Mark, 2026-12-13: a tester found the slice drab). The
zones' palettes live in zones.odin (zone_look); this file draws what they
color:

- The backdrop: two layers of far scenery behind the rock, each scrolling
  slower than the world (parallax): Meadow hills and trees, Cliffs mesas,
  Lake mountains and pines, the Storm works' skyline with lit windows. Puffy
  clouds over the Meadow and the Cliffs.
- The rock: strata and specks (fixed in the world, so they scroll with it),
  a shadow under the top edge, and grass (or moss) tufts on top.
- Light (Mark chose "colors + glow", 2026-12-13): a light map, cleared to
  the zone's ambient and lit by what glows (Squishy, a Shock, the crystals,
  checkpoints, the goal, Nibblies, switches), multiplied over the scene.
  The Storm works are dark (lightning lights them all for a moment), and
  the lake darkens with depth. In full daylight with no water in view
  it's skipped. look.lights turns it off (LIT debug button).

Shadows (line of sight) are for later, once the colors settle.
*/
package game

import "core:c"
import "core:math"
import sdl "vendor:sdl3"

// Backdrop --------------------------------------------------------------------

BACK_FAR :: 0.15 // how fast each layer scrolls, as a share of the world's
BACK_NEAR :: 0.35

// The height (u, up) of a zone's backdrop layer at layer x.
back_height :: proc(z: Zone, near: bool, x: f32) -> f32 {
	hash :: proc(n: int, salt: int) -> f32 {return spark_rand(n * 7 + salt)}
	cell :: proc(x, w: f32) -> (i: int, f: f32) {
		q := x / w
		fl := math.floor(q)
		return int(fl), q - fl
	}
	switch z {
	case .Meadow:
		if !near do return 4 + 2.2 * math.sin(x * 0.07) + 1.3 * math.sin(x * 0.19 + 1)
		h := 1.5 + 1.2 * math.sin(x * 0.11 + 2) + 0.5 * math.sin(x * 0.31)
		// Round trees, here and there.
		i, f := cell(x, 5)
		if hash(i, 11) < 0.55 {
			cx := 0.3 + 0.4 * hash(i, 12)
			d := (f - cx) * 5
			rad := 1.0 + 0.5 * hash(i, 13)
			if abs(d) < rad do h += 1.6 + math.sqrt(rad * rad - d * d)
			else if abs(d) < 0.15 + rad * 0.2 do h += 1.6
		}
		return h
	case .Cliffs:
		// Mesas: flat tops, steep sides.
		w: f32 = near ? 6 : 10
		i, f := cell(x, w)
		lo: f32 = near ? 1 : 3
		hi: f32 = near ? 5 : 9
		a := lo + (hi - lo) * hash(i, near ? 21 : 22)
		b := lo + (hi - lo) * hash(i + 1, near ? 21 : 22)
		edge: f32 = 0.85
		if f > edge do a += (b - a) * (f - edge) / (1 - edge)
		return math.floor(a * 2) / 2
	case .Lake:
		if !near {
			i, f := cell(x, 14)
			peak := 2.5 + 3.5 * hash(i, 31)
			m := 1 - abs(f - 0.5) * 2 // a peak in each cell
			return 2.5 + peak * m
		}
		// Pines along the shore.
		i, f := cell(x, 1.4)
		tall := 2 + 2.2 * hash(i, 32)
		return 0.8 + tall * max(1 - abs(f - 0.5) * 2.4, 0)
	case .Storm:
		if !near {
			i, _ := cell(x, 3)
			return 3 + 7 * hash(i, 41)
		}
		// Towers with chimneys.
		i, f := cell(x, 7)
		h := 2 + 4 * hash(i, 42)
		if f > 0.55 && f < 0.65 do h += 3 + 2 * hash(i, 43)
		if f > 0.9 do h = 1
		return h
	case .Any:
	}
	return 0
}

// The middle height (y) of a zone's chunks: its backdrop's horizon sits by
// it, so climbing through a zone the scenery drops away a little.
zone_mid_y :: proc(s: ^State, z: Zone) -> f32 {
	lv := &s.level
	sum, n: f32
	for p in lv.placed[:lv.n] do if CHUNKS[p.chunk].zone == z {
		sum += p.y
		n += 1
	}
	return n > 0 ? sum / n : 0
}

draw_backdrop :: proc(r: ^sdl.Renderer, s: ^State, zl: Zone_Look) {
	if s.run.stage || !s.level.on do return
	k := px_per_u(s)
	w, h := s.screen.x, s.screen.y
	step := max(s.pixel.block, 2) // px per column
	for z in ([]Zone{.Meadow, .Cliffs, .Lake, .Storm}) {
		a := zone_weight(s, z)
		if a <= 0 do continue
		mid := zone_mid_y(s, z)
		if z == .Meadow || z == .Cliffs do draw_clouds(r, s, a)
		// The Lake: the forest above the water line, a kelp and coral reef
		// below it (Mark: pines underwater looked odd).
		clip := h
		if z == .Lake {
			if top, bed, ok := lake_at(s, s.camera.x); ok {
				clip = clamp(world_to_px(s, {0, top}).y, 0, h)
				draw_reef(r, s, a, clip, bed)
			}
		}
		for near in ([]bool{false, true}) {
			par: f32 = near ? BACK_NEAR : BACK_FAR
			col := near ? zl.near : zl.far
			col.a = a
			// The horizon: a little below the middle of the screen, moving
			// with the camera's height at a fraction of the world's speed.
			base := h * (near ? 0.86 : 0.72) + (mid - s.camera.y) * par * 0.5 * k
			for sx := f32(0); sx < w; sx += step {
				lx := s.camera.x * par + (sx - w * 0.5) / k
				top := base - back_height(z, near, lx) * k
				if top < clip do fill_rect(r, {sx, top}, {step, clip - top}, col)
			}
			// The Storm works' far windows, lit (some flicker).
			if z == .Storm && !near do draw_windows(r, s, base, par, a)
		}
	}
}

// The lake's surface and bed (world y) at x, if there's lake there.
lake_at :: proc(s: ^State, x: f32) -> (top, bed: f32, ok: bool) {
	top, bed = 1e9, -1e9
	for wr in s.room.waters[:s.room.water_n] {
		if x < wr.x - 20 || x > wr.x + wr.w + 20 do continue // (and a little past its ends: the reef runs on behind the shore)
		top = min(top, wr.y)
		bed = max(bed, wr.y + wr.h)
		ok = true
	}
	return
}

// Under the lake's surface (screen y clip): far kelp, then near seaweed
// swaying among coral, on the bed.
REEF_PAR :: 0.35

draw_reef :: proc(r: ^sdl.Renderer, s: ^State, a, clip: f32, bed: f32) {
	k := px_per_u(s)
	w, h := s.screen.x, s.screen.y
	if clip >= h do return
	t := f32(s.world_time)
	step := max(s.pixel.block, 2)
	// The bed, seen from the side a way off: it sits where the real bed is,
	// a little up (parallax).
	floor := world_to_px(s, {0, bed}).y - 1.5 * k + (bed - s.camera.y) * k * -0.25
	// Far: a dim ridge of rock and kelp (a silhouette).
	far := [4]f32{0.10, 0.34, 0.38, a}
	for sx := f32(0); sx < w; sx += step {
		lx := s.camera.x * 0.15 + (sx - w * 0.5) / k
		ht := 1.5 + 1.2 * math.sin(lx * 0.13) + 0.8 * math.sin(lx * 0.37 + 1)
		q := lx / 1.1
		i := int(math.floor(q))
		sway := 0.15 * math.sin(t * 0.8 + f32(i)) // (the strand leans a little, back and forth)
		if spark_rand(i * 7 + 51) < 0.6 && abs(q - math.floor(q) - 0.5 - sway) < 0.16 do ht += 2 + 5 * spark_rand(i * 7 + 52) // (kelp)
		top := max(floor + 1 * k - ht * k, clip)
		if top < h do fill_rect(r, {sx, top}, {step, h - top + 1}, far)
	}
	// Near: seaweed strands (each a stack of short pieces leaning with the
	// sway) and coral clumps, along the bed.
	x0 := s.camera.x * REEF_PAR - w * 0.5 / k
	weed := [4]f32{0.22, 0.60, 0.36, a}
	weed_dark := [4]f32{0.14, 0.46, 0.30, a}
	coral := [3][4]f32{{1.0, 0.58, 0.48, a}, {0.98, 0.42, 0.46, a}, {1.0, 0.74, 0.52, a}}
	base := floor + 1.8 * k
	for i := int(math.floor(x0 / 0.7)); f32(i) * 0.7 < x0 + w / k + 1; i += 1 {
		lx := f32(i) * 0.7 + 0.3 * spark_rand(i * 5 + 61)
		sx := (lx - s.camera.x * REEF_PAR) * k + w * 0.5
		kind := spark_rand(i * 5 + 62)
		if kind < 0.55 {
			// Seaweed: up to 6 u, swaying more the higher up.
			tall := 2 + 4 * spark_rand(i * 5 + 63)
			col := spark_rand(i * 5 + 64) < 0.5 ? weed : weed_dark
			seg := f32(0.5)
			for y := f32(0); y < tall; y += seg {
				sway := math.sin(t * 1.3 + f32(i) + y * 0.6) * y * 0.12
				p := Vec2{sx + sway * k, base - (y + seg) * k}
				if p.y + seg * k < clip do continue
				fill_rect(r, {p.x, max(p.y, clip)}, {0.28 * k, p.y + seg * k - max(p.y, clip)}, col)
			}
		} else if kind < 0.8 {
			// Coral: a clump of round lobes.
			col := coral[int(spark_rand(i * 5 + 65) * 2.99)]
			big := 0.5 + 0.5 * spark_rand(i * 5 + 66)
			for j in 0 ..< 4 {
				dx := (spark_rand(i * 5 + 67 + j) - 0.5) * 1.2
				dy := 0.3 + spark_rand(i * 5 + 71 + j) * 1.2 * big
				c := Vec2{sx + dx * k, base - dy * k}
				if c.y < clip do continue
				disc_fill(r, c, (0.28 + 0.2 * big) * k, col)
			}
			fill_rect(r, {sx - 0.5 * k, base - 0.3 * k}, {1.0 * k, 0.4 * k}, col)
		}
	}
	// The bed's sand in front of it all.
	if base < h do fill_rect(r, {0, max(base, clip)}, {w, h - max(base, clip) + 1}, {0.62, 0.62, 0.48, a})
}

draw_windows :: proc(r: ^sdl.Renderer, s: ^State, base, par, a: f32) {
	k := px_per_u(s)
	w := s.screen.x
	x0 := s.camera.x * par - w * 0.5 / k
	t := f32(s.world_time)
	for i := int(math.floor(x0 / 3)); f32(i) * 3 < x0 + w / k; i += 1 {
		bh := 3 + 7 * spark_rand(i * 7 + 41) // (back_height's building)
		for row in 0 ..< int(bh / 1.2) {
			for col in 0 ..< 2 {
				n := i * 131 + row * 7 + col
				if spark_rand(n + 900) > 0.35 do continue
				on := spark_rand(n + 901 + int(t * 0.5) * (spark_rand(n) < 0.15 ? 1 : 0)) > 0.2
				if !on do continue
				lx := f32(i) * 3 + 0.6 + f32(col) * 1.1
				p := Vec2{(lx - s.camera.x * par) * k + w * 0.5, base - (0.9 + f32(row) * 1.2) * k}
				fill_rect(r, p, {0.3 * k, 0.36 * k}, {1, 0.92, 0.5, a})
			}
		}
	}
}

// Clouds (Mark, 2026-12-17: the old ones, a few circles on a bar, looked
// poor up close): two layers, far ones small, pale and slow, near ones
// bigger. Each its own shape from a hash: a row of puffs, biggest in the
// middle, on a flat bottom, with a shaded underside (the puffs again, in
// the shade color, a little lower) and a bright rim on top.
draw_clouds :: proc(r: ^sdl.Renderer, s: ^State, a: f32) {
	k := px_per_u(s)
	w, h := s.screen.x, s.screen.y
	t := f32(s.world_time)
	for i in 0 ..< 9 {
		near := i >= 4 // (4 far, 5 near)
		seed := i * 37 + 700
		size := (near ? 3 + 1.6 * spark_rand(seed + 3) : 1.6 + 1 * spark_rand(seed + 3)) * k // its width
		par: f32 = near ? 0.1 : 0.05
		span := w + 10 * k
		// (Spread out along its layer, a little jitter: they don't pile up.)
		slot := near ? f32(i - 4) / 5 : f32(i) / 4
		x := (slot + 0.15 * spark_rand(seed)) * span - s.camera.x * par * k + t * k * (near ? 0.35 : 0.15) * (0.6 + 0.8 * spark_rand(seed + 1))
		x = math.mod(math.mod(x, span) + span, span) - 5 * k
		y := h * (near ? 0.24 + 0.12 * spark_rand(seed + 2) : 0.17 + 0.08 * spark_rand(seed + 2)) // (under the HUD)
		alpha := a * (near ? 0.95 : 0.6)
		lit := [4]f32{0.93, 0.95, 0.99, alpha}
		shade := near ? [4]f32{0.8, 0.86, 0.95, alpha} : [4]f32{0.82, 0.88, 0.97, alpha}
		rim := [4]f32{1, 1, 1, alpha}
		// The puffs: a row of n along the bottom, alternating big and
		// small, and a row of fewer on top of them (a cauliflower top),
		// the biggest in the middle.
		n := 4 + int(spark_rand(seed + 4) * 3)
		Puff :: struct {c: Vec2, r: f32}
		puffs: [12]Puff
		m := 0
		for j in 0 ..< n {
			f := (f32(j) + 0.5) / f32(n) // 0..1 across
			bell := math.sin(f * math.PI)
			rad := size * (0.1 + 0.08 * bell + 0.04 * spark_rand(seed + 10 + j)) * (j % 2 == 0 ? 1 : 0.8)
			px := x + (f - 0.5) * size * 0.88 + (spark_rand(seed + 20 + j) - 0.5) * size * 0.05
			puffs[m] = {{px, y - rad * 0.5}, rad}
			m += 1
		}
		for j in 0 ..< n - 2 {
			f := (f32(j) + 1) / f32(n - 1)
			bell := math.sin(f * math.PI)
			rad := size * (0.1 + 0.1 * bell + 0.04 * spark_rand(seed + 30 + j))
			px := x + (f - 0.5) * size * 0.7 + (spark_rand(seed + 40 + j) - 0.5) * size * 0.08
			puffs[m] = {{px, y - size * (0.12 + 0.1 * bell) - rad * 0.3}, rad}
			m += 1
		}
		n = m
		bottom := y + size * 0.06
		// The underside: puffs and the flat bottom, in shade.
		for p in puffs[:n] do disc_fill(r, p.c + {0, size * 0.05}, p.r, shade)
		fill_rect(r, {x - size * 0.48, y - size * 0.06}, {size * 0.96, bottom - y + size * 0.06}, shade)
		// The lit top: the same puffs a little smaller and higher.
		for p in puffs[:n] do disc_fill(r, p.c - {0, size * 0.04}, p.r * 0.86, lit)
		// A bright rim on the biggest puffs' tops (sunlit edge).
		for p in puffs[:n] do if p.r > size * 0.17 do disc_fill(r, p.c - {p.r * 0.25, p.r * 0.4}, p.r * 0.4, rim)
	}
}

// Rock ------------------------------------------------------------------------

// Strata, specks, a shadow under the top edge and tufts on top, for one
// solid (its plain fill and top edge are drawn first). Only what's on screen.
draw_rock_detail :: proc(r: ^sdl.Renderer, s: ^State, rect: Rect, zl: Zone_Look) {
	if s.run.stage || !s.level.on do return
	k := px_per_u(s)
	view_lo := s.camera - s.screen * 0.5 / k
	view_hi := s.camera + s.screen * 0.5 / k
	x0 := max(rect.x, view_lo.x - 1)
	x1 := min(rect.x + rect.w, view_hi.x + 1)
	y0 := max(rect.y, view_lo.y - 1)
	y1 := min(rect.y + rect.h, view_hi.y + 1)
	if x0 >= x1 || y0 >= y1 do return
	dark := zl.rock_dark
	// Strata: a band on some whole-u rows, a little wavy.
	for y := math.floor(y0); y < y1; y += 1 {
		row := int(y)
		if spark_rand(row * 13 + 5) > 0.32 do continue
		off := 0.3 * spark_rand(row * 13 + 6)
		by := y + off
		if by < rect.y + 0.5 || by + 0.25 > rect.y + rect.h do continue
		p := world_to_px(s, {x0, by})
		fill_rect(r, p, {(x1 - x0) * k, 0.22 * k}, dark)
	}
	// Specks: one in some 1 u cells.
	for y := math.floor(y0); y < y1; y += 1 do for x := math.floor(x0); x < x1; x += 1 {
		n := int(x) * 92821 + int(y) * 68917
		if spark_rand(n) > 0.28 do continue
		q := Vec2{x + 0.2 + 0.5 * spark_rand(n + 1), y + 0.2 + 0.5 * spark_rand(n + 2)}
		if q.x < rect.x || q.x + 0.25 > rect.x + rect.w || q.y < rect.y + 0.5 || q.y + 0.2 > rect.y + rect.h do continue
		fill_rect(r, world_to_px(s, q), {0.25 * k, 0.2 * k}, dark)
	}
	// Under the top edge: a shadow (the lit top's underside).
	if rect.y >= view_lo.y - 1 && rect.y <= view_hi.y + 1 {
		p := world_to_px(s, {x0, rect.y + 0.15})
		fill_rect(r, p, {(x1 - x0) * k, min(0.25, rect.h - 0.15) * k}, {dark.r, dark.g, dark.b, 0.8})
		// Tufts: little blades of the top's color, standing up.
		if zl.tufts > 0 do for x := math.floor(x0 * 2) / 2; x < x1; x += 0.5 {
			n := int(x * 2) * 7349
			if spark_rand(n) > 0.55 * zl.tufts do continue
			bx := x + 0.4 * spark_rand(n + 1)
			if bx < rect.x || bx + 0.14 > rect.x + rect.w do continue
			tall := 0.14 + 0.18 * spark_rand(n + 2)
			fill_rect(r, world_to_px(s, {bx, rect.y - tall}), {0.13 * k, tall * k}, zl.rock_top)
		}
	}
}

// Light -----------------------------------------------------------------------

Light_Target :: struct {
	tex:  ^sdl.Texture,
	w, h: c.int,
}

Light :: struct {
	pos: Vec2,       // world
	rad: f32,        // u
	col: [3]f32,     // added at its middle, fading to nothing at rad
}

MAX_LIGHTS :: 64

// The lights in view this frame.
gather_lights :: proc(s: ^State, out: ^[MAX_LIGHTS]Light) -> int {
	n := 0
	add :: proc(out: ^[MAX_LIGHTS]Light, n: ^int, l: Light) {
		if n^ >= MAX_LIGHTS do return
		out[n^] = l
		n^ += 1
	}
	k := px_per_u(s)
	half := s.screen * 0.5 / k + 8
	seen :: proc(s: ^State, p: Vec2, half: Vec2) -> bool {
		d := p - s.camera
		return abs(d.x) < half.x && abs(d.y) < half.y
	}
	b := &s.ball
	// Squishy: a soft blue glow, brighter in a Hang Tap.
	if !s.life.dying {
		g: f32 = b.hang_t > 0 ? 0.8 : 0.6
		add(out, &n, {b.pos, 6, {0.40 * g, 0.55 * g, 0.85 * g}})
	}
	// A Shock: a flash that fades.
	if b.shock_fx >= 0 && b.shock_fx < 0.6 && !s.life.dying {
		f := 1 - b.shock_fx / 0.6
		add(out, &n, {b.pos, 11, {1.0 * f, 0.95 * f, 0.55 * f}})
	}
	// Shock crystals: a warm glow, much brighter while a Shock charges.
	g := crystal_glow(s)
	for bk in s.room.blocks[:s.room.block_n] {
		if bk.gone do continue
		c := Vec2{bk.rect.x + bk.rect.w * 0.5, bk.rect.y + bk.rect.h * 0.5}
		if !seen(s, c, half) do continue
		#partial switch bk.kind {
		case .Crystal:
			i := 0.3 + 0.6 * g
			add(out, &n, {c, 2.5 + 2 * g, {1 * i, 0.9 * i, 0.45 * i}})
		case .Switch, .Button, .Plate, .Gate:
			add(out, &n, {c, 2.5, {0.3, 0.3, 0.36}})
		}
	}
	// Checkpoints: a green glow in their doorway.
	for cp in s.room.checkpoints[:s.room.checkpoint_n] {
		c := cp - {0, 1.2}
		if seen(s, c, half) do add(out, &n, {c, 4, {0.25, 0.6, 0.35}})
	}
	// The goal's Lollipops.
	if s.level.on && seen(s, s.level.goal, half) do add(out, &n, {s.level.goal - {0, 3}, 9, {0.7, 0.55, 0.35}})
	// Nibblies glow a little (anglers in the deep).
	for e in s.enemies {
		if !e.alive || !e.fish || !seen(s, e.pos, half) do continue
		add(out, &n, {e.pos, 2.8, {0.35, 0.5, 0.15}})
	}
	return n
}

// The ambient light here (rgb): the zone's, with lightning's flash.
ambient_now :: proc(s: ^State, zl: Zone_Look) -> [3]f32 {
	a := zl.ambient.rgb
	f := s.flash * s.flash
	return a + ([3]f32{1, 1, 1} - a) * f
}

// The light map, multiplied over the scene drawn so far. Called while the
// scene's target (pixel.odin) is current.
draw_lights :: proc(r: ^sdl.Renderer, s: ^State, zl: Zone_Look) {
	if !s.tuning.look.lights || s.run.stage || !s.level.on do return
	amb := ambient_now(s, zl)
	k := px_per_u(s)
	// Water in view (the deep goes dark)?
	wet := false
	for wr in s.room.waters[:s.room.water_n] {
		p := world_to_px(s, {wr.x, wr.y})
		if p.y < s.screen.y && p.x < s.screen.x && p.x + wr.w * k > 0 && p.y + wr.h * k > 0 do wet = true
	}
	if amb.r > 0.995 && amb.g > 0.995 && amb.b > 0.995 && !wet do return

	// The map: the same size as the scene's target.
	px := &s.pixel
	block := px.block > 0 ? px.block : 1
	w := px.block > 0 ? px.w : c.int(s.screen.x)
	h := px.block > 0 ? px.h : c.int(s.screen.y)
	lt := &s.light
	if lt.tex == nil || lt.w != w || lt.h != h {
		if lt.tex != nil do sdl.DestroyTexture(lt.tex)
		lt.tex = sdl.CreateTexture(r, .RGBA32, .TARGET, w, h)
		if lt.tex == nil do return
		sdl.SetTextureScaleMode(lt.tex, .NEAREST)
		lt.w, lt.h = w, h
	}
	scene := sdl.GetRenderTarget(r)
	sdl.SetRenderTarget(r, lt.tex)
	sdl.SetRenderScale(r, 1 / block, 1 / block)
	sdl.SetRenderDrawColorFloat(r, amb.r, amb.g, amb.b, 1)
	sdl.RenderClear(r)
	// The deep: darker the further down (from the ambient at the surface to
	// DEEP_DARK of it DEEP u down).
	DEEP :: 14
	DEEP_DARK :: 0.42
	for wr in s.room.waters[:s.room.water_n] {
		top := [4]f32{amb.r, amb.g, amb.b, 1}
		deep := [4]f32{amb.r * DEEP_DARK, amb.g * DEEP_DARK * 1.05, amb.b * DEEP_DARK * 1.2, 1}
		p := world_to_px(s, {wr.x, wr.y})
		gh := min(f32(DEEP), wr.h)
		gradient_rect(r, p, {wr.w * k, gh * k}, top, mix4(top, deep, gh / DEEP))
		if wr.h > DEEP do fill_rect(r, p + {0, gh * k}, {wr.w * k, (wr.h - gh) * k}, deep)
	}
	lights: [MAX_LIGHTS]Light
	n := gather_lights(s, &lights)
	for l in lights[:n] do light_fan(r, world_to_px(s, l.pos), l.rad * k, l.col)
	// Multiply it over the scene.
	sdl.SetRenderTarget(r, scene)
	sdl.SetRenderScale(r, px.block > 0 ? px.scale : 1, px.block > 0 ? px.scale : 1)
	sdl.SetTextureBlendMode(lt.tex, {.MOD})
	dst := sdl.FRect{0, 0, f32(w) * block, f32(h) * block}
	sdl.RenderTexture(r, lt.tex, nil, &dst)
}

// A light: its color added at the middle, fading out to its edge (a few
// rings, so the fade isn't a straight cone).
light_fan :: proc(r: ^sdl.Renderer, ctr: Vec2, rad: f32, col: [3]f32) {
	N :: 24
	RINGS :: 3
	verts: [1 + N * RINGS]sdl.Vertex
	idx: [N * 3 + N * 6 * (RINGS - 1)]c.int
	verts[0] = {position = {ctr.x, ctr.y}, color = {col.r, col.g, col.b, 1}}
	for ring in 0 ..< RINGS {
		u := f32(ring + 1) / RINGS
		fall := (1 - u) * (1 - u) // (soft, quadratic)
		for i in 0 ..< N {
			a := f32(i) / N * math.TAU
			p := ctr + Vec2{math.cos(a), math.sin(a)} * rad * u
			verts[1 + ring * N + i] = {position = {p.x, p.y}, color = {col.r * fall, col.g * fall, col.b * fall, 1}}
		}
	}
	m := 0
	for i in 0 ..< N {
		idx[m], idx[m + 1], idx[m + 2] = 0, c.int(1 + i), c.int(1 + (i + 1) % N)
		m += 3
	}
	for ring in 1 ..< RINGS {
		a0, b0 := 1 + (ring - 1) * N, 1 + ring * N
		for i in 0 ..< N {
			j := (i + 1) % N
			idx[m], idx[m + 1], idx[m + 2] = c.int(a0 + i), c.int(b0 + i), c.int(b0 + j)
			idx[m + 3], idx[m + 4], idx[m + 5] = c.int(a0 + i), c.int(b0 + j), c.int(a0 + j)
			m += 6
		}
	}
	sdl.SetRenderDrawBlendMode(r, {.ADD})
	sdl.RenderGeometry(r, nil, &verts[0], i32(len(verts)), &idx[0], i32(m))
}
