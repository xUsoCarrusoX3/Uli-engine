package online;

import flixel.FlxG;
import flixel.input.keyboard.FlxKey;
import flixel.input.gamepad.FlxGamepad;
import flixel.input.gamepad.FlxGamepadInputID;
import lime.ui.Gamepad as LimeGamepad;
import lime.ui.GamepadButton;
import lime.ui.GamepadAxis;
import lime.ui.Joystick as LimeJoystick;
import lime.ui.JoystickHatPosition;

using StringTools;

typedef LocalPadInfo = {
	var id:Int;
	var name:String;
	var isJoystick:Bool;
};

class LocalCoopManager
{
	public static inline final LOCAL_P2_ID:String = '__local_p2__';

	public static var enabled:Bool = false;

	public static var p1Device:Int = -1;
	public static var p2Device:Int = -1;

	public static var p2Keys:Array<FlxKey> = [FlxKey.A, FlxKey.S, FlxKey.W, FlxKey.D];

	public static var p2Skin:String = '';
	public static var p2SameTeam:Bool = false;

	public static inline function getP2BfSide(p1BfSide:Bool):Bool
	{
		return p2SameTeam ? p1BfSide : !p1BfSide;
	}

	// per-match stats for P2 (fed directly into OnlineLeaderboardHud & results)
	public static var p2Score:Int = 0;
	public static var p2Hits:Int = 0;
	public static var p2Misses:Int = 0;
	public static var p2Combo:Int = 0;
	public static var p2TotalNotesHit:Float = 0.0;
	public static var p2TotalPlayed:Int = 0;

	public static function getP2DisplayName(isEs:Bool = false):String
	{
		return isEs ? 'Jugador 2' : 'Player 2';
	}

	public static function getP2SkinLabel(isEs:Bool = false):String
	{
		if (p2Skin == null || p2Skin.trim().length == 0)
			return isEs ? 'Por defecto' : 'Default';
		var s = p2Skin.trim();
		var sep:Int = s.indexOf('::');
		if (sep >= 0 && sep + 2 < s.length)
			s = s.substr(sep + 2);
		var slash:Int = s.lastIndexOf('/');
		if (slash >= 0 && slash + 1 < s.length)
			s = s.substr(slash + 1);
		if (s.length > 18) s = s.substr(0, 16) + '..';
		return s;
	}

	public static inline function isP1KeyboardIsolated():Bool
	{
		return isActiveInMatch() && !isDeviceGamepad(p1Device);
	}

	// native Lime gamepad + joystick real-time state
	static var _initialized:Bool = false;
	static var _hookedPads:Map<Int, Bool> = new Map();
	static var _hookedJoys:Map<Int, Bool> = new Map();
	// active source masks per device & lane
	static var _laneMasks:Map<Int, Array<Int>> = new Map();
	static var _curDown:Map<Int, Array<Bool>> = new Map();
	static var _prevDown:Map<Int, Array<Bool>> = new Map();
	static var _lastPressedDevice:Int = -1;
	static var _lastPressedAt:Float = 0.0;

	public static function ensureInitialized()
	{
		if (!_initialized)
		{
			_initialized = true;
			try
			{
				LimeGamepad.onConnect.add(function(gp:LimeGamepad) attachLimeGamepad(gp));
			}
			catch (_:Dynamic) {}
			try
			{
				LimeJoystick.onConnect.add(function(joy:LimeJoystick) attachLimeJoystick(joy));
			}
			catch (_:Dynamic) {}
		}
		// always sync any already-connected devices (e.g. plugged in before game boot)
		try
		{
			if (LimeGamepad.devices != null)
				for (gp in LimeGamepad.devices) attachLimeGamepad(gp);
		}
		catch (_:Dynamic) {}
		try
		{
			if (LimeJoystick.devices != null)
				for (joy in LimeJoystick.devices) attachLimeJoystick(joy);
		}
		catch (_:Dynamic) {}
	}

	static function getMasks(devCode:Int):Array<Int>
	{
		var arr = _laneMasks.get(devCode);
		if (arr == null)
		{
			arr = [0, 0, 0, 0];
			_laneMasks.set(devCode, arr);
			_curDown.set(devCode, [false, false, false, false]);
			_prevDown.set(devCode, [false, false, false, false]);
		}
		return arr;
	}

	static inline function setLaneBit(devCode:Int, lane:Int, bit:Int, down:Bool)
	{
		if (lane < 0 || lane > 3) return;
		var masks = getMasks(devCode);
		if (down)
		{
			masks[lane] |= bit;
			_lastPressedDevice = devCode;
			_lastPressedAt = haxe.Timer.stamp();
		}
		else
		{
			masks[lane] &= ~bit;
		}
	}

	static function attachLimeGamepad(gp:LimeGamepad)
	{
		if (gp == null || _hookedPads.exists(gp.id)) return;
		_hookedPads.set(gp.id, true);
		var devCode:Int = gp.id;
		getMasks(devCode);

		gp.onButtonDown.add(function(btn:GamepadButton)
		{
			_lastPressedDevice = devCode;
			_lastPressedAt = haxe.Timer.stamp();
			switch (btn)
			{
				case DPAD_LEFT: setLaneBit(devCode, 0, 1, true);
				case X: setLaneBit(devCode, 0, 2, true);
				case DPAD_DOWN: setLaneBit(devCode, 1, 1, true);
				case A: setLaneBit(devCode, 1, 2, true);
				case LEFT_SHOULDER: setLaneBit(devCode, 1, 4, true); // L1 = down (L2/L1/R1/R2 rhythm order)
				case DPAD_UP: setLaneBit(devCode, 2, 1, true);
				case Y: setLaneBit(devCode, 2, 2, true);
				case RIGHT_SHOULDER: setLaneBit(devCode, 2, 4, true); // R1 = up
				case DPAD_RIGHT: setLaneBit(devCode, 3, 1, true);
				case B: setLaneBit(devCode, 3, 2, true);
				default:
			}
		});
		gp.onButtonUp.add(function(btn:GamepadButton)
		{
			switch (btn)
			{
				case DPAD_LEFT: setLaneBit(devCode, 0, 1, false);
				case X: setLaneBit(devCode, 0, 2, false);
				case DPAD_DOWN: setLaneBit(devCode, 1, 1, false);
				case A: setLaneBit(devCode, 1, 2, false);
				case LEFT_SHOULDER: setLaneBit(devCode, 1, 4, false);
				case DPAD_UP: setLaneBit(devCode, 2, 1, false);
				case Y: setLaneBit(devCode, 2, 2, false);
				case RIGHT_SHOULDER: setLaneBit(devCode, 2, 4, false);
				case DPAD_RIGHT: setLaneBit(devCode, 3, 1, false);
				case B: setLaneBit(devCode, 3, 2, false);
				default:
			}
		});
		gp.onAxisMove.add(function(axis:GamepadAxis, val:Float)
		{
			switch (axis)
			{
				case TRIGGER_LEFT:
					setLaneBit(devCode, 0, 8, val > 0.30); // L2 = left
				case TRIGGER_RIGHT:
					setLaneBit(devCode, 3, 8, val > 0.30); // R2 = right
				case LEFT_X:
					setLaneBit(devCode, 0, 16, val < -0.45);
					setLaneBit(devCode, 3, 16, val > 0.45);
				case LEFT_Y:
					setLaneBit(devCode, 2, 16, val < -0.45);
					setLaneBit(devCode, 1, 16, val > 0.45);
				case RIGHT_X:
					setLaneBit(devCode, 0, 32, val < -0.45);
					setLaneBit(devCode, 3, 32, val > 0.45);
				case RIGHT_Y:
					setLaneBit(devCode, 2, 32, val < -0.45);
					setLaneBit(devCode, 1, 32, val > 0.45);
				default:
			}
		});
		gp.onDisconnect.add(function()
		{
			_hookedPads.remove(gp.id);
			var masks = _laneMasks.get(devCode);
			if (masks != null) for (i in 0...4) masks[i] = 0;
		});
	}

	static function attachLimeJoystick(joy:LimeJoystick)
	{
		if (joy == null || _hookedJoys.exists(joy.id)) return;
		_hookedJoys.set(joy.id, true);
		var devCode:Int = -100 - joy.id;
		getMasks(devCode);

		joy.onButtonDown.add(function(btnIdx:Int)
		{
			// if this physical device is also exposed as a Lime gamepad, let the gamepad handler drive it
			if (LimeGamepad.devices != null && LimeGamepad.devices.exists(joy.id)) return;
			_lastPressedDevice = devCode;
			_lastPressedAt = haxe.Timer.stamp();
			// generic DirectInput face buttons (0..3) + shoulders/triggers (4..7: L1/R1/L2/R2)
			switch (btnIdx)
			{
				case 0, 4: setLaneBit(devCode, 1, 1 << (btnIdx & 7), true); // down / a / L1
				case 1, 7: setLaneBit(devCode, 3, 1 << (btnIdx & 7), true); // right / b / R2
				case 2, 6: setLaneBit(devCode, 0, 1 << (btnIdx & 7), true); // left / x / L2
				case 3, 5: setLaneBit(devCode, 2, 1 << (btnIdx & 7), true); // up / y / R1
				default:
			}
		});
		joy.onButtonUp.add(function(btnIdx:Int)
		{
			if (LimeGamepad.devices != null && LimeGamepad.devices.exists(joy.id)) return;
			switch (btnIdx)
			{
				case 0, 4: setLaneBit(devCode, 1, 1 << (btnIdx & 7), false);
				case 1, 7: setLaneBit(devCode, 3, 1 << (btnIdx & 7), false);
				case 2, 6: setLaneBit(devCode, 0, 1 << (btnIdx & 7), false);
				case 3, 5: setLaneBit(devCode, 2, 1 << (btnIdx & 7), false);
				default:
			}
		});
		joy.onHatMove.add(function(_hat:Int, pos:JoystickHatPosition)
		{
			if (LimeGamepad.devices != null && LimeGamepad.devices.exists(joy.id)) return;
			setLaneBit(devCode, 0, 256, pos.left);
			setLaneBit(devCode, 1, 256, pos.down);
			setLaneBit(devCode, 2, 256, pos.up);
			setLaneBit(devCode, 3, 256, pos.right);
		});
		joy.onAxisMove.add(function(axis:Int, val:Float)
		{
			if (LimeGamepad.devices != null && LimeGamepad.devices.exists(joy.id)) return;
			if (axis == 0)
			{
				setLaneBit(devCode, 0, 512, val < -0.45);
				setLaneBit(devCode, 3, 512, val > 0.45);
			}
			else if (axis == 1)
			{
				setLaneBit(devCode, 2, 512, val < -0.45);
				setLaneBit(devCode, 1, 512, val > 0.45);
			}
			else if (axis == 2)
			{
				setLaneBit(devCode, 0, 1024, val < -0.45);
				setLaneBit(devCode, 3, 1024, val > 0.45);
			}
			else if (axis == 3)
			{
				setLaneBit(devCode, 2, 1024, val < -0.45);
				setLaneBit(devCode, 1, 1024, val > 0.45);
			}
		});
		joy.onDisconnect.add(function()
		{
			_hookedJoys.remove(joy.id);
			var masks = _laneMasks.get(devCode);
			if (masks != null) for (i in 0...4) masks[i] = 0;
		});
	}

	public static function pollFrame()
	{
		ensureInitialized();
		// init state slots for pads tracked by FlxG before Lime fires events
		try
		{
			if (FlxG.gamepads != null)
			{
				for (id in 0...8)
				{
					var fg = FlxG.gamepads.getByID(id);
					if (fg != null && fg.connected) getMasks(id);
				}
			}
		}
		catch (_:Dynamic) {}

		for (devCode => masks in _laneMasks)
		{
			var cur = _curDown.get(devCode);
			var prev = _prevDown.get(devCode);
			if (cur == null || prev == null) continue;
			var fg = getFlxPad(devCode);
			for (i in 0...4)
			{
				prev[i] = cur[i];
				var down = (masks[i] != 0);
				if (!down && fg != null)
					down = fg.anyPressed(laneFlxButtons(i));
				cur[i] = down;
			}
		}
	}

	public static function consumeRecentlyPressedDevice():Int
	{
		ensureInitialized();
		if (_lastPressedDevice != -1 && (haxe.Timer.stamp() - _lastPressedAt) <= 0.25)
		{
			var found:Int = _lastPressedDevice;
			_lastPressedDevice = -1;
			return found;
		}
		// fallback check FlxG.gamepads
		try
		{
			if (FlxG.gamepads != null)
			{
				for (id in 0...8)
				{
					var fg = FlxG.gamepads.getByID(id);
					if (fg != null && fg.connected && fg.anyJustPressed([ANY]))
						return id;
				}
			}
		}
		catch (_:Dynamic) {}
		return -1;
	}

	public static inline function isActiveInMatch():Bool
	{
		return enabled && OnlineManager.isLanMode && OnlineManager.inMatch;
	}

	public static inline function isActiveInRoom():Bool
	{
		return enabled && OnlineManager.isLanMode && OnlineManager.room != null;
	}

	public static inline function isDeviceGamepad(devCode:Int):Bool
	{
		return devCode != -1;
	}

	public static function resetMatchStats()
	{
		p2Score = 0;
		p2Hits = 0;
		p2Misses = 0;
		p2Combo = 0;
		p2TotalNotesHit = 0.0;
		p2TotalPlayed = 0;
		for (devCode => cur in _curDown)
		{
			var prev = _prevDown.get(devCode);
			for (i in 0...4)
			{
				cur[i] = false;
				if (prev != null) prev[i] = false;
			}
		}
	}

	public static function getP2Accuracy():Float
	{
		if (p2TotalPlayed <= 0) return 0.0;
		return Math.max(0.0, Math.min(100.0, (p2TotalNotesHit / p2TotalPlayed) * 100.0));
	}

	public static function disableIfNotLan()
	{
		if (!OnlineManager.isLanMode)
			enabled = false;
	}

	public static function autoConfigureDefaults()
	{
		ensureInitialized();
		var pads = getConnectedGamepads();
		if (pads.length >= 2)
		{
			if (p1Device == -1) p1Device = pads[0].id;
			p2Device = pads[1].id;
		}
		else if (pads.length == 1)
		{
			if (p1Device == pads[0].id)
				p2Device = -1;
			else
				p2Device = pads[0].id;
		}
		else
		{
			p1Device = -1;
			p2Device = -1;
		}
		ensureNonOverlappingP2Keys();
	}

	public static function ensureNonOverlappingP2Keys()
	{
		#if !mobile
		try
		{
			var p1Bound:Map<Int, Bool> = new Map();
			for (kName in ['note_left', 'note_down', 'note_up', 'note_right'])
			{
				var arr = backend.ClientPrefs.keyBinds.get(kName);
				if (arr != null)
					for (k in arr) if (k != FlxKey.NONE) p1Bound.set(cast k, true);
			}
			var overlaps = false;
			for (k in p2Keys)
				if (p1Bound.exists(cast k)) { overlaps = true; break; }
			if (overlaps)
			{
				var presets:Array<Array<FlxKey>> = [
					[FlxKey.A, FlxKey.S, FlxKey.W, FlxKey.D],
					[FlxKey.J, FlxKey.K, FlxKey.I, FlxKey.L],
					[FlxKey.Z, FlxKey.X, FlxKey.C, FlxKey.V],
					[FlxKey.LEFT, FlxKey.DOWN, FlxKey.UP, FlxKey.RIGHT]
				];
				for (preset in presets)
				{
					var bad = false;
					for (pk in preset) if (p1Bound.exists(cast pk)) { bad = true; break; }
					if (!bad)
					{
						p2Keys = preset.copy();
						break;
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	static function cleanPadName(raw:String, fallbackIdx:Int):String
	{
		if (raw == null || raw.trim().length == 0) return 'Controller #' + (fallbackIdx + 1);
		var s = raw.trim();
		if (s.length > 20) s = s.substr(0, 18) + '..';
		return s;
	}

	public static function getConnectedGamepads():Array<LocalPadInfo>
	{
		ensureInitialized();
		var out:Array<LocalPadInfo> = [];
		var seenPadIds:Map<Int, Bool> = new Map();

		// Lime native gamepads (detects wired USB + bluetooth IMMEDIATELY on PC & Android)
		try
		{
			if (LimeGamepad.devices != null)
			{
				for (gp in LimeGamepad.devices)
				{
					if (gp != null && gp.connected && !seenPadIds.exists(gp.id))
					{
						seenPadIds.set(gp.id, true);
						out.push({id: gp.id, name: cleanPadName(gp.name, gp.id), isJoystick: false});
					}
				}
			}
		}
		catch (_:Dynamic) {}

		// FlxG.gamepads direct ID scan (catches any flixel-tracked pads)
		try
		{
			if (FlxG.gamepads != null)
			{
				for (id in 0...8)
				{
					if (seenPadIds.exists(id)) continue;
					var fg = FlxG.gamepads.getByID(id);
					if (fg != null && fg.connected)
					{
						seenPadIds.set(id, true);
						out.push({id: id, name: cleanPadName(fg.name, id), isJoystick: false});
					}
				}
			}
		}
		catch (_:Dynamic) {}

		// raw Lime joysticks (generic USB DirectInput controllers without GameControllerDB mapping)
		try
		{
			if (LimeJoystick.devices != null)
			{
				for (joy in LimeJoystick.devices)
				{
					if (joy != null && joy.connected && !seenPadIds.exists(joy.id))
					{
						var code:Int = -100 - joy.id;
						out.push({id: code, name: cleanPadName(joy.name, joy.id), isJoystick: true});
					}
				}
			}
		}
		catch (_:Dynamic) {}

		return out;
	}

	public static function getDeviceLabel(playerIdx:Int, isEs:Bool = false):String
	{
		var dev:Int = (playerIdx == 0) ? p1Device : p2Device;
		if (dev == -1)
		{
			#if mobile
			return (playerIdx == 0) ? (isEs ? 'Táctil / Teclado' : 'Touch / Keyboard') : (isEs ? 'Teclado' : 'Keyboard');
			#else
			return isEs ? 'Teclado' : 'Keyboard';
			#end
		}
		var pads = getConnectedGamepads();
		for (i in 0...pads.length)
			if (pads[i].id == dev) return pads[i].name;
		return isEs ? 'Mando desconectado' : 'Controller offline';
	}

	public static function assignDevice(playerIdx:Int, devCode:Int)
	{
		if (playerIdx == 0)
		{
			p1Device = devCode;
			if (devCode != -1 && p2Device == devCode) p2Device = -1;
		}
		else
		{
			p2Device = devCode;
			if (devCode != -1 && p1Device == devCode) p1Device = -1;
		}
	}

	public static function cycleDevice(playerIdx:Int)
	{
		var pads = getConnectedGamepads();
		var options:Array<Int> = [-1];
		for (p in pads) options.push(p.id);

		var cur:Int = (playerIdx == 0) ? p1Device : p2Device;
		var idx:Int = options.indexOf(cur);
		var next:Int = options[(idx + 1) % options.length];
		assignDevice(playerIdx, next);
	}

	static function getFlxPad(devCode:Int):FlxGamepad
	{
		if (devCode < 0 || FlxG.gamepads == null) return null;
		try
		{
			var g = FlxG.gamepads.getByID(devCode);
			if (g != null && g.connected) return g;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function laneFlxButtons(lane:Int):Array<FlxGamepadInputID>
	{
		var l:Int = lane % 4;
		var base:Array<FlxGamepadInputID> = switch (l)
		{
			case 0: [
				FlxGamepadInputID.DPAD_LEFT,
				FlxGamepadInputID.X,
				FlxGamepadInputID.LEFT_TRIGGER,
				FlxGamepadInputID.LEFT_STICK_DIGITAL_LEFT,
				FlxGamepadInputID.RIGHT_STICK_DIGITAL_LEFT
			];
			case 1: [
				FlxGamepadInputID.DPAD_DOWN,
				FlxGamepadInputID.A,
				FlxGamepadInputID.LEFT_SHOULDER,
				FlxGamepadInputID.LEFT_STICK_DIGITAL_DOWN,
				FlxGamepadInputID.RIGHT_STICK_DIGITAL_DOWN
			];
			case 2: [
				FlxGamepadInputID.DPAD_UP,
				FlxGamepadInputID.Y,
				FlxGamepadInputID.RIGHT_SHOULDER,
				FlxGamepadInputID.LEFT_STICK_DIGITAL_UP,
				FlxGamepadInputID.RIGHT_STICK_DIGITAL_UP
			];
			default: [
				FlxGamepadInputID.DPAD_RIGHT,
				FlxGamepadInputID.B,
				FlxGamepadInputID.RIGHT_TRIGGER,
				FlxGamepadInputID.LEFT_STICK_DIGITAL_RIGHT,
				FlxGamepadInputID.RIGHT_STICK_DIGITAL_RIGHT
			];
		};
		// also merge user's custom ClientPrefs.gamepadBinds for that lane
		var prefKey:String = switch (l)
		{
			case 0: 'note_left';
			case 1: 'note_down';
			case 2: 'note_up';
			default: 'note_right';
		};
		var custom = backend.ClientPrefs.gamepadBinds.get(prefKey);
		if (custom != null)
		{
			for (b in custom)
				if (b != FlxGamepadInputID.NONE && !base.contains(b))
					base.push(b);
		}
		return base;
	}

	public static function isGamepadJustPressed(devCode:Int, lane:Int):Bool
	{
		if (devCode == -1) return false;
		var l:Int = lane % 4;
		var cur = _curDown.get(devCode);
		var prev = _prevDown.get(devCode);
		return (cur != null && prev != null && cur[l] && !prev[l]);
	}

	public static function isGamepadPressed(devCode:Int, lane:Int):Bool
	{
		if (devCode == -1) return false;
		var l:Int = lane % 4;
		var cur = _curDown.get(devCode);
		return (cur != null && cur[l]);
	}

	public static function isGamepadJustReleased(devCode:Int, lane:Int):Bool
	{
		if (devCode == -1) return false;
		var l:Int = lane % 4;
		var cur = _curDown.get(devCode);
		var prev = _prevDown.get(devCode);
		return (cur != null && prev != null && !cur[l] && prev[l]);
	}

	public static function isP1KeyboardPressed(keyName:String):Bool
	{
		#if FLX_KEYBOARD
		var binds = backend.ClientPrefs.keyBinds.get(keyName);
		if (binds != null && binds.length > 0 && FlxG.keys.anyPressed(binds))
			return true;
		#end
		if (mobile.TouchHitbox.current != null && mobile.TouchHitbox.current.isPressed(keyName))
			return true;
		return false;
	}

	public static function isP1KeyboardJustPressed(keyName:String):Bool
	{
		#if FLX_KEYBOARD
		var binds = backend.ClientPrefs.keyBinds.get(keyName);
		if (binds != null && binds.length > 0 && FlxG.keys.anyJustPressed(binds))
			return true;
		#end
		if (mobile.TouchHitbox.current != null && mobile.TouchHitbox.current.isJustPressed(keyName))
			return true;
		return false;
	}

	public static function isP1KeyboardJustReleased(keyName:String):Bool
	{
		#if FLX_KEYBOARD
		var binds = backend.ClientPrefs.keyBinds.get(keyName);
		if (binds != null && binds.length > 0 && FlxG.keys.anyJustReleased(binds))
			return true;
		#end
		if (mobile.TouchHitbox.current != null && mobile.TouchHitbox.current.isJustReleased(keyName))
			return true;
		return false;
	}

	public static function isP2JustPressed(lane:Int):Bool
	{
		if (p2Device != -1) return isGamepadJustPressed(p2Device, lane);
		#if FLX_KEYBOARD
		if (lane >= 0 && lane < p2Keys.length && p2Keys[lane] != FlxKey.NONE)
			return FlxG.keys.checkStatus(p2Keys[lane], JUST_PRESSED);
		#end
		return false;
	}

	public static function isP2Pressed(lane:Int):Bool
	{
		if (p2Device != -1) return isGamepadPressed(p2Device, lane);
		#if FLX_KEYBOARD
		if (lane >= 0 && lane < p2Keys.length && p2Keys[lane] != FlxKey.NONE)
			return FlxG.keys.checkStatus(p2Keys[lane], PRESSED);
		#end
		return false;
	}

	public static function isP2JustReleased(lane:Int):Bool
	{
		if (p2Device != -1) return isGamepadJustReleased(p2Device, lane);
		#if FLX_KEYBOARD
		if (lane >= 0 && lane < p2Keys.length && p2Keys[lane] != FlxKey.NONE)
			return FlxG.keys.checkStatus(p2Keys[lane], JUST_RELEASED);
		#end
		return false;
	}

	public static function keyLabel(k:FlxKey):String
	{
		if (k == FlxKey.NONE) return '-';
		return backend.InputFormatter.getKeyName(k);
	}
}
