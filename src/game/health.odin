package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

import "../gestures"

/*
Health and the fail loop.

A hit (a bad bump off an enemy) wounds Squishy: the goo is
drawn smaller and dimmer, and for health.mercy s nothing hurts him (he
flickers and passes through enemies). The last hit (health.hits) splats
him (splat.odin): the goo bursts and sticks to everything, then flies back
and reforms him at the last checkpoint he touched, healed, with Hang Tap
ready. No lives, no game over.
Spikes (floor, ceiling, wall) kill in one hit, Mega Man X style
(health.spikes_kill; off = an ordinary hit), except during mercy.
Touching a checkpoint post makes it the respawn point and heals (once per
checkpoint: health.checkpoint_heals_once).
*/

Life :: struct {
	wounds:     int,
	mercy_t:    f32, // s left of mercy (no hurt)
	checkpoint: int, // 1 + the room checkpoint to respawn at; 0 = the room's start
	healed_at:  [MAX_CHECKPOINTS]bool, // checkpoints that have given their heal
	dying:      bool,
	dead_t:     f32, // s since the splat (real time)
	fade_in:    f32, // s left of the fade back in after reforming
	shrink:     f32, // drawn size = 1 - shrink (a spring: grows back with a wobble)
	shrink_v:   f32,
	drops:      [SPLAT_DROPS]Drop, // the splat (splat.odin)...
	flying:     bool, // ...on their way back to the checkpoint...
	fly_t:      f32,  // ...for this many s...
	fly_len:    f32,  // ...out of this many...
	fly_from:   Vec2, // ...the camera leaving from here...
	far:        bool, // ...or (too far to fly) the screen fades instead
	swirl:      f32,  // s held in a vortex's eye (water.vortex_flush of it flushes you)
}

can_hurt :: proc(s: ^State) -> bool {
	return !s.life.dying && s.life.mercy_t <= 0
}

wounded :: proc(s: ^State) -> bool {
	return s.life.wounds > 0 && !s.life.dying
}

// One hit. The knockback is the caller's.
hurt :: proc(s: ^State) {
	ht := &s.tuning.health
	s.life.wounds += 1
	s.life.mercy_t = ht.mercy
	s.ball.hit_flash = 0.3
	s.stats.ouches += 1
	impact(s, .Hurt, s.ball.pos, s.ball.vel)
	impact_knockback(s, s.ball.vel) // (the caller's knockback is already set)
	if s.life.wounds >= max(ht.hits, 1) {
		splat(s)
		return
	}
	buzz(s, .Hurt)
	note_input(s, "hurt: wounded")
}

respawn_point :: proc(s: ^State) -> Vec2 {
	r := s.tuning.ball.radius
	i := s.life.checkpoint - 1
	if i >= 0 && i < s.room.checkpoint_n do return s.room.checkpoints[i] - {0, r + 0.001}
	return s.room.start
}

respawn :: proc(s: ^State) {
	ht := &s.tuning.health
	p := respawn_point(s)
	cp := s.life.checkpoint
	s.ball = {pos = p, shock_fx = -1}
	camera_reset(s, p)
	healed := s.life.healed_at
	s.life = {checkpoint = cp, healed_at = healed, mercy_t = ht.respawn_mercy}
	// Every finger starts over (the touches during the splat were ignored).
	gestures.init(&s.recognizer, s.tuning.gestures)
	restore_crumbled(s)
	s.remains = {} // corpses outlast an enemy's respawn, not Squishy's
	reset_movers(s)
	reset_logic(s)
	note_input(s, "respawn")
}

// Real-time dt.
health_tick :: proc(s: ^State, dt: f32) {
	ht := &s.tuning.health
	l := &s.life
	b := &s.ball
	l.mercy_t = max(l.mercy_t - dt, 0)
	l.fade_in = max(l.fade_in - dt, 0)
	if l.dying {
		splat_tick(s, dt)
		return
	}

	// A pit: below the level's bottom.
	if level_fell(s) {
		splat(s)
		return
	}
	// A vortex's eye: held there long enough, it flushes you back to the
	// checkpoint, like a pit (Mark). A Shock inside blows you out first.
	if vortex_eye(s) do l.swirl += dt
	else do l.swirl = max(l.swirl - dt * 2, 0)
	if ft := s.tuning.water.vortex_flush; ft > 0 && l.swirl >= ft {
		note_input(s, "vortex: flushed")
		splat(s)
		return
	}

	// The wound's size: a spring, so healing grows him back with a wobble.
	want: f32 = l.wounds > 0 ? 1 - ht.wound_scale : 0
	l.shrink_v += ((want - l.shrink) * 220 - l.shrink_v * 14) * dt
	l.shrink = clamp(l.shrink + l.shrink_v * dt, -0.15, 0.6)

	// Spikes: one hit kills (health.spikes_kill, Mega Man X), else a hit
	// that throws you off them. Mercy protects you from them too.
	rad := s.tuning.ball.radius
	for i in 0 ..< s.room.spike_n {
		sp := s.room.spikes[i]
		q := closest_point(sp.area, b.pos)
		if linalg.length(q - b.pos) >= rad do continue
		if !can_hurt(s) do break
		c := sp.area
		side := b.pos.x < c.x + c.w * 0.5 ? f32(-1) : 1
		b.burst_t = 0
		if sp.point.y != 0 {
			b.vel = {side * ht.spike_knock * 0.35, sp.point.y * ht.spike_knock}
		} else {
			b.vel = {sp.point.x * ht.spike_knock, -ht.spike_knock * 0.5}
		}
		b.grounded = false
		if ht.spikes_kill do l.wounds = max(l.wounds, max(ht.hits, 1) - 1)
		hurt(s)
		break
	}

	// Checkpoints: go through the doorway (between the posts, under the
	// lintel) to respawn there; it heals. Landing on the lintel from above
	// doesn't count.
	for i in 0 ..< s.room.checkpoint_n {
		foot := s.room.checkpoints[i]
		dx := abs(b.pos.x - foot.x)
		dy := foot.y - b.pos.y // the doorway is CHECKPOINT_POST_H tall
		if dx > ht.checkpoint_reach * 0.5 || dy < -0.2 || dy > CHECKPOINT_POST_H - rad * 0.5 do continue
		if l.checkpoint != i + 1 {
			l.checkpoint = i + 1
			buzz(s, .Checkpoint)
			note_input(s, "checkpoint")
		}
		if l.wounds > 0 && !(ht.checkpoint_heals_once && l.healed_at[i]) {
			l.wounds = 0
			l.healed_at[i] = true
			note_input(s, "healed")
		}
	}
}

// Drawing --------------------------------------------------------------------

draw_spikes :: proc(r: ^sdl.Renderer, s: ^State) {
	for i in 0 ..< s.room.spike_n {
		sp := s.room.spikes[i]
		c := sp.area
		// Teeth along the base (the side they sit on), tips the other way.
		along := sp.point.y != 0 ? Vec2{1, 0} : Vec2{0, 1}
		length := sp.point.y != 0 ? c.w : c.h
		depth := sp.point.y != 0 ? c.h : c.w
		mid := Vec2{c.x + c.w * 0.5, c.y + c.h * 0.5}
		base := mid - sp.point * depth * 0.5 - along * length * 0.5
		// Two teeth per 1 u tile: thin at the base, steel, razor tips.
		n := max(int(math.round(length / SPIKE_TOOTH)), 1)
		w := length / f32(n)
		ppu := px_per_u(s)
		for k in 0 ..< n {
			p0 := base + along * (f32(k) * w + w * 0.14)
			p1 := base + along * (f32(k) * w + w * 0.86)
			tip_w := base + along * (f32(k) * w + w * 0.5) + sp.point * depth
			a, b, tip := world_to_px(s, p0), world_to_px(s, p1), world_to_px(s, tip_w)
			tri(r, a, tip, b, {0.32, 0.36, 0.42, 1}, {0.88, 0.92, 0.97, 1})
			// The lit edge and a cold-white glint at the point.
			thick_line(r, a, tip, max(ppu * 0.025, 1), {0.92, 0.96, 1, 0.85})
			soft_ellipse(r, tip, {ppu * 0.06, 0}, {0, ppu * 0.06}, {1, 1, 1, 0.9}, {1, 1, 1, 0})
		}
	}
}

SPIKE_TOOTH :: 0.5 // u: two teeth per 1 u tile

tri :: proc(r: ^sdl.Renderer, a, tip, b: Vec2, base, top: [4]f32) {
	fb := sdl.FColor{base.r, base.g, base.b, base.a}
	ft := sdl.FColor{top.r, top.g, top.b, top.a}
	verts := [3]sdl.Vertex{{position = {a.x, a.y}, color = fb}, {position = {tip.x, tip.y}, color = ft}, {position = {b.x, b.y}, color = fb}}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
}


CHECKPOINT_POST_H :: 1.6 // u: the doorway's height, foot to lintel
LINTEL_H :: 0.35
LINTEL_W :: 1.7
POST_W :: 0.32
POST_OFF :: 0.38 // u each post sits off the doorway's middle (the door is seen at an angle)

checkpoint_lintel :: proc(foot: Vec2) -> Rect {
	return {foot.x - LINTEL_W * 0.5, foot.y - CHECKPOINT_POST_H - LINTEL_H, LINTEL_W, LINTEL_H}
}

is_lintel :: proc(s: ^State, r: Rect) -> bool {
	for f in s.room.checkpoints[:s.room.checkpoint_n] do if checkpoint_lintel(f) == r do return true
	return false
}

// A checkpoint is a stone doorway seen half side-on: two posts and a
// lintel. Squishy goes through between the posts: in front of the back
// one (drawn here, before him) and behind the near one (draw_checkpoints_front,
// after him). Not yet reached, the doorway glows green; reached, the
// stones glow green and the doorway doesn't.
CHECKPOINT_GREEN :: [4]f32{0.45, 1, 0.7, 1}
STONE :: [4]f32{0.52, 0.55, 0.62, 1}

checkpoint_stone :: proc(s: ^State, i: int, shade: f32) -> [4]f32 {
	on := s.life.checkpoint == i + 1
	c := STONE * shade
	c.a = 1
	if on {
		k: f32 = 0.55 + 0.1 * math.sin(f32(s.frame_time) * 4)
		if s.tuning.health.checkpoint_heals_once && s.life.healed_at[i] do k *= 0.75 // its heal spent
		c.rgb = c.rgb * (1 - k) + CHECKPOINT_GREEN.rgb * k
	}
	return c
}

draw_checkpoints :: proc(r: ^sdl.Renderer, s: ^State) {
	ppu := px_per_u(s)
	for i in 0 ..< s.room.checkpoint_n {
		foot := s.room.checkpoints[i]
		on := s.life.checkpoint == i + 1
		// The back post: further off, so a bit higher up and darker.
		back := world_to_px(s, {foot.x + POST_OFF - POST_W * 0.5, foot.y - CHECKPOINT_POST_H - 0.05})
		fill_rect(r, back, Vec2{POST_W, CHECKPOINT_POST_H - 0.12} * ppu, checkpoint_stone(s, i, 0.7))
		if on {
			mid := world_to_px(s, foot - {0, CHECKPOINT_POST_H * 0.5})
			soft_ellipse(r, mid, {1.3 * ppu, 0}, {0, 1.3 * ppu}, {CHECKPOINT_GREEN.r, CHECKPOINT_GREEN.g, CHECKPOINT_GREEN.b, 0.18}, {CHECKPOINT_GREEN.r, CHECKPOINT_GREEN.g, CHECKPOINT_GREEN.b, 0})
		} else {
			// The doorway's glow: come through here.
			gl := 0.5 + 0.15 * math.sin(f32(s.frame_time) * 3)
			mid := world_to_px(s, foot - {0, CHECKPOINT_POST_H * 0.5})
			soft_ellipse(r, mid, {POST_OFF * 1.1 * ppu, 0}, {0, CHECKPOINT_POST_H * 0.55 * ppu}, {CHECKPOINT_GREEN.r, CHECKPOINT_GREEN.g, CHECKPOINT_GREEN.b, gl}, {CHECKPOINT_GREEN.r, CHECKPOINT_GREEN.g, CHECKPOINT_GREEN.b, 0})
		}
	}
}

// The near post and the lintel, over Squishy.
draw_checkpoints_front :: proc(r: ^sdl.Renderer, s: ^State) {
	ppu := px_per_u(s)
	for i in 0 ..< s.room.checkpoint_n {
		foot := s.room.checkpoints[i]
		near := world_to_px(s, {foot.x - POST_OFF - POST_W * 0.5, foot.y - CHECKPOINT_POST_H})
		fill_rect(r, near, Vec2{POST_W, CHECKPOINT_POST_H} * ppu, checkpoint_stone(s, i, 1))
		l := checkpoint_lintel(foot)
		fill_rect(r, world_to_px(s, {l.x, l.y}), Vec2{l.w, l.h} * ppu, checkpoint_stone(s, i, 0.9))
		fill_rect(r, world_to_px(s, {l.x, l.y}), Vec2{l.w, 0.08} * ppu, checkpoint_stone(s, i, 1.15)) // its lit top
	}
}

// Squishy's drawn size and how visible he is (mercy flicker).
ball_look :: proc(s: ^State) -> (center: Vec2, radius, alpha: f32) {
	rad := s.tuning.ball.radius * (1 - s.tuning.water.whirl_depth_cue * whirl_back(s)) // the back of a whirlpool's swing
	k := 1 - s.life.shrink
	alpha = 1
	if s.life.mercy_t > 0 && math.mod(f32(s.frame_time), 0.14) < 0.07 do alpha = 0.35
	// Smaller, but still sitting on what he sits on.
	return s.ball.pos + s.ball.snap + {0, rad * (1 - k)}, rad * k, alpha
}

// The fade to and from the checkpoint, over everything but the overlay.
draw_fade :: proc(r: ^sdl.Renderer, s: ^State) {
	ht := &s.tuning.health
	k: f32
	l := &s.life
	fade := max(ht.fade_time, 0.01)
	if l.dying && l.flying && l.far {
		// Too far to fly: out, a cut to the checkpoint, and back in.
		k = l.fly_t < fade ? l.fly_t / fade : 1 - clamp((l.fly_t - fade) / fade, 0, 1)
	} else if l.fade_in > 0 {
		k = l.fade_in / fade
	}
	if k > 0 do fill_rect(r, {0, 0}, s.screen, {0.02, 0.03, 0.06, k})
}

// Health pips, top left beside the notch: full goo per hit left.
draw_health :: proc(r: ^sdl.Renderer, s: ^State) {
	ht := &s.tuning.health
	pt := s.px_per_pt
	lt := &s.tuning.look
	left := s.life.dying ? 0 : max(ht.hits - s.life.wounds, 0)
	for i in 0 ..< max(ht.hits, 1) {
		c := Vec2{(24 + s.safe[0] + f32(i) * 26) * pt, 20 * pt} // sideways, in from the island's side
		if i < left {
			soft_ellipse(r, c, {9 * pt, 0}, {0, 9 * pt}, lt.color_rim, lt.color_core)
		} else {
			ring(r, c, 9 * pt, {1, 1, 1, 0.35})
		}
	}
}
