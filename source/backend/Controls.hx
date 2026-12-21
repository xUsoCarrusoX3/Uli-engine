package backend;

import flixel.input.gamepad.FlxGamepadButton;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.input.gamepad.mappings.FlxGamepadMapping;
import flixel.input.keyboard.FlxKey;

class Controls
{
	//Keeping same use cases on stuff for it to be easier to understand/use
	//I'd have removed it but this makes it a lot less annoying to use in my opinion

	//You do NOT have to create these variables/getters for adding new keys,
	//but you will instead have to use:
	//   controls.justPressed("ui_up")   instead of   controls.UI_UP

	//Dumb but easily usable code, or Smart but complicated? Your choice.
	//Also idk how to use macros they're weird as fuck lol

	// Pressed buttons (directions)
	public var UI_UP_P(get, never):Bool;
	public var UI_DOWN_P(get, never):Bool;
	public var UI_LEFT_P(get, never):Bool;
	public var UI_RIGHT_P(get, never):Bool;
	public var NOTE_UP_P(get, never):Bool;
	public var NOTE_DOWN_P(get, never):Bool;
	public var NOTE_LEFT_P(get, never):Bool;
	public var NOTE_RIGHT_P(get, never):Bool;
	private function get_UI_UP_P() return justPressed('ui_up');
	private function get_UI_DOWN_P() return justPressed('ui_down');
	private function get_UI_LEFT_P() return justPressed('ui_left');
	private function get_UI_RIGHT_P() return justPressed('ui_right');
	private function get_NOTE_UP_P() return justPressed('note_up');
	private function get_NOTE_DOWN_P() return justPressed('note_down');
	private function get_NOTE_LEFT_P() return justPressed('note_left');
	private function get_NOTE_RIGHT_P() return justPressed('note_right');

	// Held buttons (directions)
	public var UI_UP(get, never):Bool;
	public var UI_DOWN(get, never):Bool;
	public var UI_LEFT(get, never):Bool;
	public var UI_RIGHT(get, never):Bool;
	public var NOTE_UP(get, never):Bool;
	public var NOTE_DOWN(get, never):Bool;
	public var NOTE_LEFT(get, never):Bool;
	public var NOTE_RIGHT(get, never):Bool;
	private function get_UI_UP() return pressed('ui_up');
	private function get_UI_DOWN() return pressed('ui_down');
	private function get_UI_LEFT() return pressed('ui_left');
	private function get_UI_RIGHT() return pressed('ui_right');
	private function get_NOTE_UP() return pressed('note_up');
	private function get_NOTE_DOWN() return pressed('note_down');
	private function get_NOTE_LEFT() return pressed('note_left');
	private function get_NOTE_RIGHT() return pressed('note_right');

	// Released buttons (directions)
	public var UI_UP_R(get, never):Bool;
	public var UI_DOWN_R(get, never):Bool;
	public var UI_LEFT_R(get, never):Bool;
	public var UI_RIGHT_R(get, never):Bool;
	public var NOTE_UP_R(get, never):Bool;
	public var NOTE_DOWN_R(get, never):Bool;
	public var NOTE_LEFT_R(get, never):Bool;
	public var NOTE_RIGHT_R(get, never):Bool;
	private function get_UI_UP_R() return justReleased('ui_up');
	private function get_UI_DOWN_R() return justReleased('ui_down');
	private function get_UI_LEFT_R() return justReleased('ui_left');
	private function get_UI_RIGHT_R() return justReleased('ui_right');
	private function get_NOTE_UP_R() return justReleased('note_up');
	private function get_NOTE_DOWN_R() return justReleased('note_down');
	private function get_NOTE_LEFT_R() return justReleased('note_left');
	private function get_NOTE_RIGHT_R() return justReleased('note_right');

// Pressed buttons (others)
	public var ACCEPT(get, never):Bool;
	public var BACK(get, never):Bool;
	public var PAUSE(get, never):Bool;
	public var RESET(get, never):Bool;
	public var ONLINE_CHAT_P(get, never):Bool;
	public var ONLINE_EMOTE_P(get, never):Bool;
	public var ONLINE_EMOTE(get, never):Bool;
	public var ONLINE_MIC_P(get, never):Bool;
	private function get_ACCEPT() return justPressed('accept');
	private function get_BACK() return justPressed('back');
	private function get_PAUSE() return justPressed('pause');
	private function get_RESET() return justPressed('reset');
	private function get_ONLINE_CHAT_P() return justPressed('online_chat');
	private function get_ONLINE_EMOTE_P() return justPressed('online_emote');
	private function get_ONLINE_EMOTE() return pressed('online_emote');
	private function get_ONLINE_MIC_P() return justPressed('online_mic');

	public function getOnlineChatKeyLabel():String
	{
		var keys:Array<FlxKey> = (keyboardBinds != null) ? keyboardBinds.get('online_chat') : null;
		if (keys == null && ClientPrefs.keyBinds != null)
			keys = ClientPrefs.keyBinds.get('online_chat');
		if (keys != null)
		{
			for (k in keys)
			{
				if (k != NONE)
					return InputFormatter.getKeyName(k).toUpperCase();
			}
		}
		return 'T';
	}

	public function getOnlineEmoteKeyLabel():String
	{
		var keys:Array<FlxKey> = (keyboardBinds != null) ? keyboardBinds.get('online_emote') : null;
		if (keys == null && ClientPrefs.keyBinds != null)
			keys = ClientPrefs.keyBinds.get('online_emote');
		if (keys != null)
		{
			for (k in keys)
			{
				if (k != NONE)
					return InputFormatter.getKeyName(k).toUpperCase();
			}
		}
		return 'E';
	}

	public function getOnlineMicKeyLabel():String
	{
		var keys:Array<FlxKey> = (keyboardBinds != null) ? keyboardBinds.get('online_mic') : null;
		if (keys == null && ClientPrefs.keyBinds != null)
			keys = ClientPrefs.keyBinds.get('online_mic');
		if (keys != null)
		{
			for (k in keys)
			{
				if (k != NONE)
					return InputFormatter.getKeyName(k).toUpperCase();
			}
		}
		return 'M';
	}

	//Gamepad & Keyboard stuff
	public static var backSuppressedUntil:Float = 0;

	public static function suppressBack(seconds:Float = 0.28)
	{
		var until:Float = haxe.Timer.stamp() + seconds;
		if (until > backSuppressedUntil)
			backSuppressedUntil = until;
		#if android
		try { FlxG.android.reset(); } catch (_:Dynamic) {}
		#end
	}

	public static inline function isBackSuppressed():Bool
		return haxe.Timer.stamp() < backSuppressedUntil;

	public var keyboardBinds:Map<String, Array<FlxKey>>;
	public var gamepadBinds:Map<String, Array<FlxGamepadInputID>>;
	public function justPressed(key:String)
	{
		if ((key == 'back' || key == 'pause') && isBackSuppressed())
			return false;
		var kbKeys:Array<FlxKey> = (keyboardBinds != null && key != null) ? keyboardBinds[key] : null;
		var result:Bool = (kbKeys != null && FlxG.keys.anyJustPressed(kbKeys) == true);
		if(result) controllerMode = false;

		var padKeys:Array<FlxGamepadInputID> = (gamepadBinds != null && key != null) ? gamepadBinds[key] : null;
		var padHit:Bool = (padKeys != null && _myGamepadJustPressed(padKeys) == true);
		#if android
		// prevent Android bluetooth controllers whose B button also fires OS KEYCODE_BACK from double-exiting two menus
		if (padHit && key == 'back')
			suppressBack(0.14);
		#end
		return result || padHit #if mobile || _mobileJustPressed(key) #end;
	}

	public function pressed(key:String)
	{
		var kbKeys:Array<FlxKey> = (keyboardBinds != null && key != null) ? keyboardBinds[key] : null;
		var result:Bool = (kbKeys != null && FlxG.keys.anyPressed(kbKeys) == true);
		if(result) controllerMode = false;

		var padKeys:Array<FlxGamepadInputID> = (gamepadBinds != null && key != null) ? gamepadBinds[key] : null;
		return result || (padKeys != null && _myGamepadPressed(padKeys) == true) #if mobile || _mobilePressed(key) #end;
	}

	public function justReleased(key:String)
	{
		var kbKeys:Array<FlxKey> = (keyboardBinds != null && key != null) ? keyboardBinds[key] : null;
		var result:Bool = (kbKeys != null && FlxG.keys.anyJustReleased(kbKeys) == true);
		if(result) controllerMode = false;

		var padKeys:Array<FlxGamepadInputID> = (gamepadBinds != null && key != null) ? gamepadBinds[key] : null;
		return result || (padKeys != null && _myGamepadJustReleased(padKeys) == true) #if mobile || _mobileJustReleased(key) #end;
	}

	#if mobile
	private function _mobileJustPressed(key:String):Bool
	{
		if ((key == 'back' || key == 'pause') && isBackSuppressed())
			return false;
		#if android
		if ((key == 'back' || key == 'pause') && FlxG.android.justPressed.BACK)
			return true;
		#end
		if (mobile.TouchHitbox.current != null && (mobile.TouchHitbox.current.isJustPressed(key) || mobile.TouchHitbox.checkExtraKey(key, 0)))
			return true;
		if (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustPressed(key))
			return true;
		return false;
	}

	private function _mobilePressed(key:String):Bool
	{
		#if android
		if ((key == 'back' || key == 'pause') && FlxG.android.pressed.BACK)
			return true;
		#end
		if (mobile.TouchHitbox.current != null && (mobile.TouchHitbox.current.isPressed(key) || mobile.TouchHitbox.checkExtraKey(key, 1)))
			return true;
		if (mobile.TouchPad.current != null && mobile.TouchPad.current.isPressed(key))
			return true;
		return false;
	}

	private function _mobileJustReleased(key:String):Bool
	{
		if ((key == 'back' || key == 'pause') && isBackSuppressed())
			return false;
		#if android
		if ((key == 'back' || key == 'pause') && FlxG.android.justReleased.BACK)
			return true;
		#end
		if (mobile.TouchHitbox.current != null && (mobile.TouchHitbox.current.isJustReleased(key) || mobile.TouchHitbox.checkExtraKey(key, 2)))
			return true;
		if (mobile.TouchPad.current != null && mobile.TouchPad.current.isJustReleased(key))
			return true;
		return false;
	}
	#end

	public var controllerMode:Bool = false;

	// analog L2/R2 trigger edge tracking
	private var _prevLeftTrigger:Bool = false;
	private var _curLeftTrigger:Bool = false;
	private var _prevRightTrigger:Bool = false;
	private var _curRightTrigger:Bool = false;
	private var _padInjectedExtraKeys:Map<Int, Bool> = new Map();
	private var _signalsBound:Bool = false;

	private static inline final TRIGGER_THRESHOLD:Float = 0.35;

	public function isAnalogTriggerJustPressed(id:FlxGamepadInputID):Bool
	{
		return switch (id)
		{
			case LEFT_TRIGGER: (_curLeftTrigger && !_prevLeftTrigger);
			case RIGHT_TRIGGER: (_curRightTrigger && !_prevRightTrigger);
			default: false;
		};
	}

	public function checkGamepadButton(key:FlxGamepadInputID, mode:Int):Bool
	{
		if (key == NONE || FlxG.gamepads == null) return false;
		if (key == LEFT_TRIGGER)
		{
			return switch (mode)
			{
				case 0: FlxG.gamepads.anyJustPressed(LEFT_TRIGGER) || (_curLeftTrigger && !_prevLeftTrigger);
				case 1: FlxG.gamepads.anyPressed(LEFT_TRIGGER) || _curLeftTrigger;
				case 2: FlxG.gamepads.anyJustReleased(LEFT_TRIGGER) || (!_curLeftTrigger && _prevLeftTrigger);
				default: false;
			};
		}
		if (key == RIGHT_TRIGGER)
		{
			return switch (mode)
			{
				case 0: FlxG.gamepads.anyJustPressed(RIGHT_TRIGGER) || (_curRightTrigger && !_prevRightTrigger);
				case 1: FlxG.gamepads.anyPressed(RIGHT_TRIGGER) || _curRightTrigger;
				case 2: FlxG.gamepads.anyJustReleased(RIGHT_TRIGGER) || (!_curRightTrigger && _prevRightTrigger);
				default: false;
			};
		}
		return switch (mode)
		{
			case 0: FlxG.gamepads.anyJustPressed(key) == true;
			case 1: FlxG.gamepads.anyPressed(key) == true;
			case 2: FlxG.gamepads.anyJustReleased(key) == true;
			default: false;
		};
	}

	@:access(flixel.input.FlxKeyManager)
	private function onPreUpdateGamepad()
	{
		// switch back to touch mode the instant the user touches the screen
		#if FLX_TOUCH
		if (FlxG.touches != null && FlxG.touches.justStarted().length > 0)
			controllerMode = false;
		#end

		_prevLeftTrigger = _curLeftTrigger;
		_prevRightTrigger = _curRightTrigger;
		_curLeftTrigger = false;
		_curRightTrigger = false;

		var anyPadActivity = false;
		if (FlxG.gamepads != null && FlxG.gamepads.numActiveGamepads > 0)
		{
			for (i in 0...FlxG.gamepads.numActiveGamepads)
			{
				var gp = FlxG.gamepads.getByID(i);
				if (gp == null) continue;
				if (gp.analog.value.LEFT_TRIGGER > TRIGGER_THRESHOLD) _curLeftTrigger = true;
				if (gp.analog.value.RIGHT_TRIGGER > TRIGGER_THRESHOLD) _curRightTrigger = true;
				if (!anyPadActivity)
				{
					if (gp.anyPressed([ANY])
						|| Math.abs(gp.analog.value.LEFT_STICK_X) > 0.35
						|| Math.abs(gp.analog.value.LEFT_STICK_Y) > 0.35
						|| Math.abs(gp.analog.value.RIGHT_STICK_X) > 0.35
						|| Math.abs(gp.analog.value.RIGHT_STICK_Y) > 0.35
						|| _curLeftTrigger || _curRightTrigger)
					{
						anyPadActivity = true;
					}
				}
			}
			if (anyPadActivity)
				controllerMode = true;
		}

		// inject extra keys (1..4
		var activeExtraFlx:Map<Int, Bool> = new Map();
		var inGameplay:Bool = (FlxG.state != null && Std.isOfType(FlxG.state, states.PlayState));
		if (inGameplay && controllerMode && ClientPrefs.data != null && ClientPrefs.data.extraKey > 0)
		{
			var count = Std.int(Math.min(4, ClientPrefs.data.extraKey));
			for (slot in 0...count)
			{
				var bindKey = 'extra_key_' + (slot + 1);
				if (_myGamepadPressed(gamepadBinds != null ? gamepadBinds.get(bindKey) : null))
				{
					var rawLabel:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (slot + 1));
					var keyName:String = ClientPrefs.isValidExtraKeyName(rawLabel) ? cast(rawLabel, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[slot];
					var flxCode:Int = mobile.TouchHitbox.mapKeyNameToFlxKey(keyName);
					if (flxCode != FlxKey.NONE)
						activeExtraFlx.set(flxCode, true);
				}
			}
		}

		if (FlxG.keys != null)
		{
			for (code in activeExtraFlx.keys())
			{
				if (!_padInjectedExtraKeys.exists(code))
				{
					_padInjectedExtraKeys.set(code, true);
					var k = FlxG.keys.getKey(code);
					if (k != null && !k.pressed) { k.press(); k.last = k.current; }
				}
			}
			var toRel:Array<Int> = [];
			for (code in _padInjectedExtraKeys.keys())
				if (!activeExtraFlx.exists(code)) toRel.push(code);
			for (code in toRel)
			{
				_padInjectedExtraKeys.remove(code);
				var k = FlxG.keys.getKey(code);
				if (k != null && k.pressed) { k.release(); k.last = k.current; }
			}
		}
	}

	private function _myGamepadJustPressed(keys:Array<FlxGamepadInputID>):Bool
	{
		if(keys != null)
		{
			for (key in keys)
			{
				if (checkGamepadButton(key, 0))
				{
					controllerMode = true;
					return true;
				}
			}
		}
		return false;
	}
	private function _myGamepadPressed(keys:Array<FlxGamepadInputID>):Bool
	{
		if(keys != null)
		{
			for (key in keys)
			{
				if (checkGamepadButton(key, 1))
				{
					controllerMode = true;
					return true;
				}
			}
		}
		return false;
	}
	private function _myGamepadJustReleased(keys:Array<FlxGamepadInputID>):Bool
	{
		if(keys != null)
		{
			for (key in keys)
			{
				if (checkGamepadButton(key, 2))
				{
					controllerMode = true;
					return true;
				}
			}
		}
		return false;
	}

	// IGNORE THESE
	public static var instance:Controls;
	public function new()
	{
		keyboardBinds = ClientPrefs.keyBinds;
		gamepadBinds = ClientPrefs.gamepadBinds;
		if (!_signalsBound)
		{
			_signalsBound = true;
			FlxG.signals.preUpdate.add(onPreUpdateGamepad);
		}
	}
}