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
}
