/*
Points per inch on the device, so swipe lengths are physical (a full jump
is kick.full_jump_in inches of thumb on any phone).

iOS gives the model identifier ("iPhone16,1") and the screen's native scale
(pixels per point: 3 on most iPhones, less in Display Zoom). Pixels per
inch come from Apple's specs: nearly every iPhone with a 3x screen is 458
to 460 ppi, 2x iPhones are 326, the minis 476; iPads are 264 except the
minis (326). Unknown models fall back to those by scale.

The tuning's kick.pt_per_inch (160) was tuned by feel on Mark's iPhone,
a 460 ppi 3x one (153 pt per inch). So the real value is scaled to it:
kick.pt_per_inch * device / kick.pt_per_inch_ref. On a 153 pt-per-inch
iPhone that is exactly the old 160; a mini (159) gets about 166 and an
iPad (132) about 138, the same inches of thumb.
*/
package game

import "core:strings"

// Pixels per inch for models that differ from the default for their kind
// and scale.
@(private = "file")
PPI_EXCEPTIONS := [?]struct {
	model: string,
	ppi:   f32,
}{
	{"iPhone13,1", 476}, // 12 mini
	{"iPhone14,4", 476}, // 13 mini
	{"iPhone10,3", 458}, {"iPhone10,6", 458}, // X
	{"iPhone11,2", 458}, {"iPhone11,4", 458}, {"iPhone11,6", 458}, // XS, XS Max
	{"iPhone12,3", 458}, {"iPhone12,5", 458}, // 11 Pro, 11 Pro Max
	{"iPhone13,4", 458}, {"iPhone14,3", 458}, {"iPhone14,8", 458}, // 12/13 Pro Max, 14 Plus
	{"iPad11,1", 326}, {"iPad11,2", 326}, // iPad mini 5
	{"iPad14,1", 326}, {"iPad14,2", 326}, // iPad mini 6
	{"iPad16,1", 326}, {"iPad16,2", 326}, // iPad mini (A17 Pro)
}

// Screen points per inch for a model identifier at a native scale (pixels
// per point). 0 when it can't tell (desktop, scale unknown).
device_pt_per_inch :: proc(model: string, native_scale: f32) -> f32 {
	if native_scale <= 0 do return 0
	for e in PPI_EXCEPTIONS do if e.model == model do return e.ppi / native_scale
	ppi: f32
	switch {
	case strings.has_prefix(model, "iPad"):
		ppi = 264
	case strings.has_prefix(model, "iPhone"):
		ppi = native_scale > 2.5 ? 460 : 326
	case:
		return 0
	}
	// Display Zoom lowers the native scale (3 -> about 2.6): bigger points,
	// fewer per inch. ppi / native scale covers it.
	return ppi / native_scale
}

// Sets kick.pt_per_inch from the device's real points per inch (0 =
// unknown: the tuning's value stays).
apply_device_pt_per_inch :: proc(s: ^State, device: f32) {
	kt := &s.tuning.kick
	if device <= 0 || kt.pt_per_inch_ref <= 0 do return
	kt.pt_per_inch *= device / kt.pt_per_inch_ref
}
