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
import online.OnlineUiKit;
import online.mods.GameBananaClient;
import online.mods.GameBananaClient.GBModSummary;
import online.substates.ModDownloadFilesSubState;

using StringTools;

class GameBananaBrowserState extends MusicBeatState
{
	var _returnToOnline:Bool;
	var _searchInput:MiuixInputField;
	var _gridGroup:FlxGroup;
	var _catBtns:Array<MiuixButton> = [];
	var _sortBtns:Array<MiuixButton> = [];
	var _statusTxt:FlxText;
	var _pageTxt:FlxText;
	var _prevBtn:MiuixButton;
	var _nextBtn:MiuixButton;

	var _mods:Array<GBModSummary> = [];
	var _page:Int = 1;
	var _sortIdx:Int = 0;
	var _catIdx:Int = 0;
	var _loading:Bool = false;
	var _destroyed:Bool = false;
	var _toastTxt:FlxText;
	var _toastTimer:Float = 0;
	var _activeBadgeTxt:FlxText;

	public function new(returnToOnline:Bool = false)
	{
		super();
		_returnToOnline = returnToOnline;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		persistentUpdate = true;

		var bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, MiuixUI.COL_SURFACE);
		bg.scrollFactor.set();
		add(bg);

		// Top bar (MIUIX surface + crisp PsychUI controls)
		add(OnlineUiKit.makeGlassPanel(20, 14, FlxG.width - 40, 44, MiuixUI.COL_CARD, 10, MiuixUI.COL_DIVIDER, 1.0));

		add(new MiuixButton(
			28, 21, 78, 30,
			'Back',
			goBack,
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 12
		));

		add(MiuixUI.makeText(120, 25, 340, 'GameBanana Mod Browser', 16, MiuixUI.COL_ON_SURFACE, true, LEFT));
		_activeBadgeTxt = MiuixUI.makeText(420, 27, 220, '', 11, MiuixUI.COL_PRIMARY, true, LEFT);
		add(_activeBadgeTxt);
		add(MiuixUI.makeText(FlxG.width - 370, 28, 336, 'Tip: sort:new  category:3833  or paste GB URL', 10, MiuixUI.COL_SUMMARY, false, RIGHT));

		// Search row
		_searchInput = new MiuixInputField(20, 68, FlxG.width - 156, 38, '', 'Search GameBanana mods, skins, or paste https://gamebanana.com/mods/...', 13);
		_searchInput.onSubmit = function() triggerSearch(true);
		add(_searchInput);

		add(new MiuixButton(
			FlxG.width - 126, 68, 106, 38,
			'Search',
			function() triggerSearch(true),
			MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 8, 13
		));

		// Filter strip: Categories (including Skins, Psych, Codename, V-Slice) + Sort
		var fx:Float = 20;
		var fy:Float = 114;
		for (i in 0...GameBananaClient.CATEGORIES.length)
		{
			var cat = GameBananaClient.CATEGORIES[i];
			var bw = Math.max(58, cat.label.length * 8 + 20);
			var idx = i;
			var btn = new MiuixButton(
				fx, fy, Std.int(bw), 28,
				cat.label,
				function() {
					_catIdx = idx;
					refreshFilterStyles();
					triggerSearch(true);
				},
				MiuixUI.COL_CARD, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 6, 11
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
				sx, fy, sbw, 28,
				sInfo.label,
				function() {
					_sortIdx = sIdx;
					refreshFilterStyles();
					triggerSearch(true);
				},
				MiuixUI.COL_CARD, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 6, 11
			);
			_sortBtns.insert(0, sBtn);
			add(sBtn);
			sx -= 6;
			iSort--;
		}
		refreshFilterStyles();

		_statusTxt = MiuixUI.makeText(24, 150, FlxG.width - 48, 'Loading GameBanana...', 12, MiuixUI.COL_SUMMARY, false, LEFT);
		add(_statusTxt);

		_gridGroup = new FlxGroup();
		add(_gridGroup);

		// Footer pagination (Q / E like Psych Online)
		add(OnlineUiKit.makeGlassPanel(20, FlxG.height - 54, FlxG.width - 40, 40, MiuixUI.COL_CARD, 10, MiuixUI.COL_DIVIDER, 1.0));
		_prevBtn = new MiuixButton(
			32, FlxG.height - 48, 112, 28,
			'< Prev [Q]',
			function() { if (!_loading && _page > 1) { _page--; fetchPage(); } },
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 11
		);
		add(_prevBtn);

		_pageTxt = MiuixUI.makeText(FlxG.width * 0.5 - 80, FlxG.height - 43, 160, 'Page 1', 12, MiuixUI.COL_ON_SURFACE, true, CENTER);
		add(_pageTxt);

		_nextBtn = new MiuixButton(
			FlxG.width - 144, FlxG.height - 48, 112, 28,
			'Next [E] >',
			function() { if (!_loading) { _page++; fetchPage(); } },
			MiuixUI.COL_SECONDARY_BTN, MiuixUI.COL_SECONDARY_BTN_HOVER, MiuixUI.COL_ON_SECONDARY_BTN, 6, 11
		);
		add(_nextBtn);

		_toastTxt = MiuixUI.makeText(170, FlxG.height - 43, 360, '', 11, MiuixUI.COL_SUCCESS, true, LEFT);
		add(_toastTxt);

		triggerSearch(true);
	}

	function refreshFilterStyles()
	{
		for (i in 0..._catBtns.length)
		{
			var act = (i == _catIdx);
			_catBtns[i].setColors(
				act ? MiuixUI.COL_TERTIARY : MiuixUI.COL_CARD,
				act ? MiuixUI.COL_PRIMARY : MiuixUI.COL_CARD_HOVER,
				act ? MiuixUI.COL_ON_TERTIARY : MiuixUI.COL_SUMMARY
			);
		}
		for (i in 0..._sortBtns.length)
		{
			var act = (i == _sortIdx);
			_sortBtns[i].setColors(
				act ? MiuixUI.COL_ON_SURFACE : MiuixUI.COL_CARD,
				act ? MiuixUI.COL_PRIMARY : MiuixUI.COL_CARD_HOVER,
				act ? MiuixUI.COL_SURFACE : MiuixUI.COL_SUMMARY
			);
		}
	}

	function triggerSearch(resetPage:Bool)
	{
		var raw = (_searchInput != null && _searchInput.text != null) ? _searchInput.text.trim() : '';
		var directId = GameBananaClient.extractModIdFromUrl(raw);
		if (directId > 0)
		{
			openSubState(new ModDownloadFilesSubState(directId, 'GameBanana Mod #$directId', raw, onModInstalled));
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
				_gridGroup.clear();
				return;
			}
			_mods = mods;
			if (mods.length == 0)
			{
				_statusTxt.text = 'No mods found.';
				_gridGroup.clear();
				return;
			}
			var note = (q.length > 0 && catId > 0) ? '  (Text search searches all FNF mods on GameBanana)' : '';
			_statusTxt.text = 'Showing ${mods.length} results' + note;
			_statusTxt.color = MiuixUI.COL_SUMMARY;
			rebuildGrid();
		});
	}

	function rebuildGrid()
	{
		_gridGroup.clear();
		var cols = 5;
		var gapX = 12;
		var gapY = 12;
		var padX = 20;
		var topY:Float = 172;
		var availW = FlxG.width - padX * 2;
		var cardW = Std.int((availW - gapX * (cols - 1)) / cols);
		var cardH = 236;

		for (i in 0..._mods.length)
		{
			var mod = _mods[i];
			var col = i % cols;
			var row = Std.int(i / cols);
			var cx:Float = padX + col * (cardW + gapX);
			var cy:Float = topY + row * (cardH + gapY);

			_gridGroup.add(OnlineUiKit.makeGlassPanel(cx, cy, cardW, cardH, MiuixUI.COL_CARD, 10, MiuixUI.COL_DIVIDER, 1.0));

			// Thumbnail placeholder (swapped asynchronously when downloaded)
			var thumbW = cardW - 14;
			var thumbH = 122;
			var thumb = new FlxSprite(cx + 7, cy + 7).makeGraphic(thumbW, thumbH, MiuixUI.COL_CARD_HIGH);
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
			_gridGroup.add(MiuixUI.makeText(cx + 9, cy + 135, cardW - 18, nameStr, 12, MiuixUI.COL_ON_SURFACE, true, LEFT));

			var catLabel = mod.category.length > 0 ? mod.category : 'Mod';
			if (mod.version.length > 0) catLabel += ' · v${mod.version}';
			_gridGroup.add(MiuixUI.makeText(cx + 9, cy + 170, cardW - 18, catLabel, 10, MiuixUI.COL_SUMMARY, false, LEFT));

			var likesTxt = mod.likes > 0 ? ('${mod.likes} likes') : '';
			if (likesTxt.length > 0)
				_gridGroup.add(MiuixUI.makeText(cx + 9, cy + 186, cardW - 18, likesTxt, 10, MiuixUI.COL_SUMMARY, false, LEFT));

			var capMod = mod;
			_gridGroup.add(new MiuixButton(
				cx + 8, cy + cardH - 36, cardW - 16, 28,
				'Get Files',
				function() {
					openSubState(new ModDownloadFilesSubState(capMod.id, capMod.name, capMod.profileUrl, onModInstalled));
				},
				MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE, 6, 11
			));
		}
	}

	function onModInstalled(folderName:String)
	{
		_toastTxt.text = 'Installed: $folderName';
		_toastTimer = 4.0;
	}

	function goBack()
	{
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
		if (_returnToOnline)
			MusicBeatState.switchState(new online.states.OnlineMenuState());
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
			_activeBadgeTxt.text = dlCnt > 0 ? ('Downloading: ' + dlCnt + ' (ALT+1 cancels)') : '';
		}

		if (subState != null) return;

		var typing = (_searchInput != null && _searchInput.input != null && backend.ui.PsychUIInputText.focusOn == _searchInput.input);
		if (!typing)
		{
			if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				goBack();
			}
			else if (!_loading && FlxG.keys.justPressed.Q && _page > 1)
			{
				_page--;
				fetchPage();
			}
			else if (!_loading && FlxG.keys.justPressed.E)
			{
				_page++;
				fetchPage();
			}
		}
	}

	override function destroy()
	{
		_destroyed = true;
		super.destroy();
	}
}
