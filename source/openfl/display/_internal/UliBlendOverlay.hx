package openfl.display._internal;

#if !flash
import lime.utils.Int32Array;
import openfl.display.BitmapData;
import openfl.display.BlendMode;
import openfl.display.GraphicsShader;
import openfl.display.OpenGLRenderer;
import openfl.display.Shader;
import openfl.display.ShaderInput;
import openfl.display.ShaderParameter;
import openfl.display3D.Context3D;
import openfl.display3D.Context3DTextureFormat;
import openfl.display3D.textures.RectangleTexture;
import openfl.geom.ColorTransform;
import flixel.graphics.tile.FlxGraphicsShader;

/**
 * GPU backdrop-sampling emulation for OpenFL BlendModes that fixed-function
 * OpenGL/GLES blending cannot represent (`OVERLAY`, `HARDLIGHT`, `DIFFERENCE`,
 * `INVERT`, and `DARKEN`/`LIGHTEN` on mobile).
 *
 * Strictly lazy: zero textures or shaders are allocated unless a draw call
 * actually uses an unsupported blend mode.
 */
@:access(openfl.display.DisplayObjectRenderer)
@:access(openfl.display.OpenGLRenderer)
@:access(openfl.display.Shader)
@:access(openfl.display.ShaderInput)
@:access(openfl.display.ShaderParameter)
@:access(openfl.display._internal.ShaderBuffer)
@:access(openfl.display3D.Context3D)
@:access(openfl.display3D.Program3D)
@:access(openfl.display3D.textures.TextureBase)
class UliBlendOverlay
{
	static var _ctx:Dynamic = null;
	static var _backdropTex:RectangleTexture = null;
	static var _backdropW:Int = 0;
	static var _backdropH:Int = 0;
	static var _shader:UliAdvancedBlendShader = null;
	static var _disabledForCtx:Bool = false;

	public static inline function isAdvancedBlend(mode:BlendMode):Bool
	{
		if (mode == null) return false;
		return switch (mode)
		{
			case OVERLAY, HARDLIGHT, DIFFERENCE, INVERT:
				true;
			#if !desktop
			case DARKEN, LIGHTEN:
				true;
			#end
			default:
				false;
		};
	}

	public static inline function canReplaceShader(shader:Shader):Bool
	{
		if (shader == null) return false;
		return Type.getClass(shader) == FlxGraphicsShader;
	}

	static inline function blendKey(mode:BlendMode):Int
	{
		return switch (mode)
		{
			case OVERLAY: 1;
			case HARDLIGHT: 2;
			case DIFFERENCE: 3;
			case INVERT: 4;
			case DARKEN: 5;
			case LIGHTEN: 6;
			default: 0;
		};
	}

	static function resetForContext(ctx:Dynamic):Void
	{
		_ctx = ctx;
		_backdropTex = null;
		_backdropW = 0;
		_backdropH = 0;
		_shader = null;
		_disabledForCtx = false;
	}

	static function getShader():UliAdvancedBlendShader
	{
		if (_shader == null)
			_shader = new UliAdvancedBlendShader();
		return _shader;
	}

	/**
	 * Captures the current framebuffer viewport into the reusable backdrop texture,
	 * binds the blend shader, and applies all uniforms/attributes copied from
	 * `srcBuffer`. Returns the active shader on success, or `null` to fall back
	 * to the stock rendering path.
	 */
	public static function begin(
		renderer:OpenGLRenderer,
		srcBuffer:ShaderBuffer,
		bitmap:BitmapData,
		repeat:Bool,
		uMatrix:Array<Float>,
		alpha:Float,
		colorTransform:ColorTransform,
		bufferOffset:Int
	):Shader
	{
		#if lime
		var mode = renderer.__blendMode;
		if (!isAdvancedBlend(mode) || srcBuffer == null || !canReplaceShader(srcBuffer.shader))
			return null;

		var modeKey = blendKey(mode);
		if (modeKey == 0) return null;

		var context = renderer.__context3D;
		var gl = renderer.__gl;
		if (context == null || gl == null) return null;

		if (_ctx != context.__context)
			resetForContext(context.__context);

		if (_disabledForCtx) return null;

		var sampleBuffers:Dynamic = gl.getParameter(gl.SAMPLE_BUFFERS);
		if (sampleBuffers != null && (sampleBuffers : Int) > 0)
			return null;

		var vp:Int32Array = cast gl.getParameter(gl.VIEWPORT);
		if (vp == null || vp.length < 4) return null;
		var vx:Int = vp[0];
		var vy:Int = vp[1];
		var vw:Int = vp[2];
		var vh:Int = vp[3];
		if (vw <= 0 || vh <= 0) return null;

		var blendShader = getShader();
		if (blendShader == null) return null;

		// Ensure pending GL framebuffer/target state is active before copying.
		context.__flushGLFramebuffer();

		if (_backdropTex == null || _backdropW != vw || _backdropH != vh)
		{
			if (_backdropTex != null)
			{
				try _backdropTex.dispose() catch (_:Dynamic) {}
				_backdropTex = null;
			}
			try
			{
				_backdropTex = context.createRectangleTexture(vw, vh, Context3DTextureFormat.BGRA, false);
				if (_backdropTex == null) return null;
				var glTex = _backdropTex.__getTexture();
				if (glTex == null) return null;
				gl.activeTexture(gl.TEXTURE1);
				gl.bindTexture(gl.TEXTURE_2D, glTex);
				gl.copyTexImage2D(gl.TEXTURE_2D, 0, gl.RGBA, vx, vy, vw, vh, 0);
				gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
				gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
				gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
				gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
				gl.bindTexture(gl.TEXTURE_2D, null);
				gl.activeTexture(gl.TEXTURE0);
				_backdropW = vw;
				_backdropH = vh;
			}
			catch (_:Dynamic)
			{
				_disabledForCtx = true;
				return null;
			}
		}
		else
		{
			var glTex = _backdropTex.__getTexture();
			if (glTex == null) return null;
			gl.activeTexture(gl.TEXTURE1);
			gl.bindTexture(gl.TEXTURE_2D, glTex);
			gl.copyTexSubImage2D(gl.TEXTURE_2D, 0, 0, 0, vx, vy, vw, vh);
			gl.bindTexture(gl.TEXTURE_2D, null);
			gl.activeTexture(gl.TEXTURE0);
		}

		renderer.setShader(blendShader);
		if (blendShader.program == null || blendShader.program.__glProgram == null)
		{
			_disabledForCtx = true;
			renderer.__clearShader();
			return null;
		}
		blendShader.ensureCaches(gl);

		renderer.applyMatrix(uMatrix);
		renderer.applyBitmapData(bitmap, false, repeat);
		renderer.applyAlpha(alpha);
		renderer.applyColorTransform(colorTransform);

		// Bind source bitmap on unit 0 and captured backdrop on unit 1 through Context3D
		// so Context3D.__flushGLTextures() preserves both slots during drawTriangles().
		context.setTextureAt(1, _backdropTex);
		context.setSamplerStateAt(1, CLAMP, NEAREST, MIPNONE);

		// Force premultiplied alpha-over blending because the shader outputs exact
		// Porter-Duff composited RGB for the requested blend mode.
		context.setBlendFactors(ONE, ONE_MINUS_SOURCE_ALPHA);

		updateParams(context, blendShader, srcBuffer, bufferOffset);

		if (blendShader._locBitmap != null) gl.uniform1i(blendShader._locBitmap, 0);
		if (blendShader._locBackdrop != null) gl.uniform1i(blendShader._locBackdrop, 1);
		if (blendShader._locBlendMode != null) gl.uniform1i(blendShader._locBlendMode, modeKey);
		if (blendShader._locVpOrigin != null) gl.uniform2f(blendShader._locVpOrigin, vx, vy);
		if (blendShader._locVpSize != null) gl.uniform2f(blendShader._locVpSize, vw, vh);

		return blendShader;
		#else
		return null;
		#end
	}

	/**
	 * Advances per-chunk vertex attribute bindings for multi-chunk quad batches
	 * without re-copying the framebuffer.
	 */
	public static function updateChunk(
		renderer:OpenGLRenderer,
		shader:Shader,
		srcBuffer:ShaderBuffer,
		bufferOffset:Int
	):Void
	{
		#if lime
		var blendShader:UliAdvancedBlendShader = cast shader;
		var context = renderer.__context3D;
		var gl = renderer.__gl;
		if (context == null || gl == null || blendShader == null) return;
		updateParams(context, blendShader, srcBuffer, bufferOffset);
		if (blendShader._locBitmap != null) gl.uniform1i(blendShader._locBitmap, 0);
		if (blendShader._locBackdrop != null) gl.uniform1i(blendShader._locBackdrop, 1);
		#end
	}

	public static function finish(renderer:OpenGLRenderer, savedBlend:BlendMode):Void
	{
		var context = renderer.__context3D;
		if (context != null)
		{
			context.setTextureAt(1, null);
		}
		renderer.__blendMode = null;
		renderer.__setBlendMode(savedBlend != null ? savedBlend : NORMAL);
	}

	#if lime
	static function updateParams(
		context:Context3D,
		target:UliAdvancedBlendShader,
		srcBuffer:ShaderBuffer,
		bufferOffset:Int
	):Void
	{
		var gl = context.gl;

		for (i in 0...srcBuffer.inputCount)
		{
			var srcInp = srcBuffer.inputRefs[i];
			if (srcInp == null) continue;
			var dstInp = target.findInput(srcInp.name);
			var inputData = srcBuffer.inputs[i];
			if (dstInp != null && inputData != null)
			{
				dstInp.__updateGL(context, 0, inputData, srcBuffer.inputFilter[i], srcBuffer.inputMipFilter[i], srcBuffer.inputWrap[i]);
			}
		}

		if (srcBuffer.paramDataLength > 0)
		{
			if (srcBuffer.paramDataBuffer == null)
				srcBuffer.paramDataBuffer = gl.createBuffer();
			context.__bindGLArrayBuffer(srcBuffer.paramDataBuffer);
			gl.bufferData(gl.ARRAY_BUFFER, srcBuffer.paramData, gl.DYNAMIC_DRAW);
		}
		else
		{
			context.__bindGLArrayBuffer(null);
		}

		var boolIndex = 0;
		var floatIndex = 0;
		var intIndex = 0;
		var boolCount = srcBuffer.paramBoolCount;
		var floatCount = srcBuffer.paramFloatCount;
		var paramData = srcBuffer.paramData;

		for (i in 0...srcBuffer.paramCount)
		{
			if (i < boolCount)
			{
				var srcRef = srcBuffer.paramRefs_Bool[boolIndex];
				boolIndex++;
				if (srcRef == null) continue;
				var dstRef = target.findBool(srcRef.name);
				if (dstRef == null) continue;

				var ovVal:Array<Bool> = null;
				for (j in 0...srcBuffer.overrideBoolCount)
				{
					if (srcRef.name == srcBuffer.overrideBoolNames[j])
					{
						ovVal = srcBuffer.overrideBoolValues[j];
						break;
					}
				}
				if (ovVal != null)
					dstRef.__updateGL(context, ovVal);
				else
					dstRef.__updateGLFromBuffer(context, paramData, srcBuffer.paramPositions[i], srcBuffer.paramLengths[i], bufferOffset);
			}
			else if (i < boolCount + floatCount)
			{
				var srcRef = srcBuffer.paramRefs_Float[floatIndex];
				floatIndex++;
				if (srcRef == null) continue;
				var dstRef = target.findFloat(srcRef.name);
				if (dstRef == null) continue;

				var ovVal:Array<Float> = null;
				for (j in 0...srcBuffer.overrideFloatCount)
				{
					if (srcRef.name == srcBuffer.overrideFloatNames[j])
					{
						ovVal = srcBuffer.overrideFloatValues[j];
						break;
					}
				}
				if (ovVal != null)
					dstRef.__updateGL(context, ovVal);
				else
					dstRef.__updateGLFromBuffer(context, paramData, srcBuffer.paramPositions[i], srcBuffer.paramLengths[i], bufferOffset);
			}
			else
			{
				var srcRef = srcBuffer.paramRefs_Int[intIndex];
				intIndex++;
				if (srcRef == null) continue;
				var dstRef = target.findInt(srcRef.name);
				if (dstRef == null) continue;

				var ovVal:Array<Int> = null;
				for (j in 0...srcBuffer.overrideIntCount)
				{
					if (srcRef.name == srcBuffer.overrideIntNames[j])
					{
						ovVal = cast srcBuffer.overrideIntValues[j];
						break;
					}
				}
				if (ovVal != null)
					dstRef.__updateGL(context, ovVal);
				else
					dstRef.__updateGLFromBuffer(context, paramData, srcBuffer.paramPositions[i], srcBuffer.paramLengths[i], bufferOffset);
			}
		}

		// Re-apply renderer-driven openfl_* uniforms from target fields so we never
		// mutate srcBuffer's override arrays.
		if (target.__matrix != null) target.__matrix.__updateGL(context);
		if (target.__alpha != null) target.__alpha.__updateGL(context);
		if (target.__textureSize != null) target.__textureSize.__updateGL(context);
		if (target.__hasColorTransform != null) target.__hasColorTransform.__updateGL(context);
		if (target.__colorMultiplier != null) target.__colorMultiplier.__updateGL(context);
		if (target.__colorOffset != null) target.__colorOffset.__updateGL(context);
	}
	#end
}

@:access(openfl.display.Shader)
@:access(openfl.display3D.Program3D)
private class UliAdvancedBlendShader extends GraphicsShader
{
	public var _locBitmap:Dynamic = null;
	public var _locBackdrop:Dynamic = null;
	public var _locBlendMode:Dynamic = null;
	public var _locVpOrigin:Dynamic = null;
	public var _locVpSize:Dynamic = null;

	var _cachedProgram:Dynamic = null;
	var _inputMap:Map<String, ShaderInput<BitmapData>> = null;
	var _boolMap:Map<String, ShaderParameter<Bool>> = null;
	var _floatMap:Map<String, ShaderParameter<Float>> = null;
	var _intMap:Map<String, ShaderParameter<Int>> = null;

	@:glVertexSource("
		attribute float openfl_Alpha;
		attribute vec4 openfl_ColorMultiplier;
		attribute vec4 openfl_ColorOffset;
		attribute vec4 openfl_Position;
		attribute vec2 openfl_TextureCoord;

		attribute float alpha;
		attribute vec4 colorMultiplier;
		attribute vec4 colorOffset;

		varying float openfl_Alphav;
		varying vec4 openfl_ColorMultiplierv;
		varying vec4 openfl_ColorOffsetv;
		varying vec2 openfl_TextureCoordv;

		uniform mat4 openfl_Matrix;
		uniform bool openfl_HasColorTransform;
		uniform vec2 openfl_TextureSize;
		uniform bool hasColorTransform;

		void main(void)
		{
			openfl_Alphav = openfl_Alpha * alpha;
			openfl_TextureCoordv = openfl_TextureCoord;

			if (hasColorTransform)
			{
				openfl_ColorOffsetv = colorOffset / 255.0;
				openfl_ColorMultiplierv = colorMultiplier;
			}
			else if (openfl_HasColorTransform)
			{
				openfl_ColorOffsetv = openfl_ColorOffset / 255.0;
				openfl_ColorMultiplierv = openfl_ColorMultiplier;
			}

			gl_Position = openfl_Matrix * openfl_Position;
		}
	")
	@:glFragmentSource("
		varying float openfl_Alphav;
		varying vec4 openfl_ColorMultiplierv;
		varying vec4 openfl_ColorOffsetv;
		varying vec2 openfl_TextureCoordv;

		uniform bool openfl_HasColorTransform;
		uniform vec2 openfl_TextureSize;
		uniform sampler2D bitmap;

		uniform bool hasTransform;
		uniform bool hasColorTransform;
		uniform sampler2D uBackdrop;
		uniform int uBlendMode;
		uniform vec2 uViewportOrigin;
		uniform vec2 uViewportSize;

		vec4 flixel_texture2D(sampler2D tex, vec2 coord)
		{
			vec4 color = texture2D(tex, coord);
			if (!hasTransform)
			{
				return color;
			}

			if (color.a == 0.0)
			{
				return vec4(0.0, 0.0, 0.0, 0.0);
			}

			if (!hasColorTransform)
			{
				return color * openfl_Alphav;
			}

			color = vec4(color.rgb / color.a, color.a);

			mat4 cm = mat4(0.0);
			cm[0][0] = openfl_ColorMultiplierv.x;
			cm[1][1] = openfl_ColorMultiplierv.y;
			cm[2][2] = openfl_ColorMultiplierv.z;
			cm[3][3] = openfl_ColorMultiplierv.w;

			color = clamp(openfl_ColorOffsetv + (color * cm), 0.0, 1.0);

			if (color.a > 0.0)
			{
				return vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
			}
			return vec4(0.0, 0.0, 0.0, 0.0);
		}

		vec3 uliBlendOp(vec3 d, vec3 s)
		{
			if (uBlendMode == 1)
			{
				return mix(2.0 * d * s, 1.0 - 2.0 * (1.0 - d) * (1.0 - s), step(vec3(0.5), d));
			}
			else if (uBlendMode == 2)
			{
				return mix(2.0 * d * s, 1.0 - 2.0 * (1.0 - d) * (1.0 - s), step(vec3(0.5), s));
			}
			else if (uBlendMode == 3)
			{
				return abs(d - s);
			}
			else if (uBlendMode == 4)
			{
				return vec3(1.0) - d;
			}
			else if (uBlendMode == 5)
			{
				return min(d, s);
			}
			else if (uBlendMode == 6)
			{
				return max(d, s);
			}
			return s;
		}

		void main(void)
		{
			vec4 src = flixel_texture2D(bitmap, openfl_TextureCoordv);
			if (src.a <= 0.0001) discard;

			vec3 s = clamp(src.rgb / src.a, 0.0, 1.0);
			vec2 screenUV = clamp((gl_FragCoord.xy - uViewportOrigin) / max(uViewportSize, vec2(1.0)), 0.0, 1.0);
			vec4 dst = texture2D(uBackdrop, screenUV);
			vec3 d = dst.a > 0.0001 ? clamp(dst.rgb / dst.a, 0.0, 1.0) : vec3(0.0);
			vec3 blended = uliBlendOp(d, s);
			vec3 outRGB = src.a * ((1.0 - dst.a) * s + dst.a * blended);
			gl_FragColor = vec4(outRGB, src.a);
		}
	")
	public function new()
	{
		super();
	}

	public function ensureCaches(gl:Dynamic):Void
	{
		if (program == null || program.__glProgram == null) return;
		if (_cachedProgram == program.__glProgram) return;
		_cachedProgram = program.__glProgram;

		_locBitmap = gl.getUniformLocation(_cachedProgram, "bitmap");
		_locBackdrop = gl.getUniformLocation(_cachedProgram, "uBackdrop");
		_locBlendMode = gl.getUniformLocation(_cachedProgram, "uBlendMode");
		_locVpOrigin = gl.getUniformLocation(_cachedProgram, "uViewportOrigin");
		_locVpSize = gl.getUniformLocation(_cachedProgram, "uViewportSize");

		_inputMap = new Map();
		if (__inputBitmapData != null)
		{
			for (inp in __inputBitmapData)
				if (inp != null) _inputMap.set(inp.name, inp);
		}
		_boolMap = new Map();
		if (__paramBool != null)
		{
			for (p in __paramBool)
				if (p != null) _boolMap.set(p.name, p);
		}
		_floatMap = new Map();
		if (__paramFloat != null)
		{
			for (p in __paramFloat)
				if (p != null) _floatMap.set(p.name, p);
		}
		_intMap = new Map();
		if (__paramInt != null)
		{
			for (p in __paramInt)
				if (p != null) _intMap.set(p.name, p);
		}
	}

	public inline function findInput(name:String):ShaderInput<BitmapData>
		return _inputMap != null ? _inputMap.get(name) : null;

	public inline function findBool(name:String):ShaderParameter<Bool>
		return _boolMap != null ? _boolMap.get(name) : null;

	public inline function findFloat(name:String):ShaderParameter<Float>
		return _floatMap != null ? _floatMap.get(name) : null;

	public inline function findInt(name:String):ShaderParameter<Int>
		return _intMap != null ? _intMap.get(name) : null;
}
#end
