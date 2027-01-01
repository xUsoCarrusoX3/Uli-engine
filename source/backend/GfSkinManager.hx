package backend;

using StringTools;

import haxe.Json;
import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import objects.Character;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef GfSkinMeta = {
	var name:String;
	var rootDir:String;
	var kind:String; // 'structured' | 'flat'
	var charId:String;
	var jsonPath:String;
}

class GfSkinManager
{
	public static inline final DEFAULT_SKIN:String = 'Default';

	static final VANILLA_GF_IDS:Array<String> = [
		'gf',
		'gf-car',
		'gf-christmas',
		'gf-pixel',
		'gf-tankmen',
		'nene',
		'nene-christmas',
		'nene-dark',
		'nene-pixel',
		'nene-tankmen'
	];

	public static function getGfSkinsDir():String
	{
		#if sys
		return mobile.StorageUtil.getModsDirectory() + 'gfSkins/';
		#else
		return '';
		#end
	}

	public static function ensureGfSkinsDir():String
	{
		var dir = getGfSkinsDir();
		#if sys
		if (dir.length > 0 && !FileSystem.exists(dir))
		{
			try { FileSystem.createDirectory(dir); } catch (_:Dynamic) {}
		}
		#end
		return dir;
	}

	public static function isSafeSkinName(name:String):Bool
	{
		if (name == null) return false;
		var s = StringTools.trim(name);
		if (s.length == 0 || s.length > 128) return false;
		if (s.indexOf('..') >= 0 || s.indexOf('/') >= 0 || s.indexOf('\\') >= 0) return false;
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c < 32 || c == 127) return false;
		}
		return true;
	}

	public static function isVanillaGf(gfCharId:String):Bool
	{
		if (gfCharId == null) return false;
		var low = StringTools.trim(gfCharId).toLowerCase();
		return VANILLA_GF_IDS.contains(low);
	}

	public static function listSkins():Array<String>
	{
		var out:Array<String> = [DEFAULT_SKIN];
		#if sys
		var dir = getGfSkinsDir();
		if (dir.length > 0 && FileSystem.exists(dir) && FileSystem.isDirectory(dir))
		{
			var found:Array<String> = [];
			try
			{
				for (entry in FileSystem.readDirectory(dir))
				{
					if (entry == null || entry.startsWith('.') || entry == DEFAULT_SKIN) continue;
					if (!isSafeSkinName(entry)) continue;
					var full = dir + entry;
					var isDir = false;
					try { isDir = FileSystem.isDirectory(full); } catch (_:Dynamic) { isDir = false; }
					if (!isDir) continue;
					if (findSkinMeta(entry) != null && !found.contains(entry))
						found.push(entry);
				}
			}
			catch (_:Dynamic) {}
			found.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
			for (f in found) out.push(f);
		}
		#end
		return out;
	}

	#if sys
	static function pickBestJson(files:Array<String>):String
	{
		var jsonFiles:Array<String> = [];
		for (f in files)
		{
			if (f != null && f.toLowerCase().endsWith('.json'))
				jsonFiles.push(f);
		}
		if (jsonFiles.length == 0) return null;
		jsonFiles.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
		for (f in jsonFiles)
		{
			if (f.toLowerCase() == 'gf.json') return f;
		}
		for (f in jsonFiles)
		{
			if (f.toLowerCase().indexOf('gf') >= 0) return f;
		}
		return jsonFiles[0];
	}

	static function isPsychCharacterJson(path:String):Bool
	{
		try
		{
			var parsed:Dynamic = Json.parse(File.getContent(path));
			if (parsed == null) return false;
			var hasImg = Reflect.hasField(parsed, 'image') && Reflect.field(parsed, 'image') != null && Std.string(Reflect.field(parsed, 'image')).length > 0;
			var hasAnims = Reflect.hasField(parsed, 'animations') && Std.isOfType(Reflect.field(parsed, 'animations'), Array);
			return hasImg && hasAnims;
		}
		catch (_:Dynamic) {}
		return false;
	}
	#end

	public static function findSkinMeta(skinName:String):GfSkinMeta
	{
		if (skinName == null || skinName == DEFAULT_SKIN || !isSafeSkinName(skinName)) return null;
		#if sys
		var rootDir = getGfSkinsDir() + skinName;
		try
		{
			if (!FileSystem.exists(rootDir) || !FileSystem.isDirectory(rootDir)) return null;

			// 1. Structured layout: mods/gfSkins/<name>/characters/*.json + images/characters/...
			var charsDir = rootDir + '/characters';
			if (FileSystem.exists(charsDir) && FileSystem.isDirectory(charsDir))
			{
				var cFiles = FileSystem.readDirectory(charsDir);
				var cands:Array<String> = [];
				for (f in cFiles)
				{
					if (f != null && f.toLowerCase().endsWith('.json') && isPsychCharacterJson(charsDir + '/' + f))
						cands.push(f);
				}
				var best = pickBestJson(cands);
				if (best != null)
				{
					return {
						name: skinName,
						rootDir: rootDir,
						kind: 'structured',
						charId: best.substr(0, best.length - 5),
						jsonPath: charsDir + '/' + best
					};
				}
			}

			// 2. Flat layout: mods/gfSkins/<name>/<char>.json + <sheet>.png/.xml
			var rFiles = FileSystem.readDirectory(rootDir);
			var flatCands:Array<String> = [];
			for (f in rFiles)
			{
				if (f != null && f.toLowerCase().endsWith('.json') && isPsychCharacterJson(rootDir + '/' + f))
					flatCands.push(f);
			}
			var bestFlat = pickBestJson(flatCands);
			if (bestFlat != null)
			{
				return {
					name: skinName,
					rootDir: rootDir,
					kind: 'flat',
					charId: bestFlat.substr(0, bestFlat.length - 5),
					jsonPath: rootDir + '/' + bestFlat
				};
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	#if sys
	static function resolveFlatAsset(rootDir:String, rawImage:String, ext:String):String
	{
		var clean = StringTools.trim(rawImage).replace('\\', '/');
		while (clean.startsWith('/')) clean = clean.substr(1);
		var slash = clean.lastIndexOf('/');
		var base = (slash >= 0) ? clean.substr(slash + 1) : clean;
		var cands:Array<String> = [
			rootDir + '/' + clean + ext,
			rootDir + '/images/' + clean + ext,
			rootDir + '/' + base + ext,
			rootDir + '/images/characters/' + base + ext
		];
		for (p in cands)
		{
			if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
				return p;
		}
		return null;
	}

	static function loadFlatGraphic(skinName:String, pngPath:String):FlxGraphic
	{
		var key = '__gfskin__::' + skinName + '::' + pngPath;
		var existing = FlxG.bitmap.get(key);
		if (Paths.isGraphicValid(existing))
			return existing;
		try
		{
			var bmp = openfl.display.BitmapData.fromFile(pngPath);
			if (bmp == null) return null;
			var g = FlxG.bitmap.add(bmp, false, key);
			if (g != null)
			{
				g.persist = false;
				g.destroyOnNoUse = true;
			}
			return g;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function spawnFlatCharacter(meta:GfSkinMeta, x:Float, y:Float):Character
	{
		var json:Dynamic = null;
		try { json = Json.parse(File.getContent(meta.jsonPath)); } catch (_:Dynamic) { return null; }
		if (json == null || json.image == null) return null;

		var imgNames:Array<String> = Std.string(json.image).split(',');
		var atlasFrames:FlxAtlasFrames = null;
		for (rawPart in imgNames)
		{
			var part = StringTools.trim(rawPart);
			if (part.length == 0) continue;
			var pngPath = resolveFlatAsset(meta.rootDir, part, '.png');
			var xmlPath = resolveFlatAsset(meta.rootDir, part, '.xml');
			if (pngPath == null || xmlPath == null) continue;
			var g = loadFlatGraphic(meta.name, pngPath);
			if (g == null) continue;
			var xmlText:String = null;
			try { xmlText = File.getContent(xmlPath); } catch (_:Dynamic) { xmlText = null; }
			if (xmlText == null || xmlText.length == 0) continue;
			var sp = FlxAtlasFrames.fromSparrow(g, xmlText);
			if (sp == null) continue;
			if (atlasFrames == null) atlasFrames = sp;
			else atlasFrames.addAtlas(sp);
		}
		if (atlasFrames == null) return null;

		var ch = new Character(x, y, 'gf', false, true);
		ch.isStub = false;
		ch.skipDance = false;
		ch.active = true;
		ch.visible = true;
		ch.curCharacter = meta.charId;
		ch.isVSliceChar = false;
		ch.frames = atlasFrames;
		ch.imageFile = Std.string(json.image);

		var jsonScaleVal:Float = (json.scale != null) ? Std.parseFloat(Std.string(json.scale)) : 1.0;
		if (Math.isNaN(jsonScaleVal) || jsonScaleVal <= 0) jsonScaleVal = 1.0;
		ch.jsonScale = jsonScaleVal;
		ch.scale.set(jsonScaleVal, jsonScaleVal);
		ch.updateHitbox();

		ch.positionArray = (json.position != null && Std.isOfType(json.position, Array)) ? cast json.position : [0, 0];
		ch.cameraPosition = (json.camera_position != null && Std.isOfType(json.camera_position, Array)) ? cast json.camera_position : [0, 0];
		ch.healthIcon = (json.healthicon != null) ? Std.string(json.healthicon) : 'gf';
		ch.singDuration = (json.sing_duration != null) ? Std.parseFloat(Std.string(json.sing_duration)) : 4.0;
		if (Math.isNaN(ch.singDuration) || ch.singDuration <= 0) ch.singDuration = 4.0;
		ch.originalFlipX = (json.flip_x == true);
		ch.flipX = ch.originalFlipX;
		ch.healthColorArray = (json.healthbar_colors != null && Std.isOfType(json.healthbar_colors, Array) && json.healthbar_colors.length > 2)
			? cast json.healthbar_colors : [165, 0, 77];
		ch.vocalsFile = (json.vocals_file != null) ? Std.string(json.vocals_file) : '';
		ch.noAntialiasing = (json.no_antialiasing == true);
		ch.antialiasing = ClientPrefs.data.antialiasing ? !ch.noAntialiasing : false;

		ch.animationsArray = (json.animations != null && Std.isOfType(json.animations, Array)) ? cast json.animations : [];
		ch.animOffsets.clear();
		for (anim in ch.animationsArray)
		{
			if (anim == null || anim.anim == null || anim.name == null) continue;
			var animAnim:String = '' + anim.anim;
			var animName:String = '' + anim.name;
			var animFps:Int = (anim.fps > 0) ? anim.fps : 24;
			var animLoop:Bool = (anim.loop == true);
			var animIndices:Array<Int> = (anim.indices != null && Std.isOfType(anim.indices, Array)) ? cast anim.indices : null;
			if (animIndices != null && animIndices.length > 0)
				ch.animation.addByIndices(animAnim, animName, animIndices, '', animFps, animLoop);
			else
				ch.animation.addByPrefix(animAnim, animName, animFps, animLoop);

			if (anim.offsets != null && anim.offsets.length >= 2)
				ch.addOffset(animAnim, anim.offsets[0], anim.offsets[1]);
			else
				ch.addOffset(animAnim, 0, 0);
		}

		ch.recalculateDanceIdle();
		if (ch.hasAnimation('danceLeft') && ch.hasAnimation('danceRight'))
			ch.playAnim('danceRight', true);
		else if (ch.hasAnimation('idle'))
			ch.playAnim('idle', true);
		ch.dance(true);
		return ch;
	}
	#end

	public static function spawnGfSkin(skinName:String, x:Float = 0, y:Float = 0):Character
	{
		if (skinName == null || skinName.length == 0 || skinName == DEFAULT_SKIN) return null;
		#if sys
		var meta = findSkinMeta(skinName);
		if (meta == null) return null;
		if (meta.kind == 'flat')
			return spawnFlatCharacter(meta, x, y);

		var prevBypass = Paths.bypassMods;
		var prevModDir = Mods.currentModDirectory;
		var prevCacheRoot = Mods.onlineModCacheRoot;
		var prevStrict = Mods.onlineStrictCacheOnly;
		var prevAllowed = Mods.onlineManifestAllowed;
		var prevVsForce = VSliceModCompat.onlineForceActive;
		Mods.onlineManifestAllowed = null;
		var ch:Character = null;
		try
		{
			Paths.bypassMods = false;
			Mods.currentModDirectory = '';
			Mods.onlineModCacheRoot = meta.rootDir + '/';
			Mods.onlineStrictCacheOnly = false;
			VSliceModCompat.onlineForceActive = false;
			ch = new Character(x, y, meta.charId, false);
			if (ch != null && ch.missingCharacter)
			{
				ch.destroy();
				ch = null;
			}
		}
		catch (_:Dynamic)
		{
			if (ch != null)
			{
				try { ch.destroy(); } catch (_:Dynamic) {}
				ch = null;
			}
		}
		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevModDir;
		Mods.onlineModCacheRoot = prevCacheRoot;
		Mods.onlineStrictCacheOnly = prevStrict;
		Mods.onlineManifestAllowed = prevAllowed;
		VSliceModCompat.onlineForceActive = prevVsForce;
		return ch;
		#else
		return null;
		#end
	}
}
