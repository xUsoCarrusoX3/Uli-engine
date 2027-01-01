package backend;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxColor;

private typedef LaneUnderlayEntry = {
	var x:Float;
	var w:Float;
	var a:Float;
}

class LaneUnderlay extends FlxTypedGroup<FlxSprite>
{
	static inline final PAD_X:Float = 12.0;
	static inline final V_PAD:Float = 200.0;

	var _entries:Array<LaneUnderlayEntry> = [];
	var _entryCount:Int = 0;
	var _targetCams:Array<FlxCamera> = null;

	public function new()
	{
		super();
		active = false;
	}

	public function setCameras(cams:Array<FlxCamera>):Void
	{
		_targetCams = cams;
		this.cameras = cams;
		if (members == null) return;
		for (col in members)
		{
			if (col != null)
				col.cameras = cams;
		}
	}

	public inline function beginSync():Void
	{
		_entryCount = 0;
	}

	public function pushStrum(spr:FlxSprite):Void
	{
		if (spr == null || !spr.exists || !spr.visible || spr.alpha <= 0.001 || spr.width <= 0.5)
			return;
		var entry:LaneUnderlayEntry;
		if (_entryCount < _entries.length)
		{
			entry = _entries[_entryCount];
			entry.x = spr.x;
			entry.w = spr.width;
			entry.a = spr.alpha;
		}
		else
		{
			entry = {x: spr.x, w: spr.width, a: spr.alpha};
			_entries.push(entry);
		}
		_entryCount++;
	}

	public function endSync(extraVisible:Bool = true, alphaScale:Float = 1.0, overrideAlpha:Float = -1.0):Void
	{
		var baseAlpha:Float = (overrideAlpha >= 0.0)
			? overrideAlpha
			: (ClientPrefs.data != null ? ClientPrefs.data.laneUnderlayAlpha : 0.0);

		if (!extraVisible || baseAlpha <= 0.001 || alphaScale <= 0.001 || _entryCount <= 0)
		{
			hideAll();
			return;
		}

		// Insertion sort active slice [0..._entryCount] by x (small count, zero allocations)
		for (i in 1..._entryCount)
		{
			var cur = _entries[i];
			var j = i - 1;
			while (j >= 0 && _entries[j].x > cur.x)
			{
				_entries[j + 1] = _entries[j];
				j--;
			}
			_entries[j + 1] = cur;
		}

		var maxW:Float = 0.0;
		for (i in 0..._entryCount)
		{
			if (_entries[i].w > maxW) maxW = _entries[i].w;
		}
		var splitThreshold:Float = maxW * 2.0;

		while (members.length < _entryCount)
		{
			var col = new FlxSprite(0, 0).makeGraphic(1, 1, FlxColor.BLACK);
			col.origin.set(0, 0);
			col.scrollFactor.set();
			col.antialiasing = false;
			col.active = false;
			if (_targetCams != null) col.cameras = _targetCams;
			add(col);
		}

		var topY:Float = -V_PAD;
		var totalH:Float = FlxG.height + V_PAD * 2.0;

		visible = true;
		for (i in 0..._entryCount)
		{
			var e = _entries[i];
			var curRight:Float = e.x + e.w;
			var leftEdge:Float;
			if (i == 0)
			{
				leftEdge = e.x - PAD_X;
			}
			else
			{
				var prev = _entries[i - 1];
				var prevRight:Float = prev.x + prev.w;
				var prevGap:Float = e.x - prevRight;
				leftEdge = (prevGap <= splitThreshold) ? (prevRight + e.x) * 0.5 : (e.x - PAD_X);
			}

			var rightEdge:Float;
			if (i == _entryCount - 1)
			{
				rightEdge = curRight + PAD_X;
			}
			else
			{
				var next = _entries[i + 1];
				var nextGap:Float = next.x - curRight;
				rightEdge = (nextGap <= splitThreshold) ? (curRight + next.x) * 0.5 : (curRight + PAD_X);
			}

			var col = members[i];
			var colW:Float = rightEdge - leftEdge;
			if (col == null) continue;
			if (colW <= 0.5)
			{
				col.visible = false;
				continue;
			}
			col.visible = true;
			col.x = leftEdge;
			col.y = topY;
			col.scale.set(colW, totalH);
			col.alpha = baseAlpha * e.a * alphaScale;
			if (_targetCams != null && col.cameras != _targetCams)
				col.cameras = _targetCams;
		}

		for (i in _entryCount...members.length)
		{
			if (members[i] != null) members[i].visible = false;
		}
	}

	inline function hideAll():Void
	{
		visible = false;
		if (members == null) return;
		for (col in members)
		{
			if (col != null) col.visible = false;
		}
	}
}
