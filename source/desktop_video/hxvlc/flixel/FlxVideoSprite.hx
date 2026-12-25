package hxvlc.flixel;

#if flixel
import flixel.graphics.FlxGraphic;
import flixel.util.FlxColor;
import flixel.FlxG;
import flixel.FlxSprite;
import haxe.io.Bytes;
import haxe.io.Path;
import hxvlc.externs.Types;
import hxvlc.util.macros.Define;
import hxvlc.util.Location;
import hxvlc.openfl.Video;
import openfl.utils.Assets;
import sys.FileSystem;

using StringTools;

/**
 * Uli Engine hardened override of hxvlc.flixel.FlxVideoSprite:
 * - Unregisters FlxG.signals.focusGained/focusLost on destroy() (fixes upstream signal leak)
 * - Guards against double-destroy() when scripts destroy a video sprite that is also a state member
 * - Guards async MainLoop callbacks (onOpening, onFormatSetup) against post-destroy Null Object Reference
 */
@:nullSafety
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
			bitmap.role = LibVLC_Role_Game;

			#if (FLX_SOUND_SYSTEM && flixel >= version("5.9.0"))
			if (!FlxG.sound.onVolumeChange.has(onVolumeChange))
				FlxG.sound.onVolumeChange.add(onVolumeChange);
			#elseif (FLX_SOUND_SYSTEM && flixel < version("5.9.0"))
			if (!FlxG.signals.postUpdate.has(onVolumeUpdate))
				FlxG.signals.postUpdate.add(onVolumeUpdate);
			#end

			#if FLX_SOUND_SYSTEM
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
			if (_videoDestroyed || bitmap == null || bitmap.bitmapData == null) return;
			try
			{
				loadGraphic(FlxGraphic.fromBitmapData(bitmap.bitmapData, false, null, false));
			}
			catch (_:Dynamic) {}
		});
		bitmap.visible = false;
		FlxG.game.addChild(bitmap);

		makeGraphic(1, 1, FlxColor.TRANSPARENT);
	}

	public function load(location:Location, ?options:Array<String>):Bool
	{
		if (_videoDestroyed || bitmap == null) return false;
		captureSongStartForSync(true);

		if (!FlxG.signals.focusGained.has(onFocusGained))
			FlxG.signals.focusGained.add(onFocusGained);

		if (!FlxG.signals.focusLost.has(onFocusLost))
			FlxG.signals.focusLost.add(onFocusLost);

		if (location != null && !(location is Int) && !(location is Bytes) && (location is String))
		{
			final location:String = cast(location, String);

			if (!location.contains('://'))
			{
				final absolutePath:String = FileSystem.absolutePath(location);

				if (FileSystem.exists(absolutePath))
					return bitmap.load(absolutePath, options);
				else if (Assets.exists(location))
				{
					final assetPath:String = Assets.getPath(location);

					if (assetPath != null)
					{
						if (FileSystem.exists(assetPath) && Path.isAbsolute(assetPath))
							return bitmap.load(assetPath, options);
						else if (!Path.isAbsolute(assetPath))
						{
							try
							{
								final assetBytes:Bytes = Assets.getBytes(location);

								if (assetBytes != null)
									return bitmap.load(assetBytes, options);
							}
							catch (e:Dynamic)
							{
								FlxG.log.error('Error loading asset bytes from location "$location": $e');

								return false;
							}
						}
					}

					return false;
				}
				else
				{
					FlxG.log.warn('Unable to find the video file at location "$location".');

					return false;
				}
			}
		}

		return bitmap.load(location, options);
	}

	public inline function loadFromSubItem(index:Int, ?options:Array<String>):Bool
	{
		return (!_videoDestroyed && bitmap != null) ? bitmap.loadFromSubItem(index, options) : false;
	}

	public inline function parseWithOptions(parse_flag:Int, timeout:Int):Bool
	{
		return (!_videoDestroyed && bitmap != null) ? bitmap.parseWithOptions(parse_flag, timeout) : false;
	}

	public inline function parseStop():Void
	{
		if (!_videoDestroyed && bitmap != null)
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
		if (!_videoDestroyed && bitmap != null)
			bitmap.stop();
	}

	public inline function pause():Void
	{
		if (!_videoDestroyed && bitmap != null)
			bitmap.pause();
	}

	public inline function resume():Void
	{
		if (!_videoDestroyed && bitmap != null)
			bitmap.resume();
	}

	public inline function togglePaused():Void
	{
		if (!_videoDestroyed && bitmap != null)
			bitmap.togglePaused();
	}

	public override function destroy():Void
	{
		if (_videoDestroyed)
			return;
		_videoDestroyed = true;

		if (FlxG.signals != null)
		{
			if (FlxG.signals.focusGained.has(onFocusGained))
				FlxG.signals.focusGained.remove(onFocusGained);
			if (FlxG.signals.focusLost.has(onFocusLost))
				FlxG.signals.focusLost.remove(onFocusLost);
		}

		#if (FLX_SOUND_SYSTEM && flixel >= version("5.9.0"))
		if (FlxG.sound != null && FlxG.sound.onVolumeChange.has(onVolumeChange))
			FlxG.sound.onVolumeChange.remove(onVolumeChange);
		#elseif (FLX_SOUND_SYSTEM && flixel < version("5.9.0"))
		if (FlxG.signals != null && FlxG.signals.postUpdate.has(onVolumeUpdate))
			FlxG.signals.postUpdate.remove(onVolumeUpdate);
		#end

		super.destroy();

		if (bitmap != null)
		{
			try { FlxG.removeChild(bitmap); } catch (_:Dynamic) {}
			try { bitmap.dispose(); } catch (_:Dynamic) {}
		}
	}

	public override function kill():Void
	{
		if (!_videoDestroyed && bitmap != null)
			bitmap.pause();

		super.kill();
	}

	public override function revive():Void
	{
		super.revive();

		if (!_videoDestroyed && bitmap != null)
			bitmap.resume();
	}

	@:noCompletion
	private function onFocusGained():Void
	{
		if (_videoDestroyed || bitmap == null) return;
		#if !mobile
		if (!FlxG.autoPause)
			return;
		#end

		if (resumeOnFocus)
		{
			resumeOnFocus = false;

			resume();
		}
	}

	@:noCompletion
	private function onFocusLost():Void
	{
		if (_videoDestroyed || bitmap == null) return;
		#if !mobile
		if (!FlxG.autoPause)
			return;
		#end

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

	#if (FLX_SOUND_SYSTEM && flixel < version("5.9.0"))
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
		if (_videoDestroyed || bitmap == null) return;
		final currentVolume:Int = Math.floor((vol * Define.getFloat('HXVLC_FLIXEL_VOLUME_MULTIPLIER', 125)) * volumeAdjust);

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
		if (!_videoDestroyed && bitmap != null)
		{
			#if FLX_SOUND_SYSTEM
			onVolumeChange((FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume);
			#else
			onVolumeChange(1);
			#end
		}

		return volumeAdjust = value;
	}
}
#end
