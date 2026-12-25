package objects;

import backend.animation.PsychAnimationController;
import backend.NoteTypesConfig;

import shaders.RGBPalette;
import shaders.RGBPalette.RGBShaderReference;

import objects.StrumNote;

import flixel.math.FlxRect;

using StringTools;

typedef EventNote = {
	strumTime:Float,
	event:String,
	value1:String,
	value2:String,
	?order:Int
}

typedef NoteSplashData = {
	disabled:Bool,
	texture:String,
	useGlobalShader:Bool, //breaks r/g/b but makes it copy default colors for your custom note
	useRGBShader:Bool,
	antialiasing:Bool,
	r:FlxColor,
	g:FlxColor,
	b:FlxColor,
	a:Float
}

/**
 * The note object used as a data structure to spawn and manage notes during gameplay.
 * 
 * If you want to make a custom note type, you should search for: "function set_noteType"
**/
class Note extends FlxSprite
{
	//This is needed for the hardcoded note types to appear on the Chart Editor,
	//It's also used for backwards compatibility with 0.1 - 0.3.2 charts.
	public static final defaultNoteTypes:Array<String> = [
		'', //Always leave this one empty pls
		'Alt Animation',
		'Hey!',
		'Hurt Note',
		'GF Sing',
		'No Animation'
	];

	public var extraData:Map<String, Dynamic> = new Map<String, Dynamic>();

	// Legacy Psych 0.6.3 custom_notetypes Lua compatibility fields (silently accepted without warnings)
	public var noteSplashHue:Float = 0;
	public var noteSplashSat:Float = 0;
	public var noteSplashBrt:Float = 0;

	public var strumTime:Float = 0;
	public var noteData:Int = 0;

	public var mustPress:Bool = false;
	public var canBeHit:Bool = false;
	public var tooLate:Bool = false;

	public var wasGoodHit:Bool = false;
	public var missed:Bool = false;

	public var ignoreNote:Bool = false;
	public var hitByOpponent:Bool = false;
	public var noteWasHit:Bool = false;
	public var prevNote:Note;
	public var nextNote:Note;

	public var spawned:Bool = false;

	public var tail:Array<Note> = []; // for sustains
	public var parent:Note;
	public var vsliceTrail:VSliceSustainTrail = null;
	@:noCompletion public var _vslicePreLuaX:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaY:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaAngle:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaFlipY:Bool = false;
	@:noCompletion public var _vslicePreLuaScaleX:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaScaleY:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaOffX:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaOffY:Float = Math.NaN;
	@:noCompletion public var _vslicePreLuaCopyAngle:Bool = true;
	@:noCompletion public var _vsliceLuaCustomized:Bool = false;
	@:noCompletion public var _vsliceLockedXFrame:Int = -1;
	@:noCompletion public var _vsliceLockedX:Float = 0.0;
	@:noCompletion public var _vsliceLockedYFrame:Int = -1;
	@:noCompletion public var _vsliceLockedY:Float = 0.0;
	
	public var blockHit:Bool = false; // only works for player

	public var sustainLength:Float = 0;
	public var isSustainNote:Bool = false;
	public var noteType(default, set):String = null;

	public var eventName:String = '';
	public var eventLength:Int = 0;
	public var eventVal1:String = '';
	public var eventVal2:String = '';

	public var rgbShader:RGBShaderReference;
	public static var globalRgbShaders:Array<RGBPalette> = [];
	public var inEditor:Bool = false;

	public var animSuffix:String = '';
	public var gfNote:Bool = false;
	var _usedVSliceHoldStrip:Bool = false;
	public var vsliceNoteStyleId:String = null;
	public var vsliceScoreable:Bool = true;
	public var vsliceBaseScaleX:Float = Math.NaN;
	public var vsliceBaseScaleY:Float = Math.NaN;
	public var earlyHitMult:Float = 1;
	public var lateHitMult:Float = 1;
	public var lowPriority:Bool = false;

	public static var SUSTAIN_SIZE:Int = 44;
	public static var swagWidth:Float = 160 * 0.7;
	public static var colArray:Array<String> = ['purple', 'blue', 'green', 'red'];
	public static var defaultNoteSkin(default, never):String = 'noteSkins/NOTE_assets';

	public var noteSplashData:NoteSplashData = {
		disabled: false,
		texture: null,
		antialiasing: !PlayState.isPixelStage,
		useGlobalShader: false,
		useRGBShader: (PlayState.SONG != null) ? !(PlayState.SONG.disableNoteRGB == true) : true,
		r: -1,
		g: -1,
		b: -1,
		a: ClientPrefs.data.splashAlpha
	};

	public var offsetX:Float = 0;
	public var offsetY:Float = 0;
	public var offsetAngle:Float = 0;
	public var multAlpha:Float = 1;
	public var multSpeed(default, set):Float = 1;

	public var copyX:Bool = true;
	public var copyY:Bool = true;
	public var copyAngle:Bool = true;
	public var copyAlpha:Bool = true;
	private var _hiddenByStrum:Bool = false;

	public var hitHealth:Float = 0.02;
	public var missHealth:Float = 0.1;
	public var rating:String = 'unknown';
	public var ratingMod:Float = 0; //9 = unknown, 0.25 = shit, 0.5 = bad, 0.75 = good, 1 = sick
	public var ratingDisabled:Bool = false;

	public var texture(default, set):String = null;

	public var noAnimation:Bool = false;
	public var noMissAnimation:Bool = false;
	public var hitCausesMiss:Bool = false;
	public var distance:Float = 2000; //plan on doing scroll directions soon -bb

	public var hitsoundDisabled:Bool = false;
	public var hitsoundChartEditor:Bool = true;
	/**
	 * Forces the hitsound to be played even if the user's hitsound volume is set to 0
	**/
	public var hitsoundForce:Bool = false;
	public var hitsoundVolume(get, default):Float = 1.0;
	function get_hitsoundVolume():Float {
		if(ClientPrefs.data.hitsoundVolume > 0)
			return ClientPrefs.data.hitsoundVolume;
		return hitsoundForce ? hitsoundVolume : 0.0;
	}
	public var hitsound:String = 'hitsound';

	private function set_multSpeed(value:Float):Float {
		resizeByRatio(value / multSpeed);
		multSpeed = value;
		//trace('fuck cock');
		return value;
	}

	public function resizeByRatio(ratio:Float) //haha funny twitter shit
	{
		if(isSustainNote && animation.curAnim != null && !animation.curAnim.name.endsWith('end'))
		{
			scale.y *= ratio;
			updateHitbox();
		}
	}

	private function set_texture(value:String):String {
		if(texture != value) reloadNote(value);

		texture = value;
		return value;
	}

	public function defaultRGB()
	{
		var arr:Array<FlxColor> = backend.ManiaUtil.getNoteRGB(this.mania, noteData, PlayState.isPixelStage);

		if (arr != null && arr.length >= 3)
		{
			rgbShader.r = arr[0];
			rgbShader.g = arr[1];
			rgbShader.b = arr[2];
		}
		else
		{
			rgbShader.r = 0xFFFF0000;
			rgbShader.g = 0xFF00FF00;
			rgbShader.b = 0xFF0000FF;
		}
		if(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB))
			rgbShader.enabled = false;
	}

	private function set_noteType(value:String):String {
		noteSplashData.texture = PlayState.SONG != null ? PlayState.SONG.splashSkin : 'noteSplashes/noteSplashes';
		defaultRGB();

		if(noteData > -1 && noteType != value) {
			switch(value) {
				case 'Hurt Note':
					ignoreNote = mustPress;
					//reloadNote('HURTNOTE_assets');
					//this used to change the note texture to HURTNOTE_assets.png,
					//but i've changed it to something more optimized with the implementation of RGBPalette:

					// note colors
					rgbShader.r = 0xFF101010;
					rgbShader.g = 0xFFFF0000;
					rgbShader.b = 0xFF990022;

					// Even when Disable Note RGB / Colorless Notes / legacy skin is active, Hurt Notes
					// must stay visibly red/black (like PE 1.0.4) instead of blending in as normal notes
					if (rgbShader != null && (!rgbShader.enabled || online.OnlineManager.getEffectiveColorlessNotes()))
					{
						var hurtPath = PlayState.isPixelStage ? 'images/pixelUI/HURTNOTE_assets.png' : 'images/HURTNOTE_assets.png';
						if (modFileExistsInActiveScopes(hurtPath))
							reloadNote('HURTNOTE_assets');
						else
						{
							reloadNote('', '', true);
							rgbShader.enabled = true;
						}
					}

					// splash data and colors
					noteSplashData.r = 0xFFFF0000;
					noteSplashData.g = 0xFF101010;
					noteSplashData.texture = 'noteSplashes/noteSplashes-electric';

					// gameplay data
					lowPriority = true;
					missHealth = isSustainNote ? 0.25 : 0.1;
					hitCausesMiss = true;
					hitsound = 'cancelMenu';
					hitsoundChartEditor = false;
				case 'Alt Animation', 'mom':
					animSuffix = '-alt';
				case 'No Animation', 'noanim':
					noAnimation = true;
					noMissAnimation = true;
				case 'GF Sing':
					gfNote = true;
			}
			if (value != null && value.length > 1) NoteTypesConfig.applyNoteTypeData(this, value);
			if (value != null && value.length > 0 && backend.VSliceModCompat.isActive())
			{
				var vnk = backend.VSliceModCompat.getNoteKindMetadata(value);
				if (vnk != null)
				{
					if (vnk.animSuffix != null && vnk.animSuffix.length > 0 && (animSuffix == null || animSuffix.length == 0))
						animSuffix = vnk.animSuffix.startsWith('-') ? vnk.animSuffix : ('-' + vnk.animSuffix);
					if (vnk.noAnim)
					{
						noAnimation = true;
						noMissAnimation = true;
					}
					vsliceScoreable = vnk.scoreable;
					if (!vsliceScoreable)
					{
						noteSplashData.disabled = true;
						hitHealth = 0;
						if (!mustPress)
							ignoreNote = true;
						else
							lowPriority = true;
					}
					if (vnk.noteStyleId != null && vnk.noteStyleId.length > 0 && vsliceNoteStyleId != vnk.noteStyleId)
					{
						vsliceNoteStyleId = vnk.noteStyleId;
						reloadNote('', '', false);
					}
				}
			}
			if (hitsound != 'hitsound' && hitsoundVolume > 0) Paths.sound(hitsound); //precache new sound for being idiot-proof
			noteType = value;
		}
		return value;
	}

	public function new(strumTime:Float, noteData:Int, ?prevNote:Note, ?sustainNote:Bool = false, ?inEditor:Bool = false, ?createdFrom:Dynamic = null)
	{
		super();

		animation = new PsychAnimationController(this);

		antialiasing = ClientPrefs.data.antialiasing;
		if(createdFrom == null) createdFrom = PlayState.instance;

		if (prevNote == null)
			prevNote = this;

		this.prevNote = prevNote;
		isSustainNote = sustainNote;
		this.inEditor = inEditor;
		this.moves = false;

		x += ((inEditor ? ClientPrefs.data.middleScroll : states.PlayState.isEffectiveMiddleScroll()) ? PlayState.STRUM_X_MIDDLESCROLL : PlayState.STRUM_X) + 50;
		// MAKE SURE ITS DEFINITELY OFF SCREEN?
		y -= 2000;
		this.strumTime = strumTime;
		if(!inEditor) this.strumTime += ClientPrefs.data.noteOffset;

		this.noteData = noteData;
		this.mania = backend.ManiaUtil.getMania((createdFrom != null && Reflect.hasField(createdFrom, 'SONG') && createdFrom.SONG != null) ? createdFrom.SONG : PlayState.SONG);
		var useVSliceScale = (!inEditor && states.PlayState.isVSliceActive());
		this.trackedScale = useVSliceScale
			? backend.ManiaUtil.getVSliceStrumScale(this.mania, PlayState.isPixelStage)
			: backend.ManiaUtil.getStrumScale(this.mania, PlayState.isPixelStage);

		if(noteData > -1)
		{
			rgbShader = new RGBShaderReference(this, initializeGlobalRGBShader(noteData, this.mania));
			if(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB)) rgbShader.enabled = false;
			texture = '';

			var stepScale:Float = PlayState.isPixelStage ? (this.trackedScale * 0.7) : this.trackedScale;
			var sWidth:Float = (!useVSliceScale && this.mania == 3) ? swagWidth : (160 * stepScale);
			x += sWidth * (noteData);
			if(!isSustainNote && noteData >= 0) {
				var animSet = backend.ManiaUtil.getLaneAnimSet(this.mania, noteData);
				animation.play(animSet.col + 'Scroll');
			}
		}

		// trace(prevNote);

		if(prevNote != null)
			prevNote.nextNote = this;

		if (isSustainNote && prevNote != null)
		{
			alpha = 0.6;
			multAlpha = 0.6;
			hitsoundDisabled = true;
			if(inEditor ? ClientPrefs.data.downScroll : states.PlayState.isEffectiveDownScroll()) flipY = true;

			offsetX += width / 2;
			copyAngle = false;

			var curAnimSet = backend.ManiaUtil.getLaneAnimSet(this.mania, noteData);
			animation.play(curAnimSet.col + 'holdend');

			updateHitbox();

			offsetX -= width / 2;

			if (!PlayState.isPixelStage && _usedVSliceHoldStrip)
			{
				var useVsS = (!inEditor && states.PlayState.isVSliceActive());
				var refStepW:Float = (!useVsS && this.mania == 3) ? Note.swagWidth : (160 * this.trackedScale);
				offsetX = (refStepW - width) * 0.5;
			}
			else if (PlayState.isPixelStage)
				offsetX += 30 * this.trackedScale;

			if (prevNote.isSustainNote)
			{
				var prevAnimSet = backend.ManiaUtil.getLaneAnimSet(this.mania, prevNote.noteData);
				prevNote.animation.play(prevAnimSet.col + 'hold');

				prevNote.scale.y *= Conductor.stepCrochet / 100 * (PlayState.isPixelStage ? 1.05 : (45.0 / Note.SUSTAIN_SIZE));
				if(createdFrom != null && createdFrom.songSpeed != null) prevNote.scale.y *= createdFrom.songSpeed;

				if(PlayState.isPixelStage) {
					prevNote.scale.y *= 1.19;
					prevNote.scale.y *= (6 / height); //Auto adjust note size
				}
				prevNote.updateHitbox();
				// prevNote.setGraphicSize();
			}

			if(PlayState.isPixelStage)
			{
				scale.y *= PlayState.daPixelZoom * this.trackedScale;
				updateHitbox();
			}
			earlyHitMult = 0;
		}
		else if(!isSustainNote)
		{
			centerOffsets();
			centerOrigin();
		}
		x += offsetX;
	}

	public var mania:Int = 3;
	public var trackedScale:Float = 0.7;

	public static function initializeGlobalRGBShader(noteData:Int, ?maniaOverride:Null<Int> = null)
	{
		var m:Int = (maniaOverride != null) ? backend.ManiaUtil.clampMania(maniaOverride) : backend.ManiaUtil.getMania();
		var colorIdx:Int = backend.ManiaUtil.getColorIndex(m, noteData);
		if(globalRgbShaders[colorIdx] == null)
		{
			var newRGB = new RGBPalette();
			var arr:Array<FlxColor> = backend.ManiaUtil.getNoteRGB(m, noteData, PlayState.isPixelStage);
			
			if (arr != null && arr.length >= 3)
			{
				newRGB.r = arr[0];
				newRGB.g = arr[1];
				newRGB.b = arr[2];
			}
			else
			{
				newRGB.r = 0xFFFF0000;
				newRGB.g = 0xFF00FF00;
				newRGB.b = 0xFF0000FF;
			}
			
			globalRgbShaders[colorIdx] = newRGB;
		}
		return globalRgbShaders[colorIdx];
	}

	var _lastNoteOffX:Float = 0;
	static var _lastValidChecked:String = ''; //optimization
	static var _skinExistsCache:Map<String, Bool> = new Map();
	static var _modScopeExistsCache:Map<String, Bool> = new Map();
	static var _songArrowSkinCache:Map<String, String> = new Map();
	static var _atlasPrefixCache:Map<String, String> = new Map();
	static var _animFramesScratch:Array<flixel.graphics.frames.FlxFrame> = [];
	public static function clearSkinExistsCache()
	{
		_lastValidChecked = '';
		_skinExistsCache.clear();
		_modScopeExistsCache.clear();
		_songArrowSkinCache.clear();
		_atlasPrefixCache.clear();
	}
	public var originalHeight:Float = 6;
	public var correctionOffset:Float = 0; //dont mess with this
	public function reloadNote(texture:String = '', postfix:String = '', forceBaseRgbMask:Bool = false) {
		if(texture == null) texture = '';
		if(postfix == null) postfix = '';

		var skin:String = texture + postfix;
		var usedLegacyModSkin = false;
		if (forceBaseRgbMask)
		{
			skin = defaultNoteSkin + postfix;
			if (rgbShader != null) rgbShader.enabled = true;
		}
		else if(texture.length < 1)
		{
			skin = resolveSongArrowSkin();
			if(skin == null || skin.length < 1)
			{
				var legacyMod:String = resolveModLegacyDefaultSkin();
				if (legacyMod != null)
				{
					skin = legacyMod + postfix;
					usedLegacyModSkin = true;
					rgbShader.enabled = false;
				}
				else
				{
					skin = defaultNoteSkin + postfix;
				}
			}
		}
		else rgbShader.enabled = false;

		var animName:String = null;
		if(animation.curAnim != null) {
			animName = animation.curAnim.name;
		}

		var skinPixel:String = skin;
		var lastScaleY:Float = scale.y;
		var skinPostfix:String = (usedLegacyModSkin || forceBaseRgbMask) ? '' : getNoteSkinPostfix();
		var customSkin:String = skin + skinPostfix;
		var path = PlayState.isPixelStage ? 'pixelUI/' : '';
		var validScopeKey:String = #if MODS_ALLOWED '${Mods.currentModDirectory}|${Mods.onlineModCacheRoot}|${PlayState.isPixelStage}|$customSkin' #else '${PlayState.isPixelStage}|$customSkin' #end;
		var skinOk = (validScopeKey == _lastValidChecked);
		if (!skinOk)
		{
			var cachedOk:Null<Bool> = _skinExistsCache.get(validScopeKey);
			if (cachedOk != null)
			{
				skinOk = cachedOk;
			}
			else
			{
				skinOk = Paths.fileExists('images/' + path + customSkin + '.png', IMAGE);
				if (_skinExistsCache != null)
				{
					var cnt = 0;
					for (_ in _skinExistsCache.keys()) { cnt++; if (cnt > 512) break; }
					if (cnt > 512) _skinExistsCache.clear();
					_skinExistsCache.set(validScopeKey, skinOk);
				}
			}
			if (skinOk) _lastValidChecked = validScopeKey;
		}
		if (skinOk)
			skin = customSkin;
		else
			skinPostfix = '';

		var useVSliceScale = (!inEditor && states.PlayState.isVSliceActive());
		this.trackedScale = useVSliceScale
			? backend.ManiaUtil.getVSliceStrumScale(this.mania, PlayState.isPixelStage)
			: backend.ManiaUtil.getStrumScale(this.mania, PlayState.isPixelStage);

		if(PlayState.isPixelStage) {
			var nsPix = (!usedLegacyModSkin && !forceBaseRgbMask && (skinPixel == defaultNoteSkin || skinPixel == defaultNoteSkin + skinPostfix))
				? backend.NoteSkinUtil.getActiveFrames(true) : null;
			if(isSustainNote) {
				var graphic = (nsPix != null) ? backend.NoteSkinUtil.getActivePixelEndsGraphic() : null;
				if (graphic == null) graphic = Paths.image('pixelUI/' + skinPixel + 'ENDS' + skinPostfix);
				if (graphic == null && skinPostfix.length > 0)
					graphic = Paths.image('pixelUI/' + skinPixel + 'ENDS');
				if (graphic == null)
					graphic = Paths.image('pixelUI/' + defaultNoteSkin + 'ENDS' + skinPostfix);
				if (graphic == null)
					graphic = Paths.image('pixelUI/' + defaultNoteSkin + 'ENDS');
				if (graphic == null)
					graphic = Paths.image('pixelUI/NOTE_assetsENDS');
				if (nsPix != null && nsPix.isRawFullColor && rgbShader != null)
					rgbShader.enabled = false;
				else if (!usedLegacyModSkin && nsPix == null && skinPostfix.length == 0
					&& (skinPixel == defaultNoteSkin || skinPixel == 'NOTE_assets') && rgbShader != null
					&& !(PlayState.SONG != null && PlayState.SONG.disableNoteRGB))
					rgbShader.enabled = true;
				if (graphic != null && graphic.width >= 4 && graphic.height >= 2)
				{
					loadGraphic(graphic, true, Math.floor(graphic.width / 4), Math.floor(graphic.height / 2));
					originalHeight = graphic.height / 2;
				}
				else
				{
					makeGraphic(7, 6, 0xFFFFFFFF);
					originalHeight = 6;
				}
			} else {
				var graphic = (nsPix != null && nsPix.pixelGfx != null) ? nsPix.pixelGfx : Paths.image('pixelUI/' + skinPixel + skinPostfix);
				if (graphic == null && skinPostfix.length > 0)
					graphic = Paths.image('pixelUI/' + skinPixel);
				if (graphic == null)
					graphic = Paths.image('pixelUI/' + defaultNoteSkin + skinPostfix);
				if (graphic == null)
					graphic = Paths.image('pixelUI/' + defaultNoteSkin);
				if (graphic == null)
					graphic = Paths.image('pixelUI/NOTE_assets');
				if (nsPix != null && nsPix.pixelGfx != null && nsPix.isRawFullColor && rgbShader != null)
					rgbShader.enabled = false;
				else if (!usedLegacyModSkin && nsPix == null && skinPostfix.length == 0
					&& (skinPixel == defaultNoteSkin || skinPixel == 'NOTE_assets') && rgbShader != null
					&& !(PlayState.SONG != null && PlayState.SONG.disableNoteRGB))
					rgbShader.enabled = true;
				if (graphic != null && graphic.width >= 4 && graphic.height >= 5)
				{
					loadGraphic(graphic, true, Math.floor(graphic.width / 4), Math.floor(graphic.height / 5));
				}
				else
				{
					makeGraphic(17, 17, 0xFFFFFFFF);
				}
			}
			setGraphicSize(Std.int(Math.max(1, width * PlayState.daPixelZoom * this.trackedScale)));
			loadPixelNoteAnims();
			antialiasing = false;

			if(isSustainNote) {
				offsetX += _lastNoteOffX;
				_lastNoteOffX = (width - 7) * (PlayState.daPixelZoom * this.trackedScale / 2);
				offsetX -= _lastNoteOffX;
			}
		} else {
			var usedVSliceNote = false;
			if (!forceBaseRgbMask && (texture == null || texture.length == 0) && backend.VSliceModCompat.isActive())
			{
				var vsStyle:Dynamic = (vsliceNoteStyleId != null && vsliceNoteStyleId.length > 0)
					? backend.VSliceModCompat.getNoteStyleAssetsById(vsliceNoteStyleId)
					: backend.VSliceModCompat.getActiveNoteStyleAssets();
				if (!isSustainNote && vsStyle != null && vsStyle.noteAssetPath != null)
				{
					var vsFrames = Paths.getSparrowAtlas(Std.string(vsStyle.noteAssetPath));
					if (vsFrames != null)
					{
						frames = vsFrames;
						if (rgbShader != null) rgbShader.enabled = false;
						antialiasing = (vsStyle.noteIsPixel != true) && ClientPrefs.data.antialiasing;
						var nPrefs:Array<String> = cast vsStyle.notePrefixes;
						var nFpsArr:Array<Int> = (vsStyle.noteFps != null) ? cast vsStyle.noteFps : null;
						var nLoopArr:Array<Bool> = (vsStyle.noteLooped != null) ? cast vsStyle.noteLooped : null;
						for (ci in 0...colArray.length)
						{
							if (ci < nPrefs.length && nPrefs[ci] != null)
							{
								var nf:Int = (nFpsArr != null && ci < nFpsArr.length) ? nFpsArr[ci] : 24;
								var nl:Bool = (nLoopArr != null && ci < nLoopArr.length) ? nLoopArr[ci] : false;
								animation.addByPrefix(colArray[ci] + 'Scroll', nPrefs[ci], nf, nl);
							}
						}
						if (colArray.length > 0 && animation.exists(colArray[0] + 'Scroll'))
							animation.play(colArray[0] + 'Scroll', true);
						scale.set(1, 1);
						updateHitbox();
						var base4KScale:Float = PlayState.isPixelStage ? 1.0 : 0.7;
						var maniaRatio:Float = (this.trackedScale > 0 && base4KScale > 0) ? (this.trackedScale / base4KScale) : 1.0;
						var nScale:Float = vsStyle.noteScale != null ? Std.parseFloat(Std.string(vsStyle.noteScale)) : base4KScale;
						if (Math.isNaN(nScale) || nScale <= 0) nScale = base4KScale;
						setGraphicSize(Std.int(Math.max(1, width * nScale * maniaRatio)));
						updateHitbox();
						centerOffsets();
						centerOrigin();
						usedVSliceNote = true;
					}
				}
				else if (isSustainNote && vsStyle != null && vsStyle.holdAssetPath != null)
				{
					var vsHoldGfx = Paths.image(Std.string(vsStyle.holdAssetPath));
					if (vsHoldGfx != null && vsHoldGfx.width >= 8)
					{
						var colW = Math.floor(vsHoldGfx.width / 8);
						loadGraphic(vsHoldGfx, true, colW, vsHoldGfx.height);
						if (rgbShader != null) rgbShader.enabled = false;
						antialiasing = (vsStyle.noteIsPixel != true) && ClientPrefs.data.antialiasing;
						for (ci in 0...colArray.length)
						{
							animation.add(colArray[ci] + 'hold', [ci * 2]);
							animation.add(colArray[ci] + 'holdend', [ci * 2 + 1]);
						}
						var base4KScaleH:Float = PlayState.isPixelStage ? 1.0 : 0.7;
						var maniaRatioH:Float = (this.trackedScale > 0 && base4KScaleH > 0) ? (this.trackedScale / base4KScaleH) : 1.0;
						var hScale:Float = vsStyle.noteScale != null ? Std.parseFloat(Std.string(vsStyle.noteScale)) : base4KScaleH;
						if (Math.isNaN(hScale) || hScale <= 0) hScale = base4KScaleH;
						setGraphicSize(Std.int(Math.max(1, width * hScale * maniaRatioH)));
						updateHitbox();
						_usedVSliceHoldStrip = true;
						usedVSliceNote = true;
					}
				}
			}
			if (!usedVSliceNote)
			{
				var usedCustomNoteSkin = false;
				var skinLow:String = (skin != null) ? skin.toLowerCase() : '';
				var isDefaultNoteTex = (!usedLegacyModSkin && !forceBaseRgbMask && (skinLow.length == 0 || skinLow == defaultNoteSkin.toLowerCase() || skinLow.startsWith('noteskins/note_assets')));
				if (isDefaultNoteTex)
				{
					var nsData = backend.NoteSkinUtil.getActiveFrames(false);
					if (nsData != null && nsData.frames != null)
					{
						frames = nsData.frames;
						if (rgbShader != null)
							rgbShader.enabled = !nsData.isRawFullColor && !(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB));
						usedCustomNoteSkin = true;
					}
				}
				if (!usedCustomNoteSkin)
					frames = Paths.getSparrowAtlas(skin);
				if (frames == null)
				{
					var fbPostfix:String = getNoteSkinPostfix();
					if (fbPostfix.length > 0)
						frames = Paths.getSparrowAtlas(defaultNoteSkin + fbPostfix);
					if (frames == null)
						frames = Paths.getSparrowAtlas(defaultNoteSkin);
					if (frames != null && rgbShader != null)
						rgbShader.enabled = forceBaseRgbMask || !(ClientPrefs.isNoteRGBDisabled() || (PlayState.SONG != null && PlayState.SONG.disableNoteRGB));
				}
				if (frames == null)
					frames = Paths.getSparrowAtlas('NOTE_assets');
				loadNoteAnims();
				if(!isSustainNote)
				{
					centerOffsets();
					centerOrigin();
				}
			}
		}

		if(isSustainNote) {
			scale.y = lastScaleY;
		}
		updateHitbox();
		vsliceBaseScaleX = Math.NaN;
		vsliceBaseScaleY = Math.NaN;

		if(animName != null && animation != null && animation.exists(animName))
			animation.play(animName, true);
	}

	static function modFileExistsInActiveScopes(relPath:String):Bool
	{
		#if MODS_ALLOWED
		var cacheKey = '${Mods.currentModDirectory}|${Mods.onlineModCacheRoot}|${Mods.onlineStrictCacheOnly ? 1 : 0}|$relPath';
		var cached:Null<Bool> = _modScopeExistsCache.get(cacheKey);
		if (cached != null) return cached;
		var found = false;
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
		{
			if (FileSystem.exists(Mods.onlineModCacheRoot + relPath)) found = true;
			else if (Mods.onlineStrictCacheOnly)
			{
				_modScopeExistsCache.set(cacheKey, false);
				return false;
			}
		}
		if (!found)
		{
			for (mod in Mods.getGlobalMods())
				if (FileSystem.exists(Paths.mods('$mod/$relPath'))) { found = true; break; }
		}
		if (!found && Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && FileSystem.exists(Paths.mods(Mods.currentModDirectory + '/' + relPath)))
			found = true;
		if (!found && FileSystem.exists(Paths.mods(relPath)))
			found = true;
		var modCacheCnt = 0;
		for (_ in _modScopeExistsCache.keys()) { modCacheCnt++; if (modCacheCnt > 512) break; }
		if (modCacheCnt > 512) _modScopeExistsCache.clear();
		_modScopeExistsCache.set(cacheKey, found);
		return found;
		#else
		return false;
		#end
	}

	public static function resolveModLegacyDefaultSkin():Null<String>
	{
		#if MODS_ALLOWED
		var modernKey:String = PlayState.isPixelStage
			? ('images/pixelUI/' + defaultNoteSkin + '.png')
			: ('images/' + defaultNoteSkin + '.png');
		if (modFileExistsInActiveScopes(modernKey))
			return null;

		var legacyKey = PlayState.isPixelStage
			? 'images/pixelUI/NOTE_assets.png'
			: 'images/NOTE_assets.png';
		if (modFileExistsInActiveScopes(legacyKey))
			return 'NOTE_assets';
		#end
		return null;
	}

	public static function resolveSongArrowSkin():Null<String>
	{
		if (PlayState.SONG == null || PlayState.SONG.arrowSkin == null)
			return null;
		var raw = PlayState.SONG.arrowSkin.trim();
		if (raw.length < 1)
			return null;
		var scopeKey:String = #if MODS_ALLOWED '${Mods.currentModDirectory}|${Mods.onlineModCacheRoot}|${PlayState.isPixelStage ? 1 : 0}|${ClientPrefs.data.noteSkin}|$raw' #else '${PlayState.isPixelStage ? 1 : 0}|${ClientPrefs.data.noteSkin}|$raw' #end;
		var cached:String = _songArrowSkinCache.get(scopeKey);
		if (cached != null)
			return cached.length > 0 ? cached : null;
		var prefix = PlayState.isPixelStage ? 'images/pixelUI/' : 'images/';
		if (Paths.fileExists('$prefix$raw.png', IMAGE))
		{
			_songArrowSkinCache.set(scopeKey, raw);
			return raw;
		}
		var userPostfix:String = (ClientPrefs.data.noteSkin != ClientPrefs.defaultData.noteSkin)
			? ('-' + ClientPrefs.data.noteSkin.trim().toLowerCase().replace(' ', '_'))
			: '';
		if (userPostfix.length > 0 && Paths.fileExists('$prefix$raw$userPostfix.png', IMAGE))
		{
			_songArrowSkinCache.set(scopeKey, raw);
			return raw;
		}
		var songSkinCnt = 0;
		for (_ in _songArrowSkinCache.keys()) { songSkinCnt++; if (songSkinCnt > 512) break; }
		if (songSkinCnt > 512) _songArrowSkinCache.clear();
		_songArrowSkinCache.set(scopeKey, '');
		return null;
	}

	public static function hasModNoteSkinOverride():Bool
	{
		var songSkin:String = resolveSongArrowSkin();
		if (songSkin != null && songSkin.toLowerCase() != defaultNoteSkin.toLowerCase())
			return true;

		#if MODS_ALLOWED
		var checkKeys:Array<String> = PlayState.isPixelStage
			? ['images/pixelUI/' + defaultNoteSkin + '.png', 'images/pixelUI/NOTE_assets.png']
			: ['images/' + defaultNoteSkin + '.png', 'images/NOTE_assets.png'];

		for (ck in checkKeys)
			if (modFileExistsInActiveScopes(ck))
				return true;
		#end
		return false;
	}

	public static function getNoteSkinPostfix()
	{
		var skin = '';
		var hasCustomSkin:Bool = (ClientPrefs.data.noteSkin != null && ClientPrefs.data.noteSkin.trim().length > 0 && ClientPrefs.data.noteSkin != ClientPrefs.defaultData.noteSkin);
		var hostForcesColorless = (online.OnlineManager.isInMatch() && online.OnlineManager.matchHostColorlessNotes);
		if (hostForcesColorless && !hasModNoteSkinOverride())
			skin = '-nocolor';
		else if (hasCustomSkin)
			skin = '-' + ClientPrefs.data.noteSkin.trim().toLowerCase().replace(' ', '_');
		else if (online.OnlineManager.getEffectiveColorlessNotes() && !hasModNoteSkinOverride())
			skin = '-nocolor';
		return skin;
	}

	function loadNoteAnims() {
		if (noteData < 0 || animation == null || frames == null)
			return;

		var animSet = backend.ManiaUtil.getLaneAnimSet(this.mania, noteData);
		var colName:String = animSet.col;
		if (colName == null)
			return;

		var shaggyLetter:String = backend.ManiaUtil.getShaggyLetter(this.mania, noteData);

		if (isSustainNote)
		{
			attemptToAddAnimationByPrefix('purpleholdend', 'pruple end hold', 24, true); // this fixes some retarded typo from the original note .FLA
			addFirstAvailablePrefix(colName + 'holdend', [colName + ' hold end', shaggyLetter + ' tail', shaggyLetter + ' hold end'], 24, true);
			addFirstAvailablePrefix(colName + 'hold', [colName + ' hold piece', shaggyLetter + ' hold', shaggyLetter + ' hold piece'], 24, true);
		}
		else addFirstAvailablePrefix(colName + 'Scroll', [colName + '0', shaggyLetter + '0'], 24, true);

		setGraphicSize(Std.int(width * this.trackedScale));
		updateHitbox();
	}

	function addFirstAvailablePrefix(name:String, prefixes:Array<String>, framerate:Float = 24, doLoop:Bool = true):Bool
	{
		if (animation == null || prefixes == null) return false;
		var atlasKey:String = (frames != null && frames.parent != null && frames.parent.key != null) ? (frames.parent.key + '|' + name) : null;
		if (atlasKey != null)
		{
			var cachedPref:String = _atlasPrefixCache.get(atlasKey);
			if (cachedPref != null)
			{
				if (cachedPref.length == 0) return false;
				animation.addByPrefix(name, cachedPref, framerate, doLoop);
				return true;
			}
		}
		for (pref in prefixes)
		{
			if (pref == null || pref.length == 0) continue;
			_animFramesScratch.resize(0);
			@:privateAccess
			animation.findByPrefix(_animFramesScratch, pref);
			if (_animFramesScratch.length > 0)
			{
				if (atlasKey != null)
				{
					var apCnt = 0;
					for (_ in _atlasPrefixCache.keys()) { apCnt++; if (apCnt > 512) break; }
					if (apCnt > 512) _atlasPrefixCache.clear();
					_atlasPrefixCache.set(atlasKey, pref);
				}
				animation.addByPrefix(name, pref, framerate, doLoop);
				return true;
			}
		}
		if (atlasKey != null) _atlasPrefixCache.set(atlasKey, '');
		return false;
	}

	function loadPixelNoteAnims() {
		if (noteData < 0 || animation == null || graphic == null)
			return;

		var animSet = backend.ManiaUtil.getLaneAnimSet(this.mania, noteData);
		var colName:String = animSet.col;
		var dir:Int = animSet.dir;
		if (colName == null)
			return;

		if(isSustainNote)
		{
			animation.add(colName + 'holdend', [dir + 4], 24, true);
			animation.add(colName + 'hold', [dir], 24, true);
		} else animation.add(colName + 'Scroll', [dir + 4], 24, true);
	}

	function attemptToAddAnimationByPrefix(name:String, prefix:String, framerate:Float = 24, doLoop:Bool = true)
	{
		var animFrames = [];
		@:privateAccess
		animation.findByPrefix(animFrames, prefix); // adds valid frames to animFrames
		if(animFrames.length < 1) return;

		animation.addByPrefix(name, prefix, framerate, doLoop);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		var isOnline:Bool = (!inEditor && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch());
		var isMine:Bool = isOnline ? (mustPress == states.PlayState.instance.onlinePlaysAsBF()) : mustPress;
		var isLocalHuman = isMine || (isOnline && online.LocalCoopManager.isActiveInMatch());

		if (isLocalHuman)
		{
			canBeHit = (strumTime > Conductor.songPosition - (Conductor.safeZoneOffset * lateHitMult) &&
						strumTime < Conductor.songPosition + (Conductor.safeZoneOffset * earlyHitMult));

			if (strumTime < Conductor.songPosition - Conductor.safeZoneOffset && !wasGoodHit)
				tooLate = true;
		}
		else
		{
			canBeHit = false;

			if (!(isOnline && online.OnlineManager.hasRemoteOpponent()))
			{
				if (!wasGoodHit && strumTime <= Conductor.songPosition)
				{
					if(!isSustainNote || (prevNote.wasGoodHit && !ignoreNote))
						wasGoodHit = true;
				}
			}
		}

		if (tooLate && !inEditor)
		{
			if (alpha > 0.3)
				alpha = 0.3;
		}
	}

	override public function destroy()
	{
		vsliceTrail = null;
		super.destroy();
	}

	public function followStrumNote(myStrum:StrumNote, fakeCrochet:Float, songSpeed:Float = 1)
	{
		var ps = states.PlayState.instance;
		var vsliceNotesVis:Bool = (ps != null) ? (mustPress ? ps._vslicePlayerNotesVisible : ps._vsliceOppNotesVisible) : true;
		if (ps != null && !inEditor && myStrum != null && (!myStrum.visible || !vsliceNotesVis))
		{
			visible = false;
			_hiddenByStrum = true;
		}
		else if (_hiddenByStrum && !inEditor)
		{
			if (!isSustainNote || vsliceTrail == null)
				visible = true;
			_hiddenByStrum = false;
		}

		var strumX:Float = myStrum.x;
		var strumY:Float = myStrum.y;
		if (!inEditor && ps != null && states.PlayState.isVSliceActive())
		{
			var strumXOff = (!myStrum.visible || !vsliceNotesVis || myStrum.x < -150 || myStrum.x > FlxG.width + 150);
			if (strumXOff && !Math.isNaN(myStrum.vsliceBaseX))
				strumX = myStrum.vsliceBaseX;
			var strumYOff = (!myStrum.visible || !vsliceNotesVis || myStrum.y < -150 || myStrum.y > FlxG.height + 150);
			if (strumYOff && !Math.isNaN(myStrum.vsliceBaseY))
				strumY = myStrum.vsliceBaseY;
		}
		var strumAngle:Float = myStrum.angle;
		var strumAlpha:Float = myStrum.alpha;
		var strumDirection:Float = myStrum.direction;

		distance = (0.45 * (Conductor.songPosition - strumTime) * songSpeed * multSpeed);
		if (!myStrum.downScroll) distance *= -1;

		myStrum.syncDirectionTrig();
		if (copyAngle)
			angle = strumDirection - 90 + strumAngle + offsetAngle;

		if(copyAlpha)
		{
			var notesAlpha:Float = (ps != null && !inEditor) ? (mustPress ? ps._vslicePlayerNotesAlpha : ps._vsliceOppNotesAlpha) : 1.0;
			alpha = strumAlpha * multAlpha * notesAlpha;
		}

		if(copyX)
			x = strumX + offsetX + myStrum._cachedDirCos * distance;

		if(copyY)
		{
			y = strumY + offsetY + correctionOffset + myStrum._cachedDirSin * distance;
			if(myStrum.downScroll && isSustainNote)
			{
				var useVSliceScale = (!inEditor && states.PlayState.isVSliceActive());
				var stepScale:Float = PlayState.isPixelStage ? (this.trackedScale * 0.7) : this.trackedScale;
				var sWidth:Float = (!useVSliceScale && this.mania == 3) ? Note.swagWidth : (160 * stepScale);
				if(PlayState.isPixelStage)
				{
					y -= PlayState.daPixelZoom * 9.5 * this.trackedScale;
				}
				y -= (frameHeight * scale.y) - (sWidth / 2);
			}
		}
	}

	public function clipToStrumNote(myStrum:StrumNote)
	{
		var useVSliceScale = (!inEditor && states.PlayState.isVSliceActive());
		var stepScale:Float = PlayState.isPixelStage ? (this.trackedScale * 0.7) : this.trackedScale;
		var sWidth:Float = (!useVSliceScale && this.mania == 3) ? Note.swagWidth : (160 * stepScale);
		var center = myStrum.y + offsetY + sWidth / 2;
		var isMineClip:Bool = (!inEditor && states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch())
			? (mustPress == states.PlayState.instance.onlinePlaysAsBF() || online.LocalCoopManager.isActiveInMatch())
			: mustPress;
		if((isMineClip || !ignoreNote) && (wasGoodHit || (prevNote.wasGoodHit && !canBeHit)))
		{
			var swagRect:FlxRect = clipRect;
			if(swagRect == null) swagRect = new FlxRect(0, 0, frameWidth, frameHeight);

			if (myStrum.downScroll)
			{
				if(y - offset.y * scale.y + height >= center)
				{
					swagRect.width = frameWidth;
					swagRect.height = (center - y) / scale.y;
					swagRect.y = frameHeight - swagRect.height;
				}
			}
			else if (y + offset.y * scale.y <= center)
			{
				swagRect.y = (center - y) / scale.y;
				swagRect.width = width / scale.x;
				swagRect.height = (height / scale.y) - swagRect.y;
			}
			clipRect = swagRect;
		}
	}

	@:noCompletion
	override function set_clipRect(rect:FlxRect):FlxRect
	{
		clipRect = rect;

		if (frames != null)
			frame = frames.frames[animation.frameIndex];

		return rect;
	}
}
