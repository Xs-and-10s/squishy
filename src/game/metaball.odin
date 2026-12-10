/*
Squishy's body: a metaball, so the outline is a true iso-contour of a
field that wobbles, squashes and (later) could split in two.

The body lives in "shape space": a unit-radius cluster of one core blob and
look.blobs satellites on springs. Each frame a 2x2 shape matrix M maps
shape space to the world:

	squash   along the last impact's normal, on a damped spring
	stretch  along the velocity while airborne
	disc     long and thin along the disc's tilt (ducking: flat)

Satellites lag behind the body's acceleration (inertia) and spring back,
which gives the goo its jiggle. The field sum_i w_i / |q - b_i|^2 is
sampled per texel of a small streaming texture over the blob (look.detail
across), coloured from rim (at the iso level, denser like a meniscus) to
core (deep, clearer), with a soft edge, and drawn with linear filtering.
On a GPU this would be a fragment shader; at ~100x100 texels the CPU
doesn't notice. Drawing only: physics uses a circle.
*/
package game

import "core:c"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

MAX_BLOBS :: 16

// The goo texture: renderer-owned, so it lives here, not in State.
goo_tex: ^sdl.Texture
goo_size: int

SAT_RING :: f32(0.5)  // satellites' rest distance from the center, in radii
CORE_W   :: f32(0.42) // core blob weight (radius² in shape space)
SAT_W    :: f32(0.12) // satellite weight

Look :: struct {
	n:           int,
	sat:         [MAX_BLOBS]Vec2, // shape space, radii
	sat_v:       [MAX_BLOBS]Vec2,
	squash:      f32, // + flattens along squash_axis, - stretches along it
	squash_v:    f32,
	squash_axis: Vec2,
	disc:        f32, // 0 ball .. 1 disc/duck, eased
	tilt:        f32, // drawn tilt, degrees, eased
	iso:         f32, // field level at the rest outline (radius 1)
	m:           matrix[2, 2]f32, // shape -> world (in radii)
}

look_init :: proc(l: ^Look, lt: Look_Tuning) {
	l^ = {}
	l.n = clamp(lt.blobs, 3, MAX_BLOBS)
	for i in 0 ..< l.n do l.sat[i] = sat_rest(l, i)
	l.squash_axis = {0, -1}
	l.m = 1
	l.iso = field(l, {1, 0}) // the rest outline sits at radius 1
}

sat_rest :: proc(l: ^Look, i: int) -> Vec2 {
	a := f32(i) / f32(l.n) * math.TAU
	return SAT_RING * Vec2{math.cos(a), math.sin(a)}
}

field :: proc(l: ^Look, q: Vec2) -> f32 {
	f := CORE_W / max(linalg.dot(q, q), 1e-4)
	for i in 0 ..< l.n {
		d := q - l.sat[i]
		f += SAT_W / max(linalg.dot(d, d), 1e-4)
	}
	return f
}

look_impact :: proc(l: ^Look, normal: Vec2, impact: f32, lt: Look_Tuning) {
	if linalg.length(normal) < 0.5 do return
	// Blend the axis toward the new hit, weighted by how hard it is.
	w := clamp(impact / (impact + abs(l.squash) * 40 + 1e-3), 0, 1)
	l.squash_axis = linalg.normalize0(linalg.lerp(l.squash_axis, normal, w))
	if l.squash_axis == {} do l.squash_axis = normal
	l.squash_v += impact * lt.squash_impact * math.sqrt(lt.squash_stiff)
	// Shove the satellites away from the surface a little.
	inv := inverse2(l.m)
	push := inv * (-normal) * impact * 0.04
	for i in 0 ..< l.n do l.sat_v[i] += push * max(linalg.dot(linalg.normalize0(l.sat[i]), -normal), 0)
}

look_update :: proc(s: ^State, dt: f32) {
	l := &s.look
	lt := &s.tuning.look
	b := &s.ball
	if dt <= 0 do return

	// Squash spring.
	l.squash_v += (-lt.squash_stiff * l.squash - lt.squash_damp * l.squash_v) * dt
	l.squash += l.squash_v * dt
	l.squash = clamp(l.squash, -lt.squash_max, lt.squash_max)

	target_disc := f32(b.form == .Ball ? 0 : 1)
	l.disc += (target_disc - l.disc) * min(lt.morph * dt, 1)
	want_tilt := b.form == .Duck ? 0 : b.tilt
	if b.form != .Ball {
		// Ease the shortest way round (tilts are lines: 179 is next to 0).
		d := math.mod(want_tilt - l.tilt + 270, 180) - 90
		l.tilt += d * min(lt.morph * dt, 1)
	}

	// Shape matrix: squash, then stretch along velocity, then disc.
	m := axis_scale(l.squash_axis, 1 - l.squash, 1 + l.squash * 0.6)
	if !b.grounded && b.form == .Ball {
		sp := speed(b.vel)
		st := min(sp * lt.stretch, lt.stretch_max)
		if sp > 0.1 do m = axis_scale(b.vel / sp, 1 + st, 1 - st * 0.5) * m
	}
	if l.disc > 0.001 {
		a := l.tilt * math.RAD_PER_DEG
		t := Vec2{math.cos(a), math.sin(a)}
		long := math.lerp(f32(1), lt.disc_long, l.disc)
		thin := math.lerp(f32(1), lt.disc_thin, l.disc)
		m = axis_scale(t, long, thin) * m
	}
	l.m = m

	// Satellites: springs to rest, shoved by the body's acceleration.
	inv := inverse2(m)
	r := s.tuning.ball.radius
	shove := inv * (-b.accel) * (lt.wobble_inertia / r)
	shove = clamp_len(shove, 40)
	for i in 0 ..< l.n {
		rest := sat_rest(l, i)
		acc := lt.wobble_stiff * (rest - l.sat[i]) - lt.wobble_damp * l.sat_v[i] + shove
		l.sat_v[i] += acc * dt
		l.sat[i] += l.sat_v[i] * dt
		off := clamp_len(l.sat[i] - rest, 0.35)
		l.sat[i] = rest + off
	}
}

axis_scale :: proc(axis: Vec2, along, across: f32) -> matrix[2, 2]f32 {
	a := axis
	p := Vec2{-a.y, a.x}
	return matrix[2, 2]f32{
		along * a.x * a.x + across * p.x * p.x, along * a.x * a.y + across * p.x * p.y,
		along * a.y * a.x + across * p.y * p.x, along * a.y * a.y + across * p.y * p.y,
	}
}

inverse2 :: proc(m: matrix[2, 2]f32) -> matrix[2, 2]f32 {
	det := m[0, 0] * m[1, 1] - m[0, 1] * m[1, 0]
	if abs(det) < 1e-6 do return 1
	return matrix[2, 2]f32{
		m[1, 1] / det, -m[0, 1] / det,
		-m[1, 0] / det, m[0, 0] / det,
	}
}

clamp_len :: proc(v: Vec2, max_len: f32) -> Vec2 {
	l := linalg.length(v)
	return l > max_len ? v * (max_len / l) : v
}

// Draws the body at world point center with world radius r.
draw_metaball :: proc(r: ^sdl.Renderer, s: ^State, center: Vec2, radius: f32) {
	l := &s.look
	lt := &s.tuning.look
	scale := px_per_u(s)
	c_px := world_to_px(s, center)
	m := l.m
	inv := inverse2(m)

	// The field, sampled into a small texture over the blob's bounding box
	// (with room for wobble); linear filtering smooths it on screen.
	ext := Vec2{
		abs(m[0, 0]) + abs(m[0, 1]),
		abs(m[1, 0]) + abs(m[1, 1]),
	} * radius * scale * 1.45
	n := lt.detail
	lo := c_px - ext
	cell := ext * 2 / f32(n)

	rim, core := lt.color_rim, lt.color_core
	if s.ball.hit_flash > 0 {
		k := s.ball.hit_flash / 0.3
		rim = linalg.lerp(rim, [4]f32{1, 0.5, 0.5, rim.a}, k)
		core = linalg.lerp(core, [4]f32{0.9, 0.15, 0.2, core.a}, k)
	}
	if lt.wall_glow > 0 && wall_aid_side(s) != 0 {
		// On a wall: a soft green-white glow, so you can see you're stuck on.
		rim = linalg.lerp(rim, [4]f32{0.7, 1, 0.85, 1}, lt.wall_glow)
		core = linalg.lerp(core, [4]f32{0.2, 0.6, 0.7, 0.55}, lt.wall_glow * 0.5)
	}
	if is_critical(s) {
		// Critical speed: the goo glows.
		glow := 0.6 + 0.2 * math.sin(f32(s.frame_time) * 30)
		rim = linalg.lerp(rim, [4]f32{0.85, 1, 1, 1}, glow)
		core = linalg.lerp(core, [4]f32{0.3, 0.7, 1, 0.6}, glow * 0.6)
	}
	iso := l.iso
	deep := iso * 2.2
	soft := iso * 0.12 // edge softness, in field units

	pixels := make([][4]u8, n * n, context.temp_allocator)
	for j in 0 ..< n {
		for i in 0 ..< n {
			p := lo + (Vec2{f32(i), f32(j)} + 0.5) * cell
			q := inv * ((p - c_px) / (radius * scale))
			v := field(l, q)
			edge := math.smoothstep(iso - soft, iso + soft, v)
			if edge <= 0 do continue
			k := math.sqrt(clamp((v - iso) / (deep - iso), 0, 1))
			col := linalg.lerp(rim, core, k)
			col.a *= edge
			pixels[j * n + i] = {u8(col.r * 255), u8(col.g * 255), u8(col.b * 255), u8(col.a * 255)}
		}
	}
	if goo_tex == nil || goo_size != n {
		if goo_tex != nil do sdl.DestroyTexture(goo_tex)
		goo_tex = sdl.CreateTexture(r, .RGBA32, .STREAMING, c.int(n), c.int(n))
		goo_size = n
		sdl.SetTextureBlendMode(goo_tex, {.BLEND})
		sdl.SetTextureScaleMode(goo_tex, .LINEAR)
	}
	if goo_tex != nil {
		sdl.UpdateTexture(goo_tex, nil, &pixels[0], c.int(n * 4))
		dst := sdl.FRect{lo.x, lo.y, ext.x * 2, ext.y * 2}
		sdl.RenderTexture(r, goo_tex, nil, &dst)
	}

	// Two little bubbles inside, turning as it rolls.
	rad_px := radius * scale
	roll := s.ball.roll
	bubbles := [2]struct {
		off: Vec2,
		r:   f32,
	}{
		{0.45 * Vec2{math.cos(roll), math.sin(roll)}, 0.09},
		{0.28 * Vec2{math.cos(roll + 2.5), math.sin(roll + 2.5)}, 0.06},
	}
	for bb in bubbles {
		p := c_px + (m * bb.off) * rad_px
		soft_ellipse(r, p, m * Vec2{bb.r, 0} * rad_px, m * Vec2{0, bb.r} * rad_px, {0.85, 0.95, 1, 0.45}, {0.85, 0.95, 1, 0.1})
	}

	// Specular highlight: the light is up and to the left, whatever the roll.
	hp := c_px + (m * Vec2{-0.34, -0.42}) * rad_px
	soft_ellipse(r, hp, m * Vec2{0.26, -0.08} * rad_px, m * Vec2{0.06, 0.15} * rad_px, {1, 1, 1, 0.75}, {1, 1, 1, 0})
}

// A filled ellipse with a radial gradient, from axes ax and ay (pixels).
soft_ellipse :: proc(r: ^sdl.Renderer, ctr, ax, ay: Vec2, inner, outer: [4]f32) {
	N :: 20
	verts: [N + 1]sdl.Vertex
	idx: [N * 3]c.int
	verts[0] = {position = {ctr.x, ctr.y}, color = {inner.r, inner.g, inner.b, inner.a}}
	for i in 0 ..< N {
		a := f32(i) / N * math.TAU
		p := ctr + ax * math.cos(a) + ay * math.sin(a)
		verts[i + 1] = {position = {p.x, p.y}, color = {outer.r, outer.g, outer.b, outer.a}}
		idx[i * 3 + 0] = 0
		idx[i * 3 + 1] = c.int(i + 1)
		idx[i * 3 + 2] = c.int((i + 1) % N + 1)
	}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], N + 1, &idx[0], N * 3)
}
