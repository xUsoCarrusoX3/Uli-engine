package states.stages;

import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.addons.display.FlxBackdrop;
import flixel.addons.effects.FlxSkewedSprite;
import flixel.math.FlxMath;
import flixel.math.FlxMatrix;
import flixel.math.FlxPoint;
import flixel.sound.FlxSound;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import haxe.Json;
import openfl.display.BlendMode;
import objects.Character;
import objects.Note;
import shaders.SserafimShader;
#if flxanimate
import flxanimate.animate.FlxAnim;
import flxanimate.animate.FlxElement;
import flxanimate.animate.FlxSymbol;
import flxanimate.data.AnimationData;
import flxanimate.data.AnimationData.LayerType;
#end

typedef MouthLayerCtx =
{
	#if flxanimate
	var poseSym:FlxSymbol;
	#end
	var layerIdx:Int;
}

typedef LipSyncCfg =
{
	var char:Character;
	var lip:SserafimLipOverlay;
	var idx:Int;
	var sym:String;
	var yun:Bool;
	// official LIP_SYNC_OFFSETS: anim name -> [offX, offY, angle]
	var offs:Map<String, Array<Float>>;
	var cur:Array<Float>;
	#if flxanimate
	var splitSym:FlxSymbol;
	var splitIdx:Int;
	@:optional var splitPrevVis:Array<Bool>;
	#end
}

class SserafimCharRenderPass extends FlxBasic
{
	public var onDrawPass:Void->Void = null;

	public function new()
	{
		super();
		active = false;
		visible = true;
	}

	override public function draw()
	{
		if (onDrawPass != null) onDrawPass();
	}
}

class SserafimLipOverlay extends FlxSprite
{
	public var onSyncBeforeDraw:Void->Void = null;
	public var readyToDraw:Bool = true;

	override public function draw()
	{
		if (onSyncBeforeDraw != null) onSyncBeforeDraw();
		if (!visible || !readyToDraw) return;
		super.draw();
	}
}

class PerspectiveFloorSprite extends FlxSkewedSprite
{
	public var bottomPos:FlxPoint = FlxPoint.get(760, 1375);
	public var topPos:FlxPoint = FlxPoint.get(790, 625);
	public var bottomScroll:FlxPoint = FlxPoint.get(1.05, 1.05);
	public var topScroll:FlxPoint = FlxPoint.get(0.93, 0.93);

	public function new()
	{
		super(0, 0);
		matrixExposed = true;
		antialiasing = true;
	}

	public function setPositions(bx:Float, by:Float, tx:Float, ty:Float)
	{
		bottomPos.set(bx, by);
		topPos.set(tx, ty);
	}

	public function setScrollFactors(bx:Float, by:Float, tx:Float, ty:Float)
	{
		bottomScroll.set(bx, by);
		topScroll.set(tx, ty);
	}

	public function updateSkew(?targetCam:FlxCamera)
	{
		if (targetCam == null) targetCam = FlxG.camera;
		if (targetCam == null || width <= 0 || height <= 0) return;

		var cBotX:Float = bottomPos.x + (targetCam.scroll.x * (scrollFactor.x - bottomScroll.x));
		var cBotY:Float = bottomPos.y + (targetCam.scroll.y * (scrollFactor.y - bottomScroll.y));
		var cTopX:Float = topPos.x + (targetCam.scroll.x * (scrollFactor.x - topScroll.x));
		var cTopY:Float = topPos.y + (targetCam.scroll.y * (scrollFactor.y - topScroll.y));

		var distX:Float = cTopX - cBotX;
		var distY:Float = cTopY - (cBotY - height);

		transformMatrix.a = 1;
		transformMatrix.b = 0;
		transformMatrix.c = -(distX / height);
		transformMatrix.d = 1 - (distY / height);
		transformMatrix.tx = distX * 0.5;
		transformMatrix.ty = distY * 0.5;

		x = cBotX - width * 0.5;
		y = cBotY - height;
	}

	override public function isOnScreen(?camera:FlxCamera):Bool
	{
		return true;
	}

	override public function destroy()
	{
		bottomPos.put();
		topPos.put();
		bottomScroll.put();
		topScroll.put();
		super.destroy();
	}
}

#if flxanimate
@:access(flxanimate.FlxAnimate)
@:access(flxanimate.animate.FlxAnim)
@:access(flxanimate.animate.FlxLayer)
@:access(flxanimate.animate.SymbolParameters)
#end
class Sserafim extends BaseStage
{
	static final STAGE_DEFAULT_ZOOM:Float = 0.5;
	static final SING_ANIMATIONS:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];

	var baseVisible:Array<Bool> = [true, false, false, false, false, false];
	var baseSinging:Array<Bool> = [false, false, false, false, false, false];
	var isSinging:Array<Bool> = [false, false, false, false, false, false];
	var isBeautiful:Bool = false;

	// extra characters (slots 0, 2, 3)
	var yunjin:Character;
	var chaewon:Character;
	var eunchae:Character;

	// shaders
	var stageShader:SserafimShader;
	var characterShader:SserafimShader;

	// stage props
	var solidBG:FlxSprite;
	var bg:FlxSprite;
	var perspectiveFloor:PerspectiveFloorSprite;
	var backTables:FlxSprite;
	var backTablesCutscene:FlxSprite;
	var burgerCutscene:FlxSprite;
	var backStools:FlxSprite;
	var backLightColor:FlxSprite;
	var backLightWhite:FlxSprite;
	var truck:FlxSprite;
	var truckDoor:FlxSprite;
	var truckLight1:FlxSprite;
	var truckLight2:FlxSprite;
	var frontStool:FlxSprite;
	var solidCover:FlxSprite;

	var dust1:FlxBackdrop;
	var dust2:FlxBackdrop;
	var dust3:FlxBackdrop;
	var dust4:FlxBackdrop;

	// lip-sync overlays
	#if flxanimate
	var lipYunjin:SserafimLipOverlay;
	var lipDad:SserafimLipOverlay;
	var lipChaewon:SserafimLipOverlay;
	var lipEunchae:SserafimLipOverlay;
	var lipBf:SserafimLipOverlay;
	var lipConfigs:Array<LipSyncCfg> = [];

	// cutscene animate atlases & baked doorway sprites
	var sserafimCutscene:FlxAnimate;
	var sserafimGfBody:FlxSprite;
	var sserafimGf:FlxAnimate;
	var sserafimBf:FlxAnimate;
	var yunjinIntroSpr:FlxSprite;
	var yunjinIntroSuppressed:Bool = false;
	#end

	// lighting state
	var lightsColors:Array<FlxColor> = [];
	var lightsDurations:Array<Float> = [];
	var lightsIntensities:Array<Float> = [];
	var lightsEnabled:Bool = false;

	// camera tween & bop state
	var camFollowTween:FlxTween;
	var camZoomTween:FlxTween;
	var zoomHelper:{val:Float} = {val: 0.5};
	var bopIntensity:Float = 1.0;
	var bopRate:Int = 4;
	var bopOffset:Int = 0;

	// cutscene & ending state
	var SEEYOU1:FlxSprite;
	var SEEYOU2:FlxSprite;
	var skipText:FlxText;
	var cutsceneTimers:Array<FlxTimer> = [];
	var endTimers:Array<FlxTimer> = [];
	var cutsceneSound:FlxSound;
	var endSound:FlxSound;
	var kickSound:FlxSound;
	var kickFrameWatched:Bool = false;
	var cutsceneSkipped:Bool = false;
	var canSkipCutscene:Bool = false;
	var requireCutsceneTouchRelease:Bool = true;
	var cutsceneGraceTimer:Float = 0.25;
	var postInitialized:Bool = false;
	var oppStrumsHidden:Bool = false;
	var endTriggered:Bool = false;
	var endFinished:Bool = false;

	override public function create()
	{
		try
		{
			characterShader = new SserafimShader(true);
			stageShader = new SserafimShader(false);
		}
		catch (e:Dynamic)
		{
			trace('[Sserafim] Shader init fallback: ' + e);
			characterShader = null;
			stageShader = null;
		}

		solidBG = new FlxSprite(-5000, -3000).makeGraphic(1, 1, FlxColor.WHITE);
		solidBG.scale.set(10000, 10000);
		solidBG.updateHitbox();
		solidBG.scrollFactor.set(0, 0);
		if (stageShader != null) solidBG.shader = stageShader;
		add(solidBG);

		bg = new FlxSprite(-1853, -815).loadGraphic(Paths.image('bg'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set(0.75, 0.75);
		if (stageShader != null) bg.shader = stageShader;
		add(bg);

		perspectiveFloor = new PerspectiveFloorSprite();
		perspectiveFloor.loadGraphic(Paths.image('floor'));
		perspectiveFloor.setPositions(760, 1375, 790, 625);
		perspectiveFloor.setScrollFactors(1.05, 1.05, 0.93, 0.93);
		perspectiveFloor.scrollFactor.set(1.0, 1.0);
		if (stageShader != null) perspectiveFloor.shader = stageShader;
		add(perspectiveFloor);

		backTables = new FlxSprite(-1857, 267).loadGraphic(Paths.image('back-tables'));
		backTables.antialiasing = ClientPrefs.data.antialiasing;
		backTables.scrollFactor.set(0.93, 0.93);
		if (stageShader != null) backTables.shader = stageShader;
		add(backTables);

		backTablesCutscene = new FlxSprite(-1858, 377).loadGraphic(Paths.image('cutscene/counter-stretch'));
		backTablesCutscene.scale.set(400, 1);
		backTablesCutscene.updateHitbox();
		backTablesCutscene.setPosition(-1858, 377);
		backTablesCutscene.scrollFactor.set(0.93, 0.93);
		if (stageShader != null) backTablesCutscene.shader = stageShader;
		backTablesCutscene.visible = false;
		add(backTablesCutscene);

		burgerCutscene = new FlxSprite(-97, 237).loadGraphic(Paths.image('cutscene/burger-cutscene'));
		burgerCutscene.antialiasing = ClientPrefs.data.antialiasing;
		burgerCutscene.scrollFactor.set(0.93, 0.93);
		if (stageShader != null) burgerCutscene.shader = stageShader;
		burgerCutscene.visible = false;
		add(burgerCutscene);

		backStools = new FlxSprite(-1357, 426).loadGraphic(Paths.image('back-stools'));
		backStools.antialiasing = ClientPrefs.data.antialiasing;
		backStools.scrollFactor.set(0.94, 0.94);
		if (stageShader != null) backStools.shader = stageShader;
		add(backStools);

		backLightColor = new FlxSprite(-1241, -949).loadGraphic(Paths.image('lights/back-light-color'));
		backLightColor.antialiasing = ClientPrefs.data.antialiasing;
		backLightColor.scrollFactor.set(0.93, 0.93);
		backLightColor.blend = BlendMode.SCREEN;
		backLightColor.color = 0xFFCC3300;
		backLightColor.alpha = 0.0;
		add(backLightColor);

		backLightWhite = new FlxSprite(-771, -599).loadGraphic(Paths.image('lights/back-light-white'));
		backLightWhite.antialiasing = ClientPrefs.data.antialiasing;
		backLightWhite.scrollFactor.set(0.93, 0.93);
		backLightWhite.blend = BlendMode.ADD;
		backLightWhite.alpha = 0.0;
		add(backLightWhite);

		truck = new FlxSprite(-983, -707).loadGraphic(Paths.image('truck-stuff'));
		truck.antialiasing = ClientPrefs.data.antialiasing;
		truck.scrollFactor.set(0.95, 0.95);
		if (stageShader != null) truck.shader = stageShader;
		add(truck);

		truckDoor = new FlxSprite(-980, -173).loadGraphic(Paths.image('truck-door'));
		truckDoor.antialiasing = ClientPrefs.data.antialiasing;
		truckDoor.scrollFactor.set(0.95, 0.95);
		if (stageShader != null) truckDoor.shader = stageShader;
		truckDoor.visible = false;
		var doorSyncPass = new SserafimCharRenderPass();
		doorSyncPass.onDrawPass = syncTruckDoorVisibility;
		add(doorSyncPass);
		add(truckDoor);

		truckLight2 = new FlxSprite(-781, -464).loadGraphic(Paths.image('lights/truck-light2'));
		truckLight2.antialiasing = ClientPrefs.data.antialiasing;
		truckLight2.scrollFactor.set(0.95, 0.95);
		truckLight2.alpha = 0.0;
		add(truckLight2);

		truckLight1 = new FlxSprite(-962, -607).loadGraphic(Paths.image('lights/truck-light1'));
		truckLight1.antialiasing = ClientPrefs.data.antialiasing;
		truckLight1.scrollFactor.set(0.95, 0.95);
		truckLight1.blend = BlendMode.SCREEN;
		truckLight1.alpha = 0.0;
		add(truckLight1);

		#if flxanimate
		var skipIntroCutsceneInOnline:Bool = (onPlayState && PlayState.instance != null && PlayState.instance.isOnlineMatch());
		if (!skipIntroCutsceneInOnline)
		{
			// positioned to match official funkin normalized coords (395, 10) & (655, -104)
			sserafimCutscene = new FlxAnimate(-348.2, -277.25);
			sserafimCutscene.showPivot = false;
			Paths.loadAnimateAtlas(sserafimCutscene, 'cutscene/cutsceneMain');
			sserafimCutscene.antialiasing = ClientPrefs.data.antialiasing;
			sserafimCutscene.scrollFactor.set(0.94, 0.94);
			if (characterShader != null) sserafimCutscene.shader = characterShader;
			sserafimCutscene.visible = false;
			add(sserafimCutscene);
		}

		sserafimGfBody = new FlxSprite(717.00, -85.10);
		var gfBodyFrames = Paths.getSparrowAtlas('cutscene/gfGetUpBody');
		if (gfBodyFrames != null)
		{
			sserafimGfBody.frames = gfBodyFrames;
			sserafimGfBody.animation.addByPrefix('static', 'static', 24, false);
			sserafimGfBody.animation.addByPrefix('getup', 'getup', 24, false);
		}
		else
			sserafimGfBody.makeGraphic(2, 2, 0x00000000);
		sserafimGfBody.antialiasing = ClientPrefs.data.antialiasing;
		sserafimGfBody.scrollFactor.set(0.95, 0.95);
		sserafimGfBody.alpha = 1.0;
		sserafimGfBody.active = false;
		if (characterShader != null) sserafimGfBody.shader = characterShader;
		sserafimGfBody.visible = false;
		add(sserafimGfBody);

		sserafimGf = new FlxAnimate(1073.0, 324.9);
		sserafimGf.showPivot = false;
		Paths.loadAnimateAtlas(sserafimGf, 'cutscene/gfGetUp');
		prepareGfGetUpFront(sserafimGf);
		if (sserafimGf.anim != null && sserafimGf.anim.curSymbol != null)
		{
			sserafimGf.anim.addByFrameLabel('static', 'static', 24, false);
			sserafimGf.anim.addByFrameLabel('getup', 'getup', 24, false);
		}
		sserafimGf.antialiasing = ClientPrefs.data.antialiasing;
		sserafimGf.scrollFactor.set(0.95, 0.95);
		sserafimGf.alpha = 1.0;
		if (characterShader != null) sserafimGf.shader = characterShader;
		sserafimGf.visible = false;
		add(sserafimGf);
		#end

		if (onPlayState && !seenCutscene && !PlayState.chartingMode && !(PlayState.instance != null && PlayState.instance.isOnlineMatch()))
			setStartCallback(startIntroCutscene);

		if (onPlayState)
			setEndCallback(handleEndSongCallback);
	}

	// lip-sync mouths are pre-baked (tools/bake_sserafim_lipsync.py) from the official
	function createLipsyncAtlas(yunjinVariant:Bool, ?alphaVal:Float = 1.0, flipped:Bool = false):SserafimLipOverlay
	{
		var lip = new SserafimLipOverlay();
		var w:Int = yunjinVariant ? SserafimLipData.YUN_W : SserafimLipData.STD_W;
		var h:Int = yunjinVariant ? SserafimLipData.YUN_H : SserafimLipData.STD_H;
		var g = Paths.image(yunjinVariant ? 'sserafim-lipsync-yunjin-strip' : 'sserafim-lipsync-strip');
		if (g != null)
			lip.loadGraphic(g, true, w, h);
		else
			lip.makeGraphic(w, h, 0x00000000);
		lip.origin.set((yunjinVariant ? SserafimLipData.YUN_BW : SserafimLipData.STD_BW) * 0.5,
			(yunjinVariant ? SserafimLipData.YUN_BH : SserafimLipData.STD_BH) * 0.5);
		lip.flipX = flipped;
		lip.antialiasing = ClientPrefs.data.antialiasing;
		lip.alpha = alphaVal;
		lip.visible = false;
		if (characterShader != null) lip.shader = characterShader;
		return lip;
	}

	static function lipOffs(arr:Array<Array<Dynamic>>):Map<String, Array<Float>>
	{
		var m:Map<String, Array<Float>> = new Map();
		for (e in arr) m.set(e[0], [e[1], e[2], e[3]]);
		return m;
	}

	#if flxanimate
	// adobe animate mask layers ('blue mask') can't be clipped via offscreen renderFilter
	// on mobile GL, so disable filter passes and clear clipper links
	static function hideClipperLayers(spr:FlxAnimate)
	{
		if (spr == null || spr.anim == null) return;
		if (spr.anim.metadata != null) spr.anim.metadata.skipFilters = true;
		@:privateAccess
		if (spr.anim.symbolDictionary == null) return;
		@:privateAccess
		for (sym in spr.anim.symbolDictionary)
		{
			if (sym == null || sym.timeline == null) continue;
			for (layer in sym.timeline.getList())
			{
				if (layer == null) continue;
				var ltype:String = (layer.type != null) ? layer.type.getName() : '';
				if (ltype == 'Clipper')
				{
					layer._correctClip = true;
					layer.visible = false;
				}
				else if (ltype == 'Clipped' || layer._clipper != null)
				{
					layer._clipper = null;
					layer.type = LayerType.Normal;
				}
			}
		}
	}

	// sserafimGf uses gfGetUpBody (pre-baked Layer_14-clipped torso/head) behind the
	// front hands/legs atlas; keep only unclipped front layers on sserafimGf
	static function prepareGfGetUpFront(spr:FlxAnimate)
	{
		if (spr == null || spr.anim == null) return;
		if (spr.anim.metadata != null)
		{
			spr.anim.metadata.skipFilters = true;
			spr.anim.metadata.showHiddenLayers = false;
		}
		var clearSym = function(sym:FlxSymbol)
		{
			if (sym == null || sym.timeline == null) return;
			for (layer in sym.timeline.getList())
			{
				if (layer == null) continue;
				var ltype:String = (layer.type != null) ? layer.type.getName() : '';
				if (ltype == 'Clipper' || ltype == 'Clipped' || layer._clipper != null)
				{
					layer._clipper = null;
					layer.type = LayerType.Normal;
					layer._correctClip = true;
					layer.visible = false;
				}
			}
		};
		@:privateAccess
		if (spr.anim.symbolDictionary != null)
		{
			for (sym in spr.anim.symbolDictionary)
				clearSym(sym);
		}
		clearSym(spr.anim.curSymbol);
	}
	#end

	function initPostStage()
	{
		if (postInitialized) return;
		postInitialized = true;

		if (dad != null)
		{
			dad.scrollFactor.set(0.97, 0.97);
			if (characterShader != null) dad.shader = characterShader;
		}
		if (gf != null)
		{
			gf.scrollFactor.set(0.95, 0.95);
			if (characterShader != null) gf.shader = characterShader;
		}
		if (boyfriend != null)
		{
			boyfriend.scrollFactor.set(0.99, 0.99);
			if (characterShader != null) boyfriend.shader = characterShader;
			#if flxanimate
			if (boyfriend.isAnimateAtlas && boyfriend.atlas != null && boyfriend.atlas.width <= 0)
			{
				boyfriend.atlas.width = 590.84;
				boyfriend.atlas.height = 683.15;
			}
			#end
		}

		#if flxanimate
		lipDad = createLipsyncAtlas(false, 1.0, true);

		lipBf = createLipsyncAtlas(false, 1.0, true);
		sserafimBf = new FlxAnimate(1249.5, 319.7);
		sserafimBf.showPivot = false;
		Paths.loadAnimateAtlas(sserafimBf, 'cutscene/bfGetUp');
		if (sserafimBf.anim != null && sserafimBf.anim.curSymbol != null)
		{
			sserafimBf.anim.addByFrameLabel('static', 'static', 24, false);
			sserafimBf.anim.addByFrameLabel('getup', 'getup', 24, false);
		}
		sserafimBf.antialiasing = ClientPrefs.data.antialiasing;
		sserafimBf.scrollFactor.set(0.99, 0.99);
		if (characterShader != null) sserafimBf.shader = characterShader;
		sserafimBf.visible = false;

		yunjinIntroSpr = new FlxSprite(-1033.0, -190.0);
		var yunIntroFrames = Paths.getSparrowAtlas('cutscene/yunjinIntro');
		if (yunIntroFrames != null)
		{
			yunjinIntroSpr.frames = yunIntroFrames;
			yunjinIntroSpr.animation.addByPrefix('doorclosed', 'doorclosed', 24, false);
			yunjinIntroSpr.animation.addByPrefix('kick1', 'kick1', 24, false);
			yunjinIntroSpr.animation.addByPrefix('kick2', 'kick2', 24, false);
		}
		else
			yunjinIntroSpr.makeGraphic(2, 2, 0x00000000);
		yunjinIntroSpr.antialiasing = ClientPrefs.data.antialiasing;
		yunjinIntroSpr.scrollFactor.set(0.95, 0.95);
		yunjinIntroSpr.active = false;
		if (characterShader != null) yunjinIntroSpr.shader = characterShader;
		#end

		yunjin = new Character(0, 0, 'sserafim-yunjin', false);
		yunjin.setPosition(-621 + yunjin.positionArray[0], 154 + yunjin.positionArray[1]);
		yunjin.scrollFactor.set(0.95, 0.95);
		yunjin.danceEveryNumBeats = 0;
		yunjin.playAnim('doorclosed', true);
		if (characterShader != null) yunjin.shader = characterShader;
		add(yunjin);
		#if flxanimate
		if (yunjin.isAnimateAtlas) hideClipperLayers(yunjin.atlas);
		if (gf != null && gf.isAnimateAtlas) hideClipperLayers(gf.atlas);
		lipYunjin = createLipsyncAtlas(true);
		#end

		chaewon = new Character(0, 0, 'sserafim-chaewon', false);
		chaewon.setPosition(687 + chaewon.positionArray[0], 98 + chaewon.positionArray[1]);
		chaewon.scrollFactor.set(0.95, 0.95);
		if (characterShader != null) chaewon.shader = characterShader;
		add(chaewon);
		#if flxanimate
		lipChaewon = createLipsyncAtlas(false, 1.0);
		#end

		eunchae = new Character(0, 0, 'sserafim-eunchae', false);
		eunchae.setPosition(770 + eunchae.positionArray[0], 675 + eunchae.positionArray[1]);
		eunchae.scrollFactor.set(0.97, 0.97);
		if (characterShader != null) eunchae.shader = characterShader;
		add(eunchae);
		#if flxanimate
		lipEunchae = createLipsyncAtlas(false);

		// values copied 1:1 from official scripts/characters/sserafim-*.hxc LIP_SYNC_OFFSETS
		lipConfigs = [
			{char: dad, lip: lipDad, idx: 1, sym: 'mouth default', yun: false, cur: [5, 4, -13], splitSym: null, splitIdx: 0,
				offs: lipOffs([['idle', 5, 4, -13], ['singUP', 7, 2, -14], ['singRIGHT', 7, 2, -13], ['singDOWN', 4, 6, -12], ['singLEFT', 5, 4, -14],
					['singUPmiss', 7, 2, -14], ['singRIGHTmiss', 7, 2, -13], ['singDOWNmiss', 4, 6, -12], ['singLEFTmiss', 5, 4, -14]])},
			{char: boyfriend, lip: lipBf, idx: 4, sym: 'mouth edit', yun: false, cur: [7, 2, -14], splitSym: null, splitIdx: 0,
				offs: lipOffs([['idle', 7, 2, -14], ['singUP', 8, 1, -15], ['singRIGHT', 7, 2, -15], ['singDOWN', 6, 3, -15], ['singLEFT', 7, 2, -14],
					['singUP-joint', 10, -1, -14], ['singRIGHT-joint', 6, 3, -15], ['singDOWN-joint', 5, 5, -15], ['singLEFT-joint', 7, 2, -16],
					['singUPmiss', 8, 1, -15], ['singRIGHTmiss', 7, 2, -15], ['singDOWNmiss', 6, 3, -15], ['singLEFTmiss', 7, 2, -14],
					['singUPmiss-joint', 10, -1, -14], ['singRIGHTmiss-joint', 6, 3, -15], ['singDOWNmiss-joint', 5, 5, -15], ['singLEFTmiss-joint', 7, 2, -16],
					['singUP-bf1', 7, 2, -14], ['singRIGHT-bf1', 7, 2, -14], ['singDOWN-bf1', 7, 2, -14], ['singLEFT-bf1', 7, 2, -14],
					['singUP-bf2', 7, 2, -14], ['singRIGHT-bf2', 7, 2, -14], ['singDOWN-bf2', 7, 2, -14], ['singLEFT-bf2', 7, 2, -14],
					['singUPmiss-bf2', 7, 2, -14], ['singRIGHTmiss-bf2', 7, 2, -14], ['singDOWNmiss-bf2', 7, 2, -14], ['singLEFTmiss-bf2', 7, 2, -14]])},
			{char: yunjin, lip: lipYunjin, idx: 0, sym: 'mouth yunjin', yun: true, cur: [8, 6, 23], splitSym: null, splitIdx: 0,
				offs: lipOffs([['idle', 8, 6, 23], ['singUP', 6, 8, 22], ['singRIGHT', 6, 8, 23], ['singDOWN', 8, 6, 23], ['singLEFT', 6, 8, 23],
					['singUPmiss', 6, 8, 22], ['singRIGHTmiss', 6, 8, 23], ['singDOWNmiss', 8, 6, 23], ['singLEFTmiss', 6, 8, 23]])},
			{char: chaewon, lip: lipChaewon, idx: 2, sym: 'mouth default', yun: false, cur: [41, 3, -166], splitSym: null, splitIdx: 0,
				offs: lipOffs([['idle', 41, 3, -166], ['singUP', 38, 0, -168], ['singRIGHT', 39, 1, -165], ['singDOWN', 41, 3, -167], ['singLEFT', 40, 2, -165],
					['singUPmiss', 38, 0, -168], ['singRIGHTmiss', 39, 1, -165], ['singDOWNmiss', 41, 3, -167], ['singLEFTmiss', 40, 2, -165]])},
			{char: eunchae, lip: lipEunchae, idx: 3, sym: 'mouth default', yun: false, cur: [43, 6, -168], splitSym: null, splitIdx: 0,
				offs: lipOffs([['idle', 43, 6, -168], ['singUP', 45, 10, -166], ['singRIGHT', 42, 5, -166], ['singDOWN', 41, 3, -168], ['singLEFT', 43, 6, -169],
					['singUPmiss', 45, 10, -166], ['singRIGHTmiss', 42, 5, -166], ['singDOWNmiss', 41, 3, -168], ['singLEFTmiss', 43, 6, -169]])}
		];
		for (cfg in lipConfigs)
		{
			if (cfg.char != null && cfg.char.isAnimateAtlas && cfg.char.atlas != null && cfg.char.atlas.anim != null && cfg.char.atlas.anim.metadata != null)
				cfg.char.atlas.anim.metadata.showHiddenLayers = false;
			if (cfg.lip != null)
				cfg.lip.onSyncBeforeDraw = function() syncLipOverlay(cfg);
		}
		attachCharRenderPasses(dadGroup, lipConfigs[0], null);
		attachCharRenderPasses(boyfriendGroup, lipConfigs[1], sserafimBf);
		attachCharRenderPasses(yunjin, lipConfigs[2], null);
		attachCharRenderPasses(chaewon, lipConfigs[3], null);
		attachCharRenderPasses(eunchae, lipConfigs[4], null);
		#end

		frontStool = new FlxSprite(-280, 818).loadGraphic(Paths.image('front-stool'));
		frontStool.antialiasing = ClientPrefs.data.antialiasing;
		frontStool.scrollFactor.set(1.0, 1.0);
		if (stageShader != null) frontStool.shader = stageShader;
		add(frontStool);

		dust1 = new FlxBackdrop(Paths.image('dust/dustMid'), FlxAxes.X);
		dust1.setPosition(-650, -200);
		dust1.scrollFactor.set(1.1, 1.1);
		dust1.scale.set(1.5, 1.5);
		dust1.alpha = 0.8;
		dust1.velocity.x = 350;
		dust1.color = 0xFF98847D;
		add(dust1);

		dust2 = new FlxBackdrop(Paths.image('dust/dustBack'), FlxAxes.X);
		dust2.setPosition(-650, -250);
		dust2.scrollFactor.set(1.15, 1.15);
		dust2.scale.set(1.5, 1.5);
		dust2.alpha = 0.9;
		dust2.velocity.x = -300;
		dust2.color = 0xFF8B6C63;
		add(dust2);

		dust3 = new FlxBackdrop(Paths.image('dust/dustMid'), FlxAxes.X);
		dust3.setPosition(-650, -400);
		dust3.scrollFactor.set(1.2, 1.2);
		dust3.scale.set(2.0, 2.0);
		dust3.alpha = 0.8;
		dust3.velocity.x = -200;
		dust3.color = 0xFF6E645C;
		add(dust3);

		dust4 = new FlxBackdrop(Paths.image('dust/dustBack'), FlxAxes.X);
		dust4.setPosition(-650, -1300);
		dust4.scrollFactor.set(1.25, 1.25);
		dust4.scale.set(3.5, 3.5);
		dust4.alpha = 0.9;
		dust4.velocity.x = -150;
		dust4.color = 0xFF886A60;
		add(dust4);

		solidCover = new FlxSprite(-5000, -3000).makeGraphic(1, 1, FlxColor.BLACK);
		solidCover.scale.set(10000, 10000);
		solidCover.updateHitbox();
		solidCover.scrollFactor.set(0, 0);
		solidCover.alpha = 0.0;
		add(solidCover);

		SEEYOU1 = new FlxSprite().loadGraphic(Paths.image('end/end1'));
		SEEYOU1.antialiasing = ClientPrefs.data.antialiasing;
		SEEYOU1.scale.set(0.67, 0.67);
		SEEYOU1.updateHitbox();
		SEEYOU1.setPosition((camOther.width - SEEYOU1.width) * 0.5, (camOther.height - SEEYOU1.height) * 0.5);
		SEEYOU1.scrollFactor.set();
		SEEYOU1.cameras = [camOther];
		SEEYOU1.visible = false;
		add(SEEYOU1);

		SEEYOU2 = new FlxSprite().loadGraphic(Paths.image('end/end2'));
		SEEYOU2.antialiasing = ClientPrefs.data.antialiasing;
		SEEYOU2.scale.set(0.67, 0.67);
		SEEYOU2.updateHitbox();
		SEEYOU2.setPosition(camOther.width - 40 - SEEYOU2.width, camOther.height - 40 - SEEYOU2.height);
		SEEYOU2.scrollFactor.set();
		SEEYOU2.cameras = [camOther];
		SEEYOU2.visible = false;
		add(SEEYOU2);

		setGirlsVisible(baseVisible);
		isSinging = baseSinging.copy();
		if (gf != null) gf.visible = false;
		if (PlayState.instance != null && PlayState.instance.iconP2 != null) PlayState.instance.iconP2.visible = false;

		prepareSongNotes();
	}

	override public function createPost()
	{
		initPostStage();
		if (onPlayState && PlayState.instance != null)
		{
			// official funkin removes comboPopUps in spaghetti so ratings/numbers do not block characters
			PlayState.instance.showRating = false;
			PlayState.instance.showCombo = false;
			PlayState.instance.showComboNum = false;
			if (PlayState.instance.comboGroup != null)
				PlayState.instance.comboGroup.visible = false;
		}
		if (seenCutscene || PlayState.chartingMode || (onPlayState && PlayState.instance != null && PlayState.instance.isOnlineMatch()))
		{
			if (!inCutscene)
			{
				playCutsceneFromRestart();
			}
		}
	}

	function prepareSongNotes()
	{
		if (unspawnNotes == null) return;
		for (n in unspawnNotes)
		{
			if (n == null) continue;
			n.noAnimation = true;
			n.noMissAnimation = true;
			switch (n.noteType)
			{
				case 'non_scoreable':
					n.ignoreNote = true;
				case 'sakura-joint':
					n.animSuffix = '-joint';
				case 'sakura-bf1':
					n.animSuffix = '-bf1';
				case 'sakura-bf2':
					n.animSuffix = '-bf2';
			}
		}
	}

	function hideOpponentStrumsIfNeeded()
	{
		if (PlayState.instance == null || PlayState.instance.opponentStrums == null) return;
		if (!PlayState.instance.isVSliceMobile())
		{
			for (strum in PlayState.instance.opponentStrums.members)
			{
				if (strum != null)
					strum.visible = false;
			}
		}
	}

	static function startManagedTimer(list:Array<FlxTimer>, time:Float, fn:FlxTimer->Void)
	{
		var t = new FlxTimer().start(time, fn);
		list.push(t);
	}

	static function clearTimerList(list:Array<FlxTimer>)
	{
		if (list == null) return;
		for (t in list)
			if (t != null) t.cancel();
		list.resize(0);
	}

	static function setTimerListActive(list:Array<FlxTimer>, activeVal:Bool)
	{
		if (list == null) return;
		for (t in list)
			if (t != null && !t.finished) t.active = activeVal;
	}

	function setGirlsVisible(visibleArray:Array<Bool>)
	{
		if (visibleArray == null || visibleArray.length < 5) return;
		if (yunjin != null) yunjin.visible = visibleArray[0];
		if (dad != null) dad.visible = visibleArray[1];
		if (chaewon != null) chaewon.visible = visibleArray[2];
		if (eunchae != null) eunchae.visible = visibleArray[3];
		if (boyfriend != null) boyfriend.visible = visibleArray[4];
	}

	function setGirlsSinging(singingArray:Array<Bool>)
	{
		if (singingArray == null) return;
		for (i in 0...6)
			isSinging[i] = (i < singingArray.length) ? singingArray[i] : false;
	}

	function setCoverVisible(vis:Bool)
	{
		if (solidCover != null)
			solidCover.alpha = vis ? 1.0 : 0.0;
	}

	function setDarkenAmt(darkAmt:Float, duration:Float)
	{
		if (characterShader != null)
		{
			FlxTween.cancelTweensOf(characterShader);
			if (duration <= 0) characterShader.darkenAmount = darkAmt;
			else FlxTween.tween(characterShader, {darkenAmount: darkAmt}, duration, {ease: FlxEase.sineInOut});
		}
		if (stageShader != null)
		{
			FlxTween.cancelTweensOf(stageShader);
			if (duration <= 0) stageShader.darkenAmount = darkAmt;
			else FlxTween.tween(stageShader, {darkenAmount: darkAmt}, duration, {ease: FlxEase.sineInOut});
		}
	}

	function flashTruckLights(amount:Float, duration:Float)
	{
		if (truckLight1 == null || truckLight2 == null) return;
		FlxTween.cancelTweensOf(truckLight1);
		FlxTween.cancelTweensOf(truckLight2);

		truckLight1.alpha = amount;
		truckLight2.alpha = amount;
		if (characterShader != null) characterShader.truckLightStrength = amount;
		if (stageShader != null) stageShader.truckLightStrength = amount;

		FlxTween.tween(truckLight1, {alpha: 0}, duration, {
			ease: FlxEase.cubeInOut,
			onUpdate: function(_)
			{
				if (characterShader != null) characterShader.truckLightStrength = truckLight1.alpha;
				if (stageShader != null) stageShader.truckLightStrength = truckLight1.alpha;
			},
			onComplete: function(_)
			{
				if (characterShader != null) characterShader.truckLightStrength = 0;
				if (stageShader != null) stageShader.truckLightStrength = 0;
			}
		});
		FlxTween.tween(truckLight2, {alpha: 0}, duration, {ease: FlxEase.cubeInOut});
	}

	function setLightState(enabled:Bool = false, ?colors:Array<Dynamic>, ?durations:Array<Dynamic>, ?intensities:Array<Dynamic>)
	{
		lightsEnabled = enabled;
		if (colors == null || durations == null || intensities == null) return;
		lightsColors = [];
		for (c in colors)
		{
			var col:Null<FlxColor> = Std.isOfType(c, Int) ? (cast c : Int) : CoolUtil.parseFlxColorSafe(Std.string(c));
			lightsColors.push(col != null ? col : FlxColor.WHITE);
		}
		lightsDurations = [for (d in durations) Std.parseFloat(Std.string(d))];
		lightsIntensities = [for (v in intensities) Std.parseFloat(Std.string(v))];
	}

	function flashBackLight(amount:Float, duration:Float, color:FlxColor)
	{
		if (backLightColor == null || backLightWhite == null) return;
		FlxTween.cancelTweensOf(backLightColor);
		FlxTween.cancelTweensOf(backLightWhite);

		backLightColor.color = color;
		backLightColor.alpha = amount * 0.8;
		backLightWhite.alpha = amount * 0.7;

		if (characterShader != null)
		{
			characterShader.pulseLightColor = color;
			characterShader.pulseLightStrength = backLightColor.alpha;
		}
		if (stageShader != null)
		{
			stageShader.pulseLightColor = color;
			stageShader.pulseLightStrength = backLightColor.alpha;
		}

		FlxTween.tween(backLightColor, {alpha: 0}, duration, {
			ease: FlxEase.cubeInOut,
			onUpdate: function(_)
			{
				if (characterShader != null) characterShader.pulseLightStrength = backLightColor.alpha;
				if (stageShader != null) stageShader.pulseLightStrength = backLightColor.alpha;
			},
			onComplete: function(_)
			{
				if (characterShader != null) characterShader.pulseLightStrength = 0;
				if (stageShader != null) stageShader.pulseLightStrength = 0;
			}
		});
		FlxTween.tween(backLightWhite, {alpha: 0}, duration, {ease: FlxEase.cubeInOut});
	}

	function setCutsceneVisibility(cutActive:Bool)
	{
		if (cutActive)
			setGirlsVisible([false, false, false, false, false]);
		else
			setGirlsVisible(baseVisible);

		if (truck != null) truck.visible = !cutActive;
		if (truckDoor != null) truckDoor.visible = false;
		if (backTables != null) backTables.visible = !cutActive;
		if (backStools != null) backStools.visible = !cutActive;
		if (frontStool != null) frontStool.visible = !cutActive;
		hideDust(!cutActive);

		if (perspectiveFloor != null)
		{
			perspectiveFloor.loadGraphic(Paths.image(cutActive ? 'cutscene/floor-cutscene' : 'floor'));
			perspectiveFloor.updateSkew(camGame);
		}

		if (backTablesCutscene != null) backTablesCutscene.visible = cutActive;
		if (burgerCutscene != null) burgerCutscene.visible = cutActive;
		if (gf != null)
		{
			gf.visible = false;
			gf.alpha = 1.0;
		}
		yunjinIntroSuppressed = false;

		#if flxanimate
		if (sserafimCutscene != null) sserafimCutscene.visible = cutActive;
		#end
	}

	function hideDust(vis:Bool)
	{
		if (dust1 == null) return;
		dust1.visible = vis;
		dust2.visible = vis;
		dust3.visible = vis;
		dust4.visible = vis;
	}

	function resetClear()
	{
		if (yunjin != null)
		{
			yunjin.specialAnim = false;
			yunjin.danceEveryNumBeats = 0;
			yunjin.playAnim('doorclosed', true);
		}
		if (truckDoor != null) truckDoor.visible = false;

		if (stageShader != null) FlxTween.cancelTweensOf(stageShader);
		if (characterShader != null) FlxTween.cancelTweensOf(characterShader);
		for (d in [dust1, dust2, dust3, dust4])
		{
			if (d == null) continue;
			FlxTween.cancelTweensOf(d);
			FlxTween.cancelTweensOf(d.velocity);
		}

		if (stageShader != null) stageShader.setAdjustColor(-24, 6, -26, -74);
		if (characterShader != null) characterShader.setAdjustColor(-24, 6, -26, -74);

		if (dust1 != null) { dust1.setPosition(-650, -400); dust1.velocity.x = 350; dust1.alpha = 1; }
		if (dust2 != null) { dust2.setPosition(-650, -450); dust2.velocity.x = -300; dust2.alpha = 1; }
		if (dust3 != null) { dust3.setPosition(-650, -600); dust3.velocity.x = -200; dust3.alpha = 1; }
		if (dust4 != null) { dust4.setPosition(-650, -1500); dust4.velocity.x = -150; dust4.alpha = 1; }
	}

	function startClear()
	{
		if (stageShader != null)
		{
			FlxTween.tween(stageShader, {
				baseBrightness: 0,
				baseHue: 0,
				baseContrast: 0,
				baseSaturation: 0
			}, 24.0, {ease: FlxEase.sineOut});
		}
		if (characterShader != null)
		{
			FlxTween.tween(characterShader, {
				baseBrightness: 0,
				baseHue: 0,
				baseContrast: 0,
				baseSaturation: 0
			}, 24.0, {ease: FlxEase.sineOut});
		}

		if (dust1 != null)
		{
			FlxTween.tween(dust1, {alpha: 0, y: dust1.y + 100}, 20.0, {ease: FlxEase.sineOut});
			FlxTween.tween(dust1.velocity, {x: 0}, 20.0, {ease: FlxEase.sineOut});
		}
		if (dust2 != null)
		{
			FlxTween.tween(dust2, {alpha: 0, y: dust2.y + 200}, 16.0, {ease: FlxEase.sineOut});
			FlxTween.tween(dust2.velocity, {x: 0}, 16.0, {ease: FlxEase.sineOut});
		}
		if (dust3 != null)
		{
			FlxTween.tween(dust3, {alpha: 0, y: dust3.y + 150}, 24.0, {ease: FlxEase.sineOut});
			FlxTween.tween(dust3.velocity, {x: 0}, 24.0, {ease: FlxEase.sineOut});
		}
		if (dust4 != null)
		{
			FlxTween.tween(dust4, {alpha: 0, y: dust4.y + 100}, 16.0, {ease: FlxEase.sineOut});
			FlxTween.tween(dust4.velocity, {x: 0}, 16.0, {ease: FlxEase.sineOut});
		}
	}

	// cutscene logic
	function startIntroCutscene()
	{
		initPostStage();
		PlayState.seenCutscene = true;

		inCutscene = true;
		canPause = false;
		camHUD.visible = false;
		setCutsceneVisibility(true);

		cutsceneSkipped = false;
		canSkipCutscene = false;
		requireCutsceneTouchRelease = true;
		cutsceneGraceTimer = 0.25;

		skipText = new FlxText(0, 0, 0, #if mobile 'Tap to Skip' #else 'Press ACCEPT to Skip' #end, 28);
		skipText.setFormat(Paths.font('vcr.ttf'), 34, 0xFFFFFFFF, RIGHT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
		skipText.borderSize = 2;
		skipText.scrollFactor.set();
		skipText.setPosition(camOther.width - skipText.width - 36, camOther.height - 64);
		skipText.alpha = 0;
		skipText.cameras = [camOther];
		add(skipText);

		clearTimerList(cutsceneTimers);

		#if flxanimate
		if (sserafimCutscene != null && sserafimCutscene.anim != null && sserafimCutscene.anim.stageInstance != null)
		{
			sserafimCutscene.anim.curInstance = sserafimCutscene.anim.stageInstance;
			sserafimCutscene.anim.play('', true, false, 0);
		}
		#end

		tweenCameraZoom(0.5, 0, true);
		tweenCameraToPosition(660, -200, 0);

		camGame.fade(0xFF000000, 3, true, null, true);

		startManagedTimer(cutsceneTimers, 20.0 / 24.0, function(_)
		{
			var snd = Paths.sound('cutscene/startCutscene');
			if (snd != null)
			{
				cutsceneSound = new FlxSound().loadEmbedded(snd, false, true);
				FlxG.sound.list.add(cutsceneSound);
				cutsceneSound.play(true);
			}
		});

		tweenCameraZoom(0.7, 3, true, FlxEase.circOut);
		tweenCameraToPosition(660, 300, 3, FlxEase.circOut);

		startManagedTimer(cutsceneTimers, 245.0 / 24.0, function(_) setDarkenAmt(0.2, 0.01));
		startManagedTimer(cutsceneTimers, 251.0 / 24.0, function(_) setDarkenAmt(0, 0.8));

		startManagedTimer(cutsceneTimers, 406.0 / 24.0, function(_) setDarkenAmt(0.2, 0.01));
		startManagedTimer(cutsceneTimers, 411.0 / 24.0, function(_) setDarkenAmt(0, 0.8));

		startManagedTimer(cutsceneTimers, 499.0 / 24.0, function(_)
		{
			cutsceneSkipped = true;
			canSkipCutscene = false;
			if (skipText != null)
			{
				FlxTween.tween(skipText, {alpha: 0}, 0.5, {
					ease: FlxEase.quadIn,
					onComplete: function(_) if (skipText != null) skipText.visible = false
				});
			}

			if (stageShader != null) FlxTween.cancelTweensOf(stageShader);
			if (characterShader != null) FlxTween.cancelTweensOf(characterShader);

			if (stageShader != null)
			{
				FlxTween.tween(stageShader, {
					baseBrightness: 55,
					baseHue: 0,
					baseContrast: -30,
					baseSaturation: 0
				}, 49.0 / 24.0, {ease: FlxEase.sineOut});
			}
			if (characterShader != null)
			{
				FlxTween.tween(characterShader, {
					baseBrightness: 55,
					baseHue: 0,
					baseContrast: -30,
					baseSaturation: 0
				}, 49.0 / 24.0, {ease: FlxEase.sineOut});
			}
		});

		startManagedTimer(cutsceneTimers, 548.0 / 24.0, function(_)
		{
			if (stageShader != null) FlxTween.cancelTweensOf(stageShader);
			if (characterShader != null) FlxTween.cancelTweensOf(characterShader);

			if (stageShader != null)
			{
				FlxTween.tween(stageShader, {
					baseBrightness: 66,
					baseHue: 10,
					baseContrast: -17,
					baseSaturation: 0
				}, 15.0 / 24.0, {ease: FlxEase.expoIn});
			}
			if (characterShader != null)
			{
				FlxTween.tween(characterShader, {
					baseBrightness: 66,
					baseHue: 10,
					baseContrast: -17,
					baseSaturation: 0
				}, 15.0 / 24.0, {ease: FlxEase.expoIn});
			}
		});

		startManagedTimer(cutsceneTimers, 563.0 / 24.0, function(_)
		{
			if (stageShader != null)
			{
				FlxTween.cancelTweensOf(stageShader);
				stageShader.setAdjustColor(0, 0, 0, 0);
			}
			if (characterShader != null)
			{
				FlxTween.cancelTweensOf(characterShader);
				characterShader.setAdjustColor(0, 0, 0, 0);
			}
			camGame.fade(0xFFFFFFFF, 30.0 / 24.0, true, null, true);
			setCoverVisible(true);
			setCutsceneVisibility(false);
		});

		startManagedTimer(cutsceneTimers, 650.0 / 24.0, function(_)
		{
			tweenCameraZoom(0.7, 0, true);
			tweenCameraZoom(0.55, 3, true, FlxEase.circOut);
			tweenCameraToPosition(1070, 470, 0);

			resetClear();
			if (solidCover != null) FlxTween.tween(solidCover, {alpha: 0}, 3, {ease: FlxEase.sineOut});

			#if flxanimate
			if (sserafimGf != null)
			{
				sserafimGf.visible = true;
				if (sserafimGf.anim != null) sserafimGf.anim.play('static', true);
			}
			if (sserafimGfBody != null)
			{
				sserafimGfBody.visible = true;
				sserafimGfBody.animation.play('static', true);
			}
			if (sserafimBf != null)
			{
				sserafimBf.visible = true;
				if (sserafimBf.anim != null) sserafimBf.anim.play('static', true);
			}
			#end
		});

		startManagedTimer(cutsceneTimers, 710.0 / 24.0, function(_)
		{
			#if flxanimate
			if (sserafimGf != null && sserafimGf.anim != null) sserafimGf.anim.play('getup', true);
			if (sserafimGfBody != null) sserafimGfBody.animation.play('getup', true);
			if (sserafimBf != null && sserafimBf.anim != null) sserafimBf.anim.play('getup', true);
			#end
		});

		startManagedTimer(cutsceneTimers, 730.0 / 24.0, function(_)
		{
			finishIntroCutscene();
		});
	}

	function finishIntroCutscene()
	{
		inCutscene = false;
		canPause = true;
		camHUD.visible = !ClientPrefs.data.hideHud;
		if (skipText != null) skipText.visible = false;
		cutsceneSkipped = true;
		hideOpponentStrumsIfNeeded();
		startCountdown();
	}

	function skipCutscene()
	{
		if (cutsceneSkipped) return;
		cutsceneSkipped = true;
		canSkipCutscene = false;

		camOther.fade(0xFF000000, 0.5, false, null, true);
		if (cutsceneSound != null && cutsceneSound.playing)
			cutsceneSound.fadeOut(0.5, 0);

		new FlxTimer().start(0.5, function(_)
		{
			camOther.fade(0xFF000000, 0.5, true, null, true);
			clearTimerList(cutsceneTimers);
			if (cutsceneSound != null)
			{
				cutsceneSound.stop();
				cutsceneSound = null;
			}
			if (solidCover != null)
			{
				FlxTween.cancelTweensOf(solidCover);
				solidCover.alpha = 0;
			}

			if (PlayState.instance != null) PlayState.instance.isCameraOnForcedPos = true;
			finishIntroCutscene();
			playCutsceneFromRestart();
		});
	}

	function playCutsceneFromRestart()
	{
		setCutsceneVisibility(false);
		resetClear();

		tweenCameraZoom(0.55, 1, true, FlxEase.circOut);
		tweenCameraToPosition(1070, 470, 1, FlxEase.circOut);

		#if flxanimate
		if (sserafimGf != null)
		{
			sserafimGf.visible = true;
			if (sserafimGf.anim != null) sserafimGf.anim.play('getup', true, false, 23);
		}
		if (sserafimGfBody != null)
		{
			sserafimGfBody.visible = true;
			sserafimGfBody.animation.play('getup', true, false, 23);
		}
		if (sserafimBf != null)
		{
			sserafimBf.visible = true;
			if (sserafimBf.anim != null) sserafimBf.anim.play('getup', true, false, 23);
		}
		#end
	}

	function endStuff()
	{
		if (endTriggered) return;
		endTriggered = true;
		endFinished = false;

		clearTimerList(endTimers);

		var s1 = Paths.sound('cutscene/end1');
		if (s1 != null)
		{
			endSound = new FlxSound().loadEmbedded(s1, false, true);
			FlxG.sound.list.add(endSound);
			endSound.play(true);
		}

		startManagedTimer(endTimers, 0.05, function(_)
		{
			if (SEEYOU1 != null) SEEYOU1.visible = true;
			setCoverVisible(true);
			camHUD.visible = false;
			inCutscene = true;
			canPause = false;
		});

		startManagedTimer(endTimers, 4.0, function(_)
		{
			if (SEEYOU1 != null) SEEYOU1.visible = false;
			if (SEEYOU2 != null) SEEYOU2.visible = true;
			var s2 = Paths.sound('cutscene/end2');
			if (s2 != null)
			{
				endSound = new FlxSound().loadEmbedded(s2, false, true);
				FlxG.sound.list.add(endSound);
				endSound.play(true);
			}
		});

		startManagedTimer(endTimers, 8.0, function(_)
		{
			if (SEEYOU1 != null) SEEYOU1.visible = false;
			if (SEEYOU2 != null) SEEYOU2.visible = false;
		});

		startManagedTimer(endTimers, 9.0, function(_)
		{
			endFinished = true;
			endSong();
		});
	}

	function handleEndSongCallback()
	{
		if (endTriggered && !endFinished)
			return;
		setEndCallback(null);
		endSong();
	}

	// camera helpers
	function cancelCameraFollowTween()
	{
		if (camFollowTween != null)
		{
			camFollowTween.cancel();
			camFollowTween = null;
		}
	}

	function cancelCameraZoomTween()
	{
		if (camZoomTween != null)
		{
			camZoomTween.cancel();
			camZoomTween = null;
		}
	}

	function tweenCameraToPosition(targetX:Float, targetY:Float, duration:Float = 0, ?easeFn:Float->Float, forced:Bool = true)
	{
		cancelCameraFollowTween();
		if (PlayState.instance != null) PlayState.instance.isCameraOnForcedPos = forced;
		if (camFollow == null) return;
		camFollow.setPosition(targetX, targetY);

		if (duration <= 0)
		{
			FlxG.camera.target = camFollow;
			FlxG.camera.snapToTarget();
			return;
		}

		FlxG.camera.target = null;
		var rate:Float = (PlayState.instance != null && PlayState.instance.playbackRate > 0) ? PlayState.instance.playbackRate : 1.0;
		var adjDur = duration / rate;
		var destX = targetX - FlxG.camera.width * 0.5;
		var destY = targetY - FlxG.camera.height * 0.5;

		camFollowTween = FlxTween.tween(FlxG.camera.scroll, {x: destX, y: destY}, adjDur, {
			ease: easeFn != null ? easeFn : FlxEase.linear,
			onComplete: function(_)
			{
				camFollowTween = null;
				FlxG.camera.target = camFollow;
			}
		});
	}

	function tweenCameraZoom(zoom:Float, duration:Float = 0, direct:Bool = false, ?easeFn:Float->Float)
	{
		cancelCameraZoomTween();
		var targetZoom:Float = zoom * (direct ? 1.0 : STAGE_DEFAULT_ZOOM);
		if (duration <= 0)
		{
			zoomHelper.val = targetZoom;
			defaultCamZoom = targetZoom;
			FlxG.camera.zoom = targetZoom;
			return;
		}

		var rate:Float = (PlayState.instance != null && PlayState.instance.playbackRate > 0) ? PlayState.instance.playbackRate : 1.0;
		var adjDur = duration / rate;
		zoomHelper.val = defaultCamZoom;
		var lastBase:Float = zoomHelper.val;

		camZoomTween = FlxTween.tween(zoomHelper, {val: targetZoom}, adjDur, {
			ease: easeFn != null ? easeFn : FlxEase.linear,
			onUpdate: function(_)
			{
				var bopDelta = Math.max(0.0, FlxG.camera.zoom - lastBase);
				lastBase = zoomHelper.val;
				defaultCamZoom = zoomHelper.val;
				FlxG.camera.zoom = zoomHelper.val + bopDelta;
			},
			onComplete: function(_)
			{
				camZoomTween = null;
				defaultCamZoom = targetZoom;
			}
		});
	}

	static function resolveEase(easeName:String, easeDir:String):Float->Float
	{
		if (easeName == null) return FlxEase.linear;
		var e = easeName.toLowerCase();
		var d:String = (easeDir != null) ? easeDir.toLowerCase() : 'out';
		switch (e)
		{
			case 'linear': return FlxEase.linear;
			case 'quad': return switch (d) { case 'in': FlxEase.quadIn; case 'inout': FlxEase.quadInOut; default: FlxEase.quadOut; };
			case 'cube', 'cubic': return switch (d) { case 'in': FlxEase.cubeIn; case 'inout': FlxEase.cubeInOut; default: FlxEase.cubeOut; };
			case 'quart': return switch (d) { case 'in': FlxEase.quartIn; case 'inout': FlxEase.quartInOut; default: FlxEase.quartOut; };
			case 'quint': return switch (d) { case 'in': FlxEase.quintIn; case 'inout': FlxEase.quintInOut; default: FlxEase.quintOut; };
			case 'sine': return switch (d) { case 'in': FlxEase.sineIn; case 'inout': FlxEase.sineInOut; default: FlxEase.sineOut; };
			case 'expo': return switch (d) { case 'in': FlxEase.expoIn; case 'inout': FlxEase.expoInOut; default: FlxEase.expoOut; };
			case 'circ': return switch (d) { case 'in': FlxEase.circIn; case 'inout': FlxEase.circInOut; default: FlxEase.circOut; };
			case 'elastic': return switch (d) { case 'in': FlxEase.elasticIn; case 'inout': FlxEase.elasticInOut; default: FlxEase.elasticOut; };
			case 'back': return switch (d) { case 'in': FlxEase.backIn; case 'inout': FlxEase.backInOut; default: FlxEase.backOut; };
			case 'bounce': return switch (d) { case 'in': FlxEase.bounceIn; case 'inout': FlxEase.bounceInOut; default: FlxEase.bounceOut; };
		}
		// combined name support (e.g. "expoOut", "sineInOut")
		switch (e)
		{
			case 'expoin': return FlxEase.expoIn;
			case 'expoout': return FlxEase.expoOut;
			case 'expoinout': return FlxEase.expoInOut;
			case 'quadin': return FlxEase.quadIn;
			case 'quadout': return FlxEase.quadOut;
			case 'quadinout': return FlxEase.quadInOut;
			case 'cubein', 'cubicin': return FlxEase.cubeIn;
			case 'cubeout', 'cubicout': return FlxEase.cubeOut;
			case 'cubeinout', 'cubicinout': return FlxEase.cubeInOut;
			case 'sinein': return FlxEase.sineIn;
			case 'sineout': return FlxEase.sineOut;
			case 'sineinout': return FlxEase.sineInOut;
			case 'circin': return FlxEase.circIn;
			case 'circout': return FlxEase.circOut;
			case 'circinout': return FlxEase.circInOut;
			default: return FlxEase.linear;
		}
	}

	function getCharacterFocusPoint(charIdx:Int):FlxPoint
	{
		return switch (charIdx)
		{
			case 0: FlxPoint.get(1430.0, 528.4); // sakura (bf)
			case 1: FlxPoint.get(220.0, 361.3);  // kazuha (dad)
			case 2: FlxPoint.get(938.5, 92.8);
			default: FlxPoint.get(0.0, 0.0);
		}
	}

	// gameplay hooks
	override public function onSongRetry()
	{
		cancelCameraFollowTween();
		cancelCameraZoomTween();
		clearTimerList(cutsceneTimers);
		clearTimerList(endTimers);
		if (cutsceneSound != null) { cutsceneSound.stop(); cutsceneSound = null; }
		if (endSound != null) { endSound.stop(); endSound = null; }
		if (kickSound != null) { kickSound.stop(); kickSound = null; }
		kickFrameWatched = false;

		if (SEEYOU1 != null) SEEYOU1.visible = false;
		if (SEEYOU2 != null) SEEYOU2.visible = false;
		endTriggered = false;
		endFinished = false;
		setEndCallback(handleEndSongCallback);

		isBeautiful = false;
		if (gf != null) gf.idleSuffix = '';
		setGirlsVisible(baseVisible);
		isSinging = baseSinging.copy();
		setLightState(false);

		setCoverVisible(false);
		if (truckLight1 != null) { FlxTween.cancelTweensOf(truckLight1); truckLight1.alpha = 0; }
		if (truckLight2 != null) { FlxTween.cancelTweensOf(truckLight2); truckLight2.alpha = 0; }
		if (backLightColor != null) { FlxTween.cancelTweensOf(backLightColor); backLightColor.alpha = 0; }
		if (backLightWhite != null) { FlxTween.cancelTweensOf(backLightWhite); backLightWhite.alpha = 0; }

		if (characterShader != null)
		{
			FlxTween.cancelTweensOf(characterShader);
			characterShader.darkenAmount = 0;
			characterShader.pulseLightStrength = 0;
			characterShader.truckLightStrength = 0;
		}
		if (stageShader != null)
		{
			FlxTween.cancelTweensOf(stageShader);
			stageShader.darkenAmount = 0;
			stageShader.pulseLightStrength = 0;
			stageShader.truckLightStrength = 0;
		}
		if (boyfriend != null && characterShader != null)
			boyfriend.shader = characterShader;

		if (PlayState.instance != null)
		{
			if (PlayState.instance.iconP1 != null) PlayState.instance.iconP1.changeIcon('bf');
			if (PlayState.instance.iconP2 != null)
			{
				PlayState.instance.iconP2.changeIcon('kazuha');
				PlayState.instance.iconP2.visible = false;
			}
			PlayState.instance.camZoomingMult = 0;
		}
		bopIntensity = 1.0;
		bopRate = 4;
		bopOffset = 0;

		camHUD.visible = !ClientPrefs.data.hideHud;
		hideOpponentStrumsIfNeeded();
		prepareSongNotes();
		playCutsceneFromRestart();
	}

	override public function openSubState(SubState:FlxSubState)
	{
		if (paused)
		{
			setTimerListActive(cutsceneTimers, false);
			setTimerListActive(endTimers, false);
			if (cutsceneSound != null && cutsceneSound.playing) cutsceneSound.pause();
			if (endSound != null && endSound.playing) endSound.pause();
		}
	}

	override public function closeSubState()
	{
		setTimerListActive(cutsceneTimers, true);
		setTimerListActive(endTimers, true);
		if (cutsceneSound != null && cutsceneSound.time > 0) cutsceneSound.resume();
		if (endSound != null && endSound.time > 0) endSound.resume();
	}

	override public function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		var data:Dynamic = null;
		if (value1 != null && value1.length > 0 && value1.charAt(0) == '{')
		{
			try { data = Json.parse(value1); } catch (_:Dynamic) { data = null; }
		}

		switch (eventName)
		{
			case 'FocusCamera':
				if (data != null)
				{
					var ch:Int = (data.char != null) ? Std.int(data.char) : 0;
					var ox:Float = (data.x != null) ? Std.parseFloat(Std.string(data.x)) : 0.0;
					var oy:Float = (data.y != null) ? Std.parseFloat(Std.string(data.y)) : 0.0;
					var durSteps:Float = (data.duration != null) ? Std.parseFloat(Std.string(data.duration)) : 4.0;
					var easeName:String = (data.ease != null) ? Std.string(data.ease) : 'CLASSIC';
					var easeDir:String = (data.easeDir != null) ? Std.string(data.easeDir) : 'Out';

					var targetPt:FlxPoint = getCharacterFocusPoint(ch);
					var tx:Float = (ch == -1) ? ox : (targetPt.x + ox);
					var ty:Float = (ch == -1) ? oy : (targetPt.y + oy);
					targetPt.put();

					var isForced = (ch == -1 || ox != 0 || oy != 0);
					if (PlayState.instance != null) PlayState.instance.isCameraOnForcedPos = isForced;

					if (easeName == 'CLASSIC')
					{
						cancelCameraFollowTween();
						FlxG.camera.target = camFollow;
						if (camFollow != null) camFollow.setPosition(tx, ty);
					}
					else if (easeName == 'INSTANT')
					{
						tweenCameraToPosition(tx, ty, 0, null, isForced);
					}
					else
					{
						var durSec = (Conductor.stepCrochet * durSteps) / 1000.0;
						tweenCameraToPosition(tx, ty, durSec, resolveEase(easeName, easeDir), isForced);
					}
				}

			case 'ZoomCamera':
				if (data != null && data.zoom != null)
				{
					var z:Float = Std.parseFloat(Std.string(data.zoom));
					var durSteps:Float = (data.duration != null) ? Std.parseFloat(Std.string(data.duration)) : 4.0;
					var modeStr:String = (data.mode != null) ? Std.string(data.mode) : 'direct';
					var easeName:String = (data.ease != null) ? Std.string(data.ease) : 'linear';
					var easeDir:String = (data.easeDir != null) ? Std.string(data.easeDir) : 'Out';

					var direct = (modeStr == 'direct');
					if (easeName == 'INSTANT')
						tweenCameraZoom(z, 0, direct);
					else
						tweenCameraZoom(z, (Conductor.stepCrochet * durSteps) / 1000.0, direct, resolveEase(easeName, easeDir));
				}

			case 'SetCameraBop':
				if (data != null)
				{
					bopIntensity = (data.intensity != null) ? Std.parseFloat(Std.string(data.intensity)) : 1.0;
					bopRate = (data.rate != null) ? Std.int(data.rate) : 4;
					bopOffset = (data.offset != null) ? Std.int(data.offset) : 0;
					if (PlayState.instance != null) PlayState.instance.camZoomingMult = 0;
				}

			case 'SetHealthIcon':
				if (data != null && data.id != null)
				{
					var chIdx:Int = (data.char != null) ? Std.int(data.char) : 1;
					var iconId = Std.string(data.id);
					if (PlayState.instance != null)
					{
						if (chIdx == 0 && PlayState.instance.iconP1 != null)
						{
							PlayState.instance.iconP1.changeIcon(iconId);
							if (data.flipX != null) PlayState.instance.iconP1.flipX = (data.flipX == true);
						}
						else if (chIdx == 1 && PlayState.instance.iconP2 != null)
						{
							PlayState.instance.iconP2.changeIcon(iconId);
							if (data.flipX != null) PlayState.instance.iconP2.flipX = (data.flipX == true);
						}
					}
				}

			case 'sserafimShow':
				if (data != null && Std.isOfType(data.visible, Array))
				{
					var arr:Array<Dynamic> = cast data.visible;
					setGirlsVisible([for (v in arr) v == true]);
				}

			case 'sserafimSing':
				if (data != null && Std.isOfType(data.singing, Array))
				{
					var arr:Array<Dynamic> = cast data.singing;
					setGirlsSinging([for (v in arr) v == true]);
				}

			case 'sserafimDark':
				if (data != null)
				{
					var amt:Float = (data.amount != null) ? Std.parseFloat(Std.string(data.amount)) : 0.0;
					var dur:Float = (data.duration != null) ? Std.parseFloat(Std.string(data.duration)) : 0.0;
					setDarkenAmt(amt, dur);
				}

			case 'sserafimLights':
				if (data != null)
				{
					var amt:Float = (data.amount != null) ? Std.parseFloat(Std.string(data.amount)) : 0.0;
					var dur:Float = (data.duration != null) ? Std.parseFloat(Std.string(data.duration)) : 0.5;
					flashTruckLights(amt, dur);
				}

			case 'sserafimPulseLights':
				if (data != null)
					setLightState(data.enabled == true, data.colors, data.durations, data.intensities);

			case 'sserafimCover':
				if (data != null)
					setCoverVisible(data.visible == true);

			case 'sserafimFlash':
				if (data != null)
				{
					var dur:Float = (data.duration != null) ? Std.parseFloat(Std.string(data.duration)) : 1.0;
					camGame.flash(0xFFFFFFFF, dur);
				}

			case 'sserafimBeautiful':
				if (data != null)
				{
					isBeautiful = (data.beautiful == true);
					if (gf != null)
					{
						gf.idleSuffix = isBeautiful ? '-beautiful' : '';
						gf.dance();
					}
				}

			case 'sserafimKick':
				if (data != null && Reflect.field(data, 'final') == true)
				{
					if (truckDoor != null) truckDoor.visible = false;
					if (yunjin != null)
					{
						yunjin.danceEveryNumBeats = 1;
						yunjin.playAnim('kick2', true);
						yunjin.specialAnim = true;
						kickFrameWatched = true;
					}
					var s = Paths.sound('doorKick2');
					if (s != null) FlxG.sound.play(s, 1.0);
					if (PlayState.instance != null && PlayState.instance.iconP2 != null) PlayState.instance.iconP2.visible = !ClientPrefs.data.hideHud;

					if (gf != null)
					{
						gf.visible = true;
						gf.alpha = 1.0;
						gf.skipDance = false;
						gf.specialAnim = false;
						if (!gf.getAnimationName().startsWith('sing'))
							gf.dance();
					}
					#if flxanimate
					if (sserafimGfBody != null) sserafimGfBody.visible = false;
					if (sserafimGf != null) sserafimGf.visible = false;
					if (sserafimBf != null) sserafimBf.visible = false;
					#end
					startClear();
				}
				else
				{
					if (yunjin != null)
					{
						yunjin.danceEveryNumBeats = 0;
						yunjin.playAnim('kick1', true);
						yunjin.specialAnim = false;
					}
					var s = Paths.sound('doorKick1');
					if (s != null) FlxG.sound.play(s, 1.0);
				}

			case 'sserafimEnd':
				endStuff();
		}
	}

	override public function goodNoteHit(note:Note)
	{
		if (note == null || note.hitCausesMiss || !note.mustPress) return;
		var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(PlayState.SONG), note.noteData).dir;
		var baseAnim:String = SING_ANIMATIONS[Std.int(Math.abs(Math.min(SING_ANIMATIONS.length - 1, singDir)))];

		var singers:Array<Character> = [yunjin, dad, chaewon, eunchae, boyfriend, gf];
		for (i in 0...6)
		{
			var c = singers[i];
			if (c == null) continue;
			var active:Bool = isSinging[i] || (i == 4 && note.noteType != null && note.noteType.startsWith('sakura-'));
			if (!active) continue;

			var animToPlay:String = baseAnim;
			if (i == 4)
			{
				if (note.noteType == 'sakura-joint') animToPlay += '-joint';
				else if (note.noteType == 'sakura-bf1') animToPlay += '-bf1';
				else if (note.noteType == 'sakura-bf2') animToPlay += '-bf2';
				else if (note.animSuffix != null && note.animSuffix.length > 0) animToPlay += note.animSuffix;
			}
			else if (i == 5 && isBeautiful)
				animToPlay += '-beautiful';

			if (c.hasAnimation(animToPlay))
			{
				c.playAnim(animToPlay, true);
				c.holdTimer = 0;
			}
			else if (c.hasAnimation(baseAnim))
			{
				c.playAnim(baseAnim, true);
				c.holdTimer = 0;
			}
		}
	}

	override public function noteMiss(note:Note)
	{
		if (note == null || note.ignoreNote) return;
		var singDir:Int = backend.ManiaUtil.getLaneAnimSet(backend.ManiaUtil.getMania(PlayState.SONG), note.noteData).dir;
		var baseMiss = SING_ANIMATIONS[Std.int(Math.abs(Math.min(SING_ANIMATIONS.length - 1, singDir)))] + 'miss';

		var singers:Array<Character> = [yunjin, dad, chaewon, eunchae, boyfriend, gf];
		for (i in 0...6)
		{
			var c = singers[i];
			if (c == null) continue;
			var active:Bool = isSinging[i] || (i == 4 && note.noteType != null && note.noteType.startsWith('sakura-'));
			if (!active) continue;

			var animToPlay:String = baseMiss;
			if (i == 4)
			{
				if (note.noteType == 'sakura-joint') animToPlay += '-joint';
				else if (note.noteType == 'sakura-bf1' || note.noteType == 'sakura-bf2') animToPlay += '-bf2';
				else if (note.animSuffix != null && note.animSuffix.length > 0) animToPlay += note.animSuffix;
			}
			else if (i == 5 && isBeautiful)
				animToPlay += '-beautiful';

			if (c.hasAnimation(animToPlay))
			{
				c.playAnim(animToPlay, true);
				c.holdTimer = 0;
			}
			else if (c.hasAnimation(baseMiss))
			{
				c.playAnim(baseMiss, true);
				c.holdTimer = 0;
			}
		}
	}

	override public function beatHit()
	{
		for (extra in [yunjin, chaewon, eunchae])
		{
			if (extra == null || extra.isAnimationNull()) continue;
			var curA:String = extra.getAnimationName();
			if (!curA.startsWith('sing') && !extra.specialAnim && !extra.stunned
				&& extra.danceEveryNumBeats > 0 && curBeat % extra.danceEveryNumBeats == 0)
			{
				extra.dance();
			}
		}

		if (lightsEnabled && lightsColors.length > 0 && lightsDurations.length > 0 && lightsIntensities.length > 0)
		{
			var idx = Std.int(Math.max(0, curBeat));
			flashBackLight(
				lightsIntensities[idx % lightsIntensities.length],
				lightsDurations[idx % lightsDurations.length],
				lightsColors[idx % lightsColors.length]
			);
		}

		if (PlayState.instance != null && PlayState.instance.camZooming && ClientPrefs.data.camZooms && bopRate > 0 && bopIntensity > 0
			&& ((curBeat + bopOffset) % bopRate == 0) && FlxG.camera.zoom < 1.35 * defaultCamZoom)
		{
			FlxG.camera.zoom += 0.015 * bopIntensity * defaultCamZoom;
			camHUD.zoom += 0.03 * bopIntensity;
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);

		if (!oppStrumsHidden && PlayState.instance != null && PlayState.instance.opponentStrums != null && PlayState.instance.opponentStrums.length > 0)
		{
			oppStrumsHidden = true;
			hideOpponentStrumsIfNeeded();
		}

		if (perspectiveFloor != null)
			perspectiveFloor.updateSkew(camGame);

		#if flxanimate
		if (sserafimGf != null && sserafimGf.visible && !inCutscene && sserafimGf.anim != null && sserafimGf.anim.curInstance != null && sserafimGf.anim.curInstance.symbol != null && sserafimGf.anim.length > 5 && sserafimGf.anim.finished)
		{
			sserafimGf.visible = false;
			if (sserafimGfBody != null) sserafimGfBody.visible = false;
			if (gf != null)
			{
				gf.visible = true;
				gf.alpha = 1.0;
				gf.skipDance = false;
				gf.specialAnim = false;
				if (!gf.getAnimationName().startsWith('sing'))
					gf.dance();
			}
		}
		if (sserafimGfBody != null && sserafimGf != null)
		{
			sserafimGfBody.visible = sserafimGf.visible;
			sserafimGfBody.alpha = sserafimGf.alpha;
			sserafimGfBody.shader = sserafimGf.shader;
			if (sserafimGf.anim != null && sserafimGfBody.animation.curAnim != null)
			{
				var gfFrame:Int = sserafimGf.anim.curFrame;
				if (gfFrame >= 0 && gfFrame < sserafimGfBody.animation.curAnim.numFrames)
					sserafimGfBody.animation.curAnim.curFrame = gfFrame;
			}
		}
		#end

		// watch yunjin kick2 frame 23 to unveil opened truck door
		syncTruckDoorVisibility();

		if (inCutscene && !cutsceneSkipped && !endTriggered)
		{
			if (cutsceneGraceTimer > 0)
				cutsceneGraceTimer = Math.max(0, cutsceneGraceTimer - elapsed);

			var anyPressed:Bool = FlxG.mouse.pressed;
			#if FLX_TOUCH
			if (!anyPressed)
			{
				for (t in FlxG.touches.list)
				{
					if (t != null && t.pressed) { anyPressed = true; break; }
				}
			}
			#end
			if (!anyPressed) requireCutsceneTouchRelease = false;

			var tapped = false;
			if (!requireCutsceneTouchRelease && cutsceneGraceTimer <= 0)
			{
				#if FLX_TOUCH
				for (t in FlxG.touches.list)
				{
					if (t != null && t.justPressed) { tapped = true; break; }
				}
				#end
				if (!tapped && FlxG.mouse.justPressed) tapped = true;
			}

			var skipInput:Bool = tapped || (Controls.instance != null && Controls.instance.ACCEPT);
			if (skipInput)
			{
				if (!canSkipCutscene)
				{
					if (skipText != null && skipText.alpha < 0.1)
					{
						FlxTween.tween(skipText, {alpha: 1}, 0.5, {ease: FlxEase.quadOut});
						new FlxTimer().start(0.5, function(_) canSkipCutscene = true);
					}
				}
				else
				{
					skipCutscene();
				}
			}
		}

		#if flxanimate
		updateLipSyncOverlays();
		#end
	}

	function syncTruckDoorVisibility()
	{
		if (!kickFrameWatched || yunjin == null) return;
		#if flxanimate
		var cf:Int = (yunjin.isAnimateAtlas && yunjin.atlas != null && yunjin.atlas.anim != null)
			? yunjin.atlas.anim.curFrame
			: (yunjin.animation.curAnim != null ? yunjin.animation.curAnim.curFrame : 0);
		#else
		var cf:Int = (yunjin.animation.curAnim != null ? yunjin.animation.curAnim.curFrame : 0);
		#end
		var curA:String = yunjin.getAnimationName();
		if ((curA == 'kick2' && cf >= 23) || curA != 'kick2')
		{
			if (truckDoor != null) truckDoor.visible = true;
			kickFrameWatched = false;
		}
	}

	#if flxanimate
	function attachCharRenderPasses(target:FlxBasic, cfg:LipSyncCfg, ?afterObj:FlxBasic)
	{
		if (target == null || cfg == null) return;
		var pre = new SserafimCharRenderPass();
		pre.onDrawPass = function() beginCharRenderPass(cfg);
		var post = new SserafimCharRenderPass();
		post.onDrawPass = function() endCharRenderPass(cfg);

		var idx:Int = members.indexOf(target);
		if (idx >= 0)
		{
			insert(idx, pre);
			var pos:Int = idx + 2;
			if (cfg.lip != null)
			{
				insert(pos, cfg.lip);
				pos++;
			}
			insert(pos, post);
			pos++;
			if (afterObj != null)
				insert(pos, afterObj);
		}
		else
		{
			add(pre);
			add(target);
			if (cfg.lip != null) add(cfg.lip);
			add(post);
			if (afterObj != null) add(afterObj);
		}
	}

	function beginCharRenderPass(cfg:LipSyncCfg)
	{
		var c = cfg.char;
		cfg.splitSym = null;
		cfg.splitIdx = 0;
		if (c == null || !c.exists) return;

		if (cfg.idx == 0 && yunjinIntroSpr != null && c.visible && !c.isAnimationNull())
		{
			var curA:String = c.getAnimationName();
			if (curA == 'doorclosed' || curA == 'kick1' || curA == 'kick2')
			{
				var cf:Int = (c.isAnimateAtlas && c.atlas != null && c.atlas.anim != null) ? c.atlas.anim.curFrame : 0;
				if (yunjinIntroSpr.animation.curAnim == null || yunjinIntroSpr.animation.curAnim.name != curA)
				{
					yunjinIntroSpr.animation.play(curA, true, false, cf);
					yunjinIntroSpr.animation.pause();
				}
				else if (cf >= 0 && cf < yunjinIntroSpr.animation.curAnim.numFrames && yunjinIntroSpr.animation.curAnim.curFrame != cf)
					yunjinIntroSpr.animation.curAnim.curFrame = cf;
				yunjinIntroSpr.setPosition(c.x - c.offset.x - 7.0, c.y - c.offset.y + 154.0);
				yunjinIntroSpr.alpha = c.alpha;
				yunjinIntroSpr.shader = c.shader;
				yunjinIntroSpr.cameras = c.cameras;
				yunjinIntroSpr.scrollFactor.set(c.scrollFactor.x, c.scrollFactor.y);
				yunjinIntroSpr.draw();
				yunjinIntroSuppressed = true;
				c.visible = false;
				return;
			}
		}

		if (inCutscene || !c.visible || c.alpha <= 0.01 || !c.isAnimateAtlas || c.atlas == null || c.atlas.anim == null || c.atlas.anim.curInstance == null || c.atlas.anim.curInstance.symbol == null)
			return;

		var ctx:MouthLayerCtx = {poseSym: null, layerIdx: -1};
		var foundMat = new FlxMatrix();
		var ident = new FlxMatrix();
		var inst = c.atlas.anim.curInstance;
		var found:Bool = findMouthTransform(c.atlas.anim, inst, ident, inst.symbol._curFrame, cfg.sym, foundMat, 0, ctx);
		if (!found && cfg.idx == 4)
		{
			ctx.poseSym = null;
			ctx.layerIdx = -1;
			found = findMouthTransform(c.atlas.anim, inst, ident, inst.symbol._curFrame, 'mouth default', foundMat, 0, ctx);
		}
		if (found && ctx.poseSym != null && ctx.layerIdx > 0 && ctx.poseSym.timeline != null)
		{
			var layers = ctx.poseSym.timeline.getList();
			if (ctx.layerIdx < layers.length)
			{
				cfg.splitPrevVis = [for (l in layers) (l != null ? l.visible : false)];
				for (i in 0...ctx.layerIdx)
					if (layers[i] != null) layers[i].visible = false;
				cfg.splitSym = ctx.poseSym;
				cfg.splitIdx = ctx.layerIdx;
			}
		}
	}

	function endCharRenderPass(cfg:LipSyncCfg)
	{
		if (cfg.idx == 0 && yunjinIntroSuppressed)
		{
			if (yunjin != null) yunjin.visible = true;
			yunjinIntroSuppressed = false;
		}
		if (cfg.splitSym != null && cfg.splitSym.timeline != null)
		{
			var layers = cfg.splitSym.timeline.getList();
			var c = cfg.char;
			if (!inCutscene && c != null && c.exists && c.visible && c.alpha > 0.01 && c.isAnimateAtlas)
			{
				for (i in 0...layers.length)
				{
					if (layers[i] == null) continue;
					var wasVis:Bool = (cfg.splitPrevVis != null && i < cfg.splitPrevVis.length) ? cfg.splitPrevVis[i] : true;
					layers[i].visible = wasVis && (i < cfg.splitIdx);
				}
				c.draw();
			}
			for (i in 0...layers.length)
			{
				if (layers[i] == null) continue;
				layers[i].visible = (cfg.splitPrevVis != null && i < cfg.splitPrevVis.length) ? cfg.splitPrevVis[i] : true;
			}
		}
		cfg.splitSym = null;
		cfg.splitIdx = 0;
		cfg.splitPrevVis = null;
	}

	static function findMouthTransform(
		anim:FlxAnim,
		instance:FlxElement,
		parentMat:FlxMatrix,
		frameOffset:Int,
		targetSubstr:String,
		outMat:FlxMatrix,
		depth:Int = 0,
		?outCtx:MouthLayerCtx = null
	):Bool
	{
		if (anim == null || instance == null || depth > 12) return false;
		var sym = (instance.symbol != null) ? anim.symbolDictionary.get(instance.symbol.name) : null;
		if (sym == null) return false;

		var curMat = new FlxMatrix();
		curMat.copyFrom(instance.matrix);
		curMat.translate(instance.x, instance.y);
		curMat.concat(parentMat);

		if (instance.symbol.name != null && instance.symbol.name.toLowerCase().indexOf(targetSubstr) >= 0)
		{
			outMat.copyFrom(curMat);
			return true;
		}

		var symLen:Int = sym.length > 0 ? sym.length : 1;
		var curFF:Int = (depth == 0) ? frameOffset : switch (instance.symbol.loop)
		{
			case Loop: (frameOffset + instance.symbol.firstFrame) % symLen;
			case PlayOnce: Std.int(FlxMath.bound(frameOffset + instance.symbol.firstFrame, 0, symLen - 1));
			default: instance.symbol.firstFrame;
		};
		if (instance.symbol.type == MovieClip) curFF = 0;

		var layers = sym.timeline.getList();
		for (li in 0...layers.length)
		{
			var layer = layers[li];
			if (layer == null || !layer.visible) continue;
			var kf = layer.get(curFF);
			if (kf == null) continue;
			var relFrame:Int = curFF - kf.index;
			if (relFrame < 0) relFrame = 0;
			for (el in kf.getList())
			{
				if (el != null && el.symbol != null)
				{
					if (findMouthTransform(anim, el, curMat, relFrame, targetSubstr, outMat, depth + 1, outCtx))
					{
						if (outCtx != null && outCtx.poseSym == null)
						{
							outCtx.poseSym = sym;
							outCtx.layerIdx = li;
						}
						return true;
					}
				}
			}
		}
		return false;
	}

	function syncLipOverlay(cfg:LipSyncCfg)
	{
		var c = cfg.char;
		var lip = cfg.lip;
		if (lip == null) return;
		if (inCutscene || c == null || !c.exists || !c.visible || c.alpha <= 0.01 || !c.isAnimateAtlas || c.atlas == null || c.atlas.anim == null || c.atlas.anim.curInstance == null || c.atlas.anim.curInstance.symbol == null)
		{
			lip.readyToDraw = false;
			return;
		}

		var foundMat = new FlxMatrix();
		var ident = new FlxMatrix();
		var inst = c.atlas.anim.curInstance;
		var found:Bool = findMouthTransform(c.atlas.anim, inst, ident, inst.symbol._curFrame, cfg.sym, foundMat, 0);
		if (!found && cfg.idx == 4)
			found = findMouthTransform(c.atlas.anim, inst, ident, inst.symbol._curFrame, 'mouth default', foundMat, 0);
		if (!found)
		{
			lip.readyToDraw = false;
			return;
		}

		if (c.flipX)
		{
			var atlasW:Float = (c.atlas.width > 0) ? c.atlas.width : 590.84;
			var flipMat = new FlxMatrix(-1, 0, 0, 1, atlasW, 0);
			foundMat.concat(flipMat);
		}

		var animName:String = c.getAnimationName();
		if (animName != null && cfg.offs.exists(animName))
			cfg.cur = cfg.offs.get(animName);

		var ox:Float = cfg.cur[0];
		var oy:Float = cfg.cur[1];
		var dataAng:Float = cfg.cur[2];

		var worldX:Float = c.x - c.offset.x + foundMat.tx;
		var worldY:Float = c.y - c.offset.y + foundMat.ty;

		var activeLipFrame = Std.int(FlxMath.bound(Math.floor((Conductor.songPosition / 1000.0) * 24.0) - 1, 0, SserafimLipData.STD_MAP.length - 1));
		var targetFrame:Int = isSinging[cfg.idx] ? activeLipFrame : 0;
		lip.readyToDraw = true;
		lip.scrollFactor.set(c.scrollFactor.x, c.scrollFactor.y);
		lip.shader = c.shader;
		if (lip.animation != null)
			lip.animation.frameIndex = SserafimLipData.frameFor(cfg.yun, targetFrame);

		var headDeg = Math.atan2(foundMat.b, c.flipX ? -foundMat.a : foundMat.a) * 180.0 / Math.PI;
		lip.angle = headDeg + dataAng;
		lip.setPosition(worldX - ox, worldY - oy);
	}

	function updateLipSyncOverlays()
	{
		for (cfg in lipConfigs)
		{
			var c = cfg.char;
			var lip = cfg.lip;
			if (lip == null) continue;
			var charVis:Bool = (!inCutscene && c != null && c.exists && c.visible && c.alpha > 0.01 && c.isAnimateAtlas);
			lip.visible = charVis;
			if (charVis)
				syncLipOverlay(cfg);
			else
				lip.readyToDraw = false;
		}
	}

	public static function createStandaloneLipOverlay(ch:Character, ?cam:FlxCamera, ?modFolderHint:String = ''):Null<SserafimLipOverlay>
	{
		if (ch == null || !ch.isAnimateAtlas || ch.atlas == null || ch.curCharacter == null) return null;
		var cid = ch.curCharacter.toLowerCase().trim();
		var sym:String = null;
		var fallbackSym:String = null;
		var yun = false;
		var flipped = false;
		var defCur:Array<Float> = null;
		var offs:Map<String, Array<Float>> = null;

		if (cid == 'sserafim-kazuha' || cid.indexOf('kazuha') >= 0)
		{
			sym = 'mouth default'; yun = false; flipped = true; defCur = [5, 4, -13];
			offs = lipOffs([['idle', 5, 4, -13], ['singUP', 7, 2, -14], ['singRIGHT', 7, 2, -13], ['singDOWN', 4, 6, -12], ['singLEFT', 5, 4, -14]]);
		}
		else if (cid == 'sserafim-sakura' || cid.indexOf('sakura') >= 0)
		{
			sym = 'mouth edit'; fallbackSym = 'mouth default'; yun = false; flipped = true; defCur = [7, 2, -14];
			offs = lipOffs([['idle', 7, 2, -14], ['singUP', 8, 1, -15], ['singRIGHT', 7, 2, -15], ['singDOWN', 6, 3, -15], ['singLEFT', 7, 2, -14]]);
		}
		else if (cid == 'sserafim-yunjin' || cid.indexOf('yunjin') >= 0)
		{
			sym = 'mouth yunjin'; yun = true; flipped = false; defCur = [8, 6, 23];
			offs = lipOffs([['idle', 8, 6, 23], ['singUP', 6, 8, 22], ['singRIGHT', 6, 8, 23], ['singDOWN', 8, 6, 23], ['singLEFT', 6, 8, 23]]);
		}
		else if (cid == 'sserafim-chaewon' || cid.indexOf('chaewon') >= 0)
		{
			sym = 'mouth default'; yun = false; flipped = false; defCur = [41, 3, -166];
			offs = lipOffs([['idle', 41, 3, -166], ['singUP', 38, 0, -168], ['singRIGHT', 39, 1, -165], ['singDOWN', 41, 3, -167], ['singLEFT', 40, 2, -165]]);
		}
		else if (cid == 'sserafim-eunchae' || cid.indexOf('eunchae') >= 0)
		{
			sym = 'mouth default'; yun = false; flipped = false; defCur = [43, 6, -168];
			offs = lipOffs([['idle', 43, 6, -168], ['singUP', 45, 10, -166], ['singRIGHT', 42, 5, -166], ['singDOWN', 41, 3, -168], ['singLEFT', 43, 6, -169]]);
		}
		else
		{
			return null;
		}

		if (ch.atlas.anim != null && ch.atlas.anim.metadata != null)
			ch.atlas.anim.metadata.showHiddenLayers = false;
		if (yun) hideClipperLayers(ch.atlas);

		var stripName = yun ? 'sserafim-lipsync-yunjin-strip' : 'sserafim-lipsync-strip';
		var w:Int = yun ? SserafimLipData.YUN_W : SserafimLipData.STD_W;
		var h:Int = yun ? SserafimLipData.YUN_H : SserafimLipData.STD_H;
		var g:flixel.graphics.FlxGraphic = Paths.image(stripName, 'sserafim');
		if (!Paths.isGraphicValid(g)) g = Paths.image(stripName);
		#if sys
		if (!Paths.isGraphicValid(g))
		{
			var candidates:Array<String> = [];
			if (modFolderHint != null && modFolderHint.length > 0)
			{
				var normHint = modFolderHint.replace('\\', '/');
				while (normHint.endsWith('/')) normHint = normHint.substr(0, normHint.length - 1);
				if (sys.FileSystem.exists(normHint) && sys.FileSystem.isDirectory(normHint))
				{
					candidates.push(normHint + '/images/' + stripName + '.png');
					candidates.push(normHint + '/sserafim/images/' + stripName + '.png');
				}
				candidates.push(mobile.StorageUtil.getModsDirectory() + modFolderHint + '/images/' + stripName + '.png');
				candidates.push(mobile.StorageUtil.getModsDirectory() + modFolderHint + '/sserafim/images/' + stripName + '.png');
				candidates.push(online.OnlineModSync.getGuestTargetRoot(modFolderHint, true) + '/images/' + stripName + '.png');
				candidates.push(online.OnlineModSync.getGuestTargetRoot(modFolderHint, true) + '/sserafim/images/' + stripName + '.png');
			}
			try
			{
				var skinSrc = online.OnlineCharPreviewUtil.findSkinSourceAnywhere(ch.curCharacter, '');
				if (skinSrc != null && skinSrc.rootDir != null && skinSrc.rootDir.length > 0)
				{
					candidates.push(skinSrc.rootDir + '/images/' + stripName + '.png');
					candidates.push(skinSrc.rootDir + '/sserafim/images/' + stripName + '.png');
				}
			}
			catch (_:Dynamic) {}
			for (cp in candidates)
			{
				if (sys.FileSystem.exists(cp) && !sys.FileSystem.isDirectory(cp))
				{
					try
					{
						var dKey = '__sserafimlip::' + cp;
						g = Paths.currentTrackedAssets.get(dKey);
						if (!Paths.isGraphicValid(g))
						{
							var bmp = openfl.display.BitmapData.fromFile(cp);
							if (bmp != null) g = Paths.cacheBitmap(dKey, null, bmp, true, dKey);
						}
						if (Paths.isGraphicValid(g)) break;
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		if (!Paths.isGraphicValid(g)) return null;

		var lip = new SserafimLipOverlay();
		lip.loadGraphic(g, true, w, h);
		lip.origin.set((yun ? SserafimLipData.YUN_BW : SserafimLipData.STD_BW) * 0.5,
			(yun ? SserafimLipData.YUN_BH : SserafimLipData.STD_BH) * 0.5);
		lip.flipX = flipped;
		lip.antialiasing = ClientPrefs.data.antialiasing;
		if (cam != null) lip.cameras = [cam];

		var curOff:Array<Float> = defCur.copy();
		var singAnimFrames:Array<Int> = [132, 136, 142, 148];
		lip.onSyncBeforeDraw = function()
		{
			if (ch == null || !ch.exists || !ch.visible || ch.alpha <= 0.01 || !ch.isAnimateAtlas
				|| ch.atlas == null || ch.atlas.anim == null || ch.atlas.anim.curInstance == null || ch.atlas.anim.curInstance.symbol == null)
			{
				lip.readyToDraw = false;
				return;
			}

			var foundMat = new FlxMatrix();
			var ident = new FlxMatrix();
			var inst = ch.atlas.anim.curInstance;
			var found:Bool = findMouthTransform(ch.atlas.anim, inst, ident, inst.symbol._curFrame, sym, foundMat, 0);
			if (!found && fallbackSym != null)
				found = findMouthTransform(ch.atlas.anim, inst, ident, inst.symbol._curFrame, fallbackSym, foundMat, 0);
			if (!found)
			{
				lip.readyToDraw = false;
				return;
			}

			if (ch.flipX)
			{
				var atlasW:Float = (ch.atlas.fixedFlipWidth > 0) ? ch.atlas.fixedFlipWidth : ((ch.atlas.width > 0) ? ch.atlas.width : 590.84);
				var flipMat = new FlxMatrix(-1, 0, 0, 1, atlasW, 0);
				foundMat.concat(flipMat);
			}

			var animName:String = ch.getAnimationName();
			if (animName != null && offs.exists(animName))
				curOff = offs.get(animName);

			var sx = Math.abs(ch.scale.x);
			var sy = Math.abs(ch.scale.y);
			if (sx <= 0.001) sx = 1.0;
			if (sy <= 0.001) sy = 1.0;

			var ox:Float = curOff[0];
			var oy:Float = curOff[1];
			var dataAng:Float = curOff[2];

			var worldX:Float = ch.x - ch.offset.x + ch.origin.x + (foundMat.tx - ch.origin.x) * sx;
			var worldY:Float = ch.y - ch.offset.y + ch.origin.y + (foundMat.ty - ch.origin.y) * sy;

			lip.readyToDraw = true;
			lip.alpha = ch.alpha;
			lip.scrollFactor.set(ch.scrollFactor.x, ch.scrollFactor.y);
			lip.shader = ch.shader;
			lip.scale.set(sx, sy);

			var isSingAnim:Bool = (animName != null && animName.startsWith('sing'));
			var targetLipSeqFrame:Int = isSingAnim ? singAnimFrames[Std.int(Math.abs(Math.floor(Conductor.songPosition / 95.0))) % singAnimFrames.length] : 0;
			if (lip.animation != null)
				lip.animation.frameIndex = SserafimLipData.frameFor(yun, targetLipSeqFrame);

			var headDeg = Math.atan2(foundMat.b, ch.flipX ? -foundMat.a : foundMat.a) * 180.0 / Math.PI;
			lip.angle = headDeg + dataAng;

			var effOx:Float = lip.origin.x + (ox - lip.origin.x) * sx;
			var effOy:Float = lip.origin.y + (oy - lip.origin.y) * sy;
			lip.setPosition(worldX - effOx, worldY - effOy);
		};
		return lip;
	}
	#end

	override public function destroy()
	{
		cancelCameraFollowTween();
		cancelCameraZoomTween();
		clearTimerList(cutsceneTimers);
		clearTimerList(endTimers);
		if (cutsceneSound != null) { cutsceneSound.stop(); cutsceneSound.destroy(); cutsceneSound = null; }
		if (endSound != null) { endSound.stop(); endSound.destroy(); endSound = null; }
		if (kickSound != null) { kickSound.stop(); kickSound.destroy(); kickSound = null; }
		if (characterShader != null) FlxTween.cancelTweensOf(characterShader);
		if (stageShader != null) FlxTween.cancelTweensOf(stageShader);
		#if flxanimate
		if (yunjinIntroSpr != null) { yunjinIntroSpr.destroy(); yunjinIntroSpr = null; }
		#end
		super.destroy();
	}
}
