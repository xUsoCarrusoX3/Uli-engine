package states;

import backend.WeekData;
import backend.Mods;
import lime.graphics.Image;
import openfl.display.BitmapData;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
#if sys
import sys.thread.Mutex;
import sys.thread.Thread;
#end

typedef FreeplayCategoryData = {
	var name:String;
	var imagePath:String;
	var xmlPath:String;
	var isAll:Bool;
	var isModFilter:Bool;
	var filterValue:String;
	@:optional var isFavorites:Bool;
	@:optional var showBlackBox:Null<Bool>;
}

class FreeplayCategoryState extends MusicBeatState
{
	public static var lastSelected:Int = 0;

	static var _cachedCategories:Array<FreeplayCategoryData> = null;
	static var _cachedCategoriesSig:String = '';

	public static function invalidateCache()
	{
		_cachedCategories = null;
		_cachedCategoriesSig = '';
		WeekData.invalidateCache();
		Paths.clearModPathCaches();
	}

	public static function getCategories():Array<FreeplayCategoryData>
	{
		#if sys
		var enabledList:Array<String> = #if MODS_ALLOWED Mods.parseList().enabled #else [] #end;
		var favCntSig:Int = (ClientPrefs.data != null && ClientPrefs.data.favoriteSongs != null) ? ClientPrefs.data.favoriteSongs.length : 0;
		var sig = enabledList.join('|')
			+ '::vs=' + (backend.VSliceModCompat.isActive() ? '1' : '0')
			+ '::cne=' + (backend.CNECompact.isActive() ? '1' : '0')
			+ '::baseOff=' + (ClientPrefs.data.disableBaseGameSongs ? '1' : '0')
			+ '::fav=' + favCntSig
			+ '::lang=' + ClientPrefs.data.language;
		if (_cachedCategories != null && _cachedCategoriesSig == sig)
			return _cachedCategories;
		#end

		var folderCats:Array<FreeplayCategoryData> = [];
		var seen:Map<String, Int> = new Map<String, Int>();

		#if sys
		var hideBase = (ClientPrefs.data.disableBaseGameSongs == true);
		var directories:Array<String> = hideBase ? [] : [Paths.getSharedPath()];
		#if MODS_ALLOWED
		directories.insert(0, Paths.mods());
		for (mod in Mods.parseList().enabled)
			directories.push(Paths.mods(mod + '/'));
		#end

		for (dir in directories)
		{
			var weeksDir = dir + 'weeks/';
			if (!FileSystem.exists(weeksDir) || !FileSystem.isDirectory(weeksDir))
				continue;

			for (entry in FileSystem.readDirectory(weeksDir))
			{
				var folderPath = haxe.io.Path.join([weeksDir, entry]);
				if (!WeekData.isExplicitCategorySubfolder(folderPath, entry))
					continue;

				var categoryPng = haxe.io.Path.join([folderPath, 'category.png']);
				var entryPng = haxe.io.Path.join([folderPath, entry + '.png']);
				var pngPath:String = FileSystem.exists(categoryPng) ? categoryPng : (FileSystem.exists(entryPng) ? entryPng : null);
				var xmlPath:String = resolveXmlPath(pngPath);
				var hasWeeks = false;

				for (subFile in FileSystem.readDirectory(folderPath))
				{
					var subPath = haxe.io.Path.join([folderPath, subFile]);
					if (!FileSystem.isDirectory(subPath) && subFile.endsWith('.json'))
					{
						hasWeeks = true;
						break;
					}
				}

				if (!hasWeeks)
					continue;

				if (!seen.exists(entry))
				{
					seen.set(entry, folderCats.length);
					folderCats.push({
						name: entry,
						imagePath: pngPath,
						xmlPath: xmlPath,
						isAll: false,
						isModFilter: false,
						filterValue: entry
					});
				}
				else if (pngPath != null && folderCats[seen.get(entry)].imagePath == null)
				{
					folderCats[seen.get(entry)].imagePath = pngPath;
					folderCats[seen.get(entry)].xmlPath = xmlPath;
				}
			}
		}

		if (folderCats.length >= 1)
		{
			if (favCntSig > 0)
			{
				folderCats.unshift({
					name: Language.getPhrase('freeplay_favorites', 'FAVORITES'),
					imagePath: null,
					xmlPath: null,
					isAll: false,
					isModFilter: false,
					filterValue: null,
					isFavorites: true
				});
			}
			folderCats.unshift({
				name: Language.getPhrase('freeplay_all_songs', 'ALL SONGS'),
				imagePath: null,
				xmlPath: null,
				isAll: true,
				isModFilter: false,
				filterValue: null
			});
			_cachedCategories = folderCats;
			_cachedCategoriesSig = sig;
			return folderCats;
		}

		// otherwise, group by base game + global mods/weeks/ + enabled Mods that have Freeplay weeks
		#if MODS_ALLOWED
		var modCats:Array<FreeplayCategoryData> = [];
		var baseHasWeeks = !hideBase && hasFreeplayWeeksInDir(Paths.getSharedPath() + 'weeks/');
		if (baseHasWeeks)
		{
			modCats.push({
				name: Language.getPhrase('freeplay_base_game', 'BASE GAME'),
				imagePath: null,
				xmlPath: null,
				isAll: false,
				isModFilter: true,
				filterValue: ''
			});
		}

		if (hasFreeplayWeeksInDir(Paths.mods('weeks/')))
		{
			modCats.push({
				name: Language.getPhrase('freeplay_mods_root', 'WEEKS'),
				imagePath: null,
				xmlPath: null,
				isAll: false,
				isModFilter: true,
				filterValue: FreeplayState.MODS_ROOT_FILTER
			});
		}

		for (mod in Mods.parseList().enabled)
		{
			var modDir:String = Paths.mods(mod + '/');
			if (hasFreeplayWeeksInDir(modDir + 'weeks/'))
			{
				var coverPath:String = resolveModCategoryCover(modDir, modDir + 'pack.png');
				var meta = readPackCategoryMeta(modDir, mod);

				modCats.push({
					name: meta.name,
					imagePath: coverPath,
					xmlPath: resolveXmlPath(coverPath),
					isAll: false,
					isModFilter: true,
					filterValue: mod,
					showBlackBox: meta.blackBox
				});
			}
			else if (backend.VSliceModCompat.isActive() && backend.VSliceModCompat.hasVSliceLevels(mod))
			{
				var vsCover:String = resolveModCategoryCover(modDir, backend.VSliceModCompat.getVSliceModIconPath(mod));
				var meta = readPackCategoryMeta(modDir, backend.VSliceModCompat.getVSliceModTitle(mod));
				modCats.push({
					name: meta.name,
					imagePath: vsCover,
					xmlPath: resolveXmlPath(vsCover),
					isAll: false,
					isModFilter: true,
					filterValue: mod,
					showBlackBox: meta.blackBox
				});
			}
			else if (backend.CNECompact.isActive() && backend.CNECompact.isCodenameModFolder(mod))
			{
				var pack = backend.CNECompact.getCodenamePack(mod);
				var fallbackTitle:String = (pack != null && pack.name != null && Std.string(pack.name).trim().length > 0)
					? Std.string(pack.name).trim() : mod;
				var meta = readPackCategoryMeta(modDir, fallbackTitle);
				var cneCover:String = resolveModCategoryCover(modDir, backend.CNECompact.getCodenameModIconPath(mod));
				modCats.push({
					name: meta.name,
					imagePath: cneCover,
					xmlPath: resolveXmlPath(cneCover),
					isAll: false,
					isModFilter: true,
					filterValue: mod,
					showBlackBox: meta.blackBox
				});
			}
		}

		if (modCats.length >= 2)
		{
			if (favCntSig > 0)
			{
				modCats.unshift({
					name: Language.getPhrase('freeplay_favorites', 'FAVORITES'),
					imagePath: null,
					xmlPath: null,
					isAll: false,
					isModFilter: false,
					filterValue: null,
					isFavorites: true
				});
			}
			modCats.unshift({
				name: Language.getPhrase('freeplay_all_songs', 'ALL SONGS'),
				imagePath: null,
				xmlPath: null,
				isAll: true,
				isModFilter: false,
				filterValue: null
			});
			_cachedCategories = modCats;
			_cachedCategoriesSig = sig;
			return modCats;
		}
		#end
		_cachedCategories = [];
		_cachedCategoriesSig = sig;
		#end

		return [];
	}

	#if sys
	static function readPackCategoryMeta(modDir:String, fallbackName:String):{name:String, blackBox:Bool}
	{
		var outName:String = fallbackName;
		var outBlackBox = true;
		var packJson = modDir + 'pack.json';
		if (FileSystem.exists(packJson))
		{
			try
			{
				var parsed:Dynamic = tjson.TJSON.parse(sys.io.File.getContent(packJson));
				if (parsed != null)
				{
					if (parsed.name != null && Std.string(parsed.name).trim().length > 0)
						outName = Std.string(parsed.name).trim();
					if (parsed.blackBox != null)
						outBlackBox = (parsed.blackBox != false);
				}
			}
			catch (_:Dynamic) {}
		}
		return {name: outName, blackBox: outBlackBox};
	}

	static function resolveModCategoryCover(modDir:String, ?fallbackPath:String):String
	{
		var categoryPng = modDir + 'category.png';
		if (FileSystem.exists(categoryPng) && !FileSystem.isDirectory(categoryPng))
			return categoryPng;
		if (fallbackPath != null && FileSystem.exists(fallbackPath) && !FileSystem.isDirectory(fallbackPath))
			return fallbackPath;
		return null;
	}

	static function resolveXmlPath(imagePath:String):String
	{
		if (imagePath == null || !imagePath.toLowerCase().endsWith('.png'))
			return null;
		var xmlPath = imagePath.substr(0, imagePath.length - 4) + '.xml';
		return (FileSystem.exists(xmlPath) && !FileSystem.isDirectory(xmlPath)) ? xmlPath : null;
	}

	static function hasFreeplayWeeksInDir(weeksDir:String):Bool
	{
		if (!FileSystem.exists(weeksDir) || !FileSystem.isDirectory(weeksDir))
			return false;
		for (file in FileSystem.readDirectory(weeksDir))
		{
			var path = haxe.io.Path.join([weeksDir, file]);
			if (!FileSystem.isDirectory(path) && file.endsWith('.json'))
			{
				try
				{
					var raw = sys.io.File.getContent(path);
					if (raw != null && raw.trim().startsWith('{') && raw.indexOf('songs') >= 0)
						return true;
				}
				catch (_:Dynamic) {}
			}
		}
		return false;
	}
	#end

	var categories:Array<FreeplayCategoryData> = [];
	var curSelected:Int = 0;
	var lerpSelected:Float = 0;
	var floatTimer:Float = 0;
	var holdTime:Float = 0;
	var transitioning:Bool = false;

	var cardBgs:Array<FlxSprite> = [];
	var cardImages:Array<FlxSprite> = [];
	var cardLabels:Array<FlxText> = [];
	var titleText:FlxText;
	var hintText:FlxText;
	var jumpStartBtnBg:FlxSprite;
	var jumpStartBtnTxt:FlxText;
	var _jumpBtnBaseX:Float = 0;
	var _jumpBtnBaseY:Float = 0;
	var _jumpBtnW:Int = 176;
	var _jumpBtnH:Int = 42;
	var _jumpBtnMode:Int = -1;
	var _jumpBtnSlideX:Float = 0;
	var _jumpBtnPressHeld:Bool = false;
	var _stateAlive:Bool = true;
	#if sys
	var _iconQueueMutex:Mutex = new Mutex();
	var _readyIcons:Array<{index:Int, path:String, image:Image, xmlData:String}> = [];
	#end

	#if mobile
	var swipeActive:Bool = false;
	var swipeMoved:Bool = false;
	var swipeStartX:Float = 0;
	var swipeLastX:Float = 0;
	var swipeAccumX:Float = 0;
	#end

	static function buildFavoritesCategoryArt(favCount:Int):BitmapData
	{
		var w:Int = CARD_WIDTH - 24;
		var h:Int = CARD_HEIGHT - 24;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var cx = w * 0.5;
		var cy = h * 0.5;

		g.beginFill(0xF43F5E, 0.18);
		g.drawCircle(cx, cy, 88);
		g.endFill();
		g.beginFill(0xFB7185, 0.14);
		g.drawCircle(cx, cy, 62);
		g.endFill();

		// sparkle stars flanking the chunky V-Slice-style heart
		inline function drawSparkle(sx:Float, sy:Float, r:Float, col:Int, alpha:Float)
		{
			g.beginFill(col, alpha);
			g.moveTo(sx, sy - r);
			g.lineTo(sx + r * 0.28, sy - r * 0.28);
			g.lineTo(sx + r, sy);
			g.lineTo(sx + r * 0.28, sy + r * 0.28);
			g.lineTo(sx, sy + r);
			g.lineTo(sx - r * 0.28, sy + r * 0.28);
			g.lineTo(sx - r, sy);
			g.lineTo(sx - r * 0.28, sy - r * 0.28);
			g.lineTo(sx, sy - r);
			g.endFill();
		}
		drawSparkle(cx - 88, cy - 36, 15, 0xFDE047, 0.95);
		drawSparkle(cx + 90, cy - 24, 13, 0xFFE4E6, 0.92);
		drawSparkle(cx + 72, cy + 42, 10, 0xFDE047, 0.85);
		drawSparkle(cx - 72, cy + 38, 9, 0xFDA4AF, 0.85);
		bmp.draw(sh, null, null, null, null, true);

		// chunky FNF/V-Slice heart emblem dead-center
		var heartBmp = FreeplayState.makeHeartBitmap(128, true, true);
		var hm = new openfl.geom.Matrix();
		hm.translate(Math.round(cx - heartBmp.width * 0.5), Math.round(cy - heartBmp.height * 0.5));
		bmp.draw(heartBmp, hm, null, null, null, true);
		heartBmp.dispose();

		// song count pill top-right inside card
		if (favCount > 0)
		{
			var badgeTxt = (favCount == 1) ? '1 SONG' : '$favCount SONGS';
			var tf = new openfl.text.TextField();
			tf.defaultTextFormat = new openfl.text.TextFormat(Paths.font('vcr.ttf'), 14, 0xFFF1F2, true);
			tf.embedFonts = true;
			tf.autoSize = openfl.text.TextFieldAutoSize.LEFT;
			tf.text = badgeTxt;
			var bw = Std.int(Math.max(82, tf.textWidth + 24));
			var bh = 28;
			var bx:Int = w - bw - 8;
			var by = 8;
			var bsh = new openfl.display.Shape();
			bsh.graphics.beginFill(0xF43F5E, 0.36);
			bsh.graphics.lineStyle(1.5, 0xFB7185, 0.85);
			bsh.graphics.drawRoundRect(bx, by, bw, bh, 12, 12);
			bsh.graphics.endFill();
			bmp.draw(bsh, null, null, null, null, true);
			var tm = new openfl.geom.Matrix();
			tm.translate(Math.round(bx + (bw - tf.textWidth) * 0.5 - 2), Math.round(by + (bh - tf.textHeight) * 0.5 - 2));
			bmp.draw(tf, tm, null, null, null, true);
		}
		return bmp;
	}

	static inline function isBaseGameBannerCategory(cat:FreeplayCategoryData):Bool
	{
		if (cat == null) return false;
		if (cat.isModFilter && cat.filterValue == '') return true;
		var nm:String = cat.name != null ? cat.name.trim().toUpperCase() : '';
		var fv:String = cat.filterValue != null ? cat.filterValue.trim().toUpperCase() : '';
		return (nm == 'BASE GAME' || fv == 'BASE GAME');
	}

	static final CARD_WIDTH:Int = 440;
	static final CARD_HEIGHT:Int = 260;
	static final CARD_SPACING:Float = 510;

	override function create()
	{
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();

		persistentUpdate = true;
		PlayState.isStoryMode = false;

		if (FreeplayState.onlineSelectMode)
		{
			if (online.OnlineManager.room == null)
			{
				#if sys online.OnlineModSync.addTechLog('ROOM', 'FreeplayCategoryState.create saw room == null -> OnlineMenuState', true); #end
				FreeplayState.onlineSelectMode = false;
				MusicBeatState.switchState(new online.states.OnlineMenuState('Not in a room.'));
				return;
			}
			var onLeftFn = function(reason:String)
			{
				if (!exists || !alive || transitioning) return;
				#if sys online.OnlineModSync.addTechLog('ROOM', 'FreeplayCategoryState onLeftRoom: $reason', true); #end
				FreeplayState.onlineSelectMode = false;
				MusicBeatState.switchState(new online.states.OnlineMenuState(reason));
			};
			var onEnterFn = function(data:Dynamic)
			{
				if (!exists || !alive) return;
				FreeplayState.onlineSelectMode = false;
				online.OnlineManager.launchPlayStateFromMatch(data);
			};
			_boundOnLeftRoom = onLeftFn;
			_boundOnEnterPlay = onEnterFn;
			online.OnlineManager.onLeftRoom = onLeftFn;
			online.OnlineManager.onEnterPlayState = onEnterFn;
		}

		categories = getCategories();
		if (categories.length < 2)
		{
			FreeplayState.currentCategory = null;
			FreeplayState.currentModFilter = null;
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new FreeplayState());
			return;
		}

		var bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFF3A4B7C;
		bg.antialiasing = ClientPrefs.data.antialiasing;
		backend.WidescreenUtil.fitCoverBackground(bg);
		add(bg);

		var headerLabel:String = FreeplayState.onlineSelectMode
			? 'ONLINE — SELECT CATEGORY'
			: (FreeplayState.modchartSelectMode
				? 'MODCHART EDITOR — SELECT CATEGORY'
				: Language.getPhrase('freeplay_select_category', 'SELECT CATEGORY'));
		titleText = new FlxText(0, 42, FlxG.width, headerLabel, 42);
		titleText.setFormat(Paths.font("vcr.ttf"), 42, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		titleText.borderSize = 3;
		add(titleText);

		curSelected = Std.int(FlxMath.bound(lastSelected, 0, categories.length - 1));
		lerpSelected = curSelected;

		var asyncIconJobs:Array<{index:Int, path:String, xmlPath:String}> = [];
		for (i => cat in categories)
		{
			var cardBg = new FlxSprite(0, 0).makeGraphic(CARD_WIDTH, CARD_HEIGHT, cat.isAll ? 0xFF1F2D4A : 0xFF141824);
			cardBg.alpha = 0.88;
			var useBaseBanner:Bool = (cat.imagePath == null && isBaseGameBannerCategory(cat));
			var hideBlackBox = (cat.isModFilter && cat.filterValue == '') || useBaseBanner || (cat.showBlackBox == false);
			if (hideBlackBox) cardBg.visible = false;
			cardBg.antialiasing = ClientPrefs.data.antialiasing;
			add(cardBg);
			cardBgs.push(cardBg);

			var cardImg = new FlxSprite(0, 0);
			var graphic:FlxGraphic = null;
			var cachedXml:String = null;
			if (cat.imagePath != null)
			{
				var cachedGfx = FlxG.bitmap.get(cat.imagePath);
				if (Paths.isGraphicValid(cachedGfx))
				{
					graphic = cachedGfx;
					#if sys
					if (cat.xmlPath != null && FileSystem.exists(cat.xmlPath))
						try { cachedXml = sys.io.File.getContent(cat.xmlPath); } catch (_:Dynamic) { cachedXml = null; }
					#end
				}
				else
					asyncIconJobs.push({index: i, path: cat.imagePath, xmlPath: cat.xmlPath});
			}
			else if (cat.isAll)
			{
				graphic = Paths.image('freeplayCategoryAll');
			}
			else if (cat.isFavorites == true)
			{
				var favCount:Int = (ClientPrefs.data != null && ClientPrefs.data.favoriteSongs != null) ? ClientPrefs.data.favoriteSongs.length : 0;
				graphic = FlxGraphic.fromBitmapData(buildFavoritesCategoryArt(favCount), false, 'uli_cat_fav_$favCount', false);
			}
			else if (useBaseBanner)
			{
				graphic = Paths.image('freeplayCategoryBase');
			}

			if (Paths.isGraphicValid(graphic))
			{
				applyCardGraphic(cardImg, graphic, cachedXml, hideBlackBox);
			}
			else
			{
				cardImg.makeGraphic(1, 1, FlxColor.TRANSPARENT);
				cardImg.visible = false;
			}
			add(cardImg);
			cardImages.push(cardImg);

			var label = new FlxText(0, 0, CARD_WIDTH - 16, cat.name.toUpperCase(), 26);
			label.setFormat(Paths.font("vcr.ttf"), 26, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			label.borderSize = 2;
			add(label);
			cardLabels.push(label);
		}

		#if sys
		if (asyncIconJobs.length > 0)
		{
			// prioritize visible center + adjacent cards so icons appear instantly on frame 1
			var centerIdx:Int = curSelected;
			asyncIconJobs.sort(function(a, b)
			{
				var da = Math.abs(a.index - centerIdx);
				var db = Math.abs(b.index - centerIdx);
				return da < db ? -1 : (da > db ? 1 : (a.index - b.index));
			});
			Thread.create(function()
			{
				for (job in asyncIconJobs)
				{
					if (!_stateAlive) return;
					while (_stateAlive)
					{
						_iconQueueMutex.acquire();
						var qLen:Int = _readyIcons.length;
						_iconQueueMutex.release();
						if (qLen < 4) break;
						Sys.sleep(0.015);
					}
					if (!_stateAlive) return;
					var img:Image = null;
					var xmlData:String = null;
					try
					{
						if (FileSystem.exists(job.path))
							img = online.OnlineCharPreviewUtil.decodeImageSafe(job.path);
						if (img != null && job.xmlPath != null && FileSystem.exists(job.xmlPath))
							xmlData = sys.io.File.getContent(job.xmlPath);
					}
					catch (_:Dynamic) { img = null; xmlData = null; }
					if (img != null)
					{
						_iconQueueMutex.acquire();
						if (_stateAlive)
							_readyIcons.push({index: job.index, path: job.path, image: img, xmlData: xmlData});
						_iconQueueMutex.release();
					}
				}
			});
		}
		#end

		var tipLabel:String = FreeplayState.onlineSelectMode
			? 'LEFT / RIGHT to Browse  |  ACCEPT to Open  |  BACK to Return to Lobby'
			: (FreeplayState.modchartSelectMode
				? 'LEFT / RIGHT to Browse  |  ACCEPT to Open  |  BACK to Return to Editor'
				: Language.getPhrase('freeplay_category_tip', 'LEFT / RIGHT to Browse  |  ACCEPT to Open  |  BACK to Menu'));
		hintText = new FlxText(0, FlxG.height - 46, FlxG.width, tipLabel, 18);
		hintText.setFormat(Paths.font("vcr.ttf"), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		hintText.alpha = 0.85;
		add(hintText);

		if (categories.length > 1)
			buildJumpToStartButton();

		updateCards(0);
		FlxG.mouse.visible = !controls.controllerMode;
		super.create();
	}

	static function makeJumpToStartGraphic(w:Int, h:Int, mode:Int):FlxGraphic
	{
		// mode: 0 = idle slate+cyan cap, 1 = hover lifted slate+gold cap, 2 = pressed
		var key = '__uli_cat_jump0_${w}x${h}_$mode';
		var cached = FlxG.bitmap.get(key);
		if (Paths.isGraphicValid(cached))
			return cached;
		if (cached != null)
		{
			try { Paths.destroyGraphic(cached); } catch (_:Dynamic) {}
		}

		var shOff:Int = (mode == 2) ? 2 : 5;
		var press:Float = (mode == 2) ? 3.0 : 0.0;
		var bmp = new BitmapData(w + 6, h + 6, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		var sk = 10.0;
		var capW = 46.0;
		var bodyTop:Int = (mode == 1) ? 0x26345C : ((mode == 2) ? 0x161E36 : 0x1B2440);
		var bodyBot:Int = (mode == 1) ? 0x1B2544 : ((mode == 2) ? 0x101628 : 0x12182C);
		var capTop:Int = (mode == 1) ? 0xFFE055 : ((mode == 2) ? 0xD9A31E : 0x45CCFF);
		var capBot:Int = (mode == 1) ? 0xF0A918 : ((mode == 2) ? 0xA8760E : 0x1D98D6);

		inline function drawSlant(ox:Float, oy:Float, rw:Float, rh:Float)
		{
			g.moveTo(ox + sk, oy);
			g.lineTo(ox + rw, oy);
			g.lineTo(ox + rw - sk, oy + rh);
			g.lineTo(ox, oy + rh);
			g.lineTo(ox + sk, oy);
		}

		// hard offset arcade black shadow (zero blur)
		g.beginFill(0x000000, 0.92);
		drawSlant(press + shOff, press + shOff, w, h);
		g.endFill();

		g.beginFill(0x070910, 1.0);
		drawSlant(press, press, w, h);
		g.endFill();

		var b = 3.0;
		var iw = w - b * 2.0;
		var ih = h - b * 2.0;
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(iw, ih, Math.PI * 0.5, press + b, press + b);
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [bodyTop, bodyBot], [1.0, 1.0], [0, 255], mat);
		g.moveTo(press + b + sk - 1.0, press + b);
		g.lineTo(press + b + iw, press + b);
		g.lineTo(press + b + iw - sk + 1.0, press + b + ih);
		g.lineTo(press + b, press + b + ih);
		g.lineTo(press + b + sk - 1.0, press + b);
		g.endFill();

		// slanted accent left cap holding the skip-to-start |<< glyph
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [capTop, capBot], [1.0, 1.0], [0, 255], mat);
		g.moveTo(press + b + sk - 1.0, press + b);
		g.lineTo(press + b + capW, press + b);
		g.lineTo(press + b + capW - sk + 1.0, press + b + ih);
		g.lineTo(press + b, press + b + ih);
		g.lineTo(press + b + sk - 1.0, press + b);
		g.endFill();

		g.lineStyle(2.6, 0x070910, 1.0);
		g.moveTo(press + b + capW, press + b);
		g.lineTo(press + b + capW - sk + 1.0, press + b + ih);

		g.lineStyle(1.4, 0xFFFFFF, (mode == 1) ? 0.55 : 0.28);
		g.moveTo(press + b + sk + 2.0, press + b + 1.6);
		g.lineTo(press + b + iw - 4.0, press + b + 1.6);

		// unmistakable skip-to-first icon (|<<: stop bar + double left chevron) in bold ink
		var cy = press + h * 0.5;
		var gx = press + b + 11.5;
		g.lineStyle();
		g.beginFill(0x0B0F1A, 1.0);
		g.drawRect(gx, cy - 8.5, 3.6, 17.0);
		g.endFill();

		// left triangle
		g.beginFill(0x0B0F1A, 1.0);
		g.moveTo(gx + 5.0, cy);
		g.lineTo(gx + 14.5, cy - 8.5);
		g.lineTo(gx + 14.5, cy + 8.5);
		g.lineTo(gx + 5.0, cy);
		g.endFill();

		// right trailing triangle
		g.beginFill(0x0B0F1A, 1.0);
		g.moveTo(gx + 13.8, cy);
		g.lineTo(gx + 23.2, cy - 8.5);
		g.lineTo(gx + 23.2, cy + 8.5);
		g.lineTo(gx + 13.8, cy);
		g.endFill();

		bmp.draw(sh, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, key, true);
		if (!Paths.isGraphicValid(gfx))
		{
			gfx = FlxGraphic.fromBitmapData(bmp, true);
			try { bmp.dispose(); } catch (_:Dynamic) {}
			bmp = null;
		}
		if (Paths.isGraphicValid(gfx))
		{
			gfx.persist = true;
			gfx.destroyOnNoUse = false;
			return gfx;
		}
		if (bmp != null)
		{
			try { bmp.dispose(); } catch (_:Dynamic) {}
		}
		return null;
	}

	function buildJumpToStartButton()
	{
		var firstName:String = (categories.length > 0 && categories[0] != null && categories[0].name != null)
			? categories[0].name.toUpperCase()
			: Language.getPhrase('freeplay_all_songs', 'ALL SONGS').toUpperCase();
		if (firstName.length > 14) firstName = firstName.substr(0, 13) + '.';

		jumpStartBtnTxt = new FlxText(0, 0, 0, firstName, 15);
		jumpStartBtnTxt.setFormat(Paths.font("vcr.ttf"), 15, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		jumpStartBtnTxt.borderSize = 1.6;
		jumpStartBtnTxt.drawFrame(true);
		var tw:Float = (jumpStartBtnTxt.textField != null && jumpStartBtnTxt.textField.textWidth > 0)
			? jumpStartBtnTxt.textField.textWidth
			: (firstName.length * 9.5);
		_jumpBtnW = Std.int(Math.max(148, Math.min(244, Math.ceil(tw) + 78)));
		_jumpBtnH = 40;
		// top-right, tucked slightly inward & lower so it clears top-left FPS/Memory, screen edges, and the title
		_jumpBtnBaseX = FlxG.width - _jumpBtnW - 68;
		_jumpBtnBaseY = 92;

		jumpStartBtnBg = new FlxSprite(_jumpBtnBaseX, _jumpBtnBaseY);
		jumpStartBtnBg.antialiasing = ClientPrefs.data.antialiasing;
		add(jumpStartBtnBg);

		jumpStartBtnTxt.fieldWidth = _jumpBtnW - 56;
		jumpStartBtnTxt.setPosition(_jumpBtnBaseX + 46, _jumpBtnBaseY + 11);
		add(jumpStartBtnTxt);

		_jumpBtnMode = -1;
		refreshJumpToStartVisual(0);
		var initA:Float = (curSelected == 0) ? 0.36 : 0.96;
		jumpStartBtnBg.alpha = initA;
		jumpStartBtnTxt.alpha = initA;
	}

	function refreshJumpToStartVisual(mode:Int)
	{
		if (jumpStartBtnBg == null || _jumpBtnMode == mode) return;
		_jumpBtnMode = mode;
		var gfx = makeJumpToStartGraphic(_jumpBtnW, _jumpBtnH, mode);
		if (gfx != null)
		{
			jumpStartBtnBg.loadGraphic(gfx);
			jumpStartBtnBg.updateHitbox();
		}
		if (jumpStartBtnTxt != null)
			jumpStartBtnTxt.color = (mode == 1) ? 0xFFFFF1A8 : FlxColor.WHITE;
	}

	function triggerJumpToStart()
	{
		if (curSelected == 0 || categories.length <= 1) return;
		curSelected = 0;
		holdTime = 0;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
	}

	function applyCardGraphic(cardImg:FlxSprite, graphic:FlxGraphic, ?xmlData:String, fullBleed:Bool = false)
	{
		if (cardImg == null || !Paths.isGraphicValid(graphic)) return;
		var loadedAnimated = false;
		if (xmlData != null && xmlData.trim().length > 0)
		{
			try
			{
				var atlasFrames:FlxAtlasFrames = FlxAtlasFrames.fromSparrow(graphic, xmlData);
				if (atlasFrames != null && atlasFrames.numFrames > 0)
				{
					cardImg.frames = atlasFrames;
					var indices:Array<Int> = [for (idx in 0...atlasFrames.numFrames) idx];
					cardImg.animation.add('idle', indices, 24, true);
					cardImg.animation.play('idle', true);
					loadedAnimated = true;
				}
			}
			catch (_:Dynamic) { loadedAnimated = false; }
		}
		if (!loadedAnimated)
			cardImg.loadGraphic(graphic);
		cardImg.origin.set(cardImg.frameWidth * 0.5, cardImg.frameHeight * 0.5);
		cardImg.offset.set(0, 0);
		var maxW:Float = fullBleed ? CARD_WIDTH : (CARD_WIDTH - 24);
		var maxH:Float = fullBleed ? CARD_HEIGHT : (CARD_HEIGHT - 24);
		var ratio = Math.min(maxW / cardImg.frameWidth, maxH / cardImg.frameHeight);
		cardImg.scale.set(ratio, ratio);
		cardImg.antialiasing = ClientPrefs.data.antialiasing;
	}

	var _mousePt:flixel.math.FlxPoint = flixel.math.FlxPoint.get();
	var _boundOnLeftRoom:String->Void = null;
	var _boundOnEnterPlay:Dynamic->Void = null;

	override function destroy()
	{
		_stateAlive = false;
		if (_boundOnLeftRoom != null && online.OnlineManager.onLeftRoom == _boundOnLeftRoom)
			online.OnlineManager.onLeftRoom = null;
		if (_boundOnEnterPlay != null && online.OnlineManager.onEnterPlayState == _boundOnEnterPlay)
			online.OnlineManager.onEnterPlayState = null;
		_boundOnLeftRoom = null;
		_boundOnEnterPlay = null;
		if (_mousePt != null) { _mousePt.put(); _mousePt = null; }
		#if sys
		_iconQueueMutex.acquire();
		_readyIcons = [];
		_iconQueueMutex.release();
		#end
		FlxG.mouse.visible = false;
		super.destroy();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (transitioning)
			return;

		#if sys
		// upload up to 2 background-decoded category icons per frame (no)
		var uploaded = 0;
		var anyUploaded = false;
		while (uploaded < 2)
		{
			_iconQueueMutex.acquire();
			var item = _readyIcons.length > 0 ? _readyIcons.shift() : null;
			_iconQueueMutex.release();
			if (item == null) break;
			if (item.index >= 0 && item.index < cardImages.length && item.image != null)
			{
				try
				{
					var bmp = BitmapData.fromImage(item.image);
					if (bmp != null)
					{
						var gfx = Paths.cacheBitmap(item.path, null, bmp, true, item.path);
						if (Paths.isGraphicValid(gfx))
						{
							var c = categories[item.index];
							var noBox:Bool = (c != null) && ((c.isModFilter && c.filterValue == '') || (c.showBlackBox == false));
							applyCardGraphic(cardImages[item.index], gfx, item.xmlData, noBox);
							cardImages[item.index].visible = true;
							anyUploaded = true;
						}
						else
							try { bmp.dispose(); } catch (_:Dynamic) {}
					}
				}
				catch (_:Dynamic) {}
			}
			uploaded++;
		}
		if (anyUploaded)
			updateCards(0);
		#end

		#if !mobile
		if (FlxG.mouse.justMoved || FlxG.mouse.justPressed)
		{
			controls.controllerMode = false;
			MusicBeatState.ensureMouseCursorAlive(true);
		}
		#end

		floatTimer += elapsed;

		var shiftMult:Int = FlxG.keys.pressed.SHIFT ? 2 : 1;
		var leftP = controls.UI_LEFT_P || controls.UI_UP_P;
		var rightP = controls.UI_RIGHT_P || controls.UI_DOWN_P;
		if (leftP)
		{
			changeSelection(-shiftMult);
			holdTime = 0;
		}
		if (rightP)
		{
			changeSelection(shiftMult);
			holdTime = 0;
		}
		if (controls.UI_LEFT || controls.UI_UP || controls.UI_RIGHT || controls.UI_DOWN)
		{
			var checkLastHold = Math.floor((holdTime - 0.35) * 9);
			holdTime += elapsed;
			var checkNewHold = Math.floor((holdTime - 0.35) * 9);
			if (holdTime > 0.35 && checkNewHold - checkLastHold > 0)
			{
				var dir:Int = (controls.UI_RIGHT || controls.UI_DOWN) ? 1 : -1;
				changeSelection(dir * shiftMult * (checkNewHold - checkLastHold));
			}
		}
		else
		{
			holdTime = 0;
		}

		if (FlxG.mouse.wheel != 0)
			changeSelection(-FlxG.mouse.wheel * shiftMult);

		if (FlxG.keys.justPressed.HOME)
			triggerJumpToStart();

		var consumedJumpTap = false;
		if (jumpStartBtnBg != null && jumpStartBtnTxt != null)
		{
			var canJump = (curSelected != 0 && categories.length > 1);
			var mp = FlxG.mouse.getScreenPosition(camera, _mousePt);
			var overJump = (mp.x >= _jumpBtnBaseX - 8 && mp.x <= _jumpBtnBaseX + _jumpBtnW + 8
				&& mp.y >= _jumpBtnBaseY - 8 && mp.y <= _jumpBtnBaseY + _jumpBtnH + 8);
			if (canJump && overJump && FlxG.mouse.justPressed)
			{
				_jumpBtnPressHeld = true;
				consumedJumpTap = true;
			}
			else if (_jumpBtnPressHeld)
			{
				consumedJumpTap = true;
				if (FlxG.mouse.justReleased)
				{
					_jumpBtnPressHeld = false;
					if (canJump && overJump)
						triggerJumpToStart();
				}
				else if (!FlxG.mouse.pressed)
				{
					_jumpBtnPressHeld = false;
				}
			}

			var wantMode:Int = !canJump ? 0 : (_jumpBtnPressHeld ? 2 : (overJump ? 1 : 0));
			refreshJumpToStartVisual(wantMode);
			var targetSlide:Float = (canJump && overJump && !_jumpBtnPressHeld) ? -5.0 : 0.0;
			_jumpBtnSlideX = FlxMath.lerp(_jumpBtnSlideX, targetSlide, Math.min(1.0, elapsed * 14.0));
			var pressNudge:Float = (wantMode == 2) ? 3.0 : 0.0;
			jumpStartBtnBg.setPosition(_jumpBtnBaseX + _jumpBtnSlideX, _jumpBtnBaseY);
			jumpStartBtnTxt.setPosition(_jumpBtnBaseX + _jumpBtnSlideX + 46 + pressNudge, _jumpBtnBaseY + 11 + pressNudge);
			var targetAlpha:Float = canJump ? 1.0 : 0.34;
			jumpStartBtnBg.alpha = FlxMath.lerp(jumpStartBtnBg.alpha, targetAlpha, Math.min(1.0, elapsed * 10.0));
			jumpStartBtnTxt.alpha = jumpStartBtnBg.alpha;
		}

		var accepted:Bool = controls.ACCEPT;

		if (!consumedJumpTap) {
		#if mobile
		if (FlxG.mouse.justPressed)
		{
			swipeActive = true;
			swipeMoved = false;
			swipeStartX = FlxG.mouse.screenX;
			swipeLastX = FlxG.mouse.screenX;
			swipeAccumX = 0;
		}
		else if (FlxG.mouse.pressed && swipeActive)
		{
			var dx:Float = FlxG.mouse.screenX - swipeLastX;
			swipeLastX = FlxG.mouse.screenX;
			if (Math.abs(FlxG.mouse.screenX - swipeStartX) > 20)
				swipeMoved = true;

			swipeAccumX += dx;
			var stepPx:Float = 110;
			while (swipeAccumX <= -stepPx)
			{
				changeSelection(1);
				swipeAccumX += stepPx;
			}
			while (swipeAccumX >= stepPx)
			{
				changeSelection(-1);
				swipeAccumX -= stepPx;
			}
		}
		else if (FlxG.mouse.justReleased)
		{
			if (swipeActive && !swipeMoved)
			{
				for (i in 0...cardBgs.length)
				{
					if (FlxG.mouse.overlaps(cardBgs[i], camera))
					{
						if (i == curSelected)
							accepted = true;
						else
						{
							curSelected = i;
							FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
						}
						break;
					}
				}
			}
			swipeActive = false;
		}
		#else
		if (!accepted && FlxG.mouse.justPressed)
		{
			for (i in 0...cardBgs.length)
			{
				if (FlxG.mouse.overlaps(cardBgs[i], camera))
				{
					if (i == curSelected)
						accepted = true;
					else
					{
						curSelected = i;
						FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
					}
					break;
				}
			}
		}
		#end
		}

		if (accepted)
		{
			transitioning = true;
			FlxG.sound.play(Paths.sound('confirmMenu'));
			lastSelected = curSelected;
			var chosen = categories[curSelected];
			if (chosen.isFavorites == true)
			{
				FreeplayState.currentCategory = null;
				FreeplayState.currentModFilter = null;
				FreeplayState.favoritesOnly = true;
			}
			else if (chosen.isAll)
			{
				FreeplayState.currentCategory = null;
				FreeplayState.currentModFilter = null;
				FreeplayState.favoritesOnly = false;
			}
			else if (chosen.isModFilter)
			{
				FreeplayState.currentCategory = null;
				FreeplayState.currentModFilter = chosen.filterValue;
				FreeplayState.favoritesOnly = false;
			}
			else
			{
				FreeplayState.currentCategory = chosen.filterValue;
				FreeplayState.currentModFilter = null;
				FreeplayState.favoritesOnly = false;
			}
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new FreeplayState());
			return;
		}

		if (controls.BACK)
		{
			transitioning = true;
			FreeplayState.currentCategory = null;
			FreeplayState.currentModFilter = null;
			FlxG.sound.play(Paths.sound('cancelMenu'));
			if (FreeplayState.onlineSelectMode)
			{
				FreeplayState.onlineSelectMode = false;
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			}
			else if (FreeplayState.modchartSelectMode)
			{
				FreeplayState.modchartSelectMode = false;
				var ctx = states.editors.ModchartEditorState.pendingPickerReturnCtx;
				states.editors.ModchartEditorState.pendingPickerReturnCtx = null;
				MusicBeatState.switchState(new states.editors.ModchartEditorState(ctx));
			}
			else
			{
				MusicBeatState.switchState(new MainMenuState());
			}
			return;
		}

		updateCards(elapsed);
	}

	function changeSelection(change:Int)
	{
		if (categories.length <= 1)
			return;
		curSelected = FlxMath.wrap(curSelected + change, 0, categories.length - 1);
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (titleText != null)
			titleText.fieldWidth = FlxG.width;
		if (hintText != null)
		{
			hintText.y = FlxG.height - 46;
			hintText.fieldWidth = FlxG.width;
		}
		_jumpBtnBaseX = FlxG.width - _jumpBtnW - 68;
		if (jumpStartBtnBg != null && jumpStartBtnTxt != null)
		{
			jumpStartBtnBg.setPosition(_jumpBtnBaseX + _jumpBtnSlideX, _jumpBtnBaseY);
			jumpStartBtnTxt.setPosition(_jumpBtnBaseX + _jumpBtnSlideX + 46, _jumpBtnBaseY + 11);
		}
	}

	function updateCards(elapsed:Float)
	{
		lerpSelected = FlxMath.lerp(curSelected, lerpSelected, Math.exp(-elapsed * 10));
		var centerX = FlxG.width / 2;
		var centerY = FlxG.height / 2 - 15;

		for (i in 0...categories.length)
		{
			var diff:Float = i - lerpSelected;
			var absDiff = Math.abs(diff);
			var targetScale = Math.max(0.72, 1.06 - absDiff * 0.18);
			var bobY:Float = ClientPrefs.data.reduceMotion ? 0 : Math.sin(floatTimer * 2.2 + i * 0.7) * 5;

			var bg:FlxSprite = cardBgs[i];
			bg.scale.set(targetScale, targetScale);
			bg.x = centerX + (diff * CARD_SPACING) - (CARD_WIDTH / 2);
			bg.y = centerY - (CARD_HEIGHT / 2) + bobY;
			bg.alpha = FlxMath.bound(0.95 - absDiff * 0.25, 0.35, 0.95);
			bg.color = (i == curSelected)
				? (categories[i].isFavorites == true ? 0xFF34182A : (categories[i].isAll ? 0xFF2B4478 : 0xFF232B42))
				: (categories[i].isFavorites == true ? 0xFF241220 : (categories[i].isAll ? 0xFF1A2847 : 0xFF141824));

			var img:FlxSprite = cardImages[i];
			if (img.frameWidth > 1)
			{
				var noFrame = (categories[i].showBlackBox == false) || (categories[i].isModFilter && categories[i].filterValue == '');
				var maxW:Float = (noFrame ? CARD_WIDTH : (CARD_WIDTH - 24)) * targetScale;
				var maxH:Float = (noFrame ? CARD_HEIGHT : (CARD_HEIGHT - 24)) * targetScale;
				if (categories[i].isAll)
				{
					// "All songs" art fills the whole card frame edge-to-edge
					img.scale.set((CARD_WIDTH * targetScale) / img.frameWidth, (CARD_HEIGHT * targetScale) / img.frameHeight);
				}
				else
				{
					var ratio = Math.min(maxW / img.frameWidth, maxH / img.frameHeight);
					img.scale.set(ratio, ratio);
				}
				var nudgeX:Float = 0;
				var nudgeY:Float = 0;
				img.x = bg.x + (CARD_WIDTH - img.frameWidth) / 2 + nudgeX;
				img.y = bg.y + (CARD_HEIGHT - img.frameHeight) / 2 + nudgeY;
				img.alpha = FlxMath.bound(1.0 - absDiff * 0.22, 0.45, 1.0);
			}

			var label:FlxText = cardLabels[i];
			label.scale.set(targetScale, targetScale);
			label.x = bg.x + 8;
			label.y = bg.y + (CARD_HEIGHT * (0.5 + 0.5 * targetScale)) + 14;
			label.alpha = FlxMath.bound(1.0 - absDiff * 0.25, 0.4, 1.0);
		}
	}
}
