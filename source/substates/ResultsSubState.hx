package substates;

import backend.ClientPrefs;
import backend.Paths;
import backend.WidescreenUtil;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.addons.display.FlxBackdrop;
import flixel.effects.FlxFlicker;
import flixel.graphics.frames.FlxBitmapFont;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.math.FlxAngle;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.sound.FlxSound;
import flixel.text.FlxBitmapText;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxGradient;
import flixel.util.FlxTimer;
import flxanimate.PsychFlxAnimate;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

using StringTools;

typedef ResultsSubStateParams =
{
	var storyMode:Bool;
	var title:String;
	var difficultyName:String;
	var characterKey:String; // 'bf' or 'pico'
	var score:Int;
	var isNewHighscore:Bool;
	var sicks:Int;
	var goods:Int;
	var bads:Int;
	var shits:Int;
	var missed:Int;
	var maxCombo:Int;
	var totalNotesHit:Int;
	var totalNotes:Int;
}

enum abstract ResultsRank(String) from String to String
{
	var PERFECT_GOLD = 'PERFECT_GOLD';
	var PERFECT = 'PERFECT';
	var EXCELLENT = 'EXCELLENT';
	var GREAT = 'GREAT';
	var GOOD = 'GOOD';
	var SHIT = 'SHIT';

	public function getMusicDelay():Float
	{
		return switch (abstract)
		{
			case PERFECT_GOLD | PERFECT: 95 / 24;
			case EXCELLENT: 0;
			case GREAT: 5 / 24;
			case GOOD: 3 / 24;
			default: 2 / 24;
		};
	}

	public function getBFDelay():Float
	{
		return switch (abstract)
		{
			case EXCELLENT: 97 / 24;
			default: 95 / 24;
		};
	}

	public function getFlashDelay():Float
	{
		return switch (abstract)
		{
			case PERFECT_GOLD | PERFECT: 129 / 24;
			case EXCELLENT: 122 / 24;
			case GREAT: 109 / 24;
			case GOOD: 107 / 24;
			default: 186 / 24;
		};
	}

	public function getHighscoreDelay():Float
	{
		return switch (abstract)
		{
			case PERFECT_GOLD | PERFECT | EXCELLENT: 140 / 24;
			case GREAT: 129 / 24;
			case GOOD: 127 / 24;
			default: 207 / 24;
		};
	}

	public function getHorTextAsset():String
	{
		return switch (abstract)
		{
			case PERFECT_GOLD | PERFECT: 'resultScreen/rankText/rankScrollPERFECT';
			case EXCELLENT: 'resultScreen/rankText/rankScrollEXCELLENT';
			case GREAT: 'resultScreen/rankText/rankScrollGREAT';
			case GOOD: 'resultScreen/rankText/rankScrollGOOD';
			default: 'resultScreen/rankText/rankScrollLOSS';
		};
	}

	public function getVerTextAsset():String
	{
		return switch (abstract)
		{
			case PERFECT_GOLD | PERFECT: 'resultScreen/rankText/rankTextPERFECT';
			case EXCELLENT: 'resultScreen/rankText/rankTextEXCELLENT';
			case GREAT: 'resultScreen/rankText/rankTextGREAT';
			case GOOD: 'resultScreen/rankText/rankTextGOOD';
			default: 'resultScreen/rankText/rankTextLOSS';
		};
	}
}

private typedef ResultsAtlasEntry =
{
	var sprite:PsychFlxAnimate;
	var delay:Float;
	var introStart:Int;
	var introEnd:Int;
	var loopStart:Int;
	var loopEnd:Int;
	var looped:Bool;
	var inLoop:Bool;
	var started:Bool;
	var sound:String;
}

private typedef ResultsSparrowEntry =
{
	var sprite:FlxSprite;
	var delay:Float;
	var loopFrame:Int;
}

class ResultsSubState extends MusicBeatSubstate
{
	final params:ResultsSubStateParams;
	final onFinishCallback:Void->Void;
	final rank:ResultsRank;
	final hudOffX:Float;

	var cameraBG:FlxCamera;
	var cameraScroll:FlxCamera;
	var cameraEverything:FlxCamera;

	var bgFlash:FlxSprite;
	var blackTopBar:FlxSprite;
	var songName:FlxBitmapText;
	var difficulty:FlxSprite;
	var customDiffTxt:FlxText;
	var clearPercentSmall:ResultsClearPercentCounter;
	var resultsAnim:FlxSprite;
	var ratingsPopin:FlxSprite;
	var scorePopin:FlxSprite;
	var highscoreNew:FlxSprite;
	var scoreDisplay:ResultsScoreDisplay;
	var rankBg:FlxSprite;

	var characterAtlasAnimations:Array<ResultsAtlasEntry> = [];
	var characterSparrowAnimations:Array<ResultsSparrowEntry> = [];
	var _timers:Array<FlxTimer> = [];

	var introMusicAudio:FlxSound = null;
	var loopMusicAudio:FlxSound = null;
	var _ownedCustomMusicSounds:Array<openfl.media.Sound> = [];
	var _customResultsCfg:{playerId:String, modRoot:String, stickerPack:String, results:Dynamic} = null;

	var clearPercentTarget:Int = 100;
	var clearPercentLerp:Int = 0;
	var movingSongStuff:Bool = false;
	var speedOfTween:FlxPoint = FlxPoint.get(-1, 1);

	var _elapsedOpen:Float = 0;
	var _exiting:Bool = false;
	var _prevDefaultCameras:Array<FlxCamera> = null;

	public static function resolvePlayableResultChar(charId:String, ?iconName:String):Null<String>
	{
		inline function matchPico(s:String):Bool
		{
			if (s == null || s.length == 0) return false;
			return s == 'pico'
				|| s.startsWith('pico-')
				|| s.startsWith('pico_')
				|| s.startsWith('pico ')
				|| s.endsWith('-pico')
				|| s.endsWith('_pico')
				|| s.indexOf('pico-playable') >= 0
				|| s.indexOf('pico_playable') >= 0;
		}

		inline function matchBf(s:String):Bool
		{
			if (s == null || s.length == 0) return false;
			return s == 'bf'
				|| s == 'boyfriend'
				|| s.startsWith('bf-')
				|| s.startsWith('bf_')
				|| s.startsWith('bf ')
				|| s.startsWith('boyfriend-')
				|| s.startsWith('boyfriend_')
				|| s.startsWith('boyfriend ')
				|| s.endsWith('-bf')
				|| s.endsWith('_bf')
				|| s.endsWith('-boyfriend')
				|| s.endsWith('_boyfriend');
		}

		var cid:String = (charId != null) ? charId.trim().toLowerCase() : '';
		var icn:String = (iconName != null) ? iconName.trim().toLowerCase() : '';

		// support ANY V-Slice mod with custom data/players/*.json results animations (ownedChars + results)
		var customCfg = backend.VSliceModCompat.resolveCustomResultsConfig(charId, iconName);
		if (customCfg != null)
			return 'vslice_player:' + customCfg.playerId + '|' + cid + '|' + icn;

		if (matchPico(cid)) return 'pico';
		if (matchBf(cid)) return 'bf';
		if (matchPico(icn)) return 'pico';
		if (matchBf(icn)) return 'bf';
		return null;
	}

	public static function calculateCompletionPercent(sicks:Int, goods:Int, bads:Int, shits:Int, missed:Int, totalNotes:Int):Int
	{
		var denom:Int = totalNotes;
		var sumJudged:Int = sicks + goods + bads + shits + missed;
		if (denom < sumJudged) denom = sumJudged;
		if (denom <= 0) return 0;
		var pct = ((sicks + goods) / denom) * 100.0;
		if (pct < 0) pct = 0;
		if (pct > 100) pct = 100;
		return Math.floor(pct);
	}

	public static function calculateRank(sicks:Int, goods:Int, bads:Int, shits:Int, missed:Int, totalNotes:Int):ResultsRank
	{
		var pct:Int = calculateCompletionPercent(sicks, goods, bads, shits, missed, totalNotes);
		if (pct >= 100 && missed == 0 && bads == 0 && shits == 0)
		{
			if (goods == 0 && sicks > 0) return PERFECT_GOLD;
			return PERFECT;
		}
		if (pct >= 90) return EXCELLENT;
		if (pct >= 80) return GREAT;
		if (pct >= 60) return GOOD;
		return SHIT;
	}

	public function new(params:ResultsSubStateParams, onFinishCallback:Void->Void)
	{
		super();
		this.params = params;
		this.onFinishCallback = onFinishCallback;
		this.hudOffX = WidescreenUtil.getHudOffsetX();
		this.clearPercentTarget = calculateCompletionPercent(params.sicks, params.goods, params.bads, params.shits, params.missed, params.totalNotes);
		this.rank = calculateRank(params.sicks, params.goods, params.bads, params.shits, params.missed, params.totalNotes);
	}

	inline function scheduleTimer(delay:Float, cb:FlxTimer->Void):FlxTimer
	{
		var t = new FlxTimer().start(delay, cb);
		_timers.push(t);
		return t;
	}

	static function makeIndexRange(startFrame:Int, endFrameInclusive:Int):Array<Int>
	{
		var out:Array<Int> = [];
		if (endFrameInclusive < startFrame) return out;
		for (i in startFrame...(endFrameInclusive + 1))
			out.push(i);
		return out;
	}

	static function createResultsBarBitmap():BitmapData
	{
		var width = Math.ceil(FlxG.width * 1.011);
		var height = Std.int(Math.max(148, Math.ceil(width / 8.7)));
		var mainBitmap = new BitmapData(width, height, true, 0xFF000000);
		var bitmap = new BitmapData(width, height, true, 0x00000000);
		var rect = mainBitmap.rect.clone();
		var matrix = new Matrix();

		matrix.rotate(-3.8 * Math.PI / 180);
		matrix.translate(-15, 0);
		rect.width -= 15;

		bitmap.draw(mainBitmap, matrix, null, null, rect, true);
		mainBitmap.dispose();
		return bitmap;
	}

	static function sanitizeBitmapTitle(raw:String):String
	{
		var allowed = "AaBbCcDdEeFfGgHhiIJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz:1234567890().- ";
		var src = (raw != null && raw.trim().length > 0) ? raw.trim() : 'SONG';
		var out = new StringBuf();
		for (i in 0...src.length)
		{
			var ch = src.charAt(i);
			if (allowed.indexOf(ch) >= 0) out.add(ch);
			else if (ch == '_' || ch == '/') out.add(' ');
		}
		var res = out.toString().trim();
		return res.length > 0 ? res : 'SONG';
	}

	override function create()
	{
		super.create();

		// Clear any shader/filter left active by PlayState mods so they do not bleed into Results.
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
		if (FlxG.camera != null)
		{
			FlxG.camera.setFilters([]);
			backend.PsychCamera.disposeCameraFilterFBOs(FlxG.camera);
		}
		if (FlxG.game != null) FlxG.game.setFilters([]);

		if (FlxG.sound.music != null) FlxG.sound.music.stop();

		cameraBG = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		cameraScroll = new FlxCamera(0, 0, FlxG.width, Math.round(FlxG.height * 1.2));
		cameraEverything = new FlxCamera(0, 0, FlxG.width, FlxG.height);

		cameraBG.bgColor = FlxColor.TRANSPARENT;
		cameraScroll.bgColor = FlxColor.TRANSPARENT;
		cameraEverything.bgColor = FlxColor.TRANSPARENT;
		cameraScroll.canvas.rotation = -3.8;

		FlxG.cameras.add(cameraBG, false);
		FlxG.cameras.add(cameraScroll, false);
		FlxG.cameras.add(cameraEverything, false);
		cameras = [cameraEverything];

		// golden gradient background (1xH vertical strip scaled horizontally -> saves 16-32 MB)
		var bg:FlxSprite = FlxGradient.createGradientFlxSprite(1, FlxG.height, [0xFFFECC5C, 0xFFFDC05C], 1, 90);
		bg.scale.x = FlxG.width;
		bg.updateHitbox();
		bg.scrollFactor.set();
		bg.cameras = [cameraBG];
		add(bg);

		bgFlash = FlxGradient.createGradientFlxSprite(1, FlxG.height, [0xFFFFF1A6, 0xFFFFF1BE], 1, 90);
		bgFlash.scale.x = FlxG.width;
		bgFlash.updateHitbox();
		bgFlash.scrollFactor.set();
		bgFlash.visible = false;
		bgFlash.cameras = [cameraEverything];
		add(bgFlash);

		// Character rank animations (placed behind HUD & top bar)
		buildCharacterAnimations();

		// song title + difficulty + small clear percent (behind black top bar drop)
		var fontLetters = "AaBbCcDdEeFfGgHhiIJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz:1234567890().-";
		var fontGfx = Paths.image("resultScreen/tardlingSpritesheet");
		songName = new FlxBitmapText(FlxBitmapFont.fromMonospace(fontGfx, fontLetters, FlxPoint.get(49, 61)));
		songName.text = sanitizeBitmapTitle(params.title);
		songName.letterSpacing = -15;
		songName.angle = -4.4;
		songName.visible = false;
		songName.cameras = [cameraEverything];

		difficulty = new FlxSprite(555, 0);
		difficulty.cameras = [cameraEverything];
		var diffKey:String = (params.difficultyName != null) ? params.difficultyName.trim().toLowerCase() : 'normal';
		var diffImgPath:String = switch (diffKey)
		{
			case 'easy': 'resultScreen/diff_easy';
			case 'normal': 'resultScreen/diff_normal';
			case 'hard': 'resultScreen/diff_hard';
			case 'erect': 'resultScreen/diff_erect';
			case 'nightmare': 'resultScreen/diff_nightmare';
			default: '';
		};
		if (diffImgPath.length > 0 && Paths.image(diffImgPath) != null)
		{
			difficulty.loadGraphic(Paths.image(diffImgPath));
		}
		else
		{
			// custom mod difficulty fallback: render styled badge graphic
			difficulty.makeGraphic(1, 1, 0x00000000);
			customDiffTxt = new FlxText(difficulty.x, 0, 260, diffKey.toUpperCase(), 26);
			customDiffTxt.setFormat(Paths.font('vcr.ttf'), 26, 0xFFFFF28A, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
			customDiffTxt.borderSize = 2.5;
			customDiffTxt.angle = -4.4;
			customDiffTxt.cameras = [cameraEverything];
		}

		clearPercentSmall = new ResultsClearPercentCounter(FlxG.width * 0.5 + 300, FlxG.height * 0.5 - 100, 100, true);
		clearPercentSmall.visible = false;
		clearPercentSmall.cameras = [cameraEverything];

		add(difficulty);
		if (customDiffTxt != null) add(customDiffTxt);
		add(clearPercentSmall);
		add(songName);

		// black angled top bar
		blackTopBar = new FlxSprite(0, 0);
		blackTopBar.loadGraphic(createResultsBarBitmap());
		blackTopBar.y = -blackTopBar.height;
		blackTopBar.cameras = [cameraEverything];
		add(blackTopBar);
		FlxTween.tween(blackTopBar, {y: 0}, 7 / 24, {
			ease: FlxEase.quartOut,
			startDelay: 3 / 24,
			onComplete: _ -> {
				if (songName != null) songName.visible = true;
			}
		});

		// sound system behind score panel
		var soundSystem = new FlxSprite(-15, -180);
		soundSystem.frames = Paths.getSparrowAtlas('resultScreen/soundSystem');
		soundSystem.animation.addByPrefix('idle', 'sound system', 24, false);
		soundSystem.visible = false;
		soundSystem.cameras = [cameraEverything];
		add(soundSystem);
		scheduleTimer(8 / 24, _ -> {
			soundSystem.visible = true;
			soundSystem.animation.play('idle');
		});

		// header "RESULTS" animation
		resultsAnim = new FlxSprite((1280 - 1480) + hudOffX, -10);
		resultsAnim.frames = Paths.getSparrowAtlas('resultScreen/results');
		resultsAnim.animation.addByPrefix('result', 'results instance 1', 24, false);
		resultsAnim.visible = false;
		resultsAnim.cameras = [cameraEverything];
		add(resultsAnim);
		scheduleTimer(6 / 24, _ -> {
			resultsAnim.visible = true;
			resultsAnim.animation.play('result');
		});

		// ratings labels popin
		ratingsPopin = new FlxSprite(-135, 135);
		ratingsPopin.frames = Paths.getSparrowAtlas('resultScreen/ratingsPopin');
		ratingsPopin.animation.addByPrefix('idle', 'Categories', 24, false);
		ratingsPopin.visible = false;
		ratingsPopin.cameras = [cameraEverything];
		add(ratingsPopin);
		scheduleTimer(21 / 24, _ -> {
			ratingsPopin.visible = true;
			ratingsPopin.animation.play('idle');
		});

		// score label popin
		scorePopin = new FlxSprite(-180, 515);
		scorePopin.frames = Paths.getSparrowAtlas('resultScreen/scorePopin');
		scorePopin.animation.addByPrefix('score', 'tally score', 24, false);
		scorePopin.visible = false;
		scorePopin.cameras = [cameraEverything];
		add(scorePopin);
		scheduleTimer(36 / 24, _ -> {
			scorePopin.visible = true;
			scorePopin.animation.play('score');
		});

		// highscore badge
		highscoreNew = new FlxSprite(44, 557);
		highscoreNew.frames = Paths.getSparrowAtlas('resultScreen/highscoreNew');
		highscoreNew.animation.addByPrefix('new', 'highscoreAnim0', 24, false);
		highscoreNew.visible = false;
		highscoreNew.updateHitbox();
		highscoreNew.cameras = [cameraEverything];
		add(highscoreNew);

		// judgement tallies
		var hStuf = 50;
		var ratingGrp = new FlxTypedGroup<ResultsTallyCounter>();
		add(ratingGrp);

		var totalHit = new ResultsTallyCounter(375, hStuf * 3, params.totalNotesHit);
		var maxCombo = new ResultsTallyCounter(375, hStuf * 4, params.maxCombo);
		if (params.totalNotesHit >= 1000)
		{
			totalHit.x -= 30;
			maxCombo.x -= 30;
		}
		ratingGrp.add(totalHit);
		ratingGrp.add(maxCombo);

		hStuf += 4;
		var extraYOffset:Float = 7;

		ratingGrp.add(new ResultsTallyCounter(230, (hStuf * 5) + extraYOffset, params.sicks, 0xFF89E59E));
		ratingGrp.add(new ResultsTallyCounter(210, (hStuf * 6) + extraYOffset, params.goods, 0xFF89C9E5));
		ratingGrp.add(new ResultsTallyCounter(190, (hStuf * 7) + extraYOffset, params.bads, 0xFFE6CF8A));
		ratingGrp.add(new ResultsTallyCounter(220, (hStuf * 8) + extraYOffset, params.shits, 0xFFE68C8A));
		ratingGrp.add(new ResultsTallyCounter(260, (hStuf * 9) + extraYOffset, params.missed, 0xFFC68AE6));

		for (ind => rating in ratingGrp.members)
		{
			rating.cameras = [cameraEverything];
			rating.visible = false;
			scheduleTimer((0.3 * ind) + 1.20, _ -> {
				rating.visible = true;
				FlxTween.tween(rating, {curNumber: rating.neededNumber}, 0.5, {ease: FlxEase.quartOut});
			});
		}

		// rolling digital score
		scoreDisplay = new ResultsScoreDisplay(70, 610, 10, params.score);
		scoreDisplay.visible = false;
		scoreDisplay.cameras = [cameraEverything];
		add(scoreDisplay);

		// song title scroll direction
		var angleRad = songName.angle * Math.PI / 180;
		speedOfTween.x = -1.0 * Math.cos(angleRad);
		speedOfTween.y = -1.0 * Math.sin(angleRad);
		timerThenSongName(1.0, false);

		// sequence timers
		scheduleTimer(37 / 24, _ -> {
			scoreDisplay.visible = true;
			scoreDisplay.animateNumbers();
			startRankTallySequence();
		});

		scheduleTimer(rank.getBFDelay(), _ -> {
			afterRankTallySequence();
		});

		scheduleTimer(rank.getFlashDelay(), _ -> {
			displayRankText();
		});

		scheduleTimer(rank.getHighscoreDelay(), _ -> {
			if (params.isNewHighscore)
			{
				highscoreNew.visible = true;
				highscoreNew.animation.play('new');
				highscoreNew.animation.finishCallback = function(_:String) {
					if (highscoreNew != null && highscoreNew.exists)
						highscoreNew.animation.play('new', true, false, 16);
				};
			}
		});

		scheduleTimer(rank.getMusicDelay(), _ -> {
			startResultsMusic();
		});

		// fade curtain: smooth fade-in from the stage center-camera black transition + fade-out on exit
		rankBg = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xFF000000);
		rankBg.alpha = 1;
		rankBg.scrollFactor.set();
		rankBg.cameras = [cameraEverything];
		add(rankBg);
		FlxTween.tween(rankBg, {alpha: 0}, 0.28, {ease: FlxEase.quadOut});
	}

	function addCharacterAtlas(
		assetPath:String,
		x:Float,
		y:Float,
		scaleVal:Float,
		delay:Float,
		introStart:Int,
		introEnd:Int,
		loopStart:Int,
		loopEnd:Int,
		shiftX:Float,
		shiftY:Float,
		boundsW:Float,
		boundsH:Float,
		sound:String = ''
	)
	{
		try
		{
			var atlas = new PsychFlxAnimate(x + hudOffX, y);
			Paths.loadAnimateAtlas(atlas, assetPath);
			if (atlas.anim == null || atlas.anim.stageInstance == null || atlas.anim.stageInstance.symbol == null)
				return;

			// to match funkin V-Slice flixel-animate placement & scaling verbatim
			atlas.anim.stageInstance.matrix.setTo(1, 0, 0, 1, shiftX, shiftY);
			atlas.anim.stageInstance.symbol.loop = flxanimate.data.AnimationData.Loop.Loop;
			atlas.anim.curInstance = atlas.anim.stageInstance;
			atlas.anim.pause();
			atlas.origin.set(boundsW * 0.5, boundsH * 0.5);
			atlas.scale.set(scaleVal, scaleVal);
			atlas.antialiasing = ClientPrefs.data.antialiasing;
			atlas.visible = false;
			atlas.cameras = [cameraEverything];
			add(atlas);

			characterAtlasAnimations.push({
				sprite: atlas,
				delay: delay,
				introStart: introStart,
				introEnd: introEnd,
				loopStart: loopStart,
				loopEnd: loopEnd,
				looped: true,
				inLoop: false,
				started: false,
				sound: sound
			});
		}
		catch (e:Dynamic)
		{
			trace('[ResultsSubState] Failed to load atlas "$assetPath": $e');
		}
	}

	function addCharacterSparrow(assetPath:String, x:Float, y:Float, delay:Float, loopFrame:Int)
	{
		try
		{
			var spr = new FlxSprite(x + hudOffX, y);
			spr.frames = Paths.getSparrowAtlas(assetPath);
			if (spr.frames == null) return;
			spr.animation.addByPrefix('idle', '', 24, false);
			spr.antialiasing = ClientPrefs.data.antialiasing;
			spr.visible = false;
			spr.cameras = [cameraEverything];
			add(spr);

			characterSparrowAnimations.push({
				sprite: spr,
				delay: delay,
				loopFrame: loopFrame
			});
		}
		catch (e:Dynamic)
		{
			trace('[ResultsSubState] Failed to load sparrow "$assetPath": $e');
		}
	}

	function addCustomVSliceAtlas(
		assetPath:String,
		modRoot:String,
		x:Float,
		y:Float,
		scaleVal:Float,
		delay:Float,
		looped:Bool,
		loopFrame:Int,
		loopFrameLabel:String,
		startFrameLabel:String,
		applyStageMatrix:Bool,
		sound:String = ''
	)
	{
		#if (MODS_ALLOWED && sys && flxanimate)
		try
		{
			var cleanPath:String = backend.VSliceModCompat.stripLibraryPrefix(assetPath);
			var loaded = backend.VSliceModCompat.loadDiskAnimateAtlas(cleanPath, modRoot);
			var atlas = new PsychFlxAnimate(x + hudOffX, y);
			if (loaded != null)
				atlas.loadAtlasEx(loaded.graphic, loaded.spritemap, loaded.animJson);
			else
				Paths.loadAnimateAtlas(atlas, cleanPath);

			if (atlas.anim == null || atlas.anim.stageInstance == null || atlas.anim.stageInstance.symbol == null)
				return;

			var totalFrames:Int = (atlas.anim.length > 0) ? atlas.anim.length : 1;
			if (!applyStageMatrix)
			{
				var sb = PsychFlxAnimate.computeTimelineBoundsFor(atlas, true);
				var bw:Float = (sb != null && sb.width > 0) ? sb.width : atlas.width;
				var bh:Float = (sb != null && sb.height > 0) ? sb.height : atlas.height;
				var sxOff:Float = (sb != null) ? -sb.x : 0.0;
				var syOff:Float = (sb != null) ? -sb.y : 0.0;
				if (sb != null) sb.put();
				atlas.anim.stageInstance.matrix.setTo(1, 0, 0, 1, sxOff, syOff);
				atlas.origin.set(bw * 0.5, bh * 0.5);
			}
			else
			{
				atlas.origin.set(0, 0);
			}
			atlas.anim.stageInstance.symbol.loop = flxanimate.data.AnimationData.Loop.Loop;
			atlas.anim.curInstance = atlas.anim.stageInstance;
			atlas.anim.pause();
			atlas.scale.set(scaleVal, scaleVal);
			atlas.antialiasing = ClientPrefs.data.antialiasing;
			atlas.visible = false;
			atlas.cameras = [cameraEverything];
			add(atlas);

			var introStart = 0;
			var introEnd:Int = totalFrames - 1;
			var loopStart:Int = (loopFrame >= 0 && loopFrame < totalFrames) ? loopFrame : 0;
			var loopEnd:Int = totalFrames - 1;

			if (startFrameLabel != null && startFrameLabel.length > 0)
			{
				try
				{
					var skf = atlas.anim.getFrameLabel(startFrameLabel);
					if (skf != null)
					{
						introStart = skf.index;
						var sIdx = skf.getFrameIndices();
						if (sIdx != null && sIdx.length > 0) introEnd = sIdx[sIdx.length - 1];
					}
				}
				catch (_:Dynamic) {}
			}
			if (loopFrameLabel != null && loopFrameLabel.length > 0)
			{
				try
				{
					var lkf = atlas.anim.getFrameLabel(loopFrameLabel);
					if (lkf != null)
					{
						loopStart = lkf.index;
						var lIdx = lkf.getFrameIndices();
						if (lIdx != null && lIdx.length > 0) loopEnd = lIdx[lIdx.length - 1];
					}
				}
				catch (_:Dynamic) {}
			}

			characterAtlasAnimations.push({
				sprite: atlas,
				delay: delay,
				introStart: introStart,
				introEnd: introEnd,
				loopStart: loopStart,
				loopEnd: loopEnd,
				looped: looped,
				inLoop: false,
				started: false,
				sound: sound
			});
		}
		catch (e:Dynamic)
		{
			trace('[ResultsSubState] Failed to load custom V-Slice atlas "$assetPath": $e');
		}
		#end
	}

	function buildCharacterAnimations()
	{
		if (params.characterKey != null && params.characterKey.startsWith('vslice_player:'))
		{
			var parts = params.characterKey.substr('vslice_player:'.length).split('|');
			var qChar = (parts.length > 1 && parts[1].length > 0) ? parts[1] : parts[0];
			var qIcon = (parts.length > 2 && parts[2].length > 0) ? parts[2] : null;
			_customResultsCfg = backend.VSliceModCompat.resolveCustomResultsConfig(qChar, qIcon);
			if (_customResultsCfg != null && _customResultsCfg.results != null)
			{
				var resObj:Dynamic = _customResultsCfg.results;
				var rawAnims:Dynamic = switch (rank)
				{
					case PERFECT_GOLD: Reflect.field(resObj, 'perfectGold') != null ? Reflect.field(resObj, 'perfectGold') : Reflect.field(resObj, 'perfect');
					case PERFECT: Reflect.field(resObj, 'perfect');
					case EXCELLENT: Reflect.field(resObj, 'excellent') != null ? Reflect.field(resObj, 'excellent') : Reflect.field(resObj, 'great');
					case GREAT: Reflect.field(resObj, 'great') != null ? Reflect.field(resObj, 'great') : Reflect.field(resObj, 'good');
					case GOOD: Reflect.field(resObj, 'good') != null ? Reflect.field(resObj, 'good') : Reflect.field(resObj, 'great');
					default: Reflect.field(resObj, 'loss');
				};
				if (rawAnims != null && Std.isOfType(rawAnims, Array))
				{
					var animArr:Array<Dynamic> = (cast rawAnims : Array<Dynamic>).copy();
					animArr.sort(function(a:Dynamic, b:Dynamic):Int {
						var za:Int = (a != null && a.zIndex != null) ? Std.int(a.zIndex) : 500;
						var zb:Int = (b != null && b.zIndex != null) ? Std.int(b.zIndex) : 500;
						return za - zb;
					});
					for (ad in animArr)
					{
						if (ad == null || ad.assetPath == null) continue;
						var flt:String = (ad.filter != null) ? Std.string(ad.filter).toLowerCase() : 'both';
						if (flt == 'safe') continue; // default naughtyness = true in funkin
						var aPath = Std.string(ad.assetPath);
						var rType:String = (ad.renderType != null) ? Std.string(ad.renderType).toLowerCase() : 'animateatlas';
						var offs:Array<Dynamic> = (ad.offsets != null && Std.isOfType(ad.offsets, Array)) ? cast ad.offsets : [0, 0];
						var ox:Float = (offs.length > 0 && offs[0] != null) ? Std.parseFloat(Std.string(offs[0])) : 0.0;
						var oy:Float = (offs.length > 1 && offs[1] != null) ? Std.parseFloat(Std.string(offs[1])) : 0.0;
						if (Math.isNaN(ox)) ox = 0.0;
						if (Math.isNaN(oy)) oy = 0.0;
						var sc:Float = (ad.scale != null) ? Std.parseFloat(Std.string(ad.scale)) : 1.0;
						if (Math.isNaN(sc) || sc <= 0) sc = 1.0;
						var del:Float = (ad.delay != null) ? Std.parseFloat(Std.string(ad.delay)) : 0.0;
						if (Math.isNaN(del) || del < 0) del = 0.0;
						var isLooped:Bool = (ad.looped != null) ? (ad.looped == true) : true;
						var lFrame:Int = (ad.loopFrame != null) ? Std.int(ad.loopFrame) : 0;
						var lLabel:String = (ad.loopFrameLabel != null) ? Std.string(ad.loopFrameLabel) : '';
						var sLabel:String = (ad.startFrameLabel != null) ? Std.string(ad.startFrameLabel) : '';
						var applyMat = (ad.applyStageMatrix == true);
						var sndStr:String = (ad.sound != null) ? backend.VSliceModCompat.stripLibraryPrefix(Std.string(ad.sound)) : '';

						if (rType == 'sparrow')
							addCharacterSparrow(backend.VSliceModCompat.stripLibraryPrefix(aPath), ox, oy, del, isLooped ? lFrame : -1);
						else
							addCustomVSliceAtlas(aPath, _customResultsCfg.modRoot, ox, oy, sc, del, isLooped, lFrame, lLabel, sLabel, applyMat, sndStr);
					}
					return;
				}
			}
		}

		var isPico = (params.characterKey == 'pico');

		if (isPico)
		{
			switch (rank)
			{
				case PERFECT_GOLD | PERFECT:
					addCharacterAtlas('resultScreen/results-pico/resultsPERFECT', -169.5, -219, 0.88, 0.0, 0, 399, 91, 399, 1090.62, 633.20, 2638.32, 989.35);
				case EXCELLENT | GREAT:
					addCharacterAtlas('resultScreen/results-pico/resultsGREAT', -29.5, -265, 1.25, 0.0, 0, 176, 34, 176, 745.65, 620.38, 1939.79, 888.54);
				case GOOD:
					// official V-Slice pico good roll: 5% fat GF, 20% cassandra, 75% standard
					var introStart = 0;
					var introEnd = 40;
					if (FlxG.random.bool(5))
					{
						introStart = 216;
						introEnd = 631;
					}
					else if (FlxG.random.bool(20))
					{
						introStart = 633;
						introEnd = 848;
					}
					addCharacterAtlas('resultScreen/results-pico/resultsGOOD', -200, -120, 1.25, 0.0, introStart, introEnd, 41, 215, 1005.00, 497.05, 1955.48, 1061.56);
				default: // SHIT
					addCharacterAtlas('resultScreen/results-pico/resultsSHIT', -50, 60, 1.0, 0.0, 0, 173, 0, 173, 828.95, 374.00, 1644.95, 1126.00);
			}
		}
		else
		{
			switch (rank)
			{
				case PERFECT_GOLD | PERFECT:
					addCharacterAtlas('resultScreen/results-bf/resultsPERFECT/bed', 403, -305, 1.0, 0.0, 0, 136, 137, 148, 939.40, 677.54, 1122.19, 1293.58);
					addCharacterAtlas('resultScreen/results-bf/resultsPERFECT/hearts', 630, 300, 1.0, 4.41, 0, 115, 43, 115, 691.65, 95.75, 196.85, 207.54);
				case EXCELLENT:
					addCharacterAtlas('resultScreen/results-bf/resultsEXCELLENT', 560.85, -410.35, 1.0, 0.0, 0, 259, 29, 259, 768.15, 839.35, 800.55, 1331.26);
				case GREAT:
					addCharacterAtlas('resultScreen/results-bf/resultsGREAT/gf', 563.364, -123.186, 0.93, 0.25, 0, 43, 9, 43, 238.64, 454.19, 346.95, 780.55);
					addCharacterAtlas('resultScreen/results-bf/resultsGREAT/bf', 655.3, -247.95, 0.93, 0.0, 0, 38, 15, 38, 273.70, 610.95, 689.59, 977.67);
				case GOOD:
					addCharacterSparrow('resultScreen/results-bf/resultsGOOD/resultGirlfriendGOOD', 629, 323, 0.91, 9);
					addCharacterAtlas('resultScreen/results-bf/resultsGOOD/bf', 645.4, -214.8, 1.0, 0.0, 0, 73, 14, 73, 16.60, 585.80, 655.00, 937.87);
				default: // SHIT
					addCharacterAtlas('resultScreen/results-bf/resultsSHIT', 570.5, -390.5, 1.0, 0.0, 0, 318, 149, 318, 67.65, 768.80, 697.65, 1185.84);
			}
		}
	}

	function getMusicFolder():String
	{
		var base:String = switch (rank)
		{
			case PERFECT_GOLD | PERFECT: 'resultsPERFECT';
			case EXCELLENT: 'resultsEXCELLENT';
			case GREAT | GOOD: 'resultsNORMAL';
			default: 'resultsSHIT';
		};
		return (params.characterKey == 'pico') ? (base + '-pico') : base;
	}

	function startResultsMusic()
	{
		if (_exiting) return;
		var introAsset:openfl.media.Sound = null;
		var loopSndAsset:openfl.media.Sound = null;

		if (_customResultsCfg != null && _customResultsCfg.results != null && _customResultsCfg.results.music != null)
		{
			var mObj:Dynamic = _customResultsCfg.results.music;
			var trackId:Dynamic = Reflect.field(mObj, cast rank);
			if (trackId == null && rank == PERFECT_GOLD) trackId = Reflect.field(mObj, 'PERFECT');
			if (trackId == null && rank == GREAT) trackId = Reflect.field(mObj, 'GOOD');
			if (trackId != null && Std.string(trackId).trim().length > 0)
			{
				var paths = backend.VSliceModCompat.findCustomResultsMusicPaths(Std.string(trackId), _customResultsCfg.modRoot);
				#if sys
				if (paths.introPath != null)
				{
					try { introAsset = Paths.tryLoadSoundPath(paths.introPath); } catch (_:Dynamic) {}
					if (introAsset != null) _ownedCustomMusicSounds.push(introAsset);
				}
				if (paths.loopPath != null)
				{
					try { loopSndAsset = Paths.tryLoadSoundPath(paths.loopPath); } catch (_:Dynamic) {}
					if (loopSndAsset != null) _ownedCustomMusicSounds.push(loopSndAsset);
				}
				#end
			}
		}

		if (loopSndAsset == null)
		{
			var folder:String = getMusicFolder();
			var introKey = '$folder/$folder-intro';
			var loopKey = '$folder/$folder';

			var hasIntro:Bool = Paths.fileExists('music/$introKey.${Paths.SOUND_EXT}', SOUND);
			loopSndAsset = Paths.music(loopKey);
			if (hasIntro && loopSndAsset != null)
				introAsset = Paths.music(introKey);
		}

		if (introAsset != null && loopSndAsset != null)
		{
			loopMusicAudio = new FlxSound().loadEmbedded(loopSndAsset, true, false);
			loopMusicAudio.volume = 1.0;
			FlxG.sound.list.add(loopMusicAudio);

			introMusicAudio = new FlxSound().loadEmbedded(introAsset, false, true, function() {
				introMusicAudio = null;
				if (!_exiting && loopMusicAudio != null)
					loopMusicAudio.play();
			});
			introMusicAudio.volume = 1.0;
			FlxG.sound.list.add(introMusicAudio);
			introMusicAudio.play();
			return;
		}

		if (loopSndAsset != null)
		{
			loopMusicAudio = new FlxSound().loadEmbedded(loopSndAsset, true, false);
			loopMusicAudio.volume = 1.0;
			FlxG.sound.list.add(loopMusicAudio);
			loopMusicAudio.play();
		}
	}

	function startRankTallySequence()
	{
		bgFlash.visible = true;
		bgFlash.alpha = 1;
		FlxTween.tween(bgFlash, {alpha: 0}, 5 / 24);

		clearPercentLerp = Std.int(Math.max(0, clearPercentTarget - 36));
		var bigCounter = new ResultsClearPercentCounter((FlxG.width * 0.5) + 190, FlxG.height * 0.5 - 70, clearPercentLerp, false);
		bigCounter.cameras = [cameraEverything];
		var rIdx = members.indexOf(rankBg);
		if (rIdx >= 0) insert(rIdx, bigCounter) else add(bigCounter);

		FlxTween.tween(bigCounter, {curNumber: clearPercentTarget}, 58 / 24, {
			ease: FlxEase.quartOut,
			onUpdate: _ -> {
				var rounded = Math.round(bigCounter.curNumber);
				if (clearPercentLerp != rounded)
				{
					clearPercentLerp = rounded;
					FlxG.sound.play(Paths.sound('scrollMenu'));
				}
			},
			onComplete: _ -> {
				FlxG.sound.play(Paths.sound('confirmMenu'));
				bigCounter.curNumber = clearPercentTarget;
				bigCounter.flash(true);
				scheduleTimer(0.4, _ -> bigCounter.flash(false));
				scheduleTimer(0.25, _ -> {
					FlxTween.tween(bigCounter, {alpha: 0}, 0.5, {
						startDelay: 0.5,
						ease: FlxEase.quartOut,
						onComplete: _ -> remove(bigCounter, true)
					});
				});
			}
		});
	}

	function displayRankText()
	{
		bgFlash.visible = true;
		bgFlash.alpha = 1;
		FlxTween.tween(bgFlash, {alpha: 0}, 14 / 24);

		var verGfx = Paths.image(rank.getVerTextAsset());
		if (verGfx != null)
		{
			var rankTextVert = new FlxBackdrop(verGfx, Y, 0, 30);
			rankTextVert.x = FlxG.width - 44;
			rankTextVert.y = 100;
			rankTextVert.cameras = [cameraEverything];
			var rIdx = members.indexOf(rankBg);
			if (rIdx >= 0) insert(rIdx, rankTextVert) else add(rankTextVert);

			FlxFlicker.flicker(rankTextVert, (2 / 24) * 3, 2 / 24, true);
			scheduleTimer(30 / 24, _ -> {
				rankTextVert.velocity.y = -80;
			});
		}

		var horGfx = Paths.image(rank.getHorTextAsset());
		if (horGfx != null)
		{
			for (i in 0...12)
			{
				var rankTextBack = new FlxBackdrop(horGfx, X, 10, 0);
				rankTextBack.x = FlxG.width * 0.5 - 320;
				rankTextBack.y = 50 + (135 * i * 0.5) + 10;
				rankTextBack.cameras = [cameraScroll];
				rankTextBack.velocity.x = (i % 2 == 0) ? -7.0 : 7.0;
				add(rankTextBack);
			}
		}
	}

	function afterRankTallySequence()
	{
		if (clearPercentSmall != null)
		{
			clearPercentSmall.visible = true;
			clearPercentSmall.curNumber = clearPercentTarget;
			clearPercentSmall.flash(true);
			scheduleTimer(0.4, _ -> {
				if (clearPercentSmall != null) clearPercentSmall.flash(false);
			});
		}

		scheduleTimer(2.5, _ -> {
			movingSongStuff = true;
		});

		for (entry in characterAtlasAnimations)
		{
			scheduleTimer(entry.delay, _ -> {
				if (entry.sprite == null || !entry.sprite.exists) return;
				entry.sprite.visible = true;
				entry.started = true;
				entry.inLoop = false;
				entry.sprite.anim.play('', true, false, entry.introStart);
				if (entry.sound != null && entry.sound.length > 0)
					FlxG.sound.play(Paths.sound(entry.sound));
			});
		}

		for (entry in characterSparrowAnimations)
		{
			scheduleTimer(entry.delay, _ -> {
				if (entry.sprite == null || !entry.sprite.exists) return;
				entry.sprite.visible = true;
				entry.sprite.animation.play('idle', true);
				if (entry.loopFrame >= 0)
				{
					entry.sprite.animation.finishCallback = function(_:String) {
						if (entry.sprite != null && entry.sprite.exists)
							entry.sprite.animation.play('idle', true, false, entry.loopFrame);
					};
				}
			});
		}
	}

	function timerThenSongName(timerLength:Float = 3.0, autoScroll:Bool = true)
	{
		movingSongStuff = false;
		var barOffsetY:Float = blackTopBar.height - 148;
		var diffYTween:Float = 122;

		difficulty.x = 555;
		difficulty.y = -Math.max(40, difficulty.height);
		FlxTween.tween(difficulty, {y: diffYTween + barOffsetY}, 0.5, {ease: FlxEase.expoOut, startDelay: 0.8});

		var diffW:Float = difficulty.width > 4 ? difficulty.width : 140;
		if (customDiffTxt != null)
		{
			customDiffTxt.x = difficulty.x;
			customDiffTxt.y = -48;
			FlxTween.tween(customDiffTxt, {y: (diffYTween + 4) + barOffsetY}, 0.5, {ease: FlxEase.expoOut, startDelay: 0.8});
			diffW = Math.max(120, customDiffTxt.textField != null ? customDiffTxt.textField.textWidth + 12 : 140);
		}

		if (clearPercentSmall != null)
		{
			clearPercentSmall.x = (difficulty.x + diffW) + 60;
			clearPercentSmall.y = -Math.max(50, clearPercentSmall.height);
			FlxTween.tween(clearPercentSmall, {y: (122 - 5) + barOffsetY}, 0.5, {ease: FlxEase.expoOut, startDelay: 0.85});
		}

		songName.y = -Math.max(64, songName.height);
		var tiltComp:Float = -(songName.width * 0.5) * Math.sin(songName.angle * FlxAngle.TO_RAD) - 10;
		FlxTween.tween(songName, {y: (diffYTween - 25 - tiltComp) + barOffsetY}, 0.5, {ease: FlxEase.expoOut, startDelay: 0.9});
		songName.x = clearPercentSmall.x + 94;

		scheduleTimer(timerLength, _ -> {
			var sx = speedOfTween.x;
			var sy = speedOfTween.y;
			speedOfTween.set(0, 0);
			FlxTween.tween(speedOfTween, {x: sx, y: sy}, 0.7, {ease: FlxEase.quadIn});
			movingSongStuff = autoScroll;
		});
	}

	function triggerExit()
	{
		if (_exiting) return;
		_exiting = true;

		// V-Slice exit audio sweep: pitch speeds up to 3x then winds down to 0.5x while fading out
		function sweepAudio(snd:FlxSound)
		{
			if (snd == null || !snd.playing) return;
			snd.onComplete = null;
			FlxTween.tween(snd, {volume: 0}, 0.8, {
				onComplete: _ -> {
					try { snd.stop(); } catch (_:Dynamic) {}
				}
			});
			FlxTween.tween(snd, {pitch: 3.0}, 0.1, {
				onComplete: _ -> {
					if (snd != null)
						FlxTween.tween(snd, {pitch: 0.5}, 0.4);
				}
			});
		}
		sweepAudio(introMusicAudio);
		sweepAudio(loopMusicAudio);

		FlxTween.tween(rankBg, {alpha: 1}, 0.65, {
			ease: FlxEase.expoOut,
			onComplete: _ -> {
				stopAllMusic();
				if (onFinishCallback != null)
					onFinishCallback();
				else
					close();
			}
		});
	}

	function stopAllMusic()
	{
		if (introMusicAudio != null)
		{
			introMusicAudio.onComplete = null;
			try { introMusicAudio.stop(); } catch (_:Dynamic) {}
			introMusicAudio = null;
		}
		if (loopMusicAudio != null)
		{
			try { loopMusicAudio.stop(); } catch (_:Dynamic) {}
			loopMusicAudio = null;
		}
		for (cs in _ownedCustomMusicSounds)
		{
			if (cs != null)
			{
				try
				{
					@:privateAccess if (cs.__buffer != null) Paths.disposeAudioBuffer(cs.__buffer);
				}
				catch (_:Dynamic) {}
			}
		}
		_ownedCustomMusicSounds = [];
	}

	override function update(elapsed:Float)
	{
		_elapsedOpen += elapsed;

		// drive character atlas intro -> seamless loop frame bounds on the native stage timeline
		for (entry in characterAtlasAnimations)
		{
			if (entry.sprite != null && entry.sprite.visible && entry.started && entry.sprite.anim != null)
			{
				var cf:Int = entry.sprite.anim.curFrame;
				if (!entry.inLoop)
				{
					var sprAnimValid:Bool = (entry.sprite.anim.curInstance != null && entry.sprite.anim.curInstance.symbol != null);
					if (cf >= entry.introEnd || (sprAnimValid && entry.sprite.anim.finished))
					{
						if (!entry.looped)
						{
							entry.inLoop = true;
							entry.sprite.anim.curFrame = entry.introEnd;
							entry.sprite.anim.pause();
						}
						else
						{
							entry.inLoop = true;
							entry.sprite.anim.curFrame = entry.loopStart;
							entry.sprite.anim.resume();
						}
					}
				}
				else if (entry.looped)
				{
					var sprLoopValid:Bool = (entry.sprite.anim.curInstance != null && entry.sprite.anim.curInstance.symbol != null);
					if (cf > entry.loopEnd || cf < entry.loopStart || (sprLoopValid && entry.sprite.anim.finished))
					{
						entry.sprite.anim.curFrame = entry.loopStart;
						entry.sprite.anim.resume();
					}
				}
			}
		}

		if (movingSongStuff)
		{
			var speedX:Float = speedOfTween.x * 60 * elapsed;
			var speedY:Float = speedOfTween.y * 60 * elapsed;
			songName.x += speedX;
			difficulty.x += speedX;
			clearPercentSmall.x += speedX;
			songName.y += speedY;
			difficulty.y += speedY;
			clearPercentSmall.y += speedY;
			if (customDiffTxt != null)
			{
				customDiffTxt.x += speedX;
				customDiffTxt.y += speedY;
			}
			if (songName.x + songName.width < 100)
				timerThenSongName();
		}

		if (songName != null && songName.visible)
		{
			var clipLeft = Math.max(0, 520 - songName.x);
			var clipH:Float = songName.height + 8;
			var sr:FlxRect = songName.clipRect;
			if (sr == null)
				songName.clipRect = FlxRect.get(clipLeft, 0, FlxG.width, clipH);
			else if (sr.x != clipLeft || sr.width != FlxG.width || sr.height != clipH)
			{
				sr.set(clipLeft, 0, FlxG.width, clipH);
				songName.clipRect = sr;
			}
		}
		if (clearPercentSmall != null && clearPercentSmall.visible && clearPercentSmall.members != null)
		{
			var clipEdge:Float = 520;
			for (spr in clearPercentSmall.members)
			{
				if (spr == null || !spr.alive || !spr.exists) continue;
				var sprClipLeft = Math.max(0, clipEdge - spr.x);
				var sprClipH:Float = spr.height + 8;
				var cr:FlxRect = spr.clipRect;
				if (cr == null)
					spr.clipRect = FlxRect.get(sprClipLeft, 0, FlxG.width, sprClipH);
				else if (cr.x != sprClipLeft || cr.width != FlxG.width || cr.height != sprClipH)
				{
					cr.set(sprClipLeft, 0, FlxG.width, sprClipH);
					spr.clipRect = cr;
				}
			}
		}

		if (subState != null)
		{
			super.update(elapsed);
			return;
		}

		if (!_exiting && _elapsedOpen >= 0.65)
		{
			var pressedExit:Bool = controls.ACCEPT || controls.BACK || FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.SPACE #if android || FlxG.android.justReleased.BACK #end;
			#if mobile
			if (!pressedExit)
			{
				for (t in FlxG.touches.list)
				{
					if (t.justPressed)
					{
						pressedExit = true;
						break;
					}
				}
			}
			#end
			if (pressedExit)
				triggerExit();
		}

		super.update(elapsed);
	}

	override public function destroy()
	{
		for (t in _timers)
		{
			if (t != null) t.cancel();
		}
		_timers = [];
		stopAllMusic();

		if (cameraEverything != null) { FlxG.cameras.remove(cameraEverything, true); cameraEverything = null; }
		if (cameraScroll != null) { FlxG.cameras.remove(cameraScroll, true); cameraScroll = null; }
		if (cameraBG != null) { FlxG.cameras.remove(cameraBG, true); cameraBG = null; }
		if (speedOfTween != null) { speedOfTween.put(); speedOfTween = null; }
		super.destroy();
	}
}

private class ResultsTallyCounter extends FlxTypedSpriteGroup<FlxSprite>
{
	public var curNumber:Float = 0;
	public var neededNumber:Int = 0;
	public var flavour:Int = 0xFFFFFFFF;
	var _lastDrawn:Int = -1;

	public function new(x:Float, y:Float, neededNumber:Int = 0, flavour:Int = 0xFFFFFFFF)
	{
		super(x, y);
		this.flavour = flavour;
		this.neededNumber = neededNumber < 0 ? 0 : neededNumber;
		drawNumbers();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		var rounded = Math.round(curNumber);
		if (rounded != _lastDrawn)
			drawNumbers();
	}

	function drawNumbers()
	{
		var temp = Math.round(curNumber);
		if (temp < 0) temp = 0;
		_lastDrawn = temp;

		var digits:Array<Int> = [];
		while (temp > 0)
		{
			digits.push(temp % 10);
			temp = Math.floor(temp / 10);
		}
		if (digits.length == 0) digits.push(0);
		digits.reverse();

		for (ind => num in digits)
		{
			if (ind >= members.length)
			{
				var spr = new FlxSprite(ind * (43 * scale.x), 0);
				spr.frames = Paths.getSparrowAtlas('resultScreen/tallieNumber');
				for (i in 0...10)
					spr.animation.addByPrefix(Std.string(i), '$i small', 24, false);
				spr.animation.play(Std.string(num));
				spr.updateHitbox();
				spr.scale.set(scale.x, scale.y);
				spr.color = flavour;
				spr.cameras = cameras;
				add(spr);
			}
			else
			{
				members[ind].animation.play(Std.string(num));
				members[ind].color = flavour;
				members[ind].visible = true;
			}
		}
		for (i in digits.length...members.length)
			members[i].visible = false;
	}
}

private class ResultsClearPercentCounter extends FlxTypedSpriteGroup<FlxSprite>
{
	public var curNumber(default, set):Float = 0;
	var numberChanged:Bool = false;
	var small:Bool = false;
	var _flashing:Bool = false;

	function set_curNumber(val:Float):Float
	{
		numberChanged = true;
		return curNumber = val;
	}

	public function new(x:Float, y:Float, startingNumber:Int = 0, small:Bool = false)
	{
		super(x, y);
		this.small = small;
		this.curNumber = startingNumber;

		var textSpr = new FlxSprite(small ? 40 : 0, 0).loadGraphic(Paths.image('resultScreen/clearPercent/clearPercentText${small ? 'Small' : ''}'));
		add(textSpr);
		drawNumbers();
	}

	public function flash(enabled:Bool)
	{
		_flashing = enabled;
		var col:Int = enabled ? 0xFFFFFFFF : 0xFFFFFFFF;
		for (i in 1...members.length)
		{
			if (members[i] != null)
			{
				members[i].color = col;
				members[i].colorTransform.redOffset = enabled ? 255 : 0;
				members[i].colorTransform.greenOffset = enabled ? 255 : 0;
				members[i].colorTransform.blueOffset = enabled ? 255 : 0;
			}
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (numberChanged)
		{
			numberChanged = false;
			drawNumbers();
		}
	}

	function drawNumbers()
	{
		var digits:Array<Int> = [];
		var temp = Math.round(curNumber);
		if (temp < 0) temp = 0;
		while (temp > 0)
		{
			digits.push(temp % 10);
			temp = Math.floor(temp / 10);
		}
		if (digits.length == 0) digits.push(0);
		digits.reverse();

		for (ind => num in digits)
		{
			var digitIndex:Int = ind + 1;
			var digitOffset:Int = (digits.length == 1) ? 1 : ((digits.length == 3) ? -1 : 0);
			var digitSize:Float = small ? 32 : 72;
			var digitHeightOffset:Float = small ? -4 : 0;

			var xPos:Float = (digitIndex - 1 + digitOffset) * (digitSize * scale.x) + (small ? -24 : 0);
			var yPos:Float = (digitIndex - 1 + digitOffset) * (digitHeightOffset * scale.y) + (small ? 0 : 72);

			if (digitIndex >= members.length)
			{
				var variant:Bool = (digits.length == 3) ? (digitIndex >= 2) : (digitIndex >= 1);
				var spr = new FlxSprite(xPos, yPos);
				spr.frames = Paths.getSparrowAtlas('resultScreen/clearPercent/clearPercentNumber${small ? 'Small' : (variant ? 'Right' : 'Left')}');
				for (i in 0...10)
					spr.animation.addByPrefix('$i', 'number $i 0', 24, false);
				spr.animation.play('$num');
				spr.updateHitbox();
				spr.scale.set(scale.x, scale.y);
				spr.cameras = cameras;
				add(spr);
			}
			else
			{
				var spr = members[digitIndex];
				spr.animation.play('$num');
				spr.x = this.x + xPos;
				spr.y = this.y + yPos;
				spr.visible = true;
			}
		}
		for (i in (digits.length + 1)...members.length)
			members[i].visible = false;
		if (_flashing) flash(true);
	}
}

private class ResultsScoreDisplay extends FlxTypedSpriteGroup<ResultsScoreDigit>
{
	public var scoreStart:Int = 0;

	public function new(x:Float, y:Float, digitCount:Int, finalScore:Int)
	{
		super(x, y);
		for (i in 0...digitCount)
			add(new ResultsScoreDigit(i * 65, 0));
		setScoreValue(finalScore);
	}

	function setScoreValue(val:Int)
	{
		if (members == null || members.length == 0) return;
		var clamped:Int = val < 0 ? 0 : val;
		var maxVal = Std.int(Math.min(2147483647, Math.pow(10, members.length) - 1));
		if (clamped > maxVal) clamped = maxVal;

		var loopNum:Int = members.length - 1;
		scoreStart = 0;

		if (clamped == 0)
		{
			scoreStart = 1;
			members[loopNum].finalDigit = 0;
			loopNum--;
		}
		else
		{
			while (clamped > 0 && loopNum >= 0)
			{
				scoreStart++;
				members[loopNum].finalDigit = clamped % 10;
				clamped = Math.floor(clamped / 10);
				loopNum--;
			}
		}

		while (loopNum >= 0)
		{
			members[loopNum].digit = 10;
			loopNum--;
		}
	}

	public function animateNumbers()
	{
		var startIdx = Std.int(Math.max(0, members.length - scoreStart));
		for (i in startIdx...members.length)
		{
			var idx = i;
			new FlxTimer().start(Math.max(0, (idx - 1) / 24), _ -> {
				if (members == null || idx >= members.length || members[idx] == null) return;
				members[idx].finalDelay = Math.max(0, scoreStart - (idx - 1));
				members[idx].playAnim();
				members[idx].shuffle();
			});
		}
	}
}

private class ResultsScoreDigit extends FlxSprite
{
	public var digit(default, set):Int = 10;
	public var finalDigit(default, set):Int = 10;
	public var glow:Bool = true;
	public var finalDelay:Float = 0;

	var _shuffleTimer:FlxTimer = null;
	var _shuffleTween:FlxTween = null;
	var _finishTimer:FlxTimer = null;

	static final NUM_NAMES:Array<String> = [
		'ZERO', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE', 'DISABLED'
	];

	function set_finalDigit(val:Int):Int
	{
		if (animation != null && exists && alive)
			animation.play('GONE', true, false, 0);
		return finalDigit = val;
	}

	function set_digit(val:Int):Int
	{
		if (animation == null || !exists || !alive)
			return digit = val;

		if (val >= 0 && val < NUM_NAMES.length && (animation.curAnim == null || animation.curAnim.name != NUM_NAMES[val]))
		{
			if (glow)
			{
				animation.play(NUM_NAMES[val], true, false, 0);
				glow = false;
			}
			else
			{
				animation.play(NUM_NAMES[val], true, false, 4);
			}
			updateHitbox();
			switch (val)
			{
				case 1 | 4 | 5 | 7 | 9:
				default:
					centerOffsets(false);
			}
		}
		return digit = val;
	}

	public function new(x:Float, y:Float)
	{
		super(x, y);
		frames = Paths.getSparrowAtlas('resultScreen/score-digital-numbers');
		for (i in 0...10)
			animation.addByPrefix(NUM_NAMES[i], '${NUM_NAMES[i]} DIGITAL', 24, false);
		animation.addByPrefix('DISABLED', 'DISABLED', 24, false);
		animation.addByPrefix('GONE', 'GONE', 24, false);
		digit = 10;
		animation.play('DISABLED', true);
		updateHitbox();
	}

	public function playAnim()
	{
		if (animation == null || !exists || !alive) return;
		if (digit >= 0 && digit < NUM_NAMES.length)
			animation.play(NUM_NAMES[digit], true, false, 0);
	}

	public function shuffle()
	{
		if (!exists || !alive || animation == null) return;
		if (_shuffleTimer != null)
		{
			_shuffleTimer.cancel();
			_shuffleTimer = null;
		}
		var duration = 41 / 24;
		var interval = 1 / 24;
		_shuffleTimer = new FlxTimer().start(interval, function(t:FlxTimer) {
			if (!exists || !alive || animation == null)
			{
				t.cancel();
				if (_shuffleTimer == t) _shuffleTimer = null;
				return;
			}
			var nextD:Int = digit + 1;
			if (nextD > 9 || nextD < 0) nextD = 0;
			digit = nextD;
			if (t.loops > 0 && t.loopsLeft == 0)
			{
				_shuffleTimer = null;
				finishShuffleTween();
			}
		}, Std.int(duration / interval));
	}

	function finishShuffleTween()
	{
		if (!exists || !alive || animation == null) return;
		if (_shuffleTween != null)
		{
			_shuffleTween.cancel();
			_shuffleTween = null;
		}
		_shuffleTween = FlxTween.num(0.0, finalDigit, 23 / 24, {
			ease: FlxEase.quadOut,
			onComplete: _ -> {
				_shuffleTween = null;
				if (!exists || !alive || animation == null) return;
				if (_finishTimer != null)
				{
					_finishTimer.cancel();
					_finishTimer = null;
				}
				_finishTimer = new FlxTimer().start(finalDelay / 24, _ -> {
					_finishTimer = null;
					if (exists && alive && animation != null && animation.curAnim != null)
						animation.play(animation.curAnim.name, true, false, 0);
				});
			}
		}, function(v:Float) {
			if (!exists || !alive || animation == null)
			{
				if (_shuffleTween != null)
				{
					_shuffleTween.cancel();
					_shuffleTween = null;
				}
				return;
			}
			digit = Math.floor(v);
		});
	}

	override public function destroy()
	{
		if (_shuffleTimer != null)
		{
			_shuffleTimer.cancel();
			_shuffleTimer = null;
		}
		if (_shuffleTween != null)
		{
			_shuffleTween.cancel();
			_shuffleTween = null;
		}
		if (_finishTimer != null)
		{
			_finishTimer.cancel();
			_finishTimer = null;
		}
		super.destroy();
	}
}
