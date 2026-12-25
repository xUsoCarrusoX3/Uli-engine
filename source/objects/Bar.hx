package objects;

import flixel.math.FlxRect;

class Bar extends FlxSpriteGroup
{
	public var leftBar:FlxSprite;
	public var rightBar:FlxSprite;
	public var bg:FlxSprite;
	public var valueFunction:Void->Float = null;
	public var value(get, never):Float;
	function get_value():Float
	{
		if (valueFunction != null) return valueFunction();
		return FlxMath.lerp(bounds.min, bounds.max, percent / 100);
	}
	public var percent(default, set):Float = 0;
	public var bounds:Dynamic = {min: 0, max: 1};
	public var leftToRight(default, set):Bool = true;
	public var barCenter(default, null):Float = 0;

	// you might need to change this if you want to use a custom bar
	public var barWidth(default, set):Int = 1;
	public var barHeight(default, set):Int = 1;
	public var barOffset:FlxPoint = new FlxPoint(3, 3);
	var _lastBgGraphic:flixel.graphics.FlxGraphic = null;
	var _isOpaqueLegacyBg:Bool = false;
	var _baseBgX:Float = 0;
	var _baseBgY:Float = 0;
	var _hasBaseBgPos:Bool = false;

	public function new(x:Float, y:Float, image:String = 'healthBar', valueFunction:Void->Float = null, boundX:Float = 0, boundY:Float = 1)
	{
		super(x, y);
		
		this.valueFunction = valueFunction;
		setBounds(boundX, boundY);
		
		bg = new FlxSprite().loadGraphic(Paths.image(image, null, false));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		barWidth = Std.int(bg.width - 6);
		barHeight = Std.int(bg.height - 6);

		leftBar = new FlxSprite().makeGraphic(Std.int(bg.width), Std.int(bg.height), FlxColor.WHITE);
		//leftBar.color = FlxColor.WHITE;
		leftBar.antialiasing = antialiasing = ClientPrefs.data.antialiasing;

		rightBar = new FlxSprite().makeGraphic(Std.int(bg.width), Std.int(bg.height), FlxColor.WHITE);
		rightBar.color = FlxColor.BLACK;
		rightBar.antialiasing = ClientPrefs.data.antialiasing;

		add(bg);
		add(leftBar);
		add(rightBar);
		syncBgLayerOrder();
		regenerateClips();
	}

	function syncBgLayerOrder()
	{
		if (bg == null) return;
		_lastBgGraphic = bg.graphic;
		// Psych 1.0.4 healthBar.png has a transparent center, while 0.6.3/V-Slice healthBar.png is opaque
		var isOpaqueLegacyBg = false;
		if (bg.width >= 8 && bg.height >= 8)
		{
			var barBmpRes = VSliceSustainTrail.resolveReadableBitmap(bg.graphic);
			var barBmp = barBmpRes.bmp;
			if (barBmp != null && barBmp.image != null && barBmp.image.data != null && barBmp.width >= 8 && barBmp.height >= 8)
			{
				isOpaqueLegacyBg = true;
				var sampleXs:Array<Float> = [0.15, 0.3, 0.5, 0.7, 0.85];
				var sampleYs:Array<Float> = [0.25, 0.5, 0.75];
				for (rx in sampleXs)
				{
					var sx = Std.int(barBmp.width * rx);
					for (ry in sampleYs)
					{
						var sy = Std.int(barBmp.height * ry);
						var px:Int = barBmp.getPixel32(sx, sy);
						if (((px >>> 24) & 0xFF) <= 128)
						{
							isOpaqueLegacyBg = false;
							break;
						}
					}
					if (!isOpaqueLegacyBg)
						break;
				}
			}
			if (barBmpRes.owned && barBmp != null)
				try { barBmp.dispose(); } catch (_:Dynamic) {}
		}
		_isOpaqueLegacyBg = isOpaqueLegacyBg;
		if (isOpaqueLegacyBg)
		{
			remove(bg, true);
			insert(0, bg);
		}
		else
		{
			remove(bg, true);
			add(bg);
		}
	}

	public var enabled:Bool = true;
	override function update(elapsed:Float) {
		if (bg != null && bg.graphic != _lastBgGraphic)
		{
			syncBgLayerOrder();
			regenerateClips();
		}
		if (_isOpaqueLegacyBg && bg != null)
		{
			if (scale.x >= 0.999 && Math.abs(scale.y - 1.0) < 0.01)
			{
				_baseBgX = bg.x;
				_baseBgY = bg.y;
				_hasBaseBgPos = true;
			}
			else if (_hasBaseBgPos && scale.x > 0.001 && scale.x < 0.999 && Math.abs(scale.y - 1.0) < 0.01)
			{
				// V-Slice cripple bars shrink healthBar.scale.x from the RIGHT while leaving the opaque gray healthBarBG full width
				bg.scale.set(1, 1);
				bg.updateHitbox();
				bg.x = _baseBgX;
				bg.y = _baseBgY;
				if (leftBar != null)
				{
					leftBar.origin.x = 0;
					leftBar.x = _baseBgX;
					leftBar.y = _baseBgY;
				}
				if (rightBar != null)
				{
					rightBar.origin.x = 0;
					rightBar.x = _baseBgX;
					rightBar.y = _baseBgY;
				}
			}
		}
		if(!enabled)
		{
			super.update(elapsed);
			return;
		}

		if(valueFunction != null)
		{
			var value:Null<Float> = FlxMath.remapToRange(FlxMath.bound(valueFunction(), bounds.min, bounds.max), bounds.min, bounds.max, 0, 100);
			percent = (value != null ? value : 0);
		}
		else percent = 0;
		super.update(elapsed);
	}
	
	public function setBounds(min:Float, max:Float)
	{
		bounds.min = min;
		bounds.max = max;
	}

	public function setRange(min:Float, max:Float)
	{
		setBounds(min, max);
	}

	public function setColors(left:FlxColor = null, right:FlxColor = null)
	{
		if (left != null)
			leftBar.color = left;
		if (right != null)
			rightBar.color = right;
	}

	public var customColorsApplied:Bool = false;
	var _lastBarDiagKey:String = '';

	public function createFilledBar(left:FlxColor = null, right:FlxColor = null)
	{
		customColorsApplied = true;
		setColors(left, right);
	}

	public function updateFilledBar()
	{
		regenerateClips();
	}

	public function updateBar()
	{
		if(leftBar == null || rightBar == null) return;

		var bgW:Int = (bg != null) ? Std.int(bg.width) : 0;
		var bgH:Int = (bg != null) ? Std.int(bg.height) : 0;
		var effW:Int = (barWidth > bgW) ? barWidth : bgW;
		var effH:Int = (barHeight > bgH) ? barHeight : bgH;
		var offX:Float = (bgW > 0 && barWidth + barOffset.x * 2 <= bgW) ? barOffset.x : Math.max(0.0, Math.floor((effW - barWidth) * 0.5));
		var offY:Float = (bgH > 0 && barHeight + barOffset.y * 2 <= bgH) ? barOffset.y : Math.max(0.0, Math.floor((effH - barHeight) * 0.5));

		leftBar.setPosition(bg.x, bg.y);
		rightBar.setPosition(bg.x, bg.y);

		if (barHeight != 13 || (bg != null && bg.height != 19))
		{
			var dKey = '${Math.round(y)}_${Math.round(bg.y)}_${bgW}x${bgH}_${barWidth}x${barHeight}_${offX}_${offY}_${leftBar.frameWidth}x${leftBar.frameHeight}_${Math.round(leftBar.offset.y)}';
			if (dKey != _lastBarDiagKey)
			{
				_lastBarDiagKey = dKey;
				backend.DebugTrace.code('BAR:DIAG', 'y=' + y + ' bgY=' + bg.y + ' bg=' + bgW + 'x' + bgH + ' bgScaleY=' + bg.scale.y + ' bar=' + barWidth + 'x' + barHeight + ' eff=' + effW + 'x' + effH + ' off=' + offX + ',' + offY + ' lb=' + leftBar.y + ' lbOffY=' + leftBar.offset.y + ' lbF=' + leftBar.frameWidth + 'x' + leftBar.frameHeight + ' lbScY=' + leftBar.scale.y);
			}
		}

		var effScaleX:Float = (_isOpaqueLegacyBg && _hasBaseBgPos && scale.x > 0.001 && scale.x < 0.999 && Math.abs(scale.y - 1.0) < 0.01) ? scale.x : 1.0;
		if (effScaleX < 0.999)
		{
			leftBar.origin.x = 0;
			rightBar.origin.x = 0;
		}

		var leftSize:Float = 0;
		if(leftToRight) leftSize = FlxMath.lerp(0, barWidth, percent / 100);
		else leftSize = FlxMath.lerp(0, barWidth, 1 - percent / 100);

		leftBar.clipRect.width = leftSize;
		leftBar.clipRect.height = barHeight;
		leftBar.clipRect.x = offX;
		leftBar.clipRect.y = offY;

		rightBar.clipRect.width = barWidth - leftSize;
		rightBar.clipRect.height = barHeight;
		rightBar.clipRect.x = offX + leftSize;
		rightBar.clipRect.y = offY;

		barCenter = leftBar.x + (leftSize + offX) * effScaleX;

		// flixel is retarded
		leftBar.clipRect = leftBar.clipRect;
		rightBar.clipRect = rightBar.clipRect;
	}

	public function regenerateClips()
	{
		var bgW:Int = (bg != null) ? Std.int(bg.width) : 0;
		var bgH:Int = (bg != null) ? Std.int(bg.height) : 0;
		var targetW:Int = (barWidth > bgW) ? barWidth : bgW;
		var targetH:Int = (barHeight > bgH) ? barHeight : bgH;
		if(leftBar != null && targetW > 0 && targetH > 0)
		{
			if (leftBar.frameWidth != targetW || leftBar.frameHeight != targetH)
			{
				var sx:Float = (scale != null) ? scale.x : 1.0;
				var sy:Float = (scale != null) ? scale.y : 1.0;
				leftBar.makeGraphic(targetW, targetH, FlxColor.WHITE);
				leftBar.scale.set(sx, sy);
				leftBar.updateHitbox();
				leftBar.offset.set(0, 0);
				leftBar.origin.set(0, 0);
			}
			leftBar.clipRect = new FlxRect(0, 0, targetW, targetH);
		}
		if(rightBar != null && targetW > 0 && targetH > 0)
		{
			if (rightBar.frameWidth != targetW || rightBar.frameHeight != targetH)
			{
				var sx:Float = (scale != null) ? scale.x : 1.0;
				var sy:Float = (scale != null) ? scale.y : 1.0;
				rightBar.makeGraphic(targetW, targetH, FlxColor.WHITE);
				rightBar.scale.set(sx, sy);
				rightBar.updateHitbox();
				rightBar.offset.set(0, 0);
				rightBar.origin.set(0, 0);
			}
			rightBar.clipRect = new FlxRect(0, 0, targetW, targetH);
		}
		updateBar();
	}

	private function set_percent(value:Float)
	{
		var doUpdate = false;
		if(value != percent) doUpdate = true;
		percent = value;

		if(doUpdate) updateBar();
		return value;
	}

	private function set_leftToRight(value:Bool)
	{
		leftToRight = value;
		updateBar();
		return value;
	}

	private function set_barWidth(value:Int)
	{
		barWidth = value;
		regenerateClips();
		return value;
	}

	private function set_barHeight(value:Int)
	{
		barHeight = value;
		regenerateClips();
		return value;
	}
}