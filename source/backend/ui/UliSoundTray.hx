package backend.ui;

#if FLX_SOUND_SYSTEM
import flixel.FlxG;
import flixel.math.FlxMath;
import flixel.system.ui.FlxSoundTray;
import openfl.Assets;
import openfl.display.Bitmap;
import openfl.display.BitmapData;

class UliSoundTray extends FlxSoundTray
{
	static inline final GRAPHIC_SCALE:Float = 0.30;

	var _lerpYPos:Float = 0;
	var _alphaTarget:Float = 0;
	static var _traySounds:Map<String, openfl.media.Sound> = new Map();

	static function loadTraySound(name:String):openfl.media.Sound
	{
		if (_traySounds.exists(name))
			return _traySounds.get(name);
		var snd:openfl.media.Sound = null;
		var diskPath = 'assets/shared/sounds/soundtray/$name.ogg';
		if (Assets.exists(diskPath, SOUND))
			snd = Assets.getSound(diskPath);
		#if sys
		if (snd == null && sys.FileSystem.exists(diskPath))
			try { snd = openfl.media.Sound.fromFile(diskPath); } catch (_:Dynamic) {}
		#end
		if (snd == null)
			snd = Paths.sound('soundtray/$name');
		if (snd != null)
			_traySounds.set(name, snd);
		return snd;
	}

	static function loadTrayBitmap(name:String):BitmapData
	{
		var path = 'assets/shared/images/soundtray/$name.png';
		if (Assets.exists(path, IMAGE))
			return Assets.getBitmapData(path);
		var p2 = Paths.getPath('images/soundtray/$name.png', IMAGE);
		if (Assets.exists(p2, IMAGE))
			return Assets.getBitmapData(p2);
		#if sys
		if (sys.FileSystem.exists(path))
			return BitmapData.fromFile(path);
		#end
		var gr = Paths.image('soundtray/$name');
		return gr != null ? gr.bitmap : null;
	}

	static inline function smoothLerpPrecision(base:Float, target:Float, deltaTime:Float, duration:Float, precision:Float = 0.01):Float
	{
		if (deltaTime == 0 || base == target) return base == target ? target : base;
		return FlxMath.lerp(target, base, Math.pow(precision, deltaTime / duration));
	}

	@:keep
	public function new()
	{
		super();
		removeChildren();

		var bgBmp = loadTrayBitmap('volumebox');
		if (bgBmp != null)
		{
			var bg = new Bitmap(bgBmp);
			bg.scaleX = GRAPHIC_SCALE;
			bg.scaleY = GRAPHIC_SCALE;
			bg.smoothing = true;
			addChild(bg);
			_width = Std.int(Math.round(bg.width));
		}

		var backingBmp = loadTrayBitmap('bars_10');
		if (backingBmp != null)
		{
			var backingBar = new Bitmap(backingBmp);
			backingBar.x = 9;
			backingBar.y = 5;
			backingBar.scaleX = GRAPHIC_SCALE;
			backingBar.scaleY = GRAPHIC_SCALE;
			backingBar.smoothing = true;
			backingBar.alpha = 0.4;
			addChild(backingBar);
		}

		_bars = [];
		for (i in 1...11)
		{
			var barBmp = loadTrayBitmap('bars_' + i);
			if (barBmp != null)
			{
				var bar = new Bitmap(barBmp);
				bar.x = 9;
				bar.y = 5;
				bar.scaleX = GRAPHIC_SCALE;
				bar.scaleY = GRAPHIC_SCALE;
				bar.smoothing = true;
				addChild(bar);
				_bars.push(bar);
			}
		}

		screenCenter();
		y = -height - 10;
		_lerpYPos = -height - 10;
		alpha = 0;
		_alphaTarget = 0;
		visible = false;
	}

	override public function update(MS:Float)
	{
		var elapsed = Math.min(MS / 1000.0, 0.1);
		var hasVolume = (!FlxG.sound.muted && FlxG.sound.volume > 0.001);

		if (hasVolume)
		{
			if (_timer > 0)
			{
				_timer -= elapsed;
				if (_timer <= 0)
				{
					_lerpYPos = -height - 10;
					_alphaTarget = 0;
				}
			}
			else if (y <= -height)
			{
				visible = false;
				active = false;
			}
		}
		else if (!visible)
		{
			showTray();
		}

		y = smoothLerpPrecision(y, _lerpYPos, elapsed, 0.768);
		alpha = smoothLerpPrecision(alpha, _alphaTarget, elapsed, 0.307);
		screenCenter();
	}

	override public function show(up:Bool = false)
	{
		showTray();

		if (!silent && !FlxG.sound.muted)
		{
			var sName = (FlxG.sound.volume >= 0.99) ? 'VolMAX' : (up ? 'Volup' : 'Voldown');
			var snd = loadTraySound(sName);
			if (snd != null) FlxG.sound.play(snd);
		}

		#if FLX_SAVE
		if (FlxG.save.isBound)
		{
			FlxG.save.data.mute = FlxG.sound.muted;
			FlxG.save.data.volume = FlxG.sound.volume;
			FlxG.save.flush();
		}
		#end
	}

	function showTray()
	{
		_timer = 1.0;
		_lerpYPos = 10;
		visible = true;
		active = true;
		_alphaTarget = 1.0;
		updateBars();
	}

	function updateBars()
	{
		var globalVolume:Int = (FlxG.sound.muted || FlxG.sound.volume <= 0.001)
			? 0
			: Std.int(Math.min(_bars.length, Math.max(0, Math.round(FlxG.sound.volume * 10))));
		for (i in 0..._bars.length)
			_bars[i].visible = (i < globalVolume);
	}
}
#end
