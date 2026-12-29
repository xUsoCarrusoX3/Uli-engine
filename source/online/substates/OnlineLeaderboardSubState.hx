package online.substates;

import backend.Language;
import backend.MusicBeatSubstate;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineUiKit;
import online.competitive.CompetitiveClient;

using StringTools;

class OnlineLeaderboardSubState extends MusicBeatSubstate
{
	static inline final VISIBLE_ROWS:Int = 12;
	static inline final ROW_H:Int = 32;
	static inline final ROW_GAP:Int = 3;
	static inline final SERVER_PAGE_SIZE:Int = 25;

	var _camModal:FlxCamera;
	var _rowsGroup:FlxGroup;
	var _closing:Bool = false;

	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 880;
	var _mh:Int = 584;
	var _listX:Float = 0;
	var _listY:Float = 0;
	var _listW:Int = 0;

	var _category:String = 'all';
	var _page:Int = 1;
	var _total:Int = 0;
	var _scrollOffset:Int = 0;
	var _loading:Bool = false;
	var _errorMsg:String = '';
	var _players:Array<Dynamic> = [];
	var _rowHits:Array<{bg:FlxSprite, player:String}> = [];
	var _fetchGen:Int = 0;

	var _catBtn:MiuixButton;
	var _prevBtn:MiuixButton;
	var _nextBtn:MiuixButton;
	var _pageTxt:FlxText;
	var _stateTxt:FlxText;
	var _scrollHintTxt:FlxText;
	var _hoveredIdx:Int = -1;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new()
	{
		super();
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		persistentUpdate = true;

		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var dark = OnlineUiKit.isDarkMode;
		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = dark ? 0.56 : 0.36;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_mw = Std.int(Math.min(920, FlxG.width - 64));
		_mh = Std.int(Math.min(584, FlxG.height - 52));
		_mx = Math.floor((FlxG.width - _mw) * 0.5);
		_my = Math.floor((FlxG.height - _mh) * 0.5);

		var panelBg = dark ? 0xE6111622 : 0xF5F4F6FA;
		var panelBorder = dark ? 0x4AFFFFFF : 0x280F172A;
		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, panelBg, 24, panelBorder, 1.2, false, _camModal));

		var iconSpr = new FlxSprite(_mx + 26, _my + 20).loadGraphic(makeBarsIcon(24, dark ? 0xFFFCD34D : 0xFFD97706));
		iconSpr.antialiasing = true;
		iconSpr.scrollFactor.set();
		iconSpr.cameras = [_camModal];
		add(iconSpr);

		add(MiuixUI.makeText(_mx + 58, _my + 16, 360, tr('leaderboard_global_title', 'Leaderboard'), 23, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		add(MiuixUI.makeText(_mx + 58, _my + 44, 490,
			tr('leaderboard_global_sub', 'Click a player to view profile  ·  Arrows to change page'),
			11, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal));

		var closeW = 86;
		var closeX = _mx + _mw - 24 - closeW;
		var closeBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(closeX, _my + 20, closeW, 34, tr('online_close', 'Close'), finish,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, _camModal),
			12
		);
		add(closeBtn);

		var catW = 148;
		var catX = closeX - 10 - catW;
		_catBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(catX, _my + 20, catW, 34, formatCatLabel(), cycleCategory,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, _camModal),
			12
		);
		add(_catBtn);

		_listX = _mx + 24;
		_listY = _my + 98;
		_listW = _mw - 48;

		add(OnlineUiKit.makeDivider(_listX, _my + 70, _listW, OnlineUiKit.BORDER_SUBTLE, _camModal));

		// Column headers
		var colY = _my + 76;
		add(MiuixUI.makeText(_listX + 10, colY, 58, '#', 11, OnlineUiKit.TXT_MUTED, true, CENTER, _camModal));
		add(MiuixUI.makeText(_listX + 82, colY, _listW - 350, tr('leaderboard_col_player', 'PLAYER'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
		add(MiuixUI.makeText(_listX + _listW - 266, colY, 76, tr('leaderboard_col_plays', 'PLAYS'), 11, OnlineUiKit.TXT_MUTED, true, RIGHT, _camModal));
		add(MiuixUI.makeText(_listX + _listW - 186, colY, 80, tr('leaderboard_col_acc', 'ACC'), 11, OnlineUiKit.TXT_MUTED, true, RIGHT, _camModal));
		add(MiuixUI.makeText(_listX + _listW - 98, colY, 84, 'FP', 11, OnlineUiKit.TXT_MUTED, true, RIGHT, _camModal));

		_rowsGroup = new FlxGroup();
		add(_rowsGroup);

		_stateTxt = MiuixUI.makeText(_listX, _listY + 150, _listW, '', 14, OnlineUiKit.TXT_SECONDARY, true, CENTER, _camModal);
		add(_stateTxt);

		// Footer pagination
		var footY = _my + _mh - 48;
		add(OnlineUiKit.makeDivider(_listX, footY - 10, _listW, OnlineUiKit.BORDER_SUBTLE, _camModal));

		var navW = 104;
		var midW = 128;
		var rowW = navW * 2 + midW + 24;
		var navX = _mx + Math.floor((_mw - rowW) * 0.5);

		_prevBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(navX, footY, navW, 32, '< ' + tr('online_prev', 'Prev'), function() changePage(-1),
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, _camModal),
			11
		);
		add(_prevBtn);

		_pageTxt = MiuixUI.makeText(navX + navW + 12, footY + 7, midW, 'Page 1', 12, OnlineUiKit.TXT_PRIMARY, true, CENTER, _camModal);
		add(_pageTxt);

		_nextBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(navX + navW + midW + 24, footY, navW, 32, tr('online_next', 'Next') + ' >', function() changePage(1),
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, _camModal),
			11
		);
		add(_nextBtn);

		_scrollHintTxt = MiuixUI.makeText(_listX + _listW - 180, footY + 9, 178, '', 10, OnlineUiKit.TXT_MUTED, false, RIGHT, _camModal);
		add(_scrollHintTxt);

		fetchCurrentPage();
	}

	function formatCatLabel():String
	{
		return switch (_category)
		{
			case 'week': '< ' + tr('leaderboard_weekly', 'Weekly') + ' >';
			case 'month': '< ' + tr('leaderboard_monthly', 'Monthly') + ' >';
			default: '< ' + tr('leaderboard_all_time', 'All Time') + ' >';
		};
	}

	function cycleCategory()
	{
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
		_category = switch (_category)
		{
			case 'all': 'week';
			case 'week': 'month';
			default: 'all';
		};
		if (_catBtn != null) _catBtn.setText(formatCatLabel());
		_page = 1;
		_scrollOffset = 0;
		fetchCurrentPage();
	}

	function changePage(delta:Int)
	{
		var maxPage = getTotalPages();
		var next = Std.int(Math.max(1, Math.min(maxPage, _page + delta)));
		if (next == _page) return;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
		_page = next;
		_scrollOffset = 0;
		fetchCurrentPage();
	}

	function getTotalPages():Int
	{
		return (_total > 0) ? Math.ceil(_total / SERVER_PAGE_SIZE) : 1;
	}

	function fetchCurrentPage()
	{
		_loading = true;
		_errorMsg = '';
		_hoveredIdx = -1;
		var gen = ++_fetchGen;
		rebuildRows();
		CompetitiveClient.fetchTopPlayersAsync(_page, _category, function(res:Dynamic, err:String)
		{
			if (_closing || !exists || !alive || gen != _fetchGen) return;
			_loading = false;
			if (err != null && err.length > 0)
			{
				_errorMsg = err;
				_players = [];
				_total = 0;
			}
			else if (res != null && Std.isOfType(res.players, Array))
			{
				_players = cast res.players;
				_total = res.total != null ? Std.int(res.total) : _players.length;
				_scrollOffset = 0;
			}
			else
			{
				_players = [];
				_total = 0;
				_errorMsg = tr('leaderboard_offline', 'Unavailable');
			}
			rebuildRows();
		});
	}

	function rebuildRows()
	{
		if (_rowsGroup == null) return;
		_rowsGroup.clear();
		_rowHits = [];
		_hoveredIdx = -1;

		var maxPage = getTotalPages();
		if (_pageTxt != null)
			_pageTxt.text = tr('leaderboard_page_of', 'Page ' + _page + ' / ' + maxPage, [_page, maxPage]);

		if (_loading)
		{
			_stateTxt.visible = true;
			_stateTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
			_stateTxt.text = tr('leaderboard_loading', 'Loading rankings...');
			if (_scrollHintTxt != null) _scrollHintTxt.text = '';
			return;
		}
		if (_errorMsg.length > 0)
		{
			_stateTxt.visible = true;
			_stateTxt.color = OnlineUiKit.ACCENT_RED_TXT;
			_stateTxt.text = _errorMsg;
			if (_scrollHintTxt != null) _scrollHintTxt.text = '';
			return;
		}
		if (_players.length == 0)
		{
			_stateTxt.visible = true;
			_stateTxt.color = OnlineUiKit.TXT_MUTED;
			_stateTxt.text = tr('leaderboard_empty', 'No ranked players yet');
			if (_scrollHintTxt != null) _scrollHintTxt.text = '';
			return;
		}

		_stateTxt.visible = false;
		var dark = OnlineUiKit.isDarkMode;
		var meLow = OnlineManager.isLoggedIn() ? OnlineManager.getNickname().trim().toLowerCase() : '';
		var maxScroll = Std.int(Math.max(0, _players.length - VISIBLE_ROWS));
		if (_scrollOffset > maxScroll) _scrollOffset = maxScroll;
		if (_scrollOffset < 0) _scrollOffset = 0;

		if (_scrollHintTxt != null)
			_scrollHintTxt.text = maxScroll > 0 ? ('Scroll: ' + (_scrollOffset + 1) + '-' + Std.int(Math.min(_players.length, _scrollOffset + VISIBLE_ROWS)) + ' / ' + _players.length) : '';

		var endIdx = Std.int(Math.min(_players.length, _scrollOffset + VISIBLE_ROWS));
		for (idx in _scrollOffset...endIdx)
		{
			var pl = _players[idx];
			if (pl == null) continue;
			var visI = idx - _scrollOffset;
			var ry = _listY + visI * (ROW_H + ROW_GAP);
			var rankNum = ((_page - 1) * SERVER_PAGE_SIZE) + idx + 1;
			var pName = pl.player != null ? Std.string(pl.player) : '?';
			var isMe = (meLow.length > 0 && pName.toLowerCase() == meLow);
			var pts = pl.points != null ? Std.int(Math.floor(Std.parseFloat(Std.string(pl.points)))) : 0;
			var plays = pl.plays != null ? Std.int(pl.plays) : 0;
			var avgAcc = pl.avgAccuracy != null ? Std.parseFloat(Std.string(pl.avgAccuracy)) : 0.0;
			if (Math.isNaN(avgAcc)) avgAcc = 0.0;

			var baseFill = isMe
				? (dark ? 0x36277AF7 : 0x26277AF7)
				: (dark ? ((visI % 2 == 0) ? 0x1AFFFFFF : 0x0FFFFFFF) : ((visI % 2 == 0) ? 0x80FFFFFF : 0x48FFFFFF));
			var borderCol = isMe ? OnlineUiKit.ACCENT_BLUE : (dark ? 0x14FFFFFF : 0x160F172A);
			var rowBg = OnlineUiKit.makeGlassPanel(_listX, ry, _listW, ROW_H, baseFill, 10, borderCol, isMe ? 1.5 : 1.0, false, _camModal);
			_rowsGroup.add(rowBg);
			_rowHits.push({bg: rowBg, player: pName});

			// Rank badge (gold / silver / bronze for top 3)
			if (rankNum <= 3)
			{
				var badgeCol = (rankNum == 1) ? 0xFFF59E0B : ((rankNum == 2) ? 0xFF94A3B8 : 0xFFB45309);
				var badgeBg = MiuixUI.makeRoundedSprite(_listX + 14, ry + 6, 46, 20, badgeCol, 10, 0, 0, _camModal);
				_rowsGroup.add(badgeBg);
				_rowsGroup.add(MiuixUI.makeText(_listX + 14, ry + 8, 46, Std.string(rankNum), 11, (rankNum == 1) ? 0xFF1A1200 : 0xFFFFFFFF, true, CENTER, _camModal));
			}
			else
			{
				_rowsGroup.add(MiuixUI.makeText(_listX + 10, ry + 8, 54, Std.string(rankNum), 12, OnlineUiKit.TXT_MUTED, true, CENTER, _camModal));
			}

			var isBan = (pl.banned == true);
			var nameCol = isBan
				? 0xFFFCA5A5
				: (isMe
					? OnlineUiKit.ACCENT_BLUE_TXT
					: ((rankNum == 1) ? (dark ? 0xFFFCD34D : 0xFFB45309) : OnlineUiKit.TXT_PRIMARY));
			_rowsGroup.add(MiuixUI.makeText(_listX + 82, ry + 8, _listW - 416, pName, 13, nameCol, true, LEFT, _camModal));
			if (isBan)
			{
				var banX = _listX + 82 + Math.min(_listW - 420, pName.length * 8.4 + 14);
				_rowsGroup.add(MiuixUI.makeRoundedSprite(banX, ry + 8, 56, 17, 0x38EF4444, 8, 0xAAEF4444, 1.0, _camModal));
				_rowsGroup.add(MiuixUI.makeText(banX, ry + 10, 56, 'BANNED', 8, 0xFFFCA5A5, true, CENTER, _camModal));
			}
			_rowsGroup.add(MiuixUI.makeText(_listX + _listW - 266, ry + 9, 76, Std.string(plays), 12, OnlineUiKit.TXT_SECONDARY, false, RIGHT, _camModal));
			_rowsGroup.add(MiuixUI.makeText(_listX + _listW - 186, ry + 9, 80, (Math.round(avgAcc * 100) / 100) + '%', 12, OnlineUiKit.TXT_SECONDARY, false, RIGHT, _camModal));
			_rowsGroup.add(MiuixUI.makeText(_listX + _listW - 98, ry + 8, 84, formatCommaInt(pts), 13, isMe ? OnlineUiKit.ACCENT_BLUE_TXT : OnlineUiKit.TXT_PRIMARY, true, RIGHT, _camModal));
		}
	}

	static function formatCommaInt(n:Int):String
	{
		var neg = n < 0;
		var s = Std.string(neg ? -n : n);
		var out = '';
		var len = s.length;
		for (i in 0...len)
		{
			if (i > 0 && (len - i) % 3 == 0) out += ',';
			out += s.charAt(i);
		}
		return neg ? ('-' + out) : out;
	}

	static function makeBarsIcon(sz:Int = 24, col:Int = 0xFFFCD34D):flixel.graphics.FlxGraphic
	{
		var key = '__uli_lb_bars_${sz}_${StringTools.hex(col & 0xFFFFFF, 6)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var sc = 2;
		var s = sz * sc;
		var bmp = new openfl.display.BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var rgb = col & 0xFFFFFF;
		var heights = [0.46, 0.92, 0.64];
		var xs = [0.14, 0.40, 0.66];
		for (i in 0...3)
		{
			var bw = s * 0.20;
			var bh = s * 0.72 * heights[i];
			g.beginFill(rgb, 1.0);
			g.drawRoundRect(s * xs[i], s * 0.86 - bh, bw, bh, bw * 0.35, bw * 0.35);
			g.endFill();
		}
		bmp.draw(sh, null, null, null, null, true);
		var out = new openfl.display.BitmapData(sz, sz, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return @:privateAccess OnlineUiKit.storeGraphic(key, out);
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		close();
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	override function destroy()
	{
		_closing = true;
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
		super.destroy();
		MiuixUI.clearCache();
		OnlineUiKit.clearCache();
	}

	override function update(elapsed:Float)
	{
		#if mobile
		if (touchPad != null && touchPad.visible)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end
		if (subState != null)
		{
			if (persistentUpdate) super.update(elapsed);
			return;
		}
		super.update(elapsed);
		OnlineManager.poll();

		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			finish();
			return;
		}
		if (FlxG.keys.justPressed.LEFT)
		{
			changePage(-1);
			return;
		}
		if (FlxG.keys.justPressed.RIGHT)
		{
			changePage(1);
			return;
		}

		var maxScroll = Std.int(Math.max(0, _players.length - VISIBLE_ROWS));
		if (maxScroll > 0)
		{
			var nextScroll = _scrollOffset;
			if (FlxG.mouse.wheel != 0)
				nextScroll -= FlxG.mouse.wheel > 0 ? 2 : -2;
			if (FlxG.keys.justPressed.UP) nextScroll--;
			if (FlxG.keys.justPressed.DOWN) nextScroll++;
			nextScroll = Std.int(Math.max(0, Math.min(maxScroll, nextScroll)));
			if (nextScroll != _scrollOffset)
			{
				_scrollOffset = nextScroll;
				rebuildRows();
			}
		}

		var nextHover = -1;
		for (i in 0..._rowHits.length)
		{
			var bg = _rowHits[i].bg;
			if (bg != null && FlxG.mouse.overlaps(bg, _camModal))
			{
				nextHover = i;
				break;
			}
		}
		if (nextHover != _hoveredIdx)
		{
			if (_hoveredIdx >= 0 && _hoveredIdx < _rowHits.length)
				_rowHits[_hoveredIdx].bg.alpha = 1.0;
			_hoveredIdx = nextHover;
			if (_hoveredIdx >= 0 && _hoveredIdx < _rowHits.length)
				_rowHits[_hoveredIdx].bg.alpha = 0.78;
		}
		if (_hoveredIdx >= 0 && FlxG.mouse.justPressed)
		{
			var targetUser = _rowHits[_hoveredIdx].player;
			if (targetUser != null && targetUser.length > 0 && targetUser != '?')
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.45);
				openSubState(new OnlineUserProfileSubState(targetUser, false, null, function() {}));
			}
		}
	}
}
