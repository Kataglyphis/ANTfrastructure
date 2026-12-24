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
	float g = shape.Sample(lin, c / float2(1920.0, 1080.0)).a;
	return saturate(3.2 - gap) * smoothstep(0.003, 0.02, g) * (1.0 - smoothstep(0.04, 0.062, g));
}
float4 PSDraw(VD v) : TARGET
{
	float g = shape.Sample(lin, v.uv).a;
	float2 px = float2(1.0 / 480.0, 1.0 / 270.0);
	float2 n = float2(shape.Sample(lin, v.uv + float2(px.x, 0)).a - shape.Sample(lin, v.uv - float2(px.x, 0)).a,
	                  shape.Sample(lin, v.uv + float2(0, px.y)).a - shape.Sample(lin, v.uv - float2(0, px.y)).a);
	float slope = max(length(n) / 8.0, 0.00002);   // change per camera pixel (2 texels of 4 pixels)
	float edge = smoothstep(0.0, 0.03, v.uv.x) * smoothstep(0.0, 0.03, 1.0 - v.uv.x) * smoothstep(0.0, 0.05, v.uv.y);
	float a = smoothstep(0.06, 0.32, g);
	a = pow(a, is_linear > 0.5 ? 1.6 : 1.0) * edge;
	float l = saturate(2.4 - abs(g - 0.075) / slope) * edge * smoothstep(0.0, 0.3, 1.0 - v.uv.y);
	float moved = saturate(abs(g - prev.Sample(lin, v.uv).a) * 80.0) * motion;
	l *= saturate(line_alpha * (1.0 + 1.2 * moved));
	float2 outward = -n / max(length(n), 0.00001);
	float lit = pow(saturate(dot(outward, normalize(sun))), 12.0);
	float3 lc = to_out(lerp(float3(0.416, 0.941, 0.678), sun_colour, lit));
	l = saturate(l * (1.0 + lit));
	float bar = sky_bar(v.uv * float2(1920.0, 1080.0), 42.0) * sky * edge * smoothstep(0.0, 0.25, 1.0 - v.uv.y);
	l = max(l, bar);
	float3 c = image.Sample(lin, v.uv).rgb * a;
	return float4(c * (1.0 - l) + lc * l, a * (1.0 - l) + l);
}
technique Blur { pass { vertex_shader = VS(v); pixel_shader = PSBlur(v); } }
technique Keep { pass { vertex_shader = VS(v); pixel_shader = PSKeep(v); } }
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
	d.hour = obs.obs_data_get_double(s, "hour")
end
info.get_defaults = function(s)
	obs.obs_data_set_default_string(s, "camera", "Webcam")
	obs.obs_data_set_default_double(s, "radius", 95)
	obs.obs_data_set_default_double(s, "smoothing", 0.7)
	obs.obs_data_set_default_double(s, "line", 0.45)
	obs.obs_data_set_default_double(s, "sky", 0.22)
	obs.obs_data_set_default_double(s, "motion", 1)
	obs.obs_data_set_default_double(s, "hour", -1)
end
info.get_properties = function()
	local p = obs.obs_properties_create()
	obs.obs_properties_add_text(p, "camera", "Camera source", obs.OBS_TEXT_DEFAULT)
	obs.obs_properties_add_float_slider(p, "radius", "Distance around you", 30, 200, 1)
	obs.obs_properties_add_float_slider(p, "smoothing", "Calmness (higher follows slower)", 0, 0.95, 0.01)
	obs.obs_properties_add_float_slider(p, "line", "Line (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "sky", "Polarised sky (0 turns it off)", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "motion", "Glow when you move", 0, 1, 0.01)
	obs.obs_properties_add_float_slider(p, "hour", "Hour of the sun (-1 follows the clock)", -1, 24, 0.1)
	return p
end
info.create = function(settings, source)
	local d = { source = source, fresh = true, p = {} }
	read(d, settings)
	obs.obs_enter_graphics()
	d.effect = obs.gs_effect_create(EFFECT, "kataglyphis_silhouette", nil)
	if d.effect ~= nil then
		for _, n in ipairs({ "image", "prev", "shape", "dir", "sigma", "keep", "line_alpha", "is_linear", "sky", "motion", "sun", "sun_colour" }) do
			d.p[n] = obs.gs_effect_get_param_by_name(d.effect, n)
		end
		d.cam = obs.gs_texrender_create(obs.GS_RGBA, obs.GS_ZS_NONE)
		d.cut = obs.gs_texrender_create(obs.GS_RGBA, obs.GS_ZS_NONE)
		d.a = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.b = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.now = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
		d.old = obs.gs_texrender_create(obs.GS_RGBA16F, obs.GS_ZS_NONE)
	else
		obs.script_log(obs.LOG_ERROR, "silhouette: the shader did not compile")
	end
	obs.obs_leave_graphics()
	d.v2 = obs.vec2()
	d.v3 = obs.vec3()
	return d
end
info.destroy = function(d)
	obs.obs_enter_graphics()
	for _, n in ipairs({ "cam", "cut", "a", "b", "now", "old" }) do
		if d[n] ~= nil then obs.gs_texrender_destroy(d[n]) end
	end
	if d.effect ~= nil then obs.gs_effect_destroy(d.effect) end
	obs.obs_leave_graphics()
end
info.update = function(d, settings) read(d, settings) end
info.video_tick = function(d, seconds) d.due = true end
-- OBS takes a Lua filter without a size for 0 x 0 pixels and never draws it.
local function size(name)
	return function(d)
		local target = obs.obs_filter_get_target(d.source)
		return target ~= nil and obs[name](target) or 0
	end
end
info.get_width = size("obs_source_get_base_width")
info.get_height = size("obs_source_get_base_height")

-- The sun crosses from left to right between 6 and 18 o'clock, the moon in the other twelve hours.
local function sky_light(d)
	local now = os.date("*t")
	local hour = d.hour >= 0 and d.hour or now.hour + now.min / 60
	local angle = math.pi * (((hour - 6) % 12) / 12 * 0.8 + 0.1)
	obs.vec2_set(d.v2, -0.72 * math.cos(angle), -0.72 * math.sin(angle))
	obs.gs_effect_set_vec2(d.p.sun, d.v2)
	if hour >= 6 and hour < 18 then obs.vec3_set(d.v3, 1.0, 0.851, 0.541) else obs.vec3_set(d.v3, 0.80, 0.88, 1.0) end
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
		obs.gs_effect_set_float(d.p.line_alpha, d.line)
		obs.gs_effect_set_float(d.p.sky, d.sky)
		obs.gs_effect_set_float(d.p.motion, d.motion)
		sky_light(d)
		obs.gs_effect_set_float(d.p.is_linear, linear and 1 or 0)
		obs.gs_blend_state_push()
		obs.gs_blend_function(obs.GS_BLEND_ONE, obs.GS_BLEND_INVSRCALPHA)
		while obs.gs_effect_loop(d.effect, "Draw") do obs.gs_draw_sprite(cam, 0, w, h) end
		obs.gs_blend_state_pop()
	end
	obs.gs_enable_framebuffer_srgb(fb)
end

obs.obs_register_source(info)
function script_description() return "Filter: a blurred area and a fine line that follow the person." end
