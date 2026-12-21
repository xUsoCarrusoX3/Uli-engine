package backend.optimizer;

import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

enum abstract ModEcosystem(String) to String
{
	var PSYCH = 'Psych';
	var VSLICE = 'V-Slice';
	var CODENAME = 'Codename';
	var ASSET_PACK = 'Asset Pack';
}

enum abstract PngRole(String) to String
{
	var CHARACTER = 'character';
	var STAGE_JSON = 'stage_json';
	var PROTECTED = 'protected';
	var GENERAL = 'general';
}

typedef CharDefRef = {
	var kind:String; // 'psych_json' | 'vslice_json' | 'codename_xml'
	var defPath:String;
	var imageKey:String;
	var isPixel:Bool;
}

typedef StageObjRef = {
	var kind:String; // 'psych_stage_json'
	var defPath:String;
	var imageKey:String;
	var objName:String;
}

typedef PngAssetEntry = {
	var path:String;
	var relPath:String;
	var sizeBytes:Int;
	var width:Int;
	var height:Int;
	var colorType:Int;
	var role:PngRole;
	var hasSparrowXml:Bool;
	var sparrowXmlPath:String;
	var isAnimateAtlas:Bool;
	var scriptReferenced:Bool;
	var charRefs:Array<CharDefRef>;
	var stageRefs:Array<StageObjRef>;
}

typedef AudioAssetEntry = {
	var path:String;
	var relPath:String;
	var sizeBytes:Int;
	var isSong:Bool;
	var kbps:Float;
	var durationSec:Float;
}

typedef ModScanReport = {
	var modFolder:String;
	var modRoot:String;
	var ecosystem:ModEcosystem;
	var totalBytes:Float;
	var totalFiles:Int;
	var pngEntries:Array<PngAssetEntry>;
	var audioEntries:Array<AudioAssetEntry>;
	var videoCount:Int;
	var videoBytes:Float;
	var otherCount:Int;
	var otherBytes:Float;
	var imageTotalBytes:Float;
	var audioTotalBytes:Float;
	var charLinkedCount:Int;
	var estNormalSavedBytes:Float;
	var estExtremeSavedBytes:Float;
}

class ModAssetScanner
{
	static final VIDEO_EXTS:Array<String> = ['mp4', 'mov', 'webm', 'mkv', 'avi'];
	static final SCRIPT_EXTS:Array<String> = ['lua', 'hx', 'hxc', 'hscript', 'hsc'];

	public static function isNoteOrUiSpriteRel(relLow:String):Bool
	{
		if (relLow == null || relLow.length == 0) return false;
		if (relLow.contains('pixelui/') || relLow.contains('/pixel/')
			|| relLow.contains('noteskins/') || relLow.contains('notesplashes/')
			|| relLow.contains('game/notes/') || relLow.contains('notestyles/')
			|| relLow.contains('holdcover') || relLow.contains('note_hold')
			|| relLow.contains('note_assets') || relLow.contains('notesplash'))
			return true;
		// protect custom note/arrow/strum/splash sheets outside characters/ & stages/
		if (!relLow.contains('characters/') && !relLow.contains('stages/'))
		{
			var base:String = Path.withoutExtension(Path.withoutDirectory(relLow));
			if (base.contains('note') || base.contains('arrow') || base.contains('strum')
				|| base.contains('splash') || base.contains('receptor') || base.contains('alphabet'))
				return true;
		}
		return false;
	}

	public static function isShaderOrGradientAssetRel(relLow:String):Bool
	{
		if (relLow == null || relLow.length == 0) return false;
		if (relLow.contains('/shaders/') || relLow.contains('/luts/') || relLow.contains('/masks/') || relLow.contains('/overlays/'))
			return true;
		var base:String = Path.withoutExtension(Path.withoutDirectory(relLow));
		if (base == 'lut' || base.startsWith('lut_') || base.endsWith('_lut')
			|| base.contains('colorgrade') || base.contains('vignette') || base.contains('lightmap')
			|| base.contains('gradient') || base.contains('bloom') || base.contains('glow')
			|| base.contains('scanline') || base.contains('chromatic') || base.contains('grain')
			|| base.endsWith('_mask') || base == 'mask' || base.startsWith('mask_'))
			return true;
		return false;
	}

	public static function detectEcosystem(modRoot:String):ModEcosystem
	{
		if (FileSystem.exists('$modRoot/data/config/modpack.ini') || FileSystem.exists('$modRoot/content'))
			return CODENAME;
		if (FileSystem.exists('$modRoot/_polymod_meta.json'))
			return VSLICE;
		if (FileSystem.exists('$modRoot/pack.json') || FileSystem.exists('$modRoot/weeks') || FileSystem.exists('$modRoot/characters'))
			return PSYCH;
		return ASSET_PACK;
	}

	public static function quickFolderStats(dir:String):{bytes:Float, files:Int, latestMtime:Float}
	{
		var totalBytes:Float = 0;
		var totalFiles = 0;
		var latestMtime:Float = 0;
		inline function recordStatTime(path:String)
		{
			try
			{
				var st = FileSystem.stat(path);
				if (st.mtime != null)
				{
					var mt:Float = st.mtime.getTime();
					if (mt > latestMtime) latestMtime = mt;
				}
				if (st.ctime != null)
				{
					var ct:Float = st.ctime.getTime();
					if (ct > latestMtime) latestMtime = ct;
				}
			}
			catch (_:Dynamic) {}
		}
		function walk(cur:String)
		{
			if (!FileSystem.exists(cur) || !FileSystem.isDirectory(cur)) return;
			recordStatTime(cur);
			var items:Array<String> = try FileSystem.readDirectory(cur) catch (_:Dynamic) [];
			for (item in items)
			{
				if (item.startsWith('.')) continue;
				var full = cur + '/' + item;
				if (FileSystem.isDirectory(full))
					walk(full);
				else
				{
					totalFiles++;
					try
					{
						var st = FileSystem.stat(full);
						totalBytes += st.size;
						if (st.mtime != null)
						{
							var mt:Float = st.mtime.getTime();
							if (mt > latestMtime) latestMtime = mt;
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		walk(dir.replace('\\', '/'));
		return {bytes: totalBytes, files: totalFiles, latestMtime: latestMtime};
	}

	public static function scanMod(modFolder:String, modRoot:String, ?onProgress:String->Void):ModScanReport
	{
		var root = modRoot.replace('\\', '/');
		if (root.endsWith('/')) root = root.substr(0, root.length - 1);

		var ecosystem:ModEcosystem = detectEcosystem(root);
		var allFiles:Array<String> = [];

		function walk(cur:String)
		{
			if (!FileSystem.exists(cur) || !FileSystem.isDirectory(cur)) return;
			var items:Array<String> = try FileSystem.readDirectory(cur) catch (_:Dynamic) [];
			for (item in items)
			{
				if (item.startsWith('.') || item.endsWith('.bak_opt') || item.endsWith('.opt')) continue;
				var full = cur + '/' + item;
				if (FileSystem.isDirectory(full))
					walk(full);
				else
					allFiles.push(full);
			}
		}
		if (onProgress != null) onProgress('Listing mod files...');
		walk(root);

		var pngByRelLower:Map<String, String> = new Map();
		var pngByImageKeyLower:Map<String, Array<String>> = new Map();
		var pngByBaseLower:Map<String, Array<String>> = new Map();
		var scriptCorpusBuf = new StringBuf();

		for (f in allFiles)
		{
			var rel = f.substr(root.length + 1);
			var ext = Path.extension(rel).toLowerCase();
			if (ext == 'png')
			{
				var relLow = rel.toLowerCase();
				pngByRelLower.set(relLow, f);

				var imgMarkerIdx:Int = relLow.indexOf('images/');
				if (imgMarkerIdx >= 0)
				{
					var keyNoExt:String = Path.withoutExtension(relLow.substr(imgMarkerIdx + 7));
					if (!pngByImageKeyLower.exists(keyNoExt)) pngByImageKeyLower.set(keyNoExt, []);
					pngByImageKeyLower.get(keyNoExt).push(f);
				}

				var baseLow:String = Path.withoutExtension(Path.withoutDirectory(relLow));
				if (!pngByBaseLower.exists(baseLow)) pngByBaseLower.set(baseLow, []);
				pngByBaseLower.get(baseLow).push(f);
			}
			else if (SCRIPT_EXTS.contains(ext))
			{
				try
				{
					var txt = File.getContent(f);
					if (txt != null && txt.length > 0 && txt.length < 512 * 1024)
					{
						scriptCorpusBuf.add(txt.toLowerCase());
						scriptCorpusBuf.addChar('\n'.code);
					}
				}
				catch (_:Dynamic) {}
			}
		}
		var scriptCorpus:String = scriptCorpusBuf.toString();
		// only flag character scale scripting when a script actually MUTATES character scale
		// (ignoring read-only helpers like getProperty('dad.scale.x') in toggle Trail.lua)
		var hasGlobalCharScaleScript = scriptCorpus.length > 0 && (
			scriptCorpus.indexOf("scaleobject('dad") >= 0 || scriptCorpus.indexOf('scaleobject("dad') >= 0
			|| scriptCorpus.indexOf("scaleobject('boyfriend") >= 0 || scriptCorpus.indexOf('scaleobject("boyfriend') >= 0
			|| scriptCorpus.indexOf("scaleobject('bf") >= 0 || scriptCorpus.indexOf('scaleobject("bf') >= 0
			|| scriptCorpus.indexOf("scaleobject('gf") >= 0 || scriptCorpus.indexOf('scaleobject("gf') >= 0
			|| scriptCorpus.indexOf("setgraphicsize('dad") >= 0 || scriptCorpus.indexOf('setgraphicsize("dad') >= 0
			|| scriptCorpus.indexOf("setgraphicsize('boyfriend") >= 0 || scriptCorpus.indexOf('setgraphicsize("boyfriend') >= 0
			|| scriptCorpus.indexOf("setgraphicsize('gf") >= 0 || scriptCorpus.indexOf('setgraphicsize("gf') >= 0
			|| scriptCorpus.indexOf("setproperty('dad.scale") >= 0 || scriptCorpus.indexOf('setproperty("dad.scale') >= 0
			|| scriptCorpus.indexOf("setproperty('boyfriend.scale") >= 0 || scriptCorpus.indexOf('setproperty("boyfriend.scale') >= 0
			|| scriptCorpus.indexOf("setproperty('gf.scale") >= 0 || scriptCorpus.indexOf('setproperty("gf.scale') >= 0
			|| scriptCorpus.indexOf('dad.scale.set(') >= 0 || scriptCorpus.indexOf('boyfriend.scale.set(') >= 0 || scriptCorpus.indexOf('gf.scale.set(') >= 0
		);
		var hasShaderSamplerScript = scriptCorpus.length > 0 && scriptCorpus.indexOf('setshadersampler2d') >= 0;

		if (onProgress != null) onProgress('Indexing characters & stages...');
		var charRefsByPng:Map<String, Array<CharDefRef>> = new Map();
		var stageRefsByPng:Map<String, Array<StageObjRef>> = new Map();

		function resolvePngForKey(rawKey:String, isCodenameChar:Bool = false):Array<String>
		{
			if (rawKey == null || rawKey.trim().length == 0) return [];
			var k = rawKey.trim().replace('\\', '/').toLowerCase();
			var colon:Int = k.indexOf(':');
			if (colon >= 0) k = k.substr(colon + 1);
			if (k.startsWith('images/')) k = k.substr(7);
			if (k.endsWith('.png')) k = k.substr(0, k.length - 4);

			var hits:Array<String> = [];
			inline function tryKey(cand:String)
			{
				if (pngByImageKeyLower.exists(cand))
					for (p in pngByImageKeyLower.get(cand))
						if (!hits.contains(p)) hits.push(p);
			}
			tryKey(k);
			if (isCodenameChar && !k.startsWith('characters/'))
				tryKey('characters/' + k);
			if (hits.length == 0 && !k.startsWith('characters/'))
				tryKey('characters/' + k);
			return hits;
		}

		for (f in allFiles)
		{
			var rel = f.substr(root.length + 1);
			var relLow = rel.toLowerCase();
			var ext:String = Path.extension(relLow);

			// Psych or V-Slice character JSON
			if (ext == 'json' && (relLow.startsWith('characters/') || relLow.contains('/characters/')))
			{
				try
				{
					var raw = File.getContent(f);
					var obj:Dynamic = tjson.TJSON.parse(raw);
					if (obj != null)
					{
						if (Reflect.hasField(obj, 'image') && Std.isOfType(obj.image, String))
						{
							var imgKey:String = cast obj.image;
							var isPix = (obj.no_antialiasing == true) || imgKey.contains(',');
							for (pngPath in resolvePngForKey(imgKey, false))
							{
								if (!charRefsByPng.exists(pngPath)) charRefsByPng.set(pngPath, []);
								charRefsByPng.get(pngPath).push({kind: 'psych_json', defPath: f, imageKey: imgKey, isPixel: isPix});
							}
						}
						else if (Reflect.hasField(obj, 'assetPath') && Std.isOfType(obj.assetPath, String))
						{
							var assetKey:String = cast obj.assetPath;
							var isPix = (obj.isPixel == true);
							for (pngPath in resolvePngForKey(assetKey, false))
							{
								if (!charRefsByPng.exists(pngPath)) charRefsByPng.set(pngPath, []);
								charRefsByPng.get(pngPath).push({kind: 'vslice_json', defPath: f, imageKey: assetKey, isPixel: isPix});
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			// Codename character XML
			else if (ext == 'xml' && (relLow.startsWith('data/characters/') || relLow.contains('/data/characters/')))
			{
				try
				{
					var xml = Xml.parse(File.getContent(f)).firstElement();
					if (xml != null && xml.nodeName.toLowerCase() == 'character')
					{
						var sprKey:String = xml.exists('sprite') ? xml.get('sprite') : Path.withoutExtension(Path.withoutDirectory(f));
						var isPix = (xml.exists('antialiasing') && xml.get('antialiasing') == 'false');
						for (pngPath in resolvePngForKey(sprKey, true))
						{
							if (!charRefsByPng.exists(pngPath)) charRefsByPng.set(pngPath, []);
							charRefsByPng.get(pngPath).push({kind: 'codename_xml', defPath: f, imageKey: sprKey, isPixel: isPix});
						}
					}
				}
				catch (_:Dynamic) {}
			}
			// Psych stage JSON (for extreme mode safe stage-object scaling)
			else if (ext == 'json' && (relLow.startsWith('stages/') || relLow.contains('/stages/')))
			{
				try
				{
					var obj:Dynamic = tjson.TJSON.parse(File.getContent(f));
					if (obj != null && obj.objects != null && Std.isOfType(obj.objects, Array))
					{
						var objs:Array<Dynamic> = cast obj.objects;
						for (stObj in objs)
						{
							if (stObj == null || stObj.image == null || !Std.isOfType(stObj.image, String)) continue;
							if (stObj.type != 'sprite' && stObj.type != 'animatedSprite') continue;
							var imgKey:String = cast stObj.image;
							var oName:String = (stObj.name != null && Std.isOfType(stObj.name, String)) ? cast stObj.name : '';
							for (pngPath in resolvePngForKey(imgKey, false))
							{
								if (!stageRefsByPng.exists(pngPath)) stageRefsByPng.set(pngPath, []);
								stageRefsByPng.get(pngPath).push({kind: 'psych_stage_json', defPath: f, imageKey: imgKey, objName: oName});
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}

		// inventory pNGs, oGGs, videos, and others
		var pngEntries:Array<PngAssetEntry> = [];
		var audioEntries:Array<AudioAssetEntry> = [];
		var totalBytes:Float = 0;
		var imageTotalBytes:Float = 0;
		var audioTotalBytes:Float = 0;
		var videoCount = 0;
		var videoBytes:Float = 0;
		var otherCount = 0;
		var otherBytes:Float = 0;
		var charLinkedCount = 0;
		var estNormalSaved:Float = 0;
		var estExtremeSaved:Float = 0;

		var scanned = 0;
		for (f in allFiles)
		{
			scanned++;
			if (onProgress != null && (scanned % 40 == 0 || scanned == allFiles.length))
				onProgress('Analyzing assets ($scanned / ${allFiles.length})...');

			var rel = f.substr(root.length + 1);
			var relLow = rel.toLowerCase();
			var ext:String = Path.extension(relLow);
			var sz:Int = try FileSystem.stat(f).size catch (_:Dynamic) 0;
			totalBytes += sz;

			if (ext == 'png')
			{
				imageTotalBytes += sz;
				var dims = NativePngOptimizer.readPngDimensions(f);
				var w:Int = dims != null ? dims.w : 0;
				var h:Int = dims != null ? dims.h : 0;
				var ct:Int = dims != null ? dims.colorType : 6;

				var xmlPath = Path.withoutExtension(f) + '.xml';
				var hasXml = FileSystem.exists(xmlPath);
				var parentDir:String = Path.directory(f);
				var fnameLow:String = Path.withoutDirectory(relLow);
				var jsonSibling = Path.withoutExtension(f) + '.json';
				var isAnimAtlas = fnameLow.startsWith('spritemap')
					|| FileSystem.exists('$parentDir/Animation.json')
					|| (FileSystem.exists(jsonSibling) && !hasXml);

				var cRefs:Array<CharDefRef> = charRefsByPng.exists(f) ? charRefsByPng.get(f) : [];
				var sRefs:Array<StageObjRef> = stageRefsByPng.exists(f) ? stageRefsByPng.get(f) : [];

				var baseLow:String = Path.withoutExtension(Path.withoutDirectory(relLow));
				var imgSubKey = '';
				var imIdx:Int = relLow.indexOf('images/');
				if (imIdx >= 0) imgSubKey = Path.withoutExtension(relLow.substr(imIdx + 7));
				var scriptRef = false;
				if (scriptCorpus.length > 0)
				{
					if ((imgSubKey.length > 0 && scriptCorpus.indexOf(imgSubKey) >= 0)
						|| (baseLow.length >= 4 && scriptCorpus.indexOf(baseLow) >= 0))
						scriptRef = true;
					if (!scriptRef && cRefs.length > 0 && hasGlobalCharScaleScript)
						scriptRef = true;
					if (!scriptRef && sRefs.length > 0)
					{
						for (sr in sRefs)
						{
							if (sr.objName != null && sr.objName.length >= 3 && scriptCorpus.indexOf(sr.objName.toLowerCase()) >= 0)
							{
								scriptRef = true;
								break;
							}
						}
					}
				}

				var isPixelOrProtected = isNoteOrUiSpriteRel(relLow)
					|| isShaderOrGradientAssetRel(relLow)
					|| (scriptRef && hasShaderSamplerScript)
					|| relLow.contains('icons/')
					|| relLow == 'pack.png' || relLow == '_polymod_icon.png' || relLow == 'icon.png'
					|| Math.max(w, h) <= 512;
				for (cr in cRefs) if (cr.isPixel) isPixelOrProtected = true;

				var role:PngRole = if (isPixelOrProtected) PROTECTED
					else if (cRefs.length > 0) CHARACTER
					else if (sRefs.length > 0) STAGE_JSON
					else GENERAL;

				if (cRefs.length > 0) charLinkedCount++;

				// conservative space-savings estimator for pre-scan preview
				var isAlreadyIndexed = (ct == 3);
				if (!isAlreadyIndexed)
				{
					estNormalSaved += sz * 0.56;
					estExtremeSaved += sz * 0.66;
				}
				else if (w > 0 && h > 0 && sz > Math.max(16384.0, w * h * 0.24))
				{
					estNormalSaved += sz * 0.14;
					estExtremeSaved += sz * 0.18;
				}
				if (role == CHARACTER && hasXml && !scriptRef && Math.max(w, h) >= 3072)
					estNormalSaved += sz * (isAlreadyIndexed ? 0.35 : 0.14);
				else if (role == STAGE_JSON && !hasXml && !scriptRef && Math.max(w, h) >= 3072)
					estNormalSaved += sz * (isAlreadyIndexed ? 0.25 : 0.10);
				if ((role == CHARACTER || role == STAGE_JSON) && !scriptRef && Math.max(w, h) >= 2560)
					estExtremeSaved += sz * (isAlreadyIndexed ? 0.30 : 0.10);

				pngEntries.push({
					path: f,
					relPath: rel,
					sizeBytes: sz,
					width: w,
					height: h,
					colorType: ct,
					role: role,
					hasSparrowXml: hasXml,
					sparrowXmlPath: hasXml ? xmlPath : null,
					isAnimateAtlas: isAnimAtlas,
					scriptReferenced: scriptRef,
					charRefs: cRefs,
					stageRefs: sRefs
				});
			}
			else if (ext == 'ogg')
			{
				audioTotalBytes += sz;
				var isSong = relLow.startsWith('songs/') || relLow.contains('/songs/')
					|| Path.withoutDirectory(relLow).startsWith('inst') || Path.withoutDirectory(relLow).startsWith('voices');
				var meta = NativeVorbisEncoder.inspectOgg(f);
				var kbps:Float = meta != null ? meta.kbps : 0;
				var dur:Float = meta != null ? meta.durationSec : 0;

				var normSkip:Float = isSong ? 130.0 : 114.0;
				var normTarget:Float = isSong ? 128.0 : 110.0;
				if (kbps > normSkip)
					estNormalSaved += sz * Math.min(0.68, Math.max(0.0, 1.0 - (normTarget / kbps)));
				var extTarget:Float = isSong ? 140.0 : 116.0;
				if (kbps > extTarget + 10.0)
					estExtremeSaved += sz * Math.min(0.70, Math.max(0.0, 1.0 - (extTarget / kbps)));

				audioEntries.push({
					path: f,
					relPath: rel,
					sizeBytes: sz,
					isSong: isSong,
					kbps: kbps,
					durationSec: dur
				});
			}
			else if (VIDEO_EXTS.contains(ext))
			{
				videoCount++;
				videoBytes += sz;
			}
			else
			{
				otherCount++;
				otherBytes += sz;
			}
		}

		return {
			modFolder: modFolder,
			modRoot: root,
			ecosystem: ecosystem,
			totalBytes: totalBytes,
			totalFiles: allFiles.length,
			pngEntries: pngEntries,
			audioEntries: audioEntries,
			videoCount: videoCount,
			videoBytes: videoBytes,
			otherCount: otherCount,
			otherBytes: otherBytes,
			imageTotalBytes: imageTotalBytes,
			audioTotalBytes: audioTotalBytes,
			charLinkedCount: charLinkedCount,
			estNormalSavedBytes: estNormalSaved,
			estExtremeSavedBytes: estExtremeSaved
		};
	}
}
