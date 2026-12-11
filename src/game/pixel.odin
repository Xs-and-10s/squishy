/*
The pixelated look (Mark's plan, 2026-12-11; the same way as tinymonopole).

The SDL way to pixelate: draw the scene into a small render-target texture,
then stretch that texture over the screen with nearest-neighbour sampling,
so each texel becomes a hard-edged square block. A render scale of 1/block
makes the target take the same full-resolution coordinates the rest of the
drawing uses, so nothing else changes.

`look.pixel` is the block size in points, not pixels, so it looks the same on
any phone (4 pt = 12 px on a 3x iPhone; about 0.12 u at view_short 12).
0 turns it off (the smooth look, for comparison). The PIX debug button
cycles PIXEL_STEPS.

Everything but the HUD (health pips) and the debug overlay goes through the
target. While it's on, the camera is snapped to the block grid, so the
world scrolls a whole block at a time instead of shimmering.

Anything in the scene that changes the render scale (text) multiplies by
s.pixel.scale and restores it, so it still lands in the target right.
*/
package game

import "core:c"
import "core:math"
import sdl "vendor:sdl3"

Pixel_Target :: struct {
	tex:   ^sdl.Texture,
	w, h:  c.int,
	block: f32, // output pixels per texel (0: off this frame)
	scale: f32, // the render scale the scene draws at (1, or 1/block)
}

PIXEL_STEPS :: [?]f32{0, 2, 3, 4, 6}

// The block size in output pixels for this frame, or 0 when the look is off.
pixel_block :: proc(s: ^State) -> f32 {
	if s.tuning.look.pixel < 2 do return 0
	return max(math.round(s.tuning.look.pixel * max(s.px_per_pt, 1)), 2)
}

// Redirects drawing into the low-res target. Returns false (drawing to the
// screen as usual) if the look is off or SDL can't make the texture.
pixel_begin :: proc(s: ^State, r: ^sdl.Renderer) -> bool {
	p := &s.pixel
	p.block, p.scale = 0, 1
	block := pixel_block(s)
	if block <= 0 do return false
	w := c.int(math.ceil(s.screen.x / block))
	h := c.int(math.ceil(s.screen.y / block))
	if p.tex == nil || p.w != w || p.h != h {
		if p.tex != nil do sdl.DestroyTexture(p.tex)
		p.tex = sdl.CreateTexture(r, .RGBA32, .TARGET, w, h)
		if p.tex == nil do return false
		sdl.SetTextureScaleMode(p.tex, .NEAREST)
		p.w, p.h = w, h
	}
	p.block, p.scale = block, 1 / block
	sdl.SetTextureBlendMode(p.tex, {})
	sdl.SetRenderTarget(r, p.tex)
	sdl.SetRenderScale(r, p.scale, p.scale)
	sdl.SetRenderDrawColorFloat(r, 0, 0, 0, 1)
	sdl.RenderClear(r)
	return true
}

// Back to the screen, and stretch the target over it.
pixel_end :: proc(s: ^State, r: ^sdl.Renderer) {
	p := &s.pixel
	sdl.SetRenderScale(r, 1, 1)
	sdl.SetRenderTarget(r, nil)
	dst := sdl.FRect{0, 0, f32(p.w) * p.block, f32(p.h) * p.block}
	// A hit's knockback stretches the whole picture around Squishy for a
	// moment (juice.odin; both scales >= 1, so no edge shows).
	if k := impact_squash(s); k != {1, 1} {
		o := world_to_px(s, s.ball.pos)
		dst = {o.x - o.x * k.x, o.y - o.y * k.y, dst.w * k.x, dst.h * k.y}
	}
	// Underwater (juice.water_wave): the picture waves side to side, strip
	// by strip, like a heat shimmer (both edges overlap, so none shows).
	if a := water_wave_amp(s); a > 0 {
		STRIPS :: 64
		t := f32(s.frame_time)
		sh := f32(p.h) / STRIPS
		for i in 0 ..< STRIPS {
			src := sdl.FRect{0, f32(i) * sh, f32(p.w), sh}
			y := f32(i) / STRIPS
			off := a * math.sin(y * 14 + t * 3.2) - a
			d := sdl.FRect{dst.x + off * dst.w / (f32(p.w) * p.block), dst.y + dst.h * y, dst.w + 2 * a, dst.h / STRIPS + 1}
			sdl.RenderTexture(r, p.tex, &src, &d)
		}
	} else {
		sdl.RenderTexture(r, p.tex, nil, &dst)
	}
	p.scale = 1
}

// px the underwater wave moves the picture by now (0: dry, or off).
water_wave_amp :: proc(s: ^State) -> f32 {
	jt := &s.tuning.juice
	if !jt.on || jt.water_wave <= 0 || !s.ball.in_water || s.life.dying do return 0
	return jt.water_wave * max(s.px_per_pt, 1)
}

// The camera on the block grid (while pixelated), so the world moves whole
// blocks. Returns the camera to put back after drawing.
pixel_snap_camera :: proc(s: ^State) -> Vec2 {
	cam := s.camera
	if s.pixel.block > 0 {
		step := s.pixel.block / px_per_u(s)
		s.camera = {math.round(cam.x / step) * step, math.round(cam.y / step) * step}
	}
	return cam
}

// The PIX debug button: the next block size (0 = smooth).
cycle_pixel :: proc(s: ^State) {
	steps := PIXEL_STEPS
	next := steps[0]
	for v, i in steps {
		if v >= s.tuning.look.pixel {
			next = steps[(i + 1) % len(steps)]
			break
		}
	}
	s.tuning.look.pixel = next
}

// A 3x5 pixel font for digits (stamps like the kettlebell's "100"): each
// font pixel is a cell px square, so at the block size it's crisp blocks.
DIGITS_3X5 := [10][5]u8{
	{0b111, 0b101, 0b101, 0b101, 0b111}, // 0
	{0b010, 0b110, 0b010, 0b010, 0b111}, // 1
	{0b111, 0b001, 0b111, 0b100, 0b111}, // 2
	{0b111, 0b001, 0b011, 0b001, 0b111}, // 3
	{0b101, 0b101, 0b111, 0b001, 0b001}, // 4
	{0b111, 0b100, 0b111, 0b001, 0b111}, // 5
	{0b111, 0b100, 0b111, 0b101, 0b111}, // 6
	{0b111, 0b001, 0b010, 0b010, 0b010}, // 7
	{0b111, 0b101, 0b111, 0b101, 0b111}, // 8
	{0b111, 0b101, 0b111, 0b001, 0b111}, // 9
}

pixel_digits :: proc(r: ^sdl.Renderer, center: Vec2, str: string, cell: f32, col: [4]f32) {
	n := f32(len(str))
	o := center - Vec2{(n * 4 - 1) * cell * 0.5, 2.5 * cell}
	for ch, i in str {
		if ch < '0' || ch > '9' do continue
		rows := DIGITS_3X5[ch - '0']
		for row, y in rows do for x in 0 ..< 3 {
			if row & (0b100 >> uint(x)) == 0 do continue
			fill_rect(r, o + {(f32(i) * 4 + f32(x)) * cell, f32(y) * cell}, {cell, cell}, col)
		}
	}
}

// A thin outline's width in px: at least a whole block while pixelated, so
// it never falls between the target's texels and vanishes.
thin_line :: proc(s: ^State) -> f32 {
	return max(px_per_u(s) * 0.04, 1.5, s.pixel.block)
}
