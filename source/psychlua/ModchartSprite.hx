package psychlua;

import flixel.FlxCamera;
import flixel.graphics.frames.FlxFrame.FlxFrameAngle;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.math.FlxRect;
import flixel.system.FlxAssets.FlxGraphicAsset;
import flixel.util.FlxColor;

class ModchartSprite extends FlxSprite
{
	public var animOffsets:Map<String, Array<Float>> = new Map<String, Array<Float>>();
	public var _luaImageKey:String = null;
	public var missingLuaImage:Bool = false;

	// virtual solid-color backing: turns giant flat makeGraphic(5000, 5000,...) (~200 MB CPU+VRAM)
	// into a shared 4x4 (64-byte) texture with identical scale/hitbox/shader/screenCenter math
	var _virtualSolidScaleX:Float = 1.0;
	var _virtualSolidScaleY:Float = 1.0;
	var _virtualSolidColor:FlxColor = FlxColor.WHITE;
	var _inVirtualMakeGraphic:Bool = false;

	public function new(?x:Float = 0, ?y:Float = 0)
	{
		super(x, y);
		antialiasing = ClientPrefs.data.antialiasing;
	}

	override public function makeGraphic(Width:Int, Height:Int, Color:FlxColor = FlxColor.WHITE, Unique:Bool = false, ?Key:String):FlxSprite
	{
		if (missingLuaImage)
		{
			missingLuaImage = false;
			visible = true;
		}
		var area:Float = (Width > 0 && Height > 0) ? (Width * 1.0 * Height) : 0.0;
		if (!Unique && clipRect == null && area >= 262144.0)
		{
			_inVirtualMakeGraphic = true;
			super.makeGraphic(4, 4, Color, false, '__uli_solid4_' + StringTools.hex(Color, 8));
			_inVirtualMakeGraphic = false;

			_virtualSolidColor = Color;
			_virtualSolidScaleX = Width / 4.0;
			_virtualSolidScaleY = Height / 4.0;
			frameWidth = Width;
			frameHeight = Height;
			_halfSize.set(0.5 * Width, 0.5 * Height);
			resetSize();
			width = Width;
			height = Height;
			centerOrigin();
			offset.set(0, 0);
			return this;
		}
		_virtualSolidScaleX = 1.0;
		_virtualSolidScaleY = 1.0;
		return super.makeGraphic(Width, Height, Color, Unique, Key);
	}

	override public function loadGraphic(Graphic:FlxGraphicAsset, Animated:Bool = false, Width:Int = 0, Height:Int = 0, Unique:Bool = false, ?Key:String):FlxSprite
	{
		if (Graphic != null && missingLuaImage)
		{
			missingLuaImage = false;
			visible = true;
		}
		_virtualSolidScaleX = 1.0;
		_virtualSolidScaleY = 1.0;
		return super.loadGraphic(Graphic, Animated, Width, Height, Unique, Key);
	}

	override function set_frames(Frames:FlxFramesCollection):FlxFramesCollection
	{
		if (!_inVirtualMakeGraphic)
		{
			_virtualSolidScaleX = 1.0;
			_virtualSolidScaleY = 1.0;
		}
		return super.set_frames(Frames);
	}

	override function set_clipRect(rect:FlxRect):FlxRect
	{
		if (rect != null && (_virtualSolidScaleX != 1.0 || _virtualSolidScaleY != 1.0))
		{
			// Materialize a bounded real bitmap if a mod ever clips a huge solid graphic
			var rw = Std.int(Math.max(1, Math.min(1024, frameWidth)));
			var rh = Std.int(Math.max(1, Math.min(1024, frameHeight)));
			var origSX:Float = scale.x;
			var origSY:Float = scale.y;
			var origW:Float = frameWidth;
			var origH:Float = frameHeight;
			_virtualSolidScaleX = 1.0;
			_virtualSolidScaleY = 1.0;
			super.makeGraphic(rw, rh, _virtualSolidColor, false, '__uli_solidm_${rw}x${rh}_' + StringTools.hex(_virtualSolidColor, 8));
			scale.set(origSX * (origW / rw), origSY * (origH / rh));
		}
		return super.set_clipRect(rect);
	}

	override public function isSimpleRender(?camera:FlxCamera):Bool
	{
		if (_virtualSolidScaleX != 1.0 || _virtualSolidScaleY != 1.0)
			return false;
		return super.isSimpleRender(camera);
	}

	@:noCompletion
	override function drawComplex(camera:FlxCamera)
	{
		if (_virtualSolidScaleX == 1.0 && _virtualSolidScaleY == 1.0)
		{
			super.drawComplex(camera);
			return;
		}

		_frame.prepareMatrix(_matrix, FlxFrameAngle.ANGLE_0, checkFlipX(), checkFlipY());
		_matrix.scale(_virtualSolidScaleX, _virtualSolidScaleY);
		_matrix.translate(-origin.x, -origin.y);
		_matrix.scale(scale.x, scale.y);

		if (bakedRotationAngle <= 0)
		{
			updateTrig();

			if (angle != 0)
				_matrix.rotateWithTrig(_cosAngle, _sinAngle);
		}

		getScreenPosition(_point, camera).subtractPoint(offset);
		_point.add(origin.x, origin.y);
		_matrix.translate(_point.x, _point.y);

		if (isPixelPerfectRender(camera))
		{
			_matrix.tx = Math.floor(_matrix.tx);
			_matrix.ty = Math.floor(_matrix.ty);
		}

		camera.drawPixels(_frame, framePixels, _matrix, colorTransform, blend, antialiasing, shader);
	}

	public function playAnim(name:String, forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0)
	{
		animation.play(name, forced, reverse, startFrame);
		
		var daOffset = animOffsets.get(name);
		if (animOffsets.exists(name)) offset.set(daOffset[0], daOffset[1]);
	}

	public function addOffset(name:String, x:Float, y:Float)
	{
		animOffsets.set(name, [x, y]);
	}

	public function makeSolidColor(w:Float = 1, h:Float = 1, color:flixel.util.FlxColor = 0xFFFFFFFF):ModchartSprite
	{
		makeGraphic(Std.int(Math.max(1, w)), Std.int(Math.max(1, h)), color);
		return this;
	}

	public function loadSparrow(key:String):ModchartSprite
	{
		if (key != null && key.length > 0)
		{
			var atlas = backend.Paths.getSparrowAtlas(key);
			if (atlas != null)
			{
				frames = atlas;
				_luaImageKey = key;
			}
		}
		return this;
	}

	public function loadTexture(key:String):ModchartSprite
	{
		if (key != null && key.length > 0)
		{
			var g = backend.VSliceModCompat.resolveStageTextureFallback(key, _luaImageKey);
			if (g != null)
			{
				var prevSX:Float = scale.x;
				var prevSY:Float = scale.y;
				loadGraphic(g);
				scale.set(prevSX, prevSY);
				updateHitbox();
				if (_luaImageKey == null || _luaImageKey.length == 0)
					_luaImageKey = key;
			}
		}
		return this;
	}

	override function set_angle(Value:Float):Float
	{
		if (animation == null)
			return angle = Value;
		return super.set_angle(Value);
	}

	#if (!flash && sys)
	public function setFloat(name:String, val:Float)
	{
		if (shader != null && Std.isOfType(shader, flixel.addons.display.FlxRuntimeShader))
			cast(shader, flixel.addons.display.FlxRuntimeShader).setFloat(name, val);
	}

	public function setInt(name:String, val:Int)
	{
		if (shader != null && Std.isOfType(shader, flixel.addons.display.FlxRuntimeShader))
			cast(shader, flixel.addons.display.FlxRuntimeShader).setInt(name, val);
	}

	public function setBool(name:String, val:Bool)
	{
		if (shader != null && Std.isOfType(shader, flixel.addons.display.FlxRuntimeShader))
			cast(shader, flixel.addons.display.FlxRuntimeShader).setBool(name, val);
	}
	#end

	override public function destroy()
	{
		FlxTween.cancelTweensOf(this);
		super.destroy();
	}
}
