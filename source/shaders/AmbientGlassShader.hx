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

			vec3 blurred;
			if (uBlurRadius <= 0.0005)
			{
				// Pre-blurred texture (e.g. buildPyramidBlurBitmap): single tap avoids 24x redundant fetches
				blurred = flixel_texture2D(bitmap, clamp(baseUv, vec2(0.003), vec2(0.997))).rgb;
			}
			else
			{
				float radius = max(uBlurRadius, 0.002);
				// Precomputed normalized Vogel spiral Gaussian taps (8 taps GL_ES mobile, 24 taps desktop)
				blurred = vec3(0.0);
				#ifdef GL_ES
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.090594, 0.233008) * radius, vec2(0.003), vec2(0.997))).rgb * 0.270388;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.388318, -0.191596) * radius, vec2(0.003), vec2(0.997))).rgb * 0.205379;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.536737, -0.156247) * radius, vec2(0.003), vec2(0.997))).rgb * 0.156000;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.343404, 0.565308) * radius, vec2(0.003), vec2(0.997))).rgb * 0.118493;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.145869, -0.735678) * radius, vec2(0.003), vec2(0.997))).rgb * 0.090004;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.668303, 0.490786) * radius, vec2(0.003), vec2(0.997))).rgb * 0.068365;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.896116, 0.097342) * radius, vec2(0.003), vec2(0.997))).rgb * 0.051928;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.639148, -0.727317) * radius, vec2(0.003), vec2(0.997))).rgb * 0.039443;
				#else
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.052304, 0.134527) * radius, vec2(0.003), vec2(0.997))).rgb * 0.098505;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.224196, -0.110618) * radius, vec2(0.003), vec2(0.997))).rgb * 0.089877;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.309885, -0.090209) * radius, vec2(0.003), vec2(0.997))).rgb * 0.082005;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.198265, 0.326381) * radius, vec2(0.003), vec2(0.997))).rgb * 0.074822;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.084218, -0.424744) * radius, vec2(0.003), vec2(0.997))).rgb * 0.068268;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.385845, 0.283356) * radius, vec2(0.003), vec2(0.997))).rgb * 0.062289;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.517373, 0.056200) * radius, vec2(0.003), vec2(0.997))).rgb * 0.056833;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.369012, -0.419916) * radius, vec2(0.003), vec2(0.997))).rgb * 0.051855;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.012297, 0.594992) * radius, vec2(0.003), vec2(0.997))).rgb * 0.047313;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.434482, -0.455037) * radius, vec2(0.003), vec2(0.997))).rgb * 0.043169;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.659959, 0.044199) * radius, vec2(0.003), vec2(0.997))).rgb * 0.039387;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.540525, 0.432434) * radius, vec2(0.003), vec2(0.997))).rgb * 0.035937;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.110994, -0.713101) * radius, vec2(0.003), vec2(0.997))).rgb * 0.032790;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.415536, 0.624363) * radius, vec2(0.003), vec2(0.997))).rgb * 0.029918;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.754642, -0.186232) * radius, vec2(0.003), vec2(0.997))).rgb * 0.027297;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.705381, -0.385060) * radius, vec2(0.003), vec2(0.997))).rgb * 0.024906;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.268278, 0.784555) * radius, vec2(0.003), vec2(0.997))).rgb * 0.022725;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.342056, -0.782409) * radius, vec2(0.003), vec2(0.997))).rgb * 0.020734;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.802728, 0.355613) * radius, vec2(0.003), vec2(0.997))).rgb * 0.018918;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.854314, 0.287485) * radius, vec2(0.003), vec2(0.997))).rgb * 0.017261;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.446784, -0.809043) * radius, vec2(0.003), vec2(0.997))).rgb * 0.015749;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.222287, 0.920012) * radius, vec2(0.003), vec2(0.997))).rgb * 0.014370;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(-0.803423, -0.540381) * radius, vec2(0.003), vec2(0.997))).rgb * 0.013111;
				blurred += flixel_texture2D(bitmap, clamp(baseUv + vec2(0.978486, -0.147415) * radius, vec2(0.003), vec2(0.997))).rgb * 0.011963;
				#endif
			}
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
