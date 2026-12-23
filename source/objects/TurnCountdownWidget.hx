package objects;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.system.FlxAssets.FlxShader;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;
import openfl.geom.ColorTransform;
import openfl.geom.Matrix;
import openfl.geom.Point;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

// Silky real-time GPU frosted glass shader (17-tap dual-ring Gaussian blur + vibrancy + sheen + hairline rim)
// Reads directly from a tiny 128x128 GPU-rendered camGame patch — works with disposeImage() textures, shaders & videos!
class TurnLensGlassShader extends FlxShader
{
	@:glFragmentSource('
		#pragma header
		uniform float uUseLive;
		uniform float uAlpha;

		void main()
		{
			vec2 uv = openfl_TextureCoordv;
			vec2 d = uv - vec2(0.5, 0.5);
			float dist = length(d);

			// 64px display disc sits inside UV radius 0.25 of the 128x128 capture texture (32px bleed margin on every side)
			float rEdge = 0.246;
			float mask = 1.0 - smoothstep(rEdge - 0.009, rEdge + 0.004, dist);
			if (mask <= 0.001)
			{
				gl_FragColor = vec4(0.0);
				return;
			}

			vec3 col;
			float glassA = 0.88;
			if (uUseLive > 0.5)
			{
				// 17-tap silky dual-ring circular Gaussian blur (~6px & ~13px creamy optical diffusion)
				vec3 sum = flixel_texture2D(bitmap, uv).rgb * 0.16;
				float r1 = 0.044;
				float r2 = 0.094;
				float w1 = 0.0625;
				float w2 = 0.0425;
				for (int i = 0; i < 8; i++)
				{
					float a1 = float(i) * 0.78539816;
					float a2 = a1 + 0.39269908;
					vec2 o1 = vec2(cos(a1), sin(a1)) * r1;
					vec2 o2 = vec2(cos(a2), sin(a2)) * r2;
					sum += flixel_texture2D(bitmap, clamp(uv + o1, 0.02, 0.98)).rgb * w1;
					sum += flixel_texture2D(bitmap, clamp(uv + o2, 0.02, 0.98)).rgb * w2;
				}
				// iOS/HyperOS vibrancy boost so real stage colors shine vividly through the glass
				float lum = dot(sum, vec3(0.2126, 0.7152, 0.0722));
				col = mix(vec3(lum), sum, 1.44) * 1.06;
				// Very delicate optical white frost (never muddy dark gray!)
				col = mix(col, vec3(1.0), 0.10);
			}
			else
			{
				// Fallback translucent frosted white glass when live GPU capture is disabled
				col = vec3(0.92, 0.95, 1.0);
				glassA = 0.24;
			}

			// Subtle vertical top-lit glass sheen + gentle bottom bounce
			float ny = clamp((uv.y - (0.5 - rEdge)) / (rEdge * 2.0), 0.0, 1.0);
			float topSheen = pow(1.0 - ny, 2.4) * 0.18;
			float botBounce = pow(ny, 3.0) * 0.06;
			col += vec3(topSheen + botBounce);

			// Crisp gradient specular rim right inside the outer edge
			float rimBand = smoothstep(rEdge - 0.015, rEdge - 0.005, dist) * (1.0 - smoothstep(rEdge - 0.002, rEdge + 0.004, dist));
			float rimAlpha = mix(0.68, 0.20, ny) * rimBand;
			col = mix(col, vec3(1.0), rimAlpha);

			float finalA = mask * max(glassA, rimAlpha * 1.2) * uAlpha;
			// Premultiplied alpha output for OpenFL/Flixel blend pipeline
			gl_FragColor = vec4(clamp(col, 0.0, 1.0) * finalA, finalA);
		}
	')
	public function new()
	{
		super();
		this.uUseLive.value = [0.0];
		this.uAlpha.value = [1.0];
	}
}

// Whisper-minimal pure optical-blur lens countdown ("C · Lente pura") for long rests before the player's next note
class TurnCountdownWidget extends FlxGroup
{
	public static inline final MIN_TRIGGER_MS:Float = 4000.0;
	static inline final HIDE_BEFORE_HIT_MS:Float = 240.0;
	static inline final RING_DISPLAY_SIZE:Int = 64;
	static inline final RING_TEX_SIZE:Int = 192; // 3x supersampled for razor-thin arcs & glyphs
	static inline final CAP_SIZE:Int = 128; // 64px lens + 32px bleed margin on every side for silky blur
	static inline final SHADOW_PAD:Int = 14;
	static inline final CAPTURE_INTERVAL_SEC:Float = 0.075; // ~13Hz zero-readback GPU copy while visible

	var shadowSpr:FlxSprite;
	var glassSpr:FlxSprite;
	var ringSpr:FlxSprite;
	var numSpr:FlxSprite;
	var ringShape:Shape;
	var _glassShader:TurnLensGlassShader;
	var _capBmp:BitmapData = null;
	var _numBmp:BitmapData = null;
	var _numScratch:BitmapData = null;
	var _numTf:TextField = null;
	var _srcCam:FlxCamera = null;
	var _hasLiveCapture:Bool = false;
	var _capFailed:Bool = false;
	var _capCooldown:Float = 0.0;
	var _wantCapture:Bool = false;

	var _noteTimes:Array<Float> = [];
	var _nextIdx:Int = 0;
	var _active:Bool = false;
	var _shown:Bool = false;
	var _spanTotalMs:Float = 4000.0;
	var _targetNoteTime:Float = 0.0;
	var _lastFrac:Float = -1.0;
	var _lastColorKey:Int = -1;
	var _lastSec:Int = -1;
	var _centerX:Float = 640.0;
	var _centerY:Float = 104.0;
	var _fitScale:Float = 1.0;
	var _tweenAlpha:Float = 0.0;
	var _tweenScale:Float = 0.68;
	var _liftOffset:Float = 8.0;
	var _tickScale:Float = 1.0;
	var _glassPulseScale:Float = 1.0;
	var _breatheT:Float = 0.0;
	var _alphaTween:FlxTween = null;
	var _tickTween:FlxTween = null;

	public function new(cam:FlxCamera)
	{
		super();

		ringShape = new Shape();

		// Whisper-soft diffused elevation shadow
		var shSz:Int = RING_DISPLAY_SIZE + SHADOW_PAD * 2;
		var shBmp = new BitmapData(shSz * 2, shSz * 2, true, 0x00000000);
		var shShape = new Shape();
		var sg = shShape.graphics;
		for (layer in 0...5)
		{
			var spread:Float = (4 - layer) * 3.4;
			var a:Float = 0.028 + layer * 0.015;
			sg.beginFill(0x060812, a);
			sg.drawCircle(shSz, shSz + 5.0, (RING_DISPLAY_SIZE * 0.5 + spread * 0.65) * 2.0);
			sg.endFill();
		}
		shBmp.draw(shShape, null, null, null, null, true);
		shadowSpr = new FlxSprite(0, 0);
		shadowSpr.loadGraphic(shBmp, false, 0, 0, true);
		try { shBmp.dispose(); } catch (_:Dynamic) {}
		shadowSpr.setGraphicSize(shSz, shSz);
		shadowSpr.updateHitbox();
		shadowSpr.origin.set(shSz, shSz);
		shadowSpr.antialiasing = true;
		shadowSpr.scrollFactor.set();
		shadowSpr.cameras = [cam];
		shadowSpr.alpha = 0;
		shadowSpr.visible = false;
		add(shadowSpr);

		// Real-time GPU frosted glass capture surface (readable=false + RectangleTexture forces OpenFL GPU __drawGL!)
		_capBmp = createGpuRenderTarget(CAP_SIZE, CAP_SIZE);
		_glassShader = new TurnLensGlassShader();
		glassSpr = new FlxSprite(0, 0);
		if (_capBmp != null)
			glassSpr.loadGraphic(_capBmp);
		else
			glassSpr.makeGraphic(CAP_SIZE, CAP_SIZE, 0x00000000, true);
		glassSpr.shader = _glassShader;
		glassSpr.origin.set(CAP_SIZE * 0.5, CAP_SIZE * 0.5);
		glassSpr.antialiasing = true;
		glassSpr.scrollFactor.set();
		glassSpr.cameras = [cam];
		glassSpr.alpha = 1.0; // alpha driven by shader uniform for exact premultiplied compositing
		glassSpr.visible = false;
		add(glassSpr);

		// Razor-thin hairline progress arc right along the outer glass rim
		ringSpr = new FlxSprite(0, 0);
		ringSpr.makeGraphic(RING_TEX_SIZE, RING_TEX_SIZE, 0x00000000, true);
		ringSpr.setGraphicSize(RING_DISPLAY_SIZE, RING_DISPLAY_SIZE);
		ringSpr.updateHitbox();
		ringSpr.origin.set(RING_TEX_SIZE * 0.5, RING_TEX_SIZE * 0.5);
		ringSpr.antialiasing = true;
		ringSpr.scrollFactor.set();
		ringSpr.cameras = [cam];
		ringSpr.alpha = 0;
		ringSpr.visible = false;
		add(ringSpr);

		// Pixel-exact centered numeral sprite (3x supersampled; inked bounding box centered to (96, 96)!)
		_numBmp = new BitmapData(RING_TEX_SIZE, RING_TEX_SIZE, true, 0x00000000);
		_numScratch = new BitmapData(RING_TEX_SIZE, RING_TEX_SIZE, true, 0x00000000);
		_numTf = new TextField();
		_numTf.selectable = false;
		var resolvedFont = resolveLoadScreenFontName();
		_numTf.embedFonts = (resolvedFont != '_sans');
		_numTf.antiAliasType = openfl.text.AntiAliasType.ADVANCED;
		_numTf.autoSize = TextFieldAutoSize.LEFT;
		_numTf.defaultTextFormat = new TextFormat(resolvedFont, 72, 0xFFFFFF, false, false, false, null, null, TextFormatAlign.LEFT);
		numSpr = new FlxSprite(0, 0);
		numSpr.loadGraphic(_numBmp);
		numSpr.setGraphicSize(RING_DISPLAY_SIZE, RING_DISPLAY_SIZE);
		numSpr.updateHitbox();
		numSpr.origin.set(RING_TEX_SIZE * 0.5, RING_TEX_SIZE * 0.5);
		numSpr.antialiasing = true;
		numSpr.scrollFactor.set();
		numSpr.cameras = [cam];
		numSpr.alpha = 0;
		numSpr.visible = false;
		add(numSpr);

		redrawRing(1.0, 0.0);
		applyVisualTransform();

		FlxG.signals.postDraw.add(onPostDrawCapture);
	}

	@:access(openfl.display.BitmapData)
	@:access(openfl.display3D.Context3D)
	static function createGpuRenderTarget(w:Int, h:Int):BitmapData
	{
		try
		{
			var ctx = (FlxG.stage != null) ? FlxG.stage.context3D : null;
			if (ctx == null) return null;
			var tex = ctx.createRectangleTexture(w, h, openfl.display3D.Context3DTextureFormat.BGRA, true);
			if (tex == null) return null;
			var bmp = new BitmapData(0, 0, true, 0);
			bmp.width = w;
			bmp.height = h;
			bmp.rect = new openfl.geom.Rectangle(0, 0, w, h);
			bmp.transparent = true;
			bmp.__textureWidth = w;
			bmp.__textureHeight = h;
			bmp.__textureContext = ctx.__context;
			bmp.__texture = tex;
			bmp.__textureVersion = 0;
			bmp.image = null;
			bmp.__surface = null;
			bmp.readable = false;
			bmp.__isValid = true;
			return bmp;
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static function resolveLoadScreenFontName():String
	{
		try
		{
			var fontPath = backend.Paths.font('loadScreen.ttf');
			if (fontPath != null && openfl.utils.Assets.exists(fontPath, openfl.utils.AssetType.FONT))
			{
				var f = openfl.utils.Assets.getFont(fontPath);
				if (f != null && f.fontName != null) return f.fontName;
			}
		}
		catch (_:Dynamic) {}
		return '_sans';
	}

	public function setSourceCamera(cam:FlxCamera):Void
	{
		_srcCam = cam;
		_hasLiveCapture = false;
		_capFailed = false;
		if (_glassShader != null) _glassShader.uUseLive.value = [0.0];
	}

	function renderCenteredNumeral(secInt:Int):Void
	{
		if (_numBmp == null || _numScratch == null || _numTf == null) return;
		var txt = Std.string(secInt);
		_numTf.text = txt;
		_numScratch.lock();
		_numScratch.fillRect(_numScratch.rect, 0x00000000);
		_numScratch.draw(_numTf, null, null, null, null, true);
		_numScratch.unlock();

		// Measure EXACT inked pixel bounds so "1", "4", "15", "99" sit dead-center with (0.0, 0.0) error!
		var bounds = _numScratch.getColorBoundsRect(0xFF000000, 0x00000000, false);
		_numBmp.lock();
		_numBmp.fillRect(_numBmp.rect, 0x00000000);
		if (bounds != null && bounds.width > 0 && bounds.height > 0)
		{
			var dx:Float = (RING_TEX_SIZE - bounds.width) * 0.5 - bounds.x;
			var dy:Float = (RING_TEX_SIZE - bounds.height) * 0.5 - bounds.y;
			// Whisper soft elevation shadow beneath the numeral (drawn first)
			var shMat = new Matrix();
			shMat.translate(dx, dy + 4.0);
			var shCt = new ColorTransform(0, 0, 0, 0.36);
			_numBmp.draw(_numScratch, shMat, shCt, null, null, true);
			// Crisp pure-white numeral on exact center
			var mat = new Matrix();
			mat.translate(dx, dy);
			_numBmp.draw(_numScratch, mat, null, null, null, true);
		}
		_numBmp.unlock();
		#if (lime && openfl)
		if (_numBmp.image != null)
		{
			_numBmp.image.dirty = true;
			_numBmp.image.version++;
		}
		#end
		if (numSpr != null) numSpr.dirty = true;
	}

	function captureLiveStagePatch():Void
	{
		#if mobile
		// Keep mobile rock-solid 60-120 FPS with clean translucent frosted fallback
		return;
		#end
		if (_capFailed || _capBmp == null || _srcCam == null || !_srcCam.exists || !_srcCam.visible) return;
		if ((backend.ClientPrefs.data != null && backend.ClientPrefs.data.lowQuality) || mobile.StorageUtil.isUltraLowRamDevice()) return;
		try
		{
			var fs = _srcCam.flashSprite;
			if (fs == null) return;
			// Flixel's camGame.flashSprite origin is camera center (width*0.5, height*0.5).
			// Translate so screen (_centerX, _centerY) lands dead-center at (64, 64) inside the 128x128 capture!
			var mat = new Matrix();
			mat.translate(_srcCam.width * 0.5 - (_centerX - CAP_SIZE * 0.5), _srcCam.height * 0.5 - (_centerY - CAP_SIZE * 0.5));
			_capBmp.draw(fs, mat, null, null, null, true);
			_hasLiveCapture = true;
			if (_glassShader != null) _glassShader.uUseLive.value = [1.0];
		}
		catch (_:Dynamic)
		{
			_capFailed = true;
			_hasLiveCapture = false;
			if (_glassShader != null) _glassShader.uUseLive.value = [0.0];
		}
	}

	function onPostDrawCapture():Void
	{
		if (!_wantCapture) return;
		_wantCapture = false;
		captureLiveStagePatch();
	}

	public function setPlayerNoteTimes(times:Array<Float>)
	{
		_noteTimes = [];
		if (times != null)
		{
			for (t in times)
				if (!Math.isNaN(t)) _noteTimes.push(t);
			_noteTimes.sort(function(a:Float, b:Float):Int return a < b ? -1 : (a > b ? 1 : 0));
		}
		_nextIdx = 0;
		_active = false;
		_shown = false;
		_lastFrac = -1.0;
		_lastColorKey = -1;
		_lastSec = -1;
		_tweenAlpha = 0.0;
		_tweenScale = 0.68;
		_liftOffset = 8.0;
		_tickScale = 1.0;
		_glassPulseScale = 1.0;
		_capCooldown = 0.0;
		_wantCapture = false;
		cancelTweens();
		if (shadowSpr != null) { shadowSpr.visible = false; shadowSpr.alpha = 0; }
		if (glassSpr != null) glassSpr.visible = false;
		if (ringSpr != null) { ringSpr.visible = false; ringSpr.alpha = 0; }
		if (numSpr != null) { numSpr.visible = false; numSpr.alpha = 0; }
	}

	public function setAnchorCenter(cx:Float, cy:Float, maxFitWidth:Float = 0.0)
	{
		_centerX = cx;
		_centerY = cy;
		if (maxFitWidth > 12.0 && maxFitWidth < RING_DISPLAY_SIZE + 10.0)
			_fitScale = FlxMath.bound((maxFitWidth - 8.0) / RING_DISPLAY_SIZE, 0.62, 1.0);
		else
			_fitScale = 1.0;
		applyVisualTransform();
	}

	function cancelTweens()
	{
		if (_alphaTween != null)
		{
			try { _alphaTween.cancel(); } catch (_:Dynamic) {}
			_alphaTween = null;
		}
		if (_tickTween != null)
		{
			try { _tickTween.cancel(); } catch (_:Dynamic) {}
			_tickTween = null;
		}
	}

	function tweenShow()
	{
		if (_shown) return;
		_shown = true;
		cancelTweens();
		_capCooldown = 0.0;
		_wantCapture = true;
		if (shadowSpr != null) shadowSpr.visible = true;
		if (glassSpr != null) glassSpr.visible = true;
		if (ringSpr != null) ringSpr.visible = true;
		if (numSpr != null) numSpr.visible = true;
		_alphaTween = FlxTween.num(0.0, 1.0, 0.32, {
			ease: FlxEase.backOut,
			onComplete: function(_) { _alphaTween = null; }
		}, function(v:Float)
		{
			var c = Math.max(0.0, Math.min(1.0, v));
			_tweenAlpha = c;
			_tweenScale = FlxMath.lerp(0.68, 1.0, Math.max(0.0, Math.min(1.12, v)));
			_liftOffset = (1.0 - c) * 8.0;
			applyVisualTransform();
		});
	}

	function tweenHide()
	{
		if (!_shown) return;
		_shown = false;
		_wantCapture = false;
		cancelTweens();
		_alphaTween = FlxTween.num(0.0, 1.0, 0.24, {
			ease: FlxEase.quadOut,
			onComplete: function(_)
			{
				_alphaTween = null;
				_tweenAlpha = 0.0;
				_tweenScale = 0.68;
				_liftOffset = 8.0;
				if (!_shown)
				{
					if (shadowSpr != null) shadowSpr.visible = false;
					if (glassSpr != null) glassSpr.visible = false;
					if (ringSpr != null) ringSpr.visible = false;
					if (numSpr != null) numSpr.visible = false;
				}
			}
		}, function(p:Float)
		{
			_tweenAlpha = Math.max(0.0, Math.min(1.0, 1.0 - p));
			_tweenScale = (p < 0.28)
				? FlxMath.lerp(1.0, 1.08, p / 0.28)
				: FlxMath.lerp(1.08, 0.72, (p - 0.28) / 0.72);
			_liftOffset = -p * 6.0;
			applyVisualTransform();
		});
	}

	function playTickPulse(isFinalSec:Bool)
	{
		if (_tickTween != null)
		{
			try { _tickTween.cancel(); } catch (_:Dynamic) {}
			_tickTween = null;
		}
		var peakTxt:Float = isFinalSec ? 1.28 : 1.18;
		var peakGlass:Float = isFinalSec ? 1.07 : 1.04;
		_tickTween = FlxTween.num(0.0, 1.0, isFinalSec ? 0.30 : 0.22, {
			ease: FlxEase.expoOut,
			onComplete: function(_)
			{
				_tickTween = null;
				_tickScale = 1.0;
				_glassPulseScale = 1.0;
				applyVisualTransform();
			}
		}, function(p:Float)
		{
			_tickScale = FlxMath.lerp(peakTxt, 1.0, p);
			_glassPulseScale = FlxMath.lerp(peakGlass, 1.0, p);
			applyVisualTransform();
		});
	}

	function applyVisualTransform()
	{
		var cy:Float = _centerY + _liftOffset;
		var lensScale:Float = _tweenScale * _glassPulseScale * _fitScale;
		var baseRingSc:Float = RING_DISPLAY_SIZE / RING_TEX_SIZE;

		if (shadowSpr != null)
		{
			var shSz:Float = RING_DISPLAY_SIZE + SHADOW_PAD * 2;
			shadowSpr.origin.set(shSz, shSz);
			shadowSpr.scale.set(0.5 * lensScale, 0.5 * lensScale);
			shadowSpr.setPosition(_centerX - shSz * 0.5, cy - shSz * 0.5);
			shadowSpr.alpha = _tweenAlpha * 0.65;
		}
		if (glassSpr != null)
		{
			glassSpr.origin.set(CAP_SIZE * 0.5, CAP_SIZE * 0.5);
			glassSpr.scale.set(lensScale, lensScale);
			glassSpr.setPosition(_centerX - CAP_SIZE * 0.5, cy - CAP_SIZE * 0.5);
			if (_glassShader != null) _glassShader.uAlpha.value = [_tweenAlpha];
		}
		if (ringSpr != null)
		{
			ringSpr.origin.set(RING_TEX_SIZE * 0.5, RING_TEX_SIZE * 0.5);
			ringSpr.scale.set(baseRingSc * lensScale, baseRingSc * lensScale);
			ringSpr.setPosition(_centerX - RING_DISPLAY_SIZE * 0.5, cy - RING_DISPLAY_SIZE * 0.5);
			ringSpr.alpha = _tweenAlpha;
		}
		if (numSpr != null)
		{
			var txtSc:Float = _tweenScale * _tickScale * _fitScale;
			numSpr.origin.set(RING_TEX_SIZE * 0.5, RING_TEX_SIZE * 0.5);
			numSpr.scale.set(baseRingSc * txtSc, baseRingSc * txtSc);
			numSpr.setPosition(_centerX - RING_DISPLAY_SIZE * 0.5, cy - RING_DISPLAY_SIZE * 0.5);
			numSpr.alpha = _tweenAlpha;
		}
	}

	static inline function blendHex(c0:Int, c1:Int, t:Float):Int
	{
		var r0 = (c0 >> 16) & 0xFF; var g0 = (c0 >> 8) & 0xFF; var b0 = c0 & 0xFF;
		var r1 = (c1 >> 16) & 0xFF; var g1 = (c1 >> 8) & 0xFF; var b1 = c1 & 0xFF;
		var r = Std.int(r0 + (r1 - r0) * t);
		var g = Std.int(g0 + (g1 - g0) * t);
		var b = Std.int(b0 + (b1 - b0) * t);
		return (r << 16) | (g << 8) | b;
	}

	function redrawRing(fraction:Float, mintBlend:Float)
	{
		if (ringSpr == null || ringSpr.pixels == null || ringShape == null) return;
		var f = Math.max(0.0, Math.min(1.0, fraction));
		var cKey = Std.int(Math.round(mintBlend * 24.0));
		if (_lastFrac >= 0.0 && Math.abs(f - _lastFrac) < 0.0012 && cKey == _lastColorKey) return;
		_lastFrac = f;
		_lastColorKey = cKey;

		var bmp = ringSpr.pixels;
		bmp.lock();
		bmp.fillRect(bmp.rect, 0x00000000);

		var g = ringShape.graphics;
		g.clear();
		var cx:Float = RING_TEX_SIZE * 0.5;
		var cy:Float = RING_TEX_SIZE * 0.5;
		var radius:Float = RING_TEX_SIZE * 0.456;

		// Whisper-thin full track ring
		g.lineStyle(3.0, 0xFFFFFF, 0.22);
		g.drawCircle(cx, cy, radius);

		if (f > 0.004)
		{
			var totalRad:Float = Math.PI * 2.0 * f;
			var endRad:Float = -Math.PI * 0.5;
			var startRad:Float = endRad - totalRad;
			var segs:Int = Std.int(Math.max(16, Math.ceil(90 * f)));
			var arcCol:Int = blendHex(0xFFFFFF, 0x86F8BC, Math.max(0.0, Math.min(1.0, mintBlend)));

			g.lineStyle(6.0, arcCol, 0.96, false, LineScaleMode.NORMAL, CapsStyle.ROUND);
			g.moveTo(cx + Math.cos(startRad) * radius, cy + Math.sin(startRad) * radius);
			for (i in 1...segs + 1)
			{
				var a:Float = startRad + totalRad * (i / segs);
				g.lineTo(cx + Math.cos(a) * radius, cy + Math.sin(a) * radius);
			}
		}

		bmp.draw(ringShape, null, null, null, null, true);
		bmp.unlock();
		#if (lime && openfl)
		if (bmp.image != null)
		{
			bmp.image.dirty = true;
			bmp.image.version++;
		}
		#end
		ringSpr.dirty = true;
	}

	public function updateCountdown(songPosMs:Float, playbackRate:Float = 1.0, songStarted:Bool = true)
	{
		if (_noteTimes == null || _noteTimes.length == 0 || !songStarted)
		{
			if (_shown) tweenHide();
			_active = false;
			return;
		}
		var rate:Float = (playbackRate > 0.05 && !Math.isNaN(playbackRate)) ? playbackRate : 1.0;

		if (_nextIdx > 0 && _nextIdx <= _noteTimes.length && _noteTimes[_nextIdx - 1] > songPosMs + 250.0)
		{
			_nextIdx = 0;
			_active = false;
		}

		while (_nextIdx < _noteTimes.length && _noteTimes[_nextIdx] <= songPosMs + HIDE_BEFORE_HIT_MS)
			_nextIdx++;

		if (_nextIdx >= _noteTimes.length)
		{
			if (_shown) tweenHide();
			_active = false;
			return;
		}

		var nextNoteMs:Float = _noteTimes[_nextIdx];
		var remRealMs:Float = (nextNoteMs - songPosMs) / rate;

		if (!_active)
		{
			if (remRealMs >= MIN_TRIGGER_MS)
			{
				_active = true;
				_targetNoteTime = nextNoteMs;
				_spanTotalMs = remRealMs;
				_lastFrac = -1.0;
				_lastColorKey = -1;
				_lastSec = -1;
				_breatheT = 0.0;
				tweenShow();
			}
		}
		else
		{
			if (nextNoteMs != _targetNoteTime || remRealMs <= HIDE_BEFORE_HIT_MS)
			{
				_active = false;
				tweenHide();
				return;
			}
		}

		if (_active)
		{
			var dt:Float = Math.min(0.05, Math.max(0.0, FlxG.elapsed));
			_breatheT += dt;
			// Schedule ~13Hz zero-readback GPU capture of camGame (runs in postDraw with fresh canvas!)
			_capCooldown -= dt;
			if (_capCooldown <= 0.0)
			{
				_capCooldown = CAPTURE_INTERVAL_SEC;
				_wantCapture = true;
			}

			var frac:Float = (_spanTotalMs > 1.0) ? (remRealMs / _spanTotalMs) : 0.0;
			var mintBlend:Float = (remRealMs < 2000.0) ? FlxMath.bound((2000.0 - remRealMs) / 1400.0, 0.0, 1.0) : 0.0;
			redrawRing(frac, mintBlend);

			var secInt:Int = Std.int(Math.max(1, Math.ceil(remRealMs / 1000.0)));
			if (secInt != _lastSec)
			{
				var firstTick:Bool = (_lastSec == -1);
				_lastSec = secInt;
				renderCenteredNumeral(secInt);
				if (!firstTick)
					playTickPulse(secInt == 1);
				else
					applyVisualTransform();
			}
			else if (_tickTween == null && _alphaTween == null)
			{
				var breathAmp:Float = (secInt == 1) ? 0.025 : 0.010;
				_glassPulseScale = 1.0 + Math.sin(_breatheT * (secInt == 1 ? 7.0 : 3.0)) * breathAmp;
				applyVisualTransform();
			}
		}
	}

	override public function destroy()
	{
		try { FlxG.signals.postDraw.remove(onPostDrawCapture); } catch (_:Dynamic) {}
		cancelTweens();
		_srcCam = null;
		_glassShader = null;
		_numTf = null;
		ringShape = null;
		if (_capBmp != null) { try { _capBmp.dispose(); } catch (_:Dynamic) {} _capBmp = null; }
		if (_numBmp != null) { try { _numBmp.dispose(); } catch (_:Dynamic) {} _numBmp = null; }
		if (_numScratch != null) { try { _numScratch.dispose(); } catch (_:Dynamic) {} _numScratch = null; }
		super.destroy();
	}
}
