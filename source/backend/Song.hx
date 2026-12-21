package backend;

import haxe.Json;
import lime.utils.Assets;

import objects.Note;

typedef SwagSong =
{
	var song:String;
	var notes:Array<SwagSection>;
	var events:Array<Dynamic>;
	var bpm:Float;
	var needsVoices:Bool;
	var speed:Float;
	var offset:Float;

	var player1:String;
	var player2:String;
	var gfVersion:String;
	var stage:String;
	var format:String;

	@:optional var gameOverChar:String;
	@:optional var gameOverSound:String;
	@:optional var gameOverLoop:String;
	@:optional var gameOverEnd:String;
	
	@:optional var disableNoteRGB:Bool;

	@:optional var arrowSkin:String;
	@:optional var splashSkin:String;
	@:optional var mania:Null<Int>;
	@:optional var keyCount:Null<Int>;
}

typedef SwagSection =
{
	var sectionNotes:Array<Dynamic>;
	var sectionBeats:Float;
	var mustHitSection:Bool;
	@:optional var altAnim:Bool;
	@:optional var gfSection:Bool;
	@:optional var gfCamera:Bool;
	@:optional var bpm:Float;
	@:optional var changeBPM:Bool;
}

class Song
{
	public var song:String;
	public var notes:Array<SwagSection>;
	public var events:Array<Dynamic>;
	public var bpm:Float;
	public var needsVoices:Bool = true;
	public var arrowSkin:String;
	public var splashSkin:String;
	public var gameOverChar:String;
	public var gameOverSound:String;
	public var gameOverLoop:String;
	public var gameOverEnd:String;
	public var disableNoteRGB:Bool = false;
	public var speed:Float = 1;
	public var stage:String;
	public var player1:String = 'bf';
	public var player2:String = 'dad';
	public var gfVersion:String = 'gf';
	public var mania:Int = 3;
	public var format:String = 'psych_v1';

	public static function convert(songJson:Dynamic) // Convert old charts to psych_v1 format
	{
		songJson.mania = ManiaUtil.resolveManiaFromJson(songJson);
		var cols:Int = songJson.mania + 1;

		if(songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			if(Reflect.hasField(songJson, 'player3')) Reflect.deleteField(songJson, 'player3');
		}

		if(songJson.events == null)
		{
			songJson.events = [];
			for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while(i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if(note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else i++;
				}
			}
		}

		var sectionsData:Array<SwagSection> = songJson.notes;
		if(sectionsData == null) return;

		for (section in sectionsData)
		{
			var beats:Null<Float> = cast section.sectionBeats;
			if (beats == null || Math.isNaN(beats))
			{
				section.sectionBeats = 4;
				if(Reflect.hasField(section, 'lengthInSteps')) Reflect.deleteField(section, 'lengthInSteps');
			}

			for (note in section.sectionNotes)
			{
				var gottaHitNote:Bool = (note[1] < cols) ? section.mustHitSection : !section.mustHitSection;
				note[1] = (Std.int(note[1]) % cols) + (gottaHitNote ? 0 : cols);

				if(!Std.isOfType(note[3], String))
					note[3] = Note.defaultNoteTypes[note[3]]; //compatibility with Week 7 and 0.1-0.3 psych charts
			}
		}
	}

	public static var chartPath:String;
	public static var loadedSongName:String;
	public static function loadFromJson(jsonInput:String, ?folder:String):SwagSong
	{
		if(folder == null) folder = jsonInput;
		PlayState.SONG = getChart(jsonInput, folder);
		loadedSongName = folder;
		chartPath = _lastPath;
		#if windows
		// prevent any saving errors by fixing the path on Windows (being the only OS to ever use backslashes instead of forward slashes for paths)
		if (chartPath != null)
			chartPath = chartPath.replace('/', '\\');
		#end
		if (PlayState.SONG != null)
			StageData.loadDirectory(PlayState.SONG);
		else
			StageData.forceNextDirectory = '';
		return PlayState.SONG;
	}

	static var _lastPath:String;
	public static function getChart(jsonInput:String, ?folder:String):SwagSong
	{
		if(folder == null) folder = jsonInput;
		var rawData:String = null;
		
		var formattedFolder = Paths.formatToSongPath(folder);
		var formattedSong = Paths.formatToSongPath(jsonInput);
		var isAuxChart = (formattedSong == 'events' || formattedSong.startsWith('events-') || formattedSong == 'picospeaker');
		var activeVt:String = (!isAuxChart && VSliceModCompat.activeVoiceTrack != null) ? VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		if (activeVt == 'default') activeVt = '';

		// if an active V-Slice voice track overlay mod provides this variation, load it directly
		if (!isAuxChart && activeVt.length > 0 && VSliceModCompat.isActive()
			&& (VSliceModCompat.activeVoiceTrackOverlayMod.length > 0 || (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && (VSliceModCompat.hasVSliceLevels(Mods.currentModDirectory) || VSliceModCompat.isVSliceOnlyMod(Mods.currentModDirectory)))))
		{
			var vtPathBox = {path: _lastPath};
			var vtSong:SwagSong = VSliceModCompat.tryLoadSongChart(jsonInput, folder, vtPathBox);
			if (vtSong != null)
			{
				_lastPath = vtPathBox.path;
				return vtSong;
			}
		}

		// if a built-in variation voice track is active (e.g. pico mix
		if (!isAuxChart && activeVt.length > 0)
		{
			var diffTail = '';
			if (formattedSong.startsWith(formattedFolder + '-') && formattedSong.length > formattedFolder.length + 1)
				diffTail = formattedSong.substr(formattedFolder.length + 1);
			var vtCands:Array<String> = [];
			if (diffTail.length > 0 && diffTail != 'normal')
				vtCands.push('$formattedFolder-$activeVt-$diffTail');
			vtCands.push('$formattedFolder-$activeVt');
			if (diffTail == 'normal')
				vtCands.push('$formattedFolder-$activeVt-normal');
			vtCands.push('$formattedFolder-$activeVt-hard');
			for (vc in vtCands)
			{
				var vp:String = Paths.json('$formattedFolder/$vc');
				#if MODS_ALLOWED
				if (FileSystem.exists(vp))
				{
					_lastPath = vp;
					rawData = File.getContent(vp);
					break;
				}
				#end
				if (Assets.exists(vp))
				{
					_lastPath = vp;
					rawData = Assets.getText(vp);
					break;
				}
			}
		}

		if (rawData == null)
		{
			_lastPath = Paths.json('$formattedFolder/$formattedSong');

			#if MODS_ALLOWED
			if(FileSystem.exists(_lastPath))
				rawData = File.getContent(_lastPath);
			else
			#end
			if(Assets.exists(_lastPath))
				rawData = Assets.getText(_lastPath);
		}

		if(rawData == null && !isAuxChart)
		{
			for (fallback in ['$formattedFolder-hard', formattedFolder, '$formattedFolder-normal', '$formattedFolder-easy'])
			{
				if (fallback == formattedSong) continue;
				var fbPath:String = Paths.json('$formattedFolder/$fallback');
				#if MODS_ALLOWED
				if(FileSystem.exists(fbPath))
				{
					_lastPath = fbPath;
					rawData = File.getContent(fbPath);
					break;
				}
				#end
				if(Assets.exists(fbPath))
				{
					_lastPath = fbPath;
					rawData = Assets.getText(fbPath);
					break;
				}
			}

			#if MODS_ALLOWED
			// fallback for Psych 0.6.3 dotted/punctuated song folders
			if (rawData == null)
			{
				var dataRoot:String = Paths.modFolders('data');
				if (dataRoot != null && FileSystem.exists(dataRoot) && FileSystem.isDirectory(dataRoot))
				{
					try
					{
						var diffSuffix:String = formattedSong.startsWith(formattedFolder) ? formattedSong.substr(formattedFolder.length) : '';
						for (dirEnt in FileSystem.readDirectory(dataRoot))
						{
							if (Paths.formatToSongPath(dirEnt) != formattedFolder) continue;
							var dirAbs = dataRoot + '/' + dirEnt;
							if (!FileSystem.isDirectory(dirAbs)) continue;
							var dirLow = dirEnt.toLowerCase();
							var tryNames:Array<String> = [];
							if (diffSuffix.length > 0)
							{
								tryNames.push('$dirEnt$diffSuffix.json');
								tryNames.push('$dirLow$diffSuffix.json');
							}
							tryNames.push('$dirEnt.json');
							tryNames.push('$dirLow.json');
							tryNames.push('$dirEnt-hard.json');
							tryNames.push('$dirLow-hard.json');
							for (tn in tryNames)
							{
								var candAbs = dirAbs + '/' + tn;
								if (FileSystem.exists(candAbs) && !FileSystem.isDirectory(candAbs))
								{
									_lastPath = candAbs;
									rawData = File.getContent(candAbs);
									break;
								}
							}
							if (rawData == null)
							{
								for (entry in FileSystem.readDirectory(dirAbs))
								{
									var low = entry.toLowerCase();
									if (!low.endsWith('.json')) continue;
									if (low == 'events.json' || low.startsWith('events-') || low == 'picospeaker.json'
										|| low.startsWith('dialogue') || low.startsWith('metadata') || low.endsWith('-metadata.json'))
										continue;
									var fullCand = dirAbs + '/' + entry;
									if (!FileSystem.isDirectory(fullCand))
									{
										_lastPath = fullCand;
										rawData = File.getContent(fullCand);
										break;
									}
								}
							}
							if (rawData != null) break;
						}
					}
					catch (_:Dynamic) {}
				}
			}

			// Last-resort disk scan inside data/<folder>/ for single-difficulty or custom-named charts
			if (rawData == null)
			{
				var folderPath:String = Paths.modFolders('data/$formattedFolder');
				if (folderPath != null && FileSystem.exists(folderPath) && FileSystem.isDirectory(folderPath))
				{
					try
					{
						for (entry in FileSystem.readDirectory(folderPath))
						{
							var low = entry.toLowerCase();
							if (!low.endsWith('.json')) continue;
							if (low == 'events.json' || low.startsWith('events-') || low == 'picospeaker.json'
								|| low.startsWith('dialogue') || low.startsWith('metadata') || low.endsWith('-metadata.json'))
								continue;
							var fullCand = folderPath + '/' + entry;
							if (!FileSystem.isDirectory(fullCand))
							{
								_lastPath = fullCand;
								rawData = File.getContent(fullCand);
								break;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			#end
		}

		if (rawData == null && !isAuxChart && VSliceModCompat.isActive())
		{
			var pathBox = {path: _lastPath};
			var vsSong:SwagSong = VSliceModCompat.tryLoadSongChart(jsonInput, folder, pathBox);
			if (vsSong != null)
			{
				_lastPath = pathBox.path;
				return vsSong;
			}
		}
		else if (rawData != null && !isAuxChart)
		{
			VSliceModCompat.clearActiveSongContext();
			if (activeVt.length > 0)
				VSliceModCompat.activeSongVariation = activeVt;
		}

		return rawData != null ? parseJSON(rawData, jsonInput) : null;
	}

	public static function parseJSON(rawData:String, ?nameForError:String = null, ?convertTo:String = 'psych_v1'):SwagSong
	{
		if (rawData != null && rawData.length > 0)
			rawData = CoolUtil.stripBom(rawData).trim();
		var songJson:SwagSong = cast Json.parse(rawData);
		if(Reflect.hasField(songJson, 'song'))
		{
			var subSong:SwagSong = Reflect.field(songJson, 'song');
			if(subSong != null && Type.typeof(subSong) == TObject)
				songJson = subSong;
		}

		songJson.mania = ManiaUtil.resolveManiaFromJson(songJson);

		if(convertTo != null && convertTo.length > 0)
		{
			var fmt:String = songJson.format;
			if(fmt == null) fmt = songJson.format = 'unknown';

			switch(convertTo)
			{
				case 'psych_v1':
					if(!fmt.startsWith('psych_v1')) //Convert to Psych 1.0 format
					{
						trace('converting chart $nameForError with format $fmt to psych_v1 format...');
						songJson.format = 'psych_v1_convert';
						convert(songJson);
					}
			}
		}
		return songJson;
	}

	public static function inferContextFromChartPath(chartPath:String):{modDir:String, songSlug:String}
	{
		var out = {modDir: null, songSlug: null};
		if (chartPath == null || chartPath.length == 0) return out;
		var norm = chartPath.replace('\\', '/');
		var parts:Array<String> = norm.split('/');
		for (i in 0...parts.length)
		{
			var low = parts[i].toLowerCase();
			if (low == 'mods' && i + 1 < parts.length && parts[i + 1].length > 0)
			{
				var candidateMod:String = parts[i + 1];
				if (candidateMod.toLowerCase() != 'data' && candidateMod.toLowerCase() != 'songs')
					out.modDir = candidateMod;
			}
			else if (low == 'data' && i + 1 < parts.length && parts[i + 1].length > 0)
			{
				if (parts[i + 1].toLowerCase() == 'songs' && i + 2 < parts.length)
					out.songSlug = parts[i + 2];
				else if (i + 2 < parts.length)
					out.songSlug = parts[i + 1];
			}
		}
		return out;
	}

	public static function resolveEditorInst(songTitle:String, ?songSlug:String = null, ?diffName:String = 'normal', ?fallbackMod:String = null):openfl.media.Sound
	{
		var slugs:Array<String> = [];
		inline function addSlug(s:String)
		{
			if (s != null && s.trim().length > 0 && !slugs.contains(s))
				slugs.push(s);
		}
		addSlug(songTitle);
		addSlug(songSlug);
		addSlug(loadedSongName);
		if (VSliceModCompat.activeSongSlug != null && VSliceModCompat.activeSongSlug.length > 0)
			addSlug(VSliceModCompat.activeSongSlug);

		function tryUnderCurrentMod():openfl.media.Sound
		{
			for (s in slugs)
			{
				try
				{
					var snd = Paths.instForDifficulty(s, diffName);
					if (snd != null) return snd;
				}
				catch (_:Dynamic) {}
			}
			if (VSliceModCompat.isActive())
			{
				for (s in slugs)
				{
					try
					{
						var vsSnd = VSliceModCompat.resolveAudio(Paths.formatToSongPath(s), true, null, diffName);
						if (vsSnd != null) return vsSnd;
					}
					catch (_:Dynamic) {}
				}
			}
			for (s in slugs)
			{
				try
				{
					var snd = Paths.inst(s);
					if (snd != null) return snd;
				}
				catch (_:Dynamic) {}
			}
			return null;
		}

		var res:openfl.media.Sound = tryUnderCurrentMod();
		#if MODS_ALLOWED
		if (res == null && fallbackMod != null && fallbackMod.length > 0 && fallbackMod != Mods.currentModDirectory)
		{
			var prevMod:String = Mods.currentModDirectory;
			Mods.currentModDirectory = fallbackMod;
			res = tryUnderCurrentMod();
			Mods.currentModDirectory = prevMod;
		}
		if (res == null && Mods.currentModDirectory != '')
		{
			var prevMod:String = Mods.currentModDirectory;
			Mods.currentModDirectory = '';
			res = tryUnderCurrentMod();
			Mods.currentModDirectory = prevMod;
		}
		#end
		return res;
	}

	public static function resolveEditorVoices(songTitle:String, postfix:String, ?songSlug:String = null, ?diffName:String = 'normal', allowPlainFallback:Bool = true, ?fallbackMod:String = null):openfl.media.Sound
	{
		var slugs:Array<String> = [];
		inline function addSlug(s:String)
		{
			if (s != null && s.trim().length > 0 && !slugs.contains(s))
				slugs.push(s);
		}
		addSlug(songTitle);
		addSlug(songSlug);
		addSlug(loadedSongName);
		if (VSliceModCompat.activeSongSlug != null && VSliceModCompat.activeSongSlug.length > 0)
			addSlug(VSliceModCompat.activeSongSlug);

		function tryUnderCurrentMod():openfl.media.Sound
		{
			for (s in slugs)
			{
				try
				{
					var snd = Paths.voicesForDifficulty(s, postfix, diffName);
					if (snd == null && allowPlainFallback)
						snd = Paths.voicesForDifficulty(s, null, diffName);
					if (snd != null) return snd;
				}
				catch (_:Dynamic) {}
			}
			if (VSliceModCompat.isActive())
			{
				for (s in slugs)
				{
					try
					{
						var vsSnd = VSliceModCompat.resolveAudio(Paths.formatToSongPath(s), false, postfix, diffName);
						if (vsSnd == null && allowPlainFallback)
							vsSnd = VSliceModCompat.resolveAudio(Paths.formatToSongPath(s), false, null, diffName);
						if (vsSnd != null) return vsSnd;
					}
					catch (_:Dynamic) {}
				}
			}
			if (allowPlainFallback)
			{
				for (s in slugs)
				{
					try
					{
						var snd = Paths.voices(s);
						if (snd != null) return snd;
					}
					catch (_:Dynamic) {}
				}
			}
			return null;
		}

		var res:openfl.media.Sound = tryUnderCurrentMod();
		#if MODS_ALLOWED
		if (res == null && fallbackMod != null && fallbackMod.length > 0 && fallbackMod != Mods.currentModDirectory)
		{
			var prevMod:String = Mods.currentModDirectory;
			Mods.currentModDirectory = fallbackMod;
			res = tryUnderCurrentMod();
			Mods.currentModDirectory = prevMod;
		}
		if (res == null && Mods.currentModDirectory != '')
		{
			var prevMod:String = Mods.currentModDirectory;
			Mods.currentModDirectory = '';
			res = tryUnderCurrentMod();
			Mods.currentModDirectory = prevMod;
		}
		#end
		return res;
	}
}
