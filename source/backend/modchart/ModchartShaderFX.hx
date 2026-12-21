package backend.modchart;

import backend.modchart.ModchartModifiers.ModchartEvalState;
import flixel.FlxCamera;
import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;
import shaders.ErrorHandledShader.ErrorHandledRuntimeShader;

class ModchartShaderFX
{
	static final FRAG_SOURCE:String = "
		#pragma header

		uniform float uTime;
		uniform float uChromatic;
		uniform float uGlitch;
		uniform float uBarrel;
		uniform float uWave;
		uniform float uPixelate;
		uniform float uVignette;
		uniform float uHue;
		uniform float uSaturation;
		uniform float uInvert;

		float mcHash(float n) {
			return fract(sin(n) * 43758.5453123);
		}

		vec3 mcHueRotate(vec3 col, float deg) {
			float rad = deg * 0.0174532925;
			float c = cos(rad);
			float s = sin(rad);
			vec3 k = vec3(0.577350269);
			return col * c + cross(k, col) * s + k * dot(k, col) * (1.0 - c);
		}

		void main() {
			vec2 uv = openfl_TextureCoordv;

			// 1. Barrel / Fisheye lens distortion
			if (abs(uBarrel) > 0.0005) {
				vec2 centered = uv * 2.0 - 1.0;
				float r2 = dot(centered, centered);
				centered *= (1.0 + uBarrel * 0.35 * r2);
				uv = centered * 0.5 + 0.5;
			}

			// 2. Wave / liquid distortion
			if (uWave > 0.0002) {
				uv.x += sin(uv.y * 18.0 + uTime * 5.0) * uWave;
				uv.y += cos(uv.x * 14.0 + uTime * 4.2) * uWave * 0.65;
			}

			// 3. Glitch horizontal blocks
			if (uGlitch > 0.001) {
				float tSlice = floor(uTime * 18.0);
				float band = floor(uv.y * 22.0);
				float rnd = mcHash(band + tSlice * 13.7);
				if (rnd > (1.0 - uGlitch * 0.65)) {
					float shift = (mcHash(band * 3.1 + tSlice) - 0.5) * 0.16 * uGlitch;
					uv.x += shift;
				}
			}

			// 4. Pixelate / mosaic
			if (uPixelate > 0.001) {
				float blocks = mix(360.0, 24.0, clamp(uPixelate, 0.0, 1.0));
				vec2 grid = vec2(blocks, blocks * 0.5625);
				uv = (floor(uv * grid) + 0.5) / grid;
			}

			vec2 clampedUv = clamp(uv, vec2(0.001), vec2(0.999));
			vec4 baseCol = flixel_texture2D(bitmap, clampedUv);
			vec3 rgb = baseCol.rgb;

			// 5. Chromatic aberration (RGB split)
			float totalChr = uChromatic + (uGlitch > 0.001 ? uGlitch * 0.012 : 0.0);
			if (abs(totalChr) > 0.0002) {
				vec2 rUv = clamp(uv + vec2(totalChr, 0.0), vec2(0.001), vec2(0.999));
				vec2 bUv = clamp(uv - vec2(totalChr, 0.0), vec2(0.001), vec2(0.999));
				rgb.r = flixel_texture2D(bitmap, rUv).r;
				rgb.b = flixel_texture2D(bitmap, bUv).b;
			}

			// 6. Glitch scanlines
			if (uGlitch > 0.001) {
				float scan = sin(uv.y * 420.0 + uTime * 40.0) * 0.5 + 0.5;
				rgb *= (1.0 - uGlitch * 0.14 * scan);
			}

			// 7. Hue & Saturation
			if (abs(uHue) > 0.1) {
				rgb = mcHueRotate(rgb, uHue);
			}
			if (abs(uSaturation - 1.0) > 0.005) {
				float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
				rgb = mix(vec3(luma), rgb, uSaturation);
			}

			// 8. Color Invert
			if (uInvert > 0.001) {
				rgb = mix(rgb, vec3(1.0) - rgb, clamp(uInvert, 0.0, 1.0));
			}

			// 9. Vignette
			if (uVignette > 0.001) {
				vec2 d = openfl_TextureCoordv - vec2(0.5);
				float vig = clamp(1.0 - dot(d, d) * 2.4 * uVignette, 0.0, 1.0);
				rgb *= vig;
			}

			gl_FragColor = vec4(clamp(rgb, 0.0, 1.0), baseCol.a);
		}
	";

	public var shader:ErrorHandledRuntimeShader = null;
	public var filter:ShaderFilter = null;
	public var attached:Bool = false;
	var _attachedCams:Array<FlxCamera> = [];
	var _time:Float = 0.0;
	var _failed:Bool = false;

	public function new() {}

	function ensureShader():Bool
	{
		if (_failed) return false;
		if (!backend.ClientPrefs.data.shaders) return false;
		if (shader != null) return true;
		try
		{
			shader = new ErrorHandledRuntimeShader('ModchartShaderFX', FRAG_SOURCE);
			shader.onError = function(_) {
				_failed = true;
			};
			shader.setFloat('uTime', 0.0);
			shader.setFloat('uChromatic', 0.0);
			shader.setFloat('uGlitch', 0.0);
			shader.setFloat('uBarrel', 0.0);
			shader.setFloat('uWave', 0.0);
			shader.setFloat('uPixelate', 0.0);
			shader.setFloat('uVignette', 0.0);
			shader.setFloat('uHue', 0.0);
			shader.setFloat('uSaturation', 1.0);
			shader.setFloat('uInvert', 0.0);
			filter = new ShaderFilter(shader);
			return true;
		}
		catch (e:Dynamic)
		{
			trace('[ModchartShaderFX] Failed to init shader: ' + e);
			_failed = true;
			return false;
		}
	}

	public function apply(state:ModchartEvalState, elapsed:Float, targetCams:Array<FlxCamera>)
	{
		_time += elapsed;
		if (state == null || !state.hasAnyShaderFX || !backend.ClientPrefs.data.shaders)
		{
			if (attached) detach();
			return;
		}
		if (!ensureShader() || filter == null) return;

		shader.setFloat('uTime', _time);
		shader.setFloat('uChromatic', state.fxChromatic);
		shader.setFloat('uGlitch', state.fxGlitch);
		shader.setFloat('uBarrel', state.fxBarrel);
		shader.setFloat('uWave', state.fxWave);
		shader.setFloat('uPixelate', state.fxPixelate);
		shader.setFloat('uVignette', state.fxVignette);
		shader.setFloat('uHue', state.fxHue);
		shader.setFloat('uSaturation', state.fxSaturation);
		shader.setFloat('uInvert', state.fxInvert);

		if (!attached && targetCams != null)
		{
			_attachedCams = [];
			for (cam in targetCams)
			{
				if (cam == null) continue;
				var existing:Array<BitmapFilter> = (cam.filters != null) ? cam.filters.copy() : [];
				if (existing.indexOf(filter) < 0)
				{
					existing.push(filter);
					cam.filters = existing;
				}
				_attachedCams.push(cam);
			}
			attached = true;
		}
	}

	public function detach()
	{
		if (filter != null && _attachedCams != null)
		{
			for (cam in _attachedCams)
			{
				if (cam == null || cam.filters == null) continue;
				var idx:Int = cam.filters.indexOf(filter);
				if (idx >= 0)
				{
					var next:Array<BitmapFilter> = cam.filters.copy();
					next.remove(filter);
					cam.filters = next;
				}
			}
		}
		_attachedCams = [];
		attached = false;
	}

	public function destroy()
	{
		detach();
		filter = null;
		shader = null;
	}
}
