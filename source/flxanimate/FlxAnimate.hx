package flxanimate;

import openfl.geom.Point;
import flxanimate.interfaces.IFilterable;
import openfl.display.BlendMode;
import flixel.graphics.frames.FlxFramesCollection;
import haxe.extern.EitherType;
import flxanimate.display.FlxAnimateFilterRenderer;
import openfl.filters.BitmapFilter;
import flxanimate.geom.FlxMatrix3D;
import openfl.display.Sprite;
import flixel.util.FlxColor;
import flixel.graphics.FlxGraphic;
import openfl.geom.Rectangle;
import openfl.display.BitmapData;
import flixel.util.FlxDestroyUtil;
import flixel.math.FlxRect;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxPoint;
import flixel.FlxCamera;
import flxanimate.animate.*;
import flxanimate.zip.Zip;
import openfl.Assets;
import haxe.io.BytesInput;
import flixel.sound.FlxSound;
import flixel.FlxG;
import flxanimate.data.AnimationData;
import flixel.FlxSprite;
import flxanimate.animate.FlxAnim;
import flxanimate.frames.FlxAnimateFrames;
import flixel.math.FlxMatrix;
import openfl.geom.ColorTransform;
import flixel.math.FlxMath;
import flixel.FlxBasic;

typedef Settings = {
	?ButtonSettings:Map<String, flxanimate.animate.FlxAnim.ButtonSettings>,
	?FrameRate:Float,
	?Reversed:Bool,
	?OnComplete:Void->Void,
	?ShowPivot:Bool,
	?Antialiasing:Bool,
	?ScrollFactor:FlxPoint,
	?Offset:FlxPoint,
}

@:access(openfl.geom.ColorTransform)
@:access(openfl.geom.Rectangle)
@:access(flixel.graphics.frames.FlxFrame)
@:access(flixel.FlxCamera)
class FlxAnimate extends FlxSprite
{
	public var anim(default, null):FlxAnim;

	// #if FLX_SOUND_SYSTEM
	// public var audio:FlxSound;
	// #end

	var rect:Rectangle;

	var _symbols:Array<FlxSymbol>;

	public var filters:Array<BitmapFilter> = null;

	public var showPivot(default, set):Bool;

	var _pivot:FlxFrame;
	var _indicator:FlxFrame;

	var renderer:FlxAnimateFilterRenderer = new FlxAnimateFilterRenderer();

	var filterCamera:FlxCamera;

	public var relativeX:Float = 0;

	public var relativeY:Float = 0;
	public var fixedFlipWidth:Float = 0;
	public var fixedFlipHeight:Float = 0;
	public var useRenderTexture:Bool = false;
	var _rtCamera:FlxCamera = null;
	var _rtGraphic:FlxGraphic = null;
	var _rtFrame:FlxFrame = null;
	var _rtCompositeMat:FlxMatrix = new FlxMatrix();
	var _rtDrawMat:FlxMatrix = new FlxMatrix();
	var _rtLastBounds:Rectangle = new Rectangle();
	var _rtCacheKey:String = null;
	var _rtHasNullImage:Bool = false;
	var _staleRtGraphics:Array<FlxGraphic> = [];
	var _inCompositeRT:Bool = false;
	var _rtCacheMap:Map<String, {graphic:FlxGraphic, frame:FlxFrame, bounds:Rectangle}> = null;
	var _rtCacheOrder:Array<String> = null;

	/**
	 * # Description
	 * The `FlxAnimate` class calculates in real time a texture atlas through
	 * ## WARNINGS
	 * - This does **NOT** convert the frames into a spritesheet
	 * - Since this is some sort of beta, expect that there could be some inconveniences (bugs, crashes, etc).
	 *
	 * @param X 		The initial X position of the sprite.
	 * @param Y 		The initial Y position of the sprite.
	 * @param Path      The path to the texture atlas, **NOT** the path of the any of the files inside the texture atlas (`Animation.json`, `spritemap.json`, etc).
	 * @param Settings  Optional settings for the animation (antialiasing, framerate, reversed, etc.).
	 */
	public function new(X:Float = 0, Y:Float = 0, ?Path:String, ?Settings:Settings)
	{
		super(X, Y);
		anim = new FlxAnim(this);
		showPivot = false;
		if (Path != null)
			loadAtlas(Path);
		if (Settings != null)
			setTheSettings(Settings);


		rect = Rectangle.__pool.get();
	}

	/**
	 * Loads a regular atlas.
	 * @param Path The path where the atlas is located. Must be the folder, **NOT** any of the contents of it!
	 */
	public function loadAtlas(Path:String)
	{
		if (!Assets.exists('$Path/Animation.json') && haxe.io.Path.extension(Path) != "zip")
		{
			FlxG.log.error('Animation file not found in specified path: "$Path", have you written the correct path?');
			return;
		}
		loadSeparateAtlas(atlasSetting(Path), FlxAnimateFrames.fromTextureAtlas(Path));
	}
	/**
	 * Function in handy to load atlases that share same animation/frames but dont necessarily mean it comes together.
	 * @param animation The animation file. This should be the content of the `JSON`, **NOT** the path of it.
	 * @param frames The collection of frames.
	 */
	public function loadSeparateAtlas(?animation:String = null, ?frames:FlxFramesCollection = null)
	{
		if (frames != null)
			this.frames = frames;
		if (animation != null)
		{
			/*
			var eReg = ~/"(F|filters)": /,
				eReg2 = ~/(\{([^{}]|(?R))*\})/s,
				eReg3 = ~/("(.+)")/;

			var lastMatch = 0, position, filterPos = null;


			while (eReg.matchSub(animation, lastMatch))
			{
				position = eReg.matchedPos();

				if (eReg2.matchSub(animation, position.pos + position.len))
				{

					var string = eReg2.matched(0);
					if (lastMatch == 0)
					{
						var pos = eReg2.matchedPos();
						filterPos = {pos: position.pos, len: position.len + (pos.pos - position.pos + pos.len)};
					}
					position = eReg2.matchedPos();

					var len = 0;
					var repeated:Map<String, Int> = [];
					while (eReg3.matchSub(animation, position.pos + len, filterPos.pos + filterPos.len))
					{
						var filter = eReg3.matched(0);
						position = eReg3.matchedPos();


						if (repeated.exists(filter))
						{
							var mod = '"${filter.substring(1, filter.length - 1)}_${repeated.get(filter) + 1}"';

							animation = animation.substring(0, position.pos) + mod + animation.substring(position.pos + position.len);
							repeated.set(filter, repeated.get(filter) + 1);
						}
						else
							repeated.set(filter, 0);

						len += position.len;

						if (eReg2.matchSub(animation, position.pos + len))
						{
							var pos = eReg2.matchedPos();
							len += (pos.pos - position.pos) + pos.len;
						}
					}

					position = eReg2.matchedPos();
				}

				lastMatch = position.pos + position.len;
			}
			*/
			var json:AnimAtlas = haxe.Json.parse(animation);

			anim._loadAtlas(json);
		}
		if (anim != null)
			origin = anim.curInstance.symbol.transformationPoint;
		@:privateAccess
		FlxAnimateFrames.zip = null;
	}

	/**
	 * the function `draw()` renders the symbol that `anim` has currently plus a pivot that you can toggle on or off.
	 */
	public override function draw():Void
	{
		if (FlxG.renderTile && (useRenderTexture || (this.shader != null && Std.isOfType(this.shader, backend.VSliceModCompat.VSliceDropShadowShader))))
		{
			if (drawCompositeRT()) return;
		}
		_matrix.identity();
		if (flipX)
		{
			_matrix.a *= -1;
			_matrix.tx += (fixedFlipWidth > 0) ? fixedFlipWidth : width;
		}
		if (flipY)
		{
			_matrix.d *= -1;
			_matrix.ty += (fixedFlipHeight > 0) ? fixedFlipHeight : height;
		}

		_flashRect.setEmpty();
		_parseDepth = 0;
		_visitedSymbols.clear();

		try {
			parseElement(anim.curInstance, _matrix, colorTransform, cameras, scrollFactor);
		} catch (e:Dynamic) {
			// Safety net: animation parse failed (e.g. circular symbol reference).
			// Log once and skip this frame instead of crashing.
			trace('[FlxAnimate] draw() error on symbol "'
				+ (anim != null && anim.curInstance != null ? Std.string(anim.curInstance) : '?')
				+ '": ' + Std.string(e));
		}

		width = _flashRect.width;
		height = _flashRect.height;
		frameWidth = Math.round(width);
		frameHeight = Math.round(height);

		relativeX = _flashRect.x - x;
		relativeY = _flashRect.y - y;

		if (showPivot)
		{
			drawLimb(_pivot, new FlxMatrix(1, 0, 0, 1, origin.x - _pivot.frame.width * 0.5, origin.y - _pivot.frame.height * 0.5), cameras);
			drawLimb(_indicator, new FlxMatrix(1, 0, 0, 1, -_indicator.frame.width * 0.5, -_indicator.frame.height * 0.5), cameras);
		}
	}

	function drawCompositeRT():Bool
	{
		try
		{
			if (anim == null || anim.curInstance == null) return false;
			if (_rtCamera == null)
			{
				_rtCamera = new FlxCamera(0, 0, FlxG.width, FlxG.height, 1);
				_rtCamera.bgColor = 0x00000000;
			}

			var symKey:String = (anim.curSymbol != null ? anim.curSymbol.name : '') + '|' + (anim.curInstance.symbol != null ? anim.curInstance.symbol.name : '');
			var cacheKey:String = symKey + '|' + Std.string(anim.curFrame) + '|' + (antialiasing ? '1' : '0');
			var b:Rectangle = _rtLastBounds;
			var frameToDraw:FlxFrame = null;

			if (_rtCacheMap == null)
			{
				_rtCacheMap = new Map();
				_rtCacheOrder = [];
			}

			var cached = (spriteElements == null) ? _rtCacheMap.get(cacheKey) : null;
			if (cached != null && cached.graphic != null && cached.graphic.bitmap != null && cached.frame != null)
			{
				// Touch LRU order only when moving from an older slot
				if (_rtCacheOrder.length > 0 && _rtCacheOrder[_rtCacheOrder.length - 1] != cacheKey)
				{
					_rtCacheOrder.remove(cacheKey);
					_rtCacheOrder.push(cacheKey);
				}
				_rtLastBounds.copyFrom(cached.bounds);
				b = _rtLastBounds;
				frameToDraw = cached.frame;
			}
			else
			{
				_rtCamera.clearDrawStack();
				_rtCamera.canvas.graphics.clear();

				// Render unflipped in pure local symbol coordinates (never culled by stage x/y or _rtCamera screen bounds)
				_matrix.identity();
				_flashRect.setEmpty();
				_parseDepth = 0;
				_visitedSymbols.clear();
				_rtHasNullImage = false;
				_inCompositeRT = true;
				parseElement(anim.curInstance, _matrix, new ColorTransform(), {instance: null}, [_rtCamera], scrollFactor);
				_inCompositeRT = false;

				if (_rtHasNullImage)
				{
					_rtCamera.clearDrawStack();
					_rtCamera.canvas.graphics.clear();
					return false;
				}

				_rtCamera.render();
				var localBounds:Rectangle = (_flashRect.width > 0.5 && _flashRect.height > 0.5) ? _flashRect : _rtCamera.canvas.getBounds(null);
				if (localBounds == null || localBounds.width <= 0.5 || localBounds.height <= 0.5)
				{
					_rtCamera.clearDrawStack();
					_rtCamera.canvas.graphics.clear();
					return false;
				}
				_rtLastBounds.copyFrom(localBounds);
				b = _rtLastBounds;

				var rw:Int = Std.int(Math.max(1, Math.ceil(b.width)));
				var rh:Int = Std.int(Math.max(1, Math.ceil(b.height)));
				var bmpData = new BitmapData(rw, rh, true, 0);
				var gfx = FlxGraphic.fromBitmapData(bmpData, true, null, false);
				if (gfx == null || gfx.bitmap == null || gfx.bitmap.image == null)
				{
					_rtCamera.clearDrawStack();
					_rtCamera.canvas.graphics.clear();
					return false;
				}
				gfx.persist = true;
				var fr:FlxFrame = gfx.imageFrame.frame;
				if (fr == null)
				{
					backend.Paths.destroyGraphic(gfx);
					_rtCamera.clearDrawStack();
					_rtCamera.canvas.graphics.clear();
					return false;
				}

				// Rasterize limbs directly via Cairo software surface — immune to mid-frame OpenGL FBO/readPixels corruption
				_rtDrawMat.identity();
				_rtDrawMat.translate(-b.x, -b.y);
				gfx.bitmap.draw(_rtCamera.canvas, _rtDrawMat, null, null, null, antialiasing);

				_rtCamera.clearDrawStack();
				_rtCamera.canvas.graphics.clear();

				fr.frame.set(0, 0, rw, rh);
				fr.sourceSize.set(rw, rh);
				fr.offset.set(0, 0);
				fr.uv.set(0, 0, 1.0, 1.0);
				fr.angle = flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0;

				var maxCache:Int = #if android (mobile.StorageUtil.isLowRamDevice() ? 8 : 24) #else 32 #end;
				var bCopy = new Rectangle(b.x, b.y, b.width, b.height);
				_rtCacheMap.set(cacheKey, {graphic: gfx, frame: fr, bounds: bCopy});
				_rtCacheOrder.push(cacheKey);
				while (_rtCacheOrder.length > maxCache)
				{
					var oldKey = _rtCacheOrder.shift();
					if (oldKey != null)
					{
						var oldEntry = _rtCacheMap.get(oldKey);
						_rtCacheMap.remove(oldKey);
						if (oldEntry != null && oldEntry.graphic != null)
							backend.Paths.destroyGraphic(oldEntry.graphic);
					}
				}
				_rtGraphic = gfx;
				_rtFrame = fr;
				_rtCacheKey = cacheKey;
				frameToDraw = fr;
			}

			if (this.shader != null && Std.isOfType(this.shader, backend.VSliceModCompat.VSliceDropShadowShader))
				cast(this.shader, backend.VSliceModCompat.VSliceDropShadowShader).updateFrameInfo(frameToDraw);

			var cams = this.cameras;
			if (cams == null) return true;
			for (camera in cams)
			{
				if (camera == null || !camera.visible || !camera.exists) continue;
				getScreenPosition(_point, camera).subtractPoint(offset).addPoint(origin);
				_rtCompositeMat.identity();
				_rtCompositeMat.translate(b.x, b.y);
				if (flipX)
				{
					var fw:Float = (fixedFlipWidth > 0) ? fixedFlipWidth : ((frameWidth > 0) ? frameWidth : b.width);
					_rtCompositeMat.scale(-1, 1);
					_rtCompositeMat.translate(fw, 0);
				}
				if (flipY)
				{
					var fh:Float = (fixedFlipHeight > 0) ? fixedFlipHeight : ((frameHeight > 0) ? frameHeight : b.height);
					_rtCompositeMat.scale(1, -1);
					_rtCompositeMat.translate(0, fh);
				}
				_rtCompositeMat.translate(-origin.x, -origin.y);
				_rtCompositeMat.scale(scale.x, scale.y);
				if (bakedRotationAngle <= 0 && angle != 0)
				{
					updateTrig();
					_rtCompositeMat.rotateWithTrig(_cosAngle, _sinAngle);
				}
				if (isPixelPerfectRender(camera))
					_point.floor();
				_rtCompositeMat.translate(_point.x, _point.y);
				camera.drawPixels(frameToDraw, null, _rtCompositeMat, colorTransform, BlendMode.NORMAL, antialiasing, this.shader);
			}

			width = b.width * Math.abs(scale.x);
			height = b.height * Math.abs(scale.y);
			frameWidth = Math.round(b.width);
			frameHeight = Math.round(b.height);
			relativeX = b.x;
			relativeY = b.y;
			return true;
		}
		catch (_:Dynamic)
		{
			_inCompositeRT = false;
			return false;
		}
	}

	var st = 0;
	var _parseDepth:Int = 0;
	static inline final MAX_PARSE_DEPTH:Int = 300;
	public var spriteElements:haxe.ds.ObjectMap<FlxElement, flixel.FlxSprite> = null;
	public var spriteElementDrawer:FlxAnimate->flixel.FlxSprite->FlxMatrix->ColorTransform->Array<FlxCamera>->BlendMode->Void = null;
	var _parentTransformOwner:FlxAnimate = null;

	public function attachSpriteElement(el:FlxElement, spr:flixel.FlxSprite):Void
	{
		if (el == null || spr == null) return;
		if (spriteElements == null) spriteElements = new haxe.ds.ObjectMap<FlxElement, flixel.FlxSprite>();
		spriteElements.set(el, spr);
	}

	public function drawWithMatrix(m:FlxMatrix, colorFilter:ColorTransform, ?cameras:Array<FlxCamera> = null, ?activeBlend:BlendMode = null, ?parentOwner:FlxAnimate = null):Void
	{
		if (anim == null || anim.curInstance == null) return;
		var prevDepth:Int = _parseDepth;
		_parseDepth = 0;
		var prevVisited = _visitedSymbols;
		_visitedSymbols = new haxe.ds.ObjectMap<FlxSymbol, Bool>();
		var prevOwner = _parentTransformOwner;
		var prevRT = _inCompositeRT;
		_parentTransformOwner = parentOwner;
		if (parentOwner != null && parentOwner._inCompositeRT)
			_inCompositeRT = true;
		try
		{
			parseElement(anim.curInstance, m, colorFilter != null ? colorFilter : new ColorTransform(), null, cameras != null ? cameras : this.cameras, null, activeBlend);
		}
		catch (_:Dynamic) {}
		_inCompositeRT = prevRT;
		_parentTransformOwner = prevOwner;
		_visitedSymbols = prevVisited;
		_parseDepth = prevDepth;
	}
	// Cycle detector: keyed by FlxSymbol OBJECT IDENTITY (not name string),
	// so unnamed/empty-named symbols are also tracked and circular references
	// are always caught regardless of whether instance.symbol.name is empty.
	var _visitedSymbols:haxe.ds.ObjectMap<FlxSymbol, Bool> = new haxe.ds.ObjectMap<FlxSymbol, Bool>();

	@:access(flxanimate.animate.SymbolParameters)
	function parseElement(instance:FlxElement, m:FlxMatrix, colorFilter:ColorTransform, ?filterInstance:{?instance:FlxElement} = null, ?cameras:Array<FlxCamera> = null, ?scrollFactor:FlxPoint = null, ?activeBlend:BlendMode = null)
	{
		// Count EVERY entry (before any early return) so ALL recursive paths are bounded.
		_parseDepth++;
		if (instance == null || !instance.visible || _parseDepth > MAX_PARSE_DEPTH)
		{
			_parseDepth--;
			return;
		}

		var mainSymbol = instance == anim.curInstance;
		var filterin = filterInstance != null;

		var skipFilters = anim.metadata.skipFilters;

		if (cameras == null)
			cameras = this.cameras;


		//if (scrollFactor == null)
		//	scrollFactor = FlxPoint.get();

		//var scroll = new FlxPoint().copyFrom(scrollFactor);

		var matrix = instance._matrix;

		matrix.copyFrom(instance.matrix);
		matrix.translate(instance.x, instance.y);
		matrix.concat(m);


		var colorEffect = instance._color;
		colorEffect.__copyFrom(colorFilter);

		if (spriteElements != null && spriteElements.exists(instance))
		{
			var sprEl:flixel.FlxSprite = spriteElements.get(instance);
			if (sprEl != null && sprEl.exists && sprEl.visible && sprEl.alpha > 0 && spriteElementDrawer != null)
				spriteElementDrawer(this, sprEl, matrix, colorEffect, cameras, activeBlend);
			_parseDepth--;
			return;
		}


		var symbol = (instance.symbol != null) ? anim.symbolDictionary.get(instance.symbol.name) : null;

		if (instance.bitmap == null && symbol == null)
		{
			_parseDepth--;
			return;
		}

		if (instance.bitmap != null)
		{
			drawLimb(frames.getByName(instance.bitmap), matrix, colorEffect, filterin, activeBlend, scrollFactor, cameras);
			_parseDepth--;
			return;
		}

		// Guard: skip symbols already on the current render call stack to break circular references.
		// Use FlxSymbol OBJECT IDENTITY (not name string) so unnamed/null-named symbols are
		// also tracked — empty symName previously bypassed this check and caused stack overflow.
		// Exception: the cacheToBitmap path legitimately calls parseElement(instance, ..., {instance:instance})
		// to render the symbol into an offscreen filter camera — that is NOT a cycle.
		var isSelfFilterCall = (filterInstance != null && filterInstance.instance == instance);
		if (!isSelfFilterCall && _visitedSymbols.exists(symbol))
		{
			_parseDepth--;
			return;
		}
		if (!isSelfFilterCall) _visitedSymbols.set(symbol, true);
		var hasFilters:Bool = (instance.symbol.filters != null && instance.symbol.filters.length > 0) || (this.filters != null && mainSymbol);
		var needsBitmapCache:Bool = instance.symbol._cacheAsBitmap || hasFilters;
		var cacheToBitmap = !skipFilters && needsBitmapCache && (!filterin || filterin && filterInstance.instance != instance);
		var effBlend:BlendMode = (instance.symbol.blendMode != null && instance.symbol.blendMode != BlendMode.NORMAL) ? instance.symbol.blendMode : activeBlend;

		if (cacheToBitmap)
		{
			if (instance.symbol._renderDirty)
			{
				if (instance.symbol._filterCamera == null)
				{
					instance.symbol._filterCamera = new FlxCamera(0,0,0,0,1);
					instance.symbol._filterCamera.bgColor = 0x00000000;
				}

				instance.symbol._filterMatrix.copyFrom(instance.symbol.cacheAsBitmapMatrix);

				// Mark as not dirty BEFORE recursing to prevent infinite mutual recursion
				// when a symbol references itself or creates a cycle (causes stack overflow).
				instance.symbol._renderDirty = false;

				parseElement(instance, instance.symbol._filterMatrix, new ColorTransform(), {instance: instance}, [instance.symbol._filterCamera]);


				@:privateAccess
				renderFilter(instance.symbol, instance.symbol.filters, renderer);

			}
			if (instance.symbol._filterFrame != null)
			{
				if (instance.symbol.colorEffect != null)
					colorEffect.concat(instance.symbol.colorEffect.c_Transform);

				matrix.copyFrom(instance.symbol._filterMatrix);
				matrix.concat(m);


				drawLimb(instance.symbol._filterFrame, matrix, colorEffect, filterin, effBlend, scrollFactor, cameras);
			}
		}
		else
		{
			if (instance.symbol.colorEffect != null && (!filterin || filterin && filterInstance.instance != instance))
				colorEffect.concat(instance.symbol.colorEffect.c_Transform);

			var firstFrame:Int = instance.symbol._curFrame;
			switch (instance.symbol.type)
			{
				case Button: firstFrame = setButtonFrames(firstFrame);
				default:
			}

			var layers = symbol.timeline.getList();

			for (i in 0...layers.length)
			{
				var layer = layers[layers.length - 1 - i];

				if (!layer.visible && (!filterin && mainSymbol || !anim.metadata.showHiddenLayers) || layer.type == Clipper && layer._correctClip) continue;

				layer._setCurFrame(firstFrame);

				var frame = layer._currFrame;

				if (frame == null) continue;

				var toBitmap = frame.filters != null || layer.type.getName() == "Clipped";

				if (skipFilters)
					toBitmap = false;

				var needsRender:Bool = toBitmap && (frame._renderDirty || layer._filterFrame == null);
				if (needsRender && layer._clipper != null)
				{
					var clipper = layer._clipper;
					clipper._setCurFrame(firstFrame);
					var clipFrame = clipper._currFrame;
					if (clipFrame != null)
					{
						if (clipper._filterCamera == null)
						{
							clipper._filterCamera = new FlxCamera();
							clipper._filterCamera.bgColor = 0x00000000;
						}
						// renderFilter() clears the clipper camera canvas after masking, so always
						// populate it when the clipped layer is about to render a new bitmap frame.
						@:privateAccess
						clipper._filterCamera.clearDrawStack();
						clipper._filterCamera.canvas.graphics.clear();
						clipFrame._renderDirty = false;
						renderLayer(clipFrame, new FlxMatrix(), new ColorTransform(), {instance: null}, [clipper._filterCamera]);
						clipper._filterMatrix.identity();
					}
				}
				var coloreffect:ColorTransform = colorEffect;
				if (frame.colorEffect != null)
				{
					var nextCt = new ColorTransform();
					nextCt.__copyFrom(colorEffect);
					nextCt.concat(frame.colorEffect.__create());
					coloreffect = nextCt;
				}
				
				if (toBitmap)
				{
					if (!frame._renderDirty && layer._filterFrame != null)
					{
						var mat = new FlxMatrix();
						mat.copyFrom(layer._filterMatrix);
						mat.concat(matrix);

						drawLimb(layer._filterFrame, mat, coloreffect, filterin, effBlend, scrollFactor, cameras);
						continue;
					}
					else if (layer._filterCamera == null)
					{
						layer._filterCamera = new FlxCamera();
						layer._filterCamera.bgColor = 0x00000000;
					}
				}

				renderLayer(frame, (toBitmap) ? new FlxMatrix() : matrix, coloreffect, (toBitmap) ? {instance: null} : filterInstance, (toBitmap) ? [layer._filterCamera] : cameras, toBitmap ? null : effBlend);

				if (toBitmap)
				{
					layer._filterMatrix.identity();

					renderFilter(layer, frame.filters, renderer, (layer._clipper != null) ? layer._clipper._filterCamera : null);

					frame._renderDirty = false;

					var mat = new FlxMatrix();
					mat.copyFrom(layer._filterMatrix);
					mat.concat(matrix);

					drawLimb(layer._filterFrame, mat, coloreffect, filterin, effBlend, scrollFactor, cameras);
				}
			}
		}
		_parseDepth--;
		if (!isSelfFilterCall) _visitedSymbols.remove(symbol);
	}
	inline function renderLayer(frame:FlxKeyFrame, matrix:FlxMatrix, colorEffect:ColorTransform, ?instance:{?instance:FlxElement} = null, ?cameras:Array<FlxCamera>, ?activeBlend:BlendMode = null)
	{
		for (element in frame.getList())
			parseElement(element, matrix, colorEffect, instance, cameras, null, activeBlend);
	}
	function renderFilter(filterInstance:IFilterable, filters:Array<BitmapFilter>, renderer:FlxAnimateFilterRenderer, ?mask:FlxCamera)
	{
		var masking = mask != null;
		var filterCamera = filterInstance._filterCamera;
		filterCamera.render();

		var rect = filterCamera.canvas.getBounds(null);

		if (filters != null && filters.length > 0)
		{
			var extension = Rectangle.__pool.get();

			for (filter in filters)
			{
				@:privateAccess
				extension.__expand(-filter.__leftExtension,
					-filter.__topExtension, filter.__leftExtension
					+ filter.__rightExtension,
					filter.__topExtension
					+ filter.__bottomExtension);
			}
			rect.width += extension.width;
			rect.height += extension.height;
			rect.x = extension.x;
			rect.y = extension.y;

			Rectangle.__pool.release(extension);
		}
		else
		{
			// Without filter padding, `applyFilter` expects rect.x/rect.y == 0 (canvas offset lives in `b`).
			rect.x = 0;
			rect.y = 0;
		}

		filterInstance.updateBitmaps(rect);

		var gfx = renderer.graphicstoBitmapData(filterCamera.canvas.graphics, filterInstance._bmp1);

		if (gfx == null) return;

		var gfxMask = null;
		if (masking)
		{
			mask.render();
			gfxMask = renderer.graphicstoBitmapData(mask.canvas.graphics);
		}

		var b = Rectangle.__pool.get();

		@:privateAccess
		filterCamera.canvas.__getBounds(b, filterInstance._filterMatrix);

		var point:FlxPoint = null;
		var maskScale:FlxPoint = null;

		@:privateAccess
		if (masking && gfxMask != null)
		{
			var extension = Rectangle.__pool.get();

			mask.canvas.__getBounds(extension, filterInstance._filterMatrix);

			var targetBmp:BitmapData = (filterInstance._filterFrame != null && filterInstance._filterFrame.parent != null)
				? filterInstance._filterFrame.parent.bitmap : null;
			var tw:Float = (targetBmp != null && targetBmp.width > 0) ? targetBmp.width : ((rect.width > 0.0001) ? rect.width : 1.0);
			var th:Float = (targetBmp != null && targetBmp.height > 0) ? targetBmp.height : ((rect.height > 0.0001) ? rect.height : 1.0);
			var mw:Float = (gfxMask.width > 0) ? gfxMask.width : ((extension.width > 0.0001) ? extension.width : 1.0);
			var mh:Float = (gfxMask.height > 0) ? gfxMask.height : ((extension.height > 0.0001) ? extension.height : 1.0);
			point = FlxPoint.get((b.x + rect.x - extension.x) / mw, (b.y + rect.y - extension.y) / mh);
			maskScale = FlxPoint.get(tw / mw, th / mh);

			Rectangle.__pool.release(extension);
		}

		renderer.applyFilter(gfx, filterInstance._filterFrame.parent.bitmap, filterInstance._bmp1, filterInstance._bmp2, filters, rect, gfxMask, point, maskScale);
		if (gfxMask != null)
		{
			backend.Paths.disposeBitmapData(gfxMask);
			gfxMask = null;
		}
		point = FlxDestroyUtil.put(point);
		maskScale = FlxDestroyUtil.put(maskScale);
		
		filterInstance._filterMatrix.translate(Math.round((b.x + rect.x)), Math.round((b.y + rect.y)));
		@:privateAccess
		filterCamera.clearDrawStack();
		filterCamera.canvas.graphics.clear();

		if (masking)
		{
			@:privateAccess
			mask.clearDrawStack();
			mask.canvas.graphics.clear();
		}

		Rectangle.__pool.release(b);
	}

	var pressed:Bool = false;
	function setButtonFrames(frame:Int)
	{
		var badPress:Bool = false;
		var goodPress:Bool = false;
		#if !mobile
		if (FlxG.mouse.pressed && FlxG.mouse.overlaps(this))
			goodPress = true;
		if (FlxG.mouse.pressed && !FlxG.mouse.overlaps(this) && !goodPress)
		{
			badPress = true;
		}
		if (!FlxG.mouse.pressed)
		{
			badPress = false;
			goodPress = false;
		}
		if (FlxG.mouse.overlaps(this) && !badPress)
		{
			@:privateAccess
			var event = anim.buttonMap.get(anim.curSymbol.name);
			if (FlxG.mouse.justPressed && !pressed)
			{
				if (event != null)
					new ButtonEvent((event.Callbacks != null) ? event.Callbacks.OnClick : null #if FLX_SOUND_SYSTEM, event.Sound #end).fire();
				pressed = true;
			}
			frame = (FlxG.mouse.pressed) ? 2 : 1;

			if (FlxG.mouse.justReleased && pressed)
			{
				if (event != null)
					new ButtonEvent((event.Callbacks != null) ? event.Callbacks.OnRelease : null #if FLX_SOUND_SYSTEM, event.Sound #end).fire();
				pressed = false;
			}
		}
		else
		{
			frame = 0;
		}
		#else
		FlxG.log.error("Button stuff isn't available for mobile!");
		#end
		return frame;
	}
	var _mat:FlxMatrix = new FlxMatrix();
	function drawLimb(limb:FlxFrame, _matrix:FlxMatrix, ?colorTransform:ColorTransform = null, filterin:Bool = false, ?blendMode:BlendMode, ?scrollFactor:FlxPoint = null, cameras:Array<FlxCamera> = null)
	{
		if (colorTransform != null && (colorTransform.alphaMultiplier == 0 || colorTransform.alphaOffset == -255) || limb == null || limb.type == EMPTY)
			return;

		if (blendMode == null)
			blendMode = BlendMode.NORMAL;

		if (cameras == null)
			cameras = this.cameras;

		for (camera in cameras)
		{
			_mat.identity();
			limb.prepareMatrix(_mat);
			var matrix = _mat;
			matrix.concat(_matrix);

			if (camera == null || !camera.visible || !camera.exists)
				continue;


			if (_inCompositeRT)
			{
				if (limb == null || limb.frame == null || limb.parent == null || limb.parent.bitmap == null || limb.parent.bitmap.image == null)
				{
					if (_parentTransformOwner != null) _parentTransformOwner._rtHasNullImage = true;
					else _rtHasNullImage = true;
					continue;
				}
				limb.frame.copyToFlash(rect);
				rect.offset(-rect.x, -rect.y);
				rect.__transform(rect, matrix);
				if (_indicator != limb && _pivot != limb)
				{
					if (_parentTransformOwner != null) _parentTransformOwner._flashRect = _parentTransformOwner._flashRect.union(rect);
					else _flashRect = _flashRect.union(rect);
				}
				camera.drawPixels(limb, null, matrix, colorTransform, blendMode, true, null);
				continue;
			}

			if (!filterin)
			{
				var xf:FlxAnimate = (_parentTransformOwner != null) ? _parentTransformOwner : this;
				xf.getScreenPosition(_point, camera).subtractPoint(xf.offset);
				if (limb != _pivot && limb != _indicator)
				{
					matrix.translate(-xf.origin.x, -xf.origin.y);

					matrix.scale(xf.scale.x, xf.scale.y);

					if (xf.bakedRotationAngle <= 0)
					{
						xf.updateTrig();

						if (xf.angle != 0)
							matrix.rotateWithTrig(xf._cosAngle, xf._sinAngle);
					}

					_point.addPoint(xf.origin);
				}
				else
				{
					matrix.scale(0.9, 0.9);

					matrix.a /= camera.zoom;
					matrix.d /= camera.zoom;
					matrix.tx /= camera.zoom;
					matrix.ty /= camera.zoom;
				}

				if (xf.isPixelPerfectRender(camera))
				{
					_point.floor();
				}

				matrix.translate(_point.x, _point.y);

				if (!limbOnScreen(limb, matrix, camera))
					continue;
			}
			if (!_inCompositeRT && this.shader != null && Std.isOfType(this.shader, backend.VSliceModCompat.VSliceDropShadowShader))
				cast(this.shader, backend.VSliceModCompat.VSliceDropShadowShader).updateFrameInfo(limb);
			camera.drawPixels(limb, null, matrix, colorTransform, blendMode, (!filterin) ? antialiasing : true, _inCompositeRT ? null : this.shader);
		}

		width = rect.width;
		height = rect.height;
		frameWidth = Std.int(width);
		frameHeight = Std.int(height);

		#if FLX_DEBUG
		if (FlxG.debugger.drawDebug && limb != _pivot && limb != _indicator)
		{
			var oldX = x;
			var oldY = y;

			x = rect.x;
			y = rect.y;
			drawDebug();
			x = oldX;
			y = oldY;
		}
		#end
		#if FLX_DEBUG
		FlxBasic.visibleCount++;
		#end
	}

	function limbOnScreen(limb:FlxFrame, m:FlxMatrix, ?Camera:FlxCamera = null)
	{
		if (Camera == null)
			Camera = FlxG.camera;

		limb.frame.copyToFlash(rect);

		rect.offset(-rect.x, -rect.y);

		rect.__transform(rect, m);

		_point.copyFromFlash(rect.topLeft);

		//if ([_indicator, _pivot].indexOf(limb) == -1)
		if (_indicator != limb && _pivot != limb)
			_flashRect = _flashRect.union(rect);

		return Camera.containsPoint(_point, rect.width, rect.height);
	}

	override function destroy()
	{
		if (rect != null)
		{
			Rectangle.__pool.release(rect);
			rect = null;
		}
		filterCamera = FlxDestroyUtil.destroy(filterCamera);
		_rtCamera = FlxDestroyUtil.destroy(_rtCamera);
		if (_rtCacheMap != null)
		{
			for (entry in _rtCacheMap)
			{
				if (entry != null && entry.graphic != null)
					backend.Paths.destroyGraphic(entry.graphic);
			}
			_rtCacheMap.clear();
			_rtCacheMap = null;
		}
		if (_rtCacheOrder != null)
		{
			_rtCacheOrder.resize(0);
			_rtCacheOrder = null;
		}
		_rtGraphic = null;
		if (_staleRtGraphics != null && _staleRtGraphics.length > 0)
		{
			for (sg in _staleRtGraphics)
			{
				if (sg != null)
					backend.Paths.destroyGraphic(sg);
			}
			_staleRtGraphics.resize(0);
		}
		_rtFrame = null;
		_rtCacheKey = null;
		if (anim != null)
		{
			try { anim.destroy(); } catch (_:Dynamic) {}
		}
		anim = null;

		// #if FLX_SOUND_SYSTEM
		// if (audio != null)
		// 	audio.destroy();
		// #end
		super.destroy();
	}

	public override function updateAnimation(elapsed:Float)
	{
		if (anim != null && anim.curInstance != null && anim.curInstance.symbol != null)
			anim.update(elapsed);
	}

	public function setButtonPack(button:String, callbacks:ClickStuff #if FLX_SOUND_SYSTEM , sound:FlxSound #end):Void
	{
		@:privateAccess
		anim.buttonMap.set(button, {Callbacks: callbacks, #if FLX_SOUND_SYSTEM Sound:  sound #end});
	}

	function set_showPivot(value:Bool)
	{
		if (value != showPivot)
		{
			showPivot = value;

			if (showPivot && _pivot == null)
			{
				_pivot = FlxGraphic.fromBitmapData(Assets.getBitmapData("flxanimate/images/pivot.png"), "__pivot").imageFrame.frame;
				_indicator = FlxGraphic.fromBitmapData(Assets.getBitmapData("flxanimate/images/indicator.png"), "__indicator").imageFrame.frame;
			}
		}

		return value;
	}

	/**
	 * Sets variables via a typedef. Something similar as having an ID class.
	 * @param Settings
	 */
	public function setTheSettings(?Settings:Settings):Void
	{
		@:privateAccess
		if (true)
		{
			antialiasing = Settings.Antialiasing;
			if (Settings.ButtonSettings != null && anim != null)
			{
				anim.buttonMap = Settings.ButtonSettings;
				if (anim.curInstance != null && anim.curInstance.symbol != null && anim.symbolType != Button)
					anim.symbolType = Button;
			}
			if (Settings.Reversed != null && anim != null && anim.curInstance != null && anim.curInstance.symbol != null)
				anim.reversed = Settings.Reversed;
			if (Settings.FrameRate != null)
				anim.framerate = (Settings.FrameRate > 0) ? anim.metadata.frameRate : Settings.FrameRate;
			if (Settings.OnComplete != null)
				anim.onComplete.add(Settings.OnComplete);
			if (Settings.ShowPivot != null)
				showPivot = Settings.ShowPivot;
			if (Settings.Antialiasing != null)
				antialiasing = Settings.Antialiasing;
			if (Settings.ScrollFactor != null)
				scrollFactor = Settings.ScrollFactor;
			if (Settings.Offset != null)
				offset = Settings.Offset;
		}
	}

	public static function fromSettings()
	{}

	function atlasSetting(Path:String)
	{
		var jsontxt:String = null;
		if (haxe.io.Path.extension(Path) == "zip")
		{
			var thing = Zip.readZip(Assets.getBytes(Path));

			for (list in Zip.unzip(thing))
			{
				if (list.fileName.indexOf("Animation.json") != -1)
				{
					jsontxt = list.data.toString();
					thing.remove(list);
					continue;
				}
			}
			@:privateAccess
			FlxAnimateFrames.zip = thing;
		}
		else
			jsontxt = openfl.Assets.getText('$Path/Animation.json');

		return jsontxt;
	}
}
