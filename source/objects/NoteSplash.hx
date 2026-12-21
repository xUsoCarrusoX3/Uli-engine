package objects;

import backend.animation.PsychAnimationController;
import shaders.RGBPalette;
import flixel.system.FlxAssets.FlxShader;

typedef RGB = {
	r:Null<Int>,
	g:Null<Int>,
	b:Null<Int>
}

typedef NoteSplashAnim = {
	name:String,
	noteData:Int,
	prefix:String,
	indices:Array<Int>,
	offsets:Array<Float>,
	fps:Array<Int>
}

typedef NoteSplashConfig = {
	animations:Map<String, NoteSplashAnim>,
	scale:Float,
	allowRGB:Bool,
	allowPixel:Bool,
	rgb:Array<Null<RGB>>,
	?isRgbMask:Bool
}

class NoteSplash extends FlxSprite
{
	public var rgbShader:PixelSplashShaderRef;
	public var texture:String;
	public var config(default, set):NoteSplashConfig;
	public var babyArrow:StrumNote;
	public var noteData:Int = 0;

	public var copyX:Bool = true;
	public var copyY:Bool = true;
	public var inEditor:Bool = false;

	var spawned:Bool = false;
	public var isPrecacheDummy:Bool = false;
	var _precacheTicks:Int = 0;
	var noteDataMap:Map<Int, String> = new Map();

	public static var defaultNoteSplash(default, never):String = "noteSplashes/noteSplashes";
	public static var configs:Map<String, NoteSplashConfig> = new Map();

	public function new(?x:Float = 0, ?y:Float = 0, ?splash:String)
	{
		super(x, y);

		animation = new PsychAnimationController(this);

		rgbShader = new PixelSplashShaderRef();
		shader = rgbShader.shader;
		animation.finishCallback = onSplashFinish;

		loadSplash(splash);
	}

	static var _legacySplashCache:Map<String, Null<{key:String, pngKey:String, pngPath:String, xmlPath:String}>> = new Map();
	static var _scratchGlobalRgb:RGBPalette = null;
	static var _scratchTempRgb:RGBPalette = null;

	public static function clearSplashCache()
	{
		_legacySplashCache.clear();
	}

	static function findLegacyModSplash(?targetName:String = null):Null<{key:String, pngKey:String, pngPath:String, xmlPath:String}>
	{
		#if MODS_ALLOWED
		var want:String = (targetName != null && targetName.trim().length > 0) ? targetName.trim() : 'noteSplashes';
		var cacheKey = '${Mods.currentModDirectory}|${Mods.onlineModCacheRoot}|${Mods.onlineStrictCacheOnly ? 1 : 0}|$want';
		if (_legacySplashCache.exists(cacheKey))
			return _legacySplashCache.get(cacheKey);
		var isDefaultName = (want.toLowerCase() == 'notesplashes');
		var searchRoots:Array<String> = [];
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
		{
			searchRoots.push(Mods.onlineModCacheRoot);
			if (Mods.onlineStrictCacheOnly)
			{
				for (root in searchRoots)
				{
					var r = probeLegacySplashDir(root + 'images/', want);
					if (r != null) { _legacySplashCache.set(cacheKey, r); return r; }
					if (isDefaultName && FileSystem.exists(root + 'images/noteSplashes/noteSplashes.png')) { _legacySplashCache.set(cacheKey, null); return null; }
				}
				_legacySplashCache.set(cacheKey, null);
				return null;
			}
		}
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			searchRoots.push(Paths.mods(Mods.currentModDirectory + '/'));
		for (m in Mods.getGlobalMods())
			searchRoots.push(Paths.mods(m + '/'));
		searchRoots.push(Paths.mods());

		for (root in searchRoots)
		{
			var r = probeLegacySplashDir(root + 'images/', want);
			if (r != null) { _legacySplashCache.set(cacheKey, r); return r; }
			if (isDefaultName && FileSystem.exists(root + 'images/noteSplashes/noteSplashes.png'))
			{
				_legacySplashCache.set(cacheKey, null);
				return null; // mod provides modern 1.0 splash path - use standard lookup
			}
		}
		_legacySplashCache.set(cacheKey, null);
		#end
		return null;
	}

	#if MODS_ALLOWED
	static function probeLegacySplashDir(imgDir:String, targetName:String = 'noteSplashes'):Null<{key:String, pngKey:String, pngPath:String, xmlPath:String}>
	{
		if (imgDir == null || !FileSystem.exists(imgDir) || !FileSystem.isDirectory(imgDir)) return null;
		var cleanTarget = targetName.replace('\\', '/').trim();
		var subDir = '';
		var baseName:String = cleanTarget;
		var slashIdx:Int = cleanTarget.lastIndexOf('/');
		if (slashIdx >= 0)
		{
			subDir = cleanTarget.substr(0, slashIdx + 1);
			baseName = cleanTarget.substr(slashIdx + 1).trim();
		}
		var dirPath:String = imgDir + subDir;
		if (!FileSystem.exists(dirPath) || !FileSystem.isDirectory(dirPath)) return null;

		var wantLower = baseName.toLowerCase();
		var xmlPath = dirPath + baseName + '.xml';
		if (!FileSystem.exists(xmlPath))
		{
			// Case-insensitive or whitespace-tolerant XML match
			xmlPath = null;
			try
			{
				for (entry in FileSystem.readDirectory(dirPath))
				{
					var low = entry.toLowerCase();
					if (low.endsWith('.xml') && low.substr(0, low.length - 4).trim() == wantLower)
					{
						xmlPath = dirPath + entry;
						break;
					}
				}
			}
			catch (_:Dynamic) {}
			if (xmlPath == null) return null;
		}
		var exactPng = dirPath + baseName + '.png';
		if (FileSystem.exists(exactPng))
			return {key: cleanTarget, pngKey: subDir + baseName, pngPath: exactPng, xmlPath: xmlPath};
		// handle minor trailing-space typos in mod PNG filenames
		try
		{
			for (entry in FileSystem.readDirectory(dirPath))
			{
				var low = entry.toLowerCase();
				if (low.endsWith('.png') && low.substr(0, low.length - 4).trim() == wantLower)
				{
					return {key: cleanTarget, pngKey: subDir + entry.substr(0, entry.length - 4), pngPath: dirPath + entry, xmlPath: xmlPath};
				}
			}
		}
		catch (_:Dynamic) {}
		return null;
	}
	#end

	public var maxAnims(default, set):Int = 0;
	var _isVSliceCustomSplash:Bool = false;
	var _vsliceSplashAlpha:Float = 0.85;
	var _maniaScaleRatio:Float = 1.0;
	var _maniaOffsetX:Float = 0.0;
	var _maniaOffsetY:Float = 0.0;
	var _requestedTexture:String = null;

	function onSplashFinish(_:String)
	{
		kill();
		spawned = false;
	}

	static function detectRgbMaskAtlas(frames:flixel.graphics.frames.FlxFramesCollection, ?cfg:NoteSplashConfig, ?animPrefix:String = 'note splash'):Bool
	{
		if (frames == null || frames.frames == null || frames.frames.length == 0)
			return false;
		var prefixes:Array<String> = [];
		if (cfg != null && cfg.animations != null)
		{
			for (d in 0...4)
			{
				for (a in cfg.animations)
				{
					if (a != null && a.noteData == d && a.prefix != null && a.prefix.length > 0)
					{
						prefixes.push(a.prefix);
						break;
					}
				}
			}
		}
		if (prefixes.length < 2)
		{
			prefixes = [];
			for (col in Note.colArray)
				prefixes.push('$animPrefix $col 1');
		}
		var matchedDirs = 0;
		var refX:Float = 0;
		var refY:Float = 0;
		for (pref in prefixes)
		{
			var foundFrame:flixel.graphics.frames.FlxFrame = null;
			for (fr in frames.frames)
			{
				if (fr != null && fr.name != null && fr.name.startsWith(pref))
				{
					foundFrame = fr;
					break;
				}
			}
			if (foundFrame != null && foundFrame.frame != null)
			{
				if (matchedDirs == 0)
				{
					refX = foundFrame.frame.x;
					refY = foundFrame.frame.y;
				}
				else if (Math.abs(foundFrame.frame.x - refX) > 1.0 || Math.abs(foundFrame.frame.y - refY) > 1.0)
				{
					return false;
				}
				matchedDirs++;
			}
		}
		return matchedDirs >= 2;
	}

	public function loadSplash(?splash:String)
	{
		_requestedTexture = splash;
		config = null;
		maxAnims = 0;
		_isVSliceCustomSplash = false;
		_vsliceSplashAlpha = 0.85;

		var isLegacyModSplash = false;
		var legacyMatch:{key:String, pngKey:String, pngPath:String, xmlPath:String} = null;
		if (backend.VSliceModCompat.isActive())
		{
			var vsStyle:Dynamic = backend.VSliceModCompat.getActiveNoteStyleAssets();
			var vsSplashPath:String = (vsStyle != null && vsStyle.splashAssetPath != null) ? Std.string(vsStyle.splashAssetPath) : null;
			var wantVsSplash:Bool = (vsSplashPath != null) && (splash == null || splash.trim().length == 0 || splash == vsSplashPath || splash == (defaultNoteSplash + getSplashSkinPostfix()) || splash == defaultNoteSplash);
			if (wantVsSplash)
			{
				var vsFrames = Paths.getSparrowAtlas(vsSplashPath);
				if (vsFrames != null)
				{
					texture = vsSplashPath;
					frames = vsFrames;
					_isVSliceCustomSplash = true;
					var aRaw:Float = (vsStyle.splashAlpha != null) ? Std.parseFloat(Std.string(vsStyle.splashAlpha)) : 0.85;
					_vsliceSplashAlpha = (!Math.isNaN(aRaw) && aRaw > 0) ? Math.min(1.0, Math.max(0.85, aRaw)) : 0.85;
					var vsCacheKey:String = #if MODS_ALLOWED '${Mods.currentModDirectory}:${Mods.onlineModCacheRoot}:vslice:' + #end vsSplashPath;
					if (configs.exists(vsCacheKey))
					{
						this.config = configs.get(vsCacheKey);
						for (anim in this.config.animations)
							if (anim.noteData % 4 == 0) maxAnims++;
						return;
					}
					var vsCfg:NoteSplashConfig = createConfig();
					vsCfg.allowRGB = false;
					vsCfg.allowPixel = (vsStyle.splashIsPixel == true);
					var vsScale:Float = (vsStyle.splashScale != null) ? Std.parseFloat(Std.string(vsStyle.splashScale)) : 1.0;
					if (Math.isNaN(vsScale) || vsScale <= 0) vsScale = 1.0;
					vsCfg.scale = vsScale;
					var spPrefixes:Array<Array<String>> = cast vsStyle.splashPrefixes;
					var spOff:Array<Float> = (vsStyle.splashOffsets != null) ? cast vsStyle.splashOffsets : [0.0, 0.0];
					var count = 0;
					for (dirArr in spPrefixes)
						if (dirArr != null && dirArr.length > count) count = dirArr.length;
					if (count <= 0) count = 1;
					maxAnims = count;
					for (animNum in 0...maxAnims)
					{
						for (i => col in Note.colArray)
						{
							var dirArr:Array<String> = (i < spPrefixes.length && spPrefixes[i] != null) ? spPrefixes[i] : [];
							var pref:String = (dirArr.length > 0) ? dirArr[animNum % dirArr.length] : ('note splash $col ${animNum + 1}');
							var data:Int = i + (animNum * Note.colArray.length);
							var name:String = animNum > 0 ? '$col' + (animNum + 1) : col;
							addAnimationToConfig(vsCfg, vsScale, name, pref, [22, 26], [spOff[0], spOff[1]], [], data);
						}
					}
					this.config = vsCfg;
					configs.set(vsCacheKey, this.config);
					return;
				}
			}
		}
		if (splash == null || splash.trim().length == 0)
		{
			if (PlayState.SONG != null && PlayState.SONG.splashSkin != null && PlayState.SONG.splashSkin.trim().length > 0)
			{
				splash = PlayState.SONG.splashSkin.trim();
			}
			else
			{
				legacyMatch = findLegacyModSplash();
				if (legacyMatch != null)
				{
					splash = legacyMatch.key;
					isLegacyModSplash = true;
				}
				else
				{
					splash = defaultNoteSplash + getSplashSkinPostfix();
				}
			}
		}

		// also resolve legacy root images/noteSplashes
		// when charts explicitly set "splashSkin": "noteSplashes" or a custom splash name
		if (legacyMatch == null && splash != null && splash.trim().length > 0)
		{
			var probe = findLegacyModSplash(splash);
			if (probe != null)
			{
				legacyMatch = probe;
				isLegacyModSplash = true;
			}
		}

		texture = splash;
		if (isLegacyModSplash && legacyMatch != null)
		{
			var imgGfx = Paths.image(legacyMatch.pngKey);
			#if sys
			if (!Paths.isGraphicValid(imgGfx) && legacyMatch.pngPath != null && FileSystem.exists(legacyMatch.pngPath))
			{
				var dKey = '__legacysplash::' + legacyMatch.pngPath;
				imgGfx = Paths.currentTrackedAssets.get(dKey);
				if (!Paths.isGraphicValid(imgGfx))
				{
					try
					{
						var bmp = openfl.display.BitmapData.fromFile(legacyMatch.pngPath);
						if (bmp != null)
							imgGfx = Paths.cacheBitmap(dKey, null, bmp, true, dKey);
					}
					catch (_:Dynamic) {}
				}
				if (Paths.isGraphicValid(imgGfx) && !Paths.localTrackedAssets.contains(dKey))
					Paths.localTrackedAssets.push(dKey);
			}
			#end
			if (Paths.isGraphicValid(imgGfx))
			{
				var cachedFrames = flixel.graphics.frames.FlxAtlasFrames.findFrame(imgGfx);
				if (cachedFrames != null)
					frames = cachedFrames;
				else
				{
					var xmlTxt = backend.CoolUtil.stripBom(Paths.readText(legacyMatch.xmlPath));
					frames = (xmlTxt != null) ? flixel.graphics.frames.FlxAtlasFrames.fromSparrow(imgGfx, xmlTxt) : null;
				}
			}
			else
				frames = null;
		}
		else
		{
			frames = Paths.getSparrowAtlas(texture);
		}
		if (frames == null)
		{
			isLegacyModSplash = false;
			texture = defaultNoteSplash + getSplashSkinPostfix();
			frames = Paths.getSparrowAtlas(texture);
			if (frames == null)
			{
				texture = defaultNoteSplash;
				frames = Paths.getSparrowAtlas(texture);
			}
		}

		var path = 'images/$texture';
		var cacheKey:String = #if MODS_ALLOWED '${Mods.currentModDirectory}:${Mods.onlineModCacheRoot}:' + #end path;
		if (configs.exists(cacheKey))
		{
			this.config = configs.get(cacheKey);
			for (anim in this.config.animations)
			{
				if (anim.noteData % 4 == 0)
					maxAnims++;
			}
			return;
		}
		var allowJsonConfig:Bool = Paths.fileExists('$path.json', TEXT);
		#if MODS_ALLOWED
		if (allowJsonConfig)
		{
			// (e.g. Psych 0.6/0.7 packs like indie cross), do not inherit base Psych 1.0's noteSplashes.json
			var pngInMod:Bool = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0 && FileSystem.exists(Mods.onlineModCacheRoot + '$path.png'))
				|| (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && FileSystem.exists(Paths.mods(Mods.currentModDirectory + '/$path.png')))
				|| FileSystem.exists(Paths.mods('$path.png'));
			if (pngInMod)
			{
				var jsonInMod:Bool = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0 && FileSystem.exists(Mods.onlineModCacheRoot + '$path.json'))
					|| (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && FileSystem.exists(Paths.mods(Mods.currentModDirectory + '/$path.json')))
					|| FileSystem.exists(Paths.mods('$path.json'));
				if (!jsonInMod)
				{
					allowJsonConfig = false;
					isLegacyModSplash = true;
				}
			}
		}
		#end
		if (allowJsonConfig)
		{
			var config:Dynamic = haxe.Json.parse(Paths.getTextFromFile('$path.json'));
			if (config != null)
			{
				var tempConfig:NoteSplashConfig = {
					animations: new Map(),
					scale: config.scale,
					allowRGB: config.allowRGB,
					allowPixel: config.allowPixel,
					rgb: config.rgb
				}

				var animCount = 0;
				var allPositive100Offsets = true;
				for (i in Reflect.fields(config.animations))
				{
					var anim:NoteSplashAnim = Reflect.field(config.animations, i);
					tempConfig.animations.set(i, anim);
					animCount++;
					if (anim.offsets == null || anim.offsets.length < 2 || anim.offsets[0] < 35 || anim.offsets[1] < 35)
						allPositive100Offsets = false;
					if (anim.noteData % 4 == 0)
						maxAnims++;
				}

				// 1.0.0 stored positive offsets relative to (babyArrow.x, babyArrow.y) instead of
				if (animCount >= 4 && allPositive100Offsets)
				{
					var isStandardSplashSize:Bool = (frames != null && frames.frames != null && frames.frames.length > 0
						&& frames.frames[0].sourceSize.x <= 320 && frames.frames[0].sourceSize.y <= 320);
					if (Paths.fileExists('$path.txt', TEXT) || isStandardSplashSize)
					{
						for (anim in tempConfig.animations)
						{
							if (anim != null && anim.offsets != null && anim.offsets.length >= 2)
								anim.offsets = [anim.offsets[0] - Note.swagWidth * 0.95 - 10, anim.offsets[1] - Note.swagWidth - 10];
						}
					}
				}

				tempConfig.isRgbMask = detectRgbMaskAtlas(frames, tempConfig);
				this.config = tempConfig;
				configs.set(cacheKey, this.config);
				return;
			}
		}

		// Splashes with no json
		var tempConfig:NoteSplashConfig = createConfig();
		if (isLegacyModSplash) tempConfig.allowRGB = false;
		var anim = 'note splash';
		var fps:Array<Null<Int>> = [22, 26];
		var offsets:Array<Array<Float>> = [[0, 0]];
		if (Paths.fileExists('$path.txt', TEXT)) // Backwards compatibility with 0.7 splash txts
		{
			var configFile:Array<String> = CoolUtil.listFromString(Paths.getTextFromFile('$path.txt'));
			if (configFile.length > 0)
			{
				anim = configFile[0];
				if (configFile.length > 1)
				{
					var framerates:Array<String> = configFile[1].split(' ');
					fps = [Std.parseInt(framerates[0]), Std.parseInt(framerates[1])];
					if (fps[0] == null) fps[0] = 22;
					if (fps[1] == null) fps[1] = 26;

					if (configFile.length > 2)
					{
						offsets = [];
						for (i in 2...configFile.length)
						{
							if (configFile[i].trim() != '')
							{
								var animOffs:Array<String> = configFile[i].split(' ');
								var x:Float = Std.parseFloat(animOffs[0]);
								var y:Float = Std.parseFloat(animOffs[1]);
								if (Math.isNaN(x)) x = 0;
								if (Math.isNaN(y)) y = 0;
								offsets.push([x, y]);
							}
						}
					}
				}
			}
		}

		var isMaskNoJson:Bool = detectRgbMaskAtlas(frames, null, anim);
		tempConfig.isRgbMask = isMaskNoJson;
		if (isLegacyModSplash && !tempConfig.allowRGB && isMaskNoJson)
		{
			// map purple 1, blue 1, green 1, red 1 to the EXACT SAME atlas frame rectangle because the RGB shader
			tempConfig.allowRGB = true;
		}

		var useShaggyLetters = false;
		var shaggyCols:Array<String> = ['A', 'B', 'C', 'D'];
		var failedToFind = false;
		while (true)
		{
			for (v in Note.colArray)
			{
				if (!checkForAnim('$anim $v ${maxAnims+1}'))
				{
					failedToFind = true;
					break;
				}
			}
			if (failedToFind) break;
			maxAnims++;
		}

		// fallback for shaggy / leather Extra-Keys splash XMLs (note splash A 1..D 2)
		if (maxAnims == 0)
		{
			failedToFind = false;
			while (true)
			{
				for (v in shaggyCols)
				{
					if (!checkForAnim('$anim $v ${maxAnims+1}'))
					{
						failedToFind = true;
						break;
					}
				}
				if (failedToFind) break;
				maxAnims++;
			}
			if (maxAnims > 0)
			{
				useShaggyLetters = true;
				tempConfig.allowRGB = false;
				tempConfig.isRgbMask = false;
			}
		}

		for (animNum in 0...maxAnims)
		{
			for (i => col in Note.colArray)
			{
				var data:Int = i % Note.colArray.length + (animNum * Note.colArray.length);
				var name:String = animNum > 0 ? '$col' + (animNum + 1) : col;
				var prefixCol:String = useShaggyLetters ? shaggyCols[i] : col;
				var offset:Array<Float> = offsets[FlxMath.wrap(data, 0, Std.int(offsets.length-1))];
				addAnimationToConfig(tempConfig, 1, name, '$anim $prefixCol ${animNum + 1}', fps, offset, [], data);
			}
		}

		this.config = tempConfig;
		configs.set(cacheKey, this.config);
	}

	public function spawnSplashNote(?x:Float = 0, ?y:Float = 0, ?noteData:Int = 0, ?note:Note, ?randomize:Bool = true)
	{
		isPrecacheDummy = false;
		_precacheTicks = 0;
		aliveTime = 0;

		if (!inEditor)
		{
			var loadedTexture:String = null;
			if (note != null && note.noteSplashData.texture != null && note.noteSplashData.texture.trim().length > 0) loadedTexture = note.noteSplashData.texture.trim();
			else if (PlayState.SONG != null && PlayState.SONG.splashSkin != null && PlayState.SONG.splashSkin.trim().length > 0) loadedTexture = PlayState.SONG.splashSkin.trim();
			else
			{
				var vsSplash:String = null;
				if (backend.VSliceModCompat.isActive())
				{
					var vsSt:Dynamic = backend.VSliceModCompat.getActiveNoteStyleAssets();
					if (vsSt != null && vsSt.splashAssetPath != null)
						vsSplash = Std.string(vsSt.splashAssetPath);
				}
				if (vsSplash != null)
					loadedTexture = vsSplash;
				else
				{
					var legacySplash = findLegacyModSplash();
					loadedTexture = (legacySplash != null) ? legacySplash.key : (defaultNoteSplash + getSplashSkinPostfix());
				}
			}

			if (_requestedTexture != loadedTexture && texture != loadedTexture) loadSplash(loadedTexture);
		}

		setPosition(x, y);

		var curMania:Int = (note != null) ? note.mania : ((babyArrow != null) ? babyArrow.mania : backend.ManiaUtil.getMania());
		var rawLane:Int = (note != null) ? note.noteData : noteData;
		var stepScale:Float = (babyArrow != null)
			? (PlayState.isPixelStage ? (babyArrow.trackedScale * 0.7) : babyArrow.trackedScale)
			: backend.ManiaUtil.getStrumScale(curMania, false);
		_maniaScaleRatio = (!inEditor && curMania != backend.ManiaUtil.DEFAULT_MANIA && stepScale > 0)
			? (stepScale / 0.7)
			: 1.0;

		if (babyArrow != null)
		{
			if (_maniaScaleRatio != 1.0 && !_isVSliceCustomSplash)
				setPosition(
					babyArrow.x + (babyArrow.width - Note.swagWidth) * 0.5 - Note.swagWidth * 0.95,
					babyArrow.y + (babyArrow.height - Note.swagWidth) * 0.5 - Note.swagWidth
				);
			else
				setPosition(babyArrow.x - Note.swagWidth * 0.95, babyArrow.y - Note.swagWidth); // To prevent it from being misplaced for one game tick
		}

		var dir:Int = backend.ManiaUtil.getLaneAnimSet(curMania, rawLane).dir;
		if (randomize && maxAnims > 1)
			noteData = dir % Note.colArray.length + (FlxG.random.int(0, maxAnims - 1) * Note.colArray.length);
		else
			noteData = dir;

		this.noteData = noteData;
		var anim:String = playDefaultAnim();

		var tempShader:RGBPalette = null;
		var isMaskSplash:Bool = (config != null && config.isRgbMask == true);
		if (config.allowRGB && !ClientPrefs.isSplashRGBDisabled(inEditor))
		{
			var useDefaultRgbOnly = !inEditor && ClientPrefs.isNoteRGBDisabled(PlayState.isPixelStage);
			var useFourColorDir:Bool = useDefaultRgbOnly || (!inEditor && note != null && (note.rgbShader == null || !note.rgbShader.enabled));
			var safeDir:Int = (dir >= 0 && dir < 4) ? dir : 0;
			var globalShader:RGBPalette;
			if (useFourColorDir)
			{
				if (_scratchGlobalRgb == null) _scratchGlobalRgb = new RGBPalette();
				globalShader = _scratchGlobalRgb;
				var defList:Array<Array<FlxColor>> = PlayState.isPixelStage ? backend.ManiaUtil.DEFAULT_PIXEL_RGB : backend.ManiaUtil.DEFAULT_RGB;
				var defArr:Array<FlxColor> = (safeDir < defList.length) ? defList[safeDir] : defList[0];
				globalShader.r = defArr[0];
				globalShader.g = defArr[1];
				globalShader.b = defArr[2];
			}
			else
			{
				globalShader = Note.initializeGlobalRGBShader(rawLane, curMania);
			}
			// charts with custom pre-colored arrowSkins often set disableNoteRGB: true while leaving splashSkin
			var songDisableNoteRgb:Bool = (PlayState.SONG != null && PlayState.SONG.disableNoteRGB == true);
			var songAllowsSplashRGB = (!songDisableNoteRgb || isMaskSplash);
			var noteAllowsSplashRGB:Bool = (note == null || note.noteSplashData.useRGBShader || (isMaskSplash && songDisableNoteRgb));
			if (inEditor || (noteAllowsSplashRGB && songAllowsSplashRGB))
			{
				if (_scratchTempRgb == null) _scratchTempRgb = new RGBPalette();
				tempShader = _scratchTempRgb;
				tempShader.r = 0xFFFF0000;
				tempShader.g = 0xFF00FF00;
				tempShader.b = 0xFF0000FF;
				tempShader.mult = 1.0;
				// If Note RGB is enabled:
				if ((note == null || !note.noteSplashData.useGlobalShader) || inEditor)
				{
					var colors = config.rgb;
					if (colors != null)
					{
						var arr:Array<FlxColor> = useFourColorDir
							? (PlayState.isPixelStage
								? backend.ManiaUtil.DEFAULT_PIXEL_RGB[safeDir]
								: backend.ManiaUtil.DEFAULT_RGB[safeDir])
							: backend.ManiaUtil.getNoteRGB(curMania, rawLane, PlayState.isPixelStage);
						for (i in 0...colors.length)
						{
							if (i > 2) break;

							var rgb = colors[i];
							if (rgb == null)
							{
								if (i == 0) tempShader.r = arr[0];
								else if (i == 1) tempShader.g = arr[1];
								else if (i == 2) tempShader.b = arr[2];
								continue;
							}

							var r:Null<Int> = rgb.r; 
							var g:Null<Int> = rgb.g;
							var b:Null<Int> = rgb.b;

							if (r == null || Math.isNaN(r) || r < 0) r = arr[0];
							if (g == null || Math.isNaN(g) || g < 0) g = arr[1];
							if (b == null || Math.isNaN(b) || b < 0) b = arr[2];

							var color:FlxColor = FlxColor.fromRGB(r, g, b);
							if (i == 0) tempShader.r = color;
							else if (i == 1) tempShader.g = color;
							else if (i == 2) tempShader.b = color;
						}
					}
					else tempShader.copyValues(globalShader);

					if (note != null)
					{
						if (note.noteSplashData.r != -1) tempShader.r = note.noteSplashData.r;
						if (note.noteSplashData.g != -1) tempShader.g = note.noteSplashData.g;
						if (note.noteSplashData.b != -1) tempShader.b = note.noteSplashData.b;
					}
				}
				else tempShader.copyValues(globalShader);
			}
		}
		rgbShader.copyValues(tempShader);
		if (!config.allowPixel) rgbShader.pixelAmount = 1;
		else if (PlayState.isPixelStage) rgbShader.pixelAmount = Math.max(1, 6 * _maniaScaleRatio);

		var baseScale:Float = (config != null && config.scale > 0) ? config.scale : 1.0;
		var finalScale:Float = baseScale * _maniaScaleRatio;
		scale.set(finalScale, finalScale);

		var conf:NoteSplashAnim = config.animations.get(anim);
		if (_isVSliceCustomSplash && babyArrow != null)
		{
			updateHitbox();
			setPosition(
				babyArrow.x + (babyArrow.width - width) * 0.5,
				babyArrow.y + (babyArrow.height - height) * 0.5
			);
		}
		else
		{
			// Keep the exact 4K origin & offset convention across all keycounts (1K-9K):
			width = frameWidth;
			height = frameHeight;
			centerOrigin();
			offset.set(10, 10);
			if (conf != null && conf.offsets != null)
			{
				offset.x += conf.offsets[0];
				offset.y += conf.offsets[1];
			}
			if (_maniaScaleRatio != 1.0 && babyArrow != null)
			{
				setPosition(
					babyArrow.x + (babyArrow.width - Note.swagWidth) * 0.5 - Note.swagWidth * 0.95,
					babyArrow.y + (babyArrow.height - Note.swagWidth) * 0.5 - Note.swagWidth
				);
			}
		}

		if (animation.finishCallback != onSplashFinish)
			animation.finishCallback = onSplashFinish;

		alpha = ClientPrefs.data.splashAlpha;
		if (note != null) alpha = note.noteSplashData.a;
		if (_isVSliceCustomSplash && ClientPrefs.data.splashAlpha > 0)
			alpha = Math.min(1.0, Math.max(alpha, _vsliceSplashAlpha));

		antialiasing = ClientPrefs.data.antialiasing;
		if (note != null) antialiasing = note.noteSplashData.antialiasing;
		if ((PlayState.isPixelStage || _isVSliceCustomSplash) && config.allowPixel) antialiasing = false;

		var minFps = 22;
		var maxFps = 26;
		if (conf != null)
		{
			minFps = conf.fps[0];
			if (minFps < 0) minFps = 0;

			maxFps = conf.fps[1];
			if (maxFps < 0) maxFps = 0;
		}

		if (animation.curAnim != null)
			animation.curAnim.frameRate = FlxG.random.int(minFps, maxFps);

		spawned = true;
	}
	
	public function playDefaultAnim()
	{
		var anim:String = noteDataMap.get(noteData);
		if (anim != null && animation.exists(anim))
			animation.play(anim, true);

		return anim;
	}

	function checkForAnim(anim:String)
	{
		var animFrames = [];
		@:privateAccess
		animation.findByPrefix(animFrames, anim); // adds valid frames to animFrames

		return animFrames.length > 0;
	}

	var aliveTime:Float = 0;
	static var buggedKillTime:Float = 0.5; //automatically kills note splashes if they break to prevent it from flooding your HUD
	override function update(elapsed:Float)
	{
		if (isPrecacheDummy && !spawned)
		{
			alpha = 0.000001;
			_precacheTicks++;
			if (_precacheTicks >= 2)
			{
				isPrecacheDummy = false;
				kill();
			}
		}

		if (spawned)
		{
			aliveTime += elapsed;
			if ((animation.curAnim != null && animation.curAnim.finished) || (animation.curAnim == null && aliveTime >= buggedKillTime))
			{
				kill();
				spawned = false;
			}
		}

		if (babyArrow != null)
		{
			if (_isVSliceCustomSplash)
			{
				if (copyX) x = babyArrow.x + (babyArrow.width - width) * 0.5;
				if (copyY) y = babyArrow.y + (babyArrow.height - height) * 0.5;
			}
			else if (_maniaScaleRatio != 1.0)
			{
				if (copyX) x = babyArrow.x + (babyArrow.width - Note.swagWidth) * 0.5 - Note.swagWidth * 0.95;
				if (copyY) y = babyArrow.y + (babyArrow.height - Note.swagWidth) * 0.5 - Note.swagWidth;
			}
			else
			{
				if (copyX)
					x = babyArrow.x - Note.swagWidth * 0.95;

				if (copyY)
					y = babyArrow.y - Note.swagWidth;
			}
		}
		super.update(elapsed);
	}

	override public function draw()
	{
		if (isPrecacheDummy && !spawned)
			alpha = 0.000001;
		super.draw();
	}

	public static function getSplashSkinPostfix()
	{
		var skin = '';
		if (ClientPrefs.data.splashSkin != ClientPrefs.defaultData.splashSkin)
			skin = '-' + ClientPrefs.data.splashSkin.trim().toLowerCase().replace(' ', '-');
		return skin;
	}

	public static function createConfig():NoteSplashConfig
	{
		return {
			animations: new Map(),
			scale: 1,
			allowRGB: true,
			allowPixel: true,
			rgb: null
		}
	}

	public static function addAnimationToConfig(config:NoteSplashConfig, scale:Float, name:String, prefix:String, fps:Array<Int>, offsets:Array<Float>, indices:Array<Int>, noteData:Int):NoteSplashConfig
	{
		if (config == null) config = createConfig();

		config.animations.set(name, {name: name, noteData: noteData, prefix: prefix, indices: indices, offsets: offsets, fps: fps});
		config.scale = scale;
		return config;
	}

	function set_config(value:NoteSplashConfig):NoteSplashConfig 
	{
		if (value == null) value = createConfig();

		@:privateAccess
		animation.clearAnimations();
		noteDataMap.clear();

		for (i in value.animations)
		{
			var key:String = i.name;
			if (i.prefix.length > 0 && key != null && key.length > 0)
			{
				if (i.indices != null && i.indices.length > 0)
					animation.addByIndices(key, i.prefix, i.indices, "", i.fps[1], false);
				else
					animation.addByPrefix(key, i.prefix, i.fps[1], false);

				noteDataMap.set(i.noteData, key);
			}
		}

		scale.set(value.scale, value.scale);
		return config = value;
	}

	function set_maxAnims(value:Int)
	{
		if (value > 0)
			noteData = Std.int(FlxMath.wrap(noteData, 0, (value * Note.colArray.length) - 1));
		else
			noteData = 0;

		return maxAnims = value;
	}
}

class PixelSplashShaderRef 
{
	public var shader:PixelSplashShader = new PixelSplashShader();
	public var enabled(default, set):Bool = true;
	public var pixelAmount(default, set):Float = 1;

	public function copyValues(tempShader:RGBPalette)
	{
		if (tempShader != null)
		{
			for (i in 0...3)
			{
				shader.r.value[i] = tempShader.shader.r.value[i];
				shader.g.value[i] = tempShader.shader.g.value[i];
				shader.b.value[i] = tempShader.shader.b.value[i];
			}
			shader.mult.value[0] = tempShader.shader.mult.value[0];
		}
		else enabled = false;
	}

	public function set_enabled(value:Bool)
	{
		if (shader.mult.value != null && shader.mult.value.length > 0)
		{
			if (enabled == value) return value;
			shader.mult.value[0] = value ? 1 : 0;
		}
		else
			shader.mult.value = [value ? 1 : 0];
		return enabled = value;
	}

	public function set_pixelAmount(value:Float)
	{
		if (shader.uBlocksize.value != null && shader.uBlocksize.value.length >= 2)
		{
			if (pixelAmount == value) return value;
			shader.uBlocksize.value[0] = value;
			shader.uBlocksize.value[1] = value;
		}
		else
			shader.uBlocksize.value = [value, value];
		return pixelAmount = value;
	}

	public function reset()
	{
		shader.r.value = [0, 0, 0];
		shader.g.value = [0, 0, 0];
		shader.b.value = [0, 0, 0];
	}

	public function new()
	{
		reset();
		enabled = true;

		if (!PlayState.isPixelStage) pixelAmount = 1;
		else pixelAmount = PlayState.daPixelZoom;
		//trace('Created shader ' + Conductor.songPosition);
	}
}

class PixelSplashShader extends FlxShader
{
	@:glFragmentHeader('
		#pragma header

		uniform vec3 r;
		uniform vec3 g;
		uniform vec3 b;
		uniform float mult;
		uniform vec2 uBlocksize;

		vec4 flixel_texture2DCustom(sampler2D bitmap, vec2 coord) {
			vec2 blocks = openfl_TextureSize / uBlocksize;
			vec4 color = flixel_texture2D(bitmap, floor(coord * blocks) / blocks);
			if (!hasTransform) {
				return color;
			}

			if (color.a == 0.0 || mult == 0.0) {
				return color * openfl_Alphav;
			}

			vec4 newColor = color;
			newColor.rgb = min(color.r * r + color.g * g + color.b * b, vec3(1.0));
			newColor.a = color.a;

			color = mix(color, newColor, mult);

			if (color.a > 0.0) {
				return vec4(color.rgb, color.a);
			}
			return vec4(0.0, 0.0, 0.0, 0.0);
		}')

	@:glFragmentSource('
		#pragma header

		void main() {
			gl_FragColor = flixel_texture2DCustom(bitmap, openfl_TextureCoordv);
		}')

	public function new()
	{
		super();
	}
}