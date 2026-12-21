package online;

import backend.ClientPrefs;
import backend.Paths;
import flixel.FlxG;
import openfl.Lib;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

using StringTools;

class OnlineGlobalBanner
{
	static var _layer:Sprite = null;
	static var _queue:Array<{msg:String, urgent:Bool}> = [];
	static var _active:Bool = false;
	static var _timer:Float = 0.0;
	static var _holdSec:Float = 6.5;
	static var _bannerH:Float = 64.0;
	static var _lastTime:Float = 0.0;
	static var _listening:Bool = false;

	static inline final SLIDE_IN_SEC:Float = 0.28;
	static inline final SLIDE_OUT_SEC:Float = 0.24;

	public static function show(message:String, urgent:Bool = false)
	{
		if (message == null) return;
		var clean = message.trim();
		if (clean.length == 0) return;
		if (clean.length > 220) clean = clean.substr(0, 217) + '...';
		while (_queue.length >= 12)
		{
			var dropIdx = 0;
			for (i in 0..._queue.length)
			{
				if (!_queue[i].urgent) { dropIdx = i; break; }
			}
			_queue.splice(dropIdx, 1);
		}
		_queue.push({msg: clean, urgent: urgent});
		ensureLoop();
		if (!_active) popNext();
	}

	static function ensureLoop()
	{
		if (_listening) return;
		var st = Lib.current != null ? Lib.current.stage : null;
		if (st == null) return;
		_listening = true;
		_lastTime = haxe.Timer.stamp();
		st.addEventListener(Event.ENTER_FRAME, onEnterFrame);
	}

	static function popNext()
	{
		clearLayer();
		if (_queue.length == 0)
		{
			_active = false;
			return;
		}
		var st = Lib.current != null ? Lib.current.stage : null;
		if (st == null)
		{
			_active = false;
			return;
		}
		var item = _queue.shift();
		buildBanner(st, item.msg, item.urgent);
		_active = true;
		_timer = 0.0;
		_holdSec = Math.max(5.5, Math.min(10.5, 4.5 + item.msg.length * 0.04));
		try
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), item.urgent ? 0.65 : 0.45);
		}
		catch (_:Dynamic) {}
	}

	static function buildBanner(st:openfl.display.Stage, msg:String, urgent:Bool)
	{
		var sw = Math.max(640.0, st.stageWidth);
		var sh = Math.max(360.0, st.stageHeight);
		var uiScale = Math.max(0.75, Math.min(1.65, Math.min(sw / 1280.0, sh / 720.0)));

		var maxCardW = Math.min(sw - 32.0 * uiScale, 760.0 * uiScale);
		var padX = 22.0 * uiScale;
		var padY = 13.0 * uiScale;

		// use 24-bit RGB hex (0xRRGGBB) - OpenFL Graphics.lineStyle does not mask alpha bits
		var bgCol:Int = urgent ? 0x7A1222 : (OnlineUiKit.BG_PANEL_SOLID & 0xFFFFFF);
		var rimCol:Int = urgent ? 0xFF3B52 : (OnlineUiKit.BORDER_STRONG & 0xFFFFFF);
		var textCol:Int = urgent ? 0xFFFFFF : (OnlineUiKit.TXT_PRIMARY & 0xFFFFFF);

		var msgTf = new TextField();
		msgTf.selectable = false;
		msgTf.mouseEnabled = false;
		msgTf.multiline = true;
		msgTf.wordWrap = true;
		msgTf.width = Math.max(200.0 * uiScale, maxCardW - padX * 2.0);
		var msgFmt = new TextFormat('_sans', Std.int(Math.round(15 * uiScale)), textCol, true);
		msgFmt.align = TextFormatAlign.CENTER;
		msgTf.defaultTextFormat = msgFmt;
		msgTf.text = msg;
		msgTf.height = msgTf.textHeight + 6.0 * uiScale;

		var contentW = Math.min(msgTf.width, msgTf.textWidth + 14.0 * uiScale);
		var cardW = Math.min(maxCardW, Math.max(260.0 * uiScale, padX * 2.0 + contentW));
		var cardH = Math.max(46.0 * uiScale, msgTf.textHeight + padY * 2.0 + 4.0 * uiScale);
		_bannerH = cardH + 22.0 * uiScale;

		_layer = new Sprite();
		_layer.mouseEnabled = false;
		_layer.mouseChildren = false;

		var g = _layer.graphics;
		g.beginFill(0x05070E, 0.55);
		g.drawRoundRect(0, 4.0 * uiScale, cardW, cardH, 16.0 * uiScale, 16.0 * uiScale);
		g.endFill();

		g.lineStyle((urgent ? 2.6 : 2.4) * uiScale, rimCol, urgent ? 0.98 : 0.92);
		g.beginFill(bgCol, urgent ? 0.96 : 0.95);
		g.drawRoundRect(0, 0, cardW, cardH, 16.0 * uiScale, 16.0 * uiScale);
		g.endFill();

		msgTf.width = cardW - padX * 2.0;
		msgTf.x = padX;
		msgTf.y = (cardH - msgTf.textHeight) * 0.5 - 2.0;
		_layer.addChild(msgTf);

		_layer.x = Math.floor((sw - cardW) * 0.5);
		_layer.y = -_bannerH;
		st.addChild(_layer);
	}

	static function clearLayer()
	{
		if (_layer != null)
		{
			if (_layer.parent != null)
			{
				try _layer.parent.removeChild(_layer) catch (_:Dynamic) {}
			}
			_layer = null;
		}
	}

	static function onEnterFrame(_:Event)
	{
		var now:Float = haxe.Timer.stamp();
		var dt:Float = now - _lastTime;
		_lastTime = now;
		if (dt < 0.0 || dt > 0.25) dt = 0.016;

		if (!_active || _layer == null)
		{
			if (_queue.length > 0) popNext();
			return;
		}

		// keep layer on top of all display objects (even after state switches)
		var st = Lib.current != null ? Lib.current.stage : null;
		if (st != null && _layer.parent == st && st.getChildIndex(_layer) != st.numChildren - 1)
		{
			try st.setChildIndex(_layer, st.numChildren - 1) catch (_:Dynamic) {}
		}

		_timer += dt;
		var targetY:Float = (st != null ? Math.max(12.0, st.stageHeight * 0.022) : 16.0);
		var totalDur:Float = SLIDE_IN_SEC + _holdSec + SLIDE_OUT_SEC;

		if (ClientPrefs.data != null && ClientPrefs.data.reduceMotion)
		{
			_layer.y = targetY;
			_layer.alpha = 1.0;
		}
		else if (_timer < SLIDE_IN_SEC)
		{
			var t = _timer / SLIDE_IN_SEC;
			var ease = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t);
			_layer.y = -_bannerH + (_bannerH + targetY) * ease;
			_layer.alpha = Math.min(1.0, t * 1.4);
		}
		else if (_timer < SLIDE_IN_SEC + _holdSec)
		{
			_layer.y = targetY;
			_layer.alpha = 1.0;
		}
		else if (_timer < totalDur)
		{
			var t = (_timer - (SLIDE_IN_SEC + _holdSec)) / SLIDE_OUT_SEC;
			var ease:Float = t * t;
			_layer.y = targetY - (_bannerH + targetY) * ease;
			_layer.alpha = Math.max(0.0, 1.0 - t);
		}

		if (_timer >= totalDur)
		{
			popNext();
		}
	}
}
