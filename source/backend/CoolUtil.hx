package backend;

import openfl.utils.Assets;
import lime.utils.Assets as LimeAssets;

class CoolUtil
{
	public static function checkForUpdates(url:String = null):String {
		if (url == null || url.length == 0)
			url = "https://raw.githubusercontent.com/ShadowMario/FNF-PsychEngine/main/gitVersion.txt";
		var version = states.MainMenuState.psychEngineVersion.trim();
		if(ClientPrefs.data.checkForUpdates) {
			trace('checking for updates...');
			var http = new haxe.Http(url);
			http.onData = function (data:String)
			{
				var newVersion = data.split('\n')[0].trim();
				trace('version online: $newVersion, your version: $version');
				if(newVersion != version) {
					trace('versions arent matching! please update');
					version = newVersion;
					http.onData = null;
					http.onError = null;
					http = null;
				}
			}
			http.onError = function (error) {
				trace('error: $error');
			}
			http.request();
		}
		return version;
	}
	inline public static function quantize(f:Float, snap:Float){
		// changed so this actually works lol
		var m:Float = Math.fround(f * snap);
		//trace(snap);
		return (m / snap);
	}

	inline public static function capitalize(text:String)
		return text.charAt(0).toUpperCase() + text.substr(1).toLowerCase();

	inline public static function coolTextFile(path:String):Array<String>
	{
		var daList:String = Paths.readText(path);
		return daList != null ? listFromString(daList) : [];
	}

	static function hexNibble(code:Int):Int
	{
		if (code >= 48 && code <= 57) return code - 48;
		if (code >= 65 && code <= 70) return code - 55;
		if (code >= 97 && code <= 102) return code - 87;
		return -1;
	}

	static function parseHexByte(s:String, pos:Int):Int
	{
		var hi:Int = hexNibble(s.charCodeAt(pos));
		var lo:Int = hexNibble(s.charCodeAt(pos + 1));
		if (hi < 0 || lo < 0) return -1;
		return (hi << 4) | lo;
	}

	public static function parseFlxColorSafe(str:String):Null<FlxColor>
	{
		if (str == null) return null;
		var s = str.trim();
		if (s.length == 0) return null;

		var hexBody:String = null;
		if (s.startsWith('0x') || s.startsWith('0X'))
			hexBody = s.substr(2);
		else if (s.startsWith('#'))
			hexBody = s.substr(1);

		if (hexBody != null)
		{
			if (hexBody.length == 6)
			{
				var r:Int = parseHexByte(hexBody, 0);
				var g:Int = parseHexByte(hexBody, 2);
				var b:Int = parseHexByte(hexBody, 4);
				if (r >= 0 && g >= 0 && b >= 0)
					return FlxColor.fromRGB(r, g, b, 255);
			}
			else if (hexBody.length == 8)
			{
				var a:Int = parseHexByte(hexBody, 0);
				var r:Int = parseHexByte(hexBody, 2);
				var g:Int = parseHexByte(hexBody, 4);
				var b:Int = parseHexByte(hexBody, 6);
				if (a >= 0 && r >= 0 && g >= 0 && b >= 0)
					return FlxColor.fromRGB(r, g, b, a);
			}
		}

		return FlxColor.fromString(s);
	}

	inline public static function colorFromString(color:String):FlxColor
	{
		var hideChars = ~/[\t\n\r]/;
		var color = hideChars.split(color).join('').trim();
		if(color.startsWith('0x')) color = color.substring(color.length - 6);

		var colorNum:Null<FlxColor> = parseFlxColorSafe(color);
		if(colorNum == null) colorNum = parseFlxColorSafe('#$color');
		return colorNum != null ? colorNum : FlxColor.WHITE;
	}

	inline public static function stripBom(s:String):String
	{
		if (s == null || s.length == 0) return s;
		if (s.charCodeAt(0) == 0xFEFF) return s.substr(1);
		if (s.length >= 3 && s.charCodeAt(0) == 0xEF && s.charCodeAt(1) == 0xBB && s.charCodeAt(2) == 0xBF) return s.substr(3);
		return s;
	}

	public static function formatBytes(bytes:Float):String
	{
		if (bytes <= 0) return '0 B';
		if (bytes < 1024) return '${Math.round(bytes)} B';
		if (bytes < 1024 * 1024) return '${Math.round((bytes / 1024.0) * 10) / 10} KB';
		return '${Math.round((bytes / (1024.0 * 1024.0)) * 100) / 100} MB';
	}

	inline public static function listFromString(string:String):Array<String>
	{
		string = stripBom(string);
		var daList:Array<String> = [];
		daList = string.trim().split('\n');

		for (i in 0...daList.length)
			daList[i] = daList[i].trim();

		return daList;
	}

	public static function floorDecimal(value:Float, decimals:Int):Float
	{
		if(decimals < 1)
			return Math.floor(value);

		return Math.floor(value * Math.pow(10, decimals)) / Math.pow(10, decimals);
	}

	inline public static function dominantColor(sprite:flixel.FlxSprite):Int
	{
		if (sprite == null) return FlxColor.WHITE;
		var countByColor:Map<Int, Int> = [];
		var res = objects.VSliceSustainTrail.resolveReadableBitmap(sprite.graphic);
		var bmp = res.bmp;
		if (bmp != null && bmp.image != null && bmp.image.data != null)
		{
			var maxW = Std.int(Math.min(sprite.frameWidth, bmp.width));
			var maxH = Std.int(Math.min(sprite.frameHeight, bmp.height));
			for(col in 0...maxW)
			{
				for(row in 0...maxH)
				{
					var colorOfThisPixel:FlxColor = bmp.getPixel32(col, row);
					if(colorOfThisPixel.alphaFloat > 0.05)
					{
						colorOfThisPixel = FlxColor.fromRGB(colorOfThisPixel.red, colorOfThisPixel.green, colorOfThisPixel.blue, 255);
						var count:Int = countByColor.exists(colorOfThisPixel) ? countByColor[colorOfThisPixel] : 0;
						countByColor[colorOfThisPixel] = count + 1;
					}
				}
			}
		}
		if (res.owned && bmp != null)
			try { bmp.dispose(); } catch (_:Dynamic) {}

		var maxCount = 0;
		var maxKey = 0; //after the loop this will store the max color
		countByColor[FlxColor.BLACK] = 0;
		for(key => count in countByColor)
		{
			if(count >= maxCount)
			{
				maxCount = count;
				maxKey = key;
			}
		}
		countByColor = [];
		return maxKey;
	}

	inline public static function numberArray(max:Int, ?min = 0):Array<Int>
	{
		var dumbArray:Array<Int> = [];
		for (i in min...max) dumbArray.push(i);

		return dumbArray;
	}

	inline public static function browserLoad(site:String) {
		if (online.OnlineManager.isInMatch())
		{
			trace('[OnlineSandbox] Blocked browserLoad during Online match: $site');
			return;
		}
		#if linux
		Sys.command('/usr/bin/xdg-open', [site]);
		#else
		FlxG.openURL(site);
		#end
	}

	inline public static function openFolder(folder:String, absolute:Bool = false) {
		if (online.OnlineManager.isInMatch())
		{
			trace('[OnlineSandbox] Blocked openFolder during Online match.');
			return;
		}
		#if sys
			if(!absolute) folder =  Sys.getCwd() + '$folder';

			folder = folder.replace('/', '\\');
			if(folder.endsWith('/')) folder.substr(0, folder.length - 1);

			#if linux
			var command = '/usr/bin/xdg-open';
			#else
			var command = 'explorer.exe';
			#end
			Sys.command(command, [folder]);
			trace('$command $folder');
		#else
			FlxG.error("Platform is not supported for CoolUtil.openFolder");
		#end
	}

	/**
		Helper Function to Fix Save Files for Flixel 5

		-- EDIT: [November 29, 2023] --

		this function is used to get the save path, period.
		since newer flixel versions are being enforced anyways.
		@crowplexus
	**/
	@:access(flixel.util.FlxSave.validate)
	inline public static function getSavePath():String {
		var company:String = FlxG.stage.application.meta.get('company');
		// keep legacy save namespace (Ulisegas/UlisegasEngine) across the UliEngine.exe rename
		// so existing Windows and Android players never lose settings, keybinds, or scores
		return '${company}/UlisegasEngine';
	}

	public static function setTextBorderFromString(text:FlxText, border:String)
	{
		switch(border.toLowerCase().trim())
		{
			case 'shadow':
				text.borderStyle = SHADOW;
			case 'outline':
				text.borderStyle = OUTLINE;
			case 'outline_fast', 'outlinefast':
				text.borderStyle = OUTLINE_FAST;
			default:
				text.borderStyle = NONE;
		}
	}

	public static function exitFullscreenForDialog():Bool
	{
		var wasFullscreen = false;
		#if (!mobile && !html5)
		try
		{
			var win = (lime.app.Application.current != null) ? lime.app.Application.current.window : null;
			if ((win != null && win.fullscreen) || (flixel.FlxG.stage != null && flixel.FlxG.fullscreen))
				wasFullscreen = true;
			if (wasFullscreen)
			{
				if (flixel.FlxG.stage != null && flixel.FlxG.fullscreen)
					flixel.FlxG.fullscreen = false;
				if (win != null && win.fullscreen)
					win.fullscreen = false;
				#if (cpp && windows)
				Native.pumpWinMessages(4);
				#elseif sys
				Sys.sleep(0.05);
				#end
			}
		}
		catch (_:Dynamic) {}
		#end
		return wasFullscreen;
	}

	public static function showAlert(message:String, title:String = 'Alert', restoreFullscreen:Bool = true)
	{
		var wasFullscreen:Bool = exitFullscreenForDialog();
		var wasMouseVisible = false;
		try
		{
			wasMouseVisible = flixel.FlxG.mouse != null ? flixel.FlxG.mouse.visible : false;
			if (flixel.FlxG.mouse != null) flixel.FlxG.mouse.visible = true;
		}
		catch (_:Dynamic) {}
		try { openfl.ui.Mouse.show(); } catch (_:Dynamic) {}

		var shownNative = false;
		#if (cpp && windows)
		shownNative = Native.showWindowsAlert(message, title, wasFullscreen);
		#end
		if (!shownNative)
		{
			try
			{
				if (lime.app.Application.current != null && lime.app.Application.current.window != null)
					lime.app.Application.current.window.alert(message, title);
			}
			catch (_:Dynamic) {}
		}

		if (restoreFullscreen && wasFullscreen)
		{
			#if (!mobile && !html5)
			try
			{
				if (flixel.FlxG.stage != null)
					flixel.FlxG.fullscreen = true;
				else if (lime.app.Application.current != null && lime.app.Application.current.window != null)
					lime.app.Application.current.window.fullscreen = true;
			}
			catch (_:Dynamic) {}
			#end
		}
		try
		{
			if (flixel.FlxG.mouse != null) flixel.FlxG.mouse.visible = wasMouseVisible;
		}
		catch (_:Dynamic) {}
	}
}
