package backend;

import openfl.utils.Assets;
import haxe.Json;
import backend.Song;
import psychlua.ModchartSprite;

typedef StageFile = {
	var directory:String;
	var defaultZoom:Float;
	@:optional var isPixelStage:Null<Bool>;
	var stageUI:String;

	var boyfriend:Array<Dynamic>;
	var girlfriend:Array<Dynamic>;
	var opponent:Array<Dynamic>;
	var hide_girlfriend:Bool;

	var camera_boyfriend:Array<Float>;
	var camera_opponent:Array<Float>;
	var camera_girlfriend:Array<Float>;
	var camera_speed:Null<Float>;

	@:optional var preload:Dynamic;
	@:optional var objects:Array<Dynamic>;
	@:optional var _editorMeta:Dynamic;
}

enum abstract LoadFilters(Int) from Int from UInt to Int to UInt
{
	var LOW_QUALITY:Int = (1 << 0);
	var HIGH_QUALITY:Int = (1 << 1);

	var STORY_MODE:Int = (1 << 2);
	var FREEPLAY:Int = (1 << 3);
}

class StageData {
	public static function dummy():StageFile
	{
		return {
			directory: "",
			defaultZoom: 0.9,
			stageUI: "normal",

			boyfriend: [770, 100],
			girlfriend: [400, 130],
			opponent: [100, 100],
			hide_girlfriend: false,

			camera_boyfriend: [0, 0],
			camera_opponent: [0, 0],
			camera_girlfriend: [0, 0],
			camera_speed: 1,

			_editorMeta: {
				gf: "gf",
				dad: "dad",
				boyfriend: "bf"
			}
		};
	}

	public static var forceNextDirectory:String = null;
	public static function loadDirectory(SONG:SwagSong) {
		var stage = '';
		if (SONG == null) {
			forceNextDirectory = '';
			return;
		}
		if(SONG.stage != null)
			stage = SONG.stage;
		else if(Song.loadedSongName != null)
			stage = vanillaSongStage(Paths.formatToSongPath(Song.loadedSongName));
		else
			stage = 'stage';

		var stageFile:StageFile = getStageFile(stage);
		forceNextDirectory = (stageFile != null) ? stageFile.directory : ''; //preventing crashes
	}

	static function normalizeStageFile(sf:StageFile):StageFile
	{
		if (sf == null) return dummy();
		var def = dummy();
		if (sf.directory == null) sf.directory = def.directory;
		if (Math.isNaN(sf.defaultZoom) || sf.defaultZoom <= 0) sf.defaultZoom = def.defaultZoom;
		if (sf.boyfriend == null || sf.boyfriend.length < 2) sf.boyfriend = def.boyfriend;
		if (sf.girlfriend == null || sf.girlfriend.length < 2) sf.girlfriend = def.girlfriend;
		if (sf.opponent == null || sf.opponent.length < 2) sf.opponent = def.opponent;
		if (sf.camera_boyfriend == null || sf.camera_boyfriend.length < 2) sf.camera_boyfriend = def.camera_boyfriend;
		if (sf.camera_opponent == null || sf.camera_opponent.length < 2) sf.camera_opponent = def.camera_opponent;
		if (sf.camera_girlfriend == null || sf.camera_girlfriend.length < 2) sf.camera_girlfriend = def.camera_girlfriend;
		if (sf.camera_speed == null || Math.isNaN(sf.camera_speed)) sf.camera_speed = def.camera_speed;
		return sf;
	}

	public static function getStageFile(stage:String):StageFile {
		#if (MODS_ALLOWED && sys)
		try
		{
			var modPath:String = Paths.modFolders('stages/' + stage + '.json');
			if (modPath != null && sys.FileSystem.exists(modPath))
			{
				var modRaw:String = Paths.readText(modPath);
				if (modRaw != null)
					return normalizeStageFile(cast tjson.TJSON.parse(modRaw));
			}
		}
		catch (_:Dynamic) {}
		#end
		if (VSliceModCompat.isActive())
		{
			var vsStage:StageFile = VSliceModCompat.tryLoadStageJson(stage);
			if (vsStage != null) return normalizeStageFile(vsStage);
		}
		try
		{
			var path:String = Paths.getPath('stages/' + stage + '.json', TEXT, null, true);
			var raw:String = Paths.readText(path);
			if(raw != null)
				return normalizeStageFile(cast tjson.TJSON.parse(raw));
		}
		catch (_:Dynamic) {}
		return dummy();
	}

	public static function vanillaSongStage(songName):String
	{
		switch (songName)
		{
			case 'spookeez' | 'south' | 'monster':
				return 'spooky';
			case 'pico' | 'blammed' | 'philly' | 'philly-nice':
				return 'philly';
			case 'milf' | 'satin-panties' | 'high':
				return 'limo';
			case 'cocoa' | 'eggnog':
				return 'mall';
			case 'winter-horrorland':
				return 'mallEvil';
			case 'senpai' | 'roses':
				return 'school';
			case 'thorns':
				return 'schoolEvil';
			case 'ugh' | 'guns' | 'stress':
				return 'tank';
			case 'darnell' | 'lit-up' | '2hot':
				return 'phillyStreets';
			case 'blazin':
				return 'phillyBlazin';
		}
		return 'stage';
	}

	public static var reservedNames:Array<String> = ['gf', 'gfGroup', 'dad', 'dadGroup', 'boyfriend', 'boyfriendGroup']; //blocks these names from being used on stage editor's name input text
	public static function addObjectsToState(objectList:Array<Dynamic>, gf:FlxSprite, dad:FlxSprite, boyfriend:FlxSprite, ?group:Dynamic = null, ?ignoreFilters:Bool = false)
	{
		var addedObjects:Map<String, FlxSprite> = [];
		for (num => data in objectList)
		{
			if (addedObjects.exists(data)) continue;

			switch(data.type)
			{
				case 'gf', 'gfGroup':
					if(gf != null)
					{
						gf.ID = num; 
						if (group != null) group.add(gf);
						addedObjects.set('gf', gf);
					}
				case 'dad', 'dadGroup':
					if(dad != null)
					{
						dad.ID = num;
						if (group != null) group.add(dad);
						addedObjects.set('dad', dad);
					}
				case 'boyfriend', 'boyfriendGroup':
					if(boyfriend != null)
					{
						boyfriend.ID = num;
						if (group != null) group.add(boyfriend);
						addedObjects.set('boyfriend', boyfriend);
					}

				case 'square', 'sprite', 'animatedSprite':
					if(!ignoreFilters && !validateVisibility(data.filters)) continue;

					var spr = new ModchartSprite(data.x, data.y);
					spr.ID = num;
					if(data.type != 'square')
					{
						spr._luaImageKey = data.image;
						if(data.type == 'sprite')
						{
							var gfx = Paths.image(data.image);
							if (gfx == null && backend.VSliceModCompat.isActive())
							{
								for (wk in ['week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1'])
								{
									gfx = Paths.image(data.image, wk);
									if (gfx != null) break;
								}
							}
							if (gfx != null) spr.loadGraphic(gfx);
						}
						else
						{
							var fr = Paths.getAtlas(data.image);
							if (fr == null && backend.VSliceModCompat.isActive())
							{
								for (wk in ['week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1'])
								{
									fr = Paths.getAtlas(data.image, wk);
									if (fr != null) break;
								}
							}
							if (fr != null) spr.frames = fr;
						}
						
						if(data.type == 'animatedSprite' && data.animations != null)
						{
							var anims:Array<objects.Character.AnimArray> = cast data.animations;
							for (key => anim in anims)
							{
								if(anim.indices == null || anim.indices.length < 1)
									spr.animation.addByPrefix(anim.anim, anim.name, anim.fps, anim.loop);
								else
									spr.animation.addByIndices(anim.anim, anim.name, anim.indices, '', anim.fps, anim.loop);
	
								if(anim.offsets != null)
									spr.addOffset(anim.anim, anim.offsets[0], anim.offsets[1]);
	
								if(spr.animation.curAnim == null || data.firstAnimation == anim.anim)
									spr.playAnim(anim.anim, true);
							}
						}
						for (varName in ['antialiasing', 'flipX', 'flipY'])
						{
							var dat:Dynamic = Reflect.getProperty(data, varName);
							if(dat != null) Reflect.setProperty(spr, varName, dat);
						}
						if(!ClientPrefs.data.antialiasing) spr.antialiasing = false;
					}
					else
					{
						spr.makeGraphic(1, 1, FlxColor.WHITE);
						spr.antialiasing = false;
					}

					if(data.scale != null && (data.scale[0] != 1.0 || data.scale[1] != 1.0))
					{
						spr.scale.set(data.scale[0], data.scale[1]);
						spr.updateHitbox();
					}
					spr.scrollFactor.set(data.scroll[0], data.scroll[1]);
					spr.color = CoolUtil.colorFromString(data.color);
					if (data.type == 'square' && data.scroll[0] == 0 && data.scroll[1] == 0
						&& data.scale != null && data.scale[0] >= 1279 && data.scale[1] >= 719)
					{
						backend.WidescreenUtil.fitAndTrackFullScreenOverlay(spr);
					}
					
					for (varName in ['alpha', 'angle'])
					{
						var dat:Dynamic = Reflect.getProperty(data, varName);
						if(dat != null) Reflect.setProperty(spr, varName, dat);
					}
					if (data.blend != null)
						spr.blend = psychlua.LuaUtils.blendModeFromString(Std.string(data.blend));

					if (group != null) group.add(spr);
					addedObjects.set(data.name, spr);

				case 'animateAtlas':
					if(!ignoreFilters && !validateVisibility(data.filters)) continue;

					var atlas = new flxanimate.PsychFlxAnimate(data.x, data.y);
					atlas.ID = num;
					try
					{
						Paths.loadAnimateAtlas(atlas, data.image);
					}
					catch (e:Dynamic)
					{
						trace('[Stage .JSON file] Failed loading animateAtlas ${data.image}: $e');
					}
					atlas.antialiasing = (data.antialiasing != null) ? (data.antialiasing == true) : ClientPrefs.data.antialiasing;
					if (data.scale != null && data.scale.length >= 2)
					{
						atlas.scale.set(data.scale[0], data.scale[1]);
						atlas.updateHitbox();
					}
					if (data.scroll != null && data.scroll.length >= 2)
						atlas.scrollFactor.set(data.scroll[0], data.scroll[1]);
					if (data.color != null)
						atlas.color = CoolUtil.colorFromString(data.color);
					if (data.alpha != null) atlas.alpha = data.alpha;
					if (data.angle != null) atlas.angle = data.angle;
					atlas.flipX = (data.flipX == true);
					atlas.flipY = (data.flipY == true);
					if (data.blend != null)
						atlas.blend = psychlua.LuaUtils.blendModeFromString(Std.string(data.blend));

					var stageOffX:Float = 0;
					var stageOffY:Float = 0;
					if (atlas.anim != null && atlas.anim.stageInstance != null && atlas.anim.stageInstance.matrix != null)
					{
						var stMat = atlas.anim.stageInstance.matrix;
						var applyMat = (data.applyStageMatrix == true);
						if (!applyMat && (stMat.tx > 100 || stMat.ty > 40))
						{
							var withStBounds = atlas.computeAnimateBounds();
							if (withStBounds != null)
							{
								if (withStBounds.x >= 0 && withStBounds.y >= 0 && (withStBounds.x - stMat.tx < -100 || withStBounds.y - stMat.ty < -40))
									applyMat = true;
								withStBounds.put();
							}
						}
						if (applyMat)
						{
							stageOffX = stMat.tx;
							stageOffY = stMat.ty;
						}
					}

					var anims:Array<Dynamic> = (data.animations != null && Std.isOfType(data.animations, Array)) ? cast data.animations : [];
					if (atlas.anim != null && atlas.frames != null)
					{
						for (anim in anims)
						{
							var animAnim:String = anim.anim != null ? Std.string(anim.anim) : 'idle';
							var animPrefix:String = anim.name != null ? Std.string(anim.name) : '';
							var animFps:Int = anim.fps != null ? Std.int(anim.fps) : 24;
							var animLoop = anim.loop == true;
							var animIndices:Array<Int> = (anim.indices != null && Std.isOfType(anim.indices, Array)) ? cast anim.indices : [];
							var labelKf = (atlas.anim.curSymbol != null && animPrefix.length > 0) ? atlas.anim.getFrameLabel(animPrefix) : null;
							if (labelKf != null && atlas.anim.stageInstance != null && atlas.anim.stageInstance.symbol != null)
							{
								if (animIndices.length > 0)
								{
									var resolvedIndices:Array<Int> = [for (idx in animIndices) labelKf.index + idx];
									atlas.anim.addBySymbolIndices(animAnim, atlas.anim.stageInstance.symbol.name, resolvedIndices, animFps, animLoop, stageOffX, stageOffY);
								}
								else
									atlas.anim.addByFrameLabel(animAnim, animPrefix, animFps, animLoop, stageOffX, stageOffY);
							}
							else if (animIndices.length > 0 && animPrefix.length > 0)
								atlas.anim.addBySymbolIndices(animAnim, animPrefix, animIndices, animFps, animLoop, stageOffX, stageOffY);
							else if (animPrefix.length > 0)
								atlas.anim.addBySymbol(animAnim, animPrefix, animFps, animLoop, stageOffX, stageOffY);
						}

						if (data.firstAnimation != null)
							atlas.anim.play(Std.string(data.firstAnimation), true);
						else if (anims.length > 0)
							atlas.anim.play(Std.string(anims[0].anim), true);
						else
							atlas.anim.play('', true);
					}

					if (group != null) group.add(atlas);
					addedObjects.set(data.name, atlas);

				default:
					var err = '[Stage .JSON file] Unknown sprite type detected: ${data.type}';
					trace(err);
					FlxG.log.error(err);
			}
		}
		return addedObjects;
	}

	public static function validateVisibility(filters:LoadFilters)
	{
		if((filters & STORY_MODE) == STORY_MODE)
			if(!PlayState.isStoryMode) return false;
		else if((filters & FREEPLAY) == FREEPLAY)
			if(PlayState.isStoryMode) return false;

		return ((ClientPrefs.data.lowQuality && (filters & LOW_QUALITY) == LOW_QUALITY) ||
			(!ClientPrefs.data.lowQuality && (filters & HIGH_QUALITY) == HIGH_QUALITY));
	}
}
