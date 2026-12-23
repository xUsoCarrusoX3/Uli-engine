package shaders;

import flixel.system.FlxAssets.FlxShader;
import flixel.addons.display.FlxRuntimeShader;
import lime.graphics.opengl.GLProgram;
import lime.app.Application;

class ErrorHandledShader extends FlxShader implements IErrorHandler
{
	public static final PASS_VERT_GLSL:String =
		"#ifdef GL_ES\n" +
		"#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif\n" +
		"#endif\n" +
		"attribute float openfl_Alpha;\n" +
		"attribute vec4 openfl_ColorMultiplier;\n" +
		"attribute vec4 openfl_ColorOffset;\n" +
		"attribute vec4 openfl_Position;\n" +
		"attribute vec2 openfl_TextureCoord;\n" +
		"varying float openfl_Alphav;\n" +
		"varying vec4 openfl_ColorMultiplierv;\n" +
		"varying vec4 openfl_ColorOffsetv;\n" +
		"varying vec2 openfl_TextureCoordv;\n" +
		"uniform mat4 openfl_Matrix;\n" +
		"uniform bool openfl_HasColorTransform;\n" +
		"uniform vec2 openfl_TextureSize;\n" +
		"void main(void) {\n" +
		"    openfl_Alphav = openfl_Alpha;\n" +
		"    openfl_TextureCoordv = openfl_TextureCoord;\n" +
		"    if (openfl_HasColorTransform) {\n" +
		"        openfl_ColorMultiplierv = openfl_ColorMultiplier;\n" +
		"        openfl_ColorOffsetv = openfl_ColorOffset / 255.0;\n" +
		"    }\n" +
		"    gl_Position = openfl_Matrix * openfl_Position;\n" +
		"}\n";

	public static final PASS_FRAG_GLSL:String =
		"#ifdef GL_ES\n" +
		"#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif\n" +
		"#endif\n" +
		"varying float openfl_Alphav;\n" +
		"varying vec2 openfl_TextureCoordv;\n" +
		"uniform sampler2D bitmap;\n" +
		"void main(void) {\n" +
		"    gl_FragColor = texture2D(bitmap, openfl_TextureCoordv);\n" +
		"}\n";

	public var shaderName:String = '';
	public dynamic function onError(error:Dynamic) {}
	public function new(?shaderName:String)
	{
		this.shaderName = shaderName;
		super();
	}

	static var _sharedPrograms:Map<String, GLProgram> = new Map();
	static var _sharedProgGL:Dynamic = null;

	public static function getCachedGLProgram(gl:Dynamic, vert:String, frag:String):GLProgram
	{
		if (gl == null || vert == null || frag == null) return null;
		if (_sharedProgGL != gl)
		{
			_sharedPrograms.clear();
			_sharedProgGL = gl;
			return null;
		}
		var key = vert.length + ":" + frag.length + "\n" + vert + "\x00" + frag;
		var cached = _sharedPrograms.get(key);
		if (cached != null)
		{
			try
			{
				if (gl.isProgram(cached)) return cached;
			}
			catch (_:Dynamic) {}
			_sharedPrograms.remove(key);
		}
		return null;
	}

	public static function putCachedGLProgram(gl:Dynamic, vert:String, frag:String, prog:GLProgram)
	{
		if (gl == null || prog == null || vert == null || frag == null) return;
		if (_sharedProgGL != gl)
		{
			_sharedPrograms.clear();
			_sharedProgGL = gl;
		}
		var key = vert.length + ":" + frag.length + "\n" + vert + "\x00" + frag;
		_sharedPrograms.set(key, prog);
	}

	public static function clearProgramCache()
	{
		_sharedPrograms.clear();
		_sharedProgGL = null;
	}

	public static function isProgramLinked(gl:Dynamic, prog:GLProgram):Bool
	{
		if (prog == null) return false;
		if (gl == null) return true;
		try
		{
			return gl.getProgramParameter(prog, gl.LINK_STATUS) != 0;
		}
		catch (_:Dynamic)
		{
			return true;
		}
	}

	public static function disposeUnlinkedProgram(gl:Dynamic, prog:GLProgram):String
	{
		var info = '';
		if (gl != null && prog != null)
		{
			try { info = Std.string(gl.getProgramInfoLog(prog)); } catch (_:Dynamic) {}
			try { gl.deleteProgram(prog); } catch (_:Dynamic) {}
		}
		return info;
	}

	override function __createGLProgram(vertexSource:String, fragmentSource:String):GLProgram
	{
		var safeVert = ShaderCompat.transpileVertex(vertexSource);
		var glCtx:Dynamic = @:privateAccess ((__context != null) ? __context.gl : null);
		var safeFrag = ShaderCompat.transpileFragment(fragmentSource, true);
		try
		{
			var cached = getCachedGLProgram(glCtx, safeVert, safeFrag);
			if (cached != null) return cached;
			var res = super.__createGLProgram(safeVert, safeFrag);
			if (res != null && isProgramLinked(glCtx, res))
			{
				putCachedGLProgram(glCtx, safeVert, safeFrag, res);
				return res;
			}
			var linkErr = disposeUnlinkedProgram(glCtx, res);
			throw 'Shader GLProgram failed LINK_STATUS: ' + linkErr;
		}
		catch (optErr)
		{
			// automatic safe retry using GLSL ES compatibility pass only when raw GLSL fails on GPU
			try
			{
				var prefix = '';
				var body:String = fragmentSource;
				var hdrEnd:Int = fragmentSource != null ? fragmentSource.indexOf('#endif\n\n') : -1;
				if (hdrEnd >= 0 && hdrEnd < 180)
				{
					prefix = fragmentSource.substr(0, hdrEnd + 8);
					body = fragmentSource.substr(hdrEnd + 8);
				}
				var unoptFrag = prefix + ShaderCompat.transpileFragmentFallback(body);
				var retryRes = super.__createGLProgram(safeVert, unoptFrag);
				if (retryRes != null && isProgramLinked(glCtx, retryRes))
				{
					putCachedGLProgram(glCtx, safeVert, safeFrag, retryRes);
					return retryRes;
				}
				var retryErr = disposeUnlinkedProgram(glCtx, retryRes);
				throw 'Unoptimized Shader GLProgram failed LINK_STATUS: ' + retryErr;
			}
			catch (error)
			{
				ErrorHandledShader.crashSave(this.shaderName, error, onError);
				try { return super.__createGLProgram(PASS_VERT_GLSL, PASS_FRAG_GLSL); }
				catch (_:Dynamic) { return null; }
			}
		}
	}
	
	public static function crashSave(shaderName:String, error:Dynamic, onError:Dynamic) // prevent the app from dying immediately
	{
		if(shaderName == null) shaderName = 'unnamed';
		var alertTitle = 'Error on Shader: "$shaderName"';
		var errStr = Std.string(error);

		trace('$alertTitle\n$errStr');

		#if !debug
		try
		{
			var dateNow = Date.now().toString().replace(" ", "_").replace(":", "'");
			var safeName = ~/[^A-Za-z0-9_.\-]/g.replace(shaderName, '_');
			var crashDir:String = #if android (mobile.StorageUtil.getStorageDirectory() + 'crash/') #else './crash/' #end;
			if (!FileSystem.exists(crashDir))
				FileSystem.createDirectory(crashDir);

			var crashLogPath = '${crashDir}shader_${safeName}_${dateNow}.txt';
			File.saveContent(crashLogPath, errStr);
		}
		catch (_:Dynamic) {}
		#end

		try
		{
			online.OnlineManager.recordDiag('shader', alertTitle, errStr);
		}
		catch (_:Dynamic) {}

		if (states.PlayState.instance != null)
		{
			try
			{
				states.PlayState.instance.addTextToDebug('Shader "$shaderName" fallback active (GLSL error logged)', flixel.util.FlxColor.ORANGE);
			}
			catch (_:Dynamic) {}
		}

		if (onError != null)
		{
			try { onError(error); } catch (_:Dynamic) {}
		}
	}
}

class ErrorHandledRuntimeShader extends FlxRuntimeShader implements IErrorHandler
{
	public var shaderName:String = '';
	public dynamic function onError(error:Dynamic) {}
	public var rawFragmentSource:String = null;
	public var rawVertexSource:String = null;
	public var isWideOverlayShader:Bool = false;
	public var isMissingOrFallback:Bool = false;
	public var silentPrecompile:Bool = false;
	var _pendingFragDefaults:Array<ShaderCompat.UniformDefault> = null;
	var _pendingVertDefaults:Array<ShaderCompat.UniformDefault> = null;
	var _fragTranspiled:Bool = false;
	var _vertTranspiled:Bool = false;
	var _settingSource:Bool = false;

	public function new(?shaderName:String, ?fragmentSource:String, ?vertexSource:String)
	{
		this.shaderName = shaderName;
		this.rawFragmentSource = fragmentSource;
		this.rawVertexSource = vertexSource;
		this.isMissingOrFallback = (fragmentSource == null && vertexSource == null);
		this.isWideOverlayShader = ShaderCompat.isScreenOverlayVignetteShader(fragmentSource);
		super(fragmentSource, vertexSource);
		if (_pendingFragDefaults != null && _pendingFragDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingFragDefaults);
		if (_pendingVertDefaults != null && _pendingVertDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingVertDefaults);
	}

	override private function set_glFragmentSource(value:String):String
	{
		if (_settingSource)
			return super.set_glFragmentSource(value);

		rawFragmentSource = value;
		isWideOverlayShader = ShaderCompat.isScreenOverlayVignetteShader(value);
		_pendingFragDefaults = ShaderCompat.extractUniformDefaults(value);
		var safeVal = value; // BYPASS ShaderCompat.transpileFragment entirely as in vanilla PE 1.0.4
		_fragTranspiled = true;
		_settingSource = true;
		var res = super.set_glFragmentSource(safeVal);
		_settingSource = false;
		@:privateAccess
		if (__data != null && _pendingFragDefaults != null && _pendingFragDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingFragDefaults);
		return res;
	}

	override private function set_glVertexSource(value:String):String
	{
		if (_settingSource)
			return super.set_glVertexSource(value);

		rawVertexSource = value;
		_pendingVertDefaults = ShaderCompat.extractUniformDefaults(value);
		var safeVal = value;
		_vertTranspiled = true;
		_settingSource = true;
		var res = super.set_glVertexSource(safeVal);
		_settingSource = false;
		@:privateAccess
		if (__data != null && _pendingVertDefaults != null && _pendingVertDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingVertDefaults);
		return res;
	}

	@:noCompletion override private function __processGLData(source:String, storageType:String)
	{
		super.__processGLData(ShaderCompat.normalizeGLDataSource(source), storageType);
	}

	override public function setFloat(name:String, value:Float)
	{
		try
		{
			var prop:Dynamic = Reflect.field(data, name);
			if (prop == null) return;
			@:privateAccess
			if (Reflect.field(prop, '__isInt') == true)
			{
				var ip:openfl.display.ShaderParameter<Int> = cast prop;
				ip.value = [Std.int(value)];
				return;
			}
			@:privateAccess
			if (Reflect.field(prop, '__isBool') == true)
			{
				var bp:openfl.display.ShaderParameter<Bool> = cast prop;
				bp.value = [value != 0.0];
				return;
			}
			super.setFloat(name, value);
		}
		catch (_:Dynamic) {}
	}

	override public function setFloatArray(name:String, value:Array<Float>)
	{
		if (value == null) return;
		try
		{
			var dyn:Array<Dynamic> = cast value;
			var clean:Array<Float> = [];
			for (v in dyn)
			{
				if (Std.isOfType(v, Float) || Std.isOfType(v, Int))
				{
					var f:Float = v;
					clean.push(f);
				}
				else if (Std.isOfType(v, Bool))
					clean.push(v == true ? 1.0 : 0.0);
			}
			super.setFloatArray(name, clean);
		}
		catch (_:Dynamic) {}
	}

	override public function setInt(name:String, value:Int)
	{
		try
		{
			var prop:Dynamic = Reflect.field(data, name);
			if (prop == null) return;
			@:privateAccess
			if (Reflect.field(prop, '__isFloat') == true)
			{
				var fp:openfl.display.ShaderParameter<Float> = cast prop;
				fp.value = [value + 0.0];
				return;
			}
			@:privateAccess
			if (Reflect.field(prop, '__isBool') == true)
			{
				var bp:openfl.display.ShaderParameter<Bool> = cast prop;
				bp.value = [value != 0];
				return;
			}
			super.setInt(name, value);
		}
		catch (_:Dynamic) {}
	}

	override public function setIntArray(name:String, value:Array<Int>)
	{
		if (value == null) return;
		try
		{
			var dyn:Array<Dynamic> = cast value;
			var clean:Array<Int> = [];
			for (v in dyn)
			{
				if (Std.isOfType(v, Int) || Std.isOfType(v, Float))
					clean.push(Std.int(v));
				else if (Std.isOfType(v, Bool))
					clean.push(v == true ? 1 : 0);
			}
			super.setIntArray(name, clean);
		}
		catch (_:Dynamic) {}
	}

	override public function setBool(name:String, value:Bool)
	{
		try
		{
			var prop:Dynamic = Reflect.field(data, name);
			if (prop == null) return;
			@:privateAccess
			if (Reflect.field(prop, '__isFloat') == true)
			{
				var fp:openfl.display.ShaderParameter<Float> = cast prop;
				fp.value = [value ? 1.0 : 0.0];
				return;
			}
			@:privateAccess
			if (Reflect.field(prop, '__isInt') == true)
			{
				var ip:openfl.display.ShaderParameter<Int> = cast prop;
				ip.value = [value ? 1 : 0];
				return;
			}
			super.setBool(name, value);
		}
		catch (_:Dynamic) {}
	}

	override public function setBoolArray(name:String, value:Array<Bool>)
	{
		if (value == null) return;
		try
		{
			var dyn:Array<Dynamic> = cast value;
			var clean:Array<Bool> = [];
			for (v in dyn)
			{
				if (Std.isOfType(v, Bool))
					clean.push(v == true);
				else if (Std.isOfType(v, Int) || Std.isOfType(v, Float))
				{
					var fv:Float = v;
					clean.push(fv != 0.0);
				}
				else
					clean.push(v != null);
			}
			super.setBoolArray(name, clean);
		}
		catch (_:Dynamic) {}
	}

	public function cloneForWideWing():ErrorHandledRuntimeShader
	{
		return new ErrorHandledRuntimeShader((shaderName != null ? shaderName : 'runtime') + '_wing', rawFragmentSource, rawVertexSource);
	}

	public function syncUniformsFrom(src:ErrorHandledRuntimeShader)
	{
		if (src == null || src.data == null || data == null)
			return;
		for (field in Reflect.fields(src.data))
		{
			if (field == '_uWideX' || field == 'bitmap')
				continue;
			var sp:Dynamic = Reflect.field(src.data, field);
			var tp:Dynamic = Reflect.field(data, field);
			if (sp != null && tp != null)
			{
				try
				{
					var sv:Array<Dynamic> = Reflect.field(sp, 'value');
					if (sv != null)
						Reflect.setField(tp, 'value', sv.copy());
				}
				catch (_:Dynamic) {}
			}
		}
	}

	override function __createGLProgram(vertexSource:String, fragmentSource:String):GLProgram
	{
		var safeVert = #if mobile ShaderCompat.sanitizeMobileVertexGlsl(vertexSource) #else vertexSource #end;
		var glCtx:Dynamic = @:privateAccess ((__context != null) ? __context.gl : null);
		var safeFrag = #if mobile ShaderCompat.sanitizeMobileGlsl(fragmentSource) #else fragmentSource #end;
		try
		{
			var cached = ErrorHandledShader.getCachedGLProgram(glCtx, safeVert, safeFrag);
			if (cached != null) return cached;
			var res = super.__createGLProgram(safeVert, safeFrag);
			if (res != null && ErrorHandledShader.isProgramLinked(glCtx, res))
			{
				ErrorHandledShader.putCachedGLProgram(glCtx, safeVert, safeFrag, res);
				return res;
			}
			var linkErr = ErrorHandledShader.disposeUnlinkedProgram(glCtx, res);
			throw 'RuntimeShader GLProgram failed LINK_STATUS: ' + linkErr;
		}
		catch (optErr)
		{
			// automatic safe retry using GLSL ES compatibility pass only if raw GLSL fails on GPU
			if (rawFragmentSource != null || rawVertexSource != null)
			{
				@:privateAccess
				var prevVert:String = __glVertexSource;
				@:privateAccess
				var prevFrag:String = __glFragmentSource;
				@:privateAccess
				var prevDirty:Bool = __glSourceDirty;
				try
				{
					var retryVert:String = safeVert;
					if (rawVertexSource != null)
					{
						var vPrefix = '';
						var vHdrEnd:Int = vertexSource != null ? vertexSource.indexOf('#endif\n\n') : -1;
						if (vHdrEnd >= 0 && vHdrEnd < 180)
							vPrefix = vertexSource.substr(0, vHdrEnd + 8);
						var unoptVert:String = ShaderCompat.transpileVertex(rawVertexSource);
						_settingSource = true;
						var expandedVert:String = super.set_glVertexSource(unoptVert);
						_settingSource = false;
						retryVert = vPrefix + expandedVert;
						#if mobile
						retryVert = ShaderCompat.sanitizeMobileVertexGlsl(retryVert);
						#end
					}
					var retryFrag:String = safeFrag;
					if (rawFragmentSource != null)
					{
						var prefix = '';
						var hdrEnd:Int = fragmentSource != null ? fragmentSource.indexOf('#endif\n\n') : -1;
						if (hdrEnd >= 0 && hdrEnd < 180)
							prefix = fragmentSource.substr(0, hdrEnd + 8);
						var unoptBody:String = ShaderCompat.transpileFragmentFallback(rawFragmentSource);
						_settingSource = true;
						var expandedUnopt:String = super.set_glFragmentSource(unoptBody);
						_settingSource = false;
						retryFrag = prefix + expandedUnopt;
						#if mobile
						retryFrag = ShaderCompat.sanitizeMobileGlsl(retryFrag);
						#end
					}
					@:privateAccess {
						__glVertexSource = prevVert;
						__glFragmentSource = prevFrag;
						__glSourceDirty = prevDirty;
					}
					var retryRes = super.__createGLProgram(retryVert, retryFrag);
					if (retryRes != null && ErrorHandledShader.isProgramLinked(glCtx, retryRes))
					{
						ErrorHandledShader.putCachedGLProgram(glCtx, safeVert, safeFrag, retryRes);
						if (_pendingFragDefaults != null && _pendingFragDefaults.length > 0)
							ShaderCompat.applyUniformDefaults(this, _pendingFragDefaults);
						return retryRes;
					}
					ErrorHandledShader.disposeUnlinkedProgram(glCtx, retryRes);
				}
				catch (_:Dynamic)
				{
					_settingSource = false;
					@:privateAccess {
						__glVertexSource = prevVert;
						__glFragmentSource = prevFrag;
						__glSourceDirty = prevDirty;
					}
				}
			}

			this.isMissingOrFallback = true;
			if (!silentPrecompile)
				ErrorHandledShader.crashSave(this.shaderName, optErr, onError);
			if (silentPrecompile)
				return null;
			try
			{
				return super.__createGLProgram(ErrorHandledShader.PASS_VERT_GLSL, ErrorHandledShader.PASS_FRAG_GLSL);
			}
			catch (_:Dynamic)
			{
				return null;
			}
		}
	}

	@:access(openfl.display.Shader)
	public static function precompileGL(name:String, ?fragmentSource:String, ?vertexSource:String):Bool
	{
		#if (!flash && sys)
		if (flixel.FlxG.stage == null || flixel.FlxG.stage.context3D == null)
			return false;
		if ((fragmentSource == null || fragmentSource.length == 0) && (vertexSource == null || vertexSource.length == 0))
			return false;
		try
		{
			var sh = new ErrorHandledRuntimeShader(name, fragmentSource, vertexSource);
			sh.silentPrecompile = true;
			sh.__context = flixel.FlxG.stage.context3D;
			sh.__initGL();
			return !sh.isMissingOrFallback && sh.glProgram != null;
		}
		catch (_:Dynamic)
		{
			return false;
		}
		#else
		return false;
		#end
	}
}

class CompatRuntimeShader extends ErrorHandledRuntimeShader
{
	public var vsliceScript:Dynamic = null;

	public function new(?fragmentSource:String, ?vertexSource:String)
	{
		super('hscript', fragmentSource, vertexSource);
	}

	@:access(openfl.display.Shader)
	public function applyVSliceSources(?fragmentSource:String, ?vertexSource:String)
	{
		// reset __data before updating glFragmentSource/glVertexSource so OpenFL's __initGL
		// bitmap, and custom uniforms into __paramFloat/__paramBool/__paramInt (prevents black camGame)
		__data = new openfl.display.ShaderData(null);
		__paramBool = null;
		__paramFloat = null;
		__paramInt = null;
		__inputBitmapData = null;
		__glSourceDirty = true;
		program = null;
		if (fragmentSource != null && fragmentSource.length > 0)
		{
			this.isMissingOrFallback = false;
			this.glFragmentSource = fragmentSource;
		}
		if (vertexSource != null && vertexSource.length > 0)
		{
			this.isMissingOrFallback = false;
			this.glVertexSource = vertexSource;
		}
		__init();
		if (_pendingFragDefaults != null && _pendingFragDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingFragDefaults);
		if (_pendingVertDefaults != null && _pendingVertDefaults.length > 0)
			ShaderCompat.applyUniformDefaults(this, _pendingVertDefaults);
	}

	public function scriptCall(funcToRun:String, ?args:Array<Dynamic>):Dynamic
	{
		if (vsliceScript == null || funcToRun == null || funcToRun.length == 0) return null;
		try
		{
			var fn = Reflect.field(vsliceScript, 'call');
			if (fn != null)
			{
				var res = Reflect.callMethod(vsliceScript, fn, [funcToRun, args != null ? args : []]);
				return (res != null && Reflect.hasField(res, 'returnValue')) ? Reflect.field(res, 'returnValue') : res;
			}
		}
		catch (_:Dynamic) {}
		return null;
	}

	public function scriptHas(field:String):Bool
	{
		if (vsliceScript == null || field == null || field.length == 0) return false;
		try
		{
			var fn = Reflect.field(vsliceScript, 'exists');
			if (fn != null) return Reflect.callMethod(vsliceScript, fn, [field]) == true;
		}
		catch (_:Dynamic) {}
		return false;
	}

	public function scriptGet(field:String):Dynamic
	{
		if (vsliceScript == null || field == null || field.length == 0) return null;
		try
		{
			var fn = Reflect.field(vsliceScript, 'get');
			if (fn != null) return Reflect.callMethod(vsliceScript, fn, [field]);
		}
		catch (_:Dynamic) {}
		return null;
	}

	public function scriptSet(field:String, value:Dynamic):Dynamic
	{
		if (vsliceScript == null || field == null || field.length == 0) return value;
		try
		{
			var fn = Reflect.field(vsliceScript, 'set');
			if (fn != null) Reflect.callMethod(vsliceScript, fn, [field, value]);
		}
		catch (_:Dynamic) {}
		return value;
	}
}

interface IErrorHandler
{
	public var shaderName:String;
	public dynamic function onError(error:Dynamic):Void;
}