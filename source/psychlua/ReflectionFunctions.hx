package psychlua;

import Type.ValueType;
import haxe.Constraints;

import substates.GameOverSubstate;

//
// Functions that use a high amount of Reflections, which are somewhat CPU intensive
// These functions are held together by duct tape
//

class ReflectionFunctions
{
	static var _missingGroupLogCounts:Map<String, Int> = new Map();

	static function resolveCompatClass(classVar:String):Dynamic
	{
		if (classVar == null) return null;
		var cls:Dynamic = Type.resolveClass(classVar);
		if (cls != null) return cls;
		switch (classVar.trim())
		{
			case 'ClientPrefs': return backend.ClientPrefs;
			case 'Conductor': return backend.Conductor;
			case 'Paths': return backend.Paths;
			case 'Song': return backend.Song;
			case 'CoolUtil': return backend.CoolUtil;
			case 'WeekData': return backend.WeekData;
			case 'Highscore': return backend.Highscore;
			case 'Difficulty': return backend.Difficulty;
			case 'StageData': return backend.StageData;
			case 'Mods': return backend.Mods;
			case 'Controls': return backend.Controls;
			#if DISCORD_ALLOWED
			case 'DiscordClient': return backend.DiscordClient;
			#end
			case 'MusicBeatState': return backend.MusicBeatState;
			case 'MusicBeatSubstate': return backend.MusicBeatSubstate;
			case 'PlayState': return states.PlayState;
			case 'MainMenuState': return states.MainMenuState;
			case 'FreeplayState': return states.FreeplayState;
			case 'StoryMenuState': return states.StoryMenuState;
			case 'TitleState': return states.TitleState;
			case 'LoadingState': return states.LoadingState;
			case 'OptionsState': return options.OptionsState;
			case 'Character': return objects.Character;
			case 'Note': return objects.Note;
			case 'StrumNote': return objects.StrumNote;
			case 'HealthIcon': return objects.HealthIcon;
			case 'Alphabet': return objects.Alphabet;
			case 'GameOverSubstate': return substates.GameOverSubstate;
			case 'PauseSubState': return substates.PauseSubState;
			case 'FlxG': return flixel.FlxG;
			case 'FlxSprite': return flixel.FlxSprite;
			case 'FlxTween': return flixel.tweens.FlxTween;
			case 'FlxEase': return flixel.tweens.FlxEase;
			case 'FlxTimer': return flixel.util.FlxTimer;
			case 'FlxMath': return flixel.math.FlxMath;
			case 'Application': return lime.app.Application;
			case 'Lib': return openfl.Lib;
			case 'Main': return Main;
			case 'VideoSpriteManager' | 'backend.VideoSpriteManager': return backend.VideoSpriteManager;
			case 'tjson.TJSON' | 'TJSON': return tjson.TJSON;
			case 'haxe.Json' | 'Json': return haxe.Json;
		}
		if (classVar.indexOf('.') < 0)
		{
			for (pkg in ['backend.', 'states.', 'objects.', 'substates.', 'psychlua.', 'shaders.', 'flixel.', 'flixel.text.', 'flixel.util.', 'flixel.math.', 'flixel.tweens.'])
			{
				cls = Type.resolveClass(pkg + classVar);
				if (cls != null) return cls;
			}
		}
		return null;
	}

	static function unwrapClientPrefsTarget(classVar:String, myClass:Dynamic, split:Array<String>):{target:Dynamic, split:Array<String>}
	{
		if ((classVar == 'ClientPrefs' || classVar == 'backend.ClientPrefs')
			&& split != null && split.length > 0 && split[0] != 'data'
			&& backend.ClientPrefs.data != null)
		{
			var clsFields = Type.getClassFields(backend.ClientPrefs);
			if (clsFields == null || !clsFields.contains(split[0]))
			{
				var dataCls = Type.getClass(backend.ClientPrefs.data);
				var dataFields = dataCls != null ? Type.getInstanceFields(dataCls) : null;
				if (dataFields != null && dataFields.contains(split[0]))
					return {target: backend.ClientPrefs.data, split: split};
			}
		}
		return {target: myClass, split: split};
	}

	static inline function setNotePropFast(note:objects.Note, prop:String, value:Dynamic):Bool
	{
		switch (prop)
		{
			case 'noAnimation': note.noAnimation = (value == true); return true;
			case 'noMissAnimation': note.noMissAnimation = (value == true); return true;
			case 'ignoreNote': note.ignoreNote = (value == true); return true;
			case 'hitCausesMiss': note.hitCausesMiss = (value == true); return true;
			case 'mustPress': note.mustPress = (value == true); return true;
			case 'visible': note.visible = (value == true); return true;
			case 'alpha': note.alpha = Std.parseFloat(Std.string(value)); return true;
			case 'multAlpha': note.multAlpha = Std.parseFloat(Std.string(value)); return true;
			case 'multSpeed': note.multSpeed = Std.parseFloat(Std.string(value)); return true;
			case 'x': note.x = Std.parseFloat(Std.string(value)); return true;
			case 'y': note.y = Std.parseFloat(Std.string(value)); return true;
			case 'angle': note.angle = Std.parseFloat(Std.string(value)); return true;
			case 'offsetX': note.offsetX = Std.parseFloat(Std.string(value)); return true;
			case 'offsetY': note.offsetY = Std.parseFloat(Std.string(value)); return true;
			case 'copyX': note.copyX = (value == true); return true;
			case 'copyY': note.copyY = (value == true); return true;
			case 'copyAlpha': note.copyAlpha = (value == true); return true;
			case 'copyAngle': note.copyAngle = (value == true); return true;
			case 'gfNote': note.gfNote = (value == true); return true;
			case 'blockHit': note.blockHit = (value == true); return true;
			case 'earlyHitMult': note.earlyHitMult = Std.parseFloat(Std.string(value)); return true;
			case 'lateHitMult': note.lateHitMult = Std.parseFloat(Std.string(value)); return true;
			case 'hitHealth': note.hitHealth = Std.parseFloat(Std.string(value)); return true;
			case 'missHealth': note.missHealth = Std.parseFloat(Std.string(value)); return true;
			case 'texture': note.texture = (value != null ? Std.string(value) : ''); return true;
			case 'noteType': note.noteType = (value != null ? Std.string(value) : ''); return true;
			default: return false;
		}
	}

	static inline function getNotePropFast(note:objects.Note, prop:String, outFound:Array<Bool>):Dynamic
	{
		outFound[0] = true;
		switch (prop)
		{
			case 'noAnimation': return note.noAnimation;
			case 'noMissAnimation': return note.noMissAnimation;
			case 'ignoreNote': return note.ignoreNote;
			case 'hitCausesMiss': return note.hitCausesMiss;
			case 'mustPress': return note.mustPress;
			case 'visible': return note.visible;
			case 'alpha': return note.alpha;
			case 'multAlpha': return note.multAlpha;
			case 'multSpeed': return note.multSpeed;
			case 'x': return note.x;
			case 'y': return note.y;
			case 'angle': return note.angle;
			case 'offsetX': return note.offsetX;
			case 'offsetY': return note.offsetY;
			case 'copyX': return note.copyX;
			case 'copyY': return note.copyY;
			case 'copyAlpha': return note.copyAlpha;
			case 'copyAngle': return note.copyAngle;
			case 'gfNote': return note.gfNote;
			case 'blockHit': return note.blockHit;
			case 'noteData': return note.noteData;
			case 'strumTime': return note.strumTime;
			case 'isSustainNote': return note.isSustainNote;
			case 'noteType': return note.noteType;
			case 'texture': return note.texture;
			default:
				outFound[0] = false;
				return null;
		}
	}

	static final _noteFastFound:Array<Bool> = [false];
	static function parsePortedStrumMemberPath(path:String):{group:String, index:Int, rest:String}
	{
		if (path == null) return null;
		var grp:String = null;
		var prefixLen = 0;
		if (path.startsWith('playerStrums.members[')) { grp = 'playerStrums'; prefixLen = 'playerStrums.members['.length; }
		else if (path.startsWith('opponentStrums.members[')) { grp = 'opponentStrums'; prefixLen = 'opponentStrums.members['.length; }
		else if (path.startsWith('strumLineNotes.members[')) { grp = 'strumLineNotes'; prefixLen = 'strumLineNotes.members['.length; }
		else return null;
		var closeIdx:Int = path.indexOf(']', prefixLen);
		if (closeIdx <= prefixLen) return null;
		var idxVal:Null<Int> = Std.parseInt(path.substring(prefixLen, closeIdx).trim());
		if (idxVal == null) return null;
		var rest = path.substring(closeIdx + 1);
		if (rest.startsWith('.')) rest = rest.substring(1);
		return {group: grp, index: idxVal, rest: rest};
	}

	static function remapPortedActiveHitPath(path:String):String
	{
		var psMk = PlayState.instance;
		if (psMk == null || !psMk.isPortedMultikey || CustomSubstate.instance != null) return path;
		var kcMk:Int = psMk.getStrumKeyCount();
		if (kcMk == 4) return path;
		var parsed = parsePortedStrumMemberPath(path);
		if (parsed == null) return path;
		if (psMk._activeLuaHitLane >= 0 && parsed.index == psMk._activeLuaHitDir4
			&& ((parsed.group == 'playerStrums' && psMk._activeLuaHitIsPlayer)
				|| (parsed.group == 'opponentStrums' && !psMk._activeLuaHitIsPlayer)))
		{
			var tail:String = (parsed.rest.length > 0) ? ('.' + parsed.rest) : '';
			return '${parsed.group}.members[${psMk._activeLuaHitLane}]$tail';
		}
		return path;
	}

	static final instanceStr:Dynamic = "##PSYCHLUA_STRINGTOOBJ";
	public static function implement(funk:FunkinLua)
	{
		var lua:State = funk.lua;
		Lua_helper.add_callback(lua, "getProperty", function(variable:String, ?allowMaps:Bool = false):Dynamic {
			if (PlayState.instance != null)
			{
				if (variable == 'unspawnNotes.length')
					return PlayState.instance.unspawnNotes.length;
				if (variable == 'notes.length')
					return PlayState.instance.notes.length;
				if (variable == 'practiceMode' && PlayState.instance.isOnlineMatch())
					return true;
				variable = remapPortedActiveHitPath(variable);
			}
			var split:Array<String> = variable.split('.');
			var targetObjGet:Dynamic = (split.length > 1) ? LuaUtils.getPropertyLoop(split, true, allowMaps) : null;
			var propRes:Dynamic = (split.length > 1)
				? LuaUtils.getVarInArray(targetObjGet, split[split.length-1], allowMaps)
				: LuaUtils.getVarInArray(LuaUtils.getTargetInstance(), variable, allowMaps);
			if (split.length == 2 && PlayState.instance != null && CustomSubstate.instance == null && (split[1] == 'x' || split[1] == 'y'))
			{
				var virtDeltaGet:Float = PlayState.instance.getOnlineLockedCharVirtDelta(targetObjGet, split[1]);
				if (virtDeltaGet != 0.0 && Std.isOfType(propRes, Float))
					propRes = (cast propRes : Float) - virtDeltaGet;
			}
			if (PlayState.instance != null && PlayState.instance.isPortedMultikey && CustomSubstate.instance == null && PlayState.instance.getStrumKeyCount() != 4)
			{
				var parsedRead = parsePortedStrumMemberPath(variable);
				if (parsedRead != null && (parsedRead.rest == 'scale.x' || parsedRead.rest == 'scale.y'))
				{
					var rGrp = parsedRead.group == 'playerStrums' ? PlayState.instance.playerStrums : (parsedRead.group == 'opponentStrums' ? PlayState.instance.opponentStrums : PlayState.instance.strumLineNotes);
					var rSn = (rGrp != null && parsedRead.index >= 0 && parsedRead.index < rGrp.members.length) ? rGrp.members[parsedRead.index] : null;
					if (rSn != null) return PlayState.instance.unconvertPortedStrumScale(rSn, propRes);
				}
			}
			return propRes;
		});
		Lua_helper.add_callback(lua, "setProperty", function(variable:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false):Dynamic {
			if (variable == 'health' && CustomSubstate.instance == null && PlayState.instance != null && FunkinLua.activeUpdateLua != null)
			{
				var hvFps:Float = Std.parseFloat(Std.string(value));
				if (!Math.isNaN(hvFps))
					value = FunkinLua.normalizeUpdateHealthSet(PlayState.instance.health, hvFps);
			}
			if (PlayState.instance != null && PlayState.instance.isOnlineMatch())
			{
				if (variable == 'playbackRate')
					return 1.0;
				else if (variable == 'FlxG.sound.music.pitch' || variable == 'vocals.pitch' || variable == 'opponentVocals.pitch')
					return 1.0;
				else if (variable == 'health')
				{
					var hv:Float = Std.parseFloat(Std.string(value));
					if (Math.isNaN(hv) || hv < 0.2) value = 0.2;
				}
				else if (variable == 'isDead' && value == true)
					return false;
				else if (variable == 'generatedMusic' && !PlayState.instance.endingSong && value == false)
					return @:privateAccess PlayState.instance.generatedMusic;
			}
			if (isModchartLocked() && isVSliceProtectedStrumVar(variable))
				return value;
			if (isModchartLocked() && isOnlineModchartCameraVar(variable))
				return value;
			if (!allowMaps && !allowInstances && PlayState.instance != null && PlayState.instance.isPortedMultikey && CustomSubstate.instance == null)
			{
				var psMk = PlayState.instance;
				var kcMk:Int = psMk.getStrumKeyCount();
				if (kcMk != 4)
				{
					var parsed = parsePortedStrumMemberPath(variable);
					if (parsed != null && parsed.rest.length > 0)
					{
						if (psMk._activeLuaHitLane >= 0 && parsed.index == psMk._activeLuaHitDir4
							&& ((parsed.group == 'playerStrums' && psMk._activeLuaHitIsPlayer)
								|| (parsed.group == 'opponentStrums' && !psMk._activeLuaHitIsPlayer)))
						{
							if (parsed.rest == 'scale.x' || parsed.rest == 'scale.y')
							{
								var actGrp = (parsed.group == 'playerStrums') ? psMk.playerStrums : psMk.opponentStrums;
								var actSn = (actGrp != null && psMk._activeLuaHitLane < actGrp.members.length) ? actGrp.members[psMk._activeLuaHitLane] : null;
								if (actSn != null) value = psMk.convertPortedStrumScale(actSn, value);
							}
							variable = '${parsed.group}.members[${psMk._activeLuaHitLane}].${parsed.rest}';
						}
						else if (parsed.rest.indexOf('.') == -1 || parsed.rest == 'scale.x' || parsed.rest == 'scale.y')
						{
							if (parsed.group == 'strumLineNotes')
							{
								if (parsed.index >= 0 && parsed.index < 8)
									psMk.setPortedStrumGroupProp(parsed.index >= 4, parsed.index % 4, parsed.rest, value, allowMaps);
								return value;
							}
							else if (parsed.group == 'playerStrums' || parsed.group == 'opponentStrums')
							{
								if (parsed.index >= 0 && parsed.index < 4)
									psMk.setPortedStrumGroupProp(parsed.group == 'playerStrums', parsed.index, parsed.rest, value, allowMaps);
								return value;
							}
						}
					}
				}
			}
			var split:Array<String> = variable.split('.');
			if(split.length > 1) {
				var targetObj:Dynamic = LuaUtils.getPropertyLoop(split, true, allowMaps);
				var propKey:String = split[split.length - 1];
				var resolvedVal:Dynamic = allowInstances ? parseInstances(value) : value;
				if (split.length == 2 && PlayState.instance != null && CustomSubstate.instance == null && (propKey == 'x' || propKey == 'y'))
				{
					var virtDeltaSet:Float = PlayState.instance.getOnlineLockedCharVirtDelta(targetObj, propKey);
					if (virtDeltaSet != 0.0)
					{
						var nv:Float = Std.parseFloat(Std.string(resolvedVal));
						if (Math.isFinite(nv)) resolvedVal = nv + virtDeltaSet;
					}
				}
				LuaUtils.setVarInArray(targetObj, propKey, resolvedVal, allowMaps);
				if (propKey == 'camera' && Std.isOfType(targetObj, flixel.FlxBasic) && Std.isOfType(resolvedVal, flixel.FlxCamera))
					backend.WidescreenUtil.recenterOnCameraChange(cast targetObj, cast resolvedVal);
				return value;
			}
			LuaUtils.setVarInArray(LuaUtils.getTargetInstance(), variable, allowInstances ? parseInstances(value) : value, allowMaps);
			return value;
		});
		Lua_helper.add_callback(lua, "getPropertyFromClass", function(classVar:String, variable:String, ?allowMaps:Bool = false):Dynamic {
			if (classVar != null && variable != null && (classVar == 'flixel.FlxG' || classVar == 'FlxG')
				&& PlayState.instance != null)
			{
				if (PlayState.instance.shouldMirrorRemoteBfMechInput())
				{
					if (variable == 'keys.justPressed.SPACE' || variable == 'keys.justPressed.SHIFT')
						return PlayState.instance.isOnlineRemoteBfMechKey(variable.endsWith('SPACE') ? 'SPACE' : 'SHIFT', true);
					if (variable == 'keys.pressed.SPACE' || variable == 'keys.pressed.SHIFT')
						return PlayState.instance.isOnlineRemoteBfMechKey(variable.endsWith('SPACE') ? 'SPACE' : 'SHIFT', false);
				}
				#if mobile
				else if (variable == 'keys.justPressed.SPACE' || variable == 'keys.justPressed.SHIFT')
				{
					var kName = variable.endsWith('SPACE') ? 'SPACE' : 'SHIFT';
					if (mobile.TouchHitbox.checkExtraKey(kName, 0)) return true;
				}
				else if (variable == 'keys.pressed.SPACE' || variable == 'keys.pressed.SHIFT')
				{
					var kName = variable.endsWith('SPACE') ? 'SPACE' : 'SHIFT';
					if (mobile.TouchHitbox.checkExtraKey(kName, 1)) return true;
				}
				#end
			}
			var myClass:Dynamic = resolveCompatClass(classVar);
			if(myClass == null)
			{
				FunkinLua.luaTrace('getPropertyFromClass: Class $classVar not found', false, false, FlxColor.RED);
				return null;
			}

			var split:Array<String> = variable.split('.');
			var resolved = unwrapClientPrefsTarget(classVar, myClass, split);
			var target:Dynamic = resolved.target;
			split = resolved.split;
			if(split.length > 1) {
				var obj:Dynamic = LuaUtils.getVarInArray(target, split[0], allowMaps);
				for (i in 1...split.length-1)
					obj = LuaUtils.getVarInArray(obj, split[i], allowMaps);

				return LuaUtils.getVarInArray(obj, split[split.length-1], allowMaps);
			}
			return LuaUtils.getVarInArray(target, split[0], allowMaps);
		});
		Lua_helper.add_callback(lua, "setPropertyFromClass", function(classVar:String, variable:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false) {
			if (isModchartLocked() && classVar != null && classVar.indexOf('ClientPrefs') != -1 && (variable == 'data.downScroll' || variable == 'data.middleScroll'))
				return value;
			if (PlayState.instance != null && PlayState.instance.isOnlineMatch()
				&& classVar != null && (classVar == 'FlxG' || classVar == 'flixel.FlxG')
				&& (variable == 'timeScale' || variable == 'animationTimeScale' || variable == 'sound.music.pitch'))
				return (1.0 : Dynamic);
			var myClass:Dynamic = resolveCompatClass(classVar);
			if(myClass == null)
			{
				FunkinLua.luaTrace('setPropertyFromClass: Class $classVar not found', false, false, FlxColor.RED);
				return null;
			}

			var split:Array<String> = variable.split('.');
			var resolved = unwrapClientPrefsTarget(classVar, myClass, split);
			var target:Dynamic = resolved.target;
			split = resolved.split;
			if (backend.ClientPrefs.data != null && target == backend.ClientPrefs.data)
			{
				if (split.length == 1 && split[0] == 'notesOnly')
					return (backend.ClientPrefs.data.notesOnly : Dynamic);
				if (split.length == 1 && split[0] == 'gameplaySettings')
					return (backend.ClientPrefs.data.gameplaySettings : Dynamic);
				if (split.length >= 2 && split[0] == 'gameplaySettings' && split[1].toLowerCase() == 'portkeys')
					return ((backend.ClientPrefs.data.gameplaySettings != null ? backend.ClientPrefs.data.gameplaySettings.get('portkeys') : null) : Dynamic);
				if (split.length == 1 && split[0] == 'comboStacking')
				{
					if (PlayState.instance != null)
						PlayState.instance._songComboStackingOverride = (value == true);
					return ((value == true) : Dynamic);
				}
			}
			if(split.length > 1) {
				var obj:Dynamic = LuaUtils.getVarInArray(target, split[0], allowMaps);
				for (i in 1...split.length-1)
					obj = LuaUtils.getVarInArray(obj, split[i], allowMaps);

				LuaUtils.setVarInArray(obj, split[split.length-1], allowInstances ? parseInstances(value) : value, allowMaps);
				return value;
			}
			LuaUtils.setVarInArray(target, split[0], allowInstances ? parseInstances(value) : value, allowMaps);
			return value;
		});
		Lua_helper.add_callback(lua, "getPropertyFromGroup", function(group:String, index:Int, variable:Dynamic, ?allowMaps:Bool = false) {
			if (!allowMaps && PlayState.instance != null && CustomSubstate.instance == null && Std.isOfType(variable, String))
			{
				if (group == 'unspawnNotes')
				{
					var uNotes = PlayState.instance.unspawnNotes;
					if (index >= 0 && index < uNotes.length)
					{
						var n = uNotes[index];
						if (n != null)
						{
							var res = getNotePropFast(n, cast variable, _noteFastFound);
							if (_noteFastFound[0]) return res;
						}
					}
				}
				else if (group == 'notes')
				{
					var m = PlayState.instance.notes.members;
					if (index >= 0 && index < m.length)
					{
						var n = m[index];
						if (n != null)
						{
							var res = getNotePropFast(n, cast variable, _noteFastFound);
							if (_noteFastFound[0]) return res;
						}
					}
				}
			}
			if (group == 'playerStrums' && PlayState.instance != null && PlayState.instance._onlineInLocalGoodNoteHit)
				group = 'opponentStrums';
			if (PlayState.instance != null && PlayState.instance.isPortedMultikey && CustomSubstate.instance == null)
			{
				var psMk = PlayState.instance;
				var kcMk:Int = psMk.getStrumKeyCount();
				if (kcMk != 4)
				{
					if (psMk._activeLuaHitLane >= 0 && index == psMk._activeLuaHitDir4
						&& ((group == 'playerStrums' && psMk._activeLuaHitIsPlayer) || (group == 'opponentStrums' && !psMk._activeLuaHitIsPlayer)))
					{
						index = psMk._activeLuaHitLane;
					}
					else if (group == 'strumLineNotes' && index >= 0 && index < 8)
					{
						group = (index >= 4) ? 'playerStrums' : 'opponentStrums';
						index = backend.ManiaUtil.getPortedPrimaryLane(kcMk, index % 4);
					}
					else if ((group == 'playerStrums' || group == 'opponentStrums') && index >= 0 && index < 4)
					{
						index = backend.ManiaUtil.getPortedPrimaryLane(kcMk, index);
					}
				}
			}
			var split:Array<String> = group.split('.');
			var realObject:Dynamic = null;
			if(split.length > 1)
				realObject = LuaUtils.getPropertyLoop(split, false, allowMaps);
			else
				realObject = Reflect.getProperty(LuaUtils.getTargetInstance(), group);

			var groupOrArray:Dynamic = Reflect.getProperty(LuaUtils.getTargetInstance(), group);
			if(groupOrArray != null)
			{
				switch(Type.typeof(groupOrArray))
				{
					case TClass(Array): //Is Array
						var leArray:Dynamic = realObject[index];
						if(leArray != null) {
							var result:Dynamic = null;
							if(Type.typeof(variable) == ValueType.TInt)
								result = leArray[variable];
							else
								result = LuaUtils.getGroupStuff(leArray, variable, allowMaps);
							return result;
						}
						FunkinLua.luaTrace('getPropertyFromGroup: Object #$index from group: $group doesn\'t exist!', false, false, FlxColor.RED);

					default: //Is Group
						var result:Dynamic = LuaUtils.getGroupStuff(realObject.members[index], variable, allowMaps);
						if (PlayState.instance != null && PlayState.instance.isPortedMultikey && CustomSubstate.instance == null
							&& PlayState.instance.getStrumKeyCount() != 4 && Std.isOfType(variable, String))
						{
							var varRead:String = cast variable;
							if ((varRead == 'scale.x' || varRead == 'scale.y') && Std.isOfType(realObject.members[index], objects.StrumNote))
								return PlayState.instance.unconvertPortedStrumScale(cast realObject.members[index], result);
						}
						return result;
				}
			}
			FunkinLua.luaTrace('getPropertyFromGroup: Group/Array $group doesn\'t exist!', false, false, FlxColor.RED);
			return null;
		});
		Lua_helper.add_callback(lua, "setPropertyFromGroup", function(group:String, index:Int, variable:Dynamic, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false) {
			if (isModchartLocked() && isVSliceProtectedGroupProp(group, Std.string(variable)))
				return value;
			if (!allowMaps && !allowInstances && PlayState.instance != null && CustomSubstate.instance == null && Std.isOfType(variable, String))
			{
				var psMk = PlayState.instance;
				// direct fast-path for hot per-frame note loops (e.g. 6,000+ unspawnNotes in toast / mega-songs)
				if (group == 'unspawnNotes' && psMk.unspawnNotes != null)
				{
					if (index >= 0 && index < psMk.unspawnNotes.length)
					{
						var un = psMk.unspawnNotes[index];
						if (un != null)
						{
							switch (cast(variable, String))
							{
								case 'noAnimation':
									var b = (value == true);
									if (un.noAnimation != b) un.noAnimation = b;
									return value;
								case 'noMissAnimation':
									var b = (value == true);
									if (un.noMissAnimation != b) un.noMissAnimation = b;
									return value;
								case 'ignoreNote':
									var b = (value == true);
									if (un.ignoreNote != b) un.ignoreNote = b;
									return value;
								case 'blockHit':
									var b = (value == true);
									if (un.blockHit != b) un.blockHit = b;
									return value;
								case 'visible':
									var b = (value == true);
									if (un.visible != b) un.visible = b;
									return value;
								case 'alpha':
									var f:Float = value;
									if (un.alpha != f) un.alpha = f;
									return value;
								case 'multAlpha':
									var f:Float = value;
									if (un.multAlpha != f) un.multAlpha = f;
									return value;
								case 'hitHealth':
									un.hitHealth = value;
									return value;
								case 'missHealth':
									un.missHealth = value;
									return value;
								default:
							}
						}
					}
					else
						return value;
				}
				var kcMk:Int = psMk.isPortedMultikey ? psMk.getStrumKeyCount() : 4;
				if (psMk.isPortedMultikey && kcMk != 4)
				{
					var varStr:String = cast variable;
					if (psMk._activeLuaHitLane >= 0 && index == psMk._activeLuaHitDir4
						&& ((group == 'playerStrums' && psMk._activeLuaHitIsPlayer)
							|| (group == 'opponentStrums' && !psMk._activeLuaHitIsPlayer)))
					{
						index = psMk._activeLuaHitLane;
						if (varStr == 'scale.x' || varStr == 'scale.y')
						{
							var aGrp = (group == 'playerStrums') ? psMk.playerStrums : psMk.opponentStrums;
							var aSn = (aGrp != null && index >= 0 && index < aGrp.members.length) ? aGrp.members[index] : null;
							if (aSn != null) value = psMk.convertPortedStrumScale(aSn, value);
						}
					}
					else if (group == 'strumLineNotes')
					{
						if (index >= 0 && index < 8)
							psMk.setPortedStrumGroupProp(index >= 4, index % 4, varStr, value, allowMaps);
						return value;
					}
					else if (group == 'playerStrums' || group == 'opponentStrums')
					{
						if (index >= 0 && index < 4)
							psMk.setPortedStrumGroupProp(group == 'playerStrums', index, varStr, value, allowMaps);
						return value;
					}
				}
				if (group == 'unspawnNotes')
				{
					var uNotes = PlayState.instance.unspawnNotes;
					if (index >= 0 && index < uNotes.length)
					{
						var n = uNotes[index];
						if (n != null && setNotePropFast(n, cast variable, value))
							return value;
					}
				}
				else if (group == 'notes')
				{
					var m = PlayState.instance.notes.members;
					if (index >= 0 && index < m.length)
					{
						var n = m[index];
						if (n != null && setNotePropFast(n, cast variable, value))
							return value;
					}
				}
			}
			var split:Array<String> = group.split('.');
			var realObject:Dynamic = null;
			if(split.length > 1)
				realObject = LuaUtils.getPropertyLoop(split, false, allowMaps);
			else
				realObject = Reflect.getProperty(LuaUtils.getTargetInstance(), group);

			if(realObject != null)
			{
				switch(Type.typeof(realObject))
				{
					case TClass(Array): //Is Array
						var leArray:Dynamic = realObject[index];
						if(leArray != null)
						{
							if(Type.typeof(variable) == ValueType.TInt)
							{
								leArray[variable] = allowInstances ? parseInstances(value) : value;
								return value;
							}
							LuaUtils.setGroupStuff(leArray, variable, allowInstances ? parseInstances(value) : value, allowMaps);
						}

					default: //Is Group
						LuaUtils.setGroupStuff(realObject.members[index], variable, allowInstances ? parseInstances(value) : value, allowMaps);
				}
			}
			else
			{
				var prevMiss:Int = _missingGroupLogCounts.exists(group) ? _missingGroupLogCounts.get(group) : 0;
				if (prevMiss < 3)
				{
					_missingGroupLogCounts.set(group, prevMiss + 1);
					var suffix:String = (prevMiss == 2) ? ' (suppressing further logs for this group)' : '';
					FunkinLua.luaTrace('setPropertyFromGroup: Group/Array $group doesn\'t exist!$suffix', false, false, FlxColor.RED);
				}
			}
			return value;
		});
		Lua_helper.add_callback(lua, "addToGroup", function(group:String, tag:String, ?index:Int = -1) {
			var obj:FlxSprite = LuaUtils.getObjectDirectly(tag);
			if(obj == null || obj.destroy == null)
			{
				FunkinLua.luaTrace('addToGroup: Object $tag is not valid!', false, false, FlxColor.RED);
				return;
			}

			var groupOrArray:Dynamic = Reflect.getProperty(LuaUtils.getTargetInstance(), group);
			if(groupOrArray == null)
			{
				FunkinLua.luaTrace('addToGroup: Group/Array $group is not valid!', false, false, FlxColor.RED);
				return;
			}

			if(index < 0)
			{
				switch(Type.typeof(groupOrArray))
				{
					case TClass(Array): //Is Array
						if (groupOrArray.indexOf(obj) < 0) groupOrArray.push(obj);

					default: //Is Group
						var mems:Dynamic = Reflect.getProperty(groupOrArray, 'members');
						if (mems == null || mems.indexOf(obj) < 0)
							groupOrArray.add(obj);
				}
			}
			else
			{
				var mems:Dynamic = Reflect.getProperty(groupOrArray, 'members');
				if (mems != null && mems.indexOf(obj) >= 0)
					groupOrArray.remove(obj, true);
				groupOrArray.insert(index, obj);
			}
		});
		Lua_helper.add_callback(lua, "removeFromGroup", function(group:String, ?index:Int = -1, ?tag:String = null, ?destroy:Bool = true) {
			var obj:FlxSprite = null;
			if(tag != null)
			{
				obj = LuaUtils.getObjectDirectly(tag);
				if(obj == null || obj.destroy == null)
				{
					FunkinLua.luaTrace('removeFromGroup: Object $tag is not valid!', false, false, FlxColor.RED);
					return;
				}
			}

			var groupOrArray:Dynamic = Reflect.getProperty(LuaUtils.getTargetInstance(), group);
			if(groupOrArray == null)
			{
				FunkinLua.luaTrace('removeFromGroup: Group/Array $group is not valid!', false, false, FlxColor.RED);
				return;
			}

			switch(Type.typeof(groupOrArray))
			{
				case TClass(Array): //Is Array
					if(obj != null)
					{
						groupOrArray.remove(obj);
						if(destroy) { FlxTween.cancelTweensOf(obj); obj.destroy(); }
					}
					else groupOrArray.remove(groupOrArray[index]);

				default: //Is Group
					if(obj == null) obj = groupOrArray.members[index];
					groupOrArray.remove(obj, true);
					if(destroy && obj != null) { FlxTween.cancelTweensOf(obj); obj.destroy(); }
			}
		});
		
		Lua_helper.add_callback(lua, "callMethod", function(funcToRun:String, ?args:Array<Dynamic>):Dynamic {
			if (isBlockedOnlineReflectionCall(funcToRun, args))
				return false;
			if (funcToRun != null && PlayState.instance != null && PlayState.instance.isPortedMultikey)
				funcToRun = remapPortedActiveHitPath(funcToRun);
			var parent:Dynamic = PlayState.instance;
			var split:Array<String> = funcToRun.split('.');
			var varParent:Dynamic = MusicBeatState.getVariables().get(split[0].trim());
			if (varParent != null) {
				split.shift();
				funcToRun = split.join('.').trim();
				parent = varParent;
			}
			
			if(funcToRun.length > 0) {
				return callMethodFromObject(parent, funcToRun, parseInstances(args));
			}
			return Reflect.callMethod(null, parent, parseInstances(args));
		});
		Lua_helper.add_callback(lua, "callMethodFromClass", function(className:String, funcToRun:String, ?args:Array<Dynamic>):Dynamic {
			if (isBlockedOnlineReflectionCall(funcToRun, args, className))
				return false;
			return callMethodFromObject(resolveCompatClass(className), funcToRun, parseInstances(args));
		});

		Lua_helper.add_callback(lua, "createInstance", function(variableToSave:String, className:String, ?args:Array<Dynamic>) {
			if (!Std.isOfType(args, Array)) args = [];
			variableToSave = variableToSave.trim().replace('.', '');
			if(MusicBeatState.getVariables().get(variableToSave) == null)
			{
				if(args == null) args = [];
				var myType:Dynamic = resolveCompatClass(className);
		
				if(myType == null)
				{
					FunkinLua.luaTrace('createInstance: Class $className not found', false, false, FlxColor.RED);
					return false;
				}

				var obj:Dynamic = Type.createInstance(myType, parseInstances(args));
				if(obj != null)
					MusicBeatState.getVariables().set(variableToSave, obj);
				else
					FunkinLua.luaTrace('createInstance: Failed to create $variableToSave, arguments are possibly wrong.', false, false, FlxColor.RED);

				return (obj != null);
			}
			else FunkinLua.luaTrace('createInstance: Variable $variableToSave is already being used and cannot be replaced!', false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "addInstance", function(objectName:String, ?inFront:Bool = false) {
			var savedObj:Dynamic = MusicBeatState.getVariables().get(objectName);
			if(savedObj != null)
			{
				var obj:Dynamic = savedObj;
				if (inFront)
					LuaUtils.getTargetInstance().add(obj);
				else
				{
					if(!PlayState.instance.isDead)
						PlayState.instance.insert(PlayState.instance.members.indexOf(LuaUtils.getLowestCharacterGroup()), obj);
					else
						GameOverSubstate.instance.insert(GameOverSubstate.instance.members.indexOf(GameOverSubstate.instance.boyfriend), obj);
				}
			}
			else FunkinLua.luaTrace('addInstance: Can\'t add what doesn\'t exist~ ($objectName)', false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "instanceArg", function(instanceName:String, ?className:String = null) {
			var retStr ='$instanceStr::$instanceName';
			if(className != null) retStr += '::$className';
			return retStr;
		});
	}

	static function parseInstanceArray(arg:Array<Dynamic>) {
		var newArray:Array<Dynamic> = [];
		for (val in arg)
			newArray.push(parseInstances(val));
		return newArray;
	}
	public static function parseInstances(arg:Dynamic):Dynamic {
		if (arg == null) return null;
		
		if (Std.isOfType(arg, Array)) {
			return parseInstanceArray(arg);
		} else {
			return parseSingleInstance(arg);
		}
	}
	public static function parseSingleInstance(arg:Dynamic)
	{
		var argStr:String = cast arg;
		if(argStr != null && argStr.length > instanceStr.length)
		{
			var index:Int = argStr.indexOf('::');
			if(index > -1)
			{
				argStr = argStr.substring(index+2);
				//trace('Op1: $argStr');
				var lastIndex:Int = argStr.lastIndexOf('::');

				var split:Array<String> = (lastIndex > -1) ? argStr.substring(0, lastIndex).split('.') : argStr.split('.');
				arg = (lastIndex > -1) ? resolveCompatClass(argStr.substring(lastIndex+2)) : PlayState.instance;
				for (j in 0...split.length)
				{
					//trace('Op2: ${Type.getClass(args[i])}, ${split[j]}');
					arg = LuaUtils.getVarInArray(arg, split[j].trim());
					//trace('Op3: ${args[i] != null ? Type.getClass(args[i]) : null}');
				}
			}
		}
		return arg;
	}

	static function isBlockedOnlineReflectionCall(funcToRun:String, ?args:Array<Dynamic>, ?className:String):Bool
	{
		if (!online.OnlineManager.isInMatch()) return false;
		if (states.PlayState.instance != null && states.PlayState.instance.endingSong) return false;
		var fnLow:String = (funcToRun != null) ? funcToRun.trim().toLowerCase() : '';
		var leaf:String = fnLow;
		var dotIdx:Int = fnLow.lastIndexOf('.');
		if (dotIdx >= 0) leaf = fnLow.substr(dotIdx + 1);
		if (leaf == 'dodeathcheck' || leaf == 'gameover' || leaf == 'restartsong' || leaf == 'exitsong'
			|| leaf == 'resetstate' || leaf == 'switchstate' || leaf == 'loadandswitchstate')
		{
			trace('[Online] Blocked unsafe reflection call during match: $funcToRun');
			return true;
		}
		if (leaf == 'opensubstate' && args != null && args.length > 0 && args[0] != null)
		{
			var a0 = args[0];
			if (Std.isOfType(a0, substates.GameOverSubstate)
				|| Std.string(a0).toLowerCase().indexOf('gameover') >= 0)
			{
				trace('[Online] Blocked GameOverSubstate via callMethod during match');
				return true;
			}
		}
		return false;
	}

	static function callMethodFromObject(classObj:Dynamic, funcStr:String, args:Array<Dynamic>):Dynamic
	{
		var split:Array<String> = funcStr.split('.');
		var funcToRun:Function = null;
		var obj:Dynamic = classObj;
		//trace('start: ' + obj);
		if(obj == null)
		{
			return null;
		}

		for (i in 0...split.length)
		{
			obj = LuaUtils.getVarInArray(obj, split[i].trim());
			//trace(obj, split[i]);
		}

		funcToRun = cast obj;
		//trace('end: $obj');
		return funcToRun != null ? Reflect.callMethod(obj, funcToRun, args) : null;
	}

	public static inline function isModchartLocked():Bool
	{
		return states.PlayState.isVSliceActive()
			|| online.OnlineManager.isModchartsDisabled()
			|| (states.PlayState.instance != null && states.PlayState.instance.isOnlineModchartLocked());
	}

	static function isVSliceLockedProp(prop:String):Bool
	{
		if (prop == null) return false;
		var parts = prop.split('.');
		var leaf = parts[parts.length - 1];
		return switch (leaf)
		{
			case 'x' | 'y' | 'angle' | 'direction' | 'downScroll' | 'alpha' | 'visible' | 'scale': true;
			default: prop.indexOf('scale.') == 0;
		}
	}

	static function isOnlineModchartCameraVar(variable:String):Bool
	{
		if (variable == null) return false;
		return switch (variable)
		{
			case 'camHUD.angle' | 'camHUD.x' | 'camHUD.y' | 'camHUD.flipY' | 'camHUD.flipX'
				| 'camHUD.alpha' | 'camHUD.visible' | 'camHUD.zoom'
				| 'camNotes.angle' | 'camNotes.x' | 'camNotes.y' | 'camNotes.flipY' | 'camNotes.flipX'
				| 'camNotes.zoom' | 'camNotes.alpha' | 'camNotes.visible'
				| 'camGame.alpha' | 'camGame.visible'
				| 'songSpeed' | 'downScroll' | 'middleScroll': true;
			default: false;
		}
	}

	static function isVSliceProtectedStrumVar(variable:String):Bool
	{
		if (variable == null) return false;
		if (variable.startsWith('strumLineNotes.') || variable.startsWith('playerStrums.') || variable.startsWith('opponentStrums.'))
			return isVSliceLockedProp(variable);
		return false;
	}

	static function isVSliceProtectedGroupProp(group:String, prop:String):Bool
	{
		if (group == null || prop == null) return false;
		if (group == 'strumLineNotes' || group == 'playerStrums' || group == 'opponentStrums')
			return isVSliceLockedProp(prop);
		if (group == 'notes' || group == 'unspawnNotes')
		{
			return switch (prop)
			{
				case 'copyX' | 'copyY' | 'copyAngle' | 'flipY' | 'offsetX' | 'offsetY'
					| 'offset.x' | 'offset.y' | 'cameras' | 'camera' | 'scrollFactor.x' | 'scrollFactor.y'
					| 'x' | 'y' | 'angle' | 'alpha' | 'visible' | 'scale' | 'scale.x' | 'scale.y': true;
				default: false;
			}
		}
		return false;
	}
}
