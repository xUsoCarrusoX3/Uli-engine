package online.states;

import backend.ClientPrefs;
import backend.ModImporter;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import haxe.crypto.Sha256;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;
import online.OnlineManager;
import online.OnlineServerInfo;
import online.OnlineServerInfo.ServerModSource;
import online.OnlineUiKit;
import online.competitive.CompetitiveClient;
import online.mods.CustomModInstaller;
import online.mods.GameBananaClient;
import online.mods.GameBananaClient.GBModSummary;
import online.substates.ModDownloadFilesSubState;
import online.substates.OnlineConfirmSubState;
import online.substates.OnlineUnlockCodeSubState;

using StringTools;

/**
 * Miuix translucent Downloader supporting both catalog browsing and direct mirror links (including Google Drive).
 */
@:access(online.competitive.CompetitiveClient)
class GameBananaBrowserState extends MusicBeatState
{
	var _returnToOnline:Bool;
	var _returnToFreeplay:Bool;
	var _searchInput:MiuixInputField;
	var _gridGroup:FlxGroup;
	var _gridCam:FlxCamera = null;
	var _gridItems:Array<{obj:flixel.FlxObject, baseY:Float}> = [];
	var _gridScrollY:Float = 0;
	var _gridMaxScroll:Float = 0;
	var _gridDragActive:Bool = false;
	var _gridDragStartY:Float = 0;
	var _gridDragStartScroll:Float = 0;
	var _gridDragMoved:Bool = false;
	var _iconCache:Map<String, BitmapData> = new Map();
	var _catBtns:Array<MiuixButton> = [];
	var _sortBtns:Array<MiuixButton> = [];
	var _sourceGroup:FlxGroup;
	var _sourceBtns:Array<MiuixButton> = [];
	var _sourceBtnMap:Array<Int> = [];
	var _unlockBtn:MiuixButton = null;
	var _serverSources:Array<ServerModSource> = [];
	var _activeServerSourceIdx:Int = -1;
	var _serverCardMeta:Array<{downloadUrl:String, sha256:String, pageUrl:String}> = [];
	var _hintTxt:FlxText = null;
	var _prevOnServerInfoUpdated:Void->Void = null;
	var _statusTxt:FlxText;
	var _pageTxt:FlxText;
	var _prevBtn:MiuixButton;
	var _nextBtn:MiuixButton;
	var _headerPrevBtn:MiuixButton;
	var _headerNextBtn:MiuixButton;

	var _mods:Array<GBModSummary> = [];
	var _page:Int = 1;
	var _sortIdx:Int = 0;
	var _catIdx:Int = 0;
	var _loading:Bool = false;
	var _destroyed:Bool = false;
	var _toastTxt:FlxText;
	var _toastTimer:Float = 0;
	var _activeBadgeTxt:FlxText;
	var _focusCatCursor:Int = 0;

	public function new(returnToOnline:Bool = false, initialCatIdx:Int = 0, returnToFreeplay:Bool = false)
	{
		super();
		_returnToOnline = returnToOnline;
		_returnToFreeplay = returnToFreeplay;
		if (initialCatIdx >= 0 && initialCatIdx < GameBananaClient.CATEGORIES.length)
			_catIdx = initialCatIdx;
	}

	function makeFrostedRect(x:Float, y:Float, w:Int, h:Int, radius:Float = 14, tint:Int = 0xB8181C28, rim:Int = 0x33FFFFFF):FlxSprite
	{
		var bmp = MiuixUI.makeRoundedBitmap(w, h, tint, radius, rim, 1.0);
		var sp = new FlxSprite(x, y);
		sp.loadGraphic(bmp);
		sp.antialiasing = true;
		sp.scrollFactor.set();
		return sp;
	}

	static inline function iconSegDist(px:Float, py:Float, ax:Float, ay:Float, bx:Float, by:Float):Float
	{
		var vx = bx - ax;
		var vy = by - ay;
		var wx = px - ax;
		var wy = py - ay;
		var denom = vx * vx + vy * vy;
		var t = denom > 0.0001 ? Math.max(0.0, Math.min(1.0, (wx * vx + wy * vy) / denom)) : 0.0;
		var dx = px - (ax + vx * t);
		var dy = py - (ay + vy * t);
		return Math.sqrt(dx * dx + dy * dy);
	}

	function getDownloadIconBmp(col:Int = 0xFFFFFF, size:Int = 16):BitmapData
	{
		var key = 'dl_' + StringTools.hex(col, 6) + '_' + size;
		if (_iconCache.exists(key)) return _iconCache.get(key);
		var pw = size * 2;
		var bmp = new BitmapData(pw, pw, true, 0x00000000);
		var s = pw / 16.0;
		var strokeHalf = 1.08 * s;
		var r0 = (col >> 16) & 0xFF;
		var g0 = (col >> 8) & 0xFF;
		var b0 = col & 0xFF;
		bmp.lock();
		for (py in 0...pw)
		{
			for (px in 0...pw)
			{
				var x = px + 0.5;
				var y = py + 0.5;
				var d = Math.min(
					iconSegDist(x, y, 8.0 * s, 2.2 * s, 8.0 * s, 10.1 * s),
					Math.min(
						iconSegDist(x, y, 4.7 * s, 7.1 * s, 8.0 * s, 10.4 * s),
						Math.min(
							iconSegDist(x, y, 8.0 * s, 10.4 * s, 11.3 * s, 7.1 * s),
							Math.min(
								iconSegDist(x, y, 2.6 * s, 10.8 * s, 2.6 * s, 13.0 * s),
								Math.min(
									iconSegDist(x, y, 2.6 * s, 13.0 * s, 13.4 * s, 13.0 * s),
									iconSegDist(x, y, 13.4 * s, 13.0 * s, 13.4 * s, 10.8 * s)
								)
							)
						)
					)
				);
				var cov = Math.max(0.0, Math.min(1.0, strokeHalf - d + 0.5));
				if (cov > 0.004)
					bmp.setPixel32(px, py, (Std.int(Math.min(255, Math.round(cov * 255))) << 24) | (r0 << 16) | (g0 << 8) | b0);
			}
		}
		bmp.unlock();
		_iconCache.set(key, bmp);
		return bmp;
	}

	function getHeartIconBmp(col:Int = 0xFB7185, size:Int = 16):BitmapData
	{
		var key = 'hf_' + StringTools.hex(col, 6) + '_' + size;
		if (_iconCache.exists(key)) return _iconCache.get(key);
		var pw = size * 2;
		var bmp = new BitmapData(pw, pw, true, 0x00000000);
		var r0 = (col >> 16) & 0xFF;
		var g0 = (col >> 8) & 0xFF;
		var b0 = col & 0xFF;
		// Implicit heart SDF supersampled 2x2 per pixel for smooth anti-aliased edges on Linux & Android
		bmp.lock();
		for (py in 0...pw)
		{
			for (px in 0...pw)
			{
				var inside = 0;
				for (sy in 0...2)
				{
					for (sx in 0...2)
					{
						var u = ((px + (sx + 0.5) * 0.5) / pw - 0.5) * 2.55;
						var v = (0.47 - (py + (sy + 0.5) * 0.5) / pw) * 2.65;
						var t = u * u + v * v - 1.0;
						if (t * t * t - u * u * v * v * v <= 0.0)
							inside++;
					}
				}
				if (inside > 0)
				{
					var ai = Std.int(Math.round((inside / 4.0) * 255));
					bmp.setPixel32(px, py, (ai << 24) | (r0 << 16) | (g0 << 8) | b0);
				}
			}
		}
		bmp.unlock();
		_iconCache.set(key, bmp);
		return bmp;
	}

	function makeRoundedThumbBitmap(src:BitmapData, targetW:Int, targetH:Int, topRadius:Float = 17, fadeToCol:Int = 0x161B26):BitmapData
	{
		var out = new BitmapData(targetW, targetH, true, 0x00000000);
		var sh = new Shape();
		if (src != null && src.width > 0 && src.height > 0)
		{
			var sc = Math.max(targetW / src.width, targetH / src.height);
			var dw = src.width * sc;
			var dh = src.height * sc;
			var mat = new Matrix();
			mat.scale(sc, sc);
			mat.translate((targetW - dw) * 0.5, (targetH - dh) * 0.5);
			sh.graphics.beginBitmapFill(src, mat, false, true);
		}
		else
		{
			sh.graphics.beginFill(MiuixUI.isDarkMode ? 0x1F2636 : 0xDFE5EE, 1.0);
		}
		sh.graphics.drawRoundRectComplex(0, 0, targetW, targetH, topRadius, topRadius, 0, 0);
		sh.graphics.endFill();

		// Subtle bottom vignette so artwork blends smoothly into the frosted glass card body
		var gm = new Matrix();
		gm.createGradientBox(targetW, targetH * 0.48, Math.PI * 0.5, 0, targetH * 0.52);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [fadeToCol, fadeToCol], [0.0, MiuixUI.isDarkMode ? 0.85 : 0.45], [0, 255], gm);
		sh.graphics.drawRect(0, targetH * 0.52, targetW, targetH * 0.48);
		sh.graphics.endFill();

		out.draw(sh, null, null, null, null, true);
		return out;
	}

	static inline final GRID_TOP_Y:Float = 166;
	static inline final GRID_BOT_PAD:Float = 62;

	function isPointInGridViewport(screenX:Float, screenY:Float):Bool
	{
		return screenY >= GRID_TOP_Y && screenY <= FlxG.height - GRID_BOT_PAD && screenX >= 0 && screenX <= FlxG.width;
	}

	function addGridItem(obj:flixel.FlxObject, baseY:Float)
	{
		if (_gridCam != null) obj.cameras = [_gridCam];
		_gridGroup.add(obj);
		_gridItems.push({obj: obj, baseY: baseY});
	}

	function applyGridScroll(newY:Float)
	{
		var clamped = Math.max(0.0, Math.min(_gridMaxScroll, newY));
		_gridScrollY = clamped;
		for (entry in _gridItems)
		{
			if (entry != null && entry.obj != null && entry.obj.exists)
				entry.obj.y = entry.baseY - _gridScrollY;
		}
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		persistentUpdate = true;

		// Soft Miuix dark/light ambient gradient backdrop (reuses tiny GPU textures)
		var bg = new FlxSprite().makeGraphic(1, 1, MiuixUI.isDarkMode ? 0xFF0C101A : 0xFFEEF2F8, false);
		bg.setGraphicSize(FlxG.width, FlxG.height);
		bg.updateHitbox();
		bg.scrollFactor.set();
		add(bg);

		add(OnlineUiKit.makeGlowOrb(-120, -140, 520, 0xFF277AF7, 0.16, null));
		add(OnlineUiKit.makeGlowOrb(FlxG.width - 360, FlxG.height - 320, 480, 0xFF8B5CF6, 0.14, null));

		// Top frosted Miuix glass header
		var hdrTint = MiuixUI.isDarkMode ? 0xB4151B28 : 0xD2FFFFFF;
		var rimCol = MiuixUI.isDarkMode ? 0x36FFFFFF : 0x26000000;
		add(makeFrostedRect(20, 12, FlxG.width - 40, 50, 18, hdrTint, rimCol));

		add(new MiuixButton(
			30, 20, 88, 34,
			'← Back',
			goBack,
			MiuixUI.isDarkMode ? 0x2BFFFFFF : 0x16000000,
			MiuixUI.isDarkMode ? 0x45FFFFFF : 0x28000000,
			MiuixUI.COL_ON_SURFACE, 17, 13
		));

		add(MiuixUI.makeText(132, 24, 150, 'Downloader', 19, MiuixUI.COL_ON_SURFACE, true, LEFT));
		_sourceGroup = new FlxGroup();
		add(_sourceGroup);
		_activeBadgeTxt = MiuixUI.makeText(FlxG.width - 280, 28, 150, '', 11, MiuixUI.COL_PRIMARY, true, RIGHT);
		add(_activeBadgeTxt);
		_hintTxt = MiuixUI.makeText(FlxG.width - 480, 28, 346, 'Paste a mod URL or Drive file/folder link', 11, MiuixUI.COL_SUMMARY, false, RIGHT);
		add(_hintTxt);

		// Header page arrows (clean replacement for removed Q/E hotkeys)
		_headerPrevBtn = new MiuixButton(
			FlxG.width - 118, 20, 38, 34,
			'<',
			function() { if (!_loading && _page > 1) { _page--; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x28FFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 17, 15
		);
		add(_headerPrevBtn);

		_headerNextBtn = new MiuixButton(
			FlxG.width - 72, 20, 38, 34,
			'>',
			function() { if (!_loading) { _page++; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x28FFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 17, 15
		);
		add(_headerNextBtn);

		rebuildSourceTabs();
		_prevOnServerInfoUpdated = OnlineServerInfo.onUpdated;
		OnlineServerInfo.onUpdated = function() {
			if (_prevOnServerInfoUpdated != null) _prevOnServerInfoUpdated();
			if (!_destroyed) rebuildSourceTabs();
		};
		if (!OnlineManager.isLanMode && OnlineServerInfo.current == null && (OnlineServerInfo.liveModSources == null || OnlineServerInfo.liveModSources.length == 0))
			OnlineServerInfo.fetchAsync(OnlineManager.getConnectedHttpBaseUrl());

		// Search row
		_searchInput = new MiuixInputField(20, 70, FlxG.width - 158, 42, '', 'Search mods, or paste a mod / Google Drive file or folder...', 13);
		_searchInput.onSubmit = function() triggerSearch(true);
		add(_searchInput);

		add(new MiuixButton(
			FlxG.width - 128, 70, 108, 42,
			'Search',
			function() triggerSearch(true),
			MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 16, 13
		));

		// Filter strip (larger pill chips for PC & touch)
		var fx:Float = 20;
		var fy:Float = 122;
		for (i in 0...GameBananaClient.CATEGORIES.length)
		{
			var cat = GameBananaClient.CATEGORIES[i];
			var bw = Math.max(66, cat.label.length * 8.4 + 26);
			var idx = i;
			var btn = new MiuixButton(
				fx, fy, Std.int(bw), 34,
				cat.label,
				function() {
					_catIdx = idx;
					_focusCatCursor = idx;
					refreshFilterStyles();
					clearSearchIfDirectLink();
					_page = 1;
					fetchPage();
				},
				MiuixUI.isDarkMode ? 0x8A1A202E : 0xB8FFFFFF,
				MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 17, 12
			);
			_catBtns.push(btn);
			add(btn);
			fx += bw + 7;
		}

		// Sort buttons aligned right
		var sx:Float = FlxG.width - 20;
		var iSort = GameBananaClient.SORTS.length - 1;
		while (iSort >= 0)
		{
			var sInfo = GameBananaClient.SORTS[iSort];
			var sbw = 84;
			sx -= sbw;
			var sIdx = iSort;
			var sBtn = new MiuixButton(
				sx, fy, sbw, 34,
				sInfo.label,
				function() {
					_sortIdx = sIdx;
					refreshFilterStyles();
					clearSearchIfDirectLink();
					_page = 1;
					fetchPage();
				},
				MiuixUI.isDarkMode ? 0x8A1A202E : 0xB8FFFFFF,
				MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 17, 12
			);
			_sortBtns.insert(0, sBtn);
			add(sBtn);
			sx -= 7;
			iSort--;
		}
		refreshFilterStyles();

		// Clipped sub-viewport camera for smooth card scrolling under frosted header & footer
		var gridH = Std.int(FlxG.height - GRID_TOP_Y - GRID_BOT_PAD);
		_gridCam = new FlxCamera(0, Std.int(GRID_TOP_Y), FlxG.width, gridH, 1.0);
		_gridCam.bgColor = 0x00000000;
		FlxG.cameras.add(_gridCam, false);

		_gridGroup = new FlxGroup();
		add(_gridGroup);

		// Frosted floating footer pagination dock
		var dockW = 312;
		var dockX = (FlxG.width - dockW) * 0.5;
		add(makeFrostedRect(dockX, FlxG.height - 54, dockW, 44, 22, hdrTint, rimCol));
		_prevBtn = new MiuixButton(
			dockX + 8, FlxG.height - 48, 92, 32,
			'← Prev',
			function() { if (!_loading && _page > 1) { _page--; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x26FFFFFF : 0x16000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 16, 12
		);
		add(_prevBtn);

		_pageTxt = MiuixUI.makeText(dockX + 100, FlxG.height - 42, dockW - 200, 'Page 1', 12, MiuixUI.COL_ON_SURFACE, true, CENTER);
		add(_pageTxt);

		_nextBtn = new MiuixButton(
			dockX + dockW - 100, FlxG.height - 48, 92, 32,
			'Next →',
			function() { if (!_loading) { _page++; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x26FFFFFF : 0x16000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 16, 12
		);
		add(_nextBtn);

		_statusTxt = MiuixUI.makeText(24, FlxG.height - 40, Std.int(dockX - 36), 'Loading catalog...', 11, MiuixUI.COL_SUMMARY, false, LEFT);
		add(_statusTxt);

		_toastTxt = MiuixUI.makeText(Std.int(dockX + dockW + 14), FlxG.height - 40, Std.int(FlxG.width - dockX - dockW - 34), '', 11, MiuixUI.COL_SUCCESS, true, RIGHT);
		add(_toastTxt);

		if (_activeServerSourceIdx >= 0) refreshFilterStyles();
		triggerSearch(true);
	}

	function isSourceVisible(src:ServerModSource):Bool
	{
		if (src == null) return false;
		if (src.unlockHash == null || src.unlockHash.length == 0) return true;
		return ClientPrefs.isModSourceUnlocked(src.id);
	}

	function openExternalSource(src:ServerModSource)
	{
		if (src == null) return;
		var targetUrl = GameBananaClient.sanitizeExternalMirrorUrl(src.searchUrl);
		if (targetUrl.length == 0)
		{
			if (_toastTxt != null) { _toastTxt.text = 'Invalid external site URL.'; _toastTimer = 4.0; }
			return;
		}
		var baseWarn = (src.warning != null && src.warning.trim().length > 0)
			? src.warning.trim()
			: 'You are about to open an external website in an isolated window. Downloads will import into mods/ automatically.';
		var body = baseWarn + '\n\n' + targetUrl;
		openSubState(new OnlineConfirmSubState(
			src.label + ' (External Site)',
			body,
			'OK',
			function(ok:Bool) {
				if (!ok || _destroyed) return;
				openSubState(new ModDownloadFilesSubState(0, src.label, targetUrl, onModInstalled, null, targetUrl, src.saveUrlContains != null ? src.saveUrlContains : ''));
			},
			'Cancel',
			true
		));
	}

	function openUnlockDialog()
	{
		openSubState(new OnlineUnlockCodeSubState(
			'Unlock',
			'Enter a code to unlock a server repository.',
			function(rawCode:String):String {
				var norm = rawCode.trim().toLowerCase();
				var digest = Sha256.encode(norm);
				var unlockedNames:Array<String> = [];
				for (src in _serverSources)
				{
					if (src == null || src.unlockHash == null || src.unlockHash.length != 64) continue;
					if (src.unlockHash == digest)
					{
						ClientPrefs.unlockModSource(src.id);
						unlockedNames.push(src.label);
					}
				}
				if (unlockedNames.length == 0)
					return 'Invalid code.';
				rebuildSourceTabs();
				if (!_destroyed && _toastTxt != null)
				{
					_toastTxt.text = 'Unlocked: ' + unlockedNames.join(', ');
					_toastTimer = 4.5;
				}
				return '';
			}
		));
	}

	function rebuildSourceTabs()
	{
		if (_sourceGroup == null) return;
		var members = _sourceGroup.members;
		if (members != null)
		{
			for (i in 0...members.length)
				if (members[i] != null) try { members[i].destroy(); } catch (_:Dynamic) {}
		}
		_sourceGroup.clear();
		_sourceBtns = [];
		_sourceBtnMap = [];
		_unlockBtn = null;

		_serverSources = OnlineServerInfo.getModSources();
		if (_activeServerSourceIdx >= _serverSources.length || (_activeServerSourceIdx >= 0 && !isSourceVisible(_serverSources[_activeServerSourceIdx])))
			_activeServerSourceIdx = -1;

		var hasLocked = false;
		var hasVisible = false;
		for (src in _serverSources)
		{
			if (isSourceVisible(src)) hasVisible = true;
			else hasLocked = true;
		}
		if (_hintTxt != null) _hintTxt.visible = (!hasVisible && !hasLocked);

		if (hasVisible || hasLocked)
		{
			var sxTab:Float = 256;
			var gbBtn = new MiuixButton(
				sxTab, 21, 108, 32,
				'GameBanana',
				function() {
					_activeServerSourceIdx = -1;
					_page = 1;
					refreshFilterStyles();
					fetchPage();
				},
				MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
				MiuixUI.COL_PRIMARY,
				MiuixUI.COL_ON_SURFACE, 16, 11
			);
			_sourceBtns.push(gbBtn);
			_sourceBtnMap.push(-1);
			_sourceGroup.add(gbBtn);
			sxTab += 115;

			for (si in 0..._serverSources.length)
			{
				var src = _serverSources[si];
				if (!isSourceVisible(src)) continue;
				if (sxTab > FlxG.width - 310) break;
				if (src.replaceDefault && src.kind != 'external_site' && _activeServerSourceIdx < 0)
					_activeServerSourceIdx = si;
				var sbw = Std.int(Math.min(136, Math.max(72, src.label.length * 8.4 + 26)));
				var capSi = si;
				var capSrc = src;
				var srcBtn = new MiuixButton(
					sxTab, 21, sbw, 32,
					src.label,
					function() {
						if (capSrc.kind == 'external_site')
						{
							openExternalSource(capSrc);
							return;
						}
						_activeServerSourceIdx = capSi;
						_page = 1;
						refreshFilterStyles();
						fetchPage();
					},
					MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
					MiuixUI.COL_PRIMARY,
					MiuixUI.COL_ON_SURFACE, 16, 11
				);
				_sourceBtns.push(srcBtn);
				_sourceBtnMap.push(si);
				_sourceGroup.add(srcBtn);
				sxTab += sbw + 7;
			}

			if (hasLocked && sxTab <= FlxG.width - 280)
			{
				_unlockBtn = new MiuixButton(
					sxTab, 21, 82, 32,
					'Unlock',
					openUnlockDialog,
					MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
					MiuixUI.COL_PRIMARY,
					MiuixUI.COL_ON_SURFACE, 16, 11
				);
				_sourceGroup.add(_unlockBtn);
			}
		}
		refreshFilterStyles();
	}

	function refreshFilterStyles()
	{
		var inServerSrc = (_activeServerSourceIdx >= 0 && _activeServerSourceIdx < _serverSources.length);
		for (i in 0..._sourceBtns.length)
		{
			var mappedIdx = (i < _sourceBtnMap.length) ? _sourceBtnMap[i] : -1;
			var act = (mappedIdx == -1 ? !inServerSrc : mappedIdx == _activeServerSourceIdx);
			_sourceBtns[i].setColors(
				act ? 0xFF277AF7 : (MiuixUI.isDarkMode ? 0x28FFFFFF : 0x18000000),
				act ? MiuixUI.COL_PRIMARY_HOVER : MiuixUI.COL_CARD_HOVER,
				act ? FlxColor.WHITE : MiuixUI.COL_SUMMARY
			);
		}
		for (i in 0..._catBtns.length)
		{
			_catBtns[i].visible = _catBtns[i].active = !inServerSrc;
			var act = (i == _catIdx);
			_catBtns[i].setColors(
				act ? 0xFF277AF7 : (MiuixUI.isDarkMode ? 0x8A1A202E : 0xB8FFFFFF),
				act ? MiuixUI.COL_PRIMARY_HOVER : MiuixUI.COL_CARD_HOVER,
				act ? FlxColor.WHITE : MiuixUI.COL_SUMMARY
			);
		}
		for (i in 0..._sortBtns.length)
		{
			_sortBtns[i].visible = _sortBtns[i].active = !inServerSrc;
			var act = (i == _sortIdx);
			_sortBtns[i].setColors(
				act ? 0xFF277AF7 : (MiuixUI.isDarkMode ? 0x8A1A202E : 0xB8FFFFFF),
				act ? MiuixUI.COL_PRIMARY_HOVER : MiuixUI.COL_CARD_HOVER,
				act ? FlxColor.WHITE : MiuixUI.COL_SUMMARY
			);
		}
	}

	function clearSearchIfDirectLink()
	{
		if (_searchInput == null || _searchInput.text == null) return;
		var raw = _searchInput.text.trim();
		if (raw.length == 0) return;
		if (GameBananaClient.sanitizeGoogleDriveFolderUrl(raw).length > 0
			|| GameBananaClient.sanitizeGoogleDriveUrl(raw).length > 0
			|| GameBananaClient.extractModIdFromUrl(raw) > 0
			|| GameBananaClient.isExternalBrowserMirrorUrl(raw))
		{
			_searchInput.text = '';
		}
	}

	function triggerSearch(resetPage:Bool)
	{
		var raw = (_searchInput != null && _searchInput.text != null) ? _searchInput.text.trim() : '';

		// Direct Google Drive folder link
		var driveFolderUrl = GameBananaClient.sanitizeGoogleDriveFolderUrl(raw);
		if (driveFolderUrl.length > 0)
		{
			openSubState(new ModDownloadFilesSubState(0, 'Google Drive Folder', driveFolderUrl, onModInstalled));
			return;
		}

		// Direct Google Drive single-file link
		var driveUrl = GameBananaClient.sanitizeGoogleDriveUrl(raw);
		if (driveUrl.length > 0)
		{
			var fileId = GameBananaClient.extractGoogleDriveFileId(driveUrl);
			_statusTxt.text = 'Starting Google Drive download...';
			_statusTxt.color = MiuixUI.COL_PRIMARY;
			GameBananaClient.startGoogleDriveDownload(
				driveUrl,
				'Drive ' + fileId.substr(0, 8),
				onModInstalled,
				function(err:String) {
					if (!_destroyed && _statusTxt != null)
					{
						_statusTxt.text = 'Download failed: ' + err;
						_statusTxt.color = MiuixUI.COL_ERROR;
					}
				}
			);
			return;
		}

		// Direct catalog mod URL
		var directId = GameBananaClient.extractModIdFromUrl(raw);
		if (directId > 0)
		{
			openSubState(new ModDownloadFilesSubState(directId, 'Mod #$directId', raw, onModInstalled));
			return;
		}

		// Any other http/https download mirror (MediaFire, MEGA, Gofile, Pixeldrain, etc.)
		if (GameBananaClient.isExternalBrowserMirrorUrl(raw))
		{
			var extUrl = GameBananaClient.sanitizeExternalMirrorUrl(raw);
			var hostLbl = GameBananaClient.getMirrorHostLabel(extUrl);
			openSubState(new ModDownloadFilesSubState(0, hostLbl + ' (Beta)', extUrl, onModInstalled));
			return;
		}
		if (resetPage) _page = 1;
		refreshFilterStyles();
		fetchPage();
	}

	function fetchPage()
	{
		if (_loading) return;
		_loading = true;
		_statusTxt.text = 'Loading page $_page...';
		_statusTxt.color = MiuixUI.COL_SUMMARY;
		_pageTxt.text = 'Page $_page';

		if (_activeServerSourceIdx >= 0 && _activeServerSourceIdx < _serverSources.length)
		{
			fetchServerSourcePage(_serverSources[_activeServerSourceIdx], (_searchInput != null && _searchInput.text != null) ? _searchInput.text.trim() : '');
			return;
		}
		_serverCardMeta = [];
		var raw = (_searchInput != null && _searchInput.text != null) ? _searchInput.text.trim() : '';
		var queryParts:Array<String> = [];
		var sortIdx = _sortIdx;
		var catId = GameBananaClient.CATEGORIES[_catIdx].id;
		var collectionId = '';

		if (raw.length > 0)
		{
			for (w in raw.split(' '))
			{
				if (w.startsWith('sort:'))
				{
					var sv = w.substr(5).toLowerCase();
					if (sv == 'new' || sv == 'newest') sortIdx = 1;
					else if (sv == 'updated' || sv == 'update') sortIdx = 2;
					else sortIdx = 0;
				}
				else if (w.startsWith('category:'))
				{
					var cid = Std.parseInt(w.substr(9));
					if (cid != null && cid > 0) catId = cid;
				}
				else if (w.startsWith('collection:'))
				{
					collectionId = w.substr(11);
				}
				else if (w.length > 0)
				{
					queryParts.push(w);
				}
			}
		}

		var q = queryParts.join(' ');
		GameBananaClient.searchMods(q, _page, sortIdx, catId, collectionId, function(mods:Array<GBModSummary>, err:String) {
			_loading = false;
			if (_destroyed) return;
			if (err != null || mods == null)
			{
				_statusTxt.text = 'Error: ' + (err != null ? err : 'No response');
				_statusTxt.color = MiuixUI.COL_ERROR;
				destroyGrid();
				return;
			}
			_mods = mods;
			if (mods.length == 0)
			{
				_statusTxt.text = 'No mods found.';
				destroyGrid();
				return;
			}
			var note = (q.length > 0 && catId > 0) ? '  (Text search scans all FNF mods)' : '';
			_statusTxt.text = 'Showing ${mods.length} results' + note;
			_statusTxt.color = MiuixUI.COL_SUMMARY;
			rebuildGrid();
		});
	}

	function destroyGrid()
	{
		_gridItems = [];
		_gridScrollY = 0;
		_gridMaxScroll = 0;
		if (_gridGroup == null) return;
		var members = _gridGroup.members;
		if (members != null)
		{
			for (i in 0...members.length)
			{
				var m = members[i];
				if (m != null)
					try { m.destroy(); } catch (_:Dynamic) {}
			}
		}
		_gridGroup.clear();
	}

	function rebuildGrid()
	{
		destroyGrid();
		// Concept B: spacious 4-column Miuix frosted-glass grid with split Download + Heart row
		var cols = 4;
		var gapX = 14;
		var gapY = 14;
		var padX = 20;
		var topY:Float = 4;
		var availW = FlxG.width - padX * 2;
		var cardW = Std.int((availW - gapX * (cols - 1)) / cols);
		var cardH = 232;
		var cardRadius:Float = 18;
		var isDark = MiuixUI.isDarkMode;
		var cardTint = isDark ? 0xB2151B28 : 0xD8FFFFFF;
		var rimCol = isDark ? 0x32FFFFFF : 0x22000000;
		var thumbFadeCol = isDark ? 0x151B28 : 0xFFFFFF;
		var thumbW = cardW - 2;
		var thumbH = 128;
		var dlIconBmp = getDownloadIconBmp(0xFFFFFF, 16);
		var heartIconBmp = getHeartIconBmp(0xFB7185, 15);

		var totalRows = Std.int(Math.ceil(_mods.length / cols));
		var contentH = topY + totalRows * cardH + Math.max(0, totalRows - 1) * gapY + 8;
		var viewH = FlxG.height - GRID_TOP_Y - GRID_BOT_PAD;
		_gridMaxScroll = Math.max(0.0, contentH - viewH);

		for (i in 0..._mods.length)
		{
			var mod = _mods[i];
			var col = i % cols;
			var row = Std.int(i / cols);
			var cx:Float = padX + col * (cardW + gapX);
			var cy:Float = topY + row * (cardH + gapY);

			var cardBg = makeFrostedRect(cx, cy, cardW, cardH, cardRadius, cardTint, rimCol);
			addGridItem(cardBg, cy);

			var thumb = new FlxSprite(cx + 1, cy + 1);
			thumb.loadGraphic(makeRoundedThumbBitmap(null, thumbW, thumbH, cardRadius - 1, thumbFadeCol));
			thumb.antialiasing = true;
			thumb.scrollFactor.set();
			addGridItem(thumb, cy + 1);

			if (mod.thumbUrl != null && mod.thumbUrl.length > 0)
			{
				var capThumb = thumb;
				var capW = thumbW;
				var capH = thumbH;
				var capRad = cardRadius - 1;
				var capFade = thumbFadeCol;
				GameBananaClient.loadThumb(mod.thumbUrl, function(bmp) {
					if (_destroyed || capThumb == null || !capThumb.exists || bmp == null) return;
					try
					{
						var rounded = makeRoundedThumbBitmap(bmp, capW, capH, capRad, capFade);
						capThumb.loadGraphic(rounded);
						capThumb.updateHitbox();
					}
					catch (_:Dynamic) {}
				});
			}

			var nameStr = mod.name.length > 34 ? (mod.name.substr(0, 32) + '..') : mod.name;
			var titleTxt = MiuixUI.makeText(cx + 12, cy + 135, cardW - 24, nameStr, 13, MiuixUI.COL_ON_SURFACE, true, LEFT);
			addGridItem(titleTxt, cy + 135);

			var catLabel = mod.category.length > 0 ? mod.category : 'Mod';
			if (mod.version.length > 0)
			{
				var cleanVer = mod.version.trim();
				if (cleanVer.toLowerCase().startsWith('v')) cleanVer = cleanVer.substr(1);
				if (cleanVer.length > 0) catLabel += ' · v$cleanVer';
			}
			var metaTxt = MiuixUI.makeText(cx + 12, cy + 157, cardW - 24, catLabel, 10, MiuixUI.COL_SUMMARY, false, LEFT);
			addGridItem(metaTxt, cy + 157);

			// Action row: primary Download pill + read-only likes badge (only when mod has likes)
			var rowY = cy + cardH - 48;
			var rowH = 38;
			var btnGap = 8;
			var hasLikes = mod.likes > 0;
			var likesStr = hasLikes ? Std.string(mod.likes) : '';
			var likesW = hasLikes ? Std.int(Math.max(66, Math.min(84, 34 + likesStr.length * 9))) : 0;
			var dlW = hasLikes ? (cardW - 20 - likesW - btnGap) : (cardW - 20);
			var dlX = cx + 10;
			var likesX = dlX + dlW + btnGap;

			var capMod = mod;
			var metaIdx = i;
			var isServerSrc = (_activeServerSourceIdx >= 0 && metaIdx < _serverCardMeta.length);
			var sMeta = isServerSrc ? _serverCardMeta[metaIdx] : null;
			var btnLbl = isServerSrc ? (sMeta.downloadUrl.length > 0 ? 'Install' : 'Open') : 'Download';

			var dlBtn = new MiuixButton(
				dlX, rowY, dlW, rowH,
				'    ' + btnLbl,
				function() {
					var ptr = MiuixUI.getPointerPos();
					if (!isPointInGridViewport(ptr.x, ptr.y) || _gridDragMoved) return;
					if (isServerSrc && sMeta != null)
					{
						if (sMeta.downloadUrl.length > 0)
						{
							CustomModInstaller.promptAndInstall(openSubState, sMeta.downloadUrl, sMeta.sha256, capMod.name, function(msg) {
								if (!_destroyed && _toastTxt != null) { _toastTxt.text = msg; _toastTimer = 4.5; }
							});
						}
						else if (sMeta.pageUrl.length > 0)
						{
							var targetUrl = sMeta.pageUrl;
							var isTrusted = GameBananaClient.isTrustedModHostUrl(targetUrl);
							var warnBody = isTrusted
								? ('Open external mod link?\n' + targetUrl)
								: ('Caution: Unrecognized external site.\nVerify the source before downloading:\n' + targetUrl);
							openSubState(new OnlineConfirmSubState(
								capMod.name,
								warnBody,
								'Continue',
								function(ok:Bool) {
									if (ok) openSubState(new ModDownloadFilesSubState(0, capMod.name, targetUrl, onModInstalled));
								},
								'Cancel',
								!isTrusted
							));
						}
					}
					else
					{
						openSubState(new ModDownloadFilesSubState(capMod.id, capMod.name, capMod.profileUrl, onModInstalled));
					}
				},
				MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 14, 13, _gridCam
			);
			addGridItem(dlBtn, rowY);

			var dlIconShift:Float = btnLbl.length * 3.8 + 14.0;
			var dlIcon = new FlxSprite(dlX + (dlW * 0.5) - dlIconShift, rowY + (rowH - 16) * 0.5);
			dlIcon.loadGraphic(dlIconBmp);
			dlIcon.setGraphicSize(16, 16);
			dlIcon.updateHitbox();
			dlIcon.antialiasing = true;
			dlIcon.scrollFactor.set();
			addGridItem(dlIcon, rowY + (rowH - 16) * 0.5);

			if (hasLikes)
			{
				var likesBg = makeFrostedRect(likesX, rowY, likesW, rowH, 14, isDark ? 0x22FFFFFF : 0x14000000, isDark ? 0x2EFFFFFF : 0x1E000000);
				addGridItem(likesBg, rowY);

				var textW = likesStr.length * 8.0;
				var groupW = 15.0 + 6.0 + textW;
				var startX = likesX + (likesW - groupW) * 0.5;

				var heartIconSpr = new FlxSprite(startX, rowY + (rowH - 15) * 0.5);
				heartIconSpr.loadGraphic(heartIconBmp);
				heartIconSpr.setGraphicSize(15, 15);
				heartIconSpr.updateHitbox();
				heartIconSpr.antialiasing = true;
				heartIconSpr.scrollFactor.set();
				addGridItem(heartIconSpr, rowY + (rowH - 15) * 0.5);

				var likesNumTxt = MiuixUI.makeText(startX + 20, rowY + Math.floor((rowH - 16) * 0.5), Std.int(likesW - (startX - likesX) - 20), likesStr, 12, MiuixUI.COL_ON_SURFACE, true, LEFT);
				addGridItem(likesNumTxt, rowY + Math.floor((rowH - 16) * 0.5));
			}
		}
		applyGridScroll(0);
	}

	function fetchServerSourcePage(src:ServerModSource, query:String)
	{
		#if sys
		var resolved = OnlineServerInfo.resolveModSourceUrl(src.searchUrl);
		if (resolved.length == 0)
		{
			_loading = false;
			_statusTxt.text = 'Invalid server source URL.';
			_statusTxt.color = MiuixUI.COL_ERROR;
			destroyGrid();
			return;
		}
		var sep = resolved.indexOf('?') >= 0 ? '&' : '?';
		var fullUrl = resolved + sep + 'q=' + StringTools.urlEncode(query) + '&page=' + _page;
		sys.thread.Thread.create(function() {
			var res = CompetitiveClient.httpRequest('GET', fullUrl, '', 12.0);
			CompetitiveClient.queueMain(function() {
				if (_destroyed) return;
				_loading = false;
				if (res.error.length > 0 || res.status < 200 || res.status >= 300)
				{
					_statusTxt.text = 'Server source error: ' + (res.error.length > 0 ? res.error : ('HTTP ' + res.status));
					_statusTxt.color = MiuixUI.COL_ERROR;
					destroyGrid();
					return;
				}
				var parsed:Dynamic = try haxe.Json.parse(res.body) catch (_:Dynamic) null;
				var rawList:Array<Dynamic> = null;
				if (parsed != null && Std.isOfType(parsed, Array)) rawList = cast parsed;
				else if (parsed != null && parsed.mods != null && Std.isOfType(parsed.mods, Array)) rawList = cast parsed.mods;
				else if (parsed != null && parsed.results != null && Std.isOfType(parsed.results, Array)) rawList = cast parsed.results;
				if (rawList == null)
				{
					_statusTxt.text = 'Server source returned invalid JSON.';
					_statusTxt.color = MiuixUI.COL_ERROR;
					destroyGrid();
					return;
				}
				var mods:Array<GBModSummary> = [];
				var metas:Array<{downloadUrl:String, sha256:String, pageUrl:String}> = [];
				for (item in rawList)
				{
					if (mods.length >= 15) break;
					if (item == null) continue;
					var nm = item.name != null ? Std.string(item.name).trim() : (item.title != null ? Std.string(item.title).trim() : '');
					if (nm.length == 0) continue;
					var rawDl = item.downloadUrl != null ? Std.string(item.downloadUrl).trim() : '';
					var dlParsed = rawDl.length > 0 ? CustomModInstaller.parseHttpsUrl(rawDl) : null;
					var rawSha = item.sha256 != null ? Std.string(item.sha256).trim() : '';
					var cleanSha = CustomModInstaller.validateSha256(rawSha);
					if (rawSha.length > 0 && cleanSha.length != 64) dlParsed = null;
					var rawPg = item.pageUrl != null ? Std.string(item.pageUrl).trim() : (item.profileUrl != null ? Std.string(item.profileUrl).trim() : (item.mirrorUrl != null ? Std.string(item.mirrorUrl).trim() : ''));
					var safePg = (rawPg.startsWith('https://')) ? GameBananaClient.sanitizeExternalMirrorUrl(rawPg) : '';
					var rawThumb = item.thumbUrl != null ? Std.string(item.thumbUrl).trim() : '';
					var safeThumb = (rawThumb.startsWith('https://')) ? rawThumb : '';
					var author = item.author != null ? Std.string(item.author).trim() : (item.owner != null ? Std.string(item.owner).trim() : src.label);
					mods.push({
						id: item.id != null ? Std.int(Std.parseFloat(Std.string(item.id))) : 0,
						name: nm.substr(0, 64),
						category: (item.category != null && Std.string(item.category).trim().length > 0) ? Std.string(item.category).substr(0, 24) : author.substr(0, 24),
						version: item.version != null ? Std.string(item.version).substr(0, 16) : '',
						thumbUrl: safeThumb,
						profileUrl: safePg,
						likes: item.likes != null ? Std.int(Std.parseFloat(Std.string(item.likes))) : 0
					});
					metas.push({
						downloadUrl: dlParsed != null ? dlParsed.cleanUrl : '',
						sha256: (dlParsed != null && cleanSha.length == 64) ? cleanSha : '',
						pageUrl: safePg
					});
				}
				_mods = mods;
				_serverCardMeta = metas;
				if (mods.length == 0)
				{
					_statusTxt.text = 'No mods returned by ${src.label}.';
					destroyGrid();
					return;
				}
				_statusTxt.text = '${src.label}: ${mods.length} results (downloads prompt & verify host)';
				_statusTxt.color = MiuixUI.COL_SUMMARY;
				rebuildGrid();
			});
		});
		#else
		_loading = false;
		_statusTxt.text = 'Server sources unavailable on this target.';
		_statusTxt.color = MiuixUI.COL_ERROR;
		#end
	}

	function onModInstalled(folderName:String)
	{
		if (FlxG.state != this || _toastTxt == null || !_toastTxt.exists) return;
		_toastTxt.text = 'Installed: $folderName';
		_toastTimer = 4.5;
	}

	function goBack()
	{
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
		if (_returnToFreeplay)
			MusicBeatState.switchState(new states.FreeplayState());
		else if (_returnToOnline)
			MusicBeatState.switchState(online.OnlineManager.room != null ? new online.states.OnlineRoomState() : new online.states.OnlineMenuState());
		else
			MusicBeatState.switchState(new states.ModsMenuState());
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		GameBananaClient.pollMainCallbacks();
		ModImporter.pollMainThreadCallbacks();

		if (_toastTimer > 0)
		{
			_toastTimer -= elapsed;
			if (_toastTimer <= 0 && _toastTxt != null) _toastTxt.text = '';
		}
		if (_activeBadgeTxt != null)
		{
			var dlCnt = GameBananaClient.getActiveDownloadCount();
			_activeBadgeTxt.text = dlCnt > 0 ? ('Downloading: ' + dlCnt) : '';
		}

		if (subState != null) return;

		// Smooth grid scrolling (mouse wheel + touch drag inside clipped viewport)
		if (_gridMaxScroll > 0.5)
		{
			var wheel = MiuixUI.getPointerWheel();
			var ptr = MiuixUI.getPointerPos();
			if (wheel != 0 && isPointInGridViewport(ptr.x, ptr.y))
				applyGridScroll(_gridScrollY - wheel * 52.0);
			if (FlxG.mouse.justPressed && isPointInGridViewport(ptr.x, ptr.y))
			{
				_gridDragActive = true;
				_gridDragStartY = ptr.y;
				_gridDragStartScroll = _gridScrollY;
				_gridDragMoved = false;
			}
			else if (_gridDragActive && FlxG.mouse.pressed)
			{
				var dy = _gridDragStartY - ptr.y;
				if (Math.abs(dy) > 8.0) _gridDragMoved = true;
				if (_gridDragMoved) applyGridScroll(_gridDragStartScroll + dy);
			}
			else if (_gridDragActive)
			{
				_gridDragActive = false;
				_gridDragMoved = false;
			}
		}
		else
		{
			_gridDragActive = false;
			_gridDragMoved = false;
		}

		var typing = (_searchInput != null && _searchInput.input != null && backend.ui.PsychUIInputText.focusOn == _searchInput.input);
		if (!typing)
		{
			if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				goBack();
			}
			else if (FlxG.keys.justPressed.TAB && !_loading && _activeServerSourceIdx < 0)
			{
				var dir = FlxG.keys.pressed.SHIFT ? -1 : 1;
				_focusCatCursor = (_focusCatCursor + dir + GameBananaClient.CATEGORIES.length) % GameBananaClient.CATEGORIES.length;
				_catIdx = _focusCatCursor;
				refreshFilterStyles();
				triggerSearch(true);
			}
			else if (!_loading && (FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.Q) && _page > 1)
			{
				_page--;
				fetchPage();
			}
			else if (!_loading && (FlxG.keys.justPressed.RIGHT || FlxG.keys.justPressed.E))
			{
				_page++;
				fetchPage();
			}
		}
	}

	override function destroy()
	{
		_destroyed = true;
		OnlineServerInfo.onUpdated = _prevOnServerInfoUpdated;
		_prevOnServerInfoUpdated = null;
		destroyGrid();
		if (_gridCam != null)
		{
			try { FlxG.cameras.remove(_gridCam, true); } catch (_:Dynamic) {}
			_gridCam = null;
		}
		for (bmp in _iconCache)
			if (bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
		_iconCache.clear();
		super.destroy();
		GameBananaClient.clearThumbCache();
		#if cpp
		cpp.vm.Gc.run(true);
		cpp.vm.Gc.compact();
		backend.Native.trimProcessMemory();
		#end
	}
}
