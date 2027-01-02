package states;

import backend.WeekData;
import backend.Highscore;
import backend.Song;
import backend.SongDifficultyAnalyzer;
import backend.ui.PsychUIInputText;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import openfl.display.Shape;

import objects.HealthIcon;
import objects.MusicPlayer;

import options.GameplayChangersSubstate;
import substates.ResetScoreSubState;

import flixel.math.FlxMath;
import flixel.util.FlxDestroyUtil;

import openfl.utils.Assets;
import openfl.media.Sound;
import lime.media.AudioBuffer;
import sys.thread.Thread;
import sys.thread.Mutex;

import haxe.Json;

typedef FreeplayRowSlot =
{
	var songText:Alphabet;
	var icon:HealthIcon;
	var baseScale:Float;
	var boundSong:SongMetadata;
	var boundFilteredIdx:Int;
	var lastUsedTick:Int;
	var iconChar:String;
	var iconAnimScaleX:Float;
	var iconAnimScaleY:Float;
	var iconAnimAngle:Float;
	var iconAnimOffsetY:Float;
	var iconAnimAlpha:Float;
	var iconSwapTween:FlxTween;
	var iconDeferred:Bool;
	var iconLoadingKey:String;
	var rankBadge:FlxSprite;
	var rankBadgeKey:String;
	var favHeart:FlxSprite;
}

class FreeplayState extends MusicBeatState
{
	var songs:Array<SongMetadata> = [];
	public static var currentCategory:String = null;
	public static var currentModFilter:String = null;
	public static var favoritesOnly:Bool = false;
	public static inline final MODS_ROOT_FILTER:String = '__MODS_ROOT__';
	public static var preloadAllOnCreate:Bool = false;
	public static var clearedForFreeplay:Bool = false;
	public static var skipHeavyCleanupOnExit:Bool = false;
	public static var onlineSelectMode:Bool = false;
	public static var modchartSelectMode:Bool = false;
	public static var pendingHubReplay:{song:String, difficulty:String, chartHash:String, replay:Dynamic, ?modUrl:String, ?scoreObj:Dynamic} = null;

	static inline function isPickerSelectMode():Bool
	{
		return onlineSelectMode || modchartSelectMode;
	}

	static function returnToModchartEditorFromPicker()
	{
		modchartSelectMode = false;
		var ctx = states.editors.ModchartEditorState.pendingPickerReturnCtx;
		states.editors.ModchartEditorState.pendingPickerReturnCtx = null;
		MusicBeatState.switchState(new states.editors.ModchartEditorState(ctx));
	}

	public static var activePreviewSong:{
		songName:String,
		folder:String,
		difficultyIndex:Int,
		difficultyList:Array<String>,
		weekIndex:Int,
		soundObj:Sound
	} = null;

	public static function clearActivePreviewSong()
	{
		activePreviewSong = null;
	}

	public static function hasActivePreviewSong():Bool
	{
		if (activePreviewSong == null || FlxG.sound.music == null || !FlxG.sound.music.playing)
			return false;
		@:privateAccess
		return (activePreviewSong.soundObj != null && FlxG.sound.music._sound == activePreviewSong.soundObj);
	}

	public static function loadActivePreviewForChartEditor(?chosenModDir:String = null):Bool
	{
		if (!hasActivePreviewSong())
			return false;

		var p = activePreviewSong;
		activePreviewSong = null;

		var targetMod:String = (chosenModDir != null) ? chosenModDir : Mods.currentModDirectory;
		var prevMod:String = Mods.currentModDirectory;
		try
		{
			Mods.currentModDirectory = (p.folder != null) ? p.folder : '';
			if (p.difficultyList != null && p.difficultyList.length > 0)
				Difficulty.list = p.difficultyList.copy();
			else
				Difficulty.resetList();
			PlayState.storyWeek = p.weekIndex;
			PlayState.storyDifficulty = Std.int(Math.max(0, Math.min(p.difficultyIndex, Difficulty.list.length - 1)));
			PlayState.isStoryMode = false;

			var songLowercase = Paths.formatToSongPath(p.songName);
			var poop:String = Highscore.formatSong(songLowercase, PlayState.storyDifficulty);
			Song.loadFromJson(poop, songLowercase);
			PlayState.chartingMode = true;
			states.editors.ChartingState.audioFallbackMod = (p.folder != null) ? p.folder : '';
			Mods.currentModDirectory = targetMod;
			return true;
		}
		catch (e:Dynamic)
		{
			trace('[FreeplayState] Failed loading preview song for Chart Editor: $e');
			Mods.currentModDirectory = prevMod;
			return false;
		}
	}

	public static inline function matchesModFilter(leWeek:backend.WeekData, modFilter:String):Bool
	{
		if (leWeek == null)
			return false;
		if (modFilter == null)
			return true;
		if (modFilter == MODS_ROOT_FILTER)
			return leWeek.folder == '' && leWeek.isModsRoot;
		if (modFilter == '')
			return leWeek.folder == '' && !leWeek.isModsRoot;
		return leWeek.folder == modFilter;
	}

	var allSongs:Array<SongMetadata> = [];
	var _rowPool:Array<FreeplayRowSlot> = [];
	var _visibleSlots:Array<FreeplayRowSlot> = [];
	var _iconNameCache:Map<String, String> = new Map();
	var _diffIconCache:Map<String, String> = new Map();
	var _diffIconPending:Map<String, Bool> = new Map();
	var _scrollMenuSound:Sound = null;
	var _lastScrollSfxStamp:Float = 0.0;
	var _selectionSettled:Bool = true;
	var _selectionSettleTimer:Float = 0.0;
	#if sys
	var _diffIconQueue:Array<{cacheKey:String, diskChart:String, diskMeta:String, modDirSnap:String, songNameSnap:String, fallbackChar:String, diffIdxSnap:Int}> = [];
	var _diffIconWorkerActive:Bool = false;
	var _asyncIconMutex:Mutex = new Mutex();
	var _asyncIconQueue:Array<{cacheKey:String, folder:String, iconChar:String}> = [];
	var _asyncIconPending:Map<String, Bool> = new Map();
	var _asyncIconReady:Array<{cacheKey:String, folder:String, iconChar:String, resolvedName:String, isModOverride:Bool, bytes:haxe.io.Bytes}> = [];
	var _asyncIconWorkerRunning:Bool = false;
	#end
	var _rowTick:Int = 0;
	static inline final MAX_ROW_POOL:Int = 14;
	var _lastFreeplayCompactTime:Float = 0.0;

	var topBarBlur:FlxSprite;
	var topBarBG:FlxSprite;
	var topBarLine:FlxSprite;
	var classicJumpTopTxt:FlxText;
	var classicJumpBotTxt:FlxText;
	var searchBG:FlxSprite;
	var _searchBoxW:Int = 340;
	var _searchFocusedVisual:Bool = false;
	var searchIconSpr:FlxSprite;
	var searchInput:PsychUIInputText;
	var searchPlaceholder:FlxText;
	var searchClearBtn:FlxText;
	var noSearchResultsText:FlxText;

	static inline final SCORE_CARD_W:Int = 384;
	static inline final SCORE_CARD_MARGIN:Int = 10;
	var scoreLabelText:FlxText;
	var scoreAccText:FlxText;
	var scoreDivider:FlxSprite;
	var scoreFooterDivider:FlxSprite;
	var _scoreCardMode:Int = -1; // 0 = normal, 1 = voice, 2 = random
	var starIconSpr:FlxSprite;
	var starText:FlxText;
	var starTierText:FlxText;
	var rankGroup:FlxTypedGroup<FlxSprite>;
	var rankCardPill:FlxSprite;
	var rankCardGlow:FlxSprite;
	var rankCardSpr:FlxSprite;
	var _rankCardDisplayedKey:String = null;
	var _rankCardPillRank:String = null;
	var _rankRevealTween:FlxTween = null;
	var _rankBadgeAtlas:flixel.graphics.frames.FlxAtlasFrames = null;
	var sortBtnBGs:Array<FlxSprite> = [];
	var sortBtnTexts:Array<FlxText> = [];
	var sortBtnWidths:Array<Int> = [];
	var sortBtnStarSpr:FlxSprite;
	var classicJumpTopBG:FlxSprite;
	var classicJumpBotBG:FlxSprite;
	var _randomEntry:SongMetadata = null;
	var _lastRandomPicked:SongMetadata = null;
	var _iconTrimCounter:Int = 0;

	var sortMode:String = 'Mod List';
	var sortDesc:Bool = true;
	var _searchQuery:String = '';
	var _lastAnalyzerRev:Int = -1;
	var _diffSortRefreshTimer:Float = 0;
	var _diffBatchQueued:Bool = false;
	var _lastClassicStarKey:String = '';
	var _lastClassicStarRev:Int = -1;
	var _lastClassicSortKey:String = '';
	var _lastDispScore:Int = -1;
	var _lastDispRatingCenti:Int = -1;
	var _lastDispRandom:Null<Bool> = null;
	final _sortModes:Array<String> = ['Mod List', 'Difficulty', 'A-Z'];

	var hudCam:FlxCamera;
	var _bgBaseScaleX:Float = 1.0;
	var _bgBaseScaleY:Float = 1.0;
	var _lastBgZoom:Float = 1.0;

	var _cardBlurBackdrop:openfl.display.BitmapData = null;
	var _cardBlurGfxs:Array<FlxGraphic> = [];
	var _scoreBlurCache:Map<Int, FlxGraphic> = new Map();
	var _scoreGlassCache:Map<Int, FlxGraphic> = new Map();
	var _favBlurCache:Map<Int, FlxGraphic> = new Map();
	var _charBlurCache:Map<Int, FlxGraphic> = new Map();
	var _lastCardBlurTint:Int = -1;
	var _favWellIdleGfx:FlxGraphic = null;
	var _favWellActiveGfx:FlxGraphic = null;
	var _favCardIdleGfx:FlxGraphic = null;
	var _favCardActiveGfx:FlxGraphic = null;
	var _charWellGfx:FlxGraphic = null;
	var _charCardIdleGfx:FlxGraphic = null;
	var _charCardHoverGfx:FlxGraphic = null;
	var scoreCardBlur:FlxSprite;
	var favCardBlur:FlxSprite;
	var charCardBlur:FlxSprite;

	var charCardBG:FlxSprite;
	var charCardAccent:FlxSprite;
	var charCardIcon:HealthIcon;
	var charCardTitle:FlxText;
	var charCardValue:FlxText;
	var charKeyPillBG:FlxSprite;
	var charKeyPillText:FlxText;
	var _charCardHover:Bool = false;
	var _lastCharCardSkin:String = '__UNINIT__';
	var _lastCharCardY:Float = -99999;
	var _refreshingCharCard:Bool = false;

	// Favorites UI (Concept B: compact glass card + top-bar filter pill + centered row hearts)
	var favGroup:FlxTypedGroup<FlxSprite>;
	var favFilterBG:FlxSprite;
	var favFilterHeart:FlxSprite;
	var favFilterText:FlxText;
	var _lastFavFilterSig:String = '';
	var favCardBG:FlxSprite;
	var favCardAccent:FlxSprite;
	var favCardHeart:FlxSprite;
	var favCardTitle:FlxText;
	var favCardValue:FlxText;
	var favKeyPillBG:FlxSprite;
	var favKeyPillText:FlxText;
	var _lastFavCardY:Float = -99999;
	var _lastFavCardState:Int = -1; // -1=uninit, 0=not fav, 1=fav
	var _favPopTween:FlxTween = null;

	// V-Slice tilted Freeplay album art (matches official Funkin albumRoll)
	var albumArtSpr:FlxSprite;
	var albumTitleSpr:FlxSprite;
	var _albumCurrentKey:String = '';
	var _albumArtOwnedGfx:FlxGraphic = null;
	var _albumTitleOwnedGfx:FlxGraphic = null;
	var _albumTitleOffX:Float = 0.0;
	var _albumTitleOffY:Float = 0.0;
	var _albumHasArt:Bool = false;
	var _albumPopTween:FlxTween = null;
	var _albumBaseScale:Float = 1.0;
	var _albumTitleBaseScale:Float = 1.0;

	static var _gfxCache:Map<String, FlxGraphic> = new Map();

	public static function clearStaticGfxCache()
	{
		for (k in [for (key in _gfxCache.keys()) key])
		{
			var g:FlxGraphic = _gfxCache.get(k);
			if (g == null || g.isDestroyed)
			{
				_gfxCache.remove(k);
			}
			else if (g.useCount <= 0)
			{
				_gfxCache.remove(k);
				Paths.destroyGraphic(g);
			}
		}
	}

	@:access(flixel.graphics.FlxGraphic)
	static function persistentGfx(key:String, build:Void->BitmapData):FlxGraphic
	{
		var g:FlxGraphic = _gfxCache.get(key);
		if (g != null && Paths.isGraphicValid(g))
			return g;
		var bmp:BitmapData = build();
		g = new FlxGraphic('uli_fp_' + key, bmp, true);
		g.persist = true;
		g.destroyOnNoUse = false;
		_gfxCache.set(key, g);
		return g;
	}

	public static function starGfx(size:Int, color:Int):FlxGraphic
		return persistentGfx('s$size,$color', () -> makeStarBitmap(size, color));

	public static function searchGfx(size:Int, color:Int):FlxGraphic
		return persistentGfx('q$size,$color', () -> makeSearchIconBitmap(size, color));

	public static function heartGfx(size:Int, filled:Bool, outlined:Bool = true):FlxGraphic
		return persistentGfx('h$size,${filled ? 1 : 0},${outlined ? 1 : 0}', () -> makeHeartBitmap(size, filled, outlined));

	public static function makeHeartBitmap(size:Int, filled:Bool, outlined:Bool = true):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = size * 0.5;
		var cy = size * 0.52;
		var s = size * 0.36;

		inline function traceHeartPath(ox:Float, oy:Float, sc:Float)
		{
			// Plump, rounded V-Slice-inspired heart proportions (wider lobes, soft tip)
			g.moveTo(ox, oy + sc * 0.96);
			g.cubicCurveTo(ox - sc * 0.92, oy + sc * 0.38, ox - sc * 1.18, oy - sc * 0.24, ox - sc * 0.98, oy - sc * 0.68);
			g.cubicCurveTo(ox - sc * 0.80, oy - sc * 1.06, ox - sc * 0.24, oy - sc * 1.06, ox, oy - sc * 0.56);
			g.cubicCurveTo(ox + sc * 0.24, oy - sc * 1.06, ox + sc * 0.80, oy - sc * 1.06, ox + sc * 0.98, oy - sc * 0.68);
			g.cubicCurveTo(ox + sc * 1.18, oy - sc * 0.24, ox + sc * 0.92, oy + sc * 0.38, ox, oy + sc * 0.96);
		}

		if (filled)
		{
			if (outlined)
			{
				var strokeW = Math.max(2.6, size * 0.13);
				g.lineStyle(strokeW, 0x160711, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
			}
			var mat = new openfl.geom.Matrix();
			mat.createGradientBox(size, size, Math.PI * 0.5, 0, 0);
			g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFF5D8F, 0xE11D48], [1.0, 1.0], [20, 235], mat);
			traceHeartPath(cx, cy, s);
			g.endFill();

			g.lineStyle();
			g.beginFill(0xFFF1F5, 0.72);
			g.drawEllipse(cx - s * 0.68, cy - s * 0.72, s * 0.44, s * 0.26);
			g.endFill();
		}
		else
		{
			var strokeW = Math.max(2.0, size * 0.10);
			g.lineStyle(strokeW, 0xFDA4AF, 0.88, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
			g.beginFill(0xF43F5E, 0.12);
			traceHeartPath(cx, cy, s * 0.94);
			g.endFill();
		}

		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	public static function randomIconGfx():FlxGraphic
		return persistentGfx('rnd_icon_v1', () -> makeRandomIconBitmap());

	public static function makeRandomIconBitmap():BitmapData
	{
		var bmp = new BitmapData(300, 150, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;

		inline function drawFrame(ox:Float, bgCol:Int, qCol:Int, tilt:Float)
		{
			var cx = ox + 75.0;
			var cy = 75.0;
			// Cartoon rounded badge with bold ink outline
			g.beginFill(0x000000, 1.0);
			g.drawCircle(cx, cy + 4, 52);
			g.endFill();
			g.beginFill(bgCol & 0xFFFFFF, 1.0);
			g.lineStyle(7.0, 0x090C14, 1.0);
			g.drawCircle(cx, cy, 48);
			g.endFill();
			// Glossy upper highlight arc
			g.lineStyle();
			g.beginFill(0xFFFFFF, 0.24);
			g.drawEllipse(cx - 32, cy - 38, 64, 24);
			g.endFill();

			// vector '?' question mark (drawn with rounded strokes: black outline + bright fill)
			inline function drawQ(dx:Float, dy:Float, col:Int, thick:Float)
			{
				g.lineStyle(thick, col & 0xFFFFFF, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(cx - 14 + dx + tilt, cy - 16 + dy);
				g.curveTo(cx - 14 + dx + tilt, cy - 32 + dy, cx + 1 + dx + tilt, cy - 32 + dy);
				g.curveTo(cx + 18 + dx + tilt, cy - 32 + dy, cx + 18 + dx + tilt, cy - 16 + dy);
				g.curveTo(cx + 18 + dx + tilt, cy - 5 + dy, cx + 2 + dx, cy + 1 + dy);
				g.lineTo(cx + 1 + dx, cy + 11 + dy);
				g.lineStyle();
				g.beginFill(col & 0xFFFFFF, 1.0);
				g.drawCircle(cx + 1 + dx, cy + 27 + dy, thick * 0.56);
				g.endFill();
			}
			drawQ(0, 2, 0x090C14, 15.0);
			drawQ(0, 0, qCol, 8.5);
		}

		drawFrame(0, 0xFF7C3AED, 0xFFFFE048, 0.0);
		drawFrame(150, 0xFF0EA5E9, 0xFFFFFFFF, 3.0);
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	public static inline function setGfx(spr:FlxSprite, g:FlxGraphic)
	{
		if (spr != null && g != null && spr.graphic != g)
			spr.loadGraphic(g);
	}

	public static function makeStarBitmap(size:Int, color:Int):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		var cx = size * 0.5;
		var cy = size * 0.52;
		var rOuter = size * 0.46;
		var rInner = rOuter * 0.44;
		sh.graphics.beginFill(color & 0xFFFFFF, ((color >>> 24) & 0xFF) / 255.0);
		for (i in 0...10)
		{
			var ang = (-90 + i * 36) * Math.PI / 180.0;
			var r:Float = (i % 2 == 0) ? rOuter : rInner;
			var px:Float = cx + Math.cos(ang) * r;
			var py:Float = cy + Math.sin(ang) * r;
			if (i == 0) sh.graphics.moveTo(px, py);
			else sh.graphics.lineTo(px, py);
		}
		sh.graphics.endFill();
		bmp.draw(sh);
		return bmp;
	}

	public static function makeSearchIconBitmap(size:Int, color:Int):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		var rgb:Int = color & 0xFFFFFF;
		var a = ((color >>> 24) & 0xFF) / 255.0;
		var r = size * 0.27;
		var cx = size * 0.40;
		var cy = size * 0.40;
		sh.graphics.lineStyle(2.2, rgb, a);
		sh.graphics.drawCircle(cx, cy, r);
		sh.graphics.moveTo(cx + r * 0.72, cy + r * 0.72);
		sh.graphics.lineTo(size * 0.84, size * 0.84);
		bmp.draw(sh);
		return bmp;
	}

	var selector:FlxText;
	private static var curSelected:Int = 0;
	private static var lastSongName:String = null;
	private static var lastSongFolder:String = null;
	var lerpSelected:Float = 0;

	var previewTimer:Float = 0;
	var previewPending:Bool = false;
	var previewLoadId:Int = 0;
	var _replayPreviewCard:online.competitive.FreeplayReplayCard = null;
	var _gainToast:online.competitive.FreeplayGainToast = null;
	var _rankPopupShown:Bool = false;
	var _replayLookupGen:Int = 0;
	var _verifiedModChecks:Map<String, Bool> = new Map<String, Bool>();
	var _replayDebounceTimer:Float = -1;
	var _pendingReplayMeta:{folder:String, songName:String, diff:Int, diffFile:String} = null;
	var _activeChartHash:String = '';
	var _activeSongTitle:String = '';
	var _previewMutex:Mutex = new Mutex();
	var _previewDecodeActive:Bool = false;
	var _pendingBuffer:AudioBuffer = null;
	var _pendingBufferPath:String = null;
	var _pendingBufferId:Int = -1;
	var _retiredBuffers:Array<AudioBuffer> = [];
	var _stateAlive:Bool = true;
	var _previewSounds:Map<String, {sound:Sound, expireAt:Float}> = new Map();
	var _currentPreviewPath:String = null;
	var _targetPreviewPath:String = null;
	var _diffInstCache:Map<String, String> = new Map();
	var _diffChartExistsCache:Map<String, Bool> = new Map();
	var floatTimer:Float = 0;
	var curDifficulty:Int = -1;
	private static var lastDifficultyName:String = Difficulty.getDefault();

	var scoreBG:FlxSprite;
	var scoreText:FlxText;
	var diffText:FlxText;
	var voiceTrackText:FlxText;
	var availableVoiceTracks:Array<String> = ['Default'];
	var curVoiceTrack:Int = 0;
	public static var preferredVoiceTrackLabel:String = '';
	var lerpScore:Int = 0;
	var lerpRating:Float = 0;
	var intendedScore:Int = 0;
	var intendedRating:Float = 0;

	private var grpSongs:FlxTypedGroup<Alphabet>;
	private var iconGroup:FlxTypedGroup<HealthIcon>;
	private var curPlaying:Bool = false;

	var bg:FlxSprite;
	var bgScrim:FlxSprite;
	var intendedColor:Int;

	var missingTextBG:FlxSprite;
	var missingText:FlxText;

	var bottomString:String;
	var bottomText:FlxText;
	var bottomBG:FlxSprite;

	var player:MusicPlayer;

	override function create()
	{
		if (!clearedForFreeplay)
		{
			if (FlxG.sound.music != null && !FlxG.sound.music.playing)
			{
				try
				{
					FlxG.sound.music.stop();
					@:privateAccess FlxG.sound.music._sound = null;
				}
				catch (_:Dynamic) {}
			}
			PlayState.SONG = null;
			backend.CNECompact.clearPendingSong();
			if (states.PlayState.instance == null)
			{
				try { backend.CNECompact.clearCaches(); } catch (_:Dynamic) {}
			}
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory(true);
		}
		clearedForFreeplay = false;
		
		persistentUpdate = true;
		PlayState.isStoryMode = false;
		if (onlineSelectMode)
		{
			if (online.OnlineManager.room == null)
			{
				#if sys online.OnlineModSync.addTechLog('ROOM', 'FreeplayState.create saw room == null -> OnlineMenuState', true); #end
				onlineSelectMode = false;
				MusicBeatState.switchState(new online.states.OnlineMenuState('Not in a room.'));
				return;
			}
			online.OnlineManager.onLeftRoom = function(reason:String)
			{
				if (!exists || !alive) return;
				#if sys online.OnlineModSync.addTechLog('ROOM', 'FreeplayState onLeftRoom: $reason', true); #end
				onlineSelectMode = false;
				stopMusicPlay = true;
				destroyFreeplayVocals();
				MusicBeatState.switchState(new online.states.OnlineMenuState(reason));
			};
			online.OnlineManager.onEnterPlayState = function(data:Dynamic)
			{
				if (!exists || !alive) return;
				onlineSelectMode = false;
				stopMusicPlay = true;
				destroyFreeplayVocals();
				online.OnlineManager.launchPlayStateFromMatch(data);
			};
		}
		#if MODS_ALLOWED
		Mods.updatedOnState = false;
		Mods.pushGlobalMods();
		#end
		WeekData.reloadWeekFiles(false, currentCategory == null ? currentModFilter : null);

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		if(WeekData.weeksList.length < 1)
		{
			FlxTransitionableState.skipNextTransIn = true;
			persistentUpdate = false;
			if (onlineSelectMode)
			{
				var goBackOnline = function() {
					if (!ClientPrefs.data.skipFreeplaySections && (currentCategory != null || currentModFilter != null || FreeplayCategoryState.getCategories().length >= 2))
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
					{
						onlineSelectMode = false;
						online.states.OnlineRoomState.skipHeavyCleanupOnCreate = true;
						MusicBeatState.switchState(new online.states.OnlineRoomState());
					}
				};
				MusicBeatState.switchState(new states.ErrorState("NO WEEKS AVAILABLE FOR THIS CATEGORY.\n\nPress ACCEPT or BACK to return.",
					goBackOnline, goBackOnline));
			}
			else if (modchartSelectMode)
			{
				var goBackModchart = function() {
					if (!ClientPrefs.data.skipFreeplaySections && (currentCategory != null || currentModFilter != null || FreeplayCategoryState.getCategories().length >= 2))
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
						returnToModchartEditorFromPicker();
				};
				MusicBeatState.switchState(new states.ErrorState("NO WEEKS AVAILABLE FOR THIS CATEGORY.\n\nPress ACCEPT or BACK to return.",
					goBackModchart, goBackModchart));
			}
			else
			{
				MusicBeatState.switchState(new states.ErrorState("NO WEEKS ADDED FOR FREEPLAY\n\nPress ACCEPT to go to the Week Editor Menu.\nPress BACK to return to Main Menu.",
					function() MusicBeatState.switchState(new states.editors.WeekEditorState()),
					function() MusicBeatState.switchState(new states.MainMenuState())));
			}
			return;
		}

		for (i in 0...WeekData.weeksList.length)
		{
			if(weekIsLocked(WeekData.weeksList[i])) continue;

			var leWeek:WeekData = WeekData.weeksLoaded.get(WeekData.weeksList[i]);
			if (leWeek == null || leWeek.songs == null) continue;
			if (currentCategory != null && leWeek.category != currentCategory) continue;
			if (!matchesModFilter(leWeek, currentModFilter)) continue;
			var leSongs:Array<String> = [];
			var leChars:Array<String> = [];

			for (j in 0...leWeek.songs.length)
			{
				if (leWeek.songs[j] == null || leWeek.songs[j].length < 2) continue;
				leSongs.push(leWeek.songs[j][0]);
				leChars.push(leWeek.songs[j][1]);
			}

			WeekData.setDirectoryFromWeek(leWeek);
			for (song in leWeek.songs)
			{
				if (song == null || song.length < 2 || song[0] == null) continue;
				var colors:Array<Int> = song[2];
				if(colors == null || colors.length < 3)
				{
					colors = [146, 113, 253];
				}
				addSong(song[0], i, song[1] != null ? song[1] : 'face', FlxColor.fromRGB(colors[0], colors[1], colors[2]));
			}
		}
		Mods.loadTopMod();

		if (songs.length < 1)
		{
			currentCategory = null;
			currentModFilter = null;
			FlxTransitionableState.skipNextTransIn = true;
			persistentUpdate = false;
			if (onlineSelectMode)
			{
				var goBackOnline = function() {
					if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
					{
						onlineSelectMode = false;
						online.states.OnlineRoomState.skipHeavyCleanupOnCreate = true;
						MusicBeatState.switchState(new online.states.OnlineRoomState());
					}
				};
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return."),
					goBackOnline, goBackOnline));
			}
			else if (modchartSelectMode)
			{
				var goBackModchart = function() {
					if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
						returnToModchartEditorFromPicker();
				};
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return."),
					goBackModchart, goBackModchart));
			}
			else
			{
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return to Main Menu."),
					function() MusicBeatState.switchState(new states.MainMenuState()),
					function() MusicBeatState.switchState(new states.MainMenuState())));
			}
			return;
		}

		allSongs = songs.copy();
		for (i in 0...allSongs.length)
			allSongs[i].originalOrder = i;
		_randomEntry = new SongMetadata(Language.getPhrase('freeplay_random_row', 'RANDOM'), -1, 'random', 0xFF7C3AED);
		_randomEntry.isRandom = true;
		_randomEntry.folder = '';
		_randomEntry.originalOrder = -1;
		if (songs.length >= 2)
			songs.unshift(_randomEntry);
		preloadAllOnCreate = false;

		SongDifficultyAnalyzer.ensureCacheLoaded();
		sortMode = (ClientPrefs.data.freeplaySortMode != null && _sortModes.contains(ClientPrefs.data.freeplaySortMode))
			? ClientPrefs.data.freeplaySortMode : 'Mod List';
		sortDesc = ClientPrefs.data.freeplaySortDesc;

		// pre-warm shared Freeplay UI assets once so scrolling across 150+ mods never touches disk for base UI/audio
		_scrollMenuSound = Paths.sound('scrollMenu', false);
		var prevBpInit:Bool = Paths.bypassMods;
		Paths.bypassMods = true;
		Paths.image('icons/icon-face', null, false);
		Paths.getSparrowAtlas('alphabet', null, false);
		Paths.bypassMods = prevBpInit;

		var bgGfx = Paths.image('menuDesat');
		bg = new FlxSprite();
		if (bgGfx != null && Paths.isGraphicValid(bgGfx))
			bg.loadGraphic(bgGfx);
		else
			bg.makeGraphic(FlxG.width, FlxG.height, FlxColor.WHITE);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		add(bg);
		backend.WidescreenUtil.fitCoverBackground(bg);
		bg.scrollFactor.set();
		_bgBaseScaleX = bg.scale.x;
		_bgBaseScaleY = bg.scale.y;

		bgScrim = new FlxSprite().makeGraphic(1, 1, 0xFF050811);
		bgScrim.alpha = 0.24;
		bgScrim.scale.set(FlxG.width * 2.0, FlxG.height * 2.0);
		bgScrim.updateHitbox();
		bgScrim.screenCenter();
		bgScrim.scrollFactor.set();
		add(bgScrim);

		if (!_psychCameraInitialized) initPsychCamera();
		hudCam = new FlxCamera();
		hudCam.bgColor.alpha = 0;
		FlxG.cameras.add(hudCam, false);

		grpSongs = new FlxTypedGroup<Alphabet>();
		iconGroup = new FlxTypedGroup<HealthIcon>();
		rankGroup = new FlxTypedGroup<FlxSprite>();
		favGroup = new FlxTypedGroup<FlxSprite>();
		add(grpSongs);
		add(iconGroup);
		add(rankGroup);
		add(favGroup);
		WeekData.setDirectoryFromWeek();

		var cardW:Int = SCORE_CARD_W;
		var cardX:Float = FlxG.width - cardW - SCORE_CARD_MARGIN;
		var cardY:Float = 66;

		buildCardBlurBackdrop();

		scoreCardBlur = new FlxSprite(cardX, cardY).makeGraphic(1, 1, 0x00000000);
		scoreCardBlur.antialiasing = true;
		scoreCardBlur.visible = false;
		scoreCardBlur.scrollFactor.set();
		scoreCardBlur.cameras = [hudCam];
		add(scoreCardBlur);

		scoreBG = new FlxSprite(cardX, cardY);
		scoreBG.scrollFactor.set();
		scoreBG.antialiasing = true;
		scoreBG.cameras = [hudCam];
		add(scoreBG);

		scoreLabelText = new FlxText(cardX + 18, cardY + 13, 188, Language.getPhrase('freeplay_personal_best_label', 'PERSONAL BEST'), 12);
		scoreLabelText.setFormat(Paths.font("vcr.ttf"), 12, 0xFFB0B0B0, LEFT);
		scoreLabelText.scrollFactor.set();
		scoreLabelText.cameras = [hudCam];
		add(scoreLabelText);

		starTierText = new FlxText(cardX + cardW - 158, cardY + 13, 140, "", 12);
		starTierText.setFormat(Paths.font("vcr.ttf"), 12, 0xFFFACC15, RIGHT);
		starTierText.wordWrap = false;
		starTierText.scrollFactor.set();
		starTierText.visible = false;
		starTierText.cameras = [hudCam];
		add(starTierText);

		scoreText = new FlxText(cardX + 18, cardY + 29, cardW - 150, "", 28);
		scoreText.setFormat(Paths.font("vcr.ttf"), 28, FlxColor.WHITE, LEFT);
		scoreText.scrollFactor.set();
		scoreText.cameras = [hudCam];
		add(scoreText);

		scoreAccText = new FlxText(cardX + 160, cardY + 37, cardW - 178, "", 18);
		scoreAccText.setFormat(Paths.font("vcr.ttf"), 18, 0xFF86EFAC, RIGHT);
		scoreAccText.scrollFactor.set();
		scoreAccText.cameras = [hudCam];
		add(scoreAccText);

		rankCardPill = new FlxSprite(cardX + cardW - 64, cardY + 11);
		rankCardPill.scrollFactor.set();
		rankCardPill.antialiasing = true;
		rankCardPill.visible = false;
		rankCardPill.cameras = [hudCam];
		add(rankCardPill);

		rankCardGlow = createRankBadgeSprite();
		rankCardGlow.scrollFactor.set();
		rankCardGlow.alpha = 0.28;
		rankCardGlow.visible = false;
		rankCardGlow.cameras = [hudCam];
		add(rankCardGlow);

		rankCardSpr = createRankBadgeSprite();
		rankCardSpr.scrollFactor.set();
		rankCardSpr.visible = false;
		rankCardSpr.cameras = [hudCam];
		add(rankCardSpr);

		scoreDivider = new FlxSprite(cardX + 18, cardY + 69).makeGraphic(cardW - 36, 1, 0x26FFFFFF);
		scoreDivider.scrollFactor.set();
		scoreDivider.cameras = [hudCam];
		add(scoreDivider);

		scoreFooterDivider = new FlxSprite(cardX + 18, cardY + 114).makeGraphic(cardW - 36, 1, 0x26FFFFFF);
		scoreFooterDivider.scrollFactor.set();
		scoreFooterDivider.cameras = [hudCam];
		add(scoreFooterDivider);

		diffText = new FlxText(cardX + 18, cardY + 79, cardW - 120, "", 18);
		diffText.setFormat(Paths.font("vcr.ttf"), 18, 0xFFF1F5F9, LEFT);
		diffText.scrollFactor.set();
		diffText.cameras = [hudCam];
		add(diffText);

		starIconSpr = new FlxSprite(cardX + cardW - 86, cardY + 81).loadGraphic(starGfx(16, 0xFFFACC15));
		starIconSpr.scrollFactor.set();
		starIconSpr.cameras = [hudCam];
		add(starIconSpr);

		starText = new FlxText(cardX + cardW - 188, cardY + 80, 170, "", 18);
		starText.setFormat(Paths.font("vcr.ttf"), 18, 0xFFFACC15, RIGHT);
		starText.wordWrap = false;
		starText.scrollFactor.set();
		starText.cameras = [hudCam];
		add(starText);

		voiceTrackText = new FlxText(cardX + 18, cardY + 111, cardW - 36, "", 16);
		voiceTrackText.setFormat(Paths.font("vcr.ttf"), 16, 0xFF7DD3FC, LEFT);
		voiceTrackText.scrollFactor.set();
		voiceTrackText.visible = false;
		voiceTrackText.cameras = [hudCam];
		add(voiceTrackText);

		// Concept C: Favorite + Character integrated as two frosted pills inside the PERSONAL BEST footer
		var footerPillY:Float = cardY + 125;
		var favPillCardW:Int = 162;
		var charPillCardW:Int = 180;
		var footerPillH:Int = 36;

		favCardBlur = null;

		_favCardIdleGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, favPillCardW, footerPillH, 11, 0x78BE123C, 0x99FB7185, 1.0, 0.12));
		_favCardActiveGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, favPillCardW, footerPillH, 11, 0xA4E11D48, 0xDCFB7185, 1.1, 0.16));
		_favWellIdleGfx = null;
		_favWellActiveGfx = null;

		favCardBG = new FlxSprite(cardX + 16, footerPillY);
		if (_favCardIdleGfx != null && Paths.isGraphicValid(_favCardIdleGfx)) favCardBG.loadGraphic(_favCardIdleGfx);
		favCardBG.antialiasing = true;
		favCardBG.scrollFactor.set();
		favCardBG.cameras = [hudCam];
		add(favCardBG);

		favCardAccent = null;

		favCardHeart = new FlxSprite(cardX + 26, footerPillY + 8).loadGraphic(heartGfx(20, false, true));
		favCardHeart.antialiasing = true;
		favCardHeart.scrollFactor.set();
		favCardHeart.cameras = [hudCam];
		add(favCardHeart);

		favCardTitle = null;

		favCardValue = new FlxText(cardX + 51, footerPillY + 11, favPillCardW - 42, '', 12);
		favCardValue.setFormat(Paths.font("vcr.ttf"), 12, 0xFFFFF1F2, LEFT);
		favCardValue.wordWrap = false;
		favCardValue.scrollFactor.set();
		favCardValue.cameras = [hudCam];
		add(favCardValue);

		favKeyPillBG = null;
		favKeyPillText = null;

		charCardBlur = null;

		_charCardIdleGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, charPillCardW, footerPillH, 11, 0x781D4ED8, 0x9960A5FA, 1.0, 0.12));
		_charCardHoverGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, charPillCardW, footerPillH, 11, 0xA42563EB, 0xDC93C5FD, 1.15, 0.16));
		_charWellGfx = null;

		charCardBG = new FlxSprite(cardX + 188, footerPillY);
		if (_charCardIdleGfx != null && Paths.isGraphicValid(_charCardIdleGfx)) charCardBG.loadGraphic(_charCardIdleGfx);
		charCardBG.antialiasing = true;
		charCardBG.scrollFactor.set();
		charCardBG.cameras = [hudCam];
		add(charCardBG);

		charCardAccent = null;

		charCardIcon = new HealthIcon('bf', true);
		charCardIcon.autoAdjustOffset = false;
		charCardIcon.scrollFactor.set();
		charCardIcon.cameras = [hudCam];
		add(charCardIcon);

		charCardTitle = null;

		charCardValue = new FlxText(cardX + 224, footerPillY + 11, charPillCardW - 44, '', 12);
		charCardValue.setFormat(Paths.font("vcr.ttf"), 12, 0xFFEFF6FF, LEFT);
		charCardValue.wordWrap = false;
		charCardValue.scrollFactor.set();
		charCardValue.cameras = [hudCam];
		add(charCardValue);

		charKeyPillBG = null;
		charKeyPillText = null;
		refreshSoloCharacterCard(true);

		albumArtSpr = new FlxSprite(0, 0);
		albumArtSpr.antialiasing = true;
		albumArtSpr.scrollFactor.set();
		albumArtSpr.cameras = [hudCam];
		albumArtSpr.angle = 6.0;
		albumArtSpr.visible = false;
		add(albumArtSpr);

		albumTitleSpr = new FlxSprite(0, 0);
		albumTitleSpr.antialiasing = true;
		albumTitleSpr.scrollFactor.set();
		albumTitleSpr.cameras = [hudCam];
		albumTitleSpr.visible = false;
		add(albumTitleSpr);

		missingTextBG = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		missingTextBG.scale.set(FlxG.width, FlxG.height);
		missingTextBG.updateHitbox();
		missingTextBG.alpha = 0.6;
		missingTextBG.visible = false;
		missingTextBG.cameras = [hudCam];
		add(missingTextBG);
		
		missingText = new FlxText(50, 0, FlxG.width - 100, '', 24);
		missingText.setFormat(Paths.font("vcr.ttf"), 24, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		missingText.scrollFactor.set();
		missingText.visible = false;
		missingText.cameras = [hudCam];
		add(missingText);

		if (lastSongName != null)
		{
			for (i in 0...songs.length)
			{
				if (songs[i].songName == lastSongName && songs[i].folder == lastSongFolder)
				{
					curSelected = i;
					break;
				}
			}
		}
		if (songs.length > 0)
		{
			if (curSelected < 0 || curSelected >= songs.length) curSelected = 0;
			if (songs[curSelected] != null)
			{
				bg.color = songs[curSelected].color;
				intendedColor = bg.color;
			}
		}
		if (songs.length < 1)
		{
			currentCategory = null;
			currentModFilter = null;
			FlxTransitionableState.skipNextTransIn = true;
			persistentUpdate = false;
			if (onlineSelectMode)
			{
				var goBackOnline = function() {
					if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
					{
						onlineSelectMode = false;
						online.states.OnlineRoomState.skipHeavyCleanupOnCreate = true;
						MusicBeatState.switchState(new online.states.OnlineRoomState());
					}
				};
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return."),
					goBackOnline, goBackOnline));
			}
			else if (modchartSelectMode)
			{
				var goBackModchart = function() {
					if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
						MusicBeatState.switchState(new FreeplayCategoryState());
					else
						returnToModchartEditorFromPicker();
				};
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return."),
					goBackModchart, goBackModchart));
			}
			else
			{
				MusicBeatState.switchState(new states.ErrorState(Language.getPhrase('freeplay_no_songs_available', "NO SONGS AVAILABLE IN FREEPLAY\n\nPress BACK to return to Main Menu."),
					function() MusicBeatState.switchState(new states.MainMenuState()),
					function() MusicBeatState.switchState(new states.MainMenuState())));
			}
			return;
		}

		if (curSelected >= songs.length) curSelected = 0;
		lerpSelected = curSelected;

		curDifficulty = Math.round(Math.max(0, Difficulty.defaultList.indexOf(lastDifficultyName)));

		{
			bottomBG = new FlxSprite(0, FlxG.height - 26).makeGraphic(1, 1, 0xFF000000);
			bottomBG.scale.set(FlxG.width, 26);
			bottomBG.updateHitbox();
			bottomBG.alpha = 0.78;
			bottomBG.scrollFactor.set();
			bottomBG.cameras = [hudCam];
			add(bottomBG);

			var leText:String = onlineSelectMode
				? "ONLINE MODE: ACCEPT: Pick Song  |  F: Favorite  |  LEFT/RIGHT: Diff  |  TAB: Sort  |  SPACE: Preview  |  BACK: Lobby"
				: (modchartSelectMode
					? "MODCHART EDITOR: ACCEPT: Pick Song  |  F: Favorite  |  LEFT/RIGHT: Diff  |  TAB: Sort  |  SPACE: Preview  |  BACK: Editor"
					: (ClientPrefs.data.freeplayAutoInst
						? Language.getPhrase("freeplay_tip_auto", "F: Favorite / CTRL: Changers / TAB: Character / SHIFT: Zoom / RESET: Score")
						: Language.getPhrase("freeplay_tip", "SPACE: Listen / F: Favorite / CTRL: Changers / TAB: Character / SHIFT: Zoom / RESET: Score")));
			bottomString = leText;
			var size = 15;
			bottomText = new FlxText(bottomBG.x, bottomBG.y + 5, FlxG.width, leText, size);
			bottomText.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, CENTER);
			bottomText.scrollFactor.set();
			bottomText.cameras = [hudCam];
			add(bottomText);

			// Slim Full-Width Miuix Frosted Glass Top Bar (160x7 cropped blur scaled by GPU = ~4.5 KB RAM)
			var topBarH = 54;
			topBarBlur = new FlxSprite(0, 0).makeGraphic(1, 1, 0x00000000);
			topBarBlur.visible = false;
			if (_cardBlurBackdrop != null)
			{
				var tbRows = Std.int(Math.max(2, Math.ceil(_cardBlurBackdrop.height * (topBarH / Math.max(1.0, FlxG.height)))));
				var tbSmall = new openfl.display.BitmapData(_cardBlurBackdrop.width, tbRows, false, 0xFF090D18);
				tbSmall.copyPixels(_cardBlurBackdrop, new openfl.geom.Rectangle(0, 0, _cardBlurBackdrop.width, tbRows), new openfl.geom.Point(0, 0));
				var tbGfx = trackCardGfx(tbSmall);
				if (tbGfx != null)
				{
					topBarBlur.loadGraphic(tbGfx);
					topBarBlur.scale.set(FlxG.width / tbSmall.width, topBarH / tbSmall.height);
					topBarBlur.updateHitbox();
					topBarBlur.setPosition(0, 0);
					topBarBlur.visible = true;
				}
			}
			topBarBlur.antialiasing = true;
			topBarBlur.scrollFactor.set();
			topBarBlur.cameras = [hudCam];
			add(topBarBlur);

			topBarBG = new FlxSprite(0, 0).makeGraphic(1, 1, 0xCC090D18);
			topBarBG.scale.set(FlxG.width, topBarH);
			topBarBG.updateHitbox();
			topBarBG.scrollFactor.set();
			topBarBG.cameras = [hudCam];
			add(topBarBG);

			topBarLine = new FlxSprite(0, topBarH - 1).makeGraphic(1, 1, 0x36FFFFFF);
			topBarLine.scale.set(FlxG.width, 1);
			topBarLine.updateHitbox();
			topBarLine.scrollFactor.set();
			topBarLine.cameras = [hudCam];
			add(topBarLine);

			// Search bar centered horizontally inside the top bar (Miuix frosted pill)
			_searchBoxW = Std.int(Math.min(340, Math.max(220, FlxG.width * 0.28)));
			var searchX:Float = Math.floor((FlxG.width - _searchBoxW) * 0.5);
			var searchY:Float = 9;

			searchBG = new FlxSprite(searchX, searchY);
			var sGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, _searchBoxW, 36, 18, 0x4D111827, 0x5AFFFFFF, 1.0, 0.12));
			if (sGfx != null && Paths.isGraphicValid(sGfx)) searchBG.loadGraphic(sGfx);
			searchBG.antialiasing = true;
			searchBG.scrollFactor.set();
			searchBG.cameras = [hudCam];
			add(searchBG);

			searchIconSpr = new FlxSprite(searchX + 12, searchY + 10).loadGraphic(searchGfx(16, 0xFFB0B0B0));
			searchIconSpr.scrollFactor.set();
			searchIconSpr.cameras = [hudCam];
			add(searchIconSpr);

			searchInput = new PsychUIInputText(searchX + 34, searchY + 9, _searchBoxW - 64, '', 16);
			searchInput.scrollFactor.set();
			searchInput.bg.visible = false;
			searchInput.behindText.visible = false;
			searchInput.textObj.font = Paths.font("vcr.ttf");
			searchInput.textObj.color = FlxColor.WHITE;
			searchInput.caret.color = FlxColor.WHITE;
			searchInput.onChange = function(oldText:String, newText:String) {
				applySearchFilter(newText);
			};
			searchInput.cameras = [hudCam];
			add(searchInput);

			searchPlaceholder = new FlxText(searchX + 34, searchY + 9, _searchBoxW - 64, Language.getPhrase('freeplay_search_placeholder', 'Search songs...'), 16);
			searchPlaceholder.setFormat(Paths.font("vcr.ttf"), 16, 0xFFB0B0B0, LEFT);
			searchPlaceholder.alpha = 0.78;
			searchPlaceholder.scrollFactor.set();
			searchPlaceholder.cameras = [hudCam];
			add(searchPlaceholder);

			searchClearBtn = new FlxText(searchX + _searchBoxW - 30, searchY + 7, 24, 'X', 18);
			searchClearBtn.setFormat(Paths.font("vcr.ttf"), 18, FlxColor.WHITE, CENTER);
			searchClearBtn.scrollFactor.set();
			searchClearBtn.visible = false;
			searchClearBtn.cameras = [hudCam];
			add(searchClearBtn);

			// top-bar favorites filter pill right beside the search bar (Miuix frosted pill)
			var favFiltW = 82;
			var favFiltX:Float = searchX + _searchBoxW + 10;
			var favFiltY:Float = 10;
			favFilterBG = new FlxSprite(favFiltX, favFiltY);
			var ffGfx = online.OnlineUiKit.getPanelGraphic(favFiltW, 34, 0x4D111827, 17, 0x52FFFFFF, 1.0, false);
			if (ffGfx != null && Paths.isGraphicValid(ffGfx)) favFilterBG.loadGraphic(ffGfx);
			favFilterBG.antialiasing = true;
			favFilterBG.scrollFactor.set();
			favFilterBG.cameras = [hudCam];
			add(favFilterBG);

			favFilterHeart = new FlxSprite(favFiltX + 10, favFiltY + 6).loadGraphic(heartGfx(22, true, true));
			favFilterHeart.antialiasing = true;
			favFilterHeart.scrollFactor.set();
			favFilterHeart.cameras = [hudCam];
			add(favFilterHeart);

			favFilterText = new FlxText(favFiltX + 34, favFiltY + 9, favFiltW - 40, '0', 15);
			favFilterText.setFormat(Paths.font("vcr.ttf"), 15, 0xFFFFF1F2, CENTER);
			favFilterText.scrollFactor.set();
			favFilterText.cameras = [hudCam];
			add(favFilterText);

			// comfortable top / bottom jump buttons tucked right beside the search bar (Miuix frosted pills)
			var jumpTopW = 96;
			var jumpBotW = 114;
			var jumpH = 34;
			var jumpGap = 8;
			var jumpGroupW:Int = jumpTopW + jumpGap + jumpBotW;
			var jumpX = Math.max(226, searchX - jumpGroupW - 12);
			var jumpY:Float = 10;

			var jTopGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, jumpTopW, jumpH, 17, 0x4D111827, 0x52FFFFFF, 1.0, 0.12));
			classicJumpTopBG = new FlxSprite(jumpX, jumpY);
			if (jTopGfx != null && Paths.isGraphicValid(jTopGfx)) classicJumpTopBG.loadGraphic(jTopGfx);
			classicJumpTopBG.antialiasing = true;
			classicJumpTopBG.scrollFactor.set();
			classicJumpTopBG.cameras = [hudCam];
			add(classicJumpTopBG);
			classicJumpTopTxt = new FlxText(jumpX, jumpY + 8, jumpTopW, Language.getPhrase('freeplay_jump_top', '^ Top'), 15);
			classicJumpTopTxt.setFormat(Paths.font("vcr.ttf"), 15, 0xFFEAEAEA, CENTER);
			classicJumpTopTxt.scrollFactor.set();
			classicJumpTopTxt.cameras = [hudCam];
			add(classicJumpTopTxt);

			var botBtnX:Float = jumpX + jumpTopW + jumpGap;
			var jBotGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, jumpBotW, jumpH, 17, 0x4D111827, 0x52FFFFFF, 1.0, 0.12));
			classicJumpBotBG = new FlxSprite(botBtnX, jumpY);
			if (jBotGfx != null && Paths.isGraphicValid(jBotGfx)) classicJumpBotBG.loadGraphic(jBotGfx);
			classicJumpBotBG.antialiasing = true;
			classicJumpBotBG.scrollFactor.set();
			classicJumpBotBG.cameras = [hudCam];
			add(classicJumpBotBG);
			classicJumpBotTxt = new FlxText(botBtnX, jumpY + 8, jumpBotW, Language.getPhrase('freeplay_jump_bottom', 'v Bottom'), 15);
			classicJumpBotTxt.setFormat(Paths.font("vcr.ttf"), 15, 0xFFEAEAEA, CENTER);
			classicJumpBotTxt.scrollFactor.set();
			classicJumpBotTxt.cameras = [hudCam];
			add(classicJumpBotTxt);

			sortBtnWidths = [96, 92, 60];
			var tabGap = 8;
			var rightGroupW:Int = sortBtnWidths[0] + sortBtnWidths[1] + sortBtnWidths[2] + tabGap * 2;
			var bx:Float = FlxG.width - rightGroupW - 14;
			var tabY:Float = 10;

			for (i in 0..._sortModes.length)
			{
				var bw:Int = sortBtnWidths[i];
				var bbg = new FlxSprite(bx, tabY);
				var tabGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, bw, 34, 17, 0x483B82F6, 0xAA60A5FA, 1.0, 0.18));
				if (tabGfx != null && Paths.isGraphicValid(tabGfx)) bbg.loadGraphic(tabGfx);
				bbg.antialiasing = true;
				bbg.scrollFactor.set();
				bbg.cameras = [hudCam];
				add(bbg);
				sortBtnBGs.push(bbg);

				if (i == 1)
				{
					sortBtnStarSpr = new FlxSprite(bx + 9, tabY + 10).loadGraphic(starGfx(14, 0xFFFACC15));
					sortBtnStarSpr.scrollFactor.set();
					sortBtnStarSpr.cameras = [hudCam];
					add(sortBtnStarSpr);
				}

				var tx:Float = (i == 1) ? (bx + 24) : bx;
				var tw:Float = (i == 1) ? (bw - 26) : bw;
				var btxt = new FlxText(tx, tabY + 9, tw, _sortModes[i], 14);
				btxt.setFormat(Paths.font("vcr.ttf"), 14, FlxColor.WHITE, CENTER);
				btxt.scrollFactor.set();
				btxt.cameras = [hudCam];
				add(btxt);
				sortBtnTexts.push(btxt);

				bx += bw + tabGap;
			}
		}

		noSearchResultsText = new FlxText(0, FlxG.height / 2 - 20, FlxG.width, Language.getPhrase('freeplay_no_songs_found', 'NO SONGS FOUND'), 32);
		noSearchResultsText.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		noSearchResultsText.borderSize = 2;
		noSearchResultsText.scrollFactor.set();
		noSearchResultsText.visible = false;
		noSearchResultsText.cameras = [hudCam];
		add(noSearchResultsText);

		player = new MusicPlayer(this);
		player.cameras = [hudCam];
		add(player);

		_replayPreviewCard = new online.competitive.FreeplayReplayCard(
			SCORE_CARD_MARGIN,
			66,
			SCORE_CARD_W,
			function(_row:online.competitive.CompetitiveClient.CompetitiveScoreRow, rep:Dynamic) {
				if (subState != null || rep == null) return;
				if (_row == null && rep.song != null)
				{
					var wantSong:String = backend.Paths.formatToSongPath(Std.string(rep.song));
					var wantDiff:String = (rep.difficulty != null) ? StringTools.trim(Std.string(rep.difficulty)).toLowerCase() : '';
					if (wantSong.length > 0 && songs != null && songs.length > 0)
					{
						var matchedIdx:Int = -1;
						for (si in 0...songs.length)
						{
							if (songs[si] == null) continue;
							if (backend.Paths.formatToSongPath(songs[si].songName) == wantSong)
							{
								matchedIdx = si;
								break;
							}
						}
						if (matchedIdx >= 0 && matchedIdx != curSelected)
						{
							curSelected = matchedIdx;
							changeSelection(0, false);
							if (wantDiff.length > 0 && backend.Difficulty.list != null)
							{
								for (di in 0...backend.Difficulty.list.length)
								{
									if (StringTools.trim(backend.Difficulty.list[di]).toLowerCase() == wantDiff)
									{
										curDifficulty = di;
										break;
									}
								}
							}
						}
					}
				}
				online.competitive.CompetitiveReplay.activeReplayData = rep;
				online.competitive.CompetitiveReplay.pendingPlayMode = true;
				if (!acceptSelectedSong())
				{
					online.competitive.CompetitiveReplay.pendingPlayMode = false;
					online.competitive.CompetitiveReplay.activeReplayData = null;
					online.states.OnlineHubState.returnFromReplay = null;
				}
			}
		);
		if (_cardBlurBackdrop != null)
			_replayPreviewCard.setBlurBackdrop(_cardBlurBackdrop);
		if (bg != null)
			_replayPreviewCard.setGlassTint(bg.color & 0xFFFFFF);
		_replayPreviewCard.cameras = [hudCam];
		add(_replayPreviewCard);

		#if mobile
		initMobileFreeplayUI();
		#end

		if (sortMode != 'Mod List' || favoritesOnly)
		{
			if (sortMode == 'Difficulty')
				queueDifficultyAnalysisForAllSongs();
			applySearchAndSort(false);
		}
		updateClassicSortButtons();
		updateFavoritesFilterPill();

		changeSelection(0, false);
		updateTexts();
		FlxG.mouse.visible = !controls.controllerMode;
		if (pendingHubReplay != null)
		{
			var hubReq = pendingHubReplay;
			pendingHubReplay = null;
			var wantSong:String = (hubReq.song != null) ? backend.Paths.formatToSongPath(hubReq.song) : '';
			var wantSongNorm:String = StringTools.replace(StringTools.replace(wantSong, '-', ''), '_', '').toLowerCase();
			var wantDiff:String = (hubReq.difficulty != null) ? StringTools.trim(hubReq.difficulty).toLowerCase() : '';
			var wantHash:String = (hubReq.chartHash != null) ? StringTools.trim(hubReq.chartHash).toLowerCase() : '';
			if (wantHash.length != 64 && hubReq.replay != null)
			{
				var rH:Dynamic = Reflect.hasField(hubReq.replay, 'chartHash') ? Reflect.field(hubReq.replay, 'chartHash')
					: (Reflect.hasField(hubReq.replay, 'chart_hash') ? Reflect.field(hubReq.replay, 'chart_hash') : null);
				if (rH != null) wantHash = StringTools.trim(Std.string(rH)).toLowerCase();
			}
			var requireHash:Bool = (wantHash.length == 64);

			var matchedIdx:Int = -1;
			var matchedDiffIdx:Int = -1;
			var hashMatchIdx:Int = -1;
			var hashMatchDiffIdx:Int = -1;
			var prevSelOuter = curSelected;
			var prevModOuter = Mods.currentModDirectory;
			var prevWeekOuter = PlayState.storyWeek;
			var prevDiffListOuter = (backend.Difficulty.list != null) ? backend.Difficulty.list.copy() : null;
			var prevVtOuter = backend.VSliceModCompat.activeVoiceTrack;

			if (wantSongNorm.length > 0 && songs != null && songs.length > 0)
			{
				for (si in 0...songs.length)
				{
					if (songs[si] == null || songs[si].isRandom) continue;
					var curSlug:String = backend.Paths.formatToSongPath(songs[si].songName);
					var curNorm:String = StringTools.replace(StringTools.replace(curSlug, '-', ''), '_', '').toLowerCase();
					if (curSlug != wantSong && curNorm != wantSongNorm) continue;

					if (matchedIdx < 0) matchedIdx = si;
					curSelected = si;
					Mods.currentModDirectory = (songs[si].folder != null) ? songs[si].folder : '';
					PlayState.storyWeek = songs[si].week;
					backend.VSliceModCompat.activeVoiceTrack = '';
					try
					{
						backend.Difficulty.loadFromWeek();
					}
					catch (_:Dynamic) {}

					var candDiffs = (backend.Difficulty.list != null && backend.Difficulty.list.length > 0) ? backend.Difficulty.list : ['Normal'];
					var preferredDi:Int = -1;
					if (wantDiff.length > 0)
					{
						for (di in 0...candDiffs.length)
						{
							if (StringTools.trim(candDiffs[di]).toLowerCase() == wantDiff)
							{
								preferredDi = di;
								if (matchedDiffIdx < 0)
								{
									matchedIdx = si;
									matchedDiffIdx = di;
								}
								break;
							}
						}
					}

					if (requireHash)
					{
						var tryOrder:Array<Int> = [];
						if (preferredDi >= 0) tryOrder.push(preferredDi);
						for (di in 0...candDiffs.length)
							if (di != preferredDi) tryOrder.push(di);

						var isCneCand:Bool = (songs[si].folder != null && songs[si].folder.length > 0
							&& backend.CNECompact.isActive()
							&& backend.CNECompact.isCodenameSong(songs[si].folder, songs[si].songName));
						for (di in tryOrder)
						{
							var candHash:String = '';
							try
							{
								if (isCneCand)
								{
									var dName:String = backend.Difficulty.getString(di, false);
									if (dName == null || dName.trim().length == 0) dName = 'normal';
									var cChart = backend.CNECompact.loadChartForPlay(songs[si].folder, songs[si].songName, dName);
									if (cChart != null)
									{
										var cCanon = backend.CNECompact.toCanonicalSwagSong(cChart);
										if (cCanon != null)
											candHash = online.competitive.ChartHasher.hashChart(cCanon, 0, 0, true).hash.toLowerCase();
									}
								}
								else
								{
									var sLow:String = backend.Paths.formatToSongPath(songs[si].songName);
									var poop:String = backend.Highscore.formatSong(sLow, di);
									var loaded = backend.Song.getChart(poop, sLow);
									if (loaded != null)
										candHash = online.competitive.ChartHasher.hashChart(loaded, backend.ManiaUtil.getKeyCount(loaded), 0, true).hash.toLowerCase();
								}
							}
							catch (_:Dynamic) {}
							if (candHash == wantHash)
							{
								hashMatchIdx = si;
								hashMatchDiffIdx = di;
								break;
							}
						}
						if (hashMatchIdx >= 0) break;
					}
					else if (wantDiff.length == 0 || matchedDiffIdx >= 0)
					{
						break;
					}
				}
			}

			curSelected = prevSelOuter;
			Mods.currentModDirectory = prevModOuter;
			PlayState.storyWeek = prevWeekOuter;
			if (prevDiffListOuter != null) backend.Difficulty.list = prevDiffListOuter;
			backend.VSliceModCompat.activeVoiceTrack = prevVtOuter;

			if (requireHash && hashMatchIdx < 0)
			{
				online.competitive.CompetitiveReplay.pendingPlayMode = false;
				online.competitive.CompetitiveReplay.activeReplayData = null;
				online.states.OnlineHubState.returnFromReplay = null;
				var fallbackSc:Dynamic = (hubReq.scoreObj != null) ? hubReq.scoreObj : {
					song: hubReq.song,
					difficulty: hubReq.difficulty,
					chartHash: wantHash,
					player: (hubReq.replay != null && hubReq.replay.player != null) ? Std.string(hubReq.replay.player) : ''
				};
				online.states.OnlineHubState.pendingMismatchModal = {
					sc: fallbackSc,
					modUrl: (hubReq.modUrl != null) ? hubReq.modUrl : '',
					hadDifferentPort: (matchedIdx >= 0)
				};
				stopMusicPlay = true;
				destroyFreeplayVocals();
				MusicBeatState.switchState(new online.states.OnlineHubState(online.states.OnlineHubState.VIEW_CHART, '', wantHash, hubReq.song, hubReq.difficulty));
				super.create();
				return;
			}

			var launchIdx:Int = requireHash ? hashMatchIdx : matchedIdx;
			var launchDiffIdx:Int = requireHash ? hashMatchDiffIdx : matchedDiffIdx;
			if (launchIdx >= 0 && hubReq.replay != null)
			{
				curSelected = launchIdx;
				changeSelection(0, false);
				if (launchDiffIdx >= 0 && backend.Difficulty.list != null && launchDiffIdx < backend.Difficulty.list.length)
				{
					curDifficulty = launchDiffIdx;
					changeDiff(0);
				}
				else if (wantDiff.length > 0 && backend.Difficulty.list != null)
				{
					for (di in 0...backend.Difficulty.list.length)
					{
						if (StringTools.trim(backend.Difficulty.list[di]).toLowerCase() == wantDiff)
						{
							curDifficulty = di;
							changeDiff(0);
							break;
						}
					}
				}
				online.competitive.CompetitiveReplay.activeReplayData = hubReq.replay;
				online.competitive.CompetitiveReplay.pendingPlayMode = true;
				if (!acceptSelectedSong())
				{
					online.competitive.CompetitiveReplay.pendingPlayMode = false;
					online.competitive.CompetitiveReplay.activeReplayData = null;
					online.states.OnlineHubState.returnFromReplay = null;
				}
			}
		}
		super.create();
		#if mobile
		if (touchPad != null && hudCam != null)
			touchPad.cameras = [hudCam];
		#end
		substates.StickerTransitionSubState.tryPlayExitOn(this);
	}

	#if mobile
	var mobileBtnChangers:mobile.TouchPillButton;
	var mobileBtnCharacter:mobile.TouchPillButton;
	var mobileBtnListen:mobile.TouchPillButton;
	var mobileBtnChart:mobile.TouchPillButton;
	var mobileBtnReset:mobile.TouchPillButton;

	function initMobileFreeplayUI()
	{
		var py:Float = FlxG.height - 64;
		var cx = FlxG.width * 0.5;
		var bw = 118;
		var gap = 10;
		var totalW:Int = bw * 5 + gap * 4;
		var startX = cx - totalW * 0.5;
		mobileBtnChangers = new mobile.TouchPillButton(startX, py, bw, 34, 'CHANGERS', () -> if (!player.playingMusic) openGameplayChangers());
		mobileBtnCharacter = new mobile.TouchPillButton(startX + (bw + gap), py, bw, 34, 'CHARACTER', () -> openSoloCharacterSelector());
		mobileBtnListen = new mobile.TouchPillButton(startX + (bw + gap) * 2, py, bw, 34, 'LISTEN', () -> toggleManualListen());
		mobileBtnChart = new mobile.TouchPillButton(startX + (bw + gap) * 3, py, bw, 34, 'CHART', () -> if (!isPickerSelectMode()) openChartEditorForSelected());
		mobileBtnReset = new mobile.TouchPillButton(startX + (bw + gap) * 4, py, bw, 34, 'RESET', () -> {
			if (player.playingMusic) player.resetTrack();
			else openResetScoreMenu();
		});
		for (mb in [mobileBtnChangers, mobileBtnCharacter, mobileBtnListen, mobileBtnChart, mobileBtnReset])
		{
			mb.cameras = [hudCam];
			add(mb);
		}
	}

	function isOverMobileControls():Bool
	{
		var camRef:FlxCamera = (hudCam != null && hudCam.exists && hudCam.scroll != null) ? hudCam : camera;
		var overSort = false;
		if (sortBtnBGs != null)
		{
			for (sb in sortBtnBGs)
			{
				if (sb != null && sb.visible && FlxG.mouse.overlaps(sb, camRef))
				{
					overSort = true;
					break;
				}
			}
		}
		return overSort
			|| mobile.TouchPad.isAnyPointerOver()
			|| (mobileBtnChangers != null && mobileBtnChangers.visible && mobileBtnChangers.overlapsPointer())
			|| (mobileBtnCharacter != null && mobileBtnCharacter.visible && mobileBtnCharacter.overlapsPointer())
			|| (mobileBtnListen != null && mobileBtnListen.overlapsPointer())
			|| (mobileBtnChart != null && mobileBtnChart.visible && mobileBtnChart.overlapsPointer())
			|| (mobileBtnReset != null && mobileBtnReset.visible && mobileBtnReset.overlapsPointer())
			|| (charCardBG != null && charCardBG.visible && FlxG.mouse.overlaps(charCardBG, camRef))
			|| (diffText != null && FlxG.mouse.overlaps(diffText, camRef))
			|| (voiceTrackText != null && voiceTrackText.visible && FlxG.mouse.overlaps(voiceTrackText, camRef))
			|| (scoreBG != null && FlxG.mouse.overlaps(scoreBG, camRef))
			|| (topBarBG != null && FlxG.mouse.overlaps(topBarBG, camRef))
			|| (searchBG != null && FlxG.mouse.overlaps(searchBG, camRef))
			|| (classicJumpTopBG != null && FlxG.mouse.overlaps(classicJumpTopBG, camRef))
			|| (classicJumpBotBG != null && FlxG.mouse.overlaps(classicJumpBotBG, camRef))
			|| (searchClearBtn != null && searchClearBtn.visible && FlxG.mouse.overlaps(searchClearBtn, camRef));
	}
	#end

	function recordActivePreview(song:SongMetadata, diffIdx:Int, snd:Sound)
	{
		if (song == null || snd == null) return;
		activePreviewSong = {
			songName: song.songName,
			folder: song.folder != null ? song.folder : '',
			difficultyIndex: diffIdx,
			difficultyList: (Difficulty.list != null && Difficulty.list.length > 0) ? Difficulty.list.copy() : Difficulty.defaultList.copy(),
			weekIndex: song.week,
			soundObj: snd
		};
	}

	inline function playScrollMenuSound(vol:Float = 0.4)
	{
		var nowS:Float = haxe.Timer.stamp();
		if ((nowS - _lastScrollSfxStamp) < 0.022) return;
		_lastScrollSfxStamp = nowS;
		if (_scrollMenuSound == null)
			_scrollMenuSound = Paths.sound('scrollMenu', false);
		if (_scrollMenuSound != null)
			FlxG.sound.play(_scrollMenuSound, vol);
	}

	function openChartEditorForSelected()
	{
		if (isPickerSelectMode() || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;
		ensureSelectionSettled();
		var selectedSong:SongMetadata = syncSelectedSongContext();
		if (selectedSong == null) return;

		if (selectedSong.folder != null && selectedSong.folder.length > 0 && backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(selectedSong.folder, selectedSong.songName))
		{
			try
			{
				var diffName:String = Difficulty.getString(curDifficulty, false);
				if (diffName == null || diffName.trim().length == 0) diffName = 'normal';
				var cneChart = backend.CNECompact.loadChartForPlay(selectedSong.folder, selectedSong.songName, diffName);
				if (cneChart == null)
					throw new haxe.Exception('Missing Codename chart for ${selectedSong.songName} ($diffName)');
				backend.CNECompact.clearPendingSong();
				PlayState.SONG = backend.CNECompact.toEditableSwagSong(cneChart, selectedSong.folder, diffName);
				PlayState.isVSliceSongSession = false;
				PlayState.isStoryMode = false;
				PlayState.seenCutscene = false;
				PlayState.storyDifficulty = curDifficulty;
				PlayState.chartingMode = true;
				Song.chartPath = null;
				Song.loadedSongName = Paths.formatToSongPath(selectedSong.songName);
				states.editors.ChartingState.audioFallbackMod = selectedSong.folder;
				states.editors.ChartingState.cneSourceChart = cneChart;
				states.editors.ChartingState.cneSourceMod = selectedSong.folder;
				states.editors.ChartingState.cneSourceDiff = diffName;
				states.editors.ChartingState.cneSourceVar = null;
			}
			catch (e:haxe.Exception)
			{
				trace('ERROR opening CNE Chart Editor: ${e.message}');
				missingText.text = 'ERROR WHILE LOADING CHART:\n${e.message}';
				missingText.screenCenter(Y);
				missingText.visible = true;
				missingTextBG.visible = true;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				return;
			}
			persistentUpdate = false;
			lastSongName = selectedSong.songName;
			lastSongFolder = selectedSong.folder;
			stopMusicPlay = true;
			clearActivePreviewSong();
			destroyFreeplayVocals();
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			LoadingState.loadAndSwitchState(new states.editors.ChartingState(), false);
			return;
		}

		var songLowercase = Paths.formatToSongPath(selectedSong.songName);
		var poop:String = Highscore.formatSong(songLowercase, curDifficulty);

		try
		{
			Song.loadFromJson(poop, songLowercase);
			if (PlayState.SONG == null)
				throw new haxe.Exception('Missing chart file: data/$songLowercase/$poop.json');
			PlayState.isStoryMode = false;
			PlayState.seenCutscene = false;
			PlayState.storyDifficulty = curDifficulty;
			PlayState.chartingMode = true;
			states.editors.ChartingState.audioFallbackMod = (selectedSong.folder != null) ? selectedSong.folder : '';
			states.editors.ChartingState.clearCneSource();
		}
		catch (e:haxe.Exception)
		{
			trace('ERROR opening Chart Editor: ${e.message}');
			missingText.text = 'ERROR WHILE LOADING CHART:\n${e.message}';
			missingText.screenCenter(Y);
			missingText.visible = true;
			missingTextBG.visible = true;
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return;
		}

		persistentUpdate = false;
		lastSongName = selectedSong.songName;
		lastSongFolder = selectedSong.folder;
		stopMusicPlay = true;
		clearActivePreviewSong();
		destroyFreeplayVocals();
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		LoadingState.loadAndSwitchState(new states.editors.ChartingState(), false);
	}

	function openGameplayChangers()
	{
		persistentUpdate = false;
		openSubState(new GameplayChangersSubstate());
	}

	function openResetScoreMenu()
	{
		ensureSelectionSettled();
		var selectedSong:SongMetadata = syncSelectedSongContext(false);
		if (selectedSong != null)
		{
			persistentUpdate = false;
			openSubState(new ResetScoreSubState(selectedSong.songName, curDifficulty, selectedSong.songCharacter));
			playScrollMenuSound(1.0);
		}
	}

	function toggleManualListen()
	{
		if(instPlaying != curSelected && !player.playingMusic)
		{
			ensureSelectionSettled();
			var selectedSong:SongMetadata = syncSelectedSongContext();
			if (selectedSong != null)
			{
				previewPending = false;
				previewLoadId++;
				destroyFreeplayVocals();
				if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;

				var diffName:String = Difficulty.getString(curDifficulty, false);
				var manualInst:Sound = null;
				if (backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(selectedSong.folder, selectedSong.songName))
				{
					var cneInstPath:String = backend.CNECompact.resolveInstDiskPath(selectedSong.folder, selectedSong.songName, diffName);
					if (cneInstPath != null && cneInstPath.length > 0)
						manualInst = Paths.safeSoundFromFile(cneInstPath);
					if (manualInst == null)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'));
						return;
					}
					var cneVoicesPath:String = backend.CNECompact.resolveVoicesDiskPath(selectedSong.folder, selectedSong.songName, diffName, '');
					if (cneVoicesPath != null && cneVoicesPath.length > 0)
					{
						var vSnd:Sound = Paths.safeSoundFromFile(cneVoicesPath);
						if (vSnd != null && vSnd.length > 0)
						{
							vocals = new FlxSound();
							vocals.loadEmbedded(vSnd);
							FlxG.sound.list.add(vocals);
							vocals.persist = vocals.looped = true;
							vocals.volume = 0.8;
							vocals.play();
							vocals.pause();
						}
					}
					else
					{
						var pPath:String = backend.CNECompact.resolveVoicesDiskPath(selectedSong.folder, selectedSong.songName, diffName, '-Player');
						var oPath:String = backend.CNECompact.resolveVoicesDiskPath(selectedSong.folder, selectedSong.songName, diffName, '-Opponent');
						if (pPath != null && pPath.length > 0)
						{
							var pSnd:Sound = Paths.safeSoundFromFile(pPath);
							if (pSnd != null && pSnd.length > 0)
							{
								vocals = new FlxSound();
								vocals.loadEmbedded(pSnd);
								FlxG.sound.list.add(vocals);
								vocals.persist = vocals.looped = true;
								vocals.volume = 0.8;
								vocals.play();
								vocals.pause();
							}
						}
						if (oPath != null && oPath.length > 0)
						{
							var oSnd:Sound = Paths.safeSoundFromFile(oPath);
							if (oSnd != null && oSnd.length > 0)
							{
								opponentVocals = new FlxSound();
								opponentVocals.loadEmbedded(oSnd);
								FlxG.sound.list.add(opponentVocals);
								opponentVocals.persist = opponentVocals.looped = true;
								opponentVocals.volume = 0.8;
								opponentVocals.play();
								opponentVocals.pause();
							}
						}
					}
				}
				else
				{
					var songLowercase = Paths.formatToSongPath(selectedSong.songName);
					var poop:String = Highscore.formatSong(songLowercase, curDifficulty);
					Song.loadFromJson(poop, songLowercase);
					if (PlayState.SONG == null)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'));
						return;
					}
					if (PlayState.SONG.needsVoices)
					{
						vocals = new FlxSound();
						try
						{
							var playerVocals:String = getVocalFromCharacter(PlayState.SONG.player1);
							var loadedVocals = Paths.voicesForDifficulty(PlayState.SONG.song, (playerVocals != null && playerVocals.length > 0) ? playerVocals : 'Player', diffName);
							if(loadedVocals == null) loadedVocals = Paths.voicesForDifficulty(PlayState.SONG.song, null, diffName);
							
							if(loadedVocals != null && loadedVocals.length > 0)
							{
								vocals.loadEmbedded(loadedVocals);
								FlxG.sound.list.add(vocals);
								vocals.persist = vocals.looped = true;
								vocals.volume = 0.8;
								vocals.play();
								vocals.pause();
							}
							else vocals = FlxDestroyUtil.destroy(vocals);
						}
						catch(e:Dynamic)
						{
							vocals = FlxDestroyUtil.destroy(vocals);
						}
						
						opponentVocals = new FlxSound();
						try
						{
							var oppVocals:String = getVocalFromCharacter(PlayState.SONG.player2);
							var loadedVocals = Paths.voicesForDifficulty(PlayState.SONG.song, (oppVocals != null && oppVocals.length > 0) ? oppVocals : 'Opponent', diffName);
							
							if(loadedVocals != null && loadedVocals.length > 0)
							{
								opponentVocals.loadEmbedded(loadedVocals);
								FlxG.sound.list.add(opponentVocals);
								opponentVocals.persist = opponentVocals.looped = true;
								opponentVocals.volume = 0.8;
								opponentVocals.play();
								opponentVocals.pause();
							}
							else opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
						}
						catch(e:Dynamic)
						{
							opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
						}
					}

					manualInst = Paths.instForDifficulty(PlayState.SONG.song, diffName);
				}
				FlxG.sound.playMusic(manualInst, 0.8);
				if (FlxG.sound.music != null) FlxG.sound.music.pause();
				instPlaying = curSelected;
				recordActivePreview(selectedSong, curDifficulty, manualInst);

				player.playingMusic = true;
				player.curTime = 0;
				player.switchPlayMusic();
				player.pauseOrResume(true);
			}
		}
		else if (instPlaying == curSelected && player.playingMusic)
		{
			player.pauseOrResume(!player.playing);
		}
	}

	function getSongSubtitleText(s:SongMetadata):String
	{
		if (s == null) return 'Base Game';
		var wkName:String = (s.week >= 0 && s.week < WeekData.weeksList.length) ? WeekData.weeksList[s.week] : '';
		var wkLabel:String = (wkName != null && wkName.length > 0) ? wkName.replace('_', ' ').replace('-', ' ') : '';
		if (s.folder != null && s.folder.length > 0)
			return 'Mod: ${s.folder}';
		return wkLabel.length > 0 ? 'Base Game  •  $wkLabel' : 'Base Game';
	}

	var _sortQueueCursor:Int = 0;
	var _sortQueuePhase:Int = 0;
	var _sortQueueDiff:String = '';
	var _songRawDiffsCache:Map<SongMetadata, Array<String>> = new Map();
	var _songCandsCache:Map<SongMetadata, Array<{diff:String, slug:String}>> = new Map();
	var _songCandsCachePrimary:String = '';
	var _songResolvedSortDiff:Map<SongMetadata, String> = new Map();
	static final SORT_FALLBACK_DIFFS:Array<String> = ['Hard', 'Normal', 'Easy'];

	function getSortPrimaryDiff():String
	{
		if (lastDifficultyName != null && lastDifficultyName.length > 0)
			return lastDifficultyName;
		return Difficulty.getDefault();
	}

	function getRawSongDiffList(s:SongMetadata):Array<String>
	{
		if (s == null || s.isRandom) return Difficulty.defaultList.copy();
		var cached = _songRawDiffsCache.get(s);
		if (cached != null) return cached;

		var out:Array<String> = null;
		if (backend.CNECompact.isActive())
		{
			// in-memory lookup so sorting doesn't hit disk
			var cneEntry = backend.CNECompact.getRegisteredSongEntryFast(s.folder, s.songName);
			if (cneEntry != null && cneEntry.difficulties != null && cneEntry.difficulties.length > 0)
				out = [for (d in cneEntry.difficulties) if (d != null && d.trim().length > 0) d.trim()];
		}
		if (out == null || out.length == 0)
		{
			var wk:WeekData = (s.week >= 0 && s.week < WeekData.weeksList.length)
				? WeekData.weeksLoaded.get(WeekData.weeksList[s.week]) : null;
			if (wk != null && wk.difficulties != null && wk.difficulties.trim().length > 0)
			{
				out = [];
				for (part in wk.difficulties.trim().split(','))
				{
					var trimmed:String = part != null ? part.trim() : '';
					if (trimmed.length > 0) out.push(trimmed);
				}
			}
		}
		if (out == null || out.length == 0)
			out = Difficulty.defaultList.copy();

		_songRawDiffsCache.set(s, out);
		return out;
	}

	function getSongDiffCandidates(s:SongMetadata, primary:String):Array<{diff:String, slug:String}>
	{
		var pKey:String = primary != null ? primary : '';
		if (_songCandsCachePrimary != pKey)
		{
			_songCandsCache.clear();
			_songCandsCachePrimary = pKey;
		}
		var cached = _songCandsCache.get(s);
		if (cached != null) return cached;

		var raw:Array<String> = getRawSongDiffList(s);
		var out:Array<{diff:String, slug:String}> = [];
		var seen:Map<String, Bool> = new Map();
		function addCand(d:String)
		{
			if (d == null || d.length == 0) return;
			var k = Paths.formatToSongPath(d);
			if (k.length == 0 || seen.exists(k)) return;
			seen.set(k, true);
			out.push({diff: d, slug: k});
		}
		function addFromRawIfMatch(target:String)
		{
			if (target == null || target.length == 0) return;
			var tk = Paths.formatToSongPath(target);
			for (d in raw)
			{
				if (Paths.formatToSongPath(d) == tk)
				{
					addCand(d);
					break;
				}
			}
		}

		// prefer locked reference difficulty if this song actually has it
		addFromRawIfMatch(primary);
		// otherwise prefer this song's own default/Hard/first declared difficulty
		addFromRawIfMatch(Difficulty.getDefault());
		addFromRawIfMatch('Hard');
		for (d in raw) addCand(d);
		// final safety fallback
		for (d in SORT_FALLBACK_DIFFS) addCand(d);
		_songCandsCache.set(s, out);
		return out;
	}

	function resolveSongSortEntry(s:SongMetadata, primary:String, ?validSnapshot:Map<String, Float> = null):{stars:Float, diff:String}
	{
		if (s == null || s.isRandom) return {stars: -1.0, diff: primary};
		var cands = getSongDiffCandidates(s, primary);
		var keyPrefix = '${s.folder}|${s.songSlug}|';
		if (validSnapshot != null)
		{
			for (c in cands)
			{
				var starVal = validSnapshot.get(keyPrefix + c.slug);
				if (starVal != null)
				{
					_songResolvedSortDiff.set(s, c.diff);
					return {stars: starVal, diff: c.diff};
				}
			}
		}
		else
		{
			for (c in cands)
			{
				var st = SongDifficultyAnalyzer.getCached(s.folder, s.songName, c.diff);
				if (st != null && st.valid)
				{
					_songResolvedSortDiff.set(s, c.diff);
					return {stars: st.stars, diff: c.diff};
				}
			}
		}
		var fallbackDiff:String = cands.length > 0 ? cands[0].diff : primary;
		_songResolvedSortDiff.set(s, fallbackDiff);
		return {stars: -1.0, diff: fallbackDiff};
	}

	function getSongSortStars(s:SongMetadata, primary:String, ?validSnapshot:Map<String, Float> = null):Float
	{
		return resolveSongSortEntry(s, primary, validSnapshot).stars;
	}

	function queueDifficultyAnalysisForAllSongs(?explicitDiff:String = null)
	{
		SongDifficultyAnalyzer.clearQueue();
		_sortQueueCursor = 0;
		_sortQueuePhase = 0;
		_sortQueueDiff = (explicitDiff != null && explicitDiff.length > 0) ? explicitDiff : getSortPrimaryDiff();
		_songResolvedSortDiff.clear();
		_songCandsCache.clear();
		_songCandsCachePrimary = '';
		_lastAnalyzerRev = -1;
	}

	function pumpSortAnalysisQueue(maxPerFrame:Int)
	{
		if (_sortQueuePhase >= 2) return;
		if (SongDifficultyAnalyzer.pendingCount >= 8) return;
		var primary:String = (_sortQueueDiff != null && _sortQueueDiff.length > 0) ? _sortQueueDiff : getSortPrimaryDiff();
		var queuedNow = 0;
		var scannedNow = 0;
		while (_sortQueueCursor < allSongs.length && queuedNow < maxPerFrame && scannedNow < 24)
		{
			var s = allSongs[_sortQueueCursor++];
			scannedNow++;
			var cands = getSongDiffCandidates(s, primary);
			if (cands.length == 0) continue;
			if (_sortQueuePhase == 0)
			{
				if (SongDifficultyAnalyzer.getCached(s.folder, s.songName, cands[0].diff) == null)
				{
					SongDifficultyAnalyzer.requestAnalysis(s.folder, s.songName, cands[0].diff, false);
					queuedNow++;
				}
			}
			else
			{
				var p = SongDifficultyAnalyzer.getCached(s.folder, s.songName, cands[0].diff);
				if (p != null && !p.valid)
				{
					for (ci in 1...cands.length)
					{
						var existing = SongDifficultyAnalyzer.getCached(s.folder, s.songName, cands[ci].diff);
						if (existing != null)
						{
							if (existing.valid) break;
							continue;
						}
						var r = SongDifficultyAnalyzer.requestAnalysis(s.folder, s.songName, cands[ci].diff, false);
						queuedNow++;
						if (r == null || r.valid) break;
					}
				}
			}
		}
		if (_sortQueueCursor >= allSongs.length)
		{
			if (_sortQueuePhase == 0)
			{
				// wait for the primary pass to finish before chasing fallbacks for missing charts
				if (SongDifficultyAnalyzer.pendingCount == 0)
				{
					_sortQueuePhase = 1;
					_sortQueueCursor = 0;
				}
			}
			else
				_sortQueuePhase = 2;
		}
	}

	function selectSortMode(mode:String)
	{
		if (!_sortModes.contains(mode)) return;
		if (sortMode == mode)
		{
			if (mode == 'Difficulty')
				sortDesc = !sortDesc;
			else
				return;
		}
		else
		{
			sortMode = mode;
			if (mode == 'Difficulty')
				sortDesc = true;
		}

		ClientPrefs.data.freeplaySortMode = sortMode;
		ClientPrefs.data.freeplaySortDesc = sortDesc;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);

		if (sortMode == 'Difficulty')
		{
			var lockDiff:String = (!isCurrentRandom() && Difficulty.list != null && curDifficulty >= 0 && curDifficulty < Difficulty.list.length)
				? Difficulty.getString(curDifficulty, false)
				: getSortPrimaryDiff();
			queueDifficultyAnalysisForAllSongs(lockDiff);
		}
		else
		{
			SongDifficultyAnalyzer.clearQueue();
		}

		applySearchAndSort(true, mode == 'Difficulty');
		updateClassicSortButtons();
	}

	function isCurrentRandom():Bool
		return songs != null && curSelected >= 0 && curSelected < songs.length && songs[curSelected] != null && songs[curSelected].isRandom;

	function pickRandomSong(launchImmediately:Bool):Bool
	{
		if (songs == null || songs.length < 1) return false;
		var candidates:Array<Int> = [];
		for (i in 0...songs.length)
		{
			if (songs[i] != null && !songs[i].isRandom)
				candidates.push(i);
		}
		if (candidates.length == 0) return false;

		var pool:Array<Int> = candidates;
		if (candidates.length > 1)
		{
			var filtered:Array<Int> = [for (idx in candidates) if (songs[idx] != _lastRandomPicked && idx != curSelected) idx];
			if (filtered.length > 0) pool = filtered;
		}
		var pickedIdx:Int = pool[FlxG.random.int(0, pool.length - 1)];
		_lastRandomPicked = songs[pickedIdx];
		curSelected = pickedIdx;
		lerpSelected = pickedIdx;
		changeSelection(0, !launchImmediately);
		trimFreeplayIconCache(false);
		if (launchImmediately)
			return acceptSelectedSong();
		return true;
	}

	function jumpToSongEdge(toTop:Bool)
	{
		if (songs == null || songs.length < 1) return;
		var target:Int = toTop ? 0 : (songs.length - 1);
		if (curSelected == target) return;
		curSelected = target;
		lerpSelected = target;
		changeSelection(0, true);
		trimFreeplayIconCache(true);
	}

	@:access(backend.Paths)
	@:access(flixel.system.frontEnds.BitmapFrontEnd)
	function trimFreeplayIconCache(force:Bool = false)
	{
		if (!force && (++_iconTrimCounter < 12)) return;
		_iconTrimCounter = 0;

		var protected:Array<flixel.graphics.FlxGraphic> = [];
		var protectedBmps:Array<BitmapData> = [];
		if (_stateAlive && charCardIcon != null)
		{
			if (charCardIcon.graphic != null && !charCardIcon.graphic.isDestroyed)
			{
				protected.push(charCardIcon.graphic);
				if (charCardIcon.graphic.bitmap != null)
					protectedBmps.push(charCardIcon.graphic.bitmap);
			}
			if (charCardIcon.frames != null && charCardIcon.frames.parent != null && !charCardIcon.frames.parent.isDestroyed)
			{
				protected.push(charCardIcon.frames.parent);
				if (charCardIcon.frames.parent.bitmap != null)
					protectedBmps.push(charCardIcon.frames.parent.bitmap);
			}
		}
		if (iconGroup != null && iconGroup.members != null)
		{
			for (ic in iconGroup.members)
				if (ic != null && ic.graphic != null)
				{
					protected.push(ic.graphic);
					if (ic.graphic.bitmap != null)
						protectedBmps.push(ic.graphic.bitmap);
				}
		}

		var removed = 0;
		var iconKeys:Array<String> = [];
		for (k in Paths.currentTrackedAssets.keys())
		{
			if (k != null && k.indexOf('icon-face') < 0
				&& (k.indexOf('icons/') >= 0 || k.indexOf('icons\\') >= 0
					|| StringTools.startsWith(k, '__diskicon::') || StringTools.startsWith(k, '__iconfit::')
					|| StringTools.startsWith(k, '__cnebake::')))
				iconKeys.push(k);
		}
		if (force || iconKeys.length > 28)
		{
			var targetRemove:Int = force ? iconKeys.length : (iconKeys.length - 20);
			for (k in iconKeys)
			{
				if (removed >= targetRemove) break;
				var g = Paths.currentTrackedAssets.get(k);
				if (g == null || protected.contains(g)) continue;
				Paths.currentTrackedAssets.remove(k);
				Paths.localTrackedAssets.remove(k);
				Paths.destroyGraphic(g);
				removed++;
			}
		}

		// also evict Codename engine HealthIcon textures cached directly in FlxG.bitmap & CodenameAssets.bitmapCache
		if (FlxG.bitmap != null && FlxG.bitmap._cache != null)
		{
			var cneKeys:Array<String> = [];
			for (k in FlxG.bitmap._cache.keys())
			{
				if (k != null && !Paths.currentTrackedAssets.exists(k) && k.indexOf('icon-face') < 0
					&& (k.indexOf('/icons/') >= 0 || k.indexOf('\\icons\\') >= 0))
					cneKeys.push(k);
			}
			if (force || cneKeys.length > 16)
			{
				var cneRem = 0;
				var cneTarget:Int = force ? cneKeys.length : (cneKeys.length - 10);
				for (k in cneKeys)
				{
					if (cneRem >= cneTarget) break;
					var g = FlxG.bitmap._cache.get(k);
					if (g == null || protected.contains(g)) continue;
					Paths.destroyGraphic(g);
					cneRem++;
					removed++;
				}
			}
		}
		removed += backend.CNECompact.evictIconBitmaps(protectedBmps);

		// FreeplayState.destroy() runs GC/compact once right after trimFreeplayIconCache(true);
		// never run duplicate stop-the-world Gc.run(true)/Gc.compact here.
	}

	function cycleSortMode()
	{
		var idx:Int = _sortModes.indexOf(sortMode);
		var nextMode:String = _sortModes[(idx + 1) % _sortModes.length];
		selectSortMode(nextMode);
	}

	function applySearchFilter(query:String)
	{
		_searchQuery = query != null ? query : '';
		applySearchAndSort(true, _searchQuery.trim().length > 0);
	}

	static function getSearchMatchRank(s:SongMetadata, q:String):Int
	{
		var sn = s.songName.toLowerCase();
		if (sn == q) return 0;
		if (sn.startsWith(q)) return 1;
		if (sn.contains(q)) return 2;
		return 3;
	}

	function applySearchAndSort(refreshSelection:Bool = true, resetSelectionToTop:Bool = false):Void
	{
		var prevSong:SongMetadata = (songs.length > 0 && curSelected >= 0 && curSelected < songs.length) ? songs[curSelected] : null;
		var q:String = _searchQuery != null ? _searchQuery.trim().toLowerCase() : '';
		var rankMap:Map<SongMetadata, Int> = null;
		hideAllVisibleRows();

		if (q.length == 0 && !favoritesOnly)
		{
			songs = allSongs.copy();
		}
		else
		{
			songs = [];
			if (q.length > 0) rankMap = new Map();
			for (s in allSongs)
			{
				if (favoritesOnly && !ClientPrefs.isSongFavorited(s.folder, s.songName))
					continue;
				if (q.length == 0
					|| s.songName.toLowerCase().contains(q)
					|| s.songCharacter.toLowerCase().contains(q)
					|| (s.folder != null && s.folder.toLowerCase().contains(q)))
				{
					songs.push(s);
					if (rankMap != null) rankMap.set(s, getSearchMatchRank(s, q));
				}
			}
		}

		// apply active sort mode (with search relevance tier prioritized when searching)
		switch (sortMode)
		{
			case 'A-Z':
				songs.sort((a, b) -> {
					if (rankMap != null)
					{
						var rDiff:Int = rankMap.get(a) - rankMap.get(b);
						if (rDiff != 0) return rDiff;
					}
					var an = a.songName.toLowerCase();
					var bn = b.songName.toLowerCase();
					if (an < bn) return -1;
					if (an > bn) return 1;
					return a.originalOrder - b.originalOrder;
				});
			case 'Difficulty':
				var sortPrimary:String = (_sortQueueDiff != null && _sortQueueDiff.length > 0) ? _sortQueueDiff : getSortPrimaryDiff();
				// single mutex lock snapshot -> O(1) lookup for 1,100+ songs with 0 disk I/O & 0 freeze
				var validSnap:Map<String, Float> = SongDifficultyAnalyzer.snapshotValidStars();
				var starCentiMap:Map<SongMetadata, Int> = new Map();
				for (ss in songs)
				{
					var stVal:Float = getSongSortStars(ss, sortPrimary, validSnap);
					starCentiMap.set(ss, stVal < 0 ? -1 : Math.round(stVal * 100.0));
				}
				songs.sort((a, b) -> {
					if (rankMap != null)
					{
						var rDiff:Int = rankMap.get(a) - rankMap.get(b);
						if (rDiff != 0) return rDiff;
					}
					var ia:Int = starCentiMap.get(a);
					var ib:Int = starCentiMap.get(b);
					// Keep unanalyzed songs at bottom regardless of direction
					if (ia < 0 && ib < 0) return a.originalOrder - b.originalOrder;
					if (ia < 0) return 1;
					if (ib < 0) return -1;
					// Strict total order on exact 2-decimal centistars shown on screen
					if (ia != ib)
						return sortDesc ? (ib - ia) : (ia - ib);
					return a.originalOrder - b.originalOrder;
				});
			default: // 'Mod List'
				songs.sort((a, b) -> {
					if (rankMap != null)
					{
						var rDiff:Int = rankMap.get(a) - rankMap.get(b);
						if (rDiff != 0) return rDiff;
					}
					return a.originalOrder - b.originalOrder;
				});
		}

		if (songs.length >= 2 && _randomEntry != null)
			songs.unshift(_randomEntry);

		if (resetSelectionToTop)
		{
			curSelected = (songs.length >= 2 && songs[0].isRandom) ? 1 : 0;
		}
		else
		{
			var newIdx:Int = (prevSong != null) ? songs.indexOf(prevSong) : -1;
			curSelected = (newIdx >= 0) ? newIdx : 0;
		}
		lerpSelected = curSelected;

		if (noSearchResultsText != null)
		{
			noSearchResultsText.text = (favoritesOnly && q.length == 0)
				? Language.getPhrase('freeplay_no_favorites', 'NO FAVORITE SONGS YET\nPress F to add favorites!')
				: Language.getPhrase('freeplay_no_songs_found', 'NO SONGS FOUND');
			noSearchResultsText.visible = (songs.length == 0);
		}
		if (refreshSelection && songs.length > 0)
			changeSelection(0, false);
		updateFavoritesFilterPill();
		refreshFavoriteCard(true);
		updateTexts(0);
		trimFreeplayIconCache(true);
	}

	function countFavoritesInScope():Int
	{
		var cnt = 0;
		for (s in allSongs)
			if (s != null && !s.isRandom && ClientPrefs.isSongFavorited(s.folder, s.songName)) cnt++;
		return cnt;
	}

	function updateFavoritesFilterPill()
	{
		if (favFilterBG == null || favFilterText == null) return;
		var cnt:Int = countFavoritesInScope();
		var sig = '$cnt|${favoritesOnly ? 1 : 0}';
		if (sig == _lastFavFilterSig) return;
		_lastFavFilterSig = sig;
		var gfx = favoritesOnly
			? online.OnlineUiKit.getPanelGraphic(82, 34, 0x78F43F5E, 17, 0xDCFB7185, 1.4, false)
			: online.OnlineUiKit.getPanelGraphic(82, 34, 0x4D111827, 17, (cnt > 0 ? 0x80FB7185 : 0x52FFFFFF), 1.0, false);
		if (gfx != null && Paths.isGraphicValid(gfx)) favFilterBG.loadGraphic(gfx);
		if (favFilterHeart != null)
			setGfx(favFilterHeart, heartGfx(22, favoritesOnly || cnt > 0, true));
		favFilterText.text = '$cnt';
		favFilterText.color = favoritesOnly ? 0xFFFFFFFF : (cnt > 0 ? 0xFFFFE4E6 : 0xFFB0B0B0);
	}

	function toggleFavoritesFilter()
	{
		favoritesOnly = !favoritesOnly;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
		applySearchAndSort(true, true);
		updateFavoritesFilterPill();
	}

	function trackCardGfx(bmp:openfl.display.BitmapData):FlxGraphic
	{
		if (bmp == null) return null;
		var g = FlxGraphic.fromBitmapData(bmp, false, null, false);
		if (g != null && Paths.isGraphicValid(g))
		{
			g.persist = true;
			_cardBlurGfxs.push(g);
			return g;
		}
		try { bmp.dispose(); } catch (_:Dynamic) {}
		return null;
	}

	function buildCardBlurBackdrop()
	{
		if (bg == null || bg.graphic == null || bg.graphic.bitmap == null || !bg.graphic.bitmap.readable || bg.graphic.bitmap.image == null || mobile.StorageUtil.isUltraLowRamDevice())
			return;
		try
		{
			var src = bg.graphic.bitmap;
			var bw = 160;
			var bh = 90;
			var raw = new openfl.display.BitmapData(bw, bh, false, 0xFF808080);
			var m = new openfl.geom.Matrix();
			var sc = Math.max(bw / Math.max(1.0, src.width), bh / Math.max(1.0, src.height));
			m.scale(sc, sc);
			m.translate((bw - src.width * sc) * 0.5, (bh - src.height * sc) * 0.5);
			raw.draw(src, m, null, null, null, true);
			_cardBlurBackdrop = online.OnlineUiKit.fastSeparableFrostedBlur(raw, 7, 4, 1.0);
			raw.dispose();
		}
		catch (_:Dynamic) {}
	}

	function getCachedBlurSlice(cache:Map<Int, FlxGraphic>, sx:Float, sy:Float, w:Int, h:Int, radius:Float):FlxGraphic
	{
		if (_cardBlurBackdrop == null) return null;
		var key = Std.int(Math.round(sy)) * 1000 + h;
		var g = cache.get(key);
		if (g != null && !g.isDestroyed) return g;
		var bmp = online.OnlineUiKit.buildBlurredSliceBitmap(_cardBlurBackdrop, sx, sy, w, h, radius);
		g = trackCardGfx(bmp);
		if (g != null) cache.set(key, g);
		return g;
	}

	function syncCardBlurTint()
	{
		var curTint:Int = (bg != null) ? (bg.color & 0xFFFFFF) : 0xFFFFFF;
		if (curTint == _lastCardBlurTint) return;
		_lastCardBlurTint = curTint;
		if (topBarBlur != null) topBarBlur.color = curTint;
		if (scoreCardBlur != null) scoreCardBlur.color = curTint;
		if (favCardBlur != null) favCardBlur.color = curTint;
		if (charCardBlur != null) charCardBlur.color = curTint;
		if (_replayPreviewCard != null) _replayPreviewCard.setGlassTint(curTint);
	}

	function refreshFavoriteCard(force:Bool = false)
	{
		if (favCardBG == null) return;
		var hideCard:Bool = (player != null && player.playingMusic) || isCurrentRandom() || songs.length == 0 || curSelected < 0 || curSelected >= songs.length;
		for (o in ([favCardBG, favCardHeart, favCardValue] : Array<flixel.FlxBasic>))
			if (o != null) o.visible = o.active = !hideCard;
		if (hideCard) return;

		var s:SongMetadata = songs[curSelected];
		var isFav:Bool = ClientPrefs.isSongFavorited(s.folder, s.songName);
		var stateInt:Int = isFav ? 1 : 0;
		if (!force && stateInt == _lastFavCardState) return;
		_lastFavCardState = stateInt;

		var bgGfx = isFav ? _favCardActiveGfx : _favCardIdleGfx;
		if (bgGfx != null && Paths.isGraphicValid(bgGfx)) favCardBG.loadGraphic(bgGfx);
		if (favCardHeart != null) setGfx(favCardHeart, heartGfx(20, isFav, true));
		if (favCardValue != null)
		{
			#if mobile
			favCardValue.text = isFav
				? Language.getPhrase('freeplay_favorited', 'SAVED')
				: Language.getPhrase('freeplay_favorite_lbl', 'FAVORITE');
			#else
			favCardValue.text = isFav ? 'Saved [F]' : 'Favorite [F]';
			#end
			favCardValue.color = isFav ? 0xFFFFFFFF : 0xFFFFF1F2;
		}
	}

	function layoutFavoriteCard(cardX:Float, targetY:Float):Float
	{
		if (favCardBG == null) return targetY;
		var px:Float = cardX + 16;
		if (Math.abs(targetY - _lastFavCardY) > 0.25 || Math.abs(px - favCardBG.x) > 0.25)
		{
			_lastFavCardY = targetY;
			favCardBG.setPosition(px, targetY);
			if (favCardHeart != null) favCardHeart.setPosition(px + 10, targetY + 8);
			if (favCardValue != null) favCardValue.setPosition(px + 35, targetY + 11);
		}
		refreshFavoriteCard(false);
		return targetY;
	}

	function toggleCurrentSongFavorite()
	{
		if (isCurrentRandom() || songs.length == 0 || curSelected < 0 || curSelected >= songs.length) return;
		var s:SongMetadata = songs[curSelected];
		var nowFav:Bool = ClientPrefs.toggleFavoriteSong(s.folder, s.songName);
		try
		{
			var snd = FlxG.sound.play(Paths.sound(nowFav ? 'confirmMenu' : 'scrollMenu'), nowFav ? 0.55 : 0.45);
			#if (FLX_PITCH && !mobile)
			if (snd != null) snd.pitch = nowFav ? 1.24 : 0.88;
			#end
		}
		catch (_:Dynamic) {}

		if (favCardHeart != null && !ClientPrefs.data.reduceMotion)
		{
			if (_favPopTween != null) { _favPopTween.cancel(); _favPopTween = null; }
			favCardHeart.scale.set(nowFav ? 1.38 : 0.78, nowFav ? 1.38 : 0.78);
			_favPopTween = FlxTween.tween(favCardHeart.scale, {x: 1.0, y: 1.0}, 0.26, {ease: FlxEase.backOut});
		}

		updateFavoritesFilterPill();
		refreshFavoriteCard(true);
		if (favoritesOnly && !nowFav)
			applySearchAndSort(true, false);
		else
			updateTexts(0);
	}

	function updateClassicSortButtons()
	{
		if (sortBtnBGs.length < 3) return;
		var key = '$sortMode|$sortDesc|${SongDifficultyAnalyzer.pendingCount > 0 ? 1 : 0}';
		if (key == _lastClassicSortKey) return;
		_lastClassicSortKey = key;

		for (i in 0..._sortModes.length)
		{
			var active = (_sortModes[i] == sortMode);
			sortBtnBGs[i].alpha = active ? 1.0 : 0.001;
			sortBtnTexts[i].color = active ? FlxColor.WHITE : 0xFFB4C0D7;
			var lbl:String = switch (_sortModes[i])
			{
				case 'Mod List': Language.getPhrase('freeplay_sort_modlist', 'Mod List');
				case 'Difficulty':
					var baseLbl:String = Language.getPhrase('freeplay_sort_difficulty', 'Diff');
					active ? (baseLbl + (sortDesc ? ' v' : ' ^')) : baseLbl;
				default: Language.getPhrase('freeplay_sort_az', 'A-Z');
			};
			sortBtnTexts[i].text = lbl;
		}
	}

	function updateClassicStarDisplay(allowQueueRequest:Bool = true)
	{
		if (starText == null || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;

		var s:SongMetadata = songs[curSelected];
		if (s.isRandom)
		{
			if (_lastClassicStarKey != '__RANDOM__')
			{
				_lastClassicStarKey = '__RANDOM__';
				if (starIconSpr != null) starIconSpr.visible = false;
				starText.visible = false;
				if (starTierText != null) starTierText.visible = false;
				positionHighscore();
			}
			return;
		}
		if (starIconSpr != null) starIconSpr.visible = true;
		starText.visible = true;

		var diffName:String = Difficulty.getString(curDifficulty, false);
		var activeVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		var rev:Int = SongDifficultyAnalyzer.completedRevision;
		var key = '${s.folder}|${s.songName}|$diffName|$activeVt|${allowQueueRequest ? 1 : 0}';
		if (key == _lastClassicStarKey && rev == _lastClassicStarRev)
			return;
		var stats = allowQueueRequest
			? SongDifficultyAnalyzer.requestAnalysis(s.folder, s.songName, diffName, true, activeVt)
			: SongDifficultyAnalyzer.getCached(s.folder, s.songName, diffName, activeVt);
		_lastClassicStarKey = key;
		_lastClassicStarRev = rev;

		if (stats != null && stats.valid)
		{
			var tier = SongDifficultyAnalyzer.getTierInfo(stats.stars);
			setGfx(starIconSpr, starGfx(16, tier.color));
			var starNum:String = SongDifficultyAnalyzer.formatStars(stats.stars);
			var hasExtraKeys = (stats.keyCount != 4 && stats.keyCount > 0);
			starText.size = hasExtraKeys ? 16 : 18;
			starText.text = hasExtraKeys ? '$starNum ${stats.keyCount}K' : starNum;
			starText.color = tier.color;
			if (starTierText != null)
			{
				starTierText.visible = true;
				starTierText.text = tier.label;
				starTierText.color = tier.color;
			}
		}
		else
		{
			setGfx(starIconSpr, starGfx(16, 0xFF94A3B8));
			starText.size = 18;
			starText.text = (stats != null && !stats.valid) ? '--' : '...';
			starText.color = 0xFF94A3B8;
			if (starTierText != null)
			{
				starTierText.visible = false;
				starTierText.text = '';
			}
		}
		positionHighscore();
	}

	override public function openSubState(SubState:flixel.FlxSubState)
	{
		if (SubState != null && hudCam != null
			&& !Std.isOfType(SubState, online.substates.OnlineCharacterSelectSubState)
			&& !Std.isOfType(SubState, substates.StickerTransitionSubState))
		{
			SubState.cameras = [hudCam];
		}
		super.openSubState(SubState);
	}

	inline function syncZoomedBackground()
	{
		if (bg == null) return;
		var z = Math.max(0.5, FlxG.camera.zoom);
		if (Math.abs(z - _lastBgZoom) > 0.0004)
		{
			_lastBgZoom = z;
			bg.scale.set(_bgBaseScaleX / z, _bgBaseScaleY / z);
		}
	}

	function refreshSoloCharacterCard(forceReload:Bool = false)
	{
		if (charCardBG == null || _refreshingCharCard) return;
		_refreshingCharCard = true;
		try {
		var curSkin = online.OnlineManager.getSkin().trim();
		var iconDamaged:Bool = (charCardIcon != null && (charCardIcon.graphic == null || charCardIcon.graphic.isDestroyed || !Paths.isGraphicValid(charCardIcon.graphic)
			|| (charCardIcon.graphic.key != null && charCardIcon.graphic.key.indexOf('flixel/images/logo/default') >= 0)));
		if (!forceReload && !iconDamaged && curSkin == _lastCharCardSkin)
		{
			_refreshingCharCard = false;
			return;
		}
		_lastCharCardSkin = curSkin;

		var dispName:String = (curSkin.length > 0)
			? curSkin
			: Language.getPhrase('freeplay_character_default', 'Default');
		#if mobile
		if (dispName.length > 15) dispName = dispName.substr(0, 14) + '..';
		if (charCardValue != null)
		{
			charCardValue.text = dispName;
			charCardValue.color = (curSkin.length > 0) ? 0xFFF0F9FF : FlxColor.WHITE;
		}
		#else
		if (dispName.length > 10) dispName = dispName.substr(0, 9) + '..';
		if (charCardValue != null)
		{
			charCardValue.text = dispName + ' [TAB]';
			charCardValue.color = (curSkin.length > 0) ? 0xFFF0F9FF : FlxColor.WHITE;
		}
		#end

		if (charCardIcon != null)
		{
			var applied = false;
			if (curSkin.length > 0)
			{
				#if sys
				try
				{
					var src = online.OnlineCharPreviewUtil.findSkinSourceAnywhere(curSkin, '');
					var iconKey:String = curSkin;
					if (src != null && src.kind == 'vanilla')
					{
						var prevBypass:Bool = Paths.bypassMods;
						var prevMod:String = Mods.currentModDirectory;
						Paths.bypassMods = true;
						Mods.currentModDirectory = '';
						for (baseDir in ['assets/shared/characters/', 'assets/base_game/shared/characters/', 'assets/full_game/shared/characters/'])
						{
							var vp = baseDir + src.actualId + '.json';
							if (sys.FileSystem.exists(vp))
							{
								try
								{
									var cj:Dynamic = Json.parse(backend.CoolUtil.stripBom(sys.io.File.getContent(vp)));
									if (cj != null && cj.healthicon != null) iconKey = Std.string(cj.healthicon);
								}
								catch (_:Dynamic) {}
								break;
							}
						}
						try { charCardIcon.changeIcon(iconKey, true); applied = true; } catch (_:Dynamic) {}
						Paths.bypassMods = prevBypass;
						Mods.currentModDirectory = prevMod;
					}
					else if (src != null && src.rootDir != null && src.rootDir.length > 0)
					{
						if (src.defPath != null && sys.FileSystem.exists(src.defPath))
						{
							try
							{
								var rawDef:String = backend.CoolUtil.stripBom(sys.io.File.getContent(src.defPath));
								if (src.kind == 'codename')
								{
									var icRe = ~/\bicon\s*=\s*["']([^"']+)["']/i;
									if (icRe.match(rawDef)) iconKey = icRe.matched(1).trim();
								}
								else
								{
									var cj:Dynamic = Json.parse(rawDef);
									if (cj != null)
									{
										if (cj.healthicon != null) iconKey = Std.string(cj.healthicon);
										else if (cj.healthIcon != null && cj.healthIcon.id != null) iconKey = Std.string(cj.healthIcon.id);
									}
								}
							}
							catch (_:Dynamic) {}
						}
						var icPath = online.OnlineCharPreviewUtil.resolveSkinIconPath(src.rootDir, src.kind, iconKey);
						if (icPath != null)
						{
							charCardIcon.changeIcon(iconKey, true, 'disk::' + icPath);
							applied = true;
						}
						else if (iconKey != curSkin)
						{
							try { charCardIcon.changeIcon(iconKey, true); applied = true; } catch (_:Dynamic) {}
						}
					}
				}
				catch (_:Dynamic) {}
				#end
				if (!applied)
				{
					try { charCardIcon.changeIcon(curSkin, true); applied = true; } catch (_:Dynamic) {}
				}
			}
			if (!applied)
			{
				try { charCardIcon.changeIcon('bf', true); } catch (_:Dynamic) {}
			}
			var icMax = Math.max(1.0, Math.max(charCardIcon.frameWidth, charCardIcon.frameHeight));
			var icSc = Math.min(0.24, 24.0 / icMax);
			charCardIcon.scale.set(icSc, icSc);
			charCardIcon.updateHitbox();
			charCardIcon.origin.set(charCardIcon.frameWidth * 0.5, charCardIcon.frameHeight * 0.5);
			charCardIcon.offset.set(0.5 * (charCardIcon.frameWidth - charCardIcon.width), 0.5 * (charCardIcon.frameHeight - charCardIcon.height));
			layoutCharacterCard(FlxG.width - SCORE_CARD_W - SCORE_CARD_MARGIN, (_lastCharCardY > 0 ? _lastCharCardY : 191));
		}
		} catch (e:Dynamic) { _refreshingCharCard = false; throw e; }
		_refreshingCharCard = false;
	}

	function layoutCharacterCard(cardX:Float, targetY:Float)
	{
		if (charCardBG == null) return;
		var hideCard:Bool = isPickerSelectMode() || isCurrentRandom() || (player != null && player.playingMusic);
		var px:Float = cardX + 188;

		if (Math.abs(targetY - _lastCharCardY) > 0.25 || Math.abs(px - charCardBG.x) > 0.25)
		{
			_lastCharCardY = targetY;
			charCardBG.setPosition(px, targetY);
			if (charCardValue != null) charCardValue.setPosition(px + 36, targetY + 11);
		}
		if (charCardIcon != null)
		{
			if (!_refreshingCharCard && (charCardIcon.graphic == null || charCardIcon.graphic.isDestroyed || !Paths.isGraphicValid(charCardIcon.graphic)
				|| (charCardIcon.graphic.key != null && charCardIcon.graphic.key.indexOf('flixel/images/logo/default') >= 0)))
				refreshSoloCharacterCard(true);

			charCardIcon.setPosition(
				Math.round(px + 8 + (24 - charCardIcon.width) * 0.5),
				Math.round(targetY + (36 - charCardIcon.height) * 0.5)
			);
		}

		for (o in ([charCardBG, charCardIcon, charCardValue] : Array<flixel.FlxBasic>))
		{
			if (o != null) o.visible = o.active = !hideCard;
		}
		if (_replayPreviewCard != null)
		{
			_replayPreviewCard.setPosition(SCORE_CARD_MARGIN, 66);
			_replayPreviewCard.setHostHidden(isPickerSelectMode() || (player != null && player.playingMusic));
		}
		layoutAlbumArt(cardX, targetY + 36 + 28);
	}

	function clearAlbumArtGraphics()
	{
		if (albumArtSpr != null) { albumArtSpr.visible = false; }
		if (albumTitleSpr != null) { albumTitleSpr.visible = false; }
		if (_albumArtOwnedGfx != null) { Paths.destroyGraphic(_albumArtOwnedGfx); _albumArtOwnedGfx = null; }
		if (_albumTitleOwnedGfx != null) { Paths.destroyGraphic(_albumTitleOwnedGfx); _albumTitleOwnedGfx = null; }
	}

	function buildFramedAlbumBitmap(src:openfl.display.BitmapData, artSz:Int = 212):openfl.display.BitmapData
	{
		var border = 6;
		var pad = 20;
		var inner:Int = artSz + border * 2;
		var full:Int = inner + pad * 2;
		var out = new openfl.display.BitmapData(full, full, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		g.beginFill(0x000000, 0.34);
		g.drawRoundRect(pad + 4, pad + 8, inner, inner, 18, 18);
		g.endFill();
		g.beginFill(0x000000, 0.20);
		g.drawRoundRect(pad + 1, pad + 4, inner + 6, inner + 6, 22, 22);
		g.endFill();
		g.beginFill(0xF8FAFC, 0.96);
		g.drawRoundRect(pad, pad, inner, inner, 16, 16);
		g.endFill();
		out.draw(sh, null, null, null, null, true);

		// Clip & draw scaled album cover inside rounded mask
		var cover = new openfl.display.BitmapData(artSz, artSz, true, 0x00000000);
		var mat = new openfl.geom.Matrix();
		var sc = Math.max(artSz / Math.max(1, src.width), artSz / Math.max(1, src.height));
		mat.scale(sc, sc);
		mat.translate((artSz - src.width * sc) * 0.5, (artSz - src.height * sc) * 0.5);
		cover.draw(src, mat, null, null, null, true);

		var maskSh = new openfl.display.Shape();
		maskSh.graphics.beginFill(0xFFFFFF, 1.0);
		maskSh.graphics.drawRoundRect(0, 0, artSz, artSz, 11, 11);
		maskSh.graphics.endFill();
		var maskBmp = new openfl.display.BitmapData(artSz, artSz, true, 0x00000000);
		maskBmp.draw(maskSh, null, null, null, null, true);
		cover.copyPixels(cover, cover.rect, new openfl.geom.Point(0, 0), maskBmp, new openfl.geom.Point(0, 0), false);
		maskBmp.dispose();

		var pasteM = new openfl.geom.Matrix();
		pasteM.translate(pad + border, pad + border);
		out.draw(cover, pasteM, null, null, null, true);
		cover.dispose();
		return out;
	}

	function refreshAlbumArt()
	{
		if (albumArtSpr == null) return;
		var hide:Bool = modchartSelectMode || (player != null && player.playingMusic) || isCurrentRandom() || curSelected < 0 || curSelected >= songs.length;
		if (hide)
		{
			_albumHasArt = false;
			if (albumArtSpr != null) albumArtSpr.visible = false;
			if (albumTitleSpr != null) albumTitleSpr.visible = false;
			return;
		}
		var sel = songs[curSelected];
		if (sel == null || sel.folder == null || sel.folder.length == 0)
		{
			_albumHasArt = false;
			albumArtSpr.visible = false;
			if (albumTitleSpr != null) albumTitleSpr.visible = false;
			return;
		}
		var activeVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
		var info = backend.VSliceModCompat.resolveSongAlbumArt(sel.folder, sel.songName, activeVt);
		if (info == null || info.artPath == null)
		{
			_albumHasArt = false;
			_albumCurrentKey = '';
			albumArtSpr.visible = false;
			if (albumTitleSpr != null) albumTitleSpr.visible = false;
			return;
		}
		var key:String = info.artPath + '|' + (info.titlePngPath != null ? info.titlePngPath : '');
		if (key != _albumCurrentKey)
		{
			_albumCurrentKey = key;
			clearAlbumArtGraphics();
			_albumTitleOffX = info.titleOffsetX;
			_albumTitleOffY = info.titleOffsetY;
			#if sys
			try
			{
				var rawArt = openfl.display.BitmapData.fromFile(info.artPath);
				if (rawArt != null && rawArt.width > 0 && rawArt.height > 0)
				{
					var framed = buildFramedAlbumBitmap(rawArt, 212);
					rawArt.dispose();
					_albumArtOwnedGfx = FlxGraphic.fromBitmapData(framed, false, null, false);
					if (_albumArtOwnedGfx != null) _albumArtOwnedGfx.persist = true;
					albumArtSpr.loadGraphic(_albumArtOwnedGfx);
					albumArtSpr.antialiasing = true;
					albumArtSpr.updateHitbox();
					_albumBaseScale = 1.0;
					_albumHasArt = true;
				}
				if (_albumHasArt && info.titlePngPath != null && albumTitleSpr != null)
				{
					var rawTitle = openfl.display.BitmapData.fromFile(info.titlePngPath);
					if (rawTitle != null && rawTitle.width > 0 && rawTitle.height > 0)
					{
						_albumTitleOwnedGfx = FlxGraphic.fromBitmapData(rawTitle, false, null, false);
						if (_albumTitleOwnedGfx != null) _albumTitleOwnedGfx.persist = true;
						var loadedXml = false;
						if (info.titleXmlPath != null)
						{
							try
							{
								var xmlTxt = sys.io.File.getContent(info.titleXmlPath);
								albumTitleSpr.frames = flixel.graphics.frames.FlxAtlasFrames.fromSparrow(_albumTitleOwnedGfx, xmlTxt);
								if (albumTitleSpr.frames != null && albumTitleSpr.frames.frames.length > 0)
								{
									var pref:String = albumTitleSpr.frames.frames[0].name;
									// Strip trailing 4 digits for clean prefix
									if (pref.length > 4)
									{
										var tail = pref.substr(pref.length - 4);
										if (~/^\d{4}$/.match(tail)) pref = pref.substr(0, pref.length - 4);
									}
									albumTitleSpr.animation.addByPrefix('idle', pref, 24, true);
									albumTitleSpr.animation.play('idle', true);
									loadedXml = true;
								}
							}
							catch (_:Dynamic) {}
						}
						if (!loadedXml)
							albumTitleSpr.loadGraphic(_albumTitleOwnedGfx);
						albumTitleSpr.antialiasing = true;
						var maxTw = 228.0;
						_albumTitleBaseScale = (albumTitleSpr.frameWidth > 0) ? Math.min(1.0, maxTw / albumTitleSpr.frameWidth) : 1.0;
						albumTitleSpr.scale.set(_albumTitleBaseScale, _albumTitleBaseScale);
						albumTitleSpr.updateHitbox();
					}
				}
			}
			catch (_:Dynamic)
			{
				_albumHasArt = false;
			}
			#end
			if (_albumHasArt)
			{
				if (_albumPopTween != null) { try { _albumPopTween.cancel(); } catch (_:Dynamic) {} _albumPopTween = null; }
				albumArtSpr.scale.set(_albumBaseScale * 0.88, _albumBaseScale * 0.88);
				if (albumTitleSpr != null && _albumTitleOwnedGfx != null)
					albumTitleSpr.scale.set(_albumTitleBaseScale * 0.88, _albumTitleBaseScale * 0.88);
				_albumPopTween = FlxTween.num(0.88, 1.0, 0.22, { ease: FlxEase.backOut, onComplete: function(_) { _albumPopTween = null; } }, function(v:Float)
				{
					if (albumArtSpr != null) albumArtSpr.scale.set(_albumBaseScale * v, _albumBaseScale * v);
					if (albumTitleSpr != null && _albumTitleOwnedGfx != null) albumTitleSpr.scale.set(_albumTitleBaseScale * v, _albumTitleBaseScale * v);
				});
			}
		}
		var cardX:Float = FlxG.width - SCORE_CARD_W - SCORE_CARD_MARGIN;
		var cardBottom:Float = (_lastCharCardY > 0 ? _lastCharCardY : 194) + 52 + 22;
		layoutAlbumArt(cardX, cardBottom);
	}

	function layoutAlbumArt(cardX:Float, targetY:Float)
	{
		if (albumArtSpr == null) return;
		var hide:Bool = !_albumHasArt || modchartSelectMode || (player != null && player.playingMusic) || isCurrentRandom();
		albumArtSpr.visible = !hide;
		if (albumTitleSpr != null) albumTitleSpr.visible = !hide && (_albumTitleOwnedGfx != null);
		if (hide) return;

		var cx = cardX + SCORE_CARD_W * 0.5;
		var artY = Math.min(targetY, FlxG.height - 305);
		albumArtSpr.x = Math.round(cx - albumArtSpr.width * 0.5);
		albumArtSpr.y = Math.round(artY);
		if (albumTitleSpr != null && _albumTitleOwnedGfx != null)
		{
			albumTitleSpr.x = Math.round(cx - albumTitleSpr.width * 0.5 + _albumTitleOffX);
			albumTitleSpr.y = Math.round(artY + albumArtSpr.height - 62 + _albumTitleOffY);
		}
	}

	function openSoloCharacterSelector()
	{
		if (isPickerSelectMode() || (player != null && player.playingMusic) || subState != null)
			return;
		backend.ui.PsychUIInputText.focusOn = null;
		persistentUpdate = false;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
		openSubState(new online.substates.OnlineCharacterSelectSubState(function(_:String)
		{
			refreshSoloCharacterCard(true);

		}));
	}

	override function closeSubState()
	{
		changeSelection(0, false);
		persistentUpdate = true;
		super.closeSubState();
	}

	public function addSong(songName:String, weekNum:Int, songCharacter:String, color:Int)
	{
		songs.push(new SongMetadata(songName, weekNum, songCharacter, color));
	}

	function weekIsLocked(name:String):Bool
	{
		var leWeek:WeekData = WeekData.weeksLoaded.get(name);
		return WeekData.isWeekLocked(leWeek);
	}

	var instPlaying:Int = -1;
	public static var vocals:FlxSound = null;
	public static var opponentVocals:FlxSound = null;
	var holdTime:Float = 0;
	#if mobile
	var swipeActive:Bool = false;
	var swipeLastY:Float = 0;
	var swipeAccumY:Float = 0;
	var touchZoomHold:Bool = false;
	var touchZoomHoldTime:Float = 0.0;
	#end

	var stopMusicPlay:Bool = false;
	var _launchingWithTransition:Bool = false;
	override function update(elapsed:Float)
	{
		if(WeekData.weeksList.length < 1 || allSongs == null || allSongs.length < 1 || player == null)
			return;
		if (_launchingWithTransition)
		{
			super.update(elapsed);
			return;
		}

		#if sys
		pollAsyncIcons();
		#end
		if (!_selectionSettled && !player.playingMusic)
		{
			_selectionSettleTimer -= elapsed;
			if (_selectionSettleTimer <= 0)
				ensureSelectionSettled();
		}

		pollAsyncInstPreview(elapsed);
		online.competitive.CompetitiveClient.pollMainCallbacks();
		var pendingRankPop = online.competitive.CompetitiveClient.pendingPopup;
		if (pendingRankPop != null && !pendingRankPop.submitting)
		{
			online.competitive.CompetitiveClient.pendingPopup = null;
			if (pendingRankPop.ranked)
			{
				var gFP:Int = Math.floor(pendingRankPop.gainedPoints);
				var gRk:Int = pendingRankPop.climbedRanks;
				if (gFP > 0 || gRk > 0)
					showGainToast(gFP, gRk);
			}
		}
		if (albumArtSpr != null)
		{
			var hide:Bool = !_albumHasArt || modchartSelectMode || (player != null && player.playingMusic) || isCurrentRandom();
			albumArtSpr.visible = !hide;
			if (albumTitleSpr != null) albumTitleSpr.visible = !hide && (_albumTitleOwnedGfx != null);
		}
		if (_pendingReplayMeta != null)
		{
			_replayDebounceTimer -= elapsed;
			if (_replayDebounceTimer <= 0)
			{
				var meta = _pendingReplayMeta;
				_pendingReplayMeta = null;
				startAsyncReplayHash(meta.folder, meta.songName, meta.diff, meta.diffFile, ++_replayLookupGen);
			}
		}
		if (_replayPreviewCard != null)
			_replayPreviewCard.tick(elapsed, (FlxG.sound.music != null ? FlxG.sound.music.time : 0));
		syncCardBlurTint();

		if (FlxG.sound.music != null && FlxG.sound.music.volume < 0.7)
			FlxG.sound.music.volume += 0.5 * elapsed;

		lerpScore = Math.floor(FlxMath.lerp(intendedScore, lerpScore, Math.exp(-elapsed * 24)));
		lerpRating = FlxMath.lerp(intendedRating, lerpRating, Math.exp(-elapsed * 12));

		if (Math.abs(lerpScore - intendedScore) <= 10)
			lerpScore = intendedScore;
		if (Math.abs(lerpRating - intendedRating) <= 0.01)
			lerpRating = intendedRating;
		floatTimer += elapsed;

		var isSearchingZoom:Bool = (searchInput != null && PsychUIInputText.focusOn == searchInput);
		#if !mobile
		var wantShiftZoom:Bool = (FlxG.keys.pressed.SHIFT && !isSearchingZoom && subState == null);
		#else
		var padBusyZoom = (controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK);
		if (subState != null || isSearchingZoom || padBusyZoom)
		{
			touchZoomHold = false;
			touchZoomHoldTime = 0.0;
		}
		else if (FlxG.mouse.justPressed)
		{
			touchZoomHold = !isOverMobileControls();
			touchZoomHoldTime = 0.0;
		}
		else if (FlxG.mouse.pressed && touchZoomHold)
		{
			touchZoomHoldTime += elapsed;
		}
		else
		{
			touchZoomHold = false;
			touchZoomHoldTime = 0.0;
		}
		var wantShiftZoom:Bool = (!isSearchingZoom && subState == null && (FlxG.keys.pressed.SHIFT || (touchZoomHold && touchZoomHoldTime >= 0.08)));
		#end
		var targetCamZoom:Float = wantShiftZoom ? 0.74 : 1.0;
		if (Math.abs(FlxG.camera.zoom - targetCamZoom) > 0.001)
			FlxG.camera.zoom = FlxMath.lerp(targetCamZoom, FlxG.camera.zoom, Math.exp(-elapsed * 10.5));
		else
			FlxG.camera.zoom = targetCamZoom;
		syncZoomedBackground();

		SongDifficultyAnalyzer.flushCacheIfNeeded(false);

		// refresh difficulty sort while background analyzer finishes uncached songs
		if (sortMode == 'Difficulty')
		{
			if (_sortQueueDiff == null || _sortQueueDiff.length == 0)
				queueDifficultyAnalysisForAllSongs();
			pumpSortAnalysisQueue(3);
		}
		if (sortMode == 'Difficulty' && SongDifficultyAnalyzer.completedRevision != _lastAnalyzerRev)
		{
			_diffSortRefreshTimer += elapsed;
			if (_diffSortRefreshTimer >= 2.0 || (SongDifficultyAnalyzer.pendingCount == 0 && _sortQueuePhase >= 2))
			{
				_diffSortRefreshTimer = 0;
				_lastAnalyzerRev = SongDifficultyAnalyzer.completedRevision;
				applySearchAndSort(false);
			}
		}

		#if !mobile
		if (FlxG.mouse.justMoved || FlxG.mouse.justPressed)
		{
			controls.controllerMode = false;
			MusicBeatState.ensureMouseCursorAlive(true);
		}
		#end
		var isSearching:Bool = (searchInput != null && PsychUIInputText.focusOn == searchInput);

		if (searchPlaceholder != null && searchInput != null)
		{
			searchPlaceholder.visible = (!isSearching && searchInput.text.length == 0);
			searchClearBtn.visible = (searchInput.text.length > 0);
			if (isSearching != _searchFocusedVisual && searchBG != null)
			{
				_searchFocusedVisual = isSearching;
				var sGfx = online.OnlineUiKit.getPanelGraphic(
					_searchBoxW, 36,
					isSearching ? 0x661E3A8A : 0x4D111827,
					18,
					isSearching ? 0xAA60A5FA : 0x5AFFFFFF,
					isSearching ? 1.3 : 1.0,
					false
				);
				if (sGfx != null && Paths.isGraphicValid(sGfx)) searchBG.loadGraphic(sGfx);
			}

			if (charCardBG != null && charCardBG.visible)
			{
				var camHit:FlxCamera = (hudCam != null && hudCam.exists && hudCam.scroll != null) ? hudCam : camera;
				var hov:Bool = FlxG.mouse.overlaps(charCardBG, camHit);
				if (hov != _charCardHover)
				{
					_charCardHover = hov;
					var cGfx = hov ? _charCardHoverGfx : _charCardIdleGfx;
					if (cGfx != null && Paths.isGraphicValid(cGfx)) charCardBG.loadGraphic(cGfx);
				}
			}

			if (FlxG.mouse.justPressed)
			{
				var camHit:FlxCamera = (hudCam != null && hudCam.exists && hudCam.scroll != null) ? hudCam : camera;
				var consumed = (_replayPreviewCard != null && _replayPreviewCard.isMouseOver(camHit));
				if (searchClearBtn.visible && FlxG.mouse.overlaps(searchClearBtn, camHit))
				{
					searchInput.text = '';
					applySearchFilter('');
					PsychUIInputText.focusOn = searchInput;
					consumed = true;
				}
				else if (FlxG.mouse.overlaps(searchBG, camHit))
				{
					PsychUIInputText.focusOn = searchInput;
					consumed = true;
				}
				else if (isSearching)
				{
					PsychUIInputText.focusOn = null;
				}

				if (!consumed && sortBtnBGs.length == _sortModes.length)
				{
					for (i in 0...sortBtnBGs.length)
					{
						if (FlxG.mouse.overlaps(sortBtnBGs[i], camHit))
						{
							selectSortMode(_sortModes[i]);
							consumed = true;
							break;
						}
					}
				}
				if (!consumed && classicJumpTopBG != null && FlxG.mouse.overlaps(classicJumpTopBG, camHit))
				{
					jumpToSongEdge(true);
					consumed = true;
				}
				else if (!consumed && classicJumpBotBG != null && FlxG.mouse.overlaps(classicJumpBotBG, camHit))
				{
					jumpToSongEdge(false);
					consumed = true;
				}
				if (!consumed && favFilterBG != null && favFilterBG.visible && FlxG.mouse.overlaps(favFilterBG, camHit))
				{
					toggleFavoritesFilter();
					consumed = true;
				}
				if (!consumed && !player.playingMusic && favCardBG != null && favCardBG.visible && FlxG.mouse.overlaps(favCardBG, camHit))
				{
					toggleCurrentSongFavorite();
					consumed = true;
				}
				if (!consumed && !isPickerSelectMode() && !player.playingMusic && charCardBG != null && charCardBG.visible && FlxG.mouse.overlaps(charCardBG, camHit))
				{
					openSoloCharacterSelector();
					consumed = true;
				}
				#if !mobile
				if (!consumed && !isCurrentRandom() && Difficulty.list.length > 1 && diffText != null && FlxG.mouse.overlaps(diffText, camHit))
				{
					var dW:Float = (diffText.textField != null && diffText.textField.textWidth > 10) ? diffText.textField.textWidth : 100;
					var midX = diffText.x + dW * 0.5;
					changeDiff(FlxG.mouse.screenX < midX ? -1 : 1);
					_updateSongLastDifficulty();
					consumed = true;
				}
				if (!consumed && availableVoiceTracks.length > 1 && voiceTrackText != null && voiceTrackText.visible && FlxG.mouse.overlaps(voiceTrackText, camHit))
				{
					var vMidX = voiceTrackText.x + voiceTrackText.width * 0.5;
					changeVoiceTrack(FlxG.mouse.screenX < vMidX ? -1 : 1);
					consumed = true;
				}
				#end
			}
		}

		if (isSearching)
		{
			if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.ESCAPE)
				PsychUIInputText.focusOn = null;
			super.update(elapsed);
			return;
		}

		if (FlxG.keys.justPressed.TAB && !player.playingMusic)
		{
			if (!isPickerSelectMode())
				openSoloCharacterSelector();
			else
				cycleSortMode();
		}
		if (!player.playingMusic)
		{
			if (FlxG.keys.justPressed.HOME) jumpToSongEdge(true);
			else if (FlxG.keys.justPressed.END) jumpToSongEdge(false);
			else if (FlxG.keys.justPressed.F) toggleCurrentSongFavorite();
			else if (FlxG.keys.justPressed.G) pickRandomSong(false);
		}

		var shiftMult = 1;
		if(FlxG.keys.pressed.SHIFT) shiftMult = 3;

		if (!player.playingMusic)
		{
			if (scoreText != null)
			{
				var curIsRand:Bool = isCurrentRandom();
				var curRatingCenti = Math.floor(CoolUtil.floorDecimal(lerpRating * 100, 2) * 100);
				if (curIsRand != _lastDispRandom || (!curIsRand && (lerpScore != _lastDispScore || curRatingCenti != _lastDispRatingCenti)))
				{
					_lastDispRandom = curIsRand;
					_lastDispScore = lerpScore;
					_lastDispRatingCenti = curRatingCenti;
					if (curIsRand)
					{
						scoreText.text = Language.getPhrase('freeplay_random_row', 'RANDOM');
						if (scoreAccText != null) scoreAccText.text = '';
					}
					else
					{
						var ratingSplit:Array<String> = Std.string(CoolUtil.floorDecimal(lerpRating * 100, 2)).split('.');
						if(ratingSplit.length < 2) ratingSplit.push('');
						while(ratingSplit[1].length < 2) ratingSplit[1] += '0';
						scoreText.text = formatCommaInt(lerpScore);
						if (scoreAccText != null) scoreAccText.text = ratingSplit.join('.') + '%';
					}
					positionHighscore();
				}
				updateClassicStarDisplay(_selectionSettled);
				updateClassicSortButtons();
			}
			
			if(songs.length > 1)
			{
				if(FlxG.keys.justPressed.HOME)
				{
					curSelected = 0;
					changeSelection();
					holdTime = 0;	
				}
				else if(FlxG.keys.justPressed.END)
				{
					curSelected = songs.length - 1;
					changeSelection();
					holdTime = 0;	
				}
				if (controls.UI_UP_P)
				{
					changeSelection(-shiftMult);
					holdTime = 0;
				}
				if (controls.UI_DOWN_P)
				{
					changeSelection(shiftMult);
					holdTime = 0;
				}

				if(controls.UI_DOWN || controls.UI_UP)
				{
					var checkLastHold = Math.floor((holdTime - 0.5) * 10);
					holdTime += elapsed;
					var checkNewHold = Math.floor((holdTime - 0.5) * 10);

					if(holdTime > 0.5 && checkNewHold - checkLastHold > 0)
						changeSelection((checkNewHold - checkLastHold) * (controls.UI_UP ? -shiftMult : shiftMult));
				}

				if(FlxG.mouse.wheel != 0)
				{
					playScrollMenuSound(0.2);
					changeSelection(-shiftMult * FlxG.mouse.wheel, false);
				}

				#if mobile
				if (FlxG.mouse.justPressed)
				{
					var camHitMob:FlxCamera = (hudCam != null && hudCam.exists && hudCam.scroll != null) ? hudCam : camera;
					swipeActive = !isOverMobileControls()
						&& !(controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK);
					swipeLastY = FlxG.mouse.screenY;
					swipeAccumY = 0;

					if (!player.playingMusic && favFilterBG != null && favFilterBG.visible && FlxG.mouse.overlaps(favFilterBG, camHitMob))
					{
						swipeActive = false;
					}
					else if (!player.playingMusic && favCardBG != null && favCardBG.visible && FlxG.mouse.overlaps(favCardBG, camHitMob))
					{
						swipeActive = false;
					}
					else if (!isPickerSelectMode() && !player.playingMusic && charCardBG != null && charCardBG.visible && FlxG.mouse.overlaps(charCardBG, camHitMob))
					{
						swipeActive = false;
					}
					else if (!isCurrentRandom() && Difficulty.list.length > 1 && diffText != null && FlxG.mouse.overlaps(diffText, camHitMob))
					{
						var dW:Float = (diffText.textField != null && diffText.textField.textWidth > 10) ? diffText.textField.textWidth : 100;
						var midX = diffText.x + dW * 0.5;
						changeDiff(FlxG.mouse.screenX < midX ? -1 : 1);
						_updateSongLastDifficulty();
					}
					else if (availableVoiceTracks.length > 1 && voiceTrackText != null && voiceTrackText.visible && FlxG.mouse.overlaps(voiceTrackText, camHitMob))
					{
						swipeActive = false;
						var vMidX = voiceTrackText.x + voiceTrackText.width * 0.5;
						changeVoiceTrack(FlxG.mouse.screenX < vMidX ? -1 : 1);
					}
				}
				else if (FlxG.mouse.pressed && swipeActive)
				{
					if (controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK)
					{
						swipeActive = false;
					}
					else
					{
						var dy:Float = FlxG.mouse.screenY - swipeLastY;
						swipeLastY = FlxG.mouse.screenY;
						swipeAccumY += dy;
						var stepPx:Float = 55;
						var steps = Std.int(-swipeAccumY / stepPx);
						if (steps != 0)
						{
							swipeAccumY += steps * stepPx;
							changeSelection(steps);
						}
					}
				}
				else if (FlxG.mouse.justReleased)
				{
					swipeActive = false;
				}
				#end
			}

			if (controls.UI_LEFT_P)
			{
				changeDiff(-1);
				_updateSongLastDifficulty();
			}
			else if (controls.UI_RIGHT_P)
			{
				changeDiff(1);
				_updateSongLastDifficulty();
			}

			if (availableVoiceTracks.length > 1)
			{
				if (FlxG.keys.justPressed.Q || FlxG.keys.justPressed.LBRACKET)
					changeVoiceTrack(-1);
				else if (FlxG.keys.justPressed.E || FlxG.keys.justPressed.RBRACKET)
					changeVoiceTrack(1);
			}
		}

		if (controls.BACK)
		{
			if (player.playingMusic)
			{
				if (FlxG.sound.music != null) FlxG.sound.music.stop();
				destroyFreeplayVocals();
				clearActivePreviewSong();
				if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
				instPlaying = -1;

				player.playingMusic = false;
				player.switchPlayMusic();

				Paths.playMenuMusic(0);
				FlxTween.tween(FlxG.sound.music, {volume: 1}, 1);
			}
			else 
			{
				persistentUpdate = false;
				backend.VSliceModCompat.activeVoiceTrack = '';
				backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
				FlxG.sound.play(Paths.sound('cancelMenu'));
				favoritesOnly = false;
				if (onlineSelectMode)
				{
					stopMusicPlay = true;
					destroyFreeplayVocals();
					if (FlxG.sound.music != null) FlxG.sound.music.stop();
					if (!ClientPrefs.data.skipFreeplaySections && (currentCategory != null || currentModFilter != null || FreeplayCategoryState.getCategories().length >= 2))
					{
						skipHeavyCleanupOnExit = true;
						FreeplayCategoryState.cameFromFreeplay = true;
						FlxTransitionableState.skipNextTransIn = true;
						FlxTransitionableState.skipNextTransOut = true;
						MusicBeatState.switchState(new FreeplayCategoryState());
					}
					else
					{
						onlineSelectMode = false;
						online.states.OnlineRoomState.skipHeavyCleanupOnCreate = true;
						MusicBeatState.switchState(new online.states.OnlineRoomState());
					}
				}
				else if (modchartSelectMode)
				{
					stopMusicPlay = true;
					destroyFreeplayVocals();
					if (FlxG.sound.music != null) FlxG.sound.music.stop();
					if (!ClientPrefs.data.skipFreeplaySections && (currentCategory != null || currentModFilter != null || FreeplayCategoryState.getCategories().length >= 2))
					{
						skipHeavyCleanupOnExit = true;
						FreeplayCategoryState.cameFromFreeplay = true;
						FlxTransitionableState.skipNextTransIn = true;
						FlxTransitionableState.skipNextTransOut = true;
						MusicBeatState.switchState(new FreeplayCategoryState());
					}
					else
						returnToModchartEditorFromPicker();
				}
				else if (!ClientPrefs.data.skipFreeplaySections && (currentCategory != null || currentModFilter != null || FreeplayCategoryState.getCategories().length >= 2))
				{
					skipHeavyCleanupOnExit = true;
					FreeplayCategoryState.cameFromFreeplay = true;
					FlxTransitionableState.skipNextTransIn = true;
					FlxTransitionableState.skipNextTransOut = true;
					MusicBeatState.switchState(new FreeplayCategoryState());
				}
				else
					MusicBeatState.switchState(new MainMenuState());
			}
		}

		#if mobile
		if (mobileBtnChangers != null)
		{
			mobileBtnChangers.visible = mobileBtnChangers.active = (!isPickerSelectMode() && !player.playingMusic);
			if (mobileBtnCharacter != null)
				mobileBtnCharacter.visible = mobileBtnCharacter.active = (!isPickerSelectMode() && !player.playingMusic);
			mobileBtnListen.setLabel(player.playingMusic ? (player.playing ? 'PAUSE' : 'RESUME') : 'LISTEN');
			if (mobileBtnChart != null)
				mobileBtnChart.visible = mobileBtnChart.active = !isPickerSelectMode();
			mobileBtnReset.visible = mobileBtnReset.active = (!isPickerSelectMode() || player.playingMusic);
			mobileBtnReset.setLabel(player.playingMusic ? 'RESET TRACK' : 'RESET');
		}
		#end

		if(FlxG.keys.justPressed.CONTROL && !player.playingMusic && !modchartSelectMode)
		{
			openGameplayChangers();
		}
		else if(FlxG.keys.justPressed.SPACE)
		{
			toggleManualListen();
		}
		else if (!isPickerSelectMode() && (controls.justPressed('debug_1') || FlxG.keys.justPressed.SEVEN))
		{
			openChartEditorForSelected();
		}
		else if (controls.ACCEPT && !player.playingMusic)
		{
			if (acceptSelectedSong())
				return;
		}
		else if(!isPickerSelectMode() && controls.RESET && !player.playingMusic)
		{
			openResetScoreMenu();
		}

updateTexts(elapsed);
		super.update(elapsed);
	}

	function acceptSelectedSong():Bool
	{
		if (isCurrentRandom())
			return pickRandomSong(true);
		ensureSelectionSettled();
		var selectedSong:SongMetadata = syncSelectedSongContext();
		if (selectedSong == null)
			return false;
		persistentUpdate = false;
		lastSongName = selectedSong.songName;
		lastSongFolder = selectedSong.folder;

		var activeVtLock:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
		if (selectedSong.folder != null && selectedSong.folder.length > 0
			&& backend.VSliceModCompat.isSongLockedInFreeplay(selectedSong.folder, selectedSong.songName, activeVtLock))
		{
			persistentUpdate = true;
			var lockedSfx = Paths.sound('CS_locked');
			FlxG.sound.play(lockedSfx != null ? lockedSfx : Paths.sound('cancelMenu'));
			#if mobile
			mobile.MobileHaptic.vibrate(60, 200);
			#end
			missingText.text = 'SONG LOCKED';
			missingText.screenCenter(Y);
			missingText.visible = true;
			missingTextBG.visible = true;
			return false;
		}

		if (onlineSelectMode)
		{
			var modFolder:String = selectedSong.folder != null ? selectedSong.folder : '';
			var isCne = (modFolder.length > 0 && backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(modFolder, selectedSong.songName));
			var isVs:Bool = (!isCne && modFolder.length > 0 && backend.VSliceModCompat.isActive()
				&& (backend.VSliceModCompat.hasVSliceLevels(modFolder) || backend.VSliceModCompat.isVSliceOnlyMod(modFolder)
					#if sys || backend.VSliceModCompat.isVSliceDiskDir(Paths.mods(modFolder)) #end));
			var cneEntry = isCne ? backend.CNECompact.getSongEntry(modFolder, selectedSong.songName) : null;
			var rawSongName:String = (cneEntry != null && cneEntry.rawName != null && cneEntry.rawName.length > 0) ? cneEntry.rawName : selectedSong.songName;
			var sPath:String = isCne ? rawSongName : Paths.formatToSongPath(rawSongName);
			if (isVs)
			{
				var prevMod = Mods.currentModDirectory;
				Mods.currentModDirectory = modFolder;
				var vsSlug = backend.VSliceModCompat.resolveSongSlug(rawSongName);
				Mods.currentModDirectory = prevMod;
				if (vsSlug != null && vsSlug.trim().length > 0) sPath = vsSlug.trim();
			}
			var diffName:String = Difficulty.getString(curDifficulty, false);
			if (diffName == null || diffName.trim().length == 0) diffName = 'Normal';
			var diffList:Array<String> = Difficulty.list != null && Difficulty.list.length > 0 ? Difficulty.list.copy() : ['Easy', 'Normal', 'Hard'];
			var wk = WeekData.getCurrentWeek();
			var weekName:String = (wk != null && wk.fileName != null) ? wk.fileName : '';

			var modTitle = 'Base Game';
			if (modFolder.length > 0)
			{
				modTitle = modFolder;
				if (isCne)
				{
					var cPack = backend.CNECompact.getCodenamePack(modFolder);
					if (cPack != null && cPack.name != null && Std.string(cPack.name).trim().length > 0)
						modTitle = Std.string(cPack.name).trim();
				}
				else if (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.hasVSliceLevels(modFolder))
				{
					modTitle = backend.VSliceModCompat.getVSliceModTitle(modFolder);
				}
				else
				{
					var pack = Mods.getPack(modFolder);
					if (pack != null && pack.name != null && Std.string(pack.name).trim().length > 0)
						modTitle = Std.string(pack.name).trim();
				}
			}

			FlxG.sound.play(Paths.sound('confirmMenu'));
			#if mobile
			mobile.MobileHaptic.vibrate(38, 180);
			#end
			stopMusicPlay = true;
			destroyFreeplayVocals();
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			onlineSelectMode = false;
			var selVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
			online.OnlineManager.selectSong(rawSongName, sPath, diffName, diffList, modFolder, modTitle, weekName, null, null, isCne, null, selVt);
			online.states.OnlineRoomState.skipHeavyCleanupOnCreate = true;
			MusicBeatState.switchState(new online.states.OnlineRoomState());
			return true;
		}

		if (modchartSelectMode)
		{
			var modFolder:String = selectedSong.folder != null ? selectedSong.folder : '';
			if (modFolder.length > 0 && backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(modFolder, selectedSong.songName))
			{
				persistentUpdate = true;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				missingText.text = 'CODENAME ENGINE SONGS ARE NOT SUPPORTED IN MODCHART EDITOR';
				missingText.screenCenter(Y);
				missingText.visible = true;
				missingTextBG.visible = true;
				return false;
			}
			var songLowercase = Paths.formatToSongPath(selectedSong.songName);
			var poop:String = Highscore.formatSong(songLowercase, curDifficulty);
			var diffName:String = Difficulty.getString(curDifficulty, false);
			if (diffName == null || diffName.trim().length == 0) diffName = 'hard';
			try
			{
				#if MODS_ALLOWED
				Mods.currentModDirectory = modFolder;
				#end
				Song.loadFromJson(poop, songLowercase);
				if (PlayState.SONG == null)
					throw new haxe.Exception('Missing chart file: data/$songLowercase/$poop.json');
				PlayState.isStoryMode = false;
				PlayState.storyDifficulty = curDifficulty;
				states.editors.ChartingState.audioFallbackMod = modFolder;
			}
			catch (e:haxe.Exception)
			{
				persistentUpdate = true;
				missingText.text = 'ERROR LOADING SONG:\n' + e.message;
				missingText.screenCenter(Y);
				missingText.visible = true;
				missingTextBG.visible = true;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				return false;
			}
			FlxG.sound.play(Paths.sound('confirmMenu'));
			#if mobile
			mobile.MobileHaptic.vibrate(38, 180);
			#end
			stopMusicPlay = true;
			destroyFreeplayVocals();
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			modchartSelectMode = false;
			states.editors.ModchartEditorState.pendingPickerReturnCtx = null;
			MusicBeatState.switchState(new states.editors.ModchartEditorState({
				fromPlayState: false,
				song: PlayState.SONG,
				songName: songLowercase,
				difficulty: diffName.toLowerCase(),
				modDir: modFolder,
				startBeat: 0.0,
				existingProject: null
			}));
			return true;
		}

		if (backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(selectedSong.folder, selectedSong.songName))
		{
			var diffName:String = Difficulty.getString(curDifficulty);
			var cneChart = backend.CNECompact.loadChartForPlay(selectedSong.folder, selectedSong.songName, diffName);
			if (cneChart != null)
			{
				backend.CNECompact.loadLoadedChart(cneChart, selectedSong.folder, diffName);
				prepareMemoryForSongLaunch();
				LoadingState.prepareToCodenameSong();
				#if mobile
				mobile.MobileHaptic.vibrate(38, 180);
				#end
				#if (MODS_ALLOWED && DISCORD_ALLOWED)
				DiscordClient.loadModRPC();
				#end
				LoadingState.loadAndSwitchState(new states.PlayState(), true);
				return true;
			}
		}

		var songLowercase = Paths.formatToSongPath(selectedSong.songName);
		var poop:String = Highscore.formatSong(songLowercase, curDifficulty);

		try
		{
			Song.loadFromJson(poop, songLowercase);
			if (PlayState.SONG == null)
				throw new haxe.Exception('Missing chart file: data/$songLowercase/$poop.json');
			PlayState.isStoryMode = false;
			PlayState.seenCutscene = false;
			PlayState.storyDifficulty = curDifficulty;
			clearActivePreviewSong();
			states.editors.ChartingState.audioFallbackMod = null;

			trace('CURRENT WEEK: ' + WeekData.getWeekFileName());
		}
		catch(e:haxe.Exception)
		{
			trace('ERROR! ${e.message}');
			persistentUpdate = true;

			var errorStr:String = e.message;
			if(errorStr.contains('There is no TEXT asset with an ID of'))
			{
				var idx:Int = errorStr.indexOf(songLowercase);
				errorStr = 'Missing file: ' + (idx >= 0 ? errorStr.substring(idx, errorStr.length-1) : errorStr); //Missing chart
			}
			else errorStr += '\n\n' + e.stack;

			missingText.text = 'ERROR WHILE LOADING CHART:\n$errorStr';
			missingText.screenCenter(Y);
			missingText.visible = true;
			missingTextBG.visible = true;
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return false;
		}

		@:privateAccess
		if(PlayState._lastLoadedModDirectory != Mods.currentModDirectory)
		{
			trace('CHANGED MOD DIRECTORY, RELOADING STUFF');
			Paths.freeGraphicsFromMemory();
		}
		prepareMemoryForSongLaunch();
		LoadingState.prepareToSong();
		#if mobile
		mobile.MobileHaptic.vibrate(38, 180);
		#end
		if (!onlineSelectMode && !modchartSelectMode && !isPickerSelectMode()
			&& tryPlayVSliceFreeplayTransition(selectedSong))
		{
			#if (MODS_ALLOWED && DISCORD_ALLOWED)
			DiscordClient.loadModRPC();
			#end
			return true;
		}
		LoadingState.loadAndSwitchState(new PlayState(), true);
		#if (MODS_ALLOWED && DISCORD_ALLOWED)
		DiscordClient.loadModRPC();
		#end
		return true;
	}

	function prepareMemoryForSongLaunch()
	{
		clearActivePreviewSong();
		destroyFreeplayVocals();
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		stopMusicPlay = true;
		trimFreeplayIconCache(true);
		#if cpp
		cpp.vm.Gc.run(true);
		backend.Native.trimProcessMemory();
		#end
	}

	function tryPlayVSliceFreeplayTransition(selectedSong:SongMetadata):Bool
	{
		if (_launchingWithTransition || selectedSong == null || selectedSong.folder == null || selectedSong.folder.length == 0)
			return false;
		var charLow:String = (selectedSong.songCharacter != null) ? selectedSong.songCharacter.toLowerCase() : '';
		if (charLow.indexOf('cup') < 0 && charLow.indexOf('devil') < 0)
			return false;
		if (!Paths.fileExists('images/cup/the_thing2.0.png', openfl.utils.AssetType.IMAGE)
			|| !Paths.fileExists('images/cup/the_thing2.0.xml', openfl.utils.AssetType.TEXT)
			|| !Paths.fileExists('sounds/cup/boing.ogg', openfl.utils.AssetType.SOUND))
			return false;

		var frames = Paths.getSparrowAtlas('cup/the_thing2.0');
		if (frames == null)
			return false;

		var targetCam:flixel.FlxCamera = (hudCam != null && hudCam.exists) ? hudCam : FlxG.camera;
		var zoomSafe:Float = (targetCam != null && targetCam.zoom > 0.1) ? targetCam.zoom : 1.0;
		var cupTea = new flixel.FlxSprite();
		cupTea.frames = frames;
		cupTea.animation.addByPrefix('start', 'BOO instance 1', 24, false);
		cupTea.animation.play('start', true, true);
		if (cupTea.animation.curAnim == null)
		{
			cupTea.destroy();
			return false;
		}
		cupTea.setGraphicSize(Std.int((FlxG.width / zoomSafe) * 1.1), Std.int((FlxG.height / zoomSafe) * 1.1));
		cupTea.updateHitbox();
		cupTea.screenCenter();
		cupTea.antialiasing = ClientPrefs.data.antialiasing;
		cupTea.scrollFactor.set();
		if (targetCam != null)
			cupTea.cameras = [targetCam];

		_launchingWithTransition = true;
		persistentUpdate = false;
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.pause();
			FlxG.sound.music.volume = 0;
		}
		add(cupTea);
		var boingSnd = Paths.sound('cup/boing');
		if (boingSnd != null)
			FlxG.sound.play(boingSnd, 1);

		new flixel.util.FlxTimer().start(0.7, function(_:flixel.util.FlxTimer)
		{
			LoadingState.loadAndSwitchState(new PlayState(), true);
		});
		return true;
	}
	
	function getVocalFromCharacter(char:String)
	{
		try
		{
			var path:String = Paths.getPath('characters/$char.json', TEXT);
			var character:Dynamic = Json.parse(Paths.readText(path));
			return character.vocals_file;
		}
		catch (e:Dynamic) {}
		return null;
	}

	public static function destroyFreeplayVocals() {
		if(vocals != null) vocals.stop();
		vocals = FlxDestroyUtil.destroy(vocals);

		if(opponentVocals != null) opponentVocals.stop();
		opponentVocals = FlxDestroyUtil.destroy(opponentVocals);
	}

	function changeDiff(change:Int = 0)
	{
		if (player.playingMusic || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;
		if (change != 0 && !_selectionSettled)
			ensureSelectionSettled();
		if (songs[curSelected].isRandom)
		{
			intendedScore = 0;
			intendedRating = 0;
			var realCount = 0;
			for (s in songs) if (s != null && !s.isRandom) realCount++;
			if (diffText != null)
				diffText.text = Language.getPhrase('freeplay_random_pool', '{1} SONGS', [realCount]);
			availableVoiceTracks = ['Default'];
			curVoiceTrack = 0;
			backend.VSliceModCompat.activeVoiceTrack = '';
			backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
			if (voiceTrackText != null) voiceTrackText.visible = false;
			positionHighscore();
			updateClassicStarDisplay();
			missingText.visible = false;
			missingTextBG.visible = false;
			return;
		}

		curDifficulty = FlxMath.wrap(curDifficulty + change, 0, Difficulty.list.length-1);
		#if !switch
		intendedScore = Highscore.getScore(songs[curSelected].songName, curDifficulty);
		intendedRating = Highscore.getRating(songs[curSelected].songName, curDifficulty);
		#end

		lastDifficultyName = Difficulty.getString(curDifficulty, false);
		backend.NativeCrashGuard.setBreadcrumb('State=FreeplayState | Song=' + songs[curSelected].songName + ' (' + lastDifficultyName + ') | Mod=' + songs[curSelected].folder);
		var displayDiff:String = Difficulty.getString(curDifficulty);
		if (displayDiff == null) displayDiff = '';
		if (diffText != null)
		{
			if (Difficulty.list.length > 1)
				diffText.text = '< ' + displayDiff.toUpperCase() + ' >';
			else
				diffText.text = displayDiff.toUpperCase();
		}

		var prevActiveVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		refreshVoiceTracks(true);
		var nextActiveVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		if (nextActiveVt != prevActiveVt)
		{
			applyVoiceTrackDifficulties(lastDifficultyName);
			lastDifficultyName = Difficulty.getString(curDifficulty, false);
			var vtDisplayDiff:String = Difficulty.getString(curDifficulty);
			if (diffText != null)
				diffText.text = (Difficulty.list.length > 1) ? ('< ' + vtDisplayDiff.toUpperCase() + ' >') : vtDisplayDiff.toUpperCase();
			#if !switch
			intendedScore = Highscore.getScore(songs[curSelected].songName, curDifficulty);
			intendedRating = Highscore.getRating(songs[curSelected].songName, curDifficulty);
			#end
			if (change == 0)
				refreshInstOnDifficultyChange();
		}
		positionHighscore();
		updateClassicStarDisplay();
		missingText.visible = false;
		missingTextBG.visible = false;

		updateSelectedDifficultyIcon(change != 0, change);

		if (change != 0)
		{
			refreshInstOnDifficultyChange();
			updateReplayPreviewTarget();
			if (sortMode == 'Difficulty' && Difficulty.list.length > 1)
			{
				var manualDiff:String = Difficulty.getString(curDifficulty, false);
				if (manualDiff != null && manualDiff.length > 0 && Paths.formatToSongPath(manualDiff) != Paths.formatToSongPath(_sortQueueDiff))
				{
					queueDifficultyAnalysisForAllSongs(manualDiff);
					applySearchAndSort(false);
				}
			}
		}
	}

	function applyVoiceTrackSelection()
	{
		if (songs.length < 1 || curSelected < 0 || curSelected >= songs.length || availableVoiceTracks.length < 1)
		{
			backend.VSliceModCompat.activeVoiceTrack = '';
			backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
			if (voiceTrackText != null) voiceTrackText.visible = false;
			return;
		}
		if (curVoiceTrack < 0 || curVoiceTrack >= availableVoiceTracks.length)
			curVoiceTrack = 0;
		var s:SongMetadata = songs[curSelected];
		var diffName:String = Difficulty.getString(curDifficulty, false);
		var selLabel:String = availableVoiceTracks[curVoiceTrack];
		var prefixLabel:String = backend.VSliceModCompat.getVoiceTrackSelectorLabel(s.folder, s.songName, diffName);
		backend.VSliceModCompat.activeVoiceTrack = backend.VSliceModCompat.resolveVoiceTrackId(s.folder, s.songName, diffName, selLabel);
		backend.VSliceModCompat.activeVoiceTrackOverlayMod = backend.VSliceModCompat.resolveVoiceTrackOverlayMod(s.folder, s.songName, selLabel);
		var showTrack = (availableVoiceTracks.length > 1) || backend.VSliceModCompat.shouldAlwaysShowVoiceTrack(s.folder, s.songName);
		if (voiceTrackText != null)
		{
			voiceTrackText.visible = showTrack;
			voiceTrackText.text = (availableVoiceTracks.length > 1)
				? (prefixLabel + ': < ' + selLabel.toUpperCase() + ' >')
				: (prefixLabel + ': ' + selLabel.toUpperCase());
		}
	}

	function applyVoiceTrackDifficulties(?preserveDiffName:String = null)
	{
		if (songs.length < 1 || curSelected < 0 || curSelected >= songs.length) return;
		var s:SongMetadata = songs[curSelected];
		if (s == null || s.isRandom) return;

		var wantedDiff:String = (preserveDiffName != null && preserveDiffName.length > 0)
			? preserveDiffName
			: Difficulty.getString(curDifficulty, false);

		var activeVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
		var customDiffs:Array<String> = backend.VSliceModCompat.getDifficultiesForVoiceTrack(s.folder, s.songName, activeVt);
		if (customDiffs != null && customDiffs.length > 0)
		{
			Difficulty.list = customDiffs;
		}
		else
		{
			if (WeekData.getCurrentWeek() != null)
				Difficulty.loadFromWeek();
			else
				Difficulty.resetList();

			var usedCodenameDiffs = false;
			if (backend.CNECompact.isActive())
			{
				var cneEntry = backend.CNECompact.getSongEntry(s.folder, s.songName);
				if (cneEntry != null && cneEntry.difficulties != null && cneEntry.difficulties.length > 0)
				{
					Difficulty.list = [for (d in cneEntry.difficulties) d.length > 0 ? (d.substr(0, 1).toUpperCase() + d.substr(1)) : d];
					usedCodenameDiffs = true;
				}
			}
			if (!usedCodenameDiffs && Difficulty.list.length > 1)
			{
				var filtered:Array<String> = [];
				for (d in Difficulty.list)
				{
					var dl = Paths.formatToSongPath(d);
					if (dl != 'easy' && dl != 'normal' && dl != 'hard')
					{
						if (songHasDifficultyChart(s.songName, dl))
							filtered.push(d);
					}
					else
						filtered.push(d);
				}
				if (filtered.length > 0)
					Difficulty.list = filtered;
			}
			if (s.folder == null || s.folder.trim().length == 0)
			{
				for (exD in backend.VSliceModCompat.getExtraModDifficultiesForBaseSong(s.songName))
				{
					var exSlug = Paths.formatToSongPath(exD);
					var existsAlready = false;
					for (curD in Difficulty.list)
						if (Paths.formatToSongPath(curD) == exSlug) { existsAlready = true; break; }
					if (!existsAlready)
						Difficulty.list.push(exD);
				}
			}
		}

		var matched = -1;
		if (wantedDiff != null && wantedDiff.length > 0)
		{
			var wantSlug = Paths.formatToSongPath(wantedDiff);
			for (di in 0...Difficulty.list.length)
			{
				if (Paths.formatToSongPath(Difficulty.list[di]) == wantSlug)
				{
					matched = di;
					break;
				}
			}
		}
		if (matched >= 0)
			curDifficulty = matched;
		else
		{
			var hardIdx = -1;
			for (di in 0...Difficulty.list.length)
				if (Paths.formatToSongPath(Difficulty.list[di]) == 'hard') { hardIdx = di; break; }
			if (hardIdx >= 0)
				curDifficulty = hardIdx;
			else if (Difficulty.list.contains(Difficulty.getDefault()))
				curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
			else
				curDifficulty = 0;
		}
	}

	function refreshVoiceTracks(preserveCurrent:Bool = true)
	{
		if (songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
		{
			availableVoiceTracks = ['Default'];
			curVoiceTrack = 0;
			backend.VSliceModCompat.activeVoiceTrack = '';
			backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
			if (voiceTrackText != null) voiceTrackText.visible = false;
			return;
		}
		var prevLabel:String = (preserveCurrent && curVoiceTrack >= 0 && curVoiceTrack < availableVoiceTracks.length)
			? availableVoiceTracks[curVoiceTrack] : '';
		var s:SongMetadata = songs[curSelected];
		var diffName:String = Difficulty.getString(curDifficulty, false);
		availableVoiceTracks = backend.VSliceModCompat.getAvailableVoiceTracks(s.folder, s.songName, diffName);
		var foundIdx:Int = (prevLabel.length > 0) ? availableVoiceTracks.indexOf(prevLabel) : -1;
		if (foundIdx <= 0 && preferredVoiceTrackLabel != null && preferredVoiceTrackLabel.trim().length > 0)
		{
			var prefLow = preferredVoiceTrackLabel.trim().toLowerCase();
			for (vi in 0...availableVoiceTracks.length)
			{
				if (availableVoiceTracks[vi] != null && availableVoiceTracks[vi].trim().toLowerCase() == prefLow)
				{
					foundIdx = vi;
					break;
				}
			}
		}
		curVoiceTrack = (foundIdx >= 0) ? foundIdx : 0;
		applyVoiceTrackSelection();
	}

	function changeVoiceTrack(change:Int = 0)
	{
		if (player.playingMusic || availableVoiceTracks.length <= 1)
			return;
		var prevDiffName:String = Difficulty.getString(curDifficulty, false);
		curVoiceTrack = FlxMath.wrap(curVoiceTrack + change, 0, availableVoiceTracks.length - 1);
		var chosenVt:String = (curVoiceTrack >= 0 && curVoiceTrack < availableVoiceTracks.length) ? availableVoiceTracks[curVoiceTrack] : '';
		var chosenVtLow = chosenVt.trim().toLowerCase();
		preferredVoiceTrackLabel = (curVoiceTrack > 0 && chosenVtLow != 'default' && chosenVtLow != 'bf') ? chosenVt : '';
		applyVoiceTrackSelection();
		applyVoiceTrackDifficulties(prevDiffName);
		var displayDiff:String = Difficulty.getString(curDifficulty);
		if (displayDiff == null) displayDiff = '';
		lastDifficultyName = Difficulty.getString(curDifficulty, false);
		if (diffText != null)
			diffText.text = (Difficulty.list.length > 1) ? ('< ' + displayDiff.toUpperCase() + ' >') : displayDiff.toUpperCase();
		#if !switch
		intendedScore = Highscore.getScore(songs[curSelected].songName, curDifficulty);
		intendedRating = Highscore.getRating(songs[curSelected].songName, curDifficulty);
		#end
		updateSelectedDifficultyIcon(false, 0);
		playScrollMenuSound(0.4);
		positionHighscore();
		updateClassicStarDisplay();
		refreshInstOnDifficultyChange();
		updateReplayPreviewTarget();
	}

	function ensureSelectionSettled()
	{
		if (_selectionSettled)
			return;
		_selectionSettled = true;
		_selectionSettleTimer = 0;
		if (!_stateAlive || songs.length < 1 || curSelected < 0 || curSelected >= songs.length || isCurrentRandom())
			return;

		var wantedDiffName:String = Difficulty.getString(curDifficulty, false);
		syncSelectedSongContext(false);
		if (wantedDiffName != null && wantedDiffName.length > 0 && Difficulty.list != null && Difficulty.list.length > 0)
		{
			var idx:Int = Difficulty.list.indexOf(wantedDiffName);
			if (idx >= 0)
				curDifficulty = idx;
			else
			{
				var wantSlug = Paths.formatToSongPath(wantedDiffName);
				var matched = -1;
				for (di in 0...Difficulty.list.length)
				{
					if (Paths.formatToSongPath(Difficulty.list[di]) == wantSlug)
					{
						matched = di;
						break;
					}
				}
				if (matched >= 0)
					curDifficulty = matched;
				else if (Difficulty.list.contains(Difficulty.getDefault()))
					curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
				else
					curDifficulty = 0;
			}
		}
		else if (curDifficulty < 0 || curDifficulty >= Difficulty.list.length)
		{
			curDifficulty = 0;
		}
		changeDiff(0);
		_updateSongLastDifficulty();
		updateReplayPreviewTarget();
	}

	function changeSelection(change:Int = 0, playSound:Bool = true)
	{
		if (player.playingMusic || songs.length < 1)
			return;

		curSelected = FlxMath.wrap(curSelected + change, 0, songs.length-1);
		if (songs.length > 0 && !songs[curSelected].isRandom)
		{
			lastSongName = songs[curSelected].songName;
			lastSongFolder = songs[curSelected].folder;
		}
		if (!isCurrentRandom() && change == 0) _updateSongLastDifficulty();
		if (change != 0) trimFreeplayIconCache(false);
		if (playSound) playScrollMenuSound(0.4);

		var newColor:Int = songs[curSelected].color;
		if(newColor != intendedColor)
		{
			intendedColor = newColor;
			FlxTween.cancelTweensOf(bg);
			FlxTween.color(bg, 1, bg.color, intendedColor);
		}

		for (slot in _visibleSlots)
		{
			var rowAlpha:Float = (slot.boundFilteredIdx == curSelected) ? 1.0 : 0.6;
			slot.songText.alpha = rowAlpha;
			slot.icon.alpha = rowAlpha;
			if (slot.favHeart != null) slot.favHeart.alpha = rowAlpha;
		}

		if (isCurrentRandom())
		{
			_selectionSettled = true;
			_selectionSettleTimer = 0;
			availableVoiceTracks = [];
			curVoiceTrack = 0;
			backend.VSliceModCompat.activeVoiceTrack = '';
			backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
			changeDiff(0);
			previewLoadId++;
			previewPending = false;
			previewTimer = 0;
			_targetPreviewPath = null;
			return;
		}

		var sel:SongMetadata = songs[curSelected];
		Mods.currentModDirectory = sel.folder;
		PlayState.storyWeek = sel.week;
		availableVoiceTracks = ['Default'];
		curVoiceTrack = 0;
		backend.VSliceModCompat.activeVoiceTrack = '';
		backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';

		// fast pure-RAM difficulty & score preview while actively scrolling (zero disk/FUSE I/O per step)
		if (change != 0)
		{
			Difficulty.list = getRawSongDiffList(sel).copy();
			var pickedFastSortDiff = false;
			if (sortMode == 'Difficulty')
			{
				var targetDiffFast:String = _songResolvedSortDiff.get(sel);
				if (targetDiffFast == null || targetDiffFast.length == 0)
				{
					var refDFast:String = (_sortQueueDiff != null && _sortQueueDiff.length > 0) ? _sortQueueDiff : getSortPrimaryDiff();
					targetDiffFast = resolveSongSortEntry(sel, refDFast).diff;
				}
				if (targetDiffFast != null && targetDiffFast.length > 0)
				{
					var targetSlugFast = Paths.formatToSongPath(targetDiffFast);
					for (di in 0...Difficulty.list.length)
					{
						if (Paths.formatToSongPath(Difficulty.list[di]) == targetSlugFast)
						{
							curDifficulty = di;
							pickedFastSortDiff = true;
							break;
						}
					}
				}
			}
			if (!pickedFastSortDiff)
			{
				var savedDiffFast:String = sel.lastDifficulty;
				var lastDiffFast:Int = Difficulty.list.indexOf(lastDifficultyName);
				if (savedDiffFast != null && Difficulty.list.contains(savedDiffFast))
					curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(savedDiffFast)));
				else if (lastDiffFast > -1)
					curDifficulty = lastDiffFast;
				else if (Difficulty.list.contains(Difficulty.getDefault()))
					curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
				else
					curDifficulty = 0;
			}

			#if !switch
			intendedScore = Highscore.getScore(sel.songName, curDifficulty);
			intendedRating = Highscore.getRating(sel.songName, curDifficulty);
			#end
			lastDifficultyName = Difficulty.getString(curDifficulty, false);
			var dispDiffFast:String = Difficulty.getString(curDifficulty);
			if (diffText != null)
				diffText.text = (Difficulty.list.length > 1) ? ('< ' + dispDiffFast.toUpperCase() + ' >') : dispDiffFast.toUpperCase();
			if (voiceTrackText != null)
				voiceTrackText.visible = false;
			_updateSongLastDifficulty();
			updateClassicStarDisplay(false);
			positionHighscore();
			missingText.visible = false;
			missingTextBG.visible = false;
			_selectionSettled = false;
			_selectionSettleTimer = 0.085;
			scheduleAsyncInstPreview();
			return;
		}

		_selectionSettled = true;
		_selectionSettleTimer = 0;
		syncSelectedSongContext(false);
		
		var pickedSortDiff = false;
		if (sortMode == 'Difficulty')
		{
			var targetDiff:String = _songResolvedSortDiff.get(songs[curSelected]);
			if (targetDiff == null || targetDiff.length == 0)
			{
				var refD:String = (_sortQueueDiff != null && _sortQueueDiff.length > 0) ? _sortQueueDiff : getSortPrimaryDiff();
				targetDiff = resolveSongSortEntry(songs[curSelected], refD).diff;
			}
			if (targetDiff != null && targetDiff.length > 0)
			{
				var targetSlug = Paths.formatToSongPath(targetDiff);
				for (di in 0...Difficulty.list.length)
				{
					if (Paths.formatToSongPath(Difficulty.list[di]) == targetSlug)
					{
						curDifficulty = di;
						pickedSortDiff = true;
						break;
					}
				}
			}
		}
		if (!pickedSortDiff)
		{
			var savedDiff:String = songs[curSelected].lastDifficulty;
			var lastDiff:Int = Difficulty.list.indexOf(lastDifficultyName);
			if(savedDiff != null && Difficulty.list.contains(savedDiff))
				curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(savedDiff)));
			else if(lastDiff > -1)
				curDifficulty = lastDiff;
			else if(Difficulty.list.contains(Difficulty.getDefault()))
				curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
			else
				curDifficulty = 0;
		}

		changeDiff();
		_updateSongLastDifficulty();
		scheduleAsyncInstPreview();
		updateReplayPreviewTarget();
	}

	function updateReplayPreviewTarget()
	{
		if (_replayPreviewCard == null || songs == null || curSelected < 0 || curSelected >= songs.length) return;
		var songMeta = songs[curSelected];
		var modFolder = songMeta.folder != null ? songMeta.folder : '';
		var songSlug = Paths.formatToSongPath(songMeta.songName);
		var diffFile = Highscore.formatSong(songSlug, curDifficulty);
		_activeSongTitle = songMeta.songName;
		_pendingReplayMeta = {folder: modFolder, songName: songMeta.songName, diff: curDifficulty, diffFile: diffFile};
		_replayDebounceTimer = 0.25;
	}

	function startAsyncReplayHash(modFolder:String, songName:String, diffIdx:Int, diffFile:String, gen:Int)
	{
		var songSlug = Paths.formatToSongPath(songName);
		var activeVtRaw = backend.VSliceModCompat.activeVoiceTrack;
		var hasActiveVt = (activeVtRaw != null && activeVtRaw.trim().length > 0);
		// Keep Leaderboard hidden while checking unlinked mods; only auto-link via server-verified mirror match
		var needsAutoLink = (modFolder.length > 0 && online.mods.GameBananaClient.getLocalModUrl(modFolder).length == 0);
		if (needsAutoLink)
		{
			_activeChartHash = '';
			if (_replayPreviewCard != null)
				_replayPreviewCard.notifySongChanged('', '', false, songName);
		}
		#if sys
		Thread.create(function() {
			var chartHash = '';
			var audioHash = '';
			try
			{
				var roots:Array<String> = [];
				if (modFolder.length > 0)
					roots.push(mobile.StorageUtil.getModsDirectory() + modFolder + '/');
				roots.push('assets/shared/');
				roots.push('assets/full_game/shared/');
				roots.push('assets/base_game/shared/');
				for (root in roots)
				{
					if (gen != _replayLookupGen) return;
					if (!hasActiveVt && chartHash.length == 0)
					{
						var rels = [
							'data/' + songSlug + '/' + diffFile + '.json',
							'data/' + songSlug + '/' + songSlug + '.json'
						];
						for (rel in rels)
						{
							var cp = root + rel;
							if (!sys.FileSystem.exists(cp))
							{
								#if (sys && !windows)
								var ciChart = Paths.resolveCaseInsensitiveInRoot(root, rel);
								if (ciChart != null) cp = ciChart;
								#end
							}
							if (sys.FileSystem.exists(cp))
							{
								chartHash = online.competitive.ChartHasher.computeChartFileHash(cp, 0);
								if (chartHash.length > 0) break;
							}
						}
					}
					if (audioHash.length == 0)
					{
						var instRel = 'songs/' + songSlug + '/Inst.ogg';
						var instPath = root + instRel;
						if (!sys.FileSystem.exists(instPath))
						{
							#if (sys && !windows)
							var ciInst = Paths.resolveCaseInsensitiveInRoot(root, instRel);
							if (ciInst != null) instPath = ciInst;
							#end
						}
						if (sys.FileSystem.exists(instPath))
							audioHash = online.competitive.ChartHasher.computeAudioHash(instPath);
					}
					if (chartHash.length > 0 && audioHash.length > 0) break;
				}
			}
			catch (_:Dynamic) {}
			var hOut = chartHash;
			var aOut = audioHash;
			online.competitive.CompetitiveClient.queueMain(function() {
				if (gen != _replayLookupGen || _replayPreviewCard == null) return;
				if (hOut.length == 0)
				{
					// Check V-Slice mod charts (data/songs/<slug>/<slug>-chart.json) on main thread before OpenFL fallback
					#if sys
					var vsModRoot = (modFolder.length > 0) ? (mobile.StorageUtil.getModsDirectory() + modFolder + '/') : '';
					var vsRel = 'data/songs/' + songSlug + '/';
					var vsRel08 = 'gameplay/songs/' + songSlug + '/';
					var vsExists = (vsModRoot.length > 0 && (sys.FileSystem.exists(vsModRoot + vsRel) || sys.FileSystem.exists(vsModRoot + vsRel08)));
					var vsHasSongsDir = (vsModRoot.length > 0 && (sys.FileSystem.exists(vsModRoot + 'data/songs/') || sys.FileSystem.exists(vsModRoot + 'gameplay/songs/')));
					#if (sys && !windows)
					if (!vsExists && vsModRoot.length > 0)
						vsExists = (Paths.resolveCaseInsensitiveInRoot(vsModRoot, vsRel) != null || Paths.resolveCaseInsensitiveInRoot(vsModRoot, vsRel08) != null);
					if (!vsHasSongsDir && vsModRoot.length > 0)
						vsHasSongsDir = (Paths.resolveCaseInsensitiveInRoot(vsModRoot, 'data/songs/') != null || Paths.resolveCaseInsensitiveInRoot(vsModRoot, 'gameplay/songs/') != null);
					#end
					if (vsExists || vsHasSongsDir || hasActiveVt)
					{
						var prevModDir = Mods.currentModDirectory;
						try
						{
							Mods.currentModDirectory = modFolder;
							var vsSong = backend.VSliceModCompat.tryLoadSongChart(diffFile, songSlug, {path: ''});
							if (vsSong != null)
								hOut = online.competitive.ChartHasher.hashChart(vsSong, 0, 0, true).hash;
						}
						catch (_:Dynamic) {}
						Mods.currentModDirectory = prevModDir;
					}
					#end
				}
				if (hOut.length == 0 && modFolder.length > 0)
				{
					// Check Codename Engine (CNE) charts (songs/<slug>/charts/<diff>.json)
					#if sys
					if (backend.CNECompact.isCodenameModFolder(modFolder))
					{
						try
						{
							var cDiffStr = Difficulty.getString(diffIdx, false);
							var cChart = backend.CNECompact.loadChartForPlay(modFolder, songName, cDiffStr);
							if (cChart != null)
							{
								var cCanon = backend.CNECompact.toCanonicalSwagSong(cChart);
								if (cCanon != null)
									hOut = online.competitive.ChartHasher.hashChart(cCanon, 0, 0, true).hash;
							}
						}
						catch (_:Dynamic) {}
					}
					#end
				}
				if (hOut.length == 0 && !needsAutoLink)
				{
					// OpenFL Assets lookup stays on main thread only when disk scan missed (packed/base charts)
					var assetKeys = [
						'assets/shared/data/' + songSlug + '/' + diffFile + '.json',
						'assets/shared/data/' + songSlug + '/' + songSlug + '.json',
						'shared:assets/shared/data/' + songSlug + '/' + diffFile + '.json',
						'shared:assets/shared/data/' + songSlug + '/' + songSlug + '.json'
					];
					for (ak in assetKeys)
					{
						try
						{
							if (openfl.utils.Assets.exists(ak))
							{
								var parsed = haxe.Json.parse(openfl.utils.Assets.getText(ak));
								hOut = online.competitive.ChartHasher.hashChart(parsed, 0, 0).hash;
								if (hOut.length > 0) break;
							}
						}
						catch (_:Dynamic) {}
					}
				}
				if (needsAutoLink)
				{
					if (hOut.length == 0 || hOut == 'ec8ff76dc2cf09fa7331139c2f7bf2c8fc5617880591cc58cd723236050dbb3a') return;
					var checkKey = modFolder + '|' + hOut;
					if (_verifiedModChecks.exists(checkKey)) return;
					_verifiedModChecks.set(checkKey, true);
					var modCheckKey = 'mod|' + modFolder;
					var runSingleFallback = function() {
						online.competitive.CompetitiveClient.resolveVerifiedModUrlAsync(hOut, function(verifiedUrl, _) {
							if (verifiedUrl.length == 0) return;
							if (!online.mods.GameBananaClient.saveLocalModUrl(modFolder, verifiedUrl)) return;
							if (!_stateAlive || gen != _replayLookupGen || _replayPreviewCard == null) return;
							_activeChartHash = hOut;
							_replayPreviewCard.notifySongChanged(hOut, aOut, true, songName);
						});
					};
					#if sys
					if (!_verifiedModChecks.exists(modCheckKey))
					{
						_verifiedModChecks.set(modCheckKey, true);
						sys.thread.Thread.create(function() {
							var modHashes = online.competitive.ChartHasher.collectModChartHashes(modFolder, 120);
							online.competitive.CompetitiveClient.queueMain(function() {
								if (!_stateAlive) return;
								if (modHashes.length > 0)
								{
									online.competitive.CompetitiveClient.matchModByHashesAsync(modHashes, function(matchedUrl, _) {
										if (matchedUrl.length > 0)
										{
											if (!online.mods.GameBananaClient.saveLocalModUrl(modFolder, matchedUrl)) return;
											if (!_stateAlive || gen != _replayLookupGen || _replayPreviewCard == null) return;
											_activeChartHash = hOut;
											_replayPreviewCard.notifySongChanged(hOut, aOut, true, songName);
										}
										else
										{
											runSingleFallback();
										}
									});
								}
								else
								{
									runSingleFallback();
								}
							});
						});
						return;
					}
					#end
					runSingleFallback();
					return;
				}
				_activeChartHash = hOut;
				_replayPreviewCard.notifySongChanged(hOut, aOut, true, songName);
			});
		});
		#end
	}

	inline private function _updateSongLastDifficulty()
		songs[curSelected].lastDifficulty = Difficulty.getString(curDifficulty, false);

	static function formatCommaInt(n:Int):String
	{
		var neg = n < 0;
		var s = Std.string(neg ? -n : n);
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

	function getRankBadgeAtlas():flixel.graphics.frames.FlxAtlasFrames
	{
		if (_rankBadgeAtlas != null && _rankBadgeAtlas.parent != null && Paths.isGraphicValid(_rankBadgeAtlas.parent))
			return _rankBadgeAtlas;
		var prevBp:Bool = Paths.bypassMods;
		Paths.bypassMods = true;
		_rankBadgeAtlas = Paths.getSparrowAtlas('freeplay/rankbadges', null, false);
		Paths.bypassMods = prevBp;
		return _rankBadgeAtlas;
	}

	function createRankBadgeSprite():FlxSprite
	{
		var spr = new FlxSprite();
		var atlas = getRankBadgeAtlas();
		if (atlas != null)
		{
			spr.frames = atlas;
			spr.animation.addByPrefix('PERFECT', 'PERFECT rank0', 24, false);
			spr.animation.addByPrefix('PERFECTSICK', 'PERFECT rank GOLD', 24, false);
			spr.animation.addByPrefix('EXCELLENT', 'EXCELLENT rank0', 24, false);
			spr.animation.addByPrefix('GREAT', 'GREAT rank0', 24, false);
			spr.animation.addByPrefix('GOOD', 'GOOD rank0', 24, false);
			spr.animation.addByPrefix('LOSS', 'LOSS rank0', 24, false);
		}
		spr.blend = openfl.display.BlendMode.ADD;
		spr.antialiasing = ClientPrefs.data.antialiasing;
		spr.visible = false;
		return spr;
	}

	function playRankSpriteAnim(spr:FlxSprite, rank:Null<String>, animate:Bool = true):Bool
	{
		if (spr == null || spr.frames == null) return false;
		var animName:Null<String> = Highscore.getRankAnimName(rank);
		if (animName == null || !spr.animation.exists(animName))
		{
			spr.visible = false;
			return false;
		}
		var startFrame = 0;
		if (!animate)
		{
			var anim = spr.animation.getByName(animName);
			if (anim != null && anim.numFrames > 0)
				startFrame = anim.numFrames - 1;
		}
		spr.animation.play(animName, true, false, startFrame);
		spr.offset.set(0, 0);
		spr.origin.set(spr.frameWidth * 0.5, spr.frameHeight * 0.5);
		return true;
	}

	private function positionHighscore()
	{
		if (scoreText == null || scoreBG == null || diffText == null)
			return;

		var cardW:Int = SCORE_CARD_W;
		var cardX:Float = FlxG.width - cardW - SCORE_CARD_MARGIN;
		var cardY:Float = 66;
		var isRand:Bool = isCurrentRandom();
		var showVoice:Bool = (!isRand && voiceTrackText != null && voiceTrackText.visible);
		var desiredMode:Int = isRand ? 2 : (showVoice ? 1 : 0);

		var footerTop:Int = showVoice ? 140 : 114;
		var pillRelY:Int = footerTop + 11;
		var cardH:Int = isRand ? 76 : (pillRelY + 36 + 12);
		if (desiredMode != _scoreCardMode)
		{
			_scoreCardMode = desiredMode;
			var cardGfx = _scoreGlassCache.get(desiredMode);
			if (cardGfx == null || cardGfx.isDestroyed)
			{
				cardGfx = trackCardGfx(online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, cardW, cardH, 18, 0xA60A101E, 0x64FFFFFF, 1.0, 0.10));
				if (cardGfx != null) _scoreGlassCache.set(desiredMode, cardGfx);
			}
			if (cardGfx != null && Paths.isGraphicValid(cardGfx))
				scoreBG.loadGraphic(cardGfx);
			if (scoreCardBlur != null)
			{
				var sg = getCachedBlurSlice(_scoreBlurCache, cardX, cardY, cardW, cardH, 18);
				if (sg != null)
				{
					scoreCardBlur.loadGraphic(sg);
					scoreCardBlur.visible = true;
				}
				else
				{
					scoreCardBlur.visible = false;
				}
				scoreCardBlur.setPosition(cardX, cardY);
			}
		}
		scoreBG.x = cardX;
		scoreBG.y = cardY;
		if (scoreCardBlur != null) scoreCardBlur.setPosition(cardX, cardY);
		var hideFooter:Bool = isRand || (player != null && player.playingMusic);
		if (scoreFooterDivider != null)
		{
			scoreFooterDivider.visible = !hideFooter;
			scoreFooterDivider.setPosition(cardX + 18, cardY + footerTop);
		}
		layoutFavoriteCard(cardX, cardY + pillRelY);
		layoutCharacterCard(cardX, cardY + pillRelY);
		refreshAlbumArt();

		if (isRand)
		{
			if (scoreLabelText != null) scoreLabelText.visible = false;
			if (scoreAccText != null) scoreAccText.visible = false;
			if (scoreDivider != null) scoreDivider.visible = false;
			if (starIconSpr != null) starIconSpr.visible = false;
			if (starText != null) starText.visible = false;
			if (starTierText != null) starTierText.visible = false;
			if (voiceTrackText != null) voiceTrackText.visible = false;
			if (rankCardPill != null) rankCardPill.visible = false;
			if (rankCardGlow != null) rankCardGlow.visible = false;
			if (rankCardSpr != null) rankCardSpr.visible = false;
			_rankCardDisplayedKey = null;

			scoreText.size = 24;
			scoreText.x = cardX + 18;
			scoreText.y = cardY + 13;

			diffText.size = 15;
			diffText.color = 0xFFB4C0D7;
			diffText.x = cardX + 18;
			diffText.y = cardY + 44;
			return;
		}

		// Resolve V-Slice Rank badge for current song + difficulty + voice track
		var curRank:Null<String> = null;
		var curRankKey = '';
		#if !switch
		if (songs != null && curSelected >= 0 && curSelected < songs.length && !songs[curSelected].isRandom)
		{
			curRankKey = Highscore.getScoreKey(songs[curSelected].songName, curDifficulty);
			curRank = Highscore.getRank(songs[curSelected].songName, curDifficulty);
		}
		#end
		var hasRank:Bool = (curRank != null && rankCardSpr != null && rankCardSpr.frames != null && Highscore.getRankAnimName(curRank) != null);
		var hideForMusic:Bool = (player != null && player.playingMusic);
		var rightTextEdge:Float = cardX + cardW - (hasRank ? 76 : 18);

		if (hasRank && !hideForMusic)
		{
			var rankCol:Int = Highscore.getRankColor(curRank);
			var pillX:Float = cardX + cardW - 64;
			var pillY:Float = cardY + 11;
			var pillCenterX:Float = pillX + 24;
			var pillCenterY:Float = pillY + 24;

			if (rankCardPill != null)
				rankCardPill.visible = false;

			var fullKey = curRankKey + '|' + curRank;
			var isNewReveal:Bool = (Highscore.pendingRankRevealKey != null && Highscore.pendingRankRevealKey == curRankKey && Highscore.pendingRankRevealRank == curRank);
			if (_rankCardDisplayedKey != fullKey || isNewReveal)
			{
				_rankCardDisplayedKey = fullKey;
				playRankSpriteAnim(rankCardSpr, curRank, true);
				if (rankCardGlow != null)
					playRankSpriteAnim(rankCardGlow, curRank, true);
				if (isNewReveal)
				{
					Highscore.pendingRankRevealKey = null;
					Highscore.pendingRankRevealRank = null;
					if (_rankRevealTween != null) { _rankRevealTween.cancel(); _rankRevealTween = null; }
					rankCardSpr.scale.set(1.45, 1.45);
					_rankRevealTween = FlxTween.tween(rankCardSpr.scale, {x: 0.78, y: 0.78}, 0.36, {
						ease: FlxEase.backOut,
						onComplete: function(_) { _rankRevealTween = null; }
					});
					var sndName:String = Highscore.getRankSoundName(curRank);
					var rankSnd = Paths.sound(sndName, false);
					if (rankSnd != null) FlxG.sound.play(rankSnd, 0.75);
				}
				else
				{
					if (_rankRevealTween != null) { _rankRevealTween.cancel(); _rankRevealTween = null; }
					rankCardSpr.scale.set(0.78, 0.78);
				}
			}
			else if (_rankRevealTween == null)
			{
				rankCardSpr.scale.set(0.78, 0.78);
			}

			rankCardSpr.setPosition(pillCenterX - rankCardSpr.frameWidth * 0.5, pillCenterY - rankCardSpr.frameHeight * 0.5);
			rankCardSpr.visible = true;
			if (rankCardGlow != null)
			{
				rankCardGlow.scale.set(0.96, 0.96);
				rankCardGlow.setPosition(pillCenterX - rankCardGlow.frameWidth * 0.5, pillCenterY - rankCardGlow.frameHeight * 0.5);
				rankCardGlow.visible = true;
			}
		}
		else
		{
			if (rankCardPill != null) rankCardPill.visible = false;
			if (rankCardGlow != null) rankCardGlow.visible = false;
			if (rankCardSpr != null) rankCardSpr.visible = false;
			if (!hasRank) _rankCardDisplayedKey = null;
		}

		if (scoreLabelText != null)
		{
			scoreLabelText.visible = !hideForMusic;
			scoreLabelText.x = cardX + 18;
			scoreLabelText.y = cardY + 13;
		}
		if (starTierText != null)
		{
			starTierText.visible = !hideForMusic && (starTierText.text != null && starTierText.text.length > 0);
			starTierText.x = rightTextEdge - starTierText.fieldWidth;
			starTierText.y = cardY + 13;
		}
		scoreText.size = 28;
		scoreText.x = cardX + 18;
		scoreText.y = cardY + 29;

		if (scoreAccText != null)
		{
			scoreAccText.visible = !hideForMusic;
			scoreAccText.fieldWidth = 116;
			scoreAccText.x = rightTextEdge - scoreAccText.fieldWidth;
			scoreAccText.y = cardY + 37;
			scoreAccText.color = hasRank ? Highscore.getRankColor(curRank) : 0xFF86EFAC;
		}
		if (scoreDivider != null)
		{
			scoreDivider.visible = !hideForMusic;
			scoreDivider.x = cardX + 18;
			scoreDivider.y = cardY + 69;
		}

		diffText.size = 18;
		diffText.color = 0xFFF1F5F9;
		diffText.x = cardX + 18;
		diffText.y = cardY + 80;

		if (starIconSpr != null && starText != null)
		{
			starIconSpr.visible = !hideForMusic;
			starText.visible = !hideForMusic;
			starText.x = cardX + cardW - 18 - starText.fieldWidth;
			starText.y = cardY + (starText.size < 18 ? 82 : 80);
			var tw:Float = (starText.textField != null && starText.textField.textWidth > 0) ? starText.textField.textWidth : 44;
			starIconSpr.x = Math.floor((cardX + cardW - 18) - tw - 22);
			starIconSpr.y = cardY + 81;

			// Shrink diffText slightly if a long difficulty name would crowd the star+keyCount badge
			var availDiffW = Math.max(80, starIconSpr.x - (cardX + 18) - 8);
			diffText.fieldWidth = availDiffW;
			if (diffText.textField != null && diffText.textField.textWidth > availDiffW)
			{
				diffText.size = 15;
				diffText.y = cardY + 82;
			}
		}

		if (voiceTrackText != null && showVoice)
		{
			voiceTrackText.visible = !hideForMusic;
			voiceTrackText.size = 15;
			voiceTrackText.x = cardX + 18;
			voiceTrackText.y = cardY + 110;
		}
	}

	function hideAllVisibleRows()
	{
		for (slot in _visibleSlots)
		{
			slot.songText.visible = slot.songText.active = false;
			slot.icon.visible = slot.icon.active = false;
			if (slot.rankBadge != null) slot.rankBadge.visible = slot.rankBadge.active = false;
			if (slot.favHeart != null) slot.favHeart.visible = slot.favHeart.active = false;
		}
		_visibleSlots = [];
	}

	function resolveCachedIconName(folder:String, iconChar:String):String
	{
		var fKey:String = (folder != null) ? folder : '';
		var cacheKey = '$fKey::$iconChar';
		var cached:String = _iconNameCache.get(cacheKey);
		if (cached != null)
			return cached;

		var prevMod:String = Mods.currentModDirectory;
		Mods.currentModDirectory = fKey;
		var name = 'icons/' + iconChar;
		if (!Paths.fileExists('images/' + name + '.png', IMAGE))
			name = 'icons/icon-' + iconChar;
		if (!Paths.fileExists('images/' + name + '.png', IMAGE))
		{
			if (fKey.length > 0)
			{
				var vsSpec:String = backend.VSliceModCompat.resolveVSliceScriptIconSpec(Paths.mods(fKey + '/'), iconChar);
				if (vsSpec != null)
					name = vsSpec;
				else if (backend.CNECompact.isActive() && backend.CNECompact.isCodenameModFolder(fKey))
				{
					var cneIconPath:String = backend.CNECompact.resolveIconDiskPath(fKey, iconChar);
					name = (cneIconPath != null) ? ('cne::' + cneIconPath) : 'icons/icon-face';
				}
				else
					name = 'icons/icon-face';
			}
			else
				name = 'icons/icon-face';
		}
		Mods.currentModDirectory = prevMod;

		_iconNameCache.set(cacheKey, name);
		return name;
	}

	@:access(backend.Paths)
	@:access(flixel.system.frontEnds.BitmapFrontEnd)
	function getReadyInRamIconName(folder:String, iconChar:String):String
	{
		var fKey:String = (folder != null) ? folder : '';
		var cacheKey = '$fKey::$iconChar';
		var cachedName:String = _iconNameCache.get(cacheKey);
		if (cachedName == null)
			return null;

		if (cachedName == 'icons/icon-face')
			return cachedName;

		if (StringTools.startsWith(cachedName, 'vslice_atlas::'))
		{
			var vKey = '__diskicon::vslice_atlas::' + cachedName.substr(14);
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(vKey)))
				return cachedName;
			return null;
		}
		if (StringTools.startsWith(cachedName, 'cne::'))
		{
			var cnePath = cachedName.substr(5);
			var bakeKey = '__cnebake::' + cnePath.replace('\\', '/');
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(bakeKey)))
				return cachedName;
			var cg:FlxGraphic = FlxG.bitmap.get(cnePath);
			if (Paths.isGraphicValid(cg))
				return cachedName;
			return null;
		}
		if (StringTools.startsWith(cachedName, 'disk::'))
		{
			var dKey = '__diskicon::' + cachedName.substr(6);
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(dKey)))
				return cachedName;
			return null;
		}

		var imgRel = 'images/$cachedName.png';
		if (fKey.length > 0 && Paths.isGraphicValid(Paths.currentTrackedAssets.get('$fKey::$imgRel')))
			return cachedName;
		if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(imgRel)))
			return cachedName;
		if (Paths.isGraphicValid(Paths.currentTrackedAssets.get('__base__::$imgRel')))
			return cachedName;
		return null;
	}

	function resolveFastCachedDiffIconChar(s:SongMetadata, diffIdx:Int):String
	{
		if (s == null) return 'face';
		var baseChar:String = (s.songCharacter != null && s.songCharacter.trim().length > 0) ? s.songCharacter.trim() : 'face';
		if (baseChar != 'face')
			return baseChar;
		var diffName:String = Difficulty.getString(diffIdx, false);
		if (diffName == null) diffName = '';
		var cacheKey = '${s.folder}::${s.songSlug}::${Paths.formatToSongPath(diffName)}';
		if (_diffIconCache.exists(cacheKey))
			return _diffIconCache.get(cacheKey);
		return baseChar;
	}

	#if sys
	function queueAsyncIconLoad(folder:String, iconChar:String):String
	{
		var fKey:String = (folder != null) ? folder : '';
		var cKey:String = (iconChar != null && iconChar.trim().length > 0) ? iconChar.trim() : 'face';
		var cacheKey = '$fKey::$cKey';

		_asyncIconMutex.acquire();
		if (_asyncIconPending.exists(cacheKey))
		{
			// Reprioritize to top of LIFO stack so currently visible row loads next
			for (i in 0..._asyncIconQueue.length)
			{
				if (_asyncIconQueue[i].cacheKey == cacheKey)
				{
					var moved = _asyncIconQueue.splice(i, 1)[0];
					_asyncIconQueue.push(moved);
					break;
				}
			}
		}
		else
		{
			if (_asyncIconQueue.length >= 28)
			{
				var dropped = _asyncIconQueue.shift();
				if (dropped != null)
					_asyncIconPending.remove(dropped.cacheKey);
			}
			_asyncIconPending.set(cacheKey, true);
			_asyncIconQueue.push({cacheKey: cacheKey, folder: fKey, iconChar: cKey});
		}
		var shouldSpawn = !_asyncIconWorkerRunning;
		if (shouldSpawn)
			_asyncIconWorkerRunning = true;
		_asyncIconMutex.release();

		if (shouldSpawn)
			startAsyncIconWorker();
		return cacheKey;
	}

	function startAsyncIconWorker()
	{
		Thread.create(function()
		{
			while (_stateAlive)
			{
				var job:{cacheKey:String, folder:String, iconChar:String} = null;
				_asyncIconMutex.acquire();
				if (_asyncIconQueue.length > 0)
					job = _asyncIconQueue.pop();
				else
					_asyncIconWorkerRunning = false;
				_asyncIconMutex.release();

				if (job == null)
					break;

				var resolvedName:String = null;
				var isModOverride = false;
				var bytes:haxe.io.Bytes = null;
				try
				{
					var ic:String = job.iconChar;
					var cands:Array<String> = ['icons/$ic', 'icons/icon-$ic', 'icons/$ic-icons', 'icons/$ic-icon'];
					for (cand in cands)
					{
						var modHit:String = Paths.resolveModRelativePathForFolder(job.folder, 'images/$cand.png', false);
						if (modHit != null && FileSystem.exists(modHit) && !FileSystem.isDirectory(modHit))
						{
							resolvedName = cand;
							isModOverride = true;
							bytes = sys.io.File.getBytes(modHit);
							break;
						}
					}
					if (bytes == null)
					{
						for (cand in ['icons/$ic', 'icons/icon-$ic'])
						{
							var sharedDisk:String = Paths.getSharedPath('images/$cand.png');
							if (sharedDisk != null && FileSystem.exists(sharedDisk) && !FileSystem.isDirectory(sharedDisk))
							{
								resolvedName = cand;
								isModOverride = false;
								bytes = sys.io.File.getBytes(sharedDisk);
								break;
							}
						}
					}
				}
				catch (_:Dynamic)
				{
					bytes = null;
				}

				_asyncIconMutex.acquire();
				_asyncIconPending.remove(job.cacheKey);
				if (_stateAlive)
				{
					_asyncIconReady.push({
						cacheKey: job.cacheKey,
						folder: job.folder,
						iconChar: job.iconChar,
						resolvedName: resolvedName,
						isModOverride: isModOverride,
						bytes: bytes
					});
				}
				_asyncIconMutex.release();
			}
			_asyncIconMutex.acquire();
			_asyncIconWorkerRunning = false;
			_asyncIconMutex.release();
		});
	}

	function pollAsyncIcons()
	{
		var batch:Array<{cacheKey:String, folder:String, iconChar:String, resolvedName:String, isModOverride:Bool, bytes:haxe.io.Bytes}> = null;
		_asyncIconMutex.acquire();
		if (_asyncIconReady.length > 0)
		{
			var take:Int = _asyncIconReady.length > 3 ? 3 : _asyncIconReady.length;
			batch = _asyncIconReady.splice(0, take);
		}
		_asyncIconMutex.release();

		if (batch == null || !_stateAlive)
			return;

		for (item in batch)
		{
			var finalName:String = item.resolvedName;
			if (item.bytes != null && finalName != null)
			{
				var bmp:BitmapData = null;
				try { bmp = BitmapData.fromBytes(item.bytes); } catch (_:Dynamic) { bmp = null; }
				if (bmp != null)
				{
					var imgRel = 'images/$finalName.png';
					var assetCacheKey:String = imgRel;
					if (item.isModOverride && item.folder.length > 0)
						assetCacheKey = '${item.folder}::$imgRel';
					else if (Mods.getGlobalMods().length > 0 || Paths.resolveModRelativePathForFolder('', imgRel, false) != null)
						assetCacheKey = '__base__::$imgRel';
					Paths.cacheBitmap(imgRel, null, bmp, false, assetCacheKey);
				}
				else
				{
					finalName = 'icons/icon-face';
				}
			}
			else
			{
				// Check embedded APK/OpenFL assets or uncommon Codename subpack paths on main thread
				finalName = null;
				for (cand in ['icons/${item.iconChar}', 'icons/icon-${item.iconChar}'])
				{
					var assetPath = 'assets/shared/images/$cand.png';
					if (Assets.exists(assetPath, IMAGE))
					{
						var prevBp:Bool = Paths.bypassMods;
						Paths.bypassMods = true;
						var g = Paths.image(cand, null, false);
						Paths.bypassMods = prevBp;
						if (Paths.isGraphicValid(g))
						{
							finalName = cand;
							break;
						}
					}
				}
				if (finalName == null && item.folder.length > 0)
				{
					var vsSpec:String = backend.VSliceModCompat.resolveVSliceScriptIconSpec(Paths.mods(item.folder + '/'), item.iconChar);
					if (vsSpec != null)
						finalName = vsSpec;
				}
				if (finalName == null && item.folder.length > 0 && backend.CNECompact.isActive() && backend.CNECompact.isCodenameModFolder(item.folder))
				{
					var cneIconPath:String = backend.CNECompact.resolveIconDiskPath(item.folder, item.iconChar);
					if (cneIconPath != null)
						finalName = 'cne::' + cneIconPath;
				}
				if (finalName == null)
					finalName = 'icons/icon-face';
			}

			_iconNameCache.set(item.cacheKey, finalName);

			for (slot in _rowPool)
			{
				if (slot.boundSong != null && !slot.boundSong.isRandom && slot.iconLoadingKey == item.cacheKey)
				{
					var prevMod:String = Mods.currentModDirectory;
					Mods.currentModDirectory = item.folder;
					slot.icon.changeIcon(item.iconChar, false, finalName);
					Mods.currentModDirectory = prevMod;
					slot.iconChar = item.iconChar;
					slot.icon.sprTracker = slot.songText;
					slot.iconDeferred = false;
					slot.iconLoadingKey = null;
					var isVis:Bool = _visibleSlots.contains(slot);
					slot.icon.visible = slot.icon.active = isVis;
				}
			}
		}
	}
	#end

	function bindRowSlot(slot:FreeplayRowSlot, s:SongMetadata, filteredIdx:Int, deferIcon:Bool = false)
	{
		slot.lastUsedTick = ++_rowTick;
		slot.boundFilteredIdx = filteredIdx;
		slot.songText.targetY = filteredIdx;

		if (slot.boundSong == s)
		{
			if (slot.iconDeferred && !deferIcon && !s.isRandom)
			{
				var defChar:String = (filteredIdx == curSelected) ? resolveFastCachedDiffIconChar(s, curDifficulty) : s.songCharacter;
				var readyDefKey:String = getReadyInRamIconName(s.folder, defChar);
				if (readyDefKey != null)
				{
					var prevModDef:String = Mods.currentModDirectory;
					Mods.currentModDirectory = s.folder;
					slot.iconChar = defChar;
					slot.icon.changeIcon(defChar, false, readyDefKey);
					slot.icon.sprTracker = slot.songText;
					slot.iconDeferred = false;
					slot.iconLoadingKey = null;
					Mods.currentModDirectory = prevModDef;
				}
				#if sys
				else
				{
					slot.iconChar = defChar;
					slot.iconLoadingKey = queueAsyncIconLoad(s.folder, defChar);
				}
				#else
				else
				{
					var prevModDef2:String = Mods.currentModDirectory;
					Mods.currentModDirectory = s.folder;
					var syncKey:String = resolveCachedIconName(s.folder, defChar);
					slot.iconChar = defChar;
					slot.icon.changeIcon(defChar, false, syncKey);
					slot.icon.sprTracker = slot.songText;
					slot.iconDeferred = false;
					slot.iconLoadingKey = null;
					Mods.currentModDirectory = prevModDef2;
				}
				#end
			}
			return;
		}

		// always build Freeplay row alphabet from the pre-cached base alphabet atlas
		if (slot.songText.text != s.songName)
		{
			var prevBypass:Bool = Paths.bypassMods;
			Paths.bypassMods = true;
			slot.songText.alpha = 1.0;
			slot.songText.setScale(1.0, 1.0);
			slot.songText.setPosition(90, 320);
			slot.songText.text = s.songName;
			for (ltr in slot.songText.letters)
				if (ltr != null) ltr.alpha = 1.0;
			Paths.bypassMods = prevBypass;
		}

		if (s.cachedBaseScale < 0)
		{
			if (slot.songText.scaleX != 1.0 || slot.songText.scaleY != 1.0)
				slot.songText.setScale(1.0, 1.0);
			s.cachedBaseScale = Math.min(1, 860 / Math.max(1, slot.songText.width));
		}
		slot.baseScale = s.cachedBaseScale;
		if (Math.abs(slot.songText.scaleX - slot.baseScale) > 0.001)
			slot.songText.setScale(slot.baseScale, slot.baseScale);
		slot.songText.snapToPosition();

		if (s.isRandom)
		{
			if (slot.iconSwapTween != null)
			{
				slot.iconSwapTween.cancel();
				slot.iconSwapTween = null;
			}
			slot.iconAnimScaleX = 1.0;
			slot.iconAnimScaleY = 1.0;
			slot.iconAnimAngle = 0.0;
			slot.iconAnimOffsetY = 0.0;
			slot.iconAnimAlpha = 1.0;
			slot.iconDeferred = false;
			slot.iconLoadingKey = null;
			slot.iconChar = '__random__';
			@:privateAccess { slot.icon.char = '__random__'; slot.icon.resolvedOverride = '__random__'; }
			slot.icon.visible = slot.icon.active = false;
			slot.icon.sprTracker = null;
			slot.boundSong = s;
			return;
		}

		if (slot.iconSwapTween != null)
		{
			slot.iconSwapTween.cancel();
			slot.iconSwapTween = null;
		}
		slot.iconAnimScaleX = 1.0;
		slot.iconAnimScaleY = 1.0;
		slot.iconAnimAngle = 0.0;
		slot.iconAnimOffsetY = 0.0;
		slot.iconAnimAlpha = 1.0;
		if (deferIcon)
		{
			slot.iconDeferred = true;
			slot.iconLoadingKey = null;
			slot.icon.sprTracker = slot.songText;
		}
		else
		{
			var initialIconChar:String = (filteredIdx == curSelected) ? resolveFastCachedDiffIconChar(s, curDifficulty) : s.songCharacter;
			var readyIconKey:String = getReadyInRamIconName(s.folder, initialIconChar);
			if (readyIconKey != null)
			{
				var prevMod:String = Mods.currentModDirectory;
				Mods.currentModDirectory = s.folder;
				slot.iconChar = initialIconChar;
				slot.icon.changeIcon(initialIconChar, false, readyIconKey);
				slot.icon.sprTracker = slot.songText;
				slot.iconDeferred = false;
				slot.iconLoadingKey = null;
				Mods.currentModDirectory = prevMod;
			}
			#if sys
			else
			{
				slot.iconChar = initialIconChar;
				slot.iconDeferred = true;
				slot.iconLoadingKey = queueAsyncIconLoad(s.folder, initialIconChar);
				slot.icon.sprTracker = slot.songText;
			}
			#else
			else
			{
				var prevModSync:String = Mods.currentModDirectory;
				Mods.currentModDirectory = s.folder;
				var iconKey:String = resolveCachedIconName(s.folder, initialIconChar);
				slot.iconChar = initialIconChar;
				slot.icon.changeIcon(initialIconChar, false, iconKey);
				slot.icon.sprTracker = slot.songText;
				slot.iconDeferred = false;
				slot.iconLoadingKey = null;
				Mods.currentModDirectory = prevModSync;
			}
			#end
		}

		slot.boundSong = s;
	}

	function getOrAcquireRow(s:SongMetadata, filteredIdx:Int, minVis:Int, maxVis:Int, deferIcon:Bool = false):FreeplayRowSlot
	{
		for (slot in _rowPool)
		{
			if (slot.boundSong == s)
			{
				bindRowSlot(slot, s, filteredIdx, deferIcon);
				return slot;
			}
		}

		if (_rowPool.length < MAX_ROW_POOL)
		{
			var prevBpRow:Bool = Paths.bypassMods;
			Paths.bypassMods = true;
			var songText = new Alphabet(90, 320, '', true);
			songText.visible = songText.active = songText.isMenuItem = false;
			grpSongs.add(songText);

			var icon = new HealthIcon('face', false, false);
			icon.visible = icon.active = false;
			iconGroup.add(icon);
			Paths.bypassMods = prevBpRow;

			var rankBadge:FlxSprite = createRankBadgeSprite();
			rankBadge.visible = rankBadge.active = false;
			rankGroup.add(rankBadge);

			var favHeart = new FlxSprite().loadGraphic(heartGfx(36, true, true));
			favHeart.antialiasing = true;
			favHeart.visible = favHeart.active = false;
			favGroup.add(favHeart);

			var slot:FreeplayRowSlot = {
				songText: songText,
				icon: icon,
				baseScale: 1.0,
				boundSong: null,
				boundFilteredIdx: -1,
				lastUsedTick: 0,
				iconChar: 'face',
				iconAnimScaleX: 1.0,
				iconAnimScaleY: 1.0,
				iconAnimAngle: 0.0,
				iconAnimOffsetY: 0.0,
				iconAnimAlpha: 1.0,
				iconSwapTween: null,
				iconDeferred: false,
				iconLoadingKey: null,
				rankBadge: rankBadge,
				rankBadgeKey: null,
				favHeart: favHeart
			};
			_rowPool.push(slot);
			bindRowSlot(slot, s, filteredIdx, deferIcon);
			return slot;
		}

		var oldest:FreeplayRowSlot = null;
		for (slot in _rowPool)
		{
			var inWindow = false;
			if (slot.boundSong != null)
			{
				for (idx in minVis...maxVis)
				{
					if (songs[idx] == slot.boundSong)
					{
						inWindow = true;
						break;
					}
				}
			}
			if (!inWindow && (oldest == null || slot.lastUsedTick < oldest.lastUsedTick))
				oldest = slot;
		}
		if (oldest == null)
			oldest = _rowPool[0];

		bindRowSlot(oldest, s, filteredIdx, deferIcon);
		return oldest;
	}

	var _drawDistance:Int = 4;
	public function updateTexts(elapsed:Float = 0.0)
	{
		// On large jumps / wraparound (e.g. song 0 <-> 800), snap near target so we keep a smooth
		// slide-in without sweeping across hundreds of off-screen rows & loading hundreds of icons
		var jumpGap:Float = curSelected - lerpSelected;
		if (Math.abs(jumpGap) > 14.0)
			lerpSelected = curSelected + (jumpGap > 0 ? -5.5 : 5.5);

		lerpSelected = FlxMath.lerp(curSelected, lerpSelected, Math.exp(-elapsed * 9.6));
		hideAllVisibleRows();
		if (songs.length < 1)
			return;

		var activeDrawDist:Int = (FlxG.camera.zoom < 0.96) ? 6 : _drawDistance;
		var min = Math.round(Math.max(0, Math.min(songs.length, lerpSelected - activeDrawDist)));
		var max = Math.round(Math.max(0, Math.min(songs.length, lerpSelected + activeDrawDist)));
		var fastScrolling = (Math.abs(curSelected - lerpSelected) > 3.5);
		for (i in min...max)
		{
			var s:SongMetadata = songs[i];
			var slot:FreeplayRowSlot = getOrAcquireRow(s, i, min, max, fastScrolling);
			var item:Alphabet = slot.songText;
			var icon:HealthIcon = slot.icon;
			item.visible = item.active = true;

			var rowAlpha:Float = (i == curSelected) ? 1.0 : 0.6;
			item.alpha = rowAlpha;

			var dist = Math.abs(item.targetY - lerpSelected);
			var dynScale = Math.max(0.56, 1.0 - dist * 0.14);
			var targetScale:Float = slot.baseScale * dynScale;
			if (Math.abs(item.scaleX - targetScale) > 0.002)
				item.setScale(targetScale, targetScale);

			var bobY:Float = ClientPrefs.data.reduceMotion ? 0 : Math.sin(floatTimer * 2.2 + i * 0.6) * 4.5;
			item.x = (FlxG.width - item.width) * 0.5 - (s.isRandom ? 0 : 45);
			item.y = ((item.targetY - lerpSelected) * 1.25 * item.distancePerItem.y) + item.startPosition.y + bobY;

			icon.visible = icon.active = !s.isRandom && !slot.iconDeferred;
			icon.alpha = rowAlpha * slot.iconAnimAlpha;
			icon.scale.set(dynScale * slot.iconAnimScaleX, dynScale * slot.iconAnimScaleY);
			icon.angle = slot.iconAnimAngle;
			icon.setPosition(item.x + item.width + 12, item.y - 30 + slot.iconAnimOffsetY);

			if (slot.favHeart != null)
			{
				var showFav = !s.isRandom && ClientPrefs.isSongFavorited(s.folder, s.songName);
				if (showFav)
				{
					var hScale = dynScale * 0.92;
					slot.favHeart.visible = slot.favHeart.active = true;
					slot.favHeart.alpha = rowAlpha;
					slot.favHeart.scale.set(hScale, hScale);
					var iconRightX:Float = icon.visible ? (icon.x + Math.max(icon.width, 108 * dynScale)) : (item.x + item.width + 18);
					// vertically dead-centered to the alphabet row midpoint
					slot.favHeart.setPosition(
						iconRightX + 10 * dynScale,
						item.y + (item.height - slot.favHeart.frameHeight) * 0.5
					);
				}
				else
				{
					slot.favHeart.visible = slot.favHeart.active = false;
				}
			}

			if (slot.rankBadge != null)
			{
				var rowRank:Null<String> = null;
				#if !switch
				if (!s.isRandom)
				{
					if (i == curSelected)
						rowRank = Highscore.getRank(s.songName, curDifficulty);
					else
					{
						rowRank = Highscore.getRankByDiffName(s.songName, lastDifficultyName, '');
						if (rowRank == null && s.lastDifficulty != null && s.lastDifficulty.length > 0 && s.lastDifficulty != lastDifficultyName)
							rowRank = Highscore.getRankByDiffName(s.songName, s.lastDifficulty, '');
					}
				}
				#end
				if (rowRank != null && slot.rankBadge.frames != null && Highscore.getRankAnimName(rowRank) != null)
				{
					if (slot.rankBadgeKey != rowRank)
					{
						slot.rankBadgeKey = rowRank;
						playRankSpriteAnim(slot.rankBadge, rowRank, i == curSelected);
					}
					var bScale = dynScale * 0.76;
					slot.rankBadge.visible = slot.rankBadge.active = true;
					slot.rankBadge.alpha = rowAlpha;
					slot.rankBadge.scale.set(bScale, bScale);
					slot.rankBadge.setPosition(
						item.x - 36 * dynScale - slot.rankBadge.frameWidth * 0.5,
						item.y + item.height * 0.5 - slot.rankBadge.frameHeight * 0.5
					);
				}
				else
				{
					slot.rankBadgeKey = null;
					slot.rankBadge.visible = slot.rankBadge.active = false;
				}
			}
			_visibleSlots.push(slot);
		}
	}

	#if sys
	function pumpDiffIconWorker()
	{
		if (_diffIconWorkerActive || _diffIconQueue.length == 0 || !_stateAlive) return;
		_diffIconWorkerActive = true;
		var job = _diffIconQueue.pop(); // LIFO: prioritize the song the user is currently hovering on
		sys.thread.Thread.create(function()
		{
			var foundOpp:String = null;
			try
			{
				if (job.diskChart != null)
					foundOpp = readChartPlayer2Fast(job.diskChart);
				if ((foundOpp == null || foundOpp.length == 0) && job.diskMeta != null)
				{
					var rawMeta = File.getContent(job.diskMeta);
					var oppReg = ~/"opponent"\s*:\s*"([^"]+)"/;
					if (rawMeta != null && oppReg.match(rawMeta))
						foundOpp = oppReg.matched(1).trim();
				}
			}
			catch (_:Dynamic) {}
			online.OnlineManager.runOnMain(function()
			{
				_diffIconPending.remove(job.cacheKey);
				_diffIconWorkerActive = false;
				if (!_stateAlive)
				{
					_diffIconQueue = [];
					return;
				}
				var finalResolved:String = job.fallbackChar;
				if (foundOpp != null && foundOpp.length > 0)
				{
					var pMod:String = Mods.currentModDirectory;
					Mods.currentModDirectory = job.modDirSnap;
					try
					{
						var iconCandidate:String = null;
						var charPaths:Array<String> = [];
						#if MODS_ALLOWED
						charPaths.push(Paths.modFolders('characters/$foundOpp.json'));
						charPaths.push(Paths.modFolders('data/characters/$foundOpp.json'));
						charPaths.push(Paths.modFolders('shared/data/characters/$foundOpp.json'));
						#end
						charPaths.push(Paths.getPath('characters/$foundOpp.json', TEXT));
						charPaths.push(Paths.getPath('data/characters/$foundOpp.json', TEXT));
						for (chp in charPaths)
						{
							if (chp == null) continue;
							var rawChar:String = null;
							if (FileSystem.exists(chp)) rawChar = File.getContent(chp);
							else if (openfl.utils.Assets.exists(chp)) rawChar = openfl.utils.Assets.getText(chp);
							if (rawChar != null)
							{
								var hiReg = ~/"healthicon"\s*:\s*"([^"]+)"/;
								if (hiReg.match(rawChar)) { iconCandidate = hiReg.matched(1).trim(); break; }
								var vsHiReg = ~/"healthIcon"\s*:\s*\{[^}]*"id"\s*:\s*"([^"]+)"/;
								if (vsHiReg.match(rawChar)) { iconCandidate = vsHiReg.matched(1).trim(); break; }
							}
						}
						if (iconCandidate == null || iconCandidate.length == 0) iconCandidate = foundOpp;
						var testKey:String = resolveCachedIconName(job.modDirSnap, iconCandidate);
						if (testKey != null && testKey != 'icons/icon-face')
							finalResolved = iconCandidate;
					}
					catch (_:Dynamic) {}
					Mods.currentModDirectory = pMod;
				}
				_diffIconCache.set(job.cacheKey, finalResolved);
				if (songs != null && curSelected >= 0 && curSelected < songs.length
					&& songs[curSelected].songName == job.songNameSnap
					&& songs[curSelected].folder == job.modDirSnap
					&& curDifficulty == job.diffIdxSnap)
				{
					updateSelectedDifficultyIcon(true, 1);
				}
				pumpDiffIconWorker();
			});
		});
	}

	static function readChartPlayer2Fast(chartPath:String):String
	{
		try
		{
			var p2Reg = ~/"player2"\s*:\s*"([^"]+)"/;
			var stat = FileSystem.stat(chartPath);
			if (stat != null && stat.size > 32768)
			{
				var inp = File.read(chartPath, false);
				try
				{
					var head:String = inp.readString(8192);
					if (p2Reg.match(head))
					{
						inp.close();
						return p2Reg.matched(1).trim();
					}
					inp.seek(stat.size - 16384, sys.io.FileSeek.SeekBegin);
					var tail:String = inp.readString(16384);
					inp.close();
					if (p2Reg.match(tail))
						return p2Reg.matched(1).trim();
				}
				catch (_:Dynamic)
				{
					try { inp.close(); } catch (_:Dynamic) {}
				}
			}
			var raw = File.getContent(chartPath);
			if (raw != null && p2Reg.match(raw))
				return p2Reg.matched(1).trim();
		}
		catch (_:Dynamic) {}
		return null;
	}
	#end

	function resolveDifficultyIconChar(s:SongMetadata, diffIdx:Int):String
	{
		if (s == null) return 'face';
		if (s.songCharacter != null && s.songCharacter.trim().length > 0 && s.songCharacter.trim() != 'face')
			return s.songCharacter.trim();

		var diffName:String = Difficulty.getString(diffIdx, false);
		if (diffName == null) diffName = '';
		var songSlug = Paths.formatToSongPath(s.songName);
		var diffSlug = Paths.formatToSongPath(diffName);
		var activeVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		var cacheKey = '${s.folder}::$songSlug::$diffSlug::$activeVt';
		if (_diffIconCache.exists(cacheKey))
			return _diffIconCache.get(cacheKey);

		var resolved:String = s.songCharacter;
		var prevMod:String = Mods.currentModDirectory;
		Mods.currentModDirectory = s.folder;
		try
		{
			var opponentChar:String = null;
			var formatted:String = Highscore.formatSong(s.songName, diffIdx);
			var chartCandidates:Array<String> = [];
			#if MODS_ALLOWED
			chartCandidates.push(Paths.modsJson('$songSlug/$formatted'));
			#end
			chartCandidates.push(Paths.json('$songSlug/$formatted'));

			var metaCandidates:Array<String> = (diffSlug.length > 0)
				? [
					'data/songs/$songSlug/$songSlug-metadata-$diffSlug.json',
					'data/songs/$songSlug/$songSlug-metadata.json',
					'gameplay/songs/$songSlug/$songSlug-metadata-$diffSlug.json',
					'gameplay/songs/$songSlug/$songSlug-metadata.json'
				]
				: [
					'data/songs/$songSlug/$songSlug-metadata.json',
					'gameplay/songs/$songSlug/$songSlug-metadata.json'
				];
			var metaPathsAll:Array<String> = [];
			for (mc in metaCandidates)
			{
				#if MODS_ALLOWED
				metaPathsAll.push(Paths.modFolders(mc));
				metaPathsAll.push(Paths.modFolders('shared/' + mc));
				#end
				metaPathsAll.push(Paths.getPath(mc, TEXT));
			}

			#if sys
			// check if any chart or metadata exists on disk; if so, resolve asynchronously off main thread
			var diskChart:String = null;
			for (cp in chartCandidates)
				if (cp != null && FileSystem.exists(cp)) { diskChart = cp; break; }
			var diskMeta:String = null;
			for (mp in metaPathsAll)
				if (mp != null && FileSystem.exists(mp)) { diskMeta = mp; break; }

			if (diskChart != null || diskMeta != null)
			{
				if (!_diffIconPending.exists(cacheKey))
				{
					_diffIconPending.set(cacheKey, true);
					_diffIconQueue.push({
						cacheKey: cacheKey,
						diskChart: diskChart,
						diskMeta: diskMeta,
						modDirSnap: s.folder != null ? s.folder : '',
						songNameSnap: s.songName,
						fallbackChar: s.songCharacter,
						diffIdxSnap: diffIdx
					});
					pumpDiffIconWorker();
				}
				Mods.currentModDirectory = prevMod;
				return resolved;
			}
			#end

			var rawChart:String = null;
			for (chartPath in chartCandidates)
			{
				if (chartPath == null) continue;
				if (openfl.utils.Assets.exists(chartPath))
				{
					rawChart = openfl.utils.Assets.getText(chartPath);
					break;
				}
			}

			if (rawChart != null)
			{
				var p2Reg = ~/"player2"\s*:\s*"([^"]+)"/;
				if (p2Reg.match(rawChart))
					opponentChar = p2Reg.matched(1).trim();
			}

			// V-Slice metadata fallback (e.g. <song>-metadata-<variation>.json)
			if (opponentChar == null || opponentChar.length == 0)
			{
				for (mp in metaPathsAll)
				{
					if (mp == null) continue;
					var rawMeta:String = null;
					if (openfl.utils.Assets.exists(mp))
						rawMeta = openfl.utils.Assets.getText(mp);
					if (rawMeta != null)
					{
						var oppReg = ~/"opponent"\s*:\s*"([^"]+)"/;
						if (oppReg.match(rawMeta))
						{
							opponentChar = oppReg.matched(1).trim();
							break;
						}
					}
				}
			}

			if (opponentChar != null && opponentChar.length > 0)
			{
				var iconCandidate:String = null;
				var charPaths:Array<String> = [];
				#if MODS_ALLOWED
				charPaths.push(Paths.modFolders('characters/$opponentChar.json'));
				charPaths.push(Paths.modFolders('data/characters/$opponentChar.json'));
				charPaths.push(Paths.modFolders('shared/data/characters/$opponentChar.json'));
				#end
				charPaths.push(Paths.getPath('characters/$opponentChar.json', TEXT));
				charPaths.push(Paths.getPath('data/characters/$opponentChar.json', TEXT));
				for (cp in charPaths)
				{
					if (cp == null) continue;
					var rawChar:String = null;
					#if sys
					if (FileSystem.exists(cp))
						rawChar = File.getContent(cp);
					#end
					if (rawChar == null && openfl.utils.Assets.exists(cp))
						rawChar = openfl.utils.Assets.getText(cp);
					if (rawChar != null)
					{
						var hiReg = ~/"healthicon"\s*:\s*"([^"]+)"/;
						if (hiReg.match(rawChar))
						{
							iconCandidate = hiReg.matched(1).trim();
							break;
						}
						var vsHiReg = ~/"healthIcon"\s*:\s*\{[^}]*"id"\s*:\s*"([^"]+)"/;
						if (vsHiReg.match(rawChar))
						{
							iconCandidate = vsHiReg.matched(1).trim();
							break;
						}
					}
				}
				if (iconCandidate == null || iconCandidate.length == 0)
					iconCandidate = opponentChar;

				var testKey:String = resolveCachedIconName(s.folder, iconCandidate);
				if (testKey != null && testKey != 'icons/icon-face')
					resolved = iconCandidate;
			}
		}
		catch (_:Dynamic) {}
		Mods.currentModDirectory = prevMod;

		_diffIconCache.set(cacheKey, resolved);
		return resolved;
	}

	function updateSelectedDifficultyIcon(animate:Bool, dir:Int = 1)
	{
		if (!_stateAlive || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;
		var s:SongMetadata = songs[curSelected];
		var slot:FreeplayRowSlot = null;
		for (cand in _rowPool)
		{
			if (cand.boundSong == s)
			{
				slot = cand;
				break;
			}
		}
		if (slot == null || slot.icon == null)
			return;

		var targetChar:String = resolveDifficultyIconChar(s, curDifficulty);
		if (targetChar == null || targetChar.length == 0)
			targetChar = s.songCharacter;

		if (slot.iconChar == targetChar)
			return;

		var readyKey:String = getReadyInRamIconName(s.folder, targetChar);
		#if sys
		if (readyKey == null && !animate)
		{
			slot.iconChar = targetChar;
			slot.iconDeferred = true;
			slot.iconLoadingKey = queueAsyncIconLoad(s.folder, targetChar);
			return;
		}
		#end
		var targetKey:String = (readyKey != null) ? readyKey : resolveCachedIconName(s.folder, targetChar);

		if (slot.iconSwapTween != null)
		{
			slot.iconSwapTween.cancel();
			slot.iconSwapTween = null;
		}

		inline function applyIconNow()
		{
			var prevMod:String = Mods.currentModDirectory;
			Mods.currentModDirectory = s.folder;
			slot.icon.changeIcon(targetChar, false, targetKey);
			Mods.currentModDirectory = prevMod;
			slot.iconChar = targetChar;
			slot.iconDeferred = false;
			slot.iconLoadingKey = null;
		}

		if (!animate || ClientPrefs.data.reduceMotion)
		{
			applyIconNow();
			slot.iconAnimScaleX = 1.0;
			slot.iconAnimScaleY = 1.0;
			slot.iconAnimAngle = 0.0;
			slot.iconAnimOffsetY = 0.0;
			slot.iconAnimAlpha = 1.0;
			return;
		}

		var sign:Float = (dir < 0) ? -1.0 : 1.0;
		slot.iconChar = targetChar;
		slot.iconSwapTween = FlxTween.tween(slot, {
			iconAnimScaleX: 0.04,
			iconAnimScaleY: 1.16,
			iconAnimOffsetY: -10.0,
			iconAnimAngle: -12.0 * sign,
			iconAnimAlpha: 0.65
		}, 0.10, {
			ease: FlxEase.quadIn,
			onComplete: function(_)
			{
				if (!_stateAlive || slot.boundSong != s)
				{
					slot.iconSwapTween = null;
					return;
				}
				applyIconNow();
				slot.iconAnimAngle = 14.0 * sign;
				slot.iconAnimScaleY = 1.22;
				slot.iconAnimOffsetY = -12.0;
				slot.iconSwapTween = FlxTween.tween(slot, {
					iconAnimScaleX: 1.0,
					iconAnimScaleY: 1.0,
					iconAnimOffsetY: 0.0,
					iconAnimAngle: 0.0,
					iconAnimAlpha: 1.0
				}, 0.26, {
					ease: FlxEase.backOut,
					onComplete: function(_) { slot.iconSwapTween = null; }
				});
			}
		});
	}

	function songHasDifficultyChart(songName:String, diffName:String):Bool
	{
		var songSlug = Paths.formatToSongPath(songName);
		var diffSlug = Paths.formatToSongPath(diffName);
		var cacheKey = '${Mods.currentModDirectory}::$songSlug::$diffSlug';
		if (_diffChartExistsCache.exists(cacheKey))
			return _diffChartExistsCache.get(cacheKey);

		var candidates:Array<String> = [songSlug];
		var rawLegacy:String = (songName != null) ? songName.trim().toLowerCase().replace(' ', '-') : '';
		if (rawLegacy.length > 0 && rawLegacy != songSlug && !candidates.contains(rawLegacy))
			candidates.push(rawLegacy);
		if (songSlug == 'dad-battle') candidates.push('dadbattle');
		else if (songSlug == 'dadbattle') candidates.push('dad-battle');

		var found = false;
		for (cand in candidates)
		{
			var jsonRel = '$cand/$cand-$diffSlug';
			var path:String = Paths.json(jsonRel);
			#if sys
			if (FileSystem.exists(path)) { found = true; break; }
			#end
			if (Assets.exists(path, TEXT)) { found = true; break; }

			var sharedPath:String = Paths.getSharedPath('data/$jsonRel.json');
			#if sys
			if (FileSystem.exists(sharedPath)) { found = true; break; }
			#end
			if (Assets.exists(sharedPath, TEXT)) { found = true; break; }

			if (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.hasDifficultyChart(cand, diffSlug))
			{
				found = true;
				break;
			}
			if (backend.CNECompact.isActive() && backend.CNECompact.hasDifficultyChart(Mods.currentModDirectory, cand, diffSlug))
			{
				found = true;
				break;
			}
		}
		_diffChartExistsCache.set(cacheKey, found);
		return found;
	}

	function syncSelectedSongContext(clampDifficulty:Bool = true):SongMetadata
	{
		if (songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return null;

		var selectedSong:SongMetadata = songs[curSelected];
		if (selectedSong == null || selectedSong.isRandom)
			return null;
		Mods.currentModDirectory = selectedSong.folder;
		PlayState.storyWeek = selectedSong.week;
		if (WeekData.getCurrentWeek() != null)
			Difficulty.loadFromWeek();
		else
			Difficulty.resetList();

		var usedCodenameDiffs = false;
		if (backend.CNECompact.isActive())
		{
			var cneEntry = backend.CNECompact.getSongEntry(selectedSong.folder, selectedSong.songName);
			if (cneEntry != null && cneEntry.difficulties != null && cneEntry.difficulties.length > 0)
			{
				Difficulty.list = [for (d in cneEntry.difficulties) d.length > 0 ? (d.substr(0, 1).toUpperCase() + d.substr(1)) : d];
				usedCodenameDiffs = true;
			}
		}
		if (!usedCodenameDiffs && Difficulty.list.length > 1)
		{
			var filtered:Array<String> = [];
			for (d in Difficulty.list)
			{
				var dl = Paths.formatToSongPath(d);
				if (dl != 'easy' && dl != 'normal' && dl != 'hard')
				{
					if (songHasDifficultyChart(selectedSong.songName, dl))
						filtered.push(d);
				}
				else
					filtered.push(d);
			}
			if (filtered.length > 0)
				Difficulty.list = filtered;
		}

		if (clampDifficulty && (curDifficulty < 0 || curDifficulty >= Difficulty.list.length))
		{
			curDifficulty = Math.round(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
			if (curDifficulty >= Difficulty.list.length)
				curDifficulty = 0;
		}
		var curVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
		if (curVt.length > 0)
		{
			var vtDiffs:Array<String> = backend.VSliceModCompat.getDifficultiesForVoiceTrack(selectedSong.folder, selectedSong.songName, curVt);
			if (vtDiffs != null && vtDiffs.length > 0)
			{
				Difficulty.list = vtDiffs;
				if (clampDifficulty && (curDifficulty < 0 || curDifficulty >= Difficulty.list.length))
					curDifficulty = 0;
			}
		}
		else if (selectedSong.folder == null || selectedSong.folder.trim().length == 0)
		{
			for (exD in backend.VSliceModCompat.getExtraModDifficultiesForBaseSong(selectedSong.songName))
			{
				var exSlug = Paths.formatToSongPath(exD);
				var existsAlready = false;
				for (curD in Difficulty.list)
					if (Paths.formatToSongPath(curD) == exSlug) { existsAlready = true; break; }
				if (!existsAlready)
					Difficulty.list.push(exD);
			}
		}
		return selectedSong;
	}

	function scheduleAsyncInstPreview()
	{
		previewLoadId++;
		previewPending = false;
		previewTimer = 0;
		_targetPreviewPath = null;
		if (!ClientPrefs.data.freeplayAutoInst || player.playingMusic || songs.length < 1)
			return;
		// debounce 180ms so rapid scrolling / wraparound never spawns dozens of 50MB PCM decode threads
		previewPending = true;
		previewTimer = 0.18;
	}

	function soundPathExists(path:String):Bool
	{
		if (path == null || path.length == 0)
			return false;
		#if sys
		if (FileSystem.exists(path))
			return true;
		#end
		return Assets.exists(path, SOUND);
	}

	function extractSongAudioName(raw:String):String
	{
		if (raw == null || raw.length == 0)
			return null;

		var songRegex:EReg = ~/"song"\s*:\s*"((?:\\.|[^"\\])*)"/;
		var head:String = raw.length > 4096 ? raw.substr(0, 4096) : raw;
		if (songRegex.match(head))
			return songRegex.matched(1).replace('\\"', '"').replace('\\\\', '\\');

		if (raw.length > 4096)
		{
			var tail = raw.substr(raw.length - 4096);
			if (songRegex.match(tail))
				return songRegex.matched(1).replace('\\"', '"').replace('\\\\', '\\');
		}

		if (raw.length <= 262144)
		{
			try
			{
				var parsed = Song.parseJSON(raw, null, null);
				if (parsed != null && parsed.song != null)
					return parsed.song;
			}
			catch (_:Dynamic) {}
		}
		return null;
	}

	function resolveCurrentInstPath():String
	{
		if (songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return null;

		var selectedSong:SongMetadata = songs[curSelected];
		if (selectedSong == null || selectedSong.isRandom)
			return null;
		Mods.currentModDirectory = selectedSong.folder;

		var songLowercase = Paths.formatToSongPath(selectedSong.songName);
		var diffSlug:String = Highscore.formatSong(songLowercase, curDifficulty);
		var activeVt:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
		var cacheKey = '${selectedSong.folder}|$songLowercase|$diffSlug|$activeVt';
		if (_diffInstCache.exists(cacheKey))
			return _diffInstCache.get(cacheKey);

		var resolved:String = null;
		var diffName:String = Difficulty.getString(curDifficulty, false);
		var diffSuffix = Paths.formatToSongPath(diffName);

		if (backend.CNECompact.isActive() && backend.CNECompact.isCodenameSong(selectedSong.folder, selectedSong.songName))
		{
			resolved = backend.CNECompact.resolveInstDiskPath(selectedSong.folder, selectedSong.songName, diffName);
			_diffInstCache.set(cacheKey, resolved);
			return resolved;
		}

		// if an alternate voice track / variation is active, resolve its Inst-<vt>.ogg first
		if (activeVt.length > 0 && activeVt.toLowerCase() != 'default')
		{
			var vtInst:String = Paths.getInstPathForDifficulty(selectedSong.songName, diffSuffix);
			if (soundPathExists(vtInst))
			{
				_diffInstCache.set(cacheKey, vtInst);
				return vtInst;
			}
		}

		// check difficulty-specific instrumental first (e.g., Inst-erect.ogg for erect & nightmare)
		if (diffSuffix.length > 0 && diffSuffix != 'normal' && diffSuffix != 'easy' && diffSuffix != 'hard')
		{
			var diffCandidate:String = Paths.getInstPathForDifficulty(selectedSong.songName, diffSuffix);
			if (soundPathExists(diffCandidate) && diffCandidate.toLowerCase().indexOf('inst-') != -1)
				resolved = diffCandidate;
		}

		// check chart JSON for custom song audio name
		if (resolved == null)
		{
			try
			{
				var chartPath:String = Paths.json('$songLowercase/$diffSlug');
				var rawData:String = null;
				#if MODS_ALLOWED
				if (FileSystem.exists(chartPath))
					rawData = File.getContent(chartPath);
				else
				#end
				if (Assets.exists(chartPath, TEXT))
					rawData = Assets.getText(chartPath);

				var chartSongName:String = extractSongAudioName(rawData);
				if (chartSongName != null && chartSongName.trim().length > 0)
				{
					var customInst:String = Paths.getInstPathForDifficulty(chartSongName, diffSuffix);
					if (soundPathExists(customInst))
						resolved = customInst;
				}
			}
			catch (_:Dynamic) {}
		}

		// fallback to song's difficulty-aware or base instrumental
		if (resolved == null)
			resolved = Paths.getInstPathForDifficulty(selectedSong.songName, diffSuffix);

		_diffInstCache.set(cacheKey, resolved);
		return resolved;
	}

	function refreshInstOnDifficultyChange()
	{
		if (!_stateAlive || player.playingMusic || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;
		if (!ClientPrefs.data.freeplayAutoInst && instPlaying != curSelected)
			return;

		previewPending = false;
		var newInstPath:String = resolveCurrentInstPath();
		if (newInstPath == null || newInstPath.length == 0)
			return;

		// Same Inst file (or already queued) -> keep playing without restart
		if (newInstPath == _currentPreviewPath && _targetPreviewPath == null && FlxG.sound.music != null && FlxG.sound.music.playing)
			return;
		if (newInstPath == _targetPreviewPath)
			return;

		previewLoadId++;
		_targetPreviewPath = null;
		if (FlxG.sound.music != null && FlxG.sound.music.playing && instPlaying == curSelected)
			FlxG.sound.music.stop();
		startAsyncInstPreview(newInstPath);
	}

	@:access(openfl.media.Sound)
	@:access(flixel.sound.FlxSound)
	function disposePreviewSound(path:String, snd:Sound)
	{
		if (path != null)
		{
			Paths.currentTrackedSounds.remove(path);
			Paths.localTrackedAssets.remove(path);
		}
		if (snd == null) return;
		if (activePreviewSong != null && activePreviewSong.soundObj == snd)
			return;
		if (FlxG.sound.music != null && FlxG.sound.music._sound == snd)
			return;
		try
		{
			if (snd.__buffer != null)
			{
				Paths.disposeAudioBuffer(snd.__buffer);
				snd.__buffer = null;
			}
		}
		catch (_:Dynamic) {}
		try snd.close() catch (_:Dynamic) {}
	}

	function playPreviewSound(path:String, snd:Sound)
	{
		if (snd == null) return;
		destroyFreeplayVocals();

		var now:Float = haxe.Timer.stamp();
		if (_currentPreviewPath != null && _currentPreviewPath != path && _previewSounds.exists(_currentPreviewPath))
			_previewSounds.get(_currentPreviewPath).expireAt = now + 0.5;

		_previewSounds.set(path, {sound: snd, expireAt: now + 0.5});
		_currentPreviewPath = path;

		Paths.cacheSound(path, snd);
		FlxG.sound.playMusic(snd, 0);
		if (FlxG.sound.music != null) FlxG.sound.music.fadeIn(0.25, 0, 0.7);
		instPlaying = curSelected;
		if (curSelected >= 0 && curSelected < songs.length)
			recordActivePreview(songs[curSelected], curDifficulty, snd);
		evictExpiredPreviews(true);
	}

	function evictExpiredPreviews(keepOnlyCurrent:Bool = false)
	{
		var now:Float = haxe.Timer.stamp();
		var toRemove:Array<String> = [];
		for (path => entry in _previewSounds)
		{
			if (path != _currentPreviewPath && (keepOnlyCurrent || now >= entry.expireAt))
				toRemove.push(path);
		}
		for (path in toRemove)
		{
			var entry = _previewSounds.get(path);
			_previewSounds.remove(path);
			disposePreviewSound(path, entry != null ? entry.sound : null);
		}
	}

	function drainRetiredBuffers()
	{
		var stale:Array<AudioBuffer> = null;
		_previewMutex.acquire();
		if (_retiredBuffers.length > 0)
		{
			stale = _retiredBuffers;
			_retiredBuffers = [];
		}
		_previewMutex.release();
		if (stale != null)
		{
			for (b in stale)
				Paths.disposeAudioBuffer(b);
		}
	}

	function pollAsyncInstPreview(elapsed:Float)
	{
		drainRetiredBuffers();
		evictExpiredPreviews();

		if (previewPending && !_previewDecodeActive)
		{
			previewTimer -= elapsed;
			if (previewTimer <= 0)
			{
				previewPending = false;
				previewTimer = 0;
				startAsyncInstPreview();
			}
		}

		var readyBuf:AudioBuffer = null;
		var readyPath:String = null;
		var readyId = -1;

		_previewMutex.acquire();
		if (_pendingBuffer != null)
		{
			readyBuf = _pendingBuffer;
			readyPath = _pendingBufferPath;
			readyId = _pendingBufferId;
			_pendingBuffer = null;
			_pendingBufferPath = null;
			_pendingBufferId = -1;
		}
		_previewMutex.release();

		if (readyBuf != null)
		{
			if (_stateAlive && !player.playingMusic && readyId == previewLoadId)
			{
				if (_targetPreviewPath == readyPath)
					_targetPreviewPath = null;
				var snd:Sound = Sound.fromAudioBuffer(readyBuf);
				if (snd != null)
					playPreviewSound(readyPath, snd);
				else
					Paths.disposeAudioBuffer(readyBuf);
			}
			else
			{
				// Immediately release stale native PCM AudioBuffer + OpenAL handle instead of waiting for GC
				Paths.disposeAudioBuffer(readyBuf);
				#if cpp
				cpp.vm.Gc.run(false);
				#end
			}
		}
	}

	function startAsyncInstPreview(?preResolvedPath:String)
	{
		if (!_stateAlive || player.playingMusic || songs.length < 1 || curSelected < 0 || curSelected >= songs.length)
			return;

		Mods.currentModDirectory = songs[curSelected].folder;
		var instPath:String = (preResolvedPath != null) ? preResolvedPath : resolveCurrentInstPath();
		if (instPath == null || instPath.length == 0)
			return;

		if (Paths.currentTrackedSounds.exists(instPath))
		{
			var cached:Sound = Paths.currentTrackedSounds.get(instPath);
			if (cached != null && @:privateAccess cached.__buffer != null)
			{
				_targetPreviewPath = null;
				playPreviewSound(instPath, cached);
				return;
			}
			Paths.currentTrackedSounds.remove(instPath);
		}

		if (_previewDecodeActive)
		{
			// wait for current decode to finish before starting another (prevents stacked 50MB PCM threads)
			previewPending = true;
			previewTimer = 0.05;
			return;
		}

		var targetId:Int = ++previewLoadId;
		var pathCopy:String = instPath;

		// on Android, calling OpenFL/Lime Assets.getBytes from a background pthread triggers JNI SIGSEGV
		// Read packaged APK asset bytes on the main thread (~1-2ms), then decode Ogg->PCM off-thread.
		var isDiskFile = false;
		var preloadedBytes:haxe.io.Bytes = null;
		#if sys
		if (FileSystem.exists(pathCopy))
			isDiskFile = true;
		#end
		if (!isDiskFile)
		{
			try
			{
				if (Assets.exists(pathCopy, SOUND) || Assets.exists(pathCopy, BINARY))
					preloadedBytes = Assets.getBytes(pathCopy);
			}
			catch (_:Dynamic)
			{
				preloadedBytes = null;
			}
			if (preloadedBytes == null)
				return;
		}

		_targetPreviewPath = pathCopy;
		_previewDecodeActive = true;

		Thread.create(() -> {
			var buf:AudioBuffer = null;
			try
			{
				if (_stateAlive && targetId == previewLoadId)
				{
					if (isDiskFile)
					{
						#if sys
						buf = Paths.safeAudioBufferFromFile(pathCopy);
						#end
					}
					else if (preloadedBytes != null)
					{
						buf = Paths.safeAudioBufferFromBytes(preloadedBytes);
					}
				}
			}
			catch (_:Dynamic)
			{
				buf = null;
			}

			_previewMutex.acquire();
			if (buf != null)
			{
				if (_stateAlive && targetId == previewLoadId)
				{
					if (_pendingBuffer != null)
						_retiredBuffers.push(_pendingBuffer);
					_pendingBuffer = buf;
					_pendingBufferPath = pathCopy;
					_pendingBufferId = targetId;
				}
				else
				{
					_retiredBuffers.push(buf);
				}
			}
			_previewDecodeActive = false;
			_previewMutex.release();
		});
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (hudCam != null)
		{
			hudCam.setSize(FlxG.width, FlxG.height);
		}
		if (bg != null)
		{
			_bgBaseScaleX = bg.scale.x;
			_bgBaseScaleY = bg.scale.y;
		}
		if (bgScrim != null)
		{
			bgScrim.scale.set(FlxG.width * 2.0, FlxG.height * 2.0);
			bgScrim.updateHitbox();
			bgScrim.screenCenter();
		}
		var topBarH = 54;
		if (topBarBlur != null)
		{
			topBarBlur.setPosition(0, 0);
			if (topBarBlur.frameWidth > 0)
				topBarBlur.scale.set(FlxG.width / topBarBlur.frameWidth, topBarH / Math.max(1.0, topBarBlur.frameHeight));
			topBarBlur.updateHitbox();
		}
		if (topBarBG != null)
		{
			topBarBG.setPosition(0, 0);
			topBarBG.scale.set(FlxG.width, topBarH);
			topBarBG.updateHitbox();
		}
		if (topBarLine != null)
		{
			topBarLine.setPosition(0, topBarH - 1);
			topBarLine.scale.set(FlxG.width, 1);
			topBarLine.updateHitbox();
		}
		if (bottomBG != null)
		{
			bottomBG.setPosition(0, FlxG.height - 26);
			bottomBG.scale.set(FlxG.width, 26);
			bottomBG.updateHitbox();
		}
		if (bottomText != null && bottomBG != null)
		{
			bottomText.setPosition(0, bottomBG.y + 5);
			bottomText.fieldWidth = FlxG.width;
		}
		if (missingTextBG != null)
		{
			missingTextBG.setPosition(0, 0);
			missingTextBG.scale.set(FlxG.width, FlxG.height);
			missingTextBG.updateHitbox();
		}
		if (missingText != null)
		{
			missingText.x = 50;
			missingText.fieldWidth = Math.max(200, FlxG.width - 100);
			missingText.screenCenter(Y);
		}
		var searchX:Float = Math.floor((FlxG.width - _searchBoxW) * 0.5);
		var searchY:Float = 9;
		if (searchBG != null) searchBG.setPosition(searchX, searchY);
		if (searchIconSpr != null) searchIconSpr.setPosition(searchX + 12, searchY + 10);
		if (searchInput != null) searchInput.setPosition(searchX + 34, searchY + 9);
		if (searchPlaceholder != null) searchPlaceholder.setPosition(searchX + 34, searchY + 9);
		if (searchClearBtn != null) searchClearBtn.setPosition(searchX + _searchBoxW - 30, searchY + 7);

		var jumpTopW = 96;
		var jumpBotW = 114;
		var jumpGap = 8;
		var jumpGroupW:Int = jumpTopW + jumpGap + jumpBotW;
		var jumpX = Math.max(226, searchX - jumpGroupW - 12);
		var jumpY:Float = 9;
		if (classicJumpTopBG != null) classicJumpTopBG.setPosition(jumpX, jumpY);
		if (classicJumpTopTxt != null) classicJumpTopTxt.setPosition(jumpX, jumpY + 9);
		var botBtnX:Float = jumpX + jumpTopW + jumpGap;
		if (classicJumpBotBG != null) classicJumpBotBG.setPosition(botBtnX, jumpY);
		if (classicJumpBotTxt != null) classicJumpBotTxt.setPosition(botBtnX, jumpY + 9);

		if (sortBtnWidths != null && sortBtnWidths.length >= 3)
		{
			var tabGap = 8;
			var rightGroupW:Int = sortBtnWidths[0] + sortBtnWidths[1] + sortBtnWidths[2] + tabGap * 2;
			var bx:Float = FlxG.width - rightGroupW - 18;
			var tabY:Float = 10;
			for (i in 0...sortBtnBGs.length)
			{
				var bw:Int = (i < sortBtnWidths.length) ? sortBtnWidths[i] : 80;
				if (sortBtnBGs[i] != null) sortBtnBGs[i].setPosition(bx, tabY);
				if (i == 1 && sortBtnStarSpr != null) sortBtnStarSpr.setPosition(bx + 9, tabY + 10);
				if (i < sortBtnTexts.length && sortBtnTexts[i] != null)
					sortBtnTexts[i].setPosition((i == 1) ? (bx + 24) : bx, tabY + 9);
				bx += bw + tabGap;
			}
		}
		positionHighscore();
	}

	function showGainToast(gainedFP:Int, climbedRanks:Int)
	{
		if (_gainToast != null)
		{
			remove(_gainToast, true);
			_gainToast.destroy();
			_gainToast = null;
		}
		var selfToast:online.competitive.FreeplayGainToast = null;
		selfToast = new online.competitive.FreeplayGainToast(gainedFP, climbedRanks, function() {
			if (_gainToast == selfToast)
			{
				remove(selfToast, true);
				selfToast.destroy();
				_gainToast = null;
			}
		});
		if (hudCam != null) selfToast.cameras = [hudCam];
		_gainToast = selfToast;
		add(selfToast);
	}

	override function destroy()
	{
		if (_gainToast != null) { try { _gainToast.destroy(); } catch (_:Dynamic) {} _gainToast = null; }
		clearAlbumArtGraphics();
		if (_albumPopTween != null) { try { _albumPopTween.cancel(); } catch (_:Dynamic) {} _albumPopTween = null; }
		if (_favPopTween != null) { try { _favPopTween.cancel(); } catch (_:Dynamic) {} _favPopTween = null; }
		if (searchInput != null && PsychUIInputText.focusOn == searchInput)
			PsychUIInputText.focusOn = null;
		SongDifficultyAnalyzer.clearQueue();
		SongDifficultyAnalyzer.flushCacheIfNeeded(true);
		_stateAlive = false;
		_selectionSettled = true;
		_selectionSettleTimer = 0;
		#if sys
		_asyncIconMutex.acquire();
		_asyncIconQueue = [];
		_asyncIconPending.clear();
		_asyncIconReady = [];
		_asyncIconMutex.release();
		#end
		previewPending = false;
		previewTimer = 0;
		previewLoadId++;
		_targetPreviewPath = null;
		_diffInstCache.clear();
		_diffChartExistsCache.clear();
		_iconNameCache.clear();
		_songRawDiffsCache.clear();
		_songCandsCache.clear();
		_songResolvedSortDiff.clear();
		if (_rankRevealTween != null)
		{
			_rankRevealTween.cancel();
			_rankRevealTween = null;
		}
		_rankBadgeAtlas = null;
		_visibleSlots = [];
		_rowPool = [];
		var orphanBuf:AudioBuffer = null;
		var orphanRetired:Array<AudioBuffer> = null;
		_previewMutex.acquire();
		orphanBuf = _pendingBuffer;
		_pendingBuffer = null;
		_pendingBufferPath = null;
		_pendingBufferId = -1;
		if (_retiredBuffers.length > 0)
		{
			orphanRetired = _retiredBuffers;
			_retiredBuffers = [];
		}
		_previewMutex.release();
		if (orphanBuf != null)
			Paths.disposeAudioBuffer(orphanBuf);
		if (orphanRetired != null)
		{
			for (b in orphanRetired)
				Paths.disposeAudioBuffer(b);
		}

		var allPreviewPaths:Array<String> = [for (p in _previewSounds.keys()) p];
		for (p in allPreviewPaths)
		{
			var entry = _previewSounds.get(p);
			_previewSounds.remove(p);
			disposePreviewSound(p, entry != null ? entry.sound : null);
		}
		_currentPreviewPath = null;

		FlxG.camera.zoom = 1.0;
		if (hudCam != null)
		{
			try
			{
				if (FlxG.cameras.list.contains(hudCam))
					FlxG.cameras.remove(hudCam, true);
			}
			catch (_:Dynamic) {}
			hudCam = null;
		}
		FlxG.mouse.visible = false;
		super.destroy();

		if (_albumArtOwnedGfx != null) { _albumArtOwnedGfx.persist = false; Paths.destroyGraphic(_albumArtOwnedGfx); _albumArtOwnedGfx = null; }
		if (_albumTitleOwnedGfx != null) { _albumTitleOwnedGfx.persist = false; Paths.destroyGraphic(_albumTitleOwnedGfx); _albumTitleOwnedGfx = null; }
		for (g in _cardBlurGfxs)
			Paths.destroyGraphic(g);
		_cardBlurGfxs = [];
		_scoreBlurCache.clear();
		_scoreGlassCache.clear();
		_favBlurCache.clear();
		_charBlurCache.clear();
		if (_cardBlurBackdrop != null)
		{
			try { _cardBlurBackdrop.dispose(); } catch (_:Dynamic) {}
			_cardBlurBackdrop = null;
		}

		// now that iconGroup & _rowPool are destroyed, evict all Freeplay icon bitmaps & compact native heap (skip heavy compaction when bouncing to FreeplayCategoryState)
		var softCatExit:Bool = skipHeavyCleanupOnExit;
		skipHeavyCleanupOnExit = false;
		trimFreeplayIconCache(true);
		#if cpp
		#if android
		if (softCatExit)
		{
			cpp.vm.Gc.run(false);
		}
		else
		{
			cpp.vm.Gc.run(true);
			cpp.vm.Gc.compact();
			backend.Native.trimProcessMemory();
		}
		#else
		// Desktop already deterministically disposes all icon/preview/blur bitmaps above;
		// avoid stop-the-world Gc.compact() stalls while navigating menus.
		cpp.vm.Gc.run(false);
		#end
		#end

		FlxG.autoPause = ClientPrefs.data.autoPause;
		if ((FlxG.sound.music == null || !FlxG.sound.music.playing) && !stopMusicPlay)
			Paths.playMenuMusic();
	}	
}

class SongMetadata
{
	public var songName:String = "";
	public var songSlug:String = "";
	public var week:Int = 0;
	public var songCharacter:String = "";
	public var color:Int = -7179779;
	public var folder:String = "";
	public var lastDifficulty:String = null;
	public var cachedBaseScale:Float = -1;
	public var originalOrder:Int = 0;
	public var isRandom:Bool = false;

	public function new(song:String, week:Int, songCharacter:String, color:Int)
	{
		this.songName = song;
		this.songSlug = Paths.formatToSongPath(song != null ? song : '');
		this.week = week;
		this.songCharacter = songCharacter;
		this.color = color;
		this.folder = Mods.currentModDirectory;
		if(this.folder == null) this.folder = '';
	}
}