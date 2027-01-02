package objects;

import backend.animation.PsychAnimationController;

import flixel.util.FlxSort;
import flixel.util.FlxDestroyUtil;

import openfl.utils.AssetType;
import openfl.utils.Assets;
import haxe.Json;

import backend.Song;
import states.stages.objects.TankmenBG;

typedef CharacterFile = {
	var animations:Array<AnimArray>;
	var image:String;
	var scale:Float;
	var sing_duration:Float;
	var healthicon:String;

	var position:Array<Float>;
	var camera_position:Array<Float>;

	var flip_x:Bool;
	var no_antialiasing:Bool;
	var healthbar_colors:Array<Int>;
	var vocals_file:String;
	@:optional var _editor_isPlayer:Null<Bool>;
}

typedef AnimArray = {
	var anim:String;
	var name:String;
	var fps:Int;
	var loop:Bool;
	var indices:Array<Int>;
	var offsets:Array<Int>;
	@:optional var animType:String;
	@:optional var sound:String;
}

#if flxanimate
@:access(flxanimate.animate.FlxAnim)
#end
class Character extends FlxSprite
{
	/**
	 * In case a character is missing, it will use this on its place
	**/
	public static final DEFAULT_CHARACTER:String = 'bf';

	public var animOffsets:Map<String, Array<Dynamic>>;
	public var animSounds:Map<String, String> = new Map();
	public var onlineSoundRootDir:String = '';
	static var _onlineCharSfxCache:Map<String, openfl.media.Sound> = new Map();
	static var _onlineCharSfxResolvedCache:Map<String, openfl.media.Sound> = new Map();
	static var _onlineCharSfxMissCache:Map<String, Bool> = new Map();
	static var _onlineCharRootCache:Map<String, String> = new Map();
	static var _onlineCharSfxCount:Int = 0;

	public static function clearOnlineCharSfxCache()
	{
		for (snd in _onlineCharSfxCache)
		{
			if (snd != null)
			{
				try
				{
					@:privateAccess if (snd.__buffer != null) Paths.disposeAudioBuffer(snd.__buffer);
				}
				catch (_:Dynamic) {}
			}
		}
		_onlineCharSfxCache.clear();
		_onlineCharSfxResolvedCache.clear();
		_onlineCharSfxMissCache.clear();
		_onlineCharRootCache.clear();
		_onlineCharSfxCount = 0;
	}
	public var debugMode:Bool = false;
	public var extraData:Map<String, Dynamic> = new Map<String, Dynamic>();

	public var isPlayer:Bool = false;
	public var curCharacter:String = DEFAULT_CHARACTER;

	public var holdTimer:Float = 0;
	public var heyTimer:Float = 0;
	public var specialAnim:Bool = false;
	public var animationNotes:Array<Dynamic> = [];
	public var stunned:Bool = false;
	public var singDuration:Float = 4; //Multiplier of how long a character holds the sing pose
	@:isVar public var idleSuffix(default, set):String = '';
	public var danceIdle:Bool = false; //Character use "danceLeft" and "danceRight" instead of "idle"
	public var skipDance:Bool = false;

	public var healthIcon:String = 'face';
	public var animationsArray:Array<AnimArray> = [];

	public var positionArray:Array<Float> = [0, 0];
	public var cameraPosition:Array<Float> = [0, 0];
	public var healthColorArray:Array<Int> = [255, 0, 0];

	public var missingCharacter:Bool = false;
	public var isStub:Bool = false;
	public var onlineSkinLocked:Bool = false;
	public var onlineVirtualCharacter:String = '';
	public var onlineMirrorOffsets:Bool = false;
	private var _mirrorIdleFrameW:Float = 0.0;
	private var _mirrorIdleOffX:Float = 0.0;
	private var _mirrorIdleOffY:Float = 0.0;
	private var _mirrorIdleAnimName:String = '';
	private var _mirrorAuthoredFlipX:Bool = false;
	private var _mirrorBasisReady:Bool = false;
	private var _mirrorAnimFrameW:Map<String, Float> = null;
	private var _mirrorLastFrameW:Float = -1.0;
	private var _mirrorLastEmoteFrame:flixel.graphics.frames.FlxFrame = null;
	public var onlineEmoteIdleOffX:Float = 0.0;
	public var onlineEmoteIdleOffY:Float = 0.0;
	public var onlineEmoteHasCustomIdleOff:Bool = false;
	public var missingText:FlxText;
	public var hasMissAnimations:Bool = false;
	public var vocalsFile:String = '';

	//Used on Character Editor
	public var imageFile:String = '';
	public var jsonScale:Float = 1;
	public var onlineScaleRatio:Float = 1.0;
	public var noAntialiasing:Bool = false;
	public var originalFlipX:Bool = false;
	public var editorIsPlayer:Null<Bool> = null;
	public var isVSliceChar:Bool = false;
	public var isVSliceMultiSparrow:Bool = false;
	public var ignoreExclusionPref:Array<String> = [];
	public var canPlayOtherAnims:Bool = true;
	public var vsliceNoAutoDance:Bool = false;
	public var vsliceBaseFrameWidth:Float = 0;
	public var vsliceBaseFrameHeight:Float = 0;
	public var vsliceScript:Dynamic = null;
	public var onPlayAnimCallback:String->Bool->Bool->Int->Void = null;
	private var _inVSlicePlayAnim:Bool = false;
	private var _vsliceSuperCalled:Bool = false;
	private var _vsliceAnimFinishFired:Bool = false;
	private var _lastVSliceScriptAnim:String = null;
	private var _lastVSliceScriptFrame:Int = -1;
	private var _shouldAlternate:Null<Bool> = null;
	private var _vsliceDanceEveryOverride:Bool = false;
	public var shouldAlternate(get, set):Null<Bool>;
	public var hasDanced(get, set):Bool;
	public var danceEvery(get, set):Int;
	public var globalOffsets:Array<Float> = [0.0, 0.0];
	public var originalPosition:FlxPoint = FlxPoint.get(0, 0);
	public var cameraFocusPoint:FlxPoint = FlxPoint.get(0, 0);
	public var vsliceStageCameraOffset:Array<Float> = [0.0, 0.0];
	public var vslicePositioned:Bool = false;
	public var vsliceAnimOffX:Float = 0.0;
	public var vsliceAnimOffY:Float = 0.0;
	public var vsliceHitboxWidth:Float = 0.0;
	public var vsliceHitboxHeight:Float = 0.0;
	public var vsliceProxyPadX:Float = 0.0;
	public var vsliceProxyPadY:Float = 0.0;
	private var _inVSliceDance:Bool = false;
	public var characterOrigin(get, never):FlxPoint;
	inline function get_characterOrigin():FlxPoint return getVSliceFeetOffset();

	override function set_x(value:Float):Float
	{
		if (vslicePositioned && !Math.isNaN(value) && value != this.x && cameraFocusPoint != null)
			cameraFocusPoint.x += (value - this.x);
		return super.set_x(value);
	}

	override function set_y(value:Float):Float
	{
		if (vslicePositioned && !Math.isNaN(value) && value != this.y && cameraFocusPoint != null)
			cameraFocusPoint.y += (value - this.y);
		return super.set_y(value);
	}

	private var _inVSliceUpdateHitbox:Bool = false;

	public function __vsliceSuperUpdateHitbox()
	{
		var prev:Bool = _inVSliceUpdateHitbox;
		_inVSliceUpdateHitbox = true;
		updateHitbox();
		_inVSliceUpdateHitbox = prev;
	}

	public function __vsliceSuperPlayAnimation(anim:String, ?restart:Bool = false, ?ignoreOther:Bool = false, ?reversed:Bool = false):Void
	{
		if (anim == null || anim.length == 0) return;
		var prevIn:Bool = _inVSlicePlayAnim;
		_inVSlicePlayAnim = true;
		_vsliceSuperCalled = true;
		playAnim(anim, restart == true, reversed == true, 0);
		if (ignoreOther == true)
		{
			specialAnim = true;
			vsliceNoAutoDance = true;
		}
		_inVSlicePlayAnim = prevIn;
	}

	public function __vsliceSuperDance(?force:Bool = false):Void
	{
		var prevIn:Bool = _inVSliceDance;
		_inVSliceDance = true;
		dance(force == true);
		_inVSliceDance = prevIn;
	}

	public function syncVSliceCustomUpdateHitbox()
	{
		if (!isVSliceChar || isAnimateAtlas || vsliceScript == null) return;
		var bw:Float = frameWidth;
		var bh:Float = frameHeight;
		if (frames != null && frames.numFrames > 0)
		{
			// Official Flixel set_frames() -> resetHelpers() initializes width/height/origin from frame 0
			// for both single-sparrow and combined multi-sparrow atlases; V-Slice characters that override
			// updateHitbox() to return early retain those frame-0 dimensions.
			var baseFrame = frames.getByIndex(0);
			if (baseFrame != null && baseFrame.sourceSize != null && baseFrame.sourceSize.x > 0 && baseFrame.sourceSize.y > 0)
			{
				bw = baseFrame.sourceSize.x;
				bh = baseFrame.sourceSize.y;
			}
		}
		if (bw > 0 && bh > 0)
		{
			width = bw;
			height = bh;
			vsliceHitboxWidth = width;
			vsliceHitboxHeight = height;
			offset.set(0, 0);
			origin.set(bw * 0.5, bh * 0.5);
		}
		updateHitbox();
		if (vslicePositioned)
			resetCameraFocusPoint();
	}

	override public function updateHitbox()
	{
		if (isVSliceChar && !_inVSliceUpdateHitbox && vsliceScript != null)
		{
			try
			{
				#if HSCRIPT_ALLOWED
				if (Std.isOfType(vsliceScript, psychlua.HScript) && (cast vsliceScript : psychlua.HScript).exists('updateHitbox'))
				{
					_inVSliceUpdateHitbox = true;
					(cast vsliceScript : psychlua.HScript).call('updateHitbox', []);
					_inVSliceUpdateHitbox = false;
					vsliceHitboxWidth = width;
					vsliceHitboxHeight = height;
					return;
				}
				#end
			}
			catch (_:Dynamic) { _inVSliceUpdateHitbox = false; }
		}
		#if flxanimate
		if (isVSliceChar && isAnimateAtlas)
		{
			var activeB = getActiveVSliceAtlasBounds();
			if (activeB != null && (activeB.width > 0 || activeB.height > 0))
			{
				width = Math.abs(scale.x) * activeB.width;
				height = Math.abs(scale.y) * activeB.height;
				vsliceHitboxWidth = width;
				vsliceHitboxHeight = height;
				origin.set(0, 0);
				applyVSliceCurrentOffset();
				return;
			}
		}
		#end
		super.updateHitbox();
		vsliceHitboxWidth = width;
		vsliceHitboxHeight = height;
	}

	public function getHealthIconId():String
	{
		return (healthIcon != null && healthIcon.length > 0) ? healthIcon : 'bf';
	}

	public function getCurrentAnimation():String
	{
		return getAnimationName();
	}

	public function resetCharacter(?resetScale:Bool = false)
	{
		if (resetScale == true)
		{
			var baseS:Float = (jsonScale > 0 && !Math.isNaN(jsonScale)) ? jsonScale : 1.0;
			scale.set(baseS, baseS);
			if (!isAnimateAtlas) updateHitbox();
			else origin.set(0, 0);
		}
		specialAnim = false;
		vsliceNoAutoDance = false;
		_atlasExplicitPaused = false;
		heyTimer = 0;
		holdTimer = 0;
		if (vsliceScript != null)
		{
			try
			{
				#if HSCRIPT_ALLOWED
				if (Std.isOfType(vsliceScript, psychlua.HScript) && (cast vsliceScript : psychlua.HScript).exists('resetCharacter'))
					(cast vsliceScript : psychlua.HScript).call('resetCharacter', []);
				#end
			}
			catch (_:Dynamic) {}
		}
	}

	public function setScale(newScale:Null<Float>)
	{
		var s:Float = (newScale != null && !Math.isNaN(newScale) && newScale > 0) ? newScale : ((jsonScale > 0 && !Math.isNaN(jsonScale)) ? jsonScale : 1.0);
		var oldFeet = getVSliceFeetOffset();
		var feetX:Float = x + oldFeet.x;
		var feetY:Float = y + oldFeet.y;
		oldFeet.put();

		scale.set(s, s);
		if (!isAnimateAtlas)
		{
			updateHitbox();
			if (isVSliceChar && frameWidth > 0 && frameHeight > 0)
			{
				vsliceBaseFrameWidth = frameWidth;
				vsliceBaseFrameHeight = frameHeight;
				centerOrigin();
			}
		}
		else
		{
			updateHitbox();
			origin.set(0, 0);
		}

		var newFeet = getVSliceFeetOffset();
		var gx:Float = (globalOffsets != null && globalOffsets.length > 0) ? globalOffsets[0] : 0.0;
		var gy:Float = (globalOffsets != null && globalOffsets.length > 1) ? globalOffsets[1] : 0.0;
		var wasPos:Bool = vslicePositioned;
		vslicePositioned = false;
		setPosition(feetX - newFeet.x + gx, feetY - newFeet.y + gy);
		vslicePositioned = wasPos;
		newFeet.put();
	}

	public function resetCameraFocusPoint()
	{
		var padOffX:Float = (!isVSliceChar && !isAnimateAtlas) ? (vsliceProxyPadX * Math.abs(scale.x)) : 0.0;
		var padOffY:Float = (!isVSliceChar && !isAnimateAtlas) ? (vsliceProxyPadY * Math.abs(scale.y)) : 0.0;
		var midX = originalPosition.x + padOffX + (vsliceHitboxWidth > 0 ? vsliceHitboxWidth : width) * 0.5;
		var midY = originalPosition.y + padOffY + (vsliceHitboxHeight > 0 ? vsliceHitboxHeight : height) * 0.5;
		#if flxanimate
		var activeFocusB = (isVSliceChar && isAnimateAtlas && atlas != null) ? getActiveVSliceAtlasBounds() : null;
		if (activeFocusB != null && (activeFocusB.width > 0 || activeFocusB.height > 0))
		{
			midX = originalPosition.x + (activeFocusB.width * 0.5) * Math.abs(scale.x);
			midY = originalPosition.y + (activeFocusB.height * 0.5) * Math.abs(scale.y);
		}
		else if (isVSliceChar && isAnimateAtlas && atlas != null && vsliceAtlasBounds != null)
		{
			var rawMidX = vsliceAtlasBounds.x + vsliceAtlasBounds.width * 0.5;
			var aMidX:Float = (flipX && atlas.fixedFlipWidth > 0) ? (atlas.fixedFlipWidth - rawMidX) : rawMidX;
			var aMidY = vsliceAtlasBounds.y + vsliceAtlasBounds.height * 0.5;
			midX = originalPosition.x + aMidX * Math.abs(scale.x);
			midY = originalPosition.y + aMidY * Math.abs(scale.y);
		}
		#end
		var rawCamX:Float = (cameraPosition != null && cameraPosition.length > 0 && Math.isFinite(cameraPosition[0])) ? cameraPosition[0] : 0.0;
		var rawCamY:Float = (cameraPosition != null && cameraPosition.length > 1 && Math.isFinite(cameraPosition[1])) ? cameraPosition[1] : 0.0;
		var camX:Float = (!isVSliceChar && isPlayer) ? -rawCamX : rawCamX;
		var stOffX:Float = (vsliceStageCameraOffset != null && vsliceStageCameraOffset.length > 0) ? vsliceStageCameraOffset[0] : 0.0;
		var stOffY:Float = (vsliceStageCameraOffset != null && vsliceStageCameraOffset.length > 1) ? vsliceStageCameraOffset[1] : 0.0;
		cameraFocusPoint.set(midX + camX, midY + rawCamY);

		if (vsliceScript != null)
		{
			try
			{
				#if HSCRIPT_ALLOWED
				if (Std.isOfType(vsliceScript, psychlua.HScript) && (cast vsliceScript : psychlua.HScript).exists('resetCameraFocusPoint'))
					(cast vsliceScript : psychlua.HScript).call('resetCameraFocusPoint', []);
				#end
			}
			catch (_:Dynamic) {}
		}
		cameraFocusPoint.x += stOffX;
		cameraFocusPoint.y += stOffY;
	}

	inline function get_shouldAlternate():Null<Bool> return _shouldAlternate;
	function set_shouldAlternate(value:Null<Bool>):Null<Bool>
	{
		_shouldAlternate = value;
		if (!settingCharacterUp)
			recalculateDanceIdle();
		return _shouldAlternate;
	}

	inline function get_hasDanced():Bool return danced;
	inline function set_hasDanced(value:Bool):Bool return danced = (value == true);

	inline function get_danceEvery():Int return danceEveryNumBeats;
	function set_danceEvery(value:Int):Int
	{
		_vsliceDanceEveryOverride = true;
		danceEveryNumBeats = (value > 0) ? value : 1;
		return danceEveryNumBeats;
	}

	function set_idleSuffix(value:String):String
	{
		var next:String = (value != null) ? value : '';
		if (idleSuffix == next) return idleSuffix;
		idleSuffix = next;
		if (!settingCharacterUp)
			recalculateDanceIdle();
		return idleSuffix;
	}

	public function resetVSliceDanceState()
	{
		_shouldAlternate = null;
		_vsliceDanceEveryOverride = false;
		specialAnim = false;
		vsliceNoAutoDance = false;
		_atlasExplicitPaused = false;
		idleSuffix = '';
		recalculateDanceIdle();
	}
	public var characterId(get, never):String;
	inline function get_characterId():String return curCharacter;
	#if flxanimate
	public var vsliceAtlasBounds:flixel.math.FlxRect = null;
	public var vsliceMainTimelineBounds:flixel.math.FlxRect = null;
	public var vsliceRootSymbol:flxanimate.animate.FlxSymbol = null;
	public var vsliceAnimIsSymbol:Map<String, Bool> = new Map();
	public var vsliceAnimSymbolName:Map<String, String> = new Map();
	public var vsliceSymbolBounds:Map<String, flixel.math.FlxRect> = new Map();
	public var vsliceMountedElements:Array<{spr:FlxSprite, relTx:Float, relTy:Float, relScaleX:Float, relScaleY:Float}> = null;
	#end
	public var vsliceNeneSpeaker:backend.VSliceModCompat.VSliceNeneSpeaker = null;
	private var _tankmanBloodyMode:Bool = false;

	public function attachVSliceNeneSpeaker()
	{
		if (vsliceNeneSpeaker == null)
			vsliceNeneSpeaker = new backend.VSliceModCompat.VSliceNeneSpeaker(this);
	}

	public function new(x:Float, y:Float, ?character:String = 'bf', ?isPlayer:Bool = false, ?skipLoad:Bool = false)
	{
		super(x, y);

		animation = new PsychAnimationController(this);

		animOffsets = new Map<String, Array<Dynamic>>();
		this.isPlayer = isPlayer;
		if (skipLoad)
		{
			isStub = true;
			curCharacter = (character != null && character.length > 0) ? character : DEFAULT_CHARACTER;
			healthIcon = 'face';
			healthColorArray = [161, 161, 161];
			vocalsFile = '';
			try
			{
				var characterPath = 'characters/$curCharacter.json';
				var path:String = Paths.getPath(characterPath, TEXT);
				var vsliceCharJson:Dynamic = null;
				if (backend.VSliceModCompat.onlineForceActive || backend.VSliceModCompat.isActive())
					vsliceCharJson = backend.VSliceModCompat.tryLoadCharacterJson(curCharacter);
				var parsed:Dynamic = (vsliceCharJson != null) ? vsliceCharJson : (Paths.anyExists(path) ? Json.parse(Paths.readText(path)) : null);
				if (parsed != null && Reflect.field(parsed, 'vocals_file') != null)
					vocalsFile = Std.string(Reflect.field(parsed, 'vocals_file'));
			}
			catch (_:Dynamic) {}
			makeGraphic(1, 1, 0x00000000);
			visible = false;
			active = false;
			skipDance = true;
			return;
		}
		changeCharacter(character);
		
		switch(curCharacter)
		{
			case 'pico-speaker':
				skipDance = true;
				loadMappedAnims();
				playAnim("shoot1");
			case 'pico-blazin', 'darnell-blazin':
				skipDance = true;
		}
	}

	public function enableOnlineMirrorOffsets()
	{
		var lowName:String = (curCharacter != null) ? curCharacter.toLowerCase() : '';
		var hasMissAnims = hasAnimation('singLEFTmiss') || hasAnimation('singRIGHTmiss')
			|| hasAnimation('singUPmiss') || hasAnimation('singDOWNmiss');
		// Many Psych mod BF / custom playable skins (e.g. BF CHARA, BF SansWF, miku-alt-player)
		var looksLikeBfChar = lowName.endsWith('-player')
			|| (originalFlipX && (lowName.startsWith('bf') || lowName.indexOf('boyfriend') >= 0));
		var authoredAsPlayer:Bool = looksLikeBfChar ? true
			: ((editorIsPlayer != null) ? (editorIsPlayer == true) : (hasMissAnims || originalFlipX));
		var inferredFlipFromAnims:Null<Bool> = null;
		if (animationsArray != null)
		{
			for (a in animationsArray)
			{
				if (a == null || a.anim == null || a.name == null) continue;
				var ak = Std.string(a.anim).trim().toLowerCase();
				var pn = Std.string(a.name).toLowerCase();
				var hasL = pn.indexOf('left') >= 0;
				var hasR = pn.indexOf('right') >= 0;
				if (ak == 'singleft' && hasL != hasR)
				{
					inferredFlipFromAnims = hasR;
					break;
				}
				if (ak == 'singright' && hasL != hasR)
				{
					inferredFlipFromAnims = hasL;
					break;
				}
			}
		}
		_mirrorAuthoredFlipX = (inferredFlipFromAnims != null) ? inferredFlipFromAnims : (originalFlipX != authoredAsPlayer);
		_mirrorAnimFrameW = new Map<String, Float>();
		var idleKey:String = hasAnimation('idle') ? 'idle' : (hasAnimation('danceLeft') ? 'danceLeft' : getAnimationName());
		var idleW:Float = (idleKey != null && idleKey.length > 0) ? measureAnimFirstFrameWidth(idleKey) : 0.0;
		#if flxanimate
		if (idleW <= 1.0 && isAnimateAtlas && atlas != null)
		{
			if (vsliceAtlasBounds == null)
				vsliceAtlasBounds = atlas.computeAnimateBounds();
			if (vsliceAtlasBounds != null && vsliceAtlasBounds.width > 1.0)
				idleW = vsliceAtlasBounds.width;
		}
		#end
		if (idleW <= 1.0)
			idleW = (frame != null && frame.sourceSize != null && frame.sourceSize.x > 1.0) ? frame.sourceSize.x : frameWidth;
		var idleDa = (idleKey != null) ? animOffsets.get(idleKey) : null;
		_mirrorIdleAnimName = (idleKey != null) ? idleKey : '';
		_mirrorIdleFrameW = idleW;
		_mirrorIdleOffX = (idleDa != null && idleDa.length > 0) ? idleDa[0] : 0.0;
		_mirrorIdleOffY = (idleDa != null && idleDa.length > 1) ? idleDa[1] : 0.0;
		onlineMirrorOffsets = true;
		_mirrorBasisReady = (idleW > 1.0);
	}

	public function normalizeOnlineSkinBaseOffsets(threshold:Float = 40.0):Bool
	{
		if (!onlineMirrorOffsets || isVSliceChar || isAnimateAtlas || !_mirrorBasisReady)
			return false;
		var baseOx:Float = _mirrorIdleOffX;
		var baseOy:Float = _mirrorIdleOffY;
		if (Math.abs(baseOx) <= threshold && Math.abs(baseOy) <= threshold)
			return false;
		var newOffsets:Map<String, Array<Dynamic>> = new Map();
		for (k => arr in animOffsets)
		{
			if (arr != null && arr.length >= 2)
				newOffsets.set(k, [Std.parseFloat(Std.string(arr[0])) - baseOx, Std.parseFloat(Std.string(arr[1])) - baseOy]);
			else if (arr != null && arr.length == 1)
				newOffsets.set(k, [Std.parseFloat(Std.string(arr[0])) - baseOx, -baseOy]);
			else
				newOffsets.set(k, arr);
		}
		animOffsets = newOffsets;
		_mirrorIdleOffX = 0.0;
		_mirrorIdleOffY = 0.0;
		if (onlineEmoteHasCustomIdleOff)
		{
			onlineEmoteIdleOffX -= baseOx * onlineScaleRatio;
			onlineEmoteIdleOffY -= baseOy * onlineScaleRatio;
		}
		var curAnim:String = getAnimationName();
		if (curAnim != null && curAnim.length > 0 && hasAnimation(curAnim))
			playAnim(curAnim, true);
		return true;
	}

	public inline function shouldMirrorLeftRightAnims():Bool
	{
		return onlineMirrorOffsets && (flipX != _mirrorAuthoredFlipX);
	}

	public function resolveMirroredSingAnim(animName:String):String
	{
		if (!shouldMirrorLeftRightAnims() || animName == null || animName.length < 8)
			return animName;
		var swapped:String = null;
		if (animName.startsWith('singLEFT'))
			swapped = 'singRIGHT' + animName.substr(8);
		else if (animName.startsWith('singRIGHT'))
			swapped = 'singLEFT' + animName.substr(9);
		if (swapped != null && hasAnimation(swapped))
			return swapped;
		return animName;
	}

	public static function playResolvedOnlineCharSound(sndName:String, rootDir:String, charId:String)
	{
		if (!ClientPrefs.data.onlineCharSounds || sndName == null) return;
		var clean = sndName.trim().replace('\\', '/');
		if (clean.length == 0) return;
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (clean.toLowerCase().startsWith('sounds/')) clean = clean.substr(7);
		if (clean.toLowerCase().endsWith('.ogg') || clean.toLowerCase().endsWith('.wav'))
			clean = clean.substr(0, clean.length - 4);
		if (clean.length == 0) return;

		var safeRoot:String = rootDir != null ? rootDir.trim().replace('\\', '/') : '';
		var safeChar:String = charId != null ? charId.trim() : '';
		var safeMod:String = Mods.currentModDirectory != null ? Mods.currentModDirectory.trim() : '';
		var resKey = (safeRoot + '|' + safeChar + '|' + safeMod + '|' + clean).toLowerCase();

		var hitSnd:openfl.media.Sound = _onlineCharSfxResolvedCache.get(resKey);
		if (hitSnd != null)
		{
			try { FlxG.sound.play(hitSnd, 0.72); } catch (_:Dynamic) {}
			return;
		}
		if (_onlineCharSfxMissCache.exists(resKey))
			return;

		if (_onlineCharSfxCount > 192)
		{
			_onlineCharSfxCache.clear();
			_onlineCharSfxResolvedCache.clear();
			_onlineCharSfxMissCache.clear();
			_onlineCharRootCache.clear();
			_onlineCharSfxCount = 0;
		}

		#if sys
		var absPath:String = null;
		var dirsToCheck:Array<String> = [];
		if (safeRoot.length > 0) dirsToCheck.push(safeRoot);
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.trim().length > 0) dirsToCheck.push(Mods.onlineModCacheRoot.trim());
		if (safeMod.length > 0)
			dirsToCheck.push(Paths.mods(safeMod));
		if (safeChar.length > 0)
		{
			var charRootKey = (safeChar + '|' + safeMod).toLowerCase();
			var cachedCharRoot:String = _onlineCharRootCache.get(charRootKey);
			if (cachedCharRoot == null)
			{
				var src = online.OnlineCharPreviewUtil.findSkinSourceAnywhere(safeChar, Mods.currentModDirectory);
				cachedCharRoot = (src != null && src.rootDir != null) ? src.rootDir.trim() : '';
				_onlineCharRootCache.set(charRootKey, cachedCharRoot);
			}
			if (cachedCharRoot.length > 0 && !dirsToCheck.contains(cachedCharRoot))
				dirsToCheck.push(cachedCharRoot);
		}
		for (d in dirsToCheck)
		{
			var cd = d.replace('\\', '/');
			while (cd.endsWith('/')) cd = cd.substr(0, cd.length - 1);
			for (ext in ['.ogg', '.wav'])
			{
				var p = online.OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cd, 'sounds/$clean$ext');
				if (p != null) { absPath = p; break; }
			}
			if (absPath != null) break;
		}
		if (absPath != null)
		{
			var cached = _onlineCharSfxCache.get(absPath);
			if (cached == null)
			{
				try
				{
					var buf = online.OnlineCharPreviewUtil.decodeAudioSafe(absPath);
					if (buf != null)
					{
						cached = openfl.media.Sound.fromAudioBuffer(buf);
						if (cached != null)
						{
							_onlineCharSfxCache.set(absPath, cached);
							_onlineCharSfxCount++;
						}
					}
				}
				catch (_:Dynamic) {}
			}
			if (cached != null)
			{
				_onlineCharSfxResolvedCache.set(resKey, cached);
				try { FlxG.sound.play(cached, 0.72); } catch (_:Dynamic) {}
				return;
			}
		}
		#end
		try
		{
			var assetSnd = Paths.sound(clean, false);
			if (assetSnd != null)
			{
				_onlineCharSfxResolvedCache.set(resKey, assetSnd);
				_onlineCharSfxCount++;
				FlxG.sound.play(assetSnd, 0.72);
				return;
			}
		}
		catch (_:Dynamic) {}
		_onlineCharSfxMissCache.set(resKey, true);
	}

	public function hasSingAnimSounds():Bool
	{
		if (animSounds == null) return false;
		for (animName => sndName in animSounds)
		{
			if (sndName == null || sndName.trim().length == 0) continue;
			if (isSingOrMissAnimName(animName))
				return true;
		}
		return false;
	}

	public static inline function isSingOrMissAnimName(animName:String):Bool
	{
		if (animName == null) return false;
		return animName.toLowerCase().startsWith('sing');
	}

	public function playAnimSound(animName:String, allowSingSounds:Bool = false)
	{
		if (!ClientPrefs.data.onlineCharSounds || animName == null || animSounds == null) return;
		if (!allowSingSounds && !isEmoteAnimName(animName)) return;
		var sndName:String = animSounds.get(animName);
		if (sndName == null)
		{
			var low = animName.toLowerCase();
			for (k => v in animSounds)
			{
				if (k.toLowerCase() == low) { sndName = v; break; }
			}
		}
		if (sndName == null || sndName.length == 0) return;
		playResolvedOnlineCharSound(sndName, onlineSoundRootDir, curCharacter);
	}

	public static inline function isEmoteAnimName(animName:String):Bool
	{
		if (animName == null || animName.length == 0) return false;
		var low = animName.toLowerCase();
		if (low.startsWith('idle') || low.startsWith('danceleft') || low.startsWith('danceright') || low.startsWith('sing'))
			return false;
		return true;
	}

	public function setOnlineEmoteIdleOffset(ox:Float, oy:Float)
	{
		onlineEmoteIdleOffX = ox;
		onlineEmoteIdleOffY = oy;
		onlineEmoteHasCustomIdleOff = true;
	}

	function getMirrorIdleFrame():flixel.graphics.frames.FlxFrame
	{
		if (isAnimateAtlas || animation == null || frames == null || frames.frames == null) return null;
		var key:String = (_mirrorIdleAnimName != null && _mirrorIdleAnimName.length > 0) ? _mirrorIdleAnimName : 'idle';
		var a = animation.getByName(key);
		if (a == null && key != 'idle') a = animation.getByName('idle');
		if (a == null) a = animation.getByName('danceLeft');
		if (a == null || a.frames == null || a.frames.length == 0) return null;
		var idx:Int = a.frames[0];
		return (idx >= 0 && idx < frames.frames.length) ? frames.frames[idx] : null;
	}

	public function clampOnlineEmoteOffset(idleOffX:Float, idleOffY:Float, maxDriftX:Float = 68.0, maxDriftY:Float = 58.0)
	{
		if (!onlineMirrorOffsets || isAnimateAtlas || isVSliceChar || frame == null) return;
		var curAnim:String = getAnimationName();
		if (curAnim == null || curAnim.length == 0) return;
		if (!isEmoteAnimName(curAnim))
			return;
		var idleFr = getMirrorIdleFrame();
		if (idleFr == null) return;

		var sx = Math.abs(scale.x);
		var sy = Math.abs(scale.y);
		if (sx <= 0.01) sx = 1.0;
		if (sy <= 0.01) sy = 1.0;

		var limX:Float = maxDriftX;
		var limY:Float = maxDriftY;

		inline function visMidX(fr:flixel.graphics.frames.FlxFrame):Float
		{
			var rot = (fr.angle != flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0);
			var fw:Float = (fr.frame != null) ? (rot ? fr.frame.height : fr.frame.width) : 0.0;
			var sw:Float = (fr.sourceSize != null && fr.sourceSize.x > 0) ? fr.sourceSize.x : fw;
			var oxFr:Float = (fr.offset != null) ? fr.offset.x : 0.0;
			var rawMid = oxFr + fw * 0.5;
			return flipX ? (sw - rawMid) : rawMid;
		}
		inline function visBotY(fr:flixel.graphics.frames.FlxFrame):Float
		{
			var rot = (fr.angle != flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0);
			var fh:Float = (fr.frame != null) ? (rot ? fr.frame.width : fr.frame.height) : 0.0;
			var oyFr:Float = (fr.offset != null) ? fr.offset.y : 0.0;
			return oyFr + fh;
		}

		var idleWorldX:Float = origin.x + (visMidX(idleFr) - origin.x) * sx - idleOffX;
		var idleWorldY:Float = origin.y + (visBotY(idleFr) - origin.y) * sy - idleOffY;
		var curWorldX:Float = origin.x + (visMidX(frame) - origin.x) * sx - offset.x;
		var curWorldY:Float = origin.y + (visBotY(frame) - origin.y) * sy - offset.y;

		var driftX:Float = curWorldX - idleWorldX;
		var driftY:Float = curWorldY - idleWorldY;
		if (driftX > limX) offset.x += (driftX - limX);
		else if (driftX < -limX) offset.x += (driftX + limX);
		if (driftY > limY) offset.y += (driftY - limY);
		else if (driftY < -limY) offset.y += (driftY + limY);
	}

	function measureAnimFirstFrameWidth(animName:String):Float
	{
		if (animName == null || animName.length == 0 || isAnimateAtlas) return 0.0;
		if (_mirrorAnimFrameW != null && _mirrorAnimFrameW.exists(animName))
			return _mirrorAnimFrameW.get(animName);
		var w = 0.0;
		if (animation != null)
		{
			var a = animation.getByName(animName);
			if (a != null && a.frames != null && a.frames.length > 0 && frames != null && frames.frames != null)
			{
				var fIdx:Int = a.frames[0];
				if (fIdx >= 0 && fIdx < frames.frames.length)
				{
					var fr = frames.frames[fIdx];
					if (fr != null)
					{
						w = (fr.sourceSize != null && fr.sourceSize.x > 0) ? fr.sourceSize.x : (fr.frame != null ? fr.frame.width : 0.0);
					}
				}
			}
		}
		if (w <= 0.0 && getAnimationName() == animName)
			w = (frame != null && frame.sourceSize != null && frame.sourceSize.x > 0) ? frame.sourceSize.x : frameWidth;
		if (_mirrorAnimFrameW != null && w > 0.0)
			_mirrorAnimFrameW.set(animName, w);
		return w;
	}

	public inline function isOnlineHorizontallyMirrored():Bool
	{
		return onlineMirrorOffsets && _mirrorBasisReady && !(isVSliceChar && isAnimateAtlas) && (flipX != _mirrorAuthoredFlipX) && _mirrorIdleFrameW > 1.0;
	}

	public inline function getLiveMirrorFrameWidth():Float
	{
		if (isAnimateAtlas || frame == null) return 0.0;
		return (frame.sourceSize != null && frame.sourceSize.x > 1.0)
			? frame.sourceSize.x
			: (frame.frame != null ? frame.frame.width : 0.0);
	}

	public function getEffectiveAnimOffsetX(animName:String):Float
	{
		var da = (animName != null) ? animOffsets.get(animName) : null;
		var rawX:Float = (da != null && da.length > 0) ? da[0] : 0.0;
		if (!isOnlineHorizontallyMirrored())
			return rawX;
		if (isAnimateAtlas)
			return _mirrorIdleOffX - (rawX - _mirrorIdleOffX);
		var curW = 0.0;
		if (getAnimationName() == animName)
			curW = getLiveMirrorFrameWidth();
		if (curW <= 1.0)
			curW = measureAnimFirstFrameWidth(animName);
		if (curW <= 1.0)
			return rawX;
		if (isVSliceChar)
			return _mirrorIdleOffX + (curW - _mirrorIdleFrameW) - (rawX - _mirrorIdleOffX);
		var baseS:Float = (jsonScale > 0.05 && Math.isFinite(jsonScale)) ? jsonScale : 1.0;
		return _mirrorIdleOffX + (curW - _mirrorIdleFrameW) * baseS - (rawX - _mirrorIdleOffX);
	}

	public function changeCharacter(character:String)
	{
		if (onlineSkinLocked)
		{
			if (character != null && character.length > 0)
				onlineVirtualCharacter = character;
			return;
		}
		settingCharacterUp = true;
		_shouldAlternate = null;
		_vsliceDanceEveryOverride = false;
		idleSuffix = '';
		animationsArray = [];
		animOffsets = [];
		animSounds = new Map();
		#if flxanimate
		if (atlas != null)
			atlas = FlxDestroyUtil.destroy(atlas);
		for (sb in vsliceSymbolBounds)
			if (sb != null) sb.put();
		vsliceSymbolBounds.clear();
		activeSecondaryAtlas = null;
		for (sa in secondaryAtlases)
			FlxDestroyUtil.destroy(sa);
		secondaryAtlases.clear();
		animToAtlasKey.clear();
		secondaryAtlasAlign.clear();
		isAnimateAtlas = false;
		#end
		curCharacter = character;
		var characterPath = 'characters/$character.json';

		var path:String = Paths.getPath(characterPath, TEXT);
		var vsliceCharJson:Dynamic = null;
		var _skinScopeActive:Bool = false;
		var _skinPsychJson:Dynamic = null;
		var _prevBypassMods:Bool = false;
		var _prevModDir:String = '';
		var _prevCacheRoot:String = '';
		var _prevStrictCache:Bool = false;
		var _prevAllowedManifest:Dynamic = null;
		var _prevVsForce:Bool = false;

		if (backend.VSliceModCompat.onlineForceActive)
			vsliceCharJson = backend.VSliceModCompat.tryLoadCharacterJson(character);
		if (vsliceCharJson == null && !Paths.anyExists(path))
		{
			if (backend.VSliceModCompat.isActive())
				vsliceCharJson = backend.VSliceModCompat.tryLoadCharacterJson(character);

			if (vsliceCharJson == null)
			{
				// alias fallback for misnamed mod charts (e.g. angry_agoti -> agoti-crazy) or case-variant filenames
				var aliases:Array<String> = switch (character.trim().toLowerCase())
				{
					case 'angry_agoti', 'angry-agoti': ['agoti-crazy', 'agoti_crazy', 'agoti-angry'];
					case 'agoti_crazy': ['agoti-crazy', 'angry_agoti'];
					default: [];
				};
				for (al in aliases)
				{
					var alPath = Paths.getPath('characters/$al.json', TEXT);
					if (Paths.anyExists(alPath))
					{
						path = alPath;
						vsliceCharJson = null;
						break;
					}
				}
				if (path == Paths.getPath(characterPath, TEXT) && vsliceCharJson == null)
				{
					#if sys
					if (character != DEFAULT_CHARACTER)
					{
						var skSrc = online.OnlineCharPreviewUtil.findSkinSourceAnywhere(character, backend.Mods.currentModDirectory, null, false);
						if (skSrc != null && (skSrc.kind == 'psych' || skSrc.kind == 'vslice') && skSrc.rootDir != null && skSrc.rootDir.length > 0 && skSrc.defPath != null && skSrc.defPath.length > 0 && sys.FileSystem.exists(skSrc.defPath))
						{
							var optSrc = online.OnlineCharPreviewUtil.resolveOptimizedSkinSource(skSrc, character, backend.Mods.currentModDirectory);
							if (optSrc != null && (optSrc.kind == 'psych' || optSrc.kind == 'vslice') && optSrc.rootDir != null && optSrc.rootDir.length > 0 && optSrc.defPath != null && optSrc.defPath.length > 0 && sys.FileSystem.exists(optSrc.defPath))
								skSrc = optSrc;
							var normRoot = skSrc.rootDir.replace('\\', '/');
							if (!normRoot.endsWith('/')) normRoot += '/';
							_prevBypassMods = Paths.bypassMods;
							_prevModDir = backend.Mods.currentModDirectory;
							_prevCacheRoot = backend.Mods.onlineModCacheRoot;
							_prevStrictCache = backend.Mods.onlineStrictCacheOnly;
							_prevAllowedManifest = backend.Mods.onlineManifestAllowed;
							_prevVsForce = backend.VSliceModCompat.onlineForceActive;
							_skinScopeActive = true;
							Paths.bypassMods = false;
							backend.Mods.currentModDirectory = skSrc.modFolder != null ? skSrc.modFolder : '';
							backend.Mods.onlineModCacheRoot = normRoot;
							backend.Mods.onlineStrictCacheOnly = false;
							backend.Mods.onlineManifestAllowed = null;
							backend.VSliceModCompat.onlineForceActive = (skSrc.kind == 'vslice');
							try
							{
								if (skSrc.kind == 'vslice')
									vsliceCharJson = backend.VSliceModCompat.tryLoadCharacterJson(skSrc.actualId);
								else
									_skinPsychJson = Json.parse(backend.CoolUtil.stripBom(sys.io.File.getContent(skSrc.defPath)));
								if (vsliceCharJson != null || _skinPsychJson != null)
									onlineSoundRootDir = skSrc.rootDir;
							}
							catch (_:Dynamic)
							{
								vsliceCharJson = null;
								_skinPsychJson = null;
							}
							if (vsliceCharJson == null && _skinPsychJson == null)
							{
								Paths.bypassMods = _prevBypassMods;
								backend.Mods.currentModDirectory = _prevModDir;
								backend.Mods.onlineModCacheRoot = _prevCacheRoot;
								backend.Mods.onlineStrictCacheOnly = _prevStrictCache;
								backend.Mods.onlineManifestAllowed = _prevAllowedManifest;
								backend.VSliceModCompat.onlineForceActive = _prevVsForce;
								_skinScopeActive = false;
							}
						}
					}
					#end
					if (vsliceCharJson == null && _skinPsychJson == null)
					{
						path = Paths.getSharedPath('characters/' + DEFAULT_CHARACTER + '.json'); //If a character couldn't be found, change him to BF just to prevent a crash
						missingCharacter = true;
						missingText = new FlxText(0, 0, 300, 'ERROR:\n$character.json', 16);
						missingText.alignment = CENTER;
					}
				}
			}
		}

		try
		{
			var finalCharJson:Dynamic = vsliceCharJson != null ? vsliceCharJson : (_skinPsychJson != null ? _skinPsychJson : Json.parse(Paths.readText(path)));
			if (vsliceCharJson == null && _skinPsychJson == null && backend.VSliceModCompat.isActive() && finalCharJson != null)
				backend.VSliceModCompat.applyCharacterMergePatches(character, finalCharJson);
			loadCharacterFile(finalCharJson);
		}
		catch(e:Dynamic)
		{
			trace('Error loading character file of "$character": $e');
		}
		if (_skinScopeActive)
		{
			Paths.bypassMods = _prevBypassMods;
			backend.Mods.currentModDirectory = _prevModDir;
			backend.Mods.onlineModCacheRoot = _prevCacheRoot;
			backend.Mods.onlineStrictCacheOnly = _prevStrictCache;
			backend.Mods.onlineManifestAllowed = _prevAllowedManifest;
			backend.VSliceModCompat.onlineForceActive = _prevVsForce;
		}

		skipDance = false;
		hasMissAnimations = hasAnimation('singLEFTmiss') || hasAnimation('singDOWNmiss') || hasAnimation('singUPmiss') || hasAnimation('singRIGHTmiss');
		recalculateDanceIdle();
		dance();

		#if flxanimate
		secondaryAtlasAlign.clear();
		for (sb in secondaryAtlasBounds)
			if (sb != null) sb.put();
		secondaryAtlasBounds.clear();
		#end

		if (!isAnimateAtlas && frameWidth > 0 && frameHeight > 0)
		{
			if (isVSliceChar)
			{
				updateHitbox();
				vsliceBaseFrameWidth = frameWidth;
				vsliceBaseFrameHeight = frameHeight;
				centerOrigin();
				applyVSliceCurrentOffset();
			}
			#if flxanimate
			else if (secondaryAtlases.keys().hasNext())
			{
				vsliceBaseFrameWidth = frameWidth;
				vsliceBaseFrameHeight = frameHeight;
				alignAllSecondaryAtlases();
			}
			#end
		}

		#if flxanimate
		if (vsliceAtlasBounds != null)
		{
			vsliceAtlasBounds.put();
			vsliceAtlasBounds = null;
		}
		if (vsliceMainTimelineBounds != null)
		{
			vsliceMainTimelineBounds.put();
			vsliceMainTimelineBounds = null;
		}
		for (sb in vsliceSymbolBounds)
			if (sb != null) sb.put();
		vsliceSymbolBounds.clear();
		if (isAnimateAtlas && atlas != null)
		{
			if (isVSliceChar)
			{
				// Official V-Slice (flixel-animate) computes union Timeline._bounds across all frames
				// using raw spritemap frame dimensions (no alpha trim, no stageInstance matrix) and shifts
				// rendering by (-bounds.x, -bounds.y) so width/height = bounds.width/height.
				vsliceRootSymbol = (atlas.anim != null) ? atlas.anim.curSymbol : null;
				vsliceMainTimelineBounds = atlas.computeAnimateTimelineBounds(true);
				var activeInitB = getActiveVSliceAtlasBounds();
				if (activeInitB != null && (activeInitB.width > 0 || activeInitB.height > 0))
				{
					vsliceAtlasBounds = flixel.math.FlxRect.get(0, 0, activeInitB.width, activeInitB.height);
					atlas.width = activeInitB.width;
					atlas.height = activeInitB.height;
					atlas.fixedFlipWidth = activeInitB.width;
					atlas.fixedFlipHeight = activeInitB.height;
					updateHitbox();
				}
				else
				{
					vsliceAtlasBounds = atlas.computeAnimateBounds(-1, true);
					if (vsliceAtlasBounds.width > 0 && vsliceAtlasBounds.height > 0)
					{
						atlas.width = vsliceAtlasBounds.width;
						atlas.height = vsliceAtlasBounds.height;
						if (atlas.fixedFlipWidth <= 0)
							atlas.fixedFlipWidth = vsliceAtlasBounds.width;
					}
				}
				if (secondaryAtlases.keys().hasNext())
					alignAllSecondaryAtlases();
			}
			else
			{
				vsliceAtlasBounds = atlas.computeAnimateBounds();
				if (vsliceAtlasBounds.width > 0 && vsliceAtlasBounds.height > 0)
				{
					atlas.width = vsliceAtlasBounds.width;
					atlas.height = vsliceAtlasBounds.height;
				}
			}
		}
		#end
	}

	public function loadCharacterFile(json:Dynamic)
	{
		isAnimateAtlas = false;
		isVSliceChar = (json.isVSliceChar == true);
		isVSliceMultiSparrow = (isVSliceChar && json.image != null && Std.string(json.image).contains(','));

		if (json.image == 'characters/gf/atlases/bfNew')
		{
			var legacyPath:String = Paths.getPath('images/' + json.image + '/Animation.json', TEXT);
			if (!Paths.anyExists(legacyPath, TEXT))
				json.image = 'characters/bfNew';
		}

		#if flxanimate
		var hasXmlAtlas = (!isVSliceChar && Paths.fileExists('images/' + json.image + '.xml', TEXT));
		var animToFind:String = Paths.getPath('images/' + json.image + '/Animation.json', TEXT);
		if (!hasXmlAtlas && Paths.anyExists(animToFind, TEXT))
			isAnimateAtlas = true;
		#end

		#if MODS_ALLOWED
		var _aliasedPicoBasic = false;
		if (backend.VSliceModCompat.isActive() && json != null && json.image != null)
		{
			var rawImg = Std.string(json.image);
			if (rawImg.indexOf('characters/Pico_FNF_assetss') >= 0
				&& backend.VSliceModCompat.findInActiveMods('images/characters/Pico_FNF_assetss.png') == null
				&& backend.VSliceModCompat.findInActiveMods('images/characters/Pico_Basic.png') != null
				&& backend.VSliceModCompat.findInActiveMods('images/characters/Pico_Basic.xml') != null)
			{
				json.image = rawImg.replace('characters/Pico_FNF_assetss', 'characters/Pico_Basic');
				_aliasedPicoBasic = true;
			}
		}
		#end

		scale.set(1, 1);
		updateHitbox();

		if(!isAnimateAtlas)
		{
			frames = Paths.getMultiAtlas(json.image.split(','));
			if(frames == null && curCharacter != DEFAULT_CHARACTER)
			{
				missingCharacter = true;
				missingText = new FlxText(0, 0, 300, 'ERROR:\n$curCharacter.json', 16);
				missingText.alignment = CENTER;
				var defaultPath:String = Paths.getSharedPath('characters/' + DEFAULT_CHARACTER + '.json');
				loadCharacterFile(Json.parse(Paths.readText(defaultPath)));
				return;
			}
		}
		#if flxanimate
		else
		{
			if (atlas != null) atlas = FlxDestroyUtil.destroy(atlas);
			atlas = new FlxAnimate();
			atlas.showPivot = false;
			try
			{
				Paths.loadAnimateAtlas(atlas, json.image);
			}
			catch(e:haxe.Exception)
			{
				FlxG.log.warn('Could not load atlas ${json.image}: $e');
				trace(e.stack);
			}
		}
		#end

		imageFile = json.image;
		jsonScale = json.scale;
		var clampOffX:Float = 0;
		var clampOffY:Float = 0;
		if (!isAnimateAtlas && frames != null && frames.parent != null)
		{
			var clampK:Float = Paths.getGraphicScaleRatio(frames.parent);
			if (clampK > 0.01 && clampK < 0.999)
			{
				jsonScale = json.scale / clampK;
				var invDelta = (1.0 - clampK) / clampK;
				clampOffX = Math.round(0.5 * frameWidth * invDelta);
				clampOffY = Math.round(0.5 * frameHeight * invDelta);
			}
		}
		if(jsonScale != 1) {
			scale.set(jsonScale, jsonScale);
			updateHitbox();
		}
		if (isAnimateAtlas)
			origin.set(0, 0);

		// positioning
		positionArray = json.position;
		if (isVSliceChar && positionArray != null && positionArray.length >= 2)
			globalOffsets = [positionArray[0] * 1.0, positionArray[1] * 1.0];
		cameraPosition = json.camera_position;

		// data
		healthIcon = json.healthicon;
		singDuration = json.sing_duration;
		flipX = (json.flip_x != isPlayer);
		healthColorArray = (json.healthbar_colors != null && json.healthbar_colors.length > 2) ? json.healthbar_colors : [161, 161, 161];
		vocalsFile = json.vocals_file != null ? json.vocals_file : '';
		originalFlipX = (json.flip_x == true);
		editorIsPlayer = json._editor_isPlayer;

		// antialiasing
		noAntialiasing = (json.no_antialiasing == true);
		antialiasing = ClientPrefs.data.antialiasing ? !noAntialiasing : false;

		// animations
		animationsArray = json.animations;
		if(animationsArray != null && animationsArray.length > 0) {
			#if flxanimate
			// pre-load secondary atlases so MultiAnimateAtlas animations that omit assetPath
			// (inheriting from the combined atlas pool in official V-Slice) can bind
			var secOrder:Array<String> = [];
			if (isVSliceChar && isAnimateAtlas)
			{
				for (anim in animationsArray)
				{
					var preSec:String = Reflect.hasField(anim, 'vsliceAssetPath') ? Std.string(Reflect.field(anim, 'vsliceAssetPath'))
						: (Reflect.hasField(anim, 'assetPath') ? Std.string(Reflect.field(anim, 'assetPath')) : null);
					if (preSec != null && preSec.length > 0 && !secondaryAtlases.exists(preSec))
					{
						var preAtlas:FlxAnimate = null;
						var loaded = backend.VSliceModCompat.loadDiskAnimateAtlas(preSec);
						if (loaded != null)
						{
							preAtlas = new FlxAnimate();
							preAtlas.showPivot = false;
							try
							{
								preAtlas.loadAtlasEx(loaded.graphic, loaded.spritemap, loaded.animJson);
								secondaryAtlases.set(preSec, preAtlas);
								secOrder.push(preSec);
							}
							catch (_:Dynamic) { preAtlas = null; }
						}
						else
						{
							var cleanPre:String = backend.VSliceModCompat.stripLibraryPrefix(preSec);
							var preAnimPath:String = Paths.getPath('images/' + cleanPre + '/Animation.json', TEXT);
							if (Paths.anyExists(preAnimPath, TEXT))
							{
								preAtlas = new FlxAnimate();
								preAtlas.showPivot = false;
								try
								{
									Paths.loadAnimateAtlas(preAtlas, cleanPre);
									secondaryAtlases.set(preSec, preAtlas);
									secOrder.push(preSec);
								}
								catch (_:Dynamic) { preAtlas = null; }
							}
						}
					}
				}
			}
			#end
			var symAnimCount = 0;
			var labelAnimCount = 0;
			#if flxanimate
			if (!isVSliceChar && isAnimateAtlas && atlas != null && atlas.anim != null)
			{
				for (a in animationsArray)
				{
					var aName = '' + a.name;
					var hasL:Bool = (atlas.anim.curSymbol != null && atlas.anim.getFrameLabel(aName) != null);
					var hasS:Bool = (atlas.anim.symbolDictionary != null && atlas.anim.symbolDictionary.exists(aName));
					if (hasL) labelAnimCount++;
					else if (hasS) symAnimCount++;
				}
			}
			#end
			for (anim in animationsArray) {
				var animAnim = '' + anim.anim;
				var animName = '' + anim.name;
				var animFps:Int = anim.fps;
				var animLoop = !!anim.loop; //Bruh
				var animIndices:Array<Int> = anim.indices;
				var secAssetPath:String = Reflect.hasField(anim, 'vsliceAssetPath') ? Std.string(Reflect.field(anim, 'vsliceAssetPath'))
					: (Reflect.hasField(anim, 'assetPath') ? Std.string(Reflect.field(anim, 'assetPath')) : null);

				#if flxanimate
				if ((secAssetPath == null || secAssetPath.length == 0) && isVSliceChar && isAnimateAtlas && atlas != null && atlas.anim != null && secOrder.length > 0)
				{
					var inMain:Bool = (atlas.anim.curSymbol != null && atlas.anim.getFrameLabel(animName) != null)
						|| (atlas.anim.symbolDictionary != null && atlas.anim.symbolDictionary.exists(animName));
					if (!inMain)
					{
						for (candKey in secOrder)
						{
							var candAtlas = secondaryAtlases.get(candKey);
							if (candAtlas == null || candAtlas.anim == null) continue;
							var hasInSec:Bool = (candAtlas.anim.curSymbol != null && candAtlas.anim.getFrameLabel(animName) != null)
								|| (candAtlas.anim.symbolDictionary != null && candAtlas.anim.symbolDictionary.exists(animName));
							if (hasInSec)
							{
								secAssetPath = candKey;
								break;
							}
						}
					}
				}
				if (secAssetPath != null && secAssetPath.length > 0)
				{
					var secAtlas:FlxAnimate = secondaryAtlases.get(secAssetPath);
					if (secAtlas == null)
					{
						var loaded = backend.VSliceModCompat.loadDiskAnimateAtlas(secAssetPath);
						if (loaded != null)
						{
							secAtlas = new FlxAnimate();
							secAtlas.showPivot = false;
							try
							{
								secAtlas.loadAtlasEx(loaded.graphic, loaded.spritemap, loaded.animJson);
								secondaryAtlases.set(secAssetPath, secAtlas);
							}
							catch (_:Dynamic) { secAtlas = null; }
						}
						else
						{
							var cleanSec:String = backend.VSliceModCompat.stripLibraryPrefix(secAssetPath);
							var secAnimPath:String = Paths.getPath('images/' + cleanSec + '/Animation.json', TEXT);
							if (Paths.anyExists(secAnimPath, TEXT))
							{
								secAtlas = new FlxAnimate();
								secAtlas.showPivot = false;
								try
								{
									Paths.loadAnimateAtlas(secAtlas, cleanSec);
									secondaryAtlases.set(secAssetPath, secAtlas);
								}
								catch (_:Dynamic) { secAtlas = null; }
							}
						}
					}
					if (secAtlas != null && secAtlas.anim != null)
					{
						var labelKf = (secAtlas.anim.curSymbol != null) ? secAtlas.anim.getFrameLabel(animName) : null;
						if (labelKf != null && secAtlas.anim.stageInstance != null && secAtlas.anim.stageInstance.symbol != null)
						{
							if (animIndices != null && animIndices.length > 0)
							{
								var resolvedIndices:Array<Int> = [for (idx in animIndices) labelKf.index + idx];
								secAtlas.anim.addBySymbolIndices(animAnim, secAtlas.anim.stageInstance.symbol.name, resolvedIndices, animFps, animLoop);
							}
							else
								secAtlas.anim.addByFrameLabel(animAnim, animName, animFps, animLoop);
						}
						else if (animIndices != null && animIndices.length > 0)
							secAtlas.anim.addBySymbolIndices(animAnim, animName, animIndices, animFps, animLoop);
						else
							secAtlas.anim.addBySymbol(animAnim, animName, animFps, animLoop);
						animToAtlasKey.set(animAnim, secAssetPath);
					}
				}
				else
				#end
				if(!isAnimateAtlas)
				{
					if(animIndices != null && animIndices.length > 0)
						animation.addByIndices(animAnim, animName, animIndices, "", animFps, animLoop);
					else
						animation.addByPrefix(animAnim, animName, animFps, animLoop);
				}
				#if flxanimate
				else
				{
					// standard Psych texture atlases (e.g. bfNew) and V-Slice "animType": "symbol" animations
					// author offsets against symbols in symbolDictionary, whereas default V-Slice atlases prefer frame labels
					var explicitAnimType:String = (anim.animType != null) ? Std.string(anim.animType).toLowerCase().trim() : '';
					var hasSymDict:Bool = (atlas.anim.symbolDictionary != null && atlas.anim.symbolDictionary.exists(animName));
					var labelKf = (atlas.anim.curSymbol != null) ? atlas.anim.getFrameLabel(animName) : null;
					var preferSym:Bool = (explicitAnimType == 'symbol') ? hasSymDict
						: ((explicitAnimType == 'framelabel') ? (labelKf == null && hasSymDict)
							: ((!isVSliceChar && symAnimCount > labelAnimCount && hasSymDict) || (labelKf == null && hasSymDict)));
					if(!preferSym && labelKf != null && atlas.anim.stageInstance != null && atlas.anim.stageInstance.symbol != null)
					{
						vsliceAnimIsSymbol.set(animAnim, false);
						// avoid clobbering an existing symbolDictionary entry of the same name
						var symKey:String = animAnim;
						if (atlas.anim.symbolDictionary != null)
						{
							while (atlas.anim.symbolDictionary.exists(symKey))
								symKey = '__flxanim_' + symKey;
						}
						if (animIndices != null && animIndices.length > 0)
						{
							var resolvedIndices:Array<Int> = [for (idx in animIndices) labelKf.index + idx];
							atlas.anim.addBySymbolIndices(symKey, atlas.anim.stageInstance.symbol.name, resolvedIndices, animFps, animLoop);
						}
						else
							atlas.anim.addByFrameLabel(symKey, animName, animFps, animLoop);
						if (symKey != animAnim && atlas.anim.animsMap != null)
						{
							var added = atlas.anim.animsMap.get(symKey);
							if (added != null)
							{
								atlas.anim.animsMap.set(animAnim, added);
								atlas.anim.animsMap.remove(symKey);
							}
						}
					}
					else
					{
						vsliceAnimIsSymbol.set(animAnim, hasSymDict);
						if (hasSymDict) vsliceAnimSymbolName.set(animAnim, animName);
						if(animIndices != null && animIndices.length > 0)
							atlas.anim.addBySymbolIndices(animAnim, animName, animIndices, animFps, animLoop);
						else
							atlas.anim.addBySymbol(animAnim, animName, animFps, animLoop);
					}
				}
				#end

				if(anim.offsets != null && anim.offsets.length > 1) addOffset(anim.anim, anim.offsets[0] - clampOffX, anim.offsets[1] - clampOffY);
				else addOffset(anim.anim, -clampOffX, -clampOffY);
				if (anim.sound != null && anim.sound.trim().length > 0)
					animSounds.set(anim.anim, anim.sound.trim());
			}
		}
		#if MODS_ALLOWED
		if (_aliasedPicoBasic && animOffsets.exists('singDOWN'))
		{
			var sdOff = animOffsets.get('singDOWN');
			if (sdOff != null && sdOff.length >= 2 && Math.round(sdOff[0] + clampOffX) == 200 && Math.round(sdOff[1] + clampOffY) == -70)
			{
				// re-anchor psych's Pico_FNF_assetss offsets onto V-Slice Pico_Basic frame geometry
				if (flipX)
				{
					if (animOffsets.exists('singLEFT')) addOffset('singLEFT', 65 - clampOffX, 0 - clampOffY);
					addOffset('singDOWN', -34 - clampOffX, -81 - clampOffY);
					if (animOffsets.exists('singUP')) addOffset('singUP', -20 - clampOffX, 30 - clampOffY);
					if (animOffsets.exists('singRIGHT')) addOffset('singRIGHT', -78 - clampOffX, -7 - clampOffY);
				}
				else
				{
					if (animOffsets.exists('singLEFT')) addOffset('singLEFT', 71 - clampOffX, 0 - clampOffY);
					addOffset('singDOWN', 205 - clampOffX, -81 - clampOffY);
					if (animOffsets.exists('singUP')) addOffset('singUP', -5 - clampOffX, 30 - clampOffY);
					if (animOffsets.exists('singRIGHT')) addOffset('singRIGHT', -48 - clampOffX, -7 - clampOffY);
				}
			}
		}
		#end
		#if flxanimate
		if(isAnimateAtlas) copyAtlasValues();
		#end
		comboNoteCounts = findCountAnimations('combo');
		dropNoteCounts = findCountAnimations('drop');
		//trace('Loaded file to character ' + curCharacter);
	}

	public var comboNoteCounts:Array<Int> = [];
	public var dropNoteCounts:Array<Int> = [];

	function findCountAnimations(prefix:String):Array<Int>
	{
		var result:Array<Int> = [];
		if (animOffsets == null) return result;
		for (anim in animOffsets.keys())
		{
			if (anim != null && anim.startsWith(prefix) && hasAnimation(anim))
			{
				var n:Null<Int> = Std.parseInt(anim.substr(prefix.length));
				if (n != null && !result.contains(n))
					result.push(n);
			}
		}
		result.sort(function(a:Int, b:Int):Int return a - b);
		return result;
	}

	public function playComboAnimation(comboCount:Int)
	{
		var comboAnim = 'combo' + comboCount;
		if (hasAnimation(comboAnim))
			playAnim(comboAnim, true);
	}

	public function playComboDropAnimation(comboCount:Int)
	{
		var dropAnim:String = null;
		for (count in dropNoteCounts)
		{
			if (comboCount >= count)
				dropAnim = 'drop' + count;
		}
		if (dropAnim != null && hasAnimation(dropAnim))
			playAnim(dropAnim, true);
	}

	override function update(elapsed:Float)
	{
		if (!exists || !alive)
		{
			super.update(elapsed);
			return;
		}
		if(isAnimateAtlas && atlas != null) atlas.update(elapsed);
		#if flxanimate
		if(activeSecondaryAtlas != null) activeSecondaryAtlas.update(elapsed);
		if(vsliceMountedElements != null) syncVSliceMountedElements();
		#end
		if(vsliceNeneSpeaker != null) vsliceNeneSpeaker.syncToOwner();

		if(debugMode || (activeSecondaryAtlas == null && ((!isAnimateAtlas && animation.curAnim == null) || (isAnimateAtlas && (atlas == null || atlas.anim.curInstance == null || atlas.anim.curSymbol == null)))))
		{
			super.update(elapsed);
			return;
		}

		if(heyTimer > 0)
		{
			var rate:Float = (PlayState.instance != null ? PlayState.instance.playbackRate : 1.0);
			heyTimer -= elapsed * rate;
			if(heyTimer <= 0)
			{
				var anim:String = getAnimationName();
				if(specialAnim && (anim == 'hey' || anim == 'cheer'))
				{
					specialAnim = false;
		_atlasExplicitPaused = false;
					dance();
				}
				heyTimer = 0;
			}
		}
		else if(isAnimationFinished())
		{
			if(!_vsliceAnimFinishFired && vsliceScript != null && vsliceScript.interp != null)
			{
				_vsliceAnimFinishFired = true;
				try
				{
					if (vsliceScript.exists('onAnimationFinished'))
						vsliceScript.call('onAnimationFinished', [getAnimationName()]);
				}
				catch (e:Dynamic) {}
			}
			if(specialAnim)
			{
				var vsliceHoldLastPose:Bool = (states.PlayState.instance != null && states.PlayState.instance.inCutscene && isVSliceChar);
				#if HSCRIPT_ALLOWED
				if (!vsliceHoldLastPose && isVSliceChar && psychlua.HScript.isCharacterOtherAnimsBlocked(this))
					vsliceHoldLastPose = true;
				#end
				if (!vsliceHoldLastPose)
				{
					var keepVSliceEndPose:Bool = vsliceNoAutoDance;
					specialAnim = false;
					vsliceNoAutoDance = false;
					_atlasExplicitPaused = false;
					if (!keepVSliceEndPose)
						dance();
				}
			}
			else if (getAnimationName().endsWith('miss'))
			{
				dance();
				finishAnimation();
			}
		}

		switch(curCharacter)
		{
			case 'pico-speaker':
				if(animationNotes.length > 0 && Conductor.songPosition > animationNotes[0][0])
				{
					var noteData = 1;
					if(animationNotes[0][1] > 2) noteData = 3;

					noteData += FlxG.random.int(0, 1);
					playAnim('shoot' + noteData, true);
					animationNotes.shift();
				}
				if(isAnimationFinished()) playAnim(getAnimationName(), false, false, animation.curAnim.frames.length - 3);
		}

		if (getAnimationName().startsWith('sing')) holdTimer += elapsed;
		else if(isPlayer) holdTimer = 0;

		if (!isPlayer && holdTimer >= Conductor.stepCrochet * (0.0011 #if FLX_PITCH / (FlxG.sound.music != null ? FlxG.sound.music.pitch : 1) #end) * singDuration)
		{
			dance();
			holdTimer = 0;
		}

		if (isAnimationFinished())
		{
			var name:String = getAnimationName();
			if (name != null)
			{
				if (name != _cachedLoopSrc)
				{
					_cachedLoopSrc = name;
					_cachedLoopTarget = '$name-loop';
				}
				if (hasAnimation(_cachedLoopTarget) && (isAnimateAtlas || animation.exists(_cachedLoopTarget)))
					playAnim(_cachedLoopTarget);
			}
		}

		// Call onUpdate on V-Slice character scripts so they can track position etc.
		if (vsliceScript != null && vsliceScript.interp != null)
		{
			try
			{
				if (vsliceScript.exists('onAnimationFrame'))
				{
					var curAName:String = getAnimationName();
					var curFr = -1;
					#if flxanimate
					if (activeSecondaryAtlas != null && activeSecondaryAtlas.anim != null)
						curFr = activeSecondaryAtlas.anim.curFrame;
					else if (isAnimateAtlas && atlas != null && atlas.anim != null)
						curFr = atlas.anim.curFrame;
					else
					#end
					if (animation != null && animation.curAnim != null)
						curFr = animation.curAnim.curFrame;

					if (curAName != null && curFr >= 0)
					{
						if (curAName != _lastVSliceScriptAnim)
						{
							_lastVSliceScriptAnim = curAName;
							_lastVSliceScriptFrame = curFr;
							vsliceScript.call('onAnimationFrame', ([curAName, curFr, curFr] : Array<Dynamic>));
						}
						else if (curFr != _lastVSliceScriptFrame)
						{
							if (curFr > _lastVSliceScriptFrame && (curFr - _lastVSliceScriptFrame) <= 8)
							{
								for (fIdx in (_lastVSliceScriptFrame + 1)...(curFr + 1))
									vsliceScript.call('onAnimationFrame', ([curAName, fIdx, fIdx] : Array<Dynamic>));
							}
							else
							{
								vsliceScript.call('onAnimationFrame', ([curAName, curFr, curFr] : Array<Dynamic>));
							}
							_lastVSliceScriptFrame = curFr;
						}
					}
				}
				if (vsliceScript.exists('onUpdate'))
					vsliceScript.call('onUpdate', [elapsed]);
			}
			catch (e:Dynamic) {}
		}

		super.update(elapsed);

		// Keep mirrored characters locked in place when an animation changes canvas width mid-flight
		// (e.g. gatling's hit / GatTRASHED jumping from frameWidth 416 -> 1204 on frame 2)
		if (isOnlineHorizontallyMirrored() && _lastPlayedAnimation != null)
		{
			var liveFW:Float = getLiveMirrorFrameWidth();
			if (liveFW > 1.0 && Math.abs(liveFW - _mirrorLastFrameW) > 0.5)
			{
				_mirrorLastFrameW = liveFW;
				if (hasAnimation(_lastPlayedAnimation))
				{
					var daOffset = animOffsets.get(_lastPlayedAnimation);
					var effOffX:Float = getEffectiveAnimOffsetX(_lastPlayedAnimation);
					if (isVSliceChar || useVSliceSparrowOffsetModel())
						setVSliceOffset(effOffX, (daOffset != null && daOffset.length >= 2) ? daOffset[1] : vsliceAnimOffY);
					else
					{
						var effOffY:Float = (daOffset != null && daOffset.length >= 2) ? (daOffset[1] * onlineScaleRatio) : offset.y;
						offset.set(effOffX * onlineScaleRatio, effOffY);
					}
				}
			}
		}
		if (onlineMirrorOffsets && !isAnimateAtlas && !isVSliceChar && !useVSliceSparrowOffsetModel() && _lastPlayedAnimation != null
			&& isEmoteAnimName(_lastPlayedAnimation)
			&& frame != null && frame != _mirrorLastEmoteFrame)
		{
			_mirrorLastEmoteFrame = frame;
			if (!onlineEmoteHasCustomIdleOff && hasAnimation(_lastPlayedAnimation))
			{
				var daOffE = animOffsets.get(_lastPlayedAnimation);
				var effOffXE:Float = getEffectiveAnimOffsetX(_lastPlayedAnimation);
				var effOffYE:Float = (daOffE != null && daOffE.length >= 2) ? daOffE[1] : 0.0;
				offset.set(effOffXE * onlineScaleRatio, effOffYE * onlineScaleRatio);
			}
			var refOx:Float = onlineEmoteHasCustomIdleOff ? onlineEmoteIdleOffX : (_mirrorIdleOffX * onlineScaleRatio);
			var refOy:Float = onlineEmoteHasCustomIdleOff ? onlineEmoteIdleOffY : (_mirrorIdleOffY * onlineScaleRatio);
			clampOnlineEmoteOffset(refOx, refOy);
		}
	}

	inline public function isAnimationNull():Bool
	{
		#if flxanimate
		if (activeSecondaryAtlas != null) return (activeSecondaryAtlas.anim.curInstance == null || activeSecondaryAtlas.anim.curSymbol == null);
		#end
		return !isAnimateAtlas ? (animation.curAnim == null) : (atlas.anim.curInstance == null || atlas.anim.curSymbol == null);
	}

	var _lastPlayedAnimation:String = '';
	var _cachedLoopSrc:String = null;
	var _cachedLoopTarget:String = null;
	inline public function getAnimationName():String
	{
		return (_lastPlayedAnimation != null) ? _lastPlayedAnimation : '';
	}

	public function isAnimationFinished():Bool
	{
		if(isAnimationNull()) return false;
		#if flxanimate
		if (activeSecondaryAtlas != null) return activeSecondaryAtlas.anim.finished;
		#end
		return !isAnimateAtlas ? animation.curAnim.finished : atlas.anim.finished;
	}

	public function finishAnimation()
	{
		if(isAnimationNull()) return;

		#if flxanimate
		if (activeSecondaryAtlas != null) { activeSecondaryAtlas.anim.curFrame = activeSecondaryAtlas.anim.length - 1; return; }
		#end
		if(!isAnimateAtlas) animation.curAnim.finish();
		else atlas.anim.curFrame = atlas.anim.length - 1;
	}

	public function hasAnimation(anim:String):Bool
	{
		if (!animOffsets.exists(anim)) return false;
		#if flxanimate
		if (animToAtlasKey != null && animToAtlasKey.exists(anim)) return true;
		#end
		if (!isAnimateAtlas && !isStub && animation != null && frames != null)
			return animation.getByName(anim) != null;
		return true;
	}

	private var _atlasExplicitPaused:Bool = false;
	public var animPaused(get, set):Bool;
	private function get_animPaused():Bool
	{
		if(isAnimationNull()) return false;
		#if flxanimate
		if (activeSecondaryAtlas != null || isAnimateAtlas) return _atlasExplicitPaused;
		#end
		return animation.curAnim.paused;
	}
	private function set_animPaused(value:Bool):Bool
	{
		if(isAnimationNull()) return value;
		_atlasExplicitPaused = value;
		#if flxanimate
		if (activeSecondaryAtlas != null)
		{
			if(value) activeSecondaryAtlas.pauseAnimation();
			else activeSecondaryAtlas.resumeAnimation();
			return value;
		}
		#end
		if(!isAnimateAtlas) animation.curAnim.paused = value;
		else
		{
			if(value) atlas.pauseAnimation();
			else atlas.resumeAnimation();
		}

		return value;
	}

	public var danced:Bool = false;

	/**
	 * FOR GF DANCING SHIT
	 */
	public function dance(?force:Bool = false)
	{
		if (isStub) return;
		if (!force && !isAnimationFinished())
		{
			var curA:String = getAnimationName();
			if (curA != null && (curA.startsWith('combo') || curA.startsWith('drop')))
				return;
		}
		if (vsliceNeneSpeaker != null)
			vsliceNeneSpeaker.onDance();
		if (debugMode || skipDance || (specialAnim && !force))
			return;
		if (vsliceScript != null && !_inVSliceDance)
		{
			var hs:Dynamic = vsliceScript;
			var hasDanceFn:Bool = false;
			#if HSCRIPT_ALLOWED
			if (Std.isOfType(vsliceScript, psychlua.HScript))
				hasDanceFn = (cast vsliceScript : psychlua.HScript).exists('dance');
			else
			#end
			if (Reflect.hasField(hs, 'exists'))
				hasDanceFn = (hs.exists('dance') == true);
			if (hasDanceFn)
			{
				_inVSliceDance = true;
				try { hs.call('dance', [force == true]); } catch (_:Dynamic) {}
				_inVSliceDance = false;
				return;
			}
		}
		if (danceIdle)
		{
			danced = !danced;

			if (danced)
				playAnim('danceRight' + idleSuffix, force);
			else
				playAnim('danceLeft' + idleSuffix, force);
		}
		else if (hasAnimation('idle' + idleSuffix))
			playAnim('idle' + idleSuffix, force);
	}

	public function applyVSliceStageScale(stageScale:Float)
	{
		if (Math.isNaN(stageScale) || stageScale <= 0) stageScale = 1.0;
		var baseScale:Float = (jsonScale > 0 && !Math.isNaN(jsonScale)) ? jsonScale : 1.0;
		var totalScale:Float = baseScale * stageScale;
		if (Math.abs(scale.x - totalScale) > 0.0001 || Math.abs(scale.y - totalScale) > 0.0001)
		{
			scale.set(totalScale, totalScale);
			if (!isAnimateAtlas)
				updateHitbox();
			else
			{
				updateHitbox();
				origin.set(0, 0);
			}
			if (isVSliceChar && !isAnimateAtlas && frameWidth > 0 && frameHeight > 0)
			{
				vsliceBaseFrameWidth = frameWidth;
				vsliceBaseFrameHeight = frameHeight;
				centerOrigin();
			}
			if (_lastPlayedAnimation != null && _lastPlayedAnimation.length > 0 && hasAnimation(_lastPlayedAnimation))
				playAnim(_lastPlayedAnimation, true);
			else
				applyVSliceCurrentOffset();
		}
	}

	public function isVSliceNeneFallback():Bool
	{
		if (!isVSliceChar || isAnimateAtlas || imageFile == null) return false;
		var low = imageFile.toLowerCase();
		return (low == 'characters/nene' || low == 'nene');
	}

	function setVSliceOffset(ox:Float, oy:Float)
	{
		vsliceAnimOffX = ox;
		vsliceAnimOffY = oy;
		if (isAnimateAtlas)
		{
			// even after BaseCharacter.setScale adds globalOffsets to x/y
			var gx:Float = vslicePositioned ? ((globalOffsets != null && globalOffsets.length > 0) ? globalOffsets[0]
				: ((positionArray != null && positionArray.length > 0) ? positionArray[0] : 0.0)) : 0.0;
			var gy:Float = vslicePositioned ? ((globalOffsets != null && globalOffsets.length > 1) ? globalOffsets[1]
				: ((positionArray != null && positionArray.length > 1) ? positionArray[1] : 0.0)) : 0.0;
			var normX = 0.0;
			var normY = 0.0;
			#if flxanimate
			var activeSetB = getCurrentVSliceAtlasBounds();
			if (activeSetB != null)
			{
				normX = flipX ? -activeSetB.x : activeSetB.x;
				normY = flipY ? -activeSetB.y : activeSetB.y;
			}
			#end
			offset.set((ox - gx + normX) * Math.abs(scale.x), (oy - gy + normY) * Math.abs(scale.y));
		}
		// for V-Slice Sparrow characters (!isAnimateAtlas), do not overwrite FlxSprite.offset
	}

	inline function useVSliceSparrowOffsetModel():Bool
	{
		return !isAnimateAtlas && (isVSliceChar || (vslicePositioned && !onlineMirrorOffsets && onlineScaleRatio == 1.0));
	}

	public function getVSliceScreenShift():{x:Float, y:Float}
	{
		if (useVSliceSparrowOffsetModel())
		{
			var sx = Math.abs(scale.x);
			var sy = Math.abs(scale.y);
			if (isVSliceChar && isVSliceNeneFallback())
				return {x: vsliceAnimOffX * sx, y: (vsliceAnimOffY + 30.0) * sy};
			var gx:Float = (isVSliceChar && vslicePositioned) ? ((globalOffsets != null && globalOffsets.length > 0) ? globalOffsets[0]
				: ((positionArray != null && positionArray.length > 0) ? positionArray[0] : 0.0)) : 0.0;
			var gy:Float = (isVSliceChar && vslicePositioned) ? ((globalOffsets != null && globalOffsets.length > 1) ? globalOffsets[1]
				: ((positionArray != null && positionArray.length > 1) ? positionArray[1] : 0.0)) : 0.0;
			return {x: (vsliceAnimOffX - gx) * sx, y: (vsliceAnimOffY - gy) * sy};
		}
		return {x: 0.0, y: 0.0};
	}

	override public function getScreenPosition(?result:FlxPoint, ?camera:flixel.FlxCamera):FlxPoint
	{
		var out:FlxPoint = super.getScreenPosition(result, camera);
		if (useVSliceSparrowOffsetModel())
		{
			var sh = getVSliceScreenShift();
			out.x -= sh.x;
			out.y -= sh.y;
		}
		if (!isVSliceChar && !isAnimateAtlas && (vsliceProxyPadX != 0.0 || vsliceProxyPadY != 0.0))
		{
			out.x += vsliceProxyPadX * Math.abs(scale.x);
			out.y += vsliceProxyPadY * Math.abs(scale.y);
		}
		return out;
	}

	override public function getScreenBounds(?newRect:flixel.math.FlxRect, ?camera:flixel.FlxCamera):flixel.math.FlxRect
	{
		var rect:flixel.math.FlxRect = super.getScreenBounds(newRect, camera);
		if (useVSliceSparrowOffsetModel())
		{
			var sh = getVSliceScreenShift();
			rect.x -= sh.x;
			rect.y -= sh.y;
		}
		if (!isVSliceChar && !isAnimateAtlas && (vsliceProxyPadX != 0.0 || vsliceProxyPadY != 0.0))
		{
			rect.x += vsliceProxyPadX * Math.abs(scale.x);
			rect.y += vsliceProxyPadY * Math.abs(scale.y);
		}
		return rect;
	}

	public function applyVSliceCurrentOffset()
	{
		if (!isVSliceChar && !useVSliceSparrowOffsetModel()) return;
		if (!isVSliceChar && !isAnimateAtlas)
			updateHitbox();
		var daOffset = (_lastPlayedAnimation != null) ? animOffsets.get(_lastPlayedAnimation) : null;
		if (daOffset != null && daOffset.length >= 2)
			setVSliceOffset(daOffset[0], daOffset[1]);
		else
			setVSliceOffset(0.0, 0.0);
	}

	function resolveOnlineFallbackAnim(animName:String):String
	{
		if (animName == null || animName.length == 0) return null;
		var low = animName.toLowerCase();

		// strip custom suffixes on sing animations first (e.g. singUP-shoot -> singUP)
		if (low.startsWith('sing'))
		{
			var dashIdx = animName.indexOf('-');
			if (dashIdx > 0)
			{
				var base = animName.substr(0, dashIdx);
				if (hasAnimation(base)) return base;
			}
			if (low.indexOf('miss') >= 0)
			{
				for (dir in ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'])
				{
					if (low.indexOf(dir.toLowerCase()) >= 0)
					{
						if (hasAnimation(dir + 'miss')) return dir + 'miss';
						if (hasAnimation(dir + '-miss')) return dir + '-miss';
					}
				}
				return null;
			}
			return null;
		}

		var candidates:Array<String> = null;
		if (low.indexOf('dodge') >= 0 || low.indexOf('duck') >= 0 || low.indexOf('crouch') >= 0)
			candidates = ['dodge', 'singDOWN', 'hey', 'idle'];
		else if (low.indexOf('attack') >= 0 || low.indexOf('shot') >= 0 || low.indexOf('shoot') >= 0 || low.indexOf('pew') >= 0
			|| low.indexOf('punch') >= 0 || low.indexOf('slash') >= 0 || low.indexOf('parry') >= 0 || low.indexOf('fire') >= 0)
			candidates = ['attack', 'hey', 'singRIGHT', 'singUP', 'idle'];
		else if (low.indexOf('hurt') >= 0 || low.indexOf('hit') >= 0 || low.indexOf('damage') >= 0 || low.indexOf('stun') >= 0 || low.indexOf('scared') >= 0)
			candidates = ['hurt', 'singDOWNmiss', 'singLEFTmiss', 'singDOWN', 'idle'];
		else if (low.indexOf('hey') >= 0 || low.indexOf('cheer') >= 0 || low.indexOf('taunt') >= 0)
			candidates = ['hey', 'cheer', 'singUP', 'idle'];

		if (candidates != null)
		{
			for (c in candidates)
				if (hasAnimation(c)) return c;
		}
		return null;
	}

	public function playAnim(AnimName:String, Force:Bool = false, Reversed:Bool = false, Frame:Int = 0)
	{
		if (isStub || AnimName == null) return;
		if (_inVSlicePlayAnim)
			_vsliceSuperCalled = true;
		else if (vsliceScript != null)
		{
			_inVSlicePlayAnim = true;
			_vsliceSuperCalled = false;
			var hasScriptAnim = false;
			try
			{
				if (vsliceScript.exists('playAnimation'))
				{
					hasScriptAnim = true;
					vsliceScript.call('playAnimation', ([AnimName, Force, false, Reversed] : Array<Dynamic>));
				}
			}
			catch (e:Dynamic)
			{
				trace('[Character] VSlice playAnimation error ($curCharacter): $e');
			}
			_inVSlicePlayAnim = false;
			if (hasScriptAnim && _vsliceSuperCalled)
			{
				_vsliceAnimFinishFired = false;
				return;
			}
		}
		_vsliceAnimFinishFired = false;
		if (!hasAnimation(AnimName) && AnimName.endsWith('-alt'))
		{
			var baseAltFallback = AnimName.substr(0, AnimName.length - 4);
			if (hasAnimation(baseAltFallback))
				AnimName = baseAltFallback;
		}
		if (!hasAnimation(AnimName) && (onlineSkinLocked || (states.PlayState.instance != null && states.PlayState.instance.isOnlineMatch())))
		{
			var fb = resolveOnlineFallbackAnim(AnimName);
			if (fb == null)
			{
				// pretend exclusive song-character animations played on locked skins so scripts never break
				if (onlineSkinLocked)
					_lastPlayedAnimation = AnimName;
		_lastVSliceScriptAnim = null;
		_lastVSliceScriptFrame = -1;
				return;
			}
			AnimName = fb;
		}
		if (curCharacter == 'tankman-bloody')
		{
			if (AnimName == 'redheadsAnim')
				_tankmanBloodyMode = true;
			else if (_tankmanBloodyMode && !AnimName.endsWith('-bloody') && AnimName != 'stressPicoEnding')
			{
				var bloodyName = AnimName + '-bloody';
				if (hasAnimation(bloodyName))
					AnimName = bloodyName;
			}
		}
		AnimName = resolveMirroredSingAnim(AnimName);

		specialAnim = false;
		vsliceNoAutoDance = false;
		_atlasExplicitPaused = false;
		#if flxanimate
		var secKey:String = (animToAtlasKey != null) ? animToAtlasKey.get(AnimName) : null;
		if (secKey != null && secondaryAtlases != null && secondaryAtlases.exists(secKey))
		{
			activeSecondaryAtlas = secondaryAtlases.get(secKey);
			if (activeSecondaryAtlas != null && activeSecondaryAtlas.anim != null)
			{
				activeSecondaryAtlas.resumeAnimation();
				var prevSecInst = activeSecondaryAtlas.anim.curInstance;
				var wasSecFin = (prevSecInst != null && prevSecInst.symbol != null) ? activeSecondaryAtlas.anim.finished : false;
				activeSecondaryAtlas.anim.play(AnimName, Force, Reversed, Frame);
				if (Force || wasSecFin || prevSecInst != activeSecondaryAtlas.anim.curInstance)
					@:privateAccess activeSecondaryAtlas.anim._tick = 0.0;
				activeSecondaryAtlas.update(0);
			}
		}
		else
		{
			activeSecondaryAtlas = null;
			if(!isAnimateAtlas)
			{
				if (animation != null)
					animation.play(AnimName, Force, Reversed, Frame);
			}
			else if (atlas != null && atlas.anim != null)
			{
				atlas.resumeAnimation();
				var prevAtlasInst = atlas.anim.curInstance;
				var wasAtlasFin = (prevAtlasInst != null && prevAtlasInst.symbol != null) ? atlas.anim.finished : false;
				atlas.anim.play(AnimName, Force, Reversed, Frame);
				if (Force || wasAtlasFin || prevAtlasInst != atlas.anim.curInstance)
					@:privateAccess atlas.anim._tick = 0.0;
				atlas.update(0);
			}
		}
		#else
		if(!isAnimateAtlas)
		{
			if (animation != null)
				animation.play(AnimName, Force, Reversed, Frame);
		}
		else if (atlas != null && atlas.anim != null)
		{
			atlas.anim.play(AnimName, Force, Reversed, Frame);
			atlas.update(0);
		}
		#end
		_lastPlayedAnimation = AnimName;
		_lastVSliceScriptAnim = null;
		_lastVSliceScriptFrame = -1;

		if (hasAnimation(AnimName))
		{
			var daOffset = animOffsets.get(AnimName);
			var effOffX:Float = getEffectiveAnimOffsetX(AnimName);
			var effOffY:Float = (daOffset != null && daOffset.length >= 2) ? daOffset[1] : 0.0;
			if (isVSliceChar || useVSliceSparrowOffsetModel())
				setVSliceOffset(effOffX, effOffY);
			else
			{
				offset.set(effOffX * onlineScaleRatio, effOffY * onlineScaleRatio);
				if (onlineMirrorOffsets && !isAnimateAtlas && isEmoteAnimName(AnimName))
				{
					var refOx:Float = onlineEmoteHasCustomIdleOff ? onlineEmoteIdleOffX : (_mirrorIdleOffX * onlineScaleRatio);
					var refOy:Float = onlineEmoteHasCustomIdleOff ? onlineEmoteIdleOffY : (_mirrorIdleOffY * onlineScaleRatio);
					clampOnlineEmoteOffset(refOx, refOy);
					_mirrorLastEmoteFrame = frame;
				}
				else
				{
					_mirrorLastEmoteFrame = null;
				}
			}
			_mirrorLastFrameW = getLiveMirrorFrameWidth();
		}
            //else offset.set(0, 0);

		if (curCharacter.startsWith('gf-') || curCharacter == 'gf')
		{
			if (AnimName == 'singLEFT')
				danced = true;

			else if (AnimName == 'singRIGHT')
				danced = false;

			if (AnimName == 'singUP' || AnimName == 'singDOWN')
				danced = !danced;
		}
		if (onPlayAnimCallback != null)
			onPlayAnimCallback(AnimName, Force, Reversed, Frame);
	}

	function loadMappedAnims()
	{
		try
		{
			var songData:SwagSong = Song.getChart('picospeaker', Paths.formatToSongPath(Song.loadedSongName));
			if(songData != null)
				for (section in songData.notes)
					for (songNotes in section.sectionNotes)
						animationNotes.push(songNotes);

			TankmenBG.animationNotes = animationNotes;
			animationNotes.sort(sortAnims);
		}
		catch(e:Dynamic) {}
	}

	function sortAnims(Obj1:Array<Dynamic>, Obj2:Array<Dynamic>):Int
	{
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1[0], Obj2[0]);
	}

	public var danceEveryNumBeats:Int = 2;
	private var settingCharacterUp:Bool = true;
	public function recalculateDanceIdle() {
		var lastDanceIdle:Bool = danceIdle;
		var hasAltDance = (hasAnimation('danceLeft' + idleSuffix) && hasAnimation('danceRight' + idleSuffix));
		danceIdle = (_shouldAlternate == false) ? false : hasAltDance;

		if(settingCharacterUp)
		{
			danceEveryNumBeats = (danceIdle ? 1 : 2);
		}
		else if(!_vsliceDanceEveryOverride && lastDanceIdle != danceIdle)
		{
			var calc:Float = danceEveryNumBeats;
			if(danceIdle)
				calc /= 2;
			else
				calc *= 2;

			danceEveryNumBeats = Math.round(Math.max(calc, 1));
		}
		settingCharacterUp = false;
	}

	public function addOffset(name:String, x:Float = 0, y:Float = 0)
	{
		animOffsets[name] = [x, y];
	}

	public function quickAnimAdd(name:String, anim:String)
	{
		animation.addByPrefix(name, anim, 24, false);
	}

	public function applyAnimationOffsets(name:String)
	{
		if (name == null) return;
		var daOffset = animOffsets.get(name);
		if (animOffsets.exists(name) && daOffset != null && daOffset.length >= 2)
		{
			if (isVSliceChar || useVSliceSparrowOffsetModel())
				setVSliceOffset(daOffset[0], daOffset[1]);
			else
				offset.set(daOffset[0] * onlineScaleRatio, daOffset[1] * onlineScaleRatio);
		}
		if (!name.startsWith('idle') && !name.startsWith('dance') && !name.startsWith('sing'))
		{
			specialAnim = true;
			heyTimer = 0;
		}
	}

	public function playSingAnimation(dir:Int, miss:Bool = false, ?suffix:String = '')
	{
		var dirs:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
		var base:String = dirs[(dir >= 0 && dir < dirs.length) ? dir : 0] + (miss ? 'miss' : '');
		var suf:String = (suffix != null && suffix.length > 0) ? ('-' + suffix) : '';
		var cand1:String = (suffix != null && suffix.length > 0) ? (base + suffix) : base;
		var cand2:String = base + suf;
		if (hasAnimation(cand1)) playAnim(cand1, true);
		else if (hasAnimation(cand2)) playAnim(cand2, true);
		else if (hasAnimation(base)) playAnim(base, true);
		holdTimer = 0;
	}

	public function onNoteHit(event:Dynamic):Void
	{
		if (event == null) return;
		var dir:Int = -1;
		var suffix:String = '';
		var isMiss:Bool = false;
		try { isMiss = (Reflect.getProperty(event, 'isComboBreak') == true); } catch (_:Dynamic) {}
		try
		{
			var dProp:Dynamic = Reflect.getProperty(event, 'noteData');
			if (dProp != null && (Std.isOfType(dProp, Int) || Std.isOfType(dProp, Float)))
				dir = Std.int(Math.abs(Std.parseFloat(Std.string(dProp))));
		}
		catch (_:Dynamic) {}
		try
		{
			var noteObj:Dynamic = Reflect.getProperty(event, 'note');
			if (noteObj != null)
			{
				if (dir < 0)
				{
					var nd:Dynamic = Reflect.getProperty(noteObj, 'direction');
					if (nd != null) dir = Std.int(Math.abs(Std.parseFloat(Std.string(nd))));
				}
				var realN:Dynamic = Reflect.hasField(noteObj, '_realNote') ? Reflect.field(noteObj, '_realNote') : null;
				if (realN != null)
				{
					var suf:Dynamic = Reflect.getProperty(realN, 'animSuffix');
					if (suf != null) suffix = Std.string(suf);
				}
			}
		}
		catch (_:Dynamic) {}
		if (dir < 0) dir = 0;
		playSingAnimation(dir % 4, isMiss, suffix);
	}

	// Atlas support
	// special thanks ne_eo for the references, you're the goat!!
	@:allow(states.editors.CharacterEditorState)
	@:allow(online.OnlineCharPreviewUtil)
	public var isAnimateAtlas(default, null):Bool = false;
	#if flxanimate
	public var atlas:FlxAnimate;
	public var secondaryAtlases:Map<String, FlxAnimate> = new Map();
	public var secondaryAtlasBounds:Map<String, flixel.math.FlxRect> = new Map();
	public var animToAtlasKey:Map<String, String> = new Map();
	public var secondaryAtlasAlign:Map<String, {dx:Float, dy:Float, flip:Bool}> = new Map();
	public var activeSecondaryAtlas:FlxAnimate = null;

	function findReferenceAnimForSecondaryAtlas(secKey:String):String
	{
		var candidates:Array<String> = [];
		for (animName => key in animToAtlasKey)
			if (key == secKey) candidates.push(animName);
		if (candidates.length == 0) return null;
		candidates.sort(function(a:String, b:String):Int return Reflect.compare(a, b));

		var bestDance:String = null;
		var bestDanceWithOff:String = null;
		var bestIntro:String = null;
		var bestIntroWithOff:String = null;
		var bestNeutral:String = null;
		var bestNeutralWithOff:String = null;
		var bestHey:String = null;
		var bestHeyWithOff:String = null;
		var bestNonDeath:String = null;
		for (animName in candidates)
		{
			var low = animName.toLowerCase();
			if (low.startsWith('idle'))
				return animName;
			var off = animOffsets.get(animName);
			var hasNonZeroOff:Bool = (off != null && off.length >= 2 && (off[0] != 0.0 || off[1] != 0.0));
			var isDeath:Bool = low.contains('death');
			var isEaster:Bool = low.contains('easter');
			if (!isDeath && !isEaster && low.contains('dance'))
			{
				if (bestDance == null) bestDance = animName;
				if (bestDanceWithOff == null && hasNonZeroOff) bestDanceWithOff = animName;
			}
			if (!isDeath && !isEaster && low.startsWith('intro'))
			{
				if (bestIntro == null) bestIntro = animName;
				if (bestIntroWithOff == null && hasNonZeroOff) bestIntroWithOff = animName;
			}
			if (!isDeath && !isEaster && low.startsWith('hey'))
			{
				if (bestHey == null) bestHey = animName;
				if (bestHeyWithOff == null && hasNonZeroOff) bestHeyWithOff = animName;
			}
			if (!isDeath && !isEaster
				&& !low.startsWith('hey') && !low.contains('cheer') && !low.contains('burp') && !low.contains('cough')
				&& !low.contains('hurt') && !low.contains('miss') && !low.contains('hit') && !low.contains('dodge'))
			{
				if (bestNeutral == null) bestNeutral = animName;
				if (bestNeutralWithOff == null && hasNonZeroOff) bestNeutralWithOff = animName;
			}
			if (bestNonDeath == null && !isDeath)
				bestNonDeath = animName;
		}
		if (bestDanceWithOff != null) return bestDanceWithOff;
		if (bestIntroWithOff != null) return bestIntroWithOff;
		if (bestNeutralWithOff != null) return bestNeutralWithOff;
		if (bestHeyWithOff != null) return bestHeyWithOff;
		if (bestDance != null) return bestDance;
		if (bestIntro != null) return bestIntro;
		if (bestNeutral != null) return bestNeutral;
		if (bestHey != null) return bestHey;
		return (bestNonDeath != null) ? bestNonDeath : candidates[0];
	}

	function computeSecondaryAtlasAlign(secKey:String):{dx:Float, dy:Float, flip:Bool}
	{
		var secAtlas:FlxAnimate = secondaryAtlases.get(secKey);
		if (secAtlas == null) return null;

		if (isVSliceChar && isAnimateAtlas)
		{
			if (atlas == null) return null;
			var secBounds:flixel.math.FlxRect = secondaryAtlasBounds.get(secKey);
			if (secBounds == null)
			{
				secBounds = secAtlas.computeAnimateTimelineBounds(true);
				if (secBounds != null)
					secondaryAtlasBounds.set(secKey, secBounds);
			}
			var result:{dx:Float, dy:Float, flip:Bool} = null;
			if (secBounds != null && (secBounds.width > 0 || secBounds.height > 0))
			{
				secAtlas.fixedFlipWidth = secBounds.width;
				secAtlas.fixedFlipHeight = secBounds.height;
				// Official V-Slice flixel-animate shifts every active timeline by (-secBounds.x, -secBounds.y)
				// and flips across secBounds.width, independent of the main timeline's bounds.
				result = {
					dx: flipX ? -secBounds.x : secBounds.x,
					dy: flipY ? -secBounds.y : secBounds.y,
					flip: flipX
				};
				secondaryAtlasAlign.set(secKey, result);
			}
			return result;
		}

		if (isAnimateAtlas) return null;

		var bw:Float = (vsliceBaseFrameWidth > 0) ? vsliceBaseFrameWidth : frameWidth;
		var bh:Float = (vsliceBaseFrameHeight > 0) ? vsliceBaseFrameHeight : frameHeight;
		if (bw <= 0 || bh <= 0) return null;

		var refAnim:String = findReferenceAnimForSecondaryAtlas(secKey);
		if (refAnim == null) return null;

		var prevAnim:String = (_lastPlayedAnimation != null && activeSecondaryAtlas == secAtlas) ? _lastPlayedAnimation : null;
		secAtlas.anim.play(refAnim, true, false, 0);
		secAtlas.update(0);

		var b:flixel.math.FlxRect = secAtlas.computeAnimateBounds(secAtlas.anim.curFrame);
		var result:{dx:Float, dy:Float, flip:Bool} = null;
		if (b != null && (b.width > 0 || b.height > 0))
		{
			if (secAtlas.fixedFlipWidth <= 0)
				secAtlas.fixedFlipWidth = b.width;
			var rawCenterX = b.x + b.width * 0.5;
			var secFeetX:Float = (flipX && secAtlas.fixedFlipWidth > 0) ? (secAtlas.fixedFlipWidth - rawCenterX) : rawCenterX;
			// When a secondary atlas mixes static full-canvas FX overlays with an animated character body,
			// anchor feet to the opaque bottom of the primary character body symbol (zero hardcoded offsets).
			var bodyBottom:Null<Float> = flxanimate.PsychFlxAnimate.computePrimaryBodyBottomFor(secAtlas, secAtlas.anim.curFrame);
			var secFeetY:Float = (bodyBottom != null) ? bodyBottom : (b.y + b.height);
			var baseFeetX = bw * 0.5;
			var baseFeetY:Float = bh;
			// use actual visual Sparrow resting idle center/bottom
			// so secondary atlases (e.g. pico-qt PICO/all) transition into resting idle without snapping
			var idleKey:String = hasAnimation('idle') ? 'idle' : (hasAnimation('danceRight') ? 'danceRight' : (hasAnimation('danceLeft') ? 'danceLeft' : null));
			var refSpFrame:flixel.graphics.frames.FlxFrame = frame;
			if (idleKey != null && animation != null && frames != null && frames.frames != null)
			{
				var idleAnim = animation.getByName(idleKey);
				if (idleAnim != null && idleAnim.frames != null && idleAnim.frames.length > 0)
				{
					var restIdx:Int = idleAnim.frames[idleAnim.frames.length - 1];
					if (restIdx >= 0 && restIdx < frames.frames.length && frames.frames[restIdx] != null)
						refSpFrame = frames.frames[restIdx];
				}
			}
			if (refSpFrame != null && refSpFrame.frame != null && refSpFrame.frame.width > 0 && refSpFrame.frame.height > 0)
			{
				var idleOff = (idleKey != null) ? animOffsets.get(idleKey) : null;
				var idleOx:Float = (idleOff != null && idleOff.length >= 2) ? idleOff[0] : 0.0;
				var idleOy:Float = (idleOff != null && idleOff.length >= 2) ? idleOff[1] : 0.0;
				var visCenterX:Float = flipX
					? (bw - refSpFrame.offset.x - refSpFrame.frame.width * 0.5)
					: (refSpFrame.offset.x + refSpFrame.frame.width * 0.5);
				var visBottomY:Float = refSpFrame.offset.y + refSpFrame.frame.height;
				baseFeetX = visCenterX - idleOx;
				baseFeetY = visBottomY - idleOy;
			}

			var refOff = animOffsets.get(refAnim);
			var rx:Float = (refOff != null && refOff.length >= 2) ? refOff[0] : 0.0;
			var ry:Float = (refOff != null && refOff.length >= 2) ? refOff[1] : 0.0;

			result = {
				dx: secFeetX - baseFeetX - rx,
				dy: secFeetY - baseFeetY - ry,
				flip: flipX
			};
			secondaryAtlasAlign.set(secKey, result);
		}
		if (b != null) b.put();

		if (prevAnim != null && prevAnim != refAnim)
		{
			secAtlas.anim.play(prevAnim, true, false, 0);
			secAtlas.update(0);
		}
		return result;
	}

	function alignAllSecondaryAtlases()
	{
		for (secKey in secondaryAtlases.keys())
			computeSecondaryAtlasAlign(secKey);
	}
	public override function draw()
	{
		var lastAlpha:Float = alpha;
		var lastColor:FlxColor = color;
		if(missingCharacter)
		{
			alpha *= 0.6;
			color = FlxColor.BLACK;
		}

		if (activeSecondaryAtlas != null && activeSecondaryAtlas.anim != null && activeSecondaryAtlas.anim.curInstance != null)
		{
			copyAtlasValuesTo(activeSecondaryAtlas);
			activeSecondaryAtlas.draw();
			alpha = lastAlpha;
			color = lastColor;
			return;
		}

		if(isAnimateAtlas)
		{
			if(atlas.anim.curInstance != null)
			{
				copyAtlasValues();
				atlas.draw();
				alpha = lastAlpha;
				color = lastColor;
				if(missingCharacter && visible)
				{
					missingText.x = getMidpoint().x - 150;
					missingText.y = getMidpoint().y - 10;
					missingText.draw();
				}
			}
			return;
		}
		if (frame != null && Std.isOfType(shader, backend.VSliceModCompat.VSliceDropShadowShader))
			cast(shader, backend.VSliceModCompat.VSliceDropShadowShader).updateFrameInfo(frame);
		super.draw();
		if(missingCharacter && visible)
		{
			alpha = lastAlpha;
			color = lastColor;
			missingText.x = getMidpoint().x - 150;
			missingText.y = getMidpoint().y - 10;
			missingText.draw();
		}
	}

	public function copyAtlasValuesTo(target:FlxAnimate)
        {
                if (target == null) return;
                if (isAnimateAtlas) origin.set(0, 0);
                @:privateAccess
                {
                        var padX:Float = (!isVSliceChar && !isAnimateAtlas && target == activeSecondaryAtlas)
                                ? (vsliceProxyPadX * Math.abs(scale.x))
                                : 0.0;
                        var padY:Float = (!isVSliceChar && !isAnimateAtlas && target == activeSecondaryAtlas)
                                ? (vsliceProxyPadY * Math.abs(scale.y))
                                : 0.0;
                        target.x = x + padX;
                        target.y = y + padY;
                        target.cameras = cameras;
                        target.scrollFactor = scrollFactor;
                        target.scale = scale;
                        target.angle = angle;
                        target.alpha = alpha;
                        target.visible = visible;
                        target.flipX = flipX;
                        target.flipY = flipY;
                        target.shader = shader;
                        target.antialiasing = antialiasing;
                        target.colorTransform = colorTransform;
                        target.color = color;
                        if (target == atlas)
                        {
                                if (atlas != null && atlas.fixedFlipWidth > 0)
                                        target.fixedFlipWidth = atlas.fixedFlipWidth;
                                if (atlas != null && atlas.fixedFlipHeight > 0)
                                        target.fixedFlipHeight = atlas.fixedFlipHeight;
                        }

                        if (isVSliceChar)
                        {
                                var gx:Float = vslicePositioned ? ((globalOffsets != null && globalOffsets.length > 0) ? globalOffsets[0]
                                        : ((positionArray != null && positionArray.length > 0) ? positionArray[0] : 0.0)) : 0.0;
                                var gy:Float = vslicePositioned ? ((globalOffsets != null && globalOffsets.length > 1) ? globalOffsets[1]
                                        : ((positionArray != null && positionArray.length > 1) ? positionArray[1] : 0.0)) : 0.0;
                                var normDx = 0.0;
                                var normDy = 0.0;
                                if (target == activeSecondaryAtlas && _lastPlayedAnimation != null)
                                {
                                        var secKey:String = animToAtlasKey.get(_lastPlayedAnimation);
                                        var align = (secKey != null) ? secondaryAtlasAlign.get(secKey) : null;
                                        if (secKey != null && (align == null || align.flip != flipX))
                                                align = computeSecondaryAtlasAlign(secKey);
                                        if (align != null)
                                        {
                                                normDx = align.dx;
                                                normDy = align.dy;
                                        }
                                        var secB = (secKey != null) ? secondaryAtlasBounds.get(secKey) : null;
                                        if (secB != null && secB.width > 0)
                                        {
                                                target.fixedFlipWidth = secB.width;
                                                target.fixedFlipHeight = secB.height;
                                        }
                                }
                                else if (isAnimateAtlas)
                                {
                                        var activeB = getCurrentVSliceAtlasBounds();
                                        if (activeB != null)
                                        {
                                                normDx = flipX ? -activeB.x : activeB.x;
                                                normDy = flipY ? -activeB.y : activeB.y;
                                                if (target == atlas && activeB.width > 0)
                                                {
                                                        target.fixedFlipWidth = activeB.width;
                                                        target.fixedFlipHeight = activeB.height;
                                                }
                                        }
                                }
                                var daOffset = (_lastPlayedAnimation != null) ? animOffsets.get(_lastPlayedAnimation) : null;
                                if (daOffset != null && daOffset.length >= 2)
                                        target.offset.set((daOffset[0] - gx + normDx) * Math.abs(scale.x), (daOffset[1] - gy + normDy) * Math.abs(scale.y));
                                else if (normDx != 0.0 || normDy != 0.0 || gx != 0.0 || gy != 0.0)
                                        target.offset.set((normDx - gx) * Math.abs(scale.x), (normDy - gy) * Math.abs(scale.y));
                                else
                                        target.offset.set(offset.x, offset.y);
                        }
                        else
                        {
                                var secKey:String = (target == activeSecondaryAtlas && _lastPlayedAnimation != null)
                                        ? animToAtlasKey.get(_lastPlayedAnimation)
                                        : null;
                                var align = (secKey != null) ? secondaryAtlasAlign.get(secKey) : null;
                                if (secKey != null && (align == null || align.flip != flipX))
                                        align = computeSecondaryAtlasAlign(secKey);

                                if (align != null)
                                {
                                        var daOffset = (_lastPlayedAnimation != null) ? animOffsets.get(_lastPlayedAnimation) : null;
                                        var ox:Float = (daOffset != null && daOffset.length >= 2) ? daOffset[0] : 0.0;
                                        var oy:Float = (daOffset != null && daOffset.length >= 2) ? daOffset[1] : 0.0;
                                        target.offset.set((ox + align.dx) * Math.abs(scale.x), (oy + align.dy) * Math.abs(scale.y));
                                }
                                else
                                {
                                        target.offset.set(offset.x, offset.y);
                                }
                        }
                        target.origin.set(0, 0);
                }
        }

public function copyAtlasValues()
	{
		copyAtlasValuesTo(atlas);
	}

	public function syncVSliceMountedElements()
	{
		if (vsliceMountedElements == null || vsliceMountedElements.length == 0) return;
		var instTx = 0.0;
		var instTy = 0.0;
		#if flxanimate
		if (isAnimateAtlas && atlas != null && atlas.anim != null && atlas.anim.curInstance != null && atlas.anim.curInstance.matrix != null)
		{
			instTx = atlas.anim.curInstance.matrix.tx;
			instTy = atlas.anim.curInstance.matrix.ty;
		}
		#end
		var baseX:Float = x - offset.x;
		var baseY:Float = y - offset.y;
		for (entry in vsliceMountedElements)
		{
			if (entry == null || entry.spr == null || !entry.spr.exists) continue;
			var effX:Float = entry.relTx + instTx;
			var effY:Float = entry.relTy + instTy;
			if (flipX)
			{
				var fw:Float = width;
				#if flxanimate
				if (isAnimateAtlas && atlas != null && atlas.fixedFlipWidth > 0) fw = atlas.fixedFlipWidth;
				#end
				effX = fw - effX;
			}
			entry.spr.origin.set(0, 0);
			entry.spr.offset.set(0, 0);
			entry.spr.scale.set(scale.x * entry.relScaleX, scale.y * entry.relScaleY);
			entry.spr.setPosition(
				baseX + origin.x + (effX - origin.x) * scale.x,
				baseY + origin.y + (effY - origin.y) * scale.y
			);
			entry.spr.scrollFactor.set(scrollFactor.x, scrollFactor.y);
			entry.spr.cameras = cameras;
			entry.spr.visible = visible;
			entry.spr.alpha = alpha;
		}
	}

	public function getCurrentVSliceAtlasBounds():flixel.math.FlxRect
	{
		#if flxanimate
		if (isVSliceChar && isAnimateAtlas && atlas != null && activeSecondaryAtlas == null
			&& _lastPlayedAnimation != null && vsliceAnimIsSymbol.get(_lastPlayedAnimation) == true)
		{
			var curSymName:String = vsliceAnimSymbolName.get(_lastPlayedAnimation);
			if (curSymName == null && atlas.anim != null && atlas.anim.curSymbol != null)
				curSymName = atlas.anim.curSymbol.name;
			if (curSymName != null && curSymName.length > 0)
			{
				var csb = vsliceSymbolBounds.get(curSymName);
				if (csb == null)
				{
					csb = flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(atlas, curSymName, true);
					if (csb != null && (csb.width > 0 || csb.height > 0))
						vsliceSymbolBounds.set(curSymName, csb);
					else
					{
						if (csb != null) csb.put();
						csb = null;
					}
				}
				if (csb != null) return csb;
			}
		}
		#end
		return getActiveVSliceAtlasBounds();
	}

	public function getActiveVSliceAtlasBounds():flixel.math.FlxRect
	{
		#if flxanimate
		if (isVSliceChar && isAnimateAtlas && atlas != null && activeSecondaryAtlas == null)
		{
			// Anchor symbol-based V-Slice atlases to the idle/dance reference symbol's bounds
			// so normDx/normDy/fixedFlipWidth never shift mid-song across directional sing symbols
			var refKey:String = hasAnimation('idle') ? 'idle' : (hasAnimation('danceRight') ? 'danceRight' : (hasAnimation('danceLeft') ? 'danceLeft' : _lastPlayedAnimation));
			if (refKey != null && vsliceAnimIsSymbol.get(refKey) == true)
			{
				var symName:String = vsliceAnimSymbolName.get(refKey);
				if (symName == null && atlas.anim != null && atlas.anim.curSymbol != null)
					symName = atlas.anim.curSymbol.name;
				if (symName != null && symName.length > 0)
				{
					var sb = vsliceSymbolBounds.get(symName);
					if (sb == null)
					{
						sb = flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(atlas, symName, true);
						if (sb != null && (sb.width > 0 || sb.height > 0))
							vsliceSymbolBounds.set(symName, sb);
						else
						{
							if (sb != null) sb.put();
							sb = null;
						}
					}
					if (sb != null) return sb;
				}
			}
			// fallback if only non-idle symbols exist and main timeline has no frames
			if ((vsliceMainTimelineBounds == null || (vsliceMainTimelineBounds.width <= 0 && vsliceMainTimelineBounds.height <= 0))
				&& _lastPlayedAnimation != null && vsliceAnimIsSymbol.get(_lastPlayedAnimation) == true)
			{
				var curSymName:String = vsliceAnimSymbolName.get(_lastPlayedAnimation);
				if (curSymName != null && curSymName.length > 0)
				{
					var csb = vsliceSymbolBounds.get(curSymName);
					if (csb == null)
					{
						csb = flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(atlas, curSymName, true);
						if (csb != null && (csb.width > 0 || csb.height > 0))
							vsliceSymbolBounds.set(curSymName, csb);
						else
						{
							if (csb != null) csb.put();
							csb = null;
						}
					}
					if (csb != null) return csb;
				}
			}
		}
		#end
		return vsliceMainTimelineBounds;
	}

	public function getVSliceFeetOffset():FlxPoint
	{
		#if flxanimate
		if (isAnimateAtlas)
		{
			var activeFeetB = isVSliceChar ? getActiveVSliceAtlasBounds() : null;
			if (activeFeetB != null && (activeFeetB.width > 0 || activeFeetB.height > 0))
			{
				return FlxPoint.get(
					(activeFeetB.width * 0.5) * Math.abs(scale.x),
					activeFeetB.height * Math.abs(scale.y)
				);
			}
			if (vsliceAtlasBounds == null && atlas != null)
				vsliceAtlasBounds = atlas.computeAnimateBounds();
			if (vsliceAtlasBounds != null && (vsliceAtlasBounds.width > 0 || vsliceAtlasBounds.height > 0))
			{
				var rawCenterX = vsliceAtlasBounds.x + vsliceAtlasBounds.width * 0.5;
				var centerX:Float = (flipX && atlas != null && atlas.fixedFlipWidth > 0) ? (atlas.fixedFlipWidth - rawCenterX) : rawCenterX;
				var bottomY:Float = vsliceAtlasBounds.y + vsliceAtlasBounds.height;
				return FlxPoint.get(centerX * Math.abs(scale.x), bottomY * Math.abs(scale.y));
			}
			return FlxPoint.get(0, 0);
		}
		#end
		if (frameWidth > 0 && frameHeight > 0)
		{
			var bw:Float = (vsliceBaseFrameWidth > 0) ? vsliceBaseFrameWidth : frameWidth;
			var bh:Float = (vsliceBaseFrameHeight > 0) ? vsliceBaseFrameHeight : frameHeight;
			return FlxPoint.get(
				(bw * 0.5) * Math.abs(scale.x),
				bh * Math.abs(scale.y)
			);
		}
		return FlxPoint.get(width * 0.5, height);
	}

	public override function getMidpoint(?point:FlxPoint):FlxPoint
	{
		#if flxanimate
		if (isVSliceChar && isAnimateAtlas && atlas != null)
		{
			var activeMidB = getActiveVSliceAtlasBounds();
			if (activeMidB != null && (activeMidB.width > 0 || activeMidB.height > 0))
			{
				if (point == null) point = FlxPoint.get();
				return point.set(
					x + (activeMidB.width * 0.5) * Math.abs(scale.x),
					y + (activeMidB.height * 0.5) * Math.abs(scale.y)
				);
			}
			if (vsliceAtlasBounds != null)
			{
				if (point == null) point = FlxPoint.get();
				var rawMidX = vsliceAtlasBounds.x + vsliceAtlasBounds.width * 0.5;
				var midX:Float = (flipX && atlas.fixedFlipWidth > 0) ? (atlas.fixedFlipWidth - rawMidX) : rawMidX;
				var midY = vsliceAtlasBounds.y + vsliceAtlasBounds.height * 0.5;
				return point.set(
					x + midX * Math.abs(scale.x),
					y + midY * Math.abs(scale.y)
				);
			}
		}
		#end
		if (isVSliceChar && !isAnimateAtlas)
		{
			var hw:Float = (vsliceHitboxWidth > 0) ? vsliceHitboxWidth : width;
			var hh:Float = (vsliceHitboxHeight > 0) ? vsliceHitboxHeight : height;
			if (point == null) point = FlxPoint.get();
			return point.set(x + hw * 0.5, y + hh * 0.5);
		}
		if (!isVSliceChar && !isAnimateAtlas && (vsliceProxyPadX != 0.0 || vsliceProxyPadY != 0.0))
		{
			if (point == null) point = FlxPoint.get();
			return point.set(x + vsliceProxyPadX * Math.abs(scale.x) + width * 0.5, y + vsliceProxyPadY * Math.abs(scale.y) + height * 0.5);
		}
		return super.getMidpoint(point);
	}

	public override function getGraphicMidpoint(?point:FlxPoint):FlxPoint
	{
		#if flxanimate
		if (isVSliceChar && isAnimateAtlas && atlas != null && (vsliceMainTimelineBounds != null || vsliceAtlasBounds != null))
		{
			var refKey:String = hasAnimation('idle') ? 'idle' : (hasAnimation('danceRight') ? 'danceRight' : (hasAnimation('danceLeft') ? 'danceLeft' : null));
			if (refKey != null && vsliceAnimIsSymbol.get(refKey) != true && vsliceMainTimelineBounds != null && atlas.anim != null)
			{
				var idleB = vsliceSymbolBounds.get('__IDLE_GMID__');
				if (idleB == null)
				{
					var rootSym = vsliceRootSymbol;
					if (rootSym == null && atlas.anim.stageInstance != null && atlas.anim.stageInstance.symbol != null && atlas.anim.symbolDictionary != null)
						rootSym = atlas.anim.symbolDictionary.get(atlas.anim.stageInstance.symbol.name);
					if (rootSym == null) rootSym = atlas.anim.curSymbol;
					var kf = (rootSym != null) ? rootSym.getFrameLabel(refKey) : null;
					if (kf != null)
					{
						var idxs = kf.getFrameIndices();
						if (idxs != null && idxs.length > 0)
						{
							idleB = flxanimate.PsychFlxAnimate.computeFramesBoundsFor(atlas, idxs, true);
							if (idleB != null && idleB.height > 0)
								vsliceSymbolBounds.set('__IDLE_GMID__', idleB);
							else if (idleB != null)
							{
								idleB.put();
								idleB = null;
							}
						}
					}
				}
				if (idleB != null && idleB.height > 0 && idleB.height < vsliceMainTimelineBounds.height)
				{
					if (point == null) point = FlxPoint.get();
					var midX:Float = x + (vsliceMainTimelineBounds.width * 0.5) * Math.abs(scale.x);
					var midY:Float = y + (idleB.y - vsliceMainTimelineBounds.y + idleB.height * 0.5) * Math.abs(scale.y);
					return point.set(midX, midY);
				}
			}
			return getMidpoint(point);
		}
		#end
		if (isVSliceChar && !isAnimateAtlas && frameWidth > 0 && frameHeight > 0)
			return getMidpoint(point);
		if (!isVSliceChar && !isAnimateAtlas && (vsliceProxyPadX != 0.0 || vsliceProxyPadY != 0.0))
			return getMidpoint(point);
		return super.getGraphicMidpoint(point);
	}

	public override function destroy()
	{
		vsliceScript = null;
		vsliceMountedElements = null;
		if (vsliceNeneSpeaker != null)
		{
			vsliceNeneSpeaker.destroy();
			vsliceNeneSpeaker = null;
		}
		if (vsliceAtlasBounds != null)
		{
			vsliceAtlasBounds.put();
			vsliceAtlasBounds = null;
		}
		if (vsliceMainTimelineBounds != null)
		{
			vsliceMainTimelineBounds.put();
			vsliceMainTimelineBounds = null;
		}
		atlas = FlxDestroyUtil.destroy(atlas);
		for (sb in vsliceSymbolBounds)
			if (sb != null) sb.put();
		vsliceSymbolBounds.clear();
		activeSecondaryAtlas = null;
		for (sa in secondaryAtlases)
			FlxDestroyUtil.destroy(sa);
		secondaryAtlases.clear();
		for (sb in secondaryAtlasBounds)
			if (sb != null) sb.put();
		secondaryAtlasBounds.clear();
		animToAtlasKey.clear();
		secondaryAtlasAlign.clear();
		super.destroy();
	}
	#end
}
