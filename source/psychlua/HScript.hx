package psychlua;

import flixel.FlxBasic;
import objects.Character;
import psychlua.LuaUtils;
import psychlua.CustomSubstate;

#if LUA_ALLOWED
import psychlua.FunkinLua;
#end

#if HSCRIPT_ALLOWED
import crowplexus.iris.Iris;
import crowplexus.iris.IrisConfig;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;

import haxe.ValueException;

typedef HScriptInfos = {
	> haxe.PosInfos,
	var ?funcName:String;
	var ?showLine:Null<Bool>;
	#if LUA_ALLOWED
	var ?isLua:Null<Bool>;
	#end
}

class HScript extends Iris
{
	public var filePath:String;
	public var modFolder:String;
	public var returnValue:Dynamic;
	public static var _vslice_gameOverBlueballed:Bool = false;

	public static function isCharacterOtherAnimsBlocked(ch:objects.Character):Bool
	{
		if (ch == null) return false;
		if (!ch.canPlayOtherAnims) return true;
		var map = CustomInterp.characterVarsMap.get(ch);
		if (map != null && map.exists('canPlayOtherAnims') && map.get('canPlayOtherAnims') == false)
			return true;
		if (Std.isOfType(ch.vsliceScript, HScript))
		{
			var chHs:HScript = cast ch.vsliceScript;
			if (chHs.exists('canPlayOtherAnims') && chHs.get('canPlayOtherAnims') == false)
				return true;
		}
		return false;
	}

	#if LUA_ALLOWED
	public var parentLua:FunkinLua;
	public static function initHaxeModule(parent:FunkinLua)
	{
		if(parent.hscript == null)
		{
			trace('initializing haxe interp for: ${parent.scriptName}');
			parent.hscript = new HScript(parent);
			#if (hxvlc || VIDEOS_ALLOWED)
			parent.hscript.set('FlxVideo', hxcodec.flixel.FlxVideo);
					parent.hscript.set('MP4Handler', vlc.MP4Handler);
					parent.hscript.set('VideoHandler', hxcodec.VideoHandler);
			parent.hscript.set('FlxVideoSprite', hxvlc.flixel.FlxVideoSprite);
			parent.hscript.set('VideoSprite', objects.VideoSprite);
			#end
		}
	}
	#end

	static final _ONLINE_BLOCKED_PREFIXES:Array<String> = [
		'sys.', 'cpp.', 'haxe.net.', 'openfl.net.', 'openfl.desktop.', 'openfl.filesystem.',
		'lime.net.', 'online.'
	];

	static final _ONLINE_BLOCKED_CLASSES:Array<String> = [
		'Sys', 'File', 'FileSystem', 'Process', 'Socket', 'Host', 'Http', 'haxe.Http',
		'lime.system.System', 'lime.system.JNI', 'lime.system.CFFI', 'JNI', 'CFFI',
		'openfl.Lib', 'Lib', 'backend.ModImporter', 'ModImporter', 'backend.UpdateChecker', 'UpdateChecker'
	];

	public static function isOnlineSandboxed(?scriptPath:String = null):Bool
	{
		if (online.OnlineManager.isInMatch()) return true;
		if (backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0) return true;
		if (scriptPath != null && scriptPath.replace('\\', '/').toLowerCase().indexOf('modscache/') >= 0) return true;
		return false;
	}

	public static function isOnlineBlockedClass(name:String):Bool
	{
		if (name == null) return false;
		var clean = name.trim();
		if (clean.length == 0) return false;
		for (p in _ONLINE_BLOCKED_PREFIXES)
			if (clean.startsWith(p)) return true;
		for (c in _ONLINE_BLOCKED_CLASSES)
			if (clean == c || clean.endsWith('.' + c)) return true;
		return false;
	}

	static function hasBrokenShaderFilterComma(code:String):Bool
	{
		if (code == null || code.indexOf('ShaderFilter') < 0) return false;
		if (~/new\s+ShaderFilter\s*\(([^()\n]+)\)\s*(\r?\n\s*new\s+ShaderFilter\s*\()/.match(code)) return true;
		if (~/variables\s*\[\s*["'][^"'\]]+\]\s*\)/.match(code)) return true;
		return false;
	}

	static function isHarmlessNullSetFilters(e:IrisError):Bool
	{
		if (e == null) return false;
		var msg:String = Printer.errorToString(e, false);
		return msg != null && msg.indexOf('Invalid access to field setFilters') >= 0;
	}

	static function isHarmlessNullVideoLifecycle(funcName:String, code:String, e:IrisError):Bool
	{
		if (e == null || code == null || code.indexOf('getVar(') < 0) return false;
		if (funcName != 'onPause' && funcName != 'onResume' && funcName != 'onDestroy') return false;
		var msg:String = Printer.errorToString(e, false);
		if (msg == null) return false;
		return msg.indexOf('Invalid access to field pause') >= 0
			|| msg.indexOf('Invalid access to field resume') >= 0
			|| msg.indexOf('Invalid access to field stop') >= 0;
	}

	static function sanitizeHaxeShaderSyntax(code:String):String
	{
		if (code == null || code.indexOf('ShaderFilter') < 0) return code;
		// only repair accidental semicolons between ShaderFilter elements; do not auto-insert missing commas
		// so broken Psych 0.6.3 filter blocks that never ran in 0.6.3 match 0.6.3 behavior
		var semiRe = ~/new\s+ShaderFilter\s*\(([^()\n]+)\)\s*;\s*(\r?\n\s*new\s+ShaderFilter\s*\()/g;
		return semiRe.replace(code, 'new ShaderFilter($1),$2');
	}

	static function sanitizeOnlineHScriptCode(code:String):String
	{
		if (code == null || code.length == 0) return code;
		var lines = code.split('\n');
		var changed = false;
		var impRegex = ~/^\s*import\s+([A-Za-z0-9_.]+)/;
		for (i in 0...lines.length)
		{
			if (impRegex.match(lines[i]))
			{
				var target = impRegex.matched(1);
				if (isOnlineBlockedClass(target))
				{
					lines[i] = '// [OnlineSandbox blocked import ' + target + ']';
					changed = true;
				}
			}
		}
		return changed ? lines.join('\n') : code;
	}

	#if LUA_ALLOWED
	public static function initHaxeModuleCode(parent:FunkinLua, code:String, ?varsToBring:Any = null)
	{
		code = sanitizeHaxeShaderSyntax(code);
		if (isOnlineSandboxed(parent != null ? parent.scriptName : null))
			code = sanitizeOnlineHScriptCode(code);
		var isWindowIconOnly:Bool = (code != null && code.length < 320 && code.indexOf('.setIcon(') >= 0 && code.indexOf('Application.current.window') >= 0);
		var hs:HScript = try parent.hscript catch (e) null;
		if(hs == null)
		{
			trace('initializing haxe interp for: ${parent.scriptName}');
			try {
				parent.hscript = new HScript(parent, code, varsToBring);
				if (isWindowIconOnly && parent.hscript != null)
					parent.hscript._lastWindowIconCode = code;
				#if (hxvlc || VIDEOS_ALLOWED)
				parent.hscript.set('FlxVideo', hxcodec.flixel.FlxVideo);
					parent.hscript.set('MP4Handler', vlc.MP4Handler);
					parent.hscript.set('VideoHandler', hxcodec.VideoHandler);
				parent.hscript.set('FlxVideoSprite', hxvlc.flixel.FlxVideoSprite);
				parent.hscript.set('VideoSprite', objects.VideoSprite);
				#end
			}
			catch(e:IrisError) {
				var fnName:String = (parent != null && parent.lastCalledFunction != null) ? parent.lastCalledFunction : '';
				if (!hasBrokenShaderFilterComma(code) && !isHarmlessNullSetFilters(e) && !isHarmlessNullVideoLifecycle(fnName, code, e))
				{
					var pos:HScriptInfos = cast {fileName: parent.scriptName, isLua: true};
					if(parent.lastCalledFunction != '') pos.funcName = parent.lastCalledFunction;
					Iris.error(Printer.errorToString(e, false), pos);
				}
				else
					trace('[HScript] Ignored harmless null/filter error in ${parent.scriptName} ($fnName)');
				parent.hscript = null;
			}
		}
		else
		{
			if (isWindowIconOnly && hs._lastWindowIconCode == code)
			{
				hs.returnValue = null;
				return;
			}
			try
			{
				hs.scriptCode = code;
				hs.varsToBring = varsToBring;
				hs.parse(true);
				var ret:Dynamic = hs.execute();
				hs.returnValue = ret;
				if (isWindowIconOnly)
					hs._lastWindowIconCode = code;
			}
			catch(e:IrisError)
			{
				var fnName:String = (parent != null && parent.lastCalledFunction != null) ? parent.lastCalledFunction : '';
				if (!hasBrokenShaderFilterComma(code) && !isHarmlessNullSetFilters(e) && !isHarmlessNullVideoLifecycle(fnName, code, e))
				{
					var pos:HScriptInfos = cast hs.interp.posInfos();
					pos.isLua = true;
					if(parent.lastCalledFunction != '') pos.funcName = parent.lastCalledFunction;
					Iris.error(Printer.errorToString(e, false), pos);
				}
				hs.returnValue = null;
			}
			catch(e:Dynamic)
			{
				if (isWindowIconOnly)
					hs._lastWindowIconCode = code;
				hs.returnValue = null;
			}
		}
	}
	#end

	public var origin:String;
	public var scriptedIds:Array<String> = [];
	public var vsliceExtendsClass:String = null;
	public var isVSliceScript:Bool = false;
	public var _vsliceCountdownStartedDispatched:Bool = false;
	public var isPassiveHelperClass:Bool = false;
	public var originalSourceLines:Array<String> = null;
	var _lastWindowIconCode:String = null;
	public static var _pendingCustomParent:Dynamic = null;
	static var _customInstSeq:Int = 0;
	var _isCustomClassInstance:Bool = false;

	public static function instantiateVSliceScriptedClass(className:String, args:Array<Dynamic>, ?expectedKind:String = null):Dynamic
	{
		if (className == null || className.trim().length == 0)
			return (expectedKind == 'shader') ? new shaders.ErrorHandledShader.CompatRuntimeShader() : new backend.VSliceModCompat.VSliceSprite();
		var clsInfo = backend.VSliceModCompat.resolveCustomClassScript(className.trim());
		if (clsInfo == null)
		{
			if (className.trim() == 'ABotAtlasSprite')
			{
				var ax:Float = (args != null && args.length > 0 && args[0] != null) ? Std.parseFloat(Std.string(args[0])) : 0.0;
				var ay:Float = (args != null && args.length > 1 && args[1] != null) ? Std.parseFloat(Std.string(args[1])) : 0.0;
				if (Math.isNaN(ax)) ax = 0.0;
				if (Math.isNaN(ay)) ay = 0.0;
				return new backend.VSliceModCompat.VSliceABotAtlasSprite(ax, ay);
			}
			trace('[VSliceCustomClass] Scripted class not found: $className (kind=$expectedKind)');
			return (expectedKind == 'shader') ? new shaders.ErrorHandledShader.CompatRuntimeShader() : new backend.VSliceModCompat.VSliceSprite();
		}
		var parentLow:String = (clsInfo.parentClass != null) ? clsInfo.parentClass.toLowerCase() : '';
		var isShaderClass = (expectedKind == 'shader' || parentLow.indexOf('shader') != -1);
		var isSubStateClass = (!isShaderClass && (expectedKind == 'substate' || parentLow.indexOf('substate') != -1));
		var isFunkinGroupClass = (!isShaderClass && !isSubStateClass && parentLow.indexOf('funkingroup') != -1);
		var isSpriteGroupClass = (!isShaderClass && !isSubStateClass && !isFunkinGroupClass && (parentLow.indexOf('spritegroup') != -1 || parentLow.indexOf('flxtypedgroup') != -1));
		var isSpriteClass = (!isShaderClass && !isSubStateClass && !isFunkinGroupClass && !isSpriteGroupClass && (expectedKind == 'sprite' || parentLow.indexOf('sprite') != -1 || parentLow.indexOf('bopper') != -1 || parentLow.indexOf('atlas') != -1));
		var isStrumlineClass = (!isShaderClass && !isSubStateClass && !isSpriteGroupClass && !isSpriteClass && (parentLow == 'strumline' || parentLow.endsWith('.strumline')));
		if (isSubStateClass)
		{
			var sub = new backend.VSliceModCompat.VSliceScriptedSubState();
			HScript._pendingCustomParent = sub;
			try
			{
				var instHs = new HScript(null, clsInfo.path);
				sub.vsliceScript = instHs;
				if (instHs.exists('__vsliceNew_0'))
					instHs.call('__vsliceNew_0', args != null ? args : []);
			}
			catch (e:Dynamic)
			{
				HScript._pendingCustomParent = null;
				trace('[VSliceCustomClass] Failed instantiating substate ${clsInfo.className}: $e');
				backend.DebugTrace.code('ERR:CUSTOM_SUB', '${clsInfo.className} -> $e');
			}
			return sub;
		}
		if (isStrumlineClass)
		{
			var nsArg:Dynamic = (args != null && args.length > 0) ? args[0] : null;
			var ipArg:Dynamic = (args != null && args.length > 1) ? args[1] : null;
			var spArg:Dynamic = (args != null && args.length > 2) ? args[2] : null;
			return new backend.VSliceModCompat.VSliceStrumlineDummy(nsArg, ipArg, spArg);
		}
		if (isShaderClass)
		{
			var sh = new shaders.ErrorHandledShader.CompatRuntimeShader();
			HScript._pendingCustomParent = sh;
			try
			{
				var instHs = new HScript(null, clsInfo.path);
				sh.vsliceScript = instHs;
				if (instHs.exists('__vsliceNew_0'))
					instHs.call('__vsliceNew_0', args != null ? args : []);
				// not Module/FlxBasic, so PlayState never auto-dispatches onUpdate/update/onBeatHit/onStepHit to it
				// (otherwise dead helper methods like extra-events VignEffect.update(elapsed) accumulate forever).
			}
			catch (e:Dynamic)
			{
				HScript._pendingCustomParent = null;
				trace('[VSliceCustomClass] Failed instantiating shader ${clsInfo.className}: $e');
			}
			return sh;
		}
		if (isFunkinGroupClass)
		{
			var hasNumXY:Bool = (args != null && args.length >= 2
				&& (Std.isOfType(args[0], Float) || Std.isOfType(args[0], Int))
				&& (Std.isOfType(args[1], Float) || Std.isOfType(args[1], Int)));
			var gx:Float = hasNumXY ? (args[0] * 1.0) : 0.0;
			var gy:Float = hasNumXY ? (args[1] * 1.0) : 0.0;
			var fg = new backend.VSliceModCompat.VSliceFunkinGroup(gx, gy);
			HScript._pendingCustomParent = fg;
			try
			{
				var instHs = new HScript(null, clsInfo.path);
				fg.vsliceScript = instHs;
				if (instHs.exists('__vsliceNew_0'))
					instHs.call('__vsliceNew_0', args != null ? args : []);
				if (states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null
					&& (instHs.exists('onUpdate') || instHs.exists('onBeatHit') || instHs.exists('onStepHit')))
					states.PlayState.instance.hscriptArray.push(instHs);
			}
			catch (e:Dynamic)
			{
				HScript._pendingCustomParent = null;
				trace('[VSliceCustomClass] Failed instantiating funkingroup ${clsInfo.className}: $e');
			}
			return fg;
		}
		if (isSpriteGroupClass)
		{
			var hasNumXY:Bool = (args != null && args.length >= 2
				&& (Std.isOfType(args[0], Float) || Std.isOfType(args[0], Int))
				&& (Std.isOfType(args[1], Float) || Std.isOfType(args[1], Int)));
			var gx:Float = hasNumXY ? (args[0] * 1.0) : 0.0;
			var gy:Float = hasNumXY ? (args[1] * 1.0) : 0.0;
			var grp = new backend.VSliceModCompat.VSliceSpriteGroup(gx, gy);
			HScript._pendingCustomParent = grp;
			try
			{
				var instHs = new HScript(null, clsInfo.path);
				grp.vsliceScript = instHs;
				if (instHs.exists('__vsliceNew_0'))
					instHs.call('__vsliceNew_0', args != null ? args : []);
				if (states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null
					&& (instHs.exists('onUpdate') || instHs.exists('onBeatHit') || instHs.exists('onStepHit')))
					states.PlayState.instance.hscriptArray.push(instHs);
			}
			catch (e:Dynamic)
			{
				HScript._pendingCustomParent = null;
				trace('[VSliceCustomClass] Failed instantiating spritegroup ${clsInfo.className}: $e');
			}
			return grp;
		}
		if (isSpriteClass)
		{
			var hasNumXY:Bool = (args != null && args.length >= 2
				&& (Std.isOfType(args[0], Float) || Std.isOfType(args[0], Int))
				&& (Std.isOfType(args[1], Float) || Std.isOfType(args[1], Int)));
			var sx:Float = hasNumXY ? (args[0] * 1.0) : 0.0;
			var sy:Float = hasNumXY ? (args[1] * 1.0) : 0.0;
			var sGraphic:Dynamic = (hasNumXY && args.length > 2 && !(Std.isOfType(args[2], Float) || Std.isOfType(args[2], Int))) ? args[2] : null;
			var spr = new backend.VSliceModCompat.VSliceSprite(sx, sy, sGraphic);
			HScript._pendingCustomParent = spr;
			try
			{
				var instHs = new HScript(null, clsInfo.path);
				spr.vsliceScript = instHs;
				if (instHs.exists('__vsliceNew_0'))
					instHs.call('__vsliceNew_0', args != null ? args : []);
				if (states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null
					&& (instHs.exists('onUpdate') || instHs.exists('onBeatHit') || instHs.exists('onStepHit')))
					states.PlayState.instance.hscriptArray.push(instHs);
			}
			catch (e:Dynamic)
			{
				HScript._pendingCustomParent = null;
				trace('[VSliceCustomClass] Failed instantiating sprite ${clsInfo.className}: $e');
				backend.DebugTrace.code('ERR:CUSTOM_SPR', '${clsInfo.className} -> $e');
			}
			return spr;
		}
		HScript._pendingCustomParent = '__INSTANCE__';
		var instHs:HScript = null;
		try {
			instHs = new HScript(null, clsInfo.path);
		} catch (e:Dynamic) {
			HScript._pendingCustomParent = null;
			throw e;
		}
		if (instHs.exists('__vsliceNew_0'))
			instHs.call('__vsliceNew_0', args != null ? args : []);
		return instHs;
	}

	static var _reportedErrorKeys:Map<String, Bool> = new Map();
	static var _onlineErrorNoticeShown:Bool = false;
	static var _customStaticClassScripts:Map<String, HScript> = new Map();

	public static function getVSliceCustomStaticClass(className:String, path:String):HScript
	{
		if (path == null || path.length == 0) return null;
		if (_customStaticClassScripts.exists(path))
			return _customStaticClassScripts.get(path);
		HScript._pendingCustomParent = '__STATIC__';
		try
		{
			var hs = new HScript(null, path);
			_customStaticClassScripts.set(path, hs);
			return hs;
		}
		catch (e:Dynamic)
		{
			HScript._pendingCustomParent = null;
			trace('[VSliceCustomClass] Failed static init for $className: $e');
		}
		return null;
	}

	public static function clearCustomStaticClassScripts()
	{
		for (hs in _customStaticClassScripts)
		{
			if (hs != null)
			{
				try { hs.destroy(); } catch (_:Dynamic) {}
			}
		}
		_customStaticClassScripts.clear();
	}

	public static function resetErrorDiagnostics()
	{
		_reportedErrorKeys.clear();
		_onlineErrorNoticeShown = false;
		clearCustomStaticClassScripts();
	}

	static function getScriptErrorLogPath():String
	{
		#if android
		return mobile.StorageUtil.getStorageDirectory() + 'logs/script_errors.log';
		#else
		return 'logs/script_errors.log';
		#end
	}

	public static function appendScriptErrorLog(entry:String)
	{
		#if sys
		try
		{
			var logPath:String = getScriptErrorLogPath();
			var dir:String = haxe.io.Path.directory(logPath);
			if (dir != null && dir.length > 0 && !sys.FileSystem.exists(dir))
				sys.FileSystem.createDirectory(dir);
			if (sys.FileSystem.exists(logPath))
			{
				var st = sys.FileSystem.stat(logPath);
				if (st != null && st.size > 2 * 1024 * 1024)
					sys.io.File.saveContent(logPath, '');
			}
			var out = sys.io.File.append(logPath, false);
			out.writeString(entry + '\n');
			out.close();
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function formatEnrichedError(script:HScript, funcName:String, rawError:String, pos:HScriptInfos, ?astHint:String = null):{shortMsg:String, fullMsg:String, dedupeKey:String}
	{
		var fileStr:String = (pos != null && pos.fileName != null && pos.fileName.length > 0)
			? pos.fileName
			: ((script != null && script.filePath != null) ? script.filePath : 'HScript');
		var lineNum:Int = (pos != null && pos.lineNumber > 0) ? pos.lineNumber : 0;
		var fnStr:String = (funcName != null && funcName.length > 0)
			? funcName
			: ((pos != null && pos.funcName != null) ? pos.funcName : '');
		var srcLine:String = null;
		if (script != null && script.originalSourceLines != null && lineNum > 0 && lineNum <= script.originalSourceLines.length)
			srcLine = script.originalSourceLines[lineNum - 1].trim();
		if ((srcLine == null || srcLine.length == 0) && script != null && script.scriptCode != null && lineNum > 0)
		{
			var pLines = script.scriptCode.split('\n');
			if (lineNum <= pLines.length) srcLine = pLines[lineNum - 1].trim();
		}

		var cleanErr:String = (rawError != null) ? rawError.trim() : 'Unknown error';
		var detailPart = '';
		if (astHint != null && astHint.trim().length > 0)
			detailPart = ' [' + astHint.trim() + ']';
		var codePart = '';
		if (srcLine != null && srcLine.length > 0)
		{
			var clipped:String = (srcLine.length > 110) ? (srcLine.substr(0, 107) + '...') : srcLine;
			codePart = ' | Code: ' + clipped;
		}
		var shortFile = fileStr.replace('\\', '/');
		var head:String = (fnStr.length > 0 ? '($fnStr) ' : '') + shortFile + (lineNum > 0 ? ':$lineNum' : '');
		var shortMsg = '$head: $cleanErr$detailPart$codePart';
		var ts:String = Date.now().toString();
		var fullMsg:String = '[$ts] ERROR $head | $cleanErr$detailPart' + (srcLine != null && srcLine.length > 0 ? (' | Line: ' + srcLine) : '');
		var dedupeKey:String = shortFile + ':' + lineNum + ':' + fnStr + ':' + cleanErr + ':' + (astHint != null ? astHint : '');
		return {shortMsg: shortMsg, fullMsg: fullMsg, dedupeKey: dedupeKey};
	}

	public static function reportEnrichedError(script:HScript, funcName:String, rawError:String, pos:HScriptInfos, ?astHint:String = null, silentHud:Bool = false)
	{
		var info = formatEnrichedError(script, funcName, rawError, pos, astHint);
		var isDup:Bool = _reportedErrorKeys.exists(info.dedupeKey);
		if (!isDup)
		{
			_reportedErrorKeys.set(info.dedupeKey, true);
			trace('[HScript ERROR] ' + info.shortMsg);
			appendScriptErrorLog(info.fullMsg);
			if (!silentHud && states.PlayState.instance != null)
			{
				if (states.PlayState.instance.isOnlineMatch())
				{
					// discreet in online matches so red text never covers the strumline/arrows
					if (!_onlineErrorNoticeShown)
					{
						_onlineErrorNoticeShown = true;
						trace('[HScript Online] Detailed script error logged to logs/script_errors.log');
					}
				}
				else
				{
					states.PlayState.instance.addTextToDebug('ERROR: ' + info.shortMsg, FlxColor.RED);
				}
			}
		}
	}
	override public function new(?parent:Dynamic, ?file:String, ?varsToBring:Any = null, ?manualRun:Bool = false)
	{
		if (file == null)
			file = '';

		filePath = file;
		if (filePath != null && filePath.length > 0)
		{
			this.origin = filePath;
			#if MODS_ALLOWED
			this.modFolder = LuaUtils.resolveModFolderFromScriptPath(filePath);
			#end
		}
		var scriptThing:String = file;
		var scriptName:String = null;
		var extractedIds:Array<String> = [];
		var extractedClassName:String = null;
		var extractedExtendsClass:String = null;
		var wasVSliceFile = false;
		var rawOriginalLines:Array<String> = null;
		if(parent == null && file != null)
		{
			var f = file.replace('\\', '/');
			var virtCode:String = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.getVirtualScriptCode(f) : null;
			if(virtCode != null || (f.contains('/') && !f.contains('\n'))) {
				scriptThing = (virtCode != null) ? virtCode : File.getContent(f);
				rawOriginalLines = scriptThing.replace('\r', '').split('\n');
				var lowF = f.toLowerCase();
				if (backend.VSliceModCompat.isActive() && (virtCode != null || lowF.endsWith('.hxc') || (lowF.endsWith('.hx') && backend.VSliceModCompat.looksLikeVSliceScript(scriptThing))))
				{
					var clsReg = ~/\bclass\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s+extends\s+([A-Za-z0-9_.]+))?/;
					var cleanForCls:String = backend.VSliceModCompat.stripCommentsAndStringsSameLength(scriptThing);
					if (clsReg.match(cleanForCls))
					{
						extractedClassName = clsReg.matched(1);
						var rawExt:String = clsReg.matched(2);
						if (rawExt != null && rawExt.length > 0)
						{
							var parts:Array<String> = rawExt.split('.');
							extractedExtendsClass = parts[parts.length - 1];
						}
					}
					extractedIds = backend.VSliceModCompat.extractScriptedIds(scriptThing);
					scriptThing = backend.VSliceModCompat.preprocessHxcScript(scriptThing);
					wasVSliceFile = (virtCode != null) || lowF.endsWith('.hxc') || extractedIds.length > 0 || scriptThing.indexOf('[vslice-compat]') != -1;
				}
				scriptName = f;
			}
		}
		this.scriptedIds = extractedIds;
		this.declaredClassName = extractedClassName;
		this.vsliceExtendsClass = extractedExtendsClass;
		this.isVSliceScript = wasVSliceFile;
		this.originalSourceLines = (rawOriginalLines != null) ? rawOriginalLines : (scriptThing != null ? scriptThing.replace('\r', '').split('\n') : null);
		#if LUA_ALLOWED
		if (scriptName == null && parent != null)
			scriptName = parent.scriptName;
		#end
		scriptThing = sanitizeHaxeShaderSyntax(scriptThing);
		if (isOnlineSandboxed(scriptName != null ? scriptName : filePath))
			scriptThing = sanitizeOnlineHScriptCode(scriptThing);
		var customParent:Dynamic = _pendingCustomParent;
		_pendingCustomParent = null;
		var isStaticClassHolder = (customParent == '__STATIC__');
		var isInstanceOnlyHolder = (customParent == '__INSTANCE__');
		var instCustomParent:Dynamic = (isStaticClassHolder || isInstanceOnlyHolder) ? null : customParent;
		_isCustomClassInstance = (customParent != null);
		var irisName:String = (instCustomParent != null && scriptName != null) ? (scriptName + '#inst_' + (++_customInstSeq)) : scriptName;
		super(scriptThing, new IrisConfig(irisName, false, false));
		var customInterp = new CustomInterp();
		var resolvedParent:Dynamic = (instCustomParent != null) ? instCustomParent : FlxG.state;
		if (this.isVSliceScript && scriptName != null && states.PlayState.instance != null)
		{
			var lowScript = scriptName.replace('\\', '/').toLowerCase();
			if (lowScript.contains('/characters/'))
			{
				var charStem:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(scriptName));
				var ps = states.PlayState.instance;
				var candidates:Array<objects.Character> = [ps.gf, ps.dad, ps.boyfriend];
				for (c in candidates)
				{
					if (c != null && c.curCharacter != null && (c.curCharacter == charStem || this.scriptedIds.contains(c.curCharacter)))
					{
						resolvedParent = c;
						break;
					}
				}
			}
		}
		customInterp.parentInstance = resolvedParent;
		customInterp.ownerScript = this;
		customInterp.isVSliceInterp = this.isVSliceScript;
		customInterp.scriptFilePath = (scriptName != null ? scriptName : '');
		customInterp.showPosOnLog = false;
		this.interp = customInterp;
		#if LUA_ALLOWED
		parentLua = parent;
		if (parent != null)
		{
			this.origin = parent.scriptName;
			this.modFolder = parent.modFolder;
		}
		#end
		preset();
		if (this.isVSliceScript && this.declaredClassName != null && this.declaredClassName.length > 0)
			set(this.declaredClassName, this);
		if (Std.isOfType(resolvedParent, objects.Character))
		{
			var charRef:objects.Character = cast resolvedParent;
			charRef.vsliceScript = this;
			set('this', charRef);
			set('getFramesWithKeyword', function(?kw:String):Array<Dynamic> return backend.VSliceModCompat.VSliceFlxSpriteElement.getFramesWithKeyword(charRef, kw));
			if (this.isVSliceScript && (vsliceExtendsClass == 'NeneBaseCharacter' || vsliceExtendsClass == 'NeneCharacter'))
				charRef.attachVSliceNeneSpeaker();

			var cType = 3;
			if (states.PlayState.instance != null)
			{
				if (charRef == states.PlayState.instance.boyfriend) cType = 0;
				else if (charRef == states.PlayState.instance.dad) cType = 1;
				else if (charRef == states.PlayState.instance.gf) cType = 2;
			}
			set('characterType', cType);
		}
		else if (Std.isOfType(resolvedParent, backend.VSliceModCompat.VSliceScriptedSubState))
		{
			var vsSub:backend.VSliceModCompat.VSliceScriptedSubState = cast resolvedParent;
			vsSub.vsliceScript = this;
			set('this', vsSub);
			set('add', function(obj:Dynamic):Dynamic return obj != null ? vsSub.add(cast obj) : null);
			set('remove', function(obj:Dynamic, ?splice:Bool = false):Dynamic return obj != null ? vsSub.remove(cast obj, splice == true) : null);
			set('close', function():Void vsSub.close());
			set('openSubState', function(ss:Dynamic):Void {
				if (ss != null && Std.isOfType(ss, flixel.FlxSubState))
				{
					var psGuard = states.PlayState.instance;
					if (psGuard != null && psGuard.isOnlineMatch() && !psGuard.endingSong
						&& (Std.isOfType(ss, substates.GameOverSubstate)
							|| Std.isOfType(ss, backend.VSliceModCompat.VSliceScriptedSubState)
							|| Std.isOfType(ss, backend.VSliceModCompat.VSliceStickerSubState)))
						return;
					vsSub.openSubState(cast ss);
				}
			});
		}
		else if (Std.isOfType(resolvedParent, backend.VSliceModCompat.VSliceFunkinGroup))
		{
			var vsFg:backend.VSliceModCompat.VSliceFunkinGroup = cast resolvedParent;
			vsFg.vsliceScript = this;
			set('this', vsFg);
			set('__vsliceSpriteSuper', function(?px:Dynamic, ?py:Dynamic, ?maxSize:Dynamic):Void {
				var nx:Float = (px != null && (Std.isOfType(px, Float) || Std.isOfType(px, Int))) ? (px * 1.0) : 0.0;
				var ny:Float = (py != null && (Std.isOfType(py, Float) || Std.isOfType(py, Int))) ? (py * 1.0) : 0.0;
				vsFg.setPosition(nx, ny);
			});
		}
		else if (Std.isOfType(resolvedParent, backend.VSliceModCompat.VSliceSpriteGroup))
		{
			var vsGrp:backend.VSliceModCompat.VSliceSpriteGroup = cast resolvedParent;
			vsGrp.vsliceScript = this;
			set('this', vsGrp);
			set('__vsliceSpriteSuper', function(?px:Dynamic, ?py:Dynamic, ?maxSize:Dynamic):Void {
				var nx:Float = (px != null && (Std.isOfType(px, Float) || Std.isOfType(px, Int))) ? (px * 1.0) : 0.0;
				var ny:Float = (py != null && (Std.isOfType(py, Float) || Std.isOfType(py, Int))) ? (py * 1.0) : 0.0;
				vsGrp.setPosition(nx, ny);
			});
		}
		else if (Std.isOfType(resolvedParent, backend.VSliceModCompat.VSliceSprite))
		{
			var vsSpr:backend.VSliceModCompat.VSliceSprite = cast resolvedParent;
			vsSpr.vsliceScript = this;
			set('this', vsSpr);
			set('__vsliceSpriteSuper', function(?px:Dynamic, ?py:Dynamic, ?simpleGraphic:Dynamic):Void {
				var nx:Float = (px != null && (Std.isOfType(px, Float) || Std.isOfType(px, Int))) ? (px * 1.0) : 0.0;
				var ny:Float = (py != null && (Std.isOfType(py, Float) || Std.isOfType(py, Int))) ? (py * 1.0) : 0.0;
				vsSpr.setPosition(nx, ny);
				if (simpleGraphic != null && !(Std.isOfType(simpleGraphic, Float) || Std.isOfType(simpleGraphic, Int)))
					vsSpr.loadGraphic(simpleGraphic);
			});
		}
		else if (Std.isOfType(resolvedParent, shaders.ErrorHandledShader.CompatRuntimeShader))
		{
			var vsSh:shaders.ErrorHandledShader.CompatRuntimeShader = cast resolvedParent;
			vsSh.vsliceScript = this;
			set('this', vsSh);
			set('__vsliceShaderSuper', function(?frag:Dynamic, ?vert:Dynamic):Void {
				try
				{
					var fragStr:String = (frag != null) ? Std.string(frag) : null;
					var vertStr:String = (vert != null) ? Std.string(vert) : null;
					vsSh.applyVSliceSources(fragStr, vertStr);
				}
				catch (e:Dynamic)
				{
					trace('[VSliceShaderSuper] Failed setting shader source: $e');
				}
			});
		}
		else if (this.isVSliceScript)
		{
			set('this', this);
			set('active', true);
			set('priority', 0);
			set('__vsliceShaderSuper', function(?frag:Dynamic, ?vert:Dynamic):Void {});
			set('__vsliceSpriteSuper', function(?px:Dynamic, ?py:Dynamic, ?extra:Dynamic):Void {});
			var selfHs:HScript = this;
			set('__vsliceSongSuper', function(?songId:Dynamic, ?params:Dynamic, ?config:Dynamic):Void {
				if (songId != null && (selfHs.id == null || selfHs.id.length == 0))
					selfHs.id = Std.string(songId);
				if (config != null)
					backend.VSliceModCompat.registerSongStoryConfig(selfHs, config);
			});
			if (this.vsliceExtendsClass == 'NoteKind' || this.vsliceExtendsClass == 'ScriptedNoteKind')
			{
				var nkIds:Array<String> = this.scriptedIds;
				set('getNotes', function():Array<Dynamic> {
					var out:Array<Dynamic> = [];
					var ps = states.PlayState.instance;
					if (ps == null || ps.notes == null || ps.notes.members == null) return out;
					for (n in ps.notes.members)
					{
						if (n == null || !n.exists || !n.alive) continue;
						var nt:String = (n.noteType != null) ? n.noteType : '';
						if (nkIds != null && nkIds.length > 0)
						{
							if (nkIds.contains(nt)) out.push(n);
						}
						else if (nt.length > 0)
						{
							out.push(n);
						}
					}
					return out;
				});
			}
		}
		this.varsToBring = varsToBring;
		if (!manualRun) {
			try {
				var ret:Dynamic = execute();
				returnValue = ret;
				initStageInstance();
				if (this.isVSliceScript && Std.isOfType(resolvedParent, objects.Character) && this.exists('updateHitbox'))
					(cast resolvedParent : objects.Character).syncVSliceCustomUpdateHitbox();
			} catch(e:IrisError) {
				returnValue = null;
				this.destroy();
				throw e;
			}
		}
	}

	public var stageInstance:Dynamic = null;
	public var declaredClassName:String = null;
	public var id:String = '';
	public var songName:String = '';
	public var active:Bool = true;
	public var priority:Int = 0;

	public function isVSliceScriptActive():Bool
	{
		if (!this.active) return false;
		if (this.isVSliceScript && interp != null && interp.variables != null && interp.variables.exists('active') && interp.variables.get('active') == false)
			return false;
		return true;
	}

	public function scriptCall(funcToRun:String, ?args:Array<Dynamic>):Dynamic
	{
		if (funcToRun == null || !exists(funcToRun)) return null;
		var callRes = call(funcToRun, args != null ? args : []);
		return callRes != null ? callRes.returnValue : null;
	}

	public function scriptGet(fieldName:String):Dynamic
	{
		if (fieldName == null) return null;
		if (fieldName == 'id') return id;
		if (fieldName == 'songName') return songName;
		return exists(fieldName) ? get(fieldName) : null;
	}

	public function scriptSet(fieldName:String, value:Dynamic):Dynamic
	{
		if (fieldName == null) return value;
		if (fieldName == 'id') { id = Std.string(value); return value; }
		if (fieldName == 'songName') { songName = Std.string(value); return value; }
		set(fieldName, value);
		return value;
	}

	public function scriptExists(fieldName:String):Bool
	{
		if (fieldName == null) return false;
		return fieldName == 'id' || fieldName == 'songName' || exists(fieldName);
	}

	private function initStageInstance()
	{
		if (scriptedIds != null && scriptedIds.length > 0 && (id == null || id.length == 0))
			id = scriptedIds[0];
		if (PlayState.SONG != null && (songName == null || songName.length == 0))
			songName = PlayState.SONG.song;

		if (this.isVSliceScript && backend.VSliceModCompat.isActive() && interp != null && interp.variables != null)
		{
			var isInstantiableClassDef:Bool = false;
			if (!_isCustomClassInstance && vsliceExtendsClass != null)
			{
				switch (vsliceExtendsClass)
				{
					case 'FlxRuntimeShader' | 'ScriptedFlxRuntimeShader'
						| 'FunkinSprite' | 'FlxSprite' | 'FlxSpriteGroup' | 'FlxTypedSpriteGroup'
						| 'Bopper' | 'FlxAtlasSprite' | 'ScriptedFlxSprite' | 'ScriptedFlxSpriteGroup':
						isInstantiableClassDef = true;
					default:
				}
			}
			if (!_isCustomClassInstance && !isInstantiableClassDef)
			{
				var ctorNames:Array<String> = [];
				if (interp.variables.exists('__vsliceNew'))
					ctorNames.push('__vsliceNew');
				for (idx in 0...16)
				{
					var cname = '__vsliceNew_' + idx;
					if (interp.variables.exists(cname))
						ctorNames.push(cname);
				}
				for (cname in ctorNames)
				{
					try
					{
						var ctor:Dynamic = interp.variables.get(cname);
						if (Reflect.isFunction(ctor))
							Reflect.callMethod(null, ctor, []);
					}
					catch (e:Dynamic)
					{
						trace('[VSlice HScript] Error running $cname in $filePath: $e');
					}
				}
			}
			if (this.isVSliceScript && exists('buildStage'))
			{
				try {
					call('buildStage', []);
				} catch (e:Dynamic) {
					trace('[VSlice HScript] Error running buildStage in $filePath: $e');
				}
			}
			for (key in interp.variables.keys())
			{
				var val:Dynamic = interp.variables.get(key);
				if (val != null && key != 'Stage' && key != 'VSliceStage' && (key.endsWith('Stage') || key == 'Stage'))
				{
					try
					{
						var cls:Class<Dynamic> = cast val;
						stageInstance = Type.createInstance(cls, []);
						break;
					}
					catch (e:Dynamic) {}
				}
			}
		}
	}

	var varsToBring(default, set):Any = null;
	override function preset() {
		super.preset();

		// Some very commonly used classes
		var sandboxed:Bool = isOnlineSandboxed(filePath);
		if (sandboxed)
		{
			set('Type', {
				getClass: Type.getClass,
				getClassName: Type.getClassName,
				getEnum: Type.getEnum,
				getEnumName: Type.getEnumName,
				getSuperClass: Type.getSuperClass,
				getInstanceFields: Type.getInstanceFields,
				getClassFields: Type.getClassFields,
				typeof: Type.typeof,
				enumEq: Type.enumEq,
				enumConstructor: Type.enumConstructor,
				enumParameters: Type.enumParameters,
				enumIndex: Type.enumIndex,
				resolveClass: function(name:String):Dynamic return resolvePsychClass(name, '', this.isVSliceScript),
				resolveEnum: function(name:String):Dynamic return isOnlineBlockedClass(name) ? null : Type.resolveEnum(name),
				createInstance: function(cl:Class<Dynamic>, args:Array<Dynamic>):Dynamic {
					if (cl == null || isOnlineBlockedClass(Type.getClassName(cl))) return null;
					return Type.createInstance(cl, args);
				},
				createEmptyInstance: function(cl:Class<Dynamic>):Dynamic {
					if (cl == null || isOnlineBlockedClass(Type.getClassName(cl))) return null;
					return Type.createEmptyInstance(cl);
				}
			});
			#if sys
			// read-only, mod/asset-jailed FileSystem proxy so legitimate online mod scripts (e.g. VideoSpriteHandler.hx
			// checking FileSystem.exists(Paths.video(...))) work without weakening the online write/OS-traversal sandbox
			var isAllowedReadPath = function(rawPath:String):Bool {
				if (rawPath == null) return false;
				var norm = rawPath.trim().replace('\\', '/');
				if (norm.length == 0 || norm.indexOf('..') >= 0) return false;
				var low = norm.toLowerCase();
				if (low.startsWith('assets/') || low.startsWith('mods/') || low.startsWith('modscache/')
					|| low.startsWith('./assets/') || low.startsWith('./mods/') || low.startsWith('./modscache/'))
					return true;
				var allowedRoots:Array<String> = [];
				if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
					allowedRoots.push(Mods.onlineModCacheRoot.replace('\\', '/').toLowerCase());
				try {
					var md = mobile.StorageUtil.getModsDirectory();
					if (md != null && md.length > 0) allowedRoots.push(md.replace('\\', '/').toLowerCase());
				} catch (_:Dynamic) {}
				try {
					var cwd = Sys.getCwd();
					if (cwd != null && cwd.length > 0)
					{
						var cl = cwd.replace('\\', '/').toLowerCase();
						if (!cl.endsWith('/')) cl += '/';
						allowedRoots.push(cl + 'assets/');
						allowedRoots.push(cl + 'mods/');
						allowedRoots.push(cl + 'modscache/');
					}
				} catch (_:Dynamic) {}
				for (ar in allowedRoots)
				{
					if (ar.length > 0 && low.startsWith(ar)) return true;
				}
				return false;
			};
			set('FileSystem', {
				exists: function(path:String):Bool {
					return isAllowedReadPath(path) && FileSystem.exists(path);
				},
				isDirectory: function(path:String):Bool {
					return isAllowedReadPath(path) && FileSystem.exists(path) && FileSystem.isDirectory(path);
				}
			});
			#end
		}
		else
		{
			set('Type', Type);
			#if sys
			set('File', File);
			set('FileSystem', FileSystem);
			#end
		}
		set('Math', Math);
		set('Date', Date);
		set('Xml', Xml);
		set('Json', {
			parse: function(text:String):Dynamic return haxe.Json.parse(text),
			stringify: function(value:Dynamic, ?replacer:Dynamic, ?space:String):String return haxe.Json.stringify(value, replacer, space)
		});
		set('FlxG', flixel.FlxG);
		set('FlxMath', flixel.math.FlxMath);
		set('FlxSprite', flixel.FlxSprite);
		set('FlxGroup', flixel.group.FlxGroup);
		set('FlxTypedGroup', flixel.group.FlxGroup.FlxTypedGroup);
		set('FlxSpriteGroup', flixel.group.FlxSpriteGroup);
		set('FlxSound', flixel.sound.FlxSound);
		set('FlxText', flixel.text.FlxText);
		set('FlxCamera', flixel.FlxCamera);
		set('PsychCamera', backend.PsychCamera);
		set('FlxTimer', flixel.util.FlxTimer);
		set('FlxTween', flixel.tweens.FlxTween);
		set('FlxFlicker', flixel.effects.FlxFlicker);
		set('FlxEase', flixel.tweens.FlxEase);
		set('FlxColor', CustomFlxColor);
		Iris.proxyImports.set('flixel.util.FlxColor', CustomFlxColor);
		set('FlxKey', CustomFlxKey.getProxy());
		Iris.proxyImports.set('flixel.input.keyboard.FlxKey', CustomFlxKey.getProxy());
		set('Countdown', backend.BaseStage.Countdown);
		set('PlayState', PlayState);
		set('Paths', Paths);
		set('Conductor', backend.Conductor);
		set('ClientPrefs', ClientPrefs);
		#if ACHIEVEMENTS_ALLOWED
		set('Achievements', Achievements);
		#end
		set('Character', Character);
		set('Boyfriend', objects.Boyfriend);
		set('Alphabet', Alphabet);
		set('Note', objects.Note);
		set('CustomSubstate', CustomSubstate);
		set('GameOverSubState', substates.GameOverSubstate);
		set('PauseSubState', substates.PauseSubState);
		set('StringMap', haxe.ds.StringMap);
		set('IntMap', haxe.ds.IntMap);
		set('ObjectMap', haxe.ds.ObjectMap);
		set('List', haxe.ds.List);
		set('FlxCameraFollowStyle', flixel.FlxCamera.FlxCameraFollowStyle);
		set('FlxBar', flixel.ui.FlxBar);
		set('FlxBarFillDirection', flixel.ui.FlxBar.FlxBarFillDirection);
		set('FlxTextBorderStyle', flixel.text.FlxText.FlxTextBorderStyle);
		set('FlxBitmapFont', flixel.graphics.frames.FlxBitmapFont);
		set('FlxBitmapText', flixel.text.FlxBitmapText);
		set('FlxCallbackPoint', flixel.math.FlxPoint.FlxCallbackPoint);
		set('FlxSave', flixel.util.FlxSave);
		#if (hxvlc || VIDEOS_ALLOWED)
		set('FlxVideo', hxcodec.flixel.FlxVideo);
		set('MP4Handler', vlc.MP4Handler);
		set('VideoHandler', hxcodec.VideoHandler);
		set('FlxVideoSprite', hxvlc.flixel.FlxVideoSprite);
		set('VideoSprite', objects.VideoSprite);
		#end
		// only inject V-Slice global proxies
		// for actual V-Slice.hxc / scripted-class files so pure Psych engine 1.0.4.hx scripts keep vanilla globals
		if (this.isVSliceScript)
		{
			set('Paths', backend.VSliceModCompat.VSlicePaths);
			set('__vsliceNoopFn', Reflect.makeVarArgs(function(_:Array<Dynamic>):Dynamic return null));
			set('VSliceKvPairs', backend.VSliceModCompat.kvPairs);
			set('FlxAnimationUtil', backend.VSliceModCompat.VSliceFlxAnimationUtil);
			set('Std', backend.VSliceModCompat.VSliceStd);
			set('Reflect', backend.VSliceModCompat.VSliceReflect);
			set('FunkinSprite', backend.VSliceModCompat.VSliceSprite);
			set('FunkinGroup', backend.VSliceModCompat.VSliceFunkinGroup);
			set('ScriptedFunkinGroup', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					if (a == null || a.length < 1 || a[0] == null) return new backend.VSliceModCompat.VSliceFunkinGroup();
					return HScript.instantiateVSliceScriptedClass(Std.string(a[0]), a.slice(1), 'group');
				})
			});
			set('FlxAtlasSprite', backend.VSliceModCompat.VSliceFlxAtlasSprite);
			set('ScriptedFunkinSprite', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					if (a == null || a.length < 1 || a[0] == null) return new backend.VSliceModCompat.VSliceSprite();
					return HScript.instantiateVSliceScriptedClass(Std.string(a[0]), a.slice(1), 'sprite');
				})
			});
			set('ScriptedFlxSprite', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					if (a == null || a.length < 1 || a[0] == null) return new backend.VSliceModCompat.VSliceSprite();
					return HScript.instantiateVSliceScriptedClass(Std.string(a[0]), a.slice(1), 'sprite');
				})
			});
			set('ScriptedFlxAtlasSprite', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					if (a == null || a.length < 1 || a[0] == null) return new backend.VSliceModCompat.VSliceSprite();
					return HScript.instantiateVSliceScriptedClass(Std.string(a[0]), a.slice(1), 'sprite');
				})
			});
			set('ScriptedFlxRuntimeShader', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					if (a == null || a.length < 1 || a[0] == null) return new shaders.ErrorHandledShader.CompatRuntimeShader();
					return HScript.instantiateVSliceScriptedClass(Std.string(a[0]), a.slice(1), 'shader');
				})
			});
			set('CountdownStep', {BEFORE: -1, THREE: 0, TWO: 1, ONE: 2, GO: 3, AFTER: 4});
			set('Countdown', {
				THREE: backend.BaseStage.Countdown.THREE,
				TWO: backend.BaseStage.Countdown.TWO,
				ONE: backend.BaseStage.Countdown.ONE,
				GO: backend.BaseStage.Countdown.GO,
				START: backend.BaseStage.Countdown.START,
				stopCountdown: function() {
					if (PlayState.instance != null) PlayState.instance.vsliceStopCountdown();
				},
				skipCountdown: function() {
					if (PlayState.instance != null) PlayState.instance.vsliceSkipCountdown();
				},
				performCountdown: function() {
					if (PlayState.instance != null) PlayState.instance.startCountdown();
				}
			});
			set('FunkinSound', backend.VSliceModCompat.VSliceFunkinSound);
			set('FunkinCamera', backend.VSliceModCompat.VSliceFunkinCamera);
			set('Stage', backend.VSliceModCompat.VSliceStage);
			set('Song', backend.VSliceModCompat.VSliceBaseScript);
			set('Level', backend.VSliceModCompat.VSliceBaseScript);
			set('Module', backend.VSliceModCompat.VSliceBaseScript);
			set('Conversation', backend.VSliceModCompat.VSliceBaseScript);
			set('ScriptedModule', backend.VSliceModCompat.VSliceBaseScript);
			set('HScriptedClass', backend.VSliceModCompat.VSliceHScriptedClass);
			set('DropShadowShader', backend.VSliceModCompat.VSliceDropShadowShader);
			set('AdjustColorShader', backend.VSliceModCompat.VSliceAdjustColorShader);
			set('OverlayBlend', backend.VSliceModCompat.VSliceOverlayBlend);
			set('Assets', backend.VSliceModCompat.VSliceAssets);
			set('Subtitles', backend.VSliceModCompat.VSliceSubtitles);
			set('SubtitlesAlignment', { SUBTITLES_BOTTOM: 0, SUBTITLES_TOP: 1 });
			set('FlxTextFormat', flixel.text.FlxText.FlxTextFormat);
			set('FlxParticle', flixel.effects.particles.FlxParticle);
			set('FlxEmitter', flixel.effects.particles.FlxEmitter);
			set('FlxTypedEmitter', flixel.effects.particles.FlxEmitter.FlxTypedEmitter);
			set('SpeakerSprite', backend.VSliceModCompat.VSliceSpeakerSprite);
			set('SawBladeSprite', backend.VSliceModCompat.VSliceSawBladeSprite);
			set('ABotAtlasSprite', backend.VSliceModCompat.VSliceABotAtlasSprite);
			set('ABotVis', backend.VSliceModCompat.VSliceABotVis);
			set('GaussianBlurShader', backend.VSliceModCompat.VSliceGaussianBlurShader);
			set('ColorTransform', openfl.geom.ColorTransform);
			set('NeneState', {
				DEFAULT: 0,
				PRE_RAISE: 1,
				RAISE: 2,
				READY: 3,
				LOWER: 4,
				HAIR_BLOWING: 5,
				HAIR_FALLING: 6,
				HAIR_BLOWING_RAISE: 7,
				HAIR_FALLING_RAISE: 8
			});
			set('PupilState', { LEFT: 0, RIGHT: 1 });
			set('Bopper', backend.VSliceModCompat.VSliceSprite);
			set('FlxPoint', backend.VSliceModCompat.VSliceFlxPoint);
			set('FlxTweenUtil', backend.VSliceModCompat.VSliceFlxTweenUtil);
			set('FunkinTween', backend.VSliceModCompat.VSliceFunkinTween);
			set('FunkinVarTween', flixel.tweens.FlxTween);
			set('Scoring', backend.VSliceModCompat.VSliceScoring);
			set('FullScreenScaleMode', backend.VSliceModCompat.VSliceFullScreenScaleMode);
			set('FSSM', backend.VSliceModCompat.VSliceFullScreenScaleMode);
			set('FlxSpriteElement', backend.VSliceModCompat.VSliceFlxSpriteElement);
			set('Sequence', backend.VSliceModCompat.VSliceSequence);
			set('SongSequence', backend.VSliceModCompat.VSliceSequence);
			set('getFramesWithKeyword', function(?kw:String):Array<Dynamic> return []);
			set('Conductor', backend.VSliceModCompat.VSliceConductorProxy);
			#if VIDEOS_ALLOWED
			set('FunkinVideoSprite', hxvlc.flixel.FlxVideoSprite);
			#else
			set('FunkinVideoSprite', backend.VSliceModCompat.VSliceSprite);
			#end
			set('SongEvent', backend.VSliceModCompat.VSliceBaseScript);
			set('ScriptedSongEvent', backend.VSliceModCompat.VSliceBaseScript);
			set('NoteKind', backend.VSliceModCompat.VSliceBaseScript);
			set('MultiSparrowCharacter', Character);
			set('MultiAnimateAtlasCharacter', Character);
			set('AnimateAtlasCharacter', Character);
			set('SparrowCharacter', Character);
			set('BaseCharacter', Character);
			set('NeneBaseCharacter', Character);
			set('NeneCharacter', Character);
			set('PicoPlayerBaseCharacter', Character);
			set('ReflectUtil', backend.VSliceModCompat.VSliceReflectUtil);
			set('Objects', {
				shallowCombine: function(to:Dynamic, from:Dynamic):Dynamic {
					var out:Dynamic = {};
					if (to != null) for (f in Reflect.fields(to)) Reflect.setField(out, f, Reflect.field(to, f));
					if (from != null) for (f in Reflect.fields(from)) Reflect.setField(out, f, Reflect.field(from, f));
					return out;
				},
				deepCombine: function(to:Dynamic, from:Dynamic):Dynamic {
					function mergeRec(a:Dynamic, b:Dynamic):Dynamic {
						var out:Dynamic = {};
						if (a != null) for (f in Reflect.fields(a)) Reflect.setField(out, f, Reflect.field(a, f));
						if (b != null) for (f in Reflect.fields(b)) {
							var bv:Dynamic = Reflect.field(b, f);
							var av:Dynamic = Reflect.hasField(out, f) ? Reflect.field(out, f) : null;
							if (av != null && bv != null && Reflect.isObject(av) && Reflect.isObject(bv) && !Std.isOfType(av, String) && !Std.isOfType(bv, String) && !Std.isOfType(av, Array) && !Std.isOfType(bv, Array))
								Reflect.setField(out, f, mergeRec(av, bv));
							else
								Reflect.setField(out, f, bv);
						}
						return out;
					}
					return mergeRec(to, from);
				},
				assign: function(to:Dynamic, from:Dynamic):Dynamic {
					if (to != null && from != null) for (f in Reflect.fields(from)) Reflect.setField(to, f, Reflect.field(from, f));
					return to;
				},
				copyTo: function(src:Dynamic, dst:Dynamic):Dynamic {
					if (src != null && dst != null) for (f in Reflect.fields(src)) Reflect.setField(dst, f, Reflect.field(src, f));
					return dst;
				},
				merge: function(to:Dynamic, from:Dynamic):Dynamic {
					var out:Dynamic = {};
					if (to != null) for (f in Reflect.fields(to)) Reflect.setField(out, f, Reflect.field(to, f));
					if (from != null) for (f in Reflect.fields(from)) Reflect.setField(out, f, Reflect.field(from, f));
					return out;
				},
				clone: function(o:Dynamic):Dynamic {
					if (o == null) return null;
					var out:Dynamic = {};
					for (f in Reflect.fields(o)) Reflect.setField(out, f, Reflect.field(o, f));
					return out;
				},
				keys: function(o:Dynamic):Array<String> return (o != null) ? Reflect.fields(o) : [],
				values: function(o:Dynamic):Array<Dynamic> return (o != null) ? [for (f in Reflect.fields(o)) Reflect.field(o, f)] : [],
				isEmpty: function(o:Dynamic):Bool return (o == null) || Reflect.fields(o).length == 0
			});
			set('ModStore', backend.VSliceModCompat.VSliceModStore);
			set('Save', backend.VSliceModCompat.VSliceSave);
			set('QtOptionsCategory', {
				SAVE_KEY_QT_DODGE_KEYBIND: 'qt-rewiredDodgeKey',
				SAVE_KEY_QT_DODGE_PRESSED: 'qt-rewiredDodgePressed',
				SAVE_KEY_LANG_QT: 'qt-rewiredLang',
				SAVE_KEY_SAWBLADE_MODE_QT: 'qt-rewiredSawbladeMode'
			});
			set('PolymodErrorHandler', backend.VSliceModCompat.VSlicePolymodErrorHandler);
			set('PolymodHandler', backend.VSliceModCompat.VSlicePolymodHandler);
			set('SongEventSchema', backend.VSliceModCompat.VSliceSongEventSchema);
			set('SongEventRegistry', backend.VSliceModCompat.VSliceScriptRegistry);
			set('ModuleHandler', backend.VSliceModCompat.VSliceScriptRegistry);
			set('NoteKindManager', backend.VSliceModCompat.VSliceScriptRegistry);
			set('PlayerSettings', backend.VSliceModCompat.VSlicePlayerSettings);
			set('ScriptEventDispatcher', {
				callEvent: function(target:Dynamic, ev:Dynamic):Dynamic return null
			});
			set('ScriptedMusicBeatState', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic return null)
			});
			set('ScriptedMusicBeatSubState', {
				init: Reflect.makeVarArgs(function(a:Array<Dynamic>):Dynamic {
					var cls:String = (a.length > 0 && a[0] != null) ? Std.string(a[0]) : '';
					var rest:Array<Dynamic> = (a.length > 1) ? a.slice(1) : [];
					return HScript.instantiateVSliceScriptedClass(cls, rest, 'substate');
				})
			});
			set('FlxTransitionableState', {
				skipNextTransIn: false,
				skipNextTransOut: false
			});
			set('SwipeUtil', {
				justSwipedUp: false,
				justSwipedDown: false,
				justSwipedLeft: false,
				justSwipedRight: false
			});
			set('StickerSubState', backend.VSliceModCompat.VSliceStickerSubState);
			set('FreeplayState', {
				build: function(?a:Dynamic, ?b:Dynamic):Dynamic return new states.FreeplayState()
			});
			set('StoryMenuState', states.StoryMenuState);
			set('Highscore', backend.VSliceModCompat.VSliceHighscore);
			set('VideoCutscene', backend.VSliceModCompat.VSliceVideoCutscene);
			set('CutsceneType', { STARTING: 0, ENDING: 1, MIDSONG: 2, VIDEO: 3, DIALOGUE: 4 });
			set('CutsceneQueue', backend.VSliceModCompat.VSliceCutsceneQueue);
			set('PlayStatePlaylist', {
				isStoryMode: PlayState.isStoryMode,
				campaignScore: PlayState.campaignScore,
				reset: function():Void {
					PlayState.isStoryMode = false;
					PlayState.campaignScore = 0;
				}
			});
			set('CharacterDataParser', backend.VSliceModCompat.VSliceCharacterDataParser);
			set('CharacterType', { BF: 0, DAD: 1, GF: 2, OTHER: 3 });
			set('FunkinMemory', { cacheTexture: function(?p:Dynamic) {}, cacheSound: function(?p:Dynamic) {}, cacheNoteStyle: function(?ns:Dynamic) {}, permanentCacheTexture: function(?p:Dynamic) {}, permanentCacheSound: function(?p:Dynamic) {} });
			set('NoteStyleRegistry', backend.VSliceModCompat.VSliceNoteStyleRegistry);
			set('NoteStyle', backend.VSliceModCompat.VSliceNoteStyle);
			set('SongRegistry', { instance: {
				fetchEntry: function(?id:String, ?params:Dynamic) return null,
				hasEntry: function(?id:String) return false,
				listEntryIds: function() return [],
				parseEntryData: function(?id:String) return null,
				parseEntryMetadata: function(?id:String) return null,
				parseMusicDataRaw: function(raw:String):Dynamic {
					try { return haxe.Json.parse(raw); } catch (_:Dynamic) { return { timeChanges: [] }; }
				}
			}});
			set('LevelRegistry', { instance: {
				fetchEntry: backend.VSliceModCompat.VSliceLevelRegistry.fetchEntry,
				hasEntry: backend.VSliceModCompat.VSliceLevelRegistry.hasEntry,
				listEntryIds: backend.VSliceModCompat.VSliceLevelRegistry.listEntryIds
			}});
			set('StageRegistry', { instance: {
				fetchEntry: function(?id:String, ?params:Dynamic):Dynamic {
					if (id == null || id.length == 0) return null;
					return backend.VSliceModCompat.getStageProxy(id);
				},
				fetchEntryVersion: function(?id:String, ?params:Dynamic):String return '1.0.0',
				parseEntryDataWithMigration: function(?id:String, ?version:Dynamic):Dynamic {
					return { id: id != null ? id : '', directory: 'shared', props: [] };
				},
				hasEntry: function(?id:String):Bool return id != null && id.length > 0,
				listEntryIds: function() return []
			}});
			set('CreditsDataHandler', { CREDITS_DATA: { entries: ([] : Array<Dynamic>) } });
			set('NoteSplash', objects.NoteSplash);
			set('NoteSprite', backend.VSliceModCompat.VSliceNoteSprite);
			set('SongNoteData', backend.VSliceModCompat.VSliceSongNoteData);
			set('GRhythmUtil', backend.VSliceModCompat.VSliceGRhythmUtil);
			set('Strumline', backend.VSliceModCompat.VSliceStrumlineDummy);
			set('StrumlineNote', backend.VSliceModCompat.VSliceStrumlineNote);
			set('NoteDirection', {LEFT: 0, DOWN: 1, UP: 2, RIGHT: 3});
			set('OptionsState', options.OptionsState);
			set('ScriptEvent', {});
			set('UpdateScriptEvent', {});
			set('SongTimeScriptEvent', {});
			set('HitNoteScriptEvent', {});
			set('CountdownScriptEvent', {});
			set('SongEventScriptEvent', {});
			set('StateChangeScriptEvent', {});
			set('SongEventFieldType', { ENUM: 'enum', FLOAT: 'float', INTEGER: 'integer', INT: 'integer', BOOL: 'bool', STRING: 'string' });
			set('FunkinTypeText', flixel.addons.text.FlxTypeText);
#if funkin.vis
			set('SpectralAnalyzer', funkin.vis.dsp.SpectralAnalyzer);
			#else
			set('SpectralAnalyzer', backend.VSliceModCompat.VSliceSpectralAnalyzerShim);
			#end
			set('IntTools', {
				clamp: function(v:Float, min:Float, max:Float):Int return Std.int(Math.max(min, Math.min(max, v))),
				min: function(a:Int, b:Int):Int return a < b ? a : b,
				max: function(a:Int, b:Int):Int return a > b ? a : b
			});
			set('IntervalShake', backend.VSliceModCompat.VSliceIntervalShake);
			set('AtlasInstance', backend.VSliceModCompat.VSliceAnimateAtlasInstance);
			set('RenderTexture', backend.VSliceModCompat.VSliceAnimateRenderTexture);
			set('Timeline', backend.VSliceModCompat.VSliceAnimateTimeline);
			set('Layer', backend.VSliceModCompat.VSliceAnimateLayer);
			set('Frame', backend.VSliceModCompat.VSliceAnimateFrame);
			set('FlxTypedSpriteGroup', flixel.group.FlxSpriteGroup);
			set('Constants', { STEPS_PER_BEAT: 4, MS_PER_SEC: 1000, DEFAULT_BOP_INTENSITY: 1.015, DEFAULT_ZOOM_RATE: 4, HEALTH_MAX: 2.0, HEALTH_MIN: 0.0, HEALTH_STARTING: 1.0, HEALTH_SICK_BONUS: 0.03, HEALTH_GOOD_BONUS: 0.015, HEALTH_BAD_BONUS: 0.0, HEALTH_SHIT_BONUS: -0.02, HEALTH_MISS_PENALTY: -0.08, HEALTH_GHOST_MISS_PENALTY: (ClientPrefs.data.ghostTapping ? 0.0 : -0.08), SCORE_GHOST_MISS_PENALTY: (ClientPrefs.data.ghostTapping ? 0 : -10), GHOST_TAPPING: ClientPrefs.data.ghostTapping, JUDGEMENT_SICK_COMBO_BREAK: false, JUDGEMENT_GOOD_COMBO_BREAK: false, JUDGEMENT_BAD_COMBO_BREAK: false, JUDGEMENT_SHIT_COMBO_BREAK: true, HEALTH_HOLD_BONUS_PER_SECOND: 0.15, SCORE_HOLD_BONUS_PER_SECOND: 250, COLOR_HEALTH_BAR_GREEN: 0xFF66FF33, COLOR_HEALTH_BAR_RED: 0xFFFF0000, TITLE: "Friday Night Funkin'", DEFAULT_VARIATION: 'default', STRUMLINE_X_OFFSET: 54 });
			set('Strumline', backend.VSliceModCompat.VSliceStrumlineDummy);
			set('StrumlineNote', backend.VSliceModCompat.VSliceStrumlineNote);
			set('DpzKapiSong', { instance: null });
			set('variation', (function():String {
				var d:String = backend.Difficulty.getString(false);
				var l:String = d != null ? d.toLowerCase() : '';
				if (l == 'erect' || l == 'nightmare') return 'erect';
				if (l.indexOf('pico') >= 0) return 'pico';
				return 'default';
			})());
			set('InputUtil', {
				getKeyName: function(k:Dynamic):String {
					var ki:Int = (k != null) ? Std.int(k) : 32;
					if (ki == 32) return 'SPACE';
					var nm:String = flixel.input.keyboard.FlxKey.toStringMap.get(ki);
					return (nm != null && nm.length > 0) ? nm : 'SPACE';
				}
			});
			set('HapticUtil', {
				hapticsAvailable: false,
				vibrate: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic):Void {},
				vibrateByPreset: function(?p:Dynamic):Void {},
				increasingVibrate: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void {}
			});
			set('HapticsMode', { NONE: 0, NOTES_ONLY: 1, ALL: 2 });
			set('TouchUtil', backend.VSliceModCompat.VSliceTouchUtil);
			set('WindowUtil', backend.VSliceModCompat.VSliceWindowUtil);
			set('PlatformUtil', {
				detectHostPlatform: function():String {
					#if android return 'ANDROID';
					#elseif ios return 'IOS';
					#elseif windows return 'WINDOWS';
					#elseif mac return 'MACOS';
					#elseif linux return 'LINUX';
					#else return 'UNKNOWN';
					#end
				}
			});
			set('CharacterRegistry', backend.VSliceModCompat.VSliceCharacterRegistry);
			set('MathUtil', {
				lerp: function(base:Float, target:Float, progress:Float):Float return base + progress * (target - base),
				coolLerp: function(base:Float, target:Float, ratio:Float):Float return base + (1 - Math.exp(-flixel.FlxG.elapsed * ratio * 60)) * (target - base),
				smoothLerp: function(current:Float, target:Float, elapsed:Float, duration:Float, ?precision:Float = 0.01):Float {
					if (duration <= 0) return target;
					var p:Float = (precision != null && precision > 0) ? precision : 0.01;
					return target + (current - target) * Math.exp(-elapsed * (-Math.log(p) / duration));
				},
				clamp: function(v:Float, minV:Float, maxV:Float):Float return (v < minV) ? minV : ((v > maxV) ? maxV : v),
				snap: function(v:Float, grid:Float):Float return (grid == 0) ? v : Math.round(v / grid) * grid,
				remapToRange: function(v:Float, start1:Float, stop1:Float, start2:Float, stop2:Float):Float return (stop1 == start1) ? start2 : (start2 + (stop2 - start2) * ((v - start1) / (stop1 - start1))),
				floor: Math.floor,
				round: Math.round,
				ceil: Math.ceil,
				abs: Math.abs,
				sin: Math.sin,
				cos: Math.cos,
				min: Math.min,
				max: Math.max
			});
			set('funkin', {
				assets: {
					Paths: backend.VSliceModCompat.VSlicePaths,
					Assets: backend.VSliceModCompat.VSliceAssets
				},
				audio: {
					FunkinSound: backend.VSliceModCompat.VSliceFunkinSound
				},
				data: {
					character: {
						CharacterRegistry: backend.VSliceModCompat.VSliceCharacterRegistry
					}
				},
				util: {
					WindowUtil: backend.VSliceModCompat.VSliceWindowUtil
				}
			});
			set('ControlsHandler', {
				usingExternalInputDevice: #if mobile false #else true #end
			});
			set('Preferences', {
				zoomCamera: true,
				flashingLights: ClientPrefs.data.flashing,
				downscroll: ClientPrefs.data.downScroll,
				framerate: ClientPrefs.data.framerate,
				naughtyness: true,
				subtitles: true,
				controlsScheme: 'Arrows',
				hapticsMode: 0
			});
			set('getNamedProp', function(name:String) {
				var propRes:Dynamic = (PlayState.instance != null && PlayState.instance.variables != null) ? PlayState.instance.variables.get(name) : null;
				if (propRes == null && name != null && name.length > 0)
					backend.DebugTrace.code('VS:PROP_MISS', 'name=' + name);
				return propRes;
			});
			set('getDad', function() return PlayState.instance != null ? PlayState.instance.dad : null);
			set('getOpponent', function() return PlayState.instance != null ? PlayState.instance.dad : null);
			set('getBoyfriend', function() return PlayState.instance != null ? PlayState.instance.boyfriend : null);
			set('getPlayer', function() return PlayState.instance != null ? PlayState.instance.boyfriend : null);
			set('getGirlfriend', function() return PlayState.instance != null ? PlayState.instance.gf : null);
			set('addCharacter', function(charObj:Dynamic, ?charType:Int = 0) {
				var stg = backend.VSliceModCompat.activeRawStageId != null ? backend.VSliceModCompat.activeRawStageId : states.PlayState.curStage;
				var proxy = backend.VSliceModCompat.getStageProxy(stg);
				if (proxy != null)
					proxy.addCharacter(charObj, charType != null ? charType : 0);
			});
			set('__vsliceSuperAddCharacter', function(charObj:Dynamic, ?charType:Int = 0) {
				var stg = backend.VSliceModCompat.activeRawStageId != null ? backend.VSliceModCompat.activeRawStageId : states.PlayState.curStage;
				var proxy = backend.VSliceModCompat.getStageProxy(stg);
				if (proxy != null)
					proxy.addCharacter(charObj, charType != null ? charType : 0);
			});
			set('characters', backend.VSliceModCompat.getStageCharactersMap());
			set('refresh', function() {
				if (PlayState.instance != null)
					backend.VSliceModCompat.applyStageZOrder(PlayState.instance);
			});
			var _onRestartListeners:Array<Dynamic> = [];
			set('onRestart', {
				add: function(fn:Dynamic, ?name:String) {
					if (fn != null && !_onRestartListeners.contains(fn))
						_onRestartListeners.push(fn);
				},
				remove: function(fn:Dynamic) {
					_onRestartListeners.remove(fn);
				},
				clear: function(?removeUnknown:Bool) {
					_onRestartListeners.resize(0);
				},
				dispatch: function(?args:Array<Dynamic>) {
					var a:Array<Dynamic> = (args != null) ? args : [{}];
					for (fn in _onRestartListeners.copy())
					{
						try {
							if (Reflect.isFunction(fn))
								Reflect.callMethod(null, fn, a);
						} catch (e:Dynamic) {
							trace('[VSlice HScript] Error in onRestart listener ($filePath): $e');
						}
					}
				}
			});
			if (this.isVSliceScript && this.filePath != null && this.filePath.length > 0)
			{
				var selfClsName:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(this.filePath));
				if (selfClsName != null && selfClsName.length > 0)
					set(selfClsName, this);
			}
			if (PlayState.instance != null && PlayState.instance.variables != null)
			{
				for (vk => vv in PlayState.instance.variables)
				{
					if (Std.isOfType(vv, HScript))
						set(vk, vv);
				}
			}
		}
		else
		{
			set('Std', Std);
			set('Reflect', Reflect);
			set('FunkinSprite', flixel.FlxSprite);
			set('Stage', backend.VSliceModCompat.VSliceStage);
			set('ScriptEvent', {});
			set('SongTimeScriptEvent', {});
			set('getNamedProp', function(name:String) {
				if (PlayState.instance != null && PlayState.instance.variables != null)
					return PlayState.instance.variables.get(name);
				return null;
			});
			set('SongEventFieldType', { ENUM: 'enum', FLOAT: 'float', INTEGER: 'integer', INT: 'integer', BOOL: 'bool', STRING: 'string' });
			set('FunkinTypeText', flixel.addons.text.FlxTypeText);
#if funkin.vis
			set('SpectralAnalyzer', funkin.vis.dsp.SpectralAnalyzer);
			#else
			set('SpectralAnalyzer', backend.VSliceModCompat.VSliceSpectralAnalyzerShim);
			#end
			set('IntTools', {
				clamp: function(v:Float, min:Float, max:Float):Int return Std.int(Math.max(min, Math.min(max, v))),
				min: function(a:Int, b:Int):Int return a < b ? a : b,
				max: function(a:Int, b:Int):Int return a > b ? a : b
			});
			set('IntervalShake', backend.VSliceModCompat.VSliceIntervalShake);
			set('AtlasInstance', backend.VSliceModCompat.VSliceAnimateAtlasInstance);
			set('RenderTexture', backend.VSliceModCompat.VSliceAnimateRenderTexture);
			set('Timeline', backend.VSliceModCompat.VSliceAnimateTimeline);
			set('Layer', backend.VSliceModCompat.VSliceAnimateLayer);
			set('Frame', backend.VSliceModCompat.VSliceAnimateFrame);
			set('FlxTypedSpriteGroup', flixel.group.FlxSpriteGroup);
			set('Constants', { STEPS_PER_BEAT: 4, MS_PER_SEC: 1000, DEFAULT_BOP_INTENSITY: 1.015, DEFAULT_ZOOM_RATE: 4, HEALTH_MAX: 2.0, HEALTH_MIN: 0.0, HEALTH_STARTING: 1.0, HEALTH_SICK_BONUS: 0.03, HEALTH_GOOD_BONUS: 0.015, HEALTH_BAD_BONUS: 0.0, HEALTH_SHIT_BONUS: -0.02, HEALTH_MISS_PENALTY: -0.08, HEALTH_GHOST_MISS_PENALTY: (ClientPrefs.data.ghostTapping ? 0.0 : -0.08), SCORE_GHOST_MISS_PENALTY: (ClientPrefs.data.ghostTapping ? 0 : -10), GHOST_TAPPING: ClientPrefs.data.ghostTapping, JUDGEMENT_SICK_COMBO_BREAK: false, JUDGEMENT_GOOD_COMBO_BREAK: false, JUDGEMENT_BAD_COMBO_BREAK: false, JUDGEMENT_SHIT_COMBO_BREAK: true, HEALTH_HOLD_BONUS_PER_SECOND: 0.15, SCORE_HOLD_BONUS_PER_SECOND: 250, COLOR_HEALTH_BAR_GREEN: 0xFF66FF33, COLOR_HEALTH_BAR_RED: 0xFFFF0000, TITLE: "Friday Night Funkin'", DEFAULT_VARIATION: 'default', STRUMLINE_X_OFFSET: 54 });
			set('Strumline', backend.VSliceModCompat.VSliceStrumlineDummy);
			set('StrumlineNote', backend.VSliceModCompat.VSliceStrumlineNote);
			set('DpzKapiSong', { instance: null });
			set('variation', (function():String {
				var d:String = backend.Difficulty.getString(false);
				var l:String = d != null ? d.toLowerCase() : '';
				if (l == 'erect' || l == 'nightmare') return 'erect';
				if (l.indexOf('pico') >= 0) return 'pico';
				return 'default';
			})());
			set('InputUtil', {
				getKeyName: function(k:Dynamic):String {
					var ki:Int = (k != null) ? Std.int(k) : 32;
					if (ki == 32) return 'SPACE';
					var nm:String = flixel.input.keyboard.FlxKey.toStringMap.get(ki);
					return (nm != null && nm.length > 0) ? nm : 'SPACE';
				}
			});
			set('HapticUtil', {
				hapticsAvailable: false,
				vibrate: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic):Void {},
				vibrateByPreset: function(?p:Dynamic):Void {},
				increasingVibrate: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void {}
			});
			set('HapticsMode', { NONE: 0, NOTES_ONLY: 1, ALL: 2 });
			set('TouchUtil', backend.VSliceModCompat.VSliceTouchUtil);
			set('WindowUtil', backend.VSliceModCompat.VSliceWindowUtil);
			set('PlatformUtil', {
				detectHostPlatform: function():String {
					#if android return 'ANDROID';
					#elseif ios return 'IOS';
					#elseif windows return 'WINDOWS';
					#elseif mac return 'MACOS';
					#elseif linux return 'LINUX';
					#else return 'UNKNOWN';
					#end
				}
			});
			set('CharacterRegistry', backend.VSliceModCompat.VSliceCharacterRegistry);
			set('MathUtil', {
				lerp: function(base:Float, target:Float, progress:Float):Float return base + progress * (target - base),
				coolLerp: function(base:Float, target:Float, ratio:Float):Float return base + (1 - Math.exp(-flixel.FlxG.elapsed * ratio * 60)) * (target - base),
				smoothLerp: function(current:Float, target:Float, elapsed:Float, duration:Float, ?precision:Float = 0.01):Float {
					if (duration <= 0) return target;
					var p:Float = (precision != null && precision > 0) ? precision : 0.01;
					return target + (current - target) * Math.exp(-elapsed * (-Math.log(p) / duration));
				},
				clamp: function(v:Float, minV:Float, maxV:Float):Float return (v < minV) ? minV : ((v > maxV) ? maxV : v),
				snap: function(v:Float, grid:Float):Float return (grid == 0) ? v : Math.round(v / grid) * grid,
				remapToRange: function(v:Float, start1:Float, stop1:Float, start2:Float, stop2:Float):Float return (stop1 == start1) ? start2 : (start2 + (stop2 - start2) * ((v - start1) / (stop1 - start1))),
				floor: Math.floor,
				round: Math.round,
				ceil: Math.ceil,
				abs: Math.abs,
				sin: Math.sin,
				cos: Math.cos,
				min: Math.min,
				max: Math.max
			});
			set('funkin', {
				assets: {
					Paths: backend.VSliceModCompat.VSlicePaths,
					Assets: backend.VSliceModCompat.VSliceAssets
				},
				audio: {
					FunkinSound: backend.VSliceModCompat.VSliceFunkinSound
				},
				data: {
					character: {
						CharacterRegistry: backend.VSliceModCompat.VSliceCharacterRegistry
					}
				},
				util: {
					WindowUtil: backend.VSliceModCompat.VSliceWindowUtil
				}
			});
			set('Preferences', { zoomCamera: true, hapticsMode: 0 });
		}
		#if (!flash && sys)
		set('FlxRuntimeShader', shaders.ErrorHandledShader.CompatRuntimeShader);
		set('ErrorHandledRuntimeShader', shaders.ErrorHandledShader.ErrorHandledRuntimeShader);
		#end
		set('ShaderFilter', openfl.filters.ShaderFilter);
		set('StringTools', StringTools);
		#if flxanimate
		set('FlxAnimate', FlxAnimate);
		#end
		#if (hxvlc || VIDEOS_ALLOWED)
		set('FlxVideo', hxcodec.flixel.FlxVideo);
		set('MP4Handler', vlc.MP4Handler);
		set('VideoHandler', hxcodec.VideoHandler);
		set('FlxVideoSprite', hxvlc.flixel.FlxVideoSprite);
		set('VideoSprite', objects.VideoSprite);
		#end

		// Functions & Variables
		set('setVar', function(name:String, value:Dynamic) {
			var vars = MusicBeatState.getVariables();
			var prev:Dynamic = vars.get(name);
			if (states.PlayState.instance != null && prev != null && Std.isOfType(prev, flixel.FlxSprite) && !Std.isOfType(value, flixel.FlxSprite))
				states.PlayState.instance.legacyObjectSprites.set(name, cast prev);
			vars.set(name, value);
			return value;
		});
		set('getVar', function(name:String) {
			var result:Dynamic = null;
			if(MusicBeatState.getVariables().exists(name)) result = MusicBeatState.getVariables().get(name);
			return result;
		});
		set('removeVar', function(name:String)
		{
			if(MusicBeatState.getVariables().exists(name))
			{
				MusicBeatState.getVariables().remove(name);
				return true;
			}
			return false;
		});
		set('addInstance', function(objectOrName:Dynamic, ?inFront:Bool = false)
		{
			var obj:Dynamic = Std.isOfType(objectOrName, String)
				? MusicBeatState.getVariables().get(cast objectOrName)
				: objectOrName;
			if (obj == null) return false;
			try {
				if (inFront)
					LuaUtils.getTargetInstance().add(obj);
				else if (PlayState.instance != null && !PlayState.instance.isDead)
					PlayState.instance.insert(PlayState.instance.members.indexOf(LuaUtils.getLowestCharacterGroup()), obj);
				else if (substates.GameOverSubstate.instance != null)
					substates.GameOverSubstate.instance.insert(substates.GameOverSubstate.instance.members.indexOf(substates.GameOverSubstate.instance.boyfriend), obj);
				else
					LuaUtils.getTargetInstance().add(obj);
				return true;
			} catch (_:Dynamic) {}
			return false;
		});
		set('removeInstance', function(objectOrName:Dynamic, ?destroy:Bool = false)
		{
			if (objectOrName == null) return false;
			var objName:String = Std.isOfType(objectOrName, String) ? cast objectOrName : null;
			var obj:Dynamic = objectOrName;
			if (objName != null)
			{
				obj = MusicBeatState.getVariables().get(objName);
				if (obj == null && PlayState.instance != null)
					obj = PlayState.instance.getLuaObject(objName);
				MusicBeatState.getVariables().remove(objName);
			}
			if (obj == null) return false;
			try {
				if (Std.isOfType(obj, openfl.display.DisplayObject))
				{
					var disp:openfl.display.DisplayObject = cast obj;
					if (disp.parent != null) disp.parent.removeChild(disp);
				}
				else
				{
					var target = LuaUtils.getTargetInstance();
					if (target != null) target.remove(obj, true);
					if (PlayState.instance != null && target != PlayState.instance)
						PlayState.instance.remove(obj, true);
				}
				if (destroy)
				{
					try {
						var destroyFn = Reflect.field(obj, 'destroy');
						if (Reflect.isFunction(destroyFn)) Reflect.callMethod(obj, destroyFn, []);
					} catch (_:Dynamic) {}
				}
				return true;
			} catch (_:Dynamic) {}
			return false;
		});
		set('debugPrint', function(text:String, ?color:FlxColor = null) {
			if(color == null) color = FlxColor.WHITE;
			PlayState.instance.addTextToDebug(text, color);
		});
		set('getModSetting', function(saveTag:String, ?modName:String = null) {
			if(modName == null)
			{
				if(this.modFolder == null)
				{
					Iris.error('getModSetting: Argument #2 is null and script is not inside a packed Mod folder!', this.interp.posInfos());
					return null;
				}
				modName = this.modFolder;
			}
			return LuaUtils.getModSetting(saveTag, modName);
		});

		// Keyboard & Gamepads
		set('keyboardJustPressed', function(name:String) return Reflect.getProperty(FlxG.keys.justPressed, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 0) #end);
		set('keyboardPressed', function(name:String) return Reflect.getProperty(FlxG.keys.pressed, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 1) #end);
		set('keyboardReleased', function(name:String) return Reflect.getProperty(FlxG.keys.justReleased, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 2) #end);

		set('anyGamepadJustPressed', function(name:String) return FlxG.gamepads.anyJustPressed(name));
		set('anyGamepadPressed', function(name:String) FlxG.gamepads.anyPressed(name));
		set('anyGamepadReleased', function(name:String) return FlxG.gamepads.anyJustReleased(name));

		set('gamepadAnalogX', function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return 0.0;

			return controller.getXAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		set('gamepadAnalogY', function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return 0.0;

			return controller.getYAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		set('gamepadJustPressed', function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.justPressed, name) == true;
		});
		set('gamepadPressed', function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.pressed, name) == true;
		});
		set('gamepadReleased', function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.justReleased, name) == true;
		});

		set('keyJustPressed', function(name:String = '') {
			name = name.toLowerCase();
			switch(name) {
				case 'left': return Controls.instance.NOTE_LEFT_P;
				case 'down': return Controls.instance.NOTE_DOWN_P;
				case 'up': return Controls.instance.NOTE_UP_P;
				case 'right': return Controls.instance.NOTE_RIGHT_P;
				default: return Controls.instance.justPressed(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 0) #end;
			}
			return false;
		});
		set('keyPressed', function(name:String = '') {
			name = name.toLowerCase();
			switch(name) {
				case 'left': return Controls.instance.NOTE_LEFT;
				case 'down': return Controls.instance.NOTE_DOWN;
				case 'up': return Controls.instance.NOTE_UP;
				case 'right': return Controls.instance.NOTE_RIGHT;
				default: return Controls.instance.pressed(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 1) #end;
			}
			return false;
		});
		set('keyReleased', function(name:String = '') {
			name = name.toLowerCase();
			switch(name) {
				case 'left': return Controls.instance.NOTE_LEFT_R;
				case 'down': return Controls.instance.NOTE_DOWN_R;
				case 'up': return Controls.instance.NOTE_UP_R;
				case 'right': return Controls.instance.NOTE_RIGHT_R;
				default: return Controls.instance.justReleased(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 2) #end;
			}
			return false;
		});

		// For adding your own callbacks
		// not very tested but should work
		#if LUA_ALLOWED
		set('createGlobalCallback', function(name:String, func:Dynamic)
		{
			for (script in PlayState.instance.luaArray)
				if(script != null && script.lua != null && !script.closed)
					Lua_helper.add_callback(script.lua, name, func);

			FunkinLua.customFunctions.set(name, func);
		});

		// this one was tested
		set('createCallback', function(name:String, func:Dynamic, ?funk:FunkinLua = null)
		{
			if(funk == null) funk = parentLua;
			
			if(funk != null) funk.addLocalCallback(name, func);
			else Iris.error('createCallback ($name): 3rd argument is null', this.interp.posInfos());
		});
		#end

		set('addHaxeLibrary', function(libName:String, ?libPackage:String = '') {
			try {
				var resolved:Dynamic = resolvePsychClass(libName, libPackage, this.isVSliceScript);
				if (resolved != null)
					set(libName, resolved);
			}
			catch (e:IrisError) {
				Iris.error(Printer.errorToString(e, false), this.interp.posInfos());
			}
		});
		#if LUA_ALLOWED
		set('parentLua', parentLua);
		#else
		set('parentLua', null);
		#end
		set('this', this);
		set('game', FlxG.state);
		set('controls', Controls.instance);

		set('buildTarget', LuaUtils.getBuildTarget());
		set('customSubstate', CustomSubstate.instance);
		set('customSubstateName', CustomSubstate.name);

		set('Function_Stop', LuaUtils.Function_Stop);
		set('Function_Continue', LuaUtils.Function_Continue);
		set('Function_StopLua', LuaUtils.Function_StopLua); //doesnt do much cuz HScript has a lower priority than Lua
		set('Function_StopHScript', LuaUtils.Function_StopHScript);
		set('Function_StopAll', LuaUtils.Function_StopAll);
	}

	#if LUA_ALLOWED
	public static function implement(funk:FunkinLua) {
		funk.addLocalCallback("runHaxeCode", function(codeToRun:String, ?varsToBring:Any = null, ?funcToRun:String = null, ?funcArgs:Array<Dynamic> = null):Dynamic {
			initHaxeModuleCode(funk, codeToRun, varsToBring);
			if (funk.hscript != null)
			{
				var retVal:IrisCall = funk.hscript.call(funcToRun, funcArgs);
				if (retVal != null)
				{
					return (LuaUtils.isLuaSupported(retVal.returnValue)) ? retVal.returnValue : null;
				}
				else if (funk.hscript.returnValue != null)
				{
					return funk.hscript.returnValue;
				}
			}
			return null;
		});
		
		funk.addLocalCallback("runHaxeFunction", function(funcToRun:String, ?funcArgs:Array<Dynamic> = null) {
			if (funk.hscript != null)
			{
				var retVal:IrisCall = funk.hscript.call(funcToRun, funcArgs);
				if (retVal != null)
				{
					return (LuaUtils.isLuaSupported(retVal.returnValue)) ? retVal.returnValue : null;
				}
			}
			else
			{
				var pos:HScriptInfos = cast {fileName: funk.scriptName, showLine: false};
				if (funk.lastCalledFunction != '') pos.funcName = funk.lastCalledFunction;
				Iris.error("runHaxeFunction: HScript has not been initialized yet! Use \"runHaxeCode\" to initialize it", pos);
			}
			return null;
		});
		// This function is unnecessary because import already exists in HScript as a native feature
		funk.addLocalCallback("addHaxeLibrary", function(libName:String, ?libPackage:String = '') {
			if (libName == null)
				libName = '';
			if (libPackage == null)
				libPackage = '';

			var c:Dynamic = resolvePsychClass(libName, libPackage);

			if (funk.hscript == null)
				initHaxeModule(funk);

			var pos:HScriptInfos = cast funk.hscript.interp.posInfos();
			pos.showLine = false;
			if (funk.lastCalledFunction != '')
				 pos.funcName = funk.lastCalledFunction;

			try {
				if (c != null)
					funk.hscript.set(libName, c);
			}
			catch (e:IrisError) {
				Iris.error(Printer.errorToString(e, false), pos);
			}
			FunkinLua.lastCalledScript = funk;
			if (FunkinLua.getBool('luaDebugMode') && FunkinLua.getBool('luaDeprecatedWarnings'))
				Iris.warn("addHaxeLibrary is deprecated! Import classes through \"import\" in HScript!", pos);
		});
	}
	#end

	static final _FALLBACK_PACKAGES:Array<String> = [
		'shaders.', 'backend.', 'objects.', 'states.', 'substates.', 'psychlua.',
		'flixel.', 'flixel.tweens.', 'flixel.util.', 'flixel.math.', 'flixel.text.', 'flixel.sound.',
		'flixel.addons.display.', 'flixel.addons.effects.',
		'openfl.filters.', 'openfl.display.', 'openfl.geom.', 'openfl.'
	];

	public static function resolvePsychClass(libName:String, ?libPackage:String = '', ?isVSlice:Bool = false):Dynamic
	{
		if (libName == null || libName.length == 0)
			return null;

		var pkg:String = (libPackage != null && libPackage.length > 0) ? (libPackage + '.') : '';
		var full:String = pkg + libName;

		if (isOnlineSandboxed() && (isOnlineBlockedClass(full) || isOnlineBlockedClass(libName)))
		{
			trace('[OnlineSandbox] Blocked HScript class resolution: $full');
			return null;
		}

		if (libName == 'FlxRuntimeShader' || full == 'flixel.addons.display.FlxRuntimeShader')
			return shaders.ErrorHandledShader.CompatRuntimeShader;

		#if (hxvlc || VIDEOS_ALLOWED)
		if (full == 'hxcodec.flixel.FlxVideoSprite') return hxcodec.flixel.FlxVideoSprite;
		if (full == 'hxcodec.flixel.FlxVideo') return hxcodec.flixel.FlxVideo;
		if (full == 'hxcodec.openfl.Video') return hxcodec.openfl.Video;
		if (full == 'hxcodec.VideoHandler') return hxcodec.VideoHandler;
		if (full == 'vlc.MP4Handler') return vlc.MP4Handler;
		#end

		switch (libName)
		{
			case 'Reflect': if (isVSlice && backend.VSliceModCompat.isActive()) return backend.VSliceModCompat.VSliceReflect;
			case 'CutsceneType': if (isVSlice && backend.VSliceModCompat.isActive()) return { STARTING: 0, ENDING: 1, MIDSONG: 2, VIDEO: 3, DIALOGUE: 4 };
			case 'CutsceneQueue': if (isVSlice && backend.VSliceModCompat.isActive()) return backend.VSliceModCompat.VSliceCutsceneQueue;
			case 'NoteSprite': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSliceNoteSprite;
			case 'SongNoteData': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSliceSongNoteData;
			case 'GRhythmUtil': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSliceGRhythmUtil;
			case 'ErrorHandledRuntimeShader': return shaders.ErrorHandledShader.ErrorHandledRuntimeShader;
			case 'CompatRuntimeShader': return shaders.ErrorHandledShader.CompatRuntimeShader;
			case 'ErrorHandledShader': return shaders.ErrorHandledShader;
			case 'ColorSwap': return shaders.ColorSwap;
			case 'WiggleEffect': return shaders.WiggleEffect;
			case 'WiggleEffectType': return shaders.WiggleEffect.WiggleEffectType;
			case 'RGBPalette': return shaders.RGBPalette;
			case 'RGBShaderReference': return shaders.RGBPalette.RGBShaderReference;
			case 'AdjustColorShader': return (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) ? backend.VSliceModCompat.VSliceAdjustColorShader : shaders.AdjustColorShader;
			case 'OverlayBlend': return backend.VSliceModCompat.VSliceOverlayBlend;
			case 'PlayerSettings': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSlicePlayerSettings;
			case 'Assets': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSliceAssets;
			case 'Subtitles': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSliceSubtitles;
			case 'SubtitlesAlignment': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return { SUBTITLES_BOTTOM: 0, SUBTITLES_TOP: 1 };
			case 'FlxTextFormat': return flixel.text.FlxText.FlxTextFormat;
			case 'FlxParticle': return flixel.effects.particles.FlxParticle;
			case 'FlxEmitter': return flixel.effects.particles.FlxEmitter;
			case 'FlxTypedEmitter': return flixel.effects.particles.FlxEmitter.FlxTypedEmitter;
			case 'PolymodHandler': if (pkg.startsWith('funkin.') || (isVSlice && backend.VSliceModCompat.isActive())) return backend.VSliceModCompat.VSlicePolymodHandler;
			case 'RainShader': return shaders.RainShader;
			case 'BlendModeEffect': return shaders.BlendModeEffect;
			case 'OverlayShader': return shaders.OverlayShader;
			case 'ShaderFilter': return openfl.filters.ShaderFilter;
			case 'BlurFilter': return openfl.filters.BlurFilter;
			case 'ColorMatrixFilter': return openfl.filters.ColorMatrixFilter;
			case 'GlowFilter': return openfl.filters.GlowFilter;
			case 'DropShadowFilter': return openfl.filters.DropShadowFilter;
			case 'FlxShader': return flixel.system.FlxAssets.FlxShader;
			case 'StageData': if (pkg == '' || pkg == 'backend.') return backend.StageData;
			case 'PsychCamera': return backend.PsychCamera;
			case 'FlxColor': return CustomFlxColor;
			case 'FlxKey': return CustomFlxKey.getProxy();
			case 'FlxAxes': return {
				X: flixel.util.FlxAxes.X,
				Y: flixel.util.FlxAxes.Y,
				XY: flixel.util.FlxAxes.XY,
				NONE: flixel.util.FlxAxes.NONE
			};
			case 'BlendMode': return {
				ADD: openfl.display.BlendMode.ADD,
				ALPHA: openfl.display.BlendMode.ALPHA,
				DARKEN: openfl.display.BlendMode.DARKEN,
				DIFFERENCE: openfl.display.BlendMode.DIFFERENCE,
				ERASE: openfl.display.BlendMode.ERASE,
				HARDLIGHT: openfl.display.BlendMode.HARDLIGHT,
				INVERT: openfl.display.BlendMode.INVERT,
				LAYER: openfl.display.BlendMode.LAYER,
				LIGHTEN: openfl.display.BlendMode.LIGHTEN,
				MULTIPLY: openfl.display.BlendMode.MULTIPLY,
				NORMAL: openfl.display.BlendMode.NORMAL,
				OVERLAY: openfl.display.BlendMode.OVERLAY,
				SCREEN: openfl.display.BlendMode.SCREEN,
				SHADER: openfl.display.BlendMode.SHADER,
				SUBTRACT: openfl.display.BlendMode.SUBTRACT
			};
			case 'BitmapData': return openfl.display.BitmapData;
			case 'ColorTransform': return openfl.geom.ColorTransform;
			case 'DropShadowShader': return backend.VSliceModCompat.VSliceDropShadowShader;
			case 'GaussianBlurShader': return backend.VSliceModCompat.VSliceGaussianBlurShader;
			case 'List': return haxe.ds.List;
			case 'FlxCameraFollowStyle': return flixel.FlxCamera.FlxCameraFollowStyle;
			case 'FlxBar': return flixel.ui.FlxBar;
			case 'FlxBarFillDirection': return flixel.ui.FlxBar.FlxBarFillDirection;
			case 'FlxTextBorderStyle': return flixel.text.FlxText.FlxTextBorderStyle;
			case 'FlxBitmapFont': return flixel.graphics.frames.FlxBitmapFont;
			case 'FlxBitmapText': return flixel.text.FlxBitmapText;
			case 'FlxCallbackPoint': return flixel.math.FlxPoint.FlxCallbackPoint;
			case 'FunkinTypeText': return flixel.addons.text.FlxTypeText;
			case 'SpectralAnalyzer': return #if funkin.vis funkin.vis.dsp.SpectralAnalyzer #else backend.VSliceModCompat.VSliceSpectralAnalyzerShim #end;
			case 'IntervalShake': return backend.VSliceModCompat.VSliceIntervalShake;
			case 'AtlasInstance': return backend.VSliceModCompat.VSliceAnimateAtlasInstance;
			case 'RenderTexture': return backend.VSliceModCompat.VSliceAnimateRenderTexture;
			case 'Timeline': return backend.VSliceModCompat.VSliceAnimateTimeline;
			case 'Layer': return backend.VSliceModCompat.VSliceAnimateLayer;
			case 'Frame': return backend.VSliceModCompat.VSliceAnimateFrame;
			case 'FlxTypedSpriteGroup': return flixel.group.FlxSpriteGroup;
			case 'FlxAtlasSprite': if (isVSlice && backend.VSliceModCompat.isActive()) return backend.VSliceModCompat.VSliceFlxAtlasSprite;
			case 'StrumlineNote': return backend.VSliceModCompat.VSliceStrumlineNote;
			case 'SongEventFieldType': return { ENUM: 'enum', FLOAT: 'float', INTEGER: 'integer', INT: 'integer', BOOL: 'bool', STRING: 'string' };
			case 'IntTools': return {
				clamp: function(v:Float, min:Float, max:Float):Int return Std.int(Math.max(min, Math.min(max, v))),
				min: function(a:Int, b:Int):Int return a < b ? a : b,
				max: function(a:Int, b:Int):Int return a > b ? a : b
			};
			case 'ABotAtlasSprite': return backend.VSliceModCompat.VSliceABotAtlasSprite;
			case 'ABotVis': return backend.VSliceModCompat.VSliceABotVis;
			case 'NeneBaseCharacter', 'NeneCharacter', 'PicoPlayerBaseCharacter', 'MultiAnimateAtlasCharacter', 'AnimateAtlasCharacter', 'MultiSparrowCharacter', 'SparrowCharacter', 'BaseCharacter':
				return objects.Character;
			case 'NeneState': return {
				DEFAULT: 0, PRE_RAISE: 1, RAISE: 2, READY: 3, LOWER: 4,
				HAIR_BLOWING: 5, HAIR_FALLING: 6, HAIR_BLOWING_RAISE: 7, HAIR_FALLING_RAISE: 8
			};
			case 'PupilState': return { LEFT: 0, RIGHT: 1 };
			case 'Lib': return openfl.Lib;
			case 'Application': return lime.app.Application;
			case 'Xml': return Xml;
			case 'Json': return {
				parse: function(text:String):Dynamic return haxe.Json.parse(text),
				stringify: function(value:Dynamic, ?replacer:Dynamic, ?space:String):String return haxe.Json.stringify(value, replacer, space)
			};
			case 'TJSON': return {
				parse: function(text:String):Dynamic return tjson.TJSON.parse(text),
				encode: function(value:Dynamic, ?style:Dynamic):String return tjson.TJSON.encode(value, style)
			};
			#if (hxvlc || VIDEOS_ALLOWED)
			case 'FlxVideoSprite': return hxvlc.flixel.FlxVideoSprite;
			case 'VideoSprite': return objects.VideoSprite;
			case 'FlxVideo': return hxcodec.flixel.FlxVideo;
			case 'VideoHandler': return hxcodec.VideoHandler;
			case 'MP4Handler': return vlc.MP4Handler;
			#end
			default:
		}

		var c:Dynamic = Type.resolveClass(full);
		if (c == null) c = Type.resolveEnum(full);
		if (c != null) return c;

		if (pkg == '' && libName.indexOf('.') < 0)
		{
			for (prefix in _FALLBACK_PACKAGES)
			{
				c = Type.resolveClass(prefix + libName);
				if (c == null) c = Type.resolveEnum(prefix + libName);
				if (c != null) return c;
			}
		}

		return null;
	}

	override function call(funcToRun:String, ?args:Array<Dynamic>):IrisCall {
		if (funcToRun == null || interp == null) return null;

		var targetMethod:Dynamic = null;
		var targetObj:Dynamic = null;

		if (stageInstance != null)
		{
			var realFunc:String = funcToRun;
			if (funcToRun == 'onUpdate') realFunc = 'update';

			if (Reflect.hasField(stageInstance, realFunc) || Reflect.field(stageInstance, realFunc) != null)
			{
				targetMethod = Reflect.field(stageInstance, realFunc);
				targetObj = stageInstance;
			}
			else if (funcToRun == 'onUpdate' && (Reflect.hasField(stageInstance, 'onUpdate') || Reflect.field(stageInstance, 'onUpdate') != null))
			{
				targetMethod = Reflect.field(stageInstance, 'onUpdate');
				targetObj = stageInstance;
			}
			else if (funcToRun == 'update' && (Reflect.hasField(stageInstance, 'update') || Reflect.field(stageInstance, 'update') != null))
			{
				targetMethod = Reflect.field(stageInstance, 'update');
				targetObj = stageInstance;
			}
			else if (funcToRun == 'onCreate' && (Reflect.hasField(stageInstance, 'onCreate') || Reflect.field(stageInstance, 'onCreate') != null))
			{
				targetMethod = Reflect.field(stageInstance, 'onCreate');
				targetObj = stageInstance;
			}
		}

		if (targetMethod == null && exists(funcToRun))
		{
			targetMethod = interp.variables.get(funcToRun);
			targetObj = null;
		}

		if (this.isVSliceScript && funcToRun == 'onSongRetry')
		{
			var rsSig:Dynamic = interp.variables.get('onRestart');
			if (rsSig != null && Reflect.hasField(rsSig, 'dispatch'))
			{
				try {
					var dispatchFn:Dynamic = Reflect.field(rsSig, 'dispatch');
					if (Reflect.isFunction(dispatchFn))
						Reflect.callMethod(rsSig, dispatchFn, [args != null && args.length > 0 ? args : [{}]]);
				} catch (_:Dynamic) {}
			}
		}

		if (targetMethod == null) return null;

		if (this.isVSliceScript && (args == null || args.length == 0))
		{
			if (funcToRun == 'onSectionHit')
				return null;
			if (funcToRun == 'onStepHit')
				args = [{ step: (states.PlayState.instance != null ? @:privateAccess states.PlayState.instance.curStep : 0), cancel: function():Void {}, stopPropagation: function():Void {} }];
			else if (funcToRun == 'onBeatHit')
				args = [{ beat: (states.PlayState.instance != null ? @:privateAccess states.PlayState.instance.curBeat : 0), cancel: function():Void {}, stopPropagation: function():Void {} }];
			else if (funcToRun == 'onDestroy' || funcToRun == 'onCreate' || funcToRun == 'onCreatePost'
				|| funcToRun == 'onSongLoaded' || funcToRun == 'onCountdownStarted' || funcToRun == 'onCountdownEnd'
				|| funcToRun == 'onPause' || funcToRun == 'onResume' || funcToRun == 'onSongStart'
				|| funcToRun == 'onCountdownStart' || funcToRun == 'onSongRetry' || funcToRun == 'onGameOver'
				|| funcToRun == 'onSongEnd' || funcToRun == 'onSubStateOpen' || funcToRun == 'onSubStateClose')
				args = [{ cancel: function():Void {}, stopPropagation: function():Void {} }];
		}

		var customCi:CustomInterp = Std.isOfType(this.interp, CustomInterp) ? cast this.interp : null;
		var prevScriptEvt:Dynamic = (customCi != null) ? customCi._activeScriptEvent : null;
		if (customCi != null)
		{
			customCi.lastNullDetail = null;
			if (args != null && args.length > 0)
				customCi._activeScriptEvent = args[0];
		}

		if (customCi != null) customCi._inManagedCall++;
		try {
			var ret = Reflect.callMethod(targetObj, targetMethod, args ?? []);
			if (customCi != null) {
				customCi._inManagedCall--;
				customCi._activeScriptEvent = prevScriptEvt;
			}
			if (this.isVSliceScript && funcToRun == 'onCreate')
			{
				var rsSig:Dynamic = interp.variables.get('onRestart');
				if (rsSig != null && Reflect.hasField(rsSig, 'dispatch'))
				{
					try {
						var dispatchFn:Dynamic = Reflect.field(rsSig, 'dispatch');
						if (Reflect.isFunction(dispatchFn))
							Reflect.callMethod(rsSig, dispatchFn, [args != null && args.length > 0 ? args : [{}]]);
					} catch (_:Dynamic) {}
				}
			}
			return {funName: funcToRun, signature: targetMethod, returnValue: ret};
		}
		catch(e:IrisError) {
			var hint:String = (customCi != null) ? customCi.buildErrorContextHint() : null;
			if (customCi != null) {
				customCi._inManagedCall--;
				customCi._activeScriptEvent = prevScriptEvt;
			}
			var pos:HScriptInfos = cast this.interp.posInfos();
			pos.funcName = funcToRun;
			#if LUA_ALLOWED
			if (parentLua != null)
			{
				pos.isLua = true;
				if (parentLua.lastCalledFunction != '') pos.funcName = parentLua.lastCalledFunction;
			}
			#end
			reportEnrichedError(this, funcToRun, Printer.errorToString(e, false), pos, hint);
		}
		catch (e:ValueException) {
			var hint:String = (customCi != null) ? customCi.buildErrorContextHint() : null;
			if (customCi != null) {
				customCi._inManagedCall--;
				customCi._activeScriptEvent = prevScriptEvt;
			}
			var pos:HScriptInfos = cast this.interp.posInfos();
			pos.funcName = funcToRun;
			#if LUA_ALLOWED
			if (parentLua != null)
			{
				pos.isLua = true;
				if (parentLua.lastCalledFunction != '') pos.funcName = parentLua.lastCalledFunction;
			}
			#end
			reportEnrichedError(this, funcToRun, Std.string(e.value != null ? e.value : e), pos, hint);
		}
		catch (e:Dynamic) {
			var hint:String = (customCi != null) ? customCi.buildErrorContextHint() : null;
			if (customCi != null) {
				customCi._inManagedCall--;
				customCi._activeScriptEvent = prevScriptEvt;
			}
			var pos:HScriptInfos = cast this.interp.posInfos();
			pos.funcName = funcToRun;
			#if LUA_ALLOWED
			if (parentLua != null)
			{
				pos.isLua = true;
				if (parentLua.lastCalledFunction != '') pos.funcName = parentLua.lastCalledFunction;
			}
			#end
			reportEnrichedError(this, funcToRun, Std.string(e), pos, hint);
		}
		return null;
	}

	override public function destroy()
	{
		if (interp != null)
		{
			if (Std.isOfType(interp, CustomInterp))
			{
				var ci:CustomInterp = cast interp;
				ci.cleanupRegisteredSignals();
				ci.parentInstance = null;
				ci.ownerScript = null;
				ci._activeScriptEvent = null;
				ci._isDestroyed = true;
			}
			try { if (interp.variables != null) interp.variables.clear(); } catch (_:Dynamic) {}
			try { @:privateAccess if (interp.locals != null) interp.locals.clear(); } catch (_:Dynamic) {}
		}
		originalSourceLines = null;
		origin = null;
		#if LUA_ALLOWED parentLua = null; #end
		super.destroy();
	}

	function set_varsToBring(values:Any) {
		if (varsToBring != null)
			for (key in Reflect.fields(varsToBring))
				if (exists(key.trim()))
					interp.variables.remove(key.trim());

		if (values != null)
		{
			for (key in Reflect.fields(values))
			{
				key = key.trim();
				set(key, Reflect.field(values, key));
			}
		}

		return varsToBring = values;
	}
}

class CustomFlxColor {
	public static var TRANSPARENT(default, null):Int = FlxColor.TRANSPARENT;
	public static var BLACK(default, null):Int = FlxColor.BLACK;
	public static var WHITE(default, null):Int = FlxColor.WHITE;
	public static var GRAY(default, null):Int = FlxColor.GRAY;

	public static var GREEN(default, null):Int = FlxColor.GREEN;
	public static var LIME(default, null):Int = FlxColor.LIME;
	public static var YELLOW(default, null):Int = FlxColor.YELLOW;
	public static var ORANGE(default, null):Int = FlxColor.ORANGE;
	public static var RED(default, null):Int = FlxColor.RED;
	public static var PURPLE(default, null):Int = FlxColor.PURPLE;
	public static var BLUE(default, null):Int = FlxColor.BLUE;
	public static var BROWN(default, null):Int = FlxColor.BROWN;
	public static var PINK(default, null):Int = FlxColor.PINK;
	public static var MAGENTA(default, null):Int = FlxColor.MAGENTA;
	public static var CYAN(default, null):Int = FlxColor.CYAN;

	public static function fromInt(Value:Int):Int 
		return cast FlxColor.fromInt(Value);

	public static function fromRGB(Red:Float, Green:Float, Blue:Float, Alpha:Float = 255):Int
		return cast FlxColor.fromRGB(Std.int(Red), Std.int(Green), Std.int(Blue), Std.int(Alpha));

	public static function fromRGBFloat(Red:Float, Green:Float, Blue:Float, Alpha:Float = 1):Int
		return cast FlxColor.fromRGBFloat(Red, Green, Blue, Alpha);

	public static inline function fromCMYK(Cyan:Float, Magenta:Float, Yellow:Float, Black:Float, Alpha:Float = 1):Int
		return cast FlxColor.fromCMYK(Cyan, Magenta, Yellow, Black, Alpha);

	public static function fromHSB(Hue:Float, Sat:Float, Brt:Float, Alpha:Float = 1):Int
		return cast FlxColor.fromHSB(Hue, Sat, Brt, Alpha);

	public static function fromHSL(Hue:Float, Sat:Float, Light:Float, Alpha:Float = 1):Int
		return cast FlxColor.fromHSL(Hue, Sat, Light, Alpha);

	public static function fromString(str:String):Int
	{
		var parsed:Null<FlxColor> = backend.CoolUtil.parseFlxColorSafe(str);
		return parsed != null ? cast parsed : 0;
	}
}

class CustomFlxKey {
	static var _proxy:Dynamic = null;
	public static function getProxy():Dynamic {
		if (_proxy != null) return _proxy;
		var obj:Dynamic = {
			NONE: cast(flixel.input.keyboard.FlxKey.NONE, Int),
			ANY: cast(flixel.input.keyboard.FlxKey.ANY, Int),
			fromStringMap: flixel.input.keyboard.FlxKey.fromStringMap,
			toStringMap: flixel.input.keyboard.FlxKey.toStringMap,
			fromString: function(s:String):Int {
				if (s == null) return cast(flixel.input.keyboard.FlxKey.NONE, Int);
				return cast(flixel.input.keyboard.FlxKey.fromString(s), Int);
			},
			toString: function(k:Dynamic):String {
				if (k == null) return 'NONE';
				var s:String = flixel.input.keyboard.FlxKey.toStringMap.get(Std.int(k));
				return s != null ? s : 'NONE';
			}
		};
		for (k => v in flixel.input.keyboard.FlxKey.fromStringMap)
			Reflect.setField(obj, k, cast(v, Int));
		_proxy = obj;
		return obj;
	}
}

@:access(states.PlayState)
class CustomInterp extends crowplexus.hscript.Interp
{
	public static var shaderUniformMap:Map<Dynamic, Map<String, Dynamic>> = new Map<Dynamic, Map<String, Dynamic>>();
	public static var destroyedBasicsMap:Map<Dynamic, Bool> = new Map<Dynamic, Bool>();
	public static var characterVarsMap:Map<Dynamic, Map<String, Dynamic>> = new Map<Dynamic, Map<String, Dynamic>>();
	static var _classFieldsCache:Map<String, Map<String, Bool>> = new Map<String, Map<String, Bool>>();

	static inline function isCoreShaderProperty(f:String):Bool
	{
		return f == 'data' || f == 'glFragmentSource' || f == 'glVertexSource'
			|| f == 'program' || f == 'glProgram' || f == 'precisionHint' || f == 'byteCode';
	}

	static function hasObjectField(o:Dynamic, f:String):Bool
	{
		if (o == null || f == null) return false;
		if (Reflect.hasField(o, f)) return true;
		var cls:Class<Dynamic> = Type.getClass(o);
		if (cls == null) return false;
		var clsName:String = Type.getClassName(cls);
		var fieldMap = _classFieldsCache.get(clsName);
		if (fieldMap == null)
		{
			fieldMap = new Map<String, Bool>();
			for (name in Type.getInstanceFields(cls))
				fieldMap.set(name, true);
			_classFieldsCache.set(clsName, fieldMap);
		}
		return fieldMap.exists(f) || fieldMap.exists('get_' + f) || fieldMap.exists('set_' + f);
	}

	public var parentInstance(default, set):Dynamic = [];
	private var _instanceFields:Array<String>;
	static inline function isProtectedStateField(id:String):Bool
	{
		return id == 'active' || id == 'exists' || id == 'alive' || id == 'priority'
			|| id == 'kill' || id == 'revive' || id == 'destroy';
	}
	inline function hasParentField(id:String):Bool
	{
		if (parentInstance == null || _instanceFields == null) return false;
		if (isVSliceInterp && Std.isOfType(parentInstance, flixel.FlxState) && isProtectedStateField(id))
			return false;
		return (_instanceFields.contains(id) || _instanceFields.contains('get_' + id) || _instanceFields.contains('set_' + id));
	}
	function set_parentInstance(inst:Dynamic):Dynamic
	{
		parentInstance = inst;
		if(parentInstance == null)
		{
			_instanceFields = [];
			return inst;
		}
		_instanceFields = Type.getInstanceFields(Type.getClass(inst));
		return inst;
	}

	public var ownerScript:HScript = null;
	public var isVSliceInterp:Bool = false;
	public var scriptFilePath:String = '';
	var _resolvingGetter:Map<String, Bool> = new Map<String, Bool>();
	var _resolvingSetter:Map<String, Bool> = new Map<String, Bool>();
	var _blockDepth:Int = 0;
	var _sawGen:Int = 0;
	var _sawPendingTimers:Array<Int> = [];
	var _sawDodgedMap:Map<Int, Bool> = new Map<Int, Bool>();
	var _sawAttackStartMs:Float = 0.0;
	var _sawTargetHitMs:Float = 0.0;
	var _sawIntervalMs:Float = 250.0;
	var _inGoodHit:Bool = false;
	public var _activeScriptEvent:Dynamic = null;
	var _registeredSignals:Array<{sig:Dynamic, fn:Dynamic}> = null;

	static function isGlobalFlxGSignal(o:Dynamic):Bool
	{
		if (o == null || flixel.FlxG.signals == null) return false;
		var s = flixel.FlxG.signals;
		return o == s.preUpdate || o == s.postUpdate || o == s.preDraw || o == s.postDraw
			|| o == s.preStateSwitch || o == s.postStateSwitch || o == s.preStateCreate
			|| o == s.gameResized || o == s.preGameReset || o == s.postGameReset
			|| o == s.preGameStart || o == s.postGameStart || o == s.focusGained || o == s.focusLost;
	}

	public function cleanupRegisteredSignals()
	{
		if (_registeredSignals == null) return;
		var list = _registeredSignals;
		_registeredSignals = null;
		for (entry in list)
		{
			if (entry == null || entry.sig == null || entry.fn == null) continue;
			try
			{
				if (Reflect.hasField(entry.sig, 'remove') || Reflect.isFunction(Reflect.getProperty(entry.sig, 'remove')))
					Reflect.callMethod(entry.sig, Reflect.getProperty(entry.sig, 'remove'), [entry.fn]);
			}
			catch (_:Dynamic) {}
		}
	}

	inline function isSawModuleScript():Bool
	{
		return isVSliceInterp && ownerScript != null && ownerScript.scriptedIds != null
			&& ownerScript.scriptedIds.contains('SawbladeAndDodgeModule');
	}

	inline function isSawEventScript():Bool
	{
		return isVSliceInterp && ownerScript != null && ownerScript.scriptedIds != null
			&& ownerScript.scriptedIds.contains('sawKB');
	}

	public function onSawExecuteAttack(intervalSec:Float)
	{
		if (states.PlayState.instance != null && states.PlayState.instance.health <= 0)
			return;
		_sawGen++;
		_sawPendingTimers.push(_sawGen);
		_sawDodgedMap.set(_sawGen, false);
		_sawIntervalMs = (!Math.isNaN(intervalSec) && intervalSec > 0.0) ? intervalSec * 1000.0 : 250.0;
		_sawAttackStartMs = backend.Conductor.songPosition;
		_sawTargetHitMs = _sawAttackStartMs + _sawIntervalMs;
		variables.set('canDie', true);
		variables.set('bfCanDodge', true);
		variables.set('bfDodging', false);
		if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
			states.PlayState.instance.variables.set('_vslice_mayPauseGame', false);
	}

	static function toSafeBitInt(v:Dynamic):Int
	{
		if (v == null) return 0;
		if (Std.isOfType(v, Bool)) return (v == true) ? 1 : 0;
		if (Std.isOfType(v, Int)) return cast v;
		if (Std.isOfType(v, Float))
		{
			var f:Float = cast v;
			if (!Math.isFinite(f)) return 0;
			var t:Float = (f >= 0.0) ? Math.floor(f) : Math.ceil(f);
			var m:Float = t % 4294967296.0;
			if (m >= 2147483648.0) m -= 4294967296.0;
			else if (m < -2147483648.0) m += 4294967296.0;
			return Std.int(m);
		}
		var s:String = Std.string(v).trim();
		if (s.startsWith('#')) s = '0x' + s.substr(1);
		var p = Std.parseInt(s);
		return p != null ? p : 0;
	}

	function initSafeBitOps()
	{
		if (binops == null) return;
		binops.set('&', function(e1, e2) return toSafeBitInt(expr(e1)) & toSafeBitInt(expr(e2)));
		binops.set('|', function(e1, e2) return toSafeBitInt(expr(e1)) | toSafeBitInt(expr(e2)));
		binops.set('^', function(e1, e2) return toSafeBitInt(expr(e1)) ^ toSafeBitInt(expr(e2)));
		binops.set('<<', function(e1, e2) return toSafeBitInt(expr(e1)) << toSafeBitInt(expr(e2)));
		binops.set('>>', function(e1, e2) return toSafeBitInt(expr(e1)) >> toSafeBitInt(expr(e2)));
		binops.set('>>>', function(e1, e2) return toSafeBitInt(expr(e1)) >>> toSafeBitInt(expr(e2)));
	}

	public function new()
	{
		super();
		initSafeBitOps();
	}

	public var _inManagedCall:Int = 0;
	public var _isDestroyed:Bool = false;

	override function execute(expr:crowplexus.hscript.Expr):Dynamic {
		_blockDepth = 0;
		_inManagedCall++;
		try {
			var r = super.execute(expr);
			_inManagedCall--;
			return r;
		} catch (e:Dynamic) {
			_inManagedCall--;
			throw e;
		}
	}

	override function exprReturn(e:crowplexus.hscript.Expr):Dynamic {
		if (_isDestroyed)
			return null;
		if (_inManagedCall > 0 || _exprDepth > 0)
			return super.exprReturn(e);

		// guard asynchronous/external callbacks
		// so uncaught HScript errors never crash the entire game
		try {
			return super.exprReturn(e);
		} catch (err:IrisError) {
			var pos:HScriptInfos = cast this.posInfos();
			HScript.reportEnrichedError(ownerScript, 'asyncCallback', Printer.errorToString(err, false), pos, buildErrorContextHint(), ownerScript != null && ownerScript.isVSliceScript);
			return null;
		} catch (err:ValueException) {
			var pos:HScriptInfos = cast this.posInfos();
			HScript.reportEnrichedError(ownerScript, 'asyncCallback', Std.string(err.value != null ? err.value : err), pos, buildErrorContextHint(), ownerScript != null && ownerScript.isVSliceScript);
			return null;
		} catch (err:Dynamic) {
			var pos:HScriptInfos = cast this.posInfos();
			HScript.reportEnrichedError(ownerScript, 'asyncCallback', Std.string(err), pos, buildErrorContextHint(), ownerScript != null && ownerScript.isVSliceScript);
			return null;
		}
	}

	var _exprDepth:Int = 0;
	static inline final MAX_EXPR_DEPTH:Int = 1500;

	override function expr(e:crowplexus.hscript.Expr):Dynamic {
		if (_exprDepth >= MAX_EXPR_DEPTH) return null;
		_exprDepth++;
		try {
			var r = exprInner(e);
			_exprDepth--;
			return r;
		} catch (err:Dynamic) {
			_exprDepth--;
			throw err;
		}
	}

	function exprInner(e:crowplexus.hscript.Expr):Dynamic {
		if (e != null) {
			switch (crowplexus.hscript.Tools.expr(e)) {
				case EImport(path, asIdent):
					if (path == 'haxe.Json' || path == 'tjson.TJSON') {
						var alias:String = (asIdent != null && asIdent.length > 0) ? asIdent : (path == 'haxe.Json' ? 'Json' : 'TJSON');
						var obj:Dynamic = HScript.resolvePsychClass(path == 'haxe.Json' ? 'Json' : 'TJSON');
						if (obj != null) {
							imports.set(alias, obj);
							variables.set(alias, obj);
							return null;
						}
					}
				default:
			}
		}
		if (e != null) {
			switch (crowplexus.hscript.Tools.expr(e)) {
				case ECall(fnExpr, params):
					switch (crowplexus.hscript.Tools.expr(fnExpr)) {
						case EField(objExpr, f, isOpt):
							if (isOpt)
							{
								var obj = expr(objExpr);
								if (obj == null)
									return null;
								var args = new Array();
								for (p in params)
									args.push(expr(p));
								return fcall(obj, f, args);
							}
							if (f == 'setFloat' || f == 'setFloatArray' || f == 'setInt' || f == 'setIntArray'
								|| f == 'setBool' || f == 'setBoolArray' || f == 'setSampler2D')
							{
								var args = new Array();
								for (p in params)
									args.push(expr(p));
								var obj = expr(objExpr);
								if (obj == null)
									return null;
								return fcall(obj, f, args);
							}
						default:
					}
				default:
			}
		}
		if (e != null) {
			switch (crowplexus.hscript.Tools.expr(e)) {
				case EArray(arrExpr, idxExpr):
					var psCheck = states.PlayState.instance;
					var doMk:Bool = (!isVSliceInterp && psCheck != null && psCheck.isPortedMultikey && psCheck.getStrumKeyCount() != 4);
					if (isVSliceInterp || doMk)
					{
						var arrVal:Dynamic = expr(arrExpr);
						if (isVSliceInterp && Std.isOfType(arrVal, backend.VSliceModCompat.VSliceModOptionsStore))
						{
							var kVal:Dynamic = expr(idxExpr);
							return cast(arrVal, backend.VSliceModCompat.VSliceModOptionsStore).get(kVal != null ? Std.string(kVal) : null);
						}
						var idxVal:Dynamic = expr(idxExpr);
						if (arrVal == null) return null;
						if (doMk && Std.isOfType(idxVal, Int))
						{
							var kcMk:Int = psCheck.getStrumKeyCount();
							var rawIdx:Int = cast idxVal;
							if (psCheck.opponentStrums != null && arrVal == psCheck.opponentStrums.members && rawIdx >= 0 && rawIdx < 4)
							{
								var effOpp:Int = (psCheck._activeLuaHitLane >= 0 && !psCheck._activeLuaHitIsPlayer && rawIdx == psCheck._activeLuaHitDir4 && psCheck._activeLuaHitLane < psCheck.opponentStrums.members.length)
									? psCheck._activeLuaHitLane
									: backend.ManiaUtil.getPortedPrimaryLane(kcMk, rawIdx);
								return psCheck.opponentStrums.members[effOpp];
							}
							if (psCheck.playerStrums != null && arrVal == psCheck.playerStrums.members && rawIdx >= 0 && rawIdx < 4)
							{
								var effPlr:Int = (psCheck._activeLuaHitLane >= 0 && psCheck._activeLuaHitIsPlayer && rawIdx == psCheck._activeLuaHitDir4 && psCheck._activeLuaHitLane < psCheck.playerStrums.members.length)
									? psCheck._activeLuaHitLane
									: backend.ManiaUtil.getPortedPrimaryLane(kcMk, rawIdx);
								return psCheck.playerStrums.members[effPlr];
							}
							if (psCheck.strumLineNotes != null && arrVal == psCheck.strumLineNotes.members && rawIdx >= 0 && rawIdx < 8)
							{
								var wantsPlr = (rawIdx >= 4);
								var d4Idx:Int = rawIdx % 4;
								var grpMk = wantsPlr ? psCheck.playerStrums : psCheck.opponentStrums;
								if (grpMk != null)
								{
									var effSl:Int = (psCheck._activeLuaHitLane >= 0 && wantsPlr == psCheck._activeLuaHitIsPlayer && d4Idx == psCheck._activeLuaHitDir4 && psCheck._activeLuaHitLane < grpMk.members.length)
										? psCheck._activeLuaHitLane
										: backend.ManiaUtil.getPortedPrimaryLane(kcMk, d4Idx);
									return grpMk.members[effSl];
								}
							}
						}
						if (Std.isOfType(arrVal, haxe.Constraints.IMap))
							return cast(arrVal, haxe.Constraints.IMap<Dynamic, Dynamic>).get(idxVal);
						return arrVal[idxVal];
					}
				default:
			}
		}
		if (isVSliceInterp && e != null) {
			switch (crowplexus.hscript.Tools.expr(e)) {
				case EBlock(stmts):
					_blockDepth++;
					var hoistOldLen:Int = declared.length;
					if (depth > 0 && stmts != null)
					{
						for (st in stmts)
						{
							if (st == null) continue;
							switch (crowplexus.hscript.Tools.expr(st))
							{
								case EVar(vname, _, _, _):
									if (vname != null && !locals.exists(vname) && !variables.exists(vname))
									{
										declared.push({n: vname, old: null});
										locals.set(vname, {r: null, const: false});
									}
								default:
							}
						}
					}
					try {
						var res = super.expr(e);
						restore(hoistOldLen);
						_blockDepth--;
						return res;
					} catch (err:Dynamic) {
						restore(hoistOldLen);
						_blockDepth--;
						throw err;
					}
				case EFunction(params, fexpr, name, _):
					var capturedLocals = duplicate(locals);
					var me = this;
					var hasOpt = false;
					var minParams = 0;
					for (p in params)
					{
						if (p.opt == true || p.value != null)
							hasOpt = true;
						else
							minParams++;
					}
					var fn = function(args:Array<Dynamic>):Dynamic {
						var callArgs:Array<Dynamic> = (args != null) ? args : [];
						if (callArgs.length < minParams)
						{
							var str = "Invalid number of parameters. Got " + callArgs.length + ", required " + minParams;
							if (name != null)
								str += " for function '" + name + "'";
							error(ECustom(str));
						}
						var old = me.locals;
						var oldDepth = me.depth;
						var oldDecl:Int = me.declared.length;
						me.depth++;
						me.locals = me.duplicate(capturedLocals);
						inline function bindArgsAndRun():Dynamic
						{
							if (hasOpt || callArgs.length != params.length)
							{
								var extraParams:Int = callArgs.length - minParams;
								var pos = 0;
								for (i in 0...params.length)
								{
									var p = params[i];
									var isOpt:Bool = (p.opt == true || p.value != null);
									var val:Dynamic = null;
									if (isOpt)
									{
										if (extraParams > 0)
										{
											val = callArgs[pos++];
											extraParams--;
										}
										if (val == null && p.value != null)
											val = me.expr(p.value);
									}
									else
									{
										val = callArgs[pos++];
									}
									me.locals.set(p.name, {r: val, const: false});
								}
							}
							else
							{
								for (i in 0...params.length)
									me.locals.set(params[i].name, {r: callArgs[i], const: false});
							}
							return me.exprReturn(fexpr);
						}
						var r:Dynamic = null;
						try {
							r = bindArgsAndRun();
						} catch (err:Dynamic) {
							restore(oldDecl);
							me.locals = old;
							me.depth = oldDepth;
							#if neko
							neko.Lib.rethrow(err);
							#else
							throw err;
							#end
						}
						restore(oldDecl);
						me.locals = old;
						me.depth = oldDepth;
						return r;
					};
					var wrapped = Reflect.makeVarArgs(fn);
					if (name != null)
					{
						if (depth == 0)
							variables.set(name, wrapped);
						else
						{
							declared.push({n: name, old: locals.get(name)});
							var ref:crowplexus.hscript.Interp.LocalVar = {r: wrapped, const: false};
							locals.set(name, ref);
							capturedLocals.set(name, ref);
						}
					}
					return wrapped;
				case ECall(fnExpr, _):
					if (isSawModuleScript())
					{
						switch (crowplexus.hscript.Tools.expr(fnExpr))
						{
							case EIdent('checkHitTiming'):
								var ae:Dynamic = variables.get('activeEvent');
								var useHt:Float = _sawTargetHitMs;
								var useHw = 160.0;
								if (Std.isOfType(ae, psychlua.HScript))
								{
									var evHs:psychlua.HScript = cast ae;
									var htRaw:Dynamic = evHs.exists('hitTime') ? evHs.get('hitTime') : null;
									var hwRaw:Dynamic = evHs.exists('hitWindow') ? evHs.get('hitWindow') : null;
									if (htRaw != null && (Std.isOfType(htRaw, Float) || Std.isOfType(htRaw, Int)))
										useHt = cast htRaw;
									if (hwRaw != null && (Std.isOfType(hwRaw, Float) || Std.isOfType(hwRaw, Int)))
										useHw = cast hwRaw;
								}
								if (_sawTargetHitMs > 0.0 && Math.abs(useHt - _sawTargetHitMs) > useHw + 20.0)
								{
									if (backend.Conductor.songPosition >= _sawAttackStartMs - 40.0
										&& backend.Conductor.songPosition <= _sawTargetHitMs + useHw + 60.0)
										useHt = _sawTargetHitMs;
								}
								var songPos:Float = backend.Conductor.songPosition;
								var ready = (variables.get('eventReady') == true);
								var preGrace:Float = ready ? Math.max(useHw + 40.0, _sawIntervalMs + 45.0) : useHw;
								var postGrace:Float = ready ? (useHw + 65.0) : useHw;
								var curDodged = (_sawDodgedMap.exists(_sawGen) && _sawDodgedMap.get(_sawGen) == true);
								if (ae != null && !curDodged && songPos >= useHt - preGrace && songPos <= useHt + postGrace)
								{
									_sawDodgedMap.set(_sawGen, true);
									variables.set('canDie', false);
									variables.set('dodged', true);
									var goodFn:Dynamic = variables.get('onGoodHit');
									if (Reflect.isFunction(goodFn))
									{
										_inGoodHit = true;
										try { Reflect.callMethod(null, goodFn, []); } catch (err:Dynamic) { _inGoodHit = false; throw err; }
										_inGoodHit = false;
									}
								}
								return null;
							case EIdent('onBadHit'):
								var timerGen:Int = (_sawPendingTimers.length > 0) ? _sawPendingTimers[0] : _sawGen;
								var timerDodged = (_sawDodgedMap.exists(timerGen) && _sawDodgedMap.get(timerGen) == true);
								if (timerDodged)
									return null;
								if (_sawPendingTimers.length > 1)
								{
									variables.set('canDie', true);
									var badFn:Dynamic = variables.get('onBadHit');
									if (Reflect.isFunction(badFn))
										Reflect.callMethod(null, badFn, []);
									if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
										states.PlayState.instance.variables.set('_vslice_mayPauseGame', false);
									variables.set('canDie', true);
									return null;
								}
							case EIdent('resetState'):
								_sawGen = 0;
								_sawPendingTimers = [];
								_sawDodgedMap.clear();
								_sawAttackStartMs = 0.0;
								_sawTargetHitMs = 0.0;
							default:
						}
					}
				case EVar(n, t, v, _):
					if (depth == 0 && _blockDepth <= 1) {
						#if hscriptPos
						curExpr = e;
						#end
						var val:Dynamic = (v == null) ? null : expr(v);
						if (v == null && t != null) {
							switch (t) {
								case CTPath(tp):
									if (tp != null) {
										switch (tp.name) {
											case 'Float' | 'Single': val = 0.0;
											case 'Int' | 'UInt': val = 0;
											case 'Bool': val = false;
											default:
										}
									}
								default:
							}
						}
						variables.set(n, val);
						return null;
					}
				default:
			}
		}
		return super.expr(e);
	}

	override function assign(e1:crowplexus.hscript.Expr, e2:crowplexus.hscript.Expr):Dynamic {
		switch (crowplexus.hscript.Tools.expr(e1)) {
			case EIdent(id):
				if (isSawModuleScript() && id == 'eventReady')
				{
					var v:Dynamic = expr(e2);
					if (v == false)
					{
						// Pop one finished attack timer if one was queued; keep eventReady while newer attacks remain active
						if (_sawPendingTimers.length > 0 && _sawTargetHitMs > 0.0
							&& backend.Conductor.songPosition >= _sawAttackStartMs)
						{
							_sawPendingTimers.shift();
							if (_sawPendingTimers.length > 0)
								return variables.get('eventReady');
							variables.set(id, v);
							return v;
						}
						if (variables.get('canDie') == true)
						{
							var ae:Dynamic = variables.get('activeEvent');
							var hw = 160.0;
							var ht:Null<Float> = (_sawTargetHitMs > 0.0) ? _sawTargetHitMs : null;
							if (Std.isOfType(ae, psychlua.HScript))
							{
								var evHs:psychlua.HScript = cast ae;
								var evHt:Dynamic = evHs.exists('hitTime') ? evHs.get('hitTime') : null;
								var evHw:Dynamic = evHs.exists('hitWindow') ? evHs.get('hitWindow') : null;
								if (evHw != null && (Std.isOfType(evHw, Float) || Std.isOfType(evHw, Int)))
									hw = cast evHw;
								if (evHt != null && (Std.isOfType(evHt, Float) || Std.isOfType(evHt, Int)))
								{
									var fEvHt:Float = cast evHt;
									ht = (ht != null && ht > fEvHt) ? ht : fEvHt;
								}
							}
							if (ht != null && backend.Conductor.songPosition <= ht + hw)
								return variables.get('eventReady');
						}
					}
					variables.set(id, v);
					if (isVSliceInterp && ownerScript != null && id == 'active')
						ownerScript.active = (v != false && v != null);
					else if (isVSliceInterp && ownerScript != null && id == 'priority' && Std.isOfType(v, Int))
						ownerScript.priority = cast v;
					return v;
				}
				if (isSawEventScript() && id == 'hitTime')
				{
					var v:Dynamic = expr(e2);
					if (v != null && (Std.isOfType(v, Float) || Std.isOfType(v, Int)))
					{
						var fv:Float = cast v;
						var iv:Dynamic = variables.get('interval');
						var dataRef:Dynamic = locals.exists('data') ? locals.get('data').r : (variables.exists('data') ? variables.get('data') : null);
						var dt:Float = (dataRef != null && Reflect.field(dataRef, 'time') != null) ? cast Reflect.field(dataRef, 'time') : 0.0;
						if (iv != null && (Std.isOfType(iv, Float) || Std.isOfType(iv, Int)))
						{
							var fiv:Float = cast iv;
							if (fiv > 0.0 && fiv < 5.0 && dt > 0.0 && fv >= dt && fv < dt + 20.0)
								fv = dt + (fv - dt) * 1000.0;
						}
						variables.set(id, fv);
						return fv;
					}
					variables.set(id, v);
					if (isVSliceInterp && ownerScript != null && id == 'active')
						ownerScript.active = (v != false && v != null);
					else if (isVSliceInterp && ownerScript != null && id == 'priority' && Std.isOfType(v, Int))
						ownerScript.priority = cast v;
					return v;
				}
				if (isVSliceInterp && !locals.exists(id) && variables.exists('set_' + id) && !_resolvingSetter.exists(id)) {
					var setter = variables.get('set_' + id);
					if (Reflect.isFunction(setter)) {
						var v:Dynamic = expr(e2);
						_resolvingSetter.set(id, true);
						try {
							var res:Dynamic = Reflect.callMethod(null, setter, [v]);
							_resolvingSetter.remove(id);
							return (res != null) ? res : (variables.exists(id) ? variables.get(id) : v);
						} catch (e:Dynamic) {
							_resolvingSetter.remove(id);
							throw e;
						}
					}
				}
				var l = locals.get(id);
				if (l == null && !variables.exists(id)) {
					if (hasParentField(id)) {
						var v = expr(e2);
						try { Reflect.setProperty(parentInstance, id, v); } catch (_:Dynamic) {}
						return v;
					}
					if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null) {
						@:privateAccess
						for (otherHs in states.PlayState.instance.hscriptArray) {
							if (otherHs != null && otherHs.isVSliceScript && otherHs.interp != null && otherHs.interp != this && otherHs.interp.variables.exists(id)) {
								var v = expr(e2);
								otherHs.interp.variables.set(id, v);
								return v;
							}
						}
					}
				}
			case EArray(arrExpr, idxExpr):
				if (isVSliceInterp && states.PlayState.instance != null && states.PlayState.instance.strumLineNotes != null)
				{
					switch (crowplexus.hscript.Tools.expr(arrExpr))
					{
						case EField(_, fname, _) if (fname == 'members'):
							var arrVal:Dynamic = expr(arrExpr);
							var ps = states.PlayState.instance;
							if (arrVal != null && ((ps.opponentStrums != null && arrVal == ps.opponentStrums.members) || (ps.playerStrums != null && arrVal == ps.playerStrums.members)))
							{
								var idxVal:Dynamic = expr(idxExpr);
								var newVal:Dynamic = expr(e2);
								if (Std.isOfType(idxVal, Int))
								{
									var idx:Int = cast idxVal;
									var oldVal:Dynamic = (idx >= 0 && idx < arrVal.length) ? arrVal[idx] : null;
									arrVal[idx] = newVal;
									if (oldVal != null && oldVal != newVal && Std.isOfType(newVal, objects.StrumNote))
									{
										var slMembers = ps.strumLineNotes.members;
										var slIdx = slMembers.indexOf(cast oldVal);
										if (slIdx >= 0)
											slMembers[slIdx] = cast newVal;
									}
									return newVal;
								}
								return newVal;
							}
							var idxFallback:Dynamic = expr(idxExpr);
							var valFallback:Dynamic = expr(e2);
							if (arrVal != null)
							{
								if (Std.isOfType(arrVal, haxe.Constraints.IMap))
									cast(arrVal, haxe.Constraints.IMap<Dynamic, Dynamic>).set(idxFallback, valFallback);
								else
									arrVal[idxFallback] = valFallback;
							}
							return valFallback;
						default:
					}
				}
			default:
		}
		return super.assign(e1, e2);
	}

	override function evalAssignOp(op, fop, e1:crowplexus.hscript.Expr, e2:crowplexus.hscript.Expr):Dynamic {
		switch (crowplexus.hscript.Tools.expr(e1)) {
			case EIdent(id):
				if (isVSliceInterp && !locals.exists(id) && variables.exists('set_' + id) && !_resolvingSetter.exists(id)) {
					var setter = variables.get('set_' + id);
					if (Reflect.isFunction(setter)) {
						var v:Dynamic = fop(expr(e1), expr(e2));
						_resolvingSetter.set(id, true);
						try {
							var res:Dynamic = Reflect.callMethod(null, setter, [v]);
							_resolvingSetter.remove(id);
							return (res != null) ? res : (variables.exists(id) ? variables.get(id) : v);
						} catch (e:Dynamic) {
							_resolvingSetter.remove(id);
							throw e;
						}
					}
				}
				var l = locals.get(id);
				if (l == null && !variables.exists(id)) {
					if (hasParentField(id)) {
						var v = fop(expr(e1), expr(e2));
						try { Reflect.setProperty(parentInstance, id, v); } catch (_:Dynamic) {}
						return v;
					}
					if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null) {
						@:privateAccess
						for (otherHs in states.PlayState.instance.hscriptArray) {
							if (otherHs != null && otherHs.isVSliceScript && otherHs.interp != null && otherHs.interp != this && otherHs.interp.variables.exists(id)) {
								var v = fop(otherHs.interp.variables.get(id), expr(e2));
								otherHs.interp.variables.set(id, v);
								return v;
							}
						}
					}
				}
			default:
		}
		return super.evalAssignOp(op, fop, e1, e2);
	}

	override function increment(e:crowplexus.hscript.Expr, prefix:Bool, delta:Int):Dynamic {
		#if hscriptPos
		curExpr = e;
		var rawExpr = e.e;
		#else
		var rawExpr = e;
		#end
		switch (rawExpr) {
			case EIdent(id):
				var l = locals.get(id);
				var v:Dynamic = null;
				var useParent = false;
				var crossHs:HScript = null;
				if (l != null) {
					v = l.r;
				} else if (variables.exists(id)) {
					v = variables.get(id);
				} else if (hasParentField(id)) {
					v = resolve(id);
					useParent = true;
				} else if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null) {
					@:privateAccess
					for (otherHs in states.PlayState.instance.hscriptArray) {
						if (otherHs != null && otherHs.isVSliceScript && otherHs.interp != null && otherHs.interp != this && otherHs.interp.variables.exists(id)) {
							v = otherHs.interp.variables.get(id);
							crossHs = otherHs;
							break;
						}
					}
					if (crossHs == null) v = resolve(id);
				} else {
					v = resolve(id);
				}
				var next:Dynamic = v + delta;
				if (l != null) {
					if (l.const != true)
						l.r = next;
					else
						error(ECustom("Cannot reassign final, for constant expression -> " + id));
				} else if (useParent) {
					try { Reflect.setProperty(parentInstance, id, next); } catch (_:Dynamic) {}
				} else if (crossHs != null) {
					@:privateAccess crossHs.interp.variables.set(id, next);
				} else {
					setVar(id, next);
				}
				return prefix ? next : v;
			default:
				return super.increment(e, prefix, delta);
		}
	}

	static inline final MAX_WHILE_ITERS:Int = 250000;

	override function whileLoop(econd:crowplexus.hscript.Expr, e:crowplexus.hscript.Expr) {
		var old = declared.length;
		var iters = 0;
		while (expr(econd) == true) {
			if (++iters > MAX_WHILE_ITERS) {
				var pi = posInfos();
				trace('[HScript] Aborted runaway while loop (${pi.fileName}:${pi.lineNumber}) after $MAX_WHILE_ITERS iterations');
				break;
			}
			try {
				expr(e);
			} catch (err:Dynamic) {
				switch (Type.typeof(err)) {
					case TEnum(_):
						var ec:String = Type.enumConstructor(err);
						if (ec == 'SContinue') continue;
						if (ec == 'SBreak') break;
						throw err;
					default:
						throw err;
				}
			}
		}
		restore(old);
	}

	override function doWhileLoop(econd:crowplexus.hscript.Expr, e:crowplexus.hscript.Expr) {
		var old = declared.length;
		var iters = 0;
		do {
			if (++iters > MAX_WHILE_ITERS) {
				var pi = posInfos();
				trace('[HScript] Aborted runaway do-while loop (${pi.fileName}:${pi.lineNumber}) after $MAX_WHILE_ITERS iterations');
				break;
			}
			try {
				expr(e);
			} catch (err:Dynamic) {
				switch (Type.typeof(err)) {
					case TEnum(_):
						var ec:String = Type.enumConstructor(err);
						if (ec == 'SContinue') {}
						else if (ec == 'SBreak') break;
						else throw err;
					default:
						throw err;
				}
			}
		} while (expr(econd) == true);
		restore(old);
	}

	public var lastNullDetail:String = null;

	public function buildErrorContextHint():String
	{
		var exprStr:String = null;
		#if hscriptPos
		if (curExpr != null)
		{
			try { exprStr = Printer.toString(curExpr); } catch (_:Dynamic) {}
		}
		#end
		if (lastNullDetail != null && lastNullDetail.length > 0)
		{
			if (exprStr != null && exprStr.length > 0 && lastNullDetail.indexOf(exprStr) < 0)
			{
				var clipped:String = (exprStr.length > 72) ? (exprStr.substr(0, 69) + '...') : exprStr;
				return lastNullDetail + ' in `' + clipped + '`';
			}
			return lastNullDetail;
		}
		if (exprStr != null && exprStr.length > 0)
		{
			var clipped:String = (exprStr.length > 90) ? (exprStr.substr(0, 87) + '...') : exprStr;
			return 'expr: `' + clipped + '`';
		}
		return null;
	}

	function recordNullAccess(kind:String, field:String)
	{
		var exprStr:String = null;
		#if hscriptPos
		if (curExpr != null)
		{
			try { exprStr = Printer.toString(curExpr); } catch (_:Dynamic) {}
		}
		#end
		if (exprStr != null && exprStr.length > 72)
			exprStr = exprStr.substr(0, 69) + '...';
		lastNullDetail = (exprStr != null && exprStr.length > 0)
			? ('null receiver while ' + kind + " '." + field + "' in `" + exprStr + '`')
			: ('null receiver while ' + kind + " '." + field + "'");
	}

	override function get(o:Dynamic, f:String):Dynamic {
		if (o == null)
		{
			recordNullAccess('reading', f);
			return null;
		}

		// Psych 1.0.4 / multikey HScript compatibility: allow reading ClientPrefs.data.keyBinds / gamepadBinds
		if (o == ClientPrefs.data)
		{
			if (f == 'keyBinds') return ClientPrefs.keyBinds;
			if (f == 'gamepadBinds') return ClientPrefs.gamepadBinds;
			if (f == 'comboStacking' && states.PlayState.instance != null && states.PlayState.instance._songComboStackingOverride != null)
				return states.PlayState.instance._songComboStackingOverride;
		}

		// hxcpp Reflect.field(String, 'fromCharCode') returns null; expose static helper directly
		if (o == String && f == 'fromCharCode')
			return function(code:Int):String return String.fromCharCode(code);

		if (isVSliceInterp && f == 'isDownscroll') return ClientPrefs.data.downScroll;

		if (!isVSliceInterp && f == 'noteData' && states.PlayState.instance != null && states.PlayState.instance.isPortedMultikey && Std.isOfType(o, objects.Note))
		{
			var kcMk:Int = states.PlayState.instance.getStrumKeyCount();
			if (kcMk != 4)
			{
				var nObj:objects.Note = cast o;
				var rawLane = Std.int(Math.abs(nObj.noteData));
				var d4:Int = backend.ManiaUtil.getPortedDir4ForLane(kcMk, rawLane);
				states.PlayState.instance._activeLuaHitDir4 = d4;
				states.PlayState.instance._activeLuaHitLane = rawLane;
				states.PlayState.instance._activeLuaHitIsPlayer = nObj.mustPress;
				return d4;
			}
		}

		// Total Online anti-death protection for ALL HScript scripts (Psych & V-Slice):
		// scripts checking !game.practiceMode before triggering custom mechanic GameOvers will never kill players in online
		if (f == 'practiceMode' && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch()
			&& (o == states.PlayState.instance || Std.isOfType(o, states.PlayState)))
			return true;

		if (isVSliceInterp && backend.VSliceModCompat.isActive())
		{
			if (f == 'cameraZoom' && o != null && Reflect.hasField(o, '__vsliceStageData'))
				return states.PlayState.instance != null ? states.PlayState.instance.vsliceStageBaseZoom : Reflect.field(o, 'cameraZoom');
			if (o == flixel.FlxG && f == 'onMobile')
				return #if mobile true #else false #end;

			if (Std.isOfType(o, flixel.FlxBasic))
			{
				if (f == 'camera') return cast(o, flixel.FlxBasic).camera;
				if (f == 'cameras') return cast(o, flixel.FlxBasic).cameras;
			}

			if (f == 'superClass' && ownerScript != null)
				return ownerScript;

			if (f == 'screenCenter' && Std.isOfType(o, backend.VSliceModCompat.VSliceSprite))
			{
				var vsSpr:backend.VSliceModCompat.VSliceSprite = cast o;
				return function(?axes:flixel.util.FlxAxes):flixel.FlxSprite {
					return vsSpr.vsliceScreenCenter(axes);
				};
			}

			if (f == 'animation' && Std.isOfType(o, backend.VSliceModCompat.VSliceSprite))
			{
				var vsSpr:backend.VSliceModCompat.VSliceSprite = cast o;
				if (vsSpr.vsliceAnimProxy != null)
					return vsSpr.vsliceAnimProxy;
			}

			if (Std.isOfType(o, flixel.animation.FlxAnimationController)
				&& !Std.isOfType(o, backend.animation.PsychAnimationController)
				&& (f == 'onFrameChange' || f == 'onFinish'))
			{
				var ac:flixel.animation.FlxAnimationController = cast o;
				if (f == 'onFrameChange')
				{
					var frameListeners:Array<Dynamic> = [];
					var frameOnce:Array<Dynamic> = [];
					var prevCb = ac.callback;
					var hookFrame = function():Void {
						ac.callback = function(name:String, frameNumber:Int, frameIndex:Int):Void {
							if (prevCb != null) prevCb(name, frameNumber, frameIndex);
							for (cb in frameListeners.copy())
								try { Reflect.callMethod(null, cb, [name, frameNumber, frameIndex]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
							if (frameOnce.length > 0)
							{
								var once = frameOnce.copy();
								frameOnce.resize(0);
								for (cb in once)
									try { Reflect.callMethod(null, cb, [name, frameNumber, frameIndex]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
							}
						};
					};
					return {
						add: function(fn:Dynamic):Void {
							if (fn != null && !frameListeners.contains(fn)) frameListeners.push(fn);
							hookFrame();
						},
						addOnce: function(fn:Dynamic):Void {
							if (fn != null && !frameOnce.contains(fn)) frameOnce.push(fn);
							hookFrame();
						},
						remove: function(fn:Dynamic):Void {
							frameListeners.remove(fn);
							frameOnce.remove(fn);
						},
						dispatch: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void {
							for (cb in frameListeners.copy())
								try { Reflect.callMethod(null, cb, [a, b, c]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
						}
					};
				}
				else
				{
					var finishListeners:Array<Dynamic> = [];
					var finishOnce:Array<Dynamic> = [];
					var prevFin = ac.finishCallback;
					var hookFin = function():Void {
						ac.finishCallback = function(name:String):Void {
							if (prevFin != null) prevFin(name);
							for (cb in finishListeners.copy())
								try { Reflect.callMethod(null, cb, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
							if (finishOnce.length > 0)
							{
								var once = finishOnce.copy();
								finishOnce.resize(0);
								for (cb in once)
									try { Reflect.callMethod(null, cb, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
							}
						};
					};
					return {
						add: function(fn:Dynamic):Void {
							if (fn != null && !finishListeners.contains(fn)) finishListeners.push(fn);
							hookFin();
						},
						addOnce: function(fn:Dynamic):Void {
							if (fn != null && !finishOnce.contains(fn)) finishOnce.push(fn);
							hookFin();
						},
						remove: function(fn:Dynamic):Void {
							finishListeners.remove(fn);
							finishOnce.remove(fn);
						},
						dispatch: function(?name:Dynamic):Void {
							for (cb in finishListeners.copy())
								try { Reflect.callMethod(null, cb, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {} }
						}
					};
				}
			}

			if (Std.isOfType(o, flxanimate.animate.FlxAnim) && f == 'onFrameChange')
			{
				var fa:flxanimate.animate.FlxAnim = cast o;
				var listeners:Array<{fn:Dynamic, wrap:Int->Void}> = [];
				return {
					add: function(fn:Dynamic):Void {
						if (fn == null) return;
						for (entry in listeners)
							if (Reflect.compareMethods(entry.fn, fn)) return;
						var wrap:Int->Void = function(fr:Int):Void {
							var animName:String = (fa.curSymbol != null) ? fa.curSymbol.name : '';
							try { Reflect.callMethod(null, fn, [animName, fr, fr]); } catch (_:Dynamic) {}
						};
						listeners.push({fn: fn, wrap: wrap});
						fa.onFrame.add(wrap);
					},
					addOnce: function(fn:Dynamic):Void {
						if (fn == null) return;
						var wrap:Int->Void = null;
						wrap = function(fr:Int):Void {
							fa.onFrame.remove(wrap);
							var animName:String = (fa.curSymbol != null) ? fa.curSymbol.name : '';
							try { Reflect.callMethod(null, fn, [animName, fr, fr]); } catch (_:Dynamic) {}
						};
						fa.onFrame.add(wrap);
					},
					remove: function(fn:Dynamic):Void {
						if (fn == null) return;
						var i:Int = listeners.length - 1;
						while (i >= 0)
						{
							if (Reflect.compareMethods(listeners[i].fn, fn))
							{
								fa.onFrame.remove(listeners[i].wrap);
								listeners.splice(i, 1);
							}
							i--;
						}
					}
				};
			}

			if (Std.isOfType(o, psychlua.HScript))
			{
				var hs:psychlua.HScript = cast o;
				if (f == 'id') return hs.id;
				if (f == 'songName') return hs.songName;
				if (f == 'variation') return (backend.VSliceModCompat.activeSongVariation != null && backend.VSliceModCompat.activeSongVariation.length > 0) ? backend.VSliceModCompat.activeSongVariation : 'default';
				if (f == 'difficulty') { var cd = backend.Difficulty.getString(false); return (cd != null && cd.length > 0) ? cd : 'normal'; }
				if (f == 'difficulties') return backend.VSliceModCompat.getActiveSongDifficultiesProxy();
				if (f == 'scriptCall') return hs.scriptCall;
				if (f == 'scriptGet') return hs.scriptGet;
				if (f == 'scriptSet') return hs.scriptSet;
				if (f == 'scriptExists' || f == 'scriptHas') return hs.exists;
				if (f == '_data' && !hs.exists('_data'))
				{
					var fpLow:String = (hs.filePath != null) ? hs.filePath.toLowerCase() : '';
					if (fpLow.contains('/characters/'))
					{
						var stem:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(hs.filePath));
						return backend.VSliceModCompat.getRawCharacterData(stem);
					}
					return getVSliceStageDataProxy();
				}
				if (hs.exists(f)) {
					var hv = hs.get(f);
					if (hv == null && hs.exists('get_' + f)) {
						var hg = hs.get('get_' + f);
						if (Reflect.isFunction(hg))
							return Reflect.callMethod(null, hg, []);
					}
					return hv;
				}
				if (hs.exists('get_' + f)) {
					var hg = hs.get('get_' + f);
					if (Reflect.isFunction(hg))
						return Reflect.callMethod(null, hg, []);
				}
			}

			if (o == backend.Conductor && f == 'instance')
				return backend.VSliceModCompat.getConductorProxy();

			if (Std.isOfType(o, states.PlayState) || o == states.PlayState.instance)
			{
				if (f == 'initialized') return states.PlayState.instance != null;
				if (f == 'debugUnbindCameraZoom') return false;
				if (f == 'shouldSubstatePause') return states.PlayState.instance != null ? states.PlayState.instance.paused : false;
				if (f == 'isChartingMode') return states.PlayState.chartingMode;
				if (f == 'pauseButton') return null;
				if (f == 'isMinimalMode') return false;
				if (f == 'isBotPlayMode') return states.PlayState.instance != null ? states.PlayState.instance.cpuControlled : false;
				if (f == 'cameraFollowPoint') return states.PlayState.instance != null ? states.PlayState.instance.camFollow : null;
				if (f == 'currentCameraZoom') return flixel.FlxG.camera != null ? flixel.FlxG.camera.zoom : 1.0;
				if (f == 'noteStyle') return backend.VSliceModCompat.activeNoteStyle;
				if (f == 'startTimestamp') return 0.0;
				if (f == 'regenNoteData') return function(?startTs:Dynamic):Void {};
				if (f == 'refresh') return function():Void {
					if (states.PlayState.instance != null)
						backend.VSliceModCompat.applyStageZOrder(states.PlayState.instance);
				};
				if (f == 'other') return states.PlayState.instance != null ? states.PlayState.instance.camOther : null;
				if (f == 'hud' || f == 'camHUD') return states.PlayState.instance != null ? states.PlayState.instance.camHUD : null;
				if (f == 'game' || f == 'camGame') return states.PlayState.instance != null ? states.PlayState.instance.camGame : null;
				if (f == 'healthBarBG') return (states.PlayState.instance != null && states.PlayState.instance.healthBar != null) ? states.PlayState.instance.healthBar.bg : null;
				if (f == 'scoreText') return states.PlayState.instance != null ? states.PlayState.instance.scoreTxt : null;
				if (f == 'remove') return function(obj:Dynamic, ?splice:Bool = false):Dynamic {
					var ps = states.PlayState.instance;
					if (ps == null || obj == null) return null;
					if (Std.isOfType(obj, backend.VSliceModCompat.VSliceStageProxy) || !Std.isOfType(obj, flixel.FlxBasic))
						return obj;
					var res:Dynamic = null;
					try { res = ps.remove(cast obj, splice == true); } catch (_:Dynamic) {}
					if (Std.isOfType(obj, flixel.FlxSprite))
					{
						var spr:flixel.FlxSprite = cast obj;
						var wasInHudGroup = false;
						if (ps.uiGroup != null && ps.uiGroup.members != null && ps.uiGroup.members.contains(spr))
						{
							wasInHudGroup = true;
							try { res = ps.uiGroup.remove(spr, splice == true); } catch (_:Dynamic) {}
						}
						if (ps.noteGroup != null && ps.noteGroup.members != null && ps.noteGroup.members.contains(spr))
						{
							wasInHudGroup = true;
							try { res = ps.noteGroup.remove(spr, splice == true); } catch (_:Dynamic) {}
						}
						if (ps.comboGroup != null && ps.comboGroup.members != null && ps.comboGroup.members.contains(spr))
						{
							wasInHudGroup = true;
							try { res = ps.comboGroup.remove(spr, splice == true); } catch (_:Dynamic) {}
						}
						@:privateAccess if (wasInHudGroup && ps.camHUD != null && (spr._cameras == null || spr._cameras.length == 0 || spr._cameras == flixel.FlxCamera._defaultCameras))
							spr.cameras = [ps.camHUD];
					}
					return res;
				};
				if (f == 'resetCamera') return function(?resetZoom:Bool = true, ?cancelTweens:Bool = true, ?snap:Bool = true):Void {
					var ps = states.PlayState.instance;
					if (ps == null) return;
					if (cancelTweens == true)
					{
						if (ps.vsliceCamFollowTween != null)
						{
							try { ps.vsliceCamFollowTween.cancel(); } catch (_:Dynamic) {}
							ps.vsliceCamFollowTween = null;
						}
						if (ps.camFollow != null)
							try { flixel.tweens.FlxTween.cancelTweensOf(ps.camFollow); } catch (_:Dynamic) {}
					}
					if (ps.camFollow != null && ps.camGame != null)
					{
						ps.camGame.follow(ps.camFollow, LOCKON, ps.cameraSpeed * 0.04);
						if (ps.paused) ps.camGame.followLerp = 0;
					}
					if (resetZoom == true && ps.camGame != null)
					{
						ps.camGame.zoom = ps.defaultCamZoom;
					}
					if (snap == true && ps.camFollow != null && ps.camGame != null)
					{
						ps.camGame.snapToTarget();
					}
				};
				if (f == 'songEvents') return (backend.VSliceModCompat.activeChartEvents != null) ? backend.VSliceModCompat.activeChartEvents : [];
				if (f == 'conductorInUse') return backend.VSliceModCompat.VSliceConductorProxy.instance;
				if (f == 'startingSong') return states.PlayState.instance != null ? states.PlayState.instance.startingSong : false;
				if (f == 'isChartingMode') return states.PlayState.chartingMode;
				if (f == 'isGameOverState') return states.PlayState.instance != null ? states.PlayState.instance.isDead : false;
				if (f == 'refresh') return function():Void {};
				if (f == 'applyScore') return function(?score:Dynamic, ?rating:Dynamic, ?healthChange:Dynamic, ?isComboBreak:Dynamic):Void {
					var ps = states.PlayState.instance;
					if (ps == null) return;
					var sc:Int = (score != null && (Std.isOfType(score, Int) || Std.isOfType(score, Float))) ? Std.int(score) : 0;
					var hc:Float = (healthChange != null && (Std.isOfType(healthChange, Int) || Std.isOfType(healthChange, Float))) ? Std.parseFloat(Std.string(healthChange)) : 0.0;
					if (sc != 0) ps.songScore += sc;
					if (hc != 0.0) ps.health += hc;
					var rLow:String = (rating != null) ? Std.string(rating).toLowerCase().trim() : '';
					var ratingMod:Float = 1.0;
					if (rLow.length > 0 && ps.ratingsData != null)
					{
						var matchKey:String = (rLow == 'marv' || rLow == 'marvelous') ? 'sick' : rLow;
						var foundRating = false;
						for (rd in ps.ratingsData)
						{
							if (rd != null && rd.name != null && rd.name.toLowerCase() == matchKey)
							{
								ratingMod = rd.ratingMod;
								rd.hits++;
								foundRating = true;
								break;
							}
						}
						if (!foundRating)
						{
							ratingMod = switch (matchKey) {
								case 'sick': 1.0;
								case 'good': 0.67;
								case 'bad': 0.34;
								case 'shit' | 'miss': 0.0;
								default: (isComboBreak == true ? 0.0 : 1.0);
							};
						}
					}
					else if (isComboBreak == true)
					{
						ratingMod = 0.0;
					}
					ps.totalPlayed++;
					ps.totalNotesHit += ratingMod;
					if (isComboBreak == true)
					{
						@:privateAccess ps.combo = 0;
						ps.songMisses++;
					}
					else
					{
						@:privateAccess ps.combo++;
						ps.songHits++;
					}
					ps.RecalculateRating(isComboBreak == true);
				};
				if (f == 'hudCameraZoomIntensity') return states.PlayState.instance != null ? states.PlayState.instance.hudCameraZoomIntensity : 0.03;
				if (f == 'defaultHUDCameraZoom') return states.PlayState.instance != null ? states.PlayState.instance.defaultHUDCameraZoom : 1.0;
				if (f == 'cameraBopMultiplier') return states.PlayState.instance != null ? states.PlayState.instance.cameraBopMultiplier : 1.0;
				if (f == 'cameraBopIntensity') return states.PlayState.instance != null ? states.PlayState.instance.cameraBopIntensity : 1.015;
				if (f == 'cameraZoomRate') return states.PlayState.instance != null ? states.PlayState.instance.cameraZoomRate : 4.0;
				if (f == 'cameraZoomRateOffset') return states.PlayState.instance != null ? states.PlayState.instance.cameraZoomRateOffset : 0.0;
				if (f == 'camSubtitles') return states.PlayState.instance != null ? (states.PlayState.instance.camOther != null ? states.PlayState.instance.camOther : states.PlayState.instance.camHUD) : null;
				if (f == 'subtitles') return backend.VSliceModCompat.getSubtitlesProxy(states.PlayState.instance);
				if (f == 'isGamePaused') return states.PlayState.instance != null ? states.PlayState.instance.paused : false;
				if (f == 'isPracticeMode') return states.PlayState.instance != null ? (states.PlayState.instance.practiceMode || states.PlayState.instance.isOnlineMatch()) : false;
				if (f == 'deathCounter') return states.PlayState.deathCounter;
				if (f == 'isPlayerDying')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						return states.PlayState.instance.variables.exists('_vslice_isPlayerDying') ? states.PlayState.instance.variables.get('_vslice_isPlayerDying') : false;
					return false;
				}
				if (f == 'musicPausedBySubState')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						return states.PlayState.instance.variables.exists('_vslice_musicPausedBySubState') ? states.PlayState.instance.variables.get('_vslice_musicPausedBySubState') : false;
					return false;
				}
				if (f == 'cameraTweensPausedBySubState') return { add: function(?t:Dynamic):Void {} };
				if (f == 'scrollSpeedTweens') return [];
				if (f == 'cameraFollowTween') return states.PlayState.instance != null ? states.PlayState.instance.vsliceCamFollowTween : null;
				if (f == 'cameraZoomTween') return null;
				if (f == 'camCutscene') return states.PlayState.instance != null ? (states.PlayState.instance.camCutscene != null ? states.PlayState.instance.camCutscene : states.PlayState.instance.camOther) : null;
				if (f == 'cancelScrollSpeedTweens') return function():Void {};
				if (f == 'currentInstrumental') return '';
				if (f == 'currentDifficulty') return backend.Difficulty.getString(false) ?? 'normal';
				if (f == 'isInCountdown')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						return states.PlayState.instance.variables.exists('_vslice_isInCountdown') ? states.PlayState.instance.variables.get('_vslice_isInCountdown') : false;
					return false;
				}
				if (f == 'cutscenePlayer') return backend.VSliceModCompat.VSliceCutscenePlayer.instance;
				if (f == 'isInCutscene')
					return states.PlayState.instance != null ? states.PlayState.instance.inCutscene : false;
				if (f == 'currentChart')
				{
					var sName:String = (states.PlayState.SONG != null && states.PlayState.SONG.song != null)
						? backend.VSliceModCompat.getActiveSongId(states.PlayState.SONG.song) : '';
					var stName:String = backend.VSliceModCompat.getActiveRawStageId(states.PlayState.curStage);
					if ((stName == null || stName.length == 0) && states.PlayState.SONG != null && states.PlayState.SONG.stage != null)
						stName = states.PlayState.SONG.stage;
					var nStyle:String = (backend.VSliceModCompat.activeNoteStyle != null && backend.VSliceModCompat.activeNoteStyle.length > 0)
						? backend.VSliceModCompat.activeNoteStyle : 'funkin';
					var rawMeta:Dynamic = backend.VSliceModCompat.activeSongMeta;
					var sArtist:String = (rawMeta != null && Reflect.hasField(rawMeta, 'artist') && Reflect.field(rawMeta, 'artist') != null)
						? Std.string(Reflect.field(rawMeta, 'artist')) : '';
					var sCharter:String = (rawMeta != null && Reflect.hasField(rawMeta, 'charter') && Reflect.field(rawMeta, 'charter') != null)
						? Std.string(Reflect.field(rawMeta, 'charter')) : '';
					var sAlbum:String = (rawMeta != null && Reflect.hasField(rawMeta, 'playData') && Reflect.field(rawMeta, 'playData') != null
						&& Reflect.hasField(Reflect.field(rawMeta, 'playData'), 'album') && Reflect.field(Reflect.field(rawMeta, 'playData'), 'album') != null)
						? Std.string(Reflect.field(Reflect.field(rawMeta, 'playData'), 'album')) : '';
					return {
						songName: sName,
						songArtist: sArtist,
						charter: sCharter,
						album: sAlbum,
						stage: stName,
						characters: {
							player: (states.PlayState.SONG != null && states.PlayState.SONG.player1 != null) ? states.PlayState.SONG.player1 : '',
							girlfriend: (states.PlayState.SONG != null && states.PlayState.SONG.gfVersion != null) ? states.PlayState.SONG.gfVersion : '',
							opponent: (states.PlayState.SONG != null && states.PlayState.SONG.player2 != null) ? states.PlayState.SONG.player2 : ''
						},
						noteStyle: nStyle,
						notes: [],
						events: (backend.VSliceModCompat.activeChartEvents != null) ? backend.VSliceModCompat.activeChartEvents : [],
						scrollSpeed: states.PlayState.SONG != null ? states.PlayState.SONG.speed : 1.0
					};
				}
				if (f == 'currentSong')
				{
					if (states.PlayState.instance != null)
					{
						var curHs = states.PlayState.instance.currentSong;
						if (Std.isOfType(curHs, psychlua.HScript))
							return curHs;
					}
					var songId:String = states.PlayState.SONG != null ? backend.VSliceModCompat.getActiveSongId(states.PlayState.SONG.song) : '';
					var curVar:String = (backend.VSliceModCompat.activeSongVariation != null && backend.VSliceModCompat.activeSongVariation.length > 0) ? backend.VSliceModCompat.activeSongVariation : 'default';
					var curDiff:String = backend.Difficulty.getString(false);
					if (curDiff == null || curDiff.length == 0) curDiff = 'normal';
					return {
						id: songId,
						songName: (states.PlayState.SONG != null && states.PlayState.SONG.song != null) ? states.PlayState.SONG.song : songId,
						variation: curVar,
						difficulty: curDiff,
						difficulties: backend.VSliceModCompat.getActiveSongDifficultiesProxy(),
						scriptCall: function(?fn:String, ?a:Array<Dynamic>):Dynamic return null,
						scriptExists: function(?fn:String):Bool return false,
						scriptHas: function(?fn:String):Bool return false
					};
				}
				if (f == 'startSong') return function():Void {
					if (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch()) @:privateAccess states.PlayState.instance.startSong();
				};
				if (f == 'startConversation') return function(convId:String):Void {
					backend.VSliceModCompat.startConversation(convId);
				};
				if (f == 'currentStage')
				{
					// Return a stage proxy backed by the PlayState's stage variables
					var ps = states.PlayState.instance;
					if (ps == null) return null;
					return backend.VSliceModCompat.getStageProxy(backend.VSliceModCompat.activeRawStageId != null ? backend.VSliceModCompat.activeRawStageId : states.PlayState.curStage);
				}
				if (f == 'mayPauseGame')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null && states.PlayState.instance.variables.exists('_vslice_mayPauseGame'))
						return states.PlayState.instance.variables.get('_vslice_mayPauseGame') == true;
					return true;
				}
				if (f == 'popUpScore') return function(?rating:Dynamic, ?combo:Dynamic):Void {
					var ps = states.PlayState.instance;
					if (ps != null && rating != null)
					{
						var rStr = Std.string(rating);
						var cVal:Null<Int> = (combo != null && (Std.isOfType(combo, Int) || Std.isOfType(combo, Float))) ? Std.int(combo) : null;
						ps.spawnVSliceStylePopUp(rStr, cVal);
					}
				};
				if (f == 'comboPopUps' && states.PlayState.instance != null && states.PlayState.instance.comboGroup != null)
					return states.PlayState.instance.comboGroup;
				if (f == 'stageZoom') return states.PlayState.instance != null ? states.PlayState.instance.vsliceStageBaseZoom : 1.0;
				if (f == 'variation' || f == 'currentVariation')
				{
					var vCompat:String = backend.VSliceModCompat.activeSongVariation;
					if (vCompat != null && vCompat.length > 0 && vCompat != 'default')
						return vCompat;
					var diff:String = backend.Difficulty.getString(false);
					var low:String = diff != null ? diff.toLowerCase() : '';
					if (low == 'erect' || low == 'nightmare') return 'erect';
					if (low.indexOf('pico') >= 0) return 'pico';
					return 'default';
				}
				if (f == 'tweenCameraZoom') return function(zoom:Float, ?duration:Float = 0, ?directMode:Bool = false, ?ease:Dynamic):Void {
					var ps = states.PlayState.instance;
					if (ps == null) return;
					if (ps.vsliceCamZoomTween != null)
					{
						ps.vsliceCamZoomTween.cancel();
						ps.vsliceCamZoomTween = null;
					}
					var targetZoom:Float = (directMode == true) ? zoom : (ps.vsliceStageBaseZoom * zoom);
					var rate:Float = ps.playbackRate > 0 ? ps.playbackRate : 1.0;
					var dur:Float = (duration != null ? duration : 0.0) / rate;
					if (dur <= 0.0)
					{
						ps.defaultCamZoom = targetZoom;
						ps.vsliceZoomLastBase = targetZoom;
						ps.vsliceZoomHelper.val = targetZoom;
						if (flixel.FlxG.camera != null) flixel.FlxG.camera.zoom = targetZoom;
					}
					else
					{
						ps.vsliceZoomLastBase = ps.defaultCamZoom;
						ps.vsliceZoomHelper.val = ps.defaultCamZoom;
						var opts:Dynamic = {
							onUpdate: function(_) {
								var camZ:Float = flixel.FlxG.camera != null ? flixel.FlxG.camera.zoom : ps.vsliceZoomLastBase;
								var bopDelta = Math.max(0.0, camZ - ps.vsliceZoomLastBase);
								ps.vsliceZoomLastBase = ps.vsliceZoomHelper.val;
								ps.defaultCamZoom = ps.vsliceZoomHelper.val;
								if (flixel.FlxG.camera != null)
									flixel.FlxG.camera.zoom = ps.vsliceZoomHelper.val + bopDelta;
							},
							onComplete: function(_) {
								ps.vsliceCamZoomTween = null;
								ps.defaultCamZoom = targetZoom;
								ps.vsliceZoomLastBase = targetZoom;
							}
						};
						if (ease != null) opts.ease = ease;
						ps.vsliceCamZoomTween = flixel.tweens.FlxTween.tween(ps.vsliceZoomHelper, {val: targetZoom}, dur, opts);
					}
				};
				if (f == 'tweenCameraToPosition') return function(tx:Float, ty:Float, ?duration:Float = 0, ?ease:Dynamic):Void {
					var ps = states.PlayState.instance;
					if (ps == null || ps.camFollow == null) return;
					if (ps.vsliceCamFollowTween != null)
					{
						ps.vsliceCamFollowTween.cancel();
						ps.vsliceCamFollowTween = null;
					}
					flixel.tweens.FlxTween.cancelTweensOf(ps.camFollow);
					ps.isCameraOnForcedPos = true;
					var rate:Float = ps.playbackRate > 0 ? ps.playbackRate : 1.0;
					var dur:Float = (duration != null ? duration : 0.0) / rate;
					ps.camFollow.setPosition(tx, ty);
					if (flixel.FlxG.camera == null) return;
					if (dur <= 0.0)
					{
						flixel.FlxG.camera.target = ps.camFollow;
						flixel.FlxG.camera.snapToTarget();
					}
					else
					{
						flixel.FlxG.camera.target = null;
						var destX = tx - flixel.FlxG.camera.width * 0.5;
						var destY = ty - flixel.FlxG.camera.height * 0.5;
						var opts:Dynamic = {
							onComplete: function(_) {
								ps.vsliceCamFollowTween = null;
								if (!ps.isDead && flixel.FlxG.camera != null)
									flixel.FlxG.camera.target = ps.camFollow;
							}
						};
						if (ease != null) opts.ease = ease;
						ps.vsliceCamFollowTween = flixel.tweens.FlxTween.tween(flixel.FlxG.camera.scroll, {x: destX, y: destY}, dur, opts);
					}
				};
				if (f == 'tweenCameraToFollowPoint') return function(?duration:Float = 0, ?ease:Dynamic):Void {
					var ps = states.PlayState.instance;
					if (ps == null || ps.camFollow == null) return;
					if (ps.vsliceCamFollowTween != null)
					{
						ps.vsliceCamFollowTween.cancel();
						ps.vsliceCamFollowTween = null;
					}
					flixel.tweens.FlxTween.cancelTweensOf(ps.camFollow);
					ps.isCameraOnForcedPos = true;
					var rate:Float = ps.playbackRate > 0 ? ps.playbackRate : 1.0;
					var dur:Float = (duration != null ? duration : 0.0) / rate;
					var tx:Float = ps.camFollow.x;
					var ty:Float = ps.camFollow.y;
					if (flixel.FlxG.camera == null) return;
					if (dur <= 0.0)
					{
						flixel.FlxG.camera.target = ps.camFollow;
						flixel.FlxG.camera.snapToTarget();
					}
					else
					{
						flixel.FlxG.camera.target = null;
						var destX = tx - flixel.FlxG.camera.width * 0.5;
						var destY = ty - flixel.FlxG.camera.height * 0.5;
						var opts:Dynamic = {
							onComplete: function(_) {
								ps.vsliceCamFollowTween = null;
								if (!ps.isDead && flixel.FlxG.camera != null)
									flixel.FlxG.camera.target = ps.camFollow;
							}
						};
						if (ease != null) opts.ease = ease;
						ps.vsliceCamFollowTween = flixel.tweens.FlxTween.tween(flixel.FlxG.camera.scroll, {x: destX, y: destY}, dur, opts);
					}
				};
			}

			if (Std.isOfType(o, Array))
			{
				var arr:Array<Dynamic> = cast o;
				if (f == 'copy') return function() return arr.copy();
				if (f == 'contains') return function(item:Dynamic):Bool return arr.contains(item);
				if (f == 'remove') return function(item:Dynamic):Bool return arr.remove(item);
				if (f == 'indexOf') return function(item:Dynamic, ?fromIndex:Int = 0):Int {
					var idx:Int = arr.indexOf(item, fromIndex);
					if (idx < 0 && states.PlayState.instance != null && arr == states.PlayState.instance.members)
					{
						var ps = states.PlayState.instance;
						if (item == ps.opponentStrums || item == ps.playerStrums)
							return arr.indexOf(ps.noteGroup, fromIndex);
					}
					return idx;
				};
				if (f == 'slice') return function(pos:Int, ?end:Int):Array<Dynamic> return arr.slice(pos, end);
			}

			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'offsets')
				return states.PlayState.instance.comboPopUps.offsets;

			if (o == flixel.FlxG.cameras && f == 'defaults' && !hasObjectField(o, f))
				return @:privateAccess flixel.FlxG.cameras.defaults;
			if (o == flixel.FlxG.cameras && f == 'contains' && !hasObjectField(o, f))
			{
				return function(cam:flixel.FlxCamera):Bool {
					return flixel.FlxG.cameras.list != null && flixel.FlxG.cameras.list.contains(cam);
				};
			}
			if (o == flixel.FlxG.cameras && f == 'insert' && !hasObjectField(o, f))
			{
				return function(cam:flixel.FlxCamera, index:Int, ?defaultDrawTarget:Bool = true):flixel.FlxCamera {
					if (cam == null) return null;
					var list = flixel.FlxG.cameras.list;
					if (list == null || !list.contains(cam))
						flixel.FlxG.cameras.add(cam, defaultDrawTarget == true);
					if (list != null)
					{
						var curIdx:Int = list.indexOf(cam);
						var targetIdx:Int = index;
						var ps = states.PlayState.instance;
						// keep mod overlay cameras BELOW camFairNotes (online fair lock) and mobile/pause overlays
						if (ps != null && ps.camFairNotes != null)
						{
							var fairIdx:Int = list.indexOf(ps.camFairNotes);
							if (fairIdx >= 0 && targetIdx >= fairIdx) targetIdx = fairIdx;
						}
						if (targetIdx < 0) targetIdx = 0;
						if (targetIdx >= list.length) targetIdx = list.length - 1;
						if (curIdx >= 0 && curIdx != targetIdx)
						{
							list.splice(curIdx, 1);
							if (targetIdx > list.length) targetIdx = list.length;
							list.insert(targetIdx, cam);
							try
							{
								if (flixel.FlxG.game != null && cam.flashSprite != null && flixel.FlxG.game.contains(cam.flashSprite))
								{
									var baseIdx:Int = (list.length > 0 && list[0] != null && list[0].flashSprite != null && flixel.FlxG.game.contains(list[0].flashSprite))
										? flixel.FlxG.game.getChildIndex(list[0].flashSprite) : 0;
									for (ci in 0...list.length)
									{
										var c = list[ci];
										if (c != null && c.flashSprite != null && flixel.FlxG.game.contains(c.flashSprite))
										{
											c.ID = ci;
											var wantChildIdx = Std.int(Math.min(flixel.FlxG.game.numChildren - 1, baseIdx + ci));
											flixel.FlxG.game.setChildIndex(c.flashSprite, wantChildIdx);
										}
									}
								}
							}
							catch (_:Dynamic) {}
						}
					}
					return cam;
				};
			}

			if (Std.isOfType(o, objects.Note))
			{
				var n:objects.Note = cast o;
				if (f == 'direction') return Std.int(Math.abs(n.noteData)) % 4;
				if (f == 'holdNoteSprite') return n.vsliceTrail;
				if (f == 'kind') return (n.noteType != null) ? n.noteType : '';
				if (f == 'noteData') return backend.VSliceModCompat.getOrMakeVSliceNoteData(n);
				if (f == 'yOffset') return n.offsetY;
				if (f == 'handledMiss') return (n.tooLate || n.wasGoodHit);
				if (f == 'params') return (n.extraData != null && n.extraData.exists('_vsliceParams')) ? n.extraData.get('_vsliceParams') : [];
				if (f == 'getParam') return function(name:String):Dynamic return backend.VSliceModCompat.getVSliceNoteParam(n, name);
				if (f == 'scoreable') return (n.extraData != null && n.extraData.exists('_vsliceScoreable')) ? (n.extraData.get('_vsliceScoreable') == true) : !n.ignoreNote;
			}

			if (Std.isOfType(o, objects.VSliceSustainTrail))
			{
				var tr:objects.VSliceSustainTrail = cast o;
				if (f == 'noteData')
				{
					if (tr.parentNote != null)
						return backend.VSliceModCompat.getOrMakeVSliceNoteData(tr.parentNote);
					return {
						data: tr.noteDirection,
						kind: '',
						time: tr.strumTime,
						length: tr.fullSustainLength,
						getDirection: function(?keyCount:Int = 4):Int return tr.noteDirection,
						getMustHitNote: function(?keyCount:Int = 4):Bool return tr.mustPress,
						getStrumlineIndex: function(?keyCount:Int = 4):Int return tr.mustPress ? 0 : 1
					};
				}
				if (f == 'direction') return tr.noteDirection;
			}

			if (Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup))
			{
				if (f == 'strumlineNotes')
				{
					if (states.PlayState.instance != null && (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
					{
						var isPlrSn:Bool = (o == states.PlayState.instance.playerStrums);
						var snKey:String = isPlrSn ? '_vslice_playerStrumNotesProxy' : '_vslice_oppStrumNotesProxy';
						var snp:Dynamic = states.PlayState.instance.variables.get(snKey);
						if (snp == null)
						{
							snp = new backend.VSliceModCompat.VSliceStrumlineNotesProxy(isPlrSn);
							states.PlayState.instance.variables.set(snKey, snp);
						}
						return snp;
					}
					return o;
				}
				if (f == 'members' && isVSliceInterp && states.PlayState.instance != null
					&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
				{
					var isPlrLayer:Bool = (o == states.PlayState.instance.playerStrums);
					var lKey:String = isPlrLayer ? '_vslice_playerStrumLayers' : '_vslice_oppStrumLayers';
					var layers:Dynamic = states.PlayState.instance.variables.get(lKey);
					if (layers == null)
					{
						layers = backend.VSliceModCompat.VSliceStrumlineLayerProxy.buildLayers(isPlrLayer);
						states.PlayState.instance.variables.set(lKey, layers);
					}
					return layers;
				}
				if (f == 'holdNotes' && states.PlayState.instance != null)
				{
					if (o == states.PlayState.instance.playerStrums)
					{
						var hp:Dynamic = states.PlayState.instance.variables.get('_vslice_playerHoldProxy');
						if (hp == null)
						{
							hp = new backend.VSliceModCompat.VSliceHoldNotesProxy(true);
							states.PlayState.instance.variables.set('_vslice_playerHoldProxy', hp);
						}
						return hp;
					}
					if (o == states.PlayState.instance.opponentStrums)
					{
						var hp:Dynamic = states.PlayState.instance.variables.get('_vslice_oppHoldProxy');
						if (hp == null)
						{
							hp = new backend.VSliceModCompat.VSliceHoldNotesProxy(false);
							states.PlayState.instance.variables.set('_vslice_oppHoldProxy', hp);
						}
						return hp;
					}
				}
				if (f == 'notes' && states.PlayState.instance != null)
				{
					if (o == states.PlayState.instance.playerStrums)
					{
						var p:Dynamic = states.PlayState.instance.variables.get('_vslice_playerNotesProxy');
						if (p == null)
						{
							p = new backend.VSliceModCompat.VSliceStrumNotesProxy(true);
							states.PlayState.instance.variables.set('_vslice_playerNotesProxy', p);
						}
						return p;
					}
					if (o == states.PlayState.instance.opponentStrums)
					{
						var p:Dynamic = states.PlayState.instance.variables.get('_vslice_oppNotesProxy');
						if (p == null)
						{
							p = new backend.VSliceModCompat.VSliceStrumNotesProxy(false);
							states.PlayState.instance.variables.set('_vslice_oppNotesProxy', p);
						}
						return p;
					}
				}
				if (f == 'scrollSpeed')
				{
					var psSpd = states.PlayState.instance;
					if (psSpd == null) return 1.0;
					if (o == psSpd.opponentStrums) return psSpd.getSideSongSpeed(false);
					if (o == psSpd.playerStrums) return psSpd.getSideSongSpeed(true);
					return psSpd.songSpeed;
				}
				if (f == 'isPlayer' && states.PlayState.instance != null)
				{
					if (o == states.PlayState.instance.opponentStrums) return false;
					if (o == states.PlayState.instance.playerStrums) return !states.PlayState.instance.cpuControlled;
				}
				if (f == 'alpha')
				{
					var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
					for (m in grp.members)
					{
						if (m != null)
						{
							try
							{
								var ma:Dynamic = Reflect.getProperty(m, 'alpha');
								if (ma != null) return ma;
							}
							catch (_:Dynamic) {}
						}
					}
					return 1.0;
				}
				if (!hasObjectField(o, f))
				{
					if (f == 'x' || f == 'y' || f == 'width' || f == 'height')
					{
						var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						var isStrumGrp:Bool = (states.PlayState.instance != null
							&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums));
						var minX:Float = Math.POSITIVE_INFINITY;
						var minY:Float = Math.POSITIVE_INFINITY;
						var maxR:Float = Math.NEGATIVE_INFINITY;
						var maxB:Float = Math.NEGATIVE_INFINITY;
						var foundAny = false;
						for (m in grp.members)
						{
							if (m == null) continue;
							try
							{
								var fx:Float = Math.NaN;
								var fy:Float = Math.NaN;
								if (isStrumGrp && Std.isOfType(m, objects.StrumNote))
								{
									var snPos:objects.StrumNote = cast m;
									if (!Math.isNaN(snPos.vsliceBaseX)) fx = snPos.vsliceBaseX;
									if (!Math.isNaN(snPos.vsliceBaseY)) fy = snPos.vsliceBaseY;
								}
								if (Math.isNaN(fx))
								{
									var mx:Dynamic = Reflect.getProperty(m, 'x');
									fx = (mx != null) ? Std.parseFloat(Std.string(mx)) : Math.NaN;
								}
								if (Math.isNaN(fy))
								{
									var my:Dynamic = Reflect.getProperty(m, 'y');
									fy = (my != null) ? Std.parseFloat(Std.string(my)) : Math.NaN;
								}
								var mw:Dynamic = Reflect.getProperty(m, 'width');
								var mh:Dynamic = Reflect.getProperty(m, 'height');
								var fw:Float = (mw != null) ? Std.parseFloat(Std.string(mw)) : 0.0;
								var fh:Float = (mh != null) ? Std.parseFloat(Std.string(mh)) : 0.0;
								if (Math.isNaN(fx) || Math.isNaN(fy)) continue;
								if (Math.isNaN(fw)) fw = 0.0;
								if (Math.isNaN(fh)) fh = 0.0;
								foundAny = true;
								if (fx < minX) minX = fx;
								if (fy < minY) minY = fy;
								if (fx + fw > maxR) maxR = fx + fw;
								if (fy + fh > maxB) maxB = fy + fh;
							}
							catch (_:Dynamic) {}
						}
						if (!foundAny) return 0.0;
						if (f == 'x') return minX;
						if (f == 'y') return isStrumGrp ? (minY + backend.VSliceModCompat.VSliceStrumlineDummy.INITIAL_OFFSET) : minY;
						if (f == 'width') return Math.max(0.0, maxR - minX);
						return Math.max(0.0, maxB - minY);
					}
					if ((f == 'strumlineScale' || f == 'scale') && states.PlayState.instance != null
						&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
					{
						return states.PlayState.instance.getVSliceStrumlineScale(o == states.PlayState.instance.playerStrums, f == 'scale');
					}
					if (f == 'scrollFactor')
					{
						var grpSf:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						var sfKey:String = (states.PlayState.instance != null && o == states.PlayState.instance.playerStrums)
							? '__vslice_grp_sf_ply'
							: ((states.PlayState.instance != null && o == states.PlayState.instance.opponentStrums) ? '__vslice_grp_sf_opp' : null);
						var sfPt:flixel.math.FlxPoint = (sfKey != null && states.PlayState.instance != null && states.PlayState.instance.variables != null)
							? cast states.PlayState.instance.variables.get(sfKey) : null;
						if (sfPt == null)
						{
							sfPt = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:flixel.math.FlxPoint)
							{
								if (grpSf != null && grpSf.members != null)
								{
									for (m in grpSf.members)
									{
										if (m != null && Std.isOfType(m, flixel.FlxObject))
											(cast m : flixel.FlxObject).scrollFactor.set(p.x, p.y);
									}
								}
							});
							sfPt.set(0, 0);
							if (sfKey != null && states.PlayState.instance != null && states.PlayState.instance.variables != null)
								states.PlayState.instance.variables.set(sfKey, sfPt);
						}
						return sfPt;
					}
					if (f == 'noteHoldCovers')
					{
						var hcKey:String = (states.PlayState.instance != null && o == states.PlayState.instance.playerStrums)
							? '__vslice_hold_covers_ply' : '__vslice_hold_covers_opp';
						var hc:Dynamic = (states.PlayState.instance != null && states.PlayState.instance.variables != null)
							? states.PlayState.instance.variables.get(hcKey) : null;
						if (hc == null)
						{
							hc = {
								visible: true,
								alpha: 1.0,
								cameras: (states.PlayState.instance != null && states.PlayState.instance.camHUD != null) ? [states.PlayState.instance.camHUD] : [],
								scrollFactor: flixel.math.FlxPoint.get(0, 0),
								members: []
							};
							if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
								states.PlayState.instance.variables.set(hcKey, hc);
						}
						return hc;
					}
					if (f == 'customPositionData')
					{
						var cpKey:String = (states.PlayState.instance != null && o == states.PlayState.instance.playerStrums)
							? '__vslice_custom_pos_ply' : '__vslice_custom_pos_opp';
						return (states.PlayState.instance != null && states.PlayState.instance.variables != null)
							? (states.PlayState.instance.variables.get(cpKey) == true) : false;
					}
					if (f == 'zIndex') return 0.0;
					if (f == 'isDownscroll') return (states.PlayState.instance != null) ? states.PlayState.isEffectiveDownScroll() : ClientPrefs.data.downScroll;
					if (f == 'strumlineNotes')
					{
						var grpNotes:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						return grpNotes;
					}
					if (f == 'holdNotes') return [];
					if (f == 'noteSplashes') return (states.PlayState.instance != null && states.PlayState.instance.grpNoteSplashes != null) ? states.PlayState.instance.grpNoteSplashes : { members: [] };
					if (f == 'showNotesplash') return !ClientPrefs.data.hideHud;
					if (f == 'noteStyle') return backend.VSliceModCompat.VSliceNoteStyleRegistry.instance.fetchEntry(backend.VSliceModCompat.activeNoteStyle);
					if (f == 'constructNoteHoldCover') return function():Dynamic return null;
					if (f == 'getXPos') return function(dir:Int):Float return dir * 112.0;
					if (f == 'onNoteIncoming')
					{
						var niKey:String = (states.PlayState.instance != null && o == states.PlayState.instance.playerStrums)
							? '__vslice_onNoteIncoming_ply' : '__vslice_onNoteIncoming_opp';
						var niObj:Dynamic = (states.PlayState.instance != null && states.PlayState.instance.variables != null)
							? states.PlayState.instance.variables.get(niKey) : null;
						if (niObj == null)
						{
							var listeners:Array<Dynamic> = [];
							niObj = {
								add: function(?fn:Dynamic):Void { if (fn != null) listeners.push(fn); },
								addOnce: function(?fn:Dynamic):Void { if (fn != null) listeners.push(fn); },
								remove: function(?fn:Dynamic):Void { if (fn != null) listeners.remove(fn); },
								_listeners: listeners
							};
							if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
								states.PlayState.instance.variables.set(niKey, niObj);
						}
						return niObj;
					}
					if (f == 'noteData') return [];
					if (f == 'applyNoteData') return function(?d:Dynamic):Void {};
					if (f == 'fadeInArrows') return function():Void {};
					if (f == 'setPosition') return function(?nx:Float = 0.0, ?ny:Float = 0.0):Void {
						this.set(o, 'x', nx != null ? nx : 0.0);
						this.set(o, 'y', ny != null ? ny : 0.0);
					};
					if (f == 'getByIndex') return function(idx:Int):Dynamic {
						var grpRef:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						return (grpRef != null && grpRef.members != null && idx >= 0 && idx < grpRef.members.length) ? grpRef.members[idx] : null;
					};
					if (f == 'hitNote' && states.PlayState.instance != null
						&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
					{
						var psRef = states.PlayState.instance;
						var grpRef:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						return function(noteArg:Dynamic, ?removeNote:Bool = true):Void {
							if (noteArg == null || psRef == null) return;
							var realNote:objects.Note = Std.isOfType(noteArg, objects.Note)
								? cast noteArg
								: (Reflect.hasField(noteArg, '_realNote') ? cast Reflect.field(noteArg, '_realNote') : null);
							var dir:Int = -1;
							if (realNote != null)
								dir = Std.int(Math.abs(realNote.noteData));
							else
							{
								var dVal:Dynamic = Reflect.getProperty(noteArg, 'direction');
								if (dVal != null) dir = Std.int(Math.abs(Std.parseFloat(Std.string(dVal))));
							}
							if (grpRef != null && grpRef.members != null && dir >= 0 && dir < grpRef.members.length)
							{
								var sn:objects.StrumNote = Std.isOfType(grpRef.members[dir], objects.StrumNote) ? cast grpRef.members[dir] : null;
								if (sn != null) sn.playAnim('confirm', true);
							}
							if (realNote != null && realNote.alive && realNote.exists)
							{
								realNote.wasGoodHit = true;
								if (!realNote.isSustainNote && !realNote.hitCausesMiss && realNote.vsliceTrail != null && realNote.vsliceTrail.alive)
									@:privateAccess psRef.onVSliceHoldStart(realNote.vsliceTrail, realNote.mustPress);
								if (removeNote != false && !realNote.isSustainNote)
									psRef.invalidateNote(realNote);
							}
						};
					}
				}
			}

			if (Std.isOfType(o, backend.VSliceModCompat.VSliceStageProxy))
			{
				var proxy:backend.VSliceModCompat.VSliceStageProxy = cast o;
				switch (f)
				{
					case 'id': return proxy.id;
					case 'stageId': return proxy.stageId;
					case 'camZoom': return proxy.camZoom;
					case 'characters': return proxy.characters;
					case 'cameras': return proxy.cameras;
					case 'camera': return proxy.camera;
					case 'getDad': return proxy.getDad;
					case 'getOpponent': return proxy.getDad;
					case 'getBoyfriend': return proxy.getBoyfriend;
					case 'getPlayer': return proxy.getBoyfriend;
					case 'getGirlfriend': return proxy.getGirlfriend;
					case 'getNamedProp': return proxy.getNamedProp;
					case 'add': return proxy.add;
					case 'addCharacter': return proxy.addCharacter;
					case 'remove': return proxy.remove;
					case 'refresh': return proxy.refresh;
					case 'scriptCall': return proxy.scriptCall;
					case 'scriptHas' | 'scriptExists': return proxy.scriptHas;
					case 'scriptGet': return proxy.scriptGet;
					case 'scriptSet': return proxy.scriptSet;
					default:
						var sVal:Dynamic = proxy.getStageField(f);
						if (sVal != null) return sVal;
				}
			}

			if (Std.isOfType(o, objects.Character) && f == 'playAnimation')
			{
				var ch:objects.Character = cast o;
				return function(anim:String, ?force:Bool = false, ?ignoreOther:Bool = false, ?reversed:Bool = false) {
					var resolvedAnim:String = anim;
					if (ch != null && resolvedAnim != null && !ch.hasAnimation(resolvedAnim) && resolvedAnim.endsWith('-alt'))
					{
						var baseAlt = resolvedAnim.substr(0, resolvedAnim.length - 4);
						if (ch.hasAnimation(baseAlt)) resolvedAnim = baseAlt;
					}
					if (ch != null && resolvedAnim != null && ch.hasAnimation(resolvedAnim))
					{
						ch.playAnim(resolvedAnim, force == true, reversed == true, 0);
						var resLow = resolvedAnim.toLowerCase();
						var isEmoteAnim = (!resLow.startsWith('idle') && !resLow.startsWith('dance') && !resLow.startsWith('sing'));
						if (ignoreOther == true || isEmoteAnim)
						{
							ch.specialAnim = true;
							if (ignoreOther == true)
								ch.vsliceNoAutoDance = true;
						}
					}
				};
			}
			if (Std.isOfType(o, objects.Character) && f == 'playSingAnimation')
			{
				var ch:objects.Character = cast o;
				return function(dir:Int, ?miss:Bool = false, ?suffix:String = '') {
					if (ch == null) return;
					var d:Int = Std.int(Math.abs(dir)) % 4;
					var base:String = switch (d) {
						case 0: 'singLEFT';
						case 1: 'singDOWN';
						case 2: 'singUP';
						default: 'singRIGHT';
					};
					var sfx:String = (suffix != null) ? suffix : '';
					if (sfx.length > 0 && !sfx.startsWith('-')) sfx = '-' + sfx;
					var isMiss:Bool = (miss == true);
					var anim:String = base + (isMiss ? 'miss' : '') + sfx;
					if (!ch.hasAnimation(anim) && sfx.length > 0 && isMiss)
					{
						var altAnim:String = base + sfx + '-miss';
						if (ch.hasAnimation(altAnim)) anim = altAnim;
					}
					if (!ch.hasAnimation(anim) && sfx.length > 0)
					{
						var noSfx:String = base + (isMiss ? 'miss' : '');
						if (ch.hasAnimation(noSfx)) anim = noSfx;
					}
					if (!ch.hasAnimation(anim) && isMiss)
					{
						if (ch.hasAnimation(base)) anim = base;
					}
					if (ch.hasAnimation(anim))
					{
						ch.playAnim(anim, true);
						ch.holdTimer = 0;
					}
				};
			}
			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'noteStyle')
				return states.PlayState.instance.getVSliceComboNoteStyle();
			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'displayCombo')
				return function(?comboVal:Int = 0):Void {
					var ps = states.PlayState.instance;
					if (ps != null) ps.displayVSliceCombo(comboVal != null ? comboVal : 0);
				};
			if (Std.isOfType(o, objects.StrumNote))
			{
				if (f == 'direction') return (cast(o, objects.StrumNote)).getNoteData();
				if (f == 'isPlayer') return @:privateAccess (cast(o, objects.StrumNote)).player == 1;
				if (f == 'getCurrentAnimation')
					return function():String {
						var sn:objects.StrumNote = cast o;
						return (sn != null && sn.animation != null && sn.animation.curAnim != null) ? sn.animation.curAnim.name : null;
					};
			}
			if (Std.isOfType(o, objects.Character))
			{
				var chObj:objects.Character = cast o;
				if (f == 'animation' && chObj.isAnimateAtlas)
				{
					if (!chObj.extraData.exists('_vsliceAtlasAnimProxy'))
					{
						var fcListeners:Array<Dynamic> = [];
						var finListeners:Array<Dynamic> = [];
						var finOnceListeners:Array<Dynamic> = [];
						var wireAtlasSignals = function(atl:flxanimate.FlxAnimate) {
							if (atl == null || atl.anim == null) return;
							atl.anim.onFrame.add(function(fr:Int) {
								var aName:String = chObj.getAnimationName();
								for (fn in fcListeners.copy())
									try { Reflect.callMethod(null, fn, [aName, fr, fr]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
							});
							atl.anim.onComplete.add(function() {
								var aName:String = chObj.getAnimationName();
								for (fn in finListeners.copy())
									try { Reflect.callMethod(null, fn, [aName]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
								if (finOnceListeners.length > 0)
								{
									var once = finOnceListeners.copy();
									finOnceListeners.resize(0);
									for (fn in once)
										try { Reflect.callMethod(null, fn, [aName]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
								}
							});
						};
						wireAtlasSignals(chObj.atlas);
						for (secAtl in chObj.secondaryAtlases)
							wireAtlasSignals(secAtl);
						var activeAtl:Dynamic = chObj.activeSecondaryAtlas;
						if (activeAtl == null) activeAtl = chObj.atlas;
						var initFrame:Int = (activeAtl != null && activeAtl.anim != null ? activeAtl.anim.curFrame : 0);
						var initFrames:Int = (activeAtl != null && activeAtl.anim != null ? activeAtl.anim.length : 0);
						var initPaused:Bool = chObj.animPaused;
						var proxyObj:Dynamic = {
							curAnim: {
								name: chObj.getAnimationName(),
								curFrame: initFrame,
								numFrames: initFrames,
								paused: initPaused,
								finished: chObj.isAnimationFinished(),
								pause: function() chObj.animPaused = true,
								resume: function() chObj.animPaused = false,
								stop: function() chObj.animPaused = true,
								finish: function() chObj.finishAnimation()
							},
							finished: chObj.isAnimationFinished(),
							paused: initPaused,
							name: chObj.getAnimationName(),
							play: function(anim:String, ?force:Bool = false, ?rev:Bool = false, ?frame:Int = 0)
								chObj.playAnim(anim, force == true, rev == true, frame != null ? frame : 0),
							pause: function() chObj.animPaused = true,
							resume: function() chObj.animPaused = false,
							stop: function() chObj.animPaused = true,
							finish: function() chObj.finishAnimation(),
							getNameList: function():Array<String>
								return [for (k in chObj.animOffsets.keys()) k],
							onFrameChange: {
								add: function(fn:Dynamic):Void { if (fn != null && !fcListeners.contains(fn)) fcListeners.push(fn); },
								remove: function(fn:Dynamic):Void { fcListeners.remove(fn); },
								dispatch: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void {
									for (fn in fcListeners.copy())
										try { Reflect.callMethod(null, fn, [a, b, c]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
								}
							},
							onFinish: {
								add: function(fn:Dynamic):Void { if (fn != null && !finListeners.contains(fn)) finListeners.push(fn); },
								addOnce: function(fn:Dynamic):Void { if (fn != null && !finOnceListeners.contains(fn)) finOnceListeners.push(fn); },
								remove: function(fn:Dynamic):Void { finListeners.remove(fn); finOnceListeners.remove(fn); },
								dispatch: function(?name:Dynamic):Void {
									for (fn in finListeners.copy())
										try { Reflect.callMethod(null, fn, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
								}
							}
						};
						chObj.extraData.set('_vsliceAtlasAnimProxy', proxyObj);
					}
					var cachedProxy:Dynamic = chObj.extraData.get('_vsliceAtlasAnimProxy');
					if (cachedProxy != null)
					{
						var activeAtl:Dynamic = chObj.activeSecondaryAtlas;
						if (activeAtl == null) activeAtl = chObj.atlas;
						var curN:String = chObj.getAnimationName();
						var curF:Int = (activeAtl != null && activeAtl.anim != null ? activeAtl.anim.curFrame : 0);
						var curLen:Int = (activeAtl != null && activeAtl.anim != null ? activeAtl.anim.length : 0);
						var curFin:Bool = chObj.isAnimationFinished();
						var curPaused:Bool = chObj.animPaused;
						cachedProxy.name = curN;
						cachedProxy.finished = curFin;
						cachedProxy.paused = curPaused;
						if (cachedProxy.curAnim != null)
						{
							cachedProxy.curAnim.name = curN;
							cachedProxy.curAnim.curFrame = curF;
							cachedProxy.curAnim.numFrames = curLen;
							cachedProxy.curAnim.paused = curPaused;
							cachedProxy.curAnim.finished = curFin;
						}
					}
					return cachedProxy;
				}
				if (f == 'getFramesWithKeyword')
					return function(?kw:String):Array<Dynamic> return backend.VSliceModCompat.VSliceFlxSpriteElement.getFramesWithKeyword(chObj, kw);
				if (f == '_data')
					return backend.VSliceModCompat.getRawCharacterData(chObj.curCharacter);
				if (f == 'originalPosition')
					return chObj.vslicePositioned ? chObj.originalPosition : flixel.math.FlxPoint.get(chObj.x, chObj.y);
				if (f == 'cameraFocusPoint')
				{
					if (chObj.vslicePositioned && chObj.cameraFocusPoint != null)
						return chObj.cameraFocusPoint;
					var ps = states.PlayState.instance;
					if (ps != null)
					{
						if (chObj == ps.boyfriend) return ps.resolveVSliceCharFocus(0);
						if (chObj == ps.dad) return ps.resolveVSliceCharFocus(1);
						if (chObj == ps.gf) return ps.resolveVSliceCharFocus(2);
					}
					var mid = chObj.getMidpoint();
					var rx:Float = mid.x + (chObj.cameraPosition != null && chObj.cameraPosition.length > 0 ? chObj.cameraPosition[0] : 0.0);
					var ry:Float = mid.y + (chObj.cameraPosition != null && chObj.cameraPosition.length > 1 ? chObj.cameraPosition[1] : 0.0);
					mid.put();
					return flixel.math.FlxPoint.get(rx, ry);
				}
				if (f == 'debug')
					return false;
				if (f == 'hasDanced')
					return chObj.danced;
				if (f == 'characterId' || f == 'characterName')
					return chObj.curCharacter;
				if (f == 'characterType')
				{
					var ps = states.PlayState.instance;
					if (ps != null)
					{
						if (chObj == ps.boyfriend) return 0;
						if (chObj == ps.dad) return 1;
						if (chObj == ps.gf) return 2;
					}
					return chObj.isPlayer ? 0 : 1;
				}
				if (f == 'library')
					return new backend.VSliceModCompat.VSliceAnimateLibraryShim(chObj);
				if (f == 'getHealthIconId')
					return function():String return chObj.getHealthIconId();
				if (f == 'initHealthIcon')
					return function(?isOpponent:Bool = false):Void {
						var ps = states.PlayState.instance;
						if (ps == null || chObj == null) return;
						var useOpp:Bool = (chObj == ps.dad && chObj != ps.boyfriend)
							? true
							: ((chObj == ps.boyfriend && chObj != ps.dad) ? false : (isOpponent == true));
						if (useOpp && ps.isOnlineDadSkinLocked() && chObj != ps.dad) return;
						if (!useOpp && ps.isOnlineBfSkinLocked() && chObj != ps.boyfriend) return;
						var targetIcon = useOpp ? ps.iconP2 : ps.iconP1;
						if (targetIcon != null && chObj.healthIcon != null)
							targetIcon.changeIcon(chObj.healthIcon);
					};
			}

			if (Std.isOfType(o, backend.Controls))
			{
				var ctrl:backend.Controls = cast o;
				if (f == 'CUTSCENE_ADVANCE' || f == 'ACCEPT_P') return ctrl.ACCEPT;
				if (f == 'BACK_P' || f == 'BACK_R') return ctrl.BACK;
				if (f == 'PAUSE_P') return ctrl.PAUSE;
				if (f == 'getDialogueNameFromToken')
					return function(tok:String, ?caps:Bool = false):String return 'ENTER';
			}

			if (Std.isOfType(o, flixel.FlxCamera))
			{
				var cam:flixel.FlxCamera = cast o;
				if (f == 'scrollAngle')
					return cam.angle;
				if (f == 'stopFlash')
					return function() { @:privateAccess cam._fxFlashAlpha = 0.0; };
				if (f == 'stopShake')
					return function() { @:privateAccess cam._fxShakeDuration = 0.0; };
			}

			if (o == substates.GameOverSubstate)
			{
				if (f == 'musicSuffix')
				{
					var lsn:String = substates.GameOverSubstate.loopSoundName;
					return (lsn != null && StringTools.startsWith(lsn, 'gameOver')) ? lsn.substr(8) : '';
				}
				if (f == 'blueBallSuffix')
				{
					var dsn:String = substates.GameOverSubstate.deathSoundName;
					return (dsn != null && StringTools.startsWith(dsn, 'fnf_loss_sfx')) ? dsn.substr(12) : '';
				}
				if (f == 'blueballed') return HScript._vslice_gameOverBlueballed;
				if (f == 'instance') return substates.GameOverSubstate.instance;
				if (f == 'playBlueBalledSFX') return function():Void {};
			}
			// GameOverSubstate instance proxy
			if (Std.isOfType(o, substates.GameOverSubstate))
			{
				var gos:substates.GameOverSubstate = cast o;
				if (f == 'mustNotExit') return gos._vslice_mustNotExit;
				if (f == 'isEnding') return gos._vslice_isEnding;
				if (f == 'canInput') return true;
				if (f == 'blueballed') return HScript._vslice_gameOverBlueballed;
				if (f == 'cameraFollowPoint') {
					return @:privateAccess gos.camFollow;
				}
				if (f == 'parentPlayState') return states.PlayState.instance;
				if (f == 'boyfriend') return gos.boyfriend;
				if (f == 'hasPlayedDeathQuote') return gos._vslice_hasPlayedDeathQuote;
				if (f == 'deathQuoteSound') return null;
				if (f == 'startDeathMusic') return function(?startingVolume:Float = 1.0, ?force:Bool = false):Void {
					if (gos != null) gos.vsliceStartDeathMusic(startingVolume, force);
				};
				if (f == 'goBack') return function():Void { gos.vsliceGoBack(); };
				if (f == 'resetCameraZoom') return function():Void {
					if (flixel.FlxG.camera != null) flixel.FlxG.camera.zoom = 1.0;
				};
				if (f == 'close') return function():Void {
					var needsSawReset:Bool = (substates.GameOverSubstate.deathSoundName == 'fnf_loss_sfx-sawblade'
						|| (states.PlayState.instance != null && states.PlayState.instance.variables != null
							&& states.PlayState.instance.variables.get('_vslice_needsReset') == true));
					if (needsSawReset)
						gos.vsliceRestartFromSawDeath();
					else
						gos.close();
				};
			}
			if (o == substates.PauseSubState && f == 'musicSuffix')
				return substates.PauseSubState.musicSuffix != null ? substates.PauseSubState.musicSuffix : '';

			if (f == 'zIndex' && Std.isOfType(o, flixel.FlxBasic))
				return backend.VSliceModCompat.getZIndex(cast o);

			if (f == 'elapsed' && (Std.isOfType(o, Float) || Std.isOfType(o, Int)))
				return o;

			if (f == 'instance' && o == backend.Conductor)
				return backend.VSliceModCompat.getConductorProxy();
		}

		if (f == 'animation' && Std.isOfType(o, flxanimate.PsychFlxAnimate))
		{
			var panim:flxanimate.PsychFlxAnimate = cast o;
			if (panim.animateAnimController != null)
				return panim.animateAnimController;
		}

		if (Std.isOfType(o, objects.Character) && !hasObjectField(o, f))
		{
			var ch:objects.Character = cast o;
			var map = characterVarsMap.get(o);
			if (map != null && map.exists(f))
			{
				return map.get(f);
			}
			if (Std.isOfType(ch.vsliceScript, HScript))
			{
				var chHs:HScript = cast ch.vsliceScript;
				if (chHs.exists(f)) return chHs.get(f);
			}
		}

		if (isVSliceInterp && o != null && Reflect.hasField(o, '__vsliceCustomClassPath') && Reflect.hasField(o, '__vsliceCustomClassName'))
		{
			var stHs = HScript.getVSliceCustomStaticClass(
				Std.string(Reflect.field(o, '__vsliceCustomClassName')),
				Std.string(Reflect.field(o, '__vsliceCustomClassPath')));
			if (stHs != null && stHs.exists(f))
				return stHs.get(f);
		}

		if (Std.isOfType(o, backend.VSliceModCompat.VSliceSprite) && !hasObjectField(o, f))
		{
			var vs:backend.VSliceModCompat.VSliceSprite = cast o;
			if (Std.isOfType(vs.vsliceScript, HScript))
			{
				var vsHs:HScript = cast vs.vsliceScript;
				if (vsHs.exists('get_' + f))
				{
					var gFn:Dynamic = vsHs.get('get_' + f);
					if (Reflect.isFunction(gFn)) return Reflect.callMethod(null, gFn, []);
				}
				if (vsHs.exists(f)) return vsHs.get(f);
			}
		}

		if (Std.isOfType(o, backend.VSliceModCompat.VSliceFunkinGroup) && !hasObjectField(o, f))
		{
			var vfg:backend.VSliceModCompat.VSliceFunkinGroup = cast o;
			if (Std.isOfType(vfg.vsliceScript, HScript))
			{
				var vfgHs:HScript = cast vfg.vsliceScript;
				if (vfgHs.exists('get_' + f))
				{
					var gFn:Dynamic = vfgHs.get('get_' + f);
					if (Reflect.isFunction(gFn)) return Reflect.callMethod(null, gFn, []);
				}
				if (vfgHs.exists(f)) return vfgHs.get(f);
			}
		}

		if (Std.isOfType(o, backend.VSliceModCompat.VSliceSpriteGroup) && !hasObjectField(o, f))
		{
			var vsg:backend.VSliceModCompat.VSliceSpriteGroup = cast o;
			if (Std.isOfType(vsg.vsliceScript, HScript))
			{
				var vsgHs:HScript = cast vsg.vsliceScript;
				if (vsgHs.exists('get_' + f))
				{
					var gFn:Dynamic = vsgHs.get('get_' + f);
					if (Reflect.isFunction(gFn)) return Reflect.callMethod(null, gFn, []);
				}
				if (vsgHs.exists(f)) return vsgHs.get(f);
			}
		}

		if (Std.isOfType(o, flixel.sound.FlxSound))
		{
			var sndObj:flixel.sound.FlxSound = cast o;
			if (f == 'playerVolume') return sndObj.volume;
			if (f == 'opponentVolume') return (states.PlayState.instance != null && states.PlayState.instance.opponentVocals != null)
				? states.PlayState.instance.opponentVocals.volume : sndObj.volume;
		}

		if ((Std.isOfType(o, openfl.display.Shader) || Std.isOfType(o, flixel.addons.display.FlxRuntimeShader)) && !isCoreShaderProperty(f) && !hasObjectField(o, f))
		{
			var sh:openfl.display.Shader = cast o;
			try
			{
				var shData:Dynamic = sh.data;
				if (shData != null && Reflect.hasField(shData, f))
				{
					var prop:Dynamic = Reflect.field(shData, f);
					if (prop != null)
					{
						var pv:Dynamic = Reflect.field(prop, 'value');
						if (pv != null && Std.isOfType(pv, Array))
						{
							var arr:Array<Dynamic> = cast pv;
							if (arr.length == 1) return arr[0];
							if (arr.length > 1) return arr;
						}
						else if (Reflect.hasField(prop, 'input'))
						{
							return Reflect.field(prop, 'input');
						}
					}
				}
			}
			catch (_:Dynamic) {}

			var map = shaderUniformMap.get(o);
			if (map != null && map.exists(f))
			{
				return map.get(f);
			}

			if (Std.isOfType(o, flixel.addons.display.FlxRuntimeShader))
			{
				var rtShader:flixel.addons.display.FlxRuntimeShader = cast o;
				try {
					var floatVal:Null<Float> = rtShader.getFloat(f);
					if (floatVal != null && !Math.isNaN(floatVal))
					{
						if (map == null) { map = new Map<String, Dynamic>(); shaderUniformMap.set(o, map); }
						map.set(f, floatVal);
						return floatVal;
					}
				} catch (_:Dynamic) {}

				if (map == null) { map = new Map<String, Dynamic>(); shaderUniformMap.set(o, map); }
				map.set(f, 0.0);
				return 0.0;
			}
		}

		try {
			var gVal:Dynamic = super.get(o, f);
			if (gVal == null && isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxEase)
				return backend.VSliceModCompat.resolveFlxEase(f);
			return gVal;
		} catch (_:Dynamic) {
			if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxEase)
				return backend.VSliceModCompat.resolveFlxEase(f);
			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'noteStyle')
				return states.PlayState.instance.getVSliceComboNoteStyle();
			if (Std.isOfType(o, objects.StrumNote))
			{
				if (f == 'direction') return (cast(o, objects.StrumNote)).getNoteData();
				if (f == 'isPlayer') return @:privateAccess (cast(o, objects.StrumNote)).player == 1;
				if (f == 'getCurrentAnimation')
					return function():String {
						var sn:objects.StrumNote = cast o;
						return (sn != null && sn.animation != null && sn.animation.curAnim != null) ? sn.animation.curAnim.name : null;
					};
			}
			if (Std.isOfType(o, objects.Character))
			{
				var map = characterVarsMap.get(o);
				if (map != null && map.exists(f)) return map.get(f);
			}
			return null;
		}
	}

	override function set(o:Dynamic, f:String, v:Dynamic):Dynamic {
		if (o == null)
		{
			recordNullAccess('writing', f);
			return v;
		}

		// Protect user preferences: notesOnly and portkeys are user-only; comboStacking is song-scoped only.
		if (ClientPrefs.data != null && o == ClientPrefs.data)
		{
			if (f == 'notesOnly') return ClientPrefs.data.notesOnly;
			if (f == 'gameplaySettings') return ClientPrefs.data.gameplaySettings;
			if (f == 'comboStacking')
			{
				if (states.PlayState.instance != null)
					states.PlayState.instance._songComboStackingOverride = (v == true);
				return (v == true);
			}
		}
		if (ClientPrefs.data != null && ClientPrefs.data.gameplaySettings != null && o == ClientPrefs.data.gameplaySettings && f != null && f.toLowerCase() == 'portkeys')
			return ClientPrefs.data.gameplaySettings.get('portkeys');

		if (isVSliceInterp && f == 'currentStage' && states.PlayState.instance != null && o == states.PlayState.instance)
		{
			if (v != null && Std.isOfType(v, backend.VSliceModCompat.VSliceStageProxy))
			{
				var stProxy:backend.VSliceModCompat.VSliceStageProxy = cast v;
				if (stProxy.stageId != null && stProxy.stageId.length > 0)
					backend.VSliceModCompat.switchRuntimeStage(stProxy.stageId);
			}
			return v;
		}

		// Respect user "Shaders OFF" setting across all HScript mods (V-Slice, Psych, etc.)
		// without returning null from shader constructors so script callbacks never crash.
		if (ClientPrefs.data != null && !ClientPrefs.data.shaders)
		{
			if (f == 'shader' && v != null && Std.isOfType(o, flixel.FlxSprite))
			{
				(cast o : flixel.FlxSprite).shader = null;
				return v;
			}
			if (f == 'filters' && v != null && Std.isOfType(v, Array)
				&& (Std.isOfType(o, flixel.FlxCamera) || Std.isOfType(o, openfl.display.DisplayObject)))
			{
				var kept:Array<openfl.filters.BitmapFilter> = [];
				for (item in (cast v : Array<Dynamic>))
					if (Std.isOfType(item, openfl.filters.BitmapFilter) && !Std.isOfType(item, openfl.filters.ShaderFilter))
						kept.push(cast item);
				var nextFilters:Array<openfl.filters.BitmapFilter> = kept.length > 0 ? kept : null;
				if (Std.isOfType(o, flixel.FlxCamera))
					(cast o : flixel.FlxCamera).setFilters(nextFilters);
				else
					(cast o : openfl.display.DisplayObject).filters = nextFilters;
				return v;
			}
		}

		if (!isVSliceInterp && states.PlayState.instance != null && states.PlayState.instance.isPortedMultikey)
		{
			var psMk = states.PlayState.instance;
			var kcMk:Int = psMk.getStrumKeyCount();
			if (kcMk != 4)
			{
				if (f == 'x' && Std.isOfType(o, objects.Note))
				{
					var nMk:objects.Note = cast o;
					var nxVal:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(nxVal))
					{
						nMk.x = nxVal + psMk.getPortedNoteShiftX(nMk.mustPress, nMk.noteData);
						return nMk.x;
					}
				}
				else if (Std.isOfType(o, objects.StrumNote))
				{
					var snMk:objects.StrumNote = cast o;
					Reflect.setProperty(snMk, f, v);
					psMk.mirrorPortedStrumWrite(snMk, f, v);
					return v;
				}
			}
		}

		// Total Online anti-death / anti-hijack protection for ALL HScript scripts (Psych & V-Slice)
		if (states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch()
			&& (o == states.PlayState.instance || Std.isOfType(o, states.PlayState)))
		{
			var psOn = states.PlayState.instance;
			if (f == 'health')
			{
				var hv:Float = Std.parseFloat(Std.string(v));
				if (Math.isNaN(hv) || hv < 0.05) hv = 0.05;
				psOn.health = hv;
				return hv;
			}
			if (f == 'isDead' && v == true)
				return false;
			if (f == 'generatedMusic' && !psOn.endingSong && v == false)
				return psOn.generatedMusic;
			if (f == 'startingSong' && !psOn.endingSong && v == false && psOn.startingSong == true)
				return true;
			if (f == 'canPause' && !psOn.endingSong && v == false)
				return psOn.canPause;
		}

		if (isVSliceInterp && backend.VSliceModCompat.isActive())
		{
			if (f == 'cameraZoom' && o != null && Reflect.hasField(o, '__vsliceStageData'))
			{
				var z:Float = Std.parseFloat(Std.string(v));
				if (!Math.isNaN(z) && z > 0)
				{
					Reflect.setField(o, 'cameraZoom', z);
					var psZ = states.PlayState.instance;
					if (psZ != null)
					{
						psZ.vsliceStageBaseZoom = z;
						psZ.defaultCamZoom = z;
						psZ.vsliceZoomLastBase = z;
						psZ.vsliceZoomHelper.val = z;
						if (flixel.FlxG.camera != null)
							flixel.FlxG.camera.zoom = z * psZ.cameraBopMultiplier;
					}
					return z;
				}
				return v;
			}
			if (o == objects.HealthIcon && f == 'BOP_SCALE')
				return v;
			if (Std.isOfType(o, psychlua.HScript))
			{
				var hs:psychlua.HScript = cast o;
				if (f == 'eventReady' && v == false && hs.exists('canDie') && hs.get('canDie') == true && hs.exists('activeEvent'))
				{
					var ae:Dynamic = hs.get('activeEvent');
					if (Std.isOfType(ae, psychlua.HScript))
					{
						var evHs:psychlua.HScript = cast ae;
						var ht:Dynamic = evHs.exists('hitTime') ? evHs.get('hitTime') : null;
						var hw:Dynamic = evHs.exists('hitWindow') ? evHs.get('hitWindow') : null;
						var fht:Float = (ht != null) ? (cast ht : Float) : 0.0;
						var fhw:Float = (hw != null) ? (cast hw : Float) : 160.0;
						@:privateAccess
						if (Std.isOfType(hs.interp, CustomInterp))
						{
							var ci:CustomInterp = cast hs.interp;
							if (ci._sawTargetHitMs > fht) fht = ci._sawTargetHitMs;
						}
						if (fht > 0.0 && backend.Conductor.songPosition <= fht + fhw)
							return hs.get('eventReady');
					}
				}
				hs.set(f, v);
				if (f == 'activeEvent' && Std.isOfType(v, psychlua.HScript))
				{
					var evHs:psychlua.HScript = cast v;
					var evHw:Dynamic = evHs.exists('hitWindow') ? evHs.get('hitWindow') : null;
					var modHw:Dynamic = hs.exists('hitWindow') ? hs.get('hitWindow') : null;
					if (evHw != null && (modHw == null || modHw == 0))
						hs.set('hitWindow', evHw);
				}
				return v;
			}

			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'offsets')
			{
				states.PlayState.instance.comboPopUps.offsets = v;
				return v;
			}
			if (states.PlayState.instance != null && o == states.PlayState.instance.comboGroup && f == 'noteStyle')
			{
				states.PlayState.instance.setVSliceComboNoteStyle(v);
				return v;
			}
			if (isVSliceInterp && states.PlayState.instance != null && o == states.PlayState.instance.scoreTxt && f == 'x')
			{
				var stTxt:flixel.text.FlxText = cast o;
				if (stTxt.fieldWidth > 0 && stTxt.alignment != flixel.text.FlxText.FlxTextAlign.LEFT)
				{
					stTxt.fieldWidth = 0;
					stTxt.alignment = flixel.text.FlxText.FlxTextAlign.LEFT;
				}
			}
			if (Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup))
			{
				if (f == 'customPositionData')
				{
					var cpKey:String = (states.PlayState.instance != null && o == states.PlayState.instance.playerStrums)
						? '__vslice_custom_pos_ply' : '__vslice_custom_pos_opp';
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set(cpKey, v == true);
					return v == true;
				}
				if (f == 'scrollSpeed')
				{
					var psSpd = states.PlayState.instance;
					if (psSpd != null)
					{
						var spd:Float = Std.parseFloat(Std.string(v));
						if (!Math.isNaN(spd) && spd > 0 && !psSpd.isOnlineModchartLocked())
						{
							if (o == psSpd.opponentStrums) psSpd._vsliceOppScrollSpeed = spd;
							else if (o == psSpd.playerStrums) psSpd._vslicePlrScrollSpeed = spd;
							else psSpd.songSpeed = spd;
						}
					}
					return v;
				}
				if ((f == 'x' || f == 'y') && !hasObjectField(o, f))
				{
					if (states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked()
						&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
						return v;
					var targetVal:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(targetVal))
					{
						var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						var isStrumGrpSet:Bool = (states.PlayState.instance != null
							&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums));
						var minVal:Float = Math.POSITIVE_INFINITY;
						var maxEnd:Float = Math.NEGATIVE_INFINITY;
						for (m in grp.members)
						{
							if (m == null) continue;
							try
							{
								var fv:Float = Math.NaN;
								if (isStrumGrpSet && Std.isOfType(m, objects.StrumNote))
								{
									var snBase:objects.StrumNote = cast m;
									if (f == 'x' && !Math.isNaN(snBase.vsliceBaseX)) fv = snBase.vsliceBaseX;
									else if (f == 'y' && !Math.isNaN(snBase.vsliceBaseY)) fv = snBase.vsliceBaseY;
								}
								if (Math.isNaN(fv))
								{
									var mv:Dynamic = Reflect.getProperty(m, f);
									fv = (mv != null) ? Std.parseFloat(Std.string(mv)) : Math.NaN;
								}
								if (!Math.isNaN(fv))
								{
									if (fv < minVal) minVal = fv;
									var dimProp = (f == 'x') ? 'width' : 'height';
									var dv:Dynamic = Reflect.getProperty(m, dimProp);
									var fdv:Float = (dv != null) ? Std.parseFloat(Std.string(dv)) : 0.0;
									if (Math.isNaN(fdv)) fdv = 0.0;
									if (fv + fdv > maxEnd) maxEnd = fv + fdv;
								}
							}
							catch (_:Dynamic) {}
						}
						// If a V-Slice script centers a HUD strumline using FlxG.width on a narrower WideHudCamera,
						// remap the target center into camHUD space so middlescroll never drifts right on non-16:9 screens
						if (f == 'x' && Math.isFinite(minVal) && Math.isFinite(maxEnd) && states.PlayState.instance != null
							&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums)
							&& states.PlayState.instance.camHUD != null && states.PlayState.instance.camHUD.width > 0
							&& states.PlayState.instance.camHUD.width < flixel.FlxG.width - 2)
						{
							var grpW = Math.max(0.0, maxEnd - minVal);
							if (Math.abs(targetVal - (flixel.FlxG.width - grpW) * 0.5) <= 4.0)
								targetVal = (states.PlayState.instance.camHUD.width - grpW) * 0.5;
						}
						if (Math.isFinite(minVal))
						{
							var delta:Float = targetVal - minVal;
							for (m in grp.members)
							{
								if (m == null) continue;
								try
								{
									var mv:Dynamic = Reflect.getProperty(m, f);
									var fv:Float = (mv != null) ? Std.parseFloat(Std.string(mv)) : Math.NaN;
									if (!Math.isNaN(fv)) Reflect.setProperty(m, f, fv + delta);
									if (Std.isOfType(m, objects.StrumNote))
									{
										var snG:objects.StrumNote = cast m;
										if (f == 'x' && !Math.isNaN(snG.vsliceBaseX)) snG.vsliceBaseX += delta;
										else if (f == 'y' && !Math.isNaN(snG.vsliceBaseY)) snG.vsliceBaseY += delta;
									}
								}
								catch (_:Dynamic) {}
							}
						}
					}
					return v;
				}
			}

			if (Std.isOfType(o, states.PlayState) || o == states.PlayState.instance)
			{
				if (f == 'currentCameraZoom')
				{
					var cz:Float = Std.parseFloat(Std.string(v));
					var psCz = states.PlayState.instance;
					if (!Math.isNaN(cz) && cz > 0)
					{
						if (psCz != null)
						{
							psCz.defaultCamZoom = cz;
							if (flixel.FlxG.camera != null) flixel.FlxG.camera.zoom = cz * psCz.cameraBopMultiplier;
						}
						else if (flixel.FlxG.camera != null)
							flixel.FlxG.camera.zoom = cz;
					}
					return v;
				}
				if (f == 'cameraBopMultiplier')
				{
					var mult:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(mult)) mult = 1.0;
					var ps = states.PlayState.instance;
					if (ps != null)
					{
						ps.cameraBopMultiplier = mult;
						ps.camZooming = true;
						if (ps.variables != null) ps.variables.set('_vslice_cameraBopMultiplier', mult);
						if (flixel.FlxG.camera != null)
							flixel.FlxG.camera.zoom = ps.defaultCamZoom * mult;
					}
					return mult;
				}
				if (f == 'cameraZoomRate')
				{
					var rate:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(rate)) rate = 0.0;
					var ps = states.PlayState.instance;
					if (ps != null)
						ps.setVSliceCameraZoomRate(rate);
					return rate;
				}
				if (f == 'cameraBopIntensity')
				{
					var bi:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(bi)) bi = 1.015;
					if (states.PlayState.instance != null)
						states.PlayState.instance.cameraBopIntensity = bi;
					return bi;
				}
				if (f == 'hudCameraZoomIntensity')
				{
					var hi:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(hi)) hi = 0.03;
					if (states.PlayState.instance != null)
						states.PlayState.instance.hudCameraZoomIntensity = hi;
					return hi;
				}
				if (f == 'defaultHUDCameraZoom')
				{
					var dz:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(dz) || dz <= 0) dz = 1.0;
					if (states.PlayState.instance != null)
						states.PlayState.instance.defaultHUDCameraZoom = dz;
					return dz;
				}
				if (f == 'health' && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch())
				{
					var hv:Float = Std.parseFloat(Std.string(v));
					if (Math.isNaN(hv) || hv < 0.2) hv = 0.2;
					states.PlayState.instance.health = hv;
					return hv;
				}
				if (f == 'mayPauseGame')
				{
					var allowPause:Bool = (states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch()) ? true : (v == true);
					if (allowPause && isSawModuleScript() && !_inGoodHit && _sawPendingTimers.length > 1
						&& !(_sawDodgedMap.exists(_sawGen) && _sawDodgedMap.get(_sawGen) == true))
						allowPause = false;
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set('_vslice_mayPauseGame', allowPause);
					return allowPause;
				}
				if (f == 'isInCountdown')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set('_vslice_isInCountdown', v == true);
					return v;
				}
				if (f == 'isInCutscene')
				{
					if (states.PlayState.instance != null)
						states.PlayState.instance.inCutscene = (v == true);
					return v;
				}
				if (f == 'deathCounter')
				{
					var dc:Null<Int> = Std.parseInt(Std.string(v));
					states.PlayState.deathCounter = (dc != null) ? dc : 0;
					return states.PlayState.deathCounter;
				}
				if (f == 'isPlayerDying')
				{
					if (v == true && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch())
						return false;
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set('_vslice_isPlayerDying', v == true);
					return v;
				}
				if (f == 'musicPausedBySubState')
				{
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set('_vslice_musicPausedBySubState', v == true);
					return v;
				}
				if (f == 'needsReset')
				{
					if (v == true && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch())
						return false;
					if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
						states.PlayState.instance.variables.set('_vslice_needsReset', v == true);
					if (v == true && states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch())
						backend.MusicBeatState.resetState();
					return v;
				}
				if (f == 'playerStrumline' || f == 'opponentStrumline')
					return v;
				if (f == 'isBotPlayMode')
				{
					if (states.PlayState.instance != null)
						states.PlayState.instance.cpuControlled = (v == true);
					return v;
				}
			}

			if (Std.isOfType(o, backend.VSliceModCompat.VSliceScriptedSubState))
			{
				var vsSubObj:backend.VSliceModCompat.VSliceScriptedSubState = cast o;
				if (f == 'camera')
				{
					vsSubObj.camera = (v != null && Std.isOfType(v, flixel.FlxCamera)) ? cast v : null;
					return vsSubObj.camera;
				}
				if (f == 'cameras')
				{
					if (Std.isOfType(v, Array))
					{
						var arr:Array<flixel.FlxCamera> = [];
						for (c in (cast v : Array<Dynamic>))
							if (Std.isOfType(c, flixel.FlxCamera))
								arr.push(cast c);
						vsSubObj.cameras = arr;
					}
					return vsSubObj.cameras;
				}
			}

			if (Std.isOfType(o, backend.VSliceModCompat.VSliceStageProxy))
			{
				var stageProxy:backend.VSliceModCompat.VSliceStageProxy = cast o;
				if (f == 'camZoom')
				{
					var z:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(z) && Math.isFinite(z) && z > 0)
						stageProxy.camZoom = z;
					return stageProxy.camZoom;
				}
				if (f == 'camera')
				{
					stageProxy.camera = (v != null && Std.isOfType(v, flixel.FlxCamera)) ? cast v : null;
					return stageProxy.camera;
				}
				if (f == 'cameras')
				{
					if (Std.isOfType(v, Array))
					{
						var arr:Array<flixel.FlxCamera> = [];
						for (c in (cast v : Array<Dynamic>))
							if (Std.isOfType(c, flixel.FlxCamera))
								arr.push(cast c);
						stageProxy.cameras = arr;
					}
					return stageProxy.cameras;
				}
			}

			if (states.PlayState.instance != null && o == states.PlayState.instance.camFollow && (f == 'x' || f == 'y'))
			{
				var psCam = states.PlayState.instance;
				var extCls = (ownerScript != null) ? ownerScript.vsliceExtendsClass : null;
				if (psCam.startedCountdown || !psCam.startingSong || extCls == 'Module' || extCls == 'ScriptedModule' || extCls == 'Song' || extCls == 'ScriptedSong')
					psCam._vsliceScriptOwnsCameraFollow = true;
			}

			if (Std.isOfType(o, flixel.FlxCamera) && f == 'scrollAngle')
			{
				var nv:Float = (v != null) ? Std.parseFloat(Std.string(v)) : 0.0;
				if (!Math.isNaN(nv))
					(cast o : flixel.FlxCamera).angle = nv;
				return nv;
			}

			if (Std.isOfType(o, flixel.FlxCamera) && f == 'targetOffset' && v != null)
			{
				var tox:Dynamic = Reflect.getProperty(v, 'x');
				var toy:Dynamic = Reflect.getProperty(v, 'y');
				var fx:Float = (tox != null) ? Std.parseFloat(Std.string(tox)) : Math.NaN;
				var fy:Float = (toy != null) ? Std.parseFloat(Std.string(toy)) : Math.NaN;
				if (!Math.isNaN(fx) && !Math.isNaN(fy))
					(cast o : flixel.FlxCamera).targetOffset.set(fx, fy);
				return v;
			}

			if (Std.isOfType(o, flixel.FlxBasic))
			{
				var fb:flixel.FlxBasic = cast o;
				if ((f == 'camera' || f == 'cameras') && states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked())
				{
					var psLock = states.PlayState.instance;
					if (o == psLock.playerStrums || o == psLock.opponentStrums || o == psLock.strumLineNotes
						|| o == psLock.notes || o == psLock.vsliceSustainTrails || o == psLock.grpNoteSplashes
						|| Std.isOfType(o, objects.StrumNote) || Std.isOfType(o, objects.Note)
						|| Std.isOfType(o, objects.VSliceSustainTrail))
					{
						var targetsHud:Bool = (f == 'camera' && (v == psLock.camHUD || (psLock.camFairNotes != null && v == psLock.camFairNotes)))
							|| (f == 'cameras' && Std.isOfType(v, Array) && (cast(v, Array<Dynamic>).length == 1)
								&& (cast(v, Array<Dynamic>)[0] == psLock.camHUD || (psLock.camFairNotes != null && cast(v, Array<Dynamic>)[0] == psLock.camFairNotes)));
						if (!targetsHud)
							return v;
					}
				}
				if (f == 'camera' || (f == 'cameras' && Std.isOfType(v, Array)))
				{
					var arr:Array<flixel.FlxCamera> = [];
					if (f == 'camera')
					{
						if (v != null && Std.isOfType(v, flixel.FlxCamera)) arr.push(cast v);
					}
					else
					{
						for (c in (cast v : Array<Dynamic>))
							if (Std.isOfType(c, flixel.FlxCamera))
								arr.push(cast c);
					}
					fb.cameras = arr;
					if (Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup))
					{
						var grpC2:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
						var psCam = states.PlayState.instance;
						var isStrumGrpCam:Bool = (psCam != null && !psCam.isOnlineModchartLocked() && !psCam.isVSliceMobile()
							&& (o == psCam.playerStrums || o == psCam.opponentStrums));
						// Official V-Slice Strumline extends FlxSpriteGroup (default scrollFactor = 1,1).
						// On camHUD (scroll=0,0) that's identical to 0,0; on a world/follow camera (camGame/custom),
						// Psych's 0,0 keeps receptors/notes pinned to the HUD instead of moving with the camera.
						var syncVSliceSf:Bool = (isStrumGrpCam && isVSliceInterp && arr.length > 0);
						var isWorldCam:Bool = syncVSliceSf
							&& !arr.contains(psCam.camHUD)
							&& !arr.contains(psCam.camOther)
							&& (psCam.camFairNotes == null || !arr.contains(psCam.camFairNotes));
						var targetSf:Float = isWorldCam ? 1.0 : 0.0;
						if (grpC2.members != null)
							for (m in grpC2.members)
								if (m != null && Std.isOfType(m, flixel.FlxBasic))
								{
									(cast m : flixel.FlxBasic).cameras = arr.copy();
									if (syncVSliceSf && Std.isOfType(m, flixel.FlxObject))
										(cast m : flixel.FlxObject).scrollFactor.set(targetSf, targetSf);
								}
						if (isStrumGrpCam)
						{
							var wantPlr:Bool = (o == psCam.playerStrums);
							if (syncVSliceSf && psCam.variables != null)
							{
								var sfKey:String = wantPlr ? '__vslice_grp_sf_ply' : '__vslice_grp_sf_opp';
								var sfCached:flixel.math.FlxPoint = cast psCam.variables.get(sfKey);
								if (sfCached != null) sfCached.set(targetSf, targetSf);
							}
							if (psCam.notes != null && psCam.notes.members != null)
							{
								for (n in psCam.notes.members)
									if (n != null && n.mustPress == wantPlr)
									{
										n.cameras = arr.copy();
										if (syncVSliceSf) n.scrollFactor.set(targetSf, targetSf);
									}
							}
							if (psCam.vsliceSustainTrails != null && psCam.vsliceSustainTrails.members != null)
							{
								for (tr in psCam.vsliceSustainTrails.members)
									if (tr != null && tr.parentNote != null && tr.parentNote.mustPress == wantPlr)
									{
										tr.cameras = arr.copy();
										if (syncVSliceSf) tr.scrollFactor.set(targetSf, targetSf);
									}
							}
						}
					}
					return v;
				}
			}

			if (o == substates.GameOverSubstate)
			{
				if (f == 'musicSuffix')
				{
					var suf:String = (v != null ? Std.string(v) : '');
					substates.GameOverSubstate.loopSoundName = 'gameOver' + suf;
					substates.GameOverSubstate.endSoundName = 'gameOverEnd' + suf;
					return v;
				}
				if (f == 'blueBallSuffix')
				{
					var suf:String = (v != null ? Std.string(v) : '');
					substates.GameOverSubstate.deathSoundName = 'fnf_loss_sfx' + suf;
					return v;
				}
				if (f == 'blueballed') { HScript._vslice_gameOverBlueballed = (v == true); return v; }
			}
			if (o == substates.PauseSubState && f == 'musicSuffix')
			{
				var pSuf:String = (v != null) ? Std.string(v) : '';
				substates.PauseSubState.musicSuffix = (pSuf.length > 0) ? pSuf : null;
				return v;
			}
			// GameOverSubstate instance set proxy
			if (Std.isOfType(o, substates.GameOverSubstate))
			{
				var gos:substates.GameOverSubstate = cast o;
				if (f == 'mustNotExit') { gos._vslice_mustNotExit = (v == true); return v; }
				if (f == 'isEnding') { gos._vslice_isEnding = (v == true); return v; }
				if (f == 'blueballed') { HScript._vslice_gameOverBlueballed = (v == true); return v; }
				if (f == 'hasPlayedDeathQuote') { gos._vslice_hasPlayedDeathQuote = (v == true); return v; }
				if (f == 'deathQuoteSound') return v;
				if (f == 'isDead') return v; // ignore
			}
			if (Std.isOfType(o, objects.VSliceSustainTrail) && states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked())
			{
				if (f == 'x' || f == 'y' || f == 'yOffset' || f == 'alpha' || f == 'visible')
					return v;
			}
			if (Std.isOfType(o, objects.Note))
			{
				var n:objects.Note = cast o;
				if (states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked())
				{
					if (f == 'x' || f == 'y' || f == 'yOffset' || f == 'offsetY' || f == 'alpha' || f == 'visible' || f == 'angle' || f == 'scale')
						return v;
				}
				if (f == 'x')
				{
					var xv:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(xv))
					{
						n.x = xv;
						if (states.PlayState.instance != null)
						{
							n._vsliceLockedX = xv;
							n._vsliceLockedXFrame = states.PlayState.instance._vsliceUpdateTick;
						}
						return n.x;
					}
				}
				if (f == 'y')
				{
					var yvPos:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(yvPos))
					{
						var changedY = Math.abs(yvPos - n.y) >= 0.01;
						n.y = yvPos;
						if (changedY && states.PlayState.instance != null)
						{
							n._vsliceLockedY = yvPos;
							n._vsliceLockedYFrame = states.PlayState.instance._vsliceUpdateTick;
						}
						return n.y;
					}
				}
				if (f == 'yOffset')
				{
					var yv:Float = Std.parseFloat(Std.string(v));
					if (!Math.isNaN(yv)) n.offsetY = yv;
					return n.offsetY;
				}
				if (f == 'frames')
				{
					n.frames = v;
					if (n.rgbShader != null) n.rgbShader.enabled = false;
					return v;
				}
				if (f == 'scoreable')
				{
					var sc = (v == true);
					if (n.extraData != null) n.extraData.set('_vsliceScoreable', sc);
					n.ignoreNote = !sc;
					return sc;
				}
			}
		}

		if (f == 'scrollSpeed' && Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup) && states.PlayState.instance != null
			&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
		{
			var psSpd = states.PlayState.instance;
			var spd:Float = Std.parseFloat(Std.string(v));
			if (!Math.isNaN(spd) && spd > 0 && !psSpd.isOnlineModchartLocked())
			{
				if (o == psSpd.opponentStrums) psSpd._vsliceOppScrollSpeed = spd;
				else psSpd._vslicePlrScrollSpeed = spd;
			}
			return v;
		}

		if (f == 'zIndex' && isVSliceInterp && backend.VSliceModCompat.isActive() && Std.isOfType(o, flixel.FlxBasic))
		{
			var zv = Std.int(v);
			backend.VSliceModCompat.setZIndex(cast o, zv);
			return zv;
		}

		if ((f == 'visible' || f == 'alpha') && Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup))
		{
			if (states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked()
				&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
				return v;
			var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
			if (f == 'visible') grp.visible = cast v;
			for (member in grp.members)
			{
				if (member != null)
				{
					try { Reflect.setProperty(member, f, v); } catch (_:Dynamic) {}
				}
			}
			return v;
		}
		if ((f == 'x' || f == 'y') && Std.isOfType(o, flixel.group.FlxGroup.FlxTypedGroup) && !hasObjectField(o, f))
		{
			if (states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked()
				&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums))
				return v;
			var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast o;
			var isStrumGrpSet2:Bool = (states.PlayState.instance != null
				&& (o == states.PlayState.instance.playerStrums || o == states.PlayState.instance.opponentStrums));
			var curMin:Float = Math.POSITIVE_INFINITY;
			for (member in grp.members)
			{
				if (member == null) continue;
				try
				{
					var fv:Float = Math.NaN;
					if (isStrumGrpSet2 && Std.isOfType(member, objects.StrumNote))
					{
						var snBase2:objects.StrumNote = cast member;
						if (f == 'x' && !Math.isNaN(snBase2.vsliceBaseX)) fv = snBase2.vsliceBaseX;
						else if (f == 'y' && !Math.isNaN(snBase2.vsliceBaseY)) fv = snBase2.vsliceBaseY;
					}
					if (Math.isNaN(fv))
					{
						var mv:Dynamic = Reflect.getProperty(member, f);
						fv = (mv != null) ? Std.parseFloat(Std.string(mv)) : Math.NaN;
					}
					if (!Math.isNaN(fv) && fv < curMin) curMin = fv;
				}
				catch (_:Dynamic) {}
			}
			var targetV:Float = Std.parseFloat(Std.string(v));
			if (!Math.isNaN(targetV))
			{
				var delta:Float = (curMin < Math.POSITIVE_INFINITY) ? (targetV - curMin) : targetV;
				for (member in grp.members)
				{
					if (member == null) continue;
					try
					{
						var mv:Dynamic = Reflect.getProperty(member, f);
						if (mv != null)
						{
							var fv:Float = Std.parseFloat(Std.string(mv));
							if (!Math.isNaN(fv)) Reflect.setProperty(member, f, fv + delta);
							if (Std.isOfType(member, objects.StrumNote))
							{
								var snG2:objects.StrumNote = cast member;
								if (f == 'x' && !Math.isNaN(snG2.vsliceBaseX)) snG2.vsliceBaseX += delta;
								else if (f == 'y' && !Math.isNaN(snG2.vsliceBaseY)) snG2.vsliceBaseY += delta;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			return v;
		}

		if (Std.isOfType(o, objects.Character) && !hasObjectField(o, f))
		{
			var ch:objects.Character = cast o;
			var map = characterVarsMap.get(o);
			if (map == null)
			{
				map = new Map<String, Dynamic>();
				characterVarsMap.set(o, map);
			}
			map.set(f, v);
			if (Std.isOfType(ch.vsliceScript, HScript))
			{
				var chHs:HScript = cast ch.vsliceScript;
				if (chHs.exists(f))
				{
					try { chHs.set(f, v); } catch (_:Dynamic) {}
				}
			}
			try { Reflect.setField(o, f, v); } catch (_:Dynamic) {}
			return v;
		}

		if (Std.isOfType(o, flixel.sound.FlxSound))
		{
			var sndObj:flixel.sound.FlxSound = cast o;
			if (f == 'playerVolume')
			{
				sndObj.volume = (v != null) ? (cast v : Float) : 1.0;
				return sndObj.volume;
			}
			if (f == 'opponentVolume')
			{
				var vol:Float = (v != null) ? (cast v : Float) : 1.0;
				if (states.PlayState.instance != null)
				{
					states.PlayState.instance._vsliceOpponentVocalsMuted = (vol <= 0.001);
					if (states.PlayState.instance.opponentVocals != null)
						states.PlayState.instance.opponentVocals.volume = vol;
				}
				return vol;
			}
		}

		if ((f == 'camera' || f == 'cameras') && Std.isOfType(o, flixel.FlxBasic))
		{
			var fbGen:flixel.FlxBasic = cast o;
			if (f == 'camera')
			{
				if (isVSliceInterp && states.PlayState.instance != null && v == states.PlayState.instance.camHUD)
				{
					var psHud = states.PlayState.instance;
					if (psHud.noteGroup != null && psHud.members != null && !backend.VSliceModCompat.vsliceZIndexMap.exists(fbGen))
					{
						var objIdx:Int = psHud.members.indexOf(fbGen);
						var ngIdx:Int = psHud.members.indexOf(psHud.noteGroup);
						if (objIdx >= 0 && ngIdx >= 0 && objIdx < ngIdx)
						{
							// Sprite was added to PlayState before receiving camHUD and got sorted below noteGroup (e.g. VSVAMP spaceStrum).
							psHud.remove(fbGen, true);
							var insIdx:Int = psHud.members.indexOf(psHud.noteGroup);
							psHud.insert((insIdx >= 0) ? (insIdx + 1) : psHud.members.length, fbGen);
						}
					}
				}
				if (v == null || !Std.isOfType(v, flixel.FlxCamera))
				{
					@:privateAccess
					if (fbGen._cameras != null && fbGen._cameras.length > 0)
					{
						var rest:Array<flixel.FlxCamera> = fbGen._cameras.slice(1);
						var cleanRest:Array<flixel.FlxCamera> = [];
						for (c in rest)
							if (c != null) cleanRest.push(c);
						fbGen.cameras = cleanRest;
					}
					else
					{
						fbGen.cameras = [];
					}
					return v;
				}
			}
			else if (Std.isOfType(v, Array))
			{
				var rawCams:Array<Dynamic> = cast v;
				var hasInvalid = false;
				for (c in rawCams)
				{
					if (c == null || !Std.isOfType(c, flixel.FlxCamera))
					{
						hasInvalid = true;
						break;
					}
				}
				if (hasInvalid)
				{
					var cleanCams:Array<flixel.FlxCamera> = [];
					for (c in rawCams)
						if (c != null && Std.isOfType(c, flixel.FlxCamera))
							cleanCams.push(cast c);
					fbGen.cameras = cleanCams;
					return cleanCams;
				}
			}
		}

		if ((Std.isOfType(o, openfl.display.Shader) || Std.isOfType(o, flixel.addons.display.FlxRuntimeShader)) && !isCoreShaderProperty(f) && !hasObjectField(o, f))
		{
			var map = shaderUniformMap.get(o);
			if (map == null)
			{
				map = new Map<String, Dynamic>();
				shaderUniformMap.set(o, map);
			}
			map.set(f, v);

			if (Std.isOfType(o, flixel.addons.display.FlxRuntimeShader))
			{
				var shader:flixel.addons.display.FlxRuntimeShader = cast o;
				if (Std.isOfType(v, Bool))
				{
					try { shader.setBool(f, v == true); } catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, Float) || Std.isOfType(v, Int))
				{
					try
					{
						var fv:Float = v;
						shader.setFloat(f, fv);
					}
					catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, Array))
				{
					try
					{
						var dyn:Array<Dynamic> = cast v;
						if (dyn.length > 0 && Std.isOfType(dyn[0], Bool))
							shader.setBoolArray(f, [for (x in dyn) x == true]);
						else
						{
							var clean:Array<Float> = [];
							for (x in dyn)
							{
								if (Std.isOfType(x, Float) || Std.isOfType(x, Int))
								{
									var fx:Float = x;
									clean.push(fx);
								}
							}
							shader.setFloatArray(f, clean);
						}
					}
					catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, openfl.display.BitmapData))
				{
					try { shader.setSampler2D(f, cast v); } catch (_:Dynamic) {}
				}
			}
			else
			{
				var sh:openfl.display.Shader = cast o;
				try
				{
					var shData:Dynamic = sh.data;
					var prop:Dynamic = (shData != null) ? Reflect.field(shData, f) : null;
					if (prop != null)
					{
						if (Std.isOfType(v, openfl.display.BitmapData))
							Reflect.setField(prop, 'input', v);
						else if (Std.isOfType(v, Array))
							Reflect.setField(prop, 'value', v);
						else
							Reflect.setField(prop, 'value', [v]);
					}
				}
				catch (_:Dynamic) {}
			}
			return v;
		}

		if (isVSliceInterp && o != null && Reflect.hasField(o, '__vsliceCustomClassPath') && Reflect.hasField(o, '__vsliceCustomClassName'))
		{
			var stHs = HScript.getVSliceCustomStaticClass(
				Std.string(Reflect.field(o, '__vsliceCustomClassName')),
				Std.string(Reflect.field(o, '__vsliceCustomClassPath')));
			if (stHs != null)
			{
				stHs.set(f, v);
				return v;
			}
		}

		if ((Std.isOfType(o, backend.VSliceModCompat.VSliceSprite) || Std.isOfType(o, backend.VSliceModCompat.VSliceSpriteGroup) || Std.isOfType(o, backend.VSliceModCompat.VSliceFunkinGroup)) && !hasObjectField(o, f))
		{
			var scriptObj:Dynamic = Std.isOfType(o, backend.VSliceModCompat.VSliceSprite)
				? (cast(o, backend.VSliceModCompat.VSliceSprite)).vsliceScript
				: (Std.isOfType(o, backend.VSliceModCompat.VSliceSpriteGroup)
					? (cast(o, backend.VSliceModCompat.VSliceSpriteGroup)).vsliceScript
					: (cast(o, backend.VSliceModCompat.VSliceFunkinGroup)).vsliceScript);
			if (Std.isOfType(scriptObj, psychlua.HScript))
			{
				var vsHs:psychlua.HScript = cast scriptObj;
				if (vsHs.exists('set_' + f))
				{
					var setter:Dynamic = vsHs.get('set_' + f);
					if (Reflect.isFunction(setter))
						return Reflect.callMethod(null, setter, [v]);
				}
				vsHs.set(f, v);
				return v;
			}
		}

		if (Std.isOfType(o, psychlua.HScript))
		{
			var hs:psychlua.HScript = cast o;
			if (hs.exists('set_' + f))
			{
				var setter:Dynamic = hs.get('set_' + f);
				if (Reflect.isFunction(setter))
					return Reflect.callMethod(null, setter, [v]);
			}
			hs.set(f, v);
			return v;
		}

		#if VIDEOS_ALLOWED
		if (Std.isOfType(o, hxvlc.openfl.Video))
		{
			if (f == 'volumeAdjust')
			{
				if (v != null && (Std.isOfType(v, Float) || Std.isOfType(v, Int)))
				{
					var va:Float = v * 1.0;
					if (!Math.isNaN(va))
						hxvlc.flixel.FlxVideoSprite.applyBitmapVolumeAdjust(cast o, va);
				}
				return v;
			}
			if (f == 'time' && v != null && (Std.isOfType(v, Float) || Std.isOfType(v, Int)))
			{
				var ms:Float = v * 1.0;
				if (Math.isNaN(ms) || ms < 0) ms = 0;
				try { cast(o, hxvlc.openfl.Video).time = haxe.Int64.ofInt(Std.int(ms)); } catch (_:Dynamic) {}
				return v;
			}
		}
		#end

		try {
			return super.set(o, f, v);
		} catch (_:Dynamic) {
			return v;
		}
	}

	override function fcall(o:Dynamic, funcToRun:String, args:Array<Dynamic>):Dynamic {
		if (ClientPrefs.data != null && ClientPrefs.data.gameplaySettings != null && o == ClientPrefs.data.gameplaySettings)
		{
			if (funcToRun == 'clear') return null;
			if ((funcToRun == 'set' || funcToRun == 'remove') && args != null && args.length >= 1 && Std.string(args[0]).toLowerCase() == 'portkeys')
				return null;
		}
		if ((funcToRun == 'getPixel32' || funcToRun == 'getPixel') && Std.isOfType(o, openfl.display.BitmapData))
		{
			var bmpPx:openfl.display.BitmapData = cast o;
			var pxX:Int = (args != null && args.length > 0 && args[0] != null) ? Std.int(args[0]) : 0;
			var pxY:Int = (args != null && args.length > 1 && args[1] != null) ? Std.int(args[1]) : 0;
			return Paths.readBitmapPixel(bmpPx, pxX, pxY, funcToRun == 'getPixel32');
		}
		if (o == String && funcToRun == 'fromCharCode')
		{
			if (args == null || args.length < 1 || args[0] == null) return '';
			return String.fromCharCode(Std.int(args[0]));
		}
		if (o == StringTools)
		{
			if (funcToRun == 'contains')
			{
				if (args == null || args.length < 2 || args[0] == null || args[1] == null)
					return false;
				return Std.string(args[0]).indexOf(Std.string(args[1])) != -1;
			}
			if (funcToRun == 'stripSuffix')
			{
				if (args == null || args.length < 1 || args[0] == null) return '';
				var s:String = Std.string(args[0]);
				var suf:String = (args.length > 1 && args[1] != null) ? Std.string(args[1]) : '';
				return (suf.length > 0 && StringTools.endsWith(s, suf)) ? s.substr(0, s.length - suf.length) : s;
			}
			if (funcToRun == 'stripPrefix')
			{
				if (args == null || args.length < 1 || args[0] == null) return '';
				var s:String = Std.string(args[0]);
				var pre:String = (args.length > 1 && args[1] != null) ? Std.string(args[1]) : '';
				return (pre.length > 0 && StringTools.startsWith(s, pre)) ? s.substr(pre.length) : s;
			}
		}
		if (funcToRun == 'playNoteSplash' && states.PlayState.instance != null
			&& (o == states.PlayState.instance.opponentStrums || o == states.PlayState.instance.playerStrums))
		{
			var psSplash = states.PlayState.instance;
			var isOppStrum = (o == psSplash.opponentStrums);
			// Online already spawns remote splashes via ClientPrefs.data.onlineOpponentNoteSplashes
			if (psSplash.isOnlineMatch() && (isOppStrum == psSplash.onlinePlaysAsBF()))
				return null;
			if (!isOppStrum && args != null && args.length > 1 && args[1] != null)
				return null; // Local player note splashes are already handled by PlayState.popUpScore
			var dirSplash:Int = (args != null && args.length > 0 && args[0] != null) ? Std.int(args[0]) : 0;
			var grpSplash = isOppStrum ? psSplash.opponentStrums : psSplash.playerStrums;
			if (grpSplash != null && dirSplash >= 0 && dirSplash < grpSplash.length)
			{
				var strumSpr = grpSplash.members[dirSplash];
				if (strumSpr != null && strumSpr.visible && strumSpr.alpha > 0.1 && !ClientPrefs.data.hideHud && ClientPrefs.data.splashAlpha > 0)
				{
					var realNote:objects.Note = (args != null && args.length > 1 && Std.isOfType(args[1], objects.Note)) ? cast args[1] : null;
					if (realNote == null || realNote.noteSplashData == null || !realNote.noteSplashData.disabled)
						psSplash.spawnNoteSplash(strumSpr.x, strumSpr.y, dirSplash, realNote, strumSpr);
				}
			}
			return null;
		}
		if (HScript.isOnlineSandboxed())
		{
			if ((funcToRun == 'openURL' || funcToRun == 'getURL' || funcToRun == 'browserLoad' || funcToRun == 'openFolder'
				|| funcToRun == 'command' || funcToRun == 'exit' || funcToRun == 'saveContent' || funcToRun == 'saveBytes'
				|| funcToRun == 'deleteFile' || funcToRun == 'deleteDirectory' || funcToRun == 'createDirectory')
				&& (o == flixel.FlxG || o == openfl.Lib || o == backend.CoolUtil #if sys || o == Sys || o == sys.io.File || o == sys.FileSystem #end))
			{
				trace('[OnlineSandbox] Blocked HScript call: $funcToRun');
				return null;
			}
		}
		if (funcToRun == 'copyFrom' && args != null && args.length == 1
			&& Std.isOfType(o, flixel.animation.FlxAnimationController)
			&& Std.isOfType(args[0], flixel.animation.FlxAnimationController))
		{
			// avoid destroying & cloning 60+ FlxAnimation objects 144x/sec when frames & anims already match
			var dstCtrl:flixel.animation.FlxAnimationController = cast o;
			var srcCtrl:flixel.animation.FlxAnimationController = cast args[0];
			@:privateAccess {
				var dstSpr = dstCtrl._sprite;
				var srcSpr = srcCtrl._sprite;
				var srcCur = srcCtrl.curAnim;
				if (dstSpr != null && srcSpr != null
					&& (dstSpr.frames == srcSpr.frames || (dstSpr.graphic != null && dstSpr.graphic == srcSpr.graphic))
					&& dstCtrl._animations != null && srcCtrl._animations != null
					&& srcCur != null && dstCtrl._animations.exists(srcCur.name))
				{
					var dstCur = dstCtrl.curAnim;
					if (dstCur == null || dstCur.name != srcCur.name)
						dstCtrl.play(srcCur.name, true, srcCur.reversed, srcCur.curFrame);
					else
					{
						dstCur.curFrame = srcCur.curFrame;
						dstCur.paused = srcCur.paused;
						dstCur.reversed = srcCur.reversed;
					}
					return dstCtrl;
				}
			}
		}
		if (o != null && args != null && args.length > 0 && args[0] != null)
		{
			if ((funcToRun == 'add' || funcToRun == 'addOnce') && isGlobalFlxGSignal(o))
			{
				if (_registeredSignals == null) _registeredSignals = [];
				var alreadyTracked = false;
				for (entry in _registeredSignals)
					if (entry.sig == o && entry.fn == args[0]) { alreadyTracked = true; break; }
				if (!alreadyTracked)
					_registeredSignals.push({sig: o, fn: args[0]});
			}
			else if (funcToRun == 'remove' && _registeredSignals != null)
			{
				var ri:Int = _registeredSignals.length - 1;
				while (ri >= 0)
				{
					var entry = _registeredSignals[ri];
					if (entry.sig == o && entry.fn == args[0])
						_registeredSignals.splice(ri, 1);
					ri--;
				}
			}
		}
		if (funcToRun == 'setFilters')
		{
			if (o == null) return null;
			var rawF:Array<openfl.filters.BitmapFilter> = null;
			var shadersEnabled:Bool = (ClientPrefs.data == null || ClientPrefs.data.shaders);
			if (args != null && args.length > 0 && Std.isOfType(args[0], Array))
			{
				rawF = [];
				for (item in (cast args[0] : Array<Dynamic>))
					if (Std.isOfType(item, openfl.filters.BitmapFilter)
						&& (shadersEnabled || !Std.isOfType(item, openfl.filters.ShaderFilter)))
						rawF.push(cast item);
				if (rawF.length == 0) rawF = null;
			}
			if (Std.isOfType(o, flixel.FlxCamera))
			{
				var cam:flixel.FlxCamera = cast o;
				cam.setFilters(rawF);
				return null;
			}
			if (Std.isOfType(o, flixel.FlxGame))
			{
				var gameObj:flixel.FlxGame = cast o;
				gameObj.setFilters(rawF);
				gameObj.filters = (rawF != null && rawF.length > 0 && gameObj.filtersEnabled) ? rawF : null;
				return null;
			}
			if (Std.isOfType(o, openfl.display.DisplayObject))
			{
				var disp:openfl.display.DisplayObject = cast o;
				disp.filters = rawF;
				return null;
			}
		}

		if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null
			&& o == states.PlayState.instance.camFollow && (funcToRun == 'setPosition' || funcToRun == 'set'))
		{
			var psCam = states.PlayState.instance;
			var extCls = (ownerScript != null) ? ownerScript.vsliceExtendsClass : null;
			if (psCam.startedCountdown || !psCam.startingSong || extCls == 'Module' || extCls == 'ScriptedModule' || extCls == 'Song' || extCls == 'ScriptedSong')
				psCam._vsliceScriptOwnsCameraFollow = true;
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && Std.isOfType(o, psychlua.HScript))
		{
			var hs:psychlua.HScript = cast o;
			if (funcToRun == 'scriptCall')
			{
				var fnName:String = (args != null && args.length > 0 && args[0] != null) ? Std.string(args[0]) : '';
				var fnArgs:Array<Dynamic> = (args != null && args.length > 1 && Std.isOfType(args[1], Array)) ? cast args[1] : [];
				return hs.scriptCall(fnName, fnArgs);
			}
			if (hs.exists(funcToRun))
			{
				if (funcToRun == 'executeAttack' && hs.scriptedIds != null && hs.scriptedIds.contains('SawbladeAndDodgeModule'))
				{
					@:privateAccess
					if (Std.isOfType(hs.interp, CustomInterp))
					{
						var ci:CustomInterp = cast hs.interp;
						ci.onSawExecuteAttack((args != null && args.length > 0 && args[0] != null) ? Std.parseFloat(Std.string(args[0])) : 0.25);
					}
				}
				return hs.scriptCall(funcToRun, args);
			}
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null && o != null)
		{
			var psGuard = states.PlayState.instance;
			if (funcToRun == 'destroy' && (o == psGuard.playerStrums || o == psGuard.opponentStrums || o == psGuard.strumLineNotes))
				return null;
			if ((funcToRun == 'add' || funcToRun == 'insert') && (o == psGuard || Std.isOfType(o, psychlua.HScript)) && args != null && args.length > 0)
			{
				var addedObj:Dynamic = (funcToRun == 'insert' && args.length > 1) ? args[1] : args[0];
				if (addedObj == psGuard.playerStrums || addedObj == psGuard.opponentStrums || addedObj == psGuard.strumLineNotes
					|| backend.VSliceModCompat.VSliceStageCharactersMap.isLockedReplacement(addedObj))
					return addedObj;
				if (o == psGuard && (addedObj == null || Std.isOfType(addedObj, backend.VSliceModCompat.VSliceStageProxy) || !Std.isOfType(addedObj, flixel.FlxBasic)))
					return addedObj;
				if (o == psGuard && psGuard.camHUD != null && Std.isOfType(addedObj, flixel.FlxBasic))
				{
					var isHudMember:Bool = (addedObj == psGuard.iconP1 || addedObj == psGuard.iconP2
						|| addedObj == psGuard.healthBar || (psGuard.healthBar != null && addedObj == psGuard.healthBar.bg)
						|| addedObj == psGuard.scoreTxt || addedObj == psGuard.botplayTxt
						|| addedObj == psGuard.timeBar || addedObj == psGuard.timeTxt);
					if (isHudMember)
					{
						var hudBasic:flixel.FlxBasic = cast addedObj;
						@:privateAccess if (hudBasic._cameras == null || hudBasic._cameras.length == 0 || hudBasic._cameras == flixel.FlxCamera._defaultCameras)
							hudBasic.cameras = [psGuard.camHUD];
					}
				}
			}
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o != null && funcToRun == 'destroy' && Std.isOfType(o, flixel.FlxBasic))
		{
			try { backend.VSliceModCompat.VSliceFlxTweenUtil.cancelTweensOf(o); } catch (_:Dynamic) {}
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.util.FlxTimer && funcToRun == 'wait' && args != null && args.length >= 2)
		{
			var _vsRateW:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01) ? states.PlayState.instance.playbackRate : 1.0;
			var waitTime:Float = Std.parseFloat(Std.string(args[0]));
			if (Math.isNaN(waitTime) || waitTime < 0) waitTime = 0.0;
			else if (_vsRateW != 1.0) waitTime = waitTime / _vsRateW;
			var waitCb:Dynamic = args[1];
			return new flixel.util.FlxTimer().start(waitTime, function(_) {
				if (waitCb != null && Reflect.isFunction(waitCb))
					Reflect.callMethod(null, waitCb, []);
			});
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o != null && Std.isOfType(o, flixel.util.FlxTimer) && funcToRun == 'start' && args != null && args.length >= 1)
		{
			var _vsRateS:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01) ? states.PlayState.instance.playbackRate : 1.0;
			if (_vsRateS != 1.0)
			{
				var tmVal:Float = Std.parseFloat(Std.string(args[0]));
				if (!Math.isNaN(tmVal) && tmVal > 0)
				{
					var _tmCb:Dynamic = (args.length >= 2) ? args[1] : null;
					var _tmLoops:Null<Int> = (args.length >= 3 && args[2] != null) ? Std.parseInt(Std.string(args[2])) : 1;
					if (_tmLoops == null) _tmLoops = 1;
					return cast(o, flixel.util.FlxTimer).start(tmVal / _vsRateS, function(t:flixel.util.FlxTimer) {
						if (_tmCb != null && Reflect.isFunction(_tmCb))
							Reflect.callMethod(null, _tmCb, [t]);
					}, _tmLoops);
				}
			}
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxTween && funcToRun == 'num' && args != null && args.length >= 3)
		{
			var _vsRateN:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01) ? states.PlayState.instance.playbackRate : 1.0;
			if (_vsRateN != 1.0)
			{
				var nDur:Float = Std.parseFloat(Std.string(args[2]));
				var nArgs = args.copy();
				if (!Math.isNaN(nDur) && nDur > 0) nArgs[2] = nDur / _vsRateN;
				if (nArgs.length >= 4 && nArgs[3] != null && Reflect.isObject(nArgs[3]))
				{
					var nOpts:Dynamic = {};
					for (k in Reflect.fields(nArgs[3]))
						Reflect.setField(nOpts, k, Reflect.field(nArgs[3], k));
					var nsdObj:Dynamic = Reflect.field(nOpts, 'startDelay');
					var nsdVal:Float = (nsdObj != null) ? Std.parseFloat(Std.string(nsdObj)) : 0.0;
					if (!Math.isNaN(nsdVal) && nsdVal > 0) Reflect.setField(nOpts, 'startDelay', nsdVal / _vsRateN);
					nArgs[3] = nOpts;
				}
				var _nFrom:Float = Std.parseFloat(Std.string(nArgs[0]));
				var _nTo:Float = Std.parseFloat(Std.string(nArgs[1]));
				var _nDur:Float = Std.parseFloat(Std.string(nArgs[2]));
				var _nOpts:Dynamic = (nArgs.length >= 4) ? nArgs[3] : null;
				var _nFn:Dynamic = (nArgs.length >= 5) ? nArgs[4] : null;
				return flixel.tweens.FlxTween.num(_nFrom, _nTo, _nDur, cast _nOpts, _nFn != null ? function(v:Float) {
					if (Reflect.isFunction(_nFn)) Reflect.callMethod(null, _nFn, [v]);
				} : null);
			}
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxTween && funcToRun == 'cancelTweensOf' && args != null && args.length >= 1)
		{
			var fp:Array<String> = (args.length >= 2 && Std.isOfType(args[1], Array)) ? cast args[1] : null;
			backend.VSliceModCompat.VSliceFlxTweenUtil.cancelTweensOf(args[0], fp);
			return null;
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxTween && funcToRun == 'completeTweensOf' && args != null && args.length >= 1)
		{
			var fp:Array<String> = (args.length >= 2 && Std.isOfType(args[1], Array)) ? cast args[1] : null;
			backend.VSliceModCompat.VSliceFlxTweenUtil.completeTweensOf(args[0], fp);
			return null;
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && o == flixel.tweens.FlxTween && funcToRun == 'tween' && args != null && args.length >= 3)
		{
			var opts:Dynamic = (args.length > 3) ? args[3] : null;
			if (args.length > 4)
			{
				opts = {};
				for (ai in 3...args.length)
				{
					var optObj:Dynamic = args[ai];
					if (optObj != null)
					{
						for (k in Reflect.fields(optObj))
							Reflect.setField(opts, k, Reflect.field(optObj, k));
					}
				}
			}
			if (args[0] != null && Std.isOfType(args[0], flixel.group.FlxGroup.FlxTypedGroup) && args[1] != null
				&& (Reflect.hasField(args[1], 'alpha') || Reflect.hasField(args[1], 'x') || Reflect.hasField(args[1], 'y')))
			{
				var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast args[0];
				var propsObj:Dynamic = args[1];
				var hasAlpha:Bool = Reflect.hasField(propsObj, 'alpha');
				var hasX:Bool = Reflect.hasField(propsObj, 'x');
				var hasY:Bool = Reflect.hasField(propsObj, 'y');

				var startAlpha = 1.0;
				var minX:Float = Math.POSITIVE_INFINITY;
				var minY:Float = Math.POSITIVE_INFINITY;
				var maxR:Float = Math.NEGATIVE_INFINITY;
				var memberBaseX:Array<Float> = [];
				var memberBaseY:Array<Float> = [];
				var memberBaseVSliceX:Array<Float> = [];
				var memberBaseVSliceY:Array<Float> = [];
				var membersRef:Array<Dynamic> = [];
				for (m in grp.members)
				{
					if (m == null) continue;
					membersRef.push(m);
					if (hasAlpha)
					{
						try {
							var ma:Dynamic = Reflect.getProperty(m, 'alpha');
							if (ma != null && startAlpha == 1.0) startAlpha = cast ma;
						} catch (_:Dynamic) {}
					}
					var mx = 0.0;
					var my = 0.0;
					var mw = 0.0;
					try {
						var rx:Dynamic = Reflect.getProperty(m, 'x');
						if (rx != null) mx = Std.parseFloat(Std.string(rx));
						var ry:Dynamic = Reflect.getProperty(m, 'y');
						if (ry != null) my = Std.parseFloat(Std.string(ry));
						var rw:Dynamic = Reflect.getProperty(m, 'width');
						if (rw != null) mw = Std.parseFloat(Std.string(rw));
					} catch (_:Dynamic) {}
					if (Math.isNaN(mx)) mx = 0.0;
					if (Math.isNaN(my)) my = 0.0;
					if (Math.isNaN(mw)) mw = 0.0;
					memberBaseX.push(mx);
					memberBaseY.push(my);
					if (Std.isOfType(m, objects.StrumNote))
					{
						var snBase:objects.StrumNote = cast m;
						memberBaseVSliceX.push(snBase.vsliceBaseX);
						memberBaseVSliceY.push(snBase.vsliceBaseY);
					}
					else
					{
						memberBaseVSliceX.push(Math.NaN);
						memberBaseVSliceY.push(Math.NaN);
					}
					if (mx < minX) minX = mx;
					if (my < minY) minY = my;
					if (mx + mw > maxR) maxR = mx + mw;
				}
				if (minX == Math.POSITIVE_INFINITY) minX = 0.0;
				if (minY == Math.POSITIVE_INFINITY) minY = 0.0;

				var proxy:Dynamic = {};
				var targetVals:Dynamic = {};
				if (hasAlpha)
				{
					var tA:Float = Std.parseFloat(Std.string(Reflect.field(propsObj, 'alpha')));
					if (Math.isNaN(tA)) tA = 1.0;
					proxy.alpha = startAlpha;
					targetVals.alpha = tA;
				}
				if (hasX)
				{
					var tX:Float = Std.parseFloat(Std.string(Reflect.field(propsObj, 'x')));
					if (Math.isNaN(tX)) tX = minX;
					if (maxR > minX && states.PlayState.instance != null
						&& (grp == states.PlayState.instance.playerStrums || grp == states.PlayState.instance.opponentStrums)
						&& states.PlayState.instance.camHUD != null && states.PlayState.instance.camHUD.width > 0
						&& states.PlayState.instance.camHUD.width < flixel.FlxG.width - 2)
					{
						var grpW = Math.max(0.0, maxR - minX);
						if (Math.abs(tX - (flixel.FlxG.width - grpW) * 0.5) <= 4.0)
							tX = (states.PlayState.instance.camHUD.width - grpW) * 0.5;
					}
					proxy.x = minX;
					targetVals.x = tX;
				}
				if (hasY)
				{
					var tY:Float = Std.parseFloat(Std.string(Reflect.field(propsObj, 'y')));
					if (Math.isNaN(tY)) tY = minY;
					proxy.y = minY;
					targetVals.y = tY;
				}

				if (hasAlpha) backend.VSliceModCompat.VSliceFlxTweenUtil.cancelGroupAlphaTweens(grp, ['alpha']);
				var durVal:Float = Std.parseFloat(Std.string(args[2]));
				var startDelayObj:Dynamic = (opts != null) ? Reflect.field(opts, 'startDelay') : null;
				var startDelayVal:Float = (startDelayObj != null) ? Std.parseFloat(Std.string(startDelayObj)) : 0.0;
				var applyGroupProxy = function():Void {
					var dx:Float = hasX ? (proxy.x - minX) : 0.0;
					var dy:Float = hasY ? (proxy.y - minY) : 0.0;
					for (mi in 0...membersRef.length)
					{
						var m = membersRef[mi];
						if (m == null) continue;
						try {
							if (hasAlpha) Reflect.setProperty(m, 'alpha', proxy.alpha);
							if (hasX) Reflect.setProperty(m, 'x', memberBaseX[mi] + dx);
							if (hasY) Reflect.setProperty(m, 'y', memberBaseY[mi] + dy);
							if (Std.isOfType(m, objects.StrumNote))
							{
								var snG:objects.StrumNote = cast m;
								if (hasX && !Math.isNaN(memberBaseVSliceX[mi])) snG.vsliceBaseX = memberBaseVSliceX[mi] + dx;
								if (hasY && !Math.isNaN(memberBaseVSliceY[mi])) snG.vsliceBaseY = memberBaseVSliceY[mi] + dy;
							}
						} catch (_:Dynamic) {}
					}
					if (hasX && states.PlayState.instance != null
						&& (grp == states.PlayState.instance.playerStrums || grp == states.PlayState.instance.opponentStrums))
					{
						var isPlrGrp = (grp == states.PlayState.instance.playerStrums);
						var scPt = isPlrGrp ? states.PlayState.instance.vslicePlayerStrumScale : states.PlayState.instance.vsliceOppStrumScale;
						if (scPt != null && Math.abs(scPt.x - 1.0) > 0.0005)
							states.PlayState.instance.applyVSliceStrumlineScale(isPlrGrp, scPt.x, scPt.y);
					}
				};
				if (!Math.isNaN(durVal) && durVal <= 0 && (Math.isNaN(startDelayVal) || startDelayVal <= 0))
				{
					if (hasAlpha) proxy.alpha = targetVals.alpha;
					if (hasX) proxy.x = targetVals.x;
					if (hasY) proxy.y = targetVals.y;
					applyGroupProxy();
				}
				var userOnUpdate:Dynamic = (opts != null) ? Reflect.field(opts, 'onUpdate') : null;
				var wrappedOpts:Dynamic = {};
				if (opts != null)
				{
					for (k in Reflect.fields(opts))
						Reflect.setField(wrappedOpts, k, Reflect.field(opts, k));
				}
				Reflect.setField(wrappedOpts, 'onUpdate', function(tw:flixel.tweens.FlxTween):Void {
					applyGroupProxy();
					if (userOnUpdate != null)
					{
						try { Reflect.callMethod(null, userOnUpdate, [tw]); } catch (_:Dynamic) {}
					}
				});
				var _vsRateG:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01) ? states.PlayState.instance.playbackRate : 1.0;
				var _twDurG:Float = Std.parseFloat(Std.string(args[2]));
				if (Math.isNaN(_twDurG) || _twDurG < 0) _twDurG = 0.0;
				else if (_vsRateG != 1.0) _twDurG = _twDurG / _vsRateG;
				if (_vsRateG != 1.0 && wrappedOpts != null && Reflect.hasField(wrappedOpts, 'startDelay'))
				{
					var _gsd:Float = Std.parseFloat(Std.string(Reflect.field(wrappedOpts, 'startDelay')));
					if (!Math.isNaN(_gsd) && _gsd > 0) Reflect.setField(wrappedOpts, 'startDelay', _gsd / _vsRateG);
				}
				var groupTw:flixel.tweens.FlxTween = flixel.tweens.FlxTween.tween(proxy, targetVals, _twDurG, wrappedOpts);
				if (hasAlpha)
					backend.VSliceModCompat.VSliceFlxTweenUtil.registerGroupAlphaTween(grp, groupTw);
				else
					backend.VSliceModCompat.VSliceFlxTweenUtil.registerGroupPropTween(grp, groupTw);
				return groupTw;
			}
			var tweenProps:Dynamic = args[1];
			if (Std.isOfType(args[0], flixel.FlxCamera) && tweenProps != null && Reflect.hasField(tweenProps, 'scrollAngle'))
			{
				var remappedProps:Dynamic = {};
				for (k in Reflect.fields(tweenProps))
				{
					if (k == 'scrollAngle')
						Reflect.setField(remappedProps, 'angle', Reflect.field(tweenProps, k));
					else
						Reflect.setField(remappedProps, k, Reflect.field(tweenProps, k));
				}
				tweenProps = remappedProps;
			}
			if (args[0] != null && !Std.isOfType(args[0], flixel.group.FlxGroup.FlxTypedGroup) && tweenProps != null)
			{
				var sdObj:Dynamic = (opts != null) ? Reflect.field(opts, 'startDelay') : null;
				var sdVal:Float = (sdObj != null) ? Std.parseFloat(Std.string(sdObj)) : 0.0;
				if (Math.isNaN(sdVal) || sdVal <= 0)
				{
					var tweenFields:Array<String> = Reflect.fields(tweenProps);
					if (tweenFields != null && tweenFields.length > 0)
						flixel.tweens.FlxTween.cancelTweensOf(args[0], tweenFields);
				}
			}
			var _vsRateT:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01) ? states.PlayState.instance.playbackRate : 1.0;
			var _twDurT:Float = Std.parseFloat(Std.string(args[2]));
			if (Math.isNaN(_twDurT) || _twDurT < 0) _twDurT = 0.0;
			else if (_vsRateT != 1.0) _twDurT = _twDurT / _vsRateT;
			var _twOptsT:Dynamic = opts;
			if (_vsRateT != 1.0 && opts != null && Reflect.isObject(opts) && Reflect.hasField(opts, 'startDelay'))
			{
				var _tsd:Float = Std.parseFloat(Std.string(Reflect.field(opts, 'startDelay')));
				if (!Math.isNaN(_tsd) && _tsd > 0)
				{
					_twOptsT = {};
					for (k in Reflect.fields(opts))
						Reflect.setField(_twOptsT, k, Reflect.field(opts, k));
					Reflect.setField(_twOptsT, 'startDelay', _tsd / _vsRateT);
				}
			}
			if (args[0] != null && Std.isOfType(args[0], flixel.addons.display.FlxRuntimeShader) && tweenProps != null)
				return backend.VSliceModCompat.VSliceFunkinTween.createShaderTween(args[0], tweenProps, _twDurT, _twOptsT);
			return flixel.tweens.FlxTween.tween(args[0], tweenProps, _twDurT, _twOptsT);
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && funcToRun == 'screenCenter' && Std.isOfType(o, backend.VSliceModCompat.VSliceSprite))
		{
			var axes:flixel.util.FlxAxes = (args != null && args.length > 0 && args[0] != null) ? cast args[0] : flixel.util.FlxAxes.XY;
			return cast(o, backend.VSliceModCompat.VSliceSprite).vsliceScreenCenter(axes);
		}
		if (backend.VSliceModCompat.isActive() && funcToRun == 'screenCenter' && Std.isOfType(o, flixel.FlxObject))
		{
			var obj:flixel.FlxObject = cast o;
			var axes:flixel.util.FlxAxes = (args != null && args.length > 0 && args[0] != null) ? cast args[0] : flixel.util.FlxAxes.XY;
			if (axes.x)
			{
				var targetW:Float = (backend.WidescreenUtil.isWide() && states.PlayState.instance != null
					&& (obj.cameras == null || obj.cameras.length == 0 || Std.isOfType(obj.cameras[0], backend.WidescreenUtil.WideHudCamera)))
					? states.PlayState.getHudWidth()
					: flixel.FlxG.width;
				obj.x = (targetW - obj.width) / 2;
			}
			if (axes.y)
				obj.y = (flixel.FlxG.height - obj.height) / 2;
			return obj;
		}
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && Std.isOfType(o, flixel.FlxCamera))
		{
			var cam:flixel.FlxCamera = cast o;
			if (funcToRun == 'stopFlash')
			{
				@:privateAccess cam._fxFlashAlpha = 0.0;
				return null;
			}
			if (funcToRun == 'stopShake')
			{
				@:privateAccess cam._fxShakeDuration = 0.0;
				return null;
			}
			if (funcToRun == 'shake' && args != null && args.length == 3 && (Std.isOfType(args[2], Int) || Std.isOfType(args[2], Float)))
			{
				cam.shake(args[0], args[1], null, true, cast Std.int(args[2]));
				return null;
			}
		}

		if ((o == flixel.FlxG.keys || Std.isOfType(o, flixel.input.keyboard.FlxKeyboard)) && (funcToRun == 'anyJustPressed' || funcToRun == 'anyPressed' || funcToRun == 'anyJustReleased'))
		{
			var keys:Dynamic = (args != null && args.length > 0) ? args[0] : null;
			if (keys == null || !Std.isOfType(keys, Array)) return false;
			var typed:Array<flixel.input.keyboard.FlxKey> = [];
			var len = 0;
			try { len = keys.length; } catch (_:Dynamic) { return false; }
			for (i in 0...len)
			{
				var k:Dynamic = keys[i];
				if (k == null) continue;
				var ki = Std.int(k);
				if (ki > 0) typed.push(cast ki);
			}
			if (typed.length == 0) return false;
			var psKeys = states.PlayState.instance;
			var blockLocalBfMech:Bool = (psKeys != null && psKeys.isOnlineMatch() && !psKeys.onlinePlaysAsBF() && psKeys.onlineForcedSingleSide == 0);
			if (funcToRun == 'anyJustPressed')
			{
				if (psKeys != null && psKeys.shouldMirrorRemoteBfMechInput())
				{
					for (tk in typed)
					{
						if (tk == flixel.input.keyboard.FlxKey.SPACE && psKeys.isOnlineRemoteBfMechKey('SPACE', true))
							return true;
						if (tk == flixel.input.keyboard.FlxKey.SHIFT && psKeys.isOnlineRemoteBfMechKey('SHIFT', true))
							return true;
					}
				}
				var localTyped:Array<flixel.input.keyboard.FlxKey> = blockLocalBfMech
					? typed.filter(function(k) return k != flixel.input.keyboard.FlxKey.SPACE && k != flixel.input.keyboard.FlxKey.SHIFT)
					: typed;
				if (localTyped.length == 0) return false;
				for (tk in localTyped)
				{
					if (flixel.FlxG.keys.checkStatus(tk, JUST_PRESSED))
						return true;
				}
				return flixel.FlxG.keys.anyJustPressed(localTyped);
			}
			var localOtherTyped:Array<flixel.input.keyboard.FlxKey> = blockLocalBfMech
				? typed.filter(function(k) return k != flixel.input.keyboard.FlxKey.SPACE && k != flixel.input.keyboard.FlxKey.SHIFT)
				: typed;
			if (localOtherTyped.length == 0) return false;
			if (funcToRun == 'anyPressed')
			{
				for (tk in localOtherTyped)
				{
					if (flixel.FlxG.keys.checkStatus(tk, PRESSED))
						return true;
				}
				return flixel.FlxG.keys.anyPressed(localOtherTyped);
			}
			for (tk in localOtherTyped)
			{
				if (flixel.FlxG.keys.checkStatus(tk, JUST_RELEASED))
					return true;
			}
			return flixel.FlxG.keys.anyJustReleased(localOtherTyped);
		}

		// total online anti-death / anti-restart protection: scripts may never reset/switch states
		// open GameOverSubstate, trigger death checks, or stop/replace synchronized match music during an online match
		if (states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch() && !states.PlayState.instance.endingSong)
		{
			var psGuard = states.PlayState.instance;
			if ((o == backend.MusicBeatState || o == flixel.FlxG) && (funcToRun == 'resetState' || funcToRun == 'switchState'))
			{
				trace('[HScript Online] Blocked script state change ($funcToRun) during Online match');
				return null;
			}
			if (funcToRun == 'openSubState' && args != null && args.length > 0
				&& (Std.isOfType(args[0], substates.GameOverSubstate)
					|| Std.isOfType(args[0], backend.VSliceModCompat.VSliceScriptedSubState)
					|| Std.isOfType(args[0], backend.VSliceModCompat.VSliceStickerSubState)))
				return null;
			if ((o == psGuard || Std.isOfType(o, states.PlayState)) && (funcToRun == 'doDeathCheck' || funcToRun == 'gameOver' || funcToRun == 'restartSong' || funcToRun == 'exitSong'))
				return false;
			if ((funcToRun == 'stop' || funcToRun == 'pause')
				&& ((flixel.FlxG.sound.music != null && o == flixel.FlxG.sound.music)
					|| (psGuard.vocals != null && o == psGuard.vocals)
					|| (psGuard.opponentVocals != null && o == psGuard.opponentVocals)))
				return null;
			if (o == flixel.FlxG.sound && funcToRun == 'playMusic')
				return null;
		}

		if (funcToRun == 'kill' && Std.isOfType(o, objects.Character))
		{
			var psKill = states.PlayState.instance;
			if (psKill != null && psKill.isOnlineMatch() && !psKill.endingSong)
			{
				if ((o == psKill.boyfriend && psKill.isOnlineBfSkinLocked())
					|| (o == psKill.dad && psKill.isOnlineDadSkinLocked()))
				{
					return null;
				}
			}
		}

		#if VIDEOS_ALLOWED
		if (Std.isOfType(o, hxvlc.flixel.FlxVideoSprite))
		{
			var vs:hxvlc.flixel.FlxVideoSprite = cast o;
			if (funcToRun == 'load' && args != null && args.length >= 1)
			{
				var rawLoc:String = (args[0] != null) ? Std.string(args[0]).trim() : '';
				if (rawLoc.length == 0) return false;
				var lowLoc = rawLoc.toLowerCase();
				var isUrl = lowLoc.startsWith('http://') || lowLoc.startsWith('https://') || lowLoc.startsWith('file://');
				#if sys
				if (!isUrl && !sys.FileSystem.exists(rawLoc))
				{
					var normLoc = rawLoc.replace('\\', '/');
					var resolved:String = null;
					#if MODS_ALLOWED
					if (backend.VSliceModCompat.isActive())
						resolved = backend.VSliceModCompat.findInActiveMods(normLoc);
					if (resolved == null)
					{
						var stripVid:String = normLoc;
						if (stripVid.toLowerCase().startsWith('assets/shared/')) stripVid = stripVid.substr(14);
						else if (stripVid.toLowerCase().startsWith('assets/')) stripVid = stripVid.substr(7);
						if (stripVid.toLowerCase().startsWith('videos/')) stripVid = stripVid.substr(7);
						var dotIdx:Int = stripVid.lastIndexOf('.');
						var noExt:String = (dotIdx > 0) ? stripVid.substr(0, dotIdx) : stripVid;
						var cand:String = backend.Paths.video(noExt);
						if (cand != null && sys.FileSystem.exists(cand))
							resolved = cand;
					}
					#end
					if (resolved != null && sys.FileSystem.exists(resolved))
					{
						args[0] = resolved;
					}
					else
					{
						trace('[HScript Video] Missing video file, skipping native load to prevent crash: ' + rawLoc);
						return false;
					}
				}
				#end
			}
			else if ((funcToRun == 'play' || funcToRun == 'pause' || funcToRun == 'resume') && (vs == null || vs.bitmap == null))
			{
				return false;
			}
		}
		#end

		if (funcToRun == 'loadGraphic' && Std.isOfType(o, flixel.FlxSprite) && args != null && args.length >= 1)
		{
			var sprLg:flixel.FlxSprite = cast o;
			if (destroyedBasicsMap.exists(sprLg) || sprLg.animation == null)
				return sprLg;
			if (args.length == 1 && Std.isOfType(args[0], openfl.display.BitmapData))
			{
				var bmdLg:openfl.display.BitmapData = cast args[0];
				if (bmdLg == null) return sprLg;
				if (sprLg.graphic != null && sprLg.graphic.bitmap == bmdLg && sprLg.frames != null)
					return sprLg;
			}
		}

		if (funcToRun == 'destroy' && Std.isOfType(o, flixel.FlxBasic))
		{
			var fb:flixel.FlxBasic = cast o;
			if (isVSliceInterp && states.PlayState.instance != null
				&& (fb == states.PlayState.instance.playerStrums || fb == states.PlayState.instance.opponentStrums || fb == states.PlayState.instance.strumLineNotes))
			{
				return null;
			}
			if (states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch() && !states.PlayState.instance.endingSong)
			{
				if (Std.isOfType(fb, backend.VSliceModCompat.VSliceSprite))
				{
					fb.visible = false;
					return null;
				}
				// never let a mid-song ChangeCharacter script destroy a locked online custom skin
				if ((fb == states.PlayState.instance.boyfriend && states.PlayState.instance.isOnlineBfSkinLocked())
					|| (fb == states.PlayState.instance.dad && states.PlayState.instance.isOnlineDadSkinLocked()))
				{
					return null;
				}
			}
			if (destroyedBasicsMap.exists(fb))
				return null;
			destroyedBasicsMap.set(fb, true);
			if (states.PlayState.instance != null)
			{
				try { states.PlayState.instance.remove(fb, true); } catch (_:Dynamic) {}
				if (Std.isOfType(fb, objects.Character))
				{
					var chDel:objects.Character = cast fb;
					if (states.PlayState.instance.boyfriendGroup != null)
						try { states.PlayState.instance.boyfriendGroup.remove(chDel, true); } catch (_:Dynamic) {}
					if (states.PlayState.instance.dadGroup != null)
						try { states.PlayState.instance.dadGroup.remove(chDel, true); } catch (_:Dynamic) {}
					if (states.PlayState.instance.gfGroup != null)
						try { states.PlayState.instance.gfGroup.remove(chDel, true); } catch (_:Dynamic) {}
				}
			}
			try { fb.destroy(); } catch (_:Dynamic) {}
			return null;
		}

		if (isVSliceInterp && funcToRun == 'killNote' && states.PlayState.instance != null && args != null && args.length >= 1)
		{
			var psKill = states.PlayState.instance;
			if (o == psKill.opponentStrums || o == psKill.playerStrums || o == psKill.notes
				|| Std.isOfType(o, backend.VSliceModCompat.VSliceStrumNotesProxy))
			{
				if (Std.isOfType(args[0], objects.Note))
				{
					var deadNote:objects.Note = cast args[0];
					if (deadNote.vsliceTrail != null)
					{
						try { deadNote.vsliceTrail.kill(); } catch (_:Dynamic) {}
						deadNote.vsliceTrail = null;
					}
					deadNote.active = false;
					deadNote.visible = false;
					psKill.invalidateNote(deadNote);
				}
				else if (Std.isOfType(args[0], objects.VSliceSustainTrail))
				{
					var deadTrail:objects.VSliceSustainTrail = cast args[0];
					deadTrail.kill();
				}
				return null;
			}
		}

		if (o == null)
		{
			recordNullAccess('calling', funcToRun);
			error(EInvalidAccess(funcToRun));
			return null;
		}

		if (isVSliceInterp && o != null && Reflect.hasField(o, '__vsliceCustomClassPath') && Reflect.hasField(o, '__vsliceCustomClassName'))
		{
			var stHs = HScript.getVSliceCustomStaticClass(
				Std.string(Reflect.field(o, '__vsliceCustomClassName')),
				Std.string(Reflect.field(o, '__vsliceCustomClassPath')));
			if (stHs != null && stHs.exists(funcToRun))
				return stHs.scriptCall(funcToRun, args);
		}

		if ((Std.isOfType(o, backend.VSliceModCompat.VSliceSprite) || Std.isOfType(o, backend.VSliceModCompat.VSliceSpriteGroup) || Std.isOfType(o, backend.VSliceModCompat.VSliceFunkinGroup)) && !hasObjectField(o, funcToRun))
		{
			var scriptObj:Dynamic = Std.isOfType(o, backend.VSliceModCompat.VSliceSprite)
				? (cast(o, backend.VSliceModCompat.VSliceSprite)).vsliceScript
				: (Std.isOfType(o, backend.VSliceModCompat.VSliceSpriteGroup)
					? (cast(o, backend.VSliceModCompat.VSliceSpriteGroup)).vsliceScript
					: (cast(o, backend.VSliceModCompat.VSliceFunkinGroup)).vsliceScript);
			if (Std.isOfType(scriptObj, psychlua.HScript))
			{
				var vsHs:psychlua.HScript = cast scriptObj;
				if (vsHs.exists(funcToRun))
					return vsHs.scriptCall(funcToRun, args);
			}
		}

		for (_using in usings) {
			var v = _using.call(o, funcToRun, args);
			if (v != null)
				return v;
		}

		var f = get(o, funcToRun);

		if (f == null) {
			if (isVSliceInterp && funcToRun != null && funcToRun.startsWith('set_') && funcToRun.length > 4 && args != null && args.length == 1)
			{
				var propName:String = funcToRun.substr(4);
				if (hasObjectField(o, propName))
					return set(o, propName, args[0]);
			}
			return null;
		}

		if (args == null) args = [];

		try {
			var fcallRet:Dynamic = Reflect.callMethod(o, f, args);
			if (isVSliceInterp && (funcToRun == 'revive' || funcToRun == 'kill') && Std.isOfType(o, psychlua.ModchartSprite))
			{
				var ms:psychlua.ModchartSprite = cast o;
				var psDbg = states.PlayState.instance;
				var inMem:Bool = (psDbg != null && psDbg.members != null && psDbg.members.indexOf(ms) >= 0);
				var memIdx:Int = (psDbg != null && psDbg.members != null) ? psDbg.members.indexOf(ms) : -1;
				var zVal:String = backend.VSliceModCompat.vsliceZIndexMap.exists(ms) ? Std.string(backend.VSliceModCompat.vsliceZIndexMap.get(ms)) : 'none';
				var camCount:Int = (ms.cameras != null) ? ms.cameras.length : -1;
				var onGame:Bool = (psDbg != null && ms.cameras != null && ms.cameras.contains(psDbg.camGame));
				var fltCount:Int = (psDbg != null && psDbg.camGame != null && psDbg.camGame.filters != null) ? psDbg.camGame.filters.length : 0;
				var tSec:String = (psDbg != null) ? Std.string(Math.round(backend.Conductor.songPosition / 100.0) / 10.0) : '?';
				backend.DebugTrace.code('VS:PROP', funcToRun + ' t=' + tSec + ' key=' + ms._luaImageKey + ' ex=' + ms.exists + ' al=' + ms.alive + ' vis=' + ms.visible + ' a=' + ms.alpha + ' gfx=' + (ms.graphic != null) + ' mem=' + inMem + '@' + memIdx + ' z=' + zVal + ' sh=' + (ms.shader != null) + ' cam=' + camCount + '/g=' + onGame + ' flt=' + fltCount + ' xy=' + Math.round(ms.x) + ',' + Math.round(ms.y) + ' sz=' + Math.round(ms.width) + 'x' + Math.round(ms.height));
			}
			return fcallRet;
		} catch (e:Dynamic) {
			var padded:Array<Dynamic> = args.copy();
			while (padded.length < 8)
			{
				padded.push(null);
				try {
					return Reflect.callMethod(o, f, padded);
				} catch (_:Dynamic) {}
			}
		}

		return null;
	}

	override function resolve(id: String): Dynamic {
		if (locals.exists(id)) {
			var l = locals.get(id);
			if (l != null)
				return l.r;
		}

		if (variables.exists(id)) {
			var v = variables.get(id);
			if (isVSliceInterp && v == null && variables.exists('get_' + id) && !_resolvingGetter.exists(id)) {
				var getter = variables.get('get_' + id);
				if (Reflect.isFunction(getter)) {
					_resolvingGetter.set(id, true);
					try {
						var res = Reflect.callMethod(null, getter, []);
						_resolvingGetter.remove(id);
						return res;
					} catch (e:Dynamic) {
						_resolvingGetter.remove(id);
						throw e;
					}
				}
			}
			if (v == flixel.addons.display.FlxRuntimeShader)
				return shaders.ErrorHandledShader.CompatRuntimeShader;
			return v;
		}
		if (isVSliceInterp && variables.exists('get_' + id) && !_resolvingGetter.exists(id)) {
			var getter = variables.get('get_' + id);
			if (Reflect.isFunction(getter)) {
				_resolvingGetter.set(id, true);
				try {
					var res = Reflect.callMethod(null, getter, []);
					_resolvingGetter.remove(id);
					return res;
				} catch (e:Dynamic) {
					_resolvingGetter.remove(id);
					throw e;
				}
			}
		}

		if (imports.exists(id)) {
			var v = imports.get(id);
			if (v == flixel.addons.display.FlxRuntimeShader)
				return shaders.ErrorHandledShader.CompatRuntimeShader;
			return v;
		}

		if (isVSliceInterp && id == 'super' && parentInstance != null)
			return parentInstance;

		if (isVSliceInterp && Std.isOfType(parentInstance, backend.VSliceModCompat.VSliceSprite))
		{
			var vsSpr:backend.VSliceModCompat.VSliceSprite = cast parentInstance;
			if (id == 'animation' && vsSpr.vsliceAnimProxy != null)
				return vsSpr.vsliceAnimProxy;
			if (id == 'screenCenter')
				return function(?axes:flixel.util.FlxAxes):flixel.FlxSprite return vsSpr.vsliceScreenCenter(axes);
		}

		if (isVSliceInterp && Std.isOfType(parentInstance, objects.Character))
		{
			var vChar:objects.Character = cast parentInstance;
			if (id == 'library')
				return new backend.VSliceModCompat.VSliceAnimateLibraryShim(vChar);
		}

		if(hasParentField(id)) {
			var v = Reflect.getProperty(parentInstance, id);
			return v;
		}

		// V-Slice script inheritance bridge: resolve inherited fields
		if (isVSliceInterp && backend.VSliceModCompat.isActive() && states.PlayState.instance != null && states.PlayState.instance.hscriptArray != null)
		{
			@:privateAccess
			for (otherHs in states.PlayState.instance.hscriptArray)
			{
				if (otherHs != null && otherHs.isVSliceScript && otherHs.interp != null && otherHs.interp != this && otherHs.interp.variables.exists(id))
					return otherHs.interp.variables.get(id);
			}
		}

		var resolvedClass:Dynamic = HScript.resolvePsychClass(id, '', isVSliceInterp);
		if (resolvedClass != null) return resolvedClass;

		if (isVSliceInterp && id == 'currentStage' && states.PlayState.instance != null)
		{
			return backend.VSliceModCompat.getStageProxy(backend.VSliceModCompat.activeRawStageId != null
				? backend.VSliceModCompat.activeRawStageId : states.PlayState.curStage);
		}

		if (isVSliceInterp && id == 'event' && _activeScriptEvent != null)
			return _activeScriptEvent;

		if (isVSliceInterp && backend.VSliceModCompat.isActive())
		{
			var customCls = backend.VSliceModCompat.resolveCustomClassScript(id);
			if (customCls != null)
				return { __vsliceCustomClassName: customCls.className, __vsliceCustomClassPath: customCls.path };
		}

		if (isVSliceInterp && id == '_data')
		{
			if (Std.isOfType(parentInstance, objects.Character))
				return backend.VSliceModCompat.getRawCharacterData(cast(parentInstance, objects.Character).curCharacter);
			if (scriptFilePath != null && scriptFilePath.toLowerCase().contains('/characters/'))
			{
				var stem:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(scriptFilePath));
				return backend.VSliceModCompat.getRawCharacterData(stem);
			}
			return getVSliceStageDataProxy();
		}

		error(EUnknownVariable(id));

		return null;
	}

	var _vsliceStageDataProxy:Dynamic = null;
	function getVSliceStageDataProxy():Dynamic
	{
		var psData = states.PlayState.instance;
		if (_vsliceStageDataProxy == null)
		{
			_vsliceStageDataProxy = {
				__vsliceStageData: true,
				props: null,
				characters: null,
				animations: [],
				cameraOffsets: [0.0, 0.0],
				cameraZoom: psData != null ? psData.vsliceStageBaseZoom : 1.0
			};
		}
		else if (psData != null)
		{
			Reflect.setField(_vsliceStageDataProxy, 'cameraZoom', psData.vsliceStageBaseZoom);
		}
		return _vsliceStageDataProxy;
	}

	override function cnew(cl:String, args:Array<Dynamic>):Dynamic {
		if (cl == 'FlxPoint' || cl == 'flixel.math.FlxPoint' || cl == 'VSliceFlxPoint' || cl == 'backend.VSliceModCompat.VSliceFlxPoint')
		{
			var a:Array<Dynamic> = (args != null) ? args : [];
			var px:Float = (a.length > 0 && a[0] != null) ? Std.parseFloat(Std.string(a[0])) : 0.0;
			var py:Float = (a.length > 1 && a[1] != null) ? Std.parseFloat(Std.string(a[1])) : 0.0;
			if (Math.isNaN(px)) px = 0.0;
			if (Math.isNaN(py)) py = 0.0;
			return flixel.math.FlxPoint.get(px, py);
		}

		if (isVSliceInterp && backend.VSliceModCompat.isActive() && Type.resolveClass(cl) == null && HScript.resolvePsychClass(cl, '', true) == null)
		{
			var c:Dynamic = null;
			if (locals.exists(cl)) c = locals.get(cl).r;
			if (c == null && variables.exists(cl)) c = variables.get(cl);
			if (c == null && imports.exists(cl)) c = imports.get(cl);
			// if a native Haxe class is explicitly bound in variables
			// instantiate it directly instead of shadowing it with a custom script class.
			if (c != null && Std.isOfType(c, Class))
				return super.cnew(cl, args);
			var lookupName:String = cl;
			if (c != null && Reflect.hasField(c, '__vsliceCustomClassName'))
				lookupName = Std.string(Reflect.field(c, '__vsliceCustomClassName'));
			var clsInfo = backend.VSliceModCompat.resolveCustomClassScript(lookupName);
			if (clsInfo != null)
			{
				return HScript.instantiateVSliceScriptedClass(clsInfo.className, args != null ? args : [], null);
			}
		}

		if (cl == 'FunkinCamera' || cl == 'VSliceFunkinCamera' || cl == 'backend.VSliceModCompat.VSliceFunkinCamera')
		{
			var a:Array<Dynamic> = (args != null) ? args : [];
			var cid:String = (a.length > 0 && a[0] != null) ? Std.string(a[0]) : '';
			var cx:Float = (a.length > 1 && a[1] != null) ? Std.parseFloat(Std.string(a[1])) : 0.0;
			var cy:Float = (a.length > 2 && a[2] != null) ? Std.parseFloat(Std.string(a[2])) : 0.0;
			var cw:Int = (a.length > 3 && a[3] != null) ? Std.int(Std.parseFloat(Std.string(a[3]))) : 0;
			var ch:Int = (a.length > 4 && a[4] != null) ? Std.int(Std.parseFloat(Std.string(a[4]))) : 0;
			var cz:Float = (a.length > 5 && a[5] != null) ? Std.parseFloat(Std.string(a[5])) : 0.0;
			if (Math.isNaN(cx)) cx = 0.0;
			if (Math.isNaN(cy)) cy = 0.0;
			if (Math.isNaN(cz)) cz = 0.0;
			return new backend.VSliceModCompat.VSliceFunkinCamera(cid, cx, cy, cw, ch, cz);
		}

		if (cl == 'FlxBar' || cl == 'flixel.ui.FlxBar')
		{
			var a:Array<Dynamic> = (args != null) ? args : [];
			var bx:Float = (a.length > 0 && a[0] != null) ? cast a[0] : 0.0;
			var by:Float = (a.length > 1 && a[1] != null) ? cast a[1] : 0.0;
			var bdir:flixel.ui.FlxBar.FlxBarFillDirection = (a.length > 2 && a[2] != null) ? cast a[2] : flixel.ui.FlxBar.FlxBarFillDirection.LEFT_TO_RIGHT;
			var bw:Int = (a.length > 3 && a[3] != null) ? Std.int(a[3]) : 100;
			var bh:Int = (a.length > 4 && a[4] != null) ? Std.int(a[4]) : 10;
			var bp:Dynamic = (a.length > 5) ? a[5] : null;
			var bvar:String = (a.length > 6 && a[6] != null) ? Std.string(a[6]) : '';
			var bmin:Float = (a.length > 7 && a[7] != null) ? cast a[7] : 0.0;
			var bmax:Float = (a.length > 8 && a[8] != null) ? cast a[8] : 100.0;
			var bborder:Bool = (a.length > 9 && a[9] != null) ? (a[9] == true) : false;
			return new flixel.ui.FlxBar(bx, by, bdir, bw, bh, bp, bvar, bmin, bmax, bborder);
		}

		return super.cnew(cl, args);
	}
}
#else
class HScript
{
	#if LUA_ALLOWED
	public static function implement(funk:FunkinLua) {
		funk.addLocalCallback("runHaxeCode", function(codeToRun:String, ?varsToBring:Any = null, ?funcToRun:String = null, ?funcArgs:Array<Dynamic> = null):Dynamic {
			PlayState.instance.addTextToDebug('HScript is not supported on this platform!', FlxColor.RED);
			return null;
		});
		funk.addLocalCallback("runHaxeFunction", function(funcToRun:String, ?funcArgs:Array<Dynamic> = null) {
			PlayState.instance.addTextToDebug('HScript is not supported on this platform!', FlxColor.RED);
			return null;
		});
		funk.addLocalCallback("addHaxeLibrary", function(libName:String, ?libPackage:String = '') {
			PlayState.instance.addTextToDebug('HScript is not supported on this platform!', FlxColor.RED);
			return null;
		});
	}
	#end
}
#end
