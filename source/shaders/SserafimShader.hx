package shaders;

import flixel.system.FlxAssets.FlxShader;
import flixel.util.FlxColor;

class SserafimShader extends FlxShader
{
	public var darkenAmount(default, set):Float = 0.0;
	public var pulseLightColor(default, set):FlxColor = FlxColor.WHITE;
	public var pulseLightStrength(default, set):Float = 0.0;
	public var truckLightStrength(default, set):Float = 0.0;
	public var isCharacter(default, set):Bool = false;

	public var baseHue(default, set):Float = 0.0;
	public var baseSaturation(default, set):Float = 0.0;
	public var baseBrightness(default, set):Float = 0.0;
	public var baseContrast(default, set):Float = 0.0;

	public function setAdjustColor(b:Float, h:Float, c:Float, s:Float)
	{
		baseBrightness = b;
		baseHue = h;
		baseContrast = c;
		baseSaturation = s;
	}

	static inline function clamp01(v:Float):Float
	{
		return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
	}

	function updateBruhColor():Void
	{
		var r:Float = pulseLightColor.red / 255.0;
		var g:Float = pulseLightColor.green / 255.0;
		var b:Float = pulseLightColor.blue / 255.0;
		var cMin:Float = Math.min(Math.min(r, g), b);
		var cMax:Float = Math.max(Math.max(r, g), b);
		var delta:Float = cMax - cMin;
		var h:Float = 0.0;
		var s:Float = 0.0;
		var l:Float = (cMax + cMin) * 0.5;
		if (delta != 0.0)
		{
			s = (l < 0.5) ? (delta / (cMax + cMin)) : (delta / (2.0 - cMax - cMin));
			var deltaR:Float = (((cMax - r) / 6.0) + (delta * 0.5)) / delta;
			var deltaG:Float = (((cMax - g) / 6.0) + (delta * 0.5)) / delta;
			var deltaB:Float = (((cMax - b) / 6.0) + (delta * 0.5)) / delta;
			if (r == cMax)
				h = deltaB - deltaG;
			else if (g == cMax)
				h = (1.0 / 3.0) + deltaR - deltaB;
			else
				h = (2.0 / 3.0) + deltaG - deltaR;
			h = h - Math.floor(h);
		}

		var ps:Float = Math.isNaN(pulseLightStrength) ? 0.0 : pulseLightStrength;
		l *= ps;

		if (s == 0.0)
		{
			uBruhColor.value = [l, l, l];
			return;
		}
		var bVal:Float = (l < 0.5) ? (l * (1.0 + s)) : (l + s - s * l);
		var aVal:Float = 2.0 * l - bVal;
		var hf:Float = h - Math.floor(h);
		var hr:Float = clamp01(Math.abs(hf * 6.0 - 3.0) - 1.0);
		var hg:Float = clamp01(2.0 - Math.abs(hf * 6.0 - 2.0));
		var hb:Float = clamp01(2.0 - Math.abs(hf * 6.0 - 4.0));
		var span:Float = bVal - aVal;
		uBruhColor.value = [aVal + hr * span, aVal + hg * span, aVal + hb * span];
	}

	function set_baseHue(val:Float):Float
	{
		baseHue = val;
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

	function set_baseSaturation(val:Float):Float
	{
		baseSaturation = val;
		var v:Float = val > 0.0 ? val * 3.0 : val;
		uSatFactor.value = [1.0 + (v / 100.0)];
		return val;
	}

	function set_baseBrightness(val:Float):Float
	{
		baseBrightness = val;
		uBrightOffset.value = [val / 255.0];
		return val;
	}

	function set_baseContrast(val:Float):Float
	{
		baseContrast = val;
		var v:Float = 1.0 + (val / 100.0);
		if (v > 1.0)
		{
			v = (((0.00852259 * Math.exp(4.76454 * (v - 1.0))) * 1.01) - 0.0086078159) * 10.0;
			v += 1.0;
		}
		uContrastFactor.value = [v];
		return val;
	}

	function set_darkenAmount(val:Float):Float
	{
		darkenAmount = val;
		darkAmt.value = [val];
		return val;
	}

	function set_pulseLightColor(col:FlxColor):FlxColor
	{
		pulseLightColor = col;
		updateBruhColor();
		return col;
	}

	function set_pulseLightStrength(val:Float):Float
	{
		pulseLightStrength = val;
		pulseStrength.value = [val];
		updateBruhColor();
		return val;
	}

	function set_truckLightStrength(val:Float):Float
	{
		truckLightStrength = val;
		truckStrength.value = [val];
		return val;
	}

	function set_isCharacter(val:Bool):Bool
	{
		isCharacter = val;
		isCharVal.value = [val ? 1.0 : 0.0];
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

		uniform float darkAmt;
		uniform vec3 uBruhColor;
		uniform float pulseStrength;
		uniform float truckStrength;
		uniform float isCharVal;

		const vec3 grayscaleValues = vec3(0.3098039215686275, 0.607843137254902, 0.0823529411764706);
		const float lightMultiplier = 0.07;

		vec3 applyHSBCEffect(vec3 color)
		{
			color = color + uBrightOffset;
			color = vec3(dot(uHueRow0, color), dot(uHueRow1, color), dot(uHueRow2, color));
			color = clamp((color - 0.25) * uContrastFactor + 0.25, 0.0, 1.0);
			vec3 grayscale = vec3(dot(color, grayscaleValues));
			return clamp(mix(grayscale, color, uSatFactor), 0.0, 1.0);
		}

		void main()
		{
			vec4 col = flixel_texture2D(bitmap, openfl_TextureCoordv);
			vec3 unpremultipliedColor = col.a > 0.0001 ? col.rgb / col.a : col.rgb;
			vec3 outColor = applyHSBCEffect(unpremultipliedColor);

			float combinedAlpha = truckStrength + pulseStrength;
			float darkFactor = (combinedAlpha * lightMultiplier) + darkAmt;
			if (darkAmt > 0.65)
				darkFactor = (combinedAlpha * (-1.0 * lightMultiplier)) + darkAmt;

			vec3 multiplyColor;
			if (isCharVal > 0.5)
			{
				multiplyColor = mix(vec3(1.0), vec3(0.0), clamp(darkFactor / 5.0, 0.0, 1.0));
				multiplyColor = mix(multiplyColor, uBruhColor, clamp(darkFactor / 3.0, 0.0, 1.0));
			}
			else
			{
				multiplyColor = mix(vec3(1.0), vec3(0.0), clamp(darkFactor, 0.0, 1.0));
				multiplyColor = mix(multiplyColor, uBruhColor, clamp(darkFactor / 2.0, 0.0, 1.0));
			}

			outColor *= multiplyColor;
			gl_FragColor = vec4(outColor.rgb * col.a, col.a);
		}
	')
	public function new(char:Bool = false)
	{
		super();

		darkenAmount = 0.0;
		pulseLightColor = FlxColor.WHITE;
		pulseLightStrength = 0.0;
		truckLightStrength = 0.0;
		isCharacter = char;

		baseHue = 0;
		baseSaturation = 0;
		baseBrightness = 0;
		baseContrast = 0;
	}
}
