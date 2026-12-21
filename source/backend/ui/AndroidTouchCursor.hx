package backend.ui;

#if android
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.input.touch.FlxTouch;
import flixel.math.FlxAngle;
import flixel.math.FlxPoint;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.BlendMode;
import openfl.display.CapsStyle;
import openfl.display.JointStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;
import openfl.geom.Matrix;

class AndroidTouchCursor extends FlxTypedSpriteGroup<AndroidTouchOrb>
{
	public static var enabled(default, set):Bool = true;

	static var instance:AndroidTouchCursor = null;
	static var pointerCamera:FlxCamera = null;
	static var _initialized:Bool = false;

	static function ensurePointerCameraOnTop()
	{
		if (instance == null || FlxG.game == null || FlxG.cameras == null || FlxG.cameras.list == null || FlxG.cameras.list.length == 0)
			return;
		try
		{
			if (pointerCamera == null || !pointerCamera.exists || !FlxG.cameras.list.contains(pointerCamera))
			{
				pointerCamera = new FlxCamera();
				pointerCamera.bgColor = FlxColor.TRANSPARENT;
				FlxG.cameras.add(pointerCamera, false);
				instance.cameras = [pointerCamera];
			}
			var lastCam = FlxG.cameras.list[FlxG.cameras.list.length - 1];
			if (lastCam != pointerCamera)
			{
				FlxG.cameras.list.remove(pointerCamera);
				if (pointerCamera.flashSprite != null)
				{
					if (FlxG.game.contains(pointerCamera.flashSprite))
						FlxG.game.removeChild(pointerCamera.flashSprite);
					@:privateAccess
					var inputIdx:Int = (FlxG.game._inputContainer != null && FlxG.game.contains(FlxG.game._inputContainer))
						? FlxG.game.getChildIndex(FlxG.game._inputContainer)
						: FlxG.game.numChildren;
					if (inputIdx < 0 || inputIdx > FlxG.game.numChildren)
						inputIdx = FlxG.game.numChildren;
					FlxG.game.addChildAt(pointerCamera.flashSprite, inputIdx);
				}
				FlxG.cameras.list.push(pointerCamera);
			}
		}
		catch (e:Dynamic)
		{
			trace('[AndroidTouchCursor] Camera sync skipped: $e');
		}
	}

	public static var idleGraphic(default, null):FlxGraphic = null;
	public static var moveGraphic(default, null):FlxGraphic = null;

	public function new()
	{
		super();
	}

	static function ensureGraphics()
	{
		if (idleGraphic != null && idleGraphic.bitmap != null && @:privateAccess idleGraphic.bitmap.__isValid
			&& moveGraphic != null && moveGraphic.bitmap != null && @:privateAccess moveGraphic.bitmap.__isValid)
			return;

		var sz = 64;
		var half = sz * 0.5;

		// idle purple orb (compact glowing lavender-purple ball + rim)
		var shIdle = new Shape();
		var g = shIdle.graphics;
		// soft outer purple halo
		g.beginFill(0x7B5CFF, 0.22);
		g.drawCircle(half, half, 20.0);
		g.endFill();
		g.beginFill(0x8D6BFF, 0.38);
		g.drawCircle(half, half, 14.5);
		g.endFill();
		// main glowing purple orb core
		g.lineStyle(2.4, 0xE2D6FF, 0.95, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.beginFill(0x7E57FF, 0.92);
		g.drawCircle(half, half, 10.5);
		g.endFill();
		g.lineStyle();
		g.beginFill(0xFFFFFF, 0.55);
		g.drawCircle(half - 3.0, half - 3.0, 3.0);
		g.endFill();

		var bmpIdle = new BitmapData(sz, sz, true, 0x00000000);
		bmpIdle.draw(shIdle, new Matrix(), null, null, null, true);
		idleGraphic = FlxGraphic.fromBitmapData(bmpIdle, false, '__uli_android_touch_orb_idle__');
		idleGraphic.persist = true;
		idleGraphic.destroyOnNoUse = false;

		// moving directional orb + V-Slice chevron pointing left
		var shMove = new Shape();
		var gm = shMove.graphics;
		// soft halo
		gm.beginFill(0x7B5CFF, 0.20);
		gm.drawCircle(half + 4.0, half, 18.0);
		gm.endFill();
		// orb core shifted slightly behind chevron
		gm.lineStyle(2.2, 0xE2D6FF, 0.95, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		gm.beginFill(0x7E57FF, 0.90);
		gm.drawCircle(half + 4.0, half, 9.5);
		gm.endFill();
		// directional chevron pointing left (matches FlxAngle.angleBetweenPoint orientation)
		gm.lineStyle(2.4, 0xE9E0FF, 0.96, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		gm.beginFill(0x9A78FF, 0.85);
		gm.moveTo(half - 20.0, half);
		gm.lineTo(half - 5.0, half - 13.0);
		gm.lineTo(half - 10.0, half);
		gm.lineTo(half - 5.0, half + 13.0);
		gm.lineTo(half - 20.0, half);
		gm.endFill();

		var bmpMove = new BitmapData(sz, sz, true, 0x00000000);
		bmpMove.draw(shMove, new Matrix(), null, null, null, true);
		moveGraphic = FlxGraphic.fromBitmapData(bmpMove, false, '__uli_android_touch_orb_move__');
		moveGraphic.persist = true;
		moveGraphic.destroyOnNoUse = false;
	}

	public static function initialize()
	{
		if (_initialized) return;
		_initialized = true;

		if (FlxG.mouse != null)
		{
			FlxG.mouse.visible = false;
			if (FlxG.mouse.cursorContainer != null)
				FlxG.mouse.cursorContainer.visible = false;
		}

		// wait until FlxGame.create has finished adding _inputContainer and initial state cameras
		function onPostSwitch()
		{
			try
			{
				ensureGraphics();
				if (instance == null)
				{
					instance = new AndroidTouchCursor();
					FlxG.plugins.addPlugin(instance);
				}
				ensurePointerCameraOnTop();
			}
			catch (e:Dynamic)
			{
				trace('[AndroidTouchCursor] postStateSwitch skipped: $e');
			}
		}

		FlxG.signals.preStateSwitch.add(function()
		{
			if (instance != null) instance.removeAll(true);
			pointerCamera = null;
		});
		FlxG.signals.postStateSwitch.add(onPostSwitch);
	}

	override public function update(elapsed:Float)
	{
		// keep desktop mouse arrow hidden on Android touchscreens
		if (FlxG.mouse != null)
		{
			if (FlxG.mouse.visible) FlxG.mouse.visible = false;
			if (FlxG.mouse.cursorContainer != null && FlxG.mouse.cursorContainer.visible)
				FlxG.mouse.cursorContainer.visible = false;
		}

		super.update(elapsed);
		if (!backend.ClientPrefs.data.touchRipple)
		{
			if (members.length > 0) removeAll(true);
			return;
		}
		ensurePointerCameraOnTop();
		if (pointerCamera == null || !pointerCamera.exists) return;

		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (touch == null) continue;
			var pointer:AndroidTouchOrb = findPointerByTouchId(touch.touchPointID);
			if (pointer == null && (touch.justPressed || touch.pressed))
			{
				ensureGraphics();
				pointer = recycle(AndroidTouchOrb);
				pointer.initTouch(touch.touchPointID);
				add(pointer);
			}
			if (pointer != null)
				pointer.updateFromTouch(touch, pointerCamera, elapsed);
		}
		#end

		for (pointer in members)
		{
			if (pointer == null || !pointer.alive) continue;
			if (pointer.touchId == -2)
			{
				pointer.fadeOutElapsed += elapsed;
				if (pointer.fadeOutElapsed >= 0.45)
				{
					FlxTween.cancelTweensOf(pointer);
					FlxTween.cancelTweensOf(pointer.scale);
					pointer.kill();
					remove(pointer, true);
				}
				continue;
			}
			if (!touchExists(pointer.touchId))
			{
				pointer.touchId = -2;
				pointer.fadeOutElapsed = 0.0;
				FlxTween.cancelTweensOf(pointer);
				FlxTween.cancelTweensOf(pointer.scale);
				FlxTween.tween(pointer, {alpha: 0.0}, 0.34, {
					ease: FlxEase.cubeOut,
					onComplete: function(_)
					{
						if (pointer != null)
						{
							pointer.kill();
							remove(pointer, true);
						}
					}
				});
				FlxTween.tween(pointer.scale, {x: 0.48, y: 0.48}, 0.34, {ease: FlxEase.cubeOut});
			}
		}
	}

	function findPointerByTouchId(touchId:Int):AndroidTouchOrb
	{
		for (pointer in members)
		{
			if (pointer != null && pointer.alive && pointer.touchId == touchId)
				return pointer;
		}
		return null;
	}

	function touchExists(touchId:Int):Bool
	{
		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (touch != null && touch.touchPointID == touchId && (touch.pressed || touch.justPressed))
				return true;
		}
		#end
		return false;
	}

	public function removeAll(skipTween:Bool = false)
	{
		for (pointer in members)
		{
			if (pointer == null) continue;
			FlxTween.cancelTweensOf(pointer);
			FlxTween.cancelTweensOf(pointer.scale);
			if (skipTween)
			{
				pointer.touchId = -1;
				pointer.kill();
				remove(pointer, true);
			}
			else
			{
				pointer.touchId = -2;
				FlxTween.tween(pointer, {alpha: 0.0}, 0.30, {
					ease: FlxEase.quadOut,
					onComplete: function(_)
					{
						if (pointer != null)
						{
							pointer.kill();
							remove(pointer, true);
						}
					}
				});
			}
		}
	}

	@:noCompletion
	static function set_enabled(value:Bool):Bool
	{
		if (instance != null)
			instance.exists = instance.visible = instance.active = instance.alive = value;
		return enabled = value;
	}
}

class AndroidTouchOrb extends FlxSprite
{
	public var touchId:Int = -1;
	public var fadeOutElapsed:Float = 0.0;

	var _viewPt:FlxPoint;
	var _lastPos:FlxPoint;
	var _hasLastPos:Bool = false;
	var _showingMove:Bool = false;
	var _pulseT:Float = 0.0;

	public function new()
	{
		super();
		scrollFactor.set(0, 0);
		antialiasing = true;
		blend = BlendMode.SCREEN;
		_viewPt = FlxPoint.get();
		_lastPos = FlxPoint.get();
	}

	public function initTouch(id:Int)
	{
		touchId = id;
		_hasLastPos = false;
		_showingMove = false;
		_pulseT = 0.0;
		FlxTween.cancelTweensOf(this);
		FlxTween.cancelTweensOf(scale);
		if (AndroidTouchCursor.idleGraphic != null)
			loadGraphic(AndroidTouchCursor.idleGraphic);
		angle = 0.0;
		alpha = 0.92;
		fadeOutElapsed = 0.0;
		scale.set(0.62, 0.62);
		FlxTween.tween(scale, {x: 1.0, y: 1.0}, 0.14, {ease: FlxEase.backOut});
		revive();
	}

	public function updateFromTouch(touch:FlxTouch, camera:FlxCamera, elapsed:Float)
	{
		touch.getScreenPosition(camera, _viewPt);
		x = _viewPt.x - width * 0.5;
		y = _viewPt.y - height * 0.5;

		_pulseT += elapsed;
		if (_hasLastPos)
		{
			var dx:Float = _viewPt.x - _lastPos.x;
			var dy:Float = _viewPt.y - _lastPos.y;
			var dist = Math.sqrt(dx * dx + dy * dy);
			if (dist > 3.2)
			{
				var targetAng:Float = Math.atan2(_lastPos.y - _viewPt.y, _lastPos.x - _viewPt.x) * FlxAngle.TO_DEG;
				angle = targetAng;
				if (!_showingMove && AndroidTouchCursor.moveGraphic != null)
				{
					_showingMove = true;
					loadGraphic(AndroidTouchCursor.moveGraphic);
				}
			}
			else if (_showingMove && dist < 1.2)
			{
				_showingMove = false;
				angle = 0.0;
				if (AndroidTouchCursor.idleGraphic != null)
					loadGraphic(AndroidTouchCursor.idleGraphic);
			}
		}
		else
		{
			_hasLastPos = true;
		}
		_lastPos.copyFrom(_viewPt);
	}

	override public function destroy()
	{
		if (_viewPt != null) { _viewPt.put(); _viewPt = null; }
		if (_lastPos != null) { _lastPos.put(); _lastPos = null; }
		super.destroy();
	}
}
#else
class AndroidTouchCursor
{
	public static inline function initialize() {}
}
#end
