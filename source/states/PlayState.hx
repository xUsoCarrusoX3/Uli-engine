package states;

import backend.Highscore;
import backend.StageData;
import backend.WeekData;
import backend.Song;
import backend.Rating;

import flixel.FlxBasic;
import flixel.FlxObject;
import flixel.FlxSubState;
import flixel.util.FlxSort;
import flixel.util.FlxStringUtil;
import flixel.util.FlxSave;
import flixel.input.keyboard.FlxKey;
import flixel.animation.FlxAnimationController;
import lime.utils.Assets;
import openfl.utils.Assets as OpenFlAssets;
import openfl.events.KeyboardEvent;
import haxe.Json;

import cutscenes.DialogueBoxPsych;

import states.StoryMenuState;
import states.FreeplayState;
import states.editors.ChartingState;
import states.editors.ChartRecorderState;
import states.editors.CharacterEditorState;

import substates.PauseSubState;
import substates.GameOverSubstate;

#if !flash
import openfl.filters.ShaderFilter;
#end

import shaders.ErrorHandledShader;

import objects.VideoSprite;
import objects.Note.EventNote;
import objects.VSliceSustainTrail;
import objects.VSliceHoldCover;
import objects.*;
import states.stages.*;
import states.stages.objects.*;

#if LUA_ALLOWED
import psychlua.*;
#else
import psychlua.LuaUtils;
import psychlua.HScript;
#end

#if HSCRIPT_ALLOWED
import psychlua.HScript.HScriptInfos;
import crowplexus.iris.Iris;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;
#end

/**
 * This is where all the Gameplay stuff happens and is managed
 *
 * here's some useful tips if you are making a mod in source:
 *
 * If you want to add your stage to the game, copy states/stages/Template.hx,
 * and put your stage code there, then, on PlayState, search for
 * "switch (curStage)", and add your stage to that list.
 *
 * If you want to code Events, you can either code it on a Stage file or on PlayState, if you're doing the latter, search for:
 *
 * "function eventPushed" - Only called *one time* when the game loads, use it for precaching events that use the same assets, no matter the values
 * "function eventPushedUnique" - Called one time per event, use it for precaching events that uses different assets based on its values
 * "function eventEarlyTrigger" - Used for making your event start a few MILLISECONDS earlier
 * "function triggerEvent" - Called when the song hits your event's timestamp, this is probably what you were looking for
**/
class PlayState extends MusicBeatState
{
	public static var STRUM_X = 42;
	public static var STRUM_X_MIDDLESCROLL = -278;

	public static var ratingStuff:Array<Dynamic> = [
		['You Suck!', 0.2], //From 0% to 19%
		['Shit', 0.4], //From 20% to 39%
		['Bad', 0.5], //From 40% to 49%
		['Bruh', 0.6], //From 50% to 59%
		['Meh', 0.69], //From 60% to 68%
		['Nice', 0.7], //69%
		['Good', 0.8], //From 70% to 79%
		['Great', 0.9], //From 80% to 89%
		['Sick!', 1], //From 90% to 99%
		['Perfect!!', 1] //The value on this one isn't used actually, since Perfect is always "1"
	];

	//event variables
	public var isCameraOnForcedPos:Bool = false;

	public var boyfriendMap:Map<String, Character> = new Map<String, Character>();
	var _charPreSwapVisible:haxe.ds.ObjectMap<Character, Bool> = new haxe.ds.ObjectMap<Character, Bool>();
	public var dadMap:Map<String, Character> = new Map<String, Character>();
	public var gfMap:Map<String, Character> = new Map<String, Character>();

	#if HSCRIPT_ALLOWED
	public var hscriptArray:Array<HScript> = [];
	#end

	public var BF_X:Float = 770;
	public var BF_Y:Float = 100;
	public var DAD_X:Float = 100;
	public var DAD_Y:Float = 100;
	public var GF_X:Float = 400;
	public var GF_Y:Float = 130;

	public var songSpeedTween:FlxTween;
	public var songSpeed(default, set):Float = 1;
	public var songSpeedType:String = "multiplicative";
	public var _vsliceOppScrollSpeed(default, set):Float = -1;
	public var _vslicePlrScrollSpeed(default, set):Float = -1;
	var _vsliceOppSpeedTween:FlxTween = null;
	var _vslicePlrSpeedTween:FlxTween = null;
	public var noteKillOffset:Float = 350;

	public var playbackRate(default, set):Float = 1;

	public var boyfriendGroup:FlxSpriteGroup;
	public var dadGroup:FlxSpriteGroup;
	public var gfGroup:FlxSpriteGroup;
	public static var curStage:String = '';
	public static var stageUI(default, set):String = "normal";
	public static var uiPrefix:String = "";
	public static var uiPostfix:String = "";
	public static var isPixelStage(get, never):Bool;

	@:noCompletion
	static function set_stageUI(value:String):String
	{
		uiPrefix = uiPostfix = "";
		if (value != "normal")
		{
			uiPrefix = value.split("-pixel")[0].trim();
			if (value == "pixel" || value.endsWith("-pixel")) uiPostfix = "-pixel";
		}
		return stageUI = value;
	}

	@:noCompletion
	static function get_isPixelStage():Bool
		return stageUI == "pixel" || stageUI.endsWith("-pixel");

	public static var SONG:SwagSong = null;
	public static var isStoryMode:Bool = false;
	public static var storyWeek:Int = 0;
	public static var storyPlaylist:Array<String> = [];
	public static var storyDifficulty:Int = 1;

	public var spawnTime:Float = 2000;

	public var inst:FlxSound;
	public var vocals:FlxSound;
	public var opponentVocals:FlxSound;
	public var _vsliceOpponentVocalsMuted:Bool = false;

	public var dad:Character = null;
	public var gf:Character = null;
	public var boyfriend:Character = null;
	@:allow(backend.VSliceModCompat)
	private var _autoABot:states.stages.objects.ABotSpeaker = null;
	private var _autoABotShaderSynced:Bool = false;
	private var lastChangedCharacter:String = null;
	private var _autoHidGfForDad:Bool = false;
	private var _vsliceInitCamFilters:Array<{cam:FlxCamera, filters:Array<openfl.filters.BitmapFilter>, enabled:Bool}> = [];
	private var _vsliceInitGameFilters:Array<openfl.filters.BitmapFilter> = null;
	private var _vsliceInitCharShaders:Map<Character, flixel.system.FlxAssets.FlxShader> = new Map();

	public var notes:FlxTypedGroup<Note>;
	public var unspawnNotes:Array<Note> = [];
	public var eventNotes:Array<EventNote> = [];

	public var camFollow:FlxObject;
	private static var prevCamFollow:FlxObject;

	public var strumLineNotes:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var opponentStrums:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var playerStrums:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var grpNoteSplashes:FlxTypedGroup<NoteSplash> = new FlxTypedGroup<NoteSplash>();

	public var opponentStrumline(get, null):Dynamic;
	private function get_opponentStrumline():Dynamic return opponentStrums;

	public var playerStrumline(get, null):Dynamic;
	private function get_playerStrumline():Dynamic return playerStrums;

	public var currentStage(get, null):Dynamic;
	private function get_currentStage():Dynamic
	{
		if (backend.VSliceModCompat.isActive())
			return backend.VSliceModCompat.getStageProxy(curStage);
		return StageData.getStageFile(curStage);
	}

	public var currentStageId(get, never):String;
	function get_currentStageId():String
	{
		return backend.VSliceModCompat.getActiveRawStageId(curStage);
	}

	public var currentSong(get, never):Dynamic;
	function get_currentSong():Dynamic
	{
		var sName:String = (SONG != null && SONG.song != null) ? SONG.song : '';
		var sId:String = backend.VSliceModCompat.getActiveSongId(sName);
		var hs = backend.VSliceModCompat.VSliceScriptRegistry.findById(sId);
		if (hs != null)
		{
			hs.id = sId;
			hs.songName = sName;
			return hs;
		}
		return {
			id: sId,
			songName: sName,
			scriptCall: function(?fn:String, ?a:Array<Dynamic>):Dynamic return null
		};
	}

	public var currentChart(get, never):Dynamic;
	function get_currentChart():Dynamic
	{
		return {
			stage: currentStageId,
			characters: {
				player: (SONG != null && SONG.player1 != null) ? SONG.player1 : '',
				girlfriend: (SONG != null && SONG.gfVersion != null) ? SONG.gfVersion : '',
				opponent: (SONG != null && SONG.player2 != null) ? SONG.player2 : ''
			},
			scrollSpeed: songSpeed,
			events: backend.VSliceModCompat.activeChartEvents
		};
	}

	// V-Slice compatibility: expose currentVariation so mods like Kapi can read it
	public var currentVariation(get, never):String;
	function get_currentVariation():String
	{
		var diff:String = Difficulty.getString();
		if (diff == null) return 'default';
		var dl = diff.toLowerCase();
		if (dl == 'erect' || dl == 'nightmare') return 'erect';
		if (dl.indexOf('pico') >= 0) return 'pico';
		return 'default';
	}

	public var cameraFollowPoint(get, never):FlxObject;
	inline function get_cameraFollowPoint():FlxObject return camFollow;

	public var scoreText(get, never):FlxText;
	inline function get_scoreText():FlxText return scoreTxt;

	public var camCutscene:FlxCamera;
	public var camCutouts:FlxCamera;

	public var isInCutscene(get, set):Bool;
	inline function get_isInCutscene():Bool return inCutscene;
	inline function set_isInCutscene(v:Bool):Bool { inCutscene = v; return v; }

	public var isBotPlayMode(get, never):Bool;
	inline function get_isBotPlayMode():Bool return cpuControlled;

	public var currentDifficulty(get, never):String;
	inline function get_currentDifficulty():String return Difficulty.getString().toLowerCase();

	public var isInCountdown(get, set):Bool;
	inline function get_isInCountdown():Bool return !startedCountdown || startingSong;
	function set_isInCountdown(v:Bool):Bool
	{
		if (v) startedCountdown = true;
		return v;
	}

	public var isGameOverState(get, never):Bool;
	inline function get_isGameOverState():Bool return isDead;

	@:keep public var currentCameraZoom(get, set):Float;
	@:keep function get_currentCameraZoom():Float return FlxG.camera != null ? FlxG.camera.zoom : defaultCamZoom;
	@:keep function set_currentCameraZoom(v:Float):Float
	{
		if (!Math.isNaN(v) && Math.isFinite(v) && v > 0)
		{
			defaultCamZoom = v;
			if (FlxG.camera != null) FlxG.camera.zoom = v * cameraBopMultiplier;
		}
		return v;
	}

	public var comboPopUps:Dynamic = { offsets: [0.0, 0.0], noteStyle: null };

	public function getVSliceComboNoteStyle():backend.VSliceModCompat.VSliceNoteStyle
	{
		if (comboPopUps == null) comboPopUps = { offsets: [0.0, 0.0], noteStyle: null };
		if (comboPopUps.noteStyle == null)
		{
			var stId:String = (backend.VSliceModCompat.activeNoteStyle != null && backend.VSliceModCompat.activeNoteStyle.length > 0)
				? backend.VSliceModCompat.activeNoteStyle
				: (PlayState.isPixelStage ? 'pixel' : 'funkin');
			comboPopUps.noteStyle = backend.VSliceModCompat.VSliceNoteStyleRegistry.instance.fetchEntry(stId);
		}
		return Std.isOfType(comboPopUps.noteStyle, backend.VSliceModCompat.VSliceNoteStyle)
			? cast comboPopUps.noteStyle
			: null;
	}

	public function setVSliceComboNoteStyle(v:Dynamic)
	{
		if (comboPopUps == null) comboPopUps = { offsets: [0.0, 0.0], noteStyle: null };
		if (v == null)
		{
			comboPopUps.noteStyle = null;
			return;
		}
		if (Std.isOfType(v, backend.VSliceModCompat.VSliceNoteStyle))
			comboPopUps.noteStyle = v;
		else
			comboPopUps.noteStyle = backend.VSliceModCompat.VSliceNoteStyleRegistry.instance.fetchEntry(Std.string(v));
	}

	function sortEventNotesStable()
	{
		if (eventNotes == null || eventNotes.length < 2) return;
		for (idx in 0...eventNotes.length)
			if (eventNotes[idx] != null) eventNotes[idx].order = idx;
		eventNotes.sort(function(a:EventNote, b:EventNote):Int {
			var cmp:Int = FlxSort.byValues(FlxSort.ASCENDING, a.strumTime, b.strumTime);
			if (cmp != 0) return cmp;
			var oa:Int = (a.order != null) ? a.order : 0;
			var ob:Int = (b.order != null) ? b.order : 0;
			return oa - ob;
		});
	}

	public var camZooming:Bool = false;
	public var camZoomingMult:Float = 1;
	public var camZoomingDecay:Float = 1;
	private var curSong:String = "";

	public var gfSpeed:Int = 1;
	public var health(default, set):Float = 1;
	public var combo:Int = 0;

	public var healthBar:Bar;
	public var timeBar:Bar;
	var songPercent:Float = 0;

	public var ratingsData:Array<Rating> = Rating.loadDefault();

	private var generatedMusic:Bool = false;
	public var endingSong:Bool = false;
	public var startingSong:Bool = false;
	private var updateTime:Bool = true;
	var _lastTimeTxtSec:Int = -1;
	var _lastTimeBarType:String = '';
	var _lastTimeTxtStr:String = '';
	var _lastVSliceDispScore:Int = -2147483648;
	var _vsliceHudVisCaptured:Bool = false;
	var _vsliceCdHealthBarVis:Bool = true;
	var _vsliceCdHealthBarBgVis:Bool = true;
	var _vsliceCdScoreTxtVis:Bool = true;
	var _iconP1Settled:Bool = false;
	var _iconP2Settled:Bool = false;
	var _modchartCamsCache:Array<FlxCamera> = null;
	var _wideCamHud:backend.WidescreenUtil.WideHudCamera = null;
	var _wideCamOther:backend.WidescreenUtil.WideHudCamera = null;
	var _wideCamCutouts:backend.WidescreenUtil.WideHudCamera = null;
	var _wideCamsCachedHud:FlxCamera = null;
	var _wideCamsCachedOther:FlxCamera = null;
	var _wideCamsCachedCutouts:FlxCamera = null;
	static final _EMPTY_EXCLUSIONS:Array<String> = [];
	static final _DEFAULT_EXCLUDE_VALUES:Array<Dynamic> = [LuaUtils.Function_Continue];
	public static var changedDifficulty:Bool = false;
	public static var chartingMode:Bool = false;
	public static var fromChartRecorder:Bool = false;

	//Gameplay settings
	public var healthGain:Float = 1;
	public var healthLoss:Float = 1;

	public var guitarHeroSustains:Bool = false;
	public var instakillOnMiss:Bool = false;
	public var cpuControlled:Bool = false;
	public var practiceMode:Bool = false;
	public var pressMissDamage:Float = 0.05;

	public var botplaySine:Float = 0;
	public var botplayTxt:FlxText;

	// online 2.0 multiplayer state
	public var onlineMaxCombo:Int = 0;
	public var onlineExtraChars:Map<String, Character> = new Map();
	var _onlineExtraCharCache:Map<String, Map<String, Character>> = new Map();
	var _onlineExtraTrack:Map<String, {
		bfSide:Bool,
		signedShiftX:Float,
		shiftY:Float,
		dragY:Float,
		lastRef:Character,
		lastRefX:Float,
		lastRefY:Float,
		lastGroupX:Float,
		lastGroupY:Float,
		lastCharName:String,
		lastRefColor:Int,
		lastRefShader:flixel.system.FlxAssets.FlxShader,
		mirroredShader:flixel.system.FlxAssets.FlxShader
	}> = new Map();
	var _onlineExtraTrackCount:Int = 0;
	var _onlineInfoBannerTimer:FlxTimer = null;
	var _onlineVoicePanIds:Array<String> = [];
	var _onlineVoicePanSides:Array<Bool> = [];
	var _holdScratch:Array<Bool> = [];
	var _pressScratch:Array<Bool> = [];
	var _releaseScratch:Array<Bool> = [];
	var _hitNotesScratch:Array<Note> = [];
	var _comboSprPool:Array<FlxSprite> = [];
	var _popUpGfxCache:Map<String, flixel.graphics.FlxGraphic> = new Map();
	var _popUpGfxCtx:String = '';
	var _hitsoundCache:Map<String, openfl.media.Sound> = new Map();
	static inline final MAX_COMBO_SPR_POOL:Int = 32;
	static final _OVERSINGING_ACH:Array<String> = ['oversinging'];
	#if LUA_ALLOWED
	var _hudOnlyLuaCache:Array<FunkinLua> = null;
	var _hudOnlyLuaCount:Int = -1;
	#end
	#if HSCRIPT_ALLOWED
	var _hudOnlyHScriptCache:Array<HScript> = null;
	var _hudOnlyHScriptCount:Int = -1;
	#end
	var _onlineWaitLastTenths:Int = -1;
	var _camHudArr:Array<FlxCamera> = null;
	var _onlineRemoteBfMechActive:Bool = false;
	var _isWatchingReplay:Bool = false;
	var _replayOpponentMode:Bool = false;
	var _replayHeldLanes:Array<Bool> = [];
	var _replayPendingRelease:Array<Bool> = [];
	var _replayGhostTap:Bool = true;
	var _replayRatingOffset:Float = 0.0;
	var _replaySafeFrames:Null<Float> = null;
	var _replayRecordedRate:Float = 1.0;
	var _replayBadgeTxt:FlxText = null;
	var _replayBadgeBG:FlxSprite = null;
	var _replaySwipeActive:Bool = false;
	var _replaySwipeId:Int = -1;
	var _replaySwipeStartX:Float = 0.0;
	var _replaySwipeStartY:Float = 0.0;

	// 4K-to-Multikey runtime compatibility bridge
	public var isPortedMultikey:Bool = false;
	var _bypassed4kModchartCount:Int = 0;
	public var _portedBaseOppX:Array<Float> = [];
	public var _portedBasePlrX:Array<Float> = [];
	public var _portedDirtyStrumX:Bool = false;
	public var _activeLuaHitDir4:Int = -1;
	public var _activeLuaHitLane:Int = -1;
	public var _activeLuaHitIsPlayer:Bool = false;

	public inline function getStrumKeyCount():Int
	{
		if (playerStrums != null && playerStrums.length > 0) return playerStrums.length;
		if (opponentStrums != null && opponentStrums.length > 0) return opponentStrums.length;
		return backend.ManiaUtil.getKeyCount(SONG);
	}

	public function capturePortedBaseStrumX()
	{
		_portedBaseOppX = [];
		_portedBasePlrX = [];
		if (opponentStrums != null)
			for (i in 0...opponentStrums.length)
				_portedBaseOppX.push(opponentStrums.members[i] != null ? opponentStrums.members[i].x : 0.0);
		if (playerStrums != null)
			for (i in 0...playerStrums.length)
				_portedBasePlrX.push(playerStrums.members[i] != null ? playerStrums.members[i].x : 0.0);
		if (isPortedMultikey)
		{
			var kcP:Int = playerStrums != null ? playerStrums.length : 0;
			if (kcP > 0 && kcP != 4)
			{
				for (d in 0...4)
				{
					var pl:Int = backend.ManiaUtil.getPortedPrimaryLane(kcP, d);
					var sn = playerStrums.members[pl];
					if (sn != null)
					{
						setOnScripts('defaultPlayerStrumX' + d, sn.x);
						setOnScripts('defaultPlayerStrumY' + d, sn.y);
					}
				}
			}
			var kcO:Int = opponentStrums != null ? opponentStrums.length : 0;
			if (kcO > 0 && kcO != 4)
			{
				for (d in 0...4)
				{
					var ol:Int = backend.ManiaUtil.getPortedPrimaryLane(kcO, d);
					var sn = opponentStrums.members[ol];
					if (sn != null)
					{
						setOnScripts('defaultOpponentStrumX' + d, sn.x);
						setOnScripts('defaultOpponentStrumY' + d, sn.y);
					}
				}
			}
		}
	}

	public inline function getPortedSideBaseX(isPlayer:Bool, lane:Int):Float
	{
		var arr = isPlayer ? _portedBasePlrX : _portedBaseOppX;
		if (lane >= 0 && lane < arr.length) return arr[lane];
		var grp = isPlayer ? playerStrums : opponentStrums;
		return (grp != null && lane >= 0 && lane < grp.length && grp.members[lane] != null) ? grp.members[lane].x : 0.0;
	}

	public function getPorted4kRefX(isPlayer:Bool, dir4:Int):Float
	{
		var d:Int = dir4 < 0 ? 0 : (dir4 > 3 ? 3 : dir4);
		var hudW:Int = getHudWidth();
		var isMid:Bool = isEffectiveMiddleScroll();
		var baseStart:Float = isMid ? STRUM_X_MIDDLESCROLL : STRUM_X;
		if (isMid && !isPlayer)
		{
			var x4 = baseStart + 50.0 + Note.swagWidth * d + 310.0;
			if (d > 1) x4 += hudW * 0.5 + 25.0;
			return x4;
		}
		return baseStart + 50.0 + Note.swagWidth * d + (isPlayer ? hudW * 0.5 : 0.0);
	}

	function computePortedSpreadRatio(isPlayer:Bool):Float
	{
		var grp = isPlayer ? playerStrums : opponentStrums;
		if (grp == null || grp.length <= 4) return 1.0;
		var kc:Int = grp.length;
		var baseSpan = Math.abs(getPortedSideBaseX(isPlayer, kc - 1) - getPortedSideBaseX(isPlayer, 0));
		if (baseSpan <= 1.0) return 1.0;
		var minX:Float = Math.POSITIVE_INFINITY;
		var maxX:Float = Math.NEGATIVE_INFINITY;
		for (d in 0...4)
		{
			var pIdx:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, d);
			var sn = grp.members[pIdx];
			if (sn == null) continue;
			if (sn.x < minX) minX = sn.x;
			if (sn.x > maxX) maxX = sn.x;
		}
		if (!Math.isFinite(minX) || !Math.isFinite(maxX)) return 1.0;
		var ratio = (maxX - minX) / baseSpan;
		return (ratio >= 0.0 && ratio <= 1.25) ? ratio : 1.0;
	}

	public function getPortedNoteShiftX(isPlayer:Bool, realLane:Int):Float
	{
		if (!isPortedMultikey) return 0.0;
		var grp = isPlayer ? playerStrums : opponentStrums;
		var kc:Int = (grp != null) ? grp.length : 0;
		if (kc <= 4) return 0.0;
		var dir4:Int = backend.ManiaUtil.getPortedDir4ForLane(kc, realLane);
		var primary:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, dir4);
		if (realLane == primary) return 0.0;
		return (getPortedSideBaseX(isPlayer, realLane) - getPortedSideBaseX(isPlayer, primary)) * computePortedSpreadRatio(isPlayer);
	}

	public function getPortedStrumScaleRatio(sn:StrumNote):Float
	{
		if (sn == null) return 1.0;
		var ref4k:Float = PlayState.isPixelStage ? PlayState.daPixelZoom : 0.7;
		if (ref4k <= 0.0001) return 1.0;
		if (vsliceCanonicalStrums != null && vsliceCanonicalStrums.exists(sn))
		{
			var canonScale:Float = vsliceCanonicalStrums.get(sn).scale;
			if (canonScale > 0.01) return canonScale / ref4k;
		}
		var targetBase:Float = PlayState.isPixelStage ? (PlayState.daPixelZoom * sn.trackedScale) : sn.trackedScale;
		if (targetBase <= 0.01) return 1.0;
		return targetBase / ref4k;
	}

	public function convertPortedStrumScale(sn:StrumNote, value:Dynamic):Dynamic
	{
		if (value == null) return value;
		var num:Float = Std.parseFloat(Std.string(value));
		if (Math.isNaN(num)) return value;
		return num * getPortedStrumScaleRatio(sn);
	}

	public function unconvertPortedStrumScale(sn:StrumNote, rawValue:Dynamic):Dynamic
	{
		if (rawValue == null) return rawValue;
		var num:Float = Std.parseFloat(Std.string(rawValue));
		if (Math.isNaN(num)) return rawValue;
		var ratio:Float = getPortedStrumScaleRatio(sn);
		return (ratio > 0.0001) ? (num / ratio) : rawValue;
	}

	public function setPortedStrumGroupProp(isPlayer:Bool, dir4:Int, variable:String, value:Dynamic, allowMaps:Bool)
	{
		var grp = isPlayer ? playerStrums : opponentStrums;
		if (grp == null || grp.length == 0) return;
		var kc:Int = grp.length;
		var primary:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, dir4);
		var basePrimaryX:Float = getPortedSideBaseX(isPlayer, primary);
		var isX = (variable == 'x');
		var isScaleProp = (variable == 'scale.x' || variable == 'scale.y');
		var rawX:Float = isX ? Std.parseFloat(Std.string(value)) : 0.0;
		var ratio:Float = isX ? computePortedSpreadRatio(isPlayer) : 1.0;
		var lanes = backend.ManiaUtil.getPortedLanesForDir4(kc, dir4);
		for (lane in lanes)
		{
			var sn = (lane >= 0 && lane < grp.length) ? grp.members[lane] : null;
			if (sn == null) continue;
			if (isX && !Math.isNaN(rawX) && lane != primary)
				sn.x = rawX + (getPortedSideBaseX(isPlayer, lane) - basePrimaryX) * ratio;
			else if (isScaleProp)
				LuaUtils.setGroupStuff(sn, variable, convertPortedStrumScale(sn, value), allowMaps);
			else
				LuaUtils.setGroupStuff(sn, variable, value, allowMaps);
		}
		if (isX) _portedDirtyStrumX = true;
	}

	public function mirrorPortedStrumWrite(sn:StrumNote, field:String, value:Dynamic)
	{
		if (!isPortedMultikey || sn == null) return;
		var isPlr:Bool = (playerStrums != null && sn.ID >= 0 && sn.ID < playerStrums.length && playerStrums.members[sn.ID] == sn);
		var grp = isPlr ? playerStrums : opponentStrums;
		if (grp == null || grp.length <= 4) return;
		if (!isPlr && (sn.ID < 0 || sn.ID >= grp.length || grp.members[sn.ID] != sn)) return;
		var kc:Int = grp.length;
		var dir4:Int = backend.ManiaUtil.getPortedDir4ForLane(kc, sn.ID);
		var primary:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, dir4);
		if (sn.ID != primary) return;
		switch (field)
		{
			case 'x':
				var rawX:Float = Std.parseFloat(Std.string(value));
				if (!Math.isNaN(rawX))
				{
					var basePrimaryX:Float = getPortedSideBaseX(isPlr, primary);
					for (lane in backend.ManiaUtil.getPortedLanesForDir4(kc, dir4))
					{
						if (lane == primary || lane < 0 || lane >= kc || grp.members[lane] == null) continue;
						grp.members[lane].x = rawX + (getPortedSideBaseX(isPlr, lane) - basePrimaryX);
					}
					_portedDirtyStrumX = true;
				}
			case 'y' | 'angle' | 'alpha' | 'downScroll' | 'direction' | 'visible' | 'texture' | 'color':
				for (lane in backend.ManiaUtil.getPortedLanesForDir4(kc, dir4))
				{
					if (lane == primary || lane < 0 || lane >= kc || grp.members[lane] == null) continue;
					Reflect.setProperty(grp.members[lane], field, value);
				}
			default:
		}
	}

	function flushPortedStrumX()
	{
		if (!_portedDirtyStrumX || !isPortedMultikey) return;
		_portedDirtyStrumX = false;
		for (side in 0...2)
		{
			var isPlr = (side == 1);
			var grp = isPlr ? playerStrums : opponentStrums;
			if (grp == null || grp.length <= 4) continue;
			var kc:Int = grp.length;
			var ratio:Float = computePortedSpreadRatio(isPlr);
			for (d in 0...4)
			{
				var primary:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, d);
				var pStrum = grp.members[primary];
				if (pStrum == null) continue;
				var basePrimaryX:Float = getPortedSideBaseX(isPlr, primary);
				for (lane in backend.ManiaUtil.getPortedLanesForDir4(kc, d))
				{
					if (lane == primary || lane < 0 || lane >= kc || grp.members[lane] == null) continue;
					grp.members[lane].x = pStrum.x + (getPortedSideBaseX(isPlr, lane) - basePrimaryX) * ratio;
				}
			}
		}
	}

	inline function callLuaNoteCallback(cbName:String, noteIdx:Int, rawLane:Int, noteType:String, isSustain:Bool, isPlayerSide:Bool, ?exclusions:Array<String>):Dynamic
	{
		var cleanLane = Std.int(Math.abs(rawLane));
		if (!isPortedMultikey || getStrumKeyCount() == 4)
			return callOnLuas(cbName, [noteIdx, cleanLane, noteType, isSustain], false, exclusions);
		var dir4:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(SONG), cleanLane).dir;
		var prevDir = _activeLuaHitDir4;
		var prevLane = _activeLuaHitLane;
		var prevPlr = _activeLuaHitIsPlayer;
		_activeLuaHitDir4 = dir4;
		_activeLuaHitLane = cleanLane;
		_activeLuaHitIsPlayer = isPlayerSide;
		var res:Dynamic = callOnLuas(cbName, [noteIdx, dir4, noteType, isSustain], false, exclusions);
		_activeLuaHitDir4 = prevDir;
		_activeLuaHitLane = prevLane;
		_activeLuaHitIsPlayer = prevPlr;
		return res;
	}

	static inline function getCharVisualBottomY(c:Character):Float
	{
		var sy = Math.abs(c.scale.y);
		var fh:Float = (c.frameHeight > 0) ? c.frameHeight : c.height;
		var vsShift = c.getVSliceScreenShift();
		return c.y - c.offset.y - vsShift.y + c.origin.y * (1.0 - sy) + fh * sy;
	}

	function syncOnlineExtraCharsTracking()
	{
		if (_onlineExtraTrackCount <= 0) return;
		var ids:Array<String> = [for (k in _onlineExtraTrack.keys()) k];
		for (pid in ids)
		{
			var extraChar = onlineExtraChars.get(pid);
			if (extraChar == null) continue;
			var tr = _onlineExtraTrack.get(pid);
			if (tr == null) continue;
			var mainRef:Character = tr.bfSide ? boyfriend : dad;
			var grp:FlxSpriteGroup = tr.bfSide ? boyfriendGroup : dadGroup;
			if (mainRef == null || grp == null) continue;

			var effMainChar:String = (mainRef.onlineSkinLocked && mainRef.onlineVirtualCharacter != null && mainRef.onlineVirtualCharacter.length > 0)
				? mainRef.onlineVirtualCharacter
				: mainRef.curCharacter;
			if (!extraChar.onlineSkinLocked && effMainChar != null && effMainChar.length > 0 && effMainChar != tr.lastCharName)
			{
				syncOnlineExtraCharsSwap(tr.bfSide, effMainChar);
				extraChar = onlineExtraChars.get(pid);
				if (extraChar == null) continue;
			}

			if (mainRef != tr.lastRef)
			{
				// mod swapped game.boyfriend / game.dad to a separate Character instance
				var refBottomY:Float = getCharVisualBottomY(mainRef);
				var exBottomY:Float = getCharVisualBottomY(extraChar);
				extraChar.x = mainRef.x + tr.signedShiftX;
				extraChar.y += (refBottomY + tr.shiftY + tr.dragY) - exBottomY;
				if (extraChar.vslicePositioned) extraChar.originalPosition.set(extraChar.x, extraChar.y);
				tr.lastRef = mainRef;
				tr.lastRefX = mainRef.x;
				tr.lastRefY = mainRef.y;
				tr.lastGroupX = grp.x;
				tr.lastGroupY = grp.y;
			}
			else
			{
				var moveX:Float = (mainRef.x - tr.lastRefX) - (grp.x - tr.lastGroupX);
				var moveY:Float = (mainRef.y - tr.lastRefY) - (grp.y - tr.lastGroupY);
				if (moveX != 0.0 || moveY != 0.0)
				{
					extraChar.x += moveX;
					extraChar.y += moveY;
					if (extraChar.vslicePositioned) extraChar.originalPosition.set(extraChar.x, extraChar.y);
				}
				tr.lastRefX = mainRef.x;
				tr.lastRefY = mainRef.y;
				tr.lastGroupX = grp.x;
				tr.lastGroupY = grp.y;
			}
			if (extraChar.visible != mainRef.visible)
				extraChar.visible = mainRef.visible;
			if (Math.abs(extraChar.alpha - mainRef.alpha) > 0.01)
				extraChar.alpha = mainRef.alpha;
			if (mainRef.color != tr.lastRefColor)
			{
				extraChar.color = mainRef.color;
				tr.lastRefColor = mainRef.color;
			}
			syncSingleOnlineExtraShader(extraChar, mainRef, tr);
		}
	}

	function syncSingleOnlineExtraShader(extraChar:Character, mainRef:Character, tr:Dynamic)
	{
		if (extraChar == null || mainRef == null || tr == null) return;
		var refSh:flixel.system.FlxAssets.FlxShader = mainRef.shader;
		var lastRefSh:flixel.system.FlxAssets.FlxShader = tr.lastRefShader;
		var mirSh:flixel.system.FlxAssets.FlxShader = tr.mirroredShader;

		if (refSh != lastRefSh || (refSh != null && extraChar.shader == null))
		{
			if (refSh == null)
			{
				if (extraChar.shader == mirSh)
					extraChar.shader = null;
				tr.lastRefShader = null;
				tr.mirroredShader = null;
			}
			else if (Std.isOfType(refSh, backend.VSliceModCompat.VSliceDropShadowShader))
			{
				var src:backend.VSliceModCompat.VSliceDropShadowShader = cast refSh;
				var ds = new backend.VSliceModCompat.VSliceDropShadowShader();
				ds.color = src.color;
				ds.angle = src.angle;
				ds.angleOffset = src.angleOffset;
				ds.distance = src.distance;
				ds.strength = src.strength;
				ds.threshold = src.threshold;
				ds.baseHue = src.baseHue;
				ds.baseSaturation = src.baseSaturation;
				ds.baseBrightness = src.baseBrightness;
				ds.baseContrast = src.baseContrast;
				ds.maskThreshold = src.maskThreshold;
				var sameChar:Bool = (extraChar.curCharacter == mainRef.curCharacter);
				if (sameChar && src.useAltMask && src.altMaskImage != null)
				{
					ds.altMaskImage = src.altMaskImage;
					ds.useAltMask = true;
				}
				ds.attachedSprite = extraChar;
				extraChar.shader = ds;
				if (extraChar.frame != null) ds.updateFrameInfo(extraChar.frame);
				tr.lastRefShader = refSh;
				tr.mirroredShader = ds;
			}
			else
			{
				extraChar.shader = refSh;
				tr.lastRefShader = refSh;
				tr.mirroredShader = refSh;
			}
		}
		else if (refSh != null && mirSh != null && mirSh != refSh
			&& Std.isOfType(refSh, backend.VSliceModCompat.VSliceDropShadowShader)
			&& Std.isOfType(mirSh, backend.VSliceModCompat.VSliceDropShadowShader))
		{
			var src:backend.VSliceModCompat.VSliceDropShadowShader = cast refSh;
			var dst:backend.VSliceModCompat.VSliceDropShadowShader = cast mirSh;
			if (dst.color != src.color) dst.color = src.color;
			if (dst.angle != src.angle) dst.angle = src.angle;
			if (dst.angleOffset != src.angleOffset) dst.angleOffset = src.angleOffset;
			if (dst.distance != src.distance) dst.distance = src.distance;
			if (dst.strength != src.strength) dst.strength = src.strength;
			if (dst.threshold != src.threshold) dst.threshold = src.threshold;
			if (dst.baseHue != src.baseHue) dst.baseHue = src.baseHue;
			if (dst.baseSaturation != src.baseSaturation) dst.baseSaturation = src.baseSaturation;
			if (dst.baseBrightness != src.baseBrightness) dst.baseBrightness = src.baseBrightness;
			if (dst.baseContrast != src.baseContrast) dst.baseContrast = src.baseContrast;
			if (dst.maskThreshold != src.maskThreshold) dst.maskThreshold = src.maskThreshold;
			var sameChar:Bool = (extraChar.curCharacter == mainRef.curCharacter);
			if (sameChar && src.useAltMask && src.altMaskImage != null)
			{
				if (dst.altMaskImage != src.altMaskImage) dst.altMaskImage = src.altMaskImage;
				if (!dst.useAltMask) dst.useAltMask = true;
			}
			else if (dst.useAltMask)
			{
				dst.useAltMask = false;
			}
		}
	}

	var onlineWaitShadow:FlxSprite = null;
	var onlineWaitCompactShadow:FlxSprite = null;
	var onlineWaitBg:FlxSprite = null;
	var onlineWaitCompactBg:FlxSprite = null;
	var onlineWaitSpinner:FlxSprite = null;
	var onlineWaitArc:FlxSprite = null;
	var _onlineWaitArcBmp:openfl.display.BitmapData = null;
	var onlineWaitAccentTrack:FlxSprite = null;
	var onlineWaitAccentBar:FlxSprite = null;
	var onlineWaitTxt:FlxText = null;
	var onlineWaitSubTxt:FlxText = null;
	var onlineWaitChipBg:FlxSprite = null;
	var onlineWaitChipTxt:FlxText = null;
	var _onlineWaitCam:FlxCamera = null;
	var _onlineWaitBaseY:Float = 0.0;
	var _onlineWaitAnimT:Float = 0.0;
	var _onlineWaitAlpha:Float = 0.0;
	var _onlineWaitVisibleTarget:Bool = false;
	var _onlineWaitMode:Int = 0; // 0=syncing, 1=starting, 2=finished
	var _onlineWaitLastMode:Int = -1;
	var _onlineWaitLastRatio:Float = -1.0;
	var _onlineWaitBackdropCaptured:Bool = false;
	var _onlineWaitReadyCount:Int = 0;
	var _onlineWaitReadyTotal:Int = 0;
	var _onlineWaitCountdownMaxMs:Float = 1500.0;
	var _onlineWaitCountdownRemMs:Float = 0.0;
	var onlineLeaderboard:online.OnlineLeaderboardHud = null;
	var onlineChat:online.OnlineInGameChat = null;
	var onlineEmoteWheel:online.OnlineEmoteWheel = null;
	var soloEmoteBtn:online.OnlineEmoteWheel.SoloEmoteButton = null;
	var _localCoopP2Notes:Array<{strumTime:Float, noteData:Int, isSustainNote:Bool, hit:Bool, missed:Bool, animSuffix:String, lateHitMult:Float, earlyHitMult:Float, noteSplashDisabled:Bool}> = [];
	var turnCountdownWidget:objects.TurnCountdownWidget = null;
	var _onlineEndedSent:Bool = false;
	var _onlineWaitEndElapsed:Float = 0;
	var _onlineWaitLastSec:Int = -1;
	var _onlineServerStarted:Bool = false;
	var _onlineReadyFrames:Int = 0;
	var _onlineReadyWaitElapsed:Float = 0;
	var _onlineReadySent:Bool = false;
	var _onlineTargetStartLocalMs:Float = 0;
	var _onlineCountdownStartLocalMs:Float = 0;
	var _onlineSongZeroLocalMs:Float = 0;
	var _onlinePendingLateSeekMs:Float = 0;
	var _onlineEarlyClockStage:Int = 0;
	var _onlineOppMissedTimer:Float = 0;
	var onlineForcedSingleSide:Int = 0; // 0 = normal 2-side, 1 = forced BF/right, -1 = forced Dad/left
	var _onlineIsDuetMirrored:Bool = false;
	var onlineBfNoteCount:Int = 0;
	var onlineDadNoteCount:Int = 0;
	var onlineScoreMult:Float = 1.0;
	var onlineScoreAccum:Float = 0.0;

	// Anti-unplayable Modchart Guard ("Fair Play Lock") for Online matches
	var onlineCanonicalStrums:Map<StrumNote, {x:Float, y:Float, scaleX:Float, scaleY:Float, w:Float, h:Float, alpha:Float, downScroll:Bool, direction:Float, isLocal:Bool}> = new Map();
	var _onlineLockStarts:Map<StrumNote, {x:Float, y:Float, angle:Float, scaleX:Float, scaleY:Float, alpha:Float}> = new Map();
	var _onlineModchartBadTimer:Float = 0;
	var _onlineStrumsLocked:Bool = false;
	var _onlineFairTempElevate:Bool = false;
	var _onlineVideoScanTimer:Float = 0.0;
	var _onlineCachedVideoCam:FlxCamera = null;
	var _onlineCanonicalCapturedPost:Bool = false;
	var _onlineLockAnimT:Float = 0;
	var _lastDynOppStrum0:StrumNote = null;
	var _lastDynPlrStrum0:StrumNote = null;
	var _lastDynOppStrumLen:Int = 0;
	var _lastDynPlrStrumLen:Int = 0;
	var _onlineOppMidSwapTimer:Float = 0;
	var _onlineDynStrumSettleTimer:Float = 0;
	var _onlineDynStrumQuietTime:Float = 0;
	var _onlineDynStrumNeedsRefresh:Bool = false;
	var _onlineDynStrumPrevSnap:Map<StrumNote, {x:Float, y:Float, a:Float, sx:Float}> = new Map();
	var _onlineHudStartX:Float = 0;
	var _onlineHudStartY:Float = 0;
	var _onlineHudStartAngle:Float = 0;
	var _onlineHudStartAlpha:Float = 1;
	var _onlineFairPlayToastBg:FlxSprite = null;
	var _onlineFairPlayToastOrb:FlxSprite = null;
	var _onlineFairPlayToastTxt:FlxText = null;
	var _onlineFairPlayToastSubTxt:FlxText = null;
	public var _onlineInLocalGoodNoteHit:Bool = false;
	var _onlineBasePlayerStrumX:Array<Float> = [];
	var _onlineBasePlayerStrumY:Array<Float> = [];

	function captureOnlineBasePlayerStrumGlobals()
	{
		_onlineBasePlayerStrumX = [];
		_onlineBasePlayerStrumY = [];
		if (playerStrums == null) return;
		for (i in 0...playerStrums.length)
		{
			var s = playerStrums.members[i];
			_onlineBasePlayerStrumX.push(s != null ? s.x : 0.0);
			_onlineBasePlayerStrumY.push(s != null ? s.y : 0.0);
		}
	}

	function withOnlineLocalStrumGlobals(fn:Void->Void)
	{
		if (!(isOnlineMatch() && !onlinePlaysAsBF()) || opponentStrums == null || playerStrums == null)
		{
			fn();
			return;
		}
		var count = Std.int(Math.min(opponentStrums.length, playerStrums.length));
		var prevX:Array<Float> = [];
		var prevY:Array<Float> = [];
		for (i in 0...count)
		{
			var bx:Float = (i < _onlineBasePlayerStrumX.length) ? _onlineBasePlayerStrumX[i] : (playerStrums.members[i] != null ? playerStrums.members[i].x : 0.0);
			var by:Float = (i < _onlineBasePlayerStrumY.length) ? _onlineBasePlayerStrumY[i] : (playerStrums.members[i] != null ? playerStrums.members[i].y : 0.0);
			prevX.push(bx);
			prevY.push(by);
			var os = opponentStrums.members[i];
			if (os != null)
			{
				setOnScripts('defaultPlayerStrumX' + i, os.x);
				setOnScripts('defaultPlayerStrumY' + i, os.y);
			}
		}
		_onlineInLocalGoodNoteHit = true;
		try
		{
			fn();
		}
		catch (e:Dynamic)
		{
			_onlineInLocalGoodNoteHit = false;
			for (i in 0...count)
			{
				setOnScripts('defaultPlayerStrumX' + i, prevX[i]);
				setOnScripts('defaultPlayerStrumY' + i, prevY[i]);
			}
			throw e;
		}
		_onlineInLocalGoodNoteHit = false;
		for (i in 0...count)
		{
			setOnScripts('defaultPlayerStrumX' + i, prevX[i]);
			setOnScripts('defaultPlayerStrumY' + i, prevY[i]);
		}
	}
	var _onlineRemoteBfMechKeys:Map<String, Float> = new Map();
	var _onlineRemoteBfMechLatchFrame:Map<String, Int> = new Map();
	var _onlineMechFrameCounter:Int = 0;
	var _updateArgsScratch:Array<Dynamic> = [0.0];
	var _lastScriptBotPlay:Null<Bool> = null;
	var _onlineClockSyncTimer:Float = 0;
	var _onlineInitialClockSnapped:Bool = false;
	var _onlineFpsTimer:Float = 0;
	var _onlineFpsSentInitial:Bool = false;
	var _onlineSilentCountdown:Bool = false;
	var _onlineSuppressCountdownTicks:Bool = false;
	var _onlineCountdownTicksFired:Int = 0;
	var _onlineSpecialAnimSongPos:Map<Character, Float> = new Map();
	public var _vsliceUpdateTick:Int = 0;
	var _vslicePendingReset:Bool = false;

	public inline function canTriggerReset():Bool
	{
		return !isOnlineMatch() && !ClientPrefs.data.noReset && canReset && !inCutscene && startedCountdown && !endingSong && !isDead && gameOverTimer == null;
	}

	public inline function shouldMirrorRemoteBfMechInput():Bool
	{
		return isOnlineMatch() && !onlinePlaysAsBF() && online.OnlineManager.hasRemoteOpponent() && onlineForcedSingleSide == 0;
	}

	public function isOnlineRemoteBfMechKey(key:String, consume:Bool = true):Bool
	{
		if (key == null) return false;
		var up = key.toUpperCase().trim();
		var exp = _onlineRemoteBfMechKeys.get(up);
		if (exp == null) return false;
		var now = haxe.Timer.stamp();
		if (now <= exp)
		{
			if (consume)
			{
				var latchedFrame = _onlineRemoteBfMechLatchFrame.get(up);
				if (latchedFrame == null)
				{
					// latch for the entire current update frame so multiple scripts checking the same key all receive it
					_onlineRemoteBfMechLatchFrame.set(up, _onlineMechFrameCounter);
		_onlineRemoteBfMechActive = true;
					return true;
				}
				if (latchedFrame == _onlineMechFrameCounter)
					return true;
				_onlineRemoteBfMechKeys.remove(up);
				_onlineRemoteBfMechLatchFrame.remove(up);
				return false;
			}
			return true;
		}
		_onlineRemoteBfMechKeys.remove(up);
		_onlineRemoteBfMechLatchFrame.remove(up);
		return false;
	}

	public inline function isOnlineMatch():Bool
	{
		return online.OnlineManager.isInMatch();
	}

	public inline function onlinePlaysAsBF():Bool
	{
		return onlineForcedSingleSide != 0 ? (onlineForcedSingleSide > 0) : online.OnlineManager.playsAsBF();
	}

	inline function isLocalCoopActive():Bool
	{
		return online.LocalCoopManager.isActiveInMatch();
	}

	inline function isLocalCoopSameTeam():Bool
	{
		return isLocalCoopActive() && online.LocalCoopManager.p2SameTeam;
	}

	inline function isLocalCoopOppActive():Bool
	{
		return isLocalCoopActive() && !online.LocalCoopManager.p2SameTeam;
	}

	inline function isPlayingOppReplay():Bool
	{
		return _isWatchingReplay && _replayOpponentMode;
	}

	public inline function isLocalNote(note:Note):Bool
	{
		return isOnlineMatch() ? (note.mustPress == onlinePlaysAsBF()) : (isPlayingOppReplay() ? !note.mustPress : note.mustPress);
	}

	inline function getLocalStrums():FlxTypedGroup<StrumNote>
	{
		return ((isOnlineMatch() && !onlinePlaysAsBF()) || isPlayingOppReplay()) ? opponentStrums : playerStrums;
	}

	inline function getRemoteStrums():FlxTypedGroup<StrumNote>
	{
		return ((isOnlineMatch() && !onlinePlaysAsBF()) || isPlayingOppReplay()) ? playerStrums : opponentStrums;
	}

	function getLocalChar():Character
	{
		if (isOnlineMatch())
		{
			var extra = onlineExtraChars.get(online.OnlineManager.myId);
			if (extra != null) return extra;
			return onlinePlaysAsBF() ? boyfriend : dad;
		}
		return isPlayingOppReplay() ? dad : boyfriend;
	}

	inline function getRemoteChar():Character
	{
		return ((isOnlineMatch() && !onlinePlaysAsBF()) || isPlayingOppReplay()) ? boyfriend : dad;
	}

	function getOnlineCharForPlayer(playerId:String, isBfSide:Bool):Character
	{
		if (playerId != null && playerId.length > 0)
		{
			var extra = onlineExtraChars.get(playerId);
			if (extra != null) return extra;
		}
		return isBfSide ? boyfriend : dad;
	}

	function resolveOnlineChatAnchor(playerId:String):Null<online.OnlineInGameChat.InGameSpeakerAnchor>
	{
		if (playerId == null || playerId.length == 0 || camGame == null) return null;
		var isBf:Bool = onlinePlaysAsBF();
		var isSpec = false;
		var live = online.OnlineManager.liveScores.get(playerId);
		if (live != null)
		{
			isBf = live.bfSide;
		}
		else if (online.OnlineManager.room != null && online.OnlineManager.room.members != null)
		{
			for (m in online.OnlineManager.room.members)
			{
				if (m != null && m.id == playerId)
				{
					if (m.isSpectator) isSpec = true;
					isBf = m.bfSide;
					break;
				}
			}
		}
		if (isSpec) return null;
		var ch:Character = getOnlineCharForPlayer(playerId, isBf);
		if (ch == null) return null;
		var wx:Float;
		var wy:Float;
		if (ch.isAnimateAtlas)
		{
			var mid = ch.getMidpoint();
			wx = mid.x;
			wy = mid.y - Math.max(80.0, ch.height * 0.48);
			mid.put();
		}
		else
		{
			var visW:Float = (ch.frameWidth > 0) ? (ch.frameWidth * Math.abs(ch.scale.x)) : ch.width;
			var visH:Float = (ch.frameHeight > 0) ? (ch.frameHeight * Math.abs(ch.scale.y)) : ch.height;
			var visLeft:Float = ch.x - ch.offset.x + ch.origin.x * (1.0 - ch.scale.x);
			var visTop:Float = ch.y - ch.offset.y + ch.origin.y * (1.0 - ch.scale.y);
			wx = visLeft + visW * 0.5;
			wy = visTop + Math.min(24.0, visH * 0.06);
		}
		var sx = (wx - camGame.scroll.x - camGame.width * 0.5) * camGame.zoom + camGame.width * 0.5 + camGame.x;
		var sy = (wy - camGame.scroll.y - camGame.height * 0.5) * camGame.zoom + camGame.height * 0.5 + camGame.y;
		return {x: sx, y: sy, bfSide: isBf};
	}

	var _onlineBfSkinIconPath:String = null;
	var _onlineDadSkinIconPath:String = null;
	var _onlineBfSkinApplied:Bool = false;
	var _onlineDadSkinApplied:Bool = false;
	var _onlineLockedBfChar:Character = null;
	var _onlineLockedDadChar:Character = null;
	var _onlineBfInitValid:Bool = false;
	var _onlineBfInitX:Float = 0.0;
	var _onlineBfInitY:Float = 0.0;
	var _onlineDadInitValid:Bool = false;
	var _onlineDadInitX:Float = 0.0;
	var _onlineDadInitY:Float = 0.0;
	var _onlineBfVirtPos:Map<String, {x:Float, y:Float}> = new Map();
	var _onlineDadVirtPos:Map<String, {x:Float, y:Float}> = new Map();
	var _onlineBfVirtAlign:Map<String, {dx:Float, dy:Float, camX:Float, camY:Float, initX:Float, initY:Float}> = new Map();
	var _onlineDadVirtAlign:Map<String, {dx:Float, dy:Float, camX:Float, camY:Float, initX:Float, initY:Float}> = new Map();
	var _onlineBfCurDx:Float = 0.0;
	var _onlineBfCurDy:Float = 0.0;
	var _onlineDadCurDx:Float = 0.0;
	var _onlineDadCurDy:Float = 0.0;
	var _onlineBfIdleBounds:online.OnlineCharPreviewUtil.CharVisualBounds = null;
	var _onlineDadIdleBounds:online.OnlineCharPreviewUtil.CharVisualBounds = null;
	var _onlineBfIdleMidOffX:Float = 0.0;
	var _onlineBfIdleMidOffY:Float = 0.0;
	var _onlineDadIdleMidOffX:Float = 0.0;
	var _onlineDadIdleMidOffY:Float = 0.0;
	var _onlineBfPosProxy:Character = null;
	var _onlineDadPosProxy:Character = null;
	var _onlineBfProxyStack:Array<Character> = [];
	var _onlineDadProxyStack:Array<Character> = [];
	var _onlineBfAwaitingGroupSnap:Bool = false;
	var _onlineDadAwaitingGroupSnap:Bool = false;
	var _onlineBfLastGroupX:Float = Math.NaN;
	var _onlineDadLastGroupX:Float = Math.NaN;
	var _onlineBfDodgeTriggered:Bool = false;
	var _onlineBfProxyOffX:Float = 0.0;
	var _onlineBfProxyOffY:Float = 0.0;
	var _onlineDadProxyOffX:Float = 0.0;
	var _onlineDadProxyOffY:Float = 0.0;
	var _onlineBfSavedLocalOffValid:Bool = false;
	var _onlineBfSavedLocalOffX:Float = 0.0;
	var _onlineBfSavedLocalOffY:Float = 0.0;
	var _onlineDadSavedLocalOffValid:Bool = false;
	var _onlineDadSavedLocalOffX:Float = 0.0;
	var _onlineDadSavedLocalOffY:Float = 0.0;
	var _onlineBfSavedOrder:Int = -1;
	var _onlineDadSavedOrder:Int = -1;
	var _onlineBfWalkLastX:Float = Math.NaN;
	var _onlineDadWalkLastX:Float = Math.NaN;
	var _onlineBfWalkPhase:Float = 0.0;
	var _onlineDadWalkPhase:Float = 0.0;
	var _onlineBfWalkBobY:Float = 0.0;
	var _onlineDadWalkBobY:Float = 0.0;
	var _onlineVoiceDuckHold:Float = 0.0;
	var _onlineVoiceDuckMult:Float = 1.0;
	var _onlineVoiceDuckLastApplied:Float = -1.0;
	var _onlineVoiceDuckBaseVol:Float = 1.0;
	var onlineRemoteCombo:Int = 0;
	var onlineRemoteCombos:Map<String, Int> = new Map();
	var onlineRemotePopupOwners:Map<FlxSprite, String> = new Map();
	var onlineRemoteComboGroup:FlxSpriteGroup = null;
	var onlineRemoteNameGroup:FlxTypedGroup<FlxText> = null;

	public inline function isOnlineModchartLocked():Bool
	{
		if (cne != null) return cne.isOnlineModchartLocked();
		return isOnlineMatch() && !_onlineDynStrumNeedsRefresh && (_onlineStrumsLocked || online.OnlineManager.isModchartsDisabled());
	}

	function onlineCharacterExists(charName:String):Bool
	{
		if (charName == null) return false;
		var clean = charName.trim();
		if (clean.length == 0) return false;
		if (Paths.fileExists('characters/$clean.json', TEXT)) return true;
		if (Paths.anyExists(Paths.getSharedPath('characters/$clean.json'), TEXT)) return true;
		if (backend.VSliceModCompat.isActive() && Paths.fileExists('data/characters/$clean.json', TEXT)) return true;
		#if sys
		if (online.OnlineCharPreviewUtil.findSkinSourceAnywhere(clean, Mods.currentModDirectory) != null) return true;
		#end
		return false;
	}

	var _onlineLastLocalHitTime:Float = -999999;
	var _onlineLastRemoteHitTime:Float = -999999;

	function setLocalVocalsVolume(vol:Float)
	{
		var hasPlrTrack:Bool = (vocals != null && vocals.length > 0);
		var hasOppTrack:Bool = (opponentVocals != null && opponentVocals.length > 0);
		var singleTrack:Bool = (hasPlrTrack != hasOppTrack) || (!hasPlrTrack && !hasOppTrack);
		if (singleTrack)
		{
			if (isOnlineMatch() && vol <= 0)
			{
				// on single-track voices songs (whether loaded in vocals or opponentVocals, e.g. V-Slice songs with only Voices-kapi-erect.ogg),
				// never mute while the other player is actively singing
				var sec = (SONG != null && SONG.notes != null && curSection >= 0 && curSection < SONG.notes.length) ? SONG.notes[curSection] : null;
				if ((sec != null && sec.mustHitSection != onlinePlaysAsBF()) || (Conductor.songPosition - _onlineLastRemoteHitTime) < 1200)
					return;
			}
			var sole:FlxSound = hasPlrTrack ? vocals : (hasOppTrack ? opponentVocals : vocals);
			if (sole != null) sole.volume = vol;
			return;
		}
		if (isOnlineMatch() && !onlinePlaysAsBF())
			opponentVocals.volume = vol;
		else if (vocals != null)
			vocals.volume = vol;
	}

	function setRemoteVocalsVolume(vol:Float)
	{
		var hasPlrTrack:Bool = (vocals != null && vocals.length > 0);
		var hasOppTrack:Bool = (opponentVocals != null && opponentVocals.length > 0);
		var singleTrack:Bool = (hasPlrTrack != hasOppTrack) || (!hasPlrTrack && !hasOppTrack);
		if (singleTrack)
		{
			if (isOnlineMatch() && vol <= 0)
			{
				// on single-track voices songs (e.g. V-Slice songs with only Voices-kapi-erect.ogg),
				// never mute the shared vocal track while the local player is actively hitting notes
				var sec = (SONG != null && SONG.notes != null && curSection >= 0 && curSection < SONG.notes.length) ? SONG.notes[curSection] : null;
				if ((sec != null && sec.mustHitSection == onlinePlaysAsBF()) || (Conductor.songPosition - _onlineLastLocalHitTime) < 1200)
					return;
			}
			var sole:FlxSound = hasPlrTrack ? vocals : (hasOppTrack ? opponentVocals : vocals);
			if (sole != null) sole.volume = vol;
			return;
		}
		if (isOnlineMatch() && !onlinePlaysAsBF())
		{
			if (vocals != null) vocals.volume = vol;
		}
		else if (opponentVocals != null)
			opponentVocals.volume = vol;
	}

	public function allowOnlineScriptCharAnim(char:Character, anim:String, forced:Bool):Bool
	{
		if (!isOnlineMatch() || !online.OnlineManager.hasRemoteOpponent() || char == null || anim == null)
			return true;
		if (onlineForcedSingleSide != 0)
			return true;
		var localCh = getLocalChar();
		var remoteCh = getRemoteChar();
		if (char == remoteCh && char != localCh)
		{
			var low = anim.toLowerCase();
			// allow BF's local attack hit reaction (hurt) to play on dad (e.g. knockout BF attacking cuphead)
			// while still blocking fake remote 'dodge'/'attack'/'shoot' or Dad's local miss-check 'hurt' on BF.
			if (char == dad && onlinePlaysAsBF() && low.indexOf('hurt') >= 0)
				return true;
			var isMissAnim:Bool = low == 'miss' || low.endsWith('miss') || low.indexOf('-miss') >= 0 || low.indexOf('_miss') >= 0
				|| low.indexOf('miss-') >= 0 || low.indexOf('miss_') >= 0 || (low.startsWith('sing') && low.indexOf('miss') >= 0);
			if (isMissAnim || low.indexOf('dodge') >= 0 || low.indexOf('hurt') >= 0 || low.indexOf('attack') >= 0 || low.indexOf('shoot') >= 0)
				return false;
		}
		return true;
	}

	public function broadcastOnlineScriptCharAnim(char:Character, anim:String, special:Bool)
	{
		if (!isOnlineMatch() || char == null || anim == null) return;
		var low = anim.toLowerCase();
		if (low.length == 0 || low.startsWith('idle') || low.startsWith('dance')) return;
		if (char == getLocalChar() || char == gf)
			online.OnlineManager.sendCharPlay(anim, char == gf, special || low.indexOf('dodge') >= 0 || low.indexOf('hurt') >= 0 || low.indexOf('attack') >= 0);
	}

	public var iconP1:HealthIcon;
	public var iconP2:HealthIcon;
	public var camHUD:FlxCamera;
	public var camGame:FlxCamera;
	public var camOther:FlxCamera;
	public var camFairNotes:FlxCamera;
	public var camEdgeHUD:FlxCamera;
	public var camEdgeOther:FlxCamera;
	public var camHitbox:backend.PsychCamera;
	public var camMobile:FlxCamera;
	public var camOnlineChat:FlxCamera;
	private var touchHitbox:mobile.TouchHitbox = null;
	private var touchAuxButtons:mobile.TouchAuxButtons = null;
	private var _hitboxColorSyncTimer:Float = 0;
	private var _lastHitboxColorSig:String = '';
	private var _hitboxFilterScratch:Array<openfl.filters.BitmapFilter> = [];
	private var _lastHitboxFilters:Array<openfl.filters.BitmapFilter> = null;
	private var edgeMirrorGroup:FlxTypedGroup<FlxSprite>;
	private var edgeMirrors:backend.WidescreenUtil.FullscreenEdgeMirrors;
	public var cameraSpeed:Float = 1;

	public static inline function getHudWidth():Int
	{
		return backend.WidescreenUtil.getHudWidth();
	}

	private var vsliceCanonicalStrums:Map<StrumNote, {x:Float, y:Float, scale:Float, w:Float, h:Float, alpha:Float}> = new Map();
	public var vslicePlayerStrumScale:FlxPoint = null;
	public var vsliceOppStrumScale:FlxPoint = null;
	public var vslicePlayerStrumDirectScale:FlxPoint = null;
	public var vsliceOppStrumDirectScale:FlxPoint = null;

	public function getVSliceStrumlineScale(isPlayer:Bool, isDirect:Bool = false):FlxPoint
	{
		var pt:FlxPoint = isDirect
			? (isPlayer ? vslicePlayerStrumDirectScale : vsliceOppStrumDirectScale)
			: (isPlayer ? vslicePlayerStrumScale : vsliceOppStrumScale);
		if (pt == null)
		{
			pt = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:FlxPoint)
			{
				if (isDirect)
					applyVSliceStrumlineDirectScale(isPlayer, p.x, p.y);
				else
					applyVSliceStrumlineScale(isPlayer, p.x, p.y);
			});
			pt.set(1.0, 1.0);
			if (isDirect)
			{
				if (isPlayer) vslicePlayerStrumDirectScale = pt;
				else vsliceOppStrumDirectScale = pt;
			}
			else
			{
				if (isPlayer) vslicePlayerStrumScale = pt;
				else vsliceOppStrumScale = pt;
			}
		}
		return pt;
	}

	public function applyVSliceStrumlineDirectScale(isPlayer:Bool, rawSx:Float, rawSy:Float)
	{
		var sx:Float = (!Math.isFinite(rawSx) || rawSx < 0.01) ? 0.01 : rawSx;
		var sy:Float = (!Math.isFinite(rawSy) || rawSy < 0.01) ? 0.01 : rawSy;
		var grp = isPlayer ? playerStrums : opponentStrums;
		if (grp != null && grp.members != null)
		{
			// Match FlxSpriteGroup.scaleTransform: overwrite child scale directly without altering lane spacing
			for (sn in grp.members)
			{
				if (sn == null || sn.scale == null) continue;
				if (Math.isNaN(sn.vsliceBaseScaleX) || sn.vsliceBaseScaleX <= 0.001)
				{
					sn.vsliceBaseScaleX = sn.scale.x;
					sn.vsliceBaseScaleY = sn.scale.y;
				}
				sn.scale.set(sx, sy);
			}
		}
	}

	public function applyVSliceStrumScaleToNote(n:Note)
	{
		if (n == null || n.scale == null) return;
		var scPt:FlxPoint = n.mustPress ? vslicePlayerStrumScale : vsliceOppStrumScale;
		var sx:Float = (scPt != null && Math.isFinite(scPt.x) && scPt.x > 0.01) ? scPt.x : 1.0;
		var sy:Float = (scPt != null && Math.isFinite(scPt.y) && scPt.y > 0.01) ? scPt.y : 1.0;
		if (Math.isNaN(n.vsliceBaseScaleX) || n.vsliceBaseScaleX <= 0.001)
		{
			n.vsliceBaseScaleX = n.scale.x;
			n.vsliceBaseScaleY = n.scale.y;
		}
		if (n._vsliceLuaCustomized)
		{
			if (Math.abs(sx - 1.0) > 0.0005 || Math.abs(sy - 1.0) > 0.0005)
				n.scale.set(n.scale.x * sx, n.isSustainNote ? n.scale.y : (n.scale.y * sy));
			return;
		}
		if (Math.abs(sx - 1.0) > 0.0005 || Math.abs(sy - 1.0) > 0.0005)
			n.scale.set(n.vsliceBaseScaleX * sx, n.isSustainNote ? n.vsliceBaseScaleY : (n.vsliceBaseScaleY * sy));
		else if (Math.abs(n.scale.x - n.vsliceBaseScaleX) > 0.0005 || (!n.isSustainNote && Math.abs(n.scale.y - n.vsliceBaseScaleY) > 0.0005))
			n.scale.set(n.vsliceBaseScaleX, n.vsliceBaseScaleY);
	}

	public function applyVSliceStrumlineScale(isPlayer:Bool, rawSx:Float, rawSy:Float)
	{
		var sx:Float = (!Math.isFinite(rawSx) || rawSx < 0.01) ? 0.01 : rawSx;
		var sy:Float = (!Math.isFinite(rawSy) || rawSy < 0.01) ? 0.01 : rawSy;
		var grp = isPlayer ? playerStrums : opponentStrums;
		if (grp != null && grp.members != null)
		{
			var anchorX:Float = Math.NaN;
			for (sn in grp.members)
			{
				if (sn == null || sn.scale == null) continue;
				if (Math.isNaN(sn.vsliceBaseScaleX) || sn.vsliceBaseScaleX <= 0.001)
				{
					sn.vsliceBaseScaleX = sn.scale.x;
					sn.vsliceBaseScaleY = sn.scale.y;
				}
				if (Math.isNaN(sn.vsliceBaseX))
					sn.vsliceBaseX = sn.x;
				if (Math.isNaN(anchorX) || sn.vsliceBaseX < anchorX)
					anchorX = sn.vsliceBaseX;
			}
			for (sn in grp.members)
			{
				if (sn == null || sn.scale == null) continue;
				sn.scale.set(sn.vsliceBaseScaleX * sx, sn.vsliceBaseScaleY * sy);
				// Match V-Slice Strumline.setNoteSpacing(): scale lane spacing relative to lane 0 and
				// compensate Flixel center-origin scaling so lane 0's visual left edge stays pinned.
				if (!Math.isNaN(anchorX) && !Math.isNaN(sn.vsliceBaseX))
				{
					var halfW = (sn.width > 0 ? sn.width : objects.Note.swagWidth) * 0.5;
					sn.x = anchorX + (sn.vsliceBaseX - anchorX) * sx + halfW * (sx - 1.0);
				}
			}
		}
		if (notes != null && notes.members != null)
		{
			for (n in notes.members)
			{
				if (n == null || n.mustPress != isPlayer) continue;
				applyVSliceStrumScaleToNote(n);
			}
		}
		if (vsliceSustainTrails != null && vsliceSustainTrails.members != null)
		{
			for (tr in vsliceSustainTrails.members)
			{
				if (tr != null && tr.alive && tr.mustPress == isPlayer)
					tr.syncStrumScale(sx);
			}
		}
	}

	public inline function isVSliceMobile():Bool
	{
		return mobile.TouchHitbox.isVSliceActiveInGameplay();
	}

	public static inline function isVSliceActive():Bool
	{
		return instance != null && mobile.TouchHitbox.isVSliceActiveInGameplay();
	}

	public static inline function isEffectiveDownScroll():Bool
	{
		return isVSliceActive() || ClientPrefs.data.downScroll;
	}

	public static inline function isBlazinForcedMiddleScroll():Bool
	{
		return SONG != null && Paths.formatToSongPath(SONG.song) == 'blazin' && !(instance != null && instance.isOnlineMatch());
	}

	public static inline function isEffectiveMiddleScroll():Bool
	{
		if (online.LocalCoopManager.isActiveInMatch()) return false;
		return (!isVSliceActive() && ClientPrefs.data.middleScroll) || isBlazinForcedMiddleScroll();
	}

	private function getVSlicePlayerStrumCenterY():Float
	{
		return backend.ManiaUtil.getVSliceCenterY(FlxG.height);
	}

	private inline function getLockedNoteCamera():FlxCamera
	{
		return (camFairNotes != null) ? camFairNotes : camHUD;
	}

	private function syncCameraDisplayOrder(cList:Array<FlxCamera>)
	{
		if (cList == null || camFairNotes == null) return;
		try
		{
			if (FlxG.game != null && camFairNotes.flashSprite != null && FlxG.game.contains(camFairNotes.flashSprite))
			{
				var baseChildIdx:Int = (cList.length > 0 && cList[0] != null && cList[0].flashSprite != null && FlxG.game.contains(cList[0].flashSprite))
					? FlxG.game.getChildIndex(cList[0].flashSprite) : 0;
				for (ci in 0...cList.length)
				{
					var camObj = cList[ci];
					if (camObj != null && camObj.flashSprite != null && FlxG.game.contains(camObj.flashSprite))
					{
						camObj.ID = ci;
						var wantChild = Std.int(Math.min(FlxG.game.numChildren - 1, baseChildIdx + ci));
						FlxG.game.setChildIndex(camObj.flashSprite, wantChild);
					}
				}
			}
		}
		catch (_:Dynamic) {}
	}

	private function restoreLockedNoteCameras(?minAboveCam:FlxCamera = null)
	{
		var targetCam:FlxCamera = getLockedNoteCamera();
		if (targetCam == null) return;
		if (camFairNotes != null)
		{
			camFairNotes.visible = true;
			camFairNotes.alpha = 1.0;
			camFairNotes.angle = 0;
			camFairNotes.zoom = 1.0;
			camFairNotes.x = 0;
			camFairNotes.y = 0;
			// Guard against scripts (e.g. Bonetravaganza shaders.hx) that remove & re-add camGame/camHUD/camOther
			// in onCreate(), leaving camFairNotes buried underneath the opaque stage camera, and float above
			// active video cameras while keeping touch control cameras strictly on top.
			var cList = FlxG.cameras.list;
			if (cList != null)
			{
				var fairIdx = cList.indexOf(camFairNotes);
				var maxBaseIdx = -1;
				for (bc in [camGame, camHUD, camOther])
				{
					if (bc != null)
					{
						var bi = cList.indexOf(bc);
						if (bi > maxBaseIdx) maxBaseIdx = bi;
					}
				}
				if (minAboveCam != null && minAboveCam != camFairNotes)
				{
					var mi = cList.indexOf(minAboveCam);
					if (mi > maxBaseIdx) maxBaseIdx = mi;
				}
				var topLimit:Int = cList.length - 1;
				for (tc in [camHitbox, camMobile])
				{
					if (tc != null)
					{
						var ti = cList.indexOf(tc);
						if (ti >= 0 && ti - 1 < topLimit) topLimit = ti - 1;
					}
				}
				if (maxBaseIdx > topLimit) maxBaseIdx = topLimit;
				if (fairIdx >= 0 && maxBaseIdx >= 0 && fairIdx < maxBaseIdx)
				{
					cList.splice(fairIdx, 1);
					if (maxBaseIdx > cList.length) maxBaseIdx = cList.length;
					cList.insert(maxBaseIdx, camFairNotes);
					syncCameraDisplayOrder(cList);
				}
			}
		}
		if (strumLineNotes != null)
		{
			if (strumLineNotes.cameras == null || strumLineNotes.cameras.length != 1 || strumLineNotes.cameras[0] != targetCam)
				strumLineNotes.cameras = [targetCam];
			for (st in strumLineNotes)
			{
				if (st == null) continue;
				if (st.cameras == null || st.cameras.length != 1 || st.cameras[0] != targetCam)
					st.cameras = [targetCam];
				if (st.scrollFactor.x != 0 || st.scrollFactor.y != 0)
					st.scrollFactor.set(0, 0);
			}
		}
		if (notes != null)
		{
			if (notes.cameras == null || notes.cameras.length != 1 || notes.cameras[0] != targetCam)
				notes.cameras = [targetCam];
			for (n in notes)
			{
				if (n == null) continue;
				if (n.cameras == null || n.cameras.length != 1 || n.cameras[0] != targetCam)
					n.cameras = [targetCam];
				if (n.scrollFactor.x != 0 || n.scrollFactor.y != 0)
					n.scrollFactor.set(0, 0);
			}
		}
		if (grpNoteSplashes != null)
		{
			if (grpNoteSplashes.cameras == null || grpNoteSplashes.cameras.length != 1 || grpNoteSplashes.cameras[0] != targetCam)
				grpNoteSplashes.cameras = [targetCam];
			for (sp in grpNoteSplashes)
				if (sp != null && (sp.cameras == null || sp.cameras.length != 1 || sp.cameras[0] != targetCam))
					sp.cameras = [targetCam];
		}
		if (vsliceSustainTrails != null)
		{
			if (vsliceSustainTrails.cameras == null || vsliceSustainTrails.cameras.length != 1 || vsliceSustainTrails.cameras[0] != targetCam)
				vsliceSustainTrails.cameras = [targetCam];
			for (tr in vsliceSustainTrails)
				if (tr != null && (tr.cameras == null || tr.cameras.length != 1 || tr.cameras[0] != targetCam))
					tr.cameras = [targetCam];
		}
		if (vsliceHoldCovers != null)
		{
			if (vsliceHoldCovers.cameras == null || vsliceHoldCovers.cameras.length != 1 || vsliceHoldCovers.cameras[0] != targetCam)
				vsliceHoldCovers.cameras = [targetCam];
			for (hc in vsliceHoldCovers)
				if (hc != null && (hc.cameras == null || hc.cameras.length != 1 || hc.cameras[0] != targetCam))
					hc.cameras = [targetCam];
		}

		// guard against scripts like gamebreaker dxnotes.lua calling setObjectOrder which hides notes behind stage sprites
		// while preserving mods like indie cross that place noteGroup right behind uiGroup
		if (noteGroup != null && uiGroup != null)
		{
			var ngIdx:Int = members.indexOf(noteGroup);
			var uiIdx:Int = members.indexOf(uiGroup);
			var stageFloor:Int = (boyfriendGroup != null) ? members.indexOf(boyfriendGroup) : ((dadGroup != null) ? members.indexOf(dadGroup) : -1);
			if (ngIdx >= 0 && uiIdx >= 0 && (stageFloor >= 0 ? ngIdx <= stageFloor : ngIdx == 0))
			{
				remove(noteGroup, true);
				insert(members.indexOf(uiGroup) + 1, noteGroup);
			}
		}

		if (variables != null && variables.exists('camNotes'))
		{
			var cnRaw:Dynamic = variables.get('camNotes');
			if (cnRaw != null && Std.isOfType(cnRaw, FlxCamera))
			{
				var cn:FlxCamera = cast cnRaw;
				cn.angle = 0;
				cn.x = Std.isOfType(cn, backend.WidescreenUtil.WideHudCamera) ? 0.0 : backend.WidescreenUtil.getHudOffsetX();
				cn.y = 0;
				cn.zoom = 1;
				cn.alpha = 1;
				cn.visible = true;
			}
		}
	}

	static function eventsHaveDynamicKeys(evList:Array<Dynamic>):Bool
	{
		if (evList == null || evList.length == 0) return false;
		for (evGroup in evList)
		{
			if (evGroup == null || !Std.isOfType(evGroup, Array)) continue;
			var arr:Array<Dynamic> = cast evGroup;
			if (arr.length < 2 || arr[1] == null || !Std.isOfType(arr[1], Array)) continue;
			var subs:Array<Dynamic> = cast arr[1];
			for (sub in subs)
			{
				if (sub == null || !Std.isOfType(sub, Array)) continue;
				var subArr:Array<Dynamic> = cast sub;
				if (subArr.length < 1 || subArr[0] == null) continue;
				var evName:String = Std.string(subArr[0]).trim().toLowerCase();
				if (evName == 'change keys' || evName == 'change mania' || evName == 'set key count'
					|| evName == 'change key count' || evName == 'change keycount' || evName == 'set keys'
					|| evName == 'set mania')
					return true;
			}
		}
		return false;
	}

	static function songHasDynamicKeyEvents(song:SwagSong):Bool
	{
		if (song == null) return false;
		if (eventsHaveDynamicKeys(song.events)) return true;
		try
		{
			var evChart:SwagSong = Song.getChart('events', Paths.formatToSongPath(song.song));
			if (evChart != null && eventsHaveDynamicKeys(evChart.events)) return true;
		}
		catch (_:Dynamic) {}
		return false;
	}

	private function enforceVSliceStrumLock(syncNotes:Bool = true)
	{
		if (!isVSliceMobile()) return;
		// If a dynamic multi-key script destroyed and rebuilt strums mid-song, drop stale canonical entries
		var hasStaleVSlice:Bool = false;
		for (stCheck in vsliceCanonicalStrums.keys())
		{
			if (stCheck == null || !stCheck.exists) { hasStaleVSlice = true; break; }
		}
		if (hasStaleVSlice)
		{
			vsliceCanonicalStrums.clear();
			return;
		}
		restoreLockedNoteCameras();
		var strumDirtied = false;
		for (strum => cfg in vsliceCanonicalStrums)
		{
			if (strum == null) continue;
			if (Math.abs(strum.x - cfg.x) > 0.01 || Math.abs(strum.y - cfg.y) > 0.01
				|| Math.abs(strum.angle) > 0.01 || Math.abs(strum.direction - 90) > 0.01
				|| !strum.downScroll || !strum.visible || Math.abs(strum.alpha - cfg.alpha) > 0.005)
				strumDirtied = true;
			strum.x = cfg.x;
			strum.y = cfg.y;
			strum.angle = 0;
			strum.direction = 90;
			strum.downScroll = true;
			strum.visible = true;
			strum.alpha = cfg.alpha;
			if (Math.abs(strum.scale.x - cfg.scale) > 0.001 || Math.abs(strum.scale.y - cfg.scale) > 0.001 || Math.abs(strum.width - cfg.w) > 0.5 || Math.abs(strum.height - cfg.h) > 0.5)
			{
				strumDirtied = true;
				strum.scale.set(cfg.scale, cfg.scale);
				// restore canonical static hitbox dimensions directly
				strum.width = cfg.w;
				strum.height = cfg.h;
				strum.centerOffsets();
				strum.centerOrigin();
			}
		}
		if (syncNotes && notes != null && (strumDirtied || hasActiveScripts()))
		{
			var fakeCrochet:Float = (SONG != null && SONG.bpm > 0) ? ((60 / SONG.bpm) * 1000) : 500;
			for (daNote in notes)
			{
				if (daNote == null || !daNote.exists) continue;
				if (!isLocalNote(daNote))
				{
					daNote.visible = false;
					continue;
				}
				daNote.copyX = true;
				daNote.copyY = true;
				if (!daNote.isSustainNote)
				{
					daNote.copyAngle = true;
					daNote.angle = 0;
				}
				if (startedCountdown)
				{
					var stGrp = daNote.mustPress ? playerStrums : opponentStrums;
					var st:StrumNote = (stGrp != null && daNote.noteData >= 0 && daNote.noteData < stGrp.members.length) ? stGrp.members[daNote.noteData] : null;
					if (st != null)
						daNote.followStrumNote(st, fakeCrochet, getSideSongSpeed(daNote.mustPress) / playbackRate);
				}
			}
		}
	}

	public var songScore:Int = 0;
	public var lerpScore:Float = 0;
	public var songHits:Int = 0;
	public var songMisses:Int = 0;
	public var scoreTxt:FlxText;
	var timeTxt:FlxText;
	var scoreTxtTween:FlxTween;

	public static var campaignScore:Int = 0;
	public static var campaignMisses:Int = 0;
	public static var campaignSicks:Int = 0;
	public static var campaignGoods:Int = 0;
	public static var campaignBads:Int = 0;
	public static var campaignShits:Int = 0;
	public static var campaignMaxCombo:Int = 0;
	public static var campaignTotalNotesHit:Int = 0;
	public static var seenCutscene:Bool = false;

	public static function resetCampaignResultTallies()
	{
		campaignSicks = 0;
		campaignGoods = 0;
		campaignBads = 0;
		campaignShits = 0;
		campaignMaxCombo = 0;
		campaignTotalNotesHit = 0;
	}
	public static var deathCounter:Int = 0;

	public var defaultCamZoom:Float = 1.05;
	public var cameraBopMultiplier:Float = 1.0;
	public var cameraBopIntensity:Float = 1.015;
	public var hudCameraZoomIntensity:Float = 0.03;
	public var defaultHUDCameraZoom:Float = 1.0;
	public var cameraZoomRate:Float = 4.0;
	public var cameraZoomRateOffset:Float = 0.0;
	var _vsliceBopConfigured:Bool = false;
	var vsliceStageBaseZoom:Float = 1.05;
	var vsliceCamFollowTween:FlxTween = null;
	var vsliceCamZoomTween:FlxTween = null;
	var vsliceZoomHelper:{val:Float} = {val: 1.05};
	var vsliceZoomLastBase:Float = 1.05;
	var _vsliceBopActive:Bool = false;
	var _vsliceBopRate:Float = 4.0;
	var _vsliceBopOffset:Float = 0.0;
	var _vsliceBopIntensity:Float = 1.0;

	public inline function isOnlineBfSkinLocked():Bool
		return _onlineBfSkinApplied && !online.OnlineManager.getAllowCharSwap();

	public inline function isOnlineDadSkinLocked():Bool
		return isOnlineMatch() && _onlineDadSkinApplied;

	public function setVSliceCameraZoomRate(rate:Float)
	{
		cameraZoomRate = rate;
		_vsliceBopRate = rate;
		_vsliceBopConfigured = true;
		_vsliceBopActive = (rate > 0.0);
	}

	// how big to stretch the pixel art assets
	public static var daPixelZoom:Float = 6;
	private var singAnimations:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];

	public var inCutscene:Bool = false;
	public var skipCountdown:Bool = false;
	var songLength:Float = 0;

	public var boyfriendCameraOffset:Array<Float> = null;
	public var opponentCameraOffset:Array<Float> = null;
	public var girlfriendCameraOffset:Array<Float> = null;

	#if DISCORD_ALLOWED
	// Discord RPC variables
	var storyDifficultyText:String = "";
	var detailsText:String = "";
	var detailsPausedText:String = "";
	static inline function formatDiscordSongState(songTitle:String, diff:String):String
	{
		var cleanSong:String = (songTitle != null) ? songTitle : '';
		var cleanDiff:String = (diff != null) ? diff.trim() : '';
		return (cleanDiff.length > 0) ? (cleanSong + " (" + cleanDiff + ")") : cleanSong;
	}
	#end

	//Achievement shit
	var keysPressed:Array<Int> = [];
	var boyfriendIdleTime:Float = 0.0;
	var boyfriendIdled:Bool = false;

	// Lua shit
	public static var instance:PlayState;
	#if LUA_ALLOWED public var luaArray:Array<FunkinLua> = []; #end

	#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
	private var luaDebugGroup:FlxTypedGroup<psychlua.DebugLuaText>;
	#end
	public var introSoundsSuffix:String = '';

	// Less laggy controls
	private var keysArray:Array<String>;
	public var songName:String;

	// Callbacks for stages
	public var startCallback:Void->Void = null;
	public var endCallback:Void->Void = null;

	private static var _lastLoadedModDirectory:String = '';
	public static var nextReloadAll:Bool = false;
	public static var isVSliceSongSession:Bool = false;
	@:allow(backend.CNECompact)
	public var cne:backend.CNECompact.CneSession = null;
	public inline function isCNESession():Bool return cne != null;
	public inline function isVSliceSession():Bool
	{
		return backend.VSliceModCompat.isActive()
			&& (isVSliceSongSession
				|| (backend.VSliceModCompat.activeSongSlug != null && backend.VSliceModCompat.activeSongSlug.length > 0)
				|| backend.VSliceModCompat.activeStageChars.exists(curStage));
	}

	override public function create()
	{
		//trace('Playback Rate: ' + playbackRate);
		var _psT0:Float = haxe.Timer.stamp();
		var _psTPrev:Float = _psT0;
		inline function _psMark(tag:String):Void {
			var _now:Float = haxe.Timer.stamp();
			var _dt:Int = Math.round((_now - _psTPrev) * 1000);
			if (_dt >= 15 || tag == 'end')
				backend.DebugTrace.code('PS:T', '$tag dt=${_dt}ms total=${Math.round((_now - _psT0) * 1000)}ms');
			_psTPrev = _now;
		}
		backend.DebugTrace.resetPlayFrameFlags();
		backend.DebugTrace.code('PS:CREATE_IN', (SONG != null ? SONG.song : '') + ' mod=' + Mods.currentModDirectory);
		_lastLoadedModDirectory = Mods.currentModDirectory;
		backend.CrashRecoveryUtil.recordContext('PlayState', SONG != null ? SONG.song : '', Mods.currentModDirectory != null ? Mods.currentModDirectory : '');
		isVSliceSongSession = (backend.VSliceModCompat.activeSongSlug != null)
			|| (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && backend.VSliceModCompat.isVSliceOnlyMod(Mods.currentModDirectory));
		#if HSCRIPT_ALLOWED
		psychlua.HScript.resetErrorDiagnostics();
		#end
		if (isVSliceSongSession || backend.VSliceModCompat.isActive())
		{
			backend.VSliceModCompat.VSliceConductorProxy.beatHit.removeAll();
			backend.VSliceModCompat.VSliceConductorProxy.stepHit.removeAll();
			backend.VSliceModCompat.VSliceConductorProxy.measureHit.removeAll();
			backend.VSliceModCompat.getConductorProxy().reset();
		}
		Paths.clearStoredMemory();
		if(nextReloadAll)
		{
			Paths.clearUnusedMemory();
			Language.reloadPhrases();
		}
		nextReloadAll = false;

		startCallback = startCountdown;
		endCallback = endSong;

		// for lua
		instance = this;
		snapshotClientPrefs();

		PauseSubState.songName = null; //Reset to default
		online.OnlineUiKit.clearCache();
		_isWatchingReplay = false;
		_replayOpponentMode = false;
		_replayHeldLanes = [];
		_replayPendingRelease = [];
		_replayGhostTap = true;
		_replayRatingOffset = 0.0;
		_replaySafeFrames = null;
		_replayRecordedRate = 1.0;
		online.competitive.CompetitiveReplay.activePlayer = null;
		if (!isOnlineMatch() && !chartingMode && online.competitive.CompetitiveReplay.pendingPlayMode && online.competitive.CompetitiveReplay.activeReplayData != null)
		{
			_isWatchingReplay = true;
			online.competitive.CompetitiveReplay.pendingPlayMode = false;
			var repData:Dynamic = online.competitive.CompetitiveReplay.activeReplayData;
			_replayOpponentMode = (repData.opponent_mode == true);
			_replayGhostTap = (repData.ghost_tapping != false);
			if (repData.rating_offset != null)
			{
				var rOff = Std.parseFloat(Std.string(repData.rating_offset));
				if (Math.isFinite(rOff)) _replayRatingOffset = Math.max(-200.0, Math.min(200.0, rOff));
			}
			if (repData.safe_frames != null)
			{
				var rSf = Std.parseFloat(Std.string(repData.safe_frames));
				if (Math.isFinite(rSf)) _replaySafeFrames = Math.max(2.0, Math.min(10.0, rSf));
			}
			online.competitive.CompetitiveReplay.activePlayer = new online.competitive.CompetitiveReplay.CompetitiveReplayPlayer(repData, ClientPrefs.data.noteOffset);
			if (repData.gameplay_modifiers != null && repData.gameplay_modifiers.songspeed != null)
			{
				var rSpd = Std.parseFloat(Std.string(repData.gameplay_modifiers.songspeed));
				if (!Math.isNaN(rSpd) && rSpd >= 0.25 && rSpd <= 4.0)
					_replayRecordedRate = rSpd;
			}
			playbackRate = _replayRecordedRate;
		}
		else
		{
			playbackRate = isOnlineMatch() ? 1.0 : ClientPrefs.getGameplaySetting('songspeed');
		}

		var wantPortKeys:Int = if (_isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
		{
			var rData:Dynamic = online.competitive.CompetitiveReplay.activeReplayData;
			var rawPk:Dynamic = (rData.portkeys != null) ? rData.portkeys
				: ((rData.gameplay_modifiers != null && rData.gameplay_modifiers.portkeys != null) ? rData.gameplay_modifiers.portkeys : 'Off');
			var pkStr:String = Std.string(rawPk).trim().toLowerCase();
			if (pkStr.endsWith('k')) pkStr = pkStr.substr(0, pkStr.length - 1);
			var pkVal:Null<Int> = (pkStr.length > 0 && pkStr != 'off' && pkStr != '0') ? Std.parseInt(pkStr) : null;
			(pkVal != null && pkVal >= 1 && pkVal <= 9) ? pkVal : 0;
		}
		else if (isOnlineMatch())
			online.OnlineManager.matchPortKeys
		else
			(!chartingMode ? backend.ManiaUtil.getConfiguredPortKeys() : 0);
		var prePortCanonical:String = null;
		var prePortChartHash:String = null;
		if (!chartingMode && !_isWatchingReplay && SONG != null)
		{
			try
			{
				// SONG is already normalized by Song.convert() so 0..keys-1 are player notes
				var preH = online.competitive.ChartHasher.hashChart(SONG, backend.ManiaUtil.getKeyCount(SONG), 0, true);
				prePortCanonical = preH.canonical;
				prePortChartHash = preH.hash;
			}
			catch (_:Dynamic) {}
		}
		isPortedMultikey = false;
		if (SONG != null && wantPortKeys >= 1 && wantPortKeys <= 9)
		{
			var origKeys:Int = backend.ManiaUtil.getKeyCount(SONG);
			var portRes = backend.ManiaUtil.portSongToKeys(SONG, wantPortKeys);
			if (portRes.changed)
			{
				objects.Note.globalRgbShaders = [];
				isPortedMultikey = (origKeys == 4 && backend.ManiaUtil.getKeyCount(SONG) != 4);
			}
		}

		if (online.LocalCoopManager.isActiveInMatch())
			online.LocalCoopManager.resetMatchStats();
		_localCoopP2Notes = [];

		var wantOverchart:Int = _isWatchingReplay ? 0
			: (isOnlineMatch()
				? online.OnlineManager.matchOverchart
				: (!chartingMode ? backend.OverchartUtil.getConfiguredLevel() : 0));
		if (SONG != null && wantOverchart > 0)
		{
			backend.OverchartUtil.applyToSong(SONG, wantOverchart);
		}

		keysArray = backend.ManiaUtil.getKeysArray(backend.ManiaUtil.getMania(SONG));

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();

		// Gameplay settings
		healthGain = _isWatchingReplay ? 1.0 : ClientPrefs.getGameplaySetting('healthgain');
		healthLoss = _isWatchingReplay ? 1.0 : ClientPrefs.getGameplaySetting('healthloss');
		instakillOnMiss = _isWatchingReplay ? false : ClientPrefs.getGameplaySetting('instakill');
		practiceMode = _isWatchingReplay ? false : ClientPrefs.getGameplaySetting('practice');
		cpuControlled = _isWatchingReplay ? false : ClientPrefs.getGameplaySetting('botplay');
		guitarHeroSustains = ClientPrefs.data.guitarHeroSustains;
		if (isOnlineMatch())
		{
			playbackRate = 1.0;
			healthGain = 1.0;
			healthLoss = 1.0;
			instakillOnMiss = false;
			practiceMode = false;
			cpuControlled = false;
			isStoryMode = false;
			seenCutscene = true;
		}

		// Keep camGame fullscreen while centering camHUD & camOther to 1280x720 for script/5K compatibility
		var hudW:Int = getHudWidth();
		var hudX:Float = backend.WidescreenUtil.getHudOffsetX();

		var isCnePending = backend.CNECompact.hasPendingSong() && (!chartingMode || states.editors.ChartingState.cneSourceChart != null);
		if (isCnePending)
		{
			var cGame = backend.CNECompact.createGameCamera();
			FlxG.cameras.reset(cGame);
			FlxG.cameras.setDefaultDrawTarget(cGame, true);
			_psychCameraInitialized = true;
			camGame = cGame;
		}
		else
		{
			camGame = initPsychCamera();
		}
		var wantEdgeCams:Bool = !isCnePending && (#if !mobile true #else (hudX > 0) #end);
		if (wantEdgeCams)
		{
			camEdgeHUD = new FlxCamera();
			camEdgeHUD.bgColor.alpha = 0;
			FlxG.cameras.add(camEdgeHUD, false);
		}
		if (isOnlineMatch())
		{
			// placed before camHUD so in-game chat toasts, drawer, and bubbles never cover strums or notes
			camOnlineChat = new FlxCamera();
			camOnlineChat.bgColor.alpha = 0;
			FlxG.cameras.add(camOnlineChat, false);
		}
		camHUD = isCnePending
			? backend.CNECompact.createHudCamera(0, 0, FlxG.width, FlxG.height)
			: new backend.WidescreenUtil.WideHudCamera(0, 0, hudW, FlxG.height);
		camHUD.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);

		if (wantEdgeCams)
		{
			camEdgeOther = new FlxCamera();
			camEdgeOther.bgColor.alpha = 0;
			FlxG.cameras.add(camEdgeOther, false);
		}
		camOther = isCnePending
			? backend.CNECompact.createHudCamera(0, 0, FlxG.width, FlxG.height)
			: new backend.WidescreenUtil.WideHudCamera(0, 0, hudW, FlxG.height);
		camOther.bgColor.alpha = 0;
		FlxG.cameras.add(camOther, false);

		if (isOnlineMatch())
		{
			// Dedicated Fair Lock note camera positioned strictly ABOVE camOther (so mod letterboxes/overlays
			// like nocturnal-protocol never hide locked notes) and BELOW hitboxes/pause/cutouts
			camFairNotes = new backend.WidescreenUtil.WideHudCamera(0, 0, hudW, FlxG.height);
			camFairNotes.bgColor.alpha = 0;
			FlxG.cameras.add(camFairNotes, false);
		}

		// V-Slice cutscene & cutout cameras: camCutscene covers full screen (incl. 20:9),
		// camCutouts sits above camCutscene so custom countdowns render over blackouts.
		camCutscene = new FlxCamera();
		camCutscene.bgColor.alpha = 0;
		FlxG.cameras.add(camCutscene, false);

		camCutouts = new backend.WidescreenUtil.WideHudCamera(0, 0, hudW, FlxG.height);
		camCutouts.bgColor.alpha = 0;
		FlxG.cameras.add(camCutouts, false);

		var wantHitbox:Bool = #if mobile true #else ClientPrefs.data.hitboxPreview #end;
		if (wantHitbox)
		{
			camHitbox = new backend.PsychCamera();
			camHitbox.bgColor.alpha = 0;
			FlxG.cameras.add(camHitbox, false);
		}

		camMobile = new FlxCamera();
		camMobile.bgColor.alpha = 0;
		FlxG.cameras.add(camMobile, false);

		if (wantEdgeCams)
		{
			edgeMirrorGroup = new FlxTypedGroup<FlxSprite>();
		}

		if (isNotesOnlyMode())
			applyNotesOnlyCameraState(true);

		// Automatically force standard Hitbox mode (disabling V-Slice touch arrows) on songs with modcharts
		// across all game modes so strum/HUD modcharts never conflict with V-Slice controls
		mobile.TouchHitbox.forceHitboxForSong = (SONG != null)
			? (mobile.TouchHitbox.detectLocalSongModchart(SONG.song, Mods.currentModDirectory, isCnePending, Song.loadedSongName)
				|| songHasDynamicKeyEvents(SONG))
			: false;

		touchHitbox = null;
		touchAuxButtons = null;
		if (wantHitbox)
		{
			touchHitbox = new mobile.TouchHitbox();
			touchHitbox.cameras = [camHitbox != null ? camHitbox : camMobile];
			if (ClientPrefs.data.auxButtonsEnabled)
			{
				touchAuxButtons = new mobile.TouchAuxButtons();
				touchAuxButtons.cameras = [camMobile];
			}
		}

		persistentUpdate = true;
		persistentDraw = true;

		if (SONG == null)
		{
			trace('ERROR: PlayState.SONG is null! Returning to menu to avoid crash.');
			MusicBeatState.switchState(isStoryMode ? new StoryMenuState() : new FreeplayState());
			return;
		}

		if (isCnePending)
		{
			cne = backend.CNECompact.attachToPlayState(this);
			#if DISCORD_ALLOWED
			var cneDiff:String = (cne != null && cne.difficulty != null) ? cne.difficulty.trim() : '';
			storyDifficultyText = (cneDiff.length > 0) ? cneDiff : Difficulty.getString();
			if (isStoryMode)
				detailsText = "Story Mode: " + (WeekData.getCurrentWeek() != null ? WeekData.getCurrentWeek().weekName : '');
			else
				detailsText = "Freeplay";
			detailsPausedText = "Paused - " + detailsText;
			#end
			super.create();
			if (touchHitbox != null) add(touchHitbox);
			if (touchAuxButtons != null) add(touchAuxButtons);
			backend.DebugTrace.code('PS:CNE_POST_IN');
			cne.postCreate();
			backend.DebugTrace.code('PS:CNE_POST_OUT');
			if (backend.WidescreenUtil.isWide())
			{
				edgeMirrors = new backend.WidescreenUtil.FullscreenEdgeMirrors(camHUD, null, camOther, null, null, null);
				edgeMirrors.sync(this.members);
			}
			onSharedGameplayReady();
			return;
		}

		Conductor.mapBPMChanges(SONG);
		Conductor.bpm = SONG.bpm;

		#if DISCORD_ALLOWED
		// String that contains the mode defined here so it isn't necessary to call changePresence for each mode
		storyDifficultyText = Difficulty.getString();

		if (isStoryMode)
			detailsText = "Story Mode: " + WeekData.getCurrentWeek().weekName;
		else
			detailsText = "Freeplay";

		// String for when the game is paused
		detailsPausedText = "Paused - " + detailsText;
		#if (DISCORD_ALLOWED && MODS_ALLOWED)
		DiscordClient.loadModRPC();
		#end
		#end

		GameOverSubstate.resetVariables();
		songName = Paths.formatToSongPath(SONG.song);
		if(SONG.stage == null || SONG.stage.length < 1)
			SONG.stage = StageData.vanillaSongStage(Paths.formatToSongPath(Song.loadedSongName));

		curStage = SONG.stage;

		var stageData:StageFile = StageData.getStageFile(curStage);
		if (stageData != null && stageData.directory != null && stageData.directory.trim().length > 0)
			Paths.setCurrentLevel(stageData.directory.trim());
		defaultCamZoom = stageData.defaultZoom;
		vsliceStageBaseZoom = stageData.defaultZoom;
		vsliceZoomLastBase = defaultCamZoom;
		vsliceZoomHelper.val = defaultCamZoom;

		stageUI = "normal";
		if (stageData.stageUI != null && stageData.stageUI.trim().length > 0)
			stageUI = stageData.stageUI;
		else if (stageData.isPixelStage == true) //Backward compatibility
			stageUI = "pixel";

		BF_X = stageData.boyfriend[0];
		BF_Y = stageData.boyfriend[1];
		GF_X = stageData.girlfriend[0];
		GF_Y = stageData.girlfriend[1];
		DAD_X = stageData.opponent[0];
		DAD_Y = stageData.opponent[1];

		if(stageData.camera_speed != null)
			cameraSpeed = stageData.camera_speed;
		_initialCameraSpeed = cameraSpeed;

		boyfriendCameraOffset = stageData.camera_boyfriend;
		if(boyfriendCameraOffset == null) //Fucks sake should have done it since the start :rolling_eyes:
			boyfriendCameraOffset = [0, 0];

		opponentCameraOffset = stageData.camera_opponent;
		if(opponentCameraOffset == null)
			opponentCameraOffset = [0, 0];

		girlfriendCameraOffset = stageData.camera_girlfriend;
		if(girlfriendCameraOffset == null)
			girlfriendCameraOffset = [0, 0];

		boyfriendGroup = new FlxSpriteGroup(BF_X, BF_Y);
		dadGroup = new FlxSpriteGroup(DAD_X, DAD_Y);
		gfGroup = new FlxSpriteGroup(GF_X, GF_Y);

		var _modOverridesBuiltInStage = false;
		#if MODS_ALLOWED
		var _hasStageModOrOverlay:Bool = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			|| (backend.VSliceModCompat.activeVoiceTrackOverlayMod != null && backend.VSliceModCompat.activeVoiceTrackOverlayMod.length > 0);
		if (_hasStageModOrOverlay && !(curStage == 'sserafim' && songName == 'spaghetti'))
		{
			if (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeStageChars.exists(curStage))
			{
				_modOverridesBuiltInStage = true;
			}
			else
			{
				var stageRoots:Array<String> = [];
				if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
					stageRoots.push(Mods.onlineModCacheRoot);
				if (!Mods.onlineStrictCacheOnly)
					stageRoots.push(Paths.mods(Mods.currentModDirectory + '/'));
				function stageFileExists(rootDir:String, rel:String):Bool
				{
					if (FileSystem.exists(rootDir + rel)) return true;
					#if (sys && !windows)
					return Paths.resolveCaseInsensitiveInRoot(rootDir, rel) != null;
					#else
					return false;
					#end
				}
				for (stageRoot in stageRoots)
				{
					var hasModJson = Mods.isOnlineFileAllowed('stages/' + curStage + '.json') && stageFileExists(stageRoot, 'stages/' + curStage + '.json');
					var hasModScript = (Mods.isOnlineFileAllowed('stages/' + curStage + '.lua') && stageFileExists(stageRoot, 'stages/' + curStage + '.lua'))
						|| (Mods.isOnlineFileAllowed('stages/' + curStage + '.hx') && stageFileExists(stageRoot, 'stages/' + curStage + '.hx'));
					if (hasModJson && (hasModScript || (stageData.objects != null && stageData.objects.length > 0)))
					{
						_modOverridesBuiltInStage = true;
						break;
					}
				}
			}
		}
		#end

		_initialModOverridesStage = _modOverridesBuiltInStage;
		if (!_modOverridesBuiltInStage && !isNotesOnlyMode())
		{
			switch (curStage)
			{
				case 'stage', 'stageErect': new StageWeek1(); 			//Week 1
				case 'spooky', 'spookyErect': new Spooky();				//Week 2
				case 'philly', 'phillyErect': new Philly();				//Week 3
				case 'limo', 'limoErect': new Limo();					//Week 4
				case 'mall', 'mallErect': new Mall();					//Week 5 - Cocoa, Eggnog
				case 'mallEvil': new MallEvil();						//Week 5 - Winter Horrorland
				case 'school', 'schoolErect': new School();				//Week 6 - Senpai, Roses
				case 'schoolEvil', 'schoolEvilErect': new SchoolEvil();	//Week 6 - Thorns
				case 'tank', 'tankErect': new Tank();					//Week 7 - Ugh, Guns, Stress
				case 'phillyStreets', 'phillyStreetsErect': new PhillyStreets(); //Weekend 1 - Darnell, Lit Up, 2Hot
				case 'phillyBlazin': new PhillyBlazin();				//Weekend 1 - Blazin
				case 'sserafim': new Sserafim();						//LE SSERAFIM Collab - Spaghetti
			}
		}
		if(isPixelStage) introSoundsSuffix = '-pixel';

		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		luaDebugGroup = new FlxTypedGroup<psychlua.DebugLuaText>();
		luaDebugGroup.cameras = [camMobile];
		add(luaDebugGroup);
		#end

		_psMark('pre_chars');
		var hideVSliceGf:Bool = (isVSliceSession() && (backend.VSliceModCompat.activeHideGirlfriend || SONG.gfVersion == null || SONG.gfVersion.length < 1));
		if (!stageData.hide_girlfriend && !hideVSliceGf)
		{
			if(SONG.gfVersion == null || SONG.gfVersion.length < 1) SONG.gfVersion = 'gf'; //Fix for the Chart Editor
			var customGfSkin:Character = null;
			if (!isOnlineMatch() && !_isWatchingReplay && !isNotesOnlyMode() && backend.GfSkinManager.isVanillaGf(SONG.gfVersion)
				&& ClientPrefs.data.gfSkin != null && ClientPrefs.data.gfSkin.length > 0 && ClientPrefs.data.gfSkin != backend.GfSkinManager.DEFAULT_SKIN)
			{
				customGfSkin = backend.GfSkinManager.spawnGfSkin(ClientPrefs.data.gfSkin, 0, 0);
			}
			gf = (customGfSkin != null) ? customGfSkin : new Character(0, 0, SONG.gfVersion, false, isNotesOnlyMode());
			if (!isNotesOnlyMode())
			{
				startCharacterPos(gf);
				var gfStageProps = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.getStageCharProps(curStage, 'gf') : null;
				if (gfStageProps != null && gfStageProps.scroll != null && gfStageProps.scroll.length >= 2)
					gfGroup.scrollFactor.set(gfStageProps.scroll[0], gfStageProps.scroll[1]);
				else if (backend.VSliceModCompat.isActive() && (gfStageProps != null || (gf.isVSliceChar && backend.VSliceModCompat.getBuiltinVSliceStageChar(curStage, 'gf') != null)))
					gfGroup.scrollFactor.set(1, 1);
				else if (curStage == 'schoolErect')
					gfGroup.scrollFactor.set(1, 1);
				else
					gfGroup.scrollFactor.set(0.95, 0.95);
			}
			gfGroup.add(gf);
			if (!isNotesOnlyMode())
				finalizeVSliceCharacterPosition(gf, 2);
			if (!isNotesOnlyMode() && curStage != 'phillyStreets' && curStage != 'phillyStreetsErect' && curStage != 'phillyBlazin')
			{
				var gfIdLow:String = (gf.curCharacter != null) ? gf.curCharacter.toLowerCase() : '';
				if (gfIdLow == 'nene-pixel')
				{
					try
					{
						if (Paths.image('characters/abotPixel/aBotPixelBack') != null)
						{
							var pxScale:Float = Math.abs(gf.scale != null ? gf.scale.x : 6.0) / 6.0;
							if (Math.isNaN(pxScale) || pxScale <= 0) pxScale = 1.0;
							var gfVisX:Float = gf.isVSliceChar ? gf.x : (gf.x - gf.offset.x - (Math.abs(gf.scale != null ? gf.scale.x : 6.0) - 1.0) * gf.origin.x);
							var gfVisY:Float = gf.isVSliceChar ? gf.y : (gf.y - gf.offset.y - (Math.abs(gf.scale != null ? gf.scale.y : 6.0) - 1.0) * gf.origin.y);
							_autoABot = new states.stages.objects.ABotSpeaker(gfVisX + 36.0 * pxScale, gfVisY + 300.0 * pxScale, true);
							if (Math.abs(pxScale - 1.0) > 0.0001)
								_autoABot.scale.set(pxScale, pxScale);
							_autoABot.scrollFactor.set(gfGroup.scrollFactor.x, gfGroup.scrollFactor.y);
						}
					}
					catch (_:Dynamic) { _autoABot = null; }
				}
				else if (gfIdLow == 'nene' || gfIdLow == 'nene-christmas' || gfIdLow == 'nene-dark' || gfIdLow == 'nene-tankmen' || gfIdLow == 'otis-speaker')
				{
					try
					{
						if (Paths.image('abot/stereoBG') != null)
						{
							// standard stages place GF_Y for full-height GF+speaker (648px) whereas Psych nene's JSON has position [0, 200]
							if (!gf.isVSliceChar)
							{
								if (gf.vslicePositioned)
								{
									var sx:Float = Math.abs(gf.scale != null ? gf.scale.x : 1.0);
									var sy:Float = Math.abs(gf.scale != null ? gf.scale.y : 1.0);
									// base-game Psych Sparrow nene (461x476) sits atop A-Bot
									// anchor both nene and ABotSpeaker directly to V-Slice stage feet + scale
									gf.y -= 200.0 * sy;
									gf.originalPosition.set(gf.x, gf.y);
									gf.resetCameraFocusPoint();
									_autoABot = new states.stages.objects.ABotSpeaker(gf.x - 38.3 * sx, gf.y + 325.8 * sy);
									if (Math.abs(sx - 1.0) > 0.0001 || Math.abs(sy - 1.0) > 0.0001)
										_autoABot.scale.set(sx, sy);
								}
								else
								{
									gf.x += 39;
									gf.y -= 164;
									_autoABot = new states.stages.objects.ABotSpeaker(GF_X, GF_Y + 360);
								}
							}
							else
							{
								// anchor A-Bot directly to V-Slice GF (nene.hxc / otis-speaker.hxc formula mapped to ABotSpeaker's (65, -10) speaker origin)
								var gx:Float = (gf.vslicePositioned && gf.globalOffsets != null && gf.globalOffsets.length > 0) ? gf.globalOffsets[0]
									: ((gf.vslicePositioned && gf.positionArray != null && gf.positionArray.length > 0) ? gf.positionArray[0] : 0.0);
								var gy:Float = (gf.vslicePositioned && gf.globalOffsets != null && gf.globalOffsets.length > 1) ? gf.globalOffsets[1]
									: ((gf.vslicePositioned && gf.positionArray != null && gf.positionArray.length > 1) ? gf.positionArray[1] : 0.0);
								var sx:Float = Math.abs(gf.scale != null ? gf.scale.x : 1.0);
								var sy:Float = Math.abs(gf.scale != null ? gf.scale.y : 1.0);
								var abotX = gf.x - 95.0 * sx + gx * sx;
								var abotY = gf.y + 384.0 * sy + gy * sy;
								if (gfIdLow == 'nene-tankmen')
								{
									abotX = gf.x - 111.4 * sx;
									abotY = gf.y + 380.0 * sy;
								}
								else if (gfIdLow == 'otis-speaker')
								{
									abotX = gf.x + 170.0 * sx;
									abotY = gf.y + 455.0 * sy;
								}
								_autoABot = new states.stages.objects.ABotSpeaker(abotX + 65.0 * sx, abotY + 10.0 * sy);
								if (Math.abs(sx - 1.0) > 0.0001 || Math.abs(sy - 1.0) > 0.0001)
									_autoABot.scale.set(sx, sy);
							}
							if (gfIdLow.endsWith('-dark'))
								_autoABot.setDarkMode(true, gf);
							_autoABot.scrollFactor.set(gfGroup.scrollFactor.x, gfGroup.scrollFactor.y);
						}
					}
					catch (_:Dynamic) { _autoABot = null; }
				}
			}
			gfMap.set(gf.curCharacter, gf);
			_initialGfChar = gf.curCharacter;
			if (!isNotesOnlyMode() && backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeStageZIndices.exists(curStage))
			{
				var gfZCfg = backend.VSliceModCompat.activeStageZIndices.get(curStage);
				if (gfZCfg != null)
				{
					backend.VSliceModCompat.setZIndex(gf, gfZCfg.gf);
					if (_autoABot != null)
						backend.VSliceModCompat.setZIndex(_autoABot, gfZCfg.gf - 10);
				}
			}
		}

		var dadCharName:String = SONG.player2;
		var bfCharName:String = SONG.player1;
		var dadSkinId = '';
		var bfSkinId = '';
		var onlineBfSlot0Id = '';
		var onlineDadSlot0Id = '';
		_onlineBfSkinIconPath = null;
		_onlineDadSkinIconPath = null;
		_onlineBfSkinApplied = false;
		_onlineDadSkinApplied = false;
		if (isOnlineMatch())
		{
			for (row in online.OnlineManager.liveScores)
			{
				if (row != null && row.slotIndex == 0)
				{
					if (row.bfSide) onlineBfSlot0Id = row.id;
					else onlineDadSlot0Id = row.id;
				}
			}
			for (op in online.OnlineManager.getActivePlayers())
			{
				if (op != null && op.slotIndex == 0)
				{
					if (op.bfSide && onlineBfSlot0Id.length == 0) onlineBfSlot0Id = op.id;
					else if (!op.bfSide && onlineDadSlot0Id.length == 0) onlineDadSlot0Id = op.id;
				}
			}
		}
		if (isOnlineMatch() && !isNotesOnlyMode() && online.OnlineManager.matchAllowSkins)
		{
			var bestBfSlot = 9999;
			var bestDadSlot = 9999;
			var considerSkin = function(pid:String, bfSide:Bool, slotIdx:Int, rawSkin:String):Void
			{
				if (slotIdx < 0 || rawSkin == null) return;
				var sk = rawSkin.trim();
				if (sk.length == 0 || !online.OnlineManager.shouldDisplayPlayerSkin(pid)) return;
				if (bfSide)
				{
					if (slotIdx < bestBfSlot) { bestBfSlot = slotIdx; bfSkinId = sk; }
				}
				else
				{
					if (slotIdx < bestDadSlot) { bestDadSlot = slotIdx; dadSkinId = sk; }
				}
			};
			// Prefer authoritative matchStart liveScores snapshot, then merge active room.members
			for (row in online.OnlineManager.liveScores)
			{
				if (row != null) considerSkin(row.id, row.bfSide, row.slotIndex, row.skin);
			}
			for (op in online.OnlineManager.getActivePlayers())
			{
				if (op != null) considerSkin(op.id, op.bfSide, op.slotIndex, op.skin);
			}
			// only apply slot-0 skin to main BF/Dad (extra teammates slotIndex >= 1 spawn separately below)
			if (bestBfSlot > 0) bfSkinId = '';
			if (bestDadSlot > 0) dadSkinId = '';

			// Apply Local Co-op Player 2 custom skin on the opposing side when set
			if (isLocalCoopOppActive() && online.LocalCoopManager.p2Skin != null && online.LocalCoopManager.p2Skin.trim().length > 0)
			{
				var p2Sk = online.LocalCoopManager.p2Skin.trim();
				if (onlinePlaysAsBF())
				{
					if (dadSkinId.length == 0) dadSkinId = p2Sk;
				}
				else
				{
					if (bfSkinId.length == 0) bfSkinId = p2Sk;
				}
			}
		}
		else if (_isWatchingReplay && !isNotesOnlyMode() && !chartingMode && online.competitive.CompetitiveReplay.activeReplayData != null)
		{
			var rSkinRaw:Dynamic = online.competitive.CompetitiveReplay.activeReplayData.skin;
			var rSkin:String = (rSkinRaw != null) ? Std.string(rSkinRaw).trim() : '';
			if (rSkin.length > 0)
			{
				if (online.competitive.CompetitiveReplay.activeReplayData.opponent_mode == true)
					dadSkinId = rSkin;
				else
					bfSkinId = rSkin;
			}
		}
		else if (!isOnlineMatch() && !_isWatchingReplay && !isNotesOnlyMode() && !chartingMode && online.OnlineManager.getSkin().trim().length > 0)
		{
			bfSkinId = online.OnlineManager.getSkin().trim();
		}

		if (isOnlineMatch())
		{
			online.OnlineManager.lastMatchSongBfChar = (bfCharName != null) ? bfCharName : '';
			online.OnlineManager.lastMatchSongDadChar = (dadCharName != null) ? dadCharName : '';
		}

		var vsliceHideDad = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent;
		var vsliceHideBf = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideBoyfriend;

		dad = null;
		var _onlineDadSkinHint = '';
		if (!isNotesOnlyMode() && dadSkinId.length > 0 && !vsliceHideDad)
		{
			#if sys
			var spawnedDad = online.OnlineCharPreviewUtil.spawnSkinCharacter(dadSkinId, false, Mods.currentModDirectory);
			if (spawnedDad != null && spawnedDad.char != null)
			{
				dad = spawnedDad.char;
				_onlineDadSkinIconPath = spawnedDad.iconPath;
				_onlineDadSkinHint = (spawnedDad.rootDir != null && spawnedDad.rootDir.length > 0) ? spawnedDad.rootDir : spawnedDad.modFolder;
				_onlineDadSkinApplied = true;
			}
			#else
			if (onlineCharacterExists(dadSkinId))
			{
				dadCharName = dadSkinId;
				_onlineDadSkinApplied = true;
			}
			#end
		}
		if (dad == null)
			dad = new Character(0, 0, dadCharName, false, isNotesOnlyMode());
		if (!isNotesOnlyMode())
			startCharacterPos(dad, _onlineDadSkinApplied ? dadCharName.startsWith('gf') : true);
		dadGroup.add(dad);
		#if flxanimate
		if (!isNotesOnlyMode() && _onlineDadSkinApplied && curStage != 'sserafim')
		{
			var dadLip = states.stages.Sserafim.createStandaloneLipOverlay(dad, camGame, _onlineDadSkinHint);
			if (dadLip != null) dadGroup.add(dadLip);
		}
		#end
		if (!isNotesOnlyMode())
		{
			if (_onlineDadSkinApplied)
			{
				dad.enableOnlineMirrorOffsets();
				alignOnlineSkinAfterStart(dad, dadCharName, dadGroup, false, dadCharName.startsWith('gf'), true);
				dad.onlineSkinLocked = true;
				dad.onlineVirtualCharacter = dadCharName;
				_onlineLockedDadChar = dad;
			}
			else
			{
				finalizeVSliceCharacterPosition(dad, 1);
			}
			if (isOnlineMatch() && onlineDadSlot0Id.length > 0)
			{
				var dadDrag = online.OnlineManager.getLobbyCharOffset(onlineDadSlot0Id);
				if (dadDrag.ox != 0.0 || dadDrag.oy != 0.0)
				{
					dad.x += dadDrag.ox;
					dad.y += dadDrag.oy;
					if (dad.vslicePositioned) dad.originalPosition.set(dad.x, dad.y);
				}
			}
			if (_onlineLockedDadChar != null)
			{
				_onlineDadInitX = _onlineLockedDadChar.x;
				_onlineDadInitY = _onlineLockedDadChar.y;
				_onlineDadInitValid = true;
				_onlineDadVirtPos.set(_onlineLockedDadChar.onlineVirtualCharacter, {x: _onlineDadInitX, y: _onlineDadInitY});
			}
		}
		dadMap.set(dad.curCharacter, dad);
		_initialDadChar = dad.curCharacter;
		if (!isNotesOnlyMode() && backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeStageZIndices.exists(curStage))
		{
			var dadZCfg = backend.VSliceModCompat.activeStageZIndices.get(curStage);
			if (dadZCfg != null) backend.VSliceModCompat.setZIndex(dad, dadZCfg.dad);
		}
		if ((vsliceHideDad || isNotesOnlyMode()) && dad != null)
		{
			dad.visible = false;
			dad.active = false;
		}

		boyfriend = null;
		var _onlineBfSkinHint = '';
		if (!isNotesOnlyMode() && bfSkinId.length > 0 && !vsliceHideBf)
		{
			#if sys
			var spawnedBf = online.OnlineCharPreviewUtil.spawnSkinCharacter(bfSkinId, true, Mods.currentModDirectory);
			if (spawnedBf != null && spawnedBf.char != null)
			{
				boyfriend = spawnedBf.char;
				_onlineBfSkinIconPath = spawnedBf.iconPath;
				_onlineBfSkinHint = (spawnedBf.rootDir != null && spawnedBf.rootDir.length > 0) ? spawnedBf.rootDir : spawnedBf.modFolder;
				_onlineBfSkinApplied = true;
			}
			#else
			if (onlineCharacterExists(bfSkinId))
			{
				bfCharName = bfSkinId;
				_onlineBfSkinApplied = true;
			}
			#end
		}
		if (boyfriend == null)
			boyfriend = new Character(0, 0, bfCharName, true, isNotesOnlyMode());
		if (!isNotesOnlyMode())
			startCharacterPos(boyfriend);
		boyfriendGroup.add(boyfriend);
		#if flxanimate
		if (!isNotesOnlyMode() && _onlineBfSkinApplied && curStage != 'sserafim')
		{
			var bfLip = states.stages.Sserafim.createStandaloneLipOverlay(boyfriend, camGame, _onlineBfSkinHint);
			if (bfLip != null) boyfriendGroup.add(bfLip);
		}
		#end
		if (!isNotesOnlyMode())
		{
			if (_onlineBfSkinApplied)
			{
				boyfriend.enableOnlineMirrorOffsets();
				alignOnlineSkinAfterStart(boyfriend, bfCharName, boyfriendGroup, true, false, true);
				var lockBfSkin:Bool = !online.OnlineManager.getAllowCharSwap();
				boyfriend.onlineSkinLocked = lockBfSkin;
				boyfriend.onlineVirtualCharacter = bfCharName;
				if (lockBfSkin)
					_onlineLockedBfChar = boyfriend;
			}
			else
			{
				finalizeVSliceCharacterPosition(boyfriend, 0);
			}
			if (isOnlineMatch() && onlineBfSlot0Id.length > 0)
			{
				var bfDrag = online.OnlineManager.getLobbyCharOffset(onlineBfSlot0Id);
				if (bfDrag.ox != 0.0 || bfDrag.oy != 0.0)
				{
					boyfriend.x += bfDrag.ox;
					boyfriend.y += bfDrag.oy;
					if (boyfriend.vslicePositioned) boyfriend.originalPosition.set(boyfriend.x, boyfriend.y);
				}
			}
			if (_onlineLockedBfChar != null)
			{
				_onlineBfInitX = _onlineLockedBfChar.x;
				_onlineBfInitY = _onlineLockedBfChar.y;
				_onlineBfInitValid = true;
				_onlineBfVirtPos.set(_onlineLockedBfChar.onlineVirtualCharacter, {x: _onlineBfInitX, y: _onlineBfInitY});
			}
		}
		boyfriendMap.set(boyfriend.curCharacter, boyfriend);
		_initialBfChar = boyfriend.curCharacter;
		if (!isNotesOnlyMode() && backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeStageZIndices.exists(curStage))
		{
			var bfZCfg = backend.VSliceModCompat.activeStageZIndices.get(curStage);
			if (bfZCfg != null) backend.VSliceModCompat.setZIndex(boyfriend, bfZCfg.bf);
		}
		if ((vsliceHideBf || isNotesOnlyMode()) && boyfriend != null)
		{
			boyfriend.visible = false;
			boyfriend.active = false;
		}
		if (isNotesOnlyMode())
		{
			gfGroup.visible = false;
			dadGroup.visible = false;
			boyfriendGroup.visible = false;
		}

		if (isOnlineMatch() && !isNotesOnlyMode())
		{
			onlineExtraChars.clear();
			_onlineExtraCharCache.clear();
			_onlineExtraTrack.clear();
			_onlineExtraTrackCount = 0;
			var activeOpsForExtra = online.OnlineManager.getActivePlayers().copy();
			if (isLocalCoopSameTeam())
			{
				var myTeamBf:Bool = onlinePlaysAsBF();
				var nextSlot:Int = 1;
				for (existingOp in activeOpsForExtra)
					if (existingOp != null && existingOp.bfSide == myTeamBf && existingOp.slotIndex >= nextSlot)
						nextSlot = existingOp.slotIndex + 1;
				var esP2:Bool = (ClientPrefs.data != null && ClientPrefs.data.language != null && ClientPrefs.data.language.toLowerCase().startsWith('es'));
				activeOpsForExtra.push({
					id: online.LocalCoopManager.LOCAL_P2_ID,
					name: online.LocalCoopManager.getP2DisplayName(esP2),
					platform: 'local',
					isHost: false,
					isSpectator: false,
					bfSide: myTeamBf,
					slotIndex: nextSlot,
					skin: (online.LocalCoopManager.p2Skin != null) ? online.LocalCoopManager.p2Skin.trim() : '',
					pickingSkin: false,
					ping: 0,
					modState: 'ready',
					modPercent: 100,
					modMissingFiles: 0,
					modMissingBytes: 0,
					ready: true,
					score: 0,
					misses: 0,
					accuracy: 0.0
				});
			}
			for (op in activeOpsForExtra)
			{
				if (op.slotIndex < 1) continue;
				var extraChar:Character = null;
				var extraSkinApplied = false;
				var extraSkinHint = '';
				var extraOrigName:String = op.bfSide ? bfCharName : dadCharName;
				if (online.OnlineManager.matchAllowSkins && online.OnlineManager.shouldDisplayPlayerSkin(op.id) && op.skin != null && op.skin.trim().length > 0)
				{
					#if sys
					var spawnedExtra = online.OnlineCharPreviewUtil.spawnSkinCharacter(op.skin.trim(), op.bfSide, Mods.currentModDirectory);
					if (spawnedExtra != null && spawnedExtra.char != null)
					{
						extraChar = spawnedExtra.char;
						extraSkinHint = (spawnedExtra.rootDir != null && spawnedExtra.rootDir.length > 0) ? spawnedExtra.rootDir : spawnedExtra.modFolder;
						extraSkinApplied = true;
					}
					#end
				}
				if (extraChar == null)
				{
					try { extraChar = new Character(0, 0, extraOrigName, op.bfSide); }
					catch (_:Dynamic)
					{
						try { extraChar = new Character(0, 0, op.bfSide ? SONG.player1 : SONG.player2, op.bfSide); } catch (_:Dynamic) {}
					}
				}
				if (extraChar == null) continue;
				startCharacterPos(extraChar, !op.bfSide && extraOrigName.startsWith('gf'));
				var mainRef:Character = op.bfSide ? boyfriend : dad;
				var mainW = 300.0;
				var exW = 280.0;
				#if sys
				try
				{
					if (mainRef != null)
					{
						var mb = online.OnlineCharPreviewUtil.measureVisualBounds(mainRef);
						if (mb != null && mb.width > 40.0) mainW = mb.width;
					}
					var eb = online.OnlineCharPreviewUtil.measureVisualBounds(extraChar);
					if (eb != null && eb.width > 40.0) exW = eb.width;
				}
				catch (_:Dynamic) {}
				#end
				var camZ = Math.max(0.45, Math.min(2.6, defaultCamZoom));
				var stepX = Math.max(72.0, Math.min(390.0, 170.0 / camZ));
				var shiftX:Float = op.slotIndex * stepX;
				var shiftY:Float = 0.0;
				var extraDrag = online.OnlineManager.getLobbyCharOffset(op.id);
				if (op.bfSide)
				{
					boyfriendGroup.add(extraChar);
					if (extraSkinApplied)
					{
						extraChar.enableOnlineMirrorOffsets();
						alignOnlineSkinAfterStart(extraChar, extraOrigName, boyfriendGroup, true, false);
						extraChar.onlineSkinLocked = (op.id == online.OnlineManager.myId) ? !online.OnlineManager.getAllowCharSwap() : true;
					}
					else
						finalizeVSliceCharacterPosition(extraChar, 0);
					extraChar.x += shiftX + extraDrag.ox;
					extraChar.y += shiftY + extraDrag.oy;
					#if flxanimate
					if (extraSkinApplied)
					{
						var exLip = states.stages.Sserafim.createStandaloneLipOverlay(extraChar, camGame, extraSkinHint);
						if (exLip != null) boyfriendGroup.add(exLip);
					}
					#end
				}
				else
				{
					dadGroup.add(extraChar);
					if (extraSkinApplied)
					{
						extraChar.enableOnlineMirrorOffsets();
						alignOnlineSkinAfterStart(extraChar, extraOrigName, dadGroup, false, extraOrigName.startsWith('gf'));
						extraChar.onlineSkinLocked = (op.id == online.OnlineManager.myId) ? !online.OnlineManager.getAllowCharSwap() : true;
					}
					else
						finalizeVSliceCharacterPosition(extraChar, 1);
					extraChar.x -= shiftX;
					extraChar.x += extraDrag.ox;
					extraChar.y += shiftY + extraDrag.oy;
					#if flxanimate
					if (extraSkinApplied)
					{
						var exLip = states.stages.Sserafim.createStandaloneLipOverlay(extraChar, camGame, extraSkinHint);
						if (exLip != null) dadGroup.add(exLip);
					}
					#end
				}
				if (extraChar.vslicePositioned) extraChar.originalPosition.set(extraChar.x, extraChar.y);
				// only keep isPlayer=true for the local player's own sprite so remote BF teammates auto-idle
				if (op.id != online.OnlineManager.myId) extraChar.isPlayer = false;
				onlineExtraChars.set(op.id, extraChar);
				if (!extraChar.onlineSkinLocked && extraChar.curCharacter != null && extraChar.curCharacter.length > 0)
				{
					var pCache = new Map<String, Character>();
					pCache.set(extraChar.curCharacter, extraChar);
					_onlineExtraCharCache.set(op.id, pCache);
				}
				var initMainCharName:String = (mainRef != null)
					? ((mainRef.onlineSkinLocked && mainRef.onlineVirtualCharacter != null && mainRef.onlineVirtualCharacter.length > 0) ? mainRef.onlineVirtualCharacter : mainRef.curCharacter)
					: extraOrigName;
				var trackGrp:FlxSpriteGroup = op.bfSide ? boyfriendGroup : dadGroup;
				_onlineExtraTrack.set(op.id, {
					bfSide: op.bfSide,
					signedShiftX: op.bfSide ? (shiftX + extraDrag.ox) : (-shiftX + extraDrag.ox),
					shiftY: shiftY,
					dragY: extraDrag.oy,
					lastRef: mainRef,
					lastRefX: mainRef != null ? mainRef.x : 0.0,
					lastRefY: mainRef != null ? mainRef.y : 0.0,
					lastGroupX: trackGrp != null ? trackGrp.x : 0.0,
					lastGroupY: trackGrp != null ? trackGrp.y : 0.0,
					lastCharName: initMainCharName != null ? initMainCharName : '',
					lastRefColor: mainRef != null ? mainRef.color : 0xFFFFFFFF,
					lastRefShader: null,
					mirroredShader: null
				});
				_onlineExtraTrackCount++;
			}
		}
		
		if(!isNotesOnlyMode() && stageData.objects != null && stageData.objects.length > 0)
		{
			var list:Map<String, FlxSprite> = StageData.addObjectsToState(stageData.objects, !stageData.hide_girlfriend ? gfGroup : null, dadGroup, boyfriendGroup, this);
			var propZMap = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.activeStagePropZIndices.get(curStage) : null;
			for (key => spr in list)
			{
				if(!StageData.reservedNames.contains(key))
				{
					variables.set(key, spr);
					if (spr != null)
					{
						_stageJsonVarSnapshots.set(key, {
							x: spr.x,
							y: spr.y,
							alpha: spr.alpha,
							visible: spr.visible,
							angle: spr.angle,
							scaleX: spr.scale.x,
							scaleY: spr.scale.y,
							color: spr.color,
							shader: spr.shader
						});
					}
					if (propZMap != null && propZMap.exists(key) && spr != null)
						backend.VSliceModCompat.setZIndex(spr, propZMap.get(key));
				}
			}
			if (_autoABot != null && !members.contains(_autoABot))
			{
				var gfIdx:Int = (gfGroup != null) ? members.indexOf(gfGroup) : -1;
				if (gfIdx >= 0) insert(gfIdx, _autoABot);
				else add(_autoABot);
			}
		}
		else
		{
			if (_autoABot != null)
				add(_autoABot);
			add(gfGroup);
			add(dadGroup);
			add(boyfriendGroup);
		}
		
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		// "SCRIPTS FOLDER" SCRIPTS
		var loadedGlobalLua:Map<String, Bool> = new Map();
		var loadedGlobalHx:Map<String, Bool> = new Map();
		var rootScriptsNorm = Paths.mods('scripts/').replace('\\', '/').toLowerCase();
		while (rootScriptsNorm.endsWith('/')) rootScriptsNorm = rootScriptsNorm.substr(0, rootScriptsNorm.length - 1);
		var globalScriptRoots:Array<String> = [];
		if (isVSliceSession() || cne != null)
		{
			for (gmod in Mods.getGlobalMods())
			{
				if (gmod == Mods.currentModDirectory) continue;
				var gp = Paths.mods(gmod + '/scripts').replace('\\', '/').toLowerCase();
				while (gp.endsWith('/')) gp = gp.substr(0, gp.length - 1);
				globalScriptRoots.push(gp);
			}
		}
		_psMark('chars_only_done');
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'scripts/'))
		{
			var fNorm = folder.replace('\\', '/').toLowerCase();
			while (fNorm.endsWith('/')) fNorm = fNorm.substr(0, fNorm.length - 1);
			if (isOnlineMatch() && online.OnlineManager.matchFairPlayLock && fNorm == rootScriptsNorm) continue;
			if (globalScriptRoots.contains(fNorm)) continue;
			for (file in Mods.readSortedDirectory(folder))
			{
				var lowFile = file.toLowerCase();
				if (!Mods.isOnlineFileAllowed('scripts/' + file))
					continue;
				if (lowFile == 'shop.lua' && songName != 'shop')
					continue;
				#if LUA_ALLOWED
				if(lowFile.endsWith('.lua') && !loadedGlobalLua.exists(lowFile))
				{
					loadedGlobalLua.set(lowFile, true);
					if (!isBlockedCustomPauseScript(folder + file) && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(folder + file)))
						new FunkinLua(folder + file);
				}
				#end

				#if HSCRIPT_ALLOWED
				if((lowFile.endsWith('.hx') || (isVSliceSession() && lowFile.endsWith('.hxc'))) && !loadedGlobalHx.exists(lowFile))
				{
					loadedGlobalHx.set(lowFile, true);
					if (lowFile.endsWith('.hxc') && backend.VSliceModCompat.isNonPlayStateHxcClass(folder + file))
						continue;
					if (!isBlockedCustomPauseScript(folder + file) && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(folder + file)))
						initHScript(folder + file);
				}
				#end
			}
		}
		#end
			
		var camPos:FlxPoint = FlxPoint.get(girlfriendCameraOffset[0], girlfriendCameraOffset[1]);
		if(gf != null)
		{
			if (gf.vslicePositioned && gf.cameraFocusPoint != null)
			{
				camPos.set(gf.cameraFocusPoint.x, gf.cameraFocusPoint.y);
			}
			else
			{
				var gfMid:FlxPoint = (gf.isAnimateAtlas || gf.isVSliceChar) ? gf.getMidpoint() : gf.getGraphicMidpoint();
				camPos.x += gfMid.x + gf.cameraPosition[0];
				camPos.y += gfMid.y + gf.cameraPosition[1];
				if (gf.isAnimateAtlas || gf.isVSliceChar) gfMid.put();
			}
		}

		if(dad.curCharacter.startsWith('gf')) {
			var dadHandledByVSlice:Bool = backend.VSliceModCompat.isActive()
				&& (dad.isVSliceChar || backend.VSliceModCompat.getStageCharProps(curStage, 'gf') != null);
			if (!dadHandledByVSlice)
				dad.setPosition(GF_X, GF_Y);
			if(gf != null)
				gf.visible = false;
		}
		
		// pre-construct healthBar before stage scripts run so V-Slice buildStage can call healthBar.createFilledBar(...)
		var preHudWidth:Int = getHudWidth();
		healthBar = new Bar(0, FlxG.height * (!isEffectiveDownScroll() ? 0.89 : 0.11), 'healthBar', function() return health, 0, 2);
		healthBar.x = (preHudWidth - healthBar.width) * 0.5;
		healthBar.leftToRight = false;
		healthBar.scrollFactor.set();
		healthBar.visible = !isHudHidden();
		healthBar.alpha = ClientPrefs.data.healthBarAlpha;
		reloadHealthBarColors();

		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		#if HSCRIPT_ALLOWED
		var vsliceLoadedHelpers:Array<{name:String, inst:psychlua.HScript}> = [];
		var vsliceHelperMap:Map<String, psychlua.HScript> = new Map();
		inline function isVSliceAutoListenerBase(cls:String):Bool
		{
			return cls == 'Module' || cls == 'ScriptedModule'
				|| cls == 'NoteKind' || cls == 'ScriptedNoteKind';
		}
		inline function isVSliceSongEventBase(cls:String):Bool
		{
			return cls == 'SongEvent' || cls == 'ScriptedSongEvent';
		}
		inline function activateVSliceHelperAncestors(child:psychlua.HScript)
		{
			if (child == null) return;
			var curExt:String = child.vsliceExtendsClass;
			var hops = 0;
			while (curExt != null && curExt.length > 0 && hops++ < 12)
			{
				var anc:psychlua.HScript = vsliceHelperMap.get(curExt);
				if (anc == null) break;
				anc.isPassiveHelperClass = false;
				curExt = anc.vsliceExtendsClass;
			}
		}
		if (isVSliceSession())
		{
			backend.VSliceModCompat.resetSongStoryState();
			// load V-Slice helper/global modules first so stage & song constructors/buildStage can call them immediately
			var helpers:Array<String> = backend.VSliceModCompat.getVSliceHelperScripts();
			var _vsOkNames:Array<String> = [];
			var _vsFailNames:Array<String> = [];
			var expandedHelpers:Array<String> = [];
			for (rawHelper in helpers)
			{
				for (eh in backend.VSliceModCompat.expandVSliceHelperScript(rawHelper))
					expandedHelpers.push(eh);
			}
			for (hScript in expandedHelpers)
			{
				if (isNotesOnlyMode() && !isNotesOnlyAllowedScript(hScript))
					continue;
				var hHashIdx:Int = hScript.indexOf('#class_');
				var className:String = (hHashIdx >= 0) ? hScript.substr(hHashIdx + 7) : haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(hScript));
				var normHScript:String = hScript.replace('\\', '/');
				var prevLen:Int = hscriptArray.length;
				initHScript(hScript);
				var isNewHelper:Bool = (hscriptArray.length > prevLen);
				var scriptInst:psychlua.HScript = isNewHelper ? hscriptArray[hscriptArray.length - 1] : null;
				if (scriptInst == null)
				{
					for (existing in hscriptArray)
					{
						if (existing != null && existing.filePath != null && existing.filePath.replace('\\', '/') == normHScript)
						{
							scriptInst = existing;
							break;
						}
					}
				}
				if (scriptInst != null)
				{
					_vsOkNames.push(className);
					// Default newly loaded helpers to passive until inheritance resolution proves they extend
					// Module/SongEvent/NoteKind (directly or transitively) or are a base class of active scripts.
					if (isNewHelper)
						scriptInst.isPassiveHelperClass = true;
					vsliceLoadedHelpers.push({name: className, inst: scriptInst});
					vsliceHelperMap.set(className, scriptInst);
					if (className != 'QtOptionsCategory')
					{
						variables.set(className, scriptInst);
						setOnHScript(className, scriptInst);
					}
					if (scriptInst.declaredClassName != null && scriptInst.declaredClassName.length > 0 && scriptInst.declaredClassName != className)
					{
						vsliceLoadedHelpers.push({name: scriptInst.declaredClassName, inst: scriptInst});
						vsliceHelperMap.set(scriptInst.declaredClassName, scriptInst);
						if (scriptInst.declaredClassName != 'QtOptionsCategory')
						{
							variables.set(scriptInst.declaredClassName, scriptInst);
							setOnHScript(scriptInst.declaredClassName, scriptInst);
						}
					}
				}
				else
				{
					_vsFailNames.push(className);
				}
			}
			backend.DebugTrace.code('VS:HELPERS', 'ok=' + _vsOkNames.length + ' fail=' + _vsFailNames.length + (_vsFailNames.length > 0 ? ' failed=[' + _vsFailNames.join(',') + ']' : '') + ' loaded=[' + _vsOkNames.join(',') + ']');
			// Match official V-Slice SongEventRegistry.resetEvents(): only SongEvent handlers whose
			// event ID appears in the current chart receive lifecycle callbacks (onUpdate/onStepHit/etc.).
			// Unmatched SongEvent scripts stay passive, though handleVSliceCustomEvent can still invoke handleEvent().
			var activeSongEventKinds:Map<String, Bool> = new Map();
			if (backend.VSliceModCompat.activeChartEvents != null)
			{
				for (ev in backend.VSliceModCompat.activeChartEvents)
				{
					if (ev != null && ev.eventKind != null)
					{
						var kind:String = Std.string(ev.eventKind);
						if (kind.length > 0) activeSongEventKinds.set(kind, true);
					}
				}
			}
			if (SONG != null && SONG.events != null)
			{
				for (evEntry in SONG.events)
				{
					if (evEntry == null || !Std.isOfType(evEntry, Array)) continue;
					var evArr:Array<Dynamic> = cast evEntry;
					if (evArr.length < 2 || !Std.isOfType(evArr[1], Array)) continue;
					for (subEntry in (cast evArr[1] : Array<Dynamic>))
					{
						if (subEntry == null || !Std.isOfType(subEntry, Array)) continue;
						var subArr:Array<Dynamic> = cast subEntry;
						if (subArr.length < 1 || subArr[0] == null) continue;
						var outerKind:String = Std.string(subArr[0]);
						if (outerKind == 'VSliceCustomEvent')
						{
							if (subArr.length >= 2 && subArr[1] != null)
							{
								var innerKind:String = Std.string(subArr[1]);
								if (innerKind.length > 0) activeSongEventKinds.set(innerKind, true);
							}
						}
						else if (outerKind.length > 0)
						{
							activeSongEventKinds.set(outerKind, true);
						}
					}
				}
			}
			// Activate any helper that directly or transitively extends Module / NoteKind
			// (e.g. CustomModModule extends BaseModModule extends Module), extends SongEvent for an
			// event present in this chart, or matches the active song ID.
			var activeSongSlugForHelpers:String = (SONG != null && SONG.song != null) ? backend.VSliceModCompat.getActiveSongId(SONG.song) : null;
			for (vh in vsliceLoadedHelpers)
			{
				var hs:psychlua.HScript = vh.inst;
				if (hs == null || !hs.isPassiveHelperClass) continue;
				if (activeSongSlugForHelpers != null && activeSongSlugForHelpers.length > 0 && hs.scriptedIds != null && hs.scriptedIds.contains(activeSongSlugForHelpers))
				{
					hs.isPassiveHelperClass = false;
					continue;
				}
				var curExt:String = hs.vsliceExtendsClass;
				var hops = 0;
				while (curExt != null && curExt.length > 0 && hops++ < 12)
				{
					if (isVSliceAutoListenerBase(curExt))
					{
						hs.isPassiveHelperClass = false;
						break;
					}
					if (isVSliceSongEventBase(curExt))
					{
						if (hs.scriptedIds != null)
						{
							for (sid in hs.scriptedIds)
							{
								if (sid != null && activeSongEventKinds.exists(sid))
								{
									hs.isPassiveHelperClass = false;
									activateVSliceHelperAncestors(hs);
									break;
								}
							}
						}
						break;
					}
					var parentHs:psychlua.HScript = vsliceHelperMap.get(curExt);
					if (parentHs == null) break;
					curExt = parentHs.vsliceExtendsClass;
				}
			}
		}
		#end

		// STAGE SCRIPTS
		_psMark('chars_done');
		var modOverridesStage:Bool = #if MODS_ALLOWED (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && (
			FileSystem.exists(Paths.mods('${Mods.currentModDirectory}/stages/$curStage.lua'))
			|| FileSystem.exists(Paths.mods('${Mods.currentModDirectory}/stages/$curStage.hx'))
			|| FileSystem.exists(Paths.mods('${Mods.currentModDirectory}/stages/$curStage.hxc'))
			|| FileSystem.exists(Paths.mods('${Mods.currentModDirectory}/stages/$curStage.json'))
		)) #else false #end;
		_initialModOverridesStage = modOverridesStage;
		var skipBuiltInStageScripts = isNotesOnlyMode() || (!modOverridesStage && curStage == 'sserafim' && songName == 'spaghetti');
		if (!skipBuiltInStageScripts)
		{
			#if LUA_ALLOWED startLuasNamed('stages/' + curStage + '.lua'); #end
			#if HSCRIPT_ALLOWED
			startHScriptsNamed('stages/' + curStage + '.hx');
			if (isVSliceSession() && (!isBuiltInStage(curStage) || modOverridesStage))
			{
				var vsScript:String = backend.VSliceModCompat.getVSliceStageScript(curStage);
				if (vsScript != null)
				{
					var normVsStage = vsScript.replace('\\', '/');
					var prevStageLen:Int = hscriptArray.length;
					initHScript(vsScript);
					var stageHs:psychlua.HScript = null;
					if (hscriptArray.length > prevStageLen)
					{
						stageHs = hscriptArray[hscriptArray.length - 1];
					}
					else
					{
						// stage script may have been preloaded as a passive helper under source/
						for (existing in hscriptArray)
						{
							if (existing != null && existing.filePath != null && existing.filePath.replace('\\', '/') == normVsStage)
							{
								existing.isPassiveHelperClass = false;
								stageHs = existing;
								break;
							}
						}
					}
					if (stageHs != null)
					{
						activateVSliceHelperAncestors(stageHs);
						if (stageHs.exists('addCharacter'))
						{
							if (boyfriend != null) stageHs.call('addCharacter', [boyfriend, 0]);
							if (dad != null) stageHs.call('addCharacter', [dad, 1]);
							if (gf != null) stageHs.call('addCharacter', [gf, 2]);
							if (dad != null && isDadCameraUnavailable() && boyfriend != null)
							{
								var bfFocus:FlxPoint = resolveVSliceCharFocus(0);
								camPos.set(bfFocus.x, bfFocus.y);
								bfFocus.put();
							}
						}
					}
				}
			}
			#end
		}

		#if HSCRIPT_ALLOWED
		if (isVSliceSession())
		{
			var vsSongScript:String = backend.VSliceModCompat.getVSliceSongScript(SONG.song);
			if (vsSongScript != null && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(vsSongScript)))
			{
				var prevSongLen:Int = hscriptArray.length;
				initHScript(vsSongScript);
				if (hscriptArray.length > prevSongLen)
					activateVSliceHelperAncestors(hscriptArray[hscriptArray.length - 1]);
			}
		}
		#end

		// CHARACTER SCRIPTS
		if (!isNotesOnlyMode())
		{
			#if HSCRIPT_ALLOWED
			var prevCharScriptLen:Int = hscriptArray.length;
			#end
			if(gf != null) startCharacterScripts(gf.curCharacter);
			startCharacterScripts(dad.curCharacter);
			if (_onlineLockedDadChar != null && _onlineLockedDadChar.onlineVirtualCharacter != null
				&& _onlineLockedDadChar.onlineVirtualCharacter.length > 0
				&& _onlineLockedDadChar.onlineVirtualCharacter != dad.curCharacter)
				startCharacterScripts(_onlineLockedDadChar.onlineVirtualCharacter);
			startCharacterScripts(boyfriend.curCharacter);
			if (_onlineLockedBfChar != null && _onlineLockedBfChar.onlineVirtualCharacter != null
				&& _onlineLockedBfChar.onlineVirtualCharacter.length > 0
				&& _onlineLockedBfChar.onlineVirtualCharacter != boyfriend.curCharacter)
				startCharacterScripts(_onlineLockedBfChar.onlineVirtualCharacter);
			#if HSCRIPT_ALLOWED
			for (ci in prevCharScriptLen...hscriptArray.length)
				activateVSliceHelperAncestors(hscriptArray[ci]);
			for (vh in vsliceLoadedHelpers)
				setOnHScript(vh.name, vh.inst);
			// re-sync initial pose after character scripts' onCreate mounts child sprites
			for (ch in [gf, dad, boyfriend])
			{
				if (ch != null && ch.vsliceScript != null && ch.vsliceScript.exists('playAnimation'))
				{
					var curA:String = ch.getAnimationName();
					if (curA != null && curA.length > 0 && ch.hasAnimation(curA))
						ch.playAnim(curA, true);
				}
			}
			#end
		}
		#end

		if (!isNotesOnlyMode())
			backend.VSliceModCompat.applyStageZOrder(this);

		uiGroup = new FlxSpriteGroup();
		comboGroup = new FlxSpriteGroup();
		noteGroup = new FlxTypedGroup<FlxBasic>();
		add(comboGroup);
		add(uiGroup);
		add(noteGroup);

		Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
		var hudWidth:Int = getHudWidth();
		var showTime = (!isNotesOnlyMode() && ClientPrefs.data.timeBarType != 'Disabled' && !ClientPrefs.data.vsliceHud);
		timeTxt = new FlxText(STRUM_X + (hudWidth / 2) - 248, 19, 400, "", 32);
		timeTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		timeTxt.scrollFactor.set();
		timeTxt.alpha = 0;
		timeTxt.borderSize = 2;
		timeTxt.visible = updateTime = showTime;
		if(isEffectiveDownScroll()) timeTxt.y = FlxG.height - 44;
		if(isVSliceMobile()) timeTxt.y = FlxG.height - 30;
		if(ClientPrefs.data.timeBarType == 'Song Name') timeTxt.text = SONG.song;

		timeBar = new Bar(0, timeTxt.y + (timeTxt.height / 4), 'timeBar', function() return songPercent, 0, 1);
		timeBar.scrollFactor.set();
		timeBar.x = (hudWidth - timeBar.width) * 0.5;
		timeBar.alpha = 0;
		timeBar.visible = showTime;
		uiGroup.add(timeBar);
		uiGroup.add(timeTxt);

		if (!isNotesOnlyMode())
		{
			laneUnderlay = new backend.LaneUnderlay();
			laneUnderlay.setCameras([camHUD]);
			noteGroup.add(laneUnderlay);
		}
		noteGroup.add(strumLineNotes);

		if(ClientPrefs.data.timeBarType == 'Song Name')
		{
			timeTxt.size = 24;
			timeTxt.y += 3;
		}

		_psMark('stage_scripts_done');
		generateSong();
		#if (cpp && android)
		cpp.vm.Gc.run(true);
		backend.Native.trimProcessMemory();
		#end
		_psMark('gen_song_done');

		// Initialize competitive replay recorder (re-simulated server-side against canonical chart JSON)
		online.competitive.CompetitiveReplay.activeRecorder = null;
		online.competitive.CompetitiveClient.pendingPopup = null;
		if (_isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
		{
			var repOwner = Std.string(online.competitive.CompetitiveReplay.activeReplayData.player != null ? online.competitive.CompetitiveReplay.activeReplayData.player : 'Player');
			var rbW:Int = 290;
			var rbCamW:Float = (camOther != null && camOther.width > 0) ? camOther.width : FlxG.width;
			var rbGfx = online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, rbW, 30, 15, 0xB8090D18, 0x8860A5FA, 1.1, 0.18);
			_replayBadgeBG = new FlxSprite((rbCamW - rbW) * 0.5, 14);
			_replayBadgeBG.loadGraphic(rbGfx);
			_replayBadgeBG.antialiasing = true;
			_replayBadgeBG.scrollFactor.set();
			_replayBadgeBG.cameras = [camOther];
			add(_replayBadgeBG);
			_replayBadgeTxt = new FlxText(_replayBadgeBG.x, 21, rbW, 'REPLAY · $repOwner · ${Math.round(playbackRate * 100) / 100}x', 12);
			_replayBadgeTxt.setFormat(Paths.font('vcr.ttf'), 12, 0xFFF8FAFC, CENTER);
			_replayBadgeTxt.scrollFactor.set();
			_replayBadgeTxt.cameras = [camOther];
			add(_replayBadgeTxt);
		}
		else if (!chartingMode && SONG != null && (!isOnlineMatch() || (!isNotesOnlyMode() && online.OnlineManager.matchOverchart <= 0 && (online.OnlineManager.room == null || online.OnlineManager.room.overchart == null || online.OnlineManager.room.overchart <= 0))))
		{
			try
			{
				var compInstPath = '';
				#if sys
				var sSlug = Paths.formatToSongPath(SONG.song);
				var cModDir = Mods.currentModDirectory != null ? Mods.currentModDirectory : '';
				if (cModDir.length > 0)
				{
					if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
					{
						var cacheInst = Mods.onlineModCacheRoot + 'songs/' + sSlug + '/Inst.ogg';
						if (sys.FileSystem.exists(cacheInst)) compInstPath = cacheInst;
					}
					if (compInstPath.length == 0 && !Mods.onlineStrictCacheOnly)
					{
						var candInst = mobile.StorageUtil.getModsDirectory() + cModDir + '/songs/' + sSlug + '/Inst.ogg';
						if (sys.FileSystem.exists(candInst)) compInstPath = candInst;
					}
				}
				#end
				var compLenMs = Std.int(Math.max(songLength, computeChartDurationMs()));
				var compOnline = isOnlineMatch();
				var compOppMode = compOnline ? !onlinePlaysAsBF() : (ClientPrefs.getGameplaySetting('opponentplay') == true);
				var compMirrorUrl = compOnline ? online.OnlineManager.currentMatchMirrorUrl : '';
				online.competitive.CompetitiveReplay.activeRecorder = new online.competitive.CompetitiveReplay.CompetitiveRecorder(
					SONG,
					SONG.song,
					Difficulty.getString(),
					Mods.currentModDirectory != null ? Mods.currentModDirectory : '',
					getStrumKeyCount(),
					compOppMode,
					compInstPath,
					compLenMs,
					prePortCanonical,
					prePortChartHash,
					compOnline,
					compMirrorUrl
				);
				if (!compOnline && online.competitive.CompetitiveClient.areCommentsEnabled() && online.competitive.CompetitiveReplay.activeRecorder.chartHash.length > 0)
				{
					var nico = new online.competitive.NicommentsView(online.competitive.CompetitiveReplay.activeRecorder.chartHash);
					nico.cameras = [camHUD];
					add(nico);
				}
			}
			catch (_:Dynamic) {}
		}

		noteGroup.add(grpNoteSplashes);

		camFollow = new FlxObject();
		camFollow.setPosition(camPos.x, camPos.y);
		camPos.put();

		var hadPrevCamFollow:Bool = (prevCamFollow != null);
		if (prevCamFollow != null)
		{
			camFollow = prevCamFollow;
			prevCamFollow = null;
		}
		add(camFollow);

		FlxG.camera.follow(camFollow, LOCKON, 0);
		FlxG.camera.zoom = defaultCamZoom;

		FlxG.worldBounds.set(0, 0, FlxG.width, FlxG.height);
		// Preserve Psych Engine 1.0.4 initial camera parity when hide_girlfriend=true defines a custom camera_girlfriend (e.g. tomato-town);
		// only pre-snap to moveCameraSection for sserafim, V-Slice stages, or stages leaving camera_girlfriend at [0, 0]
		var snapInitialToSection:Bool = (gf == null && !hadPrevCamFollow
			&& (curStage == 'sserafim' || backend.VSliceModCompat.isActive()
				|| (girlfriendCameraOffset[0] == 0 && girlfriendCameraOffset[1] == 0)));
		if (snapInitialToSection)
		{
			moveCameraSection();
			FlxG.camera.snapToTarget();
		}
		else
		{
			FlxG.camera.snapToTarget();
			moveCameraSection();
		}

		if (healthBar == null)
		{
			healthBar = new Bar(0, FlxG.height * (!isEffectiveDownScroll() ? 0.89 : 0.11), 'healthBar', function() return health, 0, 2);
			healthBar.x = (hudWidth - healthBar.width) * 0.5;
			healthBar.leftToRight = false;
			healthBar.scrollFactor.set();
			healthBar.visible = !isHudHidden();
			healthBar.alpha = ClientPrefs.data.healthBarAlpha;
		}
		if (!healthBar.customColorsApplied)
			reloadHealthBarColors();
		uiGroup.add(healthBar);

		iconP1 = new HealthIcon(boyfriend.healthIcon, true);
		if (_onlineBfSkinIconPath != null && _onlineBfSkinIconPath.length > 0)
			iconP1.changeIcon(boyfriend.healthIcon, true, 'disk::' + _onlineBfSkinIconPath);
		iconP1.onlineIconLocked = (_onlineLockedBfChar != null);
		iconP1.y = healthBar.y - 75;
		iconP1.visible = !isHudHidden() && !vsliceHideBf;
		iconP1.alpha = ClientPrefs.data.healthBarAlpha;
		uiGroup.add(iconP1);

		iconP2 = new HealthIcon(dad.healthIcon, false);
		if (_onlineDadSkinIconPath != null && _onlineDadSkinIconPath.length > 0)
			iconP2.changeIcon(dad.healthIcon, true, 'disk::' + _onlineDadSkinIconPath);
		iconP2.onlineIconLocked = (_onlineLockedDadChar != null);
		iconP2.y = healthBar.y - 75;
		iconP2.visible = !isHudHidden() && !vsliceHideDad;
		iconP2.alpha = ClientPrefs.data.healthBarAlpha;
		uiGroup.add(iconP2);

		scoreTxt = new FlxText(0, healthBar.y + (ClientPrefs.data.vsliceHud ? 32 : 40), hudWidth, "", ClientPrefs.data.vsliceHud ? 18 : 20);
		scoreTxt.setFormat(Paths.font("vcr.ttf"), ClientPrefs.data.vsliceHud ? 18 : 20, FlxColor.WHITE, ClientPrefs.data.vsliceHud ? RIGHT : CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		if (ClientPrefs.data.vsliceHud)
		{
			scoreTxt.fieldWidth = 300;
			scoreTxt.x = healthBar.x + healthBar.width - 300 - 16;
		}
		scoreTxt.scrollFactor.set();
		scoreTxt.borderSize = 1.25;
		scoreTxt.visible = !isHudHidden();
		uiGroup.add(scoreTxt);

		botplayTxt = new FlxText(400, healthBar.y - 90, hudWidth - 800, Language.getPhrase("Botplay").toUpperCase(), 32);
		botplayTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		botplayTxt.scrollFactor.set();
		botplayTxt.borderSize = 1.25;
		botplayTxt.visible = cpuControlled && !isNotesOnlyMode();
		uiGroup.add(botplayTxt);
		if (isNotesOnlyMode())
		{
			uiGroup.visible = false;
			comboGroup.visible = false;
		}
		if(isEffectiveDownScroll())
			botplayTxt.y = healthBar.y + 70;

		uiGroup.cameras = [camHUD];
		noteGroup.cameras = [camHUD];
		comboGroup.cameras = [camHUD];
		if (edgeMirrorGroup != null)
		{
			edgeMirrors = new backend.WidescreenUtil.FullscreenEdgeMirrors(
				camHUD, camEdgeHUD, camOther, camEdgeOther, edgeMirrorGroup,
				[uiGroup, noteGroup, comboGroup, grpNoteSplashes, strumLineNotes, timeBar, healthBar, scoreTxt, botplayTxt, iconP1, iconP2, edgeMirrorGroup]
			);
		}

		startingSong = true;

		_psMark('pre_type_ev_scripts');
		#if LUA_ALLOWED
		for (notetype in noteTypes)
			startLuasNamed('custom_notetypes/' + notetype + '.lua');
		if (!isNotesOnlyMode())
			for (event in eventsPushed)
				startLuasNamed('custom_events/' + event + '.lua');
		#end

		#if HSCRIPT_ALLOWED
		for (notetype in noteTypes)
			startHScriptsNamed('custom_notetypes/' + notetype + '.hx');
		if (!isNotesOnlyMode())
			for (event in eventsPushed)
				startHScriptsNamed('custom_events/' + event + '.hx');
		#end
		_psMark('type_ev_scripts_done');
		_initialNoteTypes = (noteTypes != null) ? noteTypes.copy() : [];
		_initialEventsPushed = (eventsPushed != null) ? eventsPushed.copy() : [];
		noteTypes = null;
		eventsPushed = null;

		// native Uli engine ModchartRuntime
		var nativeModchartProj:backend.modchart.ModchartData.ModchartProject = null;
		if (backend.modchart.ModchartRuntime.pendingPlaytestProject != null)
		{
			nativeModchartProj = backend.modchart.ModchartData.cloneProject(backend.modchart.ModchartRuntime.pendingPlaytestProject);
			if (backend.modchart.ModchartRuntime.pendingPlaytestStartMs > 0)
				startOnTime = backend.modchart.ModchartRuntime.pendingPlaytestStartMs;
			if (!backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor)
				backend.modchart.ModchartRuntime.pendingPlaytestProject = null;
			backend.modchart.ModchartRuntime.pendingPlaytestStartMs = 0;
		}

		// SONG SPECIFIC SCRIPTS
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		var loadedSongLua:Map<String, Bool> = new Map();
		var loadedSongHx:Map<String, Bool> = new Map();
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'data/$songName/'))
			for (file in Mods.readSortedDirectory(folder))
			{
				var lfile = file.toLowerCase();
				if (!Mods.isOnlineFileAllowed('data/' + songName + '/' + file))
					continue;
				#if LUA_ALLOWED
				if(lfile.endsWith('.lua') && !loadedSongLua.exists(lfile))
				{
					loadedSongLua.set(lfile, true);
					var handledAsNativeModchart = false;
					try
					{
						var rawLua = File.getContent(folder + file);
						if (backend.modchart.ModchartData.isHybridModchartLua(rawLua))
						{
							if (nativeModchartProj == null)
								nativeModchartProj = backend.modchart.ModchartData.extractFromHybridLua(rawLua);
							handledAsNativeModchart = true;
						}
					}
					catch (_:Dynamic) {}

					if (handledAsNativeModchart)
					{
						// executed natively via modchartRuntime (120 FPS + curved sustains, skipping slow Lua loop)
					}
					else if (!modOverridesStage && isBuiltInStage(curStage) && (lfile.contains('cutscene') || lfile.contains('lipsync') || lfile.contains('end_y_hud')))
					{
						// Skip duplicate Lua cutscene/lipsync port scripts when built-in C++ stage is active
					}
					else if (isBlockedCustomPauseScript(folder + file))
					{
						// Ignore custom mod pause menu scripts during Online matches
					}
					else if (isNotesOnlyMode() && !isNotesOnlyAllowedScript(folder + file))
					{
						// notes only mode skips non-modchart stage/visual song scripts
					}
					else
					{
						var _luaT0:Float = haxe.Timer.stamp();
						new FunkinLua(folder + file);
						var _luaDt:Int = Math.round((haxe.Timer.stamp() - _luaT0) * 1000);
						if (_luaDt >= 100)
							backend.DebugTrace.code('PS:T', 'lua:$file dt=${_luaDt}ms');
					}
				}
				#end

				if (lfile == 'modchart.json' && nativeModchartProj == null)
				{
					try
					{
						nativeModchartProj = backend.modchart.ModchartData.fromJson(File.getContent(folder + file));
					}
					catch (_:Dynamic) {}
				}

				#if HSCRIPT_ALLOWED
				if((lfile.endsWith('.hx') || (isVSliceSession() && lfile.endsWith('.hxc'))) && !loadedSongHx.exists(lfile))
				{
					loadedSongHx.set(lfile, true);
					if (!isBlockedCustomPauseScript(folder + file) && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(folder + file)))
						initHScript(folder + file);
				}
				#end
			}
		#end

		_psMark('song_scripts_done');
		#if HSCRIPT_ALLOWED
		_initialPsychHScripts = [];
		if (hscriptArray != null)
		{
			for (hs in hscriptArray)
			{
				if (hs != null && !hs.isVSliceScript && !hs.isPassiveHelperClass && hs.filePath != null && hs.filePath.length > 0)
					_initialPsychHScripts.push(hs.filePath.replace('\\', '/'));
			}
		}
		#end
		#if (cpp && android)
		cpp.vm.Gc.run(true);
		backend.Native.trimProcessMemory();
		#end
		if (nativeModchartProj != null)
		{
			// Skip Psych's 2-second arrow fade-in tween when a native modchart is active
			// so strums are immediately visible at canonical alpha/positions
			skipArrowStartTween = true;
			modchartRuntime = new backend.modchart.ModchartRuntime(nativeModchartProj);
			modchartRuntime.baseDownScroll = isEffectiveDownScroll();
			modchartRuntime.baseMiddleScroll = isEffectiveMiddleScroll();
			modchartRuntime.createOverlays(
				camGame, camHUD,
				function(s) add(s),
				function(s) add(s),
				getHudWidth(), FlxG.height
			);
		}

		if(eventNotes.length > 0)
		{
			_vsliceChartHasFocusEvents = false;
			_vsliceScriptOwnsCameraFollow = false;
			for (event in eventNotes)
			{
				if (event.event == 'VSliceFocusCamera') _vsliceChartHasFocusEvents = true;
				event.strumTime -= eventEarlyTrigger(event);
			}
			sortEventNotesStable();
			applyInitialVSliceCameraEvents();
		}

		if (isVSliceSession())
		{
			// refresh initial prop shaders after stage onCreate so stage-assigned shaders survive V-Slice song retries
			for (k => snap in _stageJsonVarSnapshots)
			{
				var curObj:Dynamic = variables.get(k);
				if (curObj != null && Std.isOfType(curObj, FlxSprite))
				{
					var curSpr:FlxSprite = cast curObj;
					if (curSpr.shader != null)
						snap.shader = curSpr.shader;
				}
			}
			dispatchInitialVSliceOnRestart();
			if (!isOnlineMatch() && strumLineNotes.length == 0)
			{
				// pre-generate static arrows before V-Slice onSongLoaded so module/song scripts
				// (e.g. SonicExeCore detectScrollLayout/measureStrums/defaultStrums) read live strums
				var prevSkipVSliceArrows:Bool = skipArrowStartTween;
				skipArrowStartTween = true;
				generateStaticArrows(0);
				generateStaticArrows(1);
				skipArrowStartTween = prevSkipVSliceArrows;
				for (i in 0...playerStrums.length) {
					setOnScripts('defaultPlayerStrumX' + i, playerStrums.members[i].x);
					setOnScripts('defaultPlayerStrumY' + i, playerStrums.members[i].y);
				}
				for (i in 0...opponentStrums.length) {
					setOnScripts('defaultOpponentStrumX' + i, opponentStrums.members[i].x);
					setOnScripts('defaultOpponentStrumY' + i, opponentStrums.members[i].y);
				}
				_reuseStrumsOnCountdown = true;
			}
			// official funkin dispatches onSongLoaded before countdown starts so stage scripts can
			// position the camera (e.g. forestTuby) and preload ChangeStage props (e.g. SC_StageChanger).
			if ((backend.VSliceModCompat.activeChartEvents == null || backend.VSliceModCompat.activeChartEvents.length == 0)
				&& SONG != null && SONG.events != null && SONG.events.length > 0)
			{
				// on restart song / game over retry (FlxG.resetState), PlayState.destroy cleared
				// activeChartEvents while reusing SONG in memory - rebuild from SONG.events so modules stay active
				var rebuilt:Array<Dynamic> = [];
				for (evEntry in SONG.events)
				{
					if (evEntry == null || !Std.isOfType(evEntry, Array)) continue;
					var evArr:Array<Dynamic> = cast evEntry;
					if (evArr.length < 2 || !Std.isOfType(evArr[1], Array)) continue;
					var evTime:Float = Std.parseFloat(Std.string(evArr[0]));
					if (Math.isNaN(evTime)) evTime = 0.0;
					for (subEntry in (cast evArr[1] : Array<Dynamic>))
					{
						if (subEntry == null || !Std.isOfType(subEntry, Array)) continue;
						var subArr:Array<Dynamic> = cast subEntry;
						if (subArr.length >= 2 && Std.string(subArr[0]) == 'VSliceCustomEvent')
						{
							var innerKind = Std.string(subArr[1]);
							var parsedVal:Dynamic = {};
							if (subArr.length >= 3 && subArr[2] != null)
							{
								try { parsedVal = haxe.Json.parse(Std.string(subArr[2])); } catch (_:Dynamic) {}
							}
							rebuilt.push(new backend.VSliceModCompat.VSliceEventData(parsedVal, innerKind, evTime));
						}
					}
				}
				if (rebuilt.length > 0)
					backend.VSliceModCompat.activeChartEvents = rebuilt;
			}
			var songLoadEvts:Array<Dynamic> = (backend.VSliceModCompat.activeChartEvents != null) ? backend.VSliceModCompat.activeChartEvents : [];
			var songLoadNotes:Array<Dynamic> = backend.VSliceModCompat.buildSongLoadedNotes(unspawnNotes);
			var songLoadEvt:Dynamic = {
				id: backend.VSliceModCompat.getActiveSongId((SONG != null && SONG.song != null) ? SONG.song : ''),
				difficulty: backend.Difficulty.getString(storyDifficulty),
				events: songLoadEvts,
				notes: songLoadNotes,
				canceled: false,
				cancel: function() {}
			};
			callOnScripts('onSongLoaded', [songLoadEvt]);
			backend.VSliceModCompat.syncSongLoadedNotes(unspawnNotes, songLoadEvt.notes);
			if (camFollow != null && FlxG.camera != null)
				FlxG.camera.snapToTarget();
		}

		if (isOnlineMatch())
		{
			// normalize singleplayer opponent custom notes (hitCausesMiss == true && ignoreNote == false)
			// before HUD / score balance calculation so human opponent players can hit them normally
			normalizeOnlineOpponentHurtNotes();

			// pre-generate static arrows before onCreatePost (matching singleplayer Psych engine)
			// work identically instead of hitting nil/empty groups before countdown
			var prevSkipArrowTween:Bool = skipArrowStartTween;
			skipArrowStartTween = true;
			generateStaticArrows(0);
			generateStaticArrows(1);
			skipArrowStartTween = prevSkipArrowTween;
			for (i in 0...playerStrums.length) {
				setOnScripts('defaultPlayerStrumX' + i, playerStrums.members[i].x);
				setOnScripts('defaultPlayerStrumY' + i, playerStrums.members[i].y);
			}
			captureOnlineBasePlayerStrumGlobals();
			for (i in 0...opponentStrums.length) {
				setOnScripts('defaultOpponentStrumX' + i, opponentStrums.members[i].x);
				setOnScripts('defaultOpponentStrumY' + i, opponentStrums.members[i].y);
			}
			capturePortedBaseStrumX();
			initTurnCountdownWidget();
			initSoloEmoteWheel();
			_reuseStrumsOnCountdown = true;

			setupOnlineMatchHudAndHooks();
			RecalculateRating(false, false);
		}
		else
		{
			startCallback();
			RecalculateRating(false, false);
		}
		_psMark('start_cb_done');
		if (isVSliceSession() && dad != null)
		{
			var bfInfo = (boyfriend != null) ? (' | bf=' + boyfriend.curCharacter + ' bx=' + Math.round(boyfriend.x) + ' by=' + Math.round(boyfriend.y) + ' bfx=' + Math.round(boyfriend.cameraFocusPoint.x) + ' bfy=' + Math.round(boyfriend.cameraFocusPoint.y) + ' locked=' + isOnlineBfSkinLocked()) : '';
			backend.DebugTrace.code('VS:CAM', 'dad=' + dad.curCharacter + ' y=' + Math.round(dad.y) + ' h=' + Math.round(dad.height) + ' vsh=' + Math.round(dad.vsliceHitboxHeight) + ' focusY=' + Math.round(dad.cameraFocusPoint.y) + ' camFollowY=' + Math.round(camFollow.y) + ' zoom=' + defaultCamZoom + bfInfo);
		}

		FlxG.stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyPress);
		FlxG.stage.addEventListener(KeyboardEvent.KEY_UP, onKeyRelease);

		//PRECACHING THINGS THAT GET USED FREQUENTLY TO AVOID LAGSPIKES
		if(ClientPrefs.data.hitsoundVolume > 0) Paths.sound('hitsound');
		if(!ClientPrefs.data.ghostTapping) for (i in 1...4) Paths.sound('missnote$i');
		Paths.image('alphabet');

		// pauseMusic is streamed on demand in PauseSubState instead of decoding full PCM during create().
		_psMark('pause_music_done');

		resetRPC();

		_psMark('pre_create_post');
		stagesFunc(function(stage:BaseStage) stage.createPost());
		callOnScripts('onCreatePost');
		// General V-Slice parity: dispatch onStateChangeEnd only to helper Modules explicitly scoped to { state: PlayState }.
		// Kept disabled in online matches during staged rollout.
		if (isVSliceSession() && !isOnlineMatch())
		{
			for (hEntry in vsliceLoadedHelpers)
			{
				if (hEntry == null || hEntry.inst == null || !hEntry.inst.exists('onStateChangeEnd')) continue;
				if (backend.VSliceModCompat.isPlayStateScopedModuleFile(hEntry.inst.filePath))
				{
					try { hEntry.inst.call('onStateChangeEnd', [{ targetState: this }]); } catch (_:Dynamic) {}
				}
			}
		}
		_psMark('on_create_post_done');
		syncAutoABotShader();
		captureVSliceInitialShaders();
		if (isOnlineMatch())
		{
			normalizeOnlineOpponentHurtNotes();
			enforceOnlineLockedSkins();
		}
		if (isNotesOnlyMode())
		{
			applyNotesOnlyCameraState(true);
			for (m in members)
			{
				if (m == null || !Std.isOfType(m, FlxObject)) continue;
				if (m == noteGroup || m == strumLineNotes || m == notes || m == grpNoteSplashes || m == opponentStrums || m == playerStrums) continue;
				var obj:FlxObject = cast m;
				var cams = obj._cameras;
				if (cams == null || cams.length == 0 || (cams.length == 1 && cams[0] == camGame))
					obj.visible = false;
			}
			for (spr in legacyLuaSprites)
				if (spr != null) spr.visible = false;
			for (v in variables)
				if (v != null && Std.isOfType(v, psychlua.ModchartSprite))
					cast(v, psychlua.ModchartSprite).visible = false;
			Paths.clearUnusedMemory();
			#if cpp
			cpp.vm.Gc.run(false);
			#end
		}
		else
			backend.VSliceModCompat.applyStageZOrder(this);

		if (Std.isOfType(camHUD, backend.WidescreenUtil.WideHudCamera))
			cast(camHUD, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();
		if (Std.isOfType(camOther, backend.WidescreenUtil.WideHudCamera))
			cast(camOther, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();
		if (Std.isOfType(camCutouts, backend.WidescreenUtil.WideHudCamera))
			cast(camCutouts, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();

		if (edgeMirrorGroup != null)
			add(edgeMirrorGroup);
		if (touchHitbox != null)
			add(touchHitbox);
		if (touchAuxButtons != null)
			add(touchAuxButtons);

		if (edgeMirrors != null)
		{
			edgeMirrors.sync(this.members);
			edgeMirrors.syncCameras();
		}
		ensureMobileCameraOnTop();
		
		var splash = new NoteSplash();
		splash.isPrecacheDummy = true;
		grpNoteSplashes.add(splash);
		splash.alpha = 0.000001; //cant make it invisible or it won't allow precaching

		super.create();
		_psMark('super_create_done');
		Paths.clearUnusedMemory();
		_psMark('clear_unused_done');

		cacheCountdown();
		cachePopUpScore();

		if(eventNotes.length < 1) checkEventNote();

		_psMark('end');
		if (LoadingState.consumeDefaultExitFade() && camOther != null)
			camOther.fade(FlxColor.BLACK, 0.24, true);
	}

	public function getSideSongSpeed(mustPress:Bool):Float
	{
		if (songSpeedType == "constant") return songSpeed;
		var ov:Float = mustPress ? _vslicePlrScrollSpeed : _vsliceOppScrollSpeed;
		return (ov > 0.0) ? ov : songSpeed;
	}

	function resizeSideNotesByRatio(mustPress:Bool, ratio:Float)
	{
		if (!generatedMusic || ratio == 1.0 || ratio <= 0.0 || !Math.isFinite(ratio)) return;
		for (note in notes.members)
			if (note != null && note.mustPress == mustPress) note.resizeByRatio(ratio);
		for (note in unspawnNotes)
			if (note != null && note.mustPress == mustPress) note.resizeByRatio(ratio);
	}

	function set__vsliceOppScrollSpeed(value:Float):Float
	{
		var prev:Float = (_vsliceOppScrollSpeed > 0.0) ? _vsliceOppScrollSpeed : songSpeed;
		_vsliceOppScrollSpeed = value;
		var next:Float = (value > 0.0) ? value : songSpeed;
		if (prev > 0.0 && next > 0.0 && next != prev)
			resizeSideNotesByRatio(false, next / prev);
		return value;
	}

	function set__vslicePlrScrollSpeed(value:Float):Float
	{
		var prev:Float = (_vslicePlrScrollSpeed > 0.0) ? _vslicePlrScrollSpeed : songSpeed;
		_vslicePlrScrollSpeed = value;
		var next:Float = (value > 0.0) ? value : songSpeed;
		if (prev > 0.0 && next > 0.0 && next != prev)
			resizeSideNotesByRatio(true, next / prev);
		return value;
	}

	function set_songSpeed(value:Float):Float
	{
		if(generatedMusic)
		{
			var ratio:Float = value / songSpeed; //funny word huh
			if(ratio != 1)
			{
				for (note in notes.members)
				{
					if (note == null) continue;
					var hasSideOv:Bool = note.mustPress ? (_vslicePlrScrollSpeed > 0.0) : (_vsliceOppScrollSpeed > 0.0);
					if (!hasSideOv) note.resizeByRatio(ratio);
				}
				for (note in unspawnNotes)
				{
					if (note == null) continue;
					var hasSideOv:Bool = note.mustPress ? (_vslicePlrScrollSpeed > 0.0) : (_vsliceOppScrollSpeed > 0.0);
					if (!hasSideOv) note.resizeByRatio(ratio);
				}
			}
		}
		songSpeed = value;
		noteKillOffset = Math.max(Conductor.stepCrochet, 350 / songSpeed * playbackRate);
		return value;
	}

	public function updateReplaySpeedInput():Void
	{
		if (!_isWatchingReplay || paused || endingSong) return;
		var deltaSpd:Float = 0.0;
		if (FlxG.keys.justPressed.RIGHT) deltaSpd = 0.25;
		else if (FlxG.keys.justPressed.LEFT) deltaSpd = -0.25;
		#if mobile
		if (FlxG.touches != null && FlxG.touches.list != null)
		{
			if (!_replaySwipeActive)
			{
				for (t in FlxG.touches.list)
				{
					if (t != null && t.justPressed)
					{
						var sx = t.screenX;
						var sy = t.screenY;
						if (!(sx > FlxG.width - 120 && sy < 120))
						{
							_replaySwipeActive = true;
							_replaySwipeId = t.touchPointID;
							_replaySwipeStartX = sx;
							_replaySwipeStartY = sy;
							break;
						}
					}
				}
			}
			else
			{
				var tracked:flixel.input.touch.FlxTouch = null;
				for (t in FlxG.touches.list)
				{
					if (t != null && t.touchPointID == _replaySwipeId) { tracked = t; break; }
				}
				if (tracked == null || tracked.released)
				{
					_replaySwipeActive = false;
					_replaySwipeId = -1;
				}
				else
				{
					var dx = tracked.screenX - _replaySwipeStartX;
					var dy = tracked.screenY - _replaySwipeStartY;
					if (Math.abs(dx) >= 72.0 && Math.abs(dx) >= Math.abs(dy) * 1.4)
					{
						deltaSpd = (dx > 0) ? 0.25 : -0.25;
						_replaySwipeStartX = tracked.screenX;
						_replaySwipeStartY = tracked.screenY;
					}
				}
			}
		}
		#end
		if (deltaSpd != 0.0)
		{
			var nextSpd:Float = Math.round(Math.max(0.25, Math.min(3.0, playbackRate + deltaSpd)) * 100) / 100;
			if (nextSpd != playbackRate)
			{
				playbackRate = nextSpd;
				if (_replayBadgeTxt != null && online.competitive.CompetitiveReplay.activeReplayData != null)
				{
					var repOwner = Std.string(online.competitive.CompetitiveReplay.activeReplayData.player != null ? online.competitive.CompetitiveReplay.activeReplayData.player : 'Player');
					_replayBadgeTxt.text = 'REPLAY · $repOwner · ${playbackRate}x';
					if (_replayBadgeBG != null)
					{
						_replayBadgeBG.scale.set(1.06, 1.06);
						FlxTween.cancelTweensOf(_replayBadgeBG.scale);
						FlxTween.tween(_replayBadgeBG.scale, {x: 1.0, y: 1.0}, 0.16);
					}
				}
			}
		}
	}

	function set_playbackRate(value:Float):Float
	{
		if (isOnlineMatch() && !_isWatchingReplay && value != 1.0)
			value = 1.0;
		#if FLX_PITCH
		if(generatedMusic)
		{
			vocals.pitch = value;
			opponentVocals.pitch = value;
			FlxG.sound.music.pitch = value;

			var ratio:Float = playbackRate / value; //funny word huh
			if(ratio != 1)
			{
				for (note in notes.members) note.resizeByRatio(ratio);
				for (note in unspawnNotes) note.resizeByRatio(ratio);
			}
		}
		playbackRate = value;
		FlxG.animationTimeScale = value;
		var judgeRate:Float = _isWatchingReplay ? _replayRecordedRate : value;
		var evalSf:Float = (_isWatchingReplay && _replaySafeFrames != null) ? _replaySafeFrames : ClientPrefs.data.safeFrames;
		Conductor.offset = Reflect.hasField(PlayState.SONG, 'offset') ? (PlayState.SONG.offset / judgeRate) : 0;
		Conductor.safeZoneOffset = (evalSf / 60) * 1000 * judgeRate;
		if (songSpeed > 0)
			noteKillOffset = Math.max(Conductor.stepCrochet, 350 / songSpeed * judgeRate);
		#if VIDEOS_ALLOWED
		if(videoCutscene != null && videoCutscene.videoSprite != null) videoCutscene.videoSprite.bitmap.rate = value;
		#end
		setOnScripts('playbackRate', playbackRate);
		syncKeepPitch();
		#else
		playbackRate = 1.0; // ensuring -Crow
		#end
		return playbackRate;
	}

	function syncKeepPitch()
	{
		#if FLX_PITCH
		var keep = !isOnlineMatch() && (ClientPrefs.getGameplaySetting('keeppitch') == true);
		var sounds:Array<FlxSound> = [FlxG.sound.music, vocals, opponentVocals];
		if (cne != null)
		{
			if (cne.inst != null && !sounds.contains(cne.inst)) sounds.push(cne.inst);
			if (cne.vocals != null && !sounds.contains(cne.vocals)) sounds.push(cne.vocals);
			if (cne.strumLines != null && cne.strumLines.members != null)
			{
				for (sl in cne.strumLines.members)
					if (sl != null && sl.vocals != null && !sounds.contains(sl.vocals))
						sounds.push(sl.vocals);
			}
		}
		backend.KeepPitchUtil.sync(sounds, playbackRate, keep);
		#end
	}

	#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
	public function addTextToDebug(text:String, color:FlxColor) {
		if (isOnlineMatch() || luaDebugGroup == null)
			return;
		var aliveCnt = 0;
		var oldest:psychlua.DebugLuaText = null;
		var dup:psychlua.DebugLuaText = null;
		luaDebugGroup.forEachAlive(function(spr:psychlua.DebugLuaText) {
			if (spr.text == text) dup = spr;
			aliveCnt++;
			if (oldest == null || spr.y > oldest.y) oldest = spr;
		});
		if (dup != null)
		{
			dup.disableTime = 6;
			dup.alpha = 1;
			return;
		}
		if (aliveCnt >= 16 && oldest != null)
			oldest.kill();
		var newText:psychlua.DebugLuaText = luaDebugGroup.recycle(psychlua.DebugLuaText);
		newText.text = text;
		newText.color = color;
		newText.disableTime = 6;
		newText.alpha = 1;
		newText.setPosition(10, 8 - newText.height);

		luaDebugGroup.forEachAlive(function(spr:psychlua.DebugLuaText) {
			spr.y += newText.height + 2;
		});
		luaDebugGroup.add(newText);

		Sys.println(text);
	}
	#end

	public function reloadHealthBarColors() {
		var dadIsDefGray:Bool = (dad != null && dad.isVSliceChar && dad.healthColorArray != null && dad.healthColorArray.length >= 3
			&& dad.healthColorArray[0] == 161 && dad.healthColorArray[1] == 161 && dad.healthColorArray[2] == 161);
		var bfIsDefGray:Bool = (boyfriend != null && boyfriend.isVSliceChar && boyfriend.healthColorArray != null && boyfriend.healthColorArray.length >= 3
			&& boyfriend.healthColorArray[0] == 161 && boyfriend.healthColorArray[1] == 161 && boyfriend.healthColorArray[2] == 161);
		var dadCol:FlxColor = dadIsDefGray ? 0xFFFF0000 : FlxColor.fromRGB(dad.healthColorArray[0], dad.healthColorArray[1], dad.healthColorArray[2]);
		var bfCol:FlxColor = bfIsDefGray ? 0xFF66FF33 : FlxColor.fromRGB(boyfriend.healthColorArray[0], boyfriend.healthColorArray[1], boyfriend.healthColorArray[2]);
		healthBar.setColors(dadCol, bfCol);
	}

	static var _savedPrefsSnapshot:Map<String, Dynamic> = null;

	public static function snapshotClientPrefs()
	{
		if (ClientPrefs.data == null) return;
		var snap = new Map<String, Dynamic>();
		for (f in Reflect.fields(ClientPrefs.data))
		{
			var v:Dynamic = Reflect.field(ClientPrefs.data, f);
			if (Std.isOfType(v, Bool) || Std.isOfType(v, Int) || Std.isOfType(v, Float) || Std.isOfType(v, String))
				snap.set(f, v);
		}
		_savedPrefsSnapshot = snap;
	}

	public static function restoreClientPrefsSnapshot()
	{
		if (_savedPrefsSnapshot == null || ClientPrefs.data == null) return;
		for (f => v in _savedPrefsSnapshot)
		{
			try
			{
				if (Reflect.field(ClientPrefs.data, f) != v)
					Reflect.setField(ClientPrefs.data, f, v);
			}
			catch (_:Dynamic) {}
		}
		_savedPrefsSnapshot = null;
	}

	public function syncOnlineExtraCharsSwap(bfSide:Bool, newCharName:String)
	{
		if (onlineExtraChars == null || _onlineExtraTrack == null || newCharName == null || newCharName.length == 0) return;
		var grp:FlxSpriteGroup = bfSide ? boyfriendGroup : dadGroup;
		var mainRef:Character = bfSide ? boyfriend : dad;
		if (grp == null) return;

		var ids:Array<String> = [for (k in _onlineExtraTrack.keys()) k];
		for (pid in ids)
		{
			var tr = _onlineExtraTrack.get(pid);
			if (tr == null || tr.bfSide != bfSide) continue;
			var oldEx:Character = onlineExtraChars.get(pid);
			if (oldEx == null || oldEx.onlineSkinLocked) continue;
			tr.lastCharName = newCharName;
			if (oldEx.curCharacter == newCharName) continue;

			var pCache = _onlineExtraCharCache.get(pid);
			if (pCache == null)
			{
				pCache = new Map<String, Character>();
				_onlineExtraCharCache.set(pid, pCache);
			}
			if (oldEx.curCharacter != null && oldEx.curCharacter.length > 0 && !pCache.exists(oldEx.curCharacter))
				pCache.set(oldEx.curCharacter, oldEx);

			var nextEx:Character = pCache.get(newCharName);
			var newlyCreated:Bool = false;
			if (nextEx == null)
			{
				try { nextEx = new Character(0, 0, newCharName, bfSide); } catch (_:Dynamic) { nextEx = null; }
				if (nextEx == null || nextEx.missingCharacter)
				{
					if (nextEx != null) try { nextEx.destroy(); } catch (_:Dynamic) {}
					continue;
				}
				newlyCreated = true;
				pCache.set(newCharName, nextEx);
			}

			var lastAlpha:Float = (mainRef != null) ? mainRef.alpha : oldEx.alpha;
			var lastVis:Bool = (mainRef != null) ? mainRef.visible : oldEx.visible;
			var lastCol:Int = (mainRef != null) ? mainRef.color : oldEx.color;
			oldEx.visible = false;
			oldEx.active = false;
			if (grp.members != null && grp.members.indexOf(oldEx) >= 0)
				grp.remove(oldEx, true);

			nextEx.revive();
			if (newlyCreated)
			{
				var roleStr:String = bfSide ? 'bf' : 'dad';
				startCharacterPos(nextEx, !bfSide && newCharName.startsWith('gf'), isVSliceSession() ? roleStr : null);
				grp.add(nextEx);
				finalizeVSliceCharacterPosition(nextEx, bfSide ? 0 : 1);
			}
			else
			{
				if (grp.members == null || grp.members.indexOf(nextEx) < 0)
					grp.add(nextEx);
			}
			if (mainRef != null)
			{
				var refBottomY:Float = getCharVisualBottomY(mainRef);
				var exBottomY:Float = getCharVisualBottomY(nextEx);
				nextEx.x = mainRef.x + tr.signedShiftX;
				nextEx.y += (refBottomY + tr.shiftY + tr.dragY) - exBottomY;
			}
			else
			{
				nextEx.setPosition(oldEx.x, oldEx.y);
			}
			if (nextEx.vslicePositioned) nextEx.originalPosition.set(nextEx.x, nextEx.y);
			nextEx.alpha = lastAlpha;
			nextEx.visible = lastVis;
			nextEx.active = true;
			nextEx.color = lastCol;
			if (pid != online.OnlineManager.myId) nextEx.isPlayer = false;
			nextEx.dance(true);

			onlineExtraChars.set(pid, nextEx);
			tr.lastRef = mainRef;
			if (mainRef != null)
			{
				tr.lastRefX = mainRef.x;
				tr.lastRefY = mainRef.y;
				tr.lastRefColor = mainRef.color;
				tr.lastRefShader = null;
				tr.mirroredShader = null;
				syncSingleOnlineExtraShader(nextEx, mainRef, tr);
			}
			tr.lastGroupX = grp.x;
			tr.lastGroupY = grp.y;
		}
	}

	public function addCharacterToList(newCharacter:String, type:Int) {
		if ((type == 0 && _onlineLockedBfChar != null) || (type == 1 && isOnlineMatch() && _onlineLockedDadChar != null))
		{
			var locked:Character = (type == 0) ? _onlineLockedBfChar : _onlineLockedDadChar;
			var targetMap = (type == 0) ? boyfriendMap : dadMap;
			if (newCharacter != null && !targetMap.exists(newCharacter))
				targetMap.set(newCharacter, locked);
			return;
		}
		if (isNotesOnlyMode())
		{
			switch(type) {
				case 0:
					if(!boyfriendMap.exists(newCharacter))
						boyfriendMap.set(newCharacter, new Character(0, 0, newCharacter, true, true));
				case 1:
					if(!dadMap.exists(newCharacter))
						dadMap.set(newCharacter, new Character(0, 0, newCharacter, false, true));
				case 2:
					if(gf != null && !gfMap.exists(newCharacter))
						gfMap.set(newCharacter, new Character(0, 0, newCharacter, false, true));
			}
			return;
		}
		switch(type) {
			case 0:
				if(!boyfriendMap.exists(newCharacter)) {
					var newBoyfriend = new Character(0, 0, newCharacter, true);
					boyfriendMap.set(newCharacter, newBoyfriend);
					boyfriendGroup.add(newBoyfriend);
					startCharacterPos(newBoyfriend, false, 'bf');
					finalizeVSliceCharacterPosition(newBoyfriend, 0);
					newBoyfriend.alpha = 0.00001;
					newBoyfriend.visible = false;
					newBoyfriend.active = false;
					startCharacterScripts(newBoyfriend.curCharacter);
				}

			case 1:
				if(!dadMap.exists(newCharacter)) {
					var newDad = new Character(0, 0, newCharacter);
					dadMap.set(newCharacter, newDad);
					dadGroup.add(newDad);
					startCharacterPos(newDad, true, 'dad');
					finalizeVSliceCharacterPosition(newDad, 1);
					newDad.alpha = 0.00001;
					newDad.visible = false;
					newDad.active = false;
					startCharacterScripts(newDad.curCharacter);
				}

			case 2:
				if(gf != null && !gfMap.exists(newCharacter)) {
					var newGf = new Character(0, 0, newCharacter);
					var newGfStageProps = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.getStageCharProps(curStage, 'gf') : null;
					if (newGfStageProps != null && newGfStageProps.scroll != null && newGfStageProps.scroll.length >= 2)
						newGf.scrollFactor.set(newGfStageProps.scroll[0], newGfStageProps.scroll[1]);
					else if (backend.VSliceModCompat.isActive() && newGf.isVSliceChar && backend.VSliceModCompat.getBuiltinVSliceStageChar(curStage, 'gf') != null)
						newGf.scrollFactor.set(1, 1);
					else
						newGf.scrollFactor.set(0.95, 0.95);
					gfMap.set(newCharacter, newGf);
					gfGroup.add(newGf);
					startCharacterPos(newGf, false, 'gf');
					finalizeVSliceCharacterPosition(newGf, 2);
					newGf.alpha = 0.00001;
					newGf.visible = false;
					newGf.active = false;
					startCharacterScripts(newGf.curCharacter);
				}
		}
	}

	function startCharacterScripts(name:String)
	{
		// Lua
		#if LUA_ALLOWED
		var doPush = false;
		var luaFile = 'characters/$name.lua';
		#if MODS_ALLOWED
		var replacePath:String = Paths.modFolders(luaFile);
		if(FileSystem.exists(replacePath))
		{
			luaFile = replacePath;
			doPush = true;
		}
		else
		{
			luaFile = Paths.getSharedPath(luaFile);
			if(FileSystem.exists(luaFile))
				doPush = true;
		}
		#else
		luaFile = Paths.getSharedPath(luaFile);
		if(Assets.exists(luaFile)) doPush = true;
		#end

		if(doPush)
		{
			for (script in luaArray)
			{
				if(script.scriptName == luaFile)
				{
					doPush = false;
					break;
				}
			}
			if(doPush) new FunkinLua(luaFile);
		}
		#end

		// HScript
		#if HSCRIPT_ALLOWED
		var doPush = false;
		var scriptFile = 'characters/' + name + '.hx';
		#if MODS_ALLOWED
		var replacePath:String = Paths.modFolders(scriptFile);
		if(FileSystem.exists(replacePath))
		{
			scriptFile = replacePath;
			doPush = true;
		}
		else
		#end
		{
			scriptFile = Paths.getSharedPath(scriptFile);
			if(FileSystem.exists(scriptFile))
				doPush = true;
		}

		if (!doPush && backend.VSliceModCompat.isActive())
		{
			var vsCharScript:String = backend.VSliceModCompat.getVSliceCharacterScript(name);
			if (vsCharScript != null)
			{
				scriptFile = vsCharScript;
				doPush = true;
			}
		}

		if(doPush)
		{
			if(Iris.instances.exists(scriptFile))
				doPush = false;

			if(doPush) initHScript(scriptFile);
		}
		#end
	}

	public function getLuaObject(tag:String):Dynamic
		return variables.get(tag);

	// Legacy Psych 0.6.3 compatibility: preserves ModchartSprites when 0.6.3 scripts overwrite
	// game.variables["shaderTag"] = game.createRuntimeShader(...) using the same tag as makeLuaSprite("shaderTag")
	public var legacyLuaSprites:Map<String, psychlua.ModchartSprite> = new Map();
	// preserves FlxSprites registered via game.modchartSprites.set(tag, spr) when legacy 0.7.x scripts
	// overwrite the same variables key with a non-sprite object (e.g. setVar(tag, flxVideo))
	public var legacyObjectSprites:Map<String, FlxSprite> = new Map();
	public var modchartSprites(get, never):Map<String, Dynamic>;
	inline function get_modchartSprites():Map<String, Dynamic>
		return variables;

	function setCharVSliceWorldFeet(char:Character, role:String, feetX:Float, feetY:Float)
	{
		var feetOff:FlxPoint = char.getVSliceFeetOffset();
		var grp:FlxSpriteGroup = (role == 'bf') ? boyfriendGroup : ((role == 'gf') ? gfGroup : dadGroup);
		var gx:Float = (char.isVSliceChar && char.positionArray != null && char.positionArray.length > 0) ? char.positionArray[0] : 0.0;
		var gy:Float = (char.isVSliceChar && char.positionArray != null && char.positionArray.length > 1) ? char.positionArray[1] : 0.0;
		var targetWorldX:Float = feetX - feetOff.x + gx;
		var targetWorldY:Float = feetY - feetOff.y + gy;
		char.vsliceProxyPadX = 0.0;
		char.vsliceProxyPadY = 0.0;
		if (char != null && (char.isVSliceNeneFallback()
			|| (char.isVSliceChar && char.imageFile != null && (char.imageFile.toLowerCase() == 'characters/nene' || char.imageFile.toLowerCase() == 'nene'))))
		{
			var targetHeight = 546.0 * Math.abs(char.scale.y);
			if (feetOff.y < targetHeight)
				targetWorldY -= (targetHeight - feetOff.y);
		}
		else if (char != null && !char.isVSliceChar && !char.isAnimateAtlas)
		{
			// when a V-Slice mod uses base-game pico-playable or pico, official funkin loads the animate atlas
			var cLow:String = (char.curCharacter != null) ? char.curCharacter.toLowerCase() : '';
			if (cLow == 'pico-playable' || cLow == 'pico')
			{
				var sx = Math.max(0.0001, Math.abs(char.scale.x));
				var sy = Math.max(0.0001, Math.abs(char.scale.y));
				var vsliceOriginOffX:Float = (cLow == 'pico-playable') ? (759.9 * 0.5 - 19.0) : (759.9 * 0.5 + 23.0);
				var vsliceOriginOffY = 542.2 - 1.0;
				var padX:Float = vsliceOriginOffX - (feetOff.x / sx);
				var padY:Float = vsliceOriginOffY - (feetOff.y / sy);
				char.vsliceProxyPadX = padX;
				char.vsliceProxyPadY = padY;
				targetWorldX -= padX * sx;
				targetWorldY -= padY * sy;
			}
		}
		feetOff.put();

		if (grp != null && !grp.members.contains(char))
			char.setPosition(targetWorldX - grp.x, targetWorldY - grp.y);
		else
			char.setPosition(targetWorldX, targetWorldY);
	}

	public function finalizeVSliceCharacterPosition(char:Character, charType:Int)
	{
		if (char == null || !isVSliceSession()) return;
		var role:String = (charType == 0) ? 'bf' : ((charType == 1) ? 'dad' : 'gf');
		var stCam:Array<Float> = backend.VSliceModCompat.getStageCharCameraOffset(curStage, role);
		if (stCam != null && stCam.length >= 2)
			char.vsliceStageCameraOffset = [stCam[0], stCam[1]];
		else
			char.vsliceStageCameraOffset = (role == 'bf') ? [-100.0, -100.0] : ((role == 'dad') ? [100.0, -100.0] : [0.0, 0.0]);
		char.originalPosition.set(char.x, char.y);
		char.vslicePositioned = true;
		char.applyVSliceCurrentOffset();
		char.resetCameraFocusPoint();
	}

	public function startCharacterPos(char:Character, ?gfCheck:Bool = false, ?forceVSliceRole:String = null) {
		var isDadGf = (gfCheck && char.curCharacter.startsWith('gf'));
		if(isDadGf) { //IF DAD IS GIRLFRIEND, HE GOES TO HER POSITION
			char.setPosition(GF_X, GF_Y);
			char.scrollFactor.set(0.95, 0.95);
			char.danceEveryNumBeats = 2;
		}
		var positionedByVSlice = false;
		if (backend.VSliceModCompat.isActive() && char != null)
		{
			var isGfChar:Bool = (forceVSliceRole == 'gf') || isDadGf || (char == gf) || (gfGroup != null && gfGroup.members.contains(char));
			var role:String = (forceVSliceRole != null) ? forceVSliceRole : (isGfChar ? 'gf' : (char.isPlayer ? 'bf' : 'dad'));
			var stageProps = backend.VSliceModCompat.getStageCharProps(curStage, role);
			var builtinProps = (stageProps == null && char.isVSliceChar)
				? backend.VSliceModCompat.getBuiltinVSliceStageChar(curStage, role)
				: null;

			if (stageProps != null)
			{
				char.applyVSliceStageScale(stageProps.scale);
				if (stageProps.alpha < 1.0 && char.alpha == 1.0)
					char.alpha = stageProps.alpha;
				if (stageProps.angle != 0.0)
					char.angle = stageProps.angle;
				if (stageProps.scroll != null && stageProps.scroll.length >= 2)
					char.scrollFactor.set(stageProps.scroll[0], stageProps.scroll[1]);

				if (stageProps.pos != null && stageProps.pos.length >= 2)
				{
					positionedByVSlice = true;
					setCharVSliceWorldFeet(char, role, stageProps.pos[0], stageProps.pos[1]);
				}
			}
			else if (builtinProps != null && builtinProps.pos != null && builtinProps.pos.length >= 2)
			{
				positionedByVSlice = true;
				if (builtinProps.scale > 0 && Math.abs(builtinProps.scale - 1.0) > 0.0001)
					char.applyVSliceStageScale(builtinProps.scale);
				if (isDadGf)
					char.scrollFactor.set(1, 1);
				setCharVSliceWorldFeet(char, role, builtinProps.pos[0], builtinProps.pos[1]);
			}
			else if (char.isVSliceChar)
			{
				positionedByVSlice = true;
				var baseX:Float = (role == 'bf') ? BF_X : ((role == 'gf') ? GF_X : DAD_X);
				var baseY:Float = (role == 'bf') ? BF_Y : ((role == 'gf') ? GF_Y : DAD_Y);
				var defFeetX:Float = (role == 'bf') ? (baseX + 205.5) : ((role == 'gf') ? (baseX + 351.5) : (baseX + 214.5));
				var defFeetY:Float = (role == 'bf') ? (baseY + 762.0) : ((role == 'gf') ? (baseY + 648.0) : (baseY + 767.0));
				if (isDadGf)
					char.scrollFactor.set(1, 1);
				setCharVSliceWorldFeet(char, role, defFeetX, defFeetY);
			}
		}
		// V-Slice characters specify global offsets (positionArray) that are already subtracted inside offset.set( * Math.abs(scale.x),...)
		// and characters positioned by V-Slice stage feet must not add psych's positionArray
		if (!positionedByVSlice && !char.isVSliceChar)
		{
			char.x += char.positionArray[0];
			char.y += char.positionArray[1];
		}
	}

	public var videoCutscene:VideoSprite = null;
	var _endingVideoCutsceneFinished:Bool = false;
	var _endingVideoReentryBlocked:Bool = false;
	public var _inEndSong:Bool = false;
	public function startVideo(name:String, forMidSong:Bool = false, canSkip:Bool = true, loop:Bool = false, playOnLoad:Bool = true)
	{
		if (isNotesOnlyMode() || (!forMidSong && endingSong && isOnlineMatch()))
		{
			if (!forMidSong && !_inEndSong) startAndEnd();
			return null;
		}
		var isOnlineIntro:Bool = isOnlineMatch() && !forMidSong && !endingSong;
		if (!forMidSong && endingSong && _endingVideoCutsceneFinished)
		{
			_endingVideoReentryBlocked = true;
			if (!_inEndSong) startAndEnd();
			return null;
		}
		#if VIDEOS_ALLOWED
		inCutscene = !forMidSong && !isOnlineIntro;
		canPause = forMidSong || isOnlineIntro || isVSliceSession();

		var foundFile = false;
		var fileName:String = Paths.video(name);

		#if sys
		if (FileSystem.exists(fileName))
		#else
		if (OpenFlAssets.exists(fileName))
		#end
		foundFile = true;

		if (foundFile)
		{
			videoCutscene = new VideoSprite(fileName, forMidSong, canSkip, loop);
			if (isOnlineMatch() && online.OnlineManager.isFairPlayLockEnabled() && camCutscene != null)
				videoCutscene.cameras = [camCutscene];
			if(forMidSong && videoCutscene.videoSprite != null && videoCutscene.videoSprite.bitmap != null)
				videoCutscene.videoSprite.bitmap.rate = playbackRate;

			// Finish callback
			if (!forMidSong)
			{
				function onVideoEnd()
				{
					if (!isOnlineIntro && !isDead && generatedMusic && PlayState.SONG.notes[Std.int(curStep / 16)] != null && !endingSong && !isCameraOnForcedPos
						&& !(backend.VSliceModCompat.isActive() && (_vsliceChartHasFocusEvents || _vsliceScriptOwnsCameraFollow)))
					{
						moveCameraSection();
						FlxG.camera.snapToTarget();
					}
					videoCutscene = null;
					_onlineVideoScanTimer = 0.0;
					_onlineCachedVideoCam = null;
					canPause = true;
					inCutscene = false;
					if (endingSong) _endingVideoCutsceneFinished = true;
					if (!isOnlineIntro || !startedCountdown)
						startAndEnd();
				}
				videoCutscene.finishCallback = onVideoEnd;
				videoCutscene.onSkip = onVideoEnd;
			}
			else
			{
				var spawnedVid = videoCutscene;
				videoCutscene.finishCallback = function()
				{
					if (videoCutscene == spawnedVid)
						videoCutscene = null;
				};
			}
			if (GameOverSubstate.instance != null && isDead) GameOverSubstate.instance.add(videoCutscene);
			else add(videoCutscene);

			if (playOnLoad)
			{
				videoCutscene.play();
				_onlineVideoScanTimer = 0.0;
			}
			return videoCutscene;
		}
		else
		{
			#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
			addTextToDebug("Video not found: " + fileName, FlxColor.RED);
			#else
			FlxG.log.error("Video not found: " + fileName);
			#end
			if (!forMidSong)
			{
				videoCutscene = null;
				canPause = true;
				inCutscene = false;
				if (endingSong) _endingVideoCutsceneFinished = true;
				if (!isOnlineIntro || !startedCountdown)
					startAndEnd();
			}
		}
		#else
		FlxG.log.warn('Platform not supported!');
		if (!isOnlineIntro || !startedCountdown)
			startAndEnd();
		#end
		return null;
	}

	function startAndEnd()
	{
		if(endingSong)
			endSong();
		else
			startCountdown();
	}

	var dialogueCount:Int = 0;
	public var psychDialogue:DialogueBoxPsych;
	//You don't have to add a song, just saying. You can just do "startDialogue(DialogueBoxPsych.parseDialogue(Paths.json(songName + '/dialogue')))" and it should load dialogue.json
	public function startDialogue(dialogueFile:DialogueFile, ?song:String = null)
	{
		// TO DO: Make this more flexible, maybe?
		if(psychDialogue != null) return;

		if(dialogueFile.dialogue.length > 0) {
			inCutscene = true;
			psychDialogue = new DialogueBoxPsych(dialogueFile, song);
			psychDialogue.scrollFactor.set();
			if(endingSong) {
				psychDialogue.finishThing = function() {
					psychDialogue = null;
					endSong();
				}
			} else {
				psychDialogue.finishThing = function() {
					psychDialogue = null;
					startCountdown();
				}
			}
			psychDialogue.nextDialogueThing = startNextDialogue;
			psychDialogue.skipDialogueThing = skipDialogue;
			psychDialogue.cameras = [camHUD];
			add(psychDialogue);
		} else {
			FlxG.log.warn('Your dialogue file is badly formatted!');
			startAndEnd();
		}
	}

	var startTimer:FlxTimer;
	var finishTimer:FlxTimer = null;

	// For being able to mess with the sprites on Lua
	public var countdownReady:FlxSprite;
	public var countdownSet:FlxSprite;
	public var countdownGo:FlxSprite;
	public static var startOnTime:Float = 0;

	function cacheCountdown()
	{
		var introAssets:Map<String, Array<String>> = new Map<String, Array<String>>();
		var introImagesArray:Array<String> = switch(stageUI) {
			case "pixel": ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel'];
			case "normal": ["ready", "set" ,"go"];
			default: ['${uiPrefix}UI/ready${uiPostfix}', '${uiPrefix}UI/set${uiPostfix}', '${uiPrefix}UI/go${uiPostfix}'];
		}
		introAssets.set(stageUI, introImagesArray);
		var introAlts:Array<String> = introAssets.get(stageUI);
		for (asset in introAlts) Paths.image(asset);

		Paths.sound('intro3' + introSoundsSuffix);
		Paths.sound('intro2' + introSoundsSuffix);
		Paths.sound('intro1' + introSoundsSuffix);
		Paths.sound('introGo' + introSoundsSuffix);
	}

	public var vsliceSustainTrails:FlxTypedGroup<VSliceSustainTrail>;
	@:keep public var vsliceSustains(get, set):Bool;
	@:keep public var _luaVSliceSustainsOverride:Null<Bool> = null;
	inline function get_vsliceSustains():Bool
		return (_luaVSliceSustainsOverride != null) ? _luaVSliceSustainsOverride : ClientPrefs.data.vsliceSustains;
	function set_vsliceSustains(val:Bool):Bool
	{
		_luaVSliceSustainsOverride = val;
		if (!val)
		{
			clearVSliceSustains();
			if (notes != null)
			{
				for (n in notes.members)
				{
					if (n == null) continue;
					n.vsliceTrail = null;
					if (n.isSustainNote)
						n.visible = !isVSliceMobile() || isLocalNote(n);
				}
			}
			if (unspawnNotes != null)
			{
				for (n in unspawnNotes)
					if (n != null) n.vsliceTrail = null;
			}
		}
		return val;
	}
	public inline function shouldUseVSliceSustainForNote(note:Note):Bool
	{
		if (!vsliceSustains) return false;
		if (isOnlineMatch() && note != null && !isLocalNote(note) && !ClientPrefs.data.onlineOpponentVSliceSustains)
			return false;
		return true;
	}
	inline function isNoteHiddenByVSliceTrail(note:Note):Bool
	{
		if (note == null || !note.isSustainNote || !shouldUseVSliceSustainForNote(note))
			return false;
		if (note.vsliceTrail != null)
			return true;
		return (note.parent == null || note.parent.vsliceTrail != null);
	}
	public var _vslicePlayerNotesAlpha:Float = 1.0;
	public var _vslicePlayerNotesVisible:Bool = true;
	public var _vsliceOppNotesAlpha:Float = 1.0;
	public var _vsliceOppNotesVisible:Bool = true;
	public var modchartRuntime:backend.modchart.ModchartRuntime = null;
	public var vsliceHoldCovers:FlxTypedGroup<VSliceHoldCover>;
	var vwooshNoteGroup:FlxTypedGroup<Note>;
	var vwooshRestartTimer:FlxTimer;
	var _reuseStrumsOnCountdown:Bool = false;
	var _vsliceEvtLogged:Map<String, Bool> = new Map();
	var _inVSliceCountdownStart:Bool = false;
	var _pendingVSliceCountdownRetry:Bool = false;
	var _initialBfChar:String = '';
	var _initialDadChar:String = '';
	var _initialGfChar:String = '';
	var _initialCameraSpeed:Float = 1;
	var _initialModOverridesStage:Bool = false;
	var _initialNoteTypes:Array<String> = [];
	var _initialEventsPushed:Array<String> = [];
	var _initialPsychHScripts:Array<String> = [];
	public static var activePsychHScriptDepth:Int = 0;
	var _psychHScriptOwnedBasics:Array<flixel.FlxBasic> = [];

	function isCoreProtectedPlayStateBasic(obj:flixel.FlxBasic):Bool
	{
		return obj == null
			|| obj == boyfriend || obj == dad || obj == gf
			|| obj == boyfriendGroup || obj == dadGroup || obj == gfGroup
			|| obj == playerStrums || obj == opponentStrums || obj == strumLineNotes
			|| obj == notes || obj == grpNoteSplashes
			|| obj == uiGroup || obj == noteGroup || obj == comboGroup || obj == vwooshNoteGroup
			|| obj == healthBar || obj == iconP1 || obj == iconP2
			|| obj == scoreTxt || obj == timeBar || obj == timeTxt || obj == botplayTxt
			|| obj == _autoABot;
	}

	function trackPsychHScriptBasic(obj:flixel.FlxBasic):Void
	{
		if (activePsychHScriptDepth <= 0 || isCoreProtectedPlayStateBasic(obj)) return;
		if (!_psychHScriptOwnedBasics.contains(obj))
			_psychHScriptOwnedBasics.push(obj);
	}

	override public function add(Object:flixel.FlxBasic):flixel.FlxBasic
	{
		var res = super.add(Object);
		trackPsychHScriptBasic(res);
		return res;
	}

	override public function insert(Position:Int, Object:flixel.FlxBasic):flixel.FlxBasic
	{
		var res = super.insert(Position, Object);
		trackPsychHScriptBasic(res);
		return res;
	}
	var _stageJsonVarSnapshots:Map<String, {x:Float, y:Float, alpha:Float, visible:Bool, angle:Float, scaleX:Float, scaleY:Float, color:Int, shader:Dynamic}> = new Map();

	public function startCountdown()
	{
		if (isOnlineMatch() && (!_onlineServerStarted || (_onlineTargetStartLocalMs > 0 && online.OnlineManager.localMonotonicMs() < _onlineTargetStartLocalMs)))
			return false;

		if (_inVSliceCountdownStart)
		{
			_pendingVSliceCountdownRetry = true;
			return false;
		}

		if(startedCountdown) {
		if (isOnlineMatch())
			{
				inCutscene = false;
				setOnScripts('inCutscene', false);
			}
			callOnScripts('onStartCountdown');
		if (isOnlineMatch())
			{
				inCutscene = false;
				setOnScripts('inCutscene', false);
			}
			return false;
		}

		seenCutscene = true;
		inCutscene = false;
		setOnScripts('seenCutscene', true);
		if (isOnlineMatch())
		{
			isStoryMode = false;
			setOnScripts('isStoryMode', false);
		}
		_onlineSilentCountdown = false;
		_onlineSuppressCountdownTicks = false;
		_onlineCountdownTicksFired = 0;
		var isOnlineLateJoin = isOnlineMatch() && (_onlinePendingLateSeekMs > 1200.0);
		var ret:Dynamic = callOnScripts('onStartCountdown', null, true);
		var scriptStoppedCountdown = (ret == LuaUtils.Function_Stop);
		var scriptSkippedCountdown = (skipCountdown == true);
		if (isOnlineMatch() && _onlineServerStarted && scriptStoppedCountdown)
		{
			// and always clear inCutscene so scripts calling setProperty('inCutscene', true) before Function_Stop
			ret = LuaUtils.Function_Continue;
			inCutscene = false;
			setOnScripts('inCutscene', false);
			dismissOnlinePreStartLoadingOverlays();
			if (FlxG.mouse != null) FlxG.mouse.visible = false;
			if (boyfriend != null && boyfriend.animation != null && boyfriend.animation.curAnim != null)
				boyfriend.animation.curAnim.paused = false;
			if (dad != null && dad.animation != null && dad.animation.curAnim != null)
				dad.animation.curAnim.paused = false;
		}
		if(ret != LuaUtils.Function_Stop) {
		if (isOnlineMatch())
			{
				if (!endingSong)
				{
					setOnlineWaitBannerVisible(false, false);
				}
				// keep leaderboard behind noteGroup after onCreatePost scripts run
				// (so mod HUD elements like knockout's cuphb at order 22 stay in front of notes)
				if (onlineLeaderboard != null && noteGroup != null)
				{
					var lbIdx:Int = members.indexOf(onlineLeaderboard);
					var ngIdx:Int = members.indexOf(noteGroup);
					if (lbIdx >= 0 && ngIdx >= 0 && lbIdx > ngIdx)
					{
						remove(onlineLeaderboard, true);
						insert(members.indexOf(noteGroup), onlineLeaderboard);
					}
				}
				// Keep the synchronized 5-beat online countdown so all peers hit beat 0 together.
				if (scriptSkippedCountdown)
				{
					_onlineSilentCountdown = true;
					_onlineSuppressCountdownTicks = true;
				}
				else if (isOnlineLateJoin)
				{
					_onlineSilentCountdown = true;
				}
				skipCountdown = false;
				if (!_onlineSuppressCountdownTicks)
					setOnScripts('skipCountdown', false);
			}
			if (skipCountdown || startOnTime > 0) skipArrowStartTween = true;

			canPause = true;
			var reuseStrums:Bool = _reuseStrumsOnCountdown;
			_reuseStrumsOnCountdown = false;
			if (strumLineNotes.length == 0)
			{
				generateStaticArrows(0);
				generateStaticArrows(1);
			}
			syncTouchHitboxColors(true);
			for (i in 0...playerStrums.length) {
				setOnScripts('defaultPlayerStrumX' + i, playerStrums.members[i].x);
				setOnScripts('defaultPlayerStrumY' + i, playerStrums.members[i].y);
			}
			captureOnlineBasePlayerStrumGlobals();
			for (i in 0...opponentStrums.length) {
				setOnScripts('defaultOpponentStrumX' + i, opponentStrums.members[i].x);
				setOnScripts('defaultOpponentStrumY' + i, opponentStrums.members[i].y);
				//if(ClientPrefs.data.middleScroll) opponentStrums.members[i].visible = false;
			}
			capturePortedBaseStrumX();
			initTurnCountdownWidget();
			initSoloEmoteWheel();

			startedCountdown = true;
		if (isOnlineMatch())
			{
				if (_onlineCountdownStartLocalMs <= 0)
					_onlineCountdownStartLocalMs = online.OnlineManager.localMonotonicMs();
				var elapsedSinceStartMs = Math.max(0.0, (online.OnlineManager.localMonotonicMs() - _onlineCountdownStartLocalMs) * playbackRate);
				Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset + elapsedSinceStartMs;
			}
			else
				Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
			setOnScripts('startedCountdown', true);
			callOnScripts('onCountdownStarted');
			if (backend.VSliceModCompat.isActive())
			{
		if (isOnlineMatch())
				{
					var onlineCdEv:Dynamic = { eventCanceled: false, cancelled: false, cancel: null, cancelEvent: null, stopPropagation: function() {} };
					onlineCdEv.cancel = function() { onlineCdEv.eventCanceled = true; onlineCdEv.cancelled = true; };
					onlineCdEv.cancelEvent = onlineCdEv.cancel;
					_inVSliceCountdownStart = true;
					callOnHScript('onCountdownStart', [onlineCdEv]);
					_inVSliceCountdownStart = false;
					if (onlineCdEv.eventCanceled == true)
						_onlineSilentCountdown = true;
					backend.VSliceModCompat.applyStageZOrder(this);
				}
				else
				{
				_vsliceCountdownStopped = false;
				var countdownEv:Dynamic = { eventCanceled: false, cancelled: false, cancel: null, cancelEvent: null, stopPropagation: null };
				countdownEv.cancel = function() { countdownEv.eventCanceled = true; countdownEv.cancelled = true; };
				countdownEv.cancelEvent = countdownEv.cancel;
				countdownEv.stopPropagation = function() {};
				_inVSliceCountdownStart = true;
				_pendingVSliceCountdownRetry = false;
				backend.VSliceModCompat.tryStartVSliceSongCutscene(this, countdownEv);
				callOnHScript('onCountdownStart', [countdownEv]);
				_inVSliceCountdownStart = false;
				if (!_vsliceHudVisCaptured && isVSliceSession())
				{
					_vsliceHudVisCaptured = true;
					_vsliceCdHealthBarVis = (healthBar != null) ? healthBar.visible : true;
					_vsliceCdHealthBarBgVis = (healthBar != null && healthBar.bg != null) ? healthBar.bg.visible : true;
					_vsliceCdScoreTxtVis = (scoreTxt != null) ? scoreTxt.visible : true;
				}
				if (countdownEv.eventCanceled == true && !inCutscene)
					backend.VSliceModCompat.replayKapiTrafficStartIfFinished(this);
				backend.VSliceModCompat.applyStageZOrder(this);
				if (countdownEv.eventCanceled == true)
				{
					if (_vsliceCountdownStopped)
					{
						// V-Slice pattern (e.g. Countdown.stopCountdown; PlayState.instance.isInCountdown = true;)
						// skip the 3-2-1-GO countdown and start the song immediately.
						_vsliceCountdownStopped = false;
						_pendingVSliceCountdownRetry = false;
						startedCountdown = true;
						setOnScripts('startedCountdown', true);
		if (isOnlineMatch())
						{
							_onlineSongZeroLocalMs = _onlineCountdownStartLocalMs;
							Conductor.songPosition = Conductor.offset + Math.max(0.0, (online.OnlineManager.localMonotonicMs() - _onlineSongZeroLocalMs) * playbackRate);
							startSong();
						}
						else
						{
							setSongTime(0);
						}
						return true;
					}
					if (startingSong)
					{
						_reuseStrumsOnCountdown = true;
						startedCountdown = false;
						setOnScripts('startedCountdown', false);
					}
					if (_pendingVSliceCountdownRetry)
					{
						_pendingVSliceCountdownRetry = false;
						return startCountdown();
					}
					return false;
				}
				_pendingVSliceCountdownRetry = false;
				}
			}

			var swagCounter = 0;
			if (startOnTime > 0) {
				clearNotesBefore(startOnTime);
				setSongTime(startOnTime - 350);
				return true;
			}
			else if (skipCountdown)
			{
		if (isOnlineMatch())
				{
					_onlineSongZeroLocalMs = _onlineCountdownStartLocalMs;
					Conductor.songPosition = Conductor.offset + Math.max(0.0, (online.OnlineManager.localMonotonicMs() - _onlineSongZeroLocalMs) * playbackRate);
					startSong();
					return true;
				}
				setSongTime(0);
				return true;
			}
		if (isOnlineMatch())
				_onlineSongZeroLocalMs = _onlineCountdownStartLocalMs + (Conductor.crochet * 5.0 / playbackRate);
			if (!isCameraOnForcedPos && vsliceCamFollowTween == null && !(backend.VSliceModCompat.isActive() && (_vsliceChartHasFocusEvents || _vsliceScriptOwnsCameraFollow)))
				moveCameraSection();

			startTimer = new FlxTimer().start(Conductor.crochet / 1000 / playbackRate, function(tmr:FlxTimer)
			{
				if (!_onlineSilentCountdown)
					characterBopper(tmr.loopsLeft);

				var introAssets:Map<String, Array<String>> = new Map<String, Array<String>>();
				var introImagesArray:Array<String> = switch(stageUI) {
					case "pixel": ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel'];
					case "normal": ["ready", "set" ,"go"];
					default: ['${uiPrefix}UI/ready${uiPostfix}', '${uiPrefix}UI/set${uiPostfix}', '${uiPrefix}UI/go${uiPostfix}'];
				}
				introAssets.set(stageUI, introImagesArray);

				var introAlts:Array<String> = introAssets.get(stageUI);
				var antialias = (ClientPrefs.data.antialiasing && !isPixelStage);
				var tick:Countdown = THREE;
				var vsCd = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.getActiveCountdownConfig() : null;
				var cdVidCam:FlxCamera = (isOnlineMatch() && _onlineSilentCountdown && online.OnlineManager.isFairPlayLockEnabled() && hasLocalNoteNearStart(2600.0))
					? getHighestCoveringVideoCamera(camHUD, true) : null;
				var showCdOverVid:Bool = (cdVidCam != null);
				if (showCdOverVid)
				{
					restoreLockedNoteCameras(cdVidCam);
					_onlineFairTempElevate = true;
				}
				var hideDefCd:Bool = ((vsCd != null && vsCd.hideDefaultSprites) || _onlineSilentCountdown || isNotesOnlyMode()) && !showCdOverVid;
				var cdCamOverride:FlxCamera = showCdOverVid ? camFairNotes : null;
				inline function playCdSound(stepIdx:Int, defaultName:String)
				{
					if (_onlineSilentCountdown) return;
					var played = false;
					if (vsCd != null && stepIdx >= 0 && stepIdx < vsCd.sounds.length && vsCd.sounds[stepIdx] != null)
					{
						var cSnd = Paths.returnSound('sounds/' + vsCd.sounds[stepIdx], null, true, false);
						if (cSnd != null) { FlxG.sound.play(cSnd, 0.6); played = true; }
					}
					if (!played)
					{
						var dSnd = Paths.returnSound('sounds/' + defaultName + introSoundsSuffix, null, true, false);
						if (dSnd != null) FlxG.sound.play(dSnd, 0.6);
					}
				}

				switch (swagCounter)
				{
					case 0:
						playCdSound(0, 'intro3');
						tick = THREE;
					case 1:
						if (!hideDefCd) countdownReady = createCountdownSprite(introAlts[0], antialias, cdCamOverride);
						playCdSound(1, 'intro2');
						tick = TWO;
					case 2:
						if (!hideDefCd) countdownSet = createCountdownSprite(introAlts[1], antialias, cdCamOverride);
						playCdSound(2, 'intro1');
						tick = ONE;
					case 3:
						if (!hideDefCd) countdownGo = createCountdownSprite(introAlts[2], antialias, cdCamOverride);
						playCdSound(3, 'introGo');
						tick = GO;
					case 4:
						tick = START;
				}

				if(!skipArrowStartTween)
				{
					notes.forEachAlive(function(note:Note) {
						var isLocal:Bool = isLocalNote(note);
						if (!isLocal && isBlazinForcedMiddleScroll())
						{
							note.visible = false;
							note.alpha = 0;
						}
						else if(ClientPrefs.data.opponentStrums || isVSliceMobile() || isLocal)
						{
							note.copyAlpha = false;
							note.alpha = note.multAlpha;
							if(isEffectiveMiddleScroll() && !isLocal)
								note.alpha *= 0.35;
							if(isVSliceMobile() && !isLocal)
								note.visible = false;
						}
					});
				}

				if (!_onlineSuppressCountdownTicks && swagCounter >= _onlineCountdownTicksFired)
				{
					_onlineCountdownTicksFired = swagCounter + 1;
					dispatchCountdownTickCallbacks(tick, swagCounter);
				}

				swagCounter += 1;
			}, 5);
		}
		return true;
	}

	function dispatchCountdownTickCallbacks(tick:Countdown, counter:Int)
	{
		stagesFunc(function(stage:BaseStage) stage.countdownTick(tick, counter));
		callOnLuas('onCountdownTick', [counter]);
		callOnHScript('onCountdownTick', [tick, counter]);
		if (backend.VSliceModCompat.isActive())
		{
			if (counter >= 0 && counter <= 3)
			{
				var stepEv:Dynamic = {step: counter, eventCanceled: false, cancel: function() {}};
				callOnHScript('onCountdownStep', [stepEv]);
			}
			else if (counter == 4)
			{
				var endEv:Dynamic = {eventCanceled: false, cancel: function() {}};
				callOnHScript('onCountdownEnd', [endEv]);
			}
		}
	}

	function flushRemainingOnlineCountdownTicks()
	{
		if (!isOnlineMatch() || _onlineSuppressCountdownTicks || _onlineCountdownTicksFired >= 5) return;
		while (_onlineCountdownTicksFired < 5)
		{
			var idx:Int = _onlineCountdownTicksFired;
			_onlineCountdownTicksFired = idx + 1;
			var tick:Countdown = switch (idx) {
				case 0: THREE;
				case 1: TWO;
				case 2: ONE;
				case 3: GO;
				default: START;
			};
			dispatchCountdownTickCallbacks(tick, idx);
		}
	}

	inline private function createCountdownSprite(image:String, antialias:Bool, ?camOverride:FlxCamera = null):FlxSprite
	{
		var spr = new FlxSprite().loadGraphic(Paths.image(image));
		spr.cameras = [camOverride != null ? camOverride : camHUD];
		spr.scrollFactor.set();
		spr.updateHitbox();

		if (PlayState.isPixelStage)
			spr.setGraphicSize(Std.int(spr.width * daPixelZoom));

		spr.updateHitbox();
		spr.x = (getHudWidth() - spr.width) * 0.5;
		spr.y = (FlxG.height - spr.height) * 0.5;
		spr.antialiasing = antialias;
		insert(members.indexOf(noteGroup), spr);
		FlxTween.tween(spr, {/*y: spr.y + 100,*/ alpha: 0}, Conductor.crochet / 1000, {
			ease: FlxEase.cubeInOut,
			onComplete: function(twn:FlxTween)
			{
				remove(spr);
				spr.destroy();
			}
		});
		return spr;
	}

	public function addBehindGF(obj:FlxBasic)
	{
		insert(members.indexOf(gfGroup), obj);
	}
	public function addBehindBF(obj:FlxBasic)
	{
		insert(members.indexOf(boyfriendGroup), obj);
	}
	public function addBehindDad(obj:FlxBasic)
	{
		insert(members.indexOf(dadGroup), obj);
	}

	public function clearNotesBefore(time:Float)
	{
		var i:Int = unspawnNotes.length - 1;
		while (i >= 0) {
			var daNote:Note = unspawnNotes[i];
			if(daNote == null)
			{
				--i;
				continue;
			}
			if(daNote.strumTime - 350 < time)
			{
				daNote.active = false;
				daNote.visible = false;
				daNote.ignoreNote = true;

				daNote.kill();
				unspawnNotes.remove(daNote);
				daNote.destroy();
			}
			--i;
		}

		i = notes.length - 1;
		while (i >= 0) {
			var daNote:Note = notes.members[i];
			if(daNote == null)
			{
				--i;
				continue;
			}
			if(daNote.strumTime - 350 < time)
			{
				daNote.active = false;
				daNote.visible = false;
				daNote.ignoreNote = true;
				invalidateNote(daNote);
			}
			--i;
		}
	}

	// fun fact: Dynamic Functions can be overriden by just doing this
	// `updateScore = function(miss:Bool = false) { ... }
	// its like if it was a variable but its just a function!
	// cool right? -Crow
	public dynamic function updateScore(miss:Bool = false, scoreBop:Bool = true)
	{
		var ret:Dynamic = callOnScripts('preUpdateScore', [miss], true);
		if (ret == LuaUtils.Function_Stop)
			return;

		updateScoreText();
		if (!miss && !cpuControlled && scoreBop)
			doScoreBop();

		callOnScripts('onUpdateScore', [miss]);
	}

	public dynamic function updateScoreText()
	{
		if (ClientPrefs.data.vsliceHud)
		{
			var displayScore = Math.round(lerpScore);
			_lastVSliceDispScore = displayScore;
			var nextVsTxt = 'Score: ' + FlxStringUtil.formatMoney(displayScore, false, true);
			if (scoreTxt != null && scoreTxt.exists && scoreTxt.alive && scoreTxt.text != nextVsTxt) scoreTxt.text = nextVsTxt;
			return;
		}

		var str:String = Language.getPhrase('rating_$ratingName', ratingName);
		if(totalPlayed != 0)
		{
			var percent:Float = CoolUtil.floorDecimal(ratingPercent * 100, 2);
			str += ' (${percent}%) - ' + Language.getPhrase(ratingFC);
		}

		var tempScore:String;
		if(!instakillOnMiss) tempScore = Language.getPhrase('score_text', 'Score: {1} | Misses: {2} | Rating: {3}', [songScore, songMisses, str]);
		else tempScore = Language.getPhrase('score_text_instakill', 'Score: {1} | Rating: {2}', [songScore, str]);
		if (scoreTxt != null && scoreTxt.exists && scoreTxt.alive && scoreTxt.text != tempScore) scoreTxt.text = tempScore;
	}

	public dynamic function fullComboFunction()
	{
		var sicks:Int = ratingsData[0].hits;
		var goods:Int = ratingsData[1].hits;
		var bads:Int = ratingsData[2].hits;
		var shits:Int = ratingsData[3].hits;

		ratingFC = "";
		if(songMisses == 0)
		{
			if (bads > 0 || shits > 0) ratingFC = 'FC';
			else if (goods > 0) ratingFC = 'GFC';
			else if (sicks > 0) ratingFC = 'SFC';
		}
		else {
			if (songMisses < 10) ratingFC = 'SDCB';
			else ratingFC = 'Clear';
		}
	}

	public function doScoreBop() {
		if(!ClientPrefs.data.scoreZoom || scoreTxt == null || !scoreTxt.exists || !scoreTxt.alive || scoreTxt.scale == null)
			return;

		if(scoreTxtTween != null)
			scoreTxtTween.cancel();

		scoreTxt.scale.x = 1.075;
		scoreTxt.scale.y = 1.075;
		scoreTxtTween = FlxTween.tween(scoreTxt.scale, {x: 1, y: 1}, 0.2, {
			onComplete: function(twn:FlxTween) {
				scoreTxtTween = null;
			}
		});
	}

	public function setSongTime(time:Float)
	{
		var targetMs = Math.max(0.0, time - Conductor.offset);
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.pause();
			FlxG.sound.music.play(true, targetMs);
			#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
		}

		if (vocals != null)
		{
			if (vocals.length > 0 && targetMs < vocals.length)
			{
				vocals.play(true, targetMs);
				#if FLX_PITCH vocals.pitch = playbackRate; #end
			}
			else vocals.pause();
		}

		if (opponentVocals != null)
		{
			if (opponentVocals.length > 0 && targetMs < opponentVocals.length)
			{
				opponentVocals.play(true, targetMs);
				#if FLX_PITCH opponentVocals.pitch = playbackRate; #end
			}
			else opponentVocals.pause();
		}
		syncKeepPitch();
		Conductor.songPosition = time;
	}

	public function startNextDialogue() {
		dialogueCount++;
		callOnScripts('onNextDialogue', [dialogueCount]);
	}

	public function skipDialogue() {
		callOnScripts('onSkipDialogue', [dialogueCount]);
	}

	var _usingFallbackSongLength:Bool = false;

	function computeChartDurationMs():Float
	{
		var maxMs = 15000.0;
		if (SONG != null && SONG.notes != null)
		{
			for (sec in SONG.notes)
			{
				if (sec == null || sec.sectionNotes == null) continue;
				for (n in sec.sectionNotes)
				{
					if (n != null && n.length >= 2)
					{
						var t:Float = Std.parseFloat(Std.string(n[0]));
						var sus:Float = (n.length >= 3 && n[2] != null) ? Std.parseFloat(Std.string(n[2])) : 0.0;
						if (!Math.isNaN(t))
						{
							var endT = t + (Math.isNaN(sus) || sus < 0 ? 0.0 : sus) + 2500.0;
							if (endT > maxMs) maxMs = endT;
						}
					}
				}
			}
		}
		if (unspawnNotes != null)
		{
			for (un in unspawnNotes)
			{
				if (un != null && un.strumTime + un.sustainLength + 2500.0 > maxMs)
					maxMs = un.strumTime + un.sustainLength + 2500.0;
			}
		}
		return maxMs;
	}

	private function syncAutoABotShader()
	{
		if (_autoABot == null || _autoABotShaderSynced || gf == null || gf.shader == null)
			return;
		_autoABotShaderSynced = true;
		if (_autoABot.isPixel)
		{
			var adj = new backend.VSliceModCompat.VSliceAdjustColorShader();
			adj.hue = -10;
			adj.saturation = -23;
			adj.brightness = -66;
			adj.contrast = 24;
			for (s in [_autoABot.pxBody, _autoABot.pxBack, _autoABot.pxHead])
				if (s != null) s.shader = adj;
			if (_autoABot.vizSprites != null)
				for (v in _autoABot.vizSprites)
					if (v != null) v.shader = adj;
			if (_autoABot.pxSpeaker != null)
			{
				var spkSh = new backend.VSliceModCompat.VSliceDropShadowShader();
				spkSh.setAdjustColor(-66, -10, 24, -23);
				spkSh.angle = 90;
				spkSh.color = 0xFF52351d;
				spkSh.distance = 5;
				spkSh.threshold = 1;
				spkSh.attachedSprite = _autoABot.pxSpeaker;
				spkSh.loadAltMask('weeb/erect/masks/aBotPixelSpeaker_mask');
				spkSh.maskThreshold = 0;
				spkSh.useAltMask = true;
				_autoABot.pxSpeaker.shader = spkSh;
				spkSh.updateFrameInfo(_autoABot.pxSpeaker.frame);
			}
		}
		else
		{
			var gfIsTankNene = (gf.curCharacter == 'nene-tankmen' || gf.curCharacter == 'otis-speaker');
			backend.VSliceModCompat.applyABotPartnerShader(
				gf.shader,
				[_autoABot.speaker, _autoABot.darkSpeaker, _autoABot.bg, _autoABot.eyes, _autoABot.eyeBg],
				_autoABot.vizSprites,
				gfIsTankNene
			);
		}
	}

	function startSong()
	{
		if (isOnlineMatch() && !_onlineServerStarted)
			return;
		if (isOnlineMatch() && !endingSong)
		{
			inCutscene = false;
			setOnScripts('inCutscene', false);
			setOnlineWaitBannerVisible(false, true);
			flushRemainingOnlineCountdownTicks();
		}

		startingSong = false;
		_usingFallbackSongLength = false;

		@:privateAccess
		var hasValidInst:Bool = (inst != null && inst._sound != null);
		if (hasValidInst)
		{
			@:privateAccess
			FlxG.sound.playMusic(inst._sound, 1, false);
			#if FLX_PITCH if (FlxG.sound.music != null) FlxG.sound.music.pitch = playbackRate; #end
		}

		if (_autoABot != null)
		{
			if (FlxG.sound.music != null)
				_autoABot.snd = FlxG.sound.music;
			syncAutoABotShader();
		}

		if (hasValidInst && FlxG.sound.music != null && FlxG.sound.music.length >= 1500)
		{
			FlxG.sound.music.onComplete = finishSong.bind();
			songLength = FlxG.sound.music.length;
		}
		else
		{
			_usingFallbackSongLength = true;
			if (FlxG.sound.music != null) FlxG.sound.music.onComplete = null;
			var vLen:Float = (vocals != null && vocals.length >= 1500) ? vocals.length : ((opponentVocals != null && opponentVocals.length >= 1500) ? opponentVocals.length : 0.0);
			songLength = vLen >= 1500 ? vLen : computeChartDurationMs();
		}
		if (online.competitive.CompetitiveReplay.activeRecorder != null)
		{
			var realCompLen = Std.int(Math.max(songLength, computeChartDurationMs()));
			if (realCompLen > online.competitive.CompetitiveReplay.activeRecorder.lengthMs)
				online.competitive.CompetitiveReplay.activeRecorder.lengthMs = realCompLen;
		}

		if (isOnlineMatch())
		{
			_onlineEarlyClockStage = 0;
			_onlineClockSyncTimer = 0;
			_onlineInitialClockSnapped = false;
			var lateSeek:Float = _onlinePendingLateSeekMs;
			_onlinePendingLateSeekMs = 0;
			var startMs:Float = (lateSeek > 1200.0)
				? Math.min(Math.max(0.0, songLength - 500.0), lateSeek)
				: ((_onlineSongZeroLocalMs > 0)
					? Math.max(0.0, Math.min(2500.0, (online.OnlineManager.localMonotonicMs() - _onlineSongZeroLocalMs) * playbackRate))
					: 0.0);
			if (lateSeek > 1200.0)
				_onlineSongZeroLocalMs = online.OnlineManager.localMonotonicMs() - (startMs / Math.max(0.1, playbackRate));
			if (!_usingFallbackSongLength && FlxG.sound.music != null)
			{
				if (startMs > 2.0 && startMs < FlxG.sound.music.length - 50)
					FlxG.sound.music.time = startMs;
				#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
			}
			if (vocals != null)
			{
				if (startMs < vocals.length)
				{
					vocals.play(true, startMs);
					#if FLX_PITCH vocals.pitch = playbackRate; #end
				}
				else vocals.pause();
			}
			if (opponentVocals != null)
			{
				if (startMs < opponentVocals.length)
				{
					opponentVocals.play(true, startMs);
					#if FLX_PITCH opponentVocals.pitch = playbackRate; #end
				}
				else opponentVocals.pause();
			}
			Conductor.songPosition = startMs + Conductor.offset;
		}
		else
		{
			var startSeekMs = Math.max(0.0, startOnTime - 500.0);
			if (!_usingFallbackSongLength && startSeekMs > 0.0)
			{
				setSongTime(startSeekMs + Conductor.offset);
			}
			else
			{
				if (vocals != null && vocals.length > 0)
				{
					vocals.play(true, 0);
					#if FLX_PITCH vocals.pitch = playbackRate; #end
				}
				if (opponentVocals != null && opponentVocals.length > 0)
				{
					opponentVocals.play(true, 0);
					#if FLX_PITCH opponentVocals.pitch = playbackRate; #end
				}
				Conductor.songPosition = Conductor.offset;
			}
		}
		startOnTime = 0;
		syncKeepPitch();

		if (backend.VSliceModCompat.isActive() && FlxG.sound.music != null)
		{
			var subSlug:String = backend.VSliceModCompat.getActiveSongId(SONG != null ? SONG.song : songName);
			if (subSlug != null && subSlug.length > 0)
			{
				var lyricKey = 'songs/' + subSlug + '/subtitles/song-lyrics';
				var srtResolved:String = backend.VSliceModCompat.VSlicePaths.srt(lyricKey);
				if (backend.VSliceModCompat.VSliceAssets.exists(srtResolved))
					backend.VSliceModCompat.getSubtitlesProxy(this).assignSubtitles(lyricKey, FlxG.sound.music);
			}
		}

		if(paused) {
			//trace('Oopsie doopsie! Paused sound');
			if (FlxG.sound.music != null) FlxG.sound.music.pause();
			vocals.pause();
			opponentVocals.pause();
		}

		stagesFunc(function(stage:BaseStage) stage.startSong());

		FlxTween.tween(timeBar, {alpha: 1}, 0.5, {ease: FlxEase.circOut});
		FlxTween.tween(timeTxt, {alpha: 1}, 0.5, {ease: FlxEase.circOut});

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence (with Time Left)
		if(autoUpdateRPC)
		{
			var iconName:String = (cne != null && cne.iconP2 != null) ? cne.iconP2.curCharacter : (iconP2 != null ? iconP2.getCharacter() : 'face');
			DiscordClient.changePresence(detailsText, formatDiscordSongState(SONG.song, storyDifficultyText), iconName, true, songLength);
		}
		#end
		setOnScripts('songLength', songLength);
		if (gf != null && gf.vsliceNeneSpeaker != null)
			gf.vsliceNeneSpeaker.onSongStart();
		callOnScripts('onSongStart');
		if (isVSliceSession() && lastStepHit < 0 && !startingSong)
		{
			curStep = 0;
			curBeat = 0;
			setOnScripts('curStep', 0);
			setOnScripts('curBeat', 0);
			stepHit();
		}
	}

	private var noteTypes:Array<String> = [];
	private var eventsPushed:Array<String> = [];
	private var totalColumns: Int = 4;

	private function generateSong()
	{
		totalColumns = backend.ManiaUtil.getKeyCount(SONG);
		keysArray = backend.ManiaUtil.getKeysArray(backend.ManiaUtil.getMania(SONG));
		songSpeed = PlayState.SONG.speed;
		songSpeedType = ClientPrefs.getGameplaySetting('scrolltype');
		switch(songSpeedType)
		{
			case "multiplicative":
				songSpeed = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed');
			case "constant":
				songSpeed = ClientPrefs.getGameplaySetting('scrollspeed');
		}

		var songData = SONG;
		Conductor.bpm = songData.bpm;

		curSong = songData.song;

		var diffName:String = Difficulty.getString(false);
		var diffLow:String = (diffName != null) ? diffName.trim().toLowerCase() : '';
		if (Song.chartPath != null && Song.chartPath.length > 0)
		{
			var cpLow = Song.chartPath.toLowerCase();
			if (cpLow.endsWith('-nightmare.json') && diffLow != 'nightmare') diffName = 'nightmare';
			else if (cpLow.endsWith('-erect.json') && diffLow != 'erect') diffName = 'erect';
		}
		else if ((diffLow == '' || diffLow == 'easy' || diffLow == 'normal' || diffLow == 'hard') && songData.stage != null && songData.stage.endsWith('Erect'))
		{
			diffName = 'erect';
		}
		var fallbackAudioMod:String = (chartingMode && states.editors.ChartingState.audioFallbackMod != null) ? states.editors.ChartingState.audioFallbackMod : null;
		vocals = new FlxSound();
		opponentVocals = new FlxSound();
		try
		{
			if (songData.needsVoices)
			{
				// Never let an equipped custom skin's vocals_file clobber the song's own vocal track lookup
				var bfVocalsFile:String = _onlineBfSkinApplied ? '' : boyfriend.vocalsFile;
				var playerPostfix:String = (bfVocalsFile == null || bfVocalsFile.length < 1) ? 'Player' : bfVocalsFile;
				var playerVocals = Paths.voicesForDifficulty(songData.song, playerPostfix, diffName);
				if (playerVocals == null) playerVocals = Paths.voicesForDifficulty(songData.song, null, diffName);
				if (playerVocals == null && fallbackAudioMod != null && fallbackAudioMod != Mods.currentModDirectory)
				{
					var prevMod:String = Mods.currentModDirectory;
					Mods.currentModDirectory = fallbackAudioMod;
					playerVocals = Paths.voicesForDifficulty(songData.song, playerPostfix, diffName);
					if (playerVocals == null) playerVocals = Paths.voicesForDifficulty(songData.song, null, diffName);
					Mods.currentModDirectory = prevMod;
				}
				var activeVtAudio:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
				var skipBaseVoiceFallback = (backend.VSliceModCompat.isActive() && activeVtAudio.length > 0 && activeVtAudio != 'default'
					&& activeVtAudio != 'erect' && activeVtAudio != 'nightmare');
				var resolvedPlayerVocals = (playerVocals != null) ? playerVocals : (skipBaseVoiceFallback ? null : Paths.voices(songData.song));
				if (resolvedPlayerVocals == null && fallbackAudioMod != null && backend.CNECompact.isActive())
					resolvedPlayerVocals = backend.CNECompact.resolveEditorAudio(songData.song, false, playerPostfix, diffName, !skipBaseVoiceFallback, fallbackAudioMod);
				if (resolvedPlayerVocals != null)
					vocals.loadEmbedded(resolvedPlayerVocals);
				
				var dadVocalsFile:String = _onlineDadSkinApplied ? '' : dad.vocalsFile;
				var oppPostfix:String = (dadVocalsFile == null || dadVocalsFile.length < 1) ? 'Opponent' : dadVocalsFile;
				var oppVocals = Paths.voicesForDifficulty(songData.song, oppPostfix, diffName);
				if (oppVocals == null && fallbackAudioMod != null && fallbackAudioMod != Mods.currentModDirectory)
				{
					var prevMod:String = Mods.currentModDirectory;
					Mods.currentModDirectory = fallbackAudioMod;
					oppVocals = Paths.voicesForDifficulty(songData.song, oppPostfix, diffName);
					Mods.currentModDirectory = prevMod;
				}
				if (oppVocals == null && fallbackAudioMod != null && backend.CNECompact.isActive())
					oppVocals = backend.CNECompact.resolveEditorAudio(songData.song, false, oppPostfix, diffName, false, fallbackAudioMod);
				if (oppVocals != null) opponentVocals.loadEmbedded(oppVocals);
				backend.DebugTrace.code('PS:VOCALS', 'p=' + Math.round(vocals.length) + ' o=' + Math.round(opponentVocals.length) + ' pf=' + playerPostfix + ' opf=' + oppPostfix);
			}
		}
		catch (e:Dynamic) {}

		#if FLX_PITCH
		vocals.pitch = playbackRate;
		opponentVocals.pitch = playbackRate;
		#end
		FlxG.sound.list.add(vocals);
		FlxG.sound.list.add(opponentVocals);

		inst = new FlxSound();
		try
		{
			var resolvedInst = Paths.instForDifficulty(songData.song, diffName);
			if (resolvedInst == null && Song.loadedSongName != null && Song.loadedSongName.length > 0 && Song.loadedSongName != songData.song)
				resolvedInst = Paths.instForDifficulty(Song.loadedSongName, diffName);
			if (resolvedInst == null && fallbackAudioMod != null && fallbackAudioMod != Mods.currentModDirectory)
			{
				var prevMod:String = Mods.currentModDirectory;
				Mods.currentModDirectory = fallbackAudioMod;
				resolvedInst = Paths.instForDifficulty(songData.song, diffName);
				if (resolvedInst == null && Song.loadedSongName != null && Song.loadedSongName.length > 0 && Song.loadedSongName != songData.song)
					resolvedInst = Paths.instForDifficulty(Song.loadedSongName, diffName);
				Mods.currentModDirectory = prevMod;
			}
			if (resolvedInst == null && backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeSongSlug != null && backend.VSliceModCompat.activeSongSlug.length > 0)
				resolvedInst = backend.VSliceModCompat.resolveAudio(backend.VSliceModCompat.activeSongSlug, true, null, diffName);
			if (resolvedInst == null && fallbackAudioMod != null && backend.CNECompact.isActive())
				resolvedInst = backend.CNECompact.resolveEditorAudio(songData.song, true, null, diffName, true, fallbackAudioMod);
			if (resolvedInst != null)
				inst.loadEmbedded(resolvedInst);
		}
		catch (e:Dynamic) {}
		FlxG.sound.list.add(inst);

		vsliceSustainTrails = new FlxTypedGroup<VSliceSustainTrail>();
		if (camHUD != null) vsliceSustainTrails.cameras = [camHUD];
		var strumIdx:Int = noteGroup.members.indexOf(strumLineNotes);
		if (strumIdx >= 0)
			noteGroup.insert(strumIdx, vsliceSustainTrails);
		else
			noteGroup.add(vsliceSustainTrails);

		notes = new FlxTypedGroup<Note>();
		noteGroup.add(notes);
		vwooshNoteGroup = new FlxTypedGroup<Note>();
		noteGroup.add(vwooshNoteGroup);

		vsliceHoldCovers = new FlxTypedGroup<VSliceHoldCover>();
		noteGroup.add(vsliceHoldCovers);

		populateNotesAndEvents(songData, true);
	}

	private function populateNotesAndEvents(songData:SwagSong, emitNoteTypes:Bool = true)
	{
		var totalColumns:Int = backend.ManiaUtil.getKeyCount(songData);
		var songName = Paths.formatToSongPath(songData.song);
		try
		{
			var diffLower = Difficulty.getString().toLowerCase();
			var isErectDiff = (diffLower == 'erect' || diffLower == 'nightmare');
			var eventsChart:SwagSong = null;
			if (isErectDiff)
			{
				eventsChart = Song.getChart('events-' + diffLower, songName);
				if (eventsChart == null && diffLower == 'nightmare')
					eventsChart = Song.getChart('events-erect', songName);
				if (eventsChart == null && (!backend.VSliceModCompat.isActive() || (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)))
					eventsChart = Song.getChart('events', songName);
			}
			else
			{
				eventsChart = Song.getChart('events', songName);
			}
			if(eventsChart != null)
				for (event in eventsChart.events) //Event Notes
					for (i in 0...event[1].length)
						makeEvent(event, i, emitNoteTypes);
		}
		catch(e:Dynamic) {}

		var oldNote:Note = null;
		var sectionsData:Array<SwagSection> = songData.notes;
		var ghostNotesCaught = 0;
		var daBpm:Float = Conductor.bpm;

		// In Online Multiplayer, if one side has 0 playable notes while the other side has >= 1 note,
		// duplicate the notes onto the empty side so both sides play an identical 1:1 duet on their own strumlines
		if (isOnlineMatch() && !_onlineIsDuetMirrored && sectionsData != null)
		{
			var rawBfNotes = 0;
			var rawDadNotes = 0;
			for (sec in sectionsData)
			{
				if (sec == null || sec.sectionNotes == null) continue;
				for (sn in sec.sectionNotes)
				{
					if (sn == null || sn.length < 2) continue;
					var col = Std.int(sn[1]);
					if (col < 0) continue;
					var nt:String = (sn.length > 3 && sn[3] != null) ? (!Std.isOfType(sn[3], String) ? Note.defaultNoteTypes[sn[3]] : Std.string(sn[3])) : '';
					var ntLow:String = nt != null ? nt.toLowerCase() : '';
					if (ntLow == 'hurt note' || ntLow.indexOf('mine') >= 0) continue;
					if (col < totalColumns) rawBfNotes++;
					else if (col < totalColumns * 2) rawDadNotes++;
				}
			}
			if ((rawDadNotes == 0 && rawBfNotes > 0) || (rawBfNotes == 0 && rawDadNotes > 0))
			{
				_onlineIsDuetMirrored = true;
				var copyFromBf = (rawDadNotes == 0);
				for (sec in sectionsData)
				{
					if (sec == null || sec.sectionNotes == null) continue;
					var additions:Array<Array<Dynamic>> = [];
					for (sn in sec.sectionNotes)
					{
						if (sn == null || sn.length < 2) continue;
						var col = Std.int(sn[1]);
						if (col < 0) continue;
						var isBfCol = (col < totalColumns);
						if (isBfCol == copyFromBf)
						{
							var mirrored:Array<Dynamic> = sn.copy();
							mirrored[1] = isBfCol ? (col + totalColumns) : (col - totalColumns);
							additions.push(mirrored);
						}
					}
					for (addN in additions) sec.sectionNotes.push(addN);
				}
			}
		}
	
		var ghostNoteBuckets:Map<String, Array<Note>> = new Map();
		inline function ghostBucketKey(col:Int, mustHit:Bool, nt:String, tFloor:Int):String
			return col + '|' + (mustHit ? '1' : '0') + '|' + nt + '|' + tFloor;
		inline function addGhostBucket(n:Note):Void
		{
			var k:String = ghostBucketKey(n.noteData, n.mustPress, n.noteType, Math.floor(n.strumTime));
			var arr:Array<Note> = ghostNoteBuckets.get(k);
			if (arr == null)
			{
				arr = [];
				ghostNoteBuckets.set(k, arr);
			}
			arr.push(n);
		}
		inline function removeGhostBucket(n:Note):Void
		{
			var k:String = ghostBucketKey(n.noteData, n.mustPress, n.noteType, Math.floor(n.strumTime));
			var arr:Array<Note> = ghostNoteBuckets.get(k);
			if (arr != null) arr.remove(n);
		}

		if (sectionsData != null)
		for (section in sectionsData)
		{
			if (section == null || section.sectionNotes == null)
				continue;
			if (section.changeBPM != null && section.changeBPM && section.bpm != null && daBpm != section.bpm)
				daBpm = section.bpm;

			for (i in 0...section.sectionNotes.length)
			{
				var songNotes: Array<Dynamic> = section.sectionNotes[i];
				if (songNotes == null || songNotes.length < 2)
					continue;
				var spawnTime: Float = songNotes[0];
				var noteColumn = Std.int(songNotes[1] % totalColumns);
				var holdLength: Float = (songNotes.length > 2 && songNotes[2] != null) ? songNotes[2] : 0.0;
				var noteType: String = (songNotes.length > 3 && songNotes[3] != null)
					? (!Std.isOfType(songNotes[3], String) ? Note.defaultNoteTypes[songNotes[3]] : songNotes[3])
					: '';
				if (Math.isNaN(holdLength))
					holdLength = 0.0;

				var gottaHitNote = (songNotes[1] < totalColumns);

				if (i != 0) {
					// CLEAR ANY POSSIBLE GHOST NOTES (O(1) bucket lookup matching original tolerance)
					var tBase:Int = Math.floor(spawnTime);
					for (off in -1...2)
					{
						var bucket:Array<Note> = ghostNoteBuckets.get(ghostBucketKey(noteColumn, gottaHitNote, noteType, tBase + off));
						if (bucket == null || bucket.length == 0) continue;
						var bi:Int = bucket.length - 1;
						while (bi >= 0)
						{
							var evilNote:Note = bucket[bi--];
							if (evilNote == null) continue;
							if (Math.abs(spawnTime - evilNote.strumTime) < flixel.math.FlxMath.EPSILON)
							{
								if (evilNote.tail.length > 0)
									for (tail in evilNote.tail)
									{
										removeGhostBucket(tail);
										tail.destroy();
										unspawnNotes.remove(tail);
									}
								removeGhostBucket(evilNote);
								evilNote.destroy();
								unspawnNotes.remove(evilNote);
								ghostNotesCaught++;
							}
						}
					}
				}

				var swagNote = new Note(spawnTime, noteColumn, oldNote);
				var isAlt = section.altAnim && !gottaHitNote;
				swagNote.gfNote = (section.gfSection && gottaHitNote == section.mustHitSection);
				swagNote.animSuffix = isAlt ? "-alt" : "";
				swagNote.mustPress = gottaHitNote;
				swagNote.sustainLength = holdLength;
				swagNote.noteType = noteType;
				if (songNotes.length > 4 && songNotes[4] != null)
					swagNote.extraData.set('_vsliceParams', songNotes[4]);
	
				swagNote.scrollFactor.set();
				unspawnNotes.push(swagNote);
				addGhostBucket(swagNote);

				var curStepCrochet = 60 / daBpm * 1000 / 4.0;
				var roundSus = Math.round(swagNote.sustainLength / curStepCrochet);
				if(roundSus > 0)
				{
					for (susNote in 0...roundSus)
					{
						oldNote = unspawnNotes[Std.int(unspawnNotes.length - 1)];

						var sustainNote = new Note(spawnTime + (curStepCrochet * susNote), noteColumn, oldNote, true);
						sustainNote.animSuffix = swagNote.animSuffix;
						sustainNote.mustPress = swagNote.mustPress;
						sustainNote.gfNote = swagNote.gfNote;
						sustainNote.noteType = swagNote.noteType;
						if (songNotes.length > 4 && songNotes[4] != null)
							sustainNote.extraData.set('_vsliceParams', songNotes[4]);
						sustainNote.scrollFactor.set();
						sustainNote.parent = swagNote;
						unspawnNotes.push(sustainNote);
						addGhostBucket(sustainNote);
						swagNote.tail.push(sustainNote);

						sustainNote.correctionOffset = swagNote.height / 2;
						if(!PlayState.isPixelStage)
						{
							if(oldNote.isSustainNote)
							{
								oldNote.scale.y *= Note.SUSTAIN_SIZE / oldNote.frameHeight;
								oldNote.scale.y /= playbackRate;
								oldNote.resizeByRatio(curStepCrochet / Conductor.stepCrochet);
							}

							if(isEffectiveDownScroll())
								sustainNote.correctionOffset = 0;
						}
						else if(oldNote.isSustainNote)
						{
							oldNote.scale.y /= playbackRate;
							oldNote.resizeByRatio(curStepCrochet / Conductor.stepCrochet);
						}

						var isLocalSustain:Bool = isLocalNote(sustainNote);
						if (isLocalSustain) sustainNote.x += getHudWidth() / 2; // general offset
						else
						{
							if(isVSliceMobile() || isBlazinForcedMiddleScroll())
								sustainNote.visible = false;
							else if(isEffectiveMiddleScroll())
							{
								var midSplit:Int = (totalColumns == 4) ? 1 : (Math.floor(totalColumns / 2) - 1);
								sustainNote.x += 310;
								if(noteColumn > midSplit) //Up and Right
									sustainNote.x += getHudWidth() / 2 + 25;
							}
						}
					}
				}

				var isLocalTap:Bool = isLocalNote(swagNote);
				if (isLocalTap)
				{
					swagNote.x += getHudWidth() / 2; // general offset
				}
				else
				{
					if(isVSliceMobile() || isBlazinForcedMiddleScroll())
						swagNote.visible = false;
					else if(isEffectiveMiddleScroll())
					{
						var midSplit:Int = (totalColumns == 4) ? 1 : (Math.floor(totalColumns / 2) - 1);
						swagNote.x += 310;
						if(noteColumn > midSplit) //Up and Right
						{
							swagNote.x += getHudWidth() / 2 + 25;
						}
					}
				}
				if(emitNoteTypes && !noteTypes.contains(swagNote.noteType))
					noteTypes.push(swagNote.noteType);

				oldNote = swagNote;
			}
		}
		trace('["${SONG.song.toUpperCase()}" CHART INFO]: Ghost Notes Cleared: $ghostNotesCaught');
		for (event in songData.events) //Event Notes
			for (i in 0...event[1].length)
				makeEvent(event, i, emitNoteTypes);

		unspawnNotes.sort(sortByTime);
		if (isOnlineMatch())
		{
			onlineBfNoteCount = 0;
			onlineDadNoteCount = 0;
			for (n in unspawnNotes)
			{
				if (n == null || n.isSustainNote || n.ignoreNote || n.hitCausesMiss) continue;
				if (n.mustPress) onlineBfNoteCount++;
				else onlineDadNoteCount++;
			}

			onlineForcedSingleSide = 0;
			onlineScoreMult = 1.0;
			onlineScoreAccum = 0.0;

			var roomSideMode:String = online.OnlineManager.getRoomSideMode();
			if (roomSideMode == 'bf' && onlineBfNoteCount > 0)
			{
				// host-forced duet right (BF): everyone plays the right side
				onlineForcedSingleSide = 1;
			}
			else if (roomSideMode == 'dad' && onlineDadNoteCount > 0)
			{
				// host-forced duet left (Dad): everyone plays the left side
				onlineForcedSingleSide = -1;
			}
			else if (onlineDadNoteCount == 0 && onlineBfNoteCount > 0)
			{
				// bF-only chart: everyone plays the right side fairly
				onlineForcedSingleSide = 1;
			}
			else if (onlineBfNoteCount == 0 && onlineDadNoteCount > 0)
			{
				// dad-only chart: everyone plays the left side fairly
				onlineForcedSingleSide = -1;
			}
			else if (onlineBfNoteCount > 0 && onlineDadNoteCount > 0 && onlineBfNoteCount != onlineDadNoteCount)
			{
				// auto-balance score multiplier so sicks on both sides reach the exact same max score
				var maxNotes = Math.max(onlineBfNoteCount, onlineDadNoteCount);
				var myNotes:Float = onlinePlaysAsBF() ? onlineBfNoteCount : onlineDadNoteCount;
				if (myNotes > 0)
					onlineScoreMult = maxNotes / myNotes;
			}
		}
		generatedMusic = true;
	}

	public var pendingVSliceRestart:Bool = false;

	public function vsliceRestart()
	{
		pendingVSliceRestart = false;
		if (subState != null)
		{
			closeSubState();
			resetSubState();
		}
		if (startTimer != null)
		{
			startTimer.cancel();
			startTimer = null;
		}
		if (finishTimer != null)
		{
			finishTimer.cancel();
			finishTimer = null;
		}
		if (vwooshRestartTimer != null)
		{
			vwooshRestartTimer.cancel();
			vwooshRestartTimer = null;
		}

		paused = false;
		inCutscene = false;
		isDead = false;
		canPause = false;
		canReset = true;
		canResync = true;
		endingSong = false;
		startingSong = true;
		startedCountdown = false;
		generatedMusic = false;
		skipArrowStartTween = true;
		skipCountdown = false;
		setOnScripts('startedCountdown', false);
		setOnScripts('inGameOver', false);

		persistentUpdate = true;
		persistentDraw = true;

		FlxG.camera.followLerp = 0;

		_prePauseMusicPosMs = -1.0;
		_prePauseCondPos = 0.0;
		_prePauseMusicVol = -1.0;
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.autoDestroy = false;
			FlxG.sound.music.stop();
			FlxG.sound.music.time = 0;
			FlxG.sound.music.volume = 1;
			#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
		}
		if (vocals != null)
		{
			vocals.autoDestroy = false;
			vocals.stop();
			vocals.time = 0;
			vocals.volume = 1;
			#if FLX_PITCH vocals.pitch = playbackRate; #end
		}
		if (opponentVocals != null)
		{
			opponentVocals.autoDestroy = false;
			opponentVocals.stop();
			opponentVocals.time = 0;
			opponentVocals.volume = 1;
			#if FLX_PITCH opponentVocals.pitch = playbackRate; #end
		}

		// tear down mid-song Lua scripts, script-spawned stage/HUD overlays, timers, tweens, shaders & character swaps
		// before creating the new vwoosh note tweens so every stage/mod resets back to frame 0
		resetPlayStateForVSliceRestart();

		if (_isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
		{
			_replayHeldLanes = [];
			_replayPendingRelease = [];
			keysPressed = [];
			online.competitive.CompetitiveReplay.activePlayer = new online.competitive.CompetitiveReplay.CompetitiveReplayPlayer(
				online.competitive.CompetitiveReplay.activeReplayData,
				ClientPrefs.data.noteOffset
			);
		}

		var vwooshTime = 0.5;
		var down:Bool = isEffectiveDownScroll();
		if (notes != null && vwooshNoteGroup != null)
		{
			var existing:Array<Note> = notes.members.copy();
			for (daNote in existing)
			{
				if (daNote == null) continue;
				notes.remove(daNote, true);
				if (!daNote.alive)
				{
					daNote.destroy();
					continue;
				}
				vwooshNoteGroup.add(daNote);
				var targetY:Float = down ? (daNote.y - FlxG.height) : (daNote.y + FlxG.height);
				FlxTween.tween(daNote, {y: targetY}, vwooshTime, {
					ease: FlxEase.expoIn,
					onComplete: function(_)
					{
						daNote.kill();
						if (vwooshNoteGroup != null)
							vwooshNoteGroup.remove(daNote, true);
						daNote.destroy();
					}
				});
			}
		}

		for (daNote in unspawnNotes)
		{
			if (daNote != null)
			{
				daNote.kill();
				daNote.destroy();
			}
		}
		unspawnNotes = [];
		eventNotes = [];
		clearVSliceSustains();

		if (grpNoteSplashes != null)
		{
			for (sp in grpNoteSplashes.members)
				if (sp != null && sp.alive) sp.kill();
		}
		rebuildStrumsForVSliceRestart();
		enforceVSliceStrumLock();

		_vslicePlayerNotesAlpha = 1.0;
		_vslicePlayerNotesVisible = true;
		_vsliceOppNotesAlpha = 1.0;
		_vsliceOppNotesVisible = true;

		Conductor.mapBPMChanges(SONG);
		Conductor.bpm = SONG.bpm;
		songSpeed = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed');
		curStep = 0;
		curBeat = 0;
		curSection = 0;
		curDecStep = 0;
		curDecBeat = 0;
		stepsToDo = 0;
		lastStepHit = -1;
		lastBeatHit = -1;
		freezeCamera = false;
		setOnScripts('curStep', 0);
		setOnScripts('curBeat', 0);
		setOnScripts('curSection', 0);
		setOnScripts('curDecStep', 0);
		setOnScripts('curDecBeat', 0);
		stagesFunc(function(stage:BaseStage) {
			stage.curStep = 0;
			stage.curBeat = 0;
			stage.curSection = 0;
			stage.curDecStep = 0;
			stage.curDecBeat = 0;
		});
		if (camFollow != null) FlxTween.cancelTweensOf(camFollow);
		gfSpeed = 1;
		cameraSpeed = _initialCameraSpeed;

		health = 1;
		songScore = 0;
		songHits = 0;
		lerpScore = 0;
		songMisses = 0;
		combo = 0;
		totalPlayed = 0;
		totalNotesHit = 0;
		songPercent = 0;
		for (r in ratingsData)
			r.hits = 0;
		RecalculateRating(false, false);
		updateScoreText();

		if (timeBar != null) timeBar.alpha = 0;
		if (timeTxt != null)
		{
			timeTxt.alpha = 0;
			if (ClientPrefs.data.timeBarType != 'Song Name')
				timeTxt.text = '';
		}

		cancelVSliceCameraTweens();
		camZooming = false;
		defaultCamZoom = vsliceStageBaseZoom;
		vsliceZoomLastBase = defaultCamZoom;
		vsliceZoomHelper.val = defaultCamZoom;
		FlxG.camera.zoom = defaultCamZoom;
		FlxG.camera.target = camFollow;
		isCameraOnForcedPos = false;
		camHUD.zoom = 1;
		camHUD.angle = 0;
		camOther.zoom = 1;
		camOther.angle = 0;

		if (Std.isOfType(camHUD, backend.WidescreenUtil.WideHudCamera))
			cast(camHUD, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();
		if (Std.isOfType(camOther, backend.WidescreenUtil.WideHudCamera))
			cast(camOther, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();
		if (Std.isOfType(camCutouts, backend.WidescreenUtil.WideHudCamera))
			cast(camCutouts, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();

		if (boyfriend != null && boyfriend.alive && boyfriend.active && boyfriend.visible) { boyfriend.specialAnim = false; boyfriend.stunned = false; boyfriend.dance(true); }
		if (dad != null && dad.alive && dad.active && dad.visible) { dad.specialAnim = false; dad.stunned = false; dad.dance(true); }
		if (gf != null && gf.alive && gf.active && gf.visible) { gf.specialAnim = false; gf.stunned = false; gf.dance(true); }
		if (gf == null && !(curStage == 'sserafim' || backend.VSliceModCompat.isActive() || (girlfriendCameraOffset[0] == 0 && girlfriendCameraOffset[1] == 0)))
		{
			camFollow.setPosition(girlfriendCameraOffset[0], girlfriendCameraOffset[1]);
			FlxG.camera.snapToTarget();
			moveCameraSection(0);
		}
		else
		{
			moveCameraSection(0);
			if (gf == null) FlxG.camera.snapToTarget();
		}

		populateNotesAndEvents(SONG, false);
		if (eventNotes.length > 0)
		{
			_vsliceChartHasFocusEvents = false;
			_vsliceScriptOwnsCameraFollow = false;
			for (event in eventNotes)
			{
				if (event.event == 'VSliceFocusCamera') _vsliceChartHasFocusEvents = true;
				event.strumTime -= eventEarlyTrigger(event);
			}
			sortEventNotesStable();
			applyInitialVSliceCameraEvents();
		}

		reloadPsychHScriptsForVSliceRestart();
		reloadLuaScriptsForVSliceRestart();
		comboPopUps = { offsets: [0.0, 0.0], noteStyle: null };
		resetVSliceScriptsOnRestart();
		stagesFunc(function(stage:BaseStage) stage.onSongRetry());
		callOnScripts('onSongRetry', []);
		if (camCutscene != null)
		{
			@:privateAccess
			if (camCutscene._fxFadeDuration > 0 && camCutscene._fxFadeDuration <= 0.01 && !camCutscene._fxFadeIn)
				camCutscene.update(0.016);
		}
		stagesFunc(function(stage:BaseStage) stage.createPost());
		callOnScripts('onCreatePost', []);
		backend.VSliceModCompat.applyStageZOrder(this);
		if (edgeMirrors != null)
		{
			edgeMirrors.sync(this.members);
			edgeMirrors.syncCameras();
		}
		ensureMobileCameraOnTop();

		Conductor.songPosition = -(vwooshTime * 1000) - Conductor.crochet * 5 + Conductor.offset;

		vwooshRestartTimer = new FlxTimer().start(vwooshTime, function(_)
		{
			vwooshRestartTimer = null;
			_reuseStrumsOnCountdown = true;
			startCountdown();

			// Spawn initial notes early and vwoosh them in (V-Slice style)
			if (unspawnNotes.length > 0 && notes != null)
			{
				var initWindow:Float = spawnTime * playbackRate;
				if (songSpeed < 1) initWindow /= songSpeed;
				while (unspawnNotes.length > 0 && unspawnNotes[0].strumTime - (-Conductor.crochet * 5 + Conductor.offset) < initWindow)
				{
					var dunceNote:Note = unspawnNotes.shift();
					notes.insert(0, dunceNote);
					dunceNote.spawned = true;
					if (isVSliceSession() && !isOnlineModchartLocked() && !isVSliceMobile())
					{
						var rStrumGrp = dunceNote.mustPress ? playerStrums : opponentStrums;
						var rStrum:StrumNote = (rStrumGrp != null && dunceNote.noteData >= 0 && dunceNote.noteData < rStrumGrp.members.length)
							? rStrumGrp.members[dunceNote.noteData] : null;
						@:privateAccess
						var rCams:Array<FlxCamera> = (rStrum != null) ? rStrum._cameras : null;
						if (rCams != null && rCams.length > 0 && rCams != FlxG.cameras.list)
							syncVSliceObjCameras(dunceNote, rCams);
					}
					if (!dunceNote.isSustainNote && isVSliceSession())
						dispatchVSliceNoteIncoming(dunceNote);
					if (isVSliceMobile())
					{
						dunceNote.visible = isLocalNote(dunceNote) && !isNoteHiddenByVSliceTrail(dunceNote);
						if (dunceNote.isSustainNote) dunceNote.flipY = true;
					}
					var startOffY:Float = isEffectiveDownScroll() ? -200 : 200;
					var finalOffY:Float = dunceNote.offsetY;
					dunceNote.offsetY = finalOffY + startOffY;
					FlxTween.tween(dunceNote, {offsetY: finalOffY}, vwooshTime, {
						ease: FlxEase.expoOut,
						onComplete: function(_)
						{
							dunceNote.offsetY = finalOffY;
						}
					});
				}
			}
		});
	}

	function captureVSliceInitialShaders():Void
	{
		_vsliceInitCamFilters = [];
		_vsliceInitGameFilters = null;
		_vsliceInitCharShaders.clear();
		if (!isVSliceSession()) return;
		for (cam in [FlxG.camera, camHUD, camOther])
		{
			if (cam == null) continue;
			var curF:Array<openfl.filters.BitmapFilter> = cam.filters;
			_vsliceInitCamFilters.push({
				cam: cam,
				filters: (curF != null) ? curF.copy() : [],
				enabled: cam.filtersEnabled
			});
		}
		if (FlxG.game != null)
			_vsliceInitGameFilters = (FlxG.game.filters != null) ? FlxG.game.filters.copy() : [];
		inline function snapChar(ch:Character) {
			if (ch != null && ch.shader != null) _vsliceInitCharShaders.set(ch, ch.shader);
		}
		snapChar(boyfriend);
		snapChar(dad);
		snapChar(gf);
		if (boyfriendMap != null) for (c in boyfriendMap) snapChar(c);
		if (dadMap != null) for (c in dadMap) snapChar(c);
		if (gfMap != null) for (c in gfMap) snapChar(c);
	}

	function resetPlayStateForVSliceRestart()
	{
		// cancel all orphaned Lua/HScript/runHaxeCode timers & tweens before tearing scripts down
		FlxTimer.globalManager.clear();
		FlxTween.globalManager.clear();

		#if LUA_ALLOWED
		if (luaArray != null)
		{
			for (lua in luaArray)
			{
				if (lua != null) lua.stop();
			}
			luaArray = [];
		}
		#end

		#if HSCRIPT_ALLOWED
		if (hscriptArray != null)
		{
			var keepHScripts:Array<HScript> = [];
			for (script in hscriptArray)
			{
				if (script == null) continue;
				if (!script.isVSliceScript && !script.isPassiveHelperClass && script.filePath != null && script.filePath.length > 0)
				{
					activePsychHScriptDepth++;
					try { if (script.exists('onDestroy')) script.call('onDestroy'); } catch (_:Dynamic) {}
					activePsychHScriptDepth--;
					try { script.destroy(); } catch (_:Dynamic) {}
				}
				else
				{
					keepHScripts.push(script);
				}
			}
			hscriptArray = keepHScripts;
		}
		#end

		// remove & destroy sprites/texts added directly by Psych .hx scripts (even if script forgot onDestroy)
		if (_psychHScriptOwnedBasics != null && _psychHScriptOwnedBasics.length > 0)
		{
			for (owned in _psychHScriptOwnedBasics)
			{
				if (isCoreProtectedPlayStateBasic(owned)) continue;
				var wasPresent:Bool = (members != null && members.contains(owned));
				if (wasPresent)
				{
					try { FlxTween.cancelTweensOf(owned); } catch (_:Dynamic) {}
					try { remove(owned, true); } catch (_:Dynamic) {}
					try { owned.destroy(); } catch (_:Dynamic) {}
				}
			}
			_psychHScriptOwnedBasics = [];
		}

		// tear down script-created sprites, texts, timers, tweens & sounds while preserving StageData JSON props
		if (variables != null)
		{
			var keysToRemove:Array<String> = [];
			for (k => v in variables)
			{
				if (v == null)
				{
					keysToRemove.push(k);
					continue;
				}
				if (_stageJsonVarSnapshots.exists(k))
				{
					if (Std.isOfType(v, FlxSprite))
					{
						var spr:FlxSprite = cast v;
						var snap = _stageJsonVarSnapshots.get(k);
						if (spr != null && spr.exists)
						{
							try FlxTween.cancelTweensOf(spr) catch (_:Dynamic) {}
							if (spr.scale != null)
								try FlxTween.cancelTweensOf(spr.scale) catch (_:Dynamic) {}
							spr.setPosition(snap.x, snap.y);
							spr.alpha = snap.alpha;
							spr.visible = snap.visible;
							spr.angle = snap.angle;
							if (spr.scale != null) spr.scale.set(snap.scaleX, snap.scaleY);
							spr.color = snap.color;
							spr.shader = snap.shader;
						}
					}
					continue;
				}
				if (Std.isOfType(v, psychlua.HScript))
					continue;

				if (Std.isOfType(v, FlxTimer))
				{
					var tmr:FlxTimer = cast v;
					try { tmr.cancel(); tmr.destroy(); } catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, FlxTween))
				{
					var twn:FlxTween = cast v;
					try { twn.cancel(); twn.destroy(); } catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, FlxSound))
				{
					var snd:FlxSound = cast v;
					try { snd.stop(); snd.destroy(); } catch (_:Dynamic) {}
				}
				else if (Std.isOfType(v, FlxBasic))
				{
					var obj:FlxBasic = cast v;
					try FlxTween.cancelTweensOf(obj) catch (_:Dynamic) {}
					try remove(obj, true) catch (_:Dynamic) {}
					if (Std.isOfType(obj, FlxSprite))
					{
						var sp:FlxSprite = cast obj;
						if (sp.scale != null)
							try FlxTween.cancelTweensOf(sp.scale) catch (_:Dynamic) {}
						if (uiGroup != null) try uiGroup.remove(sp, true) catch (_:Dynamic) {}
						if (comboGroup != null) try comboGroup.remove(sp, true) catch (_:Dynamic) {}
					}
					if (noteGroup != null) try noteGroup.remove(obj, true) catch (_:Dynamic) {}
					try obj.destroy() catch (_:Dynamic) {}
				}
				keysToRemove.push(k);
			}
			for (rk in keysToRemove)
				variables.remove(rk);
		}

		// Clear leftover floating combo/rating sprites
		if (comboGroup != null)
		{
			while (comboGroup.members.length > 0)
			{
				var c = comboGroup.members[0];
				comboGroup.remove(c, true);
				if (c != null)
				{
					try FlxTween.cancelTweensOf(c) catch (_:Dynamic) {}
					try c.destroy() catch (_:Dynamic) {}
				}
			}
		}

		// restore cameras (filters, shaders, FX, alpha, angle)
		var preserveVSliceInitShaders:Bool = isVSliceSession();
		for (cam in [FlxG.camera, camHUD, camOther])
		{
			if (cam == null) continue;
			FlxTween.cancelTweensOf(cam);
			if (preserveVSliceInitShaders)
			{
				var restoredCam = false;
				for (snap in _vsliceInitCamFilters)
				{
					if (snap != null && snap.cam == cam)
					{
						cam.setFilters(snap.filters != null ? snap.filters.copy() : []);
						cam.filtersEnabled = snap.enabled;
						restoredCam = true;
						break;
					}
				}
				if (!restoredCam)
					cam.setFilters([]);
			}
			else
			{
				cam.setFilters([]);
			}
			cam.alpha = 1;
			cam.visible = true;
			cam.angle = 0;
			cam.stopFX();
			cam.targetOffset.set(0, 0);
		}
		if (preserveVSliceInitShaders && FlxG.game != null)
		{
			FlxG.game.setFilters(_vsliceInitGameFilters != null ? _vsliceInitGameFilters.copy() : []);
		}

		// Restore initial characters, icons, health bar colors & group transforms
		if (_onlineLockedBfChar != null)
		{
			boyfriend = _onlineLockedBfChar;
			boyfriend.visible = !isNotesOnlyMode();
			boyfriend.active = !isNotesOnlyMode();
		}
		else if (_initialBfChar.length > 0 && boyfriendMap.exists(_initialBfChar))
		{
			var initBf = boyfriendMap.get(_initialBfChar);
			if (initBf != null && initBf.alive && initBf.animation != null)
			{
				for (ch in boyfriendMap) if (ch != null && ch.alive && ch.animation != null) { ch.alpha = 0.00001; ch.visible = false; ch.active = false; }
				boyfriend = initBf;
			}
		}
		if (_onlineLockedDadChar != null)
		{
			dad = _onlineLockedDadChar;
			dad.visible = !isNotesOnlyMode();
			dad.active = !isNotesOnlyMode();
		}
		else if (_initialDadChar.length > 0 && dadMap.exists(_initialDadChar))
		{
			var initDad = dadMap.get(_initialDadChar);
			if (initDad != null && initDad.alive && initDad.animation != null)
			{
				for (ch in dadMap) if (ch != null && ch.alive && ch.animation != null) { ch.alpha = 0.00001; ch.visible = false; ch.active = false; }
				dad = initDad;
			}
		}
		if (gf != null && _initialGfChar.length > 0 && gfMap.exists(_initialGfChar))
		{
			var initGf = gfMap.get(_initialGfChar);
			if (initGf != null && initGf.alive && initGf.animation != null)
			{
				for (ch in gfMap) if (ch != null && ch.alive && ch.animation != null) { ch.alpha = 0.00001; ch.visible = false; ch.active = false; }
				gf = initGf;
			}
		}

		if (boyfriendGroup != null) boyfriendGroup.setPosition(BF_X, BF_Y);
		if (dadGroup != null) dadGroup.setPosition(DAD_X, DAD_Y);
		if (gfGroup != null) gfGroup.setPosition(GF_X, GF_Y);

		for (ch in [boyfriend, dad, gf])
		{
			if (ch == null || !ch.alive || ch.animation == null) continue;
			FlxTween.cancelTweensOf(ch);
			ch.active = true;
			ch.visible = true;
			ch.alpha = 1;
			ch.angle = 0;
			ch.color = FlxColor.WHITE;
			ch.shader = (preserveVSliceInitShaders && _vsliceInitCharShaders.exists(ch)) ? _vsliceInitCharShaders.get(ch) : null;
			ch.idleSuffix = '';
			ch.skipDance = false;
			ch.specialAnim = false;
			ch.stunned = false;
			ch.holdTimer = 0;
			ch.heyTimer = 0;
			ch.animation.paused = false;
			if (ch.isAnimateAtlas && ch.atlas != null && ch.atlas.anim != null) ch.atlas.anim.resume();
			if (ch.colorTransform != null)
			{
				ch.colorTransform.redMultiplier = 1;
				ch.colorTransform.greenMultiplier = 1;
				ch.colorTransform.blueMultiplier = 1;
				ch.colorTransform.redOffset = 0;
				ch.colorTransform.greenOffset = 0;
				ch.colorTransform.blueOffset = 0;
			}
			ch.recalculateDanceIdle();
		}
		_charPreSwapVisible.clear();
		_autoHidGfForDad = false;
		if (dad != null && dad.alive && dad.curCharacter.startsWith('gf') && gf != null && gf.alive)
		{
			if (gf.visible) _autoHidGfForDad = true;
			gf.visible = false;
		}

		var vsliceHideBfR = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideBoyfriend;
		var vsliceHideDadR = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent;
		var vsliceHideGfR = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideGirlfriend;
		if ((vsliceHideBfR || isNotesOnlyMode()) && boyfriend != null && boyfriend.alive) { boyfriend.visible = false; boyfriend.active = false; }
		if ((vsliceHideDadR || isNotesOnlyMode()) && dad != null && dad.alive) { dad.visible = false; dad.active = false; }
		if ((vsliceHideGfR || isNotesOnlyMode()) && gf != null && gf.alive) { gf.visible = false; gf.active = false; }

		if (iconP1 != null && boyfriend != null)
		{
			if (!iconP1.onlineIconLocked)
			{
				if (_onlineBfSkinIconPath != null && _onlineBfSkinIconPath.length > 0)
					iconP1.changeIcon(boyfriend.healthIcon, true, 'disk::' + _onlineBfSkinIconPath);
				else
					iconP1.changeIcon(boyfriend.healthIcon);
			}
			iconP1.visible = !isHudHidden() && !vsliceHideBfR;
			iconP1.alpha = ClientPrefs.data.healthBarAlpha;
		}
		if (iconP2 != null && dad != null)
		{
			if (!iconP2.onlineIconLocked)
			{
				if (_onlineDadSkinIconPath != null && _onlineDadSkinIconPath.length > 0)
					iconP2.changeIcon(dad.healthIcon, true, 'disk::' + _onlineDadSkinIconPath);
				else
					iconP2.changeIcon(dad.healthIcon);
			}
			iconP2.visible = !isHudHidden() && !vsliceHideDadR;
			iconP2.alpha = ClientPrefs.data.healthBarAlpha;
		}
		if (healthBar != null)
		{
			var keepHbVis:Bool = !isHudHidden() && (!isVSliceSession() || !_vsliceHudVisCaptured || _vsliceCdHealthBarVis);
			var keepHbBgVis:Bool = !isHudHidden() && (!isVSliceSession() || !_vsliceHudVisCaptured || _vsliceCdHealthBarBgVis);
			healthBar.visible = keepHbVis;
			if (healthBar.bg != null) healthBar.bg.visible = keepHbBgVis;
			healthBar.alpha = ClientPrefs.data.healthBarAlpha;
			reloadHealthBarColors();
		}
		if (scoreTxt != null) scoreTxt.visible = !isHudHidden() && (!isVSliceSession() || !_vsliceHudVisCaptured || _vsliceCdScoreTxtVis);
		var showTime = (!isNotesOnlyMode() && ClientPrefs.data.timeBarType != 'Disabled' && !ClientPrefs.data.vsliceHud);
		if (timeBar != null) timeBar.visible = showTime;
		if (timeTxt != null) timeTxt.visible = showTime;
		if (botplayTxt != null) botplayTxt.visible = cpuControlled && !isNotesOnlyMode();
		if (isNotesOnlyMode())
		{
			if (uiGroup != null) uiGroup.visible = false;
			if (comboGroup != null) comboGroup.visible = false;
		}
	}

	function rebuildStrumsForVSliceRestart()
	{
		if (playerStrums == null || opponentStrums == null || strumLineNotes == null) return;
		var seenStrums:Array<flixel.FlxBasic> = [];
		for (grp in [opponentStrums, playerStrums, strumLineNotes])
		{
			if (grp == null || grp.members == null) continue;
			for (m in grp.members)
			{
				if (m == null || seenStrums.contains(m)) continue;
				seenStrums.push(m);
			}
		}
		for (st in seenStrums)
		{
			try { FlxTween.cancelTweensOf(st); } catch (_:Dynamic) {}
			try {
				if (Std.isOfType(st, FlxSprite))
				{
					var sp:FlxSprite = cast st;
					if (sp.scale != null) FlxTween.cancelTweensOf(sp.scale);
				}
			} catch (_:Dynamic) {}
			try { st.destroy(); } catch (_:Dynamic) {}
		}
		opponentStrums.clear();
		playerStrums.clear();
		strumLineNotes.clear();
		if (vsliceCanonicalStrums != null) vsliceCanonicalStrums.clear();
		playerStrums.visible = true;
		opponentStrums.visible = true;
		var prevSkip:Bool = skipArrowStartTween;
		skipArrowStartTween = true;
		generateStaticArrows(0);
		generateStaticArrows(1);
		skipArrowStartTween = prevSkip;
		syncTouchHitboxColors(true);
	}

	function reloadPsychHScriptsForVSliceRestart()
	{
		#if HSCRIPT_ALLOWED
		if (_initialPsychHScripts == null || _initialPsychHScripts.length == 0) return;
		for (path in _initialPsychHScripts)
		{
			if (path != null && path.length > 0 && !isBlockedCustomPauseScript(path) && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(path)))
				initHScript(path);
		}
		#end
	}

	function reloadLuaScriptsForVSliceRestart()
	{
		#if LUA_ALLOWED
		// global scripts/
		var loadedGlobalLua:Map<String, Bool> = new Map();
		var globalReloadSkip:Array<String> = [];
		if (isVSliceSession() || cne != null)
		{
			for (gmod in Mods.getGlobalMods())
			{
				if (gmod == Mods.currentModDirectory) continue;
				var gp = Paths.mods(gmod + '/scripts').replace('\\', '/').toLowerCase();
				while (gp.endsWith('/')) gp = gp.substr(0, gp.length - 1);
				globalReloadSkip.push(gp);
			}
		}
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'scripts/'))
		{
			var fNormR = folder.replace('\\', '/').toLowerCase();
			while (fNormR.endsWith('/')) fNormR = fNormR.substr(0, fNormR.length - 1);
			if (globalReloadSkip.contains(fNormR)) continue;
			for (file in Mods.readSortedDirectory(folder))
			{
				var lowFile = file.toLowerCase();
				if (!Mods.isOnlineFileAllowed('scripts/' + file))
					continue;
				if (lowFile == 'shop.lua' && songName != 'shop')
					continue;
				if (lowFile.endsWith('.lua') && !loadedGlobalLua.exists(lowFile))
				{
					loadedGlobalLua.set(lowFile, true);
					if (!isBlockedCustomPauseScript(folder + file) && (!isNotesOnlyMode() || isNotesOnlyAllowedScript(folder + file)))
						new FunkinLua(folder + file);
				}
			}
		}

		// stage Lua script (recreates stages like stages/GreenHill.lua even if they called close(true))
		var skipBuiltInStageScripts = isNotesOnlyMode() || (!_initialModOverridesStage && curStage == 'sserafim' && songName == 'spaghetti');
		if (!skipBuiltInStageScripts)
			startLuasNamed('stages/' + curStage + '.lua');

		// Character Lua scripts
		if (!isNotesOnlyMode())
		{
			if (gf != null) startLuasNamed('characters/' + gf.curCharacter + '.lua');
			if (dad != null) startLuasNamed('characters/' + dad.curCharacter + '.lua');
			if (boyfriend != null) startLuasNamed('characters/' + boyfriend.curCharacter + '.lua');
		}

		// NoteType & custom event Lua scripts
		for (notetype in _initialNoteTypes)
			startLuasNamed('custom_notetypes/' + notetype + '.lua');
		for (event in _initialEventsPushed)
			startLuasNamed('custom_events/' + event + '.lua');

		// song-specific Lua scripts (data/$songName/)
		var loadedSongLua:Map<String, Bool> = new Map();
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'data/$songName/'))
			for (file in Mods.readSortedDirectory(folder))
			{
				var lfile = file.toLowerCase();
				if (lfile.endsWith('.lua') && !loadedSongLua.exists(lfile))
				{
					loadedSongLua.set(lfile, true);
					if (!_initialModOverridesStage && isBuiltInStage(curStage) && (lfile.contains('cutscene') || lfile.contains('lipsync') || lfile.contains('end_y_hud')))
						continue;
					if (isBlockedCustomPauseScript(folder + file))
						continue;
					if (isNotesOnlyMode() && !isNotesOnlyAllowedScript(folder + file))
						continue;
					new FunkinLua(folder + file);
				}
			}

		// re-populate default strum coordinates and base script globals before onCreatePost runs
		for (i in 0...playerStrums.length)
		{
			setOnScripts('defaultPlayerStrumX' + i, playerStrums.members[i].x);
			setOnScripts('defaultPlayerStrumY' + i, playerStrums.members[i].y);
		}
		captureOnlineBasePlayerStrumGlobals();
		for (i in 0...opponentStrums.length)
		{
			setOnScripts('defaultOpponentStrumX' + i, opponentStrums.members[i].x);
			setOnScripts('defaultOpponentStrumY' + i, opponentStrums.members[i].y);
		}
		capturePortedBaseStrumX();
		setOnScripts('startedCountdown', false);
		setOnScripts('inGameOver', false);
		setOnScripts('curStep', 0);
		setOnScripts('curBeat', 0);
		setOnScripts('curSection', 0);
		if (boyfriend != null) setOnScripts('boyfriendName', boyfriend.curCharacter);
		if (dad != null) setOnScripts('dadName', dad.curCharacter);
		if (gf != null) setOnScripts('gfName', gf.curCharacter);
		#end
	}

	// called only once per different event (Used for precaching)
	function eventPushed(event:EventNote) {
		eventPushedUnique(event);
		if(eventsPushed == null || eventsPushed.contains(event.event)) {
			return;
		}

		stagesFunc(function(stage:BaseStage) stage.eventPushed(event));
		eventsPushed.push(event.event);
	}

	// called by every event with the same name
	function eventPushedUnique(event:EventNote) {
		switch(event.event) {
			case "Change Character":
				var charType = 0;
				switch(event.value1.toLowerCase()) {
					case 'gf' | 'girlfriend':
						charType = 2;
					case 'dad' | 'opponent':
						charType = 1;
					default:
						var val1:Int = Std.parseInt(event.value1);
						if(Math.isNaN(val1)) val1 = 0;
						charType = val1;
				}

				var newCharacter:String = event.value2;
				addCharacterToList(newCharacter, charType);

			case 'Play Sound':
				Paths.sound(event.value1); //Precache sound
		}
		stagesFunc(function(stage:BaseStage) stage.eventPushedUnique(event));
	}

	function eventEarlyTrigger(event:EventNote):Float {
		var returnedValue:Null<Float> = callOnScripts('eventEarlyTrigger', [event.event, event.value1, event.value2, event.strumTime], true);
		if(returnedValue != null && returnedValue != 0) {
			return returnedValue;
		}

		switch(event.event) {
			case 'Kill Henchmen': //Better timing so that the kill sound matches the beat intended
				return 280; //Plays 280ms before the actual position
		}
		return 0;
	}

	public static function sortByTime(Obj1:Dynamic, Obj2:Dynamic):Int
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1.strumTime, Obj2.strumTime);

	function makeEvent(event:Array<Dynamic>, i:Int, ?runPushed:Bool = true)
	{
		var subEvent:EventNote = {
			strumTime: event[0] + ClientPrefs.data.noteOffset,
			event: event[1][i][0],
			value1: event[1][i][1],
			value2: event[1][i][2]
		};
		eventNotes.push(subEvent);
		if (runPushed)
			eventPushed(subEvent);
		callOnScripts('onEventPushed', [subEvent.event, subEvent.value1 != null ? subEvent.value1 : '', subEvent.value2 != null ? subEvent.value2 : '', subEvent.strumTime]);
	}

	function setupOnlineMatchHudAndHooks()
	{
		canPause = true;
		var hudW:Int = getHudWidth();
		var hudOffX:Float = backend.WidescreenUtil.getHudOffsetX();

		// redesigned ranked leaderboard HUD (zero BF/DAD text - side accent bars & rank medals)
		var boardW:Int = online.OnlineLeaderboardHud.BOARD_W;
		var boardX:Float = isVSliceMobile() ? (hudW + hudOffX - boardW - 16) : 14;
		var anchorBot = false;
		var boardY:Float = isVSliceMobile() ? 102 : 14;

		onlineLeaderboard = new online.OnlineLeaderboardHud(boardX, boardY, camHUD, anchorBot, false);
		add(onlineLeaderboard);
		if (edgeMirrors != null)
			edgeMirrors.addIgnored(onlineLeaderboard);
		if (isLocalCoopActive())
			onlineLeaderboard.setBoardVisible(true);
		refreshOnlineOppHud(true);

		onlineRemoteCombo = 0;
		onlineRemoteCombos.clear();
		onlineRemotePopupOwners.clear();
		if (onlineRemoteComboGroup != null)
		{
			remove(onlineRemoteComboGroup, true);
			onlineRemoteComboGroup.destroy();
		}
		onlineRemoteComboGroup = new FlxSpriteGroup();
		onlineRemoteComboGroup.cameras = [camHUD];
		add(onlineRemoteComboGroup);
		if (onlineRemoteNameGroup != null)
		{
			remove(onlineRemoteNameGroup, true);
			onlineRemoteNameGroup.destroy();
		}
		onlineRemoteNameGroup = new FlxTypedGroup<FlxText>();
		onlineRemoteNameGroup.cameras = [camHUD];
		add(onlineRemoteNameGroup);

		// Miuix frosted-glass sync/wait capsule & ultra-compact starting pill (placed on camMobile so mod camOther loaders never cover it)
		initOnlineWaitBanner(camMobile);

		// show fair-play notice for single-side duet charts and/or notes only mode
		var notesOnlySuffix:String = isNotesOnlyMode() ? ('  •  ' + Language.getPhrase('online_chip_notes_only', 'NOTES ONLY')) : '';
		if (_onlineIsDuetMirrored)
			showOnlineInfoBanner('SOLO CHART DUET  •  Notes mirrored to both sides for 1v1 Duet!' + notesOnlySuffix);
		else if (onlineForcedSingleSide != 0)
			showOnlineInfoBanner((onlineForcedSingleSide > 0 ? 'RIGHT-ONLY CHART  •  All players play the right side!' : 'LEFT-ONLY CHART  •  All players play the left side!') + notesOnlySuffix);
		else if (isNotesOnlyMode())
			showOnlineInfoBanner(Language.getPhrase('online_chip_notes_only', 'NOTES ONLY') + '  •  ' + Language.getPhrase('description_notes_only', 'Pure black background with only notes, special notes & modcharts (no stage, characters or HUD).'));

		if (isNotesOnlyMode())
		{
			var badgeLabel = Language.getPhrase('online_chip_notes_only', 'NOTES ONLY').toUpperCase();
			var bw = Std.int(Math.max(122, badgeLabel.length * 10 + 28));
			var bh = 24;
			var bx = (FlxG.width - bw) * 0.5;
			var by:Float = 8;
			var noBg = backend.ui.MiuixUI.makeRoundedSprite(bx, by, bw, bh, 0xD80A1220, 12, 0xFF22D3EE, 1.35, camMobile);
			add(noBg);
			var noTxt = backend.ui.MiuixUI.makeText(bx + 6, by + 4, bw - 12, badgeLabel, 11, 0xFF67E8F9, true, FlxTextAlign.CENTER, camMobile);
			add(noTxt);
		}

		// in-game online chat (PC & Android) right beside the pause button with matching game aesthetic + stage speech bubbles
		var showPcPause:Bool = (mobile.TouchHitbox.current == null);
		onlineChat = new online.OnlineInGameChat(camMobile, showPcPause, function()
		{
			if (subState == null && !transitioning && canPause)
				openPauseMenu();
		}, resolveOnlineChatAnchor, onlineLeaderboard, camOnlineChat);
		add(onlineChat);

		if (!isNotesOnlyMode() && !online.OnlineManager.isLocalSpectator())
		{
			onlineEmoteWheel = new online.OnlineEmoteWheel(camMobile, function(animName:String)
			{
				triggerLocalOnlineEmote(animName);
			});
			add(onlineEmoteWheel);
			onlineChat.setEmoteHandler(toggleLocalOnlineEmoteWheel);
		}

		_onlineReadyFrames = 0;
		_onlineReadyWaitElapsed = 0;
		_onlineReadySent = false;
		_onlineTargetStartLocalMs = 0;
		_onlineCountdownStartLocalMs = 0;
		_onlineSongZeroLocalMs = 0;
		_onlineEarlyClockStage = 0;
		online.OnlineManager.requestClockSyncBurst(3);

		online.OnlineManager.onReadyProgress = function(readyCount:Int, totalCount:Int)
		{
			if (!_onlineServerStarted && totalCount > 0)
				setOnlineWaitReadyProgress(readyCount, totalCount);
		};

		online.OnlineManager.onStartSong = function(msg:Dynamic)
		{
			if (_onlineServerStarted) return;
			_onlineServerStarted = true;
			_onlineReadySent = true;
			var nowLocal:Float = online.OnlineManager.localMonotonicMs();
			var lateSeekVal:Float = (msg != null) ? online.OnlineManager.parseFloatField(msg.lateSeekMs, 0.0) : 0.0;
			if (lateSeekVal > 1200.0)
				_onlinePendingLateSeekMs = lateSeekVal;
			var scheduledServerMs:Float = (msg != null) ? online.OnlineManager.parseFloatField(msg.startAtServerMs, -1.0) : -1.0;
			var fallbackDelayMs:Float = (msg != null) ? online.OnlineManager.parseFloatField(msg.startDelayMs, 0.0) : 0.0;
			if (fallbackDelayMs < 0) fallbackDelayMs = 0;
			if (fallbackDelayMs > 1500) fallbackDelayMs = 1500;

			if (scheduledServerMs > 1000000000000.0 && online.OnlineManager.hasServerClockSync())
			{
				var rawDeltaMs:Float = scheduledServerMs - online.OnlineManager.getServerTimeMs();
				var deltaMs:Float = rawDeltaMs;
				if (rawDeltaMs < -1500.0)
				{
					if (_onlinePendingLateSeekMs <= 1200.0 && rawDeltaMs > -600000.0)
						_onlinePendingLateSeekMs = -rawDeltaMs;
					deltaMs = 0.0;
				}
				else if (deltaMs > 1800.0) deltaMs = 1800.0;
				_onlineTargetStartLocalMs = nowLocal + deltaMs;
			}
			else
			{
				_onlineTargetStartLocalMs = nowLocal + fallbackDelayMs;
			}
			var initRem:Float = _onlineTargetStartLocalMs - nowLocal;
			if (initRem > 25.0)
				setOnlineWaitCountdown(initRem);
			else
				setOnlineWaitBannerVisible(false, false);
		};
		online.OnlineManager.onRemoteNoteHit = handleRemoteNoteHit;
		online.OnlineManager.onRemoteNoteMiss = handleRemoteNoteMiss;
		online.OnlineManager.onRemoteStrumPlay = handleRemoteStrumPlay;
		online.OnlineManager.onRemoteCharPlay = handleRemoteCharPlay;
		online.OnlineManager.onMatchEmote = handleRemoteMatchEmote;
		online.OnlineManager.onClockSync = handleOnlineClockSync;
		online.OnlineManager.onRemoteMechKey = handleRemoteMechKey;
		online.OnlineManager.onRemoteFpsUpdate = function() refreshOnlineOppHud(false);
		online.OnlineManager.onMatchResults = function(res:online.OnlineManager.OnlineMatchResultsData)
		{
			if (transitioning) return;
			transitioning = true;
			canResync = false;
			canPause = false;
			endingSong = true;
			FlxTimer.globalManager.clear();
			FlxTween.globalManager.clear();
			if (FlxG.cameras != null && FlxG.cameras.list != null)
			{
				for (cam in FlxG.cameras.list)
					if (cam != null) cam.setFilters([]);
			}
			if (FlxG.game != null) FlxG.game.setFilters([]);
			online.OnlineManager.lastMatchBfChar = (boyfriend != null && boyfriend.curCharacter != null) ? boyfriend.curCharacter : '';
			online.OnlineManager.lastMatchDadChar = (dad != null && dad.curCharacter != null) ? dad.curCharacter : '';
			online.OnlineManager.lastMatchBfIcon = (iconP1 != null && iconP1.getCharacter() != null) ? iconP1.getCharacter() : (boyfriend != null ? boyfriend.healthIcon : '');
			online.OnlineManager.lastMatchDadIcon = (iconP2 != null && iconP2.getCharacter() != null) ? iconP2.getCharacter() : (dad != null ? dad.healthIcon : '');
			online.OnlineManager.lastMatchBfIconPath = (iconP1 != null && iconP1.resolvedDiskPath != null) ? iconP1.resolvedDiskPath : '';
			online.OnlineManager.lastMatchDadIconPath = (iconP2 != null && iconP2.resolvedDiskPath != null) ? iconP2.resolvedDiskPath : '';
			if (!_onlineBfSkinApplied)
			{
				online.OnlineManager.lastMatchSongBfChar = online.OnlineManager.lastMatchBfChar;
				online.OnlineManager.lastMatchSongBfIcon = online.OnlineManager.lastMatchBfIcon;
			}
			else
			{
				if (online.OnlineManager.lastMatchSongBfChar == null || online.OnlineManager.lastMatchSongBfChar.length == 0)
					online.OnlineManager.lastMatchSongBfChar = (SONG != null && SONG.player1 != null) ? SONG.player1 : '';
				online.OnlineManager.lastMatchSongBfIcon = '';
			}
			if (!_onlineDadSkinApplied)
			{
				online.OnlineManager.lastMatchSongDadChar = online.OnlineManager.lastMatchDadChar;
				online.OnlineManager.lastMatchSongDadIcon = online.OnlineManager.lastMatchDadIcon;
			}
			else
			{
				if (online.OnlineManager.lastMatchSongDadChar == null || online.OnlineManager.lastMatchSongDadChar.length == 0)
					online.OnlineManager.lastMatchSongDadChar = (SONG != null && SONG.player2 != null) ? SONG.player2 : '';
				online.OnlineManager.lastMatchSongDadIcon = '';
			}
			if (onlineWaitBg != null) onlineWaitBg.visible = false;
			if (onlineWaitTxt != null) onlineWaitTxt.visible = false;
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			if (vocals != null) vocals.stop();
			if (opponentVocals != null) opponentVocals.stop();
			online.OnlineManager.clearGameplayCallbacks();
			playResultsCenterTransition(function()
			{
				persistentUpdate = false;
				FlxTransitionableState.skipNextTransIn = true;
				FlxTransitionableState.skipNextTransOut = true;
				MusicBeatState.switchState(new online.states.OnlineResultsState(res));
			});
		};
		online.OnlineManager.onServerUpdate = function(latestVer:String, midSong:Bool)
		{
			if (midSong)
			{
				var vTxt:String = (latestVer != null && latestVer.length > 0) ? ' ($latestVer)' : '';
				showOnlineInfoBanner('Server updated$vTxt — room will close after this song');
			}
			else if (!transitioning)
			{
				online.OnlineManager.pendingServerUpdateVersion = (latestVer != null && latestVer.length > 0) ? latestVer : 'latest';
				transitioning = true;
				canResync = false;
				if (FlxG.sound.music != null) FlxG.sound.music.stop();
				if (vocals != null) vocals.stop();
				if (opponentVocals != null) opponentVocals.stop();
				Paths.playMenuMusic();
				MusicBeatState.switchState(new online.states.OnlineMenuState(''));
			}
		};
		online.OnlineManager.onReturnLobby = function(reason:String)
		{
			if (transitioning) return;
			transitioning = true;
			canResync = false;
			persistentUpdate = false;
			FlxTimer.globalManager.clear();
			FlxTween.globalManager.clear();
			if (FlxG.cameras != null && FlxG.cameras.list != null)
			{
				for (cam in FlxG.cameras.list)
					if (cam != null) cam.setFilters([]);
			}
			if (FlxG.game != null) FlxG.game.setFilters([]);
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			if (vocals != null) vocals.stop();
			if (opponentVocals != null) opponentVocals.stop();
			online.OnlineManager.clearGameplayCallbacks();
			Paths.playMenuMusic();
			if (online.OnlineManager.connected && online.OnlineManager.room != null)
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			else
				MusicBeatState.switchState(new online.states.OnlineMenuState(reason));
		};
		// do not send playerReady inside create wait until frame 1..4 GPU texture upload & shader compile settle in update
	}

	function dismissOnlinePreStartLoadingOverlays()
	{
		if (variables == null) return;
		var timersToCancel:Array<String> = [];
		// cancel pre-start fade/load/intro timers first so we know if the script's own cleanup timer was cancelled
		for (k => v in variables)
		{
			if (v == null) continue;
			var kl = k.toLowerCase();
			if (kl.startsWith('timer_') && (kl.indexOf('fade') >= 0 || kl.indexOf('load') >= 0 || kl.indexOf('intro') >= 0
				|| kl.indexOf('startsong') >= 0 || kl.indexOf('startdelay') >= 0 || kl.indexOf('beginsong') >= 0))
			{
				if (Std.isOfType(v, FlxTimer))
				{
					cast(v, FlxTimer).cancel();
					timersToCancel.push(k);
				}
			}
		}
		var cancelledPreStartTimer = (timersToCancel.length > 0);
		// dismiss pre-start loading overlays (including companion tip/fact/bar sprites on camOther)
		for (k => v in variables)
		{
			if (v == null || !Std.isOfType(v, FlxSprite)) continue;
			var kl = k.toLowerCase();
			var spr:FlxSprite = cast v;
			var onOther:Bool = (spr.cameras != null && spr.cameras.contains(camOther));
			var onHud:Bool = (spr.cameras != null && spr.cameras.contains(camHUD));
			var isPreStartReadyBtn = (kl == 'ready' || kl == 'readycl' || kl == 'pressstart' || kl == 'pressspace'
				|| kl == 'pressenter' || kl == 'presstostart' || kl == 'tapstart' || kl == 'taptostart'
				|| kl == 'clicktostart' || kl == 'clickenter' || kl == 'startbtn');
			if (spr.exists && (onOther || (onHud && isPreStartReadyBtn)))
			{
				var isLoopingAnim:Bool = (spr.animation != null && spr.animation.curAnim != null && spr.animation.curAnim.looped);
				var gfxKeyLow:String = (spr.graphic != null && spr.graphic.key != null) ? spr.graphic.key.toLowerCase() : '';
				var gfxLooksLikeLoading = (gfxKeyLow.indexOf('loading/') >= 0 || gfxKeyLow.indexOf('loading\\') >= 0
					|| gfxKeyLow.indexOf('loadingscreen/') >= 0 || gfxKeyLow.indexOf('loadingscreen\\') >= 0
					|| gfxKeyLow.indexOf('loading_screen/') >= 0 || gfxKeyLow.indexOf('loading_screen\\') >= 0
					|| gfxKeyLow.indexOf('protip') >= 0 || gfxKeyLow.indexOf('funfact') >= 0 || gfxKeyLow.indexOf('blackbar') >= 0);
				var looksLikeLoadingOverlay = isPreStartReadyBtn || gfxLooksLikeLoading
					|| (onOther && cancelledPreStartTimer)
					|| (kl.indexOf('load') >= 0 || kl.indexOf('fade') >= 0 || kl.indexOf('black') >= 0
					|| kl.indexOf('blank') >= 0 || kl.indexOf('curtain') >= 0 || kl.indexOf('wait') >= 0
					|| kl.indexOf('preload') >= 0 || kl.indexOf('transition') >= 0 || kl.indexOf('cutscene') >= 0
					|| kl.indexOf('cover') >= 0 || kl.indexOf('splash') >= 0 || kl.indexOf('tip') >= 0
					|| kl.indexOf('fact') >= 0 || kl.indexOf('pressenter') >= 0 || kl == 'bar' || kl == 'bar2'
					|| kl == 'bar3' || kl == 'bg' || kl == 'screen');
				if (looksLikeLoadingOverlay && (!isLoopingAnim || gfxLooksLikeLoading || isPreStartReadyBtn))
				{
					FlxTween.cancelTweensOf(spr);
					if (isPreStartReadyBtn)
					{
						spr.alpha = 0;
						spr.visible = false;
					}
					else
					{
						FlxTween.tween(spr, {alpha: 0}, 0.25, {
							ease: FlxEase.quadOut,
							onComplete: function(_) { if (spr != null) spr.visible = false; }
						});
					}
				}
			}
		}
		for (tk in timersToCancel)
			variables.remove(tk);
	}

	function buildOnlineWaitShadowSprite(x:Float, y:Float, w:Int, h:Int, cam:FlxCamera):FlxSprite
	{
		var padX = 34;
		var padY = 34;
		var dropY = 8;
		var bw:Int = w + padX * 2;
		var bh:Int = h + padY * 2;
		var bmp = new openfl.display.BitmapData(bw, bh, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		// 8 concentric soft feathered shadow passes behind the card (zero hard border)
		for (layer in 0...8)
		{
			var spread = (7 - layer) * 3.6;
			var a = 0.032 + (layer * 0.022);
			var rad = 22.0 + spread * 0.75;
			g.beginFill(0x03050B, a);
			g.drawRoundRect(padX - spread, padY + dropY - spread * 0.85, w + spread * 2.0, h + spread * 1.85, rad * 2.0, rad * 2.0);
			g.endFill();
		}
		bmp.draw(sh, null, null, null, null, true);
		var spr = new FlxSprite(x - padX, y - padY);
		spr.loadGraphic(bmp, false, 0, 0, true);
		try { bmp.dispose(); } catch (_:Dynamic) {}
		spr.antialiasing = true;
		spr.scrollFactor.set();
		if (cam != null) spr.cameras = [cam];
		return spr;
	}

	static inline final ONLINE_WAIT_CARD_W:Int = 348;
	static inline final ONLINE_WAIT_CARD_H:Int = 72;
	static inline final ONLINE_WAIT_COMPACT_W:Int = 228;
	static inline final ONLINE_WAIT_COMPACT_H:Int = 46;

	function buildOnlineWaitSpinnerBmp(size:Int, accentCol:Int, trackCol:Int = 0x28FFFFFF, sweepDeg:Float = 105.0, strokeW:Float = 3.2):openfl.display.BitmapData
	{
		var hi = size * 2;
		var bmp = new openfl.display.BitmapData(hi, hi, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var c = hi * 0.5;
		var r = c - strokeW - 1.5;
		g.lineStyle(strokeW * 2.0, trackCol & 0xFFFFFF, ((trackCol >>> 24) & 0xFF) / 255.0);
		g.drawCircle(c, c, r);
		if (sweepDeg > 0.5)
		{
			g.lineStyle(strokeW * 2.0, accentCol & 0xFFFFFF, ((accentCol >>> 24) & 0xFF) / 255.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			var segs = Std.int(Math.max(8, Math.ceil(sweepDeg / 7.5)));
			var startRad = -Math.PI * 0.5;
			var totalRad = sweepDeg * Math.PI / 180.0;
			g.moveTo(c + Math.cos(startRad) * r, c + Math.sin(startRad) * r);
			for (i in 1...segs + 1)
			{
				var a = startRad + totalRad * (i / segs);
				g.lineTo(c + Math.cos(a) * r, c + Math.sin(a) * r);
			}
		}
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	function drawOnlineWaitArcBmp(ratio:Float):Void
	{
		if (_onlineWaitArcBmp == null) return;
		var hi = _onlineWaitArcBmp.width;
		_onlineWaitArcBmp.lock();
		_onlineWaitArcBmp.fillRect(_onlineWaitArcBmp.rect, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var c = hi * 0.5;
		var strokeW = 3.0;
		var r = c - strokeW - 1.5;
		g.lineStyle(strokeW * 2.0, 0xFFFFFF, 0.16);
		g.drawCircle(c, c, r);
		var clamped = Math.max(0.0, Math.min(1.0, ratio));
		if (clamped > 0.01)
		{
			var sweep = 360.0 * clamped;
			var segs = Std.int(Math.max(6, Math.ceil(sweep / 8.0)));
			var startRad = -Math.PI * 0.5;
			var totalRad = sweep * Math.PI / 180.0;
			g.lineStyle(strokeW * 2.0, 0x22C55E, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			g.moveTo(c + Math.cos(startRad) * r, c + Math.sin(startRad) * r);
			for (i in 1...segs + 1)
			{
				var a = startRad + totalRad * (i / segs);
				g.lineTo(c + Math.cos(a) * r, c + Math.sin(a) * r);
			}
		}
		_onlineWaitArcBmp.draw(sh, null, null, null, null, true);
		_onlineWaitArcBmp.unlock();
		#if (lime && openfl)
		if (_onlineWaitArcBmp.image != null)
		{
			_onlineWaitArcBmp.image.dirty = true;
			_onlineWaitArcBmp.image.version++;
		}
		#end
		if (onlineWaitArc != null) onlineWaitArc.dirty = true;
	}

	function rebuildOnlineWaitBackdrop(force:Bool = false):Void
	{
		if (onlineWaitBg == null || onlineWaitCompactBg == null) return;
		if (!force && _onlineWaitBackdropCaptured) return;
		var bd:openfl.display.BitmapData = null;
		if (camGame != null)
			bd = online.OnlineUiKit.captureStageBackdropBlur(this, camGame, 0xFF0E111A);
		var cardX = (FlxG.width - ONLINE_WAIT_CARD_W) * 0.5;
		var cardY = _onlineWaitBaseY;
		var cardBmp = online.OnlineUiKit.buildFrostedCardBitmap(bd, cardX, cardY, ONLINE_WAIT_CARD_W, ONLINE_WAIT_CARD_H, ONLINE_WAIT_CARD_H * 0.5, 0x8E121620, 0x66FFFFFF, 1.15, 0.13);
		onlineWaitBg.loadGraphic(cardBmp, false, 0, 0, true);
		onlineWaitBg.centerOrigin();
		try { cardBmp.dispose(); } catch (_:Dynamic) {}

		var compX = (FlxG.width - ONLINE_WAIT_COMPACT_W) * 0.5;
		var compY = _onlineWaitBaseY + (ONLINE_WAIT_CARD_H - ONLINE_WAIT_COMPACT_H) * 0.5;
		var compBmp = online.OnlineUiKit.buildFrostedCardBitmap(bd, compX, compY, ONLINE_WAIT_COMPACT_W, ONLINE_WAIT_COMPACT_H, ONLINE_WAIT_COMPACT_H * 0.5, 0x8E121620, 0x66FFFFFF, 1.15, 0.13);
		onlineWaitCompactBg.loadGraphic(compBmp, false, 0, 0, true);
		onlineWaitCompactBg.centerOrigin();
		try { compBmp.dispose(); } catch (_:Dynamic) {}

		if (bd != null)
		{
			_onlineWaitBackdropCaptured = true;
			try { bd.dispose(); } catch (_:Dynamic) {}
		}
	}

	function syncOnlineWaitModeLayout(mode:Int):Void
	{
		if (mode == _onlineWaitLastMode) return;
		_onlineWaitLastMode = mode;
		if (mode == 1)
		{
			if (onlineWaitTxt != null)
			{
				onlineWaitTxt.fieldWidth = 166;
				onlineWaitTxt.wordWrap = false;
				onlineWaitTxt.setFormat(Paths.font('loadScreenBold.ttf'), 16, 0xFFF6F8FC, LEFT);
			}
		}
		else
		{
			if (onlineWaitTxt != null)
			{
				onlineWaitTxt.fieldWidth = 200;
				onlineWaitTxt.wordWrap = false;
				onlineWaitTxt.setFormat(Paths.font('loadScreenBold.ttf'), 17, 0xFFF6F8FC, LEFT);
				onlineWaitTxt.text = (mode == 2) ? 'Song finished' : 'Syncing players';
			}
			if (onlineWaitSubTxt != null)
				onlineWaitSubTxt.text = (mode == 2) ? 'Waiting for players...' : 'Waiting for opponent...';
			if (onlineWaitChipTxt != null && mode == 0 && _onlineWaitReadyTotal > 0)
				onlineWaitChipTxt.text = _onlineWaitReadyCount + ' / ' + _onlineWaitReadyTotal;
		}
	}

	function initOnlineWaitBanner(cam:FlxCamera):Void
	{
		_onlineWaitCam = cam;
		_onlineWaitBaseY = FlxG.height * 0.43;
		_onlineWaitBackdropCaptured = false;
		var cardX = (FlxG.width - ONLINE_WAIT_CARD_W) * 0.5;
		var compX = (FlxG.width - ONLINE_WAIT_COMPACT_W) * 0.5;
		var compY = _onlineWaitBaseY + (ONLINE_WAIT_CARD_H - ONLINE_WAIT_COMPACT_H) * 0.5;

		onlineWaitShadow = buildOnlineWaitShadowSprite(cardX, _onlineWaitBaseY, ONLINE_WAIT_CARD_W, ONLINE_WAIT_CARD_H, cam);
		add(onlineWaitShadow);

		onlineWaitCompactShadow = buildOnlineWaitShadowSprite(compX, compY, ONLINE_WAIT_COMPACT_W, ONLINE_WAIT_COMPACT_H, cam);
		add(onlineWaitCompactShadow);

		onlineWaitBg = new FlxSprite(cardX, _onlineWaitBaseY);
		var cardBmp = online.OnlineUiKit.buildFrostedCardBitmap(null, cardX, _onlineWaitBaseY, ONLINE_WAIT_CARD_W, ONLINE_WAIT_CARD_H, ONLINE_WAIT_CARD_H * 0.5, 0x9E141822, 0x66FFFFFF, 1.15, 0.13);
		onlineWaitBg.loadGraphic(cardBmp, false, 0, 0, true);
		onlineWaitBg.centerOrigin();
		try { cardBmp.dispose(); } catch (_:Dynamic) {}
		onlineWaitBg.antialiasing = true;
		onlineWaitBg.scrollFactor.set();
		if (cam != null) onlineWaitBg.cameras = [cam];
		add(onlineWaitBg);

		onlineWaitCompactBg = new FlxSprite(compX, compY);
		var compBmp = online.OnlineUiKit.buildFrostedCardBitmap(null, compX, compY, ONLINE_WAIT_COMPACT_W, ONLINE_WAIT_COMPACT_H, ONLINE_WAIT_COMPACT_H * 0.5, 0x9E141822, 0x66FFFFFF, 1.15, 0.13);
		onlineWaitCompactBg.loadGraphic(compBmp, false, 0, 0, true);
		onlineWaitCompactBg.centerOrigin();
		try { compBmp.dispose(); } catch (_:Dynamic) {}
		onlineWaitCompactBg.antialiasing = true;
		onlineWaitCompactBg.scrollFactor.set();
		if (cam != null) onlineWaitCompactBg.cameras = [cam];
		add(onlineWaitCompactBg);

		// spinning circular arc (blue for syncing, amber for finished)
		// NOTE: spinBmp is 2x supersampled (72x72), so origin MUST be center (36, 36) after updateHitbox()!
		var spinSz = 36;
		var spinBmp = buildOnlineWaitSpinnerBmp(spinSz, 0xFF277AF7, 0x26FFFFFF, 108.0, 3.2);
		onlineWaitSpinner = new FlxSprite(cardX + 20, _onlineWaitBaseY + (ONLINE_WAIT_CARD_H - spinSz) * 0.5);
		onlineWaitSpinner.loadGraphic(spinBmp, false, 0, 0, true);
		try { spinBmp.dispose(); } catch (_:Dynamic) {}
		onlineWaitSpinner.setGraphicSize(spinSz, spinSz);
		onlineWaitSpinner.updateHitbox();
		onlineWaitSpinner.origin.set(spinSz, spinSz);
		onlineWaitSpinner.antialiasing = true;
		onlineWaitSpinner.scrollFactor.set();
		if (cam != null) onlineWaitSpinner.cameras = [cam];
		add(onlineWaitSpinner);

		// shrinking green radial arc for ultra-compact Starting pill (2x supersampled 48x48 -> origin 24,24)
		var arcSz = 24;
		if (_onlineWaitArcBmp != null) { try { _onlineWaitArcBmp.dispose(); } catch (_:Dynamic) {} _onlineWaitArcBmp = null; }
		_onlineWaitArcBmp = new openfl.display.BitmapData(arcSz * 2, arcSz * 2, true, 0x00000000);
		onlineWaitArc = new FlxSprite(compX + 18, compY + (ONLINE_WAIT_COMPACT_H - arcSz) * 0.5);
		onlineWaitArc.loadGraphic(_onlineWaitArcBmp);
		onlineWaitArc.setGraphicSize(arcSz, arcSz);
		onlineWaitArc.updateHitbox();
		onlineWaitArc.origin.set(arcSz, arcSz);
		onlineWaitArc.antialiasing = true;
		onlineWaitArc.scrollFactor.set();
		if (cam != null) onlineWaitArc.cameras = [cam];
		add(onlineWaitArc);
		drawOnlineWaitArcBmp(1.0);

		// primary title (shared between syncing, starting & finished; plain FlxText scale=1.0)
		onlineWaitTxt = new FlxText(cardX + 70, _onlineWaitBaseY + 15, 200, 'Syncing players', 17);
		onlineWaitTxt.setFormat(Paths.font('loadScreenBold.ttf'), 17, 0xFFF6F8FC, LEFT);
		onlineWaitTxt.antialiasing = true;
		onlineWaitTxt.scrollFactor.set();
		if (cam != null) onlineWaitTxt.cameras = [cam];
		add(onlineWaitTxt);

		// secondary subtitle (mode 0 / 2)
		onlineWaitSubTxt = new FlxText(cardX + 70, _onlineWaitBaseY + 39, 200, 'Waiting for opponent...', 12);
		onlineWaitSubTxt.setFormat(Paths.font('loadScreen.ttf'), 12, 0xB8C6D4E6, LEFT);
		onlineWaitSubTxt.antialiasing = true;
		onlineWaitSubTxt.scrollFactor.set();
		if (cam != null) onlineWaitSubTxt.cameras = [cam];
		add(onlineWaitSubTxt);

		// right pill chip ("1 / 2" or "30s")
		var chipW = 56;
		var chipH = 28;
		var chipX = cardX + ONLINE_WAIT_CARD_W - 18 - chipW;
		var chipY = _onlineWaitBaseY + (ONLINE_WAIT_CARD_H - chipH) * 0.5;
		var chipBmp = new openfl.display.BitmapData(chipW, chipH, true, 0x00000000);
		var chipSh = new openfl.display.Shape();
		var cg = chipSh.graphics;
		cg.beginFill(0xFFFFFF, 0.14);
		cg.drawRoundRect(0.5, 0.5, chipW - 1, chipH - 1, chipH - 1, chipH - 1);
		cg.endFill();
		cg.lineStyle(1.0, 0xFFFFFF, 0.22);
		cg.drawRoundRect(0.5, 0.5, chipW - 1, chipH - 1, chipH - 1, chipH - 1);
		chipBmp.draw(chipSh, null, null, null, null, true);
		onlineWaitChipBg = new FlxSprite(chipX, chipY);
		onlineWaitChipBg.loadGraphic(chipBmp, false, 0, 0, true);
		try { chipBmp.dispose(); } catch (_:Dynamic) {}
		onlineWaitChipBg.antialiasing = true;
		onlineWaitChipBg.scrollFactor.set();
		if (cam != null) onlineWaitChipBg.cameras = [cam];
		add(onlineWaitChipBg);

		var initTotal:Int = (online.OnlineManager.room != null && online.OnlineManager.room.members != null && online.OnlineManager.room.members.length > 0)
			? online.OnlineManager.room.members.length : 2;
		_onlineWaitReadyCount = 0;
		_onlineWaitReadyTotal = initTotal;
		onlineWaitChipTxt = new FlxText(chipX, chipY + 5, chipW, '0 / ' + initTotal, 13);
		onlineWaitChipTxt.setFormat(Paths.font('loadScreenBold.ttf'), 13, 0xFFF4F6FA, CENTER);
		onlineWaitChipTxt.antialiasing = true;
		onlineWaitChipTxt.scrollFactor.set();
		if (cam != null) onlineWaitChipTxt.cameras = [cam];
		add(onlineWaitChipTxt);

		// legacy fields unused by new capsules (kept null for compatibility)
		onlineWaitAccentTrack = null;
		onlineWaitAccentBar = null;

		_onlineWaitAnimT = 0.0;
		_onlineWaitAlpha = 0.0;
		_onlineWaitMode = 0;
		_onlineWaitLastMode = -1;
		_onlineWaitLastRatio = -1.0;
		_onlineWaitLastTenths = -1;
		_onlineWaitVisibleTarget = true;
		applyOnlineWaitBannerVisuals(0.0);
	}

	function setOnlineWaitReadyProgress(readyCount:Int, totalCount:Int):Void
	{
		if (totalCount <= 0) return;
		_onlineWaitReadyCount = readyCount;
		_onlineWaitReadyTotal = totalCount;
		if (_onlineWaitMode == 0 && onlineWaitChipTxt != null)
			onlineWaitChipTxt.text = readyCount + ' / ' + totalCount;
	}

	function setOnlineWaitCountdown(remMs:Float):Void
	{
		var clamped = Math.max(0.0, remMs);
		if (_onlineWaitMode != 1)
		{
			_onlineWaitMode = 1;
			_onlineWaitCountdownMaxMs = Math.max(400.0, clamped);
			_onlineWaitLastTenths = -1;
			_onlineWaitLastRatio = -1.0;
			syncOnlineWaitModeLayout(1);
		}
		_onlineWaitCountdownRemMs = clamped;
		if (onlineWaitTxt != null)
		{
			var tenths = Std.int(Math.max(1, Math.ceil(clamped / 100.0)));
			if (tenths != _onlineWaitLastTenths)
			{
				_onlineWaitLastTenths = tenths;
				var secInt = Std.int(Math.floor(tenths / 10));
				var secFrac = tenths % 10;
				onlineWaitTxt.text = 'Starting · ' + secInt + '.' + secFrac + 's';
			}
		}
		setOnlineWaitBannerVisible(true, false);
	}

	function setOnlineWaitFinished(remSec:Int):Void
	{
		if (_onlineWaitMode != 2)
		{
			_onlineWaitMode = 2;
			if (onlineWaitSpinner != null)
			{
				var spinBmp = buildOnlineWaitSpinnerBmp(36, 0xFFF59E0B, 0x26FFFFFF, 108.0, 3.2);
				onlineWaitSpinner.loadGraphic(spinBmp, false, 0, 0, true);
				try { spinBmp.dispose(); } catch (_:Dynamic) {}
				onlineWaitSpinner.setGraphicSize(36, 36);
				onlineWaitSpinner.updateHitbox();
				onlineWaitSpinner.origin.set(36, 36);
			}
			syncOnlineWaitModeLayout(2);
		}
		if (onlineWaitTxt != null) onlineWaitTxt.text = 'Song finished';
		if (onlineWaitSubTxt != null) onlineWaitSubTxt.text = 'Waiting for players...';
		if (onlineWaitChipTxt != null) onlineWaitChipTxt.text = remSec + 's';
		setOnlineWaitBannerVisible(true, false);
	}

	function buildOnlineWaitCardSprite(x:Float, y:Float, w:Int, h:Int, cam:FlxCamera):FlxSprite
	{
		var bmp = online.OnlineUiKit.buildFrostedCardBitmap(null, x, y, w, h, h * 0.5, 0x58141822, 0x54FFFFFF, 1.1, 0.13);
		var spr = new FlxSprite(x, y);
		spr.loadGraphic(bmp, false, 0, 0, true);
		try { bmp.dispose(); } catch (_:Dynamic) {}
		spr.antialiasing = true;
		spr.scrollFactor.set();
		if (cam != null) spr.cameras = [cam];
		return spr;
	}

	function setOnlineWaitBannerVisible(show:Bool, instant:Bool = false)
	{
		_onlineWaitVisibleTarget = show;
		if (show)
		{
			if (instant) _onlineWaitAlpha = 1.0;
			applyOnlineWaitBannerVisuals(0.0);
		}
		else if (instant)
		{
			_onlineWaitAlpha = 0.0;
			applyOnlineWaitBannerVisuals(0.0);
		}
	}

	function updateOnlineWaitBanner(elapsed:Float)
	{
		if (onlineWaitBg == null || onlineWaitTxt == null) return;
		var dt = Math.min(0.05, Math.max(0.0, elapsed));
		_onlineWaitAnimT += dt;
		if (_onlineWaitVisibleTarget)
			_onlineWaitAlpha = Math.min(1.0, _onlineWaitAlpha + dt * 5.2);
		else
			_onlineWaitAlpha = Math.max(0.0, _onlineWaitAlpha - dt * 6.0);
		if (_onlineWaitAlpha > 0.02 && !_onlineWaitBackdropCaptured && _onlineWaitAnimT > 0.04)
			rebuildOnlineWaitBackdrop(false);
		applyOnlineWaitBannerVisuals(dt);
	}

	function applyOnlineWaitBannerVisuals(dt:Float)
	{
		var vis = (_onlineWaitAlpha > 0.005);
		var isCompact = (_onlineWaitMode == 1);
		if (onlineWaitShadow != null) onlineWaitShadow.visible = (vis && !isCompact);
		if (onlineWaitCompactShadow != null) onlineWaitCompactShadow.visible = (vis && isCompact);
		if (onlineWaitBg != null) onlineWaitBg.visible = (vis && !isCompact);
		if (onlineWaitCompactBg != null) onlineWaitCompactBg.visible = (vis && isCompact);
		if (onlineWaitSpinner != null) onlineWaitSpinner.visible = (vis && !isCompact);
		if (onlineWaitArc != null) onlineWaitArc.visible = (vis && isCompact);
		if (onlineWaitTxt != null) onlineWaitTxt.visible = vis;
		if (onlineWaitSubTxt != null) onlineWaitSubTxt.visible = (vis && !isCompact);
		if (onlineWaitChipBg != null) onlineWaitChipBg.visible = (vis && !isCompact);
		if (onlineWaitChipTxt != null) onlineWaitChipTxt.visible = (vis && !isCompact);
		if (!vis) return;

		syncOnlineWaitModeLayout(_onlineWaitMode);

		var easeA = 1.0 - Math.pow(1.0 - _onlineWaitAlpha, 3.0);
		var idleFloat = Math.sin(_onlineWaitAnimT * 2.4) * (isCompact ? 1.2 : 2.0) * easeA;
		var liftY = (1.0 - easeA) * 12.0;
		var cardY:Float = _onlineWaitBaseY + liftY + idleFloat;
		var compY:Float = _onlineWaitBaseY + (ONLINE_WAIT_CARD_H - ONLINE_WAIT_COMPACT_H) * 0.5 + liftY + idleFloat;
		var cardX:Float = (FlxG.width - ONLINE_WAIT_CARD_W) * 0.5;
		var compX:Float = (FlxG.width - ONLINE_WAIT_COMPACT_W) * 0.5;
		var sc = 0.94 + 0.06 * easeA;

		if (isCompact)
		{
			if (onlineWaitCompactShadow != null)
			{
				onlineWaitCompactShadow.setPosition(compX - 34, compY - 34);
				onlineWaitCompactShadow.scale.set(sc, sc);
				onlineWaitCompactShadow.alpha = easeA * 0.65;
			}
			if (onlineWaitCompactBg != null)
			{
				onlineWaitCompactBg.setPosition(compX, compY);
				onlineWaitCompactBg.scale.set(sc, sc);
				onlineWaitCompactBg.alpha = easeA;
			}
			if (onlineWaitArc != null)
			{
				var ratio = Math.max(0.0, Math.min(1.0, _onlineWaitCountdownRemMs / Math.max(250.0, _onlineWaitCountdownMaxMs)));
				if (Math.abs(ratio - _onlineWaitLastRatio) >= 0.015)
				{
					_onlineWaitLastRatio = ratio;
					drawOnlineWaitArcBmp(ratio);
				}
				onlineWaitArc.setPosition(compX + 18, compY + (ONLINE_WAIT_COMPACT_H - 24) * 0.5);
				onlineWaitArc.alpha = easeA;
			}
			if (onlineWaitTxt != null)
			{
				onlineWaitTxt.setPosition(compX + 52, compY + 12);
				onlineWaitTxt.alpha = easeA;
			}
		}
		else
		{
			if (onlineWaitShadow != null)
			{
				onlineWaitShadow.setPosition(cardX - 34, cardY - 34);
				onlineWaitShadow.scale.set(sc, sc);
				onlineWaitShadow.alpha = easeA * 0.65;
			}
			if (onlineWaitBg != null)
			{
				onlineWaitBg.setPosition(cardX, cardY);
				onlineWaitBg.scale.set(sc, sc);
				onlineWaitBg.alpha = easeA;
			}
			if (onlineWaitSpinner != null)
			{
				onlineWaitSpinner.setPosition(cardX + 20, cardY + (ONLINE_WAIT_CARD_H - 36) * 0.5);
				onlineWaitSpinner.angle = (_onlineWaitAnimT * 290.0) % 360.0;
				onlineWaitSpinner.alpha = easeA;
			}
			if (onlineWaitTxt != null)
			{
				onlineWaitTxt.setPosition(cardX + 70, cardY + 15);
				onlineWaitTxt.alpha = easeA;
			}
			if (onlineWaitSubTxt != null)
			{
				onlineWaitSubTxt.setPosition(cardX + 70, cardY + 39);
				onlineWaitSubTxt.alpha = easeA;
			}
			var chipX = cardX + ONLINE_WAIT_CARD_W - 18 - 56;
			var chipY = cardY + (ONLINE_WAIT_CARD_H - 28) * 0.5;
			if (onlineWaitChipBg != null)
			{
				onlineWaitChipBg.setPosition(chipX, chipY);
				onlineWaitChipBg.alpha = easeA;
			}
			if (onlineWaitChipTxt != null)
			{
				onlineWaitChipTxt.setPosition(chipX, chipY + 5);
				onlineWaitChipTxt.alpha = easeA;
			}
		}
	}

	function clearOnlineFairPlayToast()
	{
		if (_onlineFairPlayToastBg != null) { FlxTween.cancelTweensOf(_onlineFairPlayToastBg); remove(_onlineFairPlayToastBg, true); try { _onlineFairPlayToastBg.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastBg = null; }
		if (_onlineFairPlayToastOrb != null) { FlxTween.cancelTweensOf(_onlineFairPlayToastOrb); remove(_onlineFairPlayToastOrb, true); try { _onlineFairPlayToastOrb.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastOrb = null; }
		if (_onlineFairPlayToastTxt != null) { FlxTween.cancelTweensOf(_onlineFairPlayToastTxt); remove(_onlineFairPlayToastTxt, true); try { _onlineFairPlayToastTxt.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastTxt = null; }
		if (_onlineFairPlayToastSubTxt != null) { FlxTween.cancelTweensOf(_onlineFairPlayToastSubTxt); remove(_onlineFairPlayToastSubTxt, true); try { _onlineFairPlayToastSubTxt.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastSubTxt = null; }
	}

	function showMiuixOnlineToast(titleStr:String, subStr:String, holdSec:Float = 3.2, withShieldOrb:Bool = true):Void
	{
		clearOnlineFairPlayToast();
		var tw = withShieldOrb ? 336 : 420;
		var th = withShieldOrb ? 64 : 52;
		var tx = (FlxG.width - tw) * 0.5;
		var targetY:Float = 20;

		var toastBackdrop = (camGame != null) ? online.OnlineUiKit.captureStageBackdropBlur(this, camGame, 0xFF0E111A) : null;
		var toastBmp = online.OnlineUiKit.buildFrostedCardBitmap(toastBackdrop, tx, targetY, tw, th, th * 0.5, 0x42121620, 0x56FFFFFF, 1.1, 0.12);
		if (toastBackdrop != null) try { toastBackdrop.dispose(); } catch (_:Dynamic) {}

		_onlineFairPlayToastBg = new FlxSprite(tx, -84);
		_onlineFairPlayToastBg.loadGraphic(toastBmp);
		_onlineFairPlayToastBg.antialiasing = true;
		_onlineFairPlayToastBg.scrollFactor.set();
		_onlineFairPlayToastBg.cameras = [camMobile];
		_onlineFairPlayToastBg.alpha = 0;
		add(_onlineFairPlayToastBg);

		var textX:Float = tx + 20;
		var textW:Float = tw - 40;
		if (withShieldOrb)
		{
			var orbSz = 46;
			var orbBmp = new openfl.display.BitmapData(orbSz * 2, orbSz * 2, true, 0x00000000);
			var orbSh = new openfl.display.Shape();
			var og = orbSh.graphics;
			var oc = orbSz * 1.0;
			var m = new openfl.geom.Matrix();
			m.createGradientBox(orbSz * 2, orbSz * 2, Math.PI * 0.35, 0, 0);
			og.beginGradientFill(openfl.display.GradientType.LINEAR, [0x277AF7, 0x4B84D8, 0xF0B232], [0.58, 0.42, 0.48], [0, 145, 255], m);
			og.drawCircle(oc, oc, orbSz - 1.5);
			og.endFill();
			og.lineStyle(2.0, 0xFFFFFF, 0.38);
			og.drawCircle(oc, oc, orbSz - 1.5);
			var sw = orbSz * 2.0;
			og.lineStyle(4.2, 0xF5F8FF, 0.96);
			og.moveTo(oc, sw * 0.24);
			og.lineTo(sw * 0.72, sw * 0.33);
			og.lineTo(sw * 0.70, sw * 0.54);
			og.curveTo(sw * 0.66, sw * 0.70, oc, sw * 0.76);
			og.curveTo(sw * 0.34, sw * 0.70, sw * 0.30, sw * 0.54);
			og.lineTo(sw * 0.28, sw * 0.33);
			og.lineTo(oc, sw * 0.24);
			og.lineStyle(3.4, 0xF5F8FF, 0.96);
			og.drawRoundRect(oc - 10, sw * 0.49, 20, 15, 5, 5);
			og.moveTo(oc - 5.5, sw * 0.49);
			og.curveTo(oc, sw * 0.36, oc + 5.5, sw * 0.49);
			orbBmp.draw(orbSh, null, null, null, null, true);

			_onlineFairPlayToastOrb = new FlxSprite(tx + 9, -75, orbBmp);
			_onlineFairPlayToastOrb.setGraphicSize(orbSz, orbSz);
			_onlineFairPlayToastOrb.updateHitbox();
			_onlineFairPlayToastOrb.antialiasing = true;
			_onlineFairPlayToastOrb.scrollFactor.set();
			_onlineFairPlayToastOrb.cameras = [camMobile];
			_onlineFairPlayToastOrb.alpha = 0;
			add(_onlineFairPlayToastOrb);

			textX = tx + 9 + orbSz + 14;
			textW = tw - (textX - tx) - 20;
		}

		var titleY:Float = withShieldOrb ? (targetY + 11) : (targetY + 14);
		_onlineFairPlayToastTxt = new FlxText(textX, titleY - 104, textW, titleStr, withShieldOrb ? 18 : 14);
		_onlineFairPlayToastTxt.setFormat(Paths.font('loadScreenBold.ttf'), withShieldOrb ? 18 : 14, 0xFFF6F8FC, withShieldOrb ? FlxTextAlign.LEFT : FlxTextAlign.CENTER);
		_onlineFairPlayToastTxt.antialiasing = true;
		_onlineFairPlayToastTxt.scrollFactor.set();
		_onlineFairPlayToastTxt.cameras = [camMobile];
		_onlineFairPlayToastTxt.alpha = 0;
		add(_onlineFairPlayToastTxt);

		if (subStr != null && subStr.length > 0)
		{
			_onlineFairPlayToastSubTxt = new FlxText(textX, targetY + 34 - 104, textW, subStr, 13);
			_onlineFairPlayToastSubTxt.setFormat(Paths.font('loadScreen.ttf'), 13, 0xFFCDD4E0, FlxTextAlign.LEFT);
			_onlineFairPlayToastSubTxt.antialiasing = true;
			_onlineFairPlayToastSubTxt.scrollFactor.set();
			_onlineFairPlayToastSubTxt.cameras = [camMobile];
			_onlineFairPlayToastSubTxt.alpha = 0;
			add(_onlineFairPlayToastSubTxt);
		}

		FlxTween.tween(_onlineFairPlayToastBg, {y: targetY, alpha: 1}, 0.44, {ease: FlxEase.backOut});
		if (_onlineFairPlayToastOrb != null) FlxTween.tween(_onlineFairPlayToastOrb, {y: targetY + 9, alpha: 1}, 0.44, {ease: FlxEase.backOut});
		FlxTween.tween(_onlineFairPlayToastTxt, {y: titleY, alpha: 1}, 0.44, {ease: FlxEase.backOut});
		if (_onlineFairPlayToastSubTxt != null) FlxTween.tween(_onlineFairPlayToastSubTxt, {y: targetY + 34, alpha: 1}, 0.44, {ease: FlxEase.backOut});

		_onlineInfoBannerTimer = new FlxTimer().start(holdSec, function(_)
		{
			_onlineInfoBannerTimer = null;
			if (_onlineFairPlayToastBg != null) FlxTween.tween(_onlineFairPlayToastBg, {y: -84, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
			if (_onlineFairPlayToastOrb != null) FlxTween.tween(_onlineFairPlayToastOrb, {y: -75, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
			if (_onlineFairPlayToastTxt != null) FlxTween.tween(_onlineFairPlayToastTxt, {y: -73, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
			if (_onlineFairPlayToastSubTxt != null) FlxTween.tween(_onlineFairPlayToastSubTxt, {y: -50, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
		});
	}

	function showOnlineInfoBanner(text:String)
	{
		if (_onlineInfoBannerTimer != null) { try _onlineInfoBannerTimer.cancel() catch (_:Dynamic) {} _onlineInfoBannerTimer = null; }
		showMiuixOnlineToast(text, '', 3.8, false);
	}

	var _onlineClockDriftStreak:Int = 0;
	var _onlineClockDriftSign:Int = 0;

	function refreshOnlineOppHud(immediate:Bool = false)
	{
		if (onlineLeaderboard == null) return;
		if (immediate)
			onlineLeaderboard.refresh(songScore);
		else
			onlineLeaderboard.markDirty();
	}

	function normalizeOnlineOpponentHurtNotes()
	{
		if (!isOnlineMatch() || onlineForcedSingleSide != 0) return;
		var fixedAny = false;
		if (unspawnNotes != null)
		{
			for (n in unspawnNotes)
			{
				if (n != null && !n.mustPress && n.hitCausesMiss && !n.ignoreNote)
				{
					n.hitCausesMiss = false;
					fixedAny = true;
				}
			}
		}
		if (notes != null)
		{
			for (n in notes.members)
			{
				if (n != null && !n.mustPress && n.hitCausesMiss && !n.ignoreNote)
				{
					n.hitCausesMiss = false;
					fixedAny = true;
				}
			}
		}
		if (!fixedAny && (onlineBfNoteCount > 0 || onlineDadNoteCount > 0)) return;

		var bfCnt = 0;
		var dadCnt = 0;
		if (unspawnNotes != null)
		{
			for (n in unspawnNotes)
			{
				if (n == null || n.isSustainNote || n.ignoreNote || n.hitCausesMiss) continue;
				if (n.mustPress) bfCnt++;
				else dadCnt++;
			}
		}
		if (notes != null)
		{
			for (n in notes.members)
			{
				if (n == null || n.isSustainNote || n.ignoreNote || n.hitCausesMiss) continue;
				if (n.mustPress) bfCnt++;
				else dadCnt++;
			}
		}
		onlineBfNoteCount = bfCnt;
		onlineDadNoteCount = dadCnt;
		onlineForcedSingleSide = 0;
		onlineScoreMult = 1.0;
		var roomSideMode:String = online.OnlineManager.getRoomSideMode();
		if (roomSideMode == 'bf' && onlineBfNoteCount > 0)
			onlineForcedSingleSide = 1;
		else if (roomSideMode == 'dad' && onlineDadNoteCount > 0)
			onlineForcedSingleSide = -1;
		else if (onlineDadNoteCount == 0 && onlineBfNoteCount > 0)
			onlineForcedSingleSide = 1;
		else if (onlineBfNoteCount == 0 && onlineDadNoteCount > 0)
			onlineForcedSingleSide = -1;
		else if (onlineBfNoteCount > 0 && onlineDadNoteCount > 0 && onlineBfNoteCount != onlineDadNoteCount)
		{
			var maxNotes = Math.max(onlineBfNoteCount, onlineDadNoteCount);
			var myNotes:Float = onlinePlaysAsBF() ? onlineBfNoteCount : onlineDadNoteCount;
			if (myNotes > 0)
				onlineScoreMult = maxNotes / myNotes;
		}
	}

	public var _songComboStackingOverride:Null<Bool> = null;
	public static inline function isEffectiveComboStacking():Bool
	{
		return (instance != null && instance._songComboStackingOverride != null)
			? instance._songComboStackingOverride
			: (ClientPrefs.data != null ? ClientPrefs.data.comboStacking : true);
	}

	public inline function isNotesOnlyMode():Bool
	{
		return ClientPrefs.data.notesOnly || (isOnlineMatch() && online.OnlineManager.isNotesOnlyMode());
	}

	function applyNotesOnlyCameraState(resetHudAlpha:Bool = false)
	{
		// never write FlxG.cameras.bgColor = BLACK: Flixel loops every camera in FlxG.cameras.list
		// turning overlay cameras (camHUD, camOther, camMobile) opaque black on top of the notes
		if (camGame != null)
		{
			camGame.bgColor = FlxColor.BLACK;
			camGame.visible = true;
		}
		for (ov in [camEdgeHUD, camOnlineChat, camHUD, camEdgeOther, camOther, camFairNotes, camHitbox, camMobile])
			if (ov != null && ov.bgColor.alpha != 0) ov.bgColor = 0x00000000;
		if (camHUD != null)
		{
			camHUD.visible = true;
			if (resetHudAlpha) camHUD.alpha = 1.0;
		}
		if (noteGroup != null && !noteGroup.visible) noteGroup.visible = true;
		if (camCutscene != null) camCutscene.visible = false;
		if (camCutouts != null) camCutouts.visible = false;
		if (uiGroup != null) uiGroup.visible = false;
		if (comboGroup != null) comboGroup.visible = false;
		if (onlineRemoteComboGroup != null) onlineRemoteComboGroup.visible = false;
		if (onlineRemoteNameGroup != null) onlineRemoteNameGroup.visible = false;
		if (boyfriendGroup != null) boyfriendGroup.visible = false;
		if (dadGroup != null) dadGroup.visible = false;
		if (gfGroup != null) gfGroup.visible = false;
	}

	inline function isHudHidden():Bool
	{
		return ClientPrefs.data.hideHud || isNotesOnlyMode();
	}

	public static function isNotesOnlyAllowedScript(scriptPath:String):Bool
	{
		if (scriptPath == null || scriptPath.length == 0)
			return false;

		var norm = scriptPath.replace('\\', '/').toLowerCase();
		if (norm.contains('/custom_notetypes/') || norm.startsWith('custom_notetypes/')
			|| norm.contains('/notekinds/') || norm.startsWith('scripts/notekinds/'))
			return true;

		var slashIdx:Int = norm.lastIndexOf('/');
		var baseName:String = (slashIdx >= 0) ? norm.substr(slashIdx + 1) : norm;
		if (baseName.contains('modchart') || baseName.contains('notemod') || baseName.contains('playfield')
			|| baseName.contains('strum') || baseName.contains('scrollspeed') || baseName.contains('scroll_speed')
			|| baseName.contains('keycount') || baseName.contains('mania'))
			return true;

		#if sys
		try
		{
			if (FileSystem.exists(scriptPath) && !FileSystem.isDirectory(scriptPath))
			{
				var st = FileSystem.stat(scriptPath);
				if (st != null && st.size > 0 && st.size < 524288)
				{
					var src = File.getContent(scriptPath);
					if (src != null && src.length > 0)
					{
						var lowSrc = src.toLowerCase();
						if (lowSrc.contains('notetween')
							|| lowSrc.contains('strumlinenotes')
							|| lowSrc.contains('playerstrumline')
							|| lowSrc.contains('opponentstrumline')
							|| lowSrc.contains('playerstrums')
							|| lowSrc.contains('opponentstrums')
							|| lowSrc.contains('defaultplayerstrum')
							|| lowSrc.contains('defaultopponentstrum')
							|| lowSrc.contains('unspawnnotes')
							|| lowSrc.contains('songspeed')
							|| lowSrc.contains('scrollspeed')
							|| lowSrc.contains('modchart')
							|| lowSrc.contains('addmodifier')
							|| lowSrc.contains('queueease')
							|| lowSrc.contains('queueset')
							|| lowSrc.contains('setmod(')
							|| lowSrc.contains('playfield')
							|| lowSrc.contains('notemod')
							|| lowSrc.contains('extends notekind')
							|| lowSrc.contains('scriptednotekind')
							|| lowSrc.contains("setpropertyfromgroup('strum")
							|| lowSrc.contains('setpropertyfromgroup("strum')
							|| lowSrc.contains("setpropertyfromgroup('notes")
							|| lowSrc.contains('setpropertyfromgroup("notes')
							|| lowSrc.contains('notetype'))
							return true;
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	static function isNotesOnlySafeSetProperty(propPath:String):Bool
	{
		if (propPath == null || propPath.length == 0) return false;
		var low = propPath.trim().toLowerCase();
		return low.contains('strum')
			|| low.contains('note')
			|| low.contains('scrollspeed')
			|| low.contains('songspeed')
			|| low.startsWith('camhud.');
	}

	public function isBlockedCustomPauseScript(scriptPath:String):Bool
	{
		if (!isOnlineMatch() || scriptPath == null || scriptPath.length == 0)
			return false;

		var norm = scriptPath.replace('\\', '/').toLowerCase();
		var src:String = null;
		#if sys
		try
		{
			if (FileSystem.exists(scriptPath) && !FileSystem.isDirectory(scriptPath))
			{
				var st = FileSystem.stat(scriptPath);
				if (st != null && st.size > 0 && st.size < 262144)
					src = File.getContent(scriptPath);
			}
		}
		catch (_:Dynamic) {}
		#end
		return online.OnlineModSync.isCustomPauseScript(norm, src);
	}

	static inline function isGlobalHudScriptPath(rawPath:String):Bool
	{
		if (rawPath == null || rawPath.length == 0) return false;
		var p = rawPath.replace('\\', '/').toLowerCase();
		return p.startsWith('scripts/') || p.indexOf('/scripts/') >= 0;
	}

	function getHudOnlyGlobalScriptNames():Array<String>
	{
		var out:Array<String> = [];
		#if LUA_ALLOWED
		if (luaArray != null)
		{
			for (script in luaArray)
			{
				if (script == null || script.closed) continue;
				if (isGlobalHudScriptPath(script.scriptName) && script.hasFunction('goodNoteHit') && !script.hasFunction('opponentNoteHit'))
					out.push(script.scriptName);
			}
		}
		#end
		#if HSCRIPT_ALLOWED
		if (hscriptArray != null)
		{
			for (script in hscriptArray)
			{
				if (script == null) continue;
				var pathCheck:String = (script.filePath != null && script.filePath.length > 0) ? script.filePath : script.origin;
				if (isGlobalHudScriptPath(pathCheck) && script.exists('goodNoteHit') && !script.exists('opponentNoteHit'))
				{
					if (script.origin != null && !out.contains(script.origin)) out.push(script.origin);
					if (script.filePath != null && !out.contains(script.filePath)) out.push(script.filePath);
				}
			}
		}
		#end
		return out;
	}

	function callHudOnlyGlobalScriptsGoodNoteHit(note:Note):Bool
	{
		var calledAny = false;
		var leData = Std.int(Math.abs(note.noteData));
		var leType:String = note.noteType;
		var isSus:Bool = note.isSustainNote;
		#if LUA_ALLOWED
		if (luaArray != null)
		{
			if (_hudOnlyLuaCache == null || _hudOnlyLuaCount != luaArray.length)
			{
				_hudOnlyLuaCount = luaArray.length;
				_hudOnlyLuaCache = [];
				for (script in luaArray)
				{
					if (script == null || script.closed) continue;
					if (isGlobalHudScriptPath(script.scriptName) && script.hasFunction('goodNoteHit') && !script.hasFunction('opponentNoteHit'))
						_hudOnlyLuaCache.push(script);
				}
			}
			if (_hudOnlyLuaCache.length > 0)
			{
				var idx:Int = notes != null ? notes.members.indexOf(note) : -1;
				for (script in _hudOnlyLuaCache)
				{
					if (script == null || script.closed) continue;
					_onlineInLocalGoodNoteHit = true;
					script.call('goodNoteHit', [idx, leData, leType, isSus]);
					_onlineInLocalGoodNoteHit = false;
					calledAny = true;
				}
			}
		}
		#end
		#if HSCRIPT_ALLOWED
		if (hscriptArray != null)
		{
			if (_hudOnlyHScriptCache == null || _hudOnlyHScriptCount != hscriptArray.length)
			{
				_hudOnlyHScriptCount = hscriptArray.length;
				_hudOnlyHScriptCache = [];
				for (script in hscriptArray)
				{
					if (script == null) continue;
					var pathCheck:String = (script.filePath != null && script.filePath.length > 0) ? script.filePath : script.origin;
					if (isGlobalHudScriptPath(pathCheck) && script.exists('goodNoteHit') && !script.exists('opponentNoteHit'))
						_hudOnlyHScriptCache.push(script);
				}
			}
			for (script in _hudOnlyHScriptCache)
			{
				if (script == null) continue;
				script.call('goodNoteHit', [note]);
				calledAny = true;
			}
		}
		#end
		return calledAny;
	}

	function alignOnlineSkinAfterStart(target:Character, origCharName:String, grp:flixel.group.FlxSpriteGroup, origIsPlayer:Bool, gfCheck:Bool, ?saveAsLocked:Bool = false)
	{
		if (target == null || grp == null || origCharName == null || origCharName.trim().length == 0) return;
		if (target.curCharacter != null && target.curCharacter.trim().toLowerCase() == origCharName.trim().toLowerCase()) return;

		var origChar:Character = null;
		try
		{
			origChar = new Character(0, 0, origCharName, origIsPlayer);
			if (origChar != null && !origChar.missingCharacter)
			{
				startCharacterPos(origChar, gfCheck);
				origChar.dance();
				target.dance();
				target.normalizeOnlineSkinBaseOffsets();

				var origBounds = online.OnlineCharPreviewUtil.measureVisualBounds(origChar);
				var targetBounds = online.OnlineCharPreviewUtil.measureVisualBounds(target);

				var origH:Float = origBounds.height;
				var curH:Float = targetBounds.height;
				if (origH > 10.0 && curH > 10.0)
				{
					var stScRef = 1.0;
					if (isVSliceSession())
					{
						var vsRoleSc:String = origIsPlayer ? 'bf' : (gfCheck ? 'gf' : 'dad');
						var stPropsSc = backend.VSliceModCompat.getStageCharProps(curStage, vsRoleSc);
						if (stPropsSc != null && stPropsSc.scale > 0.05 && Math.isFinite(stPropsSc.scale))
							stScRef = stPropsSc.scale;
						else
						{
							var biPropsSc = backend.VSliceModCompat.getBuiltinVSliceStageChar(curStage, vsRoleSc);
							if (biPropsSc != null && biPropsSc.scale > 0.05 && Math.isFinite(biPropsSc.scale))
								stScRef = biPropsSc.scale;
						}
					}

					// match OnlineRoomState's saneFloorRef scaling so normal-sized custom skins never blow up
					// when replacing tall or multi-atlas V-Slice characters
					var mult = 1.0;
					var isMicroStageChar = (origH < 320.0 * stScRef);
					var saneFloorRef = Math.min(origH, 540.0 * stScRef);
					if (curH < saneFloorRef * 0.68)
						mult = (saneFloorRef * 0.95) / curH;
					else if (isMicroStageChar && curH > origH * 1.25)
						mult = Math.max(48.0, origH * 1.12) / curH;
					else if (!isMicroStageChar && curH > origH * 1.25 && curH > 540.0 * stScRef)
						mult = Math.max(origH * 1.12, 500.0 * stScRef) / curH;

					var lowOrigName = origCharName.toLowerCase();
					if (lowOrigName.indexOf('invisi') >= 0 || origH > 900.0 * stScRef)
						if (mult > 1.0) mult = 1.0;

					if (Math.isFinite(mult) && Math.abs(mult - 1.0) > 0.015)
					{
						mult = Math.max(0.18, Math.min(2.2, mult));
						target.scale.set(target.scale.x * mult, target.scale.y * mult);
						target.onlineScaleRatio *= mult;
						if (!target.isAnimateAtlas)
							target.updateHitbox();
						else
							target.origin.set(0, 0);
						if (target.isVSliceChar && !target.isAnimateAtlas && target.frameWidth > 0 && target.frameHeight > 0)
							target.centerOrigin();
						var curAnim = target.getAnimationName();
						if (curAnim != null && curAnim.length > 0 && target.hasAnimation(curAnim))
							target.playAnim(curAnim, true);
						targetBounds = online.OnlineCharPreviewUtil.measureVisualBounds(target);
					}
				}

				var origWorldX:Float = origChar.x + grp.x;
				var origWorldY:Float = origChar.y + grp.y;
				var origFeetX = origWorldX + (origBounds.left + origBounds.right) * 0.5;
				var origFeetY:Float = origWorldY + origBounds.bottom;
				var targetFeetX = target.x + (targetBounds.left + targetBounds.right) * 0.5;
				var targetFeetY:Float = target.y + targetBounds.bottom;

				var dx:Float = origFeetX - targetFeetX;
				var dy:Float = origFeetY - targetFeetY;
				if (Math.isFinite(dx) && Math.abs(dx) < 4000) target.x += dx;
				if (Math.isFinite(dy) && Math.abs(dy) < 4000) target.y += dy;
				// Sync positionArray to the aligned offset inside grp so stage-swap Lua scripts
				// (e.g. Change The Stage.lua reading positionArray) keep the skin on the official character's spot & camera
				if (target.positionArray == null || target.positionArray.length < 2)
					target.positionArray = [target.x - grp.x, target.y - grp.y];
				else
				{
					target.positionArray[0] = target.x - grp.x;
					target.positionArray[1] = target.y - grp.y;
				}

				var origCamX:Float = (origChar.cameraPosition != null && origChar.cameraPosition.length > 0 && Math.isFinite(origChar.cameraPosition[0])) ? origChar.cameraPosition[0] : 0.0;
				var origCamY:Float = (origChar.cameraPosition != null && origChar.cameraPosition.length > 1 && Math.isFinite(origChar.cameraPosition[1])) ? origChar.cameraPosition[1] : 0.0;
				var origMid = origChar.getMidpoint();
				var origWorldMidX:Float = origMid.x + grp.x;
				var origWorldMidY:Float = origMid.y + grp.y;
				origMid.put();

				var origFocusX:Float = origIsPlayer
					? (origWorldMidX + (origChar.isVSliceChar ? origCamX : -origCamX))
					: (origWorldMidX + origCamX);
				var origFocusY:Float = origWorldMidY + origCamY;

				var targetMid = target.getMidpoint();
				var desiredCamX:Float = target.isPlayer
					? (target.isVSliceChar ? (origFocusX - targetMid.x) : (targetMid.x - origFocusX))
					: (origFocusX - targetMid.x);
				var desiredCamY:Float = origFocusY - targetMid.y;
				targetMid.put();

				if (Math.isFinite(desiredCamX) && Math.isFinite(desiredCamY) && Math.abs(desiredCamX) < 3000 && Math.abs(desiredCamY) < 3000)
					target.cameraPosition = [desiredCamX, desiredCamY];
				else
					target.cameraPosition = [origCamX, origCamY];

				if (saveAsLocked)
				{
					var alignDx:Float = target.x - origWorldX;
					var alignDy:Float = target.y - origWorldY;
					if (!Math.isFinite(alignDx) || Math.abs(alignDx) >= 4000) alignDx = 0.0;
					if (!Math.isFinite(alignDy) || Math.abs(alignDy) >= 4000) alignDy = 0.0;
					var savedMid = target.getMidpoint();
					var midOffX:Float = savedMid.x - target.x;
					var midOffY:Float = savedMid.y - target.y;
					savedMid.put();
					var camSavedX:Float = target.cameraPosition[0];
					var camSavedY:Float = target.cameraPosition[1];
					if (origIsPlayer)
					{
						_onlineBfIdleBounds = targetBounds;
						_onlineBfIdleMidOffX = midOffX;
						_onlineBfIdleMidOffY = midOffY;
						_onlineBfCurDx = alignDx;
						_onlineBfCurDy = alignDy;
						_onlineBfVirtAlign.set(origCharName, {dx: alignDx, dy: alignDy, camX: camSavedX, camY: camSavedY, initX: target.x, initY: target.y});
					}
					else if (!gfCheck)
					{
						_onlineDadIdleBounds = targetBounds;
						_onlineDadIdleMidOffX = midOffX;
						_onlineDadIdleMidOffY = midOffY;
						_onlineDadCurDx = alignDx;
						_onlineDadCurDy = alignDy;
						_onlineDadVirtAlign.set(origCharName, {dx: alignDx, dy: alignDy, camX: camSavedX, camY: camSavedY, initX: target.x, initY: target.y});
					}
				}

				if (isVSliceSession())
				{
					var vsRole:String = origIsPlayer ? 'bf' : (gfCheck ? 'gf' : 'dad');
					var stCam:Array<Float> = backend.VSliceModCompat.getStageCharCameraOffset(curStage, vsRole);
					origChar.vsliceStageCameraOffset = (stCam != null && stCam.length >= 2)
						? [stCam[0], stCam[1]]
						: (origIsPlayer ? [-100.0, -100.0] : [100.0, -100.0]);
					origChar.originalPosition.set(origWorldX, origWorldY);
					origChar.resetCameraFocusPoint();
					target.vsliceStageCameraOffset = origChar.vsliceStageCameraOffset.copy();
					target.originalPosition.set(target.x, target.y);
					target.cameraFocusPoint.set(origChar.cameraFocusPoint.x, origChar.cameraFocusPoint.y);
					target.vslicePositioned = true;
					if (!target.isVSliceChar && !target.isAnimateAtlas && !target.onlineMirrorOffsets && target.onlineScaleRatio == 1.0)
						target.applyVSliceCurrentOffset();
				}
			}
			else if (isVSliceSession())
			{
				finalizeVSliceCharacterPosition(target, origIsPlayer ? 0 : (gfCheck ? 2 : 1));
			}
		}
		catch (_:Dynamic) {}
		if (origChar != null) try { origChar.destroy(); } catch (_:Dynamic) {}
	}

	public function getOnlineLockedCharVirtDelta(targetObj:Dynamic, propKey:String):Float
	{
		if (propKey != 'x' && propKey != 'y') return 0.0;
		if (targetObj == _onlineLockedBfChar && _onlineBfPosProxy == null && _onlineLockedBfChar != null)
			return (propKey == 'x') ? _onlineBfCurDx : _onlineBfCurDy;
		if (targetObj == _onlineLockedDadChar && _onlineDadPosProxy == null && _onlineLockedDadChar != null)
			return (propKey == 'x') ? _onlineDadCurDx : _onlineDadCurDy;
		return 0.0;
	}

	function applyOnlineVirtualCharacterAlignment(isBf:Bool, prevVirt:String, nextVirt:String)
	{
		var locked:Character = isBf ? _onlineLockedBfChar : _onlineLockedDadChar;
		var grp:flixel.group.FlxSpriteGroup = isBf ? boyfriendGroup : dadGroup;
		if (locked == null || grp == null || nextVirt == null || nextVirt.length == 0) return;
		var alignMap = isBf ? _onlineBfVirtAlign : _onlineDadVirtAlign;
		var posMap = isBf ? _onlineBfVirtPos : _onlineDadVirtPos;
		if (prevVirt != null && prevVirt.length > 0 && prevVirt != nextVirt)
			posMap.set(prevVirt, {x: locked.x, y: locked.y});

		var align = alignMap.get(nextVirt);
		if (align == null)
		{
			var origChar:Character = null;
			try
			{
				origChar = new Character(0, 0, nextVirt, isBf);
				if (origChar != null && !origChar.missingCharacter)
				{
					var gfCheck:Bool = !isBf && nextVirt.startsWith('gf');
					startCharacterPos(origChar, gfCheck);
					origChar.dance();
					var origBounds = online.OnlineCharPreviewUtil.measureVisualBounds(origChar);
					var skinBounds = isBf ? _onlineBfIdleBounds : _onlineDadIdleBounds;
					var skinMidOffX:Float = isBf ? _onlineBfIdleMidOffX : _onlineDadIdleMidOffX;
					var skinMidOffY:Float = isBf ? _onlineBfIdleMidOffY : _onlineDadIdleMidOffY;
					if (skinBounds == null)
					{
						skinBounds = online.OnlineCharPreviewUtil.measureVisualBounds(locked);
						var lm = locked.getMidpoint();
						skinMidOffX = lm.x - locked.x;
						skinMidOffY = lm.y - locked.y;
						lm.put();
					}
					var dx:Float = (origBounds.left + origBounds.right) * 0.5 - (skinBounds.left + skinBounds.right) * 0.5;
					var dy:Float = origBounds.bottom - skinBounds.bottom;
					if (!Math.isFinite(dx) || Math.abs(dx) >= 4000) dx = 0.0;
					if (!Math.isFinite(dy) || Math.abs(dy) >= 4000) dy = 0.0;

					var origCamX:Float = (origChar.cameraPosition != null && origChar.cameraPosition.length > 0 && Math.isFinite(origChar.cameraPosition[0])) ? origChar.cameraPosition[0] : 0.0;
					var origCamY:Float = (origChar.cameraPosition != null && origChar.cameraPosition.length > 1 && Math.isFinite(origChar.cameraPosition[1])) ? origChar.cameraPosition[1] : 0.0;
					var origMid = origChar.getMidpoint();
					var origMidOffX:Float = origMid.x - origChar.x;
					var origMidOffY:Float = origMid.y - origChar.y;
					origMid.put();

					var origFocusOffX:Float = isBf
						? (origMidOffX + (origChar.isVSliceChar ? origCamX : -origCamX))
						: (origMidOffX + origCamX);
					var origFocusOffY:Float = origMidOffY + origCamY;
					var desiredCamX:Float = locked.isPlayer
						? (locked.isVSliceChar ? (origFocusOffX - (dx + skinMidOffX)) : ((dx + skinMidOffX) - origFocusOffX))
						: (origFocusOffX - (dx + skinMidOffX));
					var desiredCamY:Float = origFocusOffY - (dy + skinMidOffY);
					if (!Math.isFinite(desiredCamX) || Math.abs(desiredCamX) >= 3000) desiredCamX = origCamX;
					if (!Math.isFinite(desiredCamY) || Math.abs(desiredCamY) >= 3000) desiredCamY = origCamY;

					align = {
						dx: dx,
						dy: dy,
						camX: desiredCamX,
						camY: desiredCamY,
						initX: origChar.x + grp.x + dx,
						initY: origChar.y + grp.y + dy
					};
					alignMap.set(nextVirt, align);
				}
			}
			catch (_:Dynamic) {}
			if (origChar != null) try { origChar.destroy(); } catch (_:Dynamic) {}
		}

		if (align != null)
		{
			if (isBf)
			{
				_onlineBfCurDx = align.dx;
				_onlineBfCurDy = align.dy;
			}
			else
			{
				_onlineDadCurDx = align.dx;
				_onlineDadCurDy = align.dy;
			}
			locked.cameraPosition = [align.camX, align.camY];
			var saved = posMap.get(nextVirt);
			if (saved != null)
				locked.setPosition(saved.x, saved.y);
			else
				locked.setPosition(align.initX, align.initY);
		}
		else
		{
			var savedFallback = posMap.get(nextVirt);
			if (savedFallback != null)
				locked.setPosition(savedFallback.x, savedFallback.y);
			else if (isBf ? _onlineBfInitValid : _onlineDadInitValid)
				locked.setPosition(isBf ? _onlineBfInitX : _onlineDadInitX, isBf ? _onlineBfInitY : _onlineDadInitY);
		}
		if (locked.positionArray == null || locked.positionArray.length < 2)
			locked.positionArray = [locked.x - grp.x, locked.y - grp.y];
		else
		{
			locked.positionArray[0] = locked.x - grp.x;
			locked.positionArray[1] = locked.y - grp.y;
		}
		if (locked.vslicePositioned)
			locked.originalPosition.set(locked.x, locked.y);

		if (!isCameraOnForcedPos && SONG != null && SONG.notes != null && curSection >= 0 && curSection < SONG.notes.length)
		{
			var sec = SONG.notes[curSection];
			if (sec != null && sec.gfSection != true && sec.gfCamera != true)
			{
				var focusBf:Bool = (sec.mustHitSection == true);
				if (focusBf == isBf)
					moveCamera(!isBf);
			}
		}
	}

	function applyRemoteNoteHitToNote(matchedNote:Note, ?remoteRating:String = '', ?fromPlayerId:String = '', ?fromBfSide:Null<Bool> = null)
	{
		if (matchedNote == null || !matchedNote.exists || matchedNote.wasGoodHit) return;
		if (songName != 'tutorial')
			camZooming = true;

		matchedNote.wasGoodHit = true;
		matchedNote.hitByOpponent = true;
		if (shouldUseVSliceSustainForNote(matchedNote))
		{
			if (!matchedNote.isSustainNote && matchedNote.vsliceTrail != null && matchedNote.vsliceTrail.alive)
				onVSliceHoldStart(matchedNote.vsliceTrail, false);
			else if (matchedNote.isSustainNote && matchedNote.parent != null && matchedNote.parent.vsliceTrail != null
				&& matchedNote.parent.vsliceTrail.alive && !matchedNote.parent.vsliceTrail.hitNote)
				onVSliceHoldStart(matchedNote.parent.vsliceTrail, false);
		}
		var isRemoteBfHit = (isOnlineMatch() && !onlinePlaysAsBF() && onlineForcedSingleSide == 0 && matchedNote.mustPress);
		if (isRemoteBfHit)
		{
			var savedScore:Int = songScore;
			var savedCombo:Int = combo;
			var savedMisses:Int = songMisses;
			var savedHits:Int = songHits;
			var hudExcl:Array<String> = getHudOnlyGlobalScriptNames();
			stagesFunc(function(stage:BaseStage) stage.goodNoteHit(matchedNote));
			var res:Dynamic = callLuaNoteCallback('goodNoteHit', notes.members.indexOf(matchedNote), matchedNote.noteData, matchedNote.noteType, matchedNote.isSustainNote, true, hudExcl);
			if (res != LuaUtils.Function_Stop && res != LuaUtils.Function_StopHScript && res != LuaUtils.Function_StopAll)
				callOnHScript('goodNoteHit', [matchedNote], false, hudExcl);
			if (backend.VSliceModCompat.isActive())
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(matchedNote, true)]);
			songScore = savedScore;
			combo = savedCombo;
			songMisses = savedMisses;
			songHits = savedHits;
		}
		else
		{
			stagesFunc(function(stage:BaseStage) stage.opponentNoteHit(matchedNote));
			var res:Dynamic = callLuaNoteCallback('opponentNoteHit', notes.members.indexOf(matchedNote), matchedNote.noteData, matchedNote.noteType, matchedNote.isSustainNote, false);
			if (res != LuaUtils.Function_Stop && res != LuaUtils.Function_StopHScript && res != LuaUtils.Function_StopAll)
				callOnHScript('opponentNoteHit', [matchedNote]);
			if (backend.VSliceModCompat.isActive())
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(matchedNote, false)]);
		}

		var rStrums = getRemoteStrums();
		var nData:Int = matchedNote.noteData;
		var effRat:String = (remoteRating != null && remoteRating.length > 0) ? remoteRating : Std.string(matchedNote.extraData.get('onlinePendingRating'));
		if (effRat == 'null') effRat = '';
		if (rStrums != null && nData >= 0 && nData < rStrums.length)
		{
			var spr = rStrums.members[nData];
			if (spr != null)
			{
				spr.playAnim('confirm', true);
				spr.resetAnim = Conductor.stepCrochet * 1.25 / 1000 / playbackRate;
				if (ClientPrefs.data.onlineOpponentNoteSplashes
					&& (effRat == 'sick' || effRat == 'marvelous') && !matchedNote.isSustainNote && !matchedNote.noteSplashData.disabled
					&& !ClientPrefs.data.hideHud && !isVSliceMobile() && ClientPrefs.data.splashAlpha > 0 && spr.visible && spr.alpha > 0.15)
				{
					spawnNoteSplash(spr.x, spr.y, nData, matchedNote, spr);
				}
			}
		}

		if (!matchedNote.isSustainNote && !matchedNote.hitCausesMiss && isOnlineMatch() && !isHudHidden())
		{
			var effFrom:String = (fromPlayerId != null && fromPlayerId.length > 0)
				? fromPlayerId
				: (matchedNote.extraData != null && matchedNote.extraData.exists('onlinePendingFrom') ? Std.string(matchedNote.extraData.get('onlinePendingFrom')) : '');
			var effBf:Bool = (fromBfSide != null)
				? fromBfSide
				: (matchedNote.extraData != null && matchedNote.extraData.exists('onlinePendingBf') ? (matchedNote.extraData.get('onlinePendingBf') == true) : matchedNote.mustPress);
			var pKey:String = (effFrom.length > 0) ? effFrom : '__opp__';
			var pCombo:Int = (onlineRemoteCombos.exists(pKey) ? onlineRemoteCombos.get(pKey) : 0) + 1;
			if (pCombo > 9999) pCombo = 9999;
			onlineRemoteCombos.set(pKey, pCombo);
			onlineRemoteCombo = pCombo;
			popUpRemoteScore(effRat, pCombo, effFrom, effBf);
		}

		if (!matchedNote.isSustainNote)
			invalidateNote(matchedNote);

		_onlineOppMissedTimer = 0;
		_onlineLastRemoteHitTime = Conductor.songPosition;
		setRemoteVocalsVolume(1);
	}

	function getRemoteDisplayName(playerId:String):String
	{
		if (playerId == null || playerId.length == 0) return '';
		var live = online.OnlineManager.liveScores.get(playerId);
		if (live != null && live.name != null && live.name.trim().length > 0)
			return live.name.trim();
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null)
		{
			for (m in online.OnlineManager.room.members)
			{
				if (m != null && m.id == playerId && m.name != null && m.name.trim().length > 0)
					return m.name.trim();
			}
		}
		return '';
	}

	function collectRemotePopupSlots():Array<{id:String, bfSide:Bool, slotIndex:Int}>
	{
		var out:Array<{id:String, bfSide:Bool, slotIndex:Int}> = [];
		var seen:Map<String, Bool> = new Map();
		var myId:String = online.OnlineManager.myId != null ? online.OnlineManager.myId : '';
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null)
		{
			for (m in online.OnlineManager.room.members)
			{
				if (m == null || m.isSpectator || m.id == null || m.id.length == 0 || m.id == myId) continue;
				if (seen.exists(m.id)) continue;
				seen.set(m.id, true);
				var ls = online.OnlineManager.liveScores.get(m.id);
				out.push({
					id: m.id,
					bfSide: (ls != null) ? ls.bfSide : m.bfSide,
					slotIndex: (ls != null) ? ls.slotIndex : 0
				});
			}
		}
		for (ls in online.OnlineManager.liveScores)
		{
			if (ls == null || ls.id == null || ls.id.length == 0 || ls.id == myId || seen.exists(ls.id)) continue;
			seen.set(ls.id, true);
			out.push({id: ls.id, bfSide: ls.bfSide, slotIndex: ls.slotIndex});
		}
		out.sort(function(a, b):Int {
			if (a.bfSide != b.bfSide) return a.bfSide ? 1 : -1;
			if (a.slotIndex != b.slotIndex) return a.slotIndex - b.slotIndex;
			return Reflect.compare(a.id, b.id);
		});
		return out;
	}

	function popUpRemoteScore(ratingName:String, oppCombo:Int, ?playerId:String = '', ?isBfSide:Null<Bool> = null)
	{
		if (onlineRemoteComboGroup == null || isHudHidden()) return;

		var ownerKey:String = (playerId != null && playerId.length > 0) ? playerId : '__opp__';
		var effBf:Bool = (isBfSide != null) ? isBfSide : !onlinePlaysAsBF();
		var slots = collectRemotePopupSlots();
		var totalRemotes:Int = slots.length;
		var showMulti:Bool = (totalRemotes >= 2);
		var maxCap:Int = Std.int(Math.min(96, 24 * Math.max(1, totalRemotes)));

		if (!isEffectiveComboStacking() && onlineRemoteComboGroup.members.length > 0)
		{
			var i = onlineRemoteComboGroup.members.length - 1;
			while (i >= 0)
			{
				var spr = onlineRemoteComboGroup.members[i];
				if (spr == null) { onlineRemoteComboGroup.members.splice(i, 1); i--; continue; }
				var prevOwner:String = onlineRemotePopupOwners.get(spr);
				if (!showMulti || prevOwner == ownerKey)
				{
					onlineRemotePopupOwners.remove(spr);
					releaseComboSprite(spr, onlineRemoteComboGroup);
				}
				i--;
			}
			if (onlineRemoteNameGroup != null)
			{
				var ni = onlineRemoteNameGroup.members.length - 1;
				while (ni >= 0)
				{
					var lbl = onlineRemoteNameGroup.members[ni];
					if (lbl == null) { onlineRemoteNameGroup.members.splice(ni, 1); ni--; continue; }
					if (!showMulti || onlineRemotePopupOwners.get(lbl) == ownerKey)
					{
						FlxTween.cancelTweensOf(lbl);
						onlineRemotePopupOwners.remove(lbl);
						onlineRemoteNameGroup.remove(lbl, true);
						lbl.destroy();
					}
					ni--;
				}
			}
		}
		else if (onlineRemoteComboGroup.members.length > maxCap)
		{
			// Cap active stacked remote popups proportional to player count to avoid GC spikes
			var trimTo = maxCap - 4;
			while (onlineRemoteComboGroup.members.length > trimTo)
			{
				var oldest = onlineRemoteComboGroup.members[0];
				if (oldest == null) { onlineRemoteComboGroup.members.shift(); continue; }
				onlineRemotePopupOwners.remove(oldest);
				releaseComboSprite(oldest, onlineRemoteComboGroup);
			}
		}

		var rLow:String = (ratingName != null ? ratingName.trim().toLowerCase() : '');
		var imgName:String = switch (rLow)
		{
			case 'good': 'good';
			case 'bad': 'bad';
			case 'shit': 'shit';
			default: 'sick';
		};

		var uiFolder = '';
		var antialias:Bool = ClientPrefs.data.antialiasing;
		if (stageUI != 'normal')
		{
			uiFolder = uiPrefix + 'UI/';
			antialias = !isPixelStage;
		}

		var hudW:Int = getHudWidth();
		var hudOffX:Float = backend.WidescreenUtil.getHudOffsetX();
		var vsliceMode:Bool = isVSliceMobile();
		var isSameSide:Bool = (effBf == onlinePlaysAsBF());
		var targetStrums = isSameSide ? getLocalStrums() : getRemoteStrums();
		var anchorX:Float = vsliceMode ? (-hudOffX + 138.0) : (effBf ? (hudW * 0.76) : (hudW * 0.24));
		if (targetStrums != null && targetStrums.length > 0)
		{
			var minX = 99999.0;
			var maxX = -99999.0;
			for (st in targetStrums)
			{
				if (st != null && st.exists)
				{
					if (st.x < minX) minX = st.x;
					if (st.x + st.width > maxX) maxX = st.x + st.width;
				}
			}
			if (maxX > minX)
				anchorX = (minX + maxX) * 0.5;
		}
		// place compactly beneath top-left opponent strums in V-Slice mobile, or beside each player's lane otherwise
		var baseY:Float = vsliceMode ? 176.0 : (isEffectiveDownScroll() ? (FlxG.height * 0.36) : (FlxG.height * 0.42));
		if (isSameSide && !vsliceMode)
			baseY = isEffectiveDownScroll() ? (FlxG.height * 0.22) : (FlxG.height * 0.62);

		if (showMulti)
		{
			var sidePeers:Array<String> = [];
			for (s in slots)
			{
				if (s.bfSide == effBf)
					sidePeers.push(s.id);
			}
			var slotIdx:Int = (playerId != null && playerId.length > 0) ? sidePeers.indexOf(playerId) : 0;
			if (slotIdx < 0) slotIdx = 0;
			var slotCount:Int = sidePeers.length;
			if (slotCount >= 2)
			{
				var cols:Int = Std.int(Math.min(slotCount, 3));
				var rowCount:Int = Math.ceil(slotCount / cols);
				var colIdx:Int = slotIdx % cols;
				var rowIdx:Int = Math.floor(slotIdx / cols);
				var colGap:Float = Math.min(180.0, (hudW * 0.44) / cols);
				var rowGap:Float = 108.0;
				anchorX += (colIdx - (cols - 1) * 0.5) * colGap;
				baseY += (rowIdx - (rowCount - 1) * 0.5) * rowGap;
			}
		}

		var oppAlpha:Float = vsliceMode ? 0.65 : (showMulti ? 0.68 : 0.56);
		var minScreenX:Float = vsliceMode ? (-hudOffX + 10.0) : 8.0;
		var maxScreenX:Float = vsliceMode ? (hudW + hudOffX - 10.0) : (hudW - 8.0);
		anchorX = Math.max(minScreenX + 52.0, Math.min(maxScreenX - 52.0, anchorX));
		baseY = Math.max(66.0, Math.min(FlxG.height - 86.0, baseY));
		var popScale:Float = showMulti ? (vsliceMode ? 0.36 : 0.41) : (vsliceMode ? 0.42 : 0.50);
		var numScale:Float = showMulti ? (vsliceMode ? 0.27 : 0.30) : (vsliceMode ? 0.31 : 0.36);

		if (showMulti && onlineRemoteNameGroup != null)
		{
			var dName:String = getRemoteDisplayName(playerId);
			if (dName.length > 0)
			{
				if (dName.length > 14) dName = dName.substr(0, 13) + '.';
				var nameTxt = new FlxText(0, 0, 0, dName, 13);
				nameTxt.setFormat(Paths.font('vcr.ttf'), 13, isSameSide ? 0xFF7DD3FC : 0xFFFDE68A, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
				nameTxt.borderSize = 1.5;
				nameTxt.scrollFactor.set();
				nameTxt.alpha = Math.min(0.90, oppAlpha + 0.18);
				nameTxt.x = Math.max(minScreenX, Math.min(maxScreenX - nameTxt.width, anchorX - nameTxt.width * 0.5));
				nameTxt.y = baseY - (vsliceMode ? 54 : 62);
				onlineRemotePopupOwners.set(nameTxt, ownerKey);
				onlineRemoteNameGroup.add(nameTxt);
				FlxTween.tween(nameTxt, {alpha: 0, y: nameTxt.y - 12}, 0.28 / playbackRate, {
					startDelay: Conductor.crochet * 0.0014 / playbackRate,
					onComplete: function(_)
					{
						onlineRemotePopupOwners.remove(nameTxt);
						if (onlineRemoteNameGroup != null) onlineRemoteNameGroup.remove(nameTxt, true);
						nameTxt.destroy();
					}
				});
			}
		}

		var rGfx = getCachedPopUpGraphic(uiFolder + imgName + uiPostfix, imgName);
		if (rGfx != null)
		{
			var rating:FlxSprite = acquireComboSprite();
			rating.loadGraphic(rGfx);
			if (!PlayState.isPixelStage)
				rating.setGraphicSize(Std.int(rating.width * popScale));
			else
				rating.setGraphicSize(Std.int(rating.width * daPixelZoom * (showMulti ? 0.48 : (vsliceMode ? 0.52 : 0.62))));
			rating.updateHitbox();
			rating.x = Math.max(minScreenX, Math.min(maxScreenX - rating.width, anchorX - rating.width * 0.5));
			rating.y = baseY - rating.height * 0.5 - (vsliceMode ? 18 : 24);
			rating.alpha = oppAlpha;
			rating.antialiasing = antialias;
			rating.scrollFactor.set();
			rating.acceleration.y = 480 * playbackRate * playbackRate;
			rating.velocity.y = -FlxG.random.int(115, 145) * playbackRate;
			rating.velocity.x = FlxG.random.float(-8, 8) * playbackRate;
			onlineRemotePopupOwners.set(rating, ownerKey);
			onlineRemoteComboGroup.add(rating);

			FlxTween.tween(rating, {alpha: 0}, 0.20 / playbackRate, {
				startDelay: Conductor.crochet * 0.001 / playbackRate,
				onComplete: function(_)
				{
					onlineRemotePopupOwners.remove(rating);
					releaseComboSprite(rating, onlineRemoteComboGroup);
				}
			});
		}

		if (oppCombo > 0)
		{
			var sep:String = Std.string(oppCombo).lpad('0', 3);
			var digitStep:Float = showMulti ? 22.0 : (vsliceMode ? 25.0 : 31.0);
			var totalW:Float = sep.length * digitStep;
			var startX = Math.max(minScreenX, Math.min(maxScreenX - totalW, anchorX - totalW * 0.5));
			for (i in 0...sep.length)
			{
				var dInt = Std.parseInt(sep.charAt(i));
				if (dInt == null) continue;
				var nGfx = getCachedPopUpGraphic(uiFolder + 'num' + dInt + uiPostfix, 'num' + dInt);
				if (nGfx == null) continue;
				var numSpr:FlxSprite = acquireComboSprite();
				numSpr.loadGraphic(nGfx);
				if (!PlayState.isPixelStage)
					numSpr.setGraphicSize(Std.int(numSpr.width * numScale));
				else
					numSpr.setGraphicSize(Std.int(numSpr.width * daPixelZoom * (showMulti ? 0.54 : (vsliceMode ? 0.60 : 0.72))));
				numSpr.updateHitbox();
				numSpr.x = startX + i * digitStep;
				numSpr.y = baseY + (showMulti ? 12 : (vsliceMode ? 18 : 26));
				numSpr.alpha = oppAlpha * 0.96;
				numSpr.antialiasing = antialias;
				numSpr.scrollFactor.set();
				numSpr.acceleration.y = FlxG.random.int(180, 260) * playbackRate * playbackRate;
				numSpr.velocity.y = -FlxG.random.int(115, 138) * playbackRate;
				numSpr.velocity.x = FlxG.random.float(-4, 4) * playbackRate;
				onlineRemotePopupOwners.set(numSpr, ownerKey);
				onlineRemoteComboGroup.add(numSpr);

				FlxTween.tween(numSpr, {alpha: 0}, 0.20 / playbackRate, {
					startDelay: Conductor.crochet * 0.0018 / playbackRate,
					onComplete: function(_)
					{
						onlineRemotePopupOwners.remove(numSpr);
						releaseComboSprite(numSpr, onlineRemoteComboGroup);
					}
				});
			}
		}
	}

	function handleRemoteNoteHit(msg:Dynamic)
	{
		if (msg == null) return;
		var msgFromId:String = msg.from != null ? Std.string(msg.from) : '';
		var msgFromBf:Bool = (msg.bfSide != null) ? (msg.bfSide == true) : !onlinePlaysAsBF();
		var isOppositeSide:Bool = (onlineForcedSingleSide == 0) && (msgFromBf != onlinePlaysAsBF());
		var msgNoteTime:Float = msg.time != null ? Std.parseFloat(Std.string(msg.time)) : -1.0;
		var msgIsSus:Bool = (msg.sus == true);
		var msgRating:String = msg.rating != null ? Std.string(msg.rating) : '';
		var matchedNoAnim = false;
		if (isOppositeSide)
		{
			var nTime:Float = msgNoteTime >= 0 ? msgNoteTime : 0;
			var nData:Int = msg.data != null ? Std.int(msg.data) : 0;
			var isSus = msgIsSus;
			var nRating:String = msgRating;
			var localOff:Float = ClientPrefs.data.noteOffset;

			var matchedNote:Note = null;
			var bestDiff:Float = 999999;
			notes.forEachAlive(function(note:Note)
			{
				if (!isLocalNote(note) && !note.wasGoodHit && note.noteData == nData && note.isSustainNote == isSus)
				{
					var d = Math.abs((note.strumTime - localOff) - nTime);
					if (d < 240 && d < bestDiff)
					{
						bestDiff = d;
						matchedNote = note;
					}
				}
			});
			if (matchedNote != null && matchedNote.noAnimation)
				matchedNoAnim = true;

			// queue the hit on the unspawned note so it falls into view before popping
			// early-break since unspawnNotes is sorted by strumTime (O(1) instead of O(N) scan)
			var queuedUnspawn = false;
			if (matchedNote == null && unspawnNotes != null)
			{
				for (uNote in unspawnNotes)
				{
					if (uNote == null) continue;
					var uCanon:Float = uNote.strumTime - localOff;
					if (uCanon > nTime + 240) break;
					if (!isLocalNote(uNote) && uNote.noteData == nData && uNote.isSustainNote == isSus && Math.abs(uCanon - nTime) < 240)
					{
						uNote.extraData.set('onlinePendingHit', true);
						if (nRating.length > 0) uNote.extraData.set('onlinePendingRating', nRating);
						if (msgFromId.length > 0) uNote.extraData.set('onlinePendingFrom', msgFromId);
						uNote.extraData.set('onlinePendingBf', msgFromBf);
						queuedUnspawn = true;
						break;
					}
				}
			}

			if (matchedNote != null)
			{
				// if opponent hit early relative to our local song clock (> 90ms before the strumline)
				// let the falling arrow glide to the receptor instead of popping at the top of the screen
				if (matchedNote.strumTime - Conductor.songPosition > 90)
				{
					matchedNote.extraData.set('onlinePendingHit', true);
					if (nRating.length > 0) matchedNote.extraData.set('onlinePendingRating', nRating);
					if (msgFromId.length > 0) matchedNote.extraData.set('onlinePendingFrom', msgFromId);
					matchedNote.extraData.set('onlinePendingBf', msgFromBf);
				}
				else
				{
					applyRemoteNoteHitToNote(matchedNote, nRating, msgFromId, msgFromBf);
				}
			}
			else if (!queuedUnspawn)
			{
				// Even if the head note was already invalidated or slightly outside window,
				// activate any matching live V-Slice sustain trail on this lane so it clips + shows hold cover
				if (vsliceSustains && ClientPrefs.data.onlineOpponentVSliceSustains && vsliceSustainTrails != null)
				{
					for (tr in vsliceSustainTrails.members)
					{
						if (tr == null || !tr.alive || tr.hitNote || tr.noteDirection != nData) continue;
						var isRemoteTr:Bool = (tr.parentNote != null) ? !isLocalNote(tr.parentNote) : (tr.mustPress != onlinePlaysAsBF());
						if (!isRemoteTr) continue;
						var trCanon:Float = tr.strumTime - localOff;
						if (Math.abs(trCanon - nTime) < 180 || (isSus && nTime >= trCanon - 60 && nTime <= trCanon + tr.fullSustainLength + 120))
						{
							onVSliceHoldStart(tr, false);
							break;
						}
					}
				}
				if (songName != 'tutorial')
					camZooming = true;
				var rStrums = getRemoteStrums();
				if (rStrums != null && nData >= 0 && nData < rStrums.length)
				{
					var spr = rStrums.members[nData];
					if (spr != null)
					{
						spr.playAnim('confirm', true);
						spr.resetAnim = Conductor.stepCrochet * 1.25 / 1000 / playbackRate;
					}
				}
				if (!isSus && isOnlineMatch() && !isHudHidden())
				{
					var pKey:String = (msgFromId.length > 0) ? msgFromId : '__opp__';
					var pCombo:Int = (onlineRemoteCombos.exists(pKey) ? onlineRemoteCombos.get(pKey) : 0) + 1;
					if (pCombo > 9999) pCombo = 9999;
					onlineRemoteCombos.set(pKey, pCombo);
					onlineRemoteCombo = pCombo;
					popUpRemoteScore(nRating, pCombo, msgFromId, msgFromBf);
				}
				if (nData >= 0 && !matchedNoAnim)
				{
					var isRemoteBfFallback = (isOnlineMatch() && !onlinePlaysAsBF() && onlineForcedSingleSide == 0);
					if (isRemoteBfFallback)
					{
						var savedScore:Int = songScore;
						var savedCombo:Int = combo;
						var savedMisses:Int = songMisses;
						var savedHits:Int = songHits;
						var hudExcl:Array<String> = getHudOnlyGlobalScriptNames();
						callLuaNoteCallback('goodNoteHit', -1, nData, '', isSus, true, hudExcl);
						songScore = savedScore;
						combo = savedCombo;
						songMisses = savedMisses;
						songHits = savedHits;
					}
					else
					{
						callLuaNoteCallback('opponentNoteHit', -1, nData, '', isSus, false);
					}
				}
				_onlineOppMissedTimer = 0;
				setRemoteVocalsVolume(1);
			}
		}
		else if (!msgIsSus && isOnlineMatch() && !isHudHidden())
		{
			// Also show judgements & independent combos for teammates on our same side and in single-side rooms
			var pKeySame:String = (msgFromId.length > 0) ? msgFromId : '__same__';
			var pComboSame:Int = (onlineRemoteCombos.exists(pKeySame) ? onlineRemoteCombos.get(pKeySame) : 0) + 1;
			if (pComboSame > 9999) pComboSame = 9999;
			onlineRemoteCombos.set(pKeySame, pComboSame);
			popUpRemoteScore(msgRating, pComboSame, msgFromId, msgFromBf);
		}
		// fused sing animation piggybacked inside noteHit (1 packet instead of 3, 1:1 animation parity)
		if (msg.anim != null && !matchedNoAnim)
		{
			var fromId:String = msg.from != null ? Std.string(msg.from) : '';
			var fromBf:Bool = (msg.bfSide != null) ? (msg.bfSide == true) : !onlinePlaysAsBF();
			var targetChar:Character = getOnlineCharForPlayer(fromId, fromBf);
			var blockSpecialOverwrite = false;
			if (targetChar != null && targetChar.specialAnim && msg.special != true && _onlineSpecialAnimSongPos.exists(targetChar))
			{
				// protect active scripted special animations
				// from being interrupted by regular sing packets before the special animation finishes
				var curNm:String = targetChar.getAnimationName();
				var curLow:String = curNm != null ? curNm.toLowerCase() : '';
				var isFiniteSpecial = (curLow.indexOf('hurt') >= 0 || curLow.indexOf('attack') >= 0 || curLow.indexOf('dodge') >= 0 || curLow.indexOf('hadoken') >= 0 || curLow.indexOf('phase2') >= 0);
				var protectWindowMs:Float = isFiniteSpecial ? 900.0 : 450.0;
				var animPlaying:Bool = (targetChar.animation != null && targetChar.animation.curAnim != null && !targetChar.animation.curAnim.finished);
				if ((isFiniteSpecial && animPlaying && msgNoteTime <= _onlineSpecialAnimSongPos.get(targetChar) + protectWindowMs)
					|| (msgNoteTime >= 0 && msgNoteTime <= _onlineSpecialAnimSongPos.get(targetChar) + protectWindowMs))
					blockSpecialOverwrite = true;
			}
			if (!blockSpecialOverwrite)
				handleRemoteCharPlay(msg);
		}
		refreshOnlineOppHud();
	}

	private var _missRgbTweens:Map<Character, FlxTween> = new Map();

	function playCharacterVisualMiss(char:Character, direction:Int, ?postfix:String = ''):String
	{
		if (char == null || !char.visible || char.alpha <= 0.01) return '';
		var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(SONG), direction).dir;
		var baseSing:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, singDir)))];
		var pf:String = postfix != null ? postfix : '';
		var missAnim = baseSing + 'miss' + pf;
		var prevTwn:FlxTween = _missRgbTweens.get(char);
		if (prevTwn != null)
		{
			prevTwn.cancel();
			_missRgbTweens.remove(char);
		}
		if (char.hasMissAnimations && char.hasAnimation(missAnim))
		{
			char.color = FlxColor.WHITE;
			char.playAnim(missAnim, true);
			if (!char.isAnimateAtlas && char.animation != null && char.animation.curAnim != null)
				char.animation.curAnim.resume();
			char.holdTimer = 0;
			return missAnim;
		}
		else if (char.hasAnimation(baseSing + 'miss'))
		{
			char.color = FlxColor.WHITE;
			char.playAnim(baseSing + 'miss', true);
			if (!char.isAnimateAtlas && char.animation != null && char.animation.curAnim != null)
				char.animation.curAnim.resume();
			char.holdTimer = 0;
			return baseSing + 'miss';
		}
		else if (char.hasAnimation(baseSing))
		{
			char.playAnim(baseSing, true);
			if (!char.isAnimateAtlas && char.animation != null && char.animation.curAnim != null)
				char.animation.curAnim.pause();
			char.holdTimer = 0;
			// tint RGB only without ever calling FlxTween.color
			char.color = 0x7264A8;
			var rgbTwn:FlxTween = FlxTween.num(0.0, 1.0, 0.35, {
				onComplete: function(_) {
					if (_missRgbTweens != null) _missRgbTweens.remove(char);
					if (char != null && char.exists)
					{
						char.color = FlxColor.WHITE;
						if (!char.isAnimateAtlas && char.animation != null && char.animation.curAnim != null)
							char.animation.curAnim.resume();
					}
				}
			}, function(t:Float) {
				if (char != null && char.exists)
					char.color = FlxColor.interpolate(0xFF7264A8, 0xFFFFFFFF, t) & 0x00FFFFFF;
			});
			_missRgbTweens.set(char, rgbTwn);
			return missAnim;
		}
		return '';
	}

	function handleRemoteNoteMiss(msg:Dynamic)
	{
		if (msg == null) return;
		var fromId:String = msg.from != null ? Std.string(msg.from) : '';
		var fromBf:Bool = (msg.bfSide != null) ? (msg.bfSide == true) : !onlinePlaysAsBF();
		var isOppositeSide = (onlineForcedSingleSide == 0) && (fromBf != onlinePlaysAsBF());
		var nData:Int = msg.data != null ? Std.int(msg.data) : 0;
		var missKey:String = (fromId.length > 0) ? fromId : (isOppositeSide ? '__opp__' : '__same__');
		onlineRemoteCombos.set(missKey, 0);
		if (isOppositeSide)
		{
			onlineRemoteCombo = 0;
			var nTime:Float = msg.time != null ? Std.parseFloat(Std.string(msg.time)) : 0;
			var isSus = msg.sus == true;
			var localOff:Float = ClientPrefs.data.noteOffset;

			notes.forEachAlive(function(note:Note)
			{
				if (!isLocalNote(note) && note.noteData == nData && note.isSustainNote == isSus && Math.abs((note.strumTime - localOff) - nTime) < 60)
					invalidateNote(note);
			});

			_onlineOppMissedTimer = 0.65;
			setRemoteVocalsVolume(0);
		}
		var targetChar:Character = getOnlineCharForPlayer(fromId, fromBf);
		if (targetChar != null)
		{
			var nMissTime:Float = msg.time != null ? Std.parseFloat(Std.string(msg.time)) : -1.0;
			var blockMissSpecial = (targetChar.specialAnim && _onlineSpecialAnimSongPos.exists(targetChar)
				&& nMissTime >= 0 && nMissTime <= _onlineSpecialAnimSongPos.get(targetChar) + 250.0);
			if (!blockMissSpecial)
				playCharacterVisualMiss(targetChar, nData);
		}
		refreshOnlineOppHud();
	}

	public var _allowRemoteStrumAnim:Bool = false;

	public function shouldBlockExternalRemoteStrumAnim(spr:StrumNote, anim:String, force:Bool):Bool
	{
		if (_allowRemoteStrumAnim || !isOnlineMatch() || onlineForcedSingleSide != 0) return false;
		if (anim != 'pressed' && !(anim == 'static' && !force)) return false;
		var rStrums = getRemoteStrums();
		return (rStrums != null && rStrums.members != null && rStrums.members.indexOf(spr) >= 0);
	}

	public function shouldBlockExternalRemoteStrumReset(spr:StrumNote):Bool
	{
		if (_allowRemoteStrumAnim || !isOnlineMatch() || onlineForcedSingleSide != 0) return false;
		var rStrums = getRemoteStrums();
		return (rStrums != null && rStrums.members != null && rStrums.members.indexOf(spr) >= 0);
	}

	function syncOnlineModKeyHints()
	{
		if (!isOnlineMatch() || camFairNotes == null || noteGroup == null || playerStrums == null || playerStrums.length == 0) return;
		var ngIdx:Int = members.indexOf(noteGroup);
		if (ngIdx < 0) return;
		var mirrorToOpp:Bool = (onlineForcedSingleSide == 0 && !onlinePlaysAsBF() && opponentStrums != null && opponentStrums.length > 0);
		var mLen:Int = members.length;
		var pLen:Int = playerStrums.length;
		for (mi in (ngIdx + 1)...mLen)
		{
			var obj = members[mi];
			if (obj == null || !obj.exists || !obj.visible || !Std.isOfType(obj, FlxText)) continue;
			var t:FlxText = cast obj;
			if (t == scoreTxt || t == timeTxt || t == botplayTxt || t == onlineWaitTxt) continue;
			if (t.scrollFactor.x != 0 || t.scrollFactor.y != 0) continue;
			if (t.text == null || t.text.length == 0 || t.text.length > 5) continue;
			if (t.cameras == null || t.cameras.length != 1 || (t.cameras[0] != camHUD && t.cameras[0] != camFairNotes)) continue;
			var tCX:Float = t.x + t.width * 0.5;
			var tCY:Float = t.y + t.height * 0.5;
			var matchedLane:Int = -1;
			var bestDx:Float = 20.0;
			for (si in 0...pLen)
			{
				var ps:StrumNote = playerStrums.members[si];
				if (ps == null) continue;
				var pCX:Float = ps.x - ps.offset.x + ps.origin.x;
				var pCY:Float = ps.y - ps.offset.y + ps.origin.y;
				var dx:Float = Math.abs(tCX - pCX);
				var maxDy:Float = Math.max(95.0, ps.height * 0.85);
				if (dx <= bestDx && Math.abs(tCY - pCY) <= maxDy)
				{
					bestDx = dx;
					matchedLane = si;
				}
			}
			if (matchedLane < 0) continue;
			var srcStrum:StrumNote = playerStrums.members[matchedLane];
			if (srcStrum == null) continue;
			if (t.cameras[0] != camFairNotes)
				t.cameras = [camFairNotes];
			var dstStrum:StrumNote = (mirrorToOpp && matchedLane < opponentStrums.length && opponentStrums.members[matchedLane] != null)
				? opponentStrums.members[matchedLane] : srcStrum;
			if (dstStrum != srcStrum)
			{
				var dCX:Float = dstStrum.x - dstStrum.offset.x + dstStrum.origin.x;
				t.x = dCX - t.width * 0.5;
				t.y += (dstStrum.y - srcStrum.y);
			}
			if (dstStrum.downScroll)
			{
				var maxY:Float = dstStrum.y - t.height - 2.0;
				if (t.y > maxY) t.y = maxY;
			}
			else
			{
				var minY:Float = dstStrum.y + dstStrum.height + 2.0;
				if (t.y < minY) t.y = minY;
			}
		}
	}

	function handleRemoteStrumPlay(msg:Dynamic)
	{
		if (msg == null || msg.anim == null || msg.data == null) return;
		var isOppositeSide:Bool = (onlineForcedSingleSide == 0) && ((msg.bfSide == null) ? true : ((msg.bfSide == true) != onlinePlaysAsBF()));
		if (!isOppositeSide) return;
		if (msg.slotIndex != null && Std.int(msg.slotIndex) != 0) return;
		var rStrums = getRemoteStrums();
		var id = Std.int(msg.data);
		var animName = Std.string(msg.anim);
		if (rStrums != null && id >= 0 && id < rStrums.length)
		{
			var spr = rStrums.members[id];
			if (spr != null)
			{
				if (animName == 'pressed' && spr.animation.curAnim != null && spr.animation.curAnim.name == 'confirm' && !spr.animation.curAnim.finished)
					return;
				var prevAllow:Bool = _allowRemoteStrumAnim;
				_allowRemoteStrumAnim = true;
				try
				{
					spr.playAnim(animName, true);
					var rVal:Float = msg.reset != null ? Std.parseFloat(Std.string(msg.reset)) : 0;
					if (animName == 'pressed' && rVal <= 0) rVal = 0.30;
					else if (animName == 'confirm' && rVal <= 0) rVal = Conductor.stepCrochet * 1.25 / 1000 / playbackRate;
					spr.resetAnim = rVal;
				}
				catch (_:Dynamic) {}
				_allowRemoteStrumAnim = prevAllow;
			}
		}
	}

	function toggleLocalOnlineEmoteWheel()
	{
		if (onlineEmoteWheel == null || isNotesOnlyMode() || paused || subState != null || endingSong || online.OnlineManager.isLocalSpectator())
			return;
		if (onlineEmoteWheel.isOpen)
		{
			onlineEmoteWheel.close();
			return;
		}
		var ch:Character = getLocalChar();
		if (ch == null || ch.missingCharacter || ch.isStub) return;
		onlineEmoteWheel.openForCharacter(ch);
	}

	function initSoloEmoteWheel()
	{
		if (isOnlineMatch() || isNotesOnlyMode() || !ClientPrefs.data.singleplayerEmoteWheel) return;
		if (cne != null)
		{
			cne.initSoloEmoteWheelIfEnabled();
			return;
		}
		if (onlineEmoteWheel != null || soloEmoteBtn != null) return;
		var emCam:FlxCamera = (camMobile != null) ? camMobile : camHUD;
		onlineEmoteWheel = new online.OnlineEmoteWheel(emCam, function(animName:String)
		{
			triggerLocalOnlineEmote(animName);
		});
		add(onlineEmoteWheel);
		soloEmoteBtn = new online.OnlineEmoteWheel.SoloEmoteButton(emCam, toggleLocalOnlineEmoteWheel);
		add(soloEmoteBtn);
	}

	function onSharedGameplayReady()
	{
		// Single entry point for additive PlayState overlays that work across Psych, V-Slice, and CNE.
		initTurnCountdownWidget();
		initSoloEmoteWheel();
	}

	function onSharedGameplayUpdate(elapsed:Float)
	{
		if (turnCountdownWidget != null)
		{
			if (cne != null)
				turnCountdownWidget.updateCountdown(cne.getSharedSongPosition(), cne.getSharedPlaybackRate(), cne.isSharedGameplayActive());
			else
				turnCountdownWidget.updateCountdown(Conductor.songPosition, playbackRate, startedCountdown && !inCutscene);
		}
	}

	function initTurnCountdownWidget()
	{
		if (turnCountdownWidget != null)
		{
			remove(turnCountdownWidget, true);
			try { turnCountdownWidget.destroy(); } catch (_:Dynamic) {}
			turnCountdownWidget = null;
		}
		if (!online.OnlineManager.isTurnCountdownEnabled()) return;
		if (isOnlineMatch() && online.OnlineManager.isPassiveSpectator()) return;

		var times:Array<Float> = [];
		if (cne != null)
		{
			times = cne.getSharedLocalNoteTimes();
		}
		else
		{
			if (unspawnNotes != null)
			{
				for (n in unspawnNotes)
					if (n != null && isLocalNote(n) && !n.isSustainNote && !n.ignoreNote)
						times.push(n.strumTime);
			}
			if (notes != null && notes.members != null)
			{
				for (n in notes.members)
					if (n != null && isLocalNote(n) && !n.isSustainNote && !n.ignoreNote)
						times.push(n.strumTime);
			}
		}
		if (times.length == 0) return;

		turnCountdownWidget = new objects.TurnCountdownWidget(camHUD);
		turnCountdownWidget.setSourceCamera(camGame);
		turnCountdownWidget.setPlayerNoteTimes(times);
		syncTurnCountdownAnchor();
		add(turnCountdownWidget);
	}

	function syncTurnCountdownAnchor()
	{
		if (turnCountdownWidget == null) return;
		var isDown:Bool = isEffectiveDownScroll();
		var isMid:Bool = ClientPrefs.data.middleScroll;
		var hudW:Float = (camHUD != null && camHUD.width > 0) ? camHUD.width : backend.WidescreenUtil.getHudWidth();
		var hudH:Float = (camHUD != null && camHUD.height > 0) ? camHUD.height : FlxG.height;
		var plrMinX = 1e9;
		var plrMaxX = -1e9;
		var plrCnt = 0;
		if (cne != null)
		{
			var b = cne.getSharedLocalStrumBounds();
			if (b != null)
			{
				isDown = b.downscroll;
				isMid = b.middlescroll;
				plrMinX = b.minX;
				plrMaxX = b.maxX;
				plrCnt = b.count;
			}
		}
		else
		{
			var localStrums = getLocalStrums();
			if (localStrums != null && localStrums.members != null)
			{
				for (s in localStrums.members)
				{
					if (s == null) continue;
					if (s.x < plrMinX) plrMinX = s.x;
					if (s.x + s.width > plrMaxX) plrMaxX = s.x + s.width;
					plrCnt++;
				}
			}
		}
		var fixedBaseY:Float = isDown ? (hudH - 98.0) : 102.0;
		var cx = hudW * 0.5;
		var cy:Float = fixedBaseY;
		if (isMid)
		{
			if (plrCnt > 0 && plrMaxX > plrMinX)
				cx = (plrMinX + plrMaxX) * 0.5;
			cy = isDown ? (fixedBaseY - 94.0) : (fixedBaseY + 94.0);
		}
		turnCountdownWidget.setAnchorCenter(cx, cy, 0.0);
	}

	function triggerLocalOnlineEmote(animName:String)
	{
		if (animName == null) return;
		var clean = animName.trim();
		if (clean.length == 0 || clean.length > 48) return;
		var ch:Character = getLocalChar();
		if (ch == null || !ch.hasAnimation(clean)) return;
		ch.playAnim(clean, true);
		if (!isOnlineMatch() || online.OnlineManager.shouldPlayPlayerSkinSound(online.OnlineManager.myId, false))
			ch.playAnimSound(clean, false);
		ch.specialAnim = true;
		ch.heyTimer = online.OnlineEmoteWheel.estimateAnimDuration(ch, clean);
		ch.holdTimer = 0;
		if (isOnlineMatch()) online.OnlineManager.sendLobbyEmote(clean);
	}

	function handleRemoteMatchEmote(fromId:String, animName:String)
	{
		if (isNotesOnlyMode() || fromId == null || fromId.length == 0 || animName == null) return;
		var clean = animName.trim();
		if (clean.length == 0) return;
		var fromBf = !onlinePlaysAsBF();
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null)
		{
			for (m in online.OnlineManager.room.members)
			{
				if (m != null && m.id == fromId)
				{
					fromBf = m.bfSide;
					break;
				}
			}
		}
		var ch:Character = getOnlineCharForPlayer(fromId, fromBf);
		if (ch != null && ch.hasAnimation(clean))
		{
			ch.playAnim(clean, true);
			if (online.OnlineManager.shouldPlayPlayerSkinSound(fromId, false))
				ch.playAnimSound(clean, false);
			ch.specialAnim = true;
			ch.heyTimer = online.OnlineEmoteWheel.estimateAnimDuration(ch, clean);
			ch.holdTimer = 0;
		}
	}

	function resolveCharAnimFallback(char:Character, animName:String):String
	{
		if (char == null || animName == null || animName.length == 0) return '';
		if (char.hasAnimation(animName)) return animName;
		var cur = animName;
		while (cur.indexOf('-') > 0)
		{
			cur = cur.substr(0, cur.lastIndexOf('-'));
			if (char.hasAnimation(cur)) return cur;
		}
		var low = animName.toLowerCase();
		for (base in singAnimations)
		{
			var bLow = base.toLowerCase();
			if (low.startsWith(bLow))
			{
				if (low.indexOf('miss') >= 0 && char.hasAnimation(base + 'miss'))
					return base + 'miss';
				if (char.hasAnimation(base))
					return base;
			}
		}
		return '';
	}

	function handleRemoteCharPlay(msg:Dynamic)
	{
		if (msg == null || msg.anim == null) return;
		var animName = Std.string(msg.anim);
		var isGF = msg.gf == true;
		var fromId:String = msg.from != null ? Std.string(msg.from) : '';
		var fromBf:Bool = (msg.bfSide != null) ? (msg.bfSide == true) : !onlinePlaysAsBF();
		var char:Character = isGF ? gf : getOnlineCharForPlayer(fromId, fromBf);
		if (char != null && animName.toLowerCase().indexOf('miss') >= 0 && !char.hasAnimation(animName))
		{
			for (dIdx in 0...singAnimations.length)
			{
				if (animName.toLowerCase().indexOf(singAnimations[dIdx].toLowerCase()) >= 0)
				{
					playCharacterVisualMiss(char, dIdx);
					return;
				}
			}
		}
		var resolvedAnim = resolveCharAnimFallback(char, animName);
		if (char != null && resolvedAnim.length > 0)
		{
			var prevTwn:FlxTween = _missRgbTweens.get(char);
			if (prevTwn != null)
			{
				prevTwn.cancel();
				_missRgbTweens.remove(char);
			}
			char.color = FlxColor.WHITE;
			char.playAnim(resolvedAnim, true);
			char.holdTimer = 0;
			if (msg.special == true) char.specialAnim = true;
		}
	}

	function handleOnlineClockSync(msg:Dynamic)
	{
		if (!isOnlineMatch() || online.OnlineManager.isHost() || endingSong || paused) return;
		if (FlxG.sound.music == null || msg == null || msg.pos == null) return;
		var hostMusicMs:Float = online.OnlineManager.parseFloatField(msg.pos, -1.0);
		if (hostMusicMs < 0) return;

		var elapsedSinceSentMs = 0.0;
		var hasFreshAge = false;
		var srvTs:Float = online.OnlineManager.parseFloatField(msg.serverTs, -1.0);
		if (srvTs > 1000000000000.0 && online.OnlineManager.hasServerClockSync())
		{
			var rawAgeMs:Float = online.OnlineManager.getServerTimeMs() - srvTs;
			// reject stale/buffered TCP packets delivered late after a weak Wi-Fi / LAN stall
			if (rawAgeMs > 700.0 || rawAgeMs < -300.0)
				return;
			elapsedSinceSentMs = Math.max(0.0, rawAgeMs);
			hasFreshAge = (rawAgeMs >= 0.0 && rawAgeMs <= 200.0);
		}
		else
		{
			var hostPing:Float = online.OnlineManager.parseFloatField(msg.hostPing, 0.0);
			if (online.OnlineManager.pingMs > 300 || hostPing > 300)
				return;
			elapsedSinceSentMs = Math.min(250.0, Math.max(0.0, (hostPing + online.OnlineManager.pingMs) * 0.25));
			hasFreshAge = (online.OnlineManager.pingMs <= 140 && hostPing <= 140);
		}

		var expectedMusicMs:Float = hostMusicMs + elapsedSinceSentMs * playbackRate;

		// late-load recovery only: if host is already playing while this guest is still waiting/counting down, snap into song
		if (startingSong)
		{
			if (expectedMusicMs >= 150.0 && (FlxG.sound.music.length <= 0 || expectedMusicMs < FlxG.sound.music.length - 250.0))
			{
				setOnlineWaitBannerVisible(false, true);
				if (startTimer != null) startTimer.cancel();
				_onlineServerStarted = true;
				_onlineTargetStartLocalMs = 0;
				if (!startedCountdown)
				{
					_onlineCountdownStartLocalMs = online.OnlineManager.localMonotonicMs() - (Conductor.crochet * 5.0 / playbackRate);
					startCountdown();
					if (startTimer != null) startTimer.cancel();
				}
				_onlineSongZeroLocalMs = online.OnlineManager.localMonotonicMs() - (expectedMusicMs / playbackRate);
				startSong();
				_onlineInitialClockSnapped = true;
				if (FlxG.sound.music != null && FlxG.sound.music.length > 0)
				{
					var targetSnap = Math.max(0.0, Math.min(FlxG.sound.music.length - 50.0, expectedMusicMs));
					FlxG.sound.music.time = targetSnap;
					if (vocals != null && targetSnap < vocals.length) vocals.time = targetSnap;
					if (opponentVocals != null && targetSnap < opponentVocals.length) opponentVocals.time = targetSnap;
					Conductor.songPosition = targetSnap + Conductor.offset;
				}
			}
			return;
		}

		// once the song is actively playing (!startingSong), never seek/rewind audio mid-song
		// pre-start synchronization handles start alignment
		_onlineInitialClockSnapped = true;
	}

	function handleRemoteMechKey(msg:Dynamic)
	{
		if (msg == null || msg.key == null) return;
		if (msg.bfSide == true && !onlinePlaysAsBF() && onlineForcedSingleSide == 0)
		{
			var k = Std.string(msg.key).trim().toUpperCase();
			if (k == 'SPACE' || k == 'SHIFT')
			{
				_onlineRemoteBfMechKeys.set(k, haxe.Timer.stamp() + 0.30);
				_onlineRemoteBfMechLatchFrame.remove(k);
			}
		}
	}

	public var skipArrowStartTween:Bool = false; //for lua
	private function generateStaticArrows(player:Int)
	{
		var curMania:Int = backend.ManiaUtil.getMania(SONG);
		var keyCount:Int = curMania + 1;

		if (isVSliceMobile())
		{
			var hudX:Float = backend.WidescreenUtil.getHudOffsetX();
			var vsliceCenters:Array<Float> = backend.ManiaUtil.getVSliceCenters(curMania, FlxG.width, true);
			var oppStartX:Float = (hudX > 0) ? (-hudX + 28) : 20;
			var oppScaleMult:Float = (keyCount <= 4) ? 1.0 : (4.0 / keyCount);
			var oppStep:Float = ((hudX > 0) ? 56 : 52) * oppScaleMult;
			var oppScale:Float = (PlayState.isPixelStage ? (PlayState.daPixelZoom * 0.50) : 0.35) * oppScaleMult;
			var playerCenterY:Float = getVSlicePlayerStrumCenterY();
			var isLocalSide:Bool = isOnlineMatch() ? ((player == 1) == onlinePlaysAsBF()) : (player == 1);

			for (i in 0...keyCount)
			{
				var babyArrow = new StrumNote(0, 0, i, player, curMania);
				babyArrow.downScroll = true;

				if (isLocalSide)
				{
					babyArrow.x = vsliceCenters[i] - hudX - (babyArrow.width * 0.5);
					babyArrow.y = playerCenterY - (babyArrow.height * 0.5);
					babyArrow.alpha = 1.0;
				}
				else
				{
					babyArrow.scale.set(oppScale, oppScale);
					babyArrow.updateHitbox();
					babyArrow.centerOffsets();
					babyArrow.centerOrigin();
					babyArrow.x = oppStartX + (oppStep * i);
					babyArrow.y = 48;
					babyArrow.alpha = (ClientPrefs.data.hideHud || isBlazinForcedMiddleScroll()) ? 0.0 : 1.0;
					if (isBlazinForcedMiddleScroll()) babyArrow.visible = false;
				}

				if (player == 1) playerStrums.add(babyArrow);
				else opponentStrums.add(babyArrow);

				strumLineNotes.add(babyArrow);
				babyArrow.vsliceBaseX = babyArrow.x;
				babyArrow.vsliceBaseY = babyArrow.y;
				vsliceCanonicalStrums.set(babyArrow, {x: babyArrow.x, y: babyArrow.y, scale: babyArrow.scale.x, w: babyArrow.width, h: babyArrow.height, alpha: babyArrow.alpha});
		if (isOnlineMatch())
					onlineCanonicalStrums.set(babyArrow, {x: babyArrow.x, y: babyArrow.y, scaleX: babyArrow.scale.x, scaleY: babyArrow.scale.y, w: babyArrow.width, h: babyArrow.height, alpha: babyArrow.alpha, downScroll: true, direction: 90, isLocal: isLocalSide});
			}
			return;
		}

		var localCoopNow:Bool = isLocalCoopOppActive();
		var blazinMid = !localCoopNow && isBlazinForcedMiddleScroll();
		var strumLineX:Float = (!localCoopNow && (ClientPrefs.data.middleScroll || blazinMid)) ? STRUM_X_MIDDLESCROLL : STRUM_X;
		var strumLineY:Float = ClientPrefs.data.downScroll ? (FlxG.height - 150) : 50;
		var midSplit:Int = (keyCount == 4) ? 1 : (Math.floor(keyCount / 2) - 1);
		var isLocalSideNormal:Bool = isOnlineMatch() ? ((player == 1) == onlinePlaysAsBF()) : (player == 1);
		for (i in 0...keyCount)
		{
			// FlxG.log.add(i);
			var targetAlpha:Float = 1;
			if (!isLocalSideNormal && !localCoopNow)
			{
				if(blazinMid || !ClientPrefs.data.opponentStrums) targetAlpha = 0;
				else if(ClientPrefs.data.middleScroll) targetAlpha = 0.35;
			}

			var babyArrow = new StrumNote(strumLineX, strumLineY, i, player, curMania);
			babyArrow.downScroll = ClientPrefs.data.downScroll;
			var scriptHiddenStrum:Bool = !isOnlineMatch() && ((player == 0 && opponentStrums != null && !opponentStrums.visible) || (player == 1 && playerStrums != null && !playerStrums.visible));
			if ((blazinMid && !isLocalSideNormal) || scriptHiddenStrum)
			{
				babyArrow.visible = false;
				babyArrow.alpha = 0;
			}
			else if (!isStoryMode && !skipArrowStartTween)
			{
				//babyArrow.y -= 10;
				babyArrow.alpha = 0;
				FlxTween.tween(babyArrow, {/*y: babyArrow.y + 10,*/ alpha: targetAlpha}, 1, {ease: FlxEase.circOut, startDelay: 0.5 + (0.2 * i)});
			}
			else babyArrow.alpha = targetAlpha;

			if(!localCoopNow && (ClientPrefs.data.middleScroll || blazinMid) && curMania == 3 && !isLocalSideNormal)
			{
				babyArrow.x += 310;
				if(i > midSplit) { //Up and Right
					babyArrow.x += getHudWidth() / 2 + 25;
				}
			}

			if (player == 1)
				playerStrums.add(babyArrow);
			else
				opponentStrums.add(babyArrow);

			strumLineNotes.add(babyArrow);
			babyArrow.playerPosition();
			babyArrow.vsliceBaseX = babyArrow.x;
			babyArrow.vsliceBaseY = babyArrow.y;
		if (isOnlineMatch())
				onlineCanonicalStrums.set(babyArrow, {x: babyArrow.x, y: babyArrow.y, scaleX: babyArrow.scale.x, scaleY: babyArrow.scale.y, w: babyArrow.width, h: babyArrow.height, alpha: targetAlpha, downScroll: ClientPrefs.data.downScroll, direction: 90, isLocal: isLocalSideNormal});
		}
	}

	function hasActiveCustomHudStripRenderer():Bool
	{
		if (variables != null && variables.exists('g3d'))
		{
			var g3dObj:Dynamic = variables.get('g3d');
			if (g3dObj != null)
			{
				try { if (Reflect.field(g3dObj, 'ready') == true) return true; } catch (_:Dynamic) {}
			}
		}
		if (noteGroup != null && noteGroup.members != null)
		{
			for (m in noteGroup.members)
			{
				if (m != null && m.exists && m.visible && Std.isOfType(m, flixel.FlxStrip))
					return true;
			}
		}
		if (members != null)
		{
			for (m in members)
			{
				if (m != null && m.exists && m.visible && Std.isOfType(m, flixel.FlxStrip))
					return true;
			}
		}
		return false;
	}

	// detects when a singleplayer script splits a playable side's lanes far apart to screen edges
	// (e.g. bite script.lua pushing opponentStrums 0,1 by -500px and 2,3 by +500px)
	function isFairPlaySideSplit(grp:FlxTypedGroup<StrumNote>, sideActive:Bool):Bool
	{
		if (grp == null || !sideActive || grp.length < 2) return false;
		var mnX:Float = Math.POSITIVE_INFINITY;
		var mxX:Float = Math.NEGATIVE_INFINITY;
		var canMnX:Float = Math.POSITIVE_INFINITY;
		var canMxX:Float = Math.NEGATIVE_INFINITY;
		var maxAdjGap = 0.0;
		var prevX:Float = Math.NaN;
		var cnt = 0;
		for (s in grp.members)
		{
			if (s == null || !s.exists) continue;
			var c = onlineCanonicalStrums.get(s);
			if (c == null || c.alpha < 0.2) continue;
			cnt++;
			if (s.x < mnX) mnX = s.x;
			if (s.x > mxX) mxX = s.x;
			if (c.x < canMnX) canMnX = c.x;
			if (c.x > canMxX) canMxX = c.x;
			if (!Math.isNaN(prevX))
			{
				var g = Math.abs(s.x - prevX);
				if (g > maxAdjGap) maxAdjGap = g;
			}
			prevX = s.x;
		}
		if (cnt < 2) return false;
		var curSpan:Float = mxX - mnX;
		var canSpan = Math.max(220.0, canMxX - canMnX);
		return (curSpan > canSpan + 280.0 && maxAdjGap > 280.0)
			|| (curSpan > canSpan + 180.0 && maxAdjGap > 170.0);
	}

	// checks if either active side had all its lanes collapsed OFF-SCREEN or HIDDEN onto one spot
	function isFairPlaySideCollapsed(grp:FlxTypedGroup<StrumNote>, sideActive:Bool, minValidX:Float, maxValidX:Float):Bool
	{
		if (grp == null || !sideActive || grp.length < 2) return false;
		var mnX:Float = Math.POSITIVE_INFINITY;
		var mxX:Float = Math.NEGATIVE_INFINITY;
		var mnY:Float = Math.POSITIVE_INFINITY;
		var mxY:Float = Math.NEGATIVE_INFINITY;
		var cnt = 0;
		var anyVisOnScreen = false;
		for (s in grp.members)
		{
			if (s == null || !s.exists) continue;
			var c = onlineCanonicalStrums.get(s);
			if (c == null || c.alpha < 0.2) continue;
			cnt++;
			if (s.x < mnX) mnX = s.x;
			if (s.x > mxX) mxX = s.x;
			if (s.y < mnY) mnY = s.y;
			if (s.y > mxY) mxY = s.y;
			if (s.visible && s.alpha > 0.20 && s.x + Math.max(24, s.width) >= minValidX - 40 && s.x <= maxValidX + 40 && s.y + Math.max(24, s.height) >= -40 && s.y <= FlxG.height + 40)
				anyVisOnScreen = true;
		}
		return (!anyVisOnScreen && cnt >= 2 && (mxX - mnX) < 32.0 && (mxY - mnY) < 32.0);
	}

	function refreshOnlineCanonicalStrumsFromLive()
	{
		if (onlineCanonicalStrums == null || opponentStrums == null || playerStrums == null) return;
		var localIsBf:Bool = onlinePlaysAsBF();
		onlineCanonicalStrums.clear();
		var oppMaxA:Float = 0.0;
		for (st in opponentStrums.members)
			if (st != null && st.exists && st.alpha > oppMaxA) oppMaxA = st.alpha;
		var plrMaxA:Float = 0.0;
		for (st in playerStrums.members)
			if (st != null && st.exists && st.alpha > plrMaxA) plrMaxA = st.alpha;
		for (st in opponentStrums.members)
		{
			if (st == null || !st.exists) continue;
			var effA:Float = st.alpha;
			if (effA < 0.25 && (!localIsBf || oppMaxA >= 0.30))
				effA = (oppMaxA >= 0.30) ? oppMaxA : 1.0;
			onlineCanonicalStrums.set(st, {
				x: st.x, y: st.y,
				scaleX: Math.max(0.25, Math.abs(st.scale.x)),
				scaleY: Math.max(0.25, Math.abs(st.scale.y)),
				w: Math.max(24.0, st.width), h: Math.max(24.0, st.height),
				alpha: effA, downScroll: st.downScroll, direction: st.direction,
				isLocal: !localIsBf
			});
		}
		for (st in playerStrums.members)
		{
			if (st == null || !st.exists) continue;
			var effA:Float = st.alpha;
			if (effA < 0.25 && (localIsBf || plrMaxA >= 0.30))
				effA = (plrMaxA >= 0.30) ? plrMaxA : 1.0;
			onlineCanonicalStrums.set(st, {
				x: st.x, y: st.y,
				scaleX: Math.max(0.25, Math.abs(st.scale.x)),
				scaleY: Math.max(0.25, Math.abs(st.scale.y)),
				w: Math.max(24.0, st.width), h: Math.max(24.0, st.height),
				alpha: effA, downScroll: st.downScroll, direction: st.direction,
				isLocal: localIsBf
			});
		}
		// Level nearly-flat rebuilt rows (e.g. partial multi-key slide-in lerp or 107-112px frame height drift)
		// to the median vertical center so outer/kept lanes never stay offset a few pixels from new lanes.
		inline function levelFlatRow(grp:FlxTypedGroup<StrumNote>)
		{
			var cys:Array<Float> = [];
			var active:Array<StrumNote> = [];
			for (st in grp.members)
			{
				if (st == null || !st.exists) continue;
				active.push(st);
				cys.push(st.y + st.height * 0.5);
			}
			if (cys.length >= 2)
			{
				cys.sort(function(a:Float, b:Float):Int return a < b ? -1 : (a > b ? 1 : 0));
				var span:Float = cys[cys.length - 1] - cys[0];
				if (span > 0.5 && span <= 40.0)
				{
					var medCY:Float = cys[Std.int(cys.length >> 1)];
					for (st in active)
					{
						var alignedY:Float = medCY - st.height * 0.5;
						st.y = alignedY;
						var cfg = onlineCanonicalStrums.get(st);
						if (cfg != null) cfg.y = alignedY;
					}
				}
			}
		}
		levelFlatRow(opponentStrums);
		levelFlatRow(playerStrums);
	}

	function swapOnlineOppMiddleScrollLayout():Bool
	{
		if (opponentStrums == null || playerStrums == null) return false;
		var n:Int = opponentStrums.length;
		if (n <= 0 || playerStrums.length != n) return false;
		var o0 = opponentStrums.members[0];
		var p0 = playerStrums.members[0];
		if (o0 == null || p0 == null) return false;
		if (!(o0.alpha <= 0.45 && p0.alpha >= 0.85)) return false;
		for (i in 0...n)
		{
			var os = opponentStrums.members[i];
			var ps = playerStrums.members[i];
			if (os == null || ps == null) continue;
			FlxTween.cancelTweensOf(os);
			FlxTween.cancelTweensOf(ps);
			var tx:Float = os.x; os.x = ps.x; ps.x = tx;
			var ta:Float = os.alpha; os.alpha = ps.alpha; ps.alpha = ta;
			os.visible = (os.alpha > 0.01);
			ps.visible = (ps.alpha > 0.01);
		}
		return true;
	}

	function syncOnlineRebuiltStrums(elapsed:Float)
	{
		if (!isOnlineMatch() || opponentStrums == null || playerStrums == null) return;
		var oLen:Int = opponentStrums.length;
		var pLen:Int = playerStrums.length;
		if (oLen <= 0 || pLen <= 0) return;
		var o0:StrumNote = opponentStrums.members[0];
		var p0:StrumNote = playerStrums.members[0];
		var changed:Bool = (o0 != _lastDynOppStrum0 || p0 != _lastDynPlrStrum0 || oLen != _lastDynOppStrumLen || pLen != _lastDynPlrStrumLen);
		if (changed)
		{
			var wasInit:Bool = (_lastDynOppStrum0 != null || _lastDynPlrStrum0 != null);
			_lastDynOppStrum0 = o0;
			_lastDynPlrStrum0 = p0;
			_lastDynOppStrumLen = oLen;
			_lastDynPlrStrumLen = pLen;
			if (wasInit && oLen == pLen)
			{
				// Allow dynamic multi-key rebuild animations (fade-in/slide-in/rescale) to settle
				// before snapshotting canonical strums, so neither Fair Play Lock nor Modchart: Off
				// freezes new lanes at frame-0 (alpha=0, old 4K positions/scale).
				_onlineDynStrumSettleTimer = 1.35;
				_onlineDynStrumQuietTime = 0;
				_onlineDynStrumNeedsRefresh = true;
				_onlineOppMidSwapTimer = 0;
				_onlineModchartBadTimer = 0;
				_onlineDynStrumPrevSnap.clear();
				onlineCanonicalStrums.clear();
				if (_onlineStrumsLocked)
				{
					var lockedCam:FlxCamera = getLockedNoteCamera();
					if (lockedCam != null)
					{
						for (st in opponentStrums.members) if (st != null) st.cameras = [lockedCam];
						for (st in playerStrums.members) if (st != null) st.cameras = [lockedCam];
					}
				}
			}
		}
		if (_onlineDynStrumNeedsRefresh && elapsed > 0)
		{
			_onlineDynStrumSettleTimer = Math.max(0, _onlineDynStrumSettleTimer - elapsed);
			var hasPrev:Bool = false;
			var maxDx:Float = 0;
			var maxDy:Float = 0;
			var maxDa:Float = 0;
			var maxDsc:Float = 0;
			var allPlrVis:Bool = true;
			var allOppVis:Bool = true;
			var minOppA:Float = ClientPrefs.data.middleScroll ? 0.25 : 0.85;
			inline function trackGroup(grp:FlxTypedGroup<StrumNote>, isPlr:Bool)
			{
				for (st in grp.members)
				{
					if (st == null || !st.exists) continue;
					if (isPlr && st.alpha < 0.85) allPlrVis = false;
					if (!isPlr && ClientPrefs.data.opponentStrums && st.alpha < minOppA) allOppVis = false;
					var prev = _onlineDynStrumPrevSnap.get(st);
					if (prev != null)
					{
						hasPrev = true;
						var dx = Math.abs(st.x - prev.x); if (dx > maxDx) maxDx = dx;
						var dy = Math.abs(st.y - prev.y); if (dy > maxDy) maxDy = dy;
						var da = Math.abs(st.alpha - prev.a); if (da > maxDa) maxDa = da;
						var dsc = Math.abs(st.scale.x - prev.sx); if (dsc > maxDsc) maxDsc = dsc;
						prev.x = st.x; prev.y = st.y; prev.a = st.alpha; prev.sx = st.scale.x;
					}
					else
					{
						_onlineDynStrumPrevSnap.set(st, {x: st.x, y: st.y, a: st.alpha, sx: st.scale.x});
					}
				}
			}
			trackGroup(opponentStrums, false);
			trackGroup(playerStrums, true);
			if (hasPrev && allPlrVis && allOppVis && maxDx < 0.15 && maxDy < 0.12 && maxDa < 0.005 && maxDsc < 0.002)
				_onlineDynStrumQuietTime += elapsed;
			else
				_onlineDynStrumQuietTime = 0;

			if (_onlineDynStrumQuietTime >= 0.08 || _onlineDynStrumSettleTimer <= 0)
			{
				_onlineDynStrumNeedsRefresh = false;
				_onlineDynStrumSettleTimer = 0;
				_onlineDynStrumQuietTime = 0;
				_onlineDynStrumPrevSnap.clear();
				if (!onlinePlaysAsBF() && ClientPrefs.data.middleScroll && onlineForcedSingleSide == 0)
					swapOnlineOppMiddleScrollLayout();
				refreshOnlineCanonicalStrumsFromLive();
				if (_onlineStrumsLocked) _onlineLockAnimT = 1.0;
			}
		}
	}

	function handleOnlineOppDynamicKeys()
	{
		if (!isOnlineMatch() || onlinePlaysAsBF() || _isWatchingReplay || cpuControlled || paused || inCutscene || !startedCountdown || !generatedMusic || endingSong) return;
		if (opponentStrums == null || opponentStrums.length <= 0 || opponentStrums.length == 4) return;
		if (strumsBlocked == null || strumsBlocked.length == 0 || strumsBlocked[0] != true) return;
		var localCh = getLocalChar();
		if (localCh != null && localCh.stunned) return;
		var kc:Int = opponentStrums.length;
		var hasTouch:Bool = (mobile.TouchHitbox.current != null);
		var fallback10:Array<FlxKey> = [FlxKey.A, FlxKey.S, FlxKey.D, FlxKey.F, FlxKey.G, FlxKey.H, FlxKey.J, FlxKey.K, FlxKey.L, FlxKey.SEMICOLON];
		for (i in 0...kc)
		{
			var jp = false;
			var pr = false;
			var jr = false;
			if (hasTouch)
			{
				var act:String = (kc <= 9) ? ((kc - 1) + '_key_' + i) : ('codename_lane_' + i);
				var alt:String = 'codename_lane_' + i;
				if (mobile.TouchHitbox.current.isJustPressed(act) || (act != alt && mobile.TouchHitbox.current.isJustPressed(alt))) jp = true;
				if (mobile.TouchHitbox.current.isPressed(act) || (act != alt && mobile.TouchHitbox.current.isPressed(alt))) pr = true;
				if (mobile.TouchHitbox.current.isJustReleased(act) || (act != alt && mobile.TouchHitbox.current.isJustReleased(alt))) jr = true;
			}
			var binds:Array<FlxKey> = ClientPrefs.keyBinds.get((kc - 1) + '_key_' + i);
			if (binds != null)
			{
				for (fk in binds)
				{
					if (fk == NONE || cast(fk, Int) < 0) continue;
					if (!jp && FlxG.keys.checkStatus(fk, JUST_PRESSED)) jp = true;
					if (!pr && FlxG.keys.checkStatus(fk, PRESSED)) pr = true;
					if (!jr && FlxG.keys.checkStatus(fk, JUST_RELEASED)) jr = true;
				}
			}
			else if (kc == 10 && i < fallback10.length)
			{
				var fk10:FlxKey = fallback10[i];
				if (!jp && FlxG.keys.checkStatus(fk10, JUST_PRESSED)) jp = true;
				if (!pr && FlxG.keys.checkStatus(fk10, PRESSED)) pr = true;
				if (!jr && FlxG.keys.checkStatus(fk10, JUST_RELEASED)) jr = true;
			}
			if (jp)
			{
				var lastT:Float = Conductor.songPosition;
				if (Conductor.songPosition >= 0 && FlxG.sound.music != null) Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;
				var cands:Array<Note> = [];
				for (n in notes.members)
				{
					if (n != null && n.exists && !n.isSustainNote && n.canBeHit && isLocalNote(n) && !n.tooLate && !n.wasGoodHit && !n.blockHit && n.noteData == i)
						cands.push(n);
				}
				if (cands.length > 0)
				{
					cands.sort(function(a:Note, b:Note):Int {
						if (a.lowPriority != b.lowPriority) return a.lowPriority ? 1 : -1;
						return (a.strumTime < b.strumTime) ? -1 : ((a.strumTime > b.strumTime) ? 1 : 0);
					});
					var fn:Note = cands[0];
					if (cands.length > 1 && cands[1].noteData == fn.noteData && Math.abs(cands[1].strumTime - fn.strumTime) < 1.0)
						invalidateNote(cands[1]);
					goodNoteHit(fn);
				}
				Conductor.songPosition = lastT;
				var spr = opponentStrums.members[i];
				if (spr != null && (spr.animation.curAnim == null || spr.animation.curAnim.name != 'confirm'))
				{
					spr.playAnim('pressed');
					spr.resetAnim = 0;
					online.OnlineManager.sendStrumPlay('pressed', i, 0);
				}
			}
			if (pr && notes.length > 0)
			{
				for (n in notes.members)
				{
					if (n == null || !n.exists || !n.isSustainNote || !n.canBeHit || !isLocalNote(n) || n.tooLate || n.wasGoodHit || n.blockHit || n.noteData != i) continue;
					if (guitarHeroSustains && (n.parent == null || !n.parent.wasGoodHit)) continue;
					goodNoteHit(n);
				}
			}
			if (jr)
			{
				var sprR = opponentStrums.members[i];
				if (sprR != null)
				{
					sprR.playAnim('static');
					sprR.resetAnim = 0;
				}
				online.OnlineManager.sendStrumPlay('static', i, 0);
			}
		}
	}

	inline function isFairPlayColorDark(col:FlxColor):Bool
	{
		return col.alpha >= 180 && col.red <= 32 && col.green <= 32 && col.blue <= 32;
	}

	function isFairPlayCamBlackedOut(cam:FlxCamera):Bool
	{
		if (cam == null) return false;
		if (!cam.visible || cam.alpha < 0.08) return true;
		@:privateAccess
		{
			if (cam._fxFlashAlpha >= 0.65 && cam._fxFlashDuration >= 0.6 && isFairPlayColorDark(cam._fxFlashColor))
				return true;
			if (cam._fxFadeAlpha >= 0.65 && isFairPlayColorDark(cam._fxFadeColor))
				return true;
		}
		return false;
	}

	function isVideoSpriteActive(obj:flixel.FlxBasic):Bool
	{
		if (obj == null || !obj.exists || !obj.alive || !obj.visible) return false;
		#if VIDEOS_ALLOWED
		if (Std.isOfType(obj, objects.VideoSprite))
		{
			var vs:objects.VideoSprite = cast obj;
			return vs.alpha >= 0.08;
		}
		if (Std.isOfType(obj, backend.CNECompact.CneVideoSprite))
		{
			var cv:backend.CNECompact.CneVideoSprite = cast obj;
			if (cv.alpha < 0.08 || cv.video == null) return false;
			var vb = cv.video.bitmap;
			return vb != null && (vb.isPlaying || (vb.bitmapData != null && cv.video.width > 80 && cv.video.height > 80));
		}
		#if (hxvlc || android)
		if (Std.isOfType(obj, backend.VideoSpriteManager))
		{
			var vm:backend.VideoSpriteManager = cast obj;
			if (vm.alpha < 0.08) return false;
			return vm.isPlaying || (vm.width > 80 && vm.height > 80);
		}
		if (Std.isOfType(obj, hxvlc.flixel.FlxVideoSprite))
		{
			var fv:hxvlc.flixel.FlxVideoSprite = cast obj;
			if (fv.alpha < 0.08) return false;
			var fb = fv.bitmap;
			return fb != null && (fb.isPlaying || (fb.bitmapData != null && fv.width > 80 && fv.height > 80));
		}
		#end
		#end
		return false;
	}

	function getHighestCoveringVideoCamera(noteCam:FlxCamera, ?forceScan:Bool = false):FlxCamera
	{
		#if !VIDEOS_ALLOWED
		return null;
		#else
		var cList = FlxG.cameras.list;
		if (cList == null || cList.length == 0) return null;
		var refCam:FlxCamera = (noteCam != null && noteCam != camFairNotes) ? noteCam : camHUD;
		var noteIdx:Int = (refCam != null) ? cList.indexOf(refCam) : 0;
		if (noteIdx < 0) noteIdx = 0;

		var bestCam:FlxCamera = null;
		var bestIdx:Int = -1;
		inline function considerCam(cand:FlxCamera)
		{
			if (cand == null || !cand.exists || !cand.visible || cand.alpha < 0.08) return;
			if (cand == camFairNotes || cand == camHitbox || cand == camMobile) return;
			var ci:Int = cList.indexOf(cand);
			if (ci >= noteIdx && ci > bestIdx)
			{
				bestIdx = ci;
				bestCam = cand;
			}
		}

		if (videoCutscene != null && isVideoSpriteActive(videoCutscene))
		{
			var vc:FlxCamera = (videoCutscene.cameras != null && videoCutscene.cameras.length > 0 && videoCutscene.cameras[0] != null)
				? videoCutscene.cameras[0] : FlxG.camera;
			considerCam(vc);
		}

		if (forceScan || _onlineVideoScanTimer <= 0.0)
		{
			_onlineVideoScanTimer = 0.08;
			var scanBestCam:FlxCamera = null;
			var scanBestIdx:Int = -1;
			function scanObj(obj:flixel.FlxBasic, inheritedCam:FlxCamera, depth:Int)
			{
				if (obj == null || !obj.exists || !obj.alive || !obj.visible) return;
				var objCam:FlxCamera = (obj.cameras != null && obj.cameras.length > 0 && obj.cameras[0] != null) ? obj.cameras[0] : inheritedCam;
				if (isVideoSpriteActive(obj))
				{
					if (objCam != null && objCam.exists && objCam.visible && objCam.alpha >= 0.08
						&& objCam != camFairNotes && objCam != camHitbox && objCam != camMobile)
					{
						var oi:Int = cList.indexOf(objCam);
						if (oi >= noteIdx && oi > scanBestIdx)
						{
							scanBestIdx = oi;
							scanBestCam = objCam;
						}
					}
					return;
				}
				if (depth >= 2) return;
				if (Std.isOfType(obj, flixel.group.FlxSpriteGroup))
				{
					var sg:flixel.group.FlxSpriteGroup = cast obj;
					if (sg.members != null)
						for (ch in sg.members)
							scanObj(ch, objCam, depth + 1);
				}
				else if (Std.isOfType(obj, flixel.group.FlxTypedGroup))
				{
					var rawMembers:Dynamic = Reflect.field(obj, 'members');
					if (rawMembers != null && Std.isOfType(rawMembers, Array))
					{
						var arr:Array<Dynamic> = cast rawMembers;
						for (ch in arr)
							if (ch != null && Std.isOfType(ch, flixel.FlxBasic))
								scanObj(cast ch, objCam, depth + 1);
					}
				}
			}
			if (members != null)
				for (m in members)
					if (m != videoCutscene)
						scanObj(m, FlxG.camera, 0);
			_onlineCachedVideoCam = scanBestCam;
		}

		if (_onlineCachedVideoCam != null)
			considerCam(_onlineCachedVideoCam);
		return bestCam;
		#end
	}

	function hasLocalNoteNearStart(lookAheadMs:Float):Bool
	{
		var needLocalBf:Bool = onlinePlaysAsBF();
		if (notes != null)
		{
			for (n in notes.members)
			{
				if (n == null || !n.exists || !n.alive || n.ignoreNote || n.hitCausesMiss) continue;
				if (n.mustPress == needLocalBf && (n.strumTime - Conductor.songPosition) <= lookAheadMs)
					return true;
			}
		}
		if (unspawnNotes != null)
		{
			var startLookAhead:Float = Conductor.songPosition + lookAheadMs;
			for (un in unspawnNotes)
			{
				if (un == null) continue;
				if (un.strumTime > startLookAhead) break;
				if (un.ignoreNote || un.hitCausesMiss) continue;
				if (un.mustPress == needLocalBf)
					return true;
			}
		}
		return false;
	}

	function restoreUnlockedNoteCamerasToHud()
	{
		if (camHUD == null) return;
		if (camFairNotes != null && FlxG.cameras.list != null)
		{
			var cList = FlxG.cameras.list;
			var fairIdx = cList.indexOf(camFairNotes);
			var maxBaseIdx = -1;
			for (bc in [camGame, camHUD, camOther])
			{
				if (bc != null)
				{
					var bi = cList.indexOf(bc);
					if (bi > maxBaseIdx) maxBaseIdx = bi;
				}
			}
			if (fairIdx >= 0 && maxBaseIdx >= 0 && fairIdx > maxBaseIdx + 1)
			{
				cList.splice(fairIdx, 1);
				var insertIdx:Int = Std.int(Math.min(cList.length, maxBaseIdx + 1));
				cList.insert(insertIdx, camFairNotes);
				syncCameraDisplayOrder(cList);
			}
		}
		if (strumLineNotes != null)
		{
			strumLineNotes.cameras = [camHUD];
			for (st in strumLineNotes)
				if (st != null && st.cameras != null && st.cameras.length == 1 && st.cameras[0] == camFairNotes)
					st.cameras = [camHUD];
		}
		if (notes != null)
		{
			notes.cameras = [camHUD];
			for (n in notes)
				if (n != null && n.cameras != null && n.cameras.length == 1 && n.cameras[0] == camFairNotes)
					n.cameras = [camHUD];
		}
		if (grpNoteSplashes != null)
		{
			grpNoteSplashes.cameras = [camHUD];
			for (sp in grpNoteSplashes)
				if (sp != null && sp.cameras != null && sp.cameras.length == 1 && sp.cameras[0] == camFairNotes)
					sp.cameras = [camHUD];
		}
		if (vsliceSustainTrails != null)
		{
			vsliceSustainTrails.cameras = [camHUD];
			for (tr in vsliceSustainTrails)
				if (tr != null && tr.cameras != null && tr.cameras.length == 1 && tr.cameras[0] == camFairNotes)
					tr.cameras = [camHUD];
		}
		if (vsliceHoldCovers != null)
		{
			vsliceHoldCovers.cameras = [camHUD];
			for (hc in vsliceHoldCovers)
				if (hc != null && hc.cameras != null && hc.cameras.length == 1 && hc.cameras[0] == camFairNotes)
					hc.cameras = [camHUD];
		}
	}

	function updateOnlineFairPlayGuard(elapsed:Float, syncNotes:Bool = true)
	{
		if (!isOnlineMatch() || !startedCountdown || endingSong || inCutscene) return;
		if (onlineCanonicalStrums == null) return;
		syncOnlineRebuiltStrums(elapsed);
		if (_onlineDynStrumNeedsRefresh) return;
		var custom3dActive:Bool = hasActiveCustomHudStripRenderer();

		var hudW:Int = getHudWidth();
		var hudOffX:Float = backend.WidescreenUtil.getHudOffsetX();
		// WideHudCamera already centers itself via _flashOffset.x, so its canonical x is 0.0 (not hudOffX)
		var hudTargetX:Float = (camHUD != null && Std.isOfType(camHUD, backend.WidescreenUtil.WideHudCamera)) ? 0.0 : hudOffX;
		var minValidX:Float = isVSliceMobile() ? -hudOffX : 0.0;
		var maxValidX:Float = isVSliceMobile() ? (hudW + hudOffX) : hudW;

		if (online.OnlineManager.isFairPlayLockEnabled() && _onlineVideoScanTimer > 0.0)
			_onlineVideoScanTimer = Math.max(0.0, _onlineVideoScanTimer - elapsed);

		if (!_onlineStrumsLocked)
		{
			if (!syncNotes) return;

			// host explicitly disabled modcharts for this room -> lock to baseline immediately (no toast spam)
			if (online.OnlineManager.isModchartsDisabled())
			{
				_onlineStrumsLocked = true;
				_onlineLockAnimT = 1.0;
			}
			else if (!online.OnlineManager.isFairPlayLockEnabled())
			{
				// Host turned Fair Lock OFF -> allow full modcharts freely without auto-locking off-screen strums
				return;
			}
			else
			{
				var localIsBf:Bool = onlinePlaysAsBF();
				// after onCreatePost finishes static aspect-ratio framing (e.g. 4:3 centered strums)
				// refresh canonical positions ONCE before onSongStart (songPosition < 0)
				if (!_onlineCanonicalCapturedPost)
				{
					if (Conductor.songPosition >= 0)
					{
						// Song already started: keep the clean generateStaticArrows() canonical positions.
						_onlineCanonicalCapturedPost = true;
					}
					else if (Conductor.songPosition >= -250)
					{
						var allCleanFlatRow = !isFairPlaySideSplit(opponentStrums, !localIsBf) && !isFairPlaySideSplit(playerStrums, localIsBf);
						var oppMinY:Float = Math.POSITIVE_INFINITY;
						var oppMaxY:Float = Math.NEGATIVE_INFINITY;
						var plrMinY:Float = Math.POSITIVE_INFINITY;
						var plrMaxY:Float = Math.NEGATIVE_INFINITY;
						if (allCleanFlatRow)
						{
							var oppMinX:Float = Math.POSITIVE_INFINITY;
							var oppMaxX:Float = Math.NEGATIVE_INFINITY;
							var oppCanMinX:Float = Math.POSITIVE_INFINITY;
							var oppCanMaxX:Float = Math.NEGATIVE_INFINITY;
							var plrMinX:Float = Math.POSITIVE_INFINITY;
							var plrMaxX:Float = Math.NEGATIVE_INFINITY;
							var plrCanMinX:Float = Math.POSITIVE_INFINITY;
							var plrCanMaxX:Float = Math.NEGATIVE_INFINITY;
							for (strum => cfg in onlineCanonicalStrums)
							{
								if (strum == null || !strum.exists || cfg.alpha < 0.2) continue;
								var vw = Math.max(24, strum.width);
								var vh = Math.max(24, strum.height);
								var minAlphaOk:Float = cfg.isLocal ? 0.50 : 0.15;
								var stCam:FlxCamera = (strum.cameras != null && strum.cameras.length > 0) ? strum.cameras[0] : camHUD;
								var offHudCam:Bool = (stCam != null && stCam != camHUD && stCam != camFairNotes);
								if (!strum.visible || strum.alpha < minAlphaOk
									|| Math.abs(strum.alpha - cfg.alpha) > 0.15
									|| offHudCam
									|| strum.scrollFactor.x != 0 || strum.scrollFactor.y != 0
									|| Math.abs(Math.abs(strum.scale.x) - cfg.scaleX) > 0.08
									|| Math.abs(Math.abs(strum.scale.y) - cfg.scaleY) > 0.08
									|| strum.x < (minValidX - 8) || (strum.x + vw) > (maxValidX + 8)
									|| strum.y < -8 || (strum.y + vh) > (FlxG.height + 8)
									|| Math.abs(strum.angle) > 0.5
									|| Math.abs(strum.direction - cfg.direction) > 0.5)
								{
									allCleanFlatRow = false;
									break;
								}
								var isPlr:Bool = localIsBf ? cfg.isLocal : !cfg.isLocal;
								if (isPlr)
								{
									if (strum.y < plrMinY) plrMinY = strum.y;
									if (strum.y > plrMaxY) plrMaxY = strum.y;
									if (strum.x < plrMinX) plrMinX = strum.x;
									if (strum.x > plrMaxX) plrMaxX = strum.x;
									if (cfg.x < plrCanMinX) plrCanMinX = cfg.x;
									if (cfg.x > plrCanMaxX) plrCanMaxX = cfg.x;
								}
								else
								{
									if (strum.y < oppMinY) oppMinY = strum.y;
									if (strum.y > oppMaxY) oppMaxY = strum.y;
									if (strum.x < oppMinX) oppMinX = strum.x;
									if (strum.x > oppMaxX) oppMaxX = strum.x;
									if (cfg.x < oppCanMinX) oppCanMinX = cfg.x;
									if (cfg.x > oppCanMaxX) oppCanMaxX = cfg.x;
								}
							}
							if (allCleanFlatRow)
							{
								if (oppMinX <= oppMaxX && (oppMaxX - oppMinX) > Math.max(220.0, oppCanMaxX - oppCanMinX) + 120.0)
									allCleanFlatRow = false;
								if (plrMinX <= plrMaxX && (plrMaxX - plrMinX) > Math.max(220.0, plrCanMaxX - plrCanMinX) + 120.0)
									allCleanFlatRow = false;
							}
						}
						if (allCleanFlatRow)
						{
							if (oppMinY <= oppMaxY && (oppMaxY - oppMinY) > 2.0) allCleanFlatRow = false;
							if (plrMinY <= plrMaxY && (plrMaxY - plrMinY) > 2.0) allCleanFlatRow = false;
						}
						if (allCleanFlatRow)
						{
							for (strum => cfg in onlineCanonicalStrums)
							{
								if (strum == null || !strum.exists || cfg.alpha < 0.2) continue;
								cfg.x = strum.x;
								cfg.y = strum.y;
								cfg.scaleX = Math.max(0.25, Math.abs(strum.scale.x));
								cfg.scaleY = Math.max(0.25, Math.abs(strum.scale.y));
								cfg.downScroll = strum.downScroll;
							}
						}
						_onlineCanonicalCapturedPost = true;
					}
				}

				// never trigger fair lock during countdown or before songPosition >= 0
				// many mods intentionally hide or slide strums in from off-screen until the countdown finishes.
				// However, if camHUD is hidden or camOther is blacked out while the local player already has
				// notes arriving near t=0 (e.g. ruckus.lua), temporarily elevate notes onto camFairNotes so they stay readable.
				if (Conductor.songPosition < 0)
				{
					isStoryMode = false;
					_onlineModchartBadTimer = 0;
					var localNoteAtStart = false;
					if (Conductor.songPosition >= -1500.0 && !custom3dActive)
					{
						var needLocalBf:Bool = onlinePlaysAsBF();
						if (notes != null)
						{
							for (n in notes.members)
							{
								if (n == null || !n.exists || !n.alive || n.ignoreNote || n.hitCausesMiss) continue;
								if (n.mustPress == needLocalBf && (n.strumTime - Conductor.songPosition) <= 1500.0)
								{
									localNoteAtStart = true;
									break;
								}
							}
						}
						if (!localNoteAtStart && unspawnNotes != null)
						{
							var startLookAhead:Float = Conductor.songPosition + 1500.0;
							for (un in unspawnNotes)
							{
								if (un == null) continue;
								if (un.strumTime > startLookAhead) break;
								if (un.ignoreNote || un.hitCausesMiss) continue;
								if (un.mustPress == needLocalBf)
								{
									localNoteAtStart = true;
									break;
								}
							}
						}
					}
					var preVideoCam:FlxCamera = getHighestCoveringVideoCamera(camHUD);
					var preVideoNear:Bool = (preVideoCam != null) && !custom3dActive && hasLocalNoteNearStart(2600.0);
					var preBlackout:Bool = (camHUD != null && (!camHUD.visible || camHUD.alpha < 0.15)) || isFairPlayCamBlackedOut(camOther);
					var preElevateCam:FlxCamera = preVideoNear ? preVideoCam : ((localNoteAtStart && preBlackout) ? camOther : null);
					if (preElevateCam != null)
					{
						restoreLockedNoteCameras(preElevateCam);
						_onlineFairTempElevate = true;
					}
					else if (_onlineFairTempElevate)
					{
						restoreUnlockedNoteCamerasToHud();
						_onlineFairTempElevate = false;
					}
					return;
				}
				isStoryMode = false;

				var oppHasNotesSoon = false;
				var plrHasNotesSoon = false;
				var oppHasLiveNote = false;
				var plrHasLiveNote = false;
				var oppHasVisibleNotes = false;
				var plrHasVisibleNotes = false;
				var oppHasHiddenLiveNote = false;
				var plrHasHiddenLiveNote = false;
				var sideLookAheadMs = 2600.0;
				var liveLookAheadMs = 1350.0;
				if (notes != null)
				{
					for (n in notes.members)
					{
						if (n == null || !n.exists || !n.alive || n.ignoreNote || n.hitCausesMiss) continue;
						var dtMs:Float = n.strumTime - Conductor.songPosition;
						var noteVis = (!n.isSustainNote && n.visible && n.alpha >= 0.15
							&& (n.x + n.width >= minValidX - 40) && (n.x <= maxValidX + 40));
						var noteHiddenLive = (!n.isSustainNote && (!isVSliceMobile() || isLocalNote(n)) && dtMs <= 650.0 && dtMs >= -120.0 && (!n.visible || n.alpha < 0.08));
						if (n.mustPress)
						{
							if (dtMs <= sideLookAheadMs) plrHasNotesSoon = true;
							if (dtMs <= liveLookAheadMs) plrHasLiveNote = true;
							if (noteVis) plrHasVisibleNotes = true;
							if (noteHiddenLive) plrHasHiddenLiveNote = true;
						}
						else
						{
							if (dtMs <= sideLookAheadMs) oppHasNotesSoon = true;
							if (dtMs <= liveLookAheadMs) oppHasLiveNote = true;
							if (noteVis) oppHasVisibleNotes = true;
							if (noteHiddenLive) oppHasHiddenLiveNote = true;
						}
					}
				}
				if ((!oppHasNotesSoon || !plrHasNotesSoon || !oppHasLiveNote || !plrHasLiveNote) && unspawnNotes != null)
				{
					var lookAheadMs:Float = Conductor.songPosition + sideLookAheadMs;
					for (un in unspawnNotes)
					{
						if (un == null) continue;
						if (un.strumTime > lookAheadMs) break;
						if (un.ignoreNote || un.hitCausesMiss) continue;
						var isLive = (un.strumTime - Conductor.songPosition) <= liveLookAheadMs;
						if (un.mustPress)
						{
							plrHasNotesSoon = true;
							if (isLive) plrHasLiveNote = true;
						}
						else
						{
							oppHasNotesSoon = true;
							if (isLive) oppHasLiveNote = true;
						}
						if (oppHasNotesSoon && plrHasNotesSoon && oppHasLiveNote && plrHasLiveNote) break;
					}
				}

				// never trigger fair lock during arrowless black-screen intros or breaks where neither side has notes approaching
				if (!oppHasNotesSoon && !plrHasNotesSoon)
				{
					_onlineModchartBadTimer = 0;
					if (_onlineFairTempElevate)
					{
						restoreUnlockedNoteCamerasToHud();
						_onlineFairTempElevate = false;
					}
					return;
				}

				var anyUnplayable = false;
				var anyExtremeOffscreen = false;
				var anySevereLocalHidden = false;
				var localSabotagedImmediate = false;

				// if a custom 3D FlxStrip renderer is actively rendering arrows on camHUD
				// 2D receptors/notes are intentionally hidden - never false-trigger fair lock on 3D modcharts
				if (custom3dActive)
				{
					_onlineModchartBadTimer = 0;
					return;
				}

				// evaluate each side only when it is actually supposed to be active (has notes approaching/live)
				// this prevents false positives during black-screen intros AND while one player sings before the opponent's turn
				var checkOppSide = (onlineForcedSingleSide != 1);
				var checkPlrSide = (onlineForcedSingleSide != -1);
				var checkOppActive = checkOppSide && oppHasNotesSoon;
				var checkPlrActive = checkPlrSide && plrHasNotesSoon;

				var otherBlackoutNow:Bool = isFairPlayCamBlackedOut(camOther);
				var coverVideoCam:FlxCamera = getHighestCoveringVideoCamera(camHUD);
				var videoElevateNow:Bool = (coverVideoCam != null) && (checkOppActive || checkPlrActive);
				var oppSplit:Bool = isFairPlaySideSplit(opponentStrums, checkOppActive);
				var plrSplit:Bool = isFairPlaySideSplit(playerStrums, checkPlrActive);
				if (oppSplit || plrSplit)
				{
					anyUnplayable = true;
					anyExtremeOffscreen = true;
					if ((oppSplit && !localIsBf) || (plrSplit && localIsBf))
					{
						anySevereLocalHidden = true;
						if ((oppSplit && !localIsBf && oppHasLiveNote) || (plrSplit && localIsBf && plrHasLiveNote))
							localSabotagedImmediate = true;
					}
				}

				if (isFairPlaySideCollapsed(opponentStrums, checkOppActive, minValidX, maxValidX)
					|| isFairPlaySideCollapsed(playerStrums, checkPlrActive, minValidX, maxValidX))
				{
					anyUnplayable = true;
					anySevereLocalHidden = true;
				}

				var midOn:Bool = isEffectiveMiddleScroll();
				for (strum => cfg in onlineCanonicalStrums)
				{
					if (strum == null || !strum.exists || cfg.alpha < 0.2) continue;

					var isPlrStrum:Bool = localIsBf ? cfg.isLocal : !cfg.isLocal;
					// skip unused side in duet Right/Left and skip any side whose notes haven't arrived yet
					if (isPlrStrum ? !checkPlrActive : !checkOppActive) continue;
					var sideHasLiveNote:Bool = isPlrStrum ? plrHasLiveNote : oppHasLiveNote;

					var visW = Math.max(24, strum.width);
					var visH = Math.max(24, strum.height);
					// Tighter horizontal edge tolerance for local player's own lanes so singleplayer scripts that shove
					// opponentStrums partly off the left/right edges are caught once their turn begins.
					var xMargin:Float = 110.0;
					var outX = (strum.x + visW < minValidX - xMargin) || (strum.x > maxValidX + xMargin);
					var outY = (strum.y + visH < -140) || (strum.y > FlxG.height + 140);
					var localOffscreenFar = false;
					if (cfg.isLocal)
					{
						var localOutX = (strum.x < minValidX - 24.0 && strum.x < cfg.x - 40.0)
							|| (strum.x + visW > maxValidX + 24.0 && strum.x > cfg.x + 40.0);
						var localOutY = (strum.y < -24.0 && strum.y < cfg.y - 40.0)
							|| (strum.y + visH > FlxG.height + 24.0 && strum.y > cfg.y + 40.0);
						localOffscreenFar = (strum.x + visW * 0.5 < minValidX - 10.0 && strum.x < cfg.x - 40.0)
							|| (strum.x + visW * 0.5 > maxValidX + 10.0 && strum.x > cfg.x + 40.0)
							|| (strum.y + visH * 0.5 < -10.0 && strum.y < cfg.y - 40.0)
							|| (strum.y + visH * 0.5 > FlxG.height + 10.0 && strum.y > cfg.y + 40.0);
						if (localOutX) outX = true;
						if (localOutY) outY = true;
					}
					var minAlphaVis:Float = cfg.isLocal ? (midOn ? 0.25 : 0.12) : 0.06;
					var strumInvisible = (!strum.visible || strum.alpha < minAlphaVis || Math.abs(strum.scale.x) < 0.10 || Math.abs(strum.scale.y) < 0.10);
					// stealth receptors where falling notes remain clearly visible are still fair
					var sideNotesVisible:Bool = isPlrStrum ? plrHasVisibleNotes : oppHasVisibleNotes;
					var hidden = strumInvisible && (!sideNotesVisible || (cfg.isLocal && (!onlinePlaysAsBF() || midOn) && strum.alpha <= 0.05));

					// Allow custom note cameras, direction curves, angles & camera spins (e.g. Voiid Chronicles / Detected);
					// only flag the active camera if it is truly hidden, blacked out, thrown far off-screen, or zoomed far away from HUD scale
					var activeCam:FlxCamera = (strum.cameras != null && strum.cameras.length > 0 && strum.cameras[0] != null) ? strum.cameras[0] : camHUD;
					var camTargetX:Float = (activeCam == camHUD) ? hudTargetX : 0.0;
					var camZoomedOffHud:Bool = (activeCam != null && activeCam != camHUD && activeCam != camFairNotes && Math.abs(activeCam.zoom - 1.0) > 0.35);
					var camHiddenNow:Bool = (activeCam != null && activeCam != camFairNotes) && isFairPlayCamBlackedOut(activeCam);
					var coverBlackoutNow:Bool = (activeCam != camFairNotes && otherBlackoutNow);
					var camUnplayable:Bool = (activeCam != null) && (((camHiddenNow || coverBlackoutNow) && sideHasLiveNote)
						|| Math.abs(activeCam.x - camTargetX) > hudW * 0.90
						|| Math.abs(activeCam.y) > FlxG.height * 0.90
						|| camZoomedOffHud);

					var notesDirectlyHidden:Bool = (isPlrStrum ? plrHasHiddenLiveNote : oppHasHiddenLiveNote);
					if (outX || outY)
						anyExtremeOffscreen = true;
					if (cfg.isLocal && (hidden || outX || outY || camUnplayable || notesDirectlyHidden))
						anySevereLocalHidden = true;
					if (camZoomedOffHud)
						anySevereLocalHidden = true;
					if (cfg.isLocal && sideHasLiveNote && ((outX && hidden) || localOffscreenFar || (coverBlackoutNow || camHiddenNow)))
						localSabotagedImmediate = true;
					if (outX || outY || hidden || camUnplayable || notesDirectlyHidden)
					{
						anyUnplayable = true;
						if (anySevereLocalHidden && localSabotagedImmediate) break;
					}
				}

				if (localSabotagedImmediate)
				{
					// immediate fair play lock when a singleplayer script splits/throws our playable lanes to edges
					triggerOnlineFairPlayLock();
				}
				else if (anyUnplayable)
				{
					_onlineModchartBadTimer += elapsed;
					// Fast lock (0.20s) when local player's own lanes are hidden/offscreen/collapsed/split while notes approach
					// so players still have reading margin; 0.50s for remote split; 2.0s for minor remote issues.
					var lockThresh:Float = anySevereLocalHidden ? 0.20 : ((oppSplit || plrSplit) ? 0.50 : 2.0);
					if (_onlineModchartBadTimer >= lockThresh)
						triggerOnlineFairPlayLock();
				}
				else
				{
					if (_onlineModchartBadTimer > 0)
						_onlineModchartBadTimer = Math.max(0, _onlineModchartBadTimer - elapsed * (anyExtremeOffscreen ? 0.5 : 1.0));
					// Keep remote dimmed middlescroll strums from overlapping center if a script moved them wildly
					if (midOn && !onlinePlaysAsBF() && onlineForcedSingleSide == 0)
					{
						for (strum => cfg in onlineCanonicalStrums)
						{
							if (strum == null || !strum.exists || cfg.isLocal || cfg.alpha > 0.45) continue;
							if (strum.alpha > 0.5)
							{
								FlxTween.cancelTweensOf(strum);
								strum.alpha = cfg.alpha;
							}
							if (Math.abs(strum.x - cfg.x) > 120.0)
							{
								FlxTween.cancelTweensOf(strum);
								strum.x = cfg.x;
							}
						}
					}
				}
				if (!_onlineStrumsLocked)
				{
					if (videoElevateNow)
					{
						restoreLockedNoteCameras(coverVideoCam);
						_onlineFairTempElevate = true;
					}
					else if (_onlineFairTempElevate && !otherBlackoutNow && (camHUD == null || (camHUD.visible && camHUD.alpha >= 0.15)))
					{
						restoreUnlockedNoteCamerasToHud();
						_onlineFairTempElevate = false;
					}
					return;
				}
			}
		}

		// Hard-lock + fast smooth backOut glide (0.28s) so player has margin to read and hit incoming notes
		_onlineLockAnimT = Math.min(1.0, _onlineLockAnimT + elapsed / 0.28);
		var ease:Float = FlxEase.backOut(_onlineLockAnimT);
		var alphaEase:Float = FlxEase.quadOut(_onlineLockAnimT);
		var popScale:Float = (_onlineLockAnimT < 1.0) ? (1.0 + 0.08 * Math.sin(_onlineLockAnimT * Math.PI)) : 1.0;

		for (strum => cfg in onlineCanonicalStrums)
		{
			if (strum == null || !strum.exists) continue;
			if (elapsed > 0) FlxTween.cancelTweensOf(strum);
			var st = _onlineLockStarts.get(strum);
			if (_onlineLockAnimT < 1.0 && st != null)
			{
				strum.x = st.x + (cfg.x - st.x) * ease;
				strum.y = st.y + (cfg.y - st.y) * ease;
				strum.angle = st.angle * (1.0 - ease);
				strum.alpha = st.alpha + (cfg.alpha - st.alpha) * alphaEase;
				var sx = (st.scaleX + (cfg.scaleX - st.scaleX) * ease) * popScale;
				var sy = (st.scaleY + (cfg.scaleY - st.scaleY) * ease) * popScale;
				strum.scale.set(sx, sy);
			}
			else
			{
				strum.x = cfg.x;
				strum.y = cfg.y;
				strum.angle = 0;
				strum.alpha = cfg.alpha;
				if (Math.abs(strum.scale.x - cfg.scaleX) > 0.001 || Math.abs(strum.scale.y - cfg.scaleY) > 0.001 || Math.abs(strum.width - cfg.w) > 0.5 || Math.abs(strum.height - cfg.h) > 0.5)
				{
					strum.scale.set(cfg.scaleX, cfg.scaleY);
					// restore canonical static hitbox dimensions directly
					strum.width = cfg.w;
					strum.height = cfg.h;
					strum.centerOffsets();
					strum.centerOrigin();
				}
			}
			strum.visible = cfg.alpha > 0.01;
			strum.downScroll = cfg.downScroll;
			strum.direction = cfg.direction;
			if (strum.scrollFactor.x != 0 || strum.scrollFactor.y != 0)
				strum.scrollFactor.set(0, 0);
			strum.vsliceBaseX = cfg.x;
			strum.vsliceBaseY = cfg.y;
		}

		if (camHUD != null)
		{
			camHUD.visible = true;
			if (_onlineLockAnimT < 1.0)
			{
				camHUD.alpha = _onlineHudStartAlpha + (1.0 - _onlineHudStartAlpha) * alphaEase;
				camHUD.angle = _onlineHudStartAngle * (1.0 - ease);
				camHUD.x = _onlineHudStartX + (hudTargetX - _onlineHudStartX) * ease;
				camHUD.y = _onlineHudStartY * (1.0 - ease);
			}
			else
			{
				if (!camHUD.visible || Math.abs(camHUD.alpha - 1.0) > 0.05)
					FlxTween.cancelTweensOf(camHUD);
				camHUD.alpha = 1.0;
				camHUD.angle = 0;
				camHUD.x = hudTargetX;
				camHUD.y = 0;
				var zoomTol:Float = online.OnlineManager.isModchartsDisabled() ? 0.01 : 0.20;
				if (Math.abs(camHUD.zoom - 1.0) > zoomTol)
					camHUD.zoom = 1.0;
			}
		}

		// When host explicitly disables modcharts, prevent scripts from zeroing scroll speed or hiding notes
		var mcDisabled:Bool = online.OnlineManager.isModchartsDisabled();
		if (mcDisabled && SONG != null && SONG.speed >= 0.5 && songSpeed < 0.5)
			songSpeed = SONG.speed;

		if (!syncNotes) return;

		var lockedVidCam:FlxCamera = online.OnlineManager.isFairPlayLockEnabled() ? getHighestCoveringVideoCamera(camHUD) : null;
		restoreLockedNoteCameras(lockedVidCam);

		if (notes != null)
		{
			var lockedCam:FlxCamera = getLockedNoteCamera();
			var fakeCrochet:Float = (SONG != null && SONG.bpm > 0) ? ((60 / SONG.bpm) * 1000) : 500;
			for (daNote in notes.members)
			{
				if (daNote == null || !daNote.exists || !daNote.alive) continue;
				if (isVSliceMobile() && !isLocalNote(daNote)) continue;
				if (lockedCam != null && (daNote.cameras == null || daNote.cameras.length != 1 || daNote.cameras[0] != lockedCam))
					daNote.cameras = [lockedCam];
				if (daNote.scrollFactor.x != 0 || daNote.scrollFactor.y != 0)
					daNote.scrollFactor.set(0, 0);
				daNote.copyX = true;
				daNote.copyY = true;
				daNote.copyAlpha = true;
				daNote.copyAngle = true;
				var stGrp = daNote.mustPress ? playerStrums : opponentStrums;
				var st:StrumNote = (stGrp != null && daNote.noteData >= 0 && daNote.noteData < stGrp.members.length) ? stGrp.members[daNote.noteData] : null;
				if (!daNote.isSustainNote)
				{
					daNote.angle = 0;
				}
				else if (st != null && (Math.abs(daNote.angle) > 1.0 || daNote.flipY != st.downScroll))
				{
					daNote.angle = 0;
					daNote.flipY = st.downScroll;
					daNote.offset.set(0, 0);
					daNote.centerOffsets();
				}
				if (!Math.isNaN(daNote.vsliceBaseScaleX) && daNote.vsliceBaseScaleX > 0.05)
				{
					var wantScX:Float = daNote.vsliceBaseScaleX;
					var wantScY:Float = daNote.isSustainNote ? daNote.scale.y : ((!Math.isNaN(daNote.vsliceBaseScaleY) && daNote.vsliceBaseScaleY > 0.05) ? daNote.vsliceBaseScaleY : wantScX);
					if (Math.abs(Math.abs(daNote.scale.x) - wantScX) > 0.005 || (!daNote.isSustainNote && Math.abs(Math.abs(daNote.scale.y) - wantScY) > 0.005))
					{
						daNote.scale.set(wantScX, wantScY);
						daNote.updateHitbox();
					}
				}
				daNote._vsliceLockedXFrame = -1;
				daNote._vsliceLockedYFrame = -1;
				if (st != null)
				{
					if (startedCountdown)
						daNote.followStrumNote(st, fakeCrochet, getSideSongSpeed(daNote.mustPress) / playbackRate);
					if (!daNote.isSustainNote && daNote.multAlpha < 0.15)
						daNote.multAlpha = 1.0;
					daNote.alpha = st.alpha * daNote.multAlpha;
				}
				if (mcDisabled && !daNote.isSustainNote && daNote.alpha < 0.9)
					daNote.alpha = 1.0;
				if (!daNote.isSustainNote) daNote.visible = true;
				else if (isNoteHiddenByVSliceTrail(daNote)) daNote.visible = false;
			}
		}
	}

	function triggerOnlineFairPlayLock()
	{
		if (_onlineStrumsLocked) return;
		_onlineStrumsLocked = true;
		_onlineFairTempElevate = false;
		_onlineVideoScanTimer = 0.0;
		_onlineCachedVideoCam = null;
		_onlineLockAnimT = 0;
		_onlineLockStarts.clear();

		var hudW:Int = getHudWidth();
		var hudOffX:Float = backend.WidescreenUtil.getHudOffsetX();
		var minClampX:Float = isVSliceMobile() ? (-hudOffX - 140.0) : -140.0;
		var maxClampX:Float = isVSliceMobile() ? (hudW + hudOffX + 140.0) : (hudW + 140.0);
		for (strum => cfg in onlineCanonicalStrums)
		{
			if (strum == null) continue;
			FlxTween.cancelTweensOf(strum);
			// clamp extreme off-screen throws (9999) near the screen edge so strums glide
			var sx = Math.max(minClampX, Math.min(maxClampX, strum.x));
			var sy = Math.max(-140.0, Math.min(FlxG.height + 140.0, strum.y));
			var scX = Math.max(0.25, Math.abs(strum.scale.x));
			var scY = Math.max(0.25, Math.abs(strum.scale.y));
			_onlineLockStarts.set(strum, {
				x: sx,
				y: sy,
				angle: strum.angle,
				scaleX: scX,
				scaleY: scY,
				alpha: strum.visible ? strum.alpha : 0.0
			});
		}

		if (camHUD != null)
		{
			FlxTween.cancelTweensOf(camHUD);
			_onlineHudStartX = Math.max(-220.0, Math.min(FlxG.width + 220.0, camHUD.x));
			_onlineHudStartY = Math.max(-180.0, Math.min(FlxG.height + 180.0, camHUD.y));
			_onlineHudStartAngle = camHUD.angle;
			_onlineHudStartAlpha = camHUD.visible ? camHUD.alpha : 0.0;
		}

		// HyperOS Miuix fair play toast sliding down from top-center (exact frosted blur + shield orb)
		if (_onlineInfoBannerTimer != null) { try _onlineInfoBannerTimer.cancel() catch (_:Dynamic) {} _onlineInfoBannerTimer = null; }
		showMiuixOnlineToast(
			Language.getPhrase('online_fair_toast_title', 'Fair play'),
			Language.getPhrase('online_fair_toast_sub', 'Notes kept on screen'),
			3.2,
			true
		);
	}

	override function openSubState(SubState:FlxSubState)
	{
		if (isOnlineMatch() && !endingSong
			&& (Std.isOfType(SubState, substates.GameOverSubstate)
				|| Std.isOfType(SubState, backend.VSliceModCompat.VSliceScriptedSubState)
				|| Std.isOfType(SubState, backend.VSliceModCompat.VSliceStickerSubState)))
			return;
		stagesFunc(function(stage:BaseStage) stage.openSubState(SubState));
		if (paused && !Std.isOfType(SubState, substates.StickerTransitionSubState))
		{
			if (cne != null)
			{
				if (!cne.paused) cne.onBeforePause();
			}
			else if (FlxG.sound.music != null)
			{
				if (FlxG.sound.music.playing)
				{
					if (_prePauseMusicPosMs < 0)
					{
						_prePauseMusicPosMs = Math.max(FlxG.sound.music.time, Math.max(0.0, Conductor.songPosition - Conductor.offset));
						_prePauseCondPos = Conductor.songPosition;
					}
					if (_prePauseMusicVol < 0 && FlxG.sound.music.volume > 0.01)
						_prePauseMusicVol = FlxG.sound.music.volume;
					FlxG.sound.music.pause();
				}
				if (vocals != null && vocals.playing) vocals.pause();
				if (opponentVocals != null && opponentVocals.playing) opponentVocals.pause();
			}
			FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if(!tmr.finished) tmr.active = false);
			FlxTween.globalManager.forEach(function(twn:FlxTween) if(!twn.finished) twn.active = false);
		}

		if (touchAuxButtons != null)
		{
			touchAuxButtons.visible = false;
			touchAuxButtons.releaseAllInjectedFlxKeys();
		}

		super.openSubState(SubState);
	}

	public var canResync:Bool = true;
	public var pauseCloseCooldown:Float = 0.0;
	var _prePauseMusicPosMs:Float = -1.0;
	var _prePauseCondPos:Float = 0.0;
	var _prePauseMusicVol:Float = -1.0;
	override function closeSubState()
	{
		var wasPauseSubState = Std.isOfType(subState, substates.PauseSubState);
		super.closeSubState();
		if (wasPauseSubState)
			pauseCloseCooldown = 0.2;
		if (touchAuxButtons != null)
			touchAuxButtons.visible = true;
		
		stagesFunc(function(stage:BaseStage) stage.closeSubState());
		if (paused)
		{
			if (cne != null)
			{
				cne.onResume();
				FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if(!tmr.finished) tmr.active = true);
				FlxTween.globalManager.forEach(function(twn:FlxTween) if(!twn.finished) twn.active = true);
				paused = false;
				resetRPC(true);
				return;
			}
			if (FlxG.sound.music != null && !startingSong && canResync)
			{
				resyncVocals();
			}
			if (videoCutscene != null) videoCutscene.resume();
			FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if(!tmr.finished) tmr.active = true);
			FlxTween.globalManager.forEach(function(twn:FlxTween) if(!twn.finished) twn.active = true);

			paused = false;
			callOnScripts('onResume');
			resetRPC(startTimer != null && startTimer.finished);
		}
	}

	override public function onFocus()
	{
		FlxG.autoPause = isOnlineMatch() ? false : ClientPrefs.data.autoPause;
		super.onFocus();
		if (!paused && !endingSong)
		{
			if (cne != null)
			{
				if (!cne.paused && !cne.startingSong && cne.inst != null && !cne.inst.playing)
				{
					try { cne.inst.resume(); } catch (_:Dynamic) {}
					try { cne.resyncVocals(); } catch (_:Dynamic) {}
				}
			}
			else if (!startingSong && FlxG.sound.music != null && !FlxG.sound.music.playing)
			{
				try { FlxG.sound.music.resume(); } catch (_:Dynamic) {}
				if (vocals != null && !vocals.playing) try { vocals.resume(); } catch (_:Dynamic) {}
				if (opponentVocals != null && !opponentVocals.playing) try { opponentVocals.resume(); } catch (_:Dynamic) {}
				try { resyncVocals(); } catch (_:Dynamic) {}
			}
		}
		#if DISCORD_ALLOWED
		if (!paused && health > 0)
		{
			resetRPC(Conductor.songPosition > 0.0);
		}
		#end
	}

	override public function onFocusLost()
	{
		if (isOnlineMatch())
		{
			FlxG.autoPause = false;
			super.onFocusLost();
			return;
		}
		FlxG.autoPause = ClientPrefs.data.autoPause;
		super.onFocusLost();
		#if DISCORD_ALLOWED
		if (!paused && health > 0 && autoUpdateRPC)
		{
			var iconName:String = (cne != null && cne.iconP2 != null) ? cne.iconP2.curCharacter : (iconP2 != null ? iconP2.getCharacter() : 'face');
			DiscordClient.changePresence(detailsPausedText, formatDiscordSongState(SONG.song, storyDifficultyText), iconName);
		}
		#end
	}

	// Updating Discord Rich Presence.
	public var autoUpdateRPC:Bool = true; //performance setting for custom RPC things
	function resetRPC(?showTime:Bool = false)
	{
		#if DISCORD_ALLOWED
		if(!autoUpdateRPC) return;
		var iconName:String = (cne != null && cne.iconP2 != null) ? cne.iconP2.curCharacter : (iconP2 != null ? iconP2.getCharacter() : 'face');
		var songTitle:String = (SONG != null && SONG.song != null) ? SONG.song : '';
		var dText:String = (detailsText != null) ? detailsText : '';
		var dDiff:String = (storyDifficultyText != null) ? storyDifficultyText : '';
		var curPos:Float = (cne != null) ? backend.CNECompact.CneConductor.songPosition : Conductor.songPosition;
		var curLen:Float = (cne != null) ? cne.songLength : songLength;

		if (showTime)
			DiscordClient.changePresence(dText, formatDiscordSongState(songTitle, dDiff), iconName, true, curLen - curPos - ClientPrefs.data.noteOffset);
		else
			DiscordClient.changePresence(dText, formatDiscordSongState(songTitle, dDiff), iconName);
		#end
	}

	function resyncVocals()
	{
		if(finishTimer != null) return;

		trace('resynced vocals at ' + Math.floor(Conductor.songPosition));
		backend.DebugTrace.code('PS:RESYNC_IN', 'cond=' + Math.floor(Conductor.songPosition) + ' mus=' + Math.floor(FlxG.sound.music != null ? FlxG.sound.music.time : -1) + ' vol=' + (FlxG.sound.music != null ? FlxG.sound.music.volume : -1));

		var targetMs = Math.max(0.0, Conductor.songPosition - Conductor.offset);
		if (_prePauseMusicPosMs >= 0 && Math.abs(Conductor.songPosition - _prePauseCondPos) < 1.0 && _prePauseMusicPosMs > targetMs)
			targetMs = _prePauseMusicPosMs;
		if (FlxG.sound.music.time > 10 && (!FlxG.sound.music.playing || Math.abs(FlxG.sound.music.time - targetMs) < 1000))
			targetMs = FlxG.sound.music.time;

		if (_prePauseMusicVol > 0.01 && FlxG.sound.music.volume <= 0.001 && !isOnlineMatch())
			FlxG.sound.music.volume = _prePauseMusicVol;
		_prePauseMusicPosMs = -1.0;
		_prePauseMusicVol = -1.0;

		FlxG.sound.music.play();
		if (!FlxG.sound.music.playing || (targetMs > 500 && FlxG.sound.music.time < 50))
			FlxG.sound.music.play(true, targetMs);
		#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end

		var syncMs:Float = (FlxG.sound.music.playing && (FlxG.sound.music.time >= 50 || targetMs <= 500))
			? FlxG.sound.music.time
			: targetMs;
		Conductor.songPosition = syncMs + Conductor.offset;
		backend.DebugTrace.code('PS:RESYNC_OUT', 'play=' + FlxG.sound.music.playing + ' sync=' + Math.floor(syncMs) + ' mus=' + Math.floor(FlxG.sound.music.time) + ' vol=' + FlxG.sound.music.volume + ' ov=' + (opponentVocals != null ? (opponentVocals.playing + '@' + Math.floor(opponentVocals.time) + '/' + Math.floor(opponentVocals.length) + 'v' + opponentVocals.volume) : 'null'));

		if (_autoABot != null && FlxG.sound.music != null)
		{
			_autoABot.snd = FlxG.sound.music;
			#if funkin.vis
			_autoABot.initAnalyzer();
			#end
		}

		var checkVocals = [vocals, opponentVocals];
		for (voc in checkVocals)
		{
			if (voc == null) continue;
			if (voc.length > 0 && syncMs < voc.length)
			{
				#if FLX_PITCH voc.pitch = playbackRate; #end
				if (!voc.playing || Math.abs(voc.time - syncMs) > 100)
				{
					voc.time = syncMs;
					voc.play();
					if (!voc.playing || (syncMs > 500 && voc.time < 50))
						voc.play(true, syncMs);
				}
			}
			else voc.pause();
		}
		syncKeepPitch();
	}

	public var startTimestamp:Float = 0.0;
	var _vsliceCountdownStopped:Bool = false;
	var _vsliceChartHasFocusEvents:Bool = false;
	public var _vsliceScriptOwnsCameraFollow:Bool = false;

	public function vsliceStopCountdown()
	{
		if (startTimer != null)
		{
			startTimer.cancel();
			startTimer = null;
		}
		_vsliceCountdownStopped = true;
	}

	public function vsliceSkipCountdown()
	{
		vsliceStopCountdown();
		if (startingSong && !endingSong)
		{
			inCutscene = false;
			startedCountdown = true;
			setOnScripts('startedCountdown', true);
			setSongTime(0);
		}
	}

	function dispatchInitialVSliceOnRestart()
	{
		if (!backend.VSliceModCompat.isActive() || hscriptArray == null) return;
		for (script in hscriptArray)
		{
			if (script == null || !script.isVSliceScript) continue;
			try
			{
				var sig:Dynamic = script.get('onRestart');
				if (sig != null && Reflect.isFunction(Reflect.field(sig, 'dispatch')))
					Reflect.callMethod(sig, Reflect.field(sig, 'dispatch'), [[{}]]);
			}
			catch (_:Dynamic) {}
		}
		// if a V-Slice script called camCutscene.fade(BLACK, 0, false, null, true) during initial
		// onRestart, advance camCutscene by a tiny tick so the 0-second fade is solid black on frame 0
		if (camCutscene != null)
		{
			@:privateAccess
			if (camCutscene._fxFadeDuration > 0 && camCutscene._fxFadeDuration <= 0.01 && !camCutscene._fxFadeIn)
				camCutscene.update(0.016);
		}
	}

	public var paused:Bool = false;
	public var canReset:Bool = true;
	var startedCountdown:Bool = false;
	var canPause:Bool = true;
	var freezeCamera:Bool = false;
	var allowDebugKeys:Bool = true;

	function computeProxyFootOffset(skinChar:Character, proxyChar:Character):{ox:Float, oy:Float}
	{
		if (skinChar == null || proxyChar == null) return {ox: 0.0, oy: 0.0};
		#if sys
		try
		{
			var sb = online.OnlineCharPreviewUtil.measureVisualBounds(skinChar);
			var pb = online.OnlineCharPreviewUtil.measureVisualBounds(proxyChar);
			if (sb != null && pb != null && sb.width > 8 && pb.width > 8)
			{
				var skinCenterX = sb.left + sb.width * 0.5;
				var proxyCenterX = pb.left + pb.width * 0.5;
				return {
					ox: proxyCenterX - skinCenterX,
					oy: pb.bottom - sb.bottom
				};
			}
		}
		catch (_:Dynamic) {}
		#end
		return {
			ox: (proxyChar.width - skinChar.width) * 0.5,
			oy: proxyChar.height - skinChar.height
		};
	}

	function syncOnlineProxyMovement(elapsed:Float)
	{
		if (isNotesOnlyMode() || !isOnlineMatch()) return;

		inline function isCarProxy(pr:Character):Bool
		{
			if (pr == null || pr.curCharacter == null) return false;
			var low = pr.curCharacter.toLowerCase();
			return low.indexOf('car') >= 0 || low.indexOf('boat') >= 0 || low.indexOf('tank') >= 0 || low.indexOf('plane') >= 0;
		}

		// Boyfriend side proxy tracking + walk bob
		if (_onlineLockedBfChar != null && boyfriendGroup != null)
		{
			// prevent brief invisibility when a mod hides boyfriendGroup to play a vanilla dodge/fakeout Lua sprite
			if (_onlineBfPosProxy == null && boyfriendGroup.alpha > 0.0 && boyfriendGroup.alpha <= 0.001)
			{
				var dodgeSpr = modchartSprites.get('BFDodge');
				var fakeSpr = modchartSprites.get('bfFakeOut');
				if ((dodgeSpr != null && dodgeSpr.alpha > 0.05) || (fakeSpr != null && fakeSpr.alpha > 0.05))
				{
					boyfriendGroup.alpha = 1.0;
					_onlineLockedBfChar.visible = true;
					if (_onlineLockedBfChar.alpha < 0.05) _onlineLockedBfChar.alpha = 1.0;
					if (dodgeSpr != null && dodgeSpr.alpha > 0.05)
					{
						dodgeSpr.visible = false;
						if (!_onlineBfDodgeTriggered)
						{
							_onlineBfDodgeTriggered = true;
							if (_onlineLockedBfChar.hasAnimation('dodge'))
							{
								_onlineLockedBfChar.playAnim('dodge', true);
								_onlineLockedBfChar.specialAnim = true;
							}
						}
					}
					if (fakeSpr != null && fakeSpr.alpha > 0.05)
						fakeSpr.visible = false;
				}
			}

			if (_onlineBfPosProxy != null && (!_onlineBfPosProxy.exists || _onlineBfPosProxy.alpha <= 0.001))
			{
				_onlineBfProxyStack.remove(_onlineBfPosProxy);
				_onlineBfPosProxy = null;
				// pop back to the previous live proxy in the stack (e.g. carBF -> bfOtherSide on car explodes)
				while (_onlineBfProxyStack.length > 0)
				{
					var cand = _onlineBfProxyStack[_onlineBfProxyStack.length - 1];
					if (cand != null && cand.exists && cand.alpha > 0.001)
					{
						_onlineBfPosProxy = cand;
						var fOffPrev = computeProxyFootOffset(_onlineLockedBfChar, cand);
						_onlineBfProxyOffX = fOffPrev.ox;
						_onlineBfProxyOffY = fOffPrev.oy;
						break;
					}
					_onlineBfProxyStack.pop();
				}
				if (_onlineBfPosProxy == null)
				{
					if (_onlineBfSavedLocalOffValid)
					{
						var targetX:Float = boyfriendGroup.x + _onlineBfSavedLocalOffX;
						var targetY:Float = boyfriendGroup.y + _onlineBfSavedLocalOffY;
						// never teleport backwards to stage start if boyfriendGroup hasn't been moved to the bridge yet
						if (Math.abs(targetX - _onlineLockedBfChar.x) <= 750.0)
						{
							_onlineLockedBfChar.setPosition(targetX, targetY);
							_onlineBfSavedLocalOffValid = false;
							_onlineBfAwaitingGroupSnap = false;
						}
						else
						{
							_onlineBfAwaitingGroupSnap = true;
							_onlineBfLastGroupX = boyfriendGroup.x;
						}
					}
					if (_onlineBfSavedOrder >= 0 && members.contains(boyfriendGroup))
					{
						remove(boyfriendGroup, true);
						insert(Std.int(Math.max(0, Math.min(members.length, _onlineBfSavedOrder))), boyfriendGroup);
						_onlineBfSavedOrder = -1;
					}
					_onlineBfWalkBobY = 0.0;
				}
			}
			else if (_onlineBfPosProxy == null && _onlineBfAwaitingGroupSnap && _onlineBfSavedLocalOffValid)
			{
				// once the mod finishes its transition and moves boyfriendGroup to the bridge, snap to it
				if (!Math.isNaN(_onlineBfLastGroupX) && Math.abs(boyfriendGroup.x - _onlineBfLastGroupX) > 200.0)
				{
					_onlineLockedBfChar.setPosition(boyfriendGroup.x + _onlineBfSavedLocalOffX, boyfriendGroup.y + _onlineBfSavedLocalOffY);
					_onlineBfSavedLocalOffValid = false;
					_onlineBfAwaitingGroupSnap = false;
				}
			}

			var bfMovingInCar = false;
			if (_onlineBfPosProxy != null)
			{
				bfMovingInCar = isCarProxy(_onlineBfPosProxy);
				_onlineBfPosProxy.visible = false;
				_onlineLockedBfChar.visible = true;
				_onlineLockedBfChar.active = true;
				if (_onlineLockedBfChar.alpha < 0.05) _onlineLockedBfChar.alpha = 1.0;
				boyfriendGroup.visible = true;
				if (boyfriendGroup.alpha < 0.05) boyfriendGroup.alpha = 1.0;

				var pIdx:Int = members.indexOf(_onlineBfPosProxy);
				var gIdx:Int = members.indexOf(boyfriendGroup);
				if (pIdx >= 0 && gIdx >= 0 && gIdx < pIdx)
				{
					if (_onlineBfSavedOrder < 0) _onlineBfSavedOrder = gIdx;
					remove(boyfriendGroup, true);
					var insIdx:Int = members.indexOf(_onlineBfPosProxy);
					insert(insIdx >= 0 ? insIdx + 1 : members.length, boyfriendGroup);
				}

				_onlineLockedBfChar.x = _onlineBfPosProxy.x + _onlineBfProxyOffX;
				_onlineLockedBfChar.y = _onlineBfPosProxy.y + _onlineBfProxyOffY;
				if (_onlineLockedBfChar.vslicePositioned)
					_onlineLockedBfChar.originalPosition.set(_onlineLockedBfChar.x, _onlineLockedBfChar.y);
			}
			else if (_onlineBfWalkBobY > 0.01)
			{
				_onlineLockedBfChar.y += _onlineBfWalkBobY;
			}

			// Gentle procedural walk-bob bounce when a scrolling/walking mod moves BF horizontally on foot
			var curBfX:Float = _onlineLockedBfChar.x;
			if (!Math.isNaN(_onlineBfWalkLastX) && elapsed > 0.0005)
			{
				var vx = Math.abs(curBfX - _onlineBfWalkLastX) / elapsed;
				if (!bfMovingInCar && vx > 42.0 && vx < 950.0)
				{
					_onlineBfWalkPhase += elapsed * 11.5;
					var targetBob = Math.abs(Math.sin(_onlineBfWalkPhase)) * 12.0;
					_onlineBfWalkBobY += (targetBob - _onlineBfWalkBobY) * Math.min(1.0, elapsed * 18.0);
				}
				else
				{
					_onlineBfWalkBobY *= Math.max(0.0, 1.0 - elapsed * 14.0);
					if (_onlineBfWalkBobY < 0.25) { _onlineBfWalkBobY = 0.0; _onlineBfWalkPhase = 0.0; }
				}
			}
			_onlineBfWalkLastX = curBfX;
			if (_onlineBfWalkBobY > 0.01)
				_onlineLockedBfChar.y -= _onlineBfWalkBobY;
		}

		// Dad side proxy tracking + walk bob
		if (_onlineLockedDadChar != null && dadGroup != null)
		{
			if (_onlineDadPosProxy != null && (!_onlineDadPosProxy.exists || _onlineDadPosProxy.alpha <= 0.001))
			{
				_onlineDadProxyStack.remove(_onlineDadPosProxy);
				_onlineDadPosProxy = null;
				while (_onlineDadProxyStack.length > 0)
				{
					var cand = _onlineDadProxyStack[_onlineDadProxyStack.length - 1];
					if (cand != null && cand.exists && cand.alpha > 0.001)
					{
						_onlineDadPosProxy = cand;
						var fOffPrev = computeProxyFootOffset(_onlineLockedDadChar, cand);
						_onlineDadProxyOffX = fOffPrev.ox;
						_onlineDadProxyOffY = fOffPrev.oy;
						break;
					}
					_onlineDadProxyStack.pop();
				}
				if (_onlineDadPosProxy == null)
				{
					if (_onlineDadSavedLocalOffValid)
					{
						var targetX:Float = dadGroup.x + _onlineDadSavedLocalOffX;
						var targetY:Float = dadGroup.y + _onlineDadSavedLocalOffY;
						// never snap dad backwards to an outdated group position after a car/bridge transition
						if (Math.abs(targetX - _onlineLockedDadChar.x) <= 750.0)
						{
							_onlineLockedDadChar.setPosition(targetX, targetY);
							_onlineDadSavedLocalOffValid = false;
							_onlineDadAwaitingGroupSnap = false;
						}
						else
						{
							_onlineDadAwaitingGroupSnap = true;
							_onlineDadLastGroupX = dadGroup.x;
						}
					}
					if (_onlineDadSavedOrder >= 0 && members.contains(dadGroup))
					{
						remove(dadGroup, true);
						insert(Std.int(Math.max(0, Math.min(members.length, _onlineDadSavedOrder))), dadGroup);
						_onlineDadSavedOrder = -1;
					}
					_onlineDadWalkBobY = 0.0;
				}
			}
			else if (_onlineDadPosProxy == null && _onlineDadAwaitingGroupSnap && _onlineDadSavedLocalOffValid)
			{
				if (!Math.isNaN(_onlineDadLastGroupX) && Math.abs(dadGroup.x - _onlineDadLastGroupX) > 200.0)
				{
					_onlineLockedDadChar.setPosition(dadGroup.x + _onlineDadSavedLocalOffX, dadGroup.y + _onlineDadSavedLocalOffY);
					_onlineDadSavedLocalOffValid = false;
					_onlineDadAwaitingGroupSnap = false;
				}
			}

			var dadMovingInCar = false;
			if (_onlineDadPosProxy != null)
			{
				dadMovingInCar = isCarProxy(_onlineDadPosProxy);
				_onlineDadPosProxy.visible = false;
				_onlineLockedDadChar.visible = true;
				_onlineLockedDadChar.active = true;
				if (_onlineLockedDadChar.alpha < 0.05) _onlineLockedDadChar.alpha = 1.0;
				dadGroup.visible = true;
				if (dadGroup.alpha < 0.05) dadGroup.alpha = 1.0;

				var pIdx:Int = members.indexOf(_onlineDadPosProxy);
				var gIdx:Int = members.indexOf(dadGroup);
				if (pIdx >= 0 && gIdx >= 0 && gIdx < pIdx)
				{
					if (_onlineDadSavedOrder < 0) _onlineDadSavedOrder = gIdx;
					remove(dadGroup, true);
					var insIdx:Int = members.indexOf(_onlineDadPosProxy);
					insert(insIdx >= 0 ? insIdx + 1 : members.length, dadGroup);
				}

				_onlineLockedDadChar.x = _onlineDadPosProxy.x + _onlineDadProxyOffX;
				_onlineLockedDadChar.y = _onlineDadPosProxy.y + _onlineDadProxyOffY;
				if (_onlineLockedDadChar.vslicePositioned)
					_onlineLockedDadChar.originalPosition.set(_onlineLockedDadChar.x, _onlineLockedDadChar.y);
			}
			else if (_onlineDadWalkBobY > 0.01)
			{
				_onlineLockedDadChar.y += _onlineDadWalkBobY;
			}

			// gentle procedural walk-bob bounce when alien.lua or similar walking scripts slide dadGroup horizontally on foot
			var curDadX:Float = _onlineLockedDadChar.x;
			if (!Math.isNaN(_onlineDadWalkLastX) && elapsed > 0.0005)
			{
				var vx = Math.abs(curDadX - _onlineDadWalkLastX) / elapsed;
				if (!dadMovingInCar && vx > 42.0 && vx < 950.0)
				{
					_onlineDadWalkPhase += elapsed * 11.5;
					var targetBob = Math.abs(Math.sin(_onlineDadWalkPhase)) * 12.0;
					_onlineDadWalkBobY += (targetBob - _onlineDadWalkBobY) * Math.min(1.0, elapsed * 18.0);
				}
				else
				{
					_onlineDadWalkBobY *= Math.max(0.0, 1.0 - elapsed * 14.0);
					if (_onlineDadWalkBobY < 0.25) { _onlineDadWalkBobY = 0.0; _onlineDadWalkPhase = 0.0; }
				}
			}
			_onlineDadWalkLastX = curDadX;
			if (_onlineDadWalkBobY > 0.01)
				_onlineLockedDadChar.y -= _onlineDadWalkBobY;
		}
	}

	inline function enforceOnlineLockedSkins()
	{
		if (_onlineLockedBfChar != null)
		{
			if (boyfriend != _onlineLockedBfChar)
			{
				if (boyfriend != null)
				{
					if (boyfriend.curCharacter != null && boyfriend.curCharacter.length > 0)
						_onlineLockedBfChar.onlineVirtualCharacter = boyfriend.curCharacter;
					if (_onlineBfPosProxy != boyfriend)
					{
						if (!_onlineBfSavedLocalOffValid && boyfriendGroup != null)
						{
							_onlineBfSavedLocalOffX = _onlineLockedBfChar.x - boyfriendGroup.x;
							_onlineBfSavedLocalOffY = _onlineLockedBfChar.y - boyfriendGroup.y;
							_onlineBfSavedLocalOffValid = true;
						}
						_onlineBfAwaitingGroupSnap = false;
						_onlineBfProxyStack.remove(boyfriend);
						_onlineBfProxyStack.push(boyfriend);
						_onlineBfPosProxy = boyfriend;
						var fOff = computeProxyFootOffset(_onlineLockedBfChar, boyfriend);
						_onlineBfProxyOffX = fOff.ox;
						_onlineBfProxyOffY = fOff.oy;
					}
					// hide proxy visually while keeping active = true and preserving alpha so walking/car scripts keep driving it
					boyfriend.visible = false;
				}
				boyfriend = _onlineLockedBfChar;
				if (!isNotesOnlyMode())
				{
					boyfriend.visible = true;
					boyfriend.active = true;
					if (boyfriend.alpha < 0.001) boyfriend.alpha = 1.0;
					if (boyfriendGroup != null && _onlineBfPosProxy != null && boyfriendGroup.alpha < 0.05)
						boyfriendGroup.alpha = 1.0;
				}
				if (boyfriendGroup != null && boyfriendGroup.members != null && !boyfriendGroup.members.contains(boyfriend))
					boyfriendGroup.add(boyfriend);
			}
			for (k => ch in boyfriendMap)
			{
				if (ch != null && ch != _onlineLockedBfChar)
				{
					ch.visible = false;
					if (ch != _onlineBfPosProxy)
					{
						ch.active = false;
						ch.alpha = 0.00001;
					}
					boyfriendMap.set(k, _onlineLockedBfChar);
				}
			}
		}
		if (_onlineLockedDadChar != null)
		{
			if (dad != _onlineLockedDadChar)
			{
				if (dad != null)
				{
					if (dad.curCharacter != null && dad.curCharacter.length > 0)
						_onlineLockedDadChar.onlineVirtualCharacter = dad.curCharacter;
					if (_onlineDadPosProxy != dad)
					{
						if (!_onlineDadSavedLocalOffValid && dadGroup != null)
						{
							_onlineDadSavedLocalOffX = _onlineLockedDadChar.x - dadGroup.x;
							_onlineDadSavedLocalOffY = _onlineLockedDadChar.y - dadGroup.y;
							_onlineDadSavedLocalOffValid = true;
						}
						_onlineDadAwaitingGroupSnap = false;
						_onlineDadProxyStack.remove(dad);
						_onlineDadProxyStack.push(dad);
						_onlineDadPosProxy = dad;
						var fOff = computeProxyFootOffset(_onlineLockedDadChar, dad);
						_onlineDadProxyOffX = fOff.ox;
						_onlineDadProxyOffY = fOff.oy;
					}
					dad.visible = false;
				}
				dad = _onlineLockedDadChar;
				if (!isNotesOnlyMode())
				{
					dad.visible = true;
					dad.active = true;
					if (dad.alpha < 0.001) dad.alpha = 1.0;
					if (dadGroup != null && _onlineDadPosProxy != null && dadGroup.alpha < 0.05)
						dadGroup.alpha = 1.0;
				}
				if (dadGroup != null && dadGroup.members != null && !dadGroup.members.contains(dad))
					dadGroup.add(dad);
			}
			for (k => ch in dadMap)
			{
				if (ch != null && ch != _onlineLockedDadChar)
				{
					ch.visible = false;
					if (ch != _onlineDadPosProxy)
					{
						ch.active = false;
						ch.alpha = 0.00001;
					}
					dadMap.set(k, _onlineLockedDadChar);
				}
			}
		}

		// Keep locked Online custom skin icons visible even when mod scripts (e.g. Agoti_Win_Icons.lua)
		// hide iconP1/iconP2 to swap in mod-specific winning icons or fail to load icons/win-<CustomSkin>
		if (legacyLuaSprites != null)
		{
			var bfVirtLow:String = (_onlineLockedBfChar != null && _onlineLockedBfChar.onlineVirtualCharacter != null)
				? _onlineLockedBfChar.onlineVirtualCharacter.toLowerCase() : '';
			var dadVirtLow:String = (_onlineLockedDadChar != null && _onlineLockedDadChar.onlineVirtualCharacter != null)
				? _onlineLockedDadChar.onlineVirtualCharacter.toLowerCase() : '';
			for (tag => spr in legacyLuaSprites)
			{
				if (spr == null) continue;
				if (spr.missingLuaImage)
				{
					spr.visible = false;
					continue;
				}
				var lowTag = tag.toLowerCase();
				var lowImg:String = (spr._luaImageKey != null) ? spr._luaImageKey.toLowerCase() : '';
				var isIconSpr = (lowImg.indexOf('icons/') >= 0 || StringTools.startsWith(lowImg, 'icon-') || lowImg.indexOf('/icon-') >= 0
					|| lowTag.indexOf('winningicon') >= 0 || lowTag.indexOf('winicon') >= 0
					|| lowTag.indexOf('iconp1') >= 0 || lowTag.indexOf('iconp2') >= 0
					|| lowTag.indexOf('bficon') >= 0 || lowTag.indexOf('dadicon') >= 0
					|| lowTag == 'iconbf' || lowTag == 'icondad' || lowTag == 'playericon' || lowTag == 'opponenticon');
				if (!isIconSpr) continue;

				if (_onlineLockedDadChar != null)
				{
					var isDadIcon = (lowTag.indexOf('dad') >= 0 || lowTag.indexOf('p2') >= 0 || lowTag.indexOf('opp') >= 0
						|| (dadVirtLow.length > 0 && lowImg.indexOf(dadVirtLow) >= 0));
					if (isDadIcon) spr.visible = false;
				}
				if (_onlineLockedBfChar != null)
				{
					var isBfIcon = (lowTag.indexOf('bf') >= 0 || lowTag.indexOf('p1') >= 0 || lowTag.indexOf('player') >= 0
						|| lowTag == 'winningicon' || lowTag == 'winicon'
						|| (bfVirtLow.length > 0 && lowImg.indexOf(bfVirtLow) >= 0));
					if (isBfIcon) spr.visible = false;
				}
			}
		}

		if (healthBar != null && healthBar.visible && healthBar.alpha > 0.05 && !isHudHidden() && !isNotesOnlyMode())
		{
			if (_onlineLockedBfChar != null && iconP1 != null && !(backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideBoyfriend))
			{
				if (!iconP1.visible) iconP1.visible = true;
				if (iconP1.alpha < 0.05) iconP1.alpha = healthBar.alpha;
			}
			if (_onlineLockedDadChar != null && iconP2 != null && !(backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent))
			{
				if (!iconP2.visible) iconP2.visible = true;
				if (iconP2.alpha < 0.05) iconP2.alpha = healthBar.alpha;
			}
		}
	}

	function _superUpdate(elapsed:Float):Void super.update(elapsed);
	function _superDraw():Void super.draw();
	function _superDestroy():Void super.destroy();

	override public function update(elapsed:Float)
	{
		if (cne != null)
		{
			backend.DebugTrace.markFirstPlayUpdate();
			cne.update(elapsed, function() _superUpdate(elapsed));
			onSharedGameplayUpdate(elapsed);
			if (edgeMirrors != null)
			{
				edgeMirrors.sync(this.members);
				edgeMirrors.syncCameras();
			}
			return;
		}
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();
		onSharedGameplayUpdate(elapsed);
		if (isNotesOnlyMode())
			applyNotesOnlyCameraState(false);
		_onlineMechFrameCounter++;
		// clear remote mechanic keys latched on an earlier frame so they behave identically to 1-frame justPressed
		if (_onlineRemoteBfMechActive && _onlineRemoteBfMechLatchFrame.keys().hasNext())
		{
			var expiredKeys:Array<String> = null;
			for (mk => lf in _onlineRemoteBfMechLatchFrame)
				if (_onlineMechFrameCounter > lf)
				{
					if (expiredKeys == null) expiredKeys = [];
					expiredKeys.push(mk);
				}
			if (expiredKeys != null)
			{
				for (ek in expiredKeys)
				{
					_onlineRemoteBfMechKeys.remove(ek);
					_onlineRemoteBfMechLatchFrame.remove(ek);
				}
				_onlineRemoteBfMechActive = _onlineRemoteBfMechLatchFrame.keys().hasNext();
			}
		}
		else
			_onlineRemoteBfMechActive = false;
		if (pendingVSliceRestart)
		{
			vsliceRestart();
			return;
		}
		if(!inCutscene && !paused && !freezeCamera) {
			FlxG.camera.followLerp = 0.04 * cameraSpeed * playbackRate;
			var bfAnimName:String = (boyfriend != null) ? boyfriend.getAnimationName() : '';
			var idleAnim = (bfAnimName.startsWith('idle') || bfAnimName.startsWith('danceLeft') || bfAnimName.startsWith('danceRight'));
			if(!startingSong && !endingSong && idleAnim) {
				boyfriendIdleTime += elapsed;
				if(boyfriendIdleTime >= 0.15) { // Kind of a mercy thing for making the achievement easier to get as it's apparently frustrating to some playerss
					boyfriendIdled = true;
				}
			} else {
				boyfriendIdleTime = 0;
			}
		}
		else FlxG.camera.followLerp = 0;
		#if mobile
		if (touchAuxButtons != null)
			touchAuxButtons.pollTouch(true);
		if (mobile.TouchHitbox.current != null)
			mobile.TouchHitbox.current.pollTouch(true);
		#else
		if (touchAuxButtons != null)
			touchAuxButtons.pollTouch(true);
		#end
		_vsliceUpdateTick++;
		backend.DebugTrace.markFirstPlayUpdate();
		if (hasActiveScripts())
		{
			_updateArgsScratch[0] = elapsed;
			var luaRes:Dynamic = callOnLuas('onUpdate', _updateArgsScratch);
			if (luaRes != LuaUtils.Function_StopHScript && luaRes != LuaUtils.Function_StopAll)
				callOnHScriptFiltered('onUpdate', _updateArgsScratch, false);
			if (_portedDirtyStrumX) flushPortedStrumX();
		}

		super.update(elapsed);

		if (hasActiveScripts())
		{
			setOnScripts('curDecStep', curDecStep);
			setOnScripts('curDecBeat', curDecBeat);
		}

		if(botplayTxt != null && botplayTxt.visible) {
			botplaySine += 180 * elapsed;
			botplayTxt.alpha = 1 - Math.sin((Math.PI * botplaySine) / 180);
		}

		if (pauseCloseCooldown > 0) pauseCloseCooldown -= elapsed;
		var androidBackPause:Bool = #if android (FlxG.android.justReleased.BACK || FlxG.keys.justPressed.ESCAPE) #else false #end;
		var chatBlocksPause:Bool = (onlineChat != null && onlineChat.isInputActive()) || (onlineEmoteWheel != null && onlineEmoteWheel.isOpen);
		var allowVSliceCutscenePause:Bool = (!isOnlineMatch() && isVSliceSession() && inCutscene);
		// ENTER is bound to both ACCEPT and PAUSE by default
		var cutscenePauseBlockedByEnter = (inCutscene && isVSliceSession() && FlxG.keys.justPressed.ENTER && !FlxG.keys.justPressed.ESCAPE);
		if (subState == null && pauseCloseCooldown <= 0 && !chatBlocksPause && ((controls.PAUSE && !cutscenePauseBlockedByEnter) || androidBackPause) && (startedCountdown || !startingSong || isOnlineMatch() || allowVSliceCutscenePause) && canPause)
		{
			if (isOnlineMatch() || chartingMode)
			{
				// Force the engine's built-in pause menu in Online matches and Charting Mode
				// so custom mod pause scripts never block charting / stage editor tools
				openPauseMenu();
			}
			else
			{
				var ret:Dynamic = callOnScripts('onPause', null, true);
				if(ret != LuaUtils.Function_Stop) {
					openPauseMenu();
				}
			}
		}

		if(!endingSong && !inCutscene && allowDebugKeys && !isOnlineMatch())
		{
			if (controls.justPressed('debug_1'))
				openChartEditor();
			else if (controls.justPressed('debug_2'))
				openCharacterEditor();
			else if (FlxG.keys.justPressed.SIX)
				openCharacterEditor(true);
			else if (FlxG.keys.justPressed.NINE)
				openChartRecorder();
		}

		if (healthBar.bounds.max != null && health > healthBar.bounds.max)
			health = healthBar.bounds.max;

		updateIconsScale(elapsed);
		updateIconsPosition();

		if (isOnlineMatch())
		{
			updateOnlineWaitBanner(elapsed);
			if (online.OnlineManager.room != null && online.OnlineManager.room.members != null)
			{
				var membersList = online.OnlineManager.room.members;
				var panChanged = false;
				var mIdx = 0;
				for (vm in membersList)
				{
					if (vm == null || vm.id == null || vm.id == online.OnlineManager.myId) continue;
					if (mIdx >= _onlineVoicePanIds.length || _onlineVoicePanIds[mIdx] != vm.id || _onlineVoicePanSides[mIdx] != vm.bfSide)
						panChanged = true;
					mIdx++;
				}
				if (mIdx != _onlineVoicePanIds.length) panChanged = true;
				if (panChanged)
				{
					_onlineVoicePanIds.resize(0);
					_onlineVoicePanSides.resize(0);
					var lIdx = 0;
					var rIdx = 0;
					for (vm in membersList)
					{
						if (vm == null || vm.id == null || vm.id == online.OnlineManager.myId) continue;
						_onlineVoicePanIds.push(vm.id);
						_onlineVoicePanSides.push(vm.bfSide);
						if (vm.bfSide)
						{
							online.OnlineVoiceChat.setPeerPan(vm.id, 0.30 + Math.min(0.12, rIdx * 0.06));
							rIdx++;
						}
						else
						{
							online.OnlineVoiceChat.setPeerPan(vm.id, -0.30 - Math.min(0.12, lIdx * 0.06));
							lIdx++;
						}
					}
				}
			}

			// Gentle Inst ducking during Online match when remote peers talk in Voice Chat
			if (FlxG.sound.music != null && !startingSong && !endingSong && !paused)
			{
				if (online.OnlineVoiceChat.isRemoteSpeaking())
					_onlineVoiceDuckHold = 0.35;
				else if (_onlineVoiceDuckHold > 0.0)
					_onlineVoiceDuckHold = Math.max(0.0, _onlineVoiceDuckHold - elapsed);

				var curVol:Float = FlxG.sound.music.volume;
				if (_onlineVoiceDuckLastApplied < 0.0 || Math.abs(curVol - _onlineVoiceDuckLastApplied) > 0.03)
					_onlineVoiceDuckBaseVol = (_onlineVoiceDuckMult > 0.05) ? Math.min(1.0, curVol / _onlineVoiceDuckMult) : curVol;

				var targetMult:Float = (_onlineVoiceDuckHold > 0.0) ? 0.62 : 1.0;
				var duckSpd:Float = (targetMult < _onlineVoiceDuckMult) ? 10.0 : 3.5;
				_onlineVoiceDuckMult += (targetMult - _onlineVoiceDuckMult) * Math.min(1.0, elapsed * duckSpd);
				var nextVol:Float = _onlineVoiceDuckBaseVol * _onlineVoiceDuckMult;
				if (Math.abs(FlxG.sound.music.volume - nextVol) > 0.004)
					FlxG.sound.music.volume = nextVol;
				_onlineVoiceDuckLastApplied = FlxG.sound.music.volume;
			}

			if (_onlineEndedSent && !transitioning)
			{
				_onlineWaitEndElapsed += elapsed;
				var remSec = Std.int(Math.max(0, Math.ceil(30.0 - _onlineWaitEndElapsed)));
				if (remSec != _onlineWaitLastSec)
				{
					_onlineWaitLastSec = remSec;
					setOnlineWaitFinished(remSec);
				}
				if (_onlineWaitEndElapsed >= 30.0 && online.OnlineManager.onMatchResults != null)
				{
					var accPct:Float = Math.isNaN(ratingPercent) ? 0.0 : (ratingPercent * 100.0);
					var sicks:Int = ratingsData.length > 0 ? ratingsData[0].hits : 0;
					var goods:Int = ratingsData.length > 1 ? ratingsData[1].hits : 0;
					var bads:Int = ratingsData.length > 2 ? ratingsData[2].hits : 0;
					var shits:Int = ratingsData.length > 3 ? ratingsData[3].hits : 0;
					var fallbackRes = online.OnlineManager.buildFallbackMatchResults(songScore, songMisses, accPct, sicks, goods, bads, shits, onlineMaxCombo, ratingFC);
					online.OnlineManager.onMatchResults(fallbackRes);
					return;
				}
			}

			if (!_onlineReadySent)
			{
				_onlineReadyWaitElapsed += elapsed;
				// wait for mid-range devices to finish GPU texture uploads & shader compiles before signalling ready
				if (elapsed < 0.065) _onlineReadyFrames++;
				else _onlineReadyFrames = 0;

				if ((_onlineReadyFrames >= 6 && _onlineReadyWaitElapsed >= 0.35) || _onlineReadyWaitElapsed >= 5.5)
				{
					_onlineReadySent = true;
					// refresh server clock offset after heavy create I/O settles so RTT isn't biased by frame stalls
					online.OnlineManager.requestClockSyncBurst(4);
					var bufferedStart = online.OnlineManager.consumeBufferedStartSong();
					if (bufferedStart != null && online.OnlineManager.onStartSong != null)
						online.OnlineManager.onStartSong(bufferedStart);
					else
						online.OnlineManager.sendPlayerReady();
				}
			}

			if (_onlineServerStarted && !startedCountdown)
			{
				var remMs:Float = _onlineTargetStartLocalMs - online.OnlineManager.localMonotonicMs();
				if (remMs > 0)
				{
					setOnlineWaitCountdown(remMs);
				}
				else
				{
					setOnlineWaitBannerVisible(false, false);
					_onlineCountdownStartLocalMs = _onlineTargetStartLocalMs;
					if (_onlinePendingLateSeekMs > 1200.0)
					{
						clearNotesBefore(_onlinePendingLateSeekMs);
					}
					startCountdown();
				}
			}
		}

		if (isOnlineMatch() && !_isWatchingReplay)
		{
			if (FlxG.timeScale != 1.0) FlxG.timeScale = 1.0;
			if (FlxG.animationTimeScale != 1.0) FlxG.animationTimeScale = 1.0;
			if (playbackRate != 1.0) playbackRate = 1.0;
			#if FLX_PITCH
			if (FlxG.sound.music != null && FlxG.sound.music.pitch != 1.0) FlxG.sound.music.pitch = 1.0;
			if (vocals != null && vocals.pitch != 1.0) vocals.pitch = 1.0;
			if (opponentVocals != null && opponentVocals.pitch != 1.0) opponentVocals.pitch = 1.0;
			#end
		}

		if ((startedCountdown || !startingSong) && !paused)
		{
			if (isOnlineMatch() && startingSong && _onlineCountdownStartLocalMs > 0)
				Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset + (online.OnlineManager.localMonotonicMs() - _onlineCountdownStartLocalMs) * playbackRate;
			else
				Conductor.songPosition += elapsed * 1000 * playbackRate;
			if (Conductor.songPosition >= Conductor.offset)
			{
				if (!startingSong && !_usingFallbackSongLength && FlxG.sound.music != null && FlxG.sound.music.playing)
				{
					var targetSongPos:Float = FlxG.sound.music.time + Conductor.offset;
					Conductor.songPosition = FlxMath.lerp(targetSongPos, Conductor.songPosition, Math.exp(-elapsed * 5));
					var signedDiff:Float = targetSongPos - Conductor.songPosition;
					if (Math.abs(signedDiff) > (isOnlineMatch() ? 45 : 1000) * playbackRate)
						Conductor.songPosition = targetSongPos;

					// keep vocals & opponentVocals locked to FlxG.sound.music.time after lag spikes
					var musicTime:Float = FlxG.sound.music.time;
					var maxVocalDrift:Float = (elapsed > 0.15 ? 12.0 : (isOnlineMatch() ? 22.0 : 28.0)) * playbackRate;
					inline function syncVocalTrack(voc:FlxSound)
					{
						if (voc != null && voc.length > 0 && musicTime < voc.length - 50)
						{
							if (!voc.playing && !endingSong)
							{
								voc.play(true, musicTime);
								#if FLX_PITCH voc.pitch = playbackRate; #end
							}
							else if (voc.playing && Math.abs(voc.time - musicTime) > maxVocalDrift)
							{
								voc.time = musicTime;
							}
						}
					}
					syncVocalTrack(vocals);
					syncVocalTrack(opponentVocals);
					syncKeepPitch();
				}
				else if (_usingFallbackSongLength && !startingSong && !endingSong && songLength > 0 && Conductor.songPosition >= songLength)
				{
					finishSong();
				}
			}
		}

		if (startingSong)
		{
			if (startedCountdown && Conductor.songPosition >= Conductor.offset)
				startSong();
			else if(!startedCountdown)
				Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
		}
		else if (!paused && updateTime)
		{
			var curTime = Math.max(0, Conductor.songPosition - ClientPrefs.data.noteOffset);
			songPercent = (curTime / songLength);

			var songCalc:Float = (songLength - curTime);
			if(ClientPrefs.data.timeBarType == 'Time Elapsed') songCalc = curTime;

			var secondsTotal = Math.floor(songCalc / 1000);
			if(secondsTotal < 0) secondsTotal = 0;

			var curTimeBarType:String = ClientPrefs.data.timeBarType;
			if(curTimeBarType != 'Song Name')
			{
				if(secondsTotal != _lastTimeTxtSec || curTimeBarType != _lastTimeBarType)
				{
					_lastTimeTxtSec = secondsTotal;
					_lastTimeBarType = curTimeBarType;
					_lastTimeTxtStr = FlxStringUtil.formatTime(secondsTotal, false);
				}
				if(timeTxt.text != _lastTimeTxtStr)
					timeTxt.text = _lastTimeTxtStr;
			}
		}

		if (!paused && ClientPrefs.data.vsliceHud && Math.round(lerpScore) != songScore)
		{
			var diff:Float = songScore - lerpScore;
			var step:Float = diff * (1.0 - Math.exp(-elapsed * 18.0));
			if (Math.abs(step) < 1.0)
				step = (diff > 0) ? Math.min(diff, Math.max(1.0, elapsed * 600.0)) : Math.max(diff, Math.min(-1.0, -elapsed * 600.0));
			lerpScore += step;
			if (Math.abs(songScore - lerpScore) < 1.0)
				lerpScore = songScore;
			var nextDispScore = Math.round(lerpScore);
			if (nextDispScore != _lastVSliceDispScore)
				updateScoreText();
		}

		// in online matches, if a beat/mod script bumps camGame.zoom while the opponent hasn't pressed a note yet
		// , engage camZooming decay so the camera never zooms in infinitely
		if (!camZooming && isOnlineMatch() && !startingSong && !inCutscene && !endingSong && songName != 'tutorial'
			&& Math.abs(FlxG.camera.zoom - defaultCamZoom) > 0.005)
		{
			camZooming = true;
		}

		if (camZooming)
		{
			if (backend.VSliceModCompat.isActive() && (_vsliceBopConfigured || cameraZoomRate <= 0.0 || Math.abs(cameraBopMultiplier - 1.0) > 0.0001))
			{
				if (cameraZoomRate > 0.0)
				{
					cameraBopMultiplier = FlxMath.lerp(1.0, cameraBopMultiplier, Math.pow(0.95, elapsed * 60.0 * playbackRate));
					if (Math.abs(cameraBopMultiplier - 1.0) < 0.0001) cameraBopMultiplier = 1.0;
					FlxG.camera.zoom = defaultCamZoom * cameraBopMultiplier;
					camHUD.zoom = FlxMath.lerp(defaultHUDCameraZoom, camHUD.zoom, Math.pow(0.95, elapsed * 60.0 * playbackRate));
				}
			}
			else
			{
				FlxG.camera.zoom = FlxMath.lerp(defaultCamZoom, FlxG.camera.zoom, Math.exp(-elapsed * 3.125 * camZoomingDecay * playbackRate));
				camHUD.zoom = FlxMath.lerp(1, camHUD.zoom, Math.exp(-elapsed * 3.125 * camZoomingDecay * playbackRate));
			}
		}

		#if debug
		FlxG.watch.addQuick("secShit", curSection);
		FlxG.watch.addQuick("beatShit", curBeat);
		FlxG.watch.addQuick("stepShit", curStep);
		#end

		// RESET = quick game over screen (defer when V-Slice scripts are active so onUpdate can intercept custom deaths)
		_vslicePendingReset = false;
		if (controls.RESET && canTriggerReset())
		{
			if (backend.VSliceModCompat.isActive() && hasActiveScripts())
			{
				_vslicePendingReset = true;
			}
			else
			{
				health = 0;
				trace("RESET = True");
			}
		}
		doDeathCheck();

		if (unspawnNotes[0] != null)
		{
			var time:Float = spawnTime * playbackRate;
			var minSideSpeed:Float = getSideSongSpeed(unspawnNotes[0].mustPress);
			if (minSideSpeed < 1) time /= minSideSpeed;
			if(unspawnNotes[0].multSpeed < 1) time /= unspawnNotes[0].multSpeed;

			while (unspawnNotes.length > 0 && unspawnNotes[0].strumTime - Conductor.songPosition < time)
			{
				var dunceNote:Note = unspawnNotes[0];
				notes.insert(0, dunceNote);
				dunceNote.spawned = true;

				var initStrumGrp = dunceNote.mustPress ? playerStrums : opponentStrums;
				var initStrum:StrumNote = (initStrumGrp != null && dunceNote.noteData >= 0 && dunceNote.noteData < initStrumGrp.members.length)
					? initStrumGrp.members[dunceNote.noteData] : null;
				if (initStrum != null)
				{
					var initCrochet:Float = (SONG != null && SONG.bpm > 0) ? ((60 / SONG.bpm) * 1000) : 500;
					dunceNote.followStrumNote(initStrum, initCrochet, getSideSongSpeed(dunceNote.mustPress) / playbackRate);
				}

				if (hasActiveScripts())
				{
					callOnLuas('onSpawnNote', [notes.members.indexOf(dunceNote), dunceNote.noteData, dunceNote.noteType, dunceNote.isSustainNote, dunceNote.strumTime]);
					callOnHScript('onSpawnNote', [dunceNote]);
				}

				if (isOnlineMatch() && onlineForcedSingleSide == 0 && !dunceNote.mustPress && dunceNote.hitCausesMiss && !dunceNote.ignoreNote)
					dunceNote.hitCausesMiss = false;

				if (isOnlineModchartLocked() || isVSliceMobile())
				{
					if (camHUD != null)
					{
						if (_camHudArr == null || _camHudArr[0] != camHUD) _camHudArr = [camHUD];
						dunceNote.cameras = _camHudArr;
					}
					dunceNote.scrollFactor.set(0, 0);
					if (dunceNote.isSustainNote)
						dunceNote.angle = 0;
				}
				else if (isVSliceSession())
				{
					var spStrumGrp = dunceNote.mustPress ? playerStrums : opponentStrums;
					var spStrum:StrumNote = (spStrumGrp != null && dunceNote.noteData >= 0 && dunceNote.noteData < spStrumGrp.members.length)
						? spStrumGrp.members[dunceNote.noteData] : null;
					@:privateAccess
					var spCams:Array<FlxCamera> = (spStrum != null) ? spStrum._cameras : null;
					if (spCams != null && spCams.length > 0 && spCams != FlxG.cameras.list)
						syncVSliceObjCameras(dunceNote, spCams);
				}

				var noteUsesVSlice:Bool = shouldUseVSliceSustainForNote(dunceNote);
				var hiddenByStrumline:Bool = !isOnlineMatch() && ((dunceNote.mustPress && playerStrums != null && !playerStrums.visible) || (!dunceNote.mustPress && opponentStrums != null && !opponentStrums.visible));
				if (hiddenByStrumline)
				{
					dunceNote.visible = false;
				}
				else if (isVSliceMobile())
				{
					var isLocalSpawn:Bool = isLocalNote(dunceNote);
					dunceNote.visible = isLocalSpawn && !(noteUsesVSlice && dunceNote.isSustainNote);
					if (dunceNote.isSustainNote)
						dunceNote.flipY = true;
				}

				if (noteUsesVSlice)
				{
					if (dunceNote.isSustainNote)
					{
						if (isNoteHiddenByVSliceTrail(dunceNote))
							dunceNote.visible = false;
					}
					else if (dunceNote.sustainLength > 0 && vsliceSustainTrails != null)
					{
						var strumGrp = dunceNote.mustPress ? playerStrums : opponentStrums;
						var strum:StrumNote = (strumGrp != null && dunceNote.noteData >= 0 && dunceNote.noteData < strumGrp.members.length)
							? strumGrp.members[dunceNote.noteData] : null;
						var trail:VSliceSustainTrail = vsliceSustainTrails.recycle(VSliceSustainTrail);
						if (trail.setup(dunceNote, strum, (getSideSongSpeed(dunceNote.mustPress) / playbackRate) * dunceNote.multSpeed))
						{
							var initCams:Array<FlxCamera> = resolveVSliceTargetCameras(dunceNote, strum);
							syncVSliceObjCameras(trail, initCams);
							if (strum != null) trail.scrollFactor.copyFrom(strum.scrollFactor);
							else trail.scrollFactor.copyFrom(dunceNote.scrollFactor);
							if (!startedCountdown || (isVSliceMobile() && !isLocalNote(dunceNote)) || hiddenByStrumline)
								trail.visible = false;
							dunceNote.vsliceTrail = trail;
							if (dunceNote.tail != null)
							{
								for (tailPiece in dunceNote.tail)
									if (tailPiece != null) tailPiece.vsliceTrail = trail;
							}
						}
						else
						{
							backend.DebugTrace.code('ERR:SUS_SETUP', 'song=' + (SONG != null ? SONG.song : '?') + ' tex=' + dunceNote.texture + ' nt=' + dunceNote.noteType);
							trail.kill();
							dunceNote.vsliceTrail = null;
							if (dunceNote.tail != null)
							{
								for (tailPiece in dunceNote.tail)
									if (tailPiece != null) tailPiece.vsliceTrail = null;
							}
						}
					}
				}

				applyVSliceStrumScaleToNote(dunceNote);
				if (!dunceNote.isSustainNote && isVSliceSession())
					dispatchVSliceNoteIncoming(dunceNote);

				if (unspawnNotes.length > 0 && unspawnNotes[0] == dunceNote)
					unspawnNotes.shift();
				else
				{
					var index:Int = unspawnNotes.indexOf(dunceNote);
					if (index >= 0) unspawnNotes.splice(index, 1);
				}
			}
		}

		// pre-note-loop: enforce locked strums only
		enforceVSliceStrumLock(false);
		if (_onlineStrumsLocked) updateOnlineFairPlayGuard(0.0, false);

		if (generatedMusic)
		{
			if(!inCutscene)
			{
				if (_isWatchingReplay && online.competitive.CompetitiveReplay.activePlayer != null && !startingSong && !paused && !endingSong)
				{
					updateReplaySpeedInput();
					var replayClock:Float = (FlxG.sound.music != null && FlxG.sound.music.playing)
						? (FlxG.sound.music.time + Conductor.offset)
						: Conductor.songPosition;
					var pressedThisFrame:Array<Bool> = [];
					online.competitive.CompetitiveReplay.activePlayer.pollDueEvents(replayClock, function(lane:Int, pressed:Bool, evTime:Float) {
						if (lane < 0) return;
						while (_replayHeldLanes.length <= lane) _replayHeldLanes.push(false);
						while (_replayPendingRelease.length <= lane) _replayPendingRelease.push(false);
						while (pressedThisFrame.length <= lane) pressedThisFrame.push(false);
						if (pressed)
						{
							pressedThisFrame[lane] = true;
							_replayPendingRelease[lane] = false;
							_replayHeldLanes[lane] = true;
							keyPressed(lane, evTime);
						}
						else
						{
							// Always defer release until after keysCheck() so sustain segments
							// entering canBeHit on this same frame are still credited cleanly.
							_replayPendingRelease[lane] = true;
						}
					});
				}
				if(!cpuControlled)
					keysCheck();
				else
					playerDance();
				if (_isWatchingReplay && _replayPendingRelease.length > 0)
				{
					for (ri in 0..._replayPendingRelease.length)
					{
						if (_replayPendingRelease[ri])
						{
							_replayPendingRelease[ri] = false;
							if (ri < _replayHeldLanes.length) _replayHeldLanes[ri] = false;
							keyReleased(ri);
						}
					}
				}

				if(notes.length > 0)
				{
					if(startedCountdown)
					{
						var fakeCrochet:Float = (60 / SONG.bpm) * 1000;
						var vsliceMobileNow:Bool = isVSliceMobile();
						var vsliceSessionNow:Bool = isVSliceSession();
						var onlineMatchNow:Bool = isOnlineMatch();
						var onlineRemoteOppNow = onlineMatchNow && online.OnlineManager.hasRemoteOpponent() && onlineForcedSingleSide == 0;
						var modchartActiveNow:Bool = (modchartRuntime != null && modchartRuntime.isActive && !startingSong && modchartRuntime.baselinesCaptured && !isOnlineModchartLocked());
						var oppSpeedNow = getSideSongSpeed(false) / playbackRate;
						var plrSpeedNow = getSideSongSpeed(true) / playbackRate;
						var hudWidthNow:Float = modchartActiveNow ? getHudWidth() : 0;
						var screenHeightNow:Float = FlxG.height;
						var i = 0;
						while(i < notes.length)
						{
							var daNote:Note = notes.members[i];
							if(daNote == null)
							{
								i++;
								continue;
							}

							var strumGroup:FlxTypedGroup<StrumNote> = daNote.mustPress ? playerStrums : opponentStrums;
							var strum:StrumNote = (strumGroup != null && strumGroup.members != null && daNote.noteData >= 0 && daNote.noteData < strumGroup.members.length)
								? strumGroup.members[daNote.noteData] : null;
							var isMine:Bool = isLocalNote(daNote);
							var hiddenByTrail:Bool = isNoteHiddenByVSliceTrail(daNote);
							if (vsliceSessionNow && !vsliceMobileNow && !isOnlineModchartLocked() && strum != null)
							{
								@:privateAccess
								var sCams:Array<FlxCamera> = strum._cameras;
								if (sCams != null && sCams.length > 0 && sCams != FlxG.cameras.list)
								{
									syncVSliceObjCameras(daNote, sCams);
									if (daNote.scrollFactor.x != strum.scrollFactor.x || daNote.scrollFactor.y != strum.scrollFactor.y)
										daNote.scrollFactor.copyFrom(strum.scrollFactor);
									if (!daNote.mustPress && !daNote.isSustainNote && variables != null && !variables.exists('_vs_dbg_oppcam'))
									{
										variables.set('_vs_dbg_oppcam', true);
										@:privateAccess
										var nCams = daNote._cameras;
										@:privateAccess
										var tCams = (daNote.vsliceTrail != null) ? daNote.vsliceTrail._cameras : null;
										backend.DebugTrace.code('VS:OPP_CAM',
											'sCam=' + (sCams[0] != null ? FlxG.cameras.list.indexOf(sCams[0]) : -1)
											+ ' nCam=' + (nCams != null && nCams.length > 0 ? FlxG.cameras.list.indexOf(nCams[0]) : -1)
											+ ' tCam=' + (tCams != null && tCams.length > 0 ? FlxG.cameras.list.indexOf(tCams[0]) : -1)
											+ ' hud=' + FlxG.cameras.list.indexOf(camHUD)
											+ ' game=' + FlxG.cameras.list.indexOf(camGame)
											+ ' sf=' + daNote.scrollFactor.x + ',' + daNote.scrollFactor.y
											+ ' sy=' + strum.y + ' ny=' + daNote.y
											+ ' sScroll=' + (sCams[0] != null ? Std.string(Math.round(sCams[0].scroll.x)) + ',' + Std.string(Math.round(sCams[0].scroll.y)) : '?')
											+ ' sz=' + (sCams[0] != null ? Std.string(sCams[0].zoom) : '?'));
									}
								}
							}
							if (vsliceMobileNow)
							{
								daNote.copyX = true;
								daNote.copyY = true;
								if (!daNote.isSustainNote) daNote.copyAngle = true;
								if (daNote.isSustainNote) daNote.flipY = true;
								daNote.visible = (isMine || isLocalCoopOppActive()) && !hiddenByTrail;
							}
							var noteSpeedNow:Float = daNote.mustPress ? plrSpeedNow : oppSpeedNow;
							if (strum != null)
								daNote.followStrumNote(strum, fakeCrochet, noteSpeedNow);
							else
								daNote.visible = false;
							if (!isOnlineModchartLocked())
							{
								if (daNote._vsliceLockedXFrame == _vsliceUpdateTick)
									daNote.x = daNote._vsliceLockedX;
								if (daNote._vsliceLockedYFrame == _vsliceUpdateTick)
									daNote.y = daNote._vsliceLockedY;
							}
							if (!Math.isFinite(daNote.x)) daNote.x = strum != null ? strum.x : 0;
							if (!Math.isFinite(daNote.y)) daNote.y = strum != null ? strum.y : 0;
							if (!Math.isFinite(daNote.angle)) daNote.angle = 0;
							if (modchartActiveNow && strum != null)
								modchartRuntime.applyToNote(daNote, strum, Conductor.songPosition, noteSpeedNow, hudWidthNow, screenHeightNow);
							daNote._vslicePreLuaX = daNote.x;
							daNote._vslicePreLuaY = daNote.y;

							if(isMine)
							{
								if (isLocalCoopSameTeam() && !daNote.ignoreNote && !daNote.hitCausesMiss && !daNote.extraData.exists('p2Tracked'))
								{
									daNote.extraData.set('p2Tracked', true);
									_localCoopP2Notes.push({
										strumTime: daNote.strumTime,
										noteData: daNote.noteData,
										isSustainNote: daNote.isSustainNote,
										hit: false,
										missed: false,
										animSuffix: daNote.animSuffix,
										lateHitMult: daNote.lateHitMult,
										earlyHitMult: daNote.earlyHitMult,
										noteSplashDisabled: daNote.noteSplashData.disabled
									});
								}
								if(cpuControlled && !daNote.blockHit && daNote.canBeHit && (daNote.isSustainNote || daNote.strumTime <= Conductor.songPosition))
									goodNoteHit(daNote);
							}
							else if (isLocalCoopOppActive())
							{
								// Local 2-Player P2 controls the opposite side directly (no CPU auto-hit)
								var p2Diff:Float = daNote.strumTime - Conductor.songPosition;
								daNote.canBeHit = (p2Diff > -(Conductor.safeZoneOffset * daNote.lateHitMult)
									&& p2Diff < (Conductor.safeZoneOffset * daNote.earlyHitMult));
								if (p2Diff < -(Conductor.safeZoneOffset * daNote.lateHitMult) && !daNote.wasGoodHit)
								{
									daNote.tooLate = true;
									if (daNote.isSustainNote)
										daNote.alpha = 0.35;
									else if (daNote.vsliceTrail != null && daNote.vsliceTrail.alive && !daNote.vsliceTrail.hitNote)
										daNote.vsliceTrail.missedNote = true;
								}
							}
							else if (onlineRemoteOppNow)
							{
								if (!daNote.wasGoodHit && daNote.extraData.exists('onlinePendingHit') && (daNote.strumTime - Conductor.songPosition <= 35))
								{
									daNote.extraData.remove('onlinePendingHit');
									applyRemoteNoteHitToNote(daNote);
								}
							}
							else if (daNote.wasGoodHit && !daNote.hitByOpponent && !daNote.ignoreNote)
								opponentNoteHit(daNote);

							if(daNote.isSustainNote && strum != null && strum.sustainReduce) daNote.clipToStrumNote(strum);
							if (hiddenByTrail) daNote.visible = false;

							// Kill extremely late notes and cause misses
							if (Conductor.songPosition - daNote.strumTime > noteKillOffset)
							{
								var onlineNonScoreableLeft:Bool = (isOnlineMatch() && !onlinePlaysAsBF() && !daNote.vsliceScoreable && !daNote.hitCausesMiss);
								if (isMine && !cpuControlled && !daNote.ignoreNote && !onlineNonScoreableLeft && !endingSong && (daNote.tooLate || !daNote.wasGoodHit))
									noteMiss(daNote);
								else if (!isMine && isLocalCoopOppActive() && !daNote.ignoreNote && !endingSong && (daNote.tooLate || !daNote.wasGoodHit))
									localCoopP2NoteMiss(daNote);

								daNote.active = daNote.visible = false;
								invalidateNote(daNote);
							}
							// Guarantee forward progress even if an element has exists=false without being spliced
							if (i >= notes.length || notes.members[i] == daNote)
								i++;
						}
					}
					else
					{
						notes.forEachAlive(function(daNote:Note)
						{
							daNote.canBeHit = false;
							daNote.wasGoodHit = false;
						});
					}
				}
			}
			checkEventNote();
		}

		#if debug
		if(!endingSong && !startingSong) {
			if (FlxG.keys.justPressed.ONE) {
				KillNotes();
				FlxG.sound.music.onComplete();
			}
			if(FlxG.keys.justPressed.TWO) { //Go 10 seconds into the future :O
				setSongTime(Conductor.songPosition + 10000);
				clearNotesBefore(Conductor.songPosition);
			}
		}
		#end

		if (hasActiveScripts() && _lastScriptBotPlay != cpuControlled)
		{
			_lastScriptBotPlay = cpuControlled;
			setOnScripts('botPlay', cpuControlled);
		}
		if (modchartRuntime != null && modchartRuntime.isActive && startedCountdown && !startingSong)
		{
			if (isOnlineModchartLocked())
			{
				modchartRuntime.resetVisuals(playerStrums, opponentStrums, camGame, camHUD);
				modchartRuntime.enabled = false;
			}
			else
			{
				if (!modchartRuntime.baselinesCaptured && playerStrums.length > 0)
					modchartRuntime.captureBaselines(playerStrums, opponentStrums, isEffectiveDownScroll(), camHUD, isEffectiveMiddleScroll());
				if (_modchartCamsCache == null) _modchartCamsCache = [camGame, camHUD];
				else { _modchartCamsCache[0] = camGame; _modchartCamsCache[1] = camHUD; }
				modchartRuntime.update(
					Math.max(0.0, curDecBeat), elapsed,
					playerStrums, opponentStrums,
					camGame, camHUD,
					getHudWidth(), FlxG.height,
					true,
					_modchartCamsCache
				);
			}
		}
		if (!isDead && hasActiveScripts())
		{
			_updateArgsScratch[0] = elapsed;
			callOnScripts('onUpdatePost', _updateArgsScratch);
			if (_portedDirtyStrumX) flushPortedStrumX();
		}
		if (!isDead && isOnlineMatch() && camFairNotes != null)
			syncOnlineModKeyHints();
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
		{
			enforceOnlineLockedSkins();
			syncOnlineProxyMovement(elapsed);
		}
		if (_onlineExtraTrackCount > 0 && isOnlineMatch())
			syncOnlineExtraCharsTracking();
		// WideHudCamera.update() & onPreDrawWideFix() already keep camHUD/camOther/camCutouts centered
		enforceVSliceStrumLock(true);
		if (vsliceSustains && startedCountdown)
			updateVSliceSustains();
		if (hasActiveScripts())
		{
			_updateArgsScratch[0] = elapsed;
			// official funkin dispatches UpdateScriptEvent after super.update (Strumline/notes/sustains updated)
			callOnHScriptFiltered('onUpdate', _updateArgsScratch, true);
			if (_portedDirtyStrumX) flushPortedStrumX();
		}
		if (_vslicePendingReset)
		{
			_vslicePendingReset = false;
			var vsliceDying:Bool = variables.exists('_vslice_isPlayerDying') && variables.get('_vslice_isPlayerDying') == true;
			if (!vsliceDying && subState == null && canTriggerReset())
			{
				health = 0;
				trace("RESET = True");
				doDeathCheck();
			}
		}
		updateOnlineFairPlayGuard(elapsed, true);
		if (isOnlineMatch() && startedCountdown && !endingSong)
		{
			// broadcast BF's special mechanic keys so dad sees BF dodge live
			if (onlinePlaysAsBF() && onlineForcedSingleSide == 0 && !paused && subState == null && (onlineChat == null || !onlineChat.isInputActive()))
			{
				if (FlxG.keys.justPressed.SPACE #if mobile || mobile.TouchHitbox.checkExtraKey('SPACE', 0) #end)
					online.OnlineManager.sendMechKey('SPACE');
				if (FlxG.keys.justPressed.SHIFT #if mobile || mobile.TouchHitbox.checkExtraKey('SHIFT', 0) #end)
					online.OnlineManager.sendMechKey('SHIFT');
			}
			// Host clock sync: early audio-driver lock at 0.25s & 0.85s, then heartbeat every 1.5s
			if (online.OnlineManager.isHost() && !startingSong && !paused)
			{
				var curMusicMs:Float = (FlxG.sound.music != null && FlxG.sound.music.playing)
					? FlxG.sound.music.time
					: Math.max(0.0, Conductor.songPosition - Conductor.offset);
				if (_onlineEarlyClockStage == 0 && curMusicMs >= 80.0)
				{
					_onlineEarlyClockStage = 1;
					_onlineClockSyncTimer = 0;
					online.OnlineManager.sendClockSync(curMusicMs);
				}
				else if (_onlineEarlyClockStage == 1 && curMusicMs >= 380.0)
				{
					_onlineEarlyClockStage = 2;
					_onlineClockSyncTimer = 0;
					online.OnlineManager.sendClockSync(curMusicMs);
				}
				else if (_onlineEarlyClockStage == 2 && curMusicMs >= 1050.0)
				{
					_onlineEarlyClockStage = 3;
					_onlineClockSyncTimer = 0;
					online.OnlineManager.sendClockSync(curMusicMs);
				}
				else if (_onlineEarlyClockStage == 3 && curMusicMs >= 2200.0)
				{
					_onlineEarlyClockStage = 4;
					_onlineClockSyncTimer = 0;
					online.OnlineManager.sendClockSync(curMusicMs);
				}
				else
				{
					_onlineClockSyncTimer += elapsed;
					if (_onlineClockSyncTimer >= 1.2)
					{
						_onlineClockSyncTimer = 0;
						online.OnlineManager.sendClockSync(curMusicMs);
					}
				}
			}

			if (onlineLeaderboard != null)
				onlineLeaderboard.flushIfDue(songScore, null, 0.10);

			if (_onlineOppMissedTimer > 0) _onlineOppMissedTimer -= elapsed;
			// Broadcast local FPS every 3.4 seconds so everyone sees live opponent FPS on the leaderboard
			_onlineFpsTimer += elapsed;
			if (!_onlineFpsSentInitial || _onlineFpsTimer >= 3.4)
			{
				_onlineFpsSentInitial = true;
				_onlineFpsTimer = 0;
				var curFps:Int = (Main.fpsVar != null && Main.fpsVar.currentFPS > 0) ? Main.fpsVar.currentFPS : Std.int(Math.max(1, Math.round(1.0 / Math.max(0.001, elapsed))));
				online.OnlineManager.sendFpsUpdate(curFps);
				refreshOnlineOppHud();
			}
			// keep opponent audible on single-track Voices songs (either vocals-only or opponentVocals-only) after a miss
			var hasPlrV:Bool = (vocals != null && vocals.length > 0);
			var hasOppV:Bool = (opponentVocals != null && opponentVocals.length > 0);
			if (hasPlrV != hasOppV && _onlineOppMissedTimer <= 0)
			{
				var soleV:FlxSound = hasPlrV ? vocals : opponentVocals;
				if (soleV != null && soleV.volume < 1)
				{
					var sec = (SONG != null && SONG.notes != null && curSection >= 0 && curSection < SONG.notes.length) ? SONG.notes[curSection] : null;
					if (sec != null && sec.mustHitSection != onlinePlaysAsBF())
						soleV.volume = 1;
				}
			}
		}
		if (laneUnderlay != null)
		{
			laneUnderlay.beginSync();
			var _luShow:Bool = !isNotesOnlyMode() && camHUD != null && camHUD.visible;
			if (_luShow)
			{
				var _luStrums = getLocalStrums();
				if (_luStrums != null && _luStrums.members != null)
				{
					for (_luS in _luStrums.members)
						laneUnderlay.pushStrum(_luS);
				}
			}
			laneUnderlay.endSync(_luShow);
		}
		if (edgeMirrors != null)
		{
			edgeMirrors.sync(this.members);
			edgeMirrors.syncCameras();
		}
		if (touchHitbox != null)
		{
			syncTouchHitboxShaders();
			_hitboxColorSyncTimer += elapsed;
			if (_hitboxColorSyncTimer >= 0.25)
			{
				_hitboxColorSyncTimer = 0;
				syncTouchHitboxColors(false);
			}
		}
		ensureMobileCameraOnTop();
	}

	function syncTouchHitboxColors(force:Bool = false)
	{
		if (touchHitbox == null || !touchHitbox.exists) return;
		var localStrums = getLocalStrums();
		if (localStrums == null || localStrums.members.length == 0) return;

		var curMania:Int = backend.ManiaUtil.getMania(SONG);
		var sigBuf = new StringBuf();
		sigBuf.add(isPixelStage ? 'px|' : 'sp|');
		for (i in 0...localStrums.members.length)
		{
			var st:StrumNote = localStrums.members[i];
			if (st == null) { sigBuf.add('null;'); continue; }
			var gKey:String = (st.graphic != null && st.graphic.key != null) ? st.graphic.key : '';
			var rgbVal:Int = (st.useRGBShader && st.rgbShader != null) ? st.rgbShader.r : -1;
			sigBuf.add(gKey);
			sigBuf.add(':');
			sigBuf.add(st.useRGBShader ? '1:' : '0:');
			sigBuf.add(Std.string(rgbVal));
			sigBuf.add(';');
		}
		var sig:String = sigBuf.toString();
		if (!force && sig == _lastHitboxColorSig) return;
		_lastHitboxColorSig = sig;

		var dirColorPrefs:Array<String> = ['purple0', 'blue0', 'green0', 'red0'];
		var dirNamePrefs:Array<String> = ['left0', 'down0', 'up0', 'right0'];

		var laneCols:Array<FlxColor> = [];
		for (i in 0...localStrums.members.length)
		{
			var st:StrumNote = localStrums.members[i];
			var fallback:FlxColor = backend.ManiaUtil.getLaneAccentColor(curMania, i);
			if (st == null)
			{
				laneCols.push(fallback);
				continue;
			}
			if (st.useRGBShader && st.rgbShader != null)
			{
				laneCols.push(st.rgbShader.r);
				continue;
			}
			if (st.graphic != null && st.graphic.bitmap != null)
			{
				var animSet = backend.ManiaUtil.getLaneAnimSet(curMania, i);
				var dir:Int = animSet.dir % 4;
				var gKey:String = (st.graphic.key != null ? st.graphic.key : '') + '|m$curMania|l$i|' + (isPixelStage ? 'px' : 'sp');
				var prefs:Array<String> = [
					animSet.note,
					dirColorPrefs[dir],
					dirNamePrefs[dir],
					animSet.confirmAnim,
					animSet.pressAnim
				];
				var sampled:FlxColor = mobile.TouchHitbox.sampleNoteSkinColor(
					st.graphic.bitmap,
					gKey,
					st.frames,
					prefs,
					fallback,
					isPixelStage ? dir : -1,
					1, 4, 5
				);
				laneCols.push(sampled);
			}
			else
			{
				laneCols.push(fallback);
			}
		}
		touchHitbox.setLaneColors(laneCols);
	}

	function syncTouchHitboxShaders()
	{
		if (camHitbox == null) return;
		var next = mobile.TouchHitbox.resolveMirroredCameraFilters(camHUD, camGame, _hitboxFilterScratch);
		var same = false;
		if (next == null && _lastHitboxFilters == null)
		{
			same = true;
		}
		else if (next != null && _lastHitboxFilters != null && next.length == _lastHitboxFilters.length)
		{
			same = true;
			for (i in 0...next.length)
			{
				if (next[i] != _lastHitboxFilters[i])
				{
					same = false;
					break;
				}
			}
		}
		if (!same)
		{
			_lastHitboxFilters = (next != null) ? next.copy() : null;
			camHitbox.filters = _lastHitboxFilters;
			camHitbox.filtersEnabled = (_lastHitboxFilters != null && _lastHitboxFilters.length > 0);
		}
	}

	public function syncEdgeMirrorsForSubState(subMembers:Array<FlxBasic>)
	{
		if (edgeMirrors != null)
		{
			var subCams:Array<FlxCamera> = (camOther != null) ? [camOther] : null;
			edgeMirrors.sync(this.members, subMembers, subCams);
			edgeMirrors.syncCameras();
		}
	}

	function ensureMobileCameraOnTop()
	{
		if (camMobile == null || paused || subState != null)
			return;
		var list = FlxG.cameras.list;
		if (camHitbox != null)
		{
			var wantHitIdx:Int = list.length - 2;
			if (wantHitIdx < 0) wantHitIdx = 0;
			if (list.length < 2 || list[list.length - 2] != camHitbox || list[list.length - 1] != camMobile)
			{
				FlxG.cameras.remove(camHitbox, false);
				FlxG.cameras.remove(camMobile, false);
				FlxG.cameras.add(camHitbox, false);
				FlxG.cameras.add(camMobile, false);
			}
		}
		else if (list.length > 0 && list[list.length - 1] != camMobile)
		{
			FlxG.cameras.remove(camMobile, false);
			FlxG.cameras.add(camMobile, false);
		}
	}

	// Health icon updaters
	public dynamic function updateIconsScale(elapsed:Float)
	{
		var decay = Math.exp(-elapsed * 9 * playbackRate);
		if (iconP1 != null && (iconP1.scale.x != 1.0 || !_iconP1Settled))
		{
			var mult = FlxMath.lerp(1, iconP1.scale.x, decay);
			if (Math.abs(mult - 1.0) < 0.0005)
			{
				iconP1.scale.set(1.0, 1.0);
				iconP1.updateHitbox();
				_iconP1Settled = true;
			}
			else
			{
				iconP1.scale.set(mult, mult);
				iconP1.updateHitbox();
				_iconP1Settled = false;
			}
		}

		if (iconP2 != null && (iconP2.scale.x != 1.0 || !_iconP2Settled))
		{
			var mult = FlxMath.lerp(1, iconP2.scale.x, decay);
			if (Math.abs(mult - 1.0) < 0.0005)
			{
				iconP2.scale.set(1.0, 1.0);
				iconP2.updateHitbox();
				_iconP2Settled = true;
			}
			else
			{
				iconP2.scale.set(mult, mult);
				iconP2.updateHitbox();
				_iconP2Settled = false;
			}
		}
	}

	public dynamic function updateIconsPosition()
	{
		var iconOffset = 26;
		var isVS:Bool = isVSliceSession();
		if (iconP1 != null && iconP1.autoUpdate)
		{
			iconP1.x = healthBar.barCenter + (150 * iconP1.scale.x - 150) / 2 - iconOffset;
			if (isVS)
				iconP1.y = healthBar.y - (Math.max(150.0, iconP1.height) / 2);
		}
		if (iconP2 != null && iconP2.autoUpdate)
		{
			if (isVS && iconP2.animation != null && iconP2.animation.exists('idle'))
				iconP2.x = healthBar.barCenter - (iconP2.width - iconOffset);
			else
				iconP2.x = healthBar.barCenter - (150 * iconP2.scale.x) / 2 - iconOffset * 2;
			if (isVS)
				iconP2.y = healthBar.y - (Math.max(150.0, iconP2.height) / 2);
		}
	}

	var iconsAnimations:Bool = true;
	function set_health(value:Float):Float // You can alter how icon animations work here
	{
		value = FlxMath.roundDecimal(value, 5); //Fix Float imprecision
		if (isOnlineMatch() && value < 0.2)
			value = 0.2; // anti-death floor in online (well above 0.05 so mod death scripts never trigger)
		if(!iconsAnimations || healthBar == null || !healthBar.enabled || healthBar.valueFunction == null)
		{
			health = value;
			return health;
		}

		// update health bar
		health = value;
		var newPercent:Null<Float> = FlxMath.remapToRange(FlxMath.bound(healthBar.valueFunction(), healthBar.bounds.min, healthBar.bounds.max), healthBar.bounds.min, healthBar.bounds.max, 0, 100);
		healthBar.percent = (newPercent != null ? newPercent : 0);

		if (iconP1 != null && iconP1.autoUpdate && iconP1.animation != null && iconP1.animation.curAnim != null
			&& !iconP1.animation.exists('losing') && iconP1.animation.curAnim.numFrames >= 2)
			iconP1.animation.curAnim.curFrame = (healthBar.percent < 20) ? 1 : 0; //If health is under 20%, change player icon to frame 1 (losing icon), otherwise, frame 0 (normal)
		if (iconP2 != null && iconP2.autoUpdate && iconP2.animation != null && iconP2.animation.curAnim != null
			&& !iconP2.animation.exists('losing') && iconP2.animation.curAnim.numFrames >= 2)
			iconP2.animation.curAnim.curFrame = (healthBar.percent > 80) ? 1 : 0; //If health is over 80%, change opponent icon to frame 1 (losing icon), otherwise, frame 0 (normal)
		return health;
	}

	static function stripNullCameras(arr:Array<flixel.FlxCamera>):Bool
	{
		if (arr == null || arr.length == 0) return false;
		var removed = false;
		var i:Int = arr.length - 1;
		while (i >= 0)
		{
			if (arr[i] == null)
			{
				arr.splice(i, 1);
				removed = true;
			}
			i--;
		}
		return removed;
	}

	@:access(flixel.FlxBasic)
	static function sanitizeGroupCameras(list:Array<flixel.FlxBasic>, depth:Int):Bool
	{
		if (list == null || depth > 2) return false;
		var removed = false;
		for (m in list)
		{
			if (m == null || !m.exists || !m.visible) continue;
			if (m._cameras != null && m._cameras.length > 0 && stripNullCameras(m._cameras))
				removed = true;
			if (depth < 2 && Std.isOfType(m, flixel.group.FlxTypedGroup))
			{
				if (sanitizeGroupCameras((cast m : flixel.group.FlxTypedGroup<flixel.FlxBasic>).members, depth + 1))
					removed = true;
			}
		}
		return removed;
	}

	@:access(flixel.FlxCamera)
	override public function draw()
	{
		backend.DebugTrace.markFirstPlayDraw();
		if (states.LoadingState.benchPxTest)
		{
			states.LoadingState.benchPxTest = false;
			Paths.runBenchPixelReadTest();
		}
		if (cne != null)
		{
			cne.draw(_superDraw);
			return;
		}
		stripNullCameras(flixel.FlxCamera._defaultCameras);
		try
		{
			super.draw();
		}
		catch (e:Dynamic)
		{
			var fixedDefault:Bool = stripNullCameras(flixel.FlxCamera._defaultCameras);
			var fixedMembers:Bool = sanitizeGroupCameras(members, 0);
			if (fixedDefault || fixedMembers)
				super.draw();
			else
				throw e;
		}
	}

	function openPauseMenu()
	{
		if (cne != null)
		{
			startingSong = cne.startingSong;
			endingSong = cne.endingSong;
			practiceMode = cne.practiceMode;
			cpuControlled = cne.botplay;
			if (!isOnlineMatch() && !cne.onBeforePause()) return;
			persistentUpdate = isOnlineMatch();
			persistentDraw = true;
			paused = !isOnlineMatch();
			openSubState(new PauseSubState());
			return;
		}
		if (isOnlineMatch())
		{
			persistentUpdate = true;
			persistentDraw = true;
			paused = false;
			openSubState(new PauseSubState());
			return;
		}

		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		persistentDraw = true;
		paused = true;

		if(FlxG.sound.music != null) {
			backend.DebugTrace.code('PS:PAUSE', 'cond=' + Math.floor(Conductor.songPosition) + ' mus=' + Math.floor(FlxG.sound.music.time) + ' play=' + FlxG.sound.music.playing);
			if (FlxG.sound.music.playing)
			{
				_prePauseMusicPosMs = Math.max(FlxG.sound.music.time, Math.max(0.0, Conductor.songPosition - Conductor.offset));
				_prePauseCondPos = Conductor.songPosition;
			}
			if (FlxG.sound.music.volume > 0.01)
				_prePauseMusicVol = FlxG.sound.music.volume;
			if (FlxG.sound.music.playing) FlxG.sound.music.pause();
			if (vocals != null && vocals.playing) vocals.pause();
			if (opponentVocals != null && opponentVocals.playing) opponentVocals.pause();
		}
		if (videoCutscene != null) videoCutscene.pause();
		if(!cpuControlled)
		{
			for (note in playerStrums)
				if(note.animation.curAnim != null && note.animation.curAnim.name != 'static')
				{
					note.playAnim('static');
					note.resetAnim = 0;
				}
		}
		openSubState(new PauseSubState());

		#if DISCORD_ALLOWED
		if(autoUpdateRPC)
		{
			var iconName:String = (cne != null && cne.iconP2 != null) ? cne.iconP2.curCharacter : (iconP2 != null ? iconP2.getCharacter() : 'face');
			DiscordClient.changePresence(detailsPausedText, formatDiscordSongState(SONG.song, storyDifficultyText), iconName);
		}
		#end
	}

	public function openChartEditor()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		chartingMode = true;
		paused = true;

		if (isCNESession() && cne != null && cne.SONG != null)
		{
			if (cne.inst != null) cne.inst.stop();
			if (cne.vocals != null) cne.vocals.pause();
			if (cne.strumLines != null && cne.strumLines.members != null)
			{
				for (sl in cne.strumLines.members)
					if (sl != null && sl.vocals != null) sl.vocals.pause();
			}
			var cneMod:String = backend.CNECompact.activeMod;
			var cneDiff:String = backend.CNECompact.difficulty;
			var cneVar:String = backend.CNECompact.variation;
			SONG = backend.CNECompact.toEditableSwagSong(cne.SONG, cneMod, cneDiff, cneVar);
			ChartingState.audioFallbackMod = cneMod;
			ChartingState.cneSourceChart = cne.SONG;
			ChartingState.cneSourceMod = cneMod;
			ChartingState.cneSourceDiff = cneDiff;
			ChartingState.cneSourceVar = cneVar;
			Song.chartPath = null;
			Song.loadedSongName = Paths.formatToSongPath(cne.curSong);
			isVSliceSongSession = false;
			backend.CNECompact.clearPendingSong();
		}
		else
		{
			ChartingState.clearCneSource();
		}

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Chart Editor", null, null, true);
		DiscordClient.resetClientID();
		#end

		var curSongKey:String = (SONG != null && SONG.song != null) ? Paths.formatToSongPath(SONG.song) : null;
		var restoreChartPos:Bool = (ChartingState.savedPlaytestTime != null && ChartingState.savedPlaytestSong != null && curSongKey == ChartingState.savedPlaytestSong);
		MusicBeatState.switchState(new ChartingState(!restoreChartPos));
	}

	public function openChartRecorder()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		chartingMode = true;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Chart Recorder", null, null, true);
		DiscordClient.resetClientID();
		#end

		MusicBeatState.switchState(new ChartRecorderState());
	}

	private function getCharacterEditorTarget(forPlayer:Bool = false):String
	{
		if (forPlayer)
		{
			if (boyfriend != null && boyfriend.curCharacter != null && boyfriend.curCharacter.length > 0)
				return boyfriend.curCharacter;
			return SONG.player1;
		}
		if(lastChangedCharacter != null && lastChangedCharacter.length > 0)
			return lastChangedCharacter;
		if(dad != null && dad.curCharacter != null && dad.curCharacter.length > 0)
			return dad.curCharacter;
		return SONG.player2;
	}

	public function openCharacterEditor(forPlayer:Bool = false)
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end
		MusicBeatState.switchState(new CharacterEditorState(getCharacterEditorTarget(forPlayer), true, forPlayer ? true : null));
	}

	public function openStageEditor()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		chartingMode = true;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		var ctx:states.editors.StageEditorState.StageEditorSongContext = {
			fromPlayState: true,
			bf: (boyfriend != null && boyfriend.curCharacter != null && boyfriend.curCharacter.length > 0) ? boyfriend.curCharacter : (SONG != null ? SONG.player1 : 'bf'),
			dad: (dad != null && dad.curCharacter != null && dad.curCharacter.length > 0) ? dad.curCharacter : (SONG != null ? SONG.player2 : 'dad'),
			gf: (gf != null && gf.curCharacter != null && gf.curCharacter.length > 0) ? gf.curCharacter : (SONG != null ? SONG.gfVersion : 'gf'),
			song: SONG,
			songMod: #if MODS_ALLOWED Mods.currentModDirectory #else '' #end
		};
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Stage Editor", curStage, null, true);
		#end
		MusicBeatState.switchState(new states.editors.StageEditorState(curStage, null, ctx));
	}

	public function openModchartEditor()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		chartingMode = true;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		var meta = backend.modchart.ModchartRuntime.pendingPlaytestMeta;
		var existingProj = (modchartRuntime != null && modchartRuntime.project != null)
			? backend.modchart.ModchartData.cloneProject(modchartRuntime.project)
			: (backend.modchart.ModchartRuntime.pendingPlaytestProject != null
				? backend.modchart.ModchartData.cloneProject(backend.modchart.ModchartRuntime.pendingPlaytestProject)
				: null);

		var ctx:states.editors.ModchartEditorState.ModchartEditorContext = {
			fromPlayState: !backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor,
			song: SONG,
			songName: (meta != null && meta.song != null && meta.song.length > 0) ? meta.song : (SONG != null ? Paths.formatToSongPath(SONG.song) : ''),
			difficulty: (meta != null && meta.difficulty != null && meta.difficulty.length > 0) ? meta.difficulty : Difficulty.getString(),
			modDir: (meta != null && meta.modDir != null) ? meta.modDir : #if MODS_ALLOWED Mods.currentModDirectory #else '' #end,
			startBeat: Math.max(0.0, curDecBeat),
			existingProject: existingProj
		};
		backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor = false;
		backend.modchart.ModchartRuntime.pendingPlaytestProject = null;
		backend.modchart.ModchartRuntime.pendingPlaytestMeta = null;
		backend.modchart.ModchartRuntime.pendingPlaytestStartMs = 0;
		startOnTime = 0;
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Modchart Editor", SONG != null ? SONG.song : '', null, true);
		#end
		MusicBeatState.switchState(new states.editors.ModchartEditorState(ctx));
	}

	public var isDead:Bool = false; //Don't mess with this on Lua!!!
	public var gameOverTimer:FlxTimer;
	public var inOnGameOver:Bool = false;
	function doDeathCheck(?skipHealthCheck:Bool = false) {
		if (_isWatchingReplay)
		{
			if (health < 0.05) health = 0.05;
			return false;
		}
		if (isOnlineMatch())
		{
			// total anti-death protection in online matches
			// so custom singleplayer death cutscenes/substates can never kill or restart a multiplayer match
			if (health < 0.2) health = 0.2;
			return false;
		}
		if (((skipHealthCheck && instakillOnMiss) || health <= 0) && !practiceMode && !isDead && gameOverTimer == null)
		{
			inOnGameOver = true;
			var ret:Dynamic = callOnScripts('onGameOver', null, true);
			inOnGameOver = false;
			if(ret != LuaUtils.Function_Stop)
			{
				FlxG.animationTimeScale = 1;
				boyfriend.stunned = true;
				deathCounter++;

				paused = true;
				canResync = false;
				canPause = false;
				#if VIDEOS_ALLOWED
				if(videoCutscene != null)
				{
					videoCutscene.destroy();
					videoCutscene = null;
				}
				#end

				persistentUpdate = false;
				persistentDraw = false;
				FlxTimer.globalManager.clear();
				FlxTween.globalManager.clear();
		// keep FlxG.camera filters intact
		if (camHUD != null) camHUD.setFilters([]);
		if (camOther != null) camOther.setFilters([]);
		if (FlxG.game != null) FlxG.game.setFilters([]);

				if(GameOverSubstate.deathDelay > 0)
				{
					gameOverTimer = new FlxTimer().start(GameOverSubstate.deathDelay, function(_)
					{
						if (vocals != null) vocals.stop();
						if (opponentVocals != null) opponentVocals.stop();
						if (FlxG.sound.music != null) FlxG.sound.music.stop();
						openSubState(new GameOverSubstate(boyfriend));
						gameOverTimer = null;
					});
				}
				else
				{
					if (vocals != null) vocals.stop();
					if (opponentVocals != null) opponentVocals.stop();
					if (FlxG.sound.music != null) FlxG.sound.music.stop();
					openSubState(new GameOverSubstate(boyfriend));
				}

				// MusicBeatState.switchState(new GameOverState(boyfriend.getScreenPosition().x, boyfriend.getScreenPosition().y));

				#if DISCORD_ALLOWED
				// Game Over doesn't get his its variable because it's only used here
				if(autoUpdateRPC)
				{
					var iconName:String = (cne != null && cne.iconP2 != null) ? cne.iconP2.curCharacter : (iconP2 != null ? iconP2.getCharacter() : 'face');
					DiscordClient.changePresence("Game Over - " + detailsText, formatDiscordSongState(SONG.song, storyDifficultyText), iconName);
				}
				#end
				isDead = true;
				return true;
			}
		}
		return false;
	}

	public function checkEventNote() {
		while(eventNotes.length > 0) {
			var leStrumTime:Float = eventNotes[0].strumTime;
			if(Conductor.songPosition < leStrumTime) {
				return;
			}

			var value1 = '';
			if(eventNotes[0].value1 != null)
				value1 = eventNotes[0].value1;

			var value2 = '';
			if(eventNotes[0].value2 != null)
				value2 = eventNotes[0].value2;

			triggerEvent(eventNotes[0].event, value1, value2, leStrumTime);
			eventNotes.shift();
		}
	}

	public function triggerEvent(eventName:String, value1:String, value2:String, strumTime:Float) {
		// ultra-safe FPS optimization: skip back-to-back identical camera follow pos calls from per-frame Lua onUpdate
		// scripts (avoids ~1,000 redundant Lua/HScript onEvent dispatches/sec on mid-range phones with zero visual change)
		if (eventName == 'Camera Follow Pos' && camFollow != null && isCameraOnForcedPos && vsliceCamFollowTween == null
			&& value1 != null && value2 != null && value1.length > 0 && value2.length > 0)
		{
			var cfX:Float = Std.parseFloat(value1);
			var cfY:Float = Std.parseFloat(value2);
			if (!Math.isNaN(cfX) && !Math.isNaN(cfY) && Math.abs(camFollow.x - cfX) < 0.01 && Math.abs(camFollow.y - cfY) < 0.01)
				return;
		}

		var flValue1:Null<Float> = Std.parseFloat(value1);
		var flValue2:Null<Float> = Std.parseFloat(value2);
		if(Math.isNaN(flValue1)) flValue1 = null;
		if(Math.isNaN(flValue2)) flValue2 = null;

		if (isNotesOnlyMode())
		{
			switch(eventName) {
				case 'Change Scroll Speed':
					if (songSpeedType != "constant")
					{
						if(flValue1 == null) flValue1 = 1;
						if(flValue2 == null) flValue2 = 0;

						var newValue:Float = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed') * flValue1;
						if(flValue2 <= 0)
							songSpeed = newValue;
						else
							songSpeedTween = FlxTween.tween(this, {songSpeed: newValue}, flValue2 / playbackRate, {ease: FlxEase.linear, onComplete:
								function (twn:FlxTween)
								{
									songSpeedTween = null;
								}
							});
					}

				case 'VSliceScrollSpeed':
					handleVSliceScrollSpeed(value1);

				case 'Play Sound':
					if(flValue2 == null) flValue2 = 1;
					FlxG.sound.play(Paths.sound(value1), flValue2);

				case 'Set Property':
					if (isNotesOnlySafeSetProperty(value1))
					{
						try
						{
							var trueValue:Dynamic = value2.trim();
							if (trueValue == 'true' || trueValue == 'false') trueValue = trueValue == 'true';
							else if (flValue2 != null) trueValue = flValue2;
							else trueValue = value2;

							var split:Array<String> = value1.split('.');
							if(split.length > 1) {
								LuaUtils.setVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1], trueValue);
							} else {
								LuaUtils.setVarInArray(this, value1, trueValue);
							}
						}
						catch(_:Dynamic) {}
					}

				default:
			}

			callOnScripts('onEvent', [eventName, value1, value2, strumTime]);
			return;
		}

		switch(eventName) {
			case 'Hey!':
				var value = 2;
				switch(value1.toLowerCase().trim()) {
					case 'bf' | 'boyfriend' | '0':
						value = 0;
					case 'gf' | 'girlfriend' | '1':
						value = 1;
				}

				if(flValue2 == null || flValue2 <= 0) flValue2 = 0.6;

				if(value != 0) {
					if(dad.curCharacter.startsWith('gf')) { //Tutorial GF is actually Dad! The GF is an imposter!! ding ding ding ding ding ding ding, dindinding, end my suffering
						dad.playAnim('cheer', true);
						dad.specialAnim = true;
						dad.heyTimer = flValue2;
					} else if (gf != null) {
						gf.playAnim('cheer', true);
						gf.specialAnim = true;
						gf.heyTimer = flValue2;
					}
				}
				if(value != 1) {
					boyfriend.playAnim('hey', true);
					boyfriend.specialAnim = true;
					boyfriend.heyTimer = flValue2;
				}

			case 'Set GF Speed':
				if(flValue1 == null || flValue1 < 1) flValue1 = 1;
				gfSpeed = Math.round(flValue1);

			case 'Add Camera Zoom':
				if(ClientPrefs.data.camZooms && FlxG.camera.zoom < 1.35) {
					if(flValue1 == null) flValue1 = 0.015;
					if(flValue2 == null) flValue2 = 0.03;

					FlxG.camera.zoom += flValue1;
					camHUD.zoom += flValue2;
				}

			case 'Uli Zooms':
				if(flValue1 != null)
				{
					if(value2 == null || value2.trim() == '')
					{
						defaultCamZoom = flValue1;
					}
					else if(flValue2 != null)
					{
						var dur:Float = flValue2 + 1;
						if(dur <= 0) dur = 0.01;
						FlxTween.cancelTweensOf(camGame, ['zoom']);
						FlxTween.tween(camGame, {zoom: flValue1}, dur, {
							ease: FlxEase.sineInOut,
							onComplete: function(twn:FlxTween) {
								defaultCamZoom = camGame.zoom;
							}
						});
					}
				}

			case 'Play Animation':
				//trace('Anim to play: ' + value1);
				var rawPlayTarget:String = (value2 != null) ? value2.trim() : '';
				var lowPlayTarget = rawPlayTarget.toLowerCase();
				var char:Character = null;
				var targetIsNamedProp = false;
				switch(lowPlayTarget) {
					case 'bf' | 'boyfriend' | 'player':
						char = boyfriend;
					case 'gf' | 'girlfriend':
						char = gf;
					case 'dad' | 'opponent' | '':
						char = dad;
					default:
						if (flValue2 != null && !Math.isNaN(flValue2))
						{
							switch(Math.round(flValue2)) {
								case 1: char = boyfriend;
								case 2: char = gf;
								default: char = dad;
							}
						}
						else if (backend.VSliceModCompat.isActive() && variables != null && variables.exists(rawPlayTarget))
						{
							targetIsNamedProp = true;
							var propObj:Dynamic = variables.get(rawPlayTarget);
							if (propObj != null && Std.isOfType(propObj, FlxSprite))
							{
								var propSpr:FlxSprite = cast propObj;
								if (propSpr.animation != null)
									propSpr.animation.play(value1, true);
							}
						}
						else
						{
							char = dad;
						}
				}

				if (!targetIsNamedProp && char != null)
				{
					if (!isOnlineMatch() || allowOnlineScriptCharAnim(char, value1, true))
					{
						var hadExact:Bool = char.hasAnimation(value1);
						char.playAnim(value1, true);
						var playedAnim:String = char.getAnimationName();
						if (hadExact || (playedAnim != null && !playedAnim.startsWith('idle') && !playedAnim.startsWith('dance')))
						{
							char.specialAnim = true;
		if (isOnlineMatch()) _onlineSpecialAnimSongPos.set(char, Conductor.songPosition);
						}
						if (isOnlineMatch() && playedAnim != null && playedAnim.length > 0)
							broadcastOnlineScriptCharAnim(char, playedAnim, true);
					}
				}

			case 'Camera Follow Pos':
				if(camFollow != null)
				{
					if(vsliceCamFollowTween != null)
					{
						vsliceCamFollowTween.cancel();
						vsliceCamFollowTween = null;
					}
					FlxG.camera.target = camFollow;
					isCameraOnForcedPos = false;
					if(flValue1 != null || flValue2 != null)
					{
						isCameraOnForcedPos = true;
						if(flValue1 == null) flValue1 = 0;
						if(flValue2 == null) flValue2 = 0;
						camFollow.x = flValue1;
						camFollow.y = flValue2;
					}
				}

			case 'Alt Idle Animation':
				var char:Character = dad;
				switch(value1.toLowerCase().trim()) {
					case 'gf' | 'girlfriend':
						char = gf;
					case 'boyfriend' | 'bf':
						char = boyfriend;
					default:
						var val:Int = Std.parseInt(value1);
						if(Math.isNaN(val)) val = 0;

						switch(val) {
							case 1: char = boyfriend;
							case 2: char = gf;
						}
				}

				if (char != null)
				{
					char.idleSuffix = value2;
					char.recalculateDanceIdle();
				}

			case 'Screen Shake':
				var valuesArray:Array<String> = [value1, value2];
				var targetsArray:Array<FlxCamera> = [camGame, camHUD];
				for (i in 0...targetsArray.length) {
					var split:Array<String> = valuesArray[i].split(',');
					var duration:Float = 0;
					var intensity:Float = 0;
					if(split[0] != null) duration = Std.parseFloat(split[0].trim());
					if(split[1] != null) intensity = Std.parseFloat(split[1].trim());
					if(Math.isNaN(duration)) duration = 0;
					if(Math.isNaN(intensity)) intensity = 0;

					if(duration > 0 && intensity != 0) {
						targetsArray[i].shake(intensity, duration);
					}
				}

case 'Change Character':
				var charType = 0;
				switch(value1.toLowerCase().trim()) {
					case 'gf' | 'girlfriend':
						charType = 2;
					case 'dad' | 'opponent':
						charType = 1;
					default:
						charType = Std.parseInt(value1);
						if(Math.isNaN(charType)) charType = 0;
				}

				switch(charType) {
					case 0:
						if (_onlineLockedBfChar != null || (isOnlineMatch() && online.OnlineManager.shouldBlockCharSwapForSide(true)))
						{
							if (value2 != null && value2.length > 0)
							{
								if (_onlineLockedBfChar != null)
								{
									var prevBfVirt:String = _onlineLockedBfChar.onlineVirtualCharacter;
									if (_onlineBfPosProxy == null && prevBfVirt != null && prevBfVirt.length > 0 && prevBfVirt != value2)
										applyOnlineVirtualCharacterAlignment(true, prevBfVirt, value2);
								}
								if (boyfriend != null) boyfriend.onlineVirtualCharacter = value2;
								lastChangedCharacter = value2;
								if (_onlineLockedBfChar != null && !boyfriendMap.exists(value2))
									boyfriendMap.set(value2, _onlineLockedBfChar);
								setOnScripts('boyfriendName', value2);
								if (isOnlineMatch() && _onlineExtraTrackCount > 0)
									syncOnlineExtraCharsSwap(true, value2);
							}
							else if (boyfriend != null)
								setOnScripts('boyfriendName', boyfriend.curCharacter);
							enforceOnlineLockedSkins();
						}
						else
						{
							if(boyfriend.curCharacter != value2) {
								if(!boyfriendMap.exists(value2)) {
									addCharacterToList(value2, charType);
								}

								var lastAlpha:Float = boyfriend.alpha;
								_charPreSwapVisible.set(boyfriend, boyfriend.visible);
								boyfriend.alpha = 0.00001;
								boyfriend.visible = false;
								boyfriend.active = false;
								boyfriend = boyfriendMap.get(value2);
								var forceHideBf:Bool = isNotesOnlyMode() || (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideBoyfriend);
								var nextVis:Bool = forceHideBf ? false : (_charPreSwapVisible.exists(boyfriend) ? _charPreSwapVisible.get(boyfriend) : true);
								boyfriend.alpha = lastAlpha;
								boyfriend.visible = nextVis;
								boyfriend.active = !forceHideBf;
								iconP1.changeIcon(boyfriend.healthIcon);
								lastChangedCharacter = boyfriend.curCharacter;
								if (isOnlineMatch() && _onlineExtraTrackCount > 0)
									syncOnlineExtraCharsSwap(true, boyfriend.curCharacter);
							}
							setOnScripts('boyfriendName', boyfriend.curCharacter);
						}

					case 1:
						if (isOnlineMatch() && (_onlineLockedDadChar != null || online.OnlineManager.shouldBlockCharSwapForSide(false)))
						{
							if (value2 != null && value2.length > 0)
							{
								if (_onlineLockedDadChar != null)
								{
									var prevDadVirt:String = _onlineLockedDadChar.onlineVirtualCharacter;
									if (_onlineDadPosProxy == null && prevDadVirt != null && prevDadVirt.length > 0 && prevDadVirt != value2)
										applyOnlineVirtualCharacterAlignment(false, prevDadVirt, value2);
								}
								if (dad != null) dad.onlineVirtualCharacter = value2;
								lastChangedCharacter = value2;
								if (_onlineLockedDadChar != null && !dadMap.exists(value2))
									dadMap.set(value2, _onlineLockedDadChar);
								setOnScripts('dadName', value2);
								if (isOnlineMatch() && _onlineExtraTrackCount > 0)
									syncOnlineExtraCharsSwap(false, value2);
							}
							else if (dad != null)
								setOnScripts('dadName', dad.curCharacter);
							enforceOnlineLockedSkins();
						}
						else
						{
							if(dad.curCharacter != value2) {
								if(!dadMap.exists(value2)) {
									addCharacterToList(value2, charType);
								}

								var wasGf = dad.curCharacter.startsWith('gf-') || dad.curCharacter == 'gf';
								var lastAlpha:Float = dad.alpha;
								_charPreSwapVisible.set(dad, dad.visible);
								dad.alpha = 0.00001;
								dad.visible = false;
								dad.active = false;
								dad = dadMap.get(value2);
								var forceHideDad:Bool = isNotesOnlyMode() || (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent);
								var nextVis:Bool = forceHideDad ? false : (_charPreSwapVisible.exists(dad) ? _charPreSwapVisible.get(dad) : true);
								if(!dad.curCharacter.startsWith('gf-') && dad.curCharacter != 'gf') {
									_autoHidGfForDad = false;
									if(wasGf && gf != null) {
										gf.visible = true;
										gf.active = true;
									}
								} else if(gf != null) {
									if (gf.visible) _autoHidGfForDad = true;
									gf.visible = false;
									gf.active = false;
								}
								dad.alpha = lastAlpha;
								dad.visible = nextVis;
								dad.active = !forceHideDad;
								iconP2.changeIcon(dad.healthIcon);
								lastChangedCharacter = dad.curCharacter;
								if (isOnlineMatch() && _onlineExtraTrackCount > 0)
									syncOnlineExtraCharsSwap(false, dad.curCharacter);
							}
							setOnScripts('dadName', dad.curCharacter);
						}

					case 2:
						if(gf != null)
						{
							var trimmedGf:String = value2 != null ? value2.trim().toLowerCase() : '';
							var revealAutoHiddenGf = (_autoHidGfForDad && trimmedGf.length > 0 && trimmedGf != 'nogf');
							if(gf.curCharacter != value2)
							{
								if(!gfMap.exists(value2)) {
									addCharacterToList(value2, charType);
								}

								var lastAlpha:Float = gf.alpha;
								var lastVis:Bool = revealAutoHiddenGf ? true : gf.visible;
								gf.alpha = 0.00001;
								gf.visible = false;
								gf.active = false;
								gf = gfMap.get(value2);
								gf.alpha = lastAlpha;
								gf.visible = lastVis;
								gf.active = lastVis;
								lastChangedCharacter = gf.curCharacter;
							}
							else if (revealAutoHiddenGf && !gf.visible)
							{
								gf.visible = true;
								gf.active = true;
							}
							_autoHidGfForDad = false;
							setOnScripts('gfName', gf.curCharacter);
						}
				}
				reloadHealthBarColors();

			case 'Change Scroll Speed':
				if (songSpeedType != "constant")
				{
					if(flValue1 == null) flValue1 = 1;
					if(flValue2 == null) flValue2 = 0;

					var newValue:Float = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed') * flValue1;
					if(flValue2 <= 0)
						songSpeed = newValue;
					else
						songSpeedTween = FlxTween.tween(this, {songSpeed: newValue}, flValue2 / playbackRate, {ease: FlxEase.linear, onComplete:
							function (twn:FlxTween)
							{
								songSpeedTween = null;
							}
						});
				}

			case 'Set Property':
				try
				{
					var trueValue:Dynamic = value2.trim();
					if (trueValue == 'true' || trueValue == 'false') trueValue = trueValue == 'true';
					else if (flValue2 != null) trueValue = flValue2;
					else trueValue = value2;

					var split:Array<String> = value1.split('.');
					if(split.length > 1) {
						LuaUtils.setVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1], trueValue);
					} else {
						LuaUtils.setVarInArray(this, value1, trueValue);
					}
				}
				catch(e:Dynamic)
				{
					var len:Int = e.message.indexOf('\n') + 1;
					if(len <= 0) len = e.message.length;
					#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
					addTextToDebug('ERROR ("Set Property" Event) - ' + e.message.substr(0, len), FlxColor.RED);
					#else
					FlxG.log.warn('ERROR ("Set Property" Event) - ' + e.message.substr(0, len));
					#end
				}

			case 'Play Sound':
				if(flValue2 == null) flValue2 = 1;
				FlxG.sound.play(Paths.sound(value1), flValue2);

			case 'Set Cam Zoom':
				if (flValue1 != null && flValue1 > 0)
				{
					defaultCamZoom = flValue1;
					vsliceZoomLastBase = flValue1;
				}

			case 'VSliceScrollSpeed':
				handleVSliceScrollSpeed(value1);

			case 'VSliceFocusCamera':
				handleVSliceFocusCamera(value1);
				handleVSliceCustomEvent('FocusCamera', value1, strumTime);

			case 'VSliceZoomCamera':
				handleVSliceZoomCamera(value1);
				handleVSliceCustomEvent('ZoomCamera', value1, strumTime);

			case 'VSliceCustomEvent':
				handleVSliceCustomEvent(value1, value2, strumTime);
		}

		stagesFunc(function(stage:BaseStage) stage.eventCalled(eventName, value1, value2, flValue1, flValue2, strumTime));
		callOnScripts('onEvent', [eventName, value1, value2, strumTime]);
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();
	}

	function handleVSliceScrollSpeed(rawJson:String)
	{
		if (songSpeedType == "constant") return;
		var data:Dynamic = parseVSliceEventJson(rawJson);
		if (data == null) return;
		var sc:Float = parseDynCamFloat(Reflect.field(data, 'scroll'), 1.0);
		if (sc <= 0.01) return;
		var isAbs:Bool = (Reflect.field(data, 'absolute') == true);
		var userMult:Float = ClientPrefs.getGameplaySetting('scrollspeed');
		var targetSpeed:Float = isAbs ? (sc * userMult) : (SONG.speed * userMult * sc);
		var durSteps:Float = parseDynCamFloat(Reflect.field(data, 'duration'), 4.0);
		var easeName:String = (Reflect.field(data, 'ease') != null) ? Std.string(Reflect.field(data, 'ease')).trim() : 'linear';
		var easeDir:String = (Reflect.field(data, 'easeDir') != null) ? Std.string(Reflect.field(data, 'easeDir')).trim() : 'In';
		var strumTarget:String = (Reflect.field(data, 'strumline') != null) ? Std.string(Reflect.field(data, 'strumline')).toLowerCase().trim() : 'both';

		// online fairness: keep both players on the slower (player/BF) speed instead of speeding up opponent only
		if (isOnlineMatch())
		{
			if (strumTarget == 'opponent' && targetSpeed > songSpeed)
				return;
			strumTarget = 'both';
		}

		var rate:Float = playbackRate > 0 ? playbackRate : 1.0;
		var durSec = (Conductor.stepCrochet * durSteps) / 1000.0 / rate;
		var isInstant = (easeName.toUpperCase() == 'INSTANT' || durSteps <= 0.0 || durSec <= 0.001);

		if (strumTarget == 'opponent')
		{
			if (_vsliceOppScrollSpeed <= 0.0) _vsliceOppScrollSpeed = songSpeed;
			if (_vsliceOppSpeedTween != null) { _vsliceOppSpeedTween.cancel(); _vsliceOppSpeedTween = null; }
			if (isInstant) _vsliceOppScrollSpeed = targetSpeed;
			else _vsliceOppSpeedTween = FlxTween.tween(this, {_vsliceOppScrollSpeed: targetSpeed}, durSec, {
				ease: resolveVSliceEase(easeName, easeDir),
				onComplete: function(_) { _vsliceOppSpeedTween = null; }
			});
			return;
		}
		if (strumTarget == 'player')
		{
			if (_vslicePlrScrollSpeed <= 0.0) _vslicePlrScrollSpeed = songSpeed;
			if (_vslicePlrSpeedTween != null) { _vslicePlrSpeedTween.cancel(); _vslicePlrSpeedTween = null; }
			if (isInstant) _vslicePlrScrollSpeed = targetSpeed;
			else _vslicePlrSpeedTween = FlxTween.tween(this, {_vslicePlrScrollSpeed: targetSpeed}, durSec, {
				ease: resolveVSliceEase(easeName, easeDir),
				onComplete: function(_) { _vslicePlrSpeedTween = null; }
			});
			return;
		}

		if (songSpeedTween != null) { songSpeedTween.cancel(); songSpeedTween = null; }
		if (_vsliceOppSpeedTween != null) { _vsliceOppSpeedTween.cancel(); _vsliceOppSpeedTween = null; }
		if (_vslicePlrSpeedTween != null) { _vslicePlrSpeedTween.cancel(); _vslicePlrSpeedTween = null; }
		_vsliceOppScrollSpeed = -1;
		_vslicePlrScrollSpeed = -1;
		if (isInstant)
		{
			songSpeed = targetSpeed;
			return;
		}
		songSpeedTween = FlxTween.tween(this, {songSpeed: targetSpeed}, durSec, {
			ease: resolveVSliceEase(easeName, easeDir),
			onComplete: function(_) { songSpeedTween = null; }
		});
	}

	function handleVSliceCustomEvent(eventKind:String, rawJson:String, ?strumTime:Float = 0.0)
	{
		if (!backend.VSliceModCompat.isActive() || eventKind == null || eventKind.length == 0) return;
		var valObj:Dynamic = {};
		if (rawJson != null && rawJson.length > 0)
		{
			try { valObj = haxe.Json.parse(rawJson); } catch (_:Dynamic) {}
		}
		var eventData = new backend.VSliceModCompat.VSliceEventData(valObj, eventKind, strumTime);
		var scriptEvent:Dynamic = {
			eventData: eventData
		};
		var handledByScript = false;
		#if HSCRIPT_ALLOWED
		if (hscriptArray != null)
		{
			for (script in hscriptArray)
			{
				if (script == null) continue;
				if (script.scriptedIds != null && script.scriptedIds.contains(eventKind) && script.exists('handleEvent'))
				{
					@:privateAccess
					if (!script._vsliceCountdownStartedDispatched)
					{
						script._vsliceCountdownStartedDispatched = true;
						if (script.exists('onCountdownStart'))
						{
							var lateCdEv:Dynamic = { eventCanceled: false, cancelled: false, cancel: function() {}, cancelEvent: function() {}, stopPropagation: function() {} };
							script.call('onCountdownStart', [lateCdEv]);
						}
					}
					script.call('handleEvent', [eventData]);
					handledByScript = true;
				}
				if (script.exists('onSongEvent'))
					script.call('onSongEvent', [scriptEvent]);
			}
		}
		#end
		if (!_vsliceEvtLogged.exists(eventKind))
		{
			_vsliceEvtLogged.set(eventKind, true);
			backend.DebugTrace.code('VS:EVT', eventKind + ' matched=' + handledByScript + ' t=' + Math.round(strumTime));
		}
		var v1:String = (valObj != null && Reflect.hasField(valObj, 'value1') && Reflect.field(valObj, 'value1') != null) ? Std.string(Reflect.field(valObj, 'value1')).trim() : '';
		var v2:String = (valObj != null && Reflect.hasField(valObj, 'value2') && Reflect.field(valObj, 'value2') != null) ? Std.string(Reflect.field(valObj, 'value2')).trim() : '';
		switch (eventKind)
		{
			case 'SetCameraBop':
				var bopRate:Float = parseDynCamFloat(valObj != null ? Reflect.field(valObj, 'rate') : null, 4.0);
				var bopOffset:Float = parseDynCamFloat(valObj != null ? Reflect.field(valObj, 'offset') : null, 0.0);
				var bopIntensity:Float = parseDynCamFloat(valObj != null ? Reflect.field(valObj, 'intensity') : null, 1.0);
				cameraZoomRate = bopRate;
				cameraZoomRateOffset = bopOffset;
				cameraBopIntensity = 0.015 * bopIntensity + 1.0;
				hudCameraZoomIntensity = 0.03 * bopIntensity;
				_vsliceBopRate = bopRate;
				_vsliceBopOffset = bopOffset;
				_vsliceBopIntensity = bopIntensity;
				_vsliceBopConfigured = true;
				_vsliceBopActive = (bopRate > 0.0 && Math.abs(bopIntensity) > 0.0001);
				if (_vsliceBopActive && startedCountdown)
					camZooming = true;
			case 'SetHealthIcon':
				if (valObj != null)
				{
					var chIdx:Int = Std.int(parseDynCamFloat(Reflect.field(valObj, 'char'), 0.0));
					var iconTarget:HealthIcon = (chIdx == 1) ? iconP2 : ((chIdx == 0) ? iconP1 : null);
					if (iconTarget != null)
						iconTarget.configure(valObj);
				}
			case 'SetTargetBopSpeed':
				if (valObj != null)
				{
					var tgtName:String = (Reflect.field(valObj, 'target') != null) ? Std.string(Reflect.field(valObj, 'target')).trim() : 'boyfriend';
					var rateVal:Float = parseDynCamFloat(Reflect.field(valObj, 'rate'), 2.0);
					var rateInt = Std.int(Math.max(0, Math.round(rateVal)));
					switch (tgtName.toLowerCase())
					{
						case 'boyfriend', 'bf', 'player': if (boyfriend != null) boyfriend.danceEveryNumBeats = rateInt;
						case 'dad', 'opponent': if (dad != null) dad.danceEveryNumBeats = rateInt;
						case 'girlfriend', 'gf': if (gf != null) gf.danceEveryNumBeats = rateInt;
						default:
					}
				}
			case 'SetCamZoom':
				var z:Float = Std.parseFloat(v1);
				if (!Math.isNaN(z) && z > 0)
				{
					defaultCamZoom = z;
					vsliceZoomLastBase = z;
				}
			case 'ForceUnmuteVocals':
				if (vocals != null) vocals.volume = 1;
				if (opponentVocals != null) opponentVocals.volume = 1;
			case 'ChangeGameOverCharacter':
				if (v1.length > 0) substates.GameOverSubstate.characterName = v1;
				if (v2.length > 0) substates.GameOverSubstate.deathSoundName = v2;
			case 'ChangeGameOverMusic':
				if (v1.length > 0) substates.GameOverSubstate.loopSoundName = v1;
				if (v2.length > 0) substates.GameOverSubstate.endSoundName = v2;
			case 'TweenBFNotesAlpha':
				if (!handledByScript && playerStrums != null)
				{
					var targetA:Float = Std.parseFloat(v1);
					var durA:Float = Std.parseFloat(v2);
					if (Math.isNaN(targetA)) targetA = 1.0;
					if (Math.isNaN(durA) || durA < 0) durA = 0.0;
					for (st in playerStrums.members)
					{
						if (st == null) continue;
						if (durA <= 0.001) st.alpha = targetA;
						else FlxTween.tween(st, {alpha: targetA}, durA);
					}
				}
			case 'TweenDadNotesAlpha':
				if (!handledByScript && opponentStrums != null)
				{
					var targetA:Float = Std.parseFloat(v1);
					var durA:Float = Std.parseFloat(v2);
					if (Math.isNaN(targetA)) targetA = 1.0;
					if (Math.isNaN(durA) || durA < 0) durA = 0.0;
					for (st in opponentStrums.members)
					{
						if (st == null) continue;
						if (durA <= 0.001) st.alpha = targetA;
						else FlxTween.tween(st, {alpha: targetA}, durA);
					}
				}
			default:
		}
	}

	public function moveCameraSection(?sec:Null<Int>) {
		if(sec == null) sec = curSection;
		if(sec < 0) sec = 0;

		if(SONG.notes[sec] == null) return;

		if (gf != null && (SONG.notes[sec].gfSection || SONG.notes[sec].gfCamera == true))
		{
			moveCameraToGirlfriend();
			callOnScripts('onMoveCamera', ['gf']);
			return;
		}

		var isDad = (SONG.notes[sec].mustHitSection != true);
		moveCamera(isDad);
		if (isDad)
			callOnScripts('onMoveCamera', ['dad']);
		else
			callOnScripts('onMoveCamera', ['boyfriend']);
	}
	
	public function moveCameraToGirlfriend()
	{
		if (gf != null && gf.vslicePositioned && gf.cameraFocusPoint != null)
		{
			camFollow.setPosition(gf.cameraFocusPoint.x, gf.cameraFocusPoint.y);
			tweenCamIn();
			return;
		}
		camFollow.setPosition(gf.getMidpoint().x, gf.getMidpoint().y);
		camFollow.x += gf.cameraPosition[0] + girlfriendCameraOffset[0];
		camFollow.y += gf.cameraPosition[1] + girlfriendCameraOffset[1];
		tweenCamIn();
	}

	inline function isDadCameraUnavailable():Bool
	{
		return dad == null || !dad.alive || isNotesOnlyMode()
			|| (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent);
	}

	var cameraTwn:FlxTween;
	public function moveCamera(isDad:Bool)
	{
		if (isDad && isDadCameraUnavailable() && boyfriend != null)
			isDad = false;

		if (gf != null && gf.vsliceNeneSpeaker != null)
			gf.vsliceNeneSpeaker.onFocus(isDad ? 1 : 0);
		if (_autoABot != null)
		{
			if (isDad) _autoABot.lookLeft();
			else _autoABot.lookRight();
		}

		if(isDad)
		{
			if(dad == null) return;
			if (dad.vslicePositioned && dad.cameraFocusPoint != null)
			{
				camFollow.setPosition(dad.cameraFocusPoint.x, dad.cameraFocusPoint.y);
			}
			else
			{
				camFollow.setPosition(dad.getMidpoint().x + 150, dad.getMidpoint().y - 100);
				camFollow.x += dad.cameraPosition[0] + opponentCameraOffset[0];
				camFollow.y += dad.cameraPosition[1] + opponentCameraOffset[1];
			}
			tweenCamIn();
		}
		else
		{
			if(boyfriend == null) return;
			if (boyfriend.vslicePositioned && boyfriend.cameraFocusPoint != null)
			{
				camFollow.setPosition(boyfriend.cameraFocusPoint.x, boyfriend.cameraFocusPoint.y);
			}
			else
			{
				camFollow.setPosition(boyfriend.getMidpoint().x - 100, boyfriend.getMidpoint().y - 100);
				if (boyfriend.isVSliceChar)
					camFollow.x += boyfriend.cameraPosition[0] + boyfriendCameraOffset[0];
				else
					camFollow.x -= boyfriend.cameraPosition[0] - boyfriendCameraOffset[0];
				camFollow.y += boyfriend.cameraPosition[1] + boyfriendCameraOffset[1];
			}

			if (songName == 'tutorial' && cameraTwn == null && FlxG.camera.zoom != 1)
			{
				cameraTwn = FlxTween.tween(FlxG.camera, {zoom: 1}, (Conductor.stepCrochet * 4 / 1000), {ease: FlxEase.elasticInOut, onComplete:
					function (twn:FlxTween)
					{
						cameraTwn = null;
					}
				});
			}
		}
	}

	public function tweenCamIn() {
		if (songName == 'tutorial' && cameraTwn == null && FlxG.camera.zoom != 1.3) {
			cameraTwn = FlxTween.tween(FlxG.camera, {zoom: 1.3}, (Conductor.stepCrochet * 4 / 1000), {ease: FlxEase.elasticInOut, onComplete:
				function (twn:FlxTween) {
					cameraTwn = null;
				}
			});
		}
	}

	function cancelVSliceCameraTweens()
	{
		if (vsliceCamFollowTween != null)
		{
			vsliceCamFollowTween.cancel();
			vsliceCamFollowTween = null;
		}
		if (vsliceCamZoomTween != null)
		{
			vsliceCamZoomTween.cancel();
			vsliceCamZoomTween = null;
		}
	}

	function applyInitialVSliceCameraEvents()
	{
		if (!backend.VSliceModCompat.isActive() || eventNotes == null || eventNotes.length == 0)
			return;

		var i = 0;
		var cutoff:Float = ClientPrefs.data.noteOffset + 5.0;
		while (i < eventNotes.length)
		{
			var ev:EventNote = eventNotes[i];
			if (ev == null || ev.strumTime > cutoff)
			{
				i++;
				continue;
			}
			if (ev.event == 'VSliceCustomEvent' && (ev.value1 == 'SetCameraBop' || ev.value1 == 'SetHealthIcon'))
			{
				handleVSliceCustomEvent(ev.value1, ev.value2, ev.strumTime);
				eventNotes.splice(i, 1);
				continue;
			}
			if (ev.event != 'VSliceFocusCamera' && ev.event != 'VSliceZoomCamera')
			{
				i++;
				continue;
			}

			var data:Dynamic = parseVSliceEventJson(ev.value1);
			var easeStr:String = (data != null && data.ease != null) ? Std.string(data.ease).toUpperCase().trim() : 'CLASSIC';
			var durSteps:Float = (data != null && data.duration != null) ? parseDynCamFloat(data.duration, 0.0) : 0.0;
			var isImmediate = (easeStr == 'INSTANT' || easeStr == 'CLASSIC' || durSteps <= 0.0);
			if (isImmediate)
			{
				if (ev.event == 'VSliceZoomCamera')
				{
					handleVSliceZoomCamera(ev.value1, true);
					handleVSliceCustomEvent('ZoomCamera', ev.value1, ev.strumTime);
				}
				else
				{
					handleVSliceFocusCamera(ev.value1, true);
					handleVSliceCustomEvent('FocusCamera', ev.value1, ev.strumTime);
				}
				eventNotes.splice(i, 1);
				continue;
			}
			i++;
		}
	}

	static function parseVSliceEventJson(raw:String):Dynamic
	{
		if (raw == null) return null;
		var trimmed = raw.trim();
		if (trimmed.length == 0 || trimmed.charAt(0) != '{') return null;
		try { return Json.parse(trimmed); } catch (_:Dynamic) { return null; }
	}

	static inline function parseDynCamFloat(v:Dynamic, fallback:Float):Float
	{
		if (v == null) return fallback;
		var f:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(f) ? fallback : f;
	}

	function resolveVSliceCharFocus(charIdx:Int):FlxPoint
	{
		if (charIdx == 1 && isDadCameraUnavailable() && boyfriend != null)
			charIdx = 0;
		var pt:FlxPoint = FlxPoint.get(0, 0);
		switch (charIdx)
		{
			case 0:
				if (boyfriend != null)
				{
					if (boyfriend.vslicePositioned && boyfriend.cameraFocusPoint != null)
					{
						pt.set(boyfriend.cameraFocusPoint.x, boyfriend.cameraFocusPoint.y);
					}
					else
					{
						var mid:FlxPoint = boyfriend.getMidpoint();
						pt.x = mid.x - 100.0 + (boyfriend.isVSliceChar
							? (boyfriend.cameraPosition[0] + boyfriendCameraOffset[0])
							: (-boyfriend.cameraPosition[0] + boyfriendCameraOffset[0]));
						pt.y = mid.y - 100.0 + boyfriend.cameraPosition[1] + boyfriendCameraOffset[1];
						mid.put();
					}
				}
			case 1:
				if (dad != null)
				{
					if (dad.vslicePositioned && dad.cameraFocusPoint != null)
					{
						pt.set(dad.cameraFocusPoint.x, dad.cameraFocusPoint.y);
					}
					else
					{
						var mid:FlxPoint = dad.getMidpoint();
						pt.x = mid.x + 150.0 + dad.cameraPosition[0] + opponentCameraOffset[0];
						pt.y = mid.y - 100.0 + dad.cameraPosition[1] + opponentCameraOffset[1];
						mid.put();
					}
				}
			case 2:
				if (gf != null)
				{
					if (gf.vslicePositioned && gf.cameraFocusPoint != null)
					{
						pt.set(gf.cameraFocusPoint.x, gf.cameraFocusPoint.y);
					}
					else
					{
						var mid:FlxPoint = gf.getMidpoint();
						pt.x = mid.x + gf.cameraPosition[0] + girlfriendCameraOffset[0];
						pt.y = mid.y + gf.cameraPosition[1] + girlfriendCameraOffset[1];
						mid.put();
					}
				}
		}
		return pt;
	}

	function handleVSliceFocusCamera(rawJson:String, forceInstant:Bool = false)
	{
		var data:Dynamic = parseVSliceEventJson(rawJson);
		if (data == null || camFollow == null) return;

		var ch:Int = (data.char != null) ? Std.int(parseDynCamFloat(data.char, 0.0)) : 0;
		var ox:Float = parseDynCamFloat(data.x, 0.0);
		var oy:Float = parseDynCamFloat(data.y, 0.0);
		var durSteps:Float = parseDynCamFloat(data.duration, 4.0);
		var easeName:String = (data.ease != null) ? Std.string(data.ease).trim() : 'CLASSIC';
		var easeDir:String = (data.easeDir != null) ? Std.string(data.easeDir).trim() : 'In';
		var easeUpper = easeName.toUpperCase();

		var basePt:FlxPoint = resolveVSliceCharFocus(ch);
		var tx:Float = (ch == -1) ? ox : (basePt.x + ox);
		var ty:Float = (ch == -1) ? oy : (basePt.y + oy);
		basePt.put();

		isCameraOnForcedPos = (ch == -1 || Math.abs(ox) > 0.01 || Math.abs(oy) > 0.01);
		if (gf != null && gf.vsliceNeneSpeaker != null)
			gf.vsliceNeneSpeaker.onFocus(ch);

		if (vsliceCamFollowTween != null)
		{
			vsliceCamFollowTween.cancel();
			vsliceCamFollowTween = null;
		}

		camFollow.setPosition(tx, ty);
		if (forceInstant || easeUpper == 'INSTANT')
		{
			FlxG.camera.target = camFollow;
			FlxG.camera.snapToTarget();
			return;
		}
		if (easeUpper == 'CLASSIC')
		{
			FlxG.camera.target = camFollow;
			return;
		}

		var rate:Float = playbackRate > 0 ? playbackRate : 1.0;
		var durSec = (Conductor.stepCrochet * durSteps) / 1000.0 / rate;
		if (durSec <= 0)
		{
			FlxG.camera.target = camFollow;
			FlxG.camera.snapToTarget();
			return;
		}

		FlxG.camera.target = null;
		var destX = tx - FlxG.camera.width * 0.5;
		var destY = ty - FlxG.camera.height * 0.5;
		vsliceCamFollowTween = FlxTween.tween(FlxG.camera.scroll, {x: destX, y: destY}, durSec, {
			ease: resolveVSliceEase(easeName, easeDir),
			onComplete: function(_)
			{
				vsliceCamFollowTween = null;
				if (!isDead)
					FlxG.camera.target = camFollow;
			}
		});
	}

	function handleVSliceZoomCamera(rawJson:String, forceInstant:Bool = false)
	{
		var data:Dynamic = parseVSliceEventJson(rawJson);
		if (data == null || data.zoom == null) return;

		var z:Float = parseDynCamFloat(data.zoom, 1.0);
		if (z <= 0) return;

		var modeStr:String = (data.mode != null) ? Std.string(data.mode).toLowerCase().trim() : 'direct';
		var isDirect = (modeStr == 'direct');
		var targetZoom:Float = z * (isDirect ? 1.0 : vsliceStageBaseZoom);

		var durSteps:Float = parseDynCamFloat(data.duration, 4.0);
		var easeName:String = (data.ease != null) ? Std.string(data.ease).trim() : 'linear';
		var easeDir:String = (data.easeDir != null) ? Std.string(data.easeDir).trim() : 'In';
		var easeUpper = easeName.toUpperCase();

		if (vsliceCamZoomTween != null)
		{
			vsliceCamZoomTween.cancel();
			vsliceCamZoomTween = null;
		}

		if (forceInstant || easeUpper == 'INSTANT' || durSteps <= 0)
		{
			defaultCamZoom = targetZoom;
			vsliceZoomLastBase = targetZoom;
			vsliceZoomHelper.val = targetZoom;
			FlxG.camera.zoom = targetZoom;
			return;
		}

		var rate:Float = playbackRate > 0 ? playbackRate : 1.0;
		var durSec = (Conductor.stepCrochet * durSteps) / 1000.0 / rate;
		if (durSec <= 0)
		{
			defaultCamZoom = targetZoom;
			vsliceZoomLastBase = targetZoom;
			vsliceZoomHelper.val = targetZoom;
			FlxG.camera.zoom = targetZoom;
			return;
		}

		vsliceZoomLastBase = defaultCamZoom;
		vsliceZoomHelper.val = defaultCamZoom;
		vsliceCamZoomTween = FlxTween.tween(vsliceZoomHelper, {val: targetZoom}, durSec, {
			ease: resolveVSliceEase(easeName, easeDir),
			onUpdate: function(_)
			{
				if (_vsliceBopConfigured)
				{
					vsliceZoomLastBase = vsliceZoomHelper.val;
					defaultCamZoom = vsliceZoomHelper.val;
					FlxG.camera.zoom = vsliceZoomHelper.val * cameraBopMultiplier;
				}
				else
				{
					var bopDelta = Math.max(0.0, FlxG.camera.zoom - vsliceZoomLastBase);
					vsliceZoomLastBase = vsliceZoomHelper.val;
					defaultCamZoom = vsliceZoomHelper.val;
					FlxG.camera.zoom = vsliceZoomHelper.val + bopDelta;
				}
			},
			onComplete: function(_)
			{
				vsliceCamZoomTween = null;
				defaultCamZoom = targetZoom;
				vsliceZoomLastBase = targetZoom;
			}
		});
	}

	static function resolveVSliceEase(easeName:String, easeDir:String):Float->Float
	{
		var e:String = (easeName != null ? easeName : 'linear').toLowerCase().trim();
		var d:String = (easeDir != null ? easeDir : 'out').toLowerCase().trim();
		if (e == 'linear' || e == 'instant' || e == 'classic') return FlxEase.linear;
		if (e == 'cubic') e = 'cube';

		switch (e)
		{
			case 'quad': return switch (d) { case 'in': FlxEase.quadIn; case 'inout': FlxEase.quadInOut; default: FlxEase.quadOut; };
			case 'cube': return switch (d) { case 'in': FlxEase.cubeIn; case 'inout': FlxEase.cubeInOut; default: FlxEase.cubeOut; };
			case 'quart': return switch (d) { case 'in': FlxEase.quartIn; case 'inout': FlxEase.quartInOut; default: FlxEase.quartOut; };
			case 'quint': return switch (d) { case 'in': FlxEase.quintIn; case 'inout': FlxEase.quintInOut; default: FlxEase.quintOut; };
			case 'sine': return switch (d) { case 'in': FlxEase.sineIn; case 'inout': FlxEase.sineInOut; default: FlxEase.sineOut; };
			case 'circ': return switch (d) { case 'in': FlxEase.circIn; case 'inout': FlxEase.circInOut; default: FlxEase.circOut; };
			case 'expo': return switch (d) { case 'in': FlxEase.expoIn; case 'inout': FlxEase.expoInOut; default: FlxEase.expoOut; };
			case 'elastic': return switch (d) { case 'in': FlxEase.elasticIn; case 'inout': FlxEase.elasticInOut; default: FlxEase.elasticOut; };
			case 'back': return switch (d) { case 'in': FlxEase.backIn; case 'inout': FlxEase.backInOut; default: FlxEase.backOut; };
			case 'bounce': return switch (d) { case 'in': FlxEase.bounceIn; case 'inout': FlxEase.bounceInOut; default: FlxEase.bounceOut; };
			case 'smoothstep': return switch (d) { case 'in': FlxEase.smoothStepIn; case 'inout': FlxEase.smoothStepInOut; default: FlxEase.smoothStepOut; };
			case 'smootherstep': return switch (d) { case 'in': FlxEase.smootherStepIn; case 'inout': FlxEase.smootherStepInOut; default: FlxEase.smootherStepOut; };
		}
		return switch (e)
		{
			case 'smoothstepin': FlxEase.smoothStepIn;
			case 'smoothstepout': FlxEase.smoothStepOut;
			case 'smoothstepinout': FlxEase.smoothStepInOut;
			case 'smootherstepin': FlxEase.smootherStepIn;
			case 'smootherstepout': FlxEase.smootherStepOut;
			case 'smootherstepinout': FlxEase.smootherStepInOut;
			case 'expoin': FlxEase.expoIn;
			case 'expoout': FlxEase.expoOut;
			case 'expoinout': FlxEase.expoInOut;
			case 'quadin': FlxEase.quadIn;
			case 'quadout': FlxEase.quadOut;
			case 'quadinout': FlxEase.quadInOut;
			case 'cubein', 'cubicin': FlxEase.cubeIn;
			case 'cubeout', 'cubicout': FlxEase.cubeOut;
			case 'cubeinout', 'cubicinout': FlxEase.cubeInOut;
			case 'quartin': FlxEase.quartIn;
			case 'quartout': FlxEase.quartOut;
			case 'quartinout': FlxEase.quartInOut;
			case 'sinein': FlxEase.sineIn;
			case 'sineout': FlxEase.sineOut;
			case 'sineinout': FlxEase.sineInOut;
			case 'circin': FlxEase.circIn;
			case 'circout': FlxEase.circOut;
			case 'circinout': FlxEase.circInOut;
			default: FlxEase.linear;
		}
	}

	public function finishSong(?ignoreNoteOffset:Bool = false)
	{
		updateTime = false;
		FlxG.sound.music.volume = 0;

		vocals.volume = 0;
		vocals.pause();
		opponentVocals.volume = 0;
		opponentVocals.pause();

		if(ClientPrefs.data.noteOffset <= 0 || ignoreNoteOffset) {
			endCallback();
		} else {
			finishTimer = new FlxTimer().start(ClientPrefs.data.noteOffset / 1000, function(tmr:FlxTimer) {
				endCallback();
			});
		}
	}

public var transitioning = false;
	public function endSong()
	{
		//Should kill you if you tried to cheat
		if(!startingSong)
		{
			notes.forEachAlive(function(daNote:Note)
			{
				if(daNote.strumTime < songLength - Conductor.safeZoneOffset)
					health -= 0.05 * healthLoss;
			});
			for (daNote in unspawnNotes)
			{
				if(daNote != null && daNote.strumTime < songLength - Conductor.safeZoneOffset)
					health -= 0.05 * healthLoss;
			}

			if(doDeathCheck()) {
				return false;
			}
		}

		timeBar.visible = false;
		timeTxt.visible = false;
		canPause = false;
		endingSong = true;
		camZooming = false;
		inCutscene = false;
		updateTime = false;

		deathCounter = 0;
		seenCutscene = false;

		_endingVideoReentryBlocked = false;
		if (backend.VSliceModCompat.isActive())
		{
			var songEndEv:Dynamic = { cancelled: false, cancel: function():Void {}, cancelEvent: function():Void {} };
			songEndEv.cancel = function():Void { songEndEv.cancelled = true; };
			songEndEv.cancelEvent = songEndEv.cancel;
			_inEndSong = true;
			callOnHScript('onSongEnd', [songEndEv]);
			_inEndSong = false;
			if (songEndEv.cancelled && !isOnlineMatch() && !_endingVideoReentryBlocked)
				return false;
		}

		#if ACHIEVEMENTS_ALLOWED
		var weekNoMiss = WeekData.getWeekFileName() + '_nomiss';
		checkForAchievement([weekNoMiss, 'ur_bad', 'ur_good', 'hype', 'two_keys', 'toastie' #if BASE_GAME_FILES, 'debugger' #end]);
		#end

		_inEndSong = true;
		var ret:Dynamic = callOnScripts('onEndSong', null, true);
		_inEndSong = false;
		if (isOnlineMatch() && !transitioning)
		{
			if (!_onlineEndedSent)
			{
				_onlineEndedSent = true;
				_onlineWaitEndElapsed = 0;
				_onlineWaitLastSec = 30;
				var accPct:Float = Math.isNaN(ratingPercent) ? 0.0 : (ratingPercent * 100.0);
				var sicks:Int = ratingsData.length > 0 ? ratingsData[0].hits : 0;
				var goods:Int = ratingsData.length > 1 ? ratingsData[1].hits : 0;
				var bads:Int = ratingsData.length > 2 ? ratingsData[2].hits : 0;
				var shits:Int = ratingsData.length > 3 ? ratingsData[3].hits : 0;
				online.OnlineManager.sendPlayerEnded(songScore, songMisses, accPct, sicks, goods, bads, shits, onlineMaxCombo, ratingFC);
				if (online.competitive.CompetitiveReplay.activeRecorder != null)
				{
					try
					{
						online.competitive.CompetitiveReplay.activeRecorder.finalizeAndSubmit(
							songScore,
							ratingPercent,
							sicks,
							goods,
							bads,
							shits,
							songMisses,
							onlineMaxCombo,
							totalNotesHit,
							1.0,
							true,
							cpuControlled
						);
					}
					catch (_:Dynamic) {}
					online.competitive.CompetitiveReplay.activeRecorder = null;
				}
				setOnlineWaitFinished(30);
			}
			return true;
		}
		if((ret != LuaUtils.Function_Stop || _endingVideoReentryBlocked) && !transitioning)
		{
			var songSicks:Int = ratingsData.length > 0 ? ratingsData[0].hits : 0;
			var songGoods:Int = ratingsData.length > 1 ? ratingsData[1].hits : 0;
			var songBads:Int = ratingsData.length > 2 ? ratingsData[2].hits : 0;
			var songShits:Int = ratingsData.length > 3 ? ratingsData[3].hits : 0;
			var prevSongBest = 0;
			var prevWeekBest = 0;
			var validEndSongScore = !practiceMode && !cpuControlled && !ClientPrefs.getGameplaySetting('practice') && !ClientPrefs.getGameplaySetting('botplay') && !chartingMode;
			#if !switch
			prevSongBest = Highscore.getScore(Song.loadedSongName, storyDifficulty);
			if (isStoryMode)
				prevWeekBest = Highscore.getWeekScore(WeekData.getWeekFileName(), storyDifficulty);
			if (validEndSongScore)
			{
				var percent:Float = ratingPercent;
				if(Math.isNaN(percent)) percent = 0;
				Highscore.saveScore(Song.loadedSongName, songScore, storyDifficulty, percent);
				var totalJudged:Int = songHits + songMisses;
				if (totalJudged > 0)
				{
					var earnedRank:String = cast substates.ResultsSubState.calculateRank(songSicks, songGoods, songBads, songShits, songMisses, totalJudged);
					Highscore.saveRank(Song.loadedSongName, earnedRank, storyDifficulty);
				}
			}
			#end
			playbackRate = 1;

			if (chartingMode)
			{
				if (backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor)
					openModchartEditor();
				else if (fromChartRecorder)
					openChartRecorder();
				else
					openChartEditor();
				return false;
			}

			var resCharKey:Null<String> = (ClientPrefs.data.resultsScreen && !isOnlineMatch() && !online.OnlineManager.isInMatch())
				? substates.ResultsSubState.resolvePlayableResultChar(
					boyfriend != null ? boyfriend.curCharacter : (SONG != null ? SONG.player1 : ''),
					boyfriend != null ? boyfriend.healthIcon : null
				)
				: null;

			if (isStoryMode)
			{
				campaignScore += songScore;
				campaignMisses += songMisses;
				campaignSicks += songSicks;
				campaignGoods += songGoods;
				campaignBads += songBads;
				campaignShits += songShits;
				campaignTotalNotesHit += songHits;
				if (onlineMaxCombo > campaignMaxCombo) campaignMaxCombo = onlineMaxCombo;

				storyPlaylist.remove(storyPlaylist[0]);

				if (storyPlaylist.length <= 0)
				{
					#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end
					canResync = false;

					var validWeekScore = !ClientPrefs.getGameplaySetting('practice') && !ClientPrefs.getGameplaySetting('botplay');
					if(validWeekScore) {
						StoryMenuState.weekCompleted.set(WeekData.weeksList[storyWeek], true);
						Highscore.saveWeekScore(WeekData.getWeekFileName(), campaignScore, storyDifficulty);

						FlxG.save.data.weekCompleted = StoryMenuState.weekCompleted;
						FlxG.save.flush();
					}
					changedDifficulty = false;

					var exitStory = function():Void
					{
						if (!substates.StickerTransitionSubState.tryStartTransition(this, function():flixel.FlxState {
							Mods.loadTopMod();
							Paths.playMenuMusic();
							return new StoryMenuState();
						}))
						{
							Mods.loadTopMod();
							Paths.playMenuMusic();
							MusicBeatState.switchState(new StoryMenuState());
						}
					};

					if (resCharKey != null)
					{
						var curWeek = WeekData.getCurrentWeek();
						var weekTitle:String = (curWeek != null && curWeek.storyName != null && curWeek.storyName.trim().length > 0)
							? curWeek.storyName
							: (SONG != null ? SONG.song : 'WEEK');
						var totalNotesWeek:Int = campaignTotalNotesHit + campaignMisses;
						var storyResultsParams:substates.ResultsSubState.ResultsSubStateParams = {
							storyMode: true,
							title: weekTitle,
							difficultyName: Difficulty.getString(),
							characterKey: resCharKey,
							score: campaignScore,
							isNewHighscore: validWeekScore && campaignScore > prevWeekBest && campaignScore > 0,
							sicks: campaignSicks,
							goods: campaignGoods,
							bads: campaignBads,
							shits: campaignShits,
							missed: campaignMisses,
							maxCombo: campaignMaxCombo,
							totalNotesHit: campaignTotalNotesHit,
							totalNotes: totalNotesWeek
						};
						playResultsCenterTransition(function()
						{
							persistentUpdate = false;
							persistentDraw = true;
							paused = true;
							openSubState(new substates.ResultsSubState(storyResultsParams, exitStory));
						});
					}
					else
					{
						exitStory();
					}
				}
				else
				{
					var difficulty:String = Difficulty.getFilePath();

					trace('LOADING NEXT SONG');
					trace(Paths.formatToSongPath(PlayState.storyPlaylist[0]) + difficulty);

					FlxTransitionableState.skipNextTransIn = true;
					FlxTransitionableState.skipNextTransOut = true;
					prevCamFollow = camFollow;

					Song.loadFromJson(PlayState.storyPlaylist[0] + difficulty, PlayState.storyPlaylist[0]);
					FlxG.sound.music.stop();

					canResync = false;
					LoadingState.prepareToSong(false);
					LoadingState.loadAndSwitchState(new PlayState(), false, false);
				}
			}
			else
			{
				trace('WENT BACK TO FREEPLAY??');
				#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end

				canResync = false;
				changedDifficulty = false;
				var exitFreeplay = function():Void
				{
					if (!substates.StickerTransitionSubState.tryStartTransition(this, function():flixel.FlxState {
						Mods.loadTopMod();
						Paths.playMenuMusic();
						return new FreeplayState();
					}))
					{
						Mods.loadTopMod();
						Paths.playMenuMusic();
						LoadingState.loadFreeplay();
					}
				};

				if (_isWatchingReplay)
				{
					online.competitive.CompetitiveReplay.activePlayer = null;
					online.competitive.CompetitiveReplay.activeReplayData = null;
					var hubRet = online.states.OnlineHubState.consumeReplayReturnState();
					if (hubRet != null)
					{
						if (!substates.StickerTransitionSubState.tryStartTransition(this, function():flixel.FlxState {
							Mods.loadTopMod();
							Paths.playMenuMusic();
							return hubRet;
						}))
						{
							Mods.loadTopMod();
							Paths.playMenuMusic();
							MusicBeatState.switchState(hubRet);
						}
					}
					else
						exitFreeplay();
				}
				else if (resCharKey != null)
				{
					var submittedPopup:online.competitive.CompetitiveClient.PendingRankPopup = null;
					if (online.competitive.CompetitiveReplay.activeRecorder != null)
					{
						try
						{
							submittedPopup = online.competitive.CompetitiveReplay.activeRecorder.finalizeAndSubmit(
								songScore,
								ratingPercent,
								songSicks,
								songGoods,
								songBads,
								songShits,
								songMisses,
								onlineMaxCombo,
								totalNotesHit,
								playbackRate,
								true
							);
						}
						catch (_:Dynamic) {}
						online.competitive.CompetitiveReplay.activeRecorder = null;
					}
					var validSongScore = !ClientPrefs.getGameplaySetting('practice') && !ClientPrefs.getGameplaySetting('botplay') && !cpuControlled;
					var songResultsParams:substates.ResultsSubState.ResultsSubStateParams = {
						storyMode: false,
						title: SONG != null ? SONG.song : Song.loadedSongName,
						difficultyName: Difficulty.getString(),
						characterKey: resCharKey,
						score: songScore,
						isNewHighscore: validSongScore && songScore > prevSongBest && songScore > 0,
						sicks: songSicks,
						goods: songGoods,
						bads: songBads,
						shits: songShits,
						missed: songMisses,
						maxCombo: onlineMaxCombo,
						totalNotesHit: songHits,
						totalNotes: songHits + songMisses,
						rankPopup: submittedPopup
					};
					playResultsCenterTransition(function()
					{
						persistentUpdate = false;
						persistentDraw = true;
						paused = true;
						openSubState(new substates.ResultsSubState(songResultsParams, exitFreeplay));
					});
				}
				else
				{
					if (online.competitive.CompetitiveReplay.activeRecorder != null)
					{
						try
						{
							online.competitive.CompetitiveReplay.activeRecorder.finalizeAndSubmit(
								songScore,
								ratingPercent,
								songSicks,
								songGoods,
								songBads,
								songShits,
								songMisses,
								onlineMaxCombo,
								totalNotesHit,
								playbackRate,
								true
							);
						}
						catch (_:Dynamic) {}
						online.competitive.CompetitiveReplay.activeRecorder = null;
					}
					exitFreeplay();
				}
			}
			transitioning = true;
		}
		return true;
	}

	function playResultsCenterTransition(onDone:Void->Void)
	{
		canPause = false;
		endingSong = true;
		camZooming = false;
		isCameraOnForcedPos = true;
		cancelVSliceCameraTweens();
		if (camFollow != null) FlxTween.cancelTweensOf(camFollow);
		if (camGame != null) FlxTween.cancelTweensOf(camGame);

		var centerX:Float = (camFollow != null) ? camFollow.x : 640;
		var centerY:Float = (camFollow != null) ? camFollow.y : 360;
		if (gf != null && gf.visible)
		{
			var mp = gf.getMidpoint();
			centerX = mp.x + 20;
			centerY = mp.y - 60;
			mp.put();
			if (gf.hasAnimation('cheer')) gf.playAnim('cheer', true);
		}
		else if (dad != null && boyfriend != null)
		{
			var mp1 = dad.getMidpoint();
			var mp2 = boyfriend.getMidpoint();
			centerX = (mp1.x + mp2.x) * 0.5;
			centerY = (mp1.y + mp2.y) * 0.5 - 40;
			mp1.put();
			mp2.put();
			if (boyfriend.hasAnimation('hey')) boyfriend.playAnim('hey', true);
		}
		else if (boyfriend != null)
		{
			var mp = boyfriend.getMidpoint();
			centerX = mp.x;
			centerY = mp.y - 40;
			mp.put();
			if (boyfriend.hasAnimation('hey')) boyfriend.playAnim('hey', true);
		}

		if (camFollow != null)
		{
			FlxG.camera.followLerp = 1.0;
			FlxTween.tween(camFollow, {x: centerX, y: centerY}, 0.62, {ease: FlxEase.quartOut});
		}
		if (camGame != null)
		{
			var targetZoom = Math.max(0.5, defaultCamZoom * 1.08);
			FlxTween.tween(camGame, {zoom: targetZoom}, 0.62, {ease: FlxEase.quartOut});
		}

		var hudCams:Array<FlxCamera> = [camHUD, camOther, camFairNotes, camHitbox, camMobile];
		for (c in hudCams)
		{
			if (c != null && c.alpha > 0)
				FlxTween.tween(c, {alpha: 0}, 0.45, {ease: FlxEase.quadOut});
		}

		var fadeCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		fadeCam.bgColor = FlxColor.TRANSPARENT;
		FlxG.cameras.add(fadeCam, false);
		var curtain = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF000000);
		curtain.scale.set(FlxG.width, FlxG.height);
		curtain.updateHitbox();
		curtain.alpha = 0;
		curtain.scrollFactor.set();
		curtain.cameras = [fadeCam];
		add(curtain);

		FlxTween.tween(curtain, {alpha: 1}, 0.62, {
			ease: FlxEase.quadInOut,
			onComplete: _ -> {
				remove(curtain, true);
				curtain.destroy();
				FlxG.cameras.remove(fadeCam, true);
				if (onDone != null) onDone();
			}
		});
	}

	public function KillNotes() {
		while(notes.length > 0) {
			var daNote:Note = notes.members[0];
			daNote.active = false;
			daNote.visible = false;
			invalidateNote(daNote);
		}
		for (daNote in unspawnNotes)
		{
			if (daNote != null)
			{
				daNote.kill();
				daNote.destroy();
			}
		}
		unspawnNotes = [];
		eventNotes = [];
		clearVSliceSustains();
	}

	function clearVSliceSustains()
	{
		if (vsliceSustainTrails != null)
		{
			for (tr in vsliceSustainTrails.members)
				if (tr != null && tr.alive) tr.kill();
		}
		if (vsliceHoldCovers != null)
		{
			for (cov in vsliceHoldCovers.members)
				if (cov != null && cov.alive) cov.kill();
		}
	}

	function onVSliceHoldStart(trail:VSliceSustainTrail, isPlayer:Bool)
	{
		if (trail == null || !trail.alive) return;
		trail.hitNote = true;
		trail.missedNote = false;
		trail.droppedMidHold = false;
		trail.sustainLength = Math.min(trail.fullSustainLength, (trail.strumTime + trail.fullSustainLength) - Conductor.songPosition);

		if (vsliceHoldCovers == null || !vsliceHoldCovers.visible || trail.targetStrum == null) return;
		if (backend.VSliceModCompat.isActive())
		{
			var vsSt = backend.VSliceModCompat.getActiveNoteStyleAssets();
			if (vsSt != null && vsSt.holdCoverDisabled == true) return;
		}
		var isLocalHold:Bool = (trail.parentNote != null) ? isLocalNote(trail.parentNote) : isPlayer;
		if (!isLocalHold && !isLocalCoopOppActive() && (!trail.targetStrum.visible || isVSliceMobile())) return;

		if (trail.cover != null && trail.cover.alive)
			trail.cover.kill();

		var cov:VSliceHoldCover = vsliceHoldCovers.recycle(VSliceHoldCover);
		var tracked:Float = (trail.parentNote != null) ? trail.parentNote.trackedScale : backend.ManiaUtil.getStrumScale(backend.ManiaUtil.getMania(SONG), isPixelStage);
		cov.startFor(trail.targetStrum, trail.colorDirection, tracked, trail.holdCoverTint);
		var covCams:Array<FlxCamera> = resolveVSliceTargetCameras(trail.parentNote, trail.targetStrum);
		syncVSliceObjCameras(cov, covCams);
		cov.scrollFactor.copyFrom(trail.targetStrum.scrollFactor);
		trail.cover = cov;
	}

	@:access(flixel.FlxBasic)
	function resolveVSliceTargetCameras(parentNote:Note, strum:StrumNote):Array<FlxCamera>
	{
		if (parentNote != null && parentNote.exists && parentNote._cameras != null && parentNote._cameras.length > 0)
			return parentNote._cameras;
		if (strum != null && strum._cameras != null && strum._cameras.length > 0)
			return strum._cameras;
		if (camHUD != null)
		{
			if (_camHudArr == null || _camHudArr[0] != camHUD) _camHudArr = [camHUD];
			return _camHudArr;
		}
		return null;
	}

	@:access(flixel.FlxBasic)
	static function syncVSliceObjCameras(obj:flixel.FlxBasic, targetCams:Array<FlxCamera>)
	{
		if (obj == null || targetCams == null || targetCams.length == 0) return;
		var cur:Array<FlxCamera> = obj._cameras;
		var same:Bool = (cur != null && cur.length == targetCams.length);
		if (same)
		{
			for (i in 0...cur.length)
			{
				if (cur[i] != targetCams[i]) { same = false; break; }
			}
		}
		if (!same)
			obj.cameras = targetCams.copy();
	}

	function fallbackTrailToPsychSustains(trail:VSliceSustainTrail)
	{
		backend.DebugTrace.code('ERR:SUS_FB', 'song=' + (SONG != null ? SONG.song : '?') + ' t=' + (trail != null ? Std.string(trail.strumTime) : '?'));
		if (trail == null) return;
		var p:Note = trail.parentNote;
		if (p != null)
		{
			p.vsliceTrail = null;
			if (p.tail != null)
			{
				for (s in p.tail)
				{
					if (s != null && s.exists)
					{
						s.vsliceTrail = null;
						s.visible = !isVSliceMobile() || isLocalNote(s);
					}
				}
			}
		}
		if (trail.cover != null && trail.cover.alive)
		{
			trail.cover.kill();
			trail.cover = null;
		}
		trail.kill();
	}

	function shouldFallbackTrailToLuaNote(trail:VSliceSustainTrail):Bool
	{
		var p:Note = trail != null ? trail.parentNote : null;
		if (p == null) return false;
		var strum:StrumNote = trail.targetStrum;
		if (strum == null)
		{
			var grp = trail.mustPress ? playerStrums : opponentStrums;
			if (grp != null && trail.noteDirection >= 0 && trail.noteDirection < grp.members.length)
				strum = grp.members[trail.noteDirection];
		}
		if (strum != null && Math.abs(strum.direction - 90.0) > 1.0)
			return true;
		if (p.exists && !Math.isNaN(p._vslicePreLuaX) && (Math.abs(p.x - p._vslicePreLuaX) > 4.0 || Math.abs(p.y - p._vslicePreLuaY) > 4.0))
			return true;
		if (p.tail != null)
		{
			var anyTailAlive = false;
			for (s in p.tail)
			{
				if (s == null || !s.exists) continue;
				anyTailAlive = true;
				if (!Math.isNaN(s._vslicePreLuaX))
				{
					// PlayState explicitly hides Psych sustain pieces before onUpdatePost;
					// if a script unhides a sustain piece (or moves it), fall back immediately
					// so V-Slice and Psych sustains never render on top of each other
					if (s.visible || Math.abs(s.x - s._vslicePreLuaX) > 4.0 || Math.abs(s.y - s._vslicePreLuaY) > 4.0)
						return true;
				}
			}
			// if Lua manually called removeFromGroup on head note without wasGoodHit/tooLate while tail slices remain
			if (anyTailAlive && !p.exists && !p.wasGoodHit && !p.hitByOpponent && !p.tooLate)
				return true;
		}
		return false;
	}

	function updateVSliceSustains()
	{
		if (vsliceSustainTrails == null || vsliceSustainTrails.members.length == 0) return;

		var oppBaseSpeed = getSideSongSpeed(false) / playbackRate;
		var plrBaseSpeed = getSideSongSpeed(true) / playbackRate;
		var songPos:Float = Conductor.songPosition;
		for (trail in vsliceSustainTrails.members)
		{
			if (trail == null || !trail.alive) continue;

			if (shouldFallbackTrailToLuaNote(trail))
			{
				fallbackTrailToPsychSustains(trail);
				continue;
			}

			var strum:StrumNote = trail.targetStrum;
			if (strum == null)
			{
				var grp = trail.mustPress ? playerStrums : opponentStrums;
				if (grp != null && trail.noteDirection >= 0 && trail.noteDirection < grp.members.length)
					strum = trail.targetStrum = grp.members[trail.noteDirection];
			}
			if (strum == null) continue;

			var targetCams:Array<FlxCamera> = resolveVSliceTargetCameras(trail.parentNote, strum);
			syncVSliceObjCameras(trail, targetCams);
			trail.scrollFactor.copyFrom(strum.scrollFactor);
			if (trail.cover != null && trail.cover.alive)
			{
				syncVSliceObjCameras(trail.cover, targetCams);
				trail.cover.scrollFactor.copyFrom(strum.scrollFactor);
			}

			var strumBaseScale = 0.0;
			if (!Math.isNaN(strum.vsliceBaseScaleX) && strum.vsliceBaseScaleX > 0.05)
				strumBaseScale = strum.vsliceBaseScaleX;
			if (strumBaseScale <= 0.05 && strum.vsliceNoteStyleId != null && strum.vsliceNoteStyleId.length > 0)
			{
				var stMeta = backend.VSliceModCompat.getFullNoteStyleMeta(strum.vsliceNoteStyleId);
				if (stMeta != null && stMeta.strumScale != null && stMeta.strumScale > 0.05)
					strumBaseScale = stMeta.strumScale;
			}
			if (strumBaseScale <= 0.05)
			{
				var baseRefScale:Float = (trail.parentNote != null && trail.parentNote.trackedScale > 0)
					? trail.parentNote.trackedScale
					: backend.ManiaUtil.getStrumScale(backend.ManiaUtil.getMania(SONG), PlayState.isPixelStage);
				strumBaseScale = PlayState.isPixelStage ? (PlayState.daPixelZoom * baseRefScale) : baseRefScale;
			}
			if (strumBaseScale > 0.05 && strum.scale.x > 0.05)
				trail.syncStrumScale(strum.scale.x / strumBaseScale);

			var notesVis:Bool = trail.mustPress ? _vslicePlayerNotesVisible : _vsliceOppNotesVisible;
			var notesAlpha:Float = trail.mustPress ? _vslicePlayerNotesAlpha : _vsliceOppNotesAlpha;
			var strumX:Float = strum.x;
			var strumY:Float = strum.y;
			if (isVSliceActive())
			{
				var strumXOff = (!strum.visible || !notesVis || strum.x < -150 || strum.x > FlxG.width + 150);
				if (strumXOff && !Math.isNaN(strum.vsliceBaseX))
					strumX = strum.vsliceBaseX;
				var strumYOff = (!strum.visible || !notesVis || strum.y < -150 || strum.y > FlxG.height + 150);
				if (strumYOff && !Math.isNaN(strum.vsliceBaseY))
					strumY = strum.vsliceBaseY;
			}
			var strumCenterX = strumX + strum.width * 0.5;
			var strumCenterY = strumY + strum.height * 0.5;
			trail.x = strumCenterX - trail.width * 0.5;

			var isMineTrail:Bool = (trail.parentNote != null) ? isLocalNote(trail.parentNote) : (isOnlineMatch() ? (trail.mustPress == onlinePlaysAsBF()) : trail.mustPress);
			var parentHiddenByScript:Bool = (trail.parentNote != null && trail.parentNote.exists && !trail.parentNote.wasGoodHit && !trail.parentNote.hitByOpponent && !trail.parentNote.visible);
			if (!strum.visible || !notesVis || parentHiddenByScript || (!isMineTrail && isVSliceMobile()))
			{
				trail.visible = false;
				if (trail.cover != null && trail.cover.alive)
				{
					trail.cover.kill();
					trail.cover = null;
				}
				if (songPos > trail.strumTime + trail.fullSustainLength + 500)
					trail.kill();
				continue;
			}

			var trailBaseSpeed:Float = trail.mustPress ? plrBaseSpeed : oppBaseSpeed;
			var effSpeed:Float = trailBaseSpeed * ((trail.parentNote != null) ? trail.parentNote.multSpeed : 1.0);
			trail.flipY = strum.downScroll;
			trail.setScrollSpeed(effSpeed);

			// detect player releasing key mid-hold: stop the hold-cover spark, but never make the sustain disappear
			var isLocalP2Trail:Bool = (!isMineTrail && isLocalCoopOppActive());
			if (((isMineTrail && !cpuControlled) || isLocalP2Trail) && trail.hitNote && !trail.missedNote && songPos > trail.strumTime)
			{
				var held:Bool = false;
				if (_isWatchingReplay && !isLocalP2Trail)
				{
					held = (trail.noteDirection >= 0 && trail.noteDirection < _replayHeldLanes.length && _replayHeldLanes[trail.noteDirection]);
				}
				else if (isLocalP2Trail)
				{
					held = online.LocalCoopManager.isP2Pressed(trail.noteDirection);
				}
				else if (isLocalCoopActive())
				{
					var p1Pad:Int = online.LocalCoopManager.p1Device;
					var keyName:String = (trail.noteDirection >= 0 && trail.noteDirection < keysArray.length) ? keysArray[trail.noteDirection] : null;
					if (online.LocalCoopManager.isDeviceGamepad(p1Pad))
						held = online.LocalCoopManager.isGamepadPressed(p1Pad, trail.noteDirection);
					else if (keyName != null)
						held = online.LocalCoopManager.isP1KeyboardPressed(keyName);
				}
				else
				{
					var keyName:String = (trail.noteDirection >= 0 && trail.noteDirection < keysArray.length) ? keysArray[trail.noteDirection] : null;
					held = (keyName != null && controls.pressed(keyName));
				}
				if (!held)
				{
					trail.missedNote = true;
					trail.droppedMidHold = true;
					if (trail.cover != null)
					{
						trail.cover.kill();
						trail.cover = null;
					}
				}
			}

			var endTime:Float = trail.strumTime + trail.fullSustainLength;
			var isCurvedMod:Bool = (modchartRuntime != null && modchartRuntime.isActive && !startingSong && modchartRuntime.baselinesCaptured && !isOnlineModchartLocked());
			if (trail.hitNote && !trail.missedNote && songPos > trail.strumTime)
			{
				var rem:Float = endTime - songPos;
				if (rem <= 0)
				{
					if (trail.cover != null)
					{
						if (isMineTrail || isLocalP2Trail)
							trail.cover.playEnd();
						else
							trail.cover.kill();
						trail.cover = null;
					}
					trail.kill();
					continue;
				}

				if (isCurvedMod && modchartRuntime.applyToVSliceTrail(trail, strum, songPos, trailBaseSpeed, getHudWidth(), FlxG.height))
					continue;

				trail.sustainLength = rem;
				if (rem <= 10)
					trail.visible = false;
				else
					trail.visible = true;
				trail.alpha = strum.alpha * notesAlpha;
				trail.y = (strum.downScroll ? (strumCenterY - trail.height) : strumCenterY) + trail.yOffset;
			}
			else
			{
				if (songPos > endTime + noteKillOffset + 500)
				{
					if (trail.cover != null)
					{
						trail.cover.kill();
						trail.cover = null;
					}
					trail.kill();
					continue;
				}

				if (isCurvedMod && modchartRuntime.applyToVSliceTrail(trail, strum, songPos, trailBaseSpeed, getHudWidth(), FlxG.height))
					continue;

				var dist = 0.45 * (songPos - trail.strumTime) * effSpeed;
				if (!strum.downScroll) dist = -dist;

				trail.alpha = (trail.missedNote ? 0.55 : 1.0) * strum.alpha * notesAlpha;
				trail.visible = true;
				trail.y = (strum.downScroll ? (strumCenterY + dist - trail.height) : (strumCenterY + dist)) + trail.yOffset;
			}
		}
	}

	public var totalPlayed:Int = 0;
	public var totalNotesHit:Float = 0.0;

	public var showCombo:Bool = false;
	public var showComboNum:Bool = true;
	public var showRating:Bool = true;

	// Stores Ratings and Combo Sprites in a group
	public var comboGroup:FlxSpriteGroup;
	// Stores HUD Objects in a Group
	public var uiGroup:FlxSpriteGroup;
	// Stores Note Objects in a Group
	public var noteGroup:FlxTypedGroup<FlxBasic>;
	public var laneUnderlay:backend.LaneUnderlay = null;

	private function cachePopUpScore()
	{
		var uiFolder = "";
		if (stageUI != "normal")
			uiFolder = uiPrefix + "UI/";

		for (rating in ratingsData)
			Paths.image(uiFolder + rating.image + uiPostfix);
		for (i in 0...10)
			Paths.image(uiFolder + 'num' + i + uiPostfix);
	}

	public function spawnVSliceStylePopUp(daRating:String, ?comboVal:Null<Int> = null)
	{
		if (isHudHidden() || (comboGroup != null && !comboGroup.visible)) return;
		var ns = getVSliceComboNoteStyle();
		if (ns == null)
		{
			vslicePopUpScore(daRating, comboVal);
			return;
		}
		var cleanRating:String = (daRating != null && daRating.trim().length > 0) ? daRating.trim().toLowerCase() : 'sick';
		if (cleanRating == 'marv' || cleanRating == 'marvelous') cleanRating = 'sick';
		var jIsPx:Bool = ns.isJudgementSpritePixel(cleanRating);
		var jPath:String = ns.getJudgementAssetPath(cleanRating);
		var jFallback:String = jIsPx ? ('pixelUI/' + cleanRating + '-pixel') : cleanRating;
		var jGfx = getCachedPopUpGraphic(jPath, jFallback);
		if (jGfx == null && jIsPx)
			jGfx = getCachedPopUpGraphic('weeb/pixelUI/' + cleanRating + '-pixel', jFallback);
		if (jGfx == null)
		{
			var vsPopupCacheKey = '__vs_popup__' + cleanRating;
			var vsCacheHit = false;
			if (_popUpGfxCache.exists(vsPopupCacheKey))
			{
				var cachedVs = _popUpGfxCache.get(vsPopupCacheKey);
				if (cachedVs == null || Paths.isGraphicValid(cachedVs))
				{
					jGfx = cachedVs;
					vsCacheHit = true;
				}
			}
			if (!vsCacheHit)
			{
				var vsCands:Array<String> = [
					jPath,
					'ui/popup/funkin/' + cleanRating,
					'ui/popup/' + cleanRating,
					cleanRating
				];
				for (cand in vsCands)
				{
					if (cand == null || cand.length == 0) continue;
					var vsGfx:Dynamic = backend.VSliceModCompat.VSlicePaths.image(cand);
					if (vsGfx != null && Std.isOfType(vsGfx, flixel.graphics.FlxGraphic))
					{
						jGfx = cast vsGfx;
						break;
					}
				}
				_popUpGfxCache.set(vsPopupCacheKey, jGfx);
			}
		}

		var popOffX = 0.0;
		var popOffY = 0.0;
		if (comboPopUps != null && comboPopUps.offsets != null && Std.isOfType(comboPopUps.offsets, Array))
		{
			var po:Array<Dynamic> = cast comboPopUps.offsets;
			if (po.length > 0 && po[0] != null) popOffX = Std.parseFloat(Std.string(po[0]));
			if (po.length > 1 && po[1] != null) popOffY = Std.parseFloat(Std.string(po[1]));
			if (Math.isNaN(popOffX)) popOffX = 0.0;
			if (Math.isNaN(popOffY)) popOffY = 0.0;
		}

		if (!isEffectiveComboStacking() && comboGroup != null && comboGroup.members != null && comboGroup.members.length > 0)
		{
			for (i in 0...comboGroup.members.length)
			{
				var mem = comboGroup.members[comboGroup.members.length - 1 - i];
				if (mem != null) releaseComboSprite(mem, comboGroup);
			}
		}

		var hudW:Float = getHudWidth();
		var hudH:Float = FlxG.height;
		var baseX:Float = (hudW * 0.474) + popOffX + ClientPrefs.data.comboOffset[0];
		var baseY:Float = (hudH * 0.45 - 60) + popOffY - ClientPrefs.data.comboOffset[1];

		if (showRating && jGfx != null)
		{
			var jOff:Array<Float> = ns.getJudgementOffsets(cleanRating);
			var rating:FlxSprite = acquireComboSprite();
			rating.loadGraphic(jGfx);
			var jScale:Float = ns.getJudgementScale(cleanRating);
			rating.scale.set(jScale, jScale);
			rating.updateHitbox();
			rating.antialiasing = !jIsPx && ClientPrefs.data.antialiasing;
			rating.scrollFactor.set(0.2, 0.2);
			rating.x = baseX - 40 + (jOff != null && jOff.length > 0 ? jOff[0] : 0.0);
			rating.y = baseY + (jOff != null && jOff.length > 1 ? jOff[1] : 0.0);
			rating.acceleration.y = 550 * playbackRate * playbackRate;
			rating.velocity.y = -FlxG.random.int(140, 175) * playbackRate;
			rating.velocity.x = -FlxG.random.int(0, 10) * playbackRate;
			rating.cameras = comboGroup.cameras;
			comboGroup.add(rating);

			FlxTween.tween(rating, {alpha: 0}, 0.2 / playbackRate, {
				startDelay: (Conductor.crochet * 0.001) / playbackRate,
				ease: jIsPx ? backend.VSliceModCompat.easeStepped(2) : null,
				onComplete: function(_) { releaseComboSprite(rating, comboGroup); }
			});
		}

		var cVal:Int = (comboVal != null) ? comboVal : combo;
		if (showComboNum && cVal >= 10)
		{
			var strCombo = Std.string(cVal);
			while (strCombo.length < 3) strCombo = '0' + strCombo;
			var digits:Array<String> = strCombo.split('');
			var daLoop = 0;
			for (dStr in digits)
			{
				var dParsed:Null<Int> = Std.parseInt(dStr);
				var dInt:Int = (dParsed != null && dParsed >= 0 && dParsed <= 9) ? dParsed : 0;
				var nIsPx:Bool = ns.isComboNumSpritePixel(dInt);
				var nPath:String = ns.getComboNumAssetPath(dInt);
				var nFallback:String = nIsPx ? ('pixelUI/num' + dInt + '-pixel') : ('num' + dInt);
				var nGfx = getCachedPopUpGraphic(nPath, nFallback);
				if (nGfx == null && nIsPx)
					nGfx = getCachedPopUpGraphic('weeb/pixelUI/num' + dInt + '-pixel', nFallback);
				if (nGfx != null)
				{
					var nOff:Array<Float> = ns.getComboNumOffsets(dInt);
					var numScore:FlxSprite = acquireComboSprite();
					numScore.loadGraphic(nGfx);
					var nScale:Float = ns.getComboNumScale(dInt);
					numScore.scale.set(nScale, nScale);
					numScore.updateHitbox();
					numScore.antialiasing = !nIsPx && ClientPrefs.data.antialiasing;
					numScore.scrollFactor.set(0.2, 0.2);
					numScore.x = baseX - 90 + (43 * daLoop) + (nOff != null && nOff.length > 0 ? nOff[0] : 0.0) + ClientPrefs.data.comboOffset[2];
					numScore.y = baseY + 80 + (nOff != null && nOff.length > 1 ? nOff[1] : 0.0) - ClientPrefs.data.comboOffset[3];
					numScore.acceleration.y = FlxG.random.int(250, 300) * playbackRate * playbackRate;
					numScore.velocity.y = -FlxG.random.int(130, 150) * playbackRate;
					numScore.velocity.x = FlxG.random.float(-5, 5) * playbackRate;
					numScore.cameras = comboGroup.cameras;
					comboGroup.add(numScore);

					FlxTween.tween(numScore, {alpha: 0}, 0.2 / playbackRate, {
						startDelay: (Conductor.crochet * 0.002) / playbackRate,
						ease: nIsPx ? backend.VSliceModCompat.easeStepped(2) : null,
						onComplete: function(_) { releaseComboSprite(numScore, comboGroup); }
					});
				}
				daLoop++;
			}
		}
	}

	public function displayVSliceCombo(comboVal:Int = 0):Void
	{
		if (isHudHidden() || comboGroup == null || !comboGroup.visible || !showComboNum) return;
		var ns = getVSliceComboNoteStyle();
		if (ns == null) return;

		var popOffX = 0.0;
		var popOffY = 0.0;
		if (comboPopUps != null && comboPopUps.offsets != null && Std.isOfType(comboPopUps.offsets, Array))
		{
			var po:Array<Dynamic> = cast comboPopUps.offsets;
			if (po.length > 0 && po[0] != null) popOffX = Std.parseFloat(Std.string(po[0]));
			if (po.length > 1 && po[1] != null) popOffY = Std.parseFloat(Std.string(po[1]));
			if (Math.isNaN(popOffX)) popOffX = 0.0;
			if (Math.isNaN(popOffY)) popOffY = 0.0;
		}

		var hudW:Float = getHudWidth();
		var hudH:Float = FlxG.height;
		var baseX:Float = (hudW * 0.474) + popOffX + ClientPrefs.data.comboOffset[0];
		var baseY:Float = (hudH * 0.45 - 60) + popOffY - ClientPrefs.data.comboOffset[1];

		var strCombo = Std.string(comboVal < 0 ? 0 : comboVal);
		while (strCombo.length < 3) strCombo = '0' + strCombo;
		var digits:Array<String> = strCombo.split('');
		var daLoop = 0;
		for (dStr in digits)
		{
			var dParsed:Null<Int> = Std.parseInt(dStr);
			var dInt:Int = (dParsed != null && dParsed >= 0 && dParsed <= 9) ? dParsed : 0;
			var nIsPx:Bool = ns.isComboNumSpritePixel(dInt);
			var nPath:String = ns.getComboNumAssetPath(dInt);
			var nFallback:String = nIsPx ? ('pixelUI/num' + dInt + '-pixel') : ('num' + dInt);
			var nGfx = getCachedPopUpGraphic(nPath, nFallback);
			if (nGfx == null && nIsPx)
				nGfx = getCachedPopUpGraphic('weeb/pixelUI/num' + dInt + '-pixel', nFallback);
			if (nGfx != null)
			{
				var nOff:Array<Float> = ns.getComboNumOffsets(dInt);
				var numScore:FlxSprite = acquireComboSprite();
				numScore.loadGraphic(nGfx);
				var nScale:Float = ns.getComboNumScale(dInt);
				numScore.scale.set(nScale, nScale);
				numScore.updateHitbox();
				numScore.antialiasing = !nIsPx && ClientPrefs.data.antialiasing;
				numScore.scrollFactor.set(0.2, 0.2);
				numScore.x = baseX - 90 + (43 * daLoop) + (nOff != null && nOff.length > 0 ? nOff[0] : 0.0) + ClientPrefs.data.comboOffset[2];
				numScore.y = baseY + 80 + (nOff != null && nOff.length > 1 ? nOff[1] : 0.0) - ClientPrefs.data.comboOffset[3];
				numScore.acceleration.y = FlxG.random.int(250, 300) * playbackRate * playbackRate;
				numScore.velocity.y = -FlxG.random.int(130, 150) * playbackRate;
				numScore.velocity.x = FlxG.random.float(-5, 5) * playbackRate;
				numScore.cameras = comboGroup.cameras;
				comboGroup.add(numScore);

				FlxTween.tween(numScore, {alpha: 0}, 0.2 / playbackRate, {
					startDelay: (Conductor.crochet * 0.002) / playbackRate,
					ease: nIsPx ? backend.VSliceModCompat.easeStepped(2) : null,
					onComplete: function(_) { releaseComboSprite(numScore, comboGroup); }
				});
			}
			daLoop++;
		}
	}

	private function getCachedPopUpGraphic(primaryKey:String, fallbackKey:String):flixel.graphics.FlxGraphic
	{
		var ctx = '$stageUI|$uiPrefix|$uiPostfix|${backend.VSliceModCompat.isActive() ? 1 : 0}';
		if (ctx != _popUpGfxCtx)
		{
			_popUpGfxCache.clear();
			_popUpGfxCtx = ctx;
		}
		var cacheKey:String = (primaryKey != null && primaryKey.length > 0) ? primaryKey : fallbackKey;
		if (cacheKey == null || cacheKey.length == 0) return null;
		if (_popUpGfxCache.exists(cacheKey))
		{
			var cached = _popUpGfxCache.get(cacheKey);
			if (cached == null || Paths.isGraphicValid(cached))
				return cached;
		}
		var gfx = (primaryKey != null && primaryKey.length > 0) ? Paths.image(primaryKey) : null;
		if (gfx == null && fallbackKey != null && fallbackKey.length > 0 && fallbackKey != primaryKey)
			gfx = Paths.image(fallbackKey);
		_popUpGfxCache.set(cacheKey, gfx);
		return gfx;
	}

	private function acquireComboSprite():FlxSprite
	{
		while (_comboSprPool.length > 0)
		{
			var spr:FlxSprite = _comboSprPool.pop();
			if (spr == null || spr.scale == null || spr.velocity == null || spr.acceleration == null)
				continue;
			spr.revive();
			spr.alpha = 1;
			spr.angle = 0;
			spr.scale.set(1, 1);
			spr.offset.set(0, 0);
			spr.origin.set(0, 0);
			spr.scrollFactor.set(1, 1);
			spr.velocity.set(0, 0);
			spr.acceleration.set(0, 0);
			spr.drag.set(0, 0);
			spr.color = FlxColor.WHITE;
			spr.blend = null;
			spr.shader = null;
			spr.clipRect = null;
			spr.flipX = false;
			spr.flipY = false;
			spr.visible = true;
			spr.active = true;
			spr.cameras = null;
			return spr;
		}
		return new FlxSprite();
	}

	private static function camerasArraysEqual(a:Array<FlxCamera>, b:Array<FlxCamera>):Bool
	{
		if (a == b) return true;
		if (a == null || b == null || a.length != b.length) return false;
		for (i in 0...a.length)
			if (a[i] != b[i]) return false;
		return true;
	}

	private function releaseComboSprite(spr:FlxSprite, targetGroup:FlxSpriteGroup)
	{
		if (spr == null) return;
		FlxTween.cancelTweensOf(spr);
		if (targetGroup != null)
			targetGroup.remove(spr, true);
		if (_comboSprPool.indexOf(spr) >= 0) return;

		// Auto-discard if a mod script attached custom shader/blend/clipRect/cameras to this popup sprite
		var customCam:Bool = (spr.cameras != null && targetGroup != null && !camerasArraysEqual(spr.cameras, targetGroup.cameras));
		var touchedByMod:Bool = (spr.shader != null || spr.blend != null || spr.clipRect != null || customCam);
		if (touchedByMod || _comboSprPool.length >= MAX_COMBO_SPR_POOL)
		{
			spr.destroy();
			return;
		}
		spr.kill();
		spr.cameras = null;
		_comboSprPool.push(spr);
	}

	public function vslicePopUpScore(daRating:String, ?comboVal:Null<Int> = null)
	{
		if (daRating == null || daRating.trim().length == 0 || ClientPrefs.data.hideHud)
			return;
		var cleanRating = daRating.trim();
		if (cleanRating.toLowerCase() == 'miss')
			return;

		var vsLegCtx = '$stageUI|$uiPrefix|$uiPostfix|${backend.VSliceModCompat.isActive() ? 1 : 0}';
		if (vsLegCtx != _popUpGfxCtx)
		{
			_popUpGfxCache.clear();
			_popUpGfxCtx = vsLegCtx;
		}
		var vsLegCacheKey = '__vs_leg__' + cleanRating.toLowerCase();
		var gfx:flixel.graphics.FlxGraphic = null;
		var vsLegHit = false;
		if (_popUpGfxCache.exists(vsLegCacheKey))
		{
			var cachedLeg = _popUpGfxCache.get(vsLegCacheKey);
			if (cachedLeg == null || Paths.isGraphicValid(cachedLeg))
			{
				gfx = cachedLeg;
				vsLegHit = true;
			}
		}
		if (!vsLegHit)
		{
			var candidates:Array<String> = [
				'ui/popup/funkin/' + cleanRating,
				'ui/popup/' + cleanRating,
				cleanRating
			];
			if (isPixelStage)
			{
				candidates.insert(0, 'ui/popup/pixel/' + cleanRating);
				candidates.insert(1, 'pixelUI/' + cleanRating + '-pixel');
			}
			for (cand in candidates)
			{
				gfx = Paths.image(cand);
				if (gfx == null)
				{
					var vsGfx:Dynamic = backend.VSliceModCompat.VSlicePaths.image(cand);
					if (vsGfx != null && Std.isOfType(vsGfx, flixel.graphics.FlxGraphic))
						gfx = cast vsGfx;
				}
				if (gfx != null) break;
			}
			_popUpGfxCache.set(vsLegCacheKey, gfx);
		}
		if (gfx == null) return;

		var rating:FlxSprite = acquireComboSprite();
		rating.loadGraphic(gfx);
		var hudWidth:Int = getHudWidth();
		var placement = hudWidth * 0.35;
		rating.screenCenter();
		rating.x = placement - 40 + ClientPrefs.data.comboOffset[0];
		rating.y -= 60 + ClientPrefs.data.comboOffset[1];
		rating.acceleration.y = 550 * playbackRate * playbackRate;
		rating.velocity.y = -(FlxG.random.int(140, 175) * playbackRate);
		rating.velocity.x = -(FlxG.random.int(0, 10) * playbackRate);
		rating.visible = true;
		rating.alpha = 1;
		rating.antialiasing = ClientPrefs.data.antialiasing && !isPixelStage;
		if (!isPixelStage)
			rating.setGraphicSize(Std.int(rating.width * 0.7));
		else
			rating.setGraphicSize(Std.int(rating.width * daPixelZoom * 0.85));
		rating.updateHitbox();

		if (comboGroup != null)
			comboGroup.add(rating);
		else
		{
			rating.cameras = [camHUD];
			add(rating);
		}
		FlxTween.tween(rating, {alpha: 0}, 0.2 / playbackRate, {
			startDelay: Conductor.crochet * 0.001 / playbackRate,
			ease: isPixelStage ? backend.VSliceModCompat.easeStepped(2) : null,
			onComplete: function(_) {
				releaseComboSprite(rating, comboGroup);
			}
		});
	}

	private function popUpScore(note:Note = null)
	{
		var effRatingOff:Float = _isWatchingReplay ? _replayRatingOffset : ClientPrefs.data.ratingOffset;
		var noteDiff = Math.abs(note.strumTime - Conductor.songPosition + effRatingOff);
		vocals.volume = 1;

		if (!isEffectiveComboStacking() && comboGroup != null && comboGroup.members.length > 0)
		{
			while (comboGroup.members.length > 0)
			{
				var spr = comboGroup.members[comboGroup.members.length - 1];
				if (spr == null) { comboGroup.members.pop(); continue; }
				releaseComboSprite(spr, comboGroup);
			}
		}

		var hudWidth:Int = getHudWidth();
		var placement = hudWidth * 0.35;
		var score = 350;

		//tryna do MS based judgment due to popular demand
		var judgeRate:Float = _isWatchingReplay ? _replayRecordedRate : playbackRate;
		var daRating:Rating = Conductor.judgeNote(ratingsData, noteDiff / judgeRate);

		totalNotesHit += daRating.ratingMod;
		note.ratingMod = daRating.ratingMod;
		if(!note.ratingDisabled) daRating.hits++;
		note.rating = daRating.name;
		score = daRating.score;

		if(daRating.noteSplash && !note.noteSplashData.disabled)
			spawnNoteSplashOnNote(note);

		if(!cpuControlled) {
			if (isOnlineMatch() && onlineScoreMult != 1.0)
			{
				onlineScoreAccum += score * onlineScoreMult;
				songScore = Math.round(onlineScoreAccum);
			}
			else
			{
				songScore += score;
		if (isOnlineMatch()) onlineScoreAccum = songScore;
			}
			if(!note.ratingDisabled)
			{
				songHits++;
				totalPlayed++;
				RecalculateRating(false);
			}
		}

		if ((!showRating && !showCombo && !showComboNum) || isHudHidden() || (comboGroup != null && !comboGroup.visible))
			return;

		var uiFolder = "";
		var antialias:Bool = ClientPrefs.data.antialiasing;
		if (stageUI != "normal")
		{
			uiFolder = uiPrefix + "UI/";
			antialias = !isPixelStage;
		}

		var vsStyleAssets:Dynamic = backend.VSliceModCompat.isActive() ? backend.VSliceModCompat.getActiveNoteStyleAssets() : null;
		var vsJudge:Dynamic = null;
		if (vsStyleAssets != null && vsStyleAssets.judgements != null)
		{
			var jMap:Map<String, Dynamic> = cast vsStyleAssets.judgements;
			if (daRating.name != null && jMap.exists(daRating.name.toLowerCase()))
				vsJudge = jMap.get(daRating.name.toLowerCase());
			else if (daRating.image != null && jMap.exists(daRating.image.toLowerCase()))
				vsJudge = jMap.get(daRating.image.toLowerCase());
		}

		var vsPopOffX = 0.0;
		var vsPopOffY = 0.0;
		if (backend.VSliceModCompat.isActive() && comboPopUps != null && comboPopUps.offsets != null && Std.isOfType(comboPopUps.offsets, Array))
		{
			var po:Array<Dynamic> = cast comboPopUps.offsets;
			if (po.length > 0 && po[0] != null) { var px = Std.parseFloat(Std.string(po[0])); if (!Math.isNaN(px)) vsPopOffX = px; }
			if (po.length > 1 && po[1] != null) { var py = Std.parseFloat(Std.string(po[1])); if (!Math.isNaN(py)) vsPopOffY = py; }
		}

		var ratingGfx = getCachedPopUpGraphic((vsJudge != null) ? vsJudge.assetPath : (uiFolder + daRating.image + uiPostfix), daRating.image);
		var rating:FlxSprite = null;
		if (ratingGfx != null)
		{
			rating = acquireComboSprite();
			rating.loadGraphic(ratingGfx);
			rating.x = (hudWidth - rating.width) * 0.5;
			rating.y = (FlxG.height - rating.height) * 0.5;
			rating.x = placement - 40;
			rating.y -= 60;
			rating.acceleration.y = 550 * playbackRate * playbackRate;
			rating.velocity.y -= FlxG.random.int(140, 175) * playbackRate;
			rating.velocity.x -= FlxG.random.int(0, 10) * playbackRate;
			rating.visible = (!isHudHidden() && showRating);
			rating.x += ClientPrefs.data.comboOffset[0] + vsPopOffX;
			rating.y -= ClientPrefs.data.comboOffset[1] - vsPopOffY;
			rating.antialiasing = (vsJudge != null) ? (!vsJudge.isPixel && ClientPrefs.data.antialiasing) : antialias;
			comboGroup.add(rating);

			if (vsJudge != null)
				rating.setGraphicSize(Std.int(rating.width * vsJudge.scale));
			else if (!PlayState.isPixelStage)
				rating.setGraphicSize(Std.int(rating.width * 0.7));
			else
				rating.setGraphicSize(Std.int(rating.width * daPixelZoom * 0.85));
			rating.updateHitbox();

			FlxTween.tween(rating, {alpha: 0}, 0.2 / playbackRate, {
				ease: PlayState.isPixelStage ? backend.VSliceModCompat.easeStepped(2) : null,
				onComplete: function(tween:FlxTween)
				{
					releaseComboSprite(rating, comboGroup);
				},
				startDelay: Conductor.crochet * 0.001 / playbackRate
			});
		}

		var comboGfx = showCombo ? getCachedPopUpGraphic(uiFolder + 'combo' + uiPostfix, 'combo') : null;
		var comboSpr:FlxSprite = null;
		if (showCombo && comboGfx != null)
		{
			comboSpr = acquireComboSprite();
			comboSpr.loadGraphic(comboGfx);
			comboSpr.x = placement;
			comboSpr.y = (FlxG.height - comboSpr.height) * 0.5;
			comboSpr.acceleration.y = FlxG.random.int(200, 300) * playbackRate * playbackRate;
			comboSpr.velocity.y -= FlxG.random.int(140, 160) * playbackRate;
			comboSpr.visible = !isHudHidden();
			comboSpr.x += ClientPrefs.data.comboOffset[0] + vsPopOffX;
			comboSpr.y -= ClientPrefs.data.comboOffset[1] - vsPopOffY;
			comboSpr.antialiasing = antialias;
			comboSpr.y += 60;
			comboSpr.velocity.x += FlxG.random.int(1, 10) * playbackRate;

			if (!PlayState.isPixelStage)
				comboSpr.setGraphicSize(Std.int(comboSpr.width * 0.7));
			else
				comboSpr.setGraphicSize(Std.int(comboSpr.width * daPixelZoom * 0.85));
			comboSpr.updateHitbox();
			comboGroup.add(comboSpr);
		}

		var daLoop = 0;
		var xThing:Float = 0;
		var separatedScore:String = Std.string(combo).lpad('0', 3);
		if (showComboNum)
		{
			var vsComboNums:Array<Dynamic> = (vsStyleAssets != null && vsStyleAssets.comboNumbers != null) ? cast vsStyleAssets.comboNumbers : null;
			for (i in 0...separatedScore.length)
			{
				var dChar = Std.parseInt(separatedScore.charAt(i));
				var vsNum:Dynamic = (vsComboNums != null && dChar != null && dChar >= 0 && dChar < vsComboNums.length) ? vsComboNums[dChar] : null;
				var numGfx = getCachedPopUpGraphic((vsNum != null) ? vsNum.assetPath : (uiFolder + 'num' + dChar + uiPostfix), 'num' + dChar);
				if (numGfx == null) continue;
				var numScore:FlxSprite = acquireComboSprite();
				numScore.loadGraphic(numGfx);
				numScore.x = placement + (43 * daLoop) - 90 + ClientPrefs.data.comboOffset[2] + vsPopOffX;
				numScore.y = (FlxG.height - numScore.height) * 0.5 + 80 - ClientPrefs.data.comboOffset[3] + vsPopOffY;

				if (vsNum != null) numScore.setGraphicSize(Std.int(numScore.width * vsNum.scale));
				else if (!PlayState.isPixelStage) numScore.setGraphicSize(Std.int(numScore.width * 0.5));
				else numScore.setGraphicSize(Std.int(numScore.width * daPixelZoom));
				numScore.updateHitbox();

				numScore.acceleration.y = FlxG.random.int(200, 300) * playbackRate * playbackRate;
				numScore.velocity.y -= FlxG.random.int(140, 160) * playbackRate;
				numScore.velocity.x = FlxG.random.float(-5, 5) * playbackRate;
				numScore.visible = !isHudHidden();
				numScore.antialiasing = (vsNum != null) ? (!vsNum.isPixel && ClientPrefs.data.antialiasing) : antialias;
				comboGroup.add(numScore);

				FlxTween.tween(numScore, {alpha: 0}, 0.2 / playbackRate, {
					ease: PlayState.isPixelStage ? backend.VSliceModCompat.easeStepped(2) : null,
					onComplete: function(tween:FlxTween)
					{
						releaseComboSprite(numScore, comboGroup);
					},
					startDelay: Conductor.crochet * 0.002 / playbackRate
				});

				daLoop++;
				if(numScore.x > xThing) xThing = numScore.x;
			}
		}
		else if (comboSpr != null)
		{
			var calcX:Float = placement + (43 * (separatedScore.length - 1)) - 90 + ClientPrefs.data.comboOffset[2] + vsPopOffX;
			if (calcX > xThing) xThing = calcX;
		}
		if (comboSpr != null)
		{
			comboSpr.x = xThing + 50;
			FlxTween.tween(comboSpr, {alpha: 0}, 0.2 / playbackRate, {
				ease: PlayState.isPixelStage ? backend.VSliceModCompat.easeStepped(2) : null,
				onComplete: function(tween:FlxTween)
				{
					releaseComboSprite(comboSpr, comboGroup);
				},
				startDelay: Conductor.crochet * 0.002 / playbackRate
			});
		}
	}

	public var strumsBlocked:Array<Bool> = [];
	private function onKeyPress(event:KeyboardEvent)
	{
		if (_isWatchingReplay) return;
		try
		{
			var eventKey:FlxKey = event.keyCode;
			var localCoopNow:Bool = isLocalCoopActive();
			var p1UsesPadNow = localCoopNow && online.LocalCoopManager.isDeviceGamepad(online.LocalCoopManager.p1Device);
			if (p1UsesPadNow) return;
			var key:Int = getKeyFromEvent(keysArray, eventKey);

			if (controls != null && (!controls.controllerMode || localCoopNow))
			{
				#if debug
				//Prevents crash specifically on debug without needing to try catch shit
				@:privateAccess if (!FlxG.keys._keyListMap.exists(eventKey)) return;
				#end

				if(FlxG.keys.checkStatus(eventKey, JUST_PRESSED)) keyPressed(key);
			}
		}
		catch (e:Dynamic)
		{
			#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
			addTextToDebug('ERROR (onKeyPress): ' + Std.string(e), FlxColor.RED);
			#end
			trace('[PlayState.onKeyPress] Caught error: ' + Std.string(e));
		}
	}

	private function keyPressed(key:Int, ?overrideHitTime:Null<Float> = null)
	{
		if (isOnlineMatch() && (subState != null || (onlineChat != null && onlineChat.isInputActive()))) return;
		var localStrumGrp = getLocalStrums();
		var localCh = getLocalChar();
		if(cpuControlled || paused || inCutscene || key < 0 || key >= localStrumGrp.length || !generatedMusic || endingSong || (localCh != null && localCh.stunned)) return;

		var ret:Dynamic = callOnScripts('onKeyPressPre', [key]);
		if(ret == LuaUtils.Function_Stop) return;

		// more accurate hit time for the ratings?
		var lastTime:Float = Conductor.songPosition;
		if (overrideHitTime != null)
		{
			Conductor.songPosition = overrideHitTime;
		}
		else if (Conductor.songPosition >= 0 && FlxG.sound.music != null && FlxG.sound.music.playing
			&& (FlxG.sound.music.time >= 50 || lastTime < 500))
			Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;

		if (online.competitive.CompetitiveReplay.activeRecorder != null)
			online.competitive.CompetitiveReplay.activeRecorder.recordLaneEvent(key, true);

		// obtain notes that the player can hit (no-alloc scratch pass; sort only when 2+ candidates overlap)
		var plrInputNotes:Array<Note> = _hitNotesScratch;
		plrInputNotes.resize(0);
		var evalSafeWin:Float = (_isWatchingReplay && _replaySafeFrames != null)
			? ((_replaySafeFrames / 60.0) * 1000.0 * _replayRecordedRate)
			: Conductor.safeZoneOffset;
		for (n in notes.members)
		{
			if (n == null || n.isSustainNote || n.noteData != key || strumsBlocked[key]
				|| !isLocalNote(n) || n.tooLate || n.wasGoodHit || n.blockHit) continue;
			var hittable = (overrideHitTime != null)
				? ((n.strumTime - overrideHitTime) > -(evalSafeWin * n.lateHitMult) - 0.01 && (n.strumTime - overrideHitTime) < (evalSafeWin * n.earlyHitMult) + 0.01)
				: n.canBeHit;
			if (hittable)
				plrInputNotes.push(n);
		}
		if (plrInputNotes.length > 1)
			plrInputNotes.sort(sortHitNotes);

		if (plrInputNotes.length != 0) { // slightly faster than doing `> 0` lol
			var funnyNote:Note = plrInputNotes[0]; // front note

			if (plrInputNotes.length > 1) {
				var doubleNote:Note = plrInputNotes[1];

				if (doubleNote.noteData == funnyNote.noteData) {
					// if the note has a 0ms distance (is on top of the current note), kill it
					if (Math.abs(doubleNote.strumTime - funnyNote.strumTime) < 1.0)
						invalidateNote(doubleNote);
					else if (doubleNote.strumTime < funnyNote.strumTime)
					{
						// replace the note if its ahead of time (or at least ensure "doubleNote" is ahead)
						funnyNote = doubleNote;
					}
				}
			}
			goodNoteHit(funnyNote);
		}
		else
		{
			var allowGhost = _isWatchingReplay ? _replayGhostTap : ClientPrefs.data.ghostTapping;
			if (allowGhost)
				callOnScripts('onGhostTap', [key]);
			else
				noteMissPress(key);
		}

		// Needed for the  "Just the Two of Us" achievement.
		//									- Shadow Mario
		if(!keysPressed.contains(key)) keysPressed.push(key);

		//more accurate hit time for the ratings? part 2 (Now that the calculations are done, go back to the time it was before for not causing a note stutter)
		Conductor.songPosition = lastTime;

		var spr:StrumNote = localStrumGrp.members[key];
		if(strumsBlocked[key] != true && spr != null && (spr.animation.curAnim == null || spr.animation.curAnim.name != 'confirm'))
		{
			spr.playAnim('pressed');
			spr.resetAnim = 0;
		if (isOnlineMatch()) online.OnlineManager.sendStrumPlay('pressed', key, 0);
		}
		callOnScripts('onKeyPress', [key]);
	}

	public static function sortHitNotes(a:Note, b:Note):Int
	{
		if (a.lowPriority && !b.lowPriority)
			return 1;
		else if (!a.lowPriority && b.lowPriority)
			return -1;

		return FlxSort.byValues(FlxSort.ASCENDING, a.strumTime, b.strumTime);
	}

	private function onKeyRelease(event:KeyboardEvent)
	{
		if (_isWatchingReplay) return;
		try
		{
			var eventKey:FlxKey = event.keyCode;
			var localCoopNow:Bool = isLocalCoopActive();
			var p1UsesPadNow = localCoopNow && online.LocalCoopManager.isDeviceGamepad(online.LocalCoopManager.p1Device);
			if (p1UsesPadNow) return;
			var key:Int = getKeyFromEvent(keysArray, eventKey);
			if(controls != null && (!controls.controllerMode || localCoopNow) && key > -1) keyReleased(key);
		}
		catch (e:Dynamic)
		{
			#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
			addTextToDebug('ERROR (onKeyRelease): ' + Std.string(e), FlxColor.RED);
			#end
			trace('[PlayState.onKeyRelease] Caught error: ' + Std.string(e));
		}
	}

	private function keyReleased(key:Int)
	{
		if (isOnlineMatch() && (subState != null || (onlineChat != null && onlineChat.isInputActive()))) return;
		var localStrumGrp = getLocalStrums();
		if(cpuControlled || paused || key < 0 || key >= localStrumGrp.length) return;

		var ret:Dynamic = callOnScripts('onKeyReleasePre', [key]);
		if(ret == LuaUtils.Function_Stop) return;

		if (online.competitive.CompetitiveReplay.activeRecorder != null)
			online.competitive.CompetitiveReplay.activeRecorder.recordLaneEvent(key, false);

		var spr:StrumNote = localStrumGrp.members[key];
		if(spr != null)
		{
			spr.playAnim('static');
			spr.resetAnim = 0;
		if (isOnlineMatch()) online.OnlineManager.sendStrumPlay('static', key, 0);
		}
		callOnScripts('onKeyRelease', [key]);
	}

	public static function getKeyFromEvent(arr:Array<String>, key:FlxKey):Int
	{
		if(arr != null && key != NONE && Controls.instance != null && Controls.instance.keyboardBinds != null)
		{
			for (i in 0...arr.length)
			{
				var bindName:String = arr[i];
				if (bindName == null) continue;
				var note:Array<FlxKey> = Controls.instance.keyboardBinds[bindName];
				if (note == null) continue;
				for (noteKey in note)
					if(key == noteKey)
						return i;
			}
		}
		return -1;
	}

	// Hold notes
	private function keysCheck()
	{
		if (keysArray == null || (isOnlineMatch() && (subState != null || (onlineChat != null && onlineChat.isInputActive())))) return;
		// HOLDING (reusable scratch buffers to avoid 3 array allocs per frame)
		var kLen:Int = keysArray.length;
		if (_holdScratch.length != kLen)
		{
			_holdScratch.resize(kLen);
			_pressScratch.resize(kLen);
			_releaseScratch.resize(kLen);
		}
		var holdArray:Array<Bool> = _holdScratch;
		var pressArray:Array<Bool> = _pressScratch;
		var releaseArray:Array<Bool> = _releaseScratch;
		var anyHeld = false;
		var anyPressed = false;
		var anyReleased = false;
		var localCoopNow:Bool = isLocalCoopActive();
		if (localCoopNow)
			online.LocalCoopManager.pollFrame();
		var p1DedicatedPad:Int = localCoopNow ? online.LocalCoopManager.p1Device : -1;
		var p1UsesPad:Bool = online.LocalCoopManager.isDeviceGamepad(p1DedicatedPad);
		var p1KeyboardOnly = localCoopNow && !p1UsesPad;
		for (i in 0...kLen)
		{
			var key:String = keysArray[i];
			var h:Bool = _isWatchingReplay
				? (i < _replayHeldLanes.length && _replayHeldLanes[i])
				: (p1UsesPad ? online.LocalCoopManager.isGamepadPressed(p1DedicatedPad, i)
					: (p1KeyboardOnly ? online.LocalCoopManager.isP1KeyboardPressed(key) : controls.pressed(key)));
			var p:Bool = _isWatchingReplay ? false : (p1UsesPad ? online.LocalCoopManager.isGamepadJustPressed(p1DedicatedPad, i)
				: (p1KeyboardOnly ? online.LocalCoopManager.isP1KeyboardJustPressed(key) : controls.justPressed(key)));
			var r:Bool = _isWatchingReplay ? false : (p1UsesPad ? online.LocalCoopManager.isGamepadJustReleased(p1DedicatedPad, i)
				: (p1KeyboardOnly ? online.LocalCoopManager.isP1KeyboardJustReleased(key) : controls.justReleased(key)));
			holdArray[i] = h;
			pressArray[i] = p;
			releaseArray[i] = r;
			if (h) anyHeld = true;
			if (p) anyPressed = true;
			if (r) anyReleased = true;
		}

		// TO DO: Find a better way to handle controller inputs, this should work for now
		var hasTouchHitbox:Bool = !_isWatchingReplay && (mobile.TouchHitbox.current != null);
		var allowPadCtrlMode = !_isWatchingReplay && controls.controllerMode && !p1KeyboardOnly;
		if((allowPadCtrlMode || hasTouchHitbox || p1UsesPad) && anyPressed)
			for (i in 0...kLen)
				if(pressArray[i] && strumsBlocked[i] != true && (p1UsesPad || allowPadCtrlMode || (hasTouchHitbox && mobile.TouchHitbox.current.isJustPressed(keysArray[i]))))
					keyPressed(i);

		var localChHold = getLocalChar();
		if (startedCountdown && !inCutscene && (localChHold == null || !localChHold.stunned) && generatedMusic)
		{
			if (anyHeld && notes.length > 0) {
				for (n in notes.members) {
					if (n == null || !n.exists || !n.isSustainNote || n.wasGoodHit || n.tooLate || n.blockHit || !n.canBeHit) continue;
					if (strumsBlocked[n.noteData] || !isLocalNote(n)) continue;
					if (guitarHeroSustains && (n.parent == null || !n.parent.wasGoodHit)) continue;
					if (holdArray[n.noteData])
						goodNoteHit(n);
				}
			}

			if (!anyHeld || endingSong)
				playerDance();

			#if ACHIEVEMENTS_ALLOWED
			else checkForAchievement(_OVERSINGING_ACH);
			#end
		}

		// TO DO: Find a better way to handle controller inputs, this should work for now
		if((allowPadCtrlMode || strumsBlocked.contains(true) || hasTouchHitbox || p1UsesPad) && anyReleased)
			for (i in 0...kLen)
				if((releaseArray[i] && (p1UsesPad || allowPadCtrlMode || (hasTouchHitbox && mobile.TouchHitbox.current.isJustReleased(keysArray[i])))) || strumsBlocked[i] == true)
					keyReleased(i);

		handleOnlineOppDynamicKeys();

		if (localCoopNow && !_isWatchingReplay)
			updateLocalCoopP2Input();
	}

	function localCoopP2NoteHit(note:Note)
	{
		if (note == null || note.wasGoodHit) return;
		note.wasGoodHit = true;
		note.hitByOpponent = true;

		var p2Strums = getRemoteStrums();
		if (p2Strums != null && note.noteData >= 0 && note.noteData < p2Strums.length)
		{
			var spr = p2Strums.members[note.noteData];
			if (spr != null)
			{
				if (note.isSustainNote)
					spr.holdConfirm();
				else
					spr.playAnim('confirm', true);
				spr.resetAnim = 0;
			}
		}

		// Trigger P2 character singing animation
		var p2Char = getRemoteChar();
		if (p2Char != null && !note.noAnimation)
		{
			var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, note.noteData)))] + note.animSuffix;
			var resolvedP2 = resolveCharAnimFallback(p2Char, animToPlay);
			if (resolvedP2.length > 0)
			{
				p2Char.playAnim(resolvedP2, true);
				p2Char.holdTimer = 0;
			}
		}
		_onlineLastRemoteHitTime = Conductor.songPosition;
		setRemoteVocalsVolume(1);

		if (!note.isSustainNote)
		{
			var diffMs = Math.abs(note.strumTime - Conductor.songPosition) / playbackRate;
			var ratingWeight = 1.0;
			var pts = 350;
			if (diffMs > ClientPrefs.data.badWindow) { pts = 50; ratingWeight = 0.2; }
			else if (diffMs > ClientPrefs.data.goodWindow) { pts = 100; ratingWeight = 0.4; }
			else if (diffMs > ClientPrefs.data.sickWindow) { pts = 200; ratingWeight = 0.7; }
			else if (!note.noteSplashData.disabled && p2Strums != null && note.noteData >= 0 && note.noteData < p2Strums.length)
			{
				var p2Spr:StrumNote = p2Strums.members[note.noteData];
				if (p2Spr != null)
					spawnNoteSplash(p2Spr.x, p2Spr.y, note.noteData, note, p2Spr);
			}
			online.LocalCoopManager.p2Score += pts;
			online.LocalCoopManager.p2Hits++;
			online.LocalCoopManager.p2Combo++;
			online.LocalCoopManager.p2TotalNotesHit += ratingWeight;
			online.LocalCoopManager.p2TotalPlayed++;
			if (vsliceSustains && note.vsliceTrail != null && note.vsliceTrail.alive)
				onVSliceHoldStart(note.vsliceTrail, false);
			invalidateNote(note);
		}
		else if (vsliceSustains && note.parent != null && note.parent.vsliceTrail != null && note.parent.vsliceTrail.alive)
		{
			if (!note.parent.vsliceTrail.hitNote || note.parent.vsliceTrail.missedNote)
				onVSliceHoldStart(note.parent.vsliceTrail, false);
		}
		refreshOnlineOppHud(false);
	}

	function localCoopP2NoteMiss(note:Note)
	{
		if (note == null || note.isSustainNote) return;
		if (note.vsliceTrail != null && note.vsliceTrail.alive && !note.vsliceTrail.hitNote)
			note.vsliceTrail.missedNote = true;
		online.LocalCoopManager.p2Score -= 10;
		online.LocalCoopManager.p2Misses++;
		online.LocalCoopManager.p2Combo = 0;
		online.LocalCoopManager.p2TotalPlayed++;
		setRemoteVocalsVolume(0);
		var p2Char = getRemoteChar();
		if (p2Char != null && p2Char.hasMissAnimations)
		{
			var anim = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, note.noteData)))] + 'miss' + note.animSuffix;
			p2Char.playAnim(anim, true);
		}
		refreshOnlineOppHud(false);
	}

	function updateLocalCoopP2SameTeamInput()
	{
		var p2Strums = getLocalStrums();
		var p2Char:Character = onlineExtraChars.exists(online.LocalCoopManager.LOCAL_P2_ID)
			? onlineExtraChars.get(online.LocalCoopManager.LOCAL_P2_ID)
			: getLocalChar();
		var lastPos:Float = Conductor.songPosition;
		if (Conductor.songPosition >= 0 && FlxG.sound.music != null && FlxG.sound.music.playing
			&& (FlxG.sound.music.time >= 50 || lastPos < 500))
			Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;

		var laneCount:Int = (p2Strums != null && p2Strums.length > 0) ? p2Strums.length : 4;
		var anyP2Held = false;
		var hudDirty = false;
		for (lane in 0...laneCount)
		{
			var justDown:Bool = online.LocalCoopManager.isP2JustPressed(lane);
			var held:Bool = online.LocalCoopManager.isP2Pressed(lane);
			if (held) anyP2Held = true;

			if (justDown)
			{
				var bestIdx:Int = -1;
				var bestTime:Float = 1e20;
				for (ni in 0..._localCoopP2Notes.length)
				{
					var n = _localCoopP2Notes[ni];
					if (n.hit || n.missed || n.isSustainNote || n.noteData != lane) continue;
					var diff:Float = n.strumTime - Conductor.songPosition;
					if (diff > -(Conductor.safeZoneOffset * n.lateHitMult) && diff < (Conductor.safeZoneOffset * n.earlyHitMult))
					{
						if (n.strumTime < bestTime) { bestTime = n.strumTime; bestIdx = ni; }
					}
				}
				if (bestIdx >= 0)
				{
					var bn = _localCoopP2Notes[bestIdx];
					bn.hit = true;
					var diffMs = Math.abs(bn.strumTime - Conductor.songPosition) / playbackRate;
					var ratingWeight = 1.0;
					var pts = 350;
					if (diffMs > ClientPrefs.data.badWindow) { pts = 50; ratingWeight = 0.2; }
					else if (diffMs > ClientPrefs.data.goodWindow) { pts = 100; ratingWeight = 0.4; }
					else if (diffMs > ClientPrefs.data.sickWindow) { pts = 200; ratingWeight = 0.7; }
					online.LocalCoopManager.p2Score += pts;
					online.LocalCoopManager.p2Hits++;
					online.LocalCoopManager.p2Combo++;
					online.LocalCoopManager.p2TotalNotesHit += ratingWeight;
					online.LocalCoopManager.p2TotalPlayed++;
					hudDirty = true;
					if (p2Char != null)
					{
						var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, bn.noteData)))] + bn.animSuffix;
						var resolved = resolveCharAnimFallback(p2Char, animToPlay);
						if (resolved.length > 0) { p2Char.playAnim(resolved, true); p2Char.holdTimer = 0; }
					}
				}
				else if (!ClientPrefs.data.ghostTapping)
				{
					online.LocalCoopManager.p2Score -= 10;
					online.LocalCoopManager.p2Misses++;
					online.LocalCoopManager.p2Combo = 0;
					online.LocalCoopManager.p2TotalPlayed++;
					hudDirty = true;
				}
			}

			if (held)
			{
				for (n in _localCoopP2Notes)
				{
					if (n.hit || n.missed || !n.isSustainNote || n.noteData != lane) continue;
					var diff:Float = n.strumTime - Conductor.songPosition;
					if (diff > -(Conductor.safeZoneOffset * n.lateHitMult) && diff < (Conductor.safeZoneOffset * n.earlyHitMult))
					{
						n.hit = true;
						if (p2Char != null)
						{
							var animHold:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, n.noteData)))] + n.animSuffix;
							var resolvedHold = resolveCharAnimFallback(p2Char, animHold);
							if (resolvedHold.length > 0) { p2Char.playAnim(resolvedHold, true); p2Char.holdTimer = 0; }
						}
					}
				}
			}
		}

		var pi:Int = _localCoopP2Notes.length - 1;
		while (pi >= 0)
		{
			var pn = _localCoopP2Notes[pi];
			if (pn.hit || pn.missed)
			{
				_localCoopP2Notes.splice(pi, 1);
			}
			else if (Conductor.songPosition - pn.strumTime > noteKillOffset)
			{
				pn.missed = true;
				if (!pn.isSustainNote)
				{
					online.LocalCoopManager.p2Score -= 10;
					online.LocalCoopManager.p2Misses++;
					online.LocalCoopManager.p2Combo = 0;
					online.LocalCoopManager.p2TotalPlayed++;
					hudDirty = true;
					if (p2Char != null && p2Char.hasMissAnimations)
					{
						var animM = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length - 1, pn.noteData)))] + 'miss' + pn.animSuffix;
						p2Char.playAnim(animM, true);
					}
				}
				_localCoopP2Notes.splice(pi, 1);
			}
			pi--;
		}
		Conductor.songPosition = lastPos;
		if (hudDirty) refreshOnlineOppHud(false);
		if (!anyP2Held && p2Char != null && p2Char != getLocalChar() && p2Char.holdTimer > Conductor.stepCrochet * (0.0011 / playbackRate) * p2Char.singDuration
			&& p2Char.getAnimationName().startsWith('sing') && !p2Char.getAnimationName().endsWith('miss'))
		{
			p2Char.dance();
		}
	}

	function updateLocalCoopP2Input()
	{
		if (paused || inCutscene || !generatedMusic || endingSong) return;
		if (subState != null || (onlineChat != null && onlineChat.isInputActive())) return;
		if (online.LocalCoopManager.p2SameTeam)
		{
			updateLocalCoopP2SameTeamInput();
			return;
		}
		var p2Strums = getRemoteStrums();
		if (p2Strums == null || p2Strums.length == 0) return;

		var lastPos:Float = Conductor.songPosition;
		if (Conductor.songPosition >= 0 && FlxG.sound.music != null && FlxG.sound.music.playing
			&& (FlxG.sound.music.time >= 50 || lastPos < 500))
			Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;

		var laneCount:Int = p2Strums.length;
		var anyP2Held = false;
		for (lane in 0...laneCount)
		{
			var justDown:Bool = online.LocalCoopManager.isP2JustPressed(lane);
			var held:Bool = online.LocalCoopManager.isP2Pressed(lane);
			var justUp:Bool = online.LocalCoopManager.isP2JustReleased(lane);
			if (held) anyP2Held = true;

			if (justDown)
			{
				var best:Note = null;
				for (n in notes.members)
				{
					if (n == null || !n.exists || n.isSustainNote || isLocalNote(n)) continue;
					if (n.noteData != lane || n.tooLate || n.wasGoodHit || n.blockHit) continue;
					var diff:Float = n.strumTime - Conductor.songPosition;
					var hittable = n.canBeHit || (diff > -(Conductor.safeZoneOffset * n.lateHitMult) && diff < (Conductor.safeZoneOffset * n.earlyHitMult));
					if (!hittable) continue;
					if (best == null || n.strumTime < best.strumTime) best = n;
				}
				if (best != null)
				{
					localCoopP2NoteHit(best);
				}
				else
				{
					var spr = p2Strums.members[lane];
					if (spr != null && (spr.animation.curAnim == null || spr.animation.curAnim.name != 'confirm'))
					{
						spr.playAnim('pressed');
						spr.resetAnim = 0;
					}
					if (!ClientPrefs.data.ghostTapping)
					{
						online.LocalCoopManager.p2Score -= 10;
						online.LocalCoopManager.p2Misses++;
						online.LocalCoopManager.p2Combo = 0;
						online.LocalCoopManager.p2TotalPlayed++;
						refreshOnlineOppHud(false);
					}
				}
			}

			if (held && notes.length > 0)
			{
				for (n in notes.members)
				{
					if (n == null || !n.exists || !n.isSustainNote || isLocalNote(n) || n.hitCausesMiss) continue;
					if (n.noteData != lane || n.wasGoodHit || n.tooLate || n.blockHit) continue;
					var diff:Float = n.strumTime - Conductor.songPosition;
					var hittable = n.canBeHit || (diff > -(Conductor.safeZoneOffset * n.lateHitMult) && diff < (Conductor.safeZoneOffset * n.earlyHitMult));
					if (!hittable) continue;
					if (guitarHeroSustains && (n.parent == null || !n.parent.wasGoodHit)) continue;
					localCoopP2NoteHit(n);
				}
			}

			if (justUp)
			{
				var spr = p2Strums.members[lane];
				if (spr != null)
				{
					spr.playAnim('static');
					spr.resetAnim = 0;
				}
			}
		}

		Conductor.songPosition = lastPos;

		var p2Char = getRemoteChar();
		if (!anyP2Held && p2Char != null && p2Char.holdTimer > Conductor.stepCrochet * (0.0011 / playbackRate) * p2Char.singDuration
			&& p2Char.getAnimationName().startsWith('sing') && !p2Char.getAnimationName().endsWith('miss'))
		{
			p2Char.dance();
		}
	}

	function noteMiss(daNote:Note) { //You didn't hit the key and let it go offscreen, also used by Hurt Notes
		if (daNote != null && isOnlineMatch() && !isLocalNote(daNote)) return;
		if (daNote != null && backend.VSliceModCompat.isActive())
		{
			var missEvt:Dynamic = backend.VSliceModCompat.makeNoteMissEvent(daNote);
			callOnHScript('onNoteMiss', [missEvt]);
			if (missEvt.eventCanceled == true || (missEvt.note != null && missEvt.note.handledMiss == true))
				return;
		}
		//Dupe note remove
		notes.forEachAlive(function(note:Note) {
			if (daNote != note && isLocalNote(daNote) == isLocalNote(note) && daNote.noteData == note.noteData && daNote.isSustainNote == note.isSustainNote && Math.abs(daNote.strumTime - note.strumTime) < 1)
				invalidateNote(note);
		});

		noteMissCommon(daNote.noteData, daNote);
		stagesFunc(function(stage:BaseStage) stage.noteMiss(daNote));
		var result:Dynamic = LuaUtils.Function_Continue;
		withOnlineLocalStrumGlobals(function()
		{
			result = callLuaNoteCallback('noteMiss', notes.members.indexOf(daNote), daNote.noteData, daNote.noteType, daNote.isSustainNote, onlinePlaysAsBF());
		});
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) callOnHScript('noteMiss', [daNote]);
	}

	function noteMissPress(direction:Int = 1) //You pressed a key when there was no notes to press for this key
	{
		if(_isWatchingReplay ? _replayGhostTap : ClientPrefs.data.ghostTapping) return; //fuck it

		noteMissCommon(direction);
		FlxG.sound.play(Paths.soundRandom('missnote', 1, 3), FlxG.random.float(0.1, 0.2));
		stagesFunc(function(stage:BaseStage) stage.noteMissPress(direction));
		callOnScripts('noteMissPress', [direction]);
	}

	function noteMissCommon(direction:Int, note:Note = null)
	{
		if (vsliceSustains && note != null)
		{
			var tr:VSliceSustainTrail = (note.vsliceTrail != null) ? note.vsliceTrail : (note.parent != null ? note.parent.vsliceTrail : null);
			if (tr != null && tr.alive)
			{
				if (tr.hitNote)
				{
					tr.missedNote = true;
					tr.droppedMidHold = true;
					tr.alpha = 0.0;
				}
				else
				{
					tr.missedNote = true;
					tr.alpha = 0.5;
				}
				if (tr.cover != null)
				{
					tr.cover.kill();
					tr.cover = null;
				}
			}
		}
		// score and data
		var subtract:Float = pressMissDamage;
		if(note != null) subtract = note.missHealth;

		// GUITAR HERO SUSTAIN CHECK LOL!!!!
		if (note != null && guitarHeroSustains && note.parent == null) {
			if(note.tail.length > 0) {
				note.alpha = 0.35;
				for(childNote in note.tail) {
					childNote.alpha = note.alpha;
					childNote.missed = true;
					childNote.canBeHit = false;
					childNote.ignoreNote = true;
					childNote.tooLate = true;
				}
				note.missed = true;
				note.canBeHit = false;

				//subtract += 0.385; // you take more damage if playing with this gameplay changer enabled.
				// i mean its fair :p -Crow
				subtract *= note.tail.length + 1;
				// i think it would be fair if damage multiplied based on how long the sustain is -[REDACTED]
			}

			if (note.missed)
				return;
		}
		if (note != null && guitarHeroSustains && note.parent != null && note.isSustainNote) {
			if (note.missed)
				return;

			var parentNote:Note = note.parent;
			if (parentNote.wasGoodHit && parentNote.tail.length > 0) {
				for (child in parentNote.tail) if (child != note) {
					child.missed = true;
					child.canBeHit = false;
					child.ignoreNote = true;
					child.tooLate = true;
				}
			}
		}

		if(instakillOnMiss)
		{
			vocals.volume = 0;
			opponentVocals.volume = 0;
			doDeathCheck(true);
		}

		var lastCombo:Int = combo;
		combo = 0;
		if (gf != null && gf.isVSliceChar)
			gf.playComboDropAnimation(lastCombo);

		health -= subtract * healthLoss;
		if (isOnlineMatch() && onlineScoreMult != 1.0)
		{
			onlineScoreAccum -= 10.0 * onlineScoreMult;
			songScore = Math.round(onlineScoreAccum);
		}
		else
		{
			songScore -= 10;
		if (isOnlineMatch()) onlineScoreAccum = songScore;
		}
		if(!endingSong) songMisses++;
		totalPlayed++;
		RecalculateRating(true);

		// play character anims
		var char:Character = getLocalChar();
		if((note != null && note.gfNote) || (SONG.notes[curSection] != null && SONG.notes[curSection].gfSection)) char = gf;

		var sentMissAnim = '';
		if(char != null && (note == null || !note.noMissAnimation))
		{
			var postfix = '';
			if(note != null) postfix = note.animSuffix;

			if (char.hasMissAnimations)
			{
				var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(SONG), direction).dir;
				var baseDirAnim:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, singDir)))];
				var animToPlay = baseDirAnim + 'miss' + postfix;
				if (postfix != null && postfix.length > 0 && !char.hasAnimation(animToPlay))
				{
					var vsliceMissOrder = baseDirAnim + postfix + '-miss';
					if (char.hasAnimation(vsliceMissOrder))
						animToPlay = vsliceMissOrder;
				}
				var prevTwn:FlxTween = _missRgbTweens.get(char);
				if (prevTwn != null)
				{
					prevTwn.cancel();
					_missRgbTweens.remove(char);
				}
				char.color = FlxColor.WHITE;
				char.playAnim(animToPlay, true);
				sentMissAnim = animToPlay;
			}
			else if (isOnlineMatch())
			{
				sentMissAnim = playCharacterVisualMiss(char, direction, postfix);
			}

			if(char != gf && lastCombo > 5 && gf != null && gf.hasAnimation('sad'))
			{
				gf.playAnim('sad');
				gf.specialAnim = true;
			}
		}
		setLocalVocalsVolume(0);
		if (isOnlineMatch())
		{
			var accPct:Float = Math.isNaN(ratingPercent) ? 0.0 : (ratingPercent * 100.0);
			var canonTime:Float = (note != null ? note.strumTime : Conductor.songPosition) - ClientPrefs.data.noteOffset;
			online.OnlineManager.sendNoteMiss(canonTime, direction, note != null ? note.isSustainNote : false, songScore, songMisses, accPct);
			if (sentMissAnim.length > 0)
				online.OnlineManager.sendCharPlay(sentMissAnim, char == gf, false);
			refreshOnlineOppHud();
		}
	}

	function opponentNoteHit(note:Note)
	{
		var isRightSideNote = isOnlineMatch() && note.mustPress;
		var sideChar:Character = isRightSideNote ? boyfriend : dad;

		var result:Dynamic = LuaUtils.Function_Continue;
		var legacyPreStop = false;
		if (isRightSideNote)
		{
			var hudExcl:Array<String> = getHudOnlyGlobalScriptNames();
			_lastLuaStopWasLegacyNoteHitPre = false;
			result = callOnLuas('goodNoteHitPre', [notes.members.indexOf(note), Math.abs(note.noteData), note.noteType, note.isSustainNote], false, hudExcl);
			legacyPreStop = (result == LuaUtils.Function_Stop && _lastLuaStopWasLegacyNoteHitPre);
			if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) result = callOnHScript('goodNoteHitPre', [note], false, hudExcl);
		}
		else
		{
			_lastLuaStopWasLegacyNoteHitPre = false;
			result = callOnLuas('opponentNoteHitPre', [notes.members.indexOf(note), Math.abs(note.noteData), note.noteType, note.isSustainNote]);
			legacyPreStop = (result == LuaUtils.Function_Stop && _lastLuaStopWasLegacyNoteHitPre);
			if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) result = callOnHScript('opponentNoteHitPre', [note]);
		}

		if(result == LuaUtils.Function_Stop && !legacyPreStop) return;

		var vsliceDispatchedPre = false;
		if (!isRightSideNote && !note.isSustainNote && backend.VSliceModCompat.isActive())
		{
			// official funkin dispatches onNoteHit before opponent singing, strum confirm, hold covers, and vocal unmute
			// so scripts (e.g. dead-opponent cutscene easter eggs) can call event.cancelEvent
			var vsliceHitEv:Dynamic = backend.VSliceModCompat.makeNoteHitEvent(note, false);
			callOnHScript('onNoteHit', [vsliceHitEv]);
			vsliceDispatchedPre = true;
			if (vsliceHitEv.eventCanceled == true)
			{
				note.hitByOpponent = true;
				note.ignoreNote = true;
				return;
			}
		}

		if (songName != 'tutorial')
			camZooming = true;

		if(note.noteType == 'Hey!' && sideChar != null && sideChar.hasAnimation('hey'))
		{
			sideChar.playAnim('hey', true);
			sideChar.specialAnim = true;
			sideChar.heyTimer = 0.6;
		}
		else if(!note.noAnimation)
		{
			var char:Character = sideChar;
			var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(SONG), note.noteData).dir;
			var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, singDir)))] + note.animSuffix;
			if(note.gfNote) char = gf;

			if(char != null)
			{
				if (isVSliceSession() && (note.animSuffix == null || note.animSuffix.length == 0) && note.noteType != null && note.noteType.length > 0)
				{
					var mergedSfx:String = backend.VSliceModCompat.getMergedCharacterNoteAnimSuffix(char.curCharacter, note.noteType);
					if (mergedSfx != null && mergedSfx.length > 0)
						animToPlay += mergedSfx;
				}
				var resolvedAnim = resolveCharAnimFallback(char, animToPlay);
				if (resolvedAnim.length > 0) animToPlay = resolvedAnim;
				var canPlay = true;
				if(note.isSustainNote)
				{
					var holdAnim = animToPlay + '-hold';
					if(char.animation.exists(holdAnim)) animToPlay = holdAnim;
					if(char.getAnimationName() == holdAnim || char.getAnimationName() == holdAnim + '-loop') canPlay = false;
				}

				if(char.vsliceNoAutoDance && char.specialAnim && !char.isAnimationFinished()) canPlay = false;
				if(canPlay) char.playAnim(animToPlay, true);
				char.holdTimer = 0;
			}
		}

		if (isOnlineMatch())
			setRemoteVocalsVolume(1);
		else if (opponentVocals != null && opponentVocals.length > 0)
		{
			if (!backend.VSliceModCompat.isActive() || !_vsliceOpponentVocalsMuted)
				opponentVocals.volume = 1;
		}
		else if (vocals != null)
			vocals.volume = 1;
		strumPlayAnim(!isRightSideNote, Std.int(Math.abs(note.noteData)), Conductor.stepCrochet * 1.25 / 1000 / playbackRate);
		note.hitByOpponent = true;

		if (isRightSideNote)
		{
			var savedScore:Int = songScore;
			var savedCombo:Int = combo;
			var savedMisses:Int = songMisses;
			var savedHits:Int = songHits;
			var hudExcl:Array<String> = getHudOnlyGlobalScriptNames();
			stagesFunc(function(stage:BaseStage) stage.goodNoteHit(note));
			var res:Dynamic = callLuaNoteCallback('goodNoteHit', notes.members.indexOf(note), note.noteData, note.noteType, note.isSustainNote, true, hudExcl);
			if(res != LuaUtils.Function_Stop && res != LuaUtils.Function_StopHScript && res != LuaUtils.Function_StopAll) callOnHScript('goodNoteHit', [note], false, hudExcl);
			if (backend.VSliceModCompat.isActive())
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(note, true)]);
			songScore = savedScore;
			combo = savedCombo;
			songMisses = savedMisses;
			songHits = savedHits;
		}
		else
		{
			stagesFunc(function(stage:BaseStage) stage.opponentNoteHit(note));
			var res:Dynamic = callLuaNoteCallback('opponentNoteHit', notes.members.indexOf(note), note.noteData, note.noteType, note.isSustainNote, false);
			if(res != LuaUtils.Function_Stop && res != LuaUtils.Function_StopHScript && res != LuaUtils.Function_StopAll) callOnHScript('opponentNoteHit', [note]);
			if (backend.VSliceModCompat.isActive() && !note.isSustainNote && !vsliceDispatchedPre)
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(note, false)]);
		}

		if (shouldUseVSliceSustainForNote(note) && !note.isSustainNote && note.vsliceTrail != null && note.vsliceTrail.alive)
			onVSliceHoldStart(note.vsliceTrail, isRightSideNote);

		if (!note.isSustainNote) invalidateNote(note);
	}

	public function goodNoteHit(note:Note)
	{
		if(note.wasGoodHit) return;
		if (isOnlineMatch() && !isLocalNote(note)) return;
		if(cpuControlled && online.competitive.CompetitiveReplay.activeRecorder != null)
			online.competitive.CompetitiveReplay.activeRecorder.botplayUsed = true;
		if(cpuControlled && (note.ignoreNote || !note.vsliceScoreable)) return;

		var isSus:Bool = note.isSustainNote; //GET OUT OF MY HEAD, GET OUT OF MY HEAD, GET OUT OF MY HEAD
		var leData = Math.round(Math.abs(note.noteData));
		var leType:String = note.noteType;

		var isOnlineDadHit = (isOnlineMatch() && !onlinePlaysAsBF() && onlineForcedSingleSide == 0 && !note.mustPress);
		var result:Dynamic = null;
		if (!isOnlineDadHit)
		{
			_lastLuaStopWasLegacyNoteHitPre = false;
			result = callOnLuas('goodNoteHitPre', [notes.members.indexOf(note), leData, leType, isSus]);
			var legacyPreStop = (result == LuaUtils.Function_Stop && _lastLuaStopWasLegacyNoteHitPre);
			if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) result = callOnHScript('goodNoteHitPre', [note]);
			if(result == LuaUtils.Function_Stop && !legacyPreStop) return;
		}

		var vslicePlayerDispatchedPre = false;
		if (!isOnlineDadHit && !note.isSustainNote && backend.VSliceModCompat.isActive())
		{
			// Official Funkin dispatches onNoteHit before singing, strum confirm, combo, vocals, and health changes
			// so NoteKind/song scripts can cancel the normal hit (and optionally call strumline.hitNote themselves).
			var vsliceHitEv:Dynamic = backend.VSliceModCompat.makeNoteHitEvent(note, true);
			callOnHScript('onNoteHit', [vsliceHitEv]);
			vslicePlayerDispatchedPre = true;
			if (vsliceHitEv.eventCanceled == true)
			{
				if (note.isSustainNote && note.alive && note.exists)
					note.wasGoodHit = true;
				return;
			}
		}

		note.wasGoodHit = true;

		if (note.hitsoundVolume > 0 && !note.hitsoundDisabled)
		{
			var hsKey:String = note.hitsound;
			var hsSnd:openfl.media.Sound = _hitsoundCache.get(hsKey);
			if (hsSnd == null && !_hitsoundCache.exists(hsKey))
			{
				hsSnd = Paths.sound(hsKey);
				_hitsoundCache.set(hsKey, hsSnd);
			}
			if (hsSnd != null)
				FlxG.sound.play(hsSnd, note.hitsoundVolume);
		}

		if(!note.hitCausesMiss) //Common notes
		{
			var sentSingAnim = '';
			var sentSpecialAnim = false;
			var sentIsGF = false;
			if(!note.noAnimation)
			{
				var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(SONG), note.noteData).dir;
				var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, singDir)))] + note.animSuffix;

				var char:Character = getLocalChar();
				var animCheck = 'hey';
				if(note.gfNote)
				{
					char = gf;
					animCheck = 'cheer';
					sentIsGF = true;
				}

				if(char != null)
				{
					if (isVSliceSession() && (note.animSuffix == null || note.animSuffix.length == 0) && note.noteType != null && note.noteType.length > 0)
					{
						var mergedSfx:String = backend.VSliceModCompat.getMergedCharacterNoteAnimSuffix(char.curCharacter, note.noteType);
						if (mergedSfx != null && mergedSfx.length > 0)
							animToPlay += mergedSfx;
					}
					var rawAnimToSend = animToPlay;
					var resolvedAnim = resolveCharAnimFallback(char, animToPlay);
					if (resolvedAnim.length > 0) animToPlay = resolvedAnim;
					var canPlay = true;
					if(note.isSustainNote)
					{
						var holdAnim = animToPlay + '-hold';
						if(char.animation.exists(holdAnim)) animToPlay = holdAnim;
						if(char.getAnimationName() == holdAnim || char.getAnimationName() == holdAnim + '-loop') canPlay = false;
					}
	
					if(char.vsliceNoAutoDance && char.specialAnim && !char.isAnimationFinished()) canPlay = false;
					if(canPlay)
					{
						char.playAnim(animToPlay, true);
						sentSingAnim = rawAnimToSend;
					}
					char.holdTimer = 0;

					if(note.noteType == 'Hey!')
					{
						if(char.hasAnimation(animCheck))
						{
							char.playAnim(animCheck, true);
							char.specialAnim = true;
							char.heyTimer = 0.6;
							sentSingAnim = animCheck;
							sentSpecialAnim = true;
						}
					}
				}
			}

			if(!cpuControlled)
			{
				var spr = getLocalStrums().members[note.noteData];
				if(spr != null) spr.playAnim('confirm', true);
			}
			else strumPlayAnim(isOnlineMatch() && !onlinePlaysAsBF(), Std.int(Math.abs(note.noteData)), Conductor.stepCrochet * 1.25 / 1000 / playbackRate);
			setLocalVocalsVolume(1);

			if (!note.isSustainNote && note.vsliceScoreable)
			{
				combo++;
				if(combo > 9999) combo = 9999;
				if(combo > onlineMaxCombo) onlineMaxCombo = combo;
				var useVSlicePop:Bool = (isVSliceSession() && comboPopUps != null && comboPopUps.noteStyle != null && Std.isOfType(comboPopUps.noteStyle, backend.VSliceModCompat.VSliceNoteStyle));
				if (useVSlicePop)
				{
					var prevSR:Bool = showRating;
					var prevSC:Bool = showCombo;
					var prevSCN:Bool = showComboNum;
					showRating = false;
					showCombo = false;
					showComboNum = false;
					popUpScore(note);
					showRating = prevSR;
					showCombo = prevSC;
					showComboNum = prevSCN;
					spawnVSliceStylePopUp((note.rating != null && note.rating.length > 0) ? note.rating : 'sick', combo);
				}
				else
				{
					popUpScore(note);
				}
				if (gf != null && gf.isVSliceChar)
				{
					if (note.rating == 'bad' || note.rating == 'shit')
						gf.playComboDropAnimation(combo);
					else
						gf.playComboAnimation(combo);
				}
			}
			var gainHealth:Bool = note.vsliceScoreable; // prevent health gain, *if* sustains are treated as a singular note
			if (guitarHeroSustains && note.isSustainNote) gainHealth = false;
			if (gainHealth) health += note.hitHealth * healthGain;

			if (isOnlineMatch())
			{
				_onlineLastLocalHitTime = Conductor.songPosition;
				setLocalVocalsVolume(1);
				if (!onlinePlaysAsBF() && songName != 'tutorial')
					camZooming = true;
				var accPct:Float = Math.isNaN(ratingPercent) ? 100.0 : (ratingPercent * 100.0);
				var sicks:Int = ratingsData.length > 0 ? ratingsData[0].hits : 0;
				var goods:Int = ratingsData.length > 1 ? ratingsData[1].hits : 0;
				var bads:Int = ratingsData.length > 2 ? ratingsData[2].hits : 0;
				var shits:Int = ratingsData.length > 3 ? ratingsData[3].hits : 0;
				var sentRat:String = (note.rating != null && note.rating.length > 0) ? note.rating : '';
				online.OnlineManager.sendNoteHit(
					note.strumTime - ClientPrefs.data.noteOffset,
					note.noteData,
					note.isSustainNote,
					sentRat,
					songScore,
					songMisses,
					onlineMaxCombo,
					sicks,
					goods,
					bads,
					shits,
					accPct,
					sentSingAnim,
					sentIsGF,
					sentSpecialAnim
				);
				refreshOnlineOppHud();
			}

		}
		else //Notes that count as a miss if you hit them (Hurt notes for example)
		{
			if(!note.noMissAnimation)
			{
				switch(note.noteType)
				{
					case 'Hurt Note':
						if(boyfriend.hasAnimation('hurt'))
						{
							boyfriend.playAnim('hurt', true);
							boyfriend.specialAnim = true;
						}
				}
			}

			noteMiss(note);
			if(!note.noteSplashData.disabled && !note.isSustainNote) spawnNoteSplashOnNote(note);
		}

		if (isOnlineDadHit)
		{
			stagesFunc(function(stage:BaseStage) stage.opponentNoteHit(note));
			var oppRes:Dynamic = callLuaNoteCallback('opponentNoteHit', notes.members.indexOf(note), leData, leType, isSus, false);
			if(oppRes != LuaUtils.Function_Stop && oppRes != LuaUtils.Function_StopHScript && oppRes != LuaUtils.Function_StopAll) callOnHScript('opponentNoteHit', [note]);
			// also route local opponent hits to HUD-only global /scripts/ scripts
			// that only implement goodNoteHit and not opponentNoteHit
			if (!note.hitCausesMiss)
				callHudOnlyGlobalScriptsGoodNoteHit(note);
			if (backend.VSliceModCompat.isActive() && !note.isSustainNote)
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(note, false)]);
		}
		else
		{
			stagesFunc(function(stage:BaseStage) stage.goodNoteHit(note));
			var result:Dynamic = LuaUtils.Function_Continue;
			withOnlineLocalStrumGlobals(function()
			{
				result = callLuaNoteCallback('goodNoteHit', notes.members.indexOf(note), leData, leType, isSus, !_onlineInLocalGoodNoteHit);
			});
			if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) callOnHScript('goodNoteHit', [note]);
			if (backend.VSliceModCompat.isActive() && !note.isSustainNote && !vslicePlayerDispatchedPre)
				callOnHScript('onNoteHit', [backend.VSliceModCompat.makeNoteHitEvent(note, true)]);
		}
		if (vsliceSustains && !note.isSustainNote && !note.hitCausesMiss && note.vsliceTrail != null && note.vsliceTrail.alive)
			onVSliceHoldStart(note.vsliceTrail, true);

		if(!note.isSustainNote) invalidateNote(note);
	}

	public function invalidateNote(note:Note) {
		note.kill();
		notes.remove(note, true);
		note.destroy();
	}

	public function spawnNoteSplashOnNote(note:Note) {
		if(note != null) {
			if (backend.VSliceModCompat.isActive())
			{
				var vsSt = backend.VSliceModCompat.getActiveNoteStyleAssets();
				if (vsSt != null && vsSt.splashDisabled == true) return;
			}
			var targetStrums = (note.hitByOpponent || !isLocalNote(note)) ? getRemoteStrums() : getLocalStrums();
			if (targetStrums != null && note.noteData >= 0 && note.noteData < targetStrums.length) {
				var strum:StrumNote = targetStrums.members[note.noteData];
				if(strum != null)
					spawnNoteSplash(strum.x, strum.y, note.noteData, note, strum);
			}
		}
	}

	public function spawnNoteSplash(x:Float = 0, y:Float = 0, ?data:Int = 0, ?note:Note, ?strum:StrumNote) {
		var splash:NoteSplash = grpNoteSplashes.recycle(NoteSplash);
		splash.babyArrow = strum;
		splash.spawnSplashNote(x, y, data, note);
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		FlxG.worldBounds.set(0, 0, FlxG.width, FlxG.height);
		backend.WidescreenUtil.refitFullScreenOverlays();
		if (edgeMirrors != null)
		{
			edgeMirrors.sync(this.members);
			edgeMirrors.syncCameras();
		}
	}

	override function destroy() {
		_vsliceInitCamFilters = [];
		_vsliceInitGameFilters = null;
		_vsliceInitCharShaders.clear();
		clearOnlineFairPlayToast();
		if (_onlineWaitArcBmp != null) { try { _onlineWaitArcBmp.dispose(); } catch (_:Dynamic) {} _onlineWaitArcBmp = null; }
		if (!options.OptionsState.onPlayState)
			restoreClientPrefsSnapshot();
		backend.KeepPitchUtil.clear();
		mobile.TouchHitbox.forceHitboxForSong = false;
		FlxTimer.globalManager.clear();
		FlxTween.globalManager.clear();
		if (cne != null)
		{
			var c = cne;
			cne = null;
			c.destroy(_superDestroy);
			if (instance == this) instance = null;
			return;
		}
		if (_comboSprPool != null)
		{
			for (s in _comboSprPool)
				if (s != null) s.destroy();
			_comboSprPool.resize(0);
		}
		if (_popUpGfxCache != null) _popUpGfxCache.clear();
		if (_hitsoundCache != null) _hitsoundCache.clear();
		backend.VSliceModCompat.resetSongStoryState();
		backend.VSliceModCompat.VSliceNoteStyleRegistry.clearCache();
		if (modchartRuntime != null)
		{
			modchartRuntime.destroy();
			modchartRuntime = null;
		}
		cancelVSliceCameraTweens();
		if (edgeMirrors != null)
		{
			edgeMirrors.destroy();
			edgeMirrors = null;
		}
		if (psychlua.CustomSubstate.instance != null)
		{
			closeSubState();
			resetSubState();
		}

		#if LUA_ALLOWED
		if (luaArray != null)
		{
			for (lua in luaArray)
			{
				if (lua != null)
				{
					try { lua.call('onDestroy', []); } catch (_:Dynamic) {}
					try { lua.stop(); } catch (_:Dynamic) {}
				}
			}
		}
		luaArray = null;
		FunkinLua.customFunctions.clear();
		FunkinLua.lastCalledScript = null;
		// linc_luajit's static Lua_helper.callbacks holds closures capturing game:PlayState & FunkinLua
		// every Lua state is now closed above
		try { llua.Lua.Lua_helper.callbacks.clear(); } catch (_:Dynamic) {}
		#end

		#if HSCRIPT_ALLOWED
		if (hscriptArray != null)
		{
			for (script in hscriptArray)
				if(script != null)
				{
					try
					{
						if(script.exists('onDestroy')) script.call('onDestroy');
					}
					catch (_:Dynamic) {}
					try { script.destroy(); } catch (_:Dynamic) {}
				}
		}

		hscriptArray = null;
		activePsychHScriptDepth = 0;
		_psychHScriptOwnedBasics = [];
		_initialPsychHScripts = [];
		psychlua.HScript.clearCustomStaticClassScripts();
		psychlua.HScript.CustomInterp.shaderUniformMap.clear();
		psychlua.HScript.CustomInterp.characterVarsMap.clear();
		psychlua.HScript.CustomInterp.destroyedBasicsMap.clear();
		backend.VSliceModCompat.clearRuntimeHandlers();
		var wasResettingState:Bool = backend.MusicBeatState.isResettingState;
		if (instance == this && !options.OptionsState.onPlayState && !wasResettingState)
		{
			backend.VSliceModCompat.clearActiveSongContext();
			prevCamFollow = null;
		}
		backend.MusicBeatState.isResettingState = false;
		if (vslicePlayerStrumScale != null) { try { FlxTween.cancelTweensOf(vslicePlayerStrumScale); vslicePlayerStrumScale.destroy(); } catch (_:Dynamic) {} vslicePlayerStrumScale = null; }
		if (vsliceOppStrumScale != null) { try { FlxTween.cancelTweensOf(vsliceOppStrumScale); vsliceOppStrumScale.destroy(); } catch (_:Dynamic) {} vsliceOppStrumScale = null; }
		if (vslicePlayerStrumDirectScale != null) { try { FlxTween.cancelTweensOf(vslicePlayerStrumDirectScale); vslicePlayerStrumDirectScale.destroy(); } catch (_:Dynamic) {} vslicePlayerStrumDirectScale = null; }
		if (vsliceOppStrumDirectScale != null) { try { FlxTween.cancelTweensOf(vsliceOppStrumDirectScale); vsliceOppStrumDirectScale.destroy(); } catch (_:Dynamic) {} vsliceOppStrumDirectScale = null; }
		#end
		stagesFunc(function(stage:BaseStage) stage.destroy());
		stages = [];

		#if VIDEOS_ALLOWED
		if(videoCutscene != null)
		{
			videoCutscene.destroy();
			videoCutscene = null;
		}
		#end

		FlxG.stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyPress);
		FlxG.stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyRelease);

		if (FlxG.cameras != null && FlxG.cameras.list != null)
		{
			for (cam in FlxG.cameras.list)
			{
				if (cam != null)
				{
					cam.setFilters([]);
					backend.PsychCamera.disposeCameraFilterFBOs(cam);
				}
			}
		}
		if (FlxG.camera != null) { FlxG.camera.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(FlxG.camera); }
		if (camHUD != null) { camHUD.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camHUD); }
		if (camOther != null) { camOther.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camOther); }
		if (camHitbox != null) { camHitbox.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camHitbox); }
		if (camEdgeHUD != null) { camEdgeHUD.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camEdgeHUD); }
		if (camEdgeOther != null) { camEdgeOther.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camEdgeOther); }
		if (camMobile != null) { camMobile.setFilters([]); backend.PsychCamera.disposeCameraFilterFBOs(camMobile); }
		if (FlxG.game != null) FlxG.game.setFilters([]);
		if (FlxG.camera != null)
		{
			FlxG.camera.angle = 0;
			FlxG.camera.targetOffset.set(0, 0);
			FlxG.camera.stopFX();
		}

		// stop & detach song vocals from FlxG.sound.list so their PCM AudioBuffers are eligible for immediate eviction
		for (sndTrack in [vocals, opponentVocals])
		{
			if (sndTrack != null)
			{
				try { sndTrack.stop(); } catch (_:Dynamic) {}
				try { if (FlxG.sound != null && FlxG.sound.list != null) FlxG.sound.list.remove(sndTrack, true); } catch (_:Dynamic) {}
				try { sndTrack.destroy(); } catch (_:Dynamic) {}
			}
		}
		vocals = null;
		opponentVocals = null;
		inst = null;

		#if FLX_PITCH if (FlxG.sound.music != null) FlxG.sound.music.pitch = 1; #end
		backend.KeepPitchUtil.clear();
		FlxG.animationTimeScale = 1;

		Note.globalRgbShaders = [];
		backend.NoteTypesConfig.clearNoteTypesData();

		// destroy inactive swapped characters in boyfriendMap / dadMap / gfMap
		inline function destroyInactiveCharMap(map:Map<String, Character>, activeChar:Character, grp:flixel.group.FlxSpriteGroup)
		{
			if (map == null) return;
			for (ch in map)
			{
				if (ch != null && ch != activeChar && (grp == null || grp.members == null || !grp.members.contains(ch)))
				{
					try { ch.destroy(); } catch (_:Dynamic) {}
				}
			}
			map.clear();
		}
		destroyInactiveCharMap(boyfriendMap, boyfriend, boyfriendGroup);
		destroyInactiveCharMap(dadMap, dad, dadGroup);
		destroyInactiveCharMap(gfMap, gf, gfGroup);
		if (_onlineExtraCharCache != null)
		{
			for (pid => pMap in _onlineExtraCharCache)
			{
				var activeEx = onlineExtraChars.get(pid);
				var trEx = _onlineExtraTrack.get(pid);
				var exGrp = (trEx != null && trEx.bfSide) ? boyfriendGroup : dadGroup;
				destroyInactiveCharMap(pMap, activeEx, exGrp);
			}
			_onlineExtraCharCache.clear();
		}

		if (unspawnNotes != null)
		{
			for (unNote in unspawnNotes)
				if (unNote != null) try unNote.destroy() catch (_:Dynamic) {}
			unspawnNotes = [];
		}
		eventNotes = [];

		// collect all FlxBasics already owned by PlayState.members so we destroy un-added mod sprites/videos/atlases
		var ownedBasics:haxe.ds.ObjectMap<flixel.FlxBasic, Bool> = new haxe.ds.ObjectMap();
		function collectOwnedBasics(list:Array<Dynamic>)
		{
			if (list == null) return;
			for (m in list)
			{
				if (m == null) continue;
				if (Std.isOfType(m, flixel.FlxBasic))
					ownedBasics.set(cast m, true);
				if (Std.isOfType(m, flixel.group.FlxGroup.FlxTypedGroup))
				{
					var g:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast m;
					if (g.members != null) collectOwnedBasics(cast g.members);
				}
				else if (Std.isOfType(m, flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup))
				{
					var sg:flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup<Dynamic> = cast m;
					if (sg.members != null) collectOwnedBasics(cast sg.members);
				}
			}
		}
		collectOwnedBasics(cast members);

		var orphanBasics:Array<flixel.FlxBasic> = [];
		inline function harvestOrphan(v:Dynamic)
		{
			// PlayState.destroy nulls members before the incoming state's create runs)
			if (v != null && Std.isOfType(v, flixel.FlxBasic) && !Std.isOfType(v, flixel.FlxState))
			{
				var fb:flixel.FlxBasic = cast v;
				if (!ownedBasics.exists(fb))
				{
					ownedBasics.set(fb, true);
					orphanBasics.push(fb);
				}
			}
		}
		if (legacyLuaSprites != null)
		{
			for (v in legacyLuaSprites) harvestOrphan(v);
			legacyLuaSprites.clear();
		}
		if (legacyObjectSprites != null)
		{
			for (v in legacyObjectSprites) harvestOrphan(v);
			legacyObjectSprites.clear();
		}
		if (variables != null)
		{
			for (v in variables) harvestOrphan(v);
			variables.clear();
		}
		if (runtimeShaders != null) runtimeShaders.clear();
		NoteSplash.configs.clear();
		NoteSplash.clearSplashCache();
		Note.clearSkinExistsCache();
		mobile.TouchHitbox.clearDynamicVisualCaches();
		objects.VSliceSustainTrail.clearCache();
		if (_onlineInfoBannerTimer != null) { try _onlineInfoBannerTimer.cancel() catch (_:Dynamic) {} _onlineInfoBannerTimer = null; }
		onlineExtraChars.clear();
		_onlineExtraTrack.clear();
		_onlineExtraTrackCount = 0;
		onlineCanonicalStrums.clear();
		backend.WidescreenUtil.clearScreenCenterTracking();
		_onlineLockStarts.clear();
		_onlineDynStrumPrevSnap.clear();
		_onlineDynStrumSettleTimer = 0;
		_onlineDynStrumQuietTime = 0;
		_onlineDynStrumNeedsRefresh = false;
		backend.Mods.onlineModCacheRoot = '';
		backend.Mods.onlineStrictCacheOnly = false;
		backend.Mods.onlineManifestAllowed = null;
		Paths.clearModPathCaches();
		backend.VSliceModCompat.onlineForceActive = false;
		online.OnlineManager.restoreMatchShadersOverride();
		online.OnlineManager.clearGameplayCallbacks();
		online.competitive.CompetitiveReplay.clearActive();
		instance = null;
		super.destroy();
		for (fb in orphanBasics)
		{
			try { fb.destroy(); } catch (_:Dynamic) {}
		}
		_missRgbTweens.clear();
		_onlineSpecialAnimSongPos.clear();
		_onlineLockedBfChar = null;
		_onlineLockedDadChar = null;
		_onlineBfVirtPos.clear();
		_onlineDadVirtPos.clear();
		_onlineBfVirtAlign.clear();
		_onlineDadVirtAlign.clear();
		_localCoopP2Notes = [];
		soloEmoteBtn = null;
		_onlineBfCurDx = 0.0;
		_onlineBfCurDy = 0.0;
		_onlineDadCurDx = 0.0;
		_onlineDadCurDy = 0.0;
		_onlineBfIdleBounds = null;
		_onlineDadIdleBounds = null;
		_onlineBfPosProxy = null;
		_onlineDadPosProxy = null;
		_onlineBfProxyStack = [];
		_onlineDadProxyStack = [];
		boyfriend = null;
		dad = null;
		gf = null;
	}

	var lastStepHit:Int = -1;
	override function stepHit()
	{
		super.stepHit();

		if(curStep == lastStepHit) {
			return;
		}

		lastStepHit = curStep;
		if (_vsliceBopActive && cameraZoomRate > 0.0 && camZooming && ClientPrefs.data.camZooms && camHUD.zoom < 1.35 * defaultHUDCameraZoom && curStep >= 0)
		{
			var rateSteps = Std.int(Math.round(cameraZoomRate * 4.0));
			var offSteps = Std.int(Math.round(cameraZoomRateOffset * 4.0));
			if (rateSteps > 0 && (((curStep + offSteps) % rateSteps) == 0))
			{
				cameraBopMultiplier = cameraBopIntensity;
				FlxG.camera.zoom = defaultCamZoom * cameraBopMultiplier;
				camHUD.zoom += hudCameraZoomIntensity * defaultHUDCameraZoom;
			}
		}
		if (isVSliceSession())
		{
			if (curStep >= 0)
			{
				if (iconP1 != null && iconP1.shouldBop && iconP1.bopEvery > 0 && iconP1.bopEvery != 4 && (curStep % iconP1.bopEvery == 0))
				{
					iconP1.scale.set(1.2, 1.2);
					iconP1.updateHitbox();
				}
				if (iconP2 != null && iconP2.shouldBop && iconP2.bopEvery > 0 && iconP2.bopEvery != 4 && (curStep % iconP2.bopEvery == 0))
				{
					iconP2.scale.set(1.2, 1.2);
					iconP2.updateHitbox();
				}
			}
		}
		setOnScripts('curStep', curStep);
		callOnScripts('onStepHit');
		if (isVSliceSession())
		{
			backend.VSliceModCompat.VSliceConductorProxy.dispatchStepHit();
			backend.VSliceModCompat.getConductorProxy().onStepHit.dispatch();
		}
	}

	var lastBeatHit:Int = -1;

	override function beatHit()
	{
		if(lastBeatHit >= curBeat) {
			//trace('BEAT HIT: ' + curBeat + ', LAST HIT: ' + lastBeatHit);
			return;
		}

		if (generatedMusic)
			notes.sort(FlxSort.byY, isEffectiveDownScroll() ? FlxSort.ASCENDING : FlxSort.DESCENDING);

		if (isVSliceSession())
		{
			backend.VSliceModCompat.onStageBeatHit(this, curBeat);
		}
		if (_autoABot != null)
		{
			_autoABot.beatHit();
		}

		if (iconP1 != null && (!isVSliceSession() || (iconP1.shouldBop && iconP1.bopEvery == 4)))
		{
			iconP1.scale.set(1.2, 1.2);
			iconP1.updateHitbox();
		}
		if (iconP2 != null && (!isVSliceSession() || (iconP2.shouldBop && iconP2.bopEvery == 4)))
		{
			iconP2.scale.set(1.2, 1.2);
			iconP2.updateHitbox();
		}

		characterBopper(curBeat);

		super.beatHit();
		lastBeatHit = curBeat;

		setOnScripts('curBeat', curBeat);
		callOnScripts('onBeatHit');
	}

	public function characterBopper(beat:Int)
	{
		var gfInterval:Int = (gf != null) ? Math.round(gfSpeed * gf.danceEveryNumBeats) : 0;
		if (gf != null && gfInterval > 0 && beat % gfInterval == 0 && !gf.getAnimationName().startsWith('sing') && !gf.stunned)
			gf.dance();
		if (boyfriend != null && boyfriend.danceEveryNumBeats > 0 && beat % boyfriend.danceEveryNumBeats == 0 && !boyfriend.getAnimationName().startsWith('sing') && !boyfriend.stunned)
			boyfriend.dance();
		if (dad != null && dad.danceEveryNumBeats > 0 && beat % dad.danceEveryNumBeats == 0 && !dad.getAnimationName().startsWith('sing') && !dad.stunned)
			dad.dance();
		if (isOnlineMatch())
		{
			for (ex in onlineExtraChars)
			{
				if (ex != null && ex.danceEveryNumBeats > 0 && beat % ex.danceEveryNumBeats == 0 && !ex.getAnimationName().startsWith('sing') && !ex.stunned)
					ex.dance();
			}
			// return remote BF to idle when local player is dad
			if (!onlinePlaysAsBF() && boyfriend != null && boyfriend.getAnimationName().startsWith('sing')
				&& boyfriend.holdTimer >= Conductor.stepCrochet * (0.0011 #if FLX_PITCH / (FlxG.sound.music != null ? FlxG.sound.music.pitch : 1.0) #end) * boyfriend.singDuration)
			{
				boyfriend.dance();
				boyfriend.holdTimer = 0;
			}
		}
	}

	public function playerDance()
	{
		var char:Character = getLocalChar();
		if (char == null) return;
		var anim:String = char.getAnimationName();
		if(char.holdTimer > Conductor.stepCrochet * (0.0011 #if FLX_PITCH / (FlxG.sound.music != null ? FlxG.sound.music.pitch : 1.0) #end) * char.singDuration && anim.startsWith('sing') && !anim.endsWith('miss'))
			char.dance();
	}

	override function sectionHit()
	{
		if (SONG.notes[curSection] != null)
		{
			if (generatedMusic && !endingSong && !isCameraOnForcedPos && vsliceCamFollowTween == null
				&& !(backend.VSliceModCompat.isActive() && (_vsliceChartHasFocusEvents || _vsliceScriptOwnsCameraFollow)))
				moveCameraSection();

			if (!isNotesOnlyMode() && camZooming && FlxG.camera.zoom < 1.35 && ClientPrefs.data.camZooms && !_vsliceBopConfigured && !_vsliceBopActive && cameraZoomRate > 0.0)
			{
				FlxG.camera.zoom += 0.015 * camZoomingMult;
				camHUD.zoom += 0.03 * camZoomingMult;
			}

			if (SONG.notes[curSection].changeBPM)
			{
				Conductor.bpm = SONG.notes[curSection].bpm;
				setOnScripts('curBpm', Conductor.bpm);
				setOnScripts('crochet', Conductor.crochet);
				setOnScripts('stepCrochet', Conductor.stepCrochet);
			}
			setOnScripts('mustHitSection', SONG.notes[curSection].mustHitSection);
			setOnScripts('altAnim', SONG.notes[curSection].altAnim);
			setOnScripts('gfSection', SONG.notes[curSection].gfSection);
		}
		super.sectionHit();

		setOnScripts('curSection', curSection);
		callOnScripts('onSectionHit');
		if (isVSliceSession())
		{
			backend.VSliceModCompat.VSliceConductorProxy.dispatchMeasureHit();
			backend.VSliceModCompat.getConductorProxy().onMeasureHit.dispatch();
		}
	}

	#if LUA_ALLOWED
	public function startLuasNamed(luaFile:String)
	{
		#if MODS_ALLOWED
		var luaToLoad:String = Paths.modFolders(luaFile);
		if(!FileSystem.exists(luaToLoad))
			luaToLoad = Paths.getSharedPath(luaFile);

		if(Paths.anyExists(luaToLoad, TEXT))
		#elseif sys
		var luaToLoad:String = Paths.getSharedPath(luaFile);
		if(OpenFlAssets.exists(luaToLoad))
		#end
		{
			if (isBlockedCustomPauseScript(luaToLoad)) return false;
			if (isNotesOnlyMode() && !luaFile.toLowerCase().startsWith('custom_notetypes/') && !isNotesOnlyAllowedScript(luaToLoad)) return false;
			for (script in luaArray)
				if(script.scriptName == luaToLoad) return false;

			new FunkinLua(luaToLoad);
			return true;
		}
		return false;
	}
	#end

	#if HSCRIPT_ALLOWED
	public function startHScriptsNamed(scriptFile:String)
	{
		#if MODS_ALLOWED
		var scriptToLoad:String = Paths.modFolders(scriptFile);
		if(!FileSystem.exists(scriptToLoad))
			scriptToLoad = Paths.getSharedPath(scriptFile);
		#else
		var scriptToLoad:String = Paths.getSharedPath(scriptFile);
		#end

		if(Paths.anyExists(scriptToLoad, TEXT))
		{
			if (isBlockedCustomPauseScript(scriptToLoad)) return false;
			if (isNotesOnlyMode() && !scriptFile.toLowerCase().startsWith('custom_notetypes/') && !isNotesOnlyAllowedScript(scriptToLoad)) return false;
			if (Iris.instances.exists(scriptToLoad)) return false;

			initHScript(scriptToLoad);
			return true;
		}
		return false;
	}

	function resetVSliceScriptsOnRestart()
	{
		if (!backend.VSliceModCompat.isActive()) return;
		_vsliceBopActive = false;
		_vsliceBopConfigured = false;
		_vsliceBopRate = 4.0;
		_vsliceBopOffset = 0.0;
		_vsliceBopIntensity = 1.0;
		cameraBopMultiplier = 1.0;
		cameraBopIntensity = 1.015;
		hudCameraZoomIntensity = 0.03;
		defaultHUDCameraZoom = 1.0;
		cameraZoomRate = 4.0;
		cameraZoomRateOffset = 0.0;
		if (vslicePlayerStrumScale != null) { try { FlxTween.cancelTweensOf(vslicePlayerStrumScale); } catch (_:Dynamic) {} vslicePlayerStrumScale.set(1.0, 1.0); }
		if (vsliceOppStrumScale != null) { try { FlxTween.cancelTweensOf(vsliceOppStrumScale); } catch (_:Dynamic) {} vsliceOppStrumScale.set(1.0, 1.0); }
		if (vslicePlayerStrumDirectScale != null) { try { FlxTween.cancelTweensOf(vslicePlayerStrumDirectScale); } catch (_:Dynamic) {} vslicePlayerStrumDirectScale.set(1.0, 1.0); }
		if (vsliceOppStrumDirectScale != null) { try { FlxTween.cancelTweensOf(vsliceOppStrumDirectScale); } catch (_:Dynamic) {} vsliceOppStrumDirectScale.set(1.0, 1.0); }

		if (FlxG.camera != null)
		{
			FlxTween.cancelTweensOf(FlxG.camera);
			FlxG.camera.angle = 0;
			FlxG.camera.targetOffset.set(0, 0);
			FlxG.camera.stopFX();
		}
		if (camHUD != null)
		{
			FlxTween.cancelTweensOf(camHUD);
			camHUD.angle = 0;
			camHUD.stopFX();
		}
		if (camCutscene != null)
		{
			FlxTween.cancelTweensOf(camCutscene);
			camCutscene.angle = 0;
			camCutscene.alpha = 1;
			camCutscene.stopFX();
		}

		var vsliceHideBfS = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideBoyfriend;
		var vsliceHideDadS = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideOpponent;
		var vsliceHideGfS = backend.VSliceModCompat.isActive() && backend.VSliceModCompat.activeHideGirlfriend;
		for (ch in [boyfriend, dad, gf])
		{
			if (ch == null || !ch.alive || ch.animation == null) continue;
			FlxTween.cancelTweensOf(ch);
			ch.resetVSliceDanceState();
			var shouldHide:Bool = isNotesOnlyMode()
				|| (ch == boyfriend && vsliceHideBfS)
				|| (ch == dad && vsliceHideDadS)
				|| (ch == gf && (vsliceHideGfS || _autoHidGfForDad));
			ch.visible = !shouldHide;
			ch.active = !shouldHide;
			ch.alpha = 1;
			if (ch.colorTransform != null)
			{
				ch.colorTransform.redMultiplier = 1;
				ch.colorTransform.greenMultiplier = 1;
				ch.colorTransform.blueMultiplier = 1;
				ch.colorTransform.redOffset = 0;
				ch.colorTransform.greenOffset = 0;
				ch.colorTransform.blueOffset = 0;
			}
		}

		if (hscriptArray != null)
		{
			for (script in hscriptArray)
			{
				if (script == null || !script.isVSliceScript) continue;
				if (script.exists('revertAll'))
				{
					script.call('revertAll');
					if (FlxG.camera != null)
					{
						FlxTween.cancelTweensOf(FlxG.camera);
						defaultCamZoom = vsliceStageBaseZoom;
						FlxG.camera.zoom = vsliceStageBaseZoom;
					}
				}
				if (script.exists('started')) script.set('started', false);
				if (script.exists('reverted')) script.set('reverted', false);
				if (script.exists('purpleBG'))
				{
					var pbg:Dynamic = script.get('purpleBG');
					if (Std.isOfType(pbg, FlxSprite))
					{
						var s:FlxSprite = cast pbg;
						FlxTween.cancelTweensOf(s);
						s.alpha = 0;
						s.visible = true;
					}
				}
				if (!script.exists('onSongRetry') && script.exists('onRestart'))
				{
					var sig:Dynamic = script.get('onRestart');
					if (sig != null && Reflect.hasField(sig, 'dispatch'))
					{
						try { sig.dispatch([{}]); } catch (_:Dynamic) {}
					}
				}
			}
		}
		backend.VSliceModCompat.markSongStoryStartDone();
		if (gf != null && gf.vsliceNeneSpeaker != null)
			gf.vsliceNeneSpeaker.onSongRetry();
		if (camCutscene != null)
		{
			@:privateAccess
			if (camCutscene._fxFadeDuration > 0 && camCutscene._fxFadeDuration <= 0.01 && !camCutscene._fxFadeIn)
				camCutscene.update(0.016);
		}
	}

	function isIncompatible4kHScriptModchart(normFile:String):Bool
	{
		#if sys
		if (!isPortedMultikey || backend.VSliceModCompat.isActive()) return false;
		if (getStrumKeyCount() == 4) return false;
		if (normFile == null || !sys.FileSystem.exists(normFile)) return false;
		try
		{
			var raw = sys.io.File.getContent(normFile);
			if (raw == null || raw.length == 0) return false;
			var hasCustomQuadRenderer = (raw.indexOf('pushSprite2D') >= 0 || raw.indexOf('pushQuad') >= 0)
				&& (raw.indexOf('g3d') >= 0 || raw.indexOf('FlxStrip') >= 0 || raw.indexOf('canciones3d') >= 0);
			if (hasCustomQuadRenderer) return true;
			var hasFixed4kNoteLayout = (raw.indexOf('oxlist') >= 0 || raw.indexOf('poxlist') >= 0)
				&& raw.indexOf('0...4') >= 0
				&& (raw.indexOf('.x =') >= 0 || raw.indexOf('.x=') >= 0);
			if (hasFixed4kNoteLayout) return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public function initHScript(file:String)
	{
		if (file == null || file.length == 0) return;
		var normFile = file.replace('\\', '/');
		if (isBlockedCustomPauseScript(normFile)) return;
		if (isIncompatible4kHScriptModchart(normFile))
		{
			_bypassed4kModchartCount++;
			trace('[HScript] Bypassed hardcoded 4K modchart for ${getStrumKeyCount()}K port: $normFile');
			if (_bypassed4kModchartCount == 1)
				showOnlineInfoBanner('4K custom modchart disabled for ${getStrumKeyCount()}K port');
			return;
		}
		if (isVSliceSession() && normFile.indexOf('#class_') < 0)
		{
			var expScripts:Array<String> = backend.VSliceModCompat.expandVSliceHelperScript(normFile);
			if (expScripts.length > 1)
			{
				for (ef in expScripts) initHScript(ef);
				return;
			}
		}
		if (Iris.instances.exists(normFile)) return;
		if (hscriptArray != null)
		{
			for (existing in hscriptArray)
			{
				if (existing != null && existing.filePath != null && existing.filePath.replace('\\', '/') == normFile)
					return;
			}
		}

		var newScript:HScript = null;
		var trackedDepth:Bool = false;
		try
		{
			activePsychHScriptDepth++;
			trackedDepth = true;
			newScript = new HScript(null, normFile);
			if (newScript.isVSliceScript) { activePsychHScriptDepth--; trackedDepth = false; }
			if (newScript.exists('onCreate')) newScript.call('onCreate');
			if (trackedDepth) { activePsychHScriptDepth--; trackedDepth = false; }
			trace('initialized hscript interp successfully: $normFile');
			hscriptArray.push(newScript);
		}
		catch(e:IrisError)
		{
			if (trackedDepth) { activePsychHScriptDepth--; trackedDepth = false; }
			var pos:HScriptInfos = cast {fileName: normFile, showLine: false};
			var errStr:String = Printer.errorToString(e, false);
			Iris.error(errStr, pos);
			backend.DebugTrace.code('HS:INIT_ERR', normFile + ' -> ' + errStr);
			var newScript:HScript = cast (Iris.instances.get(normFile), HScript);
			if(newScript != null)
				newScript.destroy();
		}
		catch(e:Dynamic)
		{
			if (trackedDepth) { activePsychHScriptDepth--; trackedDepth = false; }
			trace('[HScript] Failed to run $normFile: $e');
			backend.DebugTrace.code('HS:INIT_ERR', normFile + ' -> ' + Std.string(e));
		}
	}
	#end

	inline function hasActiveScripts():Bool
	{
		return (#if LUA_ALLOWED luaArray.length > 0 #else false #end)
			|| (#if HSCRIPT_ALLOWED hscriptArray.length > 0 #else false #end);
	}

	public function callOnScripts(funcToCall:String, args:Array<Dynamic> = null, ignoreStops = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		if (!hasActiveScripts())
			return LuaUtils.Function_Continue;
		if(exclusions == null) exclusions = _EMPTY_EXCLUSIONS;
		if(excludeValues == null) excludeValues = _DEFAULT_EXCLUDE_VALUES;

		var result:Dynamic = callOnLuas(funcToCall, args, ignoreStops, exclusions, excludeValues);
		if(result == null || excludeValues.contains(result)) result = callOnHScript(funcToCall, args, ignoreStops, exclusions, excludeValues);
		return result;
	}

	var _lastLuaStopWasLegacyNoteHitPre:Bool = false;
	public function callOnLuas(funcToCall:String, args:Array<Dynamic> = null, ignoreStops = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		var returnVal:Dynamic = LuaUtils.Function_Continue;
		#if LUA_ALLOWED
		if (luaArray.length < 1)
			return returnVal;
		if(args == null) args = [];
		if(exclusions == null) exclusions = _EMPTY_EXCLUSIONS;
		if(excludeValues == null) excludeValues = _DEFAULT_EXCLUDE_VALUES;

		var hasExcl = exclusions.length > 0;
		var arr:Array<FunkinLua> = null;
		for (script in luaArray)
		{
			if(script.closed)
			{
				if (arr == null) arr = [];
				arr.push(script);
				continue;
			}

			if(hasExcl && exclusions.contains(script.scriptName))
				continue;

			var myValue:Dynamic = script.call(funcToCall, args);
			if((myValue == LuaUtils.Function_StopLua || myValue == LuaUtils.Function_StopAll) && !excludeValues.contains(myValue) && !ignoreStops)
			{
				returnVal = myValue;
				break;
			}

			if(myValue != null && !excludeValues.contains(myValue))
			{
				returnVal = myValue;
				if (myValue == LuaUtils.Function_Stop)
				{
					if (funcToCall == 'goodNoteHitPre')
						_lastLuaStopWasLegacyNoteHitPre = script.legacyGoodNoteHitPreGuard;
					else if (funcToCall == 'opponentNoteHitPre')
						_lastLuaStopWasLegacyNoteHitPre = script.legacyOppNoteHitPreGuard;
				}
			}

			if(script.closed)
			{
				if (arr == null) arr = [];
				arr.push(script);
			}
		}

		if(arr != null)
			for (script in arr)
				luaArray.remove(script);
		#end
		return returnVal;
	}

	function dispatchVSliceNoteIncoming(note:Note)
	{
		#if HSCRIPT_ALLOWED
		if (note == null || hscriptArray.length < 1) return;
		var nKind:String = (note.noteType != null) ? note.noteType : '';
		var ev:Dynamic = {
			note: note,
			eventCanceled: false,
			cancel: function() {},
			stopPropagation: function() {}
		};
		for (script in hscriptArray)
		{
			@:privateAccess
			if (script == null || script.isPassiveHelperClass || !script.isVSliceScriptActive() || !script.exists('onNoteIncoming'))
				continue;
			if (!matchesVSliceNoteKind(script, nKind))
				continue;
			script.call('onNoteIncoming', [ev]);
		}
		#end
	}

	#if HSCRIPT_ALLOWED
	static inline function isVSliceNoteCallback(funcToCall:String):Bool
	{
		return funcToCall == 'onNoteIncoming'
			|| funcToCall == 'onNoteHit'
			|| funcToCall == 'onNoteMiss'
			|| funcToCall == 'onNoteHoldDrop'
			|| funcToCall == 'goodNoteHit'
			|| funcToCall == 'goodNoteHitPre'
			|| funcToCall == 'opponentNoteHit'
			|| funcToCall == 'opponentNoteHitPre'
			|| funcToCall == 'noteMiss';
	}

	function extractNoteKindFromCallbackArg(arg:Dynamic):String
	{
		if (arg == null) return '';
		if (Std.isOfType(arg, Note))
		{
			var n:Note = cast arg;
			return n.noteType != null ? n.noteType : '';
		}
		var nObj:Dynamic = Reflect.field(arg, 'note');
		if (nObj != null)
		{
			if (Std.isOfType(nObj, Note))
			{
				var n:Note = cast nObj;
				return n.noteType != null ? n.noteType : '';
			}
			var k:Dynamic = Reflect.field(nObj, 'kind');
			if (k != null) return Std.string(k);
			var nt:Dynamic = Reflect.field(nObj, 'noteType');
			if (nt != null) return Std.string(nt);
		}
		return '';
	}

	function matchesVSliceNoteKind(script:psychlua.HScript, noteKindId:String):Bool
	{
		if (script == null) return false;
		if (script.vsliceExtendsClass != 'NoteKind' && script.vsliceExtendsClass != 'ScriptedNoteKind')
			return true;
		var scriptKind:Dynamic = script.get('noteKind');
		if (scriptKind != null && Std.string(scriptKind) == noteKindId)
			return true;
		if (script.id != null && script.id.length > 0 && script.id == noteKindId)
			return true;
		if (script.scriptedIds != null && script.scriptedIds.contains(noteKindId))
			return true;
		return false;
	}
	#end

	public function callOnHScript(funcToCall:String, args:Array<Dynamic> = null, ?ignoreStops:Bool = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		return callOnHScriptCore(funcToCall, args, ignoreStops, exclusions, excludeValues, null);
	}

	function callOnHScriptFiltered(funcToCall:String, args:Array<Dynamic>, vsliceOnly:Bool):Dynamic {
		return callOnHScriptCore(funcToCall, args, false, null, null, vsliceOnly);
	}

	function callOnHScriptCore(funcToCall:String, args:Array<Dynamic> = null, ?ignoreStops:Bool = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null, ?vsliceFilter:Null<Bool> = null):Dynamic {
		var returnVal:Dynamic = LuaUtils.Function_Continue;

		#if HSCRIPT_ALLOWED
		var len:Int = hscriptArray.length;
		if (len < 1)
			return returnVal;

		var hasExcl:Bool = (exclusions != null && exclusions.length > 0);
		var hasExclVals:Bool = (excludeValues != null && excludeValues.length > 0);
		var checkNoteKind:Bool = isVSliceNoteCallback(funcToCall);
		var noteKindId:String = checkNoteKind ? extractNoteKindFromCallbackArg((args != null && args.length > 0) ? args[0] : null) : '';

		var prevHitDir:Int = _activeLuaHitDir4;
		var prevHitLane:Int = _activeLuaHitLane;
		var prevHitPlr:Bool = _activeLuaHitIsPlayer;

		for(script in hscriptArray)
		{
			@:privateAccess
			if(script == null || script.isPassiveHelperClass || !script.isVSliceScriptActive() || (hasExcl && exclusions.contains(script.origin)))
				continue;
			if (vsliceFilter != null && script.isVSliceScript != vsliceFilter)
				continue;
			if (funcToCall == 'onCountdownStart')
				script._vsliceCountdownStartedDispatched = true;
			if (!script.exists(funcToCall))
				continue;
			if (checkNoteKind && !matchesVSliceNoteKind(script, noteKindId))
				continue;
			if (funcToCall == 'onUpdate' && !script._vsliceCountdownStartedDispatched
				&& (script.vsliceExtendsClass == 'SongEvent' || script.vsliceExtendsClass == 'ScriptedSongEvent'))
				continue;

			var trackPsychCall:Bool = !script.isVSliceScript;
			if (trackPsychCall) activePsychHScriptDepth++;
			var callValue = try script.call(funcToCall, args) catch (eCall:Dynamic) { if (trackPsychCall) activePsychHScriptDepth--; throw eCall; };
			if (trackPsychCall) activePsychHScriptDepth--;
			if(callValue != null)
			{
				var myValue:Dynamic = callValue.returnValue;
				var isExcluded = (myValue == LuaUtils.Function_Continue) || (hasExclVals && excludeValues.contains(myValue));

				if((myValue == LuaUtils.Function_StopHScript || myValue == LuaUtils.Function_StopAll) && !isExcluded && !ignoreStops)
				{
					returnVal = myValue;
					break;
				}

				if(myValue != null && !isExcluded)
					returnVal = myValue;
			}
		}

		_activeLuaHitDir4 = prevHitDir;
		_activeLuaHitLane = prevHitLane;
		_activeLuaHitIsPlayer = prevHitPlr;
		#end

		return returnVal;
	}

	public function setOnScripts(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		if (!hasActiveScripts()) return;
		if(exclusions == null) exclusions = _EMPTY_EXCLUSIONS;
		setOnLuas(variable, arg, exclusions);
		setOnHScript(variable, arg, exclusions);
	}

	public function setOnLuas(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		#if LUA_ALLOWED
		if (luaArray.length < 1) return;
		var hasExcl:Bool = (exclusions != null && exclusions.length > 0);
		for (script in luaArray) {
			if(hasExcl && exclusions.contains(script.scriptName))
				continue;

			script.set(variable, arg);
		}
		#end
	}

	public function setOnHScript(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		#if HSCRIPT_ALLOWED
		if (hscriptArray.length < 1) return;
		var hasExcl:Bool = (exclusions != null && exclusions.length > 0);
		for (script in hscriptArray) {
			if(hasExcl && exclusions.contains(script.origin))
				continue;

			script.set(variable, arg);
		}
		#end
	}

	function strumPlayAnim(isDad:Bool, id:Int, time:Float) {
		var spr:StrumNote = null;
		if(isDad) {
			spr = opponentStrums.members[id];
		} else {
			spr = playerStrums.members[id];
		}

		if(spr != null) {
			spr.playAnim('confirm', true);
			spr.resetAnim = time;
		}
	}

	public var ratingName:String = '?';
	public var ratingPercent:Float;
	public var ratingFC:String;
	public function RecalculateRating(badHit:Bool = false, scoreBop:Bool = true) {
		setOnScripts('score', songScore);
		setOnScripts('misses', songMisses);
		setOnScripts('hits', songHits);
		setOnScripts('combo', combo);

		var ret:Dynamic = callOnScripts('onRecalculateRating', null, true);
		if(ret != LuaUtils.Function_Stop)
		{
			ratingName = '?';
			if(totalPlayed != 0) //Prevent divide by 0
			{
				// Rating Percent
				ratingPercent = Math.min(1, Math.max(0, totalNotesHit / totalPlayed));
				//trace((totalNotesHit / totalPlayed) + ', Total: ' + totalPlayed + ', notes hit: ' + totalNotesHit);

				// Rating Name
				ratingName = ratingStuff[ratingStuff.length-1][0]; //Uses last string
				if(ratingPercent < 1)
					for (i in 0...ratingStuff.length-1)
						if(ratingPercent < ratingStuff[i][1])
						{
							ratingName = ratingStuff[i][0];
							break;
						}
			}
			fullComboFunction();
		}
		setOnScripts('rating', ratingPercent);
		setOnScripts('ratingName', ratingName);
		setOnScripts('ratingFC', ratingFC);
		setOnScripts('totalPlayed', totalPlayed);
		setOnScripts('totalNotesHit', totalNotesHit);
		updateScore(badHit, scoreBop); // score will only update after rating is calculated, if it's a badHit, it shouldn't bounce
	}

	#if ACHIEVEMENTS_ALLOWED
	private function checkForAchievement(achievesToCheck:Array<String> = null)
	{
		if(chartingMode) return;

		var usedPractice = (ClientPrefs.getGameplaySetting('practice') || ClientPrefs.getGameplaySetting('botplay'));
		if(cpuControlled) return;

		for (name in achievesToCheck) {
			if(!Achievements.exists(name)) continue;

			var unlock = false;
			if (name != WeekData.getWeekFileName() + '_nomiss') // common achievements
			{
				switch(name)
				{
					case 'ur_bad':
						unlock = (ratingPercent < 0.2 && !practiceMode);

					case 'ur_good':
						unlock = (ratingPercent >= 1 && !usedPractice);

					case 'oversinging':
						unlock = (boyfriend.holdTimer >= 10 && !usedPractice);

					case 'hype':
						unlock = (!boyfriendIdled && !usedPractice);

					case 'two_keys':
						unlock = (!usedPractice && keysPressed.length <= 2);

					case 'toastie':
						unlock = (!ClientPrefs.data.cacheOnGPU && !ClientPrefs.data.shaders && ClientPrefs.data.lowQuality && !ClientPrefs.data.antialiasing);

					#if BASE_GAME_FILES
					case 'debugger':
						unlock = (songName == 'test' && !usedPractice);
					#end
				}
			}
			else // any FC achievements, name should be "weekFileName_nomiss", e.g: "week3_nomiss";
			{
				if(isStoryMode && campaignMisses + songMisses < 1 && Difficulty.getString().toUpperCase() == 'HARD'
					&& storyPlaylist.length <= 1 && !changedDifficulty && !usedPractice)
					unlock = true;
			}

			if(unlock) Achievements.unlock(name);
		}
	}
	#end

	#if (!flash && sys)
	public var runtimeShaders:Map<String, Array<String>> = new Map<String, Array<String>>();
	#end
	public function createRuntimeShader(shaderName:String):ErrorHandledRuntimeShader
	{
		#if (!flash && sys)
		if(!ClientPrefs.data.shaders) return new ErrorHandledRuntimeShader(shaderName);

		if(!runtimeShaders.exists(shaderName) && !initLuaShader(shaderName))
		{
			FlxG.log.warn('Shader $shaderName is missing!');
			return new ErrorHandledRuntimeShader(shaderName);
		}

		var arr:Array<String> = runtimeShaders.get(shaderName);
		return new ErrorHandledRuntimeShader(shaderName, arr[0], arr[1]);
		#else
		FlxG.log.warn("Platform unsupported for Runtime Shaders!");
		return null;
		#end
	}

	public static function findShaderFile(folder:String, name:String, ext:String):String
	{
		if (folder == null || name == null || ext == null) return null;
		var baseName:String = name;
		var dotExt = '.' + ext.toLowerCase();
		if (baseName.toLowerCase().endsWith(dotExt))
			baseName = baseName.substr(0, baseName.length - dotExt.length);
		var normFolder:String = folder.endsWith('/') ? folder : (folder + '/');
		var exactPath = normFolder + baseName + '.' + ext;
		if (Paths.anyExists(exactPath)) return exactPath;
		#if sys
		if (FileSystem.exists(normFolder) && FileSystem.isDirectory(normFolder))
		{
			var targetName = (baseName + '.' + ext).toLowerCase();
			var subDirs:Array<String> = [];
			for (f in Mods.readSortedDirectory(normFolder))
			{
				if (f.toLowerCase() == targetName)
					return normFolder + f;
				var fullSub:String = normFolder + f;
				if (!f.startsWith('.') && FileSystem.isDirectory(fullSub))
					subDirs.push(fullSub + '/');
			}
			// search nested shader subdirectories (e.g. shaders/scroll shaders/majin/scroll-majin.frag)
			for (sub in subDirs)
			{
				for (sf in Mods.readSortedDirectory(sub))
				{
					if (sf.toLowerCase() == targetName)
						return sub + sf;
					var fullSub2:String = sub + sf;
					if (!sf.startsWith('.') && FileSystem.isDirectory(fullSub2))
					{
						for (sf2 in Mods.readSortedDirectory(fullSub2))
						{
							if (sf2.toLowerCase() == targetName)
								return fullSub2 + '/' + sf2;
						}
					}
				}
			}
		}
		#end
		return null;
	}

	public function initLuaShader(name:String, ?glslVersion:Int = 120)
	{
		if(!ClientPrefs.data.shaders) return false;

		#if (!flash && sys)
		if(runtimeShaders.exists(name))
		{
			FlxG.log.warn('Shader $name was already initialized!');
			return true;
		}

		var foldersToCheck:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'shaders/');
		#if MODS_ALLOWED
		if (!Mods.onlineStrictCacheOnly && Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
		{
			var localModShaders:String = Paths.mods(Mods.currentModDirectory + '/shaders/');
			if (FileSystem.exists(localModShaders))
			{
				foldersToCheck.remove(localModShaders);
				foldersToCheck.insert(0, localModShaders);
			}
		}
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
		{
			var cacheShaders = Mods.onlineModCacheRoot + 'shaders/';
			if (FileSystem.exists(cacheShaders))
			{
				foldersToCheck.remove(cacheShaders);
				foldersToCheck.insert(0, cacheShaders);
			}
		}
		#end
		var sharedShaders:String = Paths.getSharedPath('shaders/');
		if (!foldersToCheck.contains(sharedShaders))
			foldersToCheck.push(sharedShaders);

		for (folder in foldersToCheck)
		{
			var fragPath:String = findShaderFile(folder, name, 'frag');
			var vertPath:String = findShaderFile(folder, name, 'vert');
			var found = false;
			var frag:String = null;
			var vert:String = null;

			if (fragPath != null)
			{
				frag = Paths.readText(fragPath);
				if (frag != null) found = true;
			}

			if (vertPath != null)
			{
				vert = Paths.readText(vertPath);
				if (vert != null) found = true;
			}

			if(found)
			{
				runtimeShaders.set(name, [frag, vert]);
				return true;
			}
		}
			FlxG.log.warn('Missing shader $name .frag AND .vert files!');
		#else
		FlxG.log.warn('This platform doesn\'t support Runtime Shaders!');
		#end
		return false;
	}

	public static function isBuiltInStage(stageName:String):Bool
	{
		if (stageName == null || stageName.length < 1) return false;
		switch (stageName)
		{
			case 'stage', 'stageErect',
				 'spooky', 'spookyErect',
				 'philly', 'phillyErect',
				 'limo', 'limoErect',
				 'mall', 'mallErect', 'mallEvil',
				 'school', 'schoolErect', 'schoolEvil', 'schoolEvilErect',
				 'tank', 'tankErect',
				 'phillyStreets', 'phillyStreetsErect', 'phillyBlazin',
				 'sserafim':
				return true;
		}
		return false;
	}
}
