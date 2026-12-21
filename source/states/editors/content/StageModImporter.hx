package states.editors.content;

import backend.Mods;
import backend.Paths;
import backend.StageData;
import backend.StageData.StageFile;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef StageImportResult = {
	var stageJson:StageFile;
	var importedFromLua:Int;
	var importedFromVSlice:Bool;
	var matchedSongName:String;
	var sourceNote:String;
}

private typedef ParsedLuaSprite = {
	var tag:String;
	var image:String;
	var x:Float;
	var y:Float;
	var isAnimated:Bool;
	var scaleX:Float;
	var scaleY:Float;
	var scrollX:Float;
	var scrollY:Float;
	var alpha:Float;
	var angle:Float;
	var flipX:Bool;
	var flipY:Bool;
	var antialiasing:Bool;
	var color:String;
	var blend:String;
	var inFront:Bool;
	var added:Bool;
	var isHud:Bool;
	var animations:Array<Dynamic>;
	var firstAnimation:String;
}

class StageModImporter
{
	public static function prepareStageForEditor(rawJson:Dynamic, stageName:String, sourceMod:String, ?diskPath:String):StageImportResult
	{
		var res:StageImportResult = {
			stageJson: StageData.dummy(),
			importedFromLua: 0,
			importedFromVSlice: false,
			matchedSongName: null,
			sourceNote: ''
		};

		var stageJson:StageFile = null;
		if (rawJson != null && isVSliceStageJson(rawJson))
		{
			stageJson = convertVSliceStage(rawJson, sourceMod);
			res.importedFromVSlice = true;
			res.sourceNote = 'V-Slice stage converted';
		}
		else if (rawJson != null)
		{
			stageJson = cast rawJson;
		}
		else
		{
			stageJson = StageData.dummy();
		}

		normalizeStageJson(stageJson);

		#if (sys && MODS_ALLOWED)
		var modRoot:String = resolveModRoot(sourceMod);
		var imgIndex:Map<String, String> = (modRoot != null) ? buildCaseInsensitiveImageIndex(modRoot) : new Map();

		// fix case-mismatched image paths in existing JSON objects (important on Android)
		if (stageJson.objects != null)
		{
			for (obj in stageJson.objects)
			{
				if (obj != null && obj.image != null && Std.isOfType(obj.image, String))
				{
					var fixed:String = resolveImageKeyCase(cast obj.image, imgIndex);
					if (fixed != null) obj.image = fixed;
				}
			}
		}

		// auto-detect matching song chart in the mod (gives us real BF/Dad/GF characters + song Lua scripts)
		var matchedSong = (modRoot != null) ? findSongUsingStage(modRoot, stageName) : null;
		if (matchedSong != null)
		{
			res.matchedSongName = matchedSong.songDirName;
			if (stageJson._editorMeta == null || isDefaultEditorMeta(stageJson._editorMeta))
			{
				var bfChar:String = validateModCharacter(matchedSong.bf, modRoot, 'bf');
				var dadChar:String = validateModCharacter(matchedSong.dad, modRoot, 'dad');
				var gfChar:String = validateModCharacter(matchedSong.gf, modRoot, 'gf');
				stageJson._editorMeta = {
					boyfriend: bfChar,
					dad: dadChar,
					gf: gfChar
				};
			}
		}

		// if the stage JSON has no static sprite objects (classic Psych 0.6/0.7 Lua stage)
		// statically parse companion stages/<name>.lua or song data/<song>/*.lua
		if (countSpriteObjects(stageJson) == 0 && modRoot != null)
		{
			var luaFiles:Array<String> = [];

			// priority 1: stages/<stageName>.lua (case-insensitive)
			var stageLua:String = findFileCaseInsensitive(modRoot + 'stages', stageName + '.lua');
			if (stageLua != null)
				luaFiles.push(stageLua);

			// priority 2: song folder data/<matchedSong>/*.lua
			if (luaFiles.length == 0 && matchedSong != null && matchedSong.songDirPath != null)
			{
				try
				{
					var dirEntries = FileSystem.readDirectory(matchedSong.songDirPath);
					dirEntries.sort((a, b) -> a.toLowerCase() < b.toLowerCase() ? -1 : 1);
					for (f in dirEntries)
					{
						if (f.toLowerCase().endsWith('.lua'))
							luaFiles.push(Path.join([matchedSong.songDirPath, f]));
					}
				}
				catch (_:Dynamic) {}
			}

			var importedObjs:Array<Dynamic> = [];
			var behindChars:Array<Dynamic> = [];
			var frontChars:Array<Dynamic> = [];
			var hideGfFromLua:Null<Bool> = null;

			for (lf in luaFiles)
			{
				var parsed = parseLuaStageFile(lf, imgIndex);
				if (parsed.hideGf != null) hideGfFromLua = parsed.hideGf;
				for (obj in parsed.behind) behindChars.push(obj);
				for (obj in parsed.front) frontChars.push(obj);
			}

			if (behindChars.length > 0 || frontChars.length > 0)
			{
				for (o in behindChars) importedObjs.push(o);
				importedObjs.push({type: 'gf'});
				importedObjs.push({type: 'dad'});
				importedObjs.push({type: 'boyfriend'});
				for (o in frontChars) importedObjs.push(o);

				stageJson.objects = importedObjs;
				if (hideGfFromLua == true)
					stageJson.hide_girlfriend = true;
				res.importedFromLua = behindChars.length + frontChars.length;
				res.sourceNote = 'Imported ${res.importedFromLua} Lua props';
			}
			else if (res.sourceNote.length == 0)
			{
				res.sourceNote = '0 JSON/Lua props (scripted/empty stage)';
			}
		}
		#end

		res.stageJson = stageJson;
		return res;
	}

	public static function normalizeStageJson(s:StageFile)
	{
		if (s == null) return;
		if (s.directory == null) s.directory = '';
		if (s.stageUI == null) s.stageUI = '';
		if (Math.isNaN(s.defaultZoom) || s.defaultZoom <= 0.05) s.defaultZoom = 0.9;
		if (s.boyfriend == null || s.boyfriend.length < 2) s.boyfriend = [770, 100];
		if (s.girlfriend == null || s.girlfriend.length < 2) s.girlfriend = [400, 130];
		if (s.opponent == null || s.opponent.length < 2) s.opponent = [100, 100];
		s.hide_girlfriend = (s.hide_girlfriend == true);
		if (s.camera_boyfriend == null || s.camera_boyfriend.length < 2) s.camera_boyfriend = [0, 0];
		if (s.camera_opponent == null || s.camera_opponent.length < 2) s.camera_opponent = [0, 0];
		if (s.camera_girlfriend == null || s.camera_girlfriend.length < 2) s.camera_girlfriend = [0, 0];
		if (s.camera_speed == null || Math.isNaN(s.camera_speed) || s.camera_speed <= 0) s.camera_speed = 1;
	}

	static function isDefaultEditorMeta(meta:Dynamic):Bool
	{
		if (meta == null) return true;
		var d:String = meta.dad != null ? Std.string(meta.dad) : '';
		var b:String = meta.boyfriend != null ? Std.string(meta.boyfriend) : '';
		var g:String = meta.gf != null ? Std.string(meta.gf) : '';
		return (d == '' || d == 'dad') && (b == '' || b == 'bf') && (g == '' || g == 'gf');
	}

	static function countSpriteObjects(s:StageFile):Int
	{
		if (s == null || s.objects == null) return 0;
		var n = 0;
		for (o in s.objects)
		{
			if (o != null && o.type != null && !StageData.reservedNames.contains(Std.string(o.type)))
				n++;
		}
		return n;
	}

	static function isVSliceStageJson(raw:Dynamic):Bool
	{
		return raw != null && (Reflect.hasField(raw, 'props') || Reflect.hasField(raw, 'characters'));
	}

	static function convertVSliceStage(raw:Dynamic, sourceMod:String):StageFile
	{
		var out:StageFile = StageData.dummy();
		if (raw.cameraZoom != null) out.defaultZoom = Std.parseFloat(Std.string(raw.cameraZoom));
		if (raw.directory != null) out.directory = Std.string(raw.directory);

		var chars:Dynamic = raw.characters;
		var bfZ = 300;
		var dadZ = 200;
		var gfZ = 100;
		if (chars != null)
		{
			if (chars.bf != null && chars.bf.position != null && chars.bf.position.length >= 2)
				out.boyfriend = [chars.bf.position[0] - 200, chars.bf.position[1] - 420];
			if (chars.dad != null && chars.dad.position != null && chars.dad.position.length >= 2)
				out.opponent = [chars.dad.position[0] - 200, chars.dad.position[1] - 420];
			if (chars.gf != null && chars.gf.position != null && chars.gf.position.length >= 2)
				out.girlfriend = [chars.gf.position[0] - 200, chars.gf.position[1] - 420];
			if (chars.bf != null && chars.bf.zIndex != null) bfZ = Std.int(chars.bf.zIndex);
			if (chars.dad != null && chars.dad.zIndex != null) dadZ = Std.int(chars.dad.zIndex);
			if (chars.gf != null && chars.gf.zIndex != null) gfZ = Std.int(chars.gf.zIndex);
			if (chars.bf != null && chars.bf.cameraOffsets != null && chars.bf.cameraOffsets.length >= 2)
				out.camera_boyfriend = [chars.bf.cameraOffsets[0], chars.bf.cameraOffsets[1]];
			if (chars.dad != null && chars.dad.cameraOffsets != null && chars.dad.cameraOffsets.length >= 2)
				out.camera_opponent = [chars.dad.cameraOffsets[0], chars.dad.cameraOffsets[1]];
			if (chars.gf != null && chars.gf.cameraOffsets != null && chars.gf.cameraOffsets.length >= 2)
				out.camera_girlfriend = [chars.gf.cameraOffsets[0], chars.gf.cameraOffsets[1]];
		}

		var entries:Array<{z:Int, order:Int, obj:Dynamic}> = [];
		var orderIdx = 0;
		entries.push({z: gfZ, order: orderIdx++, obj: {type: 'gf'}});
		entries.push({z: dadZ, order: orderIdx++, obj: {type: 'dad'}});
		entries.push({z: bfZ, order: orderIdx++, obj: {type: 'boyfriend'}});

		var props:Array<Dynamic> = cast raw.props;
		if (props != null)
		{
			for (p in props)
			{
				if (p == null) continue;
				var assetPath:String = p.assetPath != null ? Std.string(p.assetPath) : '';
				var colon:Int = assetPath.indexOf(':');
				if (colon >= 0) assetPath = assetPath.substr(colon + 1);
				var name:String = p.name != null ? Std.string(p.name) : ('prop_' + orderIdx);
				var pos:Array<Dynamic> = p.position;
				var px:Float = (pos != null && pos.length >= 1) ? Std.parseFloat(Std.string(pos[0])) : 0;
				var py:Float = (pos != null && pos.length >= 2) ? Std.parseFloat(Std.string(pos[1])) : 0;
				var scX:Float = 1;
				var scY:Float = 1;
				if (p.scale != null)
				{
					if (Std.isOfType(p.scale, Array))
					{
						var sa:Array<Dynamic> = cast p.scale;
						if (sa.length >= 1) scX = Std.parseFloat(Std.string(sa[0]));
						if (sa.length >= 2) scY = Std.parseFloat(Std.string(sa[1])); else scY = scX;
					}
					else
					{
						scX = scY = Std.parseFloat(Std.string(p.scale));
					}
				}
				var scr:Array<Dynamic> = p.scroll;
				var srX:Float = (scr != null && scr.length >= 1) ? Std.parseFloat(Std.string(scr[0])) : 1;
				var srY:Float = (scr != null && scr.length >= 2) ? Std.parseFloat(Std.string(scr[1])) : 1;
				var zIdx:Int = p.zIndex != null ? Std.int(p.zIndex) : 10;
				var aa = (p.isPixel == true) ? false : true;
				var alpha:Float = (p.alpha != null) ? Std.parseFloat(Std.string(p.alpha)) : 1.0;
				var angle:Float = (p.angle != null) ? Std.parseFloat(Std.string(p.angle)) : 0.0;
				var fx = (p.flipX == true);
				var fy = (p.flipY == true);

				if (assetPath.startsWith('#'))
				{
					entries.push({
						z: zIdx,
						order: orderIdx++,
						obj: {
							type: 'square',
							name: name,
							x: px,
							y: py,
							scale: [scX, scY],
							scroll: [srX, srY],
							color: assetPath.substr(1),
							alpha: alpha,
							angle: angle,
							filters: 3
						}
					});
				}
				else if (assetPath.length > 0)
				{
					var anims:Array<Dynamic> = [];
					var firstAnim:String = null;
					var rawAnims:Array<Dynamic> = cast p.animations;
					if (rawAnims != null && rawAnims.length > 0)
					{
						for (a in rawAnims)
						{
							if (a == null || a.name == null) continue;
							var an = Std.string(a.name);
							if (firstAnim == null) firstAnim = an;
							anims.push({
								anim: an,
								name: a.prefix != null ? Std.string(a.prefix) : an,
								fps: a.frameRate != null ? Std.int(a.frameRate) : 24,
								loop: a.looped == true,
								indices: a.frameIndices != null ? a.frameIndices : [],
								offsets: a.offsets != null ? a.offsets : [0, 0]
							});
						}
					}
					var isAnim = anims.length > 0;
					var obj:Dynamic = {
						type: isAnim ? 'animatedSprite' : 'sprite',
						name: name,
						image: assetPath,
						x: px,
						y: py,
						scale: [scX, scY],
						scroll: [srX, srY],
						color: 'FFFFFF',
						alpha: alpha,
						angle: angle,
						flipX: fx,
						flipY: fy,
						antialiasing: aa,
						filters: 3
					};
					if (isAnim)
					{
						obj.animations = anims;
						obj.firstAnimation = p.startingAnimation != null ? Std.string(p.startingAnimation) : firstAnim;
					}
					if (p.blend != null) obj.blend = Std.string(p.blend);
					entries.push({z: zIdx, order: orderIdx++, obj: obj});
				}
			}
		}

		entries.sort((a, b) -> a.z != b.z ? (a.z - b.z) : (a.order - b.order));
		out.objects = [for (e in entries) e.obj];
		return out;
	}

	#if (sys && MODS_ALLOWED)
	static function resolveModRoot(sourceMod:String):String
	{
		var root:String = (sourceMod != null && sourceMod.trim().length > 0)
			? Paths.mods(sourceMod.trim() + '/')
			: Paths.mods('');
		root = root.replace('\\', '/');
		return FileSystem.exists(root) && FileSystem.isDirectory(root) ? root : null;
	}

	static function buildCaseInsensitiveImageIndex(modRoot:String):Map<String, String>
	{
		var map:Map<String, String> = new Map();
		for (sub in ['images', 'shared/images', 'preload/images'])
		{
			var imgRoot:String = modRoot + sub;
			if (!FileSystem.exists(imgRoot) || !FileSystem.isDirectory(imgRoot)) continue;
			scanImageDirRecursive(imgRoot, '', map);
		}
		return map;
	}

	static function scanImageDirRecursive(absDir:String, relPrefix:String, out:Map<String, String>)
	{
		var entries:Array<String> = null;
		try entries = FileSystem.readDirectory(absDir) catch (_:Dynamic) return;
		for (name in entries)
		{
			if (name.startsWith('.')) continue;
			var full = absDir + '/' + name;
			var rel:String = relPrefix.length > 0 ? (relPrefix + '/' + name) : name;
			if (FileSystem.isDirectory(full))
			{
				var lowDir = name.toLowerCase();
				if (lowDir == 'icons' || lowDir == 'characters' || lowDir == 'noteskins' || lowDir == 'note_splashes' || lowDir == 'loading' || lowDir == 'kadebars')
					continue;
				scanImageDirRecursive(full, rel, out);
			}
			else if (name.toLowerCase().endsWith('.png'))
			{
				var key = rel.substr(0, rel.length - 4);
				var lowKey = key.toLowerCase();
				if (!out.exists(lowKey))
					out.set(lowKey, key);
			}
		}
	}

	static function resolveImageKeyCase(rawKey:String, index:Map<String, String>):String
	{
		if (rawKey == null) return null;
		var clean = rawKey.trim().replace('\\', '/');
		if (clean.endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		if (clean.length == 0) return null;
		var low = clean.toLowerCase();
		if (index != null && index.exists(low))
			return index.get(low);
		return clean;
	}

	static function findFileCaseInsensitive(dir:String, fileName:String):String
	{
		if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return null;
		var targetLow = fileName.toLowerCase();
		try
		{
			for (f in FileSystem.readDirectory(dir))
				if (f.toLowerCase() == targetLow)
					return dir + '/' + f;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function validateModCharacter(charName:String, modRoot:String, fallback:String):String
	{
		if (charName == null || charName.trim().length == 0) return fallback;
		var c = charName.trim();
		if (modRoot != null)
		{
			if (findFileCaseInsensitive(modRoot + 'characters', c + '.json') != null)
				return c;
			if (findFileCaseInsensitive(modRoot + 'data/characters', c + '.json') != null)
				return c;
		}
		if (Paths.anyExists(Paths.getPath('characters/$c.json', TEXT, null, true)))
			return c;
		return fallback;
	}

	static function findSongUsingStage(modRoot:String, stageName:String):{songDirName:String, songDirPath:String, bf:String, dad:String, gf:String}
	{
		var dataDir = modRoot + 'data';
		if (!FileSystem.exists(dataDir) || !FileSystem.isDirectory(dataDir)) return null;
		var targetLow = stageName.trim().toLowerCase();
		var stageFieldRe:EReg = ~/"stage"\s*:\s*"([^"]+)"/i;
		var p1Re:EReg = ~/"player1"\s*:\s*"([^"]+)"/i;
		var p2Re:EReg = ~/"player2"\s*:\s*"([^"]+)"/i;
		var gfRe:EReg = ~/"(?:gfVersion|player3)"\s*:\s*"([^"]+)"/i;

		var dirs:Array<String> = null;
		try dirs = FileSystem.readDirectory(dataDir) catch (_:Dynamic) return null;
		for (sub in dirs)
		{
			if (sub.startsWith('.')) continue;
			var lowSub = sub.toLowerCase();
			if (lowSub == 'stages' || lowSub == 'characters' || lowSub == 'levels' || lowSub == 'songs') continue;
			var subPath = dataDir + '/' + sub;
			if (!FileSystem.isDirectory(subPath)) continue;
			var files:Array<String> = null;
			try files = FileSystem.readDirectory(subPath) catch (_:Dynamic) continue;
			for (f in files)
			{
				if (!f.toLowerCase().endsWith('.json')) continue;
				var fPath = subPath + '/' + f;
				try
				{
					var content = File.getContent(fPath);
					if (stageFieldRe.match(content))
					{
						var foundStage = stageFieldRe.matched(1).trim().toLowerCase();
						if (foundStage == targetLow)
						{
							return {
								songDirName: sub,
								songDirPath: subPath,
								bf: p1Re.match(content) ? p1Re.matched(1) : 'bf',
								dad: p2Re.match(content) ? p2Re.matched(1) : 'dad',
								gf: gfRe.match(content) ? gfRe.matched(1) : 'gf'
							};
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		return null;
	}

	static function parseLuaStageFile(filePath:String, imgIndex:Map<String, String>):{behind:Array<Dynamic>, front:Array<Dynamic>, hideGf:Null<Bool>}
	{
		var out = {behind: ([] : Array<Dynamic>), front: ([] : Array<Dynamic>), hideGf: (null : Null<Bool>)};
		var raw:String = null;
		try raw = File.getContent(filePath) catch (_:Dynamic) return out;
		if (raw == null || raw.trim().length == 0) return out;

		// only scan top-level and onCreate / onCreatePost bodies so countdown/step/update popups are ignored
		var lines:Array<String> = raw.replace('\r\n', '\n').split('\n');
		var inActiveFn = true;
		var spritesByTag:Map<String, ParsedLuaSprite> = new Map();
		var addOrder:Array<String> = [];

		var fnStartRe:EReg = ~/^\s*(?:local\s+)?function\s+([A-Za-z0-9_]+)\s*\(/;
		var makeSprRe:EReg = ~/makeLuaSprite\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]\s*(?:,\s*([+-]?\d+(?:\.\d+)?)\s*(?:,\s*([+-]?\d+(?:\.\d+)?))?)?/;
		var makeAnimRe:EReg = ~/makeAnimatedLuaSprite\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*(?:,\s*([+-]?\d+(?:\.\d+)?)\s*(?:,\s*([+-]?\d+(?:\.\d+)?))?)?/;
		var animPrefRe:EReg = ~/addAnimationByPrefix\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*(?:,\s*([+-]?\d+(?:\.\d+)?))?\s*(?:,\s*(true|false))?/;
		var scaleRe:EReg = ~/scaleObject\s*\(\s*['"]([^'"]+)['"]\s*,\s*([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)/;
		var scrollRe:EReg = ~/setScrollFactor\s*\(\s*['"]([^'"]+)['"]\s*,\s*([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)/;
		var camRe:EReg = ~/setObjectCamera\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/;
		var addRe:EReg = ~/addLuaSprite\s*\(\s*['"]([^'"]+)['"]\s*(?:,\s*(true|false))?/;
		var blendRe:EReg = ~/setBlendMode\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/;
		var propRe:EReg = ~/setProperty\s*\(\s*['"]([^'"]+)\.([A-Za-z0-9_]+)['"]\s*,\s*([^\)]+)\)/;

		for (rawLine in lines)
		{
			var line:String = rawLine;
			var commentIdx:Int = line.indexOf('--');
			if (commentIdx >= 0) line = line.substr(0, commentIdx);
			var trimLine = line.trim();
			if (trimLine.length == 0) continue;

			if (fnStartRe.match(trimLine))
			{
				var fnName = fnStartRe.matched(1).toLowerCase();
				inActiveFn = (fnName == 'oncreate' || fnName == 'oncreatepost');
				continue;
			}
			if (!inActiveFn) continue;

			if (makeSprRe.match(trimLine))
			{
				var tag:String = makeSprRe.matched(1);
				var img:String = makeSprRe.matched(2);
				var sx:Float = makeSprRe.matched(3) != null ? Std.parseFloat(makeSprRe.matched(3)) : 0;
				var sy:Float = makeSprRe.matched(4) != null ? Std.parseFloat(makeSprRe.matched(4)) : 0;
				if (!isIgnoredLuaImage(tag, img))
				{
					spritesByTag.set(tag, {
						tag: tag, image: img, x: sx, y: sy, isAnimated: false,
						scaleX: 1, scaleY: 1, scrollX: 1, scrollY: 1,
						alpha: 1, angle: 0, flipX: false, flipY: false, antialiasing: true,
						color: 'FFFFFF', blend: 'normal', inFront: false, added: false, isHud: false,
						animations: [], firstAnimation: null
					});
				}
			}
			else if (makeAnimRe.match(trimLine))
			{
				var tag:String = makeAnimRe.matched(1);
				var img:String = makeAnimRe.matched(2);
				var sx:Float = makeAnimRe.matched(3) != null ? Std.parseFloat(makeAnimRe.matched(3)) : 0;
				var sy:Float = makeAnimRe.matched(4) != null ? Std.parseFloat(makeAnimRe.matched(4)) : 0;
				if (!isIgnoredLuaImage(tag, img))
				{
					spritesByTag.set(tag, {
						tag: tag, image: img, x: sx, y: sy, isAnimated: true,
						scaleX: 1, scaleY: 1, scrollX: 1, scrollY: 1,
						alpha: 1, angle: 0, flipX: false, flipY: false, antialiasing: true,
						color: 'FFFFFF', blend: 'normal', inFront: false, added: false, isHud: false,
						animations: [], firstAnimation: null
					});
				}
			}
			else if (animPrefRe.match(trimLine))
			{
				var s = spritesByTag.get(animPrefRe.matched(1));
				if (s != null)
				{
					var an:String = animPrefRe.matched(2);
					var pref:String = animPrefRe.matched(3);
					var fps:Int = animPrefRe.matched(4) != null ? Std.int(Std.parseFloat(animPrefRe.matched(4))) : 24;
					var lp:Bool = animPrefRe.matched(5) != null ? (animPrefRe.matched(5) == 'true') : true;
					s.animations.push({anim: an, name: pref, fps: fps, loop: lp, indices: [], offsets: [0, 0]});
					if (s.firstAnimation == null) s.firstAnimation = an;
				}
			}
			else if (scaleRe.match(trimLine))
			{
				var s = spritesByTag.get(scaleRe.matched(1));
				if (s != null)
				{
					s.scaleX = Std.parseFloat(scaleRe.matched(2));
					s.scaleY = Std.parseFloat(scaleRe.matched(3));
				}
			}
			else if (scrollRe.match(trimLine))
			{
				var s = spritesByTag.get(scrollRe.matched(1));
				if (s != null)
				{
					s.scrollX = Std.parseFloat(scrollRe.matched(2));
					s.scrollY = Std.parseFloat(scrollRe.matched(3));
				}
			}
			else if (camRe.match(trimLine))
			{
				var s = spritesByTag.get(camRe.matched(1));
				var cName = camRe.matched(2).toLowerCase();
				if (s != null && (cName.contains('hud') || cName.contains('other')))
					s.isHud = true;
			}
			else if (blendRe.match(trimLine))
			{
				var s = spritesByTag.get(blendRe.matched(1));
				if (s != null) s.blend = blendRe.matched(2).trim().toLowerCase();
			}
			else if (addRe.match(trimLine))
			{
				var tag:String = addRe.matched(1);
				var s = spritesByTag.get(tag);
				if (s != null)
				{
					s.inFront = (addRe.matched(2) == 'true');
					if (!s.added)
					{
						s.added = true;
						addOrder.push(tag);
					}
				}
			}
			else if (propRe.match(trimLine))
			{
				var objName:String = propRe.matched(1);
				var fld = propRe.matched(2).toLowerCase();
				var val = propRe.matched(3).trim();
				if (objName == 'gf' && ((fld == 'visible' && val == 'false') || (fld == 'alpha' && Std.parseFloat(val) == 0)))
				{
					out.hideGf = true;
					continue;
				}
				var s = spritesByTag.get(objName);
				if (s != null)
				{
					switch (fld)
					{
						case 'alpha': var a = Std.parseFloat(val); if (!Math.isNaN(a)) s.alpha = a;
						case 'angle': var ang = Std.parseFloat(val); if (!Math.isNaN(ang)) s.angle = ang;
						case 'flipx': s.flipX = (val == 'true');
						case 'flipy': s.flipY = (val == 'true');
						case 'antialiasing': s.antialiasing = (val != 'false');
						case 'visible': if (val == 'false') s.alpha = 0;
						default:
					}
				}
			}
		}

		for (tag in addOrder)
		{
			var s = spritesByTag.get(tag);
			if (s == null || s.isHud || s.image == null || s.image.length == 0) continue;
			var lowImg = s.image.trim().replace('\\', '/').toLowerCase();
			if (lowImg.endsWith('.png')) lowImg = lowImg.substr(0, lowImg.length - 4);
			// only accept real existing stage image assets (filters out dynamic/HUD/missing dummy sprites)
			if (!imgIndex.exists(lowImg)) continue;
			var resolvedKey:String = imgIndex.get(lowImg);

			var obj:Dynamic = {
				type: s.isAnimated ? 'animatedSprite' : 'sprite',
				name: s.tag,
				image: resolvedKey,
				x: s.x,
				y: s.y,
				scale: [s.scaleX, s.scaleY],
				scroll: [s.scrollX, s.scrollY],
				color: s.color,
				alpha: s.alpha,
				angle: s.angle,
				flipX: s.flipX,
				flipY: s.flipY,
				antialiasing: s.antialiasing,
				filters: 3
			};
			if (s.blend != 'normal') obj.blend = s.blend;
			if (s.isAnimated)
			{
				obj.animations = s.animations;
				obj.firstAnimation = s.firstAnimation;
			}

			if (s.inFront) out.front.push(obj);
			else out.behind.push(obj);
		}

		return out;
	}

	static function isIgnoredLuaImage(tag:String, img:String):Bool
	{
		if (img == null || img.trim().length == 0) return true;
		var lowImg = img.toLowerCase();
		if (lowImg.startsWith('loading/') || lowImg.startsWith('kadebars/') || lowImg.startsWith('icons/'))
			return true;
		var lowTag:String = tag != null ? tag.toLowerCase() : '';
		if (lowTag == 'loadingbg' || lowTag == 'protip' || lowTag == 'funfact' || lowTag == 'black' || lowTag == 'gray' || lowTag == 'green')
			return true;
		if (lowImg == '3' || lowImg == 'ready' || lowImg == 'set' || lowImg == 'go')
			return true;
		return false;
	}
	#end
}
