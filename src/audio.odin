/*
Sound out: the game's synth (game/synth.odin) into an SDL audio stream.

The synth runs on SDL's audio thread (the stream's get-callback), asked for
just what the device needs as it needs it. The main thread only hands over
each frame's sound events and beds, under a lock. (It used to render on the
main thread, about 12 ms ahead: a slow frame let the device run dry, and the
music stumbled, as if it slowed and caught up; Mark, 2026-12-13. Crackles
too.)
*/
package squishy

import "base:runtime"
import "core:c"
import "core:log"
import "core:sync"
import sdl "vendor:sdl3"

import "game"

// The device's own buffer, in sample frames. SDL's default (1024 at 48 kHz,
// 3 buffers) adds ~64 ms; 256 frames (SDL keeps >= 15 ms queued: 6 buffers)
// adds ~32 ms.
AUDIO_FRAMES :: "256"

Audio :: struct {
	stream:  ^sdl.AudioStream,
	check:   f32, // s to the next latency check
	synth:   game.Synth, // (the audio thread's)
	buf:     [4096]f32,
	ctx:     runtime.Context,
	// Handed over from the main thread, under lock.
	lock:    sync.Mutex,
	events:  [64]game.Sfx,
	event_n: int,
	bed:     game.Sound_Bed,
	tuning:  game.Sound_Tuning,
	// The hitch recorder's (written by the audio thread, taken each frame):
	feed_max_ns: u64, // the slowest callback's render
	feed_gap_ns: u64, // the longest gap between callbacks
	feed_buf_ns: u64, // how much sound the last callback asked for
	feed_last:   u64, // when the last callback began
}

audio_init :: proc(a: ^Audio, t: game.Sound_Tuning) {
	game.synth_init(&a.synth, t)
	a.tuning = t
	a.ctx = context
	sdl.SetHint(sdl.HINT_AUDIO_DEVICE_SAMPLE_FRAMES, AUDIO_FRAMES)
	spec := sdl.AudioSpec{format = .F32, channels = 1, freq = game.SYNTH_RATE}
	a.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, audio_feed, a)
	if a.stream == nil {
		log.warnf("no audio: %s", sdl.GetError()) // play on in silence
		return
	}
	sdl.ResumeAudioStreamDevice(a.stream)
}

audio_pause :: proc(a: ^Audio, paused: bool) {
	if a.stream == nil do return
	if paused {
		sdl.PauseAudioStreamDevice(a.stream)
		sdl.ClearAudioStream(a.stream)
	} else {
		sdl.ResumeAudioStreamDevice(a.stream)
	}
	sync.atomic_store(&a.feed_last, 0) // (the gap across a pause isn't a hitch)
}

// The audio thread's numbers since the last frame, for the hitch recorder.
audio_probe :: proc(a: ^Audio, p: ^game.Hitch_Probe) {
	p.feed_max = f64(sync.atomic_exchange(&a.feed_max_ns, 0)) / 1e6
	p.feed_gap = f64(sync.atomic_exchange(&a.feed_gap_ns, 0)) / 1e6
	p.feed_buf = f64(sync.atomic_load(&a.feed_buf_ns)) / 1e6
	p.feed_allocs = int(sync.atomic_exchange(&alloc_count.audio, 0))
}

// Each frame (main thread): hand the frame's sounds and beds over.
audio_pump :: proc(a: ^Audio, g: ^game.State, dt: f32) {
	events := game.take_sfx(g)
	if a.stream == nil do return
	a.check -= dt
	if a.check <= 0 {
		a.check = 1 // (headphones come and go; the platform caches it)
		g.audio_latency, g.audio_bluetooth = audio_latency()
	}
	sync.mutex_lock(&a.lock)
	for e in events {
		if a.event_n < len(a.events) {
			a.events[a.event_n] = e
			a.event_n += 1
		}
	}
	a.bed = g.bed
	a.tuning = g.tuning.sound
	sync.mutex_unlock(&a.lock)
}

// The audio thread: the device wants more. Take what the main thread
// handed over, then render exactly what's asked.
audio_feed :: proc "c" (userdata: rawptr, stream: ^sdl.AudioStream, additional_amount, total_amount: c.int) {
	a := (^Audio)(userdata)
	context = a.ctx
	on_audio_thread = true
	t0 := sdl.GetTicksNS()
	if last := sync.atomic_load(&a.feed_last); last > 0 && t0 - last > sync.atomic_load(&a.feed_gap_ns) {
		sync.atomic_store(&a.feed_gap_ns, t0 - last)
	}
	sync.atomic_store(&a.feed_last, t0)
	sy := &a.synth
	events: [64]game.Sfx
	n := 0
	sync.mutex_lock(&a.lock)
	sy.tuning = a.tuning
	sy.bed = a.bed
	n = a.event_n
	events = a.events
	a.event_n = 0
	sync.mutex_unlock(&a.lock)
	for e in events[:n] do game.synth_event(sy, e.kind, e.scale)
	want := int(additional_amount) / size_of(f32)
	for want > 0 {
		k := min(want, len(a.buf))
		game.synth_render(sy, a.buf[:k])
		sdl.PutAudioStreamData(stream, &a.buf[0], i32(k * size_of(f32)))
		want -= k
	}
	took := sdl.GetTicksNS() - t0
	if took > sync.atomic_load(&a.feed_max_ns) do sync.atomic_store(&a.feed_max_ns, took)
	sync.atomic_store(&a.feed_buf_ns, u64(additional_amount) / size_of(f32) * 1_000_000_000 / u64(game.SYNTH_RATE))
}

// Heap allocations, counted for the hitch recorder: a wrapper round the
// app's allocator. The audio thread's are counted apart (any there is a
// risk of a crackle).
Alloc_Count :: struct {
	backing:  runtime.Allocator,
	n, bytes: u64,
	audio:    u64,
}

alloc_count: Alloc_Count
@(thread_local) on_audio_thread: bool

counting_allocator :: proc(backing: runtime.Allocator) -> runtime.Allocator {
	alloc_count.backing = backing
	return {procedure = counting_allocator_proc, data = &alloc_count}
}

counting_allocator_proc :: proc(data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int, old_memory: rawptr, old_size: int, loc := #caller_location) -> ([]byte, runtime.Allocator_Error) {
	c := (^Alloc_Count)(data)
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		if on_audio_thread {
			sync.atomic_add(&c.audio, 1)
		} else {
			sync.atomic_add(&c.n, 1)
			sync.atomic_add(&c.bytes, u64(size))
		}
	}
	return c.backing.procedure(c.backing.data, mode, size, alignment, old_memory, old_size, loc)
}

alloc_counts :: proc() -> (n, bytes: int) {
	return int(sync.atomic_load(&alloc_count.n)), int(sync.atomic_load(&alloc_count.bytes))
}
