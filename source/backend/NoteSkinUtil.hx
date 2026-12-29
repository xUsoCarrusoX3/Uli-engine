package backend;

import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import openfl.display.BitmapData;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef NoteSkinEntry = {
	var name:String;
	var modFolder:String; // '' for root mods/
	var pngPath:String;
	var xmlPath:String;
	var pixelPngPath:String;
	var pixelEndsPngPath:String;
	var isRawFullColor:Bool;
}

class NoteSkinUtil
{
	static var _entries:Array<NoteSkinEntry> = null;
	static var _entryMap:Map<String, NoteSkinEntry> = null;
	static var _graphicCache:Map<String, FlxGraphic> = new Map();
	static var _framesCache:Map<String, FlxAtlasFrames> = new Map();
	static var _lastModListSig:String = '';

	static final SKIP_DIRS:Array<String> = [
		'data', 'scripts', 'songs', 'characters', 'stages', 'weeks',
		'images', 'sounds', 'music', 'videos', 'fonts', 'shaders',
		'custom_events', 'custom_notetypes', 'shared', 'preload',
		'assets', 'source', 'alt', 'pixel', '_online_skins'
	];

	public static function clearCache()
	{
		_entries = null;
		_entryMap = null;
		_lastModListSig = '';
		for (k in _framesCache.keys()) _framesCache.remove(k);
		for (k => g in _graphicCache)
		{
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
			_graphicCache.remove(k);
		}
	}

	static function computeModListSig():String
	{
		#if (MODS_ALLOWED && sys)
		var enabled:Array<String> = [];
		try { enabled = Mods.parseList().enabled; } catch (_:Dynamic) {}
		return enabled.join('|');
		#else
		return '';
		#end
	}

	static function ensureScanned()
	{
		var sig:String = computeModListSig();
		if (_entries != null && _entryMap != null && sig == _lastModListSig) return;
		_lastModListSig = sig;
		_entries = [];
		_entryMap = new Map();

		#if (MODS_ALLOWED && sys)
		var enabledMods:Array<String> = [];
		try { enabledMods = Mods.parseList().enabled; } catch (_:Dynamic) {}
		var globalMods:Array<String> = Mods.getGlobalMods();

		function registerEntry(entry:NoteSkinEntry)
		{
			if (entry == null || entry.name == null) return;
			var key = entry.name.trim().toLowerCase();
			if (key.length == 0 || key == ClientPrefs.defaultData.noteSkin.toLowerCase()) return;
			if (_entryMap.exists(key)) return;
			_entryMap.set(key, entry);
			_entries.push(entry);
		}

		function scanListTxt(baseDir:String, modFolder:String)
		{
			var listPath = baseDir + 'images/noteSkins/list.txt';
			if (!FileSystem.exists(listPath) || FileSystem.isDirectory(listPath)) return;
			try
			{
				for (rawName in CoolUtil.coolTextFile(listPath))
				{
					var name:String = rawName != null ? rawName.trim() : '';
					if (name.length == 0) continue;
					var slug = name.toLowerCase().replace(' ', '_');
					var png = baseDir + 'images/noteSkins/NOTE_assets-' + slug + '.png';
					var xml = baseDir + 'images/noteSkins/NOTE_assets-' + slug + '.xml';
					var pixPng = baseDir + 'images/pixelUI/noteSkins/NOTE_assets-' + slug + '.png';
					var pixEnds = baseDir + 'images/pixelUI/noteSkins/NOTE_assets-' + slug + 'ENDS.png';
					if (!FileSystem.exists(pixEnds))
						pixEnds = baseDir + 'images/pixelUI/noteSkins/NOTE_assetsENDS-' + slug + '.png';
					if (FileSystem.exists(png) || FileSystem.exists(pixPng))
					{
						registerEntry({
							name: name,
							modFolder: modFolder,
							pngPath: FileSystem.exists(png) ? png : null,
							xmlPath: FileSystem.exists(xml) ? xml : null,
							pixelPngPath: FileSystem.exists(pixPng) ? pixPng : null,
							pixelEndsPngPath: FileSystem.exists(pixEnds) ? pixEnds : null,
							isRawFullColor: false
						});
					}
				}
			}
			catch (_:Dynamic) {}
		}

		function isContentMod(baseDir:String):Bool
		{
			return FileSystem.exists(baseDir + 'data')
				|| FileSystem.exists(baseDir + 'songs')
				|| FileSystem.exists(baseDir + 'weeks')
				|| FileSystem.exists(baseDir + 'stages');
		}

		function scanRawPack(baseDir:String, modFolder:String)
		{
			if (!FileSystem.exists(baseDir) || !FileSystem.isDirectory(baseDir)) return;
			// only auto-scan raw subfolders on pure skin packs
			if (isContentMod(baseDir)) return;
			try
			{
				var names:Array<String> = FileSystem.readDirectory(baseDir);
				names.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
				for (entry in names)
				{
					if (entry == null || entry.length == 0 || entry.startsWith('.')) continue;
					if (SKIP_DIRS.contains(entry.toLowerCase())) continue;
					var sub = baseDir + entry + '/';
					if (!FileSystem.isDirectory(sub)) continue;
					var png = sub + 'NOTE_assets.png';
					var xml = sub + 'NOTE_assets.xml';
					if (!FileSystem.exists(png) || !FileSystem.exists(xml)) continue;
					var pixPng = sub + 'Pixel/NOTE_assets.png';
					var pixEnds = sub + 'Pixel/NOTE_assetsENDS.png';
					if (!FileSystem.exists(pixPng)) pixPng = sub + 'pixel/NOTE_assets.png';
					if (!FileSystem.exists(pixEnds)) pixEnds = sub + 'pixel/NOTE_assetsENDS.png';
					registerEntry({
						name: entry,
						modFolder: modFolder,
						pngPath: png,
						xmlPath: xml,
						pixelPngPath: FileSystem.exists(pixPng) ? pixPng : null,
						pixelEndsPngPath: FileSystem.exists(pixEnds) ? pixEnds : null,
						isRawFullColor: true
					});
				}
			}
			catch (_:Dynamic) {}
		}

		// global mods first (standard list.txt)
		for (mod in globalMods)
		{
			if (mod == null || mod.length == 0) continue;
			var dir:String = Paths.mods(mod + '/');
			scanListTxt(dir, mod);
		}
		// root mods/ folder
		scanListTxt(Paths.mods(''), '');
		// enabled non-global mods that supply images/noteSkins/list.txt or pure raw noteskin packs
		for (mod in enabledMods)
		{
			if (mod == null || mod.length == 0) continue;
			var dir:String = Paths.mods(mod + '/');
			if (!globalMods.contains(mod))
				scanListTxt(dir, mod);
			if (!FileSystem.exists(dir + 'images/noteSkins/list.txt'))
				scanRawPack(dir, mod);
		}
		#end
	}

	public static function getNoteSkinNames():Array<String>
	{
		var out:Array<String> = [];
		// include shared/base noteSkins list first
		var baseList:Array<String> = Mods.mergeAllTextsNamed('images/noteSkins/list.txt');
		for (s in baseList)
		{
			var t:String = s != null ? s.trim() : '';
			if (t.length > 0 && t.toLowerCase() != ClientPrefs.defaultData.noteSkin.toLowerCase() && !out.contains(t))
				out.push(t);
		}
		ensureScanned();
		if (_entries != null)
		{
			for (e in _entries)
			{
				if (!out.contains(e.name))
					out.push(e.name);
			}
		}
		return out;
	}

	public static function getActiveEntry():NoteSkinEntry
	{
		var selected:String = ClientPrefs.data != null ? ClientPrefs.data.noteSkin : null;
		if (selected == null) return null;
		selected = selected.trim();
		if (selected.length == 0 || selected == ClientPrefs.defaultData.noteSkin) return null;
		ensureScanned();
		return _entryMap != null ? _entryMap.get(selected.toLowerCase()) : null;
	}

	public static function isCustomActive():Bool
	{
		return getActiveEntry() != null;
	}

	static function loadGraphicFromPath(absPath:String):FlxGraphic
	{
		#if sys
		if (absPath == null || absPath.length == 0 || !FileSystem.exists(absPath)) return null;
		var key = '__uli_ns__' + absPath.replace('\\', '/').toLowerCase();
		if (_graphicCache.exists(key))
		{
			var g:FlxGraphic = _graphicCache.get(key);
			if (g != null && g.bitmap != null) return g;
			_graphicCache.remove(key);
		}
		try
		{
			var bmp:BitmapData = BitmapData.fromFile(absPath);
			if (bmp == null) return null;
			var gfx:FlxGraphic = FlxGraphic.fromBitmapData(bmp, false, key, false);
			if (gfx != null)
			{
				gfx.persist = true;
				gfx.destroyOnNoUse = false;
				_graphicCache.set(key, gfx);
			}
			return gfx;
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function getActiveFrames(isPixel:Bool = false):{frames:FlxAtlasFrames, pixelGfx:FlxGraphic, isRawFullColor:Bool}
	{
		if (online.OnlineManager.isInMatch() && online.OnlineManager.matchHostColorlessNotes) return null;
		var entry:NoteSkinEntry = getActiveEntry();
		if (entry == null) return null;

		#if sys
		if (isPixel)
		{
			if (entry.pixelPngPath == null) return null;
			var pg:FlxGraphic = loadGraphicFromPath(entry.pixelPngPath);
			if (pg == null) return null;
			return {frames: null, pixelGfx: pg, isRawFullColor: entry.isRawFullColor};
		}

		if (entry.pngPath == null || entry.xmlPath == null) return null;
		if (!FileSystem.exists(entry.pngPath) || !FileSystem.exists(entry.xmlPath)) return null;
		var key = '__uli_nsf__' + entry.pngPath.replace('\\', '/').toLowerCase();
		if (_framesCache.exists(key))
		{
			var cached:FlxAtlasFrames = _framesCache.get(key);
			if (cached != null && cached.parent != null && cached.parent.bitmap != null)
				return {frames: cached, pixelGfx: null, isRawFullColor: entry.isRawFullColor};
			_framesCache.remove(key);
		}
		var gfx:FlxGraphic = loadGraphicFromPath(entry.pngPath);
		if (gfx == null) return null;
		try
		{
			var xml = File.getContent(entry.xmlPath);
			var atl:FlxAtlasFrames = FlxAtlasFrames.fromSparrow(gfx, xml);
			if (atl != null)
			{
				_framesCache.set(key, atl);
				return {frames: atl, pixelGfx: null, isRawFullColor: entry.isRawFullColor};
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function getActivePixelEndsGraphic():FlxGraphic
	{
		if (online.OnlineManager.isInMatch() && online.OnlineManager.matchHostColorlessNotes) return null;
		var entry:NoteSkinEntry = getActiveEntry();
		if (entry == null || entry.pixelEndsPngPath == null) return null;
		return loadGraphicFromPath(entry.pixelEndsPngPath);
	}
}
