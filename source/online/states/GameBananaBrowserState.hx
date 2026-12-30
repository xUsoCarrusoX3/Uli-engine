package online.states;

import backend.ModImporter;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineServerInfo;
import online.OnlineServerInfo.ServerModSource;
import online.OnlineUiKit;
import online.competitive.CompetitiveClient;
import online.mods.CustomModInstaller;
import online.mods.GameBananaClient;
import online.mods.GameBananaClient.GBModSummary;
import online.substates.ModDownloadFilesSubState;
import online.substates.OnlineConfirmSubState;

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
	var _catBtns:Array<MiuixButton> = [];
	var _sortBtns:Array<MiuixButton> = [];
	var _sourceBtns:Array<MiuixButton> = [];
	var _serverSources:Array<ServerModSource> = [];
	var _activeServerSourceIdx:Int = -1;
	var _serverCardMeta:Array<{downloadUrl:String, sha256:String, pageUrl:String}> = [];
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
		var hdrTint = MiuixUI.isDarkMode ? 0xB0161B26 : 0xCCFFFFFF;
		var rimCol = MiuixUI.isDarkMode ? 0x34FFFFFF : 0x26000000;
		add(makeFrostedRect(20, 14, FlxG.width - 40, 48, 16, hdrTint, rimCol));

		add(new MiuixButton(
			30, 22, 78, 32,
			'Back',
			goBack,
			MiuixUI.isDarkMode ? 0x30FFFFFF : 0x18000000,
			MiuixUI.isDarkMode ? 0x48FFFFFF : 0x2A000000,
			MiuixUI.COL_ON_SURFACE, 10, 12
		));

		add(MiuixUI.makeText(124, 26, 260, 'Downloader', 18, MiuixUI.COL_ON_SURFACE, true, LEFT));
		_serverSources = OnlineServerInfo.getModSources();
		if (_serverSources.length > 0)
		{
			var sxTab:Float = 248;
			var gbBtn = new MiuixButton(
				sxTab, 23, 98, 30,
				'GameBanana',
				function() {
					_activeServerSourceIdx = -1;
					_page = 1;
					refreshFilterStyles();
					fetchPage();
				},
				MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
				MiuixUI.COL_PRIMARY,
				MiuixUI.COL_ON_SURFACE, 9, 10
			);
			_sourceBtns.push(gbBtn);
			add(gbBtn);
			sxTab += 104;
			for (si in 0..._serverSources.length)
			{
				if (sxTab > FlxG.width - 240) break;
				var src = _serverSources[si];
				if (src.replaceDefault && _activeServerSourceIdx < 0)
					_activeServerSourceIdx = si;
				var sbw = Std.int(Math.min(130, Math.max(66, src.label.length * 8 + 22)));
				var capSi = si;
				var srcBtn = new MiuixButton(
					sxTab, 23, sbw, 30,
					src.label,
					function() {
						_activeServerSourceIdx = capSi;
						_page = 1;
						refreshFilterStyles();
						fetchPage();
					},
					MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
					MiuixUI.COL_PRIMARY,
					MiuixUI.COL_ON_SURFACE, 9, 10
				);
				_sourceBtns.push(srcBtn);
				add(srcBtn);
				sxTab += sbw + 6;
			}
			_activeBadgeTxt = MiuixUI.makeText(FlxG.width - 280, 30, 150, '', 11, MiuixUI.COL_PRIMARY, true, RIGHT);
			add(_activeBadgeTxt);
		}
		else
		{
			_activeBadgeTxt = MiuixUI.makeText(260, 30, 280, '', 11, MiuixUI.COL_PRIMARY, true, LEFT);
			add(_activeBadgeTxt);
		}

		// Header page arrows (clean replacement for removed Q/E hotkeys)
		_headerPrevBtn = new MiuixButton(
			FlxG.width - 118, 22, 36, 32,
			'<',
			function() { if (!_loading && _page > 1) { _page--; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x28FFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 10, 14
		);
		add(_headerPrevBtn);

		_headerNextBtn = new MiuixButton(
			FlxG.width - 74, 22, 36, 32,
			'>',
			function() { if (!_loading) { _page++; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x28FFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 10, 14
		);
		add(_headerNextBtn);

		if (_serverSources.length == 0)
			add(MiuixUI.makeText(FlxG.width - 470, 30, 338, 'Paste a mod URL or Drive file/folder link', 11, MiuixUI.COL_SUMMARY, false, RIGHT));

		// Search row
		_searchInput = new MiuixInputField(20, 72, FlxG.width - 160, 40, '', 'Search mods, or paste a mod / Google Drive file or folder...', 13);
		_searchInput.onSubmit = function() triggerSearch(true);
		add(_searchInput);

		add(new MiuixButton(
			FlxG.width - 130, 72, 110, 40,
			'Search',
			function() triggerSearch(true),
			MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 12, 13
		));

		// Filter strip
		var fx:Float = 20;
		var fy:Float = 122;
		for (i in 0...GameBananaClient.CATEGORIES.length)
		{
			var cat = GameBananaClient.CATEGORIES[i];
			var bw = Math.max(60, cat.label.length * 8 + 22);
			var idx = i;
			var btn = new MiuixButton(
				fx, fy, Std.int(bw), 30,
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
				MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 10, 11
			);
			_catBtns.push(btn);
			add(btn);
			fx += bw + 6;
		}

		// Sort buttons aligned right
		var sx:Float = FlxG.width - 20;
		var iSort = GameBananaClient.SORTS.length - 1;
		while (iSort >= 0)
		{
			var sInfo = GameBananaClient.SORTS[iSort];
			var sbw = 78;
			sx -= sbw;
			var sIdx = iSort;
			var sBtn = new MiuixButton(
				sx, fy, sbw, 30,
				sInfo.label,
				function() {
					_sortIdx = sIdx;
					refreshFilterStyles();
					clearSearchIfDirectLink();
					_page = 1;
					fetchPage();
				},
				MiuixUI.isDarkMode ? 0x8A1A202E : 0xB8FFFFFF,
				MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 10, 11
			);
			_sortBtns.insert(0, sBtn);
			add(sBtn);
			sx -= 6;
			iSort--;
		}
		refreshFilterStyles();

		_statusTxt = MiuixUI.makeText(24, 158, FlxG.width - 48, 'Loading catalog...', 12, MiuixUI.COL_SUMMARY, false, LEFT);
		add(_statusTxt);

		_gridGroup = new FlxGroup();
		add(_gridGroup);

		// Frosted footer pagination (click / arrows / Tab, no Q/E)
		add(makeFrostedRect(20, FlxG.height - 54, FlxG.width - 40, 42, 14, hdrTint, rimCol));
		_prevBtn = new MiuixButton(
			32, FlxG.height - 47, 114, 28,
			'< Prev (Q)',
			function() { if (!_loading && _page > 1) { _page--; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 9, 11
		);
		add(_prevBtn);

		_pageTxt = MiuixUI.makeText(FlxG.width * 0.5 - 80, FlxG.height - 42, 160, 'Page 1', 12, MiuixUI.COL_ON_SURFACE, true, CENTER);
		add(_pageTxt);

		_nextBtn = new MiuixButton(
			FlxG.width - 146, FlxG.height - 47, 114, 28,
			'Next (E) >',
			function() { if (!_loading) { _page++; fetchPage(); } },
			MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x18000000,
			MiuixUI.COL_PRIMARY,
			MiuixUI.COL_ON_SURFACE, 9, 11
		);
		add(_nextBtn);

		_toastTxt = MiuixUI.makeText(154, FlxG.height - 42, 420, '', 11, MiuixUI.COL_SUCCESS, true, LEFT);
		add(_toastTxt);

		if (_activeServerSourceIdx >= 0) refreshFilterStyles();
		triggerSearch(true);
	}

	function refreshFilterStyles()
	{
		var inServerSrc = (_activeServerSourceIdx >= 0 && _activeServerSourceIdx < _serverSources.length);
		for (i in 0..._sourceBtns.length)
		{
			var act = (i == 0 ? !inServerSrc : (i - 1) == _activeServerSourceIdx);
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
		var cols = 5;
		var gapX = 12;
		var gapY = 12;
		var padX = 20;
		var topY:Float = 178;
		var availW = FlxG.width - padX * 2;
		var cardW = Std.int((availW - gapX * (cols - 1)) / cols);
		var cardH = 232;
		var cardTint = MiuixUI.isDarkMode ? 0xA8161B26 : 0xCCFFFFFF;
		var rimCol = MiuixUI.isDarkMode ? 0x2CFFFFFF : 0x22000000;

		for (i in 0..._mods.length)
		{
			var mod = _mods[i];
			var col = i % cols;
			var row = Std.int(i / cols);
			var cx:Float = padX + col * (cardW + gapX);
			var cy:Float = topY + row * (cardH + gapY);

			_gridGroup.add(makeFrostedRect(cx, cy, cardW, cardH, 14, cardTint, rimCol));

			var thumbW = cardW - 14;
			var thumbH = 118;
			var thumb = new FlxSprite(cx + 7, cy + 7).makeGraphic(thumbW, thumbH, MiuixUI.isDarkMode ? 0x9923293A : 0xFFDFE5EE);
			thumb.antialiasing = true;
			_gridGroup.add(thumb);

			if (mod.thumbUrl != null && mod.thumbUrl.length > 0)
			{
				var capThumb = thumb;
				var capW = thumbW;
				var capH = thumbH;
				GameBananaClient.loadThumb(mod.thumbUrl, function(bmp) {
					if (_destroyed || capThumb == null || !capThumb.exists || bmp == null) return;
					try
					{
						capThumb.loadGraphic(bmp);
						var sx = capW / bmp.width;
						var sy = capH / bmp.height;
						var sc = Math.min(sx, sy);
						capThumb.scale.set(sc, sc);
						capThumb.updateHitbox();
						capThumb.setPosition(cx + 7 + (capW - capThumb.width) * 0.5, cy + 7 + (capH - capThumb.height) * 0.5);
					}
					catch (_:Dynamic) {}
				});
			}

			var nameStr = mod.name.length > 34 ? (mod.name.substr(0, 32) + '..') : mod.name;
			_gridGroup.add(MiuixUI.makeText(cx + 10, cy + 132, cardW - 20, nameStr, 12, MiuixUI.COL_ON_SURFACE, true, LEFT));

			var catLabel = mod.category.length > 0 ? mod.category : 'Mod';
			if (mod.version.length > 0) catLabel += ' · v${mod.version}';
			_gridGroup.add(MiuixUI.makeText(cx + 10, cy + 166, cardW - 20, catLabel, 10, MiuixUI.COL_SUMMARY, false, LEFT));

			var likesTxt = mod.likes > 0 ? ('${mod.likes} likes') : '';
			if (likesTxt.length > 0)
				_gridGroup.add(MiuixUI.makeText(cx + 10, cy + 182, cardW - 20, likesTxt, 10, MiuixUI.COL_SUMMARY, false, LEFT));

			var capMod = mod;
			var metaIdx = i;
			var isServerSrc = (_activeServerSourceIdx >= 0 && metaIdx < _serverCardMeta.length);
			var sMeta = isServerSrc ? _serverCardMeta[metaIdx] : null;
			var btnLbl = isServerSrc ? (sMeta.downloadUrl.length > 0 ? 'Install' : 'Open Link') : 'Get Files';
			_gridGroup.add(new MiuixButton(
				cx + 8, cy + cardH - 36, cardW - 16, 28,
				btnLbl,
				function() {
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
				MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 9, 11
			));
		}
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
		destroyGrid();
		super.destroy();
		GameBananaClient.clearThumbCache();
		#if cpp
		cpp.vm.Gc.run(true);
		cpp.vm.Gc.compact();
		backend.Native.trimProcessMemory();
		#end
	}
}
