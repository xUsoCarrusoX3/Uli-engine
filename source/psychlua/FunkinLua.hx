#if LUA_ALLOWED
package psychlua;

import backend.WeekData;
import backend.Highscore;
import backend.Song;

import openfl.Lib;
import openfl.utils.Assets;
import openfl.display.BitmapData;
import flixel.FlxBasic;
import flixel.FlxObject;
import flixel.FlxState;

#if (!flash && sys)
import flixel.addons.display.FlxRuntimeShader;
#end

import cutscenes.DialogueBoxPsych;

import objects.StrumNote;
import objects.Note;
import objects.NoteSplash;
import objects.Character;

import states.MainMenuState;
import states.StoryMenuState;
import states.FreeplayState;

import substates.PauseSubState;
import substates.GameOverSubstate;

import psychlua.LuaUtils;
import psychlua.LuaUtils.LuaTweenOptions;
#if HSCRIPT_ALLOWED
import psychlua.HScript;
#end
import psychlua.DebugLuaText;
import psychlua.ModchartSprite;

import flixel.input.keyboard.FlxKey;
import flixel.input.gamepad.FlxGamepadInputID;

import haxe.Json;

class FunkinLua {
	public var lua:State = null;
	public var camTarget:FlxCamera;
	public var scriptName:String = '';
	public var modFolder:String = null;
	public var closed:Bool = false;

	#if HSCRIPT_ALLOWED
	public var hscript:HScript = null;
	#end

	public var callbacks:Map<String, Dynamic> = new Map<String, Dynamic>();
	public static var customFunctions:Map<String, Dynamic> = new Map<String, Dynamic>();

	#if !windows
	// prevents windows-only FFI desktop scripts (e.g. dwmapi dark titlebar, user32 window tweaks)
	// from throwing module-not-found errors on Android/non-Windows while keeping full LuaJIT FFI active.
	static final NON_WINDOWS_FFI_SHIM:String = "
		local ok, real_ffi = pcall(require, 'ffi')
		if ok and (type(real_ffi) == 'table' or type(real_ffi) == 'userdata') then
			local win_libs = {
				dwmapi = true, user32 = true, gdi32 = true, kernel32 = true,
				shell32 = true, advapi32 = true, winmm = true, ntdll = true,
				ole32 = true, shlwapi = true, comdlg32 = true, wininet = true,
				msvcrt = true, xinput1_4 = true, xinput1_3 = true, xinput9_1_0 = true
			}
			local noop_fn = function() return 0 end
			local noop_proxy = setmetatable({}, {
				__index = function() return noop_fn end,
				__newindex = function() end,
				__call = noop_fn
			})
			local orig_load = real_ffi.load
			local orig_c = real_ffi.C
			local c_proxy = setmetatable({}, {
				__index = function(_, k)
					local s, v = pcall(function() return orig_c[k] end)
					if s then return v end
					return noop_fn
				end
			})
			local ffi_wrapper = setmetatable({
				C = c_proxy,
				load = function(name, global)
					local s, res = pcall(orig_load, name, global)
					if s then return res end
					if type(name) == 'string' then
						local key = name:lower():gsub('%.dll$', ''):match('[^/\\\\]+$') or ''
						if win_libs[key] then return noop_proxy end
					end
					error(res, 2)
				end
			}, {
				__index = real_ffi,
				__newindex = function(_, k, v) real_ffi[k] = v end
			})
			package.loaded.ffi = ffi_wrapper
			if package.preload and package.preload.ffi then
				package.preload.ffi = function() return ffi_wrapper end
			end
		end
	";
	#end

	static final ONLINE_LUA_SANDBOX:String = "
		if type(os) == 'table' then
			os = {
				clock = os.clock,
				date = os.date,
				difftime = os.difftime,
				time = os.time
			}
		end
		io = nil
		dofile = nil
		loadfile = nil
		debug = nil
		if type(package) == 'table' then
			package.loadlib = nil
			package.cpath = ''
			if type(package.loaders) == 'table' then
				package.loaders[3] = nil
				package.loaders[4] = nil
			end
			if type(package.searchers) == 'table' then
				package.searchers[3] = nil
				package.searchers[4] = nil
			end
			local noop_fn = function() return 0 end
			local noop_proxy = setmetatable({}, {
				__index = function() return noop_fn end,
				__call = function() return 0 end
			})
			local safe_ffi = {
				C = noop_proxy,
				cdef = noop_fn,
				new = function() return noop_proxy end,
				cast = function(_, v) return v or 0 end,
				typeof = function() return noop_proxy end,
				sizeof = function() return 0 end,
				copy = noop_fn,
				fill = noop_fn,
				string = function() return '' end,
				load = function() return noop_proxy end,
				os = 'Sandboxed',
				arch = 'Sandboxed'
			}
			package.loaded.ffi = safe_ffi
			if type(package.preload) == 'table' then
				package.preload.ffi = function() return safe_ffi end
			end
		end
	";

	public static function isOnlineSandboxed(?scriptPath:String = null):Bool
	{
		if (online.OnlineManager.isInMatch()) return true;
		if (backend.Mods.onlineModCacheRoot != null && backend.Mods.onlineModCacheRoot.length > 0) return true;
		if (scriptPath != null && scriptPath.replace('\\', '/').toLowerCase().indexOf('modscache/') >= 0) return true;
		return false;
	}

	public function new(scriptName:String) {
		lua = LuaL.newstate();
		if (lua == null) {
			trace('Failed to initialize Lua state for: $scriptName');
			closed = true;
			return;
		}
		LuaL.openlibs(lua);
		#if android
		LuaL.dostring(lua, "if jit and jit.off then jit.off() end");
		#end
		if (isOnlineSandboxed(scriptName))
		{
			LuaL.dostring(lua, ONLINE_LUA_SANDBOX);
		}
		else
		{
			#if !windows
			LuaL.dostring(lua, NON_WINDOWS_FFI_SHIM);
			#end
		}

		//trace('Lua version: ' + Lua.version());
		//trace("LuaJIT version: " + Lua.versionJIT());

		//LuaL.dostring(lua, CLENSE);

		this.scriptName = scriptName.trim();
		var game:PlayState = PlayState.instance;
		if(game != null) game.luaArray.push(this);

		#if MODS_ALLOWED
		this.modFolder = LuaUtils.resolveModFolderFromScriptPath(this.scriptName);
		#end

		// Lua shit
		set('Function_StopLua', LuaUtils.Function_StopLua);
		set('Function_StopHScript', LuaUtils.Function_StopHScript);
		set('Function_StopAll', LuaUtils.Function_StopAll);
		set('Function_Stop', LuaUtils.Function_Stop);
		set('Function_Continue', LuaUtils.Function_Continue);
		set('luaDebugMode', false);
		set('luaDeprecatedWarnings', true);
		set('version', MainMenuState.psychEngineVersion.trim());
		set('modFolder', this.modFolder);

		// Song/Week shit
		set('curBpm', Conductor.bpm);
		set('bpm', PlayState.SONG.bpm);
		set('scrollSpeed', PlayState.SONG.speed);
		set('crochet', Conductor.crochet);
		set('stepCrochet', Conductor.stepCrochet);
		set('songLength', FlxG.sound.music != null ? FlxG.sound.music.length : 0);
		set('songName', PlayState.SONG.song);
		set('songPath', Paths.formatToSongPath(PlayState.SONG.song));
		set('loadedSongName', Song.loadedSongName);
		set('loadedSongPath', Paths.formatToSongPath(Song.loadedSongName));
		set('chartPath', Song.chartPath);
		set('startedCountdown', false);
		set('curStage', PlayState.SONG.stage);

		set('isStoryMode', PlayState.isStoryMode);
		set('difficulty', PlayState.storyDifficulty);

		set('difficultyName', Difficulty.getString(false));
		set('difficultyPath', Difficulty.getFilePath());
		set('difficultyNameTranslation', Difficulty.getString(true));
		set('weekRaw', PlayState.storyWeek);
		set('week', WeekData.getCurrentWeek() != null ? WeekData.getCurrentWeek().fileName : WeekData.weeksList[PlayState.storyWeek]);
		set('seenCutscene', PlayState.seenCutscene);
		set('hasVocals', PlayState.SONG.needsVoices);

		// Screen stuff (HUD/scripts expect 1280x720 coordinate space on camHUD/camOther)
		set('screenWidth', states.PlayState.getHudWidth());
		set('screenHeight', FlxG.height);

// PlayState-only variables
		if(game != null)
		@:privateAccess
		{
			var curSection:SwagSection = PlayState.SONG.notes[game.curSection];
			set('curSection', game.curSection);
			set('curBeat', game.curBeat);
			set('curStep', game.curStep);
			set('curDecBeat', game.curDecBeat);
			set('curDecStep', game.curDecStep);
	
			set('score', game.songScore);
			set('misses', game.songMisses);
			set('hits', game.songHits);
			set('combo', game.combo);
			set('deaths', PlayState.deathCounter);
	
			set('rating', game.ratingPercent);
			set('ratingName', game.ratingName);
			set('ratingFC', game.ratingFC);
			set('totalPlayed', game.totalPlayed);
			set('totalNotesHit', game.totalNotesHit);

			set('inGameOver', GameOverSubstate.instance != null);
			set('mustHitSection', curSection != null ? (curSection.mustHitSection == true) : false);
			set('altAnim', curSection != null ? (curSection.altAnim == true) : false);
			set('gfSection', curSection != null ? (curSection.gfSection == true) : false);

			set('healthGainMult', game.healthGain);
			set('healthLossMult', game.healthLoss);
	
			#if FLX_PITCH
			set('playbackRate', game.playbackRate);
			#else
			set('playbackRate', 1);
			#end
	
			set('guitarHeroSustains', game.guitarHeroSustains);
			set('instakillOnMiss', game.instakillOnMiss);
			set('botPlay', game.cpuControlled);
			set('practice', game.practiceMode || game.isOnlineMatch());
	
			set('mania', backend.ManiaUtil.getMania());
			set('keyCount', backend.ManiaUtil.getKeyCount());
			for (i in 0...9) {
				set('defaultPlayerStrumX' + i, 0);
				set('defaultPlayerStrumY' + i, 0);
				set('defaultOpponentStrumX' + i, 0);
				set('defaultOpponentStrumY' + i, 0);
			}
	
			// Default character data
			set('defaultBoyfriendX', game.BF_X);
			set('defaultBoyfriendY', game.BF_Y);
			set('defaultOpponentX', game.DAD_X);
			set('defaultOpponentY', game.DAD_Y);
			set('defaultGirlfriendX', game.GF_X);
			set('defaultGirlfriendY', game.GF_Y);

			set('boyfriendName', game.boyfriend != null ? game.boyfriend.curCharacter : PlayState.SONG.player1);
			set('dadName', game.dad != null ? game.dad.curCharacter : PlayState.SONG.player2);
			set('gfName', game.gf != null ? game.gf.curCharacter : PlayState.SONG.gfVersion);
		}

		// Other settings
		set('downscroll', PlayState.isEffectiveDownScroll());
		set('middlescroll', PlayState.isEffectiveMiddleScroll());
		set('framerate', ClientPrefs.data.framerate);
		set('ghostTapping', ClientPrefs.data.ghostTapping);
		set('hideHud', ClientPrefs.data.hideHud);
		set('timeBarType', ClientPrefs.data.timeBarType);
		set('scoreZoom', ClientPrefs.data.scoreZoom);
		set('cameraZoomOnBeat', ClientPrefs.data.camZooms);
		set('flashingLights', ClientPrefs.data.flashing);
		set('noteOffset', ClientPrefs.data.noteOffset);
		set('healthBarAlpha', ClientPrefs.data.healthBarAlpha);
		set('noResetButton', ClientPrefs.data.noReset);
		set('lowQuality', ClientPrefs.data.lowQuality);
		set('shadersEnabled', ClientPrefs.data.shaders);
		set('scriptName', scriptName);
		set('currentModDirectory', Mods.currentModDirectory);

		// Noteskin/Splash
		set('noteSkin', ClientPrefs.data.noteSkin);
		set('noteSkinPostfix', Note.getNoteSkinPostfix());
		set('splashSkin', ClientPrefs.data.splashSkin);
		set('splashSkinPostfix', NoteSplash.getSplashSkinPostfix());
		set('splashAlpha', ClientPrefs.data.splashAlpha);

		// build target (windows, mac, linux, etc.)
		set('buildTarget', LuaUtils.getBuildTarget());

		//
		Lua_helper.add_callback(lua, "getRunningScripts", function() {
			var runningScripts:Array<String> = [];
			for (script in game.luaArray)
				runningScripts.push(script.scriptName);

			return runningScripts;
		});

		addLocalCallback("setOnScripts", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			game.setOnScripts(varName, arg, exclusions);
		});
		addLocalCallback("setOnHScript", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			game.setOnHScript(varName, arg, exclusions);
		});
		addLocalCallback("setOnLuas", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			game.setOnLuas(varName, arg, exclusions);
		});

		addLocalCallback("callOnScripts", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			return game.callOnScripts(funcName, args, ignoreStops, excludeScripts, excludeValues);
		});
		addLocalCallback("callOnLuas", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			return game.callOnLuas(funcName, args, ignoreStops, excludeScripts, excludeValues);
		});
		addLocalCallback("callOnHScript", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			return game.callOnHScript(funcName, args, ignoreStops, excludeScripts, excludeValues);
		});

		Lua_helper.add_callback(lua, "callScript", function(luaFile:String, funcName:String, ?args:Array<Dynamic> = null) {
			if(args == null){
				args = [];
			}

			var luaPath:String = findScript(luaFile);
			if(luaPath != null)
				for (luaInstance in game.luaArray)
					if(luaInstance.scriptName == luaPath)
						return luaInstance.call(funcName, args);

			return null;
		});
		Lua_helper.add_callback(lua, "isRunning", function(scriptFile:String) {
			var luaPath:String = findScript(scriptFile);
			if(luaPath != null)
			{
				for (luaInstance in game.luaArray)
					if(luaInstance.scriptName == luaPath)
						return true;
			}

			#if HSCRIPT_ALLOWED
			var hscriptPath:String = findScript(scriptFile, '.hx');
			if(hscriptPath != null)
			{
				for (hscriptInstance in game.hscriptArray)
					if(hscriptInstance.origin == hscriptPath)
						return true;
			}
			#end
			return false;
		});

		Lua_helper.add_callback(lua, "setVar", function(varName:String, value:Dynamic) {
			var parsed:Dynamic = ReflectionFunctions.parseSingleInstance(value);
			var vars = MusicBeatState.getVariables();
			var prev:Dynamic = vars.get(varName);
			if (PlayState.instance != null && prev != null && Std.isOfType(prev, flixel.FlxSprite) && !Std.isOfType(parsed, flixel.FlxSprite))
				PlayState.instance.legacyObjectSprites.set(varName, cast prev);
			vars.set(varName, parsed);
			return value;
		});
		Lua_helper.add_callback(lua, "getVar", function(varName:String) {
			return MusicBeatState.getVariables().get(varName);
		});

		Lua_helper.add_callback(lua, "addLuaScript", function(luaFile:String, ?ignoreAlreadyRunning:Bool = false) {
			var luaPath:String = findScript(luaFile);
			if(luaPath != null)
			{
				if(!ignoreAlreadyRunning)
					for (luaInstance in game.luaArray)
						if(luaInstance.scriptName == luaPath)
						{
							luaTrace('addLuaScript: The script "' + luaPath + '" is already running!');
							return;
						}

				if (PlayState.instance != null && PlayState.instance.isBlockedCustomPauseScript(luaPath))
					return;
				new FunkinLua(luaPath);
				return;
			}
			luaTrace("addLuaScript: Script doesn't exist!", false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "addHScript", function(scriptFile:String, ?ignoreAlreadyRunning:Bool = false) {
			#if HSCRIPT_ALLOWED
			var scriptPath:String = findScript(scriptFile, '.hx');
			if(scriptPath != null)
			{
				if(!ignoreAlreadyRunning)
					for (script in game.hscriptArray)
						if(script.origin == scriptPath)
						{
							luaTrace('addHScript: The script "' + scriptPath + '" is already running!');
							return;
						}

				if (PlayState.instance != null && PlayState.instance.isBlockedCustomPauseScript(scriptPath))
					return;
				PlayState.instance.initHScript(scriptPath);
				return;
			}
			luaTrace("addHScript: Script doesn't exist!", false, false, FlxColor.RED);
			#else
			luaTrace("addHScript: HScript is not supported on this platform!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "removeLuaScript", function(luaFile:String) {
			var luaPath:String = findScript(luaFile);
			if(luaPath != null)
			{
				var foundAny = false;
				for (luaInstance in game.luaArray)
				{
					if(luaInstance.scriptName == luaPath)
					{
						trace('Closing lua script $luaPath');
						luaInstance.stop();
						foundAny = true;
					}
				}
				if(foundAny) return true;
			}

			luaTrace('removeLuaScript: Script $luaFile isn\'t running!', false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "removeHScript", function(scriptFile:String) {
			#if HSCRIPT_ALLOWED
			var scriptPath:String = findScript(scriptFile, '.hx');
			if(scriptPath != null)
			{
				var foundAny = false;
				for (script in game.hscriptArray)
				{
					if(script.origin == scriptPath)
					{
						trace('Closing hscript $scriptPath');
						script.destroy();
						foundAny = true;
					}
				}
				if(foundAny) return true;
			}

			luaTrace('removeHScript: Script $scriptFile isn\'t running!', false, false, FlxColor.RED);
			return false;
			#else
			luaTrace("removeHScript: HScript is not supported on this platform!", false, false, FlxColor.RED);
			#end
		});

		Lua_helper.add_callback(lua, "loadSong", function(?name:String = null, ?difficultyNum:Int = -1) {
			if (online.OnlineManager.isInMatch())
			{
				trace('[OnlineSandbox] Blocked Lua loadSong($name) during online match');
				return;
			}
			if(name == null || name.length < 1)
				name = Song.loadedSongName;
			if (difficultyNum == -1)
				difficultyNum = PlayState.storyDifficulty;

			var poop = Highscore.formatSong(name, difficultyNum);
			var prevSong = PlayState.SONG;
			Song.loadFromJson(poop, name);
			if (PlayState.SONG == null)
			{
				PlayState.SONG = prevSong;
				luaTrace('loadSong: Missing chart file for "$name" ($poop)', false, false, FlxColor.RED);
				return;
			}
			PlayState.storyDifficulty = difficultyNum;
			FlxG.state.persistentUpdate = false;
			var skipLoadingScreen:Bool = (game != null && (game.inOnGameOver || game.isDead || GameOverSubstate.instance != null))
				|| (Paths.formatToSongPath(name) == Paths.formatToSongPath(Song.loadedSongName));
			LoadingState.prepareToSong(!skipLoadingScreen);
			LoadingState.loadAndSwitchState(new PlayState(), false, !skipLoadingScreen);

			if(FlxG.sound.music != null)
			{
				FlxG.sound.music.pause();
				FlxG.sound.music.volume = 0;
			}
			if(game != null && game.vocals != null)
			{
				game.vocals.pause();
				game.vocals.volume = 0;
			}
			if(game != null && game.opponentVocals != null)
			{
				game.opponentVocals.pause();
				game.opponentVocals.volume = 0;
			}
			FlxG.camera.followLerp = 0;
		});

		Lua_helper.add_callback(lua, "loadGraphic", function(variable:String, image:String, ?gridX:Int = 0, ?gridY:Int = 0) {
			var split:Array<String> = variable.split('.');
			var spr:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			var animated = gridX != 0 || gridY != 0;

			if(split.length > 1) {
				spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(spr != null && image != null && image.length > 0)
			{
				var img = Paths.image(image);
				if (img != null)
					spr.loadGraphic(img, animated, gridX, gridY);
				else if (Std.isOfType(spr, ModchartSprite))
				{
					var ms:ModchartSprite = cast spr;
					ms.missingLuaImage = true;
					ms.visible = false;
				}
			}
		});
		Lua_helper.add_callback(lua, "loadFrames", function(variable:String, image:String, spriteType:String = 'auto') {
			var split:Array<String> = variable.split('.');
			var spr:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(spr != null && image != null && image.length > 0)
			{
				var ok:Bool = LuaUtils.loadFrames(spr, image, spriteType);
				if (Std.isOfType(spr, ModchartSprite))
				{
					var ms:ModchartSprite = cast spr;
					ms.missingLuaImage = !ok;
					if (!ok) ms.visible = false;
				}
			}
		});
		Lua_helper.add_callback(lua, "loadMultipleFrames", function(variable:String, images:Array<String>) {
			var split:Array<String> = variable.split('.');
			var spr:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(spr != null && images != null && images.length > 0)
			{
				spr.frames = Paths.getMultiAtlas(images);
			}
		});

		//shitass stuff for epic coders like me B)  *image of obama giving himself a medal*
		Lua_helper.add_callback(lua, "getObjectOrder", function(obj:String, ?group:String = null) {
			var leObj:FlxBasic = LuaUtils.getObjectDirectly(obj);
			if(leObj != null)
			{
				if(group != null)
				{
					var groupOrArray:Dynamic = Reflect.getProperty(LuaUtils.getTargetInstance(), group);
					if(groupOrArray != null)
					{
						switch(Type.typeof(groupOrArray))
						{
							case TClass(Array): //Is Array
								return groupOrArray.indexOf(leObj);
							default: //Is Group
								return Reflect.getProperty(groupOrArray, 'members').indexOf(leObj); //Has to use a Reflect here because of FlxTypedSpriteGroup
						}
					}
					else
					{
						luaTrace('getObjectOrder: Group $group doesn\'t exist!', false, false, FlxColor.RED);
						return -1;
					}
				}
				var groupOrArray:Dynamic = CustomSubstate.instance != null ? CustomSubstate.instance : LuaUtils.getTargetInstance();
				var idx:Int = groupOrArray.members.indexOf(leObj);
				if (idx < 0 && CustomSubstate.instance == null && PlayState.instance != null && PlayState.instance.uiGroup != null)
				{
					var uiTarget:FlxBasic = leObj;
					if (obj == 'healthBarBG' && PlayState.instance.healthBar != null) uiTarget = PlayState.instance.healthBar;
					else if (obj == 'timeBarBG' && PlayState.instance.timeBar != null) uiTarget = PlayState.instance.timeBar;
					var uiIdx:Int = PlayState.instance.uiGroup.members.indexOf(cast uiTarget);
					if (uiIdx >= 0) return 100000 + uiIdx;
				}
				return idx;
			}
			luaTrace('getObjectOrder: Object $obj doesn\'t exist!', false, false, FlxColor.RED);
			return -1;
		});
		Lua_helper.add_callback(lua, "setObjectOrder", function(obj:String, ?position:Int = 0, ?group:String = null) {
			if (ReflectionFunctions.isModchartLocked() && (obj == 'noteGroup' || obj == 'strumLineNotes' || obj == 'notes' || obj == 'playerStrums' || obj == 'opponentStrums'))
				return;
			var leObj:FlxBasic = LuaUtils.getObjectDirectly(obj);
			if(leObj != null)
			{
				var targetPos:Int = (position == null ? 0 : position);
				if(group != null)
				{
					var groupOrArray:Dynamic = Reflect.getProperty(LuaUtils.getTargetInstance(), group);
					if(groupOrArray != null)
					{
						switch(Type.typeof(groupOrArray))
						{
							case TClass(Array): //Is Array
								groupOrArray.remove(leObj);
								groupOrArray.insert(targetPos, leObj);
							default: //Is Group
								groupOrArray.remove(leObj, true);
								groupOrArray.insert(targetPos, leObj);
						}
					}
					else luaTrace('setObjectOrder: Group $group doesn\'t exist!', false, false, FlxColor.RED);
				}
				else
				{
					var groupOrArray:Dynamic = CustomSubstate.instance != null ? CustomSubstate.instance : LuaUtils.getTargetInstance();
					if(groupOrArray != null)
					{
						var promotedFromUiGroup:Bool = false;
						if (targetPos >= 100000 && CustomSubstate.instance == null && PlayState.instance != null && PlayState.instance.uiGroup != null && Std.isOfType(leObj, FlxSprite))
						{
							var uiGrp = PlayState.instance.uiGroup;
							var uiSpr:FlxSprite = cast leObj;
							var uiIdx:Int = targetPos - 100000;
							if (uiIdx < 0) uiIdx = 0;
							// Small relative offsets (e.g. getObjectOrder('healthBar') + 1) stay inside uiGroup;
							// large top-of-state jumps (e.g. getObjectOrder('iconP1') + 98 in custom HUDs like hb.lua)
							// promote to PlayState.members above external HUD sprites, matching Psych 1.0.4
							if (uiIdx > uiGrp.members.length + 12)
							{
								targetPos = uiIdx;
								promotedFromUiGroup = true;
							}
							else
							{
								var curUiIdx:Int = uiGrp.members.indexOf(uiSpr);
								if (curUiIdx == uiIdx)
									return;
								var oldCams = (uiSpr.cameras != null && uiSpr.cameras.length > 0) ? uiSpr.cameras.copy() : null;
								var oldScrollX:Float = uiSpr.scrollFactor.x;
								var oldScrollY:Float = uiSpr.scrollFactor.y;
								if (groupOrArray.members != null && groupOrArray.members.indexOf(leObj) >= 0)
									groupOrArray.remove(leObj, true);
								if (curUiIdx >= 0)
									uiGrp.remove(uiSpr, true);
								if (uiIdx > uiGrp.members.length) uiIdx = uiGrp.members.length;
								uiGrp.insert(uiIdx, uiSpr);
								uiSpr.scrollFactor.set(oldScrollX, oldScrollY);
								if (oldCams != null && oldCams.length > 0 && oldCams[0] != PlayState.instance.camHUD)
									uiSpr.cameras = oldCams;
								return;
							}
						}
						if (CustomSubstate.instance == null && PlayState.instance != null && PlayState.instance.uiGroup != null && Std.isOfType(leObj, FlxSprite))
						{
							var uiGrp = PlayState.instance.uiGroup;
							var uiSpr:FlxSprite = cast leObj;
							var curUiIdx:Int = uiGrp.members.indexOf(uiSpr);
							if (curUiIdx >= 0)
							{
								// If caller passed a raw uiGroup-relative index (e.g. getObjectOrder('iconP1', 'uiGroup') + 1
								// without the 3rd 'uiGroup' arg), keep the sprite inside uiGroup matching Psych 1.0.4.
								if (!promotedFromUiGroup && targetPos == curUiIdx)
									return;
								var prevCams = (uiSpr.cameras != null && uiSpr.cameras.length > 0)
									? uiSpr.cameras.copy()
									: ((uiGrp.cameras != null && uiGrp.cameras.length > 0) ? uiGrp.cameras.copy() : [PlayState.instance.camHUD]);
								var prevScrollX:Float = uiSpr.scrollFactor.x;
								var prevScrollY:Float = uiSpr.scrollFactor.y;
								uiGrp.remove(uiSpr, true);
								// FlxSpriteGroup.remove() clears sprite.cameras; keep HUD camera & scrollFactor intact.
								uiSpr.cameras = prevCams;
								uiSpr.scrollFactor.set(prevScrollX, prevScrollY);
							}
						}
						if (groupOrArray.members != null)
						{
							var mems:Array<Dynamic> = groupOrArray.members;
							var curIdx:Int = mems.indexOf(leObj);
							var clampedTarget:Int = targetPos < 0 ? 0 : (targetPos >= mems.length ? mems.length - 1 : targetPos);
							// never teleport PlayState objects into GameOverSubstate or CustomSubstate
							if (curIdx < 0 && (groupOrArray == GameOverSubstate.instance || groupOrArray == CustomSubstate.instance))
								return;
							if (curIdx >= 0 && curIdx == clampedTarget)
								return;
						}
						groupOrArray.remove(leObj, true);
						groupOrArray.insert(targetPos, leObj);
					}
				}
				return;
			}
			luaTrace('setObjectOrder: Object $obj doesn\'t exist!', false, false, FlxColor.RED);
		});

		// gay ass tweens
		Lua_helper.add_callback(lua, "startTween", function(tag:String, vars:String, values:Any = null, duration:Float, ?options:Any = null) {
			var penisExam:Dynamic = LuaUtils.tweenPrepare(tag, vars);
			if(penisExam != null)
			{
				if(values != null)
				{
					var myOptions:LuaTweenOptions = LuaUtils.getLuaTween(options);
					if(tag != null)
					{
						var variables = MusicBeatState.getVariables();
						var originalTag:String = tag;
						tag = tag.startsWith('tween_') ? tag : ('tween_' + LuaUtils.formatVariable(tag));
						variables.set(tag, FlxTween.tween(penisExam, values, duration, myOptions != null ? {
							type: myOptions.type,
							ease: myOptions.ease,
							startDelay: myOptions.startDelay,
							loopDelay: myOptions.loopDelay,
	
							onUpdate: function(twn:FlxTween) {
								if(myOptions.onUpdate != null) game.callOnLuas(myOptions.onUpdate, [originalTag, vars]);
							},
							onStart: function(twn:FlxTween) {
								if(myOptions.onStart != null) game.callOnLuas(myOptions.onStart, [originalTag, vars]);
							},
							onComplete: function(twn:FlxTween) {
								if((twn.type == FlxTweenType.ONESHOT || twn.type == FlxTweenType.BACKWARD) && variables.get(tag) == twn)
									variables.remove(tag);
								if(myOptions.onComplete != null) game.callOnLuas(myOptions.onComplete, [originalTag, vars]);
							}
						} : {
							onComplete: function(twn:FlxTween) {
								if((twn.type == FlxTweenType.ONESHOT || twn.type == FlxTweenType.BACKWARD) && variables.get(tag) == twn)
									variables.remove(tag);
							}
						}));
						return tag;
					}
					else FlxTween.tween(penisExam, values, duration, myOptions != null ? {
						type: myOptions.type,
						ease: myOptions.ease,
						startDelay: myOptions.startDelay,
						loopDelay: myOptions.loopDelay,

						onUpdate: function(twn:FlxTween) {
							if(myOptions.onUpdate != null) game.callOnLuas(myOptions.onUpdate, [null, vars]);
						},
						onStart: function(twn:FlxTween) {
							if(myOptions.onStart != null) game.callOnLuas(myOptions.onStart, [null, vars]);
						},
						onComplete: function(twn:FlxTween) {
							if(myOptions.onComplete != null) game.callOnLuas(myOptions.onComplete, [null, vars]);
						}
					} : null);
				}
				else luaTrace('startTween: No values on 2nd argument!', false, false, FlxColor.RED);
			}
			else luaTrace('startTween: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			return null;
		});

		Lua_helper.add_callback(lua, "doTweenX", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return oldTweenFunction(tag, vars, {x: value}, duration, ease, 'doTweenX');
		});
		Lua_helper.add_callback(lua, "doTweenY", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return oldTweenFunction(tag, vars, {y: value}, duration, ease, 'doTweenY');
		});
		Lua_helper.add_callback(lua, "doTweenAngle", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return oldTweenFunction(tag, vars, {angle: value}, duration, ease, 'doTweenAngle');
		});
		Lua_helper.add_callback(lua, "doTweenAlpha", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return oldTweenFunction(tag, vars, {alpha: value}, duration, ease, 'doTweenAlpha');
		});
		Lua_helper.add_callback(lua, "doTweenZoom", function(tag:String, camera:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			switch(camera.toLowerCase()) {
				case 'camgame' | 'game': camera = 'camGame';
				case 'camhud' | 'hud': camera = 'camHUD';
				case 'camother' | 'other': camera = 'camOther';
				default:
					var cam:FlxCamera = MusicBeatState.getVariables().get(camera);
					if (cam == null || !Std.isOfType(cam, FlxCamera)) camera = 'camGame';
			}
			return oldTweenFunction(tag, camera, {zoom: value}, duration, ease, 'doTweenZoom');
		});
		Lua_helper.add_callback(lua, "doTweenColor", function(tag:String, vars:String, targetColor:String, duration:Float, ?ease:String = 'linear') {
			var portedTargets:Array<StrumNote> = resolvePortedStrumTweenTargets(vars);
			if (portedTargets != null && portedTargets.length > 0)
			{
				if (tag != null) LuaUtils.cancelTween(tag);
				var originalTag:String = tag;
				var baseTag:String = (tag != null) ? LuaUtils.formatVariable('tween_$tag') : null;
				var variables = MusicBeatState.getVariables();
				var easeFn = LuaUtils.getTweenEaseByString(ease);
				var dstCol:FlxColor = CoolUtil.colorFromString(targetColor);
				for (ti in 0...portedTargets.length)
				{
					var sn = portedTargets[ti];
					var curColor:FlxColor = sn.color;
					curColor.alphaFloat = sn.alpha;
					var subTag:String = (baseTag != null) ? (ti == 0 ? baseTag : (baseTag + '__mk_' + ti)) : null;
					var twn = FlxTween.color(sn, duration, curColor, dstCol, {ease: easeFn,
						onComplete: function(t:FlxTween)
						{
							if (subTag != null) variables.remove(subTag);
							if (ti == 0 && originalTag != null && game != null)
								game.callOnLuas('onTweenCompleted', [originalTag, vars]);
						}
					});
					if (subTag != null) variables.set(subTag, twn);
				}
				return baseTag;
			}
			var penisExam:Dynamic = LuaUtils.tweenPrepare(tag, vars);
			if(penisExam != null) {
				var curColor:FlxColor = penisExam.color;
				curColor.alphaFloat = penisExam.alpha;
				
				if(tag != null)
				{
					var originalTag:String = tag;
					tag = LuaUtils.formatVariable('tween_$tag');
					var variables = MusicBeatState.getVariables();
					variables.set(tag, FlxTween.color(penisExam, duration, curColor, CoolUtil.colorFromString(targetColor), {ease: LuaUtils.getTweenEaseByString(ease),
						onComplete: function(twn:FlxTween)
						{
							variables.remove(tag);
							if (game != null) game.callOnLuas('onTweenCompleted', [originalTag, vars]);
						}
					}));
					return tag;
				}
				else FlxTween.color(penisExam, duration, curColor, CoolUtil.colorFromString(targetColor), {ease: LuaUtils.getTweenEaseByString(ease)});
			}
			else luaTrace('doTweenColor: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			return null;
		});

		//Tween shit, but for strums
		Lua_helper.add_callback(lua, "noteTweenX", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return noteTweenFunction(tag, note, {x: value}, duration, ease);
		});
		Lua_helper.add_callback(lua, "noteTweenY", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return noteTweenFunction(tag, note, {y: value}, duration, ease);
		});
		Lua_helper.add_callback(lua, "noteTweenAngle", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return noteTweenFunction(tag, note, {angle: value}, duration, ease);
		});
		Lua_helper.add_callback(lua, "noteTweenAlpha", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return noteTweenFunction(tag, note, {alpha: value}, duration, ease);
		});
		Lua_helper.add_callback(lua, "noteTweenDirection", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			return noteTweenFunction(tag, note, {direction: value}, duration, ease);
		});
		Lua_helper.add_callback(lua, "mouseClicked", function(?button:String = 'left') {
			var click:Bool = FlxG.mouse.justPressed;
			switch(button.trim().toLowerCase())
			{
				case 'middle':
					click = FlxG.mouse.justPressedMiddle;
				case 'right':
					click = FlxG.mouse.justPressedRight;
			}
			return click;
		});
		Lua_helper.add_callback(lua, "mousePressed", function(?button:String = 'left') {
			var press:Bool = FlxG.mouse.pressed;
			switch(button.trim().toLowerCase())
			{
				case 'middle':
					press = FlxG.mouse.pressedMiddle;
				case 'right':
					press = FlxG.mouse.pressedRight;
			}
			return press;
		});
		Lua_helper.add_callback(lua, "mouseReleased", function(?button:String = 'left') {
			var released:Bool = FlxG.mouse.justReleased;
			switch(button.trim().toLowerCase())
			{
				case 'middle':
					released = FlxG.mouse.justReleasedMiddle;
				case 'right':
					released = FlxG.mouse.justReleasedRight;
			}
			return released;
		});

		Lua_helper.add_callback(lua, "cancelTween", function(tag:String) LuaUtils.cancelTween(tag));

		Lua_helper.add_callback(lua, "runTimer", function(tag:String, time:Float = 1, loops:Int = 1) {
			LuaUtils.cancelTimer(tag);
			var variables = MusicBeatState.getVariables();
			
			var originalTag:String = tag;
			tag = LuaUtils.formatVariable('timer_$tag');
			variables.set(tag, new FlxTimer().start(time, function(tmr:FlxTimer)
			{
				if(tmr.finished) variables.remove(tag);
				game.callOnLuas('onTimerCompleted', [originalTag, tmr.loops, tmr.loopsLeft]);
				//trace('Timer Completed: ' + tag);
			}, loops));
			return tag;
		});
		Lua_helper.add_callback(lua, "cancelTimer", function(tag:String) LuaUtils.cancelTimer(tag));

		//stupid bietch ass functions
		Lua_helper.add_callback(lua, "addScore", function(value:Int = 0) {
			game.songScore += value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "addMisses", function(value:Int = 0) {
			game.songMisses += value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "addHits", function(value:Int = 0) {
			game.songHits += value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setScore", function(value:Int = 0) {
			game.songScore = value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setMisses", function(value:Int = 0) {
			game.songMisses = value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setHits", function(value:Int = 0) {
			game.songHits = value;
			game.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setHealth", function(value:Float = 1) {
			value = FunkinLua.normalizeUpdateHealthSet(game.health, value);
			if (game.isOnlineMatch() && (Math.isNaN(value) || value < 0.2)) value = 0.2;
			game.health = value;
		});
		Lua_helper.add_callback(lua, "addHealth", function(value:Float = 0) {
			value = FunkinLua.normalizeUpdateHealthDelta(value);
			var nextH:Float = game.health + value;
			if (game.isOnlineMatch() && (Math.isNaN(nextH) || nextH < 0.2)) nextH = 0.2;
			game.health = nextH;
		});
		Lua_helper.add_callback(lua, "getHealth", function() return game.health);

		//Identical functions
		Lua_helper.add_callback(lua, "FlxColor", function(color:String) return CoolUtil.parseFlxColorSafe(color));
		Lua_helper.add_callback(lua, "getColorFromName", function(color:String) return CoolUtil.parseFlxColorSafe(color));
		Lua_helper.add_callback(lua, "getColorFromString", function(color:String) return CoolUtil.parseFlxColorSafe(color));
		Lua_helper.add_callback(lua, "getColorFromHex", function(color:String) return CoolUtil.parseFlxColorSafe('#$color'));

		// precaching
		Lua_helper.add_callback(lua, "addCharacterToList", function(name:String, type:String) {
			var charType = 0;
			switch(type.toLowerCase()) {
				case 'dad': charType = 1;
				case 'gf' | 'girlfriend': charType = 2;
			}
			game.addCharacterToList(name, charType);
		});
		Lua_helper.add_callback(lua, "precacheImage", function(name:String, ?allowGPU:Bool = true) {
			if (PlayState.instance != null && PlayState.instance.isNotesOnlyMode()) return;
			Paths.image(name, allowGPU);
		});
		Lua_helper.add_callback(lua, "precacheSound", function(name:String) {
			Paths.sound(name);
		});
		Lua_helper.add_callback(lua, "precacheMusic", function(name:String) {
			Paths.music(name);
		});

		// others
		Lua_helper.add_callback(lua, "triggerEvent", function(name:String, ?value1:String = '', ?value2:String = '') {
			game.triggerEvent(name, value1, value2, Conductor.songPosition);
			//trace('Triggered event: ' + name + ', ' + value1 + ', ' + value2);
			return true;
		});

		Lua_helper.add_callback(lua, "startCountdown", function() {
			game.startCountdown();
			return true;
		});
		Lua_helper.add_callback(lua, "endSong", function() {
			game.KillNotes();
			game.endSong();
			return true;
		});
		Lua_helper.add_callback(lua, "restartSong", function(?skipTransition:Bool = false) {
			if (online.OnlineManager.isInMatch()) return false;
			game.persistentUpdate = false;
			FlxG.camera.followLerp = 0;
			PauseSubState.restartSong(skipTransition);
			return true;
		});
		Lua_helper.add_callback(lua, "exitSong", function(?skipTransition:Bool = false) {
			if (online.OnlineManager.isInMatch())
				return false;
			if(skipTransition)
			{
				FlxTransitionableState.skipNextTransIn = true;
				FlxTransitionableState.skipNextTransOut = true;
			}

			if(PlayState.isStoryMode)
				MusicBeatState.switchState(new StoryMenuState());
			else
				MusicBeatState.switchState(new FreeplayState());

			#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end

			Paths.playMenuMusic();
			PlayState.changedDifficulty = false;
			PlayState.chartingMode = false;
			game.transitioning = true;
			FlxG.camera.followLerp = 0;
			Mods.loadTopMod();
			return true;
		});
		Lua_helper.add_callback(lua, "getSongPosition", function() {
			return Conductor.songPosition;
		});

		Lua_helper.add_callback(lua, "getCharacterX", function(type:String) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					return game.dadGroup.x;
				case 'gf' | 'girlfriend':
					return game.gfGroup.x;
				default:
					return game.boyfriendGroup.x;
			}
		});
		Lua_helper.add_callback(lua, "setCharacterX", function(type:String, value:Float) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					game.dadGroup.x = value;
				case 'gf' | 'girlfriend':
					game.gfGroup.x = value;
				default:
					game.boyfriendGroup.x = value;
			}
		});
		Lua_helper.add_callback(lua, "getCharacterY", function(type:String) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					return game.dadGroup.y;
				case 'gf' | 'girlfriend':
					return game.gfGroup.y;
				default:
					return game.boyfriendGroup.y;
			}
		});
		Lua_helper.add_callback(lua, "setCharacterY", function(type:String, value:Float) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					game.dadGroup.y = value;
				case 'gf' | 'girlfriend':
					game.gfGroup.y = value;
				default:
					game.boyfriendGroup.y = value;
			}
		});
		Lua_helper.add_callback(lua, "cameraSetTarget", function(target:String) {
			switch(target.trim().toLowerCase())
			{
				case 'gf', 'girlfriend':
					game.moveCameraToGirlfriend();
				case 'dad', 'opponent':
					game.moveCamera(true);
				default:
					game.moveCamera(false);
			}
		});

		Lua_helper.add_callback(lua, "setCameraScroll", function(x:Float, y:Float) FlxG.camera.scroll.set(x - FlxG.width/2, y - FlxG.height/2));
		Lua_helper.add_callback(lua, "setCameraFollowPoint", function(x:Float, y:Float) game.camFollow.setPosition(x, y));
		Lua_helper.add_callback(lua, "addCameraScroll", function(?x:Float = 0, ?y:Float = 0) FlxG.camera.scroll.add(x, y));
		Lua_helper.add_callback(lua, "addCameraFollowPoint", function(?x:Float = 0, ?y:Float = 0) {
			game.camFollow.x += x;
			game.camFollow.y += y;
		});
		Lua_helper.add_callback(lua, "getCameraScrollX", () -> FlxG.camera.scroll.x + FlxG.width/2);
		Lua_helper.add_callback(lua, "getCameraScrollY", () -> FlxG.camera.scroll.y + FlxG.height/2);
		Lua_helper.add_callback(lua, "getCameraFollowX", () -> game.camFollow.x);
		Lua_helper.add_callback(lua, "getCameraFollowY", () -> game.camFollow.y);

		Lua_helper.add_callback(lua, "cameraShake", function(camera:String, intensity:Float, duration:Float) {
			var cam = LuaUtils.cameraFromString(camera);
			cam.shake(intensity, duration);
			if (cam == game.camHUD && game.camEdgeHUD != null) game.camEdgeHUD.shake(intensity, duration);
			else if (cam == game.camOther && game.camEdgeOther != null) game.camEdgeOther.shake(intensity, duration);
		});

		Lua_helper.add_callback(lua, "cameraFlash", function(camera:String, color:String, duration:Float,forced:Bool) {
			var cam = LuaUtils.cameraFromString(camera);
			var col = CoolUtil.colorFromString(color);
			cam.flash(col, duration, null, forced);
			if (cam == game.camHUD && game.camEdgeHUD != null) game.camEdgeHUD.flash(col, duration, null, forced);
			else if (cam == game.camOther && game.camEdgeOther != null) game.camEdgeOther.flash(col, duration, null, forced);
		});
		Lua_helper.add_callback(lua, "cameraFade", function(camera:String, color:String, duration:Float, forced:Bool, ?fadeOut:Bool = false) {
			var cam = LuaUtils.cameraFromString(camera);
			var col = CoolUtil.colorFromString(color);
			cam.fade(col, duration, fadeOut, null, forced);
			if (cam == game.camHUD && game.camEdgeHUD != null) game.camEdgeHUD.fade(col, duration, fadeOut, null, forced);
			else if (cam == game.camOther && game.camEdgeOther != null) game.camEdgeOther.fade(col, duration, fadeOut, null, forced);
		});
		Lua_helper.add_callback(lua, "setRatingPercent", function(value:Float) {
			game.ratingPercent = value;
			game.setOnScripts('rating', game.ratingPercent);
		});
		Lua_helper.add_callback(lua, "setRatingName", function(value:String) {
			game.ratingName = value;
			game.setOnScripts('ratingName', game.ratingName);
		});
		Lua_helper.add_callback(lua, "setRatingFC", function(value:String) {
			game.ratingFC = value;
			game.setOnScripts('ratingFC', game.ratingFC);
		});
		Lua_helper.add_callback(lua, "updateScoreText", function() game.updateScoreText());
		Lua_helper.add_callback(lua, "getMouseX", function(?camera:String = 'game') {
			var cam:FlxCamera = LuaUtils.cameraFromString(camera);
			return FlxG.mouse.getScreenPosition(cam).x;
		});
		Lua_helper.add_callback(lua, "getMouseY", function(?camera:String = 'game') {
			var cam:FlxCamera = LuaUtils.cameraFromString(camera);
			return FlxG.mouse.getScreenPosition(cam).y;
		});

		Lua_helper.add_callback(lua, "getMidpointX", function(variable:String) {
			var split:Array<String> = variable.split('.');
			var obj:FlxObject = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getMidpoint().x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getMidpointY", function(variable:String) {
			var split:Array<String> = variable.split('.');
			var obj:FlxObject = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getMidpoint().y;

			return 0;
		});
		Lua_helper.add_callback(lua, "getGraphicMidpointX", function(variable:String) {
			var split:Array<String> = variable.split('.');
			var obj:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getGraphicMidpoint().x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getGraphicMidpointY", function(variable:String) {
			var split:Array<String> = variable.split('.');
			var obj:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getGraphicMidpoint().y;

			return 0;
		});
		Lua_helper.add_callback(lua, "getScreenPositionX", function(variable:String, ?camera:String = 'game') {
			var split:Array<String> = variable.split('.');
			var obj:FlxObject = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getScreenPosition(LuaUtils.cameraFromString(camera)).x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getScreenPositionY", function(variable:String, ?camera:String = 'game') {
			var split:Array<String> = variable.split('.');
			var obj:FlxObject = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				obj = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}
			if(obj != null) return obj.getScreenPosition(LuaUtils.cameraFromString(camera)).y;

			return 0;
		});
		Lua_helper.add_callback(lua, "characterDance", function(character:String) {
			if(game == null) return;
			switch(character.toLowerCase()) {
				case 'dad': if(game.dad != null) game.dad.dance();
				case 'gf' | 'girlfriend': if(game.gf != null) game.gf.dance();
				default: if(game.boyfriend != null) game.boyfriend.dance();
			}
		});

		inline function resetReusedLuaSprite(spr:ModchartSprite, x:Float, y:Float, clearAnims:Bool)
		{
			FlxTween.cancelTweensOf(spr);
			if (spr.scale != null) FlxTween.cancelTweensOf(spr.scale);
			var targetInst = LuaUtils.getTargetInstance();
			if (targetInst != null && targetInst.members.indexOf(spr) >= 0)
				targetInst.remove(spr, true);
			if (PlayState.instance != null && PlayState.instance.uiGroup != null && PlayState.instance.uiGroup.members.indexOf(spr) >= 0)
				PlayState.instance.uiGroup.remove(spr, true);
			if (clearAnims && spr.animation != null)
				spr.animation.destroyAnimations();
			spr.setPosition(x, y);
			spr.scale.set(1, 1);
			spr.offset.set(0, 0);
			spr.updateHitbox();
			spr.centerOrigin();
			spr.angle = 0;
			spr.alpha = 1;
			spr.visible = true;
			spr.color = FlxColor.WHITE;
			spr.flipX = false;
			spr.flipY = false;
			spr.scrollFactor.set(1, 1);
			spr.blend = null;
			spr.shader = null;
			spr.cameras = null;
			spr.clipRect = null;
			spr.antialiasing = ClientPrefs.data.antialiasing;
			spr.active = true;
			spr.missingLuaImage = false;
		}

		Lua_helper.add_callback(lua, "makeLuaSprite", function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0) {
			tag = tag.replace('.', '');
			if (PlayState.instance != null && PlayState.instance.isNotesOnlyMode())
			{
				LuaUtils.destroyObject(tag);
				var stubSpr = new ModchartSprite(x, y);
				stubSpr.visible = false;
				stubSpr.active = true;
				MusicBeatState.getVariables().set(tag, stubSpr);
				PlayState.instance.legacyLuaSprites.set(tag, stubSpr);
				return;
			}
			if (image != null && image.length > 0)
			{
				var existing:Dynamic = MusicBeatState.getVariables().get(tag);
				if (existing != null && Std.isOfType(existing, ModchartSprite))
				{
					var existingSpr:ModchartSprite = cast existing;
					if (existingSpr.exists && !existingSpr.missingLuaImage && existingSpr._luaImageKey == image)
					{
						resetReusedLuaSprite(existingSpr, x, y, false);
						return;
					}
				}
			}
			LuaUtils.destroyObject(tag);
			var leSprite = new ModchartSprite(x, y);
			if(image != null && image.length > 0)
			{
				var loadedG = Paths.image(image);
				if (loadedG != null)
				{
					leSprite.loadGraphic(loadedG);
				}
				else
				{
					leSprite.missingLuaImage = true;
					leSprite.visible = false;
				}
				leSprite._luaImageKey = image;
			}
			MusicBeatState.getVariables().set(tag, leSprite);
			if (PlayState.instance != null) PlayState.instance.legacyLuaSprites.set(tag, leSprite);
			leSprite.active = true;
		});
		Lua_helper.add_callback(lua, "makeAnimatedLuaSprite", function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0, ?spriteType:String = 'auto') {
			tag = tag.replace('.', '');
			if (PlayState.instance != null && PlayState.instance.isNotesOnlyMode())
			{
				LuaUtils.destroyObject(tag);
				var stubSpr = new ModchartSprite(x, y);
				stubSpr.visible = false;
				stubSpr.active = true;
				MusicBeatState.getVariables().set(tag, stubSpr);
				PlayState.instance.legacyLuaSprites.set(tag, stubSpr);
				return;
			}
			if (image != null && image.length > 0)
			{
				var existing:Dynamic = MusicBeatState.getVariables().get(tag);
				if (existing != null && Std.isOfType(existing, ModchartSprite))
				{
					var existingSpr:ModchartSprite = cast existing;
					if (existingSpr.exists && !existingSpr.missingLuaImage && existingSpr._luaImageKey == image && existingSpr.frames != null)
					{
						resetReusedLuaSprite(existingSpr, x, y, true);
						return;
					}
				}
			}
			var prevShader:flixel.system.FlxAssets.FlxShader = null;
			if (image == null || image.length == 0)
			{
				var existingObj:Dynamic = MusicBeatState.getVariables().get(tag);
				if (existingObj != null && Std.isOfType(existingObj, FlxSprite))
					prevShader = cast(existingObj, FlxSprite).shader;
			}
			LuaUtils.destroyObject(tag);
			var leSprite = new ModchartSprite(x, y);

			if(image != null && image.length > 0)
			{
				var loadedOk:Bool = LuaUtils.loadFrames(leSprite, image, spriteType);
				leSprite._luaImageKey = image;
				if (!loadedOk)
				{
					leSprite.missingLuaImage = true;
					leSprite.visible = false;
				}
			}
			else if (prevShader != null)
			{
				leSprite.shader = prevShader;
			}
			MusicBeatState.getVariables().set(tag, leSprite);
			if (PlayState.instance != null) PlayState.instance.legacyLuaSprites.set(tag, leSprite);
		});

		Lua_helper.add_callback(lua, "makeGraphic", function(obj:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF') {
			var spr:FlxSprite = LuaUtils.getObjectDirectly(obj);
			if (spr != null && PlayState.instance != null && PlayState.instance.isNotesOnlyMode())
			{
				spr.visible = false;
				return;
			}
			if(spr != null) spr.makeGraphic(width, height, CoolUtil.colorFromString(color));
		});
		Lua_helper.add_callback(lua, "addAnimationByPrefix", function(obj:String, name:String, prefix:String, framerate:Float = 24, loop:Bool = true) {
			var obj:FlxSprite = cast LuaUtils.getObjectDirectly(obj);
			if(obj != null && obj.animation != null)
			{
				obj.animation.addByPrefix(name, prefix, framerate, loop);
				if(obj.animation.curAnim == null)
				{
					var dyn:Dynamic = cast obj;
					if(dyn.playAnim != null) dyn.playAnim(name, true);
					else dyn.animation.play(name, true);
				}
				return true;
			}
			return false;
		});

		Lua_helper.add_callback(lua, "addAnimation", function(obj:String, name:String, frames:Any, framerate:Float = 24, loop:Bool = true) {
			return LuaUtils.addAnimByIndices(obj, name, null, frames, framerate, loop);
		});

		Lua_helper.add_callback(lua, "addAnimationByIndices", function(obj:String, name:String, prefix:String, indices:Any, framerate:Float = 24, loop:Bool = false) {
			return LuaUtils.addAnimByIndices(obj, name, prefix, indices, framerate, loop);
		});

		Lua_helper.add_callback(lua, "playAnim", function(obj:String, name:String, ?forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0)
		{
			var obj:Dynamic = LuaUtils.getObjectDirectly(obj);
			if(obj == null) return false;
			if(Std.isOfType(obj, objects.Character) && PlayState.instance != null && PlayState.instance.isOnlineMatch())
			{
				var ch:objects.Character = cast obj;
				if (!PlayState.instance.allowOnlineScriptCharAnim(ch, name, forced))
					return true;
				ch.playAnim(name, forced, reverse, startFrame);
				var playedName = ch.getAnimationName();
				if (playedName != null && playedName.length > 0)
					PlayState.instance.broadcastOnlineScriptCharAnim(ch, playedName, forced);
				return true;
			}
			if(obj.playAnim != null)
			{
				obj.playAnim(name, forced, reverse, startFrame);
				return true;
			}
			else
			{
				if(obj.anim != null) obj.anim.play(name, forced, reverse, startFrame); //FlxAnimate
				else obj.animation.play(name, forced, reverse, startFrame);
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "addOffset", function(obj:String, anim:String, x:Float, y:Float) {
			var obj:Dynamic = LuaUtils.getObjectDirectly(obj);
			if(obj != null && obj.addOffset != null)
			{
				obj.addOffset(anim, x, y);
				return true;
			}
			return false;
		});

		Lua_helper.add_callback(lua, "setScrollFactor", function(obj:String, scrollX:Float, scrollY:Float) {
			if(game.getLuaObject(obj) != null) {
				game.getLuaObject(obj).scrollFactor.set(scrollX, scrollY);
				return;
			}

			var object:FlxObject = Reflect.getProperty(LuaUtils.getTargetInstance(), obj);
			if(object != null) {
				object.scrollFactor.set(scrollX, scrollY);
			}
		});
		Lua_helper.add_callback(lua, "addLuaSprite", function(tag:String, ?inFront:Bool = false) {
			var mySprite:FlxSprite = MusicBeatState.getVariables().get(tag);
			if(mySprite == null) return;

			var instance = LuaUtils.getTargetInstance();
			var alreadyInUiGroup:Bool = (PlayState.instance != null && PlayState.instance.uiGroup != null && PlayState.instance.uiGroup.members.indexOf(mySprite) >= 0);
			if(inFront)
			{
				if(instance.members.indexOf(mySprite) < 0 && !alreadyInUiGroup)
					instance.add(mySprite);
			}
			else
			{
				if(PlayState.instance == null || !PlayState.instance.isDead)
				{
					if(instance.members.indexOf(mySprite) < 0 && !alreadyInUiGroup)
						instance.insert(instance.members.indexOf(LuaUtils.getLowestCharacterGroup()), mySprite);
				}
				else
				{
					if(GameOverSubstate.instance.members.indexOf(mySprite) < 0)
						GameOverSubstate.instance.insert(GameOverSubstate.instance.members.indexOf(GameOverSubstate.instance.boyfriend), mySprite);
				}
			}
		});
		Lua_helper.add_callback(lua, "setGraphicSize", function(obj:String, x:Float, y:Float = 0, updateHitbox:Bool = true) {
			if(game.getLuaObject(obj)!=null) {
				var shit:FlxSprite = game.getLuaObject(obj);
				if (shit.frameWidth > 0 && shit.frameHeight > 0)
				{
					shit.setGraphicSize(x, y);
					if(updateHitbox) shit.updateHitbox();
				}
				return;
			}

			var split:Array<String> = obj.split('.');
			var poop:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				poop = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(poop != null) {
				if (poop.frameWidth > 0 && poop.frameHeight > 0)
				{
					poop.setGraphicSize(x, y);
					if(updateHitbox) poop.updateHitbox();
				}
				return;
			}
			luaTrace('setGraphicSize: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "scaleObject", function(obj:String, x:Float, y:Float, updateHitbox:Bool = true) {
			if(game.getLuaObject(obj)!=null) {
				var shit:FlxSprite = game.getLuaObject(obj);
				shit.scale.set(x, y);
				if(updateHitbox) shit.updateHitbox();
				return;
			}

			var split:Array<String> = obj.split('.');
			var poop:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				poop = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(poop != null) {
				poop.scale.set(x, y);
				if(updateHitbox) poop.updateHitbox();
				return;
			}
			luaTrace('scaleObject: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "updateHitbox", function(obj:String) {
			if(game.getLuaObject(obj)!=null) {
				var shit:FlxSprite = game.getLuaObject(obj);
				shit.updateHitbox();
				return;
			}

			var split:Array<String> = obj.split('.');
			var poop:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				poop = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(poop != null) {
				poop.updateHitbox();
				return;
			}
			luaTrace('updateHitbox: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});

		Lua_helper.add_callback(lua, "removeLuaSprite", function(tag:String, destroy:Bool = true, ?group:String = null) {
			var obj:FlxSprite = LuaUtils.getObjectDirectly(tag);
			if(obj == null || obj.destroy == null)
				return;
			// Psych 0.7.3 parity: never let removeLuaSprite('dad'/'gf'/'boyfriend') destroy PlayState characters.
			var ps = PlayState.instance;
			if (ps != null && !ps.legacyLuaSprites.exists(tag) && Std.isOfType(obj, objects.Character))
			{
				var chObj:objects.Character = cast obj;
				if (chObj == ps.boyfriend || chObj == ps.dad || chObj == ps.gf)
					return;
				for (charMap in [ps.boyfriendMap, ps.dadMap, ps.gfMap])
				{
					if (charMap != null)
					{
						for (mc in charMap)
							if (mc == chObj) return;
					}
				}
			}
			
			var groupObj:Dynamic = null;
			if(group == null) groupObj = LuaUtils.getTargetInstance();
			else groupObj = LuaUtils.getObjectDirectly(group);

			groupObj.remove(obj, true);
			if (group == null && PlayState.instance != null && PlayState.instance.uiGroup != null && PlayState.instance.uiGroup.members.indexOf(obj) >= 0)
				PlayState.instance.uiGroup.remove(obj, true);
			if(destroy)
			{
				FlxTween.cancelTweensOf(obj);
				MusicBeatState.getVariables().remove(tag);
				if (PlayState.instance != null) PlayState.instance.legacyLuaSprites.remove(tag);
				#if VIDEOS_ALLOWED
				if (Std.isOfType(obj, hxvlc.flixel.FlxVideoSprite))
				{
					try { cast(obj, hxvlc.flixel.FlxVideoSprite).stop(); } catch (_:Dynamic) {}
				}
				#end
				obj.destroy();
			}
		});

		Lua_helper.add_callback(lua, "unloadImage", function(image:String) {
			return Paths.unloadImage(image);
		});

		Lua_helper.add_callback(lua, "flushMemory", function() {
			Paths.clearUnusedMemory(true);
		});

		Lua_helper.add_callback(lua, "unloadCharacter", function(name:String, ?type:String = 'dad') {
			if (PlayState.instance == null || name == null || name.length == 0) return false;
			var ps = PlayState.instance;
			var tLow = (type != null) ? type.toLowerCase().trim() : 'dad';
			var map:Map<String, Character> = null;
			var activeChar:Character = null;
			if (tLow == 'bf' || tLow == 'boyfriend') { map = ps.boyfriendMap; activeChar = ps.boyfriend; }
			else if (tLow == 'gf' || tLow == 'girlfriend') { map = ps.gfMap; activeChar = ps.gf; }
			else { map = ps.dadMap; activeChar = ps.dad; }
			if (map == null || !map.exists(name)) return false;
			var target:Character = map.get(name);
			if (target == null || target == activeChar) return false;
			var imgKey:String = (target.graphic != null && target.graphic.key != null) ? target.graphic.key : null;
			map.remove(name);
			try { target.kill(); } catch (_:Dynamic) {}
			if (ps.boyfriendGroup != null) ps.boyfriendGroup.remove(target, true);
			if (ps.dadGroup != null) ps.dadGroup.remove(target, true);
			if (ps.gfGroup != null) ps.gfGroup.remove(target, true);
			try { target.destroy(); } catch (_:Dynamic) {}
			if (imgKey != null)
			{
				var shared = false;
				for (c in [ps.boyfriend, ps.dad, ps.gf])
					if (c != null && c.graphic != null && c.graphic.key == imgKey) { shared = true; break; }
				if (!shared && !Paths.dumpExclusions.contains(imgKey))
				{
					var g = Paths.currentTrackedAssets.get(imgKey);
					Paths.currentTrackedAssets.remove(imgKey);
					Paths.localTrackedAssets.remove(imgKey);
					if (g != null) Paths.destroyGraphic(g);
				}
			}
			return true;
		});

		Lua_helper.add_callback(lua, "luaSpriteExists", function(tag:String) {
			var obj:FlxSprite = MusicBeatState.getVariables().get(tag);
			return (obj != null && (Std.isOfType(obj, ModchartSprite) || Std.isOfType(obj, ModchartAnimateSprite)));
		});
		Lua_helper.add_callback(lua, "luaTextExists", function(tag:String) {
			var obj:FlxText = MusicBeatState.getVariables().get(tag);
			return (obj != null && Std.isOfType(obj, FlxText));
		});
		Lua_helper.add_callback(lua, "luaSoundExists", function(tag:String) {
			var obj:FlxSound = MusicBeatState.getVariables().get('sound_$tag');
			return (obj != null && Std.isOfType(obj, FlxSound));
		});

		Lua_helper.add_callback(lua, "setHealthBarColors", function(left:String, right:String) {
			var left_color:Null<FlxColor> = null;
			var right_color:Null<FlxColor> = null;
			if (left != null && left != '')
				left_color = CoolUtil.colorFromString(left);
			if (right != null && right != '')
				right_color = CoolUtil.colorFromString(right);
			if(game != null && game.healthBar != null)
				game.healthBar.setColors(left_color, right_color);
		});
		Lua_helper.add_callback(lua, "setTimeBarColors", function(left:String, right:String) {
			var left_color:Null<FlxColor> = null;
			var right_color:Null<FlxColor> = null;
			if (left != null && left != '')
				left_color = CoolUtil.colorFromString(left);
			if (right != null && right != '')
				right_color = CoolUtil.colorFromString(right);
			if(game != null && game.timeBar != null)
				game.timeBar.setColors(left_color, right_color);
		});

		Lua_helper.add_callback(lua, "setObjectCamera", function(obj:String, camera:String = 'game') {
			var real:FlxBasic = game.getLuaObject(obj);
			if(real != null) {
				var targetCam = LuaUtils.cameraFromString(camera);
				real.cameras = [targetCam];
				backend.WidescreenUtil.recenterOnCameraChange(real, targetCam);
				return true;
			}

			var split:Array<String> = obj.split('.');
			var object:FlxBasic = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				object = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(object != null) {
				var targetCam = LuaUtils.cameraFromString(camera);
				object.cameras = [targetCam];
				backend.WidescreenUtil.recenterOnCameraChange(object, targetCam);
				return true;
			}
			luaTrace("setObjectCamera: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setBlendMode", function(obj:String, blend:String = '') {
			var real:FlxSprite = game.getLuaObject(obj);
			if(real != null) {
				real.blend = LuaUtils.blendModeFromString(blend);
				return true;
			}

			var split:Array<String> = obj.split('.');
			var spr:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(spr != null) {
				spr.blend = LuaUtils.blendModeFromString(blend);
				return true;
			}
			luaTrace("setBlendMode: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "screenCenter", function(obj:String, pos:String = 'xy') {
			var spr:FlxObject = game.getLuaObject(obj);

			if(spr==null){
				var split:Array<String> = obj.split('.');
				spr = LuaUtils.getObjectDirectly(split[0]);
				if(split.length > 1) {
					spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
				}
			}

			if(spr != null)
			{
				switch(pos.trim().toLowerCase())
				{
					case 'x':
						backend.WidescreenUtil.screenCenterOnCamera(spr, X);
						return;
					case 'y':
						backend.WidescreenUtil.screenCenterOnCamera(spr, Y);
						return;
					default:
						backend.WidescreenUtil.screenCenterOnCamera(spr, XY);
						return;
				}
			}
			luaTrace("screenCenter: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "objectsOverlap", function(obj1:String, obj2:String) {
			var namesArray:Array<String> = [obj1, obj2];
			var objectsArray:Array<FlxBasic> = [];
			for (i in 0...namesArray.length)
			{
				var real:FlxBasic = game.getLuaObject(namesArray[i]);
				if(real != null)
					objectsArray.push(real);
				else
					objectsArray.push(Reflect.getProperty(LuaUtils.getTargetInstance(), namesArray[i]));
			}
			return (!objectsArray.contains(null) && FlxG.overlap(objectsArray[0], objectsArray[1]));
		});
		Lua_helper.add_callback(lua, "getPixelColor", function(obj:String, x:Int, y:Int) {
			var split:Array<String> = obj.split('.');
			var spr:FlxSprite = LuaUtils.getObjectDirectly(split[0]);
			if(split.length > 1) {
				spr = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1]);
			}

			if(spr != null && spr.pixels != null)
				return Paths.readBitmapPixel(spr.pixels, x, y, true, spr.graphic);
			return FlxColor.BLACK;
		});
		Lua_helper.add_callback(lua, "startDialogue", function(dialogueFile:String, ?music:String = null) {
			var path:String;
			var songPath = Paths.formatToSongPath(Song.loadedSongName);
			#if TRANSLATIONS_ALLOWED
			path = Paths.getPath('data/$songPath/${dialogueFile}_${ClientPrefs.data.language}.json', TEXT);
			#if MODS_ALLOWED
			if(!FileSystem.exists(path))
			#else
			if(!Assets.exists(path, TEXT))
			#end
			#end
				path = Paths.getPath('data/$songPath/$dialogueFile.json', TEXT);

			luaTrace('startDialogue: Trying to load dialogue: ' + path);

			#if MODS_ALLOWED
			if(FileSystem.exists(path))
			#else
			if(Assets.exists(path, TEXT))
			#end
			{
				var shit:DialogueFile = DialogueBoxPsych.parseDialogue(path);
				if(shit.dialogue.length > 0)
				{
					game.startDialogue(shit, music);
					luaTrace('startDialogue: Successfully loaded dialogue', false, false, FlxColor.GREEN);
					return true;
				}
				else luaTrace('startDialogue: Your dialogue file is badly formatted!', false, false, FlxColor.RED);
			}
			else
			{
				luaTrace('startDialogue: Dialogue file not found', false, false, FlxColor.RED);
				if(game.endingSong)
					game.endSong();
				else
					game.startCountdown();
			}
			return false;
		});
		Lua_helper.add_callback(lua, "startVideo", function(videoFile:String, ?canSkip:Dynamic = null, ?forMidSong:Dynamic = null, ?shouldLoop:Dynamic = false, ?playOnLoad:Dynamic = true) {
			inline function parseOptBool(v:Dynamic, def:Bool):Bool
			{
				if (v == null) return def;
				if (Std.isOfType(v, Bool)) return (v == true);
				var s:String = Std.string(v).trim().toLowerCase();
				if (s.length == 0) return def;
				if (s == 'true' || s == '1') return true;
				if (s == 'false' || s == '0') return false;
				return def;
			}
			var inOnlineMatch:Bool = online.OnlineManager.isInMatch();
			var songPlayingNow:Bool = (game != null && !game.startingSong && !game.endingSong);
			var effMidSong:Bool = (forMidSong != null && Std.string(forMidSong).trim().length > 0)
				? parseOptBool(forMidSong, songPlayingNow)
				: songPlayingNow;
			if (inOnlineMatch)
			{
				// skip pre-song / post-song cutscenes in online so countdowns never desync
				// while always playing mid-song videos (songPlayingNow) in lockstep without freezing inputs
				if (!songPlayingNow) return false;
				effMidSong = true;
			}
			var effCanSkip:Bool = (inOnlineMatch || (effMidSong && canSkip == null)) ? false : parseOptBool(canSkip, !effMidSong);
			var effLoop:Bool = parseOptBool(shouldLoop, false);
			var effPlayOnLoad:Bool = parseOptBool(playOnLoad, true);
			#if VIDEOS_ALLOWED
			if(videoFile != null && videoFile.trim().length > 0 && FileSystem.exists(Paths.video(videoFile)))
			{
				if(game.videoCutscene != null)
				{
					game.remove(game.videoCutscene);
					game.videoCutscene.destroy();
					game.videoCutscene = null;
				}
				game.videoCutscene = game.startVideo(videoFile, effMidSong, effCanSkip, effLoop, effPlayOnLoad);
				return true;
			}
			else if (!inOnlineMatch)
			{
				luaTrace('startVideo: Video file not found: ' + videoFile, false, false, FlxColor.RED);
			}
			return false;

			#else
			PlayState.instance.inCutscene = true;
			new FlxTimer().start(0.1, function(tmr:FlxTimer)
			{
				PlayState.instance.inCutscene = false;
				if(game.endingSong)
					game.endSong();
				else
					game.startCountdown();
			});
			return true;
			#end
		});

		Lua_helper.add_callback(lua, "playMusic", function(sound:String, ?volume:Float = 1, ?loop:Bool = false) {
			if (PlayState.instance != null && PlayState.instance.isOnlineMatch())
				return;
			FlxG.sound.playMusic(Paths.music(sound), volume, loop);
		});
		Lua_helper.add_callback(lua, "playSound", function(sound:String, ?volume:Float = 1, ?tag:String = null, ?loop:Bool = false) {
			if(tag != null && tag.length > 0)
			{
				var originalTag:String = tag;
				tag = LuaUtils.formatVariable('sound_$tag');
				var variables = MusicBeatState.getVariables();
				var oldSnd = variables.get(tag);
				if(oldSnd != null)
				{
					oldSnd.stop();
					oldSnd.destroy();
				}

				var sndObj = Paths.sound(sound);
				if (sndObj != null)
				{
					variables.set(tag, FlxG.sound.play(sndObj, volume, loop, null, true, function()
					{
						if(!loop) variables.remove(tag);
						if(game != null) game.callOnLuas('onSoundFinished', [originalTag]);
					}));
					return tag;
				}
				return null;
			}
			var sndObj = Paths.sound(sound);
			if (sndObj != null) FlxG.sound.play(sndObj, volume);
			return null;
		});
		Lua_helper.add_callback(lua, "stopSound", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					FlxG.sound.music.stop();
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var variables = MusicBeatState.getVariables();
				var snd:FlxSound = variables.get(tag);
				if(snd != null)
				{
					snd.stop();
					variables.remove(tag);
				}
			}
		});
		Lua_helper.add_callback(lua, "pauseSound", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					FlxG.sound.music.pause();
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null) snd.pause();
			}
		});
		Lua_helper.add_callback(lua, "resumeSound", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					FlxG.sound.music.play();
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null) snd.play();
			}
		});
		Lua_helper.add_callback(lua, "soundFadeIn", function(tag:String, duration:Float, fromValue:Float = 0, toValue:Float = 1) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					FlxG.sound.music.fadeIn(duration, fromValue, toValue);
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null)
					snd.fadeIn(duration, fromValue, toValue);
			}
		});
		Lua_helper.add_callback(lua, "soundFadeOut", function(tag:String, duration:Float, toValue:Float = 0) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					FlxG.sound.music.fadeOut(duration, toValue);
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null)
					snd.fadeOut(duration, toValue);
			}
		});
		Lua_helper.add_callback(lua, "soundFadeCancel", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null && FlxG.sound.music.fadeTween != null)
					FlxG.sound.music.fadeTween.cancel();
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null && snd.fadeTween != null)
					snd.fadeTween.cancel();
			}
		});
		Lua_helper.add_callback(lua, "getSoundVolume", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
					return FlxG.sound.music.volume;
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null) return snd.volume;
			}
			return 0;
		});
		Lua_helper.add_callback(lua, "setSoundVolume", function(tag:String, value:Float) {
			if(tag == null || tag.length < 1)
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				if(FlxG.sound.music != null)
				{
					FlxG.sound.music.volume = value;
					return;
				}
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null) snd.volume = value;
			}
		});
		Lua_helper.add_callback(lua, "getSoundTime", function(tag:String) {
			if(tag == null || tag.length < 1)
			{
				return FlxG.sound.music != null ? FlxG.sound.music.time : 0;
			}
			tag = LuaUtils.formatVariable('sound_$tag');
			var snd:FlxSound = MusicBeatState.getVariables().get(tag);
			return snd != null ? snd.time : 0;
		});
		Lua_helper.add_callback(lua, "setSoundTime", function(tag:String, value:Float) {
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
				{
					FlxG.sound.music.time = value;
					return;
				}
			}
			else
			{
				tag = LuaUtils.formatVariable('sound_$tag');
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null) snd.time = value;
			}
		});
		Lua_helper.add_callback(lua, "getSoundPitch", function(tag:String) {
			#if FLX_PITCH
			tag = LuaUtils.formatVariable('sound_$tag');
			var snd:FlxSound = MusicBeatState.getVariables().get(tag);
			return snd != null ? snd.pitch : 1;
			#else
			luaTrace("getSoundPitch: Sound Pitch is not supported on this platform!", false, false, FlxColor.RED);
			return 1;
			#end
		});
		Lua_helper.add_callback(lua, "setSoundPitch", function(tag:String, value:Float, ?doPause:Bool = false) {
			#if FLX_PITCH
			var rawTag:String = tag;
			var psPitch = PlayState.instance;
			var isOnlinePitchLock = (psPitch != null && psPitch.isOnlineMatch());
			if (isOnlinePitchLock && (rawTag == null || rawTag.length < 1))
				return;
			tag = LuaUtils.formatVariable('sound_$tag');
			var snd:FlxSound = MusicBeatState.getVariables().get(tag);
			if (isOnlinePitchLock && (snd == FlxG.sound.music || (psPitch != null && (snd == psPitch.vocals || snd == psPitch.opponentVocals))))
				return;
			if(snd != null)
			{
				var wasResumed:Bool = snd.playing;
				if (doPause) snd.pause();
				snd.pitch = value;
				if (doPause && wasResumed) snd.play();
			}
			
			if(tag == null || tag.length < 1)
			{
				if(FlxG.sound.music != null)
				{
					var wasResumed:Bool = FlxG.sound.music.playing;
					if (doPause) FlxG.sound.music.pause();
					FlxG.sound.music.pitch = value;
					if (doPause && wasResumed) FlxG.sound.music.play();
					return;
				}
			}
			else
			{
				var snd:FlxSound = MusicBeatState.getVariables().get(tag);
				if(snd != null)
				{
					var wasResumed:Bool = snd.playing;
					if (doPause) snd.pause();
					snd.pitch = value;
					if (doPause && wasResumed) snd.play();
				}
			}
			#else
			luaTrace("setSoundPitch: Sound Pitch is not supported on this platform!", false, false, FlxColor.RED);
			#end
		});

		// mod settings
		addLocalCallback("getModSetting", function(saveTag:String, ?modName:String = null) {
			#if MODS_ALLOWED
			if(modName == null)
			{
				if(this.modFolder == null)
				{
					FunkinLua.luaTrace('getModSetting: Argument #2 is null and script is not inside a packed Mod folder!', false, false, FlxColor.RED);
					return null;
				}
				modName = this.modFolder;
			}
			return LuaUtils.getModSetting(saveTag, modName);
			#else
			luaTrace("getModSetting: Mods are disabled in this build!", false, false, FlxColor.RED);
			#end
		});
		//

		Lua_helper.add_callback(lua, "debugPrint", function(text:Dynamic = '', color:String = 'WHITE') PlayState.instance.addTextToDebug(text, CoolUtil.colorFromString(color)));

		addLocalCallback("close", function() {
			closed = true;
			trace('Closing script $scriptName');
			return closed;
		});

		#if DISCORD_ALLOWED DiscordClient.addLuaCallbacks(lua); #end
		#if ACHIEVEMENTS_ALLOWED Achievements.addLuaCallbacks(lua); #end
		#if TRANSLATIONS_ALLOWED Language.addLuaCallbacks(lua); #end
		HScript.implement(this);
		#if flxanimate FlxAnimateFunctions.implement(this); #end
		ReflectionFunctions.implement(this);
		TextFunctions.implement(this);
		ExtraFunctions.implement(this);
		CustomSubstate.implement(this);
		ShaderFunctions.implement(this);
		DeprecatedFunctions.implement(this);

		for (name => func in customFunctions)
		{
			if(func != null)
				Lua_helper.add_callback(lua, name, func);
		}

		try{
			var onDisk = FileSystem.exists(scriptName);
			var isAsset = !onDisk && Assets.exists(scriptName, TEXT);
			var isString = !onDisk && !isAsset;
			var result = 0;
			var luaSourceForScan:String = null;
			if(onDisk)
			{
				var bytes:haxe.io.Bytes = File.getBytes(scriptName);
				if(bytes != null && bytes.length >= 3 && bytes.get(0) == 0xEF && bytes.get(1) == 0xBB && bytes.get(2) == 0xBF)
				{
					var stripped:String = bytes.sub(3, bytes.length - 3).toString();
					luaSourceForScan = stripped;
					var utf8Len:Int = haxe.io.Bytes.ofString(stripped).length;
					result = LuaL.loadbuffer(lua, stripped, utf8Len, '@' + scriptName);
					if(result == 0)
						result = Lua.pcall(lua, 0, Lua.LUA_MULTRET, 0);
				}
				else
				{
					if(bytes != null) luaSourceForScan = bytes.toString();
					result = LuaL.dofile(lua, scriptName);
				}
			}
			else if(isAsset)
			{
				var assetCode:String = backend.CoolUtil.stripBom(Assets.getText(scriptName));
				luaSourceForScan = assetCode;
				var utf8Len:Int = haxe.io.Bytes.ofString(assetCode).length;
				result = LuaL.loadbuffer(lua, assetCode, utf8Len, '@' + scriptName);
				if(result == 0)
					result = Lua.pcall(lua, 0, Lua.LUA_MULTRET, 0);
			}
			else
			{
				var cleanScript:String = backend.CoolUtil.stripBom(scriptName);
				luaSourceForScan = cleanScript;
				result = LuaL.dostring(lua, cleanScript);
			}
			hasUnscaledUpdateHealth = detectUnscaledUpdateHealth(luaSourceForScan);
			legacyGoodNoteHitPreGuard = detectLegacyNoteHitPreGuard(luaSourceForScan, 'goodNoteHitPre');
			legacyOppNoteHitPreGuard = detectLegacyNoteHitPreGuard(luaSourceForScan, 'opponentNoteHitPre');

			var resultStr:String = (result != 0) ? Lua.tostring(lua, -1) : null;
			if(resultStr == null && result != 0)
				resultStr = Lua.tostring(lua, result);
			if(resultStr != null && result != 0) {
				trace(resultStr);
				#if windows
				if (!online.OnlineManager.isInMatch())
					backend.CoolUtil.showAlert(resultStr, 'Error on lua script!');
				else
					trace('[OnlineLua] Suppressed blocking alert for $scriptName: $resultStr');
				#else
				if (!online.OnlineManager.isInMatch())
					luaTrace('$scriptName\n$resultStr', true, false, FlxColor.RED);
				else
					trace('[OnlineLua] $scriptName: $resultStr');
				#end
				stop();
				return;
			}
			if(isString) scriptName = 'unknown';
		} catch(e:Dynamic) {
			trace(e);
			return;
		}
		trace('lua file loaded succesfully:' + scriptName);

		call('onCreate', []);
	}

	//main
	public var lastCalledFunction:String = '';
	public static var lastCalledScript:FunkinLua = null;
	public var hasUnscaledUpdateHealth:Bool = false;
	public var legacyGoodNoteHitPreGuard:Bool = false;
	public var legacyOppNoteHitPreGuard:Bool = false;
	public static var activeUpdateLua:FunkinLua = null;
	public static var activeUpdateElapsed:Float = 0.0;

	static function detectLegacyNoteHitPreGuard(src:String, fnName:String):Bool
	{
		if (src == null || src.length == 0 || src.indexOf(fnName) == -1 || src.indexOf('Function_Stop') == -1)
			return false;
		var headRe = new EReg('\\bfunction\\s+' + fnName + '\\s*\\([^\\)]*\\)', '');
		if (!headRe.match(src))
			return false;
		var mp = headRe.matchedPos();
		var pos:Int = mp.pos + mp.len;
		var depth = 1;
		var bodyBuf = new StringBuf();
		var tail = src.substr(pos);
		var tokRe = ~/\b(function|if|for|while|repeat|do|end|until)\b/g;
		var lines = tail.split('\n');
		for (rawLine in lines)
		{
			var cIdx:Int = rawLine.indexOf('--');
			var line:String = (cIdx >= 0) ? rawLine.substr(0, cIdx) : rawLine;
			// strip quoted strings only for block-depth token counting so property names like 'noAnimation' stay visible
			var tokLine = ~/"[^"\\]*(?:\\.[^"\\]*)*"/g.replace(line, '""');
			tokLine = ~/'[^'\\]*(?:\\.[^'\\]*)*'/g.replace(tokLine, "''");
			var scanPos = 0;
			var endedHere = false;
			while (tokRe.matchSub(tokLine, scanPos))
			{
				var tok = tokRe.matched(1);
				var tp = tokRe.matchedPos();
				scanPos = tp.pos + tp.len;
				if (tok == 'function' || tok == 'if' || tok == 'for' || tok == 'while' || tok == 'repeat')
					depth++;
				else if (tok == 'end' || tok == 'until')
				{
					depth--;
					if (depth <= 0)
					{
						bodyBuf.add(line.substr(0, Std.int(Math.min(line.length, tp.pos))));
						bodyBuf.add('\n');
						endedHere = true;
						break;
					}
				}
			}
			if (endedHere) break;
			bodyBuf.add(line);
			bodyBuf.add('\n');
		}
		var body:String = bodyBuf.toString();
		if (!~/\breturn\s+Function_Stop\b/.match(body))
			return false;
		// Respect any script that filters by noteType (e.g. gimmick notes) or replaces note hit behavior
		var bodyLow = body.toLowerCase();
		if (bodyLow.indexOf('notetype') >= 0 || bodyLow.indexOf('letype') >= 0)
			return false;
		if (bodyLow.indexOf('wasgoodhit') >= 0 || bodyLow.indexOf('ignorenote') >= 0
			|| bodyLow.indexOf('removefromgroup') >= 0 || bodyLow.indexOf('kill(') >= 0
			|| bodyLow.indexOf('destroy(') >= 0 || bodyLow.indexOf('songscore') >= 0
			|| bodyLow.indexOf('addscore') >= 0 || bodyLow.indexOf('setscore') >= 0
			|| bodyLow.indexOf('health') >= 0 || bodyLow.indexOf('notemiss') >= 0)
			return false;
		// must look like a PE 0.7.3 early-return guard around animation/holdTimer helpers or song/stage gating
		var isAnimHelper = (bodyLow.indexOf('noanimation') >= 0 || bodyLow.indexOf('holdtimer') >= 0);
		var isSongStageGuard = (bodyLow.indexOf('songname') >= 0 || bodyLow.indexOf('curstage') >= 0);
		return isAnimHelper && isSongStageGuard;
	}

	static function detectUnscaledUpdateHealth(src:String):Bool
	{
		if (src == null || src.length == 0) return false;
		if (src.indexOf('onUpdate') == -1) return false;
		var low = src.toLowerCase();
		if (low.indexOf('health') == -1) return false;

		var hasHealthMutation = false;
		var dtReg:EReg = ~/\bdt\b/;
		for (rawLine in src.split('\n'))
		{
			var cIdx:Int = rawLine.indexOf('--');
			var line:String = (cIdx >= 0) ? rawLine.substr(0, cIdx) : rawLine;
			if (line.length < 8) continue;
			var lLow = line.toLowerCase();
			var mutatesHealth = lLow.indexOf("setproperty('health'") != -1
				|| lLow.indexOf('setproperty("health"') != -1
				|| lLow.indexOf("setproperty( 'health'") != -1
				|| lLow.indexOf('setproperty( "health"') != -1
				|| lLow.indexOf('sethealth(') != -1
				|| lLow.indexOf('addhealth(') != -1;
			if (mutatesHealth)
			{
				if (lLow.indexOf('elapsed') != -1 || lLow.indexOf('framerate') != -1 || lLow.indexOf('fps') != -1 || dtReg.match(lLow))
					return false;
				hasHealthMutation = true;
			}
		}
		return hasHealthMutation;
	}

	public static inline function getActiveUpdateFpsScale():Float
	{
		if (activeUpdateLua == null || !activeUpdateLua.hasUnscaledUpdateHealth) return 1.0;
		var el:Float = activeUpdateElapsed;
		if (Math.isNaN(el) || el <= 0.0) return 1.0;
		var scale = FlxMath.bound(60.0 * el, 0.12, 2.5);
		if (Math.abs(scale - 1.0) < 0.05) return 1.0;
		return scale;
	}

	public static inline function normalizeUpdateHealthSet(curHealth:Float, newHealth:Float):Float
	{
		if (Math.isNaN(newHealth) || Math.isNaN(curHealth)) return newHealth;
		var scale:Float = getActiveUpdateFpsScale();
		if (scale == 1.0) return newHealth;
		if (newHealth <= 0.0001 || newHealth >= 2.0) return newHealth;
		var delta:Float = newHealth - curHealth;
		if (Math.abs(delta) <= 0.000001 || Math.abs(delta) > 0.08) return newHealth;
		return curHealth + delta * scale;
	}

	public static inline function normalizeUpdateHealthDelta(delta:Float):Float
	{
		if (Math.isNaN(delta)) return delta;
		var scale:Float = getActiveUpdateFpsScale();
		if (scale == 1.0) return delta;
		if (Math.abs(delta) <= 0.000001 || Math.abs(delta) > 0.08) return delta;
		return delta * scale;
	}

	public function hasFunction(func:String):Bool {
		if(closed || lua == null || func == null || func.length == 0) return false;
		try {
			Lua.getglobal(lua, func);
			var isFn = (Lua.type(lua, -1) == Lua.LUA_TFUNCTION);
			Lua.pop(lua, 1);
			return isFn;
		} catch (_:Dynamic) {
			return false;
		}
	}

	public function call(func:String, args:Array<Dynamic>):Dynamic {
		if(closed) return LuaUtils.Function_Continue;

		lastCalledFunction = func;
		lastCalledScript = this;
		var trackFpsHealth:Bool = hasUnscaledUpdateHealth && (func == 'onUpdate' || func == 'onUpdatePost') && args != null && args.length > 0;
		var prevUpdateLua:FunkinLua = activeUpdateLua;
		var prevUpdateElapsed:Float = activeUpdateElapsed;
		try {
			if(lua == null) return LuaUtils.Function_Continue;

			Lua.getglobal(lua, func);
			var type:Int = Lua.type(lua, -1);

			if (type != Lua.LUA_TFUNCTION) {
				if (type > Lua.LUA_TNIL)
					luaTrace("ERROR (" + func + "): attempt to call a " + LuaUtils.typeToString(type) + " value", false, false, FlxColor.RED);

				Lua.pop(lua, 1);
				return LuaUtils.Function_Continue;
			}

			if (trackFpsHealth)
			{
				activeUpdateLua = this;
				activeUpdateElapsed = Std.parseFloat(Std.string(args[0]));
			}
			for (arg in args) Convert.toLua(lua, arg);
			var status:Int = Lua.pcall(lua, args.length, 1, 0);
			if (trackFpsHealth)
			{
				activeUpdateLua = prevUpdateLua;
				activeUpdateElapsed = prevUpdateElapsed;
			}

			// Checks if it's not successful, then show a error.
			if (status != Lua.LUA_OK) {
				var error:String = getErrorMessage(status);
				luaTrace("ERROR (" + func + "): " + error, false, false, FlxColor.RED);
				return LuaUtils.Function_Continue;
			}

			// If successful, pass and then return the result.
			var result:Dynamic = cast Convert.fromLua(lua, -1);
			if (result == null) result = LuaUtils.Function_Continue;

			Lua.pop(lua, 1);
			if(closed) stop();
			return result;
		}
		catch (e:Dynamic) {
			if (trackFpsHealth)
			{
				activeUpdateLua = prevUpdateLua;
				activeUpdateElapsed = prevUpdateElapsed;
			}
			trace(e);
		}
		return LuaUtils.Function_Continue;
	}

	public function set(variable:String, data:Dynamic) {
		if(lua == null) {
			return;
		}

		Convert.toLua(lua, data);
		Lua.setglobal(lua, variable);
	}

	public function stop() {
		closed = true;
		if (lastCalledScript == this) lastCalledScript = null;
		if (activeUpdateLua == this) activeUpdateLua = null;
		if (callbacks != null) callbacks.clear();
		if (runtimeShaders != null) runtimeShaders.clear();

		if(lua == null) {
			return;
		}
		Lua.close(lua);
		lua = null;
		#if HSCRIPT_ALLOWED
		if(hscript != null)
		{
			hscript.destroy();
			hscript = null;
		}
		#end
	}

	function resolvePortedStrumTweenTargets(vars:String, allowScaleSuffix:Bool = false):Array<StrumNote>
	{
		if (vars == null || PlayState.instance == null || !PlayState.instance.isPortedMultikey) return null;
		var ps = PlayState.instance;
		var kc:Int = ps.getStrumKeyCount();
		if (kc == 4) return null;
		var work:String = vars;
		if (allowScaleSuffix && work.endsWith('.scale'))
			work = work.substring(0, work.length - '.scale'.length);
		var grp:String = null;
		var prefLen = 0;
		if (work.startsWith('playerStrums.members[')) { grp = 'playerStrums'; prefLen = 'playerStrums.members['.length; }
		else if (work.startsWith('opponentStrums.members[')) { grp = 'opponentStrums'; prefLen = 'opponentStrums.members['.length; }
		else if (work.startsWith('strumLineNotes.members[')) { grp = 'strumLineNotes'; prefLen = 'strumLineNotes.members['.length; }
		else return null;
		if (!work.endsWith(']')) return null;
		var idxVal:Null<Int> = Std.parseInt(work.substring(prefLen, work.length - 1).trim());
		if (idxVal == null) return null;
		var isPlr = false;
		var dir4 = -1;
		if (grp == 'strumLineNotes' && idxVal >= 0 && idxVal < 8)
		{
			isPlr = (idxVal >= 4);
			dir4 = idxVal % 4;
		}
		else if ((grp == 'playerStrums' || grp == 'opponentStrums') && idxVal >= 0 && idxVal < 4)
		{
			isPlr = (grp == 'playerStrums');
			dir4 = idxVal;
		}
		else return null;
		var sGrp = isPlr ? ps.playerStrums : ps.opponentStrums;
		if (sGrp == null || sGrp.members == null) return null;
		var lanes = backend.ManiaUtil.getPortedLanesForDir4(kc, dir4);
		var out:Array<StrumNote> = [];
		for (lane in lanes)
		{
			if (lane >= 0 && lane < sGrp.members.length && sGrp.members[lane] != null)
				out.push(sGrp.members[lane]);
		}
		return out.length > 0 ? out : null;
	}

	function oldTweenFunction(tag:String, vars:String, tweenValue:Any, duration:Float, ease:String, funcName:String)
	{
		if (ReflectionFunctions.isModchartLocked() && vars != null
			&& (vars.indexOf('strumLineNotes') != -1 || vars.indexOf('playerStrums') != -1 || vars.indexOf('opponentStrums') != -1))
			return null;
		if (ReflectionFunctions.isModchartLocked() && vars != null && (vars == 'camHUD' || vars == 'hud' || vars.startsWith('camHUD.') || vars == 'camNotes' || vars.startsWith('camNotes.')))
		{
			if (funcName == 'doTweenX' || funcName == 'doTweenY' || funcName == 'doTweenAngle' || funcName == 'doTweenAlpha' || funcName == 'doTweenZoom')
				return null;
		}
		var isScalePropTween:Bool = (vars != null && vars.endsWith('.scale') && (funcName == 'doTweenX' || funcName == 'doTweenY'));
		var portedTargets:Array<StrumNote> = resolvePortedStrumTweenTargets(vars, isScalePropTween);
		if (portedTargets != null && portedTargets.length > 0 && (isScalePropTween || funcName != 'doTweenX'))
		{
			if (tag != null) LuaUtils.cancelTween(tag);
			var originalTag:String = tag;
			var baseTag:String = (tag != null) ? LuaUtils.formatVariable('tween_$tag') : null;
			var variables = MusicBeatState.getVariables();
			var easeFn = LuaUtils.getTweenEaseByString(ease);
			var psRef = PlayState.instance;
			for (ti in 0...portedTargets.length)
			{
				var subTag:String = (baseTag != null) ? (ti == 0 ? baseTag : (baseTag + '__mk_' + ti)) : null;
				var tweenTarget:Dynamic = isScalePropTween ? portedTargets[ti].scale : portedTargets[ti];
				var perTweenVal:Dynamic = tweenValue;
				if (isScalePropTween && psRef != null)
				{
					var r:Float = psRef.getPortedStrumScaleRatio(portedTargets[ti]);
					perTweenVal = {};
					if (Reflect.hasField(tweenValue, 'x')) Reflect.setField(perTweenVal, 'x', Reflect.field(tweenValue, 'x') * r);
					if (Reflect.hasField(tweenValue, 'y')) Reflect.setField(perTweenVal, 'y', Reflect.field(tweenValue, 'y') * r);
				}
				var twn = FlxTween.tween(tweenTarget, perTweenVal, duration, {ease: easeFn,
					onComplete: function(t:FlxTween)
					{
						if (subTag != null) variables.remove(subTag);
						if (ti == 0 && originalTag != null && PlayState.instance != null)
							PlayState.instance.callOnLuas('onTweenCompleted', [originalTag, vars]);
					}
				});
				if (subTag != null) variables.set(subTag, twn);
			}
			return baseTag;
		}
		var target:Dynamic = LuaUtils.tweenPrepare(tag, vars);
		if (target != null && PlayState.instance != null && CustomSubstate.instance == null && (vars == 'boyfriend' || vars == 'dad'))
		{
			var dxVirt:Float = PlayState.instance.getOnlineLockedCharVirtDelta(target, 'x');
			var dyVirt:Float = PlayState.instance.getOnlineLockedCharVirtDelta(target, 'y');
			if (dxVirt != 0.0 || dyVirt != 0.0)
			{
				var adj:Dynamic = {};
				for (fld in Reflect.fields(tweenValue))
				{
					var fv:Dynamic = Reflect.field(tweenValue, fld);
					if (fld == 'x' && dxVirt != 0.0)
					{
						var fx:Float = Std.parseFloat(Std.string(fv));
						if (Math.isFinite(fx)) fv = fx + dxVirt;
					}
					else if (fld == 'y' && dyVirt != 0.0)
					{
						var fy:Float = Std.parseFloat(Std.string(fv));
						if (Math.isFinite(fy)) fv = fy + dyVirt;
					}
					Reflect.setField(adj, fld, fv);
				}
				tweenValue = adj;
			}
		}
		var variables = MusicBeatState.getVariables();
		if(target != null)
		{
			if(tag != null)
			{
				var originalTag:String = tag;
				tag = LuaUtils.formatVariable('tween_$tag');
				variables.set(tag, FlxTween.tween(target, tweenValue, duration, {ease: LuaUtils.getTweenEaseByString(ease),
					onComplete: function(twn:FlxTween)
					{
						variables.remove(tag);
						if(PlayState.instance != null) PlayState.instance.callOnLuas('onTweenCompleted', [originalTag, vars]);
					}
				}));
			}
			else FlxTween.tween(target, tweenValue, duration, {ease: LuaUtils.getTweenEaseByString(ease)});
			return tag;
		}
		else luaTrace('$funcName: Couldnt find object: $vars', false, false, FlxColor.RED);
		return null;
	}

	function noteTweenFunction(tag:String, note:Int, data:Dynamic, duration:Float, ease:String)
	{
		if(PlayState.instance == null || ReflectionFunctions.isModchartLocked()) return null;
		var ps = PlayState.instance;
		if (ps.strumLineNotes == null || ps.strumLineNotes.length == 0) return null;

		var targets:Array<StrumNote> = [];
		var targetDatas:Array<Dynamic> = [];
		var kc:Int = ps.getStrumKeyCount();
		if (ps.isPortedMultikey && kc != 4 && note >= 0 && note < 8)
		{
			var isPlr = (note >= 4);
			var dir4:Int = note % 4;
			var grp = isPlr ? ps.playerStrums : ps.opponentStrums;
			var primary:Int = backend.ManiaUtil.getPortedPrimaryLane(kc, dir4);
			var basePrimaryX:Float = ps.getPortedSideBaseX(isPlr, primary);
			var hasX:Bool = (data != null && Reflect.hasField(data, 'x'));
			var rawX:Float = hasX ? Std.parseFloat(Std.string(Reflect.field(data, 'x'))) : 0.0;
			var use4kRef = false;
			var delta4k = 0.0;
			if (hasX && !Math.isNaN(rawX) && kc > 4 && Math.abs(rawX - basePrimaryX) > 25.0)
			{
				var hudOff4 = states.PlayState.getHudWidth() * 0.5;
				var opp4X = states.PlayState.STRUM_X + 50.0 + objects.Note.swagWidth * dir4;
				var plr4X:Float = opp4X + hudOff4;
				var mid4X = states.PlayState.STRUM_X_MIDDLESCROLL + 50.0 + objects.Note.swagWidth * dir4 + hudOff4;
				if (Math.abs(rawX - opp4X) <= 32.0 || Math.abs(rawX - plr4X) <= 32.0 || Math.abs(rawX - mid4X) <= 32.0)
				{
					use4kRef = true;
					delta4k = rawX - ps.getPorted4kRefX(isPlr, dir4);
				}
			}
			var lanes = backend.ManiaUtil.getPortedLanesForDir4(kc, dir4);
			for (lane in lanes)
			{
				var sn:StrumNote = (grp != null && lane >= 0 && lane < grp.length) ? grp.members[lane] : null;
				if (sn == null) continue;
				if (hasX && !Math.isNaN(rawX) && (use4kRef || lane != primary))
				{
					var cloned:Dynamic = Reflect.copy(data);
					var tx:Float = use4kRef
						? (ps.getPortedSideBaseX(isPlr, lane) + delta4k)
						: (rawX + (ps.getPortedSideBaseX(isPlr, lane) - basePrimaryX));
					Reflect.setField(cloned, 'x', tx);
					targets.push(sn);
					targetDatas.push(cloned);
				}
				else
				{
					targets.push(sn);
					targetDatas.push(data);
				}
			}
		}
		else
		{
			var strumNote:StrumNote = ps.strumLineNotes.members[note % ps.strumLineNotes.length];
			if (strumNote != null)
			{
				targets.push(strumNote);
				targetDatas.push(data);
			}
		}
		if (targets.length == 0) return null;

		var cancelsAlpha:Bool = (data != null && Reflect.hasField(data, 'alpha'));
		var easeFn = LuaUtils.getTweenEaseByString(ease);
		if(tag != null)
		{
			var originalTag:String = tag;
			tag = LuaUtils.formatVariable('tween_$tag');
			LuaUtils.cancelTween(tag);

			var variables = MusicBeatState.getVariables();
			for (ti in 0...targets.length)
			{
				var sn = targets[ti];
				var td = targetDatas[ti];
				if (cancelsAlpha)
					FlxTween.cancelTweensOf(sn, ['alpha']);
				if (ti == 0)
				{
					variables.set(tag, FlxTween.tween(sn, td, duration, {ease: easeFn,
						onComplete: function(twn:FlxTween)
						{
							variables.remove(tag);
							if(PlayState.instance != null) PlayState.instance.callOnLuas('onTweenCompleted', [originalTag]);
						}
					}));
				}
				else
				{
					var subTag = tag + '__mk_' + sn.ID;
					variables.set(subTag, FlxTween.tween(sn, td, duration, {ease: easeFn,
						onComplete: function(twn:FlxTween)
						{
							variables.remove(subTag);
						}
					}));
				}
			}
			return tag;
		}
		else
		{
			for (ti in 0...targets.length)
			{
				if (cancelsAlpha)
					FlxTween.cancelTweensOf(targets[ti], ['alpha']);
				FlxTween.tween(targets[ti], targetDatas[ti], duration, {ease: easeFn});
			}
		}
		return null;
	}

	public static function luaTrace(text:String, ignoreCheck:Bool = false, deprecated:Bool = false, color:FlxColor = FlxColor.WHITE) {
		if(ignoreCheck || getBool('luaDebugMode')) {
			if(deprecated && !getBool('luaDeprecatedWarnings')) {
				return;
			}
			if (online.OnlineManager.isInMatch() && color == FlxColor.RED && text != null)
			{
				var low = text.toLowerCase();
				if (low.indexOf('anim') >= 0 || low.indexOf('character') >= 0 || low.indexOf('playanim') >= 0 || low.indexOf('null object') >= 0)
				{
					trace('[OnlineLua] $text');
					return;
				}
			}
			#if sys
			if (color == FlxColor.RED && text != null)
				online.OnlineModSync.addTechLog('LUA', text, true);
			#end
			if (PlayState.instance != null)
				PlayState.instance.addTextToDebug(text, color);
		}
	}

	public static function getBool(variable:String) {
		if(lastCalledScript == null) return false;

		var lua:State = lastCalledScript.lua;
		if(lua == null) return false;

		var result:String = null;
		Lua.getglobal(lua, variable);
		result = Convert.fromLua(lua, -1);
		Lua.pop(lua, 1);

		if(result == null) {
			return false;
		}
		return (result == 'true');
	}

	function findScript(scriptFile:String, ext:String = '.lua')
	{
		if(!scriptFile.endsWith(ext)) scriptFile += ext;
		var path:String = Paths.getPath(scriptFile, TEXT);
		#if MODS_ALLOWED
		if(FileSystem.exists(path))
		#else
		if(Assets.exists(path, TEXT))
		#end
		{
			return path;
		}
		#if MODS_ALLOWED
		else if(FileSystem.exists(scriptFile))
		#else
		else if(Assets.exists(scriptFile, TEXT))
		#end
		{
			return scriptFile;
		}
		return null;
	}

	public function getErrorMessage(status:Int):String {
		var v:String = Lua.tostring(lua, -1);
		Lua.pop(lua, 1);

		if (v != null) v = v.trim();
		if (v == null || v == "") {
			switch(status) {
				case Lua.LUA_ERRRUN: return "Runtime Error";
				case Lua.LUA_ERRMEM: return "Memory Allocation Error";
				case Lua.LUA_ERRERR: return "Critical Error";
			}
			return "Unknown Error";
		}

		return v;
		return null;
	}

	public function addLocalCallback(name:String, myFunction:Dynamic)
	{
		callbacks.set(name, myFunction);
		Lua_helper.add_callback(lua, name, null); //just so that it gets called
	}

	#if (!flash && sys)
	public var runtimeShaders:Map<String, Array<String>> = new Map<String, Array<String>>();
	#end

	public function initLuaShader(name:String)
	{
		if(!ClientPrefs.data.shaders) return false;

		#if (!flash && sys)
		if(runtimeShaders.exists(name))
		{
			var shaderData:Array<String> = runtimeShaders.get(name);
			if(shaderData != null && (shaderData[0] != null || shaderData[1] != null))
			{
				luaTrace('Shader $name was already initialized!');
				return true;
			}
		}

		var foldersToCheck:Array<String> = [Paths.getSharedPath('shaders/')];
		#if MODS_ALLOWED
		function resolveShadersDir(rootDir:String):String
		{
			var exact = rootDir + 'shaders/';
			if (FileSystem.exists(exact)) return exact;
			#if (sys && !windows)
			var ciHit = Paths.resolveCaseInsensitiveInRoot(rootDir, 'shaders/');
			if (ciHit != null) return ciHit.endsWith('/') ? ciHit : (ciHit + '/');
			#end
			return exact;
		}
		if(!Mods.onlineStrictCacheOnly)
		{
			foldersToCheck.push(resolveShadersDir(Paths.mods('')));
			if(Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
				foldersToCheck.insert(0, resolveShadersDir(Paths.mods(Mods.currentModDirectory + '/')));

			for(mod in Mods.getGlobalMods())
				foldersToCheck.insert(0, resolveShadersDir(Paths.mods(mod + '/')));
		}

		if(Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
			foldersToCheck.insert(0, resolveShadersDir(Mods.onlineModCacheRoot));
		#end

		for (folder in foldersToCheck)
		{
			var fragPath:String = states.PlayState.findShaderFile(folder, name, 'frag');
			var vertPath:String = states.PlayState.findShaderFile(folder, name, 'vert');
			var found = false;
			var frag:String = null;
			var vert:String = null;

			if (fragPath != null)
			{
				frag = Paths.readText(fragPath);
				if (frag != null) found = true;
			}

			if (vertPath != null)
			{
				vert = Paths.readText(vertPath);
				if (vert != null) found = true;
			}

			if(found)
			{
				runtimeShaders.set(name, [frag, vert]);
				//trace('Found shader $name!');
				return true;
			}
		}
		luaTrace('Missing shader $name .frag AND .vert files!', false, false, FlxColor.RED);
		#else
		luaTrace('This platform doesn\'t support Runtime Shaders!', false, false, FlxColor.RED);
		#end
		return false;
	}
}
#end
