package objects;

import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import states.PlayState;

class VSliceHoldCover extends FlxSprite
{
	static final COLOR_NAMES:Array<String> = ['Purple', 'Blue', 'Green', 'Red'];

	public var targetStrum:StrumNote = null;
	public var colorDirection:Int = 0;
	public var isPixel:Bool = false;
	public var isEnding:Bool = false;

	var _loadedColorDir:Int = -1;
	var _loadedPixel:Bool = false;
	var _loadedMono:Bool = false;
	var _loadedVSlicePath:String = null;
	var _isCustomVSliceCover:Bool = false;
	var _customCenterX:Float = 0.0;
	var _customCenterY:Float = 0.0;
	var _coverScale:Float = 1.0;

	public function new()
	{
		super(0, 0);
		animation.finishCallback = onAnimFinish;
	}

	static function getDesaturatedCoverFrames(isPx:Bool):FlxAtlasFrames
	{
		var baseKey = isPx ? 'vslice/pixelNoteHoldCover' : 'vslice/holdCoverPurple';
		var monoKey = '__vslice_holdcover_mono::' + baseKey;
		var monoGfx:FlxGraphic = Paths.currentTrackedAssets.get(monoKey);
		if (!Paths.isGraphicValid(monoGfx))
		{
			var srcGfx:FlxGraphic = Paths.image(baseKey, null, false);
			var srcRes = VSliceSustainTrail.resolveReadableBitmap(srcGfx);
			var src:BitmapData = srcRes.bmp;
			if (src == null || src.image == null || src.image.data == null)
			{
				if (srcRes.owned && src != null) try { src.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			var out = new BitmapData(src.width, src.height, true, 0x00000000);
			out.lock();
			for (y in 0...src.height)
			{
				for (x in 0...src.width)
				{
					var px:Int = src.getPixel32(x, y);
					var a:Int = (px >>> 24) & 0xFF;
					if (a == 0) continue;
					var r:Int = (px >> 16) & 0xFF;
					var g:Int = (px >> 8) & 0xFF;
					var b:Int = px & 0xFF;
					// peak-boosted luminance keeps bright highlights pure white for clean custom tinting
					var luma = Std.int(Math.min(255, Math.round(Math.max(r, Math.max(g, b)) * 0.65 + (r * 0.299 + g * 0.587 + b * 0.114) * 0.55)));
					out.setPixel32(x, y, (a << 24) | (luma << 16) | (luma << 8) | luma);
				}
			}
			out.unlock();
			if (srcRes.owned) try { src.dispose(); } catch (_:Dynamic) {}
			monoGfx = Paths.cacheBitmap(monoKey, null, out, false, monoKey);
		}
		else if (!Paths.localTrackedAssets.contains(monoKey))
		{
			Paths.localTrackedAssets.push(monoKey);
		}
		if (!Paths.isGraphicValid(monoGfx)) return null;
		var xmlPath:String = Paths.getPath('images/$baseKey.xml', TEXT);
		var xmlText:String = Paths.readText(xmlPath);
		if (xmlText == null) return null;
		return FlxAtlasFrames.fromSparrow(monoGfx, xmlText);
	}

	public function startFor(strum:StrumNote, colorDir:Int, trackedScale:Float, ?customTint:Null<Int> = null)
	{
		revive();
		targetStrum = strum;
		colorDirection = colorDir % 4;
		isPixel = PlayState.isPixelStage;
		isEnding = false;
		visible = true;
		alpha = 1.0;

		var vsHc:Dynamic = null;
		var vsHcPath:String = null;
		var vsHcPixel = false;
		var vsHcScale = 0.0;
		if (backend.VSliceModCompat.isActive())
		{
			var vsSt:Dynamic = backend.VSliceModCompat.getActiveNoteStyleAssets();
			if (vsSt != null && vsSt.holdCovers != null)
			{
				var arr:Array<Dynamic> = cast vsSt.holdCovers;
				if (colorDirection < arr.length && arr[colorDirection] != null)
				{
					vsHc = arr[colorDirection];
					vsHcPath = Std.string(vsHc.assetPath);
					vsHcPixel = (vsSt.holdCoverIsPixel == true);
					if (vsSt.holdCoverScale != null)
					{
						var sc:Float = Std.parseFloat(Std.string(vsSt.holdCoverScale));
						if (!Math.isNaN(sc) && sc > 0) vsHcScale = sc;
					}
				}
			}
		}

		var useMonoTint:Bool = (vsHc == null && customTint != null);
		var maniaRatio:Float = isPixel ? trackedScale : (trackedScale / 0.7);
		if (_loadedColorDir != colorDirection || _loadedPixel != isPixel || _loadedMono != useMonoTint || _loadedVSlicePath != vsHcPath || frames == null)
		{
			_loadedColorDir = colorDirection;
			_loadedPixel = isPixel;
			_loadedMono = useMonoTint;
			_loadedVSlicePath = vsHcPath;
			var loadedCustomVSlice = false;
			if (vsHc != null && vsHcPath != null)
			{
				var vsFrames = Paths.getSparrowAtlas(vsHcPath);
				if (vsFrames != null)
				{
					frames = vsFrames;
					animation.addByPrefix('start', Std.string(vsHc.start), 24, false);
					animation.addByPrefix('hold', Std.string(vsHc.hold), 24, true);
					animation.addByPrefix('end', Std.string(vsHc.end), 24, false);
					antialiasing = !vsHcPixel && backend.ClientPrefs.data.antialiasing;
					loadedCustomVSlice = true;
				}
			}
			if (!loadedCustomVSlice && useMonoTint)
			{
				var monoFrames = getDesaturatedCoverFrames(isPixel);
				if (monoFrames != null)
				{
					frames = monoFrames;
					if (isPixel)
					{
						animation.addByPrefix('start', 'loop0000', 24, false);
						animation.addByPrefix('hold', 'loop', 24, true);
						animation.addByPrefix('end', 'explode', 24, false);
						antialiasing = false;
					}
					else
					{
						animation.addByPrefix('start', 'holdCoverStartPurple', 24, false);
						animation.addByPrefix('hold', 'holdCoverPurple', 24, true);
						animation.addByPrefix('end', 'holdCoverEndPurple', 24, false);
						antialiasing = backend.ClientPrefs.data.antialiasing;
					}
				}
				else
				{
					useMonoTint = false;
					_loadedMono = false;
				}
			}

			if (!loadedCustomVSlice && !useMonoTint)
			{
				if (isPixel)
				{
					frames = Paths.getSparrowAtlas('vslice/pixelNoteHoldCover');
					animation.addByPrefix('start', 'loop0000', 24, false);
					animation.addByPrefix('hold', 'loop', 24, true);
					animation.addByPrefix('end', 'explode', 24, false);
					antialiasing = false;
				}
				else
				{
					var col:String = COLOR_NAMES[colorDirection];
					frames = Paths.getSparrowAtlas('vslice/holdCover' + col);
					animation.addByPrefix('start', 'holdCoverStart' + col, 24, false);
					animation.addByPrefix('hold', 'holdCover' + col, 24, true);
					animation.addByPrefix('end', 'holdCoverEnd' + col, 24, false);
					antialiasing = backend.ClientPrefs.data.antialiasing;
				}
			}
		}

		color = useMonoTint ? customTint : FlxColor.WHITE;

		_isCustomVSliceCover = (vsHc != null && vsHcPath != null);
		_coverScale = (_isCustomVSliceCover && vsHcScale > 0) ? (vsHcScale * maniaRatio) : (isPixel ? (6.0 * maniaRatio) : maniaRatio);
		scale.set(_coverScale, _coverScale);
		updateHitbox();

		_customCenterX = width * 0.5;
		_customCenterY = height * 0.5;
		if (_isCustomVSliceCover)
		{
			// measure the actual visible artwork center of the 'hold' frame (handles tall 'end' explosion padding
			// AND Sparrow rotated="true" frames whose atlas width/height are swapped relative to unrotated display space)
			animation.play('hold', true);
			if (frame != null && frame.frame != null)
			{
				var isRotated = (frame.angle != flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0);
				var visW:Float = isRotated ? frame.frame.height : frame.frame.width;
				var visH:Float = isRotated ? frame.frame.width : frame.frame.height;
				_customCenterX = (frame.offset.x + visW * 0.5) * _coverScale;
				_customCenterY = (frame.offset.y + visH * 0.5) * _coverScale;
			}
		}

		animation.play('start', true);
		syncPosition();
	}

	public function syncPosition()
	{
		if (targetStrum == null) return;
		var strumCenterX = targetStrum.x + targetStrum.width * 0.5;
		var strumCenterY = targetStrum.y + targetStrum.height * 0.5;
		if (_isCustomVSliceCover)
		{
			x = strumCenterX - _customCenterX;
			y = strumCenterY - _customCenterY;
		}
		else if (isPixel)
		{
			// pixelNoteHoldCover.xml: frameX=-56, width=36 -> visual center X=74
			x = strumCenterX - 74.0 * _coverScale;
			y = strumCenterY - 26.0 * _coverScale;
		}
		else
		{
			// holdCover*.xml: frameX=-111, width=93 -> visual center X=157.5
			x = strumCenterX - 157.5 * _coverScale;
			y = strumCenterY - 153.5 * _coverScale;
		}
		alpha = targetStrum.alpha;
	}

	public function playEnd()
	{
		if (!alive || isEnding) return;
		isEnding = true;
		animation.play('end', true);
	}

	function onAnimFinish(name:String)
	{
		if (name == 'start' && !isEnding)
		{
			animation.play('hold', true);
		}
		else if (name == 'end')
		{
			kill();
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (alive && targetStrum != null)
			syncPosition();
	}

	override public function kill()
	{
		super.kill();
		visible = false;
		_cameras = null;
		isEnding = false;
		targetStrum = null;
	}
}
