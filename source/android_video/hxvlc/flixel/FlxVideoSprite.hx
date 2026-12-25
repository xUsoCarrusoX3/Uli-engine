package hxvlc.flixel;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxColor;
import haxe.io.Bytes;
import haxe.io.Path;
import hxvlc.openfl.Video;
import hxvlc.util.Location;
import openfl.utils.Assets;
import sys.FileSystem;

using StringTools;

/**
 * Android drop-in replacement for `hxvlc.flixel.FlxVideoSprite` powered by `AndroidVideoPlayer`
 * (zero-copy Android MediaPlayer / MediaCodec GPU textures, no `libvlc.so`).
 */
class FlxVideoSprite extends FlxSprite
{
	public var volumeAdjust(default, set):Float = 1.0;
	public var autoPlaybackRate:Bool = true;
	public final bitmap:Video;

	@:noCompletion
	private var resumeOnFocus:Bool = false;

	@:noCompletion
	private var _videoDestroyed:Bool = false;

	@:noCompletion
	private var _appliedPlaybackRate:Float = -1.0;

	@:noCompletion
	private var _playStartSongPos:Float = -1.0;

	@:noCompletion
	private var _didInitialResync:Bool = false;

	public function new(?x:Float = 0, ?y:Float = 0):Void
	{
		super(x, y);

		bitmap = new Video(antialiasing);
		bitmap.forceRendering = true;
		bitmap.onOpening.add(function():Void
		{
			if (_videoDestroyed || bitmap == null) return;
			#if FLX_SOUND_SYSTEM
			if (!FlxG.signals.postUpdate.has(onVolumeUpdate))
				FlxG.signals.postUpdate.add(onVolumeUpdate);
			onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
			#else
			onVolumeChange(1);
			#end
			_appliedPlaybackRate = -1.0;
			syncPlaybackRate();
		});
		bitmap.onPlaying.add(function():Void
		{
			if (_videoDestroyed || bitmap == null) return;
			_appliedPlaybackRate = -1.0;
			syncPlaybackRate();
			resyncVideoToSongDrift();
		});
		bitmap.onFormatSetup.add(function():Void
		{
			if (_videoDestroyed || bitmap == null) return;
			if (bitmap.bitmapData != null)
				loadGraphic(FlxGraphic.fromBitmapData(bitmap.bitmapData, false, null, false));
		});
		bitmap.visible = false;
		FlxG.game.addChild(bitmap);

		makeGraphic(1, 1, FlxColor.TRANSPARENT);
	}

	public function load(location:Location, ?options:Array<String>):Bool
	{
		captureSongStartForSync(true);
		if (!FlxG.signals.focusGained.has(onFocusGained))
			FlxG.signals.focusGained.add(onFocusGained);

		if (!FlxG.signals.focusLost.has(onFocusLost))
			FlxG.signals.focusLost.add(onFocusLost);

		if (location != null && !(location is Int) && !(location is Bytes) && (location is String))
		{
			final locStr:String = cast(location, String);
			if (!locStr.contains('://'))
			{
				final absolutePath:String = FileSystem.absolutePath(locStr);
				if (FileSystem.exists(absolutePath))
					return bitmap.load(absolutePath, options);
				else if (FileSystem.exists(locStr))
					return bitmap.load(locStr, options);
				else if (Assets.exists(locStr))
					return bitmap.load(locStr, options);
				else
				{
					FlxG.log.warn('Unable to find the video file at location "$locStr".');
					return false;
				}
			}
		}

		return bitmap.load(location, options);
	}

	public inline function loadFromSubItem(index:Int, ?options:Array<String>):Bool
	{
		return bitmap.loadFromSubItem(index, options);
	}

	public inline function parseWithOptions(parse_flag:Int, timeout:Int):Bool
	{
		return bitmap.parseWithOptions(parse_flag, timeout);
	}

	public inline function parseStop():Void
	{
		bitmap.parseStop();
	}

	public inline function play():Bool
	{
		_appliedPlaybackRate = -1.0;
		captureSongStartForSync(false);
		var ok:Bool = (!_videoDestroyed && bitmap != null) ? bitmap.play() : false;
		if (ok) syncPlaybackRate();
		return ok;
	}

	@:noCompletion
	private function captureSongStartForSync(reset:Bool):Void
	{
		if (reset)
		{
			_playStartSongPos = -1.0;
			_didInitialResync = false;
		}
		if (!reset && _playStartSongPos >= 0.0) return;
		var ps = states.PlayState.instance;
		if (ps != null && @:privateAccess ps.startedCountdown && !ps.paused && FlxG.sound != null && FlxG.sound.music != null && FlxG.sound.music.playing)
			_playStartSongPos = backend.Conductor.songPosition;
	}

	@:noCompletion
	private function resyncVideoToSongDrift():Void
	{
		if (_didInitialResync || _playStartSongPos < 0.0 || _videoDestroyed || bitmap == null) return;
		_didInitialResync = true;
		var ps = states.PlayState.instance;
		if (ps == null || ps.paused || FlxG.sound == null || FlxG.sound.music == null || !FlxG.sound.music.playing) return;
		var driftMs:Float = backend.Conductor.songPosition - _playStartSongPos;
		if (driftMs > 60.0 && driftMs < 15000.0)
		{
			var targetMs:Int = Std.int(driftMs);
			try
			{
				var lenMs:Int = haxe.Int64.toInt(bitmap.length);
				if (lenMs > 100 && targetMs > lenMs - 50)
					targetMs = lenMs - 50;
				if (targetMs > 0)
					bitmap.time = haxe.Int64.ofInt(targetMs);
			}
			catch (_:Dynamic) {}
		}
	}

	public inline function stop():Void
	{
		bitmap.stop();
	}

	public inline function pause():Void
	{
		bitmap.pause();
	}

	public inline function resume():Void
	{
		bitmap.resume();
	}

	public inline function togglePaused():Void
	{
		bitmap.togglePaused();
	}

	public override function destroy():Void
	{
		if (_videoDestroyed) return;
		_videoDestroyed = true;
		#if FLX_SOUND_SYSTEM
		if (FlxG.signals.postUpdate.has(onVolumeUpdate))
			FlxG.signals.postUpdate.remove(onVolumeUpdate);
		#end

		if (FlxG.signals.focusGained.has(onFocusGained))
			FlxG.signals.focusGained.remove(onFocusGained);

		if (FlxG.signals.focusLost.has(onFocusLost))
			FlxG.signals.focusLost.remove(onFocusLost);

		super.destroy();

		if (bitmap != null)
		{
			if (bitmap.parent != null)
				bitmap.parent.removeChild(bitmap);
			bitmap.dispose();
		}
	}

	public override function kill():Void
	{
		bitmap.pause();
		super.kill();
	}

	public override function revive():Void
	{
		super.revive();
		bitmap.resume();
	}

	@:noCompletion
	private function onFocusGained():Void
	{
		if (resumeOnFocus)
		{
			resumeOnFocus = false;
			resume();
		}
	}

	@:noCompletion
	private function onFocusLost():Void
	{
		resumeOnFocus = bitmap.isPlaying;
		pause();
	}

	@:noCompletion
	private function syncPlaybackRate():Void
	{
		if (_videoDestroyed || !autoPlaybackRate || bitmap == null) return;
		var ps = states.PlayState.instance;
		if (ps == null) return;
		var target:Float = ps.playbackRate;
		if (Math.isNaN(target) || target <= 0.0) target = 1.0;
		if (target < 0.25) target = 0.25;
		if (target > 4.0) target = 4.0;
		if (_appliedPlaybackRate < 0.0 || Math.abs(target - _appliedPlaybackRate) > 0.005)
		{
			_appliedPlaybackRate = target;
			try { bitmap.rate = target; } catch (_:Dynamic) {}
		}
	}

	#if FLX_SOUND_SYSTEM
	@:noCompletion
	private function onVolumeUpdate():Void
	{
		if (_videoDestroyed || bitmap == null) return;
		onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
		syncPlaybackRate();
	}
	#end

	@:noCompletion
	private function onVolumeChange(vol:Float):Void
	{
		final currentVolume:Int = Math.floor((vol * 100.0) * volumeAdjust);
		if (bitmap.volume != currentVolume)
			bitmap.volume = currentVolume;
	}

	@:noCompletion
	private override function set_antialiasing(value:Bool):Bool
	{
		return antialiasing = (bitmap == null ? value : (bitmap.smoothing = value));
	}

	@:noCompletion
	private function set_volumeAdjust(value:Float):Float
	{
		#if FLX_SOUND_SYSTEM
		onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
		#else
		onVolumeChange(1);
		#end
		return volumeAdjust = value;
	}
}
