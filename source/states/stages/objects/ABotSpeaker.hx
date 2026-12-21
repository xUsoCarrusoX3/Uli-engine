package states.stages.objects;

#if funkin.vis
import funkin.vis.dsp.SpectralAnalyzer;
#end

class ABotSpeaker extends FlxSpriteGroup
{
	final VIZ_MAX = 7; //ranges from viz1 to viz7
	final VIZ_POS_X:Array<Float> = [0, 59, 56, 66, 54, 52, 51];
	final VIZ_POS_Y:Array<Float> = [0, -8, -3.5, -0.4, 0.5, 4.7, 7];

	public var isPixel:Bool = false;
	public var bg:FlxSprite;
	public var vizSprites:Array<FlxSprite> = [];
	public var eyeBg:FlxSprite;
	public var eyes:FlxAnimate;
	public var speaker:FlxAnimate;
	public var darkSpeaker:FlxAnimate;
	public var isDarkMode:Bool = false;
	public var darkOwner:objects.Character = null;
	var _darkAmount:Float = 0.0;
	var _darkVizShader:shaders.AdjustColorShader = null;
	var _darkBodyFallbackShader:shaders.AdjustColorShader = null;
	public var pxHead:FlxSprite;
	public var pxSpeaker:FlxSprite;
	public var pxBack:FlxSprite;
	public var pxBody:FlxSprite;
	var pxDanced:Bool = false;
	var _lastPxSpeakerFrame:flixel.graphics.frames.FlxFrame = null;

	#if funkin.vis
	var analyzer:SpectralAnalyzer;
	#end
	var volumes:Array<Float> = [];

	public var snd(default, set):FlxSound;
	function set_snd(changed:FlxSound)
	{
		snd = changed;
		#if funkin.vis
		initAnalyzer();
		#end
		return snd;
	}

	public function new(x:Float = 0, y:Float = 0, isPixel:Bool = false)
	{
		super(x, y);
		this.isPixel = isPixel;

		if (isPixel)
		{
			pxHead = new FlxSprite(-140, 99.5);
			pxHead.frames = Paths.getSparrowAtlas('characters/abotPixel/abotHead');
			if (pxHead.frames != null)
			{
				pxHead.animation.addByPrefix('toleft', 'toleft0', 24, false);
				pxHead.animation.addByPrefix('toright', 'toright0', 24, false);
				pxHead.animation.play('toright', true);
				if (pxHead.animation.curAnim != null) pxHead.animation.curAnim.finish();
			}
			pxHead.scale.set(6, 6);
			pxHead.updateHitbox();
			pxHead.antialiasing = false;
			add(pxHead);

			pxSpeaker = new FlxSprite(-138, 21.5);
			pxSpeaker.frames = Paths.getSparrowAtlas('characters/abotPixel/aBotPixelSpeaker');
			if (pxSpeaker.frames != null)
			{
				pxSpeaker.animation.addByPrefix('danceLeft', 'danceLeft', 24, false);
				pxSpeaker.animation.play('danceLeft', true);
				if (pxSpeaker.animation.curAnim != null) pxSpeaker.animation.curAnim.finish();
			}
			pxSpeaker.scale.set(6, 6);
			pxSpeaker.updateHitbox();
			pxSpeaker.antialiasing = false;
			add(pxSpeaker);

			pxBack = new FlxSprite(13.8, 20).loadGraphic(Paths.image('characters/abotPixel/aBotPixelBack'));
			pxBack.scale.set(6.1, 6);
			pxBack.updateHitbox();
			pxBack.antialiasing = false;
			add(pxBack);

			var pxStepsX:Array<Float> = [0, 42, 48, 54, 60, 36, 42];
			var pxStepsY:Array<Float> = [0, -12, -6, 0, 0, 6, 12];
			var sumX:Float = 0;
			var sumY:Float = 0;
			var pxVizFrames = Paths.getSparrowAtlas('characters/abotPixel/aBotVizPixel');
			for (i in 1...VIZ_MAX+1)
			{
				volumes.push(0.0);
				sumX += pxStepsX[i-1];
				sumY += pxStepsY[i-1];
				var viz = new FlxSprite(95.5 + sumX, 143.5 + sumY);
				viz.frames = pxVizFrames;
				if (pxVizFrames != null)
				{
					viz.animation.addByPrefix('VIZ', 'viz$i', 0);
					viz.animation.play('VIZ', true);
					if (viz.animation.curAnim != null) viz.animation.curAnim.finish();
				}
				viz.scale.set(6, 6);
				viz.x -= 2.5 * viz.frameWidth;
				viz.y -= 2.5 * viz.frameHeight;
				viz.updateHitbox();
				viz.antialiasing = false;
				vizSprites.push(viz);
				add(viz);
			}

			pxBody = new FlxSprite(0, 0);
			pxBody.frames = Paths.getSparrowAtlas('characters/abotPixel/aBotPixelBody');
			if (pxBody.frames != null)
			{
				pxBody.animation.addByPrefix('danceLeft', 'danceLeft', 24, false);
				pxBody.animation.addByPrefix('danceRight', 'danceRight', 24, false);
				pxBody.animation.addByPrefix('lowerKnife', 'return', 24, false);
				pxBody.animation.play('danceLeft', true);
				if (pxBody.animation.curAnim != null) pxBody.animation.curAnim.finish();
			}
			pxBody.scale.set(6, 6);
			pxBody.updateHitbox();
			pxBody.antialiasing = false;
			add(pxBody);
			return;
		}

		var antialias = ClientPrefs.data.antialiasing;

		bg = new FlxSprite(90, 20).loadGraphic(Paths.image('abot/stereoBG'));
		bg.antialiasing = antialias;
		add(bg);

		var vizX:Float = 0;
		var vizY:Float = 0;
		var vizFrames = Paths.getSparrowAtlas('abot/aBotViz');
		for (i in 1...VIZ_MAX+1)
		{
			volumes.push(0.0);
			vizX += VIZ_POS_X[i-1];
			vizY += VIZ_POS_Y[i-1];
			var viz = new FlxSprite(vizX + 140, vizY + 74);
			viz.frames = vizFrames;
			viz.animation.addByPrefix('VIZ', 'viz$i', 0);
			viz.animation.play('VIZ', true);
			viz.animation.curAnim.finish(); //make it go to the lowest point
			viz.antialiasing = antialias;
			vizSprites.push(viz);
			viz.updateHitbox();
			viz.centerOffsets();
			add(viz);
		}

		eyeBg = new FlxSprite(-30, 215).makeGraphic(1, 1, FlxColor.WHITE);
		eyeBg.scale.set(160, 60);
		eyeBg.updateHitbox();
		add(eyeBg);

		eyes = new FlxAnimate(-10, 230);
		Paths.loadAnimateAtlas(eyes, 'abot/systemEyes');
		eyes.anim.addBySymbolIndices('lookleft', 'a bot eyes lookin', [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17], 24, false);
		eyes.anim.addBySymbolIndices('lookright', 'a bot eyes lookin', [18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35], 24, false);
		eyes.anim.play('lookright', true);
		eyes.anim.curFrame = eyes.anim.length - 1;
		add(eyes);

		speaker = new FlxAnimate(-65, -10);
		Paths.loadAnimateAtlas(speaker, 'abot/abotSystem');
		speaker.anim.addBySymbol('anim', 'Abot System', 24, false);
		speaker.anim.play('anim', true);
		speaker.anim.curFrame = speaker.anim.length - 1;
		speaker.antialiasing = antialias;
		add(speaker);
	}

	public function setDarkMode(enabled:Bool, ?owner:objects.Character = null)
	{
		isDarkMode = enabled && !isPixel;
		darkOwner = isDarkMode ? owner : null;
		if (isPixel) return;

		if (!isDarkMode)
		{
			_darkAmount = 0.0;
			if (bg != null) bg.color = flixel.util.FlxColor.WHITE;
			if (eyeBg != null) eyeBg.color = flixel.util.FlxColor.WHITE;
			if (speaker != null) { speaker.alpha = 1.0; if (speaker.shader == _darkBodyFallbackShader) speaker.shader = null; }
			if (darkSpeaker != null) darkSpeaker.visible = false;
			if (vizSprites != null)
			{
				for (v in vizSprites)
					if (v != null && v.shader == _darkVizShader) v.shader = null;
			}
			return;
		}

		if (darkSpeaker == null)
		{
			var darkPath:String = null;
			for (cand in ['abot/dark/abotSystem', 'characters/abot/dark/abotSystem'])
			{
				if (Paths.fileExists('images/' + cand + '/Animation.json', TEXT))
				{
					darkPath = cand;
					break;
				}
			}
			if (darkPath != null)
			{
				var relX:Float = (speaker != null) ? (speaker.x - this.x) : -65;
				var relY:Float = (speaker != null) ? (speaker.y - this.y) : -10;
				darkSpeaker = new FlxAnimate(relX, relY);
				Paths.loadAnimateAtlas(darkSpeaker, darkPath);
				darkSpeaker.anim.addBySymbol('anim', 'Abot System', 24, false);
				darkSpeaker.anim.play('anim', true);
				if (speaker != null && speaker.anim != null)
					darkSpeaker.anim.curFrame = speaker.anim.curFrame;
				else
					darkSpeaker.anim.curFrame = darkSpeaker.anim.length - 1;
				darkSpeaker.antialiasing = speaker != null ? speaker.antialiasing : ClientPrefs.data.antialiasing;
				if (speaker != null)
				{
					darkSpeaker.scale.copyFrom(speaker.scale);
					darkSpeaker.scrollFactor.copyFrom(speaker.scrollFactor);
					var idx = members.indexOf(speaker);
					if (idx >= 0) insert(idx + 1, darkSpeaker);
					else add(darkSpeaker);
					darkSpeaker.setPosition(speaker.x, speaker.y);
				}
				else
				{
					add(darkSpeaker);
				}
			}
		}

		if (_darkVizShader == null && ClientPrefs.data.shaders)
		{
			_darkVizShader = new shaders.AdjustColorShader();
			_darkVizShader.setAdjustColor(-26, -45, -12, 0);
		}
		if (darkSpeaker == null && _darkBodyFallbackShader == null && ClientPrefs.data.shaders)
		{
			_darkBodyFallbackShader = new shaders.AdjustColorShader();
			_darkBodyFallbackShader.setAdjustColor(-20, -35, -36, -10);
		}

		applyDarkAmount((owner != null) ? owner.alpha : 1.0);
	}

	public function applyDarkAmount(val:Float)
	{
		if (!isDarkMode || isPixel) return;
		if (Math.isNaN(val)) val = 1.0;
		if (val < 0.0) val = 0.0;
		if (val > 1.0) val = 1.0;
		_darkAmount = val;

		if (bg != null)
			bg.color = flixel.util.FlxColor.interpolate(0xFFFFFFFF, 0xFF616785, val);
		if (eyeBg != null)
			eyeBg.color = flixel.util.FlxColor.interpolate(0xFFFFFFFF, 0xFF6F96CE, val);

		if (darkSpeaker != null)
		{
			darkSpeaker.visible = (val > 0.001);
			darkSpeaker.alpha = val;
			if (speaker != null)
				speaker.alpha = (val < 0.999) ? 1.0 : 0.0001;
		}
		else if (speaker != null)
		{
			speaker.alpha = 1.0;
			if (ClientPrefs.data.shaders && _darkBodyFallbackShader != null && (speaker.shader == null || speaker.shader == _darkBodyFallbackShader))
				speaker.shader = (val >= 0.5) ? _darkBodyFallbackShader : null;
		}

		if (ClientPrefs.data.shaders && _darkVizShader != null && vizSprites != null)
		{
			for (v in vizSprites)
				if (v != null && (v.shader == null || v.shader == _darkVizShader))
					v.shader = (val >= 0.5) ? _darkVizShader : null;
		}
	}

	#if funkin.vis
	var levels:Array<Bar>;
	var levelMax:Int = 0;
	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (isDarkMode && darkOwner != null && darkOwner.exists)
		{
			if (Math.abs(darkOwner.alpha - _darkAmount) > 0.001)
				applyDarkAmount(darkOwner.alpha);
			if (darkSpeaker != null && speaker != null)
			{
				darkSpeaker.setPosition(speaker.x, speaker.y);
				if (darkSpeaker.anim != null && speaker.anim != null)
					darkSpeaker.anim.curFrame = speaker.anim.curFrame;
			}
		}
		if (isPixel && pxSpeaker != null && pxSpeaker.frame != _lastPxSpeakerFrame && pxSpeaker.shader != null && Std.isOfType(pxSpeaker.shader, backend.VSliceModCompat.VSliceDropShadowShader))
		{
			_lastPxSpeakerFrame = pxSpeaker.frame;
			cast(pxSpeaker.shader, backend.VSliceModCompat.VSliceDropShadowShader).updateFrameInfo(pxSpeaker.frame);
		}
		if(analyzer == null)
		{
			if (snd != null)
			{
				@:privateAccess
				if (snd._channel != null && snd._channel.__audioSource != null)
					initAnalyzer();
			}
			if (analyzer == null) return;
		}

		levels = analyzer.getLevels(levels);
		var oldLevelMax = levelMax;
		levelMax = 0;
		for (i in 0...Std.int(Math.min(vizSprites.length, levels.length)))
		{
			var animFrame = Math.round(levels[i].value * 5);
			animFrame = Std.int(Math.abs(FlxMath.bound(animFrame, 0, 5) - 5)); // shitty dumbass flip, cuz dave got da shit backwards lol!
		
			vizSprites[i].animation.curAnim.curFrame = animFrame;
			levelMax = Std.int(Math.max(levelMax, 5 - animFrame));
		}

		if(levelMax >= 4)
		{
			if(oldLevelMax <= levelMax && (levelMax >= 5 || (!isPixel && speaker != null && speaker.anim != null && speaker.anim.curFrame >= 3)))
				beatHit();
		}
	}
	#end

	public function beatHit()
	{
		if (isPixel)
		{
			if (pxSpeaker != null && pxSpeaker.animation != null) pxSpeaker.animation.play('danceLeft', true);
			if (pxBody != null && pxBody.animation != null)
			{
				pxDanced = !pxDanced;
				pxBody.animation.play(pxDanced ? 'danceRight' : 'danceLeft', true);
			}
			return;
		}
		if (speaker != null && speaker.anim != null)
			speaker.anim.play('anim', true);
		if (darkSpeaker != null && darkSpeaker.anim != null)
			darkSpeaker.anim.play('anim', true);
	}

	#if funkin.vis
	public function initAnalyzer()
	{
		if (snd == null) return;
		@:privateAccess
		if (snd._channel == null || snd._channel.__audioSource == null || snd._channel.__audioSource.buffer == null || snd._channel.__audioSource.buffer.data == null) return;
		try
		{
			@:privateAccess
			analyzer = new SpectralAnalyzer(snd._channel.__audioSource, 7, 0.1, 40);
		
			#if !html5
			// native targets do not use HTML5's native AnalyzerNode, so reduce FFT size from 4096
			analyzer.fftN = 256;
			#end
		}
		catch (_:Dynamic)
		{
			analyzer = null;
		}
	}
	#end

	var lookingAtRight:Bool = true;
	public function lookLeft()
	{
		if (isPixel)
		{
			if (lookingAtRight && pxHead != null && pxHead.animation != null) pxHead.animation.play('toleft', true);
			lookingAtRight = false;
			return;
		}
		if(lookingAtRight && eyes != null && eyes.anim != null) eyes.anim.play('lookleft', true);
		lookingAtRight = false;
	}
	public function lookRight()
	{
		if (isPixel)
		{
			if (!lookingAtRight && pxHead != null && pxHead.animation != null) pxHead.animation.play('toright', true);
			lookingAtRight = true;
			return;
		}
		if(!lookingAtRight && eyes != null && eyes.anim != null) eyes.anim.play('lookright', true);
		lookingAtRight = true;
	}
}