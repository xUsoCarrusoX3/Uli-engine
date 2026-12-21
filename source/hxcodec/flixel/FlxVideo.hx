package hxcodec.flixel;

#if (VIDEOS_ALLOWED && (hxvlc || android))
import flixel.FlxG;
import flixel.util.FlxSignal;
import haxe.Int64;
import haxe.io.Bytes;
import haxe.io.Path;
import hxvlc.openfl.Video as HxVlcVideo;
import hxvlc.util.Location;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.utils.Assets;
import sys.FileSystem;

using StringTools;

/**
 * Zero-dependency compatibility bridge for `hxcodec.flixel.FlxVideo` (hxCodec 2.x & 3.x).
 * Delegates all playback to `hxvlc.openfl.Video` on PC and the native Android GPU video engine on Android,
 * so legacy Psych 0.6/0.7 mod scripts (e.g. VideoSpriteScript.hx) work without bundling libvlc or hxCodec.
 */
@:keep
class FlxVideo extends Bitmap
{
	public var onOpening(default, null):FlxSignal = new FlxSignal();
	public var onPlaying(default, null):FlxSignal = new FlxSignal();
	public var onStopped(default, null):FlxSignal = new FlxSignal();
	public var onPaused(default, null):FlxSignal = new FlxSignal();
	public var onEndReached(default, null):FlxSignal = new FlxSignal();
	public var onTextureSetup(default, null):FlxSignal = new FlxSignal();
	public var onFormatSetup(default, null):FlxSignal = new FlxSignal();

	/** Legacy hxCodec 2.x / MP4Handler callback invoked when playback finishes. */
	public var finishCallback:Void->Void = null;

	public var autoVolumeHandle:Bool = true;
	public var autoPlaybackRate:Bool = true;
	public var autoResize:Bool = true;
	public var canSkip:Bool = false;
	public var volumeAdjust(default, set):Float = 1.0;

	public var isPlaying(get, never):Bool;
	public var length(get, never):Int64;
	public var duration(get, never):Int64;
	public var time(get, set):Int64;
	public var rate(get, set):Single;
	public var volume(get, set):Int;

	public var video(default, null):HxVlcVideo;

	private var _disposed:Bool = false;
	private var _addedToStage:Bool = false;
	private var _pausedMusic:Bool = false;
	private var _ended:Bool = false;
	private var _looping:Bool = false;
	private var _isPaused:Bool = false;
	private var _pauseRequested:Bool = false;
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
	private var _wallPlayTime:Float = 0.0;
	private var _knownLengthMs:Float = -1.0;
	private var _containerLengthMs:Float = -1.0;
	private var _lastSourcePath:String = '';
	private var _manualRate:Float = 1.0;
	private var _appliedRate:Float = -1.0;

	public function new(smoothing:Bool = true):Void
	{
		super(null, AUTO, smoothing);

		video = new HxVlcVideo(smoothing);
		video.forceRendering = true;
		video.visible = false;

		video.onOpening.add(function():Void
		{
			if (_disposed) return;
			attachPostUpdate();
			#if FLX_SOUND_SYSTEM
			applyVolume();
			#end
			_appliedRate = -1.0;
			syncPlaybackRate();
			onOpening.dispatch();
		});

		video.onPlaying.add(function():Void
		{
			if (_disposed) return;
			_hasStartedPlaying = true;
			_isPaused = false;
			_pauseRequested = false;
			_notPlayingElapsed = 0.0;
			_stallElapsed = 0.0;
			attachPostUpdate();
			_appliedRate = -1.0;
			syncPlaybackRate();
			onPlaying.dispatch();
		});

		video.onLengthChanged.add(function(newLen:Int64):Void
		{
			if (_disposed) return;
			var lenMs:Float = Int64.toInt(newLen);
			if (lenMs > 0)
				_knownLengthMs = lenMs;
		});

		video.onPaused.add(function():Void
		{
			if (_disposed) return;
			// Ignore late/stale LibVLC MediaPlayerPaused events that arrive after resume() was already called
			if (_pauseRequested)
				_isPaused = true;
			onPaused.dispatch();
		});

		video.onStopped.add(function():Void
		{
			if (_disposed) return;
			onStopped.dispatch();
			if (_hasStartedPlaying && !_manualStop && !_looping && !_ended)
				fireEndReached();
		});

		video.onEncounteredError.add(function(err:String):Void
		{
			if (_disposed || _ended) return;
			trace('[FlxVideo] Playback error ($err); dispatching onEndReached to prevent stuck video.');
			fireEndReached();
		});

		video.onFormatSetup.add(function():Void
		{
			if (_disposed || video == null) return;
			this.bitmapData = video.bitmapData;
			if (autoResize && FlxG.stage != null)
				onGameResized(FlxG.stage.stageWidth, FlxG.stage.stageHeight);
			onTextureSetup.dispatch();
			onFormatSetup.dispatch();
		});

		video.onEndReached.add(function():Void
		{
			fireEndReached();
		});

		if (FlxG.game != null)
			FlxG.game.addChild(video);
		FlxG.addChildBelowMouse(this);
		_addedToStage = true;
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

		if (_pausedMusic && FlxG.sound != null && FlxG.sound.music != null)
		{
			_pausedMusic = false;
			FlxG.sound.music.resume();
		}

		_dispatchingEnd = true;
		var cb = finishCallback;
		if (cb != null)
		{
			finishCallback = null;
			try { cb(); } catch (e:Dynamic) {
				trace('[FlxVideo] finishCallback error: $e');
				#if HSCRIPT_ALLOWED
				try { psychlua.HScript.appendScriptErrorLog('[FlxVideo] finishCallback error ($_lastSourcePath): $e'); } catch (_:Dynamic) {}
				#end
			}
		}
		try { onEndReached.dispatch(); } catch (e:Dynamic) {
			trace('[FlxVideo] onEndReached dispatch error: $e');
			#if HSCRIPT_ALLOWED
			try { psychlua.HScript.appendScriptErrorLog('[FlxVideo] onEndReached dispatch error ($_lastSourcePath): $e'); } catch (_:Dynamic) {}
			#end
		}
		_dispatchingEnd = false;

		if (_pendingSignalCleanup)
		{
			_pendingSignalCleanup = false;
			clearSignals();
		}
	}

	/**
	 * Reads the exact MP4 container duration (ms) from the `moov`/`mvhd` atom so
	 * non-looping playback always has a reliable duration even if LibVLC reports -1.
	 */
	private static function readMp4DurationMs(path:String):Float
	{
		if (path == null || path.length == 0) return -1.0;
		var low:String = path.toLowerCase();
		if (!low.endsWith('.mp4') && !low.endsWith('.m4v') && !low.endsWith('.mov')) return -1.0;
		try
		{
			if (!FileSystem.exists(path)) return -1.0;
			var fh = sys.io.File.read(path, true);
			fh.bigEndian = true;
			var fileLen:Int = FileSystem.stat(path).size;
			var durMs:Float = parseMp4Atoms(fh, 0, fileLen, 0);
			fh.close();
			return durMs;
		}
		catch (_:Dynamic) {}
		return -1.0;
	}

	private static function parseMp4Atoms(fh:sys.io.FileInput, startPos:Int, endPos:Int, depth:Int):Float
	{
		if (depth > 4) return -1.0;
		var pos:Int = startPos;
		while (pos + 8 <= endPos)
		{
			fh.seek(pos, sys.io.FileSeek.SeekBegin);
			var size32:Int = fh.readInt32();
			var boxType:String = fh.readString(4);
			var headerSize:Int = 8;
			var boxSize:Int = size32;
			if (size32 == 1)
			{
				if (pos + 16 > endPos) break;
				var hi:Int = fh.readInt32();
				var lo:Int = fh.readInt32();
				headerSize = 16;
				if (hi != 0 || lo <= 0) break;
				boxSize = lo;
			}
			else if (size32 == 0)
			{
				boxSize = endPos - pos;
			}
			if (boxSize < headerSize || pos + boxSize > endPos) break;

			if (boxType == 'moov')
			{
				var found:Float = parseMp4Atoms(fh, pos + headerSize, pos + boxSize, depth + 1);
				if (found > 0.0) return found;
			}
			else if (boxType == 'mvhd')
			{
				var ver:Int = fh.readByte();
				fh.readByte(); fh.readByte(); fh.readByte(); // flags
				if (ver == 0 && pos + headerSize + 20 <= pos + boxSize)
				{
					fh.readInt32(); // creation
					fh.readInt32(); // modification
					var timescale:Int = fh.readInt32();
					var duration:Int = fh.readInt32();
					if (timescale > 0 && duration > 0)
						return (duration * 1000.0) / timescale;
				}
				else if (ver == 1 && pos + headerSize + 32 <= pos + boxSize)
				{
					fh.readInt32(); fh.readInt32(); // creation64
					fh.readInt32(); fh.readInt32(); // modification64
					var timescale:Int = fh.readInt32();
					var durHi:Int = fh.readInt32();
					var durLo:Int = fh.readInt32();
					if (timescale > 0)
					{
						var durF:Float = durHi * 4294967296.0 + (durLo < 0 ? (durLo + 4294967296.0) : durLo);
						if (durF > 0.0) return (durF * 1000.0) / timescale;
					}
				}
			}
			pos += boxSize;
		}
		return -1.0;
	}

	private function clearSignals():Void
	{
		finishCallback = null;
		onOpening.removeAll();
		onPlaying.removeAll();
		onStopped.removeAll();
		onPaused.removeAll();
		onEndReached.removeAll();
		onTextureSetup.removeAll();
		onFormatSetup.removeAll();
	}

	private function resolveLocation(location:Dynamic):Location
	{
		if (location != null && !(location is Int) && !(location is Bytes) && (location is String))
		{
			final raw:String = cast(location, String);
			if (!raw.contains('://'))
			{
				final abs:String = FileSystem.absolutePath(raw);
				if (FileSystem.exists(abs))
					return abs;
				if (FileSystem.exists(raw))
					return raw;
				if (Assets.exists(raw))
				{
					final assetPath:String = Assets.getPath(raw);
					if (assetPath != null && FileSystem.exists(assetPath) && Path.isAbsolute(assetPath))
						return assetPath;
					try
					{
						final bytes:Bytes = Assets.getBytes(raw);
						if (bytes != null) return bytes;
					}
					catch (_:Dynamic) {}
					return raw;
				}
				// Fallback: try Paths.video(raw) if mod passed a bare video name
				var fallback:String = Paths.video(raw);
				if (fallback != null && fallback != raw)
				{
					final absFb:String = FileSystem.absolutePath(fallback);
					if (FileSystem.exists(absFb)) return absFb;
					if (FileSystem.exists(fallback)) return fallback;
					if (Assets.exists(fallback)) return fallback;
				}
			}
		}
		return location;
	}

	public function load(location:Location, ?options:Array<String>):Bool
	{
		if (_disposed || video == null) return false;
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
		if (FlxG.autoPause)
		{
			if (!FlxG.signals.focusGained.has(resume))
				FlxG.signals.focusGained.add(resume);
			if (!FlxG.signals.focusLost.has(pause))
				FlxG.signals.focusLost.add(pause);
		}
		if (!FlxG.signals.gameResized.has(onGameResized))
			FlxG.signals.gameResized.add(onGameResized);

		var resolvedLoc:Location = resolveLocation(location);
		_containerLengthMs = -1.0;
		_lastSourcePath = '';
		if (resolvedLoc != null && (resolvedLoc is String))
		{
			_lastSourcePath = cast(resolvedLoc, String);
			var mp4Ms:Float = readMp4DurationMs(_lastSourcePath);
			if (mp4Ms > 0.0)
			{
				_containerLengthMs = mp4Ms;
				_knownLengthMs = mp4Ms;
			}
		}

		return video.load(resolvedLoc, options);
	}

	/**
	 * Supports both hxCodec 3.x `play(path, shouldLoop)` and hxvlc `load(path); play()`.
	 */
	public function play(?location:Dynamic, ?shouldLoop:Bool = false):Bool
	{
		if (_disposed || video == null) return false;
		_ended = false;
		_manualStop = false;
		_isPaused = false;
		_pauseRequested = false;
		_hasStartedPlaying = false;
		_playCalled = true;
		_failedPlay = false;
		_lastTime64 = -1;
		_stallElapsed = 0.0;
		_notPlayingElapsed = 0.0;
		_playElapsed = 0.0;
		_activePlayTime = 0.0;
		_wallPlayTime = 0.0;
		_knownLengthMs = _containerLengthMs;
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
		var ok:Bool = video.play();
		if (!ok)
			_failedPlay = true;
		else
			syncPlaybackRate();
		attachPostUpdate();
		return ok;
	}

	/**
	 * Legacy hxCodec 2.x / MP4Handler `playVideo(path, repeat, pauseMusic)`.
	 */
	public function playVideo(path:String, ?repeat:Bool = false, ?pauseMusic:Bool = false):Bool
	{
		if (pauseMusic && FlxG.sound != null && FlxG.sound.music != null && FlxG.sound.music.playing)
		{
			FlxG.sound.music.pause();
			_pausedMusic = true;
		}
		return play(path, repeat);
	}

	public function pause():Void
	{
		if (_disposed || video == null) return;
		_pauseRequested = true;
		_isPaused = true;
		try { video.pause(); } catch (_:Dynamic) {}
	}

	public function resume():Void
	{
		if (_disposed || video == null) return;
		_pauseRequested = false;
		_isPaused = false;
		_notPlayingElapsed = 0.0;
		_stallElapsed = 0.0;
		try { video.resume(); } catch (_:Dynamic) {}
	}

	public function stop():Void
	{
		if (_disposed || video == null) return;
		_manualStop = true;
		try { video.stop(); } catch (_:Dynamic) {}
	}

	public function dispose():Void
	{
		if (_disposed) return;
		_disposed = true;
		_manualStop = true;

		var prevBmd:BitmapData = this.bitmapData;
		this.bitmapData = null;

		if (prevBmd != null)
		{
			// Remove & destroy any orphaned PlayState FlxSprite still referencing this video's BitmapData
			// so freeing the underlying GPU texture can NEVER leave a stuck solid-black sprite on screen.
			if (states.PlayState.instance != null && states.PlayState.instance.members != null)
			{
				try
				{
					var orphans:Array<flixel.FlxSprite> = [];
					for (m in states.PlayState.instance.members)
					{
						if (m != null && Std.isOfType(m, flixel.FlxSprite))
						{
							var sp:flixel.FlxSprite = cast m;
							if (sp.exists && sp.graphic != null && sp.graphic.bitmap == prevBmd)
								orphans.push(sp);
						}
					}
					for (osp in orphans)
					{
						try { states.PlayState.instance.remove(osp, true); } catch (_:Dynamic) {}
						try { osp.destroy(); } catch (_:Dynamic) {}
					}
				}
				catch (_:Dynamic) {}
			}
			if (FlxG.bitmap != null)
			{
				try
				{
					var cachedKey:String = FlxG.bitmap.findKeyForBitmap(prevBmd);
					if (cachedKey != null)
					{
						var g = FlxG.bitmap.get(cachedKey);
						if (g != null && g.useCount <= 0)
							FlxG.bitmap.remove(g);
					}
				}
				catch (_:Dynamic) {}
			}
		}

		if (FlxG.signals.focusGained.has(resume))
			FlxG.signals.focusGained.remove(resume);
		if (FlxG.signals.focusLost.has(pause))
			FlxG.signals.focusLost.remove(pause);
		if (FlxG.signals.gameResized.has(onGameResized))
			FlxG.signals.gameResized.remove(onGameResized);
		if (FlxG.signals.postUpdate.has(onPostUpdate))
			FlxG.signals.postUpdate.remove(onPostUpdate);

		if (_pausedMusic && FlxG.sound != null && FlxG.sound.music != null)
		{
			_pausedMusic = false;
			FlxG.sound.music.resume();
		}

		if (video != null)
		{
			try
			{
				if (!_ended || video.isPlaying)
					video.stop();
			}
			catch (_:Dynamic) {}
			try { video.dispose(); } catch (_:Dynamic) {}
			if (video.parent != null)
				try { video.parent.removeChild(video); } catch (_:Dynamic) {}
			video = null;
		}

		if (_addedToStage)
		{
			_addedToStage = false;
			if (this.parent != null)
				try { this.parent.removeChild(this); } catch (_:Dynamic) {}
		}

		if (_dispatchingEnd)
			_pendingSignalCleanup = true;
		else
			clearSignals();
	}

	public inline function destroy():Void
	{
		dispose();
	}

	private function onGameResized(w:Int, h:Int):Void
	{
		if (_disposed || !autoResize || bitmapData == null || bitmapData.width <= 0 || bitmapData.height <= 0)
			return;
		var aspect:Float = Math.min(w / bitmapData.width, h / bitmapData.height);
		width = bitmapData.width * aspect;
		height = bitmapData.height * aspect;
		x = (w - width) * 0.5;
		y = (h - height) * 0.5;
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
		else if (_manualRate > 0.0)
		{
			r = _manualRate;
		}
		if (r < 0.25) r = 0.25;
		if (r > 4.0) r = 4.0;
		return r;
	}

	private function syncPlaybackRate():Void
	{
		if (_disposed || video == null) return;
		var target:Float = getDesiredPlaybackRate();
		if (_appliedRate < 0.0 || Math.abs(target - _appliedRate) > 0.005)
		{
			_appliedRate = target;
			try { video.rate = target; } catch (_:Dynamic) {}
		}
	}

	private function onPostUpdate():Void
	{
		if (_disposed || video == null) return;
		#if FLX_SOUND_SYSTEM
		if (autoVolumeHandle)
			applyVolume();
		#end
		if (!_ended && _playCalled && !_isPaused)
			syncPlaybackRate();

		final gamePaused:Bool = (states.PlayState.instance != null && states.PlayState.instance.paused);
		final playingNow:Bool = video.isPlaying;
		if (_isPaused && !gamePaused && !_pauseRequested && playingNow)
			_isPaused = false;

		if (_ended || _looping || _isPaused || gamePaused || !_playCalled)
			return;

		if (_failedPlay)
		{
			fireEndReached();
			return;
		}

		var dt:Float = FlxG.elapsed;
		if (dt < 0.0 || dt > 0.1) dt = 0.016;
		_playElapsed += dt;

		var effRate:Float = (_appliedRate > 0.0) ? _appliedRate : getDesiredPlaybackRate();
		_wallPlayTime += dt * effRate;
		if (_knownLengthMs > 0.0 && _wallPlayTime >= (_knownLengthMs / 1000.0) + 1.25)
		{
			fireEndReached();
			return;
		}

		if (playingNow)
		{
			_hasStartedPlaying = true;
			_notPlayingElapsed = 0.0;
			_activePlayTime += dt * effRate;

			final len:Int64 = video.length;
			final dur:Int64 = (len > Int64.ofInt(0)) ? len : video.duration;
			if (dur > Int64.ofInt(0))
			{
				var durMs:Float = Int64.toInt(dur);
				if (durMs > 0)
					_knownLengthMs = durMs;
			}

			// Wall-clock duration overrun guard: impossible for a non-looping video to stay stuck past its true length
			if (_knownLengthMs > 0.0 && _activePlayTime >= (_knownLengthMs / 1000.0) + 0.65)
			{
				fireEndReached();
				return;
			}

			final cur:Int64 = video.time;
			final pos:Float = video.position;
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

	#if FLX_SOUND_SYSTEM
	private inline function applyVolume():Void
	{
		if (video == null) return;
		var vol:Float = (FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume * volumeAdjust;
		video.volume = Std.int(Math.max(0, Math.min(100, Math.round(vol * 100))));
	}
	#end

	private function set_volumeAdjust(v:Float):Float
	{
		volumeAdjust = v;
		#if FLX_SOUND_SYSTEM
		if (autoVolumeHandle) applyVolume();
		#end
		return v;
	}

	private function get_isPlaying():Bool return (!_disposed && video != null) ? video.isPlaying : false;
	private function get_length():Int64 return (!_disposed && video != null) ? video.length : 0;
	private function get_duration():Int64 return (!_disposed && video != null) ? video.duration : 0;
	private function get_time():Int64 return (!_disposed && video != null) ? video.time : 0;
	private function set_time(v:Int64):Int64 return (!_disposed && video != null) ? (video.time = v) : 0;
	private function get_rate():Single return (!_disposed && video != null) ? video.rate : 1.0;
	private function set_rate(v:Single):Single
	{
		autoPlaybackRate = false;
		var clamped:Float = (v < 0.25) ? 0.25 : ((v > 4.0) ? 4.0 : v);
		_manualRate = clamped;
		_appliedRate = clamped;
		return (!_disposed && video != null) ? (video.rate = clamped) : clamped;
	}
	private function get_volume():Int return (!_disposed && video != null) ? video.volume : 0;
	private function set_volume(v:Int):Int
	{
		autoVolumeHandle = false;
		return (!_disposed && video != null) ? (video.volume = v) : 0;
	}
}
#else
@:keep
class FlxVideo extends openfl.display.Bitmap
{
	public var onOpening(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onPlaying(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onStopped(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onPaused(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onEndReached(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onTextureSetup(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onFormatSetup(default, null):flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var finishCallback:Void->Void = null;
	public function new(smoothing:Bool = true) { super(null, AUTO, smoothing); }
	public function load(location:Dynamic, ?options:Array<String>):Bool return false;
	public function play(?location:Dynamic, ?shouldLoop:Bool = false):Bool { if (finishCallback != null) finishCallback(); onEndReached.dispatch(); return false; }
	public function playVideo(path:String, ?repeat:Bool = false, ?pauseMusic:Bool = false):Bool return play(path, repeat);
	public function pause():Void {}
	public function resume():Void {}
	public function stop():Void {}
	public function dispose():Void {}
	public function destroy():Void {}
}
#end
