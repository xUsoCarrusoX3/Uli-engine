package objects;

import flixel.addons.display.FlxPieDial;

#if (hxvlc || VIDEOS_ALLOWED)
import hxvlc.flixel.FlxVideoSprite;
#end

class VideoSprite extends FlxSpriteGroup {
	#if VIDEOS_ALLOWED
	public var finishCallback:Void->Void = null;
	public var onSkip:Void->Void = null;

	final _timeToSkip:Float = 1;
	public var holdingTime:Float = 0;
	public var videoSprite:FlxVideoSprite;
	public var skipSprite:FlxPieDial;
	public var cover:FlxSprite;
	public var ambientBackdrop:FlxSprite;
	var _ambientShader:shaders.AmbientGlassShader;
	var _ambientGraphic:flixel.graphics.FlxGraphic = null;
	var _vidW:Int = 0;
	var _vidH:Int = 0;
	var _origVidW:Int = 0;
	var _origVidH:Int = 0;
	var _lastCamW:Float = -1;
	var _lastCamH:Float = -1;
	var _lastVideoRate:Float = -1;
	var _shouldLoop:Bool = false;
	var _loadFailed:Bool = false;
	public var canSkip(default, set):Bool = false;

	private var videoName:String;

	public var waiting:Bool = false;

	public function new(videoName:String, isWaiting:Bool, canSkip:Bool = false, shouldLoop:Dynamic = false) {
		super();

		this.videoName = videoName;
		this._shouldLoop = (shouldLoop == true);
		scrollFactor.set();
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];

		waiting = isWaiting;
		if(!waiting)
		{
			cover = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
			cover.origin.set(0, 0);
			cover.scale.set(FlxG.width + 100, FlxG.height + 100);
			cover.centerOrigin();
			cover.updateHitbox();
			cover.screenCenter();
			cover.scrollFactor.set();
			add(cover);
		}

		// Live Ambient Glass backdrop behind 16:9 videos on ultrawide fullscreen cameras
		if (backend.WidescreenUtil.isWide())
		{
			if (cover == null)
			{
				cover = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
				cover.origin.set(0, 0);
				cover.scale.set(FlxG.width + 100, FlxG.height + 100);
				cover.centerOrigin();
				cover.updateHitbox();
				cover.screenCenter();
				cover.scrollFactor.set();
				add(cover);
			}
			ambientBackdrop = new FlxSprite();
			ambientBackdrop.scrollFactor.set();
			ambientBackdrop.antialiasing = true;
			ambientBackdrop.visible = false;
			_ambientShader = new shaders.AmbientGlassShader();
			ambientBackdrop.shader = _ambientShader;
			add(ambientBackdrop);
		}

		// initialize sprites
		videoSprite = new FlxVideoSprite();
		videoSprite.antialiasing = ClientPrefs.data.antialiasing;
		add(videoSprite);
		if(canSkip) this.canSkip = true;

		// callbacks
		if(!this._shouldLoop)
		{
			videoSprite.bitmap.onEndReached.add(finishVideo);
			videoSprite.bitmap.onEncounteredError.add(function(_:String) finishVideo());
		}
		videoSprite.bitmap.onPlaying.add(function()
		{
			if (!alreadyDestroyed && videoSprite != null && videoSprite.bitmap != null && states.PlayState.instance != null)
			{
				var pr:Float = states.PlayState.instance.playbackRate;
				if (!Math.isNaN(pr) && pr > 0.0)
				{
					var clamped = Math.max(0.25, Math.min(4.0, pr));
					_lastVideoRate = clamped;
					try { videoSprite.bitmap.rate = clamped; } catch (_:Dynamic) {}
				}
			}
		});

		videoSprite.bitmap.onFormatSetup.add(function()
		{
			#if (hxvlc || VIDEOS_ALLOWED)
			if (videoSprite.bitmap != null && videoSprite.bitmap.bitmapData != null)
			{
				_vidW = videoSprite.bitmap.bitmapData.width;
				_vidH = videoSprite.bitmap.bitmapData.height;
			}
			#end
			fitVideoToCamera();
		});

		// load optional.vdim sidecar to preserve exact 1:1 visual aspect/size
		var sidecar = backend.optimizer.OnlineVideoOptimizer.readSidecarDimensions(videoName);
		if (sidecar != null)
		{
			_origVidW = sidecar.w;
			_origVidH = sidecar.h;
		}

		// start video and adjust resolution to screen size
		_loadFailed = !videoSprite.load(videoName, this._shouldLoop ? ['input-repeat=65545'] : null);
	}

	override function set_cameras(Value:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var res = super.set_cameras(Value);
		if (videoSprite != null)
			fitVideoToCamera();
		return res;
	}

	function fitVideoToCamera()
	{
		if (videoSprite == null)
			return;
		var primaryCam = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0] : FlxG.camera;
		var camW:Float = backend.WidescreenUtil.getCameraWidth(primaryCam);
		var camH:Float = backend.WidescreenUtil.getCameraHeight(primaryCam);
		_lastCamW = camW;
		_lastCamH = camH;

		var wd:Float = (_vidW > 0) ? _vidW : (videoSprite.frameWidth > 0 ? videoSprite.frameWidth : camW);
		var hg:Float = (_vidH > 0) ? _vidH : (videoSprite.frameHeight > 0 ? videoSprite.frameHeight : camH);
		var targetW:Float = (_origVidW > 0 && _origVidH > 0) ? _origVidW : wd;
		var targetH:Float = (_origVidW > 0 && _origVidH > 0) ? _origVidH : hg;

		// fit inside target camera without top/bottom cropping or aspect distortion
		var containScale = Math.min(camW / targetW, camH / targetH);
		var drawW:Float = targetW * containScale;
		var drawH:Float = targetH * containScale;
		if (videoSprite.frameWidth > 0 && videoSprite.frameHeight > 0)
		{
			videoSprite.scale.set(drawW / videoSprite.frameWidth, drawH / videoSprite.frameHeight);
			videoSprite.updateHitbox();
		}
		else
		{
			videoSprite.setGraphicSize(Std.int(camW));
			videoSprite.updateHitbox();
		}
		videoSprite.setPosition((camW - videoSprite.width) * 0.5, (camH - videoSprite.height) * 0.5);

		// show internal ambient glass only when on a fullscreen-width camera wider than the video
		var onFullWidthCam = camW > backend.WidescreenUtil.BASE_WIDTH + 10;
		var isNarrowerThanCam = (camW / Math.max(1.0, camH)) > (targetW / Math.max(1.0, targetH)) + 0.015;
		if (cover != null)
		{
			cover.visible = onFullWidthCam || !waiting;
			if (cover.visible)
			{
				cover.scale.set(camW + 4, camH + 4);
				cover.centerOrigin();
				cover.updateHitbox();
				cover.setPosition(-2, -2);
			}
		}

		if (ambientBackdrop != null)
		{
			var showAmb:Bool = onFullWidthCam && isNarrowerThanCam && videoSprite.graphic != null && videoSprite.graphic.width > 0;
			ambientBackdrop.visible = showAmb;
			if (showAmb)
			{
				if (_ambientGraphic != videoSprite.graphic)
				{
					ambientBackdrop.loadGraphic(videoSprite.graphic);
					ambientBackdrop.shader = _ambientShader;
					_ambientGraphic = videoSprite.graphic;
				}
				var coverScale = Math.max(camW / ambientBackdrop.frameWidth, camH / ambientBackdrop.frameHeight) * 1.05;
				ambientBackdrop.scale.set(coverScale, coverScale);
				ambientBackdrop.centerOrigin();
				ambientBackdrop.updateHitbox();
				ambientBackdrop.setPosition((camW - ambientBackdrop.width) * 0.5, (camH - ambientBackdrop.height) * 0.5);
				backend.WidescreenUtil.applyCoverShaderParams(_ambientShader, camW, camH, 0.0, 1.0, 0.058, 1.46, 0.62);
			}
		}
	}

	var alreadyDestroyed:Bool = false;
	override function destroy()
	{
		if(alreadyDestroyed)
			return;
		alreadyDestroyed = true;

		trace('Video destroyed');
		finishCallback = null;
		onSkip = null;

		if (ambientBackdrop != null)
		{
			try
			{
				ambientBackdrop.shader = null;
				ambientBackdrop.graphic = null;
				remove(ambientBackdrop, true);
				ambientBackdrop.destroy();
			}
			catch (_:Dynamic) {}
			ambientBackdrop = null;
		}
		_ambientGraphic = null;
		_ambientShader = null;

		if (videoSprite != null)
		{
			try { videoSprite.stop(); } catch (_:Dynamic) {}
			try
			{
				remove(videoSprite, true);
				videoSprite.destroy();
			}
			catch (_:Dynamic) {}
			videoSprite = null;
		}

		if(cover != null)
		{
			try
			{
				remove(cover, true);
				cover.destroy();
			}
			catch (_:Dynamic) {}
			cover = null;
		}
		skipSprite = null;

		if(FlxG.state != null)
		{
			if(FlxG.state.members.contains(this))
				FlxG.state.remove(this);

			if(FlxG.state.subState != null && FlxG.state.subState.members.contains(this))
				FlxG.state.subState.remove(this);
		}
		super.destroy();
	}
	function finishVideo()
	{
		if (!alreadyDestroyed)
		{
			if(finishCallback != null)
				finishCallback();
			
			destroy();
		}
	}

	override function update(elapsed:Float)
	{
		if (!alreadyDestroyed && videoSprite != null && videoSprite.bitmap != null && states.PlayState.instance != null)
		{
			var pr:Float = states.PlayState.instance.playbackRate;
			if (!Math.isNaN(pr) && pr > 0.0)
			{
				var clamped = Math.max(0.25, Math.min(4.0, pr));
				if (_lastVideoRate < 0 || Math.abs(_lastVideoRate - clamped) > 0.005)
				{
					_lastVideoRate = clamped;
					try { videoSprite.bitmap.rate = clamped; } catch (_:Dynamic) {}
				}
			}
		}
		var primaryCam = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0] : FlxG.camera;
		var curCamW:Float = backend.WidescreenUtil.getCameraWidth(primaryCam);
		var curCamH:Float = backend.WidescreenUtil.getCameraHeight(primaryCam);
		if (curCamW != _lastCamW || curCamH != _lastCamH || (ambientBackdrop != null && videoSprite != null && _ambientGraphic != videoSprite.graphic && videoSprite.graphic != null))
			fitVideoToCamera();

		if(canSkip)
		{
			if(Controls.instance.pressed('accept') #if mobile || isTouchHoldSkipPressed() #end)
			{
				holdingTime = Math.max(0, Math.min(_timeToSkip, holdingTime + elapsed));
			}
			else if (holdingTime > 0)
			{
				holdingTime = Math.max(0, FlxMath.lerp(holdingTime, -0.1, FlxMath.bound(elapsed * 3, 0, 1)));
			}
			updateSkipAlpha();

			if(holdingTime >= _timeToSkip)
			{
				if(onSkip != null) onSkip();
				finishCallback = null;
				videoSprite.bitmap.onEndReached.dispatch();
				trace('Skipped video');
				return;
			}
		}
		super.update(elapsed);
	}

	#if mobile
	function isTouchHoldSkipPressed():Bool
	{
		if (waiting) return false;
		var ps = states.PlayState.instance;
		if (ps != null && (ps.paused || (!ps.inCutscene && @:privateAccess ps.startedCountdown && !ps.endingSong))) return false;
		if (FlxG.state != null && FlxG.state.subState != null) return false;
		if (FlxG.touches != null && FlxG.touches.list != null)
		{
			for (t in FlxG.touches.list)
				if (t != null && t.pressed) return true;
		}
		return FlxG.mouse != null && FlxG.mouse.pressed;
	}
	#end

	function set_canSkip(newValue:Bool)
	{
		canSkip = newValue;
		if(canSkip)
		{
			if(skipSprite == null)
			{
				skipSprite = new FlxPieDial(0, 0, 40, FlxColor.WHITE, 40, true, 24);
				skipSprite.replaceColor(FlxColor.BLACK, FlxColor.TRANSPARENT);
				skipSprite.x = FlxG.width - (skipSprite.width + 80);
				skipSprite.y = FlxG.height - (skipSprite.height + 72);
				skipSprite.amount = 0;
				add(skipSprite);
			}
		}
		else if(skipSprite != null)
		{
			remove(skipSprite);
			skipSprite.destroy();
			skipSprite = null;
		}
		return canSkip;
	}

	function updateSkipAlpha()
	{
		if(skipSprite == null) return;

		skipSprite.amount = Math.min(1, Math.max(0, (holdingTime / _timeToSkip) * 1.025));
		skipSprite.alpha = FlxMath.remapToRange(skipSprite.amount, 0.025, 1, 0, 1);
	}

	public function skipCutsceneNow()
	{
		if (alreadyDestroyed) return;
		var cb:Void->Void = (onSkip != null) ? onSkip : finishCallback;
		onSkip = null;
		finishCallback = null;
		try { videoSprite?.stop(); } catch (_:Dynamic) {}
		destroy();
		if (cb != null) cb();
	}

	public function play()
	{
		if (_loadFailed)
		{
			if (!this._shouldLoop) finishVideo();
			return;
		}
		var ok:Bool = (videoSprite != null) ? videoSprite.play() : false;
		if (!ok && !this._shouldLoop)
			finishVideo();
	}
	public function resume()
	{
		holdingTime = 0;
		updateSkipAlpha();
		videoSprite?.resume();
	}
	public function pause() videoSprite?.pause();
	#else
	public function skipCutsceneNow() {}
	public function resume() {}
	public function pause() {}
	#end
}