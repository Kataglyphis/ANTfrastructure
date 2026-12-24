-- Copyright (c) 2026 Kataglyphis
-- SPDX-License-Identifier: MIT

-- Expects a person cut-out filter before it on a scene: shared/obs/README.md.
obs = obslua

local EFFECT = [[
uniform float4x4 ViewProj;
uniform texture2d image;
uniform texture2d prev;
uniform texture2d shape;
uniform float2 dir;
uniform float sigma;
uniform float keep;
uniform float line_alpha;
uniform float is_linear;
uniform float sky;
uniform float motion;
uniform float2 sun;
uniform float3 sun_colour;
uniform float voice;
uniform texture2d ant_place;
uniform float2 ant_ray;
uniform float4 ant;
uniform float clock;
uniform float drift;
uniform float dust;
uniform float stir;
uniform texture2d cut;
uniform float room;
uniform float film;
sampler_state lin { Filter = Linear; AddressU = Clamp; AddressV = Clamp; };
struct VD { float4 pos : POSITION; float2 uv : TEXCOORD0; };
VD VS(VD v) { VD o; o.pos = mul(float4(v.pos.xyz, 1.0), ViewProj); o.uv = v.uv; return o; }

float4 PSBlur(VD v) : TARGET
{
	float s = 0.0; float w = 0.0;
	for (int i = -20; i <= 20; i++) {
		float x = float(i) / 8.0;
		float k = exp(-0.5 * x * x);
		s += k * image.SampleLevel(lin, v.uv + dir * (x * sigma), 0).a; w += k;
	}
	s /= w;
	return float4(s, s, s, s);
}
float4 PSKeep(VD v) : TARGET
{
	float a = lerp(image.Sample(lin, v.uv).a, prev.Sample(lin, v.uv).a, keep);
	return float4(a, a, a, a);
}
float3 to_out(float3 c) { return is_linear > 0.5 ? pow(c, float3(2.2, 2.2, 2.2)) : c; }
float3 sky_dir(float2 q)
{
	float r = length(q);
	return float3(q * (r > 0.0001 ? sin(r * 1.5708) / r : 1.5708), cos(r * 1.5708));
}
// The space around you drifts slowly; every period divides the hour after which the clock starts again.
float2 drifting(float2 uv)
{
	float2 p = uv * float2(1920.0, 1080.0);
	float t = clock * 6.28319;
	float2 o = float2(sin(p.y * 0.0085 + t / 12.0) + 0.6 * sin(p.x * 0.0060 - t / 18.0 + 1.7),
	                  sin(p.x * 0.0075 - t / 15.0 + 0.6) + 0.6 * sin(p.y * 0.0065 + t / 20.0 + 3.1));
	return uv + o * drift * 24.0 / float2(1920.0, 1080.0);
}
float shape_at(float2 uv) { return shape.SampleLevel(lin, drifting(uv), 0).a; }
// The formula of sky-compass.js: a bar along the e-vector, as long as the light is polarised there.
float sky_bar(float2 p, float cell)
{
	float2 c = (floor(p / cell) + 0.5) * cell;
	float2 q = (c - float2(960.0, 620.0)) / 1200.0;
	float r = max(length(q), 0.0001);
	float2 u = q / r;
	float3 s = sky_dir(sun); float3 d = sky_dir(q);
	float k = dot(d, s);
	float radial = (s.x * u.y - s.y * u.x) / 1.5708;
	float azimuthal = (dot(s.xy, u) * d.z - s.z * length(d.xy)) * (r / max(length(d.xy), 0.0001));
	float2 e = radial * u + azimuthal * float2(-u.y, u.x);
	e /= max(length(e), 0.0001);
	float2 o = p - c;
	float half_length = 0.42 * cell * (1.0 - k * k) / (1.0 + k * k);
	float gap = length(float2(max(abs(dot(o, e)) - half_length, 0.0), dot(o, float2(-e.y, e.x))));
	float g = shape_at(c / float2(1920.0, 1080.0));
	return saturate(2.4 - gap) * smoothstep(0.003, 0.02, g) * (1.0 - smoothstep(0.04, 0.062, g));
}
// Where the ant stands (xy, camera pixels) and which way is up for it (zw): the blur's outermost visible point along ant_ray.
float4 PSAnt(VD v) : TARGET
{
	float2 size = float2(1920.0, 1080.0);
	float sum = 0.0; float at = 0.0;
	for (int i = 0; i < 24; i++) {
		for (int j = 0; j < 8; j++) {
			float2 uv = (float2(float(i), float(j)) + 0.5) / float2(24.0, 8.0);
			float w = shape_at(uv);
			sum += w; at += w * uv.x;
		}
	}
	float2 from = float2(sum > 0.5 ? at / sum : 0.5, 0.84) * size;
	float inside = 0.0; float outside = 1300.0;
	for (int k = 0; k < 90; k++) {
		float r = 1300.0 * (1.0 - float(k) / 90.0);
		if (shape_at((from + ant_ray * r) / size) > 0.13) { inside = r; break; }
		outside = r;
	}
	if (inside < 1.0) return float4(-999.0, -999.0, 0.0, -1.0);
	for (int m = 0; m < 9; m++) {
		float mid = 0.5 * (inside + outside);
		if (shape_at((from + ant_ray * mid) / size) > 0.13) inside = mid; else outside = mid;
	}
	float2 pos = from + ant_ray * inside;
	float2 d = float2(30.0, 0.0);
	float2 n = float2(shape_at((pos - d.xy) / size) - shape_at((pos + d.xy) / size),
	                  shape_at((pos - d.yx) / size) - shape_at((pos + d.yx) / size));
	return float4(pos, n / max(length(n), 0.00001));
}
float limb(float2 p, float2 a, float2 b)
{
	float2 ab = b - a;
	return length(p - a - ab * saturate(dot(p - a, ab) / dot(ab, ab)));
}
float ball(float2 p, float2 c, float2 r) { return (length((p - c) / r) - 1.0) * min(r.x, r.y); }
// A Cataglyphis from the side: x is forward, y is up, the feet stand on y = 0; ant = size, direction, steps, opacity.
float ant_shape(float2 p)
{
	float2 up = ant_place.SampleLevel(lin, float2(0.5, 0.5), 0).zw;
	float2 o = p - ant_place.SampleLevel(lin, float2(0.5, 0.5), 0).xy;
	float2 q = float2(dot(o, float2(-up.y, up.x)) * ant.y, dot(o, up)) / ant.x;
	if (abs(q.x) > 40.0 || q.y < -5.0 || q.y > 42.0) return 0.0;
	float body = min(ball(q, float2(-17.0, 23.0), float2(9.0, 6.5)), ball(q, float2(0.0, 15.5), float2(9.0, 3.6)));
	body = min(body, ball(q, float2(14.5, 18.0), float2(6.0, 5.0)));
	body = min(body, limb(q, float2(-10.0, 18.0), float2(-6.0, 16.0)) - 1.3);
	float wave = 1.6 * sin(clock * 9.0);
	float thin = min(limb(q, float2(18.0, 21.0), float2(24.0, 28.0 + wave)), limb(q, float2(24.0, 28.0 + wave), float2(32.0, 24.0 + 1.5 * wave)));
	for (int i = 0; i < 6; i++) {
		float pair = float(i % 3) - 1.0;
		float turn = ant.z + ((i % 2) == 0 ? 0.0 : 3.14159);
		float2 foot = float2(pair * 15.0 + 5.0 * cos(turn), 3.5 * max(sin(turn), 0.0));
		float2 hip = float2(pair * 4.5, 14.0);
		float2 knee = float2(lerp(hip.x, foot.x, 0.55) + pair * 3.0, 21.0);
		thin = min(thin, min(limb(q, hip, knee), limb(q, knee, foot)));
	}
	return saturate(0.5 - min(body, thin - 0.9) * ant.x * 0.6) * ant.w;
}
// The room fades to a greyed mint by the smooth shape: the raw cut-out flickers and would tint the face.
float3 grade(float3 c, float g, float2 uv)
{
	c = is_linear > 0.5 ? pow(max(c, 0.0), float3(0.4545, 0.4545, 0.4545)) : c;
	float person = smoothstep(0.22, 0.58, g);
	float grey = dot(c, float3(0.2126, 0.7152, 0.0722));
	c = lerp(c, grey * float3(0.74, 0.90, 0.84), room * (1.0 - person));
	float cloud = sin(uv.x * 7.0 + clock * 6.28319 / 15.0) * sin(uv.y * 5.0 - clock * 6.28319 / 20.0);
	c *= 1.0 + 0.16 * drift * cloud * (1.0 - person);
	c = lerp(c, c * float3(1.035, 1.0, 0.95), film * person);
	c = lerp(c, c - 0.30 * max(c - 0.62, 0.0) + 0.012, film);
	float2 cell = floor(uv * float2(1920.0, 1080.0) / 2.4);
	float seed = floor(frac(clock) * 24.0);
	float grain = frac(sin(dot(cell + seed * 17.0, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
	c = saturate(c + grain * 0.05 * film * (1.0 - 0.6 * grey));
	return to_out(c);
}
// Turbulence from the voice: slow eddies of two sizes, in camera pixels.
float2 eddies(float2 p)
{
	float2 big = float2(sin(p.y * 0.021 + clock * 1.1) , sin(p.x * 0.019 - clock * 0.9 + 2.0));
	float2 small = float2(sin(p.y * 0.047 - clock * 1.9 + 3.0 * big.y), sin(p.x * 0.043 + clock * 1.7 + 3.0 * big.x));
	return big * 0.65 + small * 0.35;
}
float2 dice(float2 p)
{
	return frac(sin(float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)))) * 43758.5453);
}
// One layer of specks: a grid that floats by, with at most one soft dot in each cell.
float specks(float2 p, float cell, float size, float2 wind)
{
	p += wind * clock;
	float2 id = floor(p / cell);
	float2 a = dice(id); float2 b = dice(id + 57.0);
	float2 at = (id + 0.25 + 0.5 * a + 0.1 * sin(clock * (0.25 + 0.3 * b) + 6.28 * a)) * cell;
	float r = size * (0.6 + 0.8 * b.x);
	float2 o = p - at;
	float shine = 0.55 + 0.45 * sin(clock * (0.3 + 0.5 * b.y) + 6.28 * b.x);
	return step(b.y, 0.55) * shine * (exp(-dot(o, o) / (r * r)) + 0.40 * stir * exp(-dot(o, o) / (r * r * 12.0)));
}
float4 PSDraw(VD v) : TARGET
{
	float g = shape_at(v.uv);
	float2 px = float2(1.0 / 480.0, 1.0 / 270.0);
	float2 n = float2(shape_at(v.uv + float2(px.x, 0)) - shape_at(v.uv - float2(px.x, 0)),
	                  shape_at(v.uv + float2(0, px.y)) - shape_at(v.uv - float2(0, px.y)));
	float slope = max(length(n) / 8.0, 0.00002);   // change per camera pixel (2 texels of 4 pixels)
	float edge = smoothstep(0.0, 0.03, v.uv.x) * smoothstep(0.0, 0.03, 1.0 - v.uv.x) * smoothstep(0.0, 0.05, v.uv.y);
	float a = smoothstep(0.06, 0.32, g);
	a = pow(a, is_linear > 0.5 ? 1.6 : 1.0) * edge;
	float away = abs(g - 0.075) / slope;
	float l = saturate(2.4 + 0.4 * voice - away) * edge * smoothstep(0.0, 0.3, 1.0 - v.uv.y);
	float moved = saturate(abs(shape.Sample(lin, v.uv).a - prev.Sample(lin, v.uv).a) * 80.0) * motion;
	l *= saturate(line_alpha * (1.0 + 1.2 * moved + 0.4 * voice));
	l = max(l, step(0.001, line_alpha) * 0.08 * voice * exp(-away * away / 260.0) * edge * smoothstep(0.0, 0.3, 1.0 - v.uv.y));
	float2 outward = -n / max(length(n), 0.00001);
	float lit = pow(saturate(dot(outward, normalize(sun))), 12.0);
	float3 lc = to_out(lerp(float3(0.416, 0.941, 0.678), sun_colour, lit));
	l = saturate(l * (1.0 + lit));
	float bar = sky_bar(v.uv * float2(1920.0, 1080.0), 42.0) * sky * (1.0 + 0.6 * voice) * edge * smoothstep(0.0, 0.25, 1.0 - v.uv.y);
	l = max(l, bar);
	float walker = ant.w > 0.0 ? ant_shape(v.uv * float2(1920.0, 1080.0)) * edge * smoothstep(0.0, 0.08, 1.0 - v.uv.y) : 0.0;
	lc = lerp(lc, to_out(float3(0.961, 0.647, 0.141)), walker);
	l = max(l, walker);
	float3 c = grade(image.Sample(lin, v.uv).rgb, g, v.uv);
	float2 at = v.uv * float2(1920.0, 1080.0);
	at += eddies(at) * stir * 42.0;
	float mote = specks(at, 95.0, 5.0, float2(5.0, 7.0)) + 0.6 * specks(at + 40.0, 62.0, 3.4, float2(-3.0, 4.0));
	// The cut-out misses fine hair, so the dust keeps a margin around it.
	float near = cut.Sample(lin, v.uv).a;
	for (int i = 0; i < 12; i++) {
		float turn = float(i) * 0.5236;
		near = max(near, cut.Sample(lin, v.uv + float2(cos(turn) / 1920.0, sin(turn) / 1080.0) * 30.0).a);
	}
	mote *= saturate(1.0 - 3.0 * near) * (1.0 - smoothstep(0.35, 0.55, g));
	c = lerp(c, to_out(float3(1.0, 0.96, 0.86)), saturate(mote * dust * (1.0 + 2.2 * stir))) * a;
	return float4(c * (1.0 - l) + lc * l, a * (1.0 - l) + l);
}
technique Blur { pass { vertex_shader = VS(v); pixel_shader = PSBlur(v); } }
technique Keep { pass { vertex_shader = VS(v); pixel_shader = PSKeep(v); } }
technique Ant { pass { vertex_shader = VS(v); pixel_shader = PSAnt(v); } }
technique Draw { pass { vertex_shader = VS(v); pixel_shader = PSDraw(v); } }
]]

local LW, LH = 480, 270
local CLEAR = obs.vec4()
local info = { id = "kataglyphis_silhouette", type = obs.OBS_SOURCE_TYPE_FILTER, output_flags = obs.OBS_SOURCE_VIDEO }
info.get_name = function() return "Silhouette (Kataglyphis)" end

local function read(d, s)
	d.camera = obs.obs_data_get_string(s, "camera")
	d.radius = obs.obs_data_get_double(s, "radius")
	d.keep = obs.obs_data_get_double(s, "smoothing")
	d.line = obs.obs_data_get_double(s, "line")
	d.sky = obs.obs_data_get_double(s, "sky")
	d.motion = obs.obs_data_get_double(s, "motion")
	d.drift = obs.obs_data_get_double(s, "drift")
	d.dust = obs.obs_data_get_double(s, "dust")
	d.room = obs.obs_data_get_double(s, "room")
	d.film = obs.obs_data_get_double(s, "film")
	d.hour = obs.obs_data_get_double(s, "hour")
	d.microphone = obs.obs_data_get_string(s, "microphone")
	d.voice_gain = obs.obs_data_get_double(s, "voice")
	d.rest = obs.obs_data_get_double(s, "rest")
	d.ant_size = obs.obs_data_get_double(s, "ant_size")
	d.ant_every = obs.obs_data_get_double(s, "ant_every")
end
info.get_defaults = function(s)
	obs.obs_data_set_default_string(s, "camera", "Webcam")
	obs.obs_data_set_default_double(s, "radius", 95)
	obs.obs_data_set_default_double(s, "smoothing", 0.7)
	obs.obs_data_set_default_double(s, "line", 0)
	obs.obs_data_set_default_double(s, "sky", 0.1)
	obs.obs_data_set_default_double(s, "motion", 1)
	obs.obs_data_set_default_double(s, "drift", 0.5)
	obs.obs_data_set_default_double(s, "dust", 0.5)
	obs.obs_data_set_default_double(s, "room", 0.5)
	obs.obs_data_set_default_double(s, "film", 0.5)
	obs.obs_data_set_default_double(s, "hour", -1)
	obs.obs_data_set_default_string(s, "microphone", "Microphone")
	obs.obs_data_set_default_double(s, "voice", 0.7)
	obs.obs_data_set_default_double(s, "rest", 0.4)
	obs.obs_data_set_default_double(s, "ant_size", 1.6)
	obs.obs_data_set_default_double(s, "ant_every", 90)
end
info.get_properties = function()
	local p = obs.obs_properties_create()
	obs.obs_properties_add_text(p, "camera", "Camera source", obs.OBS_TEXT_DEFAULT)
	obs.obs_properties_add_float_slider(p, "radius", "Distance around you", 30, 200, 1)
	obs.obs_properties_add_float_slider(p, "smoothing", "Calmness (higher follows slower)", 0, 0.95, 0.01)
	obs.obs_properties_add_float_slider(p, "line", "Line (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "sky", "Polarised sky (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "motion", "Glow when you move", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "drift", "Slow drift of the space around you (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "dust", "Drifting dust (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "room", "Mint tint of the room (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "film", "Film look (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "hour", "Hour of the sun (-1 follows the clock)", -1, 24, 0.1)
	obs.obs_properties_add_text(p, "microphone", "Microphone source", obs.OBS_TEXT_DEFAULT)
	obs.obs_properties_add_float_slider(p, "voice", "Glow and swirl when you speak (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "rest", "Line while you are silent (1 = always full)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "ant_size", "Size of the ant (0 turns it off)", 0, 3, 0.1)
	obs.obs_properties_add_float_slider(p, "ant_every", "Seconds between two ants", 20, 900, 5)
	return p
end
info.create = function(settings, source)
	local d = { source = source, fresh = true, p = {}, clock = 0, level = 0, awake = 1, quiet = 0, stir = 0, steps = 0, walk = -6 }
	read(d, settings)
	obs.obs_enter_graphics()
	d.effect = obs.gs_effect_create(EFFECT, "kataglyphis_silhouette", nil)
	if d.effect ~= nil then
		for _, n in ipairs({ "image", "prev", "shape", "dir", "sigma", "keep", "line_alpha", "is_linear", "sky", "motion", "sun", "sun_colour", "voice", "ant_place", "ant_ray", "ant", "clock", "drift", "dust", "stir", "cut", "room", "film" }) do
			d.p[n] = obs.gs_effect_get_param_by_name(d.effect, n)
		end
		d.cam = obs.gs_texrender_create(obs.GS_RGBA, obs.GS_ZS_NONE)
		d.cut = obs.gs_texrender_create(obs.GS_RGBA, obs.GS_ZS_NONE)
		d.a = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.b = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.now = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.ant = obs.gs_texrender_create(obs.GS_RGBA32F, obs.GS_ZS_NONE)
		d.old = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
	else
		obs.script_log(obs.LOG_ERROR, "silhouette: the shader did not compile")
	end
	obs.obs_leave_graphics()
	d.v2 = obs.vec2()
	d.v3 = obs.vec3()
	d.v4 = obs.vec4()
	return d
end
info.destroy = function(d)
	obs.obs_enter_graphics()
	for _, n in ipairs({ "cam", "cut", "a", "b", "now", "old", "ant" }) do
		if d[n] ~= nil then obs.gs_texrender_destroy(d[n]) end
	end
	if d.effect ~= nil then obs.gs_effect_destroy(d.effect) end
	obs.obs_leave_graphics()
end
info.update = function(d, settings) read(d, settings) end

-- OBS gives Lua no audio callback, so LuaJIT's ffi reads the block the mixer rendered last.
local has_ffi, ffi = pcall(require, "ffi")
local core = nil
if has_ffi then
	pcall(ffi.cdef, [[
		typedef struct { float *data[8]; } kg_audio_data;
		typedef struct { kg_audio_data output[6]; } kg_audio_mix;
		void *obs_get_source_by_name(const char *name);
		void obs_source_release(void *source);
		bool obs_source_muted(const void *source);
		uint32_t obs_source_get_output_flags(const void *source);
		void obs_source_get_audio_mix(const void *source, kg_audio_mix *audio);
		uint32_t obs_get_version(void);
		void *obs_get_audio(void);
		bool audio_output_connect(void *audio, size_t mix, const void *conversion, void *callback, void *param);
		void audio_output_disconnect(void *audio, size_t mix, void *callback, void *param);
	]])
	local loaded, library = pcall(ffi.load, "obs")
	if loaded then core = library end
end
local FRAMES, HAS_AUDIO = 1024, 2
local mix = has_ffi and ffi.new("kg_audio_mix") or nil

-- OBS mixes a track only while something takes it, so without a recording the filter takes track 1 itself.
local listener = nil
local function listen(on)
	if core == nil or on == (listener ~= nil) then return end
	-- The audio thread must not enter Lua, so the callback is a C function that ignores its arguments.
	local callback = ffi.cast("void *", core.obs_get_version)
	if on then
		local audio = core.obs_get_audio()
		if audio ~= nil and core.audio_output_connect(audio, 0, nil, callback, nil) then listener = audio end
	else
		core.audio_output_disconnect(listener, 0, callback, nil)
		listener = nil
	end
end
function script_unload() listen(false) end

local function loudness(name)
	if core == nil or name == "" then return 0 end
	local source = core.obs_get_source_by_name(name)
	if source == nil then return 0 end
	local sum = 0
	if bit.band(core.obs_source_get_output_flags(source), HAS_AUDIO) ~= 0 and not core.obs_source_muted(source) then
		core.obs_source_get_audio_mix(source, mix)
		local samples = mix.output[0].data[0]
		if samples ~= nil then
			for i = 0, FRAMES - 1, 2 do sum = sum + samples[i] * samples[i] end
		end
	end
	core.obs_source_release(source)
	local db = 10 * math.log10(sum / (FRAMES / 2) + 1e-12)
	return math.max(0, math.min(1, (db + 45) / 27))
end

-- The sun crosses from left to right between 6 and 18 o'clock, the moon in the other twelve hours.
local function sun_angle(d)
	local now = os.date("*t")
	local hour = d.hour >= 0 and d.hour or now.hour + now.min / 60
	return math.pi * (((hour - 6) % 12) / 12 * 0.8 + 0.1), hour >= 6 and hour < 18
end

-- One walk goes from shoulder to shoulder and rests for a moment at the sun, to take a bearing.
local FIRST, LAST, SPEED, REST = -0.16 * math.pi, 1.16 * math.pi, 0.30, 2.2
local function walk(d, seconds)
	d.walk = d.walk + seconds
	local sun = sun_angle(d)
	local way = d.back and LAST - sun or sun - FIRST
	local there = way / SPEED
	local whole = (LAST - FIRST) / SPEED + REST
	if d.ant_size <= 0 or d.walk < 0 then d.ray = nil; return end
	if d.walk > whole then d.walk = -d.ant_every; d.back = not d.back; d.ray = nil; return end
	local gone = d.walk
	if gone > there then gone = math.max(there, gone - REST) end
	d.steps = gone * 17
	d.ray = d.back and LAST - gone * SPEED or FIRST + gone * SPEED
end

info.video_tick = function(d, seconds)
	d.due = true
	d.clock = (d.clock + seconds) % 3600
	local hears = d.voice_gain > 0 or d.rest < 1
	if hears then listen(true) end
	local level = hears and loudness(d.microphone) or 0
	d.level = d.level + (level - d.level) * (level > d.level and 0.55 or 0.14)
	local push = math.min(1, d.level * 1.7)      -- normal speech reaches about 0.6 of the level
	d.stir = d.stir + (push - d.stir) * (1 - math.exp(-seconds / (push > d.stir and 0.2 or 1.3)))
	-- The line rests after two silent seconds; without a microphone to hear it stays full.
	d.quiet = d.level > 0.3 and 0 or d.quiet + seconds
	local full = d.quiet < 2 or listener == nil
	d.awake = d.awake + ((full and 1 or 0) - d.awake) * (1 - math.exp(-seconds / (full and 0.35 or 1.8)))
	walk(d, seconds)
end
-- OBS takes a Lua filter without a size for 0 x 0 pixels and never draws it.
local function size(name)
	return function(d)
		local target = obs.obs_filter_get_target(d.source)
		return target ~= nil and obs[name](target) or 0
	end
end
info.get_width = size("obs_source_get_base_width")
info.get_height = size("obs_source_get_base_height")

local function sky_light(d)
	local angle, day = sun_angle(d)
	obs.vec2_set(d.v2, -0.72 * math.cos(angle), -0.72 * math.sin(angle))
	obs.gs_effect_set_vec2(d.p.sun, d.v2)
	if day then obs.vec3_set(d.v3, 1.0, 0.851, 0.541) else obs.vec3_set(d.v3, 0.80, 0.88, 1.0) end
	obs.gs_effect_set_vec3(d.p.sun_colour, d.v3)
end

local function into(tr, w, h, vw, vh, draw)
	obs.gs_texrender_reset(tr)
	if obs.gs_texrender_begin(tr, w, h) then
		obs.gs_clear(obs.GS_CLEAR_COLOR, CLEAR, 0, 0)
		obs.gs_ortho(0, vw, 0, vh, -100, 100)
		draw()
		obs.gs_texrender_end(tr)
	end
end
local function pass(d, name, src, dst)
	local t = obs.gs_texrender_get_texture(src)
	if t == nil then return end
	into(dst, LW, LH, LW, LH, function()
		obs.gs_effect_set_texture(d.p.image, t)
		while obs.gs_effect_loop(d.effect, name) do obs.gs_draw_sprite(t, 0, LW, LH) end
	end)
end

local function refresh(d, target, w, h)
	local cam = obs.obs_get_source_by_name(d.camera)
	if cam == nil then return end
	local cw, ch = obs.obs_source_get_width(cam), obs.obs_source_get_height(cam)
	if cw > 0 and ch > 0 then
		into(d.cam, w, h, cw, ch, function() obs.obs_source_video_render(cam) end)
		into(d.cut, LW, LH, w, h, function() obs.obs_source_video_render(target) end)
		obs.gs_blend_state_push()
		obs.gs_blend_function(obs.GS_BLEND_ONE, obs.GS_BLEND_ZERO)
		obs.gs_effect_set_float(d.p.sigma, d.radius)
		obs.vec2_set(d.v2, 1 / w, 0); obs.gs_effect_set_vec2(d.p.dir, d.v2)
		pass(d, "Blur", d.cut, d.a)
		obs.gs_effect_set_float(d.p.sigma, d.radius)
		obs.vec2_set(d.v2, 0, 1 / h); obs.gs_effect_set_vec2(d.p.dir, d.v2)
		pass(d, "Blur", d.a, d.b)
		d.now, d.old = d.old, d.now
		local before = obs.gs_texrender_get_texture(d.old)
		obs.gs_effect_set_float(d.p.keep, (d.fresh or before == nil) and 0 or d.keep)
		if before ~= nil then obs.gs_effect_set_texture(d.p.prev, before) end
		pass(d, "Keep", d.b, d.now)
		if d.ray ~= nil then
			obs.vec2_set(d.v2, -math.cos(d.ray), -math.sin(d.ray)); obs.gs_effect_set_vec2(d.p.ant_ray, d.v2)
			local shape = obs.gs_texrender_get_texture(d.now)
			if shape ~= nil then
				obs.gs_effect_set_float(d.p.clock, d.clock)
				obs.gs_effect_set_float(d.p.drift, d.drift)
				into(d.ant, 1, 1, 1, 1, function()
					obs.gs_effect_set_texture(d.p.shape, shape)
					while obs.gs_effect_loop(d.effect, "Ant") do obs.gs_draw_sprite(shape, 0, 1, 1) end
				end)
			end
		end
		d.fresh = false; d.ready = true
		obs.gs_blend_state_pop()
	end
	obs.obs_source_release(cam)
end

info.video_render = function(d, effect)
	local target = obs.obs_filter_get_target(d.source)
	local w, h = obs.obs_source_get_base_width(target), obs.obs_source_get_base_height(target)
	if d.effect == nil or w == 0 or h == 0 then obs.obs_source_skip_video_filter(d.source); return end
	local linear = obs.gs_get_linear_srgb()
	local fb = obs.gs_framebuffer_srgb_enabled()
	if d.due then
		d.due = false
		obs.gs_set_linear_srgb(false); obs.gs_enable_framebuffer_srgb(false)
		refresh(d, target, w, h)
		obs.gs_set_linear_srgb(linear)
	end
	local cam, shape = nil, nil
	if d.ready then cam = obs.gs_texrender_get_texture(d.cam); shape = obs.gs_texrender_get_texture(d.now) end
	if cam ~= nil and shape ~= nil then      -- otherwise nothing: never the uncovered room
		obs.gs_enable_framebuffer_srgb(linear)
		if linear then obs.gs_effect_set_texture_srgb(d.p.image, cam) else obs.gs_effect_set_texture(d.p.image, cam) end
		obs.gs_effect_set_texture(d.p.shape, shape)
		obs.gs_effect_set_texture(d.p.prev, obs.gs_texrender_get_texture(d.old) or shape)
		obs.gs_effect_set_float(d.p.line_alpha, d.line * (d.rest + (1 - d.rest) * d.awake))
		obs.gs_effect_set_float(d.p.sky, d.sky)
		obs.gs_effect_set_float(d.p.motion, d.motion)
		local cut = obs.gs_texrender_get_texture(d.cut)
		obs.gs_effect_set_texture(d.p.cut, cut or shape)
		obs.gs_effect_set_float(d.p.dust, cut ~= nil and d.dust or 0)
		obs.gs_effect_set_float(d.p.drift, d.drift)
		obs.gs_effect_set_float(d.p.room, d.room)
		obs.gs_effect_set_float(d.p.film, d.film)
		sky_light(d)
		obs.gs_effect_set_float(d.p.voice, d.level * d.voice_gain)
		obs.gs_effect_set_float(d.p.stir, d.stir * d.voice_gain)
		obs.gs_effect_set_float(d.p.clock, d.clock)
		local place = d.ray ~= nil and obs.gs_texrender_get_texture(d.ant) or nil
		if place ~= nil then obs.gs_effect_set_texture(d.p.ant_place, place) end
		obs.vec4_set(d.v4, math.max(d.ant_size, 0.1), d.back and -1 or 1, d.steps, place ~= nil and 1 or 0)
		obs.gs_effect_set_vec4(d.p.ant, d.v4)
		obs.gs_effect_set_float(d.p.is_linear, linear and 1 or 0)
		obs.gs_blend_state_push()
		obs.gs_blend_function(obs.GS_BLEND_ONE, obs.GS_BLEND_INVSRCALPHA)
		while obs.gs_effect_loop(d.effect, "Draw") do obs.gs_draw_sprite(cam, 0, w, h) end
		obs.gs_blend_state_pop()
	end
	obs.gs_enable_framebuffer_srgb(fb)
end

obs.obs_register_source(info)
function script_description() return "Filter: a blurred area with floating dust that follows the person." end
