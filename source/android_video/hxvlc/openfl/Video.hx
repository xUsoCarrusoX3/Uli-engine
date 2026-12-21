package hxvlc.openfl;

import haxe.Int64;
import haxe.io.Bytes;
import haxe.io.Path;
import hxvlc.util.Handle;
import hxvlc.util.Location;
import lime.app.Event;
import lime.system.JNI;
import openfl.Lib;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display3D.Context3DTextureFormat;
import openfl.display3D.textures.RectangleTexture;
import openfl.events.Event as OpenFLEvent;
import openfl.utils.Assets;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * Native Android zero-copy GPU drop-in replacement for `hxvlc.openfl.Video`.
 *
 * Uses Android's `MediaPlayer` + `SurfaceTexture` (`GL_TEXTURE_EXTERNAL_OES`) -> GLES2 FBO blit directly
 * into an OpenFL `RectangleTexture`, with automatic Tier-2 built-in software `MediaCodec` (`c2.android.*`)
 * fallback and Tier-3 anti-softlock watchdog. Preserves 100% API compatibility with Psych, V-Slice,
 * Codename Engine, Lua, and HScript mods without shipping `libvlc.so`.
 */
@:access(openfl.display.BitmapData)
@:access(openfl.display3D.textures.TextureBase)
@:access(lime.graphics.opengl.GLObject)
class Video extends Bitmap
{
	public static var useTexture:Bool = true;
	public var forceRendering:Bool = false;

	public var mrl(get, never):Null<String>;
	public var duration(get, never):Int64;
	public var isPlaying(get, never):Bool;
	public var length(get, never):Int64;
	public var time(get, set):Int64;
	public var position(get, set):Single;
	public var chapter(get, set):Int;
	public var chapterCount(get, never):Int;
	public var willPlay(get, never):Bool;
	public var rate(get, set):Single;
	public var isSeekable(get, never):Bool;
	public var canPause(get, never):Bool;
	public var volume(get, set):Int;
	public var trackCount(get, never):Int;
	public var track(get, set):Int;
	public var channel(get, set):Int;
	public var delay(get, set):Int64;
	public var role(get, set):UInt;

	public var onOpening(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onPlaying(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onStopped(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onPaused(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onEndReached(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onEncounteredError(default, null):Event<String->Void> = new Event<String->Void>();
	public var onMediaChanged(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onCorked(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onUncorked(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onTimeChanged(default, null):Event<Int64->Void> = new Event<Int64->Void>();
	public var onPositionChanged(default, null):Event<Single->Void> = new Event<Single->Void>();
	public var onLengthChanged(default, null):Event<Int64->Void> = new Event<Int64->Void>();
	public var onChapterChanged(default, null):Event<Int->Void> = new Event<Int->Void>();
	public var onMediaMetaChanged(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onMediaParsedChanged(default, null):Event<Int->Void> = new Event<Int->Void>();
	public var onFormatSetup(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onDisplay(default, null):Event<Void->Void> = new Event<Void->Void>();

	private static inline final FLAG_OPENING:Int    = 1 << 0;
	private static inline final FLAG_PREPARED:Int   = 1 << 1;
	private static inline final FLAG_PLAYING:Int    = 1 << 2;
	private static inline final FLAG_PAUSED:Int     = 1 << 3;
	private static inline final FLAG_ENDED:Int      = 1 << 4;
	private static inline final FLAG_ERROR:Int      = 1 << 5;
	private static inline final FLAG_SIZE_DIRTY:Int = 1 << 6;
	private static inline final FLAG_STOPPED:Int    = 1 << 7;

	private static inline final JAVA_CLASS:String = 'com/ulisegas/ulisegasengine/AndroidVideoPlayer';
	private static inline final WATCHDOG_TIMEOUT_SEC:Float = 8.0;

	private static var _jniCreate:Void->Int = null;
	private static var _jniLoadFile:Int->String->Bool->Bool->Bool = null;
	private static var _jniPlay:Int->Bool = null;
	private static var _jniPause:Int->Void = null;
	private static var _jniResume:Int->Void = null;
	private static var _jniStop:Int->Void = null;
	private static var _jniSetVolume:Int->Float->Void = null;
	private static var _jniSetRate:Int->Float->Void = null;
	private static var _jniSetTimeMs:Int->Int->Void = null;
	private static var _jniGetTimeMs:Int->Int = null;
	private static var _jniGetDurationMs:Int->Int = null;
	private static var _jniGetWidth:Int->Int = null;
	private static var _jniGetHeight:Int->Int = null;
	private static var _jniGetLastError:Int->String = null;
	private static var _jniPollState:Int->Int = null;
	private static var _jniUpdateTexture:Int->Int->Int->Int->Bool = null;
	private static var _jniDispose:Int->Void = null;
	private static var _jniInitDone:Bool = false;

	private var _handle:Int = -1;
	private var _mrl:Null<String> = null;
	private var _tempBytesFile:Null<String> = null;
	private var _texture:Null<RectangleTexture> = null;
	private var _texW:Int = 0;
	private var _texH:Int = 0;
	private var _volume:Int = 100;
	private var _noAudio:Bool = false;
	private var _rate:Single = 1.0;
	private var _role:UInt = 0;
	private var _delay:Int64 = 0;
	private var _playing:Bool = false;
	private var _paused:Bool = false;
	private var _prepared:Bool = false;
	private var _playRequested:Bool = false;
	private var _playRequestStamp:Float = 0.0;
	private var _dispatchedOpening:Bool = false;
	private var _dispatchedPlaying:Bool = false;
	private var _dispatchedEnd:Bool = false;
	private var _dispatchedError:Bool = false;
	private var _lastDurationMs:Int = -1;
	private var _lastTimeMs:Int = -1;
	private var _disposed:Bool = false;
	private var _stageHooked:Bool = false;

	private static function ensureJni():Bool
	{
		if (_jniInitDone) return _jniCreate != null;
		_jniInitDone = true;
		try
		{
			_jniCreate        = JNI.createStaticMethod(JAVA_CLASS, 'create', '()I');
			_jniLoadFile      = JNI.createStaticMethod(JAVA_CLASS, 'loadFile', '(ILjava/lang/String;ZZ)Z');
			_jniPlay          = JNI.createStaticMethod(JAVA_CLASS, 'play', '(I)Z');
			_jniPause         = JNI.createStaticMethod(JAVA_CLASS, 'pause', '(I)V');
			_jniResume        = JNI.createStaticMethod(JAVA_CLASS, 'resume', '(I)V');
			_jniStop          = JNI.createStaticMethod(JAVA_CLASS, 'stop', '(I)V');
			_jniSetVolume     = JNI.createStaticMethod(JAVA_CLASS, 'setVolume', '(IF)V');
			_jniSetRate       = JNI.createStaticMethod(JAVA_CLASS, 'setRate', '(IF)V');
			_jniSetTimeMs     = JNI.createStaticMethod(JAVA_CLASS, 'setTimeMs', '(II)V');
			_jniGetTimeMs     = JNI.createStaticMethod(JAVA_CLASS, 'getTimeMs', '(I)I');
			_jniGetDurationMs = JNI.createStaticMethod(JAVA_CLASS, 'getDurationMs', '(I)I');
			_jniGetWidth      = JNI.createStaticMethod(JAVA_CLASS, 'getWidth', '(I)I');
			_jniGetHeight     = JNI.createStaticMethod(JAVA_CLASS, 'getHeight', '(I)I');
			_jniGetLastError  = JNI.createStaticMethod(JAVA_CLASS, 'getLastError', '(I)Ljava/lang/String;');
			_jniPollState     = JNI.createStaticMethod(JAVA_CLASS, 'pollState', '(I)I');
			_jniUpdateTexture = JNI.createStaticMethod(JAVA_CLASS, 'updateTexture', '(IIII)Z');
			_jniDispose       = JNI.createStaticMethod(JAVA_CLASS, 'dispose', '(I)V');
		}
		catch (e:Dynamic)
		{
			trace('[AndroidVideo] JNI init failed: $e');
			_jniCreate = null;
		}
		return _jniCreate != null;
	}

	public function new(smoothing:Bool = true):Void
	{
		super(null, AUTO, smoothing);
		Handle.init();
		if (ensureJni())
		{
			try { _handle = _jniCreate(); }
			catch (e:Dynamic) { trace('[AndroidVideo] create failed: $e'); _handle = -1; }
		}
		attachStageLoop();
	}

	private function attachStageLoop():Void
	{
		if (_stageHooked) return;
		if (Lib.current != null && Lib.current.stage != null)
		{
			Lib.current.stage.addEventListener(OpenFLEvent.ENTER_FRAME, onStageEnterFrame);
			_stageHooked = true;
		}
	}

	private function detachStageLoop():Void
	{
		if (!_stageHooked) return;
		_stageHooked = false;
		if (Lib.current != null && Lib.current.stage != null)
			Lib.current.stage.removeEventListener(OpenFLEvent.ENTER_FRAME, onStageEnterFrame);
	}

	private function cleanupTempBytesFile():Void
	{
		if (_tempBytesFile != null)
		{
			try
			{
				if (FileSystem.exists(_tempBytesFile))
					FileSystem.deleteFile(_tempBytesFile);
			}
			catch (_:Dynamic) {}
			_tempBytesFile = null;
		}
	}

	public function load(location:Location, ?options:Array<String>):Bool
	{
		if (_disposed || _handle < 0 || !ensureJni()) return false;
		attachStageLoop();
		cleanupTempBytesFile();

		var shouldLoop:Bool = false;
		_noAudio = false;
		if (options != null)
		{
			for (opt in options)
			{
				if (opt == null) continue;
				var low:String = opt.trim().toLowerCase();
				if (low.indexOf('input-repeat') >= 0)
				{
					var eq:Int = low.indexOf('=');
					if (eq >= 0)
					{
						var v:Null<Int> = Std.parseInt(low.substr(eq + 1).trim());
						if (v != null && v != 0) shouldLoop = true;
					}
					else
					{
						shouldLoop = true;
					}
				}
				else if (low == '--no-audio' || low == ':no-audio' || low == 'no-audio')
				{
					_noAudio = true;
				}
			}
		}

		_prepared = false;
		_playing = false;
		_paused = false;
		_dispatchedOpening = false;
		_dispatchedPlaying = false;
		_dispatchedEnd = false;
		_dispatchedError = false;
		_lastDurationMs = -1;
		_lastTimeMs = -1;
		_playRequestStamp = haxe.Timer.stamp();

		var pathToLoad:String = null;
		var isAsset:Bool = false;

		if (location != null)
		{
			if ((location is String))
			{
				var raw:String = cast(location, String);
				if (raw == null || raw.trim().length == 0) return false;
				_mrl = raw;

				if (raw.contains('://'))
				{
					pathToLoad = raw;
					isAsset = false;
				}
				else if (FileSystem.exists(raw))
				{
					pathToLoad = FileSystem.fullPath(raw);
					isAsset = false;
				}
				else if (Assets.exists(raw))
				{
					var ap:String = Assets.getPath(raw);
					if (ap != null && ap.length > 0)
					{
						if (Path.isAbsolute(ap) && FileSystem.exists(ap))
						{
							pathToLoad = ap;
							isAsset = false;
						}
						else
						{
							pathToLoad = ap.startsWith('/') ? ap.substr(1) : ap;
							isAsset = true;
						}
					}
				}
				else
				{
					// Also try stripping leading "./" for embedded APK asset paths
					var norm:String = raw.startsWith('./') ? raw.substr(2) : raw;
					if (FileSystem.exists(norm))
					{
						pathToLoad = FileSystem.fullPath(norm);
						isAsset = false;
					}
					else if (Assets.exists(norm))
					{
						var ap2:String = Assets.getPath(norm);
						pathToLoad = (ap2 != null && ap2.length > 0) ? (ap2.startsWith('/') ? ap2.substr(1) : ap2) : norm;
						isAsset = true;
					}
				}
			}
			else if ((location is Bytes))
			{
				var bytes:Bytes = cast(location, Bytes);
				if (bytes == null || bytes.length == 0) return false;
				try
				{
					var cacheDir:String = mobile.StorageUtil.getModsCacheDirectory();
					if (!FileSystem.exists(cacheDir))
						FileSystem.createDirectory(cacheDir);
					var tmpPath:String = cacheDir + '_vid_mem_' + _handle + '_' + Std.int(haxe.Timer.stamp() * 1000) + '.mp4';
					File.saveBytes(tmpPath, bytes);
					_tempBytesFile = tmpPath;
					pathToLoad = tmpPath;
					_mrl = tmpPath;
					isAsset = false;
				}
				catch (e:Dynamic)
				{
					trace('[AndroidVideo] failed writing temp video bytes: $e');
					return false;
				}
			}
		}

		if (pathToLoad == null || pathToLoad.length == 0)
		{
			trace('[AndroidVideo] Video not found: ' + Std.string(location));
			return false;
		}

		onMediaChanged.dispatch();

		var ok:Bool = false;
		try
		{
			ok = _jniLoadFile(_handle, pathToLoad, isAsset, shouldLoop);
		}
		catch (e:Dynamic)
		{
			trace('[AndroidVideo] JNI loadFile exception: $e');
			ok = false;
		}

		if (ok)
		{
			applyNativeVolume();
			if (_rate != 1.0)
			{
				try { _jniSetRate(_handle, _rate); } catch (_:Dynamic) {}
			}
			if (!_dispatchedOpening)
			{
				_dispatchedOpening = true;
				onOpening.dispatch();
			}
		}
		return ok;
	}

	public function loadFromSubItem(index:Int, ?options:Array<String>):Bool return false;
	public function parseWithOptions(parse_flag:Int, timeout:Int):Bool return true;
	public function parseStop():Void {}

	public function play():Bool
	{
		if (_disposed || _handle < 0 || !ensureJni()) return false;
		attachStageLoop();
		_playRequested = true;
		_paused = false;
		_dispatchedEnd = false;
		_playRequestStamp = haxe.Timer.stamp();
		try
		{
			var ok:Bool = _jniPlay(_handle);
			if (ok && _prepared) _playing = true;
			return ok;
		}
		catch (e:Dynamic)
		{
			trace('[AndroidVideo] play exception: $e');
			return false;
		}
	}

	public function stop():Void
	{
		if (_disposed || _handle < 0 || !ensureJni()) return;
		_playRequested = false;
		_playing = false;
		_paused = false;
		try { _jniStop(_handle); } catch (_:Dynamic) {}
		onStopped.dispatch();
	}

	public function pause():Void
	{
		if (_disposed || _handle < 0 || !ensureJni()) return;
		if (!_paused)
		{
			_paused = true;
			_playing = false;
			try { _jniPause(_handle); } catch (_:Dynamic) {}
			onPaused.dispatch();
		}
	}

	public function resume():Void
	{
		if (_disposed || _handle < 0 || !ensureJni()) return;
		// Match libvlc_media_player_set_pause(0): strictly no-op when not paused
		// (prevents Lua mods calling video.resume() inside onUpdatePost from spamming JNI / resetting MediaPlayer clocks).
		if (!_paused) return;
		_paused = false;
		_playRequested = true;
		_playRequestStamp = haxe.Timer.stamp();
		try { _jniResume(_handle); } catch (_:Dynamic) {}
		if (_prepared)
		{
			_playing = true;
			onPlaying.dispatch();
		}
	}

	public function togglePaused():Void
	{
		if (_paused) resume() else pause();
	}

	public function previousChapter():Void {}
	public function nextChapter():Void {}
	public function getMeta(e_meta:Int):Null<String> return null;
	public function setMeta(e_meta:Int, value:String):Void {}
	public function saveMeta():Bool return false;

	private function ensureVideoBitmap(w:Int, h:Int):Void
	{
		if (w <= 0 || h <= 0) return;
		if (_texture != null && bitmapData != null && _texW == w && _texH == h) return;

		if (bitmapData != null)
		{
			try { bitmapData.dispose(); } catch (_:Dynamic) {}
			bitmapData = null;
		}
		if (_texture != null)
		{
			try { _texture.dispose(); } catch (_:Dynamic) {}
			_texture = null;
		}
		_texW = 0;
		_texH = 0;

		if (Lib.current != null && Lib.current.stage != null && Lib.current.stage.context3D != null)
		{
			try
			{
				_texture = Lib.current.stage.context3D.createRectangleTexture(w, h, Context3DTextureFormat.BGRA, false);
				if (_texture != null)
				{
					bitmapData = BitmapData.fromTexture(_texture);
					_texW = w;
					_texH = h;
					onFormatSetup.dispatch();
				}
			}
			catch (e:Dynamic)
			{
				trace('[AndroidVideo] createRectangleTexture(${w}x${h}) failed: $e');
			}
		}
	}

	private function onStageEnterFrame(_:OpenFLEvent):Void
	{
		pollAndBlit();
	}

	private function pollAndBlit():Void
	{
		if (_disposed || _handle < 0 || !ensureJni()) return;

		var flags:Int = 0;
		try { flags = _jniPollState(_handle); }
		catch (_:Dynamic) { return; }

		if ((flags & FLAG_OPENING) != 0 && !_dispatchedOpening)
		{
			_dispatchedOpening = true;
			onOpening.dispatch();
		}

		if ((flags & FLAG_SIZE_DIRTY) != 0 || ((flags & FLAG_PREPARED) != 0 && _texture == null))
		{
			var vw:Int = 0;
			var vh:Int = 0;
			try
			{
				vw = _jniGetWidth(_handle);
				vh = _jniGetHeight(_handle);
			}
			catch (_:Dynamic) {}
			if (vw > 0 && vh > 0)
				ensureVideoBitmap(vw, vh);
		}

		if ((flags & FLAG_PREPARED) != 0)
		{
			_prepared = true;
			var dur:Int = 0;
			try { dur = _jniGetDurationMs(_handle); } catch (_:Dynamic) {}
			if (dur > 0 && dur != _lastDurationMs)
			{
				_lastDurationMs = dur;
				onLengthChanged.dispatch(Int64.ofInt(dur));
			}
		}

		var nowPlaying:Bool = (flags & FLAG_PLAYING) != 0;
		if (nowPlaying && !_dispatchedPlaying)
		{
			_dispatchedPlaying = true;
			_playing = true;
			onPlaying.dispatch();
		}
		else
		{
			_playing = nowPlaying;
		}

		// Zero-copy GLES2 blit from Android SurfaceTexture -> OpenFL RectangleTexture
		if (_texture != null && _texture.__textureID != null && (__renderable || forceRendering))
		{
			var glTexId:Int = _texture.__textureID.id;
			if (glTexId > 0)
			{
				var updated:Bool = false;
				try { updated = _jniUpdateTexture(_handle, glTexId, _texW, _texH); }
				catch (e:Dynamic) { trace('[AndroidVideo] updateTexture error: $e'); }
				if (updated)
				{
					if (__renderable)
						__setRenderDirty();
					onDisplay.dispatch();
				}
			}
		}

		if (_playing && _prepared)
		{
			var curMs:Int = 0;
			try { curMs = _jniGetTimeMs(_handle); } catch (_:Dynamic) {}
			if (curMs != _lastTimeMs)
			{
				_lastTimeMs = curMs;
				onTimeChanged.dispatch(Int64.ofInt(curMs));
				if (_lastDurationMs > 0)
					onPositionChanged.dispatch(curMs / _lastDurationMs);
			}
		}

		if ((flags & FLAG_ERROR) != 0 && !_dispatchedError)
		{
			_dispatchedError = true;
			var errStr:String = '';
			try { errStr = _jniGetLastError(_handle); } catch (_:Dynamic) {}
			trace('[AndroidVideo] Playback error: $errStr');
			onEncounteredError.dispatch(errStr);
		}

		if ((flags & FLAG_ENDED) != 0 && !_dispatchedEnd)
		{
			_dispatchedEnd = true;
			_playing = false;
			_playRequested = false;
			onEndReached.dispatch();
			return;
		}

		// Tier-3 Anti-Softlock Watchdog: never hang a cutscene if a broken file fails to prepare
		if (_playRequested && !_prepared && !_paused && !_dispatchedEnd && (haxe.Timer.stamp() - _playRequestStamp) > WATCHDOG_TIMEOUT_SEC)
		{
			trace('[AndroidVideo] Watchdog timeout waiting for video prepare (${_mrl}); ending gracefully to prevent softlock.');
			_dispatchedError = true;
			_dispatchedEnd = true;
			_playing = false;
			_playRequested = false;
			onEncounteredError.dispatch('Video prepare timeout');
			onEndReached.dispatch();
		}
	}

	private function applyNativeVolume():Void
	{
		if (_disposed || _handle < 0 || !ensureJni()) return;
		var norm:Float = _noAudio ? 0.0 : (_volume / 100.0);
		if (norm < 0.0) norm = 0.0;
		if (norm > 1.0) norm = 1.0;
		try { _jniSetVolume(_handle, norm); } catch (_:Dynamic) {}
	}

	private inline function clearAllEventListeners():Void
	{
		if (onOpening != null) onOpening.removeAll();
		if (onPlaying != null) onPlaying.removeAll();
		if (onStopped != null) onStopped.removeAll();
		if (onPaused != null) onPaused.removeAll();
		if (onEndReached != null) onEndReached.removeAll();
		if (onEncounteredError != null) onEncounteredError.removeAll();
		if (onMediaChanged != null) onMediaChanged.removeAll();
		if (onCorked != null) onCorked.removeAll();
		if (onUncorked != null) onUncorked.removeAll();
		if (onTimeChanged != null) onTimeChanged.removeAll();
		if (onPositionChanged != null) onPositionChanged.removeAll();
		if (onLengthChanged != null) onLengthChanged.removeAll();
		if (onChapterChanged != null) onChapterChanged.removeAll();
		if (onMediaMetaChanged != null) onMediaMetaChanged.removeAll();
		if (onMediaParsedChanged != null) onMediaParsedChanged.removeAll();
		if (onFormatSetup != null) onFormatSetup.removeAll();
		if (onDisplay != null) onDisplay.removeAll();
	}

	public function dispose():Void
	{
		if (_disposed) return;
		_disposed = true;
		_playing = false;
		_playRequested = false;
		clearAllEventListeners();
		detachStageLoop();

		if (_handle >= 0 && ensureJni())
		{
			var h:Int = _handle;
			_handle = -1;
			try { _jniDispose(h); } catch (_:Dynamic) {}
		}

		cleanupTempBytesFile();

		if (bitmapData != null)
		{
			try { bitmapData.dispose(); } catch (_:Dynamic) {}
			bitmapData = null;
		}
		if (_texture != null)
		{
			try { _texture.dispose(); } catch (_:Dynamic) {}
			_texture = null;
		}
		_texW = 0;
		_texH = 0;
	}

	@:noCompletion
	private override function __enterFrame(deltaTime:Int):Void {}

	@:noCompletion
	private override function set_bitmapData(value:BitmapData):BitmapData
	{
		__bitmapData = value;
		__setRenderDirty();
		return __bitmapData;
	}

	private function get_mrl():Null<String> return _mrl;

	private function get_duration():Int64
	{
		if (_disposed || _handle < 0 || !ensureJni()) return -1;
		var d:Int = 0;
		try { d = _jniGetDurationMs(_handle); } catch (_:Dynamic) {}
		return d > 0 ? Int64.ofInt(d) : -1;
	}

	private function get_isPlaying():Bool return _playing;

	private function get_length():Int64 return get_duration();

	private function get_time():Int64
	{
		if (_disposed || _handle < 0 || !ensureJni()) return -1;
		var t:Int = 0;
		try { t = _jniGetTimeMs(_handle); } catch (_:Dynamic) {}
		return Int64.ofInt(t);
	}

	private function set_time(value:Int64):Int64
	{
		if (!_disposed && _handle >= 0 && ensureJni())
		{
			var ms:Int = Int64.toInt(value);
			if (ms < 0) ms = 0;
			try { _jniSetTimeMs(_handle, ms); } catch (_:Dynamic) {}
		}
		return value;
	}

	private function get_position():Single
	{
		var dur:Int = _lastDurationMs > 0 ? _lastDurationMs : ((_handle >= 0 && ensureJni()) ? (try _jniGetDurationMs(_handle) catch (_:Dynamic) 0) : 0);
		if (dur <= 0) return -1.0;
		var cur:Int = (_handle >= 0 && ensureJni()) ? (try _jniGetTimeMs(_handle) catch (_:Dynamic) 0) : 0;
		return cur / dur;
	}

	private function set_position(value:Single):Single
	{
		var dur:Int = _lastDurationMs > 0 ? _lastDurationMs : ((_handle >= 0 && ensureJni()) ? (try _jniGetDurationMs(_handle) catch (_:Dynamic) 0) : 0);
		if (dur > 0)
		{
			var clamped:Float = value < 0 ? 0 : (value > 1 ? 1 : value);
			set_time(Int64.ofInt(Std.int(clamped * dur)));
		}
		return value;
	}

	private function get_chapter():Int return 0;
	private function set_chapter(value:Int):Int return value;
	private function get_chapterCount():Int return 1;
	private function get_willPlay():Bool return !_disposed && _handle >= 0;
	private function get_rate():Single return _rate;

	private function set_rate(value:Single):Single
	{
		_rate = value;
		if (!_disposed && _handle >= 0 && ensureJni())
		{
			try { _jniSetRate(_handle, value); } catch (_:Dynamic) {}
		}
		return value;
	}

	private function get_isSeekable():Bool return true;
	private function get_canPause():Bool return true;
	private function get_volume():Int return _volume;

	private function set_volume(value:Int):Int
	{
		_volume = value < 0 ? 0 : value;
		applyNativeVolume();
		return _volume;
	}

	private function get_trackCount():Int return 1;
	private function get_track():Int return 0;
	private function set_track(value:Int):Int return value;
	private function get_channel():Int return 0;
	private function set_channel(value:Int):Int return value;
	private function get_delay():Int64 return _delay;
	private function set_delay(value:Int64):Int64 return _delay = value;
	private function get_role():UInt return _role;
	private function set_role(value:UInt):UInt return _role = value;
}
