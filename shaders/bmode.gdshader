shader_type canvas_item;
// Procedural in-plane B-mode image. Every pixel is turned into a point in the phantom (mm), so the
// speckle, the needle and the nerve stay fixed in the tissue as the probe moves over them.
// Image coordinates: s = lateral (mm, 0 at the probe centre), t = depth (mm).

uniform float width_mm = 38.0;
uniform float depth_mm = 34.0;
uniform vec3 origin = vec3(0.0);
uniform vec3 axis_u = vec3(1.0, 0.0, 0.0);
uniform vec3 axis_n = vec3(0.0, 1.0, 0.0);
uniform vec3 axis_w = vec3(0.0, 0.0, 1.0);
// Direction the sound travels, for needle reflection (heel-toe tilts it more than the image).
uniform vec3 beam_w = vec3(0.0, 0.0, 1.0);
uniform float compression = 0.95;
// Curved probe: radius of its face (mm, 0 = a flat, linear probe) and half the angle it covers. The
// scan lines fan out, s runs along the face, and width_mm is the length of the face.
uniform float curve_r = 0.0;
uniform float curve_half = 0.0;
uniform float focus_mm = 15.0;
uniform float sigma0 = 0.45;
uniform float sigma_growth = 0.05;
// Gain setting as a brightness shift (0 = the starting gain). The picture is already log-compressed,
// so turning gain up adds brightness to everything, noise included.
uniform float gain_shift = 0.0;
// Transmit frequency (MHz), tissue attenuation (dB per cm per MHz, one way), the there-and-back loss
// (dB) the machine can make up for, and how many dB beyond that it takes for structures to be lost.
uniform float freq_mhz = 12.0;
uniform float atten_db = 0.5;
uniform float loss_limit_db = 42.0;
uniform float fade_span_db = 30.0;
// Size of the finest detail compared with the highest frequency (1 = finest): wavelength ratio.
uniform float coarse = 1.0;
uniform float contact = 1.0;

uniform vec3 path_pts[17];
uniform int path_n = 2;
uniform vec3 needle_dir = vec3(1.0, 0.0, 0.0);
uniform vec3 needle_tip = vec3(0.0, 0.0, 10.0);
uniform float needle_spec = 0.5;
uniform float needle_present = 1.0;
// Bevel: how far the near wall stops short of the tip, the gap between the walls on screen (mm), and
// how much flatter than the shaft the bevel line looks.
uniform float bevel_len = 1.4;
uniform float bevel_gap = 0.6;
uniform float bevel_flatten = 0.35;
// Needle angles (degrees to the probe face) over which the shaft breaks into bars, and their spacing.
uniform vec2 bar_angles = vec2(26.0, 37.0);
uniform float bar_step = 0.55;
uniform float push = 0.0;
// Look of a needle crossing the beam (out of plane): a short upright stack of bars. Width, height
// over the shaft, height at the tip, bar spacing (all mm).
uniform vec4 cross_look = vec4(1.4, 3.4, 1.8, 0.4);

uniform vec3 nerve_c = vec3(12.0, 0.0, 22.0);
uniform float nerve_r = 3.0;
uniform vec2 nerve_scale = vec2(1.0, 1.0); // squashed a little by pressure
uniform vec3 artery_c = vec3(17.5, 0.0, 26.5);
uniform vec2 artery_r = vec2(2.0, 2.0); // half-width, half-height (flattens partly)
uniform vec3 vein_c = vec3(15.5, 0.0, 18.5);
uniform vec2 vein_r = vec2(2.6, 2.6); // half-width, half-height (flattens with pressure)
uniform vec3 vein2_c = vec3(0.0, 0.0, -50.0);
uniform vec2 vein2_r = vec2(0.01, 0.01);
// Tissue layers (after the antecubital fossa clip): bright fascial strands near the skin, darker muscle deeper.
uniform float fascia_top = 1.5;
uniform float fascia_bottom = 8.5;
uniform float fascia_strength = 0.0;
uniform float muscle_from = 99.0;
uniform float muscle_dark = 0.0;
uniform float frame_seed = 0.0;
// Shifts only the speckle out of plane as the probe slides along, so the grain changes (shimmers).
uniform float speckle_shift = 0.0;
// 2 = full point-spread averaging (10 samples), 1 = lighter for phones (6 samples).
uniform int psf_half = 2;

// Colour flow. The box is left, top, right, bottom on the image (mm). Speeds are cm/s along +y.
uniform float flow_on = 0.0;
uniform vec4 flow_box = vec4(0.0);
uniform float artery_v = 0.0;
uniform float vein_v = 0.0;
uniform float flow_scale = 25.0;
uniform float wall_filter = 2.0;
uniform float flow_spread = 0.05;
uniform float flow_bleed = 0.2;
uniform float flow_frame = 0.0;

uint hash_u(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return v.x ^ v.y ^ v.z;
}

float hash(vec3 c) {
	ivec3 i = ivec3(floor(c));
	return float(hash_u(uvec3(i + ivec3(4096)))) / 4294967295.0;
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec3(1, 0, 0));
	float c = hash(i + vec3(0, 1, 0));
	float d = hash(i + vec3(1, 1, 0));
	float e = hash(i + vec3(0, 0, 1));
	float g = hash(i + vec3(1, 0, 1));
	float h = hash(i + vec3(0, 1, 1));
	float k = hash(i + vec3(1, 1, 1));
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

// Image point -> tissue point (pressure squashes the tissue towards the probe).
vec3 to_tissue(float s, float t, float e) {
	vec3 p = origin + axis_u * s + axis_w * t + axis_n * e;
	if (curve_r > 0.0) {
		// The skin moulds to the curved face, so depth starts at the face all the way along it.
		float a = s / curve_r;
		p = origin + axis_u * (curve_r + t) * sin(a) + axis_w * t * cos(a) + axis_n * e;
	}
	return vec3(p.x, p.y, max(p.z, 0.0) / compression);
}

// Tissue scatterers: fine speckle plus sparse brighter flecks, fixed in the phantom.
float scatter(vec3 q) {
	// Two octaves on skewed axes hide the noise lattice.
	vec3 r1 = vec3(0.80 * q.x + 0.60 * q.z, q.y, -0.60 * q.x + 0.80 * q.z);
	vec3 r2 = vec3(q.x, 0.70 * q.y + 0.71 * q.z, -0.71 * q.y + 0.70 * q.z);
	float sp = vnoise(r1 * 4.8 / coarse) * 0.6 + vnoise(r2 * 7.3 / coarse + vec3(13.0)) * 0.4;
	sp = sp * sp * sp * sp * 4.5;
	float fl = vnoise(r2 * 2.1 / sqrt(coarse) + vec3(31.0));
	fl = smoothstep(0.80, 0.97, fl) * 2.4;
	return sp + fl;
}

float nerve_echo(vec3 q) {
	vec2 d = vec2(q.x - nerve_c.x, q.z - nerve_c.z) / nerve_scale;
	float r = length(d);
	float rim = exp(-pow((r - nerve_r) / 0.35, 2.0)) * 1.1;
	float inside = 1.0 - smoothstep(nerve_r - 0.3, nerve_r, r);
	// Fascicles: dark round bundles separated by brighter connective tissue.
	float fas = vnoise(vec3(d * 1.6, q.y * 0.15) + vec3(7.0));
	float honey = smoothstep(0.45, 0.65, fas);
	return rim + inside * (0.15 + 0.55 * (1.0 - honey));
}

// Signed distance (mm, negative inside) to an ellipse lying across the image, centre c, radii r.
float vessel_d(vec3 q, vec3 c, vec2 r) {
	vec2 d = vec2(q.x - c.x, q.z - c.z);
	float k = length(d / r);
	float rr = length(d) / max(k, 1e-3); // radius of the ellipse in this direction
	return (k - 1.0) * rr;
}

// Vessel: black lumen, bright wall, and brighter tissue below it (acoustic enhancement).
float vessel_mod(vec3 q, vec3 c, vec2 r, float wall_w, float wall_b, inout float wallv) {
	float d = vessel_d(q, c, r);
	wallv += exp(-pow((d - wall_w * 0.5) / wall_w, 2.0)) * wall_b;
	float lumen = 1.0 - smoothstep(-0.25, 0.1, d);
	float below = q.z - c.z;
	float lateral = abs(q.x - c.x);
	float enh = step(r.y, below) * (1.0 - smoothstep(r.x * 0.8, r.x * 1.2, lateral)) * exp(-(below - r.y) / 9.0);
	return (1.0 - lumen * 0.96) * (1.0 + 0.45 * enh);
}

// Speed towards the probe (cm/s, negative = away) that the machine would measure in one vessel.
// Only the part of the flow along the beam counts, so a vessel square to the beam shows next to none.
float vessel_flow(vec3 q, vec3 c, vec2 r, float speed, float n1, float n2) {
	float d = vessel_d(q, c, r);
	if (d > flow_bleed + (n1 - 0.5) * 0.6 || r.y < 0.3) {
		return 0.0;
	}
	float k = clamp(1.0 + d / max(min(r.x, r.y), 0.1), 0.0, 1.0);
	float here = speed * (1.0 - 0.88 * k * k);
	return here * (-beam_w.y) * (0.75 + 0.5 * n1) + abs(here) * flow_spread * (n2 - 0.5) * 2.0;
}

// A needle crossing the beam, as on phantom clip 32: the echo rings between the needle's walls, so
// the slice through it shows as a bright stack of bars hanging below the point where it crosses.
// tip_past is how far the tip is beyond the middle of the beam (mm, negative = not there yet).
float cross_mark(vec3 q, vec3 at, float along, float tip_past, float sig) {
	float size = sqrt(coarse);
	float x = dot(q - at, axis_u) / size;
	float y = dot(q - at, axis_w) / size + 0.3;
	float high = mix(cross_look.z, cross_look.y, smoothstep(0.0, 2.0, tip_past));
	if (abs(x) > cross_look.x * 1.5 || y < -1.0 || y > high + 4.0) {
		return 0.0;
	}
	// The bars run into each other, unevenly, and change as other parts of the needle cross the beam.
	float wob = (vnoise(vec3(x * 1.8, y * 1.6, along * 0.7)) - 0.5) * 1.5;
	float ph = y / cross_look.w + wob + 0.2 * x * x;
	float each = vnoise(vec3(y * 2.3 + 0.5, along * 0.9, 4.5));
	float fine = vnoise(vec3(x * 2.2, y * 7.0, along * 1.1 + 20.0));
	float bar = mix(0.5 + 0.5 * cos(6.2832 * ph), fine, 0.5);
	bar = 0.50 + 0.50 * smoothstep(0.15, 0.85, bar);
	// The mark is narrower towards the top, and at the tip.
	float half_w = cross_look.x * 0.5 * (0.70 + 0.45 * each) * mix(0.85, 1.0, clamp(y / 1.5, 0.0, 1.0));
	half_w *= mix(0.88, 1.0, smoothstep(0.0, 2.0, tip_past));
	float side = exp(-pow(abs(x) / half_w, 3.0));
	float body = smoothstep(-0.25, 0.25, y) * (1.0 - smoothstep(high - 0.8, high + 0.3, y));
	float tail = smoothstep(high - 0.4, high, y) * exp(-max(y - high, 0.0) / 0.8) * 0.22;
	float near = tip_past < 0.0 ? exp(-(tip_past * tip_past) / (sig * sig)) : 1.0;
	float grain = 0.6 + 0.6 * vnoise(vec3(x * 4.0, y * 5.0, along * 1.5));
	return (body * bar * (0.75 + 0.35 * each) + tail) * side * near * grain * step(0.0, at.z);
}

float sigma_at(float t) {
	return sigma0 + sigma_growth * abs(t - focus_mm);
}

void fragment() {
	float s = (UV.x - 0.5) * width_mm;
	float t = UV.y * depth_mm;
	bool outside = false;
	if (curve_r > 0.0) {
		float x = (UV.x - 0.5) * 2.0 * (curve_r + depth_mm) * sin(curve_half);
		float top = curve_r * cos(curve_half);
		float y = top + UV.y * (curve_r + depth_mm - top);
		float a = atan(x, y);
		s = a * curve_r;
		t = length(vec2(x, y)) - curve_r;
		outside = abs(a) > curve_half || t < 0.0 || t > depth_mm;
	}
	float sig = sigma_at(t);

	// Tissue nudged by the advancing needle: the classic sign of where an unseen tip is.
	vec3 ndir = needle_dir;

	// Point spread: average scatterers over the lateral beam width and the slab thickness.
	float acc = 0.0;
	float nacc = 0.0;
	for (int i = -psf_half; i <= psf_half; i++) {
		for (int j = -1; j <= 1; j += 2) {
			// The two rows of samples are staggered when spread wide, so they do not show as a comb.
			float ds = (float(i) + 0.25 * float(j) * min(coarse - 1.0, 1.0)) * 0.24 * coarse / float(psf_half);
			// Axial blur: longer pulses at lower frequency smear detail in depth too.
			float dt = float(j) * 0.08 * (coarse - 1.0);
			float de = float(j) * sig * 0.55;
			vec3 q = to_tissue(s + ds, t + dt, de);
			vec3 off = q - needle_tip;
			q -= ndir * push * 0.7 * exp(-dot(off, off) / 10.0);
			acc += scatter(q + vec3(0.0, speckle_shift, 0.0));
			nacc += nerve_echo(q);
		}
	}
	float nsamp = float((2 * psf_half + 1) * 2);
	acc /= nsamp;
	nacc /= nsamp;

	vec3 q0 = to_tissue(s, t, 0.0);
	float bg = acc * 0.19;
	// Fascial layers: many thin, gently wavy bright strands running across the image, broken up
	// along their length, as on the antecubital fossa clip.
	if (fascia_strength > 0.0) {
		float wob = vnoise(vec3(q0.x * 0.13, q0.y * 0.1, q0.z * 0.25)) * 3.0 + vnoise(vec3(q0.x * 0.4, q0.y * 0.3, q0.z * 0.5) + vec3(9.0)) * 0.6;
		float zw = q0.z + 0.5 * sin(q0.x * 0.19 + q0.y * 0.05) + wob;
		float band = smoothstep(fascia_top - 0.4, fascia_top + 0.4, q0.z) * (1.0 - smoothstep(fascia_bottom - 1.0, fascia_bottom + 1.0, q0.z));
		float lines = pow(0.5 + 0.5 * sin(zw * 6.2832 / 1.0), 6.0 / coarse) / sqrt(coarse);
		float broken = smoothstep(0.25, 0.6, vnoise(vec3(q0.x * 0.16, q0.y * 0.15, zw * 0.9) + vec3(5.0)));
		float strand = lines * broken * (0.6 + 0.4 * vnoise(vec3(q0.x * 0.6, q0.y * 0.5, zw)));
		bg = bg * (1.0 - 0.25 * band) + strand * band * fascia_strength * 0.62;
		// A few short bright flecks deeper down (septa between muscle bundles).
		float fl2 = smoothstep(0.86, 0.96, vnoise(vec3(q0.x * 0.5, q0.y * 0.3, q0.z * 3.2 / coarse) + vec3(11.0))) / coarse;
		bg += fl2 * smoothstep(fascia_bottom, fascia_bottom + 4.0, q0.z) * 0.22 * fascia_strength;
	}
	// Patchy echogenicity (a few mm across): large features the
	// eye can follow when the probe slides.
	float patch = vnoise(vec3(q0.x * 0.32, q0.y * 0.25, q0.z * 0.45) + vec3(41.0));
	bg *= 0.65 + 0.75 * patch;
	bg *= 1.0 - muscle_dark * smoothstep(muscle_from - 4.0, muscle_from + 4.0, q0.z) * 0.6;
	float plain = bg;
	// Nerve replaces the speckle where it is.
	vec2 nd = vec2(q0.x - nerve_c.x, q0.z - nerve_c.z) / nerve_scale;
	float in_nerve = 1.0 - smoothstep(nerve_r - 0.2, nerve_r + 0.2, length(nd));
	bg = mix(bg, bg * 0.45 + nacc * 0.32, max(in_nerve, smoothstep(nerve_r + 0.8, nerve_r, length(nd))));
	// Artery (thick bright wall, pulses) and vein (thin wall, flattens with pressure).
	float wallv = 0.0;
	bg *= vessel_mod(q0, artery_c, artery_r, 0.5 * sqrt(coarse), 1.1, wallv);
	bg *= vessel_mod(q0, vein_c, vein_r, 0.3 * sqrt(coarse), 0.5, wallv);
	bg *= vessel_mod(q0, vein2_c, vein2_r, 0.3 * sqrt(coarse), 0.5, wallv);
	bg += wallv * (0.6 + 0.8 * acc) * 0.35;

	// Needle, matched to the phantom clips. The bright line is the near wall of the shaft, which stops
	// where the bevel opens. The far wall runs on to the tip as a second, slightly flatter line below
	// it, so the end of an in-plane needle looks like a small fork. Steeper needles break up into short
	// stacked bars, which hides the fork (clips 5, 6, 9 and 12).
	float needle = 0.0;
	float shadow = 1.0;
	if (needle_present > 0.5) {
		vec3 a = path_pts[0];
		vec3 full = needle_tip - a;
		float flen = max(length(full), 0.01);
		vec3 dir = full / flen;
		float c = dot(dir, beam_w);
		float spec = pow(1.0 - c * c, 2.0);
		float dw = dot(dir, axis_w);
		float du = dot(dir, axis_u);
		// Near wall: offset from the far wall (which ends at the tip) towards the probe.
		vec3 up = -axis_w + dir * dw;
		up /= max(length(up), 0.05);
		float thick = bevel_gap * clamp(flen / 6.0, 0.0, 1.0);
		vec3 a1 = a + up * thick;
		float slen = max(flen - bevel_len * clamp(flen / 6.0, 0.0, 1.0), 0.1);
		float al = clamp(dot(q0 - a1, dir), 0.0, slen);
		vec3 cp = a1 + dir * al;
		vec3 dv = cp - q0;
		float e = dot(dv, axis_n);
		vec3 dip = dv - axis_n * e;
		float d_in = length(dip);
		float slab = exp(-(e * e) / (sig * sig));
		float below = dot(-dip, axis_w); // > 0 when this pixel is deeper than the shaft
		float wid = 0.24 * sqrt(coarse);
		float line = exp(-(d_in * d_in) / (wid * wid));
		// Bars: horizontal echoes at even steps in depth, each longer than the shaft is wide.
		float steep = smoothstep(bar_angles.x, bar_angles.y, degrees(asin(clamp(abs(c), 0.0, 1.0)))) * smoothstep(0.2, 0.5, abs(du));
		if (steep > 0.0 && dw > 0.2 && abs(du) > 0.2) {
			vec3 end1 = a1 + dir * slen;
			float bt = dot(q0 - end1, axis_w);
			float bs = dot(q0 - end1, axis_u);
			float bars = 0.0;
			float k0 = floor(bt / bar_step);
			for (int k = -1; k <= 3; k++) {
				float kt = (k0 + float(k)) * bar_step;
				if (kt > 0.01 || -kt / dw > slen) {
					continue;
				}
				float ds = bs - kt * du / dw;
				// Each bar trails back up the shaft and curls up a little at its front end.
				float dz = bt - kt - 0.20 * ds + 0.10 * ds * ds;
				float reach = ds < 0.0 ? 1.1 : 0.45;
				float amp = 0.65 + 0.5 * hash(vec3(kt * 3.1, 2.0, 7.0));
				bars = max(bars, amp * exp(-dz * dz / (0.022 * coarse)) * exp(-ds * ds / reach));
			}
			line = mix(line, bars, steep);
		}
		// Beaded look along the shaft, as on the phantom clips.
		float bn = vnoise(vec3(al * 1.6, 0.5, 0.5));
		float bead = mix(0.45 + 0.75 * bn * bn, 0.9, steep);
		// Steep needles return less sound, but on the clips the bars stay clear to about 45 degrees.
		float shaft = line * slab * mix(0.12 + 0.88 * spec, 0.15 + 0.85 * sqrt(spec), steep) * bead * step(0.0, cp.z);
		// Reverberation tail under a bright shaft, only when the needle is nearly flat to the sound,
		// as on clip 11 (16-18 s).
		float r = 0.0;
		for (int k = 1; k <= 6; k++) {
			float dk = below - float(k) * 0.75;
			r += exp(-(dk * dk) / 0.02) * pow(0.72, float(k));
		}
		float under = step(0.0, below) * exp(-(d_in - below) * (d_in - below) / 0.2);
		float rev = r * slab * 2.5 * smoothstep(0.80, 0.97, spec) * under
				* smoothstep(slen + 0.4, slen - 0.6, dot(q0 - a1, dir));
		shadow = 1.0 - 0.45 * slab * spec * step(0.3, below) * exp(-(d_in - below) * (d_in - below) / 0.35);
		// Bevel: the far wall, seen through the opening, up to the tip.
		vec3 bdir = normalize(dir - axis_w * dw * bevel_flatten);
		float bl = min(bevel_len * 1.6, flen * 0.6);
		float bh = clamp(dot(q0 - (needle_tip - bdir * bl), bdir), 0.0, bl);
		float bf = bh / bl;
		// On steep needles it bows downwards, like the bars above it.
		vec3 bv = needle_tip - bdir * (bl - bh) + axis_w * (0.9 * steep * bf * (1.0 - bf)) - q0;
		float be = dot(bv, axis_n);
		vec3 bin = bv - axis_n * be;
		float bslab = exp(-(be * be) / (sig * sig));
		float bw = mix(0.24, 0.13, bf * bf) * (1.0 + 0.7 * steep) * sqrt(coarse);
		float btex = 0.55 + 0.75 * vnoise(vec3(q0.x * 2.2, q0.z * 5.0, 3.0));
		float bevel = exp(-dot(bin, bin) / (bw * bw)) * bslab * btex * smoothstep(0.0, 0.6, bf)
				* (1.0 - 0.45 * smoothstep(0.75, 1.0, bf)) * (0.4 + 0.6 * sqrt(spec));
		// Faint haze trailing back from the bevel.
		float haze = exp(-dot(bin, bin) / 0.9) * bslab * (1.0 - bf * 0.6) * mix(0.10, 0.20, steep);
		needle = max(shaft * 1.15, bevel * 0.85) + rev * 0.5 + haze;
		// The more the needle runs across the beam instead of along it, the more it shows as a mark.
		float dn = dot(dir, axis_n);
		float across = smoothstep(0.45, 0.80, abs(dn) / max(length(vec2(dn, du)), 0.001));
		if (across > 0.0) {
			float past = dot(needle_tip - origin, axis_n) * sign(dn);
			float to_beam = clamp(flen - past / abs(dn), 0.0, flen);
			float mark = past / abs(dn) > flen ? 0.0 : cross_mark(q0, a + dir * to_beam, to_beam, past, sig);
			needle = mix(needle, mark * (0.72 + 0.2 * spec), across);
			shadow = mix(shadow, 1.0, across);
		}
	}

	float v = bg * shadow + needle;
	// Probe face and gel: bright line at the top, then a short dark band.
	v += exp(-t / 0.18) * 1.2 + exp(-pow((t - 1.2) / 0.25, 2.0)) * 0.25;
	// Mild depth fall-off left after the scanner's gain compensation.
	v *= mix(1.0, 0.75, min(t / 34.0, 1.0));
	// Lost skin contact at low pressure: the ends of the footprint go dark.
	float edge = abs(s) / (width_mm * 0.5);
	v *= mix(1.0, smoothstep(1.0, 0.55, edge), 1.0 - contact);
	// Electronic noise that changes every frame.
	v += (hash(vec3(FRAGCOORD.xy, frame_seed)) - 0.5) * 0.015;
	// Deeper than this frequency reaches, structures lose contrast and sink into the same tissue
	// speckle, which carries on to the bottom of the image and slowly dims. No edge, no change of grain.
	float lost_db = max(0.0, 2.0 * atten_db * freq_mhz * t * 0.1 - loss_limit_db);
	float w = smoothstep(0.0, 1.0, lost_db / fade_span_db);
	v = mix(v, plain * mix(1.0, 0.75, min(t / 34.0, 1.0)) * 0.8, w);
	float grain = vnoise(vec3(s * 5.0, t * 9.0, frame_seed * 3.7));
	// Gain. Echo-free areas (vessels) sit below black, so they grey over later than tissue does.
	if (gain_shift > 0.0) {
		float lift = mix(0.55, 1.0, smoothstep(0.0, 0.12, v));
		v += gain_shift * lift * mix(0.45 + 1.1 * grain, 0.75 + 0.5 * grain, smoothstep(0.0, 0.12, v));
	} else {
		v += gain_shift;
	}
	v = clamp(v, 0.0, 1.0);
	v = pow(v, 0.9);
	vec3 rgb = vec3(v) * vec3(0.97, 0.98, 1.0);
	// Colour flow, painted over dark areas only, so a bright needle still shows through.
	if (flow_on > 0.5 && s > flow_box.x && s < flow_box.z && t > flow_box.y && t < flow_box.w) {
		// Coarser grain than the grey image. It drifts from one colour frame to the next.
		vec3 cell = vec3(s / (0.42 * sqrt(coarse)), t / (0.28 * sqrt(coarse)), flow_frame * 0.7);
		float n1 = vnoise(cell);
		float n2 = vnoise(cell * vec3(0.8, 0.8, 1.0) + vec3(17.0, 5.0, 2.0));
		float f = vessel_flow(q0, artery_c, artery_r, artery_v, n1, n2);
		f += vessel_flow(q0, vein_c, vein_r, vein_v, n1, n2);
		f += vessel_flow(q0, vein2_c, vein2_r, vein_v, n1, n2);
		float x = clamp(abs(f) / flow_scale, 0.0, 1.0);
		vec3 warm = mix(mix(vec3(0.42, 0.02, 0.02), vec3(0.93, 0.16, 0.04), min(x * 2.0, 1.0)), vec3(1.0, 0.82, 0.22), max(x * 2.0 - 1.0, 0.0));
		vec3 cool = mix(mix(vec3(0.03, 0.05, 0.45), vec3(0.08, 0.30, 0.95), min(x * 2.0, 1.0)), vec3(0.35, 0.90, 1.0), max(x * 2.0 - 1.0, 0.0));
		float paint = smoothstep(wall_filter * 0.8, wall_filter * 1.2, abs(f)) * (1.0 - w) * (1.0 - smoothstep(0.35, 0.55, needle));
		rgb = mix(rgb, f > 0.0 ? warm : cool, paint);
	}
	COLOR = vec4(outside ? vec3(0.0) : rgb, 1.0);
}
