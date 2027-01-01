package backend;

import flixel.util.FlxSave;
import flixel.input.keyboard.FlxKey;
import flixel.input.gamepad.FlxGamepadInputID;

import states.TitleState;

typedef AuxButtonConfig = {
	var key:String;
	var x:Float;
	var y:Float;
	var scale:Float;
	var alpha:Float;
}

// Add a variable here and it will get automatically saved
@:structInit class SaveVariables {
	public var downScroll:Bool = false;
	public var middleScroll:Bool = false;
	public var opponentStrums:Bool = true;
	public var notesOnly:Bool = false;
	public var turnCountdown:Bool = true;
	public var singleplayerEmoteWheel:Bool = true;
	public var showFPS:Bool = true;
	public var detailedFPS:Bool = false;
	public var miuixTheme:Bool = true;
	public var flashing:Bool = true;
	public var autoPause:Bool = true;
	public var antialiasing:Bool = true;
	public var noteSkin:String = 'Default';
	public var disableNoteRGB:Bool = true;
	public var disableNoteRGBPixel:Bool = true;
	public var colorlessNotes:Bool = true;
	public var disableSplashRGB:Bool = false;
	public var noteColorScope:String = 'All';
	public var splashSkin:String = 'Psych';
	public var splashAlpha:Float = 0.6;
	public var lowQuality:Bool = false;
	public var reduceMotion:Bool = false;
	public var shaders:Bool = true;
	public var shaderQuality:String = 'Balanced';
	public var autoShaderQuality:Bool = true;
	public var renderQuality:String = #if android 'HD+ (900p)' #else 'Native' #end;
	public var cacheOnGPU:Bool = #if !switch false #else true #end; // GPU Caching made by Raltyro
	public var audioStreaming:Bool = false;
	public var textureStreaming:Bool = false;
	public var unlockFramerate:Bool = false;
	public var framerate:Int = 60;
	public var camZooms:Bool = true;
	public var hideHud:Bool = false;
	public var vsliceHud:Bool = false;
	public var vsliceSustains:Bool = true;
	public var noteOffset:Int = 0;
	public var arrowRGB:Array<Array<FlxColor>> = [
		[0xFFC24B99, 0xFFFFFFFF, 0xFF3C1F56],
		[0xFF00FFFF, 0xFFFFFFFF, 0xFF1542B7],
		[0xFF12FA05, 0xFFFFFFFF, 0xFF0A4447],
		[0xFFF9393F, 0xFFFFFFFF, 0xFF651038]];
	public var arrowRGBPixel:Array<Array<FlxColor>> = [
		[0xFFE276FF, 0xFFFFF9FF, 0xFF60008D],
		[0xFF3DCAFF, 0xFFF4FFFF, 0xFF003060],
		[0xFF71E300, 0xFFF6FFE6, 0xFF003100],
		[0xFFFF884E, 0xFFFFFAF5, 0xFF6C0000]];

	public var ghostTapping:Bool = true;
	public var timeBarType:String = 'Time Left';
	public var scoreZoom:Bool = true;
	public var noReset:Bool = false;
	public var healthBarAlpha:Float = 1;
	public var laneUnderlayAlpha:Float = 0.0;
	public var hitsoundVolume:Float = 0;
	public var pauseMusic:String = 'Tea Time';
	public var mainMenuMusic:String = 'freakyMenu';
	public var gfSkin:String = 'Default';
	public var checkForUpdates:Bool = true;
	public var comboStacking:Bool = true;
	public var gameplaySettings:Map<String, Dynamic> = [
		'scrollspeed' => 1.0,
		'scrolltype' => 'multiplicative', 
		// anyone reading this, amod is multiplicative speed mod, cmod is constant speed mod, and xmod is bpm based speed mod.
		// an amod example would be chartSpeed * multiplier
		// cmod would just be constantSpeed = chartSpeed
		// and xmod basically works by basing the speed on the bpm.
		// iirc (beatsPerSecond * (conductorToNoteDifference / 1000)) * noteSize (110 or something like that depending on it, prolly just use note.height)
		// bps is calculated by bpm / 60
		// oh yeah and you'd have to actually convert the difference to seconds which I already do, because this is based on beats and stuff. but it should work
		// just fine. but I wont implement it because I don't know how you handle sustains and other stuff like that.
		// oh yeah when you calculate the bps divide it by the songSpeed or rate because it wont scroll correctly when speeds exist.
		// -kade
		'songspeed' => 1.0,
		'keeppitch' => false,
		'healthgain' => 1.0,
		'healthloss' => 1.0,
		'instakill' => false,
		'practice' => false,
		'botplay' => false,
		'overchart' => 'Off',
		'portkeys' => 'Off',
		'opponentplay' => false
	];

	public var comboOffset:Array<Int> = [0, 0, 0, 0];
	public var ratingOffset:Int = 0;
	public var sickWindow:Float = 45.0;
	public var goodWindow:Float = 90.0;
	public var badWindow:Float = 135.0;
	public var safeFrames:Float = 10.0;
	public var guitarHeroSustains:Bool = true;
	public var discordRPC:Bool = true;
	public var discordRpcLogo:String = 'FNF Mobile';
	public var loadingScreen:Bool = true;
	public var resultsScreen:Bool = true;
	public var vsliceRestartSong:Bool = true;
	public var vsliceModsCompatible:Bool = true;
	public var codenameModsCompatible:Bool = true;
	public var asyncPreload:Bool = true;
	public var skipFreeplaySections:Bool = false;
	public var freeplayPromptSeen:Bool = false;
	public var freeplayAutoInst:Bool = true;
	public var enableComments:Bool = true;
	public var onlineEnableComments:Bool = true;
	public var freeplaySortMode:String = 'Mod List';
	public var freeplaySortDesc:Bool = true;
	public var favoriteSongs:Array<String> = [];
	public var wideScreen169:Bool = false;
	public var vibration:Bool = true;
	public var touchRipple:Bool = true;
	public var fnfOriginalAppIcon:Bool = true;
	public var mobileControls:String = 'Hitbox';
	public var hitboxPauseButton:Bool = false;
	public var hitboxPreview:Bool = false;
	public var hitboxLocation:String = 'Bottom';
	public var hitboxAlpha:Float = 0.7;
	public var hitboxHints:Bool = true;
	public var extraKey:Int = 0;
	public var extraKeyText:Bool = true;
	public var extraKeyReturn1:String = 'Shift';
	public var extraKeyReturn2:String = 'Space';
	public var extraKeyReturn3:String = 'Ctrl';
	public var extraKeyReturn4:String = 'Alt';
	public var extraKeyReturn5:String = 'Z';
	public var extraKeyReturn6:String = 'X';
	public var extraKeyReturn7:String = 'C';
	public var extraKeyReturn8:String = 'V';
	public var auxButtonsEnabled:Bool = false;
	public var auxButtonsMode:String = 'Gameplay';
	public var auxButtonsJson:String = '';
	public var language:String = 'en-US';
	public var languagePromptSeenV273:Bool = false;
	public var disableBaseGameSongs:Bool = false;
	public var lastSeenChangelogVersion:String = '';
	public var onlineNickname:String = '';
	public var onlineServerName:String = 'Official';
	public var onlineServerUrl:String = '';
	public var onlineLastLanIp:String = '';
	public var onlineSkin:String = '';
	public var soloSkin:String = '';
	public var onlineFavoriteSkins:Array<String> = [];
	public var onlineAllowCharSwap:Bool = false;
	public var onlineCustomSkins:Bool = true;
	public var onlineOpponentNoteSplashes:Bool = true;
	public var onlineOpponentVSliceSustains:Bool = true;
	public var onlineCustomSkinsPromptSeen:Bool = false;
	public var onlineTermsAccepted:Bool = false;
	public var onlineVoiceConsent:Int = 0; // 0 = not asked, 1 = accepted, -1 = declined
	public var onlineVoiceVolume:Float = 0.9;
	public var onlineMicGain:Float = 1.0; // 0.5 .. 3.0 (50% .. 300%, soft-limited ceiling)
	public var onlineCharSounds:Bool = true;
	public var onlineMuteOwnSingSounds:Bool = false;
	public var onlineHiddenSkinUsers:Array<String> = [];
	public var onlineMutedSkinSoundUsers:Array<String> = [];
	public var onlineHideLobbyStage:Bool = false;
	public var onlineAuthToken:String = '';
	public var onlineAuthUser:String = '';
	public var onlineServerAuthTokens:Dynamic = {};
	public var onlineServerAuthUsers:Dynamic = {};
	public var deviceId:String = '';
	public var answeredSuggestionIds:Array<String> = [];
	public var unlockedModSourceIds:Array<String> = [];
}

class ClientPrefs {
	public static var data:SaveVariables = {};
	public static var defaultData:SaveVariables = {};

	public static function getOrCreateDeviceId():String
	{
		if (data.deviceId == null || data.deviceId.trim().length < 8)
		{
			var hex = '0123456789abcdef';
			var sb = new StringBuf();
			sb.add('dev_');
			for (_ in 0...20)
				sb.add(hex.charAt(Std.int(Math.random() * 16)));
			data.deviceId = sb.toString();
			saveSettings();
		}
		return data.deviceId;
	}

	public static function isSuggestionAnswered(id:String):Bool
	{
		if (id == null || id.length == 0 || data.answeredSuggestionIds == null) return false;
		return data.answeredSuggestionIds.indexOf(id) >= 0;
	}

	public static function markSuggestionAnswered(id:String)
	{
		if (id == null || id.length == 0) return;
		if (data.answeredSuggestionIds == null) data.answeredSuggestionIds = [];
		if (data.answeredSuggestionIds.indexOf(id) < 0)
		{
			data.answeredSuggestionIds.push(id);
			if (data.answeredSuggestionIds.length > 100)
				data.answeredSuggestionIds.shift();
			saveSettings();
		}
	}

	public static function isModSourceUnlocked(id:String):Bool
	{
		if (id == null || id.length == 0 || data.unlockedModSourceIds == null) return false;
		return data.unlockedModSourceIds.indexOf(id) >= 0;
	}

	public static function unlockModSource(id:String)
	{
		if (id == null || id.trim().length == 0) return;
		var clean = id.trim();
		if (data.unlockedModSourceIds == null) data.unlockedModSourceIds = [];
		if (data.unlockedModSourceIds.indexOf(clean) < 0)
		{
			data.unlockedModSourceIds.push(clean);
			if (data.unlockedModSourceIds.length > 64)
				data.unlockedModSourceIds.shift();
			saveSettings();
		}
	}
	public static var prefsLoaded:Bool = false;

	//Every key has two binds, add your key bind down here and then add your control on options/ControlsSubState.hx and Controls.hx
	public static var keyBinds:Map<String, Array<FlxKey>> = [
		//Key Bind, Name for ControlsSubState
		'note_up'		=> [W, UP],
		'note_left'		=> [A, LEFT],
		'note_down'		=> [S, DOWN],
		'note_right'	=> [D, RIGHT],

		'0_key_0'		=> [SPACE],

		'1_key_0'		=> [D, LEFT],
		'1_key_1'		=> [K, RIGHT],

		'2_key_0'		=> [D, LEFT],
		'2_key_1'		=> [SPACE, UP],
		'2_key_2'		=> [K, RIGHT],

		'4_key_0'		=> [D, LEFT],
		'4_key_1'		=> [F, DOWN],
		'4_key_2'		=> [SPACE],
		'4_key_3'		=> [J, UP],
		'4_key_4'		=> [K, RIGHT],

		'5_key_0'		=> [S],
		'5_key_1'		=> [D],
		'5_key_2'		=> [F],
		'5_key_3'		=> [J],
		'5_key_4'		=> [K],
		'5_key_5'		=> [L],

		'6_key_0'		=> [S],
		'6_key_1'		=> [D],
		'6_key_2'		=> [F],
		'6_key_3'		=> [SPACE],
		'6_key_4'		=> [J],
		'6_key_5'		=> [K],
		'6_key_6'		=> [L],

		'7_key_0'		=> [A],
		'7_key_1'		=> [S],
		'7_key_2'		=> [D],
		'7_key_3'		=> [F],
		'7_key_4'		=> [H],
		'7_key_5'		=> [J],
		'7_key_6'		=> [K],
		'7_key_7'		=> [L],

		'8_key_0'		=> [A],
		'8_key_1'		=> [S],
		'8_key_2'		=> [D],
		'8_key_3'		=> [F],
		'8_key_4'		=> [SPACE],
		'8_key_5'		=> [H],
		'8_key_6'		=> [J],
		'8_key_7'		=> [K],
		'8_key_8'		=> [L],
		
		'ui_up'			=> [W, UP],
		'ui_left'		=> [A, LEFT],
		'ui_down'		=> [S, DOWN],
		'ui_right'		=> [D, RIGHT],
		
		'accept'		=> [SPACE, ENTER],
		'back'			=> [BACKSPACE, ESCAPE],
		'pause'			=> [ENTER, ESCAPE],
		'reset'			=> [R],
		'online_chat'	=> [T],
		'online_emote'	=> [E],
		'online_mic'	=> [M],
		'extra_key_1'	=> [SPACE],
		'extra_key_2'	=> [SHIFT],
		'extra_key_3'	=> [E],
		'extra_key_4'	=> [F],
		
		'volume_mute'	=> [ZERO],
		'volume_up'		=> [NUMPADPLUS, PLUS],
		'volume_down'	=> [NUMPADMINUS, MINUS],
		
		'debug_1'		=> [SEVEN],
		'debug_2'		=> [EIGHT]
	];
	public static var gamepadBinds:Map<String, Array<FlxGamepadInputID>> = [
		'note_up'		=> [DPAD_UP, Y],
		'note_left'		=> [DPAD_LEFT, X],
		'note_down'		=> [DPAD_DOWN, A],
		'note_right'	=> [DPAD_RIGHT, B],

		'0_key_0'		=> [A, DPAD_UP],
		'1_key_0'		=> [DPAD_LEFT, X],
		'1_key_1'		=> [DPAD_RIGHT, B],
		'2_key_0'		=> [DPAD_LEFT, X],
		'2_key_1'		=> [DPAD_UP, Y],
		'2_key_2'		=> [DPAD_RIGHT, B],
		'4_key_0'		=> [DPAD_LEFT, X],
		'4_key_1'		=> [DPAD_DOWN, A],
		'4_key_2'		=> [LEFT_SHOULDER, RIGHT_SHOULDER],
		'4_key_3'		=> [DPAD_UP, Y],
		'4_key_4'		=> [DPAD_RIGHT, B],
		'5_key_0'		=> [DPAD_LEFT],
		'5_key_1'		=> [DPAD_UP],
		'5_key_2'		=> [DPAD_RIGHT],
		'5_key_3'		=> [X],
		'5_key_4'		=> [A],
		'5_key_5'		=> [B],
		'6_key_0'		=> [DPAD_LEFT],
		'6_key_1'		=> [DPAD_UP],
		'6_key_2'		=> [DPAD_RIGHT],
		'6_key_3'		=> [LEFT_SHOULDER, RIGHT_SHOULDER],
		'6_key_4'		=> [X],
		'6_key_5'		=> [A],
		'6_key_6'		=> [B],
		'7_key_0'		=> [DPAD_LEFT],
		'7_key_1'		=> [DPAD_DOWN],
		'7_key_2'		=> [DPAD_UP],
		'7_key_3'		=> [DPAD_RIGHT],
		'7_key_4'		=> [X],
		'7_key_5'		=> [A],
		'7_key_6'		=> [Y],
		'7_key_7'		=> [B],
		'8_key_0'		=> [DPAD_LEFT],
		'8_key_1'		=> [DPAD_DOWN],
		'8_key_2'		=> [DPAD_UP],
		'8_key_3'		=> [DPAD_RIGHT],
		'8_key_4'		=> [LEFT_SHOULDER, RIGHT_SHOULDER],
		'8_key_5'		=> [X],
		'8_key_6'		=> [A],
		'8_key_7'		=> [Y],
		'8_key_8'		=> [B],
		
		'ui_up'			=> [DPAD_UP, LEFT_STICK_DIGITAL_UP],
		'ui_left'		=> [DPAD_LEFT, LEFT_STICK_DIGITAL_LEFT],
		'ui_down'		=> [DPAD_DOWN, LEFT_STICK_DIGITAL_DOWN],
		'ui_right'		=> [DPAD_RIGHT, LEFT_STICK_DIGITAL_RIGHT],
		
		'accept'		=> [A, START],
		'back'			=> [B],
		'pause'			=> [START],
		'reset'			=> [BACK],
		'online_chat'	=> [BACK],
		'online_mic'	=> [NONE],
		'extra_key_1'	=> [LEFT_TRIGGER, LEFT_SHOULDER],
		'extra_key_2'	=> [RIGHT_TRIGGER, RIGHT_SHOULDER],
		'extra_key_3'	=> [LEFT_STICK_CLICK],
		'extra_key_4'	=> [RIGHT_STICK_CLICK]
	];
	public static var defaultKeys:Map<String, Array<FlxKey>> = null;
	public static var defaultButtons:Map<String, Array<FlxGamepadInputID>> = null;

	public static function resetKeys(controller:Null<Bool> = null) //Null = both, False = Keyboard, True = Controller
	{
		if(controller != true)
			for (key in keyBinds.keys())
				if(defaultKeys.exists(key))
					keyBinds.set(key, defaultKeys.get(key).copy());

		if(controller != false)
			for (button in gamepadBinds.keys())
				if(defaultButtons.exists(button))
					gamepadBinds.set(button, defaultButtons.get(button).copy());
	}

	public static function clearInvalidKeys(key:String)
	{
		var keyBind:Array<FlxKey> = keyBinds.get(key);
		var gamepadBind:Array<FlxGamepadInputID> = gamepadBinds.get(key);
		while(keyBind != null && keyBind.contains(NONE)) keyBind.remove(NONE);
		while(gamepadBind != null && gamepadBind.contains(NONE)) gamepadBind.remove(NONE);
	}

	public static function loadDefaultKeys()
	{
		defaultKeys = [for (k => v in keyBinds) k => (v != null ? v.copy() : null)];
		defaultButtons = [for (k => v in gamepadBinds) k => (v != null ? v.copy() : null)];
	}

	public static inline final MAX_EXTRA_KEYS:Int = 8;
	public static final DEFAULT_EXTRA_KEYS:Array<String> = ['Shift', 'Space', 'Ctrl', 'Alt', 'Z', 'X', 'C', 'V'];
	public static inline final MAX_AUX_BUTTONS:Int = 12;

	public static function getDefaultAuxButtons():Array<AuxButtonConfig>
	{
		return getAuxButtonsPreset(0);
	}

	public static function getAuxButtonsPreset(presetIdx:Int):Array<AuxButtonConfig>
	{
		return switch (presetIdx % 4)
		{
			case 1: // Compact Arrows + Enter (5)
				[
					{ key: 'Up',    x: 0.125, y: 0.64, scale: 1.0, alpha: 0.78 },
					{ key: 'Down',  x: 0.125, y: 0.88, scale: 1.0, alpha: 0.78 },
					{ key: 'Left',  x: 0.060, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'Right', x: 0.190, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'Enter', x: 0.915, y: 0.80, scale: 1.05, alpha: 0.82 }
				];
			case 2: // 2 Compact Action Orbs (Enter + Space)
				[
					{ key: 'Space', x: 0.840, y: 0.84, scale: 1.0, alpha: 0.80 },
					{ key: 'Enter', x: 0.930, y: 0.76, scale: 1.0, alpha: 0.82 }
				];
			case 3: // WASD + Space (5)
				[
					{ key: 'W',     x: 0.125, y: 0.64, scale: 1.0, alpha: 0.78 },
					{ key: 'S',     x: 0.125, y: 0.88, scale: 1.0, alpha: 0.78 },
					{ key: 'A',     x: 0.060, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'D',     x: 0.190, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'Space', x: 0.915, y: 0.80, scale: 1.05, alpha: 0.82 }
				];
			default: // Menu Pad (6): compact D-Pad + Enter + Esc
				[
					{ key: 'Up',    x: 0.125, y: 0.64, scale: 1.0, alpha: 0.78 },
					{ key: 'Down',  x: 0.125, y: 0.88, scale: 1.0, alpha: 0.78 },
					{ key: 'Left',  x: 0.060, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'Right', x: 0.190, y: 0.76, scale: 1.0, alpha: 0.78 },
					{ key: 'Esc',   x: 0.835, y: 0.84, scale: 1.0, alpha: 0.80 },
					{ key: 'Enter', x: 0.925, y: 0.76, scale: 1.05, alpha: 0.82 }
				];
		}
	}

	private static function sanitizeAuxEntry(raw:Dynamic):AuxButtonConfig
	{
		if (raw == null) return null;
		var keyRaw:Dynamic = Reflect.field(raw, 'key');
		var key:String = isValidExtraKeyName(keyRaw) ? cast(keyRaw, String) : 'Enter';
		var rx:Dynamic = Reflect.field(raw, 'x');
		var ry:Dynamic = Reflect.field(raw, 'y');
		var rs:Dynamic = Reflect.field(raw, 'scale');
		var ra:Dynamic = Reflect.field(raw, 'alpha');
		var fx:Float = (rx != null && !Math.isNaN(Std.parseFloat(Std.string(rx)))) ? Std.parseFloat(Std.string(rx)) : 0.5;
		var fy:Float = (ry != null && !Math.isNaN(Std.parseFloat(Std.string(ry)))) ? Std.parseFloat(Std.string(ry)) : 0.5;
		var fs:Float = (rs != null && !Math.isNaN(Std.parseFloat(Std.string(rs)))) ? Std.parseFloat(Std.string(rs)) : 1.0;
		var fa:Float = (ra != null && !Math.isNaN(Std.parseFloat(Std.string(ra)))) ? Std.parseFloat(Std.string(ra)) : 0.78;
		return {
			key: key,
			x: Math.max(0.02, Math.min(0.98, fx)),
			y: Math.max(0.04, Math.min(0.96, fy)),
			scale: Math.round(Math.max(0.5, Math.min(1.8, fs)) * 10.0) / 10.0,
			alpha: Math.round(Math.max(0.15, Math.min(1.0, fa)) * 20.0) / 20.0
		};
	}

	public static function getAuxButtons():Array<AuxButtonConfig>
	{
		if (data == null || data.auxButtonsJson == null || data.auxButtonsJson.length == 0)
			return getDefaultAuxButtons();
		try
		{
			var parsed:Dynamic = haxe.Json.parse(data.auxButtonsJson);
			if (Std.isOfType(parsed, Array))
			{
				var arr:Array<Dynamic> = cast parsed;
				var out:Array<AuxButtonConfig> = [];
				for (item in arr)
				{
					if (out.length >= MAX_AUX_BUTTONS) break;
					var clean = sanitizeAuxEntry(item);
					if (clean != null) out.push(clean);
				}
				return out;
			}
		}
		catch (_:Dynamic) {}
		return getDefaultAuxButtons();
	}

	public static function setAuxButtons(list:Array<AuxButtonConfig>)
	{
		if (data == null) return;
		var clean:Array<AuxButtonConfig> = [];
		if (list != null)
		{
			for (item in list)
			{
				if (clean.length >= MAX_AUX_BUTTONS) break;
				var c = sanitizeAuxEntry(item);
				if (c != null) clean.push(c);
			}
		}
		data.auxButtonsJson = haxe.Json.stringify(clean);
	}

	public static function sanitizeAuxButtons():Bool
	{
		var healed = false;
		if (data.auxButtonsMode != 'Gameplay' && data.auxButtonsMode != 'Gameplay + Pause')
		{
			data.auxButtonsMode = 'Gameplay';
			healed = true;
		}
		if (data.auxButtonsJson == null)
		{
			data.auxButtonsJson = '';
			healed = true;
		}
		return healed;
	}

	public static function isValidExtraKeyName(val:Dynamic):Bool
	{
		if (val == null || !Std.isOfType(val, String))
			return false;
		var s:String = cast(val, String);
		if (s.length == 0 || s.length > 8)
			return false;
		if (s.indexOf(':') != -1 || s.indexOf(' ') != -1 || s.indexOf('\n') != -1 || s.indexOf('\r') != -1 || s.indexOf('\t') != -1)
			return false;
		return true;
	}

	public static function sanitizeExtraKeys():Bool
	{
		var healed = false;
		if (data.extraKey < 0 || data.extraKey > MAX_EXTRA_KEYS)
		{
			data.extraKey = Std.int(Math.max(0, Math.min(MAX_EXTRA_KEYS, data.extraKey)));
			healed = true;
		}
		for (i in 0...MAX_EXTRA_KEYS)
		{
			var field = 'extraKeyReturn' + (i + 1);
			var cur:Dynamic = Reflect.field(data, field);
			if (!isValidExtraKeyName(cur))
			{
				Reflect.setField(data, field, DEFAULT_EXTRA_KEYS[i]);
				healed = true;
			}
		}
		return healed;
	}

	static final SHADER_QUALITY_TIERS:Array<String> = ['High', 'Balanced', 'Low', 'Ultra Low', 'Minimum'];
	static var _autoSqActiveTier:Int = -1;
	static var _autoSqEmaDt:Float = 0.0;
	static var _autoSqAccumTime:Float = 0.0;
	static var _autoSqLowTimer:Float = 0.0;
	static var _autoSqHighTimer:Float = 0.0;
	static var _autoSqCooldown:Float = 0.0;
	static var _autoSqSawShader:Bool = false;
	static var _autoSqWasInPlay:Bool = false;
	static var _autoSqBadFrames:Int = 0;
	static var _autoSqTotalFrames:Int = 0;
	static var _autoSqTierFails:Array<Int> = [0, 0, 0, 0, 0];
	static var _autoSqLastUpgradeTier:Int = -1;
	static var _autoSqSinceUpgrade:Float = 0.0;

	static inline function shaderQualityToMaxHeight(q:String):Int
	{
		return switch (q)
		{
			case 'High': 0;
			case 'Low': 480;
			case 'Ultra Low': 360;
			case 'Minimum': 240;
			default: 720;
		};
	}

	static function shaderQualityIndex(q:String):Int
	{
		if (q == null) return 1;
		var idx:Int = SHADER_QUALITY_TIERS.indexOf(q);
		return idx >= 0 ? idx : 1;
	}

	public static function getEffectiveShaderQuality():String
	{
		if (_autoSqActiveTier >= 0 && _autoSqActiveTier < SHADER_QUALITY_TIERS.length)
			return SHADER_QUALITY_TIERS[_autoSqActiveTier];
		return (data != null && data.shaderQuality != null) ? data.shaderQuality : 'Balanced';
	}

	static function resetAutoSqHysteresis()
	{
		_autoSqBadFrames = 0;
		_autoSqTotalFrames = 0;
		_autoSqTierFails = [0, 0, 0, 0, 0];
		_autoSqLastUpgradeTier = -1;
		_autoSqSinceUpgrade = 0.0;
	}

	public static function applyShaderQuality()
	{
		#if lime
		_autoSqActiveTier = -1;
		_autoSqLowTimer = 0.0;
		_autoSqHighTimer = 0.0;
		_autoSqCooldown = 0.8;
		resetAutoSqHysteresis();
		var q:String = (data != null && data.shaderQuality != null) ? data.shaderQuality : 'Balanced';
		var autoStartH:Int = #if android 720 #else 0 #end;
		openfl.display.DisplayObjectRenderer.uliShaderMaxHeight = (data != null && data.autoShaderQuality) ? autoStartH : shaderQualityToMaxHeight(q);
		#end
	}

	public static function resetAutoShaderQuality()
	{
		if (_autoSqActiveTier != -1 || _autoSqWasInPlay)
		{
			_autoSqActiveTier = -1;
			_autoSqEmaDt = 0.0;
			_autoSqAccumTime = 0.0;
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer = 0.0;
			_autoSqCooldown = 0.0;
			_autoSqSawShader = false;
			_autoSqWasInPlay = false;
			resetAutoSqHysteresis();
			#if lime
			openfl.display.DisplayObjectRenderer.uliShaderRenderedThisFrame = false;
			var q:String = (data != null && data.shaderQuality != null) ? data.shaderQuality : 'Balanced';
			var autoStartH:Int = #if android 720 #else 0 #end;
			openfl.display.DisplayObjectRenderer.uliShaderMaxHeight = (data != null && data.autoShaderQuality) ? autoStartH : shaderQualityToMaxHeight(q);
			#end
		}
	}

	static function getEffectiveShaderDisplayHeight():Int
	{
		var h:Int = flixel.FlxG.height;
		#if lime
		if (flixel.FlxG.stage != null && flixel.FlxG.stage.window != null)
		{
			var wh:Int = Std.int(Math.round(flixel.FlxG.stage.window.height * flixel.FlxG.stage.window.scale));
			if (wh > 0) h = wh;
		}
		var cap:Int = openfl.display.DisplayObjectRenderer.uliRenderMaxHeight;
		if (cap > 0 && cap < h) h = cap;
		#end
		return h > 0 ? h : 720;
	}

	public static function updateAutoShaderQuality(rawDt:Float)
	{
		#if lime
		if (data == null || !data.autoShaderQuality || !data.shaders)
		{
			resetAutoShaderQuality();
			return;
		}
		var ps = states.PlayState.instance;
		if (ps == null || ps.subState != null || ps.paused || !(@:privateAccess ps.startedCountdown) || ps.endingSong)
		{
			if (ps == null)
				resetAutoShaderQuality();
			else
			{
				_autoSqLowTimer = 0.0;
				_autoSqHighTimer = 0.0;
				_autoSqBadFrames = 0;
				_autoSqTotalFrames = 0;
			}
			return;
		}
		if (rawDt <= 0.0005 || rawDt > 2.0) return;

		if (!_autoSqWasInPlay)
		{
			_autoSqWasInPlay = true;
			_autoSqActiveTier = #if android 1 #else 0 #end;
			openfl.display.DisplayObjectRenderer.uliShaderMaxHeight = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[_autoSqActiveTier]);
			openfl.display.DisplayObjectRenderer.uliShaderRenderedThisFrame = false;
			_autoSqEmaDt = 0.0;
			_autoSqAccumTime = 0.0;
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer = 0.0;
			_autoSqCooldown = 0.8;
			_autoSqSawShader = false;
			resetAutoSqHysteresis();
		}

		var targetFps:Float = data.unlockFramerate ? 60.0 : Math.min(60.0, Math.max(30.0, data.framerate));
		var targetDt:Float = 1.0 / targetFps;

		// Clamp single-frame GC/load hitches to 80ms so one spike never poisons the EMA and triggers a panic drop.
		var sampleDt:Float = (rawDt > 0.08) ? 0.08 : rawDt;
		var emaAlpha:Float = 1.0 - Math.exp(-sampleDt / 0.16);
		_autoSqEmaDt = (_autoSqEmaDt <= 0.0) ? sampleDt : (_autoSqEmaDt * (1.0 - emaAlpha) + sampleDt * emaAlpha);
		_autoSqTotalFrames++;
		if (rawDt > targetDt / 0.85) _autoSqBadFrames++;

		if (openfl.display.DisplayObjectRenderer.uliShaderRenderedThisFrame)
		{
			_autoSqSawShader = true;
			openfl.display.DisplayObjectRenderer.uliShaderRenderedThisFrame = false;
		}
		_autoSqAccumTime += Math.min(0.25, rawDt);
		if (_autoSqAccumTime < 0.15) return;
		var stepDt:Float = _autoSqAccumTime;
		_autoSqAccumTime = 0.0;
		var sawShader:Bool = _autoSqSawShader;
		_autoSqSawShader = false;
		var badRatio:Float = (_autoSqTotalFrames > 0) ? (_autoSqBadFrames / _autoSqTotalFrames) : 0.0;
		_autoSqBadFrames = 0;
		_autoSqTotalFrames = 0;

		if (_autoSqLastUpgradeTier >= 0) _autoSqSinceUpgrade += stepDt;

		if (_autoSqCooldown > 0.0)
		{
			_autoSqCooldown = Math.max(0.0, _autoSqCooldown - stepDt);
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer = 0.0;
			return;
		}

		if (!sawShader)
		{
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer = 0.0;
			return;
		}

		var ceilingIdx:Int = 0;
		if (_autoSqActiveTier < ceilingIdx)
		{
			_autoSqActiveTier = ceilingIdx;
			openfl.display.DisplayObjectRenderer.uliShaderMaxHeight = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[ceilingIdx]);
		}

		var curIdx:Int = _autoSqActiveTier;
		var maxTier:Int = SHADER_QUALITY_TIERS.length - 1;
		var emaFps:Float = (_autoSqEmaDt > 0.0) ? (1.0 / _autoSqEmaDt) : targetFps;
		var delta:Int = 0;
		var nextCooldown:Float = 0.0;
		var fastDrop:Bool = false;

		if (_autoSqEmaDt > targetDt / 0.58 && badRatio >= 0.55 && curIdx < maxTier)
		{
			// Sustained severe lag (<35 FPS on 60 FPS target, >=55% slow frames): drop up to 2 effective tiers
			_autoSqHighTimer = 0.0;
			_autoSqLowTimer += stepDt;
			if (_autoSqLowTimer >= 0.45)
			{
				delta = 2;
				nextCooldown = 0.85;
				fastDrop = true;
			}
		}
		else if (_autoSqEmaDt > targetDt / 0.85 && badRatio >= 0.40 && curIdx < maxTier)
		{
			// Sustained moderate lag (<51 FPS on 60 FPS target, >=40% slow frames): step down 1 effective tier
			_autoSqHighTimer = 0.0;
			_autoSqLowTimer += stepDt;
			if (_autoSqLowTimer >= 0.80)
			{
				delta = 1;
				nextCooldown = 1.15;
			}
		}
		else if (_autoSqEmaDt <= targetDt / 0.96 && badRatio < 0.08 && curIdx > ceilingIdx)
		{
			// Escalate recovery wait for tiers that recently dropped back down to stop ping-ponging every few seconds.
			var effHUp:Int = getEffectiveShaderDisplayHeight();
			var curCapChk:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[curIdx]);
			var curEffChk:Int = (curCapChk > 0 && curCapChk < effHUp) ? curCapChk : effHUp;
			var targetUpIdx:Int = curIdx - 1;
			while (targetUpIdx > ceilingIdx)
			{
				var uCap:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[targetUpIdx]);
				var uEff:Int = (uCap > 0 && uCap < effHUp) ? uCap : effHUp;
				if (uEff > curEffChk) break;
				targetUpIdx--;
			}
			var fails:Int = _autoSqTierFails[targetUpIdx];
			var reqHold:Float = (fails == 0) ? 4.5 : (fails == 1 ? 10.0 : (fails == 2 ? 20.0 : 40.0));
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer += stepDt;
			if (_autoSqHighTimer >= reqHold)
			{
				delta = -1;
				nextCooldown = 3.5;
			}
		}
		else
		{
			_autoSqLowTimer = 0.0;
			_autoSqHighTimer = Math.max(0.0, _autoSqHighTimer - stepDt * 0.5);
		}

		if (delta != 0)
		{
			var prevQ = SHADER_QUALITY_TIERS[curIdx];
			var effH:Int = getEffectiveShaderDisplayHeight();
			var nextIdx:Int = Std.int(Math.min(maxTier, Math.max(ceilingIdx, curIdx + delta)));

			// Skip redundant no-op tiers whose maxHeight is >= current effective display height (e.g. Balanced 720p on a 720p window).
			if (delta > 0)
			{
				var curCap:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[curIdx]);
				var curEffH:Int = (curCap > 0 && curCap < effH) ? curCap : effH;
				while (nextIdx < maxTier)
				{
					var nCap:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[nextIdx]);
					var nEffH:Int = (nCap > 0 && nCap < effH) ? nCap : effH;
					if (nEffH < curEffH) break;
					nextIdx++;
				}
				if (_autoSqLastUpgradeTier == curIdx && _autoSqSinceUpgrade <= 6.0 && _autoSqTierFails[curIdx] < 3)
					_autoSqTierFails[curIdx]++;
				_autoSqLastUpgradeTier = -1;
				_autoSqSinceUpgrade = 0.0;
			}
			else
			{
				var curCapUp:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[curIdx]);
				var curEffUp:Int = (curCapUp > 0 && curCapUp < effH) ? curCapUp : effH;
				while (nextIdx > ceilingIdx)
				{
					var nCapUp:Int = shaderQualityToMaxHeight(SHADER_QUALITY_TIERS[nextIdx]);
					var nEffUp:Int = (nCapUp > 0 && nCapUp < effH) ? nCapUp : effH;
					if (nEffUp > curEffUp) break;
					nextIdx--;
				}
				_autoSqLastUpgradeTier = nextIdx;
				_autoSqSinceUpgrade = 0.0;
			}

			if (nextIdx != curIdx)
			{
				_autoSqActiveTier = nextIdx;
				_autoSqLowTimer = 0.0;
				_autoSqHighTimer = 0.0;
				_autoSqCooldown = nextCooldown;
				var nextQ = SHADER_QUALITY_TIERS[nextIdx];
				openfl.display.DisplayObjectRenderer.uliShaderMaxHeight = shaderQualityToMaxHeight(nextQ);
				var tag = fastDrop ? 'fast fps=' : 'fps=';
				backend.DebugTrace.code('GFX:AUTO_SQ', '$prevQ -> $nextQ ($tag${Math.round(emaFps)} dt=${Math.round(_autoSqEmaDt * 1000)}ms bad=${Math.round(badRatio * 100)}% target=${Math.round(targetFps)})');
			}
		}
		#end
	}

	public static function applyRenderQuality()
	{
		#if lime
		var rq:String = (data != null && data.renderQuality != null) ? data.renderQuality : #if android 'HD+ (900p)' #else 'Native' #end;
		openfl.display.DisplayObjectRenderer.uliRenderMaxHeight = switch (rq)
		{
			case 'HD+ (900p)': 900;
			case 'HD (720p)': 720;
			case 'Performance (540p)': 540;
			case 'Low (480p)': 480;
			case 'Potato (360p)': 360;
			default: 0;
		};
		#end
	}

	#if sys
	static function getPrefsBackupPath():String
	{
		try
		{
			var saveRel:String = CoolUtil.getSavePath();
			var baseDir:String = lime.system.System.applicationStorageDirectory;
			if (baseDir == null || baseDir.length == 0) return null;
			#if (android || ios)
			return haxe.io.Path.normalize(baseDir + '/' + saveRel) + '/uli_prefs_backup.json';
			#else
			return haxe.io.Path.normalize(baseDir + '/../../../' + saveRel) + '/uli_prefs_backup.json';
			#end
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static function isValidPrefsJson(raw:String):Bool
	{
		if (raw == null || raw.length < 2) return false;
		var t = StringTools.trim(raw);
		return StringTools.startsWith(t, '{') && StringTools.endsWith(t, '}');
	}

	static function writeJsonPrefsBackup()
	{
		try
		{
			var backupPath:String = getPrefsBackupPath();
			if (backupPath == null) return;

			var prefsObj:Dynamic = {};
			for (key in Reflect.fields(data))
			{
				if (key == 'gameplaySettings') continue;
				if (key == 'shaders' && online.OnlineManager.hasMatchShadersOverride())
					Reflect.setField(prefsObj, key, online.OnlineManager.getSavedShadersPref());
				else
					Reflect.setField(prefsObj, key, Reflect.field(data, key));
			}

			var gpObj:Dynamic = {};
			if (data.gameplaySettings != null)
			{
				for (k => v in data.gameplaySettings)
					Reflect.setField(gpObj, k, v);
			}

			var kbObj:Dynamic = {};
			for (k => arr in keyBinds)
			{
				if (arr == null) continue;
				var ints:Array<Int> = [];
				for (code in arr) ints.push(cast code);
				Reflect.setField(kbObj, k, ints);
			}

			var padObj:Dynamic = {};
			for (k => arr in gamepadBinds)
			{
				if (arr == null) continue;
				var ints:Array<Int> = [];
				for (code in arr) ints.push(cast code);
				Reflect.setField(padObj, k, ints);
			}

			var payload:Dynamic = {
				version: 1,
				prefs: prefsObj,
				gameplaySettings: gpObj,
				keyboard: kbObj,
				gamepad: padObj,
				volume: FlxG.sound != null ? FlxG.sound.volume : 1.0,
				mute: FlxG.sound != null ? FlxG.sound.muted : false
			};

			var encoded = haxe.Json.stringify(payload);
			SaveAtomicIO.writeAtomicWithBackup(backupPath, encoded, isValidPrefsJson);
		}
		catch (e:Dynamic)
		{
			trace('[ClientPrefs] writeJsonPrefsBackup failed: $e');
		}
	}

	static function tryRestoreFromJsonBackup(restoreControlsToo:Bool):Bool
	{
		try
		{
			var backupPath:String = getPrefsBackupPath();
			if (backupPath == null) return false;

			var parsed:Dynamic = SaveAtomicIO.readBestValid(backupPath, function(raw:String):Dynamic
			{
				var obj:Dynamic = haxe.Json.parse(raw);
				return (obj != null && obj.prefs != null && Reflect.isObject(obj.prefs)) ? obj : null;
			}, isValidPrefsJson);
			if (parsed == null) return false;

			var prefsObj:Dynamic = parsed.prefs;
			for (key in Reflect.fields(data))
			{
				if (key == 'gameplaySettings') continue;
				if (Reflect.hasField(prefsObj, key))
				{
					var v:Dynamic = Reflect.field(prefsObj, key);
					Reflect.setField(data, key, v);
					if (FlxG.save != null && FlxG.save.data != null)
						Reflect.setField(FlxG.save.data, key, v);
				}
			}

			if (parsed.gameplaySettings != null && Reflect.isObject(parsed.gameplaySettings))
			{
				for (k in Reflect.fields(parsed.gameplaySettings))
					data.gameplaySettings.set(k, Reflect.field(parsed.gameplaySettings, k));
				if (FlxG.save != null && FlxG.save.data != null)
					FlxG.save.data.gameplaySettings = data.gameplaySettings;
			}

			if (FlxG.save != null && FlxG.save.data != null)
			{
				if (parsed.volume != null) FlxG.save.data.volume = parsed.volume;
				if (parsed.mute != null) FlxG.save.data.mute = parsed.mute;
				FlxG.save.data._v251CompatDefaultsApplied = true;
			}

			if (restoreControlsToo)
			{
				if (parsed.keyboard != null && Reflect.isObject(parsed.keyboard))
				{
					for (k in Reflect.fields(parsed.keyboard))
					{
						if (!keyBinds.exists(k)) continue;
						var rawArr:Dynamic = Reflect.field(parsed.keyboard, k);
						if (Std.isOfType(rawArr, Array))
						{
							var arr:Array<Dynamic> = cast rawArr;
							var keys:Array<FlxKey> = [];
							for (item in arr) keys.push(cast Std.int(item));
							keyBinds.set(k, keys);
						}
					}
				}
				if (parsed.gamepad != null && Reflect.isObject(parsed.gamepad))
				{
					for (k in Reflect.fields(parsed.gamepad))
					{
						if (!gamepadBinds.exists(k)) continue;
						var rawArr:Dynamic = Reflect.field(parsed.gamepad, k);
						if (Std.isOfType(rawArr, Array))
						{
							var arr:Array<Dynamic> = cast rawArr;
							var keys:Array<FlxGamepadInputID> = [];
							for (item in arr) keys.push(cast Std.int(item));
							gamepadBinds.set(k, keys);
						}
					}
				}
			}

			trace('[ClientPrefs] Recovered user preferences & session from uli_prefs_backup.json');
			return true;
		}
		catch (e:Dynamic)
		{
			trace('[ClientPrefs] tryRestoreFromJsonBackup failed: $e');
			return false;
		}
	}
	#end

	public static function saveSettings() {
		// guard against overwriting disk with default values before loadPrefs has completed
		if (!prefsLoaded)
		{
			trace('[ClientPrefs] Ignored saveSettings() call before loadPrefs()');
			return;
		}

		sanitizeExtraKeys();
		sanitizeAuxButtons();
		applyShaderQuality();
		applyRenderQuality();
		for (key in Reflect.fields(data))
		{
			if (key == 'shaders' && online.OnlineManager.hasMatchShadersOverride())
				Reflect.setField(FlxG.save.data, key, online.OnlineManager.getSavedShadersPref());
			else
				Reflect.setField(FlxG.save.data, key, Reflect.field(data, key));
		}

		#if ACHIEVEMENTS_ALLOWED Achievements.save(); #end
		FlxG.save.flush();

		//Placing this in a separate save so that it can be manually deleted without removing your Score and stuff
		var save = new FlxSave();
		save.bind('controls_v3', CoolUtil.getSavePath());
		save.data.keyboard = keyBinds;
		save.data.gamepad = gamepadBinds;
		save.flush();
		#if sys
		writeJsonPrefsBackup();
		#end
		FlxG.log.add("Settings saved!");
	}

	public static function loadPrefs() {
		#if ACHIEVEMENTS_ALLOWED Achievements.load(); #end

		var restoredFromJson = false;
		#if sys
		var saveLooksEmpty:Bool = (FlxG.save == null || FlxG.save.data == null)
			|| (!Reflect.hasField(FlxG.save.data, 'flashing')
				&& FlxG.save.data._v251CompatDefaultsApplied != true
				&& !Reflect.hasField(FlxG.save.data, 'languagePromptSeenV273')
				&& !Reflect.hasField(FlxG.save.data, 'onlineAuthToken'));
		if (saveLooksEmpty)
		{
			restoredFromJson = tryRestoreFromJsonBackup(false);
		}
		#end

		if (!restoredFromJson)
		{
			for (key in Reflect.fields(data))
				if (key != 'gameplaySettings' && Reflect.hasField(FlxG.save.data, key))
					Reflect.setField(data, key, Reflect.field(FlxG.save.data, key));
		}
		data.miuixTheme = true; // modern UI is always enabled in v3.0+
		data.loadingScreen = true; // Uli Engine async loading screen is permanently enabled in v4.0.3+

		// on Android devices, default GPU texture caching ON unless the user explicitly changed it
		// cuts large spritesheet RAM in half (keeping small UI/icon/note textures CPU-readable via Paths.hx)!
		#if android
		if (!Reflect.hasField(FlxG.save.data, 'cacheOnGPU'))
			data.cacheOnGPU = true;
		#end
		applyShaderQuality();
		applyRenderQuality();

		// One-time v2.5.1 migration: enable V-Slice Restart, V-Slice Mod Compatibility, and Codename Mod
		// Compatibility by default (still respects any future manual opt-out in Options -> Gameplay).
		if (FlxG.save.data._v251CompatDefaultsApplied != true)
		{
			data.vsliceRestartSong = true;
			data.vsliceModsCompatible = true;
			data.codenameModsCompatible = true;
			FlxG.save.data.vsliceRestartSong = true;
			FlxG.save.data.vsliceModsCompatible = true;
			FlxG.save.data.codenameModsCompatible = true;
			FlxG.save.data._v251CompatDefaultsApplied = true;
			FlxG.save.flush();
		}

		// one-time v5.1.1 migration: default disable Note RGB & colorless notes ON
		if (FlxG.save.data._v511NoteColorDefaultsApplied != true)
		{
			data.disableNoteRGB = true;
			data.disableNoteRGBPixel = true;
			data.colorlessNotes = true;
			FlxG.save.data.disableNoteRGB = true;
			FlxG.save.data.disableNoteRGBPixel = true;
			FlxG.save.data.colorlessNotes = true;
			FlxG.save.data._v511NoteColorDefaultsApplied = true;
			FlxG.save.flush();
		}

		// Unify Solo & Online Character Studio equipped skin + favorites backup
		if ((data.onlineSkin == null || data.onlineSkin.trim().length == 0) && data.soloSkin != null && data.soloSkin.trim().length > 0)
			data.onlineSkin = data.soloSkin.trim();
		data.soloSkin = (data.onlineSkin != null) ? data.onlineSkin.trim() : '';
		if (data.onlineFavoriteSkins == null) data.onlineFavoriteSkins = [];
		if (data.onlineFavoriteSkins.length == 0 && FlxG.save != null && FlxG.save.data != null)
		{
			var legacyFavs:Dynamic = Reflect.field(FlxG.save.data, 'onlineFavoriteSkins');
			if (Std.isOfType(legacyFavs, Array))
			{
				for (fv in (cast legacyFavs : Array<Dynamic>))
				{
					var fk:String = (fv != null) ? Std.string(fv).trim().toLowerCase() : '';
					if (fk.length > 0 && !data.onlineFavoriteSkins.contains(fk))
						data.onlineFavoriteSkins.push(fk);
				}
			}
		}

		// V-Slice Mod Compatibility and Codename Mod Compatibility are permanently enabled
		data.vsliceModsCompatible = true;
		data.codenameModsCompatible = true;

		if (sanitizeExtraKeys())
		{
			FlxG.save.data.extraKey = data.extraKey;
			for (i in 0...MAX_EXTRA_KEYS)
			{
				var field = 'extraKeyReturn' + (i + 1);
				Reflect.setField(FlxG.save.data, field, Reflect.field(data, field));
			}
			FlxG.save.flush();
		}
		sanitizeAuxButtons();
		
		if(Main.fpsVar != null)
		{
			Main.fpsVar.visible = data.showFPS;
			Main.fpsVar.refreshMode();
		}

		#if (!html5 && !switch)
		FlxG.autoPause = ClientPrefs.data.autoPause;

		if(FlxG.save.data.framerate == null) {
			var refreshRate:Int = FlxG.stage.application.window.displayMode.refreshRate;
			data.framerate = Std.int(FlxMath.bound(refreshRate, 60, 240));
		}
		#end

		applyFramerate();

		if(FlxG.save.data.gameplaySettings != null)
		{
			try
			{
				var savedMap:Map<String, Dynamic> = FlxG.save.data.gameplaySettings;
				for (name => value in savedMap)
					data.gameplaySettings.set(name, value);
			}
			catch (_:Dynamic) {}
		}
		
		// flixel automatically saves your volume!
		if(FlxG.save.data.volume != null)
			FlxG.sound.volume = FlxG.save.data.volume;
		if (FlxG.save.data.mute != null)
			FlxG.sound.muted = FlxG.save.data.mute;

		#if DISCORD_ALLOWED DiscordClient.check(); #end

		// controls on a separate save file
		var save = new FlxSave();
		save.bind('controls_v3', CoolUtil.getSavePath());
		var controlsEmpty = true;
		if(save != null)
		{
			if(save.data.keyboard != null)
			{
				controlsEmpty = false;
				try
				{
					var loadedControls:Map<String, Array<FlxKey>> = save.data.keyboard;
					for (control => keys in loadedControls)
						if(keyBinds.exists(control) && keys != null) keyBinds.set(control, keys);

					if (migrateLegacyMultikeyBinds())
					{
						save.data.keyboard = keyBinds;
						save.flush();
					}
				}
				catch (_:Dynamic) {}
			}
			if(save.data.gamepad != null)
			{
				controlsEmpty = false;
				try
				{
					var loadedControls:Map<String, Array<FlxGamepadInputID>> = save.data.gamepad;
					for (control => keys in loadedControls)
						if(gamepadBinds.exists(control) && keys != null) gamepadBinds.set(control, keys);
				}
				catch (_:Dynamic) {}
			}
			#if sys
			if (controlsEmpty && tryRestoreFromJsonBackup(true))
			{
				save.data.keyboard = keyBinds;
				save.data.gamepad = gamepadBinds;
				save.flush();
			}
			#end
			reloadVolumeKeys();
		}

		prefsLoaded = true;

		#if sys
		if (restoredFromJson)
		{
			// Re-persist recovered prefs back into funkin.sol immediately
			FlxG.save.flush();
		}
		else
		{
			// seed initial JSON backup on first boot after upgrading for existing users
			var bp = getPrefsBackupPath();
			if (bp != null && !sys.FileSystem.exists(bp) && (Reflect.hasField(FlxG.save.data, 'flashing') || Reflect.hasField(FlxG.save.data, 'onlineAuthToken')))
			{
				writeJsonPrefsBackup();
			}
		}
		#end
	}

	static function matchesLegacySingleBindLayout(actions:Array<String>, expected:Array<FlxKey>):Bool
	{
		for (i in 0...actions.length)
		{
			var cur:Array<FlxKey> = keyBinds.get(actions[i]);
			if (cur == null) return false;
			var found:FlxKey = NONE;
			var count = 0;
			for (k in cur)
			{
				if (k != NONE)
				{
					found = k;
					count++;
				}
			}
			if (count != 1 || found != expected[i]) return false;
		}
		return true;
	}

	static function migrateLegacyMultikeyBinds():Bool
	{
		var changed = false;
		var k8Actions:Array<String> = ['7_key_0', '7_key_1', '7_key_2', '7_key_3', '7_key_4', '7_key_5', '7_key_6', '7_key_7'];
		if (matchesLegacySingleBindLayout(k8Actions, [A, S, D, F, J, K, L, SEMICOLON]))
		{
			var next8:Array<FlxKey> = [A, S, D, F, H, J, K, L];
			for (i in 0...k8Actions.length) keyBinds.set(k8Actions[i], [next8[i]]);
			changed = true;
		}
		var k9Actions:Array<String> = ['8_key_0', '8_key_1', '8_key_2', '8_key_3', '8_key_4', '8_key_5', '8_key_6', '8_key_7', '8_key_8'];
		if (matchesLegacySingleBindLayout(k9Actions, [A, S, D, F, SPACE, J, K, L, SEMICOLON]))
		{
			var next9:Array<FlxKey> = [A, S, D, F, SPACE, H, J, K, L];
			for (i in 0...k9Actions.length) keyBinds.set(k9Actions[i], [next9[i]]);
			changed = true;
		}
		return changed;
	}

	public static function isCurrentSongMod():Bool
	{
		if (online.OnlineManager.isInMatch() && online.OnlineManager.room != null)
		{
			var r = online.OnlineManager.room;
			if (r.isBaseSong == true) return false;
			var mf:String = (r.modFolder != null) ? r.modFolder.trim().toLowerCase() : '';
			return mf.length > 0 && mf != 'juego original' && mf != '__base_game__';
		}
		#if MODS_ALLOWED
		var cur:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory.trim().toLowerCase() : '';
		return cur.length > 0 && cur != 'juego original' && cur != '__base_game__';
		#else
		return false;
		#end
	}

	inline public static function isNoteRGBDisabled(?isPixel:Null<Bool> = null):Bool
	{
		var pixel:Bool = (isPixel != null) ? isPixel : states.PlayState.isPixelStage;
		return online.OnlineManager.getEffectiveDisableNoteRGB(pixel);
	}

	inline public static function isSplashRGBDisabled(?inMenuPreview:Bool = false):Bool
	{
		return online.OnlineManager.getEffectiveDisableSplashRGB(inMenuPreview);
	}

	public static function makeFavoriteSongKey(folder:String, songName:String):String
	{
		var cleanFolder:String = (folder != null) ? folder.trim().toLowerCase() : '';
		var slug:String = (songName != null) ? Paths.formatToSongPath(songName) : '';
		return cleanFolder + '::' + slug;
	}

	public static function isSongFavorited(folder:String, songName:String):Bool
	{
		if (data == null || data.favoriteSongs == null || songName == null || songName.trim().length == 0)
			return false;
		var key:String = makeFavoriteSongKey(folder, songName);
		return data.favoriteSongs.indexOf(key) >= 0;
	}

	public static function toggleFavoriteSong(folder:String, songName:String):Bool
	{
		if (data == null || songName == null || songName.trim().length == 0)
			return false;
		if (data.favoriteSongs == null)
			data.favoriteSongs = [];
		var key:String = makeFavoriteSongKey(folder, songName);
		var idx:Int = data.favoriteSongs.indexOf(key);
		var nowFav = false;
		if (idx >= 0)
		{
			data.favoriteSongs.splice(idx, 1);
			nowFav = false;
		}
		else
		{
			data.favoriteSongs.push(key);
			nowFav = true;
		}
		saveSettings();
		return nowFav;
	}

	inline public static function getGameplaySetting(name:String, defaultValue:Dynamic = null, ?customDefaultValue:Bool = false):Dynamic
	{
		if(!customDefaultValue) defaultValue = defaultData.gameplaySettings.get(name);
		return /*PlayState.isStoryMode ? defaultValue : */ (data.gameplaySettings.exists(name) ? data.gameplaySettings.get(name) : defaultValue);
	}

	public static function applyFramerate()
	{
		if (data == null) return;
		var targetFps:Int = data.unlockFramerate ? 1000 : Std.int(Math.max(30, data.framerate));
		if (targetFps > FlxG.drawFramerate)
		{
			FlxG.updateFramerate = targetFps;
			FlxG.drawFramerate = targetFps;
		}
		else
		{
			FlxG.drawFramerate = targetFps;
			FlxG.updateFramerate = targetFps;
		}
		if (FlxG.stage != null)
		{
			var stageTarget:Float = data.unlockFramerate ? 1000.0 : targetFps;
			if (FlxG.stage.frameRate != stageTarget)
				FlxG.stage.frameRate = stageTarget;
		}
	}

	public static function reloadVolumeKeys()
	{
		TitleState.muteKeys = keyBinds.get('volume_mute').copy();
		TitleState.volumeDownKeys = keyBinds.get('volume_down').copy();
		TitleState.volumeUpKeys = keyBinds.get('volume_up').copy();
		// on non-US keyboards, '+' sends Lime KeyCode.PLUS (43) and '-' sends KeyCode.MINUS (45)
		if (TitleState.volumeUpKeys.contains(PLUS) && !TitleState.volumeUpKeys.contains(cast 43))
			TitleState.volumeUpKeys.push(cast 43);
		if (TitleState.volumeDownKeys.contains(MINUS) && !TitleState.volumeDownKeys.contains(cast 45))
			TitleState.volumeDownKeys.push(cast 45);
		toggleVolumeKeys(true);
	}
	public static function toggleVolumeKeys(?turnOn:Bool = true)
	{
		var emptyArray = [];
		var allow = turnOn && !backend.ui.PsychUIInputText.isSuppressingVolumeKeys();
		FlxG.sound.muteKeys = allow ? TitleState.muteKeys : emptyArray;
		FlxG.sound.volumeDownKeys = allow ? TitleState.volumeDownKeys : emptyArray;
		FlxG.sound.volumeUpKeys = allow ? TitleState.volumeUpKeys : emptyArray;
	}
}
