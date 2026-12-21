package flxanimate.display;

import openfl.utils.ByteArray;
import flxanimate.filters.MaskShader;
import openfl.filters.ShaderFilter;
import flixel.FlxCamera;
import openfl.display.BlendMode;
import openfl.display3D.Context3DClearMask;
import openfl.display3D.Context3D;
import flixel.math.FlxPoint;
import lime.graphics.cairo.Cairo;
import openfl.display.DisplayObjectRenderer;
import openfl.filters.BlurFilter;
import openfl.display.Graphics;
import flixel.FlxG;
import openfl.display.OpenGLRenderer;
import openfl.geom.Rectangle;
import openfl.display.BitmapData;
import openfl.filters.BitmapFilter;
import openfl.geom.Matrix;
import openfl.geom.ColorTransform;
import openfl.geom.Point;

import openfl.display._internal.Context3DGraphics;
#if (js && html5)
import openfl.display.CanvasRenderer;
import openfl.display._internal.CanvasGraphics as GfxRenderer;
import lime._internal.graphics.ImageCanvasUtil;
#else
import openfl.display.CairoRenderer;
import openfl.display._internal.CairoGraphics as GfxRenderer;
#end

/**
 * Uli Engine optimization shadow for `flxanimate.display.FlxAnimateFilterRenderer`.
 *
 * Upstream `FlxAnimate` allocates `new FlxAnimateFilterRenderer()` in every sprite's field
 * initializer, which eagerly constructs a brand-new `OpenGLRenderer`, `DisplayObjectShader`,
 * `GraphicsShader`, and `MaskShader` (running OpenFL `Shader.__processGLData` / PCRE `new EReg`
 * multiple times per sprite!). Because Codename's `Note extends FunkinSprite extends FlxAnimate`,
 * dense charts (e.g. 14,000+ notes) allocated 14,000+ OpenGLRenderers, 42,000+ Shaders, and
 * 84,000+ native PCRE `malloc()` buffers inside `StrumLine.generate()`, causing multi-second
 * stalls and native `SIGABRT` heap aborts on mobile!
 *
 * All filter rendering calls are synchronous on the main GL thread with zero persistent
 * per-sprite state, so we lazily share a single renderer + maskShader across all instances
 * (allocated ONCE on first actual filter use, and auto-recreated if `context3D` changes).
 */
@:access(openfl.display.OpenGLRenderer)
@:access(openfl.filters.BitmapFilter)
@:access(openfl.geom.Rectangle)
@:access(openfl.display.Stage)
@:access(openfl.display.Graphics)
@:access(openfl.display.Shader)
@:access(openfl.display.BitmapData)
@:access(openfl.geom.ColorTransform)
@:access(openfl.display.DisplayObject)
@:access(openfl.display3D.Context3D)
@:access(openfl.display.CanvasRenderer)
@:access(openfl.display.CairoRenderer)
class FlxAnimateFilterRenderer
{
	static var _sharedContext:Context3D = null;
	static var _sharedRenderer:OpenGLRenderer = null;
	static var _sharedMaskShader:flxanimate.filters.MaskShader = null;
	static var _sharedMaskFilter:ShaderFilter = null;

	var renderer:OpenGLRenderer;
	var context:Context3D;
	@:privateAccess
	var maskShader:flxanimate.filters.MaskShader;
	var maskFilter:ShaderFilter;

	public function new()
	{
		// Zero-allocation constructor: defer shared GL renderer & shader creation until
		// a TextureAtlas actually invokes applyFilter() or graphicstoBitmapData().
	}

	function _ensureShared():Bool
	{
		var curCtx:Context3D = (FlxG.game != null && FlxG.game.stage != null) ? FlxG.game.stage.context3D : null;
		if (curCtx == null) return false;

		if (_sharedRenderer == null || _sharedContext != curCtx)
		{
			_sharedContext = curCtx;
			_sharedRenderer = new OpenGLRenderer(curCtx);
			_sharedRenderer.__worldTransform = new Matrix();
			_sharedRenderer.__worldColorTransform = new ColorTransform();
			_sharedMaskShader = new MaskShader();
			_sharedMaskFilter = new ShaderFilter(_sharedMaskShader);
		}
		renderer = _sharedRenderer;
		context = _sharedContext;
		maskShader = _sharedMaskShader;
		maskFilter = _sharedMaskFilter;
		return renderer != null;
	}

	@:noCompletion function setRenderer(renderer:DisplayObjectRenderer, rect:Rectangle)
	{
		@:privateAccess
		if (true)
		{
			var displayObject = FlxG.game;
			var pixelRatio = FlxG.game.stage.__renderer.__pixelRatio;

			var offsetX = rect.x > 0 ? Math.ceil(rect.x) : Math.floor(rect.x);
			var offsetY = rect.y > 0 ? Math.ceil(rect.y) : Math.floor(rect.y);
			if (renderer.__worldTransform == null)
			{
				renderer.__worldTransform = new Matrix();
				renderer.__worldColorTransform = new ColorTransform();
			}
			if (displayObject.__cacheBitmapColorTransform == null) displayObject.__cacheBitmapColorTransform = new ColorTransform();

			renderer.__stage = displayObject.stage;

			renderer.__allowSmoothing = true;
			renderer.__setBlendMode(NORMAL);
			renderer.__worldAlpha = 1 / displayObject.__worldAlpha;

			renderer.__worldTransform.identity();
			renderer.__worldTransform.invert();
			renderer.__worldTransform.tx -= offsetX;
			renderer.__worldTransform.ty -= offsetY;

			renderer.__pixelRatio = pixelRatio;
		}
	}

	public function applyFilter(bmp:BitmapData, target:BitmapData, target1:BitmapData, target2:BitmapData, filters:Array<BitmapFilter>, rect:Rectangle, ?mask:BitmapData, ?maskPos:FlxPoint, ?maskScale:FlxPoint)
	{
		if (!_ensureShared()) return;

		if (mask != null)
		{
			maskShader.relativePos.value[0] = (maskPos != null) ? maskPos.x : 0.0;
			maskShader.relativePos.value[1] = (maskPos != null) ? maskPos.y : 0.0;
			maskShader.relativeScale.value[0] = (maskScale != null) ? maskScale.x : 1.0;
			maskShader.relativeScale.value[1] = (maskScale != null) ? maskScale.y : 1.0;
			maskShader.mainPalette.input = mask;
			maskFilter.invalidate();
			if (filters == null)
				filters = [maskFilter];
			else
				filters.push(maskFilter);
		}
		var cacheRTT = renderer.__context3D.__state.renderToTexture;
		var cacheRTTDepthStencil = renderer.__context3D.__state.renderToTextureDepthStencil;
		var cacheRTTAntiAlias = renderer.__context3D.__state.renderToTextureAntiAlias;
		var cacheRTTSurfaceSelector = renderer.__context3D.__state.renderToTextureSurfaceSelector;
		var context = renderer.__context3D;

		renderer.__setBlendMode(NORMAL);
		renderer.__worldAlpha = 1;

		renderer.__worldTransform.identity();
		renderer.__worldColorTransform.__identity();

		var bitmap:BitmapData = target;
		var bitmap2 = target1;
		var bitmap3 = target2;

		bmp.__renderTransform.translate(Math.abs(rect.x), Math.abs(rect.y));
		renderer.__setRenderTarget(bitmap);
		context.setRenderToTexture(bitmap.getTexture(context));
		context.clear(0, 0, 0, 0, 0, 0, Context3DClearMask.COLOR);
		renderer.__renderFilterPass(bmp, renderer.__defaultDisplayShader, true);
		bmp.__renderTransform.identity();

		if (filters != null)
		{
			for (filter in filters)
			{
				if (filter.__preserveObject)
				{
					renderer.__setRenderTarget(bitmap3);
					context.setRenderToTexture(bitmap3.getTexture(context));
					context.clear(0, 0, 0, 0, 0, 0, Context3DClearMask.COLOR);
					renderer.__renderFilterPass(bitmap, renderer.__defaultDisplayShader, filter.__smooth);
				}

				for (i in 0...filter.__numShaderPasses)
				{
					renderer.__setBlendMode(filter.__shaderBlendMode);
					renderer.__setRenderTarget(bitmap2);
					context.setRenderToTexture(bitmap2.getTexture(context));
					context.clear(0, 0, 0, 0, 0, 0, Context3DClearMask.COLOR);
					renderer.__renderFilterPass(bitmap, filter.__initShader(renderer, i, (filter.__preserveObject) ? bitmap3 : null), filter.__smooth);

					renderer.__setRenderTarget(bitmap);
					context.setRenderToTexture(bitmap.getTexture(context));
					context.clear(0, 0, 0, 0, 0, 0, Context3DClearMask.COLOR);
					renderer.__renderFilterPass(bitmap2, renderer.__defaultDisplayShader, filter.__smooth);
				}

				filter.__renderDirty = false;
			}

			if (mask != null)
				filters.pop();
		}

		var gl = renderer.__gl;
		var renderBuffer = bitmap.getTexture(context);
		if (bitmap.image != null && bitmap.image.data != null)
		{
			@:privateAccess
			gl.readPixels(0, 0, bitmap.width, bitmap.height, renderBuffer.__format, gl.UNSIGNED_BYTE, bitmap.image.data);
			bitmap.image.version = 0;
			@:privateAccess
			bitmap.__textureVersion = -1;
		}

		if (mask != null && maskShader != null && maskShader.mainPalette != null)
			maskShader.mainPalette.input = null;

		if (cacheRTT != null)
			context.setRenderToTexture(cacheRTT, cacheRTTDepthStencil, cacheRTTAntiAlias, cacheRTTSurfaceSelector);
		else
			context.setRenderToBackBuffer();
	}

	public function applyBlend(blend:BlendMode, bitmap:BitmapData)
	{
		bitmap.__update(false, true);
		var bmp = new BitmapData(bitmap.width, bitmap.height, 0);

		#if (js && html5)
		ImageCanvasUtil.convertToCanvas(bmp.image);
		@:privateAccess
		var renderer = new CanvasRenderer(bmp.image.buffer.__srcContext);
		#else
		var renderer = new CairoRenderer(new Cairo(bmp.getSurface()));
		#end

		var m = new Matrix();
		var c = new ColorTransform();
		renderer.__allowSmoothing = true;
		renderer.__overrideBlendMode = blend;
		renderer.__worldTransform = m;
		renderer.__worldAlpha = 1;
		renderer.__worldColorTransform = c;

		renderer.__setBlendMode(blend);
		#if (js && html5)
		bmp.__drawCanvas(bitmap, renderer);
		#else
		bmp.__drawCairo(bitmap, renderer);
		#end

		return bitmap;
	}

	public function graphicstoBitmapData(gfx:Graphics, ?target:BitmapData = null)
	{
		if (gfx.__bounds == null) return null;
		if (!_ensureShared()) return target;

		var cacheRTT = renderer.__context3D.__state.renderToTexture;
		var cacheRTTDepthStencil = renderer.__context3D.__state.renderToTextureDepthStencil;
		var cacheRTTAntiAlias = renderer.__context3D.__state.renderToTextureAntiAlias;
		var cacheRTTSurfaceSelector = renderer.__context3D.__state.renderToTextureSurfaceSelector;

		var bounds = gfx.__owner.getBounds(null);

		var bmp = (target == null) ? new BitmapData(Math.ceil(bounds.width), Math.ceil(bounds.height), true, 0) : target;

		@:privateAccess
		if (FlxG.game != null && FlxG.game.stage != null)
		{
			renderer.__stage = FlxG.game.stage;
			if (FlxG.game.stage.__renderer != null)
				renderer.__pixelRatio = FlxG.game.stage.__renderer.__pixelRatio;
		}
		renderer.__allowSmoothing = true;
		renderer.__setBlendMode(NORMAL);
		renderer.__worldAlpha = 1;
		if (renderer.__worldColorTransform == null)
			renderer.__worldColorTransform = new ColorTransform();
		else
			renderer.__worldColorTransform.__identity();
		if (renderer.__worldTransform == null)
			renderer.__worldTransform = new Matrix();
		renderer.__worldTransform.identity();
		renderer.__worldTransform.translate(-bounds.x, -bounds.y);

		var context = renderer.__context3D;

		renderer.__setRenderTarget(bmp);
		context.setRenderToTexture(bmp.getTexture(context));
		if (target != null)
			context.clear(0, 0, 0, 0, 0, 0, Context3DClearMask.COLOR);

		Context3DGraphics.render(gfx, renderer);

		renderer.__worldTransform.identity();

		var gl = renderer.__gl;
		var renderBuffer = bmp.getTexture(context);

		@:privateAccess
		gl.readPixels(0, 0, Math.round(bmp.width), Math.round(bmp.height), renderBuffer.__format, gl.UNSIGNED_BYTE, bmp.image.data);

		if (cacheRTT != null)
		{
			renderer.__context3D.setRenderToTexture(cacheRTT, cacheRTTDepthStencil, cacheRTTAntiAlias, cacheRTTSurfaceSelector);
		}
		else
		{
			renderer.__context3D.setRenderToBackBuffer();
		}

		return bmp;
	}
}
