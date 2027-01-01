package objects;

import openfl.utils.Assets;
import haxe.Json;

typedef MenuCharacterFile = {
	var image:String;
	var scale:Float;
	var position:Array<Int>;
	var idle_anim:String;
	var confirm_anim:String;
	var flipX:Bool;
	var antialiasing:Null<Bool>;
}

class MenuCharacter extends FlxSprite
{
	public var character:String;
	public var hasConfirmAnimation:Bool = false;
	public var baseX:Float = 0;
	public var baseY:Float = 0;
	private static var DEFAULT_CHARACTER:String = 'bf';

	public function new(x:Float, character:String = 'bf')
	{
		super(x);
		baseX = x;
		baseY = y;

		changeCharacter(character);
	}

	public function changeCharacter(?character:String = 'bf') {
		if(character == null) character = '';
		if(character == this.character) return;

		this.character = character;
		visible = true;

		var dontPlayAnim = false;
		scale.set(1, 1);
		updateHitbox();
		setPosition(baseX, baseY);
		
		color = FlxColor.WHITE;
		alpha = 1;

		hasConfirmAnimation = false;
		switch(character) {
			case '':
				visible = false;
				dontPlayAnim = true;
			default:
				var characterPath = 'images/menucharacters/' + character + '.json';

				var path:String = Paths.getPath(characterPath, TEXT);
				if (!Paths.anyExists(path))
				{
					path = Paths.getSharedPath('characters/' + DEFAULT_CHARACTER + '.json'); //If a character couldn't be found, change him to BF just to prevent a crash
					color = FlxColor.BLACK;
					alpha = 0.6;
				}

				var charFile:MenuCharacterFile = null;
				try
				{
					charFile = Json.parse(Paths.readText(path));
				}
				catch(e:Dynamic)
				{
					trace('Error loading menu character file of "$character": $e');
				}

				frames = Paths.getSparrowAtlas('menucharacters/' + charFile.image);
				animation.addByPrefix('idle', charFile.idle_anim, 24);

				var confirmAnim:String = charFile.confirm_anim;
				if(confirmAnim != null && confirmAnim.length > 0 && confirmAnim != charFile.idle_anim)
				{
					animation.addByPrefix('confirm', confirmAnim, 24, false);
					if (animation.getByName('confirm') != null) //check for invalid animation
						hasConfirmAnimation = true;
				}
				flipX = (charFile.flipX == true);

				if(charFile.scale != 1)
				{
					scale.set(charFile.scale, charFile.scale);
					updateHitbox();
				}
				offset.set(charFile.position[0], charFile.position[1]);
				animation.play('idle');

				antialiasing = (charFile.antialiasing != false && ClientPrefs.data.antialiasing);
		}
	}

	public function applyVSliceProp(prop:Dynamic, modBaseDir:String, modFolder:String, keyedToTransparentInk:Bool = false)
	{
		if (prop == null)
		{
			changeCharacter('');
			return;
		}
		var assetPath:String = (prop.assetPath != null) ? Std.string(prop.assetPath).trim() : '';
		var propAlpha:Float = (prop.alpha != null && !Math.isNaN(Std.parseFloat(Std.string(prop.alpha))))
			? Std.parseFloat(Std.string(prop.alpha)) : 1.0;

		var atlas = (assetPath.length > 0) ? backend.VSliceModCompat.loadModSparrowAtlas(modBaseDir, modFolder, assetPath) : null;
		if (atlas == null)
		{
			var slashIdx:Int = assetPath.lastIndexOf('/');
			var leafId:String = (slashIdx >= 0) ? assetPath.substr(slashIdx + 1) : assetPath;
			var colonIdx:Int = leafId.indexOf(':');
			if (colonIdx >= 0) leafId = leafId.substr(colonIdx + 1);
			if (leafId == 'bf' || leafId == 'gf' || leafId == 'dad' || leafId == 'pico' || leafId == 'spooky' || leafId == 'parents' || leafId == 'mom' || leafId == 'senpai' || leafId == 'tankman')
			{
				changeCharacter(leafId);
				if (keyedToTransparentInk && propAlpha > 0.001 && frames != null && frames.parent != null && frames.parent.bitmap != null)
					applyYellowKeyInk(leafId);
			}
			else
			{
				changeCharacter('');
			}
			alpha = propAlpha;
			visible = (propAlpha > 0.001) && (this.character != '');
			return;
		}

		this.character = '__vslice__:' + modFolder + ':' + assetPath;
		visible = (propAlpha > 0.001);
		color = FlxColor.WHITE;
		alpha = propAlpha;
		hasConfirmAnimation = false;
		scale.set(1, 1);
		frames = atlas;
		animation.destroyAnimations();

		var anims:Array<Dynamic> = (prop.animations != null && Std.isOfType(prop.animations, Array)) ? cast prop.animations : [];
		var firstAnim:String = null;
		for (a in anims)
		{
			if (a == null || a.name == null || a.prefix == null) continue;
			var aName:String = Std.string(a.name).trim();
			var aPref:String = Std.string(a.prefix);
			var aFps:Int = (a.frameRate != null && Std.int(a.frameRate) > 0) ? Std.int(a.frameRate) : 24;
			var aLoop:Bool = (a.looped == true);
			if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
			{
				var idxs:Array<Int> = [for (v in (cast a.frameIndices : Array<Dynamic>)) Std.int(v)];
				animation.addByIndices(aName, aPref, idxs, '', aFps, aLoop);
			}
			else
			{
				animation.addByPrefix(aName, aPref, aFps, aLoop);
			}
			if (firstAnim == null) firstAnim = aName;
			if (aName == 'confirm') hasConfirmAnimation = true;
		}
		if (firstAnim != null)
			animation.play(animation.exists('idle') ? 'idle' : (animation.exists('danceLeft') ? 'danceLeft' : firstAnim), true);

		flipX = (prop.flipX == true);
		var sc:Float = (prop.scale != null && !Math.isNaN(Std.parseFloat(Std.string(prop.scale))))
			? Std.parseFloat(Std.string(prop.scale)) : 1.0;
		if (sc <= 0) sc = 1.0;
		scale.set(sc, sc);
		updateHitbox();

		// Preserve updateHitbox()'s scale-centering offset; position prop cleanly inside the 386px banner band.
		setPosition(baseX + (280.0 - width) * 0.5, baseY + (360.0 - height) * 0.5);
		antialiasing = (prop.isPixel != true && ClientPrefs.data.antialiasing);
	}

	function applyYellowKeyInk(charId:String)
	{
		var curGfx = frames.parent;
		var cacheKey = 'menuchar_ink_' + charId + '_' + curGfx.key;
		var inkGfx = Paths.currentTrackedAssets.get(cacheKey);
		if (!Paths.isGraphicValid(inkGfx))
		{
			var src = curGfx.bitmap;
			var w = src.width;
			var h = src.height;
			var dst = new openfl.display.BitmapData(w, h, true, 0x00000000);
			var rect = new openfl.geom.Rectangle(0, 0, w, h);
			var bytes = src.getPixels(rect);
			if (bytes != null)
			{
				var len:Int = w * h * 4;
				var i = 0;
				while (i + 3 < len)
				{
					var a = bytes[i];
					var r = bytes[i + 1];
					var g = bytes[i + 2];
					var b = bytes[i + 3];
					if (a > 0)
					{
						// Base Menu_BF / Menu_GF are pure black ink over yellow (248, 206, 80);
						// invert luminance along red channel to recover clean alpha-blended ink.
						var isYellowShade = (r >= g && g >= b && (r - b) >= 6);
						if (isYellowShade || (r < 24 && g < 24 && b < 24))
						{
							var inv:Float = 1.0 - (r / 248.0);
							if (inv < 0.0) inv = 0.0;
							if (inv > 1.0) inv = 1.0;
							var outA:Int = Std.int(Math.round(inv * a));
							bytes[i] = outA;
							bytes[i + 1] = 0;
							bytes[i + 2] = 0;
							bytes[i + 3] = 0;
						}
					}
					i += 4;
				}
				bytes.position = 0;
				dst.setPixels(rect, bytes);
				inkGfx = Paths.cacheBitmap(cacheKey, null, dst, false, cacheKey);
			}
		}
		if (Paths.isGraphicValid(inkGfx))
		{
			var prevFrames = frames;
			var newFrames = new flixel.graphics.frames.FlxAtlasFrames(inkGfx);
			for (fr in prevFrames.frames)
				newFrames.pushFrame(fr.copyTo());
			var curAnimName:String = (animation.curAnim != null) ? animation.curAnim.name : 'idle';
			var prevAnims = animation.getNameList();
			var saved:Array<{name:String, idx:Array<Int>, fps:Float, loop:Bool}> = [];
			for (an in prevAnims)
			{
				var ao = animation.getByName(an);
				if (ao != null)
					saved.push({name: an, idx: ao.frames.copy(), fps: ao.frameRate, loop: ao.looped});
			}
			frames = newFrames;
			this.character = '__vslice_ink__:' + charId;
			animation.destroyAnimations();
			for (s in saved)
				animation.add(s.name, s.idx, s.fps, s.loop);
			if (animation.exists(curAnimName))
				animation.play(curAnimName, true);
		}
	}
}
