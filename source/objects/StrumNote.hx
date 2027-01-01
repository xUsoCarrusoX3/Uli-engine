package objects;

import backend.animation.PsychAnimationController;

import shaders.RGBPalette;
import shaders.RGBPalette.RGBShaderReference;

class StrumNote extends FlxSprite
{
	public var rgbShader:RGBShaderReference;
	public var resetAnim(default, set):Float = 0;
	var _inResetAnimTick:Bool = false;
	function set_resetAnim(v:Float):Float
	{
		if (!_inResetAnimTick && v <= 0 && resetAnim > 0 && states.PlayState.instance != null && states.PlayState.instance.shouldBlockExternalRemoteStrumReset(this))
			return resetAnim;
		return resetAnim = v;
	}
	private var noteData:Int = 0;
	public var direction:Float = 90;
	public var _cachedDirDeg:Float = Math.NaN;
	public var _cachedDirCos:Float = 0.0;
	public var _cachedDirSin:Float = 1.0;

	public inline function syncDirectionTrig()
	{
		if (direction != _cachedDirDeg)
		{
			_cachedDirDeg = direction;
			var rad = direction * (Math.PI / 180.0);
			_cachedDirCos = Math.cos(rad);
			_cachedDirSin = Math.sin(rad);
		}
	}

	public var downScroll:Bool = false;
	public var sustainReduce:Bool = true;
	private var player:Int;
	public inline function getNoteData():Int return noteData;
	
	public var texture(default, set):String = null;
	private function set_texture(value:String):String {
		if(texture != value) {
			texture = value;
			reloadNote();
		}
		return value;
	}

	public var useRGBShader:Bool = true;
	var usedLegacyModSkin:Bool = false;
	public var mania:Int = 3;
	public var trackedScale:Float = 0.7;
	public var vsliceBaseScaleX:Float = Math.NaN;
	public var vsliceBaseScaleY:Float = Math.NaN;
	public var vsliceBaseX:Float = Math.NaN;
	public var vsliceBaseY:Float = Math.NaN;
	public var vsliceNoteStyleId:String = null;
	public var vsliceAppliedOffsetX:Float = 0.0;
	public var vsliceAppliedOffsetY:Float = 0.0;

	public function new(x:Float, y:Float, leData:Int, player:Int, ?maniaOverride:Null<Int>) {
		animation = new PsychAnimationController(this);

		this.mania = (maniaOverride != null) ? backend.ManiaUtil.clampMania(maniaOverride) : backend.ManiaUtil.getMania();
		this.player = player;
		var useVSliceScale = (this.player == 1 && Std.isOfType(FlxG.state, states.PlayState) && states.PlayState.isVSliceActive());
		this.trackedScale = useVSliceScale
			? backend.ManiaUtil.getVSliceStrumScale(this.mania, PlayState.isPixelStage)
			: backend.ManiaUtil.getStrumScale(this.mania, PlayState.isPixelStage);

		rgbShader = new RGBShaderReference(this, Note.initializeGlobalRGBShader(leData, this.mania));
		rgbShader.enabled = false;
		if(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB)) useRGBShader = false;
		
		var arr:Array<FlxColor> = backend.ManiaUtil.getNoteRGB(this.mania, leData, PlayState.isPixelStage);
		if(arr != null && arr.length >= 3)
		{
			@:bypassAccessor
			{
				rgbShader.r = arr[0];
				rgbShader.g = arr[1];
				rgbShader.b = arr[2];
			}
		}

		noteData = leData;
		this.player = player;
		this.noteData = leData;
		super(x, y);
		this.ID = noteData;

		var skin:String = Note.resolveSongArrowSkin();
		usedLegacyModSkin = false;
		if(skin == null || skin.length < 1)
		{
			var legacyMod:String = Note.resolveModLegacyDefaultSkin();
			if (legacyMod != null)
			{
				skin = legacyMod;
				usedLegacyModSkin = true;
				useRGBShader = false;
				rgbShader.enabled = false;
			}
			else skin = Note.defaultNoteSkin;
		}

		if (!usedLegacyModSkin)
		{
			var customSkin:String = skin + Note.getNoteSkinPostfix();
			var skinPrefix = PlayState.isPixelStage ? 'images/pixelUI/' : 'images/';
			if(Paths.fileExists('$skinPrefix$customSkin.png', IMAGE)) skin = customSkin;
		}

		texture = skin; //Load texture and anims
		scrollFactor.set();
		playAnim('static');
	}

	public function reloadNote()
	{
		var lastAnim:String = null;
		if(animation.curAnim != null) lastAnim = animation.curAnim.name;

		var animSet = backend.ManiaUtil.getLaneAnimSet(this.mania, noteData);
		var useVSliceScale = (this.player == 1 && Std.isOfType(FlxG.state, states.PlayState) && states.PlayState.isVSliceActive());
		this.trackedScale = useVSliceScale
			? backend.ManiaUtil.getVSliceStrumScale(this.mania, PlayState.isPixelStage)
			: backend.ManiaUtil.getStrumScale(this.mania, PlayState.isPixelStage);

		var usedVSliceStrum = false;
		if(PlayState.isPixelStage)
		{
			var texLowPix:String = texture != null ? texture.toLowerCase() : '';
			var isDefaultPix = (!usedLegacyModSkin && (texLowPix.length == 0 || texLowPix == Note.defaultNoteSkin.toLowerCase() || texLowPix.startsWith('noteskins/note_assets')));
			var nsPix = isDefaultPix ? backend.NoteSkinUtil.getActiveFrames(true) : null;
			var pixelGraphic = (nsPix != null && nsPix.pixelGfx != null) ? nsPix.pixelGfx : Paths.image('pixelUI/' + texture, null, false);
			if (nsPix != null && nsPix.pixelGfx != null && nsPix.isRawFullColor)
			{
				useRGBShader = false;
				if (rgbShader != null) rgbShader.enabled = false;
			}
			else if (isDefaultPix && nsPix == null && texLowPix == Note.defaultNoteSkin.toLowerCase()
				&& !(PlayState.SONG != null && PlayState.SONG.disableNoteRGB))
			{
				useRGBShader = true;
			}
			if(pixelGraphic == null) pixelGraphic = Paths.image('pixelUI/' + Note.defaultNoteSkin, null, false);
			if(pixelGraphic == null) pixelGraphic = Paths.image('pixelUI/NOTE_assets', null, false);
			if (pixelGraphic != null && pixelGraphic.width >= 4 && pixelGraphic.height >= 5)
			{
				loadGraphic(pixelGraphic);
				width = width / 4;
				height = height / 5;
				loadGraphic(pixelGraphic, true, Math.floor(width), Math.floor(height));
			}
			else
			{
				makeGraphic(17, 17, 0xFFFFFFFF);
			}

			antialiasing = false;
			setGraphicSize(Std.int(Math.max(1, width * PlayState.daPixelZoom * this.trackedScale)));

			animation.add('green', [6]);
			animation.add('red', [7]);
			animation.add('blue', [5]);
			animation.add('purple', [4]);
			switch (animSet.dir)
			{
				case 0:
					animation.add('static', [0]);
					animation.add('pressed', [4, 8], 12, false);
					animation.add('confirm', [12, 16], 24, false);
				case 1:
					animation.add('static', [1]);
					animation.add('pressed', [5, 9], 12, false);
					animation.add('confirm', [13, 17], 24, false);
				case 2:
					animation.add('static', [2]);
					animation.add('pressed', [6, 10], 12, false);
					animation.add('confirm', [14, 18], 12, false);
				case 3:
					animation.add('static', [3]);
					animation.add('pressed', [7, 11], 12, false);
					animation.add('confirm', [15, 19], 24, false);
			}
		}
		else
		{
			var texLow:String = texture != null ? texture.toLowerCase() : '';
			var isDefaultSkin = (texLow.length == 0 || texLow == Note.defaultNoteSkin.toLowerCase() || texLow.startsWith('noteskins/note_assets'));
			if (!isDefaultSkin)
			{
				useRGBShader = false;
				if (rgbShader != null) rgbShader.enabled = false;
			}
			var vsStyle:Dynamic = (backend.VSliceModCompat.isActive() && isDefaultSkin) ? backend.VSliceModCompat.getActiveNoteStyleAssets() : null;
			if (vsStyle != null && vsStyle.strumAssetPath != null)
			{
				var vsFrames = Paths.getSparrowAtlas(Std.string(vsStyle.strumAssetPath), null, false);
				if (vsFrames != null)
				{
					frames = vsFrames;
					useRGBShader = false;
					if (rgbShader != null) rgbShader.enabled = false;
					antialiasing = (vsStyle.strumIsPixel != true) && ClientPrefs.data.antialiasing;
					var base4KScale:Float = PlayState.isPixelStage ? 1.0 : 0.7;
					var maniaRatio:Float = (this.trackedScale > 0 && base4KScale > 0) ? (this.trackedScale / base4KScale) : 1.0;
					var sScale:Float = vsStyle.strumScale != null ? Std.parseFloat(Std.string(vsStyle.strumScale)) : base4KScale;
					if (Math.isNaN(sScale) || sScale <= 0) sScale = base4KScale;
					setGraphicSize(Std.int(Math.max(1, width * sScale * maniaRatio)));
					var dirIdx = Std.int(Math.max(0, Math.min(3, animSet.dir)));
					var stPrefs:Array<String> = cast vsStyle.strumStaticPrefixes;
					var prPrefs:Array<String> = cast vsStyle.strumPressPrefixes;
					var cfPrefs:Array<String> = cast vsStyle.strumConfirmPrefixes;
					animation.addByPrefix('static', stPrefs[dirIdx]);
					animation.addByPrefix('pressed', prPrefs[dirIdx], 24, false);
					animation.addByPrefix('confirm', cfPrefs[dirIdx], 24, false);
					usedVSliceStrum = true;
				}
			}
			if (!usedVSliceStrum)
			{
				var usedCustomStrumSkin = false;
				var loadedFrames = null;
				if (isDefaultSkin && !usedLegacyModSkin)
				{
					var nsData = backend.NoteSkinUtil.getActiveFrames(false);
					if (nsData != null && nsData.frames != null)
					{
						loadedFrames = nsData.frames;
						useRGBShader = !nsData.isRawFullColor && !(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB));
						if (rgbShader != null) rgbShader.enabled = useRGBShader;
						usedCustomStrumSkin = true;
					}
				}
				if (!usedCustomStrumSkin)
				{
					loadedFrames = Paths.getSparrowAtlas(texture, null, false);
					if (loadedFrames == null)
					{
						var fbPostfix:String = Note.getNoteSkinPostfix();
						if (fbPostfix.length > 0)
							loadedFrames = Paths.getSparrowAtlas(Note.defaultNoteSkin + fbPostfix, null, false);
						if (loadedFrames == null)
							loadedFrames = Paths.getSparrowAtlas(Note.defaultNoteSkin, null, false);
					}
					if (loadedFrames != null && isDefaultSkin)
					{
						useRGBShader = !(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB));
						if (!useRGBShader && rgbShader != null)
							rgbShader.enabled = false;
					}
				}
				frames = loadedFrames;
				var shaggyLetter:String = backend.ManiaUtil.getShaggyLetter(this.mania, noteData);
				addStrumPrefix('green', ['arrowUP', 'C0']);
				addStrumPrefix('blue', ['arrowDOWN', 'B0']);
				addStrumPrefix('purple', ['arrowLEFT', 'A0']);
				addStrumPrefix('red', ['arrowRIGHT', 'D0']);

				antialiasing = ClientPrefs.data.antialiasing;
				setGraphicSize(Std.int(width * this.trackedScale));

				addStrumPrefix('static', [animSet.staticAnim, 'arrow' + animSet.strum, shaggyLetter + '0']);
				addStrumPrefix('pressed', [animSet.pressAnim, shaggyLetter + ' press'], 24, false);
				addStrumPrefix('confirm', [animSet.confirmAnim, shaggyLetter + ' confirm'], 24, false);
			}
		}
		updateHitbox();
		if (usedVSliceStrum && width > 157 * this.trackedScale)
		{
			width = 157 * this.trackedScale;
			height = 154 * this.trackedScale;
			centerOffsets();
			centerOrigin();
		}

		if(lastAnim != null)
		{
			playAnim(lastAnim, true);
		}
	}

	public function playerPosition()
	{
		var isPlayState:Bool = Std.isOfType(FlxG.state, states.PlayState) && states.PlayState.instance != null;
		var hudW:Int = isPlayState ? states.PlayState.getHudWidth() : FlxG.width;
		var isMid:Bool = isPlayState ? states.PlayState.isEffectiveMiddleScroll() : ClientPrefs.data.middleScroll;
		var isOnline = isPlayState && states.PlayState.instance.isOnlineMatch();
		var isLocalSide:Bool = isOnline ? ((player == 1) == states.PlayState.instance.onlinePlaysAsBF()) : (player == 1);
		var posSlot:Int = isMid ? (isLocalSide ? 1 : 0) : player;

		if (this.mania == 3)
		{
			x += Note.swagWidth * noteData;
			x += 50;
			x += ((hudW / 2) * posSlot);
		}
		else
		{
			var stepScale:Float = PlayState.isPixelStage ? backend.ManiaUtil.getStrumScale(this.mania, false) : this.trackedScale;
			var stepW:Float = 160 * stepScale;
			var cols:Int = this.mania + 1;
			if (isMid)
			{
				if (posSlot == 1)
				{
					x = (hudW - cols * stepW) * 0.5 + stepW * noteData;
				}
				else
				{
					var leftCols = Math.floor(cols / 2);
					if (noteData < leftCols)
						x = 24 + stepW * noteData;
					else
						x = hudW - (cols - leftCols) * stepW - 24 + stepW * (noteData - leftCols);
				}
			}
			else
			{
				x = (hudW / 2 - cols * stepW) * 0.5 + stepW * noteData + ((hudW / 2) * player);
			}
		}
	}

	override function update(elapsed:Float) {
		if(resetAnim > 0) {
			var nextReset:Float = resetAnim - elapsed;
			_inResetAnimTick = true;
			if(nextReset <= 0) {
				playAnim('static', true);
				resetAnim = 0;
			} else {
				resetAnim = nextReset;
			}
			_inResetAnimTick = false;
		}
		if (states.PlayState.instance != null && player != 1 && !states.PlayState.instance.opponentStrums.visible)
		{
			if (!states.PlayState.instance.isOnlineMatch() || states.PlayState.instance.onlinePlaysAsBF())
				visible = false;
		}
		super.update(elapsed);
	}

	function addStrumPrefix(animName:String, prefixes:Array<String>, framerate:Float = 24, looped:Bool = true):Bool
	{
		if (animation == null || prefixes == null) return false;
		for (pref in prefixes)
		{
			if (pref == null || pref.length == 0) continue;
			var animFrames = [];
			@:privateAccess
			animation.findByPrefix(animFrames, pref);
			if (animFrames.length > 0)
			{
				animation.addByPrefix(animName, pref, framerate, looped);
				return true;
			}
		}
		return false;
	}

	public function playAnim(anim:String, ?force:Bool = false) {
		if (states.PlayState.instance != null && states.PlayState.instance.shouldBlockExternalRemoteStrumAnim(this, anim, force))
			return;
		animation.play(anim, force);
		if(animation.curAnim != null)
		{
			centerOffsets();
			centerOrigin();
		}
		if(useRGBShader) rgbShader.enabled = (animation.curAnim != null && animation.curAnim.name != 'static');
	}

	// V-Slice StrumlineNote compatibility helpers
	public function playConfirm():Void playAnim('confirm', true);
	public function playStatic():Void playAnim('static', true);
	public function playPress():Void playAnim('pressed', true);
	public function holdConfirm()
	{
		if (animation != null && animation.curAnim != null && animation.curAnim.name == 'confirm-hold')
			return;
		if (animation != null && animation.exists('confirm-hold') && (animation.curAnim == null || (animation.curAnim.name == 'confirm' && animation.curAnim.finished)))
			playAnim('confirm-hold', false);
		else if (animation == null || animation.curAnim == null || animation.curAnim.name != 'confirm')
			playAnim('confirm', false);
	}
}
