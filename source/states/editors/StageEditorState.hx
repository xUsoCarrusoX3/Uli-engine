package states.editors;

import backend.StageData;
import backend.CNECompact;
import backend.PsychCamera;
import objects.Character;
import psychlua.LuaUtils;

import flixel.FlxObject;
import flixel.addons.display.FlxBackdrop;
import flixel.addons.display.FlxGridOverlay;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;

import openfl.utils.Assets;

import openfl.display.Sprite;

import states.editors.content.FileDialogHandler;
import openfl.net.FileFilter;
import openfl.events.Event;
import openfl.events.IOErrorEvent;

import psychlua.ModchartSprite;
import flash.net.FileFilter;

import states.editors.content.Prompt;
import states.editors.content.PreloadListSubState;
import states.editors.content.StageTransformGizmo;
import states.editors.content.StageCameraPreviewOverlay;
import states.editors.content.StageEditorMiuixHUD;
import states.editors.content.StageBaseTemplates;
import states.editors.content.StageModImporter;
import states.editors.content.StagePickerSubState;
import states.editors.content.StagePickerSubState.StageCatalogEntry;
import states.editors.content.StageExportResultSubState;
import states.editors.content.PsychJsonPrinter;
import backend.StageAssetPicker;
import backend.Song.SwagSong;

typedef StageEditorSongContext = {
	var fromPlayState:Bool;
	var bf:String;
	var dad:String;
	var gf:String;
	var song:SwagSong;
	var songMod:String;
}

class StageEditorState extends MusicBeatState implements PsychUIEventHandler.PsychUIEvent
{
	final minZoom = 0.1;
	final maxZoom = 3.0;

	var gf:Character;
	var dad:Character;
	var boyfriend:Character;
	var stageJson:StageFile;

	var camGame:FlxCamera;
	public var camHUD:FlxCamera;

	var UI_stagebox:PsychUIBox;
	var UI_box:PsychUIBox;
	var spriteList_box:PsychUIBox;
	var stageSprites:Array<StageEditorMetaSprite> = [];
	var songContext:StageEditorSongContext = null;
	public var songPreviewPlaying:Bool = false;
	var previewInst:FlxSound = null;
	var previewVocals:FlxSound = null;
	var previewOppVocals:FlxSound = null;
	var songPreviewSections:Array<{startMs:Float, endMs:Float, mustHit:Bool, gfSection:Bool}> = [];
	var songPreviewNotes:Array<{time:Float, dir:Int, target:Int}> = []; // target: 0=dad, 1=bf, 2=gf
	var songPreviewNoteCursor:Int = 0;
	var songPreviewLastBeat:Int = -1;
	var songPreviewLastSec:Int = -1;
	var songPreviewTargetName:String = 'boyfriend';
	var songPreviewPillBg:FlxSprite = null;
	var songPreviewPillTxt:FlxText = null;
	var psychSongBtn:PsychUIButton = null;

	public function new(stageToLoad:String = 'stage', cachedJson:StageFile = null, ?songCtx:StageEditorSongContext = null)
	{
		lastLoadedStage = stageToLoad;
		stageJson = cachedJson;
		songContext = songCtx;
		super();
	}

	var lastLoadedStage:String;
	var camFollow:FlxObject = new FlxObject(0, 0, 1, 1);

	var helpBg:FlxSprite;
	var helpTexts:FlxSpriteGroup;
	var posTxt:FlxText;
	var outputTxt:FlxText;

	var animationEditor:StageEditorAnimationSubstate;
	var unsavedProgress:Bool = false;

	// v2.1 Visual Stage Creator Studio subsystems
	var useMiuixStudio:Bool = false;
	var gizmo:StageTransformGizmo;
	var camOverlay:StageCameraPreviewOverlay;
	var miuixHUD:StageEditorMiuixHUD;
	var psychQuickBar:FlxSpriteGroup;
	var psychChromeHidden:Array<flixel.FlxBasic> = [];

	public var autoTurnPreview:Bool = false;
	var autoTurnTimer:Float = 0;
	var autoTurnIsBF:Bool = true;
	var activeCamModeIdx:Int = 0; // 0=Free, 1=Dad, 2=GF, 3=BF

	var canvasPanning:Bool = false;
	var panLastScreenX:Float = 0;
	var panLastScreenY:Float = 0;
	var pinchActive:Bool = false;
	var pinchStartDist:Float = 1;
	var pinchStartZoom:Float = 1;
	var pinchLastMidX:Float = 0;
	var pinchLastMidY:Float = 0;
	var pinchReleaseCooldown:Float = 0;

	var undoStack:Array<String> = [];
	var redoStack:Array<String> = [];
	var _pendingAttachMode:String = null; // 'sprite' | 'animatedSprite' | 'replace' | 'importStageJson'
	var _pendingXmlTarget:{imageKey:String, dstDir:String, baseName:String, meta:StageEditorMetaSprite} = null;
	var _waitingAndroidPicker:Bool = false;
	var _waitingAndroidSave:Bool = false;
	var _pendingSaveKind:String = 'json';

	public var targetModFolder:String = '';
	var userPickedTargetMod:Bool = false;
	var loadedSourceMod:String = '';
	var isBaseTemplateStage:Bool = false;
	var psychModBtn:PsychUIButton;
	var psychAspectBtn:PsychUIButton;

	var selectionSprites:FlxSpriteGroup = new FlxSpriteGroup();
	override function create()
	{
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();

		camGame = initPsychCamera();
		camHUD = new FlxCamera();
		camHUD.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Stage Editor', 'Stage: ' + lastLoadedStage);
		#end

		// default export destination is the safe self-contained mods/MyExport/ folder on both PC & Android
		// so creators never accidentally overwrite third-party mods and always know where their exports live
		#if MODS_ALLOWED
		targetModFolder = (songContext != null && songContext.songMod != null && songContext.songMod.length > 0)
			? songContext.songMod
			: StageAssetPicker.DEFAULT_EXPORT_MOD;
		loadedSourceMod = (songContext != null && songContext.songMod != null && songContext.songMod.length > 0)
			? songContext.songMod
			: ((Mods.currentModDirectory != null && !CNECompact.isCodenameOnlyMod(Mods.currentModDirectory))
				? Mods.currentModDirectory
				: '');
		if (loadedSourceMod.length > 0)
			Mods.currentModDirectory = loadedSourceMod;
		#end
		syncMetaSpriteModResolvers();

		isBaseTemplateStage = StageBaseTemplates.isBaseStage(lastLoadedStage);
		var prevBypass:Bool = Paths.bypassMods;
		if (isBaseTemplateStage && songContext == null) Paths.bypassMods = true;
		try
		{
			if(stageJson == null) stageJson = StageData.getStageFile(lastLoadedStage);
			if (stageJson == null) stageJson = StageData.dummy();
			if (isBaseTemplateStage)
				StageBaseTemplates.populateIfEmpty(lastLoadedStage, stageJson);
			FlxG.camera.follow(null, LOCKON, 0);

			loadJsonAssetDirectory();
			var initGf:String = (songContext != null && songContext.gf != null && songContext.gf.length > 0)
				? songContext.gf : (stageJson._editorMeta != null ? stageJson._editorMeta.gf : 'gf');
			var initDad:String = (songContext != null && songContext.dad != null && songContext.dad.length > 0)
				? songContext.dad : (stageJson._editorMeta != null ? stageJson._editorMeta.dad : 'dad');
			var initBf:String = (songContext != null && songContext.bf != null && songContext.bf.length > 0)
				? songContext.bf : (stageJson._editorMeta != null ? stageJson._editorMeta.boyfriend : 'bf');
			if (songContext != null)
			{
				if (stageJson._editorMeta == null)
					stageJson._editorMeta = {boyfriend: initBf, dad: initDad, gf: initGf};
				else
				{
					stageJson._editorMeta.boyfriend = initBf;
					stageJson._editorMeta.dad = initDad;
					stageJson._editorMeta.gf = initGf;
				}
			}

			gf = new Character(0, 0, initGf);
			gf.visible = !(stageJson.hide_girlfriend);
			gf.scrollFactor.set(0.95, 0.95);
			dad = new Character(0, 0, initDad);
			boyfriend = new Character(0, 0, initBf, true);
		}
		catch (e:Dynamic)
		{
			Paths.bypassMods = prevBypass;
			throw e;
		}
		Paths.bypassMods = prevBypass;

		for (i in 0...4)
		{
			var spr = new FlxSprite().makeGraphic(1, 1, FlxColor.LIME);
			spr.alpha = 0.8;
			selectionSprites.add(spr);
		}

		FlxG.camera.zoom = stageJson.defaultZoom;
		repositionGirlfriend();
		repositionDad();
		repositionBoyfriend();
		var point = focusOnTarget('boyfriend');
		FlxG.camera.scroll.set(point.x - FlxG.width/2, point.y - FlxG.height/2);

		screenUI();
		spriteCreatePopup();
		editorUI();

		gizmo = new StageTransformGizmo(camHUD);
		camOverlay = new StageCameraPreviewOverlay();

		useMiuixStudio = ClientPrefs.data.miuixTheme;
		if (useMiuixStudio)
		{
			hidePsychChromeForMiuix();
			miuixHUD = new StageEditorMiuixHUD(this, camHUD);
			add(miuixHUD);
		}
		else
		{
			buildPsychV21QuickBar();
		}

		// add floating gizmo badge LAST so it always renders above all HUD panels
		add(gizmo.badgeBg);
		add(gizmo.badgeTxt);

		add(camFollow);
		var prevBypass2:Bool = Paths.bypassMods;
		if (isBaseTemplateStage) Paths.bypassMods = true;
		updateSpriteList();
		Paths.bypassMods = prevBypass2;
		pushUndoSnapshot();
		syncStudioUI();

		addHelpScreen();
		if (hasSongPreview())
			initSongPreview();
		FlxG.mouse.visible = true;
		animationEditor = new StageEditorAnimationSubstate();

		super.create();
	}

	function loadJsonAssetDirectory()
	{
		var directory = 'shared';
		var weekDir:String = stageJson.directory;
		if (weekDir != null && weekDir.length > 0 && weekDir != '') directory = weekDir;

		Paths.setCurrentLevel(directory);
		trace('Setting asset folder to ' + directory);
	}

	var showSelectionQuad:Bool = true;
	function addHelpScreen()
	{
		#if FLX_DEBUG
		var btn = 'F3';
		#else
		var btn = 'F2';
		#end

		var str:Array<String> = ["E/Q - Camera Zoom In/Out",
			"J/K/L/I - Move Camera",
			"R - Reset Camera Zoom",
			"Arrow Keys/Mouse & Right Click - Move Object",
			"",
			'$btn - Toggle HUD',
			"F12 - Toggle Selection Rectangle",
			"Hold Shift - Move Objects and Camera 4x faster",
			"Hold Control - Move Objects pixel-by-pixel and Camera 4x slower"
		];

		helpBg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		helpBg.scale.set(FlxG.width, FlxG.height);
		helpBg.updateHitbox();
		helpBg.alpha = 0.6;
		helpBg.cameras = [camHUD];
		helpBg.active = helpBg.visible = false;
		add(helpBg);

		helpTexts = new FlxSpriteGroup();
		helpTexts.cameras = [camHUD];
		for (i => txt in str)
		{
			if(txt.length < 1) continue;

			var helpText = new FlxText(0, 0, 680, txt, 16);
			helpText.setFormat(null, 16, FlxColor.WHITE, CENTER, OUTLINE_FAST, FlxColor.BLACK);
			helpText.borderColor = FlxColor.BLACK;
			helpText.scrollFactor.set();
			helpText.borderSize = 1;
			helpText.screenCenter();
			add(helpText);
			helpText.y += ((i - str.length/2) * 32) + 16;
			helpText.active = false;
			helpTexts.add(helpText);
		}
		helpTexts.active = helpTexts.visible = false;
		add(helpTexts);
	}

	function syncMetaSpriteModResolvers()
	{
		StageEditorMetaSprite.primaryModDir = targetModFolder;
		StageEditorMetaSprite.fallbackModDir = loadedSourceMod;
		StageEditorMetaSprite.allowBaseFallback = isBaseTemplateStage;
	}

	function updateSpriteList()
	{
		syncMetaSpriteModResolvers();
		for (spr in stageSprites)
			if(spr != null && !StageData.reservedNames.contains(spr.type))
				spr.sprite = FlxDestroyUtil.destroy(spr.sprite);

		stageSprites = [];
		var list:Map<String, FlxSprite> = [];
		if(stageJson.objects != null && stageJson.objects.length > 0)
		{
			list = StageData.addObjectsToState(stageJson.objects, gf, dad, boyfriend, null, true);
			for (key => spr in list)
			{
				if (spr != null && spr.ID >= 0 && spr.ID < stageJson.objects.length)
				{
					var objData:Dynamic = stageJson.objects[spr.ID];
					var meta = new StageEditorMetaSprite(objData, spr);
					// If sprite came from another mod or freshly imported MyExport while editing a cross-mod stage,
					// re-resolve using multi-mod fallback so mixed-source stages never lose textures on Undo/Reload
					if ((meta.type == 'sprite' || meta.type == 'animatedSprite') && meta.image != null && meta.image.length > 0)
					{
						var needsFallback:Bool = (spr.graphic == null || spr.graphic.key == null || spr.graphic.key.contains('flixel/images/logo'));
						if (!needsFallback && meta.type == 'animatedSprite' && (spr.frames == null || spr.frames.frames == null || spr.frames.frames.length <= 1))
							needsFallback = true;
						if (needsFallback)
						{
							meta.image = meta.image;
							if (meta.type == 'animatedSprite' && meta.animations != null)
							{
								var mspr:ModchartSprite = cast spr;
								for (anim in meta.animations)
								{
									if (anim == null || anim.anim == null) continue;
									if (anim.indices == null || anim.indices.length < 1)
										mspr.animation.addByPrefix(anim.anim, anim.name, anim.fps, anim.loop);
									else
										mspr.animation.addByIndices(anim.anim, anim.name, anim.indices, '', anim.fps, anim.loop);
									if (anim.offsets != null && anim.offsets.length >= 2)
										mspr.addOffset(anim.anim, anim.offsets[0], anim.offsets[1]);
									if (mspr.animation.curAnim == null || meta.firstAnimation == anim.anim)
										mspr.playAnim(anim.anim, true);
								}
							}
							meta.setScale(meta.scale[0], meta.scale[1]);
						}
					}
					stageSprites[spr.ID] = meta;
				}
			}
		}

		// Compact out any null holes (e.g. unsupported object entries)
		stageSprites = [for (s in stageSprites) if (s != null && s.sprite != null) s];

		// direct character references (never rely on Reflect.field in hxcpp)
		if (!list.exists('gf') && gf != null)
			stageSprites.push(new StageEditorMetaSprite({type: 'gf'}, gf));
		if (!list.exists('dad') && dad != null)
			stageSprites.push(new StageEditorMetaSprite({type: 'dad'}, dad));
		if (!list.exists('boyfriend') && boyfriend != null)
			stageSprites.push(new StageEditorMetaSprite({type: 'boyfriend'}, boyfriend));

		updateSpriteListRadio();
	}

	var spriteListRadioGroup:PsychUIRadioGroup;
	var focusRadioGroup:PsychUIRadioGroup;

	function screenUI()
	{
		var lowQualityCheckbox:PsychUICheckBox = null;
		var highQualityCheckbox:PsychUICheckBox = null;
		function visibilityFilterUpdate()
		{
			curFilters = 0;
			if(lowQualityCheckbox.checked) curFilters |= LOW_QUALITY;
			if(highQualityCheckbox.checked) curFilters |= HIGH_QUALITY;
		}

		spriteList_box = new PsychUIBox(25, 40, 250, 200, ['Sprite List']);
		spriteList_box.scrollFactor.set();
		spriteList_box.cameras = [camHUD];
		add(spriteList_box);
		addSpriteListBox();

		var bg = new FlxSprite(0, FlxG.height - 60).makeGraphic(1, 1, FlxColor.BLACK);
		bg.cameras = [camHUD];
		bg.alpha = 0.4;
		bg.scale.set(FlxG.width, FlxG.height - bg.y);
		bg.updateHitbox();
		add(bg);
		
		var tipText = new FlxText(0, FlxG.height - 44, 300, 'Press F1 for Help', 20);
		tipText.alignment = CENTER;
		tipText.cameras = [camHUD];
		tipText.scrollFactor.set();
		tipText.screenCenter(X);
		tipText.active = false;
		add(tipText);

		var targetTxt = new FlxText(30, FlxG.height - 52, 300, 'Camera Target', 16);
		targetTxt.alignment = CENTER;
		targetTxt.cameras = [camHUD];
		targetTxt.scrollFactor.set();
		targetTxt.active = false;
		add(targetTxt);

		focusRadioGroup = new PsychUIRadioGroup(targetTxt.x, FlxG.height - 24, ['dad', 'boyfriend', 'gf'], 10, 0, true);
		focusRadioGroup.onClick = function() {
			//trace('Changed focus to $target');
			var point = focusOnTarget(focusRadioGroup.labels[focusRadioGroup.checked]);
			camFollow.setPosition(point.x, point.y);
			FlxG.camera.target = camFollow;
		}
		focusRadioGroup.radios[0].label = 'Opponent';
		focusRadioGroup.radios[1].label = 'Boyfriend';
		focusRadioGroup.radios[2].label = 'Girlfriend';

		for (radio in focusRadioGroup.radios)
			radio.text.size = 11;
		
		focusRadioGroup.cameras = [camHUD];
		add(focusRadioGroup);

		lowQualityCheckbox = new PsychUICheckBox(FlxG.width - 240, FlxG.height - 36, 'Can see Low Quality Sprites?', 90);
		lowQualityCheckbox.cameras = [camHUD];
		lowQualityCheckbox.onClick = visibilityFilterUpdate;
		lowQualityCheckbox.checked = false;
		add(lowQualityCheckbox);

		highQualityCheckbox = new PsychUICheckBox(FlxG.width - 120, FlxG.height - 36, 'Can see High Quality Sprites?', 90);
		highQualityCheckbox.cameras = [camHUD];
		highQualityCheckbox.onClick = visibilityFilterUpdate;
		highQualityCheckbox.checked = true;
		add(highQualityCheckbox);
		visibilityFilterUpdate();

		posTxt = new FlxText(0, 50, 500, 'X: 0\nY: 0', 24);
		posTxt.setFormat(Paths.font('vcr.ttf'), 24, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		posTxt.borderSize = 2;
		posTxt.cameras = [camHUD];
		posTxt.screenCenter(X);
		posTxt.visible = false;
		add(posTxt);

		outputTxt = new FlxText(0, 0, 800, '', 24);
		outputTxt.alignment = CENTER;
		outputTxt.borderStyle = OUTLINE_FAST;
		outputTxt.borderSize = 1;
		outputTxt.cameras = [camHUD];
		outputTxt.screenCenter();
		outputTxt.alpha = 0;
		add(outputTxt);

		#if mobile
		initMobileStageControls();
		#end
	}

	#if mobile
	var mobileLayerDelta:Int = 0;
	var mobileToggleHelp:Bool = false;
	var mobileToggleHUD:Bool = false;
	var mobileToggleQuad:Bool = false;
	var mobileExitPressed:Bool = false;
	var mobileModeCam:Bool = false;
	var mobileShiftToggle:Bool = false;
	var mobileBtnZoomIn:PsychUIButton;
	var mobileBtnZoomOut:PsychUIButton;
	var mobileDirButtons:Array<PsychUIButton> = [];
	var mobileDirPrevPressed:Array<Bool> = [false, false, false, false];
	var mobileModeBtn:PsychUIButton;
	var mobileShiftBtn:PsychUIButton;

	function initMobileStageControls()
	{
		var topY:Float = 6;
		var curX:Float = 290;
		inline function addTopBtn(label:String, wid:Int, cb:Void->Void):PsychUIButton
		{
			var btn = new PsychUIButton(curX, topY, label, cb, wid, 24);
			btn.cameras = [camHUD];
			btn.scrollFactor.set();
			add(btn);
			curX += wid + 4;
			return btn;
		}

		addTopBtn('Prev', 48, function() mobileLayerDelta = -1);
		addTopBtn('Next', 48, function() mobileLayerDelta = 1);
		mobileBtnZoomOut = addTopBtn('Z-', 34, function() {});
		addTopBtn('1x', 34, function() FlxG.camera.zoom = stageJson.defaultZoom);
		mobileBtnZoomIn = addTopBtn('Z+', 34, function() {});
		addTopBtn('Help', 46, function() mobileToggleHelp = true);
		addTopBtn('HUD', 44, function() mobileToggleHUD = true);
		addTopBtn('Box', 40, function() mobileToggleQuad = true);
		addTopBtn('Exit', 46, function() mobileExitPressed = true);

		var botY:Float = FlxG.height - 92;
		var botX:Float = 340;
		mobileModeBtn = new PsychUIButton(botX, botY, 'Mode: SPRITE', function() {
			mobileModeCam = !mobileModeCam;
			mobileModeBtn.label = mobileModeCam ? 'Mode: CAM' : 'Mode: SPRITE';
		}, 100, 26);
		mobileModeBtn.cameras = [camHUD];
		mobileModeBtn.scrollFactor.set();
		add(mobileModeBtn);
		botX += 106;

		mobileShiftBtn = new PsychUIButton(botX, botY, 'x1', function() {
			mobileShiftToggle = !mobileShiftToggle;
			mobileShiftBtn.label = mobileShiftToggle ? 'x4' : 'x1';
		}, 40, 26);
		mobileShiftBtn.cameras = [camHUD];
		mobileShiftBtn.scrollFactor.set();
		add(mobileShiftBtn);
		botX += 48;

		for (lbl in ['<', '^', 'v', '>'])
		{
			var dBtn = new PsychUIButton(botX, botY, lbl, null, 38, 26);
			dBtn.cameras = [camHUD];
			dBtn.scrollFactor.set();
			add(dBtn);
			mobileDirButtons.push(dBtn);
			botX += 42;
		}
	}
	#end

	function addSpriteListBox()
	{
		var tab_group = spriteList_box.getTab('Sprite List').menu;
		spriteListRadioGroup = new PsychUIRadioGroup(10, 10, [], 25, 18, false, 200);
		spriteListRadioGroup.cameras = [camHUD];
		spriteListRadioGroup.onClick = function() {
			trace('Selected sprite: ${spriteListRadioGroup.checkedRadio.label}');
			updateSelectedUI();
		}
		tab_group.add(spriteListRadioGroup);
		
		var buttonX = spriteList_box.x + spriteList_box.width - 10;
		var buttonY = spriteListRadioGroup.y - 30;
		var buttonMoveUp = new PsychUIButton(buttonX, buttonY, 'Move Up', function()
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected < 0) return;

			var selected:Int = spriteListRadioGroup.labels.length - selected - 1;
			var spr = stageSprites[selected];
			if(spr == null) return;

			var newSel = Std.int(Math.min(stageSprites.length-1, selected + 1));
			stageSprites.remove(spr);
			stageSprites.insert(newSel, spr);

			updateSpriteListRadio();
		});
		buttonMoveUp.cameras = [camHUD];
		tab_group.add(buttonMoveUp);

		var buttonMoveDown = new PsychUIButton(buttonX, buttonY + 30, 'Move Down', function()
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected < 0) return;

			var selected:Int = spriteListRadioGroup.labels.length - selected - 1;
			var spr = stageSprites[selected];
			if(spr == null) return;

			var newSel = Std.int(Math.max(0, selected - 1));
			stageSprites.remove(spr);
			stageSprites.insert(newSel, spr);

			updateSpriteListRadio();
		});
		buttonMoveDown.cameras = [camHUD];
		tab_group.add(buttonMoveDown);
		
		var buttonCreate = new PsychUIButton(buttonX, buttonY + 60, 'New', function() createPopup.visible = createPopup.active = true);
		buttonCreate.cameras = [camHUD];
		buttonCreate.normalStyle.bgColor = FlxColor.GREEN;
		buttonCreate.normalStyle.textColor = FlxColor.WHITE;
		tab_group.add(buttonCreate);

		var buttonDuplicate = new PsychUIButton(buttonX, buttonY + 90, 'Duplicate', function()
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected < 0) return;

			var selected:Int = spriteListRadioGroup.labels.length - selected - 1;
			var spr = stageSprites[selected];
			if(spr == null || StageData.reservedNames.contains(spr.type)) return;

			var copiedSpr = new ModchartSprite();
			var copiedMeta = new StageEditorMetaSprite(null, copiedSpr);
			for (field in Reflect.fields(spr))
			{
				if(field == 'sprite') continue; //do NOT copy sprite or it might get messy

				try
				{
					var fld:Dynamic = Reflect.getProperty(spr, field);
					if(fld is Array)
					{
						var arr:Array<Dynamic> = fld;
						arr = arr.copy();
						if(arr != null)
						{
							for (k => v in arr)
							{
								var indices:Array<Int> = v.indices;
								if(indices != null) indices = indices.copy();
	
								var offs:Array<Int> = v.offsets;
								if(offs != null) offs = offs.copy();

								fld[k] = {
									anim: v.anim,
									name: v.name,
									fps: v.fps,
									loop: v.loop,
									indices: indices,
									offsets: offs
								}
							}
						}
						fld = arr;
					}

					Reflect.setProperty(copiedMeta, field, fld);
					//trace('success? $field');
				}
				catch(e:Dynamic)
				{
					//trace('failed: $field');
				}
			}

			if(copiedMeta.animations != null)
			{
				for (num => anim in copiedMeta.animations)
				{
					if(anim == null || anim.anim == null) continue;
	
					if(anim.indices != null && anim.indices.length > 0)
						copiedSpr.animation.addByIndices(anim.anim, anim.name, anim.indices, '', anim.fps, anim.loop);
					else
						copiedSpr.animation.addByPrefix(anim.anim, anim.name, anim.fps, anim.loop);
	
					if(anim.offsets != null && anim.offsets.length > 1)
						copiedSpr.addOffset(anim.anim, anim.offsets[0], anim.offsets[1]);
	
					if(copiedSpr.animation.curAnim == null || copiedMeta.firstAnimation == anim.anim)
						copiedSpr.playAnim(anim.anim, true);
				}
			}
			copiedMeta.setScale(copiedMeta.scale[0], copiedMeta.scale[1]);
			copiedMeta.setScrollFactor(copiedMeta.scroll[0], copiedMeta.scroll[1]);
			copiedMeta.name = findUnoccupiedName('${copiedMeta.name}_copy');
			insertMeta(copiedMeta, 1);
		});
		buttonDuplicate.cameras = [camHUD];
		buttonDuplicate.normalStyle.bgColor = FlxColor.BLUE;
		buttonDuplicate.normalStyle.textColor = FlxColor.WHITE;
		tab_group.add(buttonDuplicate);
	
		var buttonDelete = new PsychUIButton(buttonX, buttonY + 120, 'Delete', function()
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected < 0) return;

			var selected:Int = spriteListRadioGroup.labels.length - selected - 1;
			var spr = stageSprites[selected];
			if(spr == null || StageData.reservedNames.contains(spr.type)) return;

			stageSprites.remove(spr);
			spr.sprite = FlxDestroyUtil.destroy(spr.sprite);

			updateSpriteListRadio();
		});
		buttonDelete.cameras = [camHUD];
		buttonDelete.normalStyle.bgColor = FlxColor.RED;
		buttonDelete.normalStyle.textColor = FlxColor.WHITE;
		tab_group.add(buttonDelete);
	}

	function showOutput(txt:String, isError:Bool = false)
	{
		outputTxt.color = isError ? FlxColor.RED : FlxColor.WHITE;
		outputTxt.text = txt;
		outputTime = 3;
		
		if(isError) FlxG.sound.play(Paths.sound('cancelMenu'), 0.4);
		else FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
	}

	var createPopup:FlxSpriteGroup;
	function findUnoccupiedName(prefix = 'sprite')
	{
		var num = 1;
		var name = 'unnamed';
		while(true)
		{
			var cantUseName = false;
			
			name = prefix + num;
			for (basic in stageSprites)
			{
				if(basic.name == name)
				{
					cantUseName = true;
					break;
				}
			}
			
			if(cantUseName)
			{
				num++;
				continue;
			}
			break;
		}
		return name;
	}

	function insertMeta(meta, insertOffset:Int = 0)
	{
		var num = Std.int(Math.max(0, Math.min(spriteListRadioGroup.labels.length, spriteListRadioGroup.labels.length - spriteListRadioGroup.checked - 1 + insertOffset)));
		stageSprites.insert(num, meta);
		updateSpriteListRadio();
		createPopup.visible = createPopup.active = false;
		spriteListRadioGroup.checked = spriteListRadioGroup.labels.length - num - 1;
		updateSelectedUI();
		unsavedProgress = true;
	}

	function spriteCreatePopup()
	{
		createPopup = new FlxSpriteGroup();
		createPopup.cameras = [camHUD];
		
		var bg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		bg.alpha = 0.6;
		bg.scale.set(300, 240);
		bg.updateHitbox();
		bg.screenCenter();
		createPopup.add(bg);

		var txt = new FlxText(0, bg.y + 10, 180, 'New Sprite', 24);
		txt.screenCenter(X);
		txt.alignment = CENTER;
		createPopup.add(txt);

		var btnY = 320;
		var btn = new PsychUIButton(0, btnY, 'No Animation', function() loadImage('sprite'));
		btn.screenCenter(X);
		createPopup.add(btn);

		btnY += 50;
		var btn = new PsychUIButton(0, btnY, 'Animated', function() loadImage('animatedSprite'));
		btn.screenCenter(X);
		createPopup.add(btn);

		btnY += 50;
		var btn = new PsychUIButton(0, btnY, 'Solid Color', function() {
			var meta = new StageEditorMetaSprite({type: 'square', scale: [200, 200], name: findUnoccupiedName()}, new ModchartSprite());
			meta.sprite.makeGraphic(1, 1, FlxColor.WHITE);
			meta.sprite.scale.set(200, 200);
			meta.sprite.updateHitbox();
			meta.sprite.screenCenter();
			insertMeta(meta);
		});
		btn.screenCenter(X);
		createPopup.add(btn);
		add(createPopup);
		createPopup.visible = createPopup.active = false;
	}
	
	function updateSpriteListRadio()
	{
		var _sel:String = (spriteListRadioGroup.checkedRadio != null ? spriteListRadioGroup.checkedRadio.label : null);
		var nameList:Array<String> = [];
		for (spr in stageSprites)
		{
			if(spr == null) continue;

			switch(spr.type)
			{
				case 'gf':
					nameList.push('- Girlfriend -');
				case 'boyfriend':
					nameList.push('- Boyfriend -');
				case 'dad':
					nameList.push('- Opponent -');
				default:
					nameList.push(spr.name);
			}
		}
		nameList.reverse();
		
		spriteListRadioGroup.labels = nameList;
		for (radio in spriteListRadioGroup.radios)
		{
			if(radio.label == _sel)
			{
				spriteListRadioGroup.checkedRadio = radio;
				break;
			}
		}

		var maxNum = 19;
		spriteList_box.resize(250, Std.int(Math.min(maxNum, spriteListRadioGroup.labels.length) * 25 + 35));
	}

	function editorUI()
	{
		UI_box = new PsychUIBox(FlxG.width - 225, 10, 200, 400, ['Meta', 'Data', 'Object']);
		UI_box.cameras = [camHUD];
		UI_box.scrollFactor.set();
		add(UI_box);
		UI_box.selectedName = 'Data';

		UI_stagebox = new PsychUIBox(FlxG.width - 275, 25, 250, 100, ['Stage']);
		UI_stagebox.cameras = [camHUD];
		UI_stagebox.scrollFactor.set();
		add(UI_stagebox);
		UI_box.y += UI_stagebox.y + UI_stagebox.height;

		addDataTab();
		addObjectTab();
		addMetaTab();
		addStageTab();
	}

	var directoryDropDown:PsychUIDropDownMenu;
	var uiInputText:PsychUIInputText;
	var hideGirlfriendCheckbox:PsychUICheckBox;
	var zoomStepper:PsychUINumericStepper;
	var cameraSpeedStepper:PsychUINumericStepper;
	var camDadStepperX:PsychUINumericStepper;
	var camDadStepperY:PsychUINumericStepper;
	var camGfStepperX:PsychUINumericStepper;
	var camGfStepperY:PsychUINumericStepper;
	var camBfStepperX:PsychUINumericStepper;
	var camBfStepperY:PsychUINumericStepper;

	function addDataTab()
	{
		var tab_group = UI_box.getTab('Data').menu;

		var objX = 10;
		var objY = 20;
		tab_group.add(new FlxText(objX, objY - 18, 150, 'Compiled Assets:'));

		var folderList:Array<String> = [''];
		#if sys
		if (FileSystem.exists('assets/') && FileSystem.isDirectory('assets/'))
		{
			for (folder in FileSystem.readDirectory('assets/'))
				if(FileSystem.isDirectory('assets/$folder') && folder != 'shared' && !Mods.ignoreModFolders.contains(folder) && !folderList.contains(folder))
					folderList.push(folder);
		}
		#end
		for (assetId in openfl.utils.Assets.list())
		{
			if (assetId != null && assetId.startsWith('assets/'))
			{
				var rest = assetId.substr(7);
				var slash:Int = rest.indexOf('/');
				if (slash > 0)
				{
					var libFolder = rest.substr(0, slash);
					if (libFolder != 'shared' && !Mods.ignoreModFolders.contains(libFolder) && !folderList.contains(libFolder))
						folderList.push(libFolder);
				}
			}
		}

		var saveButton = new PsychUIButton(UI_box.width - 90, UI_box.height - 50, 'Export', function() {
			triggerSaveStage();
		});
		saveButton.normalStyle.bgColor = 0xFF23A55A;
		saveButton.normalStyle.textColor = FlxColor.WHITE;
		tab_group.add(saveButton);

		directoryDropDown = new PsychUIDropDownMenu(objX, objY, folderList, function(sel:Int, selected:String) {
			stageJson.directory = selected;
			saveObjectsToJson();
			FlxTransitionableState.skipNextTransIn = FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new StageEditorState(lastLoadedStage, stageJson));
		});
		directoryDropDown.selectedLabel = stageJson.directory;

		objY += 50;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'UI Style:'));
		uiInputText = new PsychUIInputText(objX, objY, 100, stageJson.stageUI != null ? stageJson.stageUI : '', 8);
		uiInputText.onChange = function(old:String, cur:String) stageJson.stageUI = uiInputText.text;

		objY += 30;
		hideGirlfriendCheckbox = new PsychUICheckBox(objX, objY, 'Hide Girlfriend?', 100);
		hideGirlfriendCheckbox.onClick = function()
		{
			stageJson.hide_girlfriend = hideGirlfriendCheckbox.checked;
			gf.visible = !hideGirlfriendCheckbox.checked;
			if(focusRadioGroup.checked > -1)
			{
				var point = focusOnTarget(focusRadioGroup.labels[focusRadioGroup.checked]);
				camFollow.setPosition(point.x, point.y);
			}
		};
		hideGirlfriendCheckbox.checked = !gf.visible;

		objY += 50;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Camera Offsets:'));

		objY += 20;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Opponent:'));

		var cx:Float = 0;
		var cy:Float = 0;
		if(stageJson.camera_opponent != null && stageJson.camera_opponent.length > 1)
		{
			cx = stageJson.camera_opponent[0];
			cy = stageJson.camera_opponent[1];
		}
		camDadStepperX = new PsychUINumericStepper(objX, objY, 50, cx, -10000, 10000, 0);
		camDadStepperY = new PsychUINumericStepper(objX + 80, objY, 50, cy, -10000, 10000, 0);
		camDadStepperX.onValueChange = camDadStepperY.onValueChange = function() {
			if(stageJson.camera_opponent == null) stageJson.camera_opponent = [0, 0];
			stageJson.camera_opponent[0] = camDadStepperX.value;
			stageJson.camera_opponent[1] = camDadStepperY.value;
			_updateCamera();
		};

		objY += 40;
		var cx:Float = 0;
		var cy:Float = 0;
		if(stageJson.camera_girlfriend != null && stageJson.camera_girlfriend.length > 1)
		{
			cx = stageJson.camera_girlfriend[0];
			cy = stageJson.camera_girlfriend[1];
		}
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Girlfriend:'));
		camGfStepperX = new PsychUINumericStepper(objX, objY, 50, cx, -10000, 10000, 0);
		camGfStepperY = new PsychUINumericStepper(objX + 80, objY, 50, cy, -10000, 10000, 0);
		camGfStepperX.onValueChange = camGfStepperY.onValueChange = function() {
			if(stageJson.camera_girlfriend == null) stageJson.camera_girlfriend = [0, 0];
			stageJson.camera_girlfriend[0] = camGfStepperX.value;
			stageJson.camera_girlfriend[1] = camGfStepperY.value;
			_updateCamera();
		};

		objY += 40;
		var cx:Float = 0;
		var cy:Float = 0;
		if(stageJson.camera_boyfriend != null && stageJson.camera_boyfriend.length > 1)
		{
			cx = stageJson.camera_boyfriend[0];
			cy = stageJson.camera_boyfriend[1];
		}
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Boyfriend:'));
		camBfStepperX = new PsychUINumericStepper(objX, objY, 50, cx, -10000, 10000, 0);
		camBfStepperY = new PsychUINumericStepper(objX + 80, objY, 50, cy, -10000, 10000, 0);
		camBfStepperX.onValueChange = camBfStepperY.onValueChange = function() {
			if(stageJson.camera_boyfriend == null) stageJson.camera_boyfriend = [0, 0];
			stageJson.camera_boyfriend[0] = camBfStepperX.value;
			stageJson.camera_boyfriend[1] = camBfStepperY.value;
			_updateCamera();
		};

		objY += 50;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Camera Data:'));
		objY += 20;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Zoom:'));
		zoomStepper = new PsychUINumericStepper(objX, objY, 0.05, stageJson.defaultZoom, minZoom, maxZoom, 2);
		zoomStepper.onValueChange = function() {
			stageJson.defaultZoom = zoomStepper.value;
			FlxG.camera.zoom = stageJson.defaultZoom;
		};

		tab_group.add(new FlxText(objX + 80, objY - 18, 100, 'Speed:'));
		cameraSpeedStepper = new PsychUINumericStepper(objX + 80, objY, 0.1, stageJson.camera_speed != null ? stageJson.camera_speed : 1, 0, 10, 2);
		cameraSpeedStepper.onValueChange = function() {
			stageJson.camera_speed = cameraSpeedStepper.value;
			FlxG.camera.followLerp = 0.04 * stageJson.camera_speed;
		};
		FlxG.camera.followLerp = 0.04 * cameraSpeedStepper.value;

		tab_group.add(hideGirlfriendCheckbox);
		tab_group.add(camDadStepperX);
		tab_group.add(camDadStepperY);
		tab_group.add(camGfStepperX);
		tab_group.add(camGfStepperY);
		tab_group.add(camBfStepperX);
		tab_group.add(camBfStepperY);
		tab_group.add(zoomStepper);
		tab_group.add(cameraSpeedStepper);
		
		tab_group.add(uiInputText);
		tab_group.add(directoryDropDown);
	}
	
	function _updateCamera()
	{
		if(focusRadioGroup.checked > -1)
		{
			var point = focusOnTarget(focusRadioGroup.labels[focusRadioGroup.checked]);
			camFollow.setPosition(point.x, point.y);
		}
	}

	var colorInputText:PsychUIInputText;
	var nameInputText:PsychUIInputText;
	var imgTxt:FlxText;

	var scaleStepperX:PsychUINumericStepper;
	var scaleStepperY:PsychUINumericStepper;
	var scrollStepperX:PsychUINumericStepper;
	var scrollStepperY:PsychUINumericStepper;
	var angleStepper:PsychUINumericStepper;
	var alphaStepper:PsychUINumericStepper;

	var antialiasingCheckbox:PsychUICheckBox;
	var flipXCheckBox:PsychUICheckBox;
	var flipYCheckBox:PsychUICheckBox;
	var lowQualityCheckbox:PsychUICheckBox;
	var highQualityCheckbox:PsychUICheckBox;

	function getSelected(blockReserved:Bool = true)
	{
		var selected:Int = spriteListRadioGroup.checked;
		if(selected >= 0)
		{
			var spr = stageSprites[spriteListRadioGroup.labels.length - selected - 1];
			if(spr != null && (!blockReserved || !StageData.reservedNames.contains(spr.type)))
				return spr;
		}
		return null;
	}

	function addObjectTab()
	{
		var tab_group = UI_box.getTab('Object').menu;

		var objX = 10;
		var objY = 30;
		tab_group.add(new FlxText(objX, objY - 18, 150, 'Name (for Lua/HScript):'));
		nameInputText = new PsychUIInputText(objX, objY, 120, '', 8);
		nameInputText.customFilterPattern = ~/[^a-zA-Z0-9_\-]*/g;
		nameInputText.onChange = function(old:String, cur:String) {
			// change name
			var selected = getSelected();
			if(selected != null)
			{
				var changedName:String = nameInputText.text;
				if(changedName.length < 1)
				{
					showOutput('Sprite name cannot be empty!', true);
					return;
				}
				
				if(StageData.reservedNames.contains(changedName))
				{
					showOutput('To avoid conflicts, this name cannot be used!', true);
					return;
				}

				for (basic in stageSprites)
				{
					if (selected != basic && basic.name == changedName)
					{
						showOutput('Name "$changedName" is already in use!', true);
						return;
					}
				}

				selected.name = changedName;
				spriteListRadioGroup.checkedRadio.label = selected.name;
				outputTime = 0;
				outputTxt.alpha = 0;
			}
		};
		tab_group.add(nameInputText);

		objY += 35;
		imgTxt = new FlxText(objX, objY - 15, 200, 'Image: ', 8);
		var imgButton = new PsychUIButton(objX, objY, 'Change Image', function() {
			trace('attempt to load image');
			loadImage();
		});
		tab_group.add(imgButton);
		tab_group.add(imgTxt);
		
		var animationsButton = new PsychUIButton(objX + 90, objY, 'Animations', function() {
			var selected = getSelected();
			if(selected == null)
				return;

			if(selected.type != 'animatedSprite')
			{
				showOutput('Only Animated Sprites can hold Animation data.', true);
				return;
			}

			destroySubStates = false;
			persistentDraw = false;
			animationEditor.target = selected;
			unsavedProgress = true;
			openSubState(animationEditor);
		});
		tab_group.add(animationsButton);
		
		objY += 45;
		tab_group.add(new FlxText(objX, objY - 18, 80, 'Color:'));
		colorInputText = new PsychUIInputText(objX, objY, 80, 'FFFFFF', 8);
		colorInputText.filterMode = ONLY_ALPHANUMERIC;
		colorInputText.onChange = function(old:String, cur:String) {
			// change color
			var selected = getSelected();
			if(selected != null)
				selected.color = colorInputText.text;
		};
		tab_group.add(colorInputText);

		function updateScale()
		{
			// scale
			var selected = getSelected();
			if(selected != null)
				selected.setScale(scaleStepperX.value, scaleStepperY.value);
		}
		
		objY += 45;
		tab_group.add(new FlxText(objX, objY - 18, 100, 'Scale (X/Y):'));
		scaleStepperX = new PsychUINumericStepper(objX, objY, 0.05, 1, 0.05, 10, 2);
		scaleStepperY = new PsychUINumericStepper(objX + 70, objY, 0.05, 1, 0.05, 10, 2);
		scaleStepperX.onValueChange = scaleStepperY.onValueChange = updateScale;
		tab_group.add(scaleStepperX);
		tab_group.add(scaleStepperY);

		function updateScroll()
		{
			// scroll factor
			var selected = getSelected();
			if(selected != null)
				selected.setScrollFactor(scrollStepperX.value, scrollStepperY.value);
		}

		objY += 40;
		tab_group.add(new FlxText(objX, objY - 18, 150, 'Scroll Factor (X/Y):'));
		scrollStepperX = new PsychUINumericStepper(objX, objY, 0.05, 1, 0, 10, 2);
		scrollStepperY = new PsychUINumericStepper(objX + 70, objY, 0.05, 1, 0, 10, 2);
		scrollStepperX.onValueChange = scrollStepperY.onValueChange = updateScroll;
		tab_group.add(scrollStepperX);
		tab_group.add(scrollStepperY);
		
		objY += 40;
		tab_group.add(new FlxText(objX, objY - 18, 80, 'Opacity:'));
		alphaStepper = new PsychUINumericStepper(objX, objY, 0.1, 1, 0, 1, 2, true);
		alphaStepper.onValueChange = function() {
			// alpha/opacity
			var selected = getSelected();
			if(selected != null)
				selected.alpha = alphaStepper.value;
		};
		tab_group.add(alphaStepper);

		antialiasingCheckbox = new PsychUICheckBox(objX + 90, objY, 'Anti-Aliasing', 80);
		antialiasingCheckbox.onClick = function()
		{
			// antialiasing
			var selected = getSelected();
			if(selected != null)
			{
				if(selected.type != 'square')
					selected.antialiasing = antialiasingCheckbox.checked;
				else
				{
					antialiasingCheckbox.checked = false;
					selected.antialiasing = false;
				}
			}
		};
		tab_group.add(antialiasingCheckbox);

		objY += 40;
		tab_group.add(new FlxText(objX, objY - 18, 80, 'Angle:'));
		angleStepper = new PsychUINumericStepper(objX, objY, 10, 0, 0, 360, 0);
		angleStepper.onValueChange = function() {
			// alpha/opacity
			var selected = getSelected();
			if(selected != null)
				selected.angle = angleStepper.value;
		};
		tab_group.add(angleStepper);

		function updateFlip()
		{
			//flip X and flip Y
			var selected = getSelected();
			if(selected != null)
			{
				if(selected.type != 'square')
				{
					selected.flipX = flipXCheckBox.checked;
					selected.flipY = flipYCheckBox.checked;
				}
				else
				{
					flipXCheckBox.checked = flipYCheckBox.checked = false;
					selected.flipX = selected.flipY = false;
				}
			}
		}

		objY += 25;
		flipXCheckBox = new PsychUICheckBox(objX, objY, 'Flip X', 60);
		flipXCheckBox.onClick = updateFlip;
		flipYCheckBox = new PsychUICheckBox(objX + 90, objY, 'Flip Y', 60);
		flipYCheckBox.onClick = updateFlip;
		tab_group.add(flipXCheckBox);
		tab_group.add(flipYCheckBox);

		objY += 45;
		function recalcFilter()
		{
			// low and/or high quality
			var selected = getSelected();
			if(selected != null)
			{
				var filt = 0;
				if(lowQualityCheckbox.checked) filt |= LOW_QUALITY;
				if(highQualityCheckbox.checked) filt |= HIGH_QUALITY;
				selected.filters = filt;
			}
		};
		tab_group.add(new FlxText(objX + 60, objY - 18, 100, 'Visible in:'));
		lowQualityCheckbox = new PsychUICheckBox(objX, objY, 'Low Quality', 70);
		highQualityCheckbox = new PsychUICheckBox(objX + 90, objY, 'High Quality', 70);
		lowQualityCheckbox.onClick = recalcFilter;
		highQualityCheckbox.onClick = recalcFilter;
		tab_group.add(lowQualityCheckbox);
		tab_group.add(highQualityCheckbox);
	}

	var oppDropdown:PsychUIDropDownMenu;
	var gfDropdown:PsychUIDropDownMenu;
	var plDropdown:PsychUIDropDownMenu;
	function addMetaTab()
	{
		var tab_group = UI_box.getTab('Meta').menu;

		var characterList = Mods.mergeAllTextsNamed('data/characterList.txt');
		#if MODS_ALLOWED
		characterList = characterList.filter((name:String) -> Paths.anyExists(Paths.getPath('characters/$name.json', TEXT)));
		#end
		var foldersToCheck:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'characters/');
		for (folder in foldersToCheck)
		{
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;
			for (file in FileSystem.readDirectory(folder))
				if(file.toLowerCase().endsWith('.json'))
				{
					var charToCheck = file.substr(0, file.length - 5);
					if(!characterList.contains(charToCheck))
						characterList.push(charToCheck);
				}
		}
		for (assetId in openfl.utils.Assets.list())
		{
			if (assetId != null && assetId.toLowerCase().endsWith('.json'))
			{
				var marker:Int = assetId.indexOf('/characters/');
				if (marker != -1)
				{
					var rel = assetId.substr(marker + '/characters/'.length);
					if (rel.indexOf('/') == -1)
					{
						var charToCheck = rel.substr(0, rel.length - 5);
						if (charToCheck.length > 0 && !characterList.contains(charToCheck))
							characterList.push(charToCheck);
					}
				}
			}
		}

		if(characterList.length < 1) characterList.push(''); //Prevents crash
		
		var objX = 10;
		var objY = 20;

		var openPreloadButton = new PsychUIButton(objX, objY, 'Preload List', function() {
			var lockedList:Array<String> = [];
			var currentMap:Map<String, LoadFilters> = [];
			for (spr in stageSprites)
			{
				if(spr == null || StageData.reservedNames.contains(spr.type)) continue;

				switch(spr.type)
				{
					case 'sprite', 'animatedSprite':
						if(spr.image != null && spr.image.length > 0 && !lockedList.contains(spr.image))
							lockedList.push(spr.image);
				}
			}

			if(stageJson.preload != null)
			{
				for (field in Reflect.fields(stageJson.preload))
				{
					if(!currentMap.exists(field) && !lockedList.contains(field))
						currentMap.set(field, Reflect.field(stageJson.preload, field));
				}
			}

			destroySubStates = true;
			openSubState(new PreloadListSubState(function(newSave:Map<String, LoadFilters>)
			{
				var len = 0;
				for (name in newSave.keys())
					len++;

				stageJson.preload = {};
				for (key => value in newSave)
				{
					Reflect.setField(stageJson.preload, key, value);
				}
				unsavedProgress = true;
				showOutput('Saved new Preload List with $len files/folders!');
			}, lockedList, currentMap));
		});

		function setMetaData(data:String, char:String)
		{
			if(stageJson._editorMeta == null) stageJson._editorMeta = {dad: 'dad', gf: 'gf', boyfriend: 'bf'};
			Reflect.setField(stageJson._editorMeta, data, char);
		}

		objY += 60;
		oppDropdown = new PsychUIDropDownMenu(objX, objY, characterList, function(sel:Int, selected:String)
		{
			if(selected == null || selected.length < 1) return;
			dad.changeCharacter(selected);
			setMetaData('dad', selected);
			repositionDad();
		});
		oppDropdown.selectedLabel = dad.curCharacter;

		objY += 60;
		gfDropdown = new PsychUIDropDownMenu(objX, objY, characterList, function(sel:Int, selected:String)
		{
			if(selected == null || selected.length < 1) return;
			gf.changeCharacter(selected);
			setMetaData('gf', selected);
			repositionGirlfriend();
		});
		gfDropdown.selectedLabel = gf.curCharacter;

		objY += 60;
		plDropdown = new PsychUIDropDownMenu(objX, objY, characterList, function(sel:Int, selected:String)
		{
			if(selected == null || selected.length < 1) return;
			boyfriend.changeCharacter(selected);
			setMetaData('boyfriend', selected);
			repositionBoyfriend();
		});
		plDropdown.selectedLabel = boyfriend.curCharacter;

		tab_group.add(openPreloadButton);
		tab_group.add(new FlxText(plDropdown.x, plDropdown.y - 18, 100, 'Player:'));
		tab_group.add(plDropdown);
		tab_group.add(new FlxText(gfDropdown.x, gfDropdown.y - 18, 100, 'Girlfriend:'));
		tab_group.add(gfDropdown);
		tab_group.add(new FlxText(oppDropdown.x, oppDropdown.y - 18, 100, 'Opponent:'));
		tab_group.add(oppDropdown);
	}

	var stageDropDown:PsychUIDropDownMenu;
	function addStageTab()
	{
		var tab_group = UI_stagebox.getTab('Stage').menu;
		var reloadStage = new PsychUIButton(140, 10, 'Reload', function()
		{
			#if DISCORD_ALLOWED
			DiscordClient.changePresence('Stage Editor', 'Stage: ' + lastLoadedStage);
			#end

			var prevB:Bool = Paths.bypassMods;
			if (isBaseTemplateStage) Paths.bypassMods = true;
			stageJson = StageData.getStageFile(lastLoadedStage);
			if (isBaseTemplateStage) StageBaseTemplates.populateIfEmpty(lastLoadedStage, stageJson);
			updateSpriteList();
			updateStageDataUI();
			reloadCharacters();
			Paths.bypassMods = prevB;
			reloadStageDropDown();
		});

		var dummyStage = new PsychUIButton(140, 40, 'Load Template', function()
		{
			resetTemplateStage();
		});
		dummyStage.normalStyle.bgColor = FlxColor.RED;
		dummyStage.normalStyle.textColor = FlxColor.WHITE;

		stageDropDown = new PsychUIDropDownMenu(10, 30, [''], function(sel:Int, selected:String)
		{
			var isBase:Bool = StageBaseTemplates.isBaseStage(selected);
			var characterPath = 'stages/$selected.json';
			var path:String = Paths.getPath(characterPath, TEXT, null, !isBase);
			if (isBase || Paths.anyExists(path))
			{
				loadStageCatalogEntry({name: selected, sourceMod: isBase ? '' : targetModFolder, isBase: isBase, diskPath: isBase ? null : path});
				reloadStageDropDown();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'));
				reloadStageDropDown();
			}
		});
		reloadStageDropDown();

		tab_group.add(new FlxText(stageDropDown.x, stageDropDown.y - 18, 60, 'Stage:'));
		tab_group.add(reloadStage);
		tab_group.add(dummyStage);
		tab_group.add(stageDropDown);
	}
	
	function updateStageDataUI()
	{
		//input texts
		uiInputText.text = (stageJson.stageUI != null ? stageJson.stageUI : '');
		//checkboxes
		hideGirlfriendCheckbox.checked = (stageJson.hide_girlfriend);
		gf.visible = !hideGirlfriendCheckbox.checked;
		//steppers
		zoomStepper.value = FlxG.camera.zoom = stageJson.defaultZoom;
		
		if(stageJson.camera_speed != null) cameraSpeedStepper.value = stageJson.camera_speed;
		else cameraSpeedStepper.value = 1;
		FlxG.camera.followLerp = 0.04 * cameraSpeedStepper.value;

		if(stageJson.camera_opponent != null && stageJson.camera_opponent.length > 1)
		{
			camDadStepperX.value = stageJson.camera_opponent[0];
			camDadStepperY.value = stageJson.camera_opponent[1];
		}
		else camDadStepperX.value = camDadStepperY.value = 0;

		if(stageJson.camera_girlfriend != null && stageJson.camera_girlfriend.length > 1)
		{
			camGfStepperX.value = stageJson.camera_girlfriend[0];
			camGfStepperY.value = stageJson.camera_girlfriend[1];
		}
		else camGfStepperX.value = camGfStepperY.value = 0;

		if(stageJson.camera_boyfriend != null && stageJson.camera_boyfriend.length > 1)
		{
			camBfStepperX.value = stageJson.camera_boyfriend[0];
			camBfStepperY.value = stageJson.camera_boyfriend[1];
		}
		else camBfStepperX.value = camBfStepperY.value = 0;

		if(focusRadioGroup.checked > -1)
		{
			var point = focusOnTarget(focusRadioGroup.labels[focusRadioGroup.checked]);
			camFollow.setPosition(point.x, point.y);
		}
		loadJsonAssetDirectory();
		syncStudioUI();
	}

	function updateSelectedUI()
	{
		posTxt.visible = false;
		var selected = getSelected(false);
		if(selected == null) return;

		var displayX:Float = Math.round(selected.x);
		var displayY:Float = Math.round(selected.y);
		
		var char:Character = cast selected.sprite;
		if(char != null)
		{
			displayX -= char.positionArray[0];
			displayY -= char.positionArray[1];
		}

		posTxt.text = 'X: $displayX\nY: $displayY';
		posTxt.visible = !useMiuixStudio && (gizmo == null || !gizmo.isDragging);

		var selected = getSelected();
		if(selected == null) return;

		// Texts/Input Texts
		colorInputText.text = selected.color;
		nameInputText.text = selected.name;
		imgTxt.text = 'Image: ' + selected.image;

		// Steppers
		if (selected.type != 'square')
		{
			scaleStepperX.decimals = scaleStepperY.decimals = 2;
			scaleStepperX.max = scaleStepperY.max = 10;
			scaleStepperX.min = scaleStepperY.min = 0.05;
			scaleStepperX.step = scaleStepperY.step = 0.05;
		}
		else
		{
			scaleStepperX.decimals = scaleStepperY.decimals = 0;
			scaleStepperX.max = scaleStepperY.max = 10000;
			scaleStepperX.min = scaleStepperY.min = 50;
			scaleStepperX.step = scaleStepperY.step = 50;
		}
		scaleStepperX.value = selected.scale[0];
		scaleStepperY.value = selected.scale[1];
		scrollStepperX.value = selected.scroll[0];
		scrollStepperY.value = selected.scroll[1];
		angleStepper.value = selected.angle;
		alphaStepper.value = selected.alpha;

		// Checkboxes
		antialiasingCheckbox.checked = selected.antialiasing;
		flipXCheckBox.checked = selected.flipX;
		flipYCheckBox.checked = selected.flipY;
		lowQualityCheckbox.checked = (selected.filters & LOW_QUALITY) == LOW_QUALITY;
		highQualityCheckbox.checked = (selected.filters & HIGH_QUALITY) == HIGH_QUALITY;
	}

	function collectAvailableCharacters():Array<String>
	{
		var characterList = Mods.mergeAllTextsNamed('data/characterList.txt');
		#if MODS_ALLOWED
		characterList = characterList.filter((name:String) -> Paths.anyExists(Paths.getPath('characters/$name.json', TEXT)));
		#end
		var foldersToCheck:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'characters/');
		for (folder in foldersToCheck)
		{
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;
			for (file in FileSystem.readDirectory(folder))
				if(file.toLowerCase().endsWith('.json'))
				{
					var charToCheck = file.substr(0, file.length - 5);
					if(!characterList.contains(charToCheck))
						characterList.push(charToCheck);
				}
		}
		for (assetId in openfl.utils.Assets.list())
		{
			if (assetId != null && assetId.toLowerCase().endsWith('.json'))
			{
				var marker:Int = assetId.indexOf('/characters/');
				if (marker != -1)
				{
					var rel = assetId.substr(marker + '/characters/'.length);
					if (rel.indexOf('/') == -1)
					{
						var charToCheck = rel.substr(0, rel.length - 5);
						if (charToCheck.length > 0 && !characterList.contains(charToCheck))
							characterList.push(charToCheck);
					}
				}
			}
		}
		if (characterList.length < 1) characterList.push('bf');
		return characterList;
	}

	function refreshCharacterDropdowns()
	{
		var list = collectAvailableCharacters();
		if (oppDropdown != null) { oppDropdown.list = list; oppDropdown.selectedLabel = dad != null ? dad.curCharacter : 'dad'; }
		if (gfDropdown != null) { gfDropdown.list = list; gfDropdown.selectedLabel = gf != null ? gf.curCharacter : 'gf'; }
		if (plDropdown != null) { plDropdown.list = list; plDropdown.selectedLabel = boyfriend != null ? boyfriend.curCharacter : 'bf'; }
	}

	function reloadCharacters()
	{
		StageModImporter.normalizeStageJson(stageJson);
		var targetGf:String = (stageJson._editorMeta != null && stageJson._editorMeta.gf != null && Std.string(stageJson._editorMeta.gf).trim().length > 0)
			? Std.string(stageJson._editorMeta.gf).trim() : 'gf';
		var targetDad:String = (stageJson._editorMeta != null && stageJson._editorMeta.dad != null && Std.string(stageJson._editorMeta.dad).trim().length > 0)
			? Std.string(stageJson._editorMeta.dad).trim() : 'dad';
		var targetBf:String = (stageJson._editorMeta != null && stageJson._editorMeta.boyfriend != null && Std.string(stageJson._editorMeta.boyfriend).trim().length > 0)
			? Std.string(stageJson._editorMeta.boyfriend).trim() : 'bf';

		try { if (gf.curCharacter != targetGf) gf.changeCharacter(targetGf); } catch (_:Dynamic) { try gf.changeCharacter('gf') catch (_:Dynamic) {} }
		try { if (dad.curCharacter != targetDad) dad.changeCharacter(targetDad); } catch (_:Dynamic) { try dad.changeCharacter('dad') catch (_:Dynamic) {} }
		try { if (boyfriend.curCharacter != targetBf) boyfriend.changeCharacter(targetBf); } catch (_:Dynamic) { try boyfriend.changeCharacter('bf') catch (_:Dynamic) {} }

		dad.visible = true;
		boyfriend.visible = true;
		gf.visible = !(stageJson.hide_girlfriend == true);

		repositionGirlfriend();
		repositionDad();
		repositionBoyfriend();

		focusRadioGroup.checked = -1;
		FlxG.camera.target = null;
		// frame the midpoint between opponent & boyfriend so the entire stage & characters are visible immediately
		var pDad = focusOnTarget('dad');
		var pBf = focusOnTarget('boyfriend');
		var midX = (pDad.x + pBf.x) * 0.5;
		var midY = (pDad.y + pBf.y) * 0.5;
		FlxG.camera.scroll.set(midX - FlxG.width * 0.5, midY - FlxG.height * 0.5);
		FlxG.camera.zoom = FlxMath.bound(stageJson.defaultZoom, minZoom, maxZoom);
		refreshCharacterDropdowns();
	}
	
	function reloadStageDropDown()
	{
		var stageList:Array<String> = [];
		for (baseStage in StageBaseTemplates.BASE_STAGES)
			if (!stageList.contains(baseStage))
				stageList.push(baseStage);

		var foldersToCheck:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'stages/');
		for (folder in foldersToCheck)
		{
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;
			for (file in FileSystem.readDirectory(folder))
				if(file.toLowerCase().endsWith('.json'))
				{
					var stageToCheck = file.substr(0, file.length - '.json'.length);
					if(!stageList.contains(stageToCheck))
						stageList.push(stageToCheck);
				}
		}
		for (assetId in openfl.utils.Assets.list())
		{
			if (assetId != null && assetId.toLowerCase().endsWith('.json'))
			{
				var marker:Int = assetId.indexOf('/stages/');
				if (marker != -1)
				{
					var rel = assetId.substr(marker + '/stages/'.length);
					if (rel.indexOf('/') == -1)
					{
						var stageToCheck = rel.substr(0, rel.length - 5);
						if (stageToCheck.length > 0 && !stageList.contains(stageToCheck))
							stageList.push(stageToCheck);
					}
				}
			}
		}

		if(stageList.length < 1) stageList.push('');
		stageDropDown.list = stageList;
		stageDropDown.selectedLabel = lastLoadedStage;
		directoryDropDown.selectedLabel = stageJson.directory;
	}

	function checkUIOnObject()
	{
		if(UI_box.selectedName == 'Object')
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected >= 0)
			{
				var spr = stageSprites[spriteListRadioGroup.labels.length - selected - 1];
				if(spr != null && StageData.reservedNames.contains(spr.type))
					UI_box.selectedName = 'Data';
			}
			else UI_box.selectedName = 'Data';
		}
	}

	public function UIEvent(id:String, sender:Dynamic)
	{
		switch(id)
		{
			case PsychUIRadioGroup.CLICK_EVENT, PsychUIBox.CLICK_EVENT:
				if(sender == spriteListRadioGroup || sender == UI_box)
					checkUIOnObject();
				
			case PsychUICheckBox.CLICK_EVENT:
				unsavedProgress = true;

			case PsychUIInputText.CHANGE_EVENT, PsychUINumericStepper.CHANGE_EVENT:
				unsavedProgress = true;
		}
	}

	var outputTime:Float = 0;
	override function update(elapsed:Float)
	{
		if(createPopup.visible && (FlxG.mouse.justPressedRight || (FlxG.mouse.justPressed && !FlxG.mouse.overlaps(createPopup, camHUD))))
			createPopup.visible = createPopup.active = false;

		#if android
		if (_waitingAndroidPicker)
		{
			var res = StageAssetPicker.pollAndroidPicker();
			if (res.path.length > 0)
			{
				_waitingAndroidPicker = false;
				handlePickedStageAssetPath(res.path);
			}
			else if (res.cancelled)
			{
				_waitingAndroidPicker = false;
				_pendingAttachMode = null;
				_pendingXmlTarget = null;
			}
			else if (res.error.length > 0)
			{
				_waitingAndroidPicker = false;
				_pendingAttachMode = null;
				_pendingXmlTarget = null;
				showOutput(res.error, true);
			}
		}
		if (_waitingAndroidSave)
		{
			var sres = StageAssetPicker.pollAndroidSave();
			if (sres.path.length > 0)
			{
				_waitingAndroidSave = false;
				if (_pendingSaveKind == 'json') unsavedProgress = false;
				showOutput('Exported ${sres.path}!');
			}
			else if (sres.cancelled)
			{
				_waitingAndroidSave = false;
			}
			else if (sres.error.length > 0)
			{
				_waitingAndroidSave = false;
				showOutput(sres.error, true);
			}
		}
		#end

		if (songPreviewPlaying)
			updateSongPreview(elapsed);
		else if (autoTurnPreview)
		{
			autoTurnTimer += elapsed;
			if (autoTurnTimer >= 2.0)
			{
				autoTurnTimer = 0;
				autoTurnIsBF = !autoTurnIsBF;
				setCameraPreviewMode(autoTurnIsBF ? 3 : 1, false);
			}
		}

		for (basic in stageSprites)
			if (basic != null && basic.sprite != null)
				basic.update(curFilters, elapsed);

		super.update(elapsed);

		outputTime = Math.max(0, outputTime - elapsed);
		outputTxt.alpha = outputTime;

		if(PsychUIInputText.focusOn != null) return;

		if (hasSongPreview())
		{
			if (FlxG.keys.justPressed.SPACE)
			{
				toggleSongPreview();
				return;
			}
			if (songPreviewPlaying)
			{
				if (FlxG.keys.justPressed.LEFT) seekSongPreview(-5000);
				else if (FlxG.keys.justPressed.RIGHT) seekSongPreview(5000);
				else if (FlxG.keys.justPressed.BACKSPACE) restartSongPreview();
			}
		}

		if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.Z) { performUndo(); return; }
		if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.Y) { performRedo(); return; }

		var pointerOverUI:Bool = isPointerOverEditorUI();

		// native two-Finger Pinch-to-Zoom & two-Finger pan on mobile
		#if FLX_TOUCH
		var activeTouches:Array<flixel.input.touch.FlxTouch> = [];
		for (t in FlxG.touches.list)
			if (t != null && t.pressed)
				activeTouches.push(t);

		if (activeTouches.length >= 2)
		{
			// immediately cancel any accidental 1-finger prop drag before finger 2 landed
			if (gizmo != null && gizmo.isDragging)
			{
				var curSelCancel = getSelected(false);
				var isCharCancel:Bool = (curSelCancel != null && StageData.reservedNames.contains(curSelCancel.type));
				gizmo.cancelDrag(
					curSelCancel != null ? curSelCancel.sprite : null,
					function(nx, ny) applySelectedPos(nx, ny, false),
					function(sx, sy) if (!isCharCancel) applySelectedScale(sx, sy, false),
					function(ang) if (!isCharCancel) applySelectedAngle(ang, false)
				);
			}
			canvasPanning = false;

			var p0 = activeTouches[0].getScreenPosition(camHUD);
			var p1 = activeTouches[1].getScreenPosition(camHUD);
			var midX = (p0.x + p1.x) * 0.5;
			var midY = (p0.y + p1.y) * 0.5;
			var dxT:Float = p1.x - p0.x;
			var dyT:Float = p1.y - p0.y;
			var dist = Math.sqrt(dxT * dxT + dyT * dyT);
			p0.put();
			p1.put();

			if (!pinchActive)
			{
				pinchActive = true;
				pinchStartDist = Math.max(24, dist);
				pinchStartZoom = FlxG.camera.zoom;
				pinchLastMidX = midX;
				pinchLastMidY = midY;
				if (autoTurnPreview) { autoTurnPreview = false; if (miuixHUD != null) miuixHUD.refreshAutoTurnStyle(); }
				setCameraPreviewMode(0, false);
			}
			else
			{
				var ratio = dist / Math.max(24, pinchStartDist);
				FlxG.camera.zoom = FlxMath.bound(pinchStartZoom * ratio, minZoom, maxZoom);
				var pdx = (midX - pinchLastMidX) / Math.max(0.1, FlxG.camera.zoom);
				var pdy = (midY - pinchLastMidY) / Math.max(0.1, FlxG.camera.zoom);
				FlxG.camera.scroll.x -= pdx;
				FlxG.camera.scroll.y -= pdy;
				pinchLastMidX = midX;
				pinchLastMidY = midY;
				if (outputTxt != null)
				{
					outputTxt.color = FlxColor.WHITE;
					outputTxt.text = 'Zoom: ${Math.round(FlxG.camera.zoom * 100) / 100.0}x';
					outputTime = 0.65;
				}
			}
			pinchReleaseCooldown = 0.16;
		}
		else
		{
			pinchActive = false;
			if (pinchReleaseCooldown > 0)
				pinchReleaseCooldown -= elapsed;
		}
		#end

		// Mouse wheel zoom on canvas (when not hovering UI)
		if (!pointerOverUI && !pinchActive && FlxG.mouse.wheel != 0)
		{
			nudgeEditorZoom(FlxG.mouse.wheel * 0.08);
		}

		// Interactive 9-handle Transform Gizmo (Move, Squash/Stretch, Rotate) + Direct Canvas Click/Pan
		if (gizmo != null && !createPopup.visible && !pinchActive && pinchReleaseCooldown <= 0)
		{
			var curSel = getSelected(false);
			if (gizmo.isDragging && curSel != null)
			{
				var isChar:Bool = StageData.reservedNames.contains(curSel.type);
				if (posTxt != null) posTxt.visible = false;
				gizmo.updateDrag(curSel.sprite, camGame,
					function(nx, ny) { applySelectedPos(nx, ny, false); },
					function(sx, sy) { if (!isChar) applySelectedScale(sx, sy, false); },
					function(ang) { if (!isChar) applySelectedAngle(ang, false); },
					function(nx, ny) {
						if (isChar)
						{
							var ch:Character = cast curSel.sprite;
							var jx = Math.round(nx - ch.positionArray[0]);
							var jy = Math.round(ny - ch.positionArray[1]);
							return 'X: $jx   Y: $jy';
						}
						return 'X: ${Std.int(nx)}   Y: ${Std.int(ny)}';
					}
				);
				if (!gizmo.isDragging)
				{
					pushUndoSnapshot();
					syncStudioUI();
				}
			}
			else if (!pointerOverUI && FlxG.mouse.justPressed)
			{
				var hitHandle = (curSel != null && showSelectionQuad)
					? gizmo.hitTest(curSel.sprite, camGame, !StageData.reservedNames.contains(curSel.type))
					: states.editors.content.StageTransformGizmo.GizmoHandle.NONE;

				if (hitHandle != states.editors.content.StageTransformGizmo.GizmoHandle.NONE)
				{
					gizmo.beginDrag(hitHandle, curSel.sprite, camGame);
				}
				else
				{
					// Try selecting top-most sprite directly under cursor/finger
					var picked:StageEditorMetaSprite = pickSpriteAtPointer();
					if (picked != null)
					{
						selectMetaSprite(picked);
						gizmo.beginDrag(states.editors.content.StageTransformGizmo.GizmoHandle.BODY, picked.sprite, camGame);
					}
					else
					{
						// empty canvas drag -> smooth 1:1 camHUD-pixel camera pan
						canvasPanning = true;
						var hp = FlxG.mouse.getScreenPosition(camHUD);
						panLastScreenX = hp.x;
						panLastScreenY = hp.y;
						hp.put();
						if (autoTurnPreview) { autoTurnPreview = false; if (miuixHUD != null) miuixHUD.refreshAutoTurnStyle(); }
						setCameraPreviewMode(0, false);
					}
				}
			}
			else if (canvasPanning)
			{
				if (FlxG.mouse.pressed)
				{
					var hp = FlxG.mouse.getScreenPosition(camHUD);
					var pdx = (hp.x - panLastScreenX) / Math.max(0.1, FlxG.camera.zoom);
					var pdy = (hp.y - panLastScreenY) / Math.max(0.1, FlxG.camera.zoom);
					panLastScreenX = hp.x;
					panLastScreenY = hp.y;
					hp.put();
					FlxG.camera.scroll.x -= pdx;
					FlxG.camera.scroll.y -= pdy;
				}
				else canvasPanning = false;
			}
		}

		if(FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end #if mobile || mobileExitPressed #end)
		{
			#if mobile mobileExitPressed = false; #end
			requestExitEditor();
			return;
		}

		if(FlxG.keys.justPressed.W #if mobile || mobileLayerDelta < 0 #end)
		{
			#if mobile mobileLayerDelta = 0; #end
			spriteListRadioGroup.checked = FlxMath.wrap(spriteListRadioGroup.checked - 1, 0, spriteListRadioGroup.labels.length-1);
			trace(spriteListRadioGroup.checked);
			checkUIOnObject();
			updateSelectedUI();
		}
		else if(FlxG.keys.justPressed.S #if mobile || mobileLayerDelta > 0 #end)
		{
			#if mobile mobileLayerDelta = 0; #end
			spriteListRadioGroup.checked = FlxMath.wrap(spriteListRadioGroup.checked + 1, 0, spriteListRadioGroup.labels.length-1);
			trace(spriteListRadioGroup.checked);
			checkUIOnObject();
			updateSelectedUI();
		}

		if(FlxG.keys.justPressed.F1 || (helpBg.visible && FlxG.keys.justPressed.ESCAPE) #if mobile || mobileToggleHelp #end)
		{
			#if mobile mobileToggleHelp = false; #end
			helpBg.visible = !helpBg.visible;
			helpTexts.visible = helpBg.visible;
		}

		#if FLX_DEBUG
		if(FlxG.keys.justPressed.F3 #if mobile || mobileToggleHUD #end)
		#else
		if(FlxG.keys.justPressed.F2 #if mobile || mobileToggleHUD #end)
		#end
		{
			#if mobile mobileToggleHUD = false; #end
			UI_box.visible = !UI_box.visible;
			UI_box.active = !UI_box.active;

			var objs = [UI_stagebox, spriteListRadioGroup, spriteList_box];
			for (obj in objs)
			{
				obj.visible = UI_box.visible;
				if(!(obj is FlxText)) obj.active = UI_box.active;
			}
			spriteListRadioGroup.updateRadioItems();
		}
		
		if(FlxG.keys.justPressed.F12 #if mobile || mobileToggleQuad #end)
		{
			#if mobile mobileToggleQuad = false; #end
			showSelectionQuad = !showSelectionQuad;
		}
		
		var shiftMult:Float = 1;
		var ctrlMult:Float = 1;
		if(FlxG.keys.pressed.SHIFT #if mobile || mobileShiftToggle #end) shiftMult = 4;
		if(FlxG.keys.pressed.CONTROL) ctrlMult = 0.25;

		#if mobile
		inline function mBtnHeld(btn:PsychUIButton):Bool
			return btn != null && FlxG.mouse.pressed && FlxG.mouse.overlaps(btn.bg, camHUD);
		var mDirHeld:Array<Bool> = [false, false, false, false];
		var mDirJust:Array<Bool> = [false, false, false, false];
		for (i in 0...4)
		{
			var held = (i < mobileDirButtons.length && mBtnHeld(mobileDirButtons[i]));
			mDirHeld[i] = held;
			mDirJust[i] = held && !mobileDirPrevPressed[i];
			mobileDirPrevPressed[i] = held;
		}
		#end

		// CAMERA CONTROLS
		var camX:Float = 0;
		var camY:Float = 0;
		var camMove:Float = elapsed * 500 * shiftMult * ctrlMult;
		if (FlxG.keys.pressed.J #if mobile || (mobileModeCam && mDirHeld[0]) #end) camX -= camMove;
		if (FlxG.keys.pressed.K #if mobile || (mobileModeCam && mDirHeld[2]) #end) camY += camMove;
		if (FlxG.keys.pressed.L #if mobile || (mobileModeCam && mDirHeld[3]) #end) camX += camMove;
		if (FlxG.keys.pressed.I #if mobile || (mobileModeCam && mDirHeld[1]) #end) camY -= camMove;

		if(camX != 0 || camY != 0)
		{
			FlxG.camera.scroll.x += camX;
			FlxG.camera.scroll.y += camY;
			if(FlxG.camera.target != null) FlxG.camera.target = null;
			if(focusRadioGroup.checked > -1) focusRadioGroup.checked = -1;
		}

		var lastZoom = FlxG.camera.zoom;
		if(FlxG.keys.justPressed.R && !FlxG.keys.pressed.CONTROL)
			FlxG.camera.zoom = stageJson.defaultZoom;
		else if ((FlxG.keys.pressed.E #if mobile || mBtnHeld(mobileBtnZoomIn) #end) && FlxG.camera.zoom < maxZoom)
			FlxG.camera.zoom = Math.min(maxZoom, FlxG.camera.zoom + elapsed * FlxG.camera.zoom * shiftMult * ctrlMult);
		else if ((FlxG.keys.pressed.Q #if mobile || mBtnHeld(mobileBtnZoomOut) #end) && FlxG.camera.zoom > minZoom)
			FlxG.camera.zoom = Math.max(minZoom, FlxG.camera.zoom - elapsed * FlxG.camera.zoom * shiftMult * ctrlMult);
		
		// SPRITE X/Y
		var shiftMult:Float = 1;
		var ctrlMult:Float = 1;
		if(FlxG.keys.pressed.SHIFT #if mobile || mobileShiftToggle #end) shiftMult = 4;
		if(FlxG.keys.pressed.CONTROL) ctrlMult = 0.2;

		var moveX:Float = 0;
		var moveY:Float = 0;
		if (FlxG.keys.justPressed.LEFT #if mobile || (!mobileModeCam && mDirJust[0]) #end) moveX -= 5 * shiftMult * ctrlMult;
		if (FlxG.keys.justPressed.RIGHT #if mobile || (!mobileModeCam && mDirJust[3]) #end) moveX += 5 * shiftMult * ctrlMult;
		if (FlxG.keys.justPressed.UP #if mobile || (!mobileModeCam && mDirJust[1]) #end) moveY -= 5 * shiftMult * ctrlMult;
		if (FlxG.keys.justPressed.DOWN #if mobile || (!mobileModeCam && mDirJust[2]) #end) moveY += 5 * shiftMult * ctrlMult;

		if(FlxG.mouse.pressedRight && (FlxG.mouse.deltaScreenX != 0 || FlxG.mouse.deltaScreenY != 0))
		{
			moveX += FlxG.mouse.deltaScreenX * ctrlMult;
			moveY += FlxG.mouse.deltaScreenY * ctrlMult;
			_updateCamera();
		}

		if(moveX != 0 || moveY != 0)
		{
			var selected:Int = spriteListRadioGroup.checked;
			if(selected < 0) return;

			var spr = stageSprites[spriteListRadioGroup.labels.length - selected - 1];
			if(spr != null)
			{
				var displayX:Float, displayY:Float;
				spr.x = displayX = Math.round(spr.x + moveX);
				spr.y = displayY = Math.round(spr.y + moveY);
				var char:Character = cast spr.sprite;
				switch(spr.type)
				{
					case 'boyfriend':
						stageJson.boyfriend[0] = displayX = spr.x - char.positionArray[0];
						stageJson.boyfriend[1] = displayY = spr.y - char.positionArray[1];
					case 'gf':
						stageJson.girlfriend[0] = displayX = spr.x - char.positionArray[0];
						stageJson.girlfriend[1] = displayY = spr.y - char.positionArray[1];
					case 'dad':
						stageJson.opponent[0] = displayX = spr.x - char.positionArray[0];
						stageJson.opponent[1] = displayY = spr.y - char.positionArray[1];
				}
				posTxt.text = 'X: $displayX\nY: $displayY';
			}
		}
	}

	var curFilters:LoadFilters = (LOW_QUALITY)|(HIGH_QUALITY);
	override function draw()
	{
		if(persistentDraw || subState == null)
		{
			for (basic in stageSprites)
				if(basic != null && basic.sprite != null && basic.visible)
					basic.draw(curFilters);

			if (camOverlay != null && camOverlay.showFrames)
			{
				if (camOverlay.showAllTargets)
				{
					var dp = focusOnTarget('dad');
					camOverlay.drawFrameFor(camGame, dp.x, dp.y, stageJson.defaultZoom, 'DAD CAM', 0xFFFF6E9E);
					var bp = focusOnTarget('boyfriend');
					camOverlay.drawFrameFor(camGame, bp.x, bp.y, stageJson.defaultZoom, 'BF CAM', 0xFF54C8FF);
				}
				else if (activeCamModeIdx == 1)
				{
					var dp = focusOnTarget('dad');
					camOverlay.drawFrameFor(camGame, dp.x, dp.y, stageJson.defaultZoom, 'DAD CAM', 0xFFFF6E9E);
				}
				else if (activeCamModeIdx == 2)
				{
					var gp = focusOnTarget('gf');
					camOverlay.drawFrameFor(camGame, gp.x, gp.y, stageJson.defaultZoom, 'GF CAM', 0xFFFFA5E0);
				}
				else
				{
					var bp = focusOnTarget('boyfriend');
					camOverlay.drawFrameFor(camGame, bp.x, bp.y, stageJson.defaultZoom, 'BF CAM', 0xFF54C8FF);
				}
			}

			if(showSelectionQuad && spriteListRadioGroup.checkedRadio != null)
			{
				var spr = stageSprites[spriteListRadioGroup.labels.length - spriteListRadioGroup.checked - 1];
				if(spr != null)
				{
					if (gizmo != null)
						gizmo.drawFor(spr.sprite, camGame, !StageData.reservedNames.contains(spr.type));
					else
						drawDebugOnCamera(spr.sprite);
				}
			}
		}

		super.draw();
	}

	function focusOnTarget(target:String)
	{
		var focusPoint:FlxPoint = FlxPoint.weak(0, 0);
		switch(target)
		{
			case 'boyfriend':
				focusPoint.x += boyfriend.getMidpoint().x - boyfriend.cameraPosition[0] - 100;
				focusPoint.y += boyfriend.getMidpoint().y + boyfriend.cameraPosition[1] - 100;
				if(stageJson.camera_boyfriend != null && stageJson.camera_boyfriend.length > 1)
				{
					focusPoint.x += stageJson.camera_boyfriend[0];
					focusPoint.y += stageJson.camera_boyfriend[1];
				}
			case 'dad':
				focusPoint.x += dad.getMidpoint().x + dad.cameraPosition[0] + 150;
				focusPoint.y += dad.getMidpoint().y + dad.cameraPosition[1] - 100;
				if(stageJson.camera_opponent != null && stageJson.camera_opponent.length > 1)
				{
					focusPoint.x += stageJson.camera_opponent[0];
					focusPoint.y += stageJson.camera_opponent[1];
				}
			case 'gf':
				if(gf.visible)
				{
					focusPoint.x += gf.getMidpoint().x + gf.cameraPosition[0];
					focusPoint.y += gf.getMidpoint().y + gf.cameraPosition[1];
				}

				if(stageJson.camera_girlfriend != null && stageJson.camera_girlfriend.length > 1)
				{
					focusPoint.x += stageJson.camera_girlfriend[0];
					focusPoint.y += stageJson.camera_girlfriend[1];
				}
		}
		return focusPoint;
	}

	function repositionGirlfriend()
	{
		gf.setPosition(stageJson.girlfriend[0], stageJson.girlfriend[1]);
		gf.x += gf.positionArray[0];
		gf.y += gf.positionArray[1];
	}
	function repositionDad()
	{
		dad.setPosition(stageJson.opponent[0], stageJson.opponent[1]);
		dad.x += dad.positionArray[0];
		dad.y += dad.positionArray[1];
	}
	function repositionBoyfriend()
	{
		boyfriend.setPosition(stageJson.boyfriend[0], stageJson.boyfriend[1]);
		boyfriend.x += boyfriend.positionArray[0];
		boyfriend.y += boyfriend.positionArray[1];
	}
	
	public function drawDebugOnCamera(spr:FlxSprite)
	{
		if (spr == null || !spr.isOnScreen(FlxG.camera))
			return;

		@:privateAccess
		var lineSize = Std.int(Math.max(2, Math.floor(3 / FlxG.camera.zoom)));

		var sprX:Float = spr.x - spr.offset.x;
		var sprY:Float = spr.y - spr.offset.y;
		var sprWidth = Std.int(spr.frameWidth * spr.scale.x);
		var sprHeight = Std.int(spr.frameHeight * spr.scale.y);
		for (num => sel in selectionSprites.members)
		{
			sel.x = sprX;
			sel.y = sprY;
			switch(num)
			{
				case 0: //Top
					sel.setGraphicSize(sprWidth, lineSize);
				case 1: //Bottom
					sel.setGraphicSize(sprWidth, lineSize);
					sel.y += sprHeight - lineSize;
				case 2: //Left
					sel.setGraphicSize(lineSize, sprHeight);
				case 3: //Right
					sel.setGraphicSize(lineSize, sprHeight);
					sel.x += sprWidth - lineSize;
			}
			sel.updateHitbox();
			sel.scrollFactor.set(spr.scrollFactor.x, spr.scrollFactor.y);
		}
		selectionSprites.draw();
	}

	// save

	function saveObjectsToJson()
	{
		stageJson.objects = [];
		for (basic in stageSprites)
			stageJson.objects.push(basic.formatToJson());
	}

	var fileDialog:FileDialogHandler = new FileDialogHandler();

	function saveData()
	{
		if(!fileDialog.completed) return;

		saveObjectsToJson();
		var data = haxe.Json.stringify(stageJson, '\t');
		if (data.length > 0)
		{
			fileDialog.save('$lastLoadedStage.json', data,
				() -> FlxG.log.notice('Successfully saved file.'),
				null,
				() -> FlxG.log.error('Problem saving file'));
		}
	}

	var _makeNewSprite = null;
	public function loadImage(onNewSprite:String = null) {
		if(!fileDialog.completed) return;

		_makeNewSprite = onNewSprite;
		var filters = [new FileFilter('PNG (Image)', '*.png'), new FileFilter('XML (Sparrow)', '*.xml'), new FileFilter('JSON (Aseprite)', '*.json'), new FileFilter('TXT (Packer)', '*.txt')];
		fileDialog.open(null, 'Load Stage Image', filters, onStageImageLoaded, onStageImageCancel, onStageImageCancel);
	}

	private function onStageImageLoaded()
	{
		#if sys
		var fullPath:String = fileDialog.path;

		function loadSprite(imageToLoad:String)
		{
			if(_makeNewSprite != null)
			{
				if(_makeNewSprite == 'animatedSprite' && !Paths.fileExists('images/$imageToLoad.xml', TEXT) &&
					!Paths.fileExists('images/$imageToLoad.json', TEXT) && !Paths.fileExists('images/$imageToLoad.txt', TEXT))
				{
					showOutput('No Animation file found with the same name of the image!', true);
					_makeNewSprite = null;
					return;
				}
				insertMeta(new StageEditorMetaSprite({type: _makeNewSprite, name: findUnoccupiedName()}, new ModchartSprite()));
			}
			var selected = getSelected();
			tryLoadImage(selected, imageToLoad);
			
			if(_makeNewSprite != null)
			{
				selected.sprite.x = Math.round(FlxG.camera.scroll.x + FlxG.width/2 - selected.sprite.width/2);
				selected.sprite.y = Math.round(FlxG.camera.scroll.y + FlxG.height/2 - selected.sprite.height/2);
				posTxt.visible = true;
				posTxt.text = 'X: ${selected.sprite.x}\nY: ${selected.sprite.y}';
			}
			_makeNewSprite = null;
		}

		if(fullPath != null)
		{
			fullPath = fullPath.replace('\\', '/');
			var prefixes:Array<String> = [Sys.getCwd().replace('\\', '/')];
			#if mobile
			prefixes.push(mobile.StorageUtil.getStorageDirectory().replace('\\', '/'));
			#end
			for (rawPrefix in prefixes)
			{
				var prefix = rawPrefix.endsWith('/') ? rawPrefix : rawPrefix + '/';
				if(fullPath.startsWith(prefix))
				{
					var relPath = fullPath.substr(prefix.length);
					if((relPath.startsWith('assets/') #if MODS_ALLOWED || relPath.startsWith('mods/') #end) && relPath.contains('/images/'))
					{
						loadSprite(relPath.substring(relPath.indexOf('/images/') + '/images/'.length, relPath.lastIndexOf('.')));
						return;
					}
				}
			}

			createPopup.visible = createPopup.active = false;
			#if MODS_ALLOWED
			var modFolder:String = (targetModFolder != null && targetModFolder.length > 0)
				? Paths.mods('$targetModFolder/images/')
				: Paths.mods('${StageAssetPicker.DEFAULT_EXPORT_MOD}/images/');
			openSubState(new BasePrompt(480, 160, 'This file is not inside Uli Engine.', function(state:BasePrompt)
			{
				var txt = new FlxText(0, state.bg.y + 60, 460, 'Copy to: "$modFolder"?', 11);
				txt.alignment = CENTER;
				txt.screenCenter(X);
				txt.cameras = state.cameras;
				state.add(txt);
				
				var btnY = 390;
				var btn = new PsychUIButton(0, btnY, 'OK', function() {
					var fileName = fullPath.substring(fullPath.lastIndexOf('/') + 1, fullPath.lastIndexOf('.'));
					var pathNoExt = fullPath.substring(0, fullPath.lastIndexOf('.'));
					function saveFile(ext:String)
					{
						var p1 = '$pathNoExt.$ext';
						var p2 = modFolder + '$fileName.$ext';
						trace(p1, p2);
						if(FileSystem.exists(p1))
							File.saveBytes(p2, File.getBytes(p1));
					}

					FileSystem.createDirectory(modFolder);
					saveFile('png');
					saveFile('xml');
					saveFile('txt');
					saveFile('json');
					loadSprite(fileName);
					state.close();
				});
				btn.normalStyle.bgColor = FlxColor.GREEN;
				btn.normalStyle.textColor = FlxColor.WHITE;
				btn.screenCenter(X);
				btn.x -= 100;
				btn.cameras = state.cameras;
				state.add(btn);

				var btn = new PsychUIButton(0, btnY, 'Cancel', function()
				{
					_makeNewSprite = null;
					state.close();
				});
				btn.screenCenter(X);
				btn.x += 100;
				btn.cameras = state.cameras;
				state.add(btn);
			}));
			#else
			showOutput('ERROR! File cannot be used, move it to "assets" and recompile.', true);
			#end
		}
		#else
		trace('File couldn\'t be loaded! You aren\'t on Desktop, are you?');
		#end
	}

	function tryLoadImage(spr:StageEditorMetaSprite, imgPath:String)
	{
		if(spr == null || StageData.reservedNames.contains(spr.type) || spr.type == 'square' || imgPath == null) return;

		spr.image = imgPath;
		updateSelectedUI();
	}

	private function onStageImageCancel()
	{
		if(_makeNewSprite != null)
		{
			createPopup.visible = createPopup.active = false;
			_makeNewSprite = null;
		}
		trace('Cancelled file loading.');
	}

	// v2.1 VISUAL STAGE CREATOR STUDIO CONTROLLERS (PsychUI + Native MIUIX)

	function hidePsychChromeForMiuix()
	{
		for (m in members)
		{
			if (m == null || m == camFollow || m == outputTxt || m == helpBg || m == helpTexts || m == createPopup) continue;
			if (gizmo != null && (m == gizmo.badgeBg || m == gizmo.badgeTxt)) continue;
			m.visible = false;
			m.active = false;
			psychChromeHidden.push(m);
		}
		if (posTxt != null) posTxt.visible = false;
	}

	function buildPsychV21QuickBar()
	{
		psychQuickBar = new FlxSpriteGroup();
		psychQuickBar.scrollFactor.set();
		psychQuickBar.cameras = [camHUD];
		add(psychQuickBar);

		var bx:Float = 290;
		var by:Float = #if mobile 34 #else 6 #end;
		inline function qBtn(lbl:String, w:Int, col:Int, cb:Void->Void):PsychUIButton
		{
			var b = new PsychUIButton(bx, by, lbl, cb, w, 24);
			b.normalStyle.bgColor = col;
			b.normalStyle.textColor = FlxColor.WHITE;
			b.cameras = [camHUD];
			b.scrollFactor.set();
			psychQuickBar.add(b);
			bx += w + 4;
			return b;
		}
		qBtn('Stages', 56, 0xFF1F5EC4, function() openStageBrowser());
		psychModBtn = qBtn('Mod:MyExport', 92, 0xFF2B3E5E, function() cycleTargetMod());
		qBtn('+ PNG', 52, 0xFF277AF7, function() attachExternalAsset('sprite'));
		qBtn('+ XML', 52, 0xFF1F5EC4, function() attachExternalAsset('animatedSprite'));
		psychAspectBtn = qBtn('16:9+20:9', 72, 0xFF0E4D6E, function() cycleCameraAspectMode());
		qBtn('Auto', 44, 0xFF287D56, function() {
			toggleAutoTurnPreview();
			showOutput(autoTurnPreview ? 'Simulating Dad <-> BF Camera Turns' : 'Stopped Camera Turn Preview');
		});
		if (hasSongPreview())
		{
			psychSongBtn = qBtn('Play Song', 68, 0xFF1E6F50, function() toggleSongPreview());
			qBtn('-5s', 30, 0xFF334155, function() seekSongPreview(-5000));
			qBtn('+5s', 30, 0xFF334155, function() seekSongPreview(5000));
		}
		qBtn('Undo', 42, 0xFF3E4252, function() performUndo());
		qBtn('Redo', 42, 0xFF3E4252, function() performRedo());
		qBtn('Export', 54, 0xFF23A55A, function() triggerSaveStage());
		qBtn('Lua', 38, 0xFF6B4C9A, function() exportStageLua());
	}

	function isPointerOverEditorUI():Bool
	{
		if (useMiuixStudio && miuixHUD != null)
			return miuixHUD.isPointerOverUI();

		var p = FlxG.mouse.getScreenPosition(camHUD);
		var px:Float = p.x;
		var py:Float = p.y;
		p.put();
		if (UI_box != null && UI_box.visible && px >= UI_box.x && px <= UI_box.x + UI_box.width && py >= UI_box.y && py <= UI_box.y + UI_box.height) return true;
		if (UI_stagebox != null && UI_stagebox.visible && px >= UI_stagebox.x && px <= UI_stagebox.x + UI_stagebox.width && py >= UI_stagebox.y && py <= UI_stagebox.y + UI_stagebox.height) return true;
		if (spriteList_box != null && spriteList_box.visible && px >= spriteList_box.x && px <= spriteList_box.x + spriteList_box.width && py >= spriteList_box.y && py <= spriteList_box.y + spriteList_box.height) return true;
		if (py >= FlxG.height - 64) return true;
		if (psychQuickBar != null && psychQuickBar.visible && py <= 64 && px >= 285 && px <= 1120) return true;
		return false;
	}

	function pickSpriteAtPointer():StageEditorMetaSprite
	{
		var idx:Int = stageSprites.length - 1;
		while (idx >= 0)
		{
			var meta = stageSprites[idx--];
			if (meta == null || !meta.visible || meta.sprite == null) continue;
			var sp = FlxG.mouse.getScreenPosition(camGame);
			var wx:Float = sp.x + camGame.scroll.x * meta.sprite.scrollFactor.x;
			var wy:Float = sp.y + camGame.scroll.y * meta.sprite.scrollFactor.y;
			sp.put();
			var fw:Float = (meta.sprite.frameWidth > 0) ? meta.sprite.frameWidth : meta.sprite.width;
			var fh:Float = (meta.sprite.frameHeight > 0) ? meta.sprite.frameHeight : meta.sprite.height;
			var vw:Float = fw * Math.abs(meta.sprite.scale.x);
			var vh:Float = fh * Math.abs(meta.sprite.scale.y);
			var left:Float = meta.sprite.x - meta.sprite.offset.x + meta.sprite.origin.x * (1.0 - Math.abs(meta.sprite.scale.x));
			var top:Float = meta.sprite.y - meta.sprite.offset.y + meta.sprite.origin.y * (1.0 - Math.abs(meta.sprite.scale.y));
			if (wx >= left && wx <= left + vw && wy >= top && wy <= top + vh)
				return meta;
		}
		return null;
	}

	public function syncStudioUI()
	{
		var aspectMode:Int = (camOverlay != null) ? camOverlay.aspectMode : 2;
		if (miuixHUD != null)
		{
			var sel = getSelected(false);
			miuixHUD.rebuildLayerList(stageSprites, sel);
			miuixHUD.syncFromEditor(lastLoadedStage, stageJson, sel, activeCamModeIdx, targetModFolder, aspectMode);
		}
		if (psychModBtn != null)
		{
			var md:String = (targetModFolder != null && targetModFolder.length > 0) ? targetModFolder : StageAssetPicker.DEFAULT_EXPORT_MOD;
			if (md.length > 9) md = md.substr(0, 8) + '..';
			psychModBtn.label = 'Mod:$md';
		}
		if (psychAspectBtn != null)
			psychAspectBtn.label = (aspectMode == 1) ? '20:9 Phone' : (aspectMode == 2 ? '16:9+20:9' : '16:9 PC');
	}

	public function refreshMiuixLayers()
	{
		if (miuixHUD != null)
			miuixHUD.rebuildLayerList(stageSprites, getSelected(false));
	}

	function pushUndoSnapshot()
	{
		saveObjectsToJson();
		var snap = haxe.Json.stringify(stageJson);
		if (undoStack.length > 0 && undoStack[undoStack.length - 1] == snap) return;
		undoStack.push(snap);
		if (undoStack.length > 30) undoStack.shift();
		redoStack = [];
	}

	function restoreFromSnapshot(snap:String)
	{
		try
		{
			stageJson = cast tjson.TJSON.parse(snap);
			updateSpriteList();
			updateStageDataUI();
			repositionGirlfriend();
			repositionDad();
			repositionBoyfriend();
			syncStudioUI();
		}
		catch (_:Dynamic) {}
	}

	public function performUndo()
	{
		if (undoStack.length <= 1) { showOutput('Nothing to undo.'); return; }
		var cur:String = undoStack.pop();
		redoStack.push(cur);
		restoreFromSnapshot(undoStack[undoStack.length - 1]);
		showOutput('Undo');
	}

	public function performRedo()
	{
		if (redoStack.length == 0) { showOutput('Nothing to redo.'); return; }
		var next:String = redoStack.pop();
		undoStack.push(next);
		restoreFromSnapshot(next);
		showOutput('Redo');
	}

	public function attachExternalAsset(mode:String)
	{
		_pendingAttachMode = (mode != null) ? mode : 'replace';
		_pendingXmlTarget = null;
		#if android
		_waitingAndroidPicker = true;
		StageAssetPicker.startPicker('png', 'Select Stage PNG', null, null, function(err) {
			_waitingAndroidPicker = false;
			showOutput(err, true);
		});
		#else
		StageAssetPicker.startPicker('png', mode == 'animatedSprite' ? 'Select Animated Sprite PNG' : 'Select Stage Image PNG',
			function(p) handlePickedStageAssetPath(p),
			function() { _pendingAttachMode = null; },
			function(err) { _pendingAttachMode = null; showOutput(err, true); }
		);
		#end
	}

	function handlePickedStageAssetPath(srcPath:String)
	{
		if (_pendingAttachMode == 'importStageJson')
		{
			_pendingAttachMode = null;
			try
			{
				var raw = File.getContent(srcPath);
				var parsed:Dynamic = tjson.TJSON.parse(raw);
				if (parsed != null)
				{
					var nm:String = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(srcPath));
					isBaseTemplateStage = false;
					loadedSourceMod = targetModFolder;
					var prevBypass:Bool = Paths.bypassMods;
					Paths.bypassMods = false;
					var imp = StageModImporter.prepareStageForEditor(parsed, nm, loadedSourceMod, srcPath);
					stageJson = imp.stageJson;
					lastLoadedStage = StageAssetPicker.sanitizeName(nm, 'imported_stage');
					loadJsonAssetDirectory();
					updateSpriteList();
					updateStageDataUI();
					reloadCharacters();
					Paths.bypassMods = prevBypass;
					pushUndoSnapshot();
					syncStudioUI();
					var note:String = (imp.sourceNote != null && imp.sourceNote.length > 0) ? ' (${imp.sourceNote})' : '';
					showOutput('Imported Stage JSON: $lastLoadedStage$note');
				}
				else showOutput('Invalid Stage JSON file.', true);
			}
			catch (e:Dynamic)
			{
				showOutput('Failed to import Stage JSON: $e', true);
			}
			return;
		}

		// attaching paired XML atlas to an animated sprite
		if (_pendingXmlTarget != null)
		{
			var t = _pendingXmlTarget;
			_pendingXmlTarget = null;
			if (StageAssetPicker.attachAtlasToImported(srcPath, t.dstDir, t.baseName))
			{
				#if MODS_ALLOWED
				Mods.currentModDirectory = targetModFolder;
				#end
				finalizeAnimatedSprite(t.meta, t.imageKey);
				pushUndoSnapshot();
				syncStudioUI();
				showOutput('Attached XML & loaded animations for "${t.baseName}"!');
			}
			else showOutput('Could not attach XML file.', true);
			return;
		}

		var imported = StageAssetPicker.importPickedImage(srcPath, lastLoadedStage, targetModFolder);
		#if MODS_ALLOWED
		Mods.currentModDirectory = targetModFolder;
		#end
		var mode:String = _pendingAttachMode;
		_pendingAttachMode = null;

		if (mode == 'replace')
		{
			var sel = getSelected();
			if (sel == null) { showOutput('Select a sprite first.', true); return; }
			sel.image = imported.imageKey;
			if (sel.type == 'animatedSprite') finalizeAnimatedSprite(sel, imported.imageKey);
			pushUndoSnapshot();
			updateSelectedUI();
			syncStudioUI();
			showOutput('Updated sprite image: ${imported.imageKey}');
			return;
		}

		var isAnim = (mode == 'animatedSprite');
		var meta = new StageEditorMetaSprite({type: isAnim ? 'animatedSprite' : 'sprite', name: findUnoccupiedName(imported.baseName)}, new ModchartSprite());
		insertMeta(meta);
		meta.sprite.x = Math.round(FlxG.camera.scroll.x + FlxG.width * 0.5);
		meta.sprite.y = Math.round(FlxG.camera.scroll.y + FlxG.height * 0.5);

		if (isAnim)
		{
			if (imported.hasAtlas)
			{
				finalizeAnimatedSprite(meta, imported.imageKey);
				meta.sprite.x = Math.round(FlxG.camera.scroll.x + FlxG.width * 0.5 - meta.sprite.width * 0.5);
				meta.sprite.y = Math.round(FlxG.camera.scroll.y + FlxG.height * 0.5 - meta.sprite.height * 0.5);
				pushUndoSnapshot();
				updateSelectedUI();
				syncStudioUI();
				showOutput('Added Animated Sprite (${imported.imageKey})!');
			}
			else
			{
				// step 2 guided picker for Sparrow.xml
				_pendingXmlTarget = {imageKey: imported.imageKey, dstDir: imported.dstDir, baseName: imported.baseName, meta: meta};
				showOutput('Now pick matching .XML Sparrow file for ${imported.baseName}...');
				#if android
				_waitingAndroidPicker = true;
				StageAssetPicker.startPicker('xml', 'Select Matching Sparrow XML', null, null, function(err) {
					_waitingAndroidPicker = false;
					_pendingXmlTarget = null;
					showOutput(err, true);
				});
				#else
				StageAssetPicker.startPicker('xml', 'Select Matching Sparrow .XML for ${imported.baseName}',
					function(xp) handlePickedStageAssetPath(xp),
					function() { _pendingXmlTarget = null; showOutput('XML pick cancelled.', true); },
					function(err) { _pendingXmlTarget = null; showOutput(err, true); }
				);
				#end
			}
		}
		else
		{
			meta.image = imported.imageKey;
			meta.sprite.x = Math.round(FlxG.camera.scroll.x + FlxG.width * 0.5 - meta.sprite.width * 0.5);
			meta.sprite.y = Math.round(FlxG.camera.scroll.y + FlxG.height * 0.5 - meta.sprite.height * 0.5);
			pushUndoSnapshot();
			updateSelectedUI();
			syncStudioUI();
			showOutput('Added Image: ${imported.imageKey}');
		}
	}

	function finalizeAnimatedSprite(meta:StageEditorMetaSprite, imageKey:String)
	{
		meta.image = imageKey;
		var prefixes:Array<String> = StageAssetPicker.extractSparrowPrefixes(imageKey);
		if (meta.animations == null) meta.animations = [];
		if (prefixes.length > 0 && meta.animations.length == 0)
		{
			var spr:ModchartSprite = cast meta.sprite;
			for (i => pref in prefixes)
			{
				var animName:String = (i == 0) ? 'idle' : StageAssetPicker.sanitizeName(pref, 'anim$i');
				meta.animations.push({
					anim: animName,
					name: pref,
					fps: 24,
					loop: (i == 0),
					indices: [],
					offsets: [0, 0]
				});
				spr.animation.addByPrefix(animName, pref, 24, (i == 0));
			}
			meta.firstAnimation = meta.animations[0].anim;
			spr.playAnim(meta.firstAnimation, true);
			spr.updateHitbox();
		}
	}

	public function addSolidRectSprite()
	{
		var meta = new StageEditorMetaSprite({type: 'square', scale: [240, 240], name: findUnoccupiedName('solid')}, new ModchartSprite());
		meta.sprite.makeGraphic(1, 1, FlxColor.WHITE);
		meta.setScale(240, 240);
		meta.sprite.x = Math.round(FlxG.camera.scroll.x + FlxG.width * 0.5 - 120);
		meta.sprite.y = Math.round(FlxG.camera.scroll.y + FlxG.height * 0.5 - 120);
		insertMeta(meta);
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function duplicateSelectedSprite()
	{
		var sel = getSelected();
		if (sel == null) { showOutput('Select a non-character sprite to duplicate.', true); return; }
		var data:Dynamic = sel.formatToJson();
		data.name = findUnoccupiedName(sel.name + '_copy');
		data.x = sel.x + 24;
		data.y = sel.y + 24;
		var spr = new ModchartSprite(data.x, data.y);
		if (sel.type == 'square') spr.makeGraphic(1, 1, FlxColor.WHITE);
		var copyMeta = new StageEditorMetaSprite(data, spr);
		if (sel.type == 'sprite' || sel.type == 'animatedSprite')
			copyMeta.image = sel.image;
		if (sel.type == 'animatedSprite' && sel.animations != null)
		{
			copyMeta.animations = [];
			for (a in sel.animations)
			{
				var na:objects.Character.AnimArray = {anim: a.anim, name: a.name, fps: a.fps, loop: a.loop, indices: a.indices != null ? a.indices.copy() : [], offsets: a.offsets != null ? a.offsets.copy() : [0, 0]};
				copyMeta.animations.push(na);
				if (na.indices != null && na.indices.length > 0) spr.animation.addByIndices(na.anim, na.name, na.indices, '', na.fps, na.loop);
				else spr.animation.addByPrefix(na.anim, na.name, na.fps, na.loop);
				if (na.offsets != null && na.offsets.length >= 2) spr.addOffset(na.anim, na.offsets[0], na.offsets[1]);
			}
			if (copyMeta.firstAnimation != null) spr.playAnim(copyMeta.firstAnimation, true);
		}
		copyMeta.setScale(sel.scale[0], sel.scale[1]);
		copyMeta.setScrollFactor(sel.scroll[0], sel.scroll[1]);
		copyMeta.angle = sel.angle;
		copyMeta.alpha = sel.alpha;
		copyMeta.flipX = sel.flipX;
		copyMeta.flipY = sel.flipY;
		copyMeta.blend = sel.blend;
		insertMeta(copyMeta, 1);
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function deleteSelectedSprite()
	{
		var sel = getSelected();
		if (sel == null) return;
		stageSprites.remove(sel);
		sel.sprite = FlxDestroyUtil.destroy(sel.sprite);
		updateSpriteListRadio();
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function moveSelectedLayer(delta:Int)
	{
		var sel = getSelected(false);
		if (sel == null) return;
		var curIdx:Int = stageSprites.indexOf(sel);
		var targetIdx = Std.int(FlxMath.bound(curIdx + delta, 0, stageSprites.length - 1));
		if (curIdx == targetIdx) return;
		stageSprites.remove(sel);
		stageSprites.insert(targetIdx, sel);
		updateSpriteListRadio();
		selectMetaSprite(sel);
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function selectMetaSprite(meta:StageEditorMetaSprite)
	{
		var idx:Int = stageSprites.indexOf(meta);
		if (idx < 0) return;
		spriteListRadioGroup.checked = stageSprites.length - idx - 1;
		checkUIOnObject();
		updateSelectedUI();
		syncStudioUI();
	}

	public function applySelectedPos(nx:Null<Float>, ny:Null<Float>, recordUndo:Bool = true)
	{
		var sel = getSelected(false);
		if (sel == null) return;
		if (nx != null) sel.x = nx;
		if (ny != null) sel.y = ny;
		if (StageData.reservedNames.contains(sel.type))
		{
			var char:Character = cast sel.sprite;
			switch (sel.type)
			{
				case 'boyfriend': stageJson.boyfriend[0] = sel.x - char.positionArray[0]; stageJson.boyfriend[1] = sel.y - char.positionArray[1];
				case 'dad': stageJson.opponent[0] = sel.x - char.positionArray[0]; stageJson.opponent[1] = sel.y - char.positionArray[1];
				case 'gf': stageJson.girlfriend[0] = sel.x - char.positionArray[0]; stageJson.girlfriend[1] = sel.y - char.positionArray[1];
			}
			_updateCamera();
		}
		unsavedProgress = true;
		if (recordUndo) { pushUndoSnapshot(); syncStudioUI(); }
		else if (!useMiuixStudio) updateSelectedUI();
	}

	public function applySelectedScale(sx:Null<Float>, sy:Null<Float>, recordUndo:Bool = true)
	{
		var sel = getSelected();
		if (sel == null) return;
		var curX:Float = sel.scale[0];
		var curY:Float = sel.scale[1];
		var nextX:Float = sx != null ? sx : curX;
		var nextY:Float = sy != null ? sy : curY;
		if (gizmo != null && gizmo.lockAspect && recordUndo)
		{
			if (sx != null && sy == null && curX != 0) nextY = Math.round((curY * (nextX / curX)) * 100.0) / 100.0;
			else if (sy != null && sx == null && curY != 0) nextX = Math.round((curX * (nextY / curY)) * 100.0) / 100.0;
		}
		sel.setScale(nextX, nextY);
		unsavedProgress = true;
		if (recordUndo) { pushUndoSnapshot(); syncStudioUI(); }
		else if (!useMiuixStudio) updateSelectedUI();
	}

	public function applySquashPreset(multX:Float, multY:Float)
	{
		var sel = getSelected();
		if (sel == null) return;
		if (multX == 1.0 && multY == 1.0)
			sel.setScale(sel.type == 'square' ? 200 : 1.0, sel.type == 'square' ? 200 : 1.0);
		else
			sel.setScale(Math.round(sel.scale[0] * multX * 100.0) / 100.0, Math.round(sel.scale[1] * multY * 100.0) / 100.0);
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function setLockAspect(v:Bool)
	{
		if (gizmo != null) gizmo.lockAspect = v;
	}

	public function applySelectedAngle(ang:Float, recordUndo:Bool = true)
	{
		var sel = getSelected();
		if (sel == null) return;
		sel.angle = ang;
		unsavedProgress = true;
		if (recordUndo) { pushUndoSnapshot(); syncStudioUI(); }
		else if (!useMiuixStudio) updateSelectedUI();
	}

	public function applySelectedFlip(fx:Null<Bool>, fy:Null<Bool>)
	{
		var sel = getSelected();
		if (sel == null) return;
		if (fx != null) sel.flipX = fx;
		if (fy != null) sel.flipY = fy;
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function applySelectedScroll(scx:Null<Float>, scy:Null<Float>)
	{
		var sel = getSelected();
		if (sel == null) return;
		sel.setScrollFactor(scx, scy);
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function applySelectedAlpha(a:Float)
	{
		var sel = getSelected();
		if (sel == null) return;
		sel.alpha = a;
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function applySelectedAA(v:Bool)
	{
		var sel = getSelected();
		if (sel == null) return;
		sel.antialiasing = v;
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function cycleSelectedBlend(list:Array<String>)
	{
		var sel = getSelected();
		if (sel == null) return;
		var cur:Int = list.indexOf(sel.blend);
		sel.blend = list[(cur + 1) % list.length];
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function applySelectedColor(hex:String)
	{
		var sel = getSelected();
		if (sel == null) return;
		sel.color = hex;
		unsavedProgress = true;
		pushUndoSnapshot();
		syncStudioUI();
	}

	public function openAnimationSubState()
	{
		var sel = getSelected();
		if (sel == null || sel.type != 'animatedSprite')
		{
			showOutput('Select an Animated Sprite (PNG+XML) first.', true);
			return;
		}
		destroySubStates = false;
		persistentDraw = false;
		animationEditor.target = sel;
		unsavedProgress = true;
		openSubState(animationEditor);
	}

	public function applyStageZoom(z:Float)
	{
		stageJson.defaultZoom = z;
		FlxG.camera.zoom = z;
		if (zoomStepper != null) zoomStepper.value = z;
		unsavedProgress = true;
	}

	public function applyCamSpeed(s:Float)
	{
		stageJson.camera_speed = s;
		FlxG.camera.followLerp = 0.04 * s;
		if (cameraSpeedStepper != null) cameraSpeedStepper.value = s;
		unsavedProgress = true;
	}

	public function setCamOverlayFlags(frames:Null<Bool>, wide209:Null<Bool>, allTargets:Null<Bool>)
	{
		if (camOverlay == null) return;
		if (frames != null) camOverlay.showFrames = frames;
		if (wide209 != null) camOverlay.showWidescreen209 = wide209;
		if (allTargets != null) camOverlay.showAllTargets = allTargets;
	}

	public function applyCharCamOffset(target:String, cx:Null<Float>, cy:Null<Float>)
	{
		var arr:Array<Float> = switch (target)
		{
			case 'dad': if (stageJson.camera_opponent == null) stageJson.camera_opponent = [0, 0]; stageJson.camera_opponent;
			case 'gf': if (stageJson.camera_girlfriend == null) stageJson.camera_girlfriend = [0, 0]; stageJson.camera_girlfriend;
			default: if (stageJson.camera_boyfriend == null) stageJson.camera_boyfriend = [0, 0]; stageJson.camera_boyfriend;
		};
		if (cx != null) arr[0] = cx;
		if (cy != null) arr[1] = cy;
		if (activeCamModeIdx > 0) setCameraPreviewMode(activeCamModeIdx, false);
		unsavedProgress = true;
	}

	public function applyHideGF(hide:Bool)
	{
		stageJson.hide_girlfriend = hide;
		gf.visible = !hide;
		if (hideGirlfriendCheckbox != null) hideGirlfriendCheckbox.checked = hide;
		unsavedProgress = true;
	}

	public function cyclePreviewCharacter(slot:String)
	{
		var list:Array<String> = (oppDropdown != null && oppDropdown.list != null && oppDropdown.list.length > 0) ? oppDropdown.list : ['bf', 'dad', 'gf'];
		var curChar:String = switch (slot) { case 'dad': dad.curCharacter; case 'gf': gf.curCharacter; default: boyfriend.curCharacter; };
		var idx:Int = (list.indexOf(curChar) + 1) % list.length;
		var next:String = list[idx];
		if (stageJson._editorMeta == null) stageJson._editorMeta = {dad: 'dad', gf: 'gf', boyfriend: 'bf'};
		switch (slot)
		{
			case 'dad': dad.changeCharacter(next); stageJson._editorMeta.dad = next; repositionDad();
			case 'gf': gf.changeCharacter(next); stageJson._editorMeta.gf = next; repositionGirlfriend();
			default: boyfriend.changeCharacter(next); stageJson._editorMeta.boyfriend = next; repositionBoyfriend();
		}
		showOutput('${slot.toUpperCase()} preview -> $next');
		syncStudioUI();
	}

	public function setCameraAspectMode(mode:Int)
	{
		if (camOverlay == null) return;
		camOverlay.aspectMode = Std.int(FlxMath.bound(mode, 0, 2));
		camOverlay.showFrames = true;
		// when previewing 20:9 mobile on a 16:9 PC monitor, fit zoom so the ENTIRE 20:9 phone viewport is visible
		if (activeCamModeIdx > 0)
			setCameraPreviewMode(activeCamModeIdx, false);
		else if (camOverlay.aspectMode == 1 && FlxG.width < 1500)
			FlxG.camera.zoom = FlxMath.bound(stageJson.defaultZoom * (FlxG.width / 1600.0) * 0.94, minZoom, maxZoom);
		syncStudioUI();
		showOutput('Camera Preview: ${camOverlay.getAspectLabel()}');
	}

	public function cycleCameraAspectMode()
	{
		var cur:Int = (camOverlay != null) ? camOverlay.aspectMode : 2;
		setCameraAspectMode((cur + 1) % 3);
	}

	public function setCameraPreviewMode(modeIdx:Int, stopAuto:Bool = true)
	{
		if (stopAuto) autoTurnPreview = false;
		activeCamModeIdx = modeIdx;
		if (modeIdx == 0)
		{
			FlxG.camera.target = null;
			if (focusRadioGroup != null) focusRadioGroup.checked = -1;
		}
		else
		{
			var targetName:String = (modeIdx == 1) ? 'dad' : ((modeIdx == 2) ? 'gf' : 'boyfriend');
			var pt = focusOnTarget(targetName);
			camFollow.setPosition(pt.x, pt.y);
			FlxG.camera.target = camFollow;
			var targetZoom:Float = stageJson.defaultZoom;
			// on a 16:9 PC monitor, auto-fit zoom slightly when previewing 20:9 mobile so the full 20:9 screen fits inside the window
			if (camOverlay != null && camOverlay.aspectMode == 1 && FlxG.width < 1500)
				targetZoom = FlxMath.bound(stageJson.defaultZoom * (FlxG.width / 1600.0) * 0.94, minZoom, maxZoom);
			FlxG.camera.zoom = targetZoom;
			if (focusRadioGroup != null) focusRadioGroup.checked = (modeIdx == 1 ? 0 : (modeIdx == 3 ? 1 : 2));
		}
		syncStudioUI();
	}

	public function toggleAutoTurnPreview()
	{
		autoTurnPreview = !autoTurnPreview;
		autoTurnTimer = 0;
		if (autoTurnPreview)
		{
			autoTurnIsBF = false;
			setCameraPreviewMode(1, false);
		}
		syncStudioUI();
	}

	public function nudgeEditorZoom(delta:Float)
	{
		FlxG.camera.zoom = FlxMath.bound(FlxG.camera.zoom + delta, minZoom, maxZoom);
	}

	public function openStageBrowser()
	{
		destroySubStates = false;
		openSubState(new StagePickerSubState(camHUD, targetModFolder, function(entry:StageCatalogEntry) {
			loadStageCatalogEntry(entry);
		}, function() {
			importExternalStageJson();
		}));
	}

	public function importExternalStageJson()
	{
		_pendingAttachMode = 'importStageJson';
		#if android
		_waitingAndroidPicker = true;
		StageAssetPicker.startPicker('json', 'Import Stage JSON', null, null, function(err) {
			_waitingAndroidPicker = false;
			_pendingAttachMode = null;
			showOutput(err, true);
		});
		#else
		StageAssetPicker.startPicker('json', 'Import Stage .JSON File',
			function(p) handlePickedStageAssetPath(p),
			function() { _pendingAttachMode = null; },
			function(err) { _pendingAttachMode = null; showOutput(err, true); }
		);
		#end
	}

	public function loadStageCatalogEntry(entry:StageCatalogEntry)
	{
		if (entry == null) return;
		isBaseTemplateStage = entry.isBase;
		loadedSourceMod = entry.sourceMod != null ? entry.sourceMod : '';

		var prevBypass:Bool = Paths.bypassMods;
		var extraNote = '';
		if (entry.isBase)
		{
			Paths.bypassMods = true;
			stageJson = StageData.getStageFile(entry.name);
			StageBaseTemplates.populateIfEmpty(entry.name, stageJson);
			StageModImporter.normalizeStageJson(stageJson);
		}
		else
		{
			Paths.bypassMods = false;
			#if MODS_ALLOWED
			Mods.currentModDirectory = loadedSourceMod;
			// keep default safe export target (MyExport) unless user explicitly picked a target mod
			if (!userPickedTargetMod && (targetModFolder == null || targetModFolder.length == 0))
				targetModFolder = StageAssetPicker.DEFAULT_EXPORT_MOD;
			#end
			syncMetaSpriteModResolvers();
			var rawParsed:Dynamic = null;
			if (entry.diskPath != null && FileSystem.exists(entry.diskPath))
			{
				try rawParsed = tjson.TJSON.parse(File.getContent(entry.diskPath))
				catch (_:Dynamic) rawParsed = StageData.getStageFile(entry.name);
			}
			else
				rawParsed = StageData.getStageFile(entry.name);

			var imp = StageModImporter.prepareStageForEditor(rawParsed, entry.name, loadedSourceMod, entry.diskPath);
			stageJson = imp.stageJson;
			extraNote = imp.sourceNote;
		}

		lastLoadedStage = entry.name;
		loadJsonAssetDirectory();
		updateSpriteList();
		updateStageDataUI();
		reloadCharacters();
		Paths.bypassMods = prevBypass;

		pushUndoSnapshot();
		syncStudioUI();
		var srcTag:String = entry.isBase ? 'Base Game' : (loadedSourceMod.length > 0 ? loadedSourceMod : 'mods/');
		var suffix:String = (extraNote != null && extraNote.length > 0) ? ' • $extraNote' : '';
		showOutput('Loaded "${entry.name}" ($srcTag)$suffix');
	}

	public function cycleTargetMod()
	{
		#if MODS_ALLOWED
		var modsList:Array<String> = [StageAssetPicker.DEFAULT_EXPORT_MOD];
		for (m in Mods.getModDirectories())
			if (!CNECompact.isCodenameOnlyMod(m) && !modsList.contains(m))
				modsList.push(m);
		var cur:Int = modsList.indexOf(targetModFolder);
		targetModFolder = modsList[(cur + 1) % modsList.length];
		userPickedTargetMod = true;
		syncMetaSpriteModResolvers();
		syncStudioUI();
		showOutput('Export Mod -> mods/$targetModFolder/');
		#end
	}

	public function createQuickModFolder()
	{
		#if MODS_ALLOWED
		var idx = 1;
		var cand = 'MyStageMod';
		while (FileSystem.exists(Paths.mods(cand)))
		{
			idx++;
			cand = 'MyStageMod_$idx';
		}
		StageAssetPicker.ensureModStructure(cand, true);
		StageAssetPicker.ensureModEnabledInList(cand);
		targetModFolder = cand;
		userPickedTargetMod = true;
		syncMetaSpriteModResolvers();
		syncStudioUI();
		showOutput('Created mod folder: mods/$cand/ (auto-ready for Export!)');
		#end
	}

	public function cycleAvailableStage(delta:Int)
	{
		openStageBrowser();
	}

	public function resetTemplateStage()
	{
		isBaseTemplateStage = false;
		loadedSourceMod = targetModFolder;
		stageJson = StageData.dummy();
		stageJson.directory = '';
		lastLoadedStage = 'custom_stage';
		syncMetaSpriteModResolvers();
		updateSpriteList();
		updateStageDataUI();
		reloadCharacters();
		pushUndoSnapshot();
		syncStudioUI();
		showOutput('Created new blank Stage (directory auto-cleaned!)');
	}

	public function triggerSaveStage()
	{
		saveObjectsToJson();
		var saveName:String = StageAssetPicker.sanitizeName(lastLoadedStage, 'custom_stage');
		if (isBaseTemplateStage) saveName += '_custom';

		var liveSprites:Map<String, FlxSprite> = new Map();
		for (meta in stageSprites)
		{
			if (meta == null || meta.sprite == null || StageData.reservedNames.contains(meta.type) || meta.type == 'square')
				continue;
			if (meta.image != null && meta.image.trim().length > 0)
			{
				var cleanKey = meta.image.trim().replace('\\', '/');
				if (cleanKey.toLowerCase().endsWith('.png')) cleanKey = cleanKey.substr(0, cleanKey.length - 4);
				liveSprites.set(cleanKey, meta.sprite);
			}
			if (meta.name != null && meta.name.length > 0)
				liveSprites.set('__name__:' + meta.name, meta.sprite);
		}

		var exportMod:String = (targetModFolder != null && targetModFolder.trim().length > 0)
			? targetModFolder.trim()
			: StageAssetPicker.DEFAULT_EXPORT_MOD;
		var report = StageAssetPicker.exportCompleteStageMod(stageJson, saveName, loadedSourceMod, exportMod, liveSprites);

		if (report.ok)
		{
			unsavedProgress = false;
			lastLoadedStage = report.stageName;
			isBaseTemplateStage = false;
			loadedSourceMod = report.modFolder;
			targetModFolder = report.modFolder;
			if (report.exportedKeyMap != null)
			{
				for (meta in stageSprites)
				{
					if (meta == null || StageData.reservedNames.contains(meta.type) || meta.type == 'square' || meta.image == null)
						continue;
					var cleanK = meta.image.trim().replace('\\', '/');
					if (cleanK.toLowerCase().endsWith('.png')) cleanK = cleanK.substr(0, cleanK.length - 4);
					if (report.exportedKeyMap.exists(cleanK))
						meta.setImageKeyQuiet(report.exportedKeyMap.get(cleanK));
				}
			}
			if (report.missingImages.length == 0)
				stageJson.directory = '';
			syncMetaSpriteModResolvers();
			saveObjectsToJson();
			reloadStageDropDown();
			updateSelectedUI();
			syncStudioUI();
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
		}
		else
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
		}

		destroySubStates = false;
		openSubState(new StageExportResultSubState(camHUD, report, function() {
			triggerSaveStageAs();
		}));
	}

	public function triggerSaveStageAs()
	{
		saveObjectsToJson();
		var saveName:String = StageAssetPicker.sanitizeName(lastLoadedStage, 'custom_stage');
		if (isBaseTemplateStage) saveName += '_custom';
		var jsonStr = haxe.Json.stringify(stageJson, '\t');

		#if android
		_waitingAndroidSave = true;
		_pendingSaveKind = 'json';
		StageAssetPicker.startSaveDialog('$saveName.json', 'application/json', jsonStr, null, null, function(err) {
			_waitingAndroidSave = false;
			showOutput(err, true);
		});
		#else
		StageAssetPicker.startSaveDialog('$saveName.json', 'application/json', jsonStr,
			function(savedPath:String) {
				unsavedProgress = false;
				showOutput('Exported ${haxe.io.Path.withoutDirectory(savedPath)}!');
			},
			function() {},
			function(err:String) {
				showOutput(err, true);
			}
		);
		#end
	}

	public function exportStageLua()
	{
		saveObjectsToJson();
		var buf = new StringBuf();
		buf.add('-- Generated by Uli Engine Stage Creator\n');
		buf.add('function onCreate()\n');
		for (meta in stageSprites)
		{
			if (meta == null || StageData.reservedNames.contains(meta.type)) continue;
			var tag:String = meta.name;
			if (meta.type == 'square')
			{
				buf.add('\tmakeLuaSprite(\'$tag\', \'\', ${meta.x}, ${meta.y})\n');
				buf.add('\tmakeGraphic(\'$tag\', ${Std.int(meta.scale[0])}, ${Std.int(meta.scale[1])}, \'${meta.color}\')\n');
			}
			else if (meta.type == 'animatedSprite')
			{
				buf.add('\tmakeAnimatedLuaSprite(\'$tag\', \'${meta.image}\', ${meta.x}, ${meta.y})\n');
				if (meta.animations != null)
				{
					for (a in meta.animations)
						buf.add('\taddAnimationByPrefix(\'$tag\', \'${a.anim}\', \'${a.name}\', ${a.fps}, ${a.loop})\n');
					if (meta.firstAnimation != null)
						buf.add('\tplayAnim(\'$tag\', \'${meta.firstAnimation}\', true)\n');
				}
				buf.add('\tscaleObject(\'$tag\', ${meta.scale[0]}, ${meta.scale[1]})\n');
			}
			else
			{
				buf.add('\tmakeLuaSprite(\'$tag\', \'${meta.image}\', ${meta.x}, ${meta.y})\n');
				buf.add('\tscaleObject(\'$tag\', ${meta.scale[0]}, ${meta.scale[1]})\n');
			}
			buf.add('\tsetScrollFactor(\'$tag\', ${meta.scroll[0]}, ${meta.scroll[1]})\n');
			if (meta.angle != 0) buf.add('\tsetProperty(\'$tag.angle\', ${meta.angle})\n');
			if (meta.alpha != 1) buf.add('\tsetProperty(\'$tag.alpha\', ${meta.alpha})\n');
			if (meta.flipX) buf.add('\tsetProperty(\'$tag.flipX\', true)\n');
			if (meta.flipY) buf.add('\tsetProperty(\'$tag.flipY\', true)\n');
			if (meta.blend != null && meta.blend != 'normal') buf.add('\tsetBlendMode(\'$tag\', \'${meta.blend}\')\n');
			buf.add('\taddLuaSprite(\'$tag\', false)\n\n');
		}
		buf.add('end\n');

		var saveName:String = StageAssetPicker.sanitizeName(lastLoadedStage, 'custom_stage');
		var luaStr:String = buf.toString();

		#if android
		_waitingAndroidSave = true;
		_pendingSaveKind = 'lua';
		StageAssetPicker.startSaveDialog('$saveName.lua', 'text/plain', luaStr, null, null, function(err) {
			_waitingAndroidSave = false;
			showOutput(err, true);
		});
		#else
		StageAssetPicker.startSaveDialog('$saveName.lua', 'text/plain', luaStr,
			function(savedPath:String) {
				showOutput('Exported ${haxe.io.Path.withoutDirectory(savedPath)}!');
			},
			function() {},
			function(err:String) {
				showOutput(err, true);
			}
		);
		#end
	}

	public inline function hasSongPreview():Bool
	{
		return songContext != null && songContext.song != null;
	}

	function initSongPreview()
	{
		if (!hasSongPreview()) return;
		var song:SwagSong = songContext.song;
		Conductor.mapBPMChanges(song);
		Conductor.bpm = song.bpm;

		// Precompute exact section start/end timestamps & camera targets
		songPreviewSections = [];
		songPreviewNotes = [];
		var curMs:Float = 0;
		var curBpm:Float = song.bpm;
		if (song.notes != null)
		{
			for (sec in song.notes)
			{
				if (sec == null) continue;
				if (sec.changeBPM && sec.bpm > 0) curBpm = sec.bpm;
				var secBeats:Float = (!Math.isNaN(sec.sectionBeats) && sec.sectionBeats > 0) ? sec.sectionBeats : 4.0;
				var secDurMs:Float = secBeats * (60000.0 / Math.max(1.0, curBpm));
				songPreviewSections.push({
					startMs: curMs,
					endMs: curMs + secDurMs,
					mustHit: sec.mustHitSection == true,
					gfSection: sec.gfSection == true
				});
				if (sec.sectionNotes != null)
				{
					var totalCols:Int = backend.ManiaUtil.getKeyCount(song);
					if (totalCols <= 0) totalCols = 4;
					for (n in sec.sectionNotes)
					{
						if (n == null || n.length < 2) continue;
						var t:Float = n[0];
						var nd = Std.int(n[1]);
						// Psych Engine 1.0+ normalized chart format: 0..totalCols-1 = BF, totalCols.. = Dad
						var gottaHit = (nd < totalCols);
						var noteType:String = (n.length > 3 && n[3] != null) ? Std.string(n[3]) : '';
						var targetChar:Int = (noteType == 'GF Sing' || (sec.gfSection == true && gottaHit == (sec.mustHitSection == true))) ? 2 : (gottaHit ? 1 : 0);
						var dirIdx:Int = (nd % totalCols) % 4;
						songPreviewNotes.push({time: t, dir: dirIdx, target: targetChar});
					}
				}
				curMs += secDurMs;
			}
		}
		songPreviewNotes.sort(function(a, b) return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		// load inst + vocals
		try
		{
			var diffStr:String = backend.Difficulty.getString(PlayState.storyDifficulty, false);
			var instSound = Paths.instForDifficulty(song.song, diffStr);
			if (instSound == null) instSound = Paths.inst(song.song);
			if (instSound != null)
			{
				previewInst = new FlxSound().loadEmbedded(instSound, true);
				FlxG.sound.list.add(previewInst);
			}
			if (song.needsVoices)
			{
				var bfSuffix:String = (boyfriend != null && boyfriend.vocalsFile != null) ? boyfriend.vocalsFile : '';
				var dadSuffix:String = (dad != null && dad.vocalsFile != null) ? dad.vocalsFile : '';
				var vP = Paths.voicesForDifficulty(song.song, bfSuffix.length > 0 ? bfSuffix : 'Player', diffStr);
				var vO = Paths.voicesForDifficulty(song.song, dadSuffix.length > 0 ? dadSuffix : 'Opponent', diffStr);
				if (vP != null)
				{
					previewVocals = new FlxSound().loadEmbedded(vP, true);
					FlxG.sound.list.add(previewVocals);
				}
				if (vO != null)
				{
					previewOppVocals = new FlxSound().loadEmbedded(vO, true);
					FlxG.sound.list.add(previewOppVocals);
				}
				if (previewVocals == null && previewOppVocals == null)
				{
					var vLegacy = Paths.voicesForDifficulty(song.song, null, diffStr);
					if (vLegacy == null) vLegacy = Paths.voices(song.song);
					if (vLegacy != null)
					{
						previewVocals = new FlxSound().loadEmbedded(vLegacy, true);
						FlxG.sound.list.add(previewVocals);
					}
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[StageEditor] Song preview audio load skipped: $e');
		}

		var pw = 440;
		var ph = 30;
		var px = (FlxG.width - pw) * 0.5;
		var py:Float = useMiuixStudio ? 72 : (#if mobile 64 #else 36 #end);
		songPreviewPillBg = new FlxSprite(px, py).makeGraphic(pw, ph, 0xDC242424);
		songPreviewPillBg.scrollFactor.set();
		songPreviewPillBg.cameras = [camHUD];
		songPreviewPillBg.visible = false;
		add(songPreviewPillBg);

		songPreviewPillTxt = new FlxText(px + 8, py + 6, pw - 16, '', 14);
		songPreviewPillTxt.setFormat(Paths.font('vcr.ttf'), 14, 0xFFFFFFFF, CENTER);
		songPreviewPillTxt.scrollFactor.set();
		songPreviewPillTxt.cameras = [camHUD];
		songPreviewPillTxt.visible = false;
		add(songPreviewPillTxt);
	}

	public function toggleSongPreview()
	{
		if (!hasSongPreview()) return;
		if (previewInst == null)
		{
			showOutput('Song Inst audio not found for preview', true);
			return;
		}
		songPreviewPlaying = !songPreviewPlaying;
		if (songPreviewPlaying)
		{
			autoTurnPreview = false;
			if (FlxG.sound.music != null && FlxG.sound.music.playing)
				FlxG.sound.music.pause();
			if (previewInst.time <= 0)
			{
				previewInst.play(true, 0);
				if (previewVocals != null) previewVocals.play(true, 0);
				if (previewOppVocals != null) previewOppVocals.play(true, 0);
				songPreviewNoteCursor = 0;
				songPreviewLastBeat = -1;
				songPreviewLastSec = -1;
			}
			else
			{
				previewInst.resume();
				if (previewVocals != null) { previewVocals.time = previewInst.time; previewVocals.resume(); }
				if (previewOppVocals != null) { previewOppVocals.time = previewInst.time; previewOppVocals.resume(); }
			}
			FlxG.camera.target = camFollow;
			FlxG.camera.zoom = stageJson.defaultZoom;
			if (songPreviewPillBg != null) songPreviewPillBg.visible = true;
			if (songPreviewPillTxt != null) songPreviewPillTxt.visible = true;
			showOutput('Playing Song & Camera Preview (SPACE pause, <-/-> seek)');
		}
		else
		{
			if (previewInst != null) previewInst.pause();
			if (previewVocals != null) previewVocals.pause();
			if (previewOppVocals != null) previewOppVocals.pause();
			FlxG.camera.followLerp = 0;
			if (songPreviewPillBg != null) songPreviewPillBg.visible = false;
			if (songPreviewPillTxt != null) songPreviewPillTxt.visible = false;
			showOutput('Paused Song Preview');
		}
		if (psychSongBtn != null)
			psychSongBtn.label = songPreviewPlaying ? 'Stop Song' : 'Play Song';
		if (miuixHUD != null)
			miuixHUD.refreshAutoTurnStyle();
	}

	public function seekSongPreview(deltaMs:Float)
	{
		if (!hasSongPreview() || previewInst == null) return;
		var len:Float = previewInst.length > 0 ? previewInst.length : 180000;
		var target = FlxMath.bound(previewInst.time + deltaMs, 0, Math.max(0, len - 250));
		previewInst.time = target;
		if (previewVocals != null) previewVocals.time = target;
		if (previewOppVocals != null) previewOppVocals.time = target;
		songPreviewNoteCursor = 0;
		while (songPreviewNoteCursor < songPreviewNotes.length && songPreviewNotes[songPreviewNoteCursor].time < target)
			songPreviewNoteCursor++;
		songPreviewLastBeat = -1;
		songPreviewLastSec = -1;
	}

	public function restartSongPreview()
	{
		if (!hasSongPreview() || previewInst == null) return;
		seekSongPreview(-previewInst.time);
	}

	function updateSongPreview(elapsed:Float)
	{
		if (previewInst == null) { songPreviewPlaying = false; return; }
		var posMs:Float = previewInst.time;
		Conductor.songPosition = posMs;

		// Keep vocals locked to Inst
		if (previewVocals != null && previewVocals.playing && Math.abs(previewVocals.time - posMs) > 45)
			previewVocals.time = posMs;
		if (previewOppVocals != null && previewOppVocals.playing && Math.abs(previewOppVocals.time - posMs) > 45)
			previewOppVocals.time = posMs;

		// Active section -> exact PlayState camera target & smooth lerp
		var secIdx = 0;
		for (i in 0...songPreviewSections.length)
		{
			if (posMs >= songPreviewSections[i].startMs && posMs < songPreviewSections[i].endMs)
			{
				secIdx = i;
				break;
			}
			if (posMs >= songPreviewSections[i].endMs) secIdx = i;
		}
		if (secIdx >= 0 && secIdx < songPreviewSections.length)
		{
			var sec = songPreviewSections[secIdx];
			songPreviewTargetName = (sec.gfSection && gf != null && gf.visible)
				? 'gf'
				: (sec.mustHit ? 'boyfriend' : 'dad');
		}

		var pt = focusOnTarget(songPreviewTargetName);
		camFollow.setPosition(pt.x, pt.y);
		FlxG.camera.target = camFollow;
		var camSpd:Float = (stageJson.camera_speed != null && stageJson.camera_speed > 0) ? stageJson.camera_speed : 1.0;
		FlxG.camera.followLerp = FlxMath.bound(elapsed * 2.4 * camSpd, 0, 1);

		// Play sing animations as chart notes pass songPosition
		var singAnims:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
		if (songPreviewNoteCursor > 0 && songPreviewNoteCursor <= songPreviewNotes.length && posMs + 500 < songPreviewNotes[songPreviewNoteCursor - 1].time)
			songPreviewNoteCursor = 0; // Loop wrap
		while (songPreviewNoteCursor < songPreviewNotes.length && songPreviewNotes[songPreviewNoteCursor].time <= posMs)
		{
			var n = songPreviewNotes[songPreviewNoteCursor++];
			if (posMs - n.time <= 140)
			{
				var ch:Character = (n.target == 2 && gf != null && gf.visible) ? gf : (n.target == 1 ? boyfriend : dad);
				if (ch != null)
				{
					ch.playAnim(singAnims[n.dir % 4], true);
					ch.holdTimer = 0;
				}
			}
		}

		// Beat hit -> dance characters & subtle camera zoom bump
		var curBeatNow = Math.floor(posMs / Math.max(1.0, Conductor.crochet));
		if (curBeatNow != songPreviewLastBeat)
		{
			songPreviewLastBeat = curBeatNow;
			for (ch in [boyfriend, dad, gf])
			{
				if (ch != null && ch.visible)
				{
					var animName:String = ch.getAnimationName();
					if (animName == null || !animName.startsWith('sing') || ch.holdTimer > Conductor.stepCrochet * 0.0011 * ch.singDuration)
						ch.dance();
				}
			}
			if (curBeatNow % 4 == 0)
				FlxG.camera.zoom += 0.015;
		}
		FlxG.camera.zoom = FlxMath.lerp(stageJson.defaultZoom, FlxG.camera.zoom, Math.exp(-elapsed * 3.125));

		// Update live status pill
		if (songPreviewPillTxt != null)
		{
			var curSec = Std.int(Math.max(0, posMs / 1000));
			var totSec = Std.int(Math.max(0, previewInst.length / 1000));
			var cMin = Std.int(curSec / 60);
			var cRem:String = Std.string(curSec % 60).lpad('0', 2);
			var tMin = Std.int(totSec / 60);
			var tRem:String = Std.string(totSec % 60).lpad('0', 2);
			var camLbl:String = songPreviewTargetName == 'boyfriend' ? 'BF' : (songPreviewTargetName == 'gf' ? 'GF' : 'Dad');
			songPreviewPillTxt.text = 'PLAY  $cMin:$cRem / $tMin:$tRem  |  Sec $secIdx  |  Cam: $camLbl';
		}
	}

	function stopAndDestroySongPreview()
	{
		songPreviewPlaying = false;
		for (snd in [previewInst, previewVocals, previewOppVocals])
		{
			if (snd != null)
			{
				try { snd.stop(); snd.destroy(); } catch (_:Dynamic) {}
			}
		}
		previewInst = null;
		previewVocals = null;
		previewOppVocals = null;
	}

	function exitEditorNow()
	{
		stopAndDestroySongPreview();
		if (songContext != null && songContext.fromPlayState)
		{
			FlxG.mouse.visible = false;
			states.PlayState.chartingMode = true;
			MusicBeatState.switchState(new states.PlayState());
		}
		else
		{
			MusicBeatState.switchState(new states.editors.MasterEditorMenu());
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
		}
	}

	public function requestExitEditor()
	{
		if (!unsavedProgress)
		{
			exitEditorNow();
		}
		else
		{
			openSubState(new Prompt('There\'s unsaved progress,\nare you sure you want to exit?', function() {
				exitEditorNow();
			}, null, 'Exit'));
		}
	}

	override function destroy()
	{
		stopAndDestroySongPreview();
		destroySubStates = true;
		if (gizmo != null) gizmo.destroy();
		if (camOverlay != null) camOverlay.destroy();
		animationEditor.destroy();
		super.destroy();
	}
}

class StageEditorMetaSprite
{
	public static var primaryModDir:String = '';
	public static var fallbackModDir:String = '';
	public static var allowBaseFallback:Bool = false;

	public var sprite:FlxSprite;
	public var visible(get, set):Bool;
	function get_visible() return sprite.visible;
	function set_visible(v:Bool) return (sprite.visible = v);

	// basic variables for all types
	public var type:String;

	// variables for all types that aren't Character
	public var name:String;
	public var filters:LoadFilters = (LOW_QUALITY)|(HIGH_QUALITY);
	public var x(get, set):Float;
	public var y(get, set):Float;
	public var alpha(get, set):Float;
	public var angle(get, set):Float;
	function get_x() return sprite.x;
	function set_x(v:Float) return (sprite.x = v);
	function get_y() return sprite.y;
	function set_y(v:Float) return (sprite.y = v);
	function get_alpha() return sprite.alpha;
	function set_alpha(v:Float) return (sprite.alpha = v);
	function get_angle() return sprite.angle;
	function set_angle(v:Float) return (sprite.angle = v);

	public var color(default, set):String = 'FFFFFF';
	function set_color(v:String)
	{
		sprite.color = CoolUtil.colorFromString(v);
		return (color = v);
	}
	public var blend(default, set):String = 'normal';
	function set_blend(v:String)
	{
		var clean:String = (v != null && v.trim().length > 0) ? v.trim().toLowerCase() : 'normal';
		sprite.blend = LuaUtils.blendModeFromString(clean);
		return (blend = clean);
	}
	public var image(default, set):String = 'unknown';
	function set_image(v:String)
	{
		if (v == null || v.trim().length == 0)
			return (image = v);

		#if MODS_ALLOWED
		var prevMod:String = Mods.currentModDirectory;
		#end
		var prevBypass:Bool = Paths.bypassMods;

		function tryLoadCurrent():Bool
		{
			try
			{
				switch(type)
				{
					case 'sprite':
						var g = Paths.image(v);
						if (g != null)
						{
							sprite.loadGraphic(g);
							return true;
						}
					case 'animatedSprite':
						var fr = Paths.getAtlas(v);
						if (fr != null && fr.frames != null && fr.frames.length > 0)
						{
							sprite.frames = fr;
							return true;
						}
				}
			}
			catch (_:Dynamic) {}
			return false;
		}

		var loaded = false;
		#if MODS_ALLOWED
		var modAttempts:Array<String> = [];
		if (primaryModDir != null && primaryModDir.length > 0) modAttempts.push(primaryModDir);
		if (fallbackModDir != null && fallbackModDir.length > 0 && !modAttempts.contains(fallbackModDir)) modAttempts.push(fallbackModDir);
		if (prevMod != null && prevMod.length > 0 && !modAttempts.contains(prevMod)) modAttempts.push(prevMod);
		modAttempts.push('');

		for (m in modAttempts)
		{
			Paths.bypassMods = false;
			Mods.currentModDirectory = m;
			if (tryLoadCurrent())
			{
				loaded = true;
				break;
			}
		}
		#else
		loaded = tryLoadCurrent();
		#end

		if (!loaded && allowBaseFallback)
		{
			Paths.bypassMods = true;
			loaded = tryLoadCurrent();
		}

		#if MODS_ALLOWED
		Mods.currentModDirectory = prevMod;
		#end
		Paths.bypassMods = prevBypass;

		sprite.updateHitbox();
		return (image = v);
	}

	public function setImageKeyQuiet(v:String)
	{
		image = v;
	}

	public var scroll:Array<Float> = [1, 1];
	public function setScrollFactor(scrX:Null<Float> = null, scrY:Null<Float> = null)
	{
		scroll[0] = (scrX != null ? scrX : scroll[0]);
		scroll[1] = (scrY != null ? scrY : scroll[1]);
		sprite.scrollFactor.set(scroll[0], scroll[1]);
	}

	public var scale:Array<Float> = [1, 1];
	public var antialiasing(default, set):Bool = true;
	function set_antialiasing(v:Bool)
	{
		sprite.antialiasing = (v && ClientPrefs.data.antialiasing);
		return (antialiasing = v);
	}

	public function setScale(wid:Null<Float> = null, hei:Null<Float> = null)
	{
		scale[0] = (wid != null ? wid : scale[0]);
		scale[1] = (hei != null ? hei : scale[1]);
		sprite.scale.set(scale[0], scale[1]);
		sprite.updateHitbox();
	}
	
	public var flipX(get, set):Bool;
	public var flipY(get, set):Bool;
	function get_flipX() return sprite.flipX;
	function set_flipX(v:Bool) return (sprite.flipX = (v && type != 'square'));
	function get_flipY() return sprite.flipY;
	function set_flipY(v:Bool) return (sprite.flipY = (v && type != 'square'));

	// "animatedSprite" only variables
	public var firstAnimation:String;
	public var animations:Array<AnimArray>;

	public function new(data:Dynamic, spr:FlxSprite)
	{
		this.sprite = spr;
		if(data == null) return;

		this.type = data.type;
		switch(this.type)
		{
			case 'sprite', 'square', 'animatedSprite':
				for (v in ['name', 'image', 'scale', 'scroll', 'color', 'blend', 'filters', 'antialiasing'])
				{
					var dat:Dynamic = Reflect.field(data, v);
					if(dat != null) Reflect.setField(this, v, dat);
				}

				if(this.type == 'animatedSprite')
				{
					this.animations = data.animations;
					this.firstAnimation = data.firstAnimation;
				}
		}
	}

	public function formatToJson()
	{
		var obj:Dynamic = {type: type};
		switch(type)
		{
			case 'square', 'sprite', 'animatedSprite':
				obj.name = name;
				obj.x = x;
				obj.y = y;
				obj.scale = scale;
				obj.scroll = scroll;
				obj.alpha = alpha;
				obj.angle = angle;
				obj.color = color;
				if (blend != null && blend != 'normal') obj.blend = blend;
				obj.filters = filters;

				if(type != 'square')
				{
					obj.flipX = flipX;
					obj.flipY = flipY;
					obj.image = image;
					obj.antialiasing = antialiasing;
					if(type == 'animatedSprite')
					{
						obj.animations = animations;
						obj.firstAnimation = firstAnimation;
					}
				}
		}
		return obj;
	}

	public function update(curFilters:LoadFilters, elapsed:Float)
	{
		if((curFilters & filters) != 0 || StageData.reservedNames.contains(type))
			sprite.update(elapsed);
	}

	public function draw(curFilters:LoadFilters)
	{
		if((curFilters & filters) != 0 || StageData.reservedNames.contains(type))
			sprite.draw();
	}
}

class StageEditorAnimationSubstate extends MusicBeatSubstate {
	var bg:FlxSprite;
	var originalZoom:Float;
	var originalCamPoint:FlxPoint;
	var originalPosition:FlxPoint;
	var originalCamTarget:FlxObject;
	var originalAlpha:Float = 1;
	public var target:StageEditorMetaSprite;
	
	var curAnim:Int = 0;
	var animsTxtGroup:FlxTypedGroup<FlxText>;

	var UI_animationbox:PsychUIBox;
	var camHUD:FlxCamera = cast(FlxG.state, StageEditorState).camHUD;
	public function new()
	{
		super();

		var grid = new FlxBackdrop(FlxGridOverlay.createGrid(50, 50, 100, 100, true, 0xFFAAAAAA, 0xFF666666));
		add(grid);
		
		animsTxtGroup = new FlxTypedGroup<FlxText>();
		animsTxtGroup.cameras = [camHUD];
		add(animsTxtGroup);
		
		UI_animationbox = new PsychUIBox(FlxG.width - 320, 20, 300, 250, ['Animations']);
		UI_animationbox.cameras = [camHUD];
		UI_animationbox.scrollFactor.set();
		add(UI_animationbox);
		addAnimationsUI();

		#if mobile
		initMobileSubControls();
		#end

		openCallback = function()
		{
			curAnim = 0;
			originalZoom = FlxG.camera.zoom;
			originalCamPoint = FlxPoint.weak(FlxG.camera.scroll.x, FlxG.camera.scroll.y);
			originalPosition = FlxPoint.weak(target.x, target.y);
			originalCamTarget = FlxG.camera.target;
			originalAlpha = target.alpha;
			FlxG.camera.zoom = 0.5;
			FlxG.camera.scroll.set(0, 0);

			target.alpha = 1;
			target.sprite.screenCenter();
			add(target.sprite);
			reloadAnimList();
			trace('Opened substate');
		};

		closeCallback = function()
		{
			FlxG.camera.zoom = originalZoom;
			FlxG.camera.scroll.set(originalCamPoint.x, originalCamPoint.y);
			FlxG.camera.target = originalCamTarget;

			target.x = originalPosition.x;
			target.y = originalPosition.y;
			target.alpha = originalAlpha;
			remove(target.sprite);

			if(target.animations.length > 0)
			{
				if(target.firstAnimation == null) target.firstAnimation = target.animations[0].anim;
				playAnim(target.firstAnimation);
			}
		};
	}

	var animationDropDown:PsychUIDropDownMenu;
	var animationInputText:PsychUIInputText;
	var animationNameInputText:PsychUIInputText;
	var animationIndicesInputText:PsychUIInputText;
	var animationFramerate:PsychUINumericStepper;
	var animationLoopCheckBox:PsychUICheckBox;
	var mainAnimTxt:FlxText;
	function addAnimationsUI()
	{
		var tab_group = UI_animationbox.getTab('Animations').menu;

		animationInputText = new PsychUIInputText(15, 85, 80, '', 8);
		animationNameInputText = new PsychUIInputText(animationInputText.x, animationInputText.y + 35, 150, '', 8);
		animationIndicesInputText = new PsychUIInputText(animationNameInputText.x, animationNameInputText.y + 40, 250, '', 8);
		animationFramerate = new PsychUINumericStepper(animationInputText.x + 170, animationInputText.y, 1, 24, 0, 240, 0);
		animationLoopCheckBox = new PsychUICheckBox(animationNameInputText.x + 170, animationNameInputText.y - 1, 'Should it Loop?', 100);

		animationDropDown = new PsychUIDropDownMenu(15, animationInputText.y - 55, [''], function(selectedAnimation:Int, pressed:String) {
			var anim:AnimArray = target.animations[selectedAnimation];
			if(anim == null) return;

			animationInputText.text = anim.anim;
			animationNameInputText.text = anim.name;
			animationLoopCheckBox.checked = anim.loop;
			animationFramerate.value = anim.fps;

			var indicesStr:String = anim.indices.toString();
			animationIndicesInputText.text = indicesStr.substr(1, indicesStr.length - 2);
		});

		mainAnimTxt = new FlxText(160, animationDropDown.y - 18, 0, 'Main Anim.: ');
		var initAnimButton = new PsychUIButton(160, animationDropDown.y, 'Main Animation', function() {
			var anim:AnimArray = target.animations[curAnim];
			if(anim == null) return;

			mainAnimTxt.text = 'Main Anim.: ${anim.anim}';
			target.firstAnimation = anim.anim;
		});
		tab_group.add(mainAnimTxt);
		tab_group.add(initAnimButton);

		var addUpdateButton = new PsychUIButton(40, animationIndicesInputText.y + 35, 'Add/Update', function() {
			if(animationInputText.text == '') return;

			var indices:Array<Int> = [];
			var indicesStr:Array<String> = animationIndicesInputText.text.trim().split(',');
			if(indicesStr.length > 1) {
				for (i in 0...indicesStr.length) {
					var index:Int = Std.parseInt(indicesStr[i]);
					if(indicesStr[i] != null && indicesStr[i] != '' && !Math.isNaN(index) && index > -1) {
						indices.push(index);
					}
				}
			}

			var lastAnim:String = (target.animations[curAnim] != null) ? target.animations[curAnim].anim : '';
			var lastOffsets:Array<Int> = null;
			for (anim in target.animations)
				if(animationInputText.text == anim.anim)
				{
					lastOffsets = anim.offsets;
					cast (target.sprite, ModchartSprite).animOffsets.remove(animationInputText.text);
					target.sprite.animation.remove(animationInputText.text);
					target.animations.remove(anim);
				}

			var addedAnim:AnimArray = {
				anim: animationInputText.text,
				name: animationNameInputText.text,
				fps: Math.round(animationFramerate.value),
				loop: animationLoopCheckBox.checked,
				indices: indices,
				offsets: lastOffsets
			};

			if(addedAnim.indices != null && addedAnim.indices.length > 0)
				target.sprite.animation.addByIndices(addedAnim.anim, addedAnim.name, addedAnim.indices, '', addedAnim.fps, addedAnim.loop);
			else
				target.sprite.animation.addByPrefix(addedAnim.anim, addedAnim.name, addedAnim.fps, addedAnim.loop);

			target.animations.push(addedAnim);
			reloadAnimList();
			playAnim(addedAnim.anim, true);

			curAnim = target.animations.length - 1;
			updateTextColors();
			trace('Added/Updated animation: ' + animationInputText.text);
		});

		var removeButton = new PsychUIButton(160, animationIndicesInputText.y + 35, 'Remove', function()
		{
			for (anim in target.animations)
			{
				if(animationInputText.text == anim.anim)
				{
					var targetSprite:ModchartSprite = cast (target.sprite, ModchartSprite);
					var resetAnim = false;
					if(targetSprite.animation.curAnim != null && anim.anim == targetSprite.animation.curAnim.name) resetAnim = true;

					if(targetSprite.animOffsets.exists(anim.anim))
						targetSprite.animOffsets.remove(anim.anim);

					target.animations.remove(anim);
					targetSprite.animation.remove(anim.anim);

					if(resetAnim && target.animations.length > 0)
					{
						curAnim = FlxMath.wrap(curAnim, 0, target.animations.length-1);
						playAnim(target.animations[curAnim].anim, true);
						updateTextColors();
					}
					else if(target.animations.length < 1)
						target.sprite.animation.curAnim = null;

					trace('Removed animation: ' + animationInputText.text);
					reloadAnimList();
					break;
				}
			}
		});

		tab_group.add(new FlxText(animationDropDown.x, animationDropDown.y - 18, 0, 'Animations:'));
		tab_group.add(new FlxText(animationInputText.x, animationInputText.y - 18, 0, 'Animation name:'));
		tab_group.add(new FlxText(animationFramerate.x, animationFramerate.y - 18, 0, 'Framerate:'));
		tab_group.add(new FlxText(animationNameInputText.x, animationNameInputText.y - 18, 0, 'Animation Symbol Name/Tag:'));
		tab_group.add(new FlxText(animationIndicesInputText.x, animationIndicesInputText.y - 18, 0, 'ADVANCED - Animation Indices:'));

		tab_group.add(animationInputText);
		tab_group.add(animationNameInputText);
		tab_group.add(animationIndicesInputText);
		tab_group.add(animationFramerate);
		tab_group.add(animationLoopCheckBox);
		tab_group.add(addUpdateButton);
		tab_group.add(removeButton);
		tab_group.add(animationDropDown);
	}

	function reloadAnimList()
	{
		if(target.animations == null) target.animations = [];
		else if(target.animations.length > 0) playAnim(target.animations[0].anim, true);
		curAnim = 0;

		for (text in animsTxtGroup)
			text.kill();

		var spr:ModchartSprite = cast (target.sprite, ModchartSprite);
		if(target.animations.length > 0)
		{
			if(target.firstAnimation == null || !target.sprite.animation.exists(target.firstAnimation))
				target.firstAnimation = target.animations[0].anim;

			mainAnimTxt.text = 'Main Anim.: ${target.firstAnimation}';
		}
		else
		{
			target.firstAnimation = null;
			mainAnimTxt.text = '(No Main Animation)';
		}

		for (num => anim in target.animations)
		{
			var text:FlxText = animsTxtGroup.recycle(FlxText);
			text.x = 10;
			text.y = 32 + (20 * num);
			text.fieldWidth = 400;
			text.fieldHeight = 20;
			if(anim.offsets != null)
				text.text = '${anim.anim}: ${spr.animOffsets.get(anim.anim)}';
			else
				text.text = '${anim.anim}: No offsets';

			text.setFormat(null, 16, FlxColor.WHITE, LEFT, OUTLINE_FAST, FlxColor.BLACK);
			text.scrollFactor.set();
			text.borderSize = 1;
			animsTxtGroup.add(text);
		}
		updateTextColors();
		reloadAnimationDropDown();
	}
	
	function reloadAnimationDropDown() {
		var animList:Array<String> = [];
		for (anim in target.animations) animList.push(anim.anim);
		if(animList.length < 1) animList.push('NO ANIMATIONS'); //Prevents crash

		animationDropDown.list = animList;
	}

	inline function updateTextColors()
	{
		for (num => text in animsTxtGroup)
		{
			text.color = FlxColor.WHITE;
			if(num == curAnim) text.color = FlxColor.LIME;
		}
	}

	function playAnim(name:String, force:Bool = false)
	{
		var spr:ModchartSprite = cast (target.sprite, ModchartSprite);
		spr.playAnim(name, force);
		if(!spr.animOffsets.exists(name)) spr.updateHitbox();
	}
	
	#if mobile
	var mobileSubAnimDelta:Int = 0;
	var mobileSubReplay:Bool = false;
	var mobileSubReset:Bool = false;
	var mobileSubExit:Bool = false;
	var mobileSubModeCam:Bool = false;
	var mobileSubShift:Bool = false;
	var mobileSubZoomIn:PsychUIButton;
	var mobileSubZoomOut:PsychUIButton;
	var mobileSubModeBtn:PsychUIButton;
	var mobileSubShiftBtn:PsychUIButton;
	var mobileSubDirButtons:Array<PsychUIButton> = [];
	var mobileSubDirPrev:Array<Bool> = [false, false, false, false];

	function initMobileSubControls()
	{
		var topY:Float = 6;
		var curX:Float = 240;
		inline function addTopBtn(label:String, wid:Int, cb:Void->Void):PsychUIButton
		{
			var btn = new PsychUIButton(curX, topY, label, cb, wid, 24);
			btn.cameras = [camHUD];
			btn.scrollFactor.set();
			add(btn);
			curX += wid + 4;
			return btn;
		}
		addTopBtn('< Anim', 58, function() mobileSubAnimDelta = -1);
		addTopBtn('Anim >', 58, function() mobileSubAnimDelta = 1);
		addTopBtn('Replay', 54, function() mobileSubReplay = true);
		mobileSubZoomOut = addTopBtn('Z-', 34, function() {});
		addTopBtn('1x', 34, function() FlxG.camera.zoom = 0.5);
		mobileSubZoomIn = addTopBtn('Z+', 34, function() {});
		addTopBtn('Reset', 50, function() mobileSubReset = true);
		addTopBtn('Exit', 46, function() mobileSubExit = true);

		var botY:Float = FlxG.height - 40;
		var botX:Float = 340;
		mobileSubModeBtn = new PsychUIButton(botX, botY, 'Mode: OFFSET', function() {
			mobileSubModeCam = !mobileSubModeCam;
			mobileSubModeBtn.label = mobileSubModeCam ? 'Mode: CAM' : 'Mode: OFFSET';
		}, 100, 26);
		mobileSubModeBtn.cameras = [camHUD];
		mobileSubModeBtn.scrollFactor.set();
		add(mobileSubModeBtn);
		botX += 106;

		mobileSubShiftBtn = new PsychUIButton(botX, botY, 'x1', function() {
			mobileSubShift = !mobileSubShift;
			mobileSubShiftBtn.label = mobileSubShift ? 'x10' : 'x1';
		}, 40, 26);
		mobileSubShiftBtn.cameras = [camHUD];
		mobileSubShiftBtn.scrollFactor.set();
		add(mobileSubShiftBtn);
		botX += 48;

		for (lbl in ['<', '^', 'v', '>'])
		{
			var dBtn = new PsychUIButton(botX, botY, lbl, null, 38, 26);
			dBtn.cameras = [camHUD];
			dBtn.scrollFactor.set();
			add(dBtn);
			mobileSubDirButtons.push(dBtn);
			botX += 42;
		}
	}
	#end

	final minZoom = 0.25;
	final maxZoom = 2;
	var holdingArrowsTime:Float = 0;
	var holdingArrowsElapsed:Float = 0;
	var holdingFrameTime:Float = 0;
	var holdingFrameElapsed:Float = 0;
	override function update(elapsed:Float)
	{
		super.update(elapsed);
		
		if(PsychUIInputText.focusOn != null) return;

		// ANIMATION SCROLLING
		if(target.animations.length > 1)
		{
			var changedAnim = false;
			if(FlxG.keys.justPressed.W #if mobile || mobileSubAnimDelta < 0 #end) { curAnim--; changedAnim = true; }
			else if(FlxG.keys.justPressed.S #if mobile || mobileSubAnimDelta > 0 #end) { curAnim++; changedAnim = true; }
			else if(FlxG.keys.justPressed.SPACE #if mobile || mobileSubReplay #end) changedAnim = true;
			#if mobile
			mobileSubAnimDelta = 0;
			mobileSubReplay = false;
			#end

			if(changedAnim)
			{
				curAnim = FlxMath.wrap(curAnim, 0, target.animations.length-1);
				playAnim(target.animations[curAnim].anim, true);
				updateTextColors();
			}
		}
		#if mobile
		else
		{
			mobileSubAnimDelta = 0;
			if(mobileSubReplay && target.animations.length == 1)
				playAnim(target.animations[0].anim, true);
			mobileSubReplay = false;
		}
		#end

		var shiftMult:Float = 1;
		var ctrlMult:Float = 1;
		var shiftMultBig:Float = 1;
		if(FlxG.keys.pressed.SHIFT #if mobile || mobileSubShift #end)
		{
			shiftMult = 4;
			shiftMultBig = 10;
		}
		if(FlxG.keys.pressed.CONTROL) ctrlMult = 0.25;

		#if mobile
		inline function sBtnHeld(btn:PsychUIButton):Bool
			return btn != null && FlxG.mouse.pressed && FlxG.mouse.overlaps(btn.bg, camHUD);
		var sDirHeld:Array<Bool> = [false, false, false, false];
		var sDirJust:Array<Bool> = [false, false, false, false];
		for (i in 0...4)
		{
			var held = (i < mobileSubDirButtons.length && sBtnHeld(mobileSubDirButtons[i]));
			sDirHeld[i] = held;
			sDirJust[i] = held && !mobileSubDirPrev[i];
			mobileSubDirPrev[i] = held;
		}
		#end

		// OFFSET
		if(target.sprite.animation.curAnim != null)
		{
			var spr:ModchartSprite = cast (target.sprite, ModchartSprite);
			var anim:String = spr.animation.curAnim.name;
			var changedOffset = false;
			var moveKeysP = [
				FlxG.keys.justPressed.LEFT #if mobile || (!mobileSubModeCam && sDirJust[0]) #end,
				FlxG.keys.justPressed.RIGHT #if mobile || (!mobileSubModeCam && sDirJust[3]) #end,
				FlxG.keys.justPressed.UP #if mobile || (!mobileSubModeCam && sDirJust[1]) #end,
				FlxG.keys.justPressed.DOWN #if mobile || (!mobileSubModeCam && sDirJust[2]) #end
			];
			var moveKeys = [
				FlxG.keys.pressed.LEFT #if mobile || (!mobileSubModeCam && sDirHeld[0]) #end,
				FlxG.keys.pressed.RIGHT #if mobile || (!mobileSubModeCam && sDirHeld[3]) #end,
				FlxG.keys.pressed.UP #if mobile || (!mobileSubModeCam && sDirHeld[1]) #end,
				FlxG.keys.pressed.DOWN #if mobile || (!mobileSubModeCam && sDirHeld[2]) #end
			];
			if(moveKeysP.contains(true))
			{
				if(spr.animOffsets.get(anim) != null)
				{
					spr.offset.x += ((moveKeysP[0] ? 1 : 0) - (moveKeysP[1] ? 1 : 0)) * shiftMultBig;
					spr.offset.y += ((moveKeysP[2] ? 1 : 0) - (moveKeysP[3] ? 1 : 0)) * shiftMultBig;
				}
				else spr.offset.x = spr.offset.y = 0;
				changedOffset = true;
			}
	
			if(moveKeys.contains(true))
			{
				holdingArrowsTime += elapsed;
				if(holdingArrowsTime > 0.6)
				{
					holdingArrowsElapsed += elapsed;
					while(holdingArrowsElapsed > (1/60))
					{
						if(spr.animOffsets.get(anim) != null)
						{
							spr.offset.x += ((moveKeys[0] ? 1 : 0) - (moveKeys[1] ? 1 : 0)) * shiftMultBig;
							spr.offset.y += ((moveKeys[2] ? 1 : 0) - (moveKeys[3] ? 1 : 0)) * shiftMultBig;
						}
						else spr.offset.x = spr.offset.y = 0;
						holdingArrowsElapsed -= (1/60);
						changedOffset = true;
					}
				}
			}
			else holdingArrowsTime = 0;
	
			if(FlxG.mouse.pressedRight && (FlxG.mouse.deltaScreenX != 0 || FlxG.mouse.deltaScreenY != 0))
			{
				spr.offset.x -= FlxG.mouse.deltaScreenX;
				spr.offset.y -= FlxG.mouse.deltaScreenY;
				changedOffset = true;
			}

			if ((FlxG.keys.justPressed.R && FlxG.keys.pressed.CONTROL) #if mobile || mobileSubReset #end)
			{
				#if mobile mobileSubReset = false; #end
				target.animations[curAnim].offsets = null;
				spr.animOffsets.remove(anim);
				spr.updateHitbox();
				animsTxtGroup.members[curAnim].text = '${anim}: No offsets';
			}
			
			if(changedOffset)
			{
				var offX = Math.round(spr.offset.x);
				var offY = Math.round(spr.offset.y);

				spr.addOffset(anim, offX, offY);
				target.animations[curAnim].offsets = [offX, offY];
				animsTxtGroup.members[curAnim].text = '${anim}: ${spr.animOffsets.get(anim)}';
			}
		}
		else
		{
			holdingArrowsTime = 0;
			holdingArrowsElapsed = 0;
		}

		// CAMERA CONTROLS
		var camX:Float = 0;
		var camY:Float = 0;
		var camMove:Float = elapsed * 500 * shiftMult * ctrlMult;
		if (FlxG.keys.pressed.J #if mobile || (mobileSubModeCam && sDirHeld[0]) #end) camX -= camMove;
		if (FlxG.keys.pressed.K #if mobile || (mobileSubModeCam && sDirHeld[2]) #end) camY += camMove;
		if (FlxG.keys.pressed.L #if mobile || (mobileSubModeCam && sDirHeld[3]) #end) camX += camMove;
		if (FlxG.keys.pressed.I #if mobile || (mobileSubModeCam && sDirHeld[1]) #end) camY -= camMove;

		if(camX != 0 || camY != 0)
		{
			FlxG.camera.scroll.x += camX;
			FlxG.camera.scroll.y += camY;
		}

		var lastZoom = FlxG.camera.zoom;
		if(FlxG.keys.justPressed.R && !FlxG.keys.pressed.CONTROL)
			FlxG.camera.zoom = 0.5;
		else if ((FlxG.keys.pressed.E #if mobile || sBtnHeld(mobileSubZoomIn) #end) && FlxG.camera.zoom < maxZoom)
			FlxG.camera.zoom = Math.min(maxZoom, FlxG.camera.zoom + elapsed * FlxG.camera.zoom * shiftMult * ctrlMult);
		else if ((FlxG.keys.pressed.Q #if mobile || sBtnHeld(mobileSubZoomOut) #end) && FlxG.camera.zoom > minZoom)
			FlxG.camera.zoom = Math.max(minZoom, FlxG.camera.zoom - elapsed * FlxG.camera.zoom * shiftMult * ctrlMult);

		if(FlxG.keys.justPressed.ESCAPE || controls.BACK #if mobile || mobileSubExit #end)
		{
			#if mobile mobileSubExit = false; #end
			persistentDraw = true;
			close();
		}
	}
}
