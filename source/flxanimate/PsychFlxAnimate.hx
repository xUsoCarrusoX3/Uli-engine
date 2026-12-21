package flxanimate;

import flixel.math.FlxMath;
import flixel.math.FlxMatrix;
import flixel.math.FlxRect;
import flixel.graphics.frames.FlxFrame;
import flixel.util.FlxDestroyUtil;
import flixel.system.FlxAssets.FlxGraphicAsset;
import flxanimate.animate.FlxElement;
import flxanimate.animate.FlxKeyFrame;
import flxanimate.animate.FlxLayer;
import flxanimate.animate.FlxSymbol;
import flxanimate.frames.FlxAnimateFrames;
import flxanimate.data.AnimationData;
import flxanimate.FlxAnimate as OriginalFlxAnimate;

class AnimateAnimSignal
{
	var _listeners:Array<Dynamic> = [];
	var _onceListeners:Array<Dynamic> = [];

	public function new() {}

	public function add(fn:Dynamic):Void
	{
		if (fn != null && !_listeners.contains(fn))
			_listeners.push(fn);
	}

	public function addOnce(fn:Dynamic):Void
	{
		if (fn != null && !_onceListeners.contains(fn))
			_onceListeners.push(fn);
	}

	public function remove(fn:Dynamic):Void
	{
		_listeners.remove(fn);
		_onceListeners.remove(fn);
	}

	public function removeAll():Void
	{
		_listeners.resize(0);
		_onceListeners.resize(0);
	}

	public function dispatch(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void
	{
		var args:Array<Dynamic> = (c != null) ? [a, b, c] : ((b != null) ? [a, b] : ((a != null) ? [a] : []));
		for (fn in _listeners.copy())
		{
			try { Reflect.callMethod(null, fn, args); }
			catch (_:Dynamic) { try { Reflect.callMethod(null, fn, [a]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} } }
		}
		if (_onceListeners.length > 0)
		{
			var once = _onceListeners.copy();
			_onceListeners.resize(0);
			for (fn in once)
			{
				try { Reflect.callMethod(null, fn, args); }
				catch (_:Dynamic) { try { Reflect.callMethod(null, fn, [a]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} } }
			}
		}
	}
}

class AnimateAnimationController
{
	var _sprite:PsychFlxAnimate;
	public var finishCallback:Dynamic = null;
	public var onFinish:AnimateAnimSignal = new AnimateAnimSignal();
	public var onFrameChange:AnimateAnimSignal = new AnimateAnimSignal();
	public var name(get, never):String;
	public var finished(get, never):Bool;

	public function new(spr:PsychFlxAnimate)
	{
		this._sprite = spr;
	}

	function get_name():String
	{
		if (_sprite != null && _sprite.anim != null && _sprite.anim.curInstance != null && _sprite.anim.curInstance.symbol != null && _sprite.anim.curSymbol != null)
			return _sprite.anim.curSymbol.name;
		return '';
	}

	function get_finished():Bool
	{
		return (_sprite != null && _sprite.anim != null && _sprite.anim.curInstance != null && _sprite.anim.curInstance.symbol != null) ? _sprite.anim.finished : true;
	}

	public function play(name:String, forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0):Void
	{
		if (_sprite != null)
		{
			_sprite.playAnim(name, forced, reverse, startFrame);
		}
	}

	public function pause():Void
	{
		if (_sprite != null) _sprite.pauseAnimation();
	}

	public function resume():Void
	{
		if (_sprite != null) _sprite.resumeAnimation();
	}
}

class PsychFlxAnimate extends OriginalFlxAnimate
{
	public var animateAnimController:AnimateAnimationController;

	public function new(?X:Float = 0, ?Y:Float = 0, ?PathOrImg:Dynamic = null, ?AnimationJson:Dynamic = null)
	{
		super(X, Y, PathOrImg, AnimationJson);
		animateAnimController = new AnimateAnimationController(this);
	}
	public function loadAtlasEx(img:FlxGraphicAsset, pathOrStr:String = null, myJson:Dynamic = null)
	{
		var animJson:AnimAtlas = null;
		if(myJson is String)
		{
			var trimmed:String = pathOrStr.trim();
			trimmed = trimmed.substr(trimmed.length - 5).toLowerCase();

			if(trimmed == '.json') myJson = File.getContent(myJson); //is a path
			animJson = cast haxe.Json.parse(_removeBOM(myJson));
		}
		else animJson = cast myJson;

		var isXml:Null<Bool> = null;
		var myData:Dynamic = pathOrStr;

		var trimmed:String = pathOrStr.trim();
		trimmed = trimmed.substr(trimmed.length - 5).toLowerCase();

		if(trimmed == '.json') //Path is json
		{
			myData = File.getContent(pathOrStr);
			isXml = false;
		}
		else if (trimmed.substr(1) == '.xml') //Path is xml
		{
			myData = File.getContent(pathOrStr);
			isXml = true;
		}
		myData = _removeBOM(myData);

		// Automatic if everything else fails
		switch(isXml)
		{
			case true:
				myData = Xml.parse(myData);
			case false:
				myData = haxe.Json.parse(myData);
			case null:
				try
				{
					myData = haxe.Json.parse(myData);
					isXml = false;
					//trace('JSON parsed successfully!');
				}
				catch(e)
				{
					myData = Xml.parse(myData);
					isXml = true;
					//trace('XML parsed successfully!');
				}
		}

		normalizeBetterTA(animJson);
		anim._loadAtlas(animJson);
		if(!isXml) frames = FlxAnimateFrames.fromSpriteMap(cast myData, img);
		else frames = FlxAnimateFrames.fromSparrow(cast myData, img);
		origin = anim.curInstance.symbol.transformationPoint;
	}

	/**
	 * Converts Adobe Animate Better Texture Atlas 2x3 "MX" matrices into 4x4 "M3D" arrays
	 * expected by flxanimate so symbols & limbs exported with Better TA position accurately.
	 */
	public static function normalizeBetterTA(node:Dynamic):Void
	{
		if (node == null || Std.isOfType(node, String))
			return;

		if (Std.isOfType(node, Array))
		{
			var arr:Array<Dynamic> = cast node;
			for (item in arr)
			{
				if (item != null && !Std.isOfType(item, String) && (Std.isOfType(item, Array) || Reflect.isObject(item)))
					normalizeBetterTA(item);
			}
			return;
		}

		if (!Reflect.isObject(node))
			return;

		if (Reflect.hasField(node, 'SN') && Reflect.hasField(node, 'B'))
		{
			var bVal:Dynamic = Reflect.field(node, 'B');
			if (bVal != null)
			{
				var inVal:Dynamic = Reflect.hasField(node, 'IN') ? Reflect.field(node, 'IN') : '';
				var inStr:String = (inVal != null) ? Std.string(inVal) : '';
				if (inStr.indexOf('_bl') == -1)
					Reflect.setField(node, 'IN', '_bl' + Std.string(bVal) + '_' + inStr);
			}
		}

		if (Reflect.hasField(node, 'MX') && !Reflect.hasField(node, 'M3D') && !Reflect.hasField(node, 'Matrix3D'))
		{
			var mxRaw:Dynamic = Reflect.field(node, 'MX');
			if (Std.isOfType(mxRaw, Array))
			{
				var mx:Array<Dynamic> = cast mxRaw;
				if (mx.length >= 6)
				{
					var a:Float = dynToFloat(mx[0]);
					var b:Float = dynToFloat(mx[1]);
					var c:Float = dynToFloat(mx[2]);
					var d:Float = dynToFloat(mx[3]);
					var tx:Float = dynToFloat(mx[4]);
					var ty:Float = dynToFloat(mx[5]);
					var m3d:Array<Float> = [
						a,   b,   0.0, 0.0,
						c,   d,   0.0, 0.0,
						0.0, 0.0, 1.0, 0.0,
						tx,  ty,  0.0, 1.0
					];
					Reflect.setField(node, 'M3D', m3d);
				}
			}
		}

		for (field in Reflect.fields(node))
		{
			if (field == 'MX' || field == 'M3D' || field == 'Matrix3D' || field == 'TRP')
				continue;
			var val:Dynamic = Reflect.field(node, field);
			if (val != null && !Std.isOfType(val, String) && (Std.isOfType(val, Array) || Reflect.isObject(val)))
				normalizeBetterTA(val);
		}
	}

	static inline function dynToFloat(v:Dynamic):Float
	{
		if (v == null) return 0.0;
		if (v is Float) return (v : Float);
		if (v is Int) return (v : Int) * 1.0;
		var parsed:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(parsed) ? 0.0 : parsed;
	}

	/** Optional locked flipX pivot width (prevents sideways shifts across animations with varying bounds). */
	// public var fixedFlipWidth:Float = 0;

	override function draw()
	{
		if(anim.curInstance == null || anim.curSymbol == null) return;
		if (fixedFlipWidth > 0 && flipX)
			width = fixedFlipWidth;
		super.draw();
		if (fixedFlipWidth > 0 && flipX)
			width = fixedFlipWidth;
	}

	override function destroy()
	{
		if (animateAnimController != null)
		{
			if (animateAnimController.onFinish != null) animateAnimController.onFinish.removeAll();
			if (animateAnimController.onFrameChange != null) animateAnimController.onFrameChange.removeAll();
			animateAnimController.finishCallback = null;
			animateAnimController = null;
		}
		try
		{
			super.destroy();
		}
		catch(e:haxe.Exception)
		{
			anim.curInstance = FlxDestroyUtil.destroy(anim.curInstance);
			anim.stageInstance = FlxDestroyUtil.destroy(anim.stageInstance);
			//anim.metadata = FlxDestroyUtil.destroy(anim.metadata);
			anim.metadata.destroy();
			anim.symbolDictionary = null;
		}
	}

	/**
	 * Computes unscaled symbol-space bounding box of the active instance at `frameIdx` (default `anim.curFrame`),
	 * walking nested symbols and spritemap limbs without requiring a prior GPU draw call.
	 */
	public static function computeBoundsFor(inst:OriginalFlxAnimate, frameIdx:Int = -1, ignoreAlphaTrim:Bool = false):FlxRect
	{
		if (inst == null || inst.anim == null || inst.anim.curInstance == null || inst.frames == null)
			return FlxRect.get(0, 0, inst != null ? inst.width : 0, inst != null ? inst.height : 0);

		var acc = {minX: Math.POSITIVE_INFINITY, minY: Math.POSITIVE_INFINITY, maxX: Math.NEGATIVE_INFINITY, maxY: Math.NEGATIVE_INFINITY, found: false};
		var targetFrame:Int = (frameIdx >= 0) ? frameIdx : inst.anim.curFrame;
		var identity = new FlxMatrix();
		accumElementBoundsFor(inst, inst.anim.curInstance, identity, targetFrame, 0, acc, true, ignoreAlphaTrim, false);

		if (!acc.found)
			return FlxRect.get(0, 0, inst.width, inst.height);
		return FlxRect.get(acc.minX, acc.minY, Math.max(0, acc.maxX - acc.minX), Math.max(0, acc.maxY - acc.minY));
	}

	public function computeAnimateBounds(frameIdx:Int = -1, ignoreAlphaTrim:Bool = false):FlxRect
	{
		return computeBoundsFor(this, frameIdx, ignoreAlphaTrim);
	}

	/**
	 * Computes the union bounding box across every frame of an Animate atlas's root timeline
	 * (matching Official V-Slice `flixel-animate` `Timeline._bounds` used to translate draw matrices).
	 * When `ignoreAlphaTrim` is true (V-Slice parity), uses raw spritemap frame dimensions and ignores
	 * root `stageInstance.matrix` (matching `applyStageMatrix == false`).
	 */
	public static function computeTimelineBoundsFor(inst:OriginalFlxAnimate, ignoreAlphaTrim:Bool = false):FlxRect
	{
		if (inst == null || inst.anim == null || inst.frames == null)
			return FlxRect.get(0, 0, inst != null ? inst.width : 0, inst != null ? inst.height : 0);

		var rootEl:FlxElement = (inst.anim.stageInstance != null && inst.anim.stageInstance.symbol != null)
			? inst.anim.stageInstance
			: inst.anim.curInstance;
		if (rootEl == null)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);

		var rootLen:Int = 0;
		if (rootEl.symbol != null && inst.anim.symbolDictionary != null)
		{
			var rootSym:FlxSymbol = inst.anim.symbolDictionary.get(rootEl.symbol.name);
			if (rootSym != null)
				rootLen = rootSym.length;
		}
		if (rootLen <= 0 && inst.anim.curInstance != null && inst.anim.curInstance != rootEl && inst.anim.curInstance.symbol != null && inst.anim.symbolDictionary != null)
		{
			var curSym:FlxSymbol = inst.anim.symbolDictionary.get(inst.anim.curInstance.symbol.name);
			if (curSym != null && curSym.length > 0)
			{
				rootEl = inst.anim.curInstance;
				rootLen = curSym.length;
			}
		}
		if (rootLen <= 0)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);

		var acc = {minX: Math.POSITIVE_INFINITY, minY: Math.POSITIVE_INFINITY, maxX: Math.NEGATIVE_INFINITY, maxY: Math.NEGATIVE_INFINITY, found: false};
		var identity = new FlxMatrix();
		for (f in 0...rootLen)
			accumElementBoundsFor(inst, rootEl, identity, f, 0, acc, true, ignoreAlphaTrim, ignoreAlphaTrim);

		if (!acc.found)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);
		return FlxRect.get(acc.minX, acc.minY, Math.max(0, acc.maxX - acc.minX), Math.max(0, acc.maxY - acc.minY));
	}

	/**
	 * Computes the union bounding box across a specific subset of root-timeline frame indices
	 * (e.g. a label-sliced animation clip) so multi-frame clips center on their full visual extent
	 * instead of snapping to a smaller 1-frame spawn/intro flash on frame 0.
	 */
	public static function computeFramesBoundsFor(inst:OriginalFlxAnimate, frameIndices:Array<Int>, ignoreAlphaTrim:Bool = true):FlxRect
	{
		if (inst == null || inst.anim == null || inst.frames == null || frameIndices == null || frameIndices.length == 0)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);

		var rootEl:FlxElement = (inst.anim.stageInstance != null && inst.anim.stageInstance.symbol != null)
			? inst.anim.stageInstance
			: inst.anim.curInstance;
		if (rootEl == null)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);

		var acc = {minX: Math.POSITIVE_INFINITY, minY: Math.POSITIVE_INFINITY, maxX: Math.NEGATIVE_INFINITY, maxY: Math.NEGATIVE_INFINITY, found: false};
		var identity = new FlxMatrix();
		for (f in frameIndices)
			accumElementBoundsFor(inst, rootEl, identity, f, 0, acc, true, ignoreAlphaTrim, ignoreAlphaTrim);

		if (!acc.found)
			return computeBoundsFor(inst, -1, ignoreAlphaTrim);
		return FlxRect.get(acc.minX, acc.minY, Math.max(0, acc.maxX - acc.minX), Math.max(0, acc.maxY - acc.minY));
	}

	/**
	 * Computes the union bounding box across every frame of a specific named symbol in `symbolDictionary`
	 * (matching Official V-Slice `flixel-animate` `symbol.timeline._bounds` without stageInstance transform).
	 */
	public static function computeSymbolTimelineBoundsFor(inst:OriginalFlxAnimate, symName:String, ignoreAlphaTrim:Bool = true):FlxRect
	{
		if (inst == null || inst.anim == null || inst.frames == null || symName == null || symName.length == 0 || inst.anim.symbolDictionary == null)
			return computeTimelineBoundsFor(inst, ignoreAlphaTrim);

		var sym:FlxSymbol = inst.anim.symbolDictionary.get(symName);
		if (sym == null || sym.timeline == null || sym.length <= 0)
			return computeTimelineBoundsFor(inst, ignoreAlphaTrim);

		var layers:Array<FlxLayer> = sym.timeline.getList();
		if (layers == null || layers.length == 0)
			return computeTimelineBoundsFor(inst, ignoreAlphaTrim);

		var acc = {minX: Math.POSITIVE_INFINITY, minY: Math.POSITIVE_INFINITY, maxX: Math.NEGATIVE_INFINITY, maxY: Math.NEGATIVE_INFINITY, found: false};
		var identity = new FlxMatrix();
		var symLen:Int = sym.length;
		for (f in 0...symLen)
		{
			for (i in 0...layers.length)
			{
				var layer = layers[layers.length - 1 - i];
				if (layer == null || (!layer.visible && !inst.anim.metadata.showHiddenLayers))
					continue;
				var kf:FlxKeyFrame = layer.get(f);
				if (kf == null) continue;
				var subOffset:Int = f - kf.index;
				for (child in kf.getList())
				{
					var childFrame:Int = 0;
					if (child != null && child.symbol != null)
					{
						childFrame = child.symbol.firstFrame;
						switch (child.symbol.loop)
						{
							case SingleFrame:
							default:
								childFrame += (child.symbol.reverse ? -subOffset : subOffset);
						}
					}
					accumElementBoundsWithFrameFor(inst, child, identity, childFrame, 1, acc, ignoreAlphaTrim);
				}
			}
		}

		if (!acc.found)
			return computeTimelineBoundsFor(inst, ignoreAlphaTrim);
		return FlxRect.get(acc.minX, acc.minY, Math.max(0, acc.maxX - acc.minX), Math.max(0, acc.maxY - acc.minY));
	}

	public function computeAnimateTimelineBounds(ignoreAlphaTrim:Bool = false):FlxRect
	{
		return computeTimelineBoundsFor(this, ignoreAlphaTrim);
	}

	/**
	 * General feet/baseline bottom estimator for secondary character Animate atlases.
	 * When an atlas mixes full-canvas static FX/backdrop bitmap layers with an animated
	 * character symbol layer (e.g. death/cutscene FX covering the screen), measures the
	 * opaque bottom of the primary character symbol so transparent padding & FX overlays
	 * never shift character ground alignment. Returns null for standard single-body atlases.
	 */
	public static function computePrimaryBodyBottomFor(inst:OriginalFlxAnimate, frameIdx:Int = -1):Null<Float>
	{
		if (inst == null || inst.anim == null || inst.anim.curInstance == null || inst.frames == null || inst.anim.symbolDictionary == null)
			return null;

		var targetFrame:Int = (frameIdx >= 0) ? frameIdx : inst.anim.curFrame;
		var curEl:FlxElement = inst.anim.curInstance;
		var m = new FlxMatrix();
		if (curEl.matrix != null) m.concat(curEl.matrix);
		var curSym:FlxSymbol = (curEl.symbol != null) ? inst.anim.symbolDictionary.get(curEl.symbol.name) : null;
		var localFrame:Int = targetFrame;

		// Unwrap up to 3 single-symbol container layers (e.g. root timeline -> wrapper symbol -> layered scene)
		for (_ in 0...3)
		{
			if (curSym == null || curSym.timeline == null) return null;
			var layers:Array<FlxLayer> = curSym.timeline.getList();
			if (layers == null || layers.length == 0) return null;
			if (curSym.length > 0)
				localFrame = ((localFrame % curSym.length) + curSym.length) % curSym.length;

			var visibleEls:Array<FlxElement> = [];
			for (l in layers)
			{
				if (l == null || (!l.visible && !inst.anim.metadata.showHiddenLayers)) continue;
				var kf:FlxKeyFrame = l.get(localFrame);
				if (kf == null) continue;
				for (e in kf.getList())
					if (e != null) visibleEls.push(e);
			}
			if (visibleEls.length == 1 && visibleEls[0].symbol != null)
			{
				var sole = visibleEls[0];
				if (sole.matrix != null)
				{
					var nextM = new FlxMatrix();
					nextM.concat(sole.matrix);
					nextM.concat(m);
					m = nextM;
				}
				localFrame = sole.symbol.firstFrame;
				curSym = inst.anim.symbolDictionary.get(sole.symbol.name);
				continue;
			}

			var hasStaticBitmapOverlay:Bool = false;
			var bestBot:Float = Math.NEGATIVE_INFINITY;
			var bestScore:Float = -1.0;
			var foundSym:Bool = false;
			for (e in visibleEls)
			{
				if (e.bitmap != null)
				{
					hasStaticBitmapOverlay = true;
					continue;
				}
				if (e.symbol == null) continue;
				var childSym:FlxSymbol = inst.anim.symbolDictionary.get(e.symbol.name);
				if (childSym == null || childSym.length <= 1) continue;
				var acc = {minX: Math.POSITIVE_INFINITY, minY: Math.POSITIVE_INFINITY, maxX: Math.NEGATIVE_INFINITY, maxY: Math.NEGATIVE_INFINITY, found: false};
				accumElementBoundsFor(inst, e, m, e.symbol.firstFrame, 1, acc, false, false, false);
				if (!acc.found) continue;
				var cw:Float = acc.maxX - acc.minX;
				var ch:Float = acc.maxY - acc.minY;
				if (cw <= 10.0 || ch <= 10.0) continue;
				// Prefer upright character-proportioned animated symbols over wide horizontal FX arms
				var ratioPenalty:Float = (cw / ch > 1.8) ? 0.35 : 1.0;
				var score:Float = ch * ratioPenalty;
				if (score > bestScore)
				{
					bestScore = score;
					bestBot = acc.maxY;
					foundSym = true;
				}
			}
			return (hasStaticBitmapOverlay && foundSym) ? bestBot : null;
		}
		return null;
	}

	static var _opaqueSubRectCache:Map<String, {empty:Bool, x0:Float, y0:Float, x1:Float, y1:Float}> = new Map();
	static var _opaqueSubRectCount:Int = 0;

	public static function clearOpaqueSubRectCache():Void
	{
		_opaqueSubRectCache.clear();
		_opaqueSubRectCount = 0;
	}

	static function getOpaqueSubRect(limb:FlxFrame):{empty:Bool, x0:Float, y0:Float, x1:Float, y1:Float}
	{
		var w:Float = (limb != null && limb.frame != null) ? limb.frame.width : 0.0;
		var h:Float = (limb != null && limb.frame != null) ? limb.frame.height : 0.0;
		if (limb == null || limb.parent == null || limb.frame == null || w <= 0 || h <= 0)
			return {empty: false, x0: 0.0, y0: 0.0, x1: w, y1: h};

		var parentKey:String = (limb.parent.key != null && limb.parent.key.length > 0)
			? limb.parent.key
			: ('${limb.parent.width}x${limb.parent.height}');
		var fx:Int = Std.int(Math.floor(limb.frame.x));
		var fy:Int = Std.int(Math.floor(limb.frame.y));
		var fw:Int = Std.int(Math.ceil(w));
		var fh:Int = Std.int(Math.ceil(h));
		var key:String = '$parentKey|$fx,$fy,$fw,$fh';
		var cached = _opaqueSubRectCache.get(key);
		if (cached != null) return cached;

		var res = {empty: false, x0: 0.0, y0: 0.0, x1: w, y1: h};
		var bmp = limb.parent.bitmap;
		if (bmp != null && bmp.width > 0 && bmp.height > 0 && bmp.image != null && bmp.image.buffer != null && bmp.image.buffer.data != null && bmp.image.data != null && bmp.image.width > 0 && bmp.image.height > 0)
		{
			try
			{
				var maxBmpW:Int = Std.int(Math.min(bmp.width, bmp.image.width));
				var maxBmpH:Int = Std.int(Math.min(bmp.height, bmp.image.height));
				var x0:Int = Std.int(Math.max(0, Math.min(maxBmpW, fx)));
				var y0:Int = Std.int(Math.max(0, Math.min(maxBmpH, fy)));
				var x1:Int = Std.int(Math.max(x0, Math.min(maxBmpW, fx + fw)));
				var y1:Int = Std.int(Math.max(y0, Math.min(maxBmpH, fy + fh)));
				if (x1 > x0 && y1 > y0)
				{
					var step:Int = (fw * fh <= 16384) ? 1 : 2;
					var found:Bool = false;
					var pMinX:Int = x1;
					var pMinY:Int = y1;
					var pMaxX:Int = x0;
					var pMaxY:Int = y0;
					var py:Int = y0;
					while (py < y1)
					{
						var px:Int = x0;
						while (px < x1)
						{
							if (((bmp.getPixel32(px, py) >>> 24) & 0xFF) > 4)
							{
								if (!found) { found = true; pMinX = pMaxX = px; pMinY = pMaxY = py; }
								else
								{
									if (px < pMinX) pMinX = px;
									if (px > pMaxX) pMaxX = px;
									if (py < pMinY) pMinY = py;
									if (py > pMaxY) pMaxY = py;
								}
							}
							px += step;
						}
						py += step;
					}
					if (!found && step > 1)
					{
						for (ry in y0...y1)
							for (rx in x0...x1)
								if (((bmp.getPixel32(rx, ry) >>> 24) & 0xFF) > 4)
								{
									if (!found) { found = true; pMinX = pMaxX = rx; pMinY = pMaxY = ry; }
									else
									{
										if (rx < pMinX) pMinX = rx;
										if (rx > pMaxX) pMaxX = rx;
										if (ry < pMinY) pMinY = ry;
										if (ry > pMaxY) pMaxY = ry;
									}
								}
						step = 1;
					}
					if (!found)
						res = {empty: true, x0: 0.0, y0: 0.0, x1: 0.0, y1: 0.0};
					else
					{
						var pad:Float = (step > 1) ? 1.0 : 0.0;
						var rx0:Float = Math.max(0.0, (pMinX - fx) - pad);
						var ry0:Float = Math.max(0.0, (pMinY - fy) - pad);
						var rx1:Float = Math.min(w, (pMaxX - fx) + 1.0 + pad);
						var ry1:Float = Math.min(h, (pMaxY - fy) + 1.0 + pad);
						if (rx1 <= rx0 || ry1 <= ry0)
							res = {empty: true, x0: 0.0, y0: 0.0, x1: 0.0, y1: 0.0};
						else
							res = {empty: false, x0: rx0, y0: ry0, x1: rx1, y1: ry1};
					}
				}
			}
			catch (_:Dynamic) {}
		}

		if (_opaqueSubRectCount > 1024) clearOpaqueSubRectCache();
		_opaqueSubRectCache.set(key, res);
		_opaqueSubRectCount++;
		return res;
	}

	static function accumElementBoundsFor(
		inst:OriginalFlxAnimate,
		el:FlxElement,
		parentM:FlxMatrix,
		frameIdx:Int,
		depth:Int,
		acc:{minX:Float, minY:Float, maxX:Float, maxY:Float, found:Bool},
		isRoot:Bool = false,
		ignoreAlphaTrim:Bool = false,
		ignoreRootMatrix:Bool = false
	):Void
	{
		if (el == null || !el.visible || depth > 12)
			return;

		var m = new FlxMatrix();
		if (!(isRoot && ignoreRootMatrix))
		{
			m.copyFrom(el.matrix);
			m.translate(el.x, el.y);
		}
		m.concat(parentM);

		if (el.bitmap != null)
		{
			var limb:FlxFrame = inst.frames.getByName(el.bitmap);
			if (limb == null || limb.type == flixel.graphics.frames.FlxFrame.FlxFrameType.EMPTY)
				return;

			var x0:Float = 0.0;
			var y0:Float = 0.0;
			var x1:Float = (limb.frame != null) ? limb.frame.width : 0.0;
			var y1:Float = (limb.frame != null) ? limb.frame.height : 0.0;
			if (!ignoreAlphaTrim)
			{
				var sub = getOpaqueSubRect(limb);
				if (sub.empty)
					return;
				x0 = sub.x0;
				y0 = sub.y0;
				x1 = sub.x1;
				y1 = sub.y1;
			}
			else if (x1 <= 0.0 || y1 <= 0.0)
				return;

			var limbMat = new FlxMatrix();
			limb.prepareMatrix(limbMat);
			limbMat.concat(m);

			var xs = [x0, x1, x0, x1];
			var ys = [y0, y0, y1, y1];
			for (i in 0...4)
			{
				var px = limbMat.a * xs[i] + limbMat.c * ys[i] + limbMat.tx;
				var py = limbMat.b * xs[i] + limbMat.d * ys[i] + limbMat.ty;
				if (px < acc.minX) acc.minX = px;
				if (py < acc.minY) acc.minY = py;
				if (px > acc.maxX) acc.maxX = px;
				if (py > acc.maxY) acc.maxY = py;
				acc.found = true;
			}
			return;
		}

		if (el.symbol == null || inst.anim.symbolDictionary == null)
			return;

		var sym:FlxSymbol = inst.anim.symbolDictionary.get(el.symbol.name);
		if (sym == null || sym.timeline == null)
			return;

		var symLen:Int = sym.length;
		var localFrame:Int = isRoot ? frameIdx : el.symbol.firstFrame;
		if (!isRoot && symLen > 0)
		{
			switch (el.symbol.loop)
			{
				case Loop:
					localFrame = ((localFrame % symLen) + symLen) % symLen;
				default:
					localFrame = Std.int(FlxMath.bound(localFrame, 0, symLen - 1));
			}
		}

		var layers:Array<FlxLayer> = sym.timeline.getList();
		if (layers == null)
			return;

		for (i in 0...layers.length)
		{
			var layer = layers[layers.length - 1 - i];
			if (layer == null || (!layer.visible && !inst.anim.metadata.showHiddenLayers))
				continue;

			var kf:FlxKeyFrame = layer.get(localFrame);
			if (kf == null)
				continue;

			var subOffset:Int = localFrame - kf.index;
			for (child in kf.getList())
			{
				var childFrame:Int = 0;
				if (child != null && child.symbol != null)
				{
					childFrame = child.symbol.firstFrame;
					switch (child.symbol.loop)
					{
						case SingleFrame:
						default:
							childFrame += (child.symbol.reverse ? -subOffset : subOffset);
					}
				}
				accumElementBoundsWithFrameFor(inst, child, m, childFrame, depth + 1, acc, ignoreAlphaTrim);
			}
		}
	}

	static function accumElementBoundsWithFrameFor(
		inst:OriginalFlxAnimate,
		el:FlxElement,
		parentM:FlxMatrix,
		localFrameOverride:Int,
		depth:Int,
		acc:{minX:Float, minY:Float, maxX:Float, maxY:Float, found:Bool},
		ignoreAlphaTrim:Bool = false
	):Void
	{
		if (el == null || !el.visible || depth > 12)
			return;
		if (el.bitmap != null || el.symbol == null)
		{
			accumElementBoundsFor(inst, el, parentM, localFrameOverride, depth, acc, false, ignoreAlphaTrim, false);
			return;
		}
		var sym:FlxSymbol = (inst.anim.symbolDictionary != null) ? inst.anim.symbolDictionary.get(el.symbol.name) : null;
		var symLen:Int = (sym != null) ? sym.length : 0;
		var f:Int = localFrameOverride;
		if (symLen > 0)
		{
			switch (el.symbol.loop)
			{
				case Loop:
					f = ((f % symLen) + symLen) % symLen;
				default:
					f = Std.int(FlxMath.bound(f, 0, symLen - 1));
			}
		}
		accumElementBoundsFor(inst, el, parentM, f, depth, acc, true, ignoreAlphaTrim, false);
	}

	inline function _removeBOM(str:String) //Removes BOM byte order indicator
	{
		return backend.CoolUtil.stripBom(str);
	}

	public function pauseAnimation()
	{
		if(anim.curInstance == null || anim.curSymbol == null) return;
		anim.pause();
	}
	public function resumeAnimation()
	{
		if(anim.curInstance == null || anim.curSymbol == null) return;
		anim.play();
	}

	var _finishCallbackFired:Bool = false;
	var _lastAnimFrame:Int = -1;

	inline function hasValidAnimSymbol():Bool
	{
		return anim != null && anim.curInstance != null && anim.curInstance.symbol != null;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (hasValidAnimSymbol())
		{
			var curF:Int = anim.curFrame;
			if (curF != _lastAnimFrame)
			{
				_lastAnimFrame = curF;
				if (animateAnimController != null)
				{
					var symName:String = (anim.curSymbol != null) ? anim.curSymbol.name : '';
					animateAnimController.onFrameChange.dispatch(symName, curF, curF);
				}
			}
			if (anim.finished && !_finishCallbackFired)
			{
				_finishCallbackFired = true;
				var finishedName:String = (anim.curSymbol != null) ? anim.curSymbol.name : '';
				var cb:Dynamic = null;
				if (animateAnimController != null && animateAnimController.finishCallback != null)
					cb = animateAnimController.finishCallback;
				else if (animation != null && animation.finishCallback != null)
					cb = animation.finishCallback;

				if (cb != null)
					cb(finishedName);
				if (animateAnimController != null)
					animateAnimController.onFinish.dispatch(finishedName);
			}
		}
	}

	public function playAnim(name:String, forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0):Void
	{
		_finishCallbackFired = false;
		_lastAnimFrame = -1;
		if (anim != null)
		{
			var prevInst = anim.curInstance;
			var wasFin = hasValidAnimSymbol() ? anim.finished : false;
			anim.play(name, forced, reverse, startFrame);
			if (forced || wasFin || prevInst != anim.curInstance)
			{
				@:privateAccess anim._tick = 0.0;
			}
			@:privateAccess if (anim.curInstance != null)
				anim.curInstance.updateRender(0, hasValidAnimSymbol() ? anim.curFrame : 0, anim.symbolDictionary, anim.swfRender);
		}
		else if (animation != null)
			animation.play(name, forced, reverse, startFrame);
	}
}