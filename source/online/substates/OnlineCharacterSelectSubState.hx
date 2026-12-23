package online.substates;

import backend.Language;
import backend.Mods;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import objects.Character;
import objects.HealthIcon;
import online.OnlineCharPreviewUtil;
import online.OnlineEmoteWheel;
import online.OnlineManager;
import online.OnlineUiKit;
import openfl.display.BitmapData;
import openfl.display.Shape;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef OnlineCharEntry =
{
	var id:String;
	var label:String;
	var modFolder:String;
	var kind:String; // 'auto' | 'vanilla' | 'psych' | 'vslice' | 'codename'
	var ?cacheRoot:String;
}

class OnlineCharacterSelectSubState extends MusicBeatSubstate
{
	static final SING_ANIMS:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
	static final EMOTES_PER_PAGE:Int = 4;

	#if sys
	static var _cacheMutex:Mutex = new Mutex();
	#end
	static var _cachedChars:Array<OnlineCharEntry> = null;
	static var _cachedScanKey:String = '';

	var overlayCam:FlxCamera;
	var stagePreviewCam:FlxCamera;
	var stageOverlayCam:FlxCamera;
	var onPicked:String->Void;
	var _customSkinMode:Bool = false;
	var _customEquippedSkin:String = '';

	var allChars:Array<OnlineCharEntry> = [];
	var filtered:Array<OnlineCharEntry> = [];
	var selectedIdx:Int = 0;
	var scrollOffset:Int = 0;
	var activeFilterTab:Int = 0; // 0 = all, 1 = favorites, 2 = base, 3 = Mods
	var _favMap:Map<String, Bool> = new Map();
	var _tabBtns:Array<MiuixButton> = [];
	var _previewFavBtn:MiuixButton = null;
	var _previewFavStar:FlxSprite = null;
	static var _starOnGfx:FlxGraphic = null;
	static var _starOffGfx:FlxGraphic = null;
	static var _stageBackdropGfx:FlxGraphic = null;

	var searchField:MiuixInputField;
	var clearSearchBtn:MiuixButton;
	var rowsGroup:FlxGroup;
	var countTxt:FlxText;
	var scrollTrackBg:FlxSprite;
	var scrollThumb:FlxSprite;
	var _draggingScrollbar:Bool = false;
	var _scrollTrackX:Float = 0;
	var _scrollTrackY:Float = 0;
	var _scrollTrackH:Float = 436;
	var _scanLoading:Bool = false;
	var _scanToken:Int = 0;
	var _previewLoadToken:Int = 0;
	var _subAlive:Bool = true;

	// clipped studio preview stage + metadata header
	var stageGroup:FlxGroup;
	var headerIconGroup:FlxGroup;
	var emoteStripGroup:FlxGroup;
	var loaderPlaceholder:online.OnlineUiKit.OnlineCharPlaceholder = null;
	var _previewLoading:Bool = false;
	var previewChar:Character = null;
	var previewIcon:HealthIcon = null;
	var previewNameTxt:FlxText;
	var previewSubTxt:FlxText;
	var previewKindBg:FlxSprite;
	var previewKindTxt:FlxText;
	var _previewAsPlayer:Bool = false;
	var _flipBtn:MiuixButton = null;
	var _singSfxBtn:MiuixButton = null;
	var _previewEmotes:Array<OnlineEmoteDef> = [];
	var _emotePage:Int = 0;
	var _emoteStripX:Float = 0;
	var _emoteStripY:Float = 0;
	var _emoteStripW:Int = 0;

	// pose buttons geometry for real press-and-hold touch sustain notes (Android only)
	var _poseBtnRects:Array<{x:Float, y:Float, w:Float, h:Float, dir:Int}> = [];
	#if mobile
	var _mobilePoseStrums:Array<objects.StrumNote> = [];
	#end
	var _poseHeldStack:Array<Int> = [];
	var _keyHeldState:Array<Bool> = [false, false, false, false];
	var _btnHeldDir:Int = -1;
	var _sustainRepeatTimer:Float = 0.0;
	var _activeHoldElapsed:Float = 0.0;
	var _activePoseDir:Int = -1;
	var _activePoseMiss:Bool = false;
	var _emoteHoldTimer:Float = 0.0;

	// grounded scale / animation offset tracking for smooth pose preview
	var _prevScaleK:Float = 1.0;
	var _prevBaseOffX:Float = 0;
	var _prevBaseOffY:Float = 0;
	var _prevIdleRawX:Float = 0;
	var _prevIdleRawY:Float = 0;
	var _prevLastAnim:String = '';
	var _prevLastFrameW:Float = -1.0;
	var _poseHoldTimer:Float = 0;
	var _danceTimer:Float = 0;
	var _previewOwnedKeys:Array<String> = [];
	var _studioLruSlots:Array<{id:String, keys:Array<String>}> = [];
	var _curPreviewSkinId:String = '';
	var _lastEquippedSkinId:String = '';
	static inline final MAX_STUDIO_LRU:Int = 3;
	var _pendingPreviewRefresh:Bool = false;
	var _previewDebounceTimer:Float = 0;
	var _lastSearchText:String = '';
	var _previewSwitchCount:Int = 0;

	var _ox:Float = 0;
	var _oy:Float = 0;
	var _listX:Float = 0;
	var _listY:Float = 0;
	var _listW:Int = 0;
	var _listH:Int = 0;
	var _stageX:Float = 0;
	var _stageY:Float = 0;
	var _stageW:Int = 476;
	var _stageH:Int = 298;
	var _cardX:Float = 0;
	var _cardY:Float = 0;
	var _cardW:Int = 504;

	var _draggingList:Bool = false;
	var _dragStartY:Float = 0;
	var _dragEngaged:Bool = false;
	var _dragLastY:Float = 0;
	var _dragAccum:Float = 0;

	static inline final PANEL_W:Int = 1112;
	static inline final PANEL_H:Int = 642;
	static inline final LEFT_W:Int = 548;
	static inline final ROW_H:Int = 45;
	static inline final ROW_GAP:Int = 5;
	static inline final VISIBLE_ROWS:Int = 9;

	public function new(?onPicked:String->Void, ?customEquippedSkin:String = null)
	{
		super();
		this.onPicked = onPicked;
		if (customEquippedSkin != null)
		{
			_customSkinMode = true;
			_customEquippedSkin = customEquippedSkin.trim();
		}
		loadFavoritesFromSave();
	}

	function loadFavoritesFromSave()
	{
		_favMap = new Map();
		try
		{
			if (ClientPrefs.data != null && ClientPrefs.data.onlineFavoriteSkins != null)
			{
				for (v in ClientPrefs.data.onlineFavoriteSkins)
				{
					var k:String = (v != null) ? Std.string(v).trim().toLowerCase() : '';
					if (k.length > 0) _favMap.set(k, true);
				}
			}
			var raw:Dynamic = (FlxG.save != null && FlxG.save.data != null) ? Reflect.field(FlxG.save.data, 'onlineFavoriteSkins') : null;
			if (Std.isOfType(raw, Array))
			{
				for (v in (cast raw : Array<Dynamic>))
				{
					var k:String = (v != null) ? Std.string(v).trim().toLowerCase() : '';
					if (k.length > 0) _favMap.set(k, true);
				}
			}
		}
		catch (_:Dynamic) {}
	}

	function saveFavoritesToDisk()
	{
		try
		{
			var arr:Array<String> = [for (k in _favMap.keys()) if (_favMap.get(k)) k];
			arr.sort(Reflect.compare);
			if (ClientPrefs.data != null)
			{
				ClientPrefs.data.onlineFavoriteSkins = arr;
				ClientPrefs.saveSettings();
			}
			if (FlxG.save != null && FlxG.save.data != null)
			{
				Reflect.setField(FlxG.save.data, 'onlineFavoriteSkins', arr);
				FlxG.save.flush();
			}
		}
		catch (_:Dynamic) {}
	}

	inline function isFavoriteId(id:String):Bool
	{
		return id != null && id.length > 0 && _favMap.exists(id.trim().toLowerCase());
	}

	function toggleFavoriteId(id:String)
	{
		if (id == null) return;
		var key = id.trim().toLowerCase();
		if (key.length == 0) return;
		if (_favMap.exists(key)) _favMap.remove(key);
		else _favMap.set(key, true);
		saveFavoritesToDisk();
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);

		var keepId:String = (selectedIdx >= 0 && selectedIdx < filtered.length) ? filtered[selectedIdx].id.toLowerCase() : '';
		applyFilter(null, false, keepId);
		refreshPreviewFavButton();
	}

	static function getStarGraphic(filled:Bool):FlxGraphic
	{
		var existing = filled ? _starOnGfx : _starOffGfx;
		if (existing != null && !existing.isDestroyed) return existing;

		var sz = 36;
		var cx = sz * 0.5;
		var cy = sz * 0.5 + 0.5;
		var outerR = 14.0;
		var innerR = 6.2;
		var shp = new Shape();
		var g = shp.graphics;
		if (filled)
		{
			g.lineStyle(2.8, 0xFF07080F, 1.0);
			g.beginFill(0xFFFACC15, 1.0);
		}
		else
		{
			g.lineStyle(2.6, 0xFF94A3B8, 0.92);
		}
		for (i in 0...10)
		{
			var ang = -Math.PI * 0.5 + i * (Math.PI / 5.0);
			var r:Float = (i % 2 == 0) ? outerR : innerR;
			var px:Float = cx + Math.cos(ang) * r;
			var py:Float = cy + Math.sin(ang) * r;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		g.lineTo(cx, cy - outerR);
		if (filled) g.endFill();

		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		bmp.draw(shp, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, filled ? '__online_fav_star_on_v2' : '__online_fav_star_off_v2', false);
		if (gfx != null) { gfx.persist = true; gfx.destroyOnNoUse = false; }
		if (filled) _starOnGfx = gfx else _starOffGfx = gfx;
		return gfx;
	}

	static var _stageBackdropDark:Bool = true;
	static function getStageBackdropGraphic(w:Int, h:Int):FlxGraphic
	{
		var dark:Bool = OnlineUiKit.isDarkMode;
		if (_stageBackdropGfx != null && !_stageBackdropGfx.isDestroyed && _stageBackdropGfx.width == w && _stageBackdropGfx.height == h && _stageBackdropDark == dark)
			return _stageBackdropGfx;
		_stageBackdropDark = dark;

		var shp = new Shape();
		var g = shp.graphics;
		var floorH = 52;
		var wallH:Int = h - floorH;

		// Miuix neutral stage backdrop (Light / dark)
		var wallCol:Int = dark ? 0x1A1A1A : 0xEFEFEF;
		var floorCol:Int = dark ? 0x222222 : 0xE4E4E4;
		var lineCol:Int = dark ? 0x333333 : 0xD2D2D2;
		g.beginFill(wallCol, 1.0);
		g.drawRect(0, 0, w, wallH);
		g.endFill();

		g.beginFill(floorCol, 1.0);
		g.drawRect(0, wallH, w, floorH);
		g.endFill();
		g.beginFill(lineCol, 1.0);
		g.drawRect(0, wallH, w, 1);
		g.endFill();

		g.beginFill(0x000000, dark ? 0.36 : 0.14);
		g.drawEllipse(w * 0.5 - 88, h - 36, 176, 20);
		g.endFill();

		var bmp = new BitmapData(w, h, false, 0xFF000000 | wallCol);
		bmp.draw(shp, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, '__online_studio_stage_bg_miuix_${dark ? 1 : 0}_${w}x${h}', false);
		if (gfx != null) { gfx.persist = true; gfx.destroyOnNoUse = false; }
		_stageBackdropGfx = gfx;
		return gfx;
	}

	function makeStarSprite(x:Float, y:Float, displaySize:Float, filled:Bool):FlxSprite
	{
		var sp = new FlxSprite(x, y);
		var gfx = getStarGraphic(filled);
		if (gfx != null)
		{
			sp.loadGraphic(gfx);
			sp.setGraphicSize(Std.int(displaySize), Std.int(displaySize));
			sp.updateHitbox();
		}
		sp.antialiasing = true;
		sp.active = false;
		sp.scrollFactor.set();
		sp.cameras = [overlayCam];
		return sp;
	}

	function refreshPreviewFavButton()
	{
		if (_previewFavBtn == null || _previewFavStar == null) return;
		var hasValid = (filtered.length > 0 && selectedIdx >= 0 && selectedIdx < filtered.length && filtered[selectedIdx].id.length > 0);
		_previewFavBtn.enabled = hasValid;
		_previewFavBtn.alpha = hasValid ? 1.0 : 0.45;
		var isFav = hasValid && isFavoriteId(filtered[selectedIdx].id);
		var gfx = getStarGraphic(isFav);
		if (gfx != null)
		{
			_previewFavStar.loadGraphic(gfx);
			_previewFavStar.setGraphicSize(22, 22);
			_previewFavStar.updateHitbox();
		}
		_previewFavStar.alpha = hasValid ? 1.0 : 0.45;
	}

	function setFilterTab(idx:Int)
	{
		if (idx == activeFilterTab) return;
		activeFilterTab = idx;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		refreshTabStyles();
		applyFilter(null, false);
	}

	static function makeStudioGlassGraphic(w:Int, h:Int, radius:Float, fillCol:Int, rimCol:Int, rimW:Float = 1.0, sheen:Float = 0.12):FlxGraphic
	{
		var key = '__uli_studio_glass_v1_${w}x${h}_${radius}_${StringTools.hex(fillCol, 8)}_${StringTools.hex(rimCol, 8)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var bmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, w, h, radius, fillCol, rimCol, rimW, sheen);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function styleStudioGlassBtn(btn:MiuixButton, fillCol:Int, hoverCol:Int, rimCol:Int, hoverRimCol:Int, txtCol:Int, radius:Float = 12):MiuixButton
	{
		if (btn == null) return null;
		btn.radius = radius;
		var nGfx = makeStudioGlassGraphic(btn.btnW, btn.btnH, radius, fillCol, rimCol, 1.0, 0.11);
		var hGfx = makeStudioGlassGraphic(btn.btnW, btn.btnH, radius, hoverCol, hoverRimCol, 1.1, 0.17);
		btn.setGameGraphics(nGfx, hGfx, txtCol, false);
		return btn;
	}

	function makeStudioText(x:Float, y:Float, w:Float, str:String, sz:Int, col:Int, bold:Bool = false, ?align:FlxTextAlign):FlxText
	{
		var t = new FlxText(x, y, w, str, sz);
		t.setFormat(Paths.font(bold ? 'loadScreenBold.ttf' : 'loadScreen.ttf'), sz, col, align != null ? align : LEFT);
		t.antialiasing = true;
		t.scrollFactor.set();
		t.cameras = [overlayCam];
		return t;
	}

	function refreshTabStyles()
	{
		for (i in 0..._tabBtns.length)
		{
			var b = _tabBtns[i];
			if (b == null) continue;
			var act = (i == activeFilterTab);
			if (act)
				styleStudioGlassBtn(b, 0xCC277AF7, 0xE63E8BFF, 0x7A93C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 11);
			else
				styleStudioGlassBtn(b, 0x1EFFFFFF, 0x32FFFFFF, 0x2EFFFFFF, 0x52FFFFFF, 0xFFDCE4F2, 11);
		}
	}

	function setLoaderVisible(show:Bool)
	{
		_previewLoading = show;
		if (loaderPlaceholder != null)
		{
			loaderPlaceholder.visible = show;
			loaderPlaceholder.active = show;
		}
	}

	override function create()
	{
		super.create();
		_subAlive = true;
		FlxG.mouse.visible = true;

		overlayCam = new FlxCamera();
		overlayCam.bgColor.alpha = 0;
		FlxG.cameras.add(overlayCam, false);
		cameras = [overlayCam];

		var dim = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xAA080B14);
		dim.scrollFactor.set();
		dim.cameras = [overlayCam];
		add(dim);

		_ox = Math.floor((FlxG.width - PANEL_W) * 0.5);
		_oy = Math.floor((FlxG.height - PANEL_H) * 0.5);

		// Miuix frosted-glass SuperDialog container
		var dialogBg = new FlxSprite(_ox, _oy).loadGraphic(makeStudioGlassGraphic(PANEL_W, PANEL_H, 24, 0xD6121622, 0x4EFFFFFF, 1.2, 0.10));
		dialogBg.antialiasing = true;
		dialogBg.scrollFactor.set();
		dialogBg.cameras = [overlayCam];
		add(dialogBg);
		add(OnlineUiKit.makeDivider(_ox + 22, _oy + 62, PANEL_W - 44, 0x22FFFFFF, overlayCam));

		add(makeStudioText(_ox + 26, _oy + 17, 460, 'Character Studio', 22, 0xFFF4F7FC, true, LEFT));

		var closeBtn = styleStudioGlassBtn(new MiuixButton(_ox + PANEL_W - 58, _oy + 13, 36, 36, 'X', closeModal,
			0x22FFFFFF, 0x38FFFFFF, 0xFFE8EEF7, 12, 14, overlayCam),
			0x22FFFFFF, 0x38FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE8EEF7, 12);
		add(closeBtn);

		// LEFT COLUMN: search + Miuix filter tabs + Character list
		var leftX:Float = _ox + 22;
		var topContentY:Float = _oy + 78;

		searchField = OnlineUiKit.themeInput(new MiuixInputField(leftX, topContentY, LEFT_W - 46, 38, '', 'Search character or mod... (Ctrl+F)', 13, overlayCam));
		searchField.onChange = function(_, cur)
		{
			var nextQ:String = (cur != null) ? cur : '';
			_lastSearchText = nextQ;
			if (clearSearchBtn != null) clearSearchBtn.visible = (nextQ.length > 0);
			applyFilter(nextQ, false);
		};
		add(searchField);

		clearSearchBtn = styleStudioGlassBtn(new MiuixButton(leftX + LEFT_W - 40, topContentY + 1, 38, 36, 'X', function()
		{
			if (searchField != null) searchField.text = '';
			_lastSearchText = '';
			if (clearSearchBtn != null) clearSearchBtn.visible = false;
			applyFilter('', false);
		}, 0x20FFFFFF, 0x34FFFFFF, 0xFFE8EEF7, 12, 13, overlayCam),
			0x20FFFFFF, 0x34FFFFFF, 0x30FFFFFF, 0x58FFFFFF, 0xFFE8EEF7, 12);
		clearSearchBtn.visible = false;
		add(clearSearchBtn);

		var tabLabels = ['All', 'Fav', 'Base', 'Mods'];
		var tabW = 84;
		var tabGap = 6;
		_tabBtns = [];
		for (ti in 0...tabLabels.length)
		{
			var capIdx = ti;
			var tb = new MiuixButton(leftX + ti * (tabW + tabGap), topContentY + 46, tabW, 30, tabLabels[ti], function()
			{
				setFilterTab(capIdx);
			}, 0x1EFFFFFF, 0x32FFFFFF, 0xFFDCE4F2, 11, 11, overlayCam);
			_tabBtns.push(tb);
			add(tb);
		}
		refreshTabStyles();

		countTxt = makeStudioText(leftX + 360, topContentY + 53, LEFT_W - 362, '', 11, 0xFF9AA7BD, true, RIGHT);
		add(countTxt);

		// Frosted glass container for list
		_listX = leftX;
		_listY = topContentY + 86;
		_listW = LEFT_W - 18;
		_listH = VISIBLE_ROWS * (ROW_H + ROW_GAP) - ROW_GAP;
		var listCardSpr = new FlxSprite(_listX - 6, _listY - 6).loadGraphic(makeStudioGlassGraphic(LEFT_W + 10, _listH + 12, 18, 0x580F1420, 0x2AFFFFFF, 1.0, 0.06));
		listCardSpr.antialiasing = true;
		listCardSpr.scrollFactor.set();
		listCardSpr.cameras = [overlayCam];
		add(listCardSpr);

		_scrollTrackX = leftX + LEFT_W - 9;
		_scrollTrackY = _listY;
		_scrollTrackH = _listH;
		scrollTrackBg = MiuixUI.makeRoundedSprite(_scrollTrackX, _listY, 6, _listH, 0x18FFFFFF, 3, 0, 0, overlayCam);
		add(scrollTrackBg);
		scrollThumb = MiuixUI.makeRoundedSprite(_scrollTrackX, _listY, 6, 52, 0x58FFFFFF, 3, 0, 0, overlayCam);
		add(scrollThumb);

		rowsGroup = new FlxGroup();
		add(rowsGroup);

		// RIGHT COLUMN: frosted-glass preview card
		_cardX = leftX + LEFT_W + 22;
		_cardY = topContentY;
		_cardW = Std.int(PANEL_W - LEFT_W - 66);
		var cardH:Int = PANEL_H - 98;

		var previewCardSpr = new FlxSprite(_cardX, _cardY).loadGraphic(makeStudioGlassGraphic(_cardW, cardH, 18, 0x580F1420, 0x2EFFFFFF, 1.0, 0.08));
		previewCardSpr.antialiasing = true;
		previewCardSpr.scrollFactor.set();
		previewCardSpr.cameras = [overlayCam];
		add(previewCardSpr);

		// preview Character identity header
		var hdrX:Float = _cardX + 14;
		var hdrY:Float = _cardY + 12;
		var hdrW:Int = _cardW - 28;
		var hdrGlass = new FlxSprite(hdrX, hdrY).loadGraphic(makeStudioGlassGraphic(hdrW, 60, 14, 0x20FFFFFF, 0x28FFFFFF, 0.9, 0.08));
		hdrGlass.antialiasing = true;
		hdrGlass.scrollFactor.set();
		hdrGlass.cameras = [overlayCam];
		add(hdrGlass);
		add(OnlineUiKit.makeGlassPanel(hdrX + 8, hdrY + 6, 48, 48, 0x240E1320, 12, 0x24FFFFFF, 1.0, false, overlayCam));

		headerIconGroup = new FlxGroup();
		add(headerIconGroup);

		previewNameTxt = makeStudioText(hdrX + 66, hdrY + 10, hdrW - 166, 'Song Default', 17, 0xFFF4F7FC, true, LEFT);
		add(previewNameTxt);
		previewSubTxt = makeStudioText(hdrX + 66, hdrY + 34, hdrW - 80, 'Matches each song automatically', 11, 0xFF9AA7BD, false, LEFT);
		add(previewSubTxt);

		previewKindBg = MiuixUI.makeRoundedSprite(hdrX + hdrW - 86, hdrY + 12, 76, 22, 0xFFFFFFFF, 8, 0, 0, overlayCam);
		previewKindBg.color = OnlineUiKit.ACCENT_BLUE;
		add(previewKindBg);
		previewKindTxt = makeStudioText(hdrX + hdrW - 86, hdrY + 16, 76, 'AUTO', 9, 0xFFFFFFFF, true, CENTER);
		add(previewKindTxt);

		// hardware-clipped studio viewport camera
		_stageW = _cardW - 28;
		_stageH = #if mobile 286 #else 342 #end;
		_stageX = Math.floor(_cardX + 14);
		_stageY = Math.floor(_cardY + 82);

		add(OnlineUiKit.makeGlassPanel(_stageX - 2, _stageY - 2, _stageW + 4, _stageH + 4, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		stagePreviewCam = new FlxCamera(Std.int(_stageX), Std.int(_stageY), _stageW, _stageH);
		stagePreviewCam.bgColor = OnlineUiKit.isDarkMode ? 0xFF1A1A1A : 0xFFEFEFEF;
		FlxG.cameras.add(stagePreviewCam, false);

		// transparent full-screen camera above stagePreviewCam so preview corner controls render on top
		// while keeping 1:1 screen coordinates for mouse, touch, and gamepad cursor input
		stageOverlayCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		stageOverlayCam.bgColor = 0x00000000;
		FlxG.cameras.add(stageOverlayCam, false);

		var backdrop = new FlxSprite(0, 0, getStageBackdropGraphic(_stageW, _stageH));
		backdrop.scrollFactor.set();
		backdrop.active = false;
		backdrop.cameras = [stagePreviewCam];
		add(backdrop);

		stageGroup = new FlxGroup();
		add(stageGroup);

		// async loading placeholder reusing the real boyfriend silhouette + spinner (bf_silhouette.png)
		loaderPlaceholder = new online.OnlineUiKit.OnlineCharPlaceholder(_stageW * 0.5, _stageH - 22, 224.0, OnlineUiKit.ACCENT_BLUE, stagePreviewCam, 0.0, false);
		loaderPlaceholder.visible = false;
		loaderPlaceholder.active = false;
		add(loaderPlaceholder);

		_flipBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_stageX + _stageW - 92, _stageY + 8, 84, 26, 'SIDE: L', function()
		{
			_previewAsPlayer = !_previewAsPlayer;
			_flipBtn.setText(_previewAsPlayer ? 'SIDE: R' : 'SIDE: L');
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
			refreshPreview();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 9, 10, stageOverlayCam), 9);
		add(_flipBtn);

		_singSfxBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_stageX + _stageW - 226, _stageY + 8, 126, 26, Language.getPhrase('online_voice_sfx_on', 'Voice SFX: ON'), function()
		{
			var nextMute = !OnlineManager.getMuteOwnSingSounds();
			OnlineManager.setMuteOwnSingSounds(nextMute);
			FlxG.sound.play(Paths.sound(nextMute ? 'cancelMenu' : 'confirmMenu'), 0.4);
			refreshSingSfxButton();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 9, 10, stageOverlayCam), 9);
		_singSfxBtn.visible = false;
		_singSfxBtn.active = false;
		add(_singSfxBtn);

		_poseBtnRects = [];
		#if mobile
		// Android touch pose bar reusing the game's real arrow sprites (StrumNote / NOTE_assets)
		var poseY:Float = _stageY + _stageH + 10;
		var poseBarH = 48;
		add(OnlineUiKit.makeGlassPanel(_stageX, poseY, _stageW, poseBarH, OnlineUiKit.BG_INSET, 14, 0, 0.0, false, overlayCam));

		var idleBtnW = 66;
		var arrowsAreaW:Float = _stageW - idleBtnW - 18;
		var slotW = arrowsAreaW / 4.0;
		_mobilePoseStrums = [];

		var prevBypassS = Paths.bypassMods;
		var prevModS = Mods.currentModDirectory;
		var prevStageUiS = states.PlayState.stageUI;
		var prevSongS = states.PlayState.SONG;
		var prevVsForceS = backend.VSliceModCompat.onlineForceActive;
		Paths.bypassMods = true;
		Mods.currentModDirectory = '';
		states.PlayState.stageUI = 'normal';
		states.PlayState.SONG = null;
		backend.VSliceModCompat.onlineForceActive = false;
		try
		{
			for (d in 0...4)
			{
				var slotX:Float = _stageX + 6 + d * slotW;
				var strum = new objects.StrumNote(0, 0, d, 1, 3);
				var maxDim = Math.max(1.0, Math.max(strum.frameWidth, strum.frameHeight));
				var sc = 40.0 / maxDim;
				strum.scale.set(sc, sc);
				strum.updateHitbox();
				strum.setPosition(
					Math.round(slotX + (slotW - strum.width) * 0.5),
					Math.round(poseY + (poseBarH - strum.height) * 0.5)
				);
				strum.scrollFactor.set();
				strum.cameras = [overlayCam];
				strum.playAnim('static', true);
				add(strum);
				_mobilePoseStrums.push(strum);
				_poseBtnRects.push({x: slotX, y: poseY, w: slotW, h: poseBarH, dir: d});
			}
		}
		catch (_:Dynamic) {}
		Paths.bypassMods = prevBypassS;
		Mods.currentModDirectory = prevModS;
		states.PlayState.stageUI = prevStageUiS;
		states.PlayState.SONG = prevSongS;
		backend.VSliceModCompat.onlineForceActive = prevVsForceS;

		var idleBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_stageX + _stageW - idleBtnW - 8, poseY + 8, idleBtnW, 32, 'IDLE', function()
		{
			resetPreviewToIdle();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 10, overlayCam), 10);
		add(idleBtn);

		_emoteStripX = _stageX;
		_emoteStripY = poseY + poseBarH + 10;
		#else
		// PC uses keyboard keys (WASD / arrows / note binds, hold shift for miss pose)
		_emoteStripX = _stageX;
		_emoteStripY = _stageY + _stageH + 12;
		#end
		_emoteStripW = _stageW;
		var emoteBarSpr = new FlxSprite(_emoteStripX, _emoteStripY).loadGraphic(makeStudioGlassGraphic(_emoteStripW, 44, 14, 0x1EFFFFFF, 0x26FFFFFF, 0.9, 0.06));
		emoteBarSpr.antialiasing = true;
		emoteBarSpr.scrollFactor.set();
		emoteBarSpr.cameras = [overlayCam];
		add(emoteBarSpr);
		emoteStripGroup = new FlxGroup();
		add(emoteStripGroup);
		rebuildEmoteStrip();

		var ctaY:Float = _cardY + cardH - 54;
		var favBtnX:Float = _cardX + _cardW - 196;
		var equipBtn = styleStudioGlassBtn(new MiuixButton(_cardX + 14, ctaY, _cardW - 218, 42, 'Equip Character', confirmSelection,
			0xD4277AF7, 0xEB3E8BFF, 0xFFFFFFFF, 14, 13, overlayCam),
			0xD4277AF7, 0xEB3E8BFF, 0x8093C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 14);
		add(equipBtn);

		_previewFavBtn = styleStudioGlassBtn(new MiuixButton(favBtnX, ctaY, 42, 42, '', function()
		{
			if (filtered.length > 0 && selectedIdx >= 0 && selectedIdx < filtered.length && filtered[selectedIdx].id.length > 0)
				toggleFavoriteId(filtered[selectedIdx].id);
		}, 0x20FFFFFF, 0x36FFFFFF, 0xFFFACC15, 14, 14, overlayCam),
			0x20FFFFFF, 0x36FFFFFF, 0x34FFFFFF, 0x62FACC15, 0xFFFACC15, 14);
		add(_previewFavBtn);

		_previewFavStar = makeStarSprite(favBtnX + 10, ctaY + 10, 22, false);
		add(_previewFavStar);

		var defBtn = styleStudioGlassBtn(new MiuixButton(_cardX + _cardW - 146, ctaY, 132, 42, 'Default', function()
		{
			_lastEquippedSkinId = '';
			FlxG.sound.play(Paths.sound('confirmMenu'));
			if (!_customSkinMode) OnlineManager.setSkin('');
			if (onPicked != null) onPicked('');
			closeModal();
		}, 0x20FFFFFF, 0x34FFFFFF, 0xFFE8EEF7, 14, 13, overlayCam),
			0x20FFFFFF, 0x34FFFFFF, 0x34FFFFFF, 0x62FFFFFF, 0xFFE8EEF7, 14);
		add(defBtn);

		loadAllCharactersAsync();
		applyFilter('', true);
	}

	function rebuildEmoteStrip()
	{
		clearGroupDestroy(emoteStripGroup);
		var lbl = MiuixUI.makeText(_emoteStripX + 10, _emoteStripY + 14, 58, 'EMOTES', 9, OnlineUiKit.TXT_MUTED, true, LEFT, overlayCam);
		emoteStripGroup.add(lbl);

		if (_previewEmotes == null || _previewEmotes.length == 0)
		{
			emoteStripGroup.add(MiuixUI.makeText(_emoteStripX + 72, _emoteStripY + 14, _emoteStripW - 84,
				_previewLoading ? 'Loading animations...' : 'No extra emote animations', 10, OnlineUiKit.TXT_MUTED, false, LEFT, overlayCam));
			return;
		}

		var pageCount = Std.int(Math.max(1, Math.ceil(_previewEmotes.length / EMOTES_PER_PAGE)));
		if (_emotePage >= pageCount) _emotePage = 0;
		var start:Int = _emotePage * EMOTES_PER_PAGE;
		var showPager = (pageCount > 1);
		var areaX:Float = _emoteStripX + 68;
		var areaW:Int = _emoteStripW - 76 - (showPager ? 56 : 0);
		var gap = 5;
		var chipW = Std.int((areaW - gap * (EMOTES_PER_PAGE - 1)) / EMOTES_PER_PAGE);

		for (i in 0...EMOTES_PER_PAGE)
		{
			var idx:Int = start + i;
			if (idx >= _previewEmotes.length) break;
			var em = _previewEmotes[idx];
			var animCopy:String = em.anim;
			var chipLbl:String = em.label.length > 9 ? (em.label.substr(0, 8) + '…') : em.label;
			var cb = OnlineUiKit.styleMiuixSecondary(new MiuixButton(areaX + i * (chipW + gap), _emoteStripY + 8, chipW, 28, chipLbl, function()
			{
				triggerPreviewEmote(animCopy);
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 9, 9, overlayCam), 9);
			emoteStripGroup.add(cb);
		}

		if (showPager)
		{
			var px:Float = _emoteStripX + _emoteStripW - 58;
			var prevB = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px, _emoteStripY + 9, 24, 26, '<', function()
			{
				_emotePage = (_emotePage - 1 + pageCount) % pageCount;
				rebuildEmoteStrip();
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 10, overlayCam), 8);
			var nextB = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + 28, _emoteStripY + 9, 24, 26, '>', function()
			{
				_emotePage = (_emotePage + 1) % pageCount;
				rebuildEmoteStrip();
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 10, overlayCam), 8);
			emoteStripGroup.add(prevB);
			emoteStripGroup.add(nextB);
		}
	}

	function collectCurrentModScanKey():String
	{
		#if (sys && MODS_ALLOWED)
		var modsEnabled = Mods.parseList().enabled;
		var liveMods:Array<String> = [];
		for (m in modsEnabled)
		{
			if (m == null || m.length == 0) continue;
			var d = Paths.mods(m);
			if (FileSystem.exists(d) && FileSystem.isDirectory(d))
			{
				var chStamp:Int = 0;
				try
				{
					var chDir = d + '/characters';
					if (FileSystem.exists(chDir) && FileSystem.isDirectory(chDir))
						chStamp = Std.int(FileSystem.stat(chDir).mtime.getTime() / 1000.0);
				}
				catch (_:Dynamic) {}
				liveMods.push(m + '@' + chStamp);
			}
		}
		return liveMods.join('|') + '|singonly_v5';
		#else
		return 'base|singonly_v5';
		#end
	}

	#if sys
	static function getDiskIndexPath():String
	{
		return mobile.StorageUtil.getModsCacheDirectory() + '.char_studio_index_v5.json';
	}

	static function tryLoadDiskCharIndex(wantScanKey:String):Array<OnlineCharEntry>
	{
		try
		{
			var p = getDiskIndexPath();
			if (!FileSystem.exists(p)) return null;
			var parsed:Dynamic = haxe.Json.parse(File.getContent(p));
			if (parsed == null || parsed.scanKey != wantScanKey || !Std.isOfType(parsed.entries, Array)) return null;
			var rawArr:Array<Dynamic> = cast parsed.entries;
			if (rawArr.length < 1) return null;
			var out:Array<OnlineCharEntry> = [];
			for (r in rawArr)
			{
				if (r == null) continue;
				out.push({
					id: r.id != null ? Std.string(r.id) : '',
					label: r.label != null ? Std.string(r.label) : '',
					modFolder: r.modFolder != null ? Std.string(r.modFolder) : '',
					kind: r.kind != null ? Std.string(r.kind) : 'psych',
					cacheRoot: (r.cacheRoot != null && Std.string(r.cacheRoot).length > 0) ? Std.string(r.cacheRoot) : null
				});
			}
			return out;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function saveDiskCharIndex(scanKey:String, entries:Array<OnlineCharEntry>)
	{
		try
		{
			var p = getDiskIndexPath();
			var tmp = p + '.tmp';
			File.saveContent(tmp, haxe.Json.stringify({scanKey: scanKey, entries: entries}));
			if (FileSystem.exists(p)) try { FileSystem.deleteFile(p); } catch (_:Dynamic) {}
			FileSystem.rename(tmp, p);
		}
		catch (_:Dynamic) {}
	}
	#end

	static function sortEntriesBase(arr:Array<OnlineCharEntry>):Array<OnlineCharEntry>
	{
		if (arr == null || arr.length <= 1) return arr;
		var head = arr[0];
		var rest = arr.slice(1);
		rest.sort(function(a, b) return Reflect.compare(a.id.toLowerCase(), b.id.toLowerCase()));
		return [head].concat(rest);
	}

	function loadAllCharactersAsync()
	{
		var curScanKey = collectCurrentModScanKey();
		#if sys
		_cacheMutex.acquire();
		var cachedHit = (_cachedChars != null && _cachedScanKey == curScanKey) ? _cachedChars.copy() : null;
		_cacheMutex.release();
		if (cachedHit != null)
		{
			allChars = cachedHit;
			_scanLoading = false;
			return;
		}
		var diskHit = tryLoadDiskCharIndex(curScanKey);
		if (diskHit != null)
		{
			_cacheMutex.acquire();
			_cachedChars = diskHit;
			_cachedScanKey = curScanKey;
			_cacheMutex.release();
			allChars = diskHit.copy();
			_scanLoading = false;
			return;
		}
		#end

		allChars = [{id: '', label: 'Song Default', modFolder: '', kind: 'auto', cacheRoot: null}];
		var baseList:Array<OnlineCharEntry> = [];
		var seenBase:Map<String, Bool> = new Map();

		static final SKIP_CHARS:Array<String> = [
			'gf', 'gf-car', 'gf-christmas', 'gf-pixel', 'gf-tankmen',
			'nene', 'nene-christmas', 'nene-dark',
			'pico-speaker', 'bf-holding-gf', 'bf-holding-gf-dead',
			'bf-pixel-opponent', 'sserafim-gf'
		];

		function isIllogicalChar(key:String):Bool
		{
			if (key.endsWith('-dead') || key.endsWith('-speaker') || key.endsWith('-blazin') || key.startsWith('speakers-')) return true;
			for (s in SKIP_CHARS) if (key == s) return true;
			return false;
		}

		function vanillaAssetExists(rawJson:String):Bool
		{
			if (rawJson == null || rawJson.length == 0) return false;
			var prevBypass:Bool = Paths.bypassMods;
			var prevMod:String = Mods.currentModDirectory;
			Paths.bypassMods = true;
			Mods.currentModDirectory = '';
			var found = false;
			try
			{
				var obj:Dynamic = haxe.Json.parse(rawJson);
				if (obj != null && obj.image != null)
				{
					var imgs:Array<String> = Std.string(obj.image).split(',');
					var firstImg = imgs[0].trim();
					if (firstImg.length > 0)
					{
						if (Paths.fileExists('images/' + firstImg + '.png', IMAGE)
							|| Paths.fileExists('images/' + firstImg + '/Animation.json', TEXT))
							found = true;
						#if sys
						if (!found)
						{
							for (root in ['assets/shared', 'assets/base_game/shared', 'assets/full_game/shared', 'assets/week6', 'assets/full_game/week6', 'assets/week5', 'assets/full_game/week5', 'assets/week4', 'assets/full_game/week4', 'assets/base_game/weekend1'])
							{
								if (FileSystem.exists('$root/images/$firstImg.png') || FileSystem.exists('$root/images/$firstImg/Animation.json'))
								{
									found = true;
									break;
								}
							}
						}
						#end
					}
				}
			}
			catch (_:Dynamic) {}
			Paths.bypassMods = prevBypass;
			Mods.currentModDirectory = prevMod;
			return found;
		}

		function pushBaseChar(id:String, rawJson:String)
		{
			if (id == null) return;
			var clean = id.trim();
			if (clean.length == 0 || clean.startsWith('.')) return;
			var key = clean.toLowerCase();
			if (isIllogicalChar(key) || seenBase.exists(key)) return;
			if (rawJson != null && (!vanillaAssetExists(rawJson) || !OnlineCharPreviewUtil.hasDirectionalSingAnims('psych', rawJson))) return;
			seenBase.set(key, true);
			baseList.push({id: clean, label: clean, modFolder: '', kind: 'vanilla', cacheRoot: null});
		}

		try
		{
			for (id in openfl.utils.Assets.list())
			{
				if (id == null || !id.endsWith('.json')) continue;
				var idx = id.indexOf('/characters/');
				if (idx < 0) continue;
				var name = id.substr(idx + '/characters/'.length);
				if (name.indexOf('/') < 0)
				{
					var txt:String = null;
					try { txt = openfl.utils.Assets.getText(id); } catch (_:Dynamic) {}
					pushBaseChar(name.substr(0, name.length - 5), txt);
				}
			}
		}
		catch (_:Dynamic) {}

		#if sys
		for (baseDir in ['assets/shared/characters', 'assets/base_game/shared/characters', 'assets/full_game/shared/characters'])
		{
			if (FileSystem.exists(baseDir) && FileSystem.isDirectory(baseDir))
			{
				try
				{
					for (f in FileSystem.readDirectory(baseDir))
					{
						if (!f.endsWith('.json')) continue;
						var txt:String = null;
						try { txt = File.getContent(baseDir + '/' + f); } catch (_:Dynamic) {}
						pushBaseChar(f.substr(0, f.length - 5), txt);
					}
				}
				catch (_:Dynamic) {}
			}
		}
		for (bc in baseList) allChars.push(bc);
		allChars = sortEntriesBase(allChars);

		#if MODS_ALLOWED
		var enabledMods = Mods.parseList().enabled;
		var modRoots:Array<{name:String, dir:String, cacheRoot:String}> = [];
		var seenMods:Map<String, Bool> = new Map();
		for (m in enabledMods)
		{
			var d = Paths.mods(m);
			if (FileSystem.exists(d) && FileSystem.isDirectory(d))
			{
				seenMods.set(m.toLowerCase(), true);
				modRoots.push({name: m, dir: d, cacheRoot: null});
			}
		}
		// Clean stale index caches from older scan versions
		try
		{
			for (oldName in ['.char_studio_index_v3.json', '.char_studio_index_v4.json'])
			{
				var oldIdx = mobile.StorageUtil.getModsCacheDirectory() + oldName;
				if (FileSystem.exists(oldIdx)) FileSystem.deleteFile(oldIdx);
			}
		}
		catch (_:Dynamic) {}

		_scanLoading = true;
		var token = ++_scanToken;
		Thread.create(function()
		{
			var fullList:Array<OnlineCharEntry> = [{id: '', label: 'Song Default', modFolder: '', kind: 'auto', cacheRoot: null}];
			var seen:Map<String, Bool> = new Map();
			for (bc in baseList)
			{
				seen.set(bc.id.toLowerCase(), true);
				fullList.push(bc);
			}

			function pushModChar(id:String, modFolder:String, kind:String, cacheRoot:String, defFilePath:String, scanRootDir:String)
			{
				if (id == null) return;
				var clean = id.trim();
				if (clean.length == 0 || clean.startsWith('.')) return;
				var key = clean.toLowerCase();
				if (isIllogicalChar(key) || seen.exists(key)) return;
				// reject speaker-only GFs (danceLeft/danceRight), single-loop decorative characters
				// and broken XML/JSON stubs whose spritesheet does not exist on disk (e.g. TennisDemo bf-fuckup-bad)
				try
				{
					var rawDef = File.getContent(defFilePath);
					if (!OnlineCharPreviewUtil.hasDirectionalSingAnims(kind, rawDef)) return;
					if (!OnlineCharPreviewUtil.hasRenderableSkinAssets(scanRootDir, kind, defFilePath, clean, rawDef)) return;
				}
				catch (_:Dynamic)
				{
					return;
				}
				seen.set(key, true);
				fullList.push({id: clean, label: clean, modFolder: modFolder, kind: kind, cacheRoot: cacheRoot});
			}

			for (mr in modRoots)
			{
				var chDir = mr.dir + '/characters';
				if (FileSystem.exists(chDir) && FileSystem.isDirectory(chDir))
				{
					try
					{
						for (f in FileSystem.readDirectory(chDir))
							if (f.toLowerCase().endsWith('.json')) pushModChar(f.substr(0, f.length - 5), mr.name, 'psych', mr.cacheRoot, chDir + '/' + f, mr.dir);
					}
					catch (_:Dynamic) {}
				}
				for (sp in ['', '/shared', '/preload'])
				{
					var vsDir = mr.dir + sp + '/data/characters';
					if (FileSystem.exists(vsDir) && FileSystem.isDirectory(vsDir))
					{
						try
						{
							for (f in FileSystem.readDirectory(vsDir))
								if (f.toLowerCase().endsWith('.json')) pushModChar(f.substr(0, f.length - 5), mr.name, 'vslice', mr.cacheRoot, vsDir + '/' + f, mr.dir);
						}
						catch (_:Dynamic) {}
					}
				}
				var cneRoots:Array<String> = [mr.dir];
				var contentDir = mr.dir + '/content';
				if (FileSystem.exists(contentDir) && FileSystem.isDirectory(contentDir))
				{
					try
					{
						for (sub in FileSystem.readDirectory(contentDir))
						{
							var subPath = contentDir + '/' + sub;
							if (FileSystem.isDirectory(subPath)) cneRoots.push(subPath);
						}
					}
					catch (_:Dynamic) {}
				}
				for (cr in cneRoots)
				{
					var cneChDir = cr + '/data/characters';
					if (FileSystem.exists(cneChDir) && FileSystem.isDirectory(cneChDir))
					{
						try
						{
							for (f in FileSystem.readDirectory(cneChDir))
								if (f.toLowerCase().endsWith('.xml')) pushModChar(f.substr(0, f.length - 4), mr.name, 'codename', mr.cacheRoot, cneChDir + '/' + f, mr.dir);
						}
						catch (_:Dynamic) {}
					}
				}
			}

			fullList = sortEntriesBase(fullList);
			saveDiskCharIndex(curScanKey, fullList);
			_cacheMutex.acquire();
			_cachedChars = fullList;
			_cachedScanKey = curScanKey;
			_cacheMutex.release();

			OnlineManager.runOnMain(function()
			{
				if (!_subAlive || token != _scanToken) return;
				allChars = fullList.copy();
				_scanLoading = false;
				var liveQ:String = getLiveSearchQuery();
				applyFilter(liveQ, false);
			});
		});
		#end
		#else
		for (bc in baseList) allChars.push(bc);
		allChars = sortEntriesBase(allChars);
		#end
	}

	inline function getLiveSearchQuery():String
	{
		if (searchField == null) return '';
		if (searchField.input != null && searchField.input.text != null) return searchField.input.text;
		return (searchField.text != null) ? searchField.text : '';
	}

	static function scoreMatch(c:OnlineCharEntry, rawQ:String, tokens:Array<String>):Int
	{
		var idLow = c.id.toLowerCase();
		var lblLow = c.label.toLowerCase();
		var modLow = c.modFolder.toLowerCase();
		var kindLow = c.kind.toLowerCase();
		var hay = idLow + ' ' + lblLow + ' ' + modLow + ' ' + kindLow;

		for (tk in tokens)
			if (hay.indexOf(tk) < 0) return -1;
		if (idLow == rawQ) return 0;
		if (idLow.startsWith(rawQ)) return 1;
		if (lblLow.startsWith(rawQ)) return 2;
		if (idLow.indexOf(rawQ) >= 0) return 3;
		if (modLow.startsWith(rawQ)) return 4;
		return 5;
	}

	function applyFilter(?overrideQuery:String = null, immediatePreview:Bool = true, ?keepSelectedId:String = null)
	{
		var rawQ:String = (overrideQuery != null) ? overrideQuery : getLiveSearchQuery();
		var q = rawQ.trim().toLowerCase();
		var tokens:Array<String> = [];
		if (q.length > 0)
		{
			for (part in q.split(' '))
			{
				var pt = part.trim();
				if (pt.length > 0) tokens.push(pt);
			}
		}

		var scored:Array<{entry:OnlineCharEntry, score:Int, fav:Bool}> = [];
		for (c in allChars)
		{
			var isFav:Bool = isFavoriteId(c.id);
			if (activeFilterTab == 1 && !isFav) continue;
			if (activeFilterTab == 2 && c.kind != 'auto' && c.kind != 'vanilla') continue;
			if (activeFilterTab == 3 && c.kind != 'auto' && c.kind == 'vanilla') continue;

			if (tokens.length == 0)
				scored.push({entry: c, score: 0, fav: isFav});
			else
			{
				var sc = scoreMatch(c, q, tokens);
				if (sc >= 0) scored.push({entry: c, score: sc, fav: isFav});
			}
		}

		if (scored.length > 1)
		{
			scored.sort(function(a, b)
			{
				var aAuto = (a.entry.kind == 'auto');
				var bAuto = (b.entry.kind == 'auto');
				if (aAuto != bAuto) return aAuto ? -1 : 1;
				if (tokens.length > 0 && a.score != b.score) return a.score - b.score;
				if (a.fav != b.fav) return a.fav ? -1 : 1;
				return Reflect.compare(a.entry.id.toLowerCase(), b.entry.id.toLowerCase());
			});
		}

		filtered = [for (s in scored) s.entry];

		var targetId:String = (keepSelectedId != null && keepSelectedId.length > 0)
			? keepSelectedId.toLowerCase()
			: ((tokens.length == 0) ? (_customSkinMode ? (_customEquippedSkin != null ? _customEquippedSkin.trim().toLowerCase() : '') : OnlineManager.getSkin().trim().toLowerCase()) : '');
		selectedIdx = 0;
		if (targetId.length > 0)
		{
			for (i in 0...filtered.length)
			{
				if (filtered[i].id.toLowerCase() == targetId)
				{
					selectedIdx = i;
					break;
				}
			}
		}
		scrollOffset = Std.int(Math.max(0, Math.min(filtered.length - VISIBLE_ROWS, selectedIdx - 2)));
		rebuildRows();
		if (immediatePreview)
		{
			_pendingPreviewRefresh = false;
			refreshPreview();
		}
		else
		{
			_pendingPreviewRefresh = true;
			_previewDebounceTimer = 0.14;
		}
	}

	static function clearGroupDestroy(grp:FlxGroup)
	{
		if (grp == null) return;
		var membersCopy = grp.members.copy();
		grp.clear();
		for (m in membersCopy)
		{
			if (m != null)
				try { m.destroy(); } catch (_:Dynamic) {}
		}
	}

	function evictOwnedGraphicKeys(keys:Array<String>)
	{
		if (keys == null || keys.length == 0) return;
		for (k in keys)
		{
			if (k == null || k.length == 0) continue;
			var g = Paths.currentTrackedAssets.get(k);
			if (g != null && !g.isDestroyed && g.useCount <= 0)
			{
				Paths.currentTrackedAssets.remove(k);
				Paths.localTrackedAssets.remove(k);
				try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
			}
		}
	}

	function disposePreviewAssets(forceGc:Bool = false)
	{
		if (previewChar != null)
		{
			if (stageGroup != null) stageGroup.remove(previewChar, true);
			try { previewChar.destroy(); } catch (_:Dynamic) {}
			previewChar = null;
		}
		if (previewIcon != null)
		{
			if (headerIconGroup != null) headerIconGroup.remove(previewIcon, true);
			try { previewIcon.destroy(); } catch (_:Dynamic) {}
			previewIcon = null;
		}
		clearGroupDestroy(stageGroup);
		clearGroupDestroy(headerIconGroup);

		if (forceGc)
		{
			// full cleanup on modal exit: free all studio-cached skins except the one just equipped
			var keepId:String = _lastEquippedSkinId != null ? _lastEquippedSkinId.trim().toLowerCase() : '';
			var keepKeySet:Map<String, Bool> = new Map();
			if (keepId.length > 0)
			{
				if (_curPreviewSkinId.toLowerCase() == keepId)
					for (k in _previewOwnedKeys) keepKeySet.set(k, true);
				for (slot in _studioLruSlots)
					if (slot.id.toLowerCase() == keepId)
						for (k in slot.keys) keepKeySet.set(k, true);
			}
			var toFree:Array<String> = [];
			for (k in _previewOwnedKeys)
				if (!keepKeySet.exists(k)) toFree.push(k);
			for (slot in _studioLruSlots)
				for (k in slot.keys)
					if (!keepKeySet.exists(k)) toFree.push(k);
			_previewOwnedKeys = [];
			_studioLruSlots = [];
			_curPreviewSkinId = '';
			evictOwnedGraphicKeys(toFree);
			#if cpp
			try { cpp.vm.Gc.run(true); } catch (_:Dynamic) {}
			#end
			return;
		}

		if (_previewOwnedKeys.length > 0)
		{
			if (_curPreviewSkinId.length > 0)
			{
				var lowCur = _curPreviewSkinId.toLowerCase();
				var merged:Array<String> = _previewOwnedKeys.copy();
				var i = _studioLruSlots.length - 1;
				while (i >= 0)
				{
					if (_studioLruSlots[i].id.toLowerCase() == lowCur)
					{
						for (ok in _studioLruSlots[i].keys)
							if (!merged.contains(ok)) merged.push(ok);
						_studioLruSlots.splice(i, 1);
					}
					i--;
				}
				_studioLruSlots.push({id: _curPreviewSkinId, keys: merged});
				while (_studioLruSlots.length > MAX_STUDIO_LRU)
				{
					var evicted = _studioLruSlots.shift();
					if (evicted != null) evictOwnedGraphicKeys(evicted.keys);
				}
			}
			else
			{
				evictOwnedGraphicKeys(_previewOwnedKeys);
			}
			_previewOwnedKeys = [];
		}

		_previewSwitchCount++;
		if (_previewSwitchCount % 5 == 0)
		{
			#if cpp
			try { cpp.vm.Gc.run(false); } catch (_:Dynamic) {}
			#end
		}
	}

	function scrollBy(delta:Int)
	{
		if (filtered.length <= VISIBLE_ROWS) return;
		var next = Std.int(Math.max(0, Math.min(filtered.length - VISIBLE_ROWS, scrollOffset + delta)));
		if (next == scrollOffset) return;
		scrollOffset = next;
		rebuildRows();
	}

	function scrollToIndex(idx:Int)
	{
		if (filtered.length <= VISIBLE_ROWS) return;
		var next = Std.int(Math.max(0, Math.min(filtered.length - VISIBLE_ROWS, idx)));
		if (next == scrollOffset) return;
		scrollOffset = next;
		rebuildRows();
	}

	function scrubScrollbarToY(mouseY:Float)
	{
		if (filtered.length <= VISIBLE_ROWS) return;
		var maxScroll:Int = filtered.length - VISIBLE_ROWS;
		var ratio = VISIBLE_ROWS / filtered.length;
		var thumbH = Math.max(30, _scrollTrackH * ratio);
		var usableH = Math.max(1.0, _scrollTrackH - thumbH);
		var frac = Math.max(0.0, Math.min(1.0, (mouseY - _scrollTrackY - thumbH * 0.5) / usableH));
		var next = Math.round(frac * maxScroll);
		if (next != scrollOffset)
		{
			scrollOffset = next;
			rebuildRows();
		}
	}

	function getKindBadge(kind:String):{label:String, bg:Int, fg:Int}
	{
		return switch (kind)
		{
			case 'auto': {label: 'AUTO', bg: 0xFF2A7CF8, fg: 0xFFFFFFFF};
			case 'vslice': {label: 'V-SLICE', bg: 0xFF9333EA, fg: 0xFFFFFFFF};
			case 'codename': {label: 'CNE', bg: 0xFF059669, fg: 0xFFFFFFFF};
			case 'psych': {label: 'MOD', bg: 0xFFD97706, fg: 0xFFFFFFFF};
			default: {label: 'BASE', bg: 0xFF475569, fg: 0xFFFFFFFF};
		};
	}

	function rebuildRows()
	{
		clearGroupDestroy(rowsGroup);
		var suffix = _scanLoading ? '  (scanning...)' : '';
		countTxt.text = '${filtered.length} / ${allChars.length}$suffix';

		if (filtered.length <= VISIBLE_ROWS)
		{
			scrollThumb.visible = false;
		}
		else
		{
			scrollThumb.visible = true;
			var ratio = VISIBLE_ROWS / filtered.length;
			var thumbH = Math.max(30, _listH * ratio);
			var maxScroll = Math.max(1, filtered.length - VISIBLE_ROWS);
			scrollThumb.setGraphicSize(6, Std.int(thumbH));
			scrollThumb.updateHitbox();
			scrollThumb.y = _listY + (scrollOffset / maxScroll) * (_listH - thumbH);
		}

		if (filtered.length == 0)
		{
			var emptyTitle = (activeFilterTab == 1) ? 'No favorite characters yet.' : 'No characters match.';
			var emptySub = (activeFilterTab == 1)
				? 'Click the star to pin a favorite.'
				: 'Try another search word or switch tabs.';
			rowsGroup.add(MiuixUI.makeText(_listX + 20, _listY + 132, _listW - 40, emptyTitle, 15, OnlineUiKit.TXT_PRIMARY, true, CENTER, overlayCam));
			rowsGroup.add(MiuixUI.makeText(_listX + 20, _listY + 158, _listW - 40, emptySub, 11, OnlineUiKit.TXT_MUTED, false, CENTER, overlayCam));
			var resetBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_listX + (_listW - 144) * 0.5, _listY + 194, 144, 34, activeFilterTab == 1 ? 'Show All' : 'Reset', function()
			{
				if (searchField != null) searchField.text = '';
				_lastSearchText = '';
				if (clearSearchBtn != null) clearSearchBtn.visible = false;
				activeFilterTab = 0;
				refreshTabStyles();
				applyFilter('', true);
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 12, overlayCam), 12);
			rowsGroup.add(resetBtn);
			return;
		}

		var curEquippedId:String = _customSkinMode
			? (_customEquippedSkin != null ? _customEquippedSkin.trim() : '')
			: OnlineManager.getSkin().trim();
		for (slot in 0...VISIBLE_ROWS)
		{
			var idx = scrollOffset + slot;
			if (idx >= filtered.length) break;
			var item = filtered[idx];
			var ry = _listY + slot * (ROW_H + ROW_GAP);
			var isSel = (idx == selectedIdx);
			var isEq = (item.id.toLowerCase() == curEquippedId.toLowerCase());
			var isFav:Bool = isFavoriteId(item.id);
			var hasStar = (item.id.length > 0);
			var pickIdx = idx;
			var itemIdCopy = item.id;

			var rowMainW:Int = hasStar ? (_listW - 38) : _listW;
			var rowFill:Int = isSel ? 0x46277AF7 : 0x16FFFFFF;
			var rowHover:Int = isSel ? 0x623B82F6 : 0x2AFFFFFF;
			var rowRim:Int = isSel ? 0x8860A5FA : 0x22FFFFFF;
			var rowRimHov:Int = isSel ? 0xAA93C5FD : 0x46FFFFFF;
			var btn = styleStudioGlassBtn(new MiuixButton(_listX, ry, rowMainW, ROW_H, '', function()
			{
				if (selectedIdx == pickIdx)
					confirmSelection();
				else
				{
					selectedIdx = pickIdx;
					rebuildRows();
					refreshPreview();
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
				}
			}, rowFill, rowHover, 0xFFF4F7FC, 12, 13, overlayCam),
				rowFill, rowHover, rowRim, rowRimHov, 0xFFF4F7FC, 12);
			rowsGroup.add(btn);

			var textOffX:Float = 14;
			var nameStr = item.label;
			if (nameStr.length > 25) nameStr = nameStr.substr(0, 24) + '…';
			var nameT = makeStudioText(_listX + textOffX, ry + 7, 290, nameStr, 14, isSel ? 0xFF93C5FD : 0xFFF4F7FC, true, LEFT);
			rowsGroup.add(nameT);

			var subStr = item.id.length == 0
				? 'Automatic per song'
				: (item.modFolder.length > 0 ? item.modFolder : 'Base Game');
			if (subStr.length > 38) subStr = subStr.substr(0, 37) + '…';
			rowsGroup.add(makeStudioText(_listX + textOffX, ry + 25, 300, subStr, 10, 0xFF9AA7BD, false, LEFT));

			if (isEq && item.id.length > 0)
			{
				var eqPillW = 74;
				rowsGroup.add(MiuixUI.makeRoundedSprite(_listX + rowMainW - eqPillW - 8, ry + 12, eqPillW, 20, OnlineUiKit.ACCENT_GREEN, 8, 0, 0, overlayCam));
				rowsGroup.add(makeStudioText(_listX + rowMainW - eqPillW - 8, ry + 15, eqPillW, 'EQUIPPED', 8, 0xFFFFFFFF, true, CENTER));
			}
			else
			{
				var badge = getKindBadge(item.kind);
				var pillW = 58;
				rowsGroup.add(MiuixUI.makeRoundedSprite(_listX + rowMainW - pillW - 8, ry + 12, pillW, 20, badge.bg, 8, 0, 0, overlayCam));
				rowsGroup.add(makeStudioText(_listX + rowMainW - pillW - 8, ry + 15, pillW, badge.label, 8, badge.fg, true, CENTER));
			}

			if (hasStar)
			{
				var starBtnX:Float = _listX + _listW - 34;
				var starFill:Int = isFav ? 0x4DF59E0B : 0x16FFFFFF;
				var starHover:Int = isFav ? 0x6EFBBF24 : 0x2CFFFFFF;
				var starRim:Int = isFav ? 0x88FACC15 : 0x24FFFFFF;
				var starBtn = styleStudioGlassBtn(new MiuixButton(starBtnX, ry + 6, 34, 33, '', function()
				{
					toggleFavoriteId(itemIdCopy);
				}, starFill, starHover, 0xFFFACC15, 10, 12, overlayCam),
					starFill, starHover, starRim, 0xAAFEF08A, 0xFFFACC15, 10);
				rowsGroup.add(starBtn);
				rowsGroup.add(makeStarSprite(starBtnX + 8, ry + 13, 18, isFav));
			}
		}
	}

	function applyPreviewAnimOffset(animName:String)
	{
		if (previewChar == null) return;
		var effAnim:String = previewChar.getAnimationName();
		if (effAnim == null || effAnim.length == 0) effAnim = animName != null ? animName : '';
		_prevLastAnim = effAnim;
		_prevLastFrameW = previewChar.getLiveMirrorFrameWidth();
		if (previewChar.isVSliceChar && !previewChar.isAnimateAtlas)
		{
			previewChar.offset.set(_prevBaseOffX, _prevBaseOffY);
			var vsDa = previewChar.animOffsets.get(effAnim);
			var vsEffX:Float = previewChar.getEffectiveAnimOffsetX(effAnim);
			var vsEffY:Float = (vsDa != null && vsDa.length >= 2) ? vsDa[1] : previewChar.vsliceAnimOffY;
			@:privateAccess previewChar.setVSliceOffset(vsEffX, vsEffY);
			return;
		}
		var effX:Float = previewChar.getEffectiveAnimOffsetX(effAnim);
		var da = previewChar.animOffsets.get(effAnim);
		var ay:Float = da != null ? da[1] : _prevIdleRawY;
		if (Math.abs(_prevScaleK - 1.0) <= 0.002)
		{
			if (previewChar.isOnlineHorizontallyMirrored() && !previewChar.isVSliceChar)
				previewChar.offset.set(effX, ay);
		}
		else
		{
			previewChar.offset.set(
				_prevBaseOffX + (effX - _prevIdleRawX) * _prevScaleK,
				_prevBaseOffY + (ay - _prevIdleRawY) * _prevScaleK
			);
		}
		previewChar.setOnlineEmoteIdleOffset(_prevBaseOffX, _prevBaseOffY);
		previewChar.clampOnlineEmoteOffset(_prevBaseOffX, _prevBaseOffY);
	}

	function resolveSingAnimForDir(dir:Int):String
	{
		if (previewChar == null || dir < 0 || dir > 3) return null;
		var anim = SING_ANIMS[dir];
		if (!previewChar.hasAnimation(anim))
		{
			if (dir == 0 && previewChar.hasAnimation('singRIGHT')) anim = 'singRIGHT';
			else if (dir == 3 && previewChar.hasAnimation('singLEFT')) anim = 'singLEFT';
			else return null;
		}
		return anim;
	}

	#if mobile
	function syncMobilePoseStrums()
	{
		for (d in 0..._mobilePoseStrums.length)
		{
			var st = _mobilePoseStrums[d];
			if (st == null || st.animation == null) continue;
			var held:Bool = _poseHeldStack.contains(d);
			var cur:String = (st.animation.curAnim != null) ? st.animation.curAnim.name : '';
			if (held)
			{
				if (cur != 'confirm') st.playAnim('confirm', true);
			}
			else
			{
				if (cur != 'static') st.playAnim('static', true);
			}
		}
	}
	#end

	function resolveMissAnimForDir(dir:Int):String
	{
		if (previewChar == null || dir < 0 || dir > 3) return null;
		var missAnim = SING_ANIMS[dir] + 'miss';
		if (previewChar.hasAnimation(missAnim)) return missAnim;
		if (dir == 0 && previewChar.hasAnimation('singRIGHTmiss')) return 'singRIGHTmiss';
		if (dir == 3 && previewChar.hasAnimation('singLEFTmiss')) return 'singLEFTmiss';
		return null;
	}

	function pressPreviewPoseDir(dir:Int, miss:Bool = false)
	{
		if (previewChar == null || dir < 0 || dir > 3) return;
		_emoteHoldTimer = 0;
		_danceTimer = 0;
		_poseHeldStack.remove(dir);
		_poseHeldStack.push(dir);
		_activePoseDir = dir;
		_activePoseMiss = miss;
		_activeHoldElapsed = 0.0;
		_sustainRepeatTimer = 0.16;
		_poseHoldTimer = 0.72;
		#if mobile
		syncMobilePoseStrums();
		#end
		if (miss)
		{
			var mAnim = resolveMissAnimForDir(dir);
			if (mAnim != null)
			{
				previewChar.color = FlxColor.WHITE;
				previewChar.playAnim(mAnim, true);
				previewChar.holdTimer = 0;
				applyPreviewAnimOffset(mAnim);
			}
			else
			{
				var sAnim = resolveSingAnimForDir(dir);
				if (sAnim != null)
				{
					previewChar.color = 0xFF9966CC;
					previewChar.playAnim(sAnim, true);
					previewChar.holdTimer = 0;
					applyPreviewAnimOffset(sAnim);
				}
			}
			try { FlxG.sound.play(Paths.soundRandom('missnote', 1, 3), 0.38); } catch (_:Dynamic) {}
		}
		else
		{
			previewChar.color = FlxColor.WHITE;
			var anim = resolveSingAnimForDir(dir);
			if (anim != null)
			{
				previewChar.playAnim(anim, true);
				if (!OnlineManager.getMuteOwnSingSounds())
					previewChar.playAnimSound(anim, true);
				previewChar.holdTimer = 0;
				applyPreviewAnimOffset(anim);
			}
		}
	}

	function releasePreviewPoseDir(dir:Int)
	{
		var wasTop = (_poseHeldStack.length > 0 && _poseHeldStack[_poseHeldStack.length - 1] == dir);
		_poseHeldStack.remove(dir);
		#if mobile
		syncMobilePoseStrums();
		#end
		if (previewChar == null) return;
		if (_poseHeldStack.length > 0)
		{
			if (wasTop)
			{
				var resumeDir:Int = _poseHeldStack[_poseHeldStack.length - 1];
				_activePoseDir = resumeDir;
				_activePoseMiss = false;
				_activeHoldElapsed = 0.0;
				_danceTimer = 0;
				_sustainRepeatTimer = 0.16;
				_poseHoldTimer = 0.72;
				previewChar.color = FlxColor.WHITE;
				var anim = resolveSingAnimForDir(resumeDir);
				if (anim != null)
				{
					previewChar.playAnim(anim, true);
					previewChar.holdTimer = 0;
					applyPreviewAnimOffset(anim);
				}
			}
		}
		else if (wasTop)
		{
			_activePoseDir = -1;
			_activePoseMiss = false;
			_danceTimer = 0;
			previewChar.holdTimer = 0;
			// smooth quick tail after holding a long note
			_poseHoldTimer = (_activeHoldElapsed >= 0.24) ? 0.28 : 0.68;
		}
	}

	function resetPreviewToIdle()
	{
		_poseHeldStack = [];
		_keyHeldState = [false, false, false, false];
		_btnHeldDir = -1;
		_activePoseDir = -1;
		_activePoseMiss = false;
		_poseHoldTimer = 0;
		_emoteHoldTimer = 0;
		#if mobile
		syncMobilePoseStrums();
		#end
		if (previewChar != null)
		{
			previewChar.color = FlxColor.WHITE;
			previewChar.dance();
			applyPreviewAnimOffset(previewChar.getAnimationName());
		}
	}

	function triggerPreviewEmote(animName:String)
	{
		if (previewChar == null || animName == null || !previewChar.hasAnimation(animName)) return;
		_poseHeldStack = [];
		_activePoseDir = -1;
		_activePoseMiss = false;
		_poseHoldTimer = 0;
		_danceTimer = 0;
		#if mobile
		syncMobilePoseStrums();
		#end
		previewChar.color = FlxColor.WHITE;
		previewChar.playAnim(animName, true);
		previewChar.playAnimSound(animName, true);
		previewChar.holdTimer = 0;
		applyPreviewAnimOffset(animName);
		_emoteHoldTimer = OnlineEmoteWheel.estimateAnimDuration(previewChar, animName);
	}

	function refreshPreview()
	{
		var token:Int = ++_previewLoadToken;
		disposePreviewAssets(false);
		_poseHeldStack = [];
		_keyHeldState = [false, false, false, false];
		_btnHeldDir = -1;
		_activePoseDir = -1;
		_activePoseMiss = false;
		_poseHoldTimer = 0;
		_emoteHoldTimer = 0;
		_danceTimer = 0;
		_prevLastFrameW = -1.0;
		#if mobile
		syncMobilePoseStrums();
		#end
		_previewEmotes = [];
		_emotePage = 0;

		refreshPreviewFavButton();
		refreshSingSfxButton();
		if (filtered.length == 0 || selectedIdx < 0 || selectedIdx >= filtered.length)
		{
			setLoaderVisible(false);
			rebuildEmoteStrip();
			previewNameTxt.text = 'No Selection';
			previewSubTxt.text = 'Adjust your search to preview.';
			previewKindBg.color = 0xFF334155;
			previewKindTxt.text = '--';
			previewKindTxt.color = 0xFFFFFFFF;
			return;
		}
		var item = filtered[selectedIdx];
		var badge = getKindBadge(item.kind);
		previewKindBg.color = badge.bg;
		previewKindTxt.text = badge.label;
		previewKindTxt.color = badge.fg;

		var dispName = item.label;
		if (dispName.length > 23) dispName = dispName.substr(0, 22) + '…';
		previewNameTxt.text = dispName;

		if (item.id.length == 0)
		{
			setLoaderVisible(false);
			rebuildEmoteStrip();
			previewSubTxt.text = 'Uses each song\'s original character.';
			var autoTitle = MiuixUI.makeText(20, _stageH * 0.5 - 38, _stageW - 40, 'Song Default', 24, OnlineUiKit.TXT_PRIMARY, true, CENTER, stagePreviewCam);
			stageGroup.add(autoTitle);
			var autoDesc = MiuixUI.makeText(24, _stageH * 0.5 - 4, _stageW - 48, 'Matches each song automatically', 12, OnlineUiKit.TXT_SECONDARY, false, CENTER, stagePreviewCam);
			stageGroup.add(autoDesc);
			return;
		}

		previewSubTxt.text = item.modFolder.length > 0
			? ((item.cacheRoot != null ? 'Cached: ' : '') + item.modFolder)
			: 'Base Game';

		#if sys
		setLoaderVisible(true);
		rebuildEmoteStrip();
		var asPlayerSnap:Bool = _previewAsPlayer;
		var effectiveRoot:String = (item.cacheRoot != null && item.cacheRoot.length > 0) ? item.cacheRoot : (item.modFolder.length > 0 ? Paths.mods(item.modFolder) : '');
		var itemSnap = {id: item.id, modFolder: item.modFolder, kind: item.kind, cacheRoot: item.cacheRoot, root: effectiveRoot};
		// snapshot currently loaded GPU/RAM keys on main thread so worker skips re-decoding hot LRU skins
		var hotKeysSnap:Map<String, Bool> = new Map();
		for (hk in Paths.currentTrackedAssets.keys())
		{
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(hk)))
				hotKeysSnap.set(hk, true);
		}
		Thread.create(function()
		{
			var resolvedSrc:OnlineCharPreviewUtil.SkinSourceInfo = null;
			var pre:Dynamic = null;
			try
			{
				if (itemSnap.kind != 'vanilla' && itemSnap.root.length > 0)
				{
					var cleanRoot = itemSnap.root.replace('\\', '/');
					while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);
					var defPath:String = switch (itemSnap.kind)
					{
						case 'vslice':
							var p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cleanRoot, 'data/characters/${itemSnap.id}.json');
							if (p == null) p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cleanRoot, 'shared/data/characters/${itemSnap.id}.json');
							if (p == null) p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cleanRoot, 'preload/data/characters/${itemSnap.id}.json');
							p;
						case 'codename':
							OnlineCharPreviewUtil.findCodenameCharXmlPath(cleanRoot, itemSnap.id);
						default:
							OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cleanRoot, 'characters/${itemSnap.id}.json');
					};
					if (defPath != null)
					{
						resolvedSrc = {
							kind: itemSnap.kind,
							rootDir: cleanRoot,
							modFolder: (itemSnap.cacheRoot != null && itemSnap.cacheRoot.length > 0) ? '' : itemSnap.modFolder,
							defPath: defPath,
							actualId: itemSnap.id
						};
						// reuse an already-built optimized mirror if present, never block studio preview re-encoding PNGs on CPU
						resolvedSrc = OnlineCharPreviewUtil.resolveExistingOptimizedSkinSource(resolvedSrc, itemSnap.id);
					}
				}
				if (_subAlive && token == _previewLoadToken)
				{
					var useRootPre:String = (resolvedSrc != null && resolvedSrc.rootDir.length > 0) ? resolvedSrc.rootDir : itemSnap.root;
					var useKindPre:String = (resolvedSrc != null) ? resolvedSrc.kind : itemSnap.kind;
					var useModPre:String = (resolvedSrc != null) ? resolvedSrc.modFolder : ((itemSnap.cacheRoot != null && itemSnap.cacheRoot.length > 0) ? '' : itemSnap.modFolder);
					pre = OnlineCharPreviewUtil.preDecodeSkinSourceOffThread(resolvedSrc, itemSnap.id, useKindPre, useModPre, useRootPre, hotKeysSnap);
				}
			}
			catch (_:Dynamic) {}

			OnlineManager.runOnMain(function()
			{
				if (!_subAlive || token != _previewLoadToken)
				{
					if (pre != null && pre.image != null)
					{
						try { pre.image.data = null; } catch (_:Dynamic) {}
						pre.image = null;
					}
					return;
				}
				var preInjectTracked:Map<String, Bool> = new Map();
				for (tk in Paths.currentTrackedAssets.keys()) preInjectTracked.set(tk, true);
				if (pre != null)
					OnlineCharPreviewUtil.injectPreDecodedImage(pre, itemSnap.id);
				mountPreviewOnMain(itemSnap, resolvedSrc, asPlayerSnap, preInjectTracked);
			});
		});
		#else
		mountPreviewOnMain({id: item.id, modFolder: item.modFolder, kind: item.kind, cacheRoot: item.cacheRoot, root: ''}, null, _previewAsPlayer);
		#end
	}

	function mountPreviewOnMain(
		item:{id:String, modFolder:String, kind:String, cacheRoot:String, root:String},
		resolvedSrc:OnlineCharPreviewUtil.SkinSourceInfo,
		asPlayer:Bool,
		?preInjectTracked:Map<String, Bool> = null
	)
	{
		setLoaderVisible(false);
		_curPreviewSkinId = item != null && item.id != null ? item.id : '';
		var preTrackedKeys:Map<String, Bool> = preInjectTracked;
		if (preTrackedKeys == null)
		{
			preTrackedKeys = new Map();
			for (k in Paths.currentTrackedAssets.keys()) preTrackedKeys.set(k, true);
		}

		var prevBypass = Paths.bypassMods;
		var prevMod = Mods.currentModDirectory;
		var prevCache = Mods.onlineModCacheRoot;
		var prevStrict = Mods.onlineStrictCacheOnly;
		var prevVsForce = backend.VSliceModCompat.onlineForceActive;

		try
		{
			var useRoot:String = (resolvedSrc != null && resolvedSrc.rootDir.length > 0) ? resolvedSrc.rootDir : item.root;
			var useKind:String = (resolvedSrc != null) ? resolvedSrc.kind : item.kind;
			var useMod:String = (resolvedSrc != null) ? resolvedSrc.modFolder : ((item.cacheRoot != null && item.cacheRoot.length > 0) ? '' : item.modFolder);

			if (useKind == 'codename' && useRoot.length > 0)
			{
				#if sys
				previewChar = OnlineCharPreviewUtil.spawnCodenamePreviewChar(item.id, useRoot, asPlayer);
				#end
			}
			else if (useKind == 'vanilla' || useRoot.length == 0)
			{
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				previewChar = new Character(0, 0, item.id, asPlayer);
			}
			else
			{
				Paths.bypassMods = false;
				Mods.currentModDirectory = useMod;
				Mods.onlineModCacheRoot = useRoot + '/';
				Mods.onlineStrictCacheOnly = (useMod == null || useMod.length == 0);
				if (useKind == 'vslice') backend.VSliceModCompat.onlineForceActive = true;
				previewChar = new Character(0, 0, item.id, asPlayer);
			}

			var hasValidRender:Bool = (previewChar != null && !previewChar.missingCharacter);
			#if flxanimate
			if (hasValidRender && previewChar.isAnimateAtlas)
				hasValidRender = (previewChar.atlas != null && previewChar.atlas.frames != null && previewChar.atlas.frames.parent != null);
			else
			#end
			if (hasValidRender)
				hasValidRender = (previewChar.frames != null && previewChar.graphic != null && !previewChar.graphic.isDestroyed);

			if (hasValidRender)
			{
				previewChar.scrollFactor.set();
				previewChar.cameras = [stagePreviewCam];
				if (useRoot != null && useRoot.length > 0)
					previewChar.onlineSoundRootDir = useRoot;
				previewChar.enableOnlineMirrorOffsets();
				previewChar.dance();

				var floorY = _stageH - 26.0;
				var grounded = OnlineCharPreviewUtil.positionGrounded(
					previewChar,
					_stageW * 0.5,
					floorY,
					_stageW - 44.0,
					_stageH - 58.0,
					true,
					1.55
				);
				if (grounded.bounds != null && (previewChar.y + grounded.bounds.top) < 14.0)
					previewChar.y += Math.ceil(14.0 - (previewChar.y + grounded.bounds.top));
				_prevScaleK = grounded.heightScale;
				_prevBaseOffX = grounded.baseOffX;
				_prevBaseOffY = grounded.baseOffY;
				var initAnim = previewChar.getAnimationName() != null ? previewChar.getAnimationName() : '';
				_prevIdleRawX = previewChar.getEffectiveAnimOffsetX(initAnim);
				_prevIdleRawY = grounded.idleRawY;
				_prevLastAnim = initAnim;
				_prevLastFrameW = previewChar.getLiveMirrorFrameWidth();
				stageGroup.add(previewChar);

				#if flxanimate
				var lipOv = states.stages.Sserafim.createStandaloneLipOverlay(previewChar, stagePreviewCam, item.modFolder);
				if (lipOv != null) stageGroup.add(lipOv);
				#end

				_previewEmotes = OnlineEmoteWheel.detectEmotes(previewChar);
				_emotePage = 0;

				try
				{
					previewIcon = new HealthIcon(previewChar.healthIcon, true);
					#if sys
					if (useRoot.length > 0 && useKind != 'vanilla')
					{
						var icPath = OnlineCharPreviewUtil.resolveSkinIconPath(useRoot, useKind, previewChar.healthIcon);
						if (icPath != null) previewIcon.changeIcon(previewChar.healthIcon, true, 'disk::' + icPath);
					}
					#end
					var iconMax = Math.max(1.0, Math.max(previewIcon.frameWidth, previewIcon.frameHeight));
					var iconSc = Math.min(0.42, 42.0 / iconMax);
					previewIcon.autoAdjustOffset = false;
					previewIcon.scale.set(iconSc, iconSc);
					previewIcon.updateHitbox();
					previewIcon.origin.set(previewIcon.frameWidth * 0.5, previewIcon.frameHeight * 0.5);
					previewIcon.offset.set(0.5 * (previewIcon.frameWidth - previewIcon.width), 0.5 * (previewIcon.frameHeight - previewIcon.height));
					previewIcon.scrollFactor.set();
					previewIcon.cameras = [overlayCam];
					var badgeCx:Float = _cardX + 14 + 8 + 24;
					var badgeCy:Float = _cardY + 12 + 6 + 24;
					previewIcon.x = Math.round(badgeCx - previewIcon.width * 0.5);
					previewIcon.y = Math.round(badgeCy - previewIcon.height * 0.5);
					headerIconGroup.add(previewIcon);
				}
				catch (_:Dynamic) {}
			}
			else
			{
				if (previewChar != null)
				{
					try { previewChar.destroy(); } catch (_:Dynamic) {}
					previewChar = null;
				}
				stageGroup.add(MiuixUI.makeText(24, _stageH * 0.5 - 16, _stageW - 48, 'Preview unavailable\n(${item.id})', 13, OnlineUiKit.TXT_SECONDARY, true, CENTER, stagePreviewCam));
			}
		}
		catch (_:Dynamic)
		{
			previewChar = null;
			stageGroup.add(MiuixUI.makeText(24, _stageH * 0.5 - 16, _stageW - 48, 'Preview unavailable\n(${item.id})', 13, OnlineUiKit.TXT_SECONDARY, true, CENTER, stagePreviewCam));
		}

		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevMod;
		Mods.onlineModCacheRoot = prevCache;
		Mods.onlineStrictCacheOnly = prevStrict;
		backend.VSliceModCompat.onlineForceActive = prevVsForce;

		rebuildEmoteStrip();
		refreshSingSfxButton();

		for (k in Paths.currentTrackedAssets.keys())
		{
			if (!preTrackedKeys.exists(k) && !_previewOwnedKeys.contains(k))
				_previewOwnedKeys.push(k);
		}
		if (previewChar != null)
		{
			if (previewChar.graphic != null && previewChar.graphic.key != null && !preTrackedKeys.exists(previewChar.graphic.key) && !_previewOwnedKeys.contains(previewChar.graphic.key))
				_previewOwnedKeys.push(previewChar.graphic.key);
			if (previewChar.frames != null && previewChar.frames.parent != null && previewChar.frames.parent.key != null && !preTrackedKeys.exists(previewChar.frames.parent.key) && !_previewOwnedKeys.contains(previewChar.frames.parent.key))
				_previewOwnedKeys.push(previewChar.frames.parent.key);
			#if flxanimate
			if (previewChar.isAnimateAtlas && previewChar.atlas != null && previewChar.atlas.frames != null && previewChar.atlas.frames.parent != null && previewChar.atlas.frames.parent.key != null)
			{
				var ak = previewChar.atlas.frames.parent.key;
				if (!preTrackedKeys.exists(ak) && !_previewOwnedKeys.contains(ak))
					_previewOwnedKeys.push(ak);
			}
			#end
		}
	}

	function refreshSingSfxButton()
	{
		if (_singSfxBtn == null) return;
		var show:Bool = (previewChar != null && !previewChar.missingCharacter && previewChar.hasSingAnimSounds());
		_singSfxBtn.visible = show;
		_singSfxBtn.active = show;
		if (!show) return;
		var muted:Bool = OnlineManager.getMuteOwnSingSounds();
		_singSfxBtn.setText(muted
			? Language.getPhrase('online_voice_sfx_off', 'Voice SFX: OFF')
			: Language.getPhrase('online_voice_sfx_on', 'Voice SFX: ON'));
		OnlineUiKit.styleModernButton(
			_singSfxBtn,
			muted ? OnlineUiKit.ACCENT_AMBER_BG : OnlineUiKit.BTN_SECONDARY,
			muted ? (OnlineUiKit.isDarkMode ? 0xFF4F3D19 : 0xFFFDE68A) : OnlineUiKit.BTN_SECONDARY_HOVER,
			0,
			muted ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.BTN_SECONDARY_TXT,
			9
		);
	}

	function confirmSelection()
	{
		refreshPreviewFavButton();
		if (filtered.length == 0 || selectedIdx < 0 || selectedIdx >= filtered.length) return;
		var chosen = filtered[selectedIdx].id;
		_lastEquippedSkinId = chosen != null ? chosen : '';
		FlxG.sound.play(Paths.sound('confirmMenu'));
		if (!_customSkinMode) OnlineManager.setSkin(chosen);
		if (onPicked != null) onPicked(chosen);
		closeModal();
	}

	function closeModal()
	{
		backend.ui.MiuixUI.consumePointerClick(0.24);
		_subAlive = false;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		OnlineManager.setPickingSkin(false);
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		close();
	}

	function updateHoldPoseInputs(elapsed:Float, mPos:flixel.math.FlxPoint)
	{
		#if mobile
		// touch press-and-hold (and smooth finger slide) directly on the 4 game arrow sprites
		// touching the same arrow slot with 2 fingers simultaneously triggers the miss pose + sound
		var touchCountForRect = function(r:{x:Float, y:Float, w:Float, h:Float, dir:Int}):Int
		{
			var cnt = 0;
			if (FlxG.touches != null && FlxG.touches.list != null)
			{
				for (t in FlxG.touches.list)
				{
					if (t == null || (!t.pressed && !t.justPressed)) continue;
					var tp = t.getScreenPosition(overlayCam);
					if (tp.x >= r.x && tp.x <= r.x + r.w && tp.y >= r.y && tp.y <= r.y + r.h) cnt++;
				}
			}
			return cnt;
		};
		if (FlxG.mouse.justPressed)
		{
			for (r in _poseBtnRects)
			{
				if (mPos.x >= r.x && mPos.x <= r.x + r.w && mPos.y >= r.y && mPos.y <= r.y + r.h)
				{
					var wantMiss = touchCountForRect(r) >= 2;
					if (_btnHeldDir != r.dir || (wantMiss && !_activePoseMiss))
					{
						if (_btnHeldDir >= 0 && _btnHeldDir != r.dir) releasePreviewPoseDir(_btnHeldDir);
						_btnHeldDir = r.dir;
						pressPreviewPoseDir(r.dir, wantMiss);
					}
					break;
				}
			}
		}
		else if (_btnHeldDir >= 0)
		{
			if (!FlxG.mouse.pressed)
			{
				var relDir:Int = _btnHeldDir;
				_btnHeldDir = -1;
				releasePreviewPoseDir(relDir);
			}
			else
			{
				for (r in _poseBtnRects)
				{
					if (mPos.x >= r.x && mPos.x <= r.x + r.w && mPos.y >= r.y && mPos.y <= r.y + r.h)
					{
						var wantMiss = touchCountForRect(r) >= 2;
						if (r.dir != _btnHeldDir)
						{
							var prevDir:Int = _btnHeldDir;
							_btnHeldDir = r.dir;
							pressPreviewPoseDir(r.dir, wantMiss);
							releasePreviewPoseDir(prevDir);
						}
						else if (wantMiss && !_activePoseMiss)
						{
							pressPreviewPoseDir(r.dir, true);
						}
						break;
					}
				}
			}
		}
		#end

		// keyboard press-and-hold
		if (PsychUIInputText.focusOn == null && !backend.ui.GamepadUiCursor.isActive())
		{
			var wantMissKey:Bool = FlxG.keys.pressed.SHIFT;
			var wantDown:Array<Bool> = [
				FlxG.keys.pressed.A || FlxG.keys.pressed.LEFT || (controls.NOTE_LEFT && !FlxG.keys.pressed.UP && !FlxG.keys.pressed.DOWN),
				FlxG.keys.pressed.S || (controls.NOTE_DOWN && !FlxG.keys.pressed.DOWN),
				FlxG.keys.pressed.W || (controls.NOTE_UP && !FlxG.keys.pressed.UP),
				FlxG.keys.pressed.D || FlxG.keys.pressed.RIGHT || (controls.NOTE_RIGHT && !FlxG.keys.pressed.UP && !FlxG.keys.pressed.DOWN)
			];
			for (d in 0...4)
			{
				if (wantDown[d] && !_keyHeldState[d])
				{
					_keyHeldState[d] = true;
					pressPreviewPoseDir(d, wantMissKey);
				}
				else if (!wantDown[d] && _keyHeldState[d])
				{
					_keyHeldState[d] = false;
					releasePreviewPoseDir(d);
				}
			}
		}
		else
		{
			for (d in 0...4)
			{
				if (_keyHeldState[d])
				{
					_keyHeldState[d] = false;
					releasePreviewPoseDir(d);
				}
			}
		}
	}

	override function update(elapsed:Float)
	{
		if (!backend.ui.GamepadUiCursor.isActive() && (FlxG.mouse.justMoved || FlxG.mouse.justPressed))
			FlxG.mouse.visible = true;
		super.update(elapsed);

		if (searchField != null)
		{
			var curQ:String = getLiveSearchQuery();
			if (curQ != _lastSearchText)
			{
				_lastSearchText = curQ;
				if (clearSearchBtn != null) clearSearchBtn.visible = (curQ.length > 0);
				applyFilter(curQ, false);
			}
		}

		if (searchField != null && searchField.input != null && PsychUIInputText.focusOn != searchField.input)
		{
			if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.F)
			{
				PsychUIInputText.focusOn = searchField.input;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.3);
			}
		}

		if (_pendingPreviewRefresh)
		{
			_previewDebounceTimer -= elapsed;
			if (_previewDebounceTimer <= 0)
			{
				_pendingPreviewRefresh = false;
				refreshPreview();
			}
		}

		var mPos = FlxG.mouse.getScreenPosition(overlayCam);
		updateHoldPoseInputs(elapsed, mPos);

		if (previewChar != null)
		{
			if (_poseHeldStack.length > 0)
			{
				// sustain / long-note simulation while holding any pose direction
				previewChar.holdTimer = 0;
				_danceTimer = 0;
				_activeHoldElapsed += elapsed;
				_sustainRepeatTimer -= elapsed;
				var holdDir:Int = _poseHeldStack[_poseHeldStack.length - 1];
				var holdAnim:String = _activePoseMiss ? resolveMissAnimForDir(holdDir) : resolveSingAnimForDir(holdDir);
				if (holdAnim == null) holdAnim = resolveSingAnimForDir(holdDir);
				if (holdAnim != null)
				{
					var loopAnim:String = previewChar.hasAnimation(holdAnim + '-loop') ? (holdAnim + '-loop')
						: (previewChar.hasAnimation(holdAnim + '-hold') ? (holdAnim + '-hold') : null);
					if (loopAnim != null)
					{
						if (previewChar.isAnimationFinished() && previewChar.getAnimationName() != loopAnim)
						{
							previewChar.playAnim(loopAnim, true);
							previewChar.holdTimer = 0;
							applyPreviewAnimOffset(loopAnim);
						}
					}
					else if (_sustainRepeatTimer <= 0)
					{
						_sustainRepeatTimer = 0.16;
						previewChar.playAnim(holdAnim, true);
						previewChar.holdTimer = 0;
						applyPreviewAnimOffset(holdAnim);
					}
				}
			}
			else if (_emoteHoldTimer > 0)
			{
				previewChar.holdTimer = 0;
				_danceTimer = 0;
				_emoteHoldTimer -= elapsed;
				if (_emoteHoldTimer <= 0)
				{
					previewChar.color = FlxColor.WHITE;
					previewChar.dance();
					applyPreviewAnimOffset(previewChar.getAnimationName());
				}
			}
			else if (_poseHoldTimer > 0)
			{
				previewChar.holdTimer = 0;
				_danceTimer = 0;
				_poseHoldTimer -= elapsed;
				if (_poseHoldTimer <= 0)
				{
					previewChar.color = FlxColor.WHITE;
					previewChar.dance();
					applyPreviewAnimOffset(previewChar.getAnimationName());
				}
			}
			else
			{
				_danceTimer += elapsed;
				if (_danceTimer >= 0.55)
				{
					_danceTimer = 0;
					previewChar.dance();
					applyPreviewAnimOffset(previewChar.getAnimationName());
				}
			}

			var liveAnim = previewChar.getAnimationName();
			var liveFW:Float = previewChar.isOnlineHorizontallyMirrored() ? previewChar.getLiveMirrorFrameWidth() : 0.0;
			if (liveAnim != null && (liveAnim != _prevLastAnim || (liveFW > 1.0 && Math.abs(liveFW - _prevLastFrameW) > 0.5)))
				applyPreviewAnimOffset(liveAnim);
		}

		var scrollWheel:Int = MiuixUI.getPointerWheel();
		if (scrollWheel != 0)
		{
			var stepMult:Int = FlxG.keys.pressed.SHIFT ? 15 : 3;
			scrollBy(scrollWheel > 0 ? -stepMult : stepMult);
		}

		var inBarX = (mPos.x >= _scrollTrackX - 10 && mPos.x <= _scrollTrackX + 18);
		var inBarY = (mPos.y >= _scrollTrackY - 6 && mPos.y <= _scrollTrackY + _scrollTrackH + 6);
		if (FlxG.mouse.justPressed && inBarX && inBarY && filtered.length > VISIBLE_ROWS)
		{
			_draggingScrollbar = true;
			scrubScrollbarToY(mPos.y);
		}
		else if (_draggingScrollbar)
		{
			if (FlxG.mouse.pressed) scrubScrollbarToY(mPos.y);
			else _draggingScrollbar = false;
		}

		var inListX = (mPos.x >= _listX && mPos.x < _scrollTrackX - 10);
		var inListY = (mPos.y >= _listY && mPos.y <= _listY + _listH);
		if (!_draggingScrollbar && FlxG.mouse.justPressed && inListX && inListY)
		{
			_draggingList = true;
			_dragEngaged = false;
			_dragStartY = mPos.y;
			_dragLastY = mPos.y;
			_dragAccum = 0;
		}
		else if (_draggingList)
		{
			if (FlxG.mouse.pressed)
			{
				if (!_dragEngaged && Math.abs(mPos.y - _dragStartY) >= 20)
				{
					_dragEngaged = true;
					_dragLastY = mPos.y;
				}
				if (_dragEngaged)
				{
					var dy = mPos.y - _dragLastY;
					_dragLastY = mPos.y;
					_dragAccum += dy;
					if (Math.abs(_dragAccum) >= 34)
					{
						var steps = Std.int(_dragAccum / 34);
						scrollBy(-steps);
						_dragAccum -= steps * 34;
					}
				}
			}
			else
			{
				_draggingList = false;
				_dragEngaged = false;
			}
		}

		if (PsychUIInputText.focusOn == null)
		{
			if (FlxG.keys.justPressed.PAGEUP) scrollBy(-25);
			else if (FlxG.keys.justPressed.PAGEDOWN) scrollBy(25);
			else if (FlxG.keys.justPressed.HOME) scrollToIndex(0);
			else if (FlxG.keys.justPressed.END) scrollToIndex(filtered.length);
			else if (!backend.ui.GamepadUiCursor.isActive() && FlxG.keys.justPressed.UP && filtered.length > 0)
			{
				selectedIdx = (selectedIdx - 1 + filtered.length) % filtered.length;
				if (selectedIdx < scrollOffset) scrollOffset = selectedIdx;
				else if (selectedIdx >= scrollOffset + VISIBLE_ROWS) scrollOffset = selectedIdx - VISIBLE_ROWS + 1;
				rebuildRows();
				_pendingPreviewRefresh = true;
				_previewDebounceTimer = 0.08;
			}
			else if (!backend.ui.GamepadUiCursor.isActive() && FlxG.keys.justPressed.DOWN && filtered.length > 0)
			{
				selectedIdx = (selectedIdx + 1) % filtered.length;
				if (selectedIdx < scrollOffset) scrollOffset = selectedIdx;
				else if (selectedIdx >= scrollOffset + VISIBLE_ROWS) scrollOffset = selectedIdx - VISIBLE_ROWS + 1;
				rebuildRows();
				_pendingPreviewRefresh = true;
				_previewDebounceTimer = 0.08;
			}
			else if (!backend.ui.GamepadUiCursor.isActive() && FlxG.keys.justPressed.ENTER) confirmSelection();
			else if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'));
				closeModal();
			}
		}
		else if (FlxG.keys.justPressed.ESCAPE)
		{
			PsychUIInputText.focusOn = null;
		}
	}

	override function destroy()
	{
		_subAlive = false;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		disposePreviewAssets(true);
		clearGroupDestroy(rowsGroup);
		clearGroupDestroy(emoteStripGroup);
		super.destroy();
		if (stageOverlayCam != null)
		{
			if (FlxG.cameras.list.contains(stageOverlayCam))
				FlxG.cameras.remove(stageOverlayCam, true);
			else
				stageOverlayCam.destroy();
			stageOverlayCam = null;
		}
		if (stagePreviewCam != null)
		{
			if (FlxG.cameras.list.contains(stagePreviewCam))
				FlxG.cameras.remove(stagePreviewCam, true);
			else
				stagePreviewCam.destroy();
			stagePreviewCam = null;
		}
		if (overlayCam != null)
		{
			if (FlxG.cameras.list.contains(overlayCam))
				FlxG.cameras.remove(overlayCam, true);
			else
				overlayCam.destroy();
			overlayCam = null;
		}
	}
}
