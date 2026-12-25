package mobile;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.group.FlxSpriteGroup;
import flixel.input.FlxInput.FlxInputState;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.GradientType;
import openfl.display.JointStyle;
import openfl.display.Shape;
import openfl.filters.BitmapFilter;
import openfl.filters.ColorMatrixFilter;
import openfl.filters.ShaderFilter;
import openfl.geom.Matrix;

using StringTools;

class TouchHitbox extends FlxSpriteGroup
{
	public static var current:TouchHitbox = null;
	public static var forceHitboxForSong:Bool = false;

	private static final LANE_ACTIONS:Array<String> = ['note_left', 'note_down', 'note_up', 'note_right'];
	private static final LANE_LABELS:Array<String> = ['LEFT', 'DOWN', 'UP', 'RIGHT'];
	private static final LANE_COLORS:Array<FlxColor> = [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F];

	private var activeLaneActions:Array<String> = [];
	private var laneButtons:Array<TouchZoneBase> = [];
	private var extraButtons:Array<TouchZoneBase> = [];
	private var extraActions:Array<String> = [];
	private var extraFlxKeys:Array<Int> = [];
	private var pauseBg:FlxSprite;
	private var pauseIcon:FlxSprite;

	private var justPressedMap:Map<String, Bool> = new Map();
	private var pressedMap:Map<String, Bool> = new Map();
	private var justReleasedMap:Map<String, Bool> = new Map();
	private var injectedFlxKeys:Map<Int, Bool> = new Map();
	private var _skipNextUpdate:Bool = false;
	private var _padAutoHideAlpha:Float = 1.0;

	public var isPreviewOnly:Bool = false;
	public var maniaOverride:Null<Int> = null;

	public function new(previewOnly:Bool = false, ?maniaOverride:Null<Int>)
	{
		super();
		this.isPreviewOnly = previewOnly;
		this.maniaOverride = maniaOverride;
		scrollFactor.set();

		rebuildLayout();

		if (!previewOnly)
			current = this;
	}

	public static inline function isVSliceMode(ignoreSongOverride:Bool = false):Bool
	{
		if (!ignoreSongOverride && forceHitboxForSong) return false;
		return ClientPrefs.data != null && (ClientPrefs.data.mobileControls == 'V-Slice' || ClientPrefs.data.mobileControls == 'V-Slice + Hitbox');
	}

	public static inline function isVSliceWithHitboxMode(ignoreSongOverride:Bool = false):Bool
	{
		if (!ignoreSongOverride && forceHitboxForSong) return false;
		return ClientPrefs.data != null && ClientPrefs.data.mobileControls == 'V-Slice + Hitbox';
	}

	public static inline function isVSliceActiveInGameplay():Bool
	{
		if (forceHitboxForSong) return false;
		#if mobile
		return isVSliceMode();
		#else
		return ClientPrefs.data != null && ClientPrefs.data.hitboxPreview && isVSliceMode();
		#end
	}

	public static function detectLocalSongModchart(songName:String, ?modFolder:String, isCodename:Bool = false, ?loadedSongName:String):Bool
	{
		try
		{
			if (online.OnlineManager.isInMatch())
			{
				if (online.OnlineManager.isModchartsDisabled())
					return false;
				if (online.OnlineManager.room != null && online.OnlineManager.room.hasModchart == true)
					return true;
			}
		}
		catch (_:Dynamic) {}

		#if sys
		try
		{
			var rawSong:String = (songName != null) ? songName.trim() : '';
			var rawLoaded:String = (loadedSongName != null) ? loadedSongName.trim() : '';
			if (rawSong.length == 0 && rawLoaded.length == 0) return false;

			var songNames:Array<String> = [];
			function pushName(v:String)
			{
				if (v == null || v.length == 0) return;
				if (songNames.indexOf(v) < 0) songNames.push(v);
				var fmt = Paths.formatToSongPath(v);
				if (fmt != null && fmt.length > 0 && songNames.indexOf(fmt) < 0) songNames.push(fmt);
				var low = v.toLowerCase();
				if (songNames.indexOf(low) < 0) songNames.push(low);
			}
			pushName(rawSong);
			pushName(rawLoaded);

			var curMod:String = (modFolder != null && modFolder.trim().length > 0) ? modFolder.trim() : Mods.currentModDirectory;

			function fileLooksLikeModchart(absPath:String, songLocal:Bool):Bool
			{
				if (absPath == null || !sys.FileSystem.exists(absPath) || sys.FileSystem.isDirectory(absPath))
					return false;
				var lowName = haxe.io.Path.withoutDirectory(absPath).toLowerCase();
				if (lowName.indexOf('modchart') >= 0
					&& (lowName.endsWith('.hx') || lowName.endsWith('.hxc') || lowName.endsWith('.lua')
						|| lowName.endsWith('.json') || lowName.endsWith('.xml')))
					return true;
				if (!lowName.endsWith('.lua') && !lowName.endsWith('.hx') && !lowName.endsWith('.hxc'))
					return false;
				try
				{
					var st = sys.FileSystem.stat(absPath);
					if (st == null || st.size <= 0 || st.size > 512 * 1024) return false;
					var txt = sys.io.File.getContent(absPath);
					if (txt == null || txt.length == 0) return false;
					if (txt.indexOf('noteTweenX') >= 0 || txt.indexOf('noteTweenY') >= 0
						|| txt.indexOf('noteTweenAngle') >= 0 || txt.indexOf('noteTweenDirection') >= 0
						|| txt.indexOf('noteTweenAlpha') >= 0
						|| txt.indexOf('ModchartManager') >= 0
						|| txt.indexOf('queueEase') >= 0
						|| txt.indexOf('queueSet') >= 0
						|| txt.indexOf('setPercent') >= 0)
						return true;
					if (txt.indexOf('defaultPlayerStrumX') >= 0 || txt.indexOf('defaultOpponentStrumX') >= 0
						|| txt.indexOf('defaultPlayerStrumY') >= 0 || txt.indexOf('defaultOpponentStrumY') >= 0
						|| txt.indexOf("setPropertyFromGroup('strumLineNotes'") >= 0
						|| txt.indexOf('setPropertyFromGroup("strumLineNotes"') >= 0
						|| txt.indexOf("setPropertyFromGroup('playerStrums'") >= 0
						|| txt.indexOf('setPropertyFromGroup("playerStrums"') >= 0
						|| txt.indexOf("setPropertyFromGroup('opponentStrums'") >= 0
						|| txt.indexOf('setPropertyFromGroup("opponentStrums"') >= 0
						|| (txt.indexOf('strumLines.members') >= 0 && (txt.indexOf('.x') >= 0 || txt.indexOf('.y') >= 0 || txt.indexOf('.angle') >= 0)))
						return true;
					if (songLocal)
					{
						if (txt.indexOf('playerStrums.members') >= 0 || txt.indexOf('opponentStrums.members') >= 0
							|| txt.indexOf('strumLineNotes.members') >= 0
							|| txt.indexOf('camHUD.angle') >= 0 || txt.indexOf('camHUD.x') >= 0 || txt.indexOf('camHUD.y') >= 0
							|| (txt.indexOf('doTweenAngle') >= 0 && (txt.indexOf("'camHUD'") >= 0 || txt.indexOf('"camHUD"') >= 0))
							|| txt.toLowerCase().indexOf('modchart') >= 0)
							return true;
					}
				}
				catch (_:Dynamic) {}
				return false;
			}

			function resolveChildDirCI(parentDir:String, targetName:String):String
			{
				if (parentDir == null || parentDir.length == 0 || targetName == null || targetName.length == 0)
					return null;
				var cleanParent = parentDir.replace('\\', '/');
				while (cleanParent.endsWith('/')) cleanParent = cleanParent.substr(0, cleanParent.length - 1);
				var direct = cleanParent + '/' + targetName;
				if (sys.FileSystem.exists(direct) && sys.FileSystem.isDirectory(direct))
					return direct;
				if (!sys.FileSystem.exists(cleanParent) || !sys.FileSystem.isDirectory(cleanParent))
					return null;
				var want = targetName.toLowerCase();
				try
				{
					for (entry in sys.FileSystem.readDirectory(cleanParent))
					{
						if (entry.toLowerCase() == want)
						{
							var full = cleanParent + '/' + entry;
							if (sys.FileSystem.isDirectory(full)) return full;
						}
					}
				}
				catch (_:Dynamic) {}
				return null;
			}

			var scannedDirs:Map<String, Bool> = new Map();
			function scanDir(dir:String, songLocal:Bool):Bool
			{
				if (dir == null || dir.length == 0) return false;
				var norm = dir.replace('\\', '/');
				while (norm.endsWith('/')) norm = norm.substr(0, norm.length - 1);
				var key = norm.toLowerCase() + (songLocal ? '|1' : '|0');
				if (scannedDirs.exists(key)) return false;
				scannedDirs.set(key, true);
				if (!sys.FileSystem.exists(norm) || !sys.FileSystem.isDirectory(norm))
					return false;
				var found = false;
				try
				{
					for (entry in sys.FileSystem.readDirectory(norm))
					{
						var full = norm + '/' + entry;
						if (sys.FileSystem.isDirectory(full))
						{
							if (songLocal && (entry.toLowerCase() == 'scripts' || entry.toLowerCase() == 'modchart'))
							{
								for (sub in sys.FileSystem.readDirectory(full))
								{
									if (fileLooksLikeModchart(full + '/' + sub, true))
									{
										found = true;
										break;
									}
								}
							}
						}
						else if (fileLooksLikeModchart(full, songLocal))
						{
							found = true;
						}
						if (found) break;
					}
				}
				catch (_:Dynamic) {}
				return found;
			}

			var dirsToScan:Array<{dir:String, songLocal:Bool}> = [];
			function addModRootScan(rootDir:String)
			{
				if (rootDir == null || rootDir.length == 0) return;
				var cleanRoot = rootDir.replace('\\', '/');
				while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);
				if (!sys.FileSystem.exists(cleanRoot) || !sys.FileSystem.isDirectory(cleanRoot)) return;
				if (isCodename)
				{
					var songsParent = resolveChildDirCI(cleanRoot, 'songs');
					if (songsParent != null)
					{
						for (sc in songNames)
						{
							var sd = resolveChildDirCI(songsParent, sc);
							if (sd != null)
							{
								dirsToScan.push({dir: sd, songLocal: true});
								var scDir = resolveChildDirCI(sd, 'scripts');
								if (scDir != null) dirsToScan.push({dir: scDir, songLocal: true});
							}
						}
					}
					var dataDir = resolveChildDirCI(cleanRoot, 'data');
					if (dataDir != null)
					{
						var ds = resolveChildDirCI(dataDir, 'scripts');
						if (ds != null) dirsToScan.push({dir: ds, songLocal: false});
					}
				}
				else
				{
					var dataParent = resolveChildDirCI(cleanRoot, 'data');
					if (dataParent != null)
					{
						for (sc in songNames)
						{
							var sd = resolveChildDirCI(dataParent, sc);
							if (sd != null) dirsToScan.push({dir: sd, songLocal: true});
						}
					}
					var scriptsDir = resolveChildDirCI(cleanRoot, 'scripts');
					if (scriptsDir != null) dirsToScan.push({dir: scriptsDir, songLocal: false});
				}
			}

			// online downloaded mod cache root (Android & PC 2nd player in online)
			if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
				addModRootScan(Mods.onlineModCacheRoot);

			// active mod folder (case-insensitive on Android/Linux)
			if (curMod != null && curMod.length > 0)
			{
				addModRootScan(Paths.mods(curMod));
				var ciModDir = resolveChildDirCI(Paths.mods(), curMod);
				if (ciModDir != null) addModRootScan(ciModDir);
			}

			// exact same Mods.directoriesWithFile paths PlayState uses to load song & global scripts
			if (!isCodename)
			{
				for (sc in songNames)
				{
					for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'data/' + sc + '/'))
						dirsToScan.push({dir: folder, songLocal: true});
				}
				for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'scripts/'))
					dirsToScan.push({dir: folder, songLocal: false});
			}

			// root mods/ and shared assets fallback
			addModRootScan(Paths.mods());
			if (!isCodename)
			{
				for (sc in songNames)
					dirsToScan.push({dir: Paths.getSharedPath('data/' + sc), songLocal: true});
			}

			for (item in dirsToScan)
			{
				if (scanDir(item.dir, item.songLocal))
					return true;
			}
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public function rebuildLayout()
	{
		for (m in members)
		{
			if (m != null) m.destroy();
		}
		releaseAllInjectedFlxKeys();
		clear();
		laneButtons = [];
		extraButtons = [];
		extraActions = [];
		extraFlxKeys = [];
		pauseBg = null;
		pauseIcon = null;
		justPressedMap.clear();
		pressedMap.clear();
		justReleasedMap.clear();

		var curMania:Int = isPreviewOnly ? 3 : ((maniaOverride != null) ? backend.ManiaUtil.clampMania(maniaOverride) : backend.ManiaUtil.getMania());
		activeLaneActions = backend.ManiaUtil.getKeysArray(curMania);

		var totalW:Int = FlxG.width;
		var totalH:Int = FlxG.height;
		var extraCount = Std.int(Math.max(0, Math.min(ClientPrefs.MAX_EXTRA_KEYS, ClientPrefs.data.extraKey)));
		var extraAtBottom = (ClientPrefs.data.hitboxLocation != 'Top');

		if (isVSliceWithHitboxMode(isPreviewOnly))
		{
			buildHitboxLayout(totalW, totalH, extraCount, extraAtBottom, curMania);
			if (isPreviewOnly)
			{
				var keyCount:Int = activeLaneActions.length;
				var btnSize:Int = backend.ManiaUtil.getVSliceButtonSize(curMania);
				var centerY:Float = backend.ManiaUtil.getVSliceCenterY(totalH);
				var btnY = centerY - btnSize * 0.5;
				var centers:Array<Float> = backend.ManiaUtil.getVSliceCenters(curMania, totalW, true);
				for (i in 0...keyCount)
				{
					var bx = centers[i] - btnSize * 0.5;
					var dir:Int = backend.ManiaUtil.getLaneAnimSet(curMania, i).dir;
					var col:FlxColor = backend.ManiaUtil.getLaneAccentColor(curMania, i);
					var previewArrow = new VSliceArrowZone(bx, btnY, btnSize, 0, 0, 0, 0, dir, col, true, curMania, i);
					add(previewArrow);
				}
			}
		}
		else if (isVSliceMode(isPreviewOnly))
			buildVSliceLayout(totalW, totalH, extraCount, extraAtBottom, curMania);
		else
			buildHitboxLayout(totalW, totalH, extraCount, extraAtBottom, curMania);

		if (!isPreviewOnly && ClientPrefs.data.hitboxPauseButton)
		{
			var pCircle = Paths.image('pauseCircle');
			var pFrames = Paths.getSparrowAtlas('pauseButton');
			if (pCircle != null && pFrames != null)
			{
				pauseBg = new FlxSprite(FlxG.width - 88, 20).loadGraphic(pCircle);
				pauseBg.setGraphicSize(68, 68);
				pauseBg.updateHitbox();
				pauseBg.antialiasing = ClientPrefs.data.antialiasing;
				pauseBg.alpha = isVSliceMode(isPreviewOnly) ? 0.42 : Math.max(0.22, ClientPrefs.data.hitboxAlpha * 0.48);
				add(pauseBg);

				pauseIcon = new FlxSprite();
				pauseIcon.frames = pFrames;
				pauseIcon.animation.addByIndices('idle', 'pause', [0], '', 24, false);
				pauseIcon.animation.addByIndices('press', 'pause', [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20], '', 24, false);
				pauseIcon.animation.play('idle');
				pauseIcon.antialiasing = ClientPrefs.data.antialiasing;
				pauseIcon.scale.set(0.42, 0.42);
				pauseIcon.updateHitbox();
				pauseIcon.setPosition(pauseBg.x + (pauseBg.width - pauseIcon.width) * 0.5, pauseBg.y + (pauseBg.height - pauseIcon.height) * 0.5);
				pauseIcon.alpha = isVSliceMode(isPreviewOnly) ? 0.90 : Math.max(0.48, ClientPrefs.data.hitboxAlpha);
				add(pauseIcon);
			}
			else
			{
				var pSize = 68;
				var pBmp = new BitmapData(pSize, pSize, true, 0x00000000);
				var pShape = new Shape();
				pShape.graphics.beginFill(0x0E1117, 0.55);
				pShape.graphics.drawCircle(pSize * 0.5, pSize * 0.5, pSize * 0.47);
				pShape.graphics.endFill();
				pShape.graphics.lineStyle(2.5, 0xFFFFFF, 0.35);
				pShape.graphics.drawCircle(pSize * 0.5, pSize * 0.5, pSize * 0.46);
				pShape.graphics.lineStyle();
				pShape.graphics.beginFill(0xFFFFFF, 0.92);
				pShape.graphics.drawRoundRect(20, 17, 10, 34, 5, 5);
				pShape.graphics.drawRoundRect(38, 17, 10, 34, 5, 5);
				pShape.graphics.endFill();
				pBmp.draw(pShape);

				pauseBg = new FlxSprite(FlxG.width - pSize - 20, 20, pBmp);
				pauseBg.alpha = isVSliceMode(isPreviewOnly) ? 0.85 : Math.max(0.45, ClientPrefs.data.hitboxAlpha);
				add(pauseBg);
			}

			justPressedMap.set('pause', false);
			pressedMap.set('pause', false);
			justReleasedMap.set('pause', false);
		}

		if (cameras != null && cameras.length > 0)
			this.cameras = cameras;
	}

	private function buildHitboxLayout(totalW:Int, totalH:Int, extraCount:Int, extraAtBottom:Bool, curMania:Int)
	{
		var laneY:Float = 0;
		var laneH:Int = totalH;
		var extraY:Float = 0;
		var extraH = Std.int(totalH * 0.2);

		if (extraCount > 0)
		{
			laneH = Std.int(totalH * 0.8);
			if (extraAtBottom)
			{
				laneY = 0;
				extraY = laneH;
			}
			else
			{
				extraY = 0;
				laneY = extraH;
			}
		}

		// 1..9 main note lanes
		var keyCount:Int = activeLaneActions.length;
		for (i in 0...keyCount)
		{
			var lx = totalW * i / keyCount;
			var lw = Math.ceil(totalW / keyCount);
			var col:FlxColor = backend.ManiaUtil.getLaneAccentColor(curMania, i);
			var lbl:String = backend.ManiaUtil.getLaneLabel(curMania, i);
			var act:String = activeLaneActions[i];
			var zone = new HitboxZone(lx, laneY, lw, laneH, col, lbl, false);
			laneButtons.push(zone);
			add(zone);

			justPressedMap.set(act, false);
			pressedMap.set(act, false);
			justReleasedMap.set(act, false);
		}

		// 0..8 extra keys (Shift, space, ctrl, alt, z, x, c, V...)
		var showExtraHints = (ClientPrefs.data.extraKeyText && extraCount > 0);
		for (i in 0...extraCount)
		{
			var rawLabel:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (i + 1));
			var keyLabel:String = ClientPrefs.isValidExtraKeyName(rawLabel) ? cast(rawLabel, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[i];

			var ex = totalW * i / extraCount;
			var ew = Math.ceil(totalW / extraCount);
			var zone = new HitboxZone(ex, extraY, ew, extraH, 0xFFFFFF00, keyLabel, showExtraHints);
			extraButtons.push(zone);
			extraActions.push(keyLabel);
			extraFlxKeys.push(mapKeyNameToFlxKey(keyLabel));
			add(zone);

			var actKey = 'extra_' + normalizeExtraKeyName(keyLabel);
			justPressedMap.set(actKey, false);
			pressedMap.set(actKey, false);
			justReleasedMap.set(actKey, false);
		}
	}

	private function buildVSliceLayout(totalW:Int, totalH:Int, extraCount:Int, extraAtBottom:Bool, curMania:Int)
	{
		var keyCount:Int = activeLaneActions.length;
		var btnSize:Int = backend.ManiaUtil.getVSliceButtonSize(curMania);
		var centerY:Float = backend.ManiaUtil.getVSliceCenterY(totalH);
		var btnY = centerY - btnSize * 0.5;

		// ergonomic left-thumb + right-thumb clusters matching official FNF mobile V-Slice
		var centers:Array<Float> = backend.ManiaUtil.getVSliceCenters(curMania, totalW, true);

		for (i in 0...keyCount)
		{
			var maxHalfW = btnSize * 0.82;
			var halfLeft:Float = (i > 0) ? Math.min(maxHalfW, (centers[i] - centers[i - 1]) * 0.5) : (btnSize * 0.75);
			var halfRight:Float = (i < keyCount - 1) ? Math.min(maxHalfW, (centers[i + 1] - centers[i]) * 0.5) : (btnSize * 0.75);

			var hitX:Float = centers[i] - halfLeft;
			var hitW:Float = halfLeft + halfRight;
			var hitTop = centerY - btnSize * 0.75;
			var hitBottom:Float = (extraCount > 0 && extraAtBottom) ? (totalH - 56) : totalH;
			var hitH = Math.max(btnSize, hitBottom - hitTop);

			var bx = centers[i] - btnSize * 0.5;
			var dir:Int = backend.ManiaUtil.getLaneAnimSet(curMania, i).dir;
			var col:FlxColor = backend.ManiaUtil.getLaneAccentColor(curMania, i);
			var act:String = activeLaneActions[i];

			// in gameplay (!isPreviewOnly), PlayState's playerStrums ARE the visible V-Slice arrows at (bx, btnY)
			var zone = new VSliceArrowZone(
				bx, btnY, btnSize,
				hitX, hitTop, hitW, hitH,
				dir, col, isPreviewOnly, curMania, i
			);
			laneButtons.push(zone);
			add(zone);

			justPressedMap.set(act, false);
			pressedMap.set(act, false);
			justReleasedMap.set(act, false);
		}

		// configurable extra keys (0..8: shift, space, ctrl, alt, z, x, c, V...)
		if (extraCount > 0)
		{
			var extraH:Int = extraAtBottom ? 56 : Std.int(totalH * 0.18);
			var extraY:Float = extraAtBottom ? (totalH - extraH) : 0;
			var showExtraHints:Bool = ClientPrefs.data.extraKeyText;

			for (i in 0...extraCount)
			{
				var rawLabel:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (i + 1));
				var keyLabel:String = ClientPrefs.isValidExtraKeyName(rawLabel) ? cast(rawLabel, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[i];

				var ex = totalW * i / extraCount;
				var ew = Math.ceil(totalW / extraCount);
				var zone = new HitboxZone(ex, extraY, ew, extraH, 0xFFFFFF00, keyLabel, showExtraHints);
				extraButtons.push(zone);
				extraActions.push(keyLabel);
				extraFlxKeys.push(mapKeyNameToFlxKey(keyLabel));
				add(zone);

				var actKey = 'extra_' + normalizeExtraKeyName(keyLabel);
				justPressedMap.set(actKey, false);
				pressedMap.set(actKey, false);
				justReleasedMap.set(actKey, false);
			}
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (isPreviewOnly)
			return;
		if (_skipNextUpdate)
		{
			_skipNextUpdate = false;
			return;
		}
		pollTouch(false);
	}

	var _laneHeldScratch:Array<Bool> = [];
	var _extraHeldScratch:Array<Bool> = [];
	var _touchPtScratch:flixel.math.FlxPoint = flixel.math.FlxPoint.get();
	var _activeFlxKeysScratch:Map<Int, Bool> = new Map();
	var _extraActHeldScratch:Map<String, Bool> = new Map();
	var _extraActNamesCache:Array<String> = [];
	var _toReleaseScratch:Array<Int> = [];

	public function pollTouch(fromParentUpdate:Bool = false)
	{
		if (isPreviewOnly)
			return;
		if (fromParentUpdate)
			_skipNextUpdate = true;

		var laneCount:Int = activeLaneActions.length;
		if (_laneHeldScratch.length != laneCount) _laneHeldScratch.resize(laneCount);
		for (i in 0...laneCount) _laneHeldScratch[i] = false;

		var extraCount:Int = extraButtons.length;
		if (_extraHeldScratch.length != extraCount) _extraHeldScratch.resize(extraCount);
		for (i in 0...extraCount) _extraHeldScratch[i] = false;

		var laneHeld:Array<Bool> = _laneHeldScratch;
		var extraHeld:Array<Bool> = _extraHeldScratch;
		var pauseHeld = false;

		if (visible && active && !online.OnlineInGameChat.isBlockingTouch())
		{
			var cam = (cameras != null && cameras.length > 0) ? cameras[0] : FlxG.camera;
			#if FLX_TOUCH
			for (touch in FlxG.touches.list)
			{
				if (!touch.pressed) continue;
				touch.getScreenPosition(cam, _touchPtScratch);
				if (online.OnlineInGameChat.isPointOverChatButton(_touchPtScratch.x, _touchPtScratch.y)) continue;
				if (mobile.TouchAuxButtons.isPointOverAny(_touchPtScratch.x, _touchPtScratch.y)) continue;
				if (checkPointHit(_touchPtScratch, laneHeld, extraHeld)) pauseHeld = true;
			}
			#end

			#if !mobile
			if (FlxG.mouse.pressed)
			{
				FlxG.mouse.getScreenPosition(cam, _touchPtScratch);
				if (!online.OnlineInGameChat.isPointOverChatButton(_touchPtScratch.x, _touchPtScratch.y) && !mobile.TouchAuxButtons.isPointOverAny(_touchPtScratch.x, _touchPtScratch.y))
					if (checkPointHit(_touchPtScratch, laneHeld, extraHeld)) pauseHeld = true;
			}
			#end
		}

		var maxAlpha = Math.max(0.0, ClientPrefs.data.hitboxAlpha);

		// auto-hide touch hitbox while playing with a physical gamepad on mobile;
		// tapping the screen immediately restores Controls.controllerMode = false and fades it back
		#if mobile
		var padPlaying:Bool = (!isPreviewOnly && backend.Controls.instance != null && backend.Controls.instance.controllerMode);
		_padAutoHideAlpha = FlxMath.lerp(_padAutoHideAlpha, padPlaying ? 0.0 : 1.0, 0.25);
		if (_padAutoHideAlpha < 0.01) _padAutoHideAlpha = 0.0;
		else if (_padAutoHideAlpha > 0.99) _padAutoHideAlpha = 1.0;
		maxAlpha *= _padAutoHideAlpha;
		#end

		for (i in 0...laneCount)
		{
			var act:String = activeLaneActions[i];
			var wasPressed = pressedMap.get(act) == true;
			var isNow:Bool = laneHeld[i];

			justPressedMap.set(act, !wasPressed && isNow);
			pressedMap.set(act, isNow);
			justReleasedMap.set(act, wasPressed && !isNow);
			laneButtons[i].setPressedVisual(isNow, maxAlpha);
		}

		if (extraCount > 0 || injectedFlxKeys.keys().hasNext())
		{
			_activeFlxKeysScratch.clear();
			_extraActHeldScratch.clear();
			if (_extraActNamesCache.length != extraCount)
			{
				_extraActNamesCache.resize(extraCount);
				for (i in 0...extraCount)
					_extraActNamesCache[i] = 'extra_' + normalizeExtraKeyName(extraActions[i]);
			}
			for (i in 0...extraCount)
			{
				var act:String = _extraActNamesCache[i];
				var isNow:Bool = extraHeld[i];
				extraButtons[i].setPressedVisual(isNow, maxAlpha);

				if (!_extraActHeldScratch.exists(act) || isNow)
					_extraActHeldScratch.set(act, isNow);

				if (isNow && i < extraFlxKeys.length && extraFlxKeys[i] != FlxKey.NONE)
					_activeFlxKeysScratch.set(extraFlxKeys[i], true);
			}
			for (act => isNow in _extraActHeldScratch)
			{
				var wasPressed = pressedMap.get(act) == true;
				justPressedMap.set(act, !wasPressed && isNow);
				pressedMap.set(act, isNow);
				justReleasedMap.set(act, wasPressed && !isNow);
			}
			syncInjectedFlxKeys(_activeFlxKeysScratch);
		}

		if (pauseBg != null)
		{
			var wasPause = pressedMap.get('pause') == true;
			var justPaused = !wasPause && pauseHeld;
			justPressedMap.set('pause', justPaused);
			pressedMap.set('pause', pauseHeld);
			justReleasedMap.set('pause', wasPause && !pauseHeld);
			if (justPaused)
				mobile.MobileHaptic.vibrate(25, 140);
			var baseBgA:Float = (isVSliceMode(isPreviewOnly) ? 0.42 : Math.max(0.22, ClientPrefs.data.hitboxAlpha * 0.48)) * _padAutoHideAlpha;
			pauseBg.alpha = pauseHeld ? Math.min(0.88, baseBgA + 0.35) : baseBgA;
			if (pauseIcon != null)
			{
				if (justPaused)
					pauseIcon.animation.play('press', true);
				var baseIconA:Float = (isVSliceMode(isPreviewOnly) ? 0.90 : Math.max(0.48, ClientPrefs.data.hitboxAlpha)) * _padAutoHideAlpha;
				pauseIcon.alpha = pauseHeld ? (1.0 * _padAutoHideAlpha) : baseIconA;
			}
		}
	}

	private function syncInjectedFlxKeys(activeFlxKeys:Map<Int, Bool>)
	{
		for (code in activeFlxKeys.keys())
		{
			if (!injectedFlxKeys.exists(code))
			{
				injectedFlxKeys.set(code, true);
				setFlxKeyPressed(code, true);
			}
		}

		_toReleaseScratch.resize(0);
		for (code in injectedFlxKeys.keys())
		{
			if (!activeFlxKeys.exists(code))
				_toReleaseScratch.push(code);
		}
		for (code in _toReleaseScratch)
		{
			injectedFlxKeys.remove(code);
			if (!mobile.TouchAuxButtons.isFlxKeyHeld(code))
				setFlxKeyPressed(code, false);
		}
	}

	@:access(flixel.input.FlxKeyManager)
	private function setFlxKeyPressed(code:Int, down:Bool)
	{
		if (code == FlxKey.NONE || FlxG.keys == null)
			return;
		var key = FlxG.keys.getKey(code);
		if (key == null)
			return;

		if (down)
		{
			if (!key.pressed)
			{
				key.press();
				// align last with current so FlxG.inputs.update on the next frame
				// promotes JUST_PRESSED -> PRESSED after exactly 1 frame
				key.last = key.current;
			}
		}
		else
		{
			if (key.pressed)
			{
				key.release();
				key.last = key.current;
			}
		}
	}

	@:access(flixel.input.FlxKeyManager)
	private function releaseAllInjectedFlxKeys()
	{
		for (code in injectedFlxKeys.keys())
		{
			if (FlxG.keys != null)
			{
				var key = FlxG.keys.getKey(code);
				if (key != null && key.pressed)
					key.reset();
			}
		}
		injectedFlxKeys.clear();
	}

	private function checkPointHit(pos:flixel.math.FlxPoint, laneHeld:Array<Bool>, extraHeld:Array<Bool>):Bool
	{
		if (pauseBg != null && pos.x >= pauseBg.x - 10 && pos.x < pauseBg.x + pauseBg.width + 10 && pos.y >= pauseBg.y - 10 && pos.y < pauseBg.y + pauseBg.height + 10)
			return true;

		for (i in 0...extraButtons.length)
		{
			if (extraButtons[i].containsPoint(pos.x, pos.y))
			{
				extraHeld[i] = true;
				return false;
			}
		}

		if (!codenameCustomHintsMuted)
		{
			for (i in 0...laneButtons.length)
			{
				if (laneButtons[i].containsPoint(pos.x, pos.y))
				{
					laneHeld[i] = true;
					return false;
				}
			}
		}
		return false;
	}

	public function isJustPressed(action:String):Bool
		return justPressedMap.get(action) == true;

	public function isPressed(action:String):Bool
		return pressedMap.get(action) == true;

	public function isJustReleased(action:String):Bool
		return justReleasedMap.get(action) == true;

	public static function normalizeExtraKeyName(name:String):String
	{
		if (name == null) return '';
		var k = name.toLowerCase().trim();
		return switch (k)
		{
			case 'control' | 'lcontrol' | 'rcontrol': 'ctrl';
			case 'lshift' | 'rshift': 'shift';
			case 'lalt' | 'ralt': 'alt';
			case 'escape': 'esc';
			case 'capslock': 'caps';
			case 'backspace': 'bckspc';
			case 'return': 'enter';
			default: k;
		}
	}

	public static function checkExtraKey(name:String, mode:Int):Bool
	{
		if (name == null || name.length == 0) return false;
		var norm:String = normalizeExtraKeyName(name);
		// also honor gamepad-bound extra keys so controller users trigger mod mechanics identically
		if (backend.Controls.instance != null && ClientPrefs.data != null && ClientPrefs.data.extraKey > 0)
		{
			var maxSlots = Std.int(Math.min(4, ClientPrefs.data.extraKey));
			for (slot in 0...maxSlots)
			{
				var rawLabel:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (slot + 1));
				var keyLabel:String = ClientPrefs.isValidExtraKeyName(rawLabel) ? cast(rawLabel, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[slot];
				if (normalizeExtraKeyName(keyLabel) == norm)
				{
					var bindKey = 'extra_key_' + (slot + 1);
					var hit:Bool = switch (mode)
					{
						case 0: backend.Controls.instance.justPressed(bindKey);
						case 1: backend.Controls.instance.pressed(bindKey);
						case 2: backend.Controls.instance.justReleased(bindKey);
						default: false;
					};
					if (hit) return true;
				}
			}
		}
		if (mobile.TouchAuxButtons.checkKey(name, mode))
			return true;
		if (current == null) return false;
		var act = 'extra_' + norm;
		return switch (mode)
		{
			case 0: current.isJustPressed(act);
			case 1: current.isPressed(act);
			case 2: current.isJustReleased(act);
			default: false;
		}
	}

	public static function mapKeyNameToFlxKey(name:String):FlxKey
	{
		if (name == null) return FlxKey.NONE;
		return switch (normalizeExtraKeyName(name))
		{
			case 'shift': FlxKey.SHIFT;
			case 'space': FlxKey.SPACE;
			case 'ctrl': FlxKey.CONTROL;
			case 'alt': FlxKey.ALT;
			case 'enter': FlxKey.ENTER;
			case 'esc': FlxKey.ESCAPE;
			case 'tab': FlxKey.TAB;
			case 'caps': FlxKey.CAPSLOCK;
			case 'bckspc': FlxKey.BACKSPACE;
			case 'up': FlxKey.UP;
			case 'down': FlxKey.DOWN;
			case 'left': FlxKey.LEFT;
			case 'right': FlxKey.RIGHT;
			case '0': FlxKey.ZERO;
			case '1': FlxKey.ONE;
			case '2': FlxKey.TWO;
			case '3': FlxKey.THREE;
			case '4': FlxKey.FOUR;
			case '5': FlxKey.FIVE;
			case '6': FlxKey.SIX;
			case '7': FlxKey.SEVEN;
			case '8': FlxKey.EIGHT;
			case '9': FlxKey.NINE;
			case '`': FlxKey.GRAVEACCENT;
			case '-': FlxKey.MINUS;
			case '+': FlxKey.PLUS;
			case '[': FlxKey.LBRACKET;
			case ']': FlxKey.RBRACKET;
			case '\\': FlxKey.BACKSLASH;
			case ';': FlxKey.SEMICOLON;
			case "'": FlxKey.QUOTE;
			case ',': FlxKey.COMMA;
			case '.': FlxKey.PERIOD;
			case '/': FlxKey.SLASH;
			case 'ins': FlxKey.INSERT;
			case 'del': FlxKey.DELETE;
			case 'home': FlxKey.HOME;
			case 'end': FlxKey.END;
			case 'pgup': FlxKey.PAGEUP;
			case 'pgdown': FlxKey.PAGEDOWN;
			case 'prtscrn': FlxKey.PRINTSCREEN;
			case 'numlk': FlxKey.NUMLOCK;
			case 'menu': FlxKey.MENU;
			case 'win': FlxKey.WINDOWS;
			case '#0': FlxKey.NUMPADZERO;
			case '#1': FlxKey.NUMPADONE;
			case '#2': FlxKey.NUMPADTWO;
			case '#3': FlxKey.NUMPADTHREE;
			case '#4': FlxKey.NUMPADFOUR;
			case '#5': FlxKey.NUMPADFIVE;
			case '#6': FlxKey.NUMPADSIX;
			case '#7': FlxKey.NUMPADSEVEN;
			case '#8': FlxKey.NUMPADEIGHT;
			case '#9': FlxKey.NUMPADNINE;
			case '#/': FlxKey.NUMPADSLASH;
			case '#*': FlxKey.NUMPADMULTIPLY;
			case '#-': FlxKey.NUMPADMINUS;
			case '#+': FlxKey.NUMPADPLUS;
			case '#.': FlxKey.NUMPADPERIOD;
			default: FlxKey.fromString(normalizeExtraKeyName(name).toUpperCase());
		}
	}

	public var codenameKeyCount:Int = 0;
	public var codenameCustomHintsMuted:Bool = false;

	private static var _sampledSkinColors:Map<String, FlxColor> = new Map();
	private static var _shaderColorOnlyCache:haxe.ds.ObjectMap<openfl.display.Shader, Bool> = new haxe.ds.ObjectMap();

	public function setLaneColors(colors:Array<FlxColor>)
	{
		if (colors == null || laneButtons == null || laneButtons.length == 0) return;
		var n = Std.int(Math.min(colors.length, laneButtons.length));
		for (i in 0...n)
		{
			if (laneButtons[i] != null)
				laneButtons[i].setColor(colors[i]);
		}
	}

	public static function sampleNoteSkinColor(
		bmp:BitmapData,
		cacheId:String,
		frames:FlxFramesCollection,
		prefixes:Array<String>,
		fallback:FlxColor,
		pixelCol:Int = -1,
		pixelRow:Int = 1,
		pixelCols:Int = 4,
		pixelRows:Int = 5
	):FlxColor
	{
		if (cacheId != null && cacheId.length > 0 && _sampledSkinColors.exists(cacheId))
			return _sampledSkinColors.get(cacheId);

		if (bmp == null || bmp.image == null || bmp.image.data == null || bmp.width <= 0 || bmp.height <= 0)
			return fallback;

		var rx = 0;
		var ry = 0;
		var rw = 0;
		var rh = 0;

		if (pixelCol >= 0 && pixelCols > 0 && pixelRows > 0)
		{
			var cw = Std.int(Math.floor(bmp.width / pixelCols));
			var ch = Std.int(Math.floor(bmp.height / pixelRows));
			rx = Std.int(Math.max(0, Math.min(pixelCols - 1, pixelCol))) * cw;
			ry = Std.int(Math.max(0, Math.min(pixelRows - 1, pixelRow))) * ch;
			rw = cw;
			rh = ch;
		}
		else if (frames != null && frames.frames != null && prefixes != null)
		{
			var matched:FlxFrame = null;
			for (pref in prefixes)
			{
				if (pref == null || pref.length == 0) continue;
				var prefLow = pref.toLowerCase();
				for (fr in frames.frames)
				{
					if (fr != null && fr.name != null && fr.frame != null && fr.name.toLowerCase().startsWith(prefLow))
					{
						matched = fr;
						break;
					}
				}
				if (matched != null) break;
			}
			if (matched != null && matched.frame != null)
			{
				rx = Std.int(Math.round(matched.frame.x));
				ry = Std.int(Math.round(matched.frame.y));
				rw = Std.int(Math.round(matched.frame.width));
				rh = Std.int(Math.round(matched.frame.height));
			}
		}

		if (rw <= 0 || rh <= 0)
			return fallback;

		var x0 = Std.int(Math.max(0, rx));
		var y0 = Std.int(Math.max(0, ry));
		var x1 = Std.int(Math.min(bmp.width, rx + rw));
		var y1 = Std.int(Math.min(bmp.height, ry + rh));
		if (x1 <= x0 || y1 <= y0) return fallback;

		var stepX = Std.int(Math.max(1, Math.floor((x1 - x0) / 16)));
		var stepY = Std.int(Math.max(1, Math.floor((y1 - y0) / 16)));

		var sumR:Float = 0;
		var sumG:Float = 0;
		var sumB:Float = 0;
		var weightSum:Float = 0;

		var py:Int = y0;
		while (py < y1)
		{
			var px:Int = x0;
			while (px < x1)
			{
				var c:Int = bmp.getPixel32(px, py);
				var a:Int = (c >>> 24) & 0xFF;
				if (a >= 115)
				{
					var r:Int = (c >> 16) & 0xFF;
					var g:Int = (c >> 8) & 0xFF;
					var b:Int = c & 0xFF;
					var maxC = Std.int(Math.max(r, Math.max(g, b)));
					var minC = Std.int(Math.min(r, Math.min(g, b)));
					var chroma:Int = maxC - minC;
					// ignore dark outline strokes so interior fill color dominates; keep light gray fills strong
					var w:Float = (maxC < 26) ? 0.03 : (1.0 + (chroma / 255.0) * 3.5);
					sumR += r * w;
					sumG += g * w;
					sumB += b * w;
					weightSum += w;
				}
				px += stepX;
			}
			py += stepY;
		}

		var result:FlxColor = fallback;
		if (weightSum > 0.001)
		{
			var fr = sumR / weightSum;
			var fg = sumG / weightSum;
			var fb = sumB / weightSum;
			var maxAvg = Math.max(fr, Math.max(fg, fb));
			var minAvg = Math.min(fr, Math.min(fg, fb));
			var spread:Float = maxAvg - minAvg;

			if (spread < 26.0)
			{
				// monochrome / grayscale note skin (e.g. B&W mods): lift very dark grays into visible silver-gray
				var luma = fr * 0.299 + fg * 0.587 + fb * 0.114;
				var targetLuma = Math.max(132.0, Math.min(220.0, luma < 132.0 ? (132.0 + luma * 0.35) : luma));
				var scaleL:Float = (luma > 1.0) ? (targetLuma / luma) : 1.0;
				if (luma <= 1.0)
				{
					fr = targetLuma;
					fg = targetLuma;
					fb = targetLuma;
				}
				else
				{
					fr = Math.min(240.0, fr * scaleL);
					fg = Math.min(240.0, fg * scaleL);
					fb = Math.min(240.0, fb * scaleL);
				}
			}
			else if (maxAvg < 110.0 && maxAvg > 1.0)
			{
				// lift very dark chromatic skins slightly so the hitbox stays clearly visible when tapped
				var boost = 115.0 / maxAvg;
				fr = Math.min(255.0, fr * boost);
				fg = Math.min(255.0, fg * boost);
				fb = Math.min(255.0, fb * boost);
			}

			result = FlxColor.fromRGB(
				Std.int(Math.max(0, Math.min(255, Math.round(fr)))),
				Std.int(Math.max(0, Math.min(255, Math.round(fg)))),
				Std.int(Math.max(0, Math.min(255, Math.round(fb)))),
				255
			);
		}

		if (cacheId != null && cacheId.length > 0)
			_sampledSkinColors.set(cacheId, result);
		return result;
	}

	static function stripGlslComments(src:String):String
	{
		if (src == null || src.length == 0) return '';
		var s = ~/\/\*[\s\S]*?\*\//g.replace(src, ' ');
		return ~/\/\/[^\n]*/g.replace(s, ' ');
	}

	static function isColorGradeFilter(f:BitmapFilter):Bool
	{
		if (f == null) return false;
		if (Std.isOfType(f, ColorMatrixFilter)) return true;
		if (!Std.isOfType(f, ShaderFilter)) return false;

		var sh = cast(f, ShaderFilter).shader;
		if (sh == null) return false;
		if (_shaderColorOnlyCache.exists(sh))
			return _shaderColorOnlyCache.get(sh);

		var ok = false;
		if (Std.isOfType(sh, shaders.AdjustColorShader))
		{
			ok = true;
		}
		else
		{
			var namedDecision:Null<Bool> = null;
			if (Std.isOfType(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader))
			{
				var rawName:String = cast(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader).shaderName;
				if (rawName != null && rawName.length > 0)
				{
					var base = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(rawName.trim())).toLowerCase();
					namedDecision = switch (base)
					{
						case 'greyscaleeffect' | 'grayscaleeffect' | 'grayscale' | 'greyscale'
							| 'colorswap' | 'coloroverrideeffect' | 'colorfilleffect'
							| 'monochrome' | 'monochromeeffect' | 'sepia' | 'sepiaeffect'
							| 'invert' | 'inverteffect' | 'bnw' | 'blackandwhite':
							true;
						case 'bloomeffect' | 'bloom' | 'blureffect' | 'betterblureffect' | 'barrelblureffect'
							| 'chromabeffect' | 'chromaticaberration' | 'scanlineeffect' | 'barseffect'
							| 'mirrorrepeateffect' | 'mirrorrepeatwarpeffect' | 'mirrorrepeatwarpbackblendeffect'
							| 'perlinsmokeeffect' | 'vignetteeffect' | 'coloredvignette'
							| 'mosaiceffect' | 'wiggleeffect' | 'sobeleffect' | 'heateffect' | 'popoeffect'
							| 'pixelzoomshader':
							false;
						default:
							null;
					};
				}
			}

			if (namedDecision != null)
			{
				ok = namedDecision;
			}
			else
			{
				var src:String = null;
				if (Std.isOfType(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader))
					src = cast(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader).rawFragmentSource;
				if (src == null || src.length == 0)
					try { src = sh.glFragmentSource; } catch (_:Dynamic) {}
				if (src != null && src.length > 0)
				{
					var low = stripGlslComments(src).toLowerCase();
					// reject spatial warps, multi-tap blurs/bloom, scanlines, bars, vignettes
					// unpremultiplied additive brightness (color.rgb += vec3(brightness...))
					var hasUnsafeOp = low.indexOf('fisheye') >= 0 || low.indexOf('barrel') >= 0
						|| low.indexOf('vortex') >= 0 || low.indexOf('swirl') >= 0
						|| low.indexOf('ripple') >= 0 || low.indexOf('rain') >= 0
						|| low.indexOf('heatwave') >= 0 || low.indexOf('mosaic') >= 0
						|| low.indexOf('pixelate') >= 0 || low.indexOf('aberration') >= 0
						|| low.indexOf('chromab') >= 0 || low.indexOf('scanline') >= 0
						|| low.indexOf('vignette') >= 0 || low.indexOf('perlin') >= 0
						|| low.indexOf('cnoise') >= 0 || low.indexOf('sobel') >= 0
						|| low.indexOf('wiggle') >= 0 || low.indexOf('gaussian') >= 0
						|| low.indexOf('itime') >= 0 || low.indexOf('fragcoord') >= 0
						|| low.indexOf('alpha = 1') >= 0 || low.indexOf('alpha=1') >= 0
						|| ~/\+\s*=\s*(?:vec[34]\s*\(\s*)?brightness\b/.match(low);
					if (!hasUnsafeOp)
					{
						ok = low.indexOf('0.299') >= 0 || low.indexOf('0.2126') >= 0 || low.indexOf('0.2125') >= 0
							|| low.indexOf('0.212') >= 0 || low.indexOf('0.587') >= 0 || low.indexOf('0.7152') >= 0
							|| low.indexOf('0.333') >= 0 || low.indexOf('0.59') >= 0
							|| low.indexOf('luma') >= 0 || low.indexOf('luminance') >= 0
							|| low.indexOf('gray') >= 0 || low.indexOf('grey') >= 0
							|| low.indexOf('saturat') >= 0 || low.indexOf('desatur') >= 0
							|| low.indexOf('monochrome') >= 0 || low.indexOf('sepia') >= 0
							|| low.indexOf('invert') >= 0 || low.indexOf('bnw') >= 0
							|| low.indexOf('blackandwhite') >= 0 || low.indexOf('blackwhite') >= 0
							|| low.indexOf('uhue') >= 0 || low.indexOf('usaturation') >= 0
							|| low.indexOf('ubrightness') >= 0 || low.indexOf('ucontrast') >= 0
							|| low.indexOf('rgb2hsv') >= 0 || low.indexOf('hsv2rgb') >= 0
							|| low.indexOf('1.0 - col') >= 0 || low.indexOf('1.0-col') >= 0
							|| low.indexOf('1. - col') >= 0 || low.indexOf('1.-col') >= 0;
					}
				}
			}
		}

		_shaderColorOnlyCache.set(sh, ok);
		return ok;
	}

	public static function resolveMirroredCameraFilters(camHUD:FlxCamera, camGame:FlxCamera, ?outList:Array<BitmapFilter>):Array<BitmapFilter>
	{
		if (!backend.PsychCamera.areShadersAllowed()) return null;

		var result:Array<BitmapFilter> = outList;
		if (result != null) result.resize(0);

		function appendFilter(f:BitmapFilter)
		{
			if (f == null || !isColorGradeFilter(f)) return;
			if (Std.isOfType(f, ShaderFilter))
			{
				var sh = cast(f, ShaderFilter).shader;
				if (sh == null) return;
				if (Std.isOfType(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader)
					&& cast(sh, shaders.ErrorHandledShader.ErrorHandledRuntimeShader).isMissingOrFallback)
					return;
				if (Std.isOfType(sh, backend.CNECompact.CneShader)
					&& cast(sh, backend.CNECompact.CneShader).isIdentity())
					return;
			}
			if (result == null) result = [];
			if (!result.contains(f))
				result.push(f);
		}

		if (camHUD != null && camHUD.filtersEnabled && camHUD.filters != null && camHUD.filters.length > 0)
		{
			for (f in camHUD.filters)
				appendFilter(f);
		}

		// only mirror color/grayscale/tone shaders from camGame onto touch hitboxes if they preserve alpha;
		// generative/additive/time-driven world shaders must stay on camGame so notes on camHUD match PC 1:1
		if (camGame != null && camGame.filtersEnabled && camGame.filters != null && camGame.filters.length > 0)
		{
			for (f in camGame.filters)
				appendFilter(f);
		}

		return (result != null && result.length > 0) ? result : null;
	}

	public static function clearDynamicVisualCaches()
	{
		_sampledSkinColors.clear();
		_shaderColorOnlyCache.clear();
	}

	public function setCustomHintsMute(muted:Bool)
	{
		codenameCustomHintsMuted = muted;
		for (b in laneButtons)
			if (b != null) b.visible = !muted;
	}

	public function setCodenameDynamicLayout(keyCount:Int, ?colors:Array<FlxColor>, ?labels:Array<String>)
	{
		var kc = Std.int(Math.max(1, Math.min(20, keyCount)));
		codenameKeyCount = kc;

		for (m in members)
			if (m != null) m.destroy();
		releaseAllInjectedFlxKeys();
		clear();
		laneButtons = [];
		extraButtons = [];
		extraActions = [];
		extraFlxKeys = [];
		pauseBg = null;
		pauseIcon = null;
		justPressedMap.clear();
		pressedMap.clear();
		justReleasedMap.clear();

		activeLaneActions = (kc <= 9)
			? backend.ManiaUtil.getKeysArray(kc - 1)
			: [for (i in 0...kc) 'codename_lane_$i'];
		var totalW:Int = FlxG.width;
		var totalH:Int = FlxG.height;
		var extraCount = Std.int(Math.max(0, Math.min(ClientPrefs.MAX_EXTRA_KEYS, ClientPrefs.data.extraKey)));
		var extraAtBottom = (ClientPrefs.data.hitboxLocation != 'Top');
		var extraH:Int = (extraCount > 0) ? Std.int(totalH * 0.20) : 0;
		var laneY:Int = (!extraAtBottom && extraCount > 0) ? extraH : 0;
		var laneH:Int = totalH - extraH;
		var extraY:Int = extraAtBottom ? laneH : 0;

		var useTwoRows = (kc > 10);
		var topCount:Int = useTwoRows ? Math.ceil(kc * 0.5) : kc;
		var botCount:Int = useTwoRows ? (kc - topCount) : 0;
		var topRowH:Int = useTwoRows ? Math.floor(laneH * 0.5) : laneH;
		var botRowH:Int = useTwoRows ? (laneH - topRowH) : laneH;
		for (i in 0...kc)
		{
			var isBot = useTwoRows && (i >= topCount);
			var colIdx:Int = isBot ? (i - topCount) : i;
			var rowCols:Int = isBot ? botCount : topCount;
			var zy:Int = isBot ? (laneY + topRowH) : laneY;
			var zh:Int = isBot ? botRowH : topRowH;
			var lx = totalW * colIdx / rowCols;
			var lw = Math.ceil(totalW / rowCols);
			var col:FlxColor = (colors != null && i < colors.length) ? colors[i] : 0xFF88AAFF;
			var lbl:String = (labels != null && i < labels.length) ? labels[i] : 'K${i + 1}';
			var act:String = activeLaneActions[i];
			var zone = new HitboxZone(lx, zy, lw, zh, col, lbl, kc <= 9 || useTwoRows);
			if (codenameCustomHintsMuted) zone.visible = false;
			laneButtons.push(zone);
			add(zone);
			justPressedMap.set(act, false);
			pressedMap.set(act, false);
			justReleasedMap.set(act, false);
		}

		var showExtraHints:Bool = ClientPrefs.data.extraKeyText;
		for (i in 0...extraCount)
		{
			var rawLabel:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (i + 1));
			var keyLabel:String = ClientPrefs.isValidExtraKeyName(rawLabel) ? cast(rawLabel, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[i];

			var ex = totalW * i / extraCount;
			var ew = Math.ceil(totalW / extraCount);
			var zone = new HitboxZone(ex, extraY, ew, extraH, 0xFFFFFF00, keyLabel, showExtraHints);
			if (codenameCustomHintsMuted) zone.visible = false;
			extraButtons.push(zone);
			extraActions.push(keyLabel);
			extraFlxKeys.push(mapKeyNameToFlxKey(keyLabel));
			add(zone);

			var actKey = 'extra_' + normalizeExtraKeyName(keyLabel);
			justPressedMap.set(actKey, false);
			pressedMap.set(actKey, false);
			justReleasedMap.set(actKey, false);
		}

		if (!isPreviewOnly && ClientPrefs.data.hitboxPauseButton)
		{
			var pSize = 68;
			var pBmp = new BitmapData(pSize, pSize, true, 0x00000000);
			var pShape = new Shape();
			pShape.graphics.beginFill(0x0E1117, 0.55);
			pShape.graphics.drawCircle(pSize * 0.5, pSize * 0.5, pSize * 0.47);
			pShape.graphics.endFill();
			pShape.graphics.lineStyle(2.5, 0xFFFFFF, 0.35);
			pShape.graphics.drawCircle(pSize * 0.5, pSize * 0.5, pSize * 0.46);
			pShape.graphics.lineStyle();
			pShape.graphics.beginFill(0xFFFFFF, 0.92);
			pShape.graphics.drawRoundRect(20, 17, 10, 34, 5, 5);
			pShape.graphics.drawRoundRect(38, 17, 10, 34, 5, 5);
			pShape.graphics.endFill();
			pBmp.draw(pShape);

			pauseBg = new FlxSprite(FlxG.width - pSize - 20, 20, pBmp);
			pauseBg.alpha = Math.max(0.45, ClientPrefs.data.hitboxAlpha);
			add(pauseBg);

			justPressedMap.set('pause', false);
			pressedMap.set('pause', false);
			justReleasedMap.set('pause', false);
		}

		if (cameras != null && cameras.length > 0)
			this.cameras = cameras;
	}

	override public function destroy()
	{
		releaseAllInjectedFlxKeys();
		clearDynamicVisualCaches();
		if (_touchPtScratch != null)
		{
			_touchPtScratch.put();
			_touchPtScratch = null;
		}
		if (current == this)
			current = null;
		super.destroy();
	}
}

private class TouchZoneBase extends FlxSpriteGroup
{
	public function containsPoint(px:Float, py:Float):Bool
		return false;

	public function setPressedVisual(pressed:Bool, maxAlpha:Float) {}

	public function setColor(col:FlxColor) {}
}

private class HitboxZone extends TouchZoneBase
{
	private var fillSpr:FlxSprite;
	private var borderSpr:FlxSprite;
	private var labelTxt:FlxText;
	private var idleAlpha:Float = 0.04;
	public var zoneX:Float;
	public var zoneY:Float;
	public var zoneW:Int;
	public var zoneH:Int;

	public function new(x:Float, y:Float, w:Int, h:Int, color:FlxColor, label:String, showHint:Bool)
	{
		super(x, y);
		this.zoneX = x;
		this.zoneY = y;
		this.zoneW = w;
		this.zoneH = h;

		// white gradient bitmap tinted via sprite.color so lane colors can update dynamically with no
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(w, h, Math.PI / 2, 0, 0);
		shape.graphics.beginGradientFill(GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0xFFFFFF], [0.05, 0.25, 0.85], [0, 140, 255], mat);
		shape.graphics.drawRect(0, 0, w, h);
		shape.graphics.endFill();
		shape.graphics.lineStyle(1, 0xFFFFFF, 0.25);
		shape.graphics.drawRect(1, 1, w - 2, h - 2);
		bmp.draw(shape);

		var baseAlpha:Float = ClientPrefs.data.hitboxAlpha;
		var initAlpha:Float = (baseAlpha <= 0.01) ? 0 : baseAlpha * 0.35;

		fillSpr = new FlxSprite(0, 0, bmp);
		fillSpr.color = color;
		fillSpr.alpha = initAlpha;
		add(fillSpr);

		borderSpr = new FlxSprite(0, 0).makeGraphic(w, 2, FlxColor.WHITE);
		borderSpr.color = color;
		borderSpr.alpha = (baseAlpha <= 0.01) ? 0 : baseAlpha * 0.45;
		add(borderSpr);

		if (showHint && label != null && label.length > 0)
		{
			var fSize:Int = (h < 72 || w < 150) ? 16 : 20;
			labelTxt = new FlxText(0, 0, w, label, fSize);
			labelTxt.setFormat(Paths.font('vcr.ttf'), fSize, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			labelTxt.y = (h < 120) ? ((h - labelTxt.height) * 0.5) : (h - 42);
			labelTxt.alpha = (baseAlpha <= 0.01) ? 0 : 0.65;
			add(labelTxt);
		}
	}

	override public function containsPoint(px:Float, py:Float):Bool
	{
		return px >= zoneX && px < zoneX + zoneW && py >= zoneY && py < zoneY + zoneH;
	}

	override public function setColor(col:FlxColor)
	{
		if (fillSpr != null) fillSpr.color = col;
		if (borderSpr != null) borderSpr.color = col;
	}

	override public function setPressedVisual(pressed:Bool, maxAlpha:Float)
	{
		var baseAlpha:Float = maxAlpha;
		if (baseAlpha <= 0.005)
		{
			fillSpr.alpha = 0;
			borderSpr.alpha = 0;
			if (labelTxt != null) labelTxt.alpha = 0;
			return;
		}
		var idleFill = baseAlpha * 0.35;
		var activeFill = Math.max(0.22, baseAlpha);
		fillSpr.alpha = FlxMath.lerp(fillSpr.alpha, pressed ? activeFill : idleFill, 0.45);

		var idleBorder = baseAlpha * 0.45;
		var activeBorder = Math.max(0.45, baseAlpha);
		borderSpr.alpha = pressed ? activeBorder : idleBorder;
		if (labelTxt != null)
			labelTxt.alpha = pressed ? 1.0 : 0.55;
	}
}

private class VSliceArrowZone extends TouchZoneBase
{
	private var idleSpr:FlxSprite;
	private var glowSpr:FlxSprite;
	private var hitX:Float;
	private var hitY:Float;
	private var hitW:Float;
	private var hitH:Float;
	private var showVisual:Bool;
	private var baseScale:Float = 1.0;

	public function new(x:Float, y:Float, size:Int, hitX:Float, hitY:Float, hitW:Float, hitH:Float, dir:Int, accentColor:FlxColor, showVisual:Bool = true, ?curMania:Int = 3, ?laneIdx:Null<Int>)
	{
		super(x, y);
		this.hitX = hitX;
		this.hitY = hitY;
		this.hitW = hitW;
		this.hitH = hitH;
		this.showVisual = showVisual;

		if (showVisual)
		{
			var baseAlpha:Float = ClientPrefs.data.hitboxAlpha;
			var idleA:Float = (baseAlpha <= 0.005) ? 0.0 : Math.max(0.32, baseAlpha * 0.90);

			var lane:Int = (laneIdx != null) ? laneIdx : dir;
			var animSet = backend.ManiaUtil.getLaneAnimSet(curMania, lane);
			var vScale:Float = backend.ManiaUtil.getVSliceStrumScale(curMania, false);

			var skin:String = objects.Note.defaultNoteSkin;
			var customSkin:String = skin + objects.Note.getNoteSkinPostfix();
			if (Paths.fileExists('images/' + customSkin + '.png', IMAGE))
				skin = customSkin;

			var candidates:Array<String> = (skin != objects.Note.defaultNoteSkin)
				? [skin, objects.Note.defaultNoteSkin]
				: [skin];
			var atlas:flixel.graphics.frames.FlxAtlasFrames = null;
			var testSpr:FlxSprite = null;
			for (candidateSkin in candidates)
			{
				var candidateAtlas = Paths.getSparrowAtlas(candidateSkin);
				if (candidateAtlas == null) continue;
				var spr = new FlxSprite();
				spr.frames = candidateAtlas;
				spr.animation.addByPrefix('static', animSet.staticAnim, 24, false);
				if (spr.animation.getByName('static') != null)
				{
					atlas = candidateAtlas;
					testSpr = spr;
					break;
				}
				spr.destroy();
			}

			if (testSpr != null && atlas != null)
			{
				baseScale = vScale;
				idleSpr = testSpr;
				idleSpr.animation.play('static');
				idleSpr.antialiasing = ClientPrefs.data.antialiasing;
				idleSpr.scale.set(vScale, vScale);
				idleSpr.updateHitbox();
				idleSpr.centerOffsets();
				idleSpr.centerOrigin();
				idleSpr.setPosition((size - idleSpr.width) * 0.5, (size - idleSpr.height) * 0.5);
				idleSpr.alpha = idleA;
				add(idleSpr);

				glowSpr = new FlxSprite();
				glowSpr.frames = atlas;
				glowSpr.animation.addByPrefix('confirm', animSet.confirmAnim, 24, false);
				if (glowSpr.animation.getByName('confirm') == null)
					glowSpr.animation.addByPrefix('confirm', animSet.staticAnim, 24, false);
				glowSpr.animation.play('confirm');
				glowSpr.antialiasing = ClientPrefs.data.antialiasing;
				glowSpr.scale.set(vScale, vScale);
				glowSpr.updateHitbox();
				glowSpr.centerOffsets();
				glowSpr.centerOrigin();
				glowSpr.setPosition((size - glowSpr.width) * 0.5, (size - glowSpr.height) * 0.5);
				if (!ClientPrefs.isNoteRGBDisabled())
				{
					var cols:Array<FlxColor> = backend.ManiaUtil.getNoteRGB(curMania, lane, false);
					if (cols != null && cols.length >= 3)
					{
						var pal = new shaders.RGBPalette();
						pal.r = cols[0];
						pal.g = cols[1];
						pal.b = cols[2];
						glowSpr.shader = pal.shader;
					}
				}
				glowSpr.alpha = 0;
				add(glowSpr);
			}
			else
			{
				var angleRad:Float = switch (dir)
				{
					case 0: -Math.PI * 0.5;
					case 1: Math.PI;
					case 2: 0.0;
					default: Math.PI * 0.5;
				};
				baseScale = 1.0;

				idleSpr = new FlxSprite(0, 0, renderArrowBitmap(size, angleRad, 0x8FA7BE, 0x0E1117, 0.95));
				idleSpr.centerOrigin();
				idleSpr.alpha = idleA;
				add(idleSpr);

				var pressRgb:Int = accentColor & 0x00FFFFFF;
				glowSpr = new FlxSprite(0, 0, renderArrowBitmap(size, angleRad, pressRgb, 0xFFFFFF, 0.98));
				glowSpr.centerOrigin();
				glowSpr.alpha = 0;
				add(glowSpr);
			}
		}
	}

	private static function renderArrowBitmap(size:Int, angleRad:Float, fillCol:Int, borderCol:Int, alphaVal:Float):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var shape = new Shape();
		var c = size * 0.5;
		var r = size * 0.36;
		var cosA = Math.cos(angleRad);
		var sinA = Math.sin(angleRad);

		// rounded FNF-style chunky arrow pointing UP before rotation
		var pts:Array<Array<Float>> = [
			[0.0, -0.96],
			[0.92, 0.02],
			[0.37, 0.02],
			[0.37, 0.82],
			[-0.37, 0.82],
			[-0.37, 0.02],
			[-0.92, 0.02]
		];

		inline function drawPoly(strokeWidth:Float, strokeCol:Int, strokeAlpha:Float, doFill:Bool, fCol:Int, fAlpha:Float)
		{
			if (strokeWidth > 0)
				shape.graphics.lineStyle(strokeWidth, strokeCol, strokeAlpha, true, null, CapsStyle.ROUND, JointStyle.ROUND);
			else
				shape.graphics.lineStyle();

			if (doFill)
				shape.graphics.beginFill(fCol, fAlpha);

			for (k in 0...pts.length)
			{
				var px:Float = pts[k][0] * r;
				var py:Float = pts[k][1] * r;
				var rx:Float = c + (px * cosA - py * sinA);
				var ry:Float = c + (px * sinA + py * cosA);
				if (k == 0)
					shape.graphics.moveTo(rx, ry);
				else
					shape.graphics.lineTo(rx, ry);
			}
			var fx:Float = c + (pts[0][0] * r * cosA - pts[0][1] * r * sinA);
			var fy:Float = c + (pts[0][0] * r * sinA + pts[0][1] * r * cosA);
			shape.graphics.lineTo(fx, fy);

			if (doFill)
				shape.graphics.endFill();
		}

		drawPoly(11.5, borderCol, alphaVal, false, 0, 0);
		drawPoly(5.5, fillCol, alphaVal, true, fillCol, alphaVal);

		bmp.draw(shape);
		return bmp;
	}

	override public function containsPoint(px:Float, py:Float):Bool
	{
		return px >= hitX && px < hitX + hitW && py >= hitY && py < hitY + hitH;
	}

	override public function setPressedVisual(pressed:Bool, maxAlpha:Float)
	{
		if (!showVisual || idleSpr == null || glowSpr == null)
			return;
		var baseAlpha:Float = maxAlpha;
		if (baseAlpha <= 0.005)
		{
			idleSpr.alpha = 0;
			glowSpr.alpha = 0;
			return;
		}
		var idleA = Math.max(0.32, baseAlpha * 0.90);
		var pressA = Math.min(1.0, Math.max(0.65, baseAlpha + 0.25));
		var s:Float = baseScale * (pressed ? 0.93 : 1.0);

		idleSpr.alpha = FlxMath.lerp(idleSpr.alpha, pressed ? pressA : idleA, 0.5);
		idleSpr.scale.set(FlxMath.lerp(idleSpr.scale.x, s, 0.5), FlxMath.lerp(idleSpr.scale.y, s, 0.5));
		glowSpr.alpha = FlxMath.lerp(glowSpr.alpha, pressed ? 0.88 : 0.0, 0.55);
		glowSpr.scale.set(idleSpr.scale.x, idleSpr.scale.y);
	}
}

private class VSliceExtraZone extends TouchZoneBase
{
	private var bgSpr:FlxSprite;
	private var glowSpr:FlxSprite;
	private var labelTxt:FlxText;
	private var zoneX:Float;
	private var zoneY:Float;
	private var zoneW:Int;
	private var zoneH:Int;

	public function new(x:Float, y:Float, w:Int, h:Int, label:String, showHint:Bool)
	{
		super(x, y);
		this.zoneX = x;
		this.zoneY = y;
		this.zoneW = w;
		this.zoneH = h;

		var baseAlpha:Float = ClientPrefs.data.hitboxAlpha;
		var idleA:Float = (baseAlpha <= 0.005) ? 0.0 : Math.max(0.28, baseAlpha * 0.88);

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(0x181E2B, 0.80);
		sh.graphics.drawRoundRect(2, 2, w - 4, h - 4, 24, 24);
		sh.graphics.endFill();
		sh.graphics.lineStyle(2.5, 0x8FA7BE, 0.85);
		sh.graphics.drawRoundRect(2, 2, w - 4, h - 4, 24, 24);
		bmp.draw(sh);

		bgSpr = new FlxSprite(0, 0, bmp);
		bgSpr.alpha = idleA;
		add(bgSpr);

		var gBmp = new BitmapData(w, h, true, 0x00000000);
		var gSh = new Shape();
		gSh.graphics.beginFill(0xFFD700, 0.45);
		gSh.graphics.drawRoundRect(2, 2, w - 4, h - 4, 24, 24);
		gSh.graphics.endFill();
		gSh.graphics.lineStyle(3, 0xFFFFFF, 0.95);
		gSh.graphics.drawRoundRect(2, 2, w - 4, h - 4, 24, 24);
		gBmp.draw(gSh);

		glowSpr = new FlxSprite(0, 0, gBmp);
		glowSpr.alpha = 0;
		add(glowSpr);

		if (showHint && label != null && label.length > 0)
		{
			labelTxt = new FlxText(4, (h - 22) * 0.5, w - 8, label.toUpperCase(), 18);
			labelTxt.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			labelTxt.alpha = (baseAlpha <= 0.005) ? 0.0 : Math.max(0.45, idleA);
			add(labelTxt);
		}
	}

	override public function containsPoint(px:Float, py:Float):Bool
	{
		return px >= zoneX - 8 && px < zoneX + zoneW + 8 && py >= zoneY - 8 && py < zoneY + zoneH + 8;
	}

	override public function setPressedVisual(pressed:Bool, maxAlpha:Float)
	{
		var baseAlpha:Float = maxAlpha;
		if (baseAlpha <= 0.005)
		{
			bgSpr.alpha = 0;
			glowSpr.alpha = 0;
			if (labelTxt != null) labelTxt.alpha = 0;
			return;
		}
		var idleA = Math.max(0.28, baseAlpha * 0.88);
		bgSpr.alpha = FlxMath.lerp(bgSpr.alpha, pressed ? 1.0 : idleA, 0.48);
		glowSpr.alpha = FlxMath.lerp(glowSpr.alpha, pressed ? 0.88 : 0.0, 0.52);
		if (labelTxt != null)
			labelTxt.alpha = pressed ? 1.0 : Math.max(0.45, idleA);
	}
}
