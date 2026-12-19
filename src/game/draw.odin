/*
Rendering: background, the room, the updraft, enemies, Squishy, and the
debug overlay (touches, the move line, recent gestures and kicks).
Placeholder art; the goo is the only part that's meant to look right.
*/
package game

import "core:c"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

import "../gestures"

BG_TOP    :: [4]f32{0.06, 0.07, 0.12, 1}
BG_BOTTOM :: [4]f32{0.10, 0.12, 0.20, 1}
SOLID     :: [4]f32{0.18, 0.20, 0.27, 1}
SOLID_TOP :: [4]f32{0.42, 0.46, 0.58, 1}
GRID      :: [4]f32{1, 1, 1, 0.035}

draw :: proc(s: ^State, r: ^sdl.Renderer) {
	w, h: c.int
	sdl.GetRenderOutputSize(r, &w, &h)
	set_screen(s, {f32(w), f32(h)})

	// The pixelated look (pixel.odin): the scene goes to a low-res target,
	// with the camera on its block grid.
	pixelated := pixel_begin(s, r)
	cam := s.camera
	s.camera += impact_shake(s) // (a hit's shake: juice.odin)
	_ = pixel_snap_camera(s)
	zl := look_now(s)
	gradient_rect(r, {0, 0}, s.screen, zl.sky_top, zl.sky_bottom)
	draw_backdrop(r, s, zl) // (color.odin)
	if !s.level.on do draw_grid(r, s)
	draw_zone_air(r, s)
	draw_winds(r, s)
	if !s.run.stage do draw_solids(r, s) // (the title's stage is there, unseen: Squishy on nothing)
	draw_blocks(r, s)
	draw_murals(r, s) // (teach.odin: on the rock, behind the rest)
	draw_movers(r, s)
	draw_weights(r, s)
	draw_logic(r, s)
	draw_spikes(r, s)
	draw_checkpoints(r, s)
	draw_goal(r, s)
	draw_shrine_back(r, s)
	draw_disc_pickup(r, s)
	draw_corpses(r, s)
	draw_enemies(r, s)
	draw_boss(r, s) // (boss.odin)
	draw_ghost(r, s) // (teach.odin)
	draw_bits(r, s)
	draw_impact_rings(r, s)
	draw_trail(r, s) // (flair.odin)
	draw_vortices(r, s, false) // (water.odin: the hollow and the eye, under Squishy)
	if !s.life.dying {
		draw_hang_glow(r, s)
		c, rad, _ := ball_look(s)
		draw_metaball(r, s, c, rad)
		draw_checkpoints_front(r, s)
		draw_hang_burst(r, s)
		draw_kick_star(r, s)
		draw_bits(r, s, true) // (a skid's dust, over him)
		draw_goal_burst(r, s)
	}
	draw_shrine_front(r, s) // (the ring's near stones, over Squishy)
	draw_boss_front(r, s) // (Squishy swallowed: inside Saggy)
	draw_splat(r, s)
	if !s.run.stage && s.room.water_n > 0 {
		draw_water(r, s)
		draw_vortices(r, s, true) // (their arms and foam, over the water's tint)
		// Rock stays rock under the water (the water tints what swims in
		// it, not the lake's walls).
		draw_solids(r, s)
	}
	draw_goal_ground(r, s) // (over the rock)
	draw_flows(r, s)
	draw_zone_weather(r, s)
	draw_lights(r, s, zl) // (color.odin: the dark places, lit by what glows)
	draw_shock(r, s)
	draw_impact_flash(r, s)
	draw_fade(r, s)
	if pixelated do pixel_end(s, r)
	s.camera = cam
	draw_wall_hints(r, s) // crisp, over the pixelated scene: its words must read
	if s.run.mode == .Play || s.run.mode == .Paused do draw_health(r, s)
	draw_level_banner(r, s)
	draw_disc_banner(r, s)
	draw_show(r, s)
	draw_frame(r, s) // the HUD, or a menu (frame.odin)
	if s.tuning.debug_overlay && s.run.mode == .Play do draw_overlay(r, s)
	if s.tuning.debug_overlay && s.run.mode == .Play do draw_tune(r, s)
	t0 := sdl.GetTicksNS()
	sdl.RenderPresent(r)
	s.hitch.present_ns = sdl.GetTicksNS() - t0 // (the hitch recorder's: the GPU and the vsync wait)
}

set_color :: proc(r: ^sdl.Renderer, col: [4]f32) {
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.SetRenderDrawColorFloat(r, col.r, col.g, col.b, col.a)
}

fill_rect :: proc(r: ^sdl.Renderer, p, size: Vec2, col: [4]f32) {
	set_color(r, col)
	rect := sdl.FRect{p.x, p.y, size.x, size.y}
	sdl.RenderFillRect(r, &rect)
}

gradient_rect :: proc(r: ^sdl.Renderer, p, size: Vec2, top, bottom: [4]f32) {
	t := sdl.FColor{top.r, top.g, top.b, top.a}
	b := sdl.FColor{bottom.r, bottom.g, bottom.b, bottom.a}
	verts := [4]sdl.Vertex{
		{position = {p.x, p.y}, color = t},
		{position = {p.x + size.x, p.y}, color = t},
		{position = {p.x + size.x, p.y + size.y}, color = b},
		{position = {p.x, p.y + size.y}, color = b},
	}
	idx := [6]c.int{0, 1, 2, 0, 2, 3}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 4, &idx[0], 6)
}

disc_fill :: proc(r: ^sdl.Renderer, ctr: Vec2, rad: f32, col: [4]f32) {
	soft_ellipse(r, ctr, {rad, 0}, {0, rad}, col, col)
}

ring :: proc(r: ^sdl.Renderer, ctr: Vec2, rad: f32, col: [4]f32) {
	N :: 32
	pts: [N + 1]sdl.FPoint
	for i in 0 ..= N {
		a := f32(i) / N * math.TAU
		pts[i] = {ctr.x + rad * math.cos(a), ctr.y + rad * math.sin(a)}
	}
	set_color(r, col)
	sdl.RenderLines(r, &pts[0], N + 1)
}

// The two-finger spread's sign (the disc): two strokes pushed apart from c
// along `along` (unit, y down: the disc's tilt), each with an arrowhead.
// size: half its length, px; grow (0 to 1) animates the spread.
spread_sign :: proc(r: ^sdl.Renderer, c, along: Vec2, size, w: f32, col: [4]f32, grow: f32 = 1) {
	inner := size * 0.18
	outer := inner + (size - inner) * clamp(grow, 0, 1)
	side := Vec2{-along.y, along.x}
	head := size * 0.3
	for sgn in ([2]f32{-1, 1}) {
		d := along * sgn
		tip := c + d * outer
		thick_line(r, c + d * inner, tip, w, col)
		thick_line(r, tip, tip - d * head + side * head * 0.8, w, col)
		thick_line(r, tip, tip - d * head - side * head * 0.8, w, col)
	}
}

thick_line :: proc(r: ^sdl.Renderer, a, b: Vec2, width: f32, col: [4]f32) {
	d := linalg.normalize0(b - a)
	n := Vec2{-d.y, d.x} * width * 0.5
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	verts := [4]sdl.Vertex{
		{position = {a.x + n.x, a.y + n.y}, color = fc},
		{position = {b.x + n.x, b.y + n.y}, color = fc},
		{position = {b.x - n.x, b.y - n.y}, color = fc},
		{position = {a.x - n.x, a.y - n.y}, color = fc},
	}
	idx := [6]c.int{0, 1, 2, 0, 2, 3}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 4, &idx[0], 6)
}

// A faint 1 u grid, so speed reads even in an empty stretch of room.
draw_grid :: proc(r: ^sdl.Renderer, s: ^State) {
	set_color(r, GRID)
	k := px_per_u(s)
	o := world_to_px(s, s.room.lo)
	for x := f32(0); x <= s.room.size.x; x += 2 {
		px := o.x + x * k
		if px < 0 || px > s.screen.x do continue
		sdl.RenderLine(r, px, max(o.y, 0), px, min(o.y + s.room.size.y * k, s.screen.y))
	}
	for y := f32(0); y <= s.room.size.y; y += 2 {
		py := o.y + y * k
		if py < 0 || py > s.screen.y do continue
		sdl.RenderLine(r, max(o.x, 0), py, min(o.x + s.room.size.x * k, s.screen.x), py)
	}
}

draw_solids :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	zl := look_now(s)
	SOLID, SOLID_TOP := zl.rock, zl.rock_top // (the zone's rock)
	for rect in s.room.solids[:s.room.solid_n] {
		p := world_to_px(s, {rect.x, rect.y})
		size := Vec2{rect.w, rect.h} * k
		fill_rect(r, p, size, SOLID)
		draw_rock_detail(r, s, rect, zl) // (color.odin)
		fill_rect(r, p, {size.x, max(k * 0.15, thin_line(s))}, SOLID_TOP) // (the zone's top: grass, sandstone, iron)
	}
	// Semisolids: a lighter plank with a dashed underside (you can come up
	// through it).
	for rect in s.room.semis[:s.room.semi_n] {
		if is_lintel(s, rect) do continue // a checkpoint draws its own
		p := world_to_px(s, {rect.x, rect.y})
		size := Vec2{rect.w, rect.h} * k
		fill_rect(r, p, size, {SOLID.r, SOLID.g, SOLID.b, SOLID.a * 0.55})
		fill_rect(r, p, {size.x, max(k * 0.08, 2)}, SOLID_TOP)
		dash := k * 0.3
		for x := f32(0); x < size.x; x += dash * 2 {
			fill_rect(r, {p.x + x, p.y + size.y - max(k * 0.04, 1)}, {min(dash, size.x - x), max(k * 0.04, 1)}, {SOLID_TOP.r, SOLID_TOP.g, SOLID_TOP.b, SOLID_TOP.a * 0.5})
		}
	}
	// The camera may show below the room (camera_ball_max_y) or beside it
	// (camera_edge_margin): it's all solid.
	far := s.room.lo + s.room.size
	bottom := world_to_px(s, far).y
	if bottom < s.screen.y && !s.level.on do fill_rect(r, {0, bottom}, {s.screen.x, s.screen.y - bottom}, SOLID)
	left := world_to_px(s, s.room.lo).x
	if left > 0 do fill_rect(r, {0, 0}, {left, s.screen.y}, SOLID)
	right := world_to_px(s, far).x
	if right < s.screen.x do fill_rect(r, {right, 0}, {s.screen.x - right, s.screen.y}, SOLID)
}

// On a wall: two faint arrows beside Squishy, the swipes that work here.
// Straight down = climb this wall; down into the wall = leap across.
draw_wall_hints :: proc(r: ^sdl.Renderer, s: ^State) {
	if !s.tuning.kick.wall_hints do return
	side := wall_aid_side(s)
	if side == 0 do return
	sd := f32(side)
	k := px_per_u(s)
	c := world_to_px(s, s.ball.pos)
	// Bright, on a dark plate, with a dark edge (Mark, 2026-12-17: the
	// faint white was lost on the Meadow's pale sky), breathing a little
	// so the eye goes to it.
	glow := 0.85 + 0.15 * math.sin(f32(s.frame_time) * 5)
	col := [4]f32{1, 1, 1, glow}
	edge := [4]f32{0.04, 0.08, 0.16, 0.9}
	w := max(k * 0.08, 3)
	arrow :: proc(r: ^sdl.Renderer, a, d: Vec2, len, w: f32, col: [4]f32) {
		b := a + d * len
		thick_line(r, a, b, w, col)
		side := Vec2{-d.y, d.x}
		thick_line(r, b, b - d * len * 0.35 + side * len * 0.25, w, col)
		thick_line(r, b, b - d * len * 0.35 - side * len * 0.25, w, col)
	}
	// An arrow with its word under it: a plate, the dark edge, then the
	// bright stroke.
	hint :: proc(r: ^sdl.Renderer, s: ^State, a, d: Vec2, size, w: f32, word: cstring, tx, ty: f32, col, edge: [4]f32) {
		ts := text_scale(s) * 8
		n := f32(len(string(word)))
		lo := Vec2{min(a.x, a.x + d.x * size, tx) - size * 0.35, min(a.y, a.y + d.y * size) - size * 0.35}
		hi := Vec2{max(a.x, a.x + d.x * size, tx + n * ts) + size * 0.35, ty + ts + size * 0.2}
		fill_rect(r, lo, hi - lo, {0.04, 0.08, 0.16, 0.45 * col.a})
		o := max(w * 0.45, 1.5)
		for off in ([4]Vec2{{o, 0}, {-o, 0}, {0, o}, {0, -o}}) {
			arrow(r, a + off, d, size, w, edge)
			text(r, s, tx + off.x, ty + off.y, word, edge)
		}
		arrow(r, a, d, size, w, col)
		text(r, s, tx, ty, word, col)
	}
	// Stacked on the open side, each labelled underneath.
	ts := text_scale(s) * 8 // px per character
	// Climb: a swipe up (or S); with kick.up_climbs off, only S, so the
	// arrow points down.
	base := c + {-sd * 1.7 * k, -1.6 * k}
	if s.tuning.kick.up_climbs do hint(r, s, base + {0, 0.8 * k}, {0, -1}, 0.8 * k, w, "climb", base.x - 2.5 * ts, base.y + 0.9 * k, col, edge)
	else do hint(r, s, base, {0, 1}, 0.8 * k, w, "climb", base.x - 2.5 * ts, base.y + 0.9 * k, col, edge)
	if s.ball.grounded do return // (on the ground: climb, by jumping up it; the leap is for the air)
	base2 := base + {0, 2.1 * k}
	d2 := linalg.normalize(Vec2{sd, 1})
	hint(r, s, base2 - d2 * 0.4 * k, d2, 0.8 * k, w, "leap", base2.x - 2 * ts, base2.y + 0.7 * k, col, edge)
}

draw_winds :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	for z in s.room.winds[:s.room.wind_n] {
		a := z.area
		p := world_to_px(s, {a.x, a.y})
		up := abs(z.vel.y) >= abs(z.vel.x)
		tint := up ? [4]f32{0.5, 0.9, 0.8, 0.06} : [4]f32{0.6, 0.8, 1, 0.05}
		if s.tuning.look.zone_tint > 0 do fill_rect(r, p, Vec2{a.w, a.h} * k, tint)
		// Streaks moving with the air, on the world's clock (they slow in
		// a hang tap too).
		spd := linalg.length(z.vel)
		if spd <= 0 do continue
		d := z.vel / spd
		span := up ? a.h : a.w
		n := int(max(a.w * a.h / 9, 8))
		for i in 0 ..< n {
			fi := f32(i)
			along := math.mod(f32(s.world_time) * spd * (0.7 + math.mod(fi * 0.31, 0.6)) + fi * 3.1, span)
			across := math.mod(fi * 2.37, up ? a.w : a.h)
			q: Vec2
			if up {
				q = {a.x + across, z.vel.y < 0 ? a.y + a.h - along : a.y + along}
			} else {
				q = {z.vel.x > 0 ? a.x + along : a.x + a.w - along, a.y + across}
			}
			p0 := world_to_px(s, q)
			// Without the backdrop the streaks alone show the wind, so a bit bolder.
			thick_line(r, p0, p0 - d * 0.8 * k, max(k * 0.05, thin_line(s)), {0.6, 1, 0.9, s.tuning.look.zone_tint > 0 ? 0.25 : 0.4})
		}
	}
}

draw_enemies :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	rad := s.tuning.enemy.radius * k
	for e in s.enemies {
		if !e.alive do continue
		p := world_to_px(s, e.pos)
		if e.fish {
			draw_fish(r, s, e, p, rad)
			continue
		}
		if e.flit {
			draw_flit(r, s, e, p, s.tuning.enemy.flit_radius * k)
			continue
		}
		col := enemy_color(e)
		if e.flash > 0 do col = {1, 1, 1, 1}
		if e.spiked {
			for i in 0 ..< 8 {
				a := f32(i) / 8 * math.TAU + f32(s.world_time)
				d := Vec2{math.cos(a), math.sin(a)}
				tip := p + d * rad * 1.45
				side := Vec2{-d.y, d.x} * rad * 0.3
				fc := sdl.FColor{col.r * 0.8, col.g * 0.8, col.b * 0.8, 1}
				verts := [3]sdl.Vertex{
					{position = {tip.x, tip.y}, color = fc},
					{position = {p.x + d.x * rad * 0.8 + side.x, p.y + d.y * rad * 0.8 + side.y}, color = fc},
					{position = {p.x + d.x * rad * 0.8 - side.x, p.y + d.y * rad * 0.8 - side.y}, color = fc},
				}
				sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
			}
		}
		disc_fill(r, p, rad, col)
		// Eyes look the way it walks.
		eye := Vec2{e.facing * rad * 0.35, -rad * 0.2}
		disc_fill(r, p + eye, rad * 0.22, {1, 1, 1, 1})
		disc_fill(r, p + eye + {e.facing * rad * 0.08, 0}, rad * 0.1, {0.05, 0.05, 0.1, 1})
		// Health pips.
		for i in 0 ..< e.hp {
			disc_fill(r, p + {(f32(i) - f32(e.hp - 1) * 0.5) * rad * 0.5, -rad * 1.7}, rad * 0.12, {1, 1, 1, 0.6})
		}
	}
}

// The Flit: a green dot on four see-through dragonfly wings, two a side,
// a blur of beats (the front and back pairs out of step), with one big
// compound eye watching you.
draw_flit :: proc(r: ^sdl.Renderer, s: ^State, e: Enemy, p: Vec2, rad: f32) {
	t := f32(s.world_time)
	col := enemy_color(e)
	if e.flash > 0 do col = {1, 1, 1, 1}
	wing := [4]f32{0.9, 1, 1, 0.6}
	vein := [4]f32{0.55, 0.8, 0.75, 0.8}
	root := p + {0, -rad * 0.35}
	for pair in 0 ..< 2 {
		// Front pair (0) longer and higher; back pair lower. They beat out
		// of step, a quarter beat apart.
		beat := math.sin(t * 34 + f32(pair) * math.PI * 0.5) * 0.35
		for side in ([2]f32{-1, 1}) {
			a := f32(pair == 0 ? 0.75 : -0.1) + beat // up from level: an X of four wings
			dir := Vec2{side * math.cos(a), -math.sin(a)}
			ln := rad * (pair == 0 ? 2.6 : 2.2)
			mid := root + dir * ln * 0.5
			ellipse_fill(r, mid, ln * 0.5, rad * 0.36, dir, wing)
			thick_line(r, root, root + dir * ln * 0.92, max(rad * 0.07, thin_line(s)), vein)
		}
	}
	if e.tier == .Yellow {
		// Armour: a dark ring of shell plates round it (its sign: only
		// special attacks get through).
		disc_fill(r, p, rad * 1.18, {col.r * 0.45, col.g * 0.4, col.b * 0.2, 1})
		for i in 0 ..< 6 {
			a := f32(i) / 6 * math.TAU + math.PI / 6
			disc_fill(r, p + Vec2{math.cos(a), math.sin(a)} * rad * 1.02, rad * 0.2, {col.r * 0.75, col.g * 0.7, col.b * 0.4, 1})
		}
	}
	disc_fill(r, p, rad, col)
	disc_fill(r, p + {-e.facing * rad * 0.25, rad * 0.3}, rad * 0.45, {col.r * 0.8, col.g * 0.8, col.b * 0.8, 1}) // its belly shade
	eye := p + {e.facing * rad * 0.4, -rad * 0.1}
	disc_fill(r, eye, rad * 0.38, {0.1, 0.2, 0.15, 1})
	disc_fill(r, eye + {-rad * 0.1, -rad * 0.12}, rad * 0.12, {0.9, 1, 0.9, 0.9})
	if e.tier == .Red {
		// A hunter: a slanted brow over its eye, angrier awake.
		lift := e.awake ? rad * 0.18 : rad * 0.05
		thick_line(r, eye + {-e.facing * rad * 0.45, -rad * 0.45 - lift}, eye + {e.facing * rad * 0.35, -rad * 0.3 + lift * 0.5}, max(rad * 0.16, thin_line(s)), {0.25, 0.02, 0.08, 1})
	}
}

// A filled ellipse: half-lengths a along dir, b across.
ellipse_fill :: proc(r: ^sdl.Renderer, c: Vec2, a, b: f32, dir: Vec2, col: [4]f32) {
	N :: 14
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	across := Vec2{-dir.y, dir.x}
	verts: [N + 1]sdl.Vertex
	idx: [N * 3]i32
	verts[0] = {position = {c.x, c.y}, color = fc}
	for i in 0 ..< N {
		th := f32(i) / N * math.TAU
		q := c + dir * math.cos(th) * a + across * math.sin(th) * b
		verts[i + 1] = {position = {q.x, q.y}, color = fc}
		idx[i * 3], idx[i * 3 + 1], idx[i * 3 + 2] = 0, i32(i + 1), i32((i + 1) % N + 1)
	}
	sdl.RenderGeometry(r, nil, &verts[0], N + 1, &idx[0], N * 3)
}

// Nibbly, the Lake fish: a lime teardrop (it reads against the blue water and the
// blue goo) with a forked tail that beats as it swims, a fin on its back
// and a big eye. Frozen by the Shock: pale, still, with sparks crawling on
// it and its eye an x, flickering as it's about to thaw.
draw_fish :: proc(r: ^sdl.Renderer, s: ^State, e: Enemy, p: Vec2, rad: f32) {
	if fish_zapping(s, e) {
		draw_fish_zap(r, s, e, p, rad)
		return
	}
	frozen := e.stun > 0
	t := f32(s.world_time)
	col := [4]f32{0.72, 0.92, 0.22, 1}
	if frozen do col = {0.82, 0.95, 0.9, 1}
	if frozen && e.stun < 1.2 && int(s.frame_time * 10) % 2 == 0 do col = {0.72, 0.92, 0.22, 1} // thawing
	if e.flash > 0 do col = {1, 1, 1, 1}
	dark := sdl.FColor{col.r * 0.7, col.g * 0.7, col.b * 0.7, 1}
	f := e.facing
	beat := frozen ? 0 : math.sin(t * 9) * 0.35
	fy := math.cos(e.roll * math.PI) // rolling belly-up when frozen (1 upright, -1 belly-up)
	// The tail: a forked fan behind it.
	root := p + {-f * rad * 0.9, 0}
	for side in ([2]f32{-1, 1}) {
		tip := root + {-f * rad * 0.9, (side * 0.55 + beat) * rad * fy}
		v := [3]sdl.Vertex{
			{position = {root.x, root.y - rad * 0.2}, color = dark},
			{position = {root.x, root.y + rad * 0.2}, color = dark},
			{position = {tip.x, tip.y}, color = dark},
		}
		sdl.RenderGeometry(r, nil, &v[0], 3, nil, 0)
	}
	// The fin on its back.
	fin := [3]sdl.Vertex{
		{position = {p.x - f * rad * 0.1, p.y - rad * 0.6 * fy}, color = dark},
		{position = {p.x - f * rad * 0.7, p.y - rad * 0.45 * fy}, color = dark},
		{position = {p.x - f * rad * 0.55, p.y - rad * 1.05 * fy}, color = dark},
	}
	sdl.RenderGeometry(r, nil, &fin[0], 3, nil, 0)
	// The body: a round head and a narrower back.
	disc_fill(r, p + {-f * rad * 0.45, 0}, rad * 0.62, col)
	disc_fill(r, p + {f * rad * 0.1, 0}, rad * 0.78, col)
	eye := p + {f * rad * 0.4, -rad * 0.18 * fy}
	disc_fill(r, eye, rad * 0.24, {1, 1, 1, 1})
	if frozen {
		k := rad * 0.14
		thick_line(r, eye - {k, k}, eye + {k, k}, max(rad * 0.08, thin_line(s)), {0.05, 0.05, 0.1, 1})
		thick_line(r, eye + {-k, k}, eye + {k, -k}, max(rad * 0.08, thin_line(s)), {0.05, 0.05, 0.1, 1})
		// Sparks crawling over it.
		flick := int(s.frame_time * 20)
		for i in 0 ..< 3 {
			a := spark_rand(i * 13 + flick) * math.TAU
			q := p + Vec2{math.cos(a), math.sin(a)} * rad * 0.9
			bolt(r, p, q, 3, i * 7 + flick, 0.2, max(rad * 0.06, thin_line(s)), {0.8, 0.97, 1, 0.8})
		}
	} else {
		disc_fill(r, eye + {f * rad * 0.07, 0}, rad * 0.11, {0.05, 0.05, 0.1, 1})
	}
}

// Nibbly electrocuted (the start of a Shock's freeze): it shakes hard, and
// flickers between its lime self lit up and an x-ray of its bones, with
// bolts jumping off it.
draw_fish_zap :: proc(r: ^sdl.Renderer, s: ^State, e: Enemy, p: Vec2, rad: f32) {
	flick := int(s.frame_time * 24)
	jit := Vec2{spark_rand(flick * 3 + 1) - 0.5, spark_rand(flick * 3 + 2) - 0.5} * rad * 0.35
	q := p + jit
	f := e.facing
	line := max(rad * 0.1, thin_line(s))
	if flick % 2 == 0 {
		// The x-ray: a dark shadow of the body, white bones inside.
		shade := [4]f32{0.08, 0.12, 0.2, 0.9}
		disc_fill(r, q + {-f * rad * 0.45, 0}, rad * 0.62, shade)
		disc_fill(r, q + {f * rad * 0.1, 0}, rad * 0.78, shade)
		bone := [4]f32{0.95, 1, 0.9, 1}
		thick_line(r, q + {-f * rad * 1.5, 0}, q + {f * rad * 0.35, 0}, line, bone) // the spine, into the tail
		for i in 0 ..< 3 {
			x := q.x + f * rad * (0.05 - f32(i) * 0.38)
			thick_line(r, {x, q.y - rad * 0.5}, {x - f * rad * 0.15, q.y + rad * 0.5}, line, bone)
		}
		skull := q + {f * rad * 0.5, -rad * 0.05}
		disc_fill(r, skull, rad * 0.3, bone)
		disc_fill(r, skull + {f * rad * 0.05, -rad * 0.05}, rad * 0.12, shade) // its eye socket
	} else {
		// Lit up: the body glowing electric yellow-white.
		col := [4]f32{1, 1, 0.55, 1}
		disc_fill(r, q + {-f * rad * 0.45, 0}, rad * 0.62, col)
		disc_fill(r, q + {f * rad * 0.1, 0}, rad * 0.78, col)
		eye := q + {f * rad * 0.4, -rad * 0.18}
		disc_fill(r, eye, rad * 0.24, {1, 1, 1, 1})
		disc_fill(r, eye, rad * 0.08, {0.05, 0.05, 0.1, 1})
	}
	// Bolts jumping off it.
	for i in 0 ..< 4 {
		a := spark_rand(i * 17 + flick) * math.TAU
		tip := q + Vec2{math.cos(a), math.sin(a)} * rad * (1.4 + 0.6 * spark_rand(i + flick * 5))
		bolt(r, q, tip, 4, i * 5 + flick, 0.3, line, {0.85, 0.97, 1, 0.9})
	}
}

text :: proc(r: ^sdl.Renderer, s: ^State, x, y: f32, str: cstring, col: [4]f32) {
	scale := text_scale(s)
	base := s.pixel.scale > 0 ? s.pixel.scale : 1 // (inside the pixel target: 1/block)
	sdl.SetRenderScale(r, scale * base, scale * base)
	set_color(r, col)
	sdl.RenderDebugText(r, x / scale, y / scale, str)
	sdl.SetRenderScale(r, base, base)
}

text_scale :: proc(s: ^State) -> f32 {
	return max(math.round(min(s.screen.x, s.screen.y) * 0.03 / sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE), 1)
}

kick_name :: proc(k: Kind_Or_Kick) -> string {
	switch v in k {
	case Kick_Kind:
		switch v {
		case .Ground:         return "KICK ground: jump"
		case .Jump_Fallback:  return "swipe up: jump"
		case .Same_Wall_Jump: return "KICK wall: same-wall jump"
		case .Oppo_Wall_Jump: return "KICK wall: opposite-wall jump"
		case .Wall_Bounce:    return "KICK wall: bounce off"
		case .Ceiling:        return "KICK ceiling: down"
		case .Enemy:          return "KICK enemy!"
		case .Double_Jump:    return "double jump"
		case .Air_Dash:       return "air dash"
		case .Ground_Dash:    return "dash"
		case .Hang:           return "hang..."
		case .Hang_High_Jump: return "hang: high jump"
		case .Hang_Oblique_Jump: return "hang: oblique jump"
		case .Hang_Dash:      return "hang: dash"
		case .Thump:          return "hang: thump"
		case .Ledge_Pop:      return "ledge pop"
		case .Drop:           return "drop through"
		case .Stroke:         return "stroke"
		case .Surface_Hop:    return "surface hop"
		case .Shock:          return "shock!"
		case .Super_Jump:     return "SUPER jump"
		case .Break:          return "KICK: block broken"
		case .Spring:         return "spring"
		case .Spring_Boost:   return "spring: BOOST"
		case .Bumper:         return "bumper"
		case .Switch:         return "KICK: switch"
		case .None:          return ""
		}
	case gestures.Kind:
		switch v {
		case .Swipe: return "swipe: no target (yet)"
		case .Spin:  return "spin"
		case .Drag:  return "drag"
		case .Spread: return "spread"
		case .Tap:   return "tap: ball"
		case .None:  return ""
		}
	}
	return ""
}

draw_overlay :: proc(r: ^sdl.Renderer, s: ^State) {
	b := &s.ball
	ball_px := world_to_px(s, b.pos)
	pt := s.px_per_pt

	// Squishy's column: hold left of it to roll left, right of it to roll
	// right; touch it for a hang (air) or dash charge (ground).
	cpt, hpt := column_pt(s)
	lo, hi := cpt - hpt, cpt + hpt
	if b.fence_pt > 0 && s.tuning.ball.thumb_fence {
		// The thumb fences it: a faint line where it is, the column stops short.
		bp := ball_px.x / pt
		fx := bp + (b.move > 0 ? b.fence_pt : -b.fence_pt)
		edge := fx - b.move * s.tuning.ball.fence_margin_pt
		if b.move > 0 do hi = min(hi, edge)
		else do lo = max(lo, edge)
		fill_rect(r, {fx * pt - pt, 0}, {2 * pt, s.screen.y}, {0.4, 0.7, 1, 0.12})
	}
	fill_rect(r, {lo * pt, 0}, {max(hi - lo, 0) * pt, s.screen.y}, {1, 1, 1, 0.035})

	// Fingers: blue = moving the ball, yellow = stroke, green = spreading, grey = done.
	for &f in s.recognizer.fingers {
		if !f.active do continue
		col: [4]f32
		switch f.role {
		case .Undecided, .Move: col = {0.4, 0.7, 1, 0.8}
		case .Stroke:           col = {1, 0.85, 0.3, 0.9}
		case .Spent:            col = {0.6, 0.6, 0.6, 0.6}
		case .Pair:             col = {0.5, 1, 0.6, 0.9} // green: spreading apart (disc)
		}
		p := f.pos * pt
		ring(r, p, 28 * pt, col)
		thick_line(r, f.start * pt, p, 2 * pt, {col.r, col.g, col.b, 0.35})
	}

	// Hang: a ring that runs down. Charge: a ring that fills.
	rad := s.tuning.ball.radius * px_per_u(s)
	if b.charge_finger != 0 {
		k := min(b.charge_t / max(s.tuning.kick.dash_charge, 0.01), 1)
		ring(r, ball_px, rad * 1.5, k >= 1 ? [4]f32{1, 0.9, 0.3, 0.9} : [4]f32{1, 1, 1, 0.25 + 0.4 * k})
	}

	// Kick flashes where the kick landed.
	for e in s.log {
		age := f32(s.frame_time - e.at)
		if e.at == 0 || age > 0.35 do continue
		if _, is_kick := e.kind.(Kick_Kind); !is_kick do continue
		if e.point == {} do continue
		p := world_to_px(s, e.point)
		ring(r, p, (0.2 + age * 2) * px_per_u(s), {1, 1, 1, 0.8 * (1 - age / 0.35)})
	}

	// Text: the recent gestures and kicks, and the ball's state.
	ts := text_scale(s)
	line := 10 * ts
	sl, _ := safe_side(s)
	x, y := 12 * pt + sl, max(12 * pt + safe_top(s), 40 * pt) // (below the health pips)
	form := [Form]string{.Ball = "ball", .Disc = "disc", .Duck = "duck"}
	at := b.grounded ? "ground" : (b.sliding ? "wall slide" : "air")
	state := fmt.ctprintf("%s  tilt %s  speed %.1f  %s%s%s", form[b.form], tilt_name(b.tilt), speed(b.vel), at, is_critical(s) ? "  CRITICAL" : "", audio_note(s))
	text(r, s, x, y, state, {1, 1, 1, 0.8})
	y += line * 1.4
	// What the touches were read as (newest first).
	for &l in s.input_log {
		if l.n == 0 do continue
		age := f32(s.frame_time - l.at)
		text(r, s, x, y, fmt.ctprintf("%s", string(l.buf[:l.n])), {0.7, 0.9, 1, clamp(1 - age / 6, 0.25, 1)})
		y += line
	}
	y += line * 0.4
	for e, i in s.log {
		if e.at == 0 do continue
		age := f32(s.frame_time - e.at)
		a := clamp(1 - age / 4, 0.15, 1) * (i == 0 ? 1 : 0.7)
		text(r, s, x, y, fmt.ctprintf("%s", kick_name(e.kind)), {1, 0.95, 0.7, a})
		y += line
	}
	// The debug buttons (top-right corner).
	labels := [Debug_Button]cstring{.Restart = "RST", .Warp = "WRP", .Water = "H2O", .Lab = "LAB", .Tune = "TUN", .Pixel = "PIX", .Crush = "CRU", .Ring = "RNG", .Tint = "BG", .Level = "LVL", .Juice = "JUI", .Zone = "ZON", .Teach = "TCH", .Lights = "LIT", .Boss = "BOS", .Lag = "LAG"}
	for b in Debug_Button {
		if !debug_button_shown(b) do continue
		q := debug_button_rect(s, b)
		p := Vec2{q.x, q.y} * s.px_per_pt
		size := Vec2{q.w, q.h} * s.px_per_pt
		fill_rect(r, p, size, {1, 1, 1, 0.12})
		cw := f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE) * ts
		label := labels[b]
		if b == .Juice && !s.tuning.juice.on do label = "jui" // (off: which one is live, for the A/B)
		text(r, s, p.x + (size.x - 3 * cw) * 0.5, p.y + (size.y - cw) * 0.5, label, {1, 1, 1, 0.7})
	}
	stats := fmt.ctprintf("KO %d  blocks %d  ouch %d  hp %d/%d", s.stats.defeated, s.stats.broken, s.stats.ouches, max(s.tuning.health.hits - s.life.wounds, 0), s.tuning.health.hits)
	text(r, s, x, s.screen.y - line * 1.6 - s.safe[3] * pt * 0.6, stats, {1, 1, 1, 0.5}) // (clear of the home bar)
}

tilt_name :: proc(t: f32) -> string {
	switch t {
	case 0:   return "flat"
	case 45:  return "45 dn-right"
	case 90:  return "vertical"
	case 135: return "45 dn-left"
	}
	return "?"
}

// Room for the notch / Dynamic Island when the phone is upright (px).
safe_top :: proc(s: ^State) -> f32 {
	return landscape(s) ? 0 : max(s.safe[1], 40) * s.px_per_pt
}

// px in from the left and right edges for the HUD: sideways the island
// and the rounded corners are at the sides.
safe_side :: proc(s: ^State) -> (left, right: f32) {
	return s.safe[0] * s.px_per_pt, s.safe[2] * s.px_per_pt
}

// The screen's size (px). Turning the phone drops every finger (their
// points no longer mean the same place) and lets the camera find the floor
// again for the new framing.
set_screen :: proc(s: ^State, size: Vec2) {
	old := s.screen
	s.screen = size
	if old.x > 0 && (old.x > old.y) != (size.x > size.y) {
		cancel_touches(s)
		s.cam.has_floor = false
		note_input(s, "turned: %s", landscape(s) ? "landscape" : "portrait")
	}
}

// The audio delay, when the app knows it, and the frame pacing of the
// last few seconds (debug overlay): "60Hz j1.2 d0 u0 w17" = jitter up to
// 1.2 ms, no dropped frames, no uneven ones, the longest 17 ms.
audio_note :: proc(s: ^State) -> string {
	f := &s.frame_stats
	pace := fmt.tprintf("  %.0fHz j%.1f d%d u%d w%.0f", s.display_hz, f.shown[0] * 1000, int(f.shown[1]), int(f.shown[2]), f.shown_worst * 1000)
	pace = fmt.tprintf("%s%s", pace, hitch_note(s))
	if s.audio_latency <= 0 do return pace
	return fmt.tprintf("%s  audio %dms%s", pace, int(s.audio_latency * 1000 + 0.5), s.audio_bluetooth ? " BT" : "")
}
