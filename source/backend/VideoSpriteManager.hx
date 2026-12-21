package backend;

import flixel.FlxG;
import flixel.FlxSprite;
#if (VIDEOS_ALLOWED && (hxvlc || android))
import hxvlc.flixel.FlxVideoSprite;
#end

using StringTools;

// bridge for legacy videoSpritePE.lua scripts
@:keep
class VideoSpriteManager extends FlxSprite
{
	#if (VIDEOS_ALLOWED && (hxvlc || android))
	public var videoSprite:FlxVideoSprite;
	public var bitmap(get, never):Dynamic;
	public var paused(get, set):Bool;
	public var isPlaying(get, never):Bool;
	public var finishCallback:Void->Void = null;
	var _paused:Bool = false;
	var _started:Bool = false;
	var _shouldLoop:Bool = false;
	var _userScaled:Bool = false;
	#end

	#if (VIDEOS_ALLOWED && (hxvlc || android))
	function applyVideoBitmap(bmd:openfl.display.BitmapData)
	{
		if (bmd == null) return;
		var gfx = flixel.graphics.FlxGraphic.fromBitmapData(bmd, false, null, false);
		if (gfx == null) return;
		this.loadGraphic(gfx);
		if (frameWidth > 0 && frameHeight > 0)
		{
			var cam = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0] : FlxG.camera;
			var cw:Float = (cam != null && cam.width > 0) ? cam.width : FlxG.width;
			var ch:Float = (cam != null && cam.height > 0) ? cam.height : FlxG.height;
			var visW:Float = frameWidth * Math.abs(scale.x);
			var visH:Float = frameHeight * Math.abs(scale.y);
			var nearFull = _userScaled && visW >= cw * 0.88 && visW <= cw * 1.08 && visH >= ch * 0.88 && visH <= ch * 1.08;
			if (!_userScaled || nearFull)
			{
				var sc:Float = nearFull ? Math.max(cw / frameWidth, ch / frameHeight) : Math.min(cw / frameWidth, ch / frameHeight);
				scale.set(sc, sc);
				updateHitbox();
				setPosition((cw - width) * 0.5, (ch - height) * 0.5);
			}
		}
	}
	#end

	public function new(x:Float = 0, y:Float = 0)
	{
		super(x, y);
		makeGraphic(1, 1, 0x00000000);
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		videoSprite = new FlxVideoSprite(x, y);
		videoSprite.antialiasing = backend.ClientPrefs.data != null ? backend.ClientPrefs.data.antialiasing : true;
		videoSprite.scrollFactor.set(0, 0);
		if (videoSprite.bitmap != null)
		{
			videoSprite.bitmap.onFormatSetup.add(function()
			{
				if (videoSprite == null || videoSprite.bitmap == null || videoSprite.bitmap.bitmapData == null)
					return;
				applyVideoBitmap(videoSprite.bitmap.bitmapData);
			});
			videoSprite.bitmap.onEndReached.add(function()
			{
				if (!_shouldLoop)
				{
					_started = false;
					_paused = false;
					visible = false;
					alpha = 0;
					if (videoSprite != null)
						try { videoSprite.stop(); } catch (_:Dynamic) {}
					var cb = finishCallback;
					finishCallback = null;
					if (cb != null)
						try { cb(); } catch (_:Dynamic) {}
					var ps = states.PlayState.instance;
					if (ps != null)
					{
						var foundTag = '';
						if (ps.variables != null)
						{
							for (k => v in ps.variables)
							{
								if (v == this)
								{
									foundTag = k;
									break;
								}
							}
						}
						try { ps.callOnLuas('onVideoFinished', [foundTag]); } catch (_:Dynamic) {}
					}
					kill();
				}
			});
		}
		#end
	}

	public function startVideo(?videoPath:String, ?shouldLoop:Bool = false)
	{
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		if (videoSprite == null || videoPath == null || videoPath.trim().length == 0)
			return;
		_shouldLoop = (shouldLoop == true);
		_userScaled = (Math.abs(scale.x - 1.0) > 0.001 || Math.abs(scale.y - 1.0) > 0.001);
		_paused = false;
		revive();
		visible = true;
		if (alpha <= 0.001) alpha = 1.0;
		var resolved = videoPath.trim();
		if (!sys.FileSystem.exists(resolved))
		{
			var fb = backend.Paths.video(resolved);
			if (fb != null && fb.length > 0) resolved = fb;
		}
		var opts:Array<String> = _shouldLoop ? ['input-repeat=65545'] : null;
		if (videoSprite.load(resolved, opts))
		{
			_started = true;
			videoSprite.play();
		}
		#end
	}

	public function dispatch()
	{
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		if (videoSprite != null)
		{
			try { videoSprite.stop(); } catch (_:Dynamic) {}
		}
		_started = false;
		#end
	}

	#if (VIDEOS_ALLOWED && (hxvlc || android))
	function get_bitmap():Dynamic return videoSprite != null ? videoSprite.bitmap : null;
	function get_isPlaying():Bool return (videoSprite != null && videoSprite.bitmap != null) ? videoSprite.bitmap.isPlaying : false;
	function get_paused():Bool return _paused;
	function set_paused(v:Bool):Bool
	{
		_paused = v;
		if (videoSprite != null)
		{
			try
			{
				if (v) videoSprite.pause();
				else videoSprite.resume();
			}
			catch (_:Dynamic) {}
		}
		return _paused;
	}
	#end

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		if (videoSprite != null)
		{
			videoSprite.update(elapsed);
			if (videoSprite.bitmap != null && _started)
			{
				var gamePaused:Bool = (states.PlayState.instance != null && states.PlayState.instance.paused);
				if (gamePaused && !_paused)
					try { videoSprite.pause(); } catch (_:Dynamic) {}
				else if (!gamePaused && !_paused && !isPlaying)
					try { videoSprite.resume(); } catch (_:Dynamic) {}
			}
		}
		#end
	}

	override public function draw()
	{
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		if (frameWidth <= 1 && videoSprite != null && videoSprite.bitmap != null && videoSprite.bitmap.bitmapData != null)
		{
			applyVideoBitmap(videoSprite.bitmap.bitmapData);
		}
		#end
		super.draw();
	}

	override public function destroy()
	{
		#if (VIDEOS_ALLOWED && (hxvlc || android))
		finishCallback = null;
		if (videoSprite != null)
		{
			try { videoSprite.stop(); } catch (_:Dynamic) {}
			try { videoSprite.destroy(); } catch (_:Dynamic) {}
			videoSprite = null;
		}
		#end
		super.destroy();
	}
}
