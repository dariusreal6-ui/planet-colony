shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled;
// Вода 3D-плиток и моря: анимированная рябь, светлые «нити» и солнечные блики.
// Всё в мировых координатах — соседние гексы и море образуют единую поверхность.
// Только отображение: время берётся из TIME, состояние игры не трогается.

uniform vec3 deep_color : source_color = vec3(0.035, 0.14, 0.25);
uniform vec3 shallow_color : source_color = vec3(0.11, 0.34, 0.52);
uniform vec3 glint_color : source_color = vec3(1.0, 0.88, 0.62);
uniform vec3 foam_color : source_color = vec3(0.82, 0.92, 0.97);
uniform float wave_scale = 0.62;
uniform float wave_speed = 0.34;
uniform float glint_strength = 0.42;
uniform float foam_strength = 0.18;
uniform float opacity = 0.88;
uniform float ripple_strength = 1.8;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec3 v_axis_x;
varying vec3 v_axis_y;
varying vec3 v_axis_z;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float water_height(vec2 p, float t) {
	float a = vnoise(p + vec2(t * 0.16, t * 0.09));
	float b = vnoise(p * 2.13 + vec2(-t * 0.22, t * 0.17) + vec2(13.7, 7.1));
	float c = vnoise(p * 4.31 + vec2(t * 0.31, -t * 0.24) + vec2(41.3, 19.9));
	return a * 0.55 + b * 0.30 + c * 0.15;
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Оси мира в пространстве вида — пригодятся для волновой нормали в fragment.
	v_axis_x = (MODELVIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz;
	v_axis_y = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	v_axis_z = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 p = v_wpos.xz * wave_scale;
	// На боковинах водяных колонн рябь чуть сдвигается по высоте.
	float y_shift = v_wpos.y * 0.22;
	float h0 = water_height(p + vec2(0.0, y_shift), t);
	float hx = water_height(p + vec2(0.08, y_shift), t);
	float hz = water_height(p + vec2(0.0, 0.08 + y_shift), t);
	float crest = smoothstep(0.42, 0.74, h0);
	vec3 col = mix(deep_color, shallow_color, crest);
	// Светлые «нити» на гребнях волн.
	float caustic = smoothstep(0.55, 0.80, h0) * (0.55 + 0.45 * vnoise(p * 3.7 + vec2(t * 0.5, -t * 0.33)));
	col += shallow_color * caustic * 0.32;
	// Солнечные блики: мелкие искры-штрихи (два масштаба), бегущие по воде.
	float glint = smoothstep(0.64, 0.78, vnoise(p * 7.3 + vec2(t * 1.2, -t * 0.8) + vec2(5.1, 2.3)));
	glint *= smoothstep(0.56, 0.76, vnoise(p * 13.7 + vec2(-t * 0.9, t * 1.1) + vec2(23.7, 11.4)));
	glint *= smoothstep(0.38, 0.66, h0);
	col = mix(col, glint_color, glint * glint_strength);
	// Очень редкая пена на самых высоких гребнях.
	float foam = smoothstep(0.86, 0.95, vnoise(p * 3.0 + vec2(-t * 0.3, t * 0.24) + vec2(23.0, 11.0)));
	col = mix(col, foam_color, foam * foam_strength);
	ALBEDO = col;
	ROUGHNESS = mix(0.26, 0.09, crest);
	METALLIC = 0.10;
	SPECULAR = 0.55;
	// Волновая нормаль (в мировых осях) — только для верхних граней.
	float topness = smoothstep(0.55, 0.92, normalize(v_wnrm).y);
	vec3 wn = normalize(vec3((h0 - hx) * ripple_strength, 1.0, (h0 - hz) * ripple_strength));
	vec3 wave_vn = normalize(wn.x * v_axis_x + wn.y * v_axis_y + wn.z * v_axis_z);
	vec3 geom_vn = normalize(v_wnrm.x * v_axis_x + v_wnrm.y * v_axis_y + v_wnrm.z * v_axis_z);
	NORMAL = normalize(mix(geom_vn, wave_vn, topness));
	ALPHA = mix(opacity, min(opacity + 0.06, 1.0), topness);
}
