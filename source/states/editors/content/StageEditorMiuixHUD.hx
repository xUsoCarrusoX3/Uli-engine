package states.editors.content;

import backend.StageData;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixSegmented;
import backend.ui.MiuixUI.MiuixStepper;
import backend.ui.MiuixUI.MiuixSwitch;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import states.editors.StageEditorState;
import states.editors.StageEditorState.StageEditorMetaSprite;

using StringTools;

class StageEditorMiuixHUD extends FlxSpriteGroup
{
	var editor:StageEditorState;
	var hudCam:FlxCamera;

	public var uiHidden:Bool = false;
	var leftCollapsed:Bool = false;
	var rightCollapsed:Bool = false;
	var inspectorTab:Int = 0; // 0 = transform, 1 = style, 2 = camera

	var topBarGroup:FlxSpriteGroup;
	var leftDrawerGroup:FlxSpriteGroup;
	var layerListGroup:FlxSpriteGroup;
	var rightDrawerGroup:FlxSpriteGroup;
	var tabTransformGroup:FlxSpriteGroup;
	var tabStyleGroup:FlxSpriteGroup;
	var tabCameraGroup:FlxSpriteGroup;
	var collapsedBtnsGroup:FlxSpriteGroup;

	// dynamic top-bar controls
	var stageTitleTxt:FlxText;
	var targetModBtn:MiuixButton;
	var camModeSeg:MiuixSegmented;
	var autoTurnBtn:MiuixButton;
	var songPreviewBtn:MiuixButton;
	var aspectTopBtn:MiuixButton;
	var layerScrollY:Float = 0;
	var layerMaxScroll:Float = 0;

	// transform tab controls
	var selNameTxt:FlxText;
	var posXStep:MiuixStepper;
	var posYStep:MiuixStepper;
	var scaleXStep:MiuixStepper;
	var scaleYStep:MiuixStepper;
	var lockAspectSw:MiuixSwitch;
	var angleStep:MiuixStepper;
	var flipXSw:MiuixSwitch;
	var flipYSw:MiuixSwitch;
	var scrollXStep:MiuixStepper;
	var scrollYStep:MiuixStepper;

	// style tab controls
	var alphaStep:MiuixStepper;
	var blendBtn:MiuixButton;
	var aaSw:MiuixSwitch;
	var animsBtn:MiuixButton;
	var colorInfoTxt:FlxText;

	// camera & stage tab controls
	var zoomStep:MiuixStepper;
	var camSpeedStep:MiuixStepper;
	var aspectSeg:MiuixSegmented;
	var showFramesSw:MiuixSwitch;
	var showAllFramesSw:MiuixSwitch;
	var dadCamX:MiuixStepper;
	var dadCamY:MiuixStepper;
	var bfCamX:MiuixStepper;
	var bfCamY:MiuixStepper;
	var hideGfSw:MiuixSwitch;
	var charDadBtn:MiuixButton;
	var charBfBtn:MiuixButton;
	var charGfBtn:MiuixButton;

	static final BLEND_LIST:Array<String> = ['normal', 'add', 'multiply', 'screen', 'overlay', 'hardlight'];
	static final COLOR_PRESETS:Array<{name:String, hex:String, col:Int}> = [
		{name: 'White', hex: 'FFFFFF', col: 0xFFFFFFFF},
		{name: 'Warm', hex: 'FFD2A1', col: 0xFFFFD2A1},
		{name: 'Cool', hex: 'A1C8FF', col: 0xFFA1C8FF},
		{name: 'Dark', hex: '6E6E80', col: 0xFF6E6E80},
		{name: 'Violet', hex: 'D6A4FF', col: 0xFFD6A4FF},
		{name: 'Red', hex: 'FF8585', col: 0xFFFF8585}
	];

	static inline var TOP_H:Int = 50;
	static inline var LEFT_W:Int = 224;
	static inline var RIGHT_W:Int = 262;

	public function new(editor:StageEditorState, hudCam:FlxCamera)
	{
		super(0, 0);
		this.editor = editor;
		this.hudCam = hudCam;
		scrollFactor.set();
		cameras = [hudCam];

		buildTopBar();
		buildLeftDrawer();
		buildRightDrawer();
		buildCollapsedToggles();
		switchInspectorTab(0);
	}

	function buildTopBar()
	{
		topBarGroup = new FlxSpriteGroup();
		topBarGroup.scrollFactor.set();
		topBarGroup.cameras = [hudCam];
		add(topBarGroup);

		var w:Int = FlxG.width;
		topBarGroup.add(MiuixUI.makeRoundedSprite(8, 6, w - 16, TOP_H, MiuixUI.COL_PANEL, 16, MiuixUI.COL_DIVIDER, 1, hudCam));

		var cx:Float = 14;
		topBarGroup.add(new MiuixButton(cx, 13, 54, 36, '< Exit', function() editor.requestExitEditor(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_ERROR, MiuixUI.COL_ON_SURFACE, 10, 11, hudCam));
		cx += 58;

		stageTitleTxt = MiuixUI.makeText(cx, 11, 116, 'Stage: stage', 12, MiuixUI.COL_ON_SURFACE, true, LEFT, hudCam);
		topBarGroup.add(stageTitleTxt);
		topBarGroup.add(new MiuixButton(cx, 31, 60, 20, 'Stages...', function() editor.openStageBrowser(), MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 7, 10, hudCam));
		topBarGroup.add(new MiuixButton(cx + 64, 31, 46, 20, 'New', function() editor.resetTemplateStage(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_ERROR, MiuixUI.COL_SUMMARY, 7, 10, hudCam));
		cx += 116;

		// target mod selector (eliminates manual asset path editing)
		targetModBtn = new MiuixButton(cx, 13, 122, 36, 'Mod: mods/', function() editor.cycleTargetMod(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 10, 11, hudCam);
		topBarGroup.add(targetModBtn);
		cx += 126;

		// undo / redo
		topBarGroup.add(new MiuixButton(cx, 13, 40, 36, 'Undo', function() editor.performUndo(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 10, hudCam));
		cx += 43;
		topBarGroup.add(new MiuixButton(cx, 13, 40, 36, 'Redo', function() editor.performRedo(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 10, hudCam));
		cx += 46;

		// camera focus segmented bar (Free | dad | GF | BF)
		var segW = Std.int(Math.min(220, Math.max(180, w - 890)));
		camModeSeg = new MiuixSegmented(cx, 13, segW, 36, ['Free', 'Dad', 'GF', 'BF'], 0, function(idx:Int) {
			editor.setCameraPreviewMode(idx);
		}, 11, hudCam);
		topBarGroup.add(camModeSeg);
		cx += segW + 5;

		autoTurnBtn = new MiuixButton(cx, 13, 52, 36, 'Auto', function() {
			editor.toggleAutoTurnPreview();
			refreshAutoTurnStyle();
		}, MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 10, 11, hudCam);
		topBarGroup.add(autoTurnBtn);
		cx += 56;

		if (editor.hasSongPreview())
		{
			songPreviewBtn = new MiuixButton(cx, 13, 56, 36, 'Song', function() {
				editor.toggleSongPreview();
				refreshAutoTurnStyle();
			}, MiuixUI.COL_CARD_HIGH, MiuixUI.COL_SUCCESS, MiuixUI.COL_ON_SURFACE, 10, 11, hudCam);
			topBarGroup.add(songPreviewBtn);
			cx += 60;
		}

		// 1-Click 20:9 mobile / 16:9 camera aspect toggle
		aspectTopBtn = new MiuixButton(cx, 13, 84, 36, '16:9+20:9', function() {
			editor.cycleCameraAspectMode();
		}, MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY, 10, 10, hudCam);
		topBarGroup.add(aspectTopBtn);

		// right-aligned zoom / export / Lua / hide
		var rx:Float = w - 14;
		rx -= 46;
		topBarGroup.add(new MiuixButton(rx, 13, 46, 36, 'Hide', function() toggleHideAllUI(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_SUMMARY, 10, 11, hudCam));
		rx -= 46;
		topBarGroup.add(new MiuixButton(rx, 13, 42, 36, 'Lua', function() editor.exportStageLua(), MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 10, 11, hudCam));
		rx -= 72;
		topBarGroup.add(new MiuixButton(rx, 13, 68, 36, 'Export', function() editor.triggerSaveStage(), MiuixUI.COL_SUCCESS, 0xFF2DC76D, 0xFFFFFFFF, 10, 12, hudCam));
		rx -= 68;
		topBarGroup.add(new MiuixButton(rx, 13, 30, 36, 'Z-', function() editor.nudgeEditorZoom(-0.1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 11, hudCam));
		topBarGroup.add(new MiuixButton(rx + 33, 13, 30, 36, 'Z+', function() editor.nudgeEditorZoom(0.1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 11, hudCam));
	}

	function buildLeftDrawer()
	{
		leftDrawerGroup = new FlxSpriteGroup();
		leftDrawerGroup.scrollFactor.set();
		leftDrawerGroup.cameras = [hudCam];
		add(leftDrawerGroup);

		var dy:Float = TOP_H + 14;
		var dh:Int = FlxG.height - TOP_H - 22;
		leftDrawerGroup.add(MiuixUI.makeRoundedSprite(8, dy, LEFT_W, dh, MiuixUI.COL_PANEL, 16, MiuixUI.COL_DIVIDER, 1, hudCam));

		leftDrawerGroup.add(MiuixUI.makeText(20, dy + 10, 140, 'LAYERS & ASSETS', 11, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
		leftDrawerGroup.add(new MiuixButton(8 + LEFT_W - 34, dy + 6, 26, 22, '<', function() setLeftCollapsed(true), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 12, hudCam));

		var by:Float = dy + 32;
		leftDrawerGroup.add(new MiuixButton(16, by, 100, 32, '+ PNG Img', function() editor.attachExternalAsset('sprite'), MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, 0xFFFFFFFF, 10, 12, hudCam));
		leftDrawerGroup.add(new MiuixButton(122, by, 102, 32, '+ PNG+XML', function() editor.attachExternalAsset('animatedSprite'), MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 10, 11, hudCam));
		by += 38;
		leftDrawerGroup.add(new MiuixButton(16, by, 100, 28, '+ Solid Box', function() editor.addSolidRectSprite(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 11, hudCam));
		leftDrawerGroup.add(new MiuixButton(122, by, 102, 28, 'Duplicate', function() editor.duplicateSelectedSprite(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 9, 11, hudCam));
		by += 34;
		leftDrawerGroup.add(new MiuixButton(16, by, 64, 26, 'Up ^', function() editor.moveSelectedLayer(1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 8, 11, hudCam));
		leftDrawerGroup.add(new MiuixButton(84, by, 66, 26, 'Down v', function() editor.moveSelectedLayer(-1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 8, 11, hudCam));
		leftDrawerGroup.add(new MiuixButton(154, by, 70, 26, 'Delete', function() editor.deleteSelectedSprite(), MiuixUI.COL_ERROR_BG, MiuixUI.COL_ERROR, MiuixUI.COL_ERROR_TXT, 8, 11, hudCam));

		layerListGroup = new FlxSpriteGroup();
		layerListGroup.scrollFactor.set();
		layerListGroup.cameras = [hudCam];
		leftDrawerGroup.add(layerListGroup);
	}

	function buildRightDrawer()
	{
		rightDrawerGroup = new FlxSpriteGroup();
		rightDrawerGroup.scrollFactor.set();
		rightDrawerGroup.cameras = [hudCam];
		add(rightDrawerGroup);

		var rx:Float = FlxG.width - RIGHT_W - 8;
		var dy:Float = TOP_H + 14;
		var dh:Int = FlxG.height - TOP_H - 22;
		rightDrawerGroup.add(MiuixUI.makeRoundedSprite(rx, dy, RIGHT_W, dh, MiuixUI.COL_PANEL, 16, MiuixUI.COL_DIVIDER, 1, hudCam));

		rightDrawerGroup.add(new MiuixButton(rx + 8, dy + 6, 26, 22, '>', function() setRightCollapsed(true), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 12, hudCam));
		selNameTxt = MiuixUI.makeText(rx + 40, dy + 9, RIGHT_W - 50, 'Selected: Boyfriend', 12, MiuixUI.COL_ON_SURFACE, true, LEFT, hudCam);
		rightDrawerGroup.add(selNameTxt);

		var seg = new MiuixSegmented(rx + 10, dy + 34, RIGHT_W - 20, 32, ['Transform', 'Style', 'Camera'], 0, function(idx:Int) {
			switchInspectorTab(idx);
		}, 11, hudCam);
		rightDrawerGroup.add(seg);

		var bodyX:Float = rx + 12;
		var bodyW:Int = RIGHT_W - 24;
		var bodyY:Float = dy + 74;

		// tab 0: transform
		tabTransformGroup = new FlxSpriteGroup();
		tabTransformGroup.scrollFactor.set();
		tabTransformGroup.cameras = [hudCam];
		rightDrawerGroup.add(tabTransformGroup);

		var ty:Float = bodyY;
		posXStep = new MiuixStepper(bodyX, ty, bodyW, 'Pos X', 0, -10000, 10000, 10, 0, function(v) editor.applySelectedPos(v, null), hudCam);
		tabTransformGroup.add(posXStep);
		ty += 34;
		posYStep = new MiuixStepper(bodyX, ty, bodyW, 'Pos Y', 0, -10000, 10000, 10, 0, function(v) editor.applySelectedPos(null, v), hudCam);
		tabTransformGroup.add(posYStep);

		ty += 40;
		tabTransformGroup.add(MiuixUI.makeText(bodyX, ty, bodyW, 'SQUASH / STRETCH & SCALE', 10, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
		ty += 15;
		scaleXStep = new MiuixStepper(bodyX, ty, bodyW, 'Scale X', 1, 0.05, 20, 0.05, 2, function(v) editor.applySelectedScale(v, null), hudCam);
		tabTransformGroup.add(scaleXStep);
		ty += 34;
		scaleYStep = new MiuixStepper(bodyX, ty, bodyW, 'Scale Y', 1, 0.05, 20, 0.05, 2, function(v) editor.applySelectedScale(null, v), hudCam);
		tabTransformGroup.add(scaleYStep);
		ty += 34;
		lockAspectSw = new MiuixSwitch(bodyX, ty, bodyW, 'Lock Aspect Ratio', false, function(v) editor.setLockAspect(v), 12, hudCam);
		tabTransformGroup.add(lockAspectSw);
		ty += 30;
		tabTransformGroup.add(new MiuixButton(bodyX, ty, 76, 26, 'Wide X', function() editor.applySquashPreset(1.35, 0.8), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 8, 11, hudCam));
		tabTransformGroup.add(new MiuixButton(bodyX + 81, ty, 76, 26, 'Tall Y', function() editor.applySquashPreset(0.8, 1.35), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 8, 11, hudCam));
		tabTransformGroup.add(new MiuixButton(bodyX + 162, ty, 76, 26, '1:1', function() editor.applySquashPreset(1.0, 1.0), MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 8, 11, hudCam));

		ty += 34;
		tabTransformGroup.add(MiuixUI.makeText(bodyX, ty, bodyW, 'ORIENTATION & PARALLAX', 10, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
		ty += 15;
		angleStep = new MiuixStepper(bodyX, ty, bodyW, 'Angle', 0, -360, 360, 5, 0, function(v) editor.applySelectedAngle(v), hudCam);
		tabTransformGroup.add(angleStep);
		ty += 34;
		tabTransformGroup.add(new MiuixButton(bodyX, ty, 56, 24, '0°', function() editor.applySelectedAngle(0), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 11, hudCam));
		tabTransformGroup.add(new MiuixButton(bodyX + 60, ty, 56, 24, '90°', function() editor.applySelectedAngle(90), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 11, hudCam));
		tabTransformGroup.add(new MiuixButton(bodyX + 120, ty, 56, 24, '180°', function() editor.applySelectedAngle(180), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 11, hudCam));
		tabTransformGroup.add(new MiuixButton(bodyX + 180, ty, 58, 24, '-90°', function() editor.applySelectedAngle(-90), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 7, 11, hudCam));

		ty += 28;
		flipXSw = new MiuixSwitch(bodyX, ty, bodyW, 'Flip Horizontal (X)', false, function(v) editor.applySelectedFlip(v, null), 12, hudCam);
		tabTransformGroup.add(flipXSw);
		ty += 28;
		flipYSw = new MiuixSwitch(bodyX, ty, bodyW, 'Flip Vertical (Y)', false, function(v) editor.applySelectedFlip(null, v), 12, hudCam);
		tabTransformGroup.add(flipYSw);

		ty += 32;
		scrollXStep = new MiuixStepper(bodyX, ty, bodyW, 'Scroll X', 1, 0, 5, 0.05, 2, function(v) editor.applySelectedScroll(v, null), hudCam);
		tabTransformGroup.add(scrollXStep);
		ty += 34;
		scrollYStep = new MiuixStepper(bodyX, ty, bodyW, 'Scroll Y', 1, 0, 5, 0.05, 2, function(v) editor.applySelectedScroll(null, v), hudCam);
		tabTransformGroup.add(scrollYStep);

		// tab 1: style & animations
		tabStyleGroup = new FlxSpriteGroup();
		tabStyleGroup.scrollFactor.set();
		tabStyleGroup.cameras = [hudCam];
		rightDrawerGroup.add(tabStyleGroup);

		var sy:Float = bodyY;
		alphaStep = new MiuixStepper(bodyX, sy, bodyW, 'Opacity', 1, 0, 1, 0.05, 2, function(v) editor.applySelectedAlpha(v), hudCam);
		tabStyleGroup.add(alphaStep);
		sy += 38;
		aaSw = new MiuixSwitch(bodyX, sy, bodyW, 'Anti-Aliasing', true, function(v) editor.applySelectedAA(v), 12, hudCam);
		tabStyleGroup.add(aaSw);
		sy += 36;
		blendBtn = new MiuixButton(bodyX, sy, bodyW, 34, 'Blend: normal', function() {
			editor.cycleSelectedBlend(BLEND_LIST);
		}, MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 10, 12, hudCam);
		tabStyleGroup.add(blendBtn);

		sy += 44;
		colorInfoTxt = MiuixUI.makeText(bodyX, sy, bodyW, 'COLOR TINT (#FFFFFF)', 11, MiuixUI.COL_SUMMARY, true, LEFT, hudCam);
		tabStyleGroup.add(colorInfoTxt);
		sy += 18;
		for (i => cp in COLOR_PRESETS)
		{
			var colIdx:Int = i % 3;
			var rowIdx = Std.int(i / 3);
			var bx:Float = bodyX + colIdx * 81;
			var by:Float = sy + rowIdx * 34;
			var hex:String = cp.hex;
			tabStyleGroup.add(new MiuixButton(bx, by, 76, 28, cp.name, function() editor.applySelectedColor(hex), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, cp.col, 8, 11, hudCam));
		}

		sy += 80;
		tabStyleGroup.add(MiuixUI.makeText(bodyX, sy, bodyW, 'SPRITE ANIMATIONS (XML)', 11, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
		sy += 18;
		animsBtn = new MiuixButton(bodyX, sy, bodyW, 38, 'Open Animation Editor', function() editor.openAnimationSubState(), MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, 0xFFFFFFFF, 10, 12, hudCam);
		tabStyleGroup.add(animsBtn);
		sy += 44;
		tabStyleGroup.add(new MiuixButton(bodyX, sy, bodyW, 34, 'Replace Image / XML', function() editor.attachExternalAsset(null), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 10, 12, hudCam));
		sy += 44;
		tabStyleGroup.add(new MiuixButton(bodyX, sy, 116, 30, '+ New Mod', function() editor.createQuickModFolder(), MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 9, 11, hudCam));
		tabStyleGroup.add(new MiuixButton(bodyX + 122, sy, 116, 30, 'Save As...', function() editor.triggerSaveStageAs(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_CARD_HOVER, MiuixUI.COL_ON_SURFACE, 9, 11, hudCam));

		// tab 2: camera & 20:9 mobile preview
		tabCameraGroup = new FlxSpriteGroup();
		tabCameraGroup.scrollFactor.set();
		tabCameraGroup.cameras = [hudCam];
		rightDrawerGroup.add(tabCameraGroup);

		var ky:Float = bodyY;
		zoomStep = new MiuixStepper(bodyX, ky, bodyW, 'Stage Zoom', 0.9, 0.1, 2.0, 0.05, 2, function(v) editor.applyStageZoom(v), hudCam);
		tabCameraGroup.add(zoomStep);
		ky += 34;
		camSpeedStep = new MiuixStepper(bodyX, ky, bodyW, 'Cam Speed', 1.0, 0.1, 10.0, 0.1, 2, function(v) editor.applyCamSpeed(v), hudCam);
		tabCameraGroup.add(camSpeedStep);

		ky += 38;
		tabCameraGroup.add(MiuixUI.makeText(bodyX, ky, bodyW, 'Screen Aspect (PC / 20:9 Mobile)', 11, MiuixUI.COL_PRIMARY, true, LEFT, hudCam));
		ky += 16;
		aspectSeg = new MiuixSegmented(bodyX, ky, bodyW, 30, ['16:9', '20:9 Phone', 'Both'], 2, function(idx:Int) {
			editor.setCameraAspectMode(idx);
		}, 11, hudCam);
		tabCameraGroup.add(aspectSeg);
		ky += 34;
		showFramesSw = new MiuixSwitch(bodyX, ky, bodyW, 'Show Camera Frame', true, function(v) editor.setCamOverlayFlags(v, null, null), 12, hudCam);
		tabCameraGroup.add(showFramesSw);
		ky += 28;
		showAllFramesSw = new MiuixSwitch(bodyX, ky, bodyW, 'Show Both Dad & BF', false, function(v) editor.setCamOverlayFlags(null, null, v), 12, hudCam);
		tabCameraGroup.add(showAllFramesSw);

		ky += 34;
		tabCameraGroup.add(MiuixUI.makeText(bodyX, ky, bodyW, 'DAD & BF CAMERA OFFSETS', 10, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
		ky += 15;
		dadCamX = new MiuixStepper(bodyX, ky, bodyW, 'Dad Cam X', 0, -5000, 5000, 25, 0, function(v) editor.applyCharCamOffset('dad', v, null), hudCam);
		tabCameraGroup.add(dadCamX);
		ky += 33;
		dadCamY = new MiuixStepper(bodyX, ky, bodyW, 'Dad Cam Y', 0, -5000, 5000, 25, 0, function(v) editor.applyCharCamOffset('dad', null, v), hudCam);
		tabCameraGroup.add(dadCamY);
		ky += 33;
		bfCamX = new MiuixStepper(bodyX, ky, bodyW, 'BF Cam X', 0, -5000, 5000, 25, 0, function(v) editor.applyCharCamOffset('boyfriend', v, null), hudCam);
		tabCameraGroup.add(bfCamX);
		ky += 33;
		bfCamY = new MiuixStepper(bodyX, ky, bodyW, 'BF Cam Y', 0, -5000, 5000, 25, 0, function(v) editor.applyCharCamOffset('boyfriend', null, v), hudCam);
		tabCameraGroup.add(bfCamY);

		ky += 36;
		hideGfSw = new MiuixSwitch(bodyX, ky, bodyW, 'Hide Girlfriend', false, function(v) editor.applyHideGF(v), 12, hudCam);
		tabCameraGroup.add(hideGfSw);
		ky += 32;
		charDadBtn = new MiuixButton(bodyX, ky, 76, 28, 'Dad >', function() editor.cyclePreviewCharacter('dad'), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, 0xFFFF7AA2, 8, 11, hudCam);
		charGfBtn = new MiuixButton(bodyX + 81, ky, 76, 28, 'GF >', function() editor.cyclePreviewCharacter('gf'), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, 0xFFFFA5D8, 8, 11, hudCam);
		charBfBtn = new MiuixButton(bodyX + 162, ky, 76, 28, 'BF >', function() editor.cyclePreviewCharacter('boyfriend'), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, 0xFF69D2FF, 8, 11, hudCam);
		tabCameraGroup.add(charDadBtn);
		tabCameraGroup.add(charGfBtn);
		tabCameraGroup.add(charBfBtn);
	}

	function buildCollapsedToggles()
	{
		collapsedBtnsGroup = new FlxSpriteGroup();
		collapsedBtnsGroup.scrollFactor.set();
		collapsedBtnsGroup.cameras = [hudCam];
		add(collapsedBtnsGroup);

		var leftOpen = new MiuixButton(10, TOP_H + 18, 84, 34, 'Layers >', function() setLeftCollapsed(false), MiuixUI.COL_PANEL, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 10, 12, hudCam);
		leftOpen.visible = leftOpen.active = false;
		leftOpen.ID = 1;
		collapsedBtnsGroup.add(leftOpen);

		var rightOpen = new MiuixButton(FlxG.width - 104, TOP_H + 18, 94, 34, '< Inspect', function() setRightCollapsed(false), MiuixUI.COL_PANEL, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 10, 12, hudCam);
		rightOpen.visible = rightOpen.active = false;
		rightOpen.ID = 2;
		collapsedBtnsGroup.add(rightOpen);

		var showUI = new MiuixButton(FlxG.width - 96, 10, 86, 34, 'Show UI', function() toggleHideAllUI(), MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, 0xFFFFFFFF, 10, 12, hudCam);
		showUI.visible = showUI.active = false;
		showUI.ID = 3;
		collapsedBtnsGroup.add(showUI);
	}

	function setLeftCollapsed(v:Bool)
	{
		leftCollapsed = v;
		leftDrawerGroup.visible = leftDrawerGroup.active = (!uiHidden && !leftCollapsed);
		syncCollapsedButtons();
	}

	function setRightCollapsed(v:Bool)
	{
		rightCollapsed = v;
		rightDrawerGroup.visible = rightDrawerGroup.active = (!uiHidden && !rightCollapsed);
		syncCollapsedButtons();
	}

	public function toggleHideAllUI()
	{
		uiHidden = !uiHidden;
		topBarGroup.visible = topBarGroup.active = !uiHidden;
		leftDrawerGroup.visible = leftDrawerGroup.active = (!uiHidden && !leftCollapsed);
		rightDrawerGroup.visible = rightDrawerGroup.active = (!uiHidden && !rightCollapsed);
		syncCollapsedButtons();
	}

	function syncCollapsedButtons()
	{
		for (m in collapsedBtnsGroup.members)
		{
			if (m == null) continue;
			if (m.ID == 1) m.visible = m.active = (!uiHidden && leftCollapsed);
			else if (m.ID == 2) m.visible = m.active = (!uiHidden && rightCollapsed);
			else if (m.ID == 3) m.visible = m.active = uiHidden;
		}
	}

	function switchInspectorTab(idx:Int)
	{
		inspectorTab = idx;
		tabTransformGroup.visible = tabTransformGroup.active = (idx == 0);
		tabStyleGroup.visible = tabStyleGroup.active = (idx == 1);
		tabCameraGroup.visible = tabCameraGroup.active = (idx == 2);
	}

	public function refreshAutoTurnStyle()
	{
		if (autoTurnBtn != null)
		{
			var on:Bool = editor.autoTurnPreview;
			autoTurnBtn.setColors(on ? MiuixUI.COL_PRIMARY : MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY_HOVER, on ? 0xFFFFFFFF : MiuixUI.COL_ON_SURFACE);
		}
		if (songPreviewBtn != null)
		{
			var playing:Bool = editor.songPreviewPlaying;
			songPreviewBtn.setColors(playing ? MiuixUI.COL_SUCCESS : MiuixUI.COL_CARD_HIGH, MiuixUI.COL_SUCCESS, playing ? 0xFFFFFFFF : MiuixUI.COL_ON_SURFACE);
		}
	}

	public function rebuildLayerList(sprites:Array<StageEditorMetaSprite>, selectedMeta:StageEditorMetaSprite)
	{
		while (layerListGroup.members.length > 0)
		{
			var m = layerListGroup.members[0];
			layerListGroup.remove(m, true);
			if (m != null) m.destroy();
		}

		var startY:Float = TOP_H + 150;
		var rowH:Float = 32;
		var maxVisibleH:Float = FlxG.height - startY - 16;
		layerMaxScroll = Math.max(0, sprites.length * rowH - maxVisibleH);
		layerScrollY = FlxMath.bound(layerScrollY, 0, layerMaxScroll);

		var displayOrder:Array<StageEditorMetaSprite> = sprites.copy();
		displayOrder.reverse();

		for (i => meta in displayOrder)
		{
			if (meta == null) continue;
			var ry:Float = startY + i * rowH - layerScrollY;
			if (ry + rowH < startY || ry > FlxG.height - 14) continue;

			var isSel = (meta == selectedMeta);
			var label:String = switch (meta.type)
			{
				case 'boyfriend': '[BF] Boyfriend';
				case 'dad': '[DAD] Opponent';
				case 'gf': '[GF] Girlfriend';
				case 'animatedSprite': '[XML] ${meta.name}';
				case 'square': '[BOX] ${meta.name}';
				default: '${meta.name}';
			};
			var txtCol:Int = switch (meta.type)
			{
				case 'boyfriend': 0xFF69D2FF;
				case 'dad': 0xFFFF88AA;
				case 'gf': 0xFFFFB5E0;
				default: isSel ? 0xFFFFFFFF : MiuixUI.COL_ON_SURFACE;
			};

			var capturedMeta = meta;
			var rowBtn = new MiuixButton(16, ry, LEFT_W - 16, 28, label, function() {
				editor.selectMetaSprite(capturedMeta);
			}, isSel ? MiuixUI.COL_PRIMARY : MiuixUI.COL_CARD, MiuixUI.COL_CARD_HOVER, isSel ? 0xFFFFFFFF : txtCol, 8, 12, hudCam);
			layerListGroup.add(rowBtn);
		}
	}

	public function syncFromEditor(stageName:String, stageJson:StageFile, sel:StageEditorMetaSprite, camModeIdx:Int, targetMod:String = '', aspectMode:Int = 2)
	{
		if (stageTitleTxt != null) stageTitleTxt.text = 'Stage: $stageName';
		if (targetModBtn != null)
		{
			var modDisp:String = (targetMod != null && targetMod.length > 0) ? targetMod : backend.StageAssetPicker.DEFAULT_EXPORT_MOD;
			if (modDisp.length > 12) modDisp = modDisp.substr(0, 11) + '..';
			targetModBtn.setText('Mod: $modDisp');
		}
		if (camModeSeg != null) camModeSeg.selectedIndex = camModeIdx;
		if (aspectSeg != null) aspectSeg.selectedIndex = aspectMode;
		if (aspectTopBtn != null)
		{
			var lbl:String = (aspectMode == 1) ? '20:9 Phone' : (aspectMode == 2 ? '16:9+20:9' : '16:9 PC');
			aspectTopBtn.setText(lbl);
			aspectTopBtn.setColors(
				aspectMode == 1 ? 0xFF0E4D6E : MiuixUI.COL_TERTIARY,
				MiuixUI.COL_PRIMARY,
				aspectMode == 1 ? 0xFF7DD3FC : MiuixUI.COL_ON_TERTIARY
			);
		}
		refreshAutoTurnStyle();

		if (stageJson != null)
		{
			zoomStep.setQuiet(stageJson.defaultZoom);
			camSpeedStep.setQuiet(stageJson.camera_speed != null ? stageJson.camera_speed : 1.0);
			if (stageJson.camera_opponent != null && stageJson.camera_opponent.length >= 2)
			{
				dadCamX.setQuiet(stageJson.camera_opponent[0]);
				dadCamY.setQuiet(stageJson.camera_opponent[1]);
			}
			if (stageJson.camera_boyfriend != null && stageJson.camera_boyfriend.length >= 2)
			{
				bfCamX.setQuiet(stageJson.camera_boyfriend[0]);
				bfCamY.setQuiet(stageJson.camera_boyfriend[1]);
			}
			hideGfSw.checked = stageJson.hide_girlfriend == true;
		}

		if (sel != null)
		{
			var isChar:Bool = StageData.reservedNames.contains(sel.type);
			selNameTxt.text = isChar ? 'Character: ${sel.type.toUpperCase()}' : 'Prop: ${sel.name}';
			posXStep.setQuiet(Math.round(sel.x));
			posYStep.setQuiet(Math.round(sel.y));
			if (!isChar)
			{
				if (sel.type == 'square') { scaleXStep.step = scaleYStep.step = 25; scaleXStep.maxVal = scaleYStep.maxVal = 10000; scaleXStep.decimals = scaleYStep.decimals = 0; }
				else { scaleXStep.step = scaleYStep.step = 0.05; scaleXStep.maxVal = scaleYStep.maxVal = 20; scaleXStep.decimals = scaleYStep.decimals = 2; }
				scaleXStep.setQuiet(sel.scale[0]);
				scaleYStep.setQuiet(sel.scale[1]);
				angleStep.setQuiet(sel.angle);
				flipXSw.checked = sel.flipX;
				flipYSw.checked = sel.flipY;
				scrollXStep.setQuiet(sel.scroll[0]);
				scrollYStep.setQuiet(sel.scroll[1]);
				alphaStep.setQuiet(sel.alpha);
				aaSw.checked = sel.antialiasing;
				blendBtn.setText('Blend: ${sel.blend}');
				colorInfoTxt.text = 'COLOR TINT (#${sel.color})';
				animsBtn.enabled = (sel.type == 'animatedSprite');
			}
		}
	}

	public function isPointerOverUI():Bool
	{
		var p = MiuixUI.getPointerPos(hudCam);
		if (uiHidden)
			return MiuixUI.pointInRect(p.x, p.y, FlxG.width - 100, 6, 94, 42);
		if (MiuixUI.pointInRect(p.x, p.y, 0, 0, FlxG.width, TOP_H + 10)) return true;
		if (!leftCollapsed && MiuixUI.pointInRect(p.x, p.y, 0, TOP_H + 10, LEFT_W + 12, FlxG.height - TOP_H)) return true;
		if (leftCollapsed && MiuixUI.pointInRect(p.x, p.y, 6, TOP_H + 14, 92, 42)) return true;
		if (!rightCollapsed && MiuixUI.pointInRect(p.x, p.y, FlxG.width - RIGHT_W - 12, TOP_H + 10, RIGHT_W + 14, FlxG.height - TOP_H)) return true;
		if (rightCollapsed && MiuixUI.pointInRect(p.x, p.y, FlxG.width - 108, TOP_H + 14, 102, 42)) return true;
		return false;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!uiHidden && !leftCollapsed && FlxG.mouse.wheel != 0 && layerMaxScroll > 0)
		{
			var p = MiuixUI.getPointerPos(hudCam);
			if (MiuixUI.pointInRect(p.x, p.y, 8, TOP_H + 148, LEFT_W, FlxG.height - TOP_H - 160))
			{
				layerScrollY = FlxMath.bound(layerScrollY - FlxG.mouse.wheel * 28, 0, layerMaxScroll);
				editor.refreshMiuixLayers();
			}
		}
	}
}
