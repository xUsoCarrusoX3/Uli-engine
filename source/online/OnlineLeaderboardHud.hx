package online;

import backend.Paths;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import online.OnlineManager.LivePlayerScore;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.ColorTransform;
import openfl.geom.Matrix;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

using StringTools;

private typedef BoardRowWidgets =
{
	var pillBg:FlxSprite;
	var rankCircle:FlxSprite;
	var nameTxt:FlxText;
	var statsTxt:FlxText;
	var scoreTxt:FlxText;
	var lastStyleKey:Int;
	var lastRankShown:Int;
}

// Concept B ("Píldoras flotantes") — no outer box, no "Live" chip, top-left floating frosted capsules
// with exact pixel-centered translucent rank badges
class OnlineLeaderboardHud extends FlxGroup
{
	public static inline final MAX_ROWS:Int = 8;
	public static inline final BOARD_W:Int = 278;
	static inline final ROW_H:Int = 46;
	static inline final ROW_GAP:Int = 7;
	static inline final BADGE_SZ:Int = 28;

	public static var userHidden:Bool = false;

	var cam:FlxCamera;
	var baseX:Float;
	var baseY:Float;
	var anchorBottom:Bool;
	var bottomY:Float;
	var showFooter:Bool;

	var soloBg:FlxSprite;
	var soloScoreTxt:FlxText;
	var soloLabelTxt:FlxText;

	var rowWidgets:Array<BoardRowWidgets> = [];
	var _lastRefreshAt:Float = -1.0;
	var _dirty:Bool = false;
	var _rowsScratch:Array<LivePlayerScore> = [];
	var _lastLocalScoreFallback:Int = 0;
	var _lastFooterNote:String = null;

	static var _pillGfxNormal:FlxGraphic = null;
	static var _pillGfxMe:FlxGraphic = null;
	static var _rankGfxCache:Map<String, FlxGraphic> = new Map();
	static var _rankGfxOrder:Array<String> = [];
	static inline var MAX_RANK_CACHE:Int = 40;
	static var _rankTf:TextField = null;
	static var _rankScratch:BitmapData = null;

	public static function clearCache():Void
	{
		for (k => g in _rankGfxCache)
		{
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
		}
		_rankGfxCache.clear();
		_rankGfxOrder = [];
		if (_rankScratch != null)
		{
			try { _rankScratch.dispose(); } catch (_:Dynamic) {}
			_rankScratch = null;
		}
	}

	static function cmpAccuracy(a:LivePlayerScore, b:LivePlayerScore):Int
	{
		if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
		if (a.misses != b.misses) return a.misses - b.misses;
		return b.score - a.score;
	}

	static function cmpMisses(a:LivePlayerScore, b:LivePlayerScore):Int
	{
		if (a.misses != b.misses) return a.misses - b.misses;
		if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
		return b.score - a.score;
	}

	static function cmpScore(a:LivePlayerScore, b:LivePlayerScore):Int
	{
		if (b.score != a.score) return b.score - a.score;
		if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy > a.accuracy ? 1 : -1;
		return a.misses - b.misses;
	}

	static function ensurePillGraphics():Void
	{
		if (!Paths.isGraphicValid(_pillGfxNormal))
		{
			var bmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, BOARD_W, ROW_H, ROW_H * 0.5, 0xB0121620, 0x58FFFFFF, 1.1, 0.14);
			_pillGfxNormal = FlxGraphic.fromBitmapData(bmp, false, '__lb_pill_norm_${BOARD_W}x$ROW_H', true);
			// DO NOT dispose bmp when unique=false: the cached persistent FlxGraphic owns bmp directly!
			if (_pillGfxNormal != null) { _pillGfxNormal.persist = true; _pillGfxNormal.destroyOnNoUse = false; }
		}
		if (!Paths.isGraphicValid(_pillGfxMe))
		{
			var bmpMe = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, BOARD_W, ROW_H, ROW_H * 0.5, 0xBA18366B, 0xC48AC4FF, 1.25, 0.16);
			_pillGfxMe = FlxGraphic.fromBitmapData(bmpMe, false, '__lb_pill_me_${BOARD_W}x$ROW_H', true);
			if (_pillGfxMe != null) { _pillGfxMe.persist = true; _pillGfxMe.destroyOnNoUse = false; }
		}
	}

	static function resolveBoldFontName():String
	{
		try
		{
			var p = Paths.font('loadScreenBold.ttf');
			if (p != null && openfl.utils.Assets.exists(p, openfl.utils.AssetType.FONT))
			{
				var f = openfl.utils.Assets.getFont(p);
				if (f != null && f.fontName != null) return f.fontName;
			}
		}
		catch (_:Dynamic) {}
		return '_sans';
	}

	// 2x supersampled translucent rimmed rank badge with exact inked-bounds centering (error = 0.0, 0.0!)
	static function getRankCircleGraphic(rank:Int, isMe:Bool):FlxGraphic
	{
		var styleKind = isMe ? 99 : (rank <= 2 ? rank : 3);
		var key = '__lb_rk_${rank}_$styleKind';
		var existing = _rankGfxCache.get(key);
		if (Paths.isGraphicValid(existing)) return existing;

		var hi = BADGE_SZ * 2;
		var fillCol = 0x26FFFFFF;
		var rimCol = 0x5EFFFFFF;
		var txtCol = 0xFFF4F6FA;
		if (isMe)
		{
			fillCol = 0x5E277AF7;
			rimCol = 0xC88AC4FF;
			txtCol = 0xFFD9EEFF;
		}
		else if (rank == 1)
		{
			fillCol = 0x42FBBF24;
			rimCol = 0xCCFBBF24;
			txtCol = 0xFFFDE047;
		}
		else if (rank == 2)
		{
			fillCol = 0x3894A3B8;
			rimCol = 0xA8E2E8F0;
			txtCol = 0xFFF1F5F9;
		}

		var bmp = new BitmapData(hi, hi, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var c = hi * 0.5;
		g.beginFill(fillCol & 0xFFFFFF, ((fillCol >>> 24) & 0xFF) / 255.0);
		g.drawCircle(c, c, c - 2.0);
		g.endFill();
		g.lineStyle(2.0, rimCol & 0xFFFFFF, ((rimCol >>> 24) & 0xFF) / 255.0);
		g.drawCircle(c, c, c - 2.0);
		bmp.draw(sh, null, null, null, null, true);

		if (_rankTf == null)
		{
			var fn = resolveBoldFontName();
			_rankTf = new TextField();
			_rankTf.selectable = false;
			_rankTf.embedFonts = (fn != '_sans');
			_rankTf.antiAliasType = openfl.text.AntiAliasType.ADVANCED;
			_rankTf.autoSize = TextFieldAutoSize.LEFT;
			_rankTf.defaultTextFormat = new TextFormat(fn, 25, 0xFFFFFF, true, false, false, null, null, TextFormatAlign.LEFT);
		}
		if (_rankScratch == null)
			_rankScratch = new BitmapData(hi, hi, true, 0x00000000);

		_rankTf.text = Std.string(rank);
		_rankScratch.lock();
		_rankScratch.fillRect(_rankScratch.rect, 0x00000000);
		_rankScratch.draw(_rankTf, null, null, null, null, true);
		_rankScratch.unlock();

		var b = _rankScratch.getColorBoundsRect(0xFF000000, 0x00000000, false);
		if (b != null && b.width > 0 && b.height > 0)
		{
			var dx:Float = (hi - b.width) * 0.5 - b.x;
			var dy:Float = (hi - b.height) * 0.5 - b.y;
			var rMul = ((txtCol >> 16) & 0xFF) / 255.0;
			var gMul = ((txtCol >> 8) & 0xFF) / 255.0;
			var bMul = (txtCol & 0xFF) / 255.0;
			var shMat = new Matrix();
			shMat.translate(dx, dy + 1.5);
			bmp.draw(_rankScratch, shMat, new ColorTransform(0, 0, 0, 0.42), null, null, true);
			var mat = new Matrix();
			mat.translate(dx, dy);
			bmp.draw(_rankScratch, mat, new ColorTransform(rMul, gMul, bMul, 1.0), null, null, true);
		}

		var gfx = FlxGraphic.fromBitmapData(bmp, false, key, true);
		// DO NOT dispose bmp when unique=false: the cached persistent FlxGraphic owns bmp directly!
		if (gfx != null)
		{
			gfx.persist = true;
			gfx.destroyOnNoUse = false;
			_rankGfxCache.set(key, gfx);
			_rankGfxOrder.remove(key);
			_rankGfxOrder.push(key);
			while (_rankGfxOrder.length > MAX_RANK_CACHE)
			{
				var oldKey = _rankGfxOrder.shift();
				var oldGfx = _rankGfxCache.get(oldKey);
				_rankGfxCache.remove(oldKey);
				if (oldGfx != null)
				{
					try
					{
						oldGfx.persist = false;
						oldGfx.destroyOnNoUse = true;
						Paths.destroyGraphic(oldGfx);
					}
					catch (_:Dynamic) {}
				}
			}
		}
		return gfx;
	}

	public function markDirty()
	{
		_dirty = true;
	}

	public function flushIfDue(localScoreFallback:Int = 0, ?footerNote:String = null, minIntervalSec:Float = 0.10)
	{
		_lastLocalScoreFallback = localScoreFallback;
		_lastFooterNote = footerNote;
		if (!_dirty || !visible) return;
		var now:Float = haxe.Timer.stamp();
		if (_lastRefreshAt >= 0 && (now - _lastRefreshAt) < minIntervalSec) return;
		refresh(localScoreFallback, footerNote);
	}

	public function new(x:Float, y:Float, camera:FlxCamera, anchorToBottom:Bool = false, showPingFooter:Bool = false)
	{
		super();
		this.cam = camera;
		this.baseX = x;
		this.baseY = y;
		this.anchorBottom = anchorToBottom;
		this.bottomY = y;
		this.showFooter = showPingFooter;
		userHidden = true;
		this.visible = false;

		ensurePillGraphics();

		// Compact solo pill when alone in practice/lobby test
		soloBg = new FlxSprite(baseX, baseY);
		if (Paths.isGraphicValid(_pillGfxMe)) soloBg.loadGraphic(_pillGfxMe);
		soloBg.antialiasing = true;
		soloBg.scrollFactor.set();
		soloBg.cameras = [cam];
		soloBg.visible = false;
		add(soloBg);

		soloLabelTxt = new FlxText(baseX + 18, baseY + 14, 90, 'Solo', 13);
		soloLabelTxt.setFormat(Paths.font('loadScreenBold.ttf'), 13, 0xFFB8DCFF, LEFT);
		soloLabelTxt.antialiasing = true;
		soloLabelTxt.scrollFactor.set();
		soloLabelTxt.cameras = [cam];
		soloLabelTxt.visible = false;
		add(soloLabelTxt);

		soloScoreTxt = new FlxText(baseX + BOARD_W - 116, baseY + 13, 100, '0', 14);
		soloScoreTxt.setFormat(Paths.font('loadScreenBold.ttf'), 14, 0xFFFFFFFF, RIGHT);
		soloScoreTxt.antialiasing = true;
		soloScoreTxt.scrollFactor.set();
		soloScoreTxt.cameras = [cam];
		soloScoreTxt.visible = false;
		add(soloScoreTxt);

		for (i in 0...MAX_ROWS)
		{
			var ry:Float = baseY + i * (ROW_H + ROW_GAP);

			var pBg = new FlxSprite(baseX, ry);
			if (Paths.isGraphicValid(_pillGfxNormal)) pBg.loadGraphic(_pillGfxNormal);
			pBg.antialiasing = true;
			pBg.scrollFactor.set();
			pBg.cameras = [cam];
			pBg.visible = false;
			add(pBg);

			var rkSpr = new FlxSprite(baseX + 9, ry + (ROW_H - BADGE_SZ) * 0.5);
			var initGfx = getRankCircleGraphic(i + 1, false);
			if (Paths.isGraphicValid(initGfx)) rkSpr.loadGraphic(initGfx);
			rkSpr.setGraphicSize(BADGE_SZ, BADGE_SZ);
			rkSpr.updateHitbox();
			rkSpr.antialiasing = true;
			rkSpr.scrollFactor.set();
			rkSpr.cameras = [cam];
			rkSpr.visible = false;
			add(rkSpr);

			// Plain FlxText (scale=1.0) so loadScreenBold/loadScreen render at exact pixel sizes!
			var nmTxt = new FlxText(baseX + 46, ry + 7, 134, '', 13);
			nmTxt.setFormat(Paths.font('loadScreenBold.ttf'), 13, 0xFFFFFFFF, LEFT);
			nmTxt.wordWrap = false;
			nmTxt.antialiasing = true;
			nmTxt.scrollFactor.set();
			nmTxt.cameras = [cam];
			nmTxt.visible = false;
			add(nmTxt);

			var stTxt = new FlxText(baseX + 46, ry + 25, 146, '', 10);
			stTxt.setFormat(Paths.font('loadScreen.ttf'), 10, 0xD4E2ECFA, LEFT);
			stTxt.wordWrap = false;
			stTxt.antialiasing = true;
			stTxt.scrollFactor.set();
			stTxt.cameras = [cam];
			stTxt.visible = false;
			add(stTxt);

			var scTxt = new FlxText(baseX + BOARD_W - 108, ry + 13, 92, '', 14);
			scTxt.setFormat(Paths.font('loadScreenBold.ttf'), 14, 0xFFFFFFFF, RIGHT);
			scTxt.wordWrap = false;
			scTxt.antialiasing = true;
			scTxt.scrollFactor.set();
			scTxt.cameras = [cam];
			scTxt.visible = false;
			add(scTxt);

			rowWidgets.push({
				pillBg: pBg,
				rankCircle: rkSpr,
				nameTxt: nmTxt,
				statsTxt: stTxt,
				scoreTxt: scTxt,
				lastStyleKey: -1,
				lastRankShown: -1
			});
		}

		visible = !userHidden;
	}

	public function isBoardVisible():Bool
	{
		return visible;
	}

	public function setBoardVisible(show:Bool)
	{
		userHidden = !show;
		visible = show;
		if (show && _dirty)
			refresh(_lastLocalScoreFallback, _lastFooterNote);
	}

	public function toggleBoardVisible():Bool
	{
		setBoardVisible(!visible);
		return visible;
	}

	function layoutRows(visibleRows:Int)
	{
		var totalH:Float = (visibleRows > 0) ? (visibleRows * ROW_H + (visibleRows - 1) * ROW_GAP) : ROW_H;
		var topY:Float = anchorBottom ? (bottomY - totalH) : baseY;
		if (soloBg != null) soloBg.y = topY;
		if (soloLabelTxt != null) soloLabelTxt.y = topY + 14;
		if (soloScoreTxt != null) soloScoreTxt.y = topY + 13;
		for (i in 0...rowWidgets.length)
		{
			var rw = rowWidgets[i];
			var ry:Float = topY + i * (ROW_H + ROW_GAP);
			rw.pillBg.y = ry;
			rw.rankCircle.y = ry + (ROW_H - BADGE_SZ) * 0.5;
			rw.nameTxt.y = ry + 7;
			rw.statsTxt.y = ry + 25;
			rw.scoreTxt.y = ry + 13;
		}
	}

	static function formatCompactScore(v:Int):String
	{
		var neg = v < 0;
		var s = Std.string(Std.int(Math.abs(v)));
		var out = '';
		var cnt = 0;
		var i:Int = s.length - 1;
		while (i >= 0)
		{
			if (cnt > 0 && cnt % 3 == 0) out = ',' + out;
			out = s.charAt(i) + out;
			cnt++;
			i--;
		}
		return neg ? ('-' + out) : out;
	}

	static inline function setTxt(t:FlxText, s:String)
	{
		if (t != null && t.text != s) t.text = s;
	}

	public function refresh(localScoreFallback:Int = 0, ?footerNote:String = null)
	{
		_lastRefreshAt = haxe.Timer.stamp();
		_dirty = false;
		var rows = _rowsScratch;
		rows.resize(0);
		for (r in OnlineManager.liveScores)
			if (r != null) rows.push(r);

		if (LocalCoopManager.isActiveInMatch())
		{
			var esLang:Bool = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null
				&& backend.ClientPrefs.data.language.toLowerCase().startsWith('es'));
			rows.push({
				id: LocalCoopManager.LOCAL_P2_ID,
				name: LocalCoopManager.getP2DisplayName(esLang),
				bfSide: LocalCoopManager.getP2BfSide(OnlineManager.playsAsBF()),
				slotIndex: 0,
				skin: LocalCoopManager.p2Skin,
				score: LocalCoopManager.p2Score,
				misses: LocalCoopManager.p2Misses,
				accuracy: LocalCoopManager.getP2Accuracy(),
				fps: -1
			});
		}

		if (rows.length <= 1)
		{
			layoutRows(0);
			if (soloBg != null) soloBg.visible = true;
			if (soloLabelTxt != null) soloLabelTxt.visible = true;
			if (soloScoreTxt != null) { setTxt(soloScoreTxt, formatCompactScore(localScoreFallback)); soloScoreTxt.visible = true; }
			for (rw in rowWidgets)
			{
				rw.pillBg.visible = false;
				rw.rankCircle.visible = false;
				rw.nameTxt.visible = false;
				rw.statsTxt.visible = false;
				rw.scoreTxt.visible = false;
			}
			return;
		}

		if (soloBg != null) soloBg.visible = false;
		if (soloLabelTxt != null) soloLabelTxt.visible = false;
		if (soloScoreTxt != null) soloScoreTxt.visible = false;

		var wc:String = OnlineManager.matchWinCondition;
		rows.sort(wc == 'accuracy' ? cmpAccuracy : (wc == 'misses' ? cmpMisses : cmpScore));

		var showCount = Std.int(Math.min(MAX_ROWS, rows.length));
		layoutRows(showCount);

		for (i in 0...MAX_ROWS)
		{
			var rw = rowWidgets[i];
			if (i >= showCount)
			{
				rw.pillBg.visible = false;
				rw.rankCircle.visible = false;
				rw.nameTxt.visible = false;
				rw.statsTxt.visible = false;
				rw.scoreTxt.visible = false;
				continue;
			}

			var r = rows[i];
			var isMe = (r.id == OnlineManager.myId);
			var styleKey = isMe ? 1 : 0;

			rw.pillBg.visible = true;
			if (rw.lastStyleKey != styleKey)
			{
				rw.lastStyleKey = styleKey;
				var g = isMe ? _pillGfxMe : _pillGfxNormal;
				if (Paths.isGraphicValid(g)) rw.pillBg.loadGraphic(g);
			}

			var rkKey = (i + 1) * 10 + styleKey;
			rw.rankCircle.visible = true;
			if (rw.lastRankShown != rkKey)
			{
				rw.lastRankShown = rkKey;
				var rg = getRankCircleGraphic(i + 1, isMe);
				if (Paths.isGraphicValid(rg))
				{
					rw.rankCircle.loadGraphic(rg);
					rw.rankCircle.setGraphicSize(BADGE_SZ, BADGE_SZ);
					rw.rankCircle.updateHitbox();
				}
			}

			var nm:String = OnlineManager.resolveDisplayName(r.id, r.name);
			if (nm.length > 14) nm = nm.substr(0, 13) + '…';
			rw.nameTxt.visible = true;
			setTxt(rw.nameTxt, nm);
			var nmCol = isMe ? 0xFFB8DCFF : 0xFFFFFFFF;
			if (rw.nameTxt.color != nmCol) rw.nameTxt.color = nmCol;

			var accVal:Float = FlxMath.roundDecimal(r.accuracy, 1);
			var missStr:String = r.misses == 1 ? '1 miss' : '${r.misses} miss';
			var fpsPart:String = (r.fps > 0) ? ' · ${r.fps} FPS' : '';
			rw.statsTxt.visible = true;
			setTxt(rw.statsTxt, '${accVal}% · $missStr$fpsPart');

			rw.scoreTxt.visible = true;
			setTxt(rw.scoreTxt, formatCompactScore(r.score));
		}
	}

	override public function destroy()
	{
		super.destroy();
		clearCache();
	}
}
