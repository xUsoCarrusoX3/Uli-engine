package shaders;

import flixel.system.FlxAssets.FlxShader;

class AmbientGlassShader extends FlxShader
{
	@:glFragmentSource('
		#pragma header

		uniform vec4 uUvRect;
		uniform float uBlurRadius;
		uniform float uSaturation;
		uniform float uBrightness;
		uniform float uEdgeVignette;

		vec3 _applyVibrancy(vec3 col, float sat, float bri)
		{
			float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
			vec3 satCol = mix(vec3(luma), col, sat);
			// Lift shadows slightly so dark regions retain tinted glass glow
			satCol = pow(clamp(satCol, 0.0, 1.0), vec3(0.92));
			return satCol * bri;
		}

		void main()
		{
			vec2 localUv = openfl_TextureCoordv;
			vec2 baseUv = vec2(
				uUvRect.x + localUv.x * uUvRect.z,
				uUvRect.y + localUv.y * uUvRect.w
			);

			float radius = max(uBlurRadius, 0.002);
			vec3 accum = vec3(0.0);
			float weightSum = 0.0;

			// 24-tap concentric Vogel spiral Gaussian weights (sigma ~ radius * 0.55)
			const float GOLDEN_ANGLE = 2.39996323;
			for (int i = 0; i < 24; i++)
			{
				float fi = float(i) + 0.5;
				float rNorm = sqrt(fi / 24.0);
				float theta = fi * GOLDEN_ANGLE;
				vec2 offset = vec2(cos(theta), sin(theta)) * (rNorm * radius);
				vec2 sampleUv = clamp(baseUv + offset, vec2(0.003), vec2(0.997));
				float w = exp(-2.2 * rNorm * rNorm);
				vec4 tap = flixel_texture2D(bitmap, sampleUv);
				accum += tap.rgb * w;
				weightSum += w;
			}

			vec3 blurred = accum / max(weightSum, 0.0001);
			vec3 glass = _applyVibrancy(blurred, uSaturation, uBrightness);

			// Soft radial + top/bottom dark glass scrim so foreground UI/video stands out
			// Use horizontal baseUv so narrow side wings never cast a dark shadow next to the video edge
			vec2 centered = vec2((baseUv.x - 0.5) * 2.0, (localUv.y - 0.5) * 2.0);
			float radial = clamp(dot(centered, centered) * 0.5, 0.0, 1.0);
			glass *= (1.0 - uEdgeVignette * radial);

			// Tiny 1/255 tri-dither to prevent dark gradient banding
			float noise = fract(sin(dot(localUv * 1024.0, vec2(12.9898, 78.233))) * 43758.5453);
			glass += (noise - 0.5) / 255.0;

			gl_FragColor = vec4(clamp(glass, 0.0, 1.0), 1.0) * openfl_Alphav;
		}
	')
	public function new()
	{
		super();
		uUvRect.value = [0.0, 0.0, 1.0, 1.0];
		uBlurRadius.value = [0.052];
		uSaturation.value = [1.40];
		uBrightness.value = [0.58];
		uEdgeVignette.value = [0.36];
	}
}
