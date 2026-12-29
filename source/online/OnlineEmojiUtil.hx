package online;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import openfl.display.Shape;

using StringTools;

typedef ChatEmojiDef =
{
	var id:String;
	var code:String;
	var unicode:String;
	var label:String;
}

class OnlineEmojiUtil
{
	public static final EMOJIS:Array<ChatEmojiDef> = [
		{id: 'joy',   code: ':joy:',   unicode: '😂', label: 'xD'},
		{id: 'fire',  code: ':fire:',  unicode: '🔥', label: 'FIRE'},
		{id: 'skull', code: ':skull:', unicode: '💀', label: 'RIP'},
		{id: 'heart', code: ':heart:', unicode: '❤️', label: '<3'},
		{id: 'cool',  code: ':cool:',  unicode: '😎', label: 'COOL'},
		{id: 'cry',   code: ':cry:',   unicode: '😭', label: 'T_T'},
		{id: 'crown', code: ':crown:', unicode: '👑', label: 'GG'},
		{id: 'eyes',  code: ':eyes:',  unicode: '👀', label: 'O_O'},
		{id: 'angry', code: ':angry:', unicode: '😡', label: '>:@'},
		{id: 'music', code: ':music:', unicode: '🎵', label: '♪'},
		{id: 'star',  code: ':star:',  unicode: '✨', label: '*'},
		{id: 'ok',    code: ':ok:',    unicode: '👍', label: 'OK'}
	];

	// extra common unicode emojis mapped to our 12 vector glyphs
	static final EXTRA_UNI_MAP:Array<{uni:String, code:String}> = [
		{uni: '🤣', code: ':joy:'},
		{uni: '😆', code: ':joy:'},
		{uni: '😄', code: ':joy:'},
		{uni: '😊', code: ':cool:'},
		{uni: '❤',  code: ':heart:'},
		{uni: '💖', code: ':heart:'},
		{uni: '💜', code: ':heart:'},
		{uni: '💙', code: ':heart:'},
		{uni: '😢', code: ':cry:'},
		{uni: '🥺', code: ':cry:'},
		{uni: '😠', code: ':angry:'},
		{uni: '🤬', code: ':angry:'},
		{uni: '🎶', code: ':music:'},
		{uni: '🎤', code: ':music:'},
		{uni: '⭐', code: ':star:'},
		{uni: '🏆', code: ':crown:'},
		{uni: '👌', code: ':ok:'},
		{uni: '🤝', code: ':ok:'},
		{uni: '☠️', code: ':skull:'},
		{uni: '☠',  code: ':skull:'}
	];

	static var _gfxCache:Map<String, FlxGraphic> = new Map();
	static var _gfxOrder:Array<String> = [];
	static inline var MAX_EMOJI_CACHE:Int = 64;

	public static function clearCache():Void
	{
		for (k => g in _gfxCache)
		{
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					backend.Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
		}
		_gfxCache.clear();
		_gfxOrder = [];
	}

	public static function normalizeUnicodeToCodes(raw:String):String
	{
		if (raw == null || raw.length == 0) return '';
		var out:String = raw;
		for (e in EMOJIS)
		{
			if (out.indexOf(e.unicode) >= 0)
				out = out.replace(e.unicode, e.code);
		}
		for (ex in EXTRA_UNI_MAP)
		{
			if (out.indexOf(ex.uni) >= 0)
				out = out.replace(ex.uni, ex.code);
		}
		return out;
	}

	public static function extractEmojis(raw:String, maxCount:Int = 4):{emojiIds:Array<String>, cleanText:String}
	{
		var norm:String = normalizeUnicodeToCodes(raw);
		var found:Array<String> = [];
		var clean:String = norm;

		var pos = 0;
		while (pos < norm.length && found.length < maxCount)
		{
			var matchedDef:ChatEmojiDef = null;
			for (e in EMOJIS)
			{
				if (norm.substr(pos, e.code.length).toLowerCase() == e.code)
				{
					matchedDef = e;
					break;
				}
			}
			if (matchedDef != null)
			{
				found.push(matchedDef.id);
				pos += matchedDef.code.length;
			}
			else
			{
				pos++;
			}
		}

		for (e in EMOJIS)
		{
			// case-insensitive strip of recognized emoji codes from bubble text when rendered as sprites
			var re = new EReg(StringTools.replace(e.code, ':', '\\:'), 'gi');
			clean = re.replace(clean, '');
		}
		while (clean.indexOf('  ') >= 0) clean = clean.replace('  ', ' ');
		return {emojiIds: found, cleanText: clean.trim()};
	}

	public static function formatPlainTextLine(raw:String):String
	{
		return normalizeUnicodeToCodes(raw);
	}

	public static function getEmojiGraphic(emojiId:String, size:Int = 24):FlxGraphic
	{
		var key = '__emoji_${emojiId}_${size}';
		var existing = _gfxCache.get(key);
		if (backend.Paths.isGraphicValid(existing))
			return existing;
		if (existing != null)
			_gfxCache.remove(key);

		var bmp = new BitmapData(size, size, true, 0x00000000);
		var shp = new Shape();
		var g = shp.graphics;
		var s = size / 24.0;

		inline function sc(v:Float):Float return v * s;

		switch (emojiId)
		{
			case 'joy':
				// bright yellow laughing face + blue teardrops
				g.beginFill(0xFFCB37);
				g.lineStyle(sc(1.1), 0xC98A00);
				g.drawCircle(sc(12), sc(12), sc(10));
				g.endFill();
				// squinting happy eyes (>) (<)
				g.lineStyle(sc(1.8), 0x3A2400);
				g.moveTo(sc(6.5), sc(8.5)); g.lineTo(sc(9.5), sc(10.2)); g.lineTo(sc(6.5), sc(11.6));
				g.moveTo(sc(17.5), sc(8.5)); g.lineTo(sc(14.5), sc(10.2)); g.lineTo(sc(17.5), sc(11.6));
				g.lineStyle();
				g.beginFill(0x5A2318);
				g.drawRoundRect(sc(6.5), sc(13.5), sc(11), sc(5.5), sc(5), sc(5));
				g.endFill();
				g.beginFill(0xFFFFFF);
				g.drawRect(sc(7.5), sc(13.8), sc(9), sc(1.7));
				g.endFill();
				// blue tear drops
				g.beginFill(0x38BDF8);
				g.drawCircle(sc(4.2), sc(13.2), sc(2.1));
				g.drawCircle(sc(19.8), sc(13.2), sc(2.1));
				g.endFill();

			case 'fire':
				// layered orange-red-yellow flame
				g.beginFill(0xFF4D1C);
				g.moveTo(sc(12), sc(1.5));
				g.curveTo(sc(20), sc(7.5), sc(19.5), sc(14.8));
				g.curveTo(sc(19), sc(22), sc(12), sc(22.5));
				g.curveTo(sc(5), sc(22), sc(4.5), sc(14.8));
				g.curveTo(sc(4), sc(9), sc(8.5), sc(6.5));
				g.curveTo(sc(8), sc(10.5), sc(10.2), sc(10.5));
				g.curveTo(sc(9.5), sc(5.5), sc(12), sc(1.5));
				g.endFill();
				g.beginFill(0xFFA91F);
				g.drawCircle(sc(12), sc(16), sc(5.2));
				g.endFill();
				g.beginFill(0xFFF07C);
				g.drawCircle(sc(12), sc(17.5), sc(2.8));
				g.endFill();

			case 'skull':
				g.beginFill(0xECEFF7);
				g.lineStyle(sc(1.1), 0x8F9BB5);
				g.drawCircle(sc(12), sc(10.5), sc(8.5));
				g.endFill();
				g.lineStyle();
				g.beginFill(0xECEFF7);
				g.drawRoundRect(sc(7.2), sc(15.5), sc(9.6), sc(5.8), sc(3), sc(3));
				g.endFill();
				g.beginFill(0x141824);
				g.drawCircle(sc(8.6), sc(11), sc(2.4));
				g.drawCircle(sc(15.4), sc(11), sc(2.4));
				g.drawCircle(sc(12), sc(14.8), sc(1.2));
				g.drawRect(sc(9.2), sc(18), sc(1.2), sc(3.2));
				g.drawRect(sc(11.5), sc(18), sc(1.2), sc(3.2));
				g.drawRect(sc(13.8), sc(18), sc(1.2), sc(3.2));
				g.endFill();

			case 'heart':
				g.beginFill(0xFF335C);
				g.drawCircle(sc(7.8), sc(8.8), sc(5.2));
				g.drawCircle(sc(16.2), sc(8.8), sc(5.2));
				g.moveTo(sc(3.0), sc(10.6));
				g.lineTo(sc(12), sc(21.5));
				g.lineTo(sc(21.0), sc(10.6));
				g.endFill();
				g.beginFill(0xFF8AA3, 0.7);
				g.drawCircle(sc(6.6), sc(7.4), sc(1.7));
				g.endFill();

			case 'cool':
				g.beginFill(0xFFCB37);
				g.lineStyle(sc(1.1), 0xC98A00);
				g.drawCircle(sc(12), sc(12), sc(10));
				g.endFill();
				// cool shades
				g.lineStyle();
				g.beginFill(0x111827);
				g.drawRoundRect(sc(3.5), sc(7.5), sc(7.5), sc(5.2), sc(2.5), sc(2.5));
				g.drawRoundRect(sc(13.0), sc(7.5), sc(7.5), sc(5.2), sc(2.5), sc(2.5));
				g.drawRect(sc(10.5), sc(8.6), sc(3.0), sc(1.6));
				g.endFill();
				g.beginFill(0x60A5FA, 0.55);
				g.drawRect(sc(4.8), sc(8.5), sc(2.4), sc(1.4));
				g.drawRect(sc(14.3), sc(8.5), sc(2.4), sc(1.4));
				g.endFill();
				// smirk
				g.lineStyle(sc(1.8), 0x3A2400);
				g.moveTo(sc(8), sc(16.2));
				g.curveTo(sc(12.5), sc(18.5), sc(16.5), sc(15.2));

			case 'cry':
				g.beginFill(0xFFCB37);
				g.lineStyle(sc(1.1), 0xC98A00);
				g.drawCircle(sc(12), sc(12), sc(10));
				g.endFill();
				// waterfalls
				g.lineStyle();
				g.beginFill(0x38BDF8, 0.92);
				g.drawRoundRect(sc(6.2), sc(10.5), sc(3.0), sc(10.5), sc(2), sc(2));
				g.drawRoundRect(sc(14.8), sc(10.5), sc(3.0), sc(10.5), sc(2), sc(2));
				g.endFill();
				// closed sad eyes + open sob mouth
				g.lineStyle(sc(1.7), 0x3A2400);
				g.moveTo(sc(6), sc(10)); g.lineTo(sc(9.8), sc(10));
				g.moveTo(sc(14.2), sc(10)); g.lineTo(sc(18), sc(10));
				g.lineStyle();
				g.beginFill(0x5A2318);
				g.drawRoundRect(sc(9.2), sc(14.2), sc(5.6), sc(4.4), sc(3), sc(3));
				g.endFill();

			case 'crown':
				g.beginFill(0xFFD23F);
				g.lineStyle(sc(1.1), 0xB88200);
				g.moveTo(sc(3), sc(18.5));
				g.lineTo(sc(2.5), sc(7.5));
				g.lineTo(sc(7.5), sc(12.5));
				g.lineTo(sc(12), sc(5.0));
				g.lineTo(sc(16.5), sc(12.5));
				g.lineTo(sc(21.5), sc(7.5));
				g.lineTo(sc(21), sc(18.5));
				g.lineTo(sc(3), sc(18.5));
				g.endFill();
				g.lineStyle();
				g.beginFill(0xFF4769);
				g.drawCircle(sc(12), sc(15.2), sc(1.7));
				g.beginFill(0x38BDF8);
				g.drawCircle(sc(7), sc(15.4), sc(1.3));
				g.drawCircle(sc(17), sc(15.4), sc(1.3));
				g.endFill();

			case 'eyes':
				g.beginFill(0xFFFFFF);
				g.lineStyle(sc(1.1), 0x64748B);
				g.drawEllipse(sc(2.2), sc(5.0), sc(8.8), sc(14.0));
				g.drawEllipse(sc(13.0), sc(5.0), sc(8.8), sc(14.0));
				g.endFill();
				g.lineStyle();
				g.beginFill(0x0F172A);
				g.drawCircle(sc(5.4), sc(12.0), sc(2.6));
				g.drawCircle(sc(16.2), sc(12.0), sc(2.6));
				g.endFill();
				g.beginFill(0xFFFFFF);
				g.drawCircle(sc(4.6), sc(10.8), sc(0.9));
				g.drawCircle(sc(15.4), sc(10.8), sc(0.9));
				g.endFill();

			case 'angry':
				g.beginFill(0xEF4444);
				g.lineStyle(sc(1.1), 0x991B1B);
				g.drawCircle(sc(12), sc(12), sc(10));
				g.endFill();
				g.lineStyle(sc(2.0), 0x2B0A0A);
				g.moveTo(sc(6.5), sc(8.0)); g.lineTo(sc(10.5), sc(10.6));
				g.moveTo(sc(17.5), sc(8.0)); g.lineTo(sc(13.5), sc(10.6));
				g.lineStyle();
				g.beginFill(0x2B0A0A);
				g.drawCircle(sc(8.5), sc(11.8), sc(1.5));
				g.drawCircle(sc(15.5), sc(11.8), sc(1.5));
				g.endFill();
				g.lineStyle(sc(1.9), 0x2B0A0A);
				g.moveTo(sc(7.5), sc(17.4));
				g.curveTo(sc(12), sc(14.4), sc(16.5), sc(17.4));

			case 'music':
				g.beginFill(0xA855F7);
				g.drawRect(sc(8.5), sc(4.0), sc(10.5), sc(3.2));
				g.drawRect(sc(8.5), sc(4.0), sc(2.4), sc(13.2));
				g.drawRect(sc(16.6), sc(4.0), sc(2.4), sc(11.5));
				g.drawCircle(sc(7.2), sc(17.5), sc(3.4));
				g.drawCircle(sc(15.4), sc(15.8), sc(3.4));
				g.endFill();

			case 'star':
				g.beginFill(0xFDE047);
				g.lineStyle(sc(1.0), 0xCA8A04);
				g.moveTo(sc(12), sc(2));
				g.lineTo(sc(14.8), sc(9.2));
				g.lineTo(sc(22), sc(12));
				g.lineTo(sc(14.8), sc(14.8));
				g.lineTo(sc(12), sc(22));
				g.lineTo(sc(9.2), sc(14.8));
				g.lineTo(sc(2), sc(12));
				g.lineTo(sc(9.2), sc(9.2));
				g.lineTo(sc(12), sc(2));
				g.endFill();

			default: // 'ok'
				g.beginFill(0x22C55E);
				g.lineStyle(sc(1.1), 0x15803D);
				g.drawCircle(sc(12), sc(12), sc(10));
				g.endFill();
				g.lineStyle(sc(2.6), 0xFFFFFF);
				g.moveTo(sc(7.2), sc(12.2));
				g.lineTo(sc(10.6), sc(15.8));
				g.lineTo(sc(17.2), sc(8.4));
		}

		bmp.draw(shp, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, key, false);
		if (gfx != null)
		{
			gfx.persist = true;
			gfx.destroyOnNoUse = false;
			_gfxCache.set(key, gfx);
			_gfxOrder.remove(key);
			_gfxOrder.push(key);
			while (_gfxOrder.length > MAX_EMOJI_CACHE)
			{
				var oldKey = _gfxOrder.shift();
				var oldGfx = _gfxCache.get(oldKey);
				_gfxCache.remove(oldKey);
				if (oldGfx != null)
				{
					try
					{
						oldGfx.persist = false;
						oldGfx.destroyOnNoUse = true;
						backend.Paths.destroyGraphic(oldGfx);
					}
					catch (_:Dynamic) {}
				}
			}
		}
		return gfx;
	}
}
