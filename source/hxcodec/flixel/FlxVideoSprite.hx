package hxcodec.flixel;

#if (VIDEOS_ALLOWED && (hxvlc || android))
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxColor;
import flixel.util.FlxSignal;
import haxe.Int64;
import haxe.io.Bytes;
import haxe.io.Path;
import hxvlc.openfl.Video;
import hxvlc.util.Location;
import openfl.utils.Assets;
import sys.FileSystem;

using StringTools;

/**
 * Compatibility bridge for `hxcodec.flixel.FlxVideoSprite` (hxCodec 3.x).
 * Supports both `play(path, shouldLoop)` (hxCodec style) and `load(path, options); play()` (hxvlc style),
 * backed by `hxvlc.openfl.Video` (PC) and the native Android GPU video engine (Android).
 */
@:keep
class FlxVideoSprite extends FlxSprite
{
	public var volumeAdjust(default, set):Float = 1.0;
	public var autoPlaybackRate:Bool = true;
	public var autoPause:Bool = true;
	public final bitmap:Video;

	public var onTextureSetup(default, null):FlxSignal = new FlxSignal();
	public var onEndReached(default, null):FlxSignal = new FlxSignal();

	private var resumeOnFocus:Bool = false;
	private var _disposed:Bool = false;
	private var _ended:Bool = false;
	private var _looping:Bool = false;
	private var _isPaused:Bool = false;
	private var _manualStop:Bool = false;
	private var _hasStartedPlaying:Bool = false;
	private var _playCalled:Bool = false;
	private var _failedPlay:Bool = false;
	private var _dispatchingEnd:Bool = false;
	private var _pendingSignalCleanup:Bool = false;
	private var _lastTime64:Int64 = -1;
	private var _stallElapsed:Float = 0.0;
	private var _notPlayingElapsed:Float = 0.0;
	private var _playElapsed:Float = 0.0;
	private var _activePlayTime:Float = 0.0;
	private var _knownLengthMs:Float = -1.0;
	private var _appliedRate:Float = -1.0;

	public function new(?x:Float = 0, ?y:Float = 0):Void
	{
		super(x, y);

		bitmap = new Video(antialiasing);
		bitmap.forceRendering = true;
		bitmap.onOpening.add(function():Void
		{
			if (_disposed) return;
			attachPostUpdate();
			#if FLX_SOUND_SYSTEM
			onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
			#else
			onVolumeChange(1);
			#end
			_appliedRate = -1.0;
			syncPlaybackRate();
		});
		bitmap.onPlaying.add(function():Void
		{
			if (_disposed) return;
			_hasStartedPlaying = true;
			_isPaused = false;
			_notPlayingElapsed = 0.0;
			_stallElapsed = 0.0;
			attachPostUpdate();
			_appliedRate = -1.0;
			syncPlaybackRate();
		});
		bitmap.onLengthChanged.add(function(newLen:Int64):Void
		{
			if (_disposed) return;
			var lenMs:Float = Int64.toInt(newLen);
			if (lenMs > 0)
				_knownLengthMs = lenMs;
		});
		bitmap.onPaused.add(function():Void
		{
			if (_disposed) return;
			_isPaused = true;
		});
		bitmap.onStopped.add(function():Void
		{
			if (_disposed) return;
			if (_hasStartedPlaying && !_manualStop && !_looping && !_ended)
				fireEndReached();
		});
		bitmap.onEncounteredError.add(function(err:String):Void
		{
			if (_disposed || _ended) return;
			trace('[FlxVideoSprite] Playback error ($err); dispatching onEndReached.');
			fireEndReached();
		});
		bitmap.onFormatSetup.add(function():Void
		{
			if (_disposed || bitmap == null) return;
			if (bitmap.bitmapData != null)
				loadGraphic(FlxGraphic.fromBitmapData(bitmap.bitmapData, false, null, false));
			onTextureSetup.dispatch();
		});
		bitmap.onEndReached.add(function():Void
		{
			fireEndReached();
		});
		bitmap.visible = false;
		if (FlxG.game != null)
			FlxG.game.addChild(bitmap);

		makeGraphic(1, 1, FlxColor.TRANSPARENT);
	}

	private inline function attachPostUpdate():Void
	{
		if (!_disposed && !FlxG.signals.postUpdate.has(onPostUpdate))
			FlxG.signals.postUpdate.add(onPostUpdate);
	}

	private function fireEndReached():Void
	{
		if (_disposed || _ended) return;
		_ended = true;
		if (FlxG.signals.postUpdate.has(onPostUpdate))
			FlxG.signals.postUpdate.remove(onPostUpdate);
		_dispatchingEnd = true;
		try { onEndReached.dispatch(); } catch (e:Dynamic) { trace('[FlxVideoSprite] onEndReached error: $e'); }
		_dispatchingEnd = false;
		if (_pendingSignalCleanup)
		{
			_pendingSignalCleanup = false;
			onTextureSetup.removeAll();
			onEndReached.removeAll();
		}
	}

	public function load(location:Location, ?options:Array<String>):Bool
	{
		if (_disposed || bitmap == null) return false;
		_looping = false;
		if (options != null)
		{
			for (opt in options)
			{
				if (opt != null && (opt.indexOf('input-repeat') >= 0 || opt.indexOf('--repeat') >= 0))
				{
					_looping = true;
					break;
				}
			}
		}
		if (autoPause)
		{
			if (!FlxG.signals.focusGained.has(onFocusGained))
				FlxG.signals.focusGained.add(onFocusGained);
			if (!FlxG.signals.focusLost.has(onFocusLost))
				FlxG.signals.focusLost.add(onFocusLost);
		}

		if (location != null && !(location is Int) && !(location is Bytes) && (location is String))
		{
			final locStr:String = cast(location, String);
			if (!locStr.contains('://'))
			{
				final abs:String = FileSystem.absolutePath(locStr);
				if (FileSystem.exists(abs))
					return bitmap.load(abs, options);
				if (FileSystem.exists(locStr))
					return bitmap.load(locStr, options);
				if (Assets.exists(locStr))
				{
					final assetPath:String = Assets.getPath(locStr);
					if (assetPath != null && FileSystem.exists(assetPath) && Path.isAbsolute(assetPath))
						return bitmap.load(assetPath, options);
					try
					{
						final bytes:Bytes = Assets.getBytes(locStr);
						if (bytes != null) return bitmap.load(bytes, options);
					}
					catch (_:Dynamic) {}
					return bitmap.load(locStr, options);
				}
				var fallback:String = Paths.video(locStr);
				if (fallback != null && fallback != locStr && FileSystem.exists(fallback))
					return bitmap.load(FileSystem.absolutePath(fallback), options);
			}
		}

		return bitmap.load(location, options);
	}

	/**
	 * Supports both hxCodec `play(path, shouldLoop)` and hxvlc `load(path); play()`.
	 */
	public function play(?location:Dynamic, ?shouldLoop:Bool = false):Bool
	{
		if (_disposed || bitmap == null) return false;
		_ended = false;
		_manualStop = false;
		_isPaused = false;
		_hasStartedPlaying = false;
		_playCalled = true;
		_failedPlay = false;
		_lastTime64 = -1;
		_stallElapsed = 0.0;
		_notPlayingElapsed = 0.0;
		_playElapsed = 0.0;
		_activePlayTime = 0.0;
		_knownLengthMs = -1.0;
		_appliedRate = -1.0;
		if (shouldLoop == true)
			_looping = true;

		if (location != null)
		{
			_looping = (shouldLoop == true);
			var opts:Array<String> = _looping ? ['input-repeat=65545'] : null;
			if (!load(location, opts))
			{
				_failedPlay = true;
				attachPostUpdate();
				return false;
			}
		}
		var ok:Bool = bitmap.play();
		if (!ok)
			_failedPlay = true;
		else
			syncPlaybackRate();
		attachPostUpdate();
		return ok;
	}

	public function stop():Void
	{
		if (_disposed || bitmap == null) return;
		_manualStop = true;
		bitmap.stop();
	}

	public function pause():Void
	{
		if (_disposed || bitmap == null) return;
		_isPaused = true;
		bitmap.pause();
	}

	public function resume():Void
	{
		if (_disposed || bitmap == null) return;
		_isPaused = false;
		_notPlayingElapsed = 0.0;
		_stallElapsed = 0.0;
		bitmap.resume();
	}

	override public function destroy():Void
	{
		if (_disposed) return;
		_disposed = true;
		_manualStop = true;

		if (FlxG.signals.focusGained.has(onFocusGained))
			FlxG.signals.focusGained.remove(onFocusGained);
		if (FlxG.signals.focusLost.has(onFocusLost))
			FlxG.signals.focusLost.remove(onFocusLost);
		if (FlxG.signals.postUpdate.has(onPostUpdate))
			FlxG.signals.postUpdate.remove(onPostUpdate);

		super.destroy();

		if (bitmap != null)
		{
			try
			{
				if (!_ended || bitmap.isPlaying)
					bitmap.stop();
			}
			catch (_:Dynamic) {}
			try { bitmap.dispose(); } catch (_:Dynamic) {}
			if (bitmap.parent != null)
				try { bitmap.parent.removeChild(bitmap); } catch (_:Dynamic) {}
		}
		if (_dispatchingEnd)
			_pendingSignalCleanup = true;
		else
		{
			onTextureSetup.removeAll();
			onEndReached.removeAll();
		}
	}

	private inline function getDesiredPlaybackRate():Float
	{
		var r:Float = 1.0;
		if (autoPlaybackRate && states.PlayState.instance != null)
		{
			var pr:Float = states.PlayState.instance.playbackRate;
			if (!Math.isNaN(pr) && pr > 0.0)
				r = pr;
		}
		if (r < 0.25) r = 0.25;
		if (r > 4.0) r = 4.0;
		return r;
	}

	private function syncPlaybackRate():Void
	{
		if (_disposed || bitmap == null || !autoPlaybackRate) return;
		var target:Float = getDesiredPlaybackRate();
		if (_appliedRate < 0.0 || Math.abs(target - _appliedRate) > 0.005)
		{
			_appliedRate = target;
			try { bitmap.rate = target; } catch (_:Dynamic) {}
		}
	}

	private function onPostUpdate():Void
	{
		if (_disposed || bitmap == null) return;
		#if FLX_SOUND_SYSTEM
		onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
		#end
		if (!_ended && _playCalled && !_isPaused)
			syncPlaybackRate();
		if (_ended || _looping || _isPaused || !_playCalled)
			return;
		if (_failedPlay)
		{
			fireEndReached();
			return;
		}
		var dt:Float = FlxG.elapsed;
		if (dt < 0.0 || dt > 0.1) dt = 0.016;
		_playElapsed += dt;

		final playingNow:Bool = bitmap.isPlaying;
		if (playingNow)
		{
			_hasStartedPlaying = true;
			_notPlayingElapsed = 0.0;

			var effRate:Float = (_appliedRate > 0.0) ? _appliedRate : getDesiredPlaybackRate();
			_activePlayTime += dt * effRate;

			final len:Int64 = bitmap.length;
			final dur:Int64 = (len > Int64.ofInt(0)) ? len : bitmap.duration;
			if (dur > Int64.ofInt(0))
			{
				var durMs:Float = Int64.toInt(dur);
				if (durMs > 0)
					_knownLengthMs = durMs;
			}
			if (_knownLengthMs > 0.0 && _activePlayTime >= (_knownLengthMs / 1000.0) + 0.65)
			{
				fireEndReached();
				return;
			}

			final cur:Int64 = bitmap.time;
			final pos:Float = bitmap.position;
			final nearEnd:Bool = (pos >= 0.96) || (dur > Int64.ofInt(0) && cur >= (dur - Int64.ofInt(450)));
			if (cur == _lastTime64)
			{
				_stallElapsed += dt;
				final stallLimit:Float = nearEnd ? 0.35 : (cur > Int64.ofInt(0) ? 1.50 : 2.50);
				if (_stallElapsed >= stallLimit)
				{
					fireEndReached();
					return;
				}
			}
			else
			{
				_lastTime64 = cur;
				_stallElapsed = 0.0;
			}
		}
		else if (_hasStartedPlaying)
		{
			_notPlayingElapsed += dt;
			if (_notPlayingElapsed >= 0.20)
			{
				fireEndReached();
				return;
			}
		}
		else if (_playElapsed >= 4.0)
		{
			fireEndReached();
			return;
		}
	}

	private function onFocusGained():Void
	{
		if (resumeOnFocus)
		{
			resumeOnFocus = false;
			resume();
		}
	}

	private function onFocusLost():Void
	{
		resumeOnFocus = bitmap != null && bitmap.isPlaying;
		if (resumeOnFocus)
			pause();
	}

	private function onVolumeChange(vol:Float):Void
	{
		if (bitmap != null)
			bitmap.volume = Std.int(Math.max(0, Math.min(100, Math.round(vol * volumeAdjust * 100))));
	}

	private function set_volumeAdjust(v:Float):Float
	{
		volumeAdjust = v;
		#if FLX_SOUND_SYSTEM
		onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
		#else
		onVolumeChange(1);
		#end
		return v;
	}
}
#else
@:keep
class FlxVideoSprite extends flixel.FlxSprite
{
	public var onTextureSetup(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onEndReached(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public function new(?x:Float = 0, ?y:Float = 0) { super(x, y); makeGraphic(1, 1, flixel.util.FlxColor.TRANSPARENT); }
	public function load(location:Dynamic, ?options:Array<String>):Bool return false;
	public function play(?location:Dynamic, ?shouldLoop:Bool = false):Bool { onEndReached.dispatch(); return false; }
	public function stop():Void {}
	public function pause():Void {}
	public function resume():Void {}
}
#end
