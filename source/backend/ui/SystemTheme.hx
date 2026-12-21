package backend.ui;

import backend.ClientPrefs;
import haxe.Timer;

#if (windows && cpp)
@:cppFileCode('
#include <windows.h>
static int uli_readWindowsAppsUseLightTheme() {
	DWORD val = 0;
	DWORD size = sizeof(val);
	LONG rc = RegGetValueW(
		HKEY_CURRENT_USER,
		L"Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Themes\\\\Personalize",
		L"AppsUseLightTheme",
		RRF_RT_REG_DWORD,
		NULL,
		&val,
		&size
	);
	if (rc == ERROR_SUCCESS) return (val != 0) ? 1 : 0;
	return -1;
}
')
#end
class SystemTheme
{
	static var _cachedOsDark:Bool = true;
	static var _lastProbeStamp:Float = -100.0;
	static var _appliedInitialized:Bool = false;
	static var _appliedDark:Bool = true;

	#if android
	static var _jniInit:Bool = false;
	static var _jniIsDark:Void->Bool = null;
	#end

	#if (windows && cpp)
	@:functionCode('return uli_readWindowsAppsUseLightTheme();')
	static function nativeWindowsAppsUseLightTheme():Int
	{
		return -1;
	}
	#end

	public static function isOsDark(forceProbe:Bool = false):Bool
	{
		var now = Timer.stamp();
		if (!forceProbe && (now - _lastProbeStamp) < 1.5)
			return _cachedOsDark;
		_lastProbeStamp = now;

		#if (windows && cpp)
		try
		{
			var lightFlag:Int = nativeWindowsAppsUseLightTheme();
			if (lightFlag == 0) _cachedOsDark = true;
			else if (lightFlag == 1) _cachedOsDark = false;
		}
		catch (_:Dynamic) {}
		#elseif android
		try
		{
			if (!_jniInit)
			{
				_jniInit = true;
				_jniIsDark = lime.system.JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'isSystemDarkTheme', '()Z');
			}
			if (_jniIsDark != null)
				_cachedOsDark = (_jniIsDark() == true);
		}
		catch (_:Dynamic) {}
		#end

		return _cachedOsDark;
	}

	public static function isDark(forceProbe:Bool = false):Bool
	{
		var mode:String = (ClientPrefs.data != null && ClientPrefs.data.uiTheme != null)
			? StringTools.trim(ClientPrefs.data.uiTheme).toLowerCase()
			: 'system';
		if (mode == 'light') return false;
		if (mode == 'dark') return true;
		return isOsDark(forceProbe);
	}

	public static function sync(forceProbe:Bool = false):Bool
	{
		var dark:Bool = isDark(forceProbe);
		if (!_appliedInitialized || dark != _appliedDark)
		{
			_appliedInitialized = true;
			_appliedDark = dark;
			MiuixUI.applyTheme(dark);
			online.OnlineUiKit.applyTheme(dark);
			return true;
		}
		return false;
	}
}
