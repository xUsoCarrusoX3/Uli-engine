package states.editors;

import backend.Conductor;
import backend.Difficulty;
import backend.ManiaUtil;
import backend.Mods;
import backend.Paths;
import backend.Song;
import backend.Song.SwagSong;
import backend.StageData;
import backend.StageData.StageFile;
import backend.WidescreenUtil;
import backend.modchart.ModchartData;
import backend.modchart.ModchartData.ModchartProject;
import backend.modchart.ModchartEasing;
import backend.modchart.ModchartLuaExporter;
import backend.modchart.ModchartRuntime;
import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.sound.FlxSound;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import objects.Character;
import objects.Note;
import objects.StrumNote;
import states.FreeplayCategoryState;
import states.FreeplayState;
import states.PlayState;
import states.editors.content.StageBaseTemplates;
import states.editors.modchart.ModchartInspector;
import states.editors.modchart.ModchartTimeline;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

typedef ModchartEditorContext = {
	var fromPlayState:Bool;
	var song:SwagSong;
	var songName:String;
	var difficulty:String;
	var modDir:String;
	var startBeat:Float;
	var existingProject:ModchartProject;
}

typedef PreviewNoteData = {
	var time:Float;
	var lane:Int;
	var mustPress:Bool;
	var sustainLen:Float;
	var gfNote:Bool;
}

typedef TopBarBtn = {
	var id:String;
	var bg:FlxSprite;
	var txt:FlxText;
}

@:access(flixel.FlxCamera)
class ModchartEditorState extends MusicBeatState
{
	public static inline final DEFAULT_EXPORT_MOD:String = 'MyModcharts';
	public static var pendingPickerReturnCtx:ModchartEditorContext = null;

	var _initCtx:ModchartEditorContext = null;

	// cameras: backdrop -> world/stage -> HUD/strums/notes -> editor UI chrome
	var camBackdrop:FlxCamera;
	var camViewportGame:FlxCamera;
	var camViewportHUD:FlxCamera;
	var camUI:FlxCamera;
	var camFollow:FlxObject;

	// viewport sub-window geometry (scaled 16:9 so UI never covers strums or notes)
	var viewX:Int = 0;
	var viewY:Int = 44;
	var viewW:Int = 960;
	var viewH:Int = 540;
	var viewScale:Float = 0.75;
	var viewBorderTop:FlxSprite;
	var viewBorderBot:FlxSprite;
	var viewBorderLeft:FlxSprite;
	var viewBorderRight:FlxSprite;

	// song & chart data
	var curSong:SwagSong = null;
	var curSongName:String = '';
	var curDifficulty:String = 'hard';
	var curModDir:String = '';
	var curMania:Int = 3;
	var curStageName:String = 'stage';
	var defaultStageZoom:Float = 0.9;
	var previewDownScroll:Bool = false;
	var previewMiddleScroll:Bool = false;
	var showStageBg:Bool = true;
	var botplayPreview:Bool = true;
	var hideEditorChrome:Bool = false;
	var inspectorOpen:Bool = true;
	var topBarH:Int = #if mobile 46 #else 40 #end;
	var maxSustainMs:Float = 0.0;
	var _susPtsX:Array<Float> = [];
	var _susPtsY:Array<Float> = [];
	var sectionCamData:Array<{startMs:Float, endMs:Float, mustHit:Bool, gfSection:Bool}> = [];
	var dadCamPos:Array<Float> = [450, 400];
	var bfCamPos:Array<Float> = [820, 440];
	var gfCamPos:Array<Float> = [640, 380];

	// audio preview
	var instSound:FlxSound = null;
	var vocalsSound:FlxSound = null;
	var oppVocalsSound:FlxSound = null;
	var isPlaying:Bool = false;
	var songPosMs:Float = 0.0;
	var songLengthMs:Float = 120000.0;
	var curBeatFloat:Float = 0.0;
	var lastIntBeat:Int = -1;
	var _autoSaveTimer:Float = 0.0;
	var _modchartDirty:Bool = false;
	var _exitConfirmDeadline:Float = 0.0;

	// live preview stage & characters
	var darkGridBg:FlxSprite;
	var stageGroup:FlxTypedGroup<FlxSprite>;
	var gf:Character = null;
	var dad:Character = null;
	var boyfriend:Character = null;

	// live strums & pooled preview notes + curved sustain preview canvas
	var strumGroup:FlxTypedGroup<StrumNote>;
	var playerStrums:FlxTypedGroup<StrumNote>;
	var opponentStrums:FlxTypedGroup<StrumNote>;
	var previewNotesData:Array<PreviewNoteData> = [];
	var previewNotePool:FlxTypedGroup<Note>;
	var activePreviewNotes:Array<{note:Note, data:PreviewNoteData}> = [];
	var sustainPreviewBmp:openfl.display.BitmapData = null;
	var sustainPreviewShape:openfl.display.Shape = null;
	var sustainPreviewSpr:FlxSprite = null;
	var _sustainEvalBuf:backend.modchart.ModchartModifiers.NoteSampleResult = null;
	var _lastTriggeredNoteIdx:Int = 0;

	// shared deterministic runtime
	var project:ModchartProject;
	var runtime:ModchartRuntime;
	var undoStack:Array<String> = [];
	var redoStack:Array<String> = [];

	// editor UI chrome
	var topBarGroup:FlxSpriteGroup;
	var topBarBg:FlxSprite;
	var songTitleTxt:FlxText;
	var topBtns:Array<TopBarBtn> = [];
	var timeline:ModchartTimeline;
	var inspector:ModchartInspector;

	var strumQuickGroup:FlxSpriteGroup;
	var strumQuickBg:FlxSprite;
	var strumQuickLbl:FlxText;
	var strumQuickBtns:Array<TopBarBtn> = [];

	// toast notification banner
	var toastBg:FlxSprite;
	var toastTxt:FlxText;
	var toastTimer:Float = 0.0;

	// direct viewport strum drag gizmo + persistent selection highlight + rotation
	var dragScopeMode:Int = 0; // 0 = 1 lane, 1 = whole side, 2 = all strums
	var strumSelBox:FlxSprite;
	var selectedStrumSide:Int = -1; // 0=opponent, 1=player
	var selectedStrumLane:Int = -1;
	var _draggingStrum:Bool = false;
	var _rightRotatingStrum:Bool = false;
	var _dragStrumIsPlayer:Bool = true;
	var _dragStrumLane:Int = 0;
	var _dragStrumTarget:String = 'p:0';
	var _dragStrumBeat:Float = 0.0;
	var _dragStrumStartScreenX:Float = 0;
	var _dragStrumStartScreenY:Float = 0;
	var _dragStrumBaseOffX:Float = 0;
	var _dragStrumBaseOffY:Float = 0;
	var _dragStrumBaseAng:Float = 0;
	var _dragStrumUndoPushed:Bool = false;
	var _lastClickTime:Float = 0.0;
	var _lastClickStrumKey:String = '';

	public function new(?ctx:ModchartEditorContext = null)
	{
		super();
		_initCtx = ctx;
	}

	override public function create()
	{
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();

		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		FlxG.mouse.visible = true;

		camBackdrop = initPsychCamera();
		camBackdrop.bgColor = 0xFF0A0C10;

		camViewportGame = new FlxCamera(0, 0, 1280, 720, 1);
		camViewportGame.bgColor = 0xFF0E1015;
		FlxG.cameras.add(camViewportGame, false);

		camViewportHUD = new FlxCamera(0, 0, 1280, 720, 1);
		camViewportHUD.bgColor.alpha = 0;
		FlxG.cameras.add(camViewportHUD, false);

		camUI = new FlxCamera();
		camUI.bgColor.alpha = 0;
		FlxG.cameras.add(camUI, false);

		camFollow = new FlxObject(640, 360, 1, 1);
		add(camFollow);
		camViewportGame.follow(camFollow, LOCKON, 0.08);

		// preview containers
		darkGridBg = new FlxSprite(-1280, -720).makeGraphic(1, 1, 0xFF0E1015);
		darkGridBg.setGraphicSize(3840, 2160);
		darkGridBg.updateHitbox();
		darkGridBg.scrollFactor.set();
		darkGridBg.cameras = [camViewportGame];
		darkGridBg.visible = false;
		add(darkGridBg);

		stageGroup = new FlxTypedGroup<FlxSprite>();
		stageGroup.cameras = [camViewportGame];
		add(stageGroup);

		// strums first, then curved sustain trails, then Note heads ON TOP (PlayState z-order)
		strumGroup = new FlxTypedGroup<StrumNote>();
		strumGroup.cameras = [camViewportHUD];
		add(strumGroup);

		sustainPreviewShape = new openfl.display.Shape();
		sustainPreviewBmp = new openfl.display.BitmapData(1280, 720, true, 0x00000000);
		sustainPreviewSpr = new FlxSprite(0, 0).loadGraphic(sustainPreviewBmp);
		sustainPreviewSpr.scrollFactor.set(1, 1);
		sustainPreviewSpr.cameras = [camViewportHUD];
		add(sustainPreviewSpr);
		_sustainEvalBuf = new backend.modchart.ModchartModifiers.NoteSampleResult();

		previewNotePool = new FlxTypedGroup<Note>();
		previewNotePool.cameras = [camViewportHUD];
		add(previewNotePool);

		// selection box drawn around hovered/dragged strum in viewport
		strumSelBox = MiuixUI.makeRoundedSprite(0, 0, 118, 118, 0x1A3B82F6, 10, 0xFF3B82F6, 2.0, camViewportHUD);
		strumSelBox.scrollFactor.set(1, 1);
		strumSelBox.visible = false;
		add(strumSelBox);

		playerStrums = new FlxTypedGroup<StrumNote>();
		opponentStrums = new FlxTypedGroup<StrumNote>();

		// modchart runtime + overlays (scrollFactor = 1 so scaled viewport centers at 640x360)
		project = ModchartData.createEmpty();
		runtime = new ModchartRuntime(project);
		runtime.createOverlays(
			camViewportGame, camViewportHUD,
			function(s) { s.scrollFactor.set(1, 1); add(s); },
			function(s) { s.scrollFactor.set(1, 1); add(s); },
			1280, 720
		);
		runtime.useScrollForHudOffset = true;

		// viewport border frame (drawn on camUI)
		viewBorderTop = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF2B313C);
		viewBorderBot = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF2B313C);
		viewBorderLeft = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF2B313C);
		viewBorderRight = new FlxSprite(0, 0).makeGraphic(1, 1, 0xFF2B313C);
		for (bd in [viewBorderTop, viewBorderBot, viewBorderLeft, viewBorderRight])
		{
			bd.scrollFactor.set();
			bd.cameras = [camUI];
			add(bd);
		}

		// studio UI chrome (Top toolbar, timeline, inspector, quick strum bar, song browser, toast)
		buildTopBar();

		var tlH:Float = #if mobile 286 #else 264 #end;
		var insW:Float = #if mobile 310 #else 288 #end;
		timeline = new ModchartTimeline(camUI, 0, FlxG.height - tlH, FlxG.width, tlH);
		timeline.onTogglePlay = togglePlay;
		timeline.onSeekBeat = function(b:Float) seekToBeat(b, !timeline.isDragging());
		timeline.onSelectionChanged = function(tIdx:Int, kIdx:Int) {
			inspector.selectedTrackIdx = tIdx;
			inspector.selectedKfIdx = kIdx;
			inspector.refreshUI();
			refreshRuntimeImmediate();
		};
		timeline.onBeforeMutate = saveUndoSnapshot;
		timeline.onProjectMutated = function(pushUndo:Bool) {
			if (pushUndo) saveUndoSnapshot();
			_modchartDirty = true;
			timeline.markDirty();
			inspector.refreshUI();
			refreshRuntimeImmediate();
		};
		timeline.onRequestAddTrack = function() {
			if (!inspectorOpen) toggleInspectorOpen();
			inspector.setTab(1);
		};
		add(timeline);

		inspector = new ModchartInspector(camUI, FlxG.width - insW, topBarH, insW, FlxG.height - tlH - topBarH);
		inspector.onProjectMutated = function(pushUndo:Bool) {
			if (pushUndo) saveUndoSnapshot();
			if (!pushUndo) _modchartDirty = true;
			timeline.markDirty();
			refreshRuntimeImmediate();
		};
		inspector.onSnapPlayheadToBeat = function(targetBeat:Float) {
			if (!isPlaying && Math.abs(curBeatFloat - targetBeat) > 0.0005)
				seekToBeat(targetBeat, false);
			refreshRuntimeImmediate();
		};
		inspector.onTrackAdded = function(tIdx:Int, kIdx:Int) {
			timeline.selectedTrackIdx = tIdx;
			timeline.selectedKfIdx = kIdx;
			timeline.ensureTrackVisible(tIdx);
			timeline.markDirty();
			refreshRuntimeImmediate();
			showToast('Added modifier track');
		};
		inspector.onPresetApplied = function(presetId:String) {
			if (project != null && project.tracks.length > 0)
			{
				timeline.selectedTrackIdx = project.tracks.length - 1;
				var lastTr = project.tracks[timeline.selectedTrackIdx];
				var nearIdx = 0;
				for (k in 0...lastTr.keyframes.length)
				{
					if (Math.abs(lastTr.keyframes[k].beat - curBeatFloat) < Math.abs(lastTr.keyframes[nearIdx].beat - curBeatFloat))
						nearIdx = k;
				}
				timeline.selectedKfIdx = nearIdx;
				timeline.ensureTrackVisible(timeline.selectedTrackIdx);
				inspector.selectedTrackIdx = timeline.selectedTrackIdx;
				inspector.selectedKfIdx = timeline.selectedKfIdx;
				timeline.viewStartBeat = Math.max(0.0, curBeatFloat - 2.0);
			}
			else
			{
				timeline.selectedTrackIdx = -1;
				timeline.selectedKfIdx = -1;
				inspector.selectedTrackIdx = -1;
				inspector.selectedKfIdx = -1;
				runtime.resetVisuals(playerStrums, opponentStrums, camViewportGame, camViewportHUD);
			}
			timeline.markDirty();
			inspector.refreshUI();
			refreshRuntimeImmediate();
			showToast(presetId == 'Cleared all tracks' ? 'Cleared all tracks' : ('Applied preset: ' + presetId + ' @ Beat ' + (Math.round(curBeatFloat * 10) / 10)));
		};
		add(inspector);

		buildStrumQuickBar();

		buildToast();

		previewDownScroll = ClientPrefs.data.downScroll;
		previewMiddleScroll = ClientPrefs.data.middleScroll;
		updateScrollModeLabel();
		updateViewportLayout();
		if (_initCtx != null && _initCtx.song != null)
		{
			loadSwagSong(_initCtx.song, _initCtx.songName, _initCtx.difficulty, _initCtx.modDir, _initCtx.existingProject, _initCtx.startBeat);
		}
		else if (ModchartRuntime.pendingPlaytestMeta != null && ModchartRuntime.pendingPlaytestProject != null)
		{
			var meta = ModchartRuntime.pendingPlaytestMeta;
			var proj = ModchartRuntime.pendingPlaytestProject;
			var targetMs:Float = ModchartRuntime.pendingPlaytestStartMs;
			ModchartRuntime.pendingPlaytestReturnToEditor = false;
			if (loadSongIntoEditor(meta.song, meta.difficulty, meta.modDir, proj, 0.0))
				seekToBeat(Math.max(0.0, Conductor.getBeat(targetMs)));
		}
		else if (PlayState.SONG != null && PlayState.SONG.song != null)
		{
			var activeMod:String = (ChartingState.audioFallbackMod != null && ChartingState.audioFallbackMod.length > 0)
				? ChartingState.audioFallbackMod
				: #if MODS_ALLOWED Mods.currentModDirectory #else '' #end;
			var activeSlug:String = (Song.loadedSongName != null && Song.loadedSongName.length > 0)
				? Song.loadedSongName
				: Paths.formatToSongPath(PlayState.SONG.song);
			var activeDiff:String = Difficulty.getString();
			loadSwagSong(PlayState.SONG, activeSlug, (activeDiff != null && activeDiff.length > 0) ? activeDiff.toLowerCase() : 'hard', activeMod, null, 0.0);
		}
		else
		{
			// pick best available default song or open song browser
			var defaultSong = 'bopeebo';
			var defaultMod:String = #if MODS_ALLOWED Mods.currentModDirectory #else '' #end;
			if (!loadSongIntoEditor(defaultSong, 'hard', defaultMod, null, 0.0))
			{
				setupFallbackSong();
			}
		}

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Modchart Editor', curSongName != '' ? curSongName : 'Creating Modchart');
		#end

		super.create();
	}

	function buildTopBar()
	{
		topBarGroup = new FlxSpriteGroup();
		topBarGroup.scrollFactor.set();
		topBarGroup.cameras = [camUI];
		add(topBarGroup);

		topBarBg = new FlxSprite(0, 0).makeGraphic(FlxG.width, topBarH, 0xF712151B);
		topBarGroup.add(topBarBg);

		// shifted right of top-left FPS/Memory counter so text never overlaps
		var titleY:Float = Math.floor((topBarH - 16) * 0.5);
		songTitleTxt = MiuixUI.makeText(148, titleY, 240, 'Modchart Editor', 13, 0xFFEAECEF, true, LEFT, camUI);
		topBarGroup.add(songTitleTxt);

		var isMob:Bool = #if mobile true #else false #end;
		var btnH:Int = isMob ? 34 : 28;
		var btnY:Float = Math.floor((topBarH - btnH) * 0.5);
		var fSize:Int = isMob ? 12 : 11;

		var specs:Array<{id:String, label:String, w:Int, col:Int, bdr:Int, tint:Int}> = [
			{id: 'songs', label: 'Songs', w: isMob ? 68 : 62, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'playtest', label: 'Playtest', w: isMob ? 74 : 66, col: 0xFF1F4E37, bdr: 0xFF2D6B4C, tint: 0},
			{id: 'playtestHere', label: '@Beat', w: isMob ? 58 : 52, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'saveLua', label: 'Save', w: isMob ? 58 : 52, col: 0xFF2F6FE4, bdr: 0xFF4782EE, tint: 0},
			{id: 'dragScope', label: 'Drag:1', w: isMob ? 62 : 54, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'undo', label: 'Undo', w: isMob ? 52 : 46, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'redo', label: 'Redo', w: isMob ? 52 : 46, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'scroll', label: 'UpScr', w: isMob ? 60 : 54, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'stage', label: 'Stage', w: isMob ? 56 : 50, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'bot', label: 'Bot', w: isMob ? 46 : 42, col: 0xFFFFFFFF, bdr: 0xFFDDDDDD, tint: 0xFF2F6FE4},
			{id: 'panel', label: 'Panel', w: isMob ? 58 : 52, col: 0xFFFFFFFF, bdr: 0xFFDDDDDD, tint: 0xFF2F6FE4},
			{id: 'hideUI', label: 'Hide', w: isMob ? 56 : 48, col: 0xFF20252E, bdr: 0xFF2E3542, tint: 0},
			{id: 'exit', label: 'Exit', w: isMob ? 52 : 46, col: 0xFF4A2025, bdr: 0xFF6B2E35, tint: 0}
		];

		var gap:Int = isMob ? 6 : 5;
		var totalBtnW:Float = 0;
		for (sp in specs) totalBtnW += sp.w + gap;
		var bx:Float = FlxG.width - totalBtnW - 6;

		for (sp in specs)
		{
			var bg = MiuixUI.makeRoundedSprite(bx, btnY, sp.w, btnH, sp.col, 6, sp.bdr, 1, camUI);
			if (sp.tint != 0) bg.color = sp.tint;
			var tx = MiuixUI.makeText(bx, btnY + Math.floor((btnH - fSize - 4) * 0.5), sp.w, sp.label, fSize, 0xFFEAECEF, true, CENTER, camUI);
			topBarGroup.add(bg);
			topBarGroup.add(tx);
			topBtns.push({id: sp.id, bg: bg, txt: tx});
			bx += sp.w + gap;
		}
	}

	function buildStrumQuickBar()
	{
		strumQuickGroup = new FlxSpriteGroup();
		strumQuickGroup.scrollFactor.set();
		strumQuickGroup.cameras = [camUI];
		strumQuickGroup.visible = false;
		add(strumQuickGroup);

		var barW = 486;
		var barH:Int = #if mobile 42 #else 34 #end;
		strumQuickBg = MiuixUI.makeRoundedSprite(0, 0, barW, barH, 0xEE13161C, 8, 0xFF3B82F6, 1.2, camUI);
		strumQuickGroup.add(strumQuickBg);

		strumQuickLbl = MiuixUI.makeText(10, Math.floor((barH - 14) * 0.5), 110, 'BF Left', 11, 0xFFC9D1D9, true, LEFT, camUI);
		strumQuickGroup.add(strumQuickLbl);

		var btnH:Int = barH - 10;
		var by:Float = 5;
		var specs:Array<{id:String, label:String, w:Int, col:Int}> = [
			{id: 'scope', label: 'Scope: 1', w: 86, col: 0xFF262C36},
			{id: 'rotL', label: 'Rot -15', w: 66, col: 0xFF20252E},
			{id: 'rotR', label: 'Rot +15', w: 66, col: 0xFF20252E},
			{id: 'reset', label: 'Reset', w: 60, col: 0xFF4A2025},
			{id: 'done', label: 'Done', w: 46, col: 0xFF2F6FE4}
		];
		var bx:Float = 124;
		for (sp in specs)
		{
			var bg = MiuixUI.makeRoundedSprite(bx, by, sp.w, btnH, sp.col, 6, 0xFF2E3542, 1, camUI);
			var tx = MiuixUI.makeText(bx, by + Math.floor((btnH - 14) * 0.5), sp.w, sp.label, 11, 0xFFEAECEF, true, CENTER, camUI);
			strumQuickGroup.add(bg);
			strumQuickGroup.add(tx);
			strumQuickBtns.push({id: sp.id, bg: bg, txt: tx});
			bx += sp.w + 6;
		}
	}

	function updateStrumQuickBar()
	{
		if (strumQuickGroup == null) return;
		var show = (!hideEditorChrome && selectedStrumSide >= 0 && selectedStrumLane >= 0);
		strumQuickGroup.visible = show;
		if (!show) return;

		var barW:Float = strumQuickBg.width;
		var barH:Float = strumQuickBg.height;
		var bx = Math.max(8, Math.min(FlxG.width - barW - 8, viewX + (viewW - barW) * 0.5));
		var by = Math.max(topBarH + 4, viewY + viewH - barH - 6);
		strumQuickGroup.setPosition(bx, by);

		var tgt:String = resolveDragTarget(selectedStrumSide == 1, selectedStrumLane);
		strumQuickLbl.text = ModchartData.targetLabel(tgt);
		var scopeLbl:String = dragScopeMode == 0 ? 'Scope: 1' : (dragScopeMode == 1 ? 'Scope: Side' : 'Scope: All');
		for (b in strumQuickBtns)
			if (b.id == 'scope') b.txt.text = scopeLbl;
	}

	function handleStrumQuickBarInput():Bool
	{
		if (strumQuickGroup == null || !strumQuickGroup.visible) return false;
		var pt = MiuixUI.getPointerPos(camUI);
		var over = (pt.x >= strumQuickBg.x && pt.x <= strumQuickBg.x + strumQuickBg.width
			&& pt.y >= strumQuickBg.y && pt.y <= strumQuickBg.y + strumQuickBg.height);
		if (!over) return false;
		if (!MiuixUI.isPointerJustPressed()) return false;

		var isP = (selectedStrumSide == 1);
		var lane:Int = selectedStrumLane;
		for (b in strumQuickBtns)
		{
			if (pt.x >= b.bg.x && pt.x <= b.bg.x + b.bg.width && pt.y >= b.bg.y && pt.y <= b.bg.y + b.bg.height)
			{
				switch (b.id)
				{
					case 'scope':
						dragScopeMode = (dragScopeMode + 1) % 3;
						updateStrumQuickBar();
						showToast('Drag Scope: ' + (dragScopeMode == 0 ? 'Single Arrow' : (dragScopeMode == 1 ? 'Whole Side' : 'All Arrows')), 1.4);
					case 'rotL':
						rotateStrumByDelta(isP, lane, -15.0);
					case 'rotR':
						rotateStrumByDelta(isP, lane, 15.0);
					case 'reset':
						resetSelectedStrumAtBeat(isP, lane);
					case 'done':
						selectedStrumSide = -1;
						selectedStrumLane = -1;
						strumSelBox.visible = false;
						updateStrumQuickBar();
				}
				return true;
			}
		}
		return true;
	}

	function resetSelectedStrumAtBeat(isP:Bool, lane:Int)
	{
		if (isPlaying) pauseAudio();
		var tgt:String = resolveDragTarget(isP, lane);
		var b:Float = timeline.snapBeat(curBeatFloat);
		seekToBeat(b, false);
		saveUndoSnapshot();
		var trX = ModchartData.findOrCreateTrack(project, 'strumX', tgt);
		var trY = ModchartData.findOrCreateTrack(project, 'strumY', tgt);
		var trA = ModchartData.findOrCreateTrack(project, 'strumAngle', tgt);
		ModchartData.upsertKeyframe(trX, b, 0.0, 0.0, 'quadOut');
		ModchartData.upsertKeyframe(trY, b, 0.0, 0.0, 'quadOut');
		ModchartData.upsertKeyframe(trA, b, 0.0, 0.0, 'quadOut');
		timeline.ensureTrackVisible(project.tracks.indexOf(trX));
		timeline.markDirty();
		inspector.refreshUI();
		refreshRuntimeImmediate();
		showToast('Reset ' + ModchartData.targetLabel(tgt) + ' (X=0, Y=0, Angle=0) @ Beat ' + b, 1.5);
	}

	function toggleInspectorOpen()
	{
		inspectorOpen = !inspectorOpen;
		if (!hideEditorChrome && inspector != null)
			inspector.visible = inspectorOpen;
		for (b in topBtns)
		{
			if (b.id == 'panel')
			{
				b.bg.color = inspectorOpen ? 0xFF2F6FE4 : 0xFF20252E;
			}
		}
		updateViewportLayout();
		updateStrumQuickBar();
	}

	function buildToast()
	{
		toastBg = MiuixUI.makeRoundedSprite((FlxG.width - 420) * 0.5, 48, 420, 32, 0xEE13161C, 8, 0xFF2E3542, 1.2, camUI);
		toastTxt = MiuixUI.makeText(toastBg.x + 12, toastBg.y + 8, 396, '', 12, 0xFFEAECEF, true, CENTER, camUI);
		toastBg.visible = false;
		toastTxt.visible = false;
		add(toastBg);
		add(toastTxt);
	}

	function showToast(msg:String, dur:Float = 2.4)
	{
		if (toastBg == null || toastTxt == null) return;
		toastTxt.text = msg;
		toastBg.visible = true;
		toastTxt.visible = true;
		toastTimer = dur;
	}

	function updateViewportLayout()
	{
		if (camViewportGame == null || camViewportHUD == null) return;

		var showIns = !hideEditorChrome && inspectorOpen;
		var availX:Float = hideEditorChrome ? 0 : 8;
		var availY:Float = hideEditorChrome ? topBarH : (topBarH + 4);
		var availW:Float = hideEditorChrome ? FlxG.width : (showIns ? (FlxG.width - inspector.panelW - 16) : (FlxG.width - 16));
		var availH:Float = hideEditorChrome ? (FlxG.height - topBarH) : (FlxG.height - timeline.panelH - topBarH - 8);

		viewScale = Math.min(availW / 1280.0, availH / 720.0);
		if (viewScale < 0.2) viewScale = 0.2;
		viewW = Std.int(Math.round(1280.0 * viewScale));
		viewH = Std.int(Math.round(720.0 * viewScale));
		viewX = Std.int(Math.round(availX + (availW - viewW) * 0.5));
		viewY = Std.int(Math.round(availY + (availH - viewH) * 0.5));

		// keep cameras at 1280x720 and scale via initialZoom so deadzone and parallax match PlayState 1:1
		runtime.useAbsoluteZoom = true;
		runtime.useScrollForHudOffset = true;
		runtime.baseHudScrollX = 0;
		runtime.baseHudScrollY = 0;
		runtime.baseHudZoom = viewScale;
		runtime.baseGameZoom = defaultStageZoom * viewScale;
		runtime.hudZoomScale = viewScale;
		runtime.gameZoomScale = viewScale;
		runtime.resetVisuals(playerStrums, opponentStrums, camViewportGame, camViewportHUD);

		camViewportGame.initialZoom = viewScale;
		camViewportGame.setPosition(viewX, viewY);
		camViewportGame.zoom = defaultStageZoom * viewScale;
		camViewportGame.updateFlashOffset();
		camViewportGame.updateScrollRect();
		camViewportGame.updateInternalSpritePositions();
		camViewportGame.updateFlashSpritePosition();

		camViewportHUD.initialZoom = viewScale;
		camViewportHUD.setPosition(viewX, viewY);
		camViewportHUD.zoom = viewScale;
		camViewportHUD.scroll.set(0, 0);
		camViewportHUD.updateFlashOffset();
		camViewportHUD.updateScrollRect();
		camViewportHUD.updateInternalSpritePositions();
		camViewportHUD.updateFlashSpritePosition();

		var showFrame = !hideEditorChrome;
		for (bd in [viewBorderTop, viewBorderBot, viewBorderLeft, viewBorderRight])
			if (bd != null) bd.visible = showFrame;
		if (showFrame && viewBorderTop != null)
		{
			viewBorderTop.setPosition(viewX - 1, viewY - 1);
			viewBorderTop.setGraphicSize(viewW + 2, 2);
			viewBorderTop.updateHitbox();

			viewBorderBot.setPosition(viewX - 1, viewY + viewH - 1);
			viewBorderBot.setGraphicSize(viewW + 2, 2);
			viewBorderBot.updateHitbox();

			viewBorderLeft.setPosition(viewX - 1, viewY - 1);
			viewBorderLeft.setGraphicSize(2, viewH + 2);
			viewBorderLeft.updateHitbox();

			viewBorderRight.setPosition(viewX + viewW - 1, viewY - 1);
			viewBorderRight.setGraphicSize(2, viewH + 2);
			viewBorderRight.updateHitbox();
		}
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		updateViewportLayout();
		updateStrumQuickBar();
	}

	function updateScrollModeLabel()
	{
		var lbl:String = previewMiddleScroll
			? (previewDownScroll ? 'MidDn' : 'MidUp')
			: (previewDownScroll ? 'DnScr' : 'UpScr');
		for (b in topBtns)
			if (b.id == 'scroll') b.txt.text = lbl;
	}

	// song / mod / stage / strum loading

	function loadSongIntoEditor(songFolder:String, diff:String, modDir:String, ?overrideProj:ModchartProject = null, startBeat:Float = 0.0):Bool
	{
		stopAudio();
		#if MODS_ALLOWED
		Mods.currentModDirectory = (modDir != null) ? modDir : '';
		#end
		var fmtSong = Paths.formatToSongPath(songFolder);
		var diffLow:String = (diff != null && diff.length > 0) ? diff.toLowerCase() : 'hard';
		var jsonInput:String = (diffLow == 'normal' || diffLow == '') ? fmtSong : (fmtSong + '-' + diffLow);

		var loaded:SwagSong = null;
		try
		{
			loaded = Song.loadFromJson(jsonInput, fmtSong);
		}
		catch (_:Dynamic)
		{
			try { loaded = Song.loadFromJson(fmtSong, fmtSong); }
			catch (_:Dynamic) { loaded = null; }
		}
		if (loaded == null) return false;

		loadSwagSong(loaded, fmtSong, diffLow, modDir, overrideProj, startBeat);
		return true;
	}

	function setupFallbackSong()
	{
		var dummy:SwagSong = {
			song: 'Practice',
			notes: [],
			events: [],
			bpm: 120,
			needsVoices: false,
			speed: 2.2,
			offset: 0,
			player1: 'bf',
			player2: 'dad',
			gfVersion: 'gf',
			stage: 'stage',
			format: 'psych_v1',
			mania: 3
		};
		for (i in 0...32)
		{
			var sn:Array<Dynamic> = [];
			for (b in 0...4)
			{
				var t = (i * 4 + b) * 500.0;
				sn.push([t, b % 4, (b == 3 ? 250.0 : 0.0)]);
				sn.push([t, 4 + (b % 4), 0.0]);
			}
			dummy.notes.push({
				sectionNotes: sn,
				sectionBeats: 4,
				mustHitSection: (i % 2 == 0),
				gfSection: false,
				bpm: 120,
				changeBPM: false,
				altAnim: false
			});
		}
		loadSwagSong(dummy, 'practice', 'normal', '', null, 0.0);
	}

	function loadSwagSong(song:SwagSong, songFolder:String, diff:String, modDir:String, ?overrideProj:ModchartProject = null, startBeat:Float = 0.0)
	{
		stopAudio();
		curSong = song;
		curSongName = (songFolder != null && songFolder.length > 0) ? songFolder : Paths.formatToSongPath(song.song);
		curDifficulty = diff != null ? diff : 'hard';
		curModDir = modDir != null ? modDir : '';
		#if MODS_ALLOWED
		Mods.currentModDirectory = curModDir;
		#end

		PlayState.SONG = curSong;
		curMania = ManiaUtil.clampMania(ManiaUtil.getKeyCount(curSong) - 1);
		curStageName = (curSong.stage != null && curSong.stage.length > 0) ? curSong.stage : StageData.vanillaSongStage(curSongName);
		var previewStageJson:StageFile = StageData.getStageFile(curStageName);
		if (previewStageJson != null && previewStageJson.stageUI != null && previewStageJson.stageUI.length > 0)
			PlayState.stageUI = previewStageJson.stageUI;
		else
			PlayState.stageUI = (curStageName == 'school' || curStageName == 'schoolEvil' || curStageName == 'schoolErect') ? 'pixel' : 'normal';

		StageData.loadDirectory(curSong);
		Conductor.mapBPMChanges(curSong);
		syncConductorBpmAt(0.0);

		previewNotesData = [];
		sectionCamData = [];
		maxSustainMs = 0.0;
		var totalCols:Int = curMania + 1;
		var maxTime = 60000.0;
		var curSecTime = 0.0;
		var curSecBpm:Float = curSong.bpm > 1 ? curSong.bpm : 120.0;
		if (curSong.notes != null)
		{
			for (sec in curSong.notes)
			{
				if (sec == null) continue;
				if (sec.changeBPM && sec.bpm > 0) curSecBpm = sec.bpm;
				var secBeats:Float = (!Math.isNaN(sec.sectionBeats) && sec.sectionBeats > 0) ? sec.sectionBeats : 4.0;
				var secDurMs:Float = secBeats * (60000.0 / curSecBpm);
				sectionCamData.push({
					startMs: curSecTime,
					endMs: curSecTime + secDurMs,
					mustHit: sec.mustHitSection == true,
					gfSection: sec.gfSection == true
				});
				curSecTime += secDurMs;

				if (sec.sectionNotes == null) continue;
				for (nd in sec.sectionNotes)
				{
					if (nd == null || nd.length < 2) continue;
					var t:Float = Std.parseFloat(Std.string(nd[0]));
					var rawLane = Std.int(Std.parseFloat(Std.string(nd[1])));
					if (rawLane < 0) continue;
					var susLen:Float = (nd.length >= 3 && nd[2] != null) ? Std.parseFloat(Std.string(nd[2])) : 0.0;
					var nType:String = (nd.length >= 4 && nd[3] != null) ? Std.string(nd[3]) : '';
					var isPlayer = (rawLane < totalCols);
					var lane:Int = rawLane % totalCols;
					var clampedSus = Math.max(0.0, Math.isNaN(susLen) ? 0.0 : susLen);
					if (clampedSus > maxSustainMs) maxSustainMs = clampedSus;
					previewNotesData.push({
						time: t,
						lane: lane,
						mustPress: isPlayer,
						sustainLen: clampedSus,
						gfNote: (nType == 'GF Sing' || (sec.gfSection == true && isPlayer == (sec.mustHitSection == true)))
					});
					if (t + clampedSus + 4000 > maxTime) maxTime = t + clampedSus + 4000;
				}
			}
		}
		previewNotesData.sort(function(a, b) return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		clearPreviewNotes(true);
		selectedStrumSide = -1;
		selectedStrumLane = -1;
		updateStrumQuickBar();

		rebuildStageAndCharacters();

		// rebuild strums
		rebuildStrums();

		loadSongAudio(maxTime);

		if (overrideProj != null)
		{
			project = overrideProj;
		}
		else
		{
			var existing = tryLoadExistingModchart(curModDir, curSongName);
			project = (existing != null) ? existing : ModchartData.createEmpty(curSongName, curDifficulty, curModDir, curMania);
		}
		project.song = curSongName;
		project.difficulty = curDifficulty;
		project.modDir = curModDir;
		project.mania = curMania;

		runtime.setProject(project);
		runtime.baselinesCaptured = false;
		runtime.captureBaselines(playerStrums, opponentStrums, previewDownScroll, camViewportHUD, previewMiddleScroll);

		undoStack = [];
		redoStack = [];

		timeline.setProject(project);
		inspector.project = project;
		inspector.mania = curMania;
		if (project.tracks.length > 0)
		{
			timeline.selectedTrackIdx = 0;
			timeline.selectedKfIdx = project.tracks[0].keyframes.length > 0 ? 0 : -1;
			inspector.selectedTrackIdx = timeline.selectedTrackIdx;
			inspector.selectedKfIdx = timeline.selectedKfIdx;
		}
		inspector.refreshUI();

		var modTag:String = (curModDir.length > 0) ? (' [' + curModDir + ']') : ' [BASE]';
		songTitleTxt.text = curSong.song + modTag + ' (' + (curMania + 1) + 'K)';

		seekToBeat(startBeat);
		showToast('Loaded: ' + curSong.song + modTag + (project.tracks.length > 0 ? ' (modchart loaded)' : ''));
	}

	function syncConductorBpmAt(posMs:Float)
	{
		var targetBpm:Float = (curSong != null && curSong.bpm > 1) ? curSong.bpm : 120.0;
		var ev = Conductor.getBPMFromSeconds(posMs);
		if (ev != null && ev.bpm > 1)
			targetBpm = ev.bpm;
		if (Math.abs(Conductor.bpm - targetBpm) > 0.001)
			Conductor.bpm = targetBpm;
	}

	function loadSongAudio(fallbackLenMs:Float)
	{
		stopAudio();
		songLengthMs = fallbackLenMs;
		var fallbackMod:String = (ChartingState.audioFallbackMod != null && ChartingState.audioFallbackMod.length > 0) ? ChartingState.audioFallbackMod : curModDir;
		try
		{
			var instAsset = Song.resolveEditorInst(curSong != null ? curSong.song : curSongName, curSongName, curDifficulty, fallbackMod);
			if (instAsset != null)
			{
				instSound = new FlxSound().loadEmbedded(instAsset);
				FlxG.sound.list.add(instSound);
				if (instSound.length > 1000) songLengthMs = instSound.length;
			}
		}
		catch (_:Dynamic) { instSound = null; }

		if (curSong != null && curSong.needsVoices != false)
		{
			try
			{
				var plrPostfix:String = (boyfriend != null && boyfriend.vocalsFile != null && boyfriend.vocalsFile.length > 0) ? boyfriend.vocalsFile : 'Player';
				var oppPostfix:String = (dad != null && dad.vocalsFile != null && dad.vocalsFile.length > 0) ? dad.vocalsFile : 'Opponent';
				var vP = Song.resolveEditorVoices(curSong.song, plrPostfix, curSongName, curDifficulty, false, fallbackMod);
				if (vP == null && plrPostfix != 'Player')
					vP = Song.resolveEditorVoices(curSong.song, 'Player', curSongName, curDifficulty, false, fallbackMod);
				var vO = Song.resolveEditorVoices(curSong.song, oppPostfix, curSongName, curDifficulty, false, fallbackMod);
				if (vO == null && oppPostfix != 'Opponent')
					vO = Song.resolveEditorVoices(curSong.song, 'Opponent', curSongName, curDifficulty, false, fallbackMod);
				if (vP != null)
				{
					vocalsSound = new FlxSound().loadEmbedded(vP);
					FlxG.sound.list.add(vocalsSound);
				}
				if (vO != null)
				{
					oppVocalsSound = new FlxSound().loadEmbedded(vO);
					FlxG.sound.list.add(oppVocalsSound);
				}
				if (vocalsSound == null && oppVocalsSound == null)
				{
					var vLeg = Song.resolveEditorVoices(curSong.song, null, curSongName, curDifficulty, true, fallbackMod);
					if (vLeg != null)
					{
						vocalsSound = new FlxSound().loadEmbedded(vLeg);
						FlxG.sound.list.add(vocalsSound);
					}
				}
			}
			catch (_:Dynamic) {}
		}
	}

	function findStageFileInMods(relPath:String):String
	{
		#if (MODS_ALLOWED && sys)
		var roots:Array<String> = [];
		if (curModDir != null && curModDir.length > 0)
			roots.push(Paths.mods(curModDir));
		for (gm in Mods.getGlobalMods())
		{
			if (gm == null || gm.length == 0 || gm == curModDir) continue;
			roots.push(Paths.mods(gm));
		}
		var baseMods = Paths.mods();
		if (baseMods != null && baseMods.length > 0 && !roots.contains(baseMods))
			roots.push(baseMods);
		for (r in roots)
		{
			if (r == null || r.length == 0 || !FileSystem.exists(r)) continue;
			var hit = online.OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(r, relPath);
			if (hit != null && FileSystem.exists(hit)) return hit;
		}
		#end
		return null;
	}

	function extractModStageObjects(stageName:String, luaMeta:Dynamic):Array<Dynamic>
	{
		var props:Array<Dynamic> = null;
		#if (MODS_ALLOWED && sys)
		#if LUA_ALLOWED
		var luaPath = findStageFileInMods('stages/$stageName.lua');
		if (luaPath != null)
		{
			props = online.states.OnlineRoomState.extractLuaStageProps(
				luaPath, stageName,
				curSong != null ? curSong.song : curSongName,
				curDifficulty,
				luaMeta
			);
		}
		#end
		#if HSCRIPT_ALLOWED
		if (props == null || props.length == 0)
		{
			var hxcPath = findStageFileInMods('stages/$stageName.hx');
			if (hxcPath == null) hxcPath = findStageFileInMods('data/stages/$stageName.hxc');
			if (hxcPath == null) hxcPath = findStageFileInMods('shared/data/stages/$stageName.hxc');
			if (hxcPath == null) hxcPath = findStageFileInMods('scripts/stages/$stageName.hxc');
			if (hxcPath != null)
				props = online.states.OnlineRoomState.extractHxcStageProps(hxcPath);
		}
		#end
		#if LUA_ALLOWED
		if (props == null || props.length == 0)
		{
			var songSlug = Paths.formatToSongPath(curSongName);
			var songDir = (curModDir != null && curModDir.length > 0)
				? Paths.mods(curModDir + '/data/' + songSlug)
				: Paths.mods('data/' + songSlug);
			if (songDir != null && FileSystem.exists(songDir) && FileSystem.isDirectory(songDir))
			{
				var combined:Array<Dynamic> = [];
				try
				{
					for (f in FileSystem.readDirectory(songDir))
					{
						var lf = f.toLowerCase();
						if (!lf.endsWith('.lua') || lf == 'modchart.lua') continue;
						var lp = songDir + '/' + f;
						var raw = File.getContent(lp);
						if (raw == null || (raw.indexOf('makeLuaSprite') < 0 && raw.indexOf('makeAnimatedLuaSprite') < 0)) continue;
						var ext = online.states.OnlineRoomState.extractLuaStageProps(
							lp, stageName,
							curSong != null ? curSong.song : curSongName,
							curDifficulty,
							luaMeta
						);
						if (ext != null)
							for (ep in ext) if (ep != null) combined.push(ep);
					}
				}
				catch (_:Dynamic) {}
				if (combined.length > 0) props = combined;
			}
		}
		#end
		#end
		return props;
	}

	function rebuildStageAndCharacters()
	{
		// clean & destroy previous stage sprites/characters to avoid VRAM leaks on song switches
		for (m in stageGroup.members)
			if (m != null) m.destroy();
		stageGroup.clear();
		gf = null;
		dad = null;
		boyfriend = null;

		var stJson:StageFile = StageData.getStageFile(curStageName);
		if (stJson == null) stJson = StageData.dummy();

		var gfPos:Array<Dynamic> = (stJson.girlfriend != null && stJson.girlfriend.length >= 2) ? stJson.girlfriend.copy() : [400, 130];
		var dadPos:Array<Dynamic> = (stJson.opponent != null && stJson.opponent.length >= 2) ? stJson.opponent.copy() : [100, 100];
		var bfPos:Array<Dynamic> = (stJson.boyfriend != null && stJson.boyfriend.length >= 2) ? stJson.boyfriend.copy() : [770, 100];
		defaultStageZoom = (stJson.defaultZoom > 0.1) ? stJson.defaultZoom : 0.9;

		var scriptedProps:Array<Dynamic> = null;
		var luaMeta:Dynamic = {
			bfX: bfPos[0], bfY: bfPos[1],
			dadX: dadPos[0], dadY: dadPos[1],
			defaultZoom: defaultStageZoom
		};
		if (stJson.objects == null || stJson.objects.length == 0)
		{
			scriptedProps = extractModStageObjects(curStageName, luaMeta);
			if (scriptedProps != null && scriptedProps.length > 0)
			{
				if (luaMeta.defaultZoom != null && luaMeta.defaultZoom > 0.15) defaultStageZoom = luaMeta.defaultZoom;
				if (luaMeta.boyfriendGroup_x != null) bfPos[0] = luaMeta.boyfriendGroup_x;
				else if (luaMeta.boyfriend_x != null) bfPos[0] = luaMeta.boyfriend_x;
				if (luaMeta.boyfriendGroup_y != null) bfPos[1] = luaMeta.boyfriendGroup_y;
				else if (luaMeta.boyfriend_y != null) bfPos[1] = luaMeta.boyfriend_y;
				if (luaMeta.dadGroup_x != null) dadPos[0] = luaMeta.dadGroup_x;
				else if (luaMeta.dad_x != null) dadPos[0] = luaMeta.dad_x;
				if (luaMeta.dadGroup_y != null) dadPos[1] = luaMeta.dadGroup_y;
				else if (luaMeta.dad_y != null) dadPos[1] = luaMeta.dad_y;
			}
			else if (StageBaseTemplates.isBaseStage(curStageName))
			{
				StageBaseTemplates.populateIfEmpty(curStageName, stJson);
			}
		}

		var stageLib:String = (stJson.directory != null && stJson.directory.trim().length > 0) ? stJson.directory.trim() : null;
		if (stageLib != null)
			Paths.setCurrentLevel(stageLib);

		var gfName:String = (curSong.gfVersion != null && curSong.gfVersion.length > 0)
			? curSong.gfVersion
			: ((stJson._editorMeta != null && stJson._editorMeta.gf != null && stJson._editorMeta.gf.length > 0) ? stJson._editorMeta.gf : 'gf');
		var dadName:String = (curSong.player2 != null && curSong.player2.length > 0) ? curSong.player2 : 'dad';
		var bfName:String = (curSong.player1 != null && curSong.player1.length > 0) ? curSong.player1 : 'bf';

		try
		{
			if (!stJson.hide_girlfriend)
			{
				gf = new Character(gfPos[0], gfPos[1], gfName, false);
				gf.x += gf.positionArray[0];
				gf.y += gf.positionArray[1];
				gf.scrollFactor.set(0.95, 0.95);
				gf.cameras = [camViewportGame];
			}
		}
		catch (_:Dynamic) { gf = null; }

		try
		{
			dad = new Character(dadPos[0], dadPos[1], dadName, false);
			dad.x += dad.positionArray[0];
			dad.y += dad.positionArray[1];
			if (luaMeta.dadScale != null && luaMeta.dadScale > 0.05 && luaMeta.dadScale < 6.0)
			{
				dad.scale.set(dad.scale.x * luaMeta.dadScale, dad.scale.y * luaMeta.dadScale);
				dad.updateHitbox();
			}
			dad.cameras = [camViewportGame];
		}
		catch (_:Dynamic) { dad = null; }

		try
		{
			boyfriend = new Character(bfPos[0], bfPos[1], bfName, true);
			boyfriend.x += boyfriend.positionArray[0];
			boyfriend.y += boyfriend.positionArray[1];
			if (luaMeta.bfScale != null && luaMeta.bfScale > 0.05 && luaMeta.bfScale < 6.0)
			{
				boyfriend.scale.set(boyfriend.scale.x * luaMeta.bfScale, boyfriend.scale.y * luaMeta.bfScale);
				boyfriend.updateHitbox();
			}
			boyfriend.cameras = [camViewportGame];
		}
		catch (_:Dynamic) { boyfriend = null; }

		var buildPropSprite = function(obj:Dynamic):FlxSprite
		{
			if (obj == null) return null;
			var oType:String = obj.type != null ? Std.string(obj.type) : 'sprite';
			var rawImg:String = (obj.image != null && Std.string(obj.image).trim().length > 0)
				? Std.string(obj.image).trim()
				: ((obj.assetPath != null && Std.string(obj.assetPath).trim().length > 0)
					? backend.VSliceModCompat.stripLibraryPrefix(Std.string(obj.assetPath)).trim()
					: '');
			var solidCol:String = (obj.solidColor != null) ? Std.string(obj.solidColor).trim() : '';
			if (rawImg.startsWith('#') && solidCol.length == 0)
			{
				solidCol = rawImg;
				rawImg = '';
			}

			var ox:Float = 0.0;
			var oy:Float = 0.0;
			if (Std.isOfType(obj.position, Array) && (cast obj.position : Array<Dynamic>).length >= 2)
			{
				var pa:Array<Dynamic> = cast obj.position;
				ox = Std.parseFloat(Std.string(pa[0]));
				oy = Std.parseFloat(Std.string(pa[1]));
			}
			else
			{
				if (obj.x != null) ox = Std.parseFloat(Std.string(obj.x));
				if (obj.y != null) oy = Std.parseFloat(Std.string(obj.y));
			}
			if (Math.isNaN(ox)) ox = 0.0;
			if (Math.isNaN(oy)) oy = 0.0;

			var sx:Float = 1.0;
			var sy:Float = 1.0;
			if (Std.isOfType(obj.scale, Array) && (cast obj.scale : Array<Dynamic>).length >= 2)
			{
				var sa:Array<Dynamic> = cast obj.scale;
				sx = Std.parseFloat(Std.string(sa[0]));
				sy = Std.parseFloat(Std.string(sa[1]));
			}
			else if (obj.scale != null)
			{
				var sv = Std.parseFloat(Std.string(obj.scale));
				if (!Math.isNaN(sv) && sv > 0) { sx = sv; sy = sv; }
			}
			else
			{
				if (obj.sx != null) sx = Std.parseFloat(Std.string(obj.sx));
				if (obj.sy != null) sy = Std.parseFloat(Std.string(obj.sy));
			}
			if (Math.isNaN(sx) || sx == 0) sx = 1.0;
			if (Math.isNaN(sy) || sy == 0) sy = 1.0;

			var gw:Float = (obj.gw != null) ? Std.parseFloat(Std.string(obj.gw)) : 0.0;
			var gh:Float = (obj.gh != null) ? Std.parseFloat(Std.string(obj.gh)) : 0.0;
			if (Math.isNaN(gw)) gw = 0.0;
			if (Math.isNaN(gh)) gh = 0.0;

			var hasAnims:Bool = Std.isOfType(obj.animations, Array) && (cast obj.animations : Array<Dynamic>).length > 0;
			var spr:FlxSprite = null;
			var loaded = false;

			try
			{
				#if flxanimate
				if (oType == 'animateAtlas' && rawImg.length > 0)
				{
					var animSpr = new flxanimate.PsychFlxAnimate(ox, oy);
					Paths.loadAnimateAtlas(animSpr, rawImg);
					if (animSpr.anim != null)
					{
						var firstAnim:String = obj.firstAnimation != null ? Std.string(obj.firstAnimation) : null;
						if (hasAnims)
						{
							for (a in (cast obj.animations : Array<Dynamic>))
							{
								if (a == null) continue;
								var aid:String = (a.anim != null) ? Std.string(a.anim) : (a.name != null ? Std.string(a.name) : null);
								var pref:String = (a.prefix != null) ? Std.string(a.prefix) : (a.name != null ? Std.string(a.name) : '');
								if (aid == null || aid.length == 0) continue;
								var fps:Int = (a.fps != null ? Std.int(a.fps) : (a.frameRate != null ? Std.int(a.frameRate) : 24));
								var loop = (a.loop != null) ? (a.loop == true) : (a.looped != false);
								if (pref.length > 0)
									animSpr.anim.addBySymbol(aid, pref, fps, loop);
								if (firstAnim == null) firstAnim = aid;
							}
						}
						if (firstAnim != null)
							try { animSpr.anim.play(firstAnim, true); } catch (_:Dynamic) {}
						animSpr.scale.set(sx, sy);
						animSpr.updateHitbox();
						spr = animSpr;
						loaded = true;
					}
					else
					{
						animSpr.destroy();
					}
				}
				#end

				if (!loaded)
				{
					spr = new FlxSprite(ox, oy);
					if (oType == 'square' || (solidCol.length > 0 && rawImg.length == 0))
					{
						var sw:Int = Std.int(Math.max(1, (gw > 0 ? gw : 1.0) * sx));
						var sh:Int = Std.int(Math.max(1, (gh > 0 ? gh : 1.0) * sy));
						var cHex:String = (solidCol.length > 0)
							? solidCol
							: ((obj.color != null && Std.string(obj.color).length > 0) ? Std.string(obj.color) : 'FFFFFF');
						if (!cHex.startsWith('#') && !cHex.startsWith('0x')) cHex = '#' + cHex;
						var colVal:Null<FlxColor> = FlxColor.fromString(cHex);
						spr.makeGraphic(1, 1, colVal != null ? colVal : FlxColor.WHITE);
						spr.setGraphicSize(sw, sh);
						spr.updateHitbox();
						loaded = true;
					}
					else if ((oType == 'animatedSprite' || hasAnims) && rawImg.length > 0)
					{
						var frames = (stageLib != null) ? Paths.getAtlas(rawImg, stageLib) : null;
						if (frames == null) frames = Paths.getAtlas(rawImg);
						if (frames != null)
						{
							spr.frames = frames;
							var firstRegistered:String = null;
							if (hasAnims)
							{
								for (a in (cast obj.animations : Array<Dynamic>))
								{
									if (a == null) continue;
									var animId:String = (a.anim != null) ? Std.string(a.anim) : (a.name != null ? Std.string(a.name) : null);
									var prefix:String = (a.prefix != null) ? Std.string(a.prefix) : (a.name != null ? Std.string(a.name) : '');
									if (animId == null || animId.length == 0) continue;
									var fps:Int = (a.fps != null ? Std.int(a.fps) : (a.frameRate != null ? Std.int(a.frameRate) : 24));
									var loop = (a.loop != null) ? (a.loop == true) : (a.looped != false);
									if (a.indices != null && Std.isOfType(a.indices, Array) && (cast a.indices : Array<Dynamic>).length > 0)
									{
										var idxList:Array<Int> = [for (v in (cast a.indices : Array<Dynamic>)) Std.int(v)];
										if (prefix.length > 0 && frames.frames != null && frames.frames.length > 0 && frames.frames[0].name != null && frames.frames[0].name.startsWith(prefix))
											spr.animation.addByIndices(animId, prefix, idxList, '', fps, loop);
										else if (prefix.length > 0 && spr.frames.getByName(prefix + '0000') != null)
											spr.animation.addByIndices(animId, prefix, idxList, '', fps, loop);
										else
											spr.animation.add(animId, idxList, fps, loop);
									}
									else if (prefix.length > 0)
									{
										spr.animation.addByPrefix(animId, prefix, fps, loop);
									}
									if (firstRegistered == null) firstRegistered = animId;
								}
							}
							var firstAnim:String = obj.firstAnimation != null ? Std.string(obj.firstAnimation)
								: (obj.startingAnimation != null ? Std.string(obj.startingAnimation)
								: (obj.startAnim != null ? Std.string(obj.startAnim) : firstRegistered));
							if (firstAnim != null && spr.animation.exists(firstAnim)) spr.animation.play(firstAnim, true);
							else if (firstRegistered != null && spr.animation.exists(firstRegistered)) spr.animation.play(firstRegistered, true);
							if (gw > 0 || gh > 0) spr.setGraphicSize(Std.int(gw), Std.int(gh));
							else spr.scale.set(sx, sy);
							if (obj.updateHitbox != false && obj.uh != false) spr.updateHitbox();
							loaded = true;
						}
					}

					if (!loaded && rawImg.length > 0)
					{
						var gfx = (stageLib != null) ? Paths.image(rawImg, stageLib) : null;
						if (gfx == null) gfx = Paths.image(rawImg);
						if (gfx != null)
						{
							spr.loadGraphic(gfx);
							if (gw > 0 || gh > 0) spr.setGraphicSize(Std.int(gw), Std.int(gh));
							else spr.scale.set(sx, sy);
							if (obj.updateHitbox != false && obj.uh != false) spr.updateHitbox();
							loaded = true;
						}
					}
				}

				if (!loaded)
				{
					if (spr != null) spr.destroy();
					return null;
				}

				if (Std.isOfType(obj.scroll, Array) && (cast obj.scroll : Array<Dynamic>).length >= 2)
				{
					var sc:Array<Dynamic> = cast obj.scroll;
					spr.scrollFactor.set(Std.parseFloat(Std.string(sc[0])), Std.parseFloat(Std.string(sc[1])));
				}
				else if (obj.sfx != null || obj.sfy != null)
				{
					var sfx = obj.sfx != null ? Std.parseFloat(Std.string(obj.sfx)) : 1.0;
					var sfy = obj.sfy != null ? Std.parseFloat(Std.string(obj.sfy)) : sfx;
					spr.scrollFactor.set(sfx, sfy);
				}
				if (obj.flipX == true) spr.flipX = true;
				if (obj.flipY == true) spr.flipY = true;
				if (obj.alpha != null) spr.alpha = Std.parseFloat(Std.string(obj.alpha));
				if (obj.angle != null) spr.angle = Std.parseFloat(Std.string(obj.angle));
				if (obj.blend != null)
				{
					switch (Std.string(obj.blend).toLowerCase())
					{
						case 'add': spr.blend = openfl.display.BlendMode.ADD;
						case 'multiply': spr.blend = openfl.display.BlendMode.MULTIPLY;
						case 'screen': spr.blend = openfl.display.BlendMode.SCREEN;
						default:
					}
				}
				if (oType != 'square' && solidCol.length == 0 && obj.color != null && Std.string(obj.color).length > 0 && Std.string(obj.color).toUpperCase() != 'FFFFFF')
				{
					var cStr = Std.string(obj.color);
					if (!cStr.startsWith('#') && !cStr.startsWith('0x')) cStr = '#' + cStr;
					var cParsed = FlxColor.fromString(cStr);
					if (cParsed != null) spr.color = cParsed;
				}
				var isPx = PlayState.isPixelStage || (obj.isPixel == true) || (obj.antialiasing == false);
				spr.antialiasing = isPx ? false : ClientPrefs.data.antialiasing;
				spr.cameras = [camViewportGame];
				return spr;
			}
			catch (_:Dynamic)
			{
				if (spr != null) spr.destroy();
				return null;
			}
		};

		var addedGF = false;
		var addedDad = false;
		var addedBF = false;
		if (stJson.objects != null && stJson.objects.length > 0)
		{
			for (obj in stJson.objects)
			{
				if (obj == null) continue;
				var oType:String = obj.type != null ? Std.string(obj.type) : 'sprite';
				if (oType == 'gf' || oType == 'gfGroup') { if (gf != null) { stageGroup.add(gf); addedGF = true; } continue; }
				if (oType == 'dad' || oType == 'dadGroup') { if (dad != null) { stageGroup.add(dad); addedDad = true; } continue; }
				if (oType == 'boyfriend' || oType == 'boyfriendGroup') { if (boyfriend != null) { stageGroup.add(boyfriend); addedBF = true; } continue; }
				var sp = buildPropSprite(obj);
				if (sp != null) stageGroup.add(sp);
			}
		}
		else if (scriptedProps != null && scriptedProps.length > 0)
		{
			var fgProps:Array<Dynamic> = [];
			for (pr in scriptedProps)
			{
				if (pr == null || pr.hud == true) continue;
				if (pr.front == true)
				{
					fgProps.push(pr);
					continue;
				}
				var sp = buildPropSprite(pr);
				if (sp != null) stageGroup.add(sp);
			}
			if (gf != null) { stageGroup.add(gf); addedGF = true; }
			if (dad != null) { stageGroup.add(dad); addedDad = true; }
			if (boyfriend != null) { stageGroup.add(boyfriend); addedBF = true; }
			for (pr in fgProps)
			{
				if (pr.image == null && pr.assetPath == null) continue;
				var sp = buildPropSprite(pr);
				if (sp != null) stageGroup.add(sp);
			}
		}

		// spawn default chars if StageFile left them out
		if (!addedGF && gf != null) stageGroup.add(gf);
		if (!addedDad && dad != null) stageGroup.add(dad);
		if (!addedBF && boyfriend != null) stageGroup.add(boyfriend);

		var camOffDad:Array<Float> = (stJson.camera_opponent != null && stJson.camera_opponent.length >= 2) ? stJson.camera_opponent : [0, 0];
		var camOffBF:Array<Float> = (stJson.camera_boyfriend != null && stJson.camera_boyfriend.length >= 2) ? stJson.camera_boyfriend : [0, 0];
		var camOffGF:Array<Float> = (stJson.camera_girlfriend != null && stJson.camera_girlfriend.length >= 2) ? stJson.camera_girlfriend : [0, 0];

		if (dad != null)
			dadCamPos = [dad.getMidpoint().x + 150 + dad.cameraPosition[0] + camOffDad[0], dad.getMidpoint().y - 100 + dad.cameraPosition[1] + camOffDad[1]];
		if (boyfriend != null)
			bfCamPos = [boyfriend.getMidpoint().x - 100 - boyfriend.cameraPosition[0] + camOffBF[0], boyfriend.getMidpoint().y - 100 + boyfriend.cameraPosition[1] + camOffBF[1]];
		if (gf != null)
			gfCamPos = [gf.getMidpoint().x + gf.cameraPosition[0] + camOffGF[0], gf.getMidpoint().y + gf.cameraPosition[1] + camOffGF[1]];

		var midX = (dadCamPos[0] + bfCamPos[0]) * 0.5;
		var midY = (dadCamPos[1] + bfCamPos[1]) * 0.5;
		camFollow.setPosition(midX, midY);
		updateViewportLayout();
		camViewportGame.snapToTarget();
		updateStageVisibility();
	}

	function rebuildStrums()
	{
		strumGroup.clear();
		playerStrums.clear();
		opponentStrums.clear();
		clearPreviewNotes();

		var cols:Int = curMania + 1;
		var baseY:Float = previewDownScroll ? (720 - 150) : 50;
		var hudW = 1280;
		for (side in 0...2)
		{
			for (i in 0...cols)
			{
				var st = new StrumNote(PlayState.STRUM_X, baseY, i, side, curMania);
				st.downScroll = previewDownScroll;
				var stepScale:Float = PlayState.isPixelStage ? ManiaUtil.getStrumScale(curMania, false) : st.trackedScale;
				var stepW:Float = (curMania == 3) ? Note.swagWidth : (160 * stepScale);
				if (previewMiddleScroll)
				{
					if (side == 1)
					{
						st.x = (hudW - cols * stepW) * 0.5 + stepW * i;
						st.alpha = 1.0;
					}
					else
					{
						var leftCols = Math.floor(cols / 2);
						st.x = (i < leftCols)
							? (24 + stepW * i)
							: (hudW - (cols - leftCols) * stepW - 24 + stepW * (i - leftCols));
						st.alpha = 0.35;
					}
				}
				else
				{
					if (curMania == 3)
						st.x = PlayState.STRUM_X + Note.swagWidth * i + 50 + (hudW * 0.5) * side;
					else
						st.x = (hudW * 0.5 - cols * stepW) * 0.5 + stepW * i + (hudW * 0.5) * side;
					st.alpha = 1.0;
				}
				// scrollFactor = (1, 1) so scaled camViewportHUD centers the 1280x720 playfield
				st.scrollFactor.set(1, 1);
				st.cameras = [camViewportHUD];
				strumGroup.add(st);
				if (side == 1) playerStrums.add(st);
				else opponentStrums.add(st);
			}
		}
		runtime.baselinesCaptured = false;
		runtime.captureBaselines(playerStrums, opponentStrums, previewDownScroll, camViewportHUD, previewMiddleScroll);
	}

	function clearPreviewNotes(destroyPool:Bool = false)
	{
		for (item in activePreviewNotes)
		{
			if (item.note != null)
				item.note.kill();
		}
		activePreviewNotes = [];
		if (destroyPool && previewNotePool != null)
		{
			for (n in previewNotePool.members)
				if (n != null) n.destroy();
			previewNotePool.clear();
		}
	}

	function tryLoadExistingModchart(modDir:String, songName:String):ModchartProject
	{
		#if (MODS_ALLOWED && sys)
		var folder:String = (modDir != null && modDir.length > 0) ? modDir : DEFAULT_EXPORT_MOD;
		var luaPath:String = Paths.mods(folder + '/data/' + songName + '/modchart.lua');
		if (FileSystem.exists(luaPath))
		{
			try
			{
				var p = ModchartData.extractFromHybridLua(File.getContent(luaPath));
				if (p != null) return p;
			}
			catch (_:Dynamic) {}
		}
		var jsonPath:String = Paths.mods(folder + '/data/' + songName + '/modchart.json');
		if (FileSystem.exists(jsonPath))
		{
			try
			{
				var p = ModchartData.fromJson(File.getContent(jsonPath));
				if (p != null) return p;
			}
			catch (_:Dynamic) {}
		}
		#end
		return null;
	}

	// playback, scrubbing, and live preview

	function togglePlay()
	{
		if (isPlaying) pauseAudio();
		else playAudio();
	}

	function playAudio()
	{
		isPlaying = true;
		if (instSound != null)
		{
			instSound.play(true, songPosMs);
			instSound.volume = 0.85;
		}
		if (vocalsSound != null)
		{
			vocalsSound.play(true, songPosMs);
			vocalsSound.volume = 0.85;
		}
		if (oppVocalsSound != null)
		{
			oppVocalsSound.play(true, songPosMs);
			oppVocalsSound.volume = 0.85;
		}
		syncTriggerCursor();
	}

	function pauseAudio()
	{
		isPlaying = false;
		if (instSound != null) instSound.pause();
		if (vocalsSound != null) vocalsSound.pause();
		if (oppVocalsSound != null) oppVocalsSound.pause();
	}

	function stopAudio()
	{
		isPlaying = false;
		if (instSound != null) { instSound.stop(); instSound.destroy(); instSound = null; }
		if (vocalsSound != null) { vocalsSound.stop(); vocalsSound.destroy(); vocalsSound = null; }
		if (oppVocalsSound != null) { oppVocalsSound.stop(); oppVocalsSound.destroy(); oppVocalsSound = null; }
	}

	function seekToBeat(beat:Float, autoSelectKf:Bool = true)
	{
		var totalB = Math.max(32.0, Conductor.getBeat(songLengthMs));
		curBeatFloat = Math.max(0.0, Math.min(totalB, beat));
		songPosMs = Math.max(0.0, Conductor.beatToSeconds(curBeatFloat));
		syncConductorBpmAt(songPosMs);
		Conductor.songPosition = songPosMs;

		if (isPlaying)
		{
			if (instSound != null) instSound.time = songPosMs;
			if (vocalsSound != null) vocalsSound.time = songPosMs;
			if (oppVocalsSound != null) oppVocalsSound.time = songPosMs;
		}
		syncTriggerCursor();
		lastIntBeat = Math.floor(curBeatFloat);

		// auto-select keyframe under playhead on active track so inspector stays synced
		if (autoSelectKf && project != null && timeline != null && timeline.selectedTrackIdx >= 0 && timeline.selectedTrackIdx < project.tracks.length)
		{
			var tr = project.tracks[timeline.selectedTrackIdx];
			var foundKf = -1;
			for (k in 0...tr.keyframes.length)
			{
				if (Math.abs(tr.keyframes[k].beat - curBeatFloat) <= 0.04)
				{
					foundKf = k;
					break;
				}
			}
			timeline.selectedKfIdx = foundKf;
			inspector.selectedKfIdx = foundKf;
			inspector.curBeat = curBeatFloat;
			inspector.refreshUI();
		}
	}

	function refreshRuntimeImmediate()
	{
		if (runtime == null) return;
		runtime.update(
			curBeatFloat, 0.0,
			playerStrums, opponentStrums,
			camViewportGame, camViewportHUD,
			1280, 720,
			true,
			[camViewportGame, camViewportHUD]
		);
		updatePreviewNotes();
	}

	function syncTriggerCursor()
	{
		_lastTriggeredNoteIdx = 0;
		while (_lastTriggeredNoteIdx < previewNotesData.length && previewNotesData[_lastTriggeredNoteIdx].time < songPosMs)
			_lastTriggeredNoteIdx++;
	}

	override public function update(elapsed:Float)
	{
		// toast fade
		if (toastTimer > 0)
		{
			toastTimer -= elapsed;
			if (toastTimer <= 0)
			{
				toastBg.visible = false;
				toastTxt.visible = false;
			}
		}

		// rolling autosave every 60s when project has unsaved edits
		if (_modchartDirty && project != null)
		{
			_autoSaveTimer += elapsed;
			if (_autoSaveTimer >= 60.0)
			{
				_autoSaveTimer = 0.0;
				saveRollingBackup(true);
			}
		}

		// advance playback time & keep Conductor BPM synced before super.update(elapsed)
		if (isPlaying)
		{
			if (instSound != null && instSound.playing)
				songPosMs = instSound.time;
			else
				songPosMs += elapsed * 1000.0;

			if (songPosMs >= songLengthMs)
			{
				songPosMs = 0.0;
				seekToBeat(0.0);
			}
			syncConductorBpmAt(songPosMs);
			curBeatFloat = Math.max(0.0, Conductor.getBeat(songPosMs));

			// loop A-B check
			if (timeline.loopEnabled && timeline.loopEndBeat > timeline.loopStartBeat && curBeatFloat >= timeline.loopEndBeat)
			{
				seekToBeat(timeline.loopStartBeat);
			}
		}
		else
		{
			syncConductorBpmAt(songPosMs);
		}
		Conductor.songPosition = songPosMs;
		super.update(elapsed);

		// Character beat dance & singing animation
		updateCharactersPreview(elapsed);

		// evaluate shared deterministic ModchartRuntime (logical 1280x720 playfield)
		runtime.update(
			curBeatFloat, elapsed,
			playerStrums, opponentStrums,
			camViewportGame, camViewportHUD,
			1280, 720,
			true,
			[camViewportGame, camViewportHUD]
		);

		updatePreviewNotes();

		var totalB = Math.max(32.0, Conductor.getBeat(songLengthMs));
		inspector.curBeat = curBeatFloat;
		inspector.snapStep = timeline.getSnapBeat();
		timeline.syncState(curBeatFloat, isPlaying, Conductor.getBPMFromSeconds(songPosMs).bpm, totalB);

		updateStrumQuickBar();
		handleKeyboardShortcuts();
		var consumed:Bool = handleTopBarInput();
		if (!consumed) consumed = handleStrumQuickBarInput();
		if (!consumed && !hideEditorChrome) consumed = timeline.handleInput();
		if (!consumed && !hideEditorChrome && inspectorOpen) consumed = inspector.handleInput();
		if (!consumed) handleViewportStrumDrag();
	}

	function updateCharactersPreview(elapsed:Float)
	{
		// smooth section-based camera pan (Dad / BF / GF) just like live PlayState
		for (sec in sectionCamData)
		{
			if (songPosMs >= sec.startMs && songPosMs < sec.endMs)
			{
				if (sec.gfSection) camFollow.setPosition(gfCamPos[0], gfCamPos[1]);
				else if (sec.mustHit) camFollow.setPosition(bfCamPos[0], bfCamPos[1]);
				else camFollow.setPosition(dadCamPos[0], dadCamPos[1]);
				break;
			}
		}

		var curB = Math.floor(curBeatFloat);
		if (isPlaying && curB != lastIntBeat)
		{
			lastIntBeat = curB;
			for (ch in [gf, dad, boyfriend])
			{
				if (ch == null) continue;
				var animName:String = ch.getAnimationName();
				if (animName == null || !animName.startsWith('sing') || ch.holdTimer > Conductor.stepCrochet * 0.0011 * ch.singDuration)
					ch.dance();
			}
		}

		// trigger strum confirm + character singing when playing
		if (isPlaying && botplayPreview)
		{
			var cols:Int = curMania + 1;
			while (_lastTriggeredNoteIdx < previewNotesData.length && previewNotesData[_lastTriggeredNoteIdx].time <= songPosMs)
			{
				var nd = previewNotesData[_lastTriggeredNoteIdx++];
				var grp = nd.mustPress ? playerStrums : opponentStrums;
				if (nd.lane >= 0 && nd.lane < grp.length)
				{
					var st = grp.members[nd.lane];
					if (st != null)
					{
						st.playAnim('confirm', true);
						st.resetAnim = 0.14;
					}
				}
				var ch:Character = nd.gfNote ? gf : (nd.mustPress ? boyfriend : dad);
				if (ch != null)
				{
					var animDir:Int = ManiaUtil.getLaneAnimSet(curMania, nd.lane).dir;
					var singAnims:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
					ch.playAnim(singAnims[animDir % 4], true);
					ch.holdTimer = 0;
				}
			}
		}
	}

	function updatePreviewNotes()
	{
		var songSpeed:Float = (curSong != null && curSong.speed > 0.1) ? curSong.speed : 2.2;
		var spawnAheadMs = 2100.0 / Math.max(0.5, songSpeed);
		var killBehindMs:Float = botplayPreview ? 20.0 : 350.0;

		// recycle all previous frame preview notes (simple window = scrubbable)
		for (item in activePreviewNotes)
			if (item.note != null) item.note.kill();
		activePreviewNotes = [];

		// look back by maxSustainMs so LONG sustains never disappear while their head has already passed
		var lo = 0;
		var hi:Int = previewNotesData.length;
		var targetStart:Float = songPosMs - Math.max(killBehindMs, maxSustainMs + 60.0);
		while (lo < hi)
		{
			var mid:Int = (lo + hi) >> 1;
			if (previewNotesData[mid].time < targetStart) lo = mid + 1;
			else hi = mid;
		}

		var count = 0;
		var idx:Int = lo;
		var sg = sustainPreviewShape != null ? sustainPreviewShape.graphics : null;
		if (sg != null) sg.clear();
		var drewAnySustain = false;
		var laneCols:Array<Int> = [0xC24B99, 0x00FFFF, 0x12FA05, 0xF9393F, 0x999999, 0xFFFF00, 0x8B4AFF, 0xFF0000, 0x0033FF];

		while (idx < previewNotesData.length && count < 96)
		{
			var nd = previewNotesData[idx++];
			if (nd.time > songPosMs + spawnAheadMs) break;
			var endTime:Float = nd.time + nd.sustainLen;
			if (endTime < songPosMs - (botplayPreview ? 15.0 : killBehindMs)) continue;

			var strumGrp = nd.mustPress ? playerStrums : opponentStrums;
			if (nd.lane < 0 || nd.lane >= strumGrp.length) continue;
			var st:StrumNote = strumGrp.members[nd.lane];
			if (st == null) continue;

			if (nd.sustainLen > 10.0 && sg != null && st.alpha > 0.02)
			{
				var startT:Float = (botplayPreview && songPosMs > nd.time) ? songPosMs : nd.time;
				if (endTime > startT + 4.0)
				{
					var poses = nd.mustPress ? runtime.playerPoses : runtime.opponentPoses;
					var pose = (nd.lane < poses.length) ? poses[nd.lane] : null;
					var cols:Int = curMania + 1;
					var stCX = st.x + st.width * 0.5;
					var stCY = st.y + st.height * 0.5;

					var rgbArr = ManiaUtil.getNoteRGB(curMania, nd.lane, PlayState.isPixelStage);
					var fallbackCol:Int = laneCols[ManiaUtil.getColorIndex(curMania, nd.lane) % laneCols.length];
					var bodyCol:Int = (rgbArr != null && rgbArr.length >= 1) ? (rgbArr[0] & 0xFFFFFF) : fallbackCol;
					var coreCol:Int = (rgbArr != null && rgbArr.length >= 2) ? (rgbArr[1] & 0xFFFFFF) : 0xFFFFFF;
					var borderCol:Int = (rgbArr != null && rgbArr.length >= 3) ? (rgbArr[2] & 0xFFFFFF) : 0x0B0F1A;

					var SEGS:Int = runtime.isActive ? 14 : 2;
					_susPtsX.resize(0);
					_susPtsY.resize(0);
					for (s in 0...(SEGS + 1))
					{
						var tSample:Float = startT + (endTime - startT) * (s / SEGS);
						var px:Float;
						var py:Float;
						if (runtime.isActive && pose != null)
						{
							backend.modchart.ModchartModifiers.computeNoteSample(
								runtime.evalState, nd.mustPress, nd.lane, cols,
								tSample - songPosMs, songSpeed,
								stCX, stCY, pose, 1280, 720, curBeatFloat, _sustainEvalBuf
							);
							px = _sustainEvalBuf.x;
							py = _sustainEvalBuf.y;
						}
						else
						{
							var d = 0.45 * (tSample - songPosMs) * songSpeed;
							px = stCX;
							py = stCY + (st.downScroll ? -d : d);
						}
						_susPtsX.push(px);
						_susPtsY.push(py);
					}

					var baseW = 30.0 * Math.max(0.35, st.trackedScale / 0.7);
					var aBase = Math.max(0.0, Math.min(1.0, st.alpha));

					// layer 1: dark/colored high-contrast outer outline
					sg.lineStyle(baseW + 8.0, borderCol, aBase * 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
					for (s in 0..._susPtsX.length)
					{
						if (s == 0) sg.moveTo(_susPtsX[s], _susPtsY[s]);
						else sg.lineTo(_susPtsX[s], _susPtsY[s]);
					}

					// layer 2: saturated main sustain body
					sg.lineStyle(baseW, bodyCol, aBase * 0.90, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
					for (s in 0..._susPtsX.length)
					{
						if (s == 0) sg.moveTo(_susPtsX[s], _susPtsY[s]);
						else sg.lineTo(_susPtsX[s], _susPtsY[s]);
					}

					// layer 3: bright inner specular stripe for instant readability on any background
					sg.lineStyle(baseW * 0.34, coreCol, aBase * 0.65, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
					for (s in 0..._susPtsX.length)
					{
						if (s == 0) sg.moveTo(_susPtsX[s], _susPtsY[s]);
						else sg.lineTo(_susPtsX[s], _susPtsY[s]);
					}

					drewAnySustain = true;
				}
			}

			if (botplayPreview && nd.time < songPosMs - 15) continue;

			var n:Note = getOrSpawnPreviewNote(nd);
			if (n == null) continue;
			n.followStrumNote(st, Conductor.crochet, songSpeed);
			if (runtime.isActive)
				runtime.applyToNote(n, st, songPosMs, songSpeed, 1280, 720);
			activePreviewNotes.push({note: n, data: nd});
			count++;
		}

		if (sustainPreviewBmp != null)
		{
			sustainPreviewBmp.fillRect(sustainPreviewBmp.rect, 0x00000000);
			if (drewAnySustain && sustainPreviewShape != null)
				sustainPreviewBmp.draw(sustainPreviewShape);
			sustainPreviewSpr.dirty = true;
		}
	}

	function getOrSpawnPreviewNote(nd:PreviewNoteData):Note
	{
		// match recycled notes by lane & mania because Note.loadNoteAnims only registers that lane's animation
		var n:Note = null;
		for (cand in previewNotePool.members)
		{
			if (cand != null && !cand.alive && cand.noteData == nd.lane && cand.mania == curMania)
			{
				n = cand;
				break;
			}
		}
		if (n == null)
		{
			n = new Note(nd.time, nd.lane, null, false, true);
			n.scrollFactor.set(1, 1);
			n.cameras = [camViewportHUD];
			previewNotePool.add(n);
		}
		else
		{
			n.revive();
			n.strumTime = nd.time;
		}
		var animSet = ManiaUtil.getLaneAnimSet(curMania, nd.lane);
		if (n.animation != null && n.animation.exists(animSet.col + 'Scroll'))
			n.animation.play(animSet.col + 'Scroll', true);
		n.defaultRGB();
		n.scrollFactor.set(1, 1);
		n.mustPress = nd.mustPress;
		n.copyX = true;
		n.copyY = true;
		n.copyAngle = true;
		n.copyAlpha = true;
		n.visible = true;
		return n;
	}

	// direct on-screen strum drag gizmo

	function getViewportWorldPointer():{x:Float, y:Float, sx:Float, sy:Float, inside:Bool}
	{
		var uiPt = MiuixUI.getPointerPos(camUI);
		var sx:Float = uiPt.x;
		var sy:Float = uiPt.y;
		#if mobile
		if (FlxG.touches.list.length > 0 && FlxG.touches.list[0] != null)
		{
			var tp = FlxG.touches.list[0].getScreenPosition(camUI);
			sx = tp.x;
			sy = tp.y;
			tp.put();
		}
		#end
		var inside = (sx >= viewX && sx <= viewX + viewW && sy >= viewY && sy <= viewY + viewH);
		var safeW = Math.max(1.0, viewW);
		var safeH = Math.max(1.0, viewH);
		var wx = ((sx - viewX) / safeW) * 1280.0;
		var wy = ((sy - viewY) / safeH) * 720.0;
		return {x: wx, y: wy, sx: sx, sy: sy, inside: inside};
	}

	function resolveDragTarget(isPlayer:Bool, lane:Int):String
	{
		if (dragScopeMode == 2) return 'all';
		if (dragScopeMode == 1 || FlxG.keys.pressed.SHIFT) return isPlayer ? 'player' : 'opponent';
		return (isPlayer ? 'p:' : 'o:') + lane;
	}

	function evalExistingTrack(modId:String, target:String, beat:Float, fallback:Float):Float
	{
		if (project == null || project.tracks == null) return fallback;
		for (tr in project.tracks)
		{
			if (tr != null && tr.mod == modId && tr.target == target)
				return ModchartEasing.evaluateTrack(tr, beat, fallback);
		}
		return fallback;
	}

	function rotateStrumByDelta(isPlayer:Bool, lane:Int, deltaDeg:Float)
	{
		if (isPlaying) pauseAudio();
		var tgt:String = resolveDragTarget(isPlayer, lane);
		var b:Float = _draggingStrum ? _dragStrumBeat : timeline.snapBeat(curBeatFloat);
		seekToBeat(b, false);
		saveUndoSnapshot();
		var trA = ModchartData.findOrCreateTrack(project, 'strumAngle', tgt);
		var curAng:Float = ModchartEasing.evaluateTrack(trA, b, 0.0);
		var nextAng:Float = curAng + deltaDeg;
		var kfA = ModchartData.upsertKeyframe(trA, b, nextAng, 0.0, 'quadOut');
		timeline.selectedTrackIdx = project.tracks.indexOf(trA);
		timeline.selectedKfIdx = trA.keyframes.indexOf(kfA);
		timeline.ensureTrackVisible(timeline.selectedTrackIdx);
		inspector.selectedTrackIdx = timeline.selectedTrackIdx;
		inspector.selectedKfIdx = timeline.selectedKfIdx;
		timeline.markDirty();
		inspector.refreshUI();
		refreshRuntimeImmediate();
		showToast(ModchartData.targetLabel(tgt) + ' Angle: ' + Std.int(nextAng) + ' deg @ Beat ' + b, 1.2);
	}

	function handleViewportStrumDrag()
	{
		var pt = getViewportWorldPointer();
		var ySign:Float = previewDownScroll ? -1.0 : 1.0;

		// active right-Click drag rotation
		if (_rightRotatingStrum)
		{
			if (!FlxG.mouse.pressedRight)
			{
				_rightRotatingStrum = false;
				_dragStrumUndoPushed = false;
				return;
			}
			var deltaDeg:Float = Math.round((pt.sx - _dragStrumStartScreenX) * 0.8);
			if (Math.abs(deltaDeg) >= 1)
			{
				if (!_dragStrumUndoPushed)
				{
					saveUndoSnapshot();
					_dragStrumUndoPushed = true;
				}
				if (Math.abs(curBeatFloat - _dragStrumBeat) > 0.0005)
					seekToBeat(_dragStrumBeat, false);
				var trA = ModchartData.findOrCreateTrack(project, 'strumAngle', _dragStrumTarget);
				var nextAng:Float = _dragStrumBaseAng + deltaDeg;
				var kfA = ModchartData.upsertKeyframe(trA, _dragStrumBeat, nextAng, 0.0, 'quadOut');
				timeline.selectedTrackIdx = project.tracks.indexOf(trA);
				timeline.selectedKfIdx = trA.keyframes.indexOf(kfA);
				inspector.selectedTrackIdx = timeline.selectedTrackIdx;
				inspector.selectedKfIdx = timeline.selectedKfIdx;
				timeline.markDirty();
				inspector.refreshUI();
				refreshRuntimeImmediate();
				showToast(ModchartData.targetLabel(_dragStrumTarget) + ' Angle: ' + Std.int(nextAng) + ' deg @ Beat ' + _dragStrumBeat, 0.8);
			}
			return;
		}

		// active left-Click drag move (ALSO supports scrolling mouse wheel while holding to rotate)
		if (_draggingStrum)
		{
			if (FlxG.mouse.wheel != 0)
			{
				var stepDeg:Float = FlxG.keys.pressed.SHIFT ? 5.0 : 15.0;
				rotateStrumByDelta(_dragStrumIsPlayer, _dragStrumLane, FlxG.mouse.wheel > 0 ? stepDeg : -stepDeg);
			}

			var stillDown:Bool = MiuixUI.isPointerPressed();
			if (!stillDown)
			{
				_draggingStrum = false;
				_dragStrumUndoPushed = false;
				return;
			}

			var safeScale = Math.max(0.15, viewScale);
			var rawScreenDist:Float = Math.abs(pt.sx - _dragStrumStartScreenX) + Math.abs(pt.sy - _dragStrumStartScreenY);
			var dx:Float = Math.round((pt.sx - _dragStrumStartScreenX) / safeScale);
			var dy:Float = Math.round(((pt.sy - _dragStrumStartScreenY) / safeScale) * ySign);
			// deadzone (>= 3px) so a simple tap/select never pollutes the timeline with empty strumX/strumY tracks
			if (_dragStrumUndoPushed || rawScreenDist >= 3.0)
			{
				if (!_dragStrumUndoPushed)
				{
					saveUndoSnapshot();
					_dragStrumUndoPushed = true;
				}
				if (Math.abs(curBeatFloat - _dragStrumBeat) > 0.0005)
					seekToBeat(_dragStrumBeat, false);

				var trX = ModchartData.findOrCreateTrack(project, 'strumX', _dragStrumTarget);
				var trY = ModchartData.findOrCreateTrack(project, 'strumY', _dragStrumTarget);
				var newX:Float = _dragStrumBaseOffX + dx;
				var newY:Float = _dragStrumBaseOffY + dy;
				var kfX = ModchartData.upsertKeyframe(trX, _dragStrumBeat, newX, 0.0, 'quadOut');
				ModchartData.upsertKeyframe(trY, _dragStrumBeat, newY, 0.0, 'quadOut');
				timeline.selectedTrackIdx = project.tracks.indexOf(trX);
				timeline.selectedKfIdx = trX.keyframes.indexOf(kfX);
				timeline.ensureTrackVisible(timeline.selectedTrackIdx);
				inspector.selectedTrackIdx = timeline.selectedTrackIdx;
				inspector.selectedKfIdx = timeline.selectedKfIdx;
				timeline.markDirty();
				inspector.refreshUI();
				refreshRuntimeImmediate();
				showToast(ModchartData.targetLabel(_dragStrumTarget) + '  |  X: ' + Std.int(newX) + '  Y: ' + Std.int(newY) + '  @ Beat ' + _dragStrumBeat, 0.8);
			}

			var grp = _dragStrumIsPlayer ? playerStrums : opponentStrums;
			if (_dragStrumLane >= 0 && _dragStrumLane < grp.length)
			{
				var st = grp.members[_dragStrumLane];
				if (st != null)
				{
					strumSelBox.setPosition(st.x - 5, st.y - 5);
					strumSelBox.visible = true;
				}
			}
			return;
		}

		// hover detection on strums (using generous hit padding)
		var hoveredSide = -1;
		var hoveredLane = -1;
		if (pt.inside)
		{
			for (side in 0...2)
			{
				var grp = (side == 1) ? playerStrums : opponentStrums;
				for (i in 0...grp.length)
				{
					var st = grp.members[i];
					if (st == null || !st.visible) continue;
					if (pt.x >= st.x - 10 && pt.x <= st.x + st.width + 10 && pt.y >= st.y - 10 && pt.y <= st.y + st.height + 10)
					{
						hoveredSide = side;
						hoveredLane = i;
						break;
					}
				}
				if (hoveredSide >= 0) break;
			}
		}

		var visSide:Int = (hoveredSide >= 0) ? hoveredSide : selectedStrumSide;
		var visLane:Int = (hoveredSide >= 0) ? hoveredLane : selectedStrumLane;
		if (visSide >= 0 && visLane >= 0)
		{
			var vGrp = (visSide == 1) ? playerStrums : opponentStrums;
			if (visLane < vGrp.length && vGrp.members[visLane] != null)
			{
				var st = vGrp.members[visLane];
				strumSelBox.setPosition(st.x - 5, st.y - 5);
				strumSelBox.visible = true;
			}
			else strumSelBox.visible = false;
		}
		else strumSelBox.visible = false;

		// mouse wheel rotation OR Q/E keys
		var rotSide:Int = (hoveredSide >= 0) ? hoveredSide : (pt.inside ? selectedStrumSide : -1);
		var rotLane:Int = (hoveredSide >= 0) ? hoveredLane : (pt.inside ? selectedStrumLane : -1);
		if (rotSide >= 0 && rotLane >= 0)
		{
			var stepDeg:Float = FlxG.keys.pressed.SHIFT ? 5.0 : 15.0;
			if (FlxG.mouse.wheel != 0)
			{
				selectedStrumSide = rotSide;
				selectedStrumLane = rotLane;
				rotateStrumByDelta(rotSide == 1, rotLane, FlxG.mouse.wheel > 0 ? stepDeg : -stepDeg);
				return;
			}
			if (FlxG.keys.justPressed.Q)
			{
				rotateStrumByDelta(rotSide == 1, rotLane, -stepDeg);
				return;
			}
			if (FlxG.keys.justPressed.E)
			{
				rotateStrumByDelta(rotSide == 1, rotLane, stepDeg);
				return;
			}
		}

		// right-Click drag to rotate hovered/selected strum
		if (FlxG.mouse.justPressedRight && rotSide >= 0 && rotLane >= 0 && pt.inside)
		{
			if (isPlaying) pauseAudio();
			var isP = (rotSide == 1);
			selectedStrumSide = rotSide;
			selectedStrumLane = rotLane;
			var tgt:String = resolveDragTarget(isP, rotLane);
			var b:Float = timeline.snapBeat(curBeatFloat);
			seekToBeat(b, false);
			_rightRotatingStrum = true;
			_dragStrumIsPlayer = isP;
			_dragStrumLane = rotLane;
			_dragStrumTarget = tgt;
			_dragStrumBeat = b;
			_dragStrumStartScreenX = pt.sx;
			_dragStrumBaseAng = evalExistingTrack('strumAngle', tgt, b, 0.0);
			_dragStrumUndoPushed = false;
			return;
		}

		// left-Click / touch to select / drag / double-Click reset
		if (!MiuixUI.isPointerJustPressed() || !pt.inside) return;

		if (hoveredSide < 0)
		{
			// clicking empty viewport clears strum selection
			selectedStrumSide = -1;
			selectedStrumLane = -1;
			return;
		}

		if (isPlaying) pauseAudio();

		var isP = (hoveredSide == 1);
		selectedStrumSide = hoveredSide;
		selectedStrumLane = hoveredLane;
		var tgt:String = resolveDragTarget(isP, hoveredLane);
		var b:Float = timeline.snapBeat(curBeatFloat);
		seekToBeat(b, false);

		_lastClickTime = 0;
		_lastClickStrumKey = (isP ? 'p:' : 'o:') + hoveredLane;

		_draggingStrum = true;
		_dragStrumIsPlayer = isP;
		_dragStrumLane = hoveredLane;
		_dragStrumTarget = tgt;
		_dragStrumBeat = b;
		_dragStrumStartScreenX = pt.sx;
		_dragStrumStartScreenY = pt.sy;
		_dragStrumBaseOffX = evalExistingTrack('strumX', _dragStrumTarget, b, 0.0);
		_dragStrumBaseOffY = evalExistingTrack('strumY', _dragStrumTarget, b, 0.0);
		_dragStrumUndoPushed = false;
	}

	// top bar, keyboard shortcuts, save

	function handleTopBarInput():Bool
	{
		var pt = MiuixUI.getPointerPos(camUI);
		if (pt.y > topBarH + 2) return false;
		if (!MiuixUI.isPointerJustPressed()) return false;

		for (b in topBtns)
		{
			if (pt.x >= b.bg.x && pt.x <= b.bg.x + b.bg.width && pt.y >= b.bg.y && pt.y <= b.bg.y + b.bg.height)
			{
				handleTopAction(b.id);
				return true;
			}
		}
		return true;
	}

	function handleTopAction(id:String)
	{
		switch (id)
		{
			case 'songs':
				openFreeplaySongPicker();

			case 'playtest':
				launchPlaytest(0.0);

			case 'playtestHere':
				launchPlaytest(songPosMs);

			case 'saveLua':
				saveHybridLuaToDisk();

			case 'dragScope':
				dragScopeMode = (dragScopeMode + 1) % 3;
				var lbl:String = dragScopeMode == 0 ? 'Drag:1' : (dragScopeMode == 1 ? 'Drag:Side' : 'Drag:All');
				for (b in topBtns) if (b.id == 'dragScope') b.txt.text = lbl;
				showToast('Mouse Drag Mode: ' + (dragScopeMode == 0 ? 'Single Arrow' : (dragScopeMode == 1 ? 'Whole Side (BF/Opp)' : 'All Arrows')));

			case 'undo':
				performUndo();

			case 'redo':
				performRedo();

			case 'scroll':
				// cycle: upscroll -> downscroll -> middle upscroll -> middle downscroll
				if (!previewMiddleScroll && !previewDownScroll) { previewDownScroll = true; }
				else if (!previewMiddleScroll && previewDownScroll) { previewMiddleScroll = true; previewDownScroll = false; }
				else if (previewMiddleScroll && !previewDownScroll) { previewDownScroll = true; }
				else { previewMiddleScroll = false; previewDownScroll = false; }
				updateScrollModeLabel();
				rebuildStrums();
				showToast('Scroll: ' + (previewMiddleScroll ? 'Middle ' : '') + (previewDownScroll ? 'Downscroll' : 'Upscroll'));

			case 'stage':
				showStageBg = !showStageBg;
				for (b in topBtns) if (b.id == 'stage') b.txt.text = showStageBg ? 'Stage' : 'Dark';
				updateStageVisibility();

			case 'bot':
				botplayPreview = !botplayPreview;
				for (b in topBtns)
				{
					if (b.id == 'bot')
					{
						b.txt.text = botplayPreview ? 'Bot' : 'NoBot';
						b.bg.color = botplayPreview ? 0xFF2F6FE4 : 0xFF20252E;
					}
				}
				showToast(botplayPreview ? 'Botplay preview ON' : 'Botplay preview OFF', 1.2);

			case 'panel':
				toggleInspectorOpen();

			case 'hideUI':
				toggleChromeVisibility();

			case 'exit':
				exitEditor();
		}
	}

	function openFreeplaySongPicker()
	{
		pauseAudio();
		if (_modchartDirty) saveRollingBackup(true);
		pendingPickerReturnCtx = {
			fromPlayState: (_initCtx != null && _initCtx.fromPlayState),
			song: curSong,
			songName: curSongName,
			difficulty: curDifficulty,
			modDir: curModDir,
			startBeat: curBeatFloat,
			existingProject: project != null ? ModchartData.cloneProject(project) : null
		};
		FreeplayState.onlineSelectMode = false;
		FreeplayState.modchartSelectMode = true;
		FreeplayState.currentCategory = null;
		FreeplayState.currentModFilter = null;
		FreeplayState.favoritesOnly = false;
		FlxG.mouse.visible = false;
		if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
			MusicBeatState.switchState(new FreeplayCategoryState());
		else
			MusicBeatState.switchState(new FreeplayState());
	}

	function updateStageVisibility()
	{
		darkGridBg.visible = !showStageBg;
		stageGroup.visible = showStageBg;
		if (gf != null) gf.visible = showStageBg;
		if (dad != null) dad.visible = showStageBg;
		if (boyfriend != null) boyfriend.visible = showStageBg;
	}

	function toggleChromeVisibility()
	{
		hideEditorChrome = !hideEditorChrome;
		timeline.visible = !hideEditorChrome;
		inspector.visible = !hideEditorChrome && inspectorOpen;
		for (b in topBtns) if (b.id == 'hideUI') b.txt.text = hideEditorChrome ? 'Show' : 'Hide';
		updateViewportLayout();
		updateStrumQuickBar();
	}

	function handleKeyboardShortcuts()
	{
		if (FlxG.keys.justPressed.SPACE)
			togglePlay();

		if (FlxG.keys.justPressed.TAB)
			toggleChromeVisibility();

		if (FlxG.keys.justPressed.LEFT)
		{
			var step:Float = timeline.getSnapBeat() > 0 ? timeline.getSnapBeat() : 0.5;
			seekToBeat(curBeatFloat - (FlxG.keys.pressed.SHIFT ? 4.0 : step));
		}
		if (FlxG.keys.justPressed.RIGHT)
		{
			var step:Float = timeline.getSnapBeat() > 0 ? timeline.getSnapBeat() : 0.5;
			seekToBeat(curBeatFloat + (FlxG.keys.pressed.SHIFT ? 4.0 : step));
		}
		if (FlxG.keys.justPressed.HOME)
			seekToBeat(0.0);

		if (FlxG.keys.justPressed.K)
			timeline.addKeyframeAtPlayhead();

		if (FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE)
			timeline.deleteSelectedKeyframe();

		if (FlxG.keys.justPressed.L)
		{
			timeline.loopEnabled = !timeline.loopEnabled;
			timeline.markDirty();
		}
		if (FlxG.keys.justPressed.LBRACKET)
		{
			timeline.loopStartBeat = timeline.snapBeat(curBeatFloat);
			if (timeline.loopEndBeat <= timeline.loopStartBeat) timeline.loopEndBeat = timeline.loopStartBeat + 8.0;
			timeline.loopEnabled = true;
			timeline.markDirty();
		}
		if (FlxG.keys.justPressed.RBRACKET)
		{
			timeline.loopEndBeat = Math.max(timeline.loopStartBeat + 0.5, timeline.snapBeat(curBeatFloat));
			timeline.loopEnabled = true;
			timeline.markDirty();
		}

		if (FlxG.keys.pressed.CONTROL)
		{
			if (FlxG.keys.justPressed.Z) performUndo();
			if (FlxG.keys.justPressed.Y) performRedo();
			if (FlxG.keys.justPressed.S) saveHybridLuaToDisk();
			if (FlxG.keys.justPressed.C) { timeline.copySelectedKeyframe(); showToast('Copied keyframe'); }
			if (FlxG.keys.justPressed.V) { timeline.pasteKeyframeAtPlayhead(); showToast('Pasted keyframe'); }
		}

		if (FlxG.keys.justPressed.F5)
			launchPlaytest(FlxG.keys.pressed.SHIFT ? 0.0 : songPosMs);

		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			if (hideEditorChrome) toggleChromeVisibility();
			else exitEditor();
		}
	}

	function saveRollingBackup(silent:Bool = false)
	{
		if (project == null || curSongName == null || curSongName.length == 0) return;
		var snapPath:String = backend.EditorAutosave.saveSnapshot('modchart', curSongName, 'json', ModchartData.toJson(project, false));
		if (!silent && snapPath != null)
			showToast('Autosaved backup', 1.2);
	}

	function saveUndoSnapshot()
	{
		if (project == null) return;
		undoStack.push(ModchartData.toJson(project, false));
		if (undoStack.length > 40) undoStack.shift();
		redoStack = [];
		_modchartDirty = true;
	}

	function applyRestoredProject(restored:ModchartProject, toastMsg:String)
	{
		project = restored;
		runtime.resetVisuals(playerStrums, opponentStrums, camViewportGame, camViewportHUD);
		runtime.setProject(project);
		timeline.setProject(project);
		inspector.project = project;
		inspector.selectedTrackIdx = timeline.selectedTrackIdx;
		inspector.selectedKfIdx = timeline.selectedKfIdx;
		timeline.ensureTrackVisible(timeline.selectedTrackIdx);
		inspector.refreshUI();
		refreshRuntimeImmediate();
		showToast(toastMsg, 1.0);
	}

	function performUndo()
	{
		if (undoStack.length == 0) { showToast('Nothing to undo', 1.2); return; }
		redoStack.push(ModchartData.toJson(project, false));
		var prev = ModchartData.fromJson(undoStack.pop());
		if (prev != null) applyRestoredProject(prev, 'Undo');
	}

	function performRedo()
	{
		if (redoStack.length == 0) { showToast('Nothing to redo', 1.2); return; }
		undoStack.push(ModchartData.toJson(project, false));
		var next = ModchartData.fromJson(redoStack.pop());
		if (next != null) applyRestoredProject(next, 'Redo');
	}

	function saveHybridLuaToDisk()
	{
		#if (MODS_ALLOWED && sys)
		try
		{
			var targetMod:String = (curModDir != null && curModDir.length > 0) ? curModDir : DEFAULT_EXPORT_MOD;
			var songDir:String = Paths.mods(targetMod + '/data/' + curSongName);
			if (!FileSystem.exists(songDir))
				FileSystem.createDirectory(songDir);

			// write pack.json and enable MyModcharts in modsList.txt
			if (targetMod == DEFAULT_EXPORT_MOD)
			{
				var packPath:String = Paths.mods(DEFAULT_EXPORT_MOD + '/pack.json');
				if (!FileSystem.exists(packPath))
				{
					File.saveContent(packPath, '{\n  "name": "My Modcharts",\n  "description": "Modcharts made in Uli Engine",\n  "restart": false,\n  "runsGlobally": true,\n  "color": [59, 130, 246]\n}\n');
				}
				ensureModEnabledInList(DEFAULT_EXPORT_MOD);
			}

			var outPath = songDir + '/modchart.lua';
			if (FileSystem.exists(outPath))
			{
				try
				{
					var oldLua = File.getContent(outPath);
					if (oldLua != null && oldLua.length > 0 && ModchartData.extractFromHybridLua(oldLua) == null)
						backend.EditorAutosave.writeFileAtomic(outPath + '.bak', oldLua);
				}
				catch (_:Dynamic) {}
			}
			var luaCode:String = ModchartLuaExporter.exportHybridLua(project);
			if (!backend.EditorAutosave.writeFileAtomic(outPath, luaCode))
			{
				showToast('Save failed: could not write modchart.lua', 3.5);
				return;
			}
			_modchartDirty = false;
			saveRollingBackup(true);
			showToast('Saved: mods/' + targetMod + '/data/' + curSongName + '/modchart.lua', 3.2);
		}
		catch (e:Dynamic)
		{
			showToast('Save failed: ' + e, 3.5);
		}
		#else
		showToast('Saving requires file system access', 2.5);
		#end
	}

	function ensureModEnabledInList(modName:String)
	{
		#if (MODS_ALLOWED && sys)
		try
		{
			var listPath:String = mobile.StorageUtil.getModsListPath();
			var lines:Array<String> = FileSystem.exists(listPath) ? File.getContent(listPath).replace('\r', '').split('\n') : [];
			var found = false;
			for (i in 0...lines.length)
			{
				if (lines[i].startsWith(modName + '|'))
				{
					lines[i] = modName + '|1';
					found = true;
					break;
				}
			}
			if (!found) lines.push(modName + '|1');
			var clean:Array<String> = [for (l in lines) if (l.trim().length > 0) l.trim()];
			File.saveContent(listPath, clean.join('\n') + '\n');
		}
		catch (_:Dynamic) {}
		#end
	}

	function launchPlaytest(startMs:Float)
	{
		if (curSong == null) return;
		pauseAudio();
		saveRollingBackup(true);
		runtime.resetVisuals(playerStrums, opponentStrums, camViewportGame, camViewportHUD);

		ModchartRuntime.pendingPlaytestProject = ModchartData.cloneProject(project);
		ModchartRuntime.pendingPlaytestStartMs = Math.max(0.0, startMs);
		ModchartRuntime.pendingPlaytestReturnToEditor = true;
		ModchartRuntime.pendingPlaytestMeta = {
			song: curSongName,
			difficulty: curDifficulty,
			modDir: curModDir,
			stage: curStageName,
			bf: curSong.player1,
			dad: curSong.player2,
			gf: curSong.gfVersion,
			savePath: ''
		};

		#if MODS_ALLOWED
		Mods.currentModDirectory = curModDir;
		#end
		PlayState.SONG = curSong;
		PlayState.isStoryMode = false;
		PlayState.chartingMode = true;
		var diffIdx:Int = Difficulty.list.indexOf(curDifficulty);
		PlayState.storyDifficulty = diffIdx >= 0 ? diffIdx : 2;
		LoadingState.loadAndSwitchState(new PlayState(), true);
	}

	function exitEditor()
	{
		if (_modchartDirty && (_initCtx == null || !_initCtx.fromPlayState))
		{
			var nowSec:Float = haxe.Timer.stamp();
			if (nowSec > _exitConfirmDeadline)
			{
				_exitConfirmDeadline = nowSec + 3.0;
				saveRollingBackup(true);
				showToast('Unsaved changes backed up. Press Exit again to leave.', 3.0);
				return;
			}
		}
		stopAudio();
		saveRollingBackup(true);
		runtime.resetVisuals(playerStrums, opponentStrums, camViewportGame, camViewportHUD);
		FlxG.mouse.visible = false;

		if (_initCtx != null && _initCtx.fromPlayState && curSong != null)
		{
			ModchartRuntime.pendingPlaytestProject = ModchartData.cloneProject(project);
			PlayState.SONG = curSong;
			PlayState.chartingMode = true;
			LoadingState.loadAndSwitchState(new PlayState(), true);
		}
		else
		{
			ModchartRuntime.pendingPlaytestProject = null;
			ModchartRuntime.pendingPlaytestReturnToEditor = false;
			ModchartRuntime.pendingPlaytestMeta = null;
			PlayState.chartingMode = false;
			PlayState.startOnTime = 0;
			MusicBeatState.switchState(new MasterEditorMenu());
		}
	}

	override public function destroy()
	{
		stopAudio();
		if (sustainPreviewBmp != null)
		{
			sustainPreviewBmp.dispose();
			sustainPreviewBmp = null;
		}
		sustainPreviewShape = null;
		if (runtime != null)
		{
			runtime.destroy();
			runtime = null;
		}
		super.destroy();
	}
}
