package psychlua;

import flixel.util.FlxSave;
import openfl.utils.Assets;

//
// Things to trivialize some dumb stuff like splitting strings on older Lua
//

class ExtraFunctions
{
	public static function implement(funk:FunkinLua)
	{
		var lua:State = funk.lua;
		
		// Keyboard & Gamepads
		Lua_helper.add_callback(lua, "keyboardJustPressed", function(name:String) {
			var up = name != null ? name.toUpperCase().trim() : '';
			if ((up == 'SPACE' || up == 'SHIFT') && PlayState.instance != null && PlayState.instance.shouldMirrorRemoteBfMechInput())
				return PlayState.instance.isOnlineRemoteBfMechKey(up, true);
			return Reflect.getProperty(FlxG.keys.justPressed, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 0) #end;
		});
		Lua_helper.add_callback(lua, "keyboardPressed", function(name:String) {
			var up = name != null ? name.toUpperCase().trim() : '';
			if ((up == 'SPACE' || up == 'SHIFT') && PlayState.instance != null && PlayState.instance.shouldMirrorRemoteBfMechInput())
				return PlayState.instance.isOnlineRemoteBfMechKey(up, false);
			return Reflect.getProperty(FlxG.keys.pressed, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 1) #end;
		});
		Lua_helper.add_callback(lua, "keyboardReleased", function(name:String) return Reflect.getProperty(FlxG.keys.justReleased, name) == true #if mobile || mobile.TouchHitbox.checkExtraKey(name, 2) #end);

		Lua_helper.add_callback(lua, "anyGamepadJustPressed", function(name:String) return FlxG.gamepads.anyJustPressed(name));
		Lua_helper.add_callback(lua, "anyGamepadPressed", function(name:String) FlxG.gamepads.anyPressed(name));
		Lua_helper.add_callback(lua, "anyGamepadReleased", function(name:String) return FlxG.gamepads.anyJustReleased(name));

		Lua_helper.add_callback(lua, "gamepadAnalogX", function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return 0.0;

			return controller.getXAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		Lua_helper.add_callback(lua, "gamepadAnalogY", function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return 0.0;

			return controller.getYAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		Lua_helper.add_callback(lua, "gamepadJustPressed", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.justPressed, name) == true;
		});
		Lua_helper.add_callback(lua, "gamepadPressed", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.pressed, name) == true;
		});
		Lua_helper.add_callback(lua, "gamepadReleased", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null) return false;

			return Reflect.getProperty(controller.justReleased, name) == true;
		});

		Lua_helper.add_callback(lua, "keyJustPressed", function(name:String = '') {
			name = name.toLowerCase().trim();
			if (name == 'pause' && online.OnlineManager.isInMatch()) return false;
			if ((name == 'space' || name == 'shift') && PlayState.instance != null && PlayState.instance.shouldMirrorRemoteBfMechInput())
				return PlayState.instance.isOnlineRemoteBfMechKey(name.toUpperCase(), true);
			switch(name) {
				case 'left': return PlayState.instance.controls.NOTE_LEFT_P #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustPressed('ui_left')) #end;
				case 'down': return PlayState.instance.controls.NOTE_DOWN_P #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustPressed('ui_down')) #end;
				case 'up': return PlayState.instance.controls.NOTE_UP_P #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustPressed('ui_up')) #end;
				case 'right': return PlayState.instance.controls.NOTE_RIGHT_P #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustPressed('ui_right')) #end;
				default: return PlayState.instance.controls.justPressed(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 0) #end;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "keyPressed", function(name:String = '') {
			name = name.toLowerCase().trim();
			if (name == 'pause' && online.OnlineManager.isInMatch()) return false;
			switch(name) {
				case 'left': return PlayState.instance.controls.NOTE_LEFT #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isPressed('ui_left')) #end;
				case 'down': return PlayState.instance.controls.NOTE_DOWN #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isPressed('ui_down')) #end;
				case 'up': return PlayState.instance.controls.NOTE_UP #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isPressed('ui_up')) #end;
				case 'right': return PlayState.instance.controls.NOTE_RIGHT #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isPressed('ui_right')) #end;
				default: return PlayState.instance.controls.pressed(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 1) #end;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "keyReleased", function(name:String = '') {
			name = name.toLowerCase().trim();
			switch(name) {
				case 'left': return PlayState.instance.controls.NOTE_LEFT_R #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustReleased('ui_left')) #end;
				case 'down': return PlayState.instance.controls.NOTE_DOWN_R #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustReleased('ui_down')) #end;
				case 'up': return PlayState.instance.controls.NOTE_UP_R #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustReleased('ui_up')) #end;
				case 'right': return PlayState.instance.controls.NOTE_RIGHT_R #if mobile || (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustReleased('ui_right')) #end;
				default: return PlayState.instance.controls.justReleased(name) #if mobile || mobile.TouchHitbox.checkExtraKey(name, 2) #end;
			}
			return false;
		});

		// Save data management
		Lua_helper.add_callback(lua, "initSaveData", function(name:String, ?folder:String = 'psychenginemods') {
			var variables = MusicBeatState.getVariables();
			if(!variables.exists('save_$name'))
			{
				var save = new FlxSave();
				// folder goes unused for flixel 5 users. @BeastlyGhost
				save.bind(name, CoolUtil.getSavePath() + '/' + folder);
				variables.set('save_$name', save);
				return;
			}
			FunkinLua.luaTrace('initSaveData: Save file already initialized: ' + name);
		});
		Lua_helper.add_callback(lua, "flushSaveData", function(name:String) {
			var variables = MusicBeatState.getVariables();
			if(variables.exists('save_$name'))
			{
				variables.get('save_$name').flush();
				return;
			}
			FunkinLua.luaTrace('flushSaveData: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "getDataFromSave", function(name:String, field:String, ?defaultValue:Dynamic = null) {
			var variables = MusicBeatState.getVariables();
			if(variables.exists('save_$name'))
			{
				var saveData = variables.get('save_$name').data;
				if(Reflect.hasField(saveData, field))
					return Reflect.field(saveData, field);
				else
					return defaultValue;
			}
			FunkinLua.luaTrace('getDataFromSave: Save file not initialized: ' + name, false, false, FlxColor.RED);
			return defaultValue;
		});
		Lua_helper.add_callback(lua, "setDataFromSave", function(name:String, field:String, value:Dynamic) {
			var variables = MusicBeatState.getVariables();
			if(variables.exists('save_$name'))
			{
				Reflect.setField(variables.get('save_$name').data, field, value);
				return;
			}
			FunkinLua.luaTrace('setDataFromSave: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "eraseSaveData", function(name:String)
		{
			var variables = MusicBeatState.getVariables();
			if (variables.exists('save_$name'))
			{
				variables.get('save_$name').erase();
				return;
			}
			FunkinLua.luaTrace('eraseSaveData: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});

		// File management
		Lua_helper.add_callback(lua, "checkFileExists", function(filename:String, ?absolute:Bool = false) {
			if (filename == null) return false;
			if (FunkinLua.isOnlineSandboxed(funk.scriptName))
			{
				var norm = filename.replace('\\', '/');
				if (absolute || norm.indexOf('..') >= 0 || norm.indexOf(':') >= 0 || norm.startsWith('/'))
					return false;
			}
			#if MODS_ALLOWED
			if(absolute) return FileSystem.exists(filename);

			return FileSystem.exists(Paths.getPath(filename, TEXT));

			#else
			if(absolute) return Assets.exists(filename, TEXT);

			return Assets.exists(Paths.getPath(filename, TEXT));
			#end
		});
		Lua_helper.add_callback(lua, "saveFile", function(path:String, content:String, ?absolute:Bool = false)
		{
			if (FunkinLua.isOnlineSandboxed(funk.scriptName))
			{
				trace('[OnlineSandbox] Blocked Lua saveFile($path)');
				return false;
			}
			try {
				#if MODS_ALLOWED
				if(!absolute)
					File.saveContent(Paths.mods(path), content);
				else
				#end
					File.saveContent(path, content);

				return true;
			} catch (e:Dynamic) {
				FunkinLua.luaTrace("saveFile: Error trying to save " + path + ": " + e, false, false, FlxColor.RED);
			}
			return false;
		});
		Lua_helper.add_callback(lua, "deleteFile", function(path:String, ?ignoreModFolders:Bool = false, ?absolute:Bool = false)
		{
			if (FunkinLua.isOnlineSandboxed(funk.scriptName))
			{
				trace('[OnlineSandbox] Blocked Lua deleteFile($path)');
				return false;
			}
			try {
				var lePath:String = path;
				if(!absolute) lePath = Paths.getPath(path, TEXT, !ignoreModFolders);
				if(FileSystem.exists(lePath))
				{
					FileSystem.deleteFile(lePath);
					return true;
				}
			} catch (e:Dynamic) {
				FunkinLua.luaTrace("deleteFile: Error trying to delete " + path + ": " + e, false, false, FlxColor.RED);
			}
			return false;
		});
		Lua_helper.add_callback(lua, "getTextFromFile", function(path:String, ?ignoreModFolders:Bool = false) {
			if (path == null) return null;
			if (FunkinLua.isOnlineSandboxed(funk.scriptName))
			{
				var norm = path.replace('\\', '/');
				if (norm.indexOf('..') >= 0 || norm.indexOf(':') >= 0 || norm.startsWith('/'))
					return null;
			}
			return Paths.getTextFromFile(path, ignoreModFolders);
		});
		Lua_helper.add_callback(lua, "directoryFileList", function(folder:String) {
			var list:Array<String> = [];
			if (folder == null) return list;
			if (FunkinLua.isOnlineSandboxed(funk.scriptName))
			{
				var norm = folder.replace('\\', '/');
				if (norm.indexOf('..') >= 0 || norm.indexOf(':') >= 0 || norm.startsWith('/'))
					return list;
				var allowedPrefix = (norm.startsWith('mods/') || norm.startsWith('assets/') || norm.startsWith('modsCache/'));
				if (!allowedPrefix) return list;
			}
			#if sys
			if(FileSystem.exists(folder)) {
				for (folder in Mods.readSortedDirectory(folder)) {
					if (!list.contains(folder)) {
						list.push(folder);
					}
				}
			}
			#end
			return list;
		});

		// String tools
		Lua_helper.add_callback(lua, "stringStartsWith", function(str:String, start:String) {
			return str.startsWith(start);
		});
		Lua_helper.add_callback(lua, "stringEndsWith", function(str:String, end:String) {
			return str.endsWith(end);
		});
		Lua_helper.add_callback(lua, "stringSplit", function(str:String, split:String) {
			return str.split(split);
		});
		Lua_helper.add_callback(lua, "stringTrim", function(str:String) {
			return str.trim();
		});

		// Randomization
		Lua_helper.add_callback(lua, "getRandomInt", function(min:Int, max:Int = FlxMath.MAX_VALUE_INT, exclude:String = '') {
			var excludeArray:Array<String> = exclude.split(',');
			var toExclude:Array<Int> = [];
			for (i in 0...excludeArray.length)
			{
				if (exclude == '') break;
				toExclude.push(Std.parseInt(excludeArray[i].trim()));
			}
			return FlxG.random.int(min, max, toExclude);
		});
		Lua_helper.add_callback(lua, "getRandomFloat", function(min:Float, max:Float = 1, exclude:String = '') {
			var excludeArray:Array<String> = exclude.split(',');
			var toExclude:Array<Float> = [];
			for (i in 0...excludeArray.length)
			{
				if (exclude == '') break;
				toExclude.push(Std.parseFloat(excludeArray[i].trim()));
			}
			return FlxG.random.float(min, max, toExclude);
		});
		Lua_helper.add_callback(lua, "getRandomBool", function(chance:Float = 50) {
			return FlxG.random.bool(chance);
		});
	}
}
