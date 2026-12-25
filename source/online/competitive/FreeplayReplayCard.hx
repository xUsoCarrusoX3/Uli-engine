package online.competitive;

import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineUiKit;
import online.competitive.CompetitiveClient.CompetitiveScoreRow;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;

/**
 * Collapsible HyperOS / Miuix frosted liquid-glass Leaderboard for Freeplay.
 * - Collapsed (default): compact "Leaderboard v" pill button with gold trophy icon.
 * - Expanded: frosted glass table (no RANKED badge, no CMTS button, no bottom notes strip).
 * - Row Click: opens a frosted glass "Run Results" popover with stats, judge pills, and Watch Replay.
 */
class FreeplayReplayCard extends FlxSpriteGroup
{
	public static inline final DEFAULT_W:Int = 384;
	public static inline final CARD_H:Int = 216;
	static inline final PILL_W:Int = 184;
	static inline final PILL_H:Int = 38;
	static inline final HDR_H:Int = 40;
	static inline final COL_H:Int = 20;
	static inline final ROW_H:Int = 28;
	static inline final ROW_GAP_TOP:Int = 4;
	static inline final MAX_ROWS:Int = 5;
	static inline final POP_X:Int = DEFAULT_W + 10;
	static inline final POP_Y:Int = 38;
	static inline final POP_W:Int = 290;
	static inline final POP_H:Int = 206;
	static inline final CARD_RAD:Float = 18.0;

	var _cardW:Int;
	var _onWatchReplay:CompetitiveScoreRow->Dynamic->Void;
	var _pendingHash:String = '';
	var _loadedHash:String = '';
	var _songTitle:String = '';
	var _localAudioHash:String = '';
	var _hasLocalMod:Bool = true;
	var _requested:Bool = false;
	var _destroyed:Bool = false;
	var _hostHidden:Bool = false;
	var _expanded:Bool = false;
	var _curPage:Int = 1;
	var _totalScores:Int = 0;
	var _allRows:Array<Dynamic> = [];
	var _selectedRow:CompetitiveScoreRow = null;
	var _loadingReplay:Bool = false;

	var _blurBackdrop:BitmapData = null;
	var _lastTint:Int = 0xFFFFFF;
	var _blurSliceCache:Map<String, FlxGraphic> = new Map();
	var _ownedGfxs:Array<FlxGraphic> = [];

	// Collapsed pill widgets
	var _pillParts:Array<FlxSprite> = [];
	var _pillBlurSpr:FlxSprite;
	var _pillShellSpr:FlxSprite;
	var _pillTrophySpr:FlxSprite;
	var _pillLabelTxt:FlxText;
	var _pillChevronSpr:FlxSprite;
	var _pillHover:Bool = false;
	var _gfxPillIdle:FlxGraphic;
	var _gfxPillHover:FlxGraphic;

	// Expanded card widgets
	var _boardParts:Array<FlxSprite> = [];
	var _boardBlurSpr:FlxSprite;
	var _pageTxt:FlxText;
	var _prevBtnBG:FlxSprite;
	var _nextBtnBG:FlxSprite;
	var _closeBtnBG:FlxSprite;
	var _prevBtnTxt:FlxText;
	var _nextBtnTxt:FlxText;
	var _closeBtnIcon:FlxSprite;
	var _prevHov:Bool = false;
	var _nextHov:Bool = false;
	var _closeHov:Bool = false;
	var _hoveredRow:Int = -1;

	var _rowBgs:Array<FlxSprite> = [];
	var _rowsRank:Array<FlxText> = [];
	var _rowsPlayer:Array<FlxText> = [];
	var _rowsScore:Array<FlxText> = [];
	var _rowsAcc:Array<FlxText> = [];
	var _emptyTitleTxt:FlxText;

	// Run Results popover widgets
	var _popParts:Array<FlxSprite> = [];
	var _popBlurSpr:FlxSprite;
	var _popOpen:Bool = false;
	var _popTitleTxt:FlxText;
	var _popCloseBG:FlxSprite;
	var _popCloseIcon:FlxSprite;
	var _popCloseHov:Bool = false;
	var _popScoreVal:FlxText;
	var _popAccVal:FlxText;
	var _popComboVal:FlxText;
	var _popFpVal:FlxText;
	var _judgeTxts:Array<FlxText> = [];
	var _watchBtnBG:FlxSprite;
	var _watchBtnTxt:FlxText;
	var _watchHov:Bool = false;

	var _gfxMiniIdle:FlxGraphic;
	var _gfxMiniHover:FlxGraphic;
	var _gfxCloseIdle:FlxGraphic;
	var _gfxCloseHover:FlxGraphic;
	var _gfxRowEven:FlxGraphic;
	var _gfxRowHover:FlxGraphic;
	var _gfxRowFirst:FlxGraphic;
	var _gfxRowFirstHover:FlxGraphic;
	var _gfxWatchIdle:FlxGraphic;
	var _gfxWatchHover:FlxGraphic;

	public function new(x:Float, y:Float, ?width:Int = DEFAULT_W, ?onWatchReplay:CompetitiveScoreRow->Dynamic->Void)
	{
		super(x, y);
		_cardW = width > 240 ? width : DEFAULT_W;
		_onWatchReplay = onWatchReplay;
		scrollFactor.set();

		var trophyGfx = trackBmp(buildTrophyBitmap(18, 0xFFFACC15));
		var chevronGfx = trackBmp(buildChevronBitmap(10, 0xFFCBD5E1));
		var closeIconGfx = trackBmp(buildCloseXBitmap(10, 0xFFE2E8F0));

		_gfxMiniIdle = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, 22, 22, 7, 0x20FFFFFF, 0x44FFFFFF, 1.0, 0.10));
		_gfxMiniHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, 22, 22, 7, 0x42FFFFFF, 0x88FFFFFF, 1.0, 0.18));
		_gfxCloseIdle = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, 24, 24, 12, 0x22FFFFFF, 0x44FFFFFF, 1.0, 0.10));
		_gfxCloseHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, 24, 24, 12, 0x48EF4444, 0xAAF87171, 1.0, 0.18));

		// === 1. COLLAPSED PILL BUTTON ===
		_pillBlurSpr = new FlxSprite(0, 0).makeGraphic(PILL_W, PILL_H, 0x00000000);
		_pillBlurSpr.antialiasing = true;
		add(_pillBlurSpr);
		_pillParts.push(_pillBlurSpr);

		_gfxPillIdle = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, PILL_W, PILL_H, PILL_H * 0.5, 0xB8090D18, 0x50FFFFFF, 1.2, 0.24));
		_gfxPillHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, PILL_W, PILL_H, PILL_H * 0.5, 0xC8141D32, 0x99FFFFFF, 1.3, 0.28));

		_pillShellSpr = new FlxSprite(0, 0);
		if (_gfxPillIdle != null) _pillShellSpr.loadGraphic(_gfxPillIdle);
		_pillShellSpr.antialiasing = true;
		add(_pillShellSpr);
		_pillParts.push(_pillShellSpr);

		_pillTrophySpr = new FlxSprite(14, 10);
		if (trophyGfx != null) _pillTrophySpr.loadGraphic(trophyGfx);
		_pillTrophySpr.antialiasing = true;
		add(_pillTrophySpr);
		_pillParts.push(_pillTrophySpr);

		_pillLabelTxt = new FlxText(39, 11, 118, Language.getPhrase('leaderboard_title', 'Leaderboard'), 13);
		_pillLabelTxt.setFormat(Paths.font('vcr.ttf'), 13, 0xFFF8FAFC, LEFT);
		add(_pillLabelTxt);
		_pillParts.push(_pillLabelTxt);

		_pillChevronSpr = new FlxSprite(PILL_W - 24, 15);
		if (chevronGfx != null) _pillChevronSpr.loadGraphic(chevronGfx);
		_pillChevronSpr.antialiasing = true;
		add(_pillChevronSpr);
		_pillParts.push(_pillChevronSpr);

		// === 2. EXPANDED LEADERBOARD CARD ===
		_boardBlurSpr = new FlxSprite(0, 0).makeGraphic(_cardW, CARD_H, 0x00000000);
		_boardBlurSpr.antialiasing = true;
		add(_boardBlurSpr);
		_boardParts.push(_boardBlurSpr);

		var shellGfx = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _cardW, CARD_H, CARD_RAD, 0xB8090D18, 0x52FFFFFF, 1.25, 0.24));
		var shell = new FlxSprite(0, 0);
		if (shellGfx != null) shell.loadGraphic(shellGfx);
		shell.antialiasing = true;
		add(shell);
		_boardParts.push(shell);

		var hdrTrophy = new FlxSprite(14, 11);
		if (trophyGfx != null) hdrTrophy.loadGraphic(trophyGfx);
		hdrTrophy.antialiasing = true;
		add(hdrTrophy);
		_boardParts.push(hdrTrophy);

		var hdrTitle = new FlxText(39, 12, 165, Language.getPhrase('leaderboard_title', 'Leaderboard'), 14);
		hdrTitle.setFormat(Paths.font('vcr.ttf'), 14, 0xFFF8FAFC, LEFT);
		add(hdrTitle);
		_boardParts.push(hdrTitle);

		var hdrDiv = new FlxSprite(14, HDR_H).makeGraphic(_cardW - 28, 1, 0x24FFFFFF);
		add(hdrDiv);
		_boardParts.push(hdrDiv);

		_prevBtnBG = new FlxSprite(_cardW - 146, 9);
		if (_gfxMiniIdle != null) _prevBtnBG.loadGraphic(_gfxMiniIdle);
		_prevBtnBG.antialiasing = true;
		add(_prevBtnBG);
		_boardParts.push(_prevBtnBG);
		_prevBtnTxt = new FlxText(_cardW - 146, 13, 22, '<', 11);
		_prevBtnTxt.setFormat(Paths.font('vcr.ttf'), 11, 0xFFE2E8F0, CENTER);
		add(_prevBtnTxt);
		_boardParts.push(_prevBtnTxt);

		_pageTxt = new FlxText(_cardW - 122, 13, 52, 'P1/1', 11);
		_pageTxt.setFormat(Paths.font('vcr.ttf'), 11, 0xFFCBD5E1, CENTER);
		add(_pageTxt);
		_boardParts.push(_pageTxt);

		_nextBtnBG = new FlxSprite(_cardW - 68, 9);
		if (_gfxMiniIdle != null) _nextBtnBG.loadGraphic(_gfxMiniIdle);
		_nextBtnBG.antialiasing = true;
		add(_nextBtnBG);
		_boardParts.push(_nextBtnBG);
		_nextBtnTxt = new FlxText(_cardW - 68, 13, 22, '>', 11);
		_nextBtnTxt.setFormat(Paths.font('vcr.ttf'), 11, 0xFFE2E8F0, CENTER);
		add(_nextBtnTxt);
		_boardParts.push(_nextBtnTxt);

		_closeBtnBG = new FlxSprite(_cardW - 36, 8);
		if (_gfxCloseIdle != null) _closeBtnBG.loadGraphic(_gfxCloseIdle);
		_closeBtnBG.antialiasing = true;
		add(_closeBtnBG);
		_boardParts.push(_closeBtnBG);
		_closeBtnIcon = new FlxSprite(_cardW - 29, 15);
		if (closeIconGfx != null) _closeBtnIcon.loadGraphic(closeIconGfx);
		_closeBtnIcon.antialiasing = true;
		add(_closeBtnIcon);
		_boardParts.push(_closeBtnIcon);

		// Column headers
		var colY:Int = HDR_H + 5;
		var rankColW:Int = 28;
		var playerW:Int = Std.int((_cardW - 24 - rankColW) * 0.45);
		var scoreW:Int = Std.int((_cardW - 24 - rankColW) * 0.36);
		var accW:Int = (_cardW - 24 - rankColW) - playerW - scoreW;
		var px:Float = 12 + rankColW;
		var sx:Float = px + playerW;
		var ax:Float = sx + scoreW;

		for (lbl in [
			makeColLbl(12, colY, rankColW, '#', LEFT),
			makeColLbl(px, colY, playerW, Language.getPhrase('leaderboard_col_player', 'PLAYER'), LEFT),
			makeColLbl(sx, colY, scoreW, Language.getPhrase('leaderboard_col_fp_score', 'FP / SCORE'), RIGHT),
			makeColLbl(ax, colY, accW, Language.getPhrase('leaderboard_col_acc', 'ACC'), RIGHT)
		]) {
			add(lbl);
			_boardParts.push(lbl);
		}

		var colDiv = new FlxSprite(14, HDR_H + COL_H).makeGraphic(_cardW - 28, 1, 0x16FFFFFF);
		add(colDiv);
		_boardParts.push(colDiv);

		// 5 sleek translucent clickable rows
		_gfxRowEven = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _cardW - 20, ROW_H - 4, 8, 0x10FFFFFF, 0, 0, 0.0));
		_gfxRowHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _cardW - 20, ROW_H - 4, 8, 0x26FFFFFF, 0x55FFFFFF, 1.0, 0.08));
		_gfxRowFirst = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _cardW - 20, ROW_H - 4, 8, 0x24F59E0B, 0x66FBBF24, 1.0, 0.12));
		_gfxRowFirstHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _cardW - 20, ROW_H - 4, 8, 0x38F59E0B, 0xBBFDE047, 1.15, 0.18));

		var rowsStartY:Int = HDR_H + COL_H + ROW_GAP_TOP;
		for (i in 0...MAX_ROWS)
		{
			var ry = rowsStartY + i * ROW_H;
			var rbg = new FlxSprite(10, ry + 2);
			if (_gfxRowEven != null) rbg.loadGraphic(_gfxRowEven);
			rbg.antialiasing = true;
			add(rbg);
			_rowBgs.push(rbg);

			var rRank = new FlxText(16, ry + 7, rankColW - 4, '', 12);
			rRank.setFormat(Paths.font('vcr.ttf'), 12, 0xFF94A3B8, LEFT);
			add(rRank);
			_rowsRank.push(rRank);

			var rName = new FlxText(px, ry + 7, playerW - 6, '', 12);
			rName.setFormat(Paths.font('vcr.ttf'), 12, 0xFFE2E8F0, LEFT);
			rName.wordWrap = false;
			add(rName);
			_rowsPlayer.push(rName);

			var rScore = new FlxText(sx, ry + 7, scoreW - 4, '', 12);
			rScore.setFormat(Paths.font('vcr.ttf'), 12, 0xFFCBD5E1, RIGHT);
			rScore.wordWrap = false;
			add(rScore);
			_rowsScore.push(rScore);

			var rAcc = new FlxText(ax, ry + 7, accW - 4, '', 12);
			rAcc.setFormat(Paths.font('vcr.ttf'), 12, 0xFF86EFAC, RIGHT);
			rAcc.wordWrap = false;
			add(rAcc);
			_rowsAcc.push(rAcc);
		}

		var midY = rowsStartY + Std.int((ROW_H * MAX_ROWS - 16) * 0.5);
		_emptyTitleTxt = new FlxText(20, midY, _cardW - 40, Language.getPhrase('leaderboard_empty', 'NO SCORES YET'), 14);
		_emptyTitleTxt.setFormat(Paths.font('vcr.ttf'), 14, 0xFFCBD5E1, CENTER);
		add(_emptyTitleTxt);

		// === 3. RUN RESULTS POPOVER (on row click) ===
		_popBlurSpr = new FlxSprite(POP_X, POP_Y).makeGraphic(POP_W, POP_H, 0x00000000);
		_popBlurSpr.antialiasing = true;
		add(_popBlurSpr);
		_popParts.push(_popBlurSpr);

		var popShellGfx = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, POP_W, POP_H, CARD_RAD, 0xC60A0F1D, 0x5CFFFFFF, 1.25, 0.24));
		var popShell = new FlxSprite(POP_X, POP_Y);
		if (popShellGfx != null) popShell.loadGraphic(popShellGfx);
		popShell.antialiasing = true;
		add(popShell);
		_popParts.push(popShell);

		_popTitleTxt = new FlxText(POP_X + 16, POP_Y + 13, POP_W - 56, '', 13);
		_popTitleTxt.setFormat(Paths.font('vcr.ttf'), 13, 0xFFF8FAFC, LEFT);
		_popTitleTxt.wordWrap = false;
		add(_popTitleTxt);
		_popParts.push(_popTitleTxt);

		_popCloseBG = new FlxSprite(POP_X + POP_W - 36, POP_Y + 9);
		if (_gfxCloseIdle != null) _popCloseBG.loadGraphic(_gfxCloseIdle);
		_popCloseBG.antialiasing = true;
		add(_popCloseBG);
		_popParts.push(_popCloseBG);
		_popCloseIcon = new FlxSprite(POP_X + POP_W - 29, POP_Y + 16);
		if (closeIconGfx != null) _popCloseIcon.loadGraphic(closeIconGfx);
		_popCloseIcon.antialiasing = true;
		add(_popCloseIcon);
		_popParts.push(_popCloseIcon);

		var popDiv = new FlxSprite(POP_X + 14, POP_Y + 40).makeGraphic(POP_W - 28, 1, 0x22FFFFFF);
		add(popDiv);
		_popParts.push(popDiv);

		// 2x2 Stats Grid
		var col1X = POP_X + 16;
		var col2X = POP_X + 152;
		var gridY1 = POP_Y + 50;
		var gridY2 = POP_Y + 86;

		for (lbl in [
			makePopLbl(col1X, gridY1, Language.getPhrase('leaderboard_stat_score', 'SCORE')),
			makePopLbl(col2X, gridY1, Language.getPhrase('leaderboard_stat_acc', 'ACCURACY')),
			makePopLbl(col1X, gridY2, Language.getPhrase('leaderboard_stat_combo', 'MAX COMBO')),
			makePopLbl(col2X, gridY2, 'FP')
		]) {
			add(lbl);
			_popParts.push(lbl);
		}

		_popScoreVal = makePopVal(col1X, gridY1 + 13, 126, 0xFFF8FAFC);
		_popAccVal = makePopVal(col2X, gridY1 + 13, 122, 0xFF86EFAC);
		_popComboVal = makePopVal(col1X, gridY2 + 13, 126, 0xFFE2E8F0);
		_popFpVal = makePopVal(col2X, gridY2 + 13, 122, 0xFFFACC15);
		for (v in [_popScoreVal, _popAccVal, _popComboVal, _popFpVal]) {
			add(v);
			_popParts.push(v);
		}

		// 5 Colored Judge Pills (real crisp text!)
		var judgeDefs = [
			{lbl: 'SICK', fill: 0x262DE356, rim: 0x882DE356, txt: 0xFF86EFAC},
			{lbl: 'GOOD', fill: 0x2625B5EB, rim: 0x8825B5EB, txt: 0xFF7DD3FC},
			{lbl: 'BAD',  fill: 0x26E6B72B, rim: 0x88E6B72B, txt: 0xFFFDE68A},
			{lbl: 'SHIT', fill: 0x26DC3834, rim: 0x88DC3834, txt: 0xFFFCA5A5},
			{lbl: 'MISS', fill: 0x26A244D5, rim: 0x88A244D5, txt: 0xFFE9D5FF}
		];
		var jpW = 50;
		var jpGap = 4;
		var jpStartX = POP_X + Std.int((POP_W - (jpW * 5 + jpGap * 4)) * 0.5);
		var jpY = POP_Y + 125;
		for (idx in 0...judgeDefs.length)
		{
			var jd = judgeDefs[idx];
			var jx = jpStartX + idx * (jpW + jpGap);
			var jbg = new FlxSprite(jx, jpY);
			var jg = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, jpW, 28, 8, jd.fill, jd.rim, 1.0, 0.12));
			if (jg != null) jbg.loadGraphic(jg);
			jbg.antialiasing = true;
			add(jbg);
			_popParts.push(jbg);

			var jHdr = new FlxText(jx, jpY + 3, jpW, jd.lbl, 8);
			jHdr.setFormat(Paths.font('vcr.ttf'), 8, jd.txt, CENTER);
			add(jHdr);
			_popParts.push(jHdr);

			var jVal = new FlxText(jx, jpY + 13, jpW, '0', 11);
			jVal.setFormat(Paths.font('vcr.ttf'), 11, 0xFFF8FAFC, CENTER);
			add(jVal);
			_popParts.push(jVal);
			_judgeTxts.push(jVal);
		}

		// Watch Replay primary button
		_gfxWatchIdle = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, POP_W - 28, 34, 17, 0x62277AF7, 0xBB60A5FA, 1.15, 0.22));
		_gfxWatchHover = trackBmp(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, POP_W - 28, 34, 17, 0x99277AF7, 0xEE93C5FD, 1.25, 0.28));

		_watchBtnBG = new FlxSprite(POP_X + 14, POP_Y + POP_H - 44);
		if (_gfxWatchIdle != null) _watchBtnBG.loadGraphic(_gfxWatchIdle);
		_watchBtnBG.antialiasing = true;
		add(_watchBtnBG);
		_popParts.push(_watchBtnBG);

		_watchBtnTxt = new FlxText(POP_X + 14, POP_Y + POP_H - 35, POP_W - 28, Language.getPhrase('leaderboard_watch_replay', 'Watch Replay'), 13);
		_watchBtnTxt.setFormat(Paths.font('vcr.ttf'), 13, 0xFFFFFFFF, CENTER);
		add(_watchBtnTxt);
		_popParts.push(_watchBtnTxt);

		syncVisibility();
	}

	function buildTrophyBitmap(sz:Int, col:Int):BitmapData
	{
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		g.beginFill(col, 1.0);
		g.drawRoundRect(sz * 0.24, sz * 0.14, sz * 0.52, sz * 0.42, sz * 0.22, sz * 0.22);
		g.drawRect(sz * 0.44, sz * 0.54, sz * 0.12, sz * 0.22);
		g.drawRoundRect(sz * 0.28, sz * 0.74, sz * 0.44, sz * 0.14, 3, 3);
		g.endFill();
		g.lineStyle(1.4, col, 0.95);
		g.drawCircle(sz * 0.22, sz * 0.34, sz * 0.13);
		g.drawCircle(sz * 0.78, sz * 0.34, sz * 0.13);
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	function buildChevronBitmap(sz:Int, col:Int):BitmapData
	{
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		g.lineStyle(1.8, col, 0.95);
		g.moveTo(1.5, sz * 0.32);
		g.lineTo(sz * 0.5, sz * 0.70);
		g.lineTo(sz - 1.5, sz * 0.32);
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	function buildCloseXBitmap(sz:Int, col:Int):BitmapData
	{
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		g.lineStyle(1.8, col, 0.95);
		g.moveTo(1.5, 1.5);
		g.lineTo(sz - 1.5, sz - 1.5);
		g.moveTo(sz - 1.5, 1.5);
		g.lineTo(1.5, sz - 1.5);
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	function makeColLbl(hx:Float, hy:Float, hw:Int, label:String, align:FlxTextAlign):FlxText
	{
		var t = new FlxText(hx, hy, hw, label, 10);
		t.setFormat(Paths.font('vcr.ttf'), 10, 0xFF94A3B8, align);
		return t;
	}

	function makePopLbl(px:Float, py:Float, label:String):FlxText
	{
		var t = new FlxText(px, py, 120, label, 9);
		t.setFormat(Paths.font('vcr.ttf'), 9, 0xFF94A3B8, LEFT);
		return t;
	}

	function makePopVal(px:Float, py:Float, pw:Int, col:Int):FlxText
	{
		var t = new FlxText(px, py, pw, '-', 14);
		t.setFormat(Paths.font('vcr.ttf'), 14, col, LEFT);
		t.wordWrap = false;
		return t;
	}

	function trackBmp(bmp:BitmapData):FlxGraphic
	{
		if (bmp == null) return null;
		var g = FlxGraphic.fromBitmapData(bmp, false, null, false);
		if (g != null && Paths.isGraphicValid(g))
		{
			g.persist = true;
			_ownedGfxs.push(g);
			return g;
		}
		try { bmp.dispose(); } catch (_:Dynamic) {}
		return null;
	}

	public function setBlurBackdrop(backdrop:BitmapData)
	{
		_blurBackdrop = backdrop;
		refreshAllBlurSlices();
	}

	public function setGlassTint(col:Int)
	{
		_lastTint = col & 0xFFFFFF;
		if (_pillBlurSpr != null) _pillBlurSpr.color = _lastTint;
		if (_boardBlurSpr != null) _boardBlurSpr.color = _lastTint;
		if (_popBlurSpr != null) _popBlurSpr.color = _lastTint;
	}

	public function setHostHidden(hidden:Bool)
	{
		_hostHidden = hidden;
		visible = !_hostHidden && _pendingHash.length > 0;
	}

	public function isMouseOver(cam:FlxCamera):Bool
	{
		if (!visible) return false;
		if (!_expanded) return FlxG.mouse.overlaps(_pillShellSpr, cam);
		if (FlxG.mouse.overlaps(_boardBlurSpr, cam)) return true;
		if (_popOpen && FlxG.mouse.overlaps(_popBlurSpr, cam)) return true;
		return false;
	}

	/**
	 * Do NOT let FlxSpriteGroup.set_visible(true) force every child visible=true;
	 * pill, expanded card, rows, and popover manage their own visibility independently.
	 */
	override function set_visible(Value:Bool):Bool
	{
		visible = Value;
		return Value;
	}

	override public function draw():Void
	{
		if (!visible) return;
		super.draw();
	}

	function getSlice(tag:String, sx:Float, sy:Float, w:Int, h:Int, rad:Float):FlxGraphic
	{
		if (_blurBackdrop == null) return null;
		var key = '${tag}_${Std.int(Math.round(sx))}_${Std.int(Math.round(sy))}';
		var g = _blurSliceCache.get(key);
		if (g != null && !g.isDestroyed) return g;
		var bmp = OnlineUiKit.buildBlurredSliceBitmap(_blurBackdrop, sx, sy, w, h, rad);
		g = trackBmp(bmp);
		if (g != null) _blurSliceCache.set(key, g);
		return g;
	}

	function refreshAllBlurSlices()
	{
		if (_blurBackdrop == null) return;
		var pg = getSlice('pill', x, y, PILL_W, PILL_H, PILL_H * 0.5);
		if (pg != null && _pillBlurSpr != null) { _pillBlurSpr.loadGraphic(pg); _pillBlurSpr.color = _lastTint; }
		var bg = getSlice('board', x, y, _cardW, CARD_H, CARD_RAD);
		if (bg != null && _boardBlurSpr != null) { _boardBlurSpr.loadGraphic(bg); _boardBlurSpr.color = _lastTint; }
		var og = getSlice('pop', x + POP_X, y + POP_Y, POP_W, POP_H, CARD_RAD);
		if (og != null && _popBlurSpr != null) { _popBlurSpr.loadGraphic(og); _popBlurSpr.color = _lastTint; }
	}

	override public function setPosition(X:Float = 0, Y:Float = 0)
	{
		var moved = (Math.abs(X - x) > 0.5 || Math.abs(Y - y) > 0.5);
		super.setPosition(X, Y);
		if (moved) refreshAllBlurSlices();
	}

	function syncVisibility()
	{
		var showPill = !_expanded;
		var showBoard = _expanded;
		var showPop = _expanded && _popOpen && _selectedRow != null;
		for (p in _pillParts) if (p != null) p.visible = showPill;
		for (b in _boardParts) if (b != null) b.visible = showBoard;
		for (o in _popParts) if (o != null) o.visible = showPop;
		if (!showBoard)
		{
			for (i in 0...MAX_ROWS)
			{
				_rowBgs[i].visible = false;
				_rowsRank[i].visible = false;
				_rowsPlayer[i].visible = false;
				_rowsScore[i].visible = false;
				_rowsAcc[i].visible = false;
			}
			_emptyTitleTxt.visible = false;
		}
		else
		{
			renderPageRows();
		}
	}

	public function notifySongChanged(chartHash:String, localAudioHash:String, hasLocalMod:Bool, ?songTitle:String = '')
	{
		var clean = chartHash != null ? chartHash : '';
		_songTitle = songTitle != null ? songTitle : '';
		if (clean == _pendingHash && _localAudioHash == (localAudioHash != null ? localAudioHash : ''))
			return;
		_pendingHash = clean;
		_localAudioHash = localAudioHash != null ? localAudioHash : '';
		_hasLocalMod = hasLocalMod;
		_requested = false;
		_curPage = 1;
		_allRows = [];
		_totalScores = 0;
		_selectedRow = null;
		_popOpen = false;
		_loadingReplay = false;
		visible = !_hostHidden && _pendingHash.length > 0;
		if (_expanded && _pendingHash.length > 0)
		{
			_requested = true;
			fetchLeaderboardData(_pendingHash, 1);
		}
		syncVisibility();
	}

	function openRowPopover(row:CompetitiveScoreRow)
	{
		_selectedRow = row;
		_popOpen = true;
		_loadingReplay = false;
		var pName = row.player != null && row.player.length > 14 ? (row.player.substr(0, 13) + '.') : (row.player != null ? row.player : 'Player');
		_popTitleTxt.text = '$pName - ' + Language.getPhrase('leaderboard_results_suffix', 'Results');
		_popScoreVal.text = Std.string(Std.int(row.score));
		_popAccVal.text = '${row.accuracy}%';
		_popComboVal.text = Std.string(row.maxCombo);
		_popFpVal.text = row.points > 0 ? '+${Std.int(row.points)} FP' : '${Std.int(row.points)} FP';

		_judgeTxts[0].text = Std.string(row.sicks);
		_judgeTxts[1].text = Std.string(row.goods);
		_judgeTxts[2].text = Std.string(row.bads);
		_judgeTxts[3].text = Std.string(row.shits);
		_judgeTxts[4].text = Std.string(row.misses);

		var canWatch = row.hasReplay && row.id != null && row.id.length > 0 && _hasLocalMod;
		_watchBtnBG.alpha = canWatch ? 1.0 : 0.4;
		_watchBtnTxt.alpha = canWatch ? 1.0 : 0.55;
		_watchBtnTxt.text = canWatch
			? Language.getPhrase('leaderboard_watch_replay', 'Watch Replay')
			: Language.getPhrase('leaderboard_no_replay', 'No Replay Available');
		syncVisibility();
	}

	function startWatchReplay()
	{
		if (_loadingReplay || _selectedRow == null || !_selectedRow.hasReplay || _selectedRow.id == null || _selectedRow.id.length == 0 || !_hasLocalMod)
			return;
		_loadingReplay = true;
		_watchBtnTxt.text = Language.getPhrase('leaderboard_loading_replay', 'Loading replay...');
		var targetRow = _selectedRow;
		var reqHash = _pendingHash;
		CompetitiveClient.fetchReplayAsync(targetRow.id, function(rep:Dynamic, rErr:String) {
			if (_destroyed || reqHash != _pendingHash) return;
			_loadingReplay = false;
			if (rErr != null || rep == null)
			{
				_watchBtnTxt.text = Language.getPhrase('leaderboard_replay_unavailable', 'Replay unavailable');
				return;
			}
			_watchBtnTxt.text = Language.getPhrase('leaderboard_watch_replay', 'Watch Replay');
			if (_onWatchReplay != null)
				_onWatchReplay(targetRow, rep);
		});
	}

	public function tick(elapsed:Float, songPosMs:Float)
	{
		CompetitiveClient.pollMainCallbacks();
		visible = !_hostHidden && _pendingHash.length > 0;
		if (!visible) return;

		var camRef:FlxCamera = (cameras != null && cameras.length > 0) ? cameras[0] : camera;

		if (!_expanded)
		{
			var pHov = FlxG.mouse.overlaps(_pillShellSpr, camRef);
			if (pHov != _pillHover)
			{
				_pillHover = pHov;
				_pillShellSpr.loadGraphic(pHov ? _gfxPillHover : _gfxPillIdle);
			}
			if (FlxG.mouse.justPressed && pHov)
			{
				_expanded = true;
				_popOpen = false;
				_selectedRow = null;
				if (!_requested || _loadedHash != _pendingHash)
				{
					_requested = true;
					fetchLeaderboardData(_pendingHash, 1);
				}
				syncVisibility();
			}
			return;
		}

		// Expanded leaderboard interactions
		var canPrev = _curPage > 1;
		var canNext = (_curPage * MAX_ROWS < _totalScores || _curPage * MAX_ROWS < _allRows.length);
		var pHov = canPrev && FlxG.mouse.overlaps(_prevBtnBG, camRef);
		var nHov = canNext && FlxG.mouse.overlaps(_nextBtnBG, camRef);
		var xHov = FlxG.mouse.overlaps(_closeBtnBG, camRef);

		if (pHov != _prevHov) { _prevHov = pHov; _prevBtnBG.loadGraphic(pHov ? _gfxMiniHover : _gfxMiniIdle); }
		if (nHov != _nextHov) { _nextHov = nHov; _nextBtnBG.loadGraphic(nHov ? _gfxMiniHover : _gfxMiniIdle); }
		if (xHov != _closeHov) { _closeHov = xHov; _closeBtnBG.loadGraphic(xHov ? _gfxCloseHover : _gfxCloseIdle); }

		_prevBtnBG.alpha = canPrev ? 1.0 : 0.35;
		_prevBtnTxt.alpha = canPrev ? 1.0 : 0.35;
		_nextBtnBG.alpha = canNext ? 1.0 : 0.35;
		_nextBtnTxt.alpha = canNext ? 1.0 : 0.35;

		// Row hover highlight
		var newHovRow = -1;
		var startIdx = (_curPage - 1) * MAX_ROWS;
		for (i in 0...MAX_ROWS)
		{
			if (startIdx + i >= _allRows.length) break;
			if (_rowBgs[i].visible && FlxG.mouse.overlaps(_rowBgs[i], camRef))
			{
				newHovRow = i;
				break;
			}
		}
		if (newHovRow != _hoveredRow)
		{
			_hoveredRow = newHovRow;
			renderPageRows();
		}

		// Popover controls
		var popXHov = false;
		var wHov = false;
		if (_popOpen && _selectedRow != null)
		{
			popXHov = FlxG.mouse.overlaps(_popCloseBG, camRef);
			if (popXHov != _popCloseHov) { _popCloseHov = popXHov; _popCloseBG.loadGraphic(popXHov ? _gfxCloseHover : _gfxCloseIdle); }
			var canWatch = !_loadingReplay && _selectedRow.hasReplay && _selectedRow.id != null && _selectedRow.id.length > 0 && _hasLocalMod;
			wHov = canWatch && FlxG.mouse.overlaps(_watchBtnBG, camRef);
			if (wHov != _watchHov) { _watchHov = wHov; _watchBtnBG.loadGraphic(wHov ? _gfxWatchHover : _gfxWatchIdle); }
		}

		if (FlxG.mouse.justPressed)
		{
			if (xHov)
			{
				_expanded = false;
				_popOpen = false;
				_selectedRow = null;
				_hoveredRow = -1;
				syncVisibility();
			}
			else if (_popOpen && popXHov)
			{
				_popOpen = false;
				_selectedRow = null;
				syncVisibility();
			}
			else if (_popOpen && wHov)
			{
				startWatchReplay();
			}
			else if (pHov)
			{
				_curPage--;
				renderPageRows();
			}
			else if (nHov)
			{
				_curPage++;
				if ((_curPage - 1) * MAX_ROWS >= _allRows.length && _allRows.length < _totalScores)
					fetchLeaderboardData(_pendingHash, Std.int(Math.floor((_curPage - 1) * MAX_ROWS / 20)) + 1);
				else
					renderPageRows();
			}
			else if (newHovRow >= 0 && startIdx + newHovRow < _allRows.length)
			{
				var clicked:CompetitiveScoreRow = cast _allRows[startIdx + newHovRow];
				openRowPopover(clicked);
			}
		}
	}

	function renderPageRows()
	{
		for (i in 0...MAX_ROWS)
		{
			_rowBgs[i].visible = false;
			_rowsRank[i].visible = false;
			_rowsPlayer[i].visible = false;
			_rowsScore[i].visible = false;
			_rowsAcc[i].visible = false;
		}
		if (!_expanded)
		{
			_emptyTitleTxt.visible = false;
			return;
		}
		var maxPages = _totalScores > 0 ? Std.int(Math.ceil(_totalScores / MAX_ROWS)) : 1;
		_pageTxt.text = 'P${_curPage}/${maxPages}';
		if (_allRows.length == 0)
		{
			_emptyTitleTxt.visible = true;
			return;
		}
		_emptyTitleTxt.visible = false;

		var startIdx = (_curPage - 1) * MAX_ROWS;
		for (i in 0...MAX_ROWS)
		{
			var dataIdx = startIdx + i;
			if (dataIdx >= _allRows.length) break;
			var row:CompetitiveScoreRow = cast _allRows[dataIdx];
			var name = row.player != null && row.player.length > 13 ? (row.player.substr(0, 12) + '.') : row.player;
			var spdTag = row.playbackRate > 1.01 ? '+' : (row.playbackRate < 0.99 ? '-' : '');
			var isGlobalFirst = (dataIdx == 0);
			var isHov = (i == _hoveredRow);

			_rowBgs[i].loadGraphic(isGlobalFirst
				? (isHov ? _gfxRowFirstHover : _gfxRowFirst)
				: (isHov ? _gfxRowHover : _gfxRowEven));
			_rowBgs[i].visible = isGlobalFirst || isHov || (i % 2 == 0);

			_rowsRank[i].text = '${dataIdx + 1}';
			_rowsRank[i].color = isGlobalFirst ? 0xFFFACC15 : 0xFF94A3B8;
			_rowsRank[i].visible = true;

			_rowsPlayer[i].text = name;
			_rowsPlayer[i].color = isGlobalFirst ? 0xFFFEF08A : 0xFFE2E8F0;
			_rowsPlayer[i].visible = true;

			_rowsScore[i].text = '${Std.int(row.points)}FP$spdTag/${Std.int(row.score)}';
			_rowsScore[i].color = isGlobalFirst ? 0xFFFDE68A : 0xFFCBD5E1;
			_rowsScore[i].visible = true;

			_rowsAcc[i].text = '${row.accuracy}%';
			_rowsAcc[i].color = isGlobalFirst ? 0xFF4ADE80 : 0xFF86EFAC;
			_rowsAcc[i].visible = true;
		}
	}

	function fetchLeaderboardData(hash:String, serverPage:Int)
	{
		_loadedHash = hash;
		if (serverPage == 1)
		{
			_allRows = [];
			_totalScores = 0;
			_emptyTitleTxt.text = Language.getPhrase('leaderboard_loading', 'LOADING...');
			_pageTxt.text = '...';
			renderPageRows();
		}

		CompetitiveClient.fetchLeaderboardAsync(hash, serverPage, 0, function(res:Dynamic, err:String) {
			if (_destroyed || hash != _pendingHash) return;
			if (err != null || res == null || !Std.isOfType(res.scores, Array))
			{
				_emptyTitleTxt.text = Language.getPhrase('leaderboard_offline', 'OFFLINE');
				_pageTxt.text = '0/0';
				renderPageRows();
				return;
			}
			var scores:Array<Dynamic> = cast res.scores;
			_totalScores = res.total != null ? Std.int(res.total) : scores.length;
			var offset = (serverPage - 1) * 20;
			for (i in 0...scores.length)
				_allRows[offset + i] = scores[i];

			_emptyTitleTxt.text = Language.getPhrase('leaderboard_empty', 'NO SCORES YET');
			renderPageRows();
		});
	}

	override function destroy()
	{
		_destroyed = true;
		super.destroy();
		for (g in _ownedGfxs)
			Paths.destroyGraphic(g);
		_ownedGfxs = [];
		_blurSliceCache.clear();
		_blurBackdrop = null;
	}
}
