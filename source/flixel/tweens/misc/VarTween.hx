package flixel.tweens.misc;

import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.tweens.FlxTween;

/**
 * Null-safe override of HaxeFlixel's `VarTween` that automatically cancels orphan tweens
 * targeting destroyed `FlxSprite` instances (`animation == null` / `scale == null`) instead of
 * crashing inside `FlxSprite.set_angle` (line 1476) when mod Lua/HScript scripts destroy or
 * recreate a sprite while a tween is still active.
 */
class VarTween extends FlxTween
{
	var _object:Dynamic;
	var _properties:Dynamic;
	var _propertyInfos:Array<VarTweenProperty>;

	function new(options:TweenOptions, ?manager:FlxTweenManager)
	{
		super(options, manager);
	}

	static function isDestroyedTarget(obj:Dynamic):Bool
	{
		if (obj == null)
			return true;
		if (Std.isOfType(obj, FlxSprite) && !Std.isOfType(obj, FlxSpriteGroup))
		{
			var spr:FlxSprite = cast obj;
			if (spr.animation == null || spr.scale == null || spr.offset == null)
				return true;
		}
		return false;
	}

	static inline function readProp(obj:Dynamic, field:String):Dynamic
	{
		if (Std.isOfType(obj, backend.CNECompact.CneShader))
		{
			var sh:backend.CNECompact.CneShader = cast obj;
			var v:Dynamic = sh.hget(field);
			if (v == null && sh.hasUniform(field))
				return 0.0;
			if (Std.isOfType(v, Array))
			{
				var arr:Array<Dynamic> = cast v;
				return arr.length > 0 ? arr[0] : 0.0;
			}
			return v;
		}
		return Reflect.getProperty(obj, field);
	}

	static inline function writeProp(obj:Dynamic, field:String, value:Dynamic):Void
	{
		if (Std.isOfType(obj, backend.CNECompact.CneShader))
		{
			cast(obj, backend.CNECompact.CneShader).hset(field, value);
			return;
		}
		Reflect.setProperty(obj, field, value);
	}

	public function tween(object:Dynamic, properties:Dynamic, duration:Float):VarTween
	{
		if (isDestroyedTarget(object) || properties == null)
		{
			cancel();
			return this;
		}

		_object = object;
		_properties = properties;
		_propertyInfos = [];
		this.duration = duration;
		start();
		initializeVars();
		return this;
	}

	override function update(elapsed:Float):Void
	{
		if (_propertyInfos == null || _propertyInfos.length == 0 || isDestroyedTarget(_object))
		{
			cancel();
			return;
		}

		var delay:Float = (executions > 0) ? loopDelay : startDelay;

		if (_secondsSinceStart < delay)
			super.update(elapsed);
		else
		{
			if (Math.isNaN(_propertyInfos[0].startValue))
			{
				if (!setStartValues())
				{
					cancel();
					return;
				}
			}

			super.update(elapsed);

			if (active && _propertyInfos != null)
			{
				for (info in _propertyInfos)
				{
					if (info == null || isDestroyedTarget(info.object))
					{
						cancel();
						return;
					}
					try
					{
						writeProp(info.object, info.field, info.startValue + info.range * scale);
					}
					catch (_:Dynamic)
					{
						cancel();
						return;
					}
				}
			}
		}
	}

	function initializeVars():Void
	{
		var fieldPaths:Array<String>;
		if (Reflect.isObject(_properties))
			fieldPaths = Reflect.fields(_properties);
		else
		{
			cancel();
			return;
		}

		for (fieldPath in fieldPaths)
		{
			var target = _object;
			var path = fieldPath.split(".");
			var field = path.pop();
			var valid:Bool = true;
			for (component in path)
			{
				target = readProp(target, component);
				if (!Reflect.isObject(target))
				{
					valid = false;
					break;
				}
			}

			if (!valid || isDestroyedTarget(target))
				continue;

			_propertyInfos.push({
				object: target,
				field: field,
				startValue: Math.NaN,
				range: Reflect.getProperty(_properties, fieldPath)
			});
		}

		if (_propertyInfos.length == 0)
			cancel();
	}

	function setStartValues():Bool
	{
		if (_propertyInfos == null)
			return false;
		for (info in _propertyInfos)
		{
			if (info == null || isDestroyedTarget(info.object))
				return false;
			try
			{
				var value:Dynamic = readProp(info.object, info.field);
				if (value == null || Math.isNaN(value))
					return false;

				info.startValue = value;
				info.range = info.range - value;
			}
			catch (_:Dynamic)
			{
				return false;
			}
		}
		return true;
	}

	override public function destroy():Void
	{
		super.destroy();
		_object = null;
		_properties = null;
		_propertyInfos = null;
	}

	override function isTweenOf(object:Dynamic, ?field:String):Bool
	{
		if (object == _object && field == null)
			return true;

		if (_propertyInfos != null)
		{
			for (property in _propertyInfos)
			{
				if (property != null && object == property.object && (field == property.field || field == null))
					return true;
			}
		}

		return false;
	}
}

private typedef VarTweenProperty =
{
	object:Dynamic,
	field:String,
	startValue:Float,
	range:Float
}
