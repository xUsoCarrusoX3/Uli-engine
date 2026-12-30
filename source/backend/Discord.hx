package backend;

#if DISCORD_ALLOWED
import Sys.sleep;
import sys.thread.Thread;
import lime.app.Application;

#if android
import lime.system.JNI;
#else
import hxdiscord_rpc.Discord;
import hxdiscord_rpc.Types;
#end

import flixel.util.FlxStringUtil;

class DiscordClient
{
	public static var isInitialized:Bool = false;
	private inline static final _defaultID:String = "1571678438950043708";
	public inline static final URL_FNF_MOBILE_LOGO:String = "https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/templates/android/res/drawable-xxxhdpi/icon_fnf.png";
	public inline static final URL_ULI_ENGINE_LOGO:String = "https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/art/icons/iconOG.png";
	public static var clientID(default, set):String = _defaultID;
	private static var presence:DiscordPresence = new DiscordPresence();
	// hides this field from scripts and reflection in general
	@:unreflective private static var __thread:Thread;

	#if android
	@:noCompletion private static var _jniInitTried:Bool = false;
	@:noCompletion private static var _connectRpcFn:Dynamic = null;
	@:noCompletion private static var _connectRpcFallbackFn:Dynamic = null;
	@:noCompletion private static var _updateRpcFn:Dynamic = null;
	@:noCompletion private static var _shutdownRpcFn:Dynamic = null;
	@:noCompletion private static var _lastAndroidSignature:String = '';
	@:noCompletion private static var _lastAndroidClientID:String = '';
	@:noCompletion private static var _lastAndroidState:String = '';
	@:noCompletion private static var _lastAndroidSendTime:Float = 0;

	private static function _ensureAndroidJNI()
	{
		if (_jniInitTried) return;
		_jniInitTried = true;
		try
		{
			_connectRpcFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'connectDiscordRpc', '(Ljava/lang/String;)V');
			_connectRpcFallbackFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'connectDiscordRpcWithFallback', '(Ljava/lang/String;Ljava/lang/String;)V');
			_updateRpcFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'updateDiscordRpc', '(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)V');
			_shutdownRpcFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'shutdownDiscordRpc', '()V');
		}
		catch (_:Dynamic) {}
	}

	private static function _resolveFallbackAppName():String
	{
		if (clientID == _defaultID)
			return 'Uli Engine';
		#if MODS_ALLOWED
		try
		{
			var pack:Dynamic = Mods.getPack();
			if (pack != null && pack.name != null)
			{
				var nm:String = Std.string(pack.name).trim();
				if (nm.length > 0) return nm;
			}
			if (Mods.currentModDirectory != null && Mods.currentModDirectory.trim().length > 0)
				return Mods.currentModDirectory.trim();
		}
		catch (_:Dynamic) {}
		#end
		return 'Uli Engine';
	}
	#end

	public static function check()
	{
		if(ClientPrefs.data.discordRPC) initialize();
		else if(isInitialized) shutdown();
	}
	
	public static function prepare()
	{
		if (!isInitialized && ClientPrefs.data.discordRPC)
			initialize();

		Application.current.window.onClose.add(function() {
			if(isInitialized) shutdown();
		});
	}

	public dynamic static function shutdown()
	{
		isInitialized = false;
		#if android
		_ensureAndroidJNI();
		try { if (_shutdownRpcFn != null) _shutdownRpcFn(); } catch (_:Dynamic) {}
		#else
		Discord.Shutdown();
		#end
	}
	
	#if !android
	private static function onReady(request:cpp.RawConstPointer<DiscordUser>)
	{
		var user = cast (request[0].username, String);
		var discriminator = cast (request[0].discriminator, String);

		var message = '(Discord) Connected to User ';
		if (discriminator != '0') //Old discriminators
			message += '($user#$discriminator)';
		else //New Discord IDs/Discriminator system
			message += '($user)';

		trace(message);
		changePresence();
	}

	private static function onError(errorCode:Int, message:cpp.ConstCharStar)
	{
		trace('Discord: Error ($errorCode: ${cast(message, String)})');
	}

	private static function onDisconnected(errorCode:Int, message:cpp.ConstCharStar)
	{
		trace('Discord: Disconnected ($errorCode: ${cast(message, String)})');
	}
	#end

	public static function initialize()
	{
		#if android
		_ensureAndroidJNI();
		_lastAndroidSignature = '';
		_lastAndroidClientID = '';
		_lastAndroidState = '';
		_lastAndroidSendTime = 0;
		try
		{
			if (_connectRpcFallbackFn != null)
				_connectRpcFallbackFn(clientID, _resolveFallbackAppName());
			else if (_connectRpcFn != null)
				_connectRpcFn(clientID);
		}
		catch (_:Dynamic) {}
		if(!isInitialized) trace("Discord Client initialized (Android Social SDK IPC)");
		isInitialized = true;
		if (clientID == _defaultID && (presence.largeImageKey == null || presence.largeImageKey.trim().length == 0 || presence.largeImageKey == 'icon'))
			presence.largeImageKey = getDefaultLogoKey();
		if (presence.largeImageText == null || presence.largeImageText.trim().length == 0)
			presence.largeImageText = "Uli Engine " + states.MainMenuState.ulisegasVersion;
		updatePresence();
		#else
		var discordHandlers:DiscordEventHandlers = DiscordEventHandlers.create();
		discordHandlers.ready = cpp.Function.fromStaticFunction(onReady);
		discordHandlers.disconnected = cpp.Function.fromStaticFunction(onDisconnected);
		discordHandlers.errored = cpp.Function.fromStaticFunction(onError);
		Discord.Initialize(clientID, cpp.RawPointer.addressOf(discordHandlers), #if linux 0 #else 1 #end, null);

		if(!isInitialized) trace("Discord Client initialized");

		if (__thread == null)
		{
			__thread = Thread.create(() ->
			{
				while (true)
				{
					if (isInitialized)
					{
						#if DISCORD_DISABLE_IO_THREAD
						Discord.UpdateConnection();
						#end
						Discord.RunCallbacks();
					}

					// Wait 1 second until the next loop...
					Sys.sleep(1.0);
				}
			});
		}
		isInitialized = true;
		#end
	}

	public static function getDefaultLogoKey():String
	{
		var pref:String = (ClientPrefs.data != null && ClientPrefs.data.discordRpcLogo != null) ? ClientPrefs.data.discordRpcLogo : 'FNF Mobile';
		return (pref == 'Uli Engine') ? URL_ULI_ENGINE_LOGO : URL_FNF_MOBILE_LOGO;
	}

	public static function refreshLogo()
	{
		if (!isInitialized) return;
		if (clientID == _defaultID)
		{
			presence.largeImageKey = getDefaultLogoKey();
			#if android
			_lastAndroidSignature = '';
			#end
			updatePresence();
		}
	}

	public static function changePresence(details:String = 'In the Menus', ?state:String, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float, largeImageKey:String = 'icon')
	{
		var startTimestamp:Float = 0;
		if (hasStartTimestamp) startTimestamp = Date.now().getTime();
		if (endTimestamp > 0) endTimestamp = startTimestamp + endTimestamp;

		var resolvedLargeKey:String = largeImageKey;
		if (clientID == _defaultID && (resolvedLargeKey == null || resolvedLargeKey == '' || resolvedLargeKey == 'icon'))
			resolvedLargeKey = getDefaultLogoKey();

		presence.state = state;
		presence.details = details;
		presence.smallImageKey = smallImageKey;
		presence.largeImageKey = resolvedLargeKey;
		presence.largeImageText = "Uli Engine " + states.MainMenuState.ulisegasVersion;
		// Obtained times are in milliseconds so they are divided so Discord can use it
		presence.startTimestamp = Std.int(startTimestamp / 1000);
		presence.endTimestamp = Std.int(endTimestamp / 1000);
		updatePresence();

		//trace('Discord RPC Updated. Arguments: $details, $state, $smallImageKey, $hasStartTimestamp, $endTimestamp, $resolvedLargeKey');
	}

	public static function changePresenceRaw(details:String, ?state:String, ?smallImageKey:String, ?largeImageKey:String, ?largeImageText:String, ?startTimestampSec:Int = 0, ?endTimestampSec:Int = 0)
	{
		if (ClientPrefs.data != null && !ClientPrefs.data.discordRPC) return;
		var resolvedLargeKey:String = largeImageKey;
		if (clientID == _defaultID && (resolvedLargeKey == null || resolvedLargeKey == '' || resolvedLargeKey == 'icon'))
			resolvedLargeKey = getDefaultLogoKey();
		presence.details = details;
		presence.state = state;
		presence.smallImageKey = smallImageKey;
		presence.largeImageKey = resolvedLargeKey;
		presence.largeImageText = (largeImageText != null && largeImageText.length > 0)
			? largeImageText
			: ("Uli Engine " + states.MainMenuState.ulisegasVersion);
		presence.startTimestamp = startTimestampSec;
		presence.endTimestamp = endTimestampSec;
		updatePresence();
	}

	public static function clearPresence()
	{
		#if !android
		Discord.ClearPresence();
		#end
	}

	public static function updatePresence()
	{
		#if android
		if (ClientPrefs.data != null && !ClientPrefs.data.discordRPC) return;
		_ensureAndroidJNI();
		try
		{
			if (_updateRpcFn != null)
			{
				var det:String = presence.details != null ? presence.details : '';
				var st:String = presence.state != null ? presence.state : '';
				var smKey:String = presence.smallImageKey != null ? presence.smallImageKey : '';
				var lgKey:String = presence.largeImageKey != null ? presence.largeImageKey : '';
				if (clientID == _defaultID && (lgKey.trim().length == 0 || lgKey == 'icon'))
					lgKey = getDefaultLogoKey();
				var lgTxt:String = presence.largeImageText != null ? presence.largeImageText : '';
				var sig = '$clientID|$det|$st|$smKey|$lgKey|$lgTxt|${presence.startTimestamp}|${presence.endTimestamp}';
				if (sig == _lastAndroidSignature) return;

				_lastAndroidSignature = sig;
				_lastAndroidClientID = clientID;
				_lastAndroidState = st;
				_lastAndroidSendTime = haxe.Timer.stamp();
				_updateRpcFn(det, st, smKey, lgKey, lgTxt, presence.startTimestamp, presence.endTimestamp);
			}
		}
		catch (_:Dynamic) {}
		#else
		Discord.UpdatePresence(cpp.RawConstPointer.addressOf(presence.__presence));
		#end
	}
	
	inline public static function resetClientID()
	{
		clientID = _defaultID;
	}

	private static function set_clientID(newID:String)
	{
		if (newID != null) newID = newID.trim();
		if (newID == null || newID.length == 0 || newID == "863222024192262205") newID = _defaultID;
		var change = (clientID != newID);
		clientID = newID;

		if(change && isInitialized)
		{
			#if android
			initialize();
			#else
			shutdown();
			initialize();
			updatePresence();
			#end
		}
		return newID;
	}

	#if MODS_ALLOWED
	public static function loadModRPC()
	{
		var pack:Dynamic = Mods.getPack();
		if(pack != null && pack.discordRPC != null)
		{
			var modRpcId:String = Std.string(pack.discordRPC).trim();
			if (modRpcId.length > 0 && modRpcId != clientID)
			{
				clientID = modRpcId;
				//trace('Changing clientID! $clientID, $_defaultID');
			}
		}
	}
	#end

	#if LUA_ALLOWED
	public static function addLuaCallbacks(lua:State)
	{
		Lua_helper.add_callback(lua, "changeDiscordPresence", changePresence);
		Lua_helper.add_callback(lua, "changeDiscordClientID", function(?newID:String) {
			if(newID == null) newID = _defaultID;
			clientID = newID;
		});
	}
	#end
}

@:allow(backend.DiscordClient)
private final class DiscordPresence
{
	public var state(get, set):String;
	public var details(get, set):String;
	public var smallImageKey(get, set):String;
	public var largeImageKey(get, set):String;
	public var largeImageText(get, set):String;
	public var startTimestamp(get, set):Int;
	public var endTimestamp(get, set):Int;

	#if android
	@:noCompletion private var _state:String = "";
	@:noCompletion private var _details:String = "";
	@:noCompletion private var _smallImageKey:String = "";
	@:noCompletion private var _largeImageKey:String = "";
	@:noCompletion private var _largeImageText:String = "";
	@:noCompletion private var _startTimestamp:Int = 0;
	@:noCompletion private var _endTimestamp:Int = 0;
	#else
	@:noCompletion private var __presence:DiscordRichPresence;
	#end

	function new()
	{
		#if !android
		__presence = DiscordRichPresence.create();
		#end
	}

	public function toString():String
	{
		return FlxStringUtil.getDebugString([
			LabelValuePair.weak("state", state),
			LabelValuePair.weak("details", details),
			LabelValuePair.weak("smallImageKey", smallImageKey),
			LabelValuePair.weak("largeImageKey", largeImageKey),
			LabelValuePair.weak("largeImageText", largeImageText),
			LabelValuePair.weak("startTimestamp", startTimestamp),
			LabelValuePair.weak("endTimestamp", endTimestamp)
		]);
	}

	@:noCompletion inline function get_state():String
	{
		#if android return _state; #else return __presence.state; #end
	}

	@:noCompletion inline function set_state(value:String):String
	{
		#if android return _state = value; #else return __presence.state = value; #end
	}

	@:noCompletion inline function get_details():String
	{
		#if android return _details; #else return __presence.details; #end
	}

	@:noCompletion inline function set_details(value:String):String
	{
		#if android return _details = value; #else return __presence.details = value; #end
	}

	@:noCompletion inline function get_smallImageKey():String
	{
		#if android return _smallImageKey; #else return __presence.smallImageKey; #end
	}

	@:noCompletion inline function set_smallImageKey(value:String):String
	{
		#if android return _smallImageKey = value; #else return __presence.smallImageKey = value; #end
	}

	@:noCompletion inline function get_largeImageKey():String
	{
		#if android return _largeImageKey; #else return __presence.largeImageKey; #end
	}
	
	@:noCompletion inline function set_largeImageKey(value:String):String
	{
		#if android return _largeImageKey = value; #else return __presence.largeImageKey = value; #end
	}

	@:noCompletion inline function get_largeImageText():String
	{
		#if android return _largeImageText; #else return __presence.largeImageText; #end
	}

	@:noCompletion inline function set_largeImageText(value:String):String
	{
		#if android return _largeImageText = value; #else return __presence.largeImageText = value; #end
	}

	@:noCompletion inline function get_startTimestamp():Int
	{
		#if android return _startTimestamp; #else return __presence.startTimestamp; #end
	}

	@:noCompletion inline function set_startTimestamp(value:Int):Int
	{
		#if android return _startTimestamp = value; #else return __presence.startTimestamp = value; #end
	}

	@:noCompletion inline function get_endTimestamp():Int
	{
		#if android return _endTimestamp; #else return __presence.endTimestamp; #end
	}

	@:noCompletion inline function set_endTimestamp(value:Int):Int
	{
		#if android return _endTimestamp = value; #else return __presence.endTimestamp = value; #end
	}
}
#end
