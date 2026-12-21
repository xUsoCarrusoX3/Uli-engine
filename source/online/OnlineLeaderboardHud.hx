package online;

import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import online.OnlineManager.LivePlayerScore;

using StringTools;

private typedef BoardRowWidgets =
{
	var rowBg:FlxSprite;
	var sideBar:FlxSprite;
	var rankTxt:FlxText;
	var nameTxt:FlxText;
	var scoreTxt:FlxText;
	var statsTxt:FlxText;
	var fpsTxt:FlxText;
}

class OnlineLeaderboardHud extends FlxGroup
{
	public static inline final MAX_ROWS:Int = 8;
	public static inline final BOARD_W:Int = 356;
	static inline final HEADER_H:Int = 20;
	static inline final ROW_H:Int = 24;
	static inline final ROW_GAP:Int = 0;
	static inline final PAD_X:Int = 10;
	static inline final PAD_B:Int = 5;

	public static var userHidden:Bool = false;

	var cam:FlxCamera;
	var baseX:Float;
	var baseY:Float;
	var anchorBottom:Bool;
	var bottomY:Float;

	var panelBg:FlxSprite;
	var headerTitle:FlxText;
	var soloTxt:FlxText;
	var footerTxt:FlxText;
	var showFooter:Bool;

	var rowWidgets:Array<BoardRowWidgets> = [];
	var _lastBuiltRows:Int = -1;
	var _lastRefreshAt:Float = -1.0;
	var _dirty:Bool = false;

	static inline function setTxt(t:FlxText, s:String)
	{
		if (t != null && t.text != s) t.text = s;
	}

	static inline function applyCrispOutline(t:FlxText, size:Float)
	{
		t.borderStyle = FlxTextBorderStyle.OUTLINE;
		t.borderColor = 0xDD06080F;
		t.borderSize = size;
	}

	public function markDirty()
	{
		_dirty = true;
	}

	var _rowsScratch:Array<LivePlayerScore> = [];
	var _lastLocalScoreFallback:Int = 0;
	var _lastFooterNote:String = null;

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

		rebuildPanel(1);

		headerTitle = MiuixUI.makeText(baseX + PAD_X, baseY + 4, 210, 'Standings', 10, OnlineUiKit.TXT_SECONDARY, true, LEFT, cam);
		headerTitle.alpha = 0.9;
		add(headerTitle);

		if (showFooter)
		{
			footerTxt = MiuixUI.makeText(baseX + BOARD_W - 130 - PAD_X, baseY + 4, 130, '', 9, OnlineUiKit.TXT_MUTED, true, RIGHT, cam);
			footerTxt.alpha = 0.85;
			add(footerTxt);
		}

		soloTxt = MiuixUI.makeText(baseX + PAD_X, baseY + HEADER_H + 3, BOARD_W - PAD_X * 2, '', 10, OnlineUiKit.TXT_PRIMARY, true, LEFT, cam);
		if (OnlineUiKit.isDarkMode) applyCrispOutline(soloTxt, 0.9);
		soloTxt.visible = false;
		add(soloTxt);

		for (i in 0...MAX_ROWS)
		{
			var ry:Float = baseY + HEADER_H + i * (ROW_H + ROW_GAP);

			var rBg = new FlxSprite(baseX, ry).makeGraphic(BOARD_W, ROW_H, 0xFFFFFFFF);
			rBg.scrollFactor.set();
			rBg.cameras = [cam];
			rBg.alpha = 0.0;
			rBg.visible = false;
			add(rBg);

			var sBar = new FlxSprite(baseX, ry + 3).makeGraphic(3, ROW_H - 6, 0xFFFFFFFF);
			sBar.scrollFactor.set();
			sBar.cameras = [cam];
			sBar.visible = false;
			add(sBar);

			var rkTxt = MiuixUI.makeText(baseX + 7, ry + 5, 20, '${i + 1}', 10, 0xFFFFD65C, true, CENTER, cam);
			applyCrispOutline(rkTxt, 1.0);
			rkTxt.visible = false;
			add(rkTxt);

			var nmTxt = MiuixUI.makeText(baseX + 29, ry + 5, 112, '', 10, 0xFFFFFFFF, true, LEFT, cam);
			applyCrispOutline(nmTxt, 1.0);
			nmTxt.visible = false;
			add(nmTxt);

			var scTxt = MiuixUI.makeText(baseX + 138, ry + 5, 74, '', 10, 0xFFF6F9FF, true, RIGHT, cam);
			applyCrispOutline(scTxt, 1.0);
			scTxt.visible = false;
			add(scTxt);

			var stTxt = MiuixUI.makeText(baseX + 214, ry + 6, 74, '', 9, 0xFFACBAD4, true, RIGHT, cam);
			applyCrispOutline(stTxt, 0.9);
			stTxt.visible = false;
			add(stTxt);

			var fpTxt = MiuixUI.makeText(baseX + 290, ry + 6, 56, '', 9, 0xFF66ECB0, true, RIGHT, cam);
			applyCrispOutline(fpTxt, 0.9);
			fpTxt.visible = false;
			add(fpTxt);

			rowWidgets.push({
				rowBg: rBg,
				sideBar: sBar,
				rankTxt: rkTxt,
				nameTxt: nmTxt,
				scoreTxt: scTxt,
				statsTxt: stTxt,
				fpsTxt: fpTxt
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

	function computeHeight(visibleRows:Int):Int
	{
		var rowsH:Int = (visibleRows > 0) ? (visibleRows * ROW_H + (visibleRows - 1) * ROW_GAP) : 22;
		return HEADER_H + rowsH + PAD_B;
	}

	function rebuildPanel(visibleRows:Int)
	{
		var h:Int = computeHeight(visibleRows);
		var targetY:Float = anchorBottom ? (bottomY - h) : baseY;
		if (panelBg != null && _lastBuiltRows == visibleRows)
		{
			layoutAtY(targetY);
			return;
		}
		_lastBuiltRows = visibleRows;
		if (panelBg != null)
		{
			remove(panelBg, true);
			try { panelBg.destroy(); } catch (_:Dynamic) {}
		}
		panelBg = MiuixUI.makeRoundedSprite(baseX, targetY, BOARD_W, h, !OnlineUiKit.isDarkMode ? 0xE6FFFFFF : 0xDC242424, 12,
			!OnlineUiKit.isDarkMode ? 0x33000000 : 0x44FFFFFF, 1.0, cam);
		insert(0, panelBg);
		layoutAtY(targetY);
	}

	function layoutAtY(topY:Float)
	{
		if (panelBg != null) panelBg.y = topY;
		if (headerTitle != null) headerTitle.y = topY + 4;
		if (footerTxt != null) footerTxt.y = topY + 4;
		if (soloTxt != null) soloTxt.y = topY + HEADER_H + 3;
		for (i in 0...rowWidgets.length)
		{
			var rw = rowWidgets[i];
			var ry:Float = topY + HEADER_H + i * (ROW_H + ROW_GAP);
			rw.rowBg.y = ry;
			rw.sideBar.y = ry + 3;
			rw.rankTxt.y = ry + 5;
			rw.nameTxt.y = ry + 5;
			rw.scoreTxt.y = ry + 5;
			rw.statsTxt.y = ry + 6;
			rw.fpsTxt.y = ry + 6;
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
				bfSide: !OnlineManager.playsAsBF(),
				slotIndex: 0,
				skin: LocalCoopManager.p2Skin,
				score: LocalCoopManager.p2Score,
				misses: LocalCoopManager.p2Misses,
				accuracy: LocalCoopManager.getP2Accuracy(),
				fps: -1
			});
		}

		var wc:String = OnlineManager.matchWinCondition;

		if (rows.length <= 1)
		{
			rebuildPanel(0);
			setTxt(headerTitle, 'Solo Practice');
			setTxt(soloTxt, formatCompactScore(localScoreFallback));
			soloTxt.visible = true;
			for (rw in rowWidgets)
			{
				rw.rowBg.visible = false;
				rw.sideBar.visible = false;
				rw.rankTxt.visible = false;
				rw.nameTxt.visible = false;
				rw.scoreTxt.visible = false;
				rw.statsTxt.visible = false;
				rw.fpsTxt.visible = false;
			}
			if (footerTxt != null && footerNote != null) setTxt(footerTxt, footerNote);
			return;
		}

		rows.sort(wc == 'accuracy' ? cmpAccuracy : (wc == 'misses' ? cmpMisses : cmpScore));

		var showCount = Std.int(Math.min(MAX_ROWS, rows.length));
		rebuildPanel(showCount);
		setTxt(headerTitle, 'Standings (${rows.length}P)');
		soloTxt.visible = false;

		for (i in 0...MAX_ROWS)
		{
			var rw = rowWidgets[i];
			var show = i < showCount;
			if (!show)
			{
				rw.rowBg.visible = false;
				rw.sideBar.visible = false;
				rw.rankTxt.visible = false;
				rw.nameTxt.visible = false;
				rw.scoreTxt.visible = false;
				rw.statsTxt.visible = false;
				rw.fpsTxt.visible = false;
				continue;
			}

			var r = rows[i];
			var isMe = (r.id == OnlineManager.myId);
			var medalCol:Int = (i == 0) ? 0xFFFFD65C : ((i == 1) ? 0xFFD8E2F2 : ((i == 2) ? 0xFFF29E5C : OnlineUiKit.TXT_MUTED));
			var sideCol:Int = r.bfSide ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.ACCENT_VIOLET;

			rw.rowBg.visible = isMe;
			if (isMe)
			{
				rw.rowBg.color = !OnlineUiKit.isDarkMode ? 0xFF000000 : 0xFFFFFFFF;
				rw.rowBg.alpha = !OnlineUiKit.isDarkMode ? 0.06 : 0.12;
			}
			rw.sideBar.visible = false;

			rw.rankTxt.visible = true;
			setTxt(rw.rankTxt, '${i + 1}');
			if (rw.rankTxt.color != medalCol) rw.rankTxt.color = medalCol;

			rw.nameTxt.visible = true;
			var nm:String = OnlineManager.resolveDisplayName(r.id, r.name);
			if (nm.length > 13) nm = nm.substr(0, 12) + '.';
			setTxt(rw.nameTxt, nm);
			var nmCol:Int = OnlineUiKit.TXT_PRIMARY;
			if (rw.nameTxt.color != nmCol) rw.nameTxt.color = nmCol;
			rw.nameTxt.alpha = isMe ? 1.0 : 0.9;

			rw.scoreTxt.visible = true;
			setTxt(rw.scoreTxt, formatCompactScore(r.score));
			var scCol:Int = (i == 0) ? (!OnlineUiKit.isDarkMode ? 0xFFB45309 : 0xFFFFE686) : OnlineUiKit.TXT_PRIMARY;
			if (rw.scoreTxt.color != scCol) rw.scoreTxt.color = scCol;

			rw.statsTxt.visible = true;
			var accVal:Float = FlxMath.roundDecimal(r.accuracy, 1);
			setTxt(rw.statsTxt, '${accVal}% ${r.misses}M');
			var stCol:Int = (r.misses == 0) ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.TXT_SECONDARY;
			if (rw.statsTxt.color != stCol) rw.statsTxt.color = stCol;

			rw.fpsTxt.visible = true;
			var fVal:Int = r.fps;
			if (fVal > 0)
			{
				setTxt(rw.fpsTxt, '${fVal} FPS');
				var fpCol:Int = (fVal >= 55) ? OnlineUiKit.ACCENT_GREEN_TXT : ((fVal >= 30) ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_RED_TXT);
				if (rw.fpsTxt.color != fpCol) rw.fpsTxt.color = fpCol;
			}
			else
			{
				setTxt(rw.fpsTxt, '-- FPS');
				if (rw.fpsTxt.color != OnlineUiKit.TXT_MUTED) rw.fpsTxt.color = OnlineUiKit.TXT_MUTED;
			}
		}

		if (footerTxt != null && footerNote != null)
			setTxt(footerTxt, footerNote);
	}
}
