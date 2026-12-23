sampler Frame : register(s0);
float4 Texel : register(c4);

// The digits are dark grey. Under them the scene goes down to a third where it is dark, over them everything does where it is bright,
// and the last two layers bring all of it back up. So the scene comes out as it was, with the digits at triple strength on dark and plain on bright.
// Every readout is light or dark as a whole. Places are in the 480 lines of LAYERS and LAYOUT in tools/hud.py.
float4 dim(float2 uv, float way) {
	float wide = 480 * Texel.y / Texel.x;
	float side = min(uv.x, 1 - uv.x) * wide;
	float down = uv.y * 480;
	float cut = uv.x < 0.5 ? 114 : 142;
	float low = side < cut ? 14 : cut;
	float high = side < cut ? cut : 214;
	float sum = 0;
	for (int i = 0; i < 8; i++)
		for (int j = 0; j < 3; j++) {
			float x = lerp(low, high, (i + 0.5) / 8) / wide;
			sum += dot(tex2D(Frame, float2(uv.x < 0.5 ? x : 1 - x, (437 + j * 12) / 480.0)).rgb, float3(0.2126, 0.7152, 0.0722));
		}
	float where = (sum / 24 - 0.5) * way;
	float within = min(min(side - 14, 214 - side), min(down - 432, 468 - down));
	// Less than one step of noise hides what rounding a third leaves.
	float noise = frac(sin(dot(uv, float2(12.9898, 78.233))) * 43758.5453) / 255;
	return float4(noise.xxx, within > 0 && where > 0 ? 2.0 / 3 : 0);
}
