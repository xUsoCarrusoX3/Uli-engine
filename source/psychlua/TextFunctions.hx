package psychlua;

class TextFunctions
{
	static var _fontResolveCache:Map<String, String> = new Map();

	static function resolveFontPathCached(newFont:String):String
	{
		if (newFont == null) return null;
		var trimmed = newFont.trim();
		if (trimmed.length == 0) return null;
		var modDir:String = #if MODS_ALLOWED (Mods.currentModDirectory != null ? Mods.currentModDirectory : '') #else '' #end;
		var key = modDir + '|' + trimmed;
		if (_fontResolveCache.exists(key))
			return _fontResolveCache.get(key);
		var fontPath = Paths.font(trimmed);
		var existsFont:Bool = fontPath != null && (#if sys FileSystem.exists(fontPath) || #end openfl.utils.Assets.exists(fontPath, openfl.utils.AssetType.FONT));
		var res:String = existsFont ? fontPath : '';
		_fontResolveCache.set(key, res);
		return res;
	}

	static function resolveLiveText(tag:String):FlxText
	{
		if (tag == null) return null;
		var split:Array<String> = tag.split('.');
		var raw:Dynamic = split.length > 1
			? LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(split), split[split.length - 1])
			: LuaUtils.getObjectDirectly(split[0]);
		if (raw == null || !Std.isOfType(raw, FlxText)) return null;
		var txt:FlxText = cast raw;
		@:privateAccess
		if (txt.textField == null) return null;
		return txt;
	}

	public static function implement(funk:FunkinLua)
	{
		var lua = funk.lua;
		Lua_helper.add_callback(lua, "makeLuaText", function(tag:String, ?text:String = '', ?width:Int = 0, ?x:Float = 0, ?y:Float = 0) {
			tag = tag.replace('.', '');

			var existing:Dynamic = MusicBeatState.getVariables().get(tag);
			if (existing != null && Std.isOfType(existing, FlxText))
			{
				var oldTxt:FlxText = cast existing;
				if (oldTxt.exists && oldTxt.text == text && oldTxt.fieldWidth == width && oldTxt.x == x && oldTxt.y == y
					&& oldTxt.size == 16 && oldTxt.color == FlxColor.WHITE && oldTxt.alpha == 1 && oldTxt.angle == 0)
				{
					return;
				}
			}

			LuaUtils.destroyObject(tag);
			var leText = new FlxText(x, y, width, text, 16);
			leText.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			if(PlayState.instance != null) leText.cameras = [PlayState.instance.camHUD];
			leText.scrollFactor.set();
			leText.borderSize = 2;
			MusicBeatState.getVariables().set(tag, leText);
		});

		Lua_helper.add_callback(lua, "setTextString", function(tag:String, text:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				var nextStr:String = (text != null) ? text : '';
				if (obj.text != nextStr)
					obj.text = nextStr;
				return true;
			}
			FunkinLua.luaTrace("setTextString: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextSize", function(tag:String, size:Int) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				if (obj.size != size)
					obj.size = size;
				return true;
			}
			FunkinLua.luaTrace("setTextSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextWidth", function(tag:String, width:Float) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				obj.fieldWidth = width;
				return true;
			}
			FunkinLua.luaTrace("setTextWidth: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextHeight", function(tag:String, height:Float) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				obj.fieldHeight = height;
				return true;
			}
			FunkinLua.luaTrace("setTextHeight: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextAutoSize", function(tag:String, value:Bool) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				obj.autoSize = value;
				return true;
			}
			FunkinLua.luaTrace("setTextAutoSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextBorder", function(tag:String, size:Float, color:String, ?style:String = 'outline') {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				CoolUtil.setTextBorderFromString(obj, (size > 0 ? style : 'none'));
				if(size > 0)
					obj.borderSize = size;
				
				obj.borderColor = CoolUtil.colorFromString(color);
				return true;
			}
			FunkinLua.luaTrace("setTextBorder: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextColor", function(tag:String, color:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				var col:FlxColor = CoolUtil.colorFromString(color);
				if (obj.color != col)
					obj.color = col;
				return true;
			}
			FunkinLua.luaTrace("setTextColor: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextFont", function(tag:String, newFont:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				var fontPath:String = resolveFontPathCached(newFont);
				if (fontPath != null && fontPath.length > 0)
				{
					if (obj.font != fontPath)
						try { obj.font = fontPath; } catch (_:Dynamic) {}
				}
				else
				{
					FunkinLua.luaTrace('setTextFont: Font "$newFont" not found, keeping fallback', false, false, FlxColor.ORANGE);
				}
				return true;
			}
			FunkinLua.luaTrace("setTextFont: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextItalic", function(tag:String, italic:Bool) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				obj.italic = italic;
				return true;
			}
			FunkinLua.luaTrace("setTextItalic: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextAlignment", function(tag:String, alignment:String = 'left') {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				obj.alignment = LEFT;
				switch(alignment.trim().toLowerCase())
				{
					case 'right':
						obj.alignment = RIGHT;
					case 'center':
						obj.alignment = CENTER;
					case 'justify':
						obj.alignment = JUSTIFY;
				}
				return true;
			}
			FunkinLua.luaTrace("setTextAlignment: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});

		Lua_helper.add_callback(lua, "getTextString", function(tag:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null && obj.text != null)
			{
				return obj.text;
			}
			FunkinLua.luaTrace("getTextString: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return null;
		});
		Lua_helper.add_callback(lua, "getTextSize", function(tag:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				return obj.size;
			}
			FunkinLua.luaTrace("getTextSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return -1;
		});
		Lua_helper.add_callback(lua, "getTextFont", function(tag:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				return obj.font;
			}
			FunkinLua.luaTrace("getTextFont: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return null;
		});
		Lua_helper.add_callback(lua, "getTextWidth", function(tag:String) {
			var obj:FlxText = resolveLiveText(tag);
			if(obj != null)
			{
				return obj.fieldWidth;
			}
			FunkinLua.luaTrace("getTextWidth: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return 0;
		});

		Lua_helper.add_callback(lua, "addLuaText", function(tag:String) {
			var text:FlxText = MusicBeatState.getVariables().get(tag);
			if(text != null)
			{
				var target:Dynamic = LuaUtils.getTargetInstance();
				var mems:Dynamic = target != null ? Reflect.getProperty(target, 'members') : null;
				if (mems == null || mems.indexOf(text) < 0)
					target.add(text);
			}
		});
		Lua_helper.add_callback(lua, "removeLuaText", function(tag:String, destroy:Bool = true) {
			var variables = MusicBeatState.getVariables();
			var text:FlxText = variables.get(tag);
			if(text == null) return;

			var instance:Dynamic = CustomSubstate.instance != null ? CustomSubstate.instance : LuaUtils.getTargetInstance();
			try { instance.remove(text, true); } catch (_:Dynamic) {}
			if (PlayState.instance != null)
			{
				if (PlayState.instance.uiGroup != null) PlayState.instance.uiGroup.remove(text, true);
				if (PlayState.instance.noteGroup != null) PlayState.instance.noteGroup.remove(text, true);
				if (PlayState.instance.comboGroup != null) PlayState.instance.comboGroup.remove(text, true);
			}
			if(destroy)
			{
				try { FlxTween.cancelTweensOf(text); } catch (_:Dynamic) {}
				try { text.destroy(); } catch (_:Dynamic) {}
				variables.remove(tag);
			}
		});
	}
}
