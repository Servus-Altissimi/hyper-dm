sampler Frame : register(s0);
// Sharpness, vignette, grain, time.
float4 Amount : register(c0);
float4 Texel : register(c4);

// The colours are in the correction table, which everyone has. Anything wider than direct neighbours makes halos around the gun.
float4 main(float2 uv : TEXCOORD0) : COLOR {
	float4 mid = tex2D(Frame, uv);
	float3 n = tex2D(Frame, uv + float2(0, -Texel.y)).rgb;
	float3 s = tex2D(Frame, uv + float2(0, Texel.y)).rgb;
	float3 e = tex2D(Frame, uv + float2(Texel.x, 0)).rgb;
	float3 w = tex2D(Frame, uv + float2(-Texel.x, 0)).rgb;

	// Sharpens less where there already is a hard edge.
	float3 low = min(mid.rgb, min(min(n, s), min(e, w)));
	float3 high = max(mid.rgb, max(max(n, s), max(e, w)));
	float3 room = sqrt(saturate(min(low, 1 - high) / max(high, 0.02)));
	float3 weight = room * -Amount.x;
	float3 c = saturate((mid.rgb + (n + s + e + w) * weight) / (1 + 4 * weight));

	float2 off = uv - 0.5;
	c *= 1 - Amount.y * dot(off, off) * 2;
	// A little noise hides the steps in dark gradients.
	float noise = frac(sin(dot(uv + Amount.w, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
	c += noise * Amount.z;
	return float4(c, mid.a);
}
