package objects;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;

// countdown ring for long rests before the player's next note
class TurnCountdownWidget extends FlxGroup
{
	public static inline final MIN_TRIGGER_MS:Float = 4000.0;
	static inline final HIDE_BEFORE_HIT_MS:Float = 240.0;
	static inline final RING_DISPLAY_SIZE:Int = 82;
	static inline final RING_TEX_SIZE:Int = 164;

	var ringSpr:FlxSprite;
	var secTxt:FlxText;
	var ringShape:Shape;

	var _noteTimes:Array<Float> = [];
	var _nextIdx:Int = 0;
	var _active:Bool = false;
	var _shown:Bool = false;
	var _spanTotalMs:Float = 4000.0;
	var _targetNoteTime:Float = 0.0;
	var _lastFrac:Float = -1.0;
	var _lastSec:Int = -1;
	var _centerX:Float = 640.0;
	var _centerY:Float = 104.0;
	var _fitScale:Float = 1.0;
	var _tweenAlpha:Float = 0.0;
	var _tweenScale:Float = 0.72;
	var _alphaTween:FlxTween = null;

	public function new(cam:FlxCamera)
	{
		super();

		ringShape = new Shape();

		ringSpr = new FlxSprite(0, 0);
		ringSpr.makeGraphic(RING_TEX_SIZE, RING_TEX_SIZE, 0x00000000, true);
		ringSpr.offset.set(0, 0);
		ringSpr.centerOrigin();
		ringSpr.antialiasing = true;
		ringSpr.scrollFactor.set();
		ringSpr.cameras = [cam];
		ringSpr.alpha = 0;
		ringSpr.visible = false;
		add(ringSpr);

		secTxt = new FlxText(0, 0, RING_DISPLAY_SIZE + 18, '', 22);
		secTxt.setFormat(backend.Paths.font('vcr.ttf'), 22, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		secTxt.bold = true;
		secTxt.borderSize = 2.6;
		secTxt.antialiasing = true;
		secTxt.scrollFactor.set();
		secTxt.cameras = [cam];
		secTxt.alpha = 0;
		secTxt.visible = false;
		add(secTxt);

		redrawRing(1.0);
		applyVisualTransform();
	}

	public function setPlayerNoteTimes(times:Array<Float>)
	{
		_noteTimes = [];
		if (times != null)
		{
			for (t in times)
				if (!Math.isNaN(t)) _noteTimes.push(t);
			_noteTimes.sort(function(a:Float, b:Float):Int return a < b ? -1 : (a > b ? 1 : 0));
		}
		_nextIdx = 0;
		_active = false;
		_shown = false;
		_lastFrac = -1.0;
		_lastSec = -1;
		_tweenAlpha = 0.0;
		_tweenScale = 0.72;
		cancelActiveTween();
		if (ringSpr != null) { ringSpr.visible = false; ringSpr.alpha = 0; }
		if (secTxt != null) { secTxt.visible = false; secTxt.alpha = 0; }
	}

	public function setAnchorCenter(cx:Float, cy:Float, maxFitWidth:Float = 0.0)
	{
		_centerX = cx;
		_centerY = cy;
		if (maxFitWidth > 12.0 && maxFitWidth < RING_DISPLAY_SIZE + 10.0)
			_fitScale = FlxMath.bound((maxFitWidth - 8.0) / RING_DISPLAY_SIZE, 0.56, 1.0);
		else
			_fitScale = 1.0;
		applyVisualTransform();
	}

	function cancelActiveTween()
	{
		if (_alphaTween != null)
		{
			try { _alphaTween.cancel(); } catch (_:Dynamic) {}
			_alphaTween = null;
		}
	}

	function tweenShow()
	{
		if (_shown) return;
		_shown = true;
		cancelActiveTween();
		if (ringSpr != null) ringSpr.visible = true;
		if (secTxt != null) secTxt.visible = true;
		_alphaTween = FlxTween.num(_tweenAlpha, 1.0, 0.28, {
			ease: FlxEase.backOut,
			onComplete: function(_) { _alphaTween = null; }
		}, function(v:Float)
		{
			_tweenAlpha = Math.max(0.0, Math.min(1.0, v));
			_tweenScale = FlxMath.lerp(0.76, 1.0, Math.max(0.0, Math.min(1.10, v)));
			applyVisualTransform();
		});
	}

	function tweenHide()
	{
		if (!_shown) return;
		_shown = false;
		cancelActiveTween();
		_alphaTween = FlxTween.num(0.0, 1.0, 0.26, {
			ease: FlxEase.quadOut,
			onComplete: function(_)
			{
				_alphaTween = null;
				_tweenAlpha = 0.0;
				_tweenScale = 0.76;
				if (!_shown)
				{
					if (ringSpr != null) ringSpr.visible = false;
					if (secTxt != null) secTxt.visible = false;
				}
			}
		}, function(p:Float)
		{
			_tweenAlpha = Math.max(0.0, Math.min(1.0, 1.0 - p));
			// small pop before shrinking out
			_tweenScale = (p < 0.25)
				? FlxMath.lerp(1.0, 1.12, p / 0.25)
				: FlxMath.lerp(1.12, 0.72, (p - 0.25) / 0.75);
			applyVisualTransform();
		});
	}

	function applyVisualTransform()
	{
		var effScale:Float = _tweenScale * _fitScale;
		if (ringSpr != null)
		{
			var baseSc = RING_DISPLAY_SIZE / RING_TEX_SIZE;
			ringSpr.offset.set(0, 0);
			ringSpr.origin.set(RING_TEX_SIZE * 0.5, RING_TEX_SIZE * 0.5);
			ringSpr.scale.set(baseSc * effScale, baseSc * effScale);
			ringSpr.setPosition(_centerX - ringSpr.origin.x, _centerY - ringSpr.origin.y);
			ringSpr.alpha = _tweenAlpha;
		}
		if (secTxt != null)
		{
			secTxt.origin.set(secTxt.width * 0.5, secTxt.height * 0.5);
			secTxt.scale.set(effScale, effScale);
			secTxt.setPosition(_centerX - secTxt.width * 0.5, _centerY - secTxt.height * 0.5);
			secTxt.alpha = _tweenAlpha;
		}
	}

	function redrawRing(fraction:Float)
	{
		if (ringSpr == null || ringSpr.pixels == null || ringShape == null) return;
		var f = Math.max(0.0, Math.min(1.0, fraction));
		if (_lastFrac >= 0.0 && Math.abs(f - _lastFrac) < 0.0004) return;
		_lastFrac = f;

		var bmp = ringSpr.pixels;
		bmp.fillRect(bmp.rect, 0x00000000);

		var g = ringShape.graphics;
		g.clear();
		var cx = RING_TEX_SIZE * 0.5;
		var cy = RING_TEX_SIZE * 0.5;
		var radius = RING_TEX_SIZE * 0.36;
		var innerRadius = RING_TEX_SIZE * 0.255;
		var strokeW = 15.0;

		if (f > 0.004)
		{
			var totalRad = Math.PI * 2.0 * f;
			var endRad = -Math.PI * 0.5;
			var startRad:Float = endRad - totalRad;
			var segs = Std.int(Math.max(12, Math.ceil(64 * f)));

			g.lineStyle(0, 0x000000, 0.0);
			g.beginFill(0x0A0E18, 0.48);
			g.drawCircle(cx, cy, radius + strokeW * 0.5 + 8.0);
			g.endFill();

			g.lineStyle(strokeW, 0xFFFFFF, 0.18, false, LineScaleMode.NORMAL, CapsStyle.ROUND);
			g.drawCircle(cx, cy, radius);

			g.lineStyle(4.2, 0xBEDBFF, 0.48, false, LineScaleMode.NORMAL, CapsStyle.ROUND);
			for (q in 0...4)
			{
				var qStart = (q * 90.0 + 11.0) * (Math.PI / 180.0);
				var qSweep = 68.0 * (Math.PI / 180.0);
				var qSegs = 14;
				g.moveTo(cx + Math.cos(qStart) * innerRadius, cy + Math.sin(qStart) * innerRadius);
				for (qi in 1...qSegs + 1)
				{
					var qa:Float = qStart + qSweep * (qi / qSegs);
					g.lineTo(cx + Math.cos(qa) * innerRadius, cy + Math.sin(qa) * innerRadius);
				}
			}

			g.lineStyle(strokeW + 4.0, 0x000000, 0.65, false, LineScaleMode.NORMAL, CapsStyle.ROUND);
			g.moveTo(cx + Math.cos(startRad) * radius, cy + Math.sin(startRad) * radius);
			for (i in 1...segs + 1)
			{
				var a:Float = startRad + totalRad * (i / segs);
				g.lineTo(cx + Math.cos(a) * radius, cy + Math.sin(a) * radius);
			}

			g.lineStyle(strokeW, 0xFFFFFF, 1.0, false, LineScaleMode.NORMAL, CapsStyle.ROUND);
			g.moveTo(cx + Math.cos(startRad) * radius, cy + Math.sin(startRad) * radius);
			for (i in 1...segs + 1)
			{
				var a:Float = startRad + totalRad * (i / segs);
				g.lineTo(cx + Math.cos(a) * radius, cy + Math.sin(a) * radius);
			}
		}

		bmp.draw(ringShape, null, null, null, null, true);
		ringSpr.dirty = true;
	}

	public function updateCountdown(songPosMs:Float, playbackRate:Float = 1.0, songStarted:Bool = true)
	{
		if (_noteTimes == null || _noteTimes.length == 0 || !songStarted)
		{
			if (_shown) tweenHide();
			_active = false;
			return;
		}
		var rate:Float = (playbackRate > 0.05 && !Math.isNaN(playbackRate)) ? playbackRate : 1.0;

		// reset index on song rewind/restart
		if (_nextIdx > 0 && _nextIdx <= _noteTimes.length && _noteTimes[_nextIdx - 1] > songPosMs + 250.0)
		{
			_nextIdx = 0;
			_active = false;
		}

		while (_nextIdx < _noteTimes.length && _noteTimes[_nextIdx] <= songPosMs + HIDE_BEFORE_HIT_MS)
			_nextIdx++;

		if (_nextIdx >= _noteTimes.length)
		{
			if (_shown) tweenHide();
			_active = false;
			return;
		}

		var nextNoteMs:Float = _noteTimes[_nextIdx];
		var remRealMs = (nextNoteMs - songPosMs) / rate;

		if (!_active)
		{
			if (remRealMs >= MIN_TRIGGER_MS)
			{
				_active = true;
				_targetNoteTime = nextNoteMs;
				_spanTotalMs = remRealMs;
				_lastFrac = -1.0;
				_lastSec = -1;
				tweenShow();
			}
		}
		else
		{
			if (nextNoteMs != _targetNoteTime || remRealMs <= HIDE_BEFORE_HIT_MS)
			{
				_active = false;
				tweenHide();
				return;
			}
		}

		if (_active)
		{
			var frac:Float = (_spanTotalMs > 1.0) ? (remRealMs / _spanTotalMs) : 0.0;
			redrawRing(frac);
			var secInt = Std.int(Math.max(1, Math.ceil(remRealMs / 1000.0)));
			if (secInt != _lastSec)
			{
				_lastSec = secInt;
				if (secTxt != null)
				{
					secTxt.text = Std.string(secInt);
					applyVisualTransform();
				}
			}
		}
	}

	override public function destroy()
	{
		cancelActiveTween();
		ringShape = null;
		super.destroy();
	}
}
