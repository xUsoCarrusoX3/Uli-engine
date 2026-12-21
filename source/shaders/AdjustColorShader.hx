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
		uHue.value = [val];
		return val;
	}

	function set_saturation(val:Float):Float
	{
		saturation = val;
		uSaturation.value = [val];
		return val;
	}

	function set_brightness(val:Float):Float
	{
		brightness = val;
		uBrightness.value = [val];
		return val;
	}

	function set_contrast(val:Float):Float
	{
		contrast = val;
		uContrast.value = [val];
		return val;
	}

	@:glFragmentSource('
		#pragma header

		uniform float uHue;
		uniform float uSaturation;
		uniform float uBrightness;
		uniform float uContrast;

		const vec3 grayscaleValues = vec3(0.3098039215686275, 0.607843137254902, 0.0823529411764706);
		const float e = 2.718281828459045;

		vec3 applyHueRotate(vec3 aColor, float aHue)
		{
			float angle = radians(aHue);
			mat3 m1 = mat3(0.213, 0.213, 0.213, 0.715, 0.715, 0.715, 0.072, 0.072, 0.072);
			mat3 m2 = mat3(0.787, -0.213, -0.213, -0.715, 0.285, -0.715, -0.072, -0.072, 0.928);
			mat3 m3 = mat3(-0.213, 0.143, -0.787, -0.715, 0.140, 0.715, 0.928, -0.283, 0.072);
			mat3 m = m1 + cos(angle) * m2 + sin(angle) * m3;
			return m * aColor;
		}

		vec3 applySaturation(vec3 aColor, float value)
		{
			if (value > 0.0) { value = value * 3.0; }
			value = (1.0 + (value / 100.0));
			vec3 grayscale = vec3(dot(aColor, grayscaleValues));
			return clamp(mix(grayscale, aColor, value), 0.0, 1.0);
		}

		vec3 applyContrast(vec3 aColor, float value)
		{
			value = (1.0 + (value / 100.0));
			if (value > 1.0)
			{
				value = (((0.00852259 * pow(e, 4.76454 * (value - 1.0))) * 1.01) - 0.0086078159) * 10.0;
				value += 1.0;
			}
			return clamp((aColor - 0.25) * value + 0.25, 0.0, 1.0);
		}

		void main()
		{
			vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);
			if (color.a <= 0.0)
			{
				gl_FragColor = vec4(0.0);
				return;
			}
			vec3 rgb = color.rgb / color.a;
			rgb = rgb + (uBrightness / 255.0);
			rgb = applyHueRotate(rgb, uHue);
			rgb = applyContrast(rgb, uContrast);
			rgb = applySaturation(rgb, uSaturation);
			rgb = clamp(rgb, 0.0, 1.0);
			gl_FragColor = vec4(rgb * color.a, color.a);
		}
	')
	public function new(h:Float = 0, s:Float = 0, b:Float = 0, c:Float = 0)
	{
		super();
		setAdjustColor(h, s, b, c);
	}
}
