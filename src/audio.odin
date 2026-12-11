/*
Sound out: the game's synth (game/synth.odin) into an SDL audio stream.

There is no audio callback: each frame, on the main thread, audio_pump plays
the frame's sound events and renders just enough samples to keep the device
about AUDIO_AHEAD s ahead. Short enough that a jump's bloop lands with the
jump, long enough to cover a slow frame.
*/
package squishy

import "core:log"
import sdl "vendor:sdl3"

import "game"

AUDIO_AHEAD :: 0.012 // s queued ahead of the device (beyond this frame)

// The device's own buffer, in sample frames. SDL's default (1024 at 48 kHz,
// 3 buffers) adds ~64 ms; 256 frames (SDL keeps >= 15 ms queued: 6 buffers)
// adds ~32 ms.
AUDIO_FRAMES :: "256"

Audio :: struct {
	stream: ^sdl.AudioStream,
	check:  f32, // s to the next latency check
	synth:  game.Synth,
	buf:    [4096]f32,
}

audio_init :: proc(a: ^Audio, t: game.Sound_Tuning) {
	game.synth_init(&a.synth, t)
	sdl.SetHint(sdl.HINT_AUDIO_DEVICE_SAMPLE_FRAMES, AUDIO_FRAMES)
	spec := sdl.AudioSpec{format = .F32, channels = 1, freq = game.SYNTH_RATE}
	a.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, nil, nil)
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

audio_pump :: proc(a: ^Audio, g: ^game.State, dt: f32) {
	events := game.take_sfx(g)
	if a.stream == nil do return
	a.check -= dt
	if a.check <= 0 {
		a.check = 1 // (headphones come and go)
		g.audio_latency, g.audio_bluetooth = audio_latency()
	}
	sy := &a.synth
	sy.tuning = g.tuning.sound
	sy.bed = g.bed
	for e in events do game.synth_event(sy, e.kind, e.scale)
	queued := int(sdl.GetAudioStreamQueued(a.stream)) / size_of(f32)
	want := int((AUDIO_AHEAD + dt) * game.SYNTH_RATE) - queued
	for want > 0 {
		n := min(want, len(a.buf))
		game.synth_render(sy, a.buf[:n])
		sdl.PutAudioStreamData(a.stream, &a.buf[0], i32(n * size_of(f32)))
		want -= n
	}
}
