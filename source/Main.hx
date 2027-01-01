package;

import debug.FPSCounter;

import flixel.graphics.FlxGraphic;
import flixel.FlxGame;
import flixel.FlxState;
import haxe.io.Path;
import openfl.Assets;
import openfl.Lib;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.display.StageScaleMode;
import lime.app.Application;
import states.TitleState;

#if HSCRIPT_ALLOWED
import crowplexus.iris.Iris;
import psychlua.HScript.HScriptInfos;
#end

#if desktop
import lime.graphics.Image;
#end

#if desktop
import backend.ALSoftConfig; // Just to make sure DCE doesn't remove this, since it's not directly referenced anywhere else.
#if windows
import backend.WindowsAudioHotSwap; // keep for early __init__ COM hook before AudioManager.init
#end
#if (linux && cpp)
import backend.LinuxGpuAutoSelect; // keep for early ELF constructor GPU offload before libGL/SDL2 load
#end
#end

//crash handler stuff
#if CRASH_HANDLER
import openfl.events.UncaughtErrorEvent;
import haxe.CallStack;
import haxe.io.Path;
#end

import backend.Highscore;

// NATIVE API STUFF, YOU CAN IGNORE THIS AND SCROLL //
#if (linux && !debug)
@:cppInclude('./external/gamemode_client.h')
@:cppFileCode('#define GAMEMODE_AUTO')
#end
#if (android && cpp)
@:cppFileCode('#include <unistd.h>')
#end

// // // // // // // // //
class Main extends Sprite
{
	public static final game = {
		width: 1280, // WINDOW width
		height: 720, // WINDOW height
		initialState: TitleState, // initial game state
		framerate: 60, // default framerate
		skipSplash: true, // if the default flixel splash screen should be skipped
		startFullscreen: false // if the game should start at fullscreen mode
	};

	public static var fpsVar:FPSCounter;
	public static var snowOverlay:backend.ui.MenuSnowOverlay;
	static var _handlingFatal:Bool = false;
	public static var _playStateConsecutiveFrameErrors:Int = 0;
	static var _lastSoftErrLogged:Map<String, Float> = new Map();
	static var _lastSoftErrLoggedCount:Int = 0;

	public static function trySoftRecoverInPlayState(err:Dynamic, context:String, isFrameLoop:Bool):Bool
	{
		if (_handlingFatal) return false;
		var ps:states.PlayState = null;
		try
		{
			if (flixel.FlxG.state != null && Std.isOfType(flixel.FlxG.state, states.PlayState) && states.PlayState.instance != null)
				ps = states.PlayState.instance;
		}
		catch (_:Dynamic) { return false; }
		if (ps == null) return false;

		if (isFrameLoop)
		{
			_playStateConsecutiveFrameErrors++;
			// Escalate to Crash Guard if PlayState cannot complete 15 consecutive frames (deadlocked loop).
			if (_playStateConsecutiveFrameErrors >= 15)
				return false;
		}

		var errStr:String = (err != null) ? Std.string(err) : 'Null Object Reference';
		var topFrame = '';
		#if CRASH_HANDLER
		try
		{
			var st:Array<StackItem> = CallStack.exceptionStack(true);
			if (st != null && st.length > 0)
				topFrame = ' @ ' + formatStackItem(st[0]);
		}
		catch (_:Dynamic) {}
		#end

		var msg = 'ERROR ($context): $errStr$topFrame';
		backend.DebugTrace.code('ERR:SOFT', msg);
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		try
		{
			ps.addTextToDebug(msg, flixel.util.FlxColor.RED);
		}
		catch (_:Dynamic) {}
		#end

		var now:Float = haxe.Timer.stamp();
		var lastT:Null<Float> = _lastSoftErrLogged.get(msg);
		if (lastT == null || (now - lastT) >= 3.0)
		{
			if (lastT == null)
			{
				if (_lastSoftErrLoggedCount >= 128)
				{
					_lastSoftErrLogged.clear();
					_lastSoftErrLoggedCount = 0;
				}
				_lastSoftErrLoggedCount++;
			}
			_lastSoftErrLogged.set(msg, now);
			trace('[SOFT_RECOVER] ' + msg);
			#if sys
			try { online.OnlineModSync.addTechLog('SOFT_ERR', msg, false); } catch (_:Dynamic) {}
			#end
			if (lastT == null)
			{
				try
				{
					var songTag:String = (states.PlayState.SONG != null && states.PlayState.SONG.song != null) ? states.PlayState.SONG.song : '';
					var modTag:String = #if MODS_ALLOWED (backend.Mods.currentModDirectory != null ? backend.Mods.currentModDirectory : '') #else '' #end;
					online.OnlineManager.recordDiag('soft_err', msg,
						'PlayState soft-recovered error\nContext: $context\nSong: $songTag\nMod: $modTag\nRAM: ~${backend.CrashRecoveryUtil.getApproxRamMb()} MB\nError: $msg');
				}
				catch (_:Dynamic) {}
			}
		}
		return true;
	}

	#if (desktop && sys)
	static function ensureDesktopWorkingDirectory()
	{
		try
		{
			var rawExe:String = Sys.programPath();
			if (rawExe == null || rawExe.length == 0) return;
			var exeDir:String = Path.directory(rawExe);
			if (exeDir == null || exeDir.length == 0) return;
			if (!sys.FileSystem.exists(exeDir) || !sys.FileSystem.isDirectory(exeDir)) return;
			// only redirect CWD when exe lives in a valid game folder (has assets or mods)
			if (sys.FileSystem.exists(exeDir + '/assets') || sys.FileSystem.exists(exeDir + '/mods'))
				Sys.setCwd(exeDir);
		}
		catch (_:Dynamic) {}
	}

	static function bytesContainsAsciiCaseInsensitive(haystack:haxe.io.Bytes, needleLower:String):Bool
	{
		if (haystack == null || needleLower == null || needleLower.length == 0) return false;
		var nLen = needleLower.length;
		var hLen = haystack.length;
		if (nLen > hLen) return false;
		var limit = hLen - nLen + 1;
		for (i in 0...limit)
		{
			var matched = true;
			for (j in 0...nLen)
			{
				var b = haystack.get(i + j);
				if (b >= 65 && b <= 90) b += 32; // ASCII A-Z -> a-z
				if (b != needleLower.charCodeAt(j))
				{
					matched = false;
					break;
				}
			}
			if (matched) return true;
		}
		return false;
	}

	static function invalidateStaleVlcPluginsCache()
	{
		try
		{
			var rawExe:String = Sys.programPath();
			var exeDir:String = (rawExe != null && rawExe.length > 0) ? Path.directory(rawExe) : Sys.getCwd();
			if (exeDir == null || exeDir.length == 0) return;
			var cachePath = Path.join([exeDir, 'plugins', 'plugins.dat']);
			var codecDir = Path.join([exeDir, 'plugins', 'codec']);
			if (!sys.FileSystem.exists(cachePath) || !sys.FileSystem.exists(codecDir) || !sys.FileSystem.isDirectory(codecDir))
				return;

			var cacheBytes = sys.io.File.getBytes(cachePath);
			for (entry in sys.FileSystem.readDirectory(codecDir))
			{
				var low = entry.toLowerCase();
				if (!StringTools.endsWith(low, '_plugin.dll')) continue;
				if (!bytesContainsAsciiCaseInsensitive(cacheBytes, low))
				{
					sys.FileSystem.deleteFile(cachePath);
					trace('[VLC] Removed stale plugins.dat (missing plugin: ' + entry + ')');
					break;
				}
			}
		}
		catch (_:Dynamic) {}
	}
	#end

	static function __init__()
	{
		#if (desktop && sys)
		ensureDesktopWorkingDirectory();
		invalidateStaleVlcPluginsCache();
		#end
		#if CRASH_HANDLER
		openfl.display.Application.uncaughtExecHandler = reportFatalError;
		#end
	}

	// You can pretty much ignore everything from here on - your code should go in your states.

	public static function main()
	{
		#if (cpp && linux && !android)
		backend.Native.configureLinuxAllocator();
		#end
		#if (desktop && sys)
		ensureDesktopWorkingDirectory();
		#end
		#if CRASH_HANDLER
		openfl.display.Application.uncaughtExecHandler = reportFatalError;
		#end
		#if (cpp && windows)
		if (migrateLegacyWindowsExe()) return;
		#end
		Lib.current.addChild(new Main());
	}

	#if (cpp && windows)
	private static function migrateLegacyWindowsExe():Bool
	{
		try
		{
			var rawExe:String = Sys.programPath();
			if (rawExe == null || rawExe.length == 0) return false;
			var exeName:String = Path.withoutDirectory(rawExe);
			var appDir:String = Path.directory(rawExe);
			if (appDir == null || appDir.length == 0) return false;

			var normDir = StringTools.replace(appDir, '/', '\\');
			if (StringTools.endsWith(normDir, '\\')) normDir = normDir.substr(0, normDir.length - 1);
			var targetExe = normDir + '\\UliEngine.exe';
			var legacyExe = normDir + '\\UlisegasEngine.exe';

			if (exeName.toLowerCase() == 'ulisegasengine.exe')
			{
				// Seamless migration when an older in-app updater overwrote legacy UlisegasEngine.exe:
				// copy this updated binary to UliEngine.exe, launch it detached, and let it delete UlisegasEngine.exe
				sys.io.File.copy(rawExe, targetExe);
				if (sys.FileSystem.exists(targetExe) && backend.Native.launchDetachedExe(targetExe, '--cleanup-legacy-exe', normDir))
				{
					backend.CrashRecoveryUtil.markCleanExit();
					Sys.exit(0);
					return true;
				}
			}
			else if (exeName.toLowerCase() == 'uliengine.exe' && sys.FileSystem.exists(legacyExe))
			{
				sys.thread.Thread.create(function()
				{
					for (_ in 0...25)
					{
						try
						{
							if (!sys.FileSystem.exists(legacyExe)) break;
							sys.FileSystem.deleteFile(legacyExe);
							if (!sys.FileSystem.exists(legacyExe)) break;
						}
						catch (_:Dynamic) {}
						Sys.sleep(0.15);
					}
				});
			}
		}
		catch (_:Dynamic) {}
		return false;
	}
	#end

	public function new()
	{
		super();

		#if (cpp && windows)
		#if !CRASH_HANDLER
		backend.Native.installNativeCrashHandler();
		#end
		backend.Native.fixScaling();
		backend.DebugTrace.init();
		backend.WindowsAudioHotSwap.init();
		addEventListener(Event.ENTER_FRAME, function(_) backend.WindowsAudioHotSwap.poll());
		addEventListener(Event.ACTIVATE, function(_) backend.WindowsAudioHotSwap.poll());
		#end

		#if android
		mobile.StorageUtil.ensureDirectories();
		openfl.display.DisplayObjectRenderer.uliLowRamMobile = mobile.StorageUtil.isLowRamDevice();
		backend.AndroidCrashHandler.install(mobile.StorageUtil.getStorageDirectory() + "crash/");
		try {
			if (sys.FileSystem.exists(mobile.StorageUtil.getStorageDirectory()))
				Sys.setCwd(mobile.StorageUtil.getStorageDirectory());
			else
				Sys.setCwd(lime.system.System.applicationStorageDirectory);
		} catch (_:Dynamic) {
			Sys.setCwd(lime.system.System.applicationStorageDirectory);
		}
		var _lastMemTrimCheck:Float = 0.0;
		addEventListener(Event.ENTER_FRAME, function(_) {
			var nowT:Float = haxe.Timer.stamp();
			if ((nowT - _lastMemTrimCheck) < 1.0) return;
			_lastMemTrimCheck = nowT;
			if (!mobile.StorageUtil.consumeLowMemoryTrim()) return;
			online.OnlineUiKit.clearCache();
			if (flixel.FlxG.state != null && !Std.isOfType(flixel.FlxG.state, states.FreeplayState))
				states.FreeplayState.clearStaticGfxCache();
			#if cpp
			if (states.PlayState.instance == null)
			{
				cpp.vm.Gc.run(true);
				cpp.vm.Gc.compact();
				backend.Native.trimProcessMemory();
			}
			#end
		});
		#elseif ios
		Sys.setCwd(lime.system.System.applicationStorageDirectory);
		#end
		#if VIDEOS_ALLOWED
		hxvlc.util.Handle.init(#if (hxvlc >= "1.8.0")  ['--no-lua'] #end);
		#end

		#if LUA_ALLOWED
		Mods.pushGlobalMods();
		#end
		Mods.loadTopMod();

		FlxG.save.bind('funkin', CoolUtil.getSavePath());
		Highscore.load();

		#if HSCRIPT_ALLOWED
		Iris.warn = function(x, ?pos:haxe.PosInfos) {
			Iris.logLevel(WARN, x, pos);
			var newPos:HScriptInfos = cast pos;
			if (newPos.showLine == null) newPos.showLine = true;
			var msgInfo:String = (newPos.funcName != null ? '(${newPos.funcName}) - ' : '')  + '${newPos.fileName}:';
			#if LUA_ALLOWED
			if (newPos.isLua == true) {
				msgInfo += 'HScript:';
				newPos.showLine = false;
			}
			#end
			if (newPos.showLine == true) {
				msgInfo += '${newPos.lineNumber}:';
			}
			msgInfo += ' $x';
			if (PlayState.instance != null)
				PlayState.instance.addTextToDebug('WARNING: $msgInfo', FlxColor.YELLOW);
		}
		Iris.error = function(x, ?pos:haxe.PosInfos) {
			Iris.logLevel(ERROR, x, pos);
			var newPos:HScriptInfos = cast pos;
			if (newPos != null && newPos.showLine == null) newPos.showLine = true;
			var fnName:String = (newPos != null && newPos.funcName != null) ? newPos.funcName : '';
			psychlua.HScript.reportEnrichedError(null, fnName, Std.string(x), newPos);
		}
		Iris.fatal = function(x, ?pos:haxe.PosInfos) {
			Iris.logLevel(FATAL, x, pos);
			var newPos:HScriptInfos = cast pos;
			if (newPos.showLine == null) newPos.showLine = true;
			var msgInfo:String = (newPos.funcName != null ? '(${newPos.funcName}) - ' : '')  + '${newPos.fileName}:';
			#if LUA_ALLOWED
			if (newPos.isLua == true) {
				msgInfo += 'HScript:';
				newPos.showLine = false;
			}
			#end
			if (newPos.showLine == true) {
				msgInfo += '${newPos.lineNumber}:';
			}
			msgInfo += ' $x';
			if (PlayState.instance != null)
				PlayState.instance.addTextToDebug('FATAL: $msgInfo', 0xFFBB0000);
		}
		#end

		#if LUA_ALLOWED Lua.set_callbacks_function(cpp.Callable.fromStaticFunction(psychlua.CallbackHandler.call)); #end
		Controls.instance = new Controls();
		ClientPrefs.loadDefaultKeys();
		#if ACHIEVEMENTS_ALLOWED Achievements.load(); #end
		addChild(new UliFlxGame(game.width, game.height, game.initialState, game.framerate, game.framerate, game.skipSplash, game.startFullscreen));
		// prevent OpenFL Stage.__onMouse from running software CairoGraphics.hitTest across FlxCamera canvases
		// (which wastes CPU on every mouse move and can dereference GPU-only BitmapData surfaces)
		// FlxG.mouse listens on FlxG.stage directly and native TextFields attach directly to stage.
		var disableCamMouseHitTest = function():Void
		{
			if (FlxG.cameras == null || FlxG.cameras.list == null) return;
			for (cam in FlxG.cameras.list)
			{
				if (cam == null) continue;
				if (cam.flashSprite != null && (cam.flashSprite.mouseEnabled || cam.flashSprite.mouseChildren))
				{
					cam.flashSprite.mouseEnabled = false;
					cam.flashSprite.mouseChildren = false;
				}
				if (cam.canvas != null && (cam.canvas.mouseEnabled || cam.canvas.mouseChildren))
				{
					cam.canvas.mouseEnabled = false;
					cam.canvas.mouseChildren = false;
				}
			}
		};
		FlxG.signals.postStateSwitch.add(disableCamMouseHitTest);
		FlxG.signals.preDraw.add(disableCamMouseHitTest);
		backend.ui.GamepadUiCursor.init();
		#if android
		backend.ui.AndroidTouchCursor.initialize();
		#else
		backend.ui.DesktopMouseAutoHide.initialize();
		#end
		#if (cpp && windows)
		try {
			if (!FileSystem.exists("./crash")) FileSystem.createDirectory("./crash");
			var pendingWin = "./crash/.pending_native_crash.txt";
			if (FileSystem.exists(pendingWin))
			{
				var prevNative = File.getContent(pendingWin);
				try { FileSystem.deleteFile(pendingWin); } catch (_:Dynamic) {}
				if (prevNative != null && prevNative.trim().length > 0)
					backend.CrashRecoveryUtil.recordPreviousNativeCrash('Native Crash Guard', prevNative);
			}
		} catch (_:Dynamic) {}
		#end
		backend.CrashRecoveryUtil.initSession();
		try
		{
			if (Application.current != null)
			{
				Application.current.onExit.add(function(_:Int) backend.CrashRecoveryUtil.markCleanExit());
				if (Application.current.window != null)
					Application.current.window.onClose.add(function() backend.CrashRecoveryUtil.markCleanExit());
			}
			if (openfl.Lib.application != null && openfl.Lib.application != Application.current)
				openfl.Lib.application.onExit.add(function(_:Int) backend.CrashRecoveryUtil.markCleanExit());
		}
		catch (_:Dynamic) {}

		#if (!mobile && FLX_SOUND_TRAY)
		// handle '+' (43) and '-' (45) on LATAM 60% keyboards where FlxKey misses keyCode 43
		FlxG.stage.addEventListener(openfl.events.KeyboardEvent.KEY_DOWN, function(e:openfl.events.KeyboardEvent)
		{
			if (backend.ui.PsychUIInputText.isSuppressingVolumeKeys()) return;
			if ((e.charCode == 43 || e.keyCode == 43) && FlxG.sound.volumeUpKeys != null && FlxG.sound.volumeUpKeys.contains(flixel.input.keyboard.FlxKey.PLUS))
			{
				FlxG.sound.changeVolume(0.1);
			}
			else if ((e.charCode == 45 || e.keyCode == 45) && FlxG.sound.volumeDownKeys != null && FlxG.sound.volumeDownKeys.contains(flixel.input.keyboard.FlxKey.MINUS))
			{
				FlxG.sound.changeVolume(-0.1);
			}
		});
		#end

		#if android
		FlxG.android.preventDefaultKeys = [BACK];
		new flixel.util.FlxTimer().start(1.0, function(_) mobile.StorageUtil.initExternalStorage());
		#end

		FlxG.fixedTimestep = false;
		FlxG.maxElapsed = 0.25;
		flixel.FlxG.signals.postGameStart.addOnce(function() {
			FlxG.fixedTimestep = false;
			FlxG.scaleMode = new mobile.MobileScaleMode();
		});
		Lib.current.stage.align = "tl";
		Lib.current.stage.scaleMode = StageScaleMode.NO_SCALE;

		try {
			snowOverlay = new backend.ui.MenuSnowOverlay();
			addChild(snowOverlay);
		} catch (e:Dynamic) {
			trace('[MenuSnowOverlay] init skipped: ' + e);
		}

		fpsVar = new FPSCounter(#if mobile 14, 6 #else 10, 3 #end, 0xFFFFFF);
		addChild(fpsVar);
		Lib.current.stage.align = "tl";
		Lib.current.stage.scaleMode = StageScaleMode.NO_SCALE;
		if(fpsVar != null) {
			fpsVar.visible = ClientPrefs.data.showFPS;
		}

		#if desktop
		// Keep the Windows .exe file icon as the engine logo (.ico), while setting the running
		// window titlebar/taskbar icon inside the app to the FNF Mobile icon (matching Android).
		applyAppWindowIcon();
		FlxG.signals.postGameStart.addOnce(function() {
			applyAppWindowIcon();
		});
		if (Application.current != null && Application.current.window != null)
		{
			Application.current.window.onActivate.add(applyAppWindowIcon, true);
		}
		#end

		#if html5
		FlxG.autoPause = false;
		FlxG.mouse.visible = false;
		#end

		FlxG.fixedTimestep = false;
		FlxG.game.focusLostFramerate = 60;
		FlxG.keys.preventDefaultKeys = [TAB];
		
		#if CRASH_HANDLER
		Lib.current.loaderInfo.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onCrash);
		// On Android, AndroidCrashHandler.install() (called above) already owns SIGSEGV/SIGABRT/SIGBUS/SIGFPE/SIGILL/SIGTRAP + JNI MiuixCrashActivity;
		// do not call NativeCrashGuard.install on Android or it will overwrite AndroidCrashHandler's sigaction handlers
		#if windows
		try {
			if (!FileSystem.exists("./crash")) FileSystem.createDirectory("./crash");
			backend.NativeCrashGuard.install("./crash/.pending_native_crash.txt");
		} catch (_:Dynamic) {}
		#elseif android
		online.OnlineManager.syncConnectedServerToNative();
		#end
		#end

		#if DISCORD_ALLOWED
		DiscordClient.prepare();
		#end

		#if windows
		backend.WindowsAudioHotSwitch.start();
		#elseif (linux && cpp)
		backend.LinuxAudioHotSwitch.start();
		#end

		// shader coords fix
		FlxG.signals.gameResized.add(function (w, h) {
		     if (FlxG.cameras != null) {
			   for (cam in FlxG.cameras.list) {
				if (cam != null && cam.filters != null)
					resetSpriteCache(cam.flashSprite);
			   }
			}

			if (FlxG.game != null)
			resetSpriteCache(FlxG.game);
		});
	}

	#if desktop
	static function applyAppWindowIcon()
	{
		try
		{
			var winIcon:Image = null;
			var resBytes = haxe.Resource.getBytes("fnf_window_icon");
			if (resBytes != null && resBytes.length > 0)
				winIcon = Image.fromBytes(resBytes);
			if (winIcon == null)
				winIcon = lime.utils.Assets.getImage("assets/embed/icon_fnf.png", false);
			if (winIcon == null)
			{
				var bmp = Assets.getBitmapData("assets/embed/icon_fnf.png", false);
				if (bmp != null) winIcon = bmp.image;
			}
			#if (linux || mac)
			if (winIcon == null && sys.FileSystem.exists("icon.png"))
				winIcon = Image.fromFile("icon.png");
			#end
			if (winIcon == null) return;

			winIcon.format = lime.graphics.PixelFormat.RGBA32;
			winIcon.premultiplied = false;

			var smallIcon:Image = winIcon;
			var bigIcon:Image = winIcon;
			try
			{
				smallIcon = winIcon.clone();
				smallIcon.resize(32, 32);
				smallIcon.format = lime.graphics.PixelFormat.RGBA32;
				smallIcon.premultiplied = false;
			}
			catch (_:Dynamic) { smallIcon = winIcon; }
			try
			{
				bigIcon = winIcon.clone();
				bigIcon.resize(64, 64);
				bigIcon.format = lime.graphics.PixelFormat.RGBA32;
				bigIcon.premultiplied = false;
			}
			catch (_:Dynamic) { bigIcon = winIcon; }

			if (Application.current != null && Application.current.window != null)
				Application.current.window.setIcon(bigIcon);
			else if (Lib.current.stage != null && Lib.current.stage.window != null)
				Lib.current.stage.window.setIcon(bigIcon);

			#if (cpp && windows)
			backend.Native.setWindowIcon(smallIcon, bigIcon);
			#end
		}
		catch (_:Dynamic) {}
	}
	#end

	static function resetSpriteCache(sprite:Sprite) {
		@:privateAccess {
		        sprite.__cacheBitmap = null;
			sprite.__cacheBitmapData = null;
		}
	}

	#if CRASH_HANDLER
	static function formatStackItem(stackItem:StackItem):String
	{
		return switch (stackItem)
		{
			case FilePos(s, file, line, column):
				var inner:String = (s != null) ? (formatStackItem(s) + ' @ ') : '';
				var colStr:String = (column != null && column > 0) ? (':' + column) : '';
				inner + file + ' (line ' + line + colStr + ')';
			case Method(classname, method):
				(classname != null ? classname + '.' : '') + method + '()';
			case LocalFunction(v):
				'localFunction#' + v;
			case Module(m):
				'module ' + m;
			case CFunction:
				'[C++ / Native Function]';
		};
	}
	#end

	static function buildCrashContextSummary():String
	{
		var lines:Array<String> = [];
		try { lines.push('Engine: Uli Engine ' + states.MainMenuState.ulisegasVersion + ' (Psych ' + states.MainMenuState.psychEngineVersion + ')'); } catch (_:Dynamic) {}
		lines.push('Platform: ' + #if windows 'Windows x64' #elseif android 'Android' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop/Other' #end);
		try
		{
			if (flixel.FlxG.state != null)
			{
				var stName:String = Type.getClassName(Type.getClass(flixel.FlxG.state));
				var subName:String = (flixel.FlxG.state.subState != null) ? (' [SubState: ' + Type.getClassName(Type.getClass(flixel.FlxG.state.subState)) + ']') : '';
				lines.push('Active State: ' + stName + subName);
			}
		}
		catch (_:Dynamic) {}
		try
		{
			if (states.PlayState.SONG != null)
			{
				var mode:String = (states.PlayState.instance != null && states.PlayState.instance.isVSliceSession())
					? 'V-Slice'
					: ((states.PlayState.instance != null && states.PlayState.instance.isCNESession()) || (backend.CNECompact.isActive() && backend.Mods.currentModDirectory != null && backend.Mods.currentModDirectory.length > 0 && backend.CNECompact.isCodenameSong(backend.Mods.currentModDirectory, states.PlayState.SONG.song)) ? 'CNE' : 'Psych');
				lines.push('Song: ' + states.PlayState.SONG.song + ' | Stage: ' + states.PlayState.curStage + ' | Mode: ' + mode);
			}
		}
		catch (_:Dynamic) {}
		try
		{
			var curMod:String = (backend.Mods.currentModDirectory != null && backend.Mods.currentModDirectory.length > 0) ? backend.Mods.currentModDirectory : '(Base Game)';
			lines.push('Active Mod: ' + curMod);
		}
		catch (_:Dynamic) {}
		try
		{
			var ramMb:Int = backend.CrashRecoveryUtil.getApproxRamMb();
			if (ramMb > 0) lines.push('Approx RAM: ' + ramMb + ' MB');
		}
		catch (_:Dynamic) {}
		return lines.join('\n');
	}

	public static function reportFatalError(err:Dynamic, ?context:String = 'Background Thread')
	{
		if (_handlingFatal) return;
		_handlingFatal = true;

		var errStr:String = (err != null) ? Std.string(err) : 'null';
		var errType = '';
		try
		{
			var cls = Type.getClass(err);
			if (cls != null) errType = ' [' + Type.getClassName(cls) + ']';
		}
		catch (_:Dynamic) {}

		var errMsg = 'Uncaught Error$errType ($context): $errStr\n\n';
		errMsg += buildCrashContextSummary() + '\n\n';
		errMsg += '--- STACK TRACE ---\n';
		#if CRASH_HANDLER
		try
		{
			var callStack:Array<StackItem> = CallStack.exceptionStack(true);
			var stackSource = 'Exception Stack';
			if (callStack == null || callStack.length == 0)
			{
				callStack = CallStack.callStack();
				stackSource = 'Fallback Call Stack';
			}
			if (callStack != null && callStack.length > 0)
			{
				if (stackSource != 'Exception Stack')
					errMsg += '($stackSource)\n';
				for (stackItem in callStack)
					errMsg += '  at ' + formatStackItem(stackItem) + '\n';
			}
			else
			{
				errMsg += '  (No Haxe stack frames captured)\n';
			}
		}
		catch (stackErr:Dynamic)
		{
			errMsg += '  (Failed to read stack: ' + Std.string(stackErr) + ')\n';
		}
		#else
		errMsg += '  (CRASH_HANDLER disabled)\n';
		#end
		errMsg += '\n> Crash Handler: Uli Engine Crash Guard';

		backend.CrashRecoveryUtil.recordCaughtCrash(errStr, errMsg);
		#if sys
		try { online.OnlineModSync.addTechLog('CRASH', errStr + '\n' + errMsg, true); } catch (_:Dynamic) {}
		#end

		var dateNow = Date.now().toString().replace(" ", "_").replace(":", "'");
		var crashDir:String = #if android mobile.StorageUtil.getStorageDirectory() + "crash/" #else "./crash/" #end;
		var path = crashDir + "UlisegasEngine_" + dateNow + ".txt";

		#if sys
		try
		{
			if (!FileSystem.exists(crashDir)) FileSystem.createDirectory(crashDir);
			File.saveContent(path, errMsg + "\n");
		}
		catch (_:Dynamic) {}
		#if android
		try
		{
			var intDir = lime.system.System.applicationStorageDirectory + "crash/";
			if (!FileSystem.exists(intDir)) FileSystem.createDirectory(intDir);
			File.saveContent(intDir + "UlisegasEngine_" + dateNow + ".txt", errMsg + "\n");
			File.saveContent(intDir + ".pending_crash.txt", errMsg + "\n");
		}
		catch (_:Dynamic) {}
		#end
		#end

		trace('CRASH_HANDLER:\n' + errMsg);
		#if sys
		Sys.println(errMsg);
		Sys.println("Crash dump saved in " + Path.normalize(path));
		#end
		#if android
		try
		{
			var launchFn = lime.system.JNI.createStaticMethod(
				'com/ulisegas/ulisegasengine/MainActivity',
				'launchCrashHandler',
				'(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V'
			);
			launchFn("Uli Engine - Crash Report", errMsg, path);
			Sys.sleep(0.4);
		}
		catch (_:Dynamic) {}
		#elseif windows
		showWindowsCrashDialog(errMsg, path);
		#elseif !mobile
		backend.CoolUtil.showAlert(errMsg, "Uli Engine - Crash Report", false);
		#end
		#if DISCORD_ALLOWED
		try { DiscordClient.shutdown(); } catch (_:Dynamic) {}
		#end
		#if (android && cpp)
		// avoid running racing C++ static destructors after an unhandled Haxe error on Android
		// (which triggers a bogus secondary SIGABRT in the native crash guard).
		untyped __cpp__('_exit(1);');
		#elseif sys
		Sys.exit(1);
		#end
	}

	// Code was entirely made by sqirra-rng for their fnf engine named "Izzy Engine", big props to them!!!
	// very cool person for real they don't get enough credit for their work
	#if CRASH_HANDLER
	function onCrash(e:UncaughtErrorEvent)
	{
		try { e.preventDefault(); } catch (_:Dynamic) {}
		var errVal:Dynamic = e != null ? e.error : 'Unknown UncaughtErrorEvent';
		if (trySoftRecoverInPlayState(errVal, 'OpenFL Event', false))
			return;
		reportFatalError(errVal, 'OpenFL Uncaught Error');
	}
	#end

	#if windows
	static function showWindowsCrashDialog(errMsg:String, dumpPath:String)
	{
		backend.CoolUtil.exitFullscreenForDialog();
		try
		{
			var ver:String = states.MainMenuState.ulisegasVersion;
			var lang:String = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null)
				? backend.ClientPrefs.data.language.toLowerCase()
				: 'en-us';
			var isEs = lang.indexOf('es') == 0;
			var isPt = lang.indexOf('pt') == 0;
			var isJa = lang.indexOf('ja') == 0;
			var isZh = lang.indexOf('zh') == 0;

			var titleReport:String = isEs ? 'REPORTAR BUG • PASOS (OPCIONAL)' : (isPt ? 'REPORTAR BUG • PASSOS (OPCIONAL)' : (isJa ? 'バグ報告 • 手順 (任意)' : (isZh ? '反馈 BUG • 复现步骤 (可选)' : 'REPORT BUG • STEPS (OPTIONAL)')));
			var btnSend:String = isEs ? 'Enviar Reporte de Bug' : (isPt ? 'Enviar Relatório de Bug' : (isJa ? 'バグレポートを送信' : (isZh ? '发送 Bug 报告' : 'Send Bug Report')));
			var btnSending:String = isEs ? 'Enviando...' : (isPt ? 'Enviando...' : (isJa ? '送信中...' : (isZh ? '发送中...' : 'Sending...')));
			var btnSent:String = isEs ? 'Reporte Enviado ✓' : (isPt ? 'Relatório Enviado ✓' : (isJa ? '送信完了 ✓' : (isZh ? '已发送 ✓' : 'Report Sent ✓')));
			var msgSent:String = isEs ? '¡Reporte enviado! Gracias.' : (isPt ? 'Relatório enviado! Obrigado.' : (isJa ? 'レポートを送信しました！ありがとうございます。' : (isZh ? '报告已发送！谢谢。' : 'Report sent! Thank you.')));
			var msgFail:String = isEs ? 'No se pudo enviar (límite alcanzado o sin conexión).' : (isPt ? 'Não foi possível enviar (limite atingido ou sem conexão).' : (isJa ? '送信できませんでした（送信制限またはオフライン）。' : (isZh ? '无法发送（达到频率限制或未联网）。' : 'Could not send report (rate limit reached or offline).')));
			var btnCopy:String = isEs ? 'Copiar Log' : (isPt ? 'Copiar Log' : (isJa ? 'ログをコピー' : (isZh ? '复制日志' : 'Copy Log')));
			var btnCopied:String = isEs ? '¡Copiado!' : (isPt ? 'Copiado!' : (isJa ? 'コピー済み！' : (isZh ? '已复制！' : 'Copied!')));
			var btnRestart:String = isEs ? 'Reiniciar' : (isPt ? 'Reiniciar' : (isJa ? '再起動' : (isZh ? '重启' : 'Restart')));
			var btnClose:String = isEs ? 'Cerrar Aplicación' : (isPt ? 'Fechar Aplicativo' : (isJa ? 'アプリを閉じる' : (isZh ? '关闭应用' : 'Close App')));

			var tmpPs1 = Sys.getEnv("TEMP") + "\\uli_crash_dialog.ps1";
			var tmpLog = Sys.getEnv("TEMP") + "\\uli_crash_msg.txt";
			var normalizedLog:String = (errMsg != null ? errMsg : "Unknown error").replace("\r\n", "\n").replace("\r", "\n").replace("\n", "\r\n");
			File.saveContent(tmpLog, normalizedLog);

			var exePath = Sys.programPath().replace("'", "''");
			var ps = [
				"Add-Type -AssemblyName System.Windows.Forms, System.Drawing",
				"$f = New-Object System.Windows.Forms.Form",
				"$f.Text = 'Uli Engine — Crash Guard (Windows x64)'; $f.Size = New-Object System.Drawing.Size(960, 560); $f.StartPosition = 'CenterScreen'",
				"$f.BackColor = [System.Drawing.Color]::FromArgb(16, 19, 27); $f.ForeColor = [System.Drawing.Color]::White; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false",
				"$hdr = New-Object System.Windows.Forms.Panel; $hdr.Location = '16,14'; $hdr.Size = '912,56'; $hdr.BackColor = [System.Drawing.Color]::FromArgb(22,26,37); $f.Controls.Add($hdr)",
				"$lbl = New-Object System.Windows.Forms.Label; $lbl.Text = 'Uli Engine " + ver + "  •  Crash Guard'; $lbl.Font = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Bold); $lbl.Location = '16,8'; $lbl.Size = '880,24'; $lbl.ForeColor = [System.Drawing.Color]::FromArgb(244,247,255); $hdr.Controls.Add($lbl)",
				"$sub = New-Object System.Windows.Forms.Label; $sub.Text = 'Windows x64  •  Native Crash Guard Active (SEH + C++ terminate)'; $sub.Font = New-Object System.Drawing.Font('Segoe UI', 8.5); $sub.Location = '16,33'; $sub.Size = '880,18'; $sub.ForeColor = [System.Drawing.Color]::FromArgb(142,152,174); $hdr.Controls.Add($sub)",
				"$lp = New-Object System.Windows.Forms.Panel; $lp.Location = '16,84'; $lp.Size = '532,424'; $lp.BackColor = [System.Drawing.Color]::FromArgb(11,14,20); $f.Controls.Add($lp)",
				"$tl = New-Object System.Windows.Forms.Label; $tl.Text = 'DIAGNOSTIC STACK TRACE'; $tl.Location = '12,10'; $tl.Size = '300,18'; $tl.ForeColor = [System.Drawing.Color]::FromArgb(120,132,156); $tl.Font = New-Object System.Drawing.Font('Segoe UI', 8.5, [System.Drawing.FontStyle]::Bold); $lp.Controls.Add($tl)",
				"$tb = New-Object System.Windows.Forms.TextBox; $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.BorderStyle = 'None'; $tb.ScrollBars = 'Vertical'; $tb.WordWrap = $true; $tb.Font = New-Object System.Drawing.Font('Consolas', 9.5)",
				"$tb.BackColor = [System.Drawing.Color]::FromArgb(11,14,20); $tb.ForeColor = [System.Drawing.Color]::FromArgb(226,232,245); $tb.Location = '12,32'; $tb.Size = '508,380'",
				"$crashTxt = ([System.IO.File]::ReadAllText('" + tmpLog.replace("'", "''") + "', [System.Text.Encoding]::UTF8)) -replace \"\\r?\\n\", [Environment]::NewLine; $tb.Text = $crashTxt; $tb.SelectionStart = 0; $tb.SelectionLength = 0; $lp.Controls.Add($tb)",
				"$rp = New-Object System.Windows.Forms.Panel; $rp.Location = '562,84'; $rp.Size = '366,424'; $rp.BackColor = [System.Drawing.Color]::FromArgb(20,24,34); $f.Controls.Add($rp)",
				"$cl = New-Object System.Windows.Forms.Label; $cl.Text = '" + titleReport + "'; $cl.Location = '14,12'; $cl.Size = '254,18'; $cl.ForeColor = [System.Drawing.Color]::FromArgb(130,184,255); $cl.Font = New-Object System.Drawing.Font('Segoe UI', 8.5, [System.Drawing.FontStyle]::Bold); $rp.Controls.Add($cl)",
				"$cnt = New-Object System.Windows.Forms.Label; $cnt.Text = '0 / 500'; $cnt.Location = '270,12'; $cnt.Size = '82,18'; $cnt.TextAlign = 'TopRight'; $cnt.ForeColor = [System.Drawing.Color]::FromArgb(142,152,174); $cnt.Font = New-Object System.Drawing.Font('Segoe UI', 8.5, [System.Drawing.FontStyle]::Bold); $rp.Controls.Add($cnt)",
				"$cm = New-Object System.Windows.Forms.TextBox; $cm.Multiline = $true; $cm.MaxLength = 500; $cm.Location = '14,36'; $cm.Size = '338,185'; $cm.BackColor = [System.Drawing.Color]::FromArgb(11,14,20); $cm.ForeColor = [System.Drawing.Color]::White; $cm.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)",
				"$cm.Add_TextChanged({ $cnt.Text = ($cm.Text.Length.ToString() + ' / 500') }); $rp.Controls.Add($cm)",
				"$rep = New-Object System.Windows.Forms.Button; $rep.Text = '" + btnSend + "'; $rep.Location = '14,238'; $rep.Size = '338,44'; $rep.FlatStyle = 'Flat'; $rep.FlatAppearance.BorderSize = 0; $rep.BackColor = [System.Drawing.Color]::FromArgb(28,178,92); $rep.ForeColor = [System.Drawing.Color]::White; $rep.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)",
				"$rep.Add_Click({ $rep.Enabled = $false; $rep.Text = '" + btnSending + "'; $f.Refresh(); try { $b = @{ version='" + ver + "'; platform='Windows x64'; comment=$cm.Text; crashLog=$crashTxt.Substring(0,[Math]::Min(6000,$crashTxt.Length)) } | ConvertTo-Json -Compress; $r = Invoke-RestMethod -Uri '" + (online.OnlineManager.getConnectedHttpBaseUrl() + '/api/bug-report').replace("'", "''") + "' -Method Post -Body ([System.Text.Encoding]::UTF8.GetBytes($b)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 12; $rep.Text = '" + btnSent + "'; [System.Windows.Forms.MessageBox]::Show('" + msgSent + "','Uli Engine') } catch { $rep.Enabled = $true; $rep.Text = '" + btnSend + "'; [System.Windows.Forms.MessageBox]::Show('" + msgFail + "','Uli Engine') } }); $rp.Controls.Add($rep)",
				"$cp = New-Object System.Windows.Forms.Button; $cp.Text = '" + btnCopy + "'; $cp.Location = '14,294'; $cp.Size = '164,42'; $cp.FlatStyle = 'Flat'; $cp.FlatAppearance.BorderSize = 0; $cp.BackColor = [System.Drawing.Color]::FromArgb(36,42,56); $cp.ForeColor = [System.Drawing.Color]::White; $cp.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)",
				"$cp.Add_Click({ [System.Windows.Forms.Clipboard]::SetText($crashTxt); $cp.Text = '" + btnCopied + "' }); $rp.Controls.Add($cp)",
				"$rst = New-Object System.Windows.Forms.Button; $rst.Text = '" + btnRestart + "'; $rst.Location = '188,294'; $rst.Size = '164,42'; $rst.FlatStyle = 'Flat'; $rst.FlatAppearance.BorderSize = 0; $rst.BackColor = [System.Drawing.Color]::FromArgb(52,130,255); $rst.ForeColor = [System.Drawing.Color]::White; $rst.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)",
				"$rst.Add_Click({ try { Start-Process -FilePath '" + exePath + "' } catch {}; $f.Close() }); $rp.Controls.Add($rst)",
				"$cls = New-Object System.Windows.Forms.Button; $cls.Text = '" + btnClose + "'; $cls.Location = '14,350'; $cls.Size = '338,40'; $cls.FlatStyle = 'Flat'; $cls.FlatAppearance.BorderSize = 0; $cls.BackColor = [System.Drawing.Color]::FromArgb(28,32,44); $cls.ForeColor = [System.Drawing.Color]::FromArgb(175,185,205); $cls.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)",
				"$cls.Add_Click({ $f.Close() }); $rp.Controls.Add($cls)",
				"[void]$f.ShowDialog()"
			].join("\r\n");

			// prefix UTF-8 BOM (EF BB BF) so Windows PowerShell 5.1 always decodes accents, bullets & em-dashes
			var psBuf = new haxe.io.BytesBuffer();
			psBuf.addByte(0xEF);
			psBuf.addByte(0xBB);
			psBuf.addByte(0xBF);
			psBuf.addString(ps);
			File.saveBytes(tmpPs1, psBuf.getBytes());
			Sys.command("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", tmpPs1]);
		}
		catch (_:Dynamic)
		{
			backend.CoolUtil.showAlert(errMsg, "Uli Engine - Crash Report", false);
		}
	}
	#end
}

class UliFlxGame extends FlxGame
{
	static var _handlingFatal:Bool = false;
	static var _lastAutoSqStamp:Float = -1.0;

	override function create(_)
	{
		#if (!mobile && FLX_SOUND_TRAY)
		_customSoundTray = backend.ui.UliSoundTray;
		#end
		super.create(_);
	}

	override function onFocusLost(event:openfl.events.Event)
	{
		// Windows SDL2 dispatches both DEACTIVATE and FOCUS_OUT on unfocus; without this guard
		// FlxSound.onFocusLost runs twice and marks _alreadyPaused=true so song audio never resumes
		if (_lostFocus)
			return;
		super.onFocusLost(event);
	}

	override function onFocus(event:openfl.events.Event)
	{
		super.onFocus(event);
		if (backend.ClientPrefs.data != null)
		{
			backend.ClientPrefs.applyFramerate();
		}
		else if (stage != null && FlxG.drawFramerate > 0 && stage.frameRate != FlxG.drawFramerate)
		{
			stage.frameRate = FlxG.drawFramerate;
		}
	}

	#if android
	static var _adbBenchActive:Bool = false;
	static var _adbBenchChecked:Bool = false;
	static var _adbBenchMod:String = '';
	static var _adbBenchSong:String = '';
	static var _adbBenchDiff:String = 'normal';
	static var _adbBenchSkipMs:Float = 0.0;
	static var _adbBenchSkipped:Bool = false;
	static var _adbBenchDurSec:Float = 20.0;
	static var _adbBenchElapsed:Float = 0.0;
	static var _adbBenchFrames:Int = 0;
	static var _adbBenchDtSum:Float = 0.0;
	static var _adbBenchMaxDt:Float = 0.0;
	static var _adbBenchMinDt:Float = 99.0;
	static var _adbBenchPrevBotplay:Dynamic = null;
	static var _adbBenchHadBotplay:Bool = false;

	public static function tryLaunchAdbBench():Void
	{
		if (_adbBenchChecked) return;
		_adbBenchChecked = true;
		try
		{
			var p = mobile.StorageUtil.getStorageDirectory() + 'logs/adb_bench.json';
			if (!sys.FileSystem.exists(p)) return;
			var raw = sys.io.File.getContent(p);
			try { sys.FileSystem.deleteFile(p); } catch (_:Dynamic) {}
			var cfg:Dynamic = haxe.Json.parse(raw);
			if (cfg == null || cfg.song == null) return;
			_adbBenchMod = cfg.mod != null ? Std.string(cfg.mod) : '';
			_adbBenchSong = Std.string(cfg.song);
			_adbBenchDiff = cfg.diff != null ? Std.string(cfg.diff) : 'normal';
			_adbBenchSkipMs = cfg.skipMs != null ? Std.parseFloat(Std.string(cfg.skipMs)) : 0.0;
			if (Math.isNaN(_adbBenchSkipMs)) _adbBenchSkipMs = 0.0;
			_adbBenchDurSec = cfg.durationSec != null ? Std.parseFloat(Std.string(cfg.durationSec)) : 20.0;
			if (Math.isNaN(_adbBenchDurSec) || _adbBenchDurSec < 3.0) _adbBenchDurSec = 20.0;
			_adbBenchSkipped = (_adbBenchSkipMs <= 0.0);
			_adbBenchElapsed = 0.0;
			_adbBenchFrames = 0;
			_adbBenchDtSum = 0.0;
			_adbBenchMaxDt = 0.0;
			_adbBenchMinDt = 99.0;
			if (cfg.botplay == true && backend.ClientPrefs.data != null && backend.ClientPrefs.data.gameplaySettings != null)
			{
				_adbBenchHadBotplay = backend.ClientPrefs.data.gameplaySettings.exists('botplay');
				_adbBenchPrevBotplay = backend.ClientPrefs.data.gameplaySettings.get('botplay');
				backend.ClientPrefs.data.gameplaySettings.set('botplay', true);
			}
			// also honor scripts that read live vin.strength / shader vars in debug trace
			_adbBenchActive = true;
			backend.Mods.currentModDirectory = _adbBenchMod;
			backend.DebugTrace.code('BENCH:START', 'mod=' + _adbBenchMod + ' song=' + _adbBenchSong + ' diff=' + _adbBenchDiff + ' skip=' + _adbBenchSkipMs + ' dur=' + _adbBenchDurSec);
			if (backend.CNECompact.isCodenameModFolder(_adbBenchMod))
			{
				backend.CNECompact.loadSong(_adbBenchSong, _adbBenchMod, _adbBenchDiff, false, false);
			}
			else
			{
				var fmt = backend.Paths.formatToSongPath(_adbBenchSong);
				states.PlayState.isStoryMode = false;
				states.PlayState.SONG = backend.Song.loadFromJson(fmt, fmt);
				states.LoadingState.loadAndSwitchState(new states.PlayState(), true);
			}
		}
		catch (e:Dynamic)
		{
			_adbBenchActive = false;
			backend.DebugTrace.code('BENCH:ERR', Std.string(e));
		}
	}

	static function updateAdbBench(dt:Float):Void
	{
		if (!_adbBenchActive) return;
		var ps = states.PlayState.instance;
		if (ps == null || ps.paused || ps.endingSong) return;
		if (ps.cne != null && !_adbBenchSkipped && !ps.cne.startingSong)
		{
			_adbBenchSkipped = true;
			try { ps.cne.skipTime(_adbBenchSkipMs); } catch (_:Dynamic) {}
			backend.DebugTrace.code('BENCH:SKIP', 'ms=' + _adbBenchSkipMs);
		}
		if (dt <= 0.0 || dt > 1.0) return;
		_adbBenchElapsed += dt;
		if (_adbBenchElapsed > 2.0)
		{
			_adbBenchFrames++;
			_adbBenchDtSum += dt;
			if (dt > _adbBenchMaxDt) _adbBenchMaxDt = dt;
			if (dt < _adbBenchMinDt) _adbBenchMinDt = dt;
		}
		if (_adbBenchElapsed >= _adbBenchDurSec)
		{
			_adbBenchActive = false;
			var avgFps = (_adbBenchDtSum > 0.0) ? (_adbBenchFrames / _adbBenchDtSum) : 0.0;
			var minFps = (_adbBenchMaxDt > 0.0) ? (1.0 / _adbBenchMaxDt) : 0.0;
			var maxFps = (_adbBenchMinDt > 0.0 && _adbBenchMinDt < 90.0) ? (1.0 / _adbBenchMinDt) : 0.0;
			var memMb = backend.Native.getProcessMemoryMb();
			var sq = backend.ClientPrefs.getEffectiveShaderQuality();
			var cneHealth:String = (ps.cne != null) ? Std.string(ps.cne.health) : Std.string(ps.health);
			var cnePos:String = Std.string(Math.round(backend.Conductor.songPosition));
			var out = 'mod=$_adbBenchMod\nsong=$_adbBenchSong\ndiff=$_adbBenchDiff\nframes=$_adbBenchFrames\navgFps=${Math.round(avgFps * 10) / 10}\nminFps=${Math.round(minFps * 10) / 10}\nmaxFps=${Math.round(maxFps * 10) / 10}\nramMB=$memMb\nshaderQuality=$sq\nhealth=$cneHealth\nsongPosMs=$cnePos\n';
			try
			{
				var rp = mobile.StorageUtil.getStorageDirectory() + 'logs/adb_bench_result.txt';
				sys.io.File.saveContent(rp, out);
			}
			catch (_:Dynamic) {}
			backend.DebugTrace.code('BENCH:DONE', 'avgFps=' + Math.round(avgFps) + ' minFps=' + Math.round(minFps) + ' ramMB=' + memMb + ' sq=' + sq + ' hp=' + cneHealth);
			if (backend.ClientPrefs.data != null && backend.ClientPrefs.data.gameplaySettings != null)
			{
				if (_adbBenchHadBotplay) backend.ClientPrefs.data.gameplaySettings.set('botplay', _adbBenchPrevBotplay);
				else backend.ClientPrefs.data.gameplaySettings.remove('botplay');
			}
			backend.CrashRecoveryUtil.markCleanExit();
			Sys.exit(0);
		}
	}
	#end

	override function onEnterFrame(_)
	{
		var nowSq:Float = haxe.Timer.stamp();
		if (_lastAutoSqStamp > 0.0)
		{
			var frameDt = nowSq - _lastAutoSqStamp;
			backend.ClientPrefs.updateAutoShaderQuality(frameDt);
			#if android
			updateAdbBench(frameDt);
			#end
		}
		_lastAutoSqStamp = nowSq;
		#if CRASH_HANDLER
		try
		{
			backend.Paths.updateTextureStreaming(FlxG.elapsed);
			super.onEnterFrame(_);
			Main._playStateConsecutiveFrameErrors = 0;
		}
		catch (err:Dynamic)
		{
			if (Main.trySoftRecoverInPlayState(err, 'PlayState', true))
				return;
			if (!_handlingFatal)
			{
				_handlingFatal = true;
				Main.reportFatalError(err, 'Game Loop');
			}
		}
		#else
		backend.Paths.updateTextureStreaming(FlxG.elapsed);
		super.onEnterFrame(_);
		#end
	}
}
