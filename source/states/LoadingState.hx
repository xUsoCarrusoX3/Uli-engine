package states;

import lime.app.Future;
import sys.thread.FixedThreadPool;
import haxe.Json;
import lime.utils.Assets;
import openfl.display.BitmapData;
import openfl.utils.AssetType;
import openfl.utils.Assets as OpenFlAssets;
import flixel.graphics.FlxGraphic;
import flixel.system.FlxAssets;
import flixel.FlxState;

import flash.media.Sound;

import backend.Song;
import backend.StageData;
import objects.Character;

import sys.thread.Thread;
import sys.thread.Mutex;

import objects.Note;
import objects.NoteSplash;

#if HSCRIPT_ALLOWED
import psychlua.HScript;
import crowplexus.iris.Iris;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;
#end

#if cpp
@:headerCode('
#include <iostream>
#include <thread>
')
#end
class LoadingState extends MusicBeatState
{
	public static var loaded:Int = 0;
	public static var loadMax:Int = 0;
	public static var decodedCount:Int = 0;
	public static var decodeTotal:Int = 0;

	public static inline function getTotalWorkUnits():Int
		return loadMax + decodeTotal;

	public static inline function getDoneWorkUnits():Int
		return loaded + decodedCount;

	static var originalBitmapKeys:Map<String, String> = [];
	static var requestedBitmapBytes:Map<String, {bytes:haxe.io.Bytes, image:lime.graphics.Image, file:String, isAsset:Bool}> = [];
	static var pendingDecodedImages:Int = 0;
	static var pendingMainSounds:Array<{file:String, baseFile:String, bytes:haxe.io.Bytes, cneId:String, label:String}> = [];
	static var _preExistingImageKeys:Map<String, Bool> = new Map();
	static var _preExistingSoundKeys:Map<String, Bool> = new Map();
	static var mutex:Mutex = new Mutex();
	static var threadPool:FixedThreadPool = null;
	static var loadSessionId:Int = 0;

	static function decodeImageOffThread(bytes:haxe.io.Bytes, session:Int):lime.graphics.Image
	{
		waitImageQueueSlot(session);
		return null;
	}

	static function waitImageQueueSlot(session:Int)
	{
		var maxPending:Int = #if android 6 #else 16 #end;
		var waited = 0;
		while (waited < 400)
		{
			if (session != loadSessionId) return;
			mutex.acquire();
			var curPending:Int = pendingDecodedImages;
			mutex.release();
			if (curPending < maxPending) break;
			Sys.sleep(0.004);
			waited++;
		}
	}

	static function waitPendingSoundsSlot(session:Int)
	{
		var maxPending:Int = #if android 3 #else 8 #end;
		var waited = 0;
		while (waited < 400)
		{
			if (session != loadSessionId) return;
			mutex.acquire();
			var curPending:Int = pendingMainSounds.length;
			mutex.release();
			if (curPending < maxPending) break;
			Sys.sleep(0.005);
			waited++;
		}
	}

	var silentNonIntrusive:Bool = false;
	var _silentElapsed:Float = 0.0;
	var _silentHintTxt:FlxText = null;
	function new(target:FlxState, stopMusic:Bool, silentNonIntrusive:Bool = false)
	{
		this.target = target;
		this.stopMusic = stopMusic;
		this.silentNonIntrusive = silentNonIntrusive;
		
		super();
	}

	inline static public function loadAndSwitchState(target:FlxState, stopMusic = false, intrusive:Bool = true)
		MusicBeatState.switchState(getNextState(target, stopMusic, intrusive));

	static var isFreeplayPreload:Bool = false;
	inline static public function loadFreeplay()
	{
		isFreeplayPreload = false;
		FreeplayState.clearedForFreeplay = false;
		MusicBeatState.switchState(new FreeplayState());
	}

	var freeplayMode:Bool = false;
	var freeplaySkipRequested:Bool = false;
	var freeplayQueue:Array<{filePath:String, key:String, cacheKey:String, bytes:haxe.io.Bytes, isAsset:Bool, label:String}> = [];
	var freeplayQueueMutex:Mutex = new Mutex();
	var freeplayThreadDone:Bool = false;
	var freeplayHintText:FlxText = null;
	var freeplayElapsed:Float = 0;
	
	var target:FlxState = null;
	var stopMusic:Bool = false;
	var dontUpdate:Bool = false;

	var barGroup:FlxSpriteGroup;
	var barBack:FlxSprite;
	var bar:FlxSprite;
	var barWidth:Int = 0;
	var intendedPercent:Float = 0;
	var curPercent:Float = 0;
	var stateChangeDelay:Float = 0;

	var modernMode:Bool = true;
	var usingDefaultVisuals:Bool = false;
	var loadSpinIcon:FlxSprite;
	var loadBarKnob:FlxSprite;
	var uliBgScrim:FlxSprite;
	var uliBarTrack:FlxSprite;
	var uliBarFill:FlxSprite;
	var uliBarShimmer:FlxSprite;
	var uliBarGlow:FlxSprite;
	var uliBarParticles:Array<FlxSprite> = null;
	var _partVx:Array<Float> = null;
	var _partVy:Array<Float> = null;
	var _partLife:Array<Float> = null;
	var _partMaxLife:Array<Float> = null;
	var _partScale:Array<Float> = null;
	var _partSpawnAccum:Float = 0.0;
	var _partCursor:Int = 0;
	var uliExitCurtain:FlxSprite;
	var _exitCurtainActive:Bool = false;
	var _exitCurtainDone:Bool = false;
	var _exitCurtainFrames:Int = 0;
	static var _pendingDefaultExitFade:Bool = false;
	public static function consumeDefaultExitFade():Bool
	{
		var v:Bool = _pendingDefaultExitFade;
		_pendingDefaultExitFade = false;
		return v;
	}
	var uliMicStand:FlxSprite;
	var uliRunner:FlxSprite;
	var uliBarW:Int = 0;
	var uliBarH:Int = 14;
	var _runnerBaseY:Float = 0.0;
	var _runnerTime:Float = 0.0;
	var _lastVisualStamp:Float = 0.0;
	var _shimmerPos:Float = 0.0;
	var _readyGraceTime:Float = 0.0;
	static var _runnerToggleInit:Bool = false;
	static var _nextRunnerIsGf:Bool = false;
	var loadPercentText:FlxText;
	var loadDetailText:FlxText;
	var loadHeaderText:FlxText;
	var loadTipText:FlxText;
	var cancelLoadBtn:backend.ui.MiuixUI.MiuixButton;
	var cancelLoadIcon:FlxSprite;
	var cancelLoadHint:FlxText;
	var _cancelTriggered:Bool = false;
	var _loadingBgSprite:FlxSprite = null;
	var _loadingOverlaySprites:Array<FlxSprite> = [];
	var _loadingAmbientSprite:FlxSprite = null;
	var _loadingBlackFloor:FlxSprite = null;
	var _loadingBgCacheKey:String = null;
	static var lastLoadedAsset:String = 'Preparing...';

	function hasModCustomLoadScreen():Bool
	{
		#if (MODS_ALLOWED && sys)
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.trim().length > 0)
		{
			for (ext in ['png', 'jpg', 'jpeg'])
			{
				var modImg:String = Paths.modFolders('images/menuExtend/LoadingState/loadScreen.$ext');
				if (FileSystem.exists(modImg))
					return true;
			}
		}
		#end
		return false;
	}

	function resolveCodenameLoadScreen():Null<{bitmap:BitmapData, name:String}>
	{
		if (!backend.CNECompact.hasPendingSong()) return null;
		var modDir:String = backend.CNECompact.activeMod;
		if (modDir != null && modDir.length > 0)
			backend.CNECompact.ensureModMounted(modDir);
		backend.CNECompact.CnePaths.init();

		var cneMeta = backend.CNECompact.pendingChart.meta;
		var rawName:String = (cneMeta != null && cneMeta.name != null) ? cneMeta.name.trim() : '';
		var dispName:String = (cneMeta != null && cneMeta.displayName != null) ? cneMeta.displayName.trim() : '';
		var rawNorm = rawName.toLowerCase();
		var dispNorm = dispName.toLowerCase();
		var rawSlug = Paths.formatToSongPath(rawName);
		var dispSlug = Paths.formatToSongPath(dispName);

		var screenName:String = null;
		if (cneMeta != null)
		{
			var metaScreen:Dynamic = Reflect.field(cneMeta, 'loadingScreen');
			if (metaScreen == null && cneMeta.customValues != null)
				metaScreen = Reflect.field(cneMeta.customValues, 'loadingScreen');
			if (metaScreen != null)
			{
				var s:String = Std.string(metaScreen).trim();
				if (s.length > 0) screenName = s;
			}
		}

		// scan mounted Codename data/freeplaySongs.json
		if (screenName == null && backend.CNECompact.CneAssets.exists('data/freeplaySongs.json'))
		{
			try
			{
				var parsed:Dynamic = Json.parse(backend.CNECompact.CneAssets.getText('data/freeplaySongs.json'));
				var cats:Array<Dynamic> = (parsed != null && parsed.categories != null && Std.isOfType(parsed.categories, Array))
					? cast parsed.categories : null;
				if (cats != null)
				{
					for (cat in cats)
					{
						if (cat == null || cat.songs == null || !Std.isOfType(cat.songs, Array)) continue;
						var songsArr:Array<Dynamic> = cast cat.songs;
						for (song in songsArr)
						{
							if (song == null || song.name == null) continue;
							var sName = Std.string(song.name).trim();
							var sLow = sName.toLowerCase();
							var sSlug = Paths.formatToSongPath(sName);
							var matched = (rawNorm.length > 0 && (sLow == rawNorm || sSlug == rawSlug))
								|| (dispNorm.length > 0 && (sLow == dispNorm || sSlug == dispSlug));
							if (!matched) continue;

							var ls:Dynamic = Reflect.field(song, 'loadingScreen');
							if (ls != null)
							{
								var lsStr:String = Std.string(ls).trim();
								if (lsStr.length > 0)
								{
									screenName = lsStr;
									break;
								}
							}
						}
						if (screenName != null) break;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		var candidates:Array<String> = [];
		if (screenName != null && screenName.length > 0)
			candidates.push(screenName);
		if (rawName.length > 0 && !candidates.contains(rawName))
			candidates.push(rawName);
		if (!candidates.contains('default'))
			candidates.push('default');

		for (key in candidates)
		{
			var cleanKey:String = key.startsWith('loading/') ? key : ('loading/' + key);
			var assetId:String = backend.CNECompact.CnePaths.image(cleanKey, null, false);
			if (assetId != null && backend.CNECompact.CneAssets.exists(assetId))
			{
				var bmp:BitmapData = backend.CNECompact.CneAssets.getBitmapData(assetId, false);
				if (bmp != null)
					return {bitmap: bmp, name: key};
			}
		}
		return null;
	}

	function resolveLoadingFont(preferBold:Bool = true):String
	{
		if (preferBold)
		{
			var boldFont = Paths.font('loadScreenBold.ttf');
			if (OpenFlAssets.exists(boldFont) #if sys || FileSystem.exists(boldFont) #end)
				return boldFont;
		}
		return Paths.font('loadScreen.ttf');
	}

	function createVerticalScrimBitmap():BitmapData
	{
		var h = 180;
		var bmp = new BitmapData(1, h, true, 0x00000000);
		for (y in 0...h)
		{
			var t = y / (h - 1);
			var a = Std.int(Math.round(108 + 86 * Math.pow(t, 1.35)));
			if (a > 255) a = 255;
			bmp.setPixel32(0, y, (a << 24) | 0x060810);
		}
		return bmp;
	}

	function createCapsuleTrackBitmap(w:Int, h:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var g = shape.graphics;
		g.beginFill(0x0A0E18, 0.78);
		g.lineStyle(1.5, 0xFFFFFF, 0.24);
		g.drawRoundRect(0.75, 0.75, w - 1.5, h - 1.5, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createCapsuleFillBitmap(w:Int, h:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, h, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0x46B8FF, 0x9CE2FF, 0xFFFFFF], [0.96, 0.98, 1.0], [0, 170, 255], mat);
		g.drawRoundRect(0, 0, w, h, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createBarGlowBitmap(h:Int):BitmapData
	{
		var w = 44;
		var gh:Int = h + 12;
		var bmp = new BitmapData(w, gh, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, gh, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.RADIAL, [0xFFFFFF, 0x7AD8FF, 0x46B8FF], [0.75, 0.35, 0.0], [0, 120, 255], mat);
		g.drawEllipse(0, 0, w, gh);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createBarShimmerBitmap(h:Int):BitmapData
	{
		var w = 150;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, h, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0xFFFFFF], [0.0, 0.55, 0.0], [0, 128, 255], mat);
		g.drawRoundRect(0, 0, w, h, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createSparkParticleBitmap():BitmapData
	{
		var sz = 8;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(sz, sz, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.RADIAL, [0xFFFFFF, 0xA8E8FF, 0x46B8FF], [1.0, 0.55, 0.0], [0, 125, 255], mat);
		g.drawCircle(sz * 0.5, sz * 0.5, sz * 0.5);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	#if HSCRIPT_ALLOWED
	var hscript:HScript;
	#end
	override function create()
	{
		if (silentNonIntrusive)
		{
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			persistentUpdate = true;
			super.create();
			return;
		}
		freeplayMode = isFreeplayPreload;
		isFreeplayPreload = false;
		if (freeplayMode)
		{
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory();
			FreeplayState.clearedForFreeplay = true;
		}
		persistentUpdate = true;
		modernMode = true;
		barGroup = new FlxSpriteGroup();
		add(barGroup);

		var barHeight = 10;
		barBack = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(1, 1, FlxColor.BLACK);
		barBack.scale.set(FlxG.width, barHeight);
		barBack.updateHitbox();
		barBack.alpha = 0.45;
		barGroup.add(barBack);

		bar = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(1, 1, FlxColor.WHITE);
		bar.scale.set(0, barHeight);
		bar.alpha = 0.75;
		bar.updateHitbox();
		barGroup.add(bar);
		barWidth = FlxG.width;

		loadBarKnob = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(28, barHeight, FlxColor.WHITE);
		loadBarKnob.antialiasing = ClientPrefs.data.antialiasing;
		barGroup.add(loadBarKnob);

		#if HSCRIPT_ALLOWED
		if(Mods.currentModDirectory != null && Mods.currentModDirectory.trim().length > 0)
		{
			var scriptPath:String = Paths.modFolders('data/LoadingScreen.hx');
			if (!FileSystem.exists(scriptPath))
				scriptPath = Paths.modFolders('data/LoadingScreen.hxc');
			if (!FileSystem.exists(scriptPath))
				scriptPath = 'mods/${Mods.currentModDirectory}/data/LoadingScreen.hx'; //mods/My-Mod/data/LoadingScreen.hx
			if(FileSystem.exists(scriptPath))
			{
				try
				{
					hscript = new HScript(null, scriptPath);
					hscript.set('getLoaded', function() return loaded);
					hscript.set('getLoadMax', function() return loadMax);
					hscript.set('barBack', barBack);
					hscript.set('bar', bar);
	
					if(hscript.exists('onCreate'))
					{
						hscript.call('onCreate');
						collectScriptLoadingBg();
						trace('initialized hscript interp successfully: $scriptPath');
						return super.create();
					}
					else
					{
						trace('"$scriptPath" contains no \"onCreate" function, stopping script.');
					}
				}
				catch(e:IrisError)
				{
					var pos:HScriptInfos = cast {fileName: scriptPath, showLine: false};
					Iris.error(Printer.errorToString(e, false), pos);
					var hscript:HScript = cast (Iris.instances.get(scriptPath), HScript);
				}
				if(hscript != null) hscript.destroy();
				hscript = null;
			}
		}
		#end

		if (modernMode)
		{
			var isCodenameSong = Std.isOfType(target, states.PlayState) && backend.CNECompact.hasPendingSong();
			var hasPsychCustom:Bool = hasModCustomLoadScreen();
			var cneLoad = (isCodenameSong && !hasPsychCustom) ? resolveCodenameLoadScreen() : null;
			usingDefaultVisuals = !hasPsychCustom && (cneLoad == null);

			var blackFloor = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
			blackFloor.scale.set(FlxG.width, FlxG.height);
			blackFloor.updateHitbox();
			addBehindBar(blackFloor);
			_loadingBlackFloor = blackFloor;

			var bg = new FlxSprite();
			var bgCacheKey = 'loading_loadScreen';
			if (cneLoad != null && cneLoad.bitmap != null)
			{
				bg.loadGraphic(cneLoad.bitmap);
				bgCacheKey = 'cne_loading_' + cneLoad.name;
			}
			else
			{
				bg.loadGraphic(Paths.image('menuExtend/LoadingState/loadScreen'));
			}
			bg.antialiasing = ClientPrefs.data.antialiasing;
			_loadingAmbientSprite = backend.WidescreenUtil.fitWithAmbientBlur(bg, function(amb) addBehindBar(amb), bgCacheKey);
			addBehindBar(bg);
			_loadingBgSprite = bg;
			_loadingBgCacheKey = bgCacheKey;

			var cneMeta = isCodenameSong ? backend.CNECompact.pendingChart.meta : null;
			var songLabel:String = isCodenameSong
				? (cneMeta != null && cneMeta.displayName != null && cneMeta.displayName.length > 0 ? cneMeta.displayName : (cneMeta != null && cneMeta.name != null ? cneMeta.name : 'Codename Song'))
				: ((PlayState.SONG != null) ? PlayState.SONG.song : Language.getPhrase('loading_game_assets', 'Game Assets'));
			var diffLabel:String = isCodenameSong
				? (backend.CNECompact.difficulty != null ? backend.CNECompact.difficulty : '')
				: ((PlayState.SONG != null) ? Difficulty.getString() : '');

			if (usingDefaultVisuals)
			{
				// Darken default loading background with subtle top-to-bottom scrim for high contrast
				uliBgScrim = new FlxSprite(0, 0);
				uliBgScrim.pixels = createVerticalScrimBitmap();
				uliBgScrim.setGraphicSize(FlxG.width, FlxG.height);
				uliBgScrim.updateHitbox();
				addBehindBar(uliBgScrim);

				// Replace legacy flat strip with smooth rounded glowing capsule bar
				barBack.visible = false;
				bar.visible = false;
				loadBarKnob.visible = false;

				uliBarW = FlxG.width - 64;
				uliBarH = 14;
				var barX:Float = 32;
				var barY:Float = FlxG.height - 34;

				uliBarTrack = new FlxSprite(barX, barY);
				uliBarTrack.pixels = createCapsuleTrackBitmap(uliBarW, uliBarH);
				uliBarTrack.antialiasing = ClientPrefs.data.antialiasing;
				barGroup.add(uliBarTrack);

				uliBarFill = new FlxSprite(barX, barY);
				uliBarFill.pixels = createCapsuleFillBitmap(uliBarW, uliBarH);
				uliBarFill.antialiasing = ClientPrefs.data.antialiasing;
				uliBarFill.clipRect = new flixel.math.FlxRect(0, 0, 0, uliBarH);
				uliBarFill.visible = false;
				barGroup.add(uliBarFill);

				uliBarShimmer = new FlxSprite(barX, barY);
				uliBarShimmer.pixels = createBarShimmerBitmap(uliBarH);
				uliBarShimmer.antialiasing = ClientPrefs.data.antialiasing;
				uliBarShimmer.blend = ADD;
				uliBarShimmer.clipRect = new flixel.math.FlxRect(0, 0, 0, uliBarH);
				uliBarShimmer.visible = false;
				barGroup.add(uliBarShimmer);

				uliBarGlow = new FlxSprite(barX, barY - 6);
				uliBarGlow.pixels = createBarGlowBitmap(uliBarH);
				uliBarGlow.antialiasing = ClientPrefs.data.antialiasing;
				uliBarGlow.blend = ADD;
				uliBarGlow.visible = false;
				barGroup.add(uliBarGlow);

				var sparkBaseBmp:BitmapData = createSparkParticleBitmap();
				var partCount = 14;
				uliBarParticles = [];
				_partVx = [];
				_partVy = [];
				_partLife = [];
				_partMaxLife = [];
				_partScale = [];
				for (_ in 0...partCount)
				{
					var p = new FlxSprite(-100, -100);
					p.pixels = sparkBaseBmp.clone();
					p.antialiasing = ClientPrefs.data.antialiasing;
					p.blend = ADD;
					p.visible = false;
					barGroup.add(p);
					uliBarParticles.push(p);
					_partVx.push(0.0);
					_partVy.push(0.0);
					_partLife.push(0.0);
					_partMaxLife.push(0.0);
					_partScale.push(1.0);
				}
				sparkBaseBmp.dispose();

				_lastVisualStamp = haxe.Timer.stamp();
				_shimmerPos = -150.0;
				_readyGraceTime = 0.0;
				_partSpawnAccum = 0.0;
				_partCursor = 0;
				_exitCurtainActive = false;
				_exitCurtainDone = false;
				_exitCurtainFrames = 0;

				// Custom Uli Engine animated BF/GF runner + horizontal mic stand (bottom-right with clean margin)
				var runnerRightBound:Float = FlxG.width - 28;
				var runnerAtlas = Paths.getSparrowAtlas('menuExtend/LoadingState/uliLoadRunner');
				if (runnerAtlas != null)
				{
					if (!_runnerToggleInit)
					{
						_runnerToggleInit = true;
						_nextRunnerIsGf = FlxG.random.bool(50);
					}
					var useGf:Bool = _nextRunnerIsGf;
					_nextRunnerIsGf = !_nextRunnerIsGf;

					uliMicStand = new FlxSprite();
					uliMicStand.frames = runnerAtlas;
					uliMicStand.animation.addByPrefix('stand', 'uli_mic_stand', 1, false);
					uliMicStand.animation.play('stand');
					uliMicStand.antialiasing = ClientPrefs.data.antialiasing;
					uliMicStand.updateHitbox();
					uliMicStand.x = FlxG.width - uliMicStand.width - 36;
					uliMicStand.y = barY - uliMicStand.height - 14;

					uliRunner = new FlxSprite();
					uliRunner.frames = runnerAtlas;
					var runPrefix = useGf ? 'uli_gf_run' : 'uli_bf_run';
					uliRunner.animation.addByPrefix('run', runPrefix, 14, true);
					uliRunner.animation.play('run', true);
					uliRunner.antialiasing = ClientPrefs.data.antialiasing;
					uliRunner.updateHitbox();
					uliRunner.x = uliMicStand.x + (useGf ? 44 : 26);
					_runnerBaseY = uliMicStand.y + (useGf ? 39 : 36) - uliRunner.height;
					uliRunner.y = _runnerBaseY;

					runnerRightBound = uliMicStand.x - 18;
				}

				var boldFont:String = resolveLoadingFont(true);
				var pctW:Float = 178;
				var pctX:Float = runnerRightBound - pctW;
				var leftMaxW = Math.max(320, pctX - 48);

				loadHeaderText = new FlxText(28, 16, FlxG.width - 178, Language.getPhrase('loading_now_loading', 'NOW LOADING: {1}', [songLabel]) + (diffLabel.length > 0 ? ' [$diffLabel]' : ''), 25);
				loadHeaderText.setFormat(boldFont, 25, FlxColor.WHITE, LEFT, OUTLINE_FAST, 0xE6000000);
				loadHeaderText.borderSize = 2.5;
				loadHeaderText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadHeaderText);

				loadPercentText = new FlxText(pctX, barY - 46, pctW, '0.00%', 28);
				loadPercentText.setFormat(boldFont, 28, FlxColor.WHITE, RIGHT, OUTLINE_FAST, 0xE6000000);
				loadPercentText.borderSize = 2.5;
				loadPercentText.antialiasing = ClientPrefs.data.antialiasing;
				loadPercentText.drawFrame(true);
				loadPercentText.y = barY - 12 - loadPercentText.height;
				addBehindBar(loadPercentText);

				loadTipText = new FlxText(32, barY - 38, leftMaxW, '', 17);
				loadTipText.setFormat(boldFont, 17, 0xFFF2F6FF, LEFT, OUTLINE_FAST, 0xE6000000);
				loadTipText.borderSize = 2;
				loadTipText.antialiasing = ClientPrefs.data.antialiasing;
				loadTipText.text = Language.getPhrase('loading_tip_prefix', 'Tip: ') + backend.LoadingTips.getRandomTip();
				loadTipText.drawFrame(true);
				loadTipText.y = barY - 12 - loadTipText.height;
				addBehindBar(loadTipText);

				loadDetailText = new FlxText(32, loadTipText.y - 28, leftMaxW, Language.getPhrase('loading_preparing', 'Preparing assets...'), 18);
				loadDetailText.setFormat(boldFont, 18, 0xFFAEE0FF, LEFT, OUTLINE_FAST, 0xE6000000);
				loadDetailText.borderSize = 2;
				loadDetailText.antialiasing = ClientPrefs.data.antialiasing;
				loadDetailText.drawFrame(true);
				loadDetailText.y = loadTipText.y - 6 - loadDetailText.height;
				addBehindBar(loadDetailText);
			}
			else
			{
				// Active mod provides a custom loadScreen image: preserve original layout untouched
				loadHeaderText = new FlxText(16, 14, FlxG.width - 150, Language.getPhrase('loading_now_loading', 'NOW LOADING: {1}', [songLabel]) + (diffLabel.length > 0 ? ' [$diffLabel]' : ''), 22);
				loadHeaderText.setFormat(Paths.font('loadScreen.ttf'), 22, FlxColor.WHITE, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadHeaderText.borderSize = 2;
				loadHeaderText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadHeaderText);

				loadPercentText = new FlxText(FlxG.width - 220, FlxG.height - 46, 206, '0.00%', 26);
				loadPercentText.setFormat(Paths.font('loadScreen.ttf'), 26, FlxColor.WHITE, RIGHT, OUTLINE_FAST, FlxColor.BLACK);
				loadPercentText.borderSize = 2;
				loadPercentText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadPercentText);

				loadDetailText = new FlxText(14, FlxG.height - 72, FlxG.width - 240, Language.getPhrase('loading_preparing', 'Preparing assets...'), 18);
				loadDetailText.setFormat(Paths.font('loadScreen.ttf'), 18, 0xFFD0E8FF, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadDetailText.borderSize = 1.5;
				loadDetailText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadDetailText);

				loadTipText = new FlxText(14, FlxG.height - 42, FlxG.width - 240, '', 20);
				loadTipText.setFormat(Paths.font('loadScreen.ttf'), 20, FlxColor.WHITE, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadTipText.borderSize = 1.5;
				loadTipText.antialiasing = ClientPrefs.data.antialiasing;
				loadTipText.text = Language.getPhrase('loading_tip_prefix', 'Tip: ') + backend.LoadingTips.getRandomTip();
				addBehindBar(loadTipText);
			}

			FlxG.camera.fade(FlxColor.BLACK, 0.2, true);
		}
		buildCancelLoadButton();
		if (modernMode && usingDefaultVisuals)
		{
			uliExitCurtain = new FlxSprite(0, 0).makeGraphic(1, 1, FlxColor.BLACK);
			uliExitCurtain.scale.set(FlxG.width, FlxG.height);
			uliExitCurtain.updateHitbox();
			uliExitCurtain.alpha = 0;
			uliExitCurtain.visible = false;
			add(uliExitCurtain);
			if (uliMicStand != null) add(uliMicStand);
			if (uliRunner != null) add(uliRunner);
		}
		super.create();

		if (freeplayMode)
		{
			startFreeplayPreload();
			return;
		}

		if (stateChangeDelay <= 0 && checkLoaded())
		{
			dontUpdate = true;
			onLoad();
		}
	}

	function startFreeplayPreload()
	{
		if (modernMode && loadHeaderText != null)
			loadHeaderText.text = Language.getPhrase('loading_freeplay_header', 'NOW LOADING: FREEPLAY');

		var hintX:Float = usingDefaultVisuals ? 32 : 14;
		var hintY:Float = usingDefaultVisuals ? (FlxG.height - 132) : (FlxG.height - (modernMode ? 100 : 120));
		var hintFont:String = usingDefaultVisuals ? resolveLoadingFont(true) : Paths.font(modernMode ? 'loadScreen.ttf' : 'vcr.ttf');
		freeplayHintText = new FlxText(hintX, hintY, FlxG.width - hintX * 2,
			Language.getPhrase('loading_freeplay_hint', 'Presiona ENTER o toca la pantalla para modo asíncrono'), 17);
		freeplayHintText.setFormat(hintFont, 17, FlxColor.YELLOW, modernMode ? LEFT : CENTER, OUTLINE_FAST, FlxColor.BLACK);
		freeplayHintText.borderSize = 2;
		freeplayHintText.antialiasing = ClientPrefs.data.antialiasing;
		addBehindBar(freeplayHintText);

		#if MODS_ALLOWED
		Mods.pushGlobalMods();
		#end
		backend.WeekData.reloadWeekFiles(false);

		var tasks:Array<{filePath:String, key:String, cacheKey:String, label:String}> = [];
		var seenKeys:Map<String, Bool> = new Map();

		for (i in 0...backend.WeekData.weeksList.length)
		{
			var weekName:String = backend.WeekData.weeksList[i];
			var leWeek:backend.WeekData = backend.WeekData.weeksLoaded.get(weekName);
			if (leWeek == null) continue;
			if (FreeplayState.currentCategory != null && leWeek.category != FreeplayState.currentCategory) continue;
			if (!FreeplayState.matchesModFilter(leWeek, FreeplayState.currentModFilter)) continue;

			backend.WeekData.setDirectoryFromWeek(leWeek);
			var folder:String = Mods.currentModDirectory != null ? Mods.currentModDirectory : '';

			for (song in leWeek.songs)
			{
				var iconChar = Std.string(song[1]);
				if (iconChar == null || iconChar.length == 0) continue;

				var relIcon:String = Paths.fileExists('images/icons/' + iconChar + '.png', IMAGE)
					? ('images/icons/' + iconChar)
					: ('images/icons/icon-' + iconChar);
				var key = Language.getFileTranslation(relIcon) + '.png';
				var cacheKey:String = (folder.length > 0 && key.startsWith('images/icons/')) ? '$folder::$key' : key;
				if (seenKeys.exists(cacheKey)) continue;
				if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(cacheKey)))
				{
					if (!Paths.localTrackedAssets.contains(cacheKey))
						Paths.localTrackedAssets.push(cacheKey);
					seenKeys.set(cacheKey, true);
					continue;
				}

				var filePath:String = Paths.getPath(key, IMAGE, null, true);
				if (!FileSystem.exists(filePath) && !OpenFlAssets.exists(filePath, IMAGE))
				{
					key = Language.getFileTranslation('images/icons/icon-face') + '.png';
					cacheKey = (folder.length > 0 && key.startsWith('images/icons/')) ? '$folder::$key' : key;
					if (seenKeys.exists(cacheKey)) continue;
					if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(cacheKey)))
					{
						if (!Paths.localTrackedAssets.contains(cacheKey))
							Paths.localTrackedAssets.push(cacheKey);
						seenKeys.set(cacheKey, true);
						continue;
					}
					filePath = Paths.getPath(key, IMAGE, null, true);
				}

				seenKeys.set(cacheKey, true);
				tasks.push({filePath: filePath, key: key, cacheKey: cacheKey, label: iconChar});
			}
		}
		Mods.loadTopMod();

		loaded = 0;
		loadMax = tasks.length;
		initialThreadCompleted = true;

		if (loadMax == 0)
		{
			freeplayThreadDone = true;
			return;
		}

		Thread.create(function()
		{
			for (t in tasks)
			{
				if (freeplaySkipRequested) break;
				while (!freeplaySkipRequested)
				{
					freeplayQueueMutex.acquire();
					var qLen:Int = freeplayQueue.length;
					freeplayQueueMutex.release();
					if (qLen < 48) break;
					Sys.sleep(0.002);
				}
				if (freeplaySkipRequested) break;

				var bytes:haxe.io.Bytes = null;
				var isAsset = false;
				try
				{
					#if sys
					if (FileSystem.exists(t.filePath))
						bytes = sys.io.File.getBytes(t.filePath);
					else
					#end
					if (OpenFlAssets.exists(t.filePath, IMAGE))
						isAsset = true;
				}
				catch (_:Dynamic)
				{
					bytes = null;
				}

				if (freeplaySkipRequested)
				{
					bytes = null;
					break;
				}

				freeplayQueueMutex.acquire();
				freeplayQueue.push({filePath: t.filePath, key: t.key, cacheKey: t.cacheKey, bytes: bytes, isAsset: isAsset, label: t.label});
				freeplayQueueMutex.release();
			}
			freeplayThreadDone = true;
		});
	}

	function buildCancelLoadButton()
	{
		#if !android
		FlxG.mouse.visible = true;
		#end
		var btnW:Int = #if mobile 116 #else 126 #end;
		var btnH:Int = #if mobile 38 #else 32 #end;
		var bx:Float = FlxG.width - btnW - 18;
		var by:Float = 14;
		var label:String = #if mobile Language.getPhrase('loading_cancel', 'Cancel') #else Language.getPhrase('loading_cancel_esc', 'Cancel [ESC]') #end;

		cancelLoadBtn = online.OnlineUiKit.styleModernButton(
			new backend.ui.MiuixUI.MiuixButton(bx, by, btnW, btnH, label, function()
			{
				cancelLoading();
			}, 0xBA242424, 0xE6C62828, 0xFFFFFFFF, 10, 13),
			0xBA242424, 0xE6C62828, 0x38FFFFFF, 0xFFFFFFFF, 10
		);
		add(cancelLoadBtn);
	}

	function cancelLoading()
	{
		if (transitioning || _cancelTriggered || _exitCurtainActive) return;
		_pendingDefaultExitFade = false;
		_cancelTriggered = true;
		transitioning = true;
		dontUpdate = true;
		finishedLoading = true;
		freeplaySkipRequested = true;

		// invalidate active preload session so background threads abort without leaking RAM
		loadSessionId++;
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		initialThreadCompleted = true;
		isIntrusive = false;
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();

		freeplayQueueMutex.acquire();
		freeplayQueue = [];
		freeplayQueueMutex.release();

		FlxG.sound.play(Paths.sound('cancelMenu'), 0.65);
		Controls.suppressBack(0.25);

		if (online.OnlineManager.isInMatch())
		{
			online.OnlineManager.exitMatchToLobby();
			if (online.OnlineManager.connected && online.OnlineManager.room != null)
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			else
				MusicBeatState.switchState(new online.states.OnlineMenuState());
			return;
		}

		FlxG.sound.playMusic(Paths.music('freakyMenu'));
		if (freeplayMode)
		{
			MusicBeatState.switchState(new MainMenuState());
		}
		else if (PlayState.isStoryMode)
		{
			PlayState.isStoryMode = false;
			MusicBeatState.switchState(new StoryMenuState());
		}
		else
		{
			MusicBeatState.switchState(new FreeplayState());
		}
	}

	function collectScriptLoadingBg()
	{
		_loadingOverlaySprites = [];
		for (m in members)
		{
			if (m == null || m == barGroup || !Std.isOfType(m, FlxSprite))
				continue;
			var spr:FlxSprite = cast m;
			if (spr.graphic == null || spr.frameWidth < 960 || spr.frameHeight < 540)
				continue;
			// skip 1x1 stretched solid backgrounds, but keep real scaled 16:9 artwork so it centers with ambient blur
			if (spr.frameWidth <= 16 || spr.frameHeight <= 16)
				continue;
			var alignedX = (Math.abs(spr.x) <= 8) || (Math.abs(spr.x - (FlxG.width - spr.width) * 0.5) <= 8);
			var alignedY = (Math.abs(spr.y) <= 8) || (Math.abs(spr.y - (FlxG.height - spr.height) * 0.5) <= 8);
			if (alignedX && alignedY)
			{
				if (_loadingBgSprite == null)
				{
					_loadingBgSprite = spr;
					_loadingBgCacheKey = 'hscript_loading_' + (spr.graphic.key != null ? spr.graphic.key : 'bg');
				}
				else
				{
					_loadingOverlaySprites.push(spr);
				}
			}
		}
		if (_loadingBgSprite != null)
		{
			if (_loadingBlackFloor == null)
			{
				_loadingBlackFloor = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
				var idx:Int = members.indexOf(_loadingBgSprite);
				insert(idx >= 0 ? idx : 0, _loadingBlackFloor);
			}
			refitLoadingWidescreen();
		}
	}

	function refitLoadingWidescreen()
	{
		if (_loadingBlackFloor != null)
		{
			_loadingBlackFloor.scale.set(FlxG.width, FlxG.height);
			_loadingBlackFloor.updateHitbox();
			_loadingBlackFloor.setPosition(0, 0);
		}
		var oldAmbient:FlxSprite = _loadingAmbientSprite;
		_loadingAmbientSprite = null;
		if (_loadingBgSprite != null && _loadingBgSprite.graphic != null)
		{
			_loadingAmbientSprite = backend.WidescreenUtil.fitWithAmbientBlur(_loadingBgSprite, function(amb) {
				var idx:Int = members.indexOf(_loadingBgSprite);
				insert(idx >= 0 ? idx : 0, amb);
			}, _loadingBgCacheKey);
		}
		if (oldAmbient != null)
		{
			remove(oldAmbient, true);
			oldAmbient.destroy();
		}
		for (ov in _loadingOverlaySprites)
		{
			if (ov != null && ov.graphic != null && ov.frameWidth > 0 && ov.frameHeight > 0)
			{
				var containScale = Math.min(FlxG.width / ov.frameWidth, FlxG.height / ov.frameHeight);
				ov.scale.set(containScale, containScale);
				ov.updateHitbox();
				ov.screenCenter();
			}
		}
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		refitLoadingWidescreen();
		if (uliBgScrim != null)
		{
			uliBgScrim.setGraphicSize(FlxG.width, FlxG.height);
			uliBgScrim.updateHitbox();
			uliBgScrim.setPosition(0, 0);
		}
		if (uliExitCurtain != null)
		{
			uliExitCurtain.scale.set(FlxG.width, FlxG.height);
			uliExitCurtain.updateHitbox();
			uliExitCurtain.setPosition(0, 0);
		}
		if (cancelLoadBtn != null)
			cancelLoadBtn.setPosition(FlxG.width - cancelLoadBtn.width - 18, 14);
		if (modernMode && usingDefaultVisuals)
		{
			uliBarW = FlxG.width - 64;
			var barX:Float = 32;
			var barY:Float = FlxG.height - 34;
			if (uliBarTrack != null)
			{
				uliBarTrack.setPosition(barX, barY);
				uliBarTrack.setGraphicSize(uliBarW, uliBarH);
				uliBarTrack.updateHitbox();
			}
			if (uliBarFill != null)
			{
				uliBarFill.setPosition(barX, barY);
				uliBarFill.setGraphicSize(uliBarW, uliBarH);
				uliBarFill.updateHitbox();
			}
			if (uliBarGlow != null)
			{
				uliBarGlow.setPosition(barX - 6, barY - 6);
				uliBarGlow.setGraphicSize(uliBarW + 12, uliBarH + 12);
				uliBarGlow.updateHitbox();
			}
			var runnerRightBound:Float = FlxG.width - 28;
			if (uliMicStand != null)
			{
				uliMicStand.x = FlxG.width - uliMicStand.width - 36;
				uliMicStand.y = barY - uliMicStand.height - 14;
				runnerRightBound = uliMicStand.x - 18;
				if (uliRunner != null)
				{
					uliRunner.x = uliMicStand.x + 35;
					_runnerBaseY = uliMicStand.y + 37 - uliRunner.height;
					uliRunner.y = _runnerBaseY;
				}
			}
			var pctX:Float = runnerRightBound - 178;
			var leftMaxW = Math.max(320, pctX - 48);
			if (loadHeaderText != null)
			{
				loadHeaderText.fieldWidth = FlxG.width - 178;
				loadHeaderText.setPosition(28, 16);
			}
			if (loadPercentText != null)
				loadPercentText.setPosition(pctX, barY - 12 - loadPercentText.height);
			if (loadTipText != null)
			{
				loadTipText.fieldWidth = leftMaxW;
				loadTipText.setPosition(32, barY - 12 - loadTipText.height);
			}
			if (loadDetailText != null && loadTipText != null)
			{
				loadDetailText.fieldWidth = leftMaxW;
				loadDetailText.setPosition(32, loadTipText.y - 6 - loadDetailText.height);
			}
			if (freeplayHintText != null)
			{
				freeplayHintText.fieldWidth = FlxG.width - 64;
				freeplayHintText.setPosition(32, FlxG.height - 132);
			}
		}
		else
		{
			if (barBack != null)
			{
				barBack.y = FlxG.height - 10;
				barBack.scale.set(FlxG.width, 10);
				barBack.updateHitbox();
			}
			if (bar != null)
			{
				barWidth = FlxG.width;
				bar.y = FlxG.height - 10;
			}
			if (loadBarKnob != null)
				loadBarKnob.y = FlxG.height - 10;
			if (loadHeaderText != null)
				loadHeaderText.fieldWidth = FlxG.width - 150;
			if (loadPercentText != null)
				loadPercentText.setPosition(FlxG.width - 220, FlxG.height - 46);
			if (loadDetailText != null)
			{
				loadDetailText.fieldWidth = FlxG.width - 240;
				loadDetailText.setPosition(14, FlxG.height - 72);
			}
			if (loadTipText != null)
			{
				loadTipText.fieldWidth = FlxG.width - 240;
				loadTipText.setPosition(14, FlxG.height - 42);
			}
			if (freeplayHintText != null)
			{
				freeplayHintText.fieldWidth = FlxG.width - 28;
				freeplayHintText.setPosition(14, FlxG.height - (modernMode ? 100 : 120));
			}
		}
	}

	function addBehindBar(obj:flixel.FlxBasic)
	{
		insert(members.indexOf(barGroup), obj);
	}

	var transitioning:Bool = false;
	var _readyFramesRendered:Int = 0;
	var _allAssetsReady:Bool = false;
	var _lastPercentStr:String = '';
	var _lastDetailStr:String = '';
	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (dontUpdate) return;

		if (silentNonIntrusive)
		{
			_silentElapsed += elapsed;
			if (_silentElapsed >= 0.35 && _silentHintTxt == null)
			{
				_silentHintTxt = new FlxText(FlxG.width - 210, FlxG.height - 38, 194, Language.getPhrase('loading_preparing', 'Loading...'), 16);
				_silentHintTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xCCFFFFFF, RIGHT, FlxTextBorderStyle.OUTLINE, 0xCC000000);
				_silentHintTxt.scrollFactor.set();
				add(_silentHintTxt);
			}
			if (!transitioning && checkLoaded())
			{
				transitioning = true;
				onLoad();
			}
			return;
		}

		if (!transitioning)
		{
			if (FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				cancelLoading();
				return;
			}
			if (freeplayMode)
			{
				var clickedCancel:Bool = (cancelLoadBtn != null && FlxG.mouse.overlaps(cancelLoadBtn));
				if (FlxG.keys.justPressed.ENTER || controls.ACCEPT || (FlxG.mouse.justPressed && !clickedCancel))
				{
					freeplaySkipRequested = true;
					freeplayQueueMutex.acquire();
					freeplayQueue = [];
					freeplayQueueMutex.release();
					FreeplayState.preloadAllOnCreate = false;
					loaded = 0;
					loadMax = 0;
					decodedCount = 0;
					decodeTotal = 0;
					transitioning = true;
					finishedLoading = true;
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
					MusicBeatState.switchState(target);
					return;
				}

				var startT:Float = haxe.Timer.stamp();
				var processed = 0;
				while (processed < 6 && (haxe.Timer.stamp() - startT) < 0.006)
				{
					var item:{filePath:String, key:String, cacheKey:String, bytes:haxe.io.Bytes, isAsset:Bool, label:String} = null;
					freeplayQueueMutex.acquire();
					if (freeplayQueue.length > 0) item = freeplayQueue.shift();
					freeplayQueueMutex.release();

					if (item == null) break;
					var bmp:BitmapData = null;
					try
					{
						if (item.bytes != null)
							bmp = BitmapData.fromBytes(item.bytes);
						else if (item.isAsset && OpenFlAssets.exists(item.filePath, IMAGE))
							bmp = OpenFlAssets.getBitmapData(item.filePath, false);
					}
					catch (_:Dynamic)
					{
						bmp = null;
					}
					if (bmp != null)
						Paths.cacheBitmap(item.key, null, bmp, #if android false #else true #end, item.cacheKey);
					lastLoadedAsset = item.label;
					loaded++;
					processed++;
				}

				if ((loadMax == 0 && freeplayElapsed >= 0.25) || (loadMax > 0 && loaded >= loadMax && freeplayThreadDone))
				{
					FreeplayState.preloadAllOnCreate = true;
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
					onLoad();
					return;
				}
				freeplayElapsed += elapsed;
				intendedPercent = (loadMax > 0) ? Math.min(1, loaded / loadMax) : 1;
			}
			else
			{
				if (!_allAssetsReady && !finishedLoading && checkLoaded())
					_allAssetsReady = true;

				var totalUnits:Int = getTotalWorkUnits();
				var doneUnits:Int = getDoneWorkUnits();
				intendedPercent = _allAssetsReady ? 1 : ((totalUnits > 0) ? Math.min(0.99, doneUnits / totalUnits) : 0);

				if (_allAssetsReady && !finishedLoading)
				{
					if (stateChangeDelay <= 0)
					{
						if (usingDefaultVisuals)
						{
							var nowReady:Float = haxe.Timer.stamp();
							var rDt:Float = (_lastVisualStamp > 0) ? FlxMath.bound(nowReady - _lastVisualStamp, 0.001, 0.08) : elapsed;
							_readyGraceTime += rDt;
							if (!_exitCurtainActive)
							{
								if (curPercent >= 0.992 || _readyGraceTime >= 0.28)
								{
									curPercent = 1;
									_exitCurtainActive = true;
									if (cancelLoadBtn != null) cancelLoadBtn.active = false;
									if (uliExitCurtain != null)
									{
										uliExitCurtain.visible = true;
										uliExitCurtain.alpha = 0;
										FlxTween.tween(uliExitCurtain, {alpha: 1}, 0.34, {
											ease: FlxEase.quadInOut,
											onComplete: function(_) { _exitCurtainDone = true; }
										});
									}
									else
									{
										_exitCurtainDone = true;
									}
								}
							}
							else if (_exitCurtainDone)
							{
								_exitCurtainFrames++;
								if (_exitCurtainFrames >= 2)
								{
									_pendingDefaultExitFade = Std.isOfType(target, PlayState);
									transitioning = true;
									onLoad();
									return;
								}
							}
						}
						else
						{
							curPercent = 1;
							_readyFramesRendered++;
							if (_readyFramesRendered >= 3)
							{
								transitioning = true;
								onLoad();
								return;
							}
						}
					}
					else
					{
						stateChangeDelay = Math.max(0, stateChangeDelay - elapsed);
					}
				}
			}
		}

		var animDt = FlxMath.bound(elapsed, 0.001, 0.045);

		if (curPercent != intendedPercent)
		{
			if (Math.abs(curPercent - intendedPercent) < 0.001) curPercent = intendedPercent;
			else curPercent = FlxMath.lerp(intendedPercent, curPercent, Math.exp(-(usingDefaultVisuals ? animDt : elapsed) * (usingDefaultVisuals ? (_allAssetsReady ? 16.0 : 9.5) : 18)));

			bar.scale.x = barWidth * curPercent;
			bar.updateHitbox();
		}

		if (usingDefaultVisuals)
		{
			_runnerTime += animDt;
			if (uliBarFill != null && uliBarFill.clipRect != null)
			{
				var fillPx = Math.max(0, uliBarW * curPercent);
				uliBarFill.visible = (fillPx >= 1.5);
				if (uliBarFill.visible)
				{
					uliBarFill.clipRect.set(0, 0, fillPx, uliBarH);
					uliBarFill.clipRect = uliBarFill.clipRect;
				}
				if (uliBarShimmer != null && uliBarShimmer.clipRect != null)
				{
					if (fillPx >= 12.0)
					{
						var shimW:Float = uliBarShimmer.width;
						_shimmerPos += animDt * Math.max(320.0, fillPx * 1.15);
						if (_shimmerPos > fillPx + 40.0)
							_shimmerPos = -shimW;
						var sx:Float = uliBarFill.x + _shimmerPos;
						var clipLeft = Math.max(0.0, uliBarFill.x - sx);
						var clipRight = Math.min(shimW, (uliBarFill.x + fillPx) - sx);
						var clipW:Float = clipRight - clipLeft;
						if (clipW > 1.0)
						{
							uliBarShimmer.visible = true;
							uliBarShimmer.x = sx;
							uliBarShimmer.clipRect.set(clipLeft, 0, clipW, uliBarH);
							uliBarShimmer.clipRect = uliBarShimmer.clipRect;
						}
						else
							uliBarShimmer.visible = false;
					}
					else
						uliBarShimmer.visible = false;
				}
				if (uliBarGlow != null)
				{
					uliBarGlow.visible = (fillPx >= 8.0);
					uliBarGlow.x = uliBarFill.x + fillPx - uliBarGlow.width * 0.55;
					uliBarGlow.alpha = 0.78 + Math.sin(_runnerTime * 8.0) * 0.22;
				}
				if (uliBarParticles != null)
				{
					if (fillPx >= 10.0 && !_exitCurtainActive && curPercent < 0.998)
					{
						_partSpawnAccum += animDt;
						while (_partSpawnAccum >= 0.036)
						{
							_partSpawnAccum -= 0.036;
							var idx:Int = _partCursor;
							_partCursor = (_partCursor + 1) % uliBarParticles.length;
							var sp = uliBarParticles[idx];
							sp.x = uliBarFill.x + fillPx - FlxG.random.float(0.0, 12.0);
							sp.y = uliBarFill.y + FlxG.random.float(-1.0, uliBarH - 5.0);
							var sc:Float = FlxG.random.float(0.55, 1.15);
							sp.scale.set(sc, sc);
							sp.color = FlxG.random.bool(45) ? 0xFFFFFFFF : 0xFF7AD8FF;
							sp.alpha = 0.85;
							sp.visible = true;
							_partVx[idx] = -FlxG.random.float(18.0, 54.0);
							_partVy[idx] = -FlxG.random.float(16.0, 44.0);
							_partLife[idx] = 0.0;
							_partMaxLife[idx] = FlxG.random.float(0.32, 0.58);
							_partScale[idx] = sc;
						}
					}
					for (i in 0...uliBarParticles.length)
					{
						var sp = uliBarParticles[i];
						if (!sp.visible) continue;
						_partLife[i] += animDt;
						if (_partLife[i] >= _partMaxLife[i])
						{
							sp.visible = false;
							continue;
						}
						var t = _partLife[i] / _partMaxLife[i];
						sp.x += _partVx[i] * animDt;
						sp.y += _partVy[i] * animDt;
						_partVy[i] -= 12.0 * animDt;
						sp.alpha = (1.0 - t) * 0.85;
						var s:Float = _partScale[i] * (1.0 - t * 0.45);
						sp.scale.set(s, s);
					}
				}
			}
			if (uliRunner != null)
				uliRunner.y = _runnerBaseY + Math.sin(_runnerTime * 9.0) * 1.5;
		}

		#if HSCRIPT_ALLOWED
		if(hscript != null)
		{
			if(hscript.exists('onUpdate')) hscript.call('onUpdate', [elapsed]);
			return;
		}
		#end

		if (loadBarKnob != null && !usingDefaultVisuals)
			loadBarKnob.x = Math.max(0, (FlxG.width - loadBarKnob.width) * curPercent);
		if (loadPercentText != null)
		{
			var pct = Math.floor(curPercent * 10000) / 100;
			var pctStr:String = (pct % 1 == 0) ? (pct + '.00%') : (((pct * 10) % 1 == 0) ? (pct + '0%') : (pct + '%'));
			if (pctStr != _lastPercentStr)
			{
				_lastPercentStr = pctStr;
				loadPercentText.text = pctStr;
			}
		}
		if (loadDetailText != null)
		{
			var dispDone:Int = freeplayMode ? loaded : getDoneWorkUnits();
			var dispMax:Int = freeplayMode ? loadMax : getTotalWorkUnits();
			var detStr:String = _allAssetsReady
				? Language.getPhrase('loading_ready', 'Ready!')
				: ((dispMax > 0) ? Language.getPhrase('loading_assets_count', 'Assets: {1} / {2}', [dispDone, dispMax]) + ' ($lastLoadedAsset)' : Language.getPhrase('loading_preparing', 'Preparing assets...'));
			if (detStr != _lastDetailStr)
			{
				_lastDetailStr = detStr;
				loadDetailText.text = detStr;
				if (_allAssetsReady)
					backend.DebugTrace.code('LD:READY_100', detStr);
				if (usingDefaultVisuals && loadTipText != null)
				{
					loadDetailText.drawFrame(true);
					loadDetailText.y = loadTipText.y - 6 - loadDetailText.height;
				}
			}
		}
	}

	override function destroy()
	{
		backend.DebugTrace.code('LD:DESTROY_IN');
		freeplaySkipRequested = true;
		freeplayQueueMutex.acquire();
		freeplayQueue = [];
		freeplayQueueMutex.release();
		backend.DebugTrace.code('LD:DESTROY_OUT');
		#if HSCRIPT_ALLOWED
		if(hscript != null)
		{
			if(hscript.exists('onDestroy')) hscript.call('onDestroy');
			hscript.destroy();
		}
		hscript = null;
		#end
		super.destroy();
	}
	
	var finishedLoading:Bool = false;
	function onLoad()
	{
		if (_cancelTriggered) return;
		backend.DebugTrace.code('LD:ONLOAD_IN');
		_loaded();

		if (stopMusic && FlxG.sound.music != null)
			FlxG.sound.music.stop();

		transitioning = true;
		finishedLoading = true;

		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		#if (cpp && android)
		// reclaim LoadingState's temporary decode buffers before PlayState.create loads heavy Lua stage/character sheets
		cpp.vm.Gc.run(false);
		#end
		backend.DebugTrace.code('LD:SWITCH_TARGET');
		MusicBeatState.switchState(target);
	}

	static function _loaded()
	{
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		initialThreadCompleted = true;
		isIntrusive = false;

		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();
	}

	public static function checkLoaded():Bool
	{
		var batch:Array<{cacheKey:String, bytes:haxe.io.Bytes, image:lime.graphics.Image, file:String, isAsset:Bool}> = [];
		mutex.acquire();
		var keys:Array<String> = [for (k in requestedBitmapBytes.keys()) k];
		for (k in keys)
		{
			var item = requestedBitmapBytes.get(k);
			var cacheKey:String = originalBitmapKeys.get(k);
			requestedBitmapBytes.remove(k);
			originalBitmapKeys.remove(k);
			if (item != null && cacheKey != null)
			{
				if ((item.image != null || item.bytes != null) && pendingDecodedImages > 0)
					pendingDecodedImages--;
				batch.push({cacheKey: cacheKey, bytes: item.bytes, image: item.image, file: item.file, isAsset: item.isAsset});
			}
		}
		mutex.release();

		var startT:Float = haxe.Timer.stamp();
		for (i in 0...batch.length)
		{
			var item = batch[i];
			var cneAssetId:String = null;
			mutex.acquire();
			cneAssetId = codenameBitmapTargets.get(item.cacheKey);
			if (cneAssetId != null)
				codenameBitmapTargets.remove(item.cacheKey);
			mutex.release();

			if (cneAssetId != null)
			{
				if (!backend.CNECompact.CneAssets.hasCachedBitmap(cneAssetId))
				{
					var bitmap:BitmapData = null;
					try
					{
						if (item.image != null)
							bitmap = BitmapData.fromImage(item.image);
						else if (item.bytes != null)
							bitmap = BitmapData.fromBytes(item.bytes);
						else if (item.isAsset && OpenFlAssets.exists(item.file, IMAGE))
							bitmap = OpenFlAssets.getBitmapData(item.file, false);
					}
					catch (_:Dynamic)
					{
						bitmap = null;
					}
					if (bitmap != null)
					{
						try
						{
							var cneLow = cneAssetId.toLowerCase();
							var keepCpuPixels = cneLow.contains('game/notes/') || cneLow.contains('icons/') || (bitmap.width * bitmap.height) < 262144;
							if (!keepCpuPixels && FlxG.stage != null && FlxG.stage.context3D != null)
							{
								@:privateAccess
								{
									bitmap.lock();
									if (bitmap.__texture == null && bitmap.image != null)
									{
										bitmap.image.premultiplied = true;
										bitmap.getTexture(FlxG.stage.context3D);
									}
									if (bitmap.__texture != null)
									{
										bitmap.__surface = null;
										bitmap.disposeImage();
										if (bitmap.image != null)
										{
											bitmap.image.data = null;
											bitmap.image = null;
										}
										bitmap.readable = false;
									}
								}
							}
						}
						catch (_:Dynamic) {}
						backend.CNECompact.CneAssets.cacheExternalBitmap(cneAssetId, bitmap);
					}
				}
			}
			else if (!Paths.isGraphicValid(Paths.currentTrackedAssets.get(item.cacheKey)))
			{
				var bitmap:BitmapData = null;
				try
				{
					if (item.image != null)
						bitmap = BitmapData.fromImage(item.image);
					else if (item.bytes != null)
						bitmap = BitmapData.fromBytes(item.bytes);
					else if (item.isAsset && OpenFlAssets.exists(item.file, IMAGE))
						bitmap = OpenFlAssets.getBitmapData(item.file, false);
				}
				catch (_:Dynamic)
				{
					bitmap = null;
				}
				var allowGpuDecode = !item.cacheKey.contains('icons/');
				if (bitmap == null || Paths.cacheBitmap(item.cacheKey, null, bitmap, allowGpuDecode, item.cacheKey) == null)
					trace('failed to cache image ${item.cacheKey}');
			}
			else
			{
				if (!Paths.localTrackedAssets.contains(item.cacheKey))
					Paths.localTrackedAssets.push(item.cacheKey);
			}
			item.bytes = null;
			item.image = null;
			decodedCount++;
			var shortName:String = item.cacheKey;
			var slashIdx:Int = shortName.lastIndexOf('/');
			if (slashIdx >= 0) shortName = shortName.substr(slashIdx + 1);
			lastLoadedAsset = 'texture $shortName';

			if ((haxe.Timer.stamp() - startT) >= 0.012 && i + 1 < batch.length)
			{
				mutex.acquire();
				for (rem in (i + 1)...batch.length)
				{
					var r = batch[rem];
					if (!requestedBitmapBytes.exists(r.cacheKey))
					{
						requestedBitmapBytes.set(r.cacheKey, {bytes: r.bytes, image: r.image, file: r.file, isAsset: r.isAsset});
						if (r.image != null || r.bytes != null) pendingDecodedImages++;
						originalBitmapKeys.set(r.cacheKey, r.cacheKey);
					}
				}
				mutex.release();
				return false;
			}
		}

		// drain audio decode jobs on the MAIN THREAD
		var soundBatch:Array<{file:String, baseFile:String, bytes:haxe.io.Bytes, cneId:String, label:String}> = [];
		mutex.acquire();
		var maxSoundsThisFrame:Int = #if android 1 #else 2 #end;
		while (pendingMainSounds.length > 0 && soundBatch.length < maxSoundsThisFrame)
			soundBatch.push(pendingMainSounds.shift());
		mutex.release();
		for (sJob in soundBatch)
		{
			if (sJob == null || sJob.file == null) continue;
			if (sJob.cneId != null)
			{
				if (!backend.CNECompact.CneAssets.hasCachedSound(sJob.cneId))
				{
					var cneSnd:Sound = null;
					try
					{
						if (sJob.bytes != null)
						{
							var ab = Paths.safeAudioBufferFromBytes(sJob.bytes);
							if (ab != null) cneSnd = Sound.fromAudioBuffer(ab);
						}
						if (cneSnd == null)
							cneSnd = Paths.tryLoadSoundPath(sJob.file);
					}
					catch (_:Dynamic) { cneSnd = null; }
					if (backend.CNECompact.CneAssets.isSoundValid(cneSnd))
						backend.CNECompact.CneAssets.cacheExternalSound(sJob.cneId, cneSnd);
				}
				sJob.bytes = null;
				lastLoadedAsset = 'sound ' + (sJob.label != null ? sJob.label : sJob.cneId);
				continue;
			}
			if (!Paths.currentTrackedSounds.exists(sJob.file) || Paths.currentTrackedSounds.get(sJob.file) == null)
			{
				var snd:Sound = null;
				if (sJob.bytes != null)
				{
					try
					{
						var ab = Paths.safeAudioBufferFromBytes(sJob.bytes);
						if (ab != null) snd = Sound.fromAudioBuffer(ab);
					}
					catch (_:Dynamic) { snd = null; }
				}
				if (snd == null)
					snd = Paths.tryLoadSoundPath(sJob.file);
				if (snd == null && sJob.baseFile != null && sJob.baseFile != sJob.file)
					snd = Paths.tryLoadSoundPath(sJob.baseFile);
				if (snd != null)
					Paths.currentTrackedSounds.set(sJob.file, snd);
			}
			sJob.bytes = null;
			if (!Paths.localTrackedAssets.contains(sJob.file))
				Paths.localTrackedAssets.push(sJob.file);
			var sName:String = sJob.file;
			var sl:Int = sName.lastIndexOf('/');
			if (sl >= 0) sName = sName.substr(sl + 1);
			lastLoadedAsset = 'sound $sName';
		}

		mutex.acquire();
		var hasPendingBitmaps:Bool = requestedBitmapBytes.keys().hasNext();
		var hasPendingSounds = (pendingMainSounds.length > 0);
		var isDone = (loaded >= loadMax && initialThreadCompleted && !hasPendingBitmaps && !hasPendingSounds);
		mutex.release();
		return isDone;
	}

	public static function loadNextDirectory()
	{
		var directory = 'shared';
		var weekDir:String = StageData.forceNextDirectory;
		StageData.forceNextDirectory = null;

		if (weekDir != null && weekDir.length > 0 && weekDir != '') directory = weekDir;

		Paths.setCurrentLevel(directory);
		trace('Setting asset folder to ' + directory);
	}

	static var isIntrusive:Bool = false;
	static function getNextState(target:FlxState, stopMusic = false, intrusive:Bool = true):FlxState
	{
		#if !SHOW_LOADING_SCREEN
		intrusive = false;
		#end
		if (Std.isOfType(target, PlayState) && PlayState.instance != null
			&& (PlayState.instance.inOnGameOver || PlayState.instance.isDead || substates.GameOverSubstate.instance != null))
		{
			intrusive = false;
		}

		LoadingState.isIntrusive = intrusive;
		_ensurePool();
		loadNextDirectory();

		if(intrusive)
			return new LoadingState(target, stopMusic);
		
		if (stopMusic && FlxG.sound.music != null)
			FlxG.sound.music.stop();

		// if already loaded (e.g. GameOver retry), switch immediately without any extra state
		if (checkLoaded())
		{
			_loaded();
			return target;
		}
		// non-blocking fallback: pump OS frames via silent LoadingState instead of freezing main thread in Sys.sleep loop
		return new LoadingState(target, stopMusic, true);
	}

	static var imagesToPrepare:Array<String> = [];
	static var soundsToPrepare:Array<String> = [];
	static var musicToPrepare:Array<String> = [];
	static var songsToPrepare:Array<String> = [];
	public static function prepare(images:Array<String> = null, sounds:Array<String> = null, music:Array<String> = null)
	{
		mutex.acquire();
		if (images != null) imagesToPrepare = imagesToPrepare.concat(images);
		if (sounds != null) soundsToPrepare = soundsToPrepare.concat(sounds);
		if (music != null) musicToPrepare = musicToPrepare.concat(music);
		mutex.release();
	}

	static var initialThreadCompleted:Bool = true;
	static var dontPreloadDefaultVoices:Bool = false;
	static function _startPool()
	{
		if (threadPool != null)
		{
			try threadPool.shutdown() catch (_:Dynamic) {}
			threadPool = null;
		}
		_ensurePool();
	}

	static function _ensurePool()
	{
		if (threadPool != null) return;
		#if MULTITHREADED_LOADING
		var threadCount:Int = Std.int(Math.max(2, getCPUThreadsCount() - #if (DISCORD_ALLOWED && !android) 2 #else 1 #end));
		#if android
		if (mobile.StorageUtil.isUltraLowRamDevice())
			threadCount = Std.int(Math.min(threadCount, 2));
		else if (mobile.StorageUtil.isLowRamDevice())
			threadCount = Std.int(Math.min(threadCount, 3));
		#end
		#else
		var threadCount = 1;
		#end
		threadPool = new FixedThreadPool(threadCount);
	}

	static var codenameBitmapTargets:Map<String, String> = new Map();

	public static function prepareToCodenameSong(?intrusive:Bool = #if SHOW_LOADING_SCREEN true #else false #end):Void
	{
		loadSessionId++;
		var session:Int = loadSessionId;
		isIntrusive = intrusive;
		_ensurePool();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		imagesToPrepare = [];
		soundsToPrepare = [];
		musicToPrepare = [];
		songsToPrepare = [];
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();

		var chart = backend.CNECompact.pendingChart;
		var modDir:String = backend.CNECompact.activeMod;
		var diff:String = (backend.CNECompact.difficulty != null && backend.CNECompact.difficulty.length > 0)
			? backend.CNECompact.difficulty : 'normal';
		var variation:String = backend.CNECompact.variation;

		if (chart == null || chart.meta == null || chart.meta.name == null)
		{
			initialThreadCompleted = true;
			return;
		}

		if (modDir != null && modDir.length > 0)
			backend.CNECompact.ensureModMounted(modDir);
		backend.CNECompact.CnePaths.init();

		var notesOnly = ClientPrefs.data.notesOnly || (online.OnlineManager.isInMatch() && online.OnlineManager.isNotesOnlyMode());
		initialThreadCompleted = false;
		new Future<Bool>(() -> {
			var audioQueue:Array<{id:String, label:String}> = [];
			var audioSeen:Map<String, Bool> = new Map();
			var imageQueue:Array<{id:String, label:String}> = [];
			var imageSeen:Map<String, Bool> = new Map();
			var shaderWarm:Array<String> = [];

			inline function queueAudio(id:String, label:String)
			{
				if (id == null || id.length == 0 || audioSeen.exists(id)) return;
				if (backend.CNECompact.CneAssets.exists(id))
				{
					audioSeen.set(id, true);
					audioQueue.push({id: id, label: label});
				}
			}

			inline function queueImageKey(imgKey:String)
			{
				if (imgKey == null) return;
				var clean = imgKey.trim();
				if (clean.length == 0) return;
				var id:String = backend.CNECompact.CnePaths.image(clean, null, false);
				if (id == null || imageSeen.exists(id)) return;
				if (backend.CNECompact.CneAssets.exists(id))
				{
					imageSeen.set(id, true);
					var slashIdx = clean.lastIndexOf('/');
					var shortLbl = slashIdx >= 0 ? clean.substr(slashIdx + 1) : clean;
					imageQueue.push({id: id, label: shortLbl});
				}
			}

			var songName:String = chart.meta.name;
			queueAudio(backend.CNECompact.CnePaths.inst(songName, diff, variation), 'Inst');
			if (chart.meta.needsVoices != false)
			{
				queueAudio(backend.CNECompact.CnePaths.voices(songName, diff, null, variation), 'Voices');
				if (chart.strumLines != null)
				{
					for (sl in chart.strumLines)
					{
						if (sl != null && sl.vocalsSuffix != null && sl.vocalsSuffix.length > 0)
							queueAudio(backend.CNECompact.CnePaths.voices(songName, diff, sl.vocalsSuffix, variation), 'Voices' + sl.vocalsSuffix);
					}
				}
			}

			for (sKey in ['intro3', 'intro2', 'intro1', 'introGo'])
			{
				var sPath = backend.CNECompact.CnePaths.sound(sKey);
				if (sPath != null) queueAudio(sPath, sKey);
			}

			if (notesOnly)
			{
				queueImageKey('game/notes/default');
			}
			else
			{
			for (uiKey in ['game/notes/default', 'game/ready', 'game/set', 'game/go', 'game/healthBar'])
				queueImageKey(uiKey);

			// Discover initial & event-switched stages
			var stageName:String = (chart.stage != null && chart.stage.length > 0) ? chart.stage : 'stage';
			var stageNames:Array<String> = [stageName];
			if (chart.events != null)
			{
				for (ev in chart.events)
				{
					if (ev == null || ev.params == null || ev.name == null) continue;
					var evLow = ev.name.toLowerCase();
					if ((evLow == 'change stage' || evLow == 'stage change') && ev.params.length > 0 && Std.isOfType(ev.params[0], String))
					{
						var stName:String = cast(ev.params[0], String).trim();
						if (stName.length > 0 && !stageNames.contains(stName))
							stageNames.push(stName);
					}
				}
			}
			for (stageName in stageNames)
			{
				try
				{
					var stageXmlPath = backend.CNECompact.CnePaths.xml('stages/' + stageName);
					if (backend.CNECompact.CneAssets.exists(stageXmlPath))
					{
						var xmlRoot = Xml.parse(backend.CNECompact.CneAssets.getText(stageXmlPath)).firstElement();
						if (xmlRoot != null)
						{
							var folder:String = xmlRoot.exists('folder') ? xmlRoot.get('folder').trim() : '';
							if (folder.length > 0 && !folder.endsWith('/')) folder += '/';
							function scanStageEl(el:Xml)
							{
								if (el == null) return;
								for (child in el.elements())
								{
									var n = child.nodeName;
									if (n == 'high-memory' || n == 'low-memory')
										scanStageEl(child);
									else if ((n == 'sprite' || n == 'spr' || n == 'sparrow') && child.exists('sprite'))
										queueImageKey(folder + child.get('sprite'));
								}
							}
							scanStageEl(xmlRoot);
						}
					}
				}
				catch (_:Dynamic) {}
			}

			// Discover strumLine & event-switched characters
			var charNames:Array<String> = [];
			if (chart.strumLines != null)
			{
				for (sl in chart.strumLines)
				{
					if (sl == null || sl.characters == null) continue;
					for (ch in sl.characters)
						if (ch != null && ch.trim().length > 0 && !charNames.contains(ch.trim()))
							charNames.push(ch.trim());
				}
			}
			if (chart.events != null)
			{
				for (ev in chart.events)
				{
					if (ev == null || ev.params == null) continue;
					var evName:String = ev.name != null ? ev.name.toLowerCase() : '';
					if (evName == 'change character' || evName == 'change characters')
					{
						for (p in ev.params)
						{
							if (Std.isOfType(p, String))
							{
								for (part in cast(p, String).split(','))
								{
									var s = part.trim();
									if (s.length > 0 && !charNames.contains(s)) charNames.push(s);
								}
							}
						}
					}
				}
			}

			for (ch in charNames)
			{
				var queuedChar = false;
				try
				{
					var chXmlPath = backend.CNECompact.CnePaths.xml('characters/' + ch);
					if (backend.CNECompact.CneAssets.exists(chXmlPath))
					{
						var cEl = Xml.parse(backend.CNECompact.CneAssets.getText(chXmlPath)).firstElement();
						if (cEl != null)
						{
							var imgSprite:String = (cEl.exists('sprite') && cEl.get('sprite').trim().length > 0) ? cEl.get('sprite').trim() : ch;
							var iconName:String = (cEl.exists('icon') && cEl.get('icon').trim().length > 0) ? cEl.get('icon').trim() : ch;
							queueImageKey('characters/' + imgSprite);
							queueImageKey('characters/' + imgSprite + '/spritemap1');
							queueImageKey('characters/' + imgSprite + '/spritemap');
							queueImageKey('icons/' + iconName);
							queuedChar = true;
						}
					}
				}
				catch (_:Dynamic) {}
				if (!queuedChar)
				{
					queueImageKey('characters/' + ch);
					queueImageKey('icons/' + ch);
				}
			}

			// Discover images/sounds/shaders referenced in stage & song scripts
			inline function scanCodenameScript(code:String)
			{
				if (code == null || code.length == 0) return;
				var imgRe = ~/Paths\.(?:image|getFrames)\s*\(\s*['"]([^'"]+)['"]/g;
				var pos = 0;
				while (imgRe.matchSub(code, pos))
				{
					queueImageKey(imgRe.matched(1));
					var mp = imgRe.matchedPos();
					pos = mp.pos + mp.len;
				}
				var shRe = ~/new\s+(?:CustomShader|FunkinShader)\s*\(\s*['"]([^'"]+)['"]/g;
				pos = 0;
				while (shRe.matchSub(code, pos))
				{
					var shName = shRe.matched(1).trim();
					if (shName.length > 0 && !shaderWarm.contains(shName)) shaderWarm.push(shName);
					var mp = shRe.matchedPos();
					pos = mp.pos + mp.len;
				}
			}

			try
			{
				var scriptCandidates:Array<String> = [
					backend.CNECompact.CnePaths.script('data/stages/' + stageName),
					backend.CNECompact.CnePaths.script('data/global')
				];
				inline function addFolderScripts(folder:String)
				{
					for (id in backend.CNECompact.CnePaths.getFolderContent(folder, true, backend.CNECompact.CneAssetSource.MODS))
					{
						if (id == null) continue;
						var low = id.toLowerCase();
						if (low.endsWith('.hx') || low.endsWith('.hscript') || low.endsWith('.hsc') || low.endsWith('.hxs'))
							scriptCandidates.push(id);
					}
				}
				addFolderScripts('songs');
				addFolderScripts('songs/' + songName + '/scripts');
				addFolderScripts('data/scripts');
				var scannedScripts:Map<String, Bool> = new Map();
				for (scPath in scriptCandidates)
				{
					if (scPath == null || scannedScripts.exists(scPath)) continue;
					scannedScripts.set(scPath, true);
					if (backend.CNECompact.CneAssets.exists(scPath))
						scanCodenameScript(backend.CNECompact.CneAssets.getText(scPath));
				}
			}
			catch (_:Dynamic) {}

			if (ClientPrefs.data.shaders)
			{
				for (shName in shaderWarm)
				{
					try
					{
						var fPath = backend.CNECompact.CnePaths.fragShader(shName);
						if (backend.CNECompact.CneAssets.exists(fPath))
							shaders.ShaderCompat.transpileFragment(backend.CNECompact.CneAssets.getText(fPath));
						var vPath = backend.CNECompact.CnePaths.vertShader(shName);
						if (backend.CNECompact.CneAssets.exists(vPath))
							shaders.ShaderCompat.transpileVertex(backend.CNECompact.CneAssets.getText(vPath));
					}
					catch (_:Dynamic) {}
				}
			}
			} // end !notesOnly

			if (session != loadSessionId) return true;

			loadMax = audioQueue.length + imageQueue.length;
			decodeTotal = imageQueue.length;

			if (loadMax == 0)
			{
				initialThreadCompleted = true;
				return true;
			}

			for (aItem in audioQueue)
			{
				var preResolvedDisk:String = null;
				#if sys
				try
				{
					var candPath = backend.CNECompact.CneAssets.getPath(aItem.id);
					if (candPath != null && FileSystem.exists(candPath) && !FileSystem.isDirectory(candPath))
						preResolvedDisk = candPath;
				}
				catch (_:Dynamic) {}
				#end
				threadPool.run(() -> {
					if (session != loadSessionId) return;
					try
					{
						#if sys
						if (preResolvedDisk != null)
						{
							waitPendingSoundsSlot(session);
							if (session != loadSessionId) return;
							var rawSndBytes:haxe.io.Bytes = null;
							try { rawSndBytes = sys.io.File.getBytes(preResolvedDisk); } catch (_:Dynamic) { rawSndBytes = null; }
							mutex.acquire();
							if (session == loadSessionId)
								pendingMainSounds.push({file: preResolvedDisk, baseFile: null, bytes: rawSndBytes, cneId: aItem.id, label: aItem.label});
							mutex.release();
						}
						#end
					}
					catch (_:Dynamic) {}
					mutex.acquire();
					if (session == loadSessionId)
					{
						loaded++;
						lastLoadedAsset = 'sound ' + aItem.label;
					}
					mutex.release();
				});
			}

			for (iItem in imageQueue)
			{
				threadPool.run(() -> {
					if (session != loadSessionId) return;
					var decoded = false;
					try
					{
						var diskPath = backend.CNECompact.CneAssets.getPath(iItem.id);
						#if sys
						if (diskPath != null && FileSystem.exists(diskPath) && !FileSystem.isDirectory(diskPath))
						{
							waitImageQueueSlot(session);
							if (session != loadSessionId) return;
							var bytes = sys.io.File.getBytes(diskPath);
							var decImg:lime.graphics.Image = null;
							var cKey = 'cne::' + iItem.id;
							mutex.acquire();
							if (session == loadSessionId)
							{
								requestedBitmapBytes.set(cKey, {bytes: bytes, image: decImg, file: diskPath, isAsset: false});
								if (decImg != null || bytes != null) pendingDecodedImages++;
								originalBitmapKeys.set(cKey, cKey);
								codenameBitmapTargets.set(cKey, iItem.id);
							}
							mutex.release();
							decoded = true;
						}
						#end
						if (!decoded && OpenFlAssets.exists(iItem.id, IMAGE))
						{
							var cKey = 'cne::' + iItem.id;
							mutex.acquire();
							if (session == loadSessionId)
							{
								requestedBitmapBytes.set(cKey, {bytes: null, image: null, file: iItem.id, isAsset: true});
								originalBitmapKeys.set(cKey, cKey);
								codenameBitmapTargets.set(cKey, iItem.id);
							}
							mutex.release();
						}
					}
					catch (_:Dynamic) {}
					mutex.acquire();
					if (session == loadSessionId)
					{
						loaded++;
						lastLoadedAsset = 'image ' + iItem.label;
					}
					mutex.release();
				});
			}

			initialThreadCompleted = true;
			return true;
		}, isIntrusive)
		.onError((err:Dynamic) -> {
			trace('ERROR! while preparing Codename song: $err');
			initialThreadCompleted = true;
		});
	}

	static function safeReadTextOnWorker(path:String):String
	{
		if (path == null || path.length == 0) return null;
		#if sys
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				return File.getContent(path);
		}
		catch (_:Dynamic) {}
		#end
		// on Android, calling OpenFlAssets/lime.utils.Assets.getText from a background pthread triggers JNI SIGSEGV
		#if android
		return null;
		#else
		try { return Paths.readText(path); } catch (_:Dynamic) { return null; }
		#end
	}

	public static function prepareToSong(?intrusive:Bool = #if SHOW_LOADING_SCREEN true #else false #end)
	{
		loadSessionId++;
		var session:Int = loadSessionId;
		var snapModDir:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory : '';
		var snapOnlineMatch:Bool = online.OnlineManager.isInMatch();
		var notesOnly = ClientPrefs.data.notesOnly || (snapOnlineMatch && online.OnlineManager.isNotesOnlyMode());
		var snapOnlineSkins:Array<String> = [];
		if (!notesOnly && snapOnlineMatch && online.OnlineManager.matchAllowSkins)
		{
			for (op in online.OnlineManager.getActivePlayers())
			{
				if (op != null && op.skin != null && op.skin.trim().length > 0 && online.OnlineManager.shouldDisplayPlayerSkin(op.id))
				{
					var sk = op.skin.trim();
					if (!snapOnlineSkins.contains(sk)) snapOnlineSkins.push(sk);
				}
			}
		}
		else if (!notesOnly && !snapOnlineMatch && !PlayState.chartingMode)
		{
			var soloSk = online.OnlineManager.getSkin().trim();
			if (soloSk.length > 0) snapOnlineSkins.push(soloSk);
		}
		if (StageData.forceNextDirectory != null && StageData.forceNextDirectory.length > 0)
			Paths.setCurrentLevel(StageData.forceNextDirectory);
		LoadingState.isIntrusive = intrusive;

		if(PlayState.SONG == null)
		{
			imagesToPrepare = [];
			soundsToPrepare = [];
			musicToPrepare = [];
			songsToPrepare = [];
			mutex.acquire();
			requestedBitmapBytes.clear();
			originalBitmapKeys.clear();
			mutex.release();
			loaded = 0;
			loadMax = 0;
			decodedCount = 0;
			decodeTotal = 0;
			initialThreadCompleted = true;
			isIntrusive = false;
			return;
		}

		_startPool();
		imagesToPrepare = [];
		soundsToPrepare = [];
		musicToPrepare = [];
		songsToPrepare = [];
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		_preExistingImageKeys = new Map();
		for (k in Paths.currentTrackedAssets.keys())
		{
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(k)))
				_preExistingImageKeys.set(k, true);
		}
		_preExistingSoundKeys = new Map();
		for (k in Paths.currentTrackedSounds.keys())
		{
			if (Paths.currentTrackedSounds.get(k) != null)
				_preExistingSoundKeys.set(k, true);
		}
		mutex.release();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;

		initialThreadCompleted = false;
		var threadsCompleted = 0;
		var threadsMax = 0;
		function finishPrepare()
		{
			if (session != loadSessionId) return;
			clearInvalids();
			startThreads(snapModDir);
			initialThreadCompleted = true;
		}
		function completedThread()
		{
			mutex.acquire();
			threadsCompleted++;
			var allDone = (threadsCompleted == threadsMax);
			mutex.release();
			if (allDone)
				finishPrepare();
		}

		var song:SwagSong = PlayState.SONG;
		var folder = Paths.formatToSongPath(Song.loadedSongName);
		if (song.stage == null || song.stage.length < 1)
			song.stage = StageData.vanillaSongStage(folder);
		// resolve stageData & embedded preload.json on the MAIN THREAD so Android never calls JNI Assets.getText from a worker pthread
		var preloadedStageData:StageFile = StageData.getStageFile(song.stage);
		var preloadedJson:Dynamic = null;
		if (!notesOnly)
		try
		{
			var pPath:String = Paths.json('$folder/preload');
			#if MODS_ALLOWED
			var moddyFile:String = Paths.modsJson('$folder/preload');
			if (FileSystem.exists(moddyFile)) preloadedJson = Json.parse(File.getContent(moddyFile));
			else if (Paths.anyExists(pPath)) preloadedJson = Json.parse(Paths.readText(pPath));
			#else
			if (Assets.exists(pPath)) preloadedJson = Json.parse(Assets.getText(pPath));
			#end
		}
		catch (_:Dynamic) {}
		new Future<Bool>(() -> {
			// LOAD NOTE IMAGE
			var noteSkin:String = Note.defaultNoteSkin;
			if(PlayState.SONG.arrowSkin != null && PlayState.SONG.arrowSkin.length > 1) noteSkin = PlayState.SONG.arrowSkin;
	
			var customSkin:String = noteSkin + Note.getNoteSkinPostfix();
			if(Paths.fileExists('images/$customSkin.png', IMAGE)) noteSkin = customSkin;
			imagesToPrepare.push(noteSkin);
			//

			// LOAD NOTE SPLASH IMAGE
			if (!notesOnly || ClientPrefs.data.splashAlpha > 0)
			{
				var noteSplash:String = NoteSplash.defaultNoteSplash;
				if(PlayState.SONG.splashSkin != null && PlayState.SONG.splashSkin.length > 0) noteSplash = PlayState.SONG.splashSkin;
				else noteSplash += NoteSplash.getSplashSkinPostfix();
				imagesToPrepare.push(noteSplash);
			}

			// in notes only mode skip countdown/rating/combo sprites (keep only countdown audio cues)
			prepare(
				notesOnly ? [] : ['ready', 'set', 'go', 'sick', 'good', 'bad', 'shit', 'num0', 'num1', 'num2', 'num3', 'num4', 'num5', 'num6', 'num7', 'num8', 'num9'],
				['intro3', 'intro2', 'intro1', 'introGo']
			);

			try
			{
				var json:Dynamic = preloadedJson;

				if(json != null)
				{
					var imgs:Array<String> = [];
					var snds:Array<String> = [];
					var mscs:Array<String> = [];
					for (asset in Reflect.fields(json))
					{
						var filters:Int = Reflect.field(json, asset);
						var asset = asset.trim();

						if(filters < 0 || StageData.validateVisibility(filters))
						{
							if(asset.startsWith('images/'))
								imgs.push(asset.substr('images/'.length));
							else if(asset.startsWith('sounds/'))
								snds.push(asset.substr('sounds/'.length));
							else if(asset.startsWith('music/'))
								mscs.push(asset.substr('music/'.length));
						}
					}
					prepare(imgs, snds, mscs);
				}
			}
			catch(e:Dynamic) {}
			return true;
		}, isIntrusive)
		.then((_) -> new Future<Bool>(() -> {
			var stageData:StageFile = preloadedStageData;
			if (!notesOnly && stageData != null)
			{
				var imgs:Array<String> = [];
				var snds:Array<String> = [];
				var mscs:Array<String> = [];
				if(stageData.preload != null)
				{
					for (asset in Reflect.fields(stageData.preload))
					{
						var filters:Int = Reflect.field(stageData.preload, asset);
						var asset = asset.trim();

						if(filters < 0 || StageData.validateVisibility(filters))
						{
							if(asset.startsWith('images/'))
								imgs.push(asset.substr('images/'.length));
							else if(asset.startsWith('sounds/'))
								snds.push(asset.substr('sounds/'.length));
							else if(asset.startsWith('music/'))
								mscs.push(asset.substr('music/'.length));
						}
					}
				}
				
				if (stageData.objects != null)
				{
					for (sprite in stageData.objects)
					{
						if(sprite.type == 'sprite' || sprite.type == 'animatedSprite')
							if((sprite.filters < 0 || StageData.validateVisibility(sprite.filters)) && !imgs.contains(sprite.image))
								imgs.push(sprite.image);
					}
				}
				prepare(imgs, snds, mscs);
			}

			// discover dynamic heavy-song assets: chart/events.json, noteTypes, scripts, pixel UI, shaders, pause/hitsound
			var extraChars:Array<String> = [];
			var customEvents:Array<String> = [];
			var customNoteTypes:Array<String> = [];
			var shadersToWarm:Array<String> = [];
			var scriptImgs:Array<String> = ['alphabet'];
			var scriptSnds:Array<String> = [];
			var scriptMscs:Array<String> = [];

			if (ClientPrefs.data.hitsoundVolume > 0) scriptSnds.push('hitsound');
			if (!ClientPrefs.data.ghostTapping)
			{
				scriptSnds.push('missnote1');
				scriptSnds.push('missnote2');
				scriptSnds.push('missnote3');
			}
			var pauseMusic:String = (substates.PauseSubState.songName != null)
				? substates.PauseSubState.songName
				: Paths.formatToSongPath(ClientPrefs.data.pauseMusic);
			if (pauseMusic != null && pauseMusic.length > 0 && pauseMusic != 'none')
				scriptMscs.push(pauseMusic);

			if (stageData != null && stageData.isPixelStage == true)
			{
				var pxList:Array<String> = notesOnly
					? ['pixelUI/NOTE_assets', 'pixelUI/NOTE_assetsENDS']
					: ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel', 'pixelUI/sick-pixel', 'pixelUI/good-pixel', 'pixelUI/bad-pixel', 'pixelUI/shit-pixel', 'pixelUI/NOTE_assets', 'pixelUI/NOTE_assetsENDS', 'pixelUI/noteSplashes'];
				if (notesOnly && ClientPrefs.data.splashAlpha > 0) pxList.push('pixelUI/noteSplashes');
				for (px in pxList)
					scriptImgs.push(px);
				if (!notesOnly)
					for (n in 0...10)
						scriptImgs.push('pixelUI/num$n-pixel');
			}

			collectChartAndEventsAssets(song, folder, extraChars, scriptSnds, customEvents, customNoteTypes);
			if (notesOnly)
			{
				extraChars = [];
				customEvents = [];
				for (nt in customNoteTypes)
				{
					scriptImgs.push(nt);
					scriptImgs.push('custom_notetypes/$nt');
				}
			}
			else
			{
			for (nt in customNoteTypes)
			{
				scriptImgs.push(nt);
				scriptImgs.push('custom_notetypes/$nt');
				collectScriptAssets('custom_notetypes/$nt', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			}
			for (ev in customEvents)
				collectScriptAssets('custom_events/$ev', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);

			if (song.stage != null && song.stage.length > 0)
				collectScriptAssets('stages/' + song.stage, scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);

			if (song.stage == 'sserafim' || folder == 'spaghetti')
			{
				for (sImg in [
					'bg', 'floor', 'back-tables', 'back-stools', 'truck-stuff', 'truck-door', 'front-stool',
					'lights/back-light-color', 'lights/back-light-white', 'lights/truck-light1', 'lights/truck-light2',
					'dust/dustMid', 'dust/dustBack', 'cutscene/floor-cutscene', 'cutscene/counter-stretch',
					'cutscene/burger-cutscene', 'cutscene/gfGetUpBody', 'cutscene/yunjinIntro',
					'sserafim-lipsync-strip', 'sserafim-lipsync-yunjin-strip',
					'cutscene/gfGetUp/spritemap', 'cutscene/bfGetUp/spritemap',
					'characters/sserafim/yunjin/spritemap', 'characters/sserafim/chaewon/spritemap',
					'characters/sserafim/kazuha/spritemap', 'characters/sserafim/eunchae/spritemap',
					'characters/sserafim/sakura/spritemap'
				])
				{
					if (!scriptImgs.contains(sImg)) scriptImgs.push(sImg);
				}
				if (!snapOnlineMatch && !scriptImgs.contains('cutscene/cutsceneMain/spritemap'))
					scriptImgs.push('cutscene/cutsceneMain/spritemap');
				for (sChar in ['sserafim-yunjin', 'sserafim-chaewon', 'sserafim-eunchae'])
				{
					if (!extraChars.contains(sChar)) extraChars.push(sChar);
				}
				for (sh in ['sserafim', 'piso'])
				{
					if (!shadersToWarm.contains(sh)) shadersToWarm.push(sh);
				}
			}

			if (snapOnlineSkins.length > 0)
			{
				for (sk in snapOnlineSkins)
				{
					if (!extraChars.contains(sk)) extraChars.push(sk);
				}
			}

			collectScriptsInDirectory('data/$folder/', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			collectScriptsInDirectory('scripts/', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			warmShaderCache(shadersToWarm);
			} // end !notesOnly

			prepare(scriptImgs, scriptSnds, scriptMscs);

			songsToPrepare.push('$folder/Inst');
			var internalSongSlug:String = (song != null && song.song != null && song.song.trim().length > 0) ? Paths.formatToSongPath(song.song) : folder;
			if (internalSongSlug.length > 0 && internalSongSlug != folder)
				songsToPrepare.push('$internalSongSlug/Inst');

			var player1:String = song.player1;
			var player2:String = song.player2;
			var gfVersion:String = song.gfVersion;
			var prefixVocals:String = song.needsVoices ? '$internalSongSlug/Voices' : null;
			if (gfVersion == null) gfVersion = 'gf';

			dontPreloadDefaultVoices = false;
			preloadCharacter(player1, prefixVocals, notesOnly);
			if (!dontPreloadDefaultVoices && prefixVocals != null)
			{
				if(Paths.fileExists('$prefixVocals-Player.${Paths.SOUND_EXT}', SOUND, false, 'songs') && Paths.fileExists('$prefixVocals-Opponent.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
				{
					songsToPrepare.push('$prefixVocals-Player');
					songsToPrepare.push('$prefixVocals-Opponent');
				}
				else if(Paths.fileExists('$prefixVocals.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
					songsToPrepare.push(prefixVocals);
				else if(internalSongSlug != folder && Paths.fileExists('$folder/Voices.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
					songsToPrepare.push('$folder/Voices');
			}

			if (notesOnly)
			{
				if (player2 != null && player2 != player1)
					try { preloadCharacter(player2, prefixVocals, true); } catch (_:Dynamic) {}
				finishPrepare();
				return true;
			}

			var queuedChars:Array<String> = [player1];
			var preloadOpponent:Bool = (player2 != null && !queuedChars.contains(player2));
			if (preloadOpponent) queuedChars.push(player2);
			var preloadGF:Bool = (stageData == null || !stageData.hide_girlfriend) && gfVersion != null && !queuedChars.contains(gfVersion);
			if (preloadGF) queuedChars.push(gfVersion);

			var extraCharQueue:Array<String> = [];
			#if android
			var maxEagerExtraChars:Int = mobile.StorageUtil.isLowRamDevice() ? 4 : 10;
			#end
			for (ec in extraChars)
			{
				if (ec != null && ec.length > 0 && !queuedChars.contains(ec))
				{
					#if android
					if (extraCharQueue.length >= maxEagerExtraChars)
						continue;
					#end
					queuedChars.push(ec);
					extraCharQueue.push(ec);
				}
			}
			// Also preload bf-dead for instant GameOver response when entering via loading screen
			if (intrusive && !queuedChars.contains('bf-dead'))
			{
				queuedChars.push('bf-dead');
				extraCharQueue.push('bf-dead');
			}

			#if android
			// on Android, run character JSON discovery sequentially inside this future to avoid concurrent VSlice/OpenFL pthread SIGSEGV
			if (preloadOpponent) try { preloadCharacter(player2, prefixVocals); } catch (_:Dynamic) {}
			if (preloadGF) try { preloadCharacter(gfVersion); } catch (_:Dynamic) {}
			for (extraChar in extraCharQueue)
				try { preloadCharacter(extraChar, prefixVocals); } catch (_:Dynamic) {}
			finishPrepare();
			#else
			mutex.acquire();
			if (preloadOpponent) threadsMax++;
			if (preloadGF) threadsMax++;
			threadsMax += extraCharQueue.length;
			var noExtraThreads = (threadsMax == 0);
			mutex.release();

			if (preloadOpponent)
			{
				threadPool.run(() -> {
					try { preloadCharacter(player2, prefixVocals); } catch (e:Dynamic) {}
					completedThread();
				});
			}
			if (preloadGF)
			{
				threadPool.run(() -> {
					try { preloadCharacter(gfVersion); } catch (e:Dynamic) {}
					completedThread();
				});
			}
			for (extraChar in extraCharQueue)
			{
				threadPool.run(() -> {
					try { preloadCharacter(extraChar, prefixVocals); } catch (e:Dynamic) {}
					completedThread();
				});
			}

			if (noExtraThreads)
				finishPrepare();
			#end
			return true;
		}, isIntrusive))
		.onError((err:Dynamic) -> {
			trace('ERROR! while preparing song: $err');
			finishPrepare();
		});
	}

	static function collectChartAndEventsAssets(song:SwagSong, folder:String, extraChars:Array<String>, snds:Array<String>, customEvents:Array<String>, noteTypes:Array<String>)
	{
		if (song == null) return;

		if (song.notes != null)
		{
			for (section in song.notes)
			{
				if (section == null || section.sectionNotes == null) continue;
				for (n in section.sectionNotes)
				{
					if (n != null && n.length > 3 && Std.isOfType(n[3], String))
					{
						var nt = Std.string(n[3]).trim();
						if (nt.length > 0 && !noteTypes.contains(nt))
							noteTypes.push(nt);
					}
				}
			}
		}

		inline function scanEventTuple(evName:String, val1:String, val2:String)
		{
			if (evName == null) return;
			switch (evName)
			{
				case 'Change Character':
					if (val2 != null && val2.trim().length > 0 && !extraChars.contains(val2.trim()))
						extraChars.push(val2.trim());
				case 'Play Sound':
					if (val1 != null && val1.trim().length > 0 && !snds.contains(val1.trim()))
						snds.push(val1.trim());
				default:
					if (evName.trim().length > 0 && !customEvents.contains(evName.trim()))
						customEvents.push(evName.trim());
			}
		}

		inline function scanEventsArray(evList:Dynamic)
		{
			if (evList == null || !Std.isOfType(evList, Array)) return;
			var arr:Array<Dynamic> = cast evList;
			for (ev in arr)
			{
				if (ev == null || !Std.isOfType(ev, Array)) continue;
				var evArr:Array<Dynamic> = cast ev;
				if (evArr.length < 2) continue;
				if (Std.isOfType(evArr[1], Array))
				{
					var inner:Array<Dynamic> = cast evArr[1];
					for (item in inner)
					{
						if (item == null || !Std.isOfType(item, Array)) continue;
						var itemArr:Array<Dynamic> = cast item;
						if (itemArr.length < 1) continue;
						scanEventTuple(
							Std.string(itemArr[0]),
							itemArr.length > 1 && itemArr[1] != null ? Std.string(itemArr[1]) : null,
							itemArr.length > 2 && itemArr[2] != null ? Std.string(itemArr[2]) : null
						);
					}
				}
				else if (Std.isOfType(evArr[1], String))
				{
					// Legacy flat event format: [time, eventName, val1, val2]
					scanEventTuple(
						Std.string(evArr[1]),
						evArr.length > 2 && evArr[2] != null ? Std.string(evArr[2]) : null,
						evArr.length > 3 && evArr[3] != null ? Std.string(evArr[3]) : null
					);
				}
			}
		}

		scanEventsArray(song.events);

		try
		{
			var evJsonRaw:String = null;
			#if MODS_ALLOWED
			var modEvPath:String = Paths.modsJson('$folder/events');
			if (FileSystem.exists(modEvPath))
				evJsonRaw = File.getContent(modEvPath);
			#end
			if (evJsonRaw == null)
			{
				var sharedEvPath:String = Paths.json('$folder/events');
				if (Paths.fileExists('data/$folder/events.json', TEXT))
					evJsonRaw = Paths.readText(sharedEvPath);
			}
			if (evJsonRaw != null && evJsonRaw.length > 0)
			{
				var parsed:Dynamic = Json.parse(evJsonRaw);
				var evData:Dynamic = (parsed != null && parsed.song != null) ? parsed.song : parsed;
				if (evData != null && evData.events != null)
					scanEventsArray(evData.events);
			}
		}
		catch (_:Dynamic) {}
	}

	static function collectScriptAssets(baseRelPath:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		for (ext in ['.lua', '.hx'])
		{
			var rel = baseRelPath + ext;
			for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), rel))
			{
				try
				{
					var content = safeReadTextOnWorker(folder);
					if (content != null)
						scanScriptText(content, imgs, snds, mscs, extraChars, shaders);
				}
				catch (_:Dynamic) {}
			}
			#if MODS_ALLOWED
			var modPath = Paths.modFolders(rel);
			if (FileSystem.exists(modPath))
			{
				try
				{
					scanScriptText(File.getContent(modPath), imgs, snds, mscs, extraChars, shaders);
				}
				catch (_:Dynamic) {}
			}
			#end
		}
	}

	static function collectScriptsInDirectory(relDir:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		#if sys
		var curSongSlug:String = (PlayState.SONG != null && PlayState.SONG.song != null) ? Paths.formatToSongPath(PlayState.SONG.song) : '';
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), relDir))
		{
			try
			{
				if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;
				for (file in FileSystem.readDirectory(folder))
				{
					var low = file.toLowerCase();
					if (low == 'shop.lua' && curSongSlug != 'shop')
						continue;
					if (low.endsWith('.lua') || low.endsWith('.hx'))
					{
						try
						{
							var content = File.getContent(folder + file);
							scanScriptText(content, imgs, snds, mscs, extraChars, shaders);
						}
						catch (_:Dynamic) {}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
	}

	static function scanScriptText(code:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		if (code == null || code.length == 0) return;

		inline function pushUnique(arr:Array<String>, val:String)
		{
			if (val == null) return;
			var clean = val.trim();
			if (clean.length > 0 && !arr.contains(clean))
				arr.push(clean);
		}

		// Two-arg sprite/graphic calls: makeLuaSprite('tag', 'img', ...), loadGraphic('obj', 'img'), etc.
		var twoArgImgRe = ~/(?:makeLuaSprite|makeAnimatedLuaSprite|loadGraphic|loadFrames)\s*\(\s*['"][^'"]+['"]\s*,\s*['"]([^'"]+)['"]/g;
		var pos = 0;
		while (twoArgImgRe.matchSub(code, pos))
		{
			pushUnique(imgs, twoArgImgRe.matched(1));
			var mp = twoArgImgRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Single-arg image calls
		var oneArgImgRe = ~/(?:precacheImage|Paths\.image|Paths\.getSparrowAtlas|Paths\.getPackerAtlas|Paths\.getAtlas)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (oneArgImgRe.matchSub(code, pos))
		{
			pushUnique(imgs, oneArgImgRe.matched(1));
			var mp = oneArgImgRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Sounds
		var sndRe = ~/(?:precacheSound|playSound|Paths\.sound)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sndRe.matchSub(code, pos))
		{
			pushUnique(snds, sndRe.matched(1));
			var mp = sndRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Music
		var mscRe = ~/(?:precacheMusic|playMusic|Paths\.music)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (mscRe.matchSub(code, pos))
		{
			pushUnique(mscs, mscRe.matched(1));
			var mp = mscRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Extra characters via addCharacterToList('char', ...)
		var charRe = ~/addCharacterToList\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (charRe.matchSub(code, pos))
		{
			pushUnique(extraChars, charRe.matched(1));
			var mp = charRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Shaders: initLuaShader('name'), createRuntimeShader('name'), setSpriteShader('obj', 'name')
		var sh1Re = ~/(?:initLuaShader|createRuntimeShader)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sh1Re.matchSub(code, pos))
		{
			pushUnique(shaders, sh1Re.matched(1));
			var mp = sh1Re.matchedPos();
			pos = mp.pos + mp.len;
		}
		var sh2Re = ~/setSpriteShader\s*\(\s*['"][^'"]+['"]\s*,\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sh2Re.matchSub(code, pos))
		{
			pushUnique(shaders, sh2Re.matched(1));
			var mp = sh2Re.matchedPos();
			pos = mp.pos + mp.len;
		}
	}

	static function warmShaderCache(shaderNames:Array<String>)
	{
		if (shaderNames == null || shaderNames.length == 0 || !ClientPrefs.data.shaders) return;
		for (name in shaderNames)
		{
			try
			{
				for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'shaders/'))
				{
					var frag = safeReadTextOnWorker(folder + name + '.frag');
					if (frag != null)
						shaders.ShaderCompat.transpileFragment(frag);
					var vert = safeReadTextOnWorker(folder + name + '.vert');
					if (vert != null)
						shaders.ShaderCompat.transpileVertex(vert);
					if (frag != null || vert != null)
						break;
				}
			}
			catch (_:Dynamic) {}
		}
	}

	public static function clearInvalids()
	{
		clearInvalidFrom(imagesToPrepare, 'images', '.png', IMAGE);
		clearInvalidFrom(soundsToPrepare, 'sounds', '.${Paths.SOUND_EXT}', SOUND);
		clearInvalidFrom(musicToPrepare, 'music', '.${Paths.SOUND_EXT}', SOUND);
		clearInvalidFrom(songsToPrepare, 'songs', '.${Paths.SOUND_EXT}', SOUND, 'songs');

		for (arr in [imagesToPrepare, soundsToPrepare, musicToPrepare, songsToPrepare])
		{
			while (arr.contains(null))
				arr.remove(null);

			var seen:Map<String, Bool> = new Map();
			var i = 0;
			while (i < arr.length)
			{
				if (seen.exists(arr[i]))
					arr.splice(i, 1);
				else
				{
					seen.set(arr[i], true);
					i++;
				}
			}
		}
	}

	static function clearInvalidFrom(arr:Array<String>, prefix:String, ext:String, type:AssetType, ?parentFolder:String = null)
	{
		for (folder in arr.copy())
		{
			var nam = folder.trim();
			if(nam.endsWith('/'))
			{
				for (subfolder in Mods.directoriesWithFile(Paths.getSharedPath(), '$prefix/$nam'))
				{
					for (file in FileSystem.readDirectory(subfolder))
					{
						if(file.endsWith(ext))
						{
							var toAdd:String = nam + haxe.io.Path.withoutExtension(file);
							if(!arr.contains(toAdd)) arr.push(toAdd);
						}
					}
				}

				//trace('Folder detected! ' + folder);
			}
		}

		var i = 0;
		while(i < arr.length)
		{

			var member:String = arr[i];
			var myKey = '$prefix/$member$ext';
			if(parentFolder == 'songs') myKey = '$member$ext';

			//trace('attempting on $prefix: $myKey');
			var doTrace = false;
			if(member.endsWith('/') || (!Paths.fileExists(myKey, type, false, parentFolder) && (doTrace = true)))
			{
				arr.remove(member);
				if(doTrace) trace('Removed invalid $prefix: $member');
			}
			else i++;
		}
	}

	public static function startThreads(?modDir:String)
	{
		loadMax = imagesToPrepare.length + soundsToPrepare.length + musicToPrepare.length + songsToPrepare.length;
		loaded = 0;
		decodeTotal = imagesToPrepare.length;
		decodedCount = 0;

		//then start threads
		_threadFunc(modDir);
	}

	static function _threadFunc(?modDir:String)
	{
		_ensurePool();
		for (sound in soundsToPrepare) initThread(() -> preloadSound('sounds/$sound', null, true, false), 'sound $sound');
		for (music in musicToPrepare) initThread(() -> preloadSound('music/$music', null, true, false), 'music $music');
		for (song in songsToPrepare) initThread(() -> preloadSound(song, 'songs', true, false), 'song $song');

		// for images, they get to have their own thread
		for (image in imagesToPrepare) initThread(() -> preloadGraphic(image, modDir), 'image $image');
	}

	static function initThread(func:Void->Dynamic, traceData:String)
	{
		// trace('scheduled $func in threadPool');
		var session:Int = loadSessionId;
		#if debug
		var threadSchedule = Sys.time();
		#end
		threadPool.run(() -> {
			if (session != loadSessionId) return;
			#if debug
			var threadStart = Sys.time();
			trace('$traceData took ${threadStart - threadSchedule}s to start preloading');
			#end

			try {
				if (func() != null) {
					#if debug
					var diff = Sys.time() - threadStart;
					trace('finished preloading $traceData in ${diff}s');
					#end
				} else trace('ERROR! fail on preloading $traceData ');
			}
			catch(e:Dynamic) {
				trace('ERROR! fail on preloading $traceData: $e');
			}
			mutex.acquire();
			if (session == loadSessionId)
			{
				loaded++;
				lastLoadedAsset = traceData;
			}
			mutex.release();
		});
	}

	inline private static function preloadCharacter(char:String, ?prefixVocals:String, vocalsOnly:Bool = false)
	{
		try
		{
			var path:String = Paths.getPath('characters/$char.json', TEXT);
			var character:Dynamic = null;
			var rawCharTxt:String = safeReadTextOnWorker(path);
			if (rawCharTxt != null && rawCharTxt.length > 0)
				character = Json.parse(rawCharTxt);
			else if (backend.VSliceModCompat.isActive())
			{
				mutex.acquire();
				try { character = backend.VSliceModCompat.tryLoadCharacterJson(char); } catch (_:Dynamic) { character = null; }
				mutex.release();
			}
			if (character == null) return;

			var imgs:Array<String> = [];
			var snds:Array<String> = [];

			var isAnimateAtlas = false;
			if (vocalsOnly)
			{
				// skip character spritesheets, spritemaps & health icons in notes only mode
			}
			else if (character.healthicon != null && Std.string(character.healthicon).length > 0)
			{
				var iconName = Std.string(character.healthicon);
				if (Paths.fileExists('images/icons/' + iconName + '.png', IMAGE))
					imgs.push('icons/' + iconName);
				else
					imgs.push('icons/icon-' + iconName);
			}
			var img:String = vocalsOnly ? null : character.image;
			if (img != null)
			{
			img = img.trim();
			#if flxanimate
			var animToFind:String = Paths.getPath('images/$img/Animation.json', TEXT);
			if (Paths.anyExists(animToFind, TEXT))
				isAnimateAtlas = true;
			#end

			if(!isAnimateAtlas)
			{
				var split:Array<String> = img.split(',');
				for (file in split)
				{
					imgs.push(file.trim());
				}
			}
			#if flxanimate
			else
			{
				for (i in 0...10)
				{
					var st = '$i';
					if(i == 0) st = '';
	
					if(Paths.fileExists('images/$img/spritemap$st.png', IMAGE))
					{
						//trace('found Sprite PNG');
						imgs.push('$img/spritemap$st');
						break;
					}
				}
			}
			#end
			} // end !vocalsOnly
	
			if (prefixVocals != null && character.vocals_file != null && character.vocals_file.length > 0)
			{
				snds.push(prefixVocals + "-" + character.vocals_file);
			}

			mutex.acquire();
			for (i in imgs)
				imagesToPrepare.push(i);
			for (s in snds)
				songsToPrepare.push(s);
			if (prefixVocals != null && character.vocals_file != null && character.vocals_file.length > 0 && char == PlayState.SONG.player1)
				dontPreloadDefaultVoices = true;
			mutex.release();
		}
		catch(e:haxe.Exception)
		{
			trace(e.details());
		}
	}

	// locked sound loader: worker threads only do pure disk File.getBytes I/O and hand off
	// decoding to checkLoaded on the main thread so liblime CFFI never races hxcpp Stop-The-World GC
	static function preloadSound(key:String, ?path:String, ?modsAllowed:Bool = true, ?beepOnNull:Bool = true):Null<Sound>
	{
		var session:Int = loadSessionId;
		var translatedKey = Language.getFileTranslation(key) + '.${Paths.SOUND_EXT}';
		var file:String = Paths.getPath(translatedKey, SOUND, path, modsAllowed);

		if (_preExistingSoundKeys.exists(file))
		{
			mutex.acquire();
			if (!Paths.localTrackedAssets.contains(file))
				Paths.localTrackedAssets.push(file);
			mutex.release();
			return null;
		}

		var baseFile:String = null;
		#if MODS_ALLOWED
		if (modsAllowed && !Paths.bypassMods)
		{
			var candBase:String = Paths.getPath(translatedKey, SOUND, path, false);
			if (candBase != file) baseFile = candBase;
		}
		#end

		waitPendingSoundsSlot(session);
		if (session != loadSessionId) return null;

		var rawBytes:haxe.io.Bytes = null;
		#if sys
		try
		{
			if (FileSystem.exists(file))
				rawBytes = sys.io.File.getBytes(file);
			else if (baseFile != null && FileSystem.exists(baseFile))
				rawBytes = sys.io.File.getBytes(baseFile);
		}
		catch (_:Dynamic) { rawBytes = null; }
		#end

		mutex.acquire();
		if (session == loadSessionId)
			pendingMainSounds.push({file: file, baseFile: baseFile, bytes: rawBytes, cneId: null, label: null});
		mutex.release();
		return null;
	}

	static function preloadGraphic(key:String, ?modDir:String):Null<Bool>
	{
		try {
			var requestKey = 'images/$key';
			#if TRANSLATIONS_ALLOWED requestKey = Language.getFileTranslation(requestKey); #end
			if(requestKey.lastIndexOf('.') < 0) requestKey += '.png';
			var activeMod:String = (modDir != null) ? modDir : ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '');
			// match Paths.image cacheKey format 1:1 so preloaded mod/online textures achieve cache hit rate
			var cacheKey:String = requestKey;
			if (Paths.bypassMods)
				cacheKey = '__base__::$requestKey';
			else
			{
				#if MODS_ALLOWED
				if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
					cacheKey = '__cache__${Mods.onlineModCacheRoot}::${activeMod}::$requestKey';
				else #end if (activeMod.length > 0)
					cacheKey = '$activeMod::$requestKey';
			}

			if (_preExistingImageKeys.exists(cacheKey))
			{
				mutex.acquire();
				if (!Paths.localTrackedAssets.contains(cacheKey))
					Paths.localTrackedAssets.push(cacheKey);
				decodedCount++;
				mutex.release();
				return true;
			}

			var file:String = Paths.getPath(requestKey, IMAGE);
			#if sys
			if (FileSystem.exists(file))
			{
				var session:Int = loadSessionId;
				waitImageQueueSlot(session);
				if (session != loadSessionId) return null;
				var bytes:haxe.io.Bytes = sys.io.File.getBytes(file);
				var decImg:lime.graphics.Image = null;
				mutex.acquire();
				if (session == loadSessionId)
				{
					if (requestedBitmapBytes.exists(cacheKey)) decodedCount++;
					requestedBitmapBytes.set(cacheKey, {bytes: bytes, image: decImg, file: file, isAsset: false});
					if (decImg != null || bytes != null) pendingDecodedImages++;
					originalBitmapKeys.set(cacheKey, cacheKey);
				}
				mutex.release();
				return true;
			}
			#end
			if (OpenFlAssets.exists(file, IMAGE))
			{
				mutex.acquire();
				if (requestedBitmapBytes.exists(cacheKey)) decodedCount++;
				requestedBitmapBytes.set(cacheKey, {bytes: null, image: null, file: file, isAsset: true});
				originalBitmapKeys.set(cacheKey, cacheKey);
				mutex.release();
				return true;
			}
			trace('no such image $key exists');
		}
		catch(e:haxe.Exception)
		{
			trace('ERROR! fail on preloading image $key');
		}

		mutex.acquire();
		decodedCount++;
		mutex.release();
		return null;
	}
	
	#if cpp
	@:functionCode('
		return std::thread::hardware_concurrency();
    	')
	@:noCompletion
    	public static function getCPUThreadsCount():Int
    	{
        	return -1;
    	}
    	#end
}
