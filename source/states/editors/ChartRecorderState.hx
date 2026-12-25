package states.editors;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxCamera;
import flixel.group.FlxGroup;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxSort;
import flixel.util.FlxStringUtil;
import flixel.sound.FlxSound;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.input.keyboard.FlxKey;
import flixel.addons.display.FlxGridOverlay;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;

import openfl.display.BitmapData;
import openfl.display.Shape;
#if mobile
import flixel.group.FlxSpriteGroup;
import openfl.display.GradientType;
import openfl.geom.Matrix;
#end
import openfl.media.Sound;
import flash.net.FileFilter;
import haxe.Json;
import haxe.Exception;

import backend.Song;
import backend.Conductor;
import backend.StageData;
import backend.Paths;
import backend.ClientPrefs;
import backend.Mods;
import backend.CoolUtil;
import backend.MusicBeatState;
import backend.ui.PsychUIButton;
import backend.ui.PsychUIInputText;
import backend.ui.PsychUIDropDownMenu;
import openfl.utils.Assets;
import backend.PsychCamera;
import backend.Difficulty;
import backend.NoteTypesConfig;

import objects.Character;
import objects.StrumNote;
import objects.Note;
import objects.HealthIcon;

import states.editors.content.PsychJsonPrinter;
import states.editors.content.FileDialogHandler;
import states.editors.ChartingState;

#if sys
import sys.io.File;
import sys.FileSystem;
#end

using StringTools;

typedef RecorderNote = {
	var timeMs:Float;
	var lane:Int; // 0..keyCount-1 = opponent, keyCount..2*keyCount-1 = Player/BF
	var sustainMs:Float;
	var noteType:String;
	var hitTriggered:Bool;
	@:optional var origSubLane:Null<Int>;
	@:optional var isPlayerSide:Null<Bool>;
}

typedef RecorderEvent = {
	var timeMs:Float;
	var events:Array<Array<String>>; // each sub-event: [eventName, value1, value2]
}

typedef DAWButtonDef = {
	var id:String;
	var label:String;
	var x:Float;
	var y:Float;
	var w:Float;
	var h:Float;
	var accentColor:FlxColor;
	var onClick:Int->Void; // 1 = left click, 3 = right click
}

enum abstract OverlayMode(String) {
	var NONE = 'none';
	var NOTE_TYPE = 'note_type';
	var CHAR_SELECT = 'char_select';
	var HITSOUNDS = 'hitsounds';
	var KEYBINDS = 'keybinds';
	var EVENT_EDIT = 'event_edit';
	var CONFIRM = 'confirm';
}

class ChartRecorderState extends MusicBeatState
{
	public static inline var APP_VERSION:String = "5.5 Native";
	public static inline var PANEL_WIDTH:Int = 300;
	public static var LANE_WIDTH:Int = 50;
	public static inline var SCROLLBAR_WIDTH:Int = 20;

	public static var SONG:SwagSong;
	public static var savedPlaytestTime:Null<Float> = null;
	public static var savedPlaytestSong:String = null;
	public var curMania:Int = 3;
	public var keyCount:Int = 4;
	public var totalLanes:Int = 8;

	// audio
	private var vocals:FlxSound;
	private var opponentVocals:FlxSound;
	private var hasSongAudio:Bool = false;

	// stage & characters (camGame)
	private var camGame:PsychCamera;
	private var camUI:FlxCamera;
	private var darkStageFallbackBg:FlxSprite;
	private var stageBgGroup:FlxGroup;
	public var showStageBg:Bool = true;
	private var stageDefaultZoom:Float = 0.9;
	private var dad:Character;
	private var bf:Character;
	private var gf:Character;
	private var bfCharCache:Map<String, Character> = new Map<String, Character>();
	private var dadCharCache:Map<String, Character> = new Map<String, Character>();
	private var gfCharCache:Map<String, Character> = new Map<String, Character>();
	private var _activeBfTarget:String = '';
	private var _activeDadTarget:String = '';
	private var _activeGfTarget:String = '';
	private var _forceCharEventSync:Bool = true;
	private var defaultDadPos:FlxPoint = new FlxPoint(100, 100);
	private var defaultBfPos:FlxPoint = new FlxPoint(770, 100);
	private var defaultGfPos:FlxPoint = new FlxPoint(400, 130);
	private var draggedChar:Character = null;
	private var dragCharOffset:FlxPoint = new FlxPoint();
	private var isDraggingStage:Bool = false;
	private var dragStageLastWorld:FlxPoint = new FlxPoint();
	private var stageOffset:FlxPoint = new FlxPoint();

	// editor state (mirrors ChartRecorder python model)
	public var notes:Array<RecorderNote> = [];
	public var selectedNotes:Array<RecorderNote> = [];
	public var recorderEvents:Array<RecorderEvent> = [];
	public var selectedEventNote:RecorderEvent = null;
	public var curEventSelected:Int = 0;
	private var eventsList:Array<Array<String>> = [];
	private var eventPresetName:String = '';
	private var eventPresetVal1:String = '';
	private var eventPresetVal2:String = '';
	private var notesNeedSort:Bool = false;
	private var maxNoteSustainMs:Float = 0.0;
	public var sectionMustHit:Map<Int, Bool> = new Map<Int, Bool>();
	private var mustHitCache:Map<Int, Bool> = new Map<Int, Bool>();
	private var cachedMaxSongTime:Float = -1.0;
	public var gfSections:Map<Int, Bool> = new Map<Int, Bool>();
	private var sectionMeta:Map<Int, {bpm:Float, changeBPM:Bool, sectionBeats:Float, altAnim:Bool}> = new Map();
	private var recorderUndoStack:Array<String> = [];
	private var recorderRedoStack:Array<String> = [];
	private var _recorderDirty:Bool = false;
	private var _recorderAutoSaveTimer:Float = 0.0;

	public var scrollY:Float = 0.0; // current time in ms
	public var zoom:Float = 1.0;
	public var snapStep:Int = 1; // 1=1/16, 2=1/32, 4=1/64, 8=1/128
	public var activeSide:Int = 1; // 0 = opponent, 1 = BF
	public var offsetMs:Float = 0.0;
	public var isPlaying:Bool = false;
	public var lanesLocked:Bool = true;
	public var gridXOffset:Float = 360;

	// hitsounds
	public var hitVol:Float = 0.8;
	public var hitPlayerEnabled:Bool = true;
	public var hitOpponentEnabled:Bool = true;
	public var splashesEnabled:Bool = true;
	private var grpNoteSplashes:FlxTypedGroup<objects.NoteSplash>;

	private var _lastRenderScrollY:Float = -999999;
	private var _lastRenderZoom:Float = -1;
	private var _lastRenderNotesLen:Int = -1;
	private var _lastRenderSelLen:Int = -1;
	private var _lastRenderMouseX:Float = -9999;
	private var _lastRenderMouseY:Float = -9999;
	private var _lastRenderOffsetMs:Float = -999999;
	private var _lastRenderGridX:Float = -999999;
	private var _forceRenderDirty:Bool = true;

	// custom Note types
	public var currentNoteType:String = "";
	public var availableNoteTypes:Array<String> = [
		"",
		"Alt Animation",
		"Hey!",
		"Hurt Note",
		"GF Sing",
		"No Animation"
	];

	// keybinds
	public var keyBinds:Array<FlxKey> = [D, F, J, K];
	public var keyBindNames:String = "DFJK";
	public var sideSwitchKey:FlxKey = PERIOD;
	public var sideSwitchKeyStr:String = ".";
	private var keysHeld:Map<Int, RecorderNote> = new Map<Int, RecorderNote>();

	// dragging / mouse states
	private var isDraggingGrid:Bool = false;
	private var gridDragOffsetX:Float = 0;
	private var isDraggingScrollbar:Bool = false;
	private var isDraggingNote:Bool = false;
	private var isDraggingEvent:Bool = false;
	private var didDragEvent:Bool = false;
	private var dragStartEventY:Float = 0;
	private var dragEventOrigTime:Float = 0;
	private var lastNotePlaced:RecorderNote = null;
	private var dragStartMouseGridY:Int = 0;
	private var dragStartMouseGridX:Int = 0;
	private var dragNoteOffsets:Array<{note:RecorderNote, origTime:Float, origLane:Int}> = [];
	private var sustainSoundTimer:Float = 0;
	private var lastBeatTracked:Int = -1;

	// UI rendering pool (camUI)
	private var checkerSectionBmp:openfl.display.BitmapData;
	private var eventCheckerBmp:openfl.display.BitmapData;
	private var eventIconBmp:openfl.display.BitmapData;
	private var gridPool:FlxTypedGroup<FlxSprite>;
	private var eventGridPool:FlxTypedGroup<FlxSprite>;
	private var gridLinePool:FlxTypedGroup<FlxSprite>;
	private var sustainPool:FlxTypedGroup<Note>;
	private var sustainEndPool:FlxTypedGroup<Note>;
	private var notePool:FlxTypedGroup<Note>;
	private var eventIconPool:FlxTypedGroup<FlxSprite>;
	private var noteLabelPool:FlxTypedGroup<FlxText>;
	private var selectionPool:FlxTypedGroup<FlxSprite>;
	private var previewNote:Note;
	private var previewEventIcon:FlxSprite;
	private var eventHeaderIcon:FlxSprite;
	private var _lastRenderEventsLen:Int = -1;
	private var strumLineNotes:FlxTypedGroup<StrumNote>;
	private var receptorTimers:Array<Float> = [for (_ in 0...18) 0.0];
	private var receptorIsSustain:Array<Bool> = [for (_ in 0...18) false];

	// left panel & scrollbar UI sprites
	private var leftPanelBg:FlxSprite;
	private var leftPanelBorder:FlxSprite;
	private var infoText:FlxText;
	private var timeText:FlxText;
	private var timeTextThrottle:Float = 0;
	private var controlsText:FlxText;
	private var statusToastText:FlxText;
	private var statusToastTimer:Float = 0;

	private var scrollbarBg:FlxSprite;
	private var scrollbarThumb:FlxSprite;
	private var closeBtnBg:FlxSprite;
	private var closeBtnText:FlxText;
	private var oppHeaderTxt:FlxText;
	private var bfHeaderTxt:FlxText;
	private var strumCenterLine:FlxSprite;

	private var dawButtons:Array<DAWButtonDef> = [];
	private var dawBtnBgs:Array<FlxSprite> = [];
	private var dawBtnBorders:Array<FlxSprite> = [];
	private var dawBtnPills:Array<FlxSprite> = [];
	private var dawBtnTexts:Array<FlxText> = [];

	// native MIUIX theme state (active only when ClientPrefs.data.miuixTheme == true)
	private var useMiuix:Bool = false;
	private var miuixBtnColors:Array<{base:Int, hover:Int, isOver:Bool}> = [];
	private var miuixSwitches:Array<{
		id:String,
		x:Float, y:Float, w:Float, h:Float,
		state:Bool,
		track:FlxSprite,
		knob:FlxSprite,
		onClick:Int->Void
	}> = [];
	private var miuixSegOppBg:FlxSprite;
	private var miuixSegBfBg:FlxSprite;
	private var miuixSegOppTxt:FlxText;
	private var miuixSegBfTxt:FlxText;
	private var miuixSongTitleTxt:FlxText;
	private var miuixSongSubTxt:FlxText;
	private var miuixSecChipTxt:FlxText;
	private var miuixSnapChipTxt:FlxText;
	private var miuixZoomChipTxt:FlxText;
	private var miuixPlayBtnBg:FlxSprite;
	private var miuixPlayBtnTxt:FlxText;
	private var miuixPlayOver:Bool = false;

	// overlays
	private var overlayMode:OverlayMode = NONE;
	private var overlayGroup:FlxGroup;
	private var overlayDim:FlxSprite;
	private var overlayBox:FlxSprite;
	private var overlayBorder:FlxSprite;
	private var overlayTitle:FlxText;
	private var overlayBody:FlxText;
	private var overlayBtnYes:PsychUIButton;
	private var overlayBtnNo:PsychUIButton;
	private var confirmCallback:Void->Void = null;

	// events editor modal (matching ChartingState's events tab)
	private var eventOverlayGroup:FlxGroup;
	private var eventOverlayBox:FlxSprite;
	private var evTimeText:FlxText;
	private var evSelectedText:FlxText;
	private var evDescText:FlxText;
	private var evValue1Input:PsychUIInputText;
	private var evValue2Input:PsychUIInputText;
	private var evDropDown:PsychUIDropDownMenu;
	private var _updatingEventUI:Bool = false;
	private var pendingEventTimeMs:Float = 0.0;
	#if mobile
	private var mobileHitboxGroup:FlxSpriteGroup;
	private var mobileHitboxFills:Array<FlxSprite> = [];
	private var mobileHitboxBorders:Array<FlxSprite> = [];
	private var mobileHitboxLabels:Array<FlxText> = [];
	private var mobileTopBarGroup:FlxSpriteGroup;
	private var mobileTopBarBg:FlxSprite;
	private var mobileSegBgs:Array<FlxSprite> = [];
	private var mobileSegTxts:Array<FlxText> = [];
	private var hitboxActive:Bool = false;
	private var mobileEditTool:Int = 0; // 0 = draw, 1 = erase, 2 = scroll
	private var mobileRecHeld:Array<Bool> = [for (_ in 0...9) false];
	private var mobileRecPrevHeld:Array<Bool> = [for (_ in 0...9) false];
	private var _isTouchScrolling:Bool = false;
	private var _touchScrollLastY:Float = 0;
	private var _wasTwoFingerGesture:Bool = false;
	private var _twoFingerLastMidY:Float = 0;
	private var _twoFingerLastDist:Float = 0;
	private var _lastMobPlaying:Null<Bool> = null;
	private var _lastMobSide:Int = -1;
	private var _lastMobKeys:Int = -1;
	private var _lastMobTool:Int = -1;
	private var _lastMobHitbox:Null<Bool> = null;
	private var _lastMobPanelHidden:Null<Bool> = null;
	private var mobilePanelCollapsed:Bool = false;
	private var _touchStartedInGrid:Bool = false;
	private var _lastTouchPlacedNote:RecorderNote = null;
	private var _lastTouchPlacedStamp:Float = 0.0;
	#end
	private var leftPanelGroup:FlxGroup;
	private var charSelectRole:String = "bf";
	private var characterList:Array<String> = ["bf", "dad", "gf"];
	private var charSelectPage:Int = 0;
	private var keybindStep:Int = 0;
	private var keybindTempKeys:Array<FlxKey> = [];
	private var keybindTempNames:String = "";

	private var fileDialog:FileDialogHandler;
	private var dirNames:Array<String> = ['LEFT', 'DOWN', 'UP', 'RIGHT'];
	private var _mousePosCache:FlxPoint = FlxPoint.get();
	private var _laneShaders:Array<flixel.graphics.tile.FlxGraphicsShader> = null;
	private var _lastStrumGridX:Float = -99999.0;
	private var _lastStrumHeight:Int = -1;
	private var _lastStrumSecIdx:Int = -99999;

	// DAW theme colors (from ui_theme.py)
	private static inline var COLOR_PANEL:FlxColor = 0xFF242424;
	private static inline var COLOR_PANEL_ACCENT:FlxColor = 0xFF00FF96;
	private static inline var COLOR_BTN_BG:FlxColor = 0xFF303030;
	private static inline var COLOR_BTN_HOVER:FlxColor = 0xFF3E3E3E;
	private static inline var COLOR_BTN_BORDER:FlxColor = 0xFF484848;

	private static inline var ACCENT_FILE:FlxColor = 0xFF00BEDC;
	private static inline var ACCENT_AUDIO:FlxColor = 0xFFF0A01E;
	private static inline var ACCENT_EDIT:FlxColor = 0xFFA05AF0;
	private static inline var ACCENT_STAGE:FlxColor = 0xFF00AAD2;
	private static inline var ACCENT_GAME:FlxColor = 0xFF00BE6E;
	private static inline var ACCENT_CHAR:FlxColor = 0xFFF0781E;
	private static inline var ACCENT_DANGER:FlxColor = 0xFFDC3C3C;

	override public function create()
	{
		#if DISCORD_ALLOWED
		backend.Discord.DiscordClient.changePresence("Chart Recorder", null);
		#end

		if (Main.fpsVar != null) Main.fpsVar.visible = false;
		PlayState.fromChartRecorder = true;
		FlxG.updateFramerate = ClientPrefs.data.framerate;
		FlxG.drawFramerate = ClientPrefs.data.framerate;

		if (Difficulty.list.length < 1) Difficulty.resetList();

		// CRITICAL FIX: initialize PsychCamera before creating camUI or calling super.create
		// this sets _psychCameraInitialized = true so super.create will not reset cameras
		camGame = initPsychCamera();
		camGame.bgColor = 0xFF1A1A1A;
		camUI = new FlxCamera();
		camUI.bgColor.alpha = 0;
		FlxG.cameras.add(camUI, false);

		persistentUpdate = true;
		persistentDraw = true;
		FlxG.mouse.visible = true;

		fileDialog = new FileDialogHandler();

		if (PlayState.SONG != null)
			SONG = PlayState.SONG;
		else if (SONG == null)
		{
			SONG = {
				song: 'Test',
				notes: [],
				events: [],
				bpm: 150.0,
				needsVoices: true,
				speed: 2.2,
				offset: 0.0,
				player1: 'bf',
				player2: 'dad',
				gfVersion: 'gf',
				stage: 'stage',
				format: 'psych_v1'
			};
			PlayState.SONG = SONG;
		}

		offsetMs = Reflect.hasField(SONG, 'offset') ? SONG.offset : 0.0;
		Conductor.mapBPMChanges(SONG);
		Conductor.bpm = SONG.bpm;
		syncManiaMetricsFromSong(false);

		scanCustomNoteTypes();
		loadCharacterList();
		loadRecorderEventsList();

		// stage & characters on camGame (camGame.bgColor handles dark backdrop with zero overdraw)
		darkStageFallbackBg = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF1A1A1A);
		darkStageFallbackBg.visible = false;
		darkStageFallbackBg.exists = false;
		darkStageFallbackBg.active = false;

		stageBgGroup = new FlxGroup();
		add(stageBgGroup);
		buildStageBackground();
		createCharacters();

		// grid, notes, events & strumline on camUI
		checkerSectionBmp = FlxGridOverlay.createGrid(LANE_WIDTH, LANE_WIDTH, LANE_WIDTH * keyCount, LANE_WIDTH * 16, true, 0xFFF4F4F4, 0xFFDCDCDC);
		eventCheckerBmp = FlxGridOverlay.createGrid(LANE_WIDTH, LANE_WIDTH, LANE_WIDTH, LANE_WIDTH * 16, true, 0xFFD0D6E2, 0xFFB4BCCB);
		eventIconBmp = loadEventIconBitmap();

		eventGridPool = new FlxTypedGroup<FlxSprite>();
		eventGridPool.cameras = [camUI];
		eventGridPool.active = false;
		add(eventGridPool);

		gridPool = new FlxTypedGroup<FlxSprite>();
		gridPool.cameras = [camUI];
		gridPool.active = false;
		add(gridPool);

		gridLinePool = new FlxTypedGroup<FlxSprite>();
		gridLinePool.cameras = [camUI];
		gridLinePool.active = false;
		add(gridLinePool);

		strumCenterLine = new FlxSprite(gridXOffset - LANE_WIDTH, FlxG.height / 2 - 2).makeGraphic((totalLanes + 1) * LANE_WIDTH, 4, FlxColor.BLACK);
		strumCenterLine.cameras = [camUI];
		strumCenterLine.scrollFactor.set();
		strumCenterLine.active = false;
		add(strumCenterLine);

		sustainPool = new FlxTypedGroup<Note>();
		sustainPool.cameras = [camUI];
		sustainPool.active = false;
		add(sustainPool);

		sustainEndPool = new FlxTypedGroup<Note>();
		sustainEndPool.cameras = [camUI];
		sustainEndPool.active = false;
		add(sustainEndPool);

		selectionPool = new FlxTypedGroup<FlxSprite>();
		selectionPool.cameras = [camUI];
		selectionPool.active = false;
		add(selectionPool);

		eventIconPool = new FlxTypedGroup<FlxSprite>();
		eventIconPool.cameras = [camUI];
		eventIconPool.active = false;
		add(eventIconPool);

		notePool = new FlxTypedGroup<Note>();
		notePool.cameras = [camUI];
		notePool.active = false;
		add(notePool);

		noteLabelPool = new FlxTypedGroup<FlxText>();
		noteLabelPool.cameras = [camUI];
		noteLabelPool.active = false;
		add(noteLabelPool);

		rebuildPreviewNote();

		previewEventIcon = new FlxSprite().loadGraphic(eventIconBmp);
		previewEventIcon.setGraphicSize(32, 32);
		previewEventIcon.updateHitbox();
		previewEventIcon.cameras = [camUI];
		previewEventIcon.scrollFactor.set();
		previewEventIcon.alpha = 0.55;
		previewEventIcon.visible = false;
		previewEventIcon.active = false;
		add(previewEventIcon);

		strumLineNotes = new FlxTypedGroup<StrumNote>();
		strumLineNotes.cameras = [camUI];
		add(strumLineNotes);
		generateStrums();

		grpNoteSplashes = new FlxTypedGroup<objects.NoteSplash>();
		grpNoteSplashes.cameras = [camUI];
		for (i in 0...4)
		{
			var preSplash = new objects.NoteSplash(100, 100);
			preSplash.kill();
			grpNoteSplashes.add(preSplash);
		}
		add(grpNoteSplashes);

		// left panel, scrollbar & top-Right close button on camUI
		leftPanelGroup = new FlxGroup();
		add(leftPanelGroup);
		useMiuix = ClientPrefs.data.miuixTheme;
		if (useMiuix)
			createMiuixInterface();
		else
			createDAWInterface();
		createOverlaySystem();
		createEventOverlaySystem();

		importFromSwagSong(SONG);
		var recSongKey:String = (SONG != null && SONG.song != null) ? Paths.formatToSongPath(SONG.song) : null;
		if (savedPlaytestTime != null && savedPlaytestSong != null && recSongKey == savedPlaytestSong)
		{
			scrollY = Math.max(0.0, savedPlaytestTime);
			Conductor.songPosition = scrollY;
			savedPlaytestTime = null;
			savedPlaytestSong = null;
		}
		loadAudio();
		if (hasSongAudio && FlxG.sound.music != null && FlxG.sound.music.length > 0 && scrollY > FlxG.sound.music.length - 10)
		{
			scrollY = Math.max(0.0, FlxG.sound.music.length - 10);
			FlxG.sound.music.time = scrollY;
			Conductor.songPosition = scrollY;
		}

		super.create();
	}

	private function loadEventIconBitmap():openfl.display.BitmapData
	{
		try
		{
			var gfx = Paths.image('editors/eventIcon');
			if (gfx != null && gfx.bitmap != null)
				return gfx.bitmap;
		}
		catch (_:Dynamic) {}

		// clean golden diamond fallback if editor asset is unavailable
		var bmp = new openfl.display.BitmapData(32, 32, true, 0x00000000);
		var shape = new openfl.display.Shape();
		shape.graphics.beginFill(0xFFF5B041, 1.0);
		shape.graphics.lineStyle(2, 0xFF1A1D24, 1.0);
		shape.graphics.moveTo(16, 2);
		shape.graphics.lineTo(30, 16);
		shape.graphics.lineTo(16, 30);
		shape.graphics.lineTo(2, 16);
		shape.graphics.lineTo(16, 2);
		shape.graphics.endFill();
		bmp.draw(shape);
		return bmp;
	}

	private function loadRecorderEventsList()
	{
		eventsList = [];
		#if sys
		var dirs:Array<String> = [Paths.getSharedPath('custom_events/')];
		#if MODS_ALLOWED
		for (dir in Mods.directoriesWithFile(Paths.getSharedPath(), 'custom_events/'))
			if (!dirs.contains(dir)) dirs.push(dir);
		#end
		var seen:Map<String, Bool> = new Map();
		for (folder in dirs)
		{
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder))
				continue;
			for (file in FileSystem.readDirectory(folder))
			{
				var trimmed = file.trim();
				if (trimmed.startsWith('readme.') || !trimmed.endsWith('.txt'))
					continue;
				var evName = trimmed.substr(0, trimmed.length - 4);
				if (evName.length > 0 && !seen.exists(evName))
				{
					seen.set(evName, true);
					var desc = '';
					try desc = File.getContent(haxe.io.Path.join([folder, trimmed])) catch (_:Dynamic) {}
					eventsList.push([evName, desc]);
				}
			}
		}
		#end

		for (id in 0...ChartingState.defaultEvents.length)
		{
			var defEv = ChartingState.defaultEvents[id];
			var alreadyHas = false;
			for (existing in eventsList)
			{
				if (existing[0] == defEv[0])
				{
					alreadyHas = true;
					break;
				}
			}
			if (!alreadyHas)
				eventsList.insert(Std.int(Math.min(id, eventsList.length)), defEv);
		}
		if (eventsList.length == 0)
			eventsList = ChartingState.defaultEvents.copy();
		eventPresetName = eventsList[0][0];
	}

	private function scanCustomNoteTypes()
	{
		availableNoteTypes = [
			"",
			"Alt Animation",
			"Hey!",
			"Hurt Note",
			"GF Sing",
			"No Animation"
		];
		#if MODS_ALLOWED
		var dirs:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'custom_notetypes/');
		for (folder in dirs)
		{
			if (FileSystem.exists(folder) && FileSystem.isDirectory(folder))
			{
				for (file in FileSystem.readDirectory(folder))
				{
					if (file.endsWith('.lua') || file.endsWith('.hx') || file.endsWith('.txt'))
					{
						var ntName = file.substr(0, file.lastIndexOf('.'));
						if (!availableNoteTypes.contains(ntName))
							availableNoteTypes.push(ntName);
					}
				}
			}
		}
		#end
	}

	private function loadCharacterList()
	{
		characterList = ['bf', 'dad', 'gf'];
		#if sys
		var folders:Array<String> = [Paths.getSharedPath('characters/')];
		#if MODS_ALLOWED
		for (mod in Mods.parseList().enabled)
			folders.push(Paths.mods(mod + '/characters/'));
		folders.push(Paths.mods('characters/'));
		#end
		for (folder in folders)
		{
			if (FileSystem.exists(folder) && FileSystem.isDirectory(folder))
			{
				for (file in FileSystem.readDirectory(folder))
				{
					if (file.endsWith('.json'))
					{
						var cName = file.substr(0, file.length - 5);
						if (!characterList.contains(cName))
							characterList.push(cName);
					}
				}
			}
		}
		#end
	}

	private function buildStageBackground()
	{
		stageBgGroup.clear();
		stageBgGroup.visible = showStageBg;
		stageOffset.set(0, 0);

		if (SONG.stage == null || SONG.stage.trim().length == 0)
			SONG.stage = StageData.vanillaSongStage(Paths.formatToSongPath(SONG.song));

		var curStage:String = SONG.stage;
		var stageData:StageFile = null;
		try {
			stageData = StageData.getStageFile(curStage);
		} catch (e:Dynamic) {}

		if (stageData == null)
			stageData = StageData.dummy();

		if (stageData.stageUI != null && stageData.stageUI.trim().length > 0)
			PlayState.stageUI = stageData.stageUI.trim();
		else if (stageData.isPixelStage == true)
			PlayState.stageUI = 'pixel';
		else
			PlayState.stageUI = 'normal';

		if (stageData.directory != null && stageData.directory.trim().length > 0)
			Paths.setCurrentLevel(stageData.directory);
		else
			Paths.setCurrentLevel('shared');

		stageDefaultZoom = (!Math.isNaN(stageData.defaultZoom) && stageData.defaultZoom > 0) ? stageData.defaultZoom : 0.9;
		if (stageData.opponent != null && stageData.opponent.length >= 2)
			defaultDadPos.set(stageData.opponent[0], stageData.opponent[1]);
		else
			defaultDadPos.set(100, 100);

		if (stageData.girlfriend != null && stageData.girlfriend.length >= 2)
			defaultGfPos.set(stageData.girlfriend[0], stageData.girlfriend[1]);
		else
			defaultGfPos.set(400, 130);

		if (stageData.boyfriend != null && stageData.boyfriend.length >= 2)
			defaultBfPos.set(stageData.boyfriend[0], stageData.boyfriend[1]);
		else
			defaultBfPos.set(770, 100);

		var loadedSprites = 0;

		// try JSON stage objects first
		try
		{
			if (stageData.objects != null && stageData.objects.length > 0)
			{
				StageData.addObjectsToState(stageData.objects, null, null, null, stageBgGroup, true);
				loadedSprites = stageBgGroup.length;
			}
		}
		catch (e:Dynamic) {}

		// if no JSON objects, check Lua stage script
		if (loadedSprites == 0)
		{
			try
			{
				var luaPath:String = Paths.getPath('stages/$curStage.lua', TEXT, null, true);
				if (Paths.anyExists(luaPath, TEXT))
				{
					var luaContent:String = Paths.readText(luaPath);
					var spriteMap:Map<String, FlxSprite> = new Map<String, FlxSprite>();
					var makeReg = ~/makeLuaSprite\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*([-\d.]+)\s*,\s*([-\d.]+)\s*\)/g;
					var input:String = luaContent;
					while (makeReg.match(input))
					{
						var tag:String = makeReg.matched(1);
						var img:String = makeReg.matched(2);
						var sx:Float = Std.parseFloat(makeReg.matched(3));
						var sy:Float = Std.parseFloat(makeReg.matched(4));
						if (!Math.isNaN(sx) && !Math.isNaN(sy) && img.length > 0)
						{
							var g = Paths.image(img);
							if (g != null)
							{
								var spr = new FlxSprite(sx, sy).loadGraphic(g);
								spr.antialiasing = ClientPrefs.data.antialiasing;
								spr.active = false;
								spriteMap.set(tag, spr);
								stageBgGroup.add(spr);
								loadedSprites++;
							}
						}
						input = makeReg.matchedRight();
					}

					var scrollReg = ~/setScrollFactor\s*\(\s*['"]([^'"]+)['"]\s*,\s*([-\d.]+)\s*,\s*([-\d.]+)\s*\)/g;
					input = luaContent;
					while (scrollReg.match(input))
					{
						var tag:String = scrollReg.matched(1);
						var sfx:Float = Std.parseFloat(scrollReg.matched(2));
						var sfy:Float = Std.parseFloat(scrollReg.matched(3));
						if (spriteMap.exists(tag) && !Math.isNaN(sfx) && !Math.isNaN(sfy))
							spriteMap.get(tag).scrollFactor.set(sfx, sfy);
						input = scrollReg.matchedRight();
					}

					var scaleReg = ~/scaleObject\s*\(\s*['"]([^'"]+)['"]\s*,\s*([-\d.]+)\s*,\s*([-\d.]+)\s*\)/g;
					input = luaContent;
					while (scaleReg.match(input))
					{
						var tag:String = scaleReg.matched(1);
						var scX:Float = Std.parseFloat(scaleReg.matched(2));
						var scY:Float = Std.parseFloat(scaleReg.matched(3));
						if (spriteMap.exists(tag) && !Math.isNaN(scX) && !Math.isNaN(scY))
						{
							var spr = spriteMap.get(tag);
							spr.scale.set(scX, scY);
							spr.updateHitbox();
						}
						input = scaleReg.matchedRight();
					}

					var alphaReg = ~/setProperty\s*\(\s*['"]([^'"]+)\.alpha['"]\s*,\s*([-\d.]+)\s*\)/g;
					input = luaContent;
					while (alphaReg.match(input))
					{
						var tag:String = alphaReg.matched(1);
						var aVal:Float = Std.parseFloat(alphaReg.matched(2));
						if (spriteMap.exists(tag) && !Math.isNaN(aVal))
							spriteMap.get(tag).alpha = aVal;
						input = alphaReg.matchedRight();
					}

					var visReg = ~/setProperty\s*\(\s*['"]([^'"]+)\.visible['"]\s*,\s*(true|false)\s*\)/g;
					input = luaContent;
					while (visReg.match(input))
					{
						var tag:String = visReg.matched(1);
						var vVal = (visReg.matched(2) == 'true');
						if (spriteMap.exists(tag))
							spriteMap.get(tag).visible = vVal;
						input = visReg.matchedRight();
					}

					var blendReg = ~/setBlendMode\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]add['"]\s*\)/ig;
					input = luaContent;
					while (blendReg.match(input))
					{
						var tag:String = blendReg.matched(1);
						if (spriteMap.exists(tag))
							spriteMap.get(tag).blend = openfl.display.BlendMode.ADD;
						input = blendReg.matchedRight();
					}
				}
			}
			catch (e:Dynamic) {}
		}

		// fallback to base game stages (Week 1..7, erect/Nightmare, weekend 1, sserafim)
		if (loadedSprites == 0)
		{
			try
			{
				var addStageSpr = function(path:String, x:Float, y:Float, sfx:Float = 1.0, sfy:Float = 1.0, ?anims:Array<String>, loop:Bool = false, pixel:Bool = false):objects.BGSprite
				{
					var spr = new objects.BGSprite(path, x, y, sfx, sfy, anims, loop);
					if (pixel)
					{
						spr.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
						spr.updateHitbox();
						spr.antialiasing = false;
					}
					stageBgGroup.add(spr);
					return spr;
				};

				switch (curStage)
				{
					case 'stageErect':
						Paths.setCurrentLevel('week1');
						if (Paths.image('erect/bg') != null)
						{
							addStageSpr('erect/backDark', 729, -170, 1.0, 1.0);
							addStageSpr('erect/crowd', 682, 290, 0.8, 0.8, ['idle0'], true);
							addStageSpr('erect/bg', -765, -247, 1.0, 1.0);
							addStageSpr('erect/server', -991, 205, 1.0, 1.0);
						}
						else
						{
							addStageSpr('stageback', -600, -200, 0.9, 0.9);
							var sf = addStageSpr('stagefront', -650, 600, 0.9, 0.9);
							sf.setGraphicSize(Std.int(sf.width * 1.1));
							sf.updateHitbox();
						}
					case 'spooky', 'spookyErect':
						Paths.setCurrentLevel('week2');
						if (curStage == 'spookyErect' && Paths.image('erect/bgDark') != null)
						{
							addStageSpr('erect/bgtrees', 200, 50, 0.8, 0.8, ['bgtrees'], true);
							addStageSpr('erect/bgDark', -560, -220, 1.0, 1.0);
							addStageSpr('erect/stairsDark', 966, -225, 1.0, 1.0);
						}
						else
							addStageSpr('halloween_bg', -200, -100, 1.0, 1.0, ['halloweem bg0', 'halloweem bg lightning strike']);
					case 'philly', 'phillyErect':
						Paths.setCurrentLevel('week3');
						var prefix:String = (curStage == 'phillyErect' && Paths.image('philly/erect/sky') != null) ? 'philly/erect/' : 'philly/';
						addStageSpr(prefix + 'sky', -100, 0, 0.1, 0.1);
						addStageSpr(prefix + 'city', -255, 45, 0.3, 0.3);
						addStageSpr(prefix + 'behindTrain', -299, 144, 1.0, 1.0);
						addStageSpr(prefix + 'street', -299, 144, 1.0, 1.0);
					case 'limo', 'limoErect':
						Paths.setCurrentLevel('week4');
						var erectLimo:Bool = (curStage == 'limoErect' && Paths.image('limo/erect/limoSunset') != null);
						addStageSpr(erectLimo ? 'limo/erect/limoSunset' : 'limo/limoSunset', erectLimo ? -220 : -180, -80, 0.1, 0.1);
						addStageSpr(erectLimo ? 'limo/erect/bgLimo' : 'limo/bgLimo', -150, 480, 0.4, 0.4, ['background limo pink'], true);
						addStageSpr(erectLimo ? 'limo/erect/limoDrive' : 'limo/limoDrive', -120, erectLimo ? 520 : 550, 1, 1, ['Limo stage'], true);
					case 'mall', 'mallErect':
						Paths.setCurrentLevel('week5');
						var erectMall:Bool = (curStage == 'mallErect' && Paths.image('christmas/erect/bgWalls') != null);
						var bgWalls = addStageSpr(erectMall ? 'christmas/erect/bgWalls' : 'christmas/bgWalls', erectMall ? -726 : -630, erectMall ? -566 : -492, 0.2, 0.2);
						bgWalls.setGraphicSize(Std.int(bgWalls.width * (erectMall ? 0.9 : 0.8)));
						bgWalls.updateHitbox();
						var esc = addStageSpr(erectMall ? 'christmas/erect/bgEscalator' : 'christmas/bgEscalator', -1100, -540, 0.3, 0.3);
						esc.setGraphicSize(Std.int(esc.width * 0.9));
						esc.updateHitbox();
						addStageSpr(erectMall ? 'christmas/erect/christmasTree' : 'christmas/christmasTree', 370, -250, 0.4, 0.4);
						var snowSpr = addStageSpr('christmas/fgSnow', erectMall ? -1350 : -1150, 680, 1.0, 1.0);
						snowSpr.scale.set(erectMall ? 1.1 : 1.0, 1.0);
						snowSpr.updateHitbox();
					case 'mallEvil':
						Paths.setCurrentLevel('week5');
						var evilBg = addStageSpr('christmas/evilBG', -400, -500, 0.2, 0.2);
						evilBg.setGraphicSize(Std.int(evilBg.width * 0.8));
						evilBg.updateHitbox();
						addStageSpr('christmas/evilTree', 300, -300, 0.2, 0.2);
						addStageSpr('christmas/evilSnow', -500, 700, 1.0, 1.0);
					case 'school', 'schoolErect':
						Paths.setCurrentLevel('week6');
						var prefix:String = (curStage == 'schoolErect' && Paths.image('weeb/erect/weebSky') != null) ? 'weeb/erect/' : 'weeb/';
						addStageSpr(prefix + 'weebSky', -626, -78, 0.2, 0.2, null, false, true);
						if (Paths.image(prefix + 'weebBackTrees') != null)
							addStageSpr(prefix + 'weebBackTrees', -842, -80, 0.5, 0.5, null, false, true);
						addStageSpr(prefix + 'weebSchool', -816, -38, 0.75, 0.75, null, false, true);
						addStageSpr(prefix + 'weebStreet', -662, 6, 1.0, 1.0, null, false, true);
						addStageSpr(prefix + 'weebTreesBack', -500, 6, 1.0, 1.0, null, false, true);
					case 'schoolEvil', 'schoolEvilErect':
						Paths.setCurrentLevel('week6');
						var solidBG = new FlxSprite(-1200, -1000).makeGraphic(4000, 3000, FlxColor.BLACK);
						solidBG.scrollFactor.set(0, 0);
						stageBgGroup.add(solidBG);
						if (curStage == 'schoolEvilErect' && Paths.image('weeb/erect/evil/weebSchool') != null)
						{
							addStageSpr('weeb/erect/evil/weebBackSpikes', -842, -180, 0.5, 0.5, null, false, true);
							addStageSpr('weeb/erect/evil/weebSchool', -816, -38, 0.75, 0.75, null, false, true);
							addStageSpr('weeb/erect/evil/backSpike', 1416, 464, 0.85, 0.85, null, false, true);
							addStageSpr('weeb/erect/evil/weebStreet', -662, 6, 1.0, 1.0, null, false, true);
						}
						else if (Paths.image('weeb/evil/weebSchool') != null)
						{
							addStageSpr('weeb/evil/weebBackTrees', -842, -80, 0.5, 0.5, null, false, true);
							addStageSpr('weeb/evil/weebSchool', -816, -38, 0.75, 0.75, null, false, true);
							addStageSpr('weeb/evil/weebStreet', -662, 6, 1.0, 1.0, null, false, true);
							addStageSpr('weeb/evil/weebTrees', -662, 6, 1.0, 1.0, null, false, true);
						}
						else
							addStageSpr('weeb/animatedEvilSchool', 400, 200, 0.8, 0.9, ['background 2'], true, true);
					case 'tank', 'tankErect':
						Paths.setCurrentLevel('week7');
						if (curStage == 'tankErect' && Paths.image('erect/bg') != null)
							addStageSpr('erect/bg', -985, -805, 1.0, 1.0);
						else
						{
							addStageSpr('tankSky', -650, -400, 0, 0);
							addStageSpr('tankMountains', -380, -20, 0.2, 0.2);
							addStageSpr('tankBuildings', -260, 0, 0.3, 0.3);
							addStageSpr('tankRuins', -260, 0, 0.35, 0.35);
							var ground = addStageSpr('tankGround', -520, -150);
							ground.setGraphicSize(Std.int(1.15 * ground.width));
							ground.updateHitbox();
						}
					case 'phillyStreets', 'phillyStreetsErect':
						Paths.setCurrentLevel('weekend1');
						var erectStreets:Bool = (curStage == 'phillyStreetsErect' && Paths.image('phillyStreets/erect/phillyForeground') != null);
						var prefix = erectStreets ? 'phillyStreets/erect/' : 'phillyStreets/';
						addStageSpr(prefix + 'phillySkyline', -545, -273, 0.2, 0.2);
						addStageSpr(prefix + 'phillyForegroundCity', erectStreets ? 600 : 625, erectStreets ? 69 : 94, 0.3, 0.3);
						var city2 = addStageSpr(prefix + 'phillyForegroundCity', erectStreets ? 1860 : 1865, erectStreets ? 185 : 220, 0.3, 0.3);
						city2.flipX = true;
						addStageSpr(prefix + 'phillyConstruction', erectStreets ? 1795 : 1800, erectStreets ? 360 : 364, 0.7, 1.0);
						addStageSpr(prefix + 'phillyHighwayLights', 122, 201, 0.8, 0.8);
						addStageSpr(prefix + 'phillyHighway', -23, 105, 0.8, 0.8);
						addStageSpr(prefix + 'phillyForeground', 88, 317, 1.0, 1.0);
					case 'phillyBlazin':
						Paths.setCurrentLevel('weekend1');
						addStageSpr('phillyBlazin/skyBlur', -600, -175, 0.0, 0.0);
						var fg = addStageSpr('phillyBlazin/streetBlur', -600, -175, 1.0, 1.0);
						fg.scale.set(1.75, 1.75);
						fg.updateHitbox();
					case 'sserafim':
						Paths.setCurrentLevel('sserafim');
						addStageSpr('bg', -900, -500, 0.4, 0.4);
						addStageSpr('floor', -900, 450, 1.0, 1.0);
					default:
						Paths.setCurrentLevel('week1');
						addStageSpr('stageback', -600, -200, 0.9, 0.9);
						var stageFront = addStageSpr('stagefront', -650, 600, 0.9, 0.9);
						stageFront.setGraphicSize(Std.int(stageFront.width * 1.1));
						stageFront.updateHitbox();
						var stageCurtains = addStageSpr('stagecurtains', -500, -300, 1.3, 1.3);
						stageCurtains.setGraphicSize(Std.int(stageCurtains.width * 0.9));
						stageCurtains.updateHitbox();
				}
			}
			catch (e:Dynamic) {}
		}
	}

	private function createCharacters()
	{
		if (gf != null) { remove(gf, true); gf.destroy(); gf = null; }
		if (dad != null) { remove(dad, true); dad.destroy(); dad = null; }
		if (bf != null) { remove(bf, true); bf.destroy(); bf = null; }
		clearCharacterCaches();

		var gfName:String = (SONG.gfVersion != null && SONG.gfVersion.length > 0) ? SONG.gfVersion : 'gf';
		var dadName:String = (SONG.player2 != null && SONG.player2.length > 0) ? SONG.player2 : 'dad';
		var bfName:String = (SONG.player1 != null && SONG.player1.length > 0) ? SONG.player1 : 'bf';

		gf = createCharacterSafe(gfName, 'gf', false);
		applyCharacterVisualSetup(gf, 2);
		gf.dance();
		gfCharCache.set(gfName, gf);
		_activeGfTarget = gfName;

		dad = createCharacterSafe(dadName, 'dad', false);
		applyCharacterVisualSetup(dad, 1);
		dad.dance();
		dadCharCache.set(dadName, dad);
		_activeDadTarget = dadName;

		bf = createCharacterSafe(bfName, 'bf', true);
		applyCharacterVisualSetup(bf, 0);
		bf.dance();
		bfCharCache.set(bfName, bf);
		_activeBfTarget = bfName;

		add(gf);
		add(dad);
		add(bf);

		precacheEventCharacters();
		_forceCharEventSync = true;
		syncCharactersAtTime(scrollY, true);
		_forceCharEventSync = false;

		frameCameraOnStage();
	}

	private function createCharacterSafe(charName:String, fallbackName:String, isPlayerChar:Bool):Character
	{
		try {
			return new Character(0, 0, charName, isPlayerChar);
		} catch (e:Dynamic) {
			return new Character(0, 0, fallbackName, isPlayerChar);
		}
	}

	private function applyCharacterVisualSetup(char:Character, role:Int)
	{
		if (char == null) return;
		if (role == 2)
		{
			char.setPosition(defaultGfPos.x + char.positionArray[0] + stageOffset.x, defaultGfPos.y + char.positionArray[1] + stageOffset.y);
			char.scrollFactor.set(0.95, 0.95);
			var gfHidden = (char.curCharacter == 'nogf' || char.curCharacter.toLowerCase().contains('invisible') || char.imageFile.toLowerCase().contains('invisible'));
			var dadIsGf:Bool = (dad != null && dad.curCharacter.startsWith('gf'));
			char.visible = (!gfHidden && !dadIsGf);
		}
		else if (role == 1)
		{
			var basePos:FlxPoint = char.curCharacter.startsWith('gf') ? defaultGfPos : defaultDadPos;
			char.setPosition(basePos.x + char.positionArray[0] + stageOffset.x, basePos.y + char.positionArray[1] + stageOffset.y);
			char.scrollFactor.set(1, 1);
			if (gf != null)
			{
				var gfHidden = (gf.curCharacter == 'nogf' || gf.curCharacter.toLowerCase().contains('invisible') || gf.imageFile.toLowerCase().contains('invisible'));
				gf.visible = (!gfHidden && !char.curCharacter.startsWith('gf'));
			}
		}
		else
		{
			char.setPosition(defaultBfPos.x + char.positionArray[0] + stageOffset.x, defaultBfPos.y + char.positionArray[1] + stageOffset.y);
			char.scrollFactor.set(1, 1);
		}
	}

	private function clearCharacterCaches()
	{
		for (cache in [bfCharCache, dadCharCache, gfCharCache])
		{
			for (ch in cache)
			{
				if (ch != null && ch != bf && ch != dad && ch != gf)
				{
					if (members != null && members.contains(ch))
						remove(ch, true);
					ch.destroy();
				}
			}
			cache.clear();
		}
	}

	private function parseChangeCharacterRole(val1:String):Int
	{
		var clean:String = (val1 != null) ? val1.trim().toLowerCase() : '';
		switch (clean)
		{
			case 'gf' | 'girlfriend' | '2':
				return 2;
			case 'dad' | 'opponent' | '1':
				return 1;
			default:
				var parsed:Null<Int> = Std.parseInt(clean);
				return (parsed != null && !Math.isNaN(parsed)) ? parsed : 0;
		}
	}

	private function getOrCreateCachedCharacter(charName:String, role:Int):Character
	{
		var cache:Map<String, Character> = (role == 0) ? bfCharCache : ((role == 1) ? dadCharCache : gfCharCache);
		if (cache.exists(charName))
			return cache.get(charName);

		var fallback:String = (role == 0) ? 'bf' : ((role == 1) ? 'dad' : 'gf');
		var ch:Character = createCharacterSafe(charName, fallback, role == 0);
		applyCharacterVisualSetup(ch, role);
		ch.dance();
		cache.set(charName, ch);
		return ch;
	}

	private function precacheEventCharacters()
	{
		if (recorderEvents == null) return;
		for (ev in recorderEvents)
		{
			if (ev == null || ev.events == null) continue;
			for (sub in ev.events)
			{
				if (sub == null || sub.length < 3) continue;
				var evName:String = sub[0] != null ? sub[0].trim().toLowerCase() : '';
				if (evName == 'change character')
				{
					var targetName:String = sub[2] != null ? sub[2].trim() : '';
					if (targetName.length == 0) continue;
					var role:Int = parseChangeCharacterRole(sub[1]);
					getOrCreateCachedCharacter(targetName, role);
				}
			}
		}
	}

	private function swapRoleCharacter(role:Int, targetName:String)
	{
		if (targetName == null || targetName.trim().length == 0) return;
		var curChar:Character = (role == 0) ? bf : ((role == 1) ? dad : gf);
		var nextChar:Character = getOrCreateCachedCharacter(targetName, role);
		if (nextChar == null) return;

		if (curChar == nextChar)
		{
			applyCharacterVisualSetup(nextChar, role);
			return;
		}

		var idx:Int = (curChar != null && members != null) ? members.indexOf(curChar) : -1;
		if (curChar != null)
		{
			if (draggedChar == curChar) draggedChar = nextChar;
			remove(curChar, false);
		}

		if (role == 0) bf = nextChar;
		else if (role == 1) dad = nextChar;
		else gf = nextChar;

		applyCharacterVisualSetup(nextChar, role);
		nextChar.holdTimer = 0;
		nextChar.dance();

		if (idx >= 0) insert(idx, nextChar);
		else add(nextChar);
	}

	private function syncCharactersAtTime(timeMs:Float, force:Bool = false)
	{
		if (SONG == null) return;
		var desiredBf:String = (SONG.player1 != null && SONG.player1.length > 0) ? SONG.player1 : 'bf';
		var desiredDad:String = (SONG.player2 != null && SONG.player2.length > 0) ? SONG.player2 : 'dad';
		var desiredGf:String = (SONG.gfVersion != null && SONG.gfVersion.length > 0) ? SONG.gfVersion : 'gf';

		if (recorderEvents != null)
		{
			for (ev in recorderEvents)
			{
				if (ev == null || ev.events == null) continue;
				if (ev.timeMs + offsetMs > timeMs + 1.0) continue;
				for (sub in ev.events)
				{
					if (sub == null || sub.length < 3) continue;
					var evName:String = sub[0] != null ? sub[0].trim().toLowerCase() : '';
					if (evName == 'change character')
					{
						var targetName:String = sub[2] != null ? sub[2].trim() : '';
						if (targetName.length == 0) continue;
						var role:Int = parseChangeCharacterRole(sub[1]);
						if (role == 0) desiredBf = targetName;
						else if (role == 1) desiredDad = targetName;
						else if (role == 2) desiredGf = targetName;
					}
				}
			}
		}

		if (force || _activeGfTarget != desiredGf)
		{
			_activeGfTarget = desiredGf;
			swapRoleCharacter(2, desiredGf);
		}
		if (force || _activeDadTarget != desiredDad)
		{
			_activeDadTarget = desiredDad;
			swapRoleCharacter(1, desiredDad);
		}
		if (force || _activeBfTarget != desiredBf)
		{
			_activeBfTarget = desiredBf;
			swapRoleCharacter(0, desiredBf);
		}
	}

	private function isSideKeyHeld(side:Int):Bool
	{
		if (keysHeld == null) return false;
		for (lane in keysHeld.keys())
		{
			if (side == 1 && lane >= keyCount) return true;
			if (side == 0 && lane < keyCount) return true;
		}
		return false;
	}

	private function updatePlayerCharacterIdle()
	{
		if (bf == null || !bf.visible || bf.specialAnim) return;
		var curName:String = bf.getAnimationName();
		if (curName == null || !curName.startsWith('sing') || curName.endsWith('miss')) return;
		if (isSideKeyHeld(1)) return;

		var stepMs:Float = getMsPerStep();
		var holdLimit = stepMs * 0.0011 * Math.max(1.0, bf.singDuration);
		if (bf.holdTimer >= holdLimit)
		{
			bf.holdTimer = 0;
			bf.dance();
		}
	}

	private function getCharacterVisualCenter(char:Character, out:FlxPoint):FlxPoint
	{
		if (out == null) out = FlxPoint.get();
		if (char == null) return out.set(0, 0);
		if (!char.isAnimateAtlas && char.width > 32 && char.height > 32)
		{
			return out.set(char.x + char.width * 0.5, char.y + char.height * 0.5);
		}
		// for FlxAnimate texture atlas characters (where char.width/height are 0)
		var cx:Float = char.x + (char.isPlayer ? 220.0 : 80.0) * Math.abs(char.scale.x);
		var cy = char.y - 120.0 * Math.abs(char.scale.y);
		return out.set(cx, cy);
	}

	private function frameCameraOnStage()
	{
		if (camGame == null || dad == null || bf == null) return;

		var dadMid:FlxPoint = getCharacterVisualCenter(dad, FlxPoint.get());
		var bfMid:FlxPoint = getCharacterVisualCenter(bf, FlxPoint.get());
		var gfValid:Bool = (gf != null && gf.visible && gf.curCharacter != 'nogf' && !gf.curCharacter.toLowerCase().contains('invisible'));
		var gfMid:FlxPoint = gfValid ? getCharacterVisualCenter(gf, FlxPoint.get()) : FlxPoint.get((dadMid.x + bfMid.x) * 0.5, (dadMid.y + bfMid.y) * 0.5);

		var worldCenterX = (dadMid.x + bfMid.x + gfMid.x) / 3.0;
		var worldCenterY = (dadMid.y + bfMid.y + gfMid.y) / 3.0 - 40.0;

		var spanX = Math.max(600.0, Math.abs(bfMid.x - dadMid.x) + 520.0);
		var fitZoom = 530.0 / spanX;
		camGame.zoom = FlxMath.bound(Math.min(stageDefaultZoom * 0.52, fitZoom), 0.25, 0.58);

		dadMid.put();
		bfMid.put();
		gfMid.put();

		// project worldCenterX, worldCenterY to right-side viewport center (screen X = 1005, Y = 380)
		var targetScreenX = 1005.0;
		var targetScreenY = 380.0;
		camGame.scroll.x = worldCenterX - (FlxG.width * 0.5) - ((targetScreenX - FlxG.width * 0.5) / camGame.zoom);
		camGame.scroll.y = worldCenterY - (FlxG.height * 0.5) - ((targetScreenY - FlxG.height * 0.5) / camGame.zoom);
	}

	private function syncManiaMetricsFromSong(rebuildVisuals:Bool = true)
	{
		curMania = backend.ManiaUtil.getMania(SONG);
		keyCount = curMania + 1;
		totalLanes = keyCount * 2;
		LANE_WIDTH = (keyCount <= 4) ? 50 : Std.int(Math.max(24, Math.floor(450.0 / (totalLanes + 1))));
		gridXOffset = PANEL_WIDTH + LANE_WIDTH + 10;

		var defKeys = backend.ManiaUtil.getDefaultFlxKeys(curMania);
		keyBinds = [for (k in defKeys) cast(k, FlxKey)];
		var kNames:Array<String> = [];
		for (k in keyBinds)
			kNames.push(k == FlxKey.SPACE ? "SPC" : k.toString());
		keyBindNames = (curMania == 3) ? "DFJK" : kNames.join(" ");

		_laneShaders = null;
		Note.globalRgbShaders = [];

		if (!rebuildVisuals || gridPool == null)
			return;

		checkerSectionBmp = FlxGridOverlay.createGrid(LANE_WIDTH, LANE_WIDTH, LANE_WIDTH * keyCount, LANE_WIDTH * 16, true, 0xFFF4F4F4, 0xFFDCDCDC);
		eventCheckerBmp = FlxGridOverlay.createGrid(LANE_WIDTH, LANE_WIDTH, LANE_WIDTH, LANE_WIDTH * 16, true, 0xFFD0D6E2, 0xFFB4BCCB);

		for (grp in [gridPool, eventGridPool, gridLinePool, selectionPool])
		{
			if (grp != null)
			{
				for (m in grp.members) if (m != null) m.destroy();
				grp.clear();
			}
		}
		for (grp in [sustainPool, sustainEndPool, notePool])
		{
			if (grp != null)
			{
				for (m in grp.members) if (m != null) m.destroy();
				grp.clear();
			}
		}
		if (noteLabelPool != null)
		{
			for (m in noteLabelPool.members) if (m != null) m.destroy();
			noteLabelPool.clear();
		}

		if (strumCenterLine != null)
		{
			strumCenterLine.makeGraphic((totalLanes + 1) * LANE_WIDTH, 4, FlxColor.BLACK);
			strumCenterLine.x = gridXOffset - LANE_WIDTH;
		}
		if (previewNote != null)
		{
			previewNote.mania = curMania;
			previewNote.setGraphicSize(LANE_WIDTH - 2, LANE_WIDTH - 2);
			previewNote.updateHitbox();
			previewNote.centerOffsets();
			previewNote.centerOrigin();
		}
		generateStrums();
		#if mobile
		rebuildMobileHitboxColumns();
		#end
		_lastStrumGridX = -99999.0;
		_forceRenderDirty = true;
		updateStrumPositions();
	}

	private function cycleManiaMode()
	{
		var oldKeys:Int = keyCount;
		var nextKeys:Int = (oldKeys % 9) + 1;
		for (n in notes)
		{
			if (n.isPlayerSide == null) n.isPlayerSide = (n.lane >= oldKeys);
			if (n.origSubLane == null) n.origSubLane = n.lane % oldKeys;
			var sub:Int = n.origSubLane % nextKeys;
			n.lane = (n.isPlayerSide ? nextKeys : 0) + sub;
		}
		SONG.mania = nextKeys - 1;
		Reflect.setField(SONG, 'keyCount', nextKeys);
		syncManiaMetricsFromSong(true);
		invalidateNoteCache();
		showToast('Keys Mode: ${nextKeys}K (mania = ${nextKeys - 1})');
	}

	private function generateStrums()
	{
		for (m in strumLineNotes.members) if (m != null) m.destroy();
		strumLineNotes.clear();
		var yCenter = FlxG.height / 2;

		for (i in 0...totalLanes)
		{
			var strum = new StrumNote(gridXOffset + (i * LANE_WIDTH), yCenter, i % keyCount, i < keyCount ? 0 : 1, curMania);
			strum.scrollFactor.set();
			strum.playAnim('static');
			strum.updateHitbox();
			if (strum.width > strum.height)
				strum.setGraphicSize(LANE_WIDTH - 2);
			else
				strum.setGraphicSize(0, LANE_WIDTH - 2);
			strum.updateHitbox();
			strum.x = gridXOffset + (i * LANE_WIDTH) + (LANE_WIDTH / 2) - (strum.width / 2);
			strum.y = yCenter - (strum.height / 2);
			strum.cameras = [camUI];
			strumLineNotes.add(strum);
		}
	}

	private function updateStrumPositions()
	{
		var posDirty = _forceRenderDirty || (gridXOffset != _lastStrumGridX) || (FlxG.height != _lastStrumHeight);
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var colDirty = _forceRenderDirty || (secIdx != _lastStrumSecIdx);
		if (!posDirty && !colDirty) return;

		if (posDirty)
		{
			_lastStrumGridX = gridXOffset;
			_lastStrumHeight = FlxG.height;
			var yCenter = FlxG.height / 2;
			strumCenterLine.x = gridXOffset - LANE_WIDTH;
			strumCenterLine.y = yCenter - 2;

			for (i in 0...strumLineNotes.members.length)
			{
				var strum = strumLineNotes.members[i];
				if (strum == null) continue;
				strum.x = gridXOffset + (i * LANE_WIDTH) + (LANE_WIDTH / 2) - (strum.width / 2);
				strum.y = yCenter - (strum.height / 2);
			}

			if (eventHeaderIcon != null)
				eventHeaderIcon.x = (gridXOffset - LANE_WIDTH) + (LANE_WIDTH - eventHeaderIcon.width) * 0.5;
			if (oppHeaderTxt != null) oppHeaderTxt.x = gridXOffset + ((keyCount * 0.5) * LANE_WIDTH) - (oppHeaderTxt.width / 2);
			if (bfHeaderTxt != null) bfHeaderTxt.x = gridXOffset + ((keyCount * 1.5) * LANE_WIDTH) - (bfHeaderTxt.width / 2);
		}

		if (colDirty)
		{
			_lastStrumSecIdx = secIdx;
			var isGf:Bool = gfSections.exists(secIdx) ? gfSections.get(secIdx) : false;
			var mustHit:Bool = getSectionMustHit(secIdx);

			for (i in 0...strumLineNotes.members.length)
			{
				var strum = strumLineNotes.members[i];
				if (strum == null) continue;
				var sideMatch = (i >= keyCount && mustHit) || (i < keyCount && !mustHit);
				var targetStrumCol:FlxColor = (isGf && sideMatch) ? 0xFFFF88CC : FlxColor.WHITE;
				if (strum.color != targetStrumCol) strum.color = targetStrumCol;
			}
		}
	}

	private inline function addLeftPanel(obj:flixel.FlxBasic):flixel.FlxBasic
	{
		if (leftPanelGroup != null) leftPanelGroup.add(obj);
		else add(obj);
		return obj;
	}

	private function createDAWInterface()
	{
		// left panel (300px wide, dark #19191E with #00FF96 neon right border)
		leftPanelBg = new FlxSprite(0, 0).makeGraphic(PANEL_WIDTH, FlxG.height, COLOR_PANEL);
		leftPanelBg.scrollFactor.set();
		leftPanelBg.cameras = [camUI];
		leftPanelBg.active = false;
		addLeftPanel(leftPanelBg);

		leftPanelBorder = new FlxSprite(PANEL_WIDTH - 2, 0).makeGraphic(2, FlxG.height, COLOR_PANEL_ACCENT);
		leftPanelBorder.scrollFactor.set();
		leftPanelBorder.cameras = [camUI];
		leftPanelBorder.active = false;
		addLeftPanel(leftPanelBorder);

		infoText = new FlxText(16, 12, PANEL_WIDTH - 24, "", 13);
		infoText.setFormat(Paths.font("vcr.ttf"), 13, 0xFFDCDFE6, LEFT);
		infoText.scrollFactor.set();
		infoText.cameras = [camUI];
		infoText.active = false;
		addLeftPanel(infoText);

		timeText = new FlxText(16, 166, PANEL_WIDTH - 24, "", 13);
		timeText.setFormat(Paths.font("vcr.ttf"), 13, 0xFF00FF96, LEFT);
		timeText.scrollFactor.set();
		timeText.cameras = [camUI];
		timeText.active = false;
		addLeftPanel(timeText);

		controlsText = new FlxText(16, 196, PANEL_WIDTH - 24, "", 11);
		controlsText.setFormat(Paths.font("vcr.ttf"), 11, 0xFF828796, LEFT);
		controlsText.scrollFactor.set();
		controlsText.cameras = [camUI];
		controlsText.active = false;
		addLeftPanel(controlsText);

		var btnsStartY:Float = 348;
		var btnW:Float = 128;
		var btnH:Float = 28;
		var stepY:Float = 32;
		var x1:Float = 14;
		var x2:Float = 152;

		var specs:Array<{id:String, label:String, col:Int, row:Int, color:FlxColor, fn:Int->Void}> = [
			{id: "new", label: "NEW", col: 0, row: 0, color: ACCENT_FILE, fn: function(_) askConfirm("Create a new empty chart?", newChartFile)},
			{id: "import", label: "IMPORT", col: 1, row: 0, color: ACCENT_FILE, fn: function(_) openChartDialog()},
			{id: "save_as", label: "SAVE AS", col: 0, row: 1, color: ACCENT_FILE, fn: function(_) saveChartDialog()},
			{id: "audio", label: "AUDIO", col: 1, row: 1, color: ACCENT_AUDIO, fn: function(_) loadExternalAudioDialog()},
			{id: "swap", label: "SWAP", col: 0, row: 2, color: ACCENT_EDIT, fn: function(b) if (b == 3) askConfirm("Swap ALL notes in chart?", swapAllNotes) else swapCurrentSection()},
			{id: "clear", label: "CLEAR", col: 1, row: 2, color: ACCENT_DANGER, fn: function(b) if (b == 3) askConfirm("Clear ALL notes in chart?", clearAllNotes) else clearCurrentSection()},
			{id: "test_play", label: "TEST PLAY", col: 0, row: 3, color: ACCENT_GAME, fn: function(_) testInPlayState()},
			{id: "keybinds", label: "KEYBINDS", col: 1, row: 3, color: ACCENT_EDIT, fn: function(_) openKeybindsOverlay()},
			{id: "stage_bg", label: "STAGE BG: ON", col: 0, row: 4, color: ACCENT_STAGE, fn: function(b) if (b == 3) cycleStage() else toggleStageBg()},
			{id: "reset_pos", label: "RESET CHARS", col: 1, row: 4, color: ACCENT_STAGE, fn: function(_) resetCharPositions()},
			{id: "grid_ed", label: "BACK TO CHART EDITOR", col: 0, row: 5, color: ACCENT_STAGE, fn: function(_) switchToGridEditor()},
			{id: "gf_sec", label: "GF SECTION", col: 1, row: 5, color: ACCENT_GAME, fn: function(_) toggleGfSection()},
			{id: "must_hit", label: "MUST HIT", col: 0, row: 6, color: ACCENT_GAME, fn: function(_) toggleMustHitSection()},
			{id: "hitsounds", label: "HITSOUNDS", col: 1, row: 6, color: ACCENT_AUDIO, fn: function(_) openHitsoundsOverlay()},
			{id: "lock_lane", label: "UNLOCK LANE", col: 0, row: 7, color: ACCENT_EDIT, fn: function(_) toggleLockLanes()},
			{id: "change_char", label: "CHANGE CHAR", col: 1, row: 7, color: ACCENT_CHAR, fn: function(_) openCharSelectOverlay()},
			{id: "clear_audio", label: "CLEAR AUDIO", col: 0, row: 8, color: ACCENT_DANGER, fn: function(_) askConfirm("Stop & unload song audio?", clearAudioLogic)},
			{id: "note_type", label: "NOTE TYPE", col: 1, row: 8, color: ACCENT_EDIT, fn: function(_) openNoteTypeOverlay()},
			{id: "splashes", label: "SPLASHES: ON", col: 0, row: 9, color: ACCENT_GAME, fn: function(_) toggleSplashes()},
			{id: "events", label: "EVENTS (E)", col: 1, row: 9, color: ACCENT_AUDIO, fn: function(_) openEventEditorOverlay()}
		];

		for (s in specs)
		{
			var bx:Float = (s.col == 0) ? x1 : x2;
			var by:Float = btnsStartY + (s.row * stepY);

			var def:DAWButtonDef = {
				id: s.id,
				label: s.label,
				x: bx,
				y: by,
				w: btnW,
				h: btnH,
				accentColor: s.color,
				onClick: s.fn
			};
			dawButtons.push(def);

			var border = new FlxSprite(bx, by).makeGraphic(Std.int(btnW), Std.int(btnH), COLOR_BTN_BORDER);
			border.scrollFactor.set();
			border.cameras = [camUI];
			border.active = false;
			addLeftPanel(border);
			dawBtnBorders.push(border);

			var bg = new FlxSprite(bx + 1, by + 1).makeGraphic(Std.int(btnW - 2), Std.int(btnH - 2), COLOR_BTN_BG);
			bg.scrollFactor.set();
			bg.cameras = [camUI];
			bg.active = false;
			addLeftPanel(bg);
			dawBtnBgs.push(bg);

			var pill = new FlxSprite(bx + 3, by + 4).makeGraphic(4, Std.int(btnH - 8), s.color);
			pill.scrollFactor.set();
			pill.cameras = [camUI];
			pill.active = false;
			addLeftPanel(pill);
			dawBtnPills.push(pill);

			var fSize:Int = (s.label.length > 14) ? 9 : 12;
			var yOff:Float = (s.label.length > 14) ? 5.5 : 7.0;
			var txt = new FlxText(bx + 8, by + (btnH / 2) - yOff, btnW - 10, s.label, fSize);
			txt.setFormat(Paths.font("vcr.ttf"), fSize, 0xFFD7DCE6, CENTER);
			txt.scrollFactor.set();
			txt.cameras = [camUI];
			txt.active = false;
			addLeftPanel(txt);
			dawBtnTexts.push(txt);
		}

		scrollbarBg = new FlxSprite(FlxG.width - SCROLLBAR_WIDTH, 0).makeGraphic(SCROLLBAR_WIDTH, FlxG.height, 0xFF1E1E23);
		scrollbarBg.scrollFactor.set();
		scrollbarBg.cameras = [camUI];
		add(scrollbarBg);

		scrollbarThumb = new FlxSprite(FlxG.width - SCROLLBAR_WIDTH + 2, 0).makeGraphic(1, 1, 0xFFC8C8CD);
		scrollbarThumb.origin.set(0, 0);
		scrollbarThumb.scale.set(SCROLLBAR_WIDTH - 4, 48);
		scrollbarThumb.scrollFactor.set();
		scrollbarThumb.cameras = [camUI];
		add(scrollbarThumb);

		// top-Right close button (X)
		closeBtnBg = new FlxSprite(FlxG.width - 55, 10).makeGraphic(32, 32, 0xFFC80000);
		closeBtnBg.scrollFactor.set();
		closeBtnBg.cameras = [camUI];
		add(closeBtnBg);

		closeBtnText = new FlxText(FlxG.width - 55, 14, 32, "X", 20);
		closeBtnText.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		closeBtnText.scrollFactor.set();
		closeBtnText.cameras = [camUI];
		add(closeBtnText);

		// bottom lane headers (EVENTS ICON + OPPONENT / BOYFRIEND)
		eventHeaderIcon = new FlxSprite(0, FlxG.height - 34).loadGraphic(eventIconBmp);
		eventHeaderIcon.setGraphicSize(26, 26);
		eventHeaderIcon.updateHitbox();
		eventHeaderIcon.scrollFactor.set();
		eventHeaderIcon.cameras = [camUI];
		add(eventHeaderIcon);

		oppHeaderTxt = new FlxText(0, FlxG.height - 26, 150, "OPPONENT", 13);
		oppHeaderTxt.setFormat(Paths.font("vcr.ttf"), 13, 0xFFB0B0B8, CENTER, OUTLINE, FlxColor.BLACK);
		oppHeaderTxt.scrollFactor.set();
		oppHeaderTxt.cameras = [camUI];
		add(oppHeaderTxt);

		bfHeaderTxt = new FlxText(0, FlxG.height - 26, 150, "BOYFRIEND", 13);
		bfHeaderTxt.setFormat(Paths.font("vcr.ttf"), 13, 0xFFB0B0B8, CENTER, OUTLINE, FlxColor.BLACK);
		bfHeaderTxt.scrollFactor.set();
		bfHeaderTxt.cameras = [camUI];
		add(bfHeaderTxt);

		statusToastText = new FlxText(PANEL_WIDTH + 15, 12, FlxG.width - PANEL_WIDTH - #if mobile 405 #else 80 #end, "", 16);
		statusToastText.setFormat(Paths.font("vcr.ttf"), 16, 0xFF00FFCC, LEFT, OUTLINE, FlxColor.BLACK);
		statusToastText.scrollFactor.set();
		statusToastText.cameras = [camUI];
		statusToastText.alpha = 0;
		add(statusToastText);

		updateStrumPositions();
	}

	// NATIVE MIUIX INTERFACE (Activated when ClientPrefs.data.miuixTheme)

	private function makeMiuixRoundedBmp(w:Int, h:Int, color:Int, radius:Float, ?borderCol:Int = 0, borderWidth:Float = 0):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new Shape();
		if (borderWidth > 0 && borderCol != 0)
			shape.graphics.lineStyle(borderWidth, borderCol & 0xFFFFFF, ((borderCol >>> 24) & 0xFF) / 255.0);
		shape.graphics.beginFill(color & 0xFFFFFF, ((color >>> 24) & 0xFF) / 255.0);
		shape.graphics.drawRoundRect(borderWidth * 0.5, borderWidth * 0.5, w - borderWidth, h - borderWidth, radius * 2, radius * 2);
		shape.graphics.endFill();
		bmp.draw(shape, null, null, null, null, true);
		return bmp;
	}

	private function makeMiuixCircleBmp(d:Int, color:Int):BitmapData
	{
		var bmp = new BitmapData(d, d, true, 0x00000000);
		var shape = new Shape();
		shape.graphics.beginFill(color & 0xFFFFFF, ((color >>> 24) & 0xFF) / 255.0);
		shape.graphics.drawCircle(d * 0.5, d * 0.5, d * 0.5);
		shape.graphics.endFill();
		bmp.draw(shape, null, null, null, null, true);
		return bmp;
	}

	private function makeMiuixSpr(x:Float, y:Float, w:Int, h:Int, color:Int, radius:Float, ?borderCol:Int = 0, borderWidth:Float = 0):FlxSprite
	{
		var s = new FlxSprite(x, y).loadGraphic(makeMiuixRoundedBmp(w, h, color, radius, borderCol, borderWidth));
		s.scrollFactor.set();
		s.cameras = [camUI];
		s.active = false;
		return s;
	}

	private function makeMiuixTxt(x:Float, y:Float, w:Float, text:String, size:Int, color:Int, bold:Bool = false, align:FlxTextAlign = LEFT):FlxText
	{
		var t = new FlxText(x, y, w, text, size);
		t.setFormat(Paths.resolveUiFontForText(text), size, color, align);
		t.bold = bold;
		t.scrollFactor.set();
		t.cameras = [camUI];
		t.active = false;
		return t;
	}

	private function addMiuixActionBtn(id:String, x:Float, y:Float, w:Float, h:Float, label:String, baseCol:Int, hoverCol:Int, txtCol:Int, fn:Int->Void)
	{
		dawButtons.push({
			id: id,
			label: label,
			x: x,
			y: y,
			w: w,
			h: h,
			accentColor: hoverCol,
			onClick: fn
		});
		var bg = makeMiuixSpr(x, y, Std.int(w), Std.int(h), 0xFFFFFFFF, 10);
		bg.color = baseCol;
		addLeftPanel(bg);
		dawBtnBgs.push(bg);
		miuixBtnColors.push({base: baseCol, hover: hoverCol, isOver: false});

		var txt = makeMiuixTxt(x + 4, y + (h * 0.5) - 7, w - 8, label, 11, txtCol, true, CENTER);
		addLeftPanel(txt);
		dawBtnTexts.push(txt);
	}

	private function addMiuixToggleSwitch(id:String, x:Float, y:Float, w:Float, title:String, sub:String, initVal:Bool, fn:Int->Void)
	{
		addLeftPanel(makeMiuixTxt(x + 12, y + 5, w - 70, title, 11, 0xFFF2F2F2, true));
		addLeftPanel(makeMiuixTxt(x + 12, y + 19, w - 70, sub, 9, 0xFF8C8C94));

		var swX:Float = x + w - 50;
		var swY:Float = y + 8;
		var track = makeMiuixSpr(swX, swY, 38, 20, 0xFFFFFFFF, 10);
		track.color = initVal ? 0xFF277AF7 : 0xFF434343;
		addLeftPanel(track);

		var knob = new FlxSprite(initVal ? swX + 20 : swX + 3, swY + 3).loadGraphic(makeMiuixCircleBmp(14, 0xFFFFFFFF));
		knob.scrollFactor.set();
		knob.cameras = [camUI];
		knob.active = false;
		addLeftPanel(knob);

		miuixSwitches.push({
			id: id,
			x: x, y: y, w: w, h: 36,
			state: initVal,
			track: track,
			knob: knob,
			onClick: fn
		});
	}

	private function createMiuixInterface()
	{
		var pad:Float = 10;
		var cardW:Int = PANEL_WIDTH - 20; // 280

		leftPanelBg = new FlxSprite(0, 0).makeGraphic(PANEL_WIDTH, FlxG.height, 0xFF000000);
		leftPanelBg.scrollFactor.set();
		leftPanelBg.cameras = [camUI];
		leftPanelBg.active = false;
		addLeftPanel(leftPanelBg);

		leftPanelBorder = new FlxSprite(PANEL_WIDTH - 1, 0).makeGraphic(1, FlxG.height, 0xFF393939);
		leftPanelBorder.scrollFactor.set();
		leftPanelBorder.cameras = [camUI];
		leftPanelBorder.active = false;
		addLeftPanel(leftPanelBorder);

		// header card (y: 8..88)
		var y0:Float = 8;
		addLeftPanel(makeMiuixSpr(pad, y0, cardW, 80, 0xFF242424, 16));
		miuixSongTitleTxt = makeMiuixTxt(pad + 12, y0 + 10, 165, SONG.song, 15, 0xFFF2F2F2, true);
		addLeftPanel(miuixSongTitleTxt);
		miuixSongSubTxt = makeMiuixTxt(pad + 12, y0 + 30, 175, '${SONG.bpm} BPM • ${notes.length} notes', 10, 0xFF8C8C94);
		addLeftPanel(miuixSongSubTxt);

		addLeftPanel(makeMiuixSpr(pad + cardW - 88, y0 + 10, 76, 26, 0xFF2B3B54, 11));
		timeText = makeMiuixTxt(pad + cardW - 88, y0 + 16, 76, "0:00.00", 11, 0xFF4788FF, true, CENTER);
		addLeftPanel(timeText);

		addLeftPanel(makeMiuixSpr(pad + 12, y0 + 50, 96, 20, 0xFF1D2D46, 10));
		miuixSecChipTxt = makeMiuixTxt(pad + 12, y0 + 53, 96, "Sec 0 • DAD", 9, 0xFF6EA8FF, true, CENTER);
		addLeftPanel(miuixSecChipTxt);

		addLeftPanel(makeMiuixSpr(pad + 114, y0 + 50, 72, 20, 0xFF2D2D2D, 10));
		miuixSnapChipTxt = makeMiuixTxt(pad + 114, y0 + 53, 72, "Snap 1/16", 9, 0xFFDCDFE6, true, CENTER);
		addLeftPanel(miuixSnapChipTxt);

		addLeftPanel(makeMiuixSpr(pad + 192, y0 + 50, 76, 20, 0xFF2D2D2D, 10));
		miuixZoomChipTxt = makeMiuixTxt(pad + 192, y0 + 53, 76, "Zoom 1x", 9, 0xFFDCDFE6, true, CENTER);
		addLeftPanel(miuixZoomChipTxt);

		// segmented control OPP | BF (y: 94..126)
		var ySeg:Float = 94;
		addLeftPanel(makeMiuixSpr(pad, ySeg, cardW, 32, 0xFF242424, 12));
		var segW = Std.int((cardW - 10) / 2);
		miuixSegOppBg = makeMiuixSpr(pad + 3, ySeg + 3, segW, 26, 0xFF2D2D2D, 10);
		miuixSegBfBg = makeMiuixSpr(pad + 7 + segW, ySeg + 3, segW, 26, 0xFF2D2D2D, 10);
		addLeftPanel(miuixSegOppBg);
		addLeftPanel(miuixSegBfBg);
		miuixSegOppTxt = makeMiuixTxt(pad + 3, ySeg + 8, segW, "OPP (Dad)", 11, 0xFF8C8C94, true, CENTER);
		miuixSegBfTxt = makeMiuixTxt(pad + 7 + segW, ySeg + 8, segW, "BF (Player)", 11, 0xFFFFFFFF, true, CENTER);
		addLeftPanel(miuixSegOppTxt);
		addLeftPanel(miuixSegBfTxt);
		miuixSegOppBg.visible = (activeSide == 0);
		miuixSegBfBg.visible = (activeSide == 1);

		// file & transport card (y: 132..236)
		var yFile:Float = 132;
		addLeftPanel(makeMiuixSpr(pad, yFile, cardW, 104, 0xFF242424, 16));
		var qW = (cardW - 26) / 4; // ~63.5
		addMiuixActionBtn("new", pad + 8, yFile + 8, qW, 26, "New", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) askConfirm("Create a new empty chart?", newChartFile));
		addMiuixActionBtn("import", pad + 8 + (qW + 3), yFile + 8, qW, 26, "Import", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) openChartDialog());
		addMiuixActionBtn("save_as", pad + 8 + (qW + 3) * 2, yFile + 8, qW, 26, "Save", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) saveChartDialog());
		addMiuixActionBtn("audio", pad + 8 + (qW + 3) * 3, yFile + 8, qW, 26, "Audio", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) loadExternalAudioDialog());

		addMiuixActionBtn("test_play", pad + 8, yFile + 40, cardW - 16, 28, "Test Play (ENTER)", 0xFF277AF7, 0xFF3B88FA, 0xFFFFFFFF, function(_) testInPlayState());
		addMiuixActionBtn("grid_ed", pad + 8, yFile + 72, cardW - 16, 24, "Back to Chart Editor (F11)", 0xFF2D2D2D, 0xFF3A3A42, 0xFFDCDFE6, function(_) switchToGridEditor());

		// switches card (y: 242..420)
		var ySw:Float = 242;
		addLeftPanel(makeMiuixSpr(pad, ySw, cardW, 178, 0xFF242424, 16));
		addMiuixToggleSwitch("stage_bg", pad, ySw, cardW, "Stage Background", "Toggle stage visibility", showStageBg, function(_) toggleStageBg());
		addMiuixToggleSwitch("must_hit", pad, ySw + 35, cardW, "Must Hit Section", "Camera focus on Boyfriend", true, function(_) toggleMustHitSection());
		addMiuixToggleSwitch("gf_sec", pad, ySw + 70, cardW, "GF Section", "Girlfriend sings this section", false, function(_) toggleGfSection());
		addMiuixToggleSwitch("lock_lane", pad, ySw + 105, cardW, "Lock Lanes", "Prevent horizontal grid drag", lanesLocked, function(_) toggleLockLanes());
		addMiuixToggleSwitch("splashes", pad, ySw + 140, cardW, "Note Splashes", "Show splash effect on hits", splashesEnabled, function(_) toggleSplashes());

		// chart tools card (y: 426..616) - explicit 1-tap touch access for all actions
		var yTools:Float = 426;
		addLeftPanel(makeMiuixSpr(pad, yTools, cardW, 190, 0xFF242424, 16));
		var tW = (cardW - 22) / 2; // 129
		addMiuixActionBtn("swap", pad + 8, yTools + 7, tW, 25, "Swap Sec", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) swapCurrentSection());
		addMiuixActionBtn("swap_all", pad + 14 + tW, yTools + 7, tW, 25, "Swap All", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) askConfirm("Swap ALL notes in chart?", swapAllNotes));

		addMiuixActionBtn("clear", pad + 8, yTools + 36, tW, 25, "Clear Sec", 0xFF38100E, 0xFF4D1512, 0xFFFF8B88, function(_) clearCurrentSection());
		addMiuixActionBtn("clear_all", pad + 14 + tW, yTools + 36, tW, 25, "Clear All", 0xFF38100E, 0xFF4D1512, 0xFFFF8B88, function(_) askConfirm("Clear ALL notes in chart?", clearAllNotes));

		addMiuixActionBtn("keybinds", pad + 8, yTools + 65, tW, 25, "Keybinds", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) openKeybindsOverlay());
		addMiuixActionBtn("hitsounds", pad + 14 + tW, yTools + 65, tW, 25, "Hitsounds", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) openHitsoundsOverlay());

		addMiuixActionBtn("change_char", pad + 8, yTools + 94, tW, 25, "Change Char", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) openCharSelectOverlay());
		addMiuixActionBtn("note_type", pad + 14 + tW, yTools + 94, tW, 25, "Note Type", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) openNoteTypeOverlay());

		addMiuixActionBtn("reset_pos", pad + 8, yTools + 123, tW, 25, "Reset Chars", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) resetCharPositions());
		addMiuixActionBtn("cycle_stage", pad + 14 + tW, yTools + 123, tW, 25, "Cycle Stage", 0xFF2D2D2D, 0xFF3A3A42, 0xFFF2F2F2, function(_) cycleStage());

		addMiuixActionBtn("events", pad + 8, yTools + 152, tW, 26, "Events (E)", 0xFF5A3714, 0xFF7A4B1B, 0xFFF7C97E, function(_) openEventEditorOverlay());
		addMiuixActionBtn("clear_audio", pad + 14 + tW, yTools + 152, tW, 26, "Clear Audio", 0xFF38100E, 0xFF4D1512, 0xFFFF8B88, function(_) askConfirm("Stop & unload song audio?", clearAudioLogic));

		// controls card (y: 622..714)
		var yCtrl:Float = 622;
		addLeftPanel(makeMiuixSpr(pad, yCtrl, cardW, 92, 0xFF242424, 16));
		infoText = makeMiuixTxt(pad + 12, yCtrl + 6, cardW - 24, "", 10, 0xFFDCDFE6);
		addLeftPanel(infoText);
		controlsText = makeMiuixTxt(pad + 12, yCtrl + 34, cardW - 24, "", 9, 0xFF8C8C94);
		addLeftPanel(controlsText);

		scrollbarBg = new FlxSprite(FlxG.width - SCROLLBAR_WIDTH, 0).makeGraphic(SCROLLBAR_WIDTH, FlxG.height, 0xFF141418);
		scrollbarBg.scrollFactor.set();
		scrollbarBg.cameras = [camUI];
		scrollbarBg.active = false;
		add(scrollbarBg);

		scrollbarThumb = makeMiuixSpr(FlxG.width - SCROLLBAR_WIDTH + 3, 0, SCROLLBAR_WIDTH - 6, 48, 0xFF3D3D46, 6);
		scrollbarThumb.origin.set(0, 0);
		add(scrollbarThumb);

		// top-Right circular close button (X)
		closeBtnBg = makeMiuixSpr(FlxG.width - 56, 12, 32, 32, 0xFFFFFFFF, 16);
		closeBtnBg.color = 0xFFD92626;
		add(closeBtnBg);

		closeBtnText = makeMiuixTxt(FlxG.width - 56, 19, 32, "X", 14, 0xFFFFFFFF, true, CENTER);
		add(closeBtnText);

		// bottom lane headers (EVENTS ICON + OPPONENT / BOYFRIEND)
		eventHeaderIcon = new FlxSprite(0, FlxG.height - 34).loadGraphic(eventIconBmp);
		eventHeaderIcon.setGraphicSize(26, 26);
		eventHeaderIcon.updateHitbox();
		eventHeaderIcon.scrollFactor.set();
		eventHeaderIcon.cameras = [camUI];
		add(eventHeaderIcon);

		oppHeaderTxt = makeMiuixTxt(0, FlxG.height - 26, 150, "OPPONENT", 11, 0xFFC084FC, true, CENTER);
		add(oppHeaderTxt);

		bfHeaderTxt = makeMiuixTxt(0, FlxG.height - 26, 150, "BOYFRIEND", 11, 0xFF38BDF8, true, CENTER);
		add(bfHeaderTxt);

		var barW = 280;
		var barX:Float = (gridXOffset + 8 * LANE_WIDTH) + ((FlxG.width - SCROLLBAR_WIDTH - (gridXOffset + 8 * LANE_WIDTH) - barW) * 0.5);
		add(makeMiuixSpr(barX, FlxG.height - 54, barW, 40, 0xE01C1C20, 20, 0x22FFFFFF, 1));
		miuixPlayBtnBg = makeMiuixSpr(barX + 6, FlxG.height - 49, 86, 30, 0xFFFFFFFF, 15);
		miuixPlayBtnBg.color = 0xFF277AF7;
		add(miuixPlayBtnBg);
		miuixPlayBtnTxt = makeMiuixTxt(barX + 6, FlxG.height - 41, 86, "Play", 11, 0xFFFFFFFF, true, CENTER);
		add(miuixPlayBtnTxt);
		add(makeMiuixTxt(barX + 100, FlxG.height - 40, 174, "SPACE: Play  •  R: Reset", 10, 0xFF8C8C94, true));

		statusToastText = makeMiuixTxt(PANEL_WIDTH + 15, 12, FlxG.width - PANEL_WIDTH - #if mobile 405 #else 80 #end, "", 13, 0xFF6EA8FF, true);
		statusToastText.alpha = 0;
		add(statusToastText);

		updateStrumPositions();
	}

	private function createOverlaySystem()
	{
		#if mobile
		createMobileRecorderControls();
		#end

		overlayGroup = new FlxGroup();
		add(overlayGroup);

		overlayDim = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
		overlayDim.scrollFactor.set();
		overlayDim.cameras = [camUI];
		overlayGroup.add(overlayDim);

		overlayBorder = new FlxSprite(0, 0).makeGraphic(526, 366, ACCENT_EDIT);
		overlayBorder.screenCenter();
		overlayBorder.scrollFactor.set();
		overlayBorder.cameras = [camUI];
		overlayGroup.add(overlayBorder);

		overlayBox = new FlxSprite(0, 0).makeGraphic(520, 360, 0xFF242424);
		overlayBox.screenCenter();
		overlayBox.scrollFactor.set();
		overlayBox.cameras = [camUI];
		overlayGroup.add(overlayBox);

		overlayTitle = new FlxText(overlayBox.x + 20, overlayBox.y + 18, 480, "", 22);
		overlayTitle.setFormat(Paths.font("vcr.ttf"), 22, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		overlayTitle.scrollFactor.set();
		overlayTitle.cameras = [camUI];
		overlayGroup.add(overlayTitle);

		overlayBody = new FlxText(overlayBox.x + 25, overlayBox.y + 62, 470, "", 15);
		overlayBody.setFormat(Paths.font("vcr.ttf"), 15, 0xFFDCDFE6, LEFT, OUTLINE, FlxColor.BLACK);
		overlayBody.scrollFactor.set();
		overlayBody.cameras = [camUI];
		overlayGroup.add(overlayBody);

		overlayBtnYes = new PsychUIButton(overlayBox.x + 110, overlayBox.y + 296, "YES", function() {
			closeOverlayFromButton(true);
		}, 130, 38);
		overlayBtnYes.normalStyle.bgColor = ACCENT_DANGER;
		overlayBtnYes.normalStyle.textColor = FlxColor.WHITE;
		overlayBtnYes.scrollFactor.set();
		overlayBtnYes.cameras = [camUI];
		overlayGroup.add(overlayBtnYes);

		overlayBtnNo = new PsychUIButton(overlayBox.x + 280, overlayBox.y + 296, "NO / CLOSE", function() {
			closeOverlayFromButton(false);
		}, 130, 38);
		overlayBtnNo.scrollFactor.set();
		overlayBtnNo.cameras = [camUI];
		overlayGroup.add(overlayBtnNo);

		overlayGroup.visible = false;
		overlayGroup.active = false;
	}

	private function closeOverlayFromButton(confirmed:Bool)
	{
		var mode = overlayMode;
		overlayMode = NONE;
		if (overlayGroup != null) overlayGroup.visible = overlayGroup.active = false;
		if (eventOverlayGroup != null) eventOverlayGroup.visible = eventOverlayGroup.active = false;
		if (evDropDown != null) evDropDown.showDropDown(false);
		backend.ui.PsychUIInputText.focusOn = null;
		#if mobile
		if (FlxG.stage != null && FlxG.stage.window != null)
			FlxG.stage.window.textInputEnabled = false;
		#end
		_forceRenderDirty = true;

		if (mode == CONFIRM)
		{
			if (confirmed && confirmCallback != null) confirmCallback();
		}
		else if (mode == NOTE_TYPE)
		{
			showToast("Note Type: " + (currentNoteType == "" ? "Normal" : currentNoteType));
		}
		else if (mode == CHAR_SELECT)
		{
			createCharacters();
			showToast('Characters updated: BF=${SONG.player1}, DAD=${SONG.player2}, GF=${SONG.gfVersion}');
		}
		else if (mode == EVENT_EDIT)
		{
			sortRecorderEvents();
			_forceCharEventSync = true;
		}
	}

	private function createEventOverlaySystem()
	{
		eventOverlayGroup = new FlxGroup();
		add(eventOverlayGroup);

		var evDim = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
		evDim.scrollFactor.set();
		evDim.cameras = [camUI];
		eventOverlayGroup.add(evDim);

		var boxW = 600;
		var boxH = 440;
		var evBorder = new FlxSprite(0, 0).makeGraphic(boxW + 6, boxH + 6, ACCENT_EDIT);
		evBorder.screenCenter();
		evBorder.scrollFactor.set();
		evBorder.cameras = [camUI];
		eventOverlayGroup.add(evBorder);

		eventOverlayBox = new FlxSprite(0, 0).makeGraphic(boxW, boxH, 0xFF181B22);
		eventOverlayBox.screenCenter();
		eventOverlayBox.scrollFactor.set();
		eventOverlayBox.cameras = [camUI];
		eventOverlayGroup.add(eventOverlayBox);

		var bx:Float = eventOverlayBox.x;
		var by:Float = eventOverlayBox.y;

		var titleTxt = new FlxText(bx + 20, by + 16, boxW - 40, "EVENTS EDITOR", 20);
		titleTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		titleTxt.scrollFactor.set();
		titleTxt.cameras = [camUI];
		eventOverlayGroup.add(titleTxt);

		evTimeText = new FlxText(bx + 20, by + 44, boxW - 40, "", 13);
		evTimeText.setFormat(Paths.font("vcr.ttf"), 13, 0xFFFFCC66, CENTER, OUTLINE, FlxColor.BLACK);
		evTimeText.scrollFactor.set();
		evTimeText.cameras = [camUI];
		eventOverlayGroup.add(evTimeText);

		var lblEvent = new FlxText(bx + 24, by + 74, 160, "Event:", 12);
		lblEvent.setFormat(Paths.font("vcr.ttf"), 12, 0xFFDCDFE6, LEFT, OUTLINE, FlxColor.BLACK);
		lblEvent.scrollFactor.set();
		lblEvent.cameras = [camUI];
		eventOverlayGroup.add(lblEvent);

		var evNames:Array<String> = [for (ev in eventsList) ev[0]];
		if (evNames.length == 0) evNames = [''];

		var removeBtn = new PsychUIButton(bx + 324, by + 92, "-", function() {
			if (selectedEventNote != null)
			{
				if (selectedEventNote.events.length > 1)
				{
					var idx = Std.int(FlxMath.bound(curEventSelected, 0, selectedEventNote.events.length - 1));
					selectedEventNote.events.splice(idx, 1);
					curEventSelected = Std.int(Math.max(0, Math.min(curEventSelected - 1, selectedEventNote.events.length - 1)));
					updateEventOverlayUI();
					_forceRenderDirty = true;
				}
				else
				{
					deleteSelectedEvent();
					closeOverlayFromButton(false);
					showToast("Event removed", ACCENT_DANGER);
				}
			}
		}, 32, 24);
		removeBtn.normalStyle.bgColor = FlxColor.RED;
		removeBtn.normalStyle.textColor = FlxColor.WHITE;
		removeBtn.scrollFactor.set();
		removeBtn.cameras = [camUI];
		eventOverlayGroup.add(removeBtn);

		var addBtn = new PsychUIButton(bx + 366, by + 92, "+", function() {
			var curName:String = (evDropDown != null && evDropDown.selectedIndex >= 0 && evDropDown.selectedIndex < eventsList.length)
				? eventsList[evDropDown.selectedIndex][0]
				: (evDropDown != null ? evDropDown.text : eventPresetName);
			var v1:String = (evValue1Input != null) ? evValue1Input.text : '';
			var v2:String = (evValue2Input != null) ? evValue2Input.text : '';
			if (selectedEventNote == null)
			{
				selectedEventNote = addOrMergeRecorderEvent(pendingEventTimeMs, curName, v1, v2);
				curEventSelected = selectedEventNote.events.length - 1;
			}
			else
			{
				selectedEventNote.events.push([curName, v1, v2]);
				curEventSelected = selectedEventNote.events.length - 1;
			}
			cachedMaxSongTime = -1.0;
			_forceRenderDirty = true;
			updateEventOverlayUI();
		}, 32, 24);
		addBtn.normalStyle.bgColor = FlxColor.GREEN;
		addBtn.normalStyle.textColor = FlxColor.WHITE;
		addBtn.scrollFactor.set();
		addBtn.cameras = [camUI];
		eventOverlayGroup.add(addBtn);

		var leftBtn = new PsychUIButton(bx + 426, by + 92, "<", function() {
			if (selectedEventNote != null && selectedEventNote.events.length > 0)
			{
				curEventSelected = FlxMath.wrap(curEventSelected - 1, 0, selectedEventNote.events.length - 1);
				updateEventOverlayUI();
			}
		}, 32, 24);
		leftBtn.scrollFactor.set();
		leftBtn.cameras = [camUI];
		eventOverlayGroup.add(leftBtn);

		var rightBtn = new PsychUIButton(bx + 468, by + 92, ">", function() {
			if (selectedEventNote != null && selectedEventNote.events.length > 0)
			{
				curEventSelected = FlxMath.wrap(curEventSelected + 1, 0, selectedEventNote.events.length - 1);
				updateEventOverlayUI();
			}
		}, 32, 24);
		rightBtn.scrollFactor.set();
		rightBtn.cameras = [camUI];
		eventOverlayGroup.add(rightBtn);

		evSelectedText = new FlxText(bx + 324, by + 124, 250, "", 12);
		evSelectedText.setFormat(Paths.font("vcr.ttf"), 12, 0xFF9EC5FF, LEFT, OUTLINE, FlxColor.BLACK);
		evSelectedText.scrollFactor.set();
		evSelectedText.cameras = [camUI];
		eventOverlayGroup.add(evSelectedText);

		var lblV1 = new FlxText(bx + 24, by + 158, 160, "Value 1:", 12);
		lblV1.setFormat(Paths.font("vcr.ttf"), 12, 0xFFDCDFE6, LEFT, OUTLINE, FlxColor.BLACK);
		lblV1.scrollFactor.set();
		lblV1.cameras = [camUI];
		eventOverlayGroup.add(lblV1);

		var lblV2 = new FlxText(bx + 312, by + 158, 160, "Value 2:", 12);
		lblV2.setFormat(Paths.font("vcr.ttf"), 12, 0xFFDCDFE6, LEFT, OUTLINE, FlxColor.BLACK);
		lblV2.scrollFactor.set();
		lblV2.cameras = [camUI];
		eventOverlayGroup.add(lblV2);

		var applyValueChange = function(nIdx:Int, str:String):Void
		{
			if (nIdx == 1) eventPresetVal1 = str;
			else if (nIdx == 2) eventPresetVal2 = str;
			if (_updatingEventUI || selectedEventNote == null || selectedEventNote.events.length == 0)
				return;
			var subIdx = Std.int(FlxMath.bound(curEventSelected, 0, selectedEventNote.events.length - 1));
			selectedEventNote.events[subIdx][nIdx] = str;
			_forceRenderDirty = true;
		};

		evValue1Input = new PsychUIInputText(bx + 24, by + 178, 260, '', 10);
		evValue1Input.onChange = function(_, cur:String) applyValueChange(1, cur);
		evValue1Input.scrollFactor.set();
		evValue1Input.cameras = [camUI];
		eventOverlayGroup.add(evValue1Input);

		evValue2Input = new PsychUIInputText(bx + 312, by + 178, 260, '', 10);
		evValue2Input.onChange = function(_, cur:String) applyValueChange(2, cur);
		evValue2Input.scrollFactor.set();
		evValue2Input.cameras = [camUI];
		eventOverlayGroup.add(evValue2Input);

		evDescText = new FlxText(bx + 24, by + 224, boxW - 48, "", 13);
		evDescText.setFormat(Paths.font("vcr.ttf"), 13, 0xFFE6EAF2, LEFT, OUTLINE, FlxColor.BLACK);
		evDescText.scrollFactor.set();
		evDescText.cameras = [camUI];
		eventOverlayGroup.add(evDescText);

		var btnApply = new PsychUIButton(bx + 24, by + boxH - 54, "PLACE / APPLY", function() {
			var evName:String = (evDropDown != null && evDropDown.selectedIndex >= 0 && evDropDown.selectedIndex < eventsList.length)
				? eventsList[evDropDown.selectedIndex][0]
				: (evDropDown != null ? evDropDown.text : eventPresetName);
			var v1:String = (evValue1Input != null) ? evValue1Input.text : '';
			var v2:String = (evValue2Input != null) ? evValue2Input.text : '';
			eventPresetName = evName;
			eventPresetVal1 = v1;
			eventPresetVal2 = v2;
			if (selectedEventNote == null)
			{
				selectedEventNote = addOrMergeRecorderEvent(pendingEventTimeMs, evName, v1, v2);
				curEventSelected = selectedEventNote.events.length - 1;
				showToast("Event placed: " + (evName != "" ? evName : "Event"), ACCENT_GAME);
			}
			else
			{
				if (selectedEventNote.events.length == 0)
					selectedEventNote.events.push([evName, v1, v2]);
				else
				{
					var idx = Std.int(FlxMath.bound(curEventSelected, 0, selectedEventNote.events.length - 1));
					selectedEventNote.events[idx][0] = evName;
					selectedEventNote.events[idx][1] = v1;
					selectedEventNote.events[idx][2] = v2;
				}
				showToast("Event updated: " + (evName != "" ? evName : "Event"), ACCENT_GAME);
			}
			cachedMaxSongTime = -1.0;
			closeOverlayFromButton(true);
		}, 156, 36);
		btnApply.normalStyle.bgColor = ACCENT_GAME;
		btnApply.normalStyle.textColor = FlxColor.WHITE;
		btnApply.scrollFactor.set();
		btnApply.cameras = [camUI];
		eventOverlayGroup.add(btnApply);

		var btnDelete = new PsychUIButton(bx + 222, by + boxH - 54, "DELETE EVENT", function() {
			if (selectedEventNote != null)
			{
				deleteSelectedEvent();
				showToast("Event deleted", ACCENT_DANGER);
			}
			closeOverlayFromButton(false);
		}, 156, 36);
		btnDelete.normalStyle.bgColor = ACCENT_DANGER;
		btnDelete.normalStyle.textColor = FlxColor.WHITE;
		btnDelete.scrollFactor.set();
		btnDelete.cameras = [camUI];
		eventOverlayGroup.add(btnDelete);

		var btnClose = new PsychUIButton(bx + 446, by + boxH - 54, "CLOSE", function() {
			closeOverlayFromButton(false);
		}, 130, 36);
		btnClose.normalStyle.bgColor = 0xFF373C48;
		btnClose.normalStyle.textColor = FlxColor.WHITE;
		btnClose.scrollFactor.set();
		btnClose.cameras = [camUI];
		eventOverlayGroup.add(btnClose);

		evDropDown = new PsychUIDropDownMenu(bx + 24, by + 92, evNames, function(id:Int, name:String) {
			eventPresetName = name;
			if (evDescText != null)
				evDescText.text = getEventDescription(name, id);
			if (_updatingEventUI) return;
			if (selectedEventNote != null && selectedEventNote.events.length > 0)
			{
				var subIdx = Std.int(FlxMath.bound(curEventSelected, 0, selectedEventNote.events.length - 1));
				selectedEventNote.events[subIdx][0] = name;
				_forceRenderDirty = true;
			}
		}, 240);
		evDropDown.maxVisibleItems = 8;
		evDropDown.scrollFactor.set();
		evDropDown.cameras = [camUI];
		eventOverlayGroup.add(evDropDown);

		eventOverlayGroup.visible = false;
		eventOverlayGroup.active = false;
	}

	private function getEventDescription(evName:String, ?hintIdx:Int = -1):String
	{
		if (hintIdx >= 0 && hintIdx < eventsList.length && eventsList[hintIdx][0] == evName)
			return eventsList[hintIdx][1];
		for (pair in eventsList)
			if (pair[0] == evName)
				return pair[1];
		return 'No description available.';
	}

	private function ensureEventNameInList(evName:String)
	{
		if (evName == null) return;
		for (pair in eventsList)
			if (pair[0] == evName) return;
		eventsList.push([evName, 'Custom Event']);
		if (evDropDown != null)
			evDropDown.list = [for (pair in eventsList) pair[0]];
	}

	private function openEventEditorOverlay(?ev:RecorderEvent)
	{
		if (eventOverlayGroup == null) return;
		setPlayingState(false);

		var msPerStep:Float = getMsPerStep();
		var stepSize = msPerStep / snapStep;

		if (ev != null)
		{
			selectedEventNote = ev;
			curEventSelected = Std.int(FlxMath.bound(curEventSelected, 0, Math.max(0, ev.events.length - 1)));
			pendingEventTimeMs = ev.timeMs;
		}
		else if (selectedEventNote != null && recorderEvents.contains(selectedEventNote))
		{
			curEventSelected = Std.int(FlxMath.bound(curEventSelected, 0, Math.max(0, selectedEventNote.events.length - 1)));
			pendingEventTimeMs = selectedEventNote.timeMs;
		}
		else
		{
			var snapped = Math.max(0.0, Math.floor(((scrollY - offsetMs) + stepSize * 0.5) / stepSize) * stepSize);
			var existing:RecorderEvent = null;
			for (candidate in recorderEvents)
			{
				if (Math.abs(candidate.timeMs - snapped) <= stepSize * 0.45)
				{
					existing = candidate;
					break;
				}
			}
			selectedEventNote = existing;
			curEventSelected = 0;
			pendingEventTimeMs = (existing != null) ? existing.timeMs : snapped;
		}

		overlayMode = EVENT_EDIT;
		if (overlayGroup != null) overlayGroup.visible = overlayGroup.active = false;
		eventOverlayGroup.visible = eventOverlayGroup.active = true;
		backend.ui.PsychUIInputText.focusOn = null;
		updateEventOverlayUI();
	}

	private function updateEventOverlayUI()
	{
		if (eventOverlayGroup == null) return;
		_updatingEventUI = true;

		var msPerStep:Float = getMsPerStep();
		var tMs:Float = (selectedEventNote != null) ? selectedEventNote.timeMs : pendingEventTimeMs;
		var stepNum:Float = FlxMath.roundDecimal(tMs / Math.max(1.0, msPerStep), 2);
		if (evTimeText != null)
		{
			evTimeText.text = (selectedEventNote != null)
				? 'Time: ${Math.round(tMs)} ms (Step $stepNum)'
				: 'New Event at Playhead: ${Math.round(tMs)} ms (Step $stepNum)';
		}

		if (selectedEventNote != null && selectedEventNote.events.length > 0)
		{
			curEventSelected = Std.int(FlxMath.bound(curEventSelected, 0, selectedEventNote.events.length - 1));
			var sub = selectedEventNote.events[curEventSelected];
			ensureEventNameInList(sub[0]);
			if (evDropDown != null) evDropDown.selectedLabel = sub[0];
			if (evValue1Input != null) evValue1Input.text = sub[1];
			if (evValue2Input != null) evValue2Input.text = sub[2];
			if (evDescText != null) evDescText.text = getEventDescription(sub[0]);
			if (evSelectedText != null)
			{
				evSelectedText.visible = true;
				evSelectedText.text = 'Selected Event: ${curEventSelected + 1} / ${selectedEventNote.events.length}';
			}
			eventPresetName = sub[0];
			eventPresetVal1 = sub[1];
			eventPresetVal2 = sub[2];
		}
		else
		{
			ensureEventNameInList(eventPresetName);
			if (evDropDown != null) evDropDown.selectedLabel = eventPresetName;
			if (evValue1Input != null) evValue1Input.text = eventPresetVal1;
			if (evValue2Input != null) evValue2Input.text = eventPresetVal2;
			if (evDescText != null) evDescText.text = getEventDescription(eventPresetName);
			if (evSelectedText != null)
			{
				evSelectedText.visible = true;
				evSelectedText.text = 'New Event (Click + or PLACE)';
			}
		}

		if (evDropDown != null) evDropDown.showDropDown(false);
		_updatingEventUI = false;
	}

	private function findEventAtMouse(mx:Float, my:Float, yCenter:Float):RecorderEvent
	{
		if (mx < gridXOffset - LANE_WIDTH || mx >= gridXOffset) return null;
		var zoomY = zoom * 0.5;
		for (ev in recorderEvents)
		{
			var ey:Float = yCenter - ((ev.timeMs + offsetMs - scrollY) * zoomY);
			if (Math.abs(my - ey) <= (LANE_WIDTH * 0.5) + 6)
				return ev;
		}
		return null;
	}

	private function clickOrDragEventAtMouse(my:Float, yCenter:Float, mx:Float)
	{
		selectedNotes = [];
		var hitEv:RecorderEvent = findEventAtMouse(mx, my, yCenter);
		if (hitEv != null)
		{
			selectedEventNote = hitEv;
			curEventSelected = 0;
			isDraggingEvent = true;
			didDragEvent = false;
			dragStartEventY = my;
			dragEventOrigTime = hitEv.timeMs;
			_forceRenderDirty = true;
			return;
		}

		var msPerStep:Float = getMsPerStep();
		var zoomY = zoom * 0.5;
		var stepSize = msPerStep / snapStep;
		var timeAtY:Float = ((yCenter - my) / zoomY) + scrollY;
		var snappedTime = Math.max(0.0, Math.floor(((timeAtY - offsetMs) + stepSize * 0.5) / stepSize) * stepSize);

		var evName:String = (eventPresetName != null) ? eventPresetName : '';
		var ev = addOrMergeRecorderEvent(snappedTime, evName, eventPresetVal1, eventPresetVal2);
		selectedEventNote = ev;
		curEventSelected = ev.events.length - 1;
		cachedMaxSongTime = -1.0;
		_forceRenderDirty = true;
		playUISound('noteLay', 0.6);

		if (evName == '')
			openEventEditorOverlay(ev);
		else
			showToast('Placed Event: $evName (Tap icon to edit)');
	}

	private function removeEventAtMouse(mx:Float, my:Float, yCenter:Float)
	{
		var hitEv = findEventAtMouse(mx, my, yCenter);
		if (hitEv != null)
		{
			playUISound('noteErase', 0.6);
			recorderEvents.remove(hitEv);
			if (selectedEventNote == hitEv) selectedEventNote = null;
			cachedMaxSongTime = -1.0;
			_forceRenderDirty = true;
			_forceCharEventSync = true;
		}
	}

	private function deleteSelectedEvent()
	{
		if (selectedEventNote == null) return;
		recorderEvents.remove(selectedEventNote);
		selectedEventNote = null;
		curEventSelected = 0;
		cachedMaxSongTime = -1.0;
		_forceRenderDirty = true;
		_forceCharEventSync = true;
	}

	#if mobile
	private static inline var MOBILE_TOPBAR_BOTTOM:Float = 54.0;

	private function rebuildMobileHitboxColumns()
	{
		if (mobileHitboxGroup == null) return;
		for (m in mobileHitboxGroup.members) if (m != null) m.destroy();
		mobileHitboxGroup.clear();
		mobileHitboxFills = [];
		mobileHitboxBorders = [];
		mobileHitboxLabels = [];

		var topY = Std.int(MOBILE_TOPBAR_BOTTOM);
		var zoneH = Std.int(Math.max(120, FlxG.height - topY));
		var baseAlpha:Float = ClientPrefs.data.hitboxAlpha;
		var idleFill = Math.max(0.16, baseAlpha * 0.45);
		var idleBorder = Math.max(0.32, baseAlpha * 0.6);

		for (i in 0...keyCount)
		{
			var lx = FlxG.width * i / keyCount;
			var lw = Math.ceil(FlxG.width / keyCount);
			var laneCol:FlxColor = backend.ManiaUtil.getLaneAccentColor(curMania, i);
			var laneLbl:String = backend.ManiaUtil.getLaneLabel(curMania, i);

			var bmp = new BitmapData(lw, zoneH, true, 0x00000000);
			var shape = new Shape();
			var mat = new Matrix();
			mat.createGradientBox(lw, zoneH, Math.PI / 2, 0, 0);
			var rgb:Int = laneCol & 0x00FFFFFF;
			shape.graphics.beginGradientFill(GradientType.LINEAR, [rgb, rgb, rgb], [0.04, 0.22, 0.78], [0, 140, 255], mat);
			shape.graphics.drawRect(0, 0, lw, zoneH);
			shape.graphics.endFill();
			shape.graphics.lineStyle(1, rgb, 0.22);
			shape.graphics.drawRect(1, 1, lw - 2, zoneH - 2);
			bmp.draw(shape);

			var fillSpr = new FlxSprite(lx, topY, bmp);
			fillSpr.scrollFactor.set();
			fillSpr.alpha = idleFill;
			mobileHitboxGroup.add(fillSpr);
			mobileHitboxFills.push(fillSpr);

			var borderSpr = new FlxSprite(lx, topY).makeGraphic(lw, 2, laneCol);
			borderSpr.scrollFactor.set();
			borderSpr.alpha = idleBorder;
			mobileHitboxGroup.add(borderSpr);
			mobileHitboxBorders.push(borderSpr);

			var lbl = new FlxText(lx, FlxG.height - 38, lw, laneLbl, 18);
			lbl.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			lbl.scrollFactor.set();
			lbl.alpha = 0.55;
			mobileHitboxGroup.add(lbl);
			mobileHitboxLabels.push(lbl);
		}
	}

	private function createMobileRecorderControls()
	{
		// native Full-Width 1..9-Column gameplay hitbox (y: 54..FlxG.height, edge-to-edge)
		mobileHitboxGroup = new FlxSpriteGroup();
		mobileHitboxGroup.scrollFactor.set();
		mobileHitboxGroup.cameras = [camUI];
		rebuildMobileHitboxColumns();
		mobileHitboxGroup.visible = false;
		add(mobileHitboxGroup);

		// single compact glass capsule bar
		mobileTopBarGroup = new FlxSpriteGroup();
		mobileTopBarGroup.scrollFactor.set();
		mobileTopBarGroup.cameras = [camUI];

		var segWidths:Array<Int> = [56, 56, 56, 40, 68, 50, 50, 74]; // panel, play, side, keys, tool, undo,
		var barW:Int = 8 + (segWidths.length - 1) * 4;
		for (sw in segWidths) barW += sw;
		var barH = 38;
		var barX:Float = FlxG.width - barW - 64;
		var barY:Float = 8;

		mobileTopBarBg = new FlxSprite(barX, barY).loadGraphic(makeMiuixRoundedBmp(barW, barH, 0xE6191C24, 18, 0x44FFFFFF, 1));
		mobileTopBarBg.scrollFactor.set();
		mobileTopBarGroup.add(mobileTopBarBg);

		var curX:Float = barX + 4;
		for (i in 0...segWidths.length)
		{
			var sw:Int = segWidths[i];
			var bg = new FlxSprite(curX, barY + 4).loadGraphic(makeMiuixRoundedBmp(sw, barH - 8, 0xFFFFFFFF, 14));
			bg.color = 0xFF2B303D;
			bg.scrollFactor.set();
			mobileTopBarGroup.add(bg);
			mobileSegBgs.push(bg);

			var txt = new FlxText(curX, barY + 11, sw, "", 11);
			txt.setFormat(Paths.resolveUiFontForText(null), 11, FlxColor.WHITE, CENTER);
			txt.bold = true;
			txt.scrollFactor.set();
			mobileTopBarGroup.add(txt);
			mobileSegTxts.push(txt);

			curX += sw + 4;
		}
		add(mobileTopBarGroup);
		syncMobileTopBar();
	}

	private function toggleMobilePanel()
	{
		mobilePanelCollapsed = !mobilePanelCollapsed;
		if (leftPanelGroup != null)
			leftPanelGroup.visible = leftPanelGroup.active = !mobilePanelCollapsed;
		if (mobilePanelCollapsed)
		{
			var targetX = Math.max(LANE_WIDTH + 16, (FlxG.width - SCROLLBAR_WIDTH - totalLanes * LANE_WIDTH) * 0.35);
			gridXOffset = FlxMath.bound(targetX, LANE_WIDTH + 16, FlxG.width - SCROLLBAR_WIDTH - totalLanes * LANE_WIDTH - 12);
		}
		else
		{
			gridXOffset = Math.max(PANEL_WIDTH + LANE_WIDTH + 16, 360);
		}
		_forceRenderDirty = true;
		updateStrumPositions();
		syncMobileTopBar();
	}

	private function releaseMobileRecNotes()
	{
		for (i in 0...9)
		{
			mobileRecPrevHeld[i] = false;
			mobileRecHeld[i] = false;
		}
		var laneOffset:Int = (activeSide == 1) ? keyCount : 0;
		for (i in 0...keyCount)
		{
			var lane:Int = laneOffset + i;
			if (keysHeld.exists(lane))
			{
				var heldNote = keysHeld.get(lane);
				if (heldNote.sustainMs < 90) heldNote.sustainMs = 0;
				keysHeld.remove(lane);
			}
			var s = strumLineNotes.members[lane];
			if (s != null) s.playAnim('static', true);
		}
	}

	private function setMobileHitboxActive(active:Bool, showFeedback:Bool = false)
	{
		if (hitboxActive == active) return;
		hitboxActive = active;
		if (!active)
			releaseMobileRecNotes();
		else
		{
			_isTouchScrolling = false;
			isDraggingGrid = false;
			isDraggingScrollbar = false;
			isDraggingNote = false;
			isDraggingEvent = false;
			isDraggingStage = false;
			draggedChar = null;
			lastNotePlaced = null;
		}
		if (mobileHitboxGroup != null)
			mobileHitboxGroup.visible = active;
		syncMobileTopBar();
		if (showFeedback)
			showToast(active ? 'HITBOX ON — Side: ${activeSide == 1 ? "BF" : "OPP"}' : 'HITBOX OFF — Edit Mode', active ? 0xFF6366F1 : 0xFF00FFCC);
	}

	private function syncMobileTopBar()
	{
		if (mobileSegBgs.length < 8 || mobileSegTxts.length < 8) return;
		if (_lastMobPanelHidden != mobilePanelCollapsed)
		{
			_lastMobPanelHidden = mobilePanelCollapsed;
			mobileSegBgs[0].color = mobilePanelCollapsed ? 0xFF0EA5E9 : 0xFF2D3342;
			mobileSegTxts[0].text = mobilePanelCollapsed ? 'PANEL+' : 'PANEL';
		}
		if (_lastMobPlaying != isPlaying)
		{
			_lastMobPlaying = isPlaying;
			mobileSegBgs[1].color = isPlaying ? 0xFF277AF7 : 0xFF2D3342;
			mobileSegTxts[1].text = isPlaying ? 'PAUSE' : 'PLAY';
		}
		if (_lastMobSide != activeSide)
		{
			_lastMobSide = activeSide;
			mobileSegBgs[2].color = (activeSide == 1) ? 0xFF0284C7 : 0xFF7E22CE;
			mobileSegTxts[2].text = (activeSide == 1) ? 'SIDE:BF' : 'SIDE:OPP';
		}
		if (_lastMobKeys != keyCount)
		{
			_lastMobKeys = keyCount;
			mobileSegBgs[3].color = (keyCount == 4) ? 0xFF2D3342 : 0xFF0D9488;
			mobileSegTxts[3].text = '${keyCount}K';
		}
		if (_lastMobTool != mobileEditTool || _lastMobHitbox != hitboxActive)
		{
			_lastMobTool = mobileEditTool;
			var toolLbl:String = switch (mobileEditTool) { case 1: 'ERASE'; case 2: 'SCROLL'; default: 'DRAW'; };
			var toolCol:FlxColor = switch (mobileEditTool) { case 1: 0xFFDC2626; case 2: 0xFFD97706; default: 0xFF059669; };
			mobileSegBgs[4].color = hitboxActive ? 0xFF252834 : toolCol;
			mobileSegBgs[4].alpha = hitboxActive ? 0.45 : 1.0;
			mobileSegTxts[4].alpha = hitboxActive ? 0.45 : 1.0;
			mobileSegTxts[4].text = toolLbl;
		}
		mobileSegBgs[5].color = 0xFF2D3342;
		mobileSegTxts[5].text = 'UNDO';
		mobileSegBgs[6].color = 0xFF7C3AED;
		mobileSegTxts[6].text = 'SAVE';
		if (_lastMobHitbox != hitboxActive)
		{
			_lastMobHitbox = hitboxActive;
			mobileSegBgs[7].color = hitboxActive ? 0xFF6366F1 : 0xFF2D3342;
			mobileSegTxts[7].text = hitboxActive ? 'HITBOX:ON' : 'HITBOX';
		}
	}

	private function handleMobileTopBarTouch(mx:Float, my:Float):Bool
	{
		if (mobileTopBarBg == null || mx < mobileTopBarBg.x - 4 || mx > mobileTopBarBg.x + mobileTopBarBg.width + 4
			|| my < mobileTopBarBg.y - 6 || my > mobileTopBarBg.y + mobileTopBarBg.height + 6)
			return false;

		for (i in 0...mobileSegBgs.length)
		{
			var seg = mobileSegBgs[i];
			if (mx >= seg.x - 3 && mx <= seg.x + seg.width + 3)
			{
				playUISound('ClickDown', 0.45);
				switch (i)
				{
					case 0:
						toggleMobilePanel();
					case 1:
						togglePlay();
					case 2:
						releaseMobileRecNotes();
						activeSide = 1 - activeSide;
						showToast('Recording Side: ${activeSide == 1 ? "BOYFRIEND" : "OPPONENT"}', activeSide == 1 ? 0xFF38BDF8 : 0xFFC084FC);
					case 3:
						releaseMobileRecNotes();
						cycleManiaMode();
					case 4:
						if (hitboxActive)
							setMobileHitboxActive(false, false);
						else
							mobileEditTool = (mobileEditTool + 1) % 3;
						var tName:String = switch (mobileEditTool) { case 1: 'ERASE (Tap/Swipe notes to delete)'; case 2: 'SCROLL (1-Finger timeline scrub)'; default: 'DRAW (Tap/Drag notes & sustains)'; };
						showToast('Tool: $tName');
					case 5:
						performRecorderUndo();
					case 6:
						saveChartDialog();
					case 7:
						setMobileHitboxActive(!hitboxActive, true);
				}
				syncMobileTopBar();
				return true;
			}
		}
		return true;
	}

	private function updateMobileTwoFingerGesture():Bool
	{
		#if FLX_TOUCH
		var pts:Array<FlxPoint> = [];
		for (t in FlxG.touches.list)
		{
			if (t != null && t.pressed)
			{
				var sp = t.getScreenPosition(camUI);
				var minSwipeX:Float = mobilePanelCollapsed ? 10 : PANEL_WIDTH;
				if (sp.y >= MOBILE_TOPBAR_BOTTOM && sp.x >= minSwipeX && sp.x < FlxG.width - SCROLLBAR_WIDTH)
					pts.push(sp);
				else
					sp.put();
			}
		}
		if (pts.length >= 2)
		{
			var p0 = pts[0];
			var p1 = pts[1];
			var midY = (p0.y + p1.y) * 0.5;
			var dx:Float = p1.x - p0.x;
			var dy:Float = p1.y - p0.y;
			var dist = Math.sqrt(dx * dx + dy * dy);

			if (!_wasTwoFingerGesture)
			{
				_wasTwoFingerGesture = true;
				if (_lastTouchPlacedNote != null && (haxe.Timer.stamp() - _lastTouchPlacedStamp) < 0.14)
				{
					notes.remove(_lastTouchPlacedNote);
					selectedNotes.remove(_lastTouchPlacedNote);
					_lastTouchPlacedNote = null;
					invalidateNoteCache();
				}
				_twoFingerLastMidY = midY;
				_twoFingerLastDist = dist;
				_isTouchScrolling = false;
				isDraggingGrid = false;
				isDraggingScrollbar = false;
				isDraggingNote = false;
				isDraggingEvent = false;
				isDraggingStage = false;
				draggedChar = null;
				lastNotePlaced = null;
			}
			else
			{
				var deltaY:Float = midY - _twoFingerLastMidY;
				if (Math.abs(deltaY) > 0.2)
				{
					var zoomY = Math.max(0.1, zoom * 0.5);
					scrollY = FlxMath.bound(scrollY + (deltaY / zoomY), 0, getMaxSongTime());
					if (!isPlaying && hasSongAudio && FlxG.sound.music != null)
						FlxG.sound.music.time = scrollY;
				}
				if (_twoFingerLastDist > 24 && dist > 24)
				{
					var ratio = dist / _twoFingerLastDist;
					if (Math.abs(ratio - 1.0) > 0.004)
					{
						zoom = FlxMath.roundDecimal(FlxMath.bound(zoom * ratio, 0.5, 5.0), 2);
						_forceRenderDirty = true;
					}
				}
				_twoFingerLastMidY = midY;
				_twoFingerLastDist = dist;
			}
			return true;
		}
		if (_wasTwoFingerGesture)
		{
			var anyPressed = false;
			for (t in FlxG.touches.list)
				if (t != null && t.pressed) { anyPressed = true; break; }
			if (!anyPressed)
				_wasTwoFingerGesture = false;
			else
				return true;
		}
		#end
		return false;
	}

	private function isPointOverMobileUI(mx:Float, my:Float):Bool
	{
		if (mobileTopBarBg != null && mx >= mobileTopBarBg.x - 4 && mx <= mobileTopBarBg.x + mobileTopBarBg.width + 4
			&& my >= mobileTopBarBg.y - 6 && my <= mobileTopBarBg.y + mobileTopBarBg.height + 6)
			return true;
		return hitboxActive && my >= MOBILE_TOPBAR_BOTTOM;
	}
	#end

	private function showToast(msg:String, ?color:FlxColor = 0xFF00FFCC)
	{
		if (statusToastText == null) return;
		statusToastText.text = msg;
		statusToastText.color = color;
		statusToastText.alpha = 1.0;
		statusToastTimer = 2.8;
	}

	private function playUISound(name:String, vol:Float = 0.7)
	{
		try
		{
			var snd = Paths.sound('chartingSounds/' + name);
			if (snd == null && name.startsWith('hitNote'))
				snd = Paths.sound('hitsound');
			else if (snd == null)
				snd = Paths.sound('scrollMenu');
			if (snd != null)
				FlxG.sound.play(snd, vol);
		}
		catch (e:Dynamic) {}
	}

	// audio loading & playback

	private function getActiveDifficultyName():String
	{
		var diffName:String = Difficulty.getString(PlayState.storyDifficulty, false);
		var dLower:String = (diffName != null) ? diffName.trim().toLowerCase() : '';
		if (Song.chartPath != null && Song.chartPath.length > 0)
		{
			var lowerPath = Song.chartPath.toLowerCase();
			if (lowerPath.endsWith('-nightmare.json')) return 'nightmare';
			if (lowerPath.endsWith('-erect.json')) return 'erect';
		}
		if ((dLower == '' || dLower == 'normal' || dLower == 'easy' || dLower == 'hard') && SONG != null && SONG.stage != null && SONG.stage.endsWith('Erect'))
			return 'erect';
		return (diffName != null && diffName.length > 0) ? diffName : 'normal';
	}

	private function loadAudio()
	{
		hasSongAudio = false;
		if (vocals != null) { vocals.stop(); vocals.destroy(); vocals = null; }
		if (opponentVocals != null) { opponentVocals.stop(); opponentVocals.destroy(); opponentVocals = null; }

		vocals = new FlxSound();
		opponentVocals = new FlxSound();
		vocals.autoDestroy = false;
		opponentVocals.autoDestroy = false;
		FlxG.sound.list.add(vocals);
		FlxG.sound.list.add(opponentVocals);

		var diffName:String = getActiveDifficultyName();
		var inferred = Song.inferContextFromChartPath(Song.chartPath);
		var slugHint:String = (Song.loadedSongName != null && Song.loadedSongName.length > 0) ? Song.loadedSongName : inferred.songSlug;
		var fallbackMod:String = (states.editors.ChartingState.audioFallbackMod != null && states.editors.ChartingState.audioFallbackMod.length > 0)
			? states.editors.ChartingState.audioFallbackMod
			: inferred.modDir;
		try
		{
			var instSound:Sound = Song.resolveEditorInst(SONG.song, slugHint, diffName, fallbackMod);
			if (instSound != null)
			{
				FlxG.sound.playMusic(instSound, 1, false);
				FlxG.sound.music.pause();
				FlxG.sound.music.time = scrollY;
				hasSongAudio = true;
			}
			else if (FlxG.sound.music != null)
			{
				FlxG.sound.music.pause();
			}
		}
		catch (e:Dynamic)
		{
			hasSongAudio = false;
		}

		if (SONG.needsVoices && hasSongAudio)
		{
			try
			{
				var plrPostfix:String = (bf != null && bf.vocalsFile != null && bf.vocalsFile.length > 0) ? bf.vocalsFile : 'Player';
				var plrSound:Sound = Song.resolveEditorVoices(SONG.song, plrPostfix, slugHint, diffName, false, fallbackMod);
				if (plrSound == null && plrPostfix != 'Player')
					plrSound = Song.resolveEditorVoices(SONG.song, 'Player', slugHint, diffName, false, fallbackMod);
				if (plrSound == null)
					plrSound = Song.resolveEditorVoices(SONG.song, null, slugHint, diffName, true, fallbackMod);
				if (plrSound != null)
				{
					vocals.loadEmbedded(plrSound);
					vocals.pause();
				}

				var oppPostfix:String = (dad != null && dad.vocalsFile != null && dad.vocalsFile.length > 0) ? dad.vocalsFile : 'Opponent';
				var oppSound:Sound = Song.resolveEditorVoices(SONG.song, oppPostfix, slugHint, diffName, false, fallbackMod);
				if (oppSound == null && oppPostfix != 'Opponent')
					oppSound = Song.resolveEditorVoices(SONG.song, 'Opponent', slugHint, diffName, false, fallbackMod);
				if (oppSound != null)
				{
					opponentVocals.loadEmbedded(oppSound);
					opponentVocals.pause();
				}
			}
			catch (e:Dynamic) {}
		}
	}

	private function loadExternalAudioDialog()
	{
		if (!fileDialog.completed) return;
		setPlayingState(false);

		var filter = [new FileFilter('OGG Audio (*.ogg)', '*.ogg')];
		fileDialog.open(null, 'Select Inst.ogg or Song Audio', filter, function()
		{
			try
			{
				var fullPath = fileDialog.path.replace('\\', '/');
				#if sys
				if (FileSystem.exists(fullPath))
				{
					var snd:Sound = Sound.fromFile(fullPath);
					if (snd != null)
					{
						FlxG.sound.playMusic(snd, 1, false);
						FlxG.sound.music.pause();
						FlxG.sound.music.time = scrollY;
						hasSongAudio = true;

						// auto-detect voices in same directory (like chart_recorder.py)
						var dir = fullPath.substr(0, fullPath.lastIndexOf('/'));
						var vCandidates = ['Voices.ogg', 'Voices-Player.ogg', 'Voices-player.ogg'];
						for (vc in vCandidates)
						{
							if (FileSystem.exists(dir + '/' + vc))
							{
								var vs = Sound.fromFile(dir + '/' + vc);
								if (vs != null) vocals.loadEmbedded(vs);
								break;
							}
						}
						var oppCandidates = ['Voices-Opponent.ogg', 'Voices-opponent.ogg'];
						for (oc in oppCandidates)
						{
							if (FileSystem.exists(dir + '/' + oc))
							{
								var os = Sound.fromFile(dir + '/' + oc);
								if (os != null) opponentVocals.loadEmbedded(os);
								break;
							}
						}
						showToast("Loaded audio: " + fullPath.substr(fullPath.lastIndexOf('/') + 1));
					}
				}
				#end
			}
			catch (e:Dynamic)
			{
				showToast("Failed to load audio file!", ACCENT_DANGER);
			}
		});
	}

	private function clearAudioLogic()
	{
		setPlayingState(false);
		hasSongAudio = false;
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		if (vocals != null) vocals.stop();
		if (opponentVocals != null) opponentVocals.stop();
		showToast("Audio cleared.", ACCENT_DANGER);
	}

	private function setPlayingState(play:Bool)
	{
		isPlaying = play;
		if (isPlaying)
		{
			for (n in notes)
				n.hitTriggered = (n.timeMs < scrollY - 15);

			if (hasSongAudio && FlxG.sound.music != null)
			{
				var safeTime = FlxMath.bound(scrollY, 0, Math.max(0, FlxG.sound.music.length - 10));
				FlxG.sound.music.time = safeTime;
				FlxG.sound.music.play(false, safeTime);

				if (vocals != null && vocals.length > safeTime)
				{
					vocals.time = safeTime;
					vocals.play(false, safeTime);
				}
				if (opponentVocals != null && opponentVocals.length > safeTime)
				{
					opponentVocals.time = safeTime;
					opponentVocals.play(false, safeTime);
				}
			}
		}
		else
		{
			if (FlxG.sound.music != null) FlxG.sound.music.pause();
			if (vocals != null) vocals.pause();
			if (opponentVocals != null) opponentVocals.pause();
			for (strum in strumLineNotes.members)
			{
				if (strum != null) strum.playAnim('static', true);
			}
		}
	}

	private function togglePlay()
	{
		setPlayingState(!isPlaying);
	}

	// CHART CONVERSION (SwagSong <-> ChartRecorder model)

	public function getMsPerStep(?atMs:Null<Float> = null):Float
	{
		var queryMs:Float = (atMs != null) ? atMs : scrollY;
		if (Conductor.bpmChangeMap != null && Conductor.bpmChangeMap.length > 0)
		{
			var ev = Conductor.getBPMFromSeconds(queryMs);
			if (ev != null && ev.stepCrochet > 0)
				return ev.stepCrochet;
		}
		var baseBpm:Float = (SONG != null && SONG.bpm > 0) ? SONG.bpm : 120.0;
		return (60.0 / baseBpm) * 1000.0 / 4.0;
	}

	function getSectionTimeBounds(targetSec:Int):{start:Float, end:Float, bpm:Float, changeBPM:Bool, sectionBeats:Float, altAnim:Bool}
	{
		var curBpm:Float = (SONG != null && SONG.bpm > 0) ? SONG.bpm : 120.0;
		var curT = 0.0;
		var maxMeta:Int = (SONG != null && SONG.notes != null) ? SONG.notes.length : 0;
		for (k in sectionMeta.keys()) if (k + 1 > maxMeta) maxMeta = k + 1;
		var limit = Std.int(Math.max(targetSec + 1, maxMeta));
		var outStart = 0.0;
		var outEnd = 0.0;
		var outBpm:Float = curBpm;
		var outChg = false;
		var outBeats = 4.0;
		var outAlt = false;

		for (i in 0...limit)
		{
			var meta = sectionMeta.get(i);
			var sBeats:Float = (meta != null && meta.sectionBeats > 0) ? meta.sectionBeats : 4.0;
			var sChg:Bool = (meta != null && meta.changeBPM && meta.bpm > 0);
			if (sChg) curBpm = meta.bpm;
			var secDur = (60.0 / curBpm) * 1000.0 * sBeats;
			if (i == targetSec)
			{
				outStart = curT;
				outEnd = curT + secDur;
				outBpm = curBpm;
				outChg = sChg;
				outBeats = sBeats;
				outAlt = (meta != null && meta.altAnim);
				break;
			}
			curT += secDur;
		}
		return {start: outStart, end: outEnd, bpm: outBpm, changeBPM: outChg, sectionBeats: outBeats, altAnim: outAlt};
	}

	public function getSectionIndexAtTime(timeMs:Float):Int
	{
		if (timeMs <= 0) return 0;
		if (!sectionMeta.iterator().hasNext())
		{
			var secMs = getMsPerStep(timeMs) * 16.0;
			return Std.int(Math.max(0, Math.floor(timeMs / secMs)));
		}
		var curBpm:Float = (SONG != null && SONG.bpm > 0) ? SONG.bpm : 120.0;
		var curT = 0.0;
		var idx = 0;
		while (idx < 2000)
		{
			var meta = sectionMeta.get(idx);
			var sBeats:Float = (meta != null && meta.sectionBeats > 0) ? meta.sectionBeats : 4.0;
			if (meta != null && meta.changeBPM && meta.bpm > 0) curBpm = meta.bpm;
			var secDur = (60.0 / curBpm) * 1000.0 * sBeats;
			if (timeMs < curT + secDur)
				return idx;
			curT += secDur;
			idx++;
		}
		return idx;
	}

	function pushRecorderUndo()
	{
		var snap = haxe.Json.stringify({
			notes: [for (n in notes) {t: n.timeMs, l: n.lane, s: n.sustainMs, k: n.noteType}],
			events: [for (ev in recorderEvents) {t: ev.timeMs, e: ev.events}]
		});
		recorderUndoStack.push(snap);
		if (recorderUndoStack.length > 40) recorderUndoStack.shift();
		recorderRedoStack = [];
		_recorderDirty = true;
	}

	function restoreRecorderSnapshot(raw:String)
	{
		try
		{
			var obj:Dynamic = haxe.Json.parse(raw);
			var newNotes:Array<RecorderNote> = [];
			var rawN:Array<Dynamic> = cast obj.notes;
			if (rawN != null)
			{
				for (r in rawN)
				{
					var l = Std.int(r.l);
					newNotes.push({
						timeMs: r.t,
						lane: l,
						sustainMs: r.s,
						noteType: r.k != null ? Std.string(r.k) : '',
						hitTriggered: false,
						origSubLane: l % keyCount,
						isPlayerSide: (l >= keyCount)
					});
				}
			}
			notes = newNotes;
			selectedNotes = [];
			var newEvents:Array<RecorderEvent> = [];
			var rawE:Array<Dynamic> = cast obj.events;
			if (rawE != null)
			{
				for (ev in rawE)
					newEvents.push({timeMs: ev.t, events: ev.e});
			}
			recorderEvents = newEvents;
			selectedEventNote = null;
			invalidateNoteCache();
		}
		catch (_:Dynamic) {}
	}

	function performRecorderUndo()
	{
		if (recorderUndoStack.length == 0) { showToast('Nothing to undo'); return; }
		recorderRedoStack.push(haxe.Json.stringify({
			notes: [for (n in notes) {t: n.timeMs, l: n.lane, s: n.sustainMs, k: n.noteType}],
			events: [for (ev in recorderEvents) {t: ev.timeMs, e: ev.events}]
		}));
		restoreRecorderSnapshot(recorderUndoStack.pop());
		showToast('Undo');
	}

	function performRecorderRedo()
	{
		if (recorderRedoStack.length == 0) { showToast('Nothing to redo'); return; }
		recorderUndoStack.push(haxe.Json.stringify({
			notes: [for (n in notes) {t: n.timeMs, l: n.lane, s: n.sustainMs, k: n.noteType}],
			events: [for (ev in recorderEvents) {t: ev.timeMs, e: ev.events}]
		}));
		restoreRecorderSnapshot(recorderRedoStack.pop());
		showToast('Redo');
	}

	function saveRecorderRollingBackup()
	{
		if (SONG == null) return;
		syncToSwagSong();
		var jsonToSave:Dynamic = {song: Reflect.copy(SONG)};
		var slug:String = (Song.loadedSongName != null && Song.loadedSongName.length > 0)
			? Song.loadedSongName
			: Paths.formatToSongPath(SONG.song);
		backend.EditorAutosave.saveSnapshot('recorder', slug, 'json', PsychJsonPrinter.print(jsonToSave, ['eventLengths', 'sectionNotes', 'events']));
	}

	private function invalidateNoteCache()
	{
		mustHitCache.clear();
		cachedMaxSongTime = -1.0;
		notesNeedSort = true;
		_forceCharEventSync = true;
	}

	private function ensureNotesSorted()
	{
		if (!notesNeedSort) return;
		notes.sort(function(a, b) return FlxSort.byValues(FlxSort.ASCENDING, a.timeMs, b.timeMs));
		var maxSus = 0.0;
		for (n in notes)
		{
			if (n.sustainMs > maxSus)
				maxSus = n.sustainMs;
		}
		maxNoteSustainMs = maxSus;
		notesNeedSort = false;
	}

	private function findFirstNoteIndex(minTime:Float):Int
	{
		ensureNotesSorted();
		var low = 0;
		var high:Int = notes.length - 1;
		var result:Int = notes.length;
		while (low <= high)
		{
			var mid:Int = (low + high) >> 1;
			if (notes[mid].timeMs >= minTime)
			{
				result = mid;
				high = mid - 1;
			}
			else
			{
				low = mid + 1;
			}
		}
		return result;
	}

	public function getSectionMustHit(secIdx:Int):Bool
	{
		if (sectionMustHit.exists(secIdx))
			return sectionMustHit.get(secIdx);
		if (mustHitCache.exists(secIdx))
			return mustHitCache.get(secIdx);

		var bounds = getSectionTimeBounds(secIdx);
		var secStart = bounds.start;
		var secEnd = bounds.end;
		var nBf = 0;
		var nOp = 0;
		var startIdx:Int = findFirstNoteIndex(secStart);
		for (idx in startIdx...notes.length)
		{
			var n = notes[idx];
			if (n.timeMs >= secEnd) break;
			if (n.lane >= keyCount) nBf++;
			else nOp++;
		}
		var val = (nBf >= nOp);
		mustHitCache.set(secIdx, val);
		return val;
	}

	private function importFromSwagSong(song:SwagSong)
	{
		notes = [];
		selectedNotes = [];
		recorderEvents = [];
		selectedEventNote = null;
		curEventSelected = 0;
		sectionMustHit.clear();
		gfSections.clear();
		sectionMeta.clear();
		maxNoteSustainMs = 0.0;
		invalidateNoteCache();

		if (song == null || song.notes == null) return;

		// normalize chart to Psych v1 lane layout
		// and rawLane keyCount..2*keyCount-1 is always opponent, independent of mustHitSection
		var fmt:String = Reflect.hasField(song, 'format') && song.format != null ? Std.string(song.format) : '';
		if (!fmt.startsWith('psych_v1'))
		{
			Song.convert(song);
			song.format = 'psych_v1';
		}
		syncManiaMetricsFromSong(true);

		// import Psych v1 events
		if (song.events != null)
		{
			for (evData in song.events)
			{
				if (evData == null || evData.length < 2) continue;
				var evTime = Math.max(0.0, Std.parseFloat(Std.string(evData[0])) - offsetMs);
				if (Math.isNaN(evTime)) evTime = 0.0;
				var subEventsRaw:Array<Dynamic> = cast evData[1];
				var parsedSubs:Array<Array<String>> = [];
				if (subEventsRaw != null)
				{
					for (sub in subEventsRaw)
					{
						if (sub == null) continue;
						parsedSubs.push([
							sub.length > 0 && sub[0] != null ? Std.string(sub[0]) : '',
							sub.length > 1 && sub[1] != null ? Std.string(sub[1]) : '',
							sub.length > 2 && sub[2] != null ? Std.string(sub[2]) : ''
						]);
					}
				}
				if (parsedSubs.length > 0)
					recorderEvents.push({timeMs: evTime, events: parsedSubs});
			}
		}

		var secIdx = 0;
		for (section in song.notes)
		{
			if (section == null) continue;
			var mustHit = (section.mustHitSection != false);
			sectionMustHit.set(secIdx, mustHit);
			gfSections.set(secIdx, section.gfSection == true);
			var sBeats:Float = (Reflect.hasField(section, 'sectionBeats') && section.sectionBeats > 0) ? section.sectionBeats : 4.0;
			var sBpm:Float = (Reflect.hasField(section, 'bpm') && section.bpm > 0) ? section.bpm : SONG.bpm;
			sectionMeta.set(secIdx, {
				bpm: sBpm,
				changeBPM: (section.changeBPM == true),
				sectionBeats: sBeats,
				altAnim: (section.altAnim == true)
			});

			if (section.sectionNotes != null)
			{
				for (nData in section.sectionNotes)
				{
					if (nData != null && nData.length >= 2)
					{
						var t:Float = nData[0];
						var rawLane = Std.int(nData[1]);
						var length:Float = (nData.length > 2 && nData[2] != null) ? nData[2] : 0.0;
						var nType:String = (nData.length > 3 && nData[3] != null) ? Std.string(nData[3]) : "";

						if (rawLane < 0)
						{
							var evName:String = nData.length > 2 && nData[2] != null ? Std.string(nData[2]) : '';
							var v1:String = nData.length > 3 && nData[3] != null ? Std.string(nData[3]) : '';
							var v2:String = nData.length > 4 && nData[4] != null ? Std.string(nData[4]) : '';
							addOrMergeRecorderEvent(Math.max(0.0, t - offsetMs), evName, v1, v2);
							continue;
						}

						// in Psych v1 format (PlayState.hx: gottaHitNote = songNotes[1] < keyCount)
						var finalLane:Int = rawLane;
						if (rawLane < keyCount) finalLane = rawLane + keyCount;
						else if (rawLane < totalLanes) finalLane = rawLane - keyCount;

						if (finalLane >= 0 && finalLane < totalLanes)
						{
							var sus = Math.max(0, length);
							if (sus > maxNoteSustainMs) maxNoteSustainMs = sus;
							notes.push({
								timeMs: Math.max(0.0, t - offsetMs),
								lane: finalLane,
								sustainMs: sus,
								noteType: nType,
								hitTriggered: false,
								origSubLane: finalLane % keyCount,
								isPlayerSide: (finalLane >= keyCount)
							});
						}
					}
				}
			}
			secIdx++;
		}
		sortRecorderEvents();
		notesNeedSort = true;
		ensureNotesSorted();
		precacheEventCharacters();
		_forceCharEventSync = true;
		syncCharactersAtTime(scrollY, true);
		_forceCharEventSync = false;
	}

	private function sortRecorderEvents()
	{
		recorderEvents.sort(function(a, b) return FlxSort.byValues(FlxSort.ASCENDING, a.timeMs, b.timeMs));
		_forceCharEventSync = true;
	}

	private function addOrMergeRecorderEvent(timeMs:Float, evName:String, v1:String, v2:String):RecorderEvent
	{
		for (ev in recorderEvents)
		{
			if (Math.abs(ev.timeMs - timeMs) < 1.0)
			{
				ev.events.push([evName, v1, v2]);
				return ev;
			}
		}
		var newEv:RecorderEvent = {
			timeMs: Math.max(0.0, timeMs),
			events: [[evName, v1, v2]]
		};
		recorderEvents.push(newEv);
		sortRecorderEvents();
		cachedMaxSongTime = -1.0;
		return newEv;
	}

	private function syncToSwagSong()
	{
		notesNeedSort = true;
		ensureNotesSorted();
		sortRecorderEvents();

		var maxTime:Float = 0;
		for (n in notes)
		{
			if (n.timeMs + n.sustainMs > maxTime)
				maxTime = n.timeMs + n.sustainMs;
		}
		for (ev in recorderEvents)
		{
			if (ev.timeMs > maxTime)
				maxTime = ev.timeMs;
		}
		var numSections = Std.int(Math.max(1, getSectionIndexAtTime(maxTime + 100) + 1));
		if (SONG.notes != null && SONG.notes.length > numSections)
			numSections = SONG.notes.length;

		var rebuiltSections:Array<SwagSection> = [];
		var lastMustHit = true;
		var curBpm:Float = (SONG != null && SONG.bpm > 0) ? SONG.bpm : 120.0;
		var secCursor = 0.0;

		for (i in 0...numSections)
		{
			var meta = sectionMeta.get(i);
			var sBeats:Float = (meta != null && meta.sectionBeats > 0) ? meta.sectionBeats : 4.0;
			var sChg:Bool = (meta != null && meta.changeBPM && meta.bpm > 0);
			if (sChg) curBpm = meta.bpm;
			var secDur = (60.0 / curBpm) * 1000.0 * sBeats;
			var secStart:Float = secCursor;
			var secEnd:Float = secCursor + secDur;
			secCursor = secEnd;
			var secNotes:Array<Array<Dynamic>> = [];

			var mustHit:Bool = lastMustHit;
			if (sectionMustHit.exists(i))
				mustHit = sectionMustHit.get(i);
			else
			{
				var nBf = 0;
				var nOp = 0;
				var sIdx:Int = findFirstNoteIndex(secStart - 0.1);
				for (idx in sIdx...notes.length)
				{
					var n = notes[idx];
					if (n.timeMs >= secEnd - 0.1) break;
					if (n.lane >= keyCount) nBf++;
					else nOp++;
				}
				if (nBf > 0 || nOp > 0) mustHit = (nBf >= nOp);
			}
			lastMustHit = mustHit;

			var startNoteIdx:Int = findFirstNoteIndex(secStart - 0.1);
			for (idx in startNoteIdx...notes.length)
			{
				var n = notes[idx];
				if (n.timeMs >= secEnd - 0.1) break;

				// Psych v1 format: 0..keyCount-1 is always boyfriend, keyCount..2*keyCount-1 is always opponent
				var exportLane:Int = (n.lane < keyCount) ? (n.lane + keyCount) : (n.lane - keyCount);

				var exportTime = Math.round((n.timeMs + offsetMs) * 100) / 100;
				var sustain = Math.round(n.sustainMs * 100) / 100;

				var noteArr:Array<Dynamic> = [exportTime, exportLane, sustain];
				if (n.noteType != null && n.noteType.length > 0)
					noteArr.push(n.noteType);
				secNotes.push(noteArr);
			}

			rebuiltSections.push({
				sectionNotes: secNotes,
				sectionBeats: sBeats,
				mustHitSection: mustHit,
				gfSection: gfSections.exists(i) ? gfSections.get(i) : false,
				bpm: (meta != null && meta.bpm > 0) ? meta.bpm : SONG.bpm,
				changeBPM: sChg,
				altAnim: (meta != null && meta.altAnim)
			});
		}

		var rebuiltEvents:Array<Dynamic> = [];
		for (ev in recorderEvents)
		{
			if (ev == null || ev.events == null || ev.events.length == 0) continue;
			var exportTime = Math.round((ev.timeMs + offsetMs) * 100) / 100;
			var subArr:Array<Array<String>> = [];
			for (sub in ev.events)
			{
				if (sub == null) continue;
				subArr.push([
					sub.length > 0 && sub[0] != null ? sub[0] : '',
					sub.length > 1 && sub[1] != null ? sub[1] : '',
					sub.length > 2 && sub[2] != null ? sub[2] : ''
				]);
			}
			if (subArr.length > 0)
				rebuiltEvents.push([exportTime, subArr]);
		}

		SONG.notes = rebuiltSections;
		SONG.events = rebuiltEvents;
		SONG.format = 'psych_v1';
		SONG.offset = offsetMs;
		PlayState.SONG = SONG;
	}

	// update loop

	override public function update(elapsed:Float)
	{
		if (fileDialog != null && !fileDialog.completed)
		{
			super.update(elapsed);
			return;
		}

		if (statusToastTimer > 0)
		{
			statusToastTimer -= elapsed;
			if (statusToastTimer <= 0 && statusToastText != null)
				statusToastText.alpha = 0;
		}

		if (_recorderDirty)
		{
			_recorderAutoSaveTimer += elapsed;
			if (_recorderAutoSaveTimer >= 60.0)
			{
				_recorderAutoSaveTimer = 0.0;
				saveRecorderRollingBackup();
			}
		}

		// advance playback time (works both with song audio AND without audio)
		if (isPlaying)
		{
			if (hasSongAudio && FlxG.sound.music != null)
			{
				if (FlxG.sound.music.playing)
				{
					scrollY = FlxG.sound.music.time;
					if (vocals != null && vocals.playing && Math.abs(vocals.time - scrollY) > 35)
						vocals.time = scrollY;
					if (opponentVocals != null && opponentVocals.playing && Math.abs(opponentVocals.time - scrollY) > 35)
						opponentVocals.time = scrollY;
				}
				else
				{
					if (FlxG.sound.music.length > 0 && scrollY >= FlxG.sound.music.length - 25)
					{
						setPlayingState(false);
						scrollY = Math.max(0.0, FlxG.sound.music.length - 25);
					}
					else
					{
						scrollY += elapsed * 1000.0;
					}
				}
			}
			else
			{
				scrollY += elapsed * 1000.0;
			}

			syncCharactersAtTime(scrollY, _forceCharEventSync);
			_forceCharEventSync = false;
			processPlaybackNoteHits();
		}
		else
		{
			syncCharactersAtTime(scrollY, _forceCharEventSync);
			_forceCharEventSync = false;
		}

		Conductor.songPosition = scrollY;
		if (Conductor.bpmChangeMap != null && Conductor.bpmChangeMap.length > 0)
		{
			var curEv = Conductor.getBPMFromSeconds(scrollY);
			if (curEv != null && curEv.bpm > 0 && Math.abs(Conductor.bpm - curEv.bpm) > 0.001)
				Conductor.bpm = curEv.bpm;
		}

		// beat animations for dad, BF, GF
		var msPerBeat = getMsPerStep(scrollY) * 4.0;
		var currentBeat = Std.int(Math.floor(scrollY / msPerBeat));
		if (currentBeat != lastBeatTracked)
		{
			lastBeatTracked = currentBeat;
			for (char in [dad, bf, gf])
			{
				if (char != null && char.visible && char.holdTimer <= 0 && !char.specialAnim)
				{
					var curName:String = char.getAnimationName();
					if (curName == null || !curName.startsWith("sing") || char.isAnimationFinished())
						char.dance();
				}
			}
		}

		// receptor timers
		for (i in 0...totalLanes)
		{
			if (receptorTimers[i] > 0)
			{
				receptorTimers[i] -= elapsed;
				if (receptorTimers[i] <= 0 && !keysHeld.exists(i))
				{
					var s = strumLineNotes.members[i];
					if (s != null) s.playAnim('static', true);
					receptorIsSustain[i] = false;
				}
			}
		}

		if (overlayMode != NONE)
		{
			#if mobile
			if (hitboxActive) setMobileHitboxActive(false, false);
			syncMobileTopBar();
			#end
			handleOverlayInput();
		}
		else
		{
			if (backend.ui.PsychUIInputText.focusOn != null)
				backend.ui.PsychUIInputText.focusOn = null;
			handleMainInput(elapsed);
			handleLiveRecordingKeys();
		}

		updateStrumPositions();
		renderGridAndNotes();
		updateLeftPanelUI(elapsed);

		super.update(elapsed);
		updatePlayerCharacterIdle();
	}

	private function processPlaybackNoteHits()
	{
		var startIdx:Int = findFirstNoteIndex(scrollY - maxNoteSustainMs - 50.0);
		for (idx in startIdx...notes.length)
		{
			var n = notes[idx];
			if (n.timeMs > scrollY + 50.0) break;

			if (n.sustainMs <= 0)
			{
				if (!n.hitTriggered && Math.abs(n.timeMs - scrollY) <= 24)
				{
					n.hitTriggered = true;
					triggerNoteVisualAndSound(n, false);
				}
			}
			else
			{
				if (scrollY >= n.timeMs && scrollY <= n.timeMs + n.sustainMs)
				{
					if (!n.hitTriggered && Math.abs(n.timeMs - scrollY) <= 30)
					{
						n.hitTriggered = true;
						triggerNoteVisualAndSound(n, true);
					}
					else
					{
						triggerCharacterSingForNote(n, true);
						var laneIdx:Int = n.lane % totalLanes;
						var s = strumLineNotes.members[laneIdx];
						if (s != null && (s.animation.curAnim == null || s.animation.curAnim.name != 'confirm'))
							s.playAnim('confirm', true);
						receptorTimers[laneIdx] = 0.12;
						receptorIsSustain[laneIdx] = true;
					}
				}
			}
		}
	}

	private function triggerNoteVisualAndSound(n:RecorderNote, isSustain:Bool)
	{
		var lane:Int = n.lane % totalLanes;
		var s = strumLineNotes.members[lane];
		if (s != null) s.playAnim('confirm', true);
		receptorTimers[lane] = isSustain ? 0.2 : 0.12;
		receptorIsSustain[lane] = isSustain;

		if (lane < keyCount && hitOpponentEnabled)
			playUISound('hitNoteOpponent', hitVol);
		else if (lane >= keyCount && hitPlayerEnabled)
			playUISound('hitNotePlayer', hitVol);

		if (splashesEnabled && !isSustain && s != null && grpNoteSplashes != null)
		{
			var splash:objects.NoteSplash = grpNoteSplashes.recycle(objects.NoteSplash);
			splash.cameras = [camUI];
			splash.babyArrow = s;
			splash.copyX = false;
			splash.copyY = false;
			splash.spawnSplashNote(s.x, s.y, lane % keyCount);
			var splashRatio = (LANE_WIDTH - 2) / Note.swagWidth;
			splash.scale.set(splash.scale.x * splashRatio, splash.scale.y * splashRatio);
			splash.updateHitbox();
			splash.setPosition(
				s.x + (s.width - splash.width) * 0.5,
				s.y + (s.height - splash.height) * 0.5
			);
		}

		triggerCharacterSingForNote(n, false);
	}

	private function triggerCharacterSingForNote(n:RecorderNote, isHoldTick:Bool = false)
	{
		var secIdx:Int = getSectionIndexAtTime(n.timeMs);
		var isGf = (gfSections.exists(secIdx) && gfSections.get(secIdx)) || n.noteType == 'GF Sing';
		var mustHit:Bool = getSectionMustHit(secIdx);
		var sideMatch = (n.lane >= keyCount && mustHit) || (n.lane < keyCount && !mustHit);

		if (n.noteType == 'No Animation') return;

		var suffix = (n.noteType == 'Alt Animation') ? '-alt' : '';
		var singDir:Int = backend.ManiaUtil.getLaneAnimSet(curMania, n.lane % keyCount).dir;
		var animName = 'sing' + dirNames[singDir] + suffix;

		var targetChar:Character = (n.lane < keyCount) ? dad : bf;
		if (isGf && (sideMatch || n.noteType == 'GF Sing') && gf != null && gf.visible)
			targetChar = gf;

		if (targetChar != null && targetChar.visible)
		{
			if (!isHoldTick || targetChar.getAnimationName() != animName || targetChar.isAnimationFinished())
				targetChar.playAnim(animName, true);
			targetChar.holdTimer = 0;
			if (!isHoldTick && n.noteType == 'Hey!')
			{
				targetChar.playAnim('hey', true);
				targetChar.specialAnim = true;
				targetChar.heyTimer = 0.6;
			}
		}
	}

	// INPUT HANDLING (Mouse, DAW buttons, dragging, live recording)

	private function getWorldMouseForScrollFactor(mx:Float, my:Float, sfx:Float, sfy:Float, ?out:FlxPoint):FlxPoint
	{
		if (out == null) out = FlxPoint.get();
		var z = Math.max(0.05, camGame.zoom);
		var wx = ((mx - 0.5 * camGame.width) / z) + 0.5 * camGame.width + camGame.scroll.x * sfx;
		var wy = ((my - 0.5 * camGame.height) / z) + 0.5 * camGame.height + camGame.scroll.y * sfy;
		out.set(wx, wy);
		return out;
	}

	private function findCharacterAtScreenPos(mx:Float, my:Float):Character
	{
		var pt = FlxPoint.get();
		var bestChar:Character = null;
		var bestDistSq = 1e18;

		// priority order: boyfriend (Player) -> opponent (Dad) -> girlfriend (GF)
		var candidates:Array<Character> = [bf, dad, gf];
		for (i in 0...candidates.length)
		{
			var char = candidates[i];
			if (char == null || !char.visible || char.alpha <= 0.01) continue;

			getWorldMouseForScrollFactor(mx, my, char.scrollFactor.x, char.scrollFactor.y, pt);
			var hit = false;
			var cx:Float = char.x;
			var cy:Float = char.y;

			if (!char.isAnimateAtlas && char.width > 16 && char.height > 16)
			{
				var minX:Float = char.x - 40;
				var maxX:Float = char.x + char.width + 40;
				var minY:Float = char.y - 40;
				var maxY:Float = char.y + char.height + 40;
				cx = char.x + char.width * 0.5;
				cy = char.y + char.height * 0.5;
				if (pt.x >= minX && pt.x <= maxX && pt.y >= minY && pt.y <= maxY)
					hit = true;
			}
			else
			{
				var scX = Math.max(0.35, Math.abs(char.scale.x));
				var scY = Math.max(0.35, Math.abs(char.scale.y));
				var minX = char.x - 320.0 * scX;
				var maxX = char.x + 620.0 * scX;
				var minY = char.y - 500.0 * scY;
				var maxY = char.y + 360.0 * scY;
				var vCenter = FlxPoint.get();
				getCharacterVisualCenter(char, vCenter);
				cx = vCenter.x;
				cy = vCenter.y;
				vCenter.put();
				if (pt.x >= minX && pt.x <= maxX && pt.y >= minY && pt.y <= maxY)
					hit = true;
			}

			if (hit)
			{
				var dx:Float = pt.x - cx;
				var dy:Float = pt.y - cy;
				// slight tie-breaker favoring BF/Dad over GF when overlapping
				var priorityWeight:Float = (i == 2) ? 1.35 : 1.0;
				var dSq:Float = (dx * dx + dy * dy) * priorityWeight;
				if (dSq < bestDistSq)
				{
					bestDistSq = dSq;
					bestChar = char;
				}
			}
		}
		pt.put();
		return bestChar;
	}

	private function moveStageByDelta(dx:Float, dy:Float)
	{
		if (stageBgGroup == null) return;
		stageOffset.x += dx;
		stageOffset.y += dy;
		for (basic in stageBgGroup.members)
		{
			if (basic != null && Std.isOfType(basic, FlxSprite))
			{
				var obj:FlxSprite = cast basic;
				obj.x += dx;
				obj.y += dy;
			}
		}
	}

	private function handleMainInput(elapsed:Float)
	{
		var mousePos = FlxG.mouse.getScreenPosition(camUI);
		var mx:Float = mousePos.x;
		var my:Float = mousePos.y;
		var yCenter = FlxG.height / 2;
		var isShift:Bool = FlxG.keys.pressed.SHIFT;
		var isCtrl:Bool = FlxG.keys.pressed.CONTROL;

		#if mobile
		syncMobileTopBar();
		var mobHitboxOn:Bool = hitboxActive;
		var mobMultiTouch = (!mobHitboxOn && updateMobileTwoFingerGesture());
		var handledMobTop = false;
		#if FLX_TOUCH
		for (t in FlxG.touches.list)
		{
			if (t != null && t.justPressed)
			{
				var sp = t.getScreenPosition(camUI);
				if (sp.y < MOBILE_TOPBAR_BOTTOM)
				{
					if (handleMobileTopBarTouch(sp.x, sp.y))
					{
						handledMobTop = true;
						mobHitboxOn = hitboxActive;
					}
					else if (closeBtnBg != null && sp.x >= closeBtnBg.x - 4 && sp.x <= closeBtnBg.x + closeBtnBg.width + 4 && sp.y >= closeBtnBg.y - 4 && sp.y <= closeBtnBg.y + closeBtnBg.height + 4)
					{
						handledMobTop = true;
						playUISound('ClickDown', 0.5);
						askConfirm("Exit Chart Recorder to Editor Menu?", exitToMenu);
					}
				}
				sp.put();
			}
		}
		#end
		#else
		var mobHitboxOn = false;
		var mobMultiTouch = false;
		var handledMobTop = false;
		#end

		// hover visual on DAW buttons & close button (guarded so FlxText never regenerates needlessly)
		if (useMiuix)
		{
			for (i in 0...dawButtons.length)
			{
				var b = dawButtons[i];
				var meta = miuixBtnColors[i];
				var over = (mx >= b.x && mx <= b.x + b.w && my >= b.y && my <= b.y + b.h);
				if (over != meta.isOver)
				{
					meta.isOver = over;
					dawBtnBgs[i].color = over ? meta.hover : meta.base;
				}
			}
			var pOver:Bool = (miuixPlayBtnBg != null && mx >= miuixPlayBtnBg.x && mx <= miuixPlayBtnBg.x + miuixPlayBtnBg.width && my >= miuixPlayBtnBg.y && my <= miuixPlayBtnBg.y + miuixPlayBtnBg.height);
			if (pOver != miuixPlayOver)
			{
				miuixPlayOver = pOver;
				miuixPlayBtnBg.color = pOver ? 0xFF3B88FA : 0xFF277AF7;
			}
		}
		else
		{
			for (i in 0...dawButtons.length)
			{
				var b = dawButtons[i];
				var over = (mx >= b.x && mx <= b.x + b.w && my >= b.y && my <= b.y + b.h);
				var targetBg:FlxColor = over ? COLOR_BTN_HOVER : COLOR_BTN_BG;
				var targetBorder:FlxColor = over ? b.accentColor : COLOR_BTN_BORDER;
				var targetTxt:FlxColor = over ? FlxColor.WHITE : 0xFFD7DCE6;
				if (dawBtnBgs[i].color != targetBg) dawBtnBgs[i].color = targetBg;
				if (dawBtnBorders[i].color != targetBorder) dawBtnBorders[i].color = targetBorder;
				if (dawBtnTexts[i].color != targetTxt) dawBtnTexts[i].color = targetTxt;
			}
		}
		var closeOver = (mx >= closeBtnBg.x && mx <= closeBtnBg.x + closeBtnBg.width && my >= closeBtnBg.y && my <= closeBtnBg.y + closeBtnBg.height);
		var targetCloseCol:FlxColor = closeOver ? (useMiuix ? 0xFFFF3B3B : 0xFFFF3232) : (useMiuix ? 0xFFD92626 : 0xFFC80000);
		if (closeBtnBg.color != targetCloseCol) closeBtnBg.color = targetCloseCol;

		// mouse wheel (Scroll time, Ctrl+Wheel = speed, Shift+Wheel = scale dragged char or stage zoom)
		if (FlxG.mouse.wheel != 0)
		{
			if (isCtrl)
			{
				SONG.speed = FlxMath.roundDecimal(Math.max(0.1, SONG.speed + (FlxG.mouse.wheel * 0.1)), 2);
				showToast("Song Scroll Speed: " + SONG.speed);
			}
			else if (isShift && draggedChar != null)
			{
				var newScale = Math.max(0.15, draggedChar.scale.x + (FlxG.mouse.wheel * 0.05));
				draggedChar.scale.set(newScale, newScale);
				if (!draggedChar.isAnimateAtlas)
					draggedChar.updateHitbox();
			}
			else if (isShift && mx >= gridXOffset + totalLanes * LANE_WIDTH && mx < FlxG.width - SCROLLBAR_WIDTH)
			{
				camGame.zoom = FlxMath.bound(camGame.zoom + (FlxG.mouse.wheel * 0.04), 0.15, 2.0);
				showToast("Stage Camera Zoom: " + FlxMath.roundDecimal(camGame.zoom, 2) + "x");
			}
			else if (!isPlaying)
			{
				var stepDelta:Float = isShift ? 200.0 : 50.0;
				scrollY = Math.max(0, scrollY - (FlxG.mouse.wheel * stepDelta));
			}
		}

		// left or right mouse just pressed
		if (#if mobile !handledMobTop && !mobMultiTouch && (!mobHitboxOn || my < MOBILE_TOPBAR_BOTTOM || mx >= FlxG.width - (SCROLLBAR_WIDTH + 22)) && #end (FlxG.mouse.justPressed || FlxG.mouse.justPressedRight))
		{
			var btnCode:Int = FlxG.mouse.justPressedRight ? 3 : 1;
			#if mobile
			if (btnCode == 1 && handleMobileTopBarTouch(mx, my))
				return;
			#end
			playUISound('ClickDown', 0.5);

			// top-Right close X
			if (btnCode == 1 && closeOver)
			{
				askConfirm("Exit Chart Recorder to Editor Menu?", exitToMenu);
				return;
			}

			// 1b. right scrollbar (accessible even while hitbox is ON)
			var scrollbarHitWidth:Int = #if mobile SCROLLBAR_WIDTH + 22 #else SCROLLBAR_WIDTH #end;
			if (btnCode == 1 && mx >= FlxG.width - scrollbarHitWidth)
			{
				isDraggingScrollbar = true;
				updateScrollbarFromMouse(my);
				return;
			}

			if (mobHitboxOn)
				return;

			if (#if mobile !mobilePanelCollapsed && #end mx < PANEL_WIDTH)
			{
				if (useMiuix)
				{
					// interactive MIUIX header chips (Sec/Mania, snap & zoom)
					if (btnCode == 1 && my >= 54 && my <= 82)
					{
						if (mx >= 16 && mx < 120)
						{
							cycleManiaMode();
							return;
						}
						if (mx >= 122 && mx <= 198)
						{
							snapStep = switch (snapStep) { case 1: 2; case 2: 4; case 4: 8; default: 1; };
							showToast('Snap: 1/${snapStep * 16}');
							return;
						}
						if (mx >= 200 && mx <= 280)
						{
							var zSteps:Array<Float> = [0.5, 1.0, 1.5, 2.0, 3.0];
							var nextZ:Float = zSteps[0];
							for (zVal in zSteps)
							{
								if (zVal > zoom + 0.05) { nextZ = zVal; break; }
							}
							zoom = nextZ;
							_forceRenderDirty = true;
							showToast('Zoom: ${zoom}x');
							return;
						}
					}
					if (miuixSegOppBg != null && mx >= miuixSegOppBg.x && mx <= miuixSegOppBg.x + miuixSegOppBg.width && my >= miuixSegOppBg.y && my <= miuixSegOppBg.y + miuixSegOppBg.height)
					{
						activeSide = 0;
						showToast("Active Recording Side: OPPONENT");
						return;
					}
					if (miuixSegBfBg != null && mx >= miuixSegBfBg.x && mx <= miuixSegBfBg.x + miuixSegBfBg.width && my >= miuixSegBfBg.y && my <= miuixSegBfBg.y + miuixSegBfBg.height)
					{
						activeSide = 1;
						showToast("Active Recording Side: BOYFRIEND");
						return;
					}
					for (sw in miuixSwitches)
					{
						if (mx >= sw.x && mx <= sw.x + sw.w && my >= sw.y && my <= sw.y + sw.h)
						{
							sw.onClick(btnCode);
							return;
						}
					}
				}
				for (b in dawButtons)
				{
					if (mx >= b.x && mx <= b.x + b.w && my >= b.y && my <= b.y + b.h)
					{
						b.onClick(btnCode);
						return;
					}
				}
				return;
			}

			// 3b. MIUIX floating play pill
			if (useMiuix && btnCode == 1 && miuixPlayOver)
			{
				togglePlay();
				return;
			}

			#if mobile
			// mobile SCROLL tool: 1-finger vertical scrub across grid/stage workspace
			if (btnCode == 1 && mobileEditTool == 2 && my >= MOBILE_TOPBAR_BOTTOM)
			{
				_isTouchScrolling = true;
				_touchScrollLastY = my;
				selectedNotes = [];
				selectedEventNote = null;
				return;
			}
			#end

			// unlock lane dragging on strumline
			if (btnCode == 1 && !lanesLocked)
			{
				if (mx >= gridXOffset - LANE_WIDTH && mx <= gridXOffset + totalLanes * LANE_WIDTH && Math.abs(my - yCenter) <= 40)
				{
					isDraggingGrid = true;
					gridDragOffsetX = gridXOffset - mx;
					return;
				}
			}

			var eraseAction:Bool = (btnCode == 3 #if mobile || mobileEditTool == 1 #end);

			#if mobile
			_touchStartedInGrid = (mx >= gridXOffset - LANE_WIDTH && mx < gridXOffset + totalLanes * LANE_WIDTH && my >= MOBILE_TOPBAR_BOTTOM);
			#end

			// 5a. events column (Left of opponent lanes, identical to ChartingState events lane)
			if (mx >= gridXOffset - LANE_WIDTH && mx < gridXOffset)
			{
				if (!eraseAction)
					clickOrDragEventAtMouse(my, yCenter, mx);
				else
					removeEventAtMouse(mx, my, yCenter);
				return;
			}

			// 5b. grid area (Place / select / drag / erase notes)
			if (mx >= gridXOffset && mx < gridXOffset + totalLanes * LANE_WIDTH)
			{
				selectedEventNote = null;
				if (!eraseAction)
					addOrSelectNoteAtMouse(mx, my, yCenter, isCtrl);
				else
					removeNoteAtMouse(mx, my, yCenter, true);
				return;
			}

			// stage viewport: priority #1 = drag characters, priority #2 = drag stage
			var hitChar:Character = (!eraseAction && !isShift) ? findCharacterAtScreenPos(mx, my) : null;
			if (hitChar != null)
			{
				draggedChar = hitChar;
				var worldPt = getWorldMouseForScrollFactor(mx, my, hitChar.scrollFactor.x, hitChar.scrollFactor.y);
				dragCharOffset.set(hitChar.x - worldPt.x, hitChar.y - worldPt.y);
				worldPt.put();
				if (!isCtrl) selectedNotes = [];
			}
			else if (!eraseAction && showStageBg && stageBgGroup != null)
			{
				isDraggingStage = true;
				getWorldMouseForScrollFactor(mx, my, 1.0, 1.0, dragStageLastWorld);
				if (!isCtrl) selectedNotes = [];
			}
		}

		// mouse held actions
		if (!mobMultiTouch && (!mobHitboxOn || isDraggingScrollbar) && (FlxG.mouse.pressed || FlxG.mouse.pressedRight))
		{
			#if mobile
			if (_isTouchScrolling && FlxG.mouse.pressed)
			{
				var deltaY:Float = my - _touchScrollLastY;
				if (Math.abs(deltaY) > 0.1)
				{
					var zoomY = Math.max(0.1, zoom * 0.5);
					scrollY = FlxMath.bound(scrollY + (deltaY / zoomY), 0, getMaxSongTime());
					if (!isPlaying && hasSongAudio && FlxG.sound.music != null)
						FlxG.sound.music.time = scrollY;
				}
				_touchScrollLastY = my;
			}
			else
			#end
			if (isDraggingScrollbar)
			{
				updateScrollbarFromMouse(my);
			}
			else if (isDraggingGrid)
			{
				var minGX:Float = #if mobile mobilePanelCollapsed ? (LANE_WIDTH + 10) : (PANEL_WIDTH + LANE_WIDTH + 10) #else (PANEL_WIDTH + LANE_WIDTH + 10) #end;
				gridXOffset = FlxMath.bound(mx + gridDragOffsetX, minGX, FlxG.width - SCROLLBAR_WIDTH - (totalLanes * LANE_WIDTH) - 10);
			}
			else if (isDraggingEvent && selectedEventNote != null && FlxG.mouse.pressed)
			{
				var msPerStep:Float = getMsPerStep();
				var zoomY = zoom * 0.5;
				var stepSize = msPerStep / snapStep;
				var deltaPx:Float = dragStartEventY - my;
				if (Math.abs(deltaPx) > 6) didDragEvent = true;
				if (didDragEvent)
				{
					var deltaSteps = Math.round((deltaPx / zoomY) / stepSize);
					var newTime = Math.max(0.0, dragEventOrigTime + (deltaSteps * stepSize));
					if (newTime != selectedEventNote.timeMs)
					{
						selectedEventNote.timeMs = newTime;
						sortRecorderEvents();
						cachedMaxSongTime = -1.0;
						_forceRenderDirty = true;
						sustainSoundTimer += elapsed;
						if (sustainSoundTimer > 0.1)
						{
							playUISound('noteLay', 0.4);
							sustainSoundTimer = 0;
						}
					}
				}
			}
			else if (draggedChar != null)
			{
				var worldPt = getWorldMouseForScrollFactor(mx, my, draggedChar.scrollFactor.x, draggedChar.scrollFactor.y);
				draggedChar.setPosition(worldPt.x + dragCharOffset.x, worldPt.y + dragCharOffset.y);
				worldPt.put();
				if (FlxG.keys.justPressed.R)
					resetCharPositions();
			}
			else if (isDraggingStage)
			{
				var curWorld = getWorldMouseForScrollFactor(mx, my, 1.0, 1.0);
				var dx:Float = curWorld.x - dragStageLastWorld.x;
				var dy:Float = curWorld.y - dragStageLastWorld.y;
				if (Math.abs(dx) > 0.01 || Math.abs(dy) > 0.01)
				{
					moveStageByDelta(dx, dy);
					dragStageLastWorld.set(curWorld.x, curWorld.y);
				}
				curWorld.put();
				if (FlxG.keys.justPressed.R)
					resetCharPositions();
			}
			else if (isDraggingNote && selectedNotes.length > 0 && FlxG.mouse.pressed)
			{
				var msPerStep = getMsPerStep();
				var zoomY = zoom * 0.5;
				var timeAtY = ((yCenter - my) / zoomY) + scrollY;
				var stepSize = msPerStep / snapStep;
				var adjustedTime = timeAtY - offsetMs;

				var curGridY = Math.floor(adjustedTime / stepSize);
				var curGridX = Math.floor((mx - gridXOffset) / LANE_WIDTH);

				var deltaY:Int = curGridY - dragStartMouseGridY;
				var deltaX:Int = curGridX - dragStartMouseGridX;

				if (deltaY != 0 || deltaX != 0)
				{
					var changed = false;
					for (item in dragNoteOffsets)
					{
						var newTime = Math.max(0, item.origTime + (deltaY * stepSize));
						var newLane = Std.int(FlxMath.bound(item.origLane + deltaX, 0, totalLanes - 1));
						if (item.note.timeMs != newTime || item.note.lane != newLane)
						{
							item.note.timeMs = newTime;
							item.note.lane = newLane;
							item.note.origSubLane = newLane % keyCount;
							item.note.isPlayerSide = (newLane >= keyCount);
							changed = true;
						}
					}
					if (changed) invalidateNoteCache();
					sustainSoundTimer += elapsed;
					if (changed && sustainSoundTimer > 0.1)
					{
						playUISound('noteLay', 0.4);
						sustainSoundTimer = 0;
					}
				}
			}
			else if (lastNotePlaced != null && !isDraggingNote && FlxG.mouse.pressed)
			{
				// dragging sustain tail
				var msPerStep = getMsPerStep();
				var zoomY = zoom * 0.5;
				var timeAtY = ((yCenter - my) / zoomY) + scrollY - offsetMs;
				var stepSize = msPerStep / snapStep;
				var snappedTime = Math.max(0.0, Math.floor(timeAtY / stepSize) * stepSize);
				var diff = snappedTime - lastNotePlaced.timeMs;
				if (diff >= 0 && lastNotePlaced.sustainMs != diff)
				{
					lastNotePlaced.sustainMs = diff;
					if (diff > maxNoteSustainMs) maxNoteSustainMs = diff;
					sustainSoundTimer += elapsed;
					if (sustainSoundTimer > 0.14)
					{
						playUISound(Std.int(scrollY) % 2 == 0 ? 'stretch1_UI' : 'stretch2_UI', 0.5);
						sustainSoundTimer = 0;
					}
				}
			}
		}

		// continuous Right-Click (or mobile ERASE tool started in grid) erase
		if (!mobHitboxOn && !mobMultiTouch && (FlxG.mouse.pressedRight #if mobile || (FlxG.mouse.pressed && mobileEditTool == 1 && _touchStartedInGrid && !isDraggingScrollbar) #end))
		{
			if (mx >= gridXOffset - LANE_WIDTH && mx < gridXOffset)
				removeEventAtMouse(mx, my, yCenter);
			else if (mx >= gridXOffset && mx < gridXOffset + totalLanes * LANE_WIDTH)
				removeNoteAtMouse(mx, my, yCenter, false);
		}

		// mouse released
		if (FlxG.mouse.justReleased || FlxG.mouse.justReleasedRight)
		{
			#if mobile
			_touchStartedInGrid = false;
			var wasScrolling:Bool = _isTouchScrolling;
			_isTouchScrolling = false;
			if (wasScrolling || mobHitboxOn || mobMultiTouch)
			{
				isDraggingGrid = false;
				isDraggingScrollbar = false;
				isDraggingNote = false;
				isDraggingEvent = false;
				didDragEvent = false;
				isDraggingStage = false;
				draggedChar = null;
				lastNotePlaced = null;
			}
			else
			#end
			{
				if (FlxG.mouse.justReleased && isDraggingEvent && !didDragEvent && selectedEventNote != null)
				{
					var evToOpen = selectedEventNote;
					isDraggingEvent = false;
					didDragEvent = false;
					isDraggingGrid = false;
					isDraggingScrollbar = false;
					isDraggingNote = false;
					isDraggingStage = false;
					draggedChar = null;
					lastNotePlaced = null;
					openEventEditorOverlay(evToOpen);
					return;
				}

				if (FlxG.mouse.justReleased && lastNotePlaced != null && lastNotePlaced.sustainMs > 0)
					playUISound('stretchSNAP_UI', 0.6);
				else if (!isDraggingScrollbar)
					playUISound('ClickUp', 0.4);

				isDraggingGrid = false;
				isDraggingScrollbar = false;
				isDraggingNote = false;
				isDraggingEvent = false;
				didDragEvent = false;
				isDraggingStage = false;
				draggedChar = null;
				lastNotePlaced = null;
			}
		}

		// keyboard shortcuts (matching chart_recorder.py)
		if (FlxG.keys.justPressed.SPACE) togglePlay();
		if (FlxG.keys.justPressed.UP) scrollY = Math.max(0, scrollY - getMsPerStep());
		if (FlxG.keys.justPressed.DOWN) scrollY += getMsPerStep();
		if (FlxG.keys.justPressed.TAB) toggleMustHitSection();
		if (FlxG.keys.justPressed.E) openEventEditorOverlay();
		if (FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE)
		{
			if (selectedEventNote != null)
			{
				deleteSelectedEvent();
				playUISound('noteErase', 0.6);
				showToast("Event deleted", ACCENT_DANGER);
			}
			else if (selectedNotes.length > 0)
			{
				for (sn in selectedNotes) notes.remove(sn);
				selectedNotes = [];
				invalidateNoteCache();
				playUISound('noteErase', 0.6);
			}
		}
		if (FlxG.keys.justPressed.F11) switchToGridEditor();
		if (FlxG.keys.justPressed.ENTER) testInPlayState();
		if (FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end) askConfirm("Exit Chart Recorder to Editor Menu?", exitToMenu);

		if (FlxG.keys.justPressed.ONE) offsetMs -= (isShift ? 10 : 1);
		if (FlxG.keys.justPressed.TWO) offsetMs += (isShift ? 10 : 1);
		if (FlxG.keys.justPressed.THREE) { snapStep = 1; showToast("Snap: 1/16"); }
		if (FlxG.keys.justPressed.FOUR) { snapStep = 2; showToast("Snap: 1/32"); }
		if (FlxG.keys.justPressed.FIVE) { snapStep = 4; showToast("Snap: 1/64"); }
		if (FlxG.keys.justPressed.SIX) { snapStep = 8; showToast("Snap: 1/128"); }

		if (FlxG.keys.justPressed.Z) zoom = FlxMath.roundDecimal(Math.min(5.0, zoom + 0.1), 1);
		if (FlxG.keys.justPressed.X && !isShift) zoom = FlxMath.roundDecimal(Math.max(0.2, zoom - 0.1), 1);
		if (FlxG.keys.justPressed.B) toggleStageBg();
		if (FlxG.keys.justPressed.M && isCtrl) cycleManiaMode();

		if (FlxG.keys.justPressed.PLUS || FlxG.keys.justPressed.NUMPADPLUS)
		{
			SONG.bpm += 1;
			Conductor.bpm = SONG.bpm;
			Conductor.mapBPMChanges(SONG);
			_recorderDirty = true;
		}
		if (FlxG.keys.justPressed.MINUS || FlxG.keys.justPressed.NUMPADMINUS)
		{
			SONG.bpm = Math.max(1, SONG.bpm - 1);
			Conductor.bpm = SONG.bpm;
			Conductor.mapBPMChanges(SONG);
			_recorderDirty = true;
		}
		if (isCtrl && FlxG.keys.justPressed.Z) performRecorderUndo();
		if (isCtrl && FlxG.keys.justPressed.Y) performRecorderRedo();

		if (FlxG.keys.justPressed.N && selectedNotes.length > 0)
		{
			var nextIdx = (availableNoteTypes.indexOf(currentNoteType) + 1) % availableNoteTypes.length;
			currentNoteType = availableNoteTypes[nextIdx];
			for (n in selectedNotes) n.noteType = currentNoteType;
			showToast("Note Type: " + (currentNoteType == "" ? "Normal" : currentNoteType));
		}

		if (FlxG.keys.checkStatus(sideSwitchKey, JUST_PRESSED))
		{
			activeSide = 1 - activeSide;
			showToast("Active Recording Side: " + (activeSide == 1 ? "BOYFRIEND" : "OPPONENT"));
		}
	}

	private function handleLiveRecordingKeys()
	{
		var laneOffset:Int = (activeSide == 1) ? keyCount : 0;
		var msPerStep:Float = getMsPerStep();
		var stepSize = msPerStep / snapStep;

		#if mobile
		for (i in 0...keyCount)
		{
			mobileRecPrevHeld[i] = mobileRecHeld[i];
			mobileRecHeld[i] = false;
		}
		if (hitboxActive)
		{
			#if FLX_TOUCH
			var hasTouch = false;
			for (t in FlxG.touches.list)
			{
				if (t != null && t.pressed)
				{
					hasTouch = true;
					var sp = t.getScreenPosition(camUI);
					if (sp.y >= MOBILE_TOPBAR_BOTTOM)
					{
						var col = Std.int(FlxMath.bound(Math.floor((sp.x / FlxG.width) * keyCount), 0, keyCount - 1));
						mobileRecHeld[col] = true;
					}
					sp.put();
				}
			}
			if (!hasTouch && FlxG.mouse.pressed)
			#else
			if (FlxG.mouse.pressed)
			#end
			{
				var mp = FlxG.mouse.getScreenPosition(camUI);
				if (mp.y >= MOBILE_TOPBAR_BOTTOM)
				{
					var col = Std.int(FlxMath.bound(Math.floor((mp.x / FlxG.width) * keyCount), 0, keyCount - 1));
					mobileRecHeld[col] = true;
				}
				mp.put();
			}
		}
		if (mobileHitboxGroup != null && mobileHitboxGroup.visible)
		{
			var baseAlpha:Float = ClientPrefs.data.hitboxAlpha;
			var idleFill = Math.max(0.16, baseAlpha * 0.45);
			var idleBorder = Math.max(0.32, baseAlpha * 0.6);
			var tSpeed = 1.0 - Math.exp(-FlxG.elapsed * 18.0);
			for (i in 0...keyCount)
			{
				var h:Bool = mobileRecHeld[i];
				if (i < mobileHitboxFills.length)
				{
					var targetF:Float = h ? Math.min(0.95, Math.max(0.65, baseAlpha + 0.35)) : idleFill;
					mobileHitboxFills[i].alpha = h ? targetF : FlxMath.lerp(mobileHitboxFills[i].alpha, targetF, tSpeed);
				}
				if (i < mobileHitboxBorders.length)
				{
					var targetB:Float = h ? 0.98 : idleBorder;
					mobileHitboxBorders[i].alpha = h ? targetB : FlxMath.lerp(mobileHitboxBorders[i].alpha, targetB, tSpeed);
				}
				if (i < mobileHitboxLabels.length)
					mobileHitboxLabels[i].alpha = h ? 1.0 : 0.55;
			}
		}
		#end

		for (i in 0...keyCount)
		{
			var key:FlxKey = (i < keyBinds.length) ? keyBinds[i] : FlxKey.NONE;
			var lane:Int = laneOffset + i;
			var padJustPressed:Bool = #if mobile (mobileRecHeld[i] && !mobileRecPrevHeld[i]) #else false #end;
			var padPressed:Bool = #if mobile mobileRecHeld[i] #else false #end;
			var padJustReleased:Bool = #if mobile (!mobileRecHeld[i] && mobileRecPrevHeld[i]) #else false #end;

			if (FlxG.keys.checkStatus(key, JUST_PRESSED) || padJustPressed)
			{
				var noteTime:Float = isPlaying ? scrollY : (Math.round(scrollY / stepSize) * stepSize);
				var existing:RecorderNote = null;
				var startIdx:Int = findFirstNoteIndex(noteTime - 20.0);
				for (idx in startIdx...notes.length)
				{
					var n = notes[idx];
					if (n.timeMs > noteTime + 20.0) break;
					if (n.lane == lane && Math.abs(n.timeMs - noteTime) < 12)
					{
						existing = n;
						break;
					}
				}

				if (existing == null)
				{
					existing = {
						timeMs: noteTime,
						lane: lane,
						sustainMs: 0,
						noteType: currentNoteType,
						hitTriggered: true,
						origSubLane: lane % keyCount,
						isPlayerSide: (lane >= keyCount)
					};
					notes.push(existing);
					invalidateNoteCache();
				}
				keysHeld.set(lane, existing);
				triggerNoteVisualAndSound(existing, false);
			}

			if ((FlxG.keys.checkStatus(key, PRESSED) || padPressed) && keysHeld.exists(lane))
			{
				var heldNote = keysHeld.get(lane);
				var s = strumLineNotes.members[lane];
				if (s != null && (s.animation.curAnim == null || s.animation.curAnim.name != 'confirm'))
					s.playAnim('confirm', true);
				receptorTimers[lane] = 0.1;
				triggerCharacterSingForNote(heldNote, true);

				var diff:Float = scrollY - heldNote.timeMs;
				if (diff > 0)
				{
					heldNote.sustainMs = isPlaying ? diff : (Math.round(diff / stepSize) * stepSize);
					if (heldNote.sustainMs > maxNoteSustainMs)
						maxNoteSustainMs = heldNote.sustainMs;
				}
			}

			if (FlxG.keys.checkStatus(key, JUST_RELEASED) || padJustReleased)
			{
				if (keysHeld.exists(lane))
				{
					var heldNote = keysHeld.get(lane);
					if (heldNote.sustainMs < 90) heldNote.sustainMs = 0;
					keysHeld.remove(lane);
				}
				var s = strumLineNotes.members[lane];
				if (s != null) s.playAnim('static', true);
			}
		}
	}

	private function addOrSelectNoteAtMouse(mx:Float, my:Float, yCenter:Float, isCtrl:Bool)
	{
		var lane = Math.floor((mx - gridXOffset) / LANE_WIDTH);
		if (lane < 0 || lane >= totalLanes) return;

		var msPerStep:Float = getMsPerStep();
		var zoomY = zoom * 0.5;
		var timeAtY:Float = ((yCenter - my) / zoomY) + scrollY;
		var adjustedTime:Float = timeAtY - offsetMs;
		var stepSize = msPerStep / snapStep;

		var existing:RecorderNote = null;
		var clickOnHead = false;

		for (n in notes)
		{
			if (n.lane == lane)
			{
				var ny:Float = yCenter - ((n.timeMs + offsetMs - scrollY) * zoomY);
				var nx:Float = gridXOffset + (n.lane * LANE_WIDTH) + (LANE_WIDTH / 2);
				var sHeight:Float = n.sustainMs * zoomY;

				if (Math.abs(mx - nx) <= LANE_WIDTH / 2 + 8 && Math.abs(my - ny) <= LANE_WIDTH / 2 + 8)
				{
					existing = n;
					clickOnHead = true;
					break;
				}
				else if (sHeight > 0 && Math.abs(mx - nx) <= LANE_WIDTH / 2 && my >= ny - sHeight && my <= ny)
				{
					existing = n;
					clickOnHead = false;
					break;
				}
			}
		}

		if (existing != null)
		{
			if (isCtrl)
			{
				if (selectedNotes.contains(existing)) selectedNotes.remove(existing);
				else selectedNotes.push(existing);
			}
			else if (!selectedNotes.contains(existing))
			{
				selectedNotes = [existing];
			}

			if (clickOnHead)
			{
				pushRecorderUndo();
				isDraggingNote = true;
				dragStartMouseGridY = Math.floor(adjustedTime / stepSize);
				dragStartMouseGridX = lane;
				dragNoteOffsets = [];
				for (sn in selectedNotes)
				{
					dragNoteOffsets.push({
						note: sn,
						origTime: sn.timeMs,
						origLane: sn.lane
					});
				}
				lastNotePlaced = null;
			}
			else
			{
				isDraggingNote = false;
				lastNotePlaced = existing;
			}
		}
		else
		{
			pushRecorderUndo();
			if (!isCtrl) selectedNotes = [];
			playUISound('noteLay', 0.6);
			var snappedTime = Math.max(0, Math.floor((adjustedTime + stepSize * 0.5) / stepSize) * stepSize);
			var newNote:RecorderNote = {
				timeMs: snappedTime,
				lane: lane,
				sustainMs: 0,
				noteType: currentNoteType,
				hitTriggered: false,
				origSubLane: lane % keyCount,
				isPlayerSide: (lane >= keyCount)
			};
			notes.push(newNote);
			invalidateNoteCache();
			lastNotePlaced = newNote;
			#if mobile
			_lastTouchPlacedNote = newNote;
			_lastTouchPlacedStamp = haxe.Timer.stamp();
			#end
			selectedNotes = [newNote];
			isDraggingNote = false;
		}
	}

	private function removeNoteAtMouse(mx:Float, my:Float, yCenter:Float, isSingleClick:Bool)
	{
		var lane = Math.floor((mx - gridXOffset) / LANE_WIDTH);
		if (lane < 0 || lane >= totalLanes) return;

		var zoomY = zoom * 0.5;
		var target:RecorderNote = null;

		for (n in notes)
		{
			if (n.lane == lane)
			{
				var ny:Float = yCenter - ((n.timeMs + offsetMs - scrollY) * zoomY);
				var nx:Float = gridXOffset + (n.lane * LANE_WIDTH) + (LANE_WIDTH / 2);
				var sHeight:Float = n.sustainMs * zoomY;

				if ((Math.abs(mx - nx) <= LANE_WIDTH / 2 + 6 && Math.abs(my - ny) <= LANE_WIDTH / 2 + 6) ||
					(sHeight > 0 && Math.abs(mx - nx) <= LANE_WIDTH / 2 && my >= ny - sHeight && my <= ny))
				{
					target = n;
					break;
				}
			}
		}

		if (target != null)
		{
			pushRecorderUndo();
			playUISound('noteErase', 0.6);
			if (isSingleClick && target.sustainMs > 0)
			{
				target.sustainMs = 0;
			}
			else
			{
				selectedNotes.remove(target);
				notes.remove(target);
			}
			invalidateNoteCache();
		}
	}

	private function getMaxSongTime():Float
	{
		if (cachedMaxSongTime > 0)
		{
			if (hasSongAudio && FlxG.sound.music != null && FlxG.sound.music.length > cachedMaxSongTime)
				cachedMaxSongTime = FlxG.sound.music.length;
			return cachedMaxSongTime;
		}
		var maxT = 10000.0;
		if (hasSongAudio && FlxG.sound.music != null && FlxG.sound.music.length > maxT)
			maxT = FlxG.sound.music.length;
		for (n in notes)
		{
			if (n.timeMs + n.sustainMs + 2000 > maxT)
				maxT = n.timeMs + n.sustainMs + 2000;
		}
		for (ev in recorderEvents)
		{
			if (ev.timeMs + 2000 > maxT)
				maxT = ev.timeMs + 2000;
		}
		cachedMaxSongTime = maxT;
		return maxT;
	}

	private function updateScrollbarFromMouse(my:Float)
	{
		var maxT:Float = getMaxSongTime();
		var ratio = FlxMath.bound(my / FlxG.height, 0, 1);
		scrollY = ratio * maxT;
	}

	// RENDERING (Fast Section-Baked FNF chessboard grid, textured sustains, notes, UI)

	private function getPooledBitmapSprite(group:FlxTypedGroup<FlxSprite>, idx:Int, bmp:openfl.display.BitmapData, alphaVal:Float, ?targetW:Int = 0, ?targetH:Int = 0):FlxSprite
	{
		while (group.members.length <= idx)
		{
			var spr = new FlxSprite().loadGraphic(bmp);
			if (targetW > 0 && targetH > 0)
			{
				spr.setGraphicSize(targetW, targetH);
				spr.updateHitbox();
			}
			else
				spr.origin.set(0, 0);
			spr.scrollFactor.set();
			spr.active = false;
			spr.cameras = [camUI];
			group.add(spr);
		}
		var s = group.members[idx];
		s.exists = true;
		s.visible = true;
		s.alpha = alphaVal;
		return s;
	}

	private inline function getPooledSectionGrid(idx:Int):FlxSprite
		return getPooledBitmapSprite(gridPool, idx, checkerSectionBmp, 0.88);

	private inline function getPooledEventGrid(idx:Int):FlxSprite
		return getPooledBitmapSprite(eventGridPool, idx, eventCheckerBmp, 0.88);

	private inline function getPooledEventIcon(idx:Int):FlxSprite
		return getPooledBitmapSprite(eventIconPool, idx, eventIconBmp, 1.0, 32, 32);

	private function getPooledSprite(group:FlxTypedGroup<FlxSprite>, idx:Int):FlxSprite
	{
		while (group.members.length <= idx)
		{
			var spr = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
			spr.origin.set(0, 0);
			spr.scrollFactor.set();
			spr.active = false;
			spr.cameras = [camUI];
			group.add(spr);
		}
		var s = group.members[idx];
		s.exists = true;
		s.visible = true;
		s.alpha = 1.0;
		return s;
	}

	private function initRecorderNoteAnims(n:Note)
	{
		if (n == null) return;
		@:privateAccess {
			n.mania = 3;
			for (d in 0...4) {
				n.noteData = d;
				if (PlayState.isPixelStage)
					n.loadPixelNoteAnims();
				else
					n.loadNoteAnims();
			}
			n.mania = curMania;
			n.noteData = -1;
		}
		n.antialiasing = !PlayState.isPixelStage && ClientPrefs.data.antialiasing;
	}

	private function rebuildPreviewNote()
	{
		var idx:Int = (previewNote != null && members != null) ? members.indexOf(previewNote) : -1;
		if (previewNote != null)
		{
			remove(previewNote, true);
			previewNote.destroy();
			previewNote = null;
		}
		previewNote = new Note(0, 0, null, false, true);
		initRecorderNoteAnims(previewNote);
		if (previewNote.rgbShader != null) previewNote.rgbShader.allowNew = false;
		previewNote.shader = getRecorderLaneShader(0);
		previewNote.setGraphicSize(LANE_WIDTH - 2, LANE_WIDTH - 2);
		previewNote.updateHitbox();
		previewNote.centerOffsets();
		previewNote.centerOrigin();
		previewNote.cameras = [camUI];
		previewNote.scrollFactor.set();
		previewNote.alpha = 0.55;
		previewNote.visible = false;
		previewNote.active = false;
		if (idx >= 0) insert(idx, previewNote);
		else add(previewNote);
	}

	private function getPooledSustainPiece(group:FlxTypedGroup<Note>, idx:Int, isEndCap:Bool):Note
	{
		while (group.members.length <= idx)
		{
			var n = new Note(0, 0, null, true, true);
			n.rgbShader.allowNew = false;
			initRecorderNoteAnims(n);
			n.origin.set(0, 0);
			n.offset.set(0, 0);
			n.scrollFactor.set();
			n.active = false;
			n.cameras = [camUI];
			group.add(n);
		}
		var note = group.members[idx];
		note.exists = true;
		note.visible = true;
		note.alpha = 0.92;
		return note;
	}

	private function getPooledNote(idx:Int):Note
	{
		while (notePool.members.length <= idx)
		{
			var n = new Note(0, 0, null, false, true);
			n.rgbShader.allowNew = false;
			initRecorderNoteAnims(n);
			n.setGraphicSize(LANE_WIDTH - 2, LANE_WIDTH - 2);
			n.updateHitbox();
			n.centerOffsets();
			n.centerOrigin();
			n.scrollFactor.set();
			n.active = false;
			n.cameras = [camUI];
			notePool.add(n);
		}
		var note = notePool.members[idx];
		note.exists = true;
		note.visible = true;
		note.alpha = 1.0;
		return note;
	}

	private function getPooledLabel(idx:Int):FlxText
	{
		while (noteLabelPool.members.length <= idx)
		{
			var t = new FlxText(0, 0, LANE_WIDTH, "", 12);
			t.setFormat(Paths.font("vcr.ttf"), 12, FlxColor.WHITE, CENTER, SHADOW, FlxColor.BLACK);
			t.scrollFactor.set();
			t.active = false;
			t.cameras = [camUI];
			noteLabelPool.add(t);
		}
		var txt = noteLabelPool.members[idx];
		txt.exists = true;
		txt.visible = true;
		return txt;
	}

	private inline function getRecorderLaneShader(laneMod:Int):flixel.graphics.tile.FlxGraphicsShader
	{
		if (ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB == true))
			return null;
		if (_laneShaders == null)
			_laneShaders = [for (d in 0...keyCount) Note.initializeGlobalRGBShader(d, curMania).shader];
		return _laneShaders[laneMod % _laneShaders.length];
	}

	private function toggleSplashes()
	{
		splashesEnabled = !splashesEnabled;
		showToast(splashesEnabled ? "Note Splashes: ON" : "Note Splashes: OFF");
	}

	private function renderGridAndNotes()
	{
		var mousePos = FlxG.mouse.getScreenPosition(camUI, _mousePosCache);
		var mx:Float = mousePos.x;
		var my:Float = mousePos.y;
		if (!_forceRenderDirty && !isPlaying && scrollY == _lastRenderScrollY && zoom == _lastRenderZoom
			&& notes.length == _lastRenderNotesLen && selectedNotes.length == _lastRenderSelLen
			&& recorderEvents.length == _lastRenderEventsLen
			&& mx == _lastRenderMouseX && my == _lastRenderMouseY && offsetMs == _lastRenderOffsetMs
			&& gridXOffset == _lastRenderGridX)
		{
			return;
		}
		_forceRenderDirty = false;
		_lastRenderScrollY = scrollY;
		_lastRenderZoom = zoom;
		_lastRenderNotesLen = notes.length;
		_lastRenderSelLen = selectedNotes.length;
		_lastRenderEventsLen = recorderEvents.length;
		_lastRenderMouseX = mx;
		_lastRenderMouseY = my;
		_lastRenderOffsetMs = offsetMs;
		_lastRenderGridX = gridXOffset;
		var yCenter = FlxG.height / 2;
		var msPerStep:Float = getMsPerStep();
		var msPerSec = msPerStep * 16.0;
		var zoomY = zoom * 0.5;
		var halfStepOffset = msPerStep * 0.5;

		var startMs:Float = scrollY - ((FlxG.height - yCenter) / zoomY) - msPerSec;
		var endMs:Float = scrollY + (yCenter / zoomY) + msPerSec;

		var evGridIdx = 0;
		var gridIdx = 0;
		var lineIdx = 0;
		var startSec = Std.int(Math.max(0, Math.floor(startMs / msPerSec)));
		var endSec = Std.int(Math.max(0, Math.ceil(endMs / msPerSec)));

		// fast section-Level chessboard rendering (Events column + 2x4 lane sections)
		for (secIdx in startSec...(endSec + 1))
		{
			var tSecStart:Float = secIdx * msPerSec - halfStepOffset;
			var tSecEnd:Float = (secIdx + 1) * msPerSec - halfStepOffset;

			var yBottom:Float = yCenter - ((tSecStart - scrollY) * zoomY);
			var yTop:Float = yCenter - ((tSecEnd - scrollY) * zoomY);
			var secH = Math.max(1.0, yBottom - yTop);

			if (yBottom < -50 || yTop > FlxG.height + 50) continue;

			var mustHit:Bool = getSectionMustHit(secIdx);
			var isGf:Bool = gfSections.exists(secIdx) ? gfSections.get(secIdx) : false;

			var oppTint:FlxColor = 0xFFFFFFFF;
			var bfTint:FlxColor = 0xFFFFFFFF;
			if (mustHit)
				bfTint = isGf ? 0xFFFFE0F5 : 0xFFE2FFE6;
			else
				oppTint = isGf ? 0xFFFFE0F5 : 0xFFF0E2FF;

			var scaleYRatio = secH / (16.0 * LANE_WIDTH);

			var evGrid = getPooledEventGrid(evGridIdx++);
			evGrid.setPosition(gridXOffset - LANE_WIDTH, yTop);
			evGrid.scale.set(1.0, scaleYRatio);

			var oppGrid = getPooledSectionGrid(gridIdx++);
			oppGrid.setPosition(gridXOffset, yTop);
			oppGrid.scale.set(1.0, scaleYRatio);
			if (oppGrid.color != oppTint) oppGrid.color = oppTint;

			var bfGrid = getPooledSectionGrid(gridIdx++);
			bfGrid.setPosition(gridXOffset + (keyCount * LANE_WIDTH), yTop);
			bfGrid.scale.set(1.0, scaleYRatio);
			if (bfGrid.color != bfTint) bfGrid.color = bfTint;

			// beat horizontal lines (4 beats per section across events + note lanes)
			for (b in 0...4)
			{
				var tBeat:Float = (secIdx * 16 + b * 4) * msPerStep - halfStepOffset;
				var yBeat:Float = yCenter - ((tBeat - scrollY) * zoomY);
				if (yBeat >= 0 && yBeat <= FlxG.height)
				{
					var hLine = getPooledSprite(gridLinePool, lineIdx++);
					hLine.setPosition(gridXOffset - LANE_WIDTH, yBeat);
					hLine.scale.set((totalLanes + 1) * LANE_WIDTH, (b == 0) ? 2 : 1);
					var lCol:FlxColor = (b == 0) ? FlxColor.BLACK : 0xFF666666;
					if (hLine.color != lCol) hLine.color = lCol;
				}
			}
		}

		// vertical lane dividers
		for (i in -1...(totalLanes + 1))
		{
			var vLine = getPooledSprite(gridLinePool, lineIdx++);
			var lineW:Int = (i == 0 || i == keyCount) ? 3 : ((i == -1 || i == totalLanes) ? 2 : 1);
			vLine.setPosition(gridXOffset + (i * LANE_WIDTH) - Std.int(lineW / 2), 0);
			vLine.scale.set(lineW, FlxG.height);
			if (vLine.color != FlxColor.BLACK) vLine.color = FlxColor.BLACK;
		}

		hideUnusedSprites(eventGridPool.members, evGridIdx);
		hideUnusedSprites(gridPool.members, gridIdx);
		hideUnusedSprites(gridLinePool.members, lineIdx);

		// ghost Note or event icon preview under mouse
		var showGhostPreview:Bool = (!isPlaying && overlayMode == NONE #if mobile && !hitboxActive && mobileEditTool == 0 #end);
		if (showGhostPreview && mx >= gridXOffset - LANE_WIDTH && mx < gridXOffset)
		{
			previewNote.visible = false;
			if (previewEventIcon != null)
			{
				var stepSize = msPerStep / snapStep;
				var timeAtY:Float = ((yCenter - my) / zoomY) + scrollY;
				var snappedTime = Math.max(0, Math.floor((timeAtY + stepSize * 0.5) / stepSize) * stepSize);
				var py:Float = yCenter - ((snappedTime - scrollY) * zoomY);
				previewEventIcon.visible = true;
				previewEventIcon.setPosition(gridXOffset - LANE_WIDTH + (LANE_WIDTH - 32) * 0.5, py - 16);
			}
		}
		else if (showGhostPreview && mx >= gridXOffset && mx < gridXOffset + totalLanes * LANE_WIDTH)
		{
			if (previewEventIcon != null) previewEventIcon.visible = false;
			var pLane = Math.floor((mx - gridXOffset) / LANE_WIDTH);
			var stepSize = msPerStep / snapStep;
			var timeAtY:Float = ((yCenter - my) / zoomY) + scrollY - offsetMs;
			var snappedTime = Math.max(0, Math.floor((timeAtY + stepSize * 0.5) / stepSize) * stepSize);
			var py:Float = yCenter - ((snappedTime + offsetMs - scrollY) * zoomY);
			var px:Float = gridXOffset + (pLane * LANE_WIDTH) + (LANE_WIDTH / 2);

			previewNote.visible = true;
			var pm = pLane % keyCount;
			var pColName:String = backend.ManiaUtil.getLaneAnimSet(curMania, pm).col;
			var pShader = getRecorderLaneShader(pm);
			if (previewNote.noteData != pm || previewNote.shader != pShader)
			{
				previewNote.noteData = pm;
				previewNote.shader = pShader;
				previewNote.animation.play(pColName + 'Scroll', true);
				previewNote.setGraphicSize(LANE_WIDTH - 2, LANE_WIDTH - 2);
				previewNote.updateHitbox();
				previewNote.centerOffsets();
				previewNote.centerOrigin();
			}
			previewNote.setPosition(px - previewNote.width / 2, py - previewNote.height / 2);
		}
		else
		{
			previewNote.visible = false;
			if (previewEventIcon != null) previewEventIcon.visible = false;
		}

		var sustainIdx = 0;
		var sustainEndIdx = 0;
		var noteIdx = 0;
		var labelIdx = 0;
		var selIdx = 0;

		var barW = LANE_WIDTH * 0.36;
		var firstVisIdx:Int = findFirstNoteIndex(startMs - maxNoteSustainMs - offsetMs - 200.0);

		for (idx in firstVisIdx...notes.length)
		{
			var n = notes[idx];
			if (n.timeMs + offsetMs > endMs + 200.0) break;

			var ny:Float = yCenter - ((n.timeMs + offsetMs - scrollY) * zoomY);
			var sHeight:Float = n.sustainMs * zoomY;

			if (ny < -100 && (ny - sHeight) < -100) continue;
			if ((ny - sHeight) > FlxG.height + 100 && ny > FlxG.height + 100) continue;

			var laneMod:Int = n.lane % keyCount;
			var laneColName:String = backend.ManiaUtil.getLaneAnimSet(curMania, laneMod).col;
			var nx:Float = gridXOffset + (n.lane * LANE_WIDTH) + (LANE_WIDTH / 2);

			// FNF sustain tail (Hold body + flipped hold end cap + wobble when stretching)
			if (sHeight > 4)
			{
				var wobble = 0.0;
				if (lastNotePlaced == n && FlxG.mouse.pressed && !isDraggingNote)
					wobble = Math.sin(haxe.Timer.stamp() * 25.0) * 4.0;

				// sustain end cap (top tip of sustain)
				var endSpr = getPooledSustainPiece(sustainEndPool, sustainEndIdx++, true);
				var targetShader = getRecorderLaneShader(laneMod);
				if (endSpr.noteData != laneMod || endSpr.shader != targetShader)
				{
					endSpr.noteData = laneMod;
					endSpr.shader = targetShader;
					endSpr.animation.play(laneColName + 'holdend', true);
					endSpr.flipY = true;
				}
				var endScaleX = barW / Math.max(1.0, endSpr.frameWidth);
				var endH = Math.min(sHeight, endSpr.frameHeight * endScaleX);
				var endScaleY = endH / Math.max(1.0, endSpr.frameHeight);
				endSpr.scale.set(endScaleX, endScaleY);
				endSpr.setPosition(nx + wobble - (barW * 0.5), ny - sHeight);

				// sustain hold body (between note center ny and top end cap)
				var bodyH = sHeight - endH + 4.0;
				if (bodyH > 2.0)
				{
					var susSpr = getPooledSustainPiece(sustainPool, sustainIdx++, false);
					if (susSpr.noteData != laneMod || susSpr.shader != targetShader)
					{
						susSpr.noteData = laneMod;
						susSpr.shader = targetShader;
						susSpr.animation.play(laneColName + 'hold', true);
						susSpr.flipY = false;
					}
					var bodyScaleX = barW / Math.max(1.0, susSpr.frameWidth);
					var bodyScaleY = bodyH / Math.max(1.0, susSpr.frameHeight);
					susSpr.scale.set(bodyScaleX, bodyScaleY);
					susSpr.setPosition(nx + (wobble * 0.5) - (barW * 0.5), ny - bodyH);
				}
			}

			// Note head (Native FNF Note sprite)
			var noteSpr = getPooledNote(noteIdx++);
			var noteShader = getRecorderLaneShader(laneMod);
			if (noteSpr.noteData != laneMod || noteSpr.shader != noteShader)
			{
				noteSpr.noteData = laneMod;
				noteSpr.shader = noteShader;
				noteSpr.animation.play(laneColName + 'Scroll', true);
			}
			noteSpr.setPosition(nx - noteSpr.width / 2, ny - noteSpr.height / 2);

			// selection box
			if (selectedNotes.length > 0 && selectedNotes.contains(n))
			{
				var selSpr = getPooledSprite(selectionPool, selIdx++);
				var topY:Float = (sHeight > 0) ? (ny - sHeight) : (ny - LANE_WIDTH / 2);
				var totalH:Float = (sHeight > 0) ? (sHeight + LANE_WIDTH / 2) : LANE_WIDTH;
				selSpr.setPosition(nx - LANE_WIDTH / 2, topY);
				selSpr.scale.set(LANE_WIDTH, Math.ceil(totalH));
				if (selSpr.color != 0xFF00FF66) selSpr.color = 0xFF00FF66;
				selSpr.alpha = 0.35;
			}

			// Note type badge
			if (n.noteType != null && n.noteType.length > 0)
			{
				var lbl = getPooledLabel(labelIdx++);
				var shortTxt = n.noteType.length > 3 ? n.noteType.substr(0, 3).toUpperCase() : n.noteType;
				if (lbl.text != shortTxt) lbl.text = shortTxt;
				lbl.setPosition(nx - LANE_WIDTH / 2, ny - 8);
			}
		}

		var evIconIdx = 0;
		for (ev in recorderEvents)
		{
			if (ev.timeMs + offsetMs > endMs + 200.0) break;
			if (ev.timeMs + offsetMs < startMs - 200.0) continue;

			var ey:Float = yCenter - ((ev.timeMs + offsetMs - scrollY) * zoomY);
			if (ey < -100 || ey > FlxG.height + 100) continue;

			var evX:Float = gridXOffset - LANE_WIDTH;
			var evSpr = getPooledEventIcon(evIconIdx++);
			evSpr.setPosition(evX + (LANE_WIDTH - 32) * 0.5, ey - 16);

			if (selectedEventNote == ev)
			{
				var selSpr = getPooledSprite(selectionPool, selIdx++);
				selSpr.setPosition(evX, ey - LANE_WIDTH / 2);
				selSpr.scale.set(LANE_WIDTH, LANE_WIDTH);
				if (selSpr.color != 0xFFFFCC00) selSpr.color = 0xFFFFCC00;
				selSpr.alpha = 0.40;
			}

			var evTag:String = (ev.events.length > 1)
				? ('x' + ev.events.length)
				: (ev.events.length == 1 && ev.events[0][0].length > 0
					? (ev.events[0][0].length > 4 ? ev.events[0][0].substr(0, 4).toUpperCase() : ev.events[0][0].toUpperCase())
					: 'EV');
			var evLbl = getPooledLabel(labelIdx++);
			if (evLbl.text != evTag) evLbl.text = evTag;
			evLbl.setPosition(evX, ey + 6);
		}

		hideUnusedSprites(eventIconPool.members, evIconIdx);
		hideUnusedSprites(sustainPool.members, sustainIdx);
		hideUnusedSprites(sustainEndPool.members, sustainEndIdx);
		hideUnusedSprites(notePool.members, noteIdx);
		hideUnusedSprites(selectionPool.members, selIdx);
		hideUnusedSprites(noteLabelPool.members, labelIdx);
	}

	private function hideUnusedSprites<T:flixel.FlxBasic>(members:Array<T>, startIdx:Int)
	{
		for (i in startIdx...members.length)
		{
			var m = members[i];
			if (m == null || !m.exists) break;
			m.exists = false;
			m.visible = false;
		}
	}

	private function updateLeftPanelUI(elapsed:Float)
	{
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var mustHit:Bool = getSectionMustHit(secIdx);
		var isGf:Bool = gfSections.exists(secIdx) ? gfSections.get(secIdx) : false;

		if (useMiuix)
		{
			timeTextThrottle += elapsed;
			if (!isPlaying || timeTextThrottle >= 0.08)
			{
				timeTextThrottle = 0.0;
				var mStr:String = FlxStringUtil.formatTime(Math.max(0, scrollY / 1000), true);
				if (timeText != null && timeText.text != mStr)
					timeText.text = mStr;
			}

			if (miuixSongTitleTxt != null && miuixSongTitleTxt.text != SONG.song)
				miuixSongTitleTxt.text = SONG.song;
			var subStr = '${SONG.bpm} BPM • Speed ${SONG.speed}x • ${notes.length} notes';
			if (miuixSongSubTxt != null && miuixSongSubTxt.text != subStr)
				miuixSongSubTxt.text = subStr;
			var secStr = 'Sec $secIdx • ${isGf ? "GF" : (mustHit ? "BF" : "DAD")} • ${keyCount}K';
			if (miuixSecChipTxt != null && miuixSecChipTxt.text != secStr)
				miuixSecChipTxt.text = secStr;
			var snapStr = 'Snap 1/${snapStep * 16}';
			if (miuixSnapChipTxt != null && miuixSnapChipTxt.text != snapStr)
				miuixSnapChipTxt.text = snapStr;
			var zoomStr = 'Zoom ${zoom}x';
			if (miuixZoomChipTxt != null && miuixZoomChipTxt.text != zoomStr)
				miuixZoomChipTxt.text = zoomStr;

			if (miuixSegOppBg != null) miuixSegOppBg.visible = (activeSide == 0);
			if (miuixSegBfBg != null) miuixSegBfBg.visible = (activeSide == 1);
			if (miuixSegOppTxt != null)
			{
				var oppC:FlxColor = (activeSide == 0) ? 0xFFFFFFFF : 0xFF8C8C94;
				if (miuixSegOppTxt.color != oppC) miuixSegOppTxt.color = oppC;
			}
			if (miuixSegBfTxt != null)
			{
				var bfC:FlxColor = (activeSide == 1) ? 0xFFFFFFFF : 0xFF8C8C94;
				if (miuixSegBfTxt.color != bfC) miuixSegBfTxt.color = bfC;
			}

			for (sw in miuixSwitches)
			{
				var targetState:Bool = sw.state;
				if (sw.id == "stage_bg") targetState = showStageBg;
				else if (sw.id == "must_hit") targetState = mustHit;
				else if (sw.id == "gf_sec") targetState = isGf;
				else if (sw.id == "lock_lane") targetState = lanesLocked;
				else if (sw.id == "splashes") targetState = splashesEnabled;

				if (targetState != sw.state)
				{
					sw.state = targetState;
					sw.track.color = targetState ? 0xFF277AF7 : 0xFF434343;
					var targetKnobX:Float = sw.track.x + (targetState ? 20 : 3);
					FlxTween.cancelTweensOf(sw.knob);
					FlxTween.tween(sw.knob, {x: targetKnobX}, 0.14, {ease: FlxEase.quadOut});
				}
			}

			var mInfo = 'Offset: ${Std.int(offsetMs)} ms  |  Stage: ${showStageBg ? SONG.stage : "OFF"}\nNote: ${currentNoteType == "" ? "Normal" : currentNoteType}  |  Keys: $keyBindNames ($sideSwitchKeyStr)';
			if (infoText.text != mInfo) infoText.text = mInfo;

			var mCtrls =
				'L-Click: Place/Drag  •  R-Click: Erase\n' +
				'Stage Drag: Move Chars / Stage (R: Reset)\n' +
				'SHIFT+Wheel: Scale Char / Zoom Stage\n' +
				'3-6: Snap  •  Z/X: Grid Zoom  •  1/2: Offset\n' +
				'+/-: BPM  •  B: Stage BG  •  F11: Chart Editor\n' +
				'ENTER: Test Play  •  ESC: Exit';
			if (controlsText.text != mCtrls) controlsText.text = mCtrls;

			var playLbl = isPlaying ? "Pause" : "Play";
			if (miuixPlayBtnTxt != null && miuixPlayBtnTxt.text != playLbl)
				miuixPlayBtnTxt.text = playLbl;
		}
		else
		{
			timeTextThrottle += elapsed;
			if (!isPlaying || timeTextThrottle >= 0.08)
			{
				timeTextThrottle = 0.0;
				var newTimeStr = 'Time: ${Std.int(scrollY)} ms (${FlxStringUtil.formatTime(Math.max(0, scrollY / 1000), true)})';
				if (timeText != null && timeText.text != newTimeStr)
					timeText.text = newTimeStr;
			}

			var newInfo =
				'Version: $APP_VERSION\n' +
				'Song: ${SONG.song} (${SONG.bpm} BPM)\n' +
				'Offset: ${Std.int(offsetMs)} ms | Sec: $secIdx\n' +
				'Notes: ${notes.length} | Focus: ${isGf ? "GF" : (mustHit ? "BF" : "DAD")}\n' +
				'Snap: 1/${snapStep * 16} | Zoom: ${zoom}x\n' +
				'Speed: ${SONG.speed} | Stage: ${showStageBg ? SONG.stage : "OFF"}\n' +
				'Side: ${activeSide == 1 ? "BF (Player)" : "OPP (Dad)"}\n' +
				'Note: ${currentNoteType == "" ? "Normal" : currentNoteType}\n' +
				'Keys: $keyBindNames (Switch: $sideSwitchKeyStr)';
			if (infoText.text != newInfo)
				infoText.text = newInfo;

			var newCtrls =
				'SPACE: Play/Pause | ENTER: Test Song\n' +
				'$keyBindNames: Record Notes | $sideSwitchKeyStr: Switch Side\n' +
				'L-Click: Place/Drag | R-Click: Erase\n' +
				'Stage L-Drag: Move Chars / Stage (R: Reset)\n' +
				'SHIFT+Wheel: Scale Char / Zoom Stage\n' +
				'3,4,5,6: Snap 1/16..1/128 | Z,X: Grid Zoom\n' +
				'1,2: Offset | +/-: BPM | B: Stage BG\n' +
				'F11: Back to Chart Editor | ESC: Exit';
			if (controlsText.text != newCtrls)
				controlsText.text = newCtrls;

			// update dynamic button labels only when changed
			for (i in 0...dawButtons.length)
			{
				var targetLbl:String = null;
				if (dawButtons[i].id == "lock_lane")
					targetLbl = lanesLocked ? "UNLOCK LANE" : "LOCK LANE";
				else if (dawButtons[i].id == "must_hit")
					targetLbl = mustHit ? "MUST HIT: BF" : "MUST HIT: OPP";
				else if (dawButtons[i].id == "gf_sec")
					targetLbl = isGf ? "GF SEC: ON" : "GF SEC: OFF";
				else if (dawButtons[i].id == "stage_bg")
					targetLbl = showStageBg ? "STAGE BG: ON" : "STAGE BG: OFF";
				else if (dawButtons[i].id == "splashes")
					targetLbl = splashesEnabled ? "SPLASHES: ON" : "SPLASHES: OFF";

				if (targetLbl != null && dawBtnTexts[i].text != targetLbl)
					dawBtnTexts[i].text = targetLbl;
			}
		}

		var maxT:Float = getMaxSongTime();
		if (maxT > 0)
		{
			var visibleRatio = Math.min(1.0, 5000.0 / maxT);
			var thumbH = Std.int(Math.max(40, FlxG.height * visibleRatio));
			var thumbY = FlxMath.bound((scrollY / maxT) * (FlxG.height - thumbH), 0, FlxG.height - thumbH);
			scrollbarThumb.y = thumbY;
			scrollbarThumb.scale.set(SCROLLBAR_WIDTH - 4, thumbH);
		}
	}

	// daw button actions & overlays

	private function newChartFile()
	{
		setPlayingState(false);
		notes = [];
		selectedNotes = [];
		recorderEvents = [];
		selectedEventNote = null;
		curEventSelected = 0;
		sectionMustHit.clear();
		gfSections.clear();
		invalidateNoteCache();
		scrollY = 0;
		SONG.song = "New Song";
		SONG.bpm = 120.0;
		Conductor.bpm = SONG.bpm;
		syncToSwagSong();
		showToast("Created new blank chart.");
	}

	private function openChartDialog()
	{
		if (!fileDialog.completed) return;
		setPlayingState(false);
		fileDialog.open(null, 'Open Psych Engine Chart JSON', [new FileFilter('JSON Chart (*.json)', '*.json')], function()
		{
			try
			{
				var filePath = fileDialog.path.replace('\\', '/');
				var loadedChart:SwagSong = Song.parseJSON(fileDialog.data, filePath.substr(filePath.lastIndexOf('/') + 1));
				if (loadedChart != null)
				{
					var wasPixel:Bool = PlayState.isPixelStage;
					SONG = loadedChart;
					PlayState.SONG = SONG;
					Song.chartPath = filePath;
					var inf = Song.inferContextFromChartPath(filePath);
					if (inf.songSlug != null) Song.loadedSongName = inf.songSlug;
					if (inf.modDir != null)
					{
						Mods.currentModDirectory = inf.modDir;
						states.editors.ChartingState.audioFallbackMod = inf.modDir;
					}
					Conductor.mapBPMChanges(SONG);
					Conductor.bpm = SONG.bpm;
					offsetMs = Reflect.hasField(SONG, 'offset') ? SONG.offset : 0.0;
					scrollY = 0;
					buildStageBackground();
					importFromSwagSong(SONG);
					if (wasPixel != PlayState.isPixelStage)
					{
						rebuildPreviewNote();
						syncManiaMetricsFromSong(true);
					}
					createCharacters();
					loadAudio();
					showToast("Loaded chart: " + SONG.song);
				}
			}
			catch (e:Dynamic)
			{
				showToast("Error loading JSON chart!", ACCENT_DANGER);
			}
		});
	}

	private function saveChartDialog()
	{
		if (!fileDialog.completed) return;
		setPlayingState(false);
		syncToSwagSong();

		var jsonToSave:Dynamic = {
			song: Reflect.copy(SONG)
		};
		var dataStr:String = PsychJsonPrinter.print(jsonToSave, ['eventLengths', 'sectionNotes', 'events']);
		var defaultFile = Paths.formatToSongPath(SONG.song) + '.json';
		if (Song.chartPath != null && Song.chartPath.length > 0)
		{
			var normPath = Song.chartPath.replace('\\', '/');
			var slashIdx:Int = normPath.lastIndexOf('/');
			defaultFile = (slashIdx >= 0) ? normPath.substr(slashIdx + 1) : normPath;
		}
		saveRecorderRollingBackup();

		fileDialog.save(defaultFile, dataStr, function()
		{
			Song.chartPath = fileDialog.path.replace('\\', '/');
			_recorderDirty = false;
			showToast("Saved chart to: " + Song.chartPath);
		}, null, function()
		{
			showToast("Error saving chart!", ACCENT_DANGER);
		});
	}

	private function swapCurrentSection()
	{
		pushRecorderUndo();
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var bounds = getSectionTimeBounds(secIdx);
		var secStart:Float = bounds.start;
		var secEnd:Float = bounds.end;

		for (n in notes)
		{
			if (n.timeMs >= secStart && n.timeMs < secEnd)
			{
				n.lane = (n.lane + keyCount) % totalLanes;
				n.isPlayerSide = (n.lane >= keyCount);
			}
		}
		sectionMustHit.set(secIdx, !getSectionMustHit(secIdx));
		invalidateNoteCache();
		showToast('Swapped Section $secIdx');
	}

	private function swapAllNotes()
	{
		pushRecorderUndo();
		for (n in notes)
		{
			n.lane = (n.lane + keyCount) % totalLanes;
			n.isPlayerSide = (n.lane >= keyCount);
		}
		for (k in sectionMustHit.keys())
			sectionMustHit.set(k, !sectionMustHit.get(k));
		invalidateNoteCache();
		showToast("Swapped all lanes in chart!");
	}

	private function clearCurrentSection()
	{
		pushRecorderUndo();
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var bounds = getSectionTimeBounds(secIdx);
		var secStart:Float = bounds.start;
		var secEnd:Float = bounds.end;

		notes = notes.filter(function(n) return !(n.timeMs >= secStart && n.timeMs < secEnd));
		selectedNotes = [];
		recorderEvents = recorderEvents.filter(function(ev) return !(ev.timeMs >= secStart && ev.timeMs < secEnd));
		if (selectedEventNote != null && !recorderEvents.contains(selectedEventNote))
			selectedEventNote = null;
		invalidateNoteCache();
		showToast('Cleared Section $secIdx', ACCENT_DANGER);
	}

	private function clearAllNotes()
	{
		pushRecorderUndo();
		notes = [];
		selectedNotes = [];
		recorderEvents = [];
		selectedEventNote = null;
		curEventSelected = 0;
		invalidateNoteCache();
		showToast("Cleared entire chart!", ACCENT_DANGER);
	}

	private function toggleMustHitSection()
	{
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var nextVal = !getSectionMustHit(secIdx);
		sectionMustHit.set(secIdx, nextVal);
		invalidateNoteCache();
		showToast('Section $secIdx Focus: ' + (nextVal ? "BOYFRIEND" : "OPPONENT"));
	}

	private function toggleGfSection()
	{
		var secIdx:Int = getSectionIndexAtTime(scrollY);
		var nextVal = !(gfSections.exists(secIdx) ? gfSections.get(secIdx) : false);
		gfSections.set(secIdx, nextVal);
		showToast('Section $secIdx GF Sing: ' + (nextVal ? "ON" : "OFF"));
	}

	private function toggleLockLanes()
	{
		lanesLocked = !lanesLocked;
		showToast(lanesLocked ? "Lanes Locked" : "Lanes Unlocked (Drag Strumline horizontally)");
	}

	private function resetCharPositions()
	{
		if (stageOffset.x != 0 || stageOffset.y != 0)
			moveStageByDelta(-stageOffset.x, -stageOffset.y);
		stageOffset.set(0, 0);
		createCharacters();
		showToast("Reset character & stage positions to stage defaults.");
	}

	private function toggleStageBg()
	{
		showStageBg = !showStageBg;
		if (stageBgGroup != null)
			stageBgGroup.visible = showStageBg;
		showToast(showStageBg ? 'Stage Background: ON (${SONG.stage})' : 'Stage Background: HIDDEN');
	}

	private function cycleStage()
	{
		var stages:Array<String> = [
			'stage', 'stageErect',
			'spooky', 'spookyErect',
			'philly', 'phillyErect',
			'limo', 'limoErect',
			'mall', 'mallErect', 'mallEvil',
			'school', 'schoolErect', 'schoolEvil', 'schoolEvilErect',
			'tank', 'tankErect',
			'phillyStreets', 'phillyStreetsErect', 'phillyBlazin',
			'sserafim'
		];
		var wasPixel:Bool = PlayState.isPixelStage;
		var nextIdx:Int = (stages.indexOf(SONG.stage) + 1) % stages.length;
		SONG.stage = stages[nextIdx];
		showStageBg = true;
		buildStageBackground();
		if (wasPixel != PlayState.isPixelStage)
		{
			rebuildPreviewNote();
			syncManiaMetricsFromSong(true);
		}
		createCharacters();
		showToast("Stage: " + SONG.stage);
	}

	private function switchToGridEditor()
	{
		setPlayingState(false);
		saveRecorderRollingBackup();
		syncToSwagSong();
		Conductor.songPosition = Math.max(0.0, scrollY);
		MusicBeatState.switchState(new ChartingState(false));
	}

	private function testInPlayState()
	{
		setPlayingState(false);
		saveRecorderRollingBackup();
		syncToSwagSong();
		savedPlaytestTime = Math.max(0.0, scrollY);
		savedPlaytestSong = (SONG != null && SONG.song != null) ? Paths.formatToSongPath(SONG.song) : null;
		PlayState.chartingMode = true;
		PlayState.fromChartRecorder = true;
		StageData.loadDirectory(PlayState.SONG);
		LoadingState.loadAndSwitchState(new PlayState());
	}

	private function exitToMenu()
	{
		setPlayingState(false);
		saveRecorderRollingBackup();
		syncToSwagSong();
		savedPlaytestTime = null;
		savedPlaytestSong = null;
		FlxG.sound.playMusic(Paths.music('freakyMenu'));
		MusicBeatState.switchState(new MasterEditorMenu());
	}

	// INTERACTIVE OVERLAYS (Confirm, Note type, Character select, hitsounds, keybinds)

	private function askConfirm(question:String, callback:Void->Void)
	{
		overlayMode = CONFIRM;
		confirmCallback = callback;
		overlayGroup.visible = overlayGroup.active = true;
		overlayBorder.color = ACCENT_DANGER;
		overlayTitle.text = "CONFIRM ACTION";
		overlayBody.text = '\n$question\n\n\n[ENTER / Y]  YES, PROCEED\n\n[ESC / N]    NO, CANCEL';
	}

	private function openNoteTypeOverlay()
	{
		overlayMode = NOTE_TYPE;
		overlayGroup.visible = overlayGroup.active = true;
		overlayBorder.color = ACCENT_EDIT;
		overlayTitle.text = "SELECT NOTE TYPE";
		refreshNoteTypeOverlayText();
	}

	private function refreshNoteTypeOverlayText()
	{
		var lines = "Use [UP / DOWN] or [1..9] to select, [ENTER / ESC] to close:\n\n";
		for (i in 0...availableNoteTypes.length)
		{
			var nt = availableNoteTypes[i];
			var name = (nt == "") ? "0. Normal Note" : '$i. $nt';
			var marker = (nt == currentNoteType) ? "  >> " : "     ";
			lines += '$marker$name\n';
		}
		overlayBody.text = lines;
	}

	private function openCharSelectOverlay()
	{
		overlayMode = CHAR_SELECT;
		overlayGroup.visible = overlayGroup.active = true;
		overlayBorder.color = ACCENT_CHAR;
		overlayTitle.text = "CHANGE CHARACTERS";
		refreshCharSelectOverlayText();
	}

	private function refreshCharSelectOverlayText()
	{
		overlayBody.text =
			'Current Characters:\n' +
			'  [1] Player (BF):    ${SONG.player1}\n' +
			'  [2] Opponent (DAD): ${SONG.player2}\n' +
			'  [3] Girlfriend:     ${SONG.gfVersion}\n\n' +
			'Editing Role: ${charSelectRole.toUpperCase()} (Press 1, 2, or 3 to pick role)\n' +
			'Press [LEFT / RIGHT] to cycle character (${characterList.length} available)\n\n' +
			'Press [ENTER / ESC] to apply & close.';
	}

	private function openHitsoundsOverlay()
	{
		overlayMode = HITSOUNDS;
		overlayGroup.visible = overlayGroup.active = true;
		overlayBorder.color = ACCENT_AUDIO;
		overlayTitle.text = "HITSOUNDS CONFIG";
		refreshHitsoundsOverlayText();
	}

	private function refreshHitsoundsOverlayText()
	{
		var pct = Std.int(Math.round(hitVol * 100));
		overlayBody.text =
			'\nHitsound Volume: $pct%   (Use [LEFT / RIGHT] to adjust)\n\n' +
			'[P] Player Hitsounds:   ${hitPlayerEnabled ? "ENABLED" : "DISABLED"}\n\n' +
			'[O] Opponent Hitsounds: ${hitOpponentEnabled ? "ENABLED" : "DISABLED"}\n\n' +
			'[S] Note Splashes:      ${splashesEnabled ? "ENABLED" : "DISABLED"}\n\n\n' +
			'Press [ENTER / ESC] to close.';
	}

	private function openKeybindsOverlay()
	{
		overlayMode = KEYBINDS;
		keybindStep = 0;
		keybindTempKeys = [];
		keybindTempNames = "";
		overlayGroup.visible = overlayGroup.active = true;
		overlayBorder.color = ACCENT_EDIT;
		overlayTitle.text = "CONFIGURE KEYBINDS";
		refreshKeybindsOverlayText();
	}

	private function refreshKeybindsOverlayText()
	{
		if (keybindStep < keyCount)
		{
			var laneLbl:String = backend.ManiaUtil.getLaneLabel(curMania, keybindStep);
			overlayBody.text =
				'\nPress key for: $laneLbl (Lane ${keybindStep + 1} / $keyCount)\n\n' +
				'Assigned so far: $keybindTempNames\n\n\n' +
				'Press [ESC] to cancel.';
		}
		else
		{
			overlayBody.text =
				'\nNote Keys: $keybindTempNames\n\n' +
				'Press [ENTER] to save or [ESC] to cancel.';
		}
	}

	private function handleOverlayInput()
	{
		var mousePos = FlxG.mouse.getScreenPosition(camUI, _mousePosCache);
		var mx = mousePos.x;
		var my = mousePos.y;
		var onBtn:Bool = (overlayBtnYes != null && mx >= overlayBtnYes.x && mx <= overlayBtnYes.x + overlayBtnYes.width && my >= overlayBtnYes.y && my <= overlayBtnYes.y + overlayBtnYes.height)
			|| (overlayBtnNo != null && mx >= overlayBtnNo.x && mx <= overlayBtnNo.x + overlayBtnNo.width && my >= overlayBtnNo.y && my <= overlayBtnNo.y + overlayBtnNo.height);
		var backPressed:Bool = FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end;

		switch (overlayMode)
		{
			case CONFIRM:
				if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.Y)
				{
					closeOverlayFromButton(true);
				}
				else if (backPressed || FlxG.keys.justPressed.N)
				{
					closeOverlayFromButton(false);
				}

			case NOTE_TYPE:
				var idx = availableNoteTypes.indexOf(currentNoteType);
				var touchDelta:Int = (FlxG.mouse.justPressed && !onBtn && overlayBox != null && mx >= overlayBox.x && mx <= overlayBox.x + overlayBox.width && my >= overlayBox.y + 50 && my < overlayBox.y + 290)
					? ((mx < overlayBox.x + overlayBox.width * 0.5) ? -1 : 1) : 0;
				if (FlxG.keys.justPressed.UP || touchDelta < 0)
				{
					idx = (idx - 1 + availableNoteTypes.length) % availableNoteTypes.length;
					currentNoteType = availableNoteTypes[idx];
					refreshNoteTypeOverlayText();
				}
				else if (FlxG.keys.justPressed.DOWN || touchDelta > 0)
				{
					idx = (idx + 1) % availableNoteTypes.length;
					currentNoteType = availableNoteTypes[idx];
					refreshNoteTypeOverlayText();
				}
				else if (FlxG.keys.justPressed.ENTER || backPressed)
				{
					closeOverlayFromButton(true);
				}

			case CHAR_SELECT:
				if (FlxG.keys.justPressed.ONE) { charSelectRole = "bf"; refreshCharSelectOverlayText(); }
				if (FlxG.keys.justPressed.TWO) { charSelectRole = "dad"; refreshCharSelectOverlayText(); }
				if (FlxG.keys.justPressed.THREE) { charSelectRole = "gf"; refreshCharSelectOverlayText(); }

				var delta = 0;
				if (FlxG.keys.justPressed.LEFT) delta = -1;
				else if (FlxG.keys.justPressed.RIGHT) delta = 1;
				else if (FlxG.mouse.justPressed && !onBtn && overlayBox != null && mx >= overlayBox.x && mx <= overlayBox.x + overlayBox.width && my >= overlayBox.y + 50 && my < overlayBox.y + 290)
				{
					if (my < overlayBox.y + 150)
					{
						charSelectRole = (charSelectRole == "bf") ? "dad" : ((charSelectRole == "dad") ? "gf" : "bf");
						refreshCharSelectOverlayText();
					}
					else
					{
						delta = (mx < overlayBox.x + overlayBox.width * 0.5) ? -1 : 1;
					}
				}

				if (delta != 0)
				{
					var curName:String = (charSelectRole == "bf") ? SONG.player1 : ((charSelectRole == "dad") ? SONG.player2 : SONG.gfVersion);
					var cIdx:Int = characterList.indexOf(curName);
					if (cIdx < 0) cIdx = 0;
					cIdx = (cIdx + delta + characterList.length) % characterList.length;
					var nextChar = characterList[cIdx];

					if (charSelectRole == "bf") SONG.player1 = nextChar;
					else if (charSelectRole == "dad") SONG.player2 = nextChar;
					else SONG.gfVersion = nextChar;

					refreshCharSelectOverlayText();
				}
				if (FlxG.keys.justPressed.ENTER || backPressed)
				{
					closeOverlayFromButton(true);
				}

			case HITSOUNDS:
				var touchY:Float = (FlxG.mouse.justPressed && !onBtn && overlayBox != null && mx >= overlayBox.x && mx <= overlayBox.x + overlayBox.width && my >= overlayBox.y + 50 && my < overlayBox.y + 290) ? (my - overlayBox.y) : -1;
				if (FlxG.keys.justPressed.LEFT || (touchY >= 50 && touchY < 120 && mx < overlayBox.x + overlayBox.width * 0.5))
				{
					hitVol = FlxMath.roundDecimal(Math.max(0.0, hitVol - 0.1), 1);
					playUISound('hitNotePlayer', hitVol);
					refreshHitsoundsOverlayText();
				}
				else if (FlxG.keys.justPressed.RIGHT || (touchY >= 50 && touchY < 120 && mx >= overlayBox.x + overlayBox.width * 0.5))
				{
					hitVol = FlxMath.roundDecimal(Math.min(1.0, hitVol + 0.1), 1);
					playUISound('hitNotePlayer', hitVol);
					refreshHitsoundsOverlayText();
				}
				else if (FlxG.keys.justPressed.P || (touchY >= 120 && touchY < 170))
				{
					hitPlayerEnabled = !hitPlayerEnabled;
					refreshHitsoundsOverlayText();
				}
				else if (FlxG.keys.justPressed.O || (touchY >= 170 && touchY < 220))
				{
					hitOpponentEnabled = !hitOpponentEnabled;
					refreshHitsoundsOverlayText();
				}
				else if (FlxG.keys.justPressed.S || (touchY >= 220 && touchY < 290))
				{
					toggleSplashes();
					refreshHitsoundsOverlayText();
				}
				else if (FlxG.keys.justPressed.ENTER || backPressed)
				{
					closeOverlayFromButton(true);
				}

			case KEYBINDS:
				if (backPressed)
				{
					closeOverlayFromButton(false);
					return;
				}
				if (keybindStep < keyCount)
				{
					var firstKey:FlxKey = FlxG.keys.firstJustPressed();
					if (firstKey != NONE && firstKey != ESCAPE && firstKey != ENTER && !keybindTempKeys.contains(firstKey))
					{
						keybindTempKeys.push(firstKey);
						keybindTempNames += firstKey.toString() + (keybindStep < keyCount - 1 ? "," : "");
						keybindStep++;
						refreshKeybindsOverlayText();
					}
				}
				else if (FlxG.keys.justPressed.ENTER)
				{
					keyBinds = keybindTempKeys.copy();
					keyBindNames = keybindTempNames;
					closeOverlayFromButton(false);
					showToast("Updated keybinds: " + keyBindNames);
				}

			case EVENT_EDIT:
				if (backPressed)
				{
					if (backend.ui.PsychUIInputText.focusOn != null)
					{
						if (evDropDown != null) evDropDown.showDropDown(false);
						backend.ui.PsychUIInputText.focusOn = null;
					}
					else
					{
						closeOverlayFromButton(true);
					}
				}

			default:
				closeOverlayFromButton(false);
		}
	}

	override public function destroy()
	{
		clearCharacterCaches();
		if (vocals != null) { vocals.stop(); vocals.destroy(); vocals = null; }
		if (opponentVocals != null) { opponentVocals.stop(); opponentVocals.destroy(); opponentVocals = null; }
		if (checkerSectionBmp != null) { try { checkerSectionBmp.dispose(); } catch (_:Dynamic) {} checkerSectionBmp = null; }
		if (eventCheckerBmp != null) { try { eventCheckerBmp.dispose(); } catch (_:Dynamic) {} eventCheckerBmp = null; }
		if (eventIconBmp != null) { try { eventIconBmp.dispose(); } catch (_:Dynamic) {} eventIconBmp = null; }
		backend.ui.PsychUIInputText.focusOn = null;
		if (fileDialog != null) fileDialog.destroy();
		if (Main.fpsVar != null) Main.fpsVar.visible = ClientPrefs.data.showFPS;
		super.destroy();
	}
}
