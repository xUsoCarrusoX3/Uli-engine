package backend.ui;

import flixel.FlxG;
import flixel.FlxState;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Tile;
import openfl.display.Tilemap;
import openfl.display.Tileset;
import openfl.events.Event;
import openfl.geom.Matrix;
import openfl.geom.Rectangle;

private class SnowParticle
{
	public var tile:Tile;
	public var shadow:Tile;
	public var x:Float;
	public var y:Float;
	public var size:Float;
	public var speedY:Float;
	public var driftX:Float;
	public var swayAmp:Float;
	public var swayFreq:Float;
	public var swayPhase:Float;
	public var rotSpeed:Float;
	public var baseAlpha:Float;
	public var twinkleAmp:Float;
	public var twinkleFreq:Float;
	public var twinklePhase:Float;
	public var shadowMul:Float;
	public var warmAlphaBoost:Float;
	public var margin:Float;

	public function new() {}
}

class MenuSnowOverlay extends Sprite
{
	static inline final CELL:Int = 128;
	static inline final ATLAS_COLS:Int = 4;
	static inline final ATLAS_ROWS:Int = 2;

	// atlas tile IDs
	static inline final ID_DOT:Int = 0;      // bright pure-white pearl dot + cyan bloom
	static inline final ID_BOKEH:Int = 1;    // soft far bokeh depth orb
	static inline final ID_GLINT:Int = 2;    // delicate 4-point diamond sparkle
	static inline final ID_ROSETTE:Int = 3;  // dainty 6-arm snow star
	static inline final ID_PLATE:Int = 4;    // translucent hex star plate
	static inline final ID_DENDRITE:Int = 5; // branching fern crystal
	static inline final ID_SHADOW:Int = 6;

	var _mistBmp:Bitmap;
	var _tilemap:Tilemap;
	var _tileset:Tileset;
	var _atlas:BitmapData;
	var _particles:Array<SnowParticle> = [];
	var _shadows:Array<Tile> = [];

	var _w:Int = 1280;
	var _h:Int = 720;
	var _time:Float = 0;
	var _lastStamp:Float = 0;

	var _lastState:FlxState = null;
	var _lastSubState:flixel.FlxSubState = null;
	var _showSnow:Bool = false;
	var _isWarmMenu:Bool = false;

	public static inline function isSeasonActive():Bool
	{
		return Date.now().getMonth() == 11; // december 1-31 only; automatically off after dec 31
	}

	public function new()
	{
		super();
		mouseEnabled = false;
		mouseChildren = false;
		visible = false;

		if (!isSeasonActive())
			return;

		_w = (openfl.Lib.current != null && openfl.Lib.current.stage != null && openfl.Lib.current.stage.stageWidth > 0)
			? openfl.Lib.current.stage.stageWidth : 1280;
		_h = (openfl.Lib.current != null && openfl.Lib.current.stage != null && openfl.Lib.current.stage.stageHeight > 0)
			? openfl.Lib.current.stage.stageHeight : 720;

		// top mist overlay
		var mistData = new BitmapData(1, 32, true, 0);
		for (y in 0...32)
		{
			var t = 1.0 - (y / 31.0);
			var a = Std.int(Math.pow(t, 2.4) * 20.0);
			mistData.setPixel32(0, y, (a << 24) | 0xC0E8FF);
		}
		_mistBmp = new Bitmap(mistData, openfl.display.PixelSnapping.NEVER, true);
		_mistBmp.width = _w;
		_mistBmp.height = Math.max(1, _h * 0.18);
		addChild(_mistBmp);

		_atlas = buildProceduralAtlas();
		var rects:Array<Rectangle> = [];
		for (i in 0...7)
		{
			var col:Int = i % ATLAS_COLS;
			var row = Std.int(i / ATLAS_COLS);
			rects.push(new Rectangle(col * CELL, row * CELL, CELL, CELL));
		}
		_tileset = new Tileset(_atlas, rects);

		_tilemap = new Tilemap(_w, _h, _tileset, true);
		_tilemap.tileAlphaEnabled = true;
		_tilemap.tileBlendModeEnabled = false;
		_tilemap.tileColorTransformEnabled = false;
		addChild(_tilemap);

		buildPool();
		_lastStamp = haxe.Timer.stamp();
		visible = false;

		addEventListener(Event.ENTER_FRAME, onEnterFrame);
	}

	function buildPool()
	{
		var density:Float = #if mobile 0.65 #else 1.0 #end;
		var nDust = Std.int(Math.round(95 * density));
		var nBokeh = Std.int(Math.round(42 * density));
		var nDots = Std.int(Math.round(46 * density));
		var nGlints = Std.int(Math.round(26 * density));
		var nCrystals = Std.int(Math.round(12 * density));

		// pre-create shadow layer first so shadows always draw BEHIND bright white flakes
		inline function allocShadow(p:SnowParticle, mul:Float)
		{
			if (mul <= 0) return;
			var sh = new Tile(ID_SHADOW, p.x + 1, p.y + 2, 1, 1, 0, CELL * 0.5, CELL * 0.5);
			sh.visible = false;
			sh.alpha = 0;
			p.shadow = sh;
			p.shadowMul = mul;
			_shadows.push(sh);
			_tilemap.addTile(sh);
		}

		var created:Array<SnowParticle> = [];

		// layer 1: tiny delicate sparkling white pinpoint dust
		for (_ in 0...nDust)
		{
			var p = new SnowParticle();
			p.size = rand(5, 10);
			p.x = rand(0, _w);
			p.y = rand(0, _h);
			p.speedY = rand(18, 34);
			p.driftX = rand(-6, 4);
			p.swayAmp = rand(6, 14);
			p.swayFreq = rand(0.45, 0.95);
			p.swayPhase = rand(0, Math.PI * 2);
			p.rotSpeed = 0;
			p.baseAlpha = rand(0.55, 0.90);
			p.warmAlphaBoost = 0.12;
			p.twinkleAmp = rand(0.14, 0.30);
			p.twinkleFreq = rand(1.4, 3.2);
			p.twinklePhase = rand(0, Math.PI * 2);
			p.margin = p.size * 0.7;
			p.tile = new Tile(ID_DOT, p.x, p.y, p.size / CELL, p.size / CELL, 0, CELL * 0.5, CELL * 0.5);
			if (p.size > 7.5) allocShadow(p, 0.24);
			created.push(p);
		}

		// layer 2: soft far bokeh depth orbs
		for (_ in 0...nBokeh)
		{
			var p = new SnowParticle();
			p.size = rand(10, 18);
			p.x = rand(-8, _w + 8);
			p.y = rand(-8, _h + 8);
			p.speedY = rand(12, 24);
			p.driftX = rand(-4, 4);
			p.swayAmp = rand(8, 18);
			p.swayFreq = rand(0.30, 0.65);
			p.swayPhase = rand(0, Math.PI * 2);
			p.rotSpeed = 0;
			p.baseAlpha = rand(0.20, 0.38);
			p.warmAlphaBoost = 0.12;
			p.twinkleAmp = rand(0.03, 0.07);
			p.twinkleFreq = rand(0.6, 1.3);
			p.twinklePhase = rand(0, Math.PI * 2);
			p.margin = p.size;
			p.tile = new Tile(ID_BOKEH, p.x, p.y, p.size / CELL, p.size / CELL, 0, CELL * 0.5, CELL * 0.5);
			created.push(p);
		}

		// layer 3: hero radiant glowing white pearl dots ("puntos blancos brillantes")
		for (_ in 0...nDots)
		{
			var p = new SnowParticle();
			p.size = rand(11, 20);
			p.x = rand(0, _w);
			p.y = rand(0, _h);
			p.speedY = rand(28, 52);
			p.driftX = rand(-10, -2);
			p.swayAmp = rand(10, 22);
			p.swayFreq = rand(0.50, 1.10);
			p.swayPhase = rand(0, Math.PI * 2);
			p.rotSpeed = 0;
			p.baseAlpha = rand(0.74, 0.98);
			p.warmAlphaBoost = 0.06;
			p.twinkleAmp = rand(0.10, 0.24);
			p.twinkleFreq = rand(1.6, 3.6);
			p.twinklePhase = rand(0, Math.PI * 2);
			p.margin = p.size;
			p.tile = new Tile(ID_DOT, p.x, p.y, p.size / CELL, p.size / CELL, 0, CELL * 0.5, CELL * 0.5);
			allocShadow(p, 0.30);
			created.push(p);
		}

		// layer 4: delicate 4-point diamond glints / winter sparkles
		for (_ in 0...nGlints)
		{
			var p = new SnowParticle();
			p.size = rand(14, 26);
			p.x = rand(0, _w);
			p.y = rand(0, _h);
			p.speedY = rand(22, 42);
			p.driftX = rand(-8, -1);
			p.swayAmp = rand(8, 18);
			p.swayFreq = rand(0.45, 0.90);
			p.swayPhase = rand(0, Math.PI * 2);
			p.rotSpeed = rand(-8, 8);
			p.baseAlpha = rand(0.62, 0.94);
			p.warmAlphaBoost = 0.08;
			p.twinkleAmp = rand(0.22, 0.42);
			p.twinkleFreq = rand(1.8, 3.8);
			p.twinklePhase = rand(0, Math.PI * 2);
			p.margin = p.size;
			p.tile = new Tile(ID_GLINT, p.x, p.y, p.size / CELL, p.size / CELL, rand(-12, 12), CELL * 0.5, CELL * 0.5);
			allocShadow(p, 0.24);
			created.push(p);
		}

		// layer 5: select 6-point ice crystals (subtle, graceful rotation)
		for (i in 0...nCrystals)
		{
			var id:Int = switch (i % 3) {
				case 0: ID_DENDRITE;
				case 1: ID_PLATE;
				default: ID_ROSETTE;
			};
			var p = new SnowParticle();
			p.size = (id == ID_ROSETTE) ? rand(22, 34) : rand(26, 44);
			p.x = rand(0, _w);
			p.y = rand(0, _h);
			p.speedY = rand(36, 62);
			p.driftX = rand(-14, -4);
			p.swayAmp = rand(12, 26);
			p.swayFreq = rand(0.40, 0.85);
			p.swayPhase = rand(0, Math.PI * 2);
			p.rotSpeed = (Math.random() < 0.5 ? -1 : 1) * rand(8, 22);
			p.baseAlpha = rand(0.62, 0.88);
			p.warmAlphaBoost = 0.10;
			p.twinkleAmp = rand(0.05, 0.12);
			p.twinkleFreq = rand(0.9, 1.8);
			p.twinklePhase = rand(0, Math.PI * 2);
			p.margin = p.size * 1.1;
			p.tile = new Tile(id, p.x, p.y, p.size / CELL, p.size / CELL, rand(0, 360), CELL * 0.5, CELL * 0.5);
			allocShadow(p, 0.26);
			created.push(p);
		}

		// append foreground flake tiles after shadows so draw order stays clean
		for (p in created)
		{
			_particles.push(p);
			_tilemap.addTile(p.tile);
		}
	}

	function evaluateState(st:FlxState, sub:flixel.FlxSubState)
	{
		if (st == null)
		{
			_showSnow = false;
			_isWarmMenu = false;
			return;
		}
		if (Std.isOfType(st, states.PlayState))
		{
			var paused = false;
			var s:flixel.FlxSubState = sub;
			while (s != null)
			{
				if (Std.isOfType(s, substates.PauseSubState))
				{
					paused = true;
					break;
				}
				s = s.subState;
			}
			_showSnow = paused;
			_isWarmMenu = false;
			return;
		}
		if (sub != null && Std.isOfType(sub, online.substates.OnlineConfirmSubState))
		{
			_showSnow = false;
			_isWarmMenu = false;
			return;
		}
		if (Std.isOfType(st, states.LoadingState)
			|| Std.isOfType(st, states.FlashingState)
			|| Std.isOfType(st, options.NoteOffsetState))
		{
			_showSnow = false;
			_isWarmMenu = false;
			return;
		}
		var clsName:String = Type.getClassName(Type.getClass(st));
		if (clsName != null && StringTools.startsWith(clsName, 'states.editors.') && clsName != 'states.editors.MasterEditorMenu')
		{
			_showSnow = false;
			_isWarmMenu = false;
			return;
		}
		_showSnow = true;
		_isWarmMenu = Std.isOfType(st, states.MainMenuState);
	}

	function onEnterFrame(_:Event)
	{
		var now:Float = haxe.Timer.stamp();
		var dt:Float = now - _lastStamp;
		_lastStamp = now;
		if (dt < 0) dt = 0;
		else if (dt > 0.05) dt = 0.05;

		var curState:FlxState = null;
		try { curState = FlxG.state; } catch (_:Dynamic) { return; }
		var curSub:flixel.FlxSubState = (curState != null) ? curState.subState : null;
		if (curState != _lastState || curSub != _lastSubState)
		{
			_lastState = curState;
			_lastSubState = curSub;
			evaluateState(curState, curSub);
			for (sh in _shadows) sh.visible = _showSnow && _isWarmMenu;
		}

		if (!_showSnow)
		{
			if (visible) visible = false;
			return;
		}
		if (!visible) visible = true;

		// dynamic resize support (never pins snow to small-window bounds)
		var st = stage;
		if (st != null && st.stageWidth > 0 && st.stageHeight > 0)
		{
			var nw:Int = st.stageWidth;
			var nh:Int = st.stageHeight;
			if (nw != _w || nh != _h)
			{
				var rx = nw / Math.max(1, _w);
				var ry = nh / Math.max(1, _h);
				_w = nw;
				_h = nh;
				_tilemap.width = _w;
				_tilemap.height = _h;
				_mistBmp.width = _w;
				_mistBmp.height = Math.max(1, _h * 0.18);
				for (p in _particles)
				{
					p.x *= rx;
					p.y *= ry;
				}
			}
		}

		_time += dt;
		var warm:Bool = _isWarmMenu;
		var wF:Float = _w;
		var hF:Float = _h;

		for (p in _particles)
		{
			p.y += p.speedY * dt;
			p.x += p.driftX * dt;

			var m:Float = p.margin;
			if (p.y > hF + m)
			{
				p.y = -m - Math.random() * 18;
				p.x = Math.random() * (wF + 60) - 30;
			}
			if (p.x < -m - 20)
				p.x = wF + m;
			else if (p.x > wF + m + 20)
				p.x = -m;

			var drawX:Float = p.x + Math.sin(_time * p.swayFreq + p.swayPhase) * p.swayAmp;
			var tw = Math.sin(_time * p.twinkleFreq + p.twinklePhase);
			var alpha:Float = p.baseAlpha + (warm ? p.warmAlphaBoost : 0.0) + tw * p.twinkleAmp;
			if (alpha < 0.08) alpha = 0.08;
			else if (alpha > 1.0) alpha = 1.0;

			var tile = p.tile;
			tile.x = drawX;
			tile.y = p.y;
			tile.alpha = alpha;
			if (p.rotSpeed != 0)
				tile.rotation += p.rotSpeed * dt;

			if (warm && p.shadow != null)
			{
				var sh = p.shadow;
				sh.x = drawX + 1.5;
				sh.y = p.y + 2.5;
				sh.alpha = alpha * p.shadowMul;
				var ss = (p.size * 1.18) / CELL;
				sh.scaleX = ss;
				sh.scaleY = ss;
			}
		}
	}

	static inline function rand(a:Float, b:Float):Float
		return a + Math.random() * (b - a);

	// procedural 512x256 cold crystal atlas (0 external asset dependencies)
	static function buildProceduralAtlas():BitmapData
	{
		var bmp = new BitmapData(CELL * ATLAS_COLS, CELL * ATLAS_ROWS, true, 0);
		stampRadialSlot(bmp, ID_DOT, 0);
		stampRadialSlot(bmp, ID_BOKEH, 1);
		stampGlintSlot(bmp, ID_GLINT);
		stampRosetteSlot(bmp, ID_ROSETTE);
		stampPlateSlot(bmp, ID_PLATE);
		stampDendriteSlot(bmp, ID_DENDRITE);
		stampRadialSlot(bmp, ID_SHADOW, 2);
		return bmp;
	}

	static function stampRadialSlot(atlas:BitmapData, slot:Int, mode:Int)
	{
		var col:Int = slot % ATLAS_COLS;
		var row = Std.int(slot / ATLAS_COLS);
		var ox:Int = col * CELL;
		var oy:Int = row * CELL;
		var c = (CELL - 1) * 0.5;
		var maxR = CELL * 0.44;
		atlas.lock();
		for (y in 0...CELL)
		{
			var dy:Float = y - c;
			for (x in 0...CELL)
			{
				var dx:Float = x - c;
				var r = Math.sqrt(dx * dx + dy * dy) / maxR;
				if (r >= 1.0) continue;

				var a:Float;
				var rc:Int;
				var gc:Int;
				var bc:Int;
				if (mode == 0)
				{
					// bright pure-white pearl dot + icy bloom halo
					var core:Float = (r < 0.30) ? Math.pow(1.0 - r / 0.30, 1.25) : 0.0;
					var mid:Float = (r < 0.58) ? Math.pow(1.0 - r / 0.58, 2.0) * 0.72 : 0.0;
					var halo = Math.pow(1.0 - r, 2.6) * 0.42;
					a = core + mid + halo;
					if (a > 1.0) a = 1.0;
					var mix:Float = (r > 0.18) ? Math.min(1.0, (r - 0.18) / 0.82) : 0.0;
					rc = Std.int(255 * (1.0 - mix) + 206 * mix);
					gc = Std.int(255 * (1.0 - mix) + 238 * mix);
					bc = 255;
				}
				else if (mode == 1)
				{
					// soft far bokeh orb with delicate icy rim
					var base = Math.pow(1.0 - r * r, 1.85) * 0.82;
					var ringD = (r - 0.58) / 0.22;
					var ring = Math.exp(-(ringD * ringD)) * 0.22;
					a = Math.min(1.0, base + ring);
					rc = 226;
					gc = 246;
					bc = 255;
				}
				else
				{
					a = Math.pow(1.0 - r, 1.9);
					rc = 48;
					gc = 86;
					bc = 132;
				}
				var ai = Std.int(a * 255);
				if (ai > 0)
					atlas.setPixel32(ox + x, oy + y, (ai << 24) | (rc << 16) | (gc << 8) | bc);
			}
		}
		atlas.unlock();
	}

	static function drawShapeToSlot(atlas:BitmapData, slot:Int, sh:Shape)
	{
		var col:Int = slot % ATLAS_COLS;
		var row = Std.int(slot / ATLAS_COLS);
		var m = new Matrix();
		m.translate(col * CELL, row * CELL);
		atlas.draw(sh, m, null, null, null, true);
	}

	static function stampGlintSlot(atlas:BitmapData, slot:Int)
	{
		var sh = new Shape();
		var g = sh.graphics;
		var c = CELL * 0.5;

		// soft icy bloom rings behind diamond sparkle
		g.beginFill(0x94E0FF, 0.14);
		g.drawCircle(c, c, CELL * 0.28);
		g.endFill();
		g.beginFill(0xC8EEFF, 0.24);
		g.drawCircle(c, c, CELL * 0.16);
		g.endFill();

		// delicate diagonal cross
		var rd = CELL * 0.13;
		g.lineStyle(2.0, 0xE6F6FF, 0.85);
		g.moveTo(c - rd, c - rd); g.lineTo(c + rd, c + rd);
		g.moveTo(c + rd, c - rd); g.lineTo(c - rd, c + rd);

		// 4-point star
		var rLong = CELL * 0.40;
		var rW = CELL * 0.055;
		g.lineStyle();
		g.beginFill(0xFFFFFF, 1.0);
		g.moveTo(c, c - rLong);
		g.lineTo(c + rW, c - rW);
		g.lineTo(c + rLong, c);
		g.lineTo(c + rW, c + rW);
		g.lineTo(c, c + rLong);
		g.lineTo(c - rW, c + rW);
		g.lineTo(c - rLong, c);
		g.lineTo(c - rW, c - rW);
		g.endFill();

		drawShapeToSlot(atlas, slot, sh);
	}

	static function stampRosetteSlot(atlas:BitmapData, slot:Int)
	{
		var sh = new Shape();
		var g = sh.graphics;
		var c = CELL * 0.5;
		var r = CELL * 0.36;

		g.lineStyle(7.0, 0x8CD6FF, 0.20);
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3;
			g.moveTo(c, c);
			g.lineTo(c + Math.cos(ang) * r, c + Math.sin(ang) * r);
		}

		// white 6-arm snow star
		g.lineStyle(3.0, 0xF5FCFF, 1.0);
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3;
			var ca = Math.cos(ang);
			var sa = Math.sin(ang);
			g.moveTo(c, c);
			g.lineTo(c + ca * r, c + sa * r);
			var bx = c + ca * r * 0.55;
			var by = c + sa * r * 0.55;
			for (side in [-1.0, 1.0])
			{
				var a2 = ang + side * Math.PI / 3;
				g.moveTo(bx, by);
				g.lineTo(bx + Math.cos(a2) * r * 0.29, by + Math.sin(a2) * r * 0.29);
			}
		}
		drawShapeToSlot(atlas, slot, sh);
	}

	static function stampPlateSlot(atlas:BitmapData, slot:Int)
	{
		var sh = new Shape();
		var g = sh.graphics;
		var c = CELL * 0.5;
		var r = CELL * 0.37;

		// translucent frosted hex core
		g.beginFill(0xD2F0FF, 0.42);
		g.lineStyle(2.5, 0xF2FBFF, 0.96);
		for (i in 0...6)
		{
			var a = i * Math.PI / 3 - Math.PI / 6;
			var px = c + Math.cos(a) * r * 0.36;
			var py = c + Math.sin(a) * r * 0.36;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		g.lineTo(c + Math.cos(-Math.PI / 6) * r * 0.36, c + Math.sin(-Math.PI / 6) * r * 0.36);
		g.endFill();

		// glow behind main spires
		g.lineStyle(6.5, 0x78CEFF, 0.22);
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3 - Math.PI / 2;
			g.moveTo(c, c);
			g.lineTo(c + Math.cos(ang) * r * 0.96, c + Math.sin(ang) * r * 0.96);
		}

		// spires + v crown forks + intermediate rays
		g.lineStyle(2.6, 0xF4FCFF, 1.0);
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3 - Math.PI / 2;
			var ca = Math.cos(ang);
			var sa = Math.sin(ang);
			g.moveTo(c, c);
			g.lineTo(c + ca * r * 0.96, c + sa * r * 0.96);
			var fx = c + ca * r * 0.68;
			var fy = c + sa * r * 0.68;
			for (side in [-1.0, 1.0])
			{
				var af = ang + side * 0.95;
				g.moveTo(fx, fy);
				g.lineTo(fx + Math.cos(af) * r * 0.26, fy + Math.sin(af) * r * 0.26);
			}
			var ang2 = ang + Math.PI / 6;
			g.lineStyle(1.8, 0xDCF4FF, 0.92);
			g.moveTo(c, c);
			g.lineTo(c + Math.cos(ang2) * r * 0.56, c + Math.sin(ang2) * r * 0.56);
			g.lineStyle(2.6, 0xF4FCFF, 1.0);
		}
		drawShapeToSlot(atlas, slot, sh);
	}

	static function stampDendriteSlot(atlas:BitmapData, slot:Int)
	{
		var sh = new Shape();
		var g = sh.graphics;
		var c = CELL * 0.5;
		var r = CELL * 0.39;

		g.lineStyle(7.0, 0x82D4FF, 0.20);
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3 - Math.PI / 2;
			g.moveTo(c, c);
			g.lineTo(c + Math.cos(ang) * r, c + Math.sin(ang) * r);
		}

		g.lineStyle(2.2, 0xF4FBFF, 0.95);
		for (i in 0...6)
		{
			var a = i * Math.PI / 3;
			var px = c + Math.cos(a) * r * 0.28;
			var py = c + Math.sin(a) * r * 0.28;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		g.lineTo(c + r * 0.28, c);

		// 6 fern arms with 3 tiers of paired side branches + micro tip dots
		g.lineStyle(2.8, 0xF6FCFF, 1.0);
		var fracs:Array<Float> = [0.38, 0.62, 0.82];
		var blens:Array<Float> = [0.24, 0.30, 0.16];
		var bws:Array<Float> = [2.2, 2.0, 1.7];
		for (i in 0...6)
		{
			var ang = i * Math.PI / 3 - Math.PI / 2;
			var ca = Math.cos(ang);
			var sa = Math.sin(ang);
			g.lineStyle(2.8, 0xF6FCFF, 1.0);
			g.moveTo(c, c);
			g.lineTo(c + ca * r, c + sa * r);
			for (t in 0...3)
			{
				var bx:Float = c + ca * r * fracs[t];
				var by:Float = c + sa * r * fracs[t];
				g.lineStyle(bws[t], 0xF4FBFF, 0.98);
				for (side in [-1.0, 1.0])
				{
					var a2 = ang + side * Math.PI / 3;
					var tx:Float = bx + Math.cos(a2) * r * blens[t];
					var ty:Float = by + Math.sin(a2) * r * blens[t];
					g.moveTo(bx, by);
					g.lineTo(tx, ty);
				}
			}
			g.lineStyle();
			g.beginFill(0xFFFFFF, 1.0);
			g.drawCircle(c + ca * r, c + sa * r, 2.8);
			g.endFill();
		}
		g.lineStyle();
		g.beginFill(0xFFFFFF, 1.0);
		g.drawCircle(c, c, 3.4);
		g.endFill();

		drawShapeToSlot(atlas, slot, sh);
	}
}
