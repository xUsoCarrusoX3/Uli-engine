package online.substates;

import backend.ClientPrefs;
import backend.Conductor;
import backend.Conductor.BPMChangeEvent;
import backend.Language;
import backend.Mods;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxMath;
import flixel.sound.FlxSound;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import objects.Alphabet;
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

typedef OnlineCharGroup =
{
	var baseId:String;
	var label:String;
	var modFolder:String;
	var kind:String;
	var ?cacheRoot:String;
	var defaultId:String;
	var leftId:String;
	var rightId:String;
	var hasPair:Bool;
	var ?searchHay:String;
	var ?idLow:String;
	var ?labelLow:String;
	var ?modLow:String;
}

class OnlineCharacterSelectSubState extends MusicBeatSubstate
{
	static final SING_ANIMS:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
	static final NOTE_BIND_NAMES:Array<String> = ['note_left', 'note_down', 'note_up', 'note_right'];

	static function isKeyBoundToNote(key:FlxKey, excludeDir:Int = -1):Bool
	{
		if (ClientPrefs.keyBinds == null || key == FlxKey.NONE) return false;
		for (i in 0...NOTE_BIND_NAMES.length)
		{
			if (i == excludeDir) continue;
			var binds = ClientPrefs.keyBinds.get(NOTE_BIND_NAMES[i]);
			if (binds != null && binds.contains(key)) return true;
		}
		return false;
	}
	static final LEFT_SUFFIX:Array<String> = ['-opponent', '-left'];
	static final RIGHT_SUFFIX:Array<String> = ['-player', '-playable', '-right'];
	static final EMOTES_PER_PAGE:Int = 4;
	static final MAX_STUDIO_LRU:Int = 3;
	static final DEBOUNCE_SEC:Float = 0.20;
	static final VISIBLE_ROWS:Int = 8;
	static final ROW_H:Int = 46;
	static final ROW_GAP:Int = 5;
	static final LIST_PANEL_W:Int = 620;
	static final LIST_PANEL_H:Int = 548;

	#if sys
	static var _cacheMutex:Mutex = new Mutex();
	#end
	static var _cachedChars:Array<OnlineCharEntry> = null;
	static var _cachedScanKey:String = '';

	public static function invalidateCache()
	{
		#if sys
		_cacheMutex.acquire();
		_cachedChars = null;
		_cachedScanKey = '';
		_cacheMutex.release();
		try
		{
			var p = getDiskIndexPath();
			if (FileSystem.exists(p)) FileSystem.deleteFile(p);
		}
		catch (_:Dynamic) {}
		#else
		_cachedChars = null;
		_cachedScanKey = '';
		#end
	}

	var stageCam:FlxCamera;
	var charCam:FlxCamera;
	var hudCam:FlxCamera;
	var fadeCam:FlxCamera;
	var camFollow:FlxObject;

	var onPicked:String->Void;
	var _customSkinMode:Bool = false;
	var _customEquippedSkin:String = '';

	// Audio & conductor restore state
	var _prevMusic:FlxSound = null;
	var _prevMusicWasPlaying:Bool = false;
	var _prevMusicVol:Float = 0.7;
	var _prevVocalsPlaying:Bool = false;
	var _prevOppVocalsPlaying:Bool = false;
	var _prevConBPM:Float = 100;
	var _prevConChanges:Array<BPMChangeEvent> = [];
	var _prevConTime:Float = 0;

	var _selIntroMusic:FlxSound = null;
	var _selLoopMusic:FlxSound = null;
	var _selLoopAudioBuf:lime.media.AudioBuffer = null;
	var _selLoopSoundObj:openfl.media.Sound = null;
	var _staticSfx:FlxSound = null;
	var _introFinished:Bool = false;

	// Stage visuals
	var _stageGroup:FlxGroup;
	var _stageTintObjects:Array<FlxSprite> = [];
	var _colorTweens:Array<FlxTween> = [];
	#if flxanimate
	var _stageCrowd:FlxAnimate = null;
	var _stageSpeakers:FlxAnimate = null;
	var _stageGf:FlxAnimate = null;
	#end
	var _staticMan:FlxSprite = null;
	var _fadeBlack:FlxSprite = null;

	// Character data & grouping
	var allChars:Array<OnlineCharEntry> = [];
	var allGroups:Array<OnlineCharGroup> = [];
	var filteredGroups:Array<OnlineCharGroup> = [];
	var selectedIdx:Int = 0;
	var scrollOffset:Int = 0;
	var activeFilterTab:Int = 0; // 0 = all, 1 = fav, 2 = base, 3 = mods
	var _favMap:Map<String, Bool> = new Map();
	static var _starOnGfx:FlxGraphic = null;
	static var _starOffGfx:FlxGraphic = null;

	// Character preview & async state
	var charGroup:FlxGroup;
	var loaderPlaceholder:OnlineUiKit.OnlineCharPlaceholder = null;
	var _previewLoading:Bool = false;
	var previewChar:Character = null;
	var _outgoingChar:Character = null;
	var _outgoingSlideTween:FlxTween = null;
	var _charSlideTween:FlxTween = null;
	var _navSlideDir:Int = 0;
	var _camKickX:Float = 0.0;
	var previewIcon:HealthIcon = null;
	var _previewAsPlayer:Bool = false;
	var _previewEmotes:Array<OnlineEmoteDef> = [];
	var _emotePage:Int = 0;
	var _scanLoading:Bool = false;
	var _scanToken:Int = 0;
	var _previewLoadToken:Int = 0;
	var _subAlive:Bool = true;
	var _pendingPreviewRefresh:Bool = false;
	var _previewDebounceTimer:Float = 0;
	var _previewSwitchCount:Int = 0;
	var _curPreviewSkinId:String = '';
	var _lastEquippedSkinId:String = '';
	var _previewOwnedKeys:Array<String> = [];
	var _studioLruSlots:Array<{id:String, keys:Array<String>}> = [];

	// Pose / hold tracking
	var _poseHeldStack:Array<Int> = [];
	var _keyHeldState:Array<Bool> = [false, false, false, false];
	#if mobile
	var _swipeActive:Bool = false;
	var _swipePivotX:Float = 0;
	var _swipePivotY:Float = 0;
	var _swipeHeldDir:Int = -1;
	var _swipeMissHeld:Bool = false;
	#end
	var _sustainRepeatTimer:Float = 0.0;
	var _activeHoldElapsed:Float = 0.0;
	var _activePoseDir:Int = -1;
	var _activePoseMiss:Bool = false;
	var _emoteHoldTimer:Float = 0.0;
	var _poseHoldTimer:Float = 0.0;
	var _danceTimer:Float = 0.0;
	var _prevScaleK:Float = 1.0;
	var _prevBaseOffX:Float = 0;
	var _prevBaseOffY:Float = 0;
	var _prevIdleRawX:Float = 0;
	var _prevIdleRawY:Float = 0;
	var _prevLastAnim:String = '';
	var _prevLastFrameW:Float = -1.0;

	// HUD
	var _titleTxt:Alphabet = null;
	var _arrowLeft:Alphabet = null;
	var _arrowRight:Alphabet = null;
	var _alBaseX:Float = 34;
	var _arBaseX:Float = 0;
	var _leftHoldTime:Float = 0;
	var _rightHoldTime:Float = 0;
	var _stepRepeatAccum:Float = 0;

	var _metaGroup:FlxGroup;
	var _headerIconGroup:FlxGroup;
	var _statusTxt:FlxText = null;
	var _hintTxt:FlxText = null;
	var _subMetaTxt:FlxText = null;
	var _kindBg:FlxSprite = null;
	var _kindTxt:FlxText = null;
	var _pairBadgeBg:FlxSprite = null;
	var _pairBadgeTxt:FlxText = null;
	var _flipBtn:MiuixButton = null;
	var _favBtn:MiuixButton = null;
	var _favStar:FlxSprite = null;
	var _emotesBtn:MiuixButton = null;
	var _singSfxBtn:MiuixButton = null;
	var _swapsBtn:MiuixButton = null;
	var _equipBtn:MiuixButton = null;

	// Emote popover
	var _emoteOpen:Bool = false;
	var _emotePopupGroup:FlxGroup;
	var _emoteStripGroup:FlxGroup;
	var _emoteStripX:Float = 0;
	var _emoteStripY:Float = 0;
	var _emoteStripW:Int = 480;

	// Searchable list overlay (CTRL / List button)
	var _listOpen:Bool = false;
	var _listOverlayGroup:FlxGroup;
	var _rowsGroup:FlxGroup;
	var _rowPool:Array<{bg:MiuixButton, nameTxt:FlxText, subTxt:FlxText, badgeBg:FlxSprite, badgeTxt:FlxText, starBtn:MiuixButton, starIcon:FlxSprite, groupIdx:Int}> = [];
	var _listEmptyTitle:FlxText = null;
	var _listEmptySub:FlxText = null;
	var _cachedBadgeGfx:Map<String, FlxGraphic> = new Map();
	var _rowGfxIdle:FlxGraphic = null;
	var _rowGfxHover:FlxGraphic = null;
	var _rowGfxSel:FlxGraphic = null;
	var _rowGfxSelHover:FlxGraphic = null;
	var _starBtnGfxOff:FlxGraphic = null;
	var _starBtnGfxOffHover:FlxGraphic = null;
	var _starBtnGfxOn:FlxGraphic = null;
	var _starBtnGfxOnHover:FlxGraphic = null;
	var _rowWFull:Int = 0;
	var _rowWStar:Int = 0;
	var _tabBtns:Array<MiuixButton> = [];
	var searchField:MiuixInputField = null;
	var clearSearchBtn:MiuixButton = null;
	var countTxt:FlxText = null;
	var scrollTrackBg:FlxSprite = null;
	var scrollThumb:FlxSprite = null;
	var _lastSearchText:String = '';
	var _listX:Float = 0;
	var _listY:Float = 0;
	var _listW:Int = 0;
	var _listH:Int = 0;
	var _scrollTrackX:Float = 0;
	var _scrollTrackY:Float = 0;
	var _scrollTrackH:Float = 0;
	var _draggingScrollbar:Bool = false;
	var _draggingList:Bool = false;
	var _dragStartY:Float = 0;
	var _dragEngaged:Bool = false;
	var _dragLastY:Float = 0;
	var _dragAccum:Float = 0;

	// Exit transition
	var _isConfirming:Bool = false;
	var _isExiting:Bool = false;
	var _exitTimer:FlxTimer = null;
	var _navTimers:Array<FlxTimer> = [];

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

	function isGroupFavorite(g:OnlineCharGroup):Bool
	{
		if (g == null || g.baseId.length == 0) return false;
		return isFavoriteId(g.baseId) || isFavoriteId(g.defaultId) || isFavoriteId(g.leftId) || isFavoriteId(g.rightId);
	}

	function getActiveGroupCharId(g:OnlineCharGroup):String
	{
		if (g == null) return '';
		if (g.baseId.length == 0) return '';
		if (_previewAsPlayer && g.rightId.length > 0) return g.rightId;
		if (!_previewAsPlayer && g.leftId.length > 0) return g.leftId;
		return g.defaultId;
	}

	function toggleFavoriteGroup(g:OnlineCharGroup, playAnimAndSfx:Bool = true)
	{
		if (g == null || g.baseId.length == 0) return;
		var wasFav = isGroupFavorite(g);
		if (wasFav)
		{
			for (cand in [g.baseId, g.defaultId, g.leftId, g.rightId])
				if (cand != null && cand.length > 0) _favMap.remove(cand.trim().toLowerCase());
			if (playAnimAndSfx)
			{
				playSelectorSfx('unfav', 0.85);
				if (previewChar != null && previewChar.hasAnimation('hurt'))
				{
					previewChar.playAnim('hurt', true);
					applyPreviewAnimOffset('hurt');
					_emoteHoldTimer = 0.45;
				}
			}
		}
		else
		{
			var pinId = getActiveGroupCharId(g);
			if (pinId.length == 0) pinId = g.defaultId;
			_favMap.set(pinId.trim().toLowerCase(), true);
			if (playAnimAndSfx)
			{
				playSelectorSfx('fav', 0.85);
				if (previewChar != null && previewChar.hasAnimation('hey'))
				{
					previewChar.playAnim('hey', true);
					applyPreviewAnimOffset('hey');
					_emoteHoldTimer = 0.65;
				}
			}
		}
		saveFavoritesToDisk();
		refreshPreviewFavButton();
		if (activeFilterTab == 1)
			applyFilter(null, false, g.baseId);
		else if (_listOpen)
			rebuildRows();
	}

	static function getStarGraphic(filled:Bool):FlxGraphic
	{
		var existing = filled ? _starOnGfx : _starOffGfx;
		if (existing != null && !existing.isDestroyed) return existing;

		var sz = 48;
		var cx = sz * 0.5;
		var cy = sz * 0.5 + 0.5;
		var outerR = 19.0;
		var innerR = 8.4;
		var shp = new Shape();
		var g = shp.graphics;
		if (filled)
		{
			g.lineStyle(3.2, 0xFF07080F, 1.0);
			g.beginFill(0xFFFACC15, 1.0);
		}
		else
		{
			g.lineStyle(3.0, 0xFFCBD5E1, 0.92);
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
		sp.cameras = [hudCam];
		return sp;
	}

	static function makeHudVectorIcon(kind:String, sz:Int = 44, col:Int = 0xFFF1F5F9):FlxGraphic
	{
		var key = '__sel_ico_${kind}_${sz}_${StringTools.hex(col, 8)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && !cached.isDestroyed) return cached;
		var shp = new Shape();
		var g = shp.graphics;
		var w = Math.max(2.6, sz * 0.095);
		var m = sz * 0.5;
		g.lineStyle(w, col & 0xFFFFFF, ((col >>> 24) & 0xFF) / 255.0);
		switch (kind)
		{
			case 'search':
				var r = sz * 0.25;
				g.drawCircle(sz * 0.43, sz * 0.43, r);
				g.moveTo(sz * 0.61, sz * 0.61);
				g.lineTo(sz * 0.80, sz * 0.80);
			case 'back':
				g.moveTo(sz * 0.26, m);
				g.lineTo(sz * 0.76, m);
				g.moveTo(sz * 0.46, sz * 0.28);
				g.lineTo(sz * 0.24, m);
				g.lineTo(sz * 0.46, sz * 0.72);
			case 'flip':
				var y1 = sz * 0.35;
				var y2 = sz * 0.65;
				g.moveTo(sz * 0.18, y1);
				g.lineTo(sz * 0.76, y1);
				g.moveTo(sz * 0.60, y1 - sz * 0.15);
				g.lineTo(sz * 0.78, y1);
				g.lineTo(sz * 0.60, y1 + sz * 0.15);
				g.moveTo(sz * 0.82, y2);
				g.lineTo(sz * 0.24, y2);
				g.moveTo(sz * 0.40, y2 - sz * 0.15);
				g.lineTo(sz * 0.22, y2);
				g.lineTo(sz * 0.40, y2 + sz * 0.15);
			case 'download':
				g.moveTo(m, sz * 0.18);
				g.lineTo(m, sz * 0.60);
				g.moveTo(sz * 0.30, sz * 0.44);
				g.lineTo(m, sz * 0.62);
				g.lineTo(sz * 0.70, sz * 0.44);
				g.moveTo(sz * 0.22, sz * 0.79);
				g.lineTo(sz * 0.78, sz * 0.79);
			case 'emote':
				g.drawCircle(m, m, sz * 0.34);
				g.lineStyle(0);
				g.beginFill(col & 0xFFFFFF, ((col >>> 24) & 0xFF) / 255.0);
				g.drawCircle(sz * 0.38, sz * 0.42, sz * 0.048);
				g.drawCircle(sz * 0.62, sz * 0.42, sz * 0.048);
				g.endFill();
				g.lineStyle(w, col & 0xFFFFFF, ((col >>> 24) & 0xFF) / 255.0);
				for (i in 0...13)
				{
					var ang = (0.16 + 0.68 * (i / 12.0)) * Math.PI;
					var ax = m + Math.cos(ang) * sz * 0.19;
					var ay = sz * 0.50 + Math.sin(ang) * sz * 0.18;
					if (i == 0) g.moveTo(ax, ay) else g.lineTo(ax, ay);
				}
		}
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		bmp.draw(shp, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, key, false);
		if (gfx != null) { gfx.persist = true; gfx.destroyOnNoUse = false; }
		return gfx;
	}

	function addIconOnButton(kind:String, cx:Float, cy:Float, displaySz:Int, col:Int = 0xFFF1F5F9):FlxSprite
	{
		var sp = new FlxSprite(cx - displaySz * 0.5, cy - displaySz * 0.5);
		var gfx = makeHudVectorIcon(kind, 48, col);
		if (gfx != null)
		{
			sp.loadGraphic(gfx);
			sp.setGraphicSize(displaySz, displaySz);
			sp.updateHitbox();
		}
		sp.antialiasing = true;
		sp.active = false;
		sp.scrollFactor.set();
		sp.cameras = [hudCam];
		add(sp);
		return sp;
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

	function makeHudText(x:Float, y:Float, w:Float, str:String, sz:Int, col:Int, bold:Bool = false, ?align:FlxTextAlign, outline:Bool = false):FlxText
	{
		var t = new FlxText(x, y, w, str, sz);
		if (outline)
			t.setFormat(Paths.font('vcr.ttf'), sz, col, align != null ? align : LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		else
			t.setFormat(Paths.font(bold ? 'loadScreenBold.ttf' : 'loadScreen.ttf'), sz, col, align != null ? align : LEFT);
		t.antialiasing = true;
		t.scrollFactor.set();
		t.cameras = [hudCam];
		return t;
	}

	function playSelectorSfx(name:String, vol:Float = 0.65)
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		try
		{
			var snd = Paths.sound(name, false);
			if (snd != null) FlxG.sound.play(snd, vol);
		}
		catch (_:Dynamic) {}
		Paths.bypassMods = prevBypass;
	}

	function startSelectorMusic()
	{
		_prevConBPM = Conductor.bpm;
		_prevConChanges = (Conductor.bpmChangeMap != null) ? Conductor.bpmChangeMap.copy() : [];
		_prevConTime = Conductor.songPosition;

		_prevMusic = FlxG.sound.music;
		_prevMusicWasPlaying = (_prevMusic != null && _prevMusic.playing);
		_prevMusicVol = (_prevMusic != null) ? _prevMusic.volume : 0.7;
		if (_prevMusicWasPlaying)
			try { _prevMusic.pause(); } catch (_:Dynamic) {}

		try
		{
			if (states.FreeplayState.vocals != null && states.FreeplayState.vocals.playing)
			{
				_prevVocalsPlaying = true;
				states.FreeplayState.vocals.pause();
			}
		}
		catch (_:Dynamic) {}
		try
		{
			if (states.FreeplayState.opponentVocals != null && states.FreeplayState.opponentVocals.playing)
			{
				_prevOppVocalsPlaying = true;
				states.FreeplayState.opponentVocals.pause();
			}
		}
		catch (_:Dynamic) {}

		Conductor.bpm = 90;
		Conductor.bpmChangeMap = [];
		Conductor.songPosition = 0;

		#if sys
		// Decode stayFunky.ogg off-thread so opening the selector never stalls frame 1
		var musPath:String = null;
		var prevBp2 = Paths.bypassMods;
		Paths.bypassMods = true;
		try { musPath = Paths.getPath('music/stayFunky.ogg', SOUND, null, false); } catch (_:Dynamic) {}
		Paths.bypassMods = prevBp2;
		if (musPath != null && FileSystem.exists(musPath))
		{
			Thread.create(function()
			{
				var buf:lime.media.AudioBuffer = null;
				try { buf = OnlineCharPreviewUtil.decodeAudioSafe(musPath); } catch (_:Dynamic) {}
				OnlineManager.runOnMain(function()
				{
					if (!_subAlive || _isConfirming || _isExiting)
					{
						if (buf != null) try { buf.dispose(); } catch (_:Dynamic) {}
						return;
					}
					if (buf == null) return;
					try
					{
						var snd = openfl.media.Sound.fromAudioBuffer(buf);
						if (snd != null)
						{
							_selLoopAudioBuf = buf;
							_selLoopSoundObj = snd;
							_introFinished = true;
							_selLoopMusic = new FlxSound();
							_selLoopMusic.loadEmbedded(snd, true);
							_selLoopMusic.volume = 0.85;
							FlxG.sound.list.add(_selLoopMusic);
							_selLoopMusic.play(true);
						}
						else try { buf.dispose(); } catch (_:Dynamic) {}
					}
					catch (_:Dynamic) {}
				});
			});
		}
		else
		#end
		{
			var prevBypass = Paths.bypassMods;
			Paths.bypassMods = true;
			try
			{
				var loopSnd = Paths.music('stayFunky', false);
				if (loopSnd != null)
				{
					_introFinished = true;
					_selLoopMusic = new FlxSound();
					_selLoopMusic.loadEmbedded(loopSnd, true);
					_selLoopMusic.volume = 0.85;
					FlxG.sound.list.add(_selLoopMusic);
					_selLoopMusic.play(true);
				}
			}
			catch (_:Dynamic) {}
			Paths.bypassMods = prevBypass;
		}
		var prevBypassSfx = Paths.bypassMods;
		Paths.bypassMods = true;
		try
		{
			var staticSnd = Paths.sound('static loop', false);
			if (staticSnd != null)
			{
				_staticSfx = new FlxSound();
				_staticSfx.loadEmbedded(staticSnd, true);
				_staticSfx.volume = 0.22;
				FlxG.sound.list.add(_staticSfx);
			}
		}
		catch (_:Dynamic) {}
		Paths.bypassMods = prevBypassSfx;
	}

	function stopSelectorMusic(fadeSec:Float = 0.0)
	{
		if (_staticSfx != null)
		{
			try { _staticSfx.stop(); } catch (_:Dynamic) {}
		}
		if (_selIntroMusic != null)
		{
			try
			{
				_selIntroMusic.onComplete = null;
				if (fadeSec > 0 && _selIntroMusic.playing)
					_selIntroMusic.fadeOut(fadeSec, 0);
				else
					_selIntroMusic.stop();
			}
			catch (_:Dynamic) {}
		}
		if (_selLoopMusic != null)
		{
			try
			{
				if (fadeSec > 0 && _selLoopMusic.playing)
					_selLoopMusic.fadeOut(fadeSec, 0);
				else
					_selLoopMusic.stop();
			}
			catch (_:Dynamic) {}
		}
	}

	function restorePreviousMusic()
	{
		Conductor.bpm = _prevConBPM;
		Conductor.bpmChangeMap = _prevConChanges;
		Conductor.songPosition = _prevConTime;

		if (_prevMusic != null && _prevMusicWasPlaying)
		{
			try
			{
				_prevMusic.resume();
				_prevMusic.fadeIn(0.45, 0.05, Math.max(0.2, _prevMusicVol));
			}
			catch (_:Dynamic) {}
		}
		try
		{
			if (_prevVocalsPlaying && states.FreeplayState.vocals != null)
				states.FreeplayState.vocals.resume();
		}
		catch (_:Dynamic) {}
		try
		{
			if (_prevOppVocalsPlaying && states.FreeplayState.opponentVocals != null)
				states.FreeplayState.opponentVocals.resume();
		}
		catch (_:Dynamic) {}
	}

	function destroySelectorAudio()
	{
		stopSelectorMusic(0);
		for (s in [_staticSfx, _selIntroMusic, _selLoopMusic])
		{
			if (s != null)
			{
				try
				{
					FlxG.sound.list.remove(s, true);
					s.destroy();
				}
				catch (_:Dynamic) {}
			}
		}
		_staticSfx = null;
		_selIntroMusic = null;
		_selLoopMusic = null;
		if (_selLoopAudioBuf != null)
		{
			try { Paths.disposeAudioBuffer(_selLoopAudioBuf); } catch (_:Dynamic) {}
			_selLoopAudioBuf = null;
		}
		if (_selLoopSoundObj != null)
		{
			try { _selLoopSoundObj.close(); } catch (_:Dynamic) {}
			_selLoopSoundObj = null;
		}
	}

	override function create()
	{
		super.create();
		_subAlive = true;
		FlxG.mouse.visible = true;

		// Full-screen 3-camera stack (keeps underlying OnlineRoomState alive & connected)
		stageCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		stageCam.bgColor = 0xFF000000;
		FlxG.cameras.add(stageCam, false);

		charCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		charCam.bgColor = 0x00000000;
		charCam.zoom = 0.80;
		FlxG.cameras.add(charCam, false);

		hudCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		hudCam.bgColor = 0x00000000;
		FlxG.cameras.add(hudCam, false);

		fadeCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		fadeCam.bgColor = 0x00000000;
		FlxG.cameras.add(fadeCam, false);
		cameras = [hudCam];

		camFollow = new FlxObject(FlxG.width * 0.5, FlxG.height * 0.5, 1, 1);
		stageCam.follow(camFollow, LOCKON, 0.06);
		charCam.follow(camFollow, LOCKON, 0.06);
		stageCam.snapToTarget();
		charCam.snapToTarget();

		buildPsychOnlineStage();
		startSelectorMusic();

		charGroup = new FlxGroup();
		add(charGroup);

		// No loading spinner/silhouette placeholder while switching characters
		loaderPlaceholder = null;

		buildStaticMan();
		buildHud();
		buildEmotePopover();
		buildListOverlay();

		_fadeBlack = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		_fadeBlack.setGraphicSize(FlxG.width * 2, FlxG.height * 2);
		_fadeBlack.updateHitbox();
		_fadeBlack.screenCenter();
		_fadeBlack.alpha = 0.0;
		_fadeBlack.visible = false;
		_fadeBlack.scrollFactor.set();
		_fadeBlack.cameras = [fadeCam];
		add(_fadeBlack);

		tweenStageColor(FlxColor.fromHSL(205, 0.65, 0.52), true);

		// Smooth cross-dissolve enter directly over Freeplay / Online (no harsh black flash)
		stageCam.zoom = 1.05;
		charCam.zoom = 0.75;
		stageCam.alpha = 0.0;
		charCam.alpha = 0.0;
		hudCam.alpha = 0.0;
		FlxTween.tween(stageCam, {zoom: 1.0, alpha: 1.0}, 0.26, {ease: FlxEase.quartOut});
		FlxTween.tween(charCam, {zoom: 0.80, alpha: 1.0}, 0.28, {ease: FlxEase.quartOut});
		FlxTween.tween(hudCam, {alpha: 1.0}, 0.22, {ease: FlxEase.quadOut, startDelay: 0.04});

		loadAllCharactersAsync();
		allGroups = buildGroupedEntries(allChars);
		applyFilter('', true, getInitialEquippedSkinId());
	}

	function buildPsychOnlineStage()
	{
		_stageGroup = new FlxGroup();
		add(_stageGroup);
		_stageTintObjects = [];

		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;

		var lowRam:Bool = #if android mobile.StorageUtil.isLowRamDevice() #else false #end;
		var useFullStage:Bool = !ClientPrefs.data.lowQuality && !lowRam;

		if (useFullStage)
		{
			// Pure opaque black wings across 20:9 / ultrawide viewports so menuDesat never bleeds past the curtains
			var wingBg = new FlxSprite(-400, -240).makeGraphic(1, 1, 0xFF000000);
			wingBg.setGraphicSize(FlxG.width + 800, FlxG.height + 480);
			wingBg.updateHitbox();
			wingBg.scrollFactor.set(0, 0);
			wingBg.cameras = [stageCam];
			_stageGroup.add(wingBg);
		}
		else
		{
			var desatGfx = Paths.image('menuDesat');
			var fallbackBg = new FlxSprite();
			if (Paths.isGraphicValid(desatGfx))
				fallbackBg.loadGraphic(desatGfx);
			else
				fallbackBg.makeGraphic(FlxG.width, FlxG.height, 0xFF181818);
			fallbackBg.color = 0xFF181818;
			fallbackBg.setGraphicSize(Std.int(FlxG.width * 1.4), Std.int(FlxG.height * 1.4));
			fallbackBg.updateHitbox();
			fallbackBg.screenCenter();
			fallbackBg.scrollFactor.set(0.15, 0.15);
			fallbackBg.antialiasing = ClientPrefs.data.antialiasing;
			fallbackBg.cameras = [stageCam];
			_stageGroup.add(fallbackBg);
			_stageTintObjects.push(fallbackBg);
		}

		try
		{
			var bgGfx = Paths.image('charSelect/charSelectBG', null, false);
			if (Paths.isGraphicValid(bgGfx))
			{
				var stageBg = new FlxSprite(0, -220).loadGraphic(bgGfx);
				stageBg.setGraphicSize(Std.int(stageBg.width * 1.1));
				stageBg.updateHitbox();
				stageBg.screenCenter(X);
				stageBg.scrollFactor.set(0.45, 0.45);
				stageBg.antialiasing = ClientPrefs.data.antialiasing;
				stageBg.cameras = [stageCam];
				_stageGroup.add(stageBg);
				_stageTintObjects.push(stageBg);
			}
		}
		catch (_:Dynamic) {}

		if (useFullStage)
		{
			#if flxanimate
			try
			{
				_stageCrowd = new FlxAnimate(0, 240);
				Paths.loadAnimateAtlas(_stageCrowd, 'charSelect/crowd');
				_stageCrowd.antialiasing = ClientPrefs.data.antialiasing;
				_stageCrowd.anim.addBySymbol('beat', 'crowd', 24, true);
				_stageCrowd.anim.play('beat');
				_stageCrowd.scrollFactor.set(0.68, 0.68);
				_stageCrowd.cameras = [stageCam];
				_stageGroup.add(_stageCrowd);
				_stageTintObjects.push(_stageCrowd);
			}
			catch (_:Dynamic) { _stageCrowd = null; }
			#end

			try
			{
				var stageSpr = new FlxSprite(0, 390);
				stageSpr.frames = Paths.getSparrowAtlas('charSelect/charSelectStage');
				stageSpr.animation.addByPrefix('idle', 'stage full instance 1', 24, true);
				stageSpr.animation.play('idle');
				stageSpr.updateHitbox();
				stageSpr.screenCenter(X);
				stageSpr.scrollFactor.set(0.88, 0.88);
				stageSpr.antialiasing = ClientPrefs.data.antialiasing;
				stageSpr.cameras = [stageCam];
				_stageGroup.add(stageSpr);
				_stageTintObjects.push(stageSpr);
			}
			catch (_:Dynamic) {}

			try
			{
				var lGfx = Paths.image('charSelect/charLight', null, false);
				if (Paths.isGraphicValid(lGfx))
				{
					for (lx in [200, 700])
					{
						var light = new FlxSprite(lx, 280).loadGraphic(lGfx);
						light.antialiasing = ClientPrefs.data.antialiasing;
						light.scrollFactor.set(0.75, 0.75);
						light.cameras = [stageCam];
						_stageGroup.add(light);
						_stageTintObjects.push(light);
					}
				}
			}
			catch (_:Dynamic) {}

			try
			{
				var cGfx = Paths.image('charSelect/curtains', null, false);
				if (Paths.isGraphicValid(cGfx))
				{
					var curtains = new FlxSprite(0, 0).loadGraphic(cGfx);
					curtains.setGraphicSize(Std.int(curtains.width * 1.05));
					curtains.updateHitbox();
					curtains.screenCenter(XY);
					curtains.scrollFactor.set(0.95, 0.12);
					curtains.antialiasing = ClientPrefs.data.antialiasing;
					curtains.cameras = [stageCam];
					_stageGroup.add(curtains);
					_stageTintObjects.push(curtains);
				}
			}
			catch (_:Dynamic) {}

			// Solid dark apron beneath the stage floor so nothing peeks out on 20:9 transitions/zoom
			var stageApron = new FlxSprite(-400, 600).makeGraphic(1, 1, 0xFF000000);
			stageApron.setGraphicSize(FlxG.width + 800, 480);
			stageApron.updateHitbox();
			stageApron.scrollFactor.set(0.88, 0.88);
			stageApron.cameras = [stageCam];
			_stageGroup.add(stageApron);

			#if flxanimate
			try
			{
				_stageSpeakers = new FlxAnimate(-80, 440);
				Paths.loadAnimateAtlas(_stageSpeakers, 'charSelect/charSelectSpeakers');
				_stageSpeakers.antialiasing = ClientPrefs.data.antialiasing;
				_stageSpeakers.anim.addBySymbol('beat', 'Speakers ALL', 24, true);
				_stageSpeakers.anim.play('beat');
				_stageSpeakers.scrollFactor.set(0.92, 0.92);
				_stageSpeakers.cameras = [stageCam];
				_stageGroup.add(_stageSpeakers);
				_stageTintObjects.push(_stageSpeakers);
			}
			catch (_:Dynamic) { _stageSpeakers = null; }

			try
			{
				_stageGf = new FlxAnimate(-80, 440);
				Paths.loadAnimateAtlas(_stageGf, 'charSelect/gfChill');
				_stageGf.antialiasing = ClientPrefs.data.antialiasing;
				_stageGf.anim.addBySymbol('beat', 'GIRLFRIEND CS', 24, true);
				_stageGf.anim.play('beat');
				_stageGf.scrollFactor.set(0.92, 0.92);
				_stageGf.cameras = [stageCam];
				_stageGroup.add(_stageGf);
			}
			catch (_:Dynamic) { _stageGf = null; }
			#end
		}

		Paths.bypassMods = prevBypass;
	}

	function buildStaticMan()
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		try
		{
			_staticMan = new FlxSprite();
			_staticMan.frames = Paths.getSparrowAtlas('randomChill');
			_staticMan.animation.addByPrefix('idle', 'LOCKED MAN instance 1', 24, true);
			_staticMan.animation.play('idle');
			_staticMan.antialiasing = ClientPrefs.data.antialiasing;
			_staticMan.updateHitbox();
			_staticMan.screenCenter(XY);
			_staticMan.y += 42;
			_staticMan.scrollFactor.set(0.95, 0.95);
			_staticMan.cameras = [charCam];
			_staticMan.visible = false;
			add(_staticMan);
		}
		catch (_:Dynamic) { _staticMan = null; }
		Paths.bypassMods = prevBypass;
	}

	function buildHud()
	{
		// Slim translucent frosted top & bottom bars (keep stage visible instead of heavy black letterbox)
		var barUp = new FlxSprite(0, 0).makeGraphic(FlxG.width, 76, 0x660B0F18);
		barUp.scrollFactor.set();
		barUp.cameras = [hudCam];
		add(barUp);

		var barDown = new FlxSprite(0, FlxG.height - 96).makeGraphic(FlxG.width, 96, 0x720B0F18);
		barDown.scrollFactor.set();
		barDown.cameras = [hudCam];
		add(barDown);

		// Subtle glass divider lines
		add(OnlineUiKit.makeDivider(0, 76, FlxG.width, 0x2AFFFFFF, hudCam));
		add(OnlineUiKit.makeDivider(0, FlxG.height - 96, FlxG.width, 0x2AFFFFFF, hudCam));

		_titleTxt = new Alphabet(0, 10, 'SONG DEFAULT', true);
		_titleTxt.scrollFactor.set();
		_titleTxt.cameras = [hudCam];
		add(_titleTxt);

		// Dynamic big golden favorite star placed directly next to the character title (tracks title width!)
		_favBtn = null;
		_favStar = makeStarSprite(FlxG.width * 0.5, 16, 34, false);
		add(_favStar);

		// Top-left Search pill button placed below the top bar so FPS/RAM counter never covers it
		var searchBtn = styleStudioGlassBtn(new MiuixButton(24, 92, 124, 42, '     Search', function()
		{
			if (_emoteOpen) setEmoteOpen(false);
			setListOpen(true, true);
		}, 0x62131C30, 0x882563EB, 0xFFFFFFFF, 21, 13, hudCam),
			0x62131C30, 0x882563EB, 0x88FFFFFF, 0xCC93C5FD, 0xFFFFFFFF, 21);
		add(searchBtn);
		addIconOnButton('search', 24 + 24, 92 + 21, 20, 0xFFFFFFFF);

		// Larger, higher-contrast Back pill right below Search
		var backBtn = styleStudioGlassBtn(new MiuixButton(24, 144, 124, 42, '     Back', function()
		{
			if (_listOpen) { setListOpen(false); return; }
			if (_emoteOpen) { setEmoteOpen(false); return; }
			playSelectorSfx('cancelMenu', 0.55);
			beginExit(false, null);
		}, 0x68172034, 0x90334155, 0xFFFFFFFF, 21, 13, hudCam),
			0x68172034, 0x90334155, 0x80FFFFFF, 0xCC93C5FD, 0xFFFFFFFF, 21);
		add(backBtn);
		addIconOnButton('back', 24 + 24, 144 + 21, 22, 0xFFF8FAFC);

		_headerIconGroup = new FlxGroup();
		add(_headerIconGroup);

		_metaGroup = new FlxGroup();
		add(_metaGroup);

		_subMetaTxt = makeHudText(0, 54, FlxG.width, '', 12, 0xFFB8C6DE, true, CENTER, false);
		_metaGroup.add(_subMetaTxt);

		_kindBg = null;
		_kindTxt = null;

		_pairBadgeBg = MiuixUI.makeRoundedSprite(FlxG.width - 78, 22, 54, 22, 0xFF334155, 8, 0, 0, hudCam);
		_pairBadgeBg.visible = false;
		_metaGroup.add(_pairBadgeBg);
		_pairBadgeTxt = makeHudText(FlxG.width - 78, 26, 54, 'L/R', 9, 0xFFE2E8F0, true, CENTER, false);
		_pairBadgeTxt.visible = false;
		_metaGroup.add(_pairBadgeTxt);

		// Big left/right browse arrows (clickable/tappable!)
		_arrowLeft = new Alphabet(0, 0, '<', true);
		_arrowLeft.y = Math.floor(FlxG.height * 0.5 - _arrowLeft.height * 0.5) - 10;
		_arrowLeft.x = _alBaseX = 48;
		_arrowLeft.scrollFactor.set();
		_arrowLeft.cameras = [hudCam];
		add(_arrowLeft);

		_arrowRight = new Alphabet(0, 0, '>', true);
		_arrowRight.y = Math.floor(FlxG.height * 0.5 - _arrowRight.height * 0.5) - 10;
		_arrowRight.x = _arBaseX = FlxG.width - _arrowRight.width - 48;
		_arrowRight.scrollFactor.set();
		_arrowRight.cameras = [hudCam];
		add(_arrowRight);

		// Concept 1 — Clean Dock: centered status + hero Equip, visual icons, no List (CTRL) button
		var botY:Float = FlxG.height - 96;
		_statusTxt = makeHudText(0, botY + 5, FlxG.width, 'Press ACCEPT to select!', 16, FlxColor.WHITE, false, CENTER, true);
		add(_statusTxt);

		var btnY:Float = botY + 34;
		var btnH = 36;

		// Center Hero Equip button right under Selected!
		var eqW = 216;
		var eqX:Float = Math.floor((FlxG.width - eqW) * 0.5);
		_equipBtn = styleStudioGlassBtn(new MiuixButton(eqX, btnY - 2, eqW, 42, 'Equip', function()
		{
			confirmSelection();
		}, 0xE6277AF7, 0xFF3E8BFF, 0xFFFFFFFF, 21, 16, hudCam),
			0xE6277AF7, 0xFF3E8BFF, 0xAA93C5FD, 0xDDE0F2FE, 0xFFFFFFFF, 21);
		add(_equipBtn);

		// Left cluster: Side (⇄ L/R) · Download Skins (↓)
		_flipBtn = styleStudioGlassBtn(new MiuixButton(24, btnY, 76, btnH, _previewAsPlayer ? '    R' : '    L', function()
		{
			toggleSideFlip();
		}, 0x24FFFFFF, 0x3EFFFFFF, 0xFFE8EEF7, 18, 12, hudCam),
			0x24FFFFFF, 0x3EFFFFFF, 0x4AFFFFFF, 0x80FFFFFF, 0xFFE8EEF7, 18);
		add(_flipBtn);
		addIconOnButton('flip', 24 + 24, btnY + btnH * 0.5, 20, 0xFFF1F5F9);

		var dlBtn = styleStudioGlassBtn(new MiuixButton(110, btnY, 174, btnH, '     Download Skins', function()
		{
			openGameBananaSkins();
		}, 0x3A7C3AED, 0x588B5CF6, 0xFFF5F3FF, 18, 12, hudCam),
			0x3A7C3AED, 0x588B5CF6, 0x80A78BFA, 0xBBDDD6FE, 0xFFF5F3FF, 18);
		add(dlBtn);
		addIconOnButton('download', 110 + 22, btnY + btnH * 0.5, 19, 0xFFF5F3FF);

		_singSfxBtn = styleStudioGlassBtn(new MiuixButton(296, btnY, 110, btnH, 'Voice: ON', function()
		{
			var nextMute = !OnlineManager.getMuteOwnSingSounds();
			OnlineManager.setMuteOwnSingSounds(nextMute);
			playSelectorSfx(nextMute ? 'cancelMenu' : 'confirmMenu', 0.4);
			refreshSingSfxButton();
		}, 0x24FFFFFF, 0x3CFFFFFF, 0xFFE8EEF7, 18, 11, hudCam),
			0x24FFFFFF, 0x3CFFFFFF, 0x44FFFFFF, 0x72FFFFFF, 0xFFE8EEF7, 18);
		_singSfxBtn.visible = false;
		_singSfxBtn.active = false;
		add(_singSfxBtn);

		// Right cluster: Default · Emotes (☺ visual icon button)
		_emotesBtn = styleStudioGlassBtn(new MiuixButton(FlxG.width - 70, btnY, 46, btnH, '', function()
		{
			if (_listOpen) setListOpen(false);
			setEmoteOpen(!_emoteOpen);
		}, 0x24FFFFFF, 0x3EFFFFFF, 0xFFE8EEF7, 18, 11, hudCam),
			0x24FFFFFF, 0x3EFFFFFF, 0x4AFFFFFF, 0x80FFFFFF, 0xFFE8EEF7, 18);
		add(_emotesBtn);
		addIconOnButton('emote', FlxG.width - 70 + 23, btnY + btnH * 0.5, 24, 0xFFF1F5F9);

		var defBtn = styleStudioGlassBtn(new MiuixButton(FlxG.width - 178, btnY, 98, btnH, 'Default', function()
		{
			confirmDefaultSkin();
		}, 0x24FFFFFF, 0x3EFFFFFF, 0xFFE8EEF7, 18, 12, hudCam),
			0x24FFFFFF, 0x3EFFFFFF, 0x4AFFFFFF, 0x80FFFFFF, 0xFFE8EEF7, 18);
		add(defBtn);

		_swapsBtn = styleStudioGlassBtn(new MiuixButton(FlxG.width - 296, btnY, 108, btnH, backend.Language.getPhrase('studio_swaps_off', 'Swaps: OFF'), function()
		{
			var nextAllow = !OnlineManager.getAllowCharSwap();
			OnlineManager.setAllowCharSwap(nextAllow);
			playSelectorSfx(nextAllow ? 'confirmMenu' : 'cancelMenu', 0.4);
			refreshSwapsButton();
			if (_statusTxt != null)
				_statusTxt.text = nextAllow
					? backend.Language.getPhrase('studio_swaps_on_desc', 'Mid-song swap events can replace custom skin')
					: backend.Language.getPhrase('studio_swaps_off_desc', 'Custom skin stays locked on mid-song swaps');
		}, 0x24FFFFFF, 0x3CFFFFFF, 0xFFE8EEF7, 18, 11, hudCam),
			0x24FFFFFF, 0x3CFFFFFF, 0x44FFFFFF, 0x72FFFFFF, 0xFFE8EEF7, 18);
		_swapsBtn.visible = false;
		_swapsBtn.active = false;
		add(_swapsBtn);

		_hintTxt = makeHudText(0, botY + 79, FlxG.width,
			#if mobile
			'Swipe center to Sing (2-finger Miss) - Tap < > Browse - Tap Search'
			#else
			'LEFT/RIGHT Browse - TAB Side - SHIFT+Notes Poses - CTRL Search - F Fav'
			#end,
			10, 0x99CBD5E1, false, CENTER, false);
		add(_hintTxt);
	}

	function buildEmotePopover()
	{
		_emotePopupGroup = new FlxGroup();
		_emotePopupGroup.visible = false;
		_emotePopupGroup.active = false;
		add(_emotePopupGroup);

		_emoteStripW = 472;
		_emoteStripX = Math.floor(FlxG.width - _emoteStripW - 22);
		_emoteStripY = Math.floor(FlxG.height - 160);

		var bgSpr = new FlxSprite(_emoteStripX, _emoteStripY).loadGraphic(makeStudioGlassGraphic(_emoteStripW, 46, 14, 0xDC101522, 0x4EFFFFFF, 1.0, 0.10));
		bgSpr.antialiasing = true;
		bgSpr.scrollFactor.set();
		bgSpr.cameras = [hudCam];
		_emotePopupGroup.add(bgSpr);

		_emoteStripGroup = new FlxGroup();
		_emotePopupGroup.add(_emoteStripGroup);
		rebuildEmoteStrip();
	}

	function setEmoteOpen(open:Bool)
	{
		_emoteOpen = open;
		if (_emotePopupGroup != null)
		{
			_emotePopupGroup.visible = open;
			_emotePopupGroup.active = open;
		}
		if (open) rebuildEmoteStrip();
	}

	function rebuildEmoteStrip()
	{
		clearGroupDestroy(_emoteStripGroup);
		var lbl = makeHudText(_emoteStripX + 12, _emoteStripY + 15, 58, 'EMOTES', 9, 0xFF9AA7BD, true, LEFT, false);
		_emoteStripGroup.add(lbl);

		if (_previewEmotes == null || _previewEmotes.length == 0)
		{
			_emoteStripGroup.add(makeHudText(_emoteStripX + 74, _emoteStripY + 15, _emoteStripW - 86,
				_previewLoading ? 'Loading animations...' : 'No extra emote animations', 10, 0xFF9AA7BD, false, LEFT, false));
			return;
		}

		var pageCount = Std.int(Math.max(1, Math.ceil(_previewEmotes.length / EMOTES_PER_PAGE)));
		if (_emotePage >= pageCount) _emotePage = 0;
		var start:Int = _emotePage * EMOTES_PER_PAGE;
		var showPager = (pageCount > 1);
		var areaX:Float = _emoteStripX + 70;
		var areaW:Int = _emoteStripW - 80 - (showPager ? 58 : 0);
		var gap = 5;
		var chipW = Std.int((areaW - gap * (EMOTES_PER_PAGE - 1)) / EMOTES_PER_PAGE);

		for (i in 0...EMOTES_PER_PAGE)
		{
			var idx:Int = start + i;
			if (idx >= _previewEmotes.length) break;
			var em = _previewEmotes[idx];
			var animCopy:String = em.anim;
			var chipLbl:String = em.label.length > 9 ? (em.label.substr(0, 8) + '…') : em.label;
			var cb = styleStudioGlassBtn(new MiuixButton(areaX + i * (chipW + gap), _emoteStripY + 9, chipW, 28, chipLbl, function()
			{
				triggerPreviewEmote(animCopy);
			}, 0x24FFFFFF, 0x42FFFFFF, 0xFFE8EEF7, 9, 9, hudCam),
				0x24FFFFFF, 0x42FFFFFF, 0x3AFFFFFF, 0x6AFFFFFF, 0xFFE8EEF7, 9);
			_emoteStripGroup.add(cb);
		}

		if (showPager)
		{
			var px:Float = _emoteStripX + _emoteStripW - 60;
			var prevB = styleStudioGlassBtn(new MiuixButton(px, _emoteStripY + 10, 24, 26, '<', function()
			{
				_emotePage = (_emotePage - 1 + pageCount) % pageCount;
				rebuildEmoteStrip();
			}, 0x24FFFFFF, 0x42FFFFFF, 0xFFE8EEF7, 8, 10, hudCam),
				0x24FFFFFF, 0x42FFFFFF, 0x3AFFFFFF, 0x6AFFFFFF, 0xFFE8EEF7, 8);
			var nextB = styleStudioGlassBtn(new MiuixButton(px + 28, _emoteStripY + 10, 24, 26, '>', function()
			{
				_emotePage = (_emotePage + 1) % pageCount;
				rebuildEmoteStrip();
			}, 0x24FFFFFF, 0x42FFFFFF, 0xFFE8EEF7, 8, 10, hudCam),
				0x24FFFFFF, 0x42FFFFFF, 0x3AFFFFFF, 0x6AFFFFFF, 0xFFE8EEF7, 8);
			_emoteStripGroup.add(prevB);
			_emoteStripGroup.add(nextB);
		}
	}

	function buildListOverlay()
	{
		_listOverlayGroup = new FlxGroup();
		_listOverlayGroup.visible = false;
		_listOverlayGroup.active = false;
		add(_listOverlayGroup);

		var dim = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xA805070E);
		dim.scrollFactor.set();
		dim.cameras = [hudCam];
		_listOverlayGroup.add(dim);

		var px:Float = Math.floor((FlxG.width - LIST_PANEL_W) * 0.5);
		var py:Float = Math.floor((FlxG.height - LIST_PANEL_H) * 0.5);

		var panelBg = new FlxSprite(px, py).loadGraphic(makeStudioGlassGraphic(LIST_PANEL_W, LIST_PANEL_H, 22, 0xE2101522, 0x52FFFFFF, 1.2, 0.10));
		panelBg.antialiasing = true;
		panelBg.scrollFactor.set();
		panelBg.cameras = [hudCam];
		_listOverlayGroup.add(panelBg);

		_listOverlayGroup.add(makeHudText(px + 22, py + 15, 360, 'Character List', 20, 0xFFF4F7FC, true, LEFT, false));

		var closeListBtn = styleStudioGlassBtn(new MiuixButton(px + LIST_PANEL_W - 50, py + 11, 34, 34, 'X', function()
		{
			setListOpen(false);
		}, 0x24FFFFFF, 0x3EFFFFFF, 0xFFE8EEF7, 10, 13, hudCam),
			0x24FFFFFF, 0x3EFFFFFF, 0x38FFFFFF, 0x66FFFFFF, 0xFFE8EEF7, 10);
		_listOverlayGroup.add(closeListBtn);

		_listOverlayGroup.add(OnlineUiKit.makeDivider(px + 18, py + 54, LIST_PANEL_W - 36, 0x28FFFFFF, hudCam));

		var innerX:Float = px + 20;
		var innerW:Int = LIST_PANEL_W - 40;
		searchField = OnlineUiKit.themeInput(new MiuixInputField(innerX, py + 66, innerW - 44, 38, '', 'Search character or mod... (Ctrl+F)', 13, hudCam));
		searchField.onChange = function(_, cur)
		{
			var nextQ:String = (cur != null) ? cur : '';
			_lastSearchText = nextQ;
			if (clearSearchBtn != null) clearSearchBtn.visible = (nextQ.length > 0);
			applyFilter(nextQ, false);
		};
		_listOverlayGroup.add(searchField);

		clearSearchBtn = styleStudioGlassBtn(new MiuixButton(innerX + innerW - 38, py + 67, 38, 36, 'X', function()
		{
			if (searchField != null) searchField.text = '';
			_lastSearchText = '';
			if (clearSearchBtn != null) clearSearchBtn.visible = false;
			applyFilter('', false);
		}, 0x20FFFFFF, 0x36FFFFFF, 0xFFE8EEF7, 12, 13, hudCam),
			0x20FFFFFF, 0x36FFFFFF, 0x30FFFFFF, 0x58FFFFFF, 0xFFE8EEF7, 12);
		clearSearchBtn.visible = false;
		_listOverlayGroup.add(clearSearchBtn);

		var tabLabels = ['All', 'Fav', 'Base', 'Mods'];
		var tabW = 86;
		var tabGap = 6;
		_tabBtns = [];
		for (ti in 0...tabLabels.length)
		{
			var capIdx = ti;
			var tb = new MiuixButton(innerX + ti * (tabW + tabGap), py + 112, tabW, 30, tabLabels[ti], function()
			{
				setFilterTab(capIdx);
			}, 0x1EFFFFFF, 0x32FFFFFF, 0xFFDCE4F2, 11, 11, hudCam);
			_tabBtns.push(tb);
			_listOverlayGroup.add(tb);
		}
		refreshTabStyles();

		countTxt = makeHudText(innerX + 368, py + 119, innerW - 370, '', 11, 0xFF9AA7BD, true, RIGHT, false);
		_listOverlayGroup.add(countTxt);

		_listX = innerX;
		_listY = py + 150;
		_listW = innerW - 18;
		_listH = VISIBLE_ROWS * (ROW_H + ROW_GAP) - ROW_GAP;

		_scrollTrackX = innerX + innerW - 8;
		_scrollTrackY = _listY;
		_scrollTrackH = _listH;
		scrollTrackBg = MiuixUI.makeRoundedSprite(_scrollTrackX, _listY, 6, _listH, 0x18FFFFFF, 3, 0, 0, hudCam);
		_listOverlayGroup.add(scrollTrackBg);
		scrollThumb = MiuixUI.makeRoundedSprite(_scrollTrackX, _listY, 6, 48, 0x62FFFFFF, 3, 0, 0, hudCam);
		_listOverlayGroup.add(scrollThumb);

		_rowsGroup = new FlxGroup();
		_listOverlayGroup.add(_rowsGroup);

		// Pre-allocate pooled recycled row widgets once (0 allocations / 0 BitmapData churn while scrolling 2600+ skins!)
		_rowWFull = _listW;
		_rowWStar = _listW - 40;
		_rowGfxIdle = makeStudioGlassGraphic(_rowWStar, ROW_H, 12, 0x16FFFFFF, 0x24FFFFFF, 1.0, 0.08);
		_rowGfxHover = makeStudioGlassGraphic(_rowWStar, ROW_H, 12, 0x2CFFFFFF, 0x48FFFFFF, 1.0, 0.14);
		_rowGfxSel = makeStudioGlassGraphic(_rowWStar, ROW_H, 12, 0x4E277AF7, 0x9060A5FA, 1.1, 0.14);
		_rowGfxSelHover = makeStudioGlassGraphic(_rowWStar, ROW_H, 12, 0x6A3B82F6, 0xB893C5FD, 1.15, 0.18);
		_starBtnGfxOff = makeStudioGlassGraphic(34, 34, 10, 0x16FFFFFF, 0x24FFFFFF, 1.0, 0.08);
		_starBtnGfxOffHover = makeStudioGlassGraphic(34, 34, 10, 0x2CFFFFFF, 0xAAFEF08A, 1.0, 0.14);
		_starBtnGfxOn = makeStudioGlassGraphic(34, 34, 10, 0x4DF59E0B, 0x88FACC15, 1.0, 0.12);
		_starBtnGfxOnHover = makeStudioGlassGraphic(34, 34, 10, 0x6EFBBF24, 0xAAFEF08A, 1.1, 0.18);

		_listEmptyTitle = makeHudText(_listX + 20, _listY + 116, _listW - 40, '', 15, 0xFFF4F7FC, true, CENTER, false);
		_listEmptySub = makeHudText(_listX + 20, _listY + 142, _listW - 40, '', 11, 0xFF9AA7BD, false, CENTER, false);
		_listEmptyTitle.visible = false;
		_listEmptySub.visible = false;
		_rowsGroup.add(_listEmptyTitle);
		_rowsGroup.add(_listEmptySub);

		_rowPool = [];
		for (slot in 0...VISIBLE_ROWS)
		{
			var ry = _listY + slot * (ROW_H + ROW_GAP);
			var capSlot = slot;
			var btn = new MiuixButton(_listX, ry, _rowWStar, ROW_H, '', function()
			{
				if (capSlot >= _rowPool.length) return;
				var pickIdx = _rowPool[capSlot].groupIdx;
				if (pickIdx < 0 || pickIdx >= filteredGroups.length) return;
				if (selectedIdx == pickIdx)
				{
					setListOpen(false);
					return;
				}
				_navSlideDir = (pickIdx > selectedIdx) ? 1 : -1;
				selectedIdx = pickIdx;
				playSelectorSfx('CS_select', 0.45);
				updateHeaderAndStatus();
				refreshPreview();
				setListOpen(false);
			}, 0x16FFFFFF, 0x2CFFFFFF, 0xFFF4F7FC, 12, 13, hudCam);
			btn.setGameGraphics(_rowGfxIdle, _rowGfxHover, 0xFFF4F7FC, false);
			_rowsGroup.add(btn);

			var nameTxt = makeHudText(_listX + 14, ry + 7, 330, '', 14, 0xFFF4F7FC, true, LEFT, false);
			_rowsGroup.add(nameTxt);
			var subTxt = makeHudText(_listX + 14, ry + 26, 350, '', 10, 0xFF9AA7BD, false, LEFT, false);
			_rowsGroup.add(subTxt);

			var badgeBg = new FlxSprite(_listX + _rowWStar - 66, ry + 13).makeGraphic(1, 1, 0x00000000);
			badgeBg.scrollFactor.set();
			badgeBg.antialiasing = true;
			badgeBg.cameras = [hudCam];
			_rowsGroup.add(badgeBg);
			var badgeTxt = makeHudText(_listX + _rowWStar - 66, ry + 16, 58, '', 8, 0xFFFFFFFF, true, CENTER, false);
			_rowsGroup.add(badgeTxt);

			var starBtnX:Float = _listX + _listW - 35;
			var starBtn = new MiuixButton(starBtnX, ry + 6, 34, 34, '', function()
			{
				if (capSlot >= _rowPool.length) return;
				var pickIdx = _rowPool[capSlot].groupIdx;
				if (pickIdx < 0 || pickIdx >= filteredGroups.length) return;
				toggleFavoriteGroup(filteredGroups[pickIdx], false);
			}, 0x16FFFFFF, 0x2CFFFFFF, 0xFFFACC15, 10, 12, hudCam);
			starBtn.setGameGraphics(_starBtnGfxOff, _starBtnGfxOffHover, 0xFFFACC15, false);
			_rowsGroup.add(starBtn);
			var starIcon = makeStarSprite(starBtnX + 8, ry + 14, 18, false);
			_rowsGroup.add(starIcon);

			_rowPool.push({
				bg: btn,
				nameTxt: nameTxt,
				subTxt: subTxt,
				badgeBg: badgeBg,
				badgeTxt: badgeTxt,
				starBtn: starBtn,
				starIcon: starIcon,
				groupIdx: -1
			});
		}
	}

	function getCachedBadgeGfx(w:Int, h:Int, bgCol:Int):FlxGraphic
	{
		var key = '${w}x${h}_$bgCol';
		var g = _cachedBadgeGfx.get(key);
		if (g != null && Paths.isGraphicValid(g)) return g;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(bgCol & 0xFFFFFF, ((bgCol >>> 24) & 0xFF) / 255.0);
		sh.graphics.drawRoundRect(0, 0, w, h, 16, 16);
		sh.graphics.endFill();
		bmp.draw(sh, null, null, null, null, true);
		g = FlxGraphic.fromBitmapData(bmp, false, '__uli_cs_badge_$key', false);
		if (g != null) { g.persist = true; g.destroyOnNoUse = false; _cachedBadgeGfx.set(key, g); }
		return g;
	}

	function setListOpen(open:Bool, focusSearch:Bool = false)
	{
		_listOpen = open;
		if (!open)
		{
			PsychUIInputText.focusOn = null;
			_draggingList = false;
			_draggingScrollbar = false;
		}
		if (_listOverlayGroup != null)
		{
			_listOverlayGroup.visible = open;
			_listOverlayGroup.active = open;
		}
		if (open)
		{
			scrollOffset = Std.int(Math.max(0, Math.min(filteredGroups.length - VISIBLE_ROWS, selectedIdx - 2)));
			rebuildRows();
			if (focusSearch && searchField != null && searchField.input != null)
				PsychUIInputText.focusOn = searchField.input;
		}
	}

	function refreshTabStyles()
	{
		for (i in 0..._tabBtns.length)
		{
			var b = _tabBtns[i];
			if (b == null) continue;
			if (i == activeFilterTab)
				styleStudioGlassBtn(b, 0xCC277AF7, 0xE63E8BFF, 0x7A93C5FD, 0xA8BFDBFE, 0xFFFFFFFF, 11);
			else
				styleStudioGlassBtn(b, 0x1EFFFFFF, 0x32FFFFFF, 0x2EFFFFFF, 0x52FFFFFF, 0xFFDCE4F2, 11);
		}
	}

	function setFilterTab(idx:Int)
	{
		if (idx == activeFilterTab) return;
		activeFilterTab = idx;
		playSelectorSfx('scrollMenu', 0.4);
		refreshTabStyles();
		applyFilter(null, false);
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

	function setStaticManVisible(show:Bool, playSfx:Bool = false)
	{
		if (_staticMan != null)
		{
			_staticMan.visible = show;
			_staticMan.flipX = !_previewAsPlayer;
			if (show) _staticMan.animation.play('idle');
		}
		if (_staticSfx != null)
		{
			if (playSfx && show)
			{
				if (!_staticSfx.playing) try { _staticSfx.play(true); } catch (_:Dynamic) {}
			}
			else if (_staticSfx.playing)
			{
				try { _staticSfx.stop(); } catch (_:Dynamic) {}
			}
		}
	}

	function getInitialEquippedSkinId():String
	{
		return _customSkinMode
			? (_customEquippedSkin != null ? _customEquippedSkin.trim() : '')
			: OnlineManager.getSkin().trim();
	}

	function buildGroupedEntries(raw:Array<OnlineCharEntry>):Array<OnlineCharGroup>
	{
		var out:Array<OnlineCharGroup> = [];
		var map:Map<String, OnlineCharGroup> = new Map();

		// Build lookup so suffix stripping only merges real character families inside the same mod+kind
		var existsInScope:Map<String, Bool> = new Map();
		for (c in raw)
		{
			if (c == null || c.id.length == 0) continue;
			var scope = c.modFolder.toLowerCase() + '|' + c.kind + '|';
			existsInScope.set(scope + c.id.toLowerCase(), true);
		}

		for (c in raw)
		{
			if (c == null) continue;
			if (c.id.length == 0)
			{
				out.push({
					baseId: '',
					label: '(NONE)',
					modFolder: '',
					kind: 'auto',
					cacheRoot: null,
					defaultId: '',
					leftId: '',
					rightId: '',
					hasPair: false
				});
				continue;
			}

			var scope = c.modFolder.toLowerCase() + '|' + c.kind + '|';
			var idLow = c.id.toLowerCase();
			var baseId = c.id;
			var role = 0; // 0=base/both, 1=left, 2=right

			for (suf in RIGHT_SUFFIX)
			{
				if (idLow.endsWith(suf) && c.id.length > suf.length)
				{
					var cand = c.id.substr(0, c.id.length - suf.length);
					var candLow = cand.toLowerCase();
					var hasPeer = existsInScope.exists(scope + candLow);
					if (!hasPeer)
					{
						for (ls in LEFT_SUFFIX)
							if (existsInScope.exists(scope + candLow + ls)) { hasPeer = true; break; }
					}
					if (hasPeer)
					{
						baseId = cand;
						role = 2;
						break;
					}
				}
			}
			if (role == 0)
			{
				for (suf in LEFT_SUFFIX)
				{
					if (idLow.endsWith(suf) && c.id.length > suf.length)
					{
						var cand = c.id.substr(0, c.id.length - suf.length);
						var candLow = cand.toLowerCase();
						var hasPeer = existsInScope.exists(scope + candLow);
						if (!hasPeer)
						{
							for (rs in RIGHT_SUFFIX)
								if (existsInScope.exists(scope + candLow + rs)) { hasPeer = true; break; }
						}
						if (hasPeer)
						{
							baseId = cand;
							role = 1;
							break;
						}
					}
				}
			}

			var key = scope + baseId.toLowerCase();
			var grp = map.get(key);
			if (grp == null)
			{
				grp = {
					baseId: baseId,
					label: baseId.replace('-', ' '),
					modFolder: c.modFolder,
					kind: c.kind,
					cacheRoot: c.cacheRoot,
					defaultId: c.id,
					leftId: (role == 1) ? c.id : '',
					rightId: (role == 2) ? c.id : '',
					hasPair: false
				};
				map.set(key, grp);
				out.push(grp);
			}
			else
			{
				if (role == 0) grp.defaultId = c.id;
				else if (role == 1 && grp.leftId.length == 0) grp.leftId = c.id;
				else if (role == 2 && grp.rightId.length == 0) grp.rightId = c.id;
			}
		}

		for (g in out)
		{
			if (g.baseId.length == 0)
			{
				g.idLow = '';
				g.labelLow = '(none)';
				g.modLow = '';
				g.searchHay = 'none song default auto';
				continue;
			}
			if (g.leftId.length == 0) g.leftId = g.defaultId;
			if (g.rightId.length == 0) g.rightId = g.defaultId;
			g.hasPair = (g.leftId.toLowerCase() != g.rightId.toLowerCase());
			g.idLow = g.baseId.toLowerCase();
			g.labelLow = g.label.toLowerCase();
			g.modLow = g.modFolder.toLowerCase();
			g.searchHay = g.idLow + ' ' + g.labelLow + ' ' + g.defaultId.toLowerCase() + ' ' + g.leftId.toLowerCase() + ' ' + g.rightId.toLowerCase() + ' ' + g.modLow + ' ' + g.kind;
		}

		return out;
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
				for (sub in ['characters', 'data/characters', 'shared/data/characters', 'preload/data/characters'])
				{
					try
					{
						var chDir = d + '/' + sub;
						if (FileSystem.exists(chDir) && FileSystem.isDirectory(chDir))
						{
							var mt = Std.int(FileSystem.stat(chDir).mtime.getTime() / 1000.0);
							if (mt > chStamp) chStamp = mt;
						}
					}
					catch (_:Dynamic) {}
				}
				liveMods.push(m + '@' + chStamp);
			}
		}
		return liveMods.join('|') + '|singonly_v6';
		#else
		return 'base|singonly_v6';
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
		for (m in enabledMods)
		{
			var d = Paths.mods(m);
			if (FileSystem.exists(d) && FileSystem.isDirectory(d))
				modRoots.push({name: m, dir: d, cacheRoot: null});
		}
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
				try
				{
					var rawDef = File.getContent(defFilePath);
					if (!OnlineCharPreviewUtil.hasDirectionalSingAnims(kind, rawDef)) return;
					if (!OnlineCharPreviewUtil.hasRenderableSkinAssets(scanRootDir, kind, defFilePath, clean, rawDef)) return;
				}
				catch (_:Dynamic) { return; }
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
				allGroups = buildGroupedEntries(allChars);
				_scanLoading = false;
				var keepCur = (filteredGroups.length > 0 && selectedIdx >= 0 && selectedIdx < filteredGroups.length)
					? filteredGroups[selectedIdx].baseId
					: getInitialEquippedSkinId();
				applyFilter(getLiveSearchQuery(), false, keepCur);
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

	static function scoreGroupMatch(g:OnlineCharGroup, rawQ:String, tokens:Array<String>):Int
	{
		var hay = (g.searchHay != null) ? g.searchHay : (g.baseId + ' ' + g.label + ' ' + g.modFolder + ' ' + g.kind).toLowerCase();
		for (tk in tokens)
			if (hay.indexOf(tk) < 0) return -1;
		var idLow = (g.idLow != null) ? g.idLow : g.baseId.toLowerCase();
		if (idLow == rawQ || (g.defaultId != null && g.defaultId.toLowerCase() == rawQ)) return 0;
		if (idLow.startsWith(rawQ)) return 1;
		var lblLow = (g.labelLow != null) ? g.labelLow : g.label.toLowerCase();
		if (lblLow.startsWith(rawQ)) return 2;
		if (idLow.indexOf(rawQ) >= 0) return 3;
		var modLow = (g.modLow != null) ? g.modLow : g.modFolder.toLowerCase();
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

		var scored:Array<{grp:OnlineCharGroup, score:Int, fav:Bool}> = [];
		for (g in allGroups)
		{
			var isFav = isGroupFavorite(g);
			if (activeFilterTab == 1 && !isFav) continue;
			if (activeFilterTab == 2 && g.kind != 'auto' && g.kind != 'vanilla') continue;
			if (activeFilterTab == 3 && (g.kind == 'auto' || g.kind == 'vanilla')) continue;

			if (tokens.length == 0)
				scored.push({grp: g, score: 0, fav: isFav});
			else
			{
				var sc = scoreGroupMatch(g, q, tokens);
				if (sc >= 0) scored.push({grp: g, score: sc, fav: isFav});
			}
		}

		if (scored.length > 1)
		{
			scored.sort(function(a, b)
			{
				var aAuto = (a.grp.kind == 'auto');
				var bAuto = (b.grp.kind == 'auto');
				if (aAuto != bAuto) return aAuto ? -1 : 1;
				if (tokens.length > 0 && a.score != b.score) return a.score - b.score;
				if (a.fav != b.fav) return a.fav ? -1 : 1;
				return Reflect.compare(a.grp.baseId.toLowerCase(), b.grp.baseId.toLowerCase());
			});
		}

		filteredGroups = [for (s in scored) s.grp];

		var targetId:String = (keepSelectedId != null && keepSelectedId.length > 0)
			? keepSelectedId.toLowerCase()
			: ((tokens.length == 0) ? getInitialEquippedSkinId().toLowerCase() : '');
		selectedIdx = 0;
		if (targetId.length > 0)
		{
			for (i in 0...filteredGroups.length)
			{
				var fg = filteredGroups[i];
				if (fg.baseId.toLowerCase() == targetId
					|| fg.defaultId.toLowerCase() == targetId
					|| fg.leftId.toLowerCase() == targetId
					|| fg.rightId.toLowerCase() == targetId)
				{
					selectedIdx = i;
					if (fg.hasPair && fg.rightId.toLowerCase() == targetId && fg.leftId.toLowerCase() != targetId)
						_previewAsPlayer = true;
					break;
				}
			}
		}
		if (_flipBtn != null) _flipBtn.setText(_previewAsPlayer ? '    R' : '    L');
		scrollOffset = Std.int(Math.max(0, Math.min(filteredGroups.length - VISIBLE_ROWS, selectedIdx - 2)));
		if (_listOpen) rebuildRows();
		updateHeaderAndStatus();
		if (immediatePreview)
		{
			_pendingPreviewRefresh = false;
			refreshPreview();
		}
		else
		{
			_pendingPreviewRefresh = true;
			_previewDebounceTimer = DEBOUNCE_SEC;
		}
	}

	function stepCharacter(delta:Int, wrap:Bool = true)
	{
		if (filteredGroups.length == 0) return;
		var next = selectedIdx + delta;
		if (wrap)
			next = (next % filteredGroups.length + filteredGroups.length) % filteredGroups.length;
		else
			next = Std.int(Math.max(0, Math.min(filteredGroups.length - 1, next)));
		if (next == selectedIdx) return;

		_navSlideDir = (delta > 0) ? 1 : -1;
		selectedIdx = next;
		if (delta > 0 && _arrowRight != null) _arrowRight.x = _arBaseX + 34;
		if (delta < 0 && _arrowLeft != null) _arrowLeft.x = _alBaseX - 34;
		playSelectorSfx('CS_select', 0.6);

		if (_listOpen)
		{
			if (selectedIdx < scrollOffset) scrollOffset = selectedIdx;
			else if (selectedIdx >= scrollOffset + VISIBLE_ROWS) scrollOffset = selectedIdx - VISIBLE_ROWS + 1;
			rebuildRows();
		}
		updateHeaderAndStatus();
		_pendingPreviewRefresh = true;
		_previewDebounceTimer = DEBOUNCE_SEC;
	}

	function toggleSideFlip()
	{
		_previewAsPlayer = !_previewAsPlayer;
		if (_flipBtn != null) _flipBtn.setText(_previewAsPlayer ? '    R' : '    L');
		playSelectorSfx('CS_select', 0.45);
		updateHeaderAndStatus();
		refreshPreview();
	}

	function getKindBadge(kind:String):{label:String, bg:Int, fg:Int}
	{
		return switch (kind)
		{
			case 'auto': {label: 'AUTO', bg: 0xFF2A7CF8, fg: 0xFFFFFFFF};
			case 'vslice': {label: 'V-SLICE', bg: 0xFF9333EA, fg: 0xFFFFFFFF};
			case 'codename': {label: 'CNE', bg: 0xFF059669, fg: 0xFFFFFFFF};
			case 'psych': {label: 'PSYCH', bg: 0xFF6D28D9, fg: 0xFFFFFFFF};
			default: {label: 'BASE', bg: 0xFF475569, fg: 0xFFFFFFFF};
		};
	}

	function updateHeaderAndStatus()
	{
		if (_titleTxt == null) return;
		if (filteredGroups.length == 0 || selectedIdx < 0 || selectedIdx >= filteredGroups.length)
		{
			_titleTxt.text = 'NO MATCH';
			_titleTxt.scaleX = _titleTxt.scaleY = 0.72;
			_titleTxt.x = Math.floor((FlxG.width - _titleTxt.width) * 0.5);
			if (_subMetaTxt != null) _subMetaTxt.text = 'Open List (CTRL) to adjust filter';
			if (_kindBg != null) _kindBg.color = 0xFF334155;
			if (_kindTxt != null) _kindTxt.text = '--';
			if (_pairBadgeBg != null) _pairBadgeBg.visible = false;
			if (_pairBadgeTxt != null) _pairBadgeTxt.visible = false;
			if (_statusTxt != null) { _statusTxt.text = 'No characters found'; _statusTxt.alpha = 0.7; }
			refreshPreviewFavButton();
			return;
		}

		var grp = filteredGroups[selectedIdx];
		var rawTitle = (grp.baseId.length == 0) ? 'NONE' : grp.label.toUpperCase();
		if (rawTitle.length > 22) rawTitle = rawTitle.substr(0, 21) + '...';
		_titleTxt.scaleX = 1.0;
		_titleTxt.scaleY = 1.0;
		_titleTxt.text = rawTitle;
		var maxTitleW:Float = FlxG.width - 520;
		if (_titleTxt.width > maxTitleW && _titleTxt.width > 1)
		{
			var sc = FlxMath.bound(maxTitleW / _titleTxt.width, 0.42, 0.92);
			_titleTxt.scaleX = sc;
			_titleTxt.scaleY = sc;
		}
		else
		{
			_titleTxt.scaleX = 0.85;
			_titleTxt.scaleY = 0.85;
		}
		_titleTxt.x = Math.floor((FlxG.width - _titleTxt.width) * 0.5);
		_titleTxt.y = Math.floor(8 + (42 - _titleTxt.height) * 0.5);

		if (_kindBg != null) _kindBg.visible = false;
		if (_kindTxt != null) _kindTxt.visible = false;
		if (_pairBadgeBg != null && _pairBadgeTxt != null)
		{
			_pairBadgeBg.visible = grp.hasPair;
			_pairBadgeTxt.visible = grp.hasPair;
			_pairBadgeTxt.text = _previewAsPlayer ? 'R / L' : 'L / R';
		}

		var isFav = isGroupFavorite(grp);
		if (_subMetaTxt != null)
		{
			var parts:Array<String> = [];
			if (grp.baseId.length == 0) parts.push('Uses each song\'s original character');
			else parts.push(grp.modFolder.length > 0 ? grp.modFolder : 'Base Game');
			if (grp.hasPair) parts.push(_previewAsPlayer ? 'Variant: ${grp.rightId}' : 'Variant: ${grp.leftId}');
			if (isFav) parts.push('Favorite');
			if (_scanLoading) parts.push('Scanning...');
			_subMetaTxt.text = parts.join('  ·  ');
		}

		var curEq = getInitialEquippedSkinId().toLowerCase();
		var activeId = getActiveGroupCharId(grp).toLowerCase();
		var equippedMatch = (activeId == curEq) || (grp.baseId.length == 0 && curEq.length == 0)
			|| (grp.hasPair && (grp.leftId.toLowerCase() == curEq || grp.rightId.toLowerCase() == curEq));
		if (_statusTxt != null)
		{
			_statusTxt.text = equippedMatch ? 'Selected!' : 'Press ACCEPT to select!';
			_statusTxt.alpha = equippedMatch ? 1.0 : 0.85;
		}
		if (_arrowLeft != null) _arrowLeft.alpha = (filteredGroups.length > 1) ? 0.92 : 0.25;
		if (_arrowRight != null) _arrowRight.alpha = (filteredGroups.length > 1) ? 0.92 : 0.25;
		refreshPreviewFavButton();
		positionHeaderIcon();
	}

	function positionHeaderIcon()
	{
		if (previewIcon == null || _titleTxt == null) return;
		var hasValid = (filteredGroups.length > 0 && selectedIdx >= 0 && selectedIdx < filteredGroups.length && filteredGroups[selectedIdx].baseId.length > 0);
		previewIcon.visible = hasValid;
		if (!hasValid) return;
		previewIcon.x = Math.max(8, Math.round(_titleTxt.x - previewIcon.width - 14));
		previewIcon.y = Math.round(_titleTxt.y + (_titleTxt.height - previewIcon.height) * 0.5 + 1);
	}

	function refreshPreviewFavButton()
	{
		if (_favStar == null) return;
		var hasValid = (filteredGroups.length > 0 && selectedIdx >= 0 && selectedIdx < filteredGroups.length && filteredGroups[selectedIdx].baseId.length > 0);
		_favStar.visible = hasValid;
		if (!hasValid) return;
		var isFav = isGroupFavorite(filteredGroups[selectedIdx]);
		var gfx = getStarGraphic(isFav);
		if (gfx != null)
		{
			_favStar.loadGraphic(gfx);
			_favStar.setGraphicSize(34, 34);
			_favStar.updateHitbox();
		}
		if (_titleTxt != null)
		{
			_favStar.x = Math.min(FlxG.width - 118, Math.round(_titleTxt.x + _titleTxt.width + 14));
			_favStar.y = Math.round(_titleTxt.y + (_titleTxt.height - 34) * 0.5 + 1);
		}
		_favStar.alpha = 1.0;
	}

	function tweenStageColor(target:FlxColor, instant:Bool = false)
	{
		for (tw in _colorTweens)
			if (tw != null) try { tw.cancel(); } catch (_:Dynamic) {}
		_colorTweens = [];

		var col = new FlxColor(target);
		// Prevent pure-black/very-dark healthbar colors (e.g. aelpato [0,0,0]) from blacking out the whole stage
		if ((col.red + col.green + col.blue) < 36)
			col = 0xFF475569;
		else
		{
			col.lightness = FlxMath.bound(col.lightness, 0.28, 0.72);
			col.saturation = Math.min(0.85, col.saturation);
		}

		for (obj in _stageTintObjects)
		{
			if (obj == null) continue;
			if (instant)
			{
				obj.color = col;
			}
			else
			{
				var tw:FlxTween = null;
				tw = FlxTween.color(obj, 0.72, obj.color, col, {
					ease: FlxEase.quadOut,
					onComplete: function(_) { if (tw != null) _colorTweens.remove(tw); }
				});
				_colorTweens.push(tw);
			}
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

	function cleanupOutgoingChar()
	{
		if (_outgoingSlideTween != null)
		{
			try { _outgoingSlideTween.cancel(); } catch (_:Dynamic) {}
			_outgoingSlideTween = null;
		}
		if (_outgoingChar != null)
		{
			if (charGroup != null) charGroup.remove(_outgoingChar, true);
			try { _outgoingChar.destroy(); } catch (_:Dynamic) {}
			_outgoingChar = null;
		}
	}

	function disposePreviewAssets(forceGc:Bool = false, keepOutgoingSlide:Bool = false)
	{
		if (_charSlideTween != null)
		{
			try { _charSlideTween.cancel(); } catch (_:Dynamic) {}
			_charSlideTween = null;
		}
		if (keepOutgoingSlide && !forceGc && previewChar != null && charGroup != null)
		{
			cleanupOutgoingChar();
			var slideDir:Int = (_navSlideDir != 0) ? _navSlideDir : 1;
			var outChar = previewChar;
			previewChar = null;
			// Destroy any auxiliary overlays in charGroup (e.g. lip overlay) while keeping outChar for slideout
			var others = charGroup.members.copy();
			for (m in others)
			{
				if (m != null && m != outChar)
				{
					charGroup.remove(m, true);
					try { m.destroy(); } catch (_:Dynamic) {}
				}
			}
			_outgoingChar = outChar;
			FlxTween.cancelTweensOf(outChar);
			_outgoingSlideTween = FlxTween.tween(outChar, {x: outChar.x - slideDir * (FlxG.width * 0.78), y: outChar.y, alpha: 0.0}, 0.22, {
				ease: FlxEase.expoIn,
				onComplete: function(_)
				{
					cleanupOutgoingChar();
					if (_previewLoading) setLoaderVisible(true);
				}
			});
		}
		else
		{
			cleanupOutgoingChar();
			if (previewChar != null)
			{
				if (charGroup != null) charGroup.remove(previewChar, true);
				try { previewChar.destroy(); } catch (_:Dynamic) {}
				previewChar = null;
			}
			clearGroupDestroy(charGroup);
		}
		if (previewIcon != null)
		{
			if (_headerIconGroup != null) _headerIconGroup.remove(previewIcon, true);
			try { previewIcon.destroy(); } catch (_:Dynamic) {}
			previewIcon = null;
		}
		clearGroupDestroy(_headerIconGroup);

		if (forceGc)
		{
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
		if (filteredGroups.length <= VISIBLE_ROWS) return;
		var next = Std.int(Math.max(0, Math.min(filteredGroups.length - VISIBLE_ROWS, scrollOffset + delta)));
		if (next == scrollOffset) return;
		scrollOffset = next;
		rebuildRows();
	}

	function scrollToIndex(idx:Int)
	{
		if (filteredGroups.length <= VISIBLE_ROWS) return;
		var next = Std.int(Math.max(0, Math.min(filteredGroups.length - VISIBLE_ROWS, idx)));
		if (next == scrollOffset) return;
		scrollOffset = next;
		rebuildRows();
	}

	function scrubScrollbarToY(mouseY:Float)
	{
		if (filteredGroups.length <= VISIBLE_ROWS) return;
		var maxScroll:Int = filteredGroups.length - VISIBLE_ROWS;
		var ratio = VISIBLE_ROWS / filteredGroups.length;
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

	function rebuildRows()
	{
		var suffix = _scanLoading ? '  (scanning...)' : '';
		if (countTxt != null) countTxt.text = '${filteredGroups.length} / ${allGroups.length}$suffix';

		if (scrollThumb != null)
		{
			if (filteredGroups.length <= VISIBLE_ROWS)
			{
				scrollThumb.visible = false;
			}
			else
			{
				scrollThumb.visible = true;
				var ratio = VISIBLE_ROWS / filteredGroups.length;
				var thumbH = Math.max(30, _listH * ratio);
				var maxScroll = Math.max(1, filteredGroups.length - VISIBLE_ROWS);
				scrollThumb.setGraphicSize(6, Std.int(thumbH));
				scrollThumb.updateHitbox();
				scrollThumb.y = _listY + (scrollOffset / maxScroll) * (_listH - thumbH);
			}
		}

		var empty = (filteredGroups.length == 0);
		if (_listEmptyTitle != null)
		{
			_listEmptyTitle.visible = empty;
			if (empty) _listEmptyTitle.text = (activeFilterTab == 1) ? 'No favorite characters yet.' : 'No characters match.';
		}
		if (_listEmptySub != null)
		{
			_listEmptySub.visible = empty;
			if (empty) _listEmptySub.text = (activeFilterTab == 1) ? 'Press F or click a star to favorite.' : 'Try another search word or switch tabs.';
		}

		var curEquippedId = getInitialEquippedSkinId().toLowerCase();
		for (slot in 0..._rowPool.length)
		{
			var row = _rowPool[slot];
			var idx = scrollOffset + slot;
			if (empty || idx >= filteredGroups.length)
			{
				row.groupIdx = -1;
				row.bg.visible = row.bg.active = false;
				row.nameTxt.visible = false;
				row.subTxt.visible = false;
				row.badgeBg.visible = false;
				row.badgeTxt.visible = false;
				row.starBtn.visible = row.starBtn.active = false;
				row.starIcon.visible = false;
				continue;
			}

			var grp = filteredGroups[idx];
			row.groupIdx = idx;
			var isSel = (idx == selectedIdx);
			var isEq = (grp.baseId.length > 0) && (grp.leftId.toLowerCase() == curEquippedId || grp.rightId.toLowerCase() == curEquippedId || grp.defaultId.toLowerCase() == curEquippedId);
			var isFav = isGroupFavorite(grp);
			var hasStar = (grp.baseId.length > 0);
			var rowMainW:Int = hasStar ? _rowWStar : _rowWFull;

			row.bg.visible = row.bg.active = true;
			row.bg.btnW = rowMainW;
			row.bg.setGameGraphics(isSel ? _rowGfxSel : _rowGfxIdle, isSel ? _rowGfxSelHover : _rowGfxHover, 0xFFF4F7FC, false);
			if (row.bg.bg != null)
			{
				row.bg.bg.scale.x = rowMainW / Math.max(1.0, _rowWStar);
				row.bg.bg.updateHitbox();
			}

			var nameStr = (grp.baseId.length == 0) ? '(NONE) · Song Default' : grp.label;
			if (nameStr.length > 28) nameStr = nameStr.substr(0, 27) + '…';
			row.nameTxt.visible = true;
			row.nameTxt.text = nameStr;
			row.nameTxt.color = isSel ? 0xFF93C5FD : 0xFFF4F7FC;

			var subStr = (grp.baseId.length == 0)
				? 'Automatic per song'
				: (grp.modFolder.length > 0 ? grp.modFolder : 'Base Game');
			if (grp.hasPair) subStr += '  ·  L/R';
			if (subStr.length > 44) subStr = subStr.substr(0, 43) + '…';
			row.subTxt.visible = true;
			row.subTxt.text = subStr;

			var pillW = isEq ? 74 : 58;
			var pillBgCol = isEq ? OnlineUiKit.ACCENT_GREEN : getKindBadge(grp.kind).bg;
			var pillLbl = isEq ? 'EQUIPPED' : getKindBadge(grp.kind).label;
			var pillFg = isEq ? 0xFFFFFFFF : getKindBadge(grp.kind).fg;
			var bx:Float = _listX + rowMainW - pillW - 8;
			var bgGfx = getCachedBadgeGfx(pillW, 20, pillBgCol);
			row.badgeBg.visible = true;
			if (Paths.isGraphicValid(bgGfx) && row.badgeBg.graphic != bgGfx)
			{
				row.badgeBg.loadGraphic(bgGfx);
				row.badgeBg.updateHitbox();
			}
			row.badgeBg.x = bx;
			row.badgeTxt.visible = true;
			row.badgeTxt.x = bx;
			row.badgeTxt.fieldWidth = pillW;
			row.badgeTxt.text = pillLbl;
			row.badgeTxt.color = pillFg;

			row.starBtn.visible = row.starBtn.active = hasStar;
			row.starIcon.visible = hasStar;
			if (hasStar)
			{
				row.starBtn.setGameGraphics(isFav ? _starBtnGfxOn : _starBtnGfxOff, isFav ? _starBtnGfxOnHover : _starBtnGfxOffHover, 0xFFFACC15, false);
				var sGfx = getStarGraphic(isFav);
				if (Paths.isGraphicValid(sGfx) && row.starIcon.graphic != sGfx)
				{
					row.starIcon.loadGraphic(sGfx);
					row.starIcon.setGraphicSize(18, 18);
					row.starIcon.updateHitbox();
				}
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
			_poseHoldTimer = (_activeHoldElapsed >= 0.24) ? 0.28 : 0.68;
		}
	}

	function resetPreviewToIdle()
	{
		_poseHeldStack = [];
		_keyHeldState = [false, false, false, false];
		#if mobile
		_swipeHeldDir = -1;
		_swipeMissHeld = false;
		_swipeActive = false;
		#end
		_activePoseDir = -1;
		_activePoseMiss = false;
		_poseHoldTimer = 0;
		_emoteHoldTimer = 0;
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
		var wantSlideOut:Bool = (_navSlideDir != 0 && previewChar != null);
		disposePreviewAssets(false, wantSlideOut);
		_poseHeldStack = [];
		_keyHeldState = [false, false, false, false];
		#if mobile
		_swipeHeldDir = -1;
		_swipeMissHeld = false;
		_swipeActive = false;
		#end
		_activePoseDir = -1;
		_activePoseMiss = false;
		_poseHoldTimer = 0;
		_emoteHoldTimer = 0;
		_danceTimer = 0;
		_prevLastFrameW = -1.0;
		_previewEmotes = [];
		_emotePage = 0;

		updateHeaderAndStatus();
		refreshSingSfxButton();
		refreshSwapsButton();

		if (filteredGroups.length == 0 || selectedIdx < 0 || selectedIdx >= filteredGroups.length)
		{
			setLoaderVisible(false);
			setStaticManVisible(true, false);
			tweenStageColor(FlxColor.WHITE);
			if (_emoteOpen) rebuildEmoteStrip();
			return;
		}
		var grp = filteredGroups[selectedIdx];
		var activeId = getActiveGroupCharId(grp);

		if (activeId.length == 0)
		{
			setLoaderVisible(false);
			setStaticManVisible(true, false);
			tweenStageColor(FlxColor.WHITE);
			if (_emoteOpen) rebuildEmoteStrip();
			return;
		}

		setStaticManVisible(false, false);
		_previewLoading = true;
		if (_outgoingChar == null) setLoaderVisible(true);
		if (_emoteOpen) rebuildEmoteStrip();

		#if sys
		var asPlayerSnap:Bool = _previewAsPlayer;
		var effectiveRoot:String = (grp.cacheRoot != null && grp.cacheRoot.length > 0) ? grp.cacheRoot : (grp.modFolder.length > 0 ? Paths.mods(grp.modFolder) : '');
		var itemSnap = {id: activeId, modFolder: grp.modFolder, kind: grp.kind, cacheRoot: grp.cacheRoot, root: effectiveRoot};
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
		mountPreviewOnMain({id: activeId, modFolder: grp.modFolder, kind: grp.kind, cacheRoot: grp.cacheRoot, root: ''}, null, _previewAsPlayer);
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
		_curPreviewSkinId = (item != null && item.id != null) ? item.id : '';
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
				previewChar.scrollFactor.set(1.0, 1.0);
				previewChar.cameras = [charCam];
				if (useRoot != null && useRoot.length > 0)
					previewChar.onlineSoundRootDir = useRoot;
				previewChar.enableOnlineMirrorOffsets();
				if (previewChar.hasAnimation('spawn'))
					previewChar.playAnim('spawn', true);
				else
					previewChar.dance();

				var floorY = FlxG.height - 148.0;
				var grounded = OnlineCharPreviewUtil.positionGrounded(
					previewChar,
					FlxG.width * 0.5,
					floorY,
					920.0,
					560.0,
					false,
					1.0
				);
				if (grounded.bounds != null && (previewChar.y + grounded.bounds.top) < 80.0)
					previewChar.y += Math.ceil(80.0 - (previewChar.y + grounded.bounds.top));
				_prevScaleK = grounded.heightScale;
				_prevBaseOffX = grounded.baseOffX;
				_prevBaseOffY = grounded.baseOffY;
				var initAnim = previewChar.getAnimationName() != null ? previewChar.getAnimationName() : '';
				_prevIdleRawX = previewChar.getEffectiveAnimOffsetX(initAnim);
				_prevIdleRawY = grounded.idleRawY;
				_prevLastAnim = initAnim;
				_prevLastFrameW = previewChar.getLiveMirrorFrameWidth();
				charGroup.add(previewChar);

				// V-Slice style directional slide-in tween + gentle camera follow kick
				var slideDir:Int = _navSlideDir;
				_navSlideDir = 0;
				if (slideDir != 0)
				{
					var tgtX:Float = previewChar.x;
					var tgtY:Float = previewChar.y;
					var tgtAlpha:Float = previewChar.alpha;
					previewChar.x = tgtX + slideDir * (FlxG.width * 0.78);
					previewChar.y = tgtY;
					previewChar.alpha = 0.0;
					_charSlideTween = FlxTween.tween(previewChar, {x: tgtX, y: tgtY, alpha: tgtAlpha}, 0.34, {
						ease: FlxEase.expoOut,
						onComplete: function(_) { _charSlideTween = null; }
					});
					_camKickX = slideDir * 38.0;
				}

				#if flxanimate
				var lipOv = states.stages.Sserafim.createStandaloneLipOverlay(previewChar, charCam, item.modFolder);
				if (lipOv != null) charGroup.add(lipOv);
				#end

				// Smooth Psych Online stage color tint from character health bar color
				if (previewChar.healthColorArray != null && previewChar.healthColorArray.length >= 3)
				{
					var hca = previewChar.healthColorArray;
					tweenStageColor(FlxColor.fromRGB(hca[0], hca[1], hca[2]));
				}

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
					var iconSc = Math.min(0.46, 48.0 / iconMax);
					previewIcon.autoAdjustOffset = false;
					previewIcon.scale.set(iconSc, iconSc);
					previewIcon.updateHitbox();
					previewIcon.origin.set(previewIcon.frameWidth * 0.5, previewIcon.frameHeight * 0.5);
					previewIcon.offset.set(0.5 * (previewIcon.frameWidth - previewIcon.width), 0.5 * (previewIcon.frameHeight - previewIcon.height));
					previewIcon.scrollFactor.set();
					previewIcon.cameras = [hudCam];
					positionHeaderIcon();
					_headerIconGroup.add(previewIcon);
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
				setStaticManVisible(true, true);
			}
		}
		catch (_:Dynamic)
		{
			previewChar = null;
			setStaticManVisible(true, true);
		}

		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevMod;
		Mods.onlineModCacheRoot = prevCache;
		Mods.onlineStrictCacheOnly = prevStrict;
		backend.VSliceModCompat.onlineForceActive = prevVsForce;

		if (_emoteOpen) rebuildEmoteStrip();
		refreshSingSfxButton();
		refreshSwapsButton();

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
		_singSfxBtn.setText(muted ? 'Voice: OFF' : 'Voice: ON');
		styleStudioGlassBtn(
			_singSfxBtn,
			muted ? 0x3CF59E0B : 0x24FFFFFF,
			muted ? 0x58FBBF24 : 0x3EFFFFFF,
			muted ? 0x80FCD34D : 0x3EFFFFFF,
			muted ? 0xAAFDE68A : 0x6AFFFFFF,
			muted ? 0xFFFDE68A : 0xFFE8EEF7,
			11
		);
	}

	function refreshSwapsButton()
	{
		if (_swapsBtn == null) return;
		var show:Bool = (previewChar != null && !previewChar.missingCharacter);
		_swapsBtn.visible = show;
		_swapsBtn.active = show;
		if (!show) return;
		var allow:Bool = OnlineManager.getAllowCharSwap();
		_swapsBtn.setText(allow
			? backend.Language.getPhrase('studio_swaps_on', 'Swaps: ON')
			: backend.Language.getPhrase('studio_swaps_off', 'Swaps: OFF'));
		styleStudioGlassBtn(
			_swapsBtn,
			allow ? 0x3C2563EB : 0x24FFFFFF,
			allow ? 0x583B82F6 : 0x3EFFFFFF,
			allow ? 0x8060A5FA : 0x3EFFFFFF,
			allow ? 0xAA93C5FD : 0x6AFFFFFF,
			allow ? 0xFFDBEAFE : 0xFFE8EEF7,
			11
		);
	}

	function confirmSelection()
	{
		if (_isConfirming || _isExiting) return;
		if (filteredGroups.length == 0 || selectedIdx < 0 || selectedIdx >= filteredGroups.length) return;
		var chosen = getActiveGroupCharId(filteredGroups[selectedIdx]);
		beginExit(true, chosen);
	}

	function confirmDefaultSkin()
	{
		if (_isConfirming || _isExiting) return;
		beginExit(true, '');
	}

	function openGameBananaSkins()
	{
		if (_isConfirming || _isExiting) return;
		var fromFreeplay = Std.isOfType(FlxG.state, states.FreeplayState);
		_isExiting = true;
		_subAlive = false;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		stopSelectorMusic(0);
		restorePreviousMusic();
		OnlineManager.setPickingSkin(false);
		close();
		MusicBeatState.switchState(new online.states.GameBananaBrowserState(!fromFreeplay, 1, fromFreeplay));
	}

	function beginExit(confirmed:Bool, chosenId:String)
	{
		if (_isExiting) return;
		_isExiting = true;
		_isConfirming = confirmed;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		if (_listOpen) setListOpen(false);
		if (_emoteOpen) setEmoteOpen(false);
		if (stageCam != null) FlxTween.cancelTweensOf(stageCam);
		if (charCam != null) FlxTween.cancelTweensOf(charCam);
		if (hudCam != null) FlxTween.cancelTweensOf(hudCam);
		if (_fadeBlack != null) { FlxTween.cancelTweensOf(_fadeBlack); _fadeBlack.visible = false; }
		if (_charSlideTween != null) { try { _charSlideTween.cancel(); } catch (_:Dynamic) {} _charSlideTween = null; }
		cleanupOutgoingChar();

		if (confirmed)
		{
			_lastEquippedSkinId = chosenId != null ? chosenId : '';
			if (!_customSkinMode) OnlineManager.setSkin(_lastEquippedSkinId);
			if (_statusTxt != null) { _statusTxt.text = 'Selected!'; _statusTxt.alpha = 1.0; }
			stopSelectorMusic(0.32);
			playSelectorSfx('CS_confirm', 0.8);

			if (previewChar != null && previewChar.hasAnimation('hey'))
			{
				previewChar.playAnim('hey', true);
				applyPreviewAnimOffset('hey');
			}
			// Smooth cross-dissolve straight back to underlying state (no black hard cut)
			FlxTween.tween(stageCam, {zoom: stageCam.zoom + 0.04}, 0.32, {ease: FlxEase.quartOut});
			FlxTween.tween(charCam, {zoom: charCam.zoom + 0.06}, 0.32, {ease: FlxEase.quartOut});
			FlxTween.tween(hudCam, {alpha: 0.0}, 0.16, {ease: FlxEase.quadOut});
			FlxTween.tween(stageCam, {alpha: 0.0}, 0.22, {ease: FlxEase.quadInOut, startDelay: 0.10});
			FlxTween.tween(charCam, {alpha: 0.0}, 0.22, {ease: FlxEase.quadInOut, startDelay: 0.10});
			var cb = onPicked;
			var picked = _lastEquippedSkinId;
			_exitTimer = new FlxTimer().start(0.34, function(_)
			{
				if (cb != null) cb(picked);
				closeModalImmediate();
			});
		}
		else
		{
			stopSelectorMusic(0.20);
			// Gentle zoom-in cross-dissolve prevents exposing black edges outside stage
			FlxTween.tween(stageCam, {zoom: stageCam.zoom + 0.04, alpha: 0.0}, 0.21, {ease: FlxEase.quadOut});
			FlxTween.tween(charCam, {zoom: charCam.zoom + 0.03, alpha: 0.0}, 0.21, {ease: FlxEase.quadOut});
			FlxTween.tween(hudCam, {alpha: 0.0}, 0.14, {ease: FlxEase.quadOut});
			_exitTimer = new FlxTimer().start(0.22, function(_)
			{
				closeModalImmediate();
			});
		}
	}

	function closeModalImmediate()
	{
		backend.ui.MiuixUI.consumePointerClick(0.24);
		_subAlive = false;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		OnlineManager.setPickingSkin(false);
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		restorePreviousMusic();
		close();
	}

	function updateHoldPoseInputs(elapsed:Float, mPos:flixel.math.FlxPoint)
	{
		if (_listOpen || _isExiting) return;

		#if mobile
		// Smart directional swipe-to-sing on the center stage (replaces bottom arrow bar; 2 fingers = miss pose)
		var countActiveTouches = function():Int
		{
			var cnt = 0;
			if (FlxG.touches != null && FlxG.touches.list != null)
			{
				for (t in FlxG.touches.list)
					if (t != null && (t.pressed || t.justPressed)) cnt++;
			}
			return cnt;
		};
		if (_emoteOpen)
		{
			if (_swipeHeldDir >= 0) { releasePreviewPoseDir(_swipeHeldDir); _swipeHeldDir = -1; }
			_swipeActive = false;
		}
		else if (FlxG.mouse.justPressed)
		{
			var inStar = (_favStar != null && _favStar.visible
				&& mPos.x >= _favStar.x - 10 && mPos.x <= _favStar.x + _favStar.width + 10
				&& mPos.y >= _favStar.y - 10 && mPos.y <= _favStar.y + _favStar.height + 10);
			var inSafeStage = !inStar
				&& mPos.x >= 168 && mPos.x <= FlxG.width - 168
				&& mPos.y >= 84 && mPos.y <= FlxG.height - 104;
			if (inSafeStage)
			{
				_swipeActive = true;
				_swipePivotX = mPos.x;
				_swipePivotY = mPos.y;
				_swipeHeldDir = -1;
				_swipeMissHeld = false;
			}
		}
		else if (_swipeActive)
		{
			if (!FlxG.mouse.pressed)
			{
				if (_swipeHeldDir >= 0)
					releasePreviewPoseDir(_swipeHeldDir);
				_swipeHeldDir = -1;
				_swipeMissHeld = false;
				_swipeActive = false;
			}
			else
			{
				var dx:Float = mPos.x - _swipePivotX;
				var dy:Float = mPos.y - _swipePivotY;
				var distSq:Float = dx * dx + dy * dy;
				var threshold:Float = (_swipeHeldDir < 0) ? 26.0 : 38.0;
				var wantMiss:Bool = countActiveTouches() >= 2;
				if (distSq >= threshold * threshold)
				{
					var nextDir:Int = (Math.abs(dx) >= Math.abs(dy))
						? (dx < 0 ? 0 : 3)
						: (dy < 0 ? 2 : 1);
					if (nextDir != _swipeHeldDir || wantMiss != _swipeMissHeld)
					{
						var prevDir:Int = _swipeHeldDir;
						_swipeHeldDir = nextDir;
						_swipeMissHeld = wantMiss;
						pressPreviewPoseDir(nextDir, wantMiss);
						if (prevDir >= 0 && prevDir != nextDir)
							releasePreviewPoseDir(prevDir);
					}
					// Pull pivot softly behind the finger so continuous directional sweeps stay crisp
					_swipePivotX = mPos.x - dx * 0.35;
					_swipePivotY = mPos.y - dy * 0.35;
				}
				else if (_swipeHeldDir >= 0 && wantMiss && !_swipeMissHeld)
				{
					_swipeMissHeld = true;
					pressPreviewPoseDir(_swipeHeldDir, true);
				}
			}
		}
		#end

		// Follow the user's real note keybinds (Psych Online style) so DFJK/custom layouts never collide with hardcoded WASD.
		if (PsychUIInputText.focusOn == null && FlxG.keys.pressed.SHIFT)
		{
			var wantDown:Array<Bool> = [
				controls.NOTE_LEFT || (FlxG.keys.pressed.LEFT && !isKeyBoundToNote(FlxKey.LEFT, 0)),
				controls.NOTE_DOWN || (FlxG.keys.pressed.DOWN && !isKeyBoundToNote(FlxKey.DOWN, 1)),
				controls.NOTE_UP || (FlxG.keys.pressed.UP && !isKeyBoundToNote(FlxKey.UP, 2)),
				controls.NOTE_RIGHT || (FlxG.keys.pressed.RIGHT && !isKeyBoundToNote(FlxKey.RIGHT, 3))
			];
			for (d in 0...4)
			{
				if (wantDown[d] && !_keyHeldState[d])
				{
					_keyHeldState[d] = true;
					pressPreviewPoseDir(d, false);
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

	override function beatHit()
	{
		super.beatHit();
		if (_staticMan != null && _staticMan.visible)
			_staticMan.animation.play('idle', true);
		#if flxanimate
		if (_stageSpeakers != null)
			_stageSpeakers.anim.play('beat', true);
		#end
		if (_isExiting) return;
		if (previewChar != null && _poseHeldStack.length == 0 && _emoteHoldTimer <= 0 && _poseHoldTimer <= 0)
		{
			if (previewChar.isAnimationFinished() || previewChar.getAnimationName() == 'idle' || previewChar.getAnimationName() == 'danceLeft' || previewChar.getAnimationName() == 'danceRight')
			{
				previewChar.dance();
				applyPreviewAnimOffset(previewChar.getAnimationName());
			}
		}
	}

	override function update(elapsed:Float)
	{
		if (!backend.ui.GamepadUiCursor.isActive() && (FlxG.mouse.justMoved || FlxG.mouse.justPressed))
			FlxG.mouse.visible = true;
		super.update(elapsed);

		// Sync conductor clock to selector music for real 90 BPM speaker/character bounce
		var activeMus = (_selLoopMusic != null && _selLoopMusic.playing) ? _selLoopMusic : ((_selIntroMusic != null && _selIntroMusic.playing) ? _selIntroMusic : null);
		if (activeMus != null)
			Conductor.songPosition = activeMus.time;

		// Arrow spring return
		if (_arrowLeft != null) _arrowLeft.x = FlxMath.lerp(_arrowLeft.x, _alBaseX, Math.min(1.0, elapsed * 12));
		if (_arrowRight != null) _arrowRight.x = FlxMath.lerp(_arrowRight.x, _arBaseX, Math.min(1.0, elapsed * 12));

		// Subtle camera follow pan on singing poses + V-Slice character swap kick
		var tgtCamX:Float = FlxG.width * 0.5;
		var tgtCamY:Float = FlxG.height * 0.5;
		if (_isExiting)
		{
			tgtCamY += ClientPrefs.data.lowQuality ? 180 : 420;
		}
		else
		{
			if (Math.abs(_camKickX) > 0.2)
			{
				tgtCamX += _camKickX;
				_camKickX = FlxMath.lerp(_camKickX, 0.0, Math.min(1.0, elapsed * 12.0));
			}
			else
			{
				_camKickX = 0.0;
			}
			if (previewChar != null && previewChar.getAnimationName() != null)
			{
				switch (previewChar.getAnimationName())
				{
					case 'singLEFT': tgtCamX -= 22;
					case 'singRIGHT': tgtCamX += 22;
					case 'singUP': tgtCamY -= 20;
					case 'singDOWN': tgtCamY += 20;
					default:
				}
			}
		}
		if (camFollow != null) camFollow.setPosition(tgtCamX, tgtCamY);

		if (_isExiting) return;

		if (_pendingPreviewRefresh)
		{
			_previewDebounceTimer -= elapsed;
			if (_previewDebounceTimer <= 0)
			{
				_pendingPreviewRefresh = false;
				refreshPreview();
			}
		}

		var mPos = FlxG.mouse.getScreenPosition(hudCam);
		updateHoldPoseInputs(elapsed, mPos);

		if (previewChar != null)
		{
			if (_poseHeldStack.length > 0)
			{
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
				_poseHoldTimer -= elapsed;
				if (_poseHoldTimer <= 0)
				{
					previewChar.color = FlxColor.WHITE;
					previewChar.dance();
					applyPreviewAnimOffset(previewChar.getAnimationName());
				}
			}

			var liveAnim = previewChar.getAnimationName();
			var liveFW:Float = previewChar.isOnlineHorizontallyMirrored() ? previewChar.getLiveMirrorFrameWidth() : 0.0;
			if (liveAnim != null && (liveAnim != _prevLastAnim || (liveFW > 1.0 && Math.abs(liveFW - _prevLastFrameW) > 0.5)))
				applyPreviewAnimOffset(liveAnim);
		}

		if (_listOpen)
		{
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
					playSelectorSfx('scrollMenu', 0.3);
				}
			}

			var scrollWheel:Int = MiuixUI.getPointerWheel();
			if (scrollWheel != 0)
			{
				var stepMult:Int = FlxG.keys.pressed.SHIFT ? 15 : 3;
				scrollBy(scrollWheel > 0 ? -stepMult : stepMult);
			}

			var inBarX = (mPos.x >= _scrollTrackX - 10 && mPos.x <= _scrollTrackX + 18);
			var inBarY = (mPos.y >= _scrollTrackY - 6 && mPos.y <= _scrollTrackY + _scrollTrackH + 6);
			if (FlxG.mouse.justPressed && inBarX && inBarY && filteredGroups.length > VISIBLE_ROWS)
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
				if (FlxG.keys.justPressed.PAGEUP) scrollBy(-20);
				else if (FlxG.keys.justPressed.PAGEDOWN) scrollBy(20);
				else if (FlxG.keys.justPressed.HOME) scrollToIndex(0);
				else if (FlxG.keys.justPressed.END) scrollToIndex(filteredGroups.length);
				else if (FlxG.keys.justPressed.UP && filteredGroups.length > 0)
					stepCharacter(-1, true);
				else if (FlxG.keys.justPressed.DOWN && filteredGroups.length > 0)
					stepCharacter(1, true);
				else if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.CONTROL)
					setListOpen(false);
				else if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
					setListOpen(false);
			}
			else if (FlxG.keys.justPressed.ESCAPE)
			{
				PsychUIInputText.focusOn = null;
			}
			mPos.put();
			return;
		}

		// Clickable big golden title star (favorite toggle)
		if (FlxG.mouse.justPressed && _favStar != null && _favStar.visible)
		{
			if (mPos.x >= _favStar.x - 10 && mPos.x <= _favStar.x + _favStar.width + 10
				&& mPos.y >= _favStar.y - 10 && mPos.y <= _favStar.y + _favStar.height + 10)
			{
				if (filteredGroups.length > 0 && selectedIdx >= 0 && selectedIdx < filteredGroups.length)
					toggleFavoriteGroup(filteredGroups[selectedIdx], true);
				mPos.put();
				return;
			}
		}

		// Clickable / tappable left & right arrows on the stage!
		if (FlxG.mouse.justPressed && filteredGroups.length > 1)
		{
			if (_arrowLeft != null && mPos.x >= _alBaseX - 30 && mPos.x <= _alBaseX + _arrowLeft.width + 24
				&& mPos.y >= _arrowLeft.y - 40 && mPos.y <= _arrowLeft.y + _arrowLeft.height + 40)
			{
				stepCharacter(-1, true);
				mPos.put();
				return;
			}
			if (_arrowRight != null && mPos.x >= _arBaseX - 24 && mPos.x <= _arBaseX + _arrowRight.width + 30
				&& mPos.y >= _arrowRight.y - 40 && mPos.y <= _arrowRight.y + _arrowRight.height + 40)
			{
				stepCharacter(1, true);
				mPos.put();
				return;
			}
		}

		// Mouse wheel browses characters on stage
		var wheel = MiuixUI.getPointerWheel();
		if (wheel != 0 && filteredGroups.length > 1)
			stepCharacter(wheel > 0 ? -1 : 1, true);

		if (PsychUIInputText.focusOn == null)
		{
			if (!FlxG.keys.pressed.SHIFT)
			{
				if (controls.UI_LEFT_P)
					stepCharacter(-1, true);
				else if (controls.UI_RIGHT_P)
					stepCharacter(1, true);

				if (controls.UI_LEFT)
				{
					_leftHoldTime += elapsed;
					if (_leftHoldTime > 0.45)
					{
						_stepRepeatAccum += elapsed;
						if (_stepRepeatAccum >= 0.14) { _stepRepeatAccum = 0; stepCharacter(-1, true); }
					}
				}
				else _leftHoldTime = 0;

				if (controls.UI_RIGHT)
				{
					_rightHoldTime += elapsed;
					if (_rightHoldTime > 0.45)
					{
						_stepRepeatAccum += elapsed;
						if (_stepRepeatAccum >= 0.14) { _stepRepeatAccum = 0; stepCharacter(1, true); }
					}
				}
				else _rightHoldTime = 0;

				if (_leftHoldTime == 0 && _rightHoldTime == 0) _stepRepeatAccum = 0;
			}

			if (FlxG.keys.justPressed.TAB)
				toggleSideFlip();
			else if (FlxG.keys.justPressed.CONTROL)
				setListOpen(true, false);
			else if (FlxG.keys.justPressed.F && !FlxG.keys.pressed.CONTROL && !FlxG.keys.pressed.SHIFT)
			{
				if (filteredGroups.length > 0 && selectedIdx >= 0 && selectedIdx < filteredGroups.length)
					toggleFavoriteGroup(filteredGroups[selectedIdx], true);
			}
			else if (FlxG.keys.justPressed.F2)
				openGameBananaSkins();
			else if (!FlxG.keys.pressed.SHIFT && controls.ACCEPT)
				confirmSelection();
			else if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				if (_emoteOpen)
					setEmoteOpen(false);
				else
				{
					playSelectorSfx('cancelMenu', 0.55);
					beginExit(false, null);
				}
			}
		}
		mPos.put();
	}

	function evictSelectorAssets()
	{
		var imgMatches = ['charselect/', 'randomchill'];
		var sndMatches = ['stayfunky', 'cs_select', 'cs_confirm', 'fav', 'unfav', 'static loop'];
		try
		{
			var imgKeys:Array<String> = [for (k in Paths.currentTrackedAssets.keys()) k];
			for (k in imgKeys)
			{
				var kl = k.toLowerCase();
				var hit = false;
				for (pat in imgMatches) if (kl.indexOf(pat) >= 0) { hit = true; break; }
				if (!hit || Paths.dumpExclusions.contains(k)) continue;
				var g = Paths.currentTrackedAssets.get(k);
				Paths.currentTrackedAssets.remove(k);
				Paths.localTrackedAssets.remove(k);
				try { openfl.utils.Assets.cache.removeBitmapData(k); } catch (_:Dynamic) {}
				if (g != null) try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		try
		{
			var sndKeys:Array<String> = [for (k in Paths.currentTrackedSounds.keys()) k];
			for (k in sndKeys)
			{
				var kl = k.toLowerCase();
				var hit = false;
				for (pat in sndMatches)
				{
					if (kl.endsWith('/$pat.ogg') || kl.endsWith('/$pat.mp3') || kl.indexOf('stayfunky') >= 0 || kl.indexOf('static loop') >= 0 || kl.indexOf('cs_select') >= 0 || kl.indexOf('cs_confirm') >= 0)
					{
						hit = true;
						break;
					}
				}
				if (!hit || Paths.dumpExclusions.contains(k)) continue;
				var s = Paths.currentTrackedSounds.get(k);
				Paths.currentTrackedSounds.remove(k);
				Paths.localTrackedAssets.remove(k);
				if (s != null)
				{
					try
					{
						@:privateAccess if (s.__buffer != null)
						{
							Paths.disposeAudioBuffer(s.__buffer);
							s.__buffer = null;
						}
					}
					catch (_:Dynamic) {}
					try { s.close(); } catch (_:Dynamic) {}
				}
				try { openfl.utils.Assets.cache.removeSound(k); } catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
	}

	override function destroy()
	{
		_subAlive = false;
		_previewLoadToken++;
		PsychUIInputText.focusOn = null;
		if (_exitTimer != null) { try { _exitTimer.cancel(); } catch (_:Dynamic) {} _exitTimer = null; }
		for (t in _navTimers) if (t != null) try { t.cancel(); } catch (_:Dynamic) {}
		_navTimers = [];
		for (tw in _colorTweens) if (tw != null) try { tw.cancel(); } catch (_:Dynamic) {}
		_colorTweens = [];

		destroySelectorAudio();
		disposePreviewAssets(true);
		clearGroupDestroy(_rowsGroup);
		_rowPool = [];
		for (g in _cachedBadgeGfx)
		{
			if (g != null) { g.persist = false; try { Paths.destroyGraphic(g); } catch (_:Dynamic) {} }
		}
		_cachedBadgeGfx.clear();
		for (g in [_rowGfxIdle, _rowGfxHover, _rowGfxSel, _rowGfxSelHover, _starBtnGfxOff, _starBtnGfxOffHover, _starBtnGfxOn, _starBtnGfxOnHover])
		{
			if (g != null) OnlineUiKit.removeCachedGraphic(g);
		}
		_rowGfxIdle = _rowGfxHover = _rowGfxSel = _rowGfxSelHover = _starBtnGfxOff = _starBtnGfxOffHover = _starBtnGfxOn = _starBtnGfxOnHover = null;
		clearGroupDestroy(_emoteStripGroup);
		clearGroupDestroy(_emotePopupGroup);
		clearGroupDestroy(_listOverlayGroup);
		clearGroupDestroy(_metaGroup);
		clearGroupDestroy(_stageGroup);
		_stageTintObjects = [];
		#if flxanimate
		_stageCrowd = null;
		_stageSpeakers = null;
		_stageGf = null;
		#end
		super.destroy();
		evictSelectorAssets();
		#if cpp
		try { cpp.vm.Gc.run(true); } catch (_:Dynamic) {}
		#end

		for (cam in [fadeCam, hudCam, charCam, stageCam])
		{
			if (cam != null)
			{
				if (FlxG.cameras.list.contains(cam))
					FlxG.cameras.remove(cam, true);
				else
					cam.destroy();
			}
		}
		fadeCam = null;
		hudCam = null;
		charCam = null;
		stageCam = null;
	}
}
