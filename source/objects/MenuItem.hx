package objects;

import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

class MenuItem extends FlxSprite
{
	public var targetY:Float = 0;

	public function new(x:Float, y:Float, weekName:String = '', ?fallbackTitle:String = '', ?directGraphic:FlxGraphic = null)
	{
		super(x, y);
		var graphic:FlxGraphic = Paths.isGraphicValid(directGraphic) ? directGraphic : loadStoryMenuGraphic(weekName);
		if (graphic != null)
		{
			loadGraphic(graphic);
			if (Paths.isGraphicValid(directGraphic) && (width > 390 || height > 155))
			{
				var fitScale:Float = Math.min(390.0 / width, 155.0 / height);
				scale.set(fitScale, fitScale);
				updateHitbox();
			}
		}
		else
			loadFallbackBanner(fallbackTitle, weekName);

		antialiasing = ClientPrefs.data.antialiasing;
		//trace('Test added: ' + WeekData.getWeekNumber(weekNum) + ' (' + weekNum + ')');
	}

	private static function loadStoryMenuGraphic(weekName:String):FlxGraphic
	{
		if (weekName == null || weekName.trim().length == 0)
			return null;

		var gfx:FlxGraphic = Paths.image('storymenu/' + weekName);
		if (Paths.isGraphicValid(gfx))
			return gfx;

		var namesToTry:Array<String> = [weekName];
		if (weekName.contains('/'))
		{
			var leaf = weekName.substr(weekName.lastIndexOf('/') + 1);
			if (leaf.length > 0)
			{
				namesToTry.push(leaf);
				gfx = Paths.image('storymenu/' + leaf);
				if (Paths.isGraphicValid(gfx))
					return gfx;
			}
		}

		#if MODS_ALLOWED
		var dirs:Array<String> = [];
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			dirs.push(Paths.mods(Mods.currentModDirectory + '/images/storymenu/'));
		for (mod in Mods.getGlobalMods())
			dirs.push(Paths.mods(mod + '/images/storymenu/'));
		dirs.push(Paths.mods('images/storymenu/'));

		for (dir in dirs)
		{
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir))
				continue;

			var entries:Array<String> = null;
			try entries = FileSystem.readDirectory(dir) catch (_:Dynamic) entries = null;
			if (entries == null) continue;

			for (target in namesToTry)
			{
				var targetLower = (target + '.png').toLowerCase();
				for (entry in entries)
				{
					if (entry.toLowerCase() == targetLower)
					{
						var fullPath:String = dir + entry;
						if (FileSystem.exists(fullPath) && !FileSystem.isDirectory(fullPath))
						{
							var bmp:BitmapData = try BitmapData.fromFile(fullPath) catch (_:Dynamic) null;
							if (bmp != null)
							{
								var relKey = 'images/storymenu/' + target + '.png';
								var cacheKey:String = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
									? '${Mods.currentModDirectory}::$relKey' : relKey;
								var cached:FlxGraphic = Paths.cacheBitmap(relKey, null, bmp, false, cacheKey);
								if (Paths.isGraphicValid(cached))
									return cached;
							}
						}
					}
				}
			}
		}
		#end

		return null;
	}

	private function loadFallbackBanner(fallbackTitle:String, weekName:String)
	{
		var label:String = (fallbackTitle != null && fallbackTitle.trim().length > 0)
			? fallbackTitle.trim()
			: ((weekName != null && weekName.trim().length > 0) ? weekName.trim() : 'WEEK');
		if (label.contains('/'))
			label = label.substr(label.lastIndexOf('/') + 1);
		label = label.toUpperCase();
		if (label.length > 26)
			label = label.substr(0, 25) + '...';

		var tmp = new FlxText(0, 0, 0, label, 38);
		tmp.setFormat(Paths.font('vcr.ttf'), 38, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		tmp.borderSize = 3;
		tmp.drawFrame(true);

		var srcBmp:BitmapData = (tmp.framePixels != null) ? tmp.framePixels : ((tmp.graphic != null) ? tmp.graphic.bitmap : null);
		if (srcBmp != null && srcBmp.width > 0 && srcBmp.height > 0)
		{
			var outW = Std.int(Math.max(220, Math.min(540, srcBmp.width + 16)));
			var outH = 86;
			var outBmp = new BitmapData(outW, outH, true, 0x00000000);
			var s = Math.min(1.0, Math.min((outW - 12) / srcBmp.width, (outH - 8) / srcBmp.height));
			var mat = new Matrix();
			mat.scale(s, s);
			mat.translate((outW - srcBmp.width * s) * 0.5, (outH - srcBmp.height * s) * 0.5);
			outBmp.draw(srcBmp, mat, null, null, null, true);
			loadGraphic(outBmp, false, 0, 0, true);
		}
		else
		{
			makeGraphic(360, 86, FlxColor.TRANSPARENT);
		}
		tmp.destroy();
	}

	public var isFlashing(default, set):Bool = false;
	private var _flashingElapsed:Float = 0;
	final _flashColor = 0xFF33FFFF;
	final flashes_ps:Int = 6;

	public function set_isFlashing(value:Bool = true):Bool
	{
		isFlashing = value;
		_flashingElapsed = 0;
		color = (isFlashing) ? _flashColor : FlxColor.WHITE;
		return isFlashing;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (isFlashing)
		{
			_flashingElapsed += elapsed;
			color = (Math.floor(_flashingElapsed * FlxG.updateFramerate * flashes_ps) % 2 == 0) ? _flashColor : FlxColor.WHITE;
		}
	}
}
