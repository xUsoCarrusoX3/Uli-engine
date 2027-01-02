package backend;

import backend.Mods;
import backend.Song.SwagSong;
import backend.WeekData.WeekFile;
import crowplexus.hscript.Expr;
import crowplexus.hscript.Interp;
import crowplexus.hscript.Parser;
import crowplexus.hscript.Printer;
import crowplexus.hscript.Tools;
import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.FlxSubState;
import flixel.addons.display.FlxRuntimeShader;
import flixel.addons.display.FlxTiledSprite;
import flixel.addons.effects.FlxSkewedSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.graphics.tile.FlxDrawQuadsItem;
import flixel.graphics.tile.FlxDrawTrianglesItem.DrawData;
import flixel.group.FlxGroup;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxAngle;
import flixel.math.FlxMath;
import flixel.math.FlxMatrix;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.sound.FlxSound;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.ui.FlxBar;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import flixel.util.FlxDestroyUtil;
import flixel.util.FlxSignal;
import flixel.util.FlxSort;
import flixel.util.FlxStringUtil;
import flixel.util.FlxTimer;
import haxe.Json;
import haxe.xml.Access;
import lime.graphics.Image;
import lime.math.Vector2;
import lime.media.AudioBuffer;
import lime.utils.Assets as LimeAssets;
import openfl.Lib;
import openfl.display.BitmapData;
import openfl.display.BlendMode;
import openfl.display.GraphicsShader;
import openfl.display.ShaderData;
import openfl.display.ShaderInput;
import openfl.display.ShaderParameter;
import openfl.display.ShaderParameterType;
import openfl.events.Event;
import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;
import openfl.geom.ColorTransform;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import openfl.media.Sound;
import openfl.utils.AssetType;
import openfl.utils.Assets as OpenFlAssets;
import shaders.ShaderCompat;

#if flxanimate
import flxanimate.FlxAnimate;
import flxanimate.animate.FlxAnim;
#end
#if VIDEOS_ALLOWED
import hxvlc.flixel.FlxVideoSprite;
#end
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

// cne compact data structures & enums

enum CneAssetSource {
	BOTH;
	SOURCE;
	MODS;
}

enum abstract CneStrumLineType(Int) from Int to Int {
	var OPPONENT = 0;
	var PLAYER = 1;
	var ADDITIONAL = 2;
}

enum abstract CneCutsceneType(Int) from Int to Int {
	var CUTSCENE = 0;
	var END_CUTSCENE = 1;
	var DIALOGUE = 2;
}

typedef CneStageCharPosData = {
	var name:String;
	var x:Float;
	var y:Float;
	var ?camxoffset:Float;
	var ?camyoffset:Float;
	var ?scale:Float;
	var ?flipX:Bool;
	var ?scroll:Float;
	var ?skewX:Float;
	var ?skewY:Float;
	var ?spacingx:Float;
	var ?spacingy:Float;
	var ?alpha:Float;
}

typedef CneChartStageData = {
	var ?name:String;
	var ?defaultZoom:Float;
	var ?folder:String;
	var ?sprites:Array<Dynamic>;
	var ?boyfriend:CneStageCharPosData;
	var ?dad:CneStageCharPosData;
	var ?girlfriend:CneStageCharPosData;
}

typedef CneChartNote = {
	var time:Float;
	var id:Int;
	var type:Int;
	var sLen:Float;
}

typedef CneChartStrumLine = {
	var characters:Array<String>;
	var type:Int;
	var notes:Array<CneChartNote>;
	var position:String;
	var ?visible:Null<Bool>;
	var ?strumPos:Array<Float>;
	var ?strumScale:Null<Float>;
	var ?strumSpacing:Null<Float>;
	var ?strumLinePos:Null<Float>;
	var ?scrollSpeed:Null<Float>;
	var ?vocalsSuffix:String;
	var ?keyCount:Null<Int>;
	var ?usesChartscrollSpeed:Null<Bool>;
}

typedef CneChartEvent = {
	var name:String;
	var time:Float;
	var params:Array<Dynamic>;
}

typedef CneChartMetaData = {
	var name:String;
	var ?displayName:String;
	var ?bpm:Float;
	var ?beatsPerMeasure:Float;
	var ?stepsPerBeat:Float;
	var ?needsVoices:Bool;
	var ?parsedNeedsVoices:Bool;
	var ?color:Dynamic;
	var ?parsedColor:Int;
	var ?icon:String;
	var ?difficulties:Array<String>;
	var ?coopAllowed:Bool;
	var ?opponentModeAllowed:Bool;
	var ?variant:String;
	var ?instSound:String;
	var ?instSuffix:String;
	var ?vocalsPrefix:String;
	var ?vocalsSuffix:String;
	var ?customValues:Dynamic;
	var ?port:Dynamic;
}

typedef CneChartData = {
	var strumLines:Array<CneChartStrumLine>;
	var events:Array<CneChartEvent>;
	var meta:CneChartMetaData;
	var codenameChart:Bool;
	var stage:String;
	var scrollSpeed:Float;
	var noteTypes:Array<String>;
	var ?fromMods:Bool;
	var ?extra:Dynamic;
}

typedef CneSongEntry = {
	var modFolder:String;
	var songName:String;
	var displayName:String;
	var chartKey:String;
	var rawSongDir:String;
	var rawName:String;
	var diffs:Array<String>;
	var difficulties:Array<String>;
	var variations:Array<String>;
	var bpm:Float;
	var icon:String;
	var color:Int;
	var parsedColor:Int;
	var parsedColorOk:Bool;
	var opponentModeAllowed:Bool;
	var coopAllowed:Bool;
	var needsVoices:Bool;
}

typedef CneWeekCharData = {
	var name:String;
	var ?hide:Bool;
	var ?scale:Float;
	var ?offset:Array<Float>;
	var ?flipX:Bool;
}

typedef CneWeekSongEntry = {
	var name:String;
	var ?hide:Bool;
	var ?difficulties:Array<String>;
}

typedef CneWeekData = {
	var name:String;
	var id:String;
	var sprite:String;
	var chars:Array<CneWeekCharData>;
	var songs:Array<CneWeekSongEntry>;
	var difficulties:Array<String>;
}

typedef CnePackInfo = {
	var modFolder:String;
	var name:String;
	var description:String;
	var version:String;
	var color:Array<Int>;
	var colorInt:Int;
	var hasColor:Bool;
	var apiVersion:Int;
	var runsGlobally:Bool;
	var restart:Bool;
}

typedef CneRatingData = {
	var name:String;
	var window:Float;
	var score:Int;
	var accuracy:Float;
	var health:Float;
	var splash:Bool;
	var color:Int;
	var ?miss:Bool;
}

class CneFlags {
	public static var VERSION:String = "1.0.0";
	public static var MOD_REDIRECT_STATES:Map<String, String> = new Map();
	public static var DISABLE_LANGUAGES:Bool = false;
	public static var USE_DISCORD_RPC:Bool = #if DISCORD_ALLOWED true #else false #end;
	public static var DEFAULT_HEALTH:Float = 1.0;
	public static var MAX_HEALTH:Float = 2.0;
	public static var MIN_HEALTH:Float = 0.0;
	public static var ALLOW_CENTERED_FIELDS:Bool = true;
	public static var DEFAULT_CAMERA_FOLLOW_SPEED:Float = 0.04;
	public static var DEFAULT_CAM_ZOOM:Float = 1.05;
	public static var DEFAULT_HUD_ZOOM:Float = 1.0;
	public static var DEFAULT_BOP_INTENSITY:Float = 1.0;
	public static var DEFAULT_ZOOM_LERP:Float = 0.05;
	public static var DEFAULT_NOTE_MS_LIMIT:Float = 1500.0;
	public static var DEFAULT_NOTE_SCALE:Float = 0.7;
	public static var PIXEL_ART_SCALE:Float = 6.0;
	public static var DEFAULT_MODCHART_HOLD_SUBDIVISIONS:Int = 1;
	public static var DEFAULT_COMBO_POSITION:Array<Float> = [0, 0];
	public static var DEFAULT_CHARACTER:String = "bf";
	public static var DEFAULT_STAGE:String = "stage";
	public static var DEFAULT_HEALTH_ICON:String = "face";
	public static var USE_NOTE_ITERATOR:Bool = true;
	public static var USE_LEGACY_TIMING:Bool = false;
	public static var SUSTAINS_AS_ONE_NOTE:Bool = false;
	public static var PAUSE_MUSIC:String = "breakfast";
	public static var DEFAULT_MENU_MUSIC:String = "freakyMenu";
	public static var DEFAULT_MENU_SCROLL_SOUND:String = "menu/scroll";
	public static var DEFAULT_MENU_CONFIRM_SOUND:String = "menu/confirm";
	public static var DEFAULT_MENU_CANCEL_SOUND:String = "menu/cancel";
	public static var DEFAULT_MENU_VOLUME_SOUND:String = "menu/volume";
	public static var DEFAULT_GAMEOVER_MUSIC:String = "gameOver";
	public static var DEFAULT_GAMEOVER_SFX:String = "fnf_loss_sfx";
	public static var DEFAULT_GAMEOVER_END_SFX:String = "gameOverEnd";

	public static function reset() {
		MOD_REDIRECT_STATES.clear();
		DISABLE_LANGUAGES = false;
		DEFAULT_HEALTH = 1.0;
		MAX_HEALTH = 2.0;
		MIN_HEALTH = 0.0;
		ALLOW_CENTERED_FIELDS = true;
		DEFAULT_CAMERA_FOLLOW_SPEED = 0.04;
		DEFAULT_CAM_ZOOM = 1.05;
		DEFAULT_HUD_ZOOM = 1.0;
		DEFAULT_BOP_INTENSITY = 1.0;
		DEFAULT_ZOOM_LERP = 0.05;
		DEFAULT_NOTE_MS_LIMIT = 1500.0;
		DEFAULT_NOTE_SCALE = 0.7;
		DEFAULT_MODCHART_HOLD_SUBDIVISIONS = 1;
		DEFAULT_COMBO_POSITION = [0, 0];
		DEFAULT_CHARACTER = "bf";
		DEFAULT_STAGE = "stage";
		DEFAULT_HEALTH_ICON = "face";
		USE_NOTE_ITERATOR = true;
		USE_LEGACY_TIMING = false;
		SUSTAINS_AS_ONE_NOTE = false;
		PAUSE_MUSIC = "breakfast";
		DEFAULT_MENU_MUSIC = "freakyMenu";
		DEFAULT_MENU_SCROLL_SOUND = "menu/scroll";
		DEFAULT_MENU_CONFIRM_SOUND = "menu/confirm";
		DEFAULT_MENU_CANCEL_SOUND = "menu/cancel";
		DEFAULT_MENU_VOLUME_SOUND = "menu/volume";
		DEFAULT_GAMEOVER_MUSIC = "gameOver";
		DEFAULT_GAMEOVER_SFX = "fnf_loss_sfx";
		DEFAULT_GAMEOVER_END_SFX = "gameOverEnd";
	}

	static function applyIniText(raw:String) {
		if (raw == null || raw.trim().length == 0) return;
		var section = '';
		for (line in raw.replace('\r\n', '\n').split('\n')) {
			var s = line.trim();
			if (s.length == 0 || s.startsWith('#') || s.startsWith(';') || s.startsWith('//')) continue;
			if (s.startsWith('[') && s.endsWith(']')) {
				section = s.substr(1, s.length - 2).trim().toLowerCase();
				continue;
			}
			var eq:Int = s.indexOf('=');
			if (eq <= 0) continue;
			var key:String = s.substr(0, eq).trim();
			var valStr:String = s.substr(eq + 1).trim();
			if (valStr.length >= 2 && ((valStr.startsWith('"') && valStr.endsWith('"')) || (valStr.startsWith("'") && valStr.endsWith("'")))) {
				valStr = valStr.substr(1, valStr.length - 2);
			}
			if (section == 'flags' || section == '' || section == 'global') {
				if (!Reflect.hasField(CneFlags, key)) continue;
				var cur:Dynamic = Reflect.field(CneFlags, key);
				if (Std.isOfType(cur, Bool)) {
					var low = valStr.toLowerCase();
					Reflect.setField(CneFlags, key, low == 'true' || low == '1' || low == 'yes');
				} else if (Std.isOfType(cur, Int)) {
					var iv = Std.parseInt(valStr);
					if (iv != null) Reflect.setField(CneFlags, key, iv);
				} else if (Std.isOfType(cur, Float)) {
					var fv = Std.parseFloat(valStr);
					if (!Math.isNaN(fv)) Reflect.setField(CneFlags, key, fv);
				} else if (Std.isOfType(cur, String)) {
					Reflect.setField(CneFlags, key, valStr);
				}
			} else if (section == 'state_redirects' || section == 'mod_redirect_states') {
				MOD_REDIRECT_STATES.set(key, valStr);
			}
		}
	}

	public static function loadFromData() {
		for (iniPath in ['data/config/flags.ini', 'data/config/modpack.ini']) {
			if (CneAssets.exists(iniPath)) {
				try { applyIniText(CneAssets.getText(iniPath)); } catch (_:Dynamic) {}
			}
		}
	}
}

class CneLogs {
	public static inline function trace(text:Dynamic, ?color:Int = 0, ?level:Int = 0) {
		haxe.Log.trace('[CNECompact] ' + Std.string(text), null);
	}
	public static inline function error(text:Dynamic) {
		haxe.Log.trace('[CNECompact][ERROR] ' + Std.string(text), null);
	}
	public static inline function warn(text:Dynamic) {
		haxe.Log.trace('[CNECompact][WARN] ' + Std.string(text), null);
	}
}

@:keep
class CneReflectHelper {
	@:keep public static function hasField(o:Dynamic, field:String):Bool {
		if (o == null || field == null) return false;
		if (Std.isOfType(o, CneSaveDataProxy)) {
			var p:CneSaveDataProxy = cast o;
			if (CneControlsProxy.customSaveOverrides.exists(field)) return true;
			if (p._customData != null && p._customData.exists(field)) return true;
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null && Reflect.hasField(flixel.FlxG.save.data, field)) return true;
			if (CneControlsProxy.customSaveDefaults.exists(field)) return true;
			return Reflect.hasField(p, field);
		}
		if (flixel.FlxG.save != null && flixel.FlxG.save.data != null && o == flixel.FlxG.save.data) {
			if (CneControlsProxy.customSaveOverrides.exists(field)) return true;
			if (!Reflect.hasField(o, field) && CneControlsProxy.customSaveDefaults.exists(field)) return true;
		}
		if (Std.isOfType(o, CneShader)) return cast(o, CneShader).hget(field) != null || Reflect.hasField(o, field);
		if (Reflect.hasField(o, field)) return true;
		var hg:Dynamic = Reflect.field(o, 'hget');
		if (hg != null && Reflect.isFunction(hg)) return Reflect.callMethod(o, hg, [field]) != null;
		return false;
	}

	@:keep public static function field(o:Dynamic, field:String):Dynamic {
		if (o == null || field == null) return null;
		if (Std.isOfType(o, CneSaveDataProxy)) return cast(o, CneSaveDataProxy).getProp(field);
		if (flixel.FlxG.save != null && flixel.FlxG.save.data != null && o == flixel.FlxG.save.data) {
			if (CneControlsProxy.customSaveOverrides.exists(field)) return CneControlsProxy.customSaveOverrides.get(field);
			if (!Reflect.hasField(o, field) && CneControlsProxy.customSaveDefaults.exists(field)) return CneControlsProxy.customSaveDefaults.get(field);
		}
		if (Std.isOfType(o, CneShader)) return cast(o, CneShader).hget(field);
		if (Reflect.hasField(o, field)) return Reflect.field(o, field);
		var hg:Dynamic = Reflect.field(o, 'hget');
		if (hg != null && Reflect.isFunction(hg)) return Reflect.callMethod(o, hg, [field]);
		return Reflect.field(o, field);
	}

	@:keep public static function getProperty(o:Dynamic, field:String):Dynamic {
		if (o == null || field == null) return null;
		if (Std.isOfType(o, CneSaveDataProxy)) return cast(o, CneSaveDataProxy).getProp(field);
		if (flixel.FlxG.save != null && flixel.FlxG.save.data != null && o == flixel.FlxG.save.data) {
			if (CneControlsProxy.customSaveOverrides.exists(field)) return CneControlsProxy.customSaveOverrides.get(field);
			if (!Reflect.hasField(o, field) && CneControlsProxy.customSaveDefaults.exists(field)) return CneControlsProxy.customSaveDefaults.get(field);
		}
		if (Std.isOfType(o, CneShader)) return cast(o, CneShader).hget(field);
		var hg:Dynamic = Reflect.field(o, 'hget');
		if (hg != null && Reflect.isFunction(hg)) {
			var hv:Dynamic = Reflect.callMethod(o, hg, [field]);
			if (hv != null) return hv;
		}
		return try Reflect.getProperty(o, field) catch (_:Dynamic) Reflect.field(o, field);
	}

	@:keep public static function setField(o:Dynamic, field:String, value:Dynamic) {
		if (o == null || field == null) return;
		if (Std.isOfType(o, CneSaveDataProxy)) {
			var p:CneSaveDataProxy = cast o;
			if (p._customData != null) p._customData.set(field, value);
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null) {
				try Reflect.setField(flixel.FlxG.save.data, field, value) catch (_:Dynamic) {}
			}
			return;
		}
		if (Std.isOfType(o, CneShader)) { cast(o, CneShader).hset(field, value); return; }
		var hs:Dynamic = Reflect.field(o, 'hset');
		if (hs != null && Reflect.isFunction(hs) && !Reflect.hasField(o, field)) {
			Reflect.callMethod(o, hs, [field, value]);
			return;
		}
		Reflect.setField(o, field, value);
	}

	@:keep public static function setProperty(o:Dynamic, field:String, value:Dynamic) {
		if (o == null || field == null) return;
		if (Std.isOfType(o, CneSaveDataProxy)) { setField(o, field, value); return; }
		if (Std.isOfType(o, CneShader)) { cast(o, CneShader).hset(field, value); return; }
		var hs:Dynamic = Reflect.field(o, 'hset');
		if (hs != null && Reflect.isFunction(hs) && !Reflect.hasField(o, field)) {
			Reflect.callMethod(o, hs, [field, value]);
			return;
		}
		try Reflect.setProperty(o, field, value) catch (_:Dynamic) {
			try Reflect.setField(o, field, value) catch (_2:Dynamic) {}
		}
	}

	@:keep public static function fields(o:Dynamic):Array<String> {
		if (o == null) return [];
		if (Std.isOfType(o, CneSaveDataProxy)) {
			var p:CneSaveDataProxy = cast o;
			var res:Array<String> = [];
			if (p._customData != null) for (k in p._customData.keys()) res.push(k);
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null) {
				for (k in Reflect.fields(flixel.FlxG.save.data)) if (!res.contains(k)) res.push(k);
			}
			return res;
		}
		return Reflect.fields(o);
	}

	@:keep public static function callMethod(o:Dynamic, func:Dynamic, args:Array<Dynamic>):Dynamic return Reflect.callMethod(o, func, args);
	@:keep public static function isFunction(f:Dynamic):Bool return Reflect.isFunction(f);
	@:keep public static function isObject(v:Dynamic):Bool return Reflect.isObject(v);
	@:keep public static function isEnumValue(v:Dynamic):Bool return Reflect.isEnumValue(v);
	@:keep public static function deleteField(o:Dynamic, field:String):Bool {
		if (o == null || field == null) return false;
		if (Std.isOfType(o, CneSaveDataProxy)) {
			var p:CneSaveDataProxy = cast o;
			var removed = (p._customData != null) ? p._customData.remove(field) : false;
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null) {
				if (Reflect.deleteField(flixel.FlxG.save.data, field)) removed = true;
			}
			return removed;
		}
		return Reflect.deleteField(o, field);
	}
	@:keep public static function compare<T>(a:T, b:T):Int return Reflect.compare(a, b);
	@:keep public static function copy<T>(o:Null<T>):Null<T> return Reflect.copy(o);
	@:keep public static function makeVarArgs(f:Array<Dynamic>->Dynamic):Dynamic return Reflect.makeVarArgs(f);
}

class CneSaveDataProxy {
	public var _customData:Map<String, Dynamic> = new Map();
	public var name(get, never):String;
	public var path(get, never):String;
	public var isBound(get, never):Bool;
	function get_name():String return FlxG.save != null ? FlxG.save.name : '';
	function get_path():String return FlxG.save != null ? FlxG.save.path : '';
	function get_isBound():Bool return FlxG.save != null && FlxG.save.isBound;
	public function new() {}

	public function flush(?minFileSize:Int = 0):Bool {
		CneOptions.saveSettings();
		if (FlxG.save != null) {
			try { return FlxG.save.flush(minFileSize); } catch (_:Dynamic) {}
		}
		return false;
	}

	public function getProp(name:String):Dynamic {
		if (name == null) return null;
		if (CneControlsProxy.customSaveOverrides.exists(name)) return CneControlsProxy.customSaveOverrides.get(name);
		if (FlxG.save != null && FlxG.save.data != null) {
			if (Reflect.hasField(FlxG.save.data, name))
				return Reflect.field(FlxG.save.data, name);
		}
		if (_customData.exists(name)) return _customData.get(name);
		if (CneControlsProxy.customSaveDefaults.exists(name)) return CneControlsProxy.customSaveDefaults.get(name);
		return null;
	}

	public function setProp(name:String, val:Dynamic):Dynamic {
		if (name == null) return val;
		_customData.set(name, val);
		if (FlxG.save != null && FlxG.save.data != null) {
			try { Reflect.setField(FlxG.save.data, name, val); } catch (_:Dynamic) {}
		}
		return val;
	}

	public function ensureDefaults() {
		if (FlxG.save != null && FlxG.save.data != null) {
			for (k => v in _customData) {
				if (!Reflect.hasField(FlxG.save.data, k) || Reflect.field(FlxG.save.data, k) == null) {
					try { Reflect.setField(FlxG.save.data, k, v); } catch (_:Dynamic) {}
				}
			}
		}
	}
}

class CneOptions {
	public static var downscroll(get, set):Bool;
	static function get_downscroll():Bool return ClientPrefs.data != null ? ClientPrefs.data.downScroll : false;
	static function set_downscroll(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.downScroll = v; return v; }

	public static var ghostTapping(get, set):Bool;
	static function get_ghostTapping():Bool return ClientPrefs.data != null ? ClientPrefs.data.ghostTapping : true;
	static function set_ghostTapping(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.ghostTapping = v; return v; }

	public static var middleScroll(get, set):Bool;
	static function get_middleScroll():Bool return ClientPrefs.data != null ? ClientPrefs.data.middleScroll : false;
	static function set_middleScroll(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.middleScroll = v; return v; }

	public static var centeredFields(get, set):Bool;
	static function get_centeredFields():Bool return middleScroll;
	static function set_centeredFields(v:Bool):Bool return middleScroll = v;

	public static var naughtyness(get, set):Bool;
	static function get_naughtyness():Bool return true;
	static function set_naughtyness(v:Bool):Bool return v;

	public static var camZoomOnBeat(get, set):Bool;
	static function get_camZoomOnBeat():Bool return ClientPrefs.data != null ? ClientPrefs.data.camZooms : true;
	static function set_camZoomOnBeat(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.camZooms = v; return v; }

	public static var flashingMenu(get, set):Bool;
	static function get_flashingMenu():Bool return ClientPrefs.data != null ? ClientPrefs.data.flashing : true;
	static function set_flashingMenu(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.flashing = v; return v; }

	public static var antialiasing(get, set):Bool;
	static function get_antialiasing():Bool return ClientPrefs.data != null ? ClientPrefs.data.antialiasing : true;
	static function set_antialiasing(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.antialiasing = v; return v; }

	public static var lowMemoryMode(get, set):Bool;
	static function get_lowMemoryMode():Bool return ClientPrefs.data != null ? ClientPrefs.data.lowQuality : false;
	static function set_lowMemoryMode(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.lowQuality = v; return v; }

	public static var gameplayShaders(get, set):Bool;
	static function get_gameplayShaders():Bool return PsychCamera.areShadersAllowed();
	static function set_gameplayShaders(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.shaders = v; return v; }

	public static var hitsoundVolume(get, set):Float;
	static function get_hitsoundVolume():Float return ClientPrefs.data != null ? ClientPrefs.data.hitsoundVolume : 0.0;
	static function set_hitsoundVolume(v:Float):Float { if (ClientPrefs.data != null) ClientPrefs.data.hitsoundVolume = v; return v; }

	public static var songOffset(get, set):Float;
	static function get_songOffset():Float return ClientPrefs.data != null ? ClientPrefs.data.noteOffset : 0.0;
	static function set_songOffset(v:Float):Float { if (ClientPrefs.data != null) ClientPrefs.data.noteOffset = Std.int(v); return v; }

	public static var autoPause(get, set):Bool;
	static function get_autoPause():Bool return ClientPrefs.data != null ? ClientPrefs.data.autoPause : true;
	static function set_autoPause(v:Bool):Bool { if (ClientPrefs.data != null) ClientPrefs.data.autoPause = v; return v; }

	public static var colorHealthBar:Bool = true;
	public static var hitWindow:Int = 180;

	public static var splashesEnabled(get, never):Bool;
	static function get_splashesEnabled():Bool return ClientPrefs.data == null || ClientPrefs.data.splashAlpha > 0;

	public static var P1_NOTE_LEFT(get, never):Array<Int>;
	static function get_P1_NOTE_LEFT():Array<Int> return ClientPrefs.keyBinds != null && ClientPrefs.keyBinds.exists('note_left') ? cast ClientPrefs.keyBinds.get('note_left') : [65, 37];
	public static var P1_NOTE_DOWN(get, never):Array<Int>;
	static function get_P1_NOTE_DOWN():Array<Int> return ClientPrefs.keyBinds != null && ClientPrefs.keyBinds.exists('note_down') ? cast ClientPrefs.keyBinds.get('note_down') : [83, 40];
	public static var P1_NOTE_UP(get, never):Array<Int>;
	static function get_P1_NOTE_UP():Array<Int> return ClientPrefs.keyBinds != null && ClientPrefs.keyBinds.exists('note_up') ? cast ClientPrefs.keyBinds.get('note_up') : [87, 38];
	public static var P1_NOTE_RIGHT(get, never):Array<Int>;
	static function get_P1_NOTE_RIGHT():Array<Int> return ClientPrefs.keyBinds != null && ClientPrefs.keyBinds.exists('note_right') ? cast ClientPrefs.keyBinds.get('note_right') : [68, 39];
	public static var P2_NOTE_LEFT(get, never):Array<Int>;
	static function get_P2_NOTE_LEFT():Array<Int> { var p = get_P1_NOTE_LEFT(); return (p != null && p.length >= 2) ? [p[1], p[0]] : p; }
	public static var P2_NOTE_DOWN(get, never):Array<Int>;
	static function get_P2_NOTE_DOWN():Array<Int> { var p = get_P1_NOTE_DOWN(); return (p != null && p.length >= 2) ? [p[1], p[0]] : p; }
	public static var P2_NOTE_UP(get, never):Array<Int>;
	static function get_P2_NOTE_UP():Array<Int> { var p = get_P1_NOTE_UP(); return (p != null && p.length >= 2) ? [p[1], p[0]] : p; }
	public static var P2_NOTE_RIGHT(get, never):Array<Int>;
	static function get_P2_NOTE_RIGHT():Array<Int> { var p = get_P1_NOTE_RIGHT(); return (p != null && p.length >= 2) ? [p[1], p[0]] : p; }

	public static var splines(get, set):Bool;
	static function get_splines():Bool return true;
	static function set_splines(v:Bool):Bool return v;

	public static var framerate(get, set):Int;
	static function get_framerate():Int return ClientPrefs.data != null ? ClientPrefs.data.framerate : 60;
	static function set_framerate(v:Int):Int return v;

	public static var colorblind:Int = 0;
	public static var save:CneSaveDataProxy = new CneSaveDataProxy();

	public static inline function saveSettings() {
		try { ClientPrefs.saveSettings(); } catch (_:Dynamic) {}
	}
	public static inline function load() {}
	public static inline function flush() { saveSettings(); }
}

class CneControlsProxy {
	public static var customControls:Map<String, {saveName:String, p1:Int, p2:Int, menuName:String}> = new Map();
	public static var customSaveDefaults:Map<String, Int> = new Map();
	public static var customSaveOverrides:Map<String, Int> = new Map();
	public static var customLaneOrderByKeyCount:Map<Int, Array<Int>> = new Map();

	static function getUliCustomizedKeys(low:String):Null<Array<Int>> {
		if (low == null || ClientPrefs.keyBinds == null || ClientPrefs.defaultKeys == null) return null;
		var kIdx = low.indexOf('k');
		if (kIdx <= 0 || kIdx >= low.length - 1) return null;
		var kc:Null<Int> = Std.parseInt(low.substr(0, kIdx));
		var lane:Null<Int> = Std.parseInt(low.substr(kIdx + 1));
		if (kc == null || lane == null || kc < 1 || kc > 9 || lane < 0 || lane >= kc) return null;
		var arr = ManiaUtil.getKeysArray(kc - 1);
		if (arr == null || arr.length != kc) return null;
		var slot = getTouchSlotForLane(kc, lane);
		if (slot < 0 || slot >= arr.length) return null;
		var act = arr[slot];
		var cur = ClientPrefs.keyBinds.get(act);
		var def = ClientPrefs.defaultKeys.get(act);
		if (cur == null || def == null) return null;
		var curClean:Array<Int> = [];
		for (fk in cur) {
			var kv:Int = (fk : Int);
			if (kv > 0 && curClean.indexOf(kv) < 0) curClean.push(kv);
		}
		var defClean:Array<Int> = [];
		for (fk in def) {
			var kv:Int = (fk : Int);
			if (kv > 0 && defClean.indexOf(kv) < 0) defClean.push(kv);
		}
		var same = (curClean.length == defClean.length);
		if (same) {
			for (i in 0...curClean.length) {
				if (curClean[i] != defClean[i]) { same = false; break; }
			}
		}
		return same ? null : curClean;
	}

	static function parseKeyName(raw:String):Int {
		if (raw == null) return 0;
		var t = StringTools.trim(raw).toUpperCase();
		if (t == '' || t == 'NONE') return 0;
		var fk:Int = (FlxKey.fromString(t) : Int);
		return (fk > 0) ? fk : 0;
	}

	public static function loadFromConfig() {
		customControls.clear();
		customSaveDefaults.clear();
		customSaveOverrides.clear();
		customLaneOrderByKeyCount.clear();
		if (!CneAssets.exists('data/config/controls.xml')) return;
		try {
			var raw = CneAssets.getText('data/config/controls.xml');
			if (raw == null || raw == '') return;
			if (raw.charCodeAt(0) == 0xFEFF) raw = raw.substr(1);
			var root = Xml.parse(raw).firstElement();
			if (root == null) return;
			var visit:Xml->Void = null;
			visit = function(el:Xml) {
				for (child in el.elements()) {
					var nodeName = child.nodeName.toLowerCase();
					if (nodeName == 'control') {
						var nameRaw = child.get('name');
						if (nameRaw == null) continue;
						var trimmed = StringTools.trim(nameRaw);
						if (trimmed == '') continue;
						var low = trimmed.toLowerCase();
						var saveRaw = child.get('saveName');
						var saveName = (saveRaw != null && StringTools.trim(saveRaw) != '') ? StringTools.trim(saveRaw) : ('control_' + trimmed);
						var p1 = parseKeyName(child.get('keyP1'));
						var p2 = parseKeyName(child.get('keyP2'));
						var menuName = child.exists('menuName') ? child.get('menuName') : '';
						customControls.set(low, {saveName: saveName, p1: p1, p2: p2, menuName: menuName});
						if (p1 > 0) customSaveDefaults.set('P1_' + saveName, p1);
						if (p2 > 0) customSaveDefaults.set('P2_' + saveName, p2);
						var kIdx = low.indexOf('k');
						if (kIdx > 0 && kIdx < low.length - 1) {
							var kc:Null<Int> = Std.parseInt(low.substr(0, kIdx));
							var lane:Null<Int> = Std.parseInt(low.substr(kIdx + 1));
							if (kc != null && lane != null && kc >= 1 && kc <= 20 && lane >= 0 && lane < kc) {
								var order = customLaneOrderByKeyCount.get(kc);
								if (order == null) {
									order = [];
									customLaneOrderByKeyCount.set(kc, order);
								}
								if (order.indexOf(lane) < 0) order.push(lane);
							}
						}
					} else {
						visit(child);
					}
				}
			};
			visit(root);
			for (low => entry in customControls) {
				var uliKeys = getUliCustomizedKeys(low);
				if (uliKeys != null) {
					var k1:Int = (uliKeys.length > 0) ? uliKeys[0] : 0;
					var k2:Int = (uliKeys.length > 1) ? uliKeys[1] : 0;
					customSaveOverrides.set('P1_' + entry.saveName, k1);
					customSaveOverrides.set('P2_' + entry.saveName, k2);
					customSaveDefaults.set('P1_' + entry.saveName, k1);
					customSaveDefaults.set('P2_' + entry.saveName, k2);
				}
			}
		} catch (_:Dynamic) {}
	}

	public static function getControlKeys(name:String):Null<Array<Int>> {
		if (name == null) return null;
		var low = name.toLowerCase();
		var entry = customControls.get(low);
		if (entry == null) return null;
		var uliKeys = getUliCustomizedKeys(low);
		if (uliKeys != null) return uliKeys;
		var p1:Int = entry.p1;
		var p2:Int = entry.p2;
		if (FlxG.save != null && FlxG.save.data != null) {
			var k1 = 'P1_' + entry.saveName;
			if (Reflect.hasField(FlxG.save.data, k1)) {
				var v1:Dynamic = Reflect.field(FlxG.save.data, k1);
				if (v1 != null) p1 = Std.int(v1);
			}
			var k2 = 'P2_' + entry.saveName;
			if (Reflect.hasField(FlxG.save.data, k2)) {
				var v2:Dynamic = Reflect.field(FlxG.save.data, k2);
				if (v2 != null) p2 = Std.int(v2);
			}
		}
		var out:Array<Int> = [];
		if (p1 > 0) out.push(p1);
		if (p2 > 0 && p2 != p1) out.push(p2);
		return out;
	}

	public static function getTouchSlotForLane(kc:Int, lane:Int):Int {
		var order = customLaneOrderByKeyCount.get(kc);
		if (order != null && order.length == kc) {
			var idx = order.indexOf(lane);
			if (idx >= 0) return idx;
		}
		return lane;
	}

	public function new() {}
	private inline function c():backend.Controls return backend.Controls.instance;

	public var UP(get, never):Bool; function get_UP():Bool return c().UI_UP;
	public var DOWN(get, never):Bool; function get_DOWN():Bool return c().UI_DOWN;
	public var LEFT(get, never):Bool; function get_LEFT():Bool return c().UI_LEFT;
	public var RIGHT(get, never):Bool; function get_RIGHT():Bool return c().UI_RIGHT;
	public var UP_P(get, never):Bool; function get_UP_P():Bool return c().UI_UP_P;
	public var DOWN_P(get, never):Bool; function get_DOWN_P():Bool return c().UI_DOWN_P;
	public var LEFT_P(get, never):Bool; function get_LEFT_P():Bool return c().UI_LEFT_P;
	public var RIGHT_P(get, never):Bool; function get_RIGHT_P():Bool return c().UI_RIGHT_P;
	public var ACCEPT(get, never):Bool; function get_ACCEPT():Bool return c().ACCEPT;
	public var BACK(get, never):Bool; function get_BACK():Bool return c().BACK;
	public var PAUSE(get, never):Bool; function get_PAUSE():Bool return c().PAUSE;
	public var RESET(get, never):Bool; function get_RESET():Bool return c().RESET;

	public var NOTE_LEFT(get, never):Bool; function get_NOTE_LEFT():Bool return c().NOTE_LEFT;
	public var NOTE_DOWN(get, never):Bool; function get_NOTE_DOWN():Bool return c().NOTE_DOWN;
	public var NOTE_UP(get, never):Bool; function get_NOTE_UP():Bool return c().NOTE_UP;
	public var NOTE_RIGHT(get, never):Bool; function get_NOTE_RIGHT():Bool return c().NOTE_RIGHT;
	public var NOTE_LEFT_P(get, never):Bool; function get_NOTE_LEFT_P():Bool return c().NOTE_LEFT_P;
	public var NOTE_DOWN_P(get, never):Bool; function get_NOTE_DOWN_P():Bool return c().NOTE_DOWN_P;
	public var NOTE_UP_P(get, never):Bool; function get_NOTE_UP_P():Bool return c().NOTE_UP_P;
	public var NOTE_RIGHT_P(get, never):Bool; function get_NOTE_RIGHT_P():Bool return c().NOTE_RIGHT_P;
	public var NOTE_LEFT_R(get, never):Bool; function get_NOTE_LEFT_R():Bool return c().NOTE_LEFT_R;
	public var NOTE_DOWN_R(get, never):Bool; function get_NOTE_DOWN_R():Bool return c().NOTE_DOWN_R;
	public var NOTE_UP_R(get, never):Bool; function get_NOTE_UP_R():Bool return c().NOTE_UP_R;
	public var NOTE_RIGHT_R(get, never):Bool; function get_NOTE_RIGHT_R():Bool return c().NOTE_RIGHT_R;

	function checkMultiKey(name:String, status:flixel.input.FlxInput.FlxInputState):Bool {
		if (name == null) return false;
		var low = name.toLowerCase();
		var kIdx = low.indexOf('k');
		var kc:Null<Int> = null;
		var lane:Null<Int> = null;
		if (kIdx > 0 && kIdx < low.length - 1) {
			kc = Std.parseInt(low.substr(0, kIdx));
			lane = Std.parseInt(low.substr(kIdx + 1));
		}
		var customKeys = getControlKeys(low);
		if (customKeys != null) {
			for (fk in customKeys) {
				if ((fk : Int) > 0 && FlxG.keys.checkStatus(fk, status)) return true;
			}
			if (kc != null && lane != null && kc >= 1 && kc <= 20 && lane >= 0 && lane < kc) {
				var hb = mobile.TouchHitbox.current;
				if (hb != null && lane < 20) {
					var touchSlot = getTouchSlotForLane(kc, lane);
					var act = (kc <= 9) ? ManiaUtil.getKeysArray(kc - 1)[touchSlot] : ('codename_lane_' + touchSlot);
					return switch (status) {
						case JUST_PRESSED: hb.isJustPressed(act);
						case JUST_RELEASED: hb.isJustReleased(act);
						default: hb.isPressed(act);
					};
				}
			}
			return false;
		}
		if (kc == null || lane == null || kc < 1 || kc > 20 || lane < 0 || lane >= kc) return false;
		if (FlxG.save != null && FlxG.save.data != null) {
			for (pfx in ['P1_control_', 'P2_control_']) {
				var saved:Dynamic = Reflect.field(FlxG.save.data, pfx + low);
				var fk:Int = (saved != null) ? Std.int(saved) : 0;
				if (fk > 0 && FlxG.keys.checkStatus(fk, status)) return true;
			}
		}
		if (kc <= 9 && ClientPrefs.keyBinds != null) {
			var arr = ManiaUtil.getKeysArray(kc - 1);
			if (arr != null && lane < arr.length) {
				var binds = ClientPrefs.keyBinds.get(arr[lane]);
				if (binds != null) {
					for (fk in binds) {
						if ((fk : Int) > 0 && FlxG.keys.checkStatus(fk, status)) return true;
					}
				}
			}
		}
		var hb = mobile.TouchHitbox.current;
		if (hb != null && lane < 20) {
			var touchSlot = getTouchSlotForLane(kc, lane);
			var act = (kc <= 9) ? ManiaUtil.getKeysArray(kc - 1)[touchSlot] : ('codename_lane_' + touchSlot);
			return switch (status) {
				case JUST_PRESSED: hb.isJustPressed(act);
				case JUST_RELEASED: hb.isJustReleased(act);
				default: hb.isPressed(act);
			};
		}
		return false;
	}

	public function getJustPressed(name:String):Bool {
		if (name == null) return false;
		switch (name.toUpperCase()) {
			case 'NOTE_LEFT': return NOTE_LEFT_P;
			case 'NOTE_DOWN': return NOTE_DOWN_P;
			case 'NOTE_UP': return NOTE_UP_P;
			case 'NOTE_RIGHT': return NOTE_RIGHT_P;
			case 'ACCEPT': return ACCEPT;
			case 'BACK': return BACK;
			case 'PAUSE': return PAUSE;
			case 'RESET': return RESET;
			case 'UP': return UP_P;
			case 'DOWN': return DOWN_P;
			case 'LEFT': return LEFT_P;
			case 'RIGHT': return RIGHT_P;
			default: return checkMultiKey(name, JUST_PRESSED);
		}
	}
	public function getPressed(name:String):Bool {
		if (name == null) return false;
		switch (name.toUpperCase()) {
			case 'NOTE_LEFT': return NOTE_LEFT;
			case 'NOTE_DOWN': return NOTE_DOWN;
			case 'NOTE_UP': return NOTE_UP;
			case 'NOTE_RIGHT': return NOTE_RIGHT;
			case 'UP': return UP;
			case 'DOWN': return DOWN;
			case 'LEFT': return LEFT;
			case 'RIGHT': return RIGHT;
			default: return checkMultiKey(name, PRESSED);
		}
	}
	public function getJustReleased(name:String):Bool {
		if (name == null) return false;
		switch (name.toUpperCase()) {
			case 'NOTE_LEFT': return NOTE_LEFT_R;
			case 'NOTE_DOWN': return NOTE_DOWN_R;
			case 'NOTE_UP': return NOTE_UP_R;
			case 'NOTE_RIGHT': return NOTE_RIGHT_R;
			default: return checkMultiKey(name, JUST_RELEASED);
		}
	}
}

class CnePlayerSettings {
	public static var solo(get, never):CnePlayerSettings;
	static var _solo:CnePlayerSettings = new CnePlayerSettings();
	static function get_solo():CnePlayerSettings return _solo;
	public var controls:CneControlsProxy = new CneControlsProxy();
	public function new() {}
}

class CneThreadUtil {
	public static inline function create(fn:Void->Void) { if (fn != null) fn(); }
	public static inline function exec(fn:Void->Void) { if (fn != null) fn(); }
	public static inline function execAsync(fn:Void->Void) { if (fn != null) fn(); }
}

class CneMemoryUtil {
	public static function currentMemUsage():Int {
		#if cpp
		return Std.int(cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE));
		#elseif sys
		return Std.int(openfl.system.System.totalMemory);
		#else
		return 0;
		#end
	}
	public static function clearMajor() {
		#if cpp
		cpp.vm.Gc.run(true);
		#end
	}
	public static function clearMinor() {
		#if cpp
		cpp.vm.Gc.run(false);
		#end
	}
}

class CneDiscordUtil {
	public static var currentID(default, set):String = null;
	public static var discordThread:Dynamic = null;
	public static var ready(get, never):Bool;
	public static var initialized(get, never):Bool;
	public static var user:Dynamic = null;
	public static var lastPresence:Dynamic = null;
	public static var config:Dynamic = null;
	public static var script:Dynamic = null;
	public static var anyResponse:CneDynamicSignal1<String> = new CneDynamicSignal1<String>();

	public static var REPLY_NO:Int = 0;
	public static var REPLY_YES:Int = 1;
	public static var REPLY_IGNORE:Int = 2;
	public static var PARTY_PRIVATE:Int = 0;
	public static var PARTY_PUBLIC:Int = 1;

	static function get_ready():Bool {
		#if DISCORD_ALLOWED
		return backend.DiscordClient.isInitialized;
		#else
		return false;
		#end
	}

	static function get_initialized():Bool {
		#if DISCORD_ALLOWED
		return backend.DiscordClient.isInitialized;
		#else
		return false;
		#end
	}

	static function set_currentID(id:String):String {
		currentID = id;
		#if DISCORD_ALLOWED
		if (online.OnlineManager.isInMatch()) return id;
		if (ClientPrefs.data != null && !ClientPrefs.data.discordRPC) return id;
		if (id != null && id.trim().length > 0)
			backend.DiscordClient.clientID = id.trim();
		else
			backend.DiscordClient.resetClientID();
		#end
		return currentID;
	}

	public static function init() {
		reloadJsonData();
	}

	public static function reloadJsonData() {
		config = {};
		var jsonPath = CnePaths.json('config/discord');
		if (CneAssets.exists(jsonPath)) {
			try {
				var parsed:Dynamic = CneJsonHelper.parse(CneAssets.getText(jsonPath));
				if (parsed != null) config = parsed;
			} catch (_:Dynamic) {}
		}
		if (online.OnlineManager.isInMatch()) return;
		#if DISCORD_ALLOWED
		if (ClientPrefs.data != null && !ClientPrefs.data.discordRPC) return;
		var cid:String = (config != null && config.clientID != null) ? Std.string(config.clientID).trim() : '';
		if (cid.length > 0) currentID = cid;
		#end
	}

	public static function reset() {
		config = null;
		lastPresence = null;
		currentID = null;
		if (script != null) {
			try { script.call('destroy', []); } catch (_:Dynamic) {}
			script = null;
		}
	}

	public static function loadScript() {}

	public static function event(name:String, ev:Dynamic):Dynamic {
		if (script != null) {
			try { script.call(name, [ev]); } catch (_:Dynamic) {}
		}
		return ev;
	}

	public static function call(name:String, ?args:Array<Dynamic>) {
		if (script != null) {
			try { script.call(name, args); } catch (_:Dynamic) {}
		}
	}

	public static function changePresence(details:String, ?state:String, ?smallImageKey:String) {
		changePresenceAdvanced({
			details: details,
			state: state,
			smallImageKey: smallImageKey
		});
	}

	public static function changeSongPresence(details:String, ?state:String, ?audio:FlxSound, ?smallImageKey:String) {
		var startSec:Int = 0;
		var endSec:Int = 0;
		if (audio != null && audio.playing) {
			var startMs:Float = Date.now().getTime();
			var remMs:Float = audio.length - audio.time;
			if (remMs < 0) remMs = 0;
			startSec = Std.int(startMs / 1000);
			endSec = Std.int((startMs + remMs) / 1000);
		}
		changePresenceAdvanced({
			details: details,
			state: state,
			smallImageKey: smallImageKey,
			startTimestamp: startSec,
			endTimestamp: endSec
		});
	}

	public static function changePresenceSince(details:String, ?state:String, ?smallImageKey:String, ?time:Float) {
		var tMs:Float = (time != null) ? time : Date.now().getTime();
		changePresenceAdvanced({
			details: details,
			state: state,
			smallImageKey: smallImageKey,
			startTimestamp: Std.int(tMs / 1000)
		});
	}

	public static function changePresenceAdvanced(data:Dynamic) {
		if (data == null) return;
		if (online.OnlineManager.isInMatch()) return;
		#if DISCORD_ALLOWED
		if (ClientPrefs.data != null && !ClientPrefs.data.discordRPC) {
			clearPresence();
			return;
		}
		var det:String = (data.details != null) ? Std.string(data.details) : '';
		var st:String = (data.state != null) ? Std.string(data.state) : '';
		var sm:String = (data.smallImageKey != null) ? Std.string(data.smallImageKey) : '';
		var lg:String = (data.largeImageKey != null) ? Std.string(data.largeImageKey)
			: ((config != null && config.logoKey != null) ? Std.string(config.logoKey) : 'icon');
		var lgTxt:String = (data.largeImageText != null) ? Std.string(data.largeImageText)
			: ((config != null && config.logoText != null) ? Std.string(config.logoText) : '');
		var startSec:Int = (data.startTimestamp != null) ? Std.int(data.startTimestamp) : 0;
		var endSec:Int = (data.endTimestamp != null) ? Std.int(data.endTimestamp) : 0;
		lastPresence = data;
		backend.DiscordClient.changePresenceRaw(det, st, sm, lg, lgTxt, startSec, endSec);
		#end
	}

	public static function clearPresence() {
		if (online.OnlineManager.isInMatch()) return;
		#if DISCORD_ALLOWED
		backend.DiscordClient.clearPresence();
		#end
	}

	public static function shutdown() {
		reset();
	}

	public static function respond(userId:String, reply:Int) {}
	public static function sendCustomCommand(data:Dynamic) {}
	public static function setDebugMode(mode:Bool) {}
}

class CneWindowUtils {
	public static var title(default, set):String = 'Uli Engine';
	static function set_title(value:String):String {
		title = (value != null) ? value : 'Uli Engine';
		updateTitle();
		return title;
	}
	public static var prefix(default, set):String = '';
	static function set_prefix(value:String):String {
		prefix = (value != null) ? value : '';
		updateTitle();
		return prefix;
	}
	public static var suffix(default, set):String = '';
	static function set_suffix(value:String):String {
		suffix = (value != null) ? value : '';
		updateTitle();
		return suffix;
	}
	public static var endfix(get, set):String;
	static function get_endfix():String return suffix;
	static function set_endfix(value:String):String return suffix = value;
	public static var winTitle(get, set):String;
	static function get_winTitle():String return title;
	static function set_winTitle(value:String):String return title = value;
	public static var preventClosing:Bool = false;
	public static var onClosing:Void->Void = null;
	public static inline function resetClosing() {}
	public static inline function init() {}
	public static function resetTitle() {
		prefix = '';
		suffix = '';
		title = 'Uli Engine';
	}
	public static function resetIcon() {}
	public static function setResolution(?width:Int, ?height:Int, ?updateWindow:Bool = true) {}
	public static function resetAffixes(?update:Bool = true) {
		prefix = '';
		suffix = '';
		if (update) updateTitle();
	}
	public static function setWindow(?newTitle:String, ?image:String) {
		if (newTitle != null) title = newTitle;
	}
	public static function updateTitle() {
		try {
			if (lime.app.Application.current != null && lime.app.Application.current.window != null)
				lime.app.Application.current.window.title = '$prefix$title$suffix';
		} catch (_:Dynamic) {}
	}
}

class CneFunkinSave {
	public static var highscores:Map<String, Dynamic> = new Map();
	public static var save(get, never):flixel.util.FlxSave;
	static function get_save():flixel.util.FlxSave return FlxG.save;
	public static function init() {}
	public static function load() {}
	public static function flush() {
		try { if (FlxG.save != null) FlxG.save.flush(); } catch (_:Dynamic) {}
	}
	static function resolveSongKey(name:String, diff:String):String {
		var s = (name != null) ? name.toLowerCase().trim().replace(' ', '-') : '';
		var d = (diff != null && diff.trim().length > 0) ? diff.toLowerCase().trim() : 'normal';
		return (d == 'normal') ? s : (s + '-' + d);
	}
	public static function getSongHighscore(name:String, diff:String, ?variation:String, ?changes:Array<Dynamic>):Dynamic {
		var rawKey = resolveSongKey(name, diff);
		var scoreVal:Int = 0;
		var accVal:Float = 0.0;
		if (backend.Highscore.songScores != null) {
			if (backend.Highscore.songScores.exists(rawKey))
				scoreVal = backend.Highscore.songScores.get(rawKey);
			else if (name != null && backend.Highscore.songScores.exists(name.toLowerCase()))
				scoreVal = backend.Highscore.songScores.get(name.toLowerCase());
		}
		if (backend.Highscore.songRating != null) {
			if (backend.Highscore.songRating.exists(rawKey))
				accVal = backend.Highscore.songRating.get(rawKey);
			else if (name != null && backend.Highscore.songRating.exists(name.toLowerCase()))
				accVal = backend.Highscore.songRating.get(name.toLowerCase());
		}
		if (scoreVal <= 0 && highscores.exists(rawKey))
			return highscores.get(rawKey);
		return {score: scoreVal, accuracy: accVal, misses: 0, date: null, hits: {}};
	}
	public static function setSongHighscore(name:String, diff:String, ?variation:String, ?highscore:Dynamic, ?changes:Array<Dynamic>, ?force:Bool):Bool {
		var rawKey = resolveSongKey(name, diff);
		if (highscore != null) highscores.set(rawKey, highscore);
		return true;
	}
	public static function getWeekHighscore(name:String, diff:String):Dynamic {
		var rawKey = resolveSongKey(name, diff);
		var sc:Int = (backend.Highscore.weekScores != null && backend.Highscore.weekScores.exists(rawKey)) ? backend.Highscore.weekScores.get(rawKey) : 0;
		return {score: sc, accuracy: 0.0, misses: 0, date: null, hits: {}};
	}
	public static function setWeekHighscore(name:String, diff:String, highscore:Dynamic, ?force:Bool):Bool {
		return true;
	}
}

class CneHighscoreEntry {
	public var score:Int = 0;
	public var accuracy:Float = 0.0;
	public var misses:Int = 0;
	public var date:String = null;
	public var hits:Dynamic = {};

	public function new(?score:Int = 0, ?accuracy:Float = 0.0, ?misses:Int = 0, ?date:String = null) {
		this.score = score;
		this.accuracy = accuracy;
		this.misses = misses;
		this.date = date;
	}
}

class CneWeek {
	public static function loadWeek(name:String, ?isStory:Bool = true):Dynamic {
		if (name == null || name.trim().length == 0) return null;
		var clean = name.trim();
		if (clean.toLowerCase().endsWith('.xml')) clean = clean.substr(0, clean.length - 4);
		else if (clean.toLowerCase().endsWith('.json')) clean = clean.substr(0, clean.length - 5);
		var songs:Array<Dynamic> = [];
		var diffs:Array<String> = [];
		var weekName:String = clean;
		var loaded = false;
		for (xp in ['data/weeks/weeks/' + clean + '.xml', 'data/weeks/' + clean + '.xml']) {
			if (CneAssets.exists(xp)) {
				var raw = CneAssets.getText(xp);
				if (raw != null && raw.trim().length > 0) {
					try {
						var root = Xml.parse(raw).firstElement();
						if (root != null) {
							if (root.exists('name')) weekName = root.get('name');
							for (el in root.elements()) {
								if (el.nodeName == 'song') {
									var sTxt = '';
									for (ch in el) {
										if (ch.nodeType == Xml.PCData || ch.nodeType == Xml.CData)
											sTxt += ch.nodeValue;
									}
									sTxt = sTxt.trim();
									if (sTxt.length == 0 && el.exists('name')) sTxt = el.get('name').trim();
									if (sTxt.length > 0) {
										songs.push({
											name: sTxt,
											hide: el.exists('hide') && el.get('hide') == 'true'
										});
									}
								} else if (el.nodeName == 'difficulty' && el.exists('name')) {
									var d = el.get('name').trim();
									if (d.length > 0) diffs.push(d);
								}
							}
							loaded = true;
						}
					} catch (_:Dynamic) {}
				}
				if (loaded) break;
			}
		}
		if (!loaded) {
			for (jp in ['data/weeks/weeks/' + clean + '.json', 'data/weeks/' + clean + '.json']) {
				if (CneAssets.exists(jp)) {
					var rawJ = CneAssets.getText(jp);
					if (rawJ != null && rawJ.trim().length > 0) {
						try {
							var obj:Dynamic = haxe.Json.parse(rawJ);
							if (obj != null) {
								if (obj.name != null) weekName = Std.string(obj.name);
								if (obj.songs != null && Std.isOfType(obj.songs, Array)) {
									for (s in (cast obj.songs : Array<Dynamic>)) {
										if (s == null) continue;
										if (Std.isOfType(s, String)) songs.push({name: Std.string(s).trim(), hide: false});
										else if (Reflect.hasField(s, 'name')) songs.push({name: Std.string(Reflect.field(s, 'name')).trim(), hide: false});
										else if (Std.isOfType(s, Array) && (cast s : Array<Dynamic>).length > 0)
											songs.push({name: Std.string((cast s : Array<Dynamic>)[0]).trim(), hide: false});
									}
								}
								if (obj.difficulties != null && Std.isOfType(obj.difficulties, Array)) {
									for (d in (cast obj.difficulties : Array<Dynamic>)) {
										if (d != null) diffs.push(Std.string(d).trim());
									}
								}
								loaded = true;
							}
						} catch (_:Dynamic) {}
					}
					if (loaded) break;
				}
			}
		}
		if (diffs.length == 0) diffs = ['easy', 'normal', 'hard'];
		return {
			id: clean,
			name: weekName,
			songs: songs,
			difficulties: diffs,
			isStory: isStory
		};
	}
}

class CneNdllUtil {
	public static function getFunction(ndll:String, name:String, ?args:Int = 0):Dynamic {
		return Reflect.makeVarArgs(function(_:Array<Dynamic>):Dynamic return null);
	}
}

class CneMusicBeatTransition {
	public static var script:String = '';
	public static var skipNextTransIn:Bool = false;
	public static var skipNextTransOut:Bool = false;
}

@:keep
class CneTransitionType {
	public static var TILES:Int = 0;
	public static var FADE:Int = 1;
}

class CneCoolUtil {
	public static var defaultDifficulties:Array<String> = ['easy', 'normal', 'hard'];

	public static inline function fpsLerp(v1:Float, v2:Float, ratio:Float):Float {
		return FlxMath.lerp(v1, v2, getFPSRatio(ratio));
	}

	public static inline function getFPSRatio(ratio:Float):Float {
		return FlxMath.bound(1.0 - Math.pow(1.0 - ratio, FlxG.elapsed * 60.0), 0.0, 1.0);
	}

	public static inline function numberArray(max:Int, ?min:Int = 0):Array<Int> {
		var out:Array<Int> = [];
		for (i in min...max) out.push(i);
		return out;
	}

	public static inline function quantize(f:Float, snap:Float):Float {
		var m:Float = Math.fround(f * snap);
		return m / snap;
	}

	public static inline function maxInt(a:Int, b:Int):Int return a > b ? a : b;
	public static inline function minInt(a:Int, b:Int):Int return a < b ? a : b;
	public static inline function bound(v:Float, ?min:Float, ?max:Float):Float return FlxMath.bound(v, min, max);

	public static function playMenuSFX(?type:Int = 0, ?volume:Float = 1):FlxSound {
		var cneKey:String = switch (type) {
			case 1: CneFlags.DEFAULT_MENU_CONFIRM_SOUND;
			case 2: CneFlags.DEFAULT_MENU_CANCEL_SOUND;
			default: CneFlags.DEFAULT_MENU_SCROLL_SOUND;
		};
		var s:Sound = CneAssets.getSound(CnePaths.sound(cneKey), false);
		if (s != null) return FlxG.sound.play(s, volume);
		var key:String = switch (type) {
			case 1: 'confirmMenu';
			case 2: 'cancelMenu';
			default: 'scrollMenu';
		};
		return FlxG.sound.play(Paths.sound(key), volume);
	}

	public static function openURL(url:String) {
		backend.CoolUtil.browserLoad(url);
	}

	public static function playMusic(path:String, ?persist:Bool = false, ?volume:Float = 1.0, ?loop:Bool = true, ?bpm:Float = 102.0) {
		if (path == null || path.length == 0) return;
		var snd:Sound = CneAssets.getSound(path, false);
		if (snd == null) snd = CneAssets.getSound(CnePaths.music(path), false);
		if (snd != null) {
			FlxG.sound.playMusic(snd, volume, loop);
			if (bpm != null && bpm > 0) backend.Conductor.bpm = bpm;
		}
	}

	public static function playMenuSong(?fadeIn:Bool = false, ?name:String = null) {
		var key:String = (name != null && name.trim().length > 0) ? name.trim() : 'freakyMenu';
		var snd:Sound = CneAssets.getSound(CnePaths.music(key), false);
		if (snd == null && key != 'freakyMenu') snd = CneAssets.getSound(CnePaths.music('freakyMenu'), false);
		if (snd != null) {
			FlxG.sound.playMusic(snd, fadeIn ? 0.0 : 0.7, true);
			if (fadeIn && FlxG.sound.music != null) FlxG.sound.music.fadeIn(1.2, 0.0, 0.7);
			backend.Conductor.bpm = 102.0;
		} else {
			Paths.playMenuMusic(fadeIn ? 0.0 : 0.7);
		}
	}

	public static function getAttribs(el:Xml):Map<String, String> {
		var out:Map<String, String> = new Map();
		if (el == null) return out;
		for (a in el.attributes()) out.set(a, el.get(a));
		return out;
	}

	public static function loadAnimatedGraphic(spr:FlxSprite, path:String):FlxSprite {
		if (spr == null || path == null) return spr;
		var frames = CnePaths.getFrames(path);
		if (frames != null) spr.frames = frames;
		else {
			var g = CnePaths.getGraphic(path);
			if (g != null) spr.loadGraphic(g);
		}
		return spr;
	}

	public static function cameraCenter(spr:FlxObject, cam:FlxCamera, ?axes:FlxAxes):FlxObject {
		if (spr == null || cam == null) return spr;
		if (axes == null) axes = FlxAxes.XY;
		if (axes == FlxAxes.X || axes == FlxAxes.XY)
			spr.x = (cam.width - spr.width) * 0.5;
		if (axes == FlxAxes.Y || axes == FlxAxes.XY)
			spr.y = (cam.height - spr.height) * 0.5;
		return spr;
	}

	public static function setFieldDefault(obj:Dynamic, field:String, val:Dynamic) {
		if (obj == null || field == null) return;
		if (!Reflect.hasField(obj, field) || Reflect.field(obj, field) == null)
			Reflect.setField(obj, field, val);
	}

	public static function coolTextFile(path:String):Array<String> {
		var raw:String = CneAssets.getText(path);
		if (raw == null) return [];
		var out:Array<String> = [];
		for (line in raw.replace('\r\n', '\n').replace('\r', '\n').split('\n')) {
			var t = line.trim();
			if (t.length > 0 && !t.startsWith('#')) out.push(t);
		}
		return out;
	}

	public static function getFilename(file:String):String {
		if (file == null) return '';
		return new haxe.io.Path(file).file;
	}

	public static function flxeaseFromString(mainEase:String, ?suffix:String):flixel.tweens.EaseFunction {
		if (mainEase == null || mainEase.trim().length == 0)
			return FlxEase.linear;
		var key:String = mainEase.trim() + (mainEase == 'linear' || suffix == null ? '' : suffix);
		var fn:Dynamic = Reflect.field(FlxEase, key);
		if (fn != null) return fn;
		return psychlua.LuaUtils.getTweenEaseByString(key);
	}
}

class CneMathUtil {
	public static inline function maxInt(a:Int, b:Int):Int return a > b ? a : b;
	public static inline function minInt(a:Int, b:Int):Int return a < b ? a : b;
	public static inline function bound(v:Float, ?min:Float, ?max:Float):Float return FlxMath.bound(v, min, max);
	public static inline function clampInt(v:Int, min:Int, max:Int):Int return v < min ? min : (v > max ? max : v);
	public static inline function lerp(a:Float, b:Float, t:Float):Float return a + (b - a) * t;
	public static inline function wrap(v:Int, min:Int, max:Int):Int return FlxMath.wrap(v, min, max);
	public static inline function gcd(a:Int, b:Int):Int {
		a = a < 0 ? -a : a;
		b = b < 0 ? -b : b;
		while (b != 0) { var t = b; b = a % b; a = t; }
		return a == 0 ? 1 : a;
	}
	public static inline function lerpColor(c1:Int, c2:Int, t:Float):Int return FlxColor.interpolate(c1, c2, t);
	public static inline function mod(x:Float, y:Float):Float return ((x % y) + y) % y;
	public static function max(arr:Dynamic):Float {
		var best:Float = Math.NEGATIVE_INFINITY;
		if (Std.isOfType(arr, Array)) {
			for (v in (cast arr : Array<Dynamic>)) {
				var f:Float = v * 1.0;
				if (!Math.isNaN(f) && f > best) best = f;
			}
		}
		return (best == Math.NEGATIVE_INFINITY) ? 0.0 : best;
	}
	public static function min(arr:Dynamic):Float {
		var best:Float = Math.POSITIVE_INFINITY;
		if (Std.isOfType(arr, Array)) {
			for (v in (cast arr : Array<Dynamic>)) {
				var f:Float = v * 1.0;
				if (!Math.isNaN(f) && f < best) best = f;
			}
		}
		return (best == Math.POSITIVE_INFINITY) ? 0.0 : best;
	}
}

class CneSortedArrayUtil {
	public static function addSorted<T>(arr:Array<T>, item:T, getVal:T->Float):Int {
		var val:Float = getVal(item);
		var lo = 0;
		var hi:Int = arr.length;
		while (lo < hi) {
			var mid:Int = (lo + hi) >> 1;
			if (getVal(arr[mid]) <= val) lo = mid + 1;
			else hi = mid;
		}
		arr.insert(lo, item);
		return lo;
	}

	public static inline function measureTime(fn:Void->Void):Float {
		var t0:Float = haxe.Timer.stamp();
		if (fn != null) fn();
		return haxe.Timer.stamp() - t0;
	}
}

class CneScriptTimer {
	public static var activeTimers:Array<CneScriptTimer> = [];

	public var run:Void->Void = null;
	var _timer:haxe.Timer = null;
	var _stopped:Bool = false;
	var _ownerState:flixel.FlxState = null;

	public function new(time_ms:Int) {
		var delayMs:Int = (time_ms < 1) ? 1 : time_ms;
		_ownerState = flixel.FlxG.state;
		activeTimers.push(this);
		_timer = new haxe.Timer(delayMs);
		_timer.run = function():Void {
			var aliveInPlay = (CneSession.instance != null && !CneSession.instance.isDestroyed);
			var aliveInModMenu = (CNECompact.inModMenuMode && _ownerState != null && flixel.FlxG.state == _ownerState);
			if (_stopped || (!aliveInPlay && !aliveInModMenu)) {
				stop();
				return;
			}
			try {
				if (run != null) run();
			} catch (e:Dynamic) {
				trace('[CNECompact] Safe script timer error: ' + Std.string(e));
				stop();
			}
		};
	}

	public function stop() {
		if (_stopped) return;
		_stopped = true;
		if (_timer != null) {
			try { _timer.stop(); } catch (_:Dynamic) {}
			_timer = null;
		}
		activeTimers.remove(this);
	}

	public static function delay(f:Void->Void, time_ms:Int):CneScriptTimer {
		var t = new CneScriptTimer(time_ms);
		t.run = function():Void {
			t.stop();
			if (f != null) f();
		};
		return t;
	}

	public static inline function stamp():Float {
		return haxe.Timer.stamp();
	}

	public static function stopAll() {
		for (t in activeTimers.copy()) {
			if (t != null) t.stop();
		}
		activeTimers = [];
	}
}

class CneAudioAnalyzer {
	public var audio:FlxSound;
	public function new(?sound:FlxSound, ?bufferSize:Int = 256) {
		this.audio = sound;
	}
	public function analyze(?startTime:Float, ?endTime:Float):Float {
		if (audio == null || !audio.playing) return 0.0;
		return 0.0;
	}
}

class CneXMLUtil {
	public static function getAttribs(node:Access):Dynamic {
		var obj:Dynamic = {};
		if (node != null && node.x != null) {
			for (k in node.x.attributes()) Reflect.setField(obj, k, node.x.get(k));
		}
		return obj;
	}

	public static function addXMLAnimation(spr:FlxSprite, animNode:Access, ?loop:Bool = false):Dynamic {
		if (spr == null || animNode == null || animNode.x == null) return {success: false};
		var name:String = animNode.has.name ? animNode.att.name : null;
		var anim:String = animNode.has.anim ? animNode.att.anim : name;
		if (name == null || anim == null) return {success: false};
		var fps:Float = animNode.has.fps ? Std.parseFloat(animNode.att.fps) : 24.0;
		if (Math.isNaN(fps) || fps <= 0) fps = 24.0;
		var isLoop:Bool = animNode.has.loop ? (animNode.att.loop == 'true') : loop;
		var indicesStr:String = animNode.has.indices ? animNode.att.indices : null;
		var ox:Float = animNode.has.x ? Std.parseFloat(animNode.att.x) : 0.0;
		var oy:Float = animNode.has.y ? Std.parseFloat(animNode.att.y) : 0.0;
		if (Math.isNaN(ox)) ox = 0.0;
		if (Math.isNaN(oy)) oy = 0.0;

		var ok = false;
		if (spr.frames != null && spr.animation != null) {
			if (indicesStr != null && indicesStr.trim().length > 0) {
				var inds:Array<Int> = parseIndicesString(indicesStr);
				if (inds.length > 0) {
					spr.animation.addByIndices(name, anim, inds, "", fps, isLoop);
					ok = spr.animation.getByName(name) != null;
				}
			}
			if (!ok) {
				spr.animation.addByPrefix(name, anim, fps, isLoop);
				ok = spr.animation.getByName(name) != null;
			}
		}
		#if flxanimate
		if (!ok && Std.isOfType(spr, CneSprite)) {
			var cs:CneSprite = cast spr;
			if (cs.animateAtlas != null && cs.animateAtlas.anim != null) {
				try {
					if (indicesStr != null && indicesStr.trim().length > 0) {
						var inds = parseIndicesString(indicesStr);
						cs.animateAtlas.anim.addBySymbolIndices(name, anim, inds, fps, isLoop);
					} else {
						cs.animateAtlas.anim.addBySymbol(name, anim, fps, isLoop);
						if (cs.animateAtlas.anim.getByName(name) == null)
							cs.animateAtlas.anim.addByFrameLabel(name, anim, fps, isLoop);
					}
					ok = cs.animateAtlas.anim.getByName(name) != null;
				} catch (_:Dynamic) {}
			}
		}
		#end
		if (ok && Std.isOfType(spr, CneSprite)) {
			var cs:CneSprite = cast spr;
			cs.addOffset(name, ox, oy);
			var effType:String = animNode.has.type ? animNode.att.type.toLowerCase().trim() : cs.spriteAnimType;
			if (effType == 'beat' || effType == 'onbeat') {
				var isForced:Bool = animNode.has.forced ? (animNode.att.forced == 'true') : true;
				cs.beatAnims.push({name: name, forced: isForced});
			}
		}
		return {success: ok, name: name, anim: anim, x: ox, y: oy};
	}

	public static function parseIndicesString(raw:String):Array<Int> {
		var out:Array<Int> = [];
		if (raw == null) return out;
		for (part in raw.split(',')) {
			var s = part.trim();
			if (s.length == 0) continue;
			var rangeSep = s.indexOf('..');
			if (rangeSep > 0) {
				var a = Std.parseInt(s.substr(0, rangeSep).trim());
				var b = Std.parseInt(s.substr(rangeSep + 2).trim());
				if (a != null && b != null) {
					if (a <= b) for (k in a...b + 1) out.push(k);
					else { var k = a; while (k >= b) { out.push(k); k--; } }
				}
			} else {
				var v = Std.parseInt(s);
				if (v != null) out.push(v);
			}
		}
		return out;
	}

	public static function fixAnimName(name:String):String {
		if (name == null) return '';
		return name.trim();
	}

	public static function applyXMLSpriteProps(spr:FlxSprite, node:Access, ?defaultX:Float = 0, ?defaultY:Float = 0) {
		if (spr == null || node == null || node.x == null) return;
		var xVal:Float = node.has.x ? Std.parseFloat(node.att.x) : defaultX;
		var yVal:Float = node.has.y ? Std.parseFloat(node.att.y) : defaultY;
		if (!Math.isNaN(xVal)) spr.x = xVal;
		if (!Math.isNaN(yVal)) spr.y = yVal;

		var sc:Float = node.has.scale ? Std.parseFloat(node.att.scale) : 1.0;
		if (Math.isNaN(sc) || sc <= 0) sc = 1.0;
		var sx:Float = node.has.scalex ? Std.parseFloat(node.att.scalex) : sc;
		var sy:Float = node.has.scaley ? Std.parseFloat(node.att.scaley) : sc;
		if (!Math.isNaN(sx) && !Math.isNaN(sy) && (sx != 1.0 || sy != 1.0)) {
			spr.scale.set(sx, sy);
		}

		if (node.has.scroll) {
			var sf = Std.parseFloat(node.att.scroll);
			if (!Math.isNaN(sf)) spr.scrollFactor.set(sf, sf);
		}
		if (node.has.scrollx) {
			var sfx = Std.parseFloat(node.att.scrollx);
			if (!Math.isNaN(sfx)) spr.scrollFactor.x = sfx;
		}
		if (node.has.scrolly) {
			var sfy = Std.parseFloat(node.att.scrolly);
			if (!Math.isNaN(sfy)) spr.scrollFactor.y = sfy;
		}
		if (node.has.alpha) {
			var al = Std.parseFloat(node.att.alpha);
			if (!Math.isNaN(al)) spr.alpha = al;
		}
		if (node.has.flipX) spr.flipX = (node.att.flipX == 'true');
		if (node.has.flipY) spr.flipY = (node.att.flipY == 'true');
		if (node.has.antialiasing) spr.antialiasing = (node.att.antialiasing == 'true');
		if (node.has.angle) {
			var ang = Std.parseFloat(node.att.angle);
			if (!Math.isNaN(ang)) spr.angle = ang;
		}
		if (node.has.color) {
			var col = FlxColor.fromString(node.att.color);
			if (col != null) spr.color = col;
		}
		if (node.has.blend) {
			var b = parseBlendMode(node.att.blend);
			if (b != null) spr.blend = b;
		}
		if (node.has.zoomfactor && Std.isOfType(spr, CneSprite)) {
			var zf = Std.parseFloat(node.att.zoomfactor);
			if (!Math.isNaN(zf)) cast(spr, CneSprite).zoomFactor = zf;
		}
		if (node.has.updateHitbox && node.att.updateHitbox == 'true') {
			spr.updateHitbox();
		}
	}

	public static function applyXMLProperties(target:Dynamic, node:Access) {
		if (target == null || node == null) return;
		for (pNode in node.nodes.property) {
			if (!pNode.has.name || !pNode.has.value) continue;
			var propPath = pNode.att.name.trim();
			var valStr = pNode.att.value.trim();
			var pType = pNode.has.type ? pNode.att.type.trim().toLowerCase() : 'string';
			var typedVal:Dynamic = switch (pType) {
				case 'float' | 'f' | 'number': Std.parseFloat(valStr);
				case 'int' | 'i' | 'integer': Std.parseInt(valStr);
				case 'bool' | 'b' | 'boolean': (valStr.toLowerCase() == 'true' || valStr == '1');
				case 'color' | 'c': FlxColor.fromString(valStr);
				default: valStr;
			};
			var parts = propPath.split('.');
			var curObj:Dynamic = target;
			for (idx in 0...parts.length - 1) {
				if (curObj == null) break;
				curObj = try Reflect.getProperty(curObj, parts[idx]) catch (_:Dynamic) null;
			}
			if (curObj != null) {
				try Reflect.setProperty(curObj, parts[parts.length - 1], typedVal) catch (_:Dynamic) {}
			}
		}
	}

	public static function parseBlendMode(name:String):Null<BlendMode> {
		if (name == null) return null;
		return switch (name.trim().toLowerCase()) {
			case 'add': BlendMode.ADD;
			case 'alpha': BlendMode.ALPHA;
			case 'darken': BlendMode.DARKEN;
			case 'difference': BlendMode.DIFFERENCE;
			case 'erase': BlendMode.ERASE;
			case 'hardlight': BlendMode.HARDLIGHT;
			case 'invert': BlendMode.INVERT;
			case 'layer': BlendMode.LAYER;
			case 'lighten': BlendMode.LIGHTEN;
			case 'multiply': BlendMode.MULTIPLY;
			case 'normal': BlendMode.NORMAL;
			case 'overlay': BlendMode.OVERLAY;
			case 'screen': BlendMode.SCREEN;
			case 'shader': BlendMode.SHADER;
			case 'subtract': BlendMode.SUBTRACT;
			default: null;
		};
	}
}

// ASSET SYSTEM (SINGLE CACHE UNIFIED WITH PSYCH Paths.currentTrackedAssets)

@:access(flixel.system.frontEnds.BitmapFrontEnd)
class CneAssets {
	public static var trackedSounds:Array<String> = [];
	static var missingAssetCache:Map<String, Bool> = new Map();
	static var resolvedPathCache:Map<String, String> = new Map();
	static var textCache:Map<String, String> = new Map();
	static var contentRootsCache:Map<String, Array<String>> = new Map();

	public static function resolveContentRoots(?modFolder:String):Array<String> {
		var bases:Array<String> = resolveModRoots(modFolder);
		if (bases == null || bases.length == 0) return [];
		#if sys
		var cacheKey = bases.join('|');
		if (contentRootsCache.exists(cacheKey)) return contentRootsCache.get(cacheKey);
		var roots:Array<String> = [];
		var seenRoots:Map<String, Bool> = new Map();
		inline function pushRoot(p:String) {
			if (p == null || p.length == 0) return;
			var k:String = p.replace('\\', '/').toLowerCase();
			if (!seenRoots.exists(k)) {
				seenRoots.set(k, true);
				roots.push(p);
			}
		}
		for (base in bases) {
			pushRoot(base);
			var contentDir = base + '/content';
			if (FileSystem.exists(contentDir) && FileSystem.isDirectory(contentDir)) {
				var seen:Map<String, Bool> = new Map();
				var orderPath = contentDir + '/order.txt';
				if (FileSystem.exists(orderPath) && !FileSystem.isDirectory(orderPath)) {
					try {
						for (line in File.getContent(orderPath).replace('\r\n', '\n').split('\n')) {
							var pack = line.trim();
							if (pack.length == 0 || pack.startsWith('#') || pack.startsWith('//')) continue;
							var subDir = contentDir + '/' + pack;
							if (FileSystem.exists(subDir) && FileSystem.isDirectory(subDir) && !seen.exists(pack.toLowerCase())) {
								seen.set(pack.toLowerCase(), true);
								pushRoot(subDir);
							}
						}
					} catch (_:Dynamic) {}
				}
				try {
					for (entry in Mods.readSortedDirectory(contentDir)) {
						if (entry == null || entry.startsWith('.')) continue;
						var low = entry.toLowerCase();
						if (seen.exists(low)) continue;
						var subDir = contentDir + '/' + entry;
						if (FileSystem.isDirectory(subDir)) {
							seen.set(low, true);
							pushRoot(subDir);
						}
					}
				} catch (_:Dynamic) {}
			}
		}
		contentRootsCache.set(cacheKey, roots);
		return roots;
		#else
		return bases;
		#end
	}

	public static inline function normId(id:String):String {
		if (id == null) return '';
		var out = id.replace('\\', '/');
		while (out.indexOf('//') >= 0) out = out.replace('//', '/');
		while (out.startsWith('./')) out = out.substr(2);
		return out;
	}

	public static function resolveModScope():String {
		var onlineRoot:String = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0) ? Mods.onlineModCacheRoot : '';
		var modName:String = (CNECompact.activeMod != null && CNECompact.activeMod.length > 0) ? CNECompact.activeMod : ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '');
		if (onlineRoot.length > 0) return '__cache__${onlineRoot}::${Mods.onlineStrictCacheOnly ? 1 : 0}::${modName}';
		return modName;
	}

	public static function makeBitmapCacheKey(id:String):String {
		var clean:String = normId(id);
		if (clean.startsWith('cne::')) return clean;
		return 'cne::' + resolveModScope() + '::' + clean;
	}

	public static function resolveModRoots(?modFolder:String):Array<String> {
		var target:String = (modFolder != null && modFolder.length > 0) ? modFolder : CNECompact.activeMod;
		if (target == null || target.length == 0) target = Mods.currentModDirectory;
		if (target == null || target.length == 0) return [];
		var out:Array<String> = [];
		#if sys
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0) {
			var onlineBase = Mods.onlineModCacheRoot.replace('\\', '/');
			while (onlineBase.length > 0 && onlineBase.endsWith('/'))
				onlineBase = onlineBase.substr(0, onlineBase.length - 1);
			if (onlineBase.length > 0 && FileSystem.exists(onlineBase) && FileSystem.isDirectory(onlineBase)) {
				var baseLeaf:String = haxe.io.Path.withoutDirectory(onlineBase);
				if (baseLeaf.toLowerCase() == target.toLowerCase()) {
					out.push(onlineBase);
				} else {
					var onlineCand = haxe.io.Path.join([onlineBase, target]);
					if (FileSystem.exists(onlineCand) && FileSystem.isDirectory(onlineCand))
						out.push(onlineCand);
					else if (FileSystem.exists(onlineBase + '/songs')
						|| FileSystem.exists(onlineBase + '/data')
						|| FileSystem.exists(onlineBase + '/content'))
						out.push(onlineBase);
				}
			}
			if (Mods.onlineStrictCacheOnly)
				return out;
		}
		var cand:String = Paths.mods(target);
		if (FileSystem.exists(cand) && FileSystem.isDirectory(cand)) {
			var candLow = cand.replace('\\', '/').toLowerCase();
			var dup = false;
			for (existing in out) {
				if (existing.replace('\\', '/').toLowerCase() == candLow) { dup = true; break; }
			}
			if (!dup) out.push(cand);
		}
		#end
		return out;
	}

	public static function resolveModRoot(?modFolder:String):String {
		var roots = resolveModRoots(modFolder);
		return (roots != null && roots.length > 0) ? roots[0] : null;
	}

	static function stripAssetPrefix(id:String):{rel:String, forceSource:Bool, forceMods:Bool} {
		var clean:String = normId(id);
		var forceSource = false;
		var forceMods = false;
		if (clean.startsWith('mods/')) {
			forceMods = true;
			clean = clean.substr(5);
			if (CNECompact.activeMod != null && CNECompact.activeMod.length > 0 && clean.startsWith(CNECompact.activeMod + '/'))
				clean = clean.substr(CNECompact.activeMod.length + 1);
		} else if (clean.startsWith('assets/')) {
			clean = clean.substr(7);
		}
		return {rel: clean, forceSource: forceSource, forceMods: forceMods};
	}

	public static function resolveCaseInsensitivePath(baseDir:String, relPath:String):String {
		#if sys
		if (baseDir == null || relPath == null || baseDir.length == 0) return null;
		var direct = baseDir + '/' + relPath;
		if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct)) return direct;

		var parts:Array<String> = relPath.split('/');
		var cur:String = baseDir;
		for (i in 0...parts.length) {
			var seg:String = parts[i];
			if (seg == null || seg.length == 0) continue;
			var nextDirect = cur + '/' + seg;
			var isLast = (i == parts.length - 1);
			if (FileSystem.exists(nextDirect) && (isLast ? !FileSystem.isDirectory(nextDirect) : FileSystem.isDirectory(nextDirect))) {
				cur = nextDirect;
				continue;
			}
			if (!FileSystem.exists(cur) || !FileSystem.isDirectory(cur)) return null;
			var targetLow = seg.toLowerCase();
			var matched:String = null;
			try {
				for (entry in FileSystem.readDirectory(cur)) {
					if (entry.toLowerCase() == targetLow) {
						var p = cur + '/' + entry;
						if (isLast ? !FileSystem.isDirectory(p) : FileSystem.isDirectory(p)) {
							matched = p;
							break;
						}
					}
				}
			} catch (_:Dynamic) {}
			if (matched == null) return null;
			cur = matched;
		}
		return (FileSystem.exists(cur) && !FileSystem.isDirectory(cur)) ? cur : null;
		#else
		return null;
		#end
	}

	public static function getPath(id:String, ?type:AssetType):String {
		if (id == null || id.length == 0) return id;
		var clean:String = normId(id);
		if (clean.startsWith('cne::')) {
			var idx:Int = clean.lastIndexOf('::');
			if (idx >= 0) clean = clean.substr(idx + 2);
		}
		var pathCacheKey:String = resolveModScope() + '::' + (type != null ? Std.string(type) + '::' : '') + clean;
		if (resolvedPathCache.exists(pathCacheKey))
			return resolvedPathCache.get(pathCacheKey);

		#if sys
		if (FileSystem.exists(clean) && !FileSystem.isDirectory(clean)) {
			resolvedPathCache.set(pathCacheKey, clean);
			return clean;
		}
		#end

		var info = stripAssetPrefix(clean);
		var rel:String = info.rel;

		#if sys
		if (!info.forceSource) {
			for (mRoot in resolveContentRoots()) {
				var found:String = resolveCaseInsensitivePath(mRoot, rel);
				if (found != null) {
					resolvedPathCache.set(pathCacheKey, found);
					return found;
				}
			}
			if (!info.forceMods) {
				var globalMods = Mods.getGlobalMods();
				for (gm in globalMods) {
					for (gRoot in resolveContentRoots(gm)) {
						var gf = resolveCaseInsensitivePath(gRoot, rel);
						if (gf != null) {
							resolvedPathCache.set(pathCacheKey, gf);
							return gf;
						}
					}
				}
			}
			var psychShared = 'assets/shared/' + rel;
			if (FileSystem.exists(psychShared) && !FileSystem.isDirectory(psychShared)) {
				resolvedPathCache.set(pathCacheKey, psychShared);
				return psychShared;
			}
			var psychRoot = 'assets/' + rel;
			if (FileSystem.exists(psychRoot) && !FileSystem.isDirectory(psychRoot)) {
				resolvedPathCache.set(pathCacheKey, psychRoot);
				return psychRoot;
			}
			// that are not overridden inside the mod folder
			if (rel.startsWith('images/game/')) {
				var subRel = rel.substr('images/game/'.length);
				var uiFallbacks:Array<String> = [];
				if (subRel.startsWith('score/')) {
					var scoreRest = subRel.substr('score/'.length);
					uiFallbacks.push('assets/shared/images/' + scoreRest);
					uiFallbacks.push('assets/images/' + scoreRest);
				} else if (subRel.startsWith('notes/default.')) {
					var noteExt = subRel.substr('notes/default'.length);
					uiFallbacks.push('assets/shared/images/noteSkins/NOTE_assets' + noteExt);
				} else {
					uiFallbacks.push('assets/shared/images/' + subRel);
					uiFallbacks.push('assets/images/' + subRel);
				}
				for (fb in uiFallbacks) {
					if (FileSystem.exists(fb) && !FileSystem.isDirectory(fb)) {
						resolvedPathCache.set(pathCacheKey, fb);
						return fb;
					}
				}
			}
		}
		#end

		var openflCands:Array<String> = ['assets/shared/' + rel, 'assets/' + rel, 'assets/songs/' + rel, clean, rel];
		if (rel.startsWith('images/game/')) {
			var subRel = rel.substr('images/game/'.length);
			if (subRel.startsWith('score/')) {
				var scoreRest = subRel.substr('score/'.length);
				openflCands.push('assets/shared/images/' + scoreRest);
				openflCands.push('assets/images/' + scoreRest);
			} else if (subRel.startsWith('notes/default.')) {
				openflCands.push('assets/shared/images/noteSkins/NOTE_assets' + subRel.substr('notes/default'.length));
			} else {
				openflCands.push('assets/shared/images/' + subRel);
				openflCands.push('assets/images/' + subRel);
			}
		}
		for (cand in openflCands) {
			if (OpenFlAssets.exists(cand, type) || (type == null && OpenFlAssets.exists(cand))) {
				resolvedPathCache.set(pathCacheKey, cand);
				return cand;
			}
		}
		return 'assets/' + rel;
	}

	public static function existsInMods(id:String, ?type:AssetType):Bool {
		if (id == null || id.length == 0) return false;
		var clean:String = normId(id);
		var info = stripAssetPrefix(clean);
		if (info.forceSource) return false;
		var rel:String = info.rel;
		#if sys
		for (mRoot in resolveContentRoots()) {
			if (resolveCaseInsensitivePath(mRoot, rel) != null) return true;
		}
		if (!info.forceMods) {
			for (gm in Mods.getGlobalMods()) {
				for (gRoot in resolveContentRoots(gm)) {
					if (resolveCaseInsensitivePath(gRoot, rel) != null) return true;
				}
			}
		}
		#end
		return false;
	}

	public static function exists(id:String, ?type:AssetType):Bool {
		if (id == null || id.length == 0) return false;
		var clean:String = normId(id);
		var scope:String = resolveModScope();
		var pathCacheKey:String = scope + '::' + (type != null ? Std.string(type) + '::' : '') + clean;
		if (resolvedPathCache.exists(pathCacheKey)) return true;
		var cacheKey:String = (type != null ? Std.string(type) + '::' : '') + scope + '::' + clean;
		if (missingAssetCache.exists(cacheKey)) return false;

		var p:String = getPath(clean, type);
		if (resolvedPathCache.exists(pathCacheKey)) return true;
		#if sys
		if (p != null && FileSystem.exists(p) && !FileSystem.isDirectory(p)) {
			resolvedPathCache.set(pathCacheKey, p);
			return true;
		}
		#end
		var ok:Bool = OpenFlAssets.exists(p, type) || (type == null && OpenFlAssets.exists(p));
		if (ok) resolvedPathCache.set(pathCacheKey, p);
		else missingAssetCache.set(cacheKey, true);
		return ok;
	}

	public static function getText(id:String):String {
		if (id == null || id.length == 0) return null;
		var tKey = resolveModScope() + '::' + normId(id);
		if (textCache.exists(tKey)) return textCache.get(tKey);
		var p:String = getPath(id, TEXT);
		#if sys
		if (p != null && FileSystem.exists(p) && !FileSystem.isDirectory(p)) {
			try {
				var txt = File.getContent(p);
				if (txt != null) textCache.set(tKey, txt);
				return txt;
			} catch (_:Dynamic) {}
		}
		#end
		try {
			if (OpenFlAssets.exists(p, TEXT) || OpenFlAssets.exists(p)) {
				var txt = OpenFlAssets.getText(p);
				if (txt != null) textCache.set(tKey, txt);
				return txt;
			}
		} catch (_:Dynamic) {}
		return null;
	}

	public static function getBytes(id:String):haxe.io.Bytes {
		var p:String = getPath(id, BINARY);
		#if sys
		if (p != null && FileSystem.exists(p) && !FileSystem.isDirectory(p)) {
			try { return File.getBytes(p); } catch (_:Dynamic) {}
		}
		#end
		try {
			if (OpenFlAssets.exists(p, BINARY) || OpenFlAssets.exists(p))
				return OpenFlAssets.getBytes(p);
		} catch (_:Dynamic) {}
		return null;
	}

	public static function hasCachedBitmap(id:String):Bool {
		var cacheKey:String = makeBitmapCacheKey(id);
		var g:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		return Paths.isGraphicValid(g);
	}

	public static function cacheExternalBitmap(id:String, bmp:BitmapData, ?allowGPU:Bool = false):FlxGraphic {
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0) return null;
		var cacheKey:String = makeBitmapCacheKey(id);
		var existing:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(existing)) {
			if (!Paths.localTrackedAssets.contains(cacheKey))
				Paths.localTrackedAssets.push(cacheKey);
			return existing;
		}
		// keep CPU readable pixels unless huge sheet warrants GPU upload on low-RAM devices
		var lowId:String = id != null ? id.toLowerCase() : '';
		var canGPU = allowGPU && (bmp.width * bmp.height >= 2097152)
			&& !lowId.contains('icons/') && !lowId.contains('note') && !lowId.contains('alphabet') && !lowId.contains('health');
		var g:FlxGraphic = Paths.cacheBitmap(id, null, bmp, canGPU, cacheKey);
		if (g != null && !CnePaths.trackedGraphicKeys.contains(cacheKey))
			CnePaths.trackedGraphicKeys.push(cacheKey);
		return g;
	}

	public static function getBitmapData(id:String, ?useCache:Bool = true):BitmapData {
		var g:FlxGraphic = CnePaths.getGraphic(id, useCache);
		return g != null ? g.bitmap : null;
	}

	public static function hasCachedSound(id:String):Bool {
		var key:String = makeBitmapCacheKey(id);
		if (Paths.currentTrackedSounds.exists(key)) {
			return isSoundValid(Paths.currentTrackedSounds.get(key));
		}
		return false;
	}

	@:access(openfl.media.Sound)
	public static function isSoundValid(s:Sound):Bool {
		if (s == null) return false;
		try {
			if (s.__buffer == null) return false;
			return true;
		} catch (_:Dynamic) {
			return false;
		}
	}

	public static function cacheExternalSound(id:String, s:Sound) {
		if (!isSoundValid(s)) return;
		var key:String = makeBitmapCacheKey(id);
		Paths.currentTrackedSounds.set(key, s);
		if (!Paths.localTrackedAssets.contains(key))
			Paths.localTrackedAssets.push(key);
		if (!trackedSounds.contains(key))
			trackedSounds.push(key);
	}

	public static function getSound(id:String, ?allowStream:Bool = false):Sound {
		var p:String = getPath(id, SOUND);
		if (allowStream && Paths.isAudioStreamingEnabled()) {
			var streamed:Sound = Paths.tryLoadStreamedOggPath(p);
			if (isSoundValid(streamed)) return streamed;
		}
		var key:String = makeBitmapCacheKey(id);
		if (Paths.currentTrackedSounds.exists(key)) {
			var existing:Sound = Paths.currentTrackedSounds.get(key);
			if (isSoundValid(existing)) {
				if (!Paths.localTrackedAssets.contains(key))
					Paths.localTrackedAssets.push(key);
				return existing;
			}
			Paths.currentTrackedSounds.remove(key);
		}
		var snd:Sound = null;
		#if sys
		if (p != null && FileSystem.exists(p) && !FileSystem.isDirectory(p)) {
			try {
				var rawBytes = File.getBytes(p);
				var buf = (rawBytes != null) ? AudioBuffer.fromBytes(rawBytes) : null;
				if (buf != null) snd = Sound.fromAudioBuffer(buf);
				else snd = Sound.fromFile(p);
			} catch (_:Dynamic) {
				try { snd = Sound.fromFile(p); } catch (_:Dynamic) { snd = null; }
			}
		}
		#end
		if (snd == null && (OpenFlAssets.exists(p, SOUND) || OpenFlAssets.exists(p))) {
			try { snd = OpenFlAssets.getSound(p, false); } catch (_:Dynamic) { snd = null; }
		}
		if (isSoundValid(snd)) {
			cacheExternalSound(id, snd);
			return snd;
		}
		return null;
	}

	public static function clearMissingCaches() {
		missingAssetCache.clear();
		resolvedPathCache.clear();
		textCache.clear();
		contentRootsCache.clear();
		CnePaths.clearFolderCaches();
	}

	public static function clearCaches(?clearUnused:Bool = true, ?forceGc:Bool = false) {
		missingAssetCache.clear();
		resolvedPathCache.clear();
		textCache.clear();
		contentRootsCache.clear();
		CnePaths.clearFolderCaches();
		CnePaths.framesCache.clear();
		CneCharacter.cachedFrames.clear();
		CneHoldCover.clearCaches();
		CnePaths.tempFontCache.clear();

		for (k in CnePaths.trackedGraphicKeys.copy()) {
			var g:FlxGraphic = Paths.currentTrackedAssets.get(k);
			if (g == null) {
				Paths.localTrackedAssets.remove(k);
				CnePaths.trackedGraphicKeys.remove(k);
				continue;
			}
			if (clearUnused)
				Paths.localTrackedAssets.remove(k);
			if (g.useCount <= 0) {
				Paths.localTrackedAssets.remove(k);
				Paths.destroyGraphic(g);
				Paths.currentTrackedAssets.remove(k);
				FlxG.bitmap.removeByKey(k);
				CnePaths.trackedGraphicKeys.remove(k);
			} else if (clearUnused) {
				CnePaths.trackedGraphicKeys.remove(k);
			}
		}
		if (clearUnused) {
			for (sk in trackedSounds.copy()) {
				Paths.localTrackedAssets.remove(sk);
			}
			trackedSounds = [];
			Paths.clearUnusedMemory(forceGc);
		}
	}

	public static function evictIconBitmaps(protectedBmps:Array<BitmapData>):Int {
		var removed = 0;
		for (k in CnePaths.trackedGraphicKeys.copy()) {
			if (k.indexOf('icons/') < 0 && k.indexOf('icon-') < 0) continue;
			var g:FlxGraphic = Paths.currentTrackedAssets.get(k);
			if (g == null) {
				CnePaths.trackedGraphicKeys.remove(k);
				continue;
			}
			if (protectedBmps != null && g.bitmap != null && protectedBmps.indexOf(g.bitmap) >= 0) continue;
			if (g.useCount <= 0) {
				Paths.localTrackedAssets.remove(k);
				Paths.destroyGraphic(g);
				Paths.currentTrackedAssets.remove(k);
				FlxG.bitmap.removeByKey(k);
				CnePaths.trackedGraphicKeys.remove(k);
				removed++;
			}
		}
		return removed;
	}
}

@:keep
class CneModsFolderLibrary {
	public var basePath:String;
	public var libName:String;
	public var modName:String;
	public var prefix:String = 'assets/';

	public function new(basePath:String, ?libName:String = '', ?modName:String) {
		this.basePath = basePath != null ? basePath.replace('\\', '/') : '';
		while (this.basePath.length > 1 && this.basePath.endsWith('/'))
			this.basePath = this.basePath.substr(0, this.basePath.length - 1);
		this.libName = libName != null ? libName : '';
		this.prefix = this.libName.length > 0 ? ('assets/' + this.libName + '/') : 'assets/';
		this.modName = (modName != null && modName.length > 0) ? modName : this.libName;
	}

	function resolveDiskPath(id:String):String {
		if (id == null || basePath.length == 0) return null;
		var rel = id.replace('\\', '/');
		if (rel.startsWith(prefix)) rel = rel.substr(prefix.length);
		else if (rel.startsWith('assets/')) rel = rel.substr(7);
		while (rel.startsWith('/')) rel = rel.substr(1);
		return rel.length > 0 ? (basePath + '/' + rel) : basePath;
	}

	public function exists(id:String, ?type:String):Bool {
		#if sys
		var p = resolveDiskPath(id);
		return p != null && FileSystem.exists(p);
		#else
		return false;
		#end
	}

	public function getPath(id:String):String {
		#if sys
		var p = resolveDiskPath(id);
		return (p != null && FileSystem.exists(p)) ? p : null;
		#else
		return null;
		#end
	}

	public function getText(id:String):String {
		#if sys
		var p = getPath(id);
		if (p == null || FileSystem.isDirectory(p)) return null;
		try { return File.getContent(p); } catch (_:Dynamic) { return null; }
		#else
		return null;
		#end
	}

	public function getBytes(id:String):haxe.io.Bytes {
		#if sys
		var p = getPath(id);
		if (p == null || FileSystem.isDirectory(p)) return null;
		try { return File.getBytes(p); } catch (_:Dynamic) { return null; }
		#else
		return null;
		#end
	}

	public function getFolders(folder:String):Array<String> {
		var out:Array<String> = [];
		#if sys
		var p = resolveDiskPath(folder);
		if (p != null && FileSystem.exists(p) && FileSystem.isDirectory(p)) {
			try {
				for (entry in FileSystem.readDirectory(p)) {
					if (FileSystem.isDirectory(p + '/' + entry)) out.push(entry);
				}
			} catch (_:Dynamic) {}
		}
		#end
		return out;
	}

	public function getFiles(folder:String):Array<String> {
		var out:Array<String> = [];
		#if sys
		var p = resolveDiskPath(folder);
		if (p != null && FileSystem.exists(p) && FileSystem.isDirectory(p)) {
			try {
				for (entry in FileSystem.readDirectory(p)) {
					if (!FileSystem.isDirectory(p + '/' + entry)) out.push(entry);
				}
			} catch (_:Dynamic) {}
		}
		#end
		return out;
	}

	public function list(?type:String):Array<String> {
		return getFiles('');
	}

	public function toString():String {
		return '(ModsFolderLibrary: ' + modName + ')';
	}
}

class CneAssetsTreeProxy {
	public var libraries:Array<Dynamic> = [];
	public function new() {}
	public function addLibrary(lib:Dynamic):Void {
		if (lib == null) return;
		var mName:String = null;
		try {
			var v = Reflect.getProperty(lib, 'modName');
			if (v != null) mName = Std.string(v);
		} catch (_:Dynamic) {}
		if (mName != null && mName.length > 0) {
			for (existing in libraries) {
				try {
					if (Std.string(Reflect.getProperty(existing, 'modName')) == mName) return;
				} catch (_:Dynamic) {}
			}
		}
		libraries.push(lib);
	}
	public function existsSpecific(path:String, ?type:String, ?extra:Dynamic):Bool {
		if (path == null || path.length == 0) return false;
		if (CneAssets.exists(path)) return true;
		for (lib in libraries) {
			if (Std.isOfType(lib, CneModsFolderLibrary) && cast(lib, CneModsFolderLibrary).exists(path, type))
				return true;
		}
		return false;
	}
	public function getSpecificPath(path:String, ?source:CneAssetSource):String {
		for (lib in libraries) {
			if (Std.isOfType(lib, CneModsFolderLibrary)) {
				var lp = cast(lib, CneModsFolderLibrary).getPath(path);
				if (lp != null) return lp;
			}
		}
		return CneAssets.getPath(path);
	}
	public function getFiles(folder:String, ?source:CneAssetSource):Array<String> {
		return CnePaths.getFolderContent(folder, false, source);
	}
	public function getFolders(folder:String, ?source:CneAssetSource):Array<String> {
		return CnePaths.getFolderDirectories(folder, false, source);
	}
}

class CnePaths {
	public static var assetsTree:CneAssetsTreeProxy = new CneAssetsTreeProxy();
	static var _cneModFolderOverride:String = null;
	public static var modsPath(get, never):String;
	static function get_modsPath():String {
		var p = Paths.mods('');
		if (p == null) p = 'mods/';
		p = p.replace('\\', '/');
		if (p.length > 0 && !p.endsWith('/')) p += '/';
		return p;
	}
	public static var currentModFolder(get, set):String;
	static function get_currentModFolder():String {
		if (_cneModFolderOverride != null && _cneModFolderOverride.length > 0) return _cneModFolderOverride;
		if (CNECompact.activeMod != null && CNECompact.activeMod.length > 0) return CNECompact.activeMod;
		return Mods.currentModDirectory;
	}
	static function set_currentModFolder(v:String):String {
		_cneModFolderOverride = v;
		return v;
	}
	public static function loadModLib(folderPath:String, ?force:Bool = false, ?modName:String):CneModsFolderLibrary {
		if (folderPath == null || folderPath.length == 0) return null;
		var clean = folderPath.replace('\\', '/');
		var inferred = (modName != null && modName.length > 0) ? modName : haxe.io.Path.withoutDirectory(clean);
		return new CneModsFolderLibrary(clean, inferred, inferred);
	}
	public static var trackedGraphicKeys:Array<String> = [];
	public static var framesCache:Map<String, FlxFramesCollection> = new Map();
	public static var tempFontCache:Map<String, String> = new Map();
	static var folderContentCache:Map<String, Array<String>> = new Map();
	static var folderDirCache:Map<String, Array<String>> = new Map();
	public static var SOUND_EXT(get, never):String;
	static inline function get_SOUND_EXT():String return Paths.SOUND_EXT;

	public static function clearFolderCaches() {
		folderContentCache.clear();
		folderDirCache.clear();
	}

	public static function init() {
		CneAssets.clearMissingCaches();
	}

	public static inline function getPath(id:String, ?type:AssetType):String {
		return CneAssets.getPath(id, type);
	}

	public static inline function file(key:String, ?library:String):String {
		return CneAssets.getPath(key);
	}

	public static function image(key:String, ?library:String, ?checkForAtlas:Bool = false):String {
		if (key == null) return 'images/';
		var clean = CneAssets.normId(key);
		if (clean.startsWith('images/')) clean = clean.substr(7);
		if (clean.endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		return 'images/' + clean + '.png';
	}

	public static function xml(key:String, ?library:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.endsWith('.xml')) clean += '.xml';
		if (!clean.startsWith('data/') && !clean.startsWith('images/') && !clean.startsWith('songs/'))
			clean = 'data/' + clean;
		return clean;
	}

	public static function json(key:String, ?library:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.endsWith('.json')) clean += '.json';
		if (!clean.startsWith('data/') && !clean.startsWith('images/') && !clean.startsWith('songs/'))
			clean = 'data/' + clean;
		return clean;
	}

	public static function ini(key:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.endsWith('.ini')) clean += '.ini';
		return clean;
	}

	public static function txt(key:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.endsWith('.txt')) clean += '.txt';
		if (!clean.startsWith('data/') && !clean.startsWith('images/') && !clean.startsWith('songs/'))
			clean = 'data/' + clean;
		return clean;
	}

	public static function script(key:String):String {
		var clean = CneAssets.normId(key);
		for (ext in ['hx', 'hscript', 'hsc', 'hxs']) {
			if (clean.endsWith('.' + ext)) return clean;
		}
		for (ext in ['hx', 'hscript', 'hsc', 'hxs']) {
			if (CneAssets.exists(clean + '.' + ext)) return clean + '.' + ext;
		}
		return clean + '.hx';
	}

	public static function fragShader(key:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.startsWith('shaders/')) clean = 'shaders/' + clean;
		if (!clean.endsWith('.frag')) clean += '.frag';
		return clean;
	}

	public static function vertShader(key:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.startsWith('shaders/')) clean = 'shaders/' + clean;
		if (!clean.endsWith('.vert')) clean += '.vert';
		return clean;
	}

	public static function sound(key:String):String {
		var clean = CneAssets.normId(key);
		if (clean.endsWith('.' + SOUND_EXT)) return clean.startsWith('sounds/') ? clean : 'sounds/' + clean;
		return (clean.startsWith('sounds/') ? clean : 'sounds/' + clean) + '.' + SOUND_EXT;
	}

	public static function music(key:String):String {
		var clean = CneAssets.normId(key);
		if (clean.endsWith('.' + SOUND_EXT)) return clean.startsWith('music/') ? clean : 'music/' + clean;
		return (clean.startsWith('music/') ? clean : 'music/' + clean) + '.' + SOUND_EXT;
	}

	public static function inst(song:String, ?diff:String, ?variation:String, ?suffix:String):String {
		var suf:String = (suffix != null) ? suffix : '';
		var base = 'songs/' + song + '/song/Inst' + suf;
		if (variation != null && variation.length > 0) {
			var vPath = base + '-' + variation + '.' + SOUND_EXT;
			if (CneAssets.exists(vPath)) return vPath;
		}
		if (diff != null && diff.length > 0) {
			var dPath = base + '-' + diff.toLowerCase() + '.' + SOUND_EXT;
			if (CneAssets.exists(dPath)) return dPath;
		}
		var plain = base + '.' + SOUND_EXT;
		if (CneAssets.exists(plain)) return plain;
		if (suf.length > 0) {
			var noSuf = 'songs/' + song + '/song/Inst.' + SOUND_EXT;
			if (CneAssets.exists(noSuf)) return noSuf;
		}
		return plain;
	}

	public static function voices(song:String, ?diff:String, ?suffix:String, ?variation:String):String {
		var suf:String = (suffix != null) ? suffix : '';
		var base = 'songs/' + song + '/song/Voices' + suf;
		if (variation != null && variation.length > 0) {
			var vPath = base + '-' + variation + '.' + SOUND_EXT;
			if (CneAssets.exists(vPath)) return vPath;
		}
		if (diff != null && diff.length > 0) {
			var dPath = base + '-' + diff.toLowerCase() + '.' + SOUND_EXT;
			if (CneAssets.exists(dPath)) return dPath;
		}
		var plain = base + '.' + SOUND_EXT;
		if (CneAssets.exists(plain)) return plain;
		if (suf.length > 0) {
			var noSuf = 'songs/' + song + '/song/Voices.' + SOUND_EXT;
			if (CneAssets.exists(noSuf)) return noSuf;
		}
		return plain;
	}

	public static function font(key:String):String {
		var clean = CneAssets.normId(key);
		if (!clean.startsWith('fonts/')) clean = 'fonts/' + clean;
		if (tempFontCache.exists(clean)) return tempFontCache.get(clean);
		var resolved:String = null;
		for (ext in ['', '.ttf', '.otf']) {
			var cand = clean + ext;
			if (CneAssets.exists(cand)) {
				var p = CneAssets.getPath(cand, FONT);
				if (p != null) { resolved = p; break; }
			}
		}
		if (resolved == null) resolved = Paths.font(key);
		tempFontCache.set(clean, resolved);
		return resolved;
	}

	public static function video(key:String, ?ext:Dynamic):String {
		var clean = CneAssets.normId(key);
		if (!clean.startsWith('videos/')) clean = 'videos/' + clean;
		var exts:Array<String> = [];
		if (ext != null) {
			if (Std.isOfType(ext, Array)) {
				for (e in (cast ext : Array<Dynamic>)) {
					var es = Std.string(e);
					if (es.length > 0 && !es.startsWith('.')) es = '.' + es;
					if (!exts.contains(es)) exts.push(es);
				}
			} else {
				var es = Std.string(ext);
				if (es.length > 0 && !es.startsWith('.')) es = '.' + es;
				exts.push(es);
			}
		}
		for (e in ['', '.mp4', '.webm', '.mov', '.avi']) {
			if (!exts.contains(e)) exts.push(e);
		}
		for (e in exts) {
			var cand = (e.length > 0 && clean.endsWith(e)) ? clean : (clean + e);
			if (CneAssets.exists(cand)) return CneAssets.getPath(cand);
		}
		var fallbackExt = (exts.length > 0 && exts[0].length > 0) ? exts[0] : '.mp4';
		return CneAssets.getPath(clean.endsWith(fallbackExt) ? clean : clean + fallbackExt);
	}

	public static function chart(song:String, ?diff:String = 'normal', ?variation:String):String {
		var sub = (variation != null && variation.length > 0) ? (variation + '/') : '';
		return 'songs/' + song + '/charts/' + sub + diff.toLowerCase() + '.json';
	}

	public static function getGraphic(id:String, ?useCache:Bool = true):FlxGraphic {
		if (id == null || id.length == 0) return null;
		var assetId:String = CneAssets.normId(id);
		if (!assetId.endsWith('.png') && !assetId.endsWith('.jpg') && !assetId.endsWith('.jpeg') && !assetId.startsWith('images/'))
			assetId = image(assetId);
		var cacheKey:String = CneAssets.makeBitmapCacheKey(assetId);

		if (useCache) {
			var existing:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
			if (Paths.isGraphicValid(existing)) {
				if (!Paths.localTrackedAssets.contains(cacheKey))
					Paths.localTrackedAssets.push(cacheKey);
				if (!trackedGraphicKeys.contains(cacheKey))
					trackedGraphicKeys.push(cacheKey);
				return existing;
			}
			// stale / destroyed graphic: clean both registries before reloading
			if (existing != null) {
				Paths.currentTrackedAssets.remove(cacheKey);
				FlxG.bitmap.removeByKey(cacheKey);
			}
		}

		var diskOrAsset:String = CneAssets.getPath(assetId, IMAGE);
		var bmp:BitmapData = null;
		#if sys
		var modHasPng:Bool = CneAssets.existsInMods(assetId, IMAGE);
		if (!modHasPng && assetId.toLowerCase().endsWith('.png')) {
			var astcId:String = assetId.substr(0, assetId.length - 4) + '.astc';
			if (CneAssets.existsInMods(astcId, IMAGE)) {
				var astcModPath:String = CneAssets.getPath(astcId, IMAGE);
				if (astcModPath != null && FileSystem.exists(astcModPath))
					bmp = backend.AstcDecoder.decodeFileToBitmapData(astcModPath);
			}
		}
		if (bmp == null && diskOrAsset != null && FileSystem.exists(diskOrAsset) && !FileSystem.isDirectory(diskOrAsset)) {
			try { bmp = BitmapData.fromFile(diskOrAsset); } catch (_:Dynamic) { bmp = null; }
		}
		if (bmp == null && diskOrAsset != null && diskOrAsset.toLowerCase().endsWith('.png')) {
			var astcSibling:String = diskOrAsset.substr(0, diskOrAsset.length - 4) + '.astc';
			if (FileSystem.exists(astcSibling) && !FileSystem.isDirectory(astcSibling))
				bmp = backend.AstcDecoder.decodeFileToBitmapData(astcSibling);
		}
		#end
		if (bmp == null && (OpenFlAssets.exists(diskOrAsset, IMAGE) || OpenFlAssets.exists(diskOrAsset))) {
			try { bmp = OpenFlAssets.getBitmapData(diskOrAsset, false); } catch (_:Dynamic) { bmp = null; }
		}
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0)
			return null;

		var lowId = assetId.toLowerCase();
		var allowGPU = (bmp.width * bmp.height >= 2097152)
			&& !lowId.contains('icons/') && !lowId.contains('note') && !lowId.contains('alphabet') && !lowId.contains('health');
		var g:FlxGraphic = Paths.cacheBitmap(assetId, null, bmp, allowGPU, cacheKey);
		if (g != null && !trackedGraphicKeys.contains(cacheKey))
			trackedGraphicKeys.push(cacheKey);
		return g;
	}

	public static function getFrames(key:String, ?library:String):FlxFramesCollection {
		if (key == null || key.length == 0) return null;
		var imgId:String = CneAssets.normId(key);
		if (!imgId.startsWith('images/') && !imgId.startsWith('songs/') && !imgId.startsWith('data/'))
			imgId = image(imgId);
		if (imgId.endsWith('.xml') || imgId.endsWith('.txt') || imgId.endsWith('.json'))
			imgId = imgId.substr(0, imgId.lastIndexOf('.')) + '.png';
		if (!imgId.endsWith('.png')) imgId += '.png';

		var cacheKey:String = CneAssets.makeBitmapCacheKey(imgId);
		if (framesCache.exists(cacheKey)) {
			var cached:FlxFramesCollection = framesCache.get(cacheKey);
			if (cached != null && Paths.isGraphicValid(cached.parent))
				return cached;
			framesCache.remove(cacheKey);
		}

		var gfx:FlxGraphic = getGraphic(imgId, true);
		var noExt = imgId.substr(0, imgId.length - 4);
		if (!Paths.isGraphicValid(gfx)) {
			// CNE multi-sparrow folder support (e.g. images/characters/foo/1.png + 1.xml, 2.png + 2.xml)
			var folderEntries = getFolderContent(noExt, false);
			if (folderEntries != null && folderEntries.length > 0) {
				var stems:Array<String> = [];
				var seenStems:Map<String, Bool> = new Map();
				for (fe in folderEntries) {
					var fl = fe.toLowerCase();
					if (fl.endsWith('.xml') || fl.endsWith('.txt') || fl.endsWith('.json')) {
						if (fl == 'animation.json' || fl.startsWith('spritemap')) continue;
						var stem = fe.substr(0, fe.lastIndexOf('.'));
						var sl = stem.toLowerCase();
						if (!seenStems.exists(sl)) {
							seenStems.set(sl, true);
							stems.push(stem);
						}
					}
				}
				if (stems.length > 0) {
					stems.sort(function(a, b):Int {
						var ia = Std.parseInt(a);
						var ib = Std.parseInt(b);
						if (ia != null && ib != null && ia != ib) return ia - ib;
						return a < b ? -1 : (a > b ? 1 : 0);
					});
					var parts:Array<FlxAtlasFrames> = [];
					for (stem in stems) {
						var subCol = getFrames(noExt + '/' + stem, library);
						if (subCol != null && Std.isOfType(subCol, FlxAtlasFrames))
							parts.push(cast subCol);
					}
					if (parts.length == 1) {
						framesCache.set(cacheKey, parts[0]);
						return parts[0];
					} else if (parts.length > 1) {
						var dummyGfx = FlxGraphic.fromRectangle(1, 1, 0, false, cacheKey + '__multi');
						if (dummyGfx != null) dummyGfx.destroyOnNoUse = false;
						var merged = new FlxAtlasFrames(dummyGfx);
						for (p in parts) merged.addAtlas(p);
						framesCache.set(cacheKey, merged);
						return merged;
					}
				}
			}
			return null;
		}

		var cols:FlxFramesCollection = null;

		if (CneAssets.exists(noExt + '.xml')) {
			var xmlRaw:String = CneAssets.getText(noExt + '.xml');
			if (xmlRaw != null && xmlRaw.length > 0) {
				try { cols = FlxAtlasFrames.fromSparrow(gfx, xmlRaw); } catch (_:Dynamic) { cols = null; }
			}
		} else if (CneAssets.exists(noExt + '.txt')) {
			var txtRaw:String = CneAssets.getText(noExt + '.txt');
			if (txtRaw != null && txtRaw.length > 0) {
				try { cols = FlxAtlasFrames.fromSpriteSheetPacker(gfx, txtRaw); } catch (_:Dynamic) { cols = null; }
			}
		} else if (CneAssets.exists(noExt + '.json')) {
			var jRaw:String = CneAssets.getText(noExt + '.json');
			if (jRaw != null && jRaw.length > 0) {
				try { cols = FlxAtlasFrames.fromTexturePackerJson(gfx, jRaw); } catch (_:Dynamic) { cols = null; }
			}
		}

		if (cols != null)
			framesCache.set(cacheKey, cols);
		return cols;
	}

	public static inline function getSparrowAtlas(key:String, ?library:String):FlxFramesCollection {
		return getFrames(key, library);
	}

	public static inline function getPackerAtlas(key:String, ?library:String):FlxFramesCollection {
		return getFrames(key, library);
	}

	public static inline function framesExists(key:String):Bool {
		var imgId:String = image(key);
		var noExt = imgId.substr(0, imgId.length - 4);
		return CneAssets.exists(noExt + '.xml') || CneAssets.exists(noExt + '.txt') || CneAssets.exists(noExt + '.json');
	}

	public static function getFolderDirectories(folder:String, ?addPath:Bool = false, ?source:CneAssetSource):Array<String> {
		var clean:String = CneAssets.normId(folder);
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		var cacheKey:String = CneAssets.resolveModScope() + '::' + clean + '::' + (addPath ? '1' : '0') + '::' + (source != null ? Std.string(source) : 'BOTH');
		if (folderDirCache.exists(cacheKey)) return folderDirCache.get(cacheKey).copy();
		var out:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		var allowMods:Bool = (source == null || source == BOTH || source == MODS);
		var allowBase:Bool = (source == null || source == BOTH || source == SOURCE);

		#if sys
		inline function scanDirs(root:String) {
			if (root == null) return;
			var target:String = (clean.length > 0) ? (root + '/' + clean) : root;
			if (!FileSystem.exists(target) || !FileSystem.isDirectory(target)) return;
			try {
				for (entry in Mods.readSortedDirectory(target)) {
					if (entry == null || entry.startsWith('.')) continue;
					if (!FileSystem.isDirectory(target + '/' + entry)) continue;
					var val:String = (addPath && clean.length > 0) ? (clean + '/' + entry) : entry;
					var k:String = val.toLowerCase();
					if (!seen.exists(k)) {
						seen.set(k, true);
						out.push(val);
					}
				}
			} catch (_:Dynamic) {}
		}
		if (allowMods) {
			for (mRoot in CneAssets.resolveContentRoots())
				scanDirs(mRoot);
		}
		if (allowBase) {
			scanDirs('assets/shared');
			scanDirs('assets');
		}
		#end
		folderDirCache.set(cacheKey, out);
		return out.copy();
	}

	public static function getFolderContent(folder:String, ?addPath:Bool = false, ?source:CneAssetSource, ?noExtension:Bool = false):Array<String> {
		var clean:String = CneAssets.normId(folder);
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		var cacheKey:String = CneAssets.resolveModScope() + '::' + clean + '::' + (addPath ? '1' : '0') + '::' + (source != null ? Std.string(source) : 'BOTH') + '::' + (noExtension ? '1' : '0');
		if (folderContentCache.exists(cacheKey)) return folderContentCache.get(cacheKey).copy();
		var out:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		var allowMods:Bool = (source == null || source == BOTH || source == MODS);
		var allowBase:Bool = (source == null || source == BOTH || source == SOURCE);

		#if sys
		inline function scanDir(root:String) {
			if (root == null) return;
			var target:String = (clean.length > 0) ? (root + '/' + clean) : root;
			if (!FileSystem.exists(target) || !FileSystem.isDirectory(target)) return;
			try {
				for (entry in Mods.readSortedDirectory(target)) {
					if (entry == null || entry.startsWith('.')) continue;
					var itemName:String = noExtension ? haxe.io.Path.withoutExtension(entry) : entry;
					var val:String = (addPath && clean.length > 0) ? (clean + '/' + itemName) : itemName;
					var k:String = val.toLowerCase();
					if (!seen.exists(k)) {
						seen.set(k, true);
						out.push(val);
					}
				}
			} catch (_:Dynamic) {}
		}
		if (allowMods) {
			for (mRoot in CneAssets.resolveContentRoots())
				scanDir(mRoot);
		}
		if (allowBase) {
			scanDir('assets/shared');
			scanDir('assets');
		}
		#end
		folderContentCache.set(cacheKey, out);
		return out.copy();
	}
}

// SHADERS (ShaderCompat + GLSL #include + safe finite uniforms + vertexID)

@:access(openfl.display.Shader)
@:access(openfl.display.ShaderData)
@:access(openfl.display.ShaderInput)
@:access(openfl.display.ShaderParameter)
@:access(openfl.filters.BitmapFilter)
@:access(openfl.display.DisplayObject)
@:access(openfl.display.Shader)
@:access(openfl.display.ShaderInput)
@:access(openfl.display.ShaderParameter)
@:access(flixel.addons.display.FlxRuntimeShader)
class CneShader extends FlxRuntimeShader {
	public static inline var BUILTIN_COLORSWAP_FRAG:String = '#pragma header
uniform vec3 uTime;
uniform bool awesomeOutline;
const float offset = 1.0 / 128.0;
vec3 normalizeColor(vec3 color) {
	return vec3(color[0] / 255.0, color[1] / 255.0, color[2] / 255.0);
}
vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
void main() {
	vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);
	vec4 swagColor = vec4(rgb2hsv(vec3(color[0], color[1], color[2])), color[3]);
	swagColor[0] = swagColor[0] + uTime[0];
	swagColor[1] = swagColor[1] + uTime[1];
	swagColor[2] = swagColor[2] * (1.0 + uTime[2]);
	if (swagColor[1] < 0.0) swagColor[1] = 0.0;
	else if (swagColor[1] > 1.0) swagColor[1] = 1.0;
	color = vec4(hsv2rgb(vec3(swagColor[0], swagColor[1], swagColor[2])), swagColor[3]);
	gl_FragColor = color;
}';

	static var sourceCache:Map<String, String> = new Map();
	static var rawCache:Map<String, String> = new Map();

	public var shaderData(get, never):ShaderData;
	@:keep function get_shaderData():ShaderData return this.data;

	public var filterStateVersion:Int = 0;
	var _uniformSlots:Map<String, Dynamic> = new Map();
	var _uniformKinds:Map<String, Int> = new Map(); // 0=float, 1=int, 2=bool, 3=input
	var __cachedDefaults:Map<String, Dynamic> = new Map();
	var __cachedIdentity:Null<Bool> = null;
	public var __hasVertexId:Bool = false;
	public var onGLUpdate:FlxSignal = new FlxSignal();
	public var customVertexAttributes(default, null):Array<String> = [];
	public var customAttrSlots(default, null):Array<{name:String, kind:Int, compLen:Int, fp:ShaderParameter<Float>, ip:ShaderParameter<Int>, bp:ShaderParameter<Bool>}> = [];
	public var hasCustomVertexAttributes(get, never):Bool;
	@:keep function get_hasCustomVertexAttributes():Bool return customVertexAttributes != null && customVertexAttributes.length > 0;
	var _rawFragSrc:String = null;
	var _rawVertSrc:String = null;
	public var __scriptObj:CneScriptedObject = null;
	@:keep public var fragmentPrefix(default, set):String = '';
	@:keep public var vertexPrefix(default, set):String = '';

	public static function clearCache() {
		sourceCache.clear();
		rawCache.clear();
	}

	public function new(?frag:String, ?vert:String, ?glslVersion:String = "120") {
		this._rawFragSrc = frag;
		this._rawVertSrc = vert;
		var resolvedFrag:String = preprocessShader(frag, true, '');
		var resolvedVert:String = preprocessShader(vert, false, '');
		var defaultsFrag = (resolvedFrag != null) ? ShaderCompat.extractUniformDefaults(resolvedFrag) : [];
		var defaultsVert = (resolvedVert != null) ? ShaderCompat.extractUniformDefaults(resolvedVert) : [];
		var finalFrag:String = (resolvedFrag != null) ? ShaderCompat.transpileFragment(resolvedFrag) : null;
		var finalVert:String = (resolvedVert != null) ? ShaderCompat.transpileVertex(resolvedVert) : null;
		#if mobile
		if (finalFrag != null) finalFrag = ShaderCompat.sanitizeMobileGlsl(finalFrag);
		if (finalVert != null) finalVert = ShaderCompat.sanitizeMobileVertexGlsl(finalVert);
		#end

		try {
			super(finalFrag, finalVert);
		} catch (e:Dynamic) {
			trace('[CneShader] Fallback super() due to shader error: ' + e);
			super(null, null);
		}

		for (d in defaultsFrag) {
			applyUniformDefault(d);
		}
		for (d in defaultsVert) {
			applyUniformDefault(d);
		}
		if (resolvedVert != null && resolvedVert.indexOf('vertexID') >= 0)
			__hasVertexId = true;
		ensureFlixelQuadFields();
		rebuildCustomAttrSlots();
		refreshUniformSlots();
	}

	@:keep function set_fragmentPrefix(v:String):String {
		var next = (v != null) ? v : '';
		if (next == fragmentPrefix) return fragmentPrefix;
		fragmentPrefix = next;
		rebuildShaderSources();
		return fragmentPrefix;
	}

	@:keep function set_vertexPrefix(v:String):String {
		var next = (v != null) ? v : '';
		if (next == vertexPrefix) return vertexPrefix;
		vertexPrefix = next;
		rebuildShaderSources();
		return vertexPrefix;
	}

	function rebuildShaderSources() {
		var resolvedFrag:String = preprocessShader(_rawFragSrc, true, fragmentPrefix);
		var resolvedVert:String = preprocessShader(_rawVertSrc, false, vertexPrefix);
		var defaultsFrag = (resolvedFrag != null) ? ShaderCompat.extractUniformDefaults(resolvedFrag) : [];
		var defaultsVert = (resolvedVert != null) ? ShaderCompat.extractUniformDefaults(resolvedVert) : [];
		var finalFrag:String = (resolvedFrag != null) ? ShaderCompat.transpileFragment(resolvedFrag) : null;
		var finalVert:String = (resolvedVert != null) ? ShaderCompat.transpileVertex(resolvedVert) : null;
		#if mobile
		if (finalFrag != null) finalFrag = ShaderCompat.sanitizeMobileGlsl(finalFrag);
		if (finalVert != null) finalVert = ShaderCompat.sanitizeMobileVertexGlsl(finalVert);
		#end
		if (finalFrag != null) this.glFragmentSource = finalFrag;
		if (finalVert != null) this.glVertexSource = finalVert;
		if (resolvedVert != null && resolvedVert.indexOf('vertexID') >= 0) __hasVertexId = true;
		try {
			@:privateAccess this.__init();
		} catch (_:Dynamic) {}
		for (d in defaultsFrag) if (!__cachedDefaults.exists(d.name)) applyUniformDefault(d);
		for (d in defaultsVert) if (!__cachedDefaults.exists(d.name)) applyUniformDefault(d);
		for (k => v in __cachedDefaults) hset(k, v);
		__cachedIdentity = null;
		ensureFlixelQuadFields();
		rebuildCustomAttrSlots();
		refreshUniformSlots();
		filterStateVersion++;
	}

	function rebuildCustomAttrSlots() {
		if (customVertexAttributes == null) customVertexAttributes = [];
		customAttrSlots = [];
		if (customVertexAttributes.length == 0 || this.data == null) return;
		for (attrName in customVertexAttributes) {
			var param:Dynamic = Reflect.field(this.data, attrName);
			if (param == null) continue;
			var compLen:Int = Reflect.field(param, '__length');
			if (compLen <= 0) compLen = 1;
			if (Reflect.field(param, '__isFloat') == true)
				customAttrSlots.push({name: attrName, kind: 1, compLen: compLen, fp: cast param, ip: null, bp: null});
			else if (Reflect.field(param, '__isInt') == true)
				customAttrSlots.push({name: attrName, kind: 2, compLen: compLen, fp: null, ip: cast param, bp: null});
			else if (Reflect.field(param, '__isBool') == true)
				customAttrSlots.push({name: attrName, kind: 3, compLen: compLen, fp: null, ip: null, bp: cast param});
		}
	}

	function ensureFlixelQuadFields() {
		if (__data == null) return;
		if (this.bitmap == null) {
			var inp = new ShaderInput<BitmapData>();
			inp.name = 'bitmap';
			inp.__isUniform = true;
			this.bitmap = inp;
			__bitmap = inp;
		}
		if (this.alpha == null) {
			var p = new ShaderParameter<Float>();
			p.name = 'alpha';
			p.type = ShaderParameterType.FLOAT;
			p.__isFloat = true;
			p.__isUniform = false;
			p.__length = 1;
			p.__arrayLength = 1;
			p.value = [1.0];
			this.alpha = p;
		} else if (this.alpha.value != null && this.alpha.value.length > 1) {
			this.alpha.value = [1.0];
		}
		if (this.colorMultiplier == null) {
			var p = new ShaderParameter<Float>();
			p.name = 'colorMultiplier';
			p.type = ShaderParameterType.FLOAT4;
			p.__isFloat = true;
			p.__isUniform = false;
			p.__length = 4;
			p.__arrayLength = 1;
			p.value = [1.0, 1.0, 1.0, 1.0];
			this.colorMultiplier = p;
		}
		if (this.colorOffset == null) {
			var p = new ShaderParameter<Float>();
			p.name = 'colorOffset';
			p.type = ShaderParameterType.FLOAT4;
			p.__isFloat = true;
			p.__isUniform = false;
			p.__length = 4;
			p.__arrayLength = 1;
			p.value = [0.0, 0.0, 0.0, 0.0];
			this.colorOffset = p;
		}
		if (this.hasTransform == null) {
			var p = new ShaderParameter<Bool>();
			p.name = 'hasTransform';
			p.type = ShaderParameterType.BOOL;
			p.__isBool = true;
			p.__isUniform = true;
			p.__length = 1;
			p.__arrayLength = 1;
			p.value = [false];
			this.hasTransform = p;
		}
		if (this.hasColorTransform == null) {
			var p = new ShaderParameter<Bool>();
			p.name = 'hasColorTransform';
			p.type = ShaderParameterType.BOOL;
			p.__isBool = true;
			p.__isUniform = true;
			p.__length = 1;
			p.__arrayLength = 1;
			p.value = [false];
			this.hasColorTransform = p;
		}
	}

	static inline function isShaderParamObj(v:Dynamic):Bool {
		if (v == null) return false;
		if (Reflect.field(v, '__isFloat') == true || Reflect.field(v, '__isInt') == true || Reflect.field(v, '__isBool') == true)
			return true;
		var cls = Type.getClass(v);
		return cls != null && Type.getClassName(cls).startsWith('openfl.display.ShaderParameter');
	}

	static inline function isShaderInputObj(v:Dynamic):Bool {
		if (v == null) return false;
		var cls = Type.getClass(v);
		if (cls != null && Type.getClassName(cls).startsWith('openfl.display.ShaderInput'))
			return true;
		return !isShaderParamObj(v) && Reflect.field(v, 'mipFilter') != null && Reflect.field(v, 'wrap') != null;
	}

	@:noCompletion override private function __processGLData(source:String, storageType:String) {
		super.__processGLData(source, storageType);
		if (customVertexAttributes == null) customVertexAttributes = [];
		if (storageType == 'attribute' && source != null) {
			var norm = ShaderCompat.normalizeGLDataSource(source);
			var re = ~/\battribute\s+[A-Za-z0-9_]+\s+([A-Za-z0-9_]+)/g;
			var pos = 0;
			while (re.matchSub(norm, pos)) {
				var name = re.matched(1);
				if (!name.startsWith('openfl_') && name != 'alpha' && name != 'colorMultiplier' && name != 'colorOffset') {
					if (!customVertexAttributes.contains(name))
						customVertexAttributes.push(name);
				}
				var mp = re.matchedPos();
				pos = mp.pos + mp.len;
			}
		}
	}

	@:noCompletion override private function __initGL() {
		var needsDataRebuild:Bool = (__glSourceDirty || __paramBool == null) && __data != null;
		var savedValues:Map<String, Array<Dynamic>> = null;
		var savedInputs:Map<String, BitmapData> = null;
		var savedRaw:Map<String, Dynamic> = null;

		if (needsDataRebuild) {
			savedValues = new Map();
			savedInputs = new Map();
			savedRaw = new Map();
			for (field in Reflect.fields(__data)) {
				var existing:Dynamic = Reflect.field(__data, field);
				if (existing == null) continue;
				if (isShaderInputObj(existing)) {
					var inp:ShaderInput<BitmapData> = cast existing;
					if (inp.input != null) savedInputs.set(field, inp.input);
				} else if (isShaderParamObj(existing)) {
					var v:Array<Dynamic> = Reflect.field(existing, 'value');
					if (v != null) savedValues.set(field, v.copy());
				} else {
					savedRaw.set(field, existing);
				}
			}
			__data = cast new openfl.display.ShaderData(null);
		}

		super.__initGL();

		@:privateAccess
		if (program != null && program.__glProgram == null && __context != null) {
			shaders.ErrorHandledShader.evictNullProgramCache(__context, program);
			program = null;
			glProgram = null;
			__glSourceDirty = true;
			super.__initGL();
		}

		if (needsDataRebuild && __data != null) {
			_uniformSlots.clear();
			_uniformKinds.clear();
			for (k => v in savedValues) {
				if (Reflect.hasField(__data, k)) {
					var target:Dynamic = Reflect.field(__data, k);
					if (target != null && isShaderParamObj(target))
						try { Reflect.setField(target, 'value', v); } catch (_:Dynamic) {}
				}
			}
			for (k => bmp in savedInputs) {
				if (Reflect.hasField(__data, k)) {
					var target:Dynamic = Reflect.field(__data, k);
					if (target != null && isShaderInputObj(target))
						cast(target, ShaderInput<BitmapData>).input = bmp;
				}
			}
			for (k => rawVal in savedRaw) {
				if (!Reflect.hasField(__data, k))
					Reflect.setField(__data, k, rawVal);
			}
			ensureFlixelQuadFields();
		}
		rebuildCustomAttrSlots();
	}

	@:noCompletion override private function __createGLProgram(vertexSource:String, fragmentSource:String):lime.graphics.opengl.GLProgram {
		var safeVert:String = #if mobile ShaderCompat.sanitizeMobileVertexGlsl(vertexSource) #else vertexSource #end;
		var safeFrag:String = #if mobile ShaderCompat.sanitizeMobileGlsl(fragmentSource) #else fragmentSource #end;
		var glCtx:Dynamic = @:privateAccess ((__context != null) ? __context.gl : null);
		try {
			var cached = shaders.ErrorHandledShader.getCachedGLProgram(glCtx, safeVert, safeFrag);
			if (cached != null) return cached;
			var res = super.__createGLProgram(safeVert, safeFrag);
			if (res != null && shaders.ErrorHandledShader.isProgramLinked(glCtx, res)) {
				shaders.ErrorHandledShader.putCachedGLProgram(glCtx, safeVert, safeFrag, res);
				return res;
			}
			shaders.ErrorHandledShader.disposeUnlinkedProgram(glCtx, res);
			throw 'CneShader GLProgram failed LINK_STATUS';
		} catch (_optErr:Dynamic) {
			// automatic GLSL ES 1.00 compatibility fallback retry (mirrors ErrorHandledRuntimeShader)
			if (_rawFragSrc != null || _rawVertSrc != null) {
				@:privateAccess var prevVert:String = __glVertexSource;
				@:privateAccess var prevFrag:String = __glFragmentSource;
				@:privateAccess var prevDirty:Bool = __glSourceDirty;
				try {
					var retryVert:String = safeVert;
					if (_rawVertSrc != null) {
						var vPrefix = '';
						var vHdrEnd:Int = (vertexSource != null) ? vertexSource.indexOf('#endif\n\n') : -1;
						if (vHdrEnd >= 0 && vHdrEnd < 180) vPrefix = vertexSource.substr(0, vHdrEnd + 8);
						var resolvedV:String = preprocessShader(_rawVertSrc, false, vertexPrefix);
						var unoptV:String = ShaderCompat.transpileVertex(resolvedV);
						var expandedV:String = super.set_glVertexSource(unoptV);
						retryVert = vPrefix + expandedV;
						#if mobile
						retryVert = ShaderCompat.sanitizeMobileVertexGlsl(retryVert);
						#end
					}
					var retryFrag:String = safeFrag;
					if (_rawFragSrc != null) {
						var fPrefix = '';
						var fHdrEnd:Int = (fragmentSource != null) ? fragmentSource.indexOf('#endif\n\n') : -1;
						if (fHdrEnd >= 0 && fHdrEnd < 180) fPrefix = fragmentSource.substr(0, fHdrEnd + 8);
						var resolvedF:String = preprocessShader(_rawFragSrc, true, fragmentPrefix);
						var unoptF:String = ShaderCompat.transpileFragmentFallback(resolvedF);
						var expandedF:String = super.set_glFragmentSource(unoptF);
						retryFrag = fPrefix + expandedF;
						#if mobile
						retryFrag = ShaderCompat.sanitizeMobileGlsl(retryFrag);
						#end
					}
					@:privateAccess {
						__glVertexSource = prevVert;
						__glFragmentSource = prevFrag;
						__glSourceDirty = prevDirty;
					}
					var retryRes = super.__createGLProgram(retryVert, retryFrag);
					if (retryRes != null && shaders.ErrorHandledShader.isProgramLinked(glCtx, retryRes)) {
						shaders.ErrorHandledShader.putCachedGLProgram(glCtx, safeVert, safeFrag, retryRes);
						return retryRes;
					}
					shaders.ErrorHandledShader.disposeUnlinkedProgram(glCtx, retryRes);
				} catch (_retryErr:Dynamic) {
					@:privateAccess {
						__glVertexSource = prevVert;
						__glFragmentSource = prevFrag;
						__glSourceDirty = prevDirty;
					}
				}
			}
			// safe passthrough fallback so a failed camera shader never blanks out camHUD/camGame
			backend.DebugTrace.code('CNE:SHADER_FALLBACK', 'passthrough active');
			try {
				return super.__createGLProgram(shaders.ErrorHandledShader.PASS_VERT_GLSL, shaders.ErrorHandledShader.PASS_FRAG_GLSL);
			} catch (_passErr:Dynamic) {
				return null;
			}
		}
	}

	@:noCompletion override private function __updateGL() {
		onGLUpdate.dispatch();
		if (this.alpha != null) {
			this.alpha.__useArray = false;
			if (this.alpha.value == null || this.alpha.value.length != 1) this.alpha.value = [1.0];
		}
		if (this.colorMultiplier != null) {
			this.colorMultiplier.__useArray = false;
			if (this.colorMultiplier.value == null || this.colorMultiplier.value.length != 4) this.colorMultiplier.value = [1.0, 1.0, 1.0, 1.0];
		}
		if (this.colorOffset != null) {
			this.colorOffset.__useArray = false;
			if (this.colorOffset.value == null || this.colorOffset.value.length != 4) this.colorOffset.value = [0.0, 0.0, 0.0, 0.0];
		}
		if (this.hasTransform != null && (this.hasTransform.value == null || this.hasTransform.value.length < 1))
			this.hasTransform.value = [false];
		if (this.hasColorTransform != null && (this.hasColorTransform.value == null || this.hasColorTransform.value.length < 1))
			this.hasColorTransform.value = [false];
		if (hasCustomVertexAttributes && __data != null) {
			for (attrName in customVertexAttributes) {
				var p:Dynamic = Reflect.field(__data, attrName);
				if (p != null) {
					p.__useArray = false;
					var need:Int = (p.__length != null && p.__length > 0) ? p.__length : 1;
					// matches v5.1.11 CodenameCustomShader.__updateGL so non-ShaderBuffer filter passes never read stale lengths
					if (p.value == null || p.value.length != need) {
						if (p.__isFloat == true) p.value = [for (_ in 0...need) 0.0];
						else if (p.__isInt == true) p.value = [for (_ in 0...need) 0];
						else if (p.__isBool == true) p.value = [for (_ in 0...need) false];
					}
				}
			}
		}
		super.__updateGL();
	}

	function refreshUniformSlots() {
		_uniformSlots.clear();
		_uniformKinds.clear();
		if (this.data == null) return;
		for (f in Reflect.fields(this.data)) {
			var slot:Dynamic = Reflect.field(this.data, f);
			if (slot != null) _uniformSlots.set(f, slot);
		}
	}

	function resolveUniformSlot(name:String):Dynamic {
		if (name == null || this.data == null) return null;
		var slot:Dynamic = _uniformSlots.get(name);
		if (slot != null) return slot;
		slot = Reflect.field(this.data, name);
		if (slot != null) _uniformSlots.set(name, slot);
		return slot;
	}

	function applyUniformDefault(d:shaders.ShaderCompat.UniformDefault) {
		if (d == null) return;
		if (d.floatValues != null && d.floatValues.length > 0) {
			var v:Dynamic = (d.floatValues.length == 1) ? d.floatValues[0] : d.floatValues;
			__cachedDefaults.set(d.name, v);
			hset(d.name, v);
		} else if (d.intValues != null && d.intValues.length > 0) {
			var v:Dynamic = (d.intValues.length == 1) ? d.intValues[0] : d.intValues;
			__cachedDefaults.set(d.name, v);
			hset(d.name, v);
		} else if (d.boolValues != null && d.boolValues.length > 0) {
			var v:Dynamic = (d.boolValues.length == 1) ? d.boolValues[0] : d.boolValues;
			__cachedDefaults.set(d.name, v);
			hset(d.name, v);
		}
	}

	static function preprocessShader(src:String, isFrag:Bool, ?prefix:String = ''):String {
		if (src == null || src.trim().length == 0) return null;
		var pfx:String = (prefix != null) ? prefix.trim() : '';
		var cacheKey = (isFrag ? 'F:' : 'V:') + CneAssets.resolveModScope() + ':' + pfx + ':' + src;
		if (sourceCache.exists(cacheKey)) return sourceCache.get(cacheKey);

		var raw:String = src;
		if (raw.indexOf('\n') < 0 && raw.indexOf('gl_FragColor') < 0 && raw.indexOf('gl_Position') < 0 && raw.indexOf('void main') < 0) {
			var p = isFrag ? CnePaths.fragShader(raw) : CnePaths.vertShader(raw);
			var loaded = CneAssets.getText(p);
			if (loaded == null && CneAssets.exists(raw)) loaded = CneAssets.getText(raw);
			if (loaded != null) raw = loaded;
		}
		var expanded = expandIncludes(raw, 0);
		expanded = ~/^[ \t]*#\s*pragma\s+modifier(?:Uniforms|Functions)[^\n]*$/gm.replace(expanded, '');
		expanded = ~/^[ \t]*#\s*version\b[^\n]*$/gm.replace(expanded, '');
		if (expanded.indexOf('#pragma header') < 0) {
			expanded = '#pragma header\n' + (pfx.length > 0 ? (pfx + '\n') : '') + expanded;
		} else if (pfx.length > 0) {
			var idx = expanded.indexOf('#pragma header');
			var lineEnd = expanded.indexOf('\n', idx);
			if (lineEnd < 0) {
				expanded = expanded + '\n' + pfx + '\n';
			} else {
				expanded = expanded.substr(0, lineEnd + 1) + pfx + '\n' + expanded.substr(lineEnd + 1);
			}
		}
		if (isFrag) {
			var usesCamHelpers = (expanded.indexOf('getCamPos') >= 0 || expanded.indexOf('textureCam') >= 0 || expanded.indexOf('camToOg') >= 0);
			if (usesCamHelpers && !~/\bvec2\s+getCamPos\s*\(/.match(expanded)) {
				var camHelpers = '\nvec2 camToOg(vec2 pos) { return pos; }\nvec2 getCamPos(vec2 pos) { return pos; }\nvec4 textureCam(sampler2D b, vec2 pos) { return flixel_texture2D(b, camToOg(pos)); }\n';
				var phRe = ~/^([ \t]*#\s*pragma\s+header[^\n]*)/m;
				if (phRe.match(expanded)) {
					var mp = phRe.matchedPos();
					expanded = expanded.substr(0, mp.pos + mp.len) + camHelpers + expanded.substr(mp.pos + mp.len);
				} else {
					expanded = camHelpers + expanded;
				}
			}
		} else {
			expanded = ensureVertexFlixelCompat(expanded);
		}
		sourceCache.set(cacheKey, expanded);
		return expanded;
	}

	static function ensureVertexFlixelCompat(src:String):String {
		if (src == null || !~/#\s*pragma\s+header\b/.match(src)) return src;
		if (~/\battribute\s+(?:(?:lowp|mediump|highp)\s+)?float\s+alpha\b/.match(src)) return src;
		var out = src;
		var decls = '\nattribute float alpha;\nattribute vec4 colorMultiplier;\nattribute vec4 colorOffset;\nuniform bool hasColorTransform;\n';
		var phRe = ~/^([ \t]*#\s*pragma\s+header[^\n]*)/m;
		if (phRe.match(out)) {
			var mp = phRe.matchedPos();
			out = out.substr(0, mp.pos + mp.len) + decls + out.substr(mp.pos + mp.len);
		}
		var pbRe = ~/^([ \t]*#\s*pragma\s+body[^\n]*)/m;
		if (pbRe.match(out) && out.indexOf('openfl_Alpha * alpha') < 0) {
			var mp = pbRe.matchedPos();
			var bodyTail = '\nopenfl_Alphav = openfl_Alpha * alpha;\nif (hasColorTransform) {\n\topenfl_ColorOffsetv = colorOffset / 255.0;\n\topenfl_ColorMultiplierv = colorMultiplier;\n}\n';
			out = out.substr(0, mp.pos + mp.len) + bodyTail + out.substr(mp.pos + mp.len);
		}
		return out;
	}

	static function expandIncludes(src:String, depth:Int):String {
		if (src == null || depth > 8) return src;
		if (src.indexOf('#include') < 0 && src.indexOf('#import') < 0) return src;
		var lines:Array<String> = src.replace('\r\n', '\n').split('\n');
		var out:Array<String> = [];
		for (line in lines) {
			var t = line.trim();
			if (t.startsWith('#include ') || t.startsWith('#import ')) {
				var q1 = t.indexOf('"');
				var q2 = t.lastIndexOf('"');
				if (q1 < 0) { q1 = t.indexOf('<'); q2 = t.lastIndexOf('>'); }
				if (q1 >= 0 && q2 > q1) {
					var incName = t.substring(q1 + 1, q2);
					var incText = CneAssets.getText('shaders/' + incName);
					if (incText == null) incText = CneAssets.getText(incName);
					if (incText != null) {
						out.push(expandIncludes(incText, depth + 1));
						continue;
					}
				}
			}
			out.push(line);
		}
		return out.join('\n');
	}

	public function hget(name:String):Dynamic {
		if (name == null || this.data == null) return null;
		var prop:Dynamic = resolveUniformSlot(name);
		if (prop == null) return __cachedDefaults.get(name);
		// on Haxe C++, OpenFL's ShaderInput<T> and ShaderParameter<T> are @:generic
		// so Std.isOfType(prop, ShaderParameter) and Reflect.hasField(prop, 'value') are FALSE
		if (isShaderInputObj(prop)) {
			var inp:Dynamic = try Reflect.getProperty(prop, 'input') catch (_:Dynamic) null;
			return (inp != null) ? inp : __cachedDefaults.get(name);
		}
		if (isShaderParamObj(prop)) {
			var isBool:Bool = (Reflect.field(prop, '__isBool') == true);
			var isInt:Bool = (Reflect.field(prop, '__isInt') == true);
			try {
				if (isBool) {
					var ba = this.getBoolArray(name);
					if (ba != null && ba.length > 0) return (ba.length == 1) ? ba[0] : ba;
				} else if (isInt) {
					var ia = this.getIntArray(name);
					if (ia != null && ia.length > 0) return (ia.length == 1) ? ia[0] : ia;
				} else {
					var fa = this.getFloatArray(name);
					if (fa != null && fa.length > 0) return (fa.length == 1) ? fa[0] : fa;
				}
			} catch (_:Dynamic) {}
			var rawVal:Dynamic = try Reflect.getProperty(prop, 'value') catch (_:Dynamic) null;
			if (Std.isOfType(rawVal, Array)) {
				var arr:Array<Dynamic> = cast rawVal;
				if (arr.length > 0) return (arr.length == 1) ? arr[0] : arr;
			}
			return __cachedDefaults.get(name);
		}
		if (Reflect.hasField(prop, 'value')) {
			var arr:Array<Dynamic> = Reflect.field(prop, 'value');
			if (arr != null && arr.length > 0) return (arr.length == 1) ? arr[0] : arr;
		}
		if (Reflect.hasField(prop, 'input'))
			return Reflect.field(prop, 'input');
		return prop;
	}

	function getUniformKind(name:String, prop:Dynamic):Int {
		var k:Null<Int> = _uniformKinds.get(name);
		if (k != null) return k;
		var resolved = 0;
		if (isShaderInputObj(prop) || Reflect.hasField(prop, 'input')) resolved = 3;
		else if (Reflect.field(prop, '__isBool') == true) resolved = 2;
		else if (Reflect.field(prop, '__isInt') == true) resolved = 1;
		_uniformKinds.set(name, resolved);
		return resolved;
	}

	public function hset(name:String, val:Dynamic):Dynamic {
		if (name == null || this.data == null) return val;

		var isScalar = Std.isOfType(val, Float) || Std.isOfType(val, Int) || Std.isOfType(val, Bool);
		__cachedDefaults.set(name, val);
		__cachedIdentity = null;
		filterStateVersion++;

		// so Std.isOfType(prop, ShaderInput) returns FALSE for ShaderInput<BitmapData>
		var bmp:BitmapData = null;
		if (Std.isOfType(val, BitmapData)) bmp = cast val;
		else if (Std.isOfType(val, FlxGraphic)) bmp = cast(val, FlxGraphic).bitmap;
		if (bmp != null) {
			try {
				var slot:Dynamic = resolveUniformSlot(name);
				if (slot != null) {
					var inp:openfl.display.ShaderInput<BitmapData> = cast slot;
					inp.input = bmp;
					inp.filter = openfl.display3D.Context3DTextureFilter.LINEAR;
					inp.mipFilter = openfl.display3D.Context3DMipFilter.MIPNONE;
					inp.wrap = openfl.display3D.Context3DWrapMode.CLAMP;
				} else {
					this.setSampler2D(name, bmp);
				}
			} catch (_:Dynamic) {
				try { this.setSampler2D(name, bmp); } catch (_2:Dynamic) {}
			}
			return val;
		}

		var prop:Dynamic = resolveUniformSlot(name);
		if (prop == null) {
			try {
				if (Std.isOfType(val, Float) || Std.isOfType(val, Int)) {
					var f:Float = (val : Float);
					if (!Math.isFinite(f)) f = 0.0;
					this.setFloat(name, f);
				} else if (Std.isOfType(val, Bool)) {
					this.setBool(name, (val : Bool));
				} else if (Std.isOfType(val, Array)) {
					var arr:Array<Dynamic> = cast val;
					if (arr.length > 0 && (Std.isOfType(arr[0], Float) || Std.isOfType(arr[0], Int)))
						this.setFloatArray(name, [for (x in arr) Math.isFinite(x * 1.0) ? (x * 1.0) : 0.0]);
					else if (arr.length > 0 && Std.isOfType(arr[0], Bool))
						this.setBoolArray(name, cast arr);
				} else if (Std.isOfType(val, BitmapData)) {
					this.setSampler2D(name, cast val);
				}
				resolveUniformSlot(name);
			} catch (_:Dynamic) {}
			return val;
		}

		try {
			var kind:Int = getUniformKind(name, prop);
			if (kind == 3) {
				var inp:openfl.display.ShaderInput<openfl.display.BitmapData> = cast prop;
				inp.input = cast val;
				return val;
			}
			if (isScalar) {
				if (kind == 2) {
					var bVal:Bool = Std.isOfType(val, Bool) ? (val == true) : (val != 0 && val != null);
					var bp:ShaderParameter<Bool> = cast prop;
					if (bp.value != null && bp.value.length == 1) bp.value[0] = bVal;
					else bp.value = [bVal];
				} else if (kind == 1) {
					var iVal = Std.int((val : Float));
					var ip:ShaderParameter<Int> = cast prop;
					if (ip.value != null && ip.value.length == 1) ip.value[0] = iVal;
					else ip.value = [iVal];
				} else {
					var fVal:Float = Std.isOfType(val, Bool) ? (val == true ? 1.0 : 0.0) : (val : Float);
					if (!Math.isFinite(fVal)) fVal = 0.0;
					var fp:ShaderParameter<Float> = cast prop;
					if (fp.value != null && fp.value.length == 1) fp.value[0] = fVal;
					else fp.value = [fVal];
				}
				return val;
			}
			if (Std.isOfType(val, Array)) {
				var raw:Array<Dynamic> = cast val;
				var nLen:Int = raw.length;
				if (kind == 2) {
					var bp:ShaderParameter<Bool> = cast prop;
					var bArr = bp.value;
					if (bArr == null || bArr.length != nLen) {
						bArr = [for (i in 0...nLen) { var v:Dynamic = raw[i]; Std.isOfType(v, Bool) ? (v == true) : (v != null && v != 0); }];
						bp.value = bArr;
					} else {
						for (i in 0...nLen) { var v:Dynamic = raw[i]; bArr[i] = Std.isOfType(v, Bool) ? (v == true) : (v != null && v != 0); }
					}
				} else if (kind == 1) {
					var ip:ShaderParameter<Int> = cast prop;
					var iArr = ip.value;
					if (iArr == null || iArr.length != nLen) {
						iArr = [for (i in 0...nLen) Std.int(raw[i] * 1.0)];
						ip.value = iArr;
					} else {
						for (i in 0...nLen) iArr[i] = Std.int(raw[i] * 1.0);
					}
				} else {
					var fp:ShaderParameter<Float> = cast prop;
					var fArr = fp.value;
					if (fArr == null || fArr.length != nLen) {
						fArr = [for (i in 0...nLen) { var f:Float = raw[i] * 1.0; Math.isFinite(f) ? f : 0.0; }];
						fp.value = fArr;
					} else {
						for (i in 0...nLen) { var f:Float = raw[i] * 1.0; fArr[i] = Math.isFinite(f) ? f : 0.0; }
					}
				}
			}
		} catch (_:Dynamic) {}
		return val;
	}

	public function hasUniform(name:String):Bool {
		if (name == null || this.data == null) return false;
		if (_uniformSlots.exists(name) || Reflect.hasField(this.data, name) || __cachedDefaults.exists(name)) return true;
		try { return resolveUniformSlot(name) != null; } catch (_:Dynamic) { return false; }
	}

	inline function numUniform(name:String):Null<Float> {
		if (!hasUniform(name)) return null;
		var v = hget(name);
		if (v == null) return null;
		if (Std.isOfType(v, Float) || Std.isOfType(v, Int)) return (v : Float);
		return null;
	}

	public function isIdentity():Bool {
		if (hasCustomVertexAttributes) return __cachedIdentity = false;
		if (__cachedIdentity != null) return __cachedIdentity;
		var str = numUniform('strength');
		var eff = numUniform('effect');
		var con = numUniform('contrast');
		var rOff = numUniform('rOffset');
		var gOff = numUniform('gOffset');
		var bOff = numUniform('bOffset');
		var hasActiveExtra:Bool = (eff != null && Math.abs(eff) >= 0.0001)
			|| (con != null && Math.abs(con - 1.0) >= 0.0001)
			|| (rOff != null && Math.abs(rOff) >= 0.0001)
			|| (gOff != null && Math.abs(gOff) >= 0.0001)
			|| (bOff != null && Math.abs(bOff) >= 0.0001);

		// zero-strength blur / greyscale / chromab / scanline / bloom
		if (str != null && Math.abs(str) < 0.0001 && !hasActiveExtra)
			return __cachedIdentity = true;

		// zero-effect bars / bloom without strength
		if (str == null && eff != null && Math.abs(eff) < 0.0001 && !hasActiveExtra)
			return __cachedIdentity = true;

		// ColorFill fully faded out (fade == 1.0)
		var fade = numUniform('fade');
		if (fade != null && hasUniform('red') && hasUniform('green') && hasUniform('blue') && Math.abs(fade - 1.0) < 0.0001)
			return __cachedIdentity = true;

		// vignette with size == 0 -> pow(x, 0) == 1 -> vig == 0 (no-op)
		var sz = numUniform('size');
		if (sz != null && Math.abs(sz) < 0.0001 && hasUniform('red') && hasUniform('green') && hasUniform('blue'))
			return __cachedIdentity = true;

		// mirror / warp / barrel at exact neutral transform
		var zm = numUniform('zoom');
		var ang = numUniform('angle');
		if (zm != null && ang != null && Math.abs(zm - 1.0) < 0.0001 && Math.abs(ang) < 0.0001) {
			var ox = numUniform('x');
			var oy = numUniform('y');
			var wp = numUniform('warp');
			var brl = numUniform('barrel');
			if ((ox == null || Math.abs(ox) < 0.0001) && (oy == null || Math.abs(oy) < 0.0001)
				&& (wp == null || Math.abs(wp) < 0.0001) && (brl == null || Math.abs(brl) < 0.0001))
				return __cachedIdentity = true;
		}

		// perlin/smoke shaders when both wave & smoke strength are zero
		var ws = numUniform('waveStrength');
		var ss = numUniform('smokeStrength');
		if ((ws != null || ss != null) && (ws == null || Math.abs(ws) < 0.0001) && (ss == null || Math.abs(ss) < 0.0001))
			return __cachedIdentity = true;

		return __cachedIdentity = false;
	}
}

class CnePerQuadDrawItem extends FlxDrawQuadsItem {
	public var codenameNextTyped:CnePerQuadDrawItem = null;
	var _quadCount:Int = 0;
	var _floatSlotBufs:Array<Array<Float>> = [];
	var _intSlotBufs:Array<Array<Int>> = [];
	var _boolSlotBufs:Array<Array<Bool>> = [];
	var _savedFloatVals:Array<Array<Float>> = [];
	var _savedIntVals:Array<Array<Int>> = [];
	var _savedBoolVals:Array<Array<Bool>> = [];

	public function new() {
		super();
		type = null;
	}

	override public function reset() {
		super.reset();
		type = null;
		_quadCount = 0;
		for (b in _floatSlotBufs) if (b != null) b.resize(0);
		for (b in _intSlotBufs) if (b != null) b.resize(0);
		for (b in _boolSlotBufs) if (b != null) b.resize(0);
	}

	override public function dispose() {
		codenameNextTyped = null;
		_floatSlotBufs = null;
		_intSlotBufs = null;
		_boolSlotBufs = null;
		_savedFloatVals = null;
		_savedIntVals = null;
		_savedBoolVals = null;
		super.dispose();
	}

	override public function addQuad(frame:FlxFrame, matrix:FlxMatrix, ?transform:ColorTransform) {
		super.addQuad(frame, matrix, transform);
		_quadCount++;
		var cne:CneShader = (shader != null && Std.isOfType(shader, CneShader)) ? cast shader : null;
		if (cne == null || !cne.hasCustomVertexAttributes || cne.data == null) return;
		var slots = cne.customAttrSlots;
		if (slots == null || slots.length == 0) {
			@:privateAccess cne.rebuildCustomAttrSlots();
			slots = cne.customAttrSlots;
		}
		for (i in 0...slots.length) {
			var sl = slots[i];
			var needLen:Int = 4 * sl.compLen;
			switch (sl.kind) {
				case 1:
					var buf = i < _floatSlotBufs.length ? _floatSlotBufs[i] : null;
					if (buf == null) { buf = []; _floatSlotBufs[i] = buf; }
					appendPaddedFloats(buf, sl.fp.value, sl.name, sl.compLen, needLen);
				case 2:
					var buf = i < _intSlotBufs.length ? _intSlotBufs[i] : null;
					if (buf == null) { buf = []; _intSlotBufs[i] = buf; }
					appendPaddedInts(buf, sl.ip.value, sl.name, sl.compLen, needLen);
				case 3:
					var buf = i < _boolSlotBufs.length ? _boolSlotBufs[i] : null;
					if (buf == null) { buf = []; _boolSlotBufs[i] = buf; }
					appendPaddedBools(buf, sl.bp.value, needLen);
				default:
			}
		}
	}

	static function appendPaddedFloats(dst:Array<Float>, src:Array<Float>, attrName:String, compLen:Int, needLen:Int) {
		if (src != null && src.length >= needLen) {
			for (i in 0...needLen) dst.push(src[i]);
			return;
		}
		if (src != null && src.length >= compLen) {
			for (_ in 0...4) for (c in 0...compLen) dst.push(src[c]);
			return;
		}
		if (attrName == 'vertexID' && compLen == 1) {
			dst.push(0.0); dst.push(1.0); dst.push(2.0); dst.push(3.0);
			return;
		}
		for (_ in 0...needLen) dst.push(0.0);
	}

	static function appendPaddedInts(dst:Array<Int>, src:Array<Int>, attrName:String, compLen:Int, needLen:Int) {
		if (src != null && src.length >= needLen) {
			for (i in 0...needLen) dst.push(src[i]);
			return;
		}
		if (src != null && src.length >= compLen) {
			for (_ in 0...4) for (c in 0...compLen) dst.push(src[c]);
			return;
		}
		if (attrName == 'vertexID' && compLen == 1) {
			dst.push(0); dst.push(1); dst.push(2); dst.push(3);
			return;
		}
		for (_ in 0...needLen) dst.push(0);
	}

	static function appendPaddedBools(dst:Array<Bool>, src:Array<Bool>, needLen:Int) {
		if (src != null && src.length >= needLen) {
			for (i in 0...needLen) dst.push(src[i]);
			return;
		}
		var fill:Bool = (src != null && src.length > 0) ? src[0] : false;
		for (_ in 0...needLen) dst.push(fill);
	}

	override public function render(camera:FlxCamera) {
		if (rects.length == 0) return;
		var cne:CneShader = (shader != null && Std.isOfType(shader, CneShader)) ? cast shader : null;
		var slots = (cne != null && cne.hasCustomVertexAttributes) ? cne.customAttrSlots : null;
		var needRestore = false;
		if (cne != null) {
			cne.onGLUpdate.dispatch();
			@:privateAccess cne.ensureFlixelQuadFields();
			if (slots != null && slots.length > 0) {
				needRestore = (_quadCount > 1);
				for (i in 0...slots.length) {
					var sl = slots[i];
					switch (sl.kind) {
						case 1:
							var buf = i < _floatSlotBufs.length ? _floatSlotBufs[i] : null;
							if (buf != null && buf.length > 0) {
								if (needRestore) _savedFloatVals[i] = sl.fp.value;
								sl.fp.value = buf;
							}
						case 2:
							var buf = i < _intSlotBufs.length ? _intSlotBufs[i] : null;
							if (buf != null && buf.length > 0) {
								if (needRestore) _savedIntVals[i] = sl.ip.value;
								sl.ip.value = buf;
							}
						case 3:
							var buf = i < _boolSlotBufs.length ? _boolSlotBufs[i] : null;
							if (buf != null && buf.length > 0) {
								if (needRestore) _savedBoolVals[i] = sl.bp.value;
								sl.bp.value = buf;
							}
						default:
					}
				}
			}
		}
		super.render(camera);
		if (needRestore && slots != null) {
			for (i in 0...slots.length) {
				var sl = slots[i];
				switch (sl.kind) {
					case 1:
						if (i < _savedFloatVals.length && _savedFloatVals[i] != null) {
							sl.fp.value = _savedFloatVals[i];
							_savedFloatVals[i] = null;
						}
					case 2:
						if (i < _savedIntVals.length && _savedIntVals[i] != null) {
							sl.ip.value = _savedIntVals[i];
							_savedIntVals[i] = null;
						}
					case 3:
						if (i < _savedBoolVals.length && _savedBoolVals[i] != null) {
							sl.bp.value = _savedBoolVals[i];
							_savedBoolVals[i] = null;
						}
					default:
				}
			}
		}
	}
}

class CneCustomShader extends CneShader {
	public var path:String;
	public function new(name:String, ?glslVersion:String = "120") {
		this.path = name;
		var fragPath = CnePaths.fragShader(name);
		var vertPath = CnePaths.vertShader(name);
		var fragSrc:String = CneAssets.exists(fragPath) ? CneAssets.getText(fragPath) : null;
		var vertSrc:String = CneAssets.exists(vertPath) ? CneAssets.getText(vertPath) : null;
		if (fragSrc == null && CneAssets.exists(name)) fragSrc = CneAssets.getText(name);
		if (fragSrc == null && vertSrc == null && name != null && name.toLowerCase().indexOf('colorswap') >= 0) {
			fragSrc = CneShader.BUILTIN_COLORSWAP_FRAG;
		}
		super(fragSrc, vertSrc, glslVersion);
		applyTxtDefaults(name);
	}

	function applyTxtDefaults(name:String) {
		if (name == null || name.length == 0) return;
		var base = haxe.io.Path.withoutExtension(name.trim());
		var txtPath = 'shaders/' + base + '.txt';
		if (!CneAssets.exists(txtPath)) return;
		try {
			var content = CneAssets.getText(txtPath);
			if (content == null) return;
			for (line in content.replace('\r\n', '\n').split('\n')) {
				var t = line.trim();
				if (t.length == 0) continue;
				var parts = t.split(' ');
				if (parts.length < 2) continue;
				var prop = parts[0].trim();
				var v = Std.parseFloat(parts[1].trim());
				if (!Math.isNaN(v) && hasUniform(prop))
					hset(prop, v);
			}
		} catch (_:Dynamic) {}
	}

	@:keep public static function fromFile(name:String, ?glslVersion:String = "120"):CneCustomShader {
		return new CneCustomShader(name, glslVersion);
	}
}

// CAMERAS & oPAQUE-only GAME SHADER PROXY (Fixes blizzard vcr.frag blackout)

@:access(flixel.FlxCamera)
@:access(openfl.filters.BitmapFilter)
@:access(openfl.display.DisplayObject)
@:access(openfl.display.Shader)
@:access(openfl.display.DisplayObject)
@:access(openfl.filters.BitmapFilter)
class CneCamera extends PsychCamera {
	public var zoomMultiplier(default, set):Float = 1.0;
	public var _savedFollowTarget:flixel.FlxObject = null;
	public var followEnabled(get, set):Bool;
	public var __cneShaders:Array<BitmapFilter> = [];

	@:keep function get_followEnabled():Bool return target != null;
	@:keep function set_followEnabled(v:Bool):Bool {
		if (!v) {
			if (target != null) _savedFollowTarget = target;
			target = null;
		} else if (target == null && _savedFollowTarget != null) {
			target = _savedFollowTarget;
		}
		return target != null;
	}
	public var __scriptObj:CneScriptedObject = null;
	var _lastShaderVersionSum:Int = -1;
	var _lastActiveFilters:Array<BitmapFilter> = [];
	var _lastFilterVersions:Array<Int> = [];
	var _activeFiltersBuf:Array<BitmapFilter> = [];
	var _lastFxActive:Bool = false;
	var _cneQuadHead:CnePerQuadDrawItem = null;
	static var _cneQuadStorageHead:CnePerQuadDrawItem = null;

	override public function snapToTarget():Void {
		if (target != null) super.snapToTarget();
	}

	public function new(X:Int = 0, Y:Int = 0, Width:Int = 0, Height:Int = 0, Zoom:Float = 0) {
		super(X, Y, Width, Height, Zoom);
	}

	override public function startQuadBatch(graphic:FlxGraphic, colored:Bool, hasColorOffsets:Bool = false, ?blend:BlendMode, smooth:Bool = false, ?shader:flixel.system.FlxAssets.FlxShader) {
		var cne:CneShader = (shader != null && Std.isOfType(shader, CneShader)) ? cast shader : null;
		if (cne == null || !cne.hasCustomVertexAttributes)
			return super.startQuadBatch(graphic, colored, hasColorOffsets, blend, smooth, shader);

		if (_currentDrawItem != null && Std.isOfType(_currentDrawItem, CnePerQuadDrawItem)) {
			var curCne:CnePerQuadDrawItem = cast _currentDrawItem;
			if (curCne.graphics == graphic
				&& curCne.colored == colored
				&& curCne.hasColorOffsets == hasColorOffsets
				&& curCne.blend == blend
				&& curCne.antialiasing == smooth
				&& curCne.shader == shader) {
				return curCne;
			}
		}

		var itemToReturn:CnePerQuadDrawItem;
		if (_cneQuadStorageHead != null) {
			itemToReturn = _cneQuadStorageHead;
			_cneQuadStorageHead = itemToReturn.codenameNextTyped;
			itemToReturn.reset();
		} else {
			itemToReturn = new CnePerQuadDrawItem();
		}
		itemToReturn.graphics = graphic;
		itemToReturn.antialiasing = smooth;
		itemToReturn.colored = colored;
		itemToReturn.hasColorOffsets = hasColorOffsets;
		itemToReturn.blending = 0;
		itemToReturn.blend = blend;
		itemToReturn.shader = shader;

		itemToReturn.codenameNextTyped = _cneQuadHead;
		_cneQuadHead = itemToReturn;

		if (_headOfDrawStack == null) _headOfDrawStack = itemToReturn;
		if (_currentDrawItem != null) _currentDrawItem.next = itemToReturn;
		_currentDrawItem = itemToReturn;
		return itemToReturn;
	}

	override function clearDrawStack() {
		var curr = _cneQuadHead;
		while (curr != null) {
			var next = curr.codenameNextTyped;
			curr.reset();
			curr.codenameNextTyped = _cneQuadStorageHead;
			_cneQuadStorageHead = curr;
			curr = next;
		}
		_cneQuadHead = null;
		super.clearDrawStack();
	}

	@:keep function set_zoomMultiplier(v:Float):Float {
		var safeV = (Math.isFinite(v) && v > 0.01) ? v : 1.0;
		if (safeV == zoomMultiplier) return zoomMultiplier;
		zoomMultiplier = safeV;
		setScale(this.zoom, this.zoom);
		return zoomMultiplier;
	}

	override function setScale(X:Float, Y:Float) {
		var mult = (Math.isFinite(zoomMultiplier) && zoomMultiplier > 0.01) ? zoomMultiplier : 1.0;
		super.setScale(X * mult, Y * mult);
	}

	override function set_zoom(Zoom:Float):Float {
		return super.set_zoom(Zoom);
	}

	static var _transparentBoundsW:haxe.ds.ObjectMap<FlxCamera, Float> = new haxe.ds.ObjectMap();
	static var _transparentBoundsH:haxe.ds.ObjectMap<FlxCamera, Float> = new haxe.ds.ObjectMap();

	/**
	 * Locks transparent filtered cameras (e.g. camHUD) to exact viewport filter bounds and prevents
	 * OpenFL 9.3.3's 1.25x __cacheBitmapData growth heuristic from shifting shader UV center (0.5, 0.5)
	 * when notes/strums move or camera angle changes (matches v5.1.11 FunkinCamera).
	 */
	public static function syncTransparentFilterBounds(cam:FlxCamera) {
		if (cam == null || cam.flashSprite == null) return;
		var g = cam.flashSprite.graphics;
		var hasFilters:Bool = PsychCamera.areShadersAllowed() && cam.filtersEnabled && cam.filters != null && cam.filters.length > 0;
		if (hasFilters) {
			var rw:Float = 0.0;
			var rh:Float = 0.0;
			@:privateAccess if (cam._scrollRect != null && cam._scrollRect.scrollRect != null && cam._scrollRect.scrollRect.width > 0 && cam._scrollRect.scrollRect.height > 0) {
				rw = cam._scrollRect.scrollRect.width;
				rh = cam._scrollRect.scrollRect.height;
			} else {
				var sx:Float = flixel.FlxG.scaleMode != null ? flixel.FlxG.scaleMode.scale.x : 1.0;
				var sy:Float = flixel.FlxG.scaleMode != null ? flixel.FlxG.scaleMode.scale.y : 1.0;
				rw = cam.width * sx * cam.initialZoom;
				rh = cam.height * sy * cam.initialZoom;
			}
			if (cam.bgColor.alpha == 0) {
				if (_transparentBoundsW.get(cam) != rw || _transparentBoundsH.get(cam) != rh) {
					_transparentBoundsW.set(cam, rw);
					_transparentBoundsH.set(cam, rh);
					g.clear();
					g.beginFill(0x000000, 0.0001);
					g.drawRect(-0.5 * rw, -0.5 * rh, rw, rh);
					g.endFill();
				}
			} else if (_transparentBoundsW.exists(cam)) {
				_transparentBoundsW.remove(cam);
				_transparentBoundsH.remove(cam);
				g.clear();
			}
			@:privateAccess {
				var fs = cam.flashSprite;
				var cbd = fs.__cacheBitmapData;
				if (cbd != null) {
					var baseRatio:Float = (fs.__cacheBitmapRenderer != null) ? fs.__cacheBitmapRenderer.__pixelRatio : 1.0;
					var rad:Float = Math.abs(cam.angle) * Math.PI / 180.0;
					var cosA:Float = Math.cos(rad);
					var sinA:Float = Math.sin(rad);
					var boundW:Float = rw * cosA + rh * sinA;
					var boundH:Float = rw * sinA + rh * cosA;
					#if lime
					var filterScale:Float = openfl.display.DisplayObjectRenderer.uliComputeFilterScale(boundW, boundH, baseRatio);
					#else
					var filterScale:Float = 1.0;
					#end
					var effRatio:Float = baseRatio * filterScale;
					var expectedW:Int = Math.ceil(boundW * effRatio);
					var expectedH:Int = Math.ceil(boundH * effRatio);
					if (expectedW > cbd.width + 2 || expectedH > cbd.height + 2 || cbd.width > expectedW + 24 || cbd.height > expectedH + 24) {
						#if lime
						openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(cbd);
						openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(fs.__cacheBitmapData2);
						openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(fs.__cacheBitmapData3);
						#else
						cbd.dispose();
						if (fs.__cacheBitmapData2 != null) fs.__cacheBitmapData2.dispose();
						if (fs.__cacheBitmapData3 != null) fs.__cacheBitmapData3.dispose();
						#end
						fs.__cacheBitmap = null;
						fs.__cacheBitmapData = null;
						fs.__cacheBitmapData2 = null;
						fs.__cacheBitmapData3 = null;
						fs.__cacheBitmapRenderer = null;
					}
				}
			}
		} else if (_transparentBoundsW.exists(cam)) {
			_transparentBoundsW.remove(cam);
			_transparentBoundsH.remove(cam);
			g.clear();
		}
	}

	override function update(elapsed:Float) {
		// run PsychCamera/FlxCamera camera steps directly and delegate filter updates solely
		// syncCneFilters, avoiding per-frame filter list ping-pong & FBO reallocation against PsychCamera.update
		if (target != null)
			updateFollowDelta(elapsed);
		updateScroll();
		updateFlash(elapsed);
		updateFade(elapsed);
		syncCneFilters();
		syncTransparentFilterBounds(this);
		updateFlashSpritePosition();
		updateShake(elapsed);
	}

	function syncCneFilters() {
		if (flashSprite == null) return;
		var hudShadersBlocked:Bool = (CneSession.instance != null
			&& CneSession.instance.isOnlineModchartLocked()
			&& (this == CneSession.instance.camHUD || Std.isOfType(this, CneHudCamera)));
		if (!PsychCamera.areShadersAllowed() || hudShadersBlocked) {
			if (_lastActiveFilters.length > 0 || flashSprite.filters != null) {
				flashSprite.filters = null;
				flashSprite.__setRenderDirty();
				_lastActiveFilters = [];
				_lastFilterVersions.resize(0);
				_lastShaderVersionSum = -1;
			}
			return;
		}
		var curFilters:Array<BitmapFilter> = filters;
		var activeFilters = _activeFiltersBuf;
		activeFilters.resize(0);
		var verSum = 0;
		if (curFilters != null && curFilters.length > 0) {
			for (f in curFilters) {
				if (f == null) continue;
				if (Std.isOfType(f, ShaderFilter)) {
					var sf:ShaderFilter = cast f;
					if (Std.isOfType(sf.shader, CneShader)) {
						var cs:CneShader = cast sf.shader;
						if (cs.isIdentity()) continue;
						verSum += cs.filterStateVersion;
					}
				}
				activeFilters.push(f);
			}
		}
		if (activeFilters.length > 0 && !filtersEnabled) filtersEnabled = true;

		var listChanged = (activeFilters.length != _lastActiveFilters.length);
		if (!listChanged) {
			for (i in 0...activeFilters.length) {
				if (activeFilters[i] != _lastActiveFilters[i]) {
					listChanged = true;
					break;
				}
			}
		}

		var fxActive = (_fxFlashAlpha > 0.0 || _fxFadeAlpha > 0.0);
		var fxChanged = (fxActive != _lastFxActive) || fxActive;
		_lastFxActive = fxActive;

		if (listChanged) {
			var snap = activeFilters.copy();
			flashSprite.filters = (filtersEnabled && snap.length > 0) ? snap : null;
			flashSprite.__setRenderDirty();
			_lastActiveFilters = snap;
			_lastFilterVersions.resize(snap.length);
			for (i in 0...snap.length) {
				var f = snap[i];
				if (Std.isOfType(f, ShaderFilter)) {
					var sf:ShaderFilter = cast f;
					_lastFilterVersions[i] = Std.isOfType(sf.shader, CneShader) ? cast(sf.shader, CneShader).filterStateVersion : -1;
				} else {
					_lastFilterVersions[i] = 0;
				}
			}
			_lastShaderVersionSum = verSum;
		} else if (activeFilters.length > 0) {
			var anyDirty = false;
			for (i in 0...activeFilters.length) {
				var f = activeFilters[i];
				var needDirty:Bool = fxChanged;
				var curVer = 0;
				if (Std.isOfType(f, ShaderFilter)) {
					var sf:ShaderFilter = cast f;
					if (Std.isOfType(sf.shader, CneShader)) {
						var cs:CneShader = cast sf.shader;
						curVer = cs.filterStateVersion;
						if (curVer != _lastFilterVersions[i] || cs.hasUniform('iTime')) needDirty = true;
					} else {
						curVer = -1;
						needDirty = true;
					}
				}
				if (needDirty) {
					f.__renderDirty = true;
					_lastFilterVersions[i] = curVer;
					anyDirty = true;
				}
			}
			if (anyDirty) {
				flashSprite.__setRenderDirty();
				_lastShaderVersionSum = verSum;
			}
		}
	}

	public function addShader(shader:Dynamic) {
		if (!PsychCamera.areShadersAllowed()) return;
		var f:BitmapFilter = CNECompact.toBitmapFilter(shader);
		if (f == null) return;
		if (filters == null) filters = [];
		if (!filters.contains(f)) {
			var next = filters.copy();
			next.push(f);
			filters = next;
		}
		if (!__cneShaders.contains(f)) __cneShaders.push(f);
		syncCneFilters();
	}

	public function removeShader(shader:Dynamic) {
		if (filters == null) return;
		var next:Array<BitmapFilter> = [];
		for (f in filters) {
			if (f == shader) continue;
			if (Std.isOfType(f, ShaderFilter) && cast(f, ShaderFilter).shader == shader) continue;
			next.push(f);
		}
		filters = next;
		__cneShaders = __cneShaders.filter(f -> next.contains(f));
		syncCneFilters();
	}

	public function clearShaders() {
		filters = [];
		__cneShaders = [];
		syncCneFilters();
	}

	override public function destroy() {
		_transparentBoundsW.remove(this);
		_transparentBoundsH.remove(this);
		__cneShaders = [];
		super.destroy();
	}
}

@:access(flixel.FlxCamera)
class CneHudCamera extends CneCamera {
	public var downscroll:Bool = false;
	public var _altFlipActive:Bool = false;
	public var _altFlipped:Bool = false;
	public var _scriptWideOriginX:Float = 0.0;

	public static inline function applyScriptWideOrigin(inst:Dynamic, ?args:Array<Dynamic>):Dynamic {
		if (FlxG.width > 1280 && Std.isOfType(inst, CneHudCamera)) {
			var wArg:Float = (args != null && args.length >= 3 && args[2] != null) ? (args[2] * 1.0) : 0.0;
			if (wArg <= 0.0 || Math.abs(wArg - 1280.0) <= 2.0) {
				cast(inst, CneHudCamera)._scriptWideOriginX = (FlxG.width - 1280.0) * 0.5;
			}
		}
		return inst;
	}

	override public function snapToTarget():Void {
		if (target != null) super.snapToTarget();
	}

	public function new(X:Int = 0, Y:Int = 0, Width:Int = 0, Height:Int = 0, Zoom:Float = 0) {
		super(X, Y, Width, Height, Zoom);
	}

	override function updateFlashSpritePosition():Void {
		super.updateFlashSpritePosition();
		if (flashSprite != null && _scriptWideOriginX != 0.0 && (bgColor & 0xFF000000) == 0) {
			flashSprite.x += _scriptWideOriginX * FlxG.scaleMode.scale.x;
		}
	}

	public function alterScreenPosition(spr:flixel.FlxObject, pos:FlxPoint):FlxPoint {
		if (downscroll && spr != null && pos != null) {
			pos.set(pos.x, this.height - pos.y - spr.height);
		}
		return pos;
	}

	override public function drawPixels(?frame:flixel.graphics.frames.FlxFrame, ?pixels:BitmapData, matrix:flixel.math.FlxMatrix, ?transform:openfl.geom.ColorTransform, ?blend:openfl.display.BlendMode, ?smoothing:Bool = false, ?shader:flixel.system.FlxAssets.FlxShader) {
		if (downscroll && !_altFlipped && matrix != null) {
			// fallback for plain FlxSprite objects that do not call alterScreenPosition before offset (matches v5.1.11 HudCamera)
			var fh:Float = (frame != null && frame.frame != null) ? frame.frame.height : (pixels != null ? pixels.height : 0.0);
			var drawnH:Float = fh * Math.sqrt(matrix.b * matrix.b + matrix.d * matrix.d);
			matrix.ty = this.height - matrix.ty - drawnH;
		}
		super.drawPixels(frame, pixels, matrix, transform, blend, smoothing, shader);
	}
}

class CneGameProxy {
	public var filters:Array<BitmapFilter> = [];
	public var _filters(get, set):Array<BitmapFilter>;
	@:keep function get__filters():Array<BitmapFilter> return filters;
	@:keep function set__filters(v:Array<BitmapFilter>):Array<BitmapFilter> { setFilters(v); return filters; }
	public var stage:Dynamic = { quality: 0 };
	public var width(get, never):Int;
	@:keep function get_width():Int return FlxG.width;
	public var height(get, never):Int;
	@:keep function get_height():Int return FlxG.height;
	public var canvas(get, never):Dynamic;
	@:keep function get_canvas():Dynamic return (FlxG.camera != null) ? FlxG.camera.canvas : null;

	public function new() {}

	public function addChild(obj:openfl.display.DisplayObject):openfl.display.DisplayObject {
		return (FlxG.game != null && obj != null) ? FlxG.game.addChild(obj) : obj;
	}

	public function removeChild(obj:openfl.display.DisplayObject):openfl.display.DisplayObject {
		return (FlxG.game != null && obj != null && obj.parent == FlxG.game) ? FlxG.game.removeChild(obj) : obj;
	}

	function isOpaqueTargetCamera(cam:FlxCamera):Bool {
		if (cam == null || !cam.exists) return false;
		var ps = states.PlayState.instance;
		if (ps != null) {
			if (cam == ps.camGame) return true;
			if (cam == ps.camHUD || cam == ps.camOther) return false;
		}
		return (cam.bgColor & 0xFF000000) == 0xFF000000;
	}

	public function setFilters(newFilters:Array<BitmapFilter>) {
		if (!PsychCamera.areShadersAllowed()) {
			filters = [];
			return;
		}
		filters = (newFilters != null) ? newFilters.copy() : [];
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (cam in FlxG.cameras.list) {
				if (cam == null || !isOpaqueTargetCamera(cam)) continue;
				try {
					if (cam.flashSprite != null) cam.filters = filters.copy();
				} catch (_:Dynamic) {}
			}
		}
	}

	public function addShader(shader:Dynamic) {
		if (!PsychCamera.areShadersAllowed()) return;
		var f:BitmapFilter = CNECompact.toBitmapFilter(shader);
		if (f == null) return;
		if (filters == null) filters = [];
		if (!filters.contains(f)) filters.push(f);
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (cam in FlxG.cameras.list) {
				if (!isOpaqueTargetCamera(cam)) continue;
				var next = (cam.filters != null) ? cam.filters.copy() : [];
				if (!next.contains(f)) next.push(f);
				cam.filters = next;
			}
		}
	}

	public function removeShader(shader:Dynamic) {
		if (filters == null) return;
		filters = filters.filter(function(f) {
			if (f == shader) return false;
			if (Std.isOfType(f, ShaderFilter) && cast(f, ShaderFilter).shader == shader) return false;
			return true;
		});
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (cam in FlxG.cameras.list) {
				if (!isOpaqueTargetCamera(cam) || cam.filters == null) continue;
				cam.filters = cam.filters.filter(function(f) {
					if (f == shader) return false;
					if (Std.isOfType(f, ShaderFilter) && cast(f, ShaderFilter).shader == shader) return false;
					return true;
				});
			}
		}
	}
}

// display, ui, healthbar, icon, video &

@:access(flixel.FlxSprite)
@:access(flixel.addons.effects.FlxSkewedSprite)
class CneSprite extends FlxSkewedSprite {
	public var extra:Map<String, Dynamic> = new Map();
	public var animOffsets:Map<String, FlxPoint> = new Map();
	public var beatInterval:Int = 2;
	public var beatOffset:Int = 0;
	public var spriteAnimType:String = 'loop';
	public var beatAnims:Array<{name:String, forced:Bool}> = [];
	public var zoomFactor:Float = 1.0;
	public var angleFactor:Float = 1.0;
	public var zoomFactorEnabled:Bool = true;
	public var angleFactorEnabled:Bool = true;
	public var initialZoom:Float = 1.0;
	public var frameOffset:FlxPoint = FlxPoint.get(0, 0);
	public var animateAtlas:#if flxanimate FlxAnimate #else Dynamic #end = null;
	public var skipNegativeFrames:Bool = false;
	public var forceIsOnScreen:Bool = false;
	public var onDraw:Dynamic = null;
	public var isCneNoteUi:Bool = false;
	var _inOnDraw:Bool = false;
	public var __scriptObj:CneScriptedObject = null;

	override public function isOnScreen(?Camera:flixel.FlxCamera):Bool {
		if (forceIsOnScreen) return true;
		return super.isOnScreen(Camera);
	}

	public inline function hasAnimation(name:String):Bool return hasAnim(name);

	public function addShader(s:Dynamic) {
		if (!PsychCamera.areShadersAllowed()) return;
		if (Std.isOfType(s, flixel.system.FlxAssets.FlxShader))
			this.shader = cast s;
	}

	public function removeShader(s:Dynamic) {
		if (this.shader == s)
			this.shader = null;
	}

	public function new(?x:Float = 0, ?y:Float = 0, ?graphic:Dynamic) {
		super(x, y);
		antialiasing = CneOptions.antialiasing;
		if (graphic != null) loadSprite(graphic);
	}

	override public function makeGraphic(Width:Int, Height:Int, Color:FlxColor = FlxColor.WHITE, Unique:Bool = false, ?Key:String):FlxSprite {
		if ((FlxG.width > 1280 || FlxG.height > 720) && Math.abs(Width - 1280) <= 2 && Math.abs(Height - 720) <= 2) {
			Width = FlxG.width;
			Height = FlxG.height;
		}
		return super.makeGraphic(Width, Height, Color, Unique, Key);
	}

	public function makeSolid(Width:Float, Height:Float, ?Color:Int = -1, ?Unique:Bool = false, ?Key:String):CneSprite {
		var w = Std.int(Math.max(1, Width));
		var h = Std.int(Math.max(1, Height));
		makeGraphic(w, h, Color, Unique, Key);
		return this;
	}

	override public function loadGraphic(Graphic:flixel.system.FlxAssets.FlxGraphicAsset, Animated:Bool = false, Width:Int = 0, Height:Int = 0, Unique:Bool = false, ?Key:String):flixel.FlxSprite {
		if (Graphic != null && Std.isOfType(Graphic, String)) {
			var g = CnePaths.getGraphic(cast Graphic, !Unique);
			if (g != null) return super.loadGraphic(g, Animated, Width, Height, Unique, Key);
		}
		return super.loadGraphic(Graphic, Animated, Width, Height, Unique, Key);
	}

	public static function copyFrom(source:FlxSprite):CneSprite {
		var spr = new CneSprite();
		if (source == null) return spr;
		spr.setPosition(source.x, source.y);
		if (source.frames != null) spr.frames = source.frames;
		else if (source.graphic != null) spr.loadGraphic(source.graphic);
		spr.scale.set(source.scale.x, source.scale.y);
		spr.origin.set(source.origin.x, source.origin.y);
		spr.offset.set(source.offset.x, source.offset.y);
		spr.scrollFactor.set(source.scrollFactor.x, source.scrollFactor.y);
		spr.flipX = source.flipX;
		spr.flipY = source.flipY;
		spr.antialiasing = source.antialiasing;
		spr.alpha = source.alpha;
		spr.angle = source.angle;
		spr.cameras = source.cameras;
		if (Std.isOfType(source, CneSprite)) {
			var cs:CneSprite = cast source;
			spr.zoomFactor = cs.zoomFactor;
			spr.angleFactor = cs.angleFactor;
			spr.zoomFactorEnabled = cs.zoomFactorEnabled;
			spr.angleFactorEnabled = cs.angleFactorEnabled;
			spr.initialZoom = cs.initialZoom;
			if (cs.frameOffset != null && spr.frameOffset != null)
				spr.frameOffset.set(cs.frameOffset.x, cs.frameOffset.y);
		}
		spr.updateHitbox();
		spr.origin.set(source.origin.x, source.origin.y);
		spr.offset.set(source.offset.x, source.offset.y);
		return spr;
	}

	public function loadSprite(graphic:Dynamic, ?unique:Bool = false, ?key:String):CneSprite {
		if (graphic == null) return this;
		if (Std.isOfType(graphic, String)) {
			var str:String = cast graphic;
			#if flxanimate
			// Strip image/data extensions so Paths.image('atlasFolder') -> 'images/atlasFolder.png' still matches Animation.json
			var atlasBase:String = str;
			if (atlasBase.endsWith('.png') || atlasBase.endsWith('.jpg') || atlasBase.endsWith('.jpeg') || atlasBase.endsWith('.xml') || atlasBase.endsWith('.json')) {
				var dotIdx:Int = atlasBase.lastIndexOf('.');
				if (dotIdx > 0) atlasBase = atlasBase.substr(0, dotIdx);
			}
			if (CneAssets.exists(atlasBase + '/Animation.json') || CneAssets.exists('images/' + atlasBase + '/Animation.json')) {
				try {
					var animJsonPath = CneAssets.exists('images/' + atlasBase + '/Animation.json')
						? CnePaths.getPath('images/' + atlasBase + '/Animation.json')
						: CnePaths.getPath(atlasBase + '/Animation.json');
					var dir = haxe.io.Path.directory(animJsonPath);
					#if sys
					if (FileSystem.exists(animJsonPath)) {
						var smJsonPath:String = FileSystem.exists(dir + '/spritemap1.json') ? (dir + '/spritemap1.json') : (dir + '/spritemap.json');
						var smPngPath:String = FileSystem.exists(dir + '/spritemap1.png') ? (dir + '/spritemap1.png') : (dir + '/spritemap.png');
						if (FileSystem.exists(smJsonPath) && FileSystem.exists(smPngPath)) {
							var cacheKey = 'cne_atlas_' + smPngPath;
							var gfx:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
							if (!Paths.isGraphicValid(gfx)) {
								var bmp = BitmapData.fromFile(smPngPath);
								if (bmp != null)
									gfx = Paths.cacheBitmap(cacheKey, null, bmp, false, cacheKey);
							} else if (!Paths.localTrackedAssets.contains(cacheKey)) {
								Paths.localTrackedAssets.push(cacheKey);
							}
							if (gfx != null && !CnePaths.trackedGraphicKeys.contains(cacheKey))
								CnePaths.trackedGraphicKeys.push(cacheKey);
							if (gfx != null) {
								var animText = File.getContent(animJsonPath);
								var smText = File.getContent(smJsonPath);
								var psychAtlas = new flxanimate.PsychFlxAnimate(this.x, this.y);
								psychAtlas.showPivot = false;
								psychAtlas.loadAtlasEx(gfx, smText, animText);
								animateAtlas = psychAtlas;
							}
						}
					}
					#end
					if (animateAtlas == null)
						animateAtlas = new FlxAnimate(this.x, this.y, dir);
					// Match Codename Engine (flixel-animate): Animate atlases start at 0x0 with origin (0,0) before draw;
					// flxanimate's fromSpriteMap fills width/height with the first limb's packed (x, y) atlas coords.
					this.width = 0;
					this.height = 0;
					if (this.origin != null) this.origin.set(0, 0);
					return this;
				} catch (_:Dynamic) { animateAtlas = null; }
			}
			#end
			var f = CnePaths.getFrames(str);
			if (f != null) {
				this.frames = f;
			} else {
				var g = CnePaths.getGraphic(str);
				if (g != null) this.loadGraphic(g);
			}
		} else if (Std.isOfType(graphic, FlxGraphic)) {
			this.loadGraphic(cast graphic);
		} else if (Std.isOfType(graphic, BitmapData)) {
			this.loadGraphic(cast graphic);
		}
		return this;
	}

	public function addAnim(name:Dynamic, prefix:Dynamic, ?frameRate:Float = 24, ?loop:Bool = false, ?forced:Bool = false, ?indices:Array<Int>, ?x:Float = 0, ?y:Float = 0) {
		if (name == null || prefix == null) return;
		var nameStr = Std.string(name);
		var prefixStr = Std.string(prefix);
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null) {
			try {
				if (indices != null && indices.length > 0)
					animateAtlas.anim.addBySymbolIndices(nameStr, prefixStr, indices, frameRate, loop);
				else {
					animateAtlas.anim.addBySymbol(nameStr, prefixStr, frameRate, loop);
					if (animateAtlas.anim.getByName(nameStr) == null)
						animateAtlas.anim.addByFrameLabel(nameStr, prefixStr, frameRate, loop);
				}
			} catch (_:Dynamic) {}
		}
		#end
		if (frames != null && animation != null) {
			if (indices != null && indices.length > 0)
				animation.addByIndices(nameStr, prefixStr, indices, "", frameRate, loop);
			else
				animation.addByPrefix(nameStr, prefixStr, frameRate, loop);
		}
		if (x != 0 || y != 0) addOffset(nameStr, x, y);
	}

	public function playAnim(name:Dynamic, ?forced:Bool = false, ?context:Dynamic, ?reverse:Bool = false, ?frame:Int = 0) {
		if (name == null) return;
		var nameStr = Std.string(name);
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null) {
			animateAtlas.anim.play(nameStr, forced, reverse, frame);
			applyAnimOffset(nameStr);
			return;
		}
		#end
		if (animation != null && animation.getByName(nameStr) != null) {
			animation.play(nameStr, forced, reverse, frame);
			applyAnimOffset(nameStr);
		}
	}

	public function applyAnimOffset(name:String) {
		var off = animOffsets.get(name);
		if (frameOffset == null) frameOffset = FlxPoint.get(0, 0);
		if (off != null) frameOffset.set(off.x, off.y);
		else frameOffset.set(0, 0);
	}

	public function hasAnim(name:String):Bool {
		if (name == null) return false;
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null)
			return animateAtlas.anim.getByName(name) != null;
		#end
		return animation != null && animation.getByName(name) != null;
	}

	public function getAnimName():String {
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null && animateAtlas.anim.curSymbol != null)
			return animateAtlas.anim.curSymbol.name;
		#end
		return (animation != null && animation.curAnim != null) ? animation.curAnim.name : null;
	}

	public function isAnimFinished():Bool {
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null)
			return animateAtlas.anim.finished;
		#end
		return (animation == null || animation.curAnim == null) ? true : animation.curAnim.finished;
	}

	public function stopAnim() {
		#if flxanimate
		if (animateAtlas != null && animateAtlas.anim != null) { animateAtlas.anim.pause(); return; }
		#end
		if (animation != null && animation.curAnim != null) animation.curAnim.stop();
	}

	public function addOffset(name:String, ?x:Float = 0, ?y:Float = 0) {
		if (name == null) return;
		var prev = animOffsets.get(name);
		if (prev != null) prev.set(x, y);
		else animOffsets.set(name, FlxPoint.get(x, y));
	}

	public function switchOffset(anim1:String, anim2:String) {
		var o1 = animOffsets.get(anim1);
		var o2 = animOffsets.get(anim2);
		if (o1 != null && o2 != null) {
			var tx = o1.x; var ty = o1.y;
			o1.set(o2.x, o2.y);
			o2.set(tx, ty);
		}
	}

	public function dance(?force:Bool = false) {
		if (hasAnim('danceLeft') && hasAnim('danceRight')) {
			var cur = getAnimName();
			playAnim(cur == 'danceLeft' ? 'danceRight' : 'danceLeft', force);
		} else if (hasAnim('idle')) {
			playAnim('idle', force);
		}
	}

	public function beatHit(curBeat:Int) {
		if (beatInterval <= 0 || ((curBeat + beatOffset) % beatInterval != 0)) return;
		if (beatAnims != null && beatAnims.length > 0) {
			var idx:Int = Std.int((curBeat + beatOffset) / beatInterval);
			var wrapped:Int = ((idx % beatAnims.length) + beatAnims.length) % beatAnims.length;
			var anim = beatAnims[wrapped];
			if (anim != null && anim.name != null && anim.name != 'null' && anim.name != 'none')
				playAnim(anim.name, anim.forced);
			return;
		}
		if (spriteAnimType == 'beat' || spriteAnimType == 'onbeat') {
			var curA = (animation != null) ? animation.curAnim : null;
			if (curA == null || !curA.looped)
				dance(true);
		}
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		#if flxanimate
		if (animateAtlas != null) animateAtlas.update(elapsed);
		#end
	}

	override public function getScreenPosition(?result:FlxPoint, ?camera:FlxCamera):FlxPoint {
		var p = super.getScreenPosition(result, camera);
		if (camera != null && Std.isOfType(camera, CneHudCamera) && cast(camera, CneHudCamera).downscroll)
			p.y = camera.height - p.y - height;
		return p;
	}

	override public function isSimpleRender(?camera:FlxCamera):Bool {
		if ((frameOffset != null && (frameOffset.x != 0 || frameOffset.y != 0))
			|| (skew != null && (skew.x != 0 || skew.y != 0))
			|| (zoomFactorEnabled && zoomFactor != 1.0)
			|| (angleFactorEnabled && angleFactor != 1.0)
			|| matrixExposed
			|| shader != null)
			return false;
		return super.isSimpleRender(camera);
	}

	override function drawComplex(camera:FlxCamera) {
		if (_frame == null || graphic == null || camera == null) return;
		_frame.prepareMatrix(_matrix, flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0, checkFlipX(), checkFlipY());
		var foX:Float = (frameOffset != null) ? frameOffset.x : 0.0;
		var foY:Float = (frameOffset != null) ? frameOffset.y : 0.0;
		_matrix.translate(-origin.x - foX, -origin.y - foY);
		_matrix.scale(scale.x, scale.y);

		if (matrixExposed) {
			_matrix.concat(transformMatrix);
		} else {
			if (bakedRotationAngle <= 0) {
				updateTrig();
				if (angle != 0) _matrix.rotateWithTrig(_cosAngle, _sinAngle);
			}
			updateSkewMatrix();
			_matrix.concat(_skewMatrix);
		}

		getScreenPosition(_point, camera).subtractPoint(offset).addPoint(origin);
		if (isPixelPerfectRender(camera)) _point.floor();

		_matrix.translate(_point.x, _point.y);

		if (camera != null) {
			var ox = camera.width * 0.5;
			var oy = camera.height * 0.5;
			if (zoomFactorEnabled && zoomFactor != 1.0 && camera.scaleX != 0 && camera.scaleY != 0) {
				var rawSx = (1.0 - zoomFactor) / camera.scaleX + zoomFactor;
				var rawSy = (1.0 - zoomFactor) / camera.scaleY + zoomFactor;
				var sx = (camera.scaleX > 0.0) ? Math.max(0.0, rawSx) : Math.min(0.0, rawSx);
				var sy = (camera.scaleY > 0.0) ? Math.max(0.0, rawSy) : Math.min(0.0, rawSy);
				_matrix.setTo(
					_matrix.a * sx, _matrix.b * sy,
					_matrix.c * sx, _matrix.d * sy,
					(_matrix.tx - ox) * sx + ox,
					(_matrix.ty - oy) * sy + oy
				);
			}
			if (angleFactorEnabled && angleFactor != 1.0 && camera.angle != 0) {
				_matrix.translate(-ox, -oy);
				_matrix.rotate(-camera.angle * flixel.math.FlxAngle.TO_RAD * (1.0 - angleFactor));
				_matrix.translate(ox, oy);
			}
		}
		var effShader = shader;
		if (effShader != null && !Std.isOfType(effShader, shaders.RGBPalette.RGBShaderReference)) {
			if (!PsychCamera.areShadersAllowed()) {
				effShader = null;
			} else if (isCneNoteUi && CneSession.instance != null && CneSession.instance.isOnlineModchartLocked()) {
				effShader = null;
			}
		}
		camera.drawPixels(_frame, framePixels, _matrix, colorTransform, blend, antialiasing, effShader);
	}

	override public function draw() {
		var skipScriptDraw:Bool = isCneNoteUi
			&& CneSession.instance != null && CneSession.instance.isOnlineModchartLocked();
		if (!skipScriptDraw && onDraw != null && !_inOnDraw) {
			_inOnDraw = true;
			try {
				Reflect.callMethod(null, onDraw, [this]);
			} catch (_:Dynamic) {
				this.draw();
			}
			_inOnDraw = false;
			return;
		}
		#if flxanimate
		if (animateAtlas != null) {
			animateAtlas.x = this.x;
			animateAtlas.y = this.y;
			animateAtlas.angle = this.angle;
			if (animateAtlas.origin != null && this.origin != null)
				animateAtlas.origin.set(this.origin.x, this.origin.y);
			if (animateAtlas.offset != null && this.offset != null)
				animateAtlas.offset.set(this.offset.x + (this.frameOffset != null ? this.frameOffset.x : 0.0), this.offset.y + (this.frameOffset != null ? this.frameOffset.y : 0.0));
			if (animateAtlas.scale != null && this.scale != null)
				animateAtlas.scale.set(this.scale.x, this.scale.y);
			if (animateAtlas.scrollFactor != null && this.scrollFactor != null)
				animateAtlas.scrollFactor.set(this.scrollFactor.x, this.scrollFactor.y);
			animateAtlas.alpha = this.alpha;
			animateAtlas.color = this.color;
			animateAtlas.blend = this.blend;
			animateAtlas.flipX = this.flipX;
			animateAtlas.flipY = this.flipY;
			animateAtlas.antialiasing = this.antialiasing;
			animateAtlas.cameras = this.cameras;
			var effAtlasShader = this.shader;
			if (effAtlasShader != null && !Std.isOfType(effAtlasShader, shaders.RGBPalette.RGBShaderReference) && !PsychCamera.areShadersAllowed())
				effAtlasShader = null;
			animateAtlas.shader = effAtlasShader;
			animateAtlas.draw();
			return;
		}
		#end
		checkEmptyFrame();
		if (alpha == 0 || _frame == null || _frame.type == flixel.graphics.frames.FlxFrame.FlxFrameType.EMPTY)
			return;
		if (dirty) calcFrame(useFramePixels);
		if (_frame == null || cameras == null || cameras.length == 0)
			return;

		for (camera in cameras) {
			if (camera == null || !camera.visible || !camera.exists || !isOnScreen(camera)) continue;
			var hc:CneHudCamera = Std.isOfType(camera, CneHudCamera) ? cast camera : null;
			var prevA:Bool = (hc != null) ? hc._altFlipActive : false;
			var prevF:Bool = (hc != null) ? hc._altFlipped : false;
			if (hc != null && hc.downscroll) {
				hc._altFlipActive = true;
				hc._altFlipped = true;
			}
			if (isSimpleRender(camera)) drawSimple(camera);
			else drawComplex(camera);
			if (hc != null) {
				hc._altFlipActive = prevA;
				hc._altFlipped = prevF;
			}
		}
	}

	public function __cneSuperDraw() {
		super.draw();
	}

	override public function destroy() {
		extra.clear();
		for (p in animOffsets) if (p != null) p.put();
		animOffsets.clear();
		if (frameOffset != null) { frameOffset.put(); frameOffset = null; }
		if (skew != null) { skew.put(); skew = null; }
		#if flxanimate
		if (animateAtlas != null) { animateAtlas.destroy(); animateAtlas = null; }
		#end
		super.destroy();
	}
}

@:access(flixel.text.FlxText)
class CneText extends FlxText {
	public var __scriptObj:CneScriptedObject = null;
	var _inScriptDraw:Bool = false;

	public function new(?x:Float = 0, ?y:Float = 0, ?fieldWidth:Float = 0, ?text:String = "", ?size:Int = 8, ?embeddedFont:Bool = true) {
		super(x, y, fieldWidth, text, size, embeddedFont);
		antialiasing = CneOptions.antialiasing;
	}

	override function set_font(Font:String):String {
		if (Font != null && !Font.contains('/') && !Font.contains('\\') && CneAssets.exists('fonts/' + Font))
			return super.set_font(CnePaths.font(Font));
		return super.set_font(Font);
	}

	override public function getScreenPosition(?result:FlxPoint, ?camera:FlxCamera):FlxPoint {
		var p = super.getScreenPosition(result, camera);
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			if (hc.downscroll && hc._altFlipActive) hc.alterScreenPosition(this, p);
		}
		return p;
	}

	override function drawComplex(camera:FlxCamera) {
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			var prevA = hc._altFlipActive;
			var prevF = hc._altFlipped;
			hc._altFlipActive = hc.downscroll;
			hc._altFlipped = hc.downscroll;
			super.drawComplex(camera);
			hc._altFlipActive = prevA;
			hc._altFlipped = prevF;
			return;
		}
		super.drawComplex(camera);
	}

	public function markDirty() {
		_regen = true;
	}

	public function __cneSuperDraw() {
		super.draw();
	}

	override public function draw() {
		if (cameras == null) return;
		var i = cameras.length - 1;
		while (i >= 0) {
			if (cameras[i] == null) cameras.splice(i, 1);
			i--;
		}
		if (cameras.length == 0) return;
		if (__scriptObj != null && !_inScriptDraw && __scriptObj.__fields.exists('draw')) {
			_inScriptDraw = true;
			__scriptObj.__lastCallFailed = false;
			try {
				__scriptObj.callMethod('draw', []);
			} catch (_:Dynamic) {
				__scriptObj.__lastCallFailed = true;
			}
			_inScriptDraw = false;
			if (__scriptObj.__lastCallFailed) super.draw();
			return;
		}
		super.draw();
	}

	override function regenGraphic() {
		if (__scriptObj == null || !__scriptObj.__fields.exists('border1Size') || !__scriptObj.__fields.exists('border2Size')) {
			super.regenGraphic();
			return;
		}
		if (textField == null || !_regen)
			return;

		var b1Size:Float = __scriptObj.__fields.get('border1Size') != null ? Std.parseFloat(Std.string(__scriptObj.__fields.get('border1Size'))) : 10.0;
		var b2Size:Float = __scriptObj.__fields.get('border2Size') != null ? Std.parseFloat(Std.string(__scriptObj.__fields.get('border2Size'))) : 5.0;
		if (Math.isNaN(b1Size)) b1Size = 10.0;
		if (Math.isNaN(b2Size)) b2Size = 5.0;
		var b1Col:Int = __scriptObj.__fields.get('border1Color') != null ? CneInterp.toBitInt(__scriptObj.__fields.get('border1Color')) : 0xFF0000FF;
		var b2Col:Int = __scriptObj.__fields.get('border2Color') != null ? CneInterp.toBitInt(__scriptObj.__fields.get('border2Color')) : 0xFFFF0000;
		var iters:Int = __scriptObj.__fields.get('borderIterations') != null ? Std.int(__scriptObj.__fields.get('borderIterations')) : 20;
		if (iters < 4) iters = 8;
		if (iters > 20) iters = 20;

		var oldWidth = 0;
		var oldHeight:Int = FlxText.VERTICAL_GUTTER;
		if (graphic != null) {
			oldWidth = graphic.width;
			oldHeight = graphic.height;
		}

		var pad = (b1Size + b2Size) * 5.0;
		var newWidth = Math.ceil(textField.width + pad);
		var textfieldHeight:Float = _autoHeight ? textField.textHeight : textField.height;
		var vertGutter:Int = _autoHeight ? FlxText.VERTICAL_GUTTER : 0;
		var newHeight:Int = Math.ceil(textfieldHeight + pad) + vertGutter;
		if (textField.textHeight == 0) newHeight = oldHeight;
		if (newWidth < 2) newWidth = 2;
		if (newHeight < 2) newHeight = 2;

		if (oldWidth != newWidth || oldHeight != newHeight) {
			height = newHeight;
			var key:String = FlxG.bitmap.getUniqueKey("text");
			makeGraphic(newWidth, newHeight, FlxColor.TRANSPARENT, false, key);
			if (_hasBorderAlpha) {
				if (_borderPixels != null) { try { _borderPixels.dispose(); } catch (_:Dynamic) {} _borderPixels = null; }
				_borderPixels = graphic.bitmap.clone();
			}
			if (_autoHeight)
				textField.height = newHeight;
			_flashRect.x = 0;
			_flashRect.y = 0;
			_flashRect.width = newWidth;
			_flashRect.height = newHeight;
		} else {
			graphic.bitmap.fillRect(_flashRect, FlxColor.TRANSPARENT);
			if (_hasBorderAlpha) {
				if (_borderPixels == null) _borderPixels = new BitmapData(frameWidth, frameHeight, true);
				else _borderPixels.fillRect(_flashRect, FlxColor.TRANSPARENT);
			}
		}

		if (textField != null && textField.text != null && textField.text.length > 0) {
			var shift = (b1Size + b2Size) * 2.0;
			copyTextFormat(_defaultFormat, _formatAdjusted);
			_matrix.identity();

			var drawRing = function(col:Int, rad:Float):Void {
				borderColor = col;
				borderSize = rad;
				applyFormats(_formatAdjusted, true);
				var targetBmp:BitmapData = _hasBorderAlpha ? _borderPixels : graphic.bitmap;
				for (i in 0...iters) {
					var ang = (360.0 / iters) * i * (Math.PI / 180.0);
					var ox:Float = Math.cos(ang) * rad;
					var oy:Float = Math.sin(ang) * rad;
					_matrix.translate(shift - ox, shift - oy);
					targetBmp.draw(textField, _matrix);
					_matrix.translate(-(shift - ox), -(shift - oy));
				}
				applyBorderTransparency();
			};

			drawRing(b1Col, b1Size);
			drawRing(b2Col, b2Size);
			applyFormats(_formatAdjusted, false);
			_matrix.translate(shift, shift);
			graphic.bitmap.draw(textField, _matrix);
			_matrix.translate(-shift, -shift);
		}

		_regen = false;
		resetFrame();
	}

	override public function destroy() {
		if (_borderPixels != null) {
			try { _borderPixels.dispose(); } catch (_:Dynamic) {}
			_borderPixels = null;
		}
		super.destroy();
	}
}

@:access(flixel.ui.FlxBar)
class CneHealthBar extends FlxBar {
	public var unbounded:Bool = false;
	var _inBarDraw:Bool = false;

	public function new(x:Float = 0, y:Float = 0, ?direction:FlxBarFillDirection, width:Int = 100, height:Int = 10, ?parentRef:Dynamic, variable:String = "", min:Float = 0, max:Float = 100, showBorder:Bool = false) {
		super(x, y, direction, Std.int(Math.max(2, width)), Std.int(Math.max(2, height)), parentRef, variable, min, max, showBorder);
	}

	override public function updateValueFromParent() {
		if (parent != null && Reflect.isObject(parent)) super.updateValueFromParent();
	}

	override function set_value(newValue:Float):Float {
		if (unbounded) {
			value = newValue;
			updateBar();
			return newValue;
		}
		return super.set_value(newValue);
	}

	override public function getScreenPosition(?result:FlxPoint, ?camera:FlxCamera):FlxPoint {
		var p = super.getScreenPosition(result, camera);
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			if (hc.downscroll && (hc._altFlipActive || _inBarDraw)) hc.alterScreenPosition(this, p);
		}
		return p;
	}

	override public function draw() {
		if (!visible || !exists || alpha == 0 || cameras == null || cameras.length == 0) return;
		if (FlxG.renderTile && frontFrames != null && frontFrames.frame != null && (_frontFrame == null || _frontFrame.parent == null || _frontFrame.parent.bitmap == null)) {
			try { _frontFrame = frontFrames.frame.copyTo(_frontFrame); } catch (_:Dynamic) { _frontFrame = null; }
		}
		if (frames != null && (_frame == null || _frame.parent == null || _frame.parent.bitmap == null)) {
			try {
				if (frames.frames != null && frames.frames.length > 0 && frames.frames[0] != null)
					frame = frames.frames[0];
			} catch (_:Dynamic) {}
		}
		// so downscroll flips both layers identically before subtracting offset
		var prevInBar:Bool = _inBarDraw;
		_inBarDraw = true;
		var saved:Array<{cam:CneHudCamera, a:Bool, f:Bool}> = null;
		if (cameras != null) {
			for (c in cameras) {
				if (c != null && Std.isOfType(c, CneHudCamera)) {
					var hc:CneHudCamera = cast c;
					if (hc.downscroll) {
						if (saved == null) saved = [];
						saved.push({cam: hc, a: hc._altFlipActive, f: hc._altFlipped});
						hc._altFlipActive = true;
						hc._altFlipped = true;
					}
				}
			}
		}
		try {
			if (FlxG.renderTile && percent > 0 && (_frontFrame == null || _frontFrame.parent == null || _frontFrame.parent.bitmap == null)) {
				// avoid FlxBar.draw dereferencing a null _frontFrame when bar fill graphic was cleared/uninitialized
				if (_frame != null && _frame.parent != null && _frame.parent.bitmap != null) {
					for (c in cameras) {
						if (c != null && c.visible && c.exists && isOnScreen(c)) drawComplex(c);
					}
				}
			} else {
				super.draw();
			}
		} catch (e:Dynamic) {
			backend.DebugTrace.code('CNE:HBAR_ERR', Std.string(e) + ' f=' + (_frame != null) + ' ff=' + (_frontFrame != null) + ' frF=' + (frontFrames != null) + ' cams=' + (cameras != null ? cameras.length : -1));
		}
		_inBarDraw = prevInBar;
		if (saved != null) for (s in saved) { s.cam._altFlipActive = s.a; s.cam._altFlipped = s.f; }
	}

	override function drawComplex(camera:FlxCamera) {
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			var prevA = hc._altFlipActive;
			var prevF = hc._altFlipped;
			hc._altFlipActive = hc.downscroll;
			hc._altFlipped = hc.downscroll;
			super.drawComplex(camera);
			hc._altFlipActive = prevA;
			hc._altFlipped = prevF;
			return;
		}
		super.drawComplex(camera);
	}
}

class CneComboRating {
	public var rating:String;
	public var percent:Float;
	public var color:Int;
	public function new(rating:String = "?", percent:Float = 0.0, color:Int = 0xFFFFFFFF) {
		this.rating = rating;
		this.percent = percent;
		this.color = color;
	}
}

class CneUISprite extends CneSprite {
	public var members:Array<FlxBasic> = [];
	public var selectable:Bool = true;
	public var hovered:Bool = false;
	public var pressed:Bool = false;
	public var canHovered:Bool = true;
	public var cursor:Dynamic = null;
	public function new(?x:Float = 0, ?y:Float = 0, ?graphic:Dynamic) {
		super(x, y, graphic);
	}
}

class CneUISliceSprite extends CneUISprite {
	public var bWidth:Int = 120;
	public var bHeight:Int = 30;
	public function new(x:Float = 0, y:Float = 0, w:Int = 120, h:Int = 30, ?framesName:String) {
		super(x, y);
		this.bWidth = w;
		this.bHeight = h;
		if (framesName != null) loadSprite(framesName);
	}
}

class CneUIText extends CneText {
	public function new(?x:Float = 0, ?y:Float = 0, ?fieldWidth:Float = 0, ?text:String = "", ?size:Int = 15, ?embeddedFont:Bool = true) {
		super(x, y, fieldWidth, text, size, embeddedFont);
	}
}

class CneVideoSprite extends FlxSprite {
	#if VIDEOS_ALLOWED
	public var video:FlxVideoSprite = null;
	#end
	public var bitmap:{var onEndReached:FlxSignal; var onFormatSetup:FlxSignal;} = {onEndReached: new FlxSignal(), onFormatSetup: new FlxSignal()};
	public var onVideoEnd:Void->Void = null;

	public function new(?x:Float = 0, ?y:Float = 0, ?autoDestroy:Bool = true) {
		super(x, y);
		makeGraphic(1, 1, 0x00000000);
		visible = false;
	}

	public function load(path:String, ?options:Array<String>):Bool {
		#if VIDEOS_ALLOWED
		var diskPath = (path != null && CneAssets.exists(path)) ? CnePaths.getPath(path) : CnePaths.video(path);
		if (diskPath == null || !FileSystem.exists(diskPath)) return false;
		try {
			video = new FlxVideoSprite(this.x, this.y);
			video.antialiasing = CneOptions.antialiasing;
			video.bitmap.onFormatSetup.add(function() {
				bitmap.onFormatSetup.dispatch();
			});
			video.bitmap.onEndReached.add(function() {
				bitmap.onEndReached.dispatch();
				if (onVideoEnd != null) onVideoEnd();
			});
			var ok = video.load(diskPath, options);
			if (ok) visible = true;
			return ok;
		} catch (_:Dynamic) { return false; }
		#else
		return false;
		#end
	}

	override public function setGraphicSize(width:Float = 0, height:Float = 0) {
		super.setGraphicSize(width, height);
		#if VIDEOS_ALLOWED
		if (video != null) video.setGraphicSize(width, height);
		#end
	}

	override public function updateHitbox() {
		super.updateHitbox();
		#if VIDEOS_ALLOWED
		if (video != null) video.updateHitbox();
		#end
	}

	override public function screenCenter(axes:FlxAxes = XY):FlxSprite {
		super.screenCenter(axes);
		#if VIDEOS_ALLOWED
		if (video != null) { video.screenCenter(axes); this.x = video.x; this.y = video.y; }
		#end
		return this;
	}

	public function play():Bool {
		#if VIDEOS_ALLOWED
		if (video != null) {
			visible = true;
			return video.play();
		}
		#end
		return false;
	}
	public function pause() {
		#if VIDEOS_ALLOWED
		if (video != null) video.pause();
		#end
	}
	public function resume() {
		#if VIDEOS_ALLOWED
		if (video != null) video.resume();
		#end
	}
	public function stop() {
		#if VIDEOS_ALLOWED
		if (video != null) video.stop();
		#end
	}
	override public function update(elapsed:Float) {
		super.update(elapsed);
		#if VIDEOS_ALLOWED
		if (video != null) video.update(elapsed);
		#end
	}
	override public function draw() {
		#if VIDEOS_ALLOWED
		if (video != null) {
			video.x = x; video.y = y;
			video.cameras = cameras;
			video.scrollFactor.set(scrollFactor.x, scrollFactor.y);
			video.scale.set(scale.x, scale.y);
			video.alpha = alpha;
			video.draw();
			return;
		}
		#end
	}
	override public function destroy() {
		#if VIDEOS_ALLOWED
		if (video != null) {
			try { video.stop(); } catch (_:Dynamic) {}
			try { video.destroy(); } catch (_:Dynamic) {}
			video = null;
		}
		#end
		super.destroy();
	}
}

class CneHealthIcon extends FlxSprite {
	public var isPlayer:Bool = false;
	public var sprTracker:FlxSprite = null;
	public var isAnimated:Bool = false;
	public var curCharacter:String = 'face';
	public var resolvedDiskPath:String = '';
	public var onlineIconLocked:Bool = false;
	public var bumpSteps:Int = 1;
	public var bumpMult:Float = 1.2;
	public var defaultScale:Float = 1.0;
	public var iconOffsetX:Float = 0.0;
	public var iconOffsetY:Float = 0.0;
	public var healthSteps:Array<{percent:Float, anim:String}> = [];
	public var bump:Dynamic = null;
	public var updateBump:Dynamic = null;
	public var onDraw:Dynamic = null;
	public var isCneNoteUi:Bool = false;
	var _inOnDraw:Bool = false;

	public function new(char:String = 'face', isPlayer:Bool = false) {
		super();
		this.isPlayer = isPlayer;
		this.bump = defaultBump;
		setIcon(char);
		scrollFactor.set();
		antialiasing = CneOptions.antialiasing;
	}

	override public function getScreenPosition(?result:FlxPoint, ?camera:FlxCamera):FlxPoint {
		var p = super.getScreenPosition(result, camera);
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			if (hc.downscroll && hc._altFlipActive) hc.alterScreenPosition(this, p);
		}
		return p;
	}

	override function drawComplex(camera:FlxCamera) {
		if (camera != null && Std.isOfType(camera, CneHudCamera)) {
			var hc:CneHudCamera = cast camera;
			var prevA = hc._altFlipActive;
			var prevF = hc._altFlipped;
			hc._altFlipActive = hc.downscroll;
			hc._altFlipped = hc.downscroll;
			super.drawComplex(camera);
			hc._altFlipActive = prevA;
			hc._altFlipped = prevF;
			return;
		}
		super.drawComplex(camera);
	}

	override public function draw() {
		if (onDraw != null && !_inOnDraw && Reflect.isFunction(onDraw)) {
			_inOnDraw = true;
			try { Reflect.callMethod(null, onDraw, []); } catch (_:Dynamic) {}
			_inOnDraw = false;
			return;
		}
		super.draw();
	}

	public function setIcon(char:String) {
		if (onlineIconLocked) return;
		if (char == null || char.trim().length == 0) char = 'face';
		curCharacter = char;
		isAnimated = false;
		defaultScale = 1.0;
		iconOffsetX = 0.0;
		iconOffsetY = 0.0;
		healthSteps = [];

		var iconCands:Array<String> = [
			'images/icons/' + char,
			'images/icons/icon-' + char,
			'images/icons/' + char + '/icon',
			'images/icons/' + char + '/data',
			'images/icons/icon-' + char + '/icon'
		];
		var cleanKey:String = null;
		// prefer icons provided by the active mod (e.g. images/icons/bf/icon.png) over vanilla
		// Psych base assets (assets/shared/images/icons/icon-bf.png)
		for (cand in iconCands) {
			if (CneAssets.existsInMods(cand + '.png')) {
				cleanKey = cand;
				break;
			}
		}
		if (cleanKey == null) {
			for (cand in iconCands) {
				if (CneAssets.exists(cand + '.png')) {
					cleanKey = cand;
					break;
				}
			}
		}
		if (cleanKey == null) {
			if (CneAssets.exists('images/icons/face.png')) cleanKey = 'images/icons/face';
			else cleanKey = 'images/icons/icon-face';
		}

		resolvedDiskPath = '';
		#if sys
		var _diskIcon = CneAssets.getPath(cleanKey + '.png');
		if (_diskIcon != null && FileSystem.exists(_diskIcon)) resolvedDiskPath = _diskIcon;
		#end

		if (CnePaths.framesExists(cleanKey)) {
			var framesCol = CnePaths.getFrames(cleanKey);
			if (framesCol != null) {
				this.frames = framesCol;
				var idlePrefix = 'idle';
				var losingPrefix = 'losing';
				var winningPrefix = 'winning';
				var facingAttr:String = null;
				var iconDir = haxe.io.Path.directory(cleanKey);
				for (xmlCand in [iconDir + '/data.xml', iconDir + '/icon.xml', cleanKey + '.xml']) {
					if (!CneAssets.exists(xmlCand)) continue;
					try {
						var root = Xml.parse(CneAssets.getText(xmlCand)).firstElement();
						if (root != null && (root.nodeName == 'icon' || root.elementsNamed('anim').hasNext())) {
							if (root.exists('scale')) {
								var sc = Std.parseFloat(root.get('scale'));
								if (!Math.isNaN(sc) && sc > 0) defaultScale = sc;
							}
							if (root.exists('offsetX')) {
								var ox = Std.parseFloat(root.get('offsetX'));
								if (!Math.isNaN(ox)) iconOffsetX = ox;
							}
							if (root.exists('offsetY')) {
								var oy = Std.parseFloat(root.get('offsetY'));
								if (!Math.isNaN(oy)) iconOffsetY = oy;
							}
							if (root.exists('antialiasing')) {
								antialiasing = (root.get('antialiasing') != 'false');
							}
							if (root.exists('facing')) {
								facingAttr = root.get('facing').trim().toLowerCase();
							}
							for (an in root.elementsNamed('anim')) {
								var nm = an.get('name');
								var ap = an.get('anim');
								if (nm == null || ap == null) continue;
								var fps = an.exists('fps') ? Std.parseFloat(an.get('fps')) : 24.0;
								var lp = an.exists('looped') ? (an.get('looped') == 'true') : true;
								if (nm == 'neutral' || nm == 'idle') idlePrefix = ap;
								else if (nm == 'losing') losingPrefix = ap;
								else if (nm == 'winning') winningPrefix = ap;
								this.animation.addByPrefix(nm == 'neutral' ? 'idle' : nm, ap, fps, lp);
								if (nm == 'neutral') this.animation.addByPrefix('neutral', ap, fps, lp);
							}
							for (st in root.elementsNamed('step')) {
								var pStr = st.get('percent');
								var aStr = st.get('name');
								if (pStr == null || aStr == null) continue;
								var pv = Std.parseFloat(pStr);
								if (!Math.isNaN(pv)) healthSteps.push({percent: pv, anim: aStr.trim()});
							}
							if (healthSteps.length > 1)
								healthSteps.sort((a, b) -> a.percent > b.percent ? -1 : (a.percent < b.percent ? 1 : 0));
							break;
						}
					} catch (_:Dynamic) {}
				}
				if (this.animation.getByName('idle') == null)
					this.animation.addByPrefix('idle', idlePrefix, 24, true);
				if (this.animation.getByName('losing') == null)
					this.animation.addByPrefix('losing', losingPrefix, 24, true);
				if (this.animation.getByName('winning') == null)
					this.animation.addByPrefix('winning', winningPrefix, 24, true);
				if (this.animation.getByName('idle') == null && framesCol.frames != null && framesCol.frames.length > 0) {
					this.animation.addByPrefix('idle', '0000', 24, true);
					if (this.animation.getByName('winning') == null)
						this.animation.addByPrefix('winning', '1000', 24, true);
				}
				if (this.animation.getByName('idle') != null) {
					this.animation.play('idle');
					isAnimated = true;
					flipX = (facingAttr == 'right') ? isPlayer : ((facingAttr == 'left') ? !isPlayer : isPlayer);
					scale.set(defaultScale, defaultScale);
					updateHitbox();
					return;
				}
			}
		}

		var gfx:FlxGraphic = CnePaths.getGraphic(cleanKey + '.png', true);
		if (gfx == null) gfx = Paths.image('icons/icon-' + char);
		if (gfx == null) gfx = Paths.image('icons/icon-face');
		if (gfx == null) gfx = Paths.image('icons/face');
		if (gfx != null) {
			var baked = CNECompact.bakeCodenameIconGraphic(CnePaths.getPath(cleanKey + '.png'), gfx);
			var target = (baked != null) ? baked : gfx;
			var framesCount:Int = (target.width >= target.height * 2.5) ? 3 : ((target.width >= target.height * 1.5) ? 2 : 1);
			var fW = Std.int(Math.max(1, Math.floor(target.width / framesCount)));
			var fH = Std.int(Math.max(1, target.height));
			loadGraphic(target, true, fW, fH);
			var idxs:Array<Int> = [for (i in 0...framesCount) i];
			animation.add(char, idxs, 0, false, isPlayer);
			animation.play(char);
			updateHitbox();
		}
	}

	public function setIconFromDiskPath(diskPath:String, char:String) {
		var wasLocked = onlineIconLocked;
		onlineIconLocked = false;
		if (char == null || char.trim().length == 0) char = 'face';
		curCharacter = char;
		isAnimated = false;
		defaultScale = 1.0;
		iconOffsetX = 0.0;
		iconOffsetY = 0.0;
		healthSteps = [];
		resolvedDiskPath = '';
		#if sys
		if (diskPath != null && diskPath.trim().length > 0 && FileSystem.exists(diskPath)) {
			try {
				var norm = diskPath.replace('\\', '/');
				var cacheKey = '__online_cne_icon__::' + norm.toLowerCase();
				var gfx:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
				if (gfx == null || !Paths.isGraphicValid(gfx)) {
					var bmp = BitmapData.fromFile(diskPath);
					if (bmp != null)
						gfx = Paths.cacheBitmap('__online_cne_icon__/' + norm, null, bmp, true, cacheKey);
				}
				if (gfx != null && Paths.isGraphicValid(gfx)) {
					resolvedDiskPath = diskPath;
					var baked = CNECompact.bakeCodenameIconGraphic(diskPath, gfx);
					var target = (baked != null) ? baked : gfx;
					var framesCount:Int = (target.width >= target.height * 2.5) ? 3 : ((target.width >= target.height * 1.5) ? 2 : 1);
					var fW = Std.int(Math.max(1, Math.floor(target.width / framesCount)));
					var fH = Std.int(Math.max(1, target.height));
					loadGraphic(target, true, fW, fH);
					var idxs:Array<Int> = [for (i in 0...framesCount) i];
					animation.add(char, idxs, 0, false, isPlayer);
					animation.play(char);
					updateHitbox();
					onlineIconLocked = wasLocked;
					return;
				}
			} catch (_:Dynamic) {}
		}
		#end
		setIcon(char);
		onlineIconLocked = wasLocked;
	}

	public function updateHealth(pct:Float) {
		if (isAnimated) {
			var nextAnim:String = null;
			if (healthSteps != null && healthSteps.length > 0) {
				for (st in healthSteps) {
					if (pct >= st.percent && animation.getByName(st.anim) != null) {
						nextAnim = st.anim;
						break;
					}
				}
				if (nextAnim == null)
					nextAnim = animation.getByName('idle') != null ? 'idle' : healthSteps[healthSteps.length - 1].anim;
			} else {
				nextAnim = (pct < 20 && animation.getByName('losing') != null) ? 'losing'
					: ((pct > 80 && animation.getByName('winning') != null) ? 'winning' : 'idle');
			}
			if (nextAnim != null && (animation.curAnim == null || animation.curAnim.name != nextAnim))
				animation.play(nextAnim);
			return;
		}
		if (animation.curAnim != null) {
			var nf = animation.curAnim.numFrames;
			if (pct < 20) animation.curAnim.curFrame = (nf >= 2) ? 1 : 0;
			else if (pct > 80 && nf >= 3) animation.curAnim.curFrame = 2;
			else animation.curAnim.curFrame = 0;
		}
	}

	function defaultBump() {
		scale.set(defaultScale * bumpMult, defaultScale * bumpMult);
		updateHitbox();
	}

	public function triggerBump() {
		if (bump != null && Reflect.isFunction(bump)) {
			try { Reflect.callMethod(null, bump, []); } catch (_:Dynamic) {}
		}
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (sprTracker != null)
			setPosition(sprTracker.x + sprTracker.width + 10, sprTracker.y - 30);
	}
}

// conductor, gameplay events, ratings,

class CneDynamicSignal1<T> {
	public var listeners:Array<Dynamic> = [];
	var onceListeners:Array<Dynamic> = [];

	public function new() {}

	public function add(listener:Dynamic) {
		if (listener == null || has(listener)) return;
		listeners.push(listener);
	}

	public function addOnce(listener:Dynamic) {
		if (listener == null) return;
		if (!has(listener)) listeners.push(listener);
		for (l in onceListeners) {
			if (l == listener || Reflect.compareMethods(l, listener)) return;
		}
		onceListeners.push(listener);
	}

	public function has(listener:Dynamic):Bool {
		if (listener == null) return false;
		for (l in listeners) {
			if (l == listener || Reflect.compareMethods(l, listener)) return true;
		}
		return false;
	}

	public function remove(listener:Dynamic) {
		if (listener == null) return;
		listeners = listeners.filter(function(l) return l != listener && !Reflect.compareMethods(l, listener));
		onceListeners = onceListeners.filter(function(l) return l != listener && !Reflect.compareMethods(l, listener));
	}

	public function removeAll() {
		listeners = [];
		onceListeners = [];
	}

	public inline function destroy() {
		removeAll();
	}

	public function dispatch(arg:T) {
		if (listeners.length == 0) return;
		var snap = listeners.copy();
		for (cb in snap) {
			if (cb == null) continue;
			try {
				Reflect.callMethod(null, cb, [arg]);
			} catch (e:Dynamic) {
				trace('[CNE Signal] Listener error: ' + e);
			}
			for (ol in onceListeners) {
				if (ol == cb || Reflect.compareMethods(ol, cb)) {
					remove(cb);
					break;
				}
			}
		}
	}
}

typedef CneBPMChangeEvent = {
	var songTime:Float;
	var stepTime:Float;
	var beatTime:Float;
	var measureTime:Float;
	var bpm:Float;
	var beatsPerMeasure:Float;
	var stepsPerBeat:Float;
	var continuous:Bool;
	var endSongTime:Float;
	var endStepTime:Float;
	var endBpm:Float;
}

class CneConductor {
	public static var songPosition(get, set):Float;
	@:keep static function get_songPosition():Float return backend.Conductor.songPosition;
	@:keep static function set_songPosition(v:Float):Float return backend.Conductor.songPosition = v;

	public static var bpm(get, set):Float;
	@:keep static function get_bpm():Float return backend.Conductor.bpm;
	@:keep static function set_bpm(v:Float):Float { backend.Conductor.bpm = v; return v; }

	public static var crochet(get, never):Float;
	@:keep static function get_crochet():Float return backend.Conductor.crochet;

	public static var stepCrochet(get, never):Float;
	@:keep static function get_stepCrochet():Float return backend.Conductor.stepCrochet;

	public static var beatsPerMeasure:Float = 4.0;
	public static var stepsPerBeat:Float = 4.0;

	public static var curStep:Int = 0;
	public static var curBeat:Int = 0;
	public static var curMeasure:Int = 0;
	public static var curChangeIndex:Int = 0;
	public static var curStepFloat:Float = 0.0;
	public static var curBeatFloat:Float = 0.0;
	public static var curMeasureFloat:Float = 0.0;

	public static var cneBpmChanges:Array<CneBPMChangeEvent> = [];
	public static var bpmChangeMap(get, never):Array<backend.Conductor.BPMChangeEvent>;
	@:keep static function get_bpmChangeMap() return backend.Conductor.bpmChangeMap;

	public static var songOffset:Float = 0.0;
	public static var onBeatHit:CneDynamicSignal1<Int> = new CneDynamicSignal1<Int>();
	public static var onStepHit:CneDynamicSignal1<Int> = new CneDynamicSignal1<Int>();
	public static var onMeasureHit:CneDynamicSignal1<Int> = new CneDynamicSignal1<Int>();
	public static var onBPMChange:CneDynamicSignal1<Float> = new CneDynamicSignal1<Float>();

	public static function clearSignals() {
		onBeatHit.removeAll();
		onStepHit.removeAll();
		onMeasureHit.removeAll();
		onBPMChange.removeAll();
	}

	public static function reset() {
		clearSignals();
		curStep = -1;
		curBeat = -1;
		curMeasure = -1;
		curChangeIndex = 0;
		curStepFloat = 0.0;
		curBeatFloat = 0.0;
		curMeasureFloat = 0.0;
		beatsPerMeasure = 4.0;
		stepsPerBeat = 4.0;
		cneBpmChanges = [];
	}

	public static function changeBPM(newBpm:Float, ?beatsPerMeas:Float = 4.0, ?stepsPerB:Float = 4.0) {
		var changed = (newBpm > 0 && newBpm != backend.Conductor.bpm);
		if (newBpm > 0) backend.Conductor.bpm = newBpm;
		if (beatsPerMeas > 0) beatsPerMeasure = beatsPerMeas;
		if (stepsPerB > 0) stepsPerBeat = stepsPerB;
		if (changed) onBPMChange.dispatch(newBpm);
	}

	public static function mapBPMChanges(song:CneChartData) {
		cneBpmChanges = [];
		var baseBpm:Float = (song != null && song.meta != null && song.meta.bpm != null && song.meta.bpm > 0) ? song.meta.bpm : 100.0;
		var baseBm:Float = (song != null && song.meta != null && song.meta.beatsPerMeasure != null && song.meta.beatsPerMeasure > 0) ? song.meta.beatsPerMeasure : 4.0;
		var baseSb:Float = (song != null && song.meta != null && song.meta.stepsPerBeat != null && song.meta.stepsPerBeat > 0) ? song.meta.stepsPerBeat : 4.0;
		changeBPM(baseBpm, baseBm, baseSb);

		var curEvt:CneBPMChangeEvent = {
			songTime: 0.0,
			stepTime: 0.0,
			beatTime: 0.0,
			measureTime: 0.0,
			bpm: baseBpm,
			beatsPerMeasure: baseBm,
			stepsPerBeat: baseSb,
			continuous: false,
			endSongTime: 0.0,
			endStepTime: 0.0,
			endBpm: baseBpm
		};
		cneBpmChanges.push(curEvt);

		if (song == null || song.events == null || song.events.length == 0) return;

		var timingEvs:Array<CneChartEvent> = [];
		for (ev in song.events) {
			if (ev == null || ev.name == null) continue;
			if (ev.name == 'BPM Change' || ev.name == 'Time Signature Change' || ev.name == 'Continuous BPM Change')
				timingEvs.push(ev);
		}
		if (timingEvs.length == 0) return;
		timingEvs.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		for (ev in timingEvs) {
			if (ev.params == null || ev.params.length == 0) continue;
			var t:Float = ev.time;
			if (t < curEvt.songTime) t = curEvt.songTime;
			var dt:Float = t - curEvt.songTime;
			var prevStepCrochet = (60000.0 / curEvt.bpm) / curEvt.stepsPerBeat;
			var dSteps:Float = (prevStepCrochet > 0) ? (dt / prevStepCrochet) : 0.0;
			var dBeats = dSteps / curEvt.stepsPerBeat;
			var dMeas = dBeats / curEvt.beatsPerMeasure;

			var nextBpm:Float = curEvt.bpm;
			var nextBm:Float = curEvt.beatsPerMeasure;
			var nextSb:Float = curEvt.stepsPerBeat;
			var isCont = false;
			var endTime:Float = t;
			var endSteps:Float = curEvt.stepTime + dSteps;
			var endBpmVal:Float = nextBpm;

			if (ev.name == 'BPM Change') {
				var parsedB = Std.parseFloat(Std.string(ev.params[0]));
				if (Math.isNaN(parsedB) || parsedB <= 0) continue;
				nextBpm = parsedB;
				endBpmVal = parsedB;
			} else if (ev.name == 'Time Signature Change') {
				var parsedBm = Std.parseFloat(Std.string(ev.params[0]));
				var parsedSb = (ev.params.length > 1 && ev.params[1] != null) ? Std.parseFloat(Std.string(ev.params[1])) : nextSb;
				if (!Math.isNaN(parsedBm) && parsedBm > 0) nextBm = parsedBm;
				if (!Math.isNaN(parsedSb) && parsedSb > 0) nextSb = parsedSb;
			} else if (ev.name == 'Continuous BPM Change') {
				var targetB = Std.parseFloat(Std.string(ev.params[0]));
				var durBeats = (ev.params.length > 1 && ev.params[1] != null) ? Std.parseFloat(Std.string(ev.params[1])) : 4.0;
				if (Math.isNaN(targetB) || targetB <= 0) continue;
				if (Math.isNaN(durBeats) || durBeats <= 0) durBeats = 4.0;
				isCont = true;
				endBpmVal = targetB;
				var avgBpm = (nextBpm + targetB) * 0.5;
				endTime = t + durBeats * (60000.0 / Math.max(1.0, avgBpm));
				endSteps = (curEvt.stepTime + dSteps) + durBeats * nextSb;
			}

			var nextEvt:CneBPMChangeEvent = {
				songTime: t,
				stepTime: curEvt.stepTime + dSteps,
				beatTime: curEvt.beatTime + dBeats,
				measureTime: curEvt.measureTime + dMeas,
				bpm: nextBpm,
				beatsPerMeasure: nextBm,
				stepsPerBeat: nextSb,
				continuous: isCont,
				endSongTime: endTime,
				endStepTime: endSteps,
				endBpm: endBpmVal
			};
			cneBpmChanges.push(nextEvt);
			curEvt = nextEvt;
			if (isCont && endBpmVal != nextBpm) {
				var afterCont:CneBPMChangeEvent = {
					songTime: endTime,
					stepTime: endSteps,
					beatTime: nextEvt.beatTime + (endSteps - nextEvt.stepTime) / nextSb,
					measureTime: nextEvt.measureTime + ((endSteps - nextEvt.stepTime) / nextSb) / nextBm,
					bpm: endBpmVal,
					beatsPerMeasure: nextBm,
					stepsPerBeat: nextSb,
					continuous: false,
					endSongTime: endTime,
					endStepTime: endSteps,
					endBpm: endBpmVal
				};
				cneBpmChanges.push(afterCont);
				curEvt = afterCont;
			}
		}
	}

	public static function updateFromSongPosition(posMs:Float) {
		if (cneBpmChanges.length <= 1) {
			var sc:Float = (stepCrochet > 0) ? stepCrochet : 150.0;
			var sb:Float = (stepsPerBeat > 0) ? stepsPerBeat : 4.0;
			var bm:Float = (beatsPerMeasure > 0) ? beatsPerMeasure : 4.0;
			curChangeIndex = 0;
			curStepFloat = posMs / sc;
			curBeatFloat = curStepFloat / sb;
			curMeasureFloat = curBeatFloat / bm;
			return;
		}
		var activeIdx = 0;
		for (i in 0...cneBpmChanges.length) {
			if (posMs >= cneBpmChanges[i].songTime) activeIdx = i;
			else break;
		}
		curChangeIndex = activeIdx;
		var ch = cneBpmChanges[activeIdx];
		beatsPerMeasure = ch.beatsPerMeasure;
		stepsPerBeat = ch.stepsPerBeat;
		if (ch.continuous && ch.endSongTime > ch.songTime && posMs >= ch.songTime && posMs < ch.endSongTime) {
			var ratio = (posMs - ch.songTime) / (ch.endSongTime - ch.songTime);
			var liveBpm:Float = ch.bpm + (ch.endBpm - ch.bpm) * ratio;
			if (liveBpm > 0 && Math.abs(backend.Conductor.bpm - liveBpm) > 0.001)
				backend.Conductor.bpm = liveBpm;
			var dSteps:Float = (ch.endStepTime - ch.stepTime) * ratio;
			curStepFloat = ch.stepTime + dSteps;
			curBeatFloat = ch.beatTime + dSteps / ch.stepsPerBeat;
			curMeasureFloat = ch.measureTime + (dSteps / ch.stepsPerBeat) / ch.beatsPerMeasure;
		} else {
			if (ch.bpm > 0 && Math.abs(backend.Conductor.bpm - ch.bpm) > 0.001)
				backend.Conductor.bpm = ch.bpm;
			var sc = (60000.0 / Math.max(1.0, ch.bpm)) / Math.max(1.0, ch.stepsPerBeat);
			var dSteps = (posMs - ch.songTime) / sc;
			curStepFloat = ch.stepTime + dSteps;
			curBeatFloat = ch.beatTime + dSteps / ch.stepsPerBeat;
			curMeasureFloat = ch.measureTime + (dSteps / ch.stepsPerBeat) / ch.beatsPerMeasure;
		}
	}

	public static function getStepsInBeats(?beats:Float = 1.0, ?step:Float):Float {
		return beats * stepsPerBeat;
	}

	public static function getBeatsInSteps(?steps:Float = 1.0):Float {
		return steps / (stepsPerBeat > 0 ? stepsPerBeat : 4.0);
	}

	public static function getMeasuresInTime(?measures:Float = 1.0, ?changeIdx:Int = 0):Float {
		var bpmFactor:Float = beatsPerMeasure > 0 ? beatsPerMeasure : 4.0;
		return measures * bpmFactor * crochet;
	}

	public static function getStepsInTime(?steps:Float = 1.0, ?changeIdx:Int = 0):Float {
		return steps * stepCrochet;
	}

	public static function getBeatsInTime(?beats:Float = 1.0, ?changeIdx:Int = 0):Float {
		return beats * crochet;
	}

	public static function getTimeInBeats(?time:Float = 0.0, ?changeIdx:Int = 0):Float {
		return time / (crochet > 0 ? crochet : 500.0);
	}

	public static function getTimeInSteps(?time:Float = 0.0, ?changeIdx:Int = 0):Float {
		return time / (stepCrochet > 0 ? stepCrochet : 125.0);
	}

	public static function getTimeInMeasures(?time:Float = 0.0, ?changeIdx:Int = 0):Float {
		var bpmFactor:Float = beatsPerMeasure > 0 ? beatsPerMeasure : 4.0;
		var measMs:Float = bpmFactor * (crochet > 0 ? crochet : 500.0);
		return time / (measMs > 0 ? measMs : 2000.0);
	}
}

class CneScriptEvent {
	public var cancelled:Bool = false;
	public var __continue:Bool = true;
	public function new() {}
	public inline function cancel(?c:Bool = true) { cancelled = c; }
	public inline function preventDefault() { cancelled = true; }
	public inline function stopPropagation() { __continue = false; }
	public function toString():String return Type.getClassName(Type.getClass(this));
}

class CneNoteHitEvent extends CneScriptEvent {
	public var note:CneNote;
	public var character:CneCharacter;
	public var characters:Array<CneCharacter>;
	public var player:Bool;
	public var direction:Int;
	public var strumID:Int;
	public var noteType:String;
	public var animSuffix:String = "";
	public var score:Int = 350;
	public var accuracy:Float = 1.0;
	public var healthGain:Float = 0.023;
	public var misses:Int = 0;
	public var rating:String = "sick";
	public var ratingScale:Float = 0.7;
	public var numScale:Float = 0.5;
	public var ratingPrefix:String = "game/score/";
	public var ratingPostfix:String = "";
	public var ratingSuffix(get, set):String;
	@:keep function get_ratingSuffix():String return ratingPostfix;
	@:keep function set_ratingSuffix(v:String):String return ratingPostfix = (v != null ? v : "");
	public var ratingAntialiasing:Bool = true;
	public var numAntialiasing:Bool = true;
	public var showRating:Bool = true;
	public var showCombo:Bool = true;
	public var showSplash:Bool = true;
	public var countAsCombo:Bool = true;
	public var preventVocalsUnmute:Bool = false;
	public var unmuteVocals(get, set):Bool;
	@:keep function get_unmuteVocals():Bool return !preventVocalsUnmute;
	@:keep function set_unmuteVocals(v:Bool):Bool { preventVocalsUnmute = !v; return v; }
	public var clipSustain:Bool = true;
	public var autoHitLastSustain:Bool = true;
	public var healthIcon:CneHealthIcon = null;
	public var charsComboAnim:Bool = true;
	public var enableCamZooming:Bool = true;
	public var enableSustainNoteHitting:Bool = true;
	public var countScore:Bool = true;
	public var animCancelled:Bool = false;
	public var deleteNote:Bool = true;
	public var forceAnim:Bool = true;
	public var strumGlowCancelled:Bool = false;
	public var isSustainNote(get, never):Bool;
	@:keep function get_isSustainNote():Bool return note != null && note.isSustainNote;

	// aliases used by CNE mods such as StarryGameUi (event.displayRating = event.displayCombo = false;)
	public var displayRating(get, set):Bool;
	@:keep function get_displayRating():Bool return showRating;
	@:keep function set_displayRating(v:Bool):Bool return showRating = v;

	public var displayCombo(get, set):Bool;
	@:keep function get_displayCombo():Bool return showCombo;
	@:keep function set_displayCombo(v:Bool):Bool return showCombo = v;

	public inline function cancelAnim() { animCancelled = true; }
	public inline function cancelStrumGlow() { strumGlowCancelled = true; }

	public function new(note:CneNote, character:CneCharacter, characters:Array<CneCharacter>, player:Bool, direction:Int, strumID:Int) {
		super();
		this.note = note;
		this.character = character;
		this.characters = characters;
		this.player = player;
		this.direction = direction;
		this.strumID = strumID;
		this.noteType = (note != null) ? note.noteType : null;
	}
}

class CneNoteMissEvent extends CneScriptEvent {
	public var note:CneNote;
	public var character:CneCharacter;
	public var characters:Array<CneCharacter>;
	public var direction:Int;
	public var strumID:Int;
	public var playerID:Int = 0;
	public var noteType:String;
	public var animSuffix:String = "miss";
	public var score:Int = -10;
	public var misses:Int = 1;
	public var accuracy:Float = 0.0;
	public var healthGain:Float = -0.0475;
	public var missVolume:Float = 0.2;
	public var missSound:String = "missnote";
	public var playMissSound:Bool = true;
	public var resetCombo:Bool = true;
	public var muteVocals:Bool = true;
	public var stunned:Bool = false;
	public var gfSad:Bool = true;
	public var gfSadAnim:String = "sad";
	public var forceGfAnim:Bool = true;
	public var forceAnim:Bool = true;
	public var animCancelled:Bool = false;
	public var cancelStun:Bool = false;
	public var deleteNote:Bool = true;
	public var ghostMiss:Bool = false;

	public inline function cancelAnim() { animCancelled = true; }

	public function new(note:CneNote, character:CneCharacter, characters:Array<CneCharacter>, direction:Int, strumID:Int, ghostMiss:Bool = false) {
		super();
		this.note = note;
		this.character = character;
		this.characters = characters;
		this.direction = direction;
		this.strumID = strumID;
		this.ghostMiss = ghostMiss;
		this.noteType = (note != null) ? note.noteType : null;
	}
}

class CneBopZoomEvent extends CneScriptEvent {
	public var camGameZoom:Float;
	public var camHudZoom:Float;
	public function new(camGameZoom:Float = 0.015, camHudZoom:Float = 0.03) {
		super();
		this.camGameZoom = camGameZoom;
		this.camHudZoom = camHudZoom;
	}
}

class CneNoteUpdateEvent extends CneScriptEvent {
	public var note:CneNote;
	public var elapsed:Float;
	public var strum:CneStrum;
	public var cancelPositionUpdate:Bool = false;
	public function new(note:CneNote, elapsed:Float, strum:CneStrum) {
		super();
		this.note = note;
		this.elapsed = elapsed;
		this.strum = strum;
	}
}

class CnePauseGameEvent extends CneScriptEvent {
	public var excludeList:Array<String> = [];
	public var allowGitaroo:Bool = false;
	public function new() {
		super();
	}
}

class CneNoteCreationEvent extends CneScriptEvent {
	public var note:CneNote;
	public var strumID:Int;
	public var strumLineID:Int = 0;
	public var strumLine:CneStrumLine = null;
	public var noteType:String;
	public var noteTypeID:Int;
	public var noteSprite:String;
	public var noteScale:Float;
	public var mustHit:Bool;
	public var cancelSpriteLoading:Bool = false;
	public function new(note:CneNote, strumID:Int, noteType:String, noteTypeID:Int, noteSprite:String, noteScale:Float, mustHit:Bool) {
		super();
		this.note = note;
		this.strumID = strumID;
		this.strumLine = (note != null) ? note.strumLine : null;
		this.strumLineID = (this.strumLine != null) ? this.strumLine.ID : 0;
		this.noteType = noteType;
		this.noteTypeID = noteTypeID;
		this.noteSprite = noteSprite;
		this.noteScale = noteScale;
		this.mustHit = mustHit;
	}
}

class CneStrumCreationEvent extends CneScriptEvent {
	public var strum:CneStrum;
	public var player:Int;
	public var strumID:Int;
	public var animPrefix:String;
	public var sprite:String;
	public var __doAnimation:Bool = true;
	public function cancelAnimation() { __doAnimation = false; }
	public function preventAnimation() { cancelAnimation(); }
	public function new(?strum:CneStrum, player:Int = 0, strumID:Int = 0, ?sprite:String = "game/notes/default", ?animPrefix:String = "") {
		super();
		this.strum = strum;
		this.player = player;
		this.strumID = strumID;
		this.sprite = sprite;
		this.animPrefix = animPrefix;
	}
}

@:keep
class CneDirectionAnimEvent extends CneScriptEvent {
	public var animName:String;
	public var direction:Int;
	public var suffix:String;
	public var context:String;
	public var reversed:Bool;
	public var frame:Int;
	public var force:Null<Bool>;
	public function new(?animName:String = "", direction:Int = 0, ?suffix:String = "", ?context:String = "SING", reversed:Bool = false, frame:Int = 0, ?force:Null<Bool>) {
		super();
		this.animName = animName;
		this.direction = direction;
		this.suffix = suffix;
		this.context = context;
		this.reversed = reversed;
		this.frame = frame;
		this.force = force;
	}
}

@:keep
class CnePlayAnimEvent extends CneScriptEvent {
	public var animName:String;
	public var force:Null<Bool>;
	public var reverse:Bool;
	public var startingFrame:Int = 0;
	public var context:String;
	public function new(?animName:String = "", ?force:Null<Bool>, reverse:Bool = false, startingFrame:Int = 0, ?context:String = "NONE") {
		super();
		this.animName = animName;
		this.force = force;
		this.reverse = reverse;
		this.startingFrame = startingFrame;
		this.context = context;
	}
}

@:keep
class CnePlayAnimContextHelper {
	public static var NONE(get, never):String;
	static inline function get_NONE():String return "NONE";
	public static var SING(get, never):String;
	static inline function get_SING():String return "SING";
	public static var DANCE(get, never):String;
	static inline function get_DANCE():String return "DANCE";
	public static var MISS(get, never):String;
	static inline function get_MISS():String return "MISS";
	public static var LOCK(get, never):String;
	static inline function get_LOCK():String return "LOCK";
}

@:keep
class CneEventManager {
	public static var eventCache:Map<String, Dynamic> = new Map();
	static var _hooked:Bool = false;

	public static function get(cl:Dynamic):Dynamic {
		if (cl == null) return null;
		var key:String = Std.isOfType(cl, String) ? cast cl : Type.getClassName(cl);
		if (key == null) key = Std.string(cl);
		var ev = eventCache.get(key);
		if (ev == null) {
			try { ev = Type.createInstance(cl, []); } catch (_:Dynamic) { ev = new CneScriptEvent(); }
			eventCache.set(key, ev);
		}
		return ev;
	}

	public static function reset() {
		eventCache.clear();
	}

	public static function init() {
		if (_hooked) return;
		_hooked = true;
		FlxG.signals.preStateCreate.add(function(_) reset());
	}
}

@:keep
class CneFreeplaySonglist {
	public var songs:Array<CneChartMetaData> = [];
	public static var EXCLUDE_SUBFOLDERS:Array<String> = ['charts', 'scripts', 'song'];

	public function new() {}

	public static function isSubSongDirectory(subs:Array<String>):Bool {
		if (subs == null) return true;
		for (i in EXCLUDE_SUBFOLDERS) {
			if (subs.contains(i.toLowerCase())) return false;
		}
		return true;
	}

	public function getSongsFromSource(?source:CneAssetSource, useTxt:Bool = true, ?startDir:String = 'songs/', ?flatten:Bool = true):Bool {
		var src:CneAssetSource = (source != null) ? source : CneAssetSource.BOTH;
		var dir:String = (startDir != null && startDir.length > 0) ? startDir : 'songs/';
		if (!dir.endsWith('/')) dir += '/';
		var totalSongsFound:Array<String> = [];
		if (useTxt) {
			for (txtRel in ['data/config/freeplaySonglist.txt', 'data/freeplaySonglist.txt']) {
				if (CneAssets.exists(txtRel)) {
					for (line in CneCoolUtil.coolTextFile(txtRel)) {
						var s = (line != null) ? line.trim() : '';
						if (s.length > 0 && !s.startsWith('#') && totalSongsFound.indexOf(s) == -1)
							totalSongsFound.push(s);
					}
					if (totalSongsFound.length > 0) break;
				}
			}
		}
		if (totalSongsFound.length == 0) {
			var songDirs = CnePaths.getFolderDirectories(dir, false, src);
			function scanForSongs(a:Array<String>, curDir:String) {
				if (a == null) return;
				for (name in a) {
					if (name == null || name.length == 0) continue;
					var subs = CnePaths.getFolderDirectories(curDir + name + '/', false, src);
					var lowerSubs = [for (sub in subs) sub != null ? sub.toLowerCase() : ''];
					if (isSubSongDirectory(lowerSubs) && lowerSubs.length > 0) {
						if (flatten) scanForSongs(subs, curDir + name + '/');
						else totalSongsFound.push(name.trim() + '/');
					} else {
						var clean = name.trim();
						if (totalSongsFound.indexOf(clean) == -1) totalSongsFound.push(clean);
					}
				}
			}
			scanForSongs(songDirs, dir);
		}
		if (totalSongsFound.length > 0) {
			var prefix = dir.startsWith('songs/') ? dir.substr(6) : '';
			for (s in totalSongsFound) songs.push(CneChart.loadChartMeta(prefix + s));
			return false;
		}
		return true;
	}

	public static function get(useTxt:Bool = true, ?startDir:String = 'songs/', ?flatten:Bool = true):CneFreeplaySonglist {
		var songList = new CneFreeplaySonglist();
		songList.getSongsFromSource(CneAssetSource.MODS, useTxt, startDir, flatten);
		return songList;
	}
}

@:keep
class CneXmlAccessHelper {
	public static function create(x:Xml):Access return (x != null) ? new Access(x) : null;
}

@:keep
class CneControlHelper {
	public static var UP:String = "UP";
	public static var LEFT:String = "LEFT";
	public static var RIGHT:String = "RIGHT";
	public static var DOWN:String = "DOWN";
	public static var NOTE_UP:String = "NOTE_UP";
	public static var NOTE_LEFT:String = "NOTE_LEFT";
	public static var NOTE_RIGHT:String = "NOTE_RIGHT";
	public static var NOTE_DOWN:String = "NOTE_DOWN";
	public static var RESET:String = "RESET";
	public static var ACCEPT:String = "ACCEPT";
	public static var BACK:String = "BACK";
	public static var PAUSE:String = "PAUSE";
	public static var CHANGE_MODE:String = "CHANGE_MODE";
	public static var SWITCHMOD:String = "SWITCHMOD";
	public static var FPS_COUNTER:String = "FPS_COUNTER";
	public static var FULLSCREEN:String = "FULLSCREEN";
	public static var DEV_ACCESS:String = "DEV_ACCESS";
	public static var DEV_CONSOLE:String = "DEV_CONSOLE";
	public static var DEV_RELOAD:String = "DEV_RELOAD";
	public static var DEV_INSPECTOR:String = "DEV_INSPECTOR";
}

@:keep
class CneFlxButton extends CneSprite {
	public var label:FlxText = null;
	public var onUp:{callback:Void->Void} = {callback: null};
	public var onDown:{callback:Void->Void} = {callback: null};
	public var onOver:{callback:Void->Void} = {callback: null};
	public var onOut:{callback:Void->Void} = {callback: null};
	public var status:Int = 0;
	public var text(get, set):String;
	var _wasOver:Bool = false;

	public function new(x:Float = 0, y:Float = 0, ?text:String, ?onClick:Void->Void) {
		super(x, y);
		this.onUp = {callback: onClick};
		this.onDown = {callback: null};
		this.onOver = {callback: null};
		this.onOut = {callback: null};
		if (text != null && text.length > 0) {
			label = new FlxText(x, y, 0, text, 12);
			label.alignment = CENTER;
		}
	}

	function get_text():String return (label != null) ? label.text : "";
	function set_text(v:String):String {
		if (label == null) {
			label = new FlxText(x, y, 0, v != null ? v : "", 12);
			label.alignment = CENTER;
		} else {
			label.text = (v != null) ? v : "";
		}
		return label.text;
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (label != null) {
			label.x = x + (width - label.width) * 0.5;
			label.y = y + (height - label.height) * 0.5;
		}
		#if FLX_MOUSE
		if (active && visible && FlxG.mouse != null) {
			var cam = (cameras != null && cameras.length > 0) ? cameras[0] : camera;
			var over = FlxG.mouse.overlaps(this, cam);
			if (over && !_wasOver) {
				status = 1;
				if (onOver.callback != null) onOver.callback();
			} else if (!over && _wasOver) {
				status = 0;
				if (onOut.callback != null) onOut.callback();
			}
			_wasOver = over;
			if (over && FlxG.mouse.justPressed) {
				status = 2;
				if (onDown.callback != null) onDown.callback();
			} else if (over && FlxG.mouse.justReleased) {
				status = 1;
				if (onUp.callback != null) onUp.callback();
			}
		}
		#end
	}

	override public function draw() {
		super.draw();
		if (label != null && label.visible) {
			label.cameras = cameras;
			label.draw();
		}
	}

	override public function destroy() {
		if (label != null) { label.destroy(); label = null; }
		super.destroy();
	}
}

class CneEventGameEvent extends CneScriptEvent {
	public var event:CneChartEvent;
	public function new(ev:CneChartEvent) { super(); this.event = ev; }
}

class CneAmountEvent extends CneScriptEvent {
	public var amount:Float;
	public function new(amount:Float = 0.0) { super(); this.amount = amount; }
}

class CneCountdownEvent extends CneScriptEvent {
	public var swagCounter:Int;
	public var spritePath:String;
	public var soundPath:String;
	public var scale:Float = 0.6;
	public var antialiasing:Bool = true;
	public var volume:Float = 1.0;
	public var cancelledSounds:Bool = false;
	public var sprite:FlxSprite = null;
	public var sound:FlxSound = null;
	public var spriteTween:FlxTween = null;
	public function new(swagCounter:Int, spritePath:String, soundPath:String) {
		super();
		this.swagCounter = swagCounter;
		this.spritePath = spritePath;
		this.soundPath = soundPath;
	}
}

class CneDanceEvent extends CneScriptEvent {
	public var force:Bool;
	public function new(force:Bool = false) { super(); this.force = force; }
}

class CneCameraMoveEvent extends CneScriptEvent {
	public var position:FlxPoint;
	public var strumLine:CneStrumLine;
	public var force:Bool;
	public function new(position:FlxPoint, strumLine:CneStrumLine, force:Bool = false) {
		super();
		this.position = position;
		this.strumLine = strumLine;
		this.force = force;
	}
}

class CneSimpleNoteEvent extends CneScriptEvent {
	public var note:CneNote;
	public function new(note:CneNote) {
		super();
		this.note = note;
	}
}

class CneRatingManager {
	public static var defaultRatings:Array<CneRatingData> = [
		{name: "sick", window: 45, score: 350, accuracy: 1.0, health: 0.023, splash: true, color: 0xFF64E6FA, miss: false},
		{name: "good", window: 90, score: 200, accuracy: 0.75, health: 0.015, splash: false, color: 0xFF6AF05A, miss: false},
		{name: "bad",  window: 135, score: 100, accuracy: 0.45, health: 0.005, splash: false, color: 0xFFF59A3D, miss: false},
		{name: "shit", window: 166, score: 50, accuracy: 0.15, health: -0.02, splash: false, color: 0xFFD93F3F, miss: false}
	];

	public var ratingsData:Array<CneRatingData>;
	public function new(?custom:Array<CneRatingData>) {
		ratingsData = (custom != null) ? custom : [for (r in defaultRatings) Reflect.copy(r)];
	}

	public function judgeNote(noteDiffMs:Float):CneRatingData {
		var absMs = Math.abs(noteDiffMs);
		for (r in ratingsData) {
			if (absMs <= r.window) return r;
		}
		return ratingsData[ratingsData.length - 1];
	}
}

class CneChart {
	public static var lastLoadError:String = null;

	public static function addNoteType(chart:CneChartData, name:String):Int {
		if (chart == null || name == null || name.length == 0 || name == 'default') return 0;
		if (chart.noteTypes == null) chart.noteTypes = [];
		var idx = chart.noteTypes.indexOf(name);
		if (idx >= 0) return idx + 1;
		chart.noteTypes.push(name);
		return chart.noteTypes.length;
	}

	public static function loadChartPos(song:String, difficulty:String = 'normal', ?variation:String):CneChartData {
		lastLoadError = null;
		var cleanSong:String = (song != null) ? song : '';
		var diffLow:String = (difficulty != null && difficulty.trim().length > 0) ? difficulty.trim().toLowerCase() : 'normal';
		var meta:CneChartMetaData = loadChartMeta(cleanSong, diffLow, variation);
		var chartPath:String = CnePaths.chart(cleanSong, diffLow, variation);
		if (!CneAssets.exists(chartPath) && variation != null && variation.length > 0) {
			chartPath = CnePaths.chart(cleanSong, diffLow, null);
		}
		var availCharts:Array<String> = [];
		if (!CneAssets.exists(chartPath)) {
			// fallback to matching chart file in songs/<song>/charts/, then default/first available difficulty
			var sub = (variation != null && variation.length > 0) ? 'songs/' + cleanSong + '/charts/' + variation : 'songs/' + cleanSong + '/charts';
			var avail:Array<String> = [];
			for (f in CnePaths.getFolderContent(sub, true)) {
				if (!f.toLowerCase().endsWith('.json')) continue;
				avail.push(f);
				availCharts.push(f);
				if (f.toLowerCase().endsWith('/' + diffLow + '.json') || f.toLowerCase().endsWith('/' + diffLow.replace(' ', '-') + '.json')) {
					chartPath = f;
					break;
				}
			}
			if (!CneAssets.exists(chartPath) && avail.length > 0) {
				var pick:String = null;
				var prefs:Array<String> = [];
				if (meta != null && meta.difficulties != null) {
					for (d in meta.difficulties) {
						if (d == null) continue;
						var dl = Std.string(d).trim().toLowerCase();
						if (dl.length > 0) prefs.push(dl + '.json');
					}
				}
				for (def in ['hard.json', 'normal.json'])
					if (!prefs.contains(def)) prefs.push(def);
				for (pref in prefs) {
					for (a in avail) if (a.toLowerCase().endsWith('/' + pref)) { pick = a; break; }
					if (pick != null) break;
				}
				chartPath = (pick != null) ? pick : avail[0];
			}
		}

		var existsFinal = CneAssets.exists(chartPath);
		var rawText:String = existsFinal ? CneAssets.getText(chartPath) : null;
		if (rawText != null) rawText = backend.CoolUtil.stripBom(rawText);
		var parsed:Dynamic = null;
		var parseErr:Dynamic = null;
		if (rawText != null && rawText.trim().length > 0) {
			try { parsed = Json.parse(rawText); } catch (e:Dynamic) { parsed = null; parseErr = e; }
		}
		if (!existsFinal)
			lastLoadError = 'Chart file not found: $chartPath (avail=[' + availCharts.join(', ') + '])';
		else if (rawText == null || rawText.trim().length == 0)
			lastLoadError = 'Chart file empty or unreadable: $chartPath (resolved=' + CneAssets.getPath(chartPath) + ')';
		else if (parsed == null)
			lastLoadError = 'Invalid JSON in $chartPath: $parseErr';

		var chart:CneChartData = {
			strumLines: [],
			events: [],
			meta: meta,
			codenameChart: true,
			stage: "stage",
			scrollSpeed: 2.0,
			noteTypes: [],
			fromMods: true,
			extra: {}
		};

		if (parsed != null) {
			if (parsed.codenameChart == true || parsed.strumLines != null) {
				chart.codenameChart = true;
				if (parsed.stage != null) chart.stage = Std.string(parsed.stage);
				if (parsed.scrollSpeed != null) chart.scrollSpeed = Std.parseFloat(Std.string(parsed.scrollSpeed));
				if (Math.isNaN(chart.scrollSpeed) || chart.scrollSpeed <= 0) chart.scrollSpeed = 2.0;
				if (Std.isOfType(parsed.noteTypes, Array)) chart.noteTypes = cast parsed.noteTypes;
				if (parsed.extra != null) chart.extra = parsed.extra;

				if (Std.isOfType(parsed.strumLines, Array)) {
					var rawSLs:Array<Dynamic> = cast parsed.strumLines;
					for (sl in rawSLs) {
						if (sl == null) continue;
						var chars:Array<String> = [];
						if (Std.isOfType(sl.characters, Array)) {
							for (ch in (cast sl.characters : Array<Dynamic>))
								if (ch != null) chars.push(Std.string(ch));
						}
						var notesArr:Array<CneChartNote> = [];
						if (Std.isOfType(sl.notes, Array)) {
							for (n in (cast sl.notes : Array<Dynamic>)) {
								if (n == null) continue;
								var t:Float = (n.time != null) ? (n.time * 1.0) : 0.0;
								var nid:Int = (n.id != null) ? Std.int(n.id) : 0;
								var ntype:Int = (n.type != null) ? Std.int(n.type) : 0;
								var slen:Float = (n.sLen != null) ? (n.sLen * 1.0) : 0.0;
								notesArr.push({time: t, id: nid, type: ntype, sLen: slen});
							}
						}
						notesArr.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
						var slType:Int = (sl.type != null) ? Std.int(sl.type) : 0;
						chart.strumLines.push({
							characters: chars,
							type: slType,
							notes: notesArr,
							position: (sl.position != null) ? Std.string(sl.position) : (slType == 0 ? 'dad' : (slType == 1 ? 'boyfriend' : 'girlfriend')),
							visible: sl.visible,
							strumPos: Std.isOfType(sl.strumPos, Array) ? cast sl.strumPos : null,
							strumScale: (sl.strumScale != null) ? Std.parseFloat(Std.string(sl.strumScale)) : null,
							strumSpacing: (sl.strumSpacing != null) ? Std.parseFloat(Std.string(sl.strumSpacing)) : null,
							strumLinePos: (sl.strumLinePos != null) ? Std.parseFloat(Std.string(sl.strumLinePos)) : null,
							scrollSpeed: (sl.scrollSpeed != null) ? Std.parseFloat(Std.string(sl.scrollSpeed)) : null,
							vocalsSuffix: (sl.vocalsSuffix != null) ? Std.string(sl.vocalsSuffix) : "",
							keyCount: (sl.keyCount != null) ? Std.int(sl.keyCount) : null,
							usesChartscrollSpeed: sl.usesChartscrollSpeed
						});
					}
				}
				if (Std.isOfType(parsed.events, Array)) {
					for (ev in (cast parsed.events : Array<Dynamic>)) {
						if (ev == null) continue;
						var evName:String = (ev.name != null) ? Std.string(ev.name) : '';
						if (evName.length == 0 && ev.type != null) {
							evName = switch (Std.int(ev.type)) {
								case -1: 'HScript Call';
								case 1: 'Camera Movement';
								case 2: 'BPM Change';
								case 3: 'Alt Animation Toggle';
								default: '';
							};
						}
						chart.events.push({
							name: evName,
							time: (ev.time != null) ? (ev.time * 1.0) : 0.0,
							params: Std.isOfType(ev.params, Array) ? cast ev.params : []
						});
					}
				}
			} else if (parsed.song != null) {
				// psych-style JSON placed inside a CNE mod folder
				var songObj:Dynamic = parsed.song;
				if (songObj.bpm != null && (meta.bpm == null || meta.bpm <= 0)) meta.bpm = Std.parseFloat(Std.string(songObj.bpm));
				if (songObj.stage != null) chart.stage = Std.string(songObj.stage);
				if (songObj.speed != null) chart.scrollSpeed = Std.parseFloat(Std.string(songObj.speed));
				var oppChars:Array<String> = [songObj.player2 != null ? Std.string(songObj.player2) : 'dad'];
				var plrChars:Array<String> = [songObj.player1 != null ? Std.string(songObj.player1) : 'bf'];
				var gfChars:Array<String> = [songObj.gfVersion != null ? Std.string(songObj.gfVersion) : 'gf'];
				var oppNotes:Array<CneChartNote> = [];
				var plrNotes:Array<CneChartNote> = [];
				var kCount:Int = (songObj.keyCount != null && Std.int(songObj.keyCount) > 0) ? Std.int(songObj.keyCount) : 4;
				if (Std.isOfType(songObj.notes, Array)) {
					var lastMustHit:Null<Bool> = null;
					var secTime = 0.0;
					var curBpm:Float = (meta.bpm != null && meta.bpm > 0) ? meta.bpm : 100.0;
					for (sec in (cast songObj.notes : Array<Dynamic>)) {
						if (sec == null) continue;
						var mustHit = (sec.mustHitSection == true);
						if (lastMustHit == null || lastMustHit != mustHit) {
							chart.events.push({name: 'Camera Movement', time: secTime, params: [mustHit ? 1 : 0]});
							lastMustHit = mustHit;
						}
						if (Std.isOfType(sec.sectionNotes, Array)) {
							for (sn in (cast sec.sectionNotes : Array<Dynamic>)) {
								if (!Std.isOfType(sn, Array) || sn.length < 3) continue;
								var t = sn[0] * 1.0;
								var rawD = Std.int(sn[1]);
								var sus = sn[2] * 1.0;
								var isPlrSide:Bool = mustHit ? (rawD < kCount) : (rawD >= kCount);
								var id:Int = rawD % kCount;
								var noteObj:CneChartNote = {time: t, id: id, type: 0, sLen: sus};
								if (isPlrSide) plrNotes.push(noteObj); else oppNotes.push(noteObj);
							}
						}
						if (sec.changeBPM == true && sec.bpm != null && sec.bpm > 0) curBpm = sec.bpm * 1.0;
						var beats:Float = (sec.sectionBeats != null) ? sec.sectionBeats * 1.0 : 4.0;
						secTime += beats * (60000.0 / curBpm);
					}
				}
				chart.strumLines.push({characters: oppChars, type: 0, notes: oppNotes, position: 'dad'});
				chart.strumLines.push({characters: plrChars, type: 1, notes: plrNotes, position: 'boyfriend'});
				chart.strumLines.push({characters: gfChars, type: 2, notes: [], position: 'girlfriend', visible: false});
			}
		}

		var eventJsonPaths:Array<String> = [];
		if (variation != null && variation.length > 0)
			eventJsonPaths.push('songs/' + cleanSong + '/events-' + variation + '.json');
		eventJsonPaths.push('songs/' + cleanSong + '/events-' + diffLow + '.json');
		eventJsonPaths.push('songs/' + cleanSong + '/events.json');
		for (ep in eventJsonPaths) {
			if (!CneAssets.exists(ep)) continue;
			var evRaw = CneAssets.getText(ep);
			if (evRaw == null || evRaw.trim().length == 0) continue;
			try {
				var evDoc:Dynamic = Json.parse(evRaw);
				var evArr:Array<Dynamic> = (evDoc != null && Std.isOfType(evDoc.events, Array)) ? cast evDoc.events : (Std.isOfType(evDoc, Array) ? cast evDoc : null);
				if (evArr != null) {
					for (ev in evArr) {
						if (ev == null) continue;
						var evName:String = (ev.name != null) ? Std.string(ev.name) : '';
						if (evName.length == 0 && ev.type != null) {
							evName = switch (Std.int(ev.type)) {
								case -1: 'HScript Call';
								case 1: 'Camera Movement';
								case 2: 'BPM Change';
								case 3: 'Alt Animation Toggle';
								default: '';
							};
						}
						chart.events.push({
							name: evName,
							time: (ev.time != null) ? (ev.time * 1.0) : 0.0,
							params: Std.isOfType(ev.params, Array) ? cast ev.params : []
						});
					}
				}
			} catch (_:Dynamic) {}
			break;
		}
		if (chart.events.length > 1)
			chart.events.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		if (parsed != null && chart.strumLines.length == 0 && lastLoadError == null)
			lastLoadError = 'Parsed $chartPath but strumLines is empty (keys=' + Reflect.fields(parsed).join(',') + ')';

		if (meta.bpm == null || meta.bpm <= 0 || Math.isNaN(meta.bpm)) meta.bpm = 100.0;
		return chart;
	}

	public static function loadChartMeta(song:String, ?diff:String = 'normal', ?variation:String):CneChartMetaData {
		var cleanSong:String = (song != null) ? song : '';
		var diffLow:String = (diff != null && diff.trim().length > 0) ? diff.trim().toLowerCase() : 'normal';
		var metaPaths:Array<String> = [];
		if (variation != null && variation.length > 0) {
			metaPaths.push('songs/' + cleanSong + '/meta-' + variation + '.json');
		}
		metaPaths.push('songs/' + cleanSong + '/meta-' + diffLow + '.json');
		metaPaths.push('songs/' + cleanSong + '/meta.json');

		var meta:CneChartMetaData = {
			name: cleanSong,
			displayName: cleanSong,
			bpm: 100.0,
			beatsPerMeasure: 4.0,
			stepsPerBeat: 4.0,
			needsVoices: true,
			parsedNeedsVoices: true,
			color: 0xFFFFFFFF,
			parsedColor: 0xFFFFFFFF,
			icon: 'face',
			difficulties: ['easy', 'normal', 'hard'],
			coopAllowed: true,
			opponentModeAllowed: true,
			variant: variation,
			customValues: {}
		};

		for (mp in metaPaths) {
			if (!CneAssets.exists(mp)) continue;
			var raw = CneAssets.getText(mp);
			if (raw == null || raw.trim().length == 0) continue;
			try {
				var d:Dynamic = Json.parse(raw);
				if (d == null) continue;
				if (d.name != null) meta.name = Std.string(d.name);
				if (d.displayName != null) meta.displayName = Std.string(d.displayName);
				if (d.bpm != null) meta.bpm = Std.parseFloat(Std.string(d.bpm));
				if (d.beatsPerMeasure != null) meta.beatsPerMeasure = Std.parseFloat(Std.string(d.beatsPerMeasure));
				if (d.stepsPerBeat != null) meta.stepsPerBeat = Std.parseFloat(Std.string(d.stepsPerBeat));
				if (d.needsVoices != null) { meta.needsVoices = (d.needsVoices == true); meta.parsedNeedsVoices = meta.needsVoices; }
				if (d.icon != null) meta.icon = Std.string(d.icon);
				if (d.color != null) {
					meta.color = d.color;
					var parsedC = CNECompact.parseColorDynamic(d.color, 0xFFFFFFFF);
					meta.parsedColor = parsedC;
				}
				if (Std.isOfType(d.difficulties, Array)) {
					meta.difficulties = [for (x in (cast d.difficulties : Array<Dynamic>)) if (x != null) Std.string(x)];
				}
				if (d.coopAllowed != null) meta.coopAllowed = (d.coopAllowed == true);
				if (d.opponentModeAllowed != null) meta.opponentModeAllowed = (d.opponentModeAllowed == true);
				if (d.instSound != null) meta.instSound = Std.string(d.instSound);
				if (d.instSuffix != null) meta.instSuffix = Std.string(d.instSuffix);
				if (d.vocalsPrefix != null) meta.vocalsPrefix = Std.string(d.vocalsPrefix);
				if (d.vocalsSuffix != null) meta.vocalsSuffix = Std.string(d.vocalsSuffix);
				if (d.customValues != null) meta.customValues = d.customValues;
				break;
			} catch (_:Dynamic) {}
		}
		return meta;
	}
}

// CNE hscript parser & scripted classes

class CneParser extends Parser {
	public function new() {
		super();
		allowJSON = true;
		allowTypes = true;
		allowMetadata = true;
		populateDefaultDefines();
	}

	public function populateDefaultDefines() {
		// Only set active defines: hscript-iris Parser.evalPreproCond checks `preprocValue(id) != null`,
		// so storing `false` would falsely evaluate inline `#if mobile ... #end` as true on desktop.
		preprocesorValues.set('haxe4', true);
		preprocesorValues.set('haxe', true);
		#if sys preprocesorValues.set('sys', true); #end
		#if cpp preprocesorValues.set('cpp', true); #end
		#if windows preprocesorValues.set('windows', true); #end
		#if linux preprocesorValues.set('linux', true); #end
		#if macos preprocesorValues.set('mac', true); #end
		#if desktop preprocesorValues.set('desktop', true); #end
		#if android preprocesorValues.set('android', true); #end
		#if mobile preprocesorValues.set('mobile', true); #end
		preprocesorValues.set('MOD_SUPPORT', true);
		preprocesorValues.set('GLOBAL_SCRIPT', true);
		preprocesorValues.set('CUSTOM_CLASSES', true);
		#if VIDEOS_ALLOWED preprocesorValues.set('VIDEO_CUTSCENES', true); #end
		preprocesorValues.set('SoftcodedStates', true);
		preprocesorValues.set('CODENAME_ENGINE', true);
		preprocesorValues.set('CNE_COMPACT', true);
		preprocesorValues.set('ULI_ENGINE', true);
	}
}

class CneBackdrop extends flixel.addons.display.FlxBackdrop {
	public function new(?graphic:flixel.system.FlxAssets.FlxGraphicAsset, repeatAxes = flixel.util.FlxAxes.XY, spacingX = 0.0, spacingY = 0.0) {
		var resolved:flixel.system.FlxAssets.FlxGraphicAsset = graphic;
		if (graphic != null && Std.isOfType(graphic, String)) {
			var g = CnePaths.getGraphic(cast graphic, true);
			if (g != null) resolved = g;
		}
		super(resolved, repeatAxes, spacingX, spacingY);
	}

	override public function loadGraphic(graphic:flixel.system.FlxAssets.FlxGraphicAsset, animated = false, frameWidth = 0, frameHeight = 0, unique = false, ?key:String):FlxSprite {
		var resolved:flixel.system.FlxAssets.FlxGraphicAsset = graphic;
		if (graphic != null && Std.isOfType(graphic, String)) {
			var g = CnePaths.getGraphic(cast graphic, true);
			if (g != null) resolved = g;
		}
		return super.loadGraphic(resolved, animated, frameWidth, frameHeight, unique, key);
	}
}

class CneHScriptClassAlias {
	static var classMap:Map<String, Dynamic> = null;

	public static function getMap():Map<String, Dynamic> {
		if (classMap != null) return classMap;
		classMap = [
			// core Haxe / Flixel / OpenFL
			'Std' => Std,
			'Math' => Math,
			'StringTools' => CneStringTools,
			'Reflect' => CneReflectHelper,
			'Type' => CneTypeHelper,
			'Json' => CneJsonHelper,
			'haxe.Json' => CneJsonHelper,
			'Xml' => Xml,
			'Date' => Date,
			'DateTools' => DateTools,
			'Lambda' => Lambda,
			'StringBuf' => StringBuf,
			'FlxG' => flixel.FlxG,
			'FlxSprite' => CneSprite,
			'FlxBasic' => flixel.FlxBasic,
			'FlxObject' => flixel.FlxObject,
			'FlxCamera' => flixel.FlxCamera,
			'FlxText' => flixel.text.FlxText,
			'FlxGroup' => flixel.group.FlxGroup,
			'FlxTypedGroup' => flixel.group.FlxGroup.FlxTypedGroup,
			'FlxSpriteGroup' => flixel.group.FlxSpriteGroup,
			'FlxTypedSpriteGroup' => flixel.group.FlxSpriteGroup,
			'FlxTiledSprite' => flixel.addons.display.FlxTiledSprite,
			'FlxTimer' => flixel.util.FlxTimer,
			'FlxTween' => flixel.tweens.FlxTween,
			'FlxEase' => flixel.tweens.FlxEase,
			'FlxMath' => flixel.math.FlxMath,
			'FlxPoint' => CneFlxPointHelper,
			'FlxRect' => flixel.math.FlxRect,
			'FlxSound' => flixel.sound.FlxSound,
			'FlxBar' => flixel.ui.FlxBar,
			'FlxStringUtil' => flixel.util.FlxStringUtil,
			'FlxSort' => flixel.util.FlxSort,
			'FlxSignal' => CneFlxSignalHelper,
			'FlxBackdrop' => CneBackdrop,
			'flixel.addons.display.FlxBackdrop' => CneBackdrop,
			'FlxSimplex' => flixel.addons.util.FlxSimplex,
			'flixel.addons.util.FlxSimplex' => flixel.addons.util.FlxSimplex,
			'Framerate' => CneFramerateStub,
			'funkin.backend.system.framerate.Framerate' => CneFramerateStub,
			'codename.backend.system.framerate.Framerate' => CneFramerateStub,
			'Charter' => CneCharterStub,
			'funkin.editors.charter.Charter' => CneCharterStub,
			'modchart.Manager' => CneModchartManager,
			'FlxRuntimeShader' => flixel.addons.display.FlxRuntimeShader,
			'FlxShader' => flixel.system.FlxAssets.FlxShader,
			'ShaderFilter' => openfl.filters.ShaderFilter,
			'BitmapFilter' => openfl.filters.BitmapFilter,
			'ColorMatrixFilter' => openfl.filters.ColorMatrixFilter,
			'BlurFilter' => openfl.filters.BlurFilter,
			'BitmapData' => openfl.display.BitmapData,
			'Lib' => openfl.Lib,
			'Timer' => CneScriptTimer,
			'haxe.Timer' => CneScriptTimer,
			'FlxColor' => CneFlxColorHelper,
			'FlxAxes' => CneFlxAxesHelper,
			'FlxTextBorderStyle' => CneFlxTextBorderHelper,
			'FlxTextAlign' => CneFlxTextAlignHelper,
			'BlendMode' => CneBlendModeHelper,
			'FlxTweenType' => CneFlxTweenTypeHelper,
			'FlxBarFillDirection' => CneFlxBarDirHelper,
			'FlxCameraFollowStyle' => CneFlxCamFollowHelper,
			'FlxKey' => CneFlxKeyHelper,
			'flixel.input.keyboard.FlxKey' => CneFlxKeyHelper,
			'FlxGamepadInputID' => CneFlxGamepadInputIDHelper,
			'flixel.input.gamepad.FlxGamepadInputID' => CneFlxGamepadInputIDHelper,
			'FlxButton' => CneFlxButton,
			'flixel.ui.FlxButton' => CneFlxButton,
			'Access' => CneXmlAccessHelper,
			'haxe.xml.Access' => CneXmlAccessHelper,
			'Control' => CneControlHelper,
			'Controls.Control' => CneControlHelper,
			'funkin.backend.system.Controls.Control' => CneControlHelper,
			'ModsFolderLibrary' => CneModsFolderLibrary,
			'funkin.backend.assets.ModsFolderLibrary' => CneModsFolderLibrary,
			'FreeplaySonglist' => CneFreeplaySonglist,
			'funkin.menus.FreeplayState.FreeplaySonglist' => CneFreeplaySonglist,
			'EventManager' => CneEventManager,
			'funkin.backend.scripting.EventManager' => CneEventManager,
			'StrumCreationEvent' => CneStrumCreationEvent,
			'funkin.backend.scripting.events.StrumCreationEvent' => CneStrumCreationEvent,
			'funkin.backend.scripting.events.note.StrumCreationEvent' => CneStrumCreationEvent,
			'DirectionAnimEvent' => CneDirectionAnimEvent,
			'funkin.backend.scripting.events.DirectionAnimEvent' => CneDirectionAnimEvent,
			'funkin.backend.scripting.events.character.DirectionAnimEvent' => CneDirectionAnimEvent,
			'PlayAnimEvent' => CnePlayAnimEvent,
			'funkin.backend.scripting.events.PlayAnimEvent' => CnePlayAnimEvent,
			'funkin.backend.scripting.events.sprite.PlayAnimEvent' => CnePlayAnimEvent,
			'PlayAnimContext' => CnePlayAnimContextHelper,
			'funkin.backend.scripting.events.PlayAnimContext' => CnePlayAnimContextHelper,
			'funkin.backend.scripting.events.sprite.PlayAnimContext' => CnePlayAnimContextHelper,

			// CNE engine classes -> CNECompact mappings
			'TitleState' => states.TitleState,
			'funkin.menus.TitleState' => states.TitleState,
			'codename.menus.TitleState' => states.TitleState,
			'MainMenuState' => states.MainMenuState,
			'funkin.menus.MainMenuState' => states.MainMenuState,
			'codename.menus.MainMenuState' => states.MainMenuState,
			'FreeplayState' => states.FreeplayState,
			'funkin.menus.FreeplayState' => states.FreeplayState,
			'codename.menus.FreeplayState' => states.FreeplayState,
			'StoryMenuState' => states.StoryMenuState,
			'funkin.menus.StoryMenuState' => states.StoryMenuState,
			'codename.menus.StoryMenuState' => states.StoryMenuState,
			'BetaWarningState' => CneDummyStateStub,
			'funkin.menus.BetaWarningState' => CneDummyStateStub,
			'codename.menus.BetaWarningState' => CneDummyStateStub,
			'OptionsMenu' => options.OptionsState,
			'funkin.options.OptionsMenu' => options.OptionsState,
			'codename.options.OptionsMenu' => options.OptionsState,
			'CreditsMain' => CneDummyStateStub,
			'funkin.menus.credits.CreditsMain' => CneDummyStateStub,
			'EditorPicker' => CneNoopSubState,
			'funkin.editors.EditorPicker' => CneNoopSubState,
			'ModSwitchMenu' => CneNoopSubState,
			'funkin.menus.ModSwitchMenu' => CneNoopSubState,
			'PlayState' => CnePlayStateProxy,
			'funkin.game.PlayState' => CnePlayStateProxy,
			'codename.game.PlayState' => CnePlayStateProxy,
			'GameOverSubstate' => CneGameOverProxy,
			'funkin.game.GameOverSubstate' => CneGameOverProxy,
			'codename.game.GameOverSubstate' => CneGameOverProxy,
			'PauseSubState' => CnePauseProxy,
			'funkin.menus.PauseSubState' => CnePauseProxy,
			'codename.menus.PauseSubState' => CnePauseProxy,
			'Character' => CneCharacter,
			'funkin.game.Character' => CneCharacter,
			'codename.game.Character' => CneCharacter,
			'Stage' => CneStage,
			'funkin.game.Stage' => CneStage,
			'codename.game.Stage' => CneStage,
			'StageCharPos' => CneStageCharPos,
			'funkin.game.StageCharPos' => CneStageCharPos,
			'WindowUtils' => CneWindowUtils,
			'funkin.backend.utils.WindowUtils' => CneWindowUtils,
			'Application' => lime.app.Application,
			'lime.app.Application' => lime.app.Application,
			'FlxVideo' => CneVideoSprite,
			'hxvlc.flixel.FlxVideo' => CneVideoSprite,
			'DiscordUtil' => CneDiscordUtil,
			'funkin.backend.utils.DiscordUtil' => CneDiscordUtil,
			'codename.backend.utils.DiscordUtil' => CneDiscordUtil,
			'FunkinSave' => CneFunkinSave,
			'funkin.savedata.FunkinSave' => CneFunkinSave,
			'HighscoreEntry' => CneHighscoreEntry,
			'funkin.savedata.HighscoreEntry' => CneHighscoreEntry,
			'Week' => CneWeek,
			'funkin.backend.week.Week' => CneWeek,
			'NdllUtil' => CneNdllUtil,
			'funkin.backend.utils.NdllUtil' => CneNdllUtil,
			'MusicBeatTransition' => CneMusicBeatTransition,
			'funkin.backend.MusicBeatTransition' => CneMusicBeatTransition,
			'TransitionType' => CneTransitionType,
			'flixel.addons.transition.TransitionType' => CneTransitionType,
			#if VIDEOS_ALLOWED
			'FlxVideoSprite' => FlxVideoSprite,
			'hxvlc.flixel.FlxVideoSprite' => FlxVideoSprite,
			#end
			'StrumLine' => CneStrumLine,
			'funkin.game.StrumLine' => CneStrumLine,
			'codename.game.StrumLine' => CneStrumLine,
			'Strum' => CneStrum,
			'funkin.game.Strum' => CneStrum,
			'codename.game.Strum' => CneStrum,
			'Note' => CneNote,
			'funkin.game.Note' => CneNote,
			'codename.game.Note' => CneNote,
			'SplashHandler' => CneSplashHandler,
			'funkin.game.SplashHandler' => CneSplashHandler,
			'HealthIcon' => CneHealthIcon,
			'funkin.game.HealthIcon' => CneHealthIcon,
			'FunkinCamera' => CneCamera,
			'funkin.game.FunkinCamera' => CneCamera,
			'HudCamera' => CneHudCamera,
			'funkin.game.HudCamera' => CneHudCamera,
			'ComboRating' => CneComboRating,
			'funkin.game.ComboRating' => CneComboRating,
			'FunkinSprite' => CneSprite,
			'funkin.backend.FunkinSprite' => CneSprite,
			'codename.backend.FunkinSprite' => CneSprite,
			'FunkinText' => CneText,
			'funkin.backend.FunkinText' => CneText,
			'codename.backend.FunkinText' => CneText,
			'FunkinShader' => CneShader,
			'funkin.backend.shaders.FunkinShader' => CneShader,
			'CustomShader' => CneCustomShader,
			'funkin.backend.shaders.CustomShader' => CneCustomShader,
			'codename.backend.fx.CodenameCustomShader' => CneCustomShader,
			'Paths' => CnePaths,
			'funkin.backend.assets.Paths' => CnePaths,
			'codename.backend.assets.Paths' => CnePaths,
			'Assets' => CneAssets,
			'funkin.backend.assets.Assets' => CneAssets,
			'ModsFolder' => CnePaths,
			'funkin.backend.assets.ModsFolder' => CnePaths,
			'Conductor' => CneConductor,
			'funkin.backend.system.Conductor' => CneConductor,
			'Options' => CneOptions,
			'funkin.options.Options' => CneOptions,
			'Flags' => CneFlags,
			'funkin.backend.system.Flags' => CneFlags,
			'Logs' => CneLogs,
			'funkin.backend.system.Logs' => CneLogs,
			'PlayerSettings' => CnePlayerSettings,
			'funkin.backend.system.PlayerSettings' => CnePlayerSettings,
			'Controls' => CneControlsProxy,
			'funkin.backend.system.Controls' => CneControlsProxy,
			'CoolUtil' => CneCoolUtil,
			'funkin.backend.utils.CoolUtil' => CneCoolUtil,
			'ThreadUtil' => CneThreadUtil,
			'funkin.backend.utils.ThreadUtil' => CneThreadUtil,
			'MemoryUtil' => CneMemoryUtil,
			'funkin.backend.utils.MemoryUtil' => CneMemoryUtil,
			'flixel.ui.FlxBar.FlxBarFillDirection' => CneFlxBarDirHelper,
			'TextField' => openfl.text.TextField,
			'openfl.text.TextField' => openfl.text.TextField,
			'MathUtil' => CneMathUtil,
			'funkin.backend.utils.MathUtil' => CneMathUtil,
			'XMLUtil' => CneXMLUtil,
			'funkin.backend.utils.XMLUtil' => CneXMLUtil,
			'SortedArrayUtil' => CneSortedArrayUtil,
			'funkin.backend.utils.SortedArrayUtil' => CneSortedArrayUtil,
			'AudioAnalyzer' => CneAudioAnalyzer,
			'funkin.backend.utils.AudioAnalyzer' => CneAudioAnalyzer,
			'Script' => CneHScript,
			'funkin.backend.scripting.Script' => CneHScript,
			'HScript' => CneHScript,
			'funkin.backend.scripting.HScript' => CneHScript,
			'MultiThreadedScript' => CneMultiThreadedScript,
			'funkin.backend.scripting.MultiThreadedScript' => CneMultiThreadedScript,
			'ScriptPack' => CneScriptPack,
			'funkin.backend.scripting.ScriptPack' => CneScriptPack,
			'GlobalScript' => CneGlobalScript,
			'funkin.backend.scripting.GlobalScript' => CneGlobalScript,
			'ModState' => CneModState,
			'funkin.backend.scripting.ModState' => CneModState,
			'ModSubState' => CneModSubState,
			'funkin.backend.scripting.ModSubState' => CneModSubState,
			'MusicBeatState' => CnePlayStateProxy,
			'funkin.backend.MusicBeatState' => CnePlayStateProxy,
			'MusicBeatSubstate' => CneModSubState,
			'funkin.backend.MusicBeatSubstate' => CneModSubState,
			'Chart' => CneChart,
			'funkin.backend.chart.Chart' => CneChart,
			'RatingManager' => CneRatingManager,
			'funkin.backend.system.RatingManager' => CneRatingManager,
			'VideoSprite' => CneVideoSprite,
			'funkin.backend.VideoSprite' => CneVideoSprite,
			'FunkinVideoSprite' => CneVideoSprite,
			'UISprite' => CneUISprite,
			'funkin.editors.ui.UISprite' => CneUISprite,
			'UISliceSprite' => CneUISliceSprite,
			'funkin.editors.ui.UISliceSprite' => CneUISliceSprite,
			'UIText' => CneUIText,
			'funkin.editors.ui.UIText' => CneUIText,
			'AssetSource' => CneAssetSource,
			'funkin.backend.assets.AssetSource' => CneAssetSource,
			'CutsceneType' => CneCutsceneTypeHelper,
			'funkin.backend.CutsceneType' => CneCutsceneTypeHelper,
			'StrumLineType' => CneStrumLineTypeHelper,
			'haxe.ds.IntMap' => haxe.ds.IntMap,
			'IntMap' => haxe.ds.IntMap,
			'haxe.ds.StringMap' => haxe.ds.StringMap,
			'StringMap' => haxe.ds.StringMap,
			'openfl.display.BlendMode' => CneBlendModeHelper,
			'AmountEvent' => CneAmountEvent,
			'funkin.backend.scripting.events.AmountEvent' => CneAmountEvent,
			'RotatingSpriteGroup' => flixel.group.FlxSpriteGroup,
			'funkin.backend.system.RotatingSpriteGroup' => flixel.group.FlxSpriteGroup
		];
		return classMap;
	}

	public static function resolve(name:String):Dynamic {
		if (name == null) return null;
		var m = getMap();
		if (m.exists(name)) return m.get(name);
		var sc = CneScriptedClassManager.getStaticProxy(name);
		if (sc != null) return sc;
		var dot = name.lastIndexOf('.');
		if (dot >= 0) {
			var short = name.substr(dot + 1);
			if (m.exists(short)) return m.get(short);
			sc = CneScriptedClassManager.getStaticProxy(short);
			if (sc != null) return sc;
		}
		var cls:Dynamic = Type.resolveClass(name);
		if (cls != null) return cls;
		var enm:Dynamic = Type.resolveEnum(name);
		if (enm != null) return enm;
		return null;
	}
}

@:keep
class CneTypeHelper {
	public static function resolveClass(name:String):Dynamic {
		var r = CneHScriptClassAlias.resolve(name);
		if (r != null) return r;
		return Type.resolveClass(name);
	}
	public static function resolveEnum(name:String):Dynamic return Type.resolveEnum(name);
	public static function createInstance(cl:Dynamic, args:Array<Dynamic>):Dynamic {
		#if sys
		if (cl == sys.io.Process) CneHScript.validateProcessSpawn(args);
		#end
		return Type.createInstance(cl, args != null ? args : []);
	}
	public static function createEmptyInstance(cl:Dynamic):Dynamic return Type.createEmptyInstance(cl);
	public static function getClass(o:Dynamic):Dynamic return Type.getClass(o);
	public static function getClassName(c:Dynamic):String return Type.getClassName(c);
	public static function getSuperClass(c:Dynamic):Dynamic return Type.getSuperClass(c);
	public static function getEnum(o:Dynamic):Dynamic return Type.getEnum(o);
	public static function getEnumName(e:Dynamic):String return Type.getEnumName(e);
	public static function typeof(v:Dynamic):Dynamic return Type.typeof(v);
	public static function enumEq(a:Dynamic, b:Dynamic):Bool return Type.enumEq(a, b);
	public static function enumParameters(e:Dynamic):Array<Dynamic> return Type.enumParameters(e);
	public static function enumIndex(e:Dynamic):Int return Type.enumIndex(e);
	public static function allEnums(e:Dynamic):Array<Dynamic> return Type.allEnums(e);
	public static function getClassFields(c:Dynamic):Array<String> return Type.getClassFields(c);
	public static function getInstanceFields(c:Dynamic):Array<String> return Type.getInstanceFields(c);
	public static function getEnumConstructs(e:Dynamic):Array<String> return Type.getEnumConstructs(e);
	public static function createEnum(e:Dynamic, constr:String, ?params:Array<Dynamic>):Dynamic return Type.createEnum(e, constr, params);
	public static function createEnumIndex(e:Dynamic, index:Int, ?params:Array<Dynamic>):Dynamic return Type.createEnumIndex(e, index, params);
}

@:keep
class CneDummyStateStub {
	public function new() {}
}

@:keep
class CneNoopSubState extends flixel.FlxSubState {
	public function new() { super(); }
	override public function create() {
		super.create();
		close();
	}
}

@:keep
class CneFramerateWidgetStub {
	public var visible:Bool = true;
	public var alpha:Float = 1.0;
	public var x:Float = 0.0;
	public var y:Float = 0.0;
	public var scaleX:Float = 1.0;
	public var scaleY:Float = 1.0;
	public var text:String = '';
	public function new() {}
}

@:keep
class CneFramerateStub {
	public static var debugMode:Int = 0;
	public static var instance:CneFramerateWidgetStub = new CneFramerateWidgetStub();
	public static var fpsCounter:CneFramerateWidgetStub = new CneFramerateWidgetStub();
	public static var memoryCounter:CneFramerateWidgetStub = new CneFramerateWidgetStub();
	public static var codenameBuildField:CneFramerateWidgetStub = new CneFramerateWidgetStub();
}

@:keep
class CneCharterStub {
	public static var startHere:Bool = false;
	public static var startTime:Float = 0.0;
	public static var instance:Dynamic = null;
}

@:keep
class CneModchartManager extends flixel.FlxBasic {
	public static var instance:CneModchartManager = null;

	var _mods:Array<Map<String, Float>> = [new Map<String, Float>(), new Map<String, Float>()];
	var _tweens:Array<{name:String, player:Int, startBeat:Float, endBeat:Float, fromVal:Float, toVal:Float, easeFn:Dynamic, started:Bool}> = [];
	var _callbacks:Array<{beat:Float, fn:Dynamic, player:Int, fired:Bool}> = [];
	var _hasAny:Bool = false;
	var _hasZ:Bool = false;

	public function new(?a:Dynamic, ?b:Dynamic, ?c:Dynamic) {
		super();
		visible = false;
		active = true;
		CneModchartManager.instance = this;
	}

	override public function destroy() {
		if (CneModchartManager.instance == this)
			CneModchartManager.instance = null;
		_tweens.resize(0);
		_callbacks.resize(0);
		super.destroy();
	}

	inline function normName(name:String):String {
		return name != null ? name.trim().toLowerCase() : '';
	}

	function shouldIgnoreDefaultReverse(key:String, val:Float):Bool {
		if (key != 'reverse') return false;
		var isDown:Bool = (CneSession.instance != null && CneSession.instance.downscroll);
		return Math.abs(val - (isDown ? 1.0 : 0.0)) < 0.01;
	}

	public function addModifier(?name:String, ?player:Int = -1) {
		var k = normName(name);
		if (k.length == 0) return;
		if (k == 'drunkz') _hasZ = true;
		_hasAny = true;
	}

	public function setPercent(?name:String, ?value:Float = 0, ?player:Int = -1) {
		var k = normName(name);
		if (k.length == 0 || Math.isNaN(value) || shouldIgnoreDefaultReverse(k, value)) return;
		if (k == 'drunkz' && value != 0) _hasZ = true;
		_hasAny = true;
		if (player == null || player < 0) {
			_mods[0].set(k, value);
			_mods[1].set(k, value);
		} else if (player < _mods.length) {
			_mods[player].set(k, value);
		}
	}

	public function getPercent(?name:String, ?player:Int = -1):Float {
		var k = normName(name);
		var p:Int = (player != null && player >= 0 && player < _mods.length) ? player : 0;
		return _mods[p].exists(k) ? _mods[p].get(k) : 0.0;
	}

	public function set(?name:String, ?beat:Float = 0, ?value:Float = 0, ?player:Int = -1) {
		var k = normName(name);
		if (k.length == 0 || Math.isNaN(value) || shouldIgnoreDefaultReverse(k, value)) return;
		var b:Float = (beat != null && !Math.isNaN(beat)) ? beat : 0.0;
		var curB:Float = Math.max(0.0, CneConductor.curBeatFloat);
		if (b <= curB + 0.001) {
			setPercent(k, value, player);
		} else {
			if (k == 'drunkz') _hasZ = true;
			_hasAny = true;
			_tweens.push({
				name: k,
				player: (player != null ? player : -1),
				startBeat: b,
				endBeat: b,
				fromVal: value,
				toVal: value,
				easeFn: null,
				started: false
			});
		}
	}

	public function ease(?name:String, ?beat:Float = 0, ?length:Float = 0, ?value:Float = 0, ?easeFn:Dynamic = null, ?player:Int = -1) {
		var k = normName(name);
		if (k.length == 0 || Math.isNaN(value) || shouldIgnoreDefaultReverse(k, value)) return;
		if (k == 'drunkz' && value != 0) _hasZ = true;
		_hasAny = true;
		var b:Float = (beat != null && !Math.isNaN(beat)) ? beat : 0.0;
		var len:Float = (length != null && !Math.isNaN(length) && length > 0.0) ? length : 0.001;
		var curB:Float = Math.max(0.0, CneConductor.curBeatFloat);
		// Mid-song calls passing beat=0 (e.g. stepHit scripts) ease smoothly from the current beat
		var startB:Float = (curB > b + len) ? curB : b;
		var pIdx:Int = (player != null ? player : -1);
		var initial:Float = getPercent(k, pIdx);
		_tweens.push({
			name: k,
			player: pIdx,
			startBeat: startB,
			endBeat: startB + len,
			fromVal: initial,
			toVal: value,
			easeFn: easeFn,
			started: false
		});
	}

	public function queueEase(?beat:Float = 0, ?endBeat:Float = 0, ?name:String = '', ?value:Float = 0, ?easeFn:Dynamic = null, ?player:Int = -1) {
		var b:Float = (beat != null && !Math.isNaN(beat)) ? beat : 0.0;
		var eb:Float = (endBeat != null && !Math.isNaN(endBeat)) ? endBeat : b;
		ease(name, b, Math.max(0.001, eb - b), value, easeFn, player);
	}

	public function queueSet(?beat:Float = 0, ?name:String = '', ?value:Float = 0, ?player:Int = -1) {
		set(name, beat, value, player);
	}

	public function callback(?beat:Float = 0, ?fn:Dynamic = null, ?player:Int = -1) {
		if (fn == null || !Reflect.isFunction(fn)) return;
		_callbacks.push({
			beat: (beat != null && !Math.isNaN(beat)) ? beat : 0.0,
			fn: fn,
			player: (player != null ? player : -1),
			fired: false
		});
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (CneSession.instance != null && CneSession.instance.paused) return;
		var curB:Float = Math.max(0.0, CneConductor.curBeatFloat);

		if (_callbacks.length > 0) {
			var ci = _callbacks.length - 1;
			while (ci >= 0) {
				var cb = _callbacks[ci];
				if (!cb.fired && curB >= cb.beat) {
					cb.fired = true;
					try { Reflect.callMethod(null, cb.fn, []); } catch (_:Dynamic) {}
					_callbacks.splice(ci, 1);
				}
				ci--;
			}
		}

		if (_tweens.length > 0) {
			var ti = 0;
			while (ti < _tweens.length) {
				var tw = _tweens[ti];
				if (curB < tw.startBeat) {
					ti++;
					continue;
				}
				if (!tw.started) {
					tw.started = true;
					tw.fromVal = getPercent(tw.name, tw.player);
				}
				var dur:Float = tw.endBeat - tw.startBeat;
				var u:Float = (dur > 0.0001) ? ((curB - tw.startBeat) / dur) : 1.0;
				if (u < 0.0) u = 0.0;
				if (u > 1.0) u = 1.0;
				var e:Float = u;
				if (tw.easeFn != null && Reflect.isFunction(tw.easeFn)) {
					try {
						var ev:Dynamic = Reflect.callMethod(null, tw.easeFn, [u]);
						if (ev != null) {
							var ef:Float = Std.parseFloat(Std.string(ev));
							if (!Math.isNaN(ef) && Math.isFinite(ef)) e = ef;
						}
					} catch (_:Dynamic) {}
				}
				var curVal:Float = tw.fromVal + (tw.toVal - tw.fromVal) * e;
				setPercent(tw.name, curVal, tw.player);
				if (u >= 1.0) {
					_tweens.splice(ti, 1);
				} else {
					ti++;
				}
			}
		}
	}

	public function applyToNote(n:CneNote, playerIdx:Int, lane:Int, diffPx:Float, songPosMs:Float, manualDown:Bool):Void {
		if (!_hasAny || n == null || playerIdx < 0 || playerIdx >= _mods.length) return;
		var m = _mods[playerIdx];
		var d:Float = m.exists('drunk') ? m.get('drunk') : 0.0;
		var dz:Float = m.exists('drunkz') ? m.get('drunkz') : 0.0;
		var bo:Float = m.exists('boost') ? m.get('boost') : 0.0;
		var br:Float = m.exists('brake') ? m.get('brake') : 0.0;
		var wv:Float = m.exists('wave') ? m.get('wave') : 0.0;
		var tp:Float = m.exists('tipsy') ? m.get('tipsy') : 0.0;
		if (d == 0.0 && dz == 0.0 && bo == 0.0 && br == 0.0 && wv == 0.0 && tp == 0.0) return;

		var pDiff:Float = diffPx > 0.0 ? diffPx : 0.0;
		var tSec:Float = songPosMs * 0.001;
		var yWarp:Float = 0.0;

		if (br > 0.0 && pDiff > 0.0) {
			var bFrac:Float = Math.min(1.0, pDiff / 720.0);
			var bPow:Float = Math.max(0.05, Math.min(4.0, 1.0 + br * 0.65));
			yWarp += pDiff * (0.18 + 0.82 * Math.pow(bFrac, bPow)) - pDiff;
		}
		if (bo != 0.0 && pDiff > 0.0) {
			var bDen:Float = Math.max(0.2, (pDiff + 600.0) / 720.0);
			var bNew:Float = (pDiff * 1.5) / bDen;
			var rawBo:Float = bo * (bNew - pDiff);
			yWarp += Math.max(-pDiff * 0.65, Math.min(600.0, rawBo));
		}
		if (wv != 0.0 && pDiff > 0.0) {
			var wFade:Float = Math.min(1.0, pDiff / 180.0);
			yWarp += -wv * 55.0 * Math.sin((pDiff + 250.0) / 60.0) * wFade;
		}
		if (tp != 0.0) {
			yWarp += tp * Math.cos(tSec * 1.2 + lane * 1.8) * (112.0 * 0.4);
		}
		if (n.updateNotesPosY && yWarp != 0.0) {
			n.y += manualDown ? -yWarp : yWarp;
		}

		var phase:Float = tSec + lane * 0.2 + (pDiff * 10.0 / 720.0) * 0.2;
		if (n.updateNotesPosX && d != 0.0) {
			n.x += d * Math.cos(phase) * (112.0 * 0.5);
		}
		if (_hasZ && !n.isSustainNote && dz != 0.0) {
			if (n._cneCanonicalScaleX <= 0.0) {
				n._cneCanonicalScaleX = n.scale.x;
				n._cneCanonicalScaleY = n.scale.y;
			}
			var zOff:Float = dz * Math.cos(phase) * (112.0 * 0.5);
			var depthScale:Float = Math.max(0.70, Math.min(1.38, 1280.0 / Math.max(400.0, 1280.0 - zOff * 3.5)));
			n.scale.set(n._cneCanonicalScaleX * depthScale, n._cneCanonicalScaleY * depthScale);
		}
	}
}

// hScript-friendly enum / abstract wrappers
@:keep
class CneFlxColorHelper {
	public static var BLACK:Int = 0xFF000000;
	public static var WHITE:Int = 0xFFFFFFFF;
	public static var TRANSPARENT(get, never):Int;
	static inline function get_TRANSPARENT():Int return 0x00000000;
	public static var RED:Int = 0xFFFF0000;
	public static var GREEN:Int = 0xFF008000;
	public static var BLUE:Int = 0xFF0000FF;
	public static var YELLOW:Int = 0xFFFFFF00;
	public static var CYAN:Int = 0xFF00FFFF;
	public static var MAGENTA:Int = 0xFFFF00FF;
	public static var PURPLE:Int = 0xFF800080;
	public static var ORANGE:Int = 0xFFFFA500;
	public static var PINK:Int = 0xFFFFC0CB;
	public static var LIME:Int = 0xFF00FF00;
	public static var GRAY:Int = 0xFF808080;
	public static function fromRGB(r:Int, g:Int, b:Int, a:Int = 255):Int return FlxColor.fromRGB(r, g, b, a);
	public static function fromRGBFloat(r:Float, g:Float, b:Float, a:Float = 1.0):Int return FlxColor.fromRGBFloat(r, g, b, a);
	public static function fromHSB(h:Float, s:Float, b:Float, a:Float = 1.0):Int return FlxColor.fromHSB(h, s, b, a);
	public static function fromInt(v:Int):Int return v;
	public static function fromString(s:String):Null<Int> return FlxColor.fromString(s);
	public static function interpolate(c1:Int, c2:Int, f:Float = 0.5):Int return FlxColor.interpolate(c1, c2, f);
}

class CneFlxAxesHelper {
	public static var X:FlxAxes = FlxAxes.X;
	public static var Y:FlxAxes = FlxAxes.Y;
	public static var XY:FlxAxes = FlxAxes.XY;
	public static var NONE(get, never):FlxAxes;
	static inline function get_NONE():FlxAxes return FlxAxes.NONE;
}

class CneFlxTextBorderHelper {
	public static var NONE(get, never):FlxTextBorderStyle;
	static inline function get_NONE():FlxTextBorderStyle return FlxTextBorderStyle.NONE;
	public static var SHADOW:FlxTextBorderStyle = FlxTextBorderStyle.SHADOW;
	public static var OUTLINE:FlxTextBorderStyle = FlxTextBorderStyle.OUTLINE;
	public static var OUTLINE_FAST:FlxTextBorderStyle = FlxTextBorderStyle.OUTLINE_FAST;
}

class CneFlxTextAlignHelper {
	public static var LEFT:FlxTextAlign = FlxTextAlign.LEFT;
	public static var CENTER:FlxTextAlign = FlxTextAlign.CENTER;
	public static var RIGHT:FlxTextAlign = FlxTextAlign.RIGHT;
	public static var JUSTIFY:FlxTextAlign = FlxTextAlign.JUSTIFY;
}

@:keep
class CneStringTools {
	public static function contains(s:String, value:String):Bool return s != null && value != null && StringTools.contains(s, value);
	public static function startsWith(s:String, start:String):Bool return s != null && start != null && StringTools.startsWith(s, start);
	public static function endsWith(s:String, end:String):Bool return s != null && end != null && StringTools.endsWith(s, end);
	public static function replace(s:String, sub:String, by:String):String return s != null ? StringTools.replace(s, sub, by) : '';
	public static function trim(s:String):String return s != null ? StringTools.trim(s) : '';
	public static function ltrim(s:String):String return s != null ? StringTools.ltrim(s) : '';
	public static function rtrim(s:String):String return s != null ? StringTools.rtrim(s) : '';
	public static function lpad(s:String, c:String, l:Int):String return s != null ? StringTools.lpad(s, c, l) : '';
	public static function rpad(s:String, c:String, l:Int):String return s != null ? StringTools.rpad(s, c, l) : '';
	public static function hex(n:Int, ?digits:Int):String return StringTools.hex(n, digits);
	public static function fastCodeAt(s:String, index:Int):Int return s != null ? StringTools.fastCodeAt(s, index) : 0;
	public static function isEof(c:Int):Bool return StringTools.isEof(c);
	public static function isSpace(s:String, pos:Int):Bool return s != null ? StringTools.isSpace(s, pos) : false;
	public static function htmlEscape(s:String, ?quotes:Bool):String return s != null ? StringTools.htmlEscape(s, quotes) : '';
	public static function htmlUnescape(s:String):String return s != null ? StringTools.htmlUnescape(s) : '';
	public static function urlEncode(s:String):String return s != null ? StringTools.urlEncode(s) : '';
	public static function urlDecode(s:String):String return s != null ? StringTools.urlDecode(s) : '';
}

class CneBlendModeHelper {
	public static var ADD:BlendMode = BlendMode.ADD;
	public static var ALPHA:BlendMode = BlendMode.ALPHA;
	public static var DARKEN:BlendMode = BlendMode.DARKEN;
	public static var DIFFERENCE:BlendMode = BlendMode.DIFFERENCE;
	public static var ERASE:BlendMode = BlendMode.ERASE;
	public static var HARDLIGHT:BlendMode = BlendMode.HARDLIGHT;
	public static var INVERT:BlendMode = BlendMode.INVERT;
	public static var LAYER:BlendMode = BlendMode.LAYER;
	public static var LIGHTEN:BlendMode = BlendMode.LIGHTEN;
	public static var MULTIPLY:BlendMode = BlendMode.MULTIPLY;
	public static var NORMAL:BlendMode = BlendMode.NORMAL;
	public static var OVERLAY:BlendMode = BlendMode.OVERLAY;
	public static var SCREEN:BlendMode = BlendMode.SCREEN;
	public static var SHADER:BlendMode = BlendMode.SHADER;
	public static var SUBTRACT:BlendMode = BlendMode.SUBTRACT;
}

@:keep
class CneFlxTweenTypeHelper {
	public static var PERSIST:Int = 1;
	public static var LOOPING:Int = 2;
	public static var PINGPONG:Int = 4;
	public static var ONESHOT:Int = 8;
	public static var BACKWARD:Int = 16;
}

class CneFlxBarDirHelper {
	public static var LEFT_TO_RIGHT = FlxBarFillDirection.LEFT_TO_RIGHT;
	public static var RIGHT_TO_LEFT = FlxBarFillDirection.RIGHT_TO_LEFT;
	public static var TOP_TO_BOTTOM = FlxBarFillDirection.TOP_TO_BOTTOM;
	public static var BOTTOM_TO_TOP = FlxBarFillDirection.BOTTOM_TO_TOP;
	public static var HORIZONTAL_INSIDE_OUT = FlxBarFillDirection.HORIZONTAL_INSIDE_OUT;
	public static var HORIZONTAL_OUTSIDE_IN = FlxBarFillDirection.HORIZONTAL_OUTSIDE_IN;
	public static var VERTICAL_INSIDE_OUT = FlxBarFillDirection.VERTICAL_INSIDE_OUT;
	public static var VERTICAL_OUTSIDE_IN = FlxBarFillDirection.VERTICAL_OUTSIDE_IN;
}

class CneFlxCamFollowHelper {
	public static var LOCKON = FlxCameraFollowStyle.LOCKON;
	public static var PLATFORMER = FlxCameraFollowStyle.PLATFORMER;
	public static var TOPDOWN = FlxCameraFollowStyle.TOPDOWN;
	public static var TOPDOWN_TIGHT = FlxCameraFollowStyle.TOPDOWN_TIGHT;
	public static var SCREEN_BY_SCREEN = FlxCameraFollowStyle.SCREEN_BY_SCREEN;
	public static var NO_DEAD_ZONE = FlxCameraFollowStyle.NO_DEAD_ZONE;
}

@:keep
class CneFlxKeyHelper {
	public static var fromStringMap(get, never):Map<String, FlxKey>;
	static inline function get_fromStringMap():Map<String, FlxKey> return FlxKey.fromStringMap;
	public static var toStringMap(get, never):Map<FlxKey, String>;
	static inline function get_toStringMap():Map<FlxKey, String> return FlxKey.toStringMap;
	public static inline function fromString(s:String):Int return (s != null) ? (FlxKey.fromString(s) : Int) : (FlxKey.NONE : Int);
	public static inline function toString(k:Int):String return FlxKey.toStringMap.get(k);
	public static var NONE(get, never):Int;
	static inline function get_NONE():Int return (FlxKey.NONE : Int);
}

@:keep
class CneFlxGamepadInputIDHelper {
	public static var fromStringMap(get, never):Map<String, FlxGamepadInputID>;
	static inline function get_fromStringMap():Map<String, FlxGamepadInputID> return FlxGamepadInputID.fromStringMap;
	public static var toStringMap(get, never):Map<FlxGamepadInputID, String>;
	static inline function get_toStringMap():Map<FlxGamepadInputID, String> return FlxGamepadInputID.toStringMap;
	public static inline function fromString(s:String):Int return (s != null) ? FlxGamepadInputID.fromString(s) : FlxGamepadInputID.NONE;
	public static inline function toString(id:Int):String return FlxGamepadInputID.toStringMap.get(id);

	public static var ANY:Int = FlxGamepadInputID.ANY;
	public static var NONE(get, never):Int;
	static inline function get_NONE():Int return FlxGamepadInputID.NONE;
	public static var A:Int = FlxGamepadInputID.A;
	public static var B:Int = FlxGamepadInputID.B;
	public static var X:Int = FlxGamepadInputID.X;
	public static var Y:Int = FlxGamepadInputID.Y;
	public static var LEFT_SHOULDER:Int = FlxGamepadInputID.LEFT_SHOULDER;
	public static var RIGHT_SHOULDER:Int = FlxGamepadInputID.RIGHT_SHOULDER;
	public static var BACK:Int = FlxGamepadInputID.BACK;
	public static var START:Int = FlxGamepadInputID.START;
	public static var LEFT_STICK_CLICK:Int = FlxGamepadInputID.LEFT_STICK_CLICK;
	public static var RIGHT_STICK_CLICK:Int = FlxGamepadInputID.RIGHT_STICK_CLICK;
	public static var GUIDE:Int = FlxGamepadInputID.GUIDE;
	public static var DPAD_UP:Int = FlxGamepadInputID.DPAD_UP;
	public static var DPAD_DOWN:Int = FlxGamepadInputID.DPAD_DOWN;
	public static var DPAD_LEFT:Int = FlxGamepadInputID.DPAD_LEFT;
	public static var DPAD_RIGHT:Int = FlxGamepadInputID.DPAD_RIGHT;
	public static var LEFT_TRIGGER_BUTTON:Int = FlxGamepadInputID.LEFT_TRIGGER_BUTTON;
	public static var RIGHT_TRIGGER_BUTTON:Int = FlxGamepadInputID.RIGHT_TRIGGER_BUTTON;
	public static var LEFT_TRIGGER:Int = FlxGamepadInputID.LEFT_TRIGGER;
	public static var RIGHT_TRIGGER:Int = FlxGamepadInputID.RIGHT_TRIGGER;
	public static var LEFT_ANALOG_STICK:Int = FlxGamepadInputID.LEFT_ANALOG_STICK;
	public static var RIGHT_ANALOG_STICK:Int = FlxGamepadInputID.RIGHT_ANALOG_STICK;
	public static var DPAD:Int = FlxGamepadInputID.DPAD;
	public static var TILT_PITCH:Int = FlxGamepadInputID.TILT_PITCH;
	public static var TILT_ROLL:Int = FlxGamepadInputID.TILT_ROLL;
	public static var POINTER_X:Int = FlxGamepadInputID.POINTER_X;
	public static var POINTER_Y:Int = FlxGamepadInputID.POINTER_Y;
	public static var EXTRA_0:Int = FlxGamepadInputID.EXTRA_0;
	public static var EXTRA_1:Int = FlxGamepadInputID.EXTRA_1;
	public static var EXTRA_2:Int = FlxGamepadInputID.EXTRA_2;
	public static var EXTRA_3:Int = FlxGamepadInputID.EXTRA_3;
	public static var LEFT_STICK_DIGITAL_UP:Int = FlxGamepadInputID.LEFT_STICK_DIGITAL_UP;
	public static var LEFT_STICK_DIGITAL_RIGHT:Int = FlxGamepadInputID.LEFT_STICK_DIGITAL_RIGHT;
	public static var LEFT_STICK_DIGITAL_DOWN:Int = FlxGamepadInputID.LEFT_STICK_DIGITAL_DOWN;
	public static var LEFT_STICK_DIGITAL_LEFT:Int = FlxGamepadInputID.LEFT_STICK_DIGITAL_LEFT;
	public static var RIGHT_STICK_DIGITAL_UP:Int = FlxGamepadInputID.RIGHT_STICK_DIGITAL_UP;
	public static var RIGHT_STICK_DIGITAL_RIGHT:Int = FlxGamepadInputID.RIGHT_STICK_DIGITAL_RIGHT;
	public static var RIGHT_STICK_DIGITAL_DOWN:Int = FlxGamepadInputID.RIGHT_STICK_DIGITAL_DOWN;
	public static var RIGHT_STICK_DIGITAL_LEFT:Int = FlxGamepadInputID.RIGHT_STICK_DIGITAL_LEFT;
}

class CneJsonHelper {
	@:keep public static function parse(text:String):Dynamic {
		if (text == null) return null;
		var s:String = text;
		if (s.length > 0 && s.charCodeAt(0) == 0xFEFF) s = s.substr(1);
		s = s.trim();
		if (s.length == 0) return null;
		return haxe.Json.parse(s);
	}

	@:keep public static function stringify(value:Dynamic, ?replacer:Dynamic, ?space:String):String {
		return haxe.Json.stringify(value, replacer, space);
	}
}

class CneFlxPointHelper {
	public static inline function get(x:Float = 0, y:Float = 0):FlxPoint return FlxPoint.get(x, y);
	public static inline function weak(x:Float = 0, y:Float = 0):FlxPoint return FlxPoint.weak(x, y);
}

class CneFlxSignalHelper {
	public static inline function create():FlxSignal return new FlxSignal();
}

@:keep
class CneCutsceneTypeHelper {
	public static var CUTSCENE:Int = 0;
	public static var END_CUTSCENE:Int = 1;
	public static var DIALOGUE:Int = 2;
}

@:keep
class CneStrumLineTypeHelper {
	public static var OPPONENT:Int = 0;
	public static var PLAYER:Int = 1;
	public static var ADDITIONAL:Int = 2;
}

class CneGameOverProxy {
	public static var characterName(get, set):String;
	static function get_characterName():String return substates.GameOverSubstate.characterName;
	static function set_characterName(v:String):String return substates.GameOverSubstate.characterName = v;

	public static var deathSoundName(get, set):String;
	static function get_deathSoundName():String return substates.GameOverSubstate.deathSoundName;
	static function set_deathSoundName(v:String):String return substates.GameOverSubstate.deathSoundName = v;

	public static var loopSoundName(get, set):String;
	static function get_loopSoundName():String return substates.GameOverSubstate.loopSoundName;
	static function set_loopSoundName(v:String):String return substates.GameOverSubstate.loopSoundName = v;

	public static var endSoundName(get, set):String;
	static function get_endSoundName():String return substates.GameOverSubstate.endSoundName;
	static function set_endSoundName(v:String):String return substates.GameOverSubstate.endSoundName = v;

	public static var script:String = '';

	public static var instance(get, never):substates.GameOverSubstate;
	static function get_instance():substates.GameOverSubstate return substates.GameOverSubstate.instance;
}

class CnePauseProxy {
	public static var script:String = '';
}

class CnePlayStateProxy {
	public static var instance(get, never):CneSession;
	@:keep static function get_instance():CneSession return CneSession.instance;

	public static var SONG(get, set):CneChartData;
	@:keep static function get_SONG():CneChartData return (CneSession.instance != null) ? CneSession.instance.SONG : CNECompact.pendingChart;
	@:keep static function set_SONG(v:CneChartData):CneChartData {
		CNECompact.pendingChart = v;
		if (CneSession.instance != null) CneSession.instance.SONG = v;
		return v;
	}

	public static var difficulty(get, set):String;
	@:keep static function get_difficulty():String return CNECompact.difficulty;
	@:keep static function set_difficulty(v:String):String return CNECompact.difficulty = v;

	public static var variation(get, set):String;
	@:keep static function get_variation():String return CNECompact.variation;
	@:keep static function set_variation(v:String):String return CNECompact.variation = v;

	public static var isStoryMode(get, set):Bool;
	@:keep static function get_isStoryMode():Bool return states.PlayState.isStoryMode;
	@:keep static function set_isStoryMode(v:Bool):Bool return states.PlayState.isStoryMode = v;

	public static var opponentMode(get, set):Bool;
	@:keep static function get_opponentMode():Bool return CNECompact.opponentMode;
	@:keep static function set_opponentMode(v:Bool):Bool return CNECompact.opponentMode = v;

	public static var coopMode(get, set):Bool;
	@:keep static function get_coopMode():Bool return CNECompact.coopMode;
	@:keep static function set_coopMode(v:Bool):Bool return CNECompact.coopMode = v;

	public static var campaignScore(get, set):Int;
	@:keep static function get_campaignScore():Int return states.PlayState.campaignScore;
	@:keep static function set_campaignScore(v:Int):Int return states.PlayState.campaignScore = v;

	public static var campaignMisses(get, set):Int;
	@:keep static function get_campaignMisses():Int return states.PlayState.campaignMisses;
	@:keep static function set_campaignMisses(v:Int):Int return states.PlayState.campaignMisses = v;

	public static var deathCounter(get, set):Int;
	@:keep static function get_deathCounter():Int return states.PlayState.deathCounter;
	@:keep static function set_deathCounter(v:Int):Int return states.PlayState.deathCounter = v;

	public static var seenCutscene(get, set):Bool;
	@:keep static function get_seenCutscene():Bool return states.PlayState.seenCutscene;
	@:keep static function set_seenCutscene(v:Bool):Bool return states.PlayState.seenCutscene = v;

	public static var storyPlaylist(get, set):Array<String>;
	@:keep static function get_storyPlaylist():Array<String> return states.PlayState.storyPlaylist;
	@:keep static function set_storyPlaylist(v:Array<String>):Array<String> return states.PlayState.storyPlaylist = v;

	public static var chartingMode(get, set):Bool;
	@:keep static function get_chartingMode():Bool return states.PlayState.chartingMode;
	@:keep static function set_chartingMode(v:Bool):Bool return states.PlayState.chartingMode = v;

	public static var curStage(get, never):String;
	@:keep static function get_curStage():String return states.PlayState.curStage;

	public static function loadSong(name:String, ?diff:String = 'normal', ?opponentMode:Bool = false, ?coopMode:Bool = false) {
		if (online.OnlineManager.isInMatch()) return;
		var modDir:String = (CNECompact.inModMenuMode && CNECompact.modMenuFolder.length > 0)
			? CNECompact.modMenuFolder
			: ((CNECompact.activeMod != null && CNECompact.activeMod.length > 0) ? CNECompact.activeMod : Mods.currentModDirectory);
		CNECompact.prepareSong(name, modDir, diff, opponentMode, coopMode);
	}

	public static function loadWeek(weekData:Dynamic, ?diff:String = 'normal', ?opponentMode:Bool = false, ?coopMode:Bool = false) {
		if (online.OnlineManager.isInMatch() || weekData == null) return;
		var modDir:String = (CNECompact.inModMenuMode && CNECompact.modMenuFolder.length > 0)
			? CNECompact.modMenuFolder
			: ((CNECompact.activeMod != null && CNECompact.activeMod.length > 0) ? CNECompact.activeMod : Mods.currentModDirectory);
		var songNames:Array<String> = [];
		var rawSongs:Dynamic = Reflect.hasField(weekData, 'songs') ? Reflect.field(weekData, 'songs') : null;
		if (Std.isOfType(rawSongs, Array)) {
			for (item in (cast rawSongs : Array<Dynamic>)) {
				if (item == null) continue;
				if (Std.isOfType(item, String)) {
					var s = Std.string(item).trim();
					if (s.length > 0) songNames.push(s);
				} else if (Reflect.hasField(item, 'name')) {
					var s = Std.string(Reflect.field(item, 'name')).trim();
					if (s.length > 0) songNames.push(s);
				}
			}
		}
		if (songNames.length > 0) {
			CNECompact.opponentMode = (opponentMode == true);
			CNECompact.coopMode = (coopMode == true);
			CNECompact.loadWeekSongs(songNames, modDir, diff);
		}
	}
}

class CneScriptedObject {
	public var __className:String;
	public var __fields:Map<String, Dynamic> = new Map();
	public var __interp:CneInterp;
	public var __base:Dynamic = null;
	public var __activeGetters:Map<String, Bool> = new Map();
	public var __activeSetters:Map<String, Bool> = new Map();
	public var __lastCallFailed:Bool = false;
	static var _loggedErrors:Map<String, Bool> = new Map();

	public function new(className:String) {
		this.__className = className;
	}

	public function callMethod(name:String, ?args:Array<Dynamic>):Dynamic {
		__lastCallFailed = false;
		var fn = __fields.get(name);
		if (Reflect.isFunction(fn)) {
			try {
				return Reflect.callMethod(this, fn, args != null ? args : []);
			} catch (e:Dynamic) {
				__lastCallFailed = true;
				var key = __className + '::' + name;
				if (!_loggedErrors.exists(key)) {
					_loggedErrors.set(key, true);
					backend.DebugTrace.code('ERR:CNE_OBJ', key + ' -> ' + Std.string(e));
				}
			}
		}
		return null;
	}
}

class CneScriptedBasic extends flixel.FlxBasic {
	public var __scriptObj:CneScriptedObject;

	public function new(scriptObj:CneScriptedObject) {
		super();
		this.__scriptObj = scriptObj;
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (__scriptObj != null) __scriptObj.callMethod('update', [elapsed]);
	}

	override public function destroy() {
		if (__scriptObj != null) {
			__scriptObj.callMethod('destroy', []);
			CneScriptedClassManager.unregisterInstance(this);
			__scriptObj = null;
		}
		super.destroy();
	}
}

@:access(crowplexus.hscript.Interp)
@:access(openfl.display.DisplayObject)
class CneInterp extends Interp {
	public static var _cbErrLogged:Array<String> = [];
	public var parentObj:Dynamic = null;
	public var scriptOwner:CneHScript = null;
	@:keep public var allowStaticVariables:Bool = true;
	@:keep public var allowPublicVariables:Bool = true;
	@:keep public var staticVariables:Dynamic = true;
	public static var gameProxy:CneGameProxy = new CneGameProxy();
	static var animOnPlaySignals:Map<flixel.animation.FlxAnimationController, CneDynamicSignal1<String>> = new Map();
	static var animOnFrameSignals:Map<flixel.animation.FlxAnimationController, CneDynamicSignal1<String>> = new Map();

	public static function clearAnimSignals() {
		animOnPlaySignals.clear();
		animOnFrameSignals.clear();
	}

	static function coerceNum(v:Dynamic):Dynamic {
		if (Std.isOfType(v, String)) {
			var p = Std.parseFloat(cast(v, String));
			if (!Math.isNaN(p)) return p;
		}
		return v;
	}

	public function new(?owner:CneHScript) {
		super();
		this.scriptOwner = owner;
		// provide StringTools via iris RegisteredUsings
		usings = crowplexus.iris.Iris.registeredUsingEntries.copy();
		// allow arithmetic (*, /, -, %) with numeric string args from CNE HScript call events
		// (e.g. step * "6" in beat(time) instead of throwing invalid operation on hxcpp)
		var me = this;
		binops.set("*", function(e1, e2) return coerceNum(me.expr(e1)) * coerceNum(me.expr(e2)));
		binops.set("/", function(e1, e2) return coerceNum(me.expr(e1)) / coerceNum(me.expr(e2)));
		binops.set("-", function(e1, e2) return coerceNum(me.expr(e1)) - coerceNum(me.expr(e2)));
		binops.set("%", function(e1, e2) return coerceNum(me.expr(e1)) % coerceNum(me.expr(e2)));
	}

	static var _nativeFieldCache:Map<String, Map<String, Bool>> = new Map();

	static function hasNativeFieldOrProp(base:Dynamic, f:String):Bool {
		if (base == null || f == null) return false;
		if (Reflect.hasField(base, f)) return true;
		var cls = Type.getClass(base);
		if (cls == null) return false;
		var cn = Type.getClassName(cls);
		var map = _nativeFieldCache.get(cn);
		if (map == null) {
			map = new Map();
			for (fn in Type.getInstanceFields(cls)) map.set(fn, true);
			_nativeFieldCache.set(cn, map);
		}
		return map.exists(f) || map.exists('set_' + f) || map.exists('get_' + f);
	}

	public function syncExportsTo(exportedNames:Array<String>, publicVariables:Map<String, Dynamic>) {
		if (exportedNames == null || publicVariables == null) return;
		for (nm in exportedNames) {
			if (variables.exists(nm)) {
				publicVariables.set(nm, variables.get(nm));
			} else if (locals.exists(nm)) {
				var lv = locals.get(nm).r;
				variables.set(nm, lv);
				publicVariables.set(nm, lv);
			}
		}
	}

	override public function getOrImportClass(name:String):Dynamic {
		if (name == null) return null;
		if (online.OnlineManager.isInMatch()) {
			var low = name.toLowerCase();
			if (low.startsWith('sys.') || low.startsWith('cpp.') || low.startsWith('haxe.net.')
				|| low == 'sys' || low == 'file' || low == 'filesystem' || low == 'process'
				|| low == 'socket' || low == 'http' || low == 'haxe.http') {
				return null;
			}
		}
		var scriptedProxy = CneScriptedClassManager.getStaticProxy(name);
		if (scriptedProxy != null) {
			CneScriptedClassManager.importModuleInto(name, imports, variables);
			return scriptedProxy;
		}
		var resolved = CneHScriptClassAlias.resolve(name);
		if (resolved != null) return resolved;
		var modClasses = CneScriptedClassManager.importModuleInto(name, imports, variables);
		if (modClasses != null) return modClasses;
		var modModule = CneScriptedClassManager.resolveSourceModule(name);
		if (modModule != null) return modModule;
		return super.getOrImportClass(name);
	}

	override function resolve(id:String):Dynamic {
		if (locals.exists(id)) return locals.get(id).r;
		// check live shared publicVariables before per-script variables so cross-script
		if (scriptOwner != null && scriptOwner.publicVariables != null && scriptOwner.publicVariables.exists(id))
			return scriptOwner.publicVariables.get(id);
		if (variables.exists(id)) return variables.get(id);
		if (imports.exists(id)) return imports.get(id);

		// inside a scripted class method, resolve inherited fields/properties on this.__base
		// before falling through to PlayState/CneSession (e.g. scale, width, x, y, cameras)
		if (id != 'this' && variables.exists('this')) {
			var selfObj:Dynamic = variables.get('this');
			if (Std.isOfType(selfObj, CneScriptedObject)) {
				var so:CneScriptedObject = cast selfObj;
				if (so.__fields.exists(id)) return so.__fields.get(id);
				if (so.__base != null && hasNativeFieldOrProp(so.__base, id)) {
					try { return Reflect.getProperty(so.__base, id); } catch (_:Dynamic) {}
				}
			}
		}

		// forward host session / parent object properties & methods (CNE global script scope semantics)
		var target:Dynamic = (parentObj != null) ? parentObj : CneSession.instance;
		if (target != null) {
			if (Std.isOfType(target, CneSession)) {
				var sess:CneSession = cast target;
				switch (id) {
					case 'camGame': return sess.camGame;
					case 'camHUD': return sess.camHUD;
					case 'camOther': return sess.camOther;
					case 'dad': return sess.dad;
					case 'boyfriend': return sess.boyfriend;
					case 'bf': return sess.bf;
					case 'gf': return sess.gf;
					case 'strumLines': return sess.strumLines;
					case 'dadStrums': return sess.dadStrums;
					case 'playerStrums': return sess.playerStrums;
					case 'cpuStrums': return sess.cpuStrums;
					case 'player': return sess.playerStrums;
					case 'cpu': return sess.cpuStrums;
					case 'healthBar': return sess.healthBar;
					case 'iconP1': return sess.iconP1;
					case 'iconP2': return sess.iconP2;
					case 'iconArray': return sess.iconArray;
					case 'stage': return sess.stage;
					case 'curStage': return sess.curStage;
					case 'daPixelZoom': return CneSession.daPixelZoom;
					case 'scripts': return sess.scripts;
					case 'curStep': return sess.curStep;
					case 'curBeat': return sess.curBeat;
					case 'curMeasure': return sess.curMeasure;
					case 'curStepFloat': return sess.curStepFloat;
					case 'curBeatFloat': return sess.curBeatFloat;
					case 'curMeasureFloat': return sess.curMeasureFloat;
					case 'curDecStep': return sess.curDecStep;
					case 'curDecBeat': return sess.curDecBeat;
					case 'curDecMeasure': return sess.curDecMeasure;
					case 'members': return sess.members;
					case 'graphicCache': return sess.graphicCache;
					case 'healthBarBG': return sess.healthBarBG;
					case 'maxHealth': return sess.maxHealth;
					case 'scoreTxt': return sess.scoreTxt;
					case 'missesTxt': return sess.missesTxt;
					case 'accuracyTxt': return sess.accuracyTxt;
					case 'downscroll': return sess.downscroll;
					case 'scrollSpeed': return sess.scrollSpeed;
					case 'curCameraTarget': return sess.curCameraTarget;
					case 'defaultCamZoom': return sess.defaultCamZoom;
					case 'defaultHudZoom': return sess.defaultHudZoom;
					case 'maxCamZoom': return sess.maxCamZoom;
					case 'camZooming': return sess.camZooming;
					case 'camZoomingInterval': return sess.camZoomingInterval;
					case 'camZoomingOffset': return sess.camZoomingOffset;
					case 'camZoomingStrength': return sess.camZoomingStrength;
					case 'camZoomingMult': return sess.camZoomingMult;
					case 'camGameZoomMult': return sess.camGameZoomMult;
					case 'camHUDZoomMult': return sess.camHUDZoomMult;
					case 'camBopIntensity': return sess.camBopIntensity;
					case 'camZoomLerp': return sess.camZoomLerp;
					case 'useCamZoomMult': return sess.useCamZoomMult;
					case 'state': return sess;
					case 'health': return sess.health;
					case 'SONG': return sess.SONG;
					case 'introLength': return sess.introLength;
					case 'introSprites': return sess.introSprites;
					case 'introSounds': return sess.introSounds;
				}
			}
			try {
				if (Reflect.hasField(target, id)) return Reflect.field(target, id);
				var val = Reflect.getProperty(target, id);
				if (val != null || id == 'stage' || id == 'gf' || id == 'dad' || id == 'boyfriend')
					return val;
			} catch (_:Dynamic) {}
			if (Std.isOfType(target, CneSession)) {
				var sessSpr:CneSession = cast target;
				if (sessSpr.stage != null && sessSpr.stage.stageSprites != null && sessSpr.stage.stageSprites.exists(id))
					return sessSpr.stage.stageSprites.get(id);
			}
		}

		// try imported scripted class module-level functions/vars
		for (imp in imports) {
			if (Std.isOfType(imp, CneScriptedClassStaticProxy)) {
				var mVal = cast(imp, CneScriptedClassStaticProxy).getStaticField(id);
				if (mVal != null) return mVal;
			}
		}

		// try class resolution lazily if a script uses a known alias without import
		var cls = CneHScriptClassAlias.resolve(id);
		if (cls != null) return cls;

		return null;
	}

	override function get(o:Dynamic, f:String):Dynamic {
		if (o == null) return null;
		if (o == flixel.FlxG && f == 'game') return gameProxy;
		if (o == flixel.FlxG && f == 'save') return CneOptions.save;
		if (Std.isOfType(o, flixel.system.frontEnds.BitmapFrontEnd) && f == 'add') {
			var bmpFront:flixel.system.frontEnds.BitmapFrontEnd = cast o;
			return Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
				if (args.length > 0 && Std.isOfType(args[0], String)) {
					var unique:Bool = (args.length > 1 && args[1] == true);
					var key:String = (args.length > 2 && args[2] != null) ? Std.string(args[2]) : null;
					var g = CnePaths.getGraphic(cast args[0], !unique);
					if (g != null) {
						if (unique || key != null) return bmpFront.add(g, unique, key);
						return g;
					}
				}
				return bmpFront.add(
					args.length > 0 ? args[0] : null,
					args.length > 1 ? (args[1] == true) : false,
					args.length > 2 ? args[2] : null
				);
			});
		}

		if (Std.isOfType(o, flixel.math.FlxPoint.FlxBasePoint)) {
			if (f == 'copyFrom' || f == 'copyFromFlash') {
				return function(p:Dynamic):Dynamic {
					if (p != null) {
						var pt:flixel.math.FlxPoint.FlxBasePoint = cast o;
						pt.set(p.x, p.y);
					}
					return o;
				};
			}
			if (f == 'copyTo') {
				return function(?p:Dynamic):Dynamic {
					var pt:flixel.math.FlxPoint.FlxBasePoint = cast o;
					var out:flixel.math.FlxPoint.FlxBasePoint = (p != null) ? cast p : flixel.math.FlxPoint.get();
					out.set(pt.x, pt.y);
					return out;
				};
			}
			if (f == 'copyToFlash') {
				return function(?p:Dynamic):Dynamic {
					var pt:flixel.math.FlxPoint.FlxBasePoint = cast o;
					var out:openfl.geom.Point = (p != null) ? cast p : new openfl.geom.Point();
					out.setTo(pt.x, pt.y);
					return out;
				};
			}
		}

		if (Std.isOfType(o, CneSaveDataProxy)) {
			var sp:CneSaveDataProxy = cast o;
			if (f == 'flush') return function(?minFileSize:Int = 0) return sp.flush(minFileSize);
			if (f == 'data') return o;
			if (f == 'name') return sp.name;
			if (f == 'path') return sp.path;
			if (f == 'isBound') return sp.isBound;
			return sp.getProp(f);
		}
		#if VIDEOS_ALLOWED
		if (f == 'mute' && Std.isOfType(o, hxvlc.openfl.Video)) {
			return cast(o, hxvlc.openfl.Video).volume <= 0;
		}
		#end
		if (Std.isOfType(o, CneScriptedClassStaticProxy)) {
			return cast(o, CneScriptedClassStaticProxy).getStaticField(f);
		}
		var so:CneScriptedObject = Std.isOfType(o, CneScriptedObject)
			? cast o
			: CneScriptedClassManager.getScriptedOwner(o);
		if (so != null) {
			var getter = so.__fields.get('get_' + f);
			if (Reflect.isFunction(getter) && !so.__activeGetters.exists(f)) {
				so.__activeGetters.set(f, true);
				var res:Dynamic = null;
				try { res = Reflect.callMethod(so, getter, []); } catch (_:Dynamic) {}
				so.__activeGetters.remove(f);
				return res;
			}
			if (so.__fields.exists(f)) {
				if (so.__interp != null && so.__interp.variables.exists(f))
					return so.__interp.variables.get(f);
				return so.__fields.get(f);
			}
			if (so.__base != null) {
				if (Std.isOfType(so.__base, CneShader) && !Reflect.hasField(so.__base, f))
					return cast(so.__base, CneShader).hget(f);
				return Reflect.getProperty(so.__base, f);
			}
			if (Std.isOfType(o, CneScriptedObject)) return null;
		}
		if (Std.isOfType(o, CneShader)) {
			if (f == 'data') return cast(o, CneShader).shaderData;
			if (f == 'hget' || f == 'hset' || f == 'isIdentity' || f == 'shaderData' || f == 'path'
				|| f == 'fragmentPrefix' || f == 'vertexPrefix')
				return Reflect.getProperty(o, f);
			var sh:CneShader = cast o;
			var hasStd = Reflect.hasField(sh, f);
			if (hasStd) return Reflect.getProperty(sh, f);
			return sh.hget(f);
		}
		if (f == 'animation' && Std.isOfType(o, CneCharacter)) {
			var ch:CneCharacter = cast o;
			if (ch.onlineSkinDelegate != null && !ch.onlineSkinDelegate.isAnimateAtlas && ch.onlineSkinDelegate.animation != null)
				return ch.onlineSkinDelegate.animation;
		}
		if (Std.isOfType(o, FlxSprite) && Std.isOfType(o, CneSprite)) {
			var cs:CneSprite = cast o;
			if (!Reflect.hasField(cs, f)) {
				// avoid stealing native FlxSprite fields; check extra map fallback
				var prop = try Reflect.getProperty(o, f) catch (_:Dynamic) null;
				if (prop != null) return prop;
				if (cs.extra != null && cs.extra.exists(f)) return cs.extra.get(f);
			}
		}
		if (Std.isOfType(o, flixel.animation.FlxAnimationController) && (f == 'onPlay' || f == 'onFrameChange')) {
			var ctrl:flixel.animation.FlxAnimationController = cast o;
			var isPlay = (f == 'onPlay');
			var map = isPlay ? animOnPlaySignals : animOnFrameSignals;
			var sig = map.get(ctrl);
			if (sig == null) {
				sig = new CneDynamicSignal1<String>();
				map.set(ctrl, sig);
				var prevCb = ctrl.callback;
				ctrl.callback = function(name:String, frameNumber:Int, frameIndex:Int):Void {
					if (prevCb != null) prevCb(name, frameNumber, frameIndex);
					if (!isPlay || frameNumber == 0) {
						try { sig.dispatch(name); } catch (_:Dynamic) {}
					}
				};
			}
			return sig;
		}
		if (Std.isOfType(o, openfl.display.DisplayObject)) {
			var dobj:openfl.display.DisplayObject = cast o;
			switch (f) {
				case '__cacheAsBitmap': return dobj.__cacheAsBitmap;
				case '__cacheAsBitmapMatrix': return dobj.__cacheAsBitmapMatrix;
				case '__cacheBitmap': return dobj.__cacheBitmap;
				case '__cacheBitmapData': return dobj.__cacheBitmapData;
				case '__cacheBitmapRenderer': return dobj.__cacheBitmapRenderer;
			}
		}
		if (Std.isOfType(o, flixel.FlxCamera)) {
			if (f == '_filters') return cast(o, flixel.FlxCamera).filters;
			if (!(Std.isOfType(o, CneCamera) || Std.isOfType(o, CneHudCamera))) {
				if (f == 'addShader') return function(s:Dynamic) CNECompact.addCameraFilter(cast o, s);
				if (f == 'removeShader') return function(s:Dynamic) CNECompact.removeCameraFilter(cast o, s);
			}
		}
		if (Std.isOfType(o, Xml)) {
			var rawXml:Xml = cast o;
			if (f == 'nodeName') return (rawXml.nodeType == Xml.Element) ? rawXml.nodeName : null;
			if (f == 'nodeValue') return (rawXml.nodeType == Xml.Element || rawXml.nodeType == Xml.Document) ? null : rawXml.nodeValue;
		}
		return super.get(o, f);
	}

	override function set(o:Dynamic, f:String, v:Dynamic):Dynamic {
		if (o == null) return v;
		if (Std.isOfType(o, openfl.display.DisplayObject)) {
			var dobj:openfl.display.DisplayObject = cast o;
			switch (f) {
				case '__cacheAsBitmap':
					var want = (v == true);
					if (dobj.cacheAsBitmap != want) dobj.cacheAsBitmap = want;
					return v;
				case '__cacheAsBitmapMatrix': dobj.__cacheAsBitmapMatrix = cast v; return v;
				case '__cacheBitmap': dobj.__cacheBitmap = cast v; return v;
				case '__cacheBitmapData': dobj.__cacheBitmapData = cast v; return v;
				case '__cacheBitmapRenderer': dobj.__cacheBitmapRenderer = cast v; return v;
			}
		}
		if (Std.isOfType(o, flixel.FlxCamera)) {
			if (f == 'scroll' && v == null) return v;
			if (f == '_filters') {
				var cam:flixel.FlxCamera = cast o;
				var rawFlt:Array<BitmapFilter> = (v != null) ? cast v : [];
				var flt:Array<BitmapFilter> = rawFlt;
				if (!Std.isOfType(cam, CneCamera)) {
					flt = [];
					for (item in rawFlt) {
						if (item == null) continue;
						if (Std.isOfType(item, ShaderFilter)) {
							var sf:ShaderFilter = cast item;
							if (Std.isOfType(sf.shader, CneShader) && cast(sf.shader, CneShader).isIdentity()) continue;
						}
						flt.push(item);
					}
				}
				var cur = cam.filters;
				var same = (cur != null && cur.length == flt.length);
				if (same) {
					for (i in 0...flt.length) {
						if (cur[i] != flt[i]) { same = false; break; }
					}
				}
				if (!same) cam.setFilters(flt);
				return v;
			}
			if (Std.isOfType(o, CneHudCamera) && f == 'downscroll') {
				var ds = (v == true);
				cast(o, CneHudCamera).downscroll = ds;
				if (CneSession.instance != null && o == CneSession.instance.camHUD)
					CneSession.instance.downscroll = ds;
				return ds;
			}
		}
		if (Std.isOfType(o, CneSaveDataProxy)) {
			return cast(o, CneSaveDataProxy).setProp(f, v);
		}
		if (Std.isOfType(o, CneScriptedClassStaticProxy)) {
			cast(o, CneScriptedClassStaticProxy).setStaticField(f, v);
			return v;
		}
		var so:CneScriptedObject = Std.isOfType(o, CneScriptedObject)
			? cast o
			: CneScriptedClassManager.getScriptedOwner(o);
		if (so != null) {
			var setter = so.__fields.get('set_' + f);
			if (Reflect.isFunction(setter) && !so.__activeSetters.exists(f)) {
				so.__activeSetters.set(f, true);
				var res:Dynamic = v;
				try { res = Reflect.callMethod(so, setter, [v]); } catch (_:Dynamic) {}
				so.__activeSetters.remove(f);
				return res;
			}
			if (so.__base != null) {
				if (Std.isOfType(so.__base, CneShader) && !Reflect.hasField(so.__base, f)
					&& f != 'glFragmentSource' && f != 'glVertexSource' && f != 'precisionHint'
					&& f != 'fragmentPrefix' && f != 'vertexPrefix') {
					return cast(so.__base, CneShader).hset(f, v);
				}
				if (!so.__fields.exists(f) && hasNativeFieldOrProp(so.__base, f)) {
					var setVal:Dynamic = (f == 'color' || f == 'borderColor') ? toBitInt(v) : v;
					try { Reflect.setProperty(so.__base, f, setVal); return v; } catch (_:Dynamic) {}
				}
			}
			so.__fields.set(f, v);
			if (so.__interp != null) so.__interp.variables.set(f, v);
			if (so.__base != null && Std.isOfType(so.__base, CneText)
				&& (f == 'border1Size' || f == 'border2Size' || f == 'border1Color' || f == 'border2Color' || f == 'borderIterations')) {
				cast(so.__base, CneText).markDirty();
			}
			return v;
		}
		if (Std.isOfType(o, flixel.text.FlxText) && f == 'alignment' && Std.isOfType(v, String)) {
			v = cast(v, String).toLowerCase();
		}
		#if VIDEOS_ALLOWED
		if (f == 'mute' && Std.isOfType(o, hxvlc.openfl.Video)) {
			cast(o, hxvlc.openfl.Video).volume = (v == true) ? 0 : 100;
			return (v == true);
		}
		#end
		if (Std.isOfType(o, CneShader)) {
			if (f == 'glFragmentSource' || f == 'glVertexSource' || f == 'precisionHint'
				|| f == 'fragmentPrefix' || f == 'vertexPrefix') {
				try { Reflect.setProperty(o, f, v); } catch (_:Dynamic) {}
				return v;
			}
			return cast(o, CneShader).hset(f, v);
		}
		return super.set(o, f, v);
	}

	function trySetSessionProp(id:String, v:Dynamic):Bool {
		var target:Dynamic = (parentObj != null) ? parentObj : CneSession.instance;
		if (target == null || !Std.isOfType(target, CneSession)) return false;
		var sess:CneSession = cast target;
		switch (id) {
			case 'introLength': if (v != null) sess.introLength = Std.int(v); return true;
			case 'introSprites': sess.introSprites = cast v; return true;
			case 'introSounds': sess.introSounds = cast v; return true;
			case 'defaultCamZoom': if (v != null) sess.defaultCamZoom = v * 1.0; return true;
			case 'maxCamZoom': if (v != null) sess.maxCamZoom = v * 1.0; return true;
			case 'camZooming': sess.camZooming = (v == true); return true;
			case 'camZoomingInterval': if (v != null) sess.camZoomingInterval = Std.int(v); return true;
			case 'health': if (v != null) sess.health = v * 1.0; return true;
			case 'maxHealth': if (v != null) sess.maxHealth = v * 1.0; return true;
			case 'scrollSpeed': if (v != null) sess.scrollSpeed = v * 1.0; return true;
			case 'healthBar': sess.healthBar = cast v; return true;
			case 'healthBarBG': sess.healthBarBG = cast v; return true;
			case 'iconP1':
				if (sess.iconP1 != null && sess.iconP1.onlineIconLocked) return true;
				sess.iconP1 = cast v;
				if (sess.iconArray != null && sess.iconArray.length > 0) sess.iconArray[0] = sess.iconP1;
				return true;
			case 'iconP2':
				if (sess.iconP2 != null && sess.iconP2.onlineIconLocked) return true;
				sess.iconP2 = cast v;
				if (sess.iconArray != null && sess.iconArray.length > 1) sess.iconArray[1] = sess.iconP2;
				return true;
			case 'iconArray': sess.iconArray = cast v; return true;
			case 'curStage': sess.curStage = (v != null) ? Std.string(v) : ''; return true;
			case 'daPixelZoom':
				var pz:Float = (v != null) ? Std.parseFloat(Std.string(v)) : CneFlags.PIXEL_ART_SCALE;
				if (!Math.isNaN(pz)) CneSession.daPixelZoom = pz;
				return true;
			case 'downscroll': sess.downscroll = (v == true); return true;
			case 'botplay': sess.botplay = (v == true); return true;
			case 'practiceMode': sess.practiceMode = (v == true); return true;
			case 'curCameraTarget': if (v != null) sess.curCameraTarget = Std.int(v); return true;
			case 'comboRatings': sess.comboRatings = cast v; return true;
			case 'hitWindow': if (v != null) sess.hitWindow = Std.int(v); return true;
			default: return false;
		}
	}

	override function assign(e1:crowplexus.hscript.Expr, e2:crowplexus.hscript.Expr):Dynamic {
		switch (crowplexus.hscript.Tools.expr(e1)) {
			case EIdent(id):
				var isExported = (scriptOwner != null && scriptOwner.publicVariables != null
					&& ((scriptOwner.exportedNames != null && scriptOwner.exportedNames.contains(id)) || scriptOwner.publicVariables.exists(id)));
				if (!locals.exists(id)) {
					var v = expr(e2);
					if (variables.exists('this')) {
						var selfObj:Dynamic = variables.get('this');
						if (Std.isOfType(selfObj, CneScriptedObject)) {
							var so:CneScriptedObject = cast selfObj;
							if (!variables.exists(id) && so.__base != null && hasNativeFieldOrProp(so.__base, id)) {
								try {
									Reflect.setProperty(so.__base, id, (id == 'color' || id == 'borderColor') ? toBitInt(v) : v);
									return v;
								} catch (_:Dynamic) {}
							}
						}
					}
					if (!variables.exists(id) && !isExported && trySetSessionProp(id, v)) return v;
					variables.set(id, v);
					if (variables.exists('this')) {
						var selfSync:Dynamic = variables.get('this');
						if (Std.isOfType(selfSync, CneScriptedObject)) {
							var soSync:CneScriptedObject = cast selfSync;
							if (soSync.__fields.exists(id)) soSync.__fields.set(id, v);
						}
					}
					if (isExported) scriptOwner.publicVariables.set(id, v);
					return v;
				} else if (isExported) {
					var v = super.assign(e1, e2);
					variables.set(id, v);
					scriptOwner.publicVariables.set(id, v);
					return v;
				}
			case EField(targetE, f, s):
				var v = expr(e2);
				var obj:Dynamic = null;
				switch (crowplexus.hscript.Tools.expr(targetE)) {
					case EArray(arrExpr, idxExpr):
						var arrVal:Dynamic = expr(arrExpr);
						var idxVal:Dynamic = expr(idxExpr);
						if (arrVal != null && Std.isOfType(arrVal, Array) && idxVal != null) {
							var idx:Int = Std.int(idxVal);
							var rawArr:Array<Dynamic> = cast arrVal;
							obj = (idx >= 0 && idx < rawArr.length) ? rawArr[idx] : null;
							if (obj == null && idx >= rawArr.length && idx >= 0 && idx < CneMultiKey.MAX_KEYS) {
								var sess = CneSession.instance;
								if (sess != null && sess.portedKeyCount > 0 && sess.strumLines != null && sess.strumLines.members != null) {
									for (sl in sess.strumLines.members) {
										if (sl != null && (sl.members : Dynamic) == (rawArr : Dynamic))
											return v;
									}
								}
							}
						} else if (arrVal != null && idxVal != null) {
							obj = isMap(arrVal) ? getMapValue(arrVal, idxVal) : arrVal[idxVal];
						}
					default:
						obj = expr(targetE);
				}
				if (obj == null) {
					if (!s) error(EInvalidAccess(f));
					else return null;
				}
				return set(obj, f, v);
			default:
		}
		return super.assign(e1, e2);
	}

	override function evalAssignOp(op:String, fop:Dynamic->Dynamic->Dynamic, e1:crowplexus.hscript.Expr, e2:crowplexus.hscript.Expr):Dynamic {
		switch (crowplexus.hscript.Tools.expr(e1)) {
			case EIdent(id):
				var isExported = (scriptOwner != null && scriptOwner.publicVariables != null
					&& ((scriptOwner.exportedNames != null && scriptOwner.exportedNames.contains(id)) || scriptOwner.publicVariables.exists(id)));
				if (!locals.exists(id) && !variables.exists(id)) {
					var cur = resolve(id);
					var v = fop(cur, expr(e2));
					if (!variables.exists(id) && !isExported && trySetSessionProp(id, v)) return v;
					variables.set(id, v);
					if (isExported) scriptOwner.publicVariables.set(id, v);
					return v;
				} else if (isExported) {
					var v = super.evalAssignOp(op, fop, e1, e2);
					variables.set(id, v);
					scriptOwner.publicVariables.set(id, v);
					return v;
				}
			default:
		}
		return super.evalAssignOp(op, fop, e1, e2);
	}

	// fix upstream hscript-iris 1.1.3 bug where increment had if (l == null) around updating EIdent
	// making i++ / i-- / ++i / --i a silent NO-OP on all local variables (causing infinite while loops)
	override function increment(e:crowplexus.hscript.Expr, prefix:Bool, delta:Int):Dynamic {
		#if hscriptPos
		curExpr = e;
		var raw = e.e;
		#else
		var raw = e;
		#end
		switch (raw) {
			case EIdent(id):
				var l = locals.get(id);
				var v:Dynamic = (l == null) ? resolve(id) : l.r;
				var next:Dynamic = v + delta;
				if (l != null) {
					if (l.const != true) l.r = next;
					else error(ECustom("Cannot reassign final, for constant expression -> " + id));
				} else if (!trySetSessionProp(id, next)) {
					setVar(id, next);
					if (variables.exists('this')) {
						var selfInc:Dynamic = variables.get('this');
						if (Std.isOfType(selfInc, CneScriptedObject)) {
							var soInc:CneScriptedObject = cast selfInc;
							if (soInc.__fields.exists(id)) soInc.__fields.set(id, next);
						}
					}
					if (scriptOwner != null && scriptOwner.publicVariables != null
						&& ((scriptOwner.exportedNames != null && scriptOwner.exportedNames.contains(id)) || scriptOwner.publicVariables.exists(id))) {
						scriptOwner.publicVariables.set(id, next);
					}
				}
				return prefix ? next : v;
			default:
				return super.increment(e, prefix, delta);
		}
	}

	function matchSwitchPattern(pat:crowplexus.hscript.Expr, val:Dynamic):Bool {
		if (pat == null) return false;
		switch (crowplexus.hscript.Tools.expr(pat)) {
			case EIdent("_"):
				return false;
			case EBinop("|", lhs, rhs):
				return matchSwitchPattern(lhs, val) || matchSwitchPattern(rhs, val);
			default:
				return expr(pat) == val;
		}
	}

	var _whileGuardStack:Array<{cond:crowplexus.hscript.Expr, count:Int}> = [];

	override function whileLoop(econd:crowplexus.hscript.Expr, e:crowplexus.hscript.Expr) {
		_whileGuardStack.push({cond: econd, count: 0});
		try {
			super.whileLoop(econd, e);
		} catch (ex:Dynamic) {
			_whileGuardStack.pop();
			rethrow(ex);
		}
		_whileGuardStack.pop();
	}

	override function expr(e:crowplexus.hscript.Expr):Dynamic {
		if (e != null) {
			if (_whileGuardStack.length > 0) {
				var top = _whileGuardStack[_whileGuardStack.length - 1];
				if (e == top.cond) {
					top.count++;
					if (top.count > 200000) {
						var ln = #if hscriptPos (e.line) #else 0 #end;
						backend.DebugTrace.code('ERR:LOOP_GUARD', (scriptOwner != null ? scriptOwner.fileName : '?') + ':' + ln);
						return false;
					}
				}
			}
			switch (crowplexus.hscript.Tools.expr(e)) {
				case ECall(fe, argExprs):
					if (fe != null) {
						switch (crowplexus.hscript.Tools.expr(fe)) {
							case EField(targetE, m, _) if (targetE != null && m != null):
								switch (crowplexus.hscript.Tools.expr(targetE)) {
									case EIdent("super") if (variables.exists('this')):
										var selfObj:Dynamic = variables.get('this');
										if (Std.isOfType(selfObj, CneScriptedObject)) {
											var base:Dynamic = cast(selfObj, CneScriptedObject).__base;
											if (base != null) {
												var evalArgs:Array<Dynamic> = [for (ae in argExprs) expr(ae)];
												if (m == 'draw') {
													if (Std.isOfType(base, CneText)) { cast(base, CneText).__cneSuperDraw(); return null; }
													if (Std.isOfType(base, CneSprite)) { cast(base, CneSprite).__cneSuperDraw(); return null; }
												}
												var bfn:Dynamic = try Reflect.getProperty(base, m) catch (_:Dynamic) null;
												if (bfn != null && Reflect.isFunction(bfn))
													return Reflect.callMethod(base, bfn, evalArgs);
												return null;
											}
										}
									default:
								}
							default:
						}
					}
				case EFunction(params, fexpr, name, _):
					var capturedLocals = duplicate(locals);
					var me = this;
					var minParams = 0;
					for (p in params) {
						if (!(p.opt == true || p.value != null)) minParams++;
					}
					var fn = function(args:Array<Dynamic>) {
						var supplied:Array<Dynamic> = (args != null) ? args : [];
						if (supplied.length < minParams) {
							var str = "Invalid number of parameters. Got " + supplied.length + ", required " + minParams;
							if (name != null) str += " for function '" + name + "'";
							error(ECustom(str));
						}
						var finalArgs:Array<Dynamic> = [];
						var extraParams = supplied.length - minParams;
						var pos = 0;
						for (p in params) {
							var isOpt = (p.opt == true || p.value != null);
							if (isOpt) {
								if (extraParams > 0 && pos < supplied.length) {
									var av = supplied[pos++];
									extraParams--;
									finalArgs.push((av == null && p.value != null) ? me.expr(p.value) : av);
								} else {
									finalArgs.push(p.value != null ? me.expr(p.value) : null);
								}
							} else {
								finalArgs.push(pos < supplied.length ? supplied[pos++] : null);
							}
						}
						var old = me.locals, oldDepth = me.depth;
						me.depth++;
						me.locals = me.duplicate(capturedLocals);
						for (i in 0...params.length)
							me.locals.set(params[i].name, {r: finalArgs[i], const: false});
						var r:Dynamic = null;
						var oldDecl = declared.length;
						if (inTry) {
							try {
								r = me.exprReturn(fexpr);
							} catch (err:Dynamic) {
								me.restore(oldDecl);
								me.locals = old;
								me.depth = oldDepth;
								rethrow(err);
							}
						} else if (oldDepth == 0) {
							try {
								r = me.exprReturn(fexpr);
							} catch (err:Dynamic) {
								me.restore(oldDecl);
								me.locals = old;
								me.depth = oldDepth;
								var errMsg = Std.string(err);
								var ownerName:String = (me.scriptOwner != null && me.scriptOwner.path != null) ? me.scriptOwner.path.split('/').pop() : 'hscript';
								var dedupKey = ownerName + '|' + errMsg;
								if (CneInterp._cbErrLogged.length < 40 && CneInterp._cbErrLogged.indexOf(dedupKey) < 0) {
									CneInterp._cbErrLogged.push(dedupKey);
									backend.DebugTrace.code('ERR:CNE_CB', ownerName + (name != null ? ('::' + name) : '') + ' -> ' + errMsg);
								}
								return null;
							}
						} else {
							r = me.exprReturn(fexpr);
						}
						restore(oldDecl);
						me.locals = old;
						me.depth = oldDepth;
						return r;
					};
					var f:Dynamic = Reflect.makeVarArgs(fn);
					if (name != null) {
						if (depth == 0) {
							variables.set(name, f);
						} else {
							declared.push({n: name, old: locals.get(name)});
							var ref:crowplexus.hscript.LocalVar = {r: f, const: false};
							locals.set(name, ref);
							capturedLocals.set(name, ref);
						}
					}
					return f;
				case ESwitch(es, cases, def):
					var val:Dynamic = expr(es);
					var matched = false;
					for (c in cases) {
						for (v in c.values) {
							if (matchSwitchPattern(v, val) && (c.ifExpr == null || expr(c.ifExpr) == true)) {
								matched = true;
								break;
							}
						}
						if (matched) {
							val = expr(c.expr);
							break;
						}
					}
					if (!matched) val = (def == null) ? null : expr(def);
					return val;
				case EVar(n, t, v, _) if (depth == 0):
					var val:Dynamic = (v == null) ? null : expr(v);
					// var m:Map<K,V> = []; - hscript parses [] as an array; CNE/Haxe treat it as a map
					if (val != null && Std.isOfType(val, Array) && (val : Array<Dynamic>).length == 0 && t != null) {
						switch (t) {
							case CTPath(tp) if (tp != null && (tp.name == 'Map' || tp.name == 'StringMap' || tp.name == 'IntMap')):
								var isInt = tp.name == 'IntMap';
								if (!isInt && tp.params != null && tp.params.length > 0) {
									switch (tp.params[0]) {
										case CTPath(kp) if (kp != null && kp.name == 'Int'): isInt = true;
										default:
									}
								}
								val = isInt ? cast new haxe.ds.IntMap<Dynamic>() : cast new haxe.ds.StringMap<Dynamic>();
							default:
						}
					}
					variables.set(n, val);
					return null;
				default:
			}
		}
		return super.expr(e);
	}

	public static function toBitInt(v:Dynamic):Int {
		if (v == null || v == false) return 0;
		if (v == true) return 1;
		if (Std.isOfType(v, Int)) return cast v;
		if (Std.isOfType(v, Float)) {
			var f:Float = cast v;
			if (!Math.isFinite(f)) return 0;
			var t:Float = (f >= 0.0) ? Math.floor(f) : Math.ceil(f);
			var m:Float = t % 4294967296.0;
			if (m >= 2147483648.0) m -= 4294967296.0;
			else if (m < -2147483648.0) m += 4294967296.0;
			return Std.int(m);
		}
		var s:String = Std.string(v).trim();
		if (s.startsWith('#')) s = '0x' + s.substr(1);
		var p = Std.parseInt(s);
		return p != null ? p : 0;
	}

	override function initOps() {
		super.initOps();
		inline function needSafe(a:Dynamic, b:Dynamic):Bool {
			return a == null || b == null || Std.isOfType(a, Bool) || Std.isOfType(b, Bool) || Std.isOfType(a, Float) || Std.isOfType(b, Float) || Std.isOfType(a, String) || Std.isOfType(b, String);
		}
		binops.set("&", function(e1, e2) {
			var a:Dynamic = expr(e1);
			var b:Dynamic = expr(e2);
			return needSafe(a, b) ? (toBitInt(a) & toBitInt(b)) : ((a : Int) & (b : Int));
		});
		binops.set("|", function(e1, e2) {
			var a:Dynamic = expr(e1);
			var b:Dynamic = expr(e2);
			return needSafe(a, b) ? (toBitInt(a) | toBitInt(b)) : ((a : Int) | (b : Int));
		});
		binops.set("^", function(e1, e2) {
			var a:Dynamic = expr(e1);
			var b:Dynamic = expr(e2);
			return needSafe(a, b) ? (toBitInt(a) ^ toBitInt(b)) : ((a : Int) ^ (b : Int));
		});
	}

	override function fcall(o:Dynamic, f:String, args:Array<Dynamic>):Dynamic {
		if (o == null) return null;
		if ((f == 'getPixel32' || f == 'getPixel') && Std.isOfType(o, openfl.display.BitmapData)) {
			var bmpPx:openfl.display.BitmapData = cast o;
			var pxX:Int = (args != null && args.length > 0 && args[0] != null) ? Std.int(args[0]) : 0;
			var pxY:Int = (args != null && args.length > 1 && args[1] != null) ? Std.int(args[1]) : 0;
			return Paths.readBitmapPixel(bmpPx, pxX, pxY, f == 'getPixel32');
		}
		#if sys
		if (o == Sys && f == 'exit' && (args == null || args.length == 0)) {
			Sys.exit(0);
			return null;
		}
		#end
		if (o == flixel.util.FlxTimer && f == 'wait' && args != null && args.length >= 2) {
			var delay:Float = (args[0] != null) ? Std.parseFloat(Std.string(args[0])) : 0.0;
			var cb:Dynamic = args[1];
			return new flixel.util.FlxTimer().start(Math.isNaN(delay) ? 0.0 : delay, function(_) {
				if (cb != null && Reflect.isFunction(cb)) Reflect.callMethod(null, cb, []);
			});
		}
		if (o == flixel.FlxG && (f == 'switchState' || f == 'resetState')) {
			// Hard online guard: CNE scripts must never hijack an active online match into custom mod menus or state resets.
			if (online.OnlineManager.isInMatch()) {
				backend.DebugTrace.code('WARN:CNE_ONLINE_BLOCK', f);
				return null;
			}
			if (f == 'resetState') {
				CneModState._switchGen++;
				MusicBeatState.resetState();
				return null;
			}
			if (args != null && args.length >= 1 && args[0] != null) {
				if (Std.isOfType(args[0], CneDummyStateStub)) {
					return null;
				}
				if (Std.isOfType(args[0], flixel.FlxState)) {
					var targetState:flixel.FlxState = cast args[0];
					CneModState._switchGen++;
					if (Std.isOfType(targetState, states.PlayState)) {
						if (CNECompact.hasPendingSong()) {
							states.LoadingState.prepareToCodenameSong();
							states.LoadingState.loadAndSwitchState(targetState, true);
						} else {
							MusicBeatState.switchState(targetState);
						}
						return null;
					}
					if (CNECompact.inModMenuMode) {
						var redirected = CNECompact.redirectStateInModMenu(targetState);
						if (redirected != null) targetState = redirected;
						// Preserve pendingChart when transitioning through pre-song CneModStates (e.g. StartCredits / EnterSongCutscene).
						if (!Std.isOfType(targetState, CneModState)) {
							states.PlayState.chartingMode = false;
							CNECompact.clearPendingSong();
						}
						MusicBeatState.switchState(targetState);
						return null;
					}
					// Normal Freeplay/Story mode (outside Beta Mod Menu): keep CNE song scripts from pulling the user into a mod menu.
					if (Std.isOfType(targetState, CneModState) && CneSession.instance != null) {
						states.PlayState.chartingMode = false;
						CNECompact.clearPendingSong();
						Paths.playMenuMusic();
						if (states.PlayState.isStoryMode)
							MusicBeatState.switchState(new states.StoryMenuState());
						else
							MusicBeatState.switchState(new states.FreeplayState());
						return null;
					}
					if (!Std.isOfType(targetState, CneModState)) {
						states.PlayState.chartingMode = false;
						CNECompact.clearPendingSong();
					}
					MusicBeatState.switchState(targetState);
					return null;
				}
			}
		}
		if (Std.isOfType(o, flixel.FlxCamera) && (f == 'addShader' || f == 'removeShader')) {
			var camSh:flixel.FlxCamera = cast o;
			var shObj:Dynamic = (args != null && args.length > 0) ? args[0] : null;
			if (f == 'addShader') CNECompact.addCameraFilter(camSh, shObj);
			else CNECompact.removeCameraFilter(camSh, shObj);
			return null;
		}
		if (Std.isOfType(o, flixel.FlxCamera) && (f == 'flash' || f == 'fade' || f == 'shake')) {
			var cam:flixel.FlxCamera = cast o;
			if (f == 'flash') {
				var col:Int = (args != null && args.length > 0 && args[0] != null) ? toBitInt(args[0]) : 0xFFFFFFFF;
				var dur:Float = (args != null && args.length > 1 && args[1] != null) ? Std.parseFloat(Std.string(args[1])) : 1.0;
				if (Math.isNaN(dur) || dur <= 0) dur = 1.0;
				var cb:Void->Void = (args != null && args.length > 2 && Reflect.isFunction(args[2])) ? function() Reflect.callMethod(null, args[2], []) : null;
				var force:Bool = (args != null && args.length > 3 && args[3] == true);
				backend.DebugTrace.code('CNE:FLASH', 'col=0x' + StringTools.hex(col, 8) + ' dur=' + dur + ' vis=' + cam.visible + ' flt=' + (cam.filters != null ? cam.filters.length : 0));
				cam.flash(col, dur, cb, force);
				return null;
			} else if (f == 'fade') {
				var col:Int = (args != null && args.length > 0 && args[0] != null) ? Std.int(args[0]) : 0xFF000000;
				var dur:Float = (args != null && args.length > 1 && args[1] != null) ? Std.parseFloat(Std.string(args[1])) : 1.0;
				if (Math.isNaN(dur) || dur <= 0) dur = 1.0;
				var fadeIn:Bool = (args != null && args.length > 2 && args[2] == true);
				var cb:Void->Void = (args != null && args.length > 3 && Reflect.isFunction(args[3])) ? function() Reflect.callMethod(null, args[3], []) : null;
				var force:Bool = (args != null && args.length > 4 && args[4] == true);
				cam.fade(col, dur, fadeIn, cb, force);
				return null;
			} else if (f == 'shake') {
				var intensity:Float = (args != null && args.length > 0 && args[0] != null) ? Std.parseFloat(Std.string(args[0])) : 0.05;
				var dur:Float = (args != null && args.length > 1 && args[1] != null) ? Std.parseFloat(Std.string(args[1])) : 0.5;
				if (Math.isNaN(intensity)) intensity = 0.05;
				if (Math.isNaN(dur) || dur <= 0) dur = 0.5;
				var cb:Void->Void = (args != null && args.length > 2 && Reflect.isFunction(args[2])) ? function() Reflect.callMethod(null, args[2], []) : null;
				var force:Bool = (args == null || args.length <= 3 || args[3] != false);
				cam.shake(intensity, dur, cb, force);
				return null;
			}
		}
		// null-safe add/insert/remove so scripts passing uninitialized sprites never crash FlxTypedGroup
		if (f == 'loadGraphic' && Std.isOfType(o, flixel.FlxSprite) && args != null && args.length >= 1 && Std.isOfType(args[0], String)) {
			var g = CnePaths.getGraphic(cast args[0]);
			if (g != null) {
				var patched = args.copy();
				patched[0] = g;
				return super.fcall(o, f, patched);
			}
		}
		if (o == flixel.FlxG.sound && (f == 'play' || f == 'playMusic' || f == 'load') && args != null && args.length >= 1 && Std.isOfType(args[0], String)) {
			var s = CneAssets.getSound(cast args[0], f == 'playMusic');
			if (s != null) {
				var patched = args.copy();
				patched[0] = s;
				return super.fcall(o, f, patched);
			}
		}
		if (f == 'loadEmbedded' && Std.isOfType(o, flixel.sound.FlxSound) && args != null && args.length >= 1 && Std.isOfType(args[0], String)) {
			var s = CneAssets.getSound(cast args[0], false);
			if (s != null) {
				var patched = args.copy();
				patched[0] = s;
				return super.fcall(o, f, patched);
			}
		}
		if ((f == 'insert' || f == 'add' || f == 'remove') && args != null) {
			if (f == 'insert' && args.length >= 2 && args[1] == null) return null;
			if ((f == 'add' || f == 'remove') && args.length >= 1 && args[0] == null) return null;
			if (o == flixel.FlxG.cameras && args.length >= 1 && Std.isOfType(args[0], flixel.FlxCamera)) {
				var cam:flixel.FlxCamera = cast args[0];
				if (cam.flashSprite == null) return cam;
				if (f == 'insert' && args.length >= 2) {
					var targetIdx:Int = Std.int(args[1]);
					var isDef:Bool = (args.length >= 3 && args[2] == true);
					var list = flixel.FlxG.cameras.list;
					if (targetIdx < 0) targetIdx = 0;
					if (targetIdx > list.length) targetIdx = list.length;
					if (list.contains(cam)) flixel.FlxG.cameras.remove(cam, false);
					if (targetIdx >= list.length) {
						return flixel.FlxG.cameras.add(cam, isDef);
					}
					var tail:Array<flixel.FlxCamera> = [];
					var tailDefs:Array<Bool> = [];
					for (ti in targetIdx...list.length) {
						var tc = list[ti];
						tail.push(tc);
						tailDefs.push(@:privateAccess (flixel.FlxG.cameras.defaults != null && flixel.FlxG.cameras.defaults.contains(tc)));
					}
					for (tc in tail) flixel.FlxG.cameras.remove(tc, false);
					flixel.FlxG.cameras.add(cam, isDef);
					for (ti in 0...tail.length) flixel.FlxG.cameras.add(tail[ti], tailDefs[ti]);
					return cam;
				}
			}
		}
		if (o == flixel.FlxG.random && args != null && args.length >= 1) {
			if (f == 'getObject') {
				if (Std.isOfType(args[0], Array)) {
					var arr:Array<Dynamic> = cast args[0];
					if (arr == null || arr.length == 0) return null;
					var startIdx:Int = (args.length >= 3 && args[2] != null) ? Std.int(args[2]) : 0;
					var endIdx:Int = (args.length >= 4 && args[3] != null) ? Std.int(args[3]) : (arr.length - 1);
					if (startIdx < 0) startIdx = 0;
					if (endIdx >= arr.length) endIdx = arr.length - 1;
					if (endIdx < startIdx) return null;
					var weights:Array<Dynamic> = (args.length >= 2 && Std.isOfType(args[1], Array)) ? cast args[1] : null;
					if (weights != null && weights.length > 0) {
						var total:Float = 0.0;
						for (wi in startIdx...endIdx + 1) {
							var wf:Float = (wi < weights.length && weights[wi] != null) ? Std.parseFloat(Std.string(weights[wi])) : 0.0;
							if (!Math.isNaN(wf) && wf > 0) total += wf;
						}
						if (total > 0.0) {
							var pick:Float = flixel.FlxG.random.float(0.0, total);
							var acc:Float = 0.0;
							for (wi in startIdx...endIdx + 1) {
								var wf:Float = (wi < weights.length && weights[wi] != null) ? Std.parseFloat(Std.string(weights[wi])) : 0.0;
								if (!Math.isNaN(wf) && wf > 0) acc += wf;
								if (pick <= acc) return arr[wi];
							}
						}
					}
					return arr[flixel.FlxG.random.int(startIdx, endIdx)];
				}
			} else if (f == 'shuffle') {
				if (Std.isOfType(args[0], Array)) {
					var arr:Array<Dynamic> = cast args[0];
					if (arr != null && arr.length > 1) {
						var idx:Int = arr.length - 1;
						while (idx > 0) {
							var j:Int = flixel.FlxG.random.int(0, idx);
							var tmp:Dynamic = arr[idx];
							arr[idx] = arr[j];
							arr[j] = tmp;
							idx--;
						}
					}
					return null;
				}
			}
		}
		if (o == haxe.Json || o == CneJsonHelper) {
			if (f == 'parse') return (args != null && args.length > 0) ? CneJsonHelper.parse(args[0] != null ? Std.string(args[0]) : null) : null;
			if (f == 'stringify') return CneJsonHelper.stringify(args != null && args.length > 0 ? args[0] : null, args != null && args.length > 1 ? args[1] : null, args != null && args.length > 2 ? args[2] : null);
		}
		if (Std.isOfType(o, Xml)) {
			var rawXml:Xml = cast o;
			switch (f) {
				case 'exists': return (args != null && args.length > 0) ? rawXml.exists(Std.string(args[0])) : false;
				case 'get': return (args != null && args.length > 0) ? rawXml.get(Std.string(args[0])) : null;
				case 'set': if (args != null && args.length >= 2) rawXml.set(Std.string(args[0]), Std.string(args[1])); return null;
				case 'remove': if (args != null && args.length > 0) rawXml.remove(Std.string(args[0])); return null;
				case 'elements': return rawXml.elements();
				case 'elementsNamed': return (args != null && args.length > 0) ? rawXml.elementsNamed(Std.string(args[0])) : rawXml.elements();
				case 'attributes': return rawXml.attributes();
				case 'firstElement': return rawXml.firstElement();
				case 'firstChild': return rawXml.firstChild();
				case 'iterator': return rawXml.iterator();
			}
		}
		if (Std.isOfType(o, haxe.ds.StringMap)) {
			var mp:haxe.ds.StringMap<Dynamic> = cast o;
			switch (f) {
				case 'get': return (args != null && args.length > 0) ? mp.get(args[0]) : null;
				case 'set': if (args != null && args.length >= 2) mp.set(args[0], args[1]); return null;
				case 'exists': return (args != null && args.length > 0) ? mp.exists(args[0]) : false;
				case 'remove': return (args != null && args.length > 0) ? mp.remove(args[0]) : false;
				case 'keys': return mp.keys();
				case 'iterator': return mp.iterator();
				case 'clear': mp.clear(); return null;
				case 'copy': return mp.copy();
			}
		}
		if (Std.isOfType(o, haxe.ds.IntMap)) {
			var mp:haxe.ds.IntMap<Dynamic> = cast o;
			switch (f) {
				case 'get': return (args != null && args.length > 0) ? mp.get(Std.int(args[0])) : null;
				case 'set': if (args != null && args.length >= 2) mp.set(Std.int(args[0]), args[1]); return null;
				case 'exists': return (args != null && args.length > 0) ? mp.exists(Std.int(args[0])) : false;
				case 'remove': return (args != null && args.length > 0) ? mp.remove(Std.int(args[0])) : false;
				case 'keys': return mp.keys();
				case 'iterator': return mp.iterator();
				case 'clear': mp.clear(); return null;
				case 'copy': return mp.copy();
			}
		}
		if (Std.isOfType(o, haxe.ds.ObjectMap) || Std.isOfType(o, haxe.Constraints.IMap)) {
			var mp:haxe.Constraints.IMap<Dynamic, Dynamic> = cast o;
			switch (f) {
				case 'get': return (args != null && args.length > 0) ? mp.get(args[0]) : null;
				case 'set': if (args != null && args.length >= 2) mp.set(args[0], args[1]); return null;
				case 'exists': return (args != null && args.length > 0) ? mp.exists(args[0]) : false;
				case 'remove': return (args != null && args.length > 0) ? mp.remove(args[0]) : false;
				case 'keys': return mp.keys();
				case 'iterator': return mp.iterator();
				case 'clear': mp.clear(); return null;
				case 'copy': return mp.copy();
			}
		}
		if (Std.isOfType(o, Array)) {
			var arr:Array<Dynamic> = cast o;
			switch (f) {
				case 'indexOf': return (args != null && args.length > 0) ? arr.indexOf(args[0], args.length > 1 ? Std.int(args[1]) : 0) : -1;
				case 'lastIndexOf': return (args != null && args.length > 0) ? arr.lastIndexOf(args[0], args.length > 1 ? Std.int(args[1]) : arr.length - 1) : -1;
				case 'contains': return (args != null && args.length > 0) ? arr.contains(args[0]) : false;
				case 'push': return (args != null && args.length > 0) ? arr.push(args[0]) : arr.length;
				case 'pop': return arr.pop();
				case 'shift': return arr.shift();
				case 'unshift': if (args != null && args.length > 0) arr.unshift(args[0]); return null;
				case 'insert': if (args != null && args.length >= 2) arr.insert(Std.int(args[0]), args[1]); return null;
				case 'remove': return (args != null && args.length > 0) ? arr.remove(args[0]) : false;
				case 'slice': return arr.slice(args != null && args.length > 0 ? Std.int(args[0]) : 0, (args != null && args.length > 1 && args[1] != null) ? Std.int(args[1]) : null);
				case 'splice': return (args != null && args.length >= 2) ? arr.splice(Std.int(args[0]), Std.int(args[1])) : [];
				case 'reverse': arr.reverse(); return null;
				case 'join': return arr.join(args != null && args.length > 0 ? Std.string(args[0]) : ',');
				case 'concat': return (args != null && args.length > 0 && args[0] != null) ? arr.concat(cast args[0]) : arr.copy();
				case 'copy': return arr.copy();
				case 'resize': if (args != null && args.length > 0) arr.resize(Std.int(args[0])); return null;
				case 'sort':
					if (args != null && args.length > 0 && Reflect.isFunction(args[0])) {
						var cmp = args[0];
						arr.sort(function(a, b) return Std.int(Reflect.callMethod(null, cmp, [a, b])));
					}
					return null;
				case 'filter':
					if (args != null && args.length > 0 && Reflect.isFunction(args[0])) {
						var fn = args[0];
						return arr.filter(function(x) return Reflect.callMethod(null, fn, [x]) == true);
					}
					return arr.copy();
				case 'map':
					if (args != null && args.length > 0 && Reflect.isFunction(args[0])) {
						var fn = args[0];
						return [for (x in arr) Reflect.callMethod(null, fn, [x])];
					}
					return arr.copy();
			}
		}
		var so:CneScriptedObject = Std.isOfType(o, CneScriptedObject)
			? cast o
			: CneScriptedClassManager.getScriptedOwner(o);
		if (so != null) {
			var fn = so.__fields.get(f);
			if (Reflect.isFunction(fn)) return Reflect.callMethod(so, fn, args != null ? args : []);
			if (so.__base != null) {
				var bfn = Reflect.getProperty(so.__base, f);
				if (bfn != null) return Reflect.callMethod(so.__base, bfn, args != null ? args : []);
			}
			return null;
		}
		if (Std.isOfType(o, CneScriptedClassStaticProxy)) {
			return cast(o, CneScriptedClassStaticProxy).callStatic(f, args);
		}
		return super.fcall(o, f, args);
	}

	override function cnew(cl:String, args:Array<Dynamic>):Dynamic {
		#if sys
		if (cl == 'sys.io.Process' || cl == 'Process'
			|| (imports.exists(cl) && imports.get(cl) == sys.io.Process)
			|| (variables.exists(cl) && variables.get(cl) == sys.io.Process)) {
			CneHScript.validateProcessSpawn(args);
		}
		#end
		var resolvedCam = (cl == 'FlxCamera' || cl == 'flixel.FlxCamera')
			|| (imports.exists(cl) && imports.get(cl) == flixel.FlxCamera)
			|| (variables.exists(cl) && variables.get(cl) == flixel.FlxCamera);
		if (resolvedCam) {
			var cx:Int = (args != null && args.length > 0 && args[0] != null) ? Std.int(args[0]) : 0;
			var cy:Int = (args != null && args.length > 1 && args[1] != null) ? Std.int(args[1]) : 0;
			var cw:Int = (args != null && args.length > 2 && args[2] != null) ? Std.int(args[2]) : 0;
			var ch:Int = (args != null && args.length > 3 && args[3] != null) ? Std.int(args[3]) : 0;
			var cz:Float = (args != null && args.length > 4 && args[4] != null) ? args[4] * 1.0 : 0.0;
			return new CneCamera(cx, cy, cw, ch, cz);
		}
		if (cl == 'Access' || cl == 'haxe.xml.Access') {
			return (args != null && args.length > 0 && args[0] != null) ? new Access(cast args[0]) : null;
		}
		if (cl == 'FlxPoint' || cl == 'flixel.math.FlxPoint') {
			var px:Float = (args != null && args.length > 0 && args[0] != null) ? args[0] * 1.0 : 0.0;
			var py:Float = (args != null && args.length > 1 && args[1] != null) ? args[1] * 1.0 : 0.0;
			return FlxPoint.get(px, py);
		}
		if (cl == 'FlxSignal' || cl == 'flixel.util.FlxSignal') {
			return new FlxSignal();
		}
		if (cl == 'TextField' || cl == 'openfl.text.TextField') {
			var tf = new openfl.text.TextField();
			if (args != null && args.length >= 4 && args[3] != null) tf.text = Std.string(args[3]);
			return tf;
		}
		if (cl == 'FunkinText' || cl == 'CneText' || cl == 'FlxText' || cl == 'flixel.text.FlxText' || cl == 'funkin.backend.FunkinText') {
			var txArgs:Array<Dynamic> = args != null ? args.copy() : [];
			if (txArgs.length >= 4 && txArgs[3] != null && !Std.isOfType(txArgs[3], String))
				txArgs[3] = Std.string(txArgs[3]);
			var txCls:Dynamic = (cl == 'FlxText' || cl == 'flixel.text.FlxText') ? flixel.text.FlxText : CneText;
			return Type.createInstance(txCls, txArgs);
		}
		if (cl == 'PlayState' || cl == 'funkin.game.PlayState' || cl == 'codename.game.PlayState') {
			return new states.PlayState();
		}
		if (cl == 'OptionsMenu' || cl == 'funkin.options.OptionsMenu' || cl == 'codename.options.OptionsMenu') {
			return new options.OptionsState();
		}
		if (cl == 'CreditsMain' || cl == 'funkin.menus.credits.CreditsMain') {
			if (CNECompact.inModMenuMode) {
				var cr = CNECompact.resolveModMenuRedirect('CreditsMain');
				if (cr != null) return new CneModState(cr);
			}
			return new CneDummyStateStub();
		}
		if (cl == 'FlxBar' || cl == 'flixel.ui.FlxBar') {
			var bx:Float = (args != null && args.length > 0 && args[0] != null) ? args[0] * 1.0 : 0.0;
			var by:Float = (args != null && args.length > 1 && args[1] != null) ? args[1] * 1.0 : 0.0;
			var bdir:flixel.ui.FlxBar.FlxBarFillDirection = (args != null && args.length > 2 && args[2] != null) ? cast args[2] : flixel.ui.FlxBar.FlxBarFillDirection.LEFT_TO_RIGHT;
			var bw:Int = (args != null && args.length > 3 && args[3] != null) ? Std.int(Math.max(2, args[3])) : 100;
			var bh:Int = (args != null && args.length > 4 && args[4] != null) ? Std.int(Math.max(2, args[4])) : 10;
			var bparent:Dynamic = (args != null && args.length > 5) ? args[5] : null;
			var bvar:String = (args != null && args.length > 6 && args[6] != null) ? Std.string(args[6]) : "";
			var bmin:Float = (args != null && args.length > 7 && args[7] != null) ? args[7] * 1.0 : 0.0;
			var bmax:Float = (args != null && args.length > 8 && args[8] != null) ? args[8] * 1.0 : 100.0;
			if (bmax <= bmin) bmax = bmin + 2.0;
			var bborder:Bool = (args != null && args.length > 9 && args[9] != null) ? (args[9] == true) : false;
			return new CneHealthBar(bx, by, bdir, bw, bh, bparent, bvar, bmin, bmax, bborder);
		}
		if (imports.exists(cl)) {
			var iv = imports.get(cl);
			if (Std.isOfType(iv, CneScriptedClassStaticProxy))
				return CneScriptedClassManager.instantiate(cast(iv, CneScriptedClassStaticProxy).className, args);
			if (iv != null) return CneHudCamera.applyScriptWideOrigin(Type.createInstance(iv, args != null ? args : []), args);
		}
		if (variables.exists(cl)) {
			var v = variables.get(cl);
			if (Std.isOfType(v, CneScriptedClassStaticProxy))
				return CneScriptedClassManager.instantiate(cast(v, CneScriptedClassStaticProxy).className, args);
			if (v != null && !Std.isOfType(v, String) && Reflect.isObject(v))
				return CneHudCamera.applyScriptWideOrigin(Type.createInstance(v, args != null ? args : []), args);
		}
		var customCls = CneScriptedClassManager.getClassDecl(cl);
		if (customCls != null) {
			return CneScriptedClassManager.instantiate(cl, args);
		}
		var resolved = CneHScriptClassAlias.resolve(cl);
		if (resolved != null && Std.isOfType(resolved, CneScriptedClassStaticProxy)) {
			return CneScriptedClassManager.instantiate(cast(resolved, CneScriptedClassStaticProxy).className, args);
		}
		if (resolved != null) {
			try {
				return CneHudCamera.applyScriptWideOrigin(Type.createInstance(resolved, args != null ? args : []), args);
			} catch (_:Dynamic) {}
		}
		return super.cnew(cl, args);
	}
}

@:access(psychlua.HScript)
class CneHScript {
	public var path:String;
	public var fileName:String;
	public var modFolder:String;
	public var active:Bool = true;
	public var didLoad:Bool = true;
	public var lastCallError:String = null;
	public var parser:CneParser;
	public var interp:CneInterp;
	public var expr:Expr = null;
	public var rawCode:String = null;
	public var publicVariables:Map<String, Dynamic> = new Map();
	public static var staticVariables:Map<String, Dynamic> = new Map();
	public var exportedNames:Array<String> = [];
	public var script(get, never):CneHScript;
	@:keep inline function get_script():CneHScript return this;
	public var parent(default, set):Dynamic = null;
	public var variables(get, never):Map<String, Dynamic>;
	@:keep function get_variables():Map<String, Dynamic> return interp != null ? interp.variables : publicVariables;

	function set_parent(v:Dynamic):Dynamic {
		parent = v;
		if (interp != null) interp.parentObj = v;
		return v;
	}

	public static function create(path:String):CneHScript {
		return new CneHScript(path);
	}

	public function new(path:String, ?rawOverride:String) {
		this.path = path;
		this.fileName = (path != null) ? haxe.io.Path.withoutDirectory(path) : 'script.hx';
		this.modFolder = CNECompact.activeMod;
		// CRITICAL (Ruckus fix): never reuse or pool a parser across scripts
		// Mods like Starry-Night-Revelry mutate script.parser.allowJSON = false per script
		this.parser = new CneParser();
		this.interp = new CneInterp(this);
		this.rawCode = (rawOverride != null) ? rawOverride : ((path != null && CneAssets.exists(path)) ? CneAssets.getText(path) : null);
		injectDefaultVars();
	}

	function injectDefaultVars() {
		interp.variables.set('importScript', importScript);
		interp.variables.set('disableScript', function() { active = false; });
		interp.variables.set('__kvIter', CneHScript.kvIter);
		interp.variables.set('script', this);
		interp.variables.set('__script__', this);
		interp.variables.set('trace', Reflect.makeVarArgs(function(args:Array<Dynamic>) {
			trace('[CNE:' + fileName + '] ' + args.map(Std.string).join(', '));
		}));
		interp.variables.set('FlxG', flixel.FlxG);
		interp.variables.set('FlxSprite', CneSprite);
		interp.variables.set('FunkinSprite', CneSprite);
		interp.variables.set('FunkinText', CneText);
		interp.variables.set('CustomShader', CneCustomShader);
		interp.variables.set('FunkinShader', CneShader);
		interp.variables.set('ShaderFilter', openfl.filters.ShaderFilter);
		interp.variables.set('Paths', CnePaths);
		interp.variables.set('Assets', CneAssets);
		interp.variables.set('Conductor', CneConductor);
		interp.variables.set('Options', CneOptions);
		interp.variables.set('Flags', CneFlags);
		interp.variables.set('CoolUtil', CneCoolUtil);
		interp.variables.set('MathUtil', CneMathUtil);
		interp.variables.set('lerp', CneMathUtil.lerp);
		interp.variables.set('XMLUtil', CneXMLUtil);
		interp.variables.set('Controls', CnePlayerSettings.solo.controls);
		interp.variables.set('PlayState', CnePlayStateProxy);
		interp.variables.set('FlxColor', CneFlxColorHelper);
		interp.variables.set('FlxAxes', CneFlxAxesHelper);
		interp.variables.set('FlxTween', flixel.tweens.FlxTween);
		interp.variables.set('FlxEase', flixel.tweens.FlxEase);
		interp.variables.set('FlxTimer', flixel.util.FlxTimer);
		interp.variables.set('Timer', CneScriptTimer);
		interp.variables.set('FlxMath', flixel.math.FlxMath);
		interp.variables.set('FlxText', flixel.text.FlxText);
		interp.variables.set('FlxTextBorderStyle', CneFlxTextBorderHelper);
		interp.variables.set('FlxTextAlign', CneFlxTextAlignHelper);
		interp.variables.set('BlendMode', CneBlendModeHelper);
		interp.variables.set('Character', CneCharacter);
		interp.variables.set('Stage', CneStage);
		interp.variables.set('StageCharPos', CneStageCharPos);
		interp.variables.set('WindowUtils', CneWindowUtils);
		interp.variables.set('DiscordUtil', CneDiscordUtil);
		interp.variables.set('FunkinSave', CneFunkinSave);
		interp.variables.set('HighscoreEntry', CneHighscoreEntry);
		interp.variables.set('Week', CneWeek);
		interp.variables.set('NdllUtil', CneNdllUtil);
		interp.variables.set('MusicBeatTransition', CneMusicBeatTransition);
		interp.variables.set('TransitionType', CneTransitionType);
		#if VIDEOS_ALLOWED
		interp.variables.set('FlxVideoSprite', FlxVideoSprite);
		#end
		interp.variables.set('Note', CneNote);
		interp.variables.set('Strum', CneStrum);
		interp.variables.set('StrumLine', CneStrumLine);
		interp.variables.set('HealthIcon', CneHealthIcon);
		interp.variables.set('UISprite', CneUISprite);
		interp.variables.set('UISliceSprite', CneUISliceSprite);
		interp.variables.set('UIText', CneUIText);
		interp.variables.set('VideoSprite', CneVideoSprite);
		interp.variables.set('CancellableEvent', CneScriptEvent);
		interp.variables.set('ModState', CneModState);
		interp.variables.set('ModSubState', CneModSubState);
		interp.variables.set('CodenameMultiKey', CneMultiKey);
		#if flxanimate
		interp.variables.set('FlxAnimate', FlxAnimate);
		#end
		interp.variables.set('Application', lime.app.Application);
		interp.variables.set('StringMap', haxe.ds.StringMap);
		interp.variables.set('IntMap', haxe.ds.IntMap);
		if (lime.app.Application.current != null)
			interp.variables.set('window', lime.app.Application.current.window);
		interp.variables.set('Std', Std);
		interp.variables.set('Math', Math);
		interp.variables.set('Json', CneJsonHelper);
		interp.variables.set('StringTools', CneStringTools);
		// inject global scripted classes from mod source/*.hx
		for (k => proxy in CneScriptedClassManager.staticProxies) {
			interp.variables.set(k, proxy);
		}
		if (CneGlobalScript.scripts != null) {
			for (k => v in CneGlobalScript.sharedPublicVars)
				interp.variables.set(k, v);
		}
	}

	public function setParent(p:Dynamic) {
		this.parent = p;
	}

	public function setPublicMap(m:Map<String, Dynamic>) {
		if (m != null) {
			this.publicVariables = m;
		}
	}

	public function importScript(scriptPath:String):CneHScript {
		if (scriptPath == null || scriptPath.trim().length == 0) return null;
		var resolved = CnePaths.script(scriptPath);
		if (!CneAssets.exists(resolved)) return null;
		if (CneSession.instance != null && CneSession.instance.scripts != null) {
			var normTarget = CneAssets.normId(resolved).toLowerCase();
			for (existing in CneSession.instance.scripts.scripts) {
				if (existing != null && existing.path != null && CneAssets.normId(existing.path).toLowerCase() == normTarget)
					return existing;
			}
		}
		if (Std.isOfType(this.parent, CneModState)) {
			var modSt:CneModState = cast this.parent;
			var normT = CneAssets.normId(resolved).toLowerCase();
			for (ex in modSt.subScripts) {
				if (ex != null && ex.path != null && CneAssets.normId(ex.path).toLowerCase() == normT)
					return ex;
			}
		}
		var sub = new CneHScript(resolved);
		sub.parent = this.parent;
		sub.publicVariables = this.publicVariables;
		sub.load();
		if (Std.isOfType(this.parent, CneModState)) {
			cast(this.parent, CneModState).subScripts.push(sub);
		}
		// expose imported helper functions/vars into caller script without duplicating lifecycle hooks
		var hookNames:Array<String> = [
			'create', 'postCreate', 'update', 'postUpdate', 'beatHit', 'onBeatHit', 'stepHit', 'onStepHit',
			'measureHit', 'onMeasureHit', 'destroy', 'onEvent', 'onNoteHit', 'onPlayerHit', 'onDadHit',
			'onPlayerMiss', 'onNoteCreation', 'onPostNoteCreation', 'onStrumCreation', 'onPostStrumCreation',
			'onPreGenerateStrums', 'onPostGenerateStrums', 'onStartSong', 'onSongStart', 'onCountdown',
			'onPostCountdown', 'onStartCountdown', 'onPostStartCountdown', 'onVocalsResync', 'onChangeHealthBar',
			'onPostChangeHealthBar', 'onGameOver', 'onSongEnd', 'onFocus', 'onCameraMove',
			'onSubstateOpen', 'onSubstateClose', 'onDraw', 'draw', 'postDraw',
			'onPostEvent', 'onPostNoteHit', 'onPostPlayerMiss', 'onBopZoom', 'onPostBopZoom',
			'onNoteUpdate', 'onGamePause'
		];
		for (k => v in sub.interp.variables) {
			if (hookNames.contains(k) && Reflect.isFunction(v)) continue;
			if (!interp.variables.exists(k))
				interp.variables.set(k, v);
		}
		for (k => v in sub.publicVariables) {
			interp.variables.set(k, v);
		}
		var sess = CneSession.instance;
		if (sess != null && sess.scripts != null)
			sess.scripts.add(sub);
		return sub;
	}

	public function syncExportsToPublic() {
		if (interp == null || exportedNames == null) return;
		interp.syncExportsTo(exportedNames, publicVariables);
	}

	public function load() {
		if (rawCode == null || rawCode.trim().length == 0 || !active) return;
		CneGlobalScript.notifyScriptCreated(this);
		if (!active) return;
		exportedNames = collectExportedTopLevelNames(rawCode);
		var code:String = sanitizeScriptCode(rawCode, parser.preprocesorValues);
		if (online.OnlineManager.isInMatch())
			code = psychlua.HScript.sanitizeOnlineHScriptCode(code);
		try {
			expr = parser.parseString(code, fileName);
			if (expr != null) {
				interp.execute(expr);
				syncExportsToPublic();
				backend.DebugTrace.code('CNE:SCR_OK', fileName);
			}
		} catch (e:Dynamic) {
			trace('[CneHScript] Error loading ' + fileName + ': ' + e);
			backend.DebugTrace.code('ERR:CNE_SCR', fileName + ' :: ' + Std.string(e));
			active = false;
			didLoad = false;
		}
	}

	static function collectExportedTopLevelNames(raw:String):Array<String> {
		var names:Array<String> = [];
		if (raw == null) return names;
		var reDecl = ~/^\s*(?:public|static)\b[A-Za-z0-9_\s]*\b(?:var|final|function)\s+([A-Za-z_]\w*)/;
		for (line in raw.replace('\r\n', '\n').split('\n')) {
			if (reDecl.match(line)) {
				var nm = reDecl.matched(1);
				if (nm != null && nm.length > 0 && !names.contains(nm))
					names.push(nm);
			}
		}
		return names;
	}

	public function get(name:String):Dynamic {
		if (interp == null) return null;
		if (interp.variables.exists(name)) return interp.variables.get(name);
		if (publicVariables.exists(name)) return publicVariables.get(name);
		return null;
	}

	public function set(name:String, val:Dynamic) {
		if (interp != null) interp.variables.set(name, val);
	}

	#if sys
	public static function validateProcessSpawn(args:Array<Dynamic>):Void {
		var cmd:String = (args != null && args.length > 0 && args[0] != null) ? Std.string(args[0]).trim() : '';
		if (online.OnlineManager.isInMatch()) {
			var msg = 'Process execution blocked during online match: ' + cmd;
			backend.DebugTrace.code('WARN:CNE_PROC', msg);
			throw msg;
		}
		#if android
		var msg = 'Process execution is not supported on Android: ' + cmd;
		backend.DebugTrace.code('WARN:CNE_PROC', msg);
		throw msg;
		#elseif !windows
		if (cmd.length == 0) {
			var msg = 'Empty process command blocked';
			backend.DebugTrace.code('WARN:CNE_PROC', msg);
			throw msg;
		}
		var normCmd:String = cmd.replace('\\', '/');
		var lowCmd:String = normCmd.toLowerCase();
		var winExts:Array<String> = ['.exe', '.bat', '.cmd', '.com', '.ps1', '.msi', '.scr', '.vbs'];
		for (ext in winExts) {
			if (lowCmd.endsWith(ext)) {
				var msg = 'Unsupported Windows executable on this OS: ' + cmd;
				backend.DebugTrace.code('WARN:CNE_PROC', msg);
				throw msg;
			}
		}
		var baseName:String = lowCmd.substr(lowCmd.lastIndexOf('/') + 1);
		var winCmds:Array<String> = ['powershell', 'cmd', 'wscript', 'cscript', 'explorer'];
		if (winCmds.indexOf(baseName) >= 0) {
			var msg = 'Unsupported Windows command on this OS: ' + cmd;
			backend.DebugTrace.code('WARN:CNE_PROC', msg);
			throw msg;
		}
		if (normCmd.indexOf('/') >= 0) {
			if (!FileSystem.exists(normCmd) || FileSystem.isDirectory(normCmd)) {
				var msg = 'Process executable not found: ' + cmd;
				backend.DebugTrace.code('WARN:CNE_PROC', msg);
				throw msg;
			}
			var b0:Int = -1;
			var b1:Int = -1;
			var fi:sys.io.FileInput = null;
			try {
				fi = File.read(normCmd, true);
				b0 = fi.readByte();
				b1 = fi.readByte();
			} catch (_:Dynamic) {}
			if (fi != null) {
				try { fi.close(); } catch (_:Dynamic) {}
			}
			if (b0 == 0x4D && b1 == 0x5A) {
				var msg = 'Unsupported Windows PE executable on this OS: ' + cmd;
				backend.DebugTrace.code('WARN:CNE_PROC', msg);
				throw msg;
			}
		}
		#end
	}
	#end

	public function call(func:String, ?args:Array<Dynamic>, ?emptyArgFallback:Array<Dynamic> = null):Dynamic {
		if (!active || interp == null || func == null) return null;
		lastCallError = null;
		var fn:Dynamic = interp.variables.get(func);
		if (fn == null && publicVariables.exists(func)) fn = publicVariables.get(func);
		if (fn == null || !Reflect.isFunction(fn)) return null;
		var useArgs = (args != null) ? args : [];
		try {
			return Reflect.callMethod(null, fn, useArgs);
		} catch (e:Dynamic) {
			if (emptyArgFallback != null && useArgs.length == 0 && Std.string(e).indexOf('Invalid number of parameters') >= 0) {
				try {
					return Reflect.callMethod(null, fn, emptyArgFallback);
				} catch (e2:Dynamic) {
					e = e2;
				}
			}
			var lineInfo = '';
			try {
				var pi = interp.posInfos();
				if (pi != null && pi.lineNumber > 0) lineInfo = ':' + pi.lineNumber;
			} catch (_:Dynamic) {}
			trace('[CneHScript] Runtime error in ' + fileName + lineInfo + '::' + func + ' -> ' + e);
			lastCallError = Std.string(e);
			backend.DebugTrace.code('ERR:CNE_RT', fileName + lineInfo + '::' + func + ' -> ' + lastCallError);
			return null;
		}
	}

	public function destroy() {
		active = false;
		expr = null;
		if (interp != null) {
			interp.variables.clear();
			interp.imports.clear();
			interp.parentObj = null;
			interp = null;
		}
		parser = null;
	}

	public static function kvIter(col:Dynamic):Array<{key:Dynamic, value:Dynamic}> {
		var out:Array<{key:Dynamic, value:Dynamic}> = [];
		if (col == null) return out;
		if (Std.isOfType(col, Array)) {
			var arr:Array<Dynamic> = cast col;
			for (idx in 0...arr.length) out.push({key: idx, value: arr[idx]});
			return out;
		}
		if (Std.isOfType(col, haxe.ds.StringMap)) {
			var sm:haxe.ds.StringMap<Dynamic> = cast col;
			for (k in sm.keys()) out.push({key: k, value: sm.get(k)});
			return out;
		}
		if (Std.isOfType(col, haxe.ds.IntMap)) {
			var im:haxe.ds.IntMap<Dynamic> = cast col;
			for (k in im.keys()) out.push({key: k, value: im.get(k)});
			return out;
		}
		if (Std.isOfType(col, haxe.ds.ObjectMap)) {
			var om:haxe.ds.ObjectMap<Dynamic, Dynamic> = cast col;
			for (k in om.keys()) out.push({key: k, value: om.get(k)});
			return out;
		}
		try {
			var keysFn = Reflect.field(col, 'keys');
			var getFn = Reflect.field(col, 'get');
			if (Reflect.isFunction(keysFn) && Reflect.isFunction(getFn)) {
				var it:Iterator<Dynamic> = Reflect.callMethod(col, keysFn, []);
				if (it != null) {
					while (it.hasNext()) {
						var k = it.next();
						out.push({key: k, value: Reflect.callMethod(col, getFn, [k])});
					}
					return out;
				}
			}
			var iterFn = Reflect.field(col, 'iterator');
			if (Reflect.isFunction(iterFn)) {
				var it2:Iterator<Dynamic> = Reflect.callMethod(col, iterFn, []);
				if (it2 != null) {
					var idx = 0;
					while (it2.hasNext()) out.push({key: idx++, value: it2.next()});
					return out;
				}
			}
		} catch (_:Dynamic) {}
		return out;
	}

	public static function sanitizeScriptCode(raw:String, defines:Map<String, Dynamic>):String {
		if (raw == null) return '';
		var s = raw.replace('\r\n', '\n');

		// evaluate #if / #elseif / #else / #end preserving line numbers
		s = evalPreprocessor(s, defines);
		// 1b. rewrite JSON-style quoted object keys { "key": val } for strict parsers
		s = rewriteQuotedObjectKeys(s);
		// 1c. rewrite Haxe 4 for (k => v in col), <expr> is <Type>, bare `cast expr`, and `??=` before line modifier cleanup
		s = rewriteForKeyValueLoops(s);
		s = rewriteIsOperator(s);
		s = rewriteBareCast(s);
		s = rewriteNullCoalesceAssign(s);

		// strip package...; and rewrite CNE wildcard import x.y.*; / modifiers
		var lines:Array<String> = s.split('\n');
		var out:Array<String> = [];
		var inBlockComment = false;
		var i = 0;
		while (i < lines.length) {
			var line:String = lines[i];
			var t = line.trim();
			if (inBlockComment) {
				out.push(line);
				if (t.indexOf('*/') >= 0) inBlockComment = false;
				i++;
				continue;
			}
			if (t.startsWith('package ') && t.endsWith(';')) {
				out.push('// ' + line);
				i++;
				continue;
			}
			if (t.startsWith('import ') && t.indexOf('.*') >= 0) {
				// wildcard imports: strip since common packages are resolved automatically
				out.push('// ' + line);
				i++;
				continue;
			}
			if (t.startsWith('@:keep') || t.startsWith('@:bypassAccessor') || t.startsWith('@:allow(')) {
				line = ~/^\s*@:[A-Za-z_]+(?:\([^)]*\))?\s*/.replace(line, '');
				t = line.trim();
			}
			// strip leading visibility/static/override/inline/final modifiers
			if (~/^\s*(?:public|private|static|override|inline)\b/.match(line)) {
				line = ~/^\s*(?:(?:public|private|static|override|inline)\s+)+/.replace(line, '');
			}
			if (line.indexOf('Map<') >= 0 && line.indexOf('[]') >= 0) {
				line = ~/:\s*Map\s*<\s*Int\s*,[^>]+>\s*=\s*\[\s*\]/g.replace(line, ' = new IntMap()');
				line = ~/:\s*Map\s*<[^>]+>\s*=\s*\[\s*\]/g.replace(line, ' = new StringMap()');
			}
			if (~/^\s*final\s+[A-Za-z_]/.match(line)) {
				line = ~/^(\s*)final\s+/.replace(line, '$1var ');
			}
			out.push(line);
			i++;
		}
		return expandHaxeInterpolation(out.join('\n'));
	}

	static function evalPreprocessor(src:String, defines:Map<String, Dynamic>):String {
		if (src.indexOf('#if') < 0) return src;
		var lines:Array<String> = src.split('\n');
		var out:Array<String> = [];
		var stack:Array<{taken:Bool, active:Bool}> = [];
		function isActive():Bool {
			for (st in stack) if (!st.active) return false;
			return true;
		}
		inline function evalCond(condRaw:String):Bool {
			var c = condRaw.trim();
			var neg = false;
			while (c.startsWith('!')) { neg = !neg; c = c.substr(1).trim(); }
			if (c.startsWith('(') && c.endsWith(')')) c = c.substr(1, c.length - 2).trim();
			var val = false;
			if (c.indexOf('||') >= 0) {
				for (part in c.split('||')) if (evalCondSimple(part.trim(), defines)) { val = true; break; }
			} else if (c.indexOf('&&') >= 0) {
				val = true;
				for (part in c.split('&&')) if (!evalCondSimple(part.trim(), defines)) { val = false; break; }
			} else {
				val = evalCondSimple(c, defines);
			}
			return neg ? !val : val;
		}
		for (line in lines) {
			var t = line.trim();
			if (t.startsWith('#if ')) {
				var c = evalCond(t.substr(4));
				var parentActive = isActive();
				stack.push({taken: c, active: parentActive && c});
				out.push('// ' + line);
			} else if (t.startsWith('#elseif ')) {
				if (stack.length > 0) {
					var top = stack[stack.length - 1];
					var parentActive = true;
					for (idx in 0...stack.length - 1) if (!stack[idx].active) parentActive = false;
					var c = !top.taken && evalCond(t.substr(8));
					if (c) top.taken = true;
					top.active = parentActive && c;
				}
				out.push('// ' + line);
			} else if (t == '#else') {
				if (stack.length > 0) {
					var top = stack[stack.length - 1];
					var parentActive = true;
					for (idx in 0...stack.length - 1) if (!stack[idx].active) parentActive = false;
					var c = !top.taken;
					top.taken = true;
					top.active = parentActive && c;
				}
				out.push('// ' + line);
			} else if (t == '#end') {
				if (stack.length > 0) stack.pop();
				out.push('// ' + line);
			} else {
				out.push(isActive() ? line : ('// ' + line));
			}
		}
		return out.join('\n');
	}

	static function rewriteNullCoalesceAssign(src:String):String {
		if (src == null || src.indexOf('??=') < 0) return src;
		var s:String = src;
		var guard = 0;
		while (guard++ < 128) {
			var len = s.length;
			var i = 0;
			var hit = -1;
			while (i < len - 2) {
				var ch = s.charAt(i);
				if (ch == '"' || ch == "'") {
					var q = ch; i++;
					while (i < len) {
						if (s.charAt(i) == '\\') { i += 2; continue; }
						if (s.charAt(i) == q) { i++; break; }
						i++;
					}
					continue;
				}
				if (ch == '/' && i + 1 < len) {
					if (s.charAt(i + 1) == '/') { var nl = s.indexOf('\n', i + 2); i = nl < 0 ? len : nl + 1; continue; }
					if (s.charAt(i + 1) == '*') { var ec = s.indexOf('*/', i + 2); i = ec < 0 ? len : ec + 2; continue; }
				}
				if (ch == '?' && s.charAt(i + 1) == '?' && s.charAt(i + 2) == '=') {
					hit = i;
					break;
				}
				i++;
			}
			if (hit < 0) break;
			// scan LHS backwards (identifier / dotted chain / array index)
			var lEnd = hit - 1;
			while (lEnd >= 0 && (s.charAt(lEnd) == ' ' || s.charAt(lEnd) == '\t')) lEnd--;
			var lStart = lEnd;
			var kDepth = 0;
			while (lStart >= 0) {
				var lc = s.charAt(lStart);
				if (lc == ']') { kDepth++; lStart--; continue; }
				if (lc == '[') { if (kDepth > 0) { kDepth--; lStart--; continue; } else break; }
				if (kDepth > 0 || isWordChar(lc) || lc == '.') { lStart--; continue; }
				break;
			}
			lStart++;
			var lhs = s.substring(lStart, lEnd + 1).trim();
			if (lhs.length == 0) break;
			// scan RHS forwards up to delimiter at depth 0
			var rStart = hit + 3;
			while (rStart < len && (s.charAt(rStart) == ' ' || s.charAt(rStart) == '\t')) rStart++;
			var rEnd = rStart;
			var pD = 0;
			var bD = 0;
			var aD = 0;
			while (rEnd < len) {
				var rc = s.charAt(rEnd);
				if (rc == '"' || rc == "'") {
					var q = rc; rEnd++;
					while (rEnd < len) {
						if (s.charAt(rEnd) == '\\') { rEnd += 2; continue; }
						if (s.charAt(rEnd) == q) { rEnd++; break; }
						rEnd++;
					}
					continue;
				}
				if (rc == '(') pD++;
				else if (rc == ')') { if (pD == 0 && bD == 0 && aD == 0) break; if (pD > 0) pD--; }
				else if (rc == '{') bD++;
				else if (rc == '}') { if (pD == 0 && bD == 0 && aD == 0) break; if (bD > 0) bD--; }
				else if (rc == '[') aD++;
				else if (rc == ']') { if (pD == 0 && bD == 0 && aD == 0) break; if (aD > 0) aD--; }
				else if (pD == 0 && bD == 0 && aD == 0 && (rc == ';' || rc == ',' || rc == '\n')) break;
				rEnd++;
			}
			var rhs = s.substring(rStart, rEnd).trim();
			if (rhs.length == 0) break;
			var repl = '((' + lhs + ' == null) ? (' + lhs + ' = ' + rhs + ') : ' + lhs + ')';
			s = s.substring(0, lStart) + repl + s.substring(rEnd);
		}
		return s;
	}

	static function evalCondSimple(tok:String, defines:Map<String, Dynamic>):Bool {
		var neg = false;
		var s = tok;
		while (s.startsWith('!')) { neg = !neg; s = s.substr(1).trim(); }
		var v:Bool = (defines != null && defines.exists(s)) ? (defines.get(s) == true) : false;
		return neg ? !v : v;
	}

	static function expandHaxeInterpolation(src:String):String {
		if (src.indexOf("'") < 0 || src.indexOf('$') < 0) return src;
		// safe fast expander for Haxe single-quoted string interpolation 'hi $x ${y}'
		var out = new StringBuf();
		var i = 0;
		var len:Int = src.length;
		while (i < len) {
			var ch = src.charAt(i);
			if (ch == '/' && i + 1 < len) {
				var nxt = src.charAt(i + 1);
				if (nxt == '/') {
					var nl = src.indexOf('\n', i);
					if (nl < 0) nl = len;
					out.add(src.substring(i, nl));
					i = nl;
					continue;
				} else if (nxt == '*') {
					var endC = src.indexOf('*/', i + 2);
					if (endC < 0) endC = len - 2;
					out.add(src.substring(i, endC + 2));
					i = endC + 2;
					continue;
				}
			}
			if (ch == '"') {
				var j = i + 1;
				while (j < len) {
					if (src.charAt(j) == '\\') { j += 2; continue; }
					if (src.charAt(j) == '"') { j++; break; }
					j++;
				}
				out.add(src.substring(i, j));
				i = j;
				continue;
			}
			if (ch == "'") {
				var j = i + 1;
				var hasInterp = false;
				while (j < len) {
					var c2 = src.charAt(j);
					if (c2 == '\\') { j += 2; continue; }
					if (c2 == "'") { break; }
					if (c2 == '$' && j + 1 < len) {
						var nc = src.charAt(j + 1);
						if (nc == '{' || (nc >= 'a' && nc <= 'z') || (nc >= 'A' && nc <= 'Z') || nc == '_')
							hasInterp = true;
					}
					j++;
				}
				if (j >= len) { out.add(src.substr(i)); break; }
				var inner = src.substring(i + 1, j);
				if (!hasInterp) {
					out.add("'" + inner + "'");
				} else {
					out.add('(' + convertSingleQuotedInterp(inner) + ')');
				}
				i = j + 1;
				continue;
			}
			out.add(ch);
			i++;
		}
		return out.toString();
	}

	static function convertSingleQuotedInterp(inner:String):String {
		var parts:Array<String> = [];
		var cur = new StringBuf();
		var k = 0;
		var n = inner.length;
		inline function flushLit() {
			var t = cur.toString();
			if (t.length > 0) parts.push("'" + t + "'");
			cur = new StringBuf();
		}
		while (k < n) {
			var c = inner.charAt(k);
			if (c == '\\' && k + 1 < n) {
				cur.add(c); cur.add(inner.charAt(k + 1)); k += 2; continue;
			}
			if (c == '$' && k + 1 < n) {
				var nc = inner.charAt(k + 1);
				if (nc == '$') { cur.add('$'); k += 2; continue; }
				if (nc == '{') {
					flushLit();
					var depth = 1;
					var p = k + 2;
					while (p < n && depth > 0) {
						if (inner.charAt(p) == '{') depth++;
						else if (inner.charAt(p) == '}') depth--;
						p++;
					}
					var exprStr = inner.substring(k + 2, p - 1);
					parts.push('Std.string(' + exprStr + ')');
					k = p;
					continue;
				}
				if ((nc >= 'a' && nc <= 'z') || (nc >= 'A' && nc <= 'Z') || nc == '_') {
					flushLit();
					var p = k + 1;
					while (p < n) {
						var ch = inner.charAt(p);
						if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_') p++;
						else break;
					}
					parts.push('Std.string(' + inner.substring(k + 1, p) + ')');
					k = p;
					continue;
				}
			}
			cur.add(c);
			k++;
		}
		flushLit();
		return parts.length == 0 ? "''" : parts.join(' + ');
	}

	static function rewriteQuotedObjectKeys(src:String):String {
		if (src == null || src.indexOf(':') < 0 || (src.indexOf('"') < 0 && src.indexOf("'") < 0))
			return src;
		var out = new StringBuf();
		var i = 0;
		var len:Int = src.length;
		var braceIsObj:Array<Bool> = [];
		var prevNonWs = '';
		var prevWord = '';
		inline function isIdentStart(c:String):Bool {
			return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
		}
		inline function isIdentChar(c:String):Bool {
			return isIdentStart(c) || (c >= '0' && c <= '9');
		}
		while (i < len) {
			var ch = src.charAt(i);
			if (ch == '/' && i + 1 < len) {
				var nxt = src.charAt(i + 1);
				if (nxt == '/') {
					var nl = src.indexOf('\n', i);
					if (nl < 0) nl = len;
					out.add(src.substring(i, nl));
					i = nl;
					continue;
				} else if (nxt == '*') {
					var endC = src.indexOf('*/', i + 2);
					if (endC < 0) endC = len - 2;
					out.add(src.substring(i, endC + 2));
					i = endC + 2;
					continue;
				}
			}
			if (ch == '{') {
				var isObj = (prevNonWs == '=' || prevNonWs == '(' || prevNonWs == '[' || prevNonWs == ',' || prevNonWs == ':' || prevWord == 'return');
				braceIsObj.push(isObj);
				out.add(ch);
				prevNonWs = ch;
				prevWord = '';
				i++;
				continue;
			}
			if (ch == '}') {
				if (braceIsObj.length > 0) braceIsObj.pop();
				out.add(ch);
				prevNonWs = ch;
				prevWord = '';
				i++;
				continue;
			}
			if (ch == '"' || ch == "'") {
				var q = ch;
				var j = i + 1;
				var validIdent = (j < len) && isIdentStart(src.charAt(j));
				while (j < len) {
					var c2 = src.charAt(j);
					if (c2 == '\\') { validIdent = false; j += 2; continue; }
					if (c2 == q) break;
					if (!isIdentChar(c2)) validIdent = false;
					j++;
				}
				if (j >= len) {
					out.add(src.substr(i));
					break;
				}
				var inner = src.substring(i + 1, j);
				var inObj = (braceIsObj.length > 0 && braceIsObj[braceIsObj.length - 1]);
				if (inObj && validIdent && (prevNonWs == '{' || prevNonWs == ',')) {
					var k = j + 1;
					while (k < len) {
						var ws = src.charAt(k);
						if (ws == ' ' || ws == '\t' || ws == '\r' || ws == '\n') k++;
						else break;
					}
					if (k < len && src.charAt(k) == ':') {
						out.add(inner);
						out.add(src.substring(j + 1, k + 1));
						prevNonWs = ':';
						prevWord = '';
						i = k + 1;
						continue;
					}
				}
				out.add(src.substring(i, j + 1));
				prevNonWs = q;
				prevWord = '';
				i = j + 1;
				continue;
			}
			out.add(ch);
			if (ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n') {
				prevNonWs = ch;
				if (isIdentChar(ch)) prevWord += ch;
				else prevWord = '';
			}
			i++;
		}
		return out.toString();
	}

	static var _kvCounter:Int = 0;

	static function isWordChar(c:String):Bool {
		return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
	}

	static function skipStringLit(src:String, startIdx:Int):Int {
		var q = src.charAt(startIdx);
		var j = startIdx + 1;
		var len = src.length;
		while (j < len) {
			var c = src.charAt(j);
			if (c == '\\') { j += 2; continue; }
			if (c == q) return j + 1;
			j++;
		}
		return len;
	}

	static function skipComment(src:String, startIdx:Int):Int {
		if (startIdx + 1 >= src.length) return startIdx + 1;
		var nxt = src.charAt(startIdx + 1);
		if (nxt == '/') {
			var nl = src.indexOf('\n', startIdx + 2);
			return (nl < 0) ? src.length : nl;
		}
		if (nxt == '*') {
			var ec = src.indexOf('*/', startIdx + 2);
			return (ec < 0) ? src.length : (ec + 2);
		}
		return startIdx + 1;
	}

	static function skipWsAndComments(src:String, idx:Int):Int {
		var len = src.length;
		var p = idx;
		while (p < len) {
			var ch = src.charAt(p);
			if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') { p++; continue; }
			if (ch == '/' && p + 1 < len && (src.charAt(p + 1) == '/' || src.charAt(p + 1) == '*')) {
				p = skipComment(src, p);
				continue;
			}
			break;
		}
		return p;
	}

	static function findBalancedEnd(src:String, openIdx:Int, openCh:String, closeCh:String):Int {
		var depth = 0;
		var p = openIdx;
		var len = src.length;
		while (p < len) {
			var ch = src.charAt(p);
			if (ch == '/' && p + 1 < len && (src.charAt(p + 1) == '/' || src.charAt(p + 1) == '*')) {
				p = skipComment(src, p);
				continue;
			}
			if (ch == '"' || ch == "'") { p = skipStringLit(src, p); continue; }
			if (ch == openCh) depth++;
			else if (ch == closeCh) {
				depth--;
				if (depth <= 0) return p;
			}
			p++;
		}
		return len - 1;
	}

	static function findStatementEnd(src:String, startIdx:Int):Int {
		var pDepth = 0;
		var bDepth = 0;
		var kDepth = 0;
		var p = startIdx;
		var len = src.length;
		while (p < len) {
			var ch = src.charAt(p);
			if (ch == '/' && p + 1 < len && (src.charAt(p + 1) == '/' || src.charAt(p + 1) == '*')) {
				p = skipComment(src, p);
				continue;
			}
			if (ch == '"' || ch == "'") { p = skipStringLit(src, p); continue; }
			if (ch == '(') pDepth++;
			else if (ch == ')') { if (pDepth > 0) pDepth--; }
			else if (ch == '[') kDepth++;
			else if (ch == ']') { if (kDepth > 0) kDepth--; }
			else if (ch == '{') bDepth++;
			else if (ch == '}') {
				if (bDepth > 0) {
					bDepth--;
					if (bDepth == 0 && pDepth == 0 && kDepth == 0) return p + 1;
				}
			} else if (ch == ';' && pDepth == 0 && kDepth == 0 && bDepth == 0) {
				return p + 1;
			}
			p++;
		}
		return len;
	}

	static function rewriteForKeyValueLoops(src:String):String {
		if (src == null || src.indexOf('=>') < 0 || src.indexOf('for') < 0) return src;
		var out = new StringBuf();
		var i = 0;
		var len = src.length;
		var reHeader = ~/^\s*([A-Za-z_]\w*)\s*=>\s*([A-Za-z_]\w*)\s+in\b/;
		while (i < len) {
			var ch = src.charAt(i);
			if (ch == '/' && i + 1 < len && (src.charAt(i + 1) == '/' || src.charAt(i + 1) == '*')) {
				var cEnd = skipComment(src, i);
				out.add(src.substring(i, cEnd));
				i = cEnd;
				continue;
			}
			if (ch == '"' || ch == "'") {
				var sEnd = skipStringLit(src, i);
				out.add(src.substring(i, sEnd));
				i = sEnd;
				continue;
			}
			if (ch == 'f' && i + 3 <= len && src.substr(i, 3) == 'for'
				&& (i == 0 || !isWordChar(src.charAt(i - 1)))
				&& (i + 3 >= len || !isWordChar(src.charAt(i + 3)))) {
				var openParen = skipWsAndComments(src, i + 3);
				if (openParen < len && src.charAt(openParen) == '(') {
					var closeParen = findBalancedEnd(src, openParen, '(', ')');
					var header = src.substring(openParen + 1, closeParen);
					if (reHeader.match(header)) {
						var kVar = reHeader.matched(1);
						var vVar = reHeader.matched(2);
						var colExprRaw = header.substr(reHeader.matchedPos().len).trim();
						var colExpr = rewriteForKeyValueLoops(colExprRaw);
						var bodyStart = skipWsAndComments(src, closeParen + 1);
						var kvName = '__kv_' + (_kvCounter++);
						if (bodyStart < len && src.charAt(bodyStart) == '{') {
							var closeBrace = findBalancedEnd(src, bodyStart, '{', '}');
							var innerBody = rewriteForKeyValueLoops(src.substring(bodyStart + 1, closeBrace));
							out.add('for (' + kvName + ' in __kvIter(' + colExpr + ')) { var ' + kVar + ' = ' + kvName + '.key; var ' + vVar + ' = ' + kvName + '.value;' + innerBody + '}');
							i = closeBrace + 1;
							continue;
						} else {
							var stmtEnd = findStatementEnd(src, bodyStart);
							var stmtBody = rewriteForKeyValueLoops(src.substring(bodyStart, stmtEnd));
							out.add('for (' + kvName + ' in __kvIter(' + colExpr + ')) { var ' + kVar + ' = ' + kvName + '.key; var ' + vVar + ' = ' + kvName + '.value; ' + stmtBody + ' }');
							i = stmtEnd;
							continue;
						}
					}
				}
			}
			out.add(ch);
			i++;
		}
		return out.toString();
	}

	static function rewriteIsOperator(src:String):String {
		if (src == null || src.indexOf(' is ') < 0 && src.indexOf('\tis ') < 0 && src.indexOf(' is\t') < 0 && src.indexOf(' is\n') < 0)
			return src;
		var outStr = src;
		// iterative left-to-right rewrite over skipped comments/strings
		var out = new StringBuf();
		var writtenUpTo = 0;
		var i = 0;
		var len = outStr.length;
		var reType = ~/^\s+([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)/;
		while (i < len) {
			var ch = outStr.charAt(i);
			if (ch == '/' && i + 1 < len && (outStr.charAt(i + 1) == '/' || outStr.charAt(i + 1) == '*')) {
				i = skipComment(outStr, i);
				continue;
			}
			if (ch == '"' || ch == "'") {
				i = skipStringLit(outStr, i);
				continue;
			}
			if (ch == 'i' && i + 2 < len && outStr.substr(i, 2) == 'is'
				&& i > 0 && (outStr.charAt(i - 1) == ' ' || outStr.charAt(i - 1) == '\t' || outStr.charAt(i - 1) == '\n' || outStr.charAt(i - 1) == '\r')
				&& (outStr.charAt(i + 2) == ' ' || outStr.charAt(i + 2) == '\t' || outStr.charAt(i + 2) == '\n' || outStr.charAt(i + 2) == '\r')) {
				// find LHS expression end before whitespace
				var pLhsEnd = i - 1;
				while (pLhsEnd >= writtenUpTo) {
					var wc = outStr.charAt(pLhsEnd);
					if (wc == ' ' || wc == '\t' || wc == '\n' || wc == '\r') pLhsEnd--;
					else break;
				}
				var tail = outStr.substr(i + 2);
				if (pLhsEnd >= writtenUpTo && reType.match(tail)) {
					var endCh = outStr.charAt(pLhsEnd);
					var typeName = reType.matched(1);
					var typeRelEnd = i + 2 + reType.matchedPos().len;
					var afterType = typeRelEnd;
					while (afterType < len) {
						var ac = outStr.charAt(afterType);
						if (ac == ' ' || ac == '\t') afterType++; else break;
					}
					var nextSig = (afterType < len) ? outStr.charAt(afterType) : '';
					if ((isWordChar(endCh) || endCh == ')' || endCh == ']') && nextSig != '=' && nextSig != '(' && nextSig != ':') {
						// walk backwards from pLhsEnd to start of LHS expression
						var p = pLhsEnd;
						while (p >= writtenUpTo) {
							var c = outStr.charAt(p);
							if (c == ')' || c == ']') {
								var closeC = c;
								var openC = (c == ')') ? '(' : '[';
								var d = 1;
								p--;
								while (p >= writtenUpTo && d > 0) {
									var cc = outStr.charAt(p);
									if (cc == closeC) d++;
									else if (cc == openC) d--;
									p--;
								}
								continue;
							}
							if (isWordChar(c) || c == '.') {
								p--;
								continue;
							}
							break;
						}
						var lhsStart = p + 1;
						var lhs = outStr.substring(lhsStart, pLhsEnd + 1);
						if (lhs.length > 0 && lhs != 'var' && lhs != 'final' && lhs != 'return' && lhs != 'throw' && lhs != 'case' && lhs != 'else' && lhs != 'new' && lhs != 'in') {
							out.add(outStr.substring(writtenUpTo, lhsStart));
							out.add('Std.isOfType(' + lhs + ', ' + typeName + ')');
							writtenUpTo = typeRelEnd;
							i = typeRelEnd;
							continue;
						}
					}
				}
			}
			i++;
		}
		if (writtenUpTo == 0) return outStr;
		out.add(outStr.substr(writtenUpTo));
		return out.toString();
	}
	static function rewriteBareCast(src:String):String {
		if (src == null || (src.indexOf('cast') < 0 && src.indexOf('continue') < 0 && src.indexOf('break') < 0))
			return src;
		var out = new StringBuf();
		var i = 0;
		var len = src.length;
		while (i < len) {
			var ch = src.charAt(i);
			if (ch == '/' && i + 1 < len && (src.charAt(i + 1) == '/' || src.charAt(i + 1) == '*')) {
				var end = skipComment(src, i);
				out.add(src.substring(i, end));
				i = end;
				continue;
			}
			if (ch == '"' || ch == "'") {
				var end = skipStringLit(src, i);
				out.add(src.substring(i, end));
				i = end;
				continue;
			}
			var prevIsWord = (i > 0 && isWordChar(src.charAt(i - 1)));
			if (!prevIsWord && ch == 'c' && i + 5 <= len && src.substr(i, 4) == 'cast' && !isWordChar(src.charAt(i + 4))) {
				var j = i + 4;
				while (j < len && (src.charAt(j) == ' ' || src.charAt(j) == '\t' || src.charAt(j) == '\r')) j++;
				if (j > i + 4 && j < len && src.charAt(j) != '(' && src.charAt(j) != ';' && src.charAt(j) != '\n' && isWordChar(src.charAt(j))) {
					// Bare Haxe `cast expr` -> drop `cast ` so hscript parses the expression
					i = j;
					continue;
				}
			}
			if (!prevIsWord && ((ch == 'c' && i + 8 <= len && src.substr(i, 8) == 'continue' && (i + 8 == len || !isWordChar(src.charAt(i + 8))))
				|| (ch == 'b' && i + 5 <= len && src.substr(i, 5) == 'break' && (i + 5 == len || !isWordChar(src.charAt(i + 5)))))) {
				var kwLen = (ch == 'c') ? 8 : 5;
				var j = i + kwLen;
				while (j < len && (src.charAt(j) == ' ' || src.charAt(j) == '\t' || src.charAt(j) == '\r' || src.charAt(j) == '\n')) j++;
				if (j + 4 <= len && src.substr(j, 4) == 'else' && (j + 4 == len || !isWordChar(src.charAt(j + 4)))) {
					out.add(src.substr(i, kwLen));
					out.add(';');
					i += kwLen;
					continue;
				}
			}
			out.add(ch);
			i++;
		}
		return out.toString();
	}
}

class CneMultiThreadedScript extends CneHScript {
	public function new(path:String, ?rawOverride:String) {
		super(path, rawOverride);
		load();
	}
}

class CneScriptPack {
	public var scripts:Array<CneHScript> = [];
	public var publicVariables:Map<String, Dynamic> = new Map();
	public var parent(default, set):Dynamic = null;
	var _cbCache:Map<String, Array<CneHScript>> = new Map();
	var _cbVersion:Int = 0;

	inline function invalidateCache() {
		_cbCache.clear();
		_cbVersion++;
	}

	function set_parent(v:Dynamic):Dynamic {
		parent = v;
		for (s in scripts) if (s != null) s.setParent(v);
		return v;
	}

	public function new(?name:String = "") {}

	public function add(s:CneHScript):CneHScript {
		if (s == null) return null;
		if (parent != null) s.setParent(parent);
		s.setPublicMap(publicVariables);
		scripts.push(s);
		invalidateCache();
		return s;
	}

	public function insert(pos:Int, s:CneHScript):CneHScript {
		if (s == null) return null;
		if (parent != null) s.setParent(parent);
		s.setPublicMap(publicVariables);
		scripts.insert(pos, s);
		invalidateCache();
		return s;
	}

	public function remove(s:CneHScript) {
		scripts.remove(s);
		invalidateCache();
	}

	public function load() {
		for (s in scripts) if (s != null && s.active) s.load();
		invalidateCache();
	}

	public function contains(path:String):Bool {
		if (path == null) return false;
		for (s in scripts) if (s != null && s.path == path) return true;
		return false;
	}

	public function getByPath(name:String):CneHScript {
		if (name == null) return null;
		for (s in scripts) if (s != null && s.path == name) return s;
		return null;
	}

	public function getByName(name:String):CneHScript {
		if (name == null) return null;
		for (s in scripts) if (s != null && s.fileName == name) return s;
		return null;
	}

	public function get(val:String):Dynamic {
		if (val == null) return null;
		for (s in scripts) {
			if (s == null) continue;
			var v = s.get(val);
			if (v != null) return v;
		}
		if (publicVariables != null && publicVariables.exists(val))
			return publicVariables.get(val);
		return null;
	}

	public function set(val:String, value:Dynamic) {
		if (val == null) return;
		if (publicVariables != null) publicVariables.set(val, value);
		for (s in scripts) {
			if (s != null) s.set(val, value);
		}
	}

	public static var traceCallsOnce:Bool = false;

	function getScriptsForCallback(func:String):Array<CneHScript> {
		if (func == null) return [];
		var list = _cbCache.get(func);
		if (list != null) return list;
		list = [];
		for (s in scripts) {
			if (s != null && s.active && Reflect.isFunction(s.get(func)))
				list.push(s);
		}
		_cbCache.set(func, list);
		return list;
	}

	public function call(func:String, ?args:Array<Dynamic>, ?emptyArgFallback:Array<Dynamic> = null):Dynamic {
		var ret:Dynamic = null;
		var ver:Int = _cbVersion;
		var list = getScriptsForCallback(func);
		var visited:Array<CneHScript> = null;
		var idx = 0;
		while (idx < list.length) {
			var s = list[idx++];
			if (s != null && s.active) {
				if (visited != null) visited.push(s);
				if (traceCallsOnce && (func == 'update' || func == 'postUpdate')) {
					backend.DebugTrace.code('CNE:SC', func + ' ' + s.fileName);
				}
				var r = s.call(func, args, emptyArgFallback);
				if (r != null) ret = r;
				if (_cbVersion != ver) {
					// a script called importScript/addScript/scripts.add mid-callback (e.g. create)
					if (visited == null) {
						visited = [];
						for (k in 0...idx) visited.push(list[k]);
					}
					ver = _cbVersion;
					var fresh = getScriptsForCallback(func);
					list = [for (ns in fresh) if (visited.indexOf(ns) < 0) ns];
					idx = 0;
				}
			}
		}
		return ret;
	}

	public function hasFunction(func:String):Bool {
		if (func == null) return false;
		return getScriptsForCallback(func).length > 0;
	}

	public function event<T:CneScriptEvent>(func:String, ev:T):T {
		if (ev == null) return null;
		var ver:Int = _cbVersion;
		var list = getScriptsForCallback(func);
		var visited:Array<CneHScript> = null;
		var idx = 0;
		while (idx < list.length) {
			var s = list[idx++];
			if (s != null && s.active) {
				if (visited != null) visited.push(s);
				s.call(func, [ev]);
				if (!ev.__continue) break;
				if (_cbVersion != ver) {
					if (visited == null) {
						visited = [];
						for (k in 0...idx) visited.push(list[k]);
					}
					ver = _cbVersion;
					var fresh = getScriptsForCallback(func);
					list = [for (ns in fresh) if (visited.indexOf(ns) < 0) ns];
					idx = 0;
				}
			}
		}
		return ev;
	}

	public function destroy() {
		for (s in scripts) if (s != null) s.destroy();
		scripts = [];
		publicVariables.clear();
		invalidateCache();
	}
}

typedef CneScriptedClassDecl = {
	var name:String;
	var extendName:String;
	var staticVars:Array<{name:String, initExpr:String}>;
	var staticFuncs:Array<{name:String, code:String}>;
	var instanceVars:Array<{name:String, initExpr:String}>;
	var instanceFuncs:Array<{name:String, code:String}>;
	var fullHeaderImports:String;
	var trailingModuleCode:String;
	var filePath:String;
}

class CneScriptedClassStaticProxy {
	public var className:String;
	public var decl:CneScriptedClassDecl;
	public var fields:Map<String, Dynamic> = new Map();
	var initialized:Bool = false;

	public function new(name:String, decl:CneScriptedClassDecl) {
		this.className = name;
		this.decl = decl;
	}

	public function ensureStaticInit() {
		if (initialized) return;
		initialized = true;
		var sb = new StringBuf();
		sb.add(decl.fullHeaderImports);
		sb.add('\n');
		for (sv in decl.staticVars) {
			sb.add('var ' + sv.name + ' = ' + (sv.initExpr != null ? sv.initExpr : 'null') + ';\n');
		}
		for (sf in decl.staticFuncs) {
			sb.add(sf.code + '\n');
		}
		if (decl.trailingModuleCode != null && decl.trailingModuleCode.length > 0) {
			sb.add('\n');
			sb.add(decl.trailingModuleCode);
			sb.add('\n');
		}
		var hs = new CneHScript(decl.filePath, sb.toString());
		hs.load();
		for (sv in decl.staticVars) fields.set(sv.name, hs.get(sv.name));
		for (sf in decl.staticFuncs) fields.set(sf.name, hs.get(sf.name));
		if (hs.interp != null && hs.interp.variables != null) {
			for (k => v in hs.interp.variables) {
				if (!fields.exists(k)) fields.set(k, v);
			}
		}
	}

	public function getStaticField(f:String):Dynamic {
		ensureStaticInit();
		return fields.get(f);
	}

	public function setStaticField(f:String, v:Dynamic):Dynamic {
		ensureStaticInit();
		fields.set(f, v);
		return v;
	}

	public function callStatic(f:String, args:Array<Dynamic>):Dynamic {
		ensureStaticInit();
		var fn = fields.get(f);
		if (Reflect.isFunction(fn)) return Reflect.callMethod(null, fn, args != null ? args : []);
		return null;
	}
}

class CneScriptedClassManager {
	public static var classDecls:Map<String, CneScriptedClassDecl> = new Map();
	public static var staticProxies:Map<String, CneScriptedClassStaticProxy> = new Map();
	public static var sourceModules:Map<String, Dynamic> = new Map();
	public static var fileToClasses:Map<String, Array<String>> = new Map();
	public static var scannedScope:String = '';
	static var hasScannedScope:Bool = false;

	public static function clear() {
		classDecls.clear();
		staticProxies.clear();
		sourceModules.clear();
		fileToClasses.clear();
		scannedScope = '';
		hasScannedScope = false;
	}

	public static inline function getScriptedOwner(o:Dynamic):CneScriptedObject {
		if (o == null) return null;
		if (Std.isOfType(o, CneScriptedBasic)) return cast(o, CneScriptedBasic).__scriptObj;
		if (Std.isOfType(o, CneSprite)) return cast(o, CneSprite).__scriptObj;
		if (Std.isOfType(o, CneText)) return cast(o, CneText).__scriptObj;
		if (Std.isOfType(o, CneShader)) return cast(o, CneShader).__scriptObj;
		if (Std.isOfType(o, CneCamera)) return cast(o, CneCamera).__scriptObj;
		return null;
	}

	public static function unregisterInstance(o:Dynamic) {
		if (Std.isOfType(o, CneScriptedBasic)) cast(o, CneScriptedBasic).__scriptObj = null;
		else if (Std.isOfType(o, CneSprite)) cast(o, CneSprite).__scriptObj = null;
		else if (Std.isOfType(o, CneText)) cast(o, CneText).__scriptObj = null;
		else if (Std.isOfType(o, CneShader)) cast(o, CneShader).__scriptObj = null;
		else if (Std.isOfType(o, CneCamera)) cast(o, CneCamera).__scriptObj = null;
	}

	public static function importModuleInto(name:String, targetImports:Map<String, Dynamic>, ?targetVariables:Map<String, Dynamic>):Dynamic {
		if (name == null || name.length == 0) return null;
		scanActiveMod();
		var norm = name.replace('\\', '/').replace('.', '/');
		if (norm.toLowerCase().endsWith('.hx')) norm = norm.substr(0, norm.length - 3);
		var list = fileToClasses.get(norm);
		if (list == null) {
			var shortKey = norm.split('/').pop();
			if (shortKey != null && shortKey.length > 0)
				list = fileToClasses.get(shortKey);
		}
		if (list == null) {
			var lowNorm = norm.toLowerCase();
			var lowShort = lowNorm.split('/').pop();
			for (k => v in fileToClasses) {
				var lk = k.toLowerCase();
				if (lk == lowNorm || (lowShort != null && lowShort.length > 0 && lk == lowShort)) {
					list = v;
					break;
				}
			}
		}
		if (list == null || list.length == 0) return null;
		var first:Dynamic = null;
		for (clsName in list) {
			var proxy = staticProxies.get(clsName);
			if (proxy != null) {
				if (targetImports != null) targetImports.set(clsName, proxy);
				if (first == null) first = proxy;
				if (proxy.decl != null && proxy.decl.trailingModuleCode != null && proxy.decl.trailingModuleCode.length > 0) {
					proxy.ensureStaticInit();
					for (fk => fv in proxy.fields) {
						if (Reflect.isFunction(fv)) {
							if (targetImports != null && !targetImports.exists(fk)) targetImports.set(fk, fv);
							if (targetVariables != null && !targetVariables.exists(fk)) targetVariables.set(fk, fv);
						}
					}
				}
			}
		}
		return first;
	}

	public static function resolveSourceModule(name:String):Dynamic {
		if (name == null || name.length == 0) return null;
		if (sourceModules.exists(name)) return sourceModules.get(name);
		var rel = name.replace('.', '/');
		for (prefix in ['source/', '']) {
			var p = CnePaths.script(prefix + rel);
			if (CneAssets.exists(p)) {
				var raw = CneAssets.getText(p);
				if (raw != null && !~/\bclass\s+[A-Za-z_]\w*/.match(raw)) {
					var hs = new CneHScript(p, raw);
					hs.load();
					var shortName = name.split('.').pop();
					var exp:Dynamic = hs.get(shortName);
					if (exp == null) exp = hs;
					sourceModules.set(name, exp);
					return exp;
				}
			}
		}
		return null;
	}

	public static function scanActiveMod() {
		var scope = CneAssets.resolveModScope();
		if (hasScannedScope && scannedScope == scope) return;
		clear();
		scannedScope = scope;
		hasScannedScope = true;

		var queue:Array<String> = ['source'];
		while (queue.length > 0) {
			var dir = queue.shift();
			for (entry in CnePaths.getFolderContent(dir, true, MODS)) {
				if (entry.toLowerCase().endsWith('.hx')) {
					var raw = CneAssets.getText(entry);
					if (raw != null) parseClassFile(entry, raw);
				} else {
					#if sys
					var isSubDir = false;
					for (mRoot in CneAssets.resolveContentRoots()) {
						if (mRoot == null) continue;
						var candidate = mRoot + '/' + entry;
						if (FileSystem.exists(candidate) && FileSystem.isDirectory(candidate)) {
							isSubDir = true;
							break;
						}
					}
					if (isSubDir) queue.push(entry);
					#end
				}
			}
		}
	}

	static function extractPkgPrefix(filePath:String):String {
		if (filePath == null) return '';
		var norm = filePath.replace('\\', '/');
		var srcIdx = norm.indexOf('source/');
		var sub = (srcIdx >= 0) ? norm.substr(srcIdx + 7) : norm;
		var lastSlash = sub.lastIndexOf('/');
		if (lastSlash <= 0) return '';
		return sub.substr(0, lastSlash).replace('/', '.');
	}

	static function parseClassFile(filePath:String, raw:String) {
		var clean = CneHScript.sanitizeScriptCode(raw, (new CneParser()).preprocesorValues);
		var reClass = ~/\bclass\s+([A-Za-z_]\w*)(?:\s+extends\s+([A-Za-z0-9_.]+))?\s*\{/;
		var pkgPrefix = extractPkgPrefix(filePath);
		var cleanCursor = 0;
		var rawCursor = 0;
		var sharedHeader:String = null;
		var parsedDecls:Array<CneScriptedClassDecl> = [];

		while (cleanCursor < clean.length && reClass.match(clean.substr(cleanCursor))) {
			var clsName = reClass.matched(1);
			var extName = reClass.matched(2);
			var headerPos = reClass.matchedPos();
			var absHeaderPos = cleanCursor + headerPos.pos;
			if (sharedHeader == null)
				sharedHeader = clean.substr(0, absHeaderPos);
			var bodyStart = absHeaderPos + headerPos.len;

			// extract balanced class body
			var depth = 1;
			var i = bodyStart;
			while (i < clean.length && depth > 0) {
				var c = clean.charAt(i);
				if (c == '"' || c == "'") {
					var q = c; i++;
					while (i < clean.length) {
						if (clean.charAt(i) == '\\') { i += 2; continue; }
						if (clean.charAt(i) == q) { i++; break; }
						i++;
					}
					continue;
				}
				if (c == '/' && i + 1 < clean.length) {
					if (clean.charAt(i + 1) == '/') { var nl = clean.indexOf('\n', i + 2); i = nl < 0 ? clean.length : nl; continue; }
					if (clean.charAt(i + 1) == '*') { var ec = clean.indexOf('*/', i + 2); i = ec < 0 ? clean.length : ec + 2; continue; }
				}
				if (c == '{') depth++;
				else if (c == '}') depth--;
				i++;
			}
			var body = clean.substring(bodyStart, i - 1);
			cleanCursor = i;

			var fullName = (pkgPrefix.length > 0) ? (pkgPrefix + '.' + clsName) : clsName;
			var decl:CneScriptedClassDecl = {
				name: fullName,
				extendName: extName,
				staticVars: [],
				staticFuncs: [],
				instanceVars: [],
				instanceFuncs: [],
				fullHeaderImports: sharedHeader,
				trailingModuleCode: '',
				filePath: filePath
			};
			parsedDecls.push(decl);

			// match corresponding class body in raw source so public/static modifiers remain intact
			var reRawClass = new EReg('\\bclass\\s+' + clsName + '\\b[^\\{]*\\{', '');
			var rawBody = body;
			if (rawCursor < raw.length && reRawClass.match(raw.substr(rawCursor))) {
				var rPos = reRawClass.matchedPos();
				var rawOpenBrace = rawCursor + rPos.pos + rPos.len - 1;
				var rawCloseBrace = findMatchingBrace(raw, rawOpenBrace);
				rawBody = raw.substring(rawOpenBrace + 1, rawCloseBrace);
				rawCursor = rawCloseBrace + 1;
			}
			parseMembers(rawBody, decl);

			classDecls.set(fullName, decl);
			var proxy = new CneScriptedClassStaticProxy(fullName, decl);
			staticProxies.set(fullName, proxy);
			classDecls.set(clsName, decl);
			staticProxies.set(clsName, proxy);
			if (filePath != null && filePath.length > 0) {
				var normPath = filePath.replace('\\', '/');
				if (normPath.toLowerCase().endsWith('.hx')) normPath = normPath.substr(0, normPath.length - 3);
				var modKeys:Array<String> = [];
				var srcIdx = normPath.indexOf('/source/');
				if (srcIdx >= 0) modKeys.push(normPath.substr(srcIdx + 8));
				else if (normPath.startsWith('source/')) modKeys.push(normPath.substr(7));
				var shortMod = normPath.split('/').pop();
				if (shortMod != null && shortMod.length > 0 && !modKeys.contains(shortMod))
					modKeys.push(shortMod);
				for (mk in modKeys) {
					var arr = fileToClasses.get(mk);
					if (arr == null) {
						arr = [];
						fileToClasses.set(mk, arr);
					}
					if (!arr.contains(clsName)) arr.push(clsName);
				}
			}
		}
		if (parsedDecls.length > 0 && cleanCursor < clean.length) {
			var tailCode = clean.substr(cleanCursor).trim();
			if (tailCode.length > 0) {
				for (d in parsedDecls) d.trailingModuleCode = tailCode;
			}
		}
	}

	static function scanInitExprEnd(s:String, fromIdx:Int):Int {
		var pDepth = 0;
		var bDepth = 0;
		var kDepth = 0;
		var idx = fromIdx;
		var len = s.length;
		while (idx < len) {
			var c = s.charAt(idx);
			if (c == '"' || c == "'") {
				var q = c; idx++;
				while (idx < len) {
					if (s.charAt(idx) == '\\') { idx += 2; continue; }
					if (s.charAt(idx) == q) break;
					idx++;
				}
			} else if (c == '/' && idx + 1 < len) {
				if (s.charAt(idx + 1) == '/') { var nl = s.indexOf('\n', idx + 2); idx = nl < 0 ? len : nl; continue; }
				if (s.charAt(idx + 1) == '*') { var ec = s.indexOf('*/', idx + 2); idx = ec < 0 ? len : ec + 2; continue; }
			} else if (c == '(') pDepth++;
			else if (c == ')') { if (pDepth > 0) pDepth--; }
			else if (c == '{') bDepth++;
			else if (c == '}') { if (bDepth > 0) bDepth--; }
			else if (c == '[') kDepth++;
			else if (c == ']') { if (kDepth > 0) kDepth--; }
			else if (c == ';' && pDepth == 0 && bDepth == 0 && kDepth == 0) return idx;
			idx++;
		}
		return idx;
	}

	static function parseMembers(body:String, decl:CneScriptedClassDecl) {
		var i = 0;
		var len:Int = body.length;
		while (i < len) {
			var ch = body.charAt(i);
			if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') { i++; continue; }
			if (ch == '/' && i + 1 < len) {
				if (body.charAt(i + 1) == '/') { var nl = body.indexOf('\n', i); i = nl < 0 ? len : nl + 1; continue; }
				if (body.charAt(i + 1) == '*') { var ec = body.indexOf('*/', i + 2); i = ec < 0 ? len : ec + 2; continue; }
			}
			if (ch == '}') break;

			var rest = body.substr(i);
			var mFunc = ~/^(?:(?:public|private|override|inline|static)\s+)*function\s+([A-Za-z_]\w*)\s*\(/;
			if (mFunc.match(rest)) {
				var sigText = mFunc.matched(0);
				var isStatic = sigText.indexOf('static') >= 0;
				var fnName = mFunc.matched(1);
				var openB = findFuncBodyBrace(rest, mFunc.matchedPos().len - 1);
				var closeB = (openB >= 0) ? findMatchingBrace(rest, openB) : -1;
				var fnEnd:Int = -1;
				if (openB >= 0 && closeB >= openB) {
					fnEnd = closeB;
				} else {
					// Single-expression / single-statement function body without curly braces (e.g. `function apply(cam) for (...) cam.addShader(s);`)
					var pOpen:Int = mFunc.matchedPos().len - 1;
					var pDepth:Int = 0;
					var pIdx:Int = pOpen;
					while (pIdx < rest.length) {
						var pc = rest.charAt(pIdx);
						if (pc == '(') pDepth++;
						else if (pc == ')') { pDepth--; if (pDepth <= 0) { pIdx++; break; } }
						pIdx++;
					}
					var semi = scanInitExprEnd(rest, pIdx);
					if (semi < rest.length && rest.charAt(semi) == ';') fnEnd = semi;
				}
				if (fnEnd < 0) {
					i++;
					continue;
				}
				var rawFn = rest.substring(0, fnEnd + 1);
				var cleanedFn = ~/^(?:(?:public|private|override|inline|static)\s+)+/.replace(rawFn, '');
				if (isStatic) decl.staticFuncs.push({name: fnName, code: cleanedFn});
				else decl.instanceFuncs.push({name: fnName, code: cleanedFn});
				i += fnEnd + 1;
				continue;
			}

			var mVarHead = ~/^(?:(?:public|private|static|inline|final)\s+)*(?:var|final)\s+([A-Za-z_]\w*)(\s*\([^)]*\))?(?:\s*:\s*[^=;]+)?\s*(=|;)/;
			if (mVarHead.match(rest)) {
				var vText = mVarHead.matched(0);
				var isStatic = vText.indexOf('static') >= 0;
				var vName = mVarHead.matched(1);
				var propAccess = mVarHead.matched(2);
				var sep = mVarHead.matched(3);
				var headLen = mVarHead.matchedPos().len;
				var vInit:String = null;
				var endSemi = i + headLen - 1;
				if (sep == '=') {
					endSemi = scanInitExprEnd(body, i + headLen);
					vInit = body.substring(i + headLen, endSemi).trim();
					if (vInit != null) vInit = CneHScript.sanitizeScriptCode(vInit, null);
				}
				var isGetterOnly = (propAccess != null && vInit == null && propAccess.indexOf('get') >= 0);
				if (!isGetterOnly) {
					if (isStatic) decl.staticVars.push({name: vName, initExpr: vInit});
					else decl.instanceVars.push({name: vName, initExpr: vInit});
				}
				i = endSemi + 1;
				continue;
			}
			i++;
		}
	}

	static function findFuncBodyBrace(s:String, fromParen:Int):Int {
		var pDepth = 0;
		var idx = fromParen;
		var len = s.length;
		while (idx < len) {
			var c = s.charAt(idx);
			if (c == '"' || c == "'") {
				var q = c; idx++;
				while (idx < len) {
					if (s.charAt(idx) == '\\') { idx += 2; continue; }
					if (s.charAt(idx) == q) break;
					idx++;
				}
			} else if (c == '(') pDepth++;
			else if (c == ')') { pDepth--; if (pDepth <= 0) { idx++; break; } }
			idx++;
		}
		inline function skipWsComments() {
			while (idx < len) {
				var c = s.charAt(idx);
				if (c == ' ' || c == '\t' || c == '\n' || c == '\r') { idx++; continue; }
				if (c == '/' && idx + 1 < len) {
					if (s.charAt(idx + 1) == '/') { var nl = s.indexOf('\n', idx + 2); idx = nl < 0 ? len : nl + 1; continue; }
					if (s.charAt(idx + 1) == '*') { var ec = s.indexOf('*/', idx + 2); idx = ec < 0 ? len : ec + 2; continue; }
				}
				break;
			}
		}
		skipWsComments();
		// Optional return type annotation `: ReturnType` (supports generics <...>, function types ->, parenthesized types)
		if (idx < len && s.charAt(idx) == ':') {
			idx++;
			var gDepth = 0;
			var tParen = 0;
			while (idx < len) {
				skipWsComments();
				if (idx >= len) break;
				var tc = s.charAt(idx);
				if (tc == '<') { gDepth++; idx++; continue; }
				if (tc == '>') { if (gDepth > 0) { gDepth--; idx++; continue; } else break; }
				if (tc == '(') { tParen++; idx++; continue; }
				if (tc == ')') { if (tParen > 0) { tParen--; idx++; continue; } else break; }
				if (tc == '-' && idx + 1 < len && s.charAt(idx + 1) == '>') { idx += 2; continue; }
				if (gDepth > 0 || tParen > 0) { idx++; continue; }
				if ((tc >= 'a' && tc <= 'z') || (tc >= 'A' && tc <= 'Z') || (tc >= '0' && tc <= '9') || tc == '_' || tc == '.' || tc == '?') {
					idx++;
					continue;
				}
				break;
			}
			skipWsComments();
		}
		if (idx < len && s.charAt(idx) == '{') return idx;
		return -1;
	}

	static function findMatchingBrace(s:String, openIdx:Int):Int {
		var d = 0;
		var idx = openIdx;
		while (idx < s.length) {
			var c = s.charAt(idx);
			if (c == '"' || c == "'") {
				var q = c; idx++;
				while (idx < s.length) {
					if (s.charAt(idx) == '\\') { idx += 2; continue; }
					if (s.charAt(idx) == q) break;
					idx++;
				}
			} else if (c == '/' && idx + 1 < s.length) {
				if (s.charAt(idx + 1) == '/') { var nl = s.indexOf('\n', idx + 2); idx = nl < 0 ? s.length : nl; continue; }
				if (s.charAt(idx + 1) == '*') { var ec = s.indexOf('*/', idx + 2); idx = ec < 0 ? s.length : ec + 2; continue; }
			} else if (c == '{') d++;
			else if (c == '}') { d--; if (d <= 0) return idx; }
			idx++;
		}
		return s.length - 1;
	}

	public static function getClassDecl(name:String):CneScriptedClassDecl {
		scanActiveMod();
		return classDecls.get(name);
	}

	public static function getStaticProxy(name:String):CneScriptedClassStaticProxy {
		scanActiveMod();
		return staticProxies.get(name);
	}

	public static function instantiate(name:String, args:Array<Dynamic>):Dynamic {
		var decl = getClassDecl(name);
		if (decl == null) return null;

		var sb = new StringBuf();
		sb.add(decl.fullHeaderImports);
		sb.add('\n');
		for (iv in decl.instanceVars)
			sb.add('var ' + iv.name + ' = ' + (iv.initExpr != null ? iv.initExpr : 'null') + ';\n');
		for (fn in decl.instanceFuncs)
			sb.add(fn.code + '\n');

		var obj = new CneScriptedObject(name);
		var hs = new CneHScript(decl.filePath, sb.toString());
		obj.__interp = hs.interp;
		hs.interp.variables.set('this', obj);
		var shortClsName = name.split('.').pop();
		var staticProxy = staticProxies.get(name);
		if (staticProxy == null && shortClsName != null)
			staticProxy = staticProxies.get(shortClsName);
		if (staticProxy != null) {
			staticProxy.ensureStaticInit();
			for (fk => fv in staticProxy.fields) {
				if (!hs.interp.variables.exists(fk))
					hs.interp.variables.set(fk, fv);
			}
			if (shortClsName != null && shortClsName.length > 0)
				hs.interp.variables.set(shortClsName, staticProxy);
		}

		var ext = (decl.extendName != null) ? decl.extendName : '';
		inline function buildBase(sArgs:Array<Dynamic>):Dynamic {
			if (obj.__base != null) return obj.__base;
			if (ext.indexOf('CustomShader') >= 0 || ext.indexOf('FunkinShader') >= 0 || ext.indexOf('Shader') >= 0) {
				var shName:String = (sArgs.length > 0 && sArgs[0] != null) ? Std.string(sArgs[0]) : '';
				var sh = new CneCustomShader(shName);
				sh.__scriptObj = obj;
				obj.__base = sh;
			} else if (ext.indexOf('UISprite') >= 0) {
				var ui = new CneUISprite(sArgs.length > 0 ? sArgs[0] : 0, sArgs.length > 1 ? sArgs[1] : 0);
				ui.__scriptObj = obj;
				obj.__base = ui;
			} else if (ext.indexOf('FunkinSprite') >= 0 || ext.indexOf('FlxSprite') >= 0) {
				var sp = new CneSprite(sArgs.length > 0 ? sArgs[0] : 0, sArgs.length > 1 ? sArgs[1] : 0);
				sp.__scriptObj = obj;
				obj.__base = sp;
			} else if (ext.indexOf('FunkinText') >= 0 || ext.indexOf('FlxText') >= 0) {
				var tx = new CneText(sArgs.length > 0 ? sArgs[0] : 0, sArgs.length > 1 ? sArgs[1] : 0, sArgs.length > 2 ? sArgs[2] : 0, sArgs.length > 3 ? sArgs[3] : "", sArgs.length > 4 ? sArgs[4] : 8);
				tx.__scriptObj = obj;
				obj.__base = tx;
			} else if (ext.indexOf('FlxTypedGroup') >= 0 || ext.indexOf('FlxGroup') >= 0) {
				obj.__base = new FlxTypedGroup<Dynamic>();
			} else if (ext.indexOf('FunkinCamera') >= 0 || ext.indexOf('FlxCamera') >= 0) {
				var cam = new CneCamera();
				cam.__scriptObj = obj;
				obj.__base = cam;
			} else if (ext.indexOf('FlxBasic') >= 0) {
				obj.__base = new CneScriptedBasic(obj);
			}
			return obj.__base;
		}
		hs.interp.variables.set('super', Reflect.makeVarArgs(function(sArgs:Array<Dynamic>) {
			return buildBase(sArgs);
		}));

		hs.load();
		for (iv in decl.instanceVars) obj.__fields.set(iv.name, hs.get(iv.name));
		for (fn in decl.instanceFuncs) obj.__fields.set(fn.name, hs.get(fn.name));

		var ctor = obj.__fields.get('new');
		if (Reflect.isFunction(ctor)) {
			try { Reflect.callMethod(obj, ctor, args != null ? args : []); } catch (e:Dynamic) {
				trace('[CneScriptedClass] Error constructing ' + name + ': ' + e);
			}
		} else if (ext.length > 0) {
			try { buildBase(args != null ? args : []); } catch (e:Dynamic) {
				trace('[CneScriptedClass] Error auto-constructing base for ' + name + ': ' + e);
			}
		}
		return (obj.__base != null) ? obj.__base : obj;
	}
}

class CneGlobalScript {
	public static var scripts:CneScriptPack = null;
	public static var sharedPublicVars:Map<String, Dynamic> = new Map();
	static var loadedScope:String = '';
	static var _isInitializing:Bool = false;

	public static function init() {
		var scope = CneAssets.resolveModScope();
		if (scripts != null && loadedScope == scope) return;
		destroy();
		loadedScope = scope;
		CneScriptedClassManager.scanActiveMod();
		scripts = new CneScriptPack('GlobalScript');
		scripts.publicVariables = sharedPublicVars;

		var gPath = CnePaths.script('data/global');
		if (CneAssets.exists(gPath)) {
			_isInitializing = true;
			var gs = new CneHScript(gPath);
			scripts.add(gs);
			gs.load();
			if (gs.get('new') != null) {
				try { gs.call('new', []); } catch (e:Dynamic) { trace('[CNEGlobal] new() error: ' + e); }
			}
			_isInitializing = false;
			syncAllExports();
			// init global.hx save defaults before stage scripts run
			CneOptions.save.ensureDefaults();
		}
	}

	public static function notifyScriptCreated(hs:CneHScript) {
		if (_isInitializing || scripts == null || hs == null) return;
		if (hs.path != null && hs.path.toLowerCase().endsWith('data/global.hx')) return;
		scripts.call('onScriptCreated', [hs]);
	}

	public static function syncAllExports() {
		if (scripts == null) return;
		for (s in scripts.scripts) {
			if (s != null) {
				s.syncExportsToPublic();
				for (k => v in s.publicVariables)
					sharedPublicVars.set(k, v);
			}
		}
	}

	public static function call(func:String, ?args:Array<Dynamic>):Dynamic {
		if (scripts == null) return null;
		var res = scripts.call(func, args);
		if (func == 'preStateCreate' || func == 'create') syncAllExports();
		return res;
	}

	public static function event<T:CneScriptEvent>(func:String, ev:T):T {
		if (scripts == null) return ev;
		return scripts.event(func, ev);
	}

	public static function destroy() {
		if (scripts != null) {
			try { scripts.call('preStateSwitch', []); } catch (_:Dynamic) {}
			try { scripts.call('destroy', []); } catch (_:Dynamic) {}
			scripts.destroy();
			scripts = null;
		}
		sharedPublicVars.clear();
		loadedScope = '';
	}
}

class CneModState extends MusicBeatState {
	public static var lastName:String = null;
	public static var lastData:Dynamic = null;
	public static var _switchGen:Int = 0;
	public var scriptName:String;
	public var data:Dynamic = null;
	public var stateScript:CneHScript = null;
	public var subScripts:Array<CneHScript> = [];
	var _exitedFallback:Bool = false;
	static var _exitCloseNormalGfx:FlxGraphic = null;
	static var _exitCloseHoverGfx:FlxGraphic = null;
	var _overlayCam:FlxCamera = null;
	var _exitBtnBg:FlxSprite = null;
	var _exitBtnHovered:Bool = false;

	public function new(name:String, ?data:Dynamic) {
		super();
		if (name != null && name != lastName) {
			lastName = name;
			lastData = null;
		}
		if (data != null) lastData = data;
		this.scriptName = (name != null) ? name : lastName;
		this.data = (data != null) ? data : lastData;
	}

	function exitToFallback(reason:String) {
		if (_exitedFallback) return;
		_exitedFallback = true;
		backend.DebugTrace.code('WARN:CNE_MODSTATE', (scriptName != null ? scriptName : '?') + ' -> ' + reason);
		if (online.OnlineManager.isInMatch()) {
			CNECompact.clearPendingSong();
			MusicBeatState.switchState(new online.states.OnlineRoomState());
			return;
		}
		if (CNECompact.inModMenuMode) {
			var curLow:String = (scriptName != null) ? scriptName.trim().toLowerCase() : '';
			var mainSt:String = CNECompact.modMenuMainState;
			if (mainSt != null && mainSt.length > 0 && mainSt.toLowerCase() != curLow && !CNECompact._modMenuMainFailed) {
				CNECompact._modMenuMainFailed = true;
				MusicBeatState.switchState(new CneModState(mainSt));
				return;
			}
			CNECompact.exitModMenuToModsState();
			return;
		}
		states.PlayState.chartingMode = false;
		CNECompact.clearPendingSong();
		Paths.playMenuMusic();
		if (states.PlayState.isStoryMode)
			MusicBeatState.switchState(new states.StoryMenuState());
		else
			MusicBeatState.switchState(new states.FreeplayState());
	}

	static function getCloseCircleGraphic(hovered:Bool):FlxGraphic {
		var cached = hovered ? _exitCloseHoverGfx : _exitCloseNormalGfx;
		if (cached != null && !cached.isDestroyed) return cached;
		var sz:Int = 84; // 2x supersampled for razor-sharp circle + X
		var bmp = new openfl.display.BitmapData(sz, sz, true, 0x00000000);
		var shp = new openfl.display.Shape();
		var g = shp.graphics;
		var cx:Float = sz * 0.5;
		var r:Float = cx - 4.0;
		// Soft drop shadow halo
		g.beginFill(0x000000, hovered ? 0.36 : 0.28);
		g.drawCircle(cx, cx + 1.5, r + 2.0);
		g.endFill();
		// Translucent glass fill
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(sz, sz, Math.PI * 0.5, 0, 0);
		if (hovered) {
			g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xEF4444, 0xB91C1C], [0.92, 0.88], [0, 255], mat);
		} else {
			g.beginGradientFill(openfl.display.GradientType.LINEAR, [0x1C2436, 0x0C101B], [0.80, 0.74], [0, 255], mat);
		}
		g.drawCircle(cx, cx, r);
		g.endFill();
		// Subtle glass rim
		g.lineStyle(2.2, hovered ? 0xFECACA : 0xFFFFFF, hovered ? 0.78 : 0.34);
		g.drawCircle(cx, cx, r - 0.8);
		// Crisp rounded-cap X glyph
		var arm:Float = r * 0.36;
		g.lineStyle(5.4, 0xFFFFFF, hovered ? 1.0 : 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(cx - arm, cx - arm);
		g.lineTo(cx + arm, cx + arm);
		g.moveTo(cx + arm, cx - arm);
		g.lineTo(cx - arm, cx + arm);
		bmp.draw(shp, null, null, null, null, true);
		var key = hovered ? '__cne_modmenu_close_hover' : '__cne_modmenu_close_normal';
		var gfx = FlxGraphic.fromBitmapData(bmp, false, key, false);
		if (gfx != null) { gfx.persist = true; gfx.destroyOnNoUse = false; }
		if (hovered) _exitCloseHoverGfx = gfx else _exitCloseNormalGfx = gfx;
		return gfx;
	}

	function buildBetaOverlay() {
		if (!CNECompact.inModMenuMode) return;
		_overlayCam = new FlxCamera();
		_overlayCam.bgColor = 0;
		FlxG.cameras.add(_overlayCam, false);

		var btnSz:Int = #if mobile 44 #else 38 #end;
		var bx:Float = FlxG.width - btnSz - 14;
		var by:Float = 14;

		_exitBtnBg = new FlxSprite(bx, by);
		var normGfx = getCloseCircleGraphic(false);
		if (normGfx != null) _exitBtnBg.loadGraphic(normGfx);
		_exitBtnBg.setGraphicSize(btnSz, btnSz);
		_exitBtnBg.updateHitbox();
		_exitBtnBg.antialiasing = true;
		_exitBtnBg.scrollFactor.set();
		_exitBtnBg.cameras = [_overlayCam];
		add(_exitBtnBg);

		#if mobile
		if (touchPad != null) {
			touchPad.cameras = [_overlayCam];
			remove(touchPad, false);
			add(touchPad);
		}
		#end
	}

	function ensureOverlayCameraOnTop() {
		if (_overlayCam == null || FlxG.cameras == null || FlxG.cameras.list == null) return;
		var list = FlxG.cameras.list;
		if (list.length > 0 && list[list.length - 1] != _overlayCam) {
			FlxG.cameras.remove(_overlayCam, false);
			FlxG.cameras.add(_overlayCam, false);
		}
		#if mobile
		if (touchPad != null && touchPad.cameras != null && (touchPad.cameras.length != 1 || touchPad.cameras[0] != _overlayCam))
			touchPad.cameras = [_overlayCam];
		#end
	}

	override public function create() {
		super.create();
		if (online.OnlineManager.isInMatch()) {
			exitToFallback('blocked_online');
			return;
		}
		if (CNECompact.inModMenuMode && CNECompact.modMenuFolder.length > 0) {
			Mods.currentModDirectory = CNECompact.modMenuFolder;
			CNECompact.ensureModMounted(CNECompact.modMenuFolder);
			CneGlobalScript.init();
			CneGlobalScript.call('preStateCreate', [this]);
		}
		MusicBeatState.ensureMouseCursorAlive(true);
		FlxG.mouse.visible = true;

		if (scriptName == null || scriptName.trim().length == 0) {
			exitToFallback('empty_name');
			return;
		}
		var cleanName:String = scriptName.trim();
		var sp:String = cleanName.toLowerCase().endsWith('.hx')
			? ('data/states/' + cleanName)
			: CnePaths.script('data/states/' + cleanName);
		if (!CneAssets.exists(sp)) {
			exitToFallback('missing:' + sp);
			return;
		}
		if (CNECompact.inModMenuMode && !CNECompact.isTransientModState(cleanName)) {
			CNECompact.modMenuLastState = cleanName;
		}
		stateScript = new CneHScript(sp);
		stateScript.setParent(this);
		stateScript.set('state', this);
		stateScript.set('this', this);
		stateScript.set('data', data);
		stateScript.set('controls', CnePlayerSettings.solo.controls);
		stateScript.set('openSubState', function(sub:Dynamic) {
			if (sub != null && Std.isOfType(sub, flixel.FlxSubState))
				this.openSubState(cast sub);
		});
		stateScript.load();
		if (!stateScript.didLoad || !stateScript.active) {
			exitToFallback('load_failed:' + sp);
			return;
		}
		backend.DebugTrace.code('CNE:MODSTATE', cleanName + ' ok');
		var prevGen = _switchGen;
		stateScript.call('create', []);
		if (_switchGen != prevGen || _exitedFallback) return;
		if (stateScript.lastCallError != null) {
			exitToFallback('create_err:' + stateScript.lastCallError);
			return;
		}
		stateScript.call('postCreate', []);
		if (_switchGen != prevGen || _exitedFallback) return;
		if (stateScript.lastCallError != null) {
			exitToFallback('postCreate_err:' + stateScript.lastCallError);
			return;
		}
		if (!stateScript.active) {
			exitToFallback('disabled:' + cleanName);
			return;
		}
		CNECompact._modMenuMainFailed = false;
		buildBetaOverlay();
	}

	override public function update(elapsed:Float) {
		if (_exitedFallback) return;
		if (FlxG.mouse.justMoved || FlxG.mouse.justPressed) {
			MusicBeatState.ensureMouseCursorAlive(true);
			FlxG.mouse.visible = true;
		}
		if (CNECompact.inModMenuMode) {
			ensureOverlayCameraOnTop();
			if (FlxG.keys.justPressed.F8 || (FlxG.keys.pressed.SHIFT && FlxG.keys.justPressed.ESCAPE)) {
				CNECompact.exitModMenuToModsState();
				return;
			}
			if (_exitBtnBg != null && _overlayCam != null) {
				var overExit:Bool = FlxG.mouse.overlaps(_exitBtnBg, _overlayCam);
				if (overExit != _exitBtnHovered) {
					_exitBtnHovered = overExit;
					var g = getCloseCircleGraphic(overExit);
					if (g != null) _exitBtnBg.loadGraphic(g);
					var baseSz:Float = #if mobile 44.0 #else 38.0 #end;
					var targetScale:Float = (baseSz / 84.0) * (overExit ? 1.07 : 1.0);
					_exitBtnBg.scale.set(targetScale, targetScale);
				}
				if (overExit && FlxG.mouse.justPressed) {
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
					CNECompact.exitModMenuToModsState();
					return;
				}
			}
		}
		if (FlxG.sound.music != null && FlxG.sound.music.playing) {
			backend.Conductor.songPosition = FlxG.sound.music.time;
		}
		if (stateScript != null && stateScript.active) {
			stateScript.call('update', [elapsed]);
			if (_exitedFallback) return;
		}
		for (sub in subScripts.copy()) {
			if (sub != null && sub.active) {
				sub.call('update', [elapsed]);
				if (_exitedFallback) return;
			}
		}
		super.update(elapsed);
		if (stateScript != null && stateScript.active && !_exitedFallback) {
			stateScript.call('postUpdate', [elapsed]);
		}
		for (sub in subScripts.copy()) {
			if (sub != null && sub.active && !_exitedFallback)
				sub.call('postUpdate', [elapsed]);
		}
	}

	override public function stepHit() {
		super.stepHit();
		CneConductor.curStep = curStep;
		CneConductor.onStepHit.dispatch(curStep);
		if (stateScript != null && stateScript.active && !_exitedFallback)
			stateScript.call('stepHit', [curStep]);
		for (sub in subScripts.copy())
			if (sub != null && sub.active && !_exitedFallback)
				sub.call('stepHit', [curStep]);
	}

	override public function beatHit() {
		super.beatHit();
		CneConductor.curBeat = curBeat;
		CneConductor.onBeatHit.dispatch(curBeat);
		if (stateScript != null && stateScript.active && !_exitedFallback)
			stateScript.call('beatHit', [curBeat]);
		for (sub in subScripts.copy())
			if (sub != null && sub.active && !_exitedFallback)
				sub.call('beatHit', [curBeat]);
	}

	override public function destroy() {
		for (sub in subScripts) {
			if (sub != null) {
				sub.call('destroy', []);
				sub.destroy();
			}
		}
		subScripts = [];
		if (stateScript != null) {
			stateScript.call('destroy', []);
			stateScript.destroy();
			stateScript = null;
		}
		if (_overlayCam != null) {
			try { FlxG.cameras.remove(_overlayCam, true); } catch (_:Dynamic) {}
			_overlayCam = null;
		}
		super.destroy();
		CneAssets.clearCaches(false, false);
	}
}

class CneModSubState extends MusicBeatSubstate {
	public var scriptName:String;
	public var data:Dynamic = null;
	public var stateScript:CneHScript = null;
	var _closed:Bool = false;

	public function new(name:String, ?data:Dynamic) {
		super();
		this.scriptName = name;
		this.data = data;
	}

	override public function create() {
		super.create();
		if (online.OnlineManager.isInMatch() || scriptName == null || scriptName.trim().length == 0) {
			_closed = true;
			close();
			return;
		}
		var cleanName:String = scriptName.trim();
		var sp:String = cleanName.toLowerCase().endsWith('.hx')
			? ('data/states/' + cleanName)
			: CnePaths.script('data/states/' + cleanName);
		if (!CneAssets.exists(sp)) {
			_closed = true;
			close();
			return;
		}
		stateScript = new CneHScript(sp);
		stateScript.setParent(this);
		stateScript.set('state', this);
		stateScript.set('this', this);
		stateScript.set('data', data);
		stateScript.set('controls', CnePlayerSettings.solo.controls);
		stateScript.load();
		if (!stateScript.didLoad || !stateScript.active) {
			_closed = true;
			close();
			return;
		}
		stateScript.call('create', []);
		if (!_closed && stateScript.active) stateScript.call('postCreate', []);
	}

	override public function update(elapsed:Float) {
		if (_closed) return;
		if (stateScript != null && stateScript.active) stateScript.call('update', [elapsed]);
		super.update(elapsed);
		if (!_closed && stateScript != null && stateScript.active) stateScript.call('postUpdate', [elapsed]);
	}

	override public function destroy() {
		_closed = true;
		if (stateScript != null) {
			stateScript.call('destroy', []);
			stateScript.destroy();
			stateScript = null;
		}
		super.destroy();
	}
}

// multikey & core cne gameplay objects

class CneMultiKey {
	public static inline var MIN_KEYS:Int = 1;
	public static inline var MAX_KEYS:Int = 20;

	public static final ANIM_NAMES:Array<String> = ['left', 'down', 'up', 'right'];
	public static final COLOR_NAMES:Array<String> = ['purple', 'blue', 'green', 'red'];
	public static final PIXEL_INDICES:Array<Int> = [0, 1, 2, 3];
	static var _psychRgbPalettes:Array<shaders.RGBPalette> = null;

	public static function getPsychNoteRGBPalette(dir:Int):shaders.RGBPalette {
		var idx:Int = dir % 4;
		if (idx < 0) idx += 4;
		if (_psychRgbPalettes == null) _psychRgbPalettes = [null, null, null, null];
		var pal = _psychRgbPalettes[idx];
		if (pal == null) {
			pal = new shaders.RGBPalette();
			_psychRgbPalettes[idx] = pal;
		}
		var arr = (ClientPrefs.data != null && ClientPrefs.data.arrowRGB != null && idx < ClientPrefs.data.arrowRGB.length)
			? ClientPrefs.data.arrowRGB[idx] : null;
		if (arr != null && arr.length >= 3) {
			pal.r = arr[0];
			pal.g = arr[1];
			pal.b = arr[2];
		} else {
			switch (idx) {
				case 0: pal.r = 0xFFC24B99; pal.g = 0xFFFFFFFF; pal.b = 0xFF3C1F56;
				case 1: pal.r = 0xFF00FFFF; pal.g = 0xFFFFFFFF; pal.b = 0xFF1542B7;
				case 2: pal.r = 0xFF12FA05; pal.g = 0xFFFFFFFF; pal.b = 0xFF0A4447;
				default: pal.r = 0xFFF9393F; pal.g = 0xFFFFFFFF; pal.b = 0xFF651038;
			}
		}
		return pal;
	}

	public static function clampKeyCount(k:Int):Int {
		if (k < MIN_KEYS) return 4;
		return (k > MAX_KEYS) ? MAX_KEYS : k;
	}

	public static function getScale(keyCount:Int):Float {
		var k = clampKeyCount(keyCount);
		if (k <= 4) return 0.7;
		if (k == 5) return 0.65;
		if (k == 6) return 0.58;
		if (k == 7) return 0.52;
		if (k == 8) return 0.46;
		if (k == 9) return 0.42;
		return Math.max(0.24, 0.7 * Math.pow(0.88, k - 4));
	}

	public static function getSpacing(keyCount:Int):Float {
		return 160.0 * getScale(keyCount);
	}

	// lane pattern maps arbitrary key count (1..20) onto 4-color directions (0=L,1=D,2=U,3=R)
	public static function getPatternForCount(keyCount:Int):Array<Int> {
		var k = clampKeyCount(keyCount);
		return switch (k) {
			case 1: [2];
			case 2: [0, 3];
			case 3: [0, 2, 3];
			case 4: [0, 1, 2, 3];
			case 5: [0, 1, 2, 2, 3];
			case 6: [0, 2, 3, 0, 1, 3];
			case 7: [0, 2, 3, 2, 0, 1, 3];
			case 8: [0, 1, 2, 3, 0, 1, 2, 3];
			case 9: [0, 1, 2, 3, 2, 0, 1, 2, 3];
			default: [for (i in 0...k) i % 4];
		};
	}

	// Characters with >4 custom singAnims (e.g. singEXTRA1/2) index directly by lane so 0..3 stay L/D/U/R.
	public static inline function resolveSingDirection(sl:CneStrumLine, rawLane:Int, ?char:CneCharacter):Int {
		var kc:Int = (sl != null && sl.keyCount > 0) ? sl.keyCount : 4;
		var norm:Int = ((rawLane % kc) + kc) % kc;
		if (kc > 4 && char != null && char.singAnims != null && char.singAnims.length > 4) {
			return norm % char.singAnims.length;
		}
		var pat = getPatternForCount(kc);
		return pat[norm % pat.length] % 4;
	}

	public static function getDefaultKeysForCount(keyCount:Int, ?includeModSave4K:Bool = false):Array<Array<Int>> {
		var k = clampKeyCount(keyCount);
		var res:Array<Array<Int>> = null;
		if (k <= 9 && ClientPrefs.keyBinds != null) {
			if (k == 4) {
				var l = ClientPrefs.keyBinds.get('note_left');
				var d = ClientPrefs.keyBinds.get('note_down');
				var u = ClientPrefs.keyBinds.get('note_up');
				var r = ClientPrefs.keyBinds.get('note_right');
				var out:Array<Array<Int>> = [
					l != null ? l.copy() : [FlxKey.A, FlxKey.LEFT],
					d != null ? d.copy() : [FlxKey.S, FlxKey.DOWN],
					u != null ? u.copy() : [FlxKey.W, FlxKey.UP],
					r != null ? r.copy() : [FlxKey.D, FlxKey.RIGHT]
				];
				// as long as a key is not already bound to a different 4K lane
				if (includeModSave4K && FlxG.save != null && FlxG.save.data != null) {
					for (lane in 0...4) {
						var extraDyn:Dynamic = Reflect.field(FlxG.save.data, '4k' + lane);
						var extraKey:Int = (extraDyn != null) ? Std.int(extraDyn) : 0;
						if (extraKey <= 0) continue;
						var conflict = false;
						for (other in 0...4) {
							if (other != lane && out[other].indexOf(extraKey) >= 0) {
								conflict = true;
								break;
							}
						}
						if (!conflict && out[lane].indexOf(extraKey) < 0)
							out[lane].push(extraKey);
					}
				}
				res = out;
			} else {
				var maniaArr = ManiaUtil.getKeysArray(k - 1);
				if (maniaArr != null && maniaArr.length == k) {
					var out:Array<Array<Int>> = [];
					for (act in maniaArr) {
						var binds = ClientPrefs.keyBinds.get(act);
						out.push(binds != null ? binds : []);
					}
					res = out;
				}
			}
		}
		if (res == null) {
			var fallbackPool:Array<Int> = [
				FlxKey.A, FlxKey.S, FlxKey.D, FlxKey.F, FlxKey.G,
				FlxKey.H, FlxKey.J, FlxKey.K, FlxKey.L, FlxKey.SPACE,
				FlxKey.Z, FlxKey.X, FlxKey.C, FlxKey.V, FlxKey.B,
				FlxKey.N, FlxKey.M, FlxKey.Q, FlxKey.W, FlxKey.E
			];
			res = [for (i in 0...k) [fallbackPool[i % fallbackPool.length]]];
		}
		for (i in 0...k) {
			var ck = CneControlsProxy.getControlKeys(k + 'k' + i);
			if (ck != null) res[i] = ck;
		}
		return res;
	}

	public static function buildKeyCountTimeline(chart:CneChartData, slId:Int):Array<{time:Float, kc:Int}> {
		var keyChanges:Array<{time:Float, kc:Int}> = [];
		if (chart == null || chart.events == null) return keyChanges;
		for (ev in chart.events) {
			if (ev == null || (ev.name != 'Set Key Count' && ev.name != 'Change Key Count')) continue;
			if (ev.params == null || ev.params.length == 0 || ev.params[0] == null) continue;
			var newK = Std.parseInt(Std.string(ev.params[0]));
			if (newK == null || newK <= 0) continue;
			var affectsThis = false;
			if (ev.params.length >= 4 && Std.isOfType(ev.params[2], Bool)) {
				if (ev.params[2] == true) affectsThis = true;
				else if (ev.params[3] != null) affectsThis = (Std.parseInt(Std.string(ev.params[3])) == slId);
			} else if (ev.name == 'Change Key Count') {
				if (ev.params.length > 1 && ev.params[1] != null && !Std.isOfType(ev.params[1], Bool))
					affectsThis = (Std.parseInt(Std.string(ev.params[1])) == slId);
				else
					affectsThis = true;
			} else if (ev.params.length > 1 && ev.params[1] != null && !Std.isOfType(ev.params[1], Bool)) {
				affectsThis = (Std.parseInt(Std.string(ev.params[1])) == slId);
			} else {
				affectsThis = true;
			}
			if (affectsThis) keyChanges.push({time: ev.time, kc: clampKeyCount(newK)});
		}
		if (keyChanges.length > 1) {
			keyChanges.sort(function(a, b) return (a.time < b.time) ? -1 : ((a.time > b.time) ? 1 : 0));
		}
		return keyChanges;
	}

	public static inline function getKeyCountAtTime(keyChanges:Array<{time:Float, kc:Int}>, noteTime:Float, fallbackKc:Int):Int {
		if (keyChanges == null || keyChanges.length == 0) return fallbackKc;
		var curKc:Int = keyChanges[0].kc;
		for (ki in 0...keyChanges.length) {
			var ch = keyChanges[ki];
			if (ki == 0 || noteTime >= ch.time) curKc = ch.kc;
			else break;
		}
		return curKc;
	}

	public static function resolveSongKeyCount(chart:CneChartData):Int {
		if (chart == null) return 4;
		var maxK = 4;
		if (chart.strumLines != null) {
			for (slIdx in 0...chart.strumLines.length) {
				var sl = chart.strumLines[slIdx];
				if (sl == null) continue;
				if (sl.keyCount != null && sl.keyCount > maxK)
					maxK = sl.keyCount;
				var slEvents = buildKeyCountTimeline(chart, slIdx);
				for (ev in slEvents)
					if (ev.kc > maxK) maxK = ev.kc;
				if (slEvents.length == 0 && (sl.keyCount == null || sl.keyCount <= 0) && sl.notes != null) {
					for (n in sl.notes) {
						if (n != null && n.id >= maxK && n.id < MAX_KEYS)
							maxK = n.id + 1;
					}
				}
			}
		}
		if (chart.meta != null && chart.meta.customValues != null) {
			var cv = chart.meta.customValues;
			var kVal:Dynamic = Reflect.field(cv, 'keyCount');
			if (kVal == null) kVal = Reflect.field(cv, 'mania');
			if (kVal != null) {
				var parsed = Std.parseInt(Std.string(kVal));
				if (parsed != null && parsed > maxK) maxK = parsed;
			}
		}
		var mkXmlPath = 'data/multikeyData.xml';
		if (CneAssets.exists(mkXmlPath) && chart.meta != null) {
			try {
				var raw = CneAssets.getText(mkXmlPath);
				var doc = Xml.parse(raw).firstElement();
				var sLow = (chart.meta.name != null) ? chart.meta.name.toLowerCase() : '';
				for (node in doc.elements()) {
					var n = node.get('song');
					if (n != null && n.toLowerCase() == sLow && node.exists('keys')) {
						var k = Std.parseInt(node.get('keys'));
						if (k != null && k >= MIN_KEYS) return clampKeyCount(k);
					}
				}
			} catch (_:Dynamic) {}
		}
		return clampKeyCount(maxK);
	}

	public static function syncTouchHitbox(keyCount:Int) {
		var hb = mobile.TouchHitbox.current;
		if (hb == null) return;
		var pat = getPatternForCount(keyCount);
		var order = CneControlsProxy.customLaneOrderByKeyCount.get(keyCount);
		var useOrder = (order != null && order.length == keyCount);
		var cols:Array<FlxColor> = [for (i in 0...pat.length) {
			var srcLane = useOrder ? order[i] : i;
			switch (pat[srcLane] % 4) {
				case 0: 0xFFC24B99;
				case 1: 0xFF00FFFF;
				case 2: 0xFF12FA05;
				default: 0xFFF9393F;
			}
		}];
		var labels:Array<String> = [for (i in 0...pat.length) {
			var srcLane = useOrder ? order[i] : i;
			switch (pat[srcLane] % 4) {
				case 0: 'L';
				case 1: 'D';
				case 2: 'U';
				default: 'R';
			}
		}];
		hb.setCodenameDynamicLayout(keyCount, cols, labels);
	}
}

class CneNote extends CneSprite {
	public static var swagWidth:Float = 112.0;

	public var strumTime:Float = 0.0;
	public var noteData:Int = 0;
	public var strumID(get, never):Int;
	@:keep function get_strumID():Int {
		if (strumLine != null && strumLine.members != null && strumLine.members.length > 0) {
			var m = noteData % strumLine.members.length;
			return m < 0 ? m + strumLine.members.length : m;
		}
		if (strumLine != null && strumLine.keyCount > 0) {
			var m = noteData % strumLine.keyCount;
			return m < 0 ? m + strumLine.keyCount : m;
		}
		return noteData;
	}
	public var mustPress:Bool = false;
	public var isSustainNote:Bool = false;
	public var isSustainEnd:Bool = false;
	public var sustainLength:Float = 0.0;
	public var noteType:String = "";
	public var noteTypeID:Int = 0;
	public var prevNote:CneNote = null;
	public var nextNote:CneNote = null;
	public var nextSustain:CneNote = null;
	public var sustainParent:CneNote = null;
	public var tail:Array<CneNote> = [];
	public var strumLine:CneStrumLine = null;
	private var _customStrum:CneStrum = null;
	@:keep public var __strum(get, set):CneStrum;
	@:keep function get___strum():CneStrum {
		if (_customStrum != null) return _customStrum;
		if (strumLine != null && strumLine.members != null && strumLine.members.length > 0) {
			var idx = noteData % strumLine.members.length;
			if (idx < 0) idx += strumLine.members.length;
			return strumLine.members[idx];
		}
		return null;
	}
	@:keep function set___strum(v:CneStrum):CneStrum return _customStrum = v;
	public var wasGoodHit:Bool = false;
	public var canBeHit:Bool = false;
	public var tooLate:Bool = false;
	public var hit:Bool = false;
	public var onlinePendingHit:Bool = false;
	public var avoid:Bool = false;
	public var noRating:Bool = false;
	public var earlyPressWindow:Float = 1.0;
	public var latePressWindow:Float = 1.0;
	public var stepLength:Float = 0.0;
	public var customSpritePath:String = null;
	public var noteAngle:Null<Float> = null;
	public var copyStrumAngle:Bool = true;
	public var strumRelativePos:Bool = true;
	public var updateNotesPosX:Bool = true;
	public var updateNotesPosY:Bool = true;
	public var updateFlipY:Bool = true;
	public var flipSustain:Bool = true;
	public var totalSustainLength:Float = 0.0;
	public var vsliceTrail:Dynamic = null;
	public var splash:String = "default";
	public var scrollSpeed:Null<Float> = null;
	public var lastScrollSpeed:Null<Float> = null;
	public var __lastClipPx:Int = -1;
	public var gapFix:Float = 0.0;
	public var useAntialiasingFix:Bool = false;
	public var isPixel:Bool = false;
	public var noteScale:Float = 0.7;
	public var _cneCanonicalScaleX:Float = 0.0;
	public var _cneCanonicalScaleY:Float = 0.0;
	public var _cneFullyClipped:Bool = false;
	public var droppedMidHold:Bool = false;
	public var _savedHoldColor:Int = -1;

	public function new(strumLine:CneStrumLine, noteData:Int, strumTime:Float, ?sustainLength:Float = 0.0, ?isSustain:Bool = false, ?prevNote:CneNote = null, ?noteTypeID:Int = 0, ?noteType:String = "", ?deferGraphic:Bool = false) {
		super();
		this.isCneNoteUi = true;
		this.strumLine = strumLine;
		this.noteData = noteData;
		this.ID = noteData;
		this.strumTime = strumTime;
		this.sustainLength = sustainLength;
		this.totalSustainLength = sustainLength;
		this.isSustainNote = isSustain;
		this.prevNote = prevNote;
		this.noteTypeID = noteTypeID;
		this.noteType = (noteType != null) ? noteType : "";
		if (prevNote != null) prevNote.nextNote = this;

		var kc = (strumLine != null) ? strumLine.keyCount : 4;
		var baseScale:Float = (kc <= 4) ? CneFlags.DEFAULT_NOTE_SCALE : CneMultiKey.getScale(kc);
		var mult:Float = (strumLine != null && strumLine.strumScale > 0) ? strumLine.strumScale : 1.0;
		this.noteScale = baseScale * mult;
		// so unpositioned notes never flash at (0, 0) / bottom-left under downscroll cameras
		this.visible = false;
		if (!deferGraphic) loadDefaultGraphic();
	}

	public function loadDefaultGraphic(?spriteOverride:String) {
		var spritePath = (spriteOverride != null && spriteOverride.length > 0) ? spriteOverride : 'game/notes/default';
		if (!CneAssets.exists(CnePaths.image(spritePath))) {
			if (spritePath != 'game/notes/default' && CneAssets.exists(CnePaths.image('game/notes/default')))
				spritePath = 'game/notes/default';
			else if (CneAssets.exists('images/NOTE_assets.png'))
				spritePath = 'NOTE_assets';
			else
				spritePath = 'NOTE_assets';
		}
		var framesCol = CnePaths.getFrames(spritePath);
		var usedPsychRgb = false;
		if (framesCol == null) {
			var g = Paths.image('noteSkins/NOTE_assets');
			if (g != null) {
				framesCol = FlxAtlasFrames.fromSparrow(g, Paths.getTextFromFile('images/noteSkins/NOTE_assets.xml'));
				usedPsychRgb = true;
			}
		} else {
			var resolvedPath:String = CneAssets.getPath(CnePaths.image(spritePath));
			if (resolvedPath != null && resolvedPath.indexOf('noteSkins/NOTE_assets') >= 0) usedPsychRgb = true;
		}
		if (framesCol != null) {
			this.frames = framesCol;
			var pat = (strumLine != null) ? CneMultiKey.getPatternForCount(strumLine.keyCount) : [0, 1, 2, 3];
			var dir = pat[noteData % pat.length] % 4;
			if (usedPsychRgb && this.shader == null) {
				this.shader = CneMultiKey.getPsychNoteRGBPalette(dir).shader;
			}
			var colName = CneMultiKey.COLOR_NAMES[dir];
			var dirName = CneMultiKey.ANIM_NAMES[dir];
			animation.addByPrefix('scroll', colName + '0');
			if (animation.getByName('scroll') == null) animation.addByPrefix('scroll', dirName + '0');
			if (animation.getByName('scroll') == null) animation.addByPrefix('scroll', colName);
			if (animation.getByName('scroll') == null) animation.addByPrefix('scroll', dirName);
			animation.addByPrefix('hold', colName + ' hold piece');
			if (animation.getByName('hold') == null) animation.addByPrefix('hold', dirName + ' hold piece');
			if (animation.getByName('hold') == null) animation.addByPrefix('hold', 'purple hold piece');
			animation.addByPrefix('holdend', colName + ' hold end');
			if (animation.getByName('holdend') == null) animation.addByPrefix('holdend', dirName + ' hold end');
			if (animation.getByName('holdend') == null) animation.addByPrefix('holdend', 'pruple end hold');
			if (animation.getByName('holdend') == null) animation.addByPrefix('holdend', 'purple hold end');

			scale.set(noteScale, noteScale);
			updateHitbox();
			animation.play(isSustainNote ? ((nextSustain == null && !hasChild()) ? 'holdend' : 'hold') : 'scroll');
			if (isSustainNote) {
				alpha = 0.6;
			}
		} else {
			makeGraphic(48, 48, 0xFFFFFFFF);
		}
	}

	inline function hasChild():Bool return nextSustain != null;

	override public function draw() {
		var negativeScroll:Bool = isSustainNote && strumRelativePos && lastScrollSpeed != null && lastScrollSpeed < 0;
		if (negativeScroll) y -= height;
		var st:CneStrum = strumRelativePos ? __strum : null;
		if (st != null) {
			x += st.x;
			y += st.y;
			super.draw();
			x -= st.x;
			y -= st.y;
		} else {
			super.draw();
		}
		if (negativeScroll) y += height;
	}

	public function updateSustainClip(strum:CneStrum) {
		if (!isSustainNote || strum == null || graphic == null) return;
		centerOffsets();
		updateHitbox();
	}
}

class CneNoteGroup extends FlxTypedGroup<CneNote> {
	public var limit:Float = 2000.0;
	public var __forcedSongPos:Null<Float> = null;

	public function new() { super(); }

	override function set_cameras(Value:Array<FlxCamera>):Array<FlxCamera> {
		var res = super.set_cameras(Value);
		if (members != null) {
			for (n in members) {
				if (n != null) n.cameras = (Value != null) ? Value.copy() : null;
			}
		}
		return res;
	}

	inline function activeSongPos():Float {
		return (__forcedSongPos != null) ? __forcedSongPos : CneConductor.songPosition;
	}

	inline function activeMaxTime():Float {
		return activeSongPos() + (limit > 0.0 ? limit : 2000.0);
	}

	public function resetWindowCursor() {}

	public inline function get(id:Int):CneNote {
		return members[members.length - 1 - id];
	}

	public function addNotes(list:Array<CneNote>) {
		if (list == null) return;
		for (n in list) if (n != null) add(n);
		sortNotes();
	}

	public inline function sortNotes() {
		// match v5.1.11 NoteGroup.hx / Codename engine: DESCENDING by strumTime
		// (highest strumTime at index 0, earliest/active notes at length - 1)
		sort(function(ord:Int, a:CneNote, b:CneNote):Int {
			if (a == null || b == null) return 0;
			if (a.strumTime == b.strumTime) return a.isSustainNote ? 1 : -1;
			return FlxSort.byValues(FlxSort.DESCENDING, a.strumTime, b.strumTime);
		});
	}

	override public function remove(Object:CneNote, Splice:Bool = false):CneNote {
		if (members == null || Object == null) return null;
		// active notes are at the END of members (descending strumTime sort) -> O(1) reverse lookup
		var idx:Int = members.lastIndexOf(Object);
		if (idx < 0) return null;
		if (Splice) {
			members.splice(idx, 1);
			length--;
		} else {
			members[idx] = null;
		}
		if (_memberRemoved != null) _memberRemoved.dispatch(Object);
		return Object;
	}

	override public function update(elapsed:Float) {
		var maxT:Float = activeMaxTime();
		var i:Int = members.length - 1;
		while (i >= 0) {
			var n = members[i--];
			if (n == null || !n.exists) continue;
			if (n.strumTime > maxT) break;
			if (n.active) n.update(elapsed);
		}
	}

	override public function draw() {
		var maxT:Float = activeMaxTime();
		var last:Int = members.length - 1;
		// sustain pieces behind heads
		var i:Int = last;
		while (i >= 0) {
			var n = members[i--];
			if (n == null || !n.exists) continue;
			if (n.strumTime > maxT) break;
			if (n.isSustainNote && n.visible) n.draw();
		}
		// note heads on top
		i = last;
		while (i >= 0) {
			var n = members[i--];
			if (n == null || !n.exists) continue;
			if (n.strumTime > maxT) break;
			if (!n.isSustainNote && n.visible) n.draw();
		}
	}

	override public function forEach(Function:CneNote->Void, Recurse:Bool = false) {
		var maxT:Float = activeMaxTime();
		var i:Int = members.length - 1;
		while (i >= 0) {
			var n = members[i--];
			if (n == null) continue;
			if (n.strumTime > maxT) break;
			Function(n);
		}
	}

	override public function forEachAlive(Function:CneNote->Void, Recurse:Bool = false) {
		var maxT:Float = activeMaxTime();
		var i:Int = members.length - 1;
		while (i >= 0) {
			var n = members[i--];
			if (n == null || !n.exists || !n.alive) continue;
			if (n.strumTime > maxT) break;
			Function(n);
		}
	}
}

class CneStrum extends CneSprite {
	public var playerID:Int = 0;
	public var noteData:Int = 0;
	public var strumLine:CneStrumLine = null;
	private var _customStrum:CneStrum = null;
	@:keep public var __strum(get, set):CneStrum;
	@:keep function get___strum():CneStrum {
		if (_customStrum != null) return _customStrum;
		if (strumLine != null && strumLine.members != null && strumLine.members.length > 0) {
			var idx = noteData % strumLine.members.length;
			if (idx < 0) idx += strumLine.members.length;
			return strumLine.members[idx];
		}
		return null;
	}
	@:keep function set___strum(v:CneStrum):CneStrum return _customStrum = v;
	public var scrollSpeed:Null<Float> = null;
	public var lastHit:FlxSound = null;
	public var cpuRemainingTime:Float = 0.0;
	public var animSuffix:String = "";
	public var noteAngle:Null<Float> = null;
	public var copyStrumAngle:Bool = true;
	public var getPressed:Dynamic = null;
	public var getJustPressed:Dynamic = null;
	public var getJustReleased:Dynamic = null;
	var _usesPsychRgb = false;
	var _psychRgbDir = 0;

	public function new(x:Float, y:Float, id:Int, ?strumLine:CneStrumLine, ?spritePath:String, ?deferGraphic:Bool = false) {
		super(x, y);
		this.isCneNoteUi = true;
		this.ID = id;
		this.noteData = id;
		this.strumLine = strumLine;
		if (!deferGraphic) loadStrumGraphic(spritePath);
	}

	@:keep public function getScrollSpeed(?note:CneNote):Float {
		var slSpd:Null<Float> = (strumLine != null) ? strumLine.getOwnScrollSpeed() : null;
		if (CneSession.instance != null && CneSession.instance.isOnlineModchartLocked()) {
			var sharedSpd:Float = (CneSession.instance.scrollSpeed > 0) ? CneSession.instance.scrollSpeed : 2.0;
			return Math.max(0.5, Math.abs(sharedSpd));
		}
		var spd:Float = (note != null && note.scrollSpeed != null) ? note.scrollSpeed
			: (this.scrollSpeed != null ? this.scrollSpeed
			: (slSpd != null && slSpd > 0 ? slSpd
			: (CneSession.instance != null ? CneSession.instance.scrollSpeed : 2.0)));
		return (Math.isNaN(spd) || spd <= 0) ? 2.0 : spd;
	}

	@:keep public function getNotesAngle(?note:CneNote):Float {
		if (CneSession.instance != null && CneSession.instance.isOnlineModchartLocked()) return 0.0;
		if (note != null && note.noteAngle != null) return note.noteAngle;
		if (this.noteAngle != null) return this.noteAngle;
		return this.angle;
	}

	public function loadStrumGraphic(?spriteOverride:String, ?animPrefixOverride:String) {
		var sp = (spriteOverride != null && spriteOverride.length > 0) ? spriteOverride : 'game/notes/default';
		if (!CneAssets.exists(CnePaths.image(sp))) sp = 'NOTE_assets';
		var framesCol = CnePaths.getFrames(sp);
		var usedPsychRgb = false;
		if (framesCol == null) {
			var g = Paths.image('noteSkins/NOTE_assets');
			if (g != null) {
				framesCol = FlxAtlasFrames.fromSparrow(g, Paths.getTextFromFile('images/noteSkins/NOTE_assets.xml'));
				usedPsychRgb = true;
			}
		} else {
			var resolvedPath:String = CneAssets.getPath(CnePaths.image(sp));
			if (resolvedPath != null && resolvedPath.indexOf('noteSkins/NOTE_assets') >= 0) usedPsychRgb = true;
		}
		var kc = (strumLine != null) ? strumLine.keyCount : 4;
		var baseScale:Float = (kc <= 4) ? CneFlags.DEFAULT_NOTE_SCALE : CneMultiKey.getScale(kc);
		var mult:Float = (strumLine != null && strumLine.strumScale > 0) ? strumLine.strumScale : 1.0;
		var sc:Float = baseScale * mult;
		var pat = CneMultiKey.getPatternForCount(kc);
		var dir = pat[ID % pat.length] % 4;
		var animName = (animPrefixOverride != null && animPrefixOverride.trim().length > 0)
			? animPrefixOverride.trim()
			: CneMultiKey.ANIM_NAMES[dir];
		var arrowName = 'arrow' + animName.toUpperCase();
		_usesPsychRgb = usedPsychRgb;
		_psychRgbDir = dir;

		if (framesCol != null) {
			this.frames = framesCol;
			animation.addByPrefix('static', arrowName, 24, false);
			animation.addByPrefix('pressed', animName + ' press', 24, false);
			animation.addByPrefix('confirm', animName + ' confirm', 24, false);
			scale.set(sc, sc);
			updateHitbox();
			playAnim('static');
		} else {
			makeGraphic(48, 48, 0xFFAAAAAA);
		}
	}

	public function getAnim():String {
		return getAnimName();
	}

	override public function playAnim(anim:Dynamic, ?force:Bool = false, ?context:Dynamic, ?reverse:Bool = false, ?frame:Int = 0) {
		if (anim == null) return;
		var animStr = Std.string(anim);
		super.playAnim(animStr, force, context, reverse, frame);
		if (_usesPsychRgb) {
			this.shader = (animStr == 'static') ? null : CneMultiKey.getPsychNoteRGBPalette(_psychRgbDir).shader;
		}
		centerOffsets();
		centerOrigin();
	}

	public function press(time:Float) {
		lastHit = null;
		cpuRemainingTime = time;
		playAnim('confirm', true);
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (cpuRemainingTime > 0) {
			cpuRemainingTime -= elapsed;
			if (cpuRemainingTime <= 0) {
				cpuRemainingTime = 0;
				playAnim('static');
			}
		}
	}
}

class CneStrumLine extends FlxTypedGroup<CneStrum> {
	public var startingPos:FlxPoint = FlxPoint.get(0, 50);
	public var data:CneChartStrumLine;
	public var notes:CneNoteGroup = new CneNoteGroup();
	public var characters:Array<CneCharacter> = [];
	public var cpu:Bool = false;
	public var opponentSide:Bool = false;
	public var controls:CneControlsProxy = CnePlayerSettings.solo.controls;
	public var vocals:FlxSound = null;
	public var vocalsSuffix:String = "";
	public var keyCount:Int = 4;
	public var strumScale:Float = 1.0;
	public var strumSpacing:Float = 1.0;
	public var usesAutoX:Bool = false;
	public var autoXRatio:Float = 0.75;
	public var autoXScale:Float = 1.0;
	public var autoXSpacing:Float = 1.0;
	public var _wideCompensatedX:Float = 0.0;
	public var holdSubdivisions:Int = 1;
	private var _scrollSpeed:Null<Float> = null;
	public var scrollSpeed(get, set):Float;
	@:keep function get_scrollSpeed():Float {
		if (CneSession.instance != null && CneSession.instance.isOnlineModchartLocked()) {
			return (CneSession.instance.scrollSpeed > 0) ? CneSession.instance.scrollSpeed : 2.0;
		}
		if (_scrollSpeed != null && _scrollSpeed > 0) return _scrollSpeed;
		return (CneSession.instance != null && CneSession.instance.scrollSpeed > 0) ? CneSession.instance.scrollSpeed : 2.0;
	}
	@:keep function set_scrollSpeed(v:Float):Float {
		_scrollSpeed = (!Math.isNaN(v) && v > 0) ? v : null;
		return get_scrollSpeed();
	}
	public inline function getOwnScrollSpeed():Null<Float> return _scrollSpeed;
	public var altAnim:String = "";
	public var defaultAnimSuffix:String = "-alt";
	public var animSuffix(get, set):String;
	@:keep function get_animSuffix():String return (altAnim != null) ? altAnim : "";
	@:keep function set_animSuffix(v:String):String {
		altAnim = (v != null) ? v : "";
		if (members != null) {
			for (s in members) {
				if (s != null) s.animSuffix = altAnim;
			}
		}
		return altAnim;
	}
	public var extra:Map<String, Dynamic> = new Map();
	public var onHit:CneDynamicSignal1<CneNoteHitEvent> = new CneDynamicSignal1();
	public var onMiss:CneDynamicSignal1<CneNoteMissEvent> = new CneDynamicSignal1();
	public var onNoteUpdate:CneDynamicSignal1<CneNoteUpdateEvent> = new CneDynamicSignal1();
	public var onNoteDelete:CneDynamicSignal1<CneSimpleNoteEvent> = new CneDynamicSignal1();

	public function new(characters:Array<CneCharacter>, startingPos:FlxPoint, strumScale:Float = 1.0, cpu:Bool = false, opponentSide:Bool = false, ?data:CneChartStrumLine, ?keyCount:Int = 4) {
		super();
		this.characters = (characters != null) ? characters : [];
		if (startingPos != null) this.startingPos.set(startingPos.x, startingPos.y);
		this.strumScale = (strumScale > 0) ? strumScale : 1.0;
		this.cpu = cpu;
		this.opponentSide = opponentSide;
		this.data = data;
		this.keyCount = CneMultiKey.clampKeyCount(keyCount);
		this.strumSpacing = 1.0;
		this.holdSubdivisions = 1;
	}

	override function set_cameras(Value:Array<FlxCamera>):Array<FlxCamera> {
		var res = super.set_cameras(Value);
		var targetOrigin:Float = 0.0;
		if (Value != null && Value.length > 0 && Std.isOfType(Value[0], CneHudCamera)) {
			var hc:CneHudCamera = cast Value[0];
			if (hc._scriptWideOriginX != 0.0 && (hc.bgColor & 0xFF000000) == 0)
				targetOrigin = hc._scriptWideOriginX;
		}
		var wantComp:Float = 0.0;
		if (usesAutoX && targetOrigin != 0.0) {
			var sess = CneSession.instance;
			var autoHudW:Float = (sess != null && sess.camHUD != null) ? sess.camHUD.width : FlxG.width;
			if (autoHudW > 1280.0) wantComp = (autoHudW - 1280.0) * autoXRatio;
		}
		var deltaComp:Float = wantComp - _wideCompensatedX;
		if (Math.abs(deltaComp) > 0.01 && members != null) {
			for (s in members) {
				if (s != null) s.x -= deltaComp;
			}
			_wideCompensatedX = wantComp;
		}
		if (members != null) {
			for (s in members) {
				if (s != null) s.cameras = (Value != null) ? Value.copy() : null;
			}
		}
		if (notes != null) notes.cameras = (Value != null) ? Value.copy() : null;
		return res;
	}

	override public function add(Object:CneStrum):CneStrum {
		if (Object != null && this.cameras != null && this.cameras.length > 0) {
			Object.cameras = this.cameras.copy();
		}
		return super.add(Object);
	}

	public inline function addNotes(note:CneNote, ?addToGroup:Bool = true) {
		if (note == null) return;
		var targetCams = (notes != null && notes.cameras != null && notes.cameras.length > 0) ? notes.cameras : this.cameras;
		if (targetCams != null && targetCams.length > 0) note.cameras = targetCams.copy();
		if (addToGroup) notes.add(note);
	}

	@:keep public function generateStrums(?amount:Int) {
		var sessPort = CneSession.instance;
		if (sessPort != null && sessPort.portedKeyCount > 0) {
			amount = sessPort.portedKeyCount;
			keyCount = sessPort.portedKeyCount;
		} else if (amount != null && amount > 0) {
			keyCount = CneMultiKey.clampKeyCount(amount);
		}
		var kc = this.keyCount;
		var mkRatio:Float = (kc <= 4) ? 1.0 : (CneMultiKey.getScale(kc) / 0.7);
		var effScaleMult:Float = strumScale * mkRatio;
		var spcMult:Float = (strumSpacing > 10.0) ? (strumSpacing / CneNote.swagWidth) : (strumSpacing > 0 ? strumSpacing : 1.0);
		var stepX:Float = CneNote.swagWidth * effScaleMult * spcMult;
		var sess = CneSession.instance;
		var baseX:Float = startingPos.x;
		if (usesAutoX && kc != 4) {
			var autoHudW:Float = (sess != null && sess.camHUD != null) ? sess.camHUD.width : FlxG.width;
			var effHudW:Float = (_wideCompensatedX > 0.0 && autoHudW > 1280.0) ? 1280.0 : autoHudW;
			baseX = (effHudW * autoXRatio) - ((CneNote.swagWidth * effScaleMult * ((kc / 2.0) - 0.5) * spcMult) + CneNote.swagWidth * 0.5 * effScaleMult);
		} else if (_wideCompensatedX > 0.0) {
			baseX -= _wideCompensatedX;
		}
		var baseY:Float = startingPos.y + (CneNote.swagWidth * 0.5) - (CneNote.swagWidth * effScaleMult * 0.5);
		if (sess != null) {
			sess.clearHoldCoversForStrumLine(this);
			if (kc > 0 && !cpu) sess.syncKeyCount(kc);
		}
		var slIdx = ID;
		for (i in 0...kc) {
			var s = new CneStrum(baseX + stepX * i, baseY, i, this, null, true);
			s.playerID = slIdx;
			if (this.cameras != null && this.cameras.length > 0) s.cameras = this.cameras.copy();
			var spritePath = 'game/notes/default';
			if (sess != null && sess.scripts != null) {
				var ev = sess.scripts.event('onStrumCreation', new CneStrumCreationEvent(s, slIdx, i, spritePath));
				CneGlobalScript.event('onStrumCreation', ev);
				if (ev.sprite != null && ev.sprite.length > 0) spritePath = ev.sprite;
				if (sess.portedKeyCount > 0) {
					s.getPressed = null;
					s.getJustPressed = null;
					s.getJustReleased = null;
					s.setPosition(baseX + stepX * i, baseY);
					s.loadStrumGraphic(spritePath, ev.animPrefix);
				} else if (!ev.cancelled) {
					s.loadStrumGraphic(spritePath, ev.animPrefix);
				} else if (s.animation != null && s.animation.curAnim == null && s.animation.getByName('static') != null) {
					s.playAnim('static');
				}
				if (this.cameras != null && this.cameras.length > 0 && (s.cameras == null || s.cameras.length == 0)) s.cameras = this.cameras.copy();
				add(s);
				sess.scripts.event('onPostStrumCreation', ev);
				CneGlobalScript.event('onPostStrumCreation', ev);
			} else {
				s.loadStrumGraphic(spritePath);
				add(s);
			}
		}
		if (sess != null && sess.generatedMusic && CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch() && visible) {
			var isRemMidGen:Bool = online.OnlineManager.isInMatch()
				? (cpu && data != null && (data.type != ADDITIONAL || (data.notes != null && data.notes.length > 0)))
				: (cpu && data != null && (data.type == OPPONENT || (data.notes != null && data.notes.length > 0)));
			if (isRemMidGen) {
				var midHudW:Float = (sess.camHUD != null) ? sess.camHUD.width : FlxG.width;
				CneSession.applyMiddleScrollOpponentLayout(this, midHudW);
			}
		}
	}

	@:keep public function setKeyCount(newKeyCount:Int, ?reposition:Bool = true, ?playIntro:Bool = false) {
		var sessRef = CneSession.instance;
		var clamped:Int = CneMultiKey.clampKeyCount((sessRef != null && sessRef.portedKeyCount > 0) ? sessRef.portedKeyCount : newKeyCount);
		if (clamped == keyCount && members.length == clamped) return;

		if (sessRef != null) sessRef.clearHoldCoversForStrumLine(this);

		// preserve visual center & alpha/visibility before rebuilding strums
		var oldCenterX:Float = startingPos.x;
		if (members.length > 0 && members[0] != null && members[members.length - 1] != null) {
			var first = members[0];
			var last = members[members.length - 1];
			oldCenterX = (first.x + last.x + last.width) * 0.5;
		}
		var prevAlpha:Float = (members.length > 0 && members[0] != null) ? members[0].alpha : 1.0;

		for (m in members.copy()) {
			if (m != null) {
				remove(m, true);
				m.destroy();
			}
		}
		keyCount = clamped;
		if (reposition) {
			usesAutoX = false;
			var mkRatio:Float = (clamped <= 4) ? 1.0 : (CneMultiKey.getScale(clamped) / 0.7);
			var effScaleMult:Float = strumScale * mkRatio;
			var spcMult:Float = (strumSpacing > 10.0) ? (strumSpacing / CneNote.swagWidth) : (strumSpacing > 0 ? strumSpacing : 1.0);
			var totalSpan:Float = CneNote.swagWidth * effScaleMult * ((clamped - 1) * spcMult + 1.0);
			startingPos.x = oldCenterX - totalSpan * 0.5;
		}
		generateStrums(clamped);
		var sess = CneSession.instance;
		var modLocked = (sess != null && sess.isOnlineModchartLocked());
		var useMidScrollHere:Bool = CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch();
		var isRemoteMidHere:Bool = (sess != null && online.OnlineManager.isInMatch())
			? (cpu && data != null && (data.type != ADDITIONAL || (data.notes != null && data.notes.length > 0)))
			: (cpu && data != null && (data.type == OPPONENT || (data.notes != null && data.notes.length > 0)));
		for (i => s in members) {
			if (s == null) continue;
			s.alpha = prevAlpha;
		}
		if (sess != null && useMidScrollHere && isRemoteMidHere) {
			var midHudW:Float = (sess.camHUD != null) ? sess.camHUD.width : FlxG.width;
			CneSession.applyMiddleScrollOpponentLayout(this, midHudW);
		}
		if (sess != null) sess.captureOnlineCanonicalStrums(this);
		if (playIntro && !modLocked) {
			for (i => s in members) {
				if (s == null) continue;
				s.y -= 10;
				s.alpha = 0;
				FlxTween.tween(s, {y: s.y + 10, alpha: prevAlpha}, 0.4, {ease: FlxEase.circOut, startDelay: 0.05 * i});
			}
		}
		if (sess != null && !cpu) sess.syncKeyCount(clamped);
	}

	public function generateNotes(strumData:CneChartStrumLine, ?startTime:Float = -10.0) {
		var sess = CneSession.instance;
		var noteTypesArr:Array<String> = (sess != null && sess.SONG != null && sess.SONG.noteTypes != null) ? sess.SONG.noteTypes : [];
		if (strumData != null && strumData.notes != null) {
			// Mirror Codename multikey.hx: wrap out-of-range raw lane IDs using this strumline's
			// active Set/Change Key Count timeline (skipped when user explicitly ported keys).
			var keyChanges:Array<{time:Float, kc:Int}> = (sess != null && sess.portedKeyCount <= 0 && sess.SONG != null)
				? CneMultiKey.buildKeyCountTimeline(sess.SONG, this.ID)
				: [];
			var filteredNotes:Array<CneChartNote> = [];
			var lastByLane:Map<Int, CneChartNote> = new Map();
			for (rawN in strumData.notes) {
				if (rawN == null || rawN.time < startTime || rawN.id < 0) continue;
				var laneId:Int = rawN.id;
				if (sess == null || sess.portedKeyCount <= 0) {
					var activeKc:Int = CneMultiKey.getKeyCountAtTime(keyChanges, rawN.time, this.keyCount);
					if (activeKc > 0 && laneId >= activeKc)
						laneId = laneId % activeKc;
				}
				var prevLane = lastByLane.get(laneId);
				if (prevLane != null && Math.abs(rawN.time - prevLane.time) <= 8.0 && rawN.type == prevLane.type) {
					if (rawN.sLen > prevLane.sLen) prevLane.sLen = rawN.sLen;
					continue;
				}
				var copyN:CneChartNote = {time: rawN.time, id: laneId, type: rawN.type, sLen: rawN.sLen};
				lastByLane.set(laneId, copyN);
				filteredNotes.push(copyN);
			}

			var subdiv:Int = (holdSubdivisions > 1) ? (holdSubdivisions > 8 ? 8 : holdSubdivisions) : 1;
			var slScroll:Float = this.scrollSpeed;
			var isVSliceSus:Bool = (ClientPrefs.data != null && ClientPrefs.data.vsliceSustains);
			var isDown:Bool = (sess != null && sess.downscroll);
			for (nData in filteredNotes) {
				var nid:Int = nData.id;
				var ntName:String = (nData.type > 0 && nData.type - 1 < noteTypesArr.length) ? noteTypesArr[nData.type - 1] : "";
				var defaultSpritePath = 'game/notes/default';
				if (ntName != null && ntName.length > 0 && CneAssets.exists(CnePaths.image('game/notes/' + ntName))) {
					defaultSpritePath = 'game/notes/' + ntName;
				}
				var postEvents:Array<CneNoteCreationEvent> = null;
				inline function spawnSingle(timeMs:Float, susLen:Float, isSus:Bool, prevN:CneNote, isEnd:Bool, parentHead:CneNote):CneNote {
					var nObj = new CneNote(this, nid, timeMs, susLen, isSus, prevN, nData.type, ntName, true);
					nObj.mustPress = !cpu && !opponentSide;
					nObj.totalSustainLength = nData.sLen;
					nObj.isSustainEnd = isEnd;
					nObj.stepLength = susLen;
					if (parentHead != null) nObj.sustainParent = parentHead;
					if (prevN != null && isSus) prevN.nextSustain = nObj;
					var targetCams = (notes != null && notes.cameras != null && notes.cameras.length > 0) ? notes.cameras : this.cameras;
					if (targetCams != null && targetCams.length > 0) nObj.cameras = targetCams.copy();
					if (sess != null && sess.scripts != null && sess.portedKeyCount <= 0) {
						var ev = new CneNoteCreationEvent(nObj, nid, ntName, nData.type, defaultSpritePath, nObj.noteScale, nObj.mustPress);
						sess.scripts.event('onNoteCreation', ev);
						CneGlobalScript.event('onNoteCreation', ev);
						nObj.noteScale = ev.noteScale;
						nObj.noteType = (ev.noteType != null) ? ev.noteType : ntName;
						nObj.noteTypeID = ev.noteTypeID;
						if (!ev.cancelled && !ev.cancelSpriteLoading) {
							nObj.loadDefaultGraphic(ev.noteSprite);
						} else if (nObj.animation != null) {
							var aName = isSus ? (isEnd ? 'holdend' : 'hold') : 'scroll';
							if (nObj.animation.getByName(aName) != null) nObj.animation.play(aName, true);
							else if (isSus && nObj.animation.getByName('holdend') != null) nObj.animation.play('holdend', true);
						}
						if (isSus) {
							if (nObj.animation != null) {
								var aKey = isEnd ? 'holdend' : 'hold';
								if (nObj.animation.getByName(aKey) != null) nObj.animation.play(aKey, true);
							}
							nObj.flipY = isDown;
							nObj.alpha = isVSliceSus ? 1.0 : 0.6;
							nObj.lastScrollSpeed = slScroll;
							if (!isEnd) {
								var fh:Float = (nObj.frameHeight > 0) ? nObj.frameHeight : 44.0;
								nObj.scale.y = (susLen * 0.45 * Math.abs(slScroll)) / fh + (Math.max(nObj.gapFix, 1.5) / fh);
							} else {
								nObj.scale.y = nObj.scale.x;
							}
							nObj.updateHitbox();
						}
						if (targetCams != null && targetCams.length > 0 && (nObj.cameras == null || nObj.cameras.length == 0)) nObj.cameras = targetCams.copy();
						notes.add(nObj);
						if (postEvents == null) postEvents = [];
						postEvents.push(ev);
					} else {
						nObj.loadDefaultGraphic(defaultSpritePath);
						if (isSus) {
							if (nObj.animation != null) {
								var aKey = isEnd ? 'holdend' : 'hold';
								if (nObj.animation.getByName(aKey) != null) nObj.animation.play(aKey, true);
							}
							nObj.flipY = isDown;
							nObj.alpha = isVSliceSus ? 1.0 : 0.6;
							nObj.lastScrollSpeed = slScroll;
							if (!isEnd) {
								var fh:Float = (nObj.frameHeight > 0) ? nObj.frameHeight : 44.0;
								nObj.scale.y = (susLen * 0.45 * Math.abs(slScroll)) / fh + (Math.max(nObj.gapFix, 1.5) / fh);
							} else {
								nObj.scale.y = nObj.scale.x;
							}
							nObj.updateHitbox();
						}
						notes.add(nObj);
					}
					if (!isSus) {
						nObj._cneCanonicalScaleX = Math.max(0.2, Math.abs(nObj.scale.x));
						nObj._cneCanonicalScaleY = Math.max(0.2, Math.abs(nObj.scale.y));
					}
					return nObj;
				}
				var head = spawnSingle(nData.time, nData.sLen, false, null, false, null);
				if (nData.sLen > 0) {
					var baseStepLen = CneConductor.stepCrochet > 0 ? CneConductor.stepCrochet : 150.0;
					var stepLen = baseStepLen / subdiv;
					if (nData.sLen > baseStepLen * 0.25) {
						var prev:CneNote = head;
						var rem:Float = nData.sLen;
						while (rem > 10.0) {
							var curLen = Math.min(rem, stepLen);
							var isEnd = (rem - curLen <= 10.0);
							var sus = spawnSingle(nData.time + (nData.sLen - rem), curLen, true, prev, isEnd, head);
							head.tail.push(sus);
							prev = sus;
							rem -= curLen;
						}
					}
				}
				if (postEvents != null) {
					for (pe in postEvents) {
						sess.scripts.event('onPostNoteCreation', pe);
						CneGlobalScript.event('onPostNoteCreation', pe);
						if (!pe.note.isSustainNote) {
							pe.note._cneCanonicalScaleX = Math.max(0.2, Math.abs(pe.note.scale.x));
							pe.note._cneCanonicalScaleY = Math.max(0.2, Math.abs(pe.note.scale.y));
						} else if (!pe.note.isSustainEnd && pe.note.frameHeight > 0) {
							pe.note.lastScrollSpeed = slScroll;
							pe.note.scale.y = (pe.note.sustainLength * 0.45 * Math.abs(slScroll)) / pe.note.frameHeight + (Math.max(pe.note.gapFix, 1.5) / pe.note.frameHeight);
							pe.note.updateHitbox();
						}
						if (isVSliceSus && pe.note.isSustainNote) {
							pe.note.alpha = 1.0;
						}
					}
				}
			}
			notes.sortNotes();
		}
	}

	public function generate(strumData:CneChartStrumLine, ?startTime:Float = -10.0) {
		generateStrums(null);
		generateNotes(strumData, startTime);
	}

	public function deleteNote(note:CneNote) {
		if (note == null || !note.exists) return;
		var ev = new CneSimpleNoteEvent(note);
		// Upstream Codename Engine & v5.1.11 only dispatch `onNoteDelete` here; calling
		// `scripts.event('onDeleteNote', ev)` as well ran scripts that do both twice (e.g. double-pushing shaderPool).
		onNoteDelete.dispatch(ev);
		if (!ev.cancelled) {
			if (note.isSustainNote && note.sustainParent != null)
				note.sustainParent.tail.remove(note);
			// detach shader before destroy so scripts pooling shaders in onDeleteNote keep it intact
			note.shader = null;
			note.kill();
			notes.remove(note, true);
			note.destroy();
		}
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (notes != null && notes.exists && notes.active) notes.update(elapsed);
	}

	override public function draw() {
		super.draw();
		if (notes != null && notes.exists && notes.visible) notes.draw();
	}

	override public function destroy() {
		if (startingPos != null) { startingPos.put(); startingPos = null; }
		if (notes != null) { notes.destroy(); notes = null; }
		extra.clear();
		super.destroy();
	}
}

typedef CneSplashAnimDef = {
	var name:String;
	var anim:String;
	var fps:Float;
	var x:Float;
	var y:Float;
	var loop:Bool;
}

class CneSplashGroup extends FlxTypedGroup<CneSprite> {
	public var splashName:String = 'default';
	var _xmlLoaded:Bool = false;
	var _spritePath:String = 'game/splashes/default';
	var _xmlAlpha:Float = 0.6;
	var _xmlScale:Float = 1.0;
	var _strumAnims:Map<Int, Array<CneSplashAnimDef>> = new Map();
	var _hasXmlDefs:Bool = false;
	var _cachedFrames:FlxFramesCollection = null;
	var _cachedFramesTried:Bool = false;
	var _cachedUsesPsychRgb:Bool = false;

	public function new(?splashName:String) {
		super();
		if (splashName != null && splashName.length > 0) this.splashName = splashName;
	}

	function ensureXmlLoaded() {
		if (_xmlLoaded) return;
		_xmlLoaded = true;
		var xmlPath = CnePaths.xml('splashes/' + splashName);
		if (!CneAssets.exists(xmlPath)) xmlPath = CnePaths.xml('splashes/default');
		if (!CneAssets.exists(xmlPath)) return;
		try {
			var root = Xml.parse(CneAssets.getText(xmlPath)).firstElement();
			if (root == null) return;
			if (root.exists('sprite') && root.get('sprite').trim().length > 0) _spritePath = root.get('sprite').trim();
			if (root.exists('alpha')) {
				var a = Std.parseFloat(root.get('alpha'));
				if (!Math.isNaN(a)) _xmlAlpha = a;
			}
			if (root.exists('scale')) {
				var sc = Std.parseFloat(root.get('scale'));
				if (!Math.isNaN(sc) && sc > 0) _xmlScale = sc;
			}
			for (stEl in root.elementsNamed('strum')) {
				var idStr = stEl.get('id');
				var stId:Null<Int> = (idStr != null) ? Std.parseInt(idStr) : null;
				if (stId == null) continue;
				var list:Array<CneSplashAnimDef> = [];
				for (anEl in stEl.elementsNamed('anim')) {
					var aName = anEl.get('name');
					var aPrefix = anEl.get('anim');
					if (aPrefix == null || aPrefix.length == 0) continue;
					if (aName == null || aName.length == 0) aName = 'splash_' + stId + '_' + list.length;
					var fps = anEl.exists('fps') ? Std.parseFloat(anEl.get('fps')) : 24.0;
					var ox = anEl.exists('x') ? Std.parseFloat(anEl.get('x')) : 0.0;
					var oy = anEl.exists('y') ? Std.parseFloat(anEl.get('y')) : 0.0;
					var lp = anEl.exists('loop') ? (anEl.get('loop') == 'true') : false;
					list.push({
						name: aName,
						anim: aPrefix,
						fps: Math.isNaN(fps) || fps <= 0 ? 24.0 : fps,
						x: Math.isNaN(ox) ? 0.0 : ox,
						y: Math.isNaN(oy) ? 0.0 : oy,
						loop: lp
					});
				}
				if (list.length > 0) {
					_strumAnims.set(stId, list);
					_hasXmlDefs = true;
				}
			}
		} catch (_:Dynamic) {}
	}

	@:keep public function showOnStrum(strum:CneStrum):CneSprite {
		if (strum == null) return null;
		ensureXmlLoaded();
		var spr = recycle(CneSprite);
		spr.revive();
		spr.isCneNoteUi = true;
		var framesCol = _cachedFrames;
		if (framesCol == null || !Paths.isGraphicValid(framesCol.parent)) {
			if (!_cachedFramesTried || framesCol != null) {
				_cachedFramesTried = true;
				_cachedUsesPsychRgb = false;
				framesCol = CnePaths.getFrames(_spritePath);
				if (framesCol == null) framesCol = CnePaths.getFrames('game/splashes/default');
				if (framesCol == null) {
					framesCol = Paths.getSparrowAtlas('noteSplashes/noteSplashes');
					if (framesCol != null) _cachedUsesPsychRgb = true;
				} else {
					var resSpPath:String = CneAssets.getPath(CnePaths.image(_spritePath));
					var resDefPath:String = CneAssets.getPath(CnePaths.image('game/splashes/default'));
					var parentKey:String = (framesCol != null && framesCol.parent != null && framesCol.parent.key != null) ? framesCol.parent.key.toLowerCase() : '';
					if ((resSpPath != null && resSpPath.toLowerCase().indexOf('notesplashes/notesplashes') >= 0)
						|| (resDefPath != null && resDefPath.toLowerCase().indexOf('notesplashes/notesplashes') >= 0)
						|| parentKey.indexOf('notesplashes/notesplashes') >= 0
						|| parentKey.indexOf('notesplashes.png') >= 0)
						_cachedUsesPsychRgb = true;
				}
				_cachedFrames = framesCol;
			} else {
				framesCol = null;
			}
		}
		if (framesCol == null) {
			spr.kill();
			return null;
		}
		var pat = (strum.strumLine != null) ? CneMultiKey.getPatternForCount(strum.strumLine.keyCount) : [0, 1, 2, 3];
		var dir = pat[strum.ID % pat.length] % 4;
		// Always shade Psych RGB-mask noteSplashes sheets so raw green/red mask pixels never leak.
		if (_cachedUsesPsychRgb)
			spr.shader = CneMultiKey.getPsychNoteRGBPalette(dir).shader;
		else
			spr.shader = null;
		if (spr.frames != framesCol) spr.frames = framesCol;
		if (strum.cameras != null && strum.cameras.length > 0 && (spr.cameras == null || spr.cameras.length == 0 || spr.cameras[0] != strum.cameras[0]))
			spr.cameras = strum.cameras.copy();
		spr.scale.set(_xmlScale, _xmlScale);
		spr.alpha = _xmlAlpha;
		spr.visible = true;

		var played = false;
		var anchorW:Float = -1;
		var anchorH:Float = -1;
		if (_hasXmlDefs) {
			var defs = _strumAnims.get(strum.ID);
			if (defs == null || defs.length == 0) defs = _strumAnims.get(strum.ID % 4);
			if (defs != null && defs.length > 0) {
				// so switching anims later (e.g. hold -> end) applies each anim's own offset
				for (d in defs) {
					if (spr.animation.getByName(d.name) == null)
						spr.animation.addByPrefix(d.name, d.anim, d.fps, d.loop);
					spr.addOffset(d.name, d.x, d.y);
				}
				var anchorDef = defs[0];
				if (spr.animation.getByName(anchorDef.name) != null) {
					spr.playAnim(anchorDef.name, true);
					spr.updateHitbox();
					anchorW = spr.width;
					anchorH = spr.height;
				}
				var pick = defs[FlxG.random.int(0, defs.length - 1)];
				if (spr.animation.getByName(pick.name) != null) {
					if (pick.name != anchorDef.name) spr.playAnim(pick.name, true);
					played = (spr.animation.curAnim != null);
				}
			}
		}
		if (!played) {
			var col = CneMultiKey.COLOR_NAMES[dir];
			var dirNm = CneMultiKey.ANIM_NAMES[dir];
			var aKey1 = 'fb_' + dir + '_1';
			var aKey2 = 'fb_' + dir + '_2';
			if (spr.animation.getByName(aKey1) == null) {
				for (pfx in ['note splash ' + dirNm + '0', 'note splash ' + col + ' 1', 'note splash 1 ' + col, 'note impact 1 ' + col]) {
					spr.animation.addByPrefix(aKey1, pfx, 24, false);
					if (spr.animation.getByName(aKey1) != null) break;
				}
				if (spr.animation.getByName(aKey1) != null) spr.addOffset(aKey1, 0, 0);
			}
			if (spr.animation.getByName(aKey2) == null) {
				for (pfx in ['note splash ' + col + ' 2', 'note splash 2 ' + col, 'note impact 2 ' + col]) {
					spr.animation.addByPrefix(aKey2, pfx, 24, false);
					if (spr.animation.getByName(aKey2) != null) break;
				}
				if (spr.animation.getByName(aKey2) != null) spr.addOffset(aKey2, 0, 0);
			}
			var has1 = (spr.animation.getByName(aKey1) != null);
			var has2 = (spr.animation.getByName(aKey2) != null);
			if (has1 || has2) {
				var pickKey = (has1 && has2) ? (FlxG.random.bool(50) ? aKey1 : aKey2) : (has1 ? aKey1 : aKey2);
				spr.playAnim(pickKey, true);
				played = (spr.animation.curAnim != null);
			}
		}
		if (!played) {
			spr.kill();
			return null;
		}
		if (anchorW < 0) {
			spr.updateHitbox();
			anchorW = spr.width;
			anchorH = spr.height;
		}
		spr.setPosition(
			strum.x + (strum.width - anchorW) * 0.5,
			strum.y + (strum.height - anchorH) * 0.5
		);
		spr.animation.finishCallback = function(_) { spr.kill(); };
		return spr;
	}
}

class CneSplashHandler extends FlxTypedGroup<CneSprite> {
	public var grpMap:Map<String, CneSplashGroup> = new Map();
	@:keep public var __grp:CneSplashGroup;
	public function new() { super(); }

	override function set_cameras(Value:Array<FlxCamera>):Array<FlxCamera> {
		var res = super.set_cameras(Value);
		if (members != null) {
			for (n in members) {
				if (n != null) n.cameras = (Value != null) ? Value.copy() : null;
			}
		}
		return res;
	}
	@:keep public function getSplashGroup(name:String):CneSplashGroup {
		var key = (name == null || name.length == 0) ? 'default' : name;
		if (!grpMap.exists(key)) grpMap.set(key, new CneSplashGroup(key));
		return grpMap.get(key);
	}
	public function showSplash(name:String, strum:CneStrum) {
		if (strum == null) return;
		__grp = getSplashGroup(name);
		var s = __grp.showOnStrum(strum);
		if (s != null) {
			if (!members.contains(s)) add(s);
		}
		while (members.length > 16) remove(members[0], true);
	}
	override public function update(elapsed:Float) {
		super.update(elapsed);
		for (m in members) {
			if (m != null && m.alive && m.exists && m.animation != null && (m.animation.curAnim == null || m.animation.finished))
				m.kill();
		}
	}
}

class CneHoldCover extends FlxSprite {
	static final COLOR_NAMES:Array<String> = ['Purple', 'Blue', 'Green', 'Red'];
	static final DEFAULT_RGB:Array<Array<Int>> = [[194, 75, 153], [0, 255, 255], [18, 250, 5], [249, 57, 63]];
	static var _noteColorCache:Map<String, Int> = new Map();
	static var _neutralFrames:FlxFramesCollection = null;
	static var _neutralGraphic:FlxGraphic = null;

	public static function clearCaches() {
		_noteColorCache.clear();
		_neutralFrames = null;
		if (_neutralGraphic != null) {
			try {
				if (_neutralGraphic.useCount <= 0) {
					FlxG.bitmap.removeByKey(_neutralGraphic.key);
					Paths.destroyGraphic(_neutralGraphic);
				}
			} catch (_:Dynamic) {}
			_neutralGraphic = null;
		}
	}

	public static function getNeutralFrames():FlxFramesCollection {
		if (_neutralFrames != null && Paths.isGraphicValid(_neutralFrames.parent))
			return _neutralFrames;
		_neutralFrames = null;
		try {
			var srcG:FlxGraphic = Paths.image('vslice/holdCoverPurple');
			var xmlStr:String = Paths.getTextFromFile('images/vslice/holdCoverPurple.xml');
			if (srcG == null || xmlStr == null || xmlStr.length == 0)
				return null;
			var srcRes = objects.VSliceSustainTrail.resolveReadableBitmap(srcG);
			var srcBmp = srcRes.bmp;
			if (srcBmp == null || srcBmp.image == null || srcBmp.image.data == null) {
				if (srcRes.owned && srcBmp != null) try { srcBmp.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			var w = srcBmp.width;
			var h = srcBmp.height;
			if (w <= 0 || h <= 0) {
				if (srcRes.owned) try { srcBmp.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			// native C++ ColorMatrixFilter converts to bright neutral grayscale in ~1ms
			// (avoids stalling the main thread with a 350k-pixel Haxe getPixel32/setPixel32 loop)
			var neutralBmp = new BitmapData(w, h, true, 0);
			var mat:Array<Float> = [
				0.55, 0.55, 0.55, 0, 0,
				0.55, 0.55, 0.55, 0, 0,
				0.55, 0.55, 0.55, 0, 0,
				0,    0,    0,    1, 0
			];
			neutralBmp.applyFilter(srcBmp, new Rectangle(0, 0, w, h), new Point(0, 0), new openfl.filters.ColorMatrixFilter(mat));
			if (srcRes.owned) try { srcBmp.dispose(); } catch (_:Dynamic) {}
			var key = '__cne_holdCover_neutral__';
			var ng = FlxGraphic.fromBitmapData(neutralBmp, false, key, true);
			if (ng == null) { neutralBmp.dispose(); return null; }
			ng.persist = false;
			_neutralGraphic = ng;
			_neutralFrames = FlxAtlasFrames.fromSparrow(ng, xmlStr);
			return _neutralFrames;
		} catch (_:Dynamic) {
			return null;
		}
	}

	static function sampleNoteColor(note:CneNote):Null<Int> {
		if (note == null) return null;
		// honor Psych RGBPalette shaders directly when present on CNE notes
		if (note.shader != null && Std.isOfType(note.shader, shaders.RGBPalette.RGBShaderReference)) {
			var rgbRef:shaders.RGBPalette.RGBShaderReference = cast note.shader;
			if (rgbRef != null && rgbRef.enabled)
				return 0xFF000000 | (rgbRef.r & 0x00FFFFFF);
		}
		if (note.graphic == null || note.frame == null) {
			return (note.color != 0xFFFFFFFF && note.color != -1) ? (0xFF000000 | (note.color & 0x00FFFFFF)) : null;
		}
		var gKey:String = (note.graphic.key != null) ? note.graphic.key : '';
		var fName:String = (note.frame.name != null) ? note.frame.name : (note.frame.frame.x + ',' + note.frame.frame.y);
		var tintRgb:Int = note.color & 0x00FFFFFF;
		var cacheKey = gKey + '::' + fName + '::' + tintRgb;
		if (_noteColorCache.exists(cacheKey)) {
			var cached = _noteColorCache.get(cacheKey);
			return cached != 0 ? cached : null;
		}
		var bmpRes = objects.VSliceSustainTrail.resolveReadableBitmap(note.graphic);
		var bmp = bmpRes.bmp;
		if (bmp == null || bmp.image == null || bmp.image.data == null) return null;
		var fr = note.frame.frame;
		var rx = Std.int(Math.max(0, fr.x));
		var ry = Std.int(Math.max(0, fr.y));
		var rw = Std.int(Math.min(fr.width, bmp.width - rx));
		var rh = Std.int(Math.min(fr.height, bmp.height - ry));
		if (rw <= 2 || rh <= 2) {
			if (bmpRes.owned) try { bmp.dispose(); } catch (_:Dynamic) {}
			return null;
		}
		var sumR = 0.0;
		var sumG = 0.0;
		var sumB = 0.0;
		var sumW = 0.0;
		var fallbackR = 0.0;
		var fallbackG = 0.0;
		var fallbackB = 0.0;
		var fallbackW = 0.0;
		var steps = 7;
		for (iy in 1...steps) {
			var py:Int = ry + Std.int((rh * iy) / steps);
			for (ix in 1...steps) {
				var px:Int = rx + Std.int((rw * ix) / steps);
				var c:Int = bmp.getPixel32(px, py);
				var a:Int = (c >>> 24) & 0xFF;
				if (a < 140) continue;
				var r:Int = (c >>> 16) & 0xFF;
				var g:Int = (c >>> 8) & 0xFF;
				var b:Int = c & 0xFF;
				var maxC:Int = (r > g) ? ((r > b) ? r : b) : ((g > b) ? g : b);
				var minC:Int = (r < g) ? ((r < b) ? r : b) : ((g < b) ? g : b);
				if (maxC < 45) continue;
				var sat:Int = maxC - minC;
				if (sat >= 28) {
					var w:Float = sat * (maxC / 255.0);
					sumR += r * w;
					sumG += g * w;
					sumB += b * w;
					sumW += w;
				} else if (maxC >= 120) {
					fallbackR += r;
					fallbackG += g;
					fallbackB += b;
					fallbackW += 1.0;
				}
			}
		}
		if (bmpRes.owned) try { bmp.dispose(); } catch (_:Dynamic) {}
		var outR = 0;
		var outG = 0;
		var outB = 0;
		if (sumW > 0.0) {
			var ar = sumR / sumW;
			var ag = sumG / sumW;
			var ab = sumB / sumW;
			var peak = Math.max(ar, Math.max(ag, ab));
			var boost = (peak > 1.0) ? (255.0 / peak) : 1.0;
			outR = Std.int(Math.min(255, Math.round(ar * boost)));
			outG = Std.int(Math.min(255, Math.round(ag * boost)));
			outB = Std.int(Math.min(255, Math.round(ab * boost)));
		} else if (fallbackW > 0.0) {
			outR = Std.int(Math.min(255, Math.round(fallbackR / fallbackW)));
			outG = Std.int(Math.min(255, Math.round(fallbackG / fallbackW)));
			outB = Std.int(Math.min(255, Math.round(fallbackB / fallbackW)));
		} else {
			_noteColorCache.set(cacheKey, 0);
			return null;
		}
		var packed:Int = 0xFF000000 | (outR << 16) | (outG << 8) | outB;
		if (tintRgb != 0x00FFFFFF) {
			var tr = ((tintRgb >>> 16) & 0xFF) / 255.0;
			var tg = ((tintRgb >>> 8) & 0xFF) / 255.0;
			var tb = (tintRgb & 0xFF) / 255.0;
			packed = 0xFF000000
				| (Std.int(Math.min(255, Math.round(outR * tr))) << 16)
				| (Std.int(Math.min(255, Math.round(outG * tg))) << 8)
				| Std.int(Math.min(255, Math.round(outB * tb)));
		}
		_noteColorCache.set(cacheKey, packed);
		return packed;
	}

	static function isCloseToDefaultColor(packed:Int, dir:Int):Bool {
		var r:Int = (packed >>> 16) & 0xFF;
		var g:Int = (packed >>> 8) & 0xFF;
		var b:Int = packed & 0xFF;
		var ref = DEFAULT_RGB[dir % 4];
		var dr = r - ref[0];
		var dg = g - ref[1];
		var db = b - ref[2];
		return (dr * dr + dg * dg + db * db) <= (70 * 70);
	}

	public var targetStrum:CneStrum = null;
	public var ownerLine:CneStrumLine = null;
	public var endSongTime:Float = 0.0;
	public var colorDirection:Int = 0;
	public var isEnding:Bool = false;
	var _loadedDir:Int = -1;
	var _usingNeutral:Bool = false;
	var _coverScale:Float = 1.0;

	public function new() {
		super(0, 0);
		scrollFactor.set();
		animation.finishCallback = function(name:String) {
			if (name == 'start' && !isEnding) animation.play('hold', true);
			else if (name == 'end') kill();
		};
	}

	public function startFor(strum:CneStrum, colorDir:Int, ?sourceNote:CneNote, ?line:CneStrumLine, ?holdEndMs:Float = 0.0) {
		if (strum == null) return;
		revive();
		targetStrum = strum;
		ownerLine = line;
		endSongTime = holdEndMs;
		colorDirection = colorDir % 4;
		if (colorDirection < 0) colorDirection += 4;
		isEnding = false;
		var visNow:Bool = strum.exists && strum.visible && strum.alpha > 0.01 && (ownerLine == null || (ownerLine.exists && ownerLine.visible));
		visible = visNow;
		alpha = visNow ? strum.alpha : 0.0;
		if (strum.cameras != null && strum.cameras.length > 0 && (cameras == null || cameras.length == 0 || cameras[0] != strum.cameras[0]))
			cameras = strum.cameras.copy();

		var sampled:Null<Int> = sampleNoteColor(sourceNote);
		var wantNeutral:Bool = (sampled != null && !isCloseToDefaultColor(sampled, colorDirection));
		if (wantNeutral) {
			var nf = getNeutralFrames();
			if (nf != null) {
				if (!_usingNeutral || frames != nf) {
					_usingNeutral = true;
					_loadedDir = -1;
					frames = nf;
					animation.addByPrefix('start', 'holdCoverStartPurple', 24, false);
					animation.addByPrefix('hold', 'holdCoverPurple', 24, true);
					animation.addByPrefix('end', 'holdCoverEndPurple', 24, false);
					antialiasing = CneOptions.antialiasing;
				}
				this.color = sampled;
			} else {
				wantNeutral = false;
			}
		}
		if (!wantNeutral) {
			this.color = 0xFFFFFFFF;
			if (_usingNeutral || _loadedDir != colorDirection || frames == null) {
				_usingNeutral = false;
				_loadedDir = colorDirection;
				var col = COLOR_NAMES[colorDirection];
				var f = Paths.getSparrowAtlas('vslice/holdCover' + col);
				if (f == null) { kill(); return; }
				frames = f;
				animation.addByPrefix('start', 'holdCoverStart' + col, 24, false);
				animation.addByPrefix('hold', 'holdCover' + col, 24, true);
				animation.addByPrefix('end', 'holdCoverEnd' + col, 24, false);
				antialiasing = CneOptions.antialiasing;
			}
		}
		var baseScale:Float = (strum.scale != null && strum.scale.x > 0) ? (strum.scale.x / 0.7) : 1.0;
		_coverScale = Math.max(0.45, Math.min(1.5, baseScale));
		scale.set(_coverScale, _coverScale);
		updateHitbox();
		animation.play('start', true);
		syncPos();
	}

	public function syncPos() {
		if (targetStrum == null) return;
		var visNow:Bool = targetStrum.exists && targetStrum.visible && targetStrum.alpha > 0.01
			&& (ownerLine == null || (ownerLine.exists && ownerLine.visible));
		visible = visNow;
		if (!visNow) {
			alpha = 0.0;
			return;
		}
		var cx = targetStrum.x + targetStrum.width * 0.5;
		var cy = targetStrum.y + targetStrum.height * 0.5;
		x = cx - 157.5 * _coverScale;
		y = cy - 153.5 * _coverScale;
		alpha = targetStrum.alpha;
	}

	public function playEnd() {
		if (!alive || isEnding) return;
		isEnding = true;
		animation.play('end', true);
	}

	override public function draw() {
		if (targetStrum == null || !targetStrum.exists || !targetStrum.visible || targetStrum.alpha <= 0.01
			|| (ownerLine != null && (!ownerLine.exists || !ownerLine.visible))
			|| !visible || alpha <= 0) return;
		var camList = cameras;
		if (camList != null && camList.length > 0 && Std.isOfType(camList[0], CneHudCamera)) {
			var hc:CneHudCamera = cast camList[0];
			if (hc.downscroll) {
				var prevY = y;
				var prevFlip = hc._altFlipped;
				hc._altFlipped = true;
				var cy = targetStrum.y + targetStrum.height * 0.5;
				// CneStrum draws flipped via alterScreenPosition; keep holdCover centered on visual receptor without rotated-frame ty jump
				y = (hc.height - cy) - 153.5 * _coverScale;
				super.draw();
				y = prevY;
				hc._altFlipped = prevFlip;
				return;
			}
		}
		super.draw();
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);
		if (alive && targetStrum != null) syncPos();
	}

	override public function kill() {
		super.kill();
		visible = false;
		isEnding = false;
		endSongTime = 0.0;
		ownerLine = null;
		targetStrum = null;
	}
}

@:access(flixel.animation.FlxAnimationController)
class CneCharacter extends CneSprite {
	public static var cachedFrames:Map<String, FlxFramesCollection> = new Map();

	public var curCharacter:String = 'bf';
	public var isPlayer:Bool = false;
	public var isGF:Bool = false;
	public var icon:String = null;
	public var iconColor:Null<Int> = null;
	public var gameOverCharacter:String = null;
	public var globalOffset:FlxPoint = FlxPoint.get(0, 0);
	public var playerOffsets:Bool = false;
	public var centeredCamera:Bool = true;
	public var onlineSkinDelegate:objects.Character = null;
	public var onlineSkinIconPath:String = '';
	public var onlineSkinLocked:Bool = false;
	public var onlineVirtualCharacter:String = '';
	var _skinAlignOffX:Float = 0.0;
	var _skinAlignOffY:Float = 0.0;
	var _skinBaseOffX:Float = 0.0;
	var _skinBaseOffY:Float = 0.0;
	var _skinRefGlobalOffsetX:Float = 0.0;
	var _skinRefGlobalOffsetY:Float = 0.0;
	var _skinBaseScaleX:Float = 1.0;
	var _skinBaseScaleY:Float = 1.0;
	var _skinRawScaleX:Float = 1.0;
	var _skinRawScaleY:Float = 1.0;
	var _skinRawRatio:Float = 1.0;
	var _skinLastStage:CneStage = null;
	var _skinLastPosKey:String = '';
	var _skinRefScaleX:Float = 1.0;
	var _skinRefScaleY:Float = 1.0;
	var _skinBaseFlipX:Bool = false;
	var _skinRefFlipX:Bool = false;
	var _skinCamBaseRelX:Float = 0.0;
	var _skinCamBaseRelY:Float = 0.0;
	var _hasSkinCamFocus:Bool = false;
	var _skinLipOverlay:FlxSprite = null;
	var _missRgbTween:FlxTween = null;

	function clearMissTint() {
		if (_missRgbTween != null) {
			_missRgbTween.cancel();
			_missRgbTween = null;
			var vt:FlxSprite = (onlineSkinDelegate != null) ? onlineSkinDelegate : this;
			if (vt != null) {
				vt.color = FlxColor.WHITE;
				if (vt.animation != null && vt.animation.curAnim != null)
					vt.animation.curAnim.resume();
			}
		}
	}

	public inline function syncGlobalOffset() {
		if (globalOffset == null) return;
		var gx:Float = (isPlayer != playerOffsets) ? globalOffset.x : -globalOffset.x;
		if (onlineSkinDelegate != null) {
			syncOnlineSkinDelegate();
			return;
		}
		offset.set(gx, -globalOffset.y);
	}

	override public function updateHitbox() {
		if (onlineSkinDelegate != null) return;
		super.updateHitbox();
		syncGlobalOffset();
	}

	override public function playAnim(name:Dynamic, ?forced:Bool = false, ?context:Dynamic, ?reverse:Bool = false, ?frame:Int = 0) {
		if (onlineSkinDelegate != null) {
			if (name == null) return;
			var nameStr = Std.string(name);
			onlineSkinDelegate.playAnim(nameStr, forced == true, reverse == true, frame != null ? frame : 0);
			if (context != null && Std.string(context) == 'EMOTE')
				onlineSkinDelegate.playAnimSound(nameStr, false);
			return;
		}
		super.playAnim(name, forced, context, reverse, frame);
		syncGlobalOffset();
	}

	override public function hasAnim(name:String):Bool {
		if (onlineSkinDelegate != null)
			return name != null && onlineSkinDelegate.hasAnimation(name);
		return super.hasAnim(name);
	}

	override public function getAnimName():String {
		if (onlineSkinDelegate != null)
			return onlineSkinDelegate.getAnimationName();
		return super.getAnimName();
	}

	override public function isAnimFinished():Bool {
		if (onlineSkinDelegate != null)
			return onlineSkinDelegate.isAnimationFinished();
		return super.isAnimFinished();
	}

	override public function stopAnim() {
		if (onlineSkinDelegate != null) {
			onlineSkinDelegate.animPaused = true;
			return;
		}
		super.stopAnim();
	}

	public function syncOnlineSkinDelegate() {
		var d = onlineSkinDelegate;
		if (d == null) return;
		var exX:Float = (!debugMode && extraOffset != null) ? extraOffset.x : 0.0;
		var exY:Float = (!debugMode && extraOffset != null) ? extraOffset.y : 0.0;
		var curGx:Float = (globalOffset != null) ? ((isPlayer != playerOffsets) ? globalOffset.x : -globalOffset.x) : 0.0;
		var curGy:Float = (globalOffset != null) ? -globalOffset.y : 0.0;
		var dGlobalX:Float = _skinBaseOffX - curGx;
		var dGlobalY:Float = _skinBaseOffY - curGy;
		d.x = this.x + _skinAlignOffX + dGlobalX + exX;
		d.y = this.y + _skinAlignOffY + dGlobalY + exY;
		var relSx:Float = (_skinRefScaleX != 0.0) ? (this.scale.x / _skinRefScaleX) : 1.0;
		var relSy:Float = (_skinRefScaleY != 0.0) ? (this.scale.y / _skinRefScaleY) : 1.0;
		var nextSx:Float = _skinBaseScaleX * relSx;
		var nextSy:Float = _skinBaseScaleY * relSy;
		if (Math.abs(d.scale.x - nextSx) > 0.0001 || Math.abs(d.scale.y - nextSy) > 0.0001)
			d.scale.set(nextSx, nextSy);
		d.angle = this.angle;
		d.alpha = this.alpha;
		d.visible = this.visible;
		d.color = this.color;
		d.blend = this.blend;
		d.shader = this.shader;
		d.cameras = this.cameras;
		if (d.scrollFactor != null && this.scrollFactor != null)
			d.scrollFactor.set(this.scrollFactor.x, this.scrollFactor.y);
		d.flipX = (this.flipX != _skinRefFlipX) ? !_skinBaseFlipX : _skinBaseFlipX;
		d.flipY = this.flipY;
	}

	public function getSkinWorldBounds():Null<{left:Float, top:Float, right:Float, bottom:Float, width:Float, height:Float}> {
		if (onlineSkinDelegate == null) return null;
		syncOnlineSkinDelegate();
		var b = online.OnlineCharPreviewUtil.measureVisualBounds(onlineSkinDelegate);
		if (b == null) return null;
		return {
			left: onlineSkinDelegate.x + b.left,
			top: onlineSkinDelegate.y + b.top,
			right: onlineSkinDelegate.x + b.right,
			bottom: onlineSkinDelegate.y + b.bottom,
			width: b.width,
			height: b.height
		};
	}

	public static function measureCneCharWorldBounds(ch:CneCharacter):{left:Float, top:Float, right:Float, bottom:Float, width:Float, height:Float} {
		if (ch == null)
			return {left: 0, top: 0, right: 1, bottom: 1, width: 1, height: 1};
		if (ch.onlineSkinDelegate != null) {
			var sb = ch.getSkinWorldBounds();
			if (sb != null) return sb;
		}
		var foX:Float = (ch.frameOffset != null) ? ch.frameOffset.x : 0.0;
		var foY:Float = (ch.frameOffset != null) ? ch.frameOffset.y : 0.0;
		#if flxanimate
		if (ch.animateAtlas != null) {
			try {
				var ab:FlxRect = null;
				if (Std.isOfType(ch.animateAtlas, flxanimate.PsychFlxAnimate))
					ab = cast(ch.animateAtlas, flxanimate.PsychFlxAnimate).computeAnimateBounds(0);
				if (ab != null && ab.width > 1 && ab.height > 1) {
					var sx = Math.abs(ch.scale.x);
					var sy = Math.abs(ch.scale.y);
					if (sx <= 0.0001) sx = 1.0;
					if (sy <= 0.0001) sy = 1.0;
					var l = ch.x - (ch.offset.x + foX) + ab.x * sx;
					var t = ch.y - (ch.offset.y + foY) + ab.y * sy;
					var w = Math.max(1.0, ab.width * sx);
					var h = Math.max(1.0, ab.height * sy);
					return {left: l, top: t, right: l + w, bottom: t + h, width: w, height: h};
				} else if (ch.animateAtlas.width > 1 && ch.animateAtlas.height > 1) {
					var sx = Math.abs(ch.scale.x);
					var sy = Math.abs(ch.scale.y);
					if (sx <= 0.0001) sx = 1.0;
					if (sy <= 0.0001) sy = 1.0;
					var l = ch.x - (ch.offset.x + foX);
					var t = ch.y - (ch.offset.y + foY);
					var w = Math.max(1.0, ch.animateAtlas.width * sx);
					var h = Math.max(1.0, ch.animateAtlas.height * sy);
					return {left: l, top: t, right: l + w, bottom: t + h, width: w, height: h};
				}
			} catch (_:Dynamic) {}
		}
		#end
		var fr = ch.frame;
		if (fr != null && fr.frame != null && fr.frame.width > 0 && fr.frame.height > 0) {
			var fx = Std.int(Math.floor(fr.frame.x));
			var fy = Std.int(Math.floor(fr.frame.y));
			var fw = Std.int(Math.ceil(fr.frame.width));
			var fh = Std.int(Math.ceil(fr.frame.height));
			var minDx:Float = 0.0;
			var minDy:Float = 0.0;
			var maxDx:Float = fw;
			var maxDy:Float = fh;
			var bmp:BitmapData = (fr.parent != null) ? fr.parent.bitmap : null;
			if (bmp != null && bmp.width > 0 && bmp.height > 0 && bmp.image != null && bmp.image.buffer != null
				&& bmp.image.buffer.data != null && bmp.image.data != null && bmp.image.width > 0 && bmp.image.height > 0) {
				try {
					var maxBmpW = Std.int(Math.min(bmp.width, bmp.image.width));
					var maxBmpH = Std.int(Math.min(bmp.height, bmp.image.height));
					var x0 = Std.int(Math.max(0, Math.min(maxBmpW, fx)));
					var y0 = Std.int(Math.max(0, Math.min(maxBmpH, fy)));
					var x1 = Std.int(Math.max(x0, Math.min(maxBmpW, fx + fw)));
					var y1 = Std.int(Math.max(y0, Math.min(maxBmpH, fy + fh)));
					var step = Std.int(Math.max(1, Math.min(4, Math.floor(Math.min(fw, fh) / 56))));
					var found = false;
					var pMinX:Int = x1;
					var pMinY:Int = y1;
					var pMaxX:Int = x0;
					var pMaxY:Int = y0;
					var py:Int = y0;
					while (py < y1) {
						var px:Int = x0;
						while (px < x1) {
							var alpha:Int = (bmp.getPixel32(px, py) >>> 24) & 0xFF;
							if (alpha > 18) {
								if (!found) {
									found = true;
									pMinX = pMaxX = px;
									pMinY = pMaxY = py;
								} else {
									if (px < pMinX) pMinX = px;
									if (px > pMaxX) pMaxX = px;
									if (py < pMinY) pMinY = py;
									if (py > pMaxY) pMaxY = py;
								}
							}
							px += step;
						}
						py += step;
					}
					if (found) {
						minDx = pMinX - fx;
						minDy = pMinY - fy;
						maxDx = Math.min(fw, (pMaxX - fx) + step);
						maxDy = Math.min(fh, (pMaxY - fy) + step);
					}
				} catch (_:Dynamic) {}
			}
			var isRevFlip = ch.isFlippedOffsets();
			var drawFlipX = isRevFlip ? !ch.flipX : ch.flipX;
			var effSx:Float = isRevFlip ? -ch.scale.x : ch.scale.x;
			var effSy:Float = ch.scale.y;
			var frOffX:Float = (fr.offset != null) ? fr.offset.x : 0.0;
			var frOffY:Float = (fr.offset != null) ? fr.offset.y : 0.0;
			var u0:Float;
			var u1:Float;
			var v0:Float;
			var v1:Float;
			if (fr.angle == flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_90) {
				u0 = frOffX + (fh - maxDy);
				u1 = frOffX + (fh - minDy);
				v0 = frOffY + minDx;
				v1 = frOffY + maxDx;
			} else if (fr.angle == flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_270
				|| fr.angle == flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_NEG_90) {
				u0 = frOffX + minDy;
				u1 = frOffX + maxDy;
				v0 = frOffY + (fw - maxDx);
				v1 = frOffY + (fw - minDx);
			} else {
				u0 = frOffX + minDx;
				u1 = frOffX + maxDx;
				v0 = frOffY + minDy;
				v1 = frOffY + maxDy;
			}
			var srcW:Float = ch.frameWidth > 0 ? ch.frameWidth : ((fr.sourceSize != null && fr.sourceSize.x > 0) ? fr.sourceSize.x : fw);
			if (drawFlipX && srcW > 0) {
				var nu0 = srcW - u1;
				var nu1 = srcW - u0;
				u0 = nu0;
				u1 = nu1;
			}
			var ox:Float = ch.origin.x;
			var oy:Float = ch.origin.y;
			var baseX:Float = ch.x - ch.offset.x + ox;
			var baseY:Float = ch.y - ch.offset.y + oy;
			var wx0:Float = baseX + (u0 - ox - foX) * effSx;
			var wx1:Float = baseX + (u1 - ox - foX) * effSx;
			var wy0:Float = baseY + (v0 - oy - foY) * effSy;
			var wy1:Float = baseY + (v1 - oy - foY) * effSy;
			var left = Math.min(wx0, wx1);
			var right = Math.max(wx0, wx1);
			var top = Math.min(wy0, wy1);
			var bottom = Math.max(wy0, wy1);
			return {left: left, top: top, right: right, bottom: bottom, width: Math.max(1.0, right - left), height: Math.max(1.0, bottom - top)};
		}
		var w = Math.max(1.0, ch.width);
		var h = Math.max(1.0, ch.height);
		var l = ch.x - ch.offset.x;
		var t = ch.y - ch.offset.y;
		return {left: l, top: t, right: l + w, bottom: t + h, width: w, height: h};
	}

	public function attachOnlineSkinDelegate(
		skinChar:objects.Character,
		origChar:CneCharacter,
		origBounds:{left:Float, top:Float, right:Float, bottom:Float, width:Float, height:Float},
		origCamPt:FlxPoint,
		stageScaleY:Float,
		iconPath:String,
		origChartCharName:String,
		skinHint:String,
		cam:FlxCamera
	) {
		if (skinChar == null) return;
		onlineSkinDelegate = skinChar;
		_skinRawScaleX = skinChar.scale.x;
		_skinRawScaleY = skinChar.scale.y;
		_skinRawRatio = skinChar.onlineScaleRatio;
		curCharacter = (skinChar.curCharacter != null && skinChar.curCharacter.length > 0) ? skinChar.curCharacter : curCharacter;
		onlineVirtualCharacter = (origChartCharName != null) ? origChartCharName : '';
		onlineSkinLocked = true;
		onlineSkinIconPath = (iconPath != null) ? iconPath : '';
		icon = (skinChar.healthIcon != null && skinChar.healthIcon.length > 0) ? skinChar.healthIcon : curCharacter;
		if (skinChar.healthColorArray != null && skinChar.healthColorArray.length >= 3)
			iconColor = FlxColor.fromRGB(skinChar.healthColorArray[0], skinChar.healthColorArray[1], skinChar.healthColorArray[2]);
		holdTime = (skinChar.singDuration > 0 && Math.isFinite(skinChar.singDuration)) ? skinChar.singDuration : 4.0;
		antialiasing = skinChar.antialiasing;
		skinChar.enableOnlineMirrorOffsets();
		skinChar.onlineSkinLocked = true;
		skinChar.onlineVirtualCharacter = onlineVirtualCharacter;
		skinChar.dance(true);

		var skinBounds = online.OnlineCharPreviewUtil.measureVisualBounds(skinChar);
		if (origBounds != null && skinBounds != null && origBounds.height > 10.0 && skinBounds.height > 10.0) {
			var origH:Float = origBounds.height;
			var curH:Float = skinBounds.height;
			var stScRef:Float = (Math.abs(stageScaleY) > 0.05 && Math.isFinite(stageScaleY)) ? Math.abs(stageScaleY) : 1.0;
			var mult = 1.0;
			var isMicroStageChar = (origH < 320.0 * stScRef);
			var saneFloorRef = Math.min(origH, 540.0 * stScRef);
			if (curH < saneFloorRef * 0.68)
				mult = (saneFloorRef * 0.85) / curH;
			else if (isMicroStageChar && curH > origH * 1.25)
				mult = Math.max(48.0, origH * 1.12) / curH;
			else if (!isMicroStageChar && curH > origH * 1.25 && curH > 540.0 * stScRef)
				mult = Math.max(origH * 1.12, 500.0 * stScRef) / curH;

			var lowOrigName = (origChartCharName != null) ? origChartCharName.toLowerCase() : '';
			if (lowOrigName.indexOf('invisi') >= 0 || origH > 900.0 * stScRef)
				if (mult > 1.0) mult = 1.0;

			if (Math.isFinite(mult) && Math.abs(mult - 1.0) > 0.015) {
				mult = Math.max(0.18, Math.min(2.2, mult));
				skinChar.scale.set(skinChar.scale.x * mult, skinChar.scale.y * mult);
				skinChar.onlineScaleRatio *= mult;
				if (!skinChar.isAnimateAtlas)
					skinChar.updateHitbox();
				else
					skinChar.origin.set(0, 0);
				if (skinChar.isVSliceChar && !skinChar.isAnimateAtlas && skinChar.frameWidth > 0 && skinChar.frameHeight > 0)
					skinChar.centerOrigin();
				var curAnim = skinChar.getAnimationName();
				if (curAnim != null && curAnim.length > 0 && skinChar.hasAnimation(curAnim))
					skinChar.playAnim(curAnim, true);
				skinBounds = online.OnlineCharPreviewUtil.measureVisualBounds(skinChar);
			}
		}

		this.xml = (origChar != null && origChar.xml != null)
			? origChar.xml
			: new Access(Xml.parse('<character/>').firstElement());
		if (origChar != null) {
			playerOffsets = origChar.playerOffsets;
			centeredCamera = origChar.centeredCamera;
			this.flipX = origChar.flipX;
			this.scale.set(origChar.scale.x, origChar.scale.y);
			if (origChar.globalOffset != null)
				globalOffset.set(origChar.globalOffset.x, origChar.globalOffset.y);
			this.frameWidth = origChar.frameWidth;
			this.frameHeight = origChar.frameHeight;
			this.width = origChar.width;
			this.height = origChar.height;
		}
		_skinRefGlobalOffsetX = (globalOffset != null) ? globalOffset.x : 0.0;
		_skinRefGlobalOffsetY = (globalOffset != null) ? globalOffset.y : 0.0;
		_skinBaseOffX = (isPlayer != playerOffsets) ? _skinRefGlobalOffsetX : -_skinRefGlobalOffsetX;
		_skinBaseOffY = -_skinRefGlobalOffsetY;

		if (origBounds != null && skinBounds != null) {
			var origFeetX:Float = (origBounds.left + origBounds.right) * 0.5;
			var origFeetY:Float = origBounds.bottom;
			var desiredSkinX:Float = origFeetX - (skinBounds.left + skinBounds.right) * 0.5;
			var desiredSkinY:Float = origFeetY - skinBounds.bottom;
			var dx = desiredSkinX - this.x;
			var dy = desiredSkinY - this.y;
			_skinAlignOffX = (Math.isFinite(dx) && Math.abs(dx) < 4000) ? dx : 0.0;
			_skinAlignOffY = (Math.isFinite(dy) && Math.abs(dy) < 4000) ? dy : 0.0;
			if (origChar == null) {
				this.width = skinBounds.width;
				this.height = skinBounds.height;
			}
		} else {
			_skinAlignOffX = 0.0;
			_skinAlignOffY = 0.0;
			if (origChar == null) {
				this.width = skinChar.width;
				this.height = skinChar.height;
			}
		}
		_baseHalfW = this.width * 0.5;
		_baseHalfH = this.height * 0.5;

		_skinBaseScaleX = skinChar.scale.x;
		_skinBaseScaleY = skinChar.scale.y;
		_skinRefScaleX = (this.scale.x != 0.0) ? this.scale.x : 1.0;
		_skinRefScaleY = (this.scale.y != 0.0) ? this.scale.y : 1.0;
		_skinBaseFlipX = skinChar.flipX;
		_skinRefFlipX = this.flipX;

		if (origCamPt != null) {
			var oCamOffX:Float = (origChar != null && origChar.cameraOffset != null) ? origChar.cameraOffset.x : 0.0;
			var oCamOffY:Float = (origChar != null && origChar.cameraOffset != null) ? origChar.cameraOffset.y : 0.0;
			cameraOffset.set(oCamOffX, oCamOffY);
			_skinCamBaseRelX = origCamPt.x - this.x - oCamOffX;
			_skinCamBaseRelY = origCamPt.y - this.y - oCamOffY;
			_hasSkinCamFocus = true;
		}

		syncOnlineSkinDelegate();
		#if flxanimate
		try {
			_skinLipOverlay = states.stages.Sserafim.createStandaloneLipOverlay(skinChar, cam, skinHint);
		} catch (_:Dynamic) { _skinLipOverlay = null; }
		#end
	}

	public function realignToVirtualCharacter(origChar:CneCharacter, stageScaleY:Float, ?newPosKey:String = '', ?stg:CneStage = null) {
		var skinChar = onlineSkinDelegate;
		if (skinChar == null || origChar == null) return;
		if (origChar.curCharacter != null && origChar.curCharacter.length > 0) {
			onlineVirtualCharacter = origChar.curCharacter;
			skinChar.onlineVirtualCharacter = onlineVirtualCharacter;
		}
		this.xml = (origChar.xml != null)
			? origChar.xml
			: new Access(Xml.parse('<character/>').firstElement());
		if (stg != null) _skinLastStage = stg;
		if (newPosKey != null && newPosKey.length > 0) _skinLastPosKey = newPosKey;

		var prevAnim = skinChar.getAnimationName();
		skinChar.scale.set(_skinRawScaleX, _skinRawScaleY);
		skinChar.onlineScaleRatio = _skinRawRatio;
		if (!skinChar.isAnimateAtlas) skinChar.updateHitbox();
		else skinChar.origin.set(0, 0);
		if (skinChar.isVSliceChar && !skinChar.isAnimateAtlas && skinChar.frameWidth > 0 && skinChar.frameHeight > 0)
			skinChar.centerOrigin();
		skinChar.dance(true);

		var origBounds = CneCharacter.measureCneCharWorldBounds(origChar);
		var skinBounds = online.OnlineCharPreviewUtil.measureVisualBounds(skinChar);
		if (origBounds != null && skinBounds != null && origBounds.height > 10.0 && skinBounds.height > 10.0) {
			var origH:Float = origBounds.height;
			var curH:Float = skinBounds.height;
			var stScRef:Float = (Math.abs(stageScaleY) > 0.05 && Math.isFinite(stageScaleY)) ? Math.abs(stageScaleY) : 1.0;
			var mult = 1.0;
			var isMicroStageChar = (origH < 320.0 * stScRef);
			var saneFloorRef = Math.min(origH, 540.0 * stScRef);
			if (curH < saneFloorRef * 0.68)
				mult = (saneFloorRef * 0.85) / curH;
			else if (isMicroStageChar && curH > origH * 1.25)
				mult = Math.max(48.0, origH * 1.12) / curH;
			else if (!isMicroStageChar && curH > origH * 1.25 && curH > 540.0 * stScRef)
				mult = Math.max(origH * 1.12, 500.0 * stScRef) / curH;
			var lowOrigName = (onlineVirtualCharacter != null) ? onlineVirtualCharacter.toLowerCase() : '';
			if (lowOrigName.indexOf('invisi') >= 0 || origH > 900.0 * stScRef)
				if (mult > 1.0) mult = 1.0;
			if (Math.isFinite(mult) && Math.abs(mult - 1.0) > 0.015) {
				mult = Math.max(0.18, Math.min(2.2, mult));
				skinChar.scale.set(skinChar.scale.x * mult, skinChar.scale.y * mult);
				skinChar.onlineScaleRatio *= mult;
				if (!skinChar.isAnimateAtlas) skinChar.updateHitbox();
				else skinChar.origin.set(0, 0);
				if (skinChar.isVSliceChar && !skinChar.isAnimateAtlas && skinChar.frameWidth > 0 && skinChar.frameHeight > 0)
					skinChar.centerOrigin();
				var curA = skinChar.getAnimationName();
				if (curA != null && curA.length > 0 && skinChar.hasAnimation(curA))
					skinChar.playAnim(curA, true);
				skinBounds = online.OnlineCharPreviewUtil.measureVisualBounds(skinChar);
			}
		}

		this.setPosition(origChar.x, origChar.y);
		this.scrollFactor.set(origChar.scrollFactor.x, origChar.scrollFactor.y);
		this.flipX = origChar.flipX;
		this.alpha = origChar.alpha;
		this.angle = origChar.angle;
		this.zoomFactor = origChar.zoomFactor;
		this.scale.set(origChar.scale.x, origChar.scale.y);
		playerOffsets = origChar.playerOffsets;
		centeredCamera = origChar.centeredCamera;
		if (origChar.globalOffset != null)
			globalOffset.set(origChar.globalOffset.x, origChar.globalOffset.y);
		this.frameWidth = origChar.frameWidth;
		this.frameHeight = origChar.frameHeight;
		this.width = origChar.width;
		this.height = origChar.height;

		_skinRefGlobalOffsetX = (globalOffset != null) ? globalOffset.x : 0.0;
		_skinRefGlobalOffsetY = (globalOffset != null) ? globalOffset.y : 0.0;
		_skinBaseOffX = (isPlayer != playerOffsets) ? _skinRefGlobalOffsetX : -_skinRefGlobalOffsetX;
		_skinBaseOffY = -_skinRefGlobalOffsetY;

		if (origBounds != null && skinBounds != null) {
			var origFeetX:Float = (origBounds.left + origBounds.right) * 0.5;
			var origFeetY:Float = origBounds.bottom;
			var desiredSkinX:Float = origFeetX - (skinBounds.left + skinBounds.right) * 0.5;
			var desiredSkinY:Float = origFeetY - skinBounds.bottom;
			var dx = desiredSkinX - this.x;
			var dy = desiredSkinY - this.y;
			_skinAlignOffX = (Math.isFinite(dx) && Math.abs(dx) < 4000) ? dx : 0.0;
			_skinAlignOffY = (Math.isFinite(dy) && Math.abs(dy) < 4000) ? dy : 0.0;
		} else {
			_skinAlignOffX = 0.0;
			_skinAlignOffY = 0.0;
		}
		_baseHalfW = this.width * 0.5;
		_baseHalfH = this.height * 0.5;
		_skinBaseScaleX = skinChar.scale.x;
		_skinBaseScaleY = skinChar.scale.y;
		_skinRefScaleX = (this.scale.x != 0.0) ? this.scale.x : 1.0;
		_skinRefScaleY = (this.scale.y != 0.0) ? this.scale.y : 1.0;
		_skinBaseFlipX = skinChar.flipX;
		_skinRefFlipX = this.flipX;

		var origCamPt = origChar.getCameraPosition();
		if (origCamPt != null) {
			var oCamOffX:Float = (origChar.cameraOffset != null) ? origChar.cameraOffset.x : 0.0;
			var oCamOffY:Float = (origChar.cameraOffset != null) ? origChar.cameraOffset.y : 0.0;
			cameraOffset.set(oCamOffX, oCamOffY);
			_skinCamBaseRelX = origCamPt.x - this.x - oCamOffX;
			_skinCamBaseRelY = origCamPt.y - this.y - oCamOffY;
			_hasSkinCamFocus = true;
			origCamPt.put();
		}

		if (prevAnim != null && prevAnim.length > 0 && skinChar.hasAnimation(prevAnim))
			skinChar.playAnim(prevAnim, true);
		syncOnlineSkinDelegate();
	}

	// CNE semantics: globalOffset is live and applied through sprite offset so stage x/y stays canonical
	override public function update(elapsed:Float) {
		if (heyTimer > 0) {
			heyTimer -= elapsed;
			if (heyTimer <= 0) {
				heyTimer = 0;
				if (lastAnimContext == 'EMOTE') {
					lastAnimContext = 'NONE';
					dance(true);
				}
			}
		}
		if (onlineSkinDelegate != null) {
			syncOnlineSkinDelegate();
			onlineSkinDelegate.holdTimer = 0;
			onlineSkinDelegate.update(elapsed);
			if (_skinLipOverlay != null) _skinLipOverlay.update(elapsed);
			return;
		}
		syncGlobalOffset();
		super.update(elapsed);
	}
	public var heyTimer:Float = 0.0;
	public var cameraOffset:FlxPoint = FlxPoint.get(0, 0);
	public var holdTime:Float = 4.0;
	public var lastHit:Float = -99999.0;
	public var stunned:Bool = false;
	public var debugMode:Bool = false;
	public var singDuration(get, set):Float;
	@:keep function get_singDuration():Float return holdTime;
	@:keep function set_singDuration(v:Float):Float return holdTime = v;
	public var xml:Access = null;
	public var xmlImportedScripts:Array<CneHScript> = [];
	public var charPosName:String = "dad";
	public var lastAnimContext:String = "NONE";
	public var singAnims:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
	public inline function getSingAnim(direction:Int, ?suffix:String = ""):String {
		var arr = (singAnims != null && singAnims.length > 0) ? singAnims : ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
		var dIdx = direction % arr.length;
		if (dIdx < 0) dIdx += arr.length;
		return arr[dIdx] + (suffix != null ? suffix : "");
	}
	public var danceOnBeat:Bool = true;
	public var idleSuffix:String = "";
	public var __baseFlipped:Bool = false;
	public var __switchAnims:Bool = true;
	public var extraOffset:FlxPoint = FlxPoint.get(0, 0);
	var __reversePreDrawProcedure:Bool = false;
	var _baseHalfW:Float = 0.0;
	var _baseHalfH:Float = 0.0;

	public function new(x:Float, y:Float, ?character:String = "bf", ?isPlayer:Bool = false, ?switchAnims:Bool = true, ?disableScripts:Bool = false, ?skipAutoLoad:Bool = false) {
		super(x, y);
		this.curCharacter = (character != null && character.trim().length > 0) ? character : "bf";
		this.isPlayer = isPlayer;
		this.__switchAnims = switchAnims;
		if (!skipAutoLoad) {
			loadCharacter();
			fixChar(switchAnims);
			syncGlobalOffset();
			dance(true);
		}
		_baseHalfW = (frameWidth > 0) ? (frameWidth * 0.5) : (width * 0.5);
		_baseHalfH = (frameHeight > 0) ? (frameHeight * 0.5) : (height * 0.5);
	}

	public function fixChar(switchAnims:Bool = true) {
		if (switchAnims && isPlayer != playerOffsets)
			swapLeftRightAnimations();
		if (isPlayer) flipX = !flipX;
		__baseFlipped = flipX;
	}

	static function swapAnims(animCtrl:flixel.animation.FlxAnimationController, name1:String, name2:String) {
		if (animCtrl == null || animCtrl._animations == null) return;
		var a1 = animCtrl._animations.get(name1);
		var a2 = animCtrl._animations.get(name2);
		if (a1 == null || a2 == null) return;
		a1.name = name2;
		a2.name = name1;
		animCtrl._animations.set(name1, a2);
		animCtrl._animations.set(name2, a1);
	}

	public function swapLeftRightAnimations() {
		var variants:Array<String> = ['', 'miss', '-alt'];
		if (xml != null) {
			for (a in xml.nodes.anim) {
				if (a.has.name && a.att.name != 'singRIGHT' && a.att.name.startsWith('singRIGHT')) {
					var suf = a.att.name.substr('singRIGHT'.length);
					if (variants.indexOf(suf) < 0) variants.push(suf);
				}
			}
		}
		for (v in variants) {
			if (hasAnim('singLEFT' + v) && hasAnim('singRIGHT' + v)) {
				swapAnims(animation, 'singLEFT' + v, 'singRIGHT' + v);
				switchOffset('singLEFT' + v, 'singRIGHT' + v);
			}
		}
	}

	@:keep public function isFlippedOffsets():Bool {
		return debugMode ? false : (isPlayer != playerOffsets) != (flipX != __baseFlipped);
	}

	override public function getScreenBounds(?newRect:FlxRect, ?camera:FlxCamera):FlxRect {
		if (onlineSkinDelegate != null) {
			syncOnlineSkinDelegate();
			return onlineSkinDelegate.getScreenBounds(newRect, camera);
		}
		var prevScaleX:Float = scale.x;
		var prevScaleY:Float = scale.y;
		if (scale.x < 0) scale.x = -scale.x;
		if (scale.y < 0) scale.y = -scale.y;
		var bounds:FlxRect = super.getScreenBounds(newRect, camera);
		scale.x = prevScaleX;
		scale.y = prevScaleY;
		return bounds;
	}

	override public function draw() {
		if (onDraw != null && !_inOnDraw) {
			_inOnDraw = true;
			try {
				Reflect.callMethod(null, onDraw, [this]);
			} catch (_:Dynamic) {
				this.draw();
			}
			_inOnDraw = false;
			return;
		}
		if (onlineSkinDelegate != null) {
			syncOnlineSkinDelegate();
			onlineSkinDelegate.draw();
			if (_skinLipOverlay != null && _skinLipOverlay.visible && _skinLipOverlay.alpha > 0) {
				_skinLipOverlay.cameras = this.cameras;
				_skinLipOverlay.draw();
			}
			return;
		}
		if (!debugMode && extraOffset != null) {
			x += extraOffset.x;
			y += extraOffset.y;
		}
		if (__reversePreDrawProcedure = isFlippedOffsets()) {
			flipX = !flipX;
			scale.x *= -1;
		}
		super.draw();
		if (__reversePreDrawProcedure) {
			flipX = !flipX;
			scale.x *= -1;
			__reversePreDrawProcedure = false;
		}
		if (!debugMode && extraOffset != null) {
			x -= extraOffset.x;
			y -= extraOffset.y;
		}
	}

	function loadCharacter(?allowFallback:Bool = true) {
		var xmlPath = CnePaths.xml('characters/' + curCharacter);
		if (CneAssets.exists(xmlPath)) {
			try {
				var doc = Xml.parse(CneAssets.getText(xmlPath));
				var root = doc.firstElement();
				if (root != null) {
					xml = new Access(root);
					if (xml.has.x) globalOffset.x = Std.parseFloat(xml.att.x);
					if (xml.has.y) globalOffset.y = Std.parseFloat(xml.att.y);
					if (xml.has.camx) cameraOffset.x = Std.parseFloat(xml.att.camx);
					if (xml.has.camy) cameraOffset.y = Std.parseFloat(xml.att.camy);
					if (xml.has.centercam) centeredCamera = (xml.att.centercam == 'true');
					if (xml.has.holdTime) holdTime = Std.parseFloat(xml.att.holdTime);
					if (xml.has.interval) {
						var iv = Std.parseInt(xml.att.interval);
						if (iv != null && iv > 0) beatInterval = iv;
					}
					if (xml.has.idleSuffix) idleSuffix = xml.att.idleSuffix;
					if (xml.has.flipX) flipX = (xml.att.flipX == 'true');
					if (xml.has.isPlayer && xml.att.isPlayer == 'true') playerOffsets = true;
					if (xml.has.playerOffsets) playerOffsets = (xml.att.playerOffsets == 'true');
					if (xml.has.icon) icon = xml.att.icon;
					if (xml.has.gameOverChar) gameOverCharacter = xml.att.gameOverChar;
					if (xml.has.isGF) isGF = (xml.att.isGF == 'true');
					if (xml.has.color) iconColor = FlxColor.fromString(xml.att.color);
					if (xml.has.antialiasing) antialiasing = (xml.att.antialiasing != 'false');
					if (xml.has.scale) {
						var sc = Std.parseFloat(xml.att.scale);
						if (!Math.isNaN(sc) && sc > 0) { scale.set(sc, sc); updateHitbox(); }
					}

					// load frames after applying XML scale/updateHitbox so FlxSprite.set_frames
					var sprName = xml.has.sprite ? xml.att.sprite : curCharacter;
					var sprPath = 'characters/' + sprName;
					if (!CneAssets.exists(CnePaths.image(sprPath)) && CneAssets.exists(CnePaths.image(sprName)))
						sprPath = sprName;
					else if (!CneAssets.exists(CnePaths.image(sprPath)) && !CneAssets.exists(CnePaths.image(sprName))) {
						var psychBaseAlias:String = switch (sprName.toLowerCase()) {
							case 'bf' | 'boyfriend': 'characters/BOYFRIEND';
							case 'bf-dead' | 'boyfriend-dead': 'characters/BOYFRIEND_DEAD';
							case 'gf' | 'girlfriend': 'characters/GF_assets';
							default: null;
						};
						if (psychBaseAlias != null) sprPath = psychBaseAlias;
					}
					var cfKey = CneAssets.resolveModScope() + '::' + sprPath;
					var cachedCol = cachedFrames.get(cfKey);
					if (cachedCol != null && Paths.isGraphicValid(cachedCol.parent)) {
						this.frames = cachedCol;
					} else {
						loadSprite(sprPath);
						if (this.frames == null) {
							var psFrames = Paths.getSparrowAtlas(sprPath);
							if (psFrames != null) this.frames = psFrames;
						}
						if (this.frames != null && Paths.isGraphicValid(this.frames.parent))
							cachedFrames.set(cfKey, this.frames);
					}
					if (!xml.has.centercam) centeredCamera = (animateAtlas == null);

					for (node in xml.nodes.anim) {
						CneXMLUtil.addXMLAnimation(this, node, node.has.loop && node.att.loop == 'true');
					}
					syncGlobalOffset();
					return;
				}
			} catch (e:Dynamic) {
				trace('[CneCharacter] Failed parsing CNE XML for ' + curCharacter + ': ' + e);
			}
		}

		// Psych JSON character fallback
		var jsonPath = CnePaths.json('characters/' + curCharacter);
		if (!CneAssets.exists(jsonPath) && CneAssets.exists('characters/' + curCharacter + '.json'))
			jsonPath = 'characters/' + curCharacter + '.json';
		if (CneAssets.exists(jsonPath)) {
			try {
				var d:Dynamic = Json.parse(CneAssets.getText(jsonPath));
				if (d != null) {
					var img = (d.image != null) ? Std.string(d.image) : ('characters/' + curCharacter);
					var cfKey = CneAssets.resolveModScope() + '::' + img;
					var cachedCol = cachedFrames.get(cfKey);
					if (cachedCol != null && Paths.isGraphicValid(cachedCol.parent)) {
						this.frames = cachedCol;
					} else {
						loadSprite(img);
						if (this.frames == null) {
							var psFrames = Paths.getSparrowAtlas(img);
							if (psFrames != null) this.frames = psFrames;
						}
						if (this.frames != null && Paths.isGraphicValid(this.frames.parent))
							cachedFrames.set(cfKey, this.frames);
					}
					if (d.scale != null && d.scale != 1) { scale.set(d.scale, d.scale); updateHitbox(); }
					if (d.flip_x == true) { flipX = true; playerOffsets = true; }
					if (d.sing_duration != null) holdTime = d.sing_duration * 1.0;
					if (d.healthicon != null) icon = Std.string(d.healthicon);
					if (Std.isOfType(d.healthbar_colors, Array) && d.healthbar_colors.length >= 3) {
						var hc:Array<Dynamic> = cast d.healthbar_colors;
						iconColor = FlxColor.fromRGB(Std.int(hc[0]), Std.int(hc[1]), Std.int(hc[2]));
					}
					if (Std.isOfType(d.position, Array) && d.position.length >= 2)
						globalOffset.set(d.position[0] * 1.0, d.position[1] * 1.0);
					if (Std.isOfType(d.camera_position, Array) && d.camera_position.length >= 2)
						cameraOffset.set(d.camera_position[0] * 1.0, d.camera_position[1] * 1.0);
					if (Std.isOfType(d.animations, Array)) {
						for (a in (cast d.animations : Array<Dynamic>)) {
							if (a == null) continue;
							var ox:Float = (Std.isOfType(a.offsets, Array) && a.offsets.length >= 1) ? a.offsets[0] * 1.0 : 0.0;
							var oy:Float = (Std.isOfType(a.offsets, Array) && a.offsets.length >= 2) ? a.offsets[1] * 1.0 : 0.0;
							var inds:Array<Int> = Std.isOfType(a.indices, Array) ? cast a.indices : null;
							addAnim(a.anim, a.name, a.fps != null ? a.fps : 24, a.loop == true, false, inds, ox, oy);
						}
					}
					syncGlobalOffset();
					return;
				}
			} catch (_:Dynamic) {}
		}

		// fallback to wrapped chart character (when a stage clones a custom-skin char.curCharacter)
		// or base character ('bf' / 'gf' / 'dad') before resorting to placeholder graphic
		if (allowFallback) {
			var sess = CneSession.instance;
			var mappedChar:String = null;
			if (sess != null) {
				if (sess.boyfriend != null && sess.boyfriend.onlineSkinDelegate != null && sess.boyfriend.curCharacter == curCharacter && sess.boyfriend.onlineVirtualCharacter != null && sess.boyfriend.onlineVirtualCharacter.length > 0)
					mappedChar = sess.boyfriend.onlineVirtualCharacter;
				else if (sess.dad != null && sess.dad.onlineSkinDelegate != null && sess.dad.curCharacter == curCharacter && sess.dad.onlineVirtualCharacter != null && sess.dad.onlineVirtualCharacter.length > 0)
					mappedChar = sess.dad.onlineVirtualCharacter;
				else if (sess.gf != null && sess.gf.onlineSkinDelegate != null && sess.gf.curCharacter == curCharacter && sess.gf.onlineVirtualCharacter != null && sess.gf.onlineVirtualCharacter.length > 0)
					mappedChar = sess.gf.onlineVirtualCharacter;
			}
			if (mappedChar != null && mappedChar != curCharacter) {
				curCharacter = mappedChar;
				loadCharacter(false);
				return;
			}
			var fbChar:String = isGF ? 'gf' : (isPlayer ? 'bf' : 'dad');
			if (curCharacter != fbChar) {
				curCharacter = fbChar;
				loadCharacter(false);
				return;
			}
		}

		// minimal placeholder fallback so character is never null
		makeGraphic(100, 150, isPlayer ? 0xFF31B0D1 : 0xFFAF66CE);
	}

	override public function dance(?force:Bool = false) {
		clearMissTint();
		if (onlineSkinDelegate != null) {
			onlineSkinDelegate.idleSuffix = (idleSuffix != null) ? idleSuffix : '';
			onlineSkinDelegate.dance(force == true);
			return;
		}
		var suf:String = (idleSuffix != null) ? idleSuffix : '';
		if (suf.length > 0) {
			if (hasAnim('danceLeft' + suf) && hasAnim('danceRight' + suf)) {
				var cur = getAnimName();
				playAnim(cur == ('danceLeft' + suf) ? ('danceRight' + suf) : ('danceLeft' + suf), force);
				return;
			} else if (hasAnim('idle' + suf)) {
				playAnim('idle' + suf, force);
				return;
			}
		}
		super.dance(force);
	}

	@:keep public function getIcon():String {
		return (icon != null && icon.length > 0) ? icon : curCharacter;
	}

	public function getCameraPositionInto(out:FlxPoint):FlxPoint {
		if (onlineSkinDelegate != null && _hasSkinCamFocus) {
			var dGx:Float = (globalOffset != null) ? (globalOffset.x - _skinRefGlobalOffsetX) : 0.0;
			var dGy:Float = (globalOffset != null) ? (globalOffset.y - _skinRefGlobalOffsetY) : 0.0;
			var cx:Float = (cameraOffset != null) ? cameraOffset.x : 0.0;
			var cy:Float = (cameraOffset != null) ? cameraOffset.y : 0.0;
			out.set(x + _skinCamBaseRelX + dGx + cx, y + _skinCamBaseRelY + dGy + cy);
			return out;
		}
		// match Codename engine's Character.__getCameraPositionInto: use scaled getMidpoint
		// (so scaled characters like Wiik3Matt / BF_WIIK_3_FG center identically to CNE)
		var midX:Float = x + (centeredCamera ? (width * 0.5) : 0.0);
		var midY:Float = y + (centeredCamera ? (height * 0.5) : 0.0);
		var gx:Float = (globalOffset != null) ? globalOffset.x : 0.0;
		var gy:Float = (globalOffset != null) ? globalOffset.y : 0.0;
		out.set(midX + gx + (isPlayer ? -100 : 150) + cameraOffset.x, midY + gy - 100 + cameraOffset.y);
		return out;
	}

	public function getCameraPosition():FlxPoint {
		return getCameraPositionInto(FlxPoint.get(0, 0));
	}

	public function sing(dir:Int, ?suffix:String = "", ?context:String = "SING", ?force:Bool = true) {
		clearMissTint();
		var anims = (singAnims != null && singAnims.length > 0) ? singAnims : ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
		var dIdx = dir % anims.length;
		if (dIdx < 0) dIdx += anims.length;
		var suf = (suffix != null) ? suffix : "";
		var animName = anims[dIdx] + suf;
		if (!hasAnim(animName)) animName = anims[dIdx];
		playAnim(animName, force, context);
		lastHit = CneConductor.songPosition;
		lastAnimContext = context;
	}

	@:keep public function playSingAnim(dir:Int, ?suffix:String = "", ?context:Dynamic = "SING", ?force:Bool = true) {
		var anims = (singAnims != null && singAnims.length > 0) ? singAnims : ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
		var dIdx = dir % anims.length;
		if (dIdx < 0) dIdx += anims.length;
		var suf = (suffix != null) ? suffix : "";
		var isMiss = (context == 1 || (context != null && Std.string(context).toUpperCase() == 'MISS'));
		var ctxStr = isMiss ? 'MISS' : (context != null ? Std.string(context) : 'SING');
		if (isMiss) {
			clearMissTint();
			var cands = [anims[dIdx] + suf + 'miss', anims[dIdx] + 'miss' + suf, anims[dIdx] + 'miss', anims[dIdx] + '-miss'];
			for (c in cands) {
				if (hasAnim(c)) {
					playAnim(c, force != false, ctxStr);
					lastHit = CneConductor.songPosition;
					lastAnimContext = ctxStr;
					return;
				}
			}
			// Simulate miss when no miss animation exists (play sing anim, brief tint + fade back) without leaving character frozen
			var simSing = anims[dIdx] + suf;
			if (!hasAnim(simSing)) simSing = anims[dIdx];
			if (hasAnim(simSing)) {
				playAnim(simSing, force != false, ctxStr);
				var vt:FlxSprite = (onlineSkinDelegate != null) ? onlineSkinDelegate : this;
				if (vt != null) {
					var isAtlas = (onlineSkinDelegate != null) ? onlineSkinDelegate.isAnimateAtlas : (animateAtlas != null);
					if (!isAtlas && vt.animation != null && vt.animation.curAnim != null)
						vt.animation.curAnim.pause();
					vt.color = 0x7264A8;
					_missRgbTween = FlxTween.num(0.0, 1.0, 0.35, {
						onComplete: function(_) {
							_missRgbTween = null;
							if (vt != null && vt.exists) {
								vt.color = FlxColor.WHITE;
								if (vt.animation != null && vt.animation.curAnim != null)
									vt.animation.curAnim.resume();
							}
						}
					}, function(t:Float) {
						if (vt != null && vt.exists)
							vt.color = FlxColor.interpolate(0xFF7264A8, 0xFFFFFFFF, t) & 0x00FFFFFF;
					});
				}
				lastHit = CneConductor.songPosition;
				lastAnimContext = ctxStr;
			}
			return;
		}
		sing(dIdx, suf, ctxStr, force != false);
	}

	public function tryDance(?force:Bool = false) {
		if (!danceOnBeat || debugMode || stunned) return;
		if (heyTimer > 0 && lastAnimContext == 'EMOTE') return;
		var cur = getAnimName();
		if (cur != null && cur.startsWith('sing') && !cur.endsWith('miss')) {
			var elapsedStepsMs = CneConductor.stepCrochet * holdTime;
			if (CneConductor.songPosition - lastHit < elapsedStepsMs) return;
		}
		dance(force);
	}

	override public function destroy() {
		clearMissTint();
		if (_skinLipOverlay != null) {
			try { _skinLipOverlay.destroy(); } catch (_:Dynamic) {}
			_skinLipOverlay = null;
		}
		if (onlineSkinDelegate != null) {
			try { onlineSkinDelegate.destroy(); } catch (_:Dynamic) {}
			onlineSkinDelegate = null;
		}
		if (globalOffset != null) { globalOffset.put(); globalOffset = null; }
		if (cameraOffset != null) { cameraOffset.put(); cameraOffset = null; }
		if (extraOffset != null) { extraOffset.put(); extraOffset = null; }
		super.destroy();
	}
}

class CneComboGroup extends FlxSpriteGroup {
	public function new(x:Float = 0, y:Float = 0) {
		super(x, y);
		maxSize = 30;
	}

	public function recycleLoop(?objectClass:Class<FlxSprite>, ?objectFactory:Void->FlxSprite, force:Bool = false, revive:Bool = true):FlxSprite {
		@:privateAccess {
			if (maxSize <= 0)
				return super.recycle(objectClass, objectFactory, force, revive);
			if (group.members.length < maxSize) {
				if (objectFactory != null) return add(objectFactory());
				if (objectClass != null) return add(Type.createInstance(objectClass, []));
				return null;
			}
			var spr = group.members.shift();
			group.members.push(spr);
			if (revive && spr != null) spr.revive();
			return spr;
		}
	}
}

class CneStageCharPos extends FlxObject {
	public var name:String = '';
	public var camxoffset:Float = 0.0;
	public var camyoffset:Float = 0.0;
	public var charSpacingX:Float = 20.0;
	public var charSpacingY:Float = 0.0;
	public var skewX:Float = 0.0;
	public var skewY:Float = 0.0;
	public var flipX:Bool = false;
	public var scale:FlxPoint = FlxPoint.get(1.0, 1.0);
	public var alpha:Float = 1.0;
	public var zoomFactor:Float = 1.0;

	public function new() {
		super();
		active = false;
		visible = false;
	}

	public function prepareCharacter(char:CneCharacter, id:Float = 0.0) {
		if (char == null) return;
		char.setPosition(x + (id * charSpacingX), y + (id * charSpacingY));
		char.scrollFactor.set(scrollFactor.x, scrollFactor.y);
		char.scale.x *= scale.x;
		char.scale.y *= scale.y;
		char.cameraOffset.add(camxoffset, camyoffset);
		if (char.skew != null) {
			char.skew.x += skewX;
			char.skew.y += skewY;
		}
		char.alpha *= alpha;
		char.angle += angle;
		char.zoomFactor *= zoomFactor;
		char.syncGlobalOffset();
	}

	override public function destroy() {
		scale = flixel.util.FlxDestroyUtil.put(scale);
		super.destroy();
	}
}

class CneStage extends FlxBasic {
	public var stageName:String = "stage";
	public var stageFile:String = "stage";
	public var defaultZoom:Float = 1.05;
	public var stageSprites:Map<String, FlxSprite> = new Map();
	public var characterPoses:Map<String, CneStageCharPos> = new Map();
	public var stagePath:String = null;
	public var startCamPosX:Null<Float> = null;
	public var startCamPosY:Null<Float> = null;
	public var stageScript:CneHScript = null;
	public var stageXML:Xml = null;
	public var xml:Access = null;
	public var state:states.PlayState = null;
	public var ratingsOffset:FlxPoint = FlxPoint.get(0, 0);

	public function new(stageName:String, ?state:states.PlayState, ?autoLoad:Bool = true) {
		super();
		this.stageFile = (stageName != null && stageName.trim().length > 0) ? stageName : "stage";
		this.stageName = this.stageFile;
		if (state != null) {
			this.state = state;
		} else if (CneSession.instance != null && !CneSession.instance.isNotesOnlyMode()) {
			this.state = CneSession.instance.host;
		}
		if (autoLoad) loadStage();
	}

	function addSpriteToState<T:FlxObject>(sprite:T):T {
		if (state != null && sprite != null) state.add(sprite);
		return sprite;
	}

	function addCharPos(key:String, acc:Access, defX:Float, defY:Float, defScroll:Float, defFlip:Bool):CneStageCharPos {
		var cp = new CneStageCharPos();
		cp.name = key;
		cp.setPosition(defX, defY);
		cp.scrollFactor.set(defScroll, defScroll);
		cp.flipX = defFlip;
		if (acc != null) {
			inline function pf(attr:String, def:Float):Float {
				if (!acc.x.exists(attr)) return def;
				var v = Std.parseFloat(acc.x.get(attr));
				return Math.isNaN(v) ? def : v;
			}
			cp.x = pf('x', cp.x);
			cp.y = pf('y', cp.y);
			cp.charSpacingX = pf('spacingx', cp.charSpacingX);
			cp.charSpacingY = pf('spacingy', cp.charSpacingY);
			cp.camxoffset = pf('camxoffset', cp.camxoffset);
			cp.camyoffset = pf('camyoffset', cp.camyoffset);
			cp.skewX = pf('skewx', cp.skewX);
			cp.skewY = pf('skewy', cp.skewY);
			cp.alpha = pf('alpha', cp.alpha);
			cp.angle = pf('angle', cp.angle);
			cp.zoomFactor = pf('zoomfactor', cp.zoomFactor);
			if (acc.x.exists('flip') || acc.x.exists('flipX'))
				cp.flipX = (acc.x.exists('flip') && acc.x.get('flip') == 'true') || (acc.x.exists('flipX') && acc.x.get('flipX') == 'true');
			if (acc.x.exists('scale')) {
				var sc = Std.parseFloat(acc.x.get('scale'));
				if (!Math.isNaN(sc)) cp.scale.set(sc, sc);
			}
			if (acc.x.exists('scalex')) { var scx = Std.parseFloat(acc.x.get('scalex')); if (!Math.isNaN(scx)) cp.scale.x = scx; }
			if (acc.x.exists('scaley')) { var scy = Std.parseFloat(acc.x.get('scaley')); if (!Math.isNaN(scy)) cp.scale.y = scy; }
			if (acc.x.exists('scroll')) { var sr = Std.parseFloat(acc.x.get('scroll')); if (!Math.isNaN(sr)) cp.scrollFactor.set(sr, sr); }
			if (acc.x.exists('scrollx')) { var srx = Std.parseFloat(acc.x.get('scrollx')); if (!Math.isNaN(srx)) cp.scrollFactor.x = srx; }
			if (acc.x.exists('scrolly')) { var sry = Std.parseFloat(acc.x.get('scrolly')); if (!Math.isNaN(sry)) cp.scrollFactor.y = sry; }
		}
		characterPoses.set(key, cp);
		return addSpriteToState(cp);
	}

	function loadStage() {
		var xmlPath = CnePaths.xml('stages/' + stageFile);
		if (CneAssets.exists(xmlPath)) {
			stagePath = 'assets/' + xmlPath;
			try {
				var rawXml:String = CneAssets.getText(xmlPath);
				var parsedXml:Xml = null;
				try {
					parsedXml = Xml.parse(rawXml);
				} catch (_:Dynamic) {
					var fixedXml:String = new EReg('("|\')([A-Za-z_][A-Za-z0-9_\\-]*=)', 'g').replace(rawXml, '$1 $2');
					parsedXml = Xml.parse(fixedXml);
				}
				var root = parsedXml.firstElement();
				if (root != null) {
					stageXML = root;
					xml = new Access(root);
					if (xml.has.name) stageName = xml.att.name;
					if (xml.has.zoom) {
						var z = Std.parseFloat(xml.att.zoom);
						if (!Math.isNaN(z) && z > 0.05) defaultZoom = z;
					}
					if (xml.has.startCamPosX) {
						var cx = Std.parseFloat(xml.att.startCamPosX);
						if (!Math.isNaN(cx)) startCamPosX = cx;
					}
					if (xml.has.startCamPosY) {
						var cy = Std.parseFloat(xml.att.startCamPosY);
						if (!Math.isNaN(cy)) startCamPosY = cy;
					}
					var folderPrefix = xml.has.folder ? xml.att.folder.replace('\\', '/') : "";
					if (folderPrefix.length > 0 && !folderPrefix.endsWith('/')) folderPrefix += '/';

					var sprIdx = 0;
					var isLowMem:Bool = (ClientPrefs.data != null && ClientPrefs.data.lowQuality == true);
					function processStageNodes(parentEl:Xml) {
						for (el in parentEl.elements()) {
							var acc = new Access(el);
							switch (el.nodeName) {
								case 'high-memory':
									if (!isLowMem) processStageNodes(el);
								case 'low-memory':
									if (isLowMem) processStageNodes(el);
								case 'sprite' | 'spr' | 'sparrow':
									var sName = acc.has.name ? acc.att.name : ('sprite_' + (sprIdx++));
									var sImg = acc.has.sprite ? (folderPrefix + acc.att.sprite) : sName;
									var sx = acc.has.x ? Std.parseFloat(acc.att.x) : 0.0;
									var sy = acc.has.y ? Std.parseFloat(acc.att.y) : 0.0;
									var spr = new CneSprite(sx, sy, sImg);
									spr.spriteAnimType = acc.has.type ? acc.att.type.toLowerCase().trim() : 'loop';
									CneXMLUtil.applyXMLSpriteProps(spr, acc, sx, sy);
									if (acc.has.interval) {
										var iv = Std.parseInt(acc.att.interval);
										if (iv != null && iv > 0) spr.beatInterval = iv;
									}
									if (acc.has.beatInterval) {
										var biv = Std.parseInt(acc.att.beatInterval);
										if (biv != null && biv > 0) spr.beatInterval = biv;
									}
									CneXMLUtil.applyXMLProperties(spr, acc);
									if (acc.has.updateHitbox && acc.att.updateHitbox == 'true') spr.updateHitbox();
									for (an in acc.nodes.anim) CneXMLUtil.addXMLAnimation(spr, an, an.has.loop && an.att.loop == 'true');
									if (spr.hasAnim('idle')) spr.playAnim('idle');
									stageSprites.set(sName, spr);
									addSpriteToState(spr);
								case 'box' | 'solid':
									var bName = acc.has.name ? acc.att.name : 'solid';
									var bx = acc.has.x ? Std.parseFloat(acc.att.x) : 0.0;
									var by = acc.has.y ? Std.parseFloat(acc.att.y) : 0.0;
									var bw = acc.has.width ? Std.parseInt(acc.att.width) : 100;
									var bh = acc.has.height ? Std.parseInt(acc.att.height) : 100;
									var bCol = acc.has.color ? FlxColor.fromString(acc.att.color) : 0xFFFFFFFF;
									var boxSpr = new CneSprite(bx, by);
									boxSpr.makeGraphic(bw > 0 ? bw : 100, bh > 0 ? bh : 100, bCol != null ? bCol : 0xFFFFFFFF);
									CneXMLUtil.applyXMLSpriteProps(boxSpr, acc, bx, by);
									CneXMLUtil.applyXMLProperties(boxSpr, acc);
									if (acc.has.updateHitbox && acc.att.updateHitbox == 'true') boxSpr.updateHitbox();
									stageSprites.set(bName, boxSpr);
									addSpriteToState(boxSpr);
								case 'dad' | 'opponent':
									addCharPos('dad', acc, 100.0, 100.0, 1.0, false);
								case 'boyfriend' | 'bf' | 'player':
									addCharPos('boyfriend', acc, 770.0, 100.0, 1.0, true);
								case 'girlfriend' | 'gf':
									addCharPos('girlfriend', acc, 400.0, 130.0, 0.95, false);
								case 'character' | 'char':
									if (acc.has.name) addCharPos(acc.att.name, acc, 0.0, 0.0, 1.0, false);
								case 'ratings' | 'combo':
									var sess = CneSession.instance;
									if (sess != null && sess.comboGroup != null && state != null && sess.host == state) {
										var cx = acc.has.x ? Std.parseFloat(acc.att.x) : sess.comboGroup.x;
										var cy = acc.has.y ? Std.parseFloat(acc.att.y) : sess.comboGroup.y;
										sess.comboGroup.setPosition(Math.isNaN(cx) ? sess.comboGroup.x : cx, Math.isNaN(cy) ? sess.comboGroup.y : cy);
										if ((acc.has.x || acc.has.y) && sess.camGame != null)
											sess.comboGroup.cameras = [sess.camGame];
										state.add(sess.comboGroup);
									}
							}
						}
					}
					processStageNodes(root);
					if (!characterPoses.exists('girlfriend')) addCharPos('girlfriend', null, 400.0, 130.0, 0.95, false);
					if (!characterPoses.exists('dad')) addCharPos('dad', null, 100.0, 100.0, 1.0, false);
					if (!characterPoses.exists('boyfriend')) addCharPos('boyfriend', null, 770.0, 100.0, 1.0, true);
					return;
				}
			} catch (e:Dynamic) {
				trace('[CneStage] Error parsing XML stage ' + stageFile + ': ' + e);
			}
		}

		// Psych JSON stage fallback
		var jsonPath = CnePaths.json('stages/' + stageFile);
		if (CneAssets.exists(jsonPath)) {
			try {
				var d:Dynamic = Json.parse(CneAssets.getText(jsonPath));
				if (d != null) {
					if (d.defaultZoom != null) defaultZoom = d.defaultZoom * 1.0;
					if (Std.isOfType(d.girlfriend, Array) && d.girlfriend.length >= 2)
						addCharPos('girlfriend', null, d.girlfriend[0] * 1.0, d.girlfriend[1] * 1.0, 0.95, false);
					if (Std.isOfType(d.opponent, Array) && d.opponent.length >= 2)
						addCharPos('dad', null, d.opponent[0] * 1.0, d.opponent[1] * 1.0, 1.0, false);
					if (Std.isOfType(d.boyfriend, Array) && d.boyfriend.length >= 2)
						addCharPos('boyfriend', null, d.boyfriend[0] * 1.0, d.boyfriend[1] * 1.0, 1.0, true);
				}
			} catch (_:Dynamic) {}
		}

		if (!characterPoses.exists('girlfriend')) addCharPos('girlfriend', null, 400.0, 130.0, 0.95, false);
		if (!characterPoses.exists('dad')) addCharPos('dad', null, 100.0, 100.0, 1.0, false);
		if (!characterPoses.exists('boyfriend')) addCharPos('boyfriend', null, 770.0, 100.0, 1.0, true);
	}

	public function getSprite(name:String):FlxSprite return stageSprites.get(name);

	public inline function isCharFlipped(posName:String, def:Bool = false):Bool
		return characterPoses.exists(posName) ? characterPoses.get(posName).flipX : def;

	public function applyCharStuff(char:CneCharacter, posName:String, ?id:Float = 0.0, ?posNameFirst:Bool = false) {
		if (char == null) return;
		var lookupChar:String = (char.onlineVirtualCharacter != null && char.onlineVirtualCharacter.length > 0) ? char.onlineVirtualCharacter : char.curCharacter;
		var charPos:CneStageCharPos = posNameFirst
			? (characterPoses.exists(posName) ? characterPoses.get(posName) : characterPoses.get(lookupChar))
			: (characterPoses.exists(lookupChar) ? characterPoses.get(lookupChar) : characterPoses.get(posName));
		if (charPos != null) {
			if (char.onlineSkinLocked && char.onlineSkinDelegate != null) {
				// Re-align locked skin cleanly from a fresh virtual character at the new stage pose (never double-multiply!)
				if (char.onlineVirtualCharacter != null && char.onlineVirtualCharacter.length > 0) {
					var virt = new CneCharacter(0, 0, char.onlineVirtualCharacter, char.isPlayer);
					charPos.prepareCharacter(virt, id);
					virt.dance(true);
					char.realignToVirtualCharacter(virt, charPos.scale.y, posName, this);
					virt.destroy();
				} else {
					char.setPosition(charPos.x + (id * charPos.charSpacingX), charPos.y + (id * charPos.charSpacingY));
					char.scrollFactor.set(charPos.scrollFactor.x, charPos.scrollFactor.y);
					char.syncOnlineSkinDelegate();
				}
			} else {
				charPos.prepareCharacter(char, id);
			}
			if (state != null) {
				var idx:Int = state.members.indexOf(charPos);
				if (idx >= 0) {
					if (char.onlineSkinLocked) {
						var oldIdx:Int = state.members.indexOf(char);
						if (oldIdx >= 0) {
							state.remove(char, true);
							if (oldIdx < idx) idx--;
						}
					}
					if (idx >= state.members.length) state.add(char);
					else state.insert(idx, char);
				} else if (!char.onlineSkinLocked || state.members.indexOf(char) < 0) {
					state.add(char);
				}
			}
		} else if (state != null) {
			state.add(char);
		}
	}

	public function applyCharPos(char:CneCharacter, posKey:String, ?index:Int = 0) {
		applyCharStuff(char, posKey, index, true);
	}

	public function addScript(session:CneSession) {
		if (session == null || session.scripts == null) return;
		var sp = CnePaths.script('data/stages/' + stageFile);
		if (CneAssets.exists(sp)) {
			stageScript = new CneHScript(sp);
			stageScript.setParent(session);
			session.scripts.add(stageScript);
		}
	}

	override public function destroy() {
		if (ratingsOffset != null) { ratingsOffset.put(); ratingsOffset = null; }
		stageSprites.clear();
		characterPoses.clear();
		stageXML = null;
		state = null;
		super.destroy();
	}
}

// CneSession (Executes Codename engine gameplay inside states.PlayState)

@:access(states.PlayState)
@:access(flixel.FlxCamera)
class CneSession {
	public static var instance:CneSession = null;

	public var host:states.PlayState;
	public var SONG:CneChartData;
	public var difficulty:String = "normal";
	public var variation:String = null;
	public var curSong:String = "";
	public var curStage(get, set):String;
	@:keep function get_curStage():String return states.PlayState.curStage;
	@:keep function set_curStage(v:String):String return states.PlayState.curStage = (v != null ? v : '');

	public var stage:CneStage = null;
	public var scripts:CneScriptPack = null;
	public var strumLines:FlxTypedGroup<CneStrumLine> = new FlxTypedGroup<CneStrumLine>();
	public var laneUnderlay:backend.LaneUnderlay = null;
	public var dadStrums(get, never):CneStrumLine;
	public var playerStrums(get, never):CneStrumLine;
	public var cpuStrums(get, never):CneStrumLine;
	public var player(get, never):CneStrumLine;
	public var cpu(get, never):CneStrumLine;
	@:keep function get_dadStrums():CneStrumLine return getStrumLineByRole(OPPONENT);
	@:keep function get_cpuStrums():CneStrumLine return getStrumLineByRole(OPPONENT);
	@:keep function get_playerStrums():CneStrumLine return getStrumLineByRole(PLAYER);
	@:keep function get_player():CneStrumLine return getStrumLineByRole(PLAYER);
	@:keep function get_cpu():CneStrumLine return getStrumLineByRole(OPPONENT);

	private var _dad:CneCharacter = null;
	private var _boyfriend:CneCharacter = null;
	private var _gf:CneCharacter = null;
	public var dad(get, set):CneCharacter;
	public var boyfriend(get, set):CneCharacter;
	public var bf(get, set):CneCharacter;
	public var gf(get, set):CneCharacter;

	function getDynamicRoleChar(role:Int, fallback:CneCharacter):CneCharacter {
		if (strumLines != null && strumLines.members != null) {
			for (sl in strumLines.members) {
				if (sl != null && sl.data != null && sl.data.type == role && sl.characters != null && sl.characters.length > 0 && sl.characters[0] != null)
					return sl.characters[0];
			}
		}
		return fallback;
	}

	function setDynamicRoleChar(role:Int, v:CneCharacter):CneCharacter {
		if (strumLines != null && strumLines.members != null) {
			for (sl in strumLines.members) {
				if (sl != null && sl.data != null && sl.data.type == role) {
					if (sl.characters == null) sl.characters = [v];
					else if (sl.characters.length > 0) sl.characters[0] = v;
					else sl.characters.push(v);
					break;
				}
			}
		}
		return v;
	}

	@:keep function get_dad():CneCharacter return getDynamicRoleChar(OPPONENT, _dad);
	@:keep function set_dad(v:CneCharacter):CneCharacter { var r = setDynamicRoleChar(OPPONENT, v); _dad = r; return r; }
	@:keep function get_boyfriend():CneCharacter return getDynamicRoleChar(PLAYER, _boyfriend);
	@:keep function set_boyfriend(v:CneCharacter):CneCharacter { var r = setDynamicRoleChar(PLAYER, v); _boyfriend = r; return r; }
	@:keep function get_bf():CneCharacter return boyfriend;
	@:keep function set_bf(v:CneCharacter):CneCharacter return boyfriend = v;
	@:keep function get_gf():CneCharacter return getDynamicRoleChar(ADDITIONAL, _gf);
	@:keep function set_gf(v:CneCharacter):CneCharacter { var r = setDynamicRoleChar(ADDITIONAL, v); _gf = r; return r; }

	public var camGame(get, never):CneCamera;
	public var camHUD(get, never):CneHudCamera;
	public var camOther(get, never):CneHudCamera;
	@:keep function get_camGame():CneCamera return cast host.camGame;
	@:keep function get_camHUD():CneHudCamera return cast host.camHUD;
	@:keep function get_camOther():CneHudCamera return cast host.camOther;

	public var camFollow:FlxObject = null;
	public var camFollowPos:FlxObject = null;
	public var cameraFocusOffset:FlxPoint = FlxPoint.get(0, 0);
	public var eventsTween:Map<String, FlxTween> = new Map();
	public var defaultCamZoom:Float = 1.05;
	public var defaultHudZoom:Float = 1.0;
	public var maxCamZoom:Float = 1.35;
	public var camZooming:Bool = true;
	public var camZoomingInterval:Int = 4;
	public var camZoomingOffset:Int = 0;
	public var camZoomingStrength:Float = 1.0;
	public var camZoomingMult:Float = 1.0;
	public var camGameZoomMult:Float = 1.0;
	public var camHUDZoomMult:Float = 1.0;
	public var camBopIntensity:Float = 1.0;
	public var camZoomLerp:Float = 0.05;
	public var useCamZoomMult:Bool = false;
	public var curCameraTarget:Int = 0;
	var _savedWorldBounds:FlxRect = null;

	public var health:Float = 1.0;
	public var maxHealth:Float = 2.0;
	public var minHealth:Float = 0.0;
	public var healthBarBG:CneSprite = null;
	public var healthBar:CneHealthBar = null;
	public var iconP1:CneHealthIcon = null;
	public var iconP2:CneHealthIcon = null;
	public var iconArray:Array<CneHealthIcon> = [];

	public var scoreTxt:CneText = null;
	public var missesTxt:CneText = null;
	public var accuracyTxt:CneText = null;
	public var comboGroup:CneComboGroup = null;
	public var splashHandler:CneSplashHandler = null;

	public var inst:FlxSound = null;
	public var vocals:FlxSound = null;
	public var events:Array<CneChartEvent> = [];
	public var ratingManager:CneRatingManager = new CneRatingManager();
	public var curRating:CneComboRating = new CneComboRating("[N/A]", 0.0, 0xFF888888);
	public var comboRatings:Array<CneComboRating> = [
		new CneComboRating("F", 0.0, 0xFFFF4444),
		new CneComboRating("E", 0.5, 0xFFFF8844),
		new CneComboRating("D", 0.7, 0xFFFFAA44),
		new CneComboRating("C", 0.8, 0xFFFFFF44),
		new CneComboRating("B", 0.85, 0xFFAAFF44),
		new CneComboRating("A", 0.9, 0xFF88FF44),
		new CneComboRating("S", 0.95, 0xFF44FFFF),
		new CneComboRating("S++", 1.0, 0xFF44FFFF)
	];
	var _defaultNAComboRating:CneComboRating = new CneComboRating("[N/A]", 0.0, 0xFF888888);
	var _accFormat:flixel.text.FlxText.FlxTextFormat = null;
	public var hitWindow:Int = 180;

	public var combo:Int = 0;
	public var maxCombo:Int = 0;
	public var songScore:Int = 0;
	public var misses:Int = 0;
	public var accuracy(get, never):Float;
	@:keep function get_accuracy():Float return (totalNotesPlayed > 0) ? (accuracySum / totalNotesPlayed) : 1.0;
	public var sicks:Int = 0;
	public var goods:Int = 0;
	public var bads:Int = 0;
	public var shits:Int = 0;
	public var accuracySum:Float = 0.0;
	public var totalNotesPlayed:Int = 0;

	public var opponentMode:Bool = false;
	public var coopMode:Bool = false;
	public static var daPixelZoom:Float = 6.0;
	public var downscroll:Bool = false;
	public var botplay:Bool = false;
	public var practiceMode:Bool = false;
	inline function isBotplay():Bool return botplay || (host != null && host.cpuControlled);
	public var scrollSpeed:Float = 2.0;
	public var songLength:Float = 0.0;

	public var startedCountdown:Bool = false;
	public var startingSong:Bool = true;
	public var endingSong:Bool = false;
	var _prePortCompCanon:String = null;
	var _prePortCompHash:String = null;
	public var paused:Bool = false;
	public var canPause:Bool = true;
	public var generatedMusic:Bool = false;
	public var validScore:Bool = true;

	public var curStep(get, never):Int;
	public var curBeat(get, never):Int;
	public var curMeasure(get, never):Int;
	public var curStepFloat(get, never):Float;
	public var curBeatFloat(get, never):Float;
	public var curMeasureFloat(get, never):Float;
	public var curDecStep(get, never):Float;
	public var curDecBeat(get, never):Float;
	public var curDecMeasure(get, never):Float;
	public var members(get, never):Array<flixel.FlxBasic>;
	public var graphicCache:Dynamic = {
		cache: function(path:Dynamic):Dynamic {
			if (path == null) return null;
			var bmp:Dynamic = null;
			try { bmp = CneAssets.getBitmapData(Std.string(path)); } catch (_:Dynamic) { bmp = null; }
			return bmp;
		}
	};
	@:keep function get_curStep():Int return CneConductor.curStep;
	@:keep function get_curBeat():Int return CneConductor.curBeat;
	@:keep function get_curMeasure():Int return CneConductor.curMeasure;
	@:keep function get_curStepFloat():Float return CneConductor.curStepFloat;
	@:keep function get_curBeatFloat():Float return CneConductor.curBeatFloat;
	@:keep function get_curMeasureFloat():Float return CneConductor.curMeasureFloat;
	@:keep function get_curDecStep():Float return CneConductor.curStepFloat;
	@:keep function get_curDecBeat():Float return CneConductor.curBeatFloat;
	@:keep function get_curDecMeasure():Float return CneConductor.curMeasureFloat;
	@:keep function get_members():Array<flixel.FlxBasic> return host != null ? host.members : [];

	var _onlineLockedBfChar:CneCharacter = null;
	var _onlineLockedDadChar:CneCharacter = null;
	var _onlineLockedBfStrumLine:CneStrumLine = null;
	var _onlineLockedDadStrumLine:CneStrumLine = null;
	var _hiddenSwappedChars:Array<CneCharacter> = [];
	var _onlinePrimaryOppLine:CneStrumLine = null;
	var _onlinePrimaryPlrLine:CneStrumLine = null;
	var _onlinePlayerChars:Map<String, CneCharacter> = new Map();
	var _onlineExtraChars:Map<String, CneCharacter> = new Map();
	var _onlineExtraCharCache:Map<String, Map<String, CneCharacter>> = new Map();
	var _onlineExtraMeta:Map<String, {bfSide:Bool, shiftX:Float, dragY:Float, posKey:String, lastRef:CneCharacter, lastCharName:String, lastRefColor:Int}> = new Map();
	var _onlineExtraMetaCount:Int = 0;
	var _onlineRemoteCombos:Map<String, Int> = new Map();
	var _onlineRemoteComboGroup:FlxTypedGroup<CneSprite> = null;
	var _onlineRemoteNameGroup:FlxTypedGroup<CneText> = null;
	var _onlineRemotePopupOwners:Map<flixel.FlxBasic, String> = new Map();
	public var vsliceHoldCovers:FlxTypedGroup<CneHoldCover> = null;
	var _activeHoldCovers:Map<CneStrum, CneHoldCover> = new Map();
	var _replayHeldLanes:Array<Bool> = [];
	var _replayPendingRelease:Array<Bool> = [];
	var _uiGraphicCache:Map<String, FlxGraphic> = new Map();
	var _staleHoldStrums:Array<CneStrum> = [];
	var _midScrollAutoCam:FlxCamera = null;
	var _midScrollBaseCamX:Float = 0.0;
	var _midScrollBaseScrollOffset:Float = 0.0;
	var _midScrollPlayerShiftX:Map<CneStrumLine, {delta:Float, origRatio:Float}> = new Map();
	#if mobile
	var _autoSpaceBg:FlxSprite = null;
	var _autoSpaceTxt:FlxText = null;
	var _autoSpaceHeld:Bool = false;
	var _autoSpaceX:Float = 0.0;
	var _autoSpaceY:Float = 0.0;
	var _autoSpaceW:Float = 128.0;
	var _autoSpaceH:Float = 56.0;
	var _activeTouchLanes:Array<Int> = null;
	var _activeTouchLaneSig:String = '';
	var _activeTouchVisMask:Int = -1;
	var _activeTouchKc:Int = -1;
	var _activeTouchCustom:Bool = false;
	#end
	var keyCount:Int = 4;
	public var portedKeyCount:Int = 0;
	var isMultiKeySong:Bool = false;
	var songKeyBinds:Array<Array<Int>> = [];
	var _prevKeyBinds:Array<Array<Int>> = [];
	var _keyChangeGraceUntil:Float = -1.0;
	var _keyChangeGraceMaxNoteTime:Float = -1.0;
	var touchHoldStates:Array<Bool> = [];
	var touchJustPressedStates:Array<Bool> = [];
	var touchJustReleasedStates:Array<Bool> = [];
	var countdownTimer:FlxTimer = null;
	var swagCounter:Int = 0;
	public var introLength:Int = 5;
	public var introSprites:Array<String> = [null, 'game/ready', 'game/set', 'game/go'];
	public var introSounds:Array<String> = ['intro3', 'intro2', 'intro1', 'introGo'];
	public var isDestroyed:Bool = false;
	var onlineWaitingStart:Bool = false;
	var onlineReadySent:Bool = false;
	var onlineLastClockSyncMs:Float = 0.0;
	var _onlineTargetStartLocalMs:Float = 0.0;
	var _onlineEndedSent:Bool = false;
	var _onlineWaitEndElapsed:Float = 0.0;
	var _onlineWaitLastSec:Int = -1;
	var _onlineVoicePanIds:Array<String> = [];
	var _onlineVoicePanSides:Array<Bool> = [];
	var _onlineVoiceDuckHold:Float = 0.0;
	var _onlineVoiceDuckMult:Float = 1.0;
	var _onlineVoiceDuckBaseVol:Float = 1.0;
	var _onlineVoiceDuckLastApplied:Float = -1.0;
	var _onlineStrumsLocked:Bool = false;
	var _onlineLockAnimT:Float = 0.0;
	var _onlineModchartBadTimer:Float = 0.0;
	var _onlineCanonicalCapturedPost:Bool = false;
	var _onlineCanonicalStrums:Map<CneStrum, {x:Float, y:Float, scaleX:Float, scaleY:Float, w:Float, h:Float, alpha:Float, isLocal:Bool, sl:CneStrumLine}> = new Map();
	var _onlineLockStarts:Map<CneStrum, {x:Float, y:Float, angle:Float, scaleX:Float, scaleY:Float, alpha:Float}> = new Map();
	var _onlineHudStartX:Float = 0.0;
	var _onlineHudStartY:Float = 0.0;
	var _onlineHudStartAngle:Float = 0.0;
	var _onlineHudStartAlpha:Float = 1.0;
	var _onlineFairPlayToastBg:FlxSprite = null;
	var _onlineFairPlayToastOrb:FlxSprite = null;
	var _onlineFairPlayToastTxt:FlxText = null;
	var _onlineFairPlayToastSubTxt:FlxText = null;

	public inline function isOnlineModchartLocked():Bool {
		return online.OnlineManager.isInMatch() && (_onlineStrumsLocked || online.OnlineManager.isModchartsDisabled());
	}

	public inline function isNotesOnlyMode():Bool {
		return (ClientPrefs.data != null && ClientPrefs.data.notesOnly)
			|| (online.OnlineManager.isInMatch() && online.OnlineManager.isNotesOnlyMode());
	}

	static function isNotesOnlyAllowedCodenameScript(path:String):Bool {
		if (path == null) return false;
		var low = path.toLowerCase();
		if (online.OnlineManager.isModchartsDisabled() && low.indexOf('modchart') >= 0) return false;
		return low.indexOf('multikey') >= 0 || low.indexOf('modchart') >= 0 || low.indexOf('mechanics') >= 0;
	}

	function enforceSingleLockedSkin(locked:CneCharacter, sl:CneStrumLine, posKey:String) {
		if (locked == null || sl == null) return;
		if (sl.characters != null && sl.characters.length > 0 && sl.characters[0] != locked) {
			var swapped = sl.characters[0];
			var swapIdx:Int = -1;
			if (swapped != null && swapped != locked) {
				var stScY:Float = 1.0;
				if (stage != null) {
					var cp = stage.characterPoses.exists(swapped.curCharacter) ? stage.characterPoses.get(swapped.curCharacter) : stage.characterPoses.get(posKey);
					if (cp != null && Math.abs(cp.scale.y) > 0.05) stScY = cp.scale.y;
				}
				if (swapped.curCharacter != null && swapped.curCharacter.length > 0)
					locked.onlineVirtualCharacter = swapped.curCharacter;
				locked.realignToVirtualCharacter(swapped, stScY, posKey, stage);
				swapped.visible = false;
				swapped.active = false;
				if (!_hiddenSwappedChars.contains(swapped)) _hiddenSwappedChars.push(swapped);
				if (host != null) {
					swapIdx = host.members.indexOf(swapped);
					host.remove(swapped, true);
				}
			}
			sl.characters[0] = locked;
			if (host != null) {
				if (swapIdx >= 0) {
					var oldLockedIdx:Int = host.members.indexOf(locked);
					if (oldLockedIdx >= 0) {
						host.remove(locked, true);
						if (oldLockedIdx < swapIdx) swapIdx--;
					}
					if (swapIdx >= host.members.length) host.add(locked);
					else host.insert(swapIdx, locked);
				} else if (host.members.indexOf(locked) < 0) {
					host.add(locked);
				}
			}
		} else if (host != null && host.members.indexOf(locked) < 0) {
			host.add(locked);
		}
	}

	inline function enforceOnlineLockedSkins() {
		if (_onlineLockedBfChar != null) {
			enforceSingleLockedSkin(_onlineLockedBfChar, _onlineLockedBfStrumLine, 'boyfriend');
			if (boyfriend != _onlineLockedBfChar) boyfriend = _onlineLockedBfChar;
		}
		if (_onlineLockedDadChar != null) {
			enforceSingleLockedSkin(_onlineLockedDadChar, _onlineLockedDadStrumLine, 'dad');
			if (dad != _onlineLockedDadChar) dad = _onlineLockedDadChar;
		}
		if (_hiddenSwappedChars.length > 0) {
			for (hc in _hiddenSwappedChars) {
				if (hc == null) continue;
				if (hc.visible) {
					hc.visible = false;
					if (host != null && host.members.indexOf(hc) >= 0) host.remove(hc, true);
				}
				if (hc.active) hc.active = false;
			}
		}
	}

	var _rateScaledManagers:Bool = false;

	inline function restoreGlobalManagers() {
		if (_rateScaledManagers) {
			if (FlxTween.globalManager != null) FlxTween.globalManager.active = true;
			if (FlxTimer.globalManager != null) FlxTimer.globalManager.active = true;
			_rateScaledManagers = false;
		}
	}

	function onPreUpdateRateScale() {
		if (isDestroyed || host == null || FlxG.state != host || paused || startingSong || endingSong || host.subState != null) {
			restoreGlobalManagers();
			return;
		}
		var rate:Float = getActivePlaybackRate();
		if (Math.abs(rate - 1.0) > 0.001) {
			if (FlxTween.globalManager != null) FlxTween.globalManager.active = false;
			if (FlxTimer.globalManager != null) FlxTimer.globalManager.active = false;
			_rateScaledManagers = true;
		} else {
			restoreGlobalManagers();
		}
	}

	public function new(host:states.PlayState) {
		this.host = host;
		instance = this;
		FlxG.signals.preUpdate.add(onPreUpdateRateScale);
		FlxG.signals.preStateSwitch.add(restoreGlobalManagers);
	}

	public function syncKeyCount(newKeys:Int) {
		if (portedKeyCount > 0) newKeys = portedKeyCount;
		var clamped:Int = CneMultiKey.clampKeyCount(newKeys);
		if (clamped != 4) isMultiKeySong = true;
		if (clamped == keyCount && songKeyBinds.length == clamped) return;
		if (songKeyBinds.length > 0 && CneConductor.songPosition > 100.0) {
			_prevKeyBinds = songKeyBinds.copy();
			_keyChangeGraceUntil = CneConductor.songPosition + 260.0;
			_keyChangeGraceMaxNoteTime = CneConductor.songPosition + 25.0;
		}
		keyCount = clamped;
		songKeyBinds = CneMultiKey.getDefaultKeysForCount(keyCount, isMultiKeySong);
		var hb = mobile.TouchHitbox.current;
		var nextHold:Array<Bool> = [];
		for (i in 0...keyCount) {
			var pr = false;
			var binds = (i < songKeyBinds.length) ? songKeyBinds[i] : [];
			for (fk in binds) {
				if (fk > 0 && FlxG.keys.checkStatus(fk, PRESSED)) { pr = true; break; }
			}
			if (!pr && hb != null && i < 20) {
				var touchSlot = CneControlsProxy.getTouchSlotForLane(keyCount, i);
				var act = (keyCount <= 9) ? ManiaUtil.getKeysArray(keyCount - 1)[touchSlot] : ('codename_lane_' + touchSlot);
				if (hb.isPressed(act)) pr = true;
			}
			nextHold.push(pr);
		}
		touchHoldStates = nextHold;
		touchJustPressedStates = [for (_ in 0...keyCount) false];
		touchJustReleasedStates = [for (_ in 0...keyCount) false];
		if (hb != null && (keyCount != 4 || hb.codenameKeyCount > 0) && hb.codenameKeyCount != keyCount)
			CneMultiKey.syncTouchHitbox(keyCount);
	}

	public function init() {
		CneSession.daPixelZoom = CneFlags.PIXEL_ART_SCALE;
		this.SONG = CNECompact.pendingChart;
		this.difficulty = CNECompact.difficulty;
		this.variation = CNECompact.variation;
		this.curSong = (SONG != null && SONG.meta != null) ? SONG.meta.name : '';
		this.opponentMode = CNECompact.opponentMode;
		if (host != null && @:privateAccess host._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null) {
			this.opponentMode = (online.competitive.CompetitiveReplay.activeReplayData.opponent_mode == true);
		}
		backend.DebugTrace.code('CNE:INIT', curSong + ' diff=' + difficulty);
		this.coopMode = CNECompact.coopMode;
		this.downscroll = CneOptions.downscroll;
		this.botplay = (ClientPrefs.getGameplaySetting('botplay') == true) || (host != null && host.cpuControlled);
		this.practiceMode = (ClientPrefs.getGameplaySetting('practice') == true);
		this.scrollSpeed = (SONG != null && SONG.scrollSpeed > 0) ? SONG.scrollSpeed : 2.0;

		if (online.OnlineManager.isInMatch()) {
			opponentMode = !online.OnlineManager.playsAsBF();
			coopMode = false;
			botplay = false;
		}

		CNECompact.ensureModMounted(CNECompact.activeMod);
		CnePaths.init();
		CneFlags.reset();
		CneFlags.loadFromData();
		CneDiscordUtil.reloadJsonData();
		CneControlsProxy.loadFromConfig();
		health = CneFlags.DEFAULT_HEALTH;
		maxHealth = CneFlags.MAX_HEALTH;
		minHealth = CneFlags.MIN_HEALTH;
		defaultHudZoom = CneFlags.DEFAULT_HUD_ZOOM;
		camBopIntensity = CneFlags.DEFAULT_BOP_INTENSITY;
		camZoomLerp = CneFlags.DEFAULT_ZOOM_LERP;

		if (_savedWorldBounds == null && FlxG.worldBounds != null) {
			_savedWorldBounds = FlxRect.get(FlxG.worldBounds.x, FlxG.worldBounds.y, FlxG.worldBounds.width, FlxG.worldBounds.height);
		}
		if (FlxG.worldBounds != null)
			FlxG.worldBounds.set(-2000, -2000, 6000, 6000);

		CneConductor.reset();
		CneConductor.mapBPMChanges(SONG);
		if (host.camHUD != null && Std.isOfType(host.camHUD, CneHudCamera))
			cast(host.camHUD, CneHudCamera).downscroll = this.downscroll;

		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		CneScriptTimer.stopAll();
		CneConductor.songPosition = -CneConductor.crochet * 5;

		// run GlobalScript & mod scripted classes first so save defaults exist before stage/song scripts
		CneGlobalScript.init();
		CneGlobalScript.call('preStateCreate', []);

		comboGroup = new CneComboGroup(FlxG.width * 0.55, (FlxG.height * 0.5) - 60);
		if (camHUD != null) comboGroup.cameras = [camHUD];
		else if (camGame != null) comboGroup.cameras = [camGame];
		if (isNotesOnlyMode()) comboGroup.visible = false;

		var stageName = (SONG != null && SONG.stage != null) ? SONG.stage : "stage";
		states.PlayState.curStage = stageName;
		stage = new CneStage(stageName, isNotesOnlyMode() ? null : host);
		defaultCamZoom = stage.defaultZoom;
		if (camGame != null) {
			camGame.zoom = defaultCamZoom;
			if (isNotesOnlyMode()) camGame.visible = false;
		}

		// build characters & StrumLine shells (notes/strums generate after scripts load)
		keyCount = CneMultiKey.resolveSongKeyCount(SONG);
		try {
			var preCanonObj = CNECompact.toCanonicalSwagSong(SONG);
			if (preCanonObj != null) {
				var preH = online.competitive.ChartHasher.hashChart(preCanonObj, keyCount, 0, true);
				_prePortCompCanon = preH.canonical;
				_prePortCompHash = preH.hash;
			}
		} catch (_:Dynamic) {}
		portedKeyCount = 0;
		var cWatchingRep:Bool = (host != null && @:privateAccess host._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null);
		var wantPortKeys:Int = if (cWatchingRep) {
			var rData:Dynamic = online.competitive.CompetitiveReplay.activeReplayData;
			var rawPk:Dynamic = (rData.portkeys != null) ? rData.portkeys
				: ((rData.gameplay_modifiers != null && rData.gameplay_modifiers.portkeys != null) ? rData.gameplay_modifiers.portkeys : 'Off');
			var pkStr:String = Std.string(rawPk).trim().toLowerCase();
			if (pkStr.endsWith('k')) pkStr = pkStr.substr(0, pkStr.length - 1);
			var pkVal:Null<Int> = (pkStr.length > 0 && pkStr != 'off' && pkStr != '0') ? Std.parseInt(pkStr) : null;
			(pkVal != null && pkVal >= 1 && pkVal <= 9) ? pkVal : 0;
		} else if (online.OnlineManager.isInMatch()) {
			online.OnlineManager.matchPortKeys;
		} else {
			(!states.PlayState.chartingMode ? backend.ManiaUtil.getConfiguredPortKeys() : 0);
		}
		if (SONG != null && SONG.strumLines != null && wantPortKeys >= 1 && wantPortKeys <= 9) {
			var anyPorted = false;
			var newStrumLines:Array<CneChartStrumLine> = [];
			for (slIdx in 0...SONG.strumLines.length) {
				var rawSl = SONG.strumLines[slIdx];
				if (rawSl == null) { newStrumLines.push(rawSl); continue; }
				var copySl:CneChartStrumLine = Reflect.copy(rawSl);
				var slEvents = CneMultiKey.buildKeyCountTimeline(SONG, slIdx);
				var slFallbackKc:Int = (rawSl.keyCount != null && rawSl.keyCount > 0) ? CneMultiKey.clampKeyCount(rawSl.keyCount) : keyCount;
				if (slEvents.length == 0 && (rawSl.keyCount == null || rawSl.keyCount <= 0) && rawSl.notes != null) {
					for (rn in rawSl.notes) {
						if (rn != null && rn.id >= slFallbackKc && rn.id < CneMultiKey.MAX_KEYS)
							slFallbackKc = rn.id + 1;
					}
				}
				var hasOtherKc = (slFallbackKc != wantPortKeys);
				if (!hasOtherKc && slEvents.length > 0) {
					for (ev in slEvents) if (ev.kc != wantPortKeys) { hasOtherKc = true; break; }
				}
				if (rawSl.notes != null && rawSl.notes.length > 0 && hasOtherKc) {
					var isPlrSl = (rawSl.type == 1);
					var dummySec:backend.Song.SwagSection = { sectionNotes: [], sectionBeats: 4, mustHitSection: isPlrSl };
					var sortedNotes:Array<CneChartNote> = rawSl.notes.copy();
					sortedNotes.sort(function(a, b) {
						if (a == null && b == null) return 0;
						if (a == null) return 1;
						if (b == null) return -1;
						if (Math.abs(a.time - b.time) > 0.5) return (a.time < b.time) ? -1 : 1;
						return a.id - b.id;
					});
					// Partition notes by active key-count segment so mid-song 8K<->4K switches
					// port every segment across all targetKeys lanes instead of folding or shrinking.
					var segKc:Int = -1;
					var segEntries:Array<{sec:backend.Song.SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}> = [];
					var portedNotes:Array<CneChartNote> = [];
					inline function flushPortSegment() {
						if (segEntries.length == 0 || segKc <= 0) return;
						if (segKc != wantPortKeys) {
							ManiaUtil.portSideStreamToKeys(segEntries, isPlrSl, segKc, wantPortKeys);
						}
						for (ent in segEntries) {
							if (ent.drop) continue;
							var rawOutCol:Int = Std.int(ent.raw[1]);
							var outLane:Int = ((rawOutCol % wantPortKeys) + wantPortKeys) % wantPortKeys;
							var outType:Int = (ent.raw.length > 3 && ent.raw[3] != null) ? Std.int(ent.raw[3]) : 0;
							portedNotes.push({time: ent.time, id: outLane, type: outType, sLen: ent.sus});
						}
						segEntries = [];
					}
					for (rn in sortedNotes) {
						if (rn == null || rn.id < 0) continue;
						var activeKc:Int = CneMultiKey.getKeyCountAtTime(slEvents, rn.time, slFallbackKc);
						if (segKc >= 0 && activeKc != segKc) flushPortSegment();
						segKc = activeKc;
						var srcLane:Int = (activeKc > 0) ? (((rn.id % activeKc) + activeKc) % activeKc) : rn.id;
						segEntries.push({sec: dummySec, raw: [rn.time, srcLane, rn.sLen, rn.type], time: rn.time, srcLane: srcLane, sus: rn.sLen, drop: false});
					}
					flushPortSegment();
					portedNotes.sort(function(a, b) {
						if (Math.abs(a.time - b.time) > 0.5) return (a.time < b.time) ? -1 : 1;
						return a.id - b.id;
					});
					copySl.notes = portedNotes;
					copySl.keyCount = wantPortKeys;
					anyPorted = true;
				}
				newStrumLines.push(copySl);
			}
			if (anyPorted) {
				var songCopy:CneChartData = Reflect.copy(SONG);
				songCopy.strumLines = newStrumLines;
				SONG = songCopy;
				portedKeyCount = wantPortKeys;
				keyCount = wantPortKeys;
			}
		}
		isMultiKeySong = (keyCount != 4);
		songKeyBinds = CneMultiKey.getDefaultKeysForCount(keyCount, isMultiKeySong);
		touchHoldStates = [for (_ in 0...keyCount) false];
		touchJustPressedStates = [for (_ in 0...keyCount) false];
		touchJustReleasedStates = [for (_ in 0...keyCount) false];
		if (mobile.TouchHitbox.current != null) {
			var localInitKc:Int = (portedKeyCount > 0) ? portedKeyCount : 4;
			if (portedKeyCount <= 0 && SONG != null && SONG.strumLines != null) {
				var targetRole:Int = opponentMode ? OPPONENT : PLAYER;
				var pickSl:CneChartStrumLine = null;
				var fallbackSl:CneChartStrumLine = null;
				for (rawSl in SONG.strumLines) {
					if (rawSl == null || rawSl.type != targetRole) continue;
					if (fallbackSl == null) fallbackSl = rawSl;
					if (pickSl == null && rawSl.visible != false) pickSl = rawSl;
				}
				if (pickSl == null) pickSl = fallbackSl;
				if (pickSl != null) {
					if (pickSl.keyCount != null && pickSl.keyCount > 0) {
						localInitKc = CneMultiKey.clampKeyCount(pickSl.keyCount);
					} else {
						var infKc:Int = 4;
						if (pickSl.notes != null) {
							for (rn in pickSl.notes) {
								if (rn != null && rn.id >= infKc && rn.id < CneMultiKey.MAX_KEYS)
									infKc = rn.id + 1;
							}
						}
						localInitKc = CneMultiKey.clampKeyCount(infKc);
					}
				}
			}
			if (localInitKc != 4)
				CneMultiKey.syncTouchHitbox(localInitKc);
		}

		setupStrumLinesAndCharacters(false);
		if (!isNotesOnlyMode() && host.members.indexOf(comboGroup) < 0) add(comboGroup);

		// pre-create script pack before initial moveCamera(0, true) so scripts/events never deref null
		scripts = new CneScriptPack('PlayState');
		scripts.parent = this;

		// camera follow
		camFollow = new FlxObject(0, 0, 2, 2);
		camFollowPos = new FlxObject(0, 0, 2, 2);
		add(camFollow);
		add(camFollowPos);
		if (stage != null && (stage.startCamPosX != null || stage.startCamPosY != null)) {
			// Match CNE Stage.loadXml: seed camFollow from startCamPos without locking curCameraTarget = -1
			if (stage.startCamPosX != null) camFollow.x = stage.startCamPosX;
			if (stage.startCamPosY != null) camFollow.y = stage.startCamPosY;
		} else {
			moveCamera(0, true);
		}
		camFollowPos.setPosition(camFollow.x, camFollow.y);
		if (camGame != null) {
			camGame.follow(camFollow, LOCKON, 0.04);
			camGame.focusOn(camFollow.getPosition());
			camGame.snapToTarget();
		}

		if (!isNotesOnlyMode()) {
			laneUnderlay = new backend.LaneUnderlay();
			laneUnderlay.setCameras([camHUD]);
			add(laneUnderlay);
		}
		strumLines.cameras = [camHUD];
		add(strumLines);
		for (sl in strumLines.members) {
			if (sl == null) continue;
			sl.cameras = [camHUD];
			sl.notes.cameras = [camHUD];
		}

		splashHandler = new CneSplashHandler();
		splashHandler.cameras = [camHUD];
		add(splashHandler);

		vsliceHoldCovers = new FlxTypedGroup<CneHoldCover>();
		vsliceHoldCovers.cameras = [camHUD];
		add(vsliceHoldCovers);

		buildHud();
		setupAudio();
		// preload pause menu music + neutral hold cover atlas during load so first pause & first hold note never hitch
		try {
			var pSong:String = (substates.PauseSubState.songName != null)
				? substates.PauseSubState.songName
				: ((ClientPrefs.data != null && Paths.formatToSongPath(ClientPrefs.data.pauseMusic) != 'none')
					? Paths.formatToSongPath(ClientPrefs.data.pauseMusic) : null);
			if (pSong != null && pSong.length > 0) Paths.music(pSong);
		} catch (_:Dynamic) {}
		if (isVSliceSustainsOn()) {
			CneHoldCover.getNeutralFrames();
		}
		if (SONG != null && SONG.events != null) {
			events = [for (e in SONG.events) Reflect.copy(e)];
			// CNE convention: events sorted DESCENDING so earliest event is at the back (events.pop)
			events.sort((a, b) -> a.time > b.time ? -1 : (a.time < b.time ? 1 : 0));
		}

		// load mod / song / stage / event / NoteType scripts & run create before generating strums/notes (CNE lifecycle)
		if (stage != null) stage.addScript(this);
		loadGameplayScripts();
		scripts.load();

		scripts.call('create', []);
		CneGlobalScript.call('create', []);
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();

		var preGenEv = new CneAmountEvent(keyCount);
		scripts.event('onPreGenerateStrums', preGenEv);
		CneGlobalScript.event('onPreGenerateStrums', preGenEv);
		if (!preGenEv.cancelled) {
			for (sl in strumLines.members) {
				if (sl != null) sl.generateStrums(null);
			}
			scripts.event('onPostGenerateStrums', preGenEv);
			CneGlobalScript.event('onPostGenerateStrums', preGenEv);
		}
		for (sl in strumLines.members) {
			if (sl != null) sl.generateNotes(sl.data, -50.0);
		}
		var useMidScrollAfter:Bool = CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch();
		if (useMidScrollAfter && camHUD != null) {
			var midHudW:Float = camHUD.width;
			var isOnlineNow:Bool = online.OnlineManager.isInMatch();
			for (sl in strumLines.members) {
				if (sl == null) continue;
				var isRem:Bool = isOnlineNow
					? (sl.cpu && sl.data != null && (sl.data.type != ADDITIONAL || (sl.data.notes != null && sl.data.notes.length > 0)))
					: (sl.cpu && sl.data != null && (sl.data.type == OPPONENT || (sl.data.notes != null && sl.data.notes.length > 0)));
				if (isRem) applyMiddleScrollOpponentLayout(sl, midHudW);
			}
		}
		// Capture after applyMiddleScrollOpponentLayout so Fair Play keeps split/dimmed opponent strums instead of resetting them onto the player.
		if (online.OnlineManager.isInMatch())
			captureOnlineCanonicalStrums(null);
		generatedMusic = true;
	}

	public function captureOnlineCanonicalStrums(?onlyStrumLine:CneStrumLine = null) {
		if (!online.OnlineManager.isInMatch() || strumLines == null || strumLines.members == null) return;
		if (onlyStrumLine == null) {
			_onlineCanonicalStrums.clear();
		} else {
			var toRemove:Array<CneStrum> = [];
			for (s => cfg in _onlineCanonicalStrums) {
				if (cfg == null || cfg.sl == onlyStrumLine) toRemove.push(s);
			}
			for (s in toRemove) _onlineCanonicalStrums.remove(s);
		}
		for (sl in strumLines.members) {
			if (sl == null || sl.members == null || sl.members.length == 0) continue;
			if (onlyStrumLine != null && sl != onlyStrumLine) continue;
			if (sl.data != null && ((sl.data.visible == false && sl.cpu) || sl.data.type == ADDITIONAL)) continue;
			for (s in sl.members) {
				if (s == null) continue;
				_onlineCanonicalStrums.set(s, {
					x: s.x,
					y: s.y,
					scaleX: Math.max(0.25, Math.abs(s.scale.x)),
					scaleY: Math.max(0.25, Math.abs(s.scale.y)),
					w: Math.max(24.0, s.width),
					h: Math.max(24.0, s.height),
					alpha: (s.alpha > 0.05 || (CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch() && sl.cpu && (sl.members.length >= 6 || (ClientPrefs.data != null && !ClientPrefs.data.opponentStrums)))) ? s.alpha : 1.0,
					isLocal: !sl.cpu,
					sl: sl
				});
			}
		}
		if (onlyStrumLine == null && online.OnlineManager.isModchartsDisabled()) {
			_onlineStrumsLocked = true;
			_onlineLockAnimT = 1.0;
		}
	}

	function hasActiveCustomHudStripRenderer():Bool {
		if (host == null || host.members == null) return false;
		for (m in host.members) {
			if (m != null && m.exists && m.visible && Std.isOfType(m, flixel.FlxStrip))
				return true;
		}
		return false;
	}

	function suppressCustomHudStripRenderers() {
		if (host == null || host.members == null) return;
		for (m in host.members) {
			if (m != null && m.exists && m.visible && Std.isOfType(m, flixel.FlxStrip)) {
				var st:flixel.FlxStrip = cast m;
				if (st.cameras != null && camHUD != null && st.cameras.contains(camHUD))
					st.visible = false;
			}
		}
	}

	function triggerOnlineFairPlayLock() {
		if (_onlineStrumsLocked) return;
		_onlineStrumsLocked = true;
		_onlineLockAnimT = 0.0;
		_onlineLockStarts.clear();
		if (_midScrollAutoCam != null) {
			_midScrollAutoCam.scroll.x = 0.0;
			_midScrollAutoCam = null;
		}

		var hudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		for (strum => cfg in _onlineCanonicalStrums) {
			if (strum == null) continue;
			FlxTween.cancelTweensOf(strum);
			var sx = Math.max(-140.0, Math.min(hudW + 140.0, strum.x));
			var sy = Math.max(-140.0, Math.min(FlxG.height + 140.0, strum.y));
			_onlineLockStarts.set(strum, {
				x: sx,
				y: sy,
				angle: strum.angle,
				scaleX: Math.max(0.25, Math.abs(strum.scale.x)),
				scaleY: Math.max(0.25, Math.abs(strum.scale.y)),
				alpha: strum.visible ? strum.alpha : 0.0
			});
		}

		if (camHUD != null) {
			FlxTween.cancelTweensOf(camHUD);
			_onlineHudStartX = Math.max(-220.0, Math.min(FlxG.width + 220.0, camHUD.x));
			_onlineHudStartY = Math.max(-180.0, Math.min(FlxG.height + 180.0, camHUD.y));
			_onlineHudStartAngle = camHUD.angle;
			_onlineHudStartAlpha = camHUD.visible ? camHUD.alpha : 0.0;
		}

		if (host != null) {
			if (_onlineFairPlayToastBg != null) { host.remove(_onlineFairPlayToastBg, true); try { _onlineFairPlayToastBg.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastBg = null; }
			if (_onlineFairPlayToastOrb != null) { host.remove(_onlineFairPlayToastOrb, true); try { _onlineFairPlayToastOrb.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastOrb = null; }
			if (_onlineFairPlayToastTxt != null) { host.remove(_onlineFairPlayToastTxt, true); try { _onlineFairPlayToastTxt.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastTxt = null; }
			if (_onlineFairPlayToastSubTxt != null) { host.remove(_onlineFairPlayToastSubTxt, true); try { _onlineFairPlayToastSubTxt.destroy(); } catch (_:Dynamic) {} _onlineFairPlayToastSubTxt = null; }
			@:privateAccess var toastCam:FlxCamera = (host.camMobile != null) ? host.camMobile : ((camOther != null) ? camOther : camHUD);
			var tw = 336;
			var th = 64;
			var tx = (FlxG.width - tw) * 0.5;
			var targetY:Float = 22;

			// Miuix HyperOS frosted capsule toast (1-shot 160x90 stage blur + vertical glass sheen, 0ms/frame during song)
			var toastBackdrop = (camGame != null) ? online.OnlineUiKit.captureStageBackdropBlur(host, camGame, 0xFF0E111A) : null;
			var toastBmp = online.OnlineUiKit.buildFrostedCardBitmap(toastBackdrop, tx, targetY, tw, th, 32, 0x42121620, 0x56FFFFFF, 1.1, 0.12);
			if (toastBackdrop != null) try { toastBackdrop.dispose(); } catch (_:Dynamic) {}
			_onlineFairPlayToastBg = new FlxSprite(tx, -80);
			_onlineFairPlayToastBg.loadGraphic(toastBmp);
			_onlineFairPlayToastBg.antialiasing = true;
			_onlineFairPlayToastBg.scrollFactor.set();
			_onlineFairPlayToastBg.cameras = [toastCam];
			_onlineFairPlayToastBg.alpha = 0;
			host.add(_onlineFairPlayToastBg);

			var orbSz = 46;
			var orbBmp = new openfl.display.BitmapData(orbSz * 2, orbSz * 2, true, 0x00000000);
			var orbSh = new openfl.display.Shape();
			var og = orbSh.graphics;
			var oc = orbSz * 1.0;
			var m = new openfl.geom.Matrix();
			m.createGradientBox(orbSz * 2, orbSz * 2, Math.PI * 0.35, 0, 0);
			og.beginGradientFill(openfl.display.GradientType.LINEAR, [0x277AF7, 0x4B84D8, 0xF0B232], [0.58, 0.42, 0.48], [0, 145, 255], m);
			og.drawCircle(oc, oc, orbSz - 1.5);
			og.endFill();
			og.lineStyle(2.0, 0xFFFFFF, 0.38);
			og.drawCircle(oc, oc, orbSz - 1.5);
			// minimal shield + padlock vector glyph
			var sw = orbSz * 2.0;
			og.lineStyle(4.2, 0xF5F8FF, 0.96);
			og.moveTo(oc, sw * 0.24);
			og.lineTo(sw * 0.72, sw * 0.33);
			og.lineTo(sw * 0.70, sw * 0.54);
			og.curveTo(sw * 0.66, sw * 0.70, oc, sw * 0.76);
			og.curveTo(sw * 0.34, sw * 0.70, sw * 0.30, sw * 0.54);
			og.lineTo(sw * 0.28, sw * 0.33);
			og.lineTo(oc, sw * 0.24);
			og.lineStyle(3.4, 0xF5F8FF, 0.96);
			og.drawRoundRect(oc - 10, sw * 0.49, 20, 15, 5, 5);
			og.moveTo(oc - 5.5, sw * 0.49);
			og.curveTo(oc, sw * 0.36, oc + 5.5, sw * 0.49);
			orbBmp.draw(orbSh, null, null, null, null, true);

			_onlineFairPlayToastOrb = new FlxSprite(tx + 9, -71, orbBmp);
			_onlineFairPlayToastOrb.setGraphicSize(orbSz, orbSz);
			_onlineFairPlayToastOrb.updateHitbox();
			_onlineFairPlayToastOrb.antialiasing = true;
			_onlineFairPlayToastOrb.scrollFactor.set();
			_onlineFairPlayToastOrb.cameras = [toastCam];
			_onlineFairPlayToastOrb.alpha = 0;
			host.add(_onlineFairPlayToastOrb);

			var textX = tx + 9 + orbSz + 14;
			var textW = tw - (textX - tx) - 20;
			var titleStr = backend.Language.getPhrase('online_fair_toast_title', 'Fair play');
			var subStr = backend.Language.getPhrase('online_fair_toast_sub', 'Notes kept on screen');

			_onlineFairPlayToastTxt = new FlxText(textX, -68, textW, titleStr, 18);
			_onlineFairPlayToastTxt.setFormat(backend.Paths.font('loadScreenBold.ttf'), 18, 0xFFF6F8FC, flixel.text.FlxText.FlxTextAlign.LEFT);
			_onlineFairPlayToastTxt.antialiasing = true;
			_onlineFairPlayToastTxt.scrollFactor.set();
			_onlineFairPlayToastTxt.cameras = [toastCam];
			_onlineFairPlayToastTxt.alpha = 0;
			host.add(_onlineFairPlayToastTxt);

			_onlineFairPlayToastSubTxt = new FlxText(textX, -45, textW, subStr, 13);
			_onlineFairPlayToastSubTxt.setFormat(backend.Paths.font('loadScreen.ttf'), 13, 0xFFCDD4E0, flixel.text.FlxText.FlxTextAlign.LEFT);
			_onlineFairPlayToastSubTxt.antialiasing = true;
			_onlineFairPlayToastSubTxt.scrollFactor.set();
			_onlineFairPlayToastSubTxt.cameras = [toastCam];
			_onlineFairPlayToastSubTxt.alpha = 0;
			host.add(_onlineFairPlayToastSubTxt);

			FlxTween.tween(_onlineFairPlayToastBg, {y: targetY, alpha: 1}, 0.42, {ease: FlxEase.backOut});
			FlxTween.tween(_onlineFairPlayToastOrb, {y: targetY + 9, alpha: 1}, 0.42, {ease: FlxEase.backOut});
			FlxTween.tween(_onlineFairPlayToastTxt, {y: targetY + 11, alpha: 1}, 0.42, {ease: FlxEase.backOut});
			FlxTween.tween(_onlineFairPlayToastSubTxt, {y: targetY + 34, alpha: 1}, 0.42, {
				ease: FlxEase.backOut,
				onComplete: function(_) {
					new FlxTimer().start(3.2, function(_) {
						if (_onlineFairPlayToastBg != null) FlxTween.tween(_onlineFairPlayToastBg, {y: -80, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
						if (_onlineFairPlayToastOrb != null) FlxTween.tween(_onlineFairPlayToastOrb, {y: -71, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
						if (_onlineFairPlayToastTxt != null) FlxTween.tween(_onlineFairPlayToastTxt, {y: -68, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
						if (_onlineFairPlayToastSubTxt != null) FlxTween.tween(_onlineFairPlayToastSubTxt, {y: -45, alpha: 0}, 0.36, {ease: FlxEase.quadIn});
					});
				}
			});
		}
	}

	function enforceOnlineModchartFairPlay(elapsed:Float, syncNotes:Bool) {
		if (!online.OnlineManager.isInMatch()) return;
		if (strumLines == null || strumLines.members == null) return;

		var hudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		var custom3dActive:Bool = hasActiveCustomHudStripRenderer();

		if (!_onlineStrumsLocked) {
			if (!syncNotes) return;
			if (online.OnlineManager.isModchartsDisabled()) {
				_onlineStrumsLocked = true;
				_onlineLockAnimT = 1.0;
			} else if (!online.OnlineManager.isFairPlayLockEnabled()) {
				return;
			} else {
				function isLineSplitToEdges(sl:CneStrumLine):Bool {
					if (sl == null || sl.members == null || sl.members.length < 2) return false;
					var xs:Array<Float> = [];
					var canMnX:Float = Math.POSITIVE_INFINITY;
					var canMxX:Float = Math.NEGATIVE_INFINITY;
					for (s in sl.members) {
						if (s == null || !s.exists) continue;
						var c = _onlineCanonicalStrums.get(s);
						if (c == null || c.alpha < 0.2) continue;
						if (s.visible && s.alpha > 0.10) xs.push(s.x);
						if (c.x < canMnX) canMnX = c.x;
						if (c.x > canMxX) canMxX = c.x;
					}
					if (xs.length < 2) return false;
					xs.sort(function(a, b) return a < b ? -1 : (a > b ? 1 : 0));
					var maxAdjGap = 0.0;
					for (xi in 1...xs.length) {
						var g = xs[xi] - xs[xi - 1];
						if (g > maxAdjGap) maxAdjGap = g;
					}
					var curSpan:Float = xs[xs.length - 1] - xs[0];
					var canSpan = Math.max(220.0, canMxX - canMnX);
					return (curSpan > canSpan + 280.0 && maxAdjGap > 280.0);
				}

				if (!_onlineCanonicalCapturedPost) {
					if (CneConductor.songPosition >= 0) {
						_onlineCanonicalCapturedPost = true;
					} else if (CneConductor.songPosition >= -250) {
						var midScrollLocalCheck:Bool = CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch();
						for (sl in strumLines.members) {
							if (sl == null || sl.members == null || sl.members.length == 0) continue;
							if (sl.data != null && ((sl.data.visible == false && sl.cpu) || sl.data.type == ADDITIONAL)) continue;
							// Never capture coordinates from a custom strum camera into the camHUD canonical baseline.
							var slCam:FlxCamera = (sl.cameras != null && sl.cameras.length > 0 && sl.cameras[0] != null) ? sl.cameras[0] : camHUD;
							if (slCam != camHUD) continue;
							if (isLineSplitToEdges(sl)) continue;
							var rowClean = true;
							var minX:Float = Math.POSITIVE_INFINITY;
							var maxX:Float = Math.NEGATIVE_INFINITY;
							var minY:Float = Math.POSITIVE_INFINITY;
							var maxY:Float = Math.NEGATIVE_INFINITY;
							var activeRow:Array<CneStrum> = [];
							for (s in sl.members) {
								if (s == null || !s.exists) continue;
								var cfg = _onlineCanonicalStrums.get(s);
								if (cfg == null || cfg.alpha < 0.2) continue;
								var sCam:FlxCamera = (s.cameras != null && s.cameras.length > 0 && s.cameras[0] != null) ? s.cameras[0] : slCam;
								if (sCam != camHUD) { rowClean = false; break; }
								var vw = Math.max(24.0, s.width);
								var vh = Math.max(24.0, s.height);
								var minAlphaOk:Float = cfg.isLocal ? 0.50 : 0.15;
								if (!s.visible || s.alpha < minAlphaOk || s.x < -8 || (s.x + vw) > (hudW + 8)
									|| s.y < -8 || (s.y + vh) > (FlxG.height + 8) || Math.abs(s.angle) > 0.5) {
									rowClean = false;
									break;
								}
								for (prevS in activeRow) {
									if (Math.abs(s.x - prevS.x) < 24.0 && Math.abs(s.y - prevS.y) < 24.0) {
										rowClean = false;
										break;
									}
								}
								if (!rowClean) break;
								activeRow.push(s);
								if (s.x < minX) minX = s.x;
								if (s.x + vw > maxX) maxX = s.x + vw;
								if (s.y < minY) minY = s.y;
								if (s.y > maxY) maxY = s.y;
							}
							if (!rowClean || activeRow.length == 0 || (minY <= maxY && (maxY - minY) > 2.0)) continue;
							if (midScrollLocalCheck && !sl.cpu && Math.abs(((minX + maxX) * 0.5) - (hudW * 0.5)) > 60.0) continue;
							for (s in activeRow) {
								var cfg = _onlineCanonicalStrums.get(s);
								if (cfg == null) continue;
								cfg.x = s.x;
								cfg.y = s.y;
								cfg.scaleX = Math.max(0.25, Math.abs(s.scale.x));
								cfg.scaleY = Math.max(0.25, Math.abs(s.scale.y));
							}
						}
						_onlineCanonicalCapturedPost = true;
					}
				}

				if (CneConductor.songPosition < 0) {
					_onlineModchartBadTimer = 0.0;
					return;
				}
				if (custom3dActive) {
					_onlineModchartBadTimer = 0.0;
					return;
				}

				var sideLookAheadMs = 1600.0;
				var liveLookAheadMs = 750.0;
				var anySideHasNotes = false;
				var anyUnplayable = false;
				var anyExtremeOffscreen = false;
				var anySevereLocalHidden = false;
				var localSabotagedImmediate = false;

				for (sl in strumLines.members) {
					if (sl == null || sl.members == null || sl.members.length == 0) continue;
					if (sl.data != null && ((sl.data.visible == false && sl.cpu) || sl.data.type == ADDITIONAL)) continue;
					// Only judge unplayability on local playable strumlines: singleplayer CNE scripts
					// routinely hide CPU opponent cameras during intros or multikey sections.
					if (sl.cpu) continue;

					var nLanes:Int = sl.members.length;
					var laneHasNotesSoon:Array<Bool> = [for (_ in 0...nLanes) false];
					var hasNotesSoon = false;
					var hasLiveNote = false;
					var hasVisibleNotes = false;
					if (sl.notes != null && sl.notes.members != null) {
						var nl = sl.notes.members;
						var ni = nl.length - 1;
						while (ni >= 0) {
							var n = nl[ni--];
							if (n == null || !n.exists || !n.alive || n.wasGoodHit || n.avoid) continue;
							var dtMs:Float = n.strumTime - CneConductor.songPosition;
							if (dtMs > sideLookAheadMs) break;
							if (dtMs >= -250.0) {
								hasNotesSoon = true;
								var lnIdx:Int = ((n.noteData % nLanes) + nLanes) % nLanes;
								laneHasNotesSoon[lnIdx] = true;
								if (dtMs <= liveLookAheadMs) hasLiveNote = true;
								var nCam:FlxCamera = (n.cameras != null && n.cameras.length > 0 && n.cameras[0] != null) ? n.cameras[0]
									: ((sl.cameras != null && sl.cameras.length > 0 && sl.cameras[0] != null) ? sl.cameras[0] : camHUD);
								var nOffX:Float = (nCam != null && nCam != camHUD) ? (nCam.x - nCam.scroll.x) : 0.0;
								var nScrX:Float = n.x + nOffX;
								if (!n.isSustainNote && n.visible && n.alpha >= 0.15 && (nScrX + n.width >= -40) && (nScrX <= hudW + 40))
									hasVisibleNotes = true;
							}
						}
					}
					if (!hasNotesSoon) continue;
					anySideHasNotes = true;

					var isLocalLine = !sl.cpu;
					if (isLineSplitToEdges(sl)) {
						anyUnplayable = true;
						anyExtremeOffscreen = true;
						if (isLocalLine && hasLiveNote) {
							anySevereLocalHidden = true;
							localSabotagedImmediate = true;
						}
					}

					// check collapsed off-screen / hidden onto one spot
					var mnX:Float = Math.POSITIVE_INFINITY;
					var mxX:Float = Math.NEGATIVE_INFINITY;
					var mnY:Float = Math.POSITIVE_INFINITY;
					var mxY:Float = Math.NEGATIVE_INFINITY;
					var cnt = 0;
					var anyVisOnScreen = false;
					var slFallbackCam:FlxCamera = (sl.cameras != null && sl.cameras.length > 0 && sl.cameras[0] != null) ? sl.cameras[0] : camHUD;
					for (s in sl.members) {
						if (s == null || !s.exists) continue;
						var cfg = _onlineCanonicalStrums.get(s);
						if (cfg == null || cfg.alpha < 0.2) continue;
						var sCam:FlxCamera = (s.cameras != null && s.cameras.length > 0 && s.cameras[0] != null) ? s.cameras[0] : slFallbackCam;
						var sScrX:Float = s.x + ((sCam != null && sCam != camHUD) ? (sCam.x - sCam.scroll.x) : 0.0);
						var sScrY:Float = s.y + ((sCam != null && sCam != camHUD) ? (sCam.y - sCam.scroll.y) : 0.0);
						cnt++;
						if (sScrX < mnX) mnX = sScrX;
						if (sScrX > mxX) mxX = sScrX;
						if (sScrY < mnY) mnY = sScrY;
						if (sScrY > mxY) mxY = sScrY;
						if (s.visible && s.alpha > 0.20 && sScrX + Math.max(24.0, s.width) >= -40 && sScrX <= hudW + 40
							&& sScrY + Math.max(24.0, s.height) >= -40 && sScrY <= FlxG.height + 40)
							anyVisOnScreen = true;
					}
					if (!anyVisOnScreen && cnt >= 2 && (mxX - mnX) < 32.0 && (mxY - mnY) < 32.0) {
						anyUnplayable = true;
						anySevereLocalHidden = true;
					}

					for (sIdx => s in sl.members) {
						if (s == null || !s.exists) continue;
						var cfg = _onlineCanonicalStrums.get(s);
						if (cfg == null || cfg.alpha < 0.2) continue;
						var visW = Math.max(24.0, s.width);
						var visH = Math.max(24.0, s.height);
						var activeCam:FlxCamera = (s.cameras != null && s.cameras.length > 0 && s.cameras[0] != null) ? s.cameras[0] : slFallbackCam;
						var camOffX:Float = (activeCam != null && activeCam != camHUD) ? (activeCam.x - activeCam.scroll.x) : 0.0;
						var camOffY:Float = (activeCam != null && activeCam != camHUD) ? (activeCam.y - activeCam.scroll.y) : 0.0;
						var scrX:Float = s.x + camOffX;
						var scrY:Float = s.y + camOffY;
						var xMargin:Float = 110.0;
						var outX = (scrX + visW < -xMargin) || (scrX > hudW + xMargin);
						var outY = (scrY + visH < -140.0) || (scrY > FlxG.height + 140.0);
						var minAlphaVis:Float = cfg.isLocal ? 0.12 : 0.06;
						var strumInvisible = (!strumLines.visible || !sl.visible || !s.visible || s.alpha < minAlphaVis
							|| Math.abs(s.scale.x) < 0.10 || Math.abs(s.scale.y) < 0.10);
						var hiddenByScript = cfg.isLocal && (!sl.visible || !strumLines.visible || s.alpha <= 0.05
							|| (!s.visible && sl.data != null && (sl.data.visible == false || (opponentMode && sl.data.type == OPPONENT))));
						var hidden = strumInvisible && (!hasVisibleNotes || hiddenByScript);
						var camUnplayable:Bool = (activeCam != null) && (!activeCam.visible || activeCam.alpha < 0.05
							|| Math.abs(activeCam.x) > hudW * 0.90 || Math.abs(activeCam.y) > FlxG.height * 0.90);
						// Allow dynamic multikey mods (e.g. 4K -> 6K/9K) to keep extra lanes hidden while those lanes have no upcoming notes.
						var laneHasNotes:Bool = (sIdx >= 0 && sIdx < laneHasNotesSoon.length && laneHasNotesSoon[sIdx]);
						if (!laneHasNotes && anyVisOnScreen && sl.visible && strumLines.visible && !camUnplayable && (hidden || outX || outY))
							continue;
						if (outX || outY) anyExtremeOffscreen = true;
						if (cfg.isLocal && (hidden || outX || outY || camUnplayable)) anySevereLocalHidden = true;
						if (cfg.isLocal && hasLiveNote && outX && hidden) localSabotagedImmediate = true;
						if (outX || outY || hidden || camUnplayable) {
							anyUnplayable = true;
							break;
						}
					}
				}

				if (!anySideHasNotes) {
					_onlineModchartBadTimer = 0.0;
					return;
				}

				if (localSabotagedImmediate) {
					triggerOnlineFairPlayLock();
				} else if (anyUnplayable) {
					_onlineModchartBadTimer += elapsed;
					var lockThresh:Float = anySevereLocalHidden ? 1.0 : 2.0;
					if (_onlineModchartBadTimer >= lockThresh)
						triggerOnlineFairPlayLock();
				} else if (_onlineModchartBadTimer > 0.0) {
					_onlineModchartBadTimer = Math.max(0.0, _onlineModchartBadTimer - elapsed * (anyExtremeOffscreen ? 0.5 : 1.0));
				}

				if (!_onlineStrumsLocked) return;
			}
		}

		// Hard-lock + smooth backOut glide animation into exact canonical baseline
		_onlineLockAnimT = Math.min(1.0, _onlineLockAnimT + (elapsed > 0 ? elapsed / 0.55 : 0.0));
		var ease:Float = FlxEase.backOut(_onlineLockAnimT);
		var alphaEase:Float = FlxEase.quadOut(_onlineLockAnimT);
		var popScale:Float = (_onlineLockAnimT < 1.0) ? (1.0 + 0.08 * Math.sin(_onlineLockAnimT * Math.PI)) : 1.0;

		if (online.OnlineManager.isModchartsDisabled())
			suppressCustomHudStripRenderers();

		strumLines.visible = true;
		if (camHUD != null) strumLines.cameras = [camHUD];

		for (strum => cfg in _onlineCanonicalStrums) {
			if (strum == null || !strum.exists || cfg == null) continue;
			if (elapsed > 0) FlxTween.cancelTweensOf(strum);
			var st = _onlineLockStarts.get(strum);
			if (_onlineLockAnimT < 1.0 && st != null) {
				strum.x = st.x + (cfg.x - st.x) * ease;
				strum.y = st.y + (cfg.y - st.y) * ease;
				strum.angle = st.angle * (1.0 - ease);
				strum.alpha = st.alpha + (cfg.alpha - st.alpha) * alphaEase;
				strum.scale.set((st.scaleX + (cfg.scaleX - st.scaleX) * ease) * popScale,
					(st.scaleY + (cfg.scaleY - st.scaleY) * ease) * popScale);
			} else {
				strum.x = cfg.x;
				strum.y = cfg.y;
				strum.angle = 0.0;
				strum.alpha = cfg.alpha;
				if (Math.abs(strum.scale.x - cfg.scaleX) > 0.001 || Math.abs(strum.scale.y - cfg.scaleY) > 0.001
					|| Math.abs(strum.width - cfg.w) > 0.5 || Math.abs(strum.height - cfg.h) > 0.5) {
					strum.scale.set(cfg.scaleX, cfg.scaleY);
					strum.width = cfg.w;
					strum.height = cfg.h;
					strum.centerOffsets();
					strum.centerOrigin();
				}
			}
			strum.visible = cfg.alpha > 0.01;
			strum.noteAngle = 0.0;
			strum.copyStrumAngle = false;
			strum.scrollSpeed = null;
			strum.matrixExposed = false;
			strum.flipX = false;
			strum.flipY = false;
			strum.zoomFactor = 1.0;
			strum.angleFactor = 1.0;
			if (strum.skew != null) strum.skew.set(0, 0);
			if (strum.frameOffset != null) strum.frameOffset.set(0, 0);
			if (camHUD != null) strum.cameras = [camHUD];
		}

		if (camHUD != null) {
			camHUD.visible = true;
			if (Std.isOfType(camHUD, CneHudCamera))
				cast(camHUD, CneHudCamera).downscroll = this.downscroll;
			if (_onlineLockAnimT < 1.0) {
				camHUD.alpha = _onlineHudStartAlpha + (1.0 - _onlineHudStartAlpha) * alphaEase;
				camHUD.angle = _onlineHudStartAngle * (1.0 - ease);
				camHUD.x = _onlineHudStartX * (1.0 - ease);
				camHUD.y = _onlineHudStartY * (1.0 - ease);
			} else {
				if (!camHUD.visible || Math.abs(camHUD.alpha - 1.0) > 0.05)
					FlxTween.cancelTweensOf(camHUD);
				camHUD.alpha = 1.0;
				camHUD.angle = 0.0;
				camHUD.x = 0.0;
				camHUD.y = 0.0;
				camHUD.scroll.set(0, 0);
				camHUD.zoomMultiplier = 1.0;
				if (Math.abs(camHUD.zoom - defaultHudZoom) > 0.12)
					camHUD.zoom = defaultHudZoom;
			}
		}

		if (!syncNotes) return;

		var camDown:Bool = (camHUD != null && Std.isOfType(camHUD, CneHudCamera) && cast(camHUD, CneHudCamera).downscroll);
		var manualDown = downscroll && !camDown;
		var susAlphaMult:Float = isVSliceSustainsOn() ? 1.0 : 0.6;
		for (sl in strumLines.members) {
			if (sl == null || sl.members == null || sl.members.length == 0) continue;
			if (sl.data != null && ((sl.data.visible == false && sl.cpu) || sl.data.type == ADDITIONAL)) continue;
			sl.visible = true;
			if (camHUD != null) sl.cameras = [camHUD];
			if (sl.notes == null || sl.notes.members == null) continue;
			sl.notes.visible = true;
			if (camHUD != null) sl.notes.cameras = [camHUD];

			var noteLimitMs:Float = (sl.notes.limit > 0.0 ? sl.notes.limit : 2000.0);
			var noteList = sl.notes.members;
			var ni = noteList.length - 1;
			while (ni >= 0) {
				var n = noteList[ni--];
				if (n == null || !n.exists || !n.alive) continue;
				var diff = n.strumTime - CneConductor.songPosition;
				if (diff > noteLimitMs) break;
				var minVisDiff:Float = n.isSustainNote ? -(n.sustainLength + 250.0) : -500.0;
				if (diff < minVisDiff) continue;
				var st = sl.members[n.noteData % sl.members.length];
				if (st == null) continue;
				if (camHUD != null && (n.cameras == null || n.cameras.length != 1 || n.cameras[0] != camHUD))
					n.cameras = [camHUD];
				if (n.scrollFactor.x != 0 || n.scrollFactor.y != 0)
					n.scrollFactor.set(0, 0);
				n.strumRelativePos = false;
				n.updateNotesPosX = true;
				n.updateNotesPosY = true;
				n.copyStrumAngle = false;
				n.matrixExposed = false;
				n.zoomFactor = 1.0;
				n.angleFactor = 1.0;
				n.angle = 0.0;
				if (n.skew != null) n.skew.set(0, 0);
				if (n.frameOffset != null) n.frameOffset.set(0, 0);
				var spd = st.getScrollSpeed(n);
				var dist = diff * 0.45 * spd;
				if (!n.isSustainNote) {
					n.flipX = false;
					if (n._cneCanonicalScaleX > 0.0 && n._cneCanonicalScaleY > 0.0
						&& (Math.abs(n.scale.x - n._cneCanonicalScaleX) > 0.002 || Math.abs(n.scale.y - n._cneCanonicalScaleY) > 0.002)) {
						n.scale.set(n._cneCanonicalScaleX, n._cneCanonicalScaleY);
						n.updateHitbox();
					}
				}
				n.x = st.x + (n.isSustainNote ? (st.width - n.width) * 0.5 : 0.0);
				if (n.isSustainNote) {
					n.flipY = camDown;
					var centerOffY = st.height * 0.5;
					n.y = st.y + centerOffY + (manualDown ? (-dist - n.height) : dist);
					n.alpha = st.alpha * susAlphaMult;
					n.visible = !n._cneFullyClipped;
				} else {
					n.y = st.y + (manualDown ? -dist : dist);
					n.alpha = st.alpha;
					n.visible = true;
				}
			}
		}
	}

	function spawnCneCharWithOptionalSkin(chName:String, posKey:String, charIdx:Int, charIsPlr:Bool, skinId:String):CneCharacter {
		#if sys
		if (!isNotesOnlyMode() && skinId != null && skinId.trim().length > 0) {
			var activeModFolder:String = (CNECompact.activeMod != null && CNECompact.activeMod.length > 0) ? CNECompact.activeMod : Mods.currentModDirectory;
			var spawned = online.OnlineCharPreviewUtil.spawnSkinCharacter(skinId.trim(), charIsPlr, activeModFolder);
			if (spawned != null && spawned.char != null) {
				var origChar = new CneCharacter(0, 0, chName, charIsPlr);
				var cp:CneStageCharPos = (stage != null)
					? (stage.characterPoses.exists(origChar.curCharacter) ? stage.characterPoses.get(origChar.curCharacter) : stage.characterPoses.get(posKey))
					: null;
				if (cp != null) cp.prepareCharacter(origChar, charIdx);
				origChar.dance(true);
				var origBounds = CneCharacter.measureCneCharWorldBounds(origChar);
				var origCamPt = origChar.getCameraPosition();
				var stageScaleY:Float = (cp != null) ? cp.scale.y : 1.0;

				var wrapped = new CneCharacter(0, 0, spawned.char.curCharacter, charIsPlr, true, true, true);
				wrapped.onlineVirtualCharacter = chName;
				if (stage != null) stage.applyCharStuff(wrapped, posKey, charIdx, false);
				else add(wrapped);
				var skinHint:String = (spawned.rootDir != null && spawned.rootDir.length > 0) ? spawned.rootDir : spawned.modFolder;
				wrapped.attachOnlineSkinDelegate(spawned.char, origChar, origBounds, origCamPt, stageScaleY, spawned.iconPath, chName, skinHint, camGame);
				origCamPt.put();
				origChar.destroy();
				return wrapped;
			}
		}
		#end
		var c = new CneCharacter(0, 0, chName, charIsPlr);
		if (stage != null) stage.applyCharStuff(c, posKey, charIdx, false);
		else add(c);
		return c;
	}

	public static function applyMiddleScrollOpponentLayout(sl:CneStrumLine, hudW:Float):Void {
		if (sl == null || sl.members == null || sl.members.length == 0) return;
		var n:Int = sl.members.length;
		var hideMultikey:Bool = (n >= 6);
		var oppAlpha:Float = (hideMultikey || (ClientPrefs.data != null && !ClientPrefs.data.opponentStrums)) ? 0.0 : 0.35;
		if (n >= 2) {
			var half:Int = Math.ceil(n / 2);
			var first = sl.members[0];
			var second = sl.members[1];
			var gap:Float = (first != null && second != null) ? (second.x - first.x) : CneNote.swagWidth;
			if (gap <= 0) gap = CneNote.swagWidth;
			var margin:Float = 40.0;
			if (oppAlpha > 0.0 && (margin + half * gap) > (hudW * 0.5 - half * gap * 0.85))
				oppAlpha = 0.0;
			for (i in 0...n) {
				var st = sl.members[i];
				if (st == null) continue;
				var sw:Float = (st.width > 0) ? st.width : CneNote.swagWidth;
				st.x = (i < half)
					? (margin + i * gap)
					: (hudW - margin - sw - (n - 1 - i) * gap);
				st.alpha = oppAlpha;
			}
		} else {
			for (st in sl.members) if (st != null) st.alpha = oppAlpha;
		}
		if (sl.notes != null && sl.notes.members != null) {
			for (nt in sl.notes.members) if (nt != null) nt.alpha = nt.isSustainNote ? oppAlpha * 0.6 : oppAlpha;
		}
	}

	function setupStrumLinesAndCharacters(generateContents:Bool = true) {
		if (SONG == null || SONG.strumLines == null) return;
		var hudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		var baseY = 50.0;

		var isOnline:Bool = online.OnlineManager.isInMatch();
		var bfSkinId:String = '';
		var dadSkinId:String = '';
		var onlineBfSlot0Id:String = '';
		var onlineDadSlot0Id:String = '';
		if (isOnline) {
			for (row in online.OnlineManager.liveScores) {
				if (row != null && row.slotIndex == 0) {
					if (row.bfSide) onlineBfSlot0Id = row.id;
					else onlineDadSlot0Id = row.id;
				}
			}
			for (op in online.OnlineManager.getActivePlayers()) {
				if (op != null && op.slotIndex == 0) {
					if (op.bfSide && onlineBfSlot0Id.length == 0) onlineBfSlot0Id = op.id;
					else if (!op.bfSide && onlineDadSlot0Id.length == 0) onlineDadSlot0Id = op.id;
				}
			}
		}
		if (isOnline && !isNotesOnlyMode() && online.OnlineManager.matchAllowSkins) {
			var bestBfSlot = 9999;
			var bestDadSlot = 9999;
			var considerSkin = function(pid:String, bfSide:Bool, slotIdx:Int, rawSkin:String):Void {
				if (slotIdx < 0 || rawSkin == null) return;
				var sk = rawSkin.trim();
				if (sk.length == 0 || !online.OnlineManager.shouldDisplayPlayerSkin(pid)) return;
				if (bfSide) {
					if (slotIdx < bestBfSlot) { bestBfSlot = slotIdx; bfSkinId = sk; }
				} else {
					if (slotIdx < bestDadSlot) { bestDadSlot = slotIdx; dadSkinId = sk; }
				}
			};
			for (row in online.OnlineManager.liveScores)
				if (row != null) considerSkin(row.id, row.bfSide, row.slotIndex, row.skin);
			for (op in online.OnlineManager.getActivePlayers())
				if (op != null) considerSkin(op.id, op.bfSide, op.slotIndex, op.skin);
			if (bestBfSlot > 0) bfSkinId = '';
			if (bestDadSlot > 0) dadSkinId = '';
			// safety fallback if local slot-0 player has an equipped skin but liveScores hadn't echoed it yet
			if (!online.OnlineManager.isLocalSpectator()) {
				var mySk = online.OnlineManager.getSkin().trim();
				if (mySk.length > 0) {
					if (online.OnlineManager.playsAsBF() && bfSkinId.length == 0 && (onlineBfSlot0Id.length == 0 || onlineBfSlot0Id == online.OnlineManager.myId))
						bfSkinId = mySk;
					else if (!online.OnlineManager.playsAsBF() && dadSkinId.length == 0 && (onlineDadSlot0Id.length == 0 || onlineDadSlot0Id == online.OnlineManager.myId))
						dadSkinId = mySk;
				}
			}
			if (online.LocalCoopManager.enabled && online.LocalCoopManager.p2Skin != null && online.LocalCoopManager.p2Skin.trim().length > 0) {
				var p2Sk = online.LocalCoopManager.p2Skin.trim();
				if (online.OnlineManager.playsAsBF()) {
					if (dadSkinId.length == 0) dadSkinId = p2Sk;
				} else {
					if (bfSkinId.length == 0) bfSkinId = p2Sk;
				}
			}
		} else if (host != null && @:privateAccess host._isWatchingReplay && !isNotesOnlyMode() && !states.PlayState.chartingMode && online.competitive.CompetitiveReplay.activeReplayData != null) {
			var rSkinRaw:Dynamic = online.competitive.CompetitiveReplay.activeReplayData.skin;
			var rSkin:String = (rSkinRaw != null) ? Std.string(rSkinRaw).trim() : '';
			if (rSkin.length > 0) {
				if (online.competitive.CompetitiveReplay.activeReplayData.opponent_mode == true)
					dadSkinId = rSkin;
				else
					bfSkinId = rSkin;
			}
		} else if (!isOnline && !(host != null && @:privateAccess host._isWatchingReplay) && !isNotesOnlyMode() && !states.PlayState.chartingMode && online.OnlineManager.getSkin().trim().length > 0) {
			bfSkinId = online.OnlineManager.getSkin().trim();
		}

		var bfPosKey:String = 'boyfriend';
		var dadPosKey:String = 'dad';
		var bfOrigName:String = 'bf';
		var dadOrigName:String = 'dad';
		_onlinePrimaryOppLine = null;
		_onlinePrimaryPlrLine = null;
		_midScrollPlayerShiftX.clear();

		var primaryOppIdx:Int = -1;
		var primaryPlrIdx:Int = -1;
		var fallbackOppIdx:Int = -1;
		var fallbackPlrIdx:Int = -1;
		for (idx => slData in SONG.strumLines) {
			if (slData == null) continue;
			if (slData.type == OPPONENT) {
				if (fallbackOppIdx < 0) fallbackOppIdx = idx;
				if (primaryOppIdx < 0 && slData.visible != false) primaryOppIdx = idx;
			} else if (slData.type == PLAYER) {
				if (fallbackPlrIdx < 0) fallbackPlrIdx = idx;
				if (primaryPlrIdx < 0 && slData.visible != false) primaryPlrIdx = idx;
			}
		}
		if (primaryOppIdx < 0) primaryOppIdx = fallbackOppIdx;
		if (primaryPlrIdx < 0) primaryPlrIdx = fallbackPlrIdx;

		var useMidScrollGlobal:Bool = CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch();
		var onlineSeparateOppPlr:Bool = false;
		if (isOnline && !useMidScrollGlobal && primaryOppIdx >= 0 && primaryPlrIdx >= 0 && primaryOppIdx != primaryPlrIdx) {
			var calcRawX = function(slD:CneChartStrumLine, r:Int):Float {
				var rt:Float = (slD.strumLinePos != null) ? slD.strumLinePos : (r == PLAYER ? 0.75 : 0.25);
				var scl:Float = (slD.strumScale != null && slD.strumScale > 0) ? slD.strumScale : 1.0;
				var spc:Float = (slD.strumSpacing != null && slD.strumSpacing > 0) ? slD.strumSpacing : 1.0;
				var autoX:Float = (hudW * rt) - ((CneNote.swagWidth * scl * ((4 / 2) - 0.5) * spc) + CneNote.swagWidth * 0.5 * scl);
				return (slD.strumPos != null && slD.strumPos.length >= 1 && slD.strumPos[0] != 0) ? slD.strumPos[0] : autoX;
			};
			var oppD = SONG.strumLines[primaryOppIdx];
			var plrD = SONG.strumLines[primaryPlrIdx];
			if (oppD != null && plrD != null) {
				if (Math.abs(calcRawX(oppD, oppD.type) - calcRawX(plrD, plrD.type)) < 220.0)
					onlineSeparateOppPlr = true;
			}
		}

		for (idx => slData in SONG.strumLines) {
			if (slData == null) continue;
			var role:Int = slData.type;
			var isPlrSide = (role == PLAYER) || (coopMode && role != ADDITIONAL);
			if (opponentMode) {
				if (role == OPPONENT) isPlrSide = true;
				else if (role == PLAYER) isPlrSide = false;
			}
			// In online matches, only the single primary strumline for the local player's role is playable;
			// hidden/secondary strumlines (e.g. visible:false helper characters) stay CPU-driven so one player
			// never controls or broadcasts duplicate hits for multiple strumlines/characters.
			if (isOnline) {
				var localPrimaryIdx:Int = opponentMode ? primaryOppIdx : primaryPlrIdx;
				isPlrSide = (idx == localPrimaryIdx);
			}
			var isCpu = !isPlrSide;
			var posKey:String = (slData.position != null) ? slData.position : (role == 0 ? 'dad' : (role == 1 ? 'boyfriend' : 'girlfriend'));

			var chars:Array<CneCharacter> = [];
			if (slData.characters != null) {
				for (ci => chName in slData.characters) {
					if (chName == null || chName.trim().length == 0) continue;
					var flipKey:String = (stage != null && stage.characterPoses.exists(chName)) ? chName : posKey;
					var charIsPlr:Bool = (stage != null) ? stage.isCharFlipped(flipKey, role == PLAYER) : (role == PLAYER);
					var wantSkin:String = '';
					if (role == OPPONENT && _dad == null) {
						wantSkin = dadSkinId;
						dadPosKey = posKey;
						dadOrigName = chName;
					} else if (role == PLAYER && _boyfriend == null) {
						wantSkin = bfSkinId;
						bfPosKey = posKey;
						bfOrigName = chName;
					}
					var c = spawnCneCharWithOptionalSkin(chName, posKey, ci, charIsPlr, wantSkin);
					if (isOnline && !isNotesOnlyMode()) {
						if (role == OPPONENT && _dad == null && onlineDadSlot0Id.length > 0) {
							var dadDrag = online.OnlineManager.getLobbyCharOffset(onlineDadSlot0Id);
							if (dadDrag.ox != 0.0 || dadDrag.oy != 0.0) {
								c.x += dadDrag.ox;
								c.y += dadDrag.oy;
							}
						} else if (role == PLAYER && _boyfriend == null && onlineBfSlot0Id.length > 0) {
							var bfDrag = online.OnlineManager.getLobbyCharOffset(onlineBfSlot0Id);
							if (bfDrag.ox != 0.0 || bfDrag.oy != 0.0) {
								c.x += bfDrag.ox;
								c.y += bfDrag.oy;
							}
						}
					}
					chars.push(c);
					if (role == OPPONENT && _dad == null) _dad = c;
					else if (role == PLAYER && _boyfriend == null) _boyfriend = c;
					else if (role == ADDITIONAL && _gf == null) _gf = c;
				}
			}

			var kc:Int = (slData.keyCount != null && slData.keyCount > 0) ? CneMultiKey.clampKeyCount(slData.keyCount) : keyCount;
			var useMidScroll:Bool = useMidScrollGlobal;
			var isLocalMid:Bool = isOnline ? isPlrSide : (role == PLAYER);
			var isRemoteMid:Bool = isOnline ? (!isPlrSide && role != ADDITIONAL) : (role == OPPONENT);
			var forceOnlineAutoX:Bool = false;
			// CNE: strumLinePos defaults to 0.75 for player (type 1), 0.25 for opponent/additional.
			// Keep startingPos.x on the 4-key basis so legacy scripts that cancel onStrumCreation
			// and read startingPos.x stay centered; non-overridden multikey lines center in generateStrums().
			var _ratio:Float = (slData.strumLinePos != null) ? slData.strumLinePos : (role == PLAYER ? 0.75 : 0.25);
			if (onlineSeparateOppPlr) {
				if (idx == primaryOppIdx) { _ratio = 0.25; forceOnlineAutoX = true; }
				else if (idx == primaryPlrIdx) { _ratio = 0.75; forceOnlineAutoX = true; }
			}
			var _origRatio:Float = _ratio;
			if (useMidScroll && isLocalMid) _ratio = 0.5;
			var _scl:Float = (slData.strumScale != null && slData.strumScale > 0) ? slData.strumScale : 1.0;
			var _spcMult:Float = (slData.strumSpacing != null && slData.strumSpacing > 0) ? slData.strumSpacing : 1.0;
			var _autoX:Float = (hudW * _ratio) - ((CneNote.swagWidth * _scl * ((4 / 2) - 0.5) * _spcMult) + CneNote.swagWidth * 0.5 * _scl);
			var _origAutoX:Float = (hudW * _origRatio) - ((CneNote.swagWidth * _scl * ((4 / 2) - 0.5) * _spcMult) + CneNote.swagWidth * 0.5 * _scl);
			var _origSx:Float = (slData.strumPos != null && slData.strumPos.length >= 1 && slData.strumPos[0] != 0 && !forceOnlineAutoX) ? slData.strumPos[0] : _origAutoX;
			var slUsesAutoX:Bool = !(slData.strumPos != null && slData.strumPos.length >= 1 && slData.strumPos[0] != 0 && !forceOnlineAutoX && !(useMidScroll && isLocalMid));
			var sx:Float = slUsesAutoX ? _autoX : slData.strumPos[0];
			var sy:Float = (slData.strumPos != null && slData.strumPos.length >= 2) ? slData.strumPos[1] : baseY;
			var sc:Float = _scl;

			var sl = new CneStrumLine(chars, FlxPoint.get(sx, sy), sc, isCpu, role == OPPONENT, slData, kc);
			if (useMidScroll && isLocalMid && Math.abs(sx - _origSx) > 1.0) {
				_midScrollPlayerShiftX.set(sl, {delta: sx - _origSx, origRatio: _origRatio});
			}
			sl.ID = idx;
			sl.strumSpacing = _spcMult;
			sl.usesAutoX = slUsesAutoX;
			sl.autoXRatio = _ratio;
			sl.autoXScale = _scl;
			sl.autoXSpacing = _spcMult;
			if (slData.scrollSpeed != null && slData.scrollSpeed > 0 && slData.usesChartscrollSpeed != true)
				sl.scrollSpeed = slData.scrollSpeed;
			sl.vocalsSuffix = (slData.vocalsSuffix != null) ? slData.vocalsSuffix : "";
			// Match Codename Engine: hide via sl.visible only so scripts setting line.visible = true also restore notes.
			if (slData.visible == false && (!isOnline || isCpu)) {
				sl.visible = false;
			}
			if (generateContents) sl.generate(slData, -50.0);
			if (useMidScroll && isRemoteMid)
				applyMiddleScrollOpponentLayout(sl, hudW);
			strumLines.add(sl);
			if (idx == primaryOppIdx && _onlinePrimaryOppLine == null) _onlinePrimaryOppLine = sl;
			if (idx == primaryPlrIdx && _onlinePrimaryPlrLine == null) _onlinePrimaryPlrLine = sl;
			if (role == PLAYER && boyfriend != null && boyfriend.onlineSkinLocked && _onlineLockedBfChar == null && !online.OnlineManager.getAllowCharSwap()) {
				_onlineLockedBfChar = boyfriend;
				_onlineLockedBfStrumLine = sl;
			} else if (role == OPPONENT && dad != null && dad.onlineSkinLocked && _onlineLockedDadChar == null) {
				_onlineLockedDadChar = dad;
				_onlineLockedDadStrumLine = sl;
			}
		}

		// spawn extra online teammates (slotIndex >= 1) in 3-8 player rooms, mapped per-player so each player drives only their own character
		_onlinePlayerChars.clear();
		_onlineExtraChars.clear();
		_onlineExtraCharCache.clear();
		_onlineExtraMeta.clear();
		_onlineExtraMetaCount = 0;
		_onlineRemoteCombos.clear();
		if (isOnline) {
			if (onlineBfSlot0Id.length > 0 && boyfriend != null) _onlinePlayerChars.set(onlineBfSlot0Id, boyfriend);
			if (onlineDadSlot0Id.length > 0 && dad != null) _onlinePlayerChars.set(onlineDadSlot0Id, dad);
		}
		if (isOnline && !isNotesOnlyMode()) {
			for (op in online.OnlineManager.getActivePlayers()) {
				if (op == null || op.slotIndex < 1) continue;
				var mainRef:CneCharacter = op.bfSide ? boyfriend : dad;
				var slTarget:CneStrumLine = getPrimaryOnlineStrumLine(op.bfSide ? PLAYER : OPPONENT);
				if (mainRef == null || slTarget == null) continue;
				var exSkin:String = (online.OnlineManager.matchAllowSkins && online.OnlineManager.shouldDisplayPlayerSkin(op.id) && op.skin != null) ? op.skin.trim() : '';
				var exPosKey:String = op.bfSide ? bfPosKey : dadPosKey;
				var exOrigName:String = op.bfSide ? bfOrigName : dadOrigName;
				var exChar = spawnCneCharWithOptionalSkin(exOrigName, exPosKey, 0, mainRef.isPlayer, exSkin);
				if (exChar == null) continue;
				var mb = CneCharacter.measureCneCharWorldBounds(mainRef);
				var eb = CneCharacter.measureCneCharWorldBounds(exChar);
				var mainW = (mb != null && mb.width > 40.0) ? mb.width : 300.0;
				var exW = (eb != null && eb.width > 40.0) ? eb.width : 280.0;
				var camZ = Math.max(0.45, Math.min(2.6, defaultCamZoom));
				var stepX = Math.max(72.0, Math.min(390.0, 170.0 / camZ));
				var shiftX:Float = op.slotIndex * stepX * (op.bfSide ? 1.0 : -1.0);
				var shiftY:Float = 0.0;
				var exDrag = online.OnlineManager.getLobbyCharOffset(op.id);
				exChar.x += shiftX + exDrag.ox;
				if (mb != null && eb != null && mb.height > 20.0 && eb.height > 20.0) {
					var mainBottomY:Float = mb.bottom;
					var exBottomY:Float = eb.bottom;
					exChar.y += (mainBottomY - exBottomY) + shiftY + exDrag.oy;
				} else {
					exChar.y += shiftY + exDrag.oy;
				}
				if (!exChar.onlineSkinLocked && exChar.curCharacter != null && exChar.curCharacter.length > 0) {
					var cMap = new Map<String, CneCharacter>();
					cMap.set(exChar.curCharacter, exChar);
					_onlineExtraCharCache.set(op.id, cMap);
				}
				var initMainCne:String = (mainRef.onlineSkinLocked && mainRef.onlineVirtualCharacter != null && mainRef.onlineVirtualCharacter.length > 0)
					? mainRef.onlineVirtualCharacter
					: mainRef.curCharacter;
				_onlineExtraMeta.set(op.id, {
					bfSide: op.bfSide,
					shiftX: shiftX + exDrag.ox,
					dragY: shiftY + exDrag.oy,
					posKey: exPosKey,
					lastRef: mainRef,
					lastCharName: initMainCne != null ? initMainCne : '',
					lastRefColor: mainRef.color
				});
				_onlineExtraMetaCount++;
				_onlineExtraChars.set(op.id, exChar);
				_onlinePlayerChars.set(op.id, exChar);
			}
		}

		if (generateContents) generatedMusic = true;
	}

	function buildHud() {
		var hudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		var barY = FlxG.height * 0.9;

		healthBarBG = new CneSprite(0, barY);
		if (CneAssets.exists(CnePaths.image('game/healthBar')))
			healthBarBG.loadSprite('game/healthBar');
		else
			healthBarBG.loadGraphic(Paths.image('healthBar'));
		healthBarBG.x = (hudW - healthBarBG.width) * 0.5;
		healthBarBG.scrollFactor.set();
		healthBarBG.cameras = [camHUD];
		add(healthBarBG);

		var oppCol:Int = (dad != null && dad.iconColor != null) ? dad.iconColor : 0xFFFF0000;
		var plrCol:Int = (boyfriend != null && boyfriend.iconColor != null) ? boyfriend.iconColor : 0xFF66FF33;
		var barW = Std.int(Math.max(10, healthBarBG.width - 8));
		var barH = Std.int(Math.max(6, healthBarBG.height - 8));

		healthBar = new CneHealthBar(healthBarBG.x + 4, healthBarBG.y + 4, RIGHT_TO_LEFT, barW, barH, this, 'health', minHealth, maxHealth);
		healthBar.scrollFactor.set();
		healthBar.createFilledBar(oppCol, plrCol);
		healthBar.cameras = [camHUD];
		add(healthBar);

		var p1Name = (boyfriend != null && boyfriend.icon != null) ? boyfriend.icon : ((boyfriend != null) ? boyfriend.curCharacter : 'bf');
		var p2Name = (dad != null && dad.icon != null) ? dad.icon : ((dad != null) ? dad.curCharacter : 'dad');
		iconP1 = new CneHealthIcon(p1Name, true);
		if (boyfriend != null && boyfriend.onlineSkinLocked) {
			if (boyfriend.onlineSkinIconPath != null && boyfriend.onlineSkinIconPath.length > 0)
				iconP1.setIconFromDiskPath(boyfriend.onlineSkinIconPath, p1Name);
			iconP1.onlineIconLocked = true;
		}
		iconP1.y = healthBar.y - (iconP1.height * 0.5);
		iconP1.cameras = [camHUD];
		add(iconP1);

		iconP2 = new CneHealthIcon(p2Name, false);
		if (dad != null && dad.onlineSkinLocked) {
			if (dad.onlineSkinIconPath != null && dad.onlineSkinIconPath.length > 0)
				iconP2.setIconFromDiskPath(dad.onlineSkinIconPath, p2Name);
			iconP2.onlineIconLocked = true;
		}
		iconP2.y = healthBar.y - (iconP2.height * 0.5);
		iconP2.cameras = [camHUD];
		add(iconP2);
		iconArray = [iconP1, iconP2];

		var fontPath = Paths.font('vcr.ttf');
		var statFieldW = Std.int(healthBarBG.width - 100);
		scoreTxt = new CneText(healthBarBG.x + 50, healthBarBG.y + 30, statFieldW, "Score:0", 16);
		scoreTxt.setFormat(fontPath, 16, FlxColor.WHITE, RIGHT, OUTLINE, FlxColor.BLACK);
		scoreTxt.borderSize = 1.25;
		scoreTxt.cameras = [camHUD];
		add(scoreTxt);

		missesTxt = new CneText(healthBarBG.x + 50, healthBarBG.y + 30, statFieldW, "Misses:0", 16);
		missesTxt.setFormat(fontPath, 16, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		missesTxt.borderSize = 1.25;
		missesTxt.cameras = [camHUD];
		add(missesTxt);

		accuracyTxt = new CneText(healthBarBG.x + 50, healthBarBG.y + 30, statFieldW, "Accuracy:-% - [N/A]", 16);
		accuracyTxt.setFormat(fontPath, 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		accuracyTxt.borderSize = 1.25;
		accuracyTxt.cameras = [camHUD];
		_accFormat = null;
		add(accuracyTxt);

		updateHealthBarUI(0.0);
		updateScoreText();
	}

	function setupAudio() {
		var metaInstSuf:String = (SONG != null && SONG.meta != null && SONG.meta.instSuffix != null && SONG.meta.instSuffix.length > 0) ? SONG.meta.instSuffix : null;
		var metaVocSuf:String = (SONG != null && SONG.meta != null && SONG.meta.vocalsSuffix != null && SONG.meta.vocalsSuffix.length > 0) ? SONG.meta.vocalsSuffix : null;
		var instPath = CnePaths.inst(curSong, difficulty, variation, metaInstSuf);
		var instSnd = CneAssets.getSound(instPath, true);
		if (instSnd != null) {
			inst = FlxG.sound.play(instSnd, 0.0, false);
			inst.pause();
			inst.onComplete = finishSong;
			FlxG.sound.music = inst;
			songLength = inst.length;
		} else {
			inst = new FlxSound();
			FlxG.sound.music = inst;
		}

		var needVoices = (SONG == null || SONG.meta == null || SONG.meta.needsVoices != false);
		if (needVoices) {
			var vocPath = CnePaths.voices(curSong, difficulty, metaVocSuf, variation);
			var vocSnd = CneAssets.getSound(vocPath, true);
			if (vocSnd != null) {
				vocals = new FlxSound().loadEmbedded(vocSnd);
				FlxG.sound.list.add(vocals);
			}
		}
		// Match CNE parity: vocals and strumLine.vocals are always non-null FlxSound instances
		if (vocals == null) {
			vocals = new FlxSound();
			FlxG.sound.list.add(vocals);
		}
		for (sl in strumLines.members) {
			if (sl == null) continue;
			if (sl.vocalsSuffix != null && sl.vocalsSuffix.length > 0 && needVoices) {
				var svPath = CnePaths.voices(curSong, difficulty, sl.vocalsSuffix, variation);
				var svSnd = CneAssets.getSound(svPath, true);
				if (svSnd != null) {
					sl.vocals = new FlxSound().loadEmbedded(svSnd);
					FlxG.sound.list.add(sl.vocals);
				}
			}
			if (sl.vocals == null) {
				sl.vocals = new FlxSound();
				FlxG.sound.list.add(sl.vocals);
			}
		}
	}

	function loadGameplayScripts() {
		var seen:Map<String, Bool> = new Map();
		inline function tryAdd(p:String) {
			if (p == null || p.length == 0) return;
			if (isNotesOnlyMode() && !isNotesOnlyAllowedCodenameScript(p)) return;
			var low = CneAssets.normId(p).toLowerCase();
			if (seen.exists(low) || !CneAssets.exists(p)) return;
			seen.set(low, true);
			scripts.add(new CneHScript(p));
		}
		inline function isScriptFile(entry:String):Bool {
			var low = entry.toLowerCase();
			return low.endsWith('.hx') || low.endsWith('.hscript') || low.endsWith('.hsc') || low.endsWith('.hxs');
		}
		inline function scanFolder(dir:String) {
			for (entry in CnePaths.getFolderContent(dir, true, MODS)) {
				var disk = CneAssets.getPath(entry);
				#if sys
				if (disk != null && FileSystem.exists(disk) && FileSystem.isDirectory(disk)) continue;
				#end
				if (isScriptFile(entry)) tryAdd(entry);
			}
		}

		// song-specific scripts load after so they can customize/hide HUD or override mod-wide setup
		scanFolder('data/charts');
		scanFolder('songs');
		scanFolder('songs/' + curSong + '/scripts');
		if (difficulty != null && difficulty.trim().length > 0)
			scanFolder('songs/' + curSong + '/scripts/' + difficulty);
		tryAdd(CnePaths.script('songs/' + curSong + '/script'));
		scanFolder('songs/' + curSong + '/events');

		var activeEvents:Map<String, Bool> = new Map();
		if (SONG != null && SONG.events != null) {
			for (ev in SONG.events) {
				if (ev != null && ev.name != null && ev.name.trim().length > 0)
					activeEvents.set(ev.name.trim().toLowerCase(), true);
			}
		}
		for (entry in CnePaths.getFolderContent('data/events', true, MODS)) {
			if (!isScriptFile(entry)) continue;
			var base = entry.split('/').pop();
			var dot = base.lastIndexOf('.');
			if (dot > 0) base = base.substr(0, dot);
			if (activeEvents.exists(base.toLowerCase())) tryAdd(entry);
		}

		var activeNoteTypes:Map<String, Bool> = new Map();
		if (SONG != null && SONG.noteTypes != null) {
			for (nt in SONG.noteTypes) {
				if (nt != null && nt.trim().length > 0) activeNoteTypes.set(nt.trim().toLowerCase(), true);
			}
		}
		for (entry in CnePaths.getFolderContent('data/notes', true, MODS)) {
			if (!isScriptFile(entry)) continue;
			var base = entry.split('/').pop();
			var dot = base.lastIndexOf('.');
			if (dot > 0) base = base.substr(0, dot);
			if (activeNoteTypes.exists(base.toLowerCase())) tryAdd(entry);
		}

		for (sl in strumLines.members) {
			if (sl == null || sl.characters == null) continue;
			for (ch in sl.characters) {
				if (ch == null || ch.curCharacter == null || ch.curCharacter.length == 0) continue;
				var cp = CnePaths.script('data/characters/' + ch.curCharacter);
				if (CneAssets.exists(cp)) {
					if (isNotesOnlyMode() && !isNotesOnlyAllowedCodenameScript(cp)) continue;
					var low = CneAssets.normId(cp).toLowerCase();
					if (seen.exists(low)) continue;
					seen.set(low, true);
					var chScript = new CneHScript(cp);
					scripts.add(chScript);
					chScript.interp.variables.set('this', ch);
				}
			}
		}
	}

	public function postCreate() {
		backend.DebugTrace.code('CNE:POST_IN');
		var preCamX:Float = (camFollow != null) ? camFollow.x : 0.0;
		var preCamY:Float = (camFollow != null) ? camFollow.y : 0.0;
		scripts.call('postCreate', []);
		CneGlobalScript.call('postCreate', []);
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();
		if (online.OnlineManager.isInMatch() && isOnlineModchartLocked())
			enforceOnlineModchartFairPlay(0.0, false);
		rescueOffscreenMiddleScrollStrums();
		initMiddleScrollCustomCamCenter();
		// Respect scripts that explicitly repositioned camFollow in postCreate (e.g. stage scripts overriding startCamPos)
		var scriptMovedCam:Bool = (camFollow != null && (Math.abs(camFollow.x - preCamX) > 0.01 || Math.abs(camFollow.y - preCamY) > 0.01));
		if (!scriptMovedCam) {
			if (stage != null && (stage.startCamPosX != null || stage.startCamPosY != null) && camFollow != null) {
				if (stage.startCamPosX != null) camFollow.x = stage.startCamPosX;
				if (stage.startCamPosY != null) camFollow.y = stage.startCamPosY;
			} else {
				moveCamera(curCameraTarget, true);
			}
		}
		if (camFollow != null && camFollowPos != null) camFollowPos.setPosition(camFollow.x, camFollow.y);
		if (camGame != null && camFollow != null) {
			camGame.focusOn(camFollow.getPosition());
			if (camGame.target != null) camGame.snapToTarget();
		}
		updateHealthBarUI(0.0);
		initOnlineIfActive();
		ensureOverlayCamerasOrder();
		online.competitive.CompetitiveReplay.activeRecorder = null;
		try {
			var cWatchingReplay = (host != null && @:privateAccess host._isWatchingReplay);
			var cOnline = online.OnlineManager.isInMatch();
			var cRoomOver = cOnline && (online.OnlineManager.matchOverchart > 0 || (online.OnlineManager.room != null && online.OnlineManager.room.overchart != null && online.OnlineManager.room.overchart > 0));
			if (!cWatchingReplay && !states.PlayState.chartingMode && !isBotplay() && !practiceMode && (!cOnline || (!isNotesOnlyMode() && !cRoomOver)) && _prePortCompCanon != null && _prePortCompHash != null && _prePortCompHash.length == 64) {
				var cMod = (CNECompact.activeMod != null) ? CNECompact.activeMod : '';
				var cDiff = (difficulty != null && difficulty.length > 0) ? difficulty : 'normal';
				var cSong = (SONG != null && SONG.meta != null && SONG.meta.name != null) ? SONG.meta.name : 'Unknown';
				var cLenMs = Std.int(Math.max(songLength, (inst != null && inst.length > 0) ? inst.length : 0.0));
				var cOpp = cOnline ? ((host != null) ? !host.onlinePlaysAsBF() : opponentMode) : opponentMode;
				var cMirror = cOnline ? online.OnlineManager.currentMatchMirrorUrl : '';
				var cKeys = (portedKeyCount > 0) ? portedKeyCount : keyCount;
				var cObj = CNECompact.toCanonicalSwagSong(SONG);
				online.competitive.CompetitiveReplay.activeRecorder = new online.competitive.CompetitiveReplay.CompetitiveRecorder(
					cObj, cSong, cDiff, cMod, cKeys, cOpp, '', cLenMs, _prePortCompCanon, _prePortCompHash, cOnline, cMirror
				);
			}
		} catch (_:Dynamic) {}
		#if mobile
		initAutoSpaceButton();
		syncVisibleTouchHitbox();
		#end
		if (!onlineWaitingStart) startCountdown();
		try {
			for (i in 0...strumLines.members.length) {
				var sl = strumLines.members[i];
				if (sl == null) continue;
				var chs = (sl.characters != null) ? [for (c in sl.characters) (c == null ? 'null' : c.curCharacter + '@' + Math.round(c.x) + ',' + Math.round(c.y) + ' vis=' + c.visible + ' a=' + c.alpha)] : [];
				var s0 = (sl.members != null && sl.members.length > 0) ? sl.members[0] : null;
				backend.DebugTrace.code('CNE:SL' + i, 'keys=' + sl.keyCount + ' strums=' + sl.members.length + ' s0=' + (s0 == null ? 'null' : Math.round(s0.x) + ',' + Math.round(s0.y) + ' vis=' + s0.visible + ' a=' + s0.alpha) + ' chars=[' + chs.join(' | ') + ']');
			}
			var gStr:String = (camGame == null) ? 'null' : ('scroll=' + (camGame.scroll != null ? Math.round(camGame.scroll.x) + ',' + Math.round(camGame.scroll.y) : 'null') + ' zoom=' + camGame.zoom + ' follow=' + (camGame.target != null));
			var hStr:String = (camHUD == null) ? 'null' : ('vis=' + camHUD.visible + ' a=' + camHUD.alpha + ' sz=' + camHUD.width + 'x' + camHUD.height);
			backend.DebugTrace.code('CNE:CAM', 'game[' + gStr + '] | hud[' + hStr + ']');
			ClientPrefs.applyFramerate();
			backend.DebugTrace.code('CNE:FPS', 'upd=' + FlxG.updateFramerate + ' draw=' + FlxG.drawFramerate + ' stage=' + (FlxG.stage != null ? Std.string(FlxG.stage.frameRate) : 'null') + ' unlock=' + (ClientPrefs.data != null && ClientPrefs.data.unlockFramerate));
		} catch (e:Dynamic) { backend.DebugTrace.code('CNE:DIAG_ERR', Std.string(e)); }
		backend.DebugTrace.code('CNE:POST_OUT');
	}

	function getTouchActionForLane(hb:mobile.TouchHitbox, lane:Int):String {
		if (hb == null || lane < 0 || lane >= 20) return null;
		#if mobile
		if (_activeTouchLanes != null && _activeTouchLanes.length > 0) {
			var slot = _activeTouchLanes.indexOf(lane);
			if (slot < 0) return null;
			var visKc = _activeTouchLanes.length;
			return (visKc <= 9) ? ManiaUtil.getKeysArray(visKc - 1)[slot] : ('codename_lane_' + slot);
		}
		#end
		var touchSlot = CneControlsProxy.getTouchSlotForLane(keyCount, lane);
		return (keyCount <= 9) ? ManiaUtil.getKeysArray(keyCount - 1)[touchSlot] : ('codename_lane_' + touchSlot);
	}

	#if mobile
	function syncVisibleTouchHitbox() {
		var hb = mobile.TouchHitbox.current;
		if (hb == null || strumLines == null || strumLines.members == null) return;
		if (portedKeyCount > 0) {
			_activeTouchLanes = null;
			_activeTouchVisMask = -1;
			_activeTouchKc = -1;
			_activeTouchCustom = false;
			_activeTouchLaneSig = '';
			return;
		}
		var targetRole:Int = opponentMode ? OPPONENT : PLAYER;
		var localSl:CneStrumLine = null;
		for (sl in strumLines.members) {
			if (sl == null || sl.cpu || sl.data == null || sl.members == null || sl.members.length == 0) continue;
			if (sl.data.type == targetRole) { localSl = sl; break; }
			if (localSl == null) localSl = sl;
		}
		if (localSl == null || localSl.members == null || localSl.members.length <= 4) {
			_activeTouchLanes = null;
			_activeTouchVisMask = -1;
			_activeTouchKc = -1;
			_activeTouchCustom = false;
			_activeTouchLaneSig = '';
			return;
		}
		var mLen:Int = localSl.members.length;
		var visMask:Int = 0;
		var visCount:Int = 0;
		var canMask:Bool = (mLen <= 30);
		var order = CneControlsProxy.customLaneOrderByKeyCount.get(localSl.keyCount);
		if (canMask) {
			for (i in 0...mLen) {
				var s = localSl.members[i];
				if (s != null && s.exists && s.visible && s.alpha > 0.05) {
					visMask |= (1 << i);
					visCount++;
				}
			}
			if (visCount == 0) return;
			var useCustomFast = (visCount == localSl.keyCount && order != null && order.length == localSl.keyCount);
			if (visMask == _activeTouchVisMask && localSl.keyCount == _activeTouchKc && hb.codenameKeyCount == visCount && useCustomFast == _activeTouchCustom) {
				if (useCustomFast) return;
				var orderSame = true;
				var lastLanes = _activeTouchLanes;
				var prevX:Float = -1e9;
				if (lastLanes != null && lastLanes.length == visCount) {
					for (lane in lastLanes) {
						var sa = localSl.members[lane];
						var sx:Float = (sa != null) ? sa.x : prevX;
						if (sx < prevX - 4.0) { orderSame = false; break; }
						prevX = sx;
					}
				} else {
					for (i in 0...mLen) {
						if ((visMask & (1 << i)) == 0) continue;
						var sa = localSl.members[i];
						var sx:Float = (sa != null) ? sa.x : prevX;
						if (sx < prevX - 4.0) { orderSame = false; break; }
						prevX = sx;
					}
				}
				if (orderSame) return;
			}
		}
		var vis:Array<Int> = [];
		for (i in 0...mLen) {
			if (canMask) {
				if ((visMask & (1 << i)) != 0) vis.push(i);
			} else {
				var s = localSl.members[i];
				if (s != null && s.exists && s.visible && s.alpha > 0.05) vis.push(i);
			}
		}
		if (vis.length == 0) return;

		var useCustomOrder = (vis.length == localSl.keyCount && order != null && order.length == localSl.keyCount);
		if (useCustomOrder) {
			vis = order.copy();
		} else {
			vis.sort(function(a:Int, b:Int):Int {
				var sa = localSl.members[a];
				var sb = localSl.members[b];
				var dx:Float = (sa != null && sb != null) ? (sa.x - sb.x) : 0.0;
				if (Math.abs(dx) > 4.0) return dx < 0 ? -1 : 1;
				return a - b;
			});
		}
		var isIdentityOrder = (vis.length == localSl.keyCount);
		if (isIdentityOrder) {
			for (i in 0...vis.length) if (vis[i] != i) { isIdentityOrder = false; break; }
		}
		_activeTouchVisMask = canMask ? visMask : -1;
		_activeTouchKc = localSl.keyCount;
		_activeTouchCustom = useCustomOrder;
		var sig = vis.join(',');
		if (sig == _activeTouchLaneSig && hb.codenameKeyCount == vis.length) {
			_activeTouchLanes = isIdentityOrder ? null : vis;
			return;
		}
		_activeTouchLaneSig = sig;
		_activeTouchLanes = isIdentityOrder ? null : vis;

		var pat = CneMultiKey.getPatternForCount(localSl.keyCount);
		var isStd4K = (vis.length == 4 && vis[0] == 0 && vis[1] == 1 && vis[2] == 2 && vis[3] == 3);
		var cols:Array<FlxColor> = [];
		var labels:Array<String> = [];
		for (lane in vis) {
			var dir:Int = isStd4K ? lane : ((lane < 4) ? lane : (pat[lane % pat.length] % 4));
			cols.push(switch (dir) {
				case 0: 0xFFC24B99;
				case 1: 0xFF00FFFF;
				case 2: 0xFF12FA05;
				default: 0xFFF9393F;
			});
			labels.push((!isStd4K && lane >= 4) ? ('E' + (lane - 3)) : switch (dir) {
				case 0: 'L';
				case 1: 'D';
				case 2: 'U';
				default: 'R';
			});
		}
		hb.setCodenameDynamicLayout(vis.length, cols, labels);
	}
	#end

	#if mobile
	function scriptsUseSpaceKey():Bool {
		if (scripts == null || scripts.scripts == null) return false;
		var spaceRe = ~/\bFlxG\.keys\.(?:justPressed|pressed|justReleased|anyJustPressed|anyPressed|anyJustReleased)\.SPACE\b|\bFlxG\.keys\.checkStatus\s*\([^)]*\bSPACE\b/;
		for (sc in scripts.scripts) {
			if (sc == null || !sc.active || sc.rawCode == null || sc.rawCode.indexOf('SPACE') < 0) continue;
			var stripped = ~/\/\*[\s\S]*?\*\//g.replace(sc.rawCode, '');
			stripped = ~/\/\/[^\n]*/g.replace(stripped, '');
			if (spaceRe.match(stripped)) return true;
		}
		return false;
	}

	function initAutoSpaceButton() {
		if (host == null || host.camMobile == null) return;
		if (mobile.TouchHitbox.hasExtraKey('SPACE') || mobile.TouchAuxButtons.hasKey('SPACE')) {
			backend.DebugTrace.code('CNE:AUTO_SPACE', 'skipped=manual_exists');
			return;
		}
		if (!scriptsUseSpaceKey()) return;
		if (isBotplay()) {
			backend.DebugTrace.code('CNE:AUTO_SPACE', 'detected=true shown=false(botplay)');
			return;
		}

		_autoSpaceW = 128.0;
		_autoSpaceH = 56.0;
		_autoSpaceX = FlxG.width - _autoSpaceW - 22.0;
		_autoSpaceY = FlxG.height - _autoSpaceH - 120.0;

		var bmp = new openfl.display.BitmapData(Std.int(_autoSpaceW), Std.int(_autoSpaceH), true, 0x00000000);
		var shp = new openfl.display.Shape();
		shp.graphics.beginFill(0x181C28, 0.52);
		shp.graphics.lineStyle(2.0, 0xFFFFFF, 0.55);
		shp.graphics.drawRoundRect(2, 2, _autoSpaceW - 4, _autoSpaceH - 4, 20, 20);
		shp.graphics.endFill();
		bmp.draw(shp, null, null, null, null, true);

		_autoSpaceBg = new FlxSprite(_autoSpaceX, _autoSpaceY).loadGraphic(FlxGraphic.fromBitmapData(bmp, false, '__cne_auto_space_btn', true));
		_autoSpaceBg.scrollFactor.set();
		_autoSpaceBg.cameras = [host.camMobile];
		_autoSpaceBg.alpha = 0.72;
		host.add(_autoSpaceBg);

		_autoSpaceTxt = new FlxText(_autoSpaceX, _autoSpaceY + (_autoSpaceH - 22) * 0.5, _autoSpaceW, 'SPACE', 18);
		_autoSpaceTxt.setFormat(Paths.font('vcr.ttf'), 18, 0xFFFFFFFF, CENTER);
		_autoSpaceTxt.scrollFactor.set();
		_autoSpaceTxt.cameras = [host.camMobile];
		host.add(_autoSpaceTxt);
		backend.DebugTrace.code('CNE:AUTO_SPACE', 'enabled');
	}

	@:access(flixel.input.FlxKeyManager)
	function setAutoSpaceFlxKey(down:Bool) {
		if (FlxG.keys == null) return;
		var key = FlxG.keys.getKey(FlxKey.SPACE);
		if (key == null) return;
		if (down) {
			if (!key.pressed) {
				key.press();
				key.last = key.current;
			}
		} else {
			if (key.pressed) {
				key.release();
				key.last = key.current;
			}
		}
	}

	function updateAutoSpaceButton() {
		if (_autoSpaceBg == null || host == null || host.camMobile == null || paused || host.subState != null) {
			if (_autoSpaceHeld) {
				_autoSpaceHeld = false;
				setAutoSpaceFlxKey(false);
				if (_autoSpaceBg != null) _autoSpaceBg.alpha = 0.72;
			}
			return;
		}
		var down = false;
		#if FLX_TOUCH
		for (touch in FlxG.touches.list) {
			if (touch == null || !(touch.pressed || touch.justPressed)) continue;
			var sp = touch.getScreenPosition(host.camMobile);
			if (sp.x >= _autoSpaceX - 10 && sp.x <= _autoSpaceX + _autoSpaceW + 10
				&& sp.y >= _autoSpaceY - 10 && sp.y <= _autoSpaceY + _autoSpaceH + 10) {
				down = true;
				break;
			}
		}
		#end
		if (down != _autoSpaceHeld) {
			_autoSpaceHeld = down;
			setAutoSpaceFlxKey(down);
			_autoSpaceBg.alpha = down ? 1.0 : 0.72;
		}
	}

	@:access(flixel.input.FlxKeyManager)
	function destroyAutoSpaceButton() {
		if (_autoSpaceHeld) {
			_autoSpaceHeld = false;
			if (FlxG.keys != null) {
				var key = FlxG.keys.getKey(FlxKey.SPACE);
				if (key != null && key.pressed) key.reset();
			}
		}
		if (_autoSpaceBg != null) {
			if (host != null) host.remove(_autoSpaceBg, true);
			_autoSpaceBg.destroy();
			_autoSpaceBg = null;
		}
		if (_autoSpaceTxt != null) {
			if (host != null) host.remove(_autoSpaceTxt, true);
			_autoSpaceTxt.destroy();
			_autoSpaceTxt = null;
		}
	}
	#end

	function stopAllAudio() {
		if (inst != null) inst.stop();
		if (vocals != null) vocals.stop();
		if (_missSnd != null) _missSnd.stop();
		if (strumLines != null && strumLines.members != null) {
			for (sl in strumLines.members) {
				if (sl != null && sl.vocals != null) sl.vocals.stop();
			}
		}
	}

	function clearAllCameraFilters() {
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (cam in FlxG.cameras.list)
				if (cam != null) cam.setFilters([]);
		}
		if (FlxG.game != null) FlxG.game.setFilters([]);
	}

	inline function getPrimaryOnlineStrumLine(role:Int):CneStrumLine {
		var cached = (role == PLAYER) ? _onlinePrimaryPlrLine : ((role == OPPONENT) ? _onlinePrimaryOppLine : null);
		return (cached != null) ? cached : getStrumLineByRole(role);
	}

	inline function isRemoteOpponentStrumLine(sl:CneStrumLine):Bool {
		if (sl == null || !sl.cpu || sl.data == null) return false;
		if (!online.OnlineManager.isInMatch() || !online.OnlineManager.hasRemoteOpponent()) return false;
		var target = getPrimaryOnlineStrumLine(opponentMode ? PLAYER : OPPONENT);
		return (target != null) ? (sl == target) : (sl.data.type == (opponentMode ? PLAYER : OPPONENT));
	}

	// Keep online chat toast camera above stage/character cameras (below camHUD) and keep
	// camHitbox/camMobile strictly at the top even when CNE scripts remove/re-add cameras.
	function ensureOverlayCamerasOrder() {
		if (host == null || host.paused || host.subState != null) return;
		if (FlxG.cameras == null || FlxG.cameras.list == null) return;
		var list = FlxG.cameras.list;
		if (list.length == 0) return;

		@:privateAccess {
			var chatCam = host.camOnlineChat;
			var hudCam = host.camHUD;
			var gameCam = host.camGame;
			if (chatCam != null && hudCam != null) {
				var chatIdx = list.indexOf(chatCam);
				var hudIdx = list.indexOf(hudCam);
				var gameIdx = (gameCam != null) ? list.indexOf(gameCam) : -1;
				if (chatIdx >= 0 && hudIdx >= 0 && hudIdx > gameIdx && chatIdx != hudIdx - 1) {
					var tail:Array<FlxCamera> = [];
					var tailDefs:Array<Bool> = [];
					for (i in hudIdx...list.length) {
						var c = list[i];
						if (c == null || c == chatCam || c == host.camHitbox || c == host.camMobile) continue;
						tail.push(c);
						tailDefs.push(FlxG.cameras.defaults != null && FlxG.cameras.defaults.contains(c));
					}
					FlxG.cameras.remove(chatCam, false);
					for (c in tail) FlxG.cameras.remove(c, false);
					FlxG.cameras.add(chatCam, false);
					for (i in 0...tail.length) FlxG.cameras.add(tail[i], tailDefs[i]);
				}
			}

			var mobCam = host.camMobile;
			if (mobCam != null && list.indexOf(mobCam) >= 0) {
				var hitCam = host.camHitbox;
				if (hitCam != null && list.indexOf(hitCam) >= 0) {
					if (list.length < 2 || list[list.length - 2] != hitCam || list[list.length - 1] != mobCam) {
						FlxG.cameras.remove(hitCam, false);
						FlxG.cameras.remove(mobCam, false);
						FlxG.cameras.add(hitCam, false);
						FlxG.cameras.add(mobCam, false);
					}
				} else if (list[list.length - 1] != mobCam) {
					FlxG.cameras.remove(mobCam, false);
					FlxG.cameras.add(mobCam, false);
				}
			}
		}
	}

	inline function getLocalOnlineChar():CneCharacter {
		return opponentMode ? dad : boyfriend;
	}

	inline function getOnlineCharBySide(isBf:Bool):CneCharacter {
		return isBf ? boyfriend : dad;
	}

	function resolveOnlineChatAnchor(playerId:String):Null<online.OnlineInGameChat.InGameSpeakerAnchor> {
		if (playerId == null || playerId.length == 0 || camGame == null) return null;
		var isBf:Bool = !opponentMode;
		var isSpec = false;
		var live = online.OnlineManager.liveScores.get(playerId);
		if (live != null) {
			isBf = live.bfSide;
		} else if (online.OnlineManager.room != null && online.OnlineManager.room.members != null) {
			for (m in online.OnlineManager.room.members) {
				if (m != null && m.id == playerId) {
					if (m.isSpectator) isSpec = true;
					isBf = m.bfSide;
					break;
				}
			}
		}
		if (isSpec) return null;
		var ch = getOnlineCharBySide(isBf);
		if (ch == null) return null;
		var wx:Float;
		var wy:Float;
		var sb = ch.getSkinWorldBounds();
		if (sb != null) {
			wx = (sb.left + sb.right) * 0.5;
			wy = sb.top + Math.min(24.0, sb.height * 0.06);
		} else {
			var visW:Float = (ch.frameWidth > 0) ? (ch.frameWidth * Math.abs(ch.scale.x)) : ch.width;
			var visH:Float = (ch.frameHeight > 0) ? (ch.frameHeight * Math.abs(ch.scale.y)) : ch.height;
			var visLeft:Float = ch.x - ch.offset.x + ch.origin.x * (1.0 - ch.scale.x);
			var visTop:Float = ch.y - ch.offset.y + ch.origin.y * (1.0 - ch.scale.y);
			wx = visLeft + visW * 0.5;
			wy = visTop + Math.min(24.0, visH * 0.06);
		}
		var sx = (wx - camGame.scroll.x - camGame.width * 0.5) * camGame.zoom + camGame.width * 0.5 + camGame.x;
		var sy = (wy - camGame.scroll.y - camGame.height * 0.5) * camGame.zoom + camGame.height * 0.5 + camGame.y;
		return {x: sx, y: sy, bfSide: isBf};
	}

	function collectCneCharAnimNames(ch:CneCharacter):Array<String> {
		var out:Array<String> = [];
		if (ch == null) return out;
		if (ch.onlineSkinDelegate != null) {
			if (ch.onlineSkinDelegate.animOffsets != null) {
				for (k in ch.onlineSkinDelegate.animOffsets.keys())
					if (k != null && k.length > 0 && ch.onlineSkinDelegate.hasAnimation(k) && out.indexOf(k) < 0)
						out.push(k);
			}
			return out;
		}
		if (ch.animation != null) {
			var list = ch.animation.getNameList();
			if (list != null) {
				for (n in list) if (n != null && n.length > 0 && out.indexOf(n) < 0) out.push(n);
			}
		}
		if (ch.animOffsets != null) {
			for (k in ch.animOffsets.keys())
				if (k != null && k.length > 0 && ch.hasAnim(k) && out.indexOf(k) < 0) out.push(k);
		}
		return out;
	}

	static function estimateCneAnimDuration(ch:CneCharacter, animName:String):Float {
		if (ch == null || animName == null) return 1.25;
		try {
			if (ch.onlineSkinDelegate != null) {
				var d = ch.onlineSkinDelegate;
				if (!d.isAnimateAtlas && d.animation != null) {
					var da = d.animation.getByName(animName);
					if (da != null) {
						if (da.looped) return 2.2;
						var fps:Float = (da.frameRate > 1) ? da.frameRate : 24.0;
						return Math.max(0.65, Math.min(3.6, (da.numFrames / fps) + 0.18));
					}
				}
				return 1.25;
			}
			if (ch.animation != null) {
				var a = ch.animation.getByName(animName);
				if (a != null) {
					if (a.looped) return 2.2;
					var fps:Float = (a.frameRate > 1) ? a.frameRate : 24.0;
					var dur = (a.numFrames / fps) + 0.18;
					return Math.max(0.65, Math.min(3.6, dur));
				}
			}
		} catch (_:Dynamic) {}
		return 1.25;
	}

	function toggleOnlineEmoteWheel() {
		if (host == null) return;
		@:privateAccess {
			if (host.onlineEmoteWheel == null || isNotesOnlyMode() || paused || host.subState != null || endingSong || online.OnlineManager.isLocalSpectator())
				return;
			if (host.onlineEmoteWheel.isOpen) {
				host.onlineEmoteWheel.close();
				return;
			}
			var ch = getLocalOnlineChar();
			if (ch == null) return;
			host.onlineEmoteWheel.openForNames(collectCneCharAnimNames(ch));
		}
	}

	function triggerLocalOnlineEmote(animName:String) {
		if (animName == null) return;
		var clean = animName.trim();
		if (clean.length == 0 || clean.length > 48) return;
		var ch = getLocalOnlineChar();
		if (ch == null || !ch.hasAnim(clean)) return;
		ch.playAnim(clean, true, 'EMOTE');
		ch.lastAnimContext = 'EMOTE';
		ch.heyTimer = estimateCneAnimDuration(ch, clean);
		if (online.OnlineManager.isInMatch()) online.OnlineManager.sendLobbyEmote(clean);
	}

	function handleRemoteMatchEmote(fromId:String, animName:String) {
		if (isNotesOnlyMode() || fromId == null || fromId.length == 0 || animName == null) return;
		var clean = animName.trim();
		if (clean.length == 0) return;
		var fromBf = opponentMode;
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null) {
			for (m in online.OnlineManager.room.members) {
				if (m != null && m.id == fromId) {
					fromBf = m.bfSide;
					break;
				}
			}
		}
		var ch = getOnlineCharBySide(fromBf);
		if (ch != null && ch.hasAnim(clean)) {
			ch.playAnim(clean, true, 'EMOTE');
			ch.lastAnimContext = 'EMOTE';
			ch.heyTimer = estimateCneAnimDuration(ch, clean);
		}
	}

	function populateOnlineResultsChars() {
		var bfCharName:String = (boyfriend != null && boyfriend.curCharacter != null) ? boyfriend.curCharacter : '';
		var dadCharName:String = (dad != null && dad.curCharacter != null) ? dad.curCharacter : '';
		var bfSongCharName:String = (boyfriend != null && boyfriend.onlineVirtualCharacter != null && boyfriend.onlineVirtualCharacter.length > 0) ? boyfriend.onlineVirtualCharacter : bfCharName;
		var dadSongCharName:String = (dad != null && dad.onlineVirtualCharacter != null && dad.onlineVirtualCharacter.length > 0) ? dad.onlineVirtualCharacter : dadCharName;
		var bfIconName:String = (iconP1 != null && iconP1.curCharacter != null) ? iconP1.curCharacter : (boyfriend != null ? boyfriend.getIcon() : '');
		var dadIconName:String = (iconP2 != null && iconP2.curCharacter != null) ? iconP2.curCharacter : (dad != null ? dad.getIcon() : '');
		online.OnlineManager.lastMatchBfChar = bfCharName;
		online.OnlineManager.lastMatchDadChar = dadCharName;
		online.OnlineManager.lastMatchBfIcon = bfIconName;
		online.OnlineManager.lastMatchDadIcon = dadIconName;
		online.OnlineManager.lastMatchBfIconPath = (iconP1 != null && iconP1.resolvedDiskPath != null) ? iconP1.resolvedDiskPath : '';
		online.OnlineManager.lastMatchDadIconPath = (iconP2 != null && iconP2.resolvedDiskPath != null) ? iconP2.resolvedDiskPath : '';
		online.OnlineManager.lastMatchSongBfChar = bfSongCharName;
		online.OnlineManager.lastMatchSongDadChar = dadSongCharName;
		online.OnlineManager.lastMatchSongBfIcon = bfIconName;
		online.OnlineManager.lastMatchSongDadIcon = dadIconName;
	}

	public function initSoloEmoteWheelIfEnabled() {
		if (online.OnlineManager.isInMatch() || isNotesOnlyMode() || !backend.ClientPrefs.data.singleplayerEmoteWheel || host == null) return;
		@:privateAccess {
			if (host.onlineEmoteWheel != null || host.soloEmoteBtn != null) return;
			var uiCam:FlxCamera = (host.camMobile != null) ? host.camMobile : camHUD;
			host.onlineEmoteWheel = new online.OnlineEmoteWheel(uiCam, function(animName:String) {
				triggerLocalOnlineEmote(animName);
			});
			host.add(host.onlineEmoteWheel);
			host.soloEmoteBtn = new online.OnlineEmoteWheel.SoloEmoteButton(uiCam, toggleOnlineEmoteWheel);
			host.add(host.soloEmoteBtn);
		}
	}

	function initOnlineIfActive() {
		if (!online.OnlineManager.isInMatch()) return;
		if (!isNotesOnlyMode()) {
			if (boyfriend != null && boyfriend.onlineSkinLocked) _onlineLockedBfChar = boyfriend;
			if (dad != null && dad.onlineSkinLocked) _onlineLockedDadChar = dad;
		}
		if (host != null) {
			@:privateAccess {
				var uiCam:FlxCamera = (host.camMobile != null) ? host.camMobile : camHUD;
				var chatCam:FlxCamera = (host.camOnlineChat != null) ? host.camOnlineChat : uiCam;

				var boardX:Float = 14;
				var anchorBot:Bool = false;
				var boardY:Float = 14;
				host.onlineLeaderboard = new online.OnlineLeaderboardHud(boardX, boardY, uiCam, anchorBot, false);
				host.add(host.onlineLeaderboard);
				host.onlineLeaderboard.refresh(songScore);

				host.initOnlineWaitBanner(uiCam);

				var showPcPause:Bool = (mobile.TouchHitbox.current == null);
				host.onlineChat = new online.OnlineInGameChat(uiCam, showPcPause, function() {
					if (host.subState == null && !host.transitioning && canPause)
						host.openPauseMenu();
				}, resolveOnlineChatAnchor, host.onlineLeaderboard, chatCam);
				host.add(host.onlineChat);

				if (!isNotesOnlyMode() && !online.OnlineManager.isLocalSpectator()) {
					host.onlineEmoteWheel = new online.OnlineEmoteWheel(uiCam, function(animName:String) {
						triggerLocalOnlineEmote(animName);
					});
					host.add(host.onlineEmoteWheel);
					host.onlineChat.setEmoteHandler(toggleOnlineEmoteWheel);
				}
			}
		}

		onlineWaitingStart = true;
		_onlineTargetStartLocalMs = 0.0;
		_onlineEndedSent = false;
		_onlineWaitEndElapsed = 0.0;
		_onlineWaitLastSec = -1;
		online.OnlineManager.requestClockSyncBurst(3);

		online.OnlineManager.onReadyProgress = function(readyCount:Int, totalCount:Int) {
			if (host != null && onlineWaitingStart && totalCount > 0) {
				@:privateAccess host.setOnlineWaitReadyProgress(readyCount, totalCount);
			}
		};
		online.OnlineManager.onStartSong = function(msg:Dynamic) {
			if (!onlineWaitingStart) return;
			var nowLocal:Float = online.OnlineManager.localMonotonicMs();
			var scheduledServerMs:Float = (msg != null) ? online.OnlineManager.parseFloatField(msg.startAtServerMs, -1.0) : -1.0;
			var fallbackDelayMs:Float = (msg != null) ? online.OnlineManager.parseFloatField(msg.startDelayMs, 0.0) : 0.0;
			if (fallbackDelayMs < 0) fallbackDelayMs = 0;
			if (fallbackDelayMs > 1500) fallbackDelayMs = 1500;
			if (scheduledServerMs > 1000000000000.0 && online.OnlineManager.hasServerClockSync()) {
				var deltaMs:Float = scheduledServerMs - online.OnlineManager.getServerTimeMs();
				if (deltaMs < -1500.0) deltaMs = 0.0;
				else if (deltaMs > 1800.0) deltaMs = 1800.0;
				_onlineTargetStartLocalMs = nowLocal + deltaMs;
			} else {
				_onlineTargetStartLocalMs = nowLocal + fallbackDelayMs;
			}
			if (host != null) {
				var initRem:Float = _onlineTargetStartLocalMs - nowLocal;
				@:privateAccess {
					if (initRem > 25.0)
						host.setOnlineWaitCountdown(initRem);
					else
						host.setOnlineWaitBannerVisible(false, false);
				}
			}
			if (_onlineTargetStartLocalMs <= nowLocal + 12.0) {
				onlineWaitingStart = false;
				_onlineTargetStartLocalMs = 0.0;
				if (host != null) @:privateAccess host._onlineWaitVisibleTarget = false;
				if (!startedCountdown) startCountdown();
			}
		};
		online.OnlineManager.onRemoteNoteHit = function(d:Dynamic) {
			if (d == null) return;
			var fromId:String = (d.from != null) ? Std.string(d.from) : '';
			var effBf:Bool = (d.bfSide == null) ? !online.OnlineManager.playsAsBF() : (d.bfSide == true);
			var isOppositeSide:Bool = (effBf != online.OnlineManager.playsAsBF());
			var isSus:Bool = (d.sus == true);
			var raw:Int = Std.int(d.data != null ? d.data : 0);
			var remoteChar:CneCharacter = (fromId.length > 0) ? _onlinePlayerChars.get(fromId) : null;
			var isExtraRemote:Bool = (fromId.length > 0 && _onlineExtraChars.exists(fromId));

			if (isOppositeSide) {
				var oppLine = getPrimaryOnlineStrumLine(opponentMode ? PLAYER : OPPONENT);
				if (oppLine != null && oppLine.keyCount > 0 && oppLine.members != null && oppLine.members.length > 0) {
					var nid:Int = ((raw % oppLine.keyCount) + oppLine.keyCount) % oppLine.keyCount;
					var oppMainChar:CneCharacter = (isExtraRemote && remoteChar != null)
						? remoteChar
						: ((oppLine.characters != null && oppLine.characters.length > 0) ? oppLine.characters[0] : null);
					var dir = CneMultiKey.resolveSingDirection(oppLine, nid, oppMainChar);
					if (isExtraRemote && remoteChar != null) {
						remoteChar.sing(dir, oppLine.altAnim, 'SING', true);
						if (oppLine.vocals != null) oppLine.vocals.volume = 1.0;
					} else {
						var nTime:Float = (d.time != null) ? Std.parseFloat(Std.string(d.time)) : -1.0;
						var matched:CneNote = null;
						var bestDiff:Float = 999999.0;
						if (oppLine.notes != null && oppLine.notes.members != null && nTime >= 0) {
							for (cand in oppLine.notes.members) {
								if (cand == null || !cand.exists || cand.wasGoodHit || cand.onlinePendingHit) continue;
								var cLane:Int = ((cand.noteData % oppLine.keyCount) + oppLine.keyCount) % oppLine.keyCount;
								if (cLane == nid && cand.isSustainNote == isSus) {
									var dt:Float = Math.abs(cand.strumTime - nTime);
									if (dt < 340.0 && dt < bestDiff) {
										bestDiff = dt;
										matched = cand;
									}
								}
							}
						}
						if (matched != null) {
							if (matched.strumTime - CneConductor.songPosition > 90.0) {
								matched.onlinePendingHit = true;
							} else {
								registerNoteHit(oppLine, matched, false);
							}
						} else {
							var st = (nid < oppLine.members.length) ? oppLine.members[nid] : null;
							if (st != null) st.press(isSus ? 0.1 : 0.15);
							for (c in oppLine.characters) if (c != null) c.sing(dir, oppLine.altAnim, 'SING', true);
							if (oppLine.vocals != null) oppLine.vocals.volume = 1.0;
						}
					}
				}
			} else if (remoteChar != null) {
				var myLine = getPrimaryOnlineStrumLine(opponentMode ? OPPONENT : PLAYER);
				var kc:Int = (myLine != null && myLine.keyCount > 0) ? myLine.keyCount : 4;
				var nid:Int = ((raw % kc) + kc) % kc;
				var dir = CneMultiKey.resolveSingDirection(myLine, nid, remoteChar);
				remoteChar.sing(dir, (myLine != null) ? myLine.altAnim : '', 'SING', true);
			}

			if (!isSus) {
				var pKey:String = (fromId.length > 0) ? fromId : '__opp__';
				var pCombo:Int = (_onlineRemoteCombos.exists(pKey) ? _onlineRemoteCombos.get(pKey) : 0) + 1;
				if (pCombo > 9999) pCombo = 9999;
				_onlineRemoteCombos.set(pKey, pCombo);
				var nRating:String = (d.rating != null && Std.string(d.rating).length > 0) ? Std.string(d.rating) : 'sick';
				popRemoteJudgement(nRating, pCombo, fromId, effBf);
			}
			if (host != null) @:privateAccess if (host.onlineLeaderboard != null) host.onlineLeaderboard.markDirty();
		};
		online.OnlineManager.onRemoteNoteMiss = function(d:Dynamic) {
			if (d == null) return;
			var fromId:String = (d.from != null) ? Std.string(d.from) : '';
			var effBf:Bool = (d.bfSide == null) ? !online.OnlineManager.playsAsBF() : (d.bfSide == true);
			var isOppositeSide:Bool = (effBf != online.OnlineManager.playsAsBF());
			var raw:Int = Std.int(d.data != null ? d.data : 0);
			var pKey:String = (fromId.length > 0) ? fromId : '__opp__';
			_onlineRemoteCombos.set(pKey, 0);
			var remoteChar:CneCharacter = (fromId.length > 0) ? _onlinePlayerChars.get(fromId) : null;
			var isExtraRemote:Bool = (fromId.length > 0 && _onlineExtraChars.exists(fromId));

			if (isOppositeSide) {
				var oppLine = getPrimaryOnlineStrumLine(opponentMode ? PLAYER : OPPONENT);
				if (oppLine != null && oppLine.keyCount > 0) {
					var nid:Int = ((raw % oppLine.keyCount) + oppLine.keyCount) % oppLine.keyCount;
					var oppMainChar:CneCharacter = (isExtraRemote && remoteChar != null)
						? remoteChar
						: ((oppLine.characters != null && oppLine.characters.length > 0) ? oppLine.characters[0] : null);
					var dir = CneMultiKey.resolveSingDirection(oppLine, nid, oppMainChar);
					if (isExtraRemote && remoteChar != null) {
						remoteChar.playSingAnim(dir, '', 'MISS', true);
					} else {
						var isSus:Bool = (d.sus == true);
						var nTime:Float = (d.time != null) ? Std.parseFloat(Std.string(d.time)) : -1.0;
						if (oppLine.notes != null && oppLine.notes.members != null && nTime >= 0) {
							for (cand in oppLine.notes.members) {
								if (cand == null || !cand.exists || cand.wasGoodHit) continue;
								var cLane:Int = ((cand.noteData % oppLine.keyCount) + oppLine.keyCount) % oppLine.keyCount;
								if (cLane == nid && cand.isSustainNote == isSus && Math.abs(cand.strumTime - nTime) < 120.0) {
									cand.tooLate = true;
									if (!cand.isSustainNote) oppLine.deleteNote(cand);
									break;
								}
							}
						}
						if (oppLine.members != null && nid < oppLine.members.length) {
							var st = oppLine.members[nid];
							if (st != null && _activeHoldCovers.exists(st)) endVSliceHoldCover(st, false);
						}
						if (oppLine.vocals != null) oppLine.vocals.volume = 0.0;
						for (c in oppLine.characters) if (c != null) c.playSingAnim(dir, '', 'MISS', true);
					}
				}
			} else if (remoteChar != null) {
				var myLine = getPrimaryOnlineStrumLine(opponentMode ? OPPONENT : PLAYER);
				var kc:Int = (myLine != null && myLine.keyCount > 0) ? myLine.keyCount : 4;
				var nid:Int = ((raw % kc) + kc) % kc;
				var dir = CneMultiKey.resolveSingDirection(myLine, nid, remoteChar);
				remoteChar.playSingAnim(dir, '', 'MISS', true);
			}
			if (host != null) @:privateAccess if (host.onlineLeaderboard != null) host.onlineLeaderboard.markDirty();
		};
		online.OnlineManager.onRemoteStrumPlay = function(d:Dynamic) {
			if (d == null || d.anim == null || d.data == null) return;
			var fromId:String = (d.from != null) ? Std.string(d.from) : '';
			if (fromId.length > 0 && _onlineExtraChars.exists(fromId)) return;
			var isOppositeSide:Bool = (d.bfSide == null) ? true : ((d.bfSide == true) != online.OnlineManager.playsAsBF());
			if (!isOppositeSide) return;
			var oppLine = getPrimaryOnlineStrumLine(opponentMode ? PLAYER : OPPONENT);
			if (oppLine == null || oppLine.members == null || oppLine.members.length == 0) return;
			var raw:Int = Std.int(d.data);
			var nid:Int = ((raw % oppLine.members.length) + oppLine.members.length) % oppLine.members.length;
			var st = oppLine.members[nid];
			if (st == null) return;
			var animName = Std.string(d.anim);
			if (animName == 'pressed' && st.getAnimName() == 'confirm' && st.animation != null && st.animation.curAnim != null && !st.animation.curAnim.finished)
				return;
			st.playAnim(animName, true);
		};
		online.OnlineManager.onMatchEmote = handleRemoteMatchEmote;
		online.OnlineManager.onRemoteFpsUpdate = function() {
			if (host != null) @:privateAccess if (host.onlineLeaderboard != null) host.onlineLeaderboard.markDirty();
		};
		online.OnlineManager.onClockSync = function(d:Dynamic) {
			if (d != null && d.pos != null && !startingSong) {
				var target:Float = d.pos * 1.0;
				if (!Math.isNaN(target) && Math.abs(CneConductor.songPosition - target) > 45.0) {
					if (inst != null) {
						var clamped = Math.max(0.0, (inst.length > 0) ? Math.min(target, inst.length) : target);
						inst.time = clamped;
						CneConductor.songPosition = clamped;
					} else {
						CneConductor.songPosition = target;
					}
					resyncVocals();
				}
			}
		};
		online.OnlineManager.onServerUpdate = function(latestVer:String, midSong:Bool) {
			if (!midSong && (host == null || !host.transitioning)) {
				online.OnlineManager.pendingServerUpdateVersion = (latestVer != null && latestVer.length > 0) ? latestVer : 'latest';
				if (host != null) {
					host.transitioning = true;
					host.canResync = false;
					host.persistentUpdate = false;
				}
				endingSong = true;
				FlxTimer.globalManager.clear();
				FlxTween.globalManager.clear();
				clearAllCameraFilters();
				stopAllAudio();
				CNECompact.clearPendingSong();
				online.OnlineManager.clearGameplayCallbacks();
				Paths.playMenuMusic();
				MusicBeatState.switchState(new online.states.OnlineMenuState(''));
			}
		};
		online.OnlineManager.onMatchResults = function(res:online.OnlineManager.OnlineMatchResultsData) {
			if (host != null && host.transitioning) return;
			if (host != null) {
				host.transitioning = true;
				host.canResync = false;
				host.canPause = false;
				host.endingSong = true;
			}
			endingSong = true;
			populateOnlineResultsChars();
			FlxTimer.globalManager.clear();
			FlxTween.globalManager.clear();
			clearAllCameraFilters();
			stopAllAudio();
			CNECompact.clearPendingSong();
			online.OnlineManager.clearGameplayCallbacks();
			if (host != null) host.persistentUpdate = false;
			flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
			flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new online.states.OnlineResultsState(res));
		};
		online.OnlineManager.onReturnLobby = function(reason:String) {
			if (host != null && host.transitioning) return;
			if (host != null) {
				host.transitioning = true;
				host.canResync = false;
				host.persistentUpdate = false;
			}
			endingSong = true;
			FlxTimer.globalManager.clear();
			FlxTween.globalManager.clear();
			clearAllCameraFilters();
			stopAllAudio();
			CNECompact.clearPendingSong();
			online.OnlineManager.clearGameplayCallbacks();
			Paths.playMenuMusic();
			if (online.OnlineManager.connected && online.OnlineManager.room != null)
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			else
				MusicBeatState.switchState(new online.states.OnlineMenuState(reason));
		};
		if (!onlineReadySent) {
			onlineReadySent = true;
			var bufferedStart = online.OnlineManager.consumeBufferedStartSong();
			if (bufferedStart != null && online.OnlineManager.onStartSong != null)
				online.OnlineManager.onStartSong(bufferedStart);
			else
				online.OnlineManager.sendPlayerReady();
		}
	}

	function updateOnlineMatchLoop(elapsed:Float) {
		if (!online.OnlineManager.isInMatch() || host == null) return;
		@:privateAccess {
			if (onlineWaitingStart && _onlineTargetStartLocalMs > 0) {
				var remMs:Float = _onlineTargetStartLocalMs - online.OnlineManager.localMonotonicMs();
				if (remMs > 0) {
					host.setOnlineWaitCountdown(remMs);
				} else {
					onlineWaitingStart = false;
					_onlineTargetStartLocalMs = 0.0;
					host._onlineWaitVisibleTarget = false;
					if (!startedCountdown) startCountdown();
				}
			}
			host.updateOnlineWaitBanner(elapsed);
			if (host.onlineLeaderboard != null)
				host.onlineLeaderboard.flushIfDue(songScore, null, 0.10);
		}
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null) {
			var membersList = online.OnlineManager.room.members;
			var panChanged = false;
			var mIdx = 0;
			for (vm in membersList) {
				if (vm == null || vm.id == null || vm.id == online.OnlineManager.myId) continue;
				if (mIdx >= _onlineVoicePanIds.length || _onlineVoicePanIds[mIdx] != vm.id || _onlineVoicePanSides[mIdx] != vm.bfSide)
					panChanged = true;
				mIdx++;
			}
			if (mIdx != _onlineVoicePanIds.length) panChanged = true;
			if (panChanged) {
				_onlineVoicePanIds.resize(0);
				_onlineVoicePanSides.resize(0);
				var lIdx = 0;
				var rIdx = 0;
				for (vm in membersList) {
					if (vm == null || vm.id == null || vm.id == online.OnlineManager.myId) continue;
					_onlineVoicePanIds.push(vm.id);
					_onlineVoicePanSides.push(vm.bfSide);
					if (vm.bfSide) {
						online.OnlineVoiceChat.setPeerPan(vm.id, 0.30 + Math.min(0.12, rIdx * 0.06));
						rIdx++;
					} else {
						online.OnlineVoiceChat.setPeerPan(vm.id, -0.30 - Math.min(0.12, lIdx * 0.06));
						lIdx++;
					}
				}
			}
		}
		if (inst != null && !startingSong && !endingSong && !paused) {
			if (online.OnlineVoiceChat.isRemoteSpeaking())
				_onlineVoiceDuckHold = 0.35;
			else if (_onlineVoiceDuckHold > 0.0)
				_onlineVoiceDuckHold = Math.max(0.0, _onlineVoiceDuckHold - elapsed);
			var curVol:Float = inst.volume;
			if (_onlineVoiceDuckLastApplied < 0.0 || Math.abs(curVol - _onlineVoiceDuckLastApplied) > 0.03)
				_onlineVoiceDuckBaseVol = (_onlineVoiceDuckMult > 0.05) ? Math.min(1.0, curVol / _onlineVoiceDuckMult) : curVol;
			var targetMult:Float = (_onlineVoiceDuckHold > 0.0) ? 0.62 : 1.0;
			var duckSpd:Float = (targetMult < _onlineVoiceDuckMult) ? 10.0 : 3.5;
			_onlineVoiceDuckMult += (targetMult - _onlineVoiceDuckMult) * Math.min(1.0, elapsed * duckSpd);
			var nextVol:Float = _onlineVoiceDuckBaseVol * _onlineVoiceDuckMult;
			if (Math.abs(inst.volume - nextVol) > 0.004)
				inst.volume = nextVol;
			_onlineVoiceDuckLastApplied = inst.volume;
		}
		if (_onlineEndedSent && !host.transitioning) {
			_onlineWaitEndElapsed += elapsed;
			var remSec = Std.int(Math.max(0, Math.ceil(30.0 - _onlineWaitEndElapsed)));
			if (remSec != _onlineWaitLastSec) {
				_onlineWaitLastSec = remSec;
				@:privateAccess host.setOnlineWaitFinished(remSec);
			}
			if (_onlineWaitEndElapsed >= 30.0 && online.OnlineManager.onMatchResults != null) {
				var fb = online.OnlineManager.buildFallbackMatchResults(songScore, misses, accuracy * 100.0, sicks, goods, bads, shits, maxCombo, misses == 0 ? 'FC' : 'Clear');
				online.OnlineManager.onMatchResults(fb);
			}
		}
	}

	public function startCountdown() {
		if (startedCountdown) return;
		var ev = scripts.event('onStartCountdown', new CneScriptEvent());
		if (ev.cancelled) return;

		startedCountdown = true;
		var cdLen:Int = (introLength >= 0) ? introLength : 0;
		CneConductor.songPosition = -CneConductor.crochet * cdLen;
		swagCounter = 0;

		if (cdLen > 0) {
			countdownTimer = new FlxTimer().start(CneConductor.crochet / 1000.0, function(tmr:FlxTimer) {
				if (isDestroyed || paused) return;
				countdown(swagCounter);
				swagCounter++;
			}, cdLen);
		}
		scripts.call('onPostStartCountdown', []);
		if (CneConductor.songPosition >= 0 && startingSong && !onlineWaitingStart) {
			if (countdownTimer != null) countdownTimer.cancel();
			startSong();
		}
	}

	// CNE API: scripts may trigger countdown steps manually (e.g. liu.hx countdown(1))
	@:keep public function countdown(counter:Int) {
			var swagCounter:Int = counter;
			for (c in [dad, gf, boyfriend]) if (c != null && swagCounter % c.beatInterval == 0) c.tryDance();

			var sprPath:String = (introSprites != null && swagCounter >= 0 && swagCounter < introSprites.length) ? introSprites[swagCounter] : null;
			var sndPath:String = (introSounds != null && swagCounter >= 0 && swagCounter < introSounds.length) ? introSounds[swagCounter] : null;
			var cdEv = scripts.event('onCountdown', new CneCountdownEvent(swagCounter, sprPath, sndPath));
			var spr:CneSprite = null;
			var snd:FlxSound = null;
			var twn:FlxTween = null;
			if (!cdEv.cancelled) {
				if (!cdEv.cancelledSounds && cdEv.soundPath != null) {
					var s = CneAssets.getSound(CnePaths.sound(cdEv.soundPath));
					if (s == null) s = Paths.sound(cdEv.soundPath);
					if (s != null) snd = FlxG.sound.play(s, cdEv.volume);
				}
				if (cdEv.spritePath != null) {
					spr = new CneSprite();
					if (CneAssets.exists(CnePaths.image(cdEv.spritePath))) spr.loadSprite(cdEv.spritePath);
					else {
						var psName = switch (swagCounter) { case 1: 'ready'; case 2: 'set'; default: 'go'; };
						spr.loadGraphic(Paths.image(psName));
					}
					if (camGame != null) spr.cameras = [camGame];
					spr.scrollFactor.set();
					spr.scale.set(cdEv.scale, cdEv.scale);
					spr.updateHitbox();
					spr.screenCenter();
					spr.antialiasing = cdEv.antialiasing;
					add(spr);
					twn = FlxTween.tween(spr, {y: spr.y + 100, alpha: 0}, CneConductor.crochet / 1000.0, {
						ease: FlxEase.cubeInOut,
						onComplete: function(_) { remove(spr, true); spr.destroy(); }
					});
				}
			}
			cdEv.sprite = spr;
			cdEv.sound = snd;
			cdEv.spriteTween = twn;
			cdEv.cancelled = false;
			scripts.call('onPostCountdown', [cdEv]);
	}

	inline function getActivePlaybackRate():Float {
		return (!online.OnlineManager.isInMatch() && host != null && host.playbackRate > 0) ? host.playbackRate : 1.0;
	}

	public function syncPlaybackRate() {
		var rate:Float = getActivePlaybackRate();
		#if FLX_PITCH
		if (inst != null) inst.pitch = rate;
		if (vocals != null) vocals.pitch = rate;
		if (strumLines != null && strumLines.members != null) {
			for (sl in strumLines.members) {
				if (sl != null && sl.vocals != null) sl.vocals.pitch = rate;
			}
		}
		if (host != null) {
			try { @:privateAccess host.syncKeepPitch(); } catch (_:Dynamic) {}
		}
		#end
	}

	function startSong() {
		backend.DebugTrace.code('CNE:SONG_START_IN');
		startingSong = false;
		var rate:Float = getActivePlaybackRate();
		if (inst != null) {
			inst.volume = 1.0;
			#if FLX_PITCH inst.pitch = rate; #end
			inst.play(true, 0);
		}
		backend.DebugTrace.code('CNE:INST_OK');
		if (vocals != null) {
			vocals.volume = 1.0;
			#if FLX_PITCH vocals.pitch = rate; #end
			vocals.play(true, 0);
		}
		for (sl in strumLines.members) {
			if (sl != null && sl.vocals != null) {
				sl.vocals.volume = 1.0;
				#if FLX_PITCH sl.vocals.pitch = rate; #end
				sl.vocals.play(true, 0);
			}
		}
		syncPlaybackRate();
		backend.DebugTrace.code('CNE:ONS_CALL');
		scripts.call('onStartSong', []);
		CneGlobalScript.call('onStartSong', []);
		scripts.call('onSongStart', []);
		CneGlobalScript.call('onSongStart', []);
		backend.DebugTrace.code('CNE:SONG_START_OUT');
	}

	var _tracedFirstUpdate:Bool = false;
	var _tracedPostStartCount:Int = 0;
	var _lastRawInstTime:Float = -1.0;
	var _lastInstChannel:Dynamic = null;
	var _lastVocChannel:Dynamic = null;
	var _lastSlVocChans:Array<Dynamic> = [];

	var _elapsedArg:Array<Dynamic> = [0.0];
	var _camPos:FlxPoint = FlxPoint.get(0, 0);
	var _camCharPosScratch:FlxPoint = FlxPoint.get(0, 0);
	var _camPosData:{pos:FlxPoint, amount:Int} = null;
	var _camMoveEv:CneCameraMoveEvent = null;
	var _drawEv:CneScriptEvent = null;

	function syncOnlineExtraCharsTracking() {
		if (_onlineExtraMetaCount <= 0 || host == null) return;
		var ids:Array<String> = [for (k in _onlineExtraMeta.keys()) k];
		for (pid in ids) {
			var meta = _onlineExtraMeta.get(pid);
			var exChar = _onlineExtraChars.get(pid);
			if (meta == null || exChar == null) continue;
			var mainRef:CneCharacter = meta.bfSide ? boyfriend : dad;
			if (mainRef == null) continue;
			var effChar:String = (mainRef.onlineSkinLocked && mainRef.onlineVirtualCharacter != null && mainRef.onlineVirtualCharacter.length > 0)
				? mainRef.onlineVirtualCharacter
				: mainRef.curCharacter;
			if (!exChar.onlineSkinLocked && effChar != null && effChar.length > 0 && effChar != meta.lastCharName) {
				meta.lastCharName = effChar;
				var cMap = _onlineExtraCharCache.get(pid);
				if (cMap == null) { cMap = new Map<String, CneCharacter>(); _onlineExtraCharCache.set(pid, cMap); }
				if (exChar.curCharacter != null && exChar.curCharacter.length > 0 && !cMap.exists(exChar.curCharacter))
					cMap.set(exChar.curCharacter, exChar);
				var nextEx:CneCharacter = cMap.get(effChar);
				if (nextEx == null) {
					nextEx = spawnCneCharWithOptionalSkin(effChar, meta.posKey, 0, mainRef.isPlayer, '');
					if (nextEx != null) cMap.set(effChar, nextEx);
				}
				if (nextEx != null && nextEx != exChar) {
					var oldIdx:Int = host.members.indexOf(exChar);
					exChar.visible = false;
					exChar.active = false;
					if (oldIdx >= 0) host.remove(exChar, true);
					var existingNewIdx:Int = host.members.indexOf(nextEx);
					if (existingNewIdx >= 0) host.remove(nextEx, true);
					var refIdx:Int = host.members.indexOf(mainRef);
					var insertIdx:Int = (oldIdx >= 0) ? oldIdx : ((refIdx >= 0) ? refIdx : host.members.length);
					if (insertIdx >= host.members.length) host.add(nextEx);
					else host.insert(insertIdx, nextEx);
					nextEx.revive();
					nextEx.active = true;
					nextEx.visible = mainRef.visible;
					nextEx.alpha = mainRef.alpha;
					nextEx.color = mainRef.color;
					var mb = CneCharacter.measureCneCharWorldBounds(mainRef);
					var eb = CneCharacter.measureCneCharWorldBounds(nextEx);
					nextEx.x = mainRef.x + meta.shiftX;
					if (mb != null && eb != null && mb.height > 20.0 && eb.height > 20.0)
						nextEx.y += (mb.bottom - eb.bottom) + meta.dragY;
					else
						nextEx.y = mainRef.y + meta.dragY;
					nextEx.tryDance();
					_onlineExtraChars.set(pid, nextEx);
					_onlinePlayerChars.set(pid, nextEx);
					exChar = nextEx;
					meta.lastRef = mainRef;
					meta.lastRefColor = mainRef.color;
				}
			}
			if (exChar.visible != mainRef.visible) exChar.visible = mainRef.visible;
			if (Math.abs(exChar.alpha - mainRef.alpha) > 0.01) exChar.alpha = mainRef.alpha;
			if (mainRef.color != meta.lastRefColor) {
				exChar.color = mainRef.color;
				meta.lastRefColor = mainRef.color;
			}
		}
	}

	public function update(elapsed:Float, superUpdate:Void->Void) {
		if (isDestroyed) return;
		if (_rateScaledManagers) {
			if (!paused && !startingSong && !endingSong && host != null && host.subState == null) {
				var scaledDt:Float = elapsed * getActivePlaybackRate();
				if (FlxTween.globalManager != null) FlxTween.globalManager.update(scaledDt);
				if (FlxTimer.globalManager != null) FlxTimer.globalManager.update(scaledDt);
				if (isDestroyed) return;
			} else {
				restoreGlobalManagers();
			}
		}
		var traceNow = !_tracedFirstUpdate || (!startingSong && _tracedPostStartCount < 2);
		if (traceNow) CneScriptPack.traceCallsOnce = true;
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();
		if (_onlineExtraMetaCount > 0)
			syncOnlineExtraCharsTracking();
		#if mobile
		updateAutoSpaceButton();
		syncVisibleTouchHitbox();
		#end
		_elapsedArg[0] = elapsed;
		if (traceNow) backend.DebugTrace.code('CNE:U1_SCR');
		scripts.call('update', _elapsedArg);
		if (traceNow) backend.DebugTrace.code('CNE:U2_GLB');
		CneGlobalScript.call('update', _elapsedArg);
		if (traceNow) backend.DebugTrace.code('CNE:U3_SUP');
		superUpdate();
		if (laneUnderlay != null) {
			laneUnderlay.beginSync();
			var _luShow:Bool = !isNotesOnlyMode() && camHUD != null && camHUD.visible;
			if (_luShow) {
				var _luSL = getStrumLineByRole(PLAYER);
				if (_luSL != null && _luSL.members != null) {
					for (_luS in _luSL.members)
						laneUnderlay.pushStrum(_luS);
				}
			}
			laneUnderlay.endSync(_luShow);
		}
		ensureOverlayCamerasOrder();

		if (paused) {
			scripts.call('postUpdate', _elapsedArg);
			if (online.OnlineManager.isInMatch() && isOnlineModchartLocked())
				enforceOnlineModchartFairPlay(0.0, false);
			CneScriptPack.traceCallsOnce = false;
			_tracedFirstUpdate = true;
			return;
		}

		if (traceNow) backend.DebugTrace.code('CNE:U4_BEAT');
		var rate:Float = getActivePlaybackRate();
		if (startingSong) {
			if (startedCountdown && !onlineWaitingStart) {
				CneConductor.songPosition += elapsed * 1000.0 * rate;
				if (CneConductor.songPosition >= 0) startSong();
			}
		} else {
			if (inst != null && inst.playing) {
				#if FLX_PITCH
				@:privateAccess var curChan:Dynamic = inst._channel;
				@:privateAccess var curVocChan:Dynamic = (vocals != null) ? vocals._channel : null;
				var audioChanDirty = (Math.abs(inst.pitch - rate) > 0.001 || curChan != _lastInstChannel || curVocChan != _lastVocChannel);
				if (strumLines != null && strumLines.members != null) {
					var slLen = strumLines.members.length;
					if (_lastSlVocChans.length != slLen) {
						_lastSlVocChans.resize(slLen);
						audioChanDirty = true;
					}
					for (sli in 0...slLen) {
						var sl = strumLines.members[sli];
						@:privateAccess var svChan:Dynamic = (sl != null && sl.vocals != null) ? sl.vocals._channel : null;
						if (svChan != _lastSlVocChans[sli]) {
							_lastSlVocChans[sli] = svChan;
							audioChanDirty = true;
						}
					}
				}
				if (audioChanDirty) {
					_lastInstChannel = curChan;
					_lastVocChannel = curVocChan;
					syncPlaybackRate();
				}
				#end
				// smooth high-FPS songPosition: advance by frame delta every tick and softly pull toward
				// OpenAL inst.time so 144Hz+/unlocked displays never stutter at OpenAL's ~60Hz buffer tick
				CneConductor.songPosition += elapsed * 1000.0 * rate;
				var rawTime:Float = inst.time + CneOptions.songOffset;
				var drift:Float = rawTime - CneConductor.songPosition;
				if (_lastRawInstTime < 0.0 || Math.abs(drift) > 45.0 * rate) {
					CneConductor.songPosition = rawTime;
				} else if (rawTime != _lastRawInstTime) {
					CneConductor.songPosition += drift * 0.2;
				}
				_lastRawInstTime = rawTime;
			} else {
				_lastRawInstTime = -1.0;
				CneConductor.songPosition += elapsed * 1000.0 * rate;
				if (!endingSong && songLength > 1500 && CneConductor.songPosition >= songLength + 500) {
					finishSong();
				}
			}
		}

		if (!startingSong && _tracedPostStartCount < 2) {
			traceNow = true;
			CneScriptPack.traceCallsOnce = true;
		}
		if (traceNow) backend.DebugTrace.code('CNE:U4_STEPS');
		updateBeatsAndSteps();
		if (traceNow) backend.DebugTrace.code('CNE:U5_EVT');
		processEvents();
		if (traceNow) backend.DebugTrace.code('CNE:U6_STRM');
		updateStrumsAndNotes(elapsed);
		if (traceNow) backend.DebugTrace.code('CNE:U7_CAM');
		updateCamera(elapsed);
		updateHealthBarUI(elapsed);
		updateOnlineMatchLoop(elapsed);

		if (host != null && host.pauseCloseCooldown > 0) host.pauseCloseCooldown -= elapsed;
		var androidBackPause:Bool = #if android (FlxG.android.justReleased.BACK || FlxG.keys.justPressed.ESCAPE) #else false #end;
		@:privateAccess var chatBlocksPause:Bool = host != null && ((host.onlineChat != null && host.onlineChat.isInputActive()) || (host.onlineEmoteWheel != null && host.onlineEmoteWheel.isOpen));
		if (host != null && host.subState == null && host.pauseCloseCooldown <= 0 && !chatBlocksPause && canPause && !endingSong && (host.controls.PAUSE || androidBackPause || (host.touchHitbox != null && host.touchHitbox.isJustPressed('pause')))) {
			host.openPauseMenu();
		}
		if (host.controls.RESET && !endingSong && !online.OnlineManager.isInMatch()) {
			health = 0;
		}
		if (health <= minHealth && !practiceMode && !isBotplay() && !endingSong && (host == null || !host.transitioning) && !online.OnlineManager.isInMatch()) {
			triggerGameOver();
		}

		if (traceNow) backend.DebugTrace.code('CNE:U8_POST');
		scripts.call('postUpdate', _elapsedArg);
		CneGlobalScript.call('postUpdate', _elapsedArg);
		if (_onlineLockedBfChar != null || _onlineLockedDadChar != null)
			enforceOnlineLockedSkins();
		enforceMiddleScrollRuntime();
		updateRageDiag(elapsed);
		if (online.OnlineManager.isInMatch())
			enforceOnlineModchartFairPlay(elapsed, true);
		if (traceNow) {
			backend.DebugTrace.code('CNE:U9_DONE');
			CneScriptPack.traceCallsOnce = false;
			_tracedFirstUpdate = true;
			if (!startingSong) _tracedPostStartCount++;
		}
	}

	function updateBeatsAndSteps() {
		CneConductor.updateFromSongPosition(CneConductor.songPosition);

		if (Math.isNaN(CneConductor.curStepFloat) || !Math.isFinite(CneConductor.curStepFloat)) return;
		if (CneConductor.songPosition < 0) return;
		var newStep = Math.floor(CneConductor.curStepFloat);
		if (newStep != CneConductor.curStep && newStep >= 0) {
			var dir = newStep > CneConductor.curStep ? 1 : -1;
			var stepsGuard = 0;
			while (CneConductor.curStep != newStep && stepsGuard++ < 512) {
				CneConductor.curStep += dir;
				if (dir > 0) stepHit(CneConductor.curStep);
			}
			CneConductor.curStep = newStep;
		}
	}

	public function stepHit(curStep:Int) {
		var rate:Float = getActivePlaybackRate();
		var resyncTol:Float = (Paths.isAudioStreamingEnabled() ? 80.0 : 35.0) * rate;
		if (inst != null && vocals != null && vocals.length > 0 && Math.abs(inst.time - vocals.time) > resyncTol) resyncVocals();
		scripts.call('stepHit', [curStep]);
		CneConductor.onStepHit.dispatch(curStep);
		CneGlobalScript.call('stepHit', [curStep]);

		var sb = Std.int(Math.max(1, CneConductor.stepsPerBeat));
		if (curStep % sb == 0) {
			var newBeat = Std.int(curStep / sb);
			CneConductor.curBeat = newBeat;
			beatHit(newBeat);
		}
	}

	public function beatHit(curBeat:Int) {
		if (iconP1 != null) iconP1.triggerBump();
		if (iconP2 != null) iconP2.triggerBump();

		for (sl in strumLines.members) {
			if (sl == null) continue;
			for (ch in sl.characters) if (ch != null) ch.tryDance();
		}
		for (exCh in _onlineExtraChars) if (exCh != null) exCh.tryDance();
		if (stage != null && stage.stageSprites != null) {
			for (m in stage.stageSprites) {
				if (Std.isOfType(m, CneSprite)) cast(m, CneSprite).beatHit(curBeat);
			}
		}

		var interval:Int = (camZoomingInterval > 0) ? camZoomingInterval : 4;
		if (camZooming && CneOptions.camZoomOnBeat && camGame != null && camGame.zoom < maxCamZoom && ((curBeat - camZoomingOffset) % interval == 0)) {
			var bopEv = new CneBopZoomEvent(0.015 * camZoomingStrength * camGameZoomMult * camBopIntensity, 0.03 * camZoomingStrength * camHUDZoomMult * camBopIntensity);
			scripts.event('onBopZoom', bopEv);
			CneGlobalScript.event('onBopZoom', bopEv);
			if (!bopEv.cancelled) {
				if (useCamZoomMult) {
					camGame.zoomMultiplier += bopEv.camGameZoom;
					if (camHUD != null) camHUD.zoomMultiplier += bopEv.camHudZoom;
				} else {
					camGame.zoom += bopEv.camGameZoom;
					if (camHUD != null) camHUD.zoom += bopEv.camHudZoom;
				}
				scripts.event('onPostBopZoom', bopEv);
				CneGlobalScript.event('onPostBopZoom', bopEv);
			}
		}

		scripts.call('beatHit', [curBeat]);
		CneConductor.onBeatHit.dispatch(curBeat);
		CneGlobalScript.call('beatHit', [curBeat]);

		var bm = Std.int(Math.max(1, CneConductor.beatsPerMeasure));
		if (curBeat % bm == 0) {
			CneConductor.curMeasure = Std.int(curBeat / bm);
			scripts.call('measureHit', [CneConductor.curMeasure]);
			CneConductor.onMeasureHit.dispatch(CneConductor.curMeasure);
		}
	}

	function processEvents() {
		var ranAny:Bool = false;
		while (events.length > 0 && events[events.length - 1].time <= CneConductor.songPosition) {
			var ev = events.pop();
			if (_tracedPostStartCount < 2) backend.DebugTrace.code('CNE:EV', ev != null ? ev.name : 'null');
			executeEvent(ev);
			ranAny = true;
		}
		if (ranAny && (_onlineLockedBfChar != null || _onlineLockedDadChar != null))
			enforceOnlineLockedSkins();
	}

	public function executeEvent(ev:CneChartEvent) {
		if (ev == null) return;
		if (portedKeyCount > 0 && (ev.name == 'Set Key Count' || ev.name == 'Change Key Count')) return;
		var gEv = new CneEventGameEvent(ev);
		scripts.event('onEvent', gEv);
		if (gEv.__continue) CneGlobalScript.event('onEvent', gEv);
		if (gEv.cancelled) return;
		if (gEv.event != null) ev = gEv.event;

		switch (ev.name) {
			case 'HScript Call':
				if (ev.params != null && ev.params.length > 0 && ev.params[0] != null) {
					var fnName = Std.string(ev.params[0]).trim();
					if (fnName.length > 0) {
						var callArgs:Array<Dynamic> = [];
						if (ev.params.length > 1 && ev.params[1] != null) {
							if (Std.isOfType(ev.params[1], Array)) {
								callArgs = cast ev.params[1];
							} else {
								var rawArg = Std.string(ev.params[1]).trim();
								if (rawArg.length > 0) {
									for (part in rawArg.split(',')) callArgs.push(part.trim());
								}
							}
						}
						var emptyFallback:Array<Dynamic> = (callArgs.length == 0) ? [null] : null;
						scripts.call(fnName, callArgs, emptyFallback);
						CneGlobalScript.call(fnName, callArgs);
					}
				}
			case 'Camera Movement':
				var tw = eventsTween.get('cameraMovement');
				if (tw != null) {
					if (tw.onComplete != null) tw.onComplete(tw);
					tw.cancel();
				}
				var rawTarget:Dynamic = (ev.params != null && ev.params.length > 0) ? ev.params[0] : 0;
				var targetIdx:Null<Int> = (rawTarget != null) ? Std.parseInt(Std.string(rawTarget)) : 0;
				curCameraTarget = (targetIdx != null) ? targetIdx : 0;
				if (ev.params != null && ev.params.length >= 7) {
					var ox = Std.parseFloat(Std.string(ev.params[5]));
					var oy = Std.parseFloat(Std.string(ev.params[6]));
					cameraFocusOffset.set(Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy);
				}
				moveCamera(curCameraTarget, false);
				if (camGame != null && ev.params != null && strumLines != null && curCameraTarget >= 0 && curCameraTarget < strumLines.members.length && strumLines.members[curCameraTarget] != null) {
					if (ev.params.length > 1 && ev.params[1] == false) {
						camGame.snapToTarget();
					} else if (ev.params.length > 3 && ev.params[3] != null && ev.params[3] != 'CLASSIC') {
						var oldFollow:Bool = camGame.followEnabled;
						camGame.followEnabled = false;
						var steps:Float = (ev.params.length > 2 && ev.params[2] != null) ? Std.parseFloat(Std.string(ev.params[2])) : 4.0;
						if (Math.isNaN(steps)) steps = 4.0;
						var dur:Float = (CneConductor.stepCrochet / 1000.0) * steps;
						var easeFn = CneCoolUtil.flxeaseFromString(Std.string(ev.params[3]), ev.params.length > 4 && ev.params[4] != null ? Std.string(ev.params[4]) : null);
						eventsTween.set('cameraMovement', FlxTween.tween(camGame.scroll, {
							x: camFollow.x - camGame.width * 0.5,
							y: camFollow.y - camGame.height * 0.5
						}, dur, {
							ease: easeFn,
							onComplete: function(_) {
								if (camGame != null) camGame.followEnabled = oldFollow;
							}
						}));
					}
				}
			case 'Camera Position':
				var tw = eventsTween.get('cameraMovement');
				if (tw != null) {
					if (tw.onComplete != null) tw.onComplete(tw);
					tw.cancel();
				}
				curCameraTarget = -1;
				if (camFollow != null && ev.params != null) {
					var isOff = ev.params.length > 6 && ev.params[6] == true;
					var px:Float = (ev.params.length > 0 && ev.params[0] != null) ? Std.parseFloat(Std.string(ev.params[0])) : camFollow.x;
					var py:Float = (ev.params.length > 1 && ev.params[1] != null) ? Std.parseFloat(Std.string(ev.params[1])) : camFollow.y;
					if (Math.isNaN(px)) px = isOff ? 0.0 : camFollow.x;
					if (Math.isNaN(py)) py = isOff ? 0.0 : camFollow.y;
					camFollow.setPosition(isOff ? (camFollow.x + px) : px, isOff ? (camFollow.y + py) : py);
					if (camGame != null) {
						if (ev.params.length > 2 && ev.params[2] == false) {
							camGame.snapToTarget();
						} else if (ev.params.length > 4 && ev.params[4] != null && ev.params[4] != 'CLASSIC') {
							var oldFollow:Bool = camGame.followEnabled;
							camGame.followEnabled = false;
							var steps:Float = (ev.params.length > 3 && ev.params[3] != null) ? Std.parseFloat(Std.string(ev.params[3])) : 4.0;
							if (Math.isNaN(steps)) steps = 4.0;
							var dur:Float = (CneConductor.stepCrochet / 1000.0) * steps;
							var easeFn = CneCoolUtil.flxeaseFromString(Std.string(ev.params[4]), ev.params.length > 5 && ev.params[5] != null ? Std.string(ev.params[5]) : null);
							eventsTween.set('cameraMovement', FlxTween.tween(camGame.scroll, {
								x: camFollow.x - camGame.width * 0.5,
								y: camFollow.y - camGame.height * 0.5
							}, dur, {
								ease: easeFn,
								onComplete: function(_) {
									if (camGame != null) camGame.followEnabled = oldFollow;
								}
							}));
						}
					}
				}
			case 'Camera Zoom':
				if (ev.params != null && ev.params.length >= 2) {
					var isHud = (ev.params.length > 2 && ev.params[2] == 'camHUD');
					var cam:FlxCamera = isHud ? camHUD : camGame;
					var key = (isHud ? 'camHUD' : 'camGame') + '.zoom';
					var tw = eventsTween.get(key);
					if (tw != null) tw.cancel();
					var baseZ:Float = (ev.params.length > 6 && ev.params[6] == 'direct') ? FlxCamera.defaultZoom : (isHud ? 1.0 : (stage != null ? stage.defaultZoom : 1.0));
					var multZ:Float = Std.parseFloat(Std.string(ev.params[1]));
					if (Math.isNaN(multZ)) multZ = 1.0;
					var finalZoom:Float = multZ * baseZ;
					if (ev.params.length > 7 && ev.params[7] == true && cam != null) finalZoom *= cam.zoom;
					if (ev.params[0] == false || (ev.params.length > 4 && ev.params[4] == 'CLASSIC')) {
						if (ev.params[0] == false && cam != null) cam.zoom = finalZoom;
						if (isHud) defaultHudZoom = finalZoom else defaultCamZoom = finalZoom;
					} else if (cam != null) {
						var steps:Float = (ev.params.length > 3 && ev.params[3] != null) ? Std.parseFloat(Std.string(ev.params[3])) : 4.0;
						if (Math.isNaN(steps)) steps = 4.0;
						var dur:Float = (CneConductor.stepCrochet / 1000.0) * steps;
						var easeFn = CneCoolUtil.flxeaseFromString(ev.params.length > 4 ? Std.string(ev.params[4]) : 'linear', ev.params.length > 5 && ev.params[5] != null ? Std.string(ev.params[5]) : null);
						eventsTween.set(key, FlxTween.tween(cam, {zoom: finalZoom}, dur, {
							ease: easeFn,
							onUpdate: function(_) { if (isHud) defaultHudZoom = cam.zoom else defaultCamZoom = cam.zoom; },
							onComplete: function(_) { if (isHud) defaultHudZoom = finalZoom else defaultCamZoom = finalZoom; }
						}));
					}
				}
			case 'Camera Bop':
				if (ev.params != null) {
					var strength:Float = (ev.params.length > 0 && ev.params[0] != null) ? Std.parseFloat(Std.string(ev.params[0])) : 1.0;
					if (Math.isNaN(strength)) strength = 1.0;
					if (camGame != null) camGame.zoom += 0.015 * strength * camGameZoomMult;
					if (camHUD != null) camHUD.zoom += 0.03 * strength * camHUDZoomMult;
				}
			case 'Camera Modulo Change':
				if (ev.params != null) {
					if (ev.params.length > 0 && ev.params[0] != null) {
						var iv = Std.parseInt(Std.string(ev.params[0]));
						if (iv != null && iv > 0) camZoomingInterval = iv;
					}
					if (ev.params.length > 1 && ev.params[1] != null) {
						var st = Std.parseFloat(Std.string(ev.params[1]));
						if (!Math.isNaN(st)) camZoomingStrength = st;
					}
					if (ev.params.length > 2 && ev.params[2] != null) {
						var off = Std.parseInt(Std.string(ev.params[2]));
						if (off != null) camZoomingOffset = off;
					}
				}
			case 'Camera Flash':
				if (ev.params != null && ev.params.length >= 2) {
					var reversed = (ev.params[0] == true);
					var col:Int = CNECompact.parseColorDynamic(ev.params[1], 0xFFFFFFFF);
					var steps:Float = (ev.params.length > 2 && ev.params[2] != null) ? Std.parseFloat(Std.string(ev.params[2])) : 4.0;
					if (Math.isNaN(steps) || steps <= 0) steps = 4.0;
					var dur:Float = (CneConductor.stepCrochet / 1000.0) * steps;
					var camName:String = (ev.params.length > 3 && ev.params[3] != null) ? Std.string(ev.params[3]) : 'camHUD';
					var targetCam:FlxCamera = (camName == 'camGame') ? camGame : ((camName == 'camOther') ? camOther : camHUD);
					if (targetCam != null && ClientPrefs.data.flashing) {
						if (reversed) {
							var fadeCam = targetCam;
							targetCam.fade(col, dur, false, function() {
								if (fadeCam != null) fadeCam._fxFadeAlpha = 0.0;
							}, true);
						} else {
							targetCam.flash(col, dur, null, true);
						}
					}
				}
			case 'Play Sound':
				if (ev.params != null && ev.params.length > 0 && ev.params[0] != null) {
					var sndName = Std.string(ev.params[0]).trim();
					var vol:Float = (ev.params.length > 1 && ev.params[1] != null) ? Std.parseFloat(Std.string(ev.params[1])) : 1.0;
					if (Math.isNaN(vol)) vol = 1.0;
					if (sndName.length > 0) {
						var s = CneAssets.getSound(CnePaths.sound(sndName));
						if (s == null) s = Paths.sound(sndName);
						if (s != null) FlxG.sound.play(s, vol);
					}
				}
			case 'Set Key Count' | 'Change Key Count':
				if (portedKeyCount <= 0 && ev.params != null && ev.params.length > 0 && ev.params[0] != null) {
					var newK = Std.parseInt(Std.string(ev.params[0]));
					if (newK != null && newK > 0) {
						var slTargetIdx:Null<Int> = null;
						if (ev.params.length >= 4 && Std.isOfType(ev.params[2], Bool)) {
							if (ev.params[2] != true && ev.params[3] != null)
								slTargetIdx = Std.parseInt(Std.string(ev.params[3]));
						} else if (ev.params.length > 1 && ev.params[1] != null && !Std.isOfType(ev.params[1], Bool)) {
							slTargetIdx = Std.parseInt(Std.string(ev.params[1]));
						}
						if (slTargetIdx != null && slTargetIdx >= 0 && slTargetIdx < strumLines.members.length) {
							var sl = strumLines.members[slTargetIdx];
							if (sl != null) sl.setKeyCount(newK, true, false);
						} else {
							for (sl in strumLines.members) if (sl != null) sl.setKeyCount(newK, true, false);
						}
					}
				}
			case 'Scroll Speed Change':
				if (ev.params != null && ev.params.length >= 2) {
					var tw = eventsTween.get('scrollSpeedTween');
					if (tw != null) tw.cancel();
					var finalScroll:Float = Std.parseFloat(Std.string(ev.params[1]));
					if (!Math.isNaN(finalScroll)) {
						if (ev.params.length > 5 && ev.params[5] == true) finalScroll *= scrollSpeed;
						if (isOnlineModchartLocked()) finalScroll = Math.max(0.5, Math.abs(finalScroll));
						if (ev.params[0] == false) scrollSpeed = finalScroll;
						else {
							var steps:Float = (ev.params.length > 2 && ev.params[2] != null) ? Std.parseFloat(Std.string(ev.params[2])) : 4.0;
							if (Math.isNaN(steps)) steps = 4.0;
							var dur:Float = (CneConductor.stepCrochet / 1000.0) * steps;
							var easeFn = CneCoolUtil.flxeaseFromString(ev.params.length > 3 ? Std.string(ev.params[3]) : 'linear', ev.params.length > 4 && ev.params[4] != null ? Std.string(ev.params[4]) : null);
							eventsTween.set('scrollSpeedTween', FlxTween.tween(this, {scrollSpeed: finalScroll}, dur, {ease: easeFn}));
						}
					}
				}
			case 'BPM Change':
				if (ev.params != null && ev.params.length > 0) {
					var nextBpm = Std.parseFloat(Std.string(ev.params[0]));
					if (!Math.isNaN(nextBpm) && nextBpm > 0) CneConductor.changeBPM(nextBpm);
				}
			case 'Time Signature Change':
				if (ev.params != null && ev.params.length > 0) {
					var bm = Std.parseFloat(Std.string(ev.params[0]));
					var sb = (ev.params.length > 1 && ev.params[1] != null) ? Std.parseFloat(Std.string(ev.params[1])) : CneConductor.stepsPerBeat;
					if (!Math.isNaN(bm) && bm > 0) CneConductor.beatsPerMeasure = bm;
					if (!Math.isNaN(sb) && sb > 0) CneConductor.stepsPerBeat = sb;
				}
			case 'Continuous BPM Change':
				if (ev.params != null && ev.params.length > 0) {
					var targetB = Std.parseFloat(Std.string(ev.params[0]));
					if (!Math.isNaN(targetB) && targetB > 0 && CneConductor.cneBpmChanges.length <= 1) {
						CneConductor.changeBPM(targetB);
					}
				}
			case 'Add Camera Zoom':
				if (ev.params != null) {
					var p0:Float = (ev.params.length > 0 && ev.params[0] != null) ? Std.parseFloat(Std.string(ev.params[0])) : 0.015;
					var p1Raw:Dynamic = (ev.params.length > 1) ? ev.params[1] : null;
					if (p1Raw != null && Std.isOfType(p1Raw, String)) {
						var camTarget:String = cast p1Raw;
						if (camTarget == 'camHUD') {
							if (!Math.isNaN(p0) && camHUD != null) camHUD.zoom += p0;
						} else if (camTarget == 'camGame') {
							if (!Math.isNaN(p0) && camGame != null) camGame.zoom += p0;
						} else if (camTarget == 'camOther') {
							if (!Math.isNaN(p0) && camOther != null) camOther.zoom += p0;
						} else {
							var hz = Std.parseFloat(camTarget);
							if (!Math.isNaN(p0) && camGame != null) camGame.zoom += p0;
							if (!Math.isNaN(hz) && camHUD != null) camHUD.zoom += hz;
						}
					} else {
						var hz:Float = (p1Raw != null) ? Std.parseFloat(Std.string(p1Raw)) : 0.03;
						if (!Math.isNaN(p0) && camGame != null) camGame.zoom += p0;
						if (!Math.isNaN(hz) && camHUD != null) camHUD.zoom += hz;
					}
				}
			case 'Play Animation':
				if (ev.params != null && ev.params.length >= 2) {
					var pIdx = (ev.params[0] != null) ? Std.parseInt(Std.string(ev.params[0])) : 0;
					var sl = strumLines.members[pIdx != null ? pIdx : 0];
					if (sl != null) for (c in sl.characters) if (c != null) c.playAnim(Std.string(ev.params[1]), true);
				}
			case 'Alt Animation Toggle':
				if (ev.params != null && ev.params.length >= 2) {
					if (ev.params.length >= 3 && Std.isOfType(ev.params[0], Bool)) {
						var slIdx = (ev.params[2] != null) ? Std.parseInt(Std.string(ev.params[2])) : 0;
						var sl = strumLines.members[slIdx != null ? slIdx : 0];
						if (sl != null) {
							sl.altAnim = (ev.params[0] == true) ? '-alt' : '';
							if (Std.isOfType(ev.params[1], Bool)) {
								var altIdle = (ev.params[1] == true) ? '-alt' : '';
								for (c in sl.characters) if (c != null) c.idleSuffix = altIdle;
							}
						}
					} else {
						var aIdx = (ev.params[0] != null) ? Std.parseInt(Std.string(ev.params[0])) : 0;
						var sl = strumLines.members[aIdx != null ? aIdx : 0];
						if (sl != null) {
							var altOn = (ev.params[1] == true || Std.string(ev.params[1]) == 'true');
							sl.altAnim = altOn ? '-alt' : '';
						}
					}
				}
		}

		gEv.cancelled = false;
		gEv.__continue = true;
		scripts.event('onPostEvent', gEv);
		if (gEv.__continue) CneGlobalScript.event('onPostEvent', gEv);
	}

	function rescueOffscreenMiddleScrollStrums() {
		if (!CneOptions.middleScroll || online.LocalCoopManager.isActiveInMatch() || _midScrollPlayerShiftX == null)
			return;
		var defaultHudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		for (sl => info in _midScrollPlayerShiftX) {
			if (sl == null || info == null || !sl.visible || sl.members == null || sl.members.length == 0) continue;
			var shiftX:Float = info.delta;
			if (Math.abs(shiftX) <= 1.0) continue;
			var sc:FlxCamera = (sl.cameras != null && sl.cameras.length > 0 && sl.cameras[0] != null) ? sl.cameras[0] : camHUD;
			var camW:Float = (sc != null && sc.width > 0) ? sc.width : defaultHudW;
			var minX:Float = Math.POSITIVE_INFINITY;
			var maxX:Float = Math.NEGATIVE_INFINITY;
			for (s in sl.members) {
				if (s == null || !s.visible) continue;
				var sw:Float = (s.width > 0) ? s.width : CneNote.swagWidth;
				if (s.x < minX) minX = s.x;
				if (s.x + sw > maxX) maxX = s.x + sw;
			}
			if (!Math.isFinite(minX) || !Math.isFinite(maxX) || maxX <= minX) continue;
			var pad:Float = 24.0;
			var curOver:Float = Math.max(0.0, -pad - minX) + Math.max(0.0, maxX - (camW + pad));
			if (curOver <= 0.0) continue;
			var candOver:Float = Math.max(0.0, -pad - (minX - shiftX)) + Math.max(0.0, (maxX - shiftX) - (camW + pad));
			if (candOver < curOver) {
				for (s in sl.members) {
					if (s != null) s.x -= shiftX;
				}
				sl.startingPos.x -= shiftX;
				sl.autoXRatio = info.origRatio;
			}
		}
	}

	function initMiddleScrollCustomCamCenter() {
		_midScrollAutoCam = null;
		_midScrollBaseCamX = 0.0;
		_midScrollBaseScrollOffset = 0.0;
		if (!CneOptions.middleScroll || online.LocalCoopManager.isActiveInMatch() || strumLines == null || strumLines.members == null)
			return;
		var hudW:Float = (camHUD != null) ? camHUD.width : FlxG.width;
		for (sl in strumLines.members) {
			if (sl == null || sl.cpu || !sl.visible || sl.members == null || sl.members.length == 0) continue;
			var sc:FlxCamera = (sl.cameras != null && sl.cameras.length > 0) ? sl.cameras[0] : null;
			if (sc == null || sc == camHUD || sc == camGame) continue;
			var minX:Float = Math.POSITIVE_INFINITY;
			var maxX:Float = Math.NEGATIVE_INFINITY;
			for (s in sl.members) {
				if (s == null || !s.visible) continue;
				var sw:Float = (s.width > 0) ? s.width : CneNote.swagWidth;
				if (s.x < minX) minX = s.x;
				if (s.x + sw > maxX) maxX = s.x + sw;
			}
			if (!Math.isFinite(minX) || !Math.isFinite(maxX) || maxX <= minX) continue;
			var rawScreenCenter:Float = (minX + maxX) * 0.5 + sc.x;
			if (rawScreenCenter > hudW * 0.55 && rawScreenCenter < hudW * 0.92) {
				_midScrollAutoCam = sc;
				_midScrollBaseCamX = sc.x;
				_midScrollBaseScrollOffset = rawScreenCenter - (hudW * 0.5);
				sc.scroll.x = _midScrollBaseScrollOffset;
				return;
			}
		}
	}

	inline function updateMiddleScrollCustomCamCenter() {
		if (_midScrollAutoCam == null) return;
		if (!CneOptions.middleScroll || online.LocalCoopManager.isActiveInMatch()) {
			_midScrollAutoCam.scroll.x = 0.0;
			_midScrollAutoCam = null;
			return;
		}
		var camDelta:Float = _midScrollAutoCam.x - _midScrollBaseCamX;
		var sign:Float = (_midScrollBaseScrollOffset >= 0.0) ? 1.0 : -1.0;
		var towardCenter:Float = -camDelta * sign;
		var mag:Float = Math.abs(_midScrollBaseScrollOffset);
		var scrollOff:Float = (towardCenter > 0.0)
			? (mag - Math.min(mag, towardCenter)) * sign
			: _midScrollBaseScrollOffset;
		_midScrollAutoCam.scroll.x = scrollOff;
	}

	function enforceMiddleScrollRuntime() {
		if (!CneOptions.middleScroll || online.LocalCoopManager.isActiveInMatch() || strumLines == null || strumLines.members == null)
			return;
		var hudW:Float = (camHUD != null && camHUD.width > 0) ? camHUD.width : FlxG.width;
		var isOnlineNow:Bool = online.OnlineManager.isInMatch();
		var hideAllOppNow:Bool = (ClientPrefs.data != null && !ClientPrefs.data.opponentStrums);
		for (sl in strumLines.members) {
			if (sl == null || sl.members == null || sl.members.length == 0) continue;
			var isRem:Bool = isOnlineNow
				? (sl.cpu && sl.data != null && (sl.data.type != ADDITIONAL || (sl.data.notes != null && sl.data.notes.length > 0)))
				: (sl.cpu && sl.data != null && (sl.data.type == OPPONENT || (sl.data.notes != null && sl.data.notes.length > 0)));
			if (isRem) {
				var maxOppA:Float = (hideAllOppNow || sl.members.length >= 6) ? 0.0 : 0.35;
				for (st in sl.members) {
					if (st != null && st.alpha > maxOppA) st.alpha = maxOppA;
				}
				if (sl.notes != null && sl.notes.members != null) {
					var maxSusA:Float = maxOppA * 0.6;
					for (nt in sl.notes.members) {
						if (nt == null || !nt.exists) continue;
						var cap:Float = nt.isSustainNote ? maxSusA : maxOppA;
						if (nt.alpha > cap) nt.alpha = cap;
					}
				}
				continue;
			}
			// Re-center local player strums when a script overwrites X back to its hardcoded ~0.75/~0.25 side ratio on camHUD.
			var info = _midScrollPlayerShiftX.get(sl);
			if (info == null || Math.abs(info.delta) < 120.0 || !sl.visible) continue;
			var sc:FlxCamera = (sl.cameras != null && sl.cameras.length > 0 && sl.cameras[0] != null) ? sl.cameras[0] : camHUD;
			if (sc != camHUD) continue;
			var minX:Float = Math.POSITIVE_INFINITY;
			var maxX:Float = Math.NEGATIVE_INFINITY;
			var minY:Float = Math.POSITIVE_INFINITY;
			var maxY:Float = Math.NEGATIVE_INFINITY;
			var cnt:Int = 0;
			for (st in sl.members) {
				if (st == null || !st.exists) continue;
				var sw:Float = (st.width > 0) ? st.width : CneNote.swagWidth;
				if (st.x < minX) minX = st.x;
				if (st.x + sw > maxX) maxX = st.x + sw;
				if (st.y < minY) minY = st.y;
				if (st.y > maxY) maxY = st.y;
				cnt++;
			}
			if (cnt == 0 || !Math.isFinite(minX) || !Math.isFinite(maxX)) continue;
			if ((maxX - minX) > 680.0 || (maxY - minY) > 48.0) continue;
			var curCenter:Float = (minX + maxX) * 0.5;
			var origCenter:Float = hudW * info.origRatio;
			var midCenter:Float = hudW * 0.5;
			if (Math.abs(curCenter - origCenter) <= 120.0 && Math.abs(origCenter - midCenter) >= 120.0) {
				var dx:Float = midCenter - curCenter;
				for (st in sl.members) {
					if (st != null && st.exists) st.x += dx;
				}
				if (sl.notes != null && sl.notes.members != null) {
					for (nt in sl.notes.members) {
						if (nt == null || !nt.exists || !nt.visible || nt.strumRelativePos || !nt.updateNotesPosX) continue;
						var targetSt = sl.members[nt.noteData % sl.members.length];
						if (targetSt == null || !targetSt.exists) continue;
						var wantX:Float = targetSt.x + (nt.isSustainNote ? (targetSt.width - nt.width) * 0.5 : 0.0);
						if (Math.abs(nt.x - wantX) > 0.5) nt.x = wantX;
					}
				}
			}
		}
	}

	function updateStrumsAndNotes(elapsed:Float) {
		updateMiddleScrollCustomCamCenter();
		pollPlayerInputs();

		var camDown:Bool = (camHUD != null && Std.isOfType(camHUD, CneHudCamera) && cast(camHUD, CneHudCamera).downscroll);
		var manualDown = downscroll && !camDown;
		var hasScriptNoteUpdate:Bool = (scripts != null && scripts.hasFunction('onNoteUpdate'));

		var midScrollActiveNow:Bool = CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch();
		var hideAllOppNow:Bool = (ClientPrefs.data != null && !ClientPrefs.data.opponentStrums);
		var isOnlineMatchNow:Bool = online.OnlineManager.isInMatch();
		for (slIdx in 0...strumLines.members.length) {
			var sl = strumLines.members[slIdx];
			if (sl == null || sl.notes == null || sl.members == null || sl.members.length == 0) continue;
			var forceHideOppSl:Bool = midScrollActiveNow && sl.cpu
				&& (isOnlineMatchNow ? (sl.data != null && sl.data.type != ADDITIONAL) : (sl.data != null && (sl.data.type == OPPONENT || (sl.data.notes != null && sl.data.notes.length > 0))))
				&& (hideAllOppNow || sl.members.length >= 6);
			if (forceHideOppSl) {
				for (ost in sl.members) if (ost != null && ost.alpha != 0.0) ost.alpha = 0.0;
			}
			var hasSlNoteUpdate:Bool = hasScriptNoteUpdate || (sl.onNoteUpdate != null && sl.onNoteUpdate.listeners.length > 0);
			var noteLimitMs:Float = (sl.notes.limit > 0.0 ? sl.notes.limit : 2000.0);
			var noteList = sl.notes.members;
			var idx = noteList.length - 1;
			while (idx >= 0) {
				var n = noteList[idx];
				idx--;
				if (n == null || !n.exists) continue;
				var diff = n.strumTime - CneConductor.songPosition;
				if (diff > noteLimitMs) break;
				if (n.wasGoodHit && n.isSustainNote && (n.strumTime + n.sustainLength) < CneConductor.songPosition) {
					if (n.isSustainEnd || n.nextSustain == null) {
						var endStrum = (sl.members.length > 0) ? sl.members[n.noteData % sl.members.length] : null;
						if (endStrum != null) endVSliceHoldCover(endStrum, !sl.cpu && !isBotplay());
					}
					sl.deleteNote(n);
					continue;
				}
				var strum = sl.members[n.noteData % sl.members.length];
				if (strum == null) continue;

				var minVisDiff:Float = n.isSustainNote ? -(n.sustainLength + 250.0) : -500.0;
				var inWindow = (diff <= noteLimitMs && diff >= minVisDiff);
				if (inWindow) {
					var skipPosUpdate = false;
					if (hasSlNoteUpdate && !isOnlineModchartLocked()) {
						var nuEv = new CneNoteUpdateEvent(n, elapsed, strum);
						if (sl.onNoteUpdate != null && sl.onNoteUpdate.listeners.length > 0) sl.onNoteUpdate.dispatch(nuEv);
						if (hasScriptNoteUpdate && nuEv.__continue) scripts.event('onNoteUpdate', nuEv);
						if (nuEv.cancelled || nuEv.cancelPositionUpdate) skipPosUpdate = true;
					}
					if (!skipPosUpdate) {
					var speed = strum.getScrollSpeed(n);
					if (n.isSustainNote) {
						if (n.updateFlipY) n.flipY = (camDown != (speed < 0));
						if (!n.isSustainEnd && n.lastScrollSpeed != speed && n.frameHeight > 0) {
							n.lastScrollSpeed = speed;
							n.scale.y = (n.sustainLength * 0.45 * Math.abs(speed)) / n.frameHeight + (Math.max(n.gapFix, 1.5) / n.frameHeight);
							n.updateHitbox();
						}
					}
					var baseX:Float = n.strumRelativePos ? 0.0 : strum.x;
					var baseY:Float = n.strumRelativePos ? 0.0 : strum.y;
					var dist = diff * 0.45 * speed;
					var noteAng = strum.getNotesAngle(n);
					var allowCopyAng = strum.copyStrumAngle && n.copyStrumAngle;
					if (allowCopyAng && !n.isSustainNote) n.angle = strum.angle;
					var useAngle = (allowCopyAng && noteAng != 0.0);
					var centerOffY:Float = n.isSustainNote ? (strum.height * 0.5) : 0.0;
					if (useAngle) {
						var rad = (noteAng + 90.0) * flixel.math.FlxAngle.TO_RAD;
						var sY = (manualDown ? -dist : dist);
						if (n.updateNotesPosX) n.x = baseX + Math.cos(rad) * sY + (n.isSustainNote ? (strum.width - n.width) * 0.5 : 0.0);
						if (n.updateNotesPosY) n.y = baseY + centerOffY + Math.sin(rad) * sY - (n.isSustainNote && manualDown ? n.height : 0.0);
						if (n.isSustainNote) n.angle = noteAng;
					} else {
						if (n.updateNotesPosX) n.x = baseX + (n.isSustainNote ? (strum.width - n.width) * 0.5 : 0.0);
						if (n.updateNotesPosY) {
							if (n.isSustainNote) {
								n.y = baseY + centerOffY + (manualDown ? (-dist - n.height) : dist);
							} else {
								n.y = baseY + (manualDown ? -dist : dist);
							}
						}
					}
					if (CneModchartManager.instance != null && !isOnlineModchartLocked()) {
						CneModchartManager.instance.applyToNote(n, slIdx, n.noteData % sl.members.length, diff * 0.45 * Math.abs(speed), CneConductor.songPosition, manualDown);
					}
					// continuous sustain clipping at strum center line (matches Psych: stops eating & greys out while released, re-grabbable if held again)
					var fullyClipped = false;
					var holdHead:CneNote = n.isSustainNote ? (n.sustainParent != null ? n.sustainParent : n.prevNote) : null;
					var isRemoteOppSl:Bool = isRemoteOpponentStrumLine(sl);
					var laneIdx:Int = (sl.keyCount > 0) ? (((n.noteData % sl.keyCount) + sl.keyCount) % sl.keyCount) : n.noteData;
					var vSliceSusActive:Bool = isVSliceSustainsOn();
					var holdReleasedNow:Bool = (n.isSustainNote && vSliceSusActive && !sl.cpu && !isBotplay() && !isRemoteOppSl && !n.wasGoodHit && holdHead != null && holdHead.wasGoodHit && !isLanePressed(laneIdx));
					if (holdReleasedNow) {
						if (n._savedHoldColor == -1) n._savedHoldColor = n.color;
						n.color = 0xFF8C8C8C;
						n.alpha = 0.45;
						if (n.clipRect != null) {
							n.__lastClipPx = -1;
							n.clipRect = null;
						}
						if (_activeHoldCovers.exists(strum)) endVSliceHoldCover(strum, false);
					} else if (n.isSustainNote && vSliceSusActive && n._savedHoldColor != -1 && isLanePressed(laneIdx)) {
						n.color = n._savedHoldColor;
						n.alpha = strum.alpha;
						n._savedHoldColor = -1;
					}
					if (n.isSustainNote && n.updateNotesPosY && !useAngle && n.scale.y > 0 && !holdReleasedNow) {
						var strumCenterY = baseY + strum.height * 0.5;
						var parentHit:Bool = (n.sustainParent != null && n.sustainParent.wasGoodHit) || (n.prevNote != null && n.prevNote.wasGoodHit);
						var allowClip:Bool = (sl.cpu && !isRemoteOppSl) || isBotplay() || n.wasGoodHit || (parentHit && (isRemoteOppSl || !vSliceSusActive || isLanePressed(laneIdx)));
						if (allowClip) {
							if (!manualDown && n.y < strumCenterY) {
								var cutPx = (strumCenterY - n.y) / n.scale.y;
								if (cutPx >= n.frameHeight) {
									fullyClipped = true;
								} else {
									var cutInt = Math.round(cutPx);
									if (cutInt != n.__lastClipPx || n.clipRect == null) {
										n.__lastClipPx = cutInt;
										var cr = (n.clipRect != null) ? n.clipRect : flixel.math.FlxRect.get();
										cr.set(0, cutInt, n.frameWidth, n.frameHeight - cutInt);
										n.clipRect = cr;
									}
								}
							} else if (manualDown && (n.y + n.height) > strumCenterY) {
								var keepH = (strumCenterY - n.y) / n.scale.y;
								if (keepH <= 0) {
									fullyClipped = true;
								} else if (keepH < n.frameHeight) {
									var keepInt = Math.round(keepH);
									if (keepInt != n.__lastClipPx || n.clipRect == null) {
										n.__lastClipPx = keepInt;
										var cr = (n.clipRect != null) ? n.clipRect : flixel.math.FlxRect.get();
										cr.set(0, 0, n.frameWidth, keepInt);
										n.clipRect = cr;
									}
								}
							} else if (n.clipRect != null) {
								n.__lastClipPx = -1;
								n.clipRect = null;
							}
						} else if (n.clipRect != null) {
							n.__lastClipPx = -1;
							n.clipRect = null;
						}
					}
					if (forceHideOppSl) n.alpha = 0.0;
					n._cneFullyClipped = fullyClipped;
					n.visible = sl.visible && !fullyClipped && !forceHideOppSl;
					} else {
						if (forceHideOppSl) n.alpha = 0.0;
						n._cneFullyClipped = false;
						n.visible = sl.visible && !forceHideOppSl;
					}
				} else {
					n.visible = false;
				}

				if (isRemoteOpponentStrumLine(sl)) {
					if (n.onlinePendingHit && !n.wasGoodHit && diff <= 0) {
						n.onlinePendingHit = false;
						registerNoteHit(sl, n, false);
					} else if (!n.wasGoodHit && diff < -260.0) {
						n.tooLate = true;
						if (n.isSustainNote && sl.members != null && sl.members.length > 0) {
							var expS = sl.members[n.noteData % sl.members.length];
							if (expS != null && _activeHoldCovers.exists(expS)) endVSliceHoldCover(expS, false);
						}
						sl.deleteNote(n);
					}
				} else if (sl.cpu || isBotplay()) {
					if (!n.wasGoodHit && !n.avoid && diff <= 0) {
						registerNoteHit(sl, n, true);
					}
				} else {
					var hitWin = 166.0 * (n.earlyPressWindow > 0 ? n.earlyPressWindow : 1.0);
					n.canBeHit = (diff > -hitWin && diff < hitWin);
					if (n.isSustainNote && !n.wasGoodHit && !n.tooLate && diff <= 12.0 && diff > -hitWin) {
						var headRef:CneNote = (n.sustainParent != null) ? n.sustainParent : n.prevNote;
						var parentWasHit:Bool = (headRef != null) ? headRef.wasGoodHit : true;
						if (parentWasHit) {
							var k = (sl.keyCount > 0) ? (((n.noteData % sl.keyCount) + sl.keyCount) % sl.keyCount) : n.noteData;
							if (isLanePressed(k)) registerNoteHit(sl, n, false);
						}
					}
					if (diff < -200.0 && !n.wasGoodHit && !n.avoid && !n.tooLate) {
						var missHead:CneNote = n.isSustainNote ? (n.sustainParent != null ? n.sustainParent : n.prevNote) : null;
						if (n.isSustainNote && missHead != null) {
							if (!missHead.wasGoodHit) {
								n.tooLate = true;
							} else if (!missHead.droppedMidHold) {
								missHead.droppedMidHold = true;
								registerNoteMiss(sl, n, false);
							} else {
								n.tooLate = true;
							}
						} else {
							registerNoteMiss(sl, n, false);
						}
					}
				}
			}
		}

		// clear stuck V-Slice hold covers
		if (vsliceHoldCovers != null) {
			_staleHoldStrums.resize(0);
			for (st => hc in _activeHoldCovers) {
				if (st == null || !st.exists || !st.alive || hc == null || !hc.alive) {
					_staleHoldStrums.push(st);
				} else if (CneConductor.songPosition > hc.endSongTime + 65.0) {
					_staleHoldStrums.push(st);
				} else if (hc.ownerLine != null && !hc.ownerLine.cpu && !isBotplay() && !isLanePressed(st.ID)) {
					_staleHoldStrums.push(st);
				}
			}
			for (st in _staleHoldStrums) {
				var hc = _activeHoldCovers.get(st);
				var burst = (hc != null && hc.alive && hc.ownerLine != null && !hc.ownerLine.cpu && !isBotplay() && CneConductor.songPosition > hc.endSongTime + 65.0);
				endVSliceHoldCover(st, burst);
			}
		}
	}

	function pollPlayerInputs() {
		@:privateAccess var chatOrEmoteBlocking:Bool = (host != null && ((host.onlineChat != null && host.onlineChat.isInputActive()) || (host.onlineEmoteWheel != null && host.onlineEmoteWheel.isOpen)));
		if ((host != null && host.subState != null) || chatOrEmoteBlocking) {
			for (i in 0...touchJustPressedStates.length) touchJustPressedStates[i] = false;
			for (i in 0...touchHoldStates.length) touchHoldStates[i] = false;
			for (i in 0...touchJustReleasedStates.length) touchJustReleasedStates[i] = false;
			return;
		}
		var watchingReplay:Bool = (host != null && @:privateAccess host._isWatchingReplay && online.competitive.CompetitiveReplay.activePlayer != null);
		if (watchingReplay) {
			for (i in 0...touchJustPressedStates.length) touchJustPressedStates[i] = false;
			for (i in 0...touchJustReleasedStates.length) touchJustReleasedStates[i] = false;
			if (!startingSong && !paused && !endingSong) {
				if (host != null) host.updateReplaySpeedInput();
				var repClock:Float = (inst != null && inst.playing) ? (inst.time + CneOptions.songOffset) : CneConductor.songPosition;
				var repGhost:Bool = @:privateAccess host._replayGhostTap;
				var repDataObj:Dynamic = online.competitive.CompetitiveReplay.activeReplayData;
				var repSafeFrames:Float = (repDataObj != null && repDataObj.safe_frames != null) ? Std.parseFloat(Std.string(repDataObj.safe_frames)) : 10.0;
				if (Math.isNaN(repSafeFrames)) repSafeFrames = 10.0;
				if (repSafeFrames < 2.0) repSafeFrames = 2.0;
				if (repSafeFrames > 10.0) repSafeFrames = 10.0;
				var repHitWin:Float = (repSafeFrames / 60.0) * 1000.0;
				var pressedNow:Array<Bool> = [];
				while (_replayHeldLanes.length < keyCount) _replayHeldLanes.push(false);
				while (_replayPendingRelease.length < keyCount) _replayPendingRelease.push(false);
				// Apply releases deferred from the previous frame AFTER sustain checks ran.
				for (ri in 0...keyCount) {
					if (_replayPendingRelease[ri]) {
						_replayPendingRelease[ri] = false;
						_replayHeldLanes[ri] = false;
						for (sl in strumLines.members) {
							if (sl == null || sl.cpu || ri >= sl.keyCount) continue;
							var s = sl.members[ri];
							if (s != null) {
								s.playAnim('static', true);
								endVSliceHoldCover(s, false);
							}
						}
					}
				}
				online.competitive.CompetitiveReplay.activePlayer.pollDueEvents(repClock, function(lane:Int, pressed:Bool, evTime:Float) {
					if (lane < 0 || lane >= keyCount) return;
					while (pressedNow.length <= lane) pressedNow.push(false);
					if (pressed) {
						pressedNow[lane] = true;
						_replayPendingRelease[lane] = false;
						_replayHeldLanes[lane] = true;
						for (sl in strumLines.members) {
							if (sl == null || sl.cpu || lane >= sl.keyCount) continue;
							var s = sl.members[lane];
							var bestNote:CneNote = null;
							var bestTime:Float = Math.POSITIVE_INFINITY;
							var bestIsAvoid = true;
							var nMembers = sl.notes.members;
							var maxCheckTime = evTime + 250.0;
							var nIdx:Int = nMembers.length - 1;
							while (nIdx >= 0) {
								var n = nMembers[nIdx--];
								if (n == null || !n.exists) continue;
								if (n.strumTime > maxCheckTime) break;
								var normNoteData:Int = (sl.keyCount > 0) ? (((n.noteData % sl.keyCount) + sl.keyCount) % sl.keyCount) : n.noteData;
								if (!n.isSustainNote && !n.wasGoodHit && !n.tooLate && normNoteData == lane && Math.abs(n.strumTime - evTime) <= repHitWin) {
									var better = (bestNote == null)
										|| (bestIsAvoid && !n.avoid)
										|| (bestIsAvoid == n.avoid && n.strumTime < bestTime);
									if (better) {
										bestIsAvoid = n.avoid;
										bestTime = n.strumTime;
										bestNote = n;
									}
								}
							}
							if (bestNote != null) {
								var prevPos = CneConductor.songPosition;
								CneConductor.songPosition = evTime;
								registerNoteHit(sl, bestNote, false);
								CneConductor.songPosition = prevPos;
							} else if (s != null) {
								s.playAnim('pressed', true);
								if (!repGhost) registerNoteMiss(sl, null, true, lane);
							}
						}
					} else {
						// Always defer release until after this frame's sustain checks so hold tails
						// entering the hit window on the release frame are still credited cleanly.
						_replayPendingRelease[lane] = true;
					}
				});
				for (ri in 0...keyCount) {
					touchHoldStates[ri] = (ri < _replayHeldLanes.length && _replayHeldLanes[ri]);
				}
			}
			return;
		}
		var hb = mobile.TouchHitbox.current;
		for (i in 0...keyCount) {
			var jp = false;
			var pr = false;
			var jr = false;
			var binds = (i < songKeyBinds.length) ? songKeyBinds[i] : [];
			for (fk in binds) {
				if (fk <= 0) continue;
				if (FlxG.keys.checkStatus(fk, JUST_PRESSED)) jp = true;
				if (FlxG.keys.checkStatus(fk, PRESSED)) pr = true;
				if (FlxG.keys.checkStatus(fk, JUST_RELEASED)) jr = true;
			}
			if (hb != null && i < 20) {
				var act = getTouchActionForLane(hb, i);
				if (act != null) {
					if (hb.isJustPressed(act)) jp = true;
					if (hb.isPressed(act)) pr = true;
					if (hb.isJustReleased(act)) jr = true;
				}
			}
			touchJustPressedStates[i] = jp;
			touchHoldStates[i] = pr;
			touchJustReleasedStates[i] = jr;
		}

		if (isBotplay() || startingSong) return;

		for (sl in strumLines.members) {
			if (sl == null || sl.cpu) continue;
			for (lane in 0...sl.keyCount) {
				var s = sl.members[lane];
				if (s == null) continue;
				var laneJP = (lane < touchJustPressedStates.length && touchJustPressedStates[lane]);
				var laneJR = (lane < touchJustReleasedStates.length && touchJustReleasedStates[lane]);
				var lanePR = (lane < touchHoldStates.length && touchHoldStates[lane]);
				var hbJP = false;
				var hbJR = false;
				var hbPR = false;
				if (hb != null && lane < 20) {
					var act = getTouchActionForLane(hb, lane);
					if (act != null) {
						hbJP = hb.isJustPressed(act);
						hbPR = hb.isPressed(act);
						hbJR = hb.isJustReleased(act);
					}
				}
				if (portedKeyCount <= 0 && s.getJustPressed != null && Reflect.isFunction(s.getJustPressed)) {
					try { laneJP = (Reflect.callMethod(s, s.getJustPressed, [sl]) == true) || hbJP; } catch (_:Dynamic) {}
				}
				if (portedKeyCount <= 0 && s.getJustReleased != null && Reflect.isFunction(s.getJustReleased)) {
					try { laneJR = (Reflect.callMethod(s, s.getJustReleased, [sl]) == true) || hbJR; } catch (_:Dynamic) {}
				}
				if (portedKeyCount <= 0 && s.getPressed != null && Reflect.isFunction(s.getPressed)) {
					try { lanePR = (Reflect.callMethod(s, s.getPressed, [sl]) == true) || hbPR; } catch (_:Dynamic) {}
				}
				if (lane < touchHoldStates.length) touchHoldStates[lane] = lanePR;
				var gracePrevJP = false;
				if (!laneJP && CneConductor.songPosition <= _keyChangeGraceUntil && lane < _prevKeyBinds.length) {
					for (fk in _prevKeyBinds[lane]) {
						if (fk > 0 && FlxG.keys.checkStatus(fk, JUST_PRESSED)) { gracePrevJP = true; break; }
					}
				}
				if (laneJP || gracePrevJP) {
					if (online.competitive.CompetitiveReplay.activeRecorder != null)
						online.competitive.CompetitiveReplay.activeRecorder.recordLaneEvent(lane, true, CneConductor.songPosition);
					// notes are sorted DESCENDING by strumTime (earliest active notes at length - 1)
					var bestNote:CneNote = null;
					var bestTime:Float = Math.POSITIVE_INFINITY;
					var bestIsAvoid = true;
					var nMembers = sl.notes.members;
					var maxCheckTime = CneConductor.songPosition + 250.0;
					var nIdx:Int = nMembers.length - 1;
					while (nIdx >= 0) {
						var n = nMembers[nIdx--];
						if (n == null || !n.exists) continue;
						if (n.strumTime > maxCheckTime) break;
						var normNoteData:Int = (sl.keyCount > 0) ? (((n.noteData % sl.keyCount) + sl.keyCount) % sl.keyCount) : n.noteData;
						if (gracePrevJP && !laneJP && n.strumTime > _keyChangeGraceMaxNoteTime) continue;
						if (!n.isSustainNote && !n.wasGoodHit && n.canBeHit && normNoteData == lane) {
							var better = (bestNote == null)
								|| (bestIsAvoid && !n.avoid)
								|| (bestIsAvoid == n.avoid && n.strumTime < bestTime);
							if (better) {
								bestIsAvoid = n.avoid;
								bestTime = n.strumTime;
								bestNote = n;
							}
						}
					}
					if (bestNote != null) {
						registerNoteHit(sl, bestNote, false);
					} else if (laneJP) {
						s.playAnim('pressed', true);
						if (online.OnlineManager.isInMatch())
							online.OnlineManager.sendStrumPlay('pressed', lane, 0);
						if (!CneOptions.ghostTapping) registerNoteMiss(sl, null, true, lane);
					}
				} else if (laneJR) {
					if (online.competitive.CompetitiveReplay.activeRecorder != null)
						online.competitive.CompetitiveReplay.activeRecorder.recordLaneEvent(lane, false, CneConductor.songPosition);
					s.playAnim('static', true);
					if (online.OnlineManager.isInMatch())
						online.OnlineManager.sendStrumPlay('static', lane, 0);
					endVSliceHoldCover(s, false);
				} else if (!lanePR && _activeHoldCovers.exists(s)) {
					endVSliceHoldCover(s, false);
				}
			}
		}
	}

	inline function isLanePressed(lane:Int):Bool {
		return (lane >= 0 && lane < touchHoldStates.length) ? touchHoldStates[lane] : false;
	}

	inline function isVSliceSustainsOn():Bool {
		return ClientPrefs.data != null && ClientPrefs.data.vsliceSustains && vsliceHoldCovers != null;
	}

	public function clearHoldCoversForStrumLine(sl:CneStrumLine) {
		if (sl == null) return;
		_staleHoldStrums.resize(0);
		for (st => hc in _activeHoldCovers) {
			if (st == null || hc == null || hc.ownerLine == sl || (sl.members != null && sl.members.contains(st)))
				_staleHoldStrums.push(st);
		}
		for (st in _staleHoldStrums) endVSliceHoldCover(st, false);
	}

	function startVSliceHoldCover(sl:CneStrumLine, strum:CneStrum, noteData:Int, ?sourceNote:CneNote, ?holdEndMs:Float = 0.0) {
		if (!isVSliceSustainsOn() || strum == null || !strum.exists || !strum.visible || strum.alpha <= 0.01
			|| (sl != null && (!sl.exists || !sl.visible))) return;
		var cur = _activeHoldCovers.get(strum);
		if (cur != null && cur.alive && !cur.isEnding) {
			if (holdEndMs > cur.endSongTime) cur.endSongTime = holdEndMs;
			return;
		}
		var pat = (sl != null) ? CneMultiKey.getPatternForCount(sl.keyCount) : [0, 1, 2, 3];
		var colDir = pat[noteData % pat.length] % 4;
		var hc = vsliceHoldCovers.recycle(CneHoldCover);
		hc.startFor(strum, colDir, sourceNote, sl, holdEndMs);
		if (!vsliceHoldCovers.members.contains(hc)) vsliceHoldCovers.add(hc);
		_activeHoldCovers.set(strum, hc);
	}

	function endVSliceHoldCover(strum:CneStrum, playBurst:Bool) {
		if (strum == null) return;
		var cur = _activeHoldCovers.get(strum);
		if (cur == null) return;
		_activeHoldCovers.remove(strum);
		if (playBurst && cur.alive) cur.playEnd();
		else cur.kill();
	}

	function registerNoteHit(sl:CneStrumLine, n:CneNote, isBotOrCpu:Bool) {
		if (n == null || n.wasGoodHit) return;
		n.wasGoodHit = true;

		var isPlr = !sl.cpu;
		var mainChar = (sl.characters != null && sl.characters.length > 0) ? sl.characters[0] : null;
		var defaultDir = CneMultiKey.resolveSingDirection(sl, n.noteData, mainChar);
		var ev = new CneNoteHitEvent(n, mainChar, sl.characters, isPlr, defaultDir, sl.members.indexOf(sl.members[n.noteData % sl.members.length]));
		ev.healthIcon = isPlr ? iconP1 : iconP2;
		ev.misses = misses;
		if (isPlr && !n.isSustainNote && !n.noRating) {
			var r = ratingManager.judgeNote(Math.abs(n.strumTime - CneConductor.songPosition));
			ev.rating = r.name;
			ev.score = r.score;
			ev.accuracy = r.accuracy;
			ev.healthGain = r.health;
			ev.showSplash = r.splash;
		} else {
			ev.showRating = false;
			ev.showCombo = false;
			ev.showSplash = false;
			if (n.isSustainNote) {
				ev.score = 10;
				ev.healthGain = 0.008;
			}
		}

		sl.onHit.dispatch(ev);
		scripts.event(isPlr ? 'onPlayerHit' : 'onDadHit', ev);
		scripts.event('onNoteHit', ev);
		CneGlobalScript.event(isPlr ? 'onPlayerHit' : 'onDadHit', ev);

		if (ev.cancelled) return;

		if (!ev.animCancelled) {
			var myExChar:CneCharacter = (isPlr && online.OnlineManager.isInMatch() && online.OnlineManager.myId != null)
				? _onlineExtraChars.get(online.OnlineManager.myId)
				: null;
			if (myExChar != null) {
				myExChar.sing(ev.direction, sl.altAnim + ev.animSuffix, 'SING', ev.forceAnim);
			} else {
				var singChars = (ev.characters != null) ? ev.characters : sl.characters;
				for (c in singChars) if (c != null) c.sing(ev.direction, sl.altAnim + ev.animSuffix, 'SING', ev.forceAnim);
			}
		}
		if (!ev.strumGlowCancelled) {
			var s = sl.members[n.noteData % sl.members.length];
			if (s != null) {
				if (sl.cpu || isBotplay()) s.press(n.isSustainNote ? 0.1 : 0.15);
				else s.playAnim('confirm', true);
				var strumVisNow:Bool = (sl.exists && sl.visible && s.exists && s.visible && s.alpha > 0.01);
				var allowSplash:Bool = strumVisNow && ((isPlr && ev.showSplash)
					|| (online.OnlineManager.isInMatch() && sl.cpu && ClientPrefs.data != null && ClientPrefs.data.onlineOpponentNoteSplashes && isRemoteOpponentStrumLine(sl)));
				if (allowSplash && splashHandler != null && !n.isSustainNote)
					splashHandler.showSplash(n.splash, s);
				var allowHoldCover:Bool = strumVisNow && isVSliceSustainsOn()
					&& (!online.OnlineManager.isInMatch() || !sl.cpu || ClientPrefs.data == null || ClientPrefs.data.onlineOpponentVSliceSustains);
				if (allowHoldCover) {
					if (!n.isSustainNote && n.tail != null && n.tail.length > 0) {
						var colorSrc:CneNote = n;
						var endMs:Float = n.strumTime + Math.max(n.totalSustainLength, n.sustainLength);
						startVSliceHoldCover(sl, s, n.noteData, colorSrc, endMs);
					} else if (n.isSustainNote) {
						if (n.isSustainEnd || n.nextSustain == null) {
							endVSliceHoldCover(s, isPlr && !isBotplay());
						} else {
							var endMs:Float = (n.sustainParent != null)
								? (n.sustainParent.strumTime + Math.max(n.sustainParent.totalSustainLength, n.totalSustainLength))
								: (n.strumTime + Math.max(n.sustainLength, 100.0));
							startVSliceHoldCover(sl, s, n.noteData, n.sustainParent != null ? n.sustainParent : n, endMs);
						}
					}
				}
			}
		}
		if (!ev.preventVocalsUnmute) {
			if (vocals != null) vocals.volume = 1.0;
			if (sl.vocals != null) sl.vocals.volume = 1.0;
		}

		if (isPlr) {
			if (ev.countScore) songScore += ev.score;
			health = Math.min(maxHealth, health + ev.healthGain * (opponentMode ? -1 : 1));
			if (!n.isSustainNote) {
				if (ev.countAsCombo) {
					combo++;
					if (combo > maxCombo) maxCombo = combo;
				}
				totalNotesPlayed++;
				accuracySum += ev.accuracy;
				switch (ev.rating) {
					case 'sick': sicks++;
					case 'good': goods++;
					case 'bad': bads++;
					default: shits++;
				}
				// honor both showRating and displayRating (StarryGameUi compatibility)
				if (ev.showRating) popRating(ev.rating, ev.ratingPrefix, ev.ratingPostfix, ev.ratingScale);
				if (ev.showCombo) popCombo(combo, ev.ratingPrefix, ev.ratingPostfix, ev.numScale);
			}
			updateScoreText();
			if (online.OnlineManager.isInMatch()) {
				online.OnlineManager.sendNoteHit(n.strumTime, n.noteData, n.isSustainNote, ev.rating, songScore, misses, maxCombo, sicks, goods, bads, shits, accuracy * 100.0);
				if (host != null) @:privateAccess if (host.onlineLeaderboard != null) host.onlineLeaderboard.markDirty();
			}
		}

		if (ev.deleteNote && !n.isSustainNote) {
			sl.deleteNote(n);
		}
		ev.cancelled = false;
		ev.__continue = true;
		scripts.event('onPostNoteHit', ev);
		if (ev.__continue) CneGlobalScript.event('onPostNoteHit', ev);
	}

	var _diagMissCount:Int = 0;
	var _lastMissSndStamp:Float = 0.0;
	var _missSnd:FlxSound = null;

	function updateRageDiag(elapsed:Float) {
		if (!FlxG.keys.justPressed.F8) return;
		if (strumLines == null || strumLines.members == null || strumLines.members.length < 2) return;
		var sl = strumLines.members[1];
		if (sl == null || sl.members == null || sl.members.length == 0) return;

		var parts:Array<String> = [];
		var seenSh:Array<Dynamic> = [];
		var dupStrumSh:Int = 0;
		for (s in sl.members) {
			if (s == null) continue;
			var cs:CneShader = (s.shader != null && Std.isOfType(s.shader, CneShader)) ? cast s.shader : null;
			if (cs != null) {
				if (seenSh.contains(cs)) dupStrumSh++;
				else seenSh.push(cs);
			}
			var sx = (cs != null) ? Math.round((cs.hget('screenX') : Float)) : -1;
			var sy = (cs != null) ? Math.round((cs.hget('screenY') : Float)) : -1;
			var sid = (cs != null) ? Std.string(cs.hget('strumID')) : '-';
			var xs = (cs != null) ? Math.round(((cs.hget('xSplit_value') : Float) * 10)) / 10 : 0;
			var ax = (cs != null) ? Math.round(((cs.hget('angleXSplit_value') : Float) * 10)) / 10 : 0;
			var ay = (cs != null) ? Math.round(((cs.hget('angleYSplit_value') : Float) * 10)) / 10 : 0;
			var az = (cs != null) ? Math.round(((cs.hget('angleZSplit_value') : Float) * 10)) / 10 : 0;
			parts.push('s${s.ID}(x=${Math.round(s.x)},y=${Math.round(s.y)},w=${Math.round(s.width)},ox=${Math.round(s.origin.x)},off=${Math.round(s.offset.x)}/${Math.round(s.offset.y)},sc=${Math.round(s.scale.x*100)/100},scr=${sx}/${sy},uID=${sid},xs=${xs},a=${ax}/${ay}/${az})');
		}
		var dupNoteSh:Int = 0;
		var nParts:Array<String> = [];
		if (sl.notes != null && sl.notes.members != null) {
			var i = sl.notes.members.length - 1;
			var maxT = CneConductor.songPosition + 1500.0;
			while (i >= 0) {
				var n = sl.notes.members[i--];
				if (n == null || !n.exists) continue;
				if (n.strumTime > maxT) break;
				var ncs:CneShader = (n.shader != null && Std.isOfType(n.shader, CneShader)) ? cast n.shader : null;
				if (ncs != null) {
					if (seenSh.contains(ncs)) dupNoteSh++;
					else seenSh.push(ncs);
				}
				if (nParts.length < 3) {
					var nsx = (ncs != null) ? Math.round((ncs.hget('screenX') : Float)) : -1;
					var nsy = (ncs != null) ? Math.round((ncs.hget('screenY') : Float)) : -1;
					var ncp = (ncs != null) ? Std.string(ncs.hget('noteCurPos')) : '-';
					var nuid = (ncs != null) ? Std.string(ncs.hget('strumID')) : '-';
					nParts.push('n(d=${n.noteData},sus=${n.isSustainNote},x=${Math.round(n.x)},y=${Math.round(n.y)},scr=${nsx}/${nsy},uID=${nuid},cp=${ncp},sh=${ncs != null})');
				}
			}
		}
		backend.DebugTrace.code('DIAG:RAGE', 't=${Math.round(CneConductor.songPosition)}ms step=${Math.round(CneConductor.curStepFloat*10)/10} dupS=${dupStrumSh} dupN=${dupNoteSh} camHUD(z=${Math.round(camHUD.zoom*100)/100},a=${Math.round(camHUD.angle*10)/10},f=${camHUD.filters != null ? camHUD.filters.length : 0}) | ${parts.join(" ")} | ${nParts.join(" ")}');
	}

	function registerNoteMiss(sl:CneStrumLine, n:CneNote, ghost:Bool, ?laneOverride:Int = 0) {
		if (n != null) {
			if (n.tooLate) return;
			n.tooLate = true;
		}
		var mainChar = (sl.characters != null && sl.characters.length > 0) ? sl.characters[0] : null;
		var lane = (n != null) ? n.noteData : laneOverride;
		var ev = new CneNoteMissEvent(n, mainChar, sl.characters, lane % 4, lane, ghost);
		ev.playerID = sl.ID;
		sl.onMiss.dispatch(ev);
		scripts.event('onPlayerMiss', ev);
		if (ev.__continue) CneGlobalScript.event('onPlayerMiss', ev);
		if (_diagMissCount < 30) {
			_diagMissCount++;
			var iv:Float = (inst != null) ? Math.round(inst.volume * 100) / 100 : -1;
			var vv:Float = (vocals != null) ? Math.round(vocals.volume * 100) / 100 : -1;
			backend.DebugTrace.code('DIAG:MISS', 't=${Math.round(CneConductor.songPosition)}ms ghost=${ghost} lane=${lane} sus=${n != null && n.isSustainNote} nt=${n != null ? n.noteType : "null"} vis=${n != null ? n.visible : true} slVis=${sl.visible} kc=${sl.keyCount} port=${portedKeyCount} cancel=${ev.cancelled} del=${ev.deleteNote} play=${ev.playMissSound} mv=${ev.missVolume} instV=${iv} vocV=${vv} misses=${misses}');
		}
		if (ev.cancelled) return;

		if (!ev.animCancelled) {
			var dir = CneMultiKey.resolveSingDirection(sl, lane, mainChar);
			var myExMiss:CneCharacter = (!sl.cpu && online.OnlineManager.isInMatch() && online.OnlineManager.myId != null)
				? _onlineExtraChars.get(online.OnlineManager.myId)
				: null;
			if (myExMiss != null) {
				myExMiss.playSingAnim(dir, '', 'MISS', ev.forceAnim);
			} else {
				var missChars = (ev.characters != null) ? ev.characters : sl.characters;
				for (c in missChars) if (c != null) c.playSingAnim(dir, '', 'MISS', ev.forceAnim);
			}
		}
		if (ev.gfSad && gf != null && ev.gfSadAnim != null && gf.hasAnim(ev.gfSadAnim)) {
			gf.playAnim(ev.gfSadAnim, ev.forceGfAnim);
		}
		if (ev.muteVocals) {
			if (vocals != null) vocals.volume = 0.0;
			if (sl.vocals != null) sl.vocals.volume = 0.0;
		}
		if (ev.resetCombo) combo = 0;
		misses += ev.misses;
		songScore += ev.score;
		totalNotesPlayed++;
		health = Math.max(minHealth, health + ev.healthGain);
		if (ev.playMissSound && ev.missSound != null && (n == null || !n.isSustainNote)) {
			var nowStamp:Float = haxe.Timer.stamp();
			// Single reusable channel + cooldown so dense spam charts (e.g. 8K RAGE) never stack overlapping miss sounds
			if (nowStamp - _lastMissSndStamp >= 0.25 && (_missSnd == null || !_missSnd.playing || (nowStamp - _lastMissSndStamp >= 0.35))) {
				_lastMissSndStamp = nowStamp;
				var s = Paths.sound('missnote' + FlxG.random.int(1, 3));
				if (s != null) {
					if (_missSnd == null) {
						_missSnd = new FlxSound();
						FlxG.sound.list.add(_missSnd);
					} else {
						_missSnd.stop();
					}
					_missSnd.loadEmbedded(s, false, false);
					_missSnd.looped = false;
					_missSnd.autoDestroy = false;
					_missSnd.volume = ev.missVolume;
					_missSnd.play(true, 0);
				}
			}
		}
		updateScoreText();
		if (online.OnlineManager.isInMatch()) {
			online.OnlineManager.sendNoteMiss(n != null ? n.strumTime : CneConductor.songPosition, lane, n != null && n.isSustainNote, songScore, misses, accuracy * 100.0);
			if (host != null) @:privateAccess if (host.onlineLeaderboard != null) host.onlineLeaderboard.markDirty();
		}
		if (sl != null && sl.members != null && sl.members.length > 0 && n != null && n.isSustainNote) {
			var msStrum = sl.members[lane % sl.members.length];
			if (msStrum != null && _activeHoldCovers.exists(msStrum)) endVSliceHoldCover(msStrum, false);
		}
		if (n != null && ev.deleteNote) {
			sl.deleteNote(n);
		}
		ev.cancelled = false;
		ev.__continue = true;
		scripts.event('onPostPlayerMiss', ev);
		if (ev.__continue) CneGlobalScript.event('onPostPlayerMiss', ev);
	}

	function getCachedUiGraphic(name:String, prefix:String, postfix:String):FlxGraphic {
		var path = (prefix != null ? prefix : '') + name + (postfix != null ? postfix : '');
		if (_uiGraphicCache.exists(path)) {
			var cg = _uiGraphicCache.get(path);
			if (cg != null && Paths.isGraphicValid(cg)) return cg;
			_uiGraphicCache.remove(path);
		}
		var g:FlxGraphic = null;
		if (CneAssets.exists(CnePaths.image(path))) g = CnePaths.getGraphic(path, true);
		if (g == null) g = Paths.image(name);
		if (g != null && Paths.isGraphicValid(g)) _uiGraphicCache.set(path, g);
		return g;
	}

	function popRating(rating:String, prefix:String, postfix:String, scale:Float) {
		if (comboGroup == null) return;
		var g = getCachedUiGraphic(rating, prefix, postfix);
		if (g == null) return;
		var spr:CneSprite = cast comboGroup.recycleLoop(CneSprite);
		if (spr == null) return;
		FlxTween.cancelTweensOf(spr);
		if (spr.graphic != g) spr.loadGraphic(g);
		spr.alpha = 1.0;
		spr.visible = true;
		spr.scale.set(scale, scale);
		spr.updateHitbox();
		if (comboGroup.cameras != null && comboGroup.cameras.length > 0 && (spr.cameras == null || spr.cameras.length == 0 || spr.cameras[0] != comboGroup.cameras[0]))
			spr.cameras = comboGroup.cameras;
		var cam = (comboGroup.cameras != null && comboGroup.cameras.length > 0) ? comboGroup.cameras[0] : null;
		var isFlippedHud = (cam != null && Std.isOfType(cam, CneHudCamera) && cast(cam, CneHudCamera).downscroll);
		if (isFlippedHud) {
			spr.acceleration.set(0, -550);
			spr.velocity.set(-FlxG.random.int(0, 10), FlxG.random.int(140, 175));
			spr.setPosition(comboGroup.x - 40, FlxG.height - (comboGroup.y - 60) - spr.height);
		} else {
			spr.acceleration.set(0, 550);
			spr.velocity.set(-FlxG.random.int(0, 10), -FlxG.random.int(140, 175));
			spr.setPosition(comboGroup.x - 40, comboGroup.y - 60);
		}
		FlxTween.tween(spr, {alpha: 0}, 0.2, {
			startDelay: CneConductor.crochet * 0.001,
			onComplete: function(_) { spr.kill(); }
		});
	}

	function popCombo(c:Int, prefix:String, postfix:String, scale:Float) {
		if (comboGroup == null) return;
		if (c < 10 && c != 0) return;
		var str = Std.string(c);
		while (str.length < 3) str = '0' + str;
		for (i in 0...str.length) {
			var g = getCachedUiGraphic('num' + str.charAt(i), prefix, postfix);
			if (g == null) continue;
			var numSpr:CneSprite = cast comboGroup.recycleLoop(CneSprite);
			if (numSpr == null) continue;
			FlxTween.cancelTweensOf(numSpr);
			if (numSpr.graphic != g) numSpr.loadGraphic(g);
			numSpr.alpha = 1.0;
			numSpr.visible = true;
			numSpr.scale.set(scale, scale);
			numSpr.updateHitbox();
			if (comboGroup.cameras != null && comboGroup.cameras.length > 0 && (numSpr.cameras == null || numSpr.cameras.length == 0 || numSpr.cameras[0] != comboGroup.cameras[0]))
				numSpr.cameras = comboGroup.cameras;
			var cam = (comboGroup.cameras != null && comboGroup.cameras.length > 0) ? comboGroup.cameras[0] : null;
			var isFlippedHud = (cam != null && Std.isOfType(cam, CneHudCamera) && cast(cam, CneHudCamera).downscroll);
			if (isFlippedHud) {
				numSpr.acceleration.set(0, -FlxG.random.int(200, 300));
				numSpr.velocity.set(FlxG.random.float(-5, 5), FlxG.random.int(140, 160));
				numSpr.setPosition((comboGroup.x - 90) + (43 * i), FlxG.height - (comboGroup.y + 80) - numSpr.height);
			} else {
				numSpr.acceleration.set(0, FlxG.random.int(200, 300));
				numSpr.velocity.set(FlxG.random.float(-5, 5), -FlxG.random.int(140, 160));
				numSpr.setPosition((comboGroup.x - 90) + (43 * i), comboGroup.y + 80);
			}
			FlxTween.tween(numSpr, {alpha: 0}, 0.2, {
				startDelay: CneConductor.crochet * 0.002,
				onComplete: function(_) { numSpr.kill(); }
			});
		}
	}

	function popRemoteJudgement(ratingName:String, oppCombo:Int, ?playerId:String = '', ?isBfSide:Null<Bool> = null) {
		if (camHUD == null || !camHUD.visible || (ClientPrefs.data != null && ClientPrefs.data.hideHud)) return;
		if (_onlineRemoteComboGroup == null) {
			_onlineRemoteComboGroup = new FlxTypedGroup<CneSprite>();
			_onlineRemoteComboGroup.cameras = [camHUD];
			add(_onlineRemoteComboGroup);
		}
		if (_onlineRemoteNameGroup == null) {
			_onlineRemoteNameGroup = new FlxTypedGroup<CneText>();
			_onlineRemoteNameGroup.cameras = [camHUD];
			add(_onlineRemoteNameGroup);
		}

		var ownerKey:String = (playerId != null && playerId.length > 0) ? playerId : '__opp__';
		var effBf:Bool = (isBfSide != null) ? isBfSide : !online.OnlineManager.playsAsBF();
		var myId:String = (online.OnlineManager.myId != null) ? online.OnlineManager.myId : '';
		var slots:Array<{id:String, bfSide:Bool, slotIndex:Int, name:String}> = [];
		var seenIds:Map<String, Bool> = new Map();
		if (online.OnlineManager.room != null && online.OnlineManager.room.members != null) {
			for (m in online.OnlineManager.room.members) {
				if (m == null || m.isSpectator || m.id == null || m.id.length == 0 || m.id == myId || seenIds.exists(m.id)) continue;
				seenIds.set(m.id, true);
				var ls = online.OnlineManager.liveScores.get(m.id);
				slots.push({
					id: m.id,
					bfSide: (ls != null) ? ls.bfSide : m.bfSide,
					slotIndex: (ls != null) ? ls.slotIndex : 0,
					name: (ls != null && ls.name != null && ls.name.trim().length > 0) ? ls.name.trim() : (m.name != null ? m.name.trim() : '')
				});
			}
		}
		for (ls in online.OnlineManager.liveScores) {
			if (ls == null || ls.id == null || ls.id.length == 0 || ls.id == myId || seenIds.exists(ls.id)) continue;
			seenIds.set(ls.id, true);
			slots.push({id: ls.id, bfSide: ls.bfSide, slotIndex: ls.slotIndex, name: ls.name != null ? ls.name.trim() : ''});
		}
		slots.sort(function(a, b):Int {
			if (a.bfSide != b.bfSide) return a.bfSide ? 1 : -1;
			if (a.slotIndex != b.slotIndex) return a.slotIndex - b.slotIndex;
			return Reflect.compare(a.id, b.id);
		});

		var totalRemotes:Int = Std.int(Math.max(1, slots.length));
		var showMulti:Bool = (totalRemotes >= 2);
		var maxCap:Int = Std.int(Math.min(72, 20 * totalRemotes));

		if (ClientPrefs.data != null && !ClientPrefs.data.comboStacking && _onlineRemoteComboGroup.members.length > 0) {
			for (spr in _onlineRemoteComboGroup.members) {
				if (spr == null || !spr.alive) continue;
				if (!showMulti || _onlineRemotePopupOwners.get(spr) == ownerKey) {
					FlxTween.cancelTweensOf(spr);
					_onlineRemotePopupOwners.remove(spr);
					spr.kill();
				}
			}
			for (lbl in _onlineRemoteNameGroup.members) {
				if (lbl == null || !lbl.alive) continue;
				if (!showMulti || _onlineRemotePopupOwners.get(lbl) == ownerKey) {
					FlxTween.cancelTweensOf(lbl);
					_onlineRemotePopupOwners.remove(lbl);
					lbl.kill();
				}
			}
		} else {
			var aliveCount = 0;
			for (spr in _onlineRemoteComboGroup.members) if (spr != null && spr.alive) aliveCount++;
			if (aliveCount > maxCap) {
				var toKill = aliveCount - (maxCap - 4);
				for (spr in _onlineRemoteComboGroup.members) {
					if (toKill <= 0) break;
					if (spr != null && spr.alive) {
						FlxTween.cancelTweensOf(spr);
						_onlineRemotePopupOwners.remove(spr);
						spr.kill();
						toKill--;
					}
				}
			}
		}

		var rLow:String = (ratingName != null) ? ratingName.trim().toLowerCase() : '';
		var imgName:String = switch (rLow) {
			case 'good': 'good';
			case 'bad': 'bad';
			case 'shit': 'shit';
			default: 'sick';
		};
		var rGfx = getCachedUiGraphic(imgName, '', '');
		if (rGfx == null) return;

		var hudW:Float = (camHUD != null && camHUD.width > 0) ? camHUD.width : FlxG.width;
		var isSameSide:Bool = (effBf == online.OnlineManager.playsAsBF());
		var targetSl:CneStrumLine = getPrimaryOnlineStrumLine(effBf ? PLAYER : OPPONENT);
		var anchorX:Float = effBf ? (hudW * 0.76) : (hudW * 0.24);
		if (targetSl != null && targetSl.members != null && targetSl.members.length > 0) {
			var minX = 99999.0;
			var maxX = -99999.0;
			for (st in targetSl.members) {
				if (st != null && st.exists) {
					if (st.x < minX) minX = st.x;
					if (st.x + st.width > maxX) maxX = st.x + st.width;
				}
			}
			if (maxX > minX) anchorX = (minX + maxX) * 0.5;
		}
		var isFlippedHud:Bool = Std.isOfType(camHUD, CneHudCamera) && cast(camHUD, CneHudCamera).downscroll;
		var baseY:Float = isSameSide ? (FlxG.height * 0.60) : (FlxG.height * 0.42);

		var dispName:String = '';
		if (showMulti) {
			var sidePeers:Array<String> = [];
			for (s in slots) {
				if (s.bfSide == effBf) sidePeers.push(s.id);
				if (s.id == playerId) dispName = s.name;
			}
			var slotIdx:Int = (playerId != null && playerId.length > 0) ? sidePeers.indexOf(playerId) : 0;
			if (slotIdx < 0) slotIdx = 0;
			var slotCount:Int = sidePeers.length;
			if (slotCount >= 2) {
				var cols:Int = Std.int(Math.min(slotCount, 3));
				var colIdx:Int = slotIdx % cols;
				var rowIdx:Int = Math.floor(slotIdx / cols);
				var colGap:Float = Math.min(180.0, (hudW * 0.44) / cols);
				anchorX += (colIdx - (cols - 1) * 0.5) * colGap;
				baseY += (rowIdx - 0.5) * 96.0;
			}
		}

		var scaleMult:Float = showMulti ? 0.52 : 0.62;
		var spr:CneSprite = _onlineRemoteComboGroup.recycle(CneSprite);
		if (spr == null) return;
		FlxTween.cancelTweensOf(spr);
		spr.revive();
		spr.loadGraphic(rGfx);
		spr.cameras = [camHUD];
		spr.scrollFactor.set();
		spr.alpha = 0.88;
		spr.visible = true;
		spr.scale.set(scaleMult, scaleMult);
		spr.updateHitbox();
		var posX:Float = Math.max(12.0, Math.min(hudW - spr.width - 12.0, anchorX - spr.width * 0.5));
		var posY:Float = isFlippedHud ? (FlxG.height - baseY - spr.height) : baseY;
		spr.setPosition(posX, posY);
		if (isFlippedHud) {
			spr.acceleration.set(0, -480);
			spr.velocity.set(-FlxG.random.int(0, 8), FlxG.random.int(110, 145));
		} else {
			spr.acceleration.set(0, 480);
			spr.velocity.set(-FlxG.random.int(0, 8), -FlxG.random.int(110, 145));
		}
		_onlineRemotePopupOwners.set(spr, ownerKey);
		FlxTween.tween(spr, {alpha: 0}, 0.2, {
			startDelay: CneConductor.crochet * 0.001,
			onComplete: function(_) { _onlineRemotePopupOwners.remove(spr); spr.kill(); }
		});

		if (oppCombo >= 10) {
			var cStr = Std.string(oppCombo);
			while (cStr.length < 3) cStr = '0' + cStr;
			var numScale:Float = showMulti ? 0.36 : 0.44;
			var digitStep:Float = showMulti ? 28.0 : 34.0;
			var startNumX:Float = anchorX - (cStr.length * digitStep * 0.5);
			var numBaseY:Float = isFlippedHud ? (posY - 38.0) : (posY + spr.height + 4.0);
			for (i in 0...cStr.length) {
				var ng = getCachedUiGraphic('num' + cStr.charAt(i), '', '');
				if (ng == null) continue;
				var numSpr:CneSprite = _onlineRemoteComboGroup.recycle(CneSprite);
				if (numSpr == null) continue;
				FlxTween.cancelTweensOf(numSpr);
				numSpr.revive();
				numSpr.loadGraphic(ng);
				numSpr.cameras = [camHUD];
				numSpr.scrollFactor.set();
				numSpr.alpha = 0.86;
				numSpr.visible = true;
				numSpr.scale.set(numScale, numScale);
				numSpr.updateHitbox();
				numSpr.setPosition(startNumX + i * digitStep, numBaseY);
				if (isFlippedHud) {
					numSpr.acceleration.set(0, -220);
					numSpr.velocity.set(FlxG.random.float(-4, 4), FlxG.random.int(100, 130));
				} else {
					numSpr.acceleration.set(0, 220);
					numSpr.velocity.set(FlxG.random.float(-4, 4), -FlxG.random.int(100, 130));
				}
				_onlineRemotePopupOwners.set(numSpr, ownerKey);
				FlxTween.tween(numSpr, {alpha: 0}, 0.2, {
					startDelay: CneConductor.crochet * 0.0018,
					onComplete: function(_) { _onlineRemotePopupOwners.remove(numSpr); numSpr.kill(); }
				});
			}
		}

		if (showMulti && dispName.length > 0) {
			var lbl:CneText = _onlineRemoteNameGroup.recycle(CneText, function() {
				var t = new CneText(0, 0, 140, '', 12);
				t.setFormat(Paths.font('vcr.ttf'), 12, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
				t.borderSize = 1.25;
				t.scrollFactor.set();
				t.cameras = [camHUD];
				return t;
			});
			if (lbl != null) {
				FlxTween.cancelTweensOf(lbl);
				lbl.revive();
				lbl.text = (dispName.length > 14) ? (dispName.substr(0, 13) + '.') : dispName;
				lbl.alpha = 0.90;
				lbl.visible = true;
				lbl.cameras = [camHUD];
				lbl.setPosition(Math.max(8.0, Math.min(hudW - 148.0, anchorX - 70.0)), isFlippedHud ? (posY + spr.height + 4.0) : Math.max(8.0, posY - 18.0));
				_onlineRemotePopupOwners.set(lbl, ownerKey);
				FlxTween.tween(lbl, {alpha: 0}, 0.25, {
					startDelay: CneConductor.crochet * 0.0012,
					onComplete: function(_) { _onlineRemotePopupOwners.remove(lbl); lbl.kill(); }
				});
			}
		}
	}

	public function getCharactersCamPos(chars:Array<CneCharacter>, ?pos:FlxPoint):{pos:FlxPoint, amount:Int} {
		if (pos == null) pos = FlxPoint.get(0, 0);
		var amount = 0;
		if (chars != null) {
			for (c in chars) {
				if (c == null) continue;
				c.getCameraPositionInto(_camCharPosScratch);
				pos.x += _camCharPosScratch.x;
				pos.y += _camCharPosScratch.y;
				amount++;
			}
		}
		if (amount > 0) { pos.x /= amount; pos.y /= amount; }
		if (_camPosData == null) _camPosData = {pos: pos, amount: amount};
		else { _camPosData.pos = pos; _camPosData.amount = amount; }
		return _camPosData;
	}

	public function moveCamera(?strumLineIdx:Null<Int>, ?force:Bool = false) {
		if (strumLineIdx != null) curCameraTarget = strumLineIdx;
		if (curCameraTarget < 0 || camFollow == null || strumLines == null || curCameraTarget >= strumLines.members.length) return;
		var sl = strumLines.members[curCameraTarget];
		if (sl == null) return;
		_camPos.set(0, 0);
		var data = getCharactersCamPos(sl.characters, _camPos);
		data.pos.add(cameraFocusOffset.x, cameraFocusOffset.y);
		if (data.amount > 0) {
			if (scripts != null && scripts.hasFunction('onCameraMove')) {
				if (_camMoveEv == null) _camMoveEv = new CneCameraMoveEvent(data.pos, sl, force);
				else { _camMoveEv.cancelled = false; _camMoveEv.position = data.pos; _camMoveEv.strumLine = sl; _camMoveEv.force = force; }
				var ev = scripts.event('onCameraMove', _camMoveEv);
				if (!ev.cancelled) camFollow.setPosition(ev.position.x, ev.position.y);
			} else {
				camFollow.setPosition(data.pos.x, data.pos.y);
			}
		}
	}

	function updateCamera(elapsed:Float) {
		if (generatedMusic) moveCamera();
		if (camFollow != null && camFollowPos != null) {
			camFollowPos.setPosition(camFollow.x, camFollow.y);
		}
		if (camZooming) {
			var lerpRatio:Float = (camZoomLerp > 0) ? CneCoolUtil.getFPSRatio(camZoomLerp) : FlxMath.bound(elapsed * 3.125, 0.0, 1.0);
			if (camGame != null) {
				if (useCamZoomMult) camGame.zoomMultiplier = FlxMath.lerp(camGame.zoomMultiplier, 1.0, lerpRatio);
				camGame.zoom = FlxMath.lerp(camGame.zoom, defaultCamZoom, lerpRatio);
			}
			if (camHUD != null) {
				if (useCamZoomMult) camHUD.zoomMultiplier = FlxMath.lerp(camHUD.zoomMultiplier, 1.0, lerpRatio);
				camHUD.zoom = FlxMath.lerp(camHUD.zoom, defaultHudZoom, lerpRatio);
			}
		}
	}

	function updateHealthBarUI(elapsed:Float) {
		if (healthBar == null) return;
		var pct = healthBar.percent;
		var camDown:Bool = (camHUD != null && Std.isOfType(camHUD, CneHudCamera) && cast(camHUD, CneHudCamera).downscroll);
		var fillX = healthBar.x - healthBar.offset.x + healthBar.width * (1.0 - FlxMath.bound(pct, 0.0, 100.0) / 100.0);
		// anchor to bar top (healthBar.y) when a mod replaces game/healthBar with a tall custom sprite
		// so icons stay centered on the HUD bar row instead of shifting offscreen
		var barCenterY = (healthBar.height <= 32.0 ? healthBar.y + healthBar.height * 0.5 : healthBar.y) + (camDown ? healthBar.offset.y : -healthBar.offset.y);
		if (iconP1 != null) {
			if (iconP1.updateBump != null && Reflect.isFunction(iconP1.updateBump)) {
				try { Reflect.callMethod(null, iconP1.updateBump, []); } catch (_:Dynamic) {}
			} else {
				var mult = FlxMath.lerp(iconP1.defaultScale, iconP1.scale.x, FlxMath.bound(1.0 - elapsed * 9.0, 0.0, 1.0));
				iconP1.scale.set(mult, mult);
			}
			iconP1.updateHitbox();
			iconP1.x = fillX - 26 + iconP1.iconOffsetX;
			iconP1.y = barCenterY - iconP1.height * 0.5 + (camDown ? -iconP1.iconOffsetY : iconP1.iconOffsetY);
			iconP1.updateHealth(pct);
		}
		if (iconP2 != null) {
			if (iconP2.updateBump != null && Reflect.isFunction(iconP2.updateBump)) {
				try { Reflect.callMethod(null, iconP2.updateBump, []); } catch (_:Dynamic) {}
			} else {
				var mult = FlxMath.lerp(iconP2.defaultScale, iconP2.scale.x, FlxMath.bound(1.0 - elapsed * 9.0, 0.0, 1.0));
				iconP2.scale.set(mult, mult);
			}
			iconP2.updateHitbox();
			iconP2.x = fillX - (iconP2.width - 26) + iconP2.iconOffsetX;
			iconP2.y = barCenterY - iconP2.height * 0.5 + (camDown ? -iconP2.iconOffsetY : iconP2.iconOffsetY);
			iconP2.updateHealth(100.0 - pct);
		}
	}

	public function updateRating() {
		if (totalNotesPlayed <= 0) {
			curRating = _defaultNAComboRating;
			return;
		}
		var rating:CneComboRating = null;
		var acc:Float = accuracy;
		if (comboRatings != null && comboRatings.length > 0) {
			for (e in comboRatings) {
				if (e != null && e.percent <= acc && (rating == null || rating.percent < e.percent))
					rating = e;
			}
		}
		curRating = (rating != null) ? rating : _defaultNAComboRating;
	}

	public function updateScoreText() {
		updateRating();
		if (scoreTxt != null) {
			var sTxt = 'Score:' + songScore;
			if (scoreTxt.text != sTxt) scoreTxt.text = sTxt;
		}
		if (missesTxt != null) {
			var mTxt = 'Misses:' + misses;
			if (missesTxt.text != mTxt) missesTxt.text = mTxt;
		}
		if (accuracyTxt != null) {
			var accValStr = (totalNotesPlayed <= 0) ? '-%' : ((Math.round(accuracy * 10000.0) / 100.0) + '%');
			var ratingObj = (curRating != null) ? curRating : _defaultNAComboRating;
			var ratingStr = (ratingObj.rating != null && ratingObj.rating.length > 0) ? ratingObj.rating : '[N/A]';
			var fullText = 'Accuracy:' + accValStr + ' - ' + ratingStr;
			if (accuracyTxt.text != fullText) accuracyTxt.text = fullText;
			var ratingRgb:Int = ratingObj.color & 0xFFFFFF;
			var rStart:Int = fullText.length - ratingStr.length;
			var rEnd:Int = fullText.length;
			if (_accFormat == null) {
				_accFormat = new flixel.text.FlxText.FlxTextFormat(ratingRgb);
				accuracyTxt.addFormat(_accFormat, rStart, rEnd);
			} else {
				@:privateAccess {
					var changed = (_accFormat.format.color != ratingRgb);
					_accFormat.format.color = ratingRgb;
					var found = false;
					for (frmtRange in accuracyTxt._formatRanges) {
						if (frmtRange.format == _accFormat) {
							if (frmtRange.range.start != rStart || frmtRange.range.end != rEnd) changed = true;
							frmtRange.range.start = rStart;
							frmtRange.range.end = rEnd;
							found = true;
							break;
						}
					}
					if (!found) {
						accuracyTxt.addFormat(_accFormat, rStart, rEnd);
						changed = true;
					}
					if (changed) accuracyTxt._regen = true;
				}
			}
		}
	}

	public function draw(superDraw:Void->Void) {
		if (_drawEv == null) _drawEv = new CneScriptEvent();
		_drawEv.cancelled = false;
		_drawEv.__continue = true;
		scripts.event('draw', _drawEv);
		if (!_drawEv.cancelled) superDraw();
		_drawEv.cancelled = false;
		_drawEv.__continue = true;
		scripts.event('postDraw', _drawEv);
	}

	public function onBeforePause():Bool {
		var pauseEv = new CnePauseGameEvent();
		scripts.event('onGamePause', pauseEv);
		if (pauseEv.__continue) CneGlobalScript.event('onGamePause', pauseEv);
		if (pauseEv.cancelled) return false;
		var ev = scripts.event('onPause', new CneScriptEvent());
		if (ev.__continue) CneGlobalScript.event('onPause', ev);
		if (ev.cancelled) return false;
		paused = true;
		restoreGlobalManagers();
		if (inst != null) inst.pause();
		if (vocals != null) vocals.pause();
		for (sl in strumLines.members) if (sl != null && sl.vocals != null) sl.vocals.pause();
		FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if (!tmr.finished) tmr.active = false);
		FlxTween.globalManager.forEach(function(twn:FlxTween) if (!twn.finished) twn.active = false);
		return true;
	}

	public function onResume() {
		paused = false;
		if (inst != null && !startingSong) {
			var rate:Float = getActivePlaybackRate();
			inst.play(false, CneConductor.songPosition - CneOptions.songOffset);
			#if FLX_PITCH inst.pitch = rate; #end
			resyncVocals();
		}
		FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if (!tmr.finished) tmr.active = true);
		FlxTween.globalManager.forEach(function(twn:FlxTween) if (!twn.finished) twn.active = true);
		scripts.call('onResume', []);
	}

	public function resyncVocals() {
		if (inst == null) return;
		var target = inst.time;
		var rate:Float = getActivePlaybackRate();
		#if FLX_PITCH inst.pitch = rate; #end
		if (vocals != null) {
			vocals.pause();
			vocals.time = target;
			vocals.play(false, target);
			#if FLX_PITCH vocals.pitch = rate; #end
		}
		for (sl in strumLines.members) {
			if (sl != null && sl.vocals != null) {
				sl.vocals.pause();
				sl.vocals.time = target;
				sl.vocals.play(false, target);
				#if FLX_PITCH sl.vocals.pitch = rate; #end
			}
		}
		if (host != null) {
			try { @:privateAccess host.syncKeepPitch(); } catch (_:Dynamic) {}
		}
	}

	public function skipTime(targetMs:Float) {
		if (targetMs < 0) targetMs = 0;
		startingSong = false;
		if (countdownTimer != null) { countdownTimer.cancel(); countdownTimer = null; }
		for (tw in eventsTween) if (tw != null) tw.cancel();
		eventsTween.clear();
		cameraFocusOffset.set(0, 0);
		CneConductor.songPosition = targetMs;
		if (inst != null) { inst.pause(); inst.time = targetMs; inst.play(false, targetMs); }
		resyncVocals();
		for (sl in strumLines.members) {
			if (sl == null) continue;
			for (n in sl.notes.members.copy()) {
				if (n != null && n.strumTime < targetMs)
					sl.deleteNote(n);
			}
		}
	}

	public function triggerGameOver() {
		if (practiceMode || isBotplay() || endingSong || (host != null && host.transitioning) || online.OnlineManager.isInMatch()) return;
		var ev = scripts.event('onGameOver', new CneScriptEvent());
		backend.DebugTrace.code('CNE:GO', 'health=' + health + ' min=' + minHealth + ' cancel=' + ev.cancelled + ' paused=' + paused);
		if (ev.cancelled) return;
		paused = true;
		restoreGlobalManagers();
		_lastRawInstTime = -1.0;
		if (inst != null) inst.stop();
		if (vocals != null) vocals.stop();
		for (sl in strumLines.members) if (sl != null && sl.vocals != null) sl.vocals.stop();
		states.PlayState.deathCounter++;
		host.persistentUpdate = false;
		host.persistentDraw = false;
		var goX:Float = (boyfriend != null) ? boyfriend.x : 0.0;
		var goY:Float = (boyfriend != null) ? boyfriend.y : 0.0;
		var goChar = 'bf-dead';
		if (boyfriend != null) {
			if (boyfriend.gameOverCharacter != null && boyfriend.gameOverCharacter.length > 0)
				goChar = boyfriend.gameOverCharacter;
			else if (boyfriend.hasAnim('firstDeath'))
				goChar = boyfriend.curCharacter;
		}
		host.openSubState(new CneGameOverSubState(goX, goY, goChar));
	}

	public function finishSong() {
		if (endingSong) return;
		var preEndGen = CneModState._switchGen;
		var ev = scripts.event('onSongEnd', new CneScriptEvent());
		if (!online.OnlineManager.isInMatch() && (ev.cancelled || CneModState._switchGen != preEndGen)) {
			if (CneModState._switchGen != preEndGen) {
				endingSong = true;
				if (inst != null) inst.stop();
				if (vocals != null) vocals.stop();
				for (sl in strumLines.members) if (sl != null && sl.vocals != null) sl.vocals.stop();
			}
			backend.DebugTrace.code('CNE:SONG_END_CANCEL');
			return;
		}
		endingSong = true;
		if (inst != null) inst.stop();
		if (vocals != null) vocals.stop();
		for (sl in strumLines.members) if (sl != null && sl.vocals != null) sl.vocals.stop();

		var cneRankPopup:online.competitive.CompetitiveClient.PendingRankPopup = null;
		if (online.competitive.CompetitiveReplay.activeRecorder != null && !states.PlayState.chartingMode) {
			try {
				var cWeighted:Float = sicks + goods * 0.67 + bads * 0.34;
				cneRankPopup = online.competitive.CompetitiveReplay.activeRecorder.finalizeAndSubmit(
					songScore, accuracy, sicks, goods, bads, shits, misses, maxCombo, cWeighted,
					online.OnlineManager.isInMatch() ? 1.0 : getActivePlaybackRate(), true, isBotplay()
				);
			} catch (_:Dynamic) {}
			online.competitive.CompetitiveReplay.activeRecorder = null;
		}

		if (online.OnlineManager.isInMatch()) {
			_onlineEndedSent = true;
			_onlineWaitEndElapsed = 0.0;
			_onlineWaitLastSec = -1;
			if (host != null) {
				@:privateAccess host.setOnlineWaitFinished(30);
			}
			online.OnlineManager.sendPlayerEnded(songScore, misses, accuracy * 100.0, sicks, goods, bads, shits, maxCombo, misses == 0 ? 'FC' : 'Clear');
			return;
		}
		if (states.PlayState.isStoryMode && states.PlayState.storyPlaylist != null && states.PlayState.storyPlaylist.length > 1) {
			states.PlayState.campaignScore += songScore;
			states.PlayState.campaignMisses += misses;
			states.PlayState.campaignSicks += sicks;
			states.PlayState.campaignGoods += goods;
			states.PlayState.campaignBads += bads;
			states.PlayState.campaignShits += shits;
			states.PlayState.campaignTotalNotesHit += (sicks + goods + bads + shits);
			if (maxCombo > states.PlayState.campaignMaxCombo) states.PlayState.campaignMaxCombo = maxCombo;
			states.PlayState.storyPlaylist.shift();
			var nextSong = states.PlayState.storyPlaylist[0];
			var chart = CNECompact.loadChartForPlay(CNECompact.activeMod, nextSong, difficulty, variation);
			CNECompact.loadLoadedChart(chart, CNECompact.activeMod, difficulty, variation);
			states.LoadingState.prepareToCodenameSong();
			states.LoadingState.loadAndSwitchState(new states.PlayState(), true);
			return;
		}
		var cSongRaw:String = (SONG != null && SONG.meta != null && SONG.meta.name != null && SONG.meta.name.trim().length > 0)
			? SONG.meta.name : backend.Song.loadedSongName;
		var cSongTitle:String = (SONG != null && SONG.meta != null && SONG.meta.displayName != null && SONG.meta.displayName.trim().length > 0)
			? SONG.meta.displayName : cSongRaw;
		var validCneScore:Bool = !isBotplay() && !practiceMode && !states.PlayState.chartingMode;
		var cHits:Int = sicks + goods + bads + shits;
		var cTotal:Int = cHits + misses;
		var prevBestCne:Int = backend.Highscore.getScore(cSongRaw, states.PlayState.storyDifficulty);
		if (validCneScore && cSongRaw != null && cSongRaw.length > 0) {
			try {
				var cPct:Float = Math.isNaN(accuracy) ? 0.0 : accuracy;
				backend.Highscore.saveScore(cSongRaw, songScore, states.PlayState.storyDifficulty, cPct);
				if (cTotal > 0) {
					var cRank:String = cast substates.ResultsSubState.calculateRank(sicks, goods, bads, shits, misses, cTotal);
					backend.Highscore.saveRank(cSongRaw, cRank, states.PlayState.storyDifficulty);
				}
			} catch (_:Dynamic) {}
		}
		if (states.PlayState.chartingMode && host != null) {
			host.openChartEditor();
			return;
		}
		var cneResChar:Null<String> = (ClientPrefs.data.resultsScreen && host != null)
			? substates.ResultsSubState.resolvePlayableResultChar(
				boyfriend != null ? boyfriend.curCharacter : '',
				boyfriend != null ? boyfriend.icon : null
			)
			: null;
		var exitCne = function():Void {
			states.PlayState.chartingMode = false;
			CNECompact.clearPendingSong();
			if (CNECompact.inModMenuMode && !online.OnlineManager.isInMatch()) {
				MusicBeatState.switchState(CNECompact.createModMenuReturnState());
				return;
			}
			Paths.playMenuMusic();
			if (states.PlayState.isStoryMode)
				MusicBeatState.switchState(new states.StoryMenuState());
			else
				MusicBeatState.switchState(new states.FreeplayState());
		};
		if (cneResChar != null && host != null) {
			var isWeekEnd:Bool = states.PlayState.isStoryMode;
			var cneParams:substates.ResultsSubState.ResultsSubStateParams = {
				storyMode: isWeekEnd,
				title: cSongTitle != null ? cSongTitle : 'SONG',
				difficultyName: (difficulty != null && difficulty.length > 0) ? difficulty : 'normal',
				characterKey: cneResChar,
				score: isWeekEnd ? (states.PlayState.campaignScore + songScore) : songScore,
				isNewHighscore: validCneScore && songScore > prevBestCne && songScore > 0,
				sicks: isWeekEnd ? (states.PlayState.campaignSicks + sicks) : sicks,
				goods: isWeekEnd ? (states.PlayState.campaignGoods + goods) : goods,
				bads: isWeekEnd ? (states.PlayState.campaignBads + bads) : bads,
				shits: isWeekEnd ? (states.PlayState.campaignShits + shits) : shits,
				missed: isWeekEnd ? (states.PlayState.campaignMisses + misses) : misses,
				maxCombo: isWeekEnd ? Std.int(Math.max(states.PlayState.campaignMaxCombo, maxCombo)) : maxCombo,
				totalNotesHit: isWeekEnd ? (states.PlayState.campaignTotalNotesHit + cHits) : cHits,
				totalNotes: isWeekEnd ? (states.PlayState.campaignTotalNotesHit + cHits + states.PlayState.campaignMisses + misses) : cTotal,
				rankPopup: isWeekEnd ? null : cneRankPopup
			};
			host.persistentUpdate = false;
			host.persistentDraw = true;
			host.paused = true;
			host.openSubState(new substates.ResultsSubState(cneParams, exitCne));
			return;
		}
		exitCne();
	}

	public function getStrumLineByRole(role:Int):CneStrumLine {
		for (sl in strumLines.members) if (sl != null && sl.data != null && sl.data.type == role) return sl;
		return strumLines.members.length > 0 ? strumLines.members[0] : null;
	}

	// ---- Read-only shared gameplay getters (keeps CNE scripts/cameras untouched) ----
	public inline function getSharedSongPosition():Float {
		return CneConductor.songPosition;
	}

	public inline function getSharedPlaybackRate():Float {
		return getActivePlaybackRate();
	}

	public inline function isSharedGameplayActive():Bool {
		return !isDestroyed && startedCountdown && !paused && !endingSong;
	}

	function getSharedLocalStrumLines():Array<CneStrumLine> {
		var out:Array<CneStrumLine> = [];
		if (isDestroyed || strumLines == null || strumLines.members == null) return out;
		for (sl in strumLines.members) {
			if (sl == null || sl.cpu) continue;
			out.push(sl);
		}
		return out;
	}

	public function getSharedLocalNoteTimes():Array<Float> {
		var times:Array<Float> = [];
		var locals = getSharedLocalStrumLines();
		for (sl in locals) {
			if (sl.notes == null || sl.notes.members == null) continue;
			for (n in sl.notes.members) {
				if (n != null && !n.isSustainNote && !n.avoid)
					times.push(n.strumTime);
			}
		}
		return times;
	}

	public function getSharedLocalStrumBounds():Null<{minX:Float, maxX:Float, count:Int, downscroll:Bool, middlescroll:Bool}> {
		var locals = getSharedLocalStrumLines();
		var minX = 1e9;
		var maxX = -1e9;
		var cnt = 0;
		for (sl in locals) {
			if (sl.members == null) continue;
			for (s in sl.members) {
				if (s == null) continue;
				if (s.x < minX) minX = s.x;
				if (s.x + s.width > maxX) maxX = s.x + s.width;
				cnt++;
			}
		}
		return {
			minX: minX,
			maxX: maxX,
			count: cnt,
			downscroll: downscroll,
			middlescroll: CneOptions.middleScroll && !online.LocalCoopManager.isActiveInMatch()
		};
	}

	public function add(obj:FlxBasic):FlxBasic {
		if (obj == null || host == null || !Std.isOfType(obj, FlxBasic)) return null;
		return host.add(obj);
	}
	public function insert(pos:Int, obj:FlxBasic):FlxBasic {
		if (obj == null || host == null || !Std.isOfType(obj, FlxBasic)) return null;
		return host.insert(pos, obj);
	}
	public function remove(obj:FlxBasic, ?splice:Bool = false):FlxBasic {
		if (obj == null || host == null || !Std.isOfType(obj, FlxBasic)) return null;
		if ((_onlineLockedBfChar != null && _onlineLockedBfChar.onlineSkinLocked && obj == _onlineLockedBfChar)
			|| (_onlineLockedDadChar != null && _onlineLockedDadChar.onlineSkinLocked && obj == _onlineLockedDadChar))
			return obj;
		return host.remove(obj, splice);
	}
	public function addBehindDad(obj:FlxBasic):FlxBasic {
		if (obj == null || host == null) return null;
		var pos = (dad != null) ? host.members.indexOf(dad) : -1;
		return (pos >= 0) ? host.insert(pos, obj) : host.add(obj);
	}
	public function addBehindBF(obj:FlxBasic):FlxBasic {
		if (obj == null || host == null) return null;
		var pos = (boyfriend != null) ? host.members.indexOf(boyfriend) : -1;
		return (pos >= 0) ? host.insert(pos, obj) : host.add(obj);
	}
	public function addBehindGF(obj:FlxBasic):FlxBasic {
		if (obj == null || host == null) return null;
		var pos = (gf != null) ? host.members.indexOf(gf) : -1;
		return (pos >= 0) ? host.insert(pos, obj) : host.add(obj);
	}
	public function triggerEvent(name:String, ?params:Array<Dynamic>) {
		executeEvent({name: name, time: CneConductor.songPosition, params: params != null ? params : []});
	}
	public function pauseGame() {
		if (host != null && !paused && canPause) host.openPauseMenu();
	}
	public function addScript(path:String):CneHScript {
		var p = CnePaths.script(path);
		if (!CneAssets.exists(p)) return null;
		var s = new CneHScript(p);
		s.setParent(this);
		if (scripts != null) s.setPublicMap(scripts.publicVariables);
		s.load();
		if (scripts != null) scripts.add(s);
		return s;
	}

	public function destroy(superDestroy:Void->Void) {
		if (isDestroyed) return;
		isDestroyed = true;
		FlxG.signals.preUpdate.remove(onPreUpdateRateScale);
		FlxG.signals.preStateSwitch.remove(restoreGlobalManagers);
		restoreGlobalManagers();
		if (_savedWorldBounds != null) {
			if (FlxG.worldBounds != null)
				FlxG.worldBounds.set(_savedWorldBounds.x, _savedWorldBounds.y, _savedWorldBounds.width, _savedWorldBounds.height);
			_savedWorldBounds = FlxDestroyUtil.put(_savedWorldBounds);
		}
		CneScriptTimer.stopAll();
		CneInterp.clearAnimSignals();
		if (countdownTimer != null) { countdownTimer.cancel(); countdownTimer = null; }
		for (tw in eventsTween) if (tw != null) tw.cancel();
		eventsTween.clear();
		FlxTween.globalManager.clear();
		FlxTimer.globalManager.clear();
		CneInterp._cbErrLogged.resize(0);
		#if mobile
		destroyAutoSpaceButton();
		#end
		cameraFocusOffset = FlxDestroyUtil.put(cameraFocusOffset);
		_camPos = FlxDestroyUtil.put(_camPos);
		_camCharPosScratch = FlxDestroyUtil.put(_camCharPosScratch);
		_camPosData = null;
		_camMoveEv = null;
		_drawEv = null;
		_onlineCanonicalStrums.clear();
		_onlineLockStarts.clear();
		if (_onlineExtraCharCache != null) {
			for (pid => cMap in _onlineExtraCharCache) {
				var activeC = _onlineExtraChars.get(pid);
				for (ch in cMap) {
					if (ch != null && ch != activeC && (host == null || host.members == null || host.members.indexOf(ch) < 0)) {
						try { ch.destroy(); } catch (_:Dynamic) {}
					}
				}
				cMap.clear();
			}
			_onlineExtraCharCache.clear();
		}
		_onlineExtraMeta.clear();
		_onlineExtraMetaCount = 0;
		_onlinePlayerChars.clear();
		_onlineExtraChars.clear();
		_onlineRemoteCombos.clear();
		_onlineRemotePopupOwners.clear();
		_onlineRemoteComboGroup = null;
		_onlineRemoteNameGroup = null;
		_onlineFairPlayToastBg = null;
		_onlineFairPlayToastOrb = null;
		_onlineFairPlayToastTxt = null;
		_onlineFairPlayToastSubTxt = null;
		scripts.call('destroy', []);
		destroyOrphanedScriptCaches();
		scripts.destroy();
		CneGlobalScript.destroy();
		CneWindowUtils.resetTitle();
		CneDiscordUtil.reset();
		CneConductor.clearSignals();
		FlxG.animationTimeScale = 1.0;
		FlxG.timeScale = 1.0;
		if (inst != null) {
			try { inst.stop(); } catch (_:Dynamic) {}
			try { if (FlxG.sound != null && FlxG.sound.list != null) FlxG.sound.list.remove(inst, true); } catch (_:Dynamic) {}
			try { inst.destroy(); } catch (_:Dynamic) {}
			inst = null;
		}
		if (vocals != null) {
			try { vocals.stop(); } catch (_:Dynamic) {}
			try { if (FlxG.sound != null && FlxG.sound.list != null) FlxG.sound.list.remove(vocals, true); } catch (_:Dynamic) {}
			try { vocals.destroy(); } catch (_:Dynamic) {}
			vocals = null;
		}
		if (_missSnd != null) {
			try { _missSnd.stop(); } catch (_:Dynamic) {}
			try { if (FlxG.sound != null && FlxG.sound.list != null) FlxG.sound.list.remove(_missSnd, true); } catch (_:Dynamic) {}
			try { _missSnd.destroy(); } catch (_:Dynamic) {}
			_missSnd = null;
		}
		if (strumLines != null && strumLines.members != null) {
			for (sl in strumLines.members) {
				if (sl != null && sl.vocals != null) {
					try { sl.vocals.stop(); } catch (_:Dynamic) {}
					try { if (FlxG.sound != null && FlxG.sound.list != null) FlxG.sound.list.remove(sl.vocals, true); } catch (_:Dynamic) {}
					try { sl.vocals.destroy(); } catch (_:Dynamic) {}
					sl.vocals = null;
				}
			}
		}
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (c in FlxG.cameras.list) {
				if (c == null) continue;
				c.filters = null;
				backend.PsychCamera.disposeCameraFilterFBOs(c);
				c.angle = 0;
			}
		}
		CneInterp.gameProxy.filters = [];
		if (host != null) {
			@:privateAccess {
				if (host.onlineChat != null && online.OnlineInGameChat.activeInstance == host.onlineChat)
					online.OnlineInGameChat.activeInstance = null;
				if (host.onlineEmoteWheel != null && online.OnlineEmoteWheel.activeInstance == host.onlineEmoteWheel)
					online.OnlineEmoteWheel.activeInstance = null;
				if (host.soloEmoteBtn != null && online.OnlineEmoteWheel.activeSoloBtn == host.soloEmoteBtn)
					online.OnlineEmoteWheel.activeSoloBtn = null;
			}
		}
		_hiddenSwappedChars = [];
		_onlineLockedBfChar = null;
		_onlineLockedDadChar = null;
		_onlineLockedBfStrumLine = null;
		_onlineLockedDadStrumLine = null;
		_onlinePrimaryOppLine = null;
		_onlinePrimaryPlrLine = null;
		_midScrollPlayerShiftX.clear();
		if (strumLines != null) { try { strumLines.clear(); } catch (_:Dynamic) {} }
		stage = null;
		boyfriend = null;
		dad = null;
		gf = null;
		instance = null;
		superDestroy();
		// Must run AFTER superDestroy() so Flixel has released sprite/character graphic useCounts!
		CneAssets.clearCaches(true, true);
	}

	function destroyOrphanedScriptCaches() {
		if (scripts == null || scripts.scripts == null) return;
		var seen:Array<Dynamic> = [];
		inline function disposeVal(v:Dynamic) {
			if (v == null || seen.contains(v)) return;
			if (Std.isOfType(v, CneStage)) {
				seen.push(v);
				var st:CneStage = cast v;
				if (st != stage) {
					try {
						if (st.stageSprites != null) {
							for (spr in st.stageSprites) if (spr != null && spr.exists && (host == null || host.members.indexOf(spr) < 0)) spr.destroy();
						}
						if (st.characterPoses != null) {
							for (cp in st.characterPoses) if (cp != null && cp.exists && (host == null || host.members.indexOf(cp) < 0)) cp.destroy();
						}
						st.destroy();
					} catch (_:Dynamic) {}
				}
			} else if (Std.isOfType(v, CneCharacter)) {
				seen.push(v);
				var ch:CneCharacter = cast v;
				if (ch.exists && (host == null || host.members.indexOf(ch) < 0)) {
					try { ch.destroy(); } catch (_:Dynamic) {}
				}
			}
		}
		inline function scanVal(v:Dynamic, depth:Int) {
			if (v == null || depth > 2) return;
			if (Std.isOfType(v, CneStage) || Std.isOfType(v, CneCharacter)) {
				disposeVal(v);
			} else if (Std.isOfType(v, Array)) {
				var arr:Array<Dynamic> = cast v;
				for (it in arr) {
					if (Std.isOfType(it, CneStage) || Std.isOfType(it, CneCharacter)) disposeVal(it);
					else if (depth < 2 && Std.isOfType(it, haxe.ds.StringMap)) {
						var m:haxe.ds.StringMap<Dynamic> = cast it;
						for (mv in m) {
							if (Std.isOfType(mv, Array)) {
								for (sub in (cast mv : Array<Dynamic>)) disposeVal(sub);
							} else {
								disposeVal(mv);
							}
						}
					}
				}
			} else if (Std.isOfType(v, haxe.ds.StringMap)) {
				var m:haxe.ds.StringMap<Dynamic> = cast v;
				for (mv in m) {
					if (Std.isOfType(mv, Array)) {
						for (sub in (cast mv : Array<Dynamic>)) disposeVal(sub);
					} else {
						disposeVal(mv);
					}
				}
			}
		}
		try {
			if (scripts.publicVariables != null) {
				for (val in scripts.publicVariables) scanVal(val, 0);
			}
			for (sc in scripts.scripts) {
				if (sc == null || sc.variables == null) continue;
				for (val in sc.variables) scanVal(val, 0);
			}
		} catch (_:Dynamic) {}
	}
}

// PUBLIC CNECompact FACADE (External engine entry points)

class CNECompact {
	public static var onlineForceActive:Bool = false;
	public static var activeMod:String = '';
	public static var pendingChart:CneChartData = null;
	public static var difficulty:String = 'normal';
	public static var variation:String = null;
	public static var opponentMode:Bool = false;
	public static var coopMode:Bool = false;

	public static var inModMenuMode:Bool = false;
	public static var modMenuFolder:String = '';
	public static var modMenuEntryState:String = '';
	public static var modMenuMainState:String = '';
	public static var modMenuLastState:String = '';
	public static var modMenuRedirects:Map<String, String> = new Map();
	public static var _modMenuMainFailed:Bool = false;

	static var songRegistry:Map<String, CneSongEntry> = new Map();
	static var packCache:Map<String, CnePackInfo> = new Map();
	static var folderCneCache:Map<String, Bool> = new Map();
	static var customMenuInfoCache:Map<String, {hasMenu:Bool, entryState:String, mainMenuState:String, redirects:Map<String, String>}> = new Map();

	public static function clearCustomMenuCache() {
		customMenuInfoCache.clear();
	}

	public static function isTransientModState(name:String):Bool {
		if (name == null) return true;
		var l = name.trim().toLowerCase();
		return l.contains('warning') || l.contains('cutscene') || l.contains('startcredits')
			|| l.contains('after') || l.contains('loading') || l.contains('haveyouplayed')
			|| l.contains('versionhandler') || l.contains('premainmenu');
	}

	static function resolveStateScriptName(modDir:String, rawName:String):String {
		#if sys
		if (modDir == null || rawName == null) return null;
		var clean = rawName.trim().replace('\\', '/');
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (clean.toLowerCase().startsWith('data/states/')) clean = clean.substr('data/states/'.length);
		if (clean.toLowerCase().endsWith('.hx')) clean = clean.substr(0, clean.length - 3);
		if (clean.length == 0) return null;
		var statesRoot = modDir + '/data/states';
		if (!FileSystem.exists(statesRoot) || !FileSystem.isDirectory(statesRoot)) return null;
		if (FileSystem.exists(statesRoot + '/' + clean + '.hx')) return clean;
		// case-insensitive lookup up to 2 levels
		var wantLow = (clean + '.hx').toLowerCase();
		try {
			for (e in FileSystem.readDirectory(statesRoot)) {
				var p = statesRoot + '/' + e;
				if (!FileSystem.isDirectory(p)) {
					if (e.toLowerCase() == wantLow) return e.substr(0, e.length - 3);
				} else {
					for (sub in FileSystem.readDirectory(p)) {
						var rel = e + '/' + sub;
						if (!FileSystem.isDirectory(p + '/' + sub) && rel.toLowerCase() == wantLow)
							return rel.substr(0, rel.length - 3);
					}
				}
			}
		} catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function resolveCustomMenuInfo(modFolder:String):{hasMenu:Bool, entryState:String, mainMenuState:String, redirects:Map<String, String>} {
		var empty = {hasMenu: false, entryState: '', mainMenuState: '', redirects: new Map<String, String>()};
		#if sys
		if (modFolder == null || modFolder.trim().length == 0) return empty;
		var key = modFolder.trim().toLowerCase();
		if (customMenuInfoCache.exists(key)) return customMenuInfoCache.get(key);

		var modDir = Paths.mods(modFolder);
		if (modDir == null || !isCodenameDiskDir(modDir)) {
			customMenuInfoCache.set(key, empty);
			return empty;
		}
		var statesRoot = modDir + '/data/states';
		if (!FileSystem.exists(statesRoot) || !FileSystem.isDirectory(statesRoot)) {
			customMenuInfoCache.set(key, empty);
			return empty;
		}

		var redirects:Map<String, String> = new Map();
		var globalPath = modDir + '/data/global.hx';
		if (FileSystem.exists(globalPath) && !FileSystem.isDirectory(globalPath)) {
			try {
				var src = File.getContent(globalPath);
				// 1) Flags.MOD_REDIRECT_STATES.set('TitleState', 'starry/TitleState')
				var r1 = ~/MOD_REDIRECT_STATES\s*\.\s*set\s*\(\s*["']([A-Za-z0-9_]+)["']\s*,\s*["']([^"']+)["']\s*\)/g;
				var pos = 0;
				while (r1.matchSub(src, pos)) {
					var k = r1.matched(1);
					var v = resolveStateScriptName(modDir, r1.matched(2));
					if (v != null && !redirects.exists(k)) redirects.set(k, v);
					var mp = r1.matchedPos();
					pos = mp.pos + mp.len;
				}
				// 2) redirectStates map: MainMenuState => "gorefield/MainMenuScreen"
				var r2 = ~/(TitleState|MainMenuState|FreeplayState|StoryMenuState|CreditsMain|OptionsMenu)\s*=>\s*["']([^"']+)["']/g;
				pos = 0;
				while (r2.matchSub(src, pos)) {
					var k = r2.matched(1);
					var v = resolveStateScriptName(modDir, r2.matched(2));
					if (v != null && !redirects.exists(k)) redirects.set(k, v);
					var mp = r2.matchedPos();
					pos = mp.pos + mp.len;
				}
				// 3) preStateSwitch: is MainMenuState ... new ModState("BHTitleState")
				var r3 = ~/is\s+(TitleState|MainMenuState|FreeplayState|StoryMenuState)[^{;]*\{?[\s\r\n]*[^;]*new\s+ModState\s*\(\s*["']([^"']+)["']/g;
				pos = 0;
				while (r3.matchSub(src, pos)) {
					var k = r3.matched(1);
					var v = resolveStateScriptName(modDir, r3.matched(2));
					if (v != null && !redirects.exists(k)) redirects.set(k, v);
					var mp = r3.matchedPos();
					pos = mp.pos + mp.len;
				}
				// 4) startModState / postGameStart ModState fallback for TitleState (e.g. BHWarningState)
				if (!redirects.exists('TitleState')) {
					var r4 = ~/function\s+startModState\s*\([\s\S]{0,450}?new\s+ModState\s*\(\s*["']([^"']+)["']/;
					if (r4.match(src)) {
						var v = resolveStateScriptName(modDir, r4.matched(1));
						if (v != null) redirects.set('TitleState', v);
					}
				}
			} catch (_:Dynamic) {}
		}

		var mainMenu:String = redirects.exists('MainMenuState') ? redirects.get('MainMenuState') : '';
		var titleMenu:String = redirects.exists('TitleState') ? redirects.get('TitleState') : '';
		var freeplayMenu:String = redirects.exists('FreeplayState') ? redirects.get('FreeplayState') : '';

		// 5) Fallback: standalone custom menu files in data/states/ (never stock CNE patch hooks like MainMenuState.hx)
		if (mainMenu.length == 0 && titleMenu.length == 0 && freeplayMenu.length == 0) {
			var stockHooks:Array<String> = [
				'mainmenustate', 'titlestate', 'freeplaystate', 'storymenustate',
				'optionsmenu', 'pausesubstate', 'gameoversubstate', 'playstate',
				'creditsmain', 'betawarningstate', 'charter', 'editorpicker',
				'musicbeattransition', 'warningstate'
			];
			var foundMain:String = '';
			var foundTitle:String = '';
			var foundFreeplay:String = '';
			try {
				for (e in FileSystem.readDirectory(statesRoot)) {
					var p = statesRoot + '/' + e;
					if (FileSystem.isDirectory(p) || !e.toLowerCase().endsWith('.hx')) continue;
					var base = e.substr(0, e.length - 3);
					var bl = base.toLowerCase();
					if (stockHooks.contains(bl) || bl.contains('substate') || bl.contains('editor') || bl.contains('pause')) continue;
					var content = try File.getContent(p) catch (_:Dynamic) '';
					if (content.indexOf('add(') < 0 || (content.indexOf('FlxSprite') < 0 && content.indexOf('FunkinSprite') < 0 && content.indexOf('FlxText') < 0))
						continue;
					if (foundMain.length == 0 && (bl.contains('mainmenu') || bl.contains('menuscreen'))) foundMain = base;
					else if (foundTitle.length == 0 && (bl.contains('title'))) foundTitle = base;
					else if (foundFreeplay.length == 0 && bl.contains('freeplay')) foundFreeplay = base;
				}
			} catch (_:Dynamic) {}
			if (foundMain.length > 0) { mainMenu = foundMain; redirects.set('MainMenuState', foundMain); }
			if (foundTitle.length > 0) { titleMenu = foundTitle; redirects.set('TitleState', foundTitle); }
			if (foundFreeplay.length > 0) { freeplayMenu = foundFreeplay; redirects.set('FreeplayState', foundFreeplay); }
		}

		var entry:String = (titleMenu.length > 0) ? titleMenu : ((mainMenu.length > 0) ? mainMenu : freeplayMenu);
		var mainFallback:String = (mainMenu.length > 0) ? mainMenu : ((entry.length > 0) ? entry : freeplayMenu);
		var info = {
			hasMenu: (entry.length > 0),
			entryState: entry,
			mainMenuState: mainFallback,
			redirects: redirects
		};
		customMenuInfoCache.set(key, info);
		return info;
		#else
		return empty;
		#end
	}

	public static function hasCustomMenu(modFolder:String):Bool {
		if (!isActive() || modFolder == null || modFolder.trim().length == 0) return false;
		return resolveCustomMenuInfo(modFolder).hasMenu;
	}

	public static function resolveModMenuRedirect(stateClassName:String):String {
		if (!inModMenuMode || stateClassName == null) return null;
		if (CneFlags.MOD_REDIRECT_STATES != null && CneFlags.MOD_REDIRECT_STATES.exists(stateClassName)) {
			var live = CneFlags.MOD_REDIRECT_STATES.get(stateClassName);
			if (live != null && live.trim().length > 0) return live.trim();
		}
		if (modMenuRedirects != null && modMenuRedirects.exists(stateClassName)) {
			var st = modMenuRedirects.get(stateClassName);
			if (st != null && st.trim().length > 0) return st.trim();
		}
		return null;
	}

	public static function redirectStateInModMenu(target:flixel.FlxState):flixel.FlxState {
		if (!inModMenuMode || target == null) return null;
		var clsName:String = null;
		if (Std.isOfType(target, states.TitleState)) clsName = 'TitleState';
		else if (Std.isOfType(target, states.MainMenuState)) clsName = 'MainMenuState';
		else if (Std.isOfType(target, states.FreeplayState)) clsName = 'FreeplayState';
		else if (Std.isOfType(target, states.StoryMenuState)) clsName = 'StoryMenuState';
		if (clsName == null) return null;
		var red = resolveModMenuRedirect(clsName);
		if (red == null || red.length == 0) {
			if (modMenuMainState != null && modMenuMainState.length > 0) red = modMenuMainState;
			else if (modMenuEntryState != null && modMenuEntryState.length > 0) red = modMenuEntryState;
		}
		if (red != null && red.length > 0) return new CneModState(red);
		return null;
	}

	public static function createModMenuReturnState():flixel.FlxState {
		if (!inModMenuMode || modMenuFolder.length == 0) return new states.FreeplayState();
		Mods.currentModDirectory = modMenuFolder;
		ensureModMounted(modMenuFolder);
		var target:String = '';
		if (modMenuLastState != null && modMenuLastState.length > 0 && !isTransientModState(modMenuLastState))
			target = modMenuLastState;
		else if (states.PlayState.isStoryMode && resolveModMenuRedirect('StoryMenuState') != null)
			target = resolveModMenuRedirect('StoryMenuState');
		else if (!states.PlayState.isStoryMode && resolveModMenuRedirect('FreeplayState') != null)
			target = resolveModMenuRedirect('FreeplayState');
		else if (modMenuMainState != null && modMenuMainState.length > 0)
			target = modMenuMainState;
		else
			target = modMenuEntryState;
		if (target == null || target.length == 0) return new states.ModsMenuState(modMenuFolder);
		return new CneModState(target);
	}

	public static function launchModMenu(modFolder:String):Bool {
		if (online.OnlineManager.isInMatch() || !isActive()) return false;
		var info = resolveCustomMenuInfo(modFolder);
		if (!info.hasMenu) return false;

		clearPendingSong();
		states.PlayState.chartingMode = false;
		states.PlayState.isStoryMode = false;
		Mods.currentModDirectory = modFolder;
		ensureModMounted(modFolder);
		CneAssets.clearCaches(true, true);

		inModMenuMode = true;
		modMenuFolder = modFolder;
		modMenuEntryState = info.entryState;
		modMenuMainState = info.mainMenuState;
		modMenuLastState = info.mainMenuState;
		modMenuRedirects = new Map();
		for (k => v in info.redirects) modMenuRedirects.set(k, v);
		_modMenuMainFailed = false;

		CneFlags.MOD_REDIRECT_STATES.clear();
		CneGlobalScript.init();
		// Harvest any runtime Flags.MOD_REDIRECT_STATES registered in global.hx new()
		if (CneFlags.MOD_REDIRECT_STATES != null) {
			for (k => v in CneFlags.MOD_REDIRECT_STATES) {
				if (v != null && v.trim().length > 0) modMenuRedirects.set(k, v.trim());
			}
		}
		if (modMenuRedirects.exists('MainMenuState') && modMenuRedirects.get('MainMenuState').length > 0)
			modMenuMainState = modMenuRedirects.get('MainMenuState');
		if (modMenuRedirects.exists('TitleState') && modMenuRedirects.get('TitleState').length > 0)
			modMenuEntryState = modMenuRedirects.get('TitleState');

		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		MusicBeatState.switchState(new CneModState(modMenuEntryState));
		return true;
	}

	public static function exitModMenuToModsState() {
		var returnFolder:String = modMenuFolder;
		inModMenuMode = false;
		modMenuFolder = '';
		modMenuEntryState = '';
		modMenuMainState = '';
		modMenuLastState = '';
		modMenuRedirects.clear();
		CneFlags.MOD_REDIRECT_STATES.clear();
		_modMenuMainFailed = false;

		states.PlayState.chartingMode = false;
		clearPendingSong();
		FlxTimer.globalManager.clear();
		FlxTween.globalManager.clear();
		CneGlobalScript.destroy();
		CneAssets.clearCaches(true, true);
		try { if (FlxG.game != null) FlxG.game.setFilters([]); } catch (_:Dynamic) {}
		if (FlxG.cameras != null && FlxG.cameras.list != null) {
			for (c in FlxG.cameras.list) {
				if (c == null) continue;
				c.filters = null;
				backend.PsychCamera.disposeCameraFilterFBOs(c);
			}
		}
		try {
			if (lime.app.Application.current != null && lime.app.Application.current.window != null)
				lime.app.Application.current.window.title = 'Uli Engine';
		} catch (_:Dynamic) {}
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		Mods.loadTopMod();
		Paths.playMenuMusic();
		MusicBeatState.switchState(new states.ModsMenuState(returnFolder.length > 0 ? returnFolder : null));
	}

	// global toggle to enable/disable Codename engine mods
	public static var TEMP_DISABLE_CNE_MODS:Bool = false;

	public static inline function isActive():Bool {
		if (TEMP_DISABLE_CNE_MODS) return false;
		return onlineForceActive || (ClientPrefs.data != null && ClientPrefs.data.codenameModsCompatible != false);
	}

	public static inline function hasPendingSong():Bool {
		return pendingChart != null;
	}

	public static function clearPendingSong() {
		pendingChart = null;
		difficulty = 'normal';
		variation = null;
		opponentMode = false;
		coopMode = false;
	}

	public static function createGameCamera():CneCamera return new CneCamera();
	public static function createHudCamera(x:Int = 0, y:Int = 0, w:Int = 0, h:Int = 0):CneHudCamera {
		return new CneHudCamera(x, y, w > 0 ? w : FlxG.width, h > 0 ? h : FlxG.height);
	}

	public static function attachToPlayState(host:states.PlayState):CneSession {
		var sess = new CneSession(host);
		sess.init();
		return sess;
	}

	public static function toBitmapFilter(shader:Dynamic):BitmapFilter {
		if (shader == null) return null;
		if (Std.isOfType(shader, BitmapFilter)) return cast shader;
		if (Std.isOfType(shader, openfl.display.Shader)) return new ShaderFilter(cast shader);
		return null;
	}

	public static function addCameraFilter(cam:FlxCamera, shader:Dynamic) {
		var f = toBitmapFilter(shader);
		if (cam == null || f == null) return;
		var next = (cam.filters != null) ? cam.filters.copy() : [];
		if (!next.contains(f)) next.push(f);
		cam.filters = next;
	}

	public static function removeCameraFilter(cam:FlxCamera, shader:Dynamic) {
		if (cam == null || cam.filters == null) return;
		cam.filters = cam.filters.filter(f -> f != shader && (!Std.isOfType(f, ShaderFilter) || cast(f, ShaderFilter).shader != shader));
	}

	public static function ensureModMounted(modDir:String) {
		if (modDir != null && modDir.length > 0) activeMod = modDir;
		else if (Mods.currentModDirectory != null) activeMod = Mods.currentModDirectory;
	}

	static function hasPlayableSongsDir(baseDir:String):Bool {
		#if sys
		if (baseDir == null || !FileSystem.exists(baseDir + '/songs') || !FileSystem.isDirectory(baseDir + '/songs'))
			return false;
		try {
			for (s in FileSystem.readDirectory(baseDir + '/songs')) {
				var sp = baseDir + '/songs/' + s;
				if (FileSystem.isDirectory(sp) && (FileSystem.exists(sp + '/charts') || FileSystem.exists(sp + '/meta.json')))
					return true;
			}
		} catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function isCodenameDiskDir(dir:String):Bool {
		#if sys
		if (dir == null || dir.length == 0 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir))
			return false;
		for (marker in [
			'/data/config/modpack.ini',
			'/meta.json',
			'/data/weeks',
			'/data/week data',
			'/data/freeplaySonglist.txt',
			'/data/freeplaySongs.json',
			'/data/global.hx'
		]) {
			if (FileSystem.exists(dir + marker)) return true;
		}
		if (hasPlayableSongsDir(dir)) return true;
		if (FileSystem.exists(dir + '/content') && FileSystem.isDirectory(dir + '/content')) {
			try {
				for (pack in FileSystem.readDirectory(dir + '/content')) {
					var sub = dir + '/content/' + pack;
					if (!FileSystem.isDirectory(sub)) continue;
					if (hasPlayableSongsDir(sub)
						|| FileSystem.exists(sub + '/data/weeks')
						|| FileSystem.exists(sub + '/data/week data')
						|| FileSystem.exists(sub + '/data/freeplaySongs.json')
						|| FileSystem.exists(sub + '/data/freeplaySonglist.txt'))
						return true;
				}
			} catch (_:Dynamic) {}
		}
		#end
		return false;
	}

	public static function isCodenameModFolder(modFolder:String):Bool {
		if (modFolder == null || modFolder.length == 0) return false;
		var hasDynCache:Bool = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0);
		if (!hasDynCache && folderCneCache.exists(modFolder)) return folderCneCache.get(modFolder);
		var res = false;
		for (r in CneAssets.resolveModRoots(modFolder)) {
			if (isCodenameDiskDir(r)) { res = true; break; }
		}
		if (!hasDynCache) folderCneCache.set(modFolder, res);
		return res;
	}

	public static function isCodenameOnlyMod(modFolder:String):Bool {
		if (!isCodenameModFolder(modFolder)) return false;
		#if sys
		for (r in CneAssets.resolveModRoots(modFolder)) {
			if (r != null && FileSystem.exists(r + '/pack.json')) return false;
		}
		#end
		return true;
	}

	public static function parseIniString(raw:String):Map<String, Map<String, String>> {
		var sections:Map<String, Map<String, String>> = new Map();
		var curSec = '';
		sections.set(curSec, new Map());
		if (raw == null) return sections;
		for (line in raw.replace('\r\n', '\n').split('\n')) {
			var t = line.trim();
			if (t.length == 0 || t.startsWith(';') || t.startsWith('#')) continue;
			if (t.startsWith('[') && t.endsWith(']')) {
				curSec = t.substring(1, t.length - 1).trim();
				if (!sections.exists(curSec)) sections.set(curSec, new Map());
				continue;
			}
			var eq = t.indexOf('=');
			if (eq > 0) {
				var k = t.substr(0, eq).trim();
				var v = t.substr(eq + 1).trim();
				if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'")))
					v = v.substring(1, v.length - 1);
				sections.get(curSec).set(k, v);
			}
		}
		return sections;
	}

	public static function parsePackColorRGB(val:String):Array<Int> {
		if (val == null || val.trim().length == 0) return [146, 113, 253];
		var c = parseColorDynamic(val, 0xFF9271FD);
		return [(c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF];
	}

	public static function parseColorDynamic(v:Dynamic, def:Int = 0xFFFFFFFF):Int {
		if (v == null) return def;
		if (Std.isOfType(v, Int)) return cast v;
		var s = Std.string(v).trim();
		if (s.length == 0) return def;
		var parsed = FlxColor.fromString(s);
		if (parsed != null) return parsed;
		var iv = Std.parseInt(s);
		return iv != null ? iv : def;
	}

	public static function getCodenamePack(modFolder:String):CnePackInfo {
		if (modFolder == null || modFolder.length == 0) return null;
		if (packCache.exists(modFolder)) return packCache.get(modFolder);
		if (!isCodenameModFolder(modFolder)) return null;
		var info:CnePackInfo = {
			modFolder: modFolder,
			name: modFolder,
			description: '',
			version: '1.0.0',
			color: [146, 113, 253],
			colorInt: 0xFF9271FD,
			hasColor: false,
			apiVersion: 1,
			runsGlobally: false,
			restart: false
		};
		#if sys
		for (r in CneAssets.resolveModRoots(modFolder)) {
			if (r != null && FileSystem.exists(r + '/data/config/modpack.ini')) {
				var secs = parseIniString(File.getContent(r + '/data/config/modpack.ini'));
				var com = secs.get('Common');
				if (com == null) com = secs.get('');
				if (com != null) {
					if (com.exists('NAME')) info.name = com.get('NAME');
					if (com.exists('DESCRIPTION')) info.description = com.get('DESCRIPTION');
					if (com.exists('VERSION')) info.version = com.get('VERSION');
					if (com.exists('COLOR')) {
						info.colorInt = parseColorDynamic(com.get('COLOR'), 0xFF9271FD);
						info.color = [(info.colorInt >> 16) & 0xFF, (info.colorInt >> 8) & 0xFF, info.colorInt & 0xFF];
						info.hasColor = true;
					}
					if (com.exists('RUNS_GLOBALLY')) info.runsGlobally = (com.get('RUNS_GLOBALLY').toLowerCase() == 'true');
				}
				break;
			}
		}
		#end
		packCache.set(modFolder, info);
		return info;
	}

	public static function getCodenameModIconPath(folder:String):String {
		#if sys
		for (r in CneAssets.resolveModRoots(folder)) {
			if (r == null) continue;
			for (cand in ['pack.png', 'icon.png', 'data/config/icon.png', 'images/icon.png']) {
				var p = r + '/' + cand;
				if (FileSystem.exists(p) && !FileSystem.isDirectory(p)) return p;
			}
		}
		#end
		return null;
	}

	public static function resolveIconDiskPath(modFolder:String, iconChar:String):String {
		if (iconChar == null || iconChar.trim().length == 0) return null;
		ensureModMounted(modFolder);
		for (cand in [
			'images/icons/' + iconChar + '.png',
			'images/icons/icon-' + iconChar + '.png',
			'images/icons/' + iconChar + '/icon.png',
			'images/icons/' + iconChar + '/data.png',
			'images/icons/icon-' + iconChar + '/icon.png'
		]) {
			if (CneAssets.exists(cand)) return CneAssets.getPath(cand);
		}
		return null;
	}

	public static function resolveCodenameIconGraphic(cneKey:String):FlxGraphic {
		return CnePaths.getGraphic(cneKey, true);
	}

	public static function bakeCodenameIconGraphic(foundDiskPath:String, srcGraphic:FlxGraphic):FlxGraphic {
		// return valid cached graphic directly (Sparrow/Packer icon slicing supported by CneHealthIcon)
		if (Paths.isGraphicValid(srcGraphic)) return srcGraphic;
		if (foundDiskPath != null) return CnePaths.getGraphic(foundDiskPath, true);
		return null;
	}

	public static function resolveInstDiskPath(modFolder:String, songName:String, ?diff:String):String {
		ensureModMounted(modFolder);
		var entry = getSongEntry(modFolder, songName);
		var rawName = (entry != null) ? entry.rawSongDir : songName;
		var p = CnePaths.inst(rawName, diff);
		if (CneAssets.exists(p)) return CneAssets.getPath(p);
		var fallback = CnePaths.inst(songName, diff);
		return CneAssets.exists(fallback) ? CneAssets.getPath(fallback) : null;
	}

	public static function resolveVoicesDiskPath(modFolder:String, songName:String, ?diff:String, ?suffix:String):String {
		ensureModMounted(modFolder);
		var entry = getSongEntry(modFolder, songName);
		var rawName = (entry != null) ? entry.rawSongDir : songName;
		var p = CnePaths.voices(rawName, diff, suffix);
		if (CneAssets.exists(p)) return CneAssets.getPath(p);
		var fallback = CnePaths.voices(songName, diff, suffix);
		return CneAssets.exists(fallback) ? CneAssets.getPath(fallback) : null;
	}

	static inline function regKey(modFolder:String, songName:String):String {
		var scope = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
			? ('__cache__' + Mods.onlineModCacheRoot + '::' + (Mods.onlineStrictCacheOnly ? 1 : 0) + '::')
			: '';
		return scope + (modFolder != null ? modFolder.toLowerCase() : '') + '::' + (songName != null ? songName.toLowerCase().trim() : '');
	}

	public static function registerSongEntry(e:CneSongEntry) {
		if (e == null) return;
		songRegistry.set(regKey(e.modFolder, e.songName), e);
		songRegistry.set(regKey(e.modFolder, e.displayName), e);
		songRegistry.set(regKey(e.modFolder, Paths.formatToSongPath(e.songName)), e);
	}

	public static function getRegisteredSongEntryFast(modFolder:String, songName:String):CneSongEntry {
		return songRegistry.get(regKey(modFolder, songName));
	}

	public static function getSongEntry(modFolder:String, songName:String):CneSongEntry {
		var fast = getRegisteredSongEntryFast(modFolder, songName);
		if (fast != null) return fast;
		scanModSongs(modFolder);
		fast = getRegisteredSongEntryFast(modFolder, songName);
		if (fast != null) return fast;
		return getRegisteredSongEntryFast(modFolder, Paths.formatToSongPath(songName));
	}

	public static function isCodenameSong(modFolder:String, songName:String):Bool {
		if (!isActive() || modFolder == null || songName == null) return false;
		if (getSongEntry(modFolder, songName) != null) return true;
		ensureModMounted(modFolder);
		return CneAssets.exists('songs/' + songName + '/charts') || CneAssets.exists('songs/' + songName + '/meta.json');
	}

	public static function hasDifficultyChart(modFolder:String, songName:String, diff:String):Bool {
		var entry = getSongEntry(modFolder, songName);
		if (entry == null) return false;
		var dl = (diff != null) ? diff.toLowerCase() : 'normal';
		for (d in entry.diffs) if (d.toLowerCase() == dl) return true;
		return CneAssets.exists(CnePaths.chart(entry.rawSongDir, dl));
	}

	public static function exportSongRegistry():Array<CneSongEntry> {
		var seen:Map<String, Bool> = new Map();
		var out:Array<CneSongEntry> = [];
		for (v in songRegistry) {
			var uid = v.modFolder + '::' + v.rawSongDir;
			if (!seen.exists(uid)) { seen.set(uid, true); out.push(v); }
		}
		return out;
	}

	public static function importSongRegistry(arr:Array<CneSongEntry>) {
		if (arr == null) return;
		for (e in arr) registerSongEntry(e);
	}

	static function scanModSongs(modFolder:String) {
		#if sys
		var roots = CneAssets.resolveContentRoots(modFolder);
		if (roots == null || roots.length == 0) return;
		ensureModMounted(modFolder);
		for (subRoot in roots) {
			var songsDir = subRoot + '/songs';
			if (!FileSystem.exists(songsDir) || !FileSystem.isDirectory(songsDir)) continue;
			try {
				for (dirName in Mods.readSortedDirectory(songsDir)) {
					var full = songsDir + '/' + dirName;
					if (!FileSystem.isDirectory(full)) continue;
					var hasCharts = FileSystem.exists(full + '/charts') && FileSystem.isDirectory(full + '/charts');
					var hasMeta = FileSystem.exists(full + '/meta.json');
					if (!hasCharts && !hasMeta) continue;
					var existingReg = getRegisteredSongEntryFast(modFolder, dirName);
					if (existingReg != null && existingReg.rawSongDir != null && existingReg.rawSongDir.toLowerCase() == dirName.toLowerCase()) continue;
					var meta = CneChart.loadChartMeta(dirName);
					var diffs:Array<String> = [];
					var scannedCharts:Array<String> = [];
					if (hasCharts) {
						try {
							for (cf in FileSystem.readDirectory(full + '/charts')) {
								var cfPath = full + '/charts/' + cf;
								if (!FileSystem.isDirectory(cfPath) && cf.toLowerCase().endsWith('.json')) {
									scannedCharts.push(cf.substr(0, cf.length - 5));
								} else if (FileSystem.isDirectory(cfPath)) {
									for (scf in FileSystem.readDirectory(cfPath)) {
										if (!FileSystem.isDirectory(cfPath + '/' + scf) && scf.toLowerCase().endsWith('.json'))
											scannedCharts.push(cf + '/' + scf.substr(0, scf.length - 5));
									}
								}
							}
						} catch (_:Dynamic) {}
					}
					if (meta.difficulties != null && meta.difficulties.length > 0) {
						for (d in meta.difficulties) if (d != null && d.trim().length > 0) diffs.push(d.trim());
					}
					if (diffs.length == 0) diffs = scannedCharts;
					else if (scannedCharts.length > 0) {
						for (sc in scannedCharts) {
							var found = false;
							for (d in diffs) if (d.toLowerCase() == sc.toLowerCase()) { found = true; break; }
							if (!found) diffs.push(sc);
						}
					}
					if (diffs.length == 0) diffs = ['normal'];
					registerSongEntry({
						modFolder: modFolder,
						songName: (meta.name != null && meta.name.length > 0) ? meta.name : dirName,
						displayName: (meta.displayName != null && meta.displayName.length > 0) ? meta.displayName : dirName,
						chartKey: dirName,
						rawSongDir: dirName,
						rawName: dirName,
						diffs: diffs,
						difficulties: diffs,
						variations: [],
						bpm: meta.bpm != null ? meta.bpm : 100.0,
						icon: meta.icon != null ? meta.icon : 'face',
						color: meta.parsedColor != null ? meta.parsedColor : 0xFFFFFFFF,
						parsedColor: meta.parsedColor != null ? meta.parsedColor : 0xFFFFFFFF,
						parsedColorOk: true,
						opponentModeAllowed: meta.opponentModeAllowed != false,
						coopAllowed: meta.coopAllowed != false,
						needsVoices: meta.needsVoices != false
					});
				}
			} catch (_:Dynamic) {}
		}
		#end
	}

	public static function loadCodenameWeeks(isStoryMode:Null<Bool>, loadedTuples:Map<String, Bool>, registerFn:String->WeekFile->String->Void, ?onlyModFilter:String) {
		#if sys
		var modList:Array<String> = (onlyModFilter != null && onlyModFilter.length > 0) ? [onlyModFilter] : Mods.parseList().enabled;
		for (modFolder in modList) {
			if (!isCodenameModFolder(modFolder)) continue;
			scanModSongs(modFolder);
			var roots = CneAssets.resolveContentRoots(modFolder);
			if (roots == null || roots.length == 0) continue;

			var registeredSongs:Map<String, Bool> = new Map();
			var weekIndex = 0;

			inline function makeSongRow(sRaw:String):Array<Dynamic> {
				var entry = getSongEntry(modFolder, sRaw);
				var col = (entry != null) ? entry.parsedColor : 0xFF9271FD;
				var ic = (entry != null) ? entry.icon : 'face';
				if (entry != null) {
					registeredSongs.set(entry.rawSongDir.toLowerCase(), true);
					registeredSongs.set(entry.songName.toLowerCase(), true);
				}
				registeredSongs.set(sRaw.toLowerCase(), true);
				return [sRaw, ic, [(col >> 16) & 0xFF, (col >> 8) & 0xFF, col & 0xFF]];
			}

			for (subRoot in roots) {
				var weekDirs = [subRoot + '/data/weeks/weeks', subRoot + '/data/weeks', subRoot + '/data/week data'];
				for (weeksDir in weekDirs) {
					if (!FileSystem.exists(weeksDir) || !FileSystem.isDirectory(weeksDir)) continue;
					for (wf in Mods.readSortedDirectory(weeksDir)) {
						var wfPath = weeksDir + '/' + wf;
						if (FileSystem.isDirectory(wfPath)) continue;
						var wfLow = wf.toLowerCase();
						if (wfLow.endsWith('.xml')) {
							try {
								var root = Xml.parse(File.getContent(wfPath)).firstElement();
								if (root == null) continue;
								var wName = root.exists('name') ? root.get('name') : wf.substr(0, wf.length - 4);
								var chars:Array<String> = root.exists('chars') ? [for (c in root.get('chars').split(',')) c.trim()] : ['dad', 'bf', 'gf'];
								while (chars.length < 3) chars.push('');
								var songRows:Array<Dynamic> = [];
								for (sNode in root.elementsNamed('song')) {
									var sRaw = (sNode.firstChild() != null) ? sNode.firstChild().nodeValue.trim() : '';
									if (sRaw.length > 0 && getSongEntry(modFolder, sRaw) != null)
										songRows.push(makeSongRow(sRaw));
								}
								if (songRows.length > 0) {
									var diffsArr:Array<String> = [];
									for (dNode in root.elementsNamed('difficulty')) {
										var dn = dNode.exists('name') ? dNode.get('name') : (dNode.firstChild() != null ? dNode.firstChild().nodeValue.trim() : '');
										if (dn.length > 0 && !diffsArr.contains(dn)) diffsArr.push(dn);
									}
									var weekObj:WeekFile = {
										songs: songRows,
										weekCharacters: chars,
										weekBackground: 'stage',
										weekBefore: '',
										storyName: wName,
										weekName: 'cne_' + wf.substr(0, wf.length - 4),
										startUnlocked: true,
										hiddenUntilUnlocked: false,
										hideStoryMode: false,
										hideFreeplay: false,
										difficulties: diffsArr.length > 0 ? diffsArr.join(',') : ''
									};
									registerFn('cne_' + modFolder + '_' + (weekIndex++) + '_' + wf, weekObj, modFolder);
								}
							} catch (_:Dynamic) {}
						} else if (wfLow.endsWith('.json')) {
							try {
								var parsed:Dynamic = Json.parse(File.getContent(wfPath));
								var wkList:Array<Dynamic> = (parsed != null && parsed.weeks != null && Std.isOfType(parsed.weeks, Array))
									? cast parsed.weeks
									: ((parsed != null && parsed.songs != null && Std.isOfType(parsed.songs, Array)) ? [parsed] : null);
								if (wkList == null) continue;
								for (wk in wkList) {
									if (wk == null || wk.songs == null || !Std.isOfType(wk.songs, Array)) continue;
									var songRows:Array<Dynamic> = [];
									for (sRawDyn in (cast wk.songs : Array<Dynamic>)) {
										if (sRawDyn == null) continue;
										var sRaw = Std.isOfType(sRawDyn, String) ? Std.string(sRawDyn).trim() : (Reflect.field(sRawDyn, 'name') != null ? Std.string(Reflect.field(sRawDyn, 'name')).trim() : '');
										if (sRaw.length > 0 && getSongEntry(modFolder, sRaw) != null)
											songRows.push(makeSongRow(sRaw));
									}
									if (songRows.length == 0) continue;
									var chars:Array<String> = ['dad', 'bf', 'gf'];
									if (wk.characters != null && Std.isOfType(wk.characters, Array)) {
										chars = [for (c in (cast wk.characters : Array<Dynamic>)) Std.string(c).trim()];
										while (chars.length < 3) chars.push('');
									}
									var diffsArr:Array<String> = [];
									if (wk.difficulties != null && Std.isOfType(wk.difficulties, Array)) {
										for (dItem in (cast wk.difficulties : Array<Dynamic>)) {
											if (dItem == null) continue;
											if (Std.isOfType(dItem, Array)) {
												var subArr:Array<Dynamic> = cast dItem;
												if (subArr.length > 0 && subArr[0] != null) {
													var dn = Std.string(subArr[0]).trim();
													if (dn.length > 0 && !diffsArr.contains(dn)) diffsArr.push(dn);
												}
											} else {
												var dn = Std.string(dItem).trim();
												if (dn.length > 0 && !diffsArr.contains(dn)) diffsArr.push(dn);
											}
										}
									}
									var wTitle = (wk.weekTitle != null) ? Std.string(wk.weekTitle) : ((wk.imagePath != null) ? Std.string(wk.imagePath) : modFolder);
									var wKey = (wk.imagePath != null) ? Std.string(wk.imagePath) : ('wk_' + weekIndex);
									var weekObj:WeekFile = {
										songs: songRows,
										weekCharacters: chars,
										weekBackground: 'stage',
										weekBefore: '',
										storyName: wTitle,
										weekName: 'cne_' + wKey,
										startUnlocked: true,
										hiddenUntilUnlocked: false,
										hideStoryMode: false,
										hideFreeplay: false,
										difficulties: diffsArr.length > 0 ? diffsArr.join(',') : ''
									};
									registerFn('cne_' + modFolder + '_' + (weekIndex++) + '_' + wKey, weekObj, modFolder);
								}
							} catch (_:Dynamic) {}
						}
					}
				}
			}

			// expose remaining freeplay songs honoring data/freeplaySongs.json & data/freeplaySonglist.txt order
			if (!isStoryMode) {
				var freeplayRows:Array<Dynamic> = [];
				var freeplayDiffs:Array<String> = [];

				inline function pushFreeplayEntry(entry:CneSongEntry) {
					if (entry == null || entry.modFolder != modFolder) return;
					if (registeredSongs.exists(entry.rawSongDir.toLowerCase()) || registeredSongs.exists(entry.songName.toLowerCase())) return;
					registeredSongs.set(entry.rawSongDir.toLowerCase(), true);
					registeredSongs.set(entry.songName.toLowerCase(), true);
					freeplayRows.push([
						entry.displayName,
						entry.icon,
						[(entry.parsedColor >> 16) & 0xFF, (entry.parsedColor >> 8) & 0xFF, entry.parsedColor & 0xFF]
					]);
					for (d in entry.diffs) if (!freeplayDiffs.contains(d)) freeplayDiffs.push(d);
				}

				for (subRoot in roots) {
					var fpJson = subRoot + '/data/freeplaySongs.json';
					if (FileSystem.exists(fpJson) && !FileSystem.isDirectory(fpJson)) {
						try {
							var parsed:Dynamic = Json.parse(File.getContent(fpJson));
							if (parsed != null && parsed.categories != null && Std.isOfType(parsed.categories, Array)) {
								for (cat in (cast parsed.categories : Array<Dynamic>)) {
									if (cat == null || cat.songs == null || !Std.isOfType(cat.songs, Array)) continue;
									for (sObj in (cast cat.songs : Array<Dynamic>)) {
										if (sObj == null || sObj.name == null) continue;
										pushFreeplayEntry(getSongEntry(modFolder, Std.string(sObj.name)));
									}
								}
							}
						} catch (_:Dynamic) {}
					}
					var fpTxt = subRoot + '/data/freeplaySonglist.txt';
					if (FileSystem.exists(fpTxt) && !FileSystem.isDirectory(fpTxt)) {
						try {
							for (line in File.getContent(fpTxt).replace('\r\n', '\n').split('\n')) {
								var sName = line.trim();
								if (sName.length > 0 && !sName.startsWith('//') && !sName.startsWith('#'))
									pushFreeplayEntry(getSongEntry(modFolder, sName));
							}
						} catch (_:Dynamic) {}
					}
				}

				for (entry in songRegistry) {
					pushFreeplayEntry(entry);
				}
				if (freeplayRows.length > 0) {
					var freeWeek:WeekFile = {
						songs: freeplayRows,
						weekCharacters: ['', 'bf', 'gf'],
						weekBackground: 'stage',
						weekBefore: '',
						storyName: modFolder,
						weekName: 'cne_freeplay_' + modFolder,
						startUnlocked: true,
						hiddenUntilUnlocked: false,
						hideStoryMode: true,
						hideFreeplay: false,
						difficulties: freeplayDiffs.length > 0 ? freeplayDiffs.join(',') : 'normal'
					};
					registerFn('cne_fp_' + modFolder, freeWeek, modFolder);
				}
			}
		}
		#end
	}

	public static function loadChartForPlay(modFolder:String, songName:String, diff:String = 'normal', ?variation:String):CneChartData {
		ensureModMounted(modFolder);
		var entry = getSongEntry(modFolder, songName);
		var rawDir = (entry != null) ? entry.rawSongDir : songName;
		return CneChart.loadChartPos(rawDir, diff, variation);
	}

	public static function loadLoadedChart(chart:CneChartData, modFolder:String, diff:String = 'normal', ?variation:String) {
		ensureModMounted(modFolder);
		pendingChart = chart;
		difficulty = (diff != null && diff.trim().length > 0) ? diff.trim() : 'normal';
		CNECompact.variation = variation;
		states.PlayState.SONG = toSwagSong(chart);
		states.PlayState.isVSliceSongSession = false;
	}

	public static function prepareSong(songName:String, modFolder:String, diff:String = 'normal', ?oppMode:Bool = false, ?coop:Bool = false) {
		var c = loadChartForPlay(modFolder, songName, diff);
		opponentMode = oppMode;
		coopMode = coop;
		states.PlayState.isStoryMode = false;
		loadLoadedChart(c, modFolder, diff);
	}

	public static function loadSong(songName:String, modFolder:String, diff:String = 'normal', ?oppMode:Bool = false, ?coop:Bool = false) {
		prepareSong(songName, modFolder, diff, oppMode, coop);
		states.LoadingState.prepareToCodenameSong();
		states.LoadingState.loadAndSwitchState(new states.PlayState(), true);
	}

	public static function loadWeekSongs(songArray:Array<String>, modFolder:String, diff:String = 'normal') {
		if (songArray == null || songArray.length == 0) return;
		states.PlayState.storyPlaylist = songArray.copy();
		states.PlayState.isStoryMode = true;
		states.PlayState.campaignScore = 0;
		states.PlayState.campaignMisses = 0;
		var first = loadChartForPlay(modFolder, songArray[0], diff);
		loadLoadedChart(first, modFolder, diff);
	}

	public static function toSwagSong(c:CneChartData):SwagSong {
		var sName = (c != null && c.meta != null) ? c.meta.name : 'unknown';
		var bpmVal = (c != null && c.meta != null && c.meta.bpm != null && c.meta.bpm > 0) ? c.meta.bpm : 100.0;
		var p1 = 'bf';
		var p2 = 'dad';
		var gfv = 'gf';
		if (c != null && c.strumLines != null) {
			for (sl in c.strumLines) {
				if (sl == null || sl.characters == null || sl.characters.length == 0) continue;
				if (sl.type == 1) p1 = sl.characters[0];
				else if (sl.type == 0) p2 = sl.characters[0];
				else if (sl.type == 2) gfv = sl.characters[0];
			}
		}
		return {
			song: sName,
			notes: [],
			events: [],
			bpm: bpmVal,
			needsVoices: (c != null && c.meta != null) ? (c.meta.needsVoices != false) : true,
			speed: (c != null && c.scrollSpeed > 0) ? c.scrollSpeed : 2.0,
			offset: 0.0,
			player1: p1,
			player2: p2,
			gfVersion: gfv,
			stage: (c != null && c.stage != null) ? c.stage : 'stage',
			format: 'cne_compact'
		};
	}

	/** Converts a CNE chart into a deterministic psych_v1 object for ChartHasher & competitive.js. */
	public static function toCanonicalSwagSong(c:CneChartData):Dynamic {
		if (c == null || c.strumLines == null) return null;
		var sName = (c.meta != null && c.meta.name != null) ? c.meta.name : 'unknown';
		var bpmVal = (c.meta != null && c.meta.bpm != null && c.meta.bpm > 0) ? c.meta.bpm : 100.0;
		var speedVal = (c.scrollSpeed > 0) ? c.scrollSpeed : 2.0;
		var kc:Int = CneMultiKey.resolveSongKeyCount(c);
		if (kc <= 0) kc = 4;
		var secNotes:Array<Array<Dynamic>> = [];
		for (sl in c.strumLines) {
			if (sl == null || sl.notes == null || (sl.type != 0 && sl.type != 1)) continue;
			var isPlr = (sl.type == 1);
			for (rn in sl.notes) {
				if (rn == null) continue;
				var rawLane:Int = ((rn.id % kc) + kc) % kc;
				var laneVal:Int = isPlr ? rawLane : (rawLane + kc);
				var ntStr:String = (rn.type > 0 && c.noteTypes != null && rn.type <= c.noteTypes.length && c.noteTypes[rn.type - 1] != null)
					? c.noteTypes[rn.type - 1] : '';
				secNotes.push([rn.time, laneVal, rn.sLen > 0 ? rn.sLen : 0, ntStr]);
			}
		}
		return {
			song: sName, bpm: bpmVal, speed: speedVal, maniaKeys: kc, format: 'psych_v1',
			notes: [{ mustHitSection: true, sectionBeats: 4, sectionNotes: secNotes }]
		};
	}

	/** Converts a CNE chart into an editable Psych SwagSong for ChartingState. */
	public static function toEditableSwagSong(c:CneChartData, ?modFolder:String, ?diff:String, ?variation:String):SwagSong {
		var base = toSwagSong(c);
		var kc:Int = CneMultiKey.resolveSongKeyCount(c);
		if (kc < 1) kc = 4;
		if (kc > 9) kc = 9;
		base.mania = kc - 1;
		base.keyCount = kc;
		base.format = 'psych_v1';

		if (c == null) {
			base.notes = [{ sectionNotes: [], sectionBeats: 4, mustHitSection: true }];
			return base;
		}

		var baseBpm:Float = (c.meta != null && c.meta.bpm != null && c.meta.bpm > 0) ? c.meta.bpm : 100.0;
		var baseBeats:Float = (c.meta != null && c.meta.beatsPerMeasure != null && c.meta.beatsPerMeasure > 0) ? c.meta.beatsPerMeasure : 4.0;
		base.bpm = baseBpm;

		var timingEvs:Array<{time:Float, bpm:Float, beats:Float}> = [];
		var camEvs:Array<{time:Float, target:Int}> = [];
		var otherEvs:Array<CneChartEvent> = [];
		var maxTime:Float = 0.0;

		if (c.strumLines != null) {
			for (sl in c.strumLines) {
				if (sl == null || sl.notes == null) continue;
				for (rn in sl.notes) {
					if (rn == null) continue;
					var endT:Float = rn.time + (rn.sLen > 0 ? rn.sLen : 0.0);
					if (endT > maxTime) maxTime = endT;
				}
			}
		}

		if (c.events != null) {
			for (ev in c.events) {
				if (ev == null || ev.name == null) continue;
				if (ev.time > maxTime) maxTime = ev.time;
				if (ev.name == 'BPM Change' && ev.params != null && ev.params.length > 0) {
					var parsedB = Std.parseFloat(Std.string(ev.params[0]));
					if (!Math.isNaN(parsedB) && parsedB > 0)
						timingEvs.push({time: ev.time, bpm: parsedB, beats: -1.0});
				} else if (ev.name == 'Time Signature Change' && ev.params != null && ev.params.length > 0) {
					var parsedBm = Std.parseFloat(Std.string(ev.params[0]));
					if (!Math.isNaN(parsedBm) && parsedBm > 0)
						timingEvs.push({time: ev.time, bpm: -1.0, beats: parsedBm});
				} else if (ev.name == 'Camera Movement') {
					var rawTarget:Dynamic = (ev.params != null && ev.params.length > 0) ? ev.params[0] : 0;
					var targetIdx:Null<Int> = (rawTarget != null) ? Std.parseInt(Std.string(rawTarget)) : 0;
					camEvs.push({time: ev.time, target: (targetIdx != null) ? targetIdx : 0});
				} else {
					otherEvs.push(ev);
				}
			}
		}

		timingEvs.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		camEvs.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		otherEvs.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		var sections:Array<backend.Song.SwagSection> = [];
		var secRanges:Array<{start:Float, end:Float}> = [];
		var curTime:Float = 0.0;
		var curBpm:Float = baseBpm;
		var curBeats:Float = baseBeats;
		var prevBpm:Float = baseBpm;
		var ti:Int = 0;
		var ci:Int = 0;
		var curTarget:Int = 0;

		while ((sections.length == 0 || curTime <= maxTime + 1.0) && sections.length < 4096) {
			var bpmChanged = false;
			while (ti < timingEvs.length && timingEvs[ti].time <= curTime + 5.0) {
				var te = timingEvs[ti++];
				if (te.bpm > 0 && te.bpm != curBpm) {
					curBpm = te.bpm;
					bpmChanged = true;
				}
				if (te.beats > 0) curBeats = te.beats;
			}
			if (sections.length == 0 && curBpm != baseBpm) {
				base.bpm = curBpm;
				bpmChanged = false;
			}
			while (ci < camEvs.length && camEvs[ci].time <= curTime + 5.0) {
				curTarget = camEvs[ci++].target;
			}
			var slType:Int = 0;
			if (c.strumLines != null && curTarget >= 0 && curTarget < c.strumLines.length && c.strumLines[curTarget] != null)
				slType = c.strumLines[curTarget].type;
			var mustHit = (slType == 1 || slType == 2);
			var gfSec = (slType == 2);
			var secMs:Float = curBeats * (60000.0 / Math.max(1.0, curBpm));
			var sec:backend.Song.SwagSection = {
				sectionNotes: [],
				sectionBeats: curBeats,
				mustHitSection: mustHit,
				gfSection: gfSec,
				bpm: curBpm,
				changeBPM: bpmChanged || (sections.length > 0 && curBpm != prevBpm)
			};
			sections.push(sec);
			secRanges.push({start: curTime, end: curTime + secMs});
			prevBpm = curBpm;
			curTime += secMs;
		}

		function findSec(t:Float):Int {
			var lo:Int = 0;
			var hi:Int = secRanges.length - 1;
			while (lo < hi) {
				var mid:Int = (lo + hi) >> 1;
				if (t < secRanges[mid].end) hi = mid;
				else lo = mid + 1;
			}
			return lo;
		}

		if (c.strumLines != null) {
			for (sl in c.strumLines) {
				if (sl == null || sl.notes == null || (sl.type != 0 && sl.type != 1)) continue;
				var isPlr = (sl.type == 1);
				for (rn in sl.notes) {
					if (rn == null) continue;
					var secIdx = findSec(rn.time);
					var sec = sections[secIdx];
					var rawLane:Int = ((rn.id % kc) + kc) % kc;
					var laneVal:Int = (isPlr == sec.mustHitSection) ? rawLane : (rawLane + kc);
					var ntStr:String = (rn.type > 0 && c.noteTypes != null && rn.type <= c.noteTypes.length && c.noteTypes[rn.type - 1] != null)
						? c.noteTypes[rn.type - 1] : '';
					var noteRow:Array<Dynamic> = [rn.time, laneVal, rn.sLen > 0 ? rn.sLen : 0.0, ntStr];
					sec.sectionNotes.push(noteRow);
				}
			}
		}
		for (sec in sections) {
			sec.sectionNotes.sort((a:Dynamic, b:Dynamic) -> (a[0] < b[0]) ? -1 : (a[0] > b[0] ? 1 : 0));
		}
		base.notes = sections;

		var evGroups:Array<Dynamic> = [];
		for (ev in otherEvs) {
			var v1 = (ev.params != null && ev.params.length > 0 && ev.params[0] != null) ? Std.string(ev.params[0]) : '';
			var v2 = '';
			if (ev.params != null && ev.params.length > 1) {
				var rest:Array<String> = [];
				for (pi in 1...ev.params.length)
					rest.push(ev.params[pi] != null ? Std.string(ev.params[pi]) : '');
				v2 = rest.join(', ');
			}
			if (evGroups.length > 0 && Math.abs((evGroups[evGroups.length - 1][0] : Float) - ev.time) < 0.5) {
				var sub:Array<Dynamic> = cast evGroups[evGroups.length - 1][1];
				sub.push([ev.name, v1, v2]);
			} else {
				evGroups.push([ev.time, [[ev.name, v1, v2]]]);
			}
		}
		base.events = evGroups;
		return base;
	}

	/** Applies ChartingState edits back onto a CNE chart without stripping strumLine positions, scripts, events, or multi-strumLine splits. */
	public static function applySwagSongEdits(c:CneChartData, song:SwagSong) {
		if (c == null || song == null || c.strumLines == null) return;
		if (song.speed > 0) c.scrollSpeed = song.speed;
		if (c.meta != null) {
			if (song.bpm > 0) c.meta.bpm = song.bpm;
			c.meta.needsVoices = song.needsVoices;
		}
		if (song.stage != null && song.stage.length > 0) c.stage = song.stage;
		var kc:Int = CneMultiKey.resolveSongKeyCount(c);
		if (kc < 1) kc = 4;
		if (kc > 9) kc = 9;
		if (c.noteTypes == null) c.noteTypes = [];

		inline function noteTypeIndex(nt:String):Int {
			if (nt == null || nt.length == 0) return 0;
			var idx = c.noteTypes.indexOf(nt);
			if (idx >= 0) return idx + 1;
			c.noteTypes.push(nt);
			return c.noteTypes.length;
		}

		var oppNotes:Array<CneChartNote> = [];
		var plrNotes:Array<CneChartNote> = [];
		if (song.notes != null) {
			for (sec in song.notes) {
				if (sec == null || sec.sectionNotes == null) continue;
				for (rawNote in sec.sectionNotes) {
					if (rawNote == null || rawNote.length < 2) continue;
					var t:Float = (rawNote[0] : Float);
					var laneRaw:Int = Std.int(rawNote[1]);
					if (laneRaw < 0) continue;
					var sLen:Float = (rawNote.length > 2 && rawNote[2] != null) ? (rawNote[2] : Float) : 0.0;
					if (sLen < 0) sLen = 0.0;
					var ntStr:String = (rawNote.length > 3 && rawNote[3] != null) ? Std.string(rawNote[3]) : '';
					var inFirstHalf = (laneRaw < kc);
					var isPlr = sec.mustHitSection ? inFirstHalf : !inFirstHalf;
					var rawLane = inFirstHalf ? laneRaw : (laneRaw - kc);
					var cn:CneChartNote = {time: t, id: rawLane, type: noteTypeIndex(ntStr), sLen: sLen};
					if (isPlr) plrNotes.push(cn) else oppNotes.push(cn);
				}
			}
		}

		function noteKey(n:CneChartNote):String {
			return Math.round(n.time * 10) + '_' + (((n.id % kc) + kc) % kc) + '_' + Math.round(Math.max(0, n.sLen) * 10);
		}

		function syncType(slType:Int, incoming:Array<CneChartNote>) {
			var matching:Array<CneChartStrumLine> = [];
			for (sl in c.strumLines)
				if (sl != null && sl.type == slType) matching.push(sl);
			if (matching.length == 0) return;
			if (matching.length == 1) {
				incoming.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
				matching[0].notes = incoming;
				return;
			}
			var incCounts:Map<String, Int> = new Map();
			for (n in incoming) {
				var k = noteKey(n);
				incCounts.set(k, (incCounts.exists(k) ? incCounts.get(k) : 0) + 1);
			}
			var keptCounts:Map<String, Int> = new Map();
			for (sl in matching) {
				if (sl.notes == null) { sl.notes = []; continue; }
				var kept:Array<CneChartNote> = [];
				for (oldN in sl.notes) {
					if (oldN == null) continue;
					var k = noteKey(oldN);
					var rem = incCounts.exists(k) ? incCounts.get(k) : 0;
					if (rem > 0) {
						incCounts.set(k, rem - 1);
						kept.push(oldN);
						keptCounts.set(k, (keptCounts.exists(k) ? keptCounts.get(k) : 0) + 1);
					}
				}
				sl.notes = kept;
			}
			var primary = matching[0];
			var added = false;
			for (n in incoming) {
				var k = noteKey(n);
				var kp = keptCounts.exists(k) ? keptCounts.get(k) : 0;
				if (kp > 0) {
					keptCounts.set(k, kp - 1);
				} else {
					primary.notes.push(n);
					added = true;
				}
			}
			if (added) primary.notes.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		}

		syncType(0, oppNotes);
		syncType(1, plrNotes);
	}

	/** Resolves CNE Inst/Voices Sound for Chart Editor and chart playtest without double-loading plain Voices.ogg. */
	public static function resolveEditorAudio(songTitle:String, isInst:Bool, ?postfix:String = null, ?diffName:String = 'normal', allowPlainFallback:Bool = true, ?fallbackMod:String = null):openfl.media.Sound {
		if (!isActive() || songTitle == null || songTitle.trim().length == 0) return null;
		var modCands:Array<String> = [];
		inline function addMod(m:String) {
			if (m != null && m.length > 0 && !modCands.contains(m)) modCands.push(m);
		}
		addMod(fallbackMod);
		addMod(Mods.currentModDirectory);
		addMod(activeMod);

		function findVoicePath(songDir:String, diff:String, suf:String):String {
			var base = 'songs/' + songDir + '/song/Voices' + suf;
			if (diff != null && diff.length > 0) {
				var dPath = base + '-' + diff.toLowerCase() + '.' + CnePaths.SOUND_EXT;
				if (CneAssets.exists(dPath)) return dPath;
			}
			var plain = base + '.' + CnePaths.SOUND_EXT;
			if (CneAssets.exists(plain)) return plain;
			return null;
		}

		for (mod in modCands) {
			if (!isCodenameModFolder(mod)) continue;
			var entry = getSongEntry(mod, songTitle);
			if (entry == null && !isCodenameSong(mod, songTitle)) continue;
			ensureModMounted(mod);
			var rawDir = (entry != null) ? entry.rawSongDir : songTitle;
			if (isInst) {
				var instPath = CnePaths.inst(rawDir, diffName);
				if (CneAssets.exists(instPath)) {
					var snd = CneAssets.getSound(instPath, true);
					if (snd != null) return snd;
				}
			} else {
				if (postfix != null && postfix.length > 0) {
					for (suf in ['-' + postfix, postfix]) {
						var vp = findVoicePath(rawDir, diffName, suf);
						if (vp != null) {
							var snd = CneAssets.getSound(vp, true);
							if (snd != null) return snd;
						}
					}
				}
				if (allowPlainFallback) {
					var plainVp = findVoicePath(rawDir, diffName, '');
					if (plainVp != null) {
						var snd = CneAssets.getSound(plainVp, true);
						if (snd != null) return snd;
					}
				}
			}
		}
		return null;
	}

	public static function clearMissingCaches() {
		CneAssets.clearMissingCaches();
		folderCneCache.clear();
		songRegistry.clear();
		packCache.clear();
	}

	public static function clearCaches(?clearUnused:Bool = true) {
		CneAssets.clearCaches(clearUnused);
		CneShader.clearCache();
		CneScriptedClassManager.clear();
		folderCneCache.clear();
	}

	public static function evictIconBitmaps(protectedBmps:Array<BitmapData>):Int {
		return CneAssets.evictIconBitmaps(protectedBmps);
	}
}

class CneGameOverSubState extends MusicBeatSubstate {
	var charX:Float;
	var charY:Float;
	var characterName:String;
	var character:CneCharacter = null;
	var camFollow:flixel.FlxObject = null;
	var lossSFX:FlxSound = null;
	var isEnding:Bool = false;
	var startedLoop:Bool = false;
	var goCam:FlxCamera = null;
	var _inputGraceTimer:Float = 0.5;
	var _requireTouchRelease:Bool = true;

	public function new(x:Float, y:Float, ?characterName:String = 'bf-dead') {
		super();
		this.charX = x;
		this.charY = y;
		this.characterName = (characterName != null && characterName.length > 0) ? characterName : 'bf-dead';
	}

	override public function create() {
		super.create();

		var srcCam = FlxG.camera;
		var prevScrollX:Float = (srcCam != null) ? srcCam.scroll.x : 0.0;
		var prevScrollY:Float = (srcCam != null) ? srcCam.scroll.y : 0.0;
		var prevZoom:Float = (srcCam != null && srcCam.zoom > 0.05) ? srcCam.zoom : 1.0;
		for (c in FlxG.cameras.list) {
			if (c != null) c.visible = false;
		}

		goCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		goCam.bgColor = FlxColor.BLACK;
		goCam.scroll.set(prevScrollX, prevScrollY);
		goCam.zoom = prevZoom;
		FlxG.cameras.add(goCam, false);
		this.cameras = [goCam];

		var bg = new FlxSprite(-2000, -2000).makeGraphic(1, 1, FlxColor.BLACK);
		bg.scale.set(8000, 8000);
		bg.updateHitbox();
		bg.scrollFactor.set();
		bg.cameras = [goCam];
		add(bg);

		// spawn character at exact in-game BF world position (matching CNE GameOverSubstate)
		var useChar:String = characterName;
		character = new CneCharacter(charX, charY, useChar, true);
		if (!character.hasAnim('firstDeath') && useChar != 'bf-dead') {
			character.destroy();
			character = new CneCharacter(charX, charY, 'bf-dead', true);
		}
		if (!character.hasAnim('firstDeath')) {
			// fallback to Psych base bf-dead if CNE mod has no bf-dead xml
			var psychFrames = Paths.getSparrowAtlas('characters/BOYFRIEND_DEAD');
			if (psychFrames != null) {
				character.frames = psychFrames;
				character.animation.addByPrefix('firstDeath', 'BF dies', 24, false);
				character.animation.addByPrefix('deathLoop', 'BF Dead Loop', 24, true);
				character.animation.addByPrefix('deathConfirm', 'BF Dead confirm', 24, false);
				character.addOffset('firstDeath', 37, 11);
				character.addOffset('deathLoop', 37, 5);
				character.addOffset('deathConfirm', 37, 69);
				character.flipX = true;
			}
		}
		var sess = CneSession.instance;
		if (sess != null && sess.boyfriend != null && sess.boyfriend.globalOffset != null) {
			if (character.curCharacter == sess.boyfriend.curCharacter) {
				character.globalOffset.set(sess.boyfriend.globalOffset.x, sess.boyfriend.globalOffset.y);
				character.syncGlobalOffset();
			}
		}
		character.danceOnBeat = false;
		character.cameras = [goCam];
		add(character);
		if (character.hasAnim('firstDeath')) character.playAnim('firstDeath', true);

		var camPt = character.getCameraPosition();
		camFollow = new flixel.FlxObject(camPt.x, camPt.y, 1, 1);
		add(camFollow);
		goCam.follow(camFollow, LOCKON, 0.04);

		var sfx = CneAssets.getSound(CnePaths.sound('fnf_loss_sfx'));
		if (sfx == null) sfx = Paths.sound('fnf_loss_sfx');
		if (sfx != null) lossSFX = FlxG.sound.play(sfx, 1.0);
		backend.DebugTrace.code('CNE:GO_SUB', 'char=' + character.curCharacter + ' first=' + character.hasAnim('firstDeath') + ' frames=' + (character.frames != null) + ' sfx=' + (sfx != null) + ' zoom=' + goCam.zoom + ' cpos=' + Math.round(charX) + ',' + Math.round(charY) + ' cam=' + Math.round(camPt.x) + ',' + Math.round(camPt.y));
	}

	override public function update(elapsed:Float) {
		super.update(elapsed);

		if (goCam != null) {
			goCam.zoom = FlxMath.lerp(goCam.zoom, 1.0, Math.min(1.0, elapsed * 3.0));
		}

		if (!startedLoop && !isEnding && character != null && character.animation != null && character.animation.curAnim != null) {
			if (character.animation.curAnim.name == 'firstDeath' && character.animation.curAnim.finished) {
				startedLoop = true;
				if (character.hasAnim('deathLoop')) character.playAnim('deathLoop', true);
				var mus = CneAssets.getSound(CnePaths.music('gameOver'));
				if (mus == null) mus = Paths.music('gameOver');
				if (mus != null) FlxG.sound.playMusic(mus, 1.0, true);
			}
		}

		if (_inputGraceTimer > 0)
			_inputGraceTimer = Math.max(0.0, _inputGraceTimer - elapsed);

		var anyHeld = false;
		#if FLX_TOUCH
		for (touch in FlxG.touches.list) {
			if (touch != null && touch.pressed) {
				anyHeld = true;
				break;
			}
		}
		#end
		if (FlxG.mouse.pressed)
			anyHeld = true;
		if (!anyHeld)
			_requireTouchRelease = false;

		var screenTapped = false;
		if (!_requireTouchRelease && _inputGraceTimer <= 0) {
			#if FLX_TOUCH
			for (touch in FlxG.touches.list) {
				if (touch != null && touch.justPressed) {
					screenTapped = true;
					break;
				}
			}
			#end
			#if mobile
			if (!screenTapped && FlxG.mouse.justPressed)
				screenTapped = true;
			#end
		}

		var backPressed:Bool = controls.BACK #if android || FlxG.android.justReleased.BACK #end;

		if (!isEnding && _inputGraceTimer <= 0) {
			if (backPressed) {
				isEnding = true;
				if (FlxG.sound.music != null) FlxG.sound.music.stop();
				if (lossSFX != null) lossSFX.stop();
				CNECompact.clearPendingSong();
				if (CNECompact.inModMenuMode && !online.OnlineManager.isInMatch()) {
					MusicBeatState.switchState(CNECompact.createModMenuReturnState());
				} else {
					Paths.playMenuMusic();
					if (states.PlayState.isStoryMode)
						MusicBeatState.switchState(new states.StoryMenuState());
					else
						MusicBeatState.switchState(new states.FreeplayState());
				}
			} else if (controls.ACCEPT || screenTapped) {
				isEnding = true;
				if (lossSFX != null) lossSFX.stop();
				if (character != null && character.hasAnim('deathConfirm'))
					character.playAnim('deathConfirm', true);
				if (FlxG.sound.music != null) FlxG.sound.music.stop();
				var endSnd = CneAssets.getSound(CnePaths.music('gameOverEnd'));
				if (endSnd == null) endSnd = Paths.music('gameOverEnd');
				if (endSnd != null) FlxG.sound.play(endSnd, 1.0);
				new FlxTimer().start(0.7, function(_) {
					if (goCam != null) {
						goCam.fade(FlxColor.BLACK, 1.5, false, function() {
							MusicBeatState.resetState();
						});
					} else {
						MusicBeatState.resetState();
					}
				});
			}
		}
	}

	override public function destroy() {
		if (goCam != null) {
			try { FlxG.cameras.remove(goCam, true); } catch (_:Dynamic) {}
			goCam = null;
		}
		super.destroy();
	}
}
