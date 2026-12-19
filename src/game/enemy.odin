/*
Dummy enemies: they pace between two x positions, take kicks, flash, fly,
and come back a moment after they're defeated. A spiked one can't be rammed
(touching it bumps you off); kicking still works.

Touching a plain enemy at ball.speed_hit or faster hurts it ("speed is an
attack", without a charge move); slower, it just bumps you away. There is no
a bad bump is a hit (health.odin); the overlay counts them as "ouch".
*/
package game

import "core:math"
import "core:math/linalg"

MAX_ENEMIES :: 32

Enemy :: struct {
	alive:      bool,
	spiked:     bool,
	pos, vel:   Vec2,
	home:       Vec2,
	x0, x1:     f32, // patrol range
	facing:     f32,
	hp:         int,
	stun:       f32, // s
	flash:      f32, // s of hit flash
	respawn:    f32, // s until it comes back
	contact_cd: f32,
	saw:        int, // the seesaw it's standing on (+1; 0 none)
	ground:     bool, // standing on something (a knocked one skids only then)
	fish:       bool, // a Lake fish (fish_tick): swims after you, can't be hurt
	flit:       bool, // a Flit (flit_tick): hovers in one spot on dragonfly wings
	roll:       f32,  // a frozen fish rolls belly-up: 0 upright → 1 belly-up (deaths.odin; drawing)
	aim:        bool, // a stomp aim spot (the smoothie ladder): a near-miss fall is drawn onto it (kick.stomp_aim)
	popped:     bool, // slid under and popped up (kick.slide_pop): the next hit before it lands does 1 extra HP
	tier:       Flit_Tier, // a Flit's colour: what kills it, and how it flies
	path:       [3]Vec2, // a Flit's fixed flight (world): path[0] (= home) to path[path_n - 1] and back again...
	path_n:     int,     // ...over this many points (0 or 1: it hovers in its spot)...
	period:     f32,     // ...s for the round trip, eased at each end
	awake:      bool,    // a red Flit is chasing you (asleep, it hovers in its spot)
}

/*
Flit tiers (Mark, 2026-12-18/19):
- Green: touching it hurts; a kick, a stomp or any other attack pops it.
- Yellow: armoured. Only Hang Tap moves (the burst after a Hang Tap) and air
  dashes pop it. A stomp, a down kick (S swipe) or a double jump just
  bounces off it, unhurt (a stepping stone); a kick or a ram clinks off.
  Touching it otherwise hurts.
- Red: chases you (steers after you, slides along walls; no pathfinding) and
  keeps its distance from the rest of its swarm; it dies like a green one.
Green and yellow ones may fly a fixed path, there and back again.
*/
Flit_Tier :: enum u8 {
	Green,
	Yellow,
	Red,
}

spawn_enemy :: proc(s: ^State, e: Enemy) {
	for &slot in s.enemies {
		if slot.alive || slot.home != {} do continue
		slot = e
		slot.alive = true
		slot.home = e.pos
		slot.hp = enemy_max_hp(s, &slot)
		slot.facing = 1
		return
	}
}

enemies_tick :: proc(s: ^State, dt: f32) {
	et := &s.tuning.enemy
	stomp_magnet(s, dt)
	for &e in s.enemies {
		if e.home == {} do continue
		if !e.alive {
			e.respawn -= dt
			if e.respawn <= 0 {
				e.alive = true
				e.pos, e.vel = e.home, {}
				e.hp = enemy_max_hp(s, &e)
				e.flash = 0.3
				e.awake = false
			}
			continue
		}
		e.stun = max(e.stun - dt, 0)
		e.flash = max(e.flash - dt, 0)
		e.contact_cd = max(e.contact_cd - dt, 0)
		if e.fish {
			fish_tick(s, &e, dt)
			continue
		}
		if e.flit {
			flit_tick(s, &e, dt)
			continue
		}

		e.vel.y += s.tuning.ball.gravity * dt
		slipping := e.saw > 0 && seesaw_enemy(s, &e, dt)
		if slipping {
			// Lost its footing on a tipped seesaw: it slides, no pacing.
		} else if e.stun == 0 {
			if e.pos.x < e.x0 do e.facing = 1
			if e.pos.x > e.x1 do e.facing = -1
			e.vel.x += (e.facing * et.speed - e.vel.x) * min(8 * dt, 1)
		} else if e.ground {
			e.vel.x *= 1 - min(2 * dt, 1)
		}
		e.pos += e.vel * dt
		contacts: [MAX_CONTACTS]Contact
		n := collide_circle(s, &e.pos, &e.vel, et.radius, contacts[:], 0.3, 6)
		e.saw, e.ground = 0, false
		for c in contacts[:n] {
			if c.normal.y < -0.6 do e.ground = true
			if abs(c.normal.x) > 0.6 && e.stun == 0 do e.facing = math.sign(c.normal.x)
			if c.saw >= 0 && c.normal.y < -0.6 do e.saw = c.saw + 1
		}
		if e.ground && e.popped do e.popped = false // landed: the set-up is over
		// Spikes finish off any enemy (knock one in).
		for sp in s.room.spikes[:s.room.spike_n] {
			if linalg.length(closest_point(sp.area, e.pos) - e.pos) < et.radius {
				e.hp = 0
				e.alive = false
				e.respawn = et.respawn
				s.stats.defeated += 1
				buzz(s, .Enemy_Hit)
				impact(s, .Hazard, e.pos)
				enemy_pop(s, e, {0, -1})
				break
			}
		}
		if !e.alive do continue

		touch_enemy(s, &e)
	}
}

// An enemy's body: a Flit's is smaller than the walkers'.
enemy_radius :: proc(s: ^State, e: Enemy) -> f32 {
	return e.flit ? s.tuning.enemy.flit_radius : s.tuning.enemy.radius
}

// The Flit (Mark's, 2026-12-18): a dot on four dragonfly wings, slightly
// smaller than Squishy, hovering in its spot or flying its fixed path (no
// gravity, no pacing); a red one chases you (red_flit_tick). It takes hits
// like a Smoothie (a yellow one only from special attacks: flit_guarded)
// and gives the same pops (a stomp, a down dash, a kick); touching it
// otherwise hurts. Knocked by a hit that doesn't finish it, it eases back.
flit_tick :: proc(s: ^State, e: ^Enemy, dt: f32) {
	et := &s.tuning.enemy
	if e.tier == .Red {
		red_flit_tick(s, e, dt)
	} else {
		want := flit_spot(s, e^) + {0, math.sin(f32(s.world_time) * 2.6 + e.home.x) * et.flit_bob}
		e.vel *= 1 - min(4 * dt, 1)
		e.pos += e.vel * dt
		e.pos += (want - e.pos) * min(et.flit_home * dt, 1)
	}
	flit_make_room(s, e)
	if s.ball.pos.x != e.pos.x do e.facing = math.sign(s.ball.pos.x - e.pos.x) // (it watches you)
	touch_enemy(s, e)
}

// Where a Flit flying a fixed path is now: from path[0] to its last point
// and back, slowing into each end (a round trip every period s).
flit_spot :: proc(s: ^State, e: Enemy) -> Vec2 {
	if e.path_n < 2 || e.period <= 0 do return e.home
	f := 0.5 - 0.5 * math.cos(math.TAU * f32(s.world_time) / e.period)
	pts := e.path
	return path_at(pts[:e.path_n], f)
}

// The point a fraction f (0 to 1) of the way along a path, by length.
path_at :: proc(pts: []Vec2, f: f32) -> Vec2 {
	total: f32
	for i in 1 ..< len(pts) do total += linalg.length(pts[i] - pts[i - 1])
	left := clamp(f, 0, 1) * total
	for i in 1 ..< len(pts) {
		seg := linalg.length(pts[i] - pts[i - 1])
		if left <= seg || i == len(pts) - 1 do return pts[i - 1] + (pts[i] - pts[i - 1]) * (seg > 0 ? min(left / seg, 1) : 0)
		left -= seg
	}
	return pts[0]
}

// The red Flit: asleep in its spot till you come within red_wake (then its
// swarm wakes with it), then it steers after you (turning at red_turn, so a quick dodge overshoots it),
// keeping red_space from the rest of its swarm and sliding along walls.
// Past red_leash, out of its x0..x1 (if it has one), or once you've
// splatted, it flies home and sleeps.
red_flit_tick :: proc(s: ^State, e: ^Enemy, dt: f32) {
	et := &s.tuning.enemy
	b := &s.ball
	to := b.pos - e.pos
	home_turf := e.x1 <= e.x0 || b.pos.x >= e.x0 && b.pos.x <= e.x1 // (x0..x1: where it hunts you)
	if !e.awake && !s.life.dying && home_turf && linalg.length(to) < et.red_wake {
		// It wakes, and its swarm with it (any red Flit asleep close by).
		e.awake = true
		for &o in s.enemies do if o.alive && o.flit && o.tier == .Red && linalg.length(o.home - e.home) < 6 do o.awake = true
	}
	if e.awake && (s.life.dying || !home_turf || linalg.length(to) > et.red_leash) do e.awake = false
	want: Vec2
	if e.awake {
		want = linalg.normalize0(to) * et.red_speed
	} else {
		home := e.home + {0, math.sin(f32(s.world_time) * 2.6 + e.home.x) * et.flit_bob}
		back := home - e.pos
		want = linalg.normalize0(back) * min(et.red_speed, linalg.length(back) * et.flit_home)
	}
	// The swarm spreads out: each one steers away from the others close by.
	for &o in s.enemies {
		if &o == e || !o.alive || !o.flit || o.tier != .Red do continue
		v := e.pos - o.pos
		d := linalg.length(v)
		if d < et.red_space && d > 1e-4 do want += v / d * (et.red_space - d) / et.red_space * et.red_speed * 2
	}
	if e.stun > 0 do want = {}
	e.vel += (want - e.vel) * min(et.red_turn * dt, 1)
	e.pos += e.vel * dt
	contacts: [MAX_CONTACTS]Contact
	collide_circle(s, &e.pos, &e.vel, et.flit_radius, contacts[:], 0, 6) // (along walls, not through them)
}

// No two enemies overlap (Mark): a Flit pressed into another enemy's body
// is pushed back out of it (it gives way; the other one doesn't).
flit_make_room :: proc(s: ^State, e: ^Enemy) {
	for &o in s.enemies {
		if &o == e || !o.alive || o.home == {} do continue
		v := e.pos - o.pos
		d := linalg.length(v)
		gap := enemy_radius(s, e^) + enemy_radius(s, o) + 0.1
		if d >= gap do continue
		n := d > 1e-4 ? v / d : Vec2{0, -1}
		e.pos += n * (gap - d)
		if linalg.dot(e.vel, n) < 0 do e.vel -= n * linalg.dot(e.vel, n)
	}
}

// A yellow Flit shrugs off everything but a special attack: a Hang Tap
// move (the burst after a Hang Tap), an air dash, or a thump.
flit_guarded :: proc(s: ^State, e: Enemy, special: bool) -> bool {
	return e.flit && e.tier == .Yellow && !special && !special_attack(s)
}

// Squishy is mid special attack (what a yellow Flit gives way to).
special_attack :: proc(s: ^State) -> bool {
	b := &s.ball
	return b.burst_t > 0 || b.dash_t > 0 && !b.grounded || b.thump
}

enemy_max_hp :: proc(s: ^State, e: ^Enemy) -> int {
	return max(e.spiked ? s.tuning.enemy.hp_spiked : s.tuning.enemy.hp_plain, 1)
}

// Returns false when it shrugged the hit off (a fish; a yellow Flit
// without a special attack: it clinks and is knocked a little, unhurt).
// special: the hit is a special attack (a thump, after b.thump is cleared).
hit_enemy :: proc(s: ^State, i: int, dir: Vec2, special := false) -> bool {
	e := &s.enemies[i]
	et := &s.tuning.enemy
	if e.fish do return false // (nothing hurts a fish)
	if flit_guarded(s, e^, special) {
		e.vel = dir * 2
		e.flash = 0.12
		e.contact_cd = et.contact_cd
		impact(s, .Hit, e.pos, dir)
		hit_bits(s, e^, dir)
		buzz(s, .Enemy_Bounce)
		return false
	}
	e.hp -= e.popped ? 2 : 1 // popped up by a slide: a head-butt (or any hit) does 1 extra
	e.popped = false
	e.vel = dir * s.tuning.kick.enemy_knock + Vec2{0, -4}
	e.stun = et.stun
	e.flash = 0.15
	e.contact_cd = et.contact_cd
	if e.hp <= 0 {
		e.alive = false
		e.awake = false
		e.respawn = e.flit && e.tier == .Red ? et.red_respawn : et.respawn
		s.stats.defeated += 1
	}
	impact(s, e.hp <= 0 ? .Kill : .Hit, e.pos, dir)
	chain_hit(s) // an air attack: the chain's next tone (flair.odin)
	if e.hp <= 0 do enemy_pop(s, e^, dir) // the fruit pops (deaths.odin)
	else do hit_bits(s, e^, dir)
	return true
}

// The ball touching an enemy's body (not a kick).
touch_enemy :: proc(s: ^State, e: ^Enemy) {
	b := &s.ball
	bt := &s.tuning.ball
	v := b.pos - e.pos
	d := linalg.length(v)
	if d >= ball_radius(s) + enemy_radius(s, e^) || d < 1e-5 do return
	n := v / d
	if e.contact_cd > 0 do return
	if e.fish && e.stun > 0 do return // frozen: swim past it
	e.contact_cd = s.tuning.enemy.contact_cd
	if e.fish {
		// Nothing you do hurts a fish; touching one hurts you.
		bump_off(s, n)
		return
	}

	idx := 0
	for &other, i in s.enemies do if &other == e do idx = i
	kt := &s.tuning.kick

	// Flying the disc into it: back to a ball. A plain one takes a hit, like
	// a kick, and you bounce off; a spiked one hurts you (an ouch).
	if b.form == .Disc && s.tuning.disc.hits_enemies {
		set_form(s, .Ball)
		if e.spiked {
			bump_off(s, n)
		} else {
			hit_enemy(s, idx, linalg.normalize0(-n))
			b.burst_t = 0
			b.vel = n * bt.bump + Vec2{0, -bt.bump * 0.5}
			if !b.grounded && kt.enemy_refresh do refresh_air_moves(s)
			log_event(s, Kick_Kind.Enemy, e.pos, -n)
			look_impact(&s.look, n, 12, s.tuning.look)
			buzz(s, .Enemy_Hit)
		}
		return
	}

	// Thumping down onto it: hurt it and bounce up (spiked: bounce off
	// unhurt, unless thump_hits_spiked).
	if b.thump {
		b.thump = false
		if !e.spiked || kt.thump_hits_spiked {
			hit_enemy(s, idx, {0, 1}, special = true)
			log_event(s, Kick_Kind.Thump, e.pos, {0, 1})
			buzz(s, .Enemy_Hit)
		}
		b.vel = {0, -kt.attack_pop} // about a full jump
		start_jump(s)
		if kt.enemy_refresh do refresh_air_moves(s)
		return
	}
	if e.flit && e.tier == .Yellow && b.burst_t > 0 && !(b.dash_t > 0 && !b.grounded && kt.dash_hits) {
		// A Hang Tap move (a high jump, a burst) into a yellow Flit: it
		// pops, and the burst flies on through it; the hang comes back.
		hit_enemy(s, idx, linalg.normalize0(-n))
		if kt.plow_refreshes_hang do b.used_hang = false
		log_event(s, Kick_Kind.Enemy, e.pos, linalg.normalize0(-n))
		buzz(s, .Enemy_Hit)
		return
	}
	// A double jump rising into it: hurt it and keep climbing (an enemy
	// ladder); the hang and double jump come back.
	if b.double_attack && b.vel.y < 0 && !e.spiked && kt.double_jump_attacks {
		if !hit_enemy(s, idx, {0, -1}) {
			yellow_bounce_down(s, n) // a yellow Flit: bounced off it
			return
		}
		b.burst_t = 0
		b.vel.y = min(b.vel.y, -kt.double_jump_speed)
		b.used_double, b.used_hang = false, false
		log_event(s, Kick_Kind.Enemy, e.pos, {0, -1})
		buzz(s, .Enemy_Bounce)
		return
	}
	dashing := b.dash_t > 0 && !b.grounded && kt.dash_hits
	if !e.spiked && dashing && b.dash_dir.y > 0.5 {
		// A downward air dash: hurt it and pop off diagonally, about as high
		// as a full jump.
		hit_enemy(s, idx, b.dash_dir)
		b.dash_t = 0
		b.vel = {math.sign(b.dash_dir.x) * kt.dash_pop_side, -kt.attack_pop}
		start_jump(s)
		if kt.enemy_refresh do refresh_air_moves(s)
		log_event(s, Kick_Kind.Enemy, e.pos, b.dash_dir)
		buzz(s, .Enemy_Hit)
		return
	}
	if !e.spiked && dashing {
		// A sideways air dash plows straight through it, and the hang comes
		// back.
		hit_enemy(s, idx, b.dash_dir)
		if kt.plow_refreshes_hang do b.used_hang = false
		log_event(s, Kick_Kind.Enemy, e.pos, b.dash_dir)
		buzz(s, .Enemy_Hit)
		// A Hang Tap dash (its burst) plowing through: a rumble.
		if b.burst_t > 0 && !b.bumped && s.tuning.juice.on do buzz(s, .Pierce)
		return
	}
	if e.popped && n.y > 0.3 {
		// A head-butt: it was slid under and popped up, and Squishy is
		// under it (jumping into it, or it falling on him).
		hit_enemy(s, idx, {0, -1})
		b.burst_t = 0
		if b.vel.y < 0 do b.vel.y *= 0.5 // a bonk takes some of the rise
		look_impact(&s.look, {0, 1}, 12, s.tuning.look)
		log_event(s, Kick_Kind.Enemy, e.pos, {0, -1})
		buzz(s, .Enemy_Hit)
		return
	}
	if !e.spiked && b.form == .Duck && abs(b.vel.x) >= kt.slide_pop_speed && kt.slide_pop > 0 && !e.popped && !(e.flit && e.tier == .Yellow) {
		// A duck slide under it (Mark): it's hurt and popped up into the
		// air (a 1 HP one isn't finished off: it's set up), and Squishy
		// slides on underneath. A hit before it lands does 1 extra HP.
		e.hp = max(e.hp - 1, 1)
		e.popped = true
		e.vel = {b.vel.x * 0.3, -kt.slide_pop}
		e.stun = s.tuning.enemy.stun + 2 * kt.slide_pop / s.tuning.ball.gravity
		e.flash = 0.15
		e.contact_cd = 0.15 // (soon touchable again: the head-butt)
		e.ground = false
		impact(s, .Hit, e.pos, {0, -1})
		hit_bits(s, e^, {0, -1})
		log_event(s, Kick_Kind.Enemy, e.pos, {0, -1})
		buzz(s, .Enemy_Bounce)
		return
	}
	if !e.spiked && b.vel.y > 0 && n.y < -0.5 && !b.grounded {
		// Landing on top of it (a jump, a hop, a fall): a stomp. It's hurt
		// and you pop off its top, a hop's worth (kick.stomp_pop); the air
		// moves come back.
		hit_enemy(s, idx, {0, 1})
		b.burst_t = 0
		b.vel = {b.vel.x, -kt.stomp_pop}
		start_jump(s)
		if kt.enemy_refresh do refresh_air_moves(s)
		log_event(s, Kick_Kind.Enemy, e.pos, {0, 1})
		look_impact(&s.look, {0, 1}, 14, s.tuning.look)
		buzz(s, .Enemy_Bounce)
		return
	}
	if e.popped do return // up in the air, set up: harmless till it lands
	if !e.spiked && b.used_double && b.vel.y < 0 && n.y > 0.4 && bt.speed_hit > 0 && speed(b.vel) >= bt.speed_hit {
		if flit_guarded(s, e^, false) {
			hit_enemy(s, idx, {0, -1}) // (a clink)
			yellow_bounce_down(s, n)
			return
		}
		// A double jump rising into it fast enough to ram counts as a kick
		// (an implicit one, drawn as a kick upward): it's hurt and knocked
		// away, and you keep climbing, no knockback. (A slower plain double
		// jump still doesn't attack: double_jump_attacks_need_hang.)
		hit_enemy(s, idx, {0, -1})
		look_kick(&s.look, {0, -1}, 1, s.tuning.look)
		log_event(s, Kick_Kind.Enemy, e.pos, {0, -1})
		buzz(s, .Enemy_Hit)
		return
	}
	if !e.spiked && bt.speed_hit > 0 && speed(b.vel) >= bt.speed_hit {
		// Rammed at speed: it takes the hit and you pop back off it (only
		// a sideways air dash goes through).
		hit_enemy(s, idx, linalg.normalize0(-n))
		b.burst_t = 0
		b.vel = {n.x * kt.ram_recoil + b.vel.x * 0.3, min(b.vel.y, -kt.ram_pop)}
		b.grounded = false
		impact_knockback(s, b.vel)
		log_event(s, Kick_Kind.Enemy, e.pos, linalg.normalize0(-n))
		look_impact(&s.look, n, 12, s.tuning.look)
		buzz(s, .Enemy_Hit)
		return
	}
	bump_off(s, n)
}

// A double jump bounced off a yellow Flit from under it: the climb's over,
// and you drop back away from it, unhurt.
yellow_bounce_down :: proc(s: ^State, n: Vec2) {
	b := &s.ball
	b.burst_t = 0
	b.double_attack = false
	b.vel = {b.vel.x * 0.5 + n.x * 2, max(n.y, 0.3) * s.tuning.ball.bump}
	look_impact(&s.look, n, 10, s.tuning.look)
}

// A thump landed: every enemy within thump_radius of the ball's surface is
// hurt (spiked ones only with thump_hits_spiked).
thump_land :: proc(s: ^State) {
	kt := &s.tuning.kick
	look_impact(&s.look, {0, -1}, 20, s.tuning.look)
	buzz(s, .Thump_Land)
	impact(s, .Thump, s.ball.pos)
	if kt.thump_radius <= 0 do return
	boss_thump_land(s) // (Smalls close by pop too)
	for &e, i in s.enemies {
		if !e.alive || e.fish || e.spiked && !kt.thump_hits_spiked do continue
		gap := linalg.length(e.pos - s.ball.pos) - ball_radius(s) - s.tuning.enemy.radius
		if gap > kt.thump_radius do continue
		hit_enemy(s, i, linalg.normalize0(e.pos - s.ball.pos + {0, -0.5}), special = true)
		log_event(s, Kick_Kind.Thump, e.pos, {0, 1})
	}
}

// Bumped off an enemy, away along n: a hit (health.odin). During mercy
// you pass through instead.
bump_off :: proc(s: ^State, n: Vec2) {
	if !can_hurt(s) do return
	b := &s.ball
	bt := &s.tuning.ball
	b.burst_t = 0
	b.vel = n * bt.bump + Vec2{0, -bt.bump * 0.5}
	hurt(s)
}

/*
Nibbly, the Lake fish (Mark's third enemy): it lives in one pool of water and swims
after Squishy while he's in that water, turning slowly (enemy.fish_turn),
so a quick dodge makes it overshoot. It can't be defeated: nothing hurts
it, and touching it hurts you. The Shock freezes it for enemy.fish_stun s
(frozen, it's harmless): the way past is to escape. Once you're out of its
water it drifts home.
*/
fish_tick :: proc(s: ^State, e: ^Enemy, dt: f32) {
	et := &s.tuning.enemy
	b := &s.ball
	w, ok := water_at(s, e.home)
	if !ok {
		e.alive = false // (no water: no fish)
		return
	}
	jt := &s.tuning.juice
	float := jt.on ? jt.fish_float : 0
	zapping := fish_zapping(s, e^)
	if zapping do float = 0 // (it floats up once the zap's over)
	e.roll = clamp(e.roll + (e.stun > 0 && !zapping && jt.on && jt.fish_float > 0 ? dt : -dt) / 0.35, 0, 1)
	if e.stun > 0 {
		// Frozen: it stops dead where the Shock caught it, rolls belly-up
		// and floats up (juice.fish_float) till it thaws.
		e.vel.x -= e.vel.x * min(6 * dt, 1)
		e.vel.y += (-float - e.vel.y) * min(6 * dt, 1)
	} else {
		chase := in_rect(w, b.pos) && !s.life.dying
		target := chase ? b.pos : e.home
		to := target - e.pos
		want := linalg.normalize0(to) * (chase ? et.fish_speed : min(et.fish_home, linalg.length(to) * 2))
		if !chase && linalg.length(to) < 0.2 do want = {0, 0.25 * math.sin(f32(s.world_time) * 2)} // idling: a slow bob
		e.vel += (want - e.vel) * min(et.fish_turn * dt, 1)
		if abs(e.vel.x) > 0.3 do e.facing = math.sign(e.vel.x)
	}
	e.pos += e.vel * dt
	// It stays under the surface, in its own water, out of the walls.
	m := et.radius
	e.pos.x = clamp(e.pos.x, w.x + m, w.x + w.w - m)
	e.pos.y = clamp(e.pos.y, w.y + m * 1.2, w.y + w.h - m)
	contacts: [MAX_CONTACTS]Contact
	collide_circle(s, &e.pos, &e.vel, m, contacts[:], 0, 6)
	touch_enemy(s, e)
}

// The smoothie ladder's stomp aim (Mark's line: jump in, bounce off the
// roof, stomp the first, chain onto the second): falling onto one of its
// Smoothies (Enemy.aim), a near miss (within kick.stomp_aim u past its
// edge, at most 3 u above it) is drawn sideways onto its top. Only there:
// everywhere else it opened lesson locks.
stomp_magnet :: proc(s: ^State, dt: f32) {
	b := &s.ball
	reach := s.tuning.kick.stomp_aim
	if reach <= 0 || b.grounded || b.vel.y <= 0 || b.thump || b.form != .Ball || s.life.dying do return
	best: ^Enemy
	for &e in s.enemies {
		if !e.alive || !e.aim || e.spiked || e.fish do continue
		dy := e.pos.y - b.pos.y
		if dy <= 0 || dy > 3 do continue
		if abs(e.pos.x - b.pos.x) > ball_radius(s) + enemy_radius(s, e) + reach do continue
		if best == nil || abs(e.pos.x - b.pos.x) < abs(best.pos.x - b.pos.x) do best = &e
	}
	if best == nil do return
	b.pos.x += (best.pos.x - b.pos.x) * min(8 * dt, 1)
}
