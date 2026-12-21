package hxvlc.util;

import haxe.Int64;

/**
 * Android native drop-in shim for `hxvlc.util.Handle` so Psych/Codename/HScript mods calling
 * `Handle.init()` or reading version fields work seamlessly without shipping `libvlc.so`.
 */
class Handle
{
	public static var instance(default, null):Dynamic = {nativeAndroidVideo: true};
	public static var loading(default, null):Bool = false;

	public static var version(get, never):String;
	public static var compiler(get, never):String;
	public static var changeset(get, never):String;
	public static var clock(get, never):Int64;

	public static inline function init(?options:Array<String>):Bool
	{
		return true;
	}

	public static inline function dispose():Void {}

	static function get_version():String return 'Android-MediaCodec-Native';
	static function get_compiler():String return 'Android-SDK';
	static function get_changeset():String return 'uli-native';
	static function get_clock():Int64 return Int64.ofInt(Std.int(haxe.Timer.stamp() * 1000000));
}
