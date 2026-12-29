package shaders;

import flixel.system.FlxAssets.FlxShader;

class AdjustColorShader extends FlxShader
{
	public var hue(default, set):Float = 0;
	public var saturation(default, set):Float = 0;
	public var brightness(default, set):Float = 0;
	public var contrast(default, set):Float = 0;

	public function setAdjustColor(h:Float, s:Float, b:Float, c:Float)
	{
		this.hue = h;
		this.saturation = s;
		this.brightness = b;
		this.contrast = c;
	}

	function set_hue(val:Float):Float
	{
		hue = val;
		var angle:Float = val * Math.PI / 180.0;
		var c:Float = Math.cos(angle);
		var s:Float = Math.sin(angle);
		uHueRow0.value = [
			0.213 + c * 0.787 - s * 0.213,
			0.715 - c * 0.715 - s * 0.715,
			0.072 - c * 0.072 + s * 0.928
		];
		uHueRow1.value = [
			0.213 - c * 0.213 + s * 0.143,
			0.715 + c * 0.285 + s * 0.140,
			0.072 - c * 0.072 - s * 0.283
		];
		uHueRow2.value = [
			0.213 - c * 0.213 - s * 0.787,
			0.715 - c * 0.715 + s * 0.715,
			0.072 + c * 0.928 + s * 0.072
		];
		return val;
	}

	function set_saturation(val:Float):Float
	{
		saturation = val;
		var v:Float = val > 0.0 ? val * 3.0 : val;
		uSatFactor.value = [1.0 + (v / 100.0)];
		return val;
	}

	function set_brightness(val:Float):Float
	{
		brightness = val;
		uBrightOffset.value = [val / 255.0];
		return val;
	}

	function set_contrast(val:Float):Float
	{
		contrast = val;
		var v:Float = 1.0 + (val / 100.0);
		if (v > 1.0)
		{
			v = (((0.00852259 * Math.exp(4.76454 * (v - 1.0))) * 1.01) - 0.0086078159) * 10.0;
			v += 1.0;
		}
		uContrastFactor.value = [v];
		return val;
	}

	@:glFragmentSource('
		#pragma header

		uniform vec3 uHueRow0;
		uniform vec3 uHueRow1;
		uniform vec3 uHueRow2;
		uniform float uSatFactor;
		uniform float uBrightOffset;
		uniform float uContrastFactor;

		const vec3 grayscaleValues = vec3(0.3098039215686275, 0.607843137254902, 0.0823529411764706);

		void main()
		{
			vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);
			if (color.a <= 0.0)
			{
				gl_FragColor = vec4(0.0);
				return;
			}
			vec3 rgb = color.rgb / color.a;
			rgb = rgb + uBrightOffset;
			rgb = vec3(dot(uHueRow0, rgb), dot(uHueRow1, rgb), dot(uHueRow2, rgb));
			rgb = clamp((rgb - 0.25) * uContrastFactor + 0.25, 0.0, 1.0);
			vec3 grayscale = vec3(dot(rgb, grayscaleValues));
			rgb = clamp(mix(grayscale, rgb, uSatFactor), 0.0, 1.0);
			gl_FragColor = vec4(rgb * color.a, color.a);
		}
	')
	public function new(h:Float = 0, s:Float = 0, b:Float = 0, c:Float = 0)
	{
		super();
		setAdjustColor(h, s, b, c);
	}
}
