package backend;

import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;

// PsychCamera handles followLerp based on elapsed
// and stops camera from snapping at higher framerates

class PsychCamera extends FlxCamera
{
	public static inline function areShadersAllowed():Bool
	{
		return online.OnlineManager.areShadersForcedOn()
			|| ((ClientPrefs.data == null || ClientPrefs.data.shaders) && !online.OnlineManager.areShadersDisabled());
	}

	var _appliedFilters:Array<BitmapFilter> = null;
	var _appliedFiltersActive:Bool = false;

	override public function setFilters(filters:Array<BitmapFilter>)
	{
		super.setFilters(filters);
	}

	@:access(openfl.display.DisplayObject)
	@:access(openfl.filters.BitmapFilter)
	override public function update(elapsed:Float)
	{
		// follow the target, if there is one
		if (target != null)
		{
			updateFollowDelta(elapsed);
		}

		updateScroll();
		updateFlash(elapsed);
		updateFade(elapsed);

		var ps = states.PlayState.instance;
		var hudShadersBlocked:Bool = (ps != null && this == ps.camHUD && ps.isOnlineModchartLocked());
		var activeList:Array<BitmapFilter> = (areShadersAllowed() && !hudShadersBlocked && filtersEnabled && filters != null && filters.length > 0) ? filters : null;
		if (activeList == null)
		{
			if (_appliedFiltersActive || flashSprite.__filters != null)
			{
				flashSprite.filters = null;
				_appliedFilters = null;
				_appliedFiltersActive = false;
			}
		}
		else
		{
			var changed:Bool = (!_appliedFiltersActive || _appliedFilters == null || _appliedFilters.length != activeList.length);
			if (!changed)
			{
				for (i in 0...activeList.length)
				{
					if (_appliedFilters[i] != activeList[i])
					{
						changed = true;
						break;
					}
				}
			}
			if (changed)
			{
				flashSprite.filters = activeList;
				_appliedFilters = activeList.copy();
				_appliedFiltersActive = true;
			}
			else if (flashSprite.__filters != null)
			{
				// avoid per-frame BitmapFilter.clone allocations while keeping live ShaderFilter uniform updates dirty
				for (f in flashSprite.__filters)
				{
					if (f != null) f.__renderDirty = true;
				}
			}
		}

		updateFlashSpritePosition();
		updateShake(elapsed);
	}

	public function updateFollowDelta(?elapsed:Float = 0)
	{
		// Either follow the object closely,
		// or double check our deadzone and update accordingly.
		if (deadzone == null)
		{
			target.getMidpoint(_point);
			_point.addPoint(targetOffset);
			_scrollTarget.set(_point.x - width * 0.5, _point.y - height * 0.5);
		}
		else
		{
			var edge:Float;
			var targetX:Float = target.x + targetOffset.x;
			var targetY:Float = target.y + targetOffset.y;

			if (style == SCREEN_BY_SCREEN)
			{
				if (targetX >= viewRight)
				{
					_scrollTarget.x += viewWidth;
				}
				else if (targetX + target.width < viewLeft)
				{
					_scrollTarget.x -= viewWidth;
				}

				if (targetY >= viewBottom)
				{
					_scrollTarget.y += viewHeight;
				}
				else if (targetY + target.height < viewTop)
				{
					_scrollTarget.y -= viewHeight;
				}
				
				// without this we see weird behavior when switching to SCREEN_BY_SCREEN at arbitrary scroll positions
				bindScrollPos(_scrollTarget);
			}
			else
			{
				edge = targetX - deadzone.x;
				if (_scrollTarget.x > edge)
				{
					_scrollTarget.x = edge;
				}
				edge = targetX + target.width - deadzone.x - deadzone.width;
				if (_scrollTarget.x < edge)
				{
					_scrollTarget.x = edge;
				}

				edge = targetY - deadzone.y;
				if (_scrollTarget.y > edge)
				{
					_scrollTarget.y = edge;
				}
				edge = targetY + target.height - deadzone.y - deadzone.height;
				if (_scrollTarget.y < edge)
				{
					_scrollTarget.y = edge;
				}
			}

			if ((target is FlxSprite))
			{
				if (_lastTargetPosition == null)
				{
					_lastTargetPosition = FlxPoint.get(target.x, target.y); // Creates this point.
				}
				_scrollTarget.x += (target.x - _lastTargetPosition.x) * followLead.x;
				_scrollTarget.y += (target.y - _lastTargetPosition.y) * followLead.y;

				_lastTargetPosition.x = target.x;
				_lastTargetPosition.y = target.y;
			}
		}

		var mult:Float = 1 - Math.exp(-elapsed * followLerp / (1/60));
		scroll.x += (_scrollTarget.x - scroll.x) * mult;
		scroll.y += (_scrollTarget.y - scroll.y) * mult;
		//trace('lerp on this frame: $mult');
	}

	@:access(openfl.display.DisplayObject)
	public static function disposeCameraFilterFBOs(cam:flixel.FlxCamera)
	{
		if (cam == null || cam.flashSprite == null) return;
		var fs = cam.flashSprite;
		try
		{
			#if lime
			if (fs.__cacheBitmapData != null) openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(fs.__cacheBitmapData);
			if (fs.__cacheBitmapData2 != null) openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(fs.__cacheBitmapData2);
			if (fs.__cacheBitmapData3 != null) openfl.display.DisplayObjectRenderer.uliDisposeCacheBitmapData(fs.__cacheBitmapData3);
			#else
			if (fs.__cacheBitmapData != null) fs.__cacheBitmapData.dispose();
			if (fs.__cacheBitmapData2 != null) fs.__cacheBitmapData2.dispose();
			if (fs.__cacheBitmapData3 != null) fs.__cacheBitmapData3.dispose();
			#end
			fs.__cacheBitmap = null;
			fs.__cacheBitmapData = null;
			fs.__cacheBitmapData2 = null;
			fs.__cacheBitmapData3 = null;
			fs.__cacheBitmapRenderer = null;
		}
		catch (_:Dynamic) {}
	}

	override public function destroy()
	{
		disposeCameraFilterFBOs(this);
		super.destroy();
	}

	override function set_followLerp(value:Float)
	{
		return followLerp = value;
	}

	override function updateScrollRect()
	{
		super.updateScrollRect();
		if (_scrollRect != null && _scrollRect.scrollRect != null)
		{
			var r = _scrollRect.scrollRect;
			r.width += 4;
			r.height += 4;
			_scrollRect.scrollRect = r;
		}
	}
}