package online.states;

import backend.Conductor;
import backend.Language;
import backend.Mods;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import haxe.Json;
import lime.graphics.Image;
import lime.media.AudioBuffer;
import lime.system.Clipboard;
import objects.Character;
import online.OnlineCharPreviewUtil;
import online.OnlineManager;
import online.OnlineModSync;
import online.OnlineUiKit;
import online.OnlineVoiceChat;
import online.OnlineUiKit.OnlineCharPlaceholder;
import online.OnlineUiKit.OnlineTransferBar;
import online.substates.OnlineCharacterSelectSubState;
import online.substates.OnlineErrorSubState;
import online.substates.OnlineFriendsSubState;
import online.substates.OnlineFullModConfirmSubState;
import online.substates.OnlineVoiceConsentSubState;
import openfl.display.BitmapData;
import openfl.media.Sound;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;
#end
#if LUA_ALLOWED
import llua.Lua;
import llua.LuaL;
#end
#if HSCRIPT_ALLOWED
import crowplexus.hscript.Interp as PreviewHScriptInterp;
import crowplexus.hscript.Parser as PreviewHScriptParser;
#end

using StringTools;

typedef LobbyStageActor =
{
	var playerId:String;
	var bfSide:Bool;
	var char:Character;
	var lipOverlay:FlxSprite;
	var charKey:String;
	var isPlaceholder:Bool;
	var isCustomSkin:Bool;
	var nativeScaleX:Float;
	var nativeScaleY:Float;
	var slotIndex:Int;
	var tagTxt:String;
	var plateBg:FlxSprite;
	var plateTxt:FlxText;
	var plateAvatar:FlxSprite;
	var plateAvatarIcon:FlxSprite;
	var plateAvatarHash:String;
	var plateTagsSig:String;
	var plateStatusTxt:FlxText;
	var plateStatusStr:String;
	var plateStatusCol:Int;
	var pingBg:FlxSprite;
	var pingIcon:FlxSprite;
	var pingTxt:FlxText;
	var pingStr:String;
	var pingCol:Int;
	var pingBars:Int;
	var pingW:Int;
	var dlBarBg:FlxSprite;
	var dlBarFill:FlxSprite;
	var dlBarTxt:FlxText;
	var dlBarMaxW:Float;
	var dlLastPct:Int;
	var bfSideFlag:Bool;
	var heightScale:Float;
	var baseOffX:Float;
	var baseOffY:Float;
	var idleRawX:Float;
	var idleRawY:Float;
	var lastAnim:String;
	var lastFrameW:Float;
	var poseTimer:Float;
	var heldDir:Int;
	var holdElapsed:Float;
	var holdRepeatTimer:Float;
	var holdTimeout:Float;
	var bounds:OnlineCharPreviewUtil.CharVisualBounds;
	var baseWorldX:Float;
	var baseWorldY:Float;
	var basePlateX:Float;
	var basePlateY:Float;
	var dragOx:Float;
	var dragOy:Float;
}

typedef LobbyChatBubble =
{
	var ownerId:String;
	var isAnchored:Bool;
	var bg:FlxSprite;
	var tail:FlxSprite;
	var txt:FlxText;
	var emojis:Array<FlxSprite>;
	var emojiOffXs:Array<Float>;
	var emojiOffYs:Array<Float>;
	var life:Float;
	var maxLife:Float;
	var bubW:Float;
	var bubH:Float;
	var baseX:Float;
	var baseY:Float;
	var tailOffX:Float;
	var tailOffY:Float;
	var txtOffX:Float;
	var txtOffY:Float;
}

typedef LobbySpawnPlanEntry =
{
	var playerId:String;
	var playerName:String;
	var isHost:Bool;
	var isDj:Bool;
	var bfSide:Bool;
	var slotIndex:Int;
	var wantChar:String;
	var sourceMode:String;
	var modFolder:String;
	var charKey:String;
	var skinKind:String;
	var skinModFolder:String;
	var canLoadModChar:Bool;
	var preImage:Image;
	var preImageKey:String;
	var preCacheKey:String;
	var preIsCodename:Bool;
	var preCodenamePng:String;
}

typedef LobbyJoinParticle =
{
	var spr:FlxSprite;
	var txt:FlxText;
	var vx:Float;
	var vy:Float;
	var gravity:Float;
	var life:Float;
	var maxLife:Float;
	var startScale:Float;
	var endScale:Float;
	var isRing:Bool;
}

class OnlineRoomState extends MusicBeatState
{
	static final PHILLY_LIGHTS:Array<Int> = [0xFF31A2FD, 0xFF31FD8C, 0xFFFB33F5, 0xFFFD4531, 0xFFFBA633];
	static final PHILLY_ERECT_LIGHTS:Array<Int> = [0xFFB66F43, 0xFF329A6D, 0xFF932C28, 0xFF2663AC, 0xFF502D64];
	static final SING_ANIMS:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
	var _extKeyActive:Bool = false;

	// camera framing calibrated for full-stage showcase right above the compact 180px lower bar
	static inline final STAGE_ZOOM:Float = 0.66;
	static inline final STAGE_FLOOR_WORLD_Y:Float = 870.0;
	static inline final STAGE_CENTER_WORLD_X:Float = 615.0;
	static inline final STAGE_FLOOR_SCREEN_Y:Float = 486.0;

	var _secretKeyBuf:String = '';
	#if sys
	static var _previewDecodeMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end
	var _stagePrepRunning:Bool = false;
	var _charRefreshCooldown:Float = 0;

	var camStage:FlxCamera;
	var camUI:FlxCamera;

	var _ox:Float = 0;
	var _oy:Float = 0;
	var _panelW:Int = 1236;
	var _dockY:Float = 488;

	// random grounded FNF lobby stage (7 base_game stages - works in both LITE & FULL)
	// keyed deterministically by room.id so host & guests see the same stage and returning from Freeplay/PlayState keeps it
	public static var skipHeavyCleanupOnCreate:Bool = false;
	var _skipHeavyCleanupOnDestroy:Bool = false;
	static var _roomStageById:Map<String, Int> = new Map();
	static final LOBBY_STAGE_NAMES:Array<String> = [
		'Main Stage',
		'Spooky House',
		'Philly Rooftop',
		'Festive Mall',
		'Pixel School',
		'Tank Field',
		'Philly Streets',
		'Sunset Highway'
	];
	var _prevOnServerInfoUpdated:Void->Void = null;
	var _serverRoomButtonsGroup:FlxGroup = null;
	var _stageZoomEff:Float = STAGE_ZOOM;
	var _stageCenterXEff:Float = STAGE_CENTER_WORLD_X;
	var _stageFloorYEff:Float = STAGE_FLOOR_WORLD_Y;
	var _stageFloorScreenYEff:Float = STAGE_FLOOR_SCREEN_Y;
	var _serverCharScale:Float = 1.0;
	var _serverCharOffsetX:Float = 0.0;
	var _serverCharOffsetY:Float = 0.0;

	var _stageCamTween:FlxTween = null;
	var _stageCamTweenState:{x:Float, y:Float, zoom:Float} = {x: 0.0, y: 0.0, zoom: 1.0};
	var _stageCamInitialized:Bool = false;
	var _curLobbyStageIdx:Int = 2;
	static inline final MAX_LOBBY_STAGE_IDX:Int = 19;
	var _isErectPhillyLights:Bool = false;
	var _erectRainShader:shaders.RainShader = null;
	var _erectRainBgSprite:FlxSprite = null;
	var _erectWiggleShaders:Array<shaders.WiggleEffect> = [];
	var _lobbyRimShaders:Array<{sh:backend.VSliceModCompat.VSliceDropShadowShader, sp:FlxSprite}> = [];
	var _lastLobbyShaderSig:String = '';
	var _stageBgLoadGen:Int = 0;
	var _stageResolveGen:Int = 0;
	var _stageResolveDebounceTimer:Float = 0.0;
	var _stageResolvePendingRoom:OnlineRoomData = null;
	var _stageResolvePendingKey:String = '';
	var _stageResolvePendingCanRead:Bool = false;
	#if sys
	var _stageResolveMutex:Mutex = new Mutex();
	var _stageResolveResult:{gen:Int, key:String, canRead:Bool, stageId:String, room:OnlineRoomData} = null;
	#end
	var _activeSongStageKey:String = '';
	var _activeSongIdentityKey:String = '';
	var _usingSongStageBg:Bool = false;
	var _customSongStageActive:Bool = false;
	var _stageIsVSlice:Bool = false;
	var _stageIsCodenameXml:Bool = false;
	var _stageRawDefaultZoom:Float = 0.9;
	var _stageRawOriginBfX:Float = 770.0;
	var _stageRawOriginBfY:Float = 100.0;
	var _stageRawOriginDadX:Float = 100.0;
	var _stageRawOriginDadY:Float = 100.0;
	var _stageBfCharScale:Float = 1.0;
	var _stageDadCharScale:Float = 1.0;
	var _stageOrigBfHeight:Float = 0.0;
	var _stageOrigDadHeight:Float = 0.0;
	var _stageLiveAnchorSyncedBf:Bool = false;
	var _stageLiveAnchorSyncedDad:Bool = false;
	var _stageExpectedBfChar:String = '';
	var _stageExpectedDadChar:String = '';
	var _stageRetryPendingKey:String = '';
	var _stageRetryTimer:Float = 0.0;
	var _stageRetryCount:Int = 0;
	var _songStageOwnedKeys:Array<String> = [];
	var _songStageBeatAnims:Array<{sp:FlxSprite, anim:String}> = [];
	var _stageDadSlot0X:Float = 275.0;
	var _stageDadSlot0Y:Float = STAGE_FLOOR_WORLD_Y;
	var _stageBfSlot0X:Float = 955.0;
	var _stageBfSlot0Y:Float = STAGE_FLOOR_WORLD_Y;
	static final SLOT_TEAMMATE_OFFSETS:Array<Float> = [0.0, 300.0, 575.0, 830.0];

	function getStageSlotAnchor(bfSide:Bool, slotIndex:Int):{x:Float, y:Float}
	{
		var idx = Std.int(Math.max(0, Math.min(SLOT_TEAMMATE_OFFSETS.length - 1, slotIndex)));
		var extraX:Float;
		var extraY:Float;
		if (_customSongStageActive && idx > 0)
		{
			var camZ = Math.max(0.45, Math.min(2.6, _stageRawDefaultZoom));
			var stepX = Math.max(72.0, Math.min(390.0, 170.0 / camZ));
			extraX = idx * stepX;
			extraY = (idx % 2 == 1) ? (-20.0 / Math.max(1.0, camZ)) : (14.0 / Math.max(1.0, camZ));
		}
		else
		{
			extraX = SLOT_TEAMMATE_OFFSETS[idx];
			extraY = (slotIndex == 1 ? 8.0 : (slotIndex == 2 ? 15.0 : (slotIndex >= 3 ? 22.0 : 0.0)));
		}
		var bfOnRight = (_stageBfSlot0X >= _stageDadSlot0X);
		var dirX:Float = (bfSide == bfOnRight) ? 1.0 : -1.0;
		return {
			x: (bfSide ? _stageBfSlot0X : _stageDadSlot0X) + dirX * extraX,
			y: (bfSide ? _stageBfSlot0Y : _stageDadSlot0Y) - extraY
		};
	}

	function computeTargetGroundedLimits(bfSide:Bool, isCustomSkin:Bool, isPlaceholder:Bool):{maxW:Float, maxH:Float, allowUpscale:Bool, maxUpscale:Float, stageScale:Float}
	{
		if (!_customSongStageActive)
			return {maxW: 450.0, maxH: 495.0, allowUpscale: false, maxUpscale: 1.0, stageScale: 1.0};

		var stSc:Float = bfSide ? _stageBfCharScale : _stageDadCharScale;
		if (Math.isNaN(stSc) || stSc <= 0.05) stSc = 1.0;

		if (!isCustomSkin && !isPlaceholder)
		{
			// native song character on its real stage -> keep PlayState scale
			return {maxW: 4096.0, maxH: 4096.0, allowUpscale: false, maxUpscale: 1.0, stageScale: stSc};
		}

		if (isPlaceholder)
		{
			// fallback placeholder before mod finishes downloading -> keep native 1x scale on normal stages
			// while shrinking on micro/pixel stages so placeholders never dwarf the stage
			var sideOrigH:Float = bfSide ? _stageOrigBfHeight : _stageOrigDadHeight;
			var capH:Float = (sideOrigH > 15.0 && sideOrigH < 320.0)
				? Math.max(64.0, sideOrigH * 1.15)
				: ((_stageOrigBfHeight > 40.0 || _stageOrigDadHeight > 40.0) ? Math.max(480.0, sideOrigH) : 560.0);
			return {maxW: 2048.0, maxH: capH, allowUpscale: false, maxUpscale: 1.0, stageScale: stSc};
		}

		// custom skin on real song stage -> apply stage char scale without inflating normal-sized skins
		var origH:Float = bfSide ? _stageOrigBfHeight : _stageOrigDadHeight;
		if (origH > 15.0)
			return {maxW: 2048.0, maxH: (origH < 320.0) ? Math.max(64.0, origH * 1.18) : Math.max(460.0, origH * 1.12), allowUpscale: false, maxUpscale: 1.0, stageScale: 1.0};
		return {maxW: 820.0, maxH: 820.0, allowUpscale: false, maxUpscale: 1.0, stageScale: 1.0};
	}

	function applyStageScaleAndAnchorToChar(
		ch:Character,
		nativeSX:Float,
		nativeSY:Float,
		bfSide:Bool,
		isCustomSkin:Bool,
		isPlaceholder:Bool,
		slotCenterX:Float,
		floorY:Float
	):OnlineCharPreviewUtil.GroundedCharResult
	{
		ch.scale.set(nativeSX * _serverCharScale, nativeSY * _serverCharScale);
		ch.onlineScaleRatio = _serverCharScale;
		var lim = computeTargetGroundedLimits(bfSide, isCustomSkin, isPlaceholder);
		if (Math.abs(lim.stageScale - 1.0) > 0.002)
		{
			ch.scale.set(nativeSX * lim.stageScale * _serverCharScale, nativeSY * lim.stageScale * _serverCharScale);
		}
		slotCenterX += _serverCharOffsetX;
		floorY += _serverCharOffsetY;
		if (!ch.isAnimateAtlas && ch.frameWidth > 0 && ch.frameHeight > 0)
		{
			ch.width = ch.frameWidth * Math.abs(ch.scale.x);
			ch.height = ch.frameHeight * Math.abs(ch.scale.y);
		}
		ch.dance();
		var idleAnim = ch.getAnimationName();
		if (idleAnim != null && idleAnim.length > 0 && ch.hasAnimation(idleAnim))
			ch.playAnim(idleAnim, true);

		// for custom skins on real song stages, keep 1:1 scale on standard stages and normalize extreme outliers
		// so custom skins always match stage scale
		if (_customSongStageActive && isCustomSkin)
		{
			var origH:Float = bfSide ? _stageOrigBfHeight : _stageOrigDadHeight;
			var stScRef:Float = bfSide ? _stageBfCharScale : _stageDadCharScale;
			if (Math.isNaN(stScRef) || stScRef <= 0.05) stScRef = 1.0;
			if (origH > 15.0)
			{
				var rawB = OnlineCharPreviewUtil.measureVisualBounds(ch);
				var curH:Float = rawB.height;
				var mult = 1.0;
				if (curH > 10.0)
				{
					var isMicroStageChar = (origH < 320.0 * stScRef);
					var saneFloorRef = Math.min(origH, 540.0 * stScRef);
					if (curH < saneFloorRef * 0.68)
						mult = (saneFloorRef * 0.95) / curH;
					else if (isMicroStageChar && curH > origH * 1.25)
						mult = Math.max(48.0, origH * 1.12) / curH;
					else if (!isMicroStageChar && curH > origH * 1.25 && curH > 540.0 * stScRef)
						mult = Math.max(origH * 1.12, 500.0 * stScRef) / curH;
				}
				mult = Math.max(0.14, Math.min(2.2, mult));
				if (Math.abs(mult - 1.0) > 0.015)
				{
					ch.scale.set(ch.scale.x * mult, ch.scale.y * mult);
					ch.onlineScaleRatio *= mult;
					if (!ch.isAnimateAtlas)
						ch.updateHitbox();
					else
						ch.origin.set(0, 0);
					var curAnimNorm = ch.getAnimationName();
					if (curAnimNorm != null && curAnimNorm.length > 0 && ch.hasAnimation(curAnimNorm))
						ch.playAnim(curAnimNorm, true);
				}
				return OnlineCharPreviewUtil.positionGrounded(ch, slotCenterX, floorY, 4096.0, 4096.0, false);
			}
		}

		return OnlineCharPreviewUtil.positionGrounded(ch, slotCenterX, floorY, lim.maxW, lim.maxH, lim.allowUpscale, lim.maxUpscale);
	}

	function syncLiveNativePsychAnchorIfNeeded(ch:Character, bfSide:Bool, slotIndex:Int, isCustomSkin:Bool, isPlaceholder:Bool):Bool
	{
		if (!_customSongStageActive || _stageIsVSlice || _stageIsCodenameXml) return false;
		if (slotIndex < 0 || isCustomSkin || isPlaceholder || ch == null || ch.isVSliceChar) return false;
		if (bfSide && _stageLiveAnchorSyncedBf) return false;
		if (!bfSide && _stageLiveAnchorSyncedDad) return false;

		// never let an actor left over from the PREVIOUS song lock the new stage's live anchor
		var expectedChar:String = bfSide ? _stageExpectedBfChar : _stageExpectedDadChar;
		var actualChar:String = (ch.curCharacter != null) ? ch.curCharacter.trim().toLowerCase() : '';
		if (expectedChar.length > 0 && actualChar.length > 0 && actualChar != expectedChar)
			return false;

		var bounds = OnlineCharPreviewUtil.measureVisualBounds(ch);
		var origX:Float = bfSide ? _stageRawOriginBfX : _stageRawOriginDadX;
		var origY:Float = bfSide ? _stageRawOriginBfY : _stageRawOriginDadY;
		var posX:Float = (ch.positionArray != null && ch.positionArray.length > 0 && Math.isFinite(ch.positionArray[0])) ? ch.positionArray[0] : 0.0;
		var posY:Float = (ch.positionArray != null && ch.positionArray.length > 1 && Math.isFinite(ch.positionArray[1])) ? ch.positionArray[1] : 0.0;
		var exactFeetX = origX + posX + (bounds.left + bounds.right) * 0.5;
		var exactFeetY:Float = origY + posY + bounds.bottom;
		if (!Math.isFinite(exactFeetX) || !Math.isFinite(exactFeetY)) return false;

		var prevX:Float = bfSide ? _stageBfSlot0X : _stageDadSlot0X;
		var prevY:Float = bfSide ? _stageBfSlot0Y : _stageDadSlot0Y;
		if (bfSide)
		{
			_stageLiveAnchorSyncedBf = true;
			_stageBfSlot0X = exactFeetX;
			_stageBfSlot0Y = exactFeetY;
			if (bounds.height > 20.0) _stageOrigBfHeight = bounds.height;
		}
		else
		{
			_stageLiveAnchorSyncedDad = true;
			_stageDadSlot0X = exactFeetX;
			_stageDadSlot0Y = exactFeetY;
			if (bounds.height > 20.0) _stageOrigDadHeight = bounds.height;
		}
		return (Math.abs(exactFeetX - prevX) > 4.0 || Math.abs(exactFeetY - prevY) > 4.0);
	}

	function frameCameraForCurrentStageAnchors(resetPan:Bool = false, animateTransition:Bool = false)
	{
		if (camStage == null || !_customSongStageActive) return;
		var stageCenterX = (_stageBfSlot0X + _stageDadSlot0X) * 0.5;
		var stageFloorY = Math.max(_stageBfSlot0Y, _stageDadSlot0Y);
		var spanX = Math.abs(_stageBfSlot0X - _stageDadSlot0X);
		var bfCharH:Float = (_stageOrigBfHeight > 15.0) ? _stageOrigBfHeight : 410.0;
		var dadCharH:Float = (_stageOrigDadHeight > 15.0) ? _stageOrigDadHeight : 420.0;
		var topHeadY = Math.min(_stageBfSlot0Y - bfCharH, _stageDadSlot0Y - dadCharH);
		var trueSpanY = Math.max(120.0, stageFloorY - topHeadY);
		// honor the song's exact native defaultZoom
		var nativeZoom = Math.max(0.32, Math.min(2.4, _stageRawDefaultZoom));
		var effZoom:Float = nativeZoom;
		var padX:Float = (_stageRawDefaultZoom > 1.2) ? 140.0 : 210.0;
		if (spanX > 140.0)
		{
			var fitZoomX = Math.max(240.0, FlxG.width - padX) / spanX;
			effZoom = Math.min(effZoom, fitZoomX);
		}
		var isNativeLimoStage = (_curLobbyStageIdx == 7 || _curLobbyStageIdx == 15);
		var topPad:Float = (_stageRawDefaultZoom > 1.2) ? (50.0 / Math.max(1.0, _stageRawDefaultZoom)) : (isNativeLimoStage ? 64.0 : 84.0);
		var totalVertNeed:Float = trueSpanY + topPad;
		var availH = Math.max(240.0, STAGE_FLOOR_SCREEN_Y - (isNativeLimoStage ? 18.0 : 56.0));
		if (totalVertNeed > 60.0)
		{
			var fitZoomY = availH / totalVertNeed;
			effZoom = Math.min(effZoom, fitZoomY);
		}
		effZoom = Math.max(0.24, Math.min(2.4, effZoom));
		var camScrollX = stageCenterX - FlxG.width * 0.5;
		var camScrollY = stageFloorY - FlxG.height * 0.5 - ((STAGE_FLOOR_SCREEN_Y - FlxG.height * 0.5) / effZoom);
		applyStageCameraBase(camScrollX, camScrollY, effZoom, resetPan, animateTransition);
	}

	function repositionStageActorsToStageAnchors()
	{
		var needCameraReframe = false;
		// sync live native Psych anchors first (slot 0 before teammates) so HashMap iteration order
		// can never anchor slot >= 1 to a stale pre-sync floor Y/X before slot 0 updates _stageDadSlot0Y/_stageBfSlot0Y
		if (_customSongStageActive && !_stageIsVSlice && !_stageIsCodenameXml && (!_stageLiveAnchorSyncedBf || !_stageLiveAnchorSyncedDad))
		{
			var orderedActors:Array<LobbyStageActor> = [];
			for (actor in stageActors)
				if (actor != null && actor.char != null && !actor.isCustomSkin && !actor.isPlaceholder)
					orderedActors.push(actor);
			orderedActors.sort(function(a:LobbyStageActor, b:LobbyStageActor):Int return a.slotIndex - b.slotIndex);
			for (actor in orderedActors)
			{
				if ((actor.bfSide && _stageLiveAnchorSyncedBf) || (!actor.bfSide && _stageLiveAnchorSyncedDad)) continue;
				try FlxTween.cancelTweensOf(actor.char) catch (_:Dynamic) {}
				try FlxTween.cancelTweensOf(actor.char.scale) catch (_:Dynamic) {}
				var tmpAnc = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
				applyStageScaleAndAnchorToChar(
					actor.char,
					actor.nativeScaleX,
					actor.nativeScaleY,
					actor.bfSide,
					actor.isCustomSkin,
					actor.isPlaceholder,
					tmpAnc.x,
					tmpAnc.y
				);
				if (syncLiveNativePsychAnchorIfNeeded(actor.char, actor.bfSide, actor.slotIndex, actor.isCustomSkin, actor.isPlaceholder))
					needCameraReframe = true;
			}
		}

		// anchor EVERY actor (slot 0, slot 1, slot 2...) against the finalized stage anchors
		for (pid => actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			// cancel both position AND scale spawn tweens before re-anchoring so a still-running 0.38s
			// spawn tween from the previous stage can never drag the character back to the wrong y/scale
			try FlxTween.cancelTweensOf(actor.char) catch (_:Dynamic) {}
			try FlxTween.cancelTweensOf(actor.char.scale) catch (_:Dynamic) {}
			var anc = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
			var grounded = applyStageScaleAndAnchorToChar(
				actor.char,
				actor.nativeScaleX,
				actor.nativeScaleY,
				actor.bfSide,
				actor.isCustomSkin,
				actor.isPlaceholder,
				anc.x,
				anc.y
			);
			actor.bounds = grounded.bounds;
			actor.heightScale = grounded.heightScale;
			actor.baseOffX = grounded.baseOffX;
			actor.baseOffY = grounded.baseOffY;
			actor.idleRawX = grounded.idleRawX;
			actor.idleRawY = grounded.idleRawY;
			var visTopY:Float = (actor.bounds != null) ? actor.bounds.top : 0.0;
			var baseX:Float = Math.round(actor.char.x);
			var baseY:Float = Math.round(actor.char.y);
			var curDrag = _actorDragTargets.get(pid);
			if (curDrag == null) curDrag = OnlineManager.lobbyCharOffsets.get(pid);
			var ox:Float = (curDrag != null) ? curDrag.ox : actor.dragOx;
			var oy:Float = (curDrag != null) ? curDrag.oy : actor.dragOy;
			try FlxTween.cancelTweensOf(actor.char) catch (_:Dynamic) {}
			try FlxTween.cancelTweensOf(actor.char.scale) catch (_:Dynamic) {}
			actor.char.alpha = 1.0;
			actor.baseWorldX = baseX;
			actor.baseWorldY = baseY;
			actor.dragOx = ox;
			actor.dragOy = oy;
			actor.char.setPosition(baseX + ox, baseY + oy);
			if (actor.plateBg != null)
			{
				inline function cancelPlateTween(sp:FlxSprite):Void
				{
					if (sp == null) return;
					try FlxTween.cancelTweensOf(sp) catch (_:Dynamic) {}
					sp.alpha = 1.0;
				}
				cancelPlateTween(actor.plateBg);
				cancelPlateTween(actor.plateTxt);
				cancelPlateTween(actor.plateAvatar);
				cancelPlateTween(actor.plateAvatarIcon);
				cancelPlateTween(actor.plateStatusTxt);
				cancelPlateTween(actor.pingBg);
				cancelPlateTween(actor.pingIcon);
				cancelPlateTween(actor.pingTxt);
				cancelPlateTween(actor.dlBarBg);
				cancelPlateTween(actor.dlBarFill);
				cancelPlateTween(actor.dlBarTxt);
				var screenCenterX:Float = worldToScreenX(anc.x + ox, 1.0);
				var screenHeadY:Float = worldToScreenY(baseY + oy + visTopY, 1.0);
				var cs:Float = _cardZoomScales.exists(pid) ? _cardZoomScales.get(pid) : actor.plateBg.scale.x;
				if (cs <= 0.01) cs = 1.0;
				var baseW:Float = (actor.plateBg.frameWidth > 0) ? actor.plateBg.frameWidth : actor.plateBg.width;
				var baseH:Float = (actor.plateBg.frameHeight > 0) ? actor.plateBg.frameHeight : actor.plateBg.height;
				var visW:Float = baseW * cs;
				var visH:Float = baseH * cs;
				var visLeft:Float = actor.plateBg.x + actor.plateBg.origin.x * (1.0 - cs);
				var visTop:Float = actor.plateBg.y + actor.plateBg.origin.y * (1.0 - cs);
				var newPillX = Math.max(8, Math.min(FlxG.width - visW - 8, Math.round(screenCenterX - visW * 0.5)));
				var newPillY = Math.max(24, Math.min(_dockY - visH - 18, Math.round(screenHeadY - visH - 22)));
				var dPx:Float = newPillX - visLeft;
				var dPy:Float = newPillY - visTop;
				actor.plateBg.setPosition(actor.plateBg.x + dPx, actor.plateBg.y + dPy);
				actor.basePlateX = actor.plateBg.x - ox * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM);
				actor.basePlateY = actor.plateBg.y - oy * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM);
				if (actor.plateTxt != null) { actor.plateTxt.x += dPx; actor.plateTxt.y += dPy; }
				if (actor.plateAvatar != null) { actor.plateAvatar.x += dPx; actor.plateAvatar.y += dPy; }
				if (actor.plateAvatarIcon != null) { actor.plateAvatarIcon.x += dPx; actor.plateAvatarIcon.y += dPy; }
				if (actor.plateStatusTxt != null) { actor.plateStatusTxt.x += dPx; actor.plateStatusTxt.y += dPy; }
				if (actor.pingBg != null) { actor.pingBg.x += dPx; actor.pingBg.y += dPy; }
				if (actor.pingIcon != null) { actor.pingIcon.x += dPx; actor.pingIcon.y += dPy; }
				if (actor.pingTxt != null) { actor.pingTxt.x += dPx; actor.pingTxt.y += dPy; }
				if (actor.dlBarBg != null) { actor.dlBarBg.x += dPx; actor.dlBarBg.y += dPy; }
				if (actor.dlBarFill != null) { actor.dlBarFill.x += dPx; actor.dlBarFill.y += dPy; }
				if (actor.dlBarTxt != null) { actor.dlBarTxt.x += dPx; actor.dlBarTxt.y += dPy; }
			}
		}
		if (needCameraReframe)
		{
			frameCameraForCurrentStageAnchors(false);
			for (pid => actor in stageActors)
			{
				if (actor == null || actor.char == null || actor.plateBg == null) continue;
				var anc = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
				var visTopY:Float = (actor.bounds != null) ? actor.bounds.top : 0.0;
				var screenCenterX:Float = worldToScreenX(anc.x + actor.dragOx, 1.0);
				var screenHeadY:Float = worldToScreenY(actor.baseWorldY + actor.dragOy + visTopY, 1.0);
				var cs:Float = _cardZoomScales.exists(pid) ? _cardZoomScales.get(pid) : actor.plateBg.scale.x;
				if (cs <= 0.01) cs = 1.0;
				var baseW:Float = (actor.plateBg.frameWidth > 0) ? actor.plateBg.frameWidth : actor.plateBg.width;
				var baseH:Float = (actor.plateBg.frameHeight > 0) ? actor.plateBg.frameHeight : actor.plateBg.height;
				var visW:Float = baseW * cs;
				var visH:Float = baseH * cs;
				var visLeft:Float = actor.plateBg.x + actor.plateBg.origin.x * (1.0 - cs);
				var visTop:Float = actor.plateBg.y + actor.plateBg.origin.y * (1.0 - cs);
				var newPillX = Math.max(8, Math.min(FlxG.width - visW - 8, Math.round(screenCenterX - visW * 0.5)));
				var newPillY = Math.max(24, Math.min(_dockY - visH - 18, Math.round(screenHeadY - visH - 22)));
				var dPx:Float = newPillX - visLeft;
				var dPy:Float = newPillY - visTop;
				actor.plateBg.setPosition(actor.plateBg.x + dPx, actor.plateBg.y + dPy);
				actor.basePlateX = actor.plateBg.x - actor.dragOx * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM);
				actor.basePlateY = actor.plateBg.y - actor.dragOy * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM);
				if (actor.plateTxt != null) { actor.plateTxt.x += dPx; actor.plateTxt.y += dPy; }
				if (actor.plateAvatar != null) { actor.plateAvatar.x += dPx; actor.plateAvatar.y += dPy; }
				if (actor.plateAvatarIcon != null) { actor.plateAvatarIcon.x += dPx; actor.plateAvatarIcon.y += dPy; }
				if (actor.plateStatusTxt != null) { actor.plateStatusTxt.x += dPx; actor.plateStatusTxt.y += dPy; }
				if (actor.pingBg != null) { actor.pingBg.x += dPx; actor.pingBg.y += dPy; }
				if (actor.pingIcon != null) { actor.pingIcon.x += dPx; actor.pingIcon.y += dPy; }
				if (actor.pingTxt != null) { actor.pingTxt.x += dPx; actor.pingTxt.y += dPy; }
				if (actor.dlBarBg != null) { actor.dlBarBg.x += dPx; actor.dlBarBg.y += dPy; }
				if (actor.dlBarFill != null) { actor.dlBarFill.x += dPx; actor.dlBarFill.y += dPy; }
				if (actor.dlBarTxt != null) { actor.dlBarTxt.x += dPx; actor.dlBarTxt.y += dPy; }
			}
			// Re-bake backdrop & frosted cards AFTER cards are at their new screen positions/scales
			refreshAllNameplateFrostedGlass(true);
		}
		else
		{
			_blurDirty = true;
			_blurForceCapture = true;
			if (_blurSettleTimer < 0.05) _blurSettleTimer = 0.05;
		}
		if (OnlineManager.room != null && OnlineManager.room.members != null)
		{
			for (m in OnlineManager.room.members)
			{
				if (m == null || m.id == null) continue;
				var ph = _loadingPlaceholders.get(m.id);
				if (ph != null)
				{
					clearSlotLoadingPlaceholder(m.id);
					if (!stageActors.exists(m.id) && !m.isSpectator)
						ensureSlotLoadingPlaceholder(m.id, m.bfSide, m.slotIndex);
				}
			}
		}
	}
	static inline final MAX_CHAR_DRAG_X:Float = 210.0;
	static inline final MAX_CHAR_DRAG_Y:Float = 120.0;
	var _actorDragTargets:Map<String, {ox:Float, oy:Float}> = new Map();
	var _draggingMyChar:Bool = false;
	var _resetCharPosBtn:MiuixButton = null;
	var _dragTouchId:Int = -1;
	var _dragStartUIX:Float = 0.0;
	var _dragStartUIY:Float = 0.0;
	var _dragInitOx:Float = 0.0;
	var _dragInitOy:Float = 0.0;
	var _dragLastSendAt:Float = 0.0;
	var _dragLastSentOx:Float = 0.0;
	var _dragLastSentOy:Float = 0.0;
	// stage-Editor style interactive camera pan & zoom on the live lobby stage
	var _stageCamBaseX:Float = 0.0;
	var _stageCamBaseY:Float = 0.0;
	var _stageCamBaseZoom:Float = STAGE_ZOOM;
	var _stageCamPanX:Float = 0.0;
	var _stageCamPanY:Float = 0.0;
	var _stageCamTargetPanX:Float = 0.0;
	var _stageCamTargetPanY:Float = 0.0;
	var _stageCamZoomMult:Float = 1.0;
	var _stageCamTargetZoomMult:Float = 1.0;
	var _panningStageCam:Bool = false;
	var _panTouchId:Int = -1;
	var _panStartUIX:Float = 0.0;
	var _panStartUIY:Float = 0.0;
	var _panInitX:Float = 0.0;
	var _panInitY:Float = 0.0;
	var _pinchingStageCam:Bool = false;
	var _pinchStartDist:Float = 0.0;
	var _pinchInitZoomMult:Float = 1.0;
	var _lastEmptyStageTapAt:Float = 0.0;
	var stageBgGroup:FlxGroup;
	var _lobbyBlurBackdrop:BitmapData = null;
	var _lobbyBlurSig:String = '';
	var _blurDirty:Bool = false;
	var _blurForceCapture:Bool = false;
	var _blurCooldown:Float = 0.0;
	var _blurSettleTimer:Float = 0.0;
	var _cardZoomScales:Map<String, Float> = new Map();
	var stageFgGroup:FlxGroup;
	var phillyWindow:FlxSprite = null;
	var phillyTrain:FlxSprite = null;
	var _phillyLightIdx:Int = 0;
	var _trainMoving:Bool = false;
	var _trainCooldown:Int = 0;

	// chat emoji picker popover
	var emojiPickerGroup:FlxGroup = null;
	var _emojiPickerOpen:Bool = false;

	// live stage characters (camStage) + screen-space nameplates & chat bubbles above heads (camUI)
	var stageCharsGroup:FlxGroup;
	var nameplatesGroup:FlxGroup;
	var chatBubblesGroup:FlxGroup;
	var joinFxGroup:FlxGroup;
	var stageActors:Map<String, LobbyStageActor> = new Map();
	var _prevLobbyReadyById:Map<String, Bool> = new Map();
	var _loadingPlaceholders:Map<String, OnlineCharPlaceholder> = new Map();
	var _pendingInitialStageBuild:Bool = false;
	var _chatBubbles:Map<String, LobbyChatBubble> = new Map();
	var _joinParticles:Array<LobbyJoinParticle> = [];
	var _knownMemberIds:Map<String, Bool> = new Map();
	var _rosterSeeded:Bool = false;
	var _lastSongSelectorId:String = '';
	var _djSeeded:Bool = false;
	var _focusChatNextFrame:Bool = false;
	var djToastBg:FlxSprite = null;
	var djToastTxt:FlxText = null;
	var _djToastTimer:Float = 0;
	var _stageRosterSig:String = '';
	var _pendingCharRefresh:Bool = false;
	var _roomUiDirty:Bool = false;
	var _roomUiPendingPreview:Bool = false;
	var _roomUiLastFlushAt:Float = 0.0;
	var _lastHeaderModeIsLan:Null<Bool> = null;
	var _wasTransferActive:Bool = false;
	var _stagePrepGen:Int = 0;
	var _badgeProbeEpoch:Int = 0;
	var _pendingSpawnQueue:Array<LobbySpawnPlanEntry> = [];
	var _previewLoadGen:Int = 0;
	var _previewLoadingKey:String = '';
	var _previewLoadingHasDisk:Bool = false;
	var _previewMissKey:String = '';
	var _previewMissAt:Float = 0.0;
	var _stateAlive:Bool = true;

	// background instrumental preview state + clickable spinning vinyl disc + hide stage toggle
	var _previewKey:String = '';
	var _previewPlaying:Bool = false;
	var _previewMutedByUser:Bool = false;
	var _activePreviewSound:Sound = null;
	var _fallbackBeatClock:Float = 0;
	var vinylDiscSpr:FlxSprite = null;
	var vinylOverlaySpr:FlxSprite = null;
	var _vinylSpinSpeed:Float = 0.0;
	var _vinylHovered:Bool = false;
	var _vinylLastActive:Null<Bool> = null;
	var hideStageBtn:MiuixButton = null;
	var hideStageIcon:FlxSprite = null;

	var _mouseUiPt:flixel.math.FlxPoint = flixel.math.FlxPoint.get();
	var _lastRosterSig:String = '';
	var _lastActorPan:Map<String, Float> = new Map();
	var _actorBadgeMuted:Map<String, Bool> = new Map();
	static final VOICE_MIC_WEIGHTS:Array<Float> = [0.68, 1.0, 0.86, 0.58];
	static final VOICE_BADGE_WEIGHTS:Array<Float> = [0.68, 1.0, 0.85, 0.62];

	static function getCachedCircleGraphic(size:Int, color:Int):FlxGraphic
	{
		var key = '__lobby_circ_${size}_' + StringTools.hex(color, 8);
		var cached = @:privateAccess OnlineUiKit.fetchCached(key);
		if (cached != null) return cached;
		return @:privateAccess OnlineUiKit.storeGraphic(key, MiuixUI.makeCircleBitmap(size, color));
	}

	static function destroyAndClearGroup(grp:FlxGroup)
	{
		if (grp == null || grp.members == null) return;
		for (m in grp.members)
			if (m != null)
			{
				try FlxTween.cancelTweensOf(m) catch (_:Dynamic) {}
				try m.destroy() catch (_:Dynamic) {}
			}
		grp.clear();
	}

	static function destroyAndClearSpriteGroup(grp:flixel.group.FlxSpriteGroup)
	{
		if (grp == null || grp.members == null) return;
		for (m in grp.members)
			if (m != null)
			{
				try FlxTween.cancelTweensOf(m) catch (_:Dynamic) {}
				try m.destroy() catch (_:Dynamic) {}
			}
		grp.clear();
	}

	@:access(openfl.media.Sound)
	@:access(flixel.sound.FlxSound)
	function disposeActivePreviewSound()
	{
		var snd = _activePreviewSound;
		_activePreviewSound = null;
		if (snd == null) return;
		if (FlxG.sound.music != null && FlxG.sound.music._sound == snd)
			FlxG.sound.music.stop();
		Paths.releaseStreamedSound(snd);
	}

	// top bar
	var headerTitle:FlxText;
	var headerSub:FlxText;
	#if windows
	var firewallBtn:MiuixButton;
	#end
	var codeBtn:MiuixButton;
	var codeEyeBtn:MiuixButton;
	var codeEyeOpenSpr:FlxSprite;
	var codeEyeOffSpr:FlxSprite;
	var _hideCodeIp:Bool = false;
	var skinBtn:MiuixButton;
	var skinBtnIcon:FlxSprite;

	// per-actor tracked graphic keys so switching characters/skins frees old 4K sheets immediately
	var _lobbyOwnedGraphicKeys:Map<String, Array<String>> = new Map();
	#if mobile
	var _lobbyHitboxEnabled:Bool = false;
	var _lobbyHitboxToggleBtn:MiuixButton = null;
	var _lobbyHitboxGroup:FlxGroup = null;
	var _lobbyHitboxLanes:Array<{bg:FlxSprite, x:Float, y:Float, w:Float, h:Float, flash:Float}> = [];
	#end

	// left-Edge slide-Out players drawer (glued edge arrow tab + smooth slide animation)
	var rosterSlideGroup:flixel.group.FlxSpriteGroup;
	var rosterDrawerGroup:FlxGroup;
	var _rosterOpen:Bool = false;
	var _rosterSlideX:Float = -396;
	var _rosterTargetX:Float = -396;
	static inline final ROSTER_DRAWER_W:Int = 396;
	static inline final ROSTER_DRAWER_H:Int = 368;
	static inline final ROSTER_DRAWER_Y:Float = 104;
	static inline final ROSTER_TAB_W:Int = 48;
	static inline final ROSTER_TAB_H:Int = 164;
	var rosterEdgeTabBg:FlxSprite;
	var rosterEdgeArrowSpr:FlxSprite;
	var rosterEdgeCountTxt:FlxText;
	var _rosterTabHovered:Bool = false;
	var swapSideBtn:MiuixButton;
	var swapSideIcon:FlxSprite;
	var rosterTitleTxt:FlxSprite;
	var rosterCountTxt:FlxText;
	var rosterGroup:flixel.group.FlxSpriteGroup;
	var rosterClickRows:Array<{playerId:String, x:Float, y:Float, w:Float, h:Float}> = [];
	var spectatorsTxt:FlxText;

	var songAccentStrip:FlxSprite;
	var songTitleTxt:FlxText;
	var songMetaTxt:FlxText;
	var songMetaChipsGroup:FlxGroup = null;
	var _lastMetaChipsSig:String = '';
	var songModTxt:FlxText;
	var _shadersBadgeCacheKey:String = '';
	var _shadersBadgeCached:Bool = false;
	var _keysBadgeCacheKey:String = '';
	var _keysBadgeCached:Int = 4;

	var idleControlsGroup:FlxGroup;
	var selectSongBtn:MiuixButton;
	var selectSongFullBtn:MiuixButton;
	var changeSongTopBtn:MiuixButton;
	var readyToggleBtn:MiuixButton;
	var readyToggleIcon:FlxSprite;
	var settingsToggleBtn:MiuixButton;
	var voiceMicBtn:MiuixButton;
	var voiceMicIcon:FlxSprite;
	var voiceMicWaveSpr:FlxSprite;
	var voiceMicWaveBmp:BitmapData;
	var voiceMicWaveGfx:FlxGraphic;
	var voiceMicWaveDynamic:Bool = false;
	var voiceMicWaveIsOn:Bool = false;
	var voiceMicWaveTick:Float = 0.0;
	var voiceMicLastState:Int = -1;
	var voiceMicLastBlurSig:String = '';
	var voiceMicBgNormBmp:BitmapData = null;
	var voiceMicBgHovBmp:BitmapData = null;
	var voiceMicBgNormGfx:FlxGraphic = null;
	var voiceMicBgHovGfx:FlxGraphic = null;
	var _voiceUiPhase:Float = 0.0;
	var voiceOverlayGroup:FlxGroup;
	var _actorVoiceBadges:Map<String, {bg:FlxSprite, icon:FlxSprite, wave:FlxSprite, waveBmp:BitmapData, waveGfx:FlxGraphic, waveDynamic:Bool, waveTick:Float, alpha:Float}> = new Map();
	static var _voiceWaveShape:openfl.display.Shape = null;
	var _actorStatusIcons:Map<String, {deaf:FlxSprite, skinHid:FlxSprite}> = new Map();
	var _statusTipBg:FlxSprite;
	var _statusTipTxt:FlxText;
	var _statusTipLastText:String = '';
	var _statusTipMobileTimer:Float = 0.0;
	var _statusTipMobileText:String = '';
	var _statusTipMobileX:Float = 0.0;
	var _statusTipMobileY:Float = 0.0;
	var guestQuickSwapBtn:MiuixButton;
	var guestQuickSwapIcon:FlxSprite;
	var guestQuickSkinBtn:MiuixButton;
	var guestQuickSkinIcon:FlxSprite;
	var _actorSwapOrigin:Map<String, {x:Float, y:Float, bfSide:Bool}> = new Map();
	var _cachedSongCharsKey:String = '';
	var _cachedSongChars:{p1:String, p2:String, charMod:String} = null;
	var readyStatusDot:FlxSprite;
	var readyStatusTxt:FlxText;
	var readyProgressBg:FlxSprite;
	var readyProgressFill:FlxSprite;
	var _dockProgressW:Int = 746;
	var retrySyncBtn:MiuixButton;
	var startMatchBtn:MiuixButton;
	var _lastHostReadyStyle:Int = -1;
	var bgSyncPillBtn:MiuixButton;
	var bgSyncPillIcon:FlxSprite;

	// character-click contextual icon menu + hover tooltip
	var charCtxGroup:FlxGroup;
	var charCtxTargetId:String = null;
	var charCtxPanelX:Float = 0;
	var charCtxPanelY:Float = 0;
	var charCtxPanelW:Float = 0;
	var charCtxPanelH:Float = 0;
	var _ctxActionConsumedClick:Bool = false;
	var charCtxItems:Array<{btn:MiuixButton, icon:FlxSprite, tip:String, cx:Float, cy:Float}> = [];
	var charCtxTipBg:FlxSprite;
	var charCtxTipTxt:FlxText;
	var _lastCtxTipText:String = '';
	var _charCtxLastAnchorX:Float = 0;
	var _charCtxLastAnchorY:Float = 0;
	var _charCtxVolTrackX:Float = 0;
	var _charCtxVolTrackY:Float = 0;
	var _charCtxVolTrackW:Float = 0;
	var _charCtxVolTrackH:Float = 12;
	var _charCtxVolDragging:Bool = false;
	var charCtxVolFill:FlxSprite = null;
	var charCtxVolKnob:FlxSprite = null;
	var charCtxVolValTxt:FlxText = null;
	var charCtxVolIcon:FlxSprite = null;

	var _emojiPickerPos:{x:Float, y:Float, w:Int} = null;
	var _settingsDrawerPos:{x:Float, w:Int, dockY:Float} = null;
	var _settingsDrawerBuilt:Bool = false;
	var _emojiPickerBuilt:Bool = false;

	// floating host room settings popover & settings mode choice menu
	var settingsDrawerGroup:FlxGroup;
	var _settingsOpen:Bool = false;
	var settingsChoiceGroup:FlxGroup;
	var _settingsChoiceOpen:Bool = false;
	var settingsChoiceRoomBtn:MiuixButton;
	var settingsChoiceAddPlayerBtn:MiuixButton;
	var settingsChoiceGameBtn:MiuixButton;
	var settingsMicGainValTxt:FlxText;
	var settingsMicGainFill:FlxSprite;
	var settingsVoiceVolValTxt:FlxText;
	var settingsVoiceVolFill:FlxSprite;
	var settingsChoiceMuteAllBtn:MiuixButton;
	var drawerMuteAllBtn:MiuixButton;
	var _voiceDuckHold:Float = 0.0;
	var _voiceDuckVol:Float = 0.62;

	// fair-Play asymmetric chart duet prompt
	var asymGroup:FlxGroup;
	var _asymOpen:Bool = false;
	var _asymCheckedKey:String = '';
	var _asymSuggestedSide:String = 'bf';
	var asymTitleTxt:FlxText;
	var asymCountsTxt:FlxText;
	var asymDescTxt:FlxText;
	var asymEnableBtn:MiuixButton;
	var syncModeBtn:MiuixButton;
	var fullModGroup:FlxGroup;
	var fullModTitleTxt:FlxText;
	var fullModBodyTxt:FlxText;
	var fullModYesBtn:MiuixButton;
	var fullModNoBtn:MiuixButton;
	var _fullModWarnMode:Bool = false;
	var _lastFullModKey:String = '';
	var streamOptBtn:MiuixButton;
	var winCondBtn:MiuixButton;
	var skinsAllowBtn:MiuixButton;
	var modchartsBtn:MiuixButton;
	var notesOnlyBtn:MiuixButton;
	var _lastSyncedHostTurnCd:Null<Bool> = null;
	var shadersRuleBtn:MiuixButton;
	var sideModeBtn:MiuixButton;
	var fairPlayBtn:MiuixButton;
	var privacyBtn:MiuixButton;
	var roomPassField:MiuixInputField;
	var roomPassStateTxt:FlxText;
	var roomPassSetBtn:MiuixButton;
	var roomPassClearBtn:MiuixButton;

	// dedicated sync confirmation card
	var confirmGroup:FlxGroup;
	var confirmTitleTxt:FlxText;
	var confirmMetaTxt:FlxText;
	var confirmDetailTxt:FlxText;
	var confirmMirrorBtn:MiuixButton;
	var confirmDownloadBtn:MiuixButton;
	var confirmDeclineBtn:MiuixButton;

	// dedicated live download / transfer HUD card (can be minimized to background)
	var _transferMinimized:Bool = false;
	var progressGroup:FlxGroup;
	var progressPhaseBg:FlxSprite;
	var progressPhaseTxt:FlxText;
	var progressCloudIcon:FlxSprite;
	var progressSubTxt:FlxText;
	var _progressSubBaseX:Float = 0;
	var _progressSubBaseW:Float = 0;
	var progressPctTxt:FlxText;
	var progressBar:OnlineTransferBar;
	var progressEtaTxt:FlxText;
	var progressHideBtn:MiuixButton;
	var progressHideIcon:FlxSprite;
	var inviteFriendsBtn:MiuixButton;

	// right dock: room chat
	var chatFeedTxt:FlxText;
	var chatEmojiGroup:FlxGroup;
	var _chatMeasureTxt:FlxText;
	var chatKeyCapBg:FlxSprite;
	var chatKeyBtnTxt:FlxText;
	var _chatKeyAnchorX:Float = 0;
	var _chatHeaderY:Float = 0;
	var _chatHeaderRightX:Float = 0;
	var _chatKeyHitX:Float = 0;
	var _chatKeyHitY:Float = 0;
	var _chatKeyHitW:Float = 0;
	var _chatKeyHitH:Float = 0;
	var _chatKeyHovered:Bool = false;
	var _rebindingChatKey:Bool = false;
	var _lastChatCapSig:String = '';
	var micKeyCapIcon:FlxSprite;
	var micKeyCapBg:FlxSprite;
	var micKeyBtnTxt:FlxText;
	var _micKeyHitX:Float = 0;
	var _micKeyHitY:Float = 0;
	var _micKeyHitW:Float = 0;
	var _micKeyHitH:Float = 0;
	var _micKeyHovered:Bool = false;
	var _rebindingMicKey:Bool = false;
	var _lastMicCapSig:String = '';
	var emoteKeyLblTxt:FlxText;
	var emoteKeyCapBg:FlxSprite;
	var emoteKeyBtnTxt:FlxText;
	var _emoteBtnHitX:Float = 0;
	var _emoteBtnHitY:Float = 0;
	var _emoteBtnHitW:Float = 0;
	var _emoteBtnHitH:Float = 0;
	var _emoteKeyHitX:Float = 0;
	var _emoteKeyHitY:Float = 0;
	var _emoteKeyHitW:Float = 0;
	var _emoteKeyHitH:Float = 0;
	var _emoteKeyHovered:Bool = false;
	var _rebindingEmoteKey:Bool = false;
	var _lastEmoteCapSig:String = '';
	var emoteWheel:online.OnlineEmoteWheel = null;
	var _lobbyHeldPoseStack:Array<Int> = [];
	var _lobbyKeyHeld:Array<Bool> = [false, false, false, false];
	var _lobbyHoldElapsed:Float = 0.0;
	var _lobbyMobileHeldDir:Int = -1;
	var _chatScrollOffset:Int = 0;
	var _chatBoxX:Float = 0;
	var _chatBoxY:Float = 0;
	var _chatBoxW:Float = 0;
	var _chatBoxH:Float = 0;
	var _chatDragActive:Bool = false;
	var _chatDragLastY:Float = 0;
	var _chatDragAccum:Float = 0;
	var chatField:MiuixInputField;
	var noticeBg:FlxSprite;
	var noticeTxt:FlxText;
	var _noticeTimer:Float = 0;
	var _gainToast:online.competitive.FreeplayGainToast = null;
	var _builtThemeDark:Bool = true;
	var _themePollTimer:Float = 0.0;
	var _wasSubStateOpen:Bool = false;

	override function create()
	{
		var _rcT0:Float = haxe.Timer.stamp();
		// detach any stopped song Inst.ogg from FlxG.sound.music before eviction so its 50-150 MB PCM buffer frees immediately
		if (FlxG.sound.music != null && !FlxG.sound.music.playing)
		{
			try
			{
				FlxG.sound.music.stop();
				@:privateAccess FlxG.sound.music._sound = null;
			}
			catch (_:Dynamic) {}
		}
		var softReturnFromPicker:Bool = skipHeavyCleanupOnCreate;
		skipHeavyCleanupOnCreate = false;
		states.PlayState.SONG = null;
		backend.CNECompact.clearPendingSong();
		if (!softReturnFromPicker)
		{
			if (states.PlayState.instance == null)
			{
				try { backend.CNECompact.clearCaches(); } catch (_:Dynamic) {}
			}
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory(true);
		}
		else
		{
			Paths.clearUnusedMemory(false);
		}
		super.create();
		FlxG.animationTimeScale = 1.0;
		FlxG.timeScale = 1.0;
		#if FLX_PITCH
		if (FlxG.sound.music != null) FlxG.sound.music.pitch = 1.0;
		#end
		backend.CrashRecoveryUtil.recordContext('OnlineRoomState', OnlineManager.room != null ? OnlineManager.room.id : '', '');
		FlxG.mouse.visible = true;
		persistentUpdate = true;
		_builtThemeDark = OnlineUiKit.isDarkMode;

		if (OnlineManager.room == null)
		{
			MusicBeatState.switchState(new OnlineMenuState('Not in a room.'));
			return;
		}

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Multiplayer Hub", 'Room ${OnlineManager.room.id}');
		#end

		Conductor.bpm = 102;
		Conductor.songPosition = 0;

		var roomLayout = !OnlineManager.isLanMode ? online.OnlineServerInfo.getRoomLayout() : null;
		_stageZoomEff = (roomLayout != null && roomLayout.stageZoom != null) ? roomLayout.stageZoom : STAGE_ZOOM;
		_stageCenterXEff = (roomLayout != null && roomLayout.stageCenterX != null) ? roomLayout.stageCenterX : STAGE_CENTER_WORLD_X;
		_stageFloorYEff = (roomLayout != null && roomLayout.stageFloorY != null) ? roomLayout.stageFloorY : STAGE_FLOOR_WORLD_Y;
		_stageFloorScreenYEff = (roomLayout != null && roomLayout.stageFloorScreenY != null) ? roomLayout.stageFloorScreenY : STAGE_FLOOR_SCREEN_Y;
		_serverCharScale = (roomLayout != null) ? roomLayout.charScale : 1.0;
		_serverCharOffsetX = (roomLayout != null) ? roomLayout.charOffsetX : 0.0;
		_serverCharOffsetY = (roomLayout != null) ? roomLayout.charOffsetY : 0.0;

		camStage = initPsychCamera();
		camStage.bgColor = OnlineUiKit.isDarkMode ? 0xFF0A0D18 : OnlineUiKit.BG_CANVAS;
		camStage.zoom = _stageZoomEff;
		var scrollX = _stageCenterXEff - FlxG.width * 0.5;
		var scrollY = _stageFloorYEff - FlxG.height * 0.5 - ((_stageFloorScreenYEff - FlxG.height * 0.5) / _stageZoomEff);
		_stageCamBaseX = scrollX;
		_stageCamBaseY = scrollY;
		_stageCamBaseZoom = _stageZoomEff;
		camStage.scroll.set(scrollX, scrollY);

		camUI = new FlxCamera();
		camUI.bgColor.alpha = 0;
		FlxG.cameras.add(camUI, false);

		_panelW = Std.int(Math.min(FlxG.width - 36, 1236));
		_ox = Math.floor((FlxG.width - _panelW) * 0.5);
		_oy = 10;
		var dockOff:Float = (roomLayout != null) ? roomLayout.dockOffsetY : 0.0;
		_dockY = (roomLayout != null && !roomLayout.showDock)
			? (FlxG.height + 200.0)
			: Math.max(80.0, Math.min(FlxG.height - 60.0, 524.0 + dockOff));

		stageBgGroup = new FlxGroup();
		add(stageBgGroup);
		_pendingInitialStageBuild = true;
		buildStageDockBackdrop();

		stageCharsGroup = new FlxGroup();
		add(stageCharsGroup);

		stageFgGroup = new FlxGroup();
		add(stageFgGroup);

		nameplatesGroup = new FlxGroup();
		add(nameplatesGroup);

		chatBubblesGroup = new FlxGroup();
		add(chatBubblesGroup);

		joinFxGroup = new FlxGroup();
		add(joinFxGroup);

		if (OnlineManager.room != null)
		{
			if (OnlineManager.room.members != null)
			{
				for (m in OnlineManager.room.members)
					if (m != null && m.id != null) _knownMemberIds.set(m.id, true);
			}
			_rosterSeeded = true;
			_lastSongSelectorId = OnlineManager.room.songSelectorId != null ? OnlineManager.room.songSelectorId : '';
			_djSeeded = true;
		}

		buildLobbyUI();
		_serverRoomButtonsGroup = new FlxGroup();
		add(_serverRoomButtonsGroup);
		refreshServerRoomLayout();
		_prevOnServerInfoUpdated = online.OnlineServerInfo.onUpdated;
		online.OnlineServerInfo.onUpdated = function()
		{
			if (_prevOnServerInfoUpdated != null) _prevOnServerInfoUpdated();
			if (!exists || !alive || !_stateAlive) return;
			refreshServerRoomLayout();
		};
		if (!OnlineManager.isLanMode && OnlineManager.isLoggedIn())
			OnlineManager.requestFriendsList();

		OnlineManager.onRoomUpdated = function()
		{
			_roomUiDirty = true;
			_roomUiPendingPreview = true;
		};
		OnlineManager.onServerStatsUpdated = function() { _roomUiDirty = true; };
		OnlineManager.onModPromptChanged = function()
		{
			_stageRosterSig = '';
			refreshUI();
		};
		OnlineManager.onFullModPromptChanged = function()
		{
			if (FlxG.state == this) refreshFullModPromptUI();
		};
		OnlineManager.onSongPreviewReady = function()
		{
			_stageRosterSig = '';
			rebuildLobbyStageChars();
			var r = OnlineManager.room;
			var me = OnlineManager.getLocalPlayer();
			var hasSong:Bool = (r != null && r.song != null && r.song.trim().length > 0);
			var canRead:Bool = hasSong && (r.isBaseSong || OnlineManager.isSongProvider() || (me != null && me.modState == 'ready'));
			var optStageTag:String = OnlineCharPreviewUtil.getRoomOptModeTag();
			var rawSongIdKey = hasSong ? '${r.modFolder}::${r.songPath}::${r.song}::${r.isBaseSong ? 1 : 0}' : '__DEFAULT__';
			var stageVtKey:String = hasSong ? OnlineManager.resolveRoomVoiceTrack(r) : '';
			var expectedStageKey = canRead ? '$rawSongIdKey::${r.diff}::$stageVtKey::$optStageTag' : '__DEFAULT__';
			// never destroy & remount an already-mounted stage when a skin-only sync finishes
			// only force a retry when the stage isn't mounted yet or the song/opt key actually changed
			if (!_usingSongStageBg || _activeSongStageKey != expectedStageKey)
			{
				_activeSongStageKey = '';
				syncSongStageBackground();
			}
			tryPlaySongPreview(false);
		};
		OnlineManager.onLobbyPose = function(fromId:String, dir:Int, hold:Bool, miss:Bool)
		{
			if (dir < 0) releaseRemoteLobbyPose(fromId);
			else playLobbyPose(fromId, dir, false, hold, miss);
		};
		OnlineManager.onLobbyEmote = function(fromId:String, animName:String) playLobbyEmote(fromId, animName, false);
		OnlineManager.onLobbyMove = function(fromId:String, ox:Float, oy:Float)
		{
			if (fromId == null || fromId.length == 0 || fromId == OnlineManager.myId) return;
			_actorDragTargets.set(fromId, {
				ox: Math.max(-MAX_CHAR_DRAG_X, Math.min(MAX_CHAR_DRAG_X, ox)),
				oy: Math.max(-MAX_CHAR_DRAG_Y, Math.min(MAX_CHAR_DRAG_Y, oy))
			});
		};
		OnlineManager.onChatAdded = function(entry:OnlineChatEntry)
		{
			if (_chatScrollOffset > 0) _chatScrollOffset++;
			refreshChat();
			if (entry != null && !entry.system && entry.text != null && entry.text.trim().length > 0)
				spawnLobbyChatBubble(entry.from, OnlineManager.resolveDisplayName(entry.from, entry.name, entry.isAccount, entry.displayName), entry.text, entry.color);
			try
			{
				var isSys:Bool = (entry != null && entry.system);
				var snd = FlxG.sound.play(Paths.sound('scrollMenu', false), isSys ? 0.50 : 0.78);
				#if (FLX_PITCH && !mobile)
				if (snd != null) snd.pitch = isSys ? 1.08 : 1.32;
				#end
			}
			catch (_:Dynamic) {}
		};
		OnlineManager.onErrorMessage = function(msg:String) showNotice(msg, MiuixUI.COL_ERROR_TXT);
		OnlineManager.onDetailedError = function(title:String, details:String) openErrorModal(title, details);
		OnlineManager.onSyncNotice = function(msg:String) showNotice(msg, OnlineUiKit.ACCENT_AMBER_TXT);
		OnlineVoiceChat.onVoiceNotice = function(msg:String) showNotice(msg, OnlineUiKit.ACCENT_CYAN);
		OnlineVoiceChat.onNeedConsentModal = function()
		{
			if (!exists || !alive || !_stateAlive || subState != null) return;
			openSubState(new OnlineVoiceConsentSubState(function(accepted:Bool)
			{
				if (!exists || !alive || !_stateAlive) return;
				if (accepted) OnlineVoiceChat.startMic();
				refreshVoiceMicButtonVisuals(true);
			}));
		};
		OnlineManager.onLeftRoom = function(reason:String)
		{
			if (!exists || !alive || !_stateAlive) return;
			_stateAlive = false;
			restoreMenuMusic();
			PsychUIInputText.focusOn = null;
			flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
			flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new OnlineMenuState(reason));
		};
		OnlineManager.onServerUpdate = function(latestVer:String, midSong:Bool)
		{
			if (!midSong && exists && alive && _stateAlive)
			{
				_stateAlive = false;
				OnlineManager.pendingServerUpdateVersion = latestVer;
				restoreMenuMusic();
				PsychUIInputText.focusOn = null;
				flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
				flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
				MusicBeatState.switchState(new OnlineMenuState(''));
			}
		};
		OnlineManager.onEnterPlayState = function(data:Dynamic)
		{
			PsychUIInputText.focusOn = null;
			OnlineManager.launchPlayStateFromMatch(data);
		};

		#if sys
		OnlineModSync.onGuestFileReceived = function(destPath:String, relPath:String)
		{
			if (!exists || !alive || !_stateAlive || relPath == null) return;
			var low = relPath.toLowerCase();
			if ((low.startsWith('songs/') || low.indexOf('/songs/') >= 0) && low.endsWith('.ogg') && (low.indexOf('/inst') >= 0 || low.indexOf('/song/inst') >= 0))
			{
				tryPlaySongPreview(true);
			}
			else if ((low.startsWith('data/') || low.indexOf('/data/') >= 0 || low.indexOf('/charts/') >= 0) && low.endsWith('.json'))
			{
				if (_previewPlaying)
				{
					var bpm = readPreviewBpmFromDisk(destPath);
					if (bpm > 30) Conductor.bpm = bpm;
				}
				else
				{
					_previewMissKey = '';
					tryPlaySongPreview(false);
				}
				Paths.clearMissingImageCache();
				_pendingCharRefresh = true;
			}
			else if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.json') || low.endsWith('.lua') || low.endsWith('.hx') || low.endsWith('.hxc'))
			{
				Paths.clearMissingImageCache();
				if (hasPendingLobbyCharUpgrade()
					|| low.startsWith('_online_skins/')
					|| low.startsWith('characters/')
					|| low.indexOf('/characters/') >= 0
					|| low.startsWith('images/characters/'))
					_pendingCharRefresh = true;
				if (!_usingSongStageBg && _stageRetryPendingKey.length > 0
					&& (low.startsWith('stages/') || low.startsWith('data/stages/') || low.indexOf('/stages/') >= 0 || low.startsWith('images/')))
					_stageRetryTimer = Math.min(_stageRetryTimer, 0.25);
			}
		};
		#end

		emoteWheel = new online.OnlineEmoteWheel(camUI, function(animName:String)
		{
			playLobbyEmote(OnlineManager.myId, animName, true);
		});
		add(emoteWheel);

		refreshUI();
		refreshChat();
		if (OnlineManager.room == null || OnlineManager.room.song == null || OnlineManager.room.song.length == 0)
			OnlineMenuState.playOnlineLobbyMusic();
		tryPlaySongPreview(false);

		if (OnlineManager.pendingDetailedError != null)
		{
			var pe = OnlineManager.pendingDetailedError;
			OnlineManager.pendingDetailedError = null;
			openErrorModal(pe.title, pe.details);
		}
		var _rcDt:Int = Math.round((haxe.Timer.stamp() - _rcT0) * 1000);
		if (_rcDt >= 30) OnlineManager.logFreeze('ONL:ROOM_CREATE', 'dt=' + _rcDt + 'ms');
	}

	function openErrorModal(title:String, details:String)
	{
		if (!exists || !alive) return;
		PsychUIInputText.focusOn = null;
		showNotice(title, MiuixUI.COL_ERROR_TXT);
		if (subState != null) closeSubState();
		openSubState(new OnlineErrorSubState(title, details));
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	inline function worldToScreenX(wx:Float, sf:Float = 1.0):Float
	{
		return (wx - camStage.scroll.x * sf - FlxG.width * 0.5) * camStage.zoom + FlxG.width * 0.5;
	}

	inline function worldToScreenY(wy:Float, sf:Float = 1.0):Float
	{
		return (wy - camStage.scroll.y * sf - FlxG.height * 0.5) * camStage.zoom + FlxG.height * 0.5;
	}

	static function stageIndexForRoomId(roomId:String, totalStages:Int):Int
	{
		if (totalStages <= 0) return 0;
		var key:String = (roomId != null) ? roomId.trim().toUpperCase() : '';
		if (key.length == 0) return FlxG.random.int(0, totalStages - 1);
		if (_roomStageById.exists(key))
			return _roomStageById.get(key) % totalStages;
		// Only roll local random if the room genuinely has a placeholder ID ('LAN' / 'LOCAL');
		// real 6-char LAN & cloud room codes hash deterministically so host & guests always see the exact same stage
		if (key == 'LAN' || key == 'LOCAL')
		{
			var lanPick:Int = FlxG.random.int(0, totalStages - 1);
			_roomStageById.set(key, lanPick);
			return lanPick;
		}
		// deterministic FNV-1a hash of the room code so host & guests get the exact same stage
		// and returning from Freeplay / PlayState / results always keeps the room's original stage
		var h = 216613626;
		for (i in 0...key.length)
			h = ((h ^ key.charCodeAt(i)) * 16777619) & 0x7FFFFFFF;
		var idx:Int = h % totalStages;
		_roomStageById.set(key, idx);
		return idx;
	}

	static function lobbyStageBgColor(idx:Int):Int
	{
		return switch (idx)
		{
			case 0: 0xFF1C1622;
			case 1: 0xFF141220;
			case 3: 0xFF125B79;
			case 4: 0xFFA0C3FF;
			case 5: 0xFFEBB276;
			case 6: 0xFF101224;
			case 7: 0xFF3A1D4D;
			case 8: 0xFF222026;
			case 9: 0xFF242336;
			case 10: 0xFF0A0D18;
			case 11: 0xFF125B79;
			case 12: 0xFFA0C3FF;
			case 13: 0xFFE3A26D;
			case 14: 0xFF282B36;
			case 15: 0xFF2B1740;
			case 16: 0xFF23062D;
			case 17, 18: 0xFF000000;
			case 19: 0xFF101322;
			default: 0xFF0A0D18;
		};
	}

	static function lobbyStageLayersForIndex(idx:Int):Array<{key:String, lib:String}>
	{
		return switch (idx)
		{
			case 0: [
				{key: 'stageback', lib: 'week1'},
				{key: 'stagefront', lib: 'week1'},
				{key: 'stagecurtains', lib: 'week1'}
			];
			case 1: [{key: 'halloween_bg_low', lib: 'week2'}];
			case 3: [
				{key: 'christmas/bgWalls', lib: 'week5'},
				{key: 'christmas/christmasTree', lib: 'week5'},
				{key: 'christmas/fgSnow', lib: 'week5'}
			];
			case 4: [
				{key: 'weeb/weebSky', lib: 'week6'},
				{key: 'weeb/weebSchool', lib: 'week6'},
				{key: 'weeb/weebStreet', lib: 'week6'}
			];
			case 5: [
				{key: 'tankSky', lib: 'week7'},
				{key: 'tankMountains', lib: 'week7'},
				{key: 'tankBuildings', lib: 'week7'},
				{key: 'tankRuins', lib: 'week7'},
				{key: 'tankGround', lib: 'week7'}
			];
			case 6: [
				{key: 'phillyStreets/phillySkybox', lib: 'weekend1'},
				{key: 'phillyStreets/phillySkyline', lib: 'weekend1'},
				{key: 'phillyStreets/phillyForegroundCity', lib: 'weekend1'},
				{key: 'phillyStreets/phillyForeground', lib: 'weekend1'}
			];
			case 7: [
				{key: 'limo/limoSunset', lib: 'week4'},
				{key: 'limo/bgLimo', lib: 'week4'},
				{key: 'limo/limoDrive', lib: 'week4'}
			];
			case 8: [ // stageErect
				{key: 'erect/crowd', lib: 'week1'},
				{key: 'erect/brightLightSmall', lib: 'week1'},
				{key: 'erect/bg', lib: 'week1'},
				{key: 'erect/server', lib: 'week1'},
				{key: 'erect/lightgreen', lib: 'week1'},
				{key: 'erect/lightred', lib: 'week1'},
				{key: 'erect/orangeLight', lib: 'week1'},
				{key: 'erect/lights', lib: 'week1'},
				{key: 'erect/lightAbove', lib: 'week1'}
			];
			case 9: [ // spookyErect
				{key: 'erect/bgtrees', lib: 'week2'},
				{key: 'erect/bgDark', lib: 'week2'},
				{key: 'erect/stairsDark', lib: 'week2'}
			];
			case 10: [ // phillyErect
				{key: 'philly/erect/sky', lib: 'week3'},
				{key: 'philly/erect/city', lib: 'week3'},
				{key: 'philly/win', lib: 'week3'},
				{key: 'philly/erect/behindTrain', lib: 'week3'},
				{key: 'philly/train', lib: 'week3'},
				{key: 'philly/erect/street', lib: 'week3'}
			];
			case 11: [ // mallErect
				{key: 'christmas/erect/bgWalls', lib: 'week5'},
				{key: 'christmas/erect/upperBop', lib: 'week5'},
				{key: 'christmas/erect/bgEscalator', lib: 'week5'},
				{key: 'christmas/erect/christmasTree', lib: 'week5'},
				{key: 'christmas/erect/white', lib: 'week5'},
				{key: 'christmas/fgSnow', lib: 'week5'}
			];
			case 12: [ // schoolErect
				{key: 'weeb/erect/weebSky', lib: 'week6'},
				{key: 'weeb/erect/weebBackTrees', lib: 'week6'},
				{key: 'weeb/erect/weebSchool', lib: 'week6'},
				{key: 'weeb/erect/weebStreet', lib: 'week6'},
				{key: 'weeb/erect/weebTreesBack', lib: 'week6'},
				{key: 'weeb/erect/weebTrees', lib: 'week6'},
				{key: 'weeb/erect/petals', lib: 'week6'}
			];
			case 13: [ // tankErect
				{key: 'erect/bg', lib: 'week7'},
				{key: 'erect/bricksGround', lib: 'week7'}
			];
			case 14: [ // phillyStreetsErect
				{key: 'phillyStreets/erect/phillySkybox', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillySkyline', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillyForegroundCity', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillyConstruction', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillyHighwayLights', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillyHighway', lib: 'weekend1'},
				{key: 'phillyStreets/erect/greyGradient', lib: 'weekend1'},
				{key: 'phillyStreets/erect/phillyForeground', lib: 'weekend1'},
				{key: 'phillyStreets/erect/mistMid', lib: 'weekend1'},
				{key: 'phillyStreets/erect/mistBack', lib: 'weekend1'}
			];
			case 15: [ // limoErect
				{key: 'limo/erect/limoSunset', lib: 'week4'},
				{key: 'limo/erect/bgLimo', lib: 'week4'},
				{key: 'limo/erect/limoDrive', lib: 'week4'},
				{key: 'limo/erect/mistMid', lib: 'week4'},
				{key: 'limo/erect/mistBack', lib: 'week4'}
			];
			case 16: [ // mallEvil
				{key: 'christmas/evilBG', lib: 'week5'},
				{key: 'christmas/evilTree', lib: 'week5'},
				{key: 'christmas/evilSnow', lib: 'week5'}
			];
			case 17: [ // schoolEvil
				{key: 'weeb/evil/weebBackTrees', lib: 'week6'},
				{key: 'weeb/evil/weebSchool', lib: 'week6'},
				{key: 'weeb/evil/weebStreet', lib: 'week6'},
				{key: 'weeb/evil/weebTrees', lib: 'week6'}
			];
			case 18: [ // schoolEvilErect
				{key: 'weeb/erect/evil/weebBackSpikes', lib: 'week6'},
				{key: 'weeb/erect/evil/weebSchool', lib: 'week6'},
				{key: 'weeb/erect/evil/backSpike', lib: 'week6'},
				{key: 'weeb/erect/evil/weebStreet', lib: 'week6'}
			];
			case 19: [ // phillyBlazin
				{key: 'phillyBlazin/skyBlur', lib: 'weekend1'},
				{key: 'phillyBlazin/streetBlur', lib: 'weekend1'}
			];
			default: [
				{key: 'philly/sky', lib: 'week3'},
				{key: 'philly/city', lib: 'week3'},
				{key: 'philly/win', lib: 'week3'},
				{key: 'philly/behindTrain', lib: 'week3'},
				{key: 'philly/train', lib: 'week3'},
				{key: 'philly/street', lib: 'week3'}
			];
		};
	}

	function resolveTargetLobbyStageIndex(forcedIdx:Int):Int
	{
		if (forcedIdx >= 0 && forcedIdx <= MAX_LOBBY_STAGE_IDX)
			return forcedIdx;
		var totalStages:Int = LOBBY_STAGE_NAMES.length;
		var curRoomId:String = (OnlineManager.room != null && OnlineManager.room.id != null) ? OnlineManager.room.id.trim().toUpperCase() : '';
		var pick = -1;
		if (OnlineManager.room != null && OnlineManager.room.lobbyStageIdx != null && OnlineManager.room.lobbyStageIdx >= 0)
			pick = OnlineManager.room.lobbyStageIdx % totalStages;
		if (pick < 0 || pick >= totalStages)
			pick = stageIndexForRoomId(curRoomId, totalStages);
		else if (curRoomId.length > 0)
			_roomStageById.set(curRoomId, pick);
		return pick;
	}

	function clearLobbyStageShadersAndFilters()
	{
		_erectRainShader = null;
		_erectRainBgSprite = null;
		_erectWiggleShaders = [];
		_lobbyRimShaders = [];
		_isErectPhillyLights = false;
		if (camStage != null)
		{
			try { camStage.filters = null; } catch (_:Dynamic) {}
		}
	}

	inline function isLobbyRoomShadersPolicyEnabled():Bool
	{
		var shPol:String = OnlineManager.getRoomShadersPolicy(OnlineManager.room);
		if (shPol == 'off') return false;
		if (shPol == 'on') return true;
		return ClientPrefs.data.shaders;
	}

	inline function areLobbyStageShadersAllowed():Bool
	{
		return isLobbyRoomShadersPolicyEnabled() && !ClientPrefs.data.onlineHideLobbyStage;
	}

	function applyLobbyShaderToSingleActor(actor:LobbyStageActor)
	{
		if (actor == null || actor.char == null) return;
		var allowSh:Bool = areLobbyStageShadersAllowed();
		var newShader:flixel.system.FlxAssets.FlxShader = null;

		if (allowSh && !_stageIsVSlice && !_stageIsCodenameXml)
		{
			var charNameLow:String = (actor.char.curCharacter != null) ? actor.char.curCharacter.trim().toLowerCase() : '';
			switch (_curLobbyStageIdx)
			{
				case 8: // stageErect
					newShader = actor.bfSide
						? new shaders.AdjustColorShader(12, 0, -23, 7)
						: new shaders.AdjustColorShader(-32, 0, -33, -23);
				case 9: // spookyErect
					if (!charNameLow.endsWith('-dark'))
						newShader = new shaders.AdjustColorShader(-18, -28, -46, -12);
				case 10: // phillyErect
					newShader = new shaders.AdjustColorShader(-26, -16, -5, 0);
				case 11: // mallErect
					newShader = new shaders.AdjustColorShader(5, 20, 0, 0);
				case 12: // schoolErect
					var sh = new backend.VSliceModCompat.VSliceDropShadowShader();
					sh.setAdjustColor(-66, -10, 24, -23);
					sh.color = 0xFF52351d;
					sh.distance = 5;
					sh.threshold = 0.1;
					sh.angle = 90;
					sh.attachedSprite = actor.char;
					sh.useAltMask = false;
					if (charNameLow == 'bf-pixel' || charNameLow == 'pico-pixel' || charNameLow == 'senpai' || charNameLow == 'gf-pixel' || charNameLow == 'nene-pixel')
					{
						var prevLvl = Paths.currentLevel;
						var prevByp = Paths.bypassMods;
						Paths.bypassMods = true;
						Paths.setCurrentLevel('week6');
						var mPath = (charNameLow == 'pico-pixel') ? 'weeb/erect/masks/picoPixel_mask'
							: (charNameLow == 'senpai') ? 'weeb/erect/masks/senpai_mask'
							: (charNameLow == 'nene-pixel') ? 'weeb/erect/masks/nenePixel_mask'
							: (charNameLow == 'gf-pixel') ? 'weeb/erect/masks/gfPixel_mask'
							: 'weeb/erect/masks/bfPixel_mask';
						sh.loadAltMask(mPath);
						sh.maskThreshold = 1;
						sh.useAltMask = true;
						Paths.currentLevel = prevLvl;
						Paths.bypassMods = prevByp;
					}
					_lobbyRimShaders.push({sh: sh, sp: actor.char});
					newShader = sh;
				case 13: // tankErect
					var sh = new backend.VSliceModCompat.VSliceDropShadowShader();
					sh.setAdjustColor(-46, -38, -25, -20);
					sh.color = 0xFFDFEF3C;
					sh.angle = actor.bfSide ? 90 : (actor.char.flipX ? 155 : 25);
					sh.threshold = actor.bfSide ? 0.1 : 0.3;
					sh.attachedSprite = actor.char;
					sh.useAltMask = false;
					_lobbyRimShaders.push({sh: sh, sp: actor.char});
					newShader = sh;
				case 14: // phillyStreetsErect
					newShader = new shaders.AdjustColorShader(-5, -40, -20, -25);
				case 15: // limoErect
					newShader = new shaders.AdjustColorShader(-30, -20, -30, 0);
				default:
			}
		}

		actor.char.shader = newShader;
		if (actor.lipOverlay != null)
			actor.lipOverlay.shader = newShader;
	}

	function applyLobbyStageActorShaders(force:Bool = false)
	{
		var sig = '$_curLobbyStageIdx::${_customSongStageActive ? 1 : 0}::${isLobbyRoomShadersPolicyEnabled() ? 1 : 0}::${ClientPrefs.data.onlineHideLobbyStage ? 1 : 0}';
		if (!force && sig == _lastLobbyShaderSig) return;
		_lastLobbyShaderSig = sig;

		_lobbyRimShaders = [];
		for (actor in stageActors)
			applyLobbyShaderToSingleActor(actor);

		if (camStage != null)
		{
			if (_curLobbyStageIdx == 19 && areLobbyStageShadersAllowed() && _erectRainShader != null)
			{
				try { camStage.filters = [new openfl.filters.ShaderFilter(_erectRainShader)]; } catch (_:Dynamic) {}
			}
			else if (camStage.filters != null && camStage.filters.length > 0)
			{
				try { camStage.filters = null; } catch (_:Dynamic) {}
			}
		}
	}

	function buildRandomLobbyStageAsync(forcedIdx:Int = -1)
	{
		var pick:Int = resolveTargetLobbyStageIndex(forcedIdx);
		_curLobbyStageIdx = pick;
		if (ClientPrefs.data.onlineHideLobbyStage)
		{
			_stageBgLoadGen++;
			if (stageBgGroup != null) destroyAndClearGroup(stageBgGroup);
			if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
			disposeSongStageGraphics();
			_songStageBeatAnims = [];
			clearLobbyStageShadersAndFilters();
			phillyWindow = null;
			phillyTrain = null;
			_trainMoving = false;
			_customSongStageActive = false;
			if (camStage != null)
			{
				camStage.bgColor = OnlineUiKit.isDarkMode ? 0xFF0A0D18 : OnlineUiKit.BG_CANVAS;
				frameCameraForCurrentStageAnchors(true, true);
			}
			repositionStageActorsToStageAnchors();
			applyLobbyStageActorShaders(true);
			if (_lobbyBlurBackdrop != null) { try { _lobbyBlurBackdrop.dispose(); } catch (_:Dynamic) {} _lobbyBlurBackdrop = null; }
			_lobbyBlurSig = '';
			refreshAllNameplateFrostedGlass(false);
			return;
		}
		if (camStage != null) camStage.bgColor = lobbyStageBgColor(pick);

		var layers = lobbyStageLayersForIndex(pick);
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;

		var missingDisk:Array<{path:String, rawKey:String, cacheKey:String}> = [];
		var missingAssets:Array<{assetId:String, rawKey:String, cacheKey:String}> = [];
		for (l in layers)
		{
			var rawKey = Language.getFileTranslation('images/${l.key}') + '.png';
			var ck = '__base__::${l.lib != null ? l.lib : "shared"}::$rawKey';
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(ck)))
				continue;
			var libPath:String = Paths.getPath(rawKey, IMAGE, l.lib, true);
			if (libPath == null || (!openfl.utils.Assets.exists(libPath, IMAGE) #if sys && !FileSystem.exists(libPath) #end))
				libPath = Paths.getPath(rawKey, IMAGE, null, true);
			if (libPath == null) continue;
			#if sys
			if (FileSystem.exists(libPath))
			{
				missingDisk.push({path: libPath, rawKey: rawKey, cacheKey: ck});
				continue;
			}
			#end
			if (openfl.utils.Assets.exists(libPath, IMAGE))
				missingAssets.push({assetId: libPath, rawKey: rawKey, cacheKey: ck});
		}
		Paths.bypassMods = prevBypass;

		if (missingDisk.length == 0 && missingAssets.length == 0)
		{
			buildRandomLobbyStage(pick);
			refreshAllNameplateFrostedGlass(true);
			if (!ClientPrefs.data.reduceMotion && stageBgGroup != null)
			{
				for (m in stageBgGroup.members)
				{
					var sp = Std.downcast(m, FlxSprite);
					if (sp != null)
					{
						var targetA:Float = sp.alpha;
						sp.alpha = 0.0;
						FlxTween.tween(sp, {alpha: targetA}, 0.22, {ease: FlxEase.quadOut});
					}
				}
			}
			_blurDirty = true;
			_blurForceCapture = true;
			_blurSettleTimer = ClientPrefs.data.reduceMotion ? 0.04 : 0.56;
			return;
		}

		var myGen:Int = ++_stageBgLoadGen;
		var pendingBatches:Int = (missingDisk.length > 0 ? 1 : 0) + missingAssets.length;
		var finishOneBatch = function():Void
		{
			if (!exists || !alive || !_stateAlive || myGen != _stageBgLoadGen) return;
			pendingBatches--;
			if (pendingBatches <= 0)
			{
				buildRandomLobbyStage(pick);
				try
				{
					refreshAllNameplateFrostedGlass(true);
				}
				catch (e:Dynamic)
				{
					backend.DebugTrace.code('ERR:LOBBY_GLASS', Std.string(e) + ' | ' + haxe.CallStack.toString(haxe.CallStack.exceptionStack()));
				}
				if (ClientPrefs.data != null && !ClientPrefs.data.reduceMotion && stageBgGroup != null && stageBgGroup.members != null)
				{
					for (m in stageBgGroup.members)
					{
						var sp = Std.downcast(m, FlxSprite);
						if (sp != null)
						{
							var targetA:Float = sp.alpha;
							sp.alpha = 0.0;
							FlxTween.tween(sp, {alpha: targetA}, 0.18, {ease: FlxEase.quadOut});
						}
					}
				}
				_blurDirty = true;
				_blurForceCapture = true;
				_blurSettleTimer = (ClientPrefs.data != null && ClientPrefs.data.reduceMotion) ? 0.04 : 0.56;
			}
		};

		#if sys
		if (missingDisk.length > 0)
		{
			Thread.create(function()
			{
				var decoded:Array<{img:Image, rawKey:String, cacheKey:String}> = [];
				for (item in missingDisk)
				{
					if (myGen != _stageBgLoadGen || !_stateAlive) return;
					var im = OnlineCharPreviewUtil.decodeImageSafe(item.path);
					if (im != null) decoded.push({img: im, rawKey: item.rawKey, cacheKey: item.cacheKey});
				}
				OnlineManager.runOnMain(function()
				{
					if (!exists || !alive || !_stateAlive || myGen != _stageBgLoadGen)
					{
						for (d in decoded) d.img = null;
						return;
					}
					if (decoded.length == 0)
					{
						finishOneBatch();
						return;
					}
					clearPendingStageUploadQueue();
					_pendingStageUploadGen = myGen;
					_pendingStageUploadOnDone = finishOneBatch;
					for (d in decoded)
						_pendingStageUploadQueue.push({img: d.img, rawKey: d.rawKey, cacheKey: d.cacheKey, bypass: true, markKeep: true});
				});
			});
		}
		#end

		for (aitem in missingAssets)
		{
			openfl.utils.Assets.loadBitmapData(aitem.assetId, false).onComplete(function(bmp)
			{
				OnlineManager.runOnMain(function()
				{
					if (!exists || !alive || !_stateAlive || myGen != _stageBgLoadGen) return;
					if (bmp != null && !Paths.isGraphicValid(Paths.currentTrackedAssets.get(aitem.cacheKey)))
					{
						var prevB = Paths.bypassMods;
						Paths.bypassMods = true;
						try
						{
							Paths.cacheBitmap(aitem.rawKey, null, bmp, true, aitem.cacheKey);
							_pendingLobbyStageKeepKeys.set(aitem.cacheKey, true);
						}
						catch (_:Dynamic) {}
						Paths.bypassMods = prevB;
					}
					else if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(aitem.cacheKey)))
						_pendingLobbyStageKeepKeys.set(aitem.cacheKey, true);
					finishOneBatch();
				});
			}).onError(function(_)
			{
				OnlineManager.runOnMain(function() finishOneBatch());
			});
		}
	}

	var _pendingLobbyStageKeepKeys:Map<String, Bool> = new Map();
	var _pendingStageUploadQueue:Array<{img:Image, rawKey:String, cacheKey:String, bypass:Bool, markKeep:Bool}> = [];
	var _pendingStageUploadGen:Int = -1;
	var _pendingStageUploadOnDone:Void->Void = null;

	function clearPendingStageUploadQueue()
	{
		for (item in _pendingStageUploadQueue)
			if (item != null) item.img = null;
		_pendingStageUploadQueue = [];
		_pendingStageUploadGen = -1;
		_pendingStageUploadOnDone = null;
	}

	function tickPendingStageUploads()
	{
		if (_pendingStageUploadQueue.length == 0) return;
		if (!exists || !alive || !_stateAlive || _pendingStageUploadGen != _stageBgLoadGen)
		{
			clearPendingStageUploadQueue();
			return;
		}
		var uploadedPx:Float = 0;
		var uploadedCount:Int = 0;
		while (_pendingStageUploadQueue.length > 0 && uploadedCount < 2 && uploadedPx < 1048576.0)
		{
			var item = _pendingStageUploadQueue.shift();
			if (item == null || item.img == null) continue;
			var px:Float = 1.0 * item.img.width * item.img.height;
			if (!Paths.isGraphicValid(Paths.currentTrackedAssets.get(item.cacheKey)))
			{
				var prevB = Paths.bypassMods;
				Paths.bypassMods = item.bypass;
				try
				{
					var bmp = BitmapData.fromImage(item.img);
					if (bmp != null)
					{
						Paths.cacheBitmap(item.rawKey, null, bmp, true, item.cacheKey);
						if (item.markKeep) _pendingLobbyStageKeepKeys.set(item.cacheKey, true);
					}
				}
				catch (_:Dynamic) {}
				Paths.bypassMods = prevB;
			}
			else if (item.markKeep)
			{
				_pendingLobbyStageKeepKeys.set(item.cacheKey, true);
			}
			item.img = null;
			uploadedCount++;
			uploadedPx += px;
		}
		if (_pendingStageUploadQueue.length == 0)
		{
			var cb = _pendingStageUploadOnDone;
			_pendingStageUploadOnDone = null;
			_pendingStageUploadGen = -1;
			if (cb != null) cb();
		}
	}

	function buildRandomLobbyStage(forcedIdx:Int = -1)
	{
		if (stageBgGroup == null) return;
		destroyAndClearGroup(stageBgGroup);
		if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
		disposeSongStageGraphics(null, _pendingLobbyStageKeepKeys);
		var preStageTrackedKeys:Map<String, Bool> = new Map();
		for (tk in Paths.currentTrackedAssets.keys()) preStageTrackedKeys.set(tk, true);
		clearLobbyStageShadersAndFilters();
		phillyWindow = null;
		phillyTrain = null;
		_trainMoving = false;
		_trainCooldown = 0;

		var pick:Int = resolveTargetLobbyStageIndex(forcedIdx);
		_curLobbyStageIdx = pick;

		var prevBypass = Paths.bypassMods;
		var prevLevel = Paths.currentLevel;
		Paths.bypassMods = true;

		inline function addLayer(g:FlxGraphic, x:Float, y:Float, sx:Float, sy:Float, sf:Float, pixelArt:Bool = false, ?blendMode:openfl.display.BlendMode):FlxSprite
		{
			if (g == null) return null;
			var sp = new FlxSprite(x, y, g);
			sp.scale.set(sx, sy);
			sp.updateHitbox();
			sp.scrollFactor.set(sf, sf);
			sp.antialiasing = pixelArt ? false : ClientPrefs.data.antialiasing;
			if (blendMode != null) sp.blend = blendMode;
			sp.cameras = [camStage];
			stageBgGroup.add(sp);
			return sp;
		}

		inline function addFgLayer(g:FlxGraphic, x:Float, y:Float, sx:Float, sy:Float, sf:Float, pixelArt:Bool = false, ?blendMode:openfl.display.BlendMode):FlxSprite
		{
			if (g == null || stageFgGroup == null) return null;
			var sp = new FlxSprite(x, y, g);
			sp.scale.set(sx, sy);
			sp.updateHitbox();
			sp.scrollFactor.set(sf, sf);
			sp.antialiasing = pixelArt ? false : ClientPrefs.data.antialiasing;
			if (blendMode != null) sp.blend = blendMode;
			sp.cameras = [camStage];
			stageFgGroup.add(sp);
			return sp;
		}

		inline function loadLibImg(key:String, lib:String):FlxGraphic
		{
			var g = Paths.image(key, lib);
			if (g == null) g = Paths.image(key);
			return g;
		}

		inline function loadLibSparrow(key:String, lib:String):flixel.graphics.frames.FlxAtlasFrames
		{
			var f = Paths.getSparrowAtlas(key, lib);
			if (f == null) f = Paths.getSparrowAtlas(key);
			return f;
		}

		inline function loadLibPacker(key:String, lib:String):flixel.graphics.frames.FlxAtlasFrames
		{
			var f = Paths.getPackerAtlas(key, lib);
			if (f == null) f = Paths.getPackerAtlas(key);
			return f;
		}

		inline function addBackdropMist(key:String, lib:String, x:Float, y:Float, sf:Float, sc:Float, vx:Float, col:Int, alphaVal:Float, ?toFg:Bool = false)
		{
			if (ClientPrefs.data.lowQuality) return;
			var g = loadLibImg(key, lib);
			if (g == null) return;
			var mist = new flixel.addons.display.FlxBackdrop(g, flixel.util.FlxAxes.X);
			mist.setPosition(x, y);
			mist.scrollFactor.set(sf, sf);
			mist.blend = openfl.display.BlendMode.ADD;
			mist.color = col;
			mist.alpha = alphaVal;
			mist.velocity.x = vx;
			mist.scale.set(sc, sc);
			mist.cameras = [camStage];
			if (toFg && stageFgGroup != null) stageFgGroup.add(mist);
			else stageBgGroup.add(mist);
		}

		inline function makeLobbyWiggle(amp:Float):shaders.WiggleEffect
		{
			var w = new shaders.WiggleEffect();
			w.waveSpeed = 2;
			w.waveFrequency = 4;
			w.waveAmplitude = amp;
			_erectWiggleShaders.push(w);
			return w;
		}

		var builtAny = false;
		var erZoom = 0.9;
		var erRawBfX:Float = 770.0, erRawBfY:Float = 100.0;
		var erRawDadX:Float = 100.0, erRawDadY:Float = 100.0;
		var erEstBfX:Float = 955.0, erEstBfY:Float = STAGE_FLOOR_WORLD_Y;
		var erEstDadX:Float = 275.0, erEstDadY:Float = STAGE_FLOOR_WORLD_Y;
		var shadersOn:Bool = areLobbyStageShadersAllowed();

		try
		{
			switch (_curLobbyStageIdx)
			{
				case 0: // classic theater stage (Week 1)
					camStage.bgColor = 0xFF1C1622;
					if (addLayer(loadLibImg('stageback', 'week1'), -1150, -340, 1.38, 1.15, 0.9) != null) builtAny = true;
					addLayer(loadLibImg('stagefront', 'week1'), -1180, 620, 1.45, 1.25, 1.0);
					addLayer(loadLibImg('stagecurtains', 'week1'), -920, -400, 1.15, 1.05, 1.0);

				case 1: // spooky mansion (Week 2)
					camStage.bgColor = 0xFF141220;
					if (addLayer(loadLibImg('halloween_bg_low', 'week2'), -980, -145, 1.50, 1.28, 1.0) != null) builtAny = true;

				case 3: // festive mall (Week 5)
					camStage.bgColor = 0xFF125B79;
					if (addLayer(loadLibImg('christmas/bgWalls', 'week5'), -1180, -480, 1.16, 0.92, 0.6) != null) builtAny = true;
					addLayer(loadLibImg('christmas/christmasTree', 'week5'), 290, -140, 0.95, 0.95, 0.85);
					addLayer(loadLibImg('christmas/fgSnow', 'week5'), -1180, 745, 1.15, 1.35, 1.0);

				case 4: // pixel school courtyard (Week 6)
					camStage.bgColor = 0xFFA0C3FF;
					if (addLayer(loadLibImg('weeb/weebSky', 'week6'), -1020, -240, 7.2, 7.2, 0.1, true) != null) builtAny = true;
					addLayer(loadLibImg('weeb/weebSchool', 'week6'), -1020, -110, 6.6, 6.6, 0.6, true);
					addLayer(loadLibImg('weeb/weebStreet', 'week6'), -1020, -120, 7.2, 7.2, 1.0, true);

				case 5: // tank battlefield (Week 7)
					camStage.bgColor = 0xFFEBB276;
					if (addLayer(loadLibImg('tankSky', 'week7'), -1020, -340, 1.85, 1.4, 0.05) != null) builtAny = true;
					addLayer(loadLibImg('tankMountains', 'week7'), -1020, 10, 2.25, 1.25, 0.2);
					addLayer(loadLibImg('tankBuildings', 'week7'), -1020, 40, 2.1, 1.2, 0.35);
					addLayer(loadLibImg('tankRuins', 'week7'), -1020, 60, 2.1, 1.2, 0.5);
					addLayer(loadLibImg('tankGround', 'week7'), -1050, -60, 1.75, 1.2, 1.0);

				case 6: // philly streets (Weekend 1)
					camStage.bgColor = 0xFF101224;
					if (addLayer(loadLibImg('phillyStreets/phillySkybox', 'weekend1'), -1020, -260, 1.35, 1.35, 0.1) != null) builtAny = true;
					addLayer(loadLibImg('phillyStreets/phillySkyline', 'weekend1'), -1020, -180, 1.3, 1.15, 0.25);
					addLayer(loadLibImg('phillyStreets/phillyForegroundCity', 'weekend1'), 1020, 90, 1.1, 1.1, 0.45);
					addLayer(loadLibImg('phillyStreets/phillyForeground', 'weekend1'), -1020, -210, 1.15, 1.05, 1.0);

				case 7: // sunset highway limo (Week 4 - sky/car expanded so lobby zoom never clips edges)
					camStage.bgColor = 0xFF3A1D4D;
					if (addLayer(loadLibImg('limo/limoSunset', 'week4'), -620, -340, 1.75, 1.65, 0.05) != null) builtAny = true;
					var bgLimoFrames = loadLibSparrow('limo/bgLimo', 'week4');
					if (bgLimoFrames != null)
					{
						var bgLimo = new FlxSprite(-260, 480);
						bgLimo.frames = bgLimoFrames;
						bgLimo.animation.addByPrefix('drive', 'background limo pink', 24, true);
						bgLimo.animation.play('drive');
						bgLimo.origin.set(0, 0);
						bgLimo.scale.set(1.16, 1.0);
						bgLimo.scrollFactor.set(0.4, 0.4);
						bgLimo.antialiasing = ClientPrefs.data.antialiasing;
						bgLimo.cameras = [camStage];
						stageBgGroup.add(bgLimo);
						builtAny = true;
					}
					var limoDriveFrames = loadLibSparrow('limo/limoDrive', 'week4');
					if (limoDriveFrames != null)
					{
						var limoDrive = new FlxSprite(-320, 550);
						limoDrive.frames = limoDriveFrames;
						limoDrive.animation.addByPrefix('drive', 'Limo stage', 24, true);
						limoDrive.animation.play('drive');
						limoDrive.origin.set(0, 0);
						limoDrive.scale.set(1.22, 1.0);
						limoDrive.scrollFactor.set(1.0, 1.0);
						limoDrive.antialiasing = ClientPrefs.data.antialiasing;
						limoDrive.cameras = [camStage];
						stageBgGroup.add(limoDrive);
						builtAny = true;
					}

				case 8: // stage erect (Week 1 erect)
					Paths.setCurrentLevel('week1');
					camStage.bgColor = 0xFF222026;
					erZoom = 0.85;
					erRawBfX = 758.0; erRawBfY = 120.0;
					erRawDadX = -195.0; erRawDadY = 100.0;
					erEstBfX = 963.0; erEstBfY = 882.0;
					erEstDadX = 15.0; erEstDadY = 867.0;
					var solidBack = new FlxSprite(-1200, -1000).makeGraphic(4400, 3200, 0xFF222026);
					solidBack.scrollFactor.set(0, 0);
					solidBack.cameras = [camStage];
					stageBgGroup.add(solidBack);
					if (!ClientPrefs.data.lowQuality)
					{
						var crowdFrames = loadLibSparrow('erect/crowd', 'week1');
						if (crowdFrames != null)
						{
							var crowd = new FlxSprite(682, 290);
							crowd.frames = crowdFrames;
							crowd.animation.addByPrefix('idle', 'idle0', 24, true);
							crowd.animation.play('idle');
							crowd.scrollFactor.set(0.8, 0.8);
							crowd.antialiasing = ClientPrefs.data.antialiasing;
							crowd.cameras = [camStage];
							stageBgGroup.add(crowd);
						}
						addLayer(loadLibImg('erect/brightLightSmall', 'week1'), 967, -103, 1.0, 1.0, 1.2, false, openfl.display.BlendMode.ADD);
					}
					if (addLayer(loadLibImg('erect/bg', 'week1'), -765, -247, 1.0, 1.0, 1.0) != null) builtAny = true;
					if (addLayer(loadLibImg('erect/server', 'week1'), -991, 205, 1.0, 1.0, 1.0) != null) builtAny = true;
					if (!ClientPrefs.data.lowQuality)
					{
						addLayer(loadLibImg('erect/lightgreen', 'week1'), -171, 242, 1.0, 1.0, 1.0, false, openfl.display.BlendMode.ADD);
						addLayer(loadLibImg('erect/lightred', 'week1'), -101, 560, 1.0, 1.0, 1.0, false, openfl.display.BlendMode.ADD);
						addLayer(loadLibImg('erect/orangeLight', 'week1'), 189, -500, 1.0, 1700.0, 1.0, false, openfl.display.BlendMode.ADD);
						addFgLayer(loadLibImg('erect/lights', 'week1'), -847, -245, 1.0, 1.0, 1.2);
						addFgLayer(loadLibImg('erect/lightAbove', 'week1'), 804, -117, 1.0, 1.0, 1.0, false, openfl.display.BlendMode.ADD);
					}

				case 9: // spooky mansion erect (Week 2 erect)
					Paths.setCurrentLevel('week2');
					camStage.bgColor = 0xFF242336;
					erZoom = 1.0;
					erRawBfX = 1030.0; erRawBfY = 100.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1235.0; erEstBfY = 862.0;
					erEstDadX = 345.0; erEstDadY = 850.0;
					var spSolid = new FlxSprite(-1500, -1000).makeGraphic(5500, 3500, 0xFF242336);
					spSolid.scrollFactor.set(0, 0);
					spSolid.cameras = [camStage];
					stageBgGroup.add(spSolid);
					if (!ClientPrefs.data.lowQuality)
					{
						var treesFrames = loadLibSparrow('erect/bgtrees', 'week2');
						if (treesFrames != null)
						{
							var bgTrees = new FlxSprite(200, 50);
							bgTrees.frames = treesFrames;
							bgTrees.animation.addByPrefix('bgtrees', 'bgtrees', 5, true);
							bgTrees.animation.play('bgtrees');
							bgTrees.scrollFactor.set(0.8, 0.8);
							bgTrees.antialiasing = ClientPrefs.data.antialiasing;
							bgTrees.cameras = [camStage];
							if (shadersOn)
							{
								var rs = new shaders.RainShader();
								rs.scale = (FlxG.height / 200.0) * 2.0;
								rs.intensity = 0.4;
								rs.spriteMode = true;
								rs.rainColor = 0xFF6680cc;
								if (bgTrees.frame != null) rs.updateFrameInfo(bgTrees.frame);
								bgTrees.shader = rs;
								_erectRainShader = rs;
								_erectRainBgSprite = bgTrees;
							}
							stageBgGroup.add(bgTrees);
						}
					}
					if (addLayer(loadLibImg('erect/bgDark', 'week2'), -560, -220, 1.0, 1.0, 1.0) != null) builtAny = true;
					addFgLayer(loadLibImg('erect/stairsDark', 'week2'), 966, -225, 1.0, 1.0, 1.0);

				case 10: // philly rooftop erect (Week 3 erect)
					Paths.setCurrentLevel('week3');
					camStage.bgColor = 0xFF0A0D18;
					_isErectPhillyLights = true;
					erZoom = 1.05;
					erRawBfX = 770.0; erRawBfY = 100.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 975.0; erEstBfY = 862.0;
					erEstDadX = 325.0; erEstDadY = 873.0;
					if (!ClientPrefs.data.lowQuality)
						if (addLayer(loadLibImg('philly/erect/sky', 'week3'), -100, 0, 1.0, 1.0, 0.1) != null) builtAny = true;
					if (addLayer(loadLibImg('philly/erect/city', 'week3'), -255, 45, 0.9, 0.9, 0.3) != null) builtAny = true;
					var winGE = loadLibImg('philly/win', 'week3');
					if (winGE == null) winGE = loadLibImg('philly/window', 'week3');
					phillyWindow = addLayer(winGE, -184, 155, 0.9, 0.9, 0.3);
					if (phillyWindow != null)
					{
						phillyWindow.color = PHILLY_ERECT_LIGHTS[0];
						phillyWindow.alpha = 0.88;
					}
					if (!ClientPrefs.data.lowQuality)
						addLayer(loadLibImg('philly/erect/behindTrain', 'week3'), -299, 144, 1.0, 1.0, 1.0);
					var trainGE = loadLibImg('philly/train', 'week3');
					if (trainGE != null)
					{
						phillyTrain = new FlxSprite(2600, 360, trainGE);
						phillyTrain.scrollFactor.set(1, 1);
						if (shadersOn) phillyTrain.shader = new shaders.AdjustColorShader(-26, -16, -5, 0);
						phillyTrain.cameras = [camStage];
						stageBgGroup.add(phillyTrain);
					}
					if (addLayer(loadLibImg('philly/erect/street', 'week3'), -299, 144, 1.0, 1.0, 1.0) != null) builtAny = true;

				case 11: // festive mall erect (Week 5 erect)
					Paths.setCurrentLevel('week5');
					camStage.bgColor = 0xFF125B79;
					erZoom = 0.8;
					erRawBfX = 970.0; erRawBfY = 100.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1175.0; erEstBfY = 866.0;
					erEstDadX = 280.0; erEstDadY = 882.0;
					var mallSolid = new FlxSprite(-3500, -2000).makeGraphic(9000, 5000, 0xFF125B79);
					mallSolid.scrollFactor.set(0, 0);
					mallSolid.cameras = [camStage];
					stageBgGroup.add(mallSolid);
					if (addLayer(loadLibImg('christmas/erect/bgWalls', 'week5'), -726, -566, 0.9, 0.9, 0.2) != null) builtAny = true;
					if (!ClientPrefs.data.lowQuality)
					{
						var ubFrames = loadLibSparrow('christmas/erect/upperBop', 'week5');
						if (ubFrames != null)
						{
							var ub = new FlxSprite(-374, -98);
							ub.frames = ubFrames;
							ub.animation.addByPrefix('idle', 'upperBop', 24, false);
							ub.animation.play('idle');
							ub.scale.set(0.85, 0.85);
							ub.updateHitbox();
							ub.scrollFactor.set(0.28, 0.28);
							ub.antialiasing = ClientPrefs.data.antialiasing;
							ub.cameras = [camStage];
							stageBgGroup.add(ub);
							_songStageBeatAnims.push({sp: ub, anim: 'idle'});
						}
						addLayer(loadLibImg('christmas/erect/bgEscalator', 'week5'), -1100, -540, 0.9, 0.9, 0.3);
					}
					addLayer(loadLibImg('christmas/erect/christmasTree', 'week5'), 370, -250, 1.0, 1.0, 0.4);
					if (!ClientPrefs.data.lowQuality)
						addLayer(loadLibImg('christmas/erect/white', 'week5'), -1000, 100, 0.9, 0.9, 0.85);
					if (addLayer(loadLibImg('christmas/fgSnow', 'week5'), -1350, 680, 1.1, 1.0, 1.0) != null) builtAny = true;

				case 12: // pixel school erect (Week 6 erect)
					Paths.setCurrentLevel('week6');
					camStage.bgColor = 0xFFA0C3FF;
					erZoom = 1.0;
					erRawBfX = 970.0; erRawBfY = 320.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1170.0; erEstBfY = 1108.0;
					erEstDadX = 275.0; erEstDadY = 1170.0;
					var pxZ:Float = PlayState.daPixelZoom;
					if (addLayer(loadLibImg('weeb/erect/weebSky', 'week6'), -626, -78, pxZ, pxZ, 0.2, true) != null) builtAny = true;
					addLayer(loadLibImg('weeb/erect/weebBackTrees', 'week6'), -842, -80, pxZ, pxZ, 0.5, true);
					addLayer(loadLibImg('weeb/erect/weebSchool', 'week6'), -816, -38, pxZ, pxZ, 0.75, true);
					if (addLayer(loadLibImg('weeb/erect/weebStreet', 'week6'), -662, 6, pxZ, pxZ, 1.0, true) != null) builtAny = true;
					if (!ClientPrefs.data.lowQuality)
						addLayer(loadLibImg('weeb/erect/weebTreesBack', 'week6'), -500, 6, pxZ, pxZ, 1.0, true);
					var wtFrames = loadLibPacker('weeb/erect/weebTrees', 'week6');
					if (wtFrames != null)
					{
						var wt = new FlxSprite(-806, -1050);
						wt.frames = wtFrames;
						wt.animation.add('treeLoop', [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18], 12);
						wt.animation.play('treeLoop');
						wt.scale.set(pxZ, pxZ);
						wt.updateHitbox();
						wt.antialiasing = false;
						wt.cameras = [camStage];
						stageBgGroup.add(wt);
					}
					if (!ClientPrefs.data.lowQuality)
					{
						var petFrames = loadLibSparrow('weeb/erect/petals', 'week6');
						if (petFrames != null)
						{
							var pet = new FlxSprite(-20, -40);
							pet.frames = petFrames;
							pet.animation.addByPrefix('idle', 'PETALS ALL', 24, true);
							pet.animation.play('idle');
							pet.scrollFactor.set(0.85, 0.85);
							pet.scale.set(pxZ, pxZ);
							pet.updateHitbox();
							pet.antialiasing = false;
							pet.cameras = [camStage];
							stageBgGroup.add(pet);
						}
					}

				case 13: // tank battlefield erect (Week 7 erect)
					Paths.setCurrentLevel('week7');
					camStage.bgColor = 0xFFE3A26D;
					erZoom = 0.7;
					erRawBfX = 1135.0; erRawBfY = 123.0;
					erRawDadX = -36.0; erRawDadY = 167.0;
					erEstBfX = 1340.0; erEstBfY = 885.0;
					erEstDadX = 180.0; erEstDadY = 979.0;
					var tkSolid = new FlxSprite(-2000, -1500).makeGraphic(6000, 4500, 0xFFE3A26D);
					tkSolid.scrollFactor.set(0, 0);
					tkSolid.cameras = [camStage];
					stageBgGroup.add(tkSolid);
					if (addLayer(loadLibImg('erect/bg', 'week7'), -985, -805, 1.15, 1.15, 1.0) != null) builtAny = true;
					var bricksG = loadLibImg('erect/bricksGround', 'week7');
					if (bricksG != null)
					{
						var bricks = new FlxSprite(445, 774, bricksG);
						bricks.flipX = true;
						bricks.scale.set(1.15, 1.15);
						bricks.updateHitbox();
						bricks.antialiasing = ClientPrefs.data.antialiasing;
						bricks.cameras = [camStage];
						stageBgGroup.add(bricks);
					}

				case 14: // philly streets erect (Weekend 1 erect)
					Paths.setCurrentLevel('weekend1');
					camStage.bgColor = 0xFF282B36;
					erZoom = 0.77;
					erRawBfX = 1930.0; erRawBfY = 450.0;
					erRawDadX = 700.0; erRawDadY = 445.0;
					erEstBfX = 2135.0; erEstBfY = 1212.0;
					erEstDadX = 880.0; erEstDadY = 1195.0;
					var psSolid = new FlxSprite(-1500, -1200).makeGraphic(6000, 4000, 0xFF282B36);
					psSolid.scrollFactor.set(0, 0);
					psSolid.cameras = [camStage];
					stageBgGroup.add(psSolid);
					if (!ClientPrefs.data.lowQuality)
					{
						addLayer(loadLibImg('phillyStreets/erect/phillySkybox', 'weekend1'), -850, -375, 0.65, 0.65, 0.1);
						addLayer(loadLibImg('phillyStreets/erect/phillySkyline', 'weekend1'), -545, -273, 1.0, 1.0, 0.2);
						addLayer(loadLibImg('phillyStreets/erect/phillyForegroundCity', 'weekend1'), 600, 69, 1.0, 1.0, 0.3);
						var city2 = addLayer(loadLibImg('phillyStreets/erect/phillyForegroundCity', 'weekend1'), 1860, 185, 1.0, 1.0, 0.3);
						if (city2 != null) city2.flipX = true;
						addBackdropMist('phillyStreets/erect/mistMid', 'weekend1', -650, -80, 0.5, 1.1, 20, 0xFF5C5C5C, 1.0, false);
					}
					addLayer(loadLibImg('phillyStreets/erect/phillyConstruction', 'weekend1'), 1795, 360, 1.0, 1.0, 0.7);
					addLayer(loadLibImg('phillyStreets/erect/phillyHighwayLights', 'weekend1'), 122, 201, 1.0, 1.0, 0.8);
					addLayer(loadLibImg('phillyStreets/erect/phillyHighway', 'weekend1'), -23, 105, 1.0, 1.0, 0.8);
					if (!ClientPrefs.data.lowQuality)
					{
						addBackdropMist('phillyStreets/erect/mistBack', 'weekend1', -650, 170, 0.8, 0.7, 40, 0xFF5C5C5C, 1.0, false);
						addLayer(loadLibImg('phillyStreets/erect/greyGradient', 'weekend1'), -388, 7, 1.3, 1.3, 1.0, false, openfl.display.BlendMode.ADD);
						addLayer(loadLibImg('phillyStreets/erect/greyGradient', 'weekend1'), -388, 7, 1.3, 1.3, 1.0, false, openfl.display.BlendMode.MULTIPLY);
						addBackdropMist('phillyStreets/erect/mistMid', 'weekend1', -650, 230, 0.95, 0.8, -50, 0xFF5C5C5C, 0.5, false);
					}
					if (addLayer(loadLibImg('phillyStreets/erect/phillyForeground', 'weekend1'), 88, 317, 1.0, 1.0, 1.0) != null) builtAny = true;
					addBackdropMist('phillyStreets/erect/mistMid', 'weekend1', -650, 660, 1.2, 1.0, 172, 0xFF5C5C5C, 0.6, true);
					addBackdropMist('phillyStreets/erect/mistMid', 'weekend1', -650, 500, 1.1, 1.0, 150, 0xFF5C5C5C, 0.6, true);
					addBackdropMist('phillyStreets/erect/mistBack', 'weekend1', -650, 540, 1.2, 1.0, -80, 0xFF5C5C5C, 0.8, true);

				case 15: // sunset highway limo erect
					Paths.setCurrentLevel('week4');
					camStage.bgColor = 0xFF2B1740;
					erZoom = 0.9;
					erRawBfX = 1030.0; erRawBfY = -120.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1235.0; erEstBfY = 642.0;
					erEstDadX = 339.0; erEstDadY = 913.0;
					if (addLayer(loadLibImg('limo/erect/limoSunset', 'week4'), -680, -400, 1.85, 1.75, 0.04) != null) builtAny = true;
					addBackdropMist('limo/erect/mistMid', 'week4', -650, -520, 0.12, 2.0, 100, 0xFFE7A480, 0.45, false);
					var bgLimoE = loadLibSparrow('limo/erect/bgLimo', 'week4');
					if (bgLimoE != null)
					{
						var bgL = new FlxSprite(-260, 480);
						bgL.frames = bgLimoE;
						bgL.animation.addByPrefix('drive', 'background limo blue', 24, true);
						bgL.animation.play('drive');
						bgL.origin.set(0, 0);
						bgL.scale.set(1.16, 1.0);
						bgL.scrollFactor.set(0.4, 0.4);
						bgL.antialiasing = ClientPrefs.data.antialiasing;
						bgL.cameras = [camStage];
						stageBgGroup.add(bgL);
						builtAny = true;
					}
					addBackdropMist('limo/erect/mistBack', 'week4', -650, -460, 0.35, 2.0, 420, 0xFF9C77C7, 0.32, false);
					var limoDriveE = loadLibSparrow('limo/erect/limoDrive', 'week4');
					if (limoDriveE != null)
					{
						var limoE = new FlxSprite(-320, 520);
						limoE.frames = limoDriveE;
						limoE.animation.addByPrefix('drive', 'Limo stage', 24, true);
						limoE.animation.play('drive');
						limoE.origin.set(0, 0);
						limoE.scale.set(1.22, 1.0);
						limoE.scrollFactor.set(1.0, 1.0);
						limoE.antialiasing = ClientPrefs.data.antialiasing;
						limoE.cameras = [camStage];
						stageBgGroup.add(limoE);
						builtAny = true;
					}

				case 16: // mall evil (Winter horrorland)
					Paths.setCurrentLevel('week5');
					camStage.bgColor = 0xFF23062D;
					erZoom = 1.05;
					erRawBfX = 1090.0; erRawBfY = 100.0;
					erRawDadX = 100.0; erRawDadY = 20.0;
					erEstBfX = 1280.0; erEstBfY = 862.0;
					erEstDadX = 280.0; erEstDadY = 861.0;
					if (addLayer(loadLibImg('christmas/evilBG', 'week5'), -400, -500, 0.8, 0.8, 0.2) != null) builtAny = true;
					addLayer(loadLibImg('christmas/evilTree', 'week5'), 300, -300, 1.0, 1.0, 0.2);
					if (addLayer(loadLibImg('christmas/evilSnow', 'week5'), -500, 700, 1.0, 1.0, 1.0) != null) builtAny = true;

				case 17: // school evil (Thorns)
					Paths.setCurrentLevel('week6');
					camStage.bgColor = 0xFF000000;
					erZoom = 1.05;
					erRawBfX = 970.0; erRawBfY = 320.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1170.0; erEstBfY = 1108.0;
					erEstDadX = 275.0; erEstDadY = 1170.0;
					var pxZ17:Float = PlayState.daPixelZoom;
					var s17Bt = addLayer(loadLibImg('weeb/evil/weebBackTrees', 'week6'), -842, -80, pxZ17, pxZ17, 0.5, true);
					if (s17Bt != null) { builtAny = true; if (shadersOn) s17Bt.shader = makeLobbyWiggle(0.011).shader; }
					var s17Sc = addLayer(loadLibImg('weeb/evil/weebSchool', 'week6'), -816, -38, pxZ17, pxZ17, 0.75, true);
					if (s17Sc != null) { builtAny = true; if (shadersOn) s17Sc.shader = makeLobbyWiggle(0.017).shader; }
					var s17St = addLayer(loadLibImg('weeb/evil/weebStreet', 'week6'), -662, 6, pxZ17, pxZ17, 1.0, true);
					if (s17St != null) { builtAny = true; if (shadersOn) s17St.shader = makeLobbyWiggle(0.007).shader; }
					var s17Tr = addLayer(loadLibImg('weeb/evil/weebTrees', 'week6'), -662, 6, pxZ17, pxZ17, 1.0, true);
					if (s17Tr != null && shadersOn) s17Tr.shader = makeLobbyWiggle(0.007).shader;

				case 18: // school evil erect (Thorns erect)
					Paths.setCurrentLevel('week6');
					camStage.bgColor = 0xFF000000;
					erZoom = 1.05;
					erRawBfX = 970.0; erRawBfY = 320.0;
					erRawDadX = 100.0; erRawDadY = 100.0;
					erEstBfX = 1170.0; erEstBfY = 1108.0;
					erEstDadX = 275.0; erEstDadY = 1170.0;
					var pxZ18:Float = PlayState.daPixelZoom;
					var s18Bs = addLayer(loadLibImg('weeb/erect/evil/weebBackSpikes', 'week6'), -842, -180, pxZ18, pxZ18, 0.5, true);
					if (s18Bs != null) { builtAny = true; if (shadersOn) s18Bs.shader = makeLobbyWiggle(0.011).shader; }
					var s18Sc = addLayer(loadLibImg('weeb/erect/evil/weebSchool', 'week6'), -816, -38, pxZ18, pxZ18, 0.75, true);
					if (s18Sc != null) { builtAny = true; if (shadersOn) s18Sc.shader = makeLobbyWiggle(0.017).shader; }
					var s18Sp = addLayer(loadLibImg('weeb/erect/evil/backSpike', 'week6'), 1416, 464, pxZ18, pxZ18, 0.85, true);
					if (s18Sp != null && shadersOn) s18Sp.shader = makeLobbyWiggle(0.01).shader;
					var s18St = addLayer(loadLibImg('weeb/erect/evil/weebStreet', 'week6'), -662, 6, pxZ18, pxZ18, 1.0, true);
					if (s18St != null) { builtAny = true; if (shadersOn) s18St.shader = makeLobbyWiggle(0.007).shader; }

				case 19: // philly blazin (Weekend 1 rain)
					Paths.setCurrentLevel('weekend1');
					camStage.bgColor = 0xFF101322;
					erZoom = 0.75;
					erRawBfX = 900.0; erRawBfY = 800.0;
					erRawDadX = 300.0; erRawDadY = 800.0;
					erEstBfX = 1100.0; erEstBfY = 1210.0;
					erEstDadX = 500.0; erEstDadY = 1210.0;
					if (!ClientPrefs.data.lowQuality)
						if (addLayer(loadLibImg('phillyBlazin/skyBlur', 'weekend1'), -600, -175, 1.75, 1.75, 0.0) != null) builtAny = true;
					if (addLayer(loadLibImg('phillyBlazin/streetBlur', 'weekend1'), -600, -175, 1.75, 1.75, 0.0) != null) builtAny = true;
					var pbRain = new shaders.RainShader();
					pbRain.scale = FlxG.height / 200.0;
					pbRain.intensity = 0.25;
					_erectRainShader = pbRain;

				default: // philly train rooftop (Week 3)
					builtAny = false;
			}

			if (!builtAny)
			{
				clearLobbyStageShadersAndFilters();
				_curLobbyStageIdx = 2;
				camStage.bgColor = 0xFF0A0D18;
				addLayer(loadLibImg('philly/sky', 'week3'), -1020, -160, 2.35, 1.9, 0.1);
				addLayer(loadLibImg('philly/city', 'week3'), -820, 45, 1.48, 1.15, 0.3);
				var winG = loadLibImg('philly/win', 'week3');
				if (winG == null) winG = loadLibImg('philly/window', 'week3');
				phillyWindow = addLayer(winG, -680, 185, 1.48, 1.15, 0.3);
				if (phillyWindow != null)
				{
					phillyWindow.color = PHILLY_LIGHTS[0];
					phillyWindow.alpha = 0.88;
				}
				addLayer(loadLibImg('philly/behindTrain', 'week3'), -1020, 144, 1.48, 1.12, 1.0);
				var trainG = loadLibImg('philly/train', 'week3');
				if (trainG != null)
				{
					phillyTrain = new FlxSprite(2600, 382, trainG);
					phillyTrain.scrollFactor.set(1, 1);
					phillyTrain.cameras = [camStage];
					stageBgGroup.add(phillyTrain);
				}
				addLayer(loadLibImg('philly/street', 'week3'), -1020, 144, 1.48, 1.12, 1.0);
			}
		}
		catch (e:Dynamic)
		{
			trace('[OnlineRoomState] Lobby stage build fallback: $e');
		}

		Paths.currentLevel = prevLevel;
		Paths.bypassMods = prevBypass;
		var isExtendedBuiltin = (_curLobbyStageIdx >= 8);
		var isNativeLimo = (_curLobbyStageIdx == 7 || _curLobbyStageIdx == 15);
		_customSongStageActive = (isNativeLimo || isExtendedBuiltin);
		_stageIsVSlice = false;
		_stageIsCodenameXml = false;
		_stageExpectedBfChar = '';
		_stageExpectedDadChar = '';
		if (isExtendedBuiltin && !isNativeLimo)
		{
			_stageRawDefaultZoom = erZoom;
			_stageRawOriginBfX = erRawBfX;
			_stageRawOriginBfY = erRawBfY;
			_stageRawOriginDadX = erRawDadX;
			_stageRawOriginDadY = erRawDadY;
			_stageBfCharScale = 1.0;
			_stageDadCharScale = 1.0;
			_stageOrigBfHeight = 0.0;
			_stageOrigDadHeight = 0.0;
			_stageLiveAnchorSyncedBf = false;
			_stageLiveAnchorSyncedDad = false;
			_stageDadSlot0X = erEstDadX;
			_stageDadSlot0Y = erEstDadY;
			_stageBfSlot0X = erEstBfX;
			_stageBfSlot0Y = erEstBfY;
		}
		else
		{
			_stageRawDefaultZoom = 0.9;
			_stageRawOriginBfX = isNativeLimo ? 1030.0 : 770.0;
			_stageRawOriginBfY = isNativeLimo ? -120.0 : 100.0;
			_stageRawOriginDadX = 100.0;
			_stageRawOriginDadY = 100.0;
			_stageBfCharScale = 1.0;
			_stageDadCharScale = 1.0;
			_stageOrigBfHeight = isNativeLimo ? 412.0 : 0.0;
			_stageOrigDadHeight = isNativeLimo ? 760.0 : 0.0;
			_stageLiveAnchorSyncedBf = isNativeLimo;
			_stageLiveAnchorSyncedDad = isNativeLimo;
			_stageDadSlot0X = isNativeLimo ? 339.0 : 275.0;
			_stageDadSlot0Y = isNativeLimo ? 913.0 : STAGE_FLOOR_WORLD_Y;
			_stageBfSlot0X = isNativeLimo ? 1235.0 : 955.0;
			_stageBfSlot0Y = isNativeLimo ? 642.0 : STAGE_FLOOR_WORLD_Y;
		}
		if (camStage != null)
		{
			if (isNativeLimo || isExtendedBuiltin)
			{
				frameCameraForCurrentStageAnchors(true);
			}
			else
			{
				var scrollX = _stageCenterXEff - FlxG.width * 0.5;
				var scrollY = _stageFloorYEff - FlxG.height * 0.5 - ((_stageFloorScreenYEff - FlxG.height * 0.5) / _stageZoomEff);
				applyStageCameraBase(scrollX, scrollY, _stageZoomEff, true, _stageCamInitialized);
			}
		}
		repositionStageActorsToStageAnchors();
		applyLobbyStageActorShaders(true);
		for (pk in _pendingLobbyStageKeepKeys.keys())
			if (!_songStageOwnedKeys.contains(pk)) _songStageOwnedKeys.push(pk);
		_pendingLobbyStageKeepKeys.clear();
		for (tk in Paths.currentTrackedAssets.keys())
			if (!preStageTrackedKeys.exists(tk) && !_songStageOwnedKeys.contains(tk))
				_songStageOwnedKeys.push(tk);
	}

	function disposeSongStageGraphics(?keepGraphics:Array<FlxGraphic>, ?keepKeys:Map<String, Bool>)
	{
		_songStageBeatAnims = [];
		if (_songStageOwnedKeys == null || _songStageOwnedKeys.length == 0) return;
		var liveStageGfx:Array<FlxGraphic> = [];
		if (keepGraphics != null)
			for (kg in keepGraphics) if (kg != null) liveStageGfx.push(kg);
		for (stageGrp in [stageBgGroup, stageFgGroup])
		{
			if (stageGrp != null && stageGrp.members != null)
			{
				for (m in stageGrp.members)
				{
					if (Std.isOfType(m, FlxSprite))
					{
						var sp:FlxSprite = cast m;
						if (sp.graphic != null) liveStageGfx.push(sp.graphic);
						if (sp.frames != null && sp.frames.parent != null) liveStageGfx.push(sp.frames.parent);
					}
				}
			}
		}
		var toFree = _songStageOwnedKeys.copy();
		_songStageOwnedKeys = [];
		for (k in toFree)
		{
			if (keepKeys != null && keepKeys.exists(k)) continue;
			try
			{
				var g = Paths.currentTrackedAssets.get(k);
				if (g != null)
				{
					if (liveStageGfx.contains(g) || g.useCount > 0) continue;
					Paths.currentTrackedAssets.remove(k);
					Paths.localTrackedAssets.remove(k);
					Paths.destroyGraphic(g);
				}
			}
			catch (_:Dynamic) {}
		}
	}

	static function upgradeStageIdIfErectDiff(stageId:String, diff:String):String
	{
		if (stageId == null) return '';
		var dLow:String = (diff != null) ? diff.trim().toLowerCase() : '';
		if (dLow != 'erect' && dLow != 'nightmare') return stageId;
		return switch (stageId.trim().toLowerCase())
		{
			case 'stage', 'mainstage': 'stageErect';
			case 'spooky', 'spookymansion': 'spookyErect';
			case 'philly', 'phillytrain': 'phillyErect';
			case 'mall', 'mallxmas': 'mallErect';
			case 'school': 'schoolErect';
			case 'schoolevil': 'schoolEvilErect';
			case 'tank', 'tankmanbattlefield': 'tankErect';
			case 'phillystreets': 'phillyStreetsErect';
			case 'limo', 'limoride': 'limoErect';
			default: stageId;
		};
	}

	static function mapBuiltinStageToLobbyIdx(stageId:String):Int
	{
		if (stageId == null) return -1;
		return switch (stageId.trim().toLowerCase())
		{
			case 'stage', 'mainstage': 0;
			case 'spooky', 'spookymansion': 1;
			case 'philly', 'phillytrain': 2;
			case 'mall', 'mallxmas': 3;
			case 'school': 4;
			case 'tank', 'tankmanbattlefield': 5;
			case 'phillystreets': 6;
			case 'limo', 'limoride': 7;
			case 'stageerect', 'mainstageerect': 8;
			case 'spookyerect', 'spookymansionerect': 9;
			case 'phillyerect', 'phillytrainerect': 10;
			case 'mallerect', 'mallxmaserect': 11;
			case 'schoolerect': 12;
			case 'tankerect', 'tankmanbattlefielderect': 13;
			case 'phillystreetserect': 14;
			case 'limoerect', 'limorideerect': 15;
			case 'mallevil': 16;
			case 'schoolevil': 17;
			case 'schoolevilerect': 18;
			case 'phillyblazin': 19;
			default: -1;
		};
	}

	static function extractVSliceMixInfo(song:String, songPath:String, diff:String, ?voiceTrack:String = ''):{baseSlug:String, mixTag:String}
	{
		var rawSrc:String = (songPath != null && songPath.trim().length > 0) ? songPath.trim() : ((song != null) ? song.trim() : '');
		var slug = Paths.formatToSongPath(rawSrc);
		var mixTag:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		var baseSlug:String = slug;

		var parenRe = ~/^(.*?)\s*\(\s*([A-Za-z0-9_\-]+)(?:\s+mix)?\s*\)\s*$/i;
		for (cand in [song, songPath])
		{
			if (cand == null) continue;
			var t = cand.trim();
			if (parenRe.match(t))
			{
				var basePart = Paths.formatToSongPath(parenRe.matched(1).trim());
				var tagPart = parenRe.matched(2).trim().toLowerCase();
				if (basePart.length > 0) baseSlug = basePart;
				if (mixTag.length == 0 && tagPart.length > 0 && tagPart != 'normal' && tagPart != 'hard' && tagPart != 'easy' && tagPart != 'default')
					mixTag = tagPart;
				break;
			}
		}

		var slugMixRe = ~/^(.+)-([a-z0-9_]+)-mix$/i;
		if (slugMixRe.match(baseSlug))
		{
			var b2 = slugMixRe.matched(1).trim();
			var t2 = slugMixRe.matched(2).trim().toLowerCase();
			if (b2.length > 0) baseSlug = b2;
			if (mixTag.length == 0 && t2.length > 0) mixTag = t2;
		}

		// also inspect difficulty string for parenthetical or suffixed variation (e.g. "Hard (Sky)", "erect", "pico-hard")
		if (mixTag.length == 0 && diff != null)
		{
			var dTrim = diff.trim().toLowerCase();
			var dParen = ~/\(\s*([a-z0-9_\-]+)(?:\s+mix)?\s*\)/i;
			if (dParen.match(dTrim))
				mixTag = dParen.matched(1).toLowerCase();
			else if (dTrim == 'erect' || dTrim == 'nightmare')
				mixTag = 'erect';
			else if (dTrim.indexOf('pico') >= 0)
				mixTag = 'pico';
		}

		return {baseSlug: baseSlug, mixTag: mixTag};
	}

	function resolveSelectedSongStageRoots(r:OnlineRoomData, mixTag:String):Array<String>
	{
		var roots:Array<String> = [];
		#if sys
		if (r == null) return roots;
		if (!r.isBaseSong && r.modFolder != null && r.modFolder.trim().length > 0)
		{
			var safeMod:String = OnlineModSync.sanitizeModFolder(r.modFolder);
			if (OnlineManager.isSongProvider())
				roots.push(OnlineModSync.resolveHostSourceRoot(safeMod));
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
		}
		else
		{
			// base songs also inspect streamed base cache, installed V-Slice mixes & base asset charts
			if (mixTag.length > 0)
			{
				roots.push(OnlineModSync.getGuestTargetRoot(OnlineModSync.BASE_ONLINE_MOD_FOLDER, true));
				for (gm in Mods.parseList().enabled)
					roots.push(mobile.StorageUtil.getModsDirectory() + gm);
			}
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets/shared');
			roots.push('assets/full_game/shared');
		}
		#end
		return roots;
	}

	function resolveSelectedSongStageId(r:OnlineRoomData, ?prebuiltRoots:Array<String>, ?roomVtOverride:String):String
	{
		if (r == null) return '';
		return resolveStageIdFromFields(r.song, r.songPath, r.diff, r.modFolder, r.isBaseSong,
			roomVtOverride != null ? roomVtOverride : OnlineManager.resolveRoomVoiceTrack(r), prebuiltRoots);
	}

	function resolveStageIdFromFields(song:String, songPath:String, diffRaw:String, modFolder:String, isBaseSong:Bool, roomVtRaw:String, ?prebuiltRoots:Array<String>):String
	{
		if (song == null || song.trim().length == 0) return '';
		var slug:String = Paths.formatToSongPath((songPath != null && songPath.trim().length > 0) ? songPath : song);
		var rawSongTitleLow:String = (song != null) ? song.trim().toLowerCase() : '';
		var rawPathLow:String = (songPath != null && songPath.trim().length > 0) ? songPath.trim().toLowerCase() : '';
		var rawSlugLow:String = (rawSongTitleLow.length > 0 && rawSongTitleLow != slug) ? rawSongTitleLow : ((rawPathLow.length > 0 && rawPathLow != slug) ? rawPathLow : slug);
		if (slug == null || slug.length == 0) return '';
		var diff:String = (diffRaw != null && diffRaw.trim().length > 0) ? diffRaw.trim() : 'Hard';
		var diffLow = diff.toLowerCase();
		var roomVtLow:String = (roomVtRaw != null ? roomVtRaw : '').trim().toLowerCase();
		var mixInfo = extractVSliceMixInfo(song, songPath, diff, roomVtLow);
		var baseSlug:String = mixInfo.baseSlug;
		var mixTag:String = mixInfo.mixTag;

		#if sys
		var roots:Array<String> = (prebuiltRoots != null) ? prebuiltRoots : [];
		if (roots.length == 0 && !isBaseSong && modFolder != null && modFolder.trim().length > 0)
		{
			var safeMod:String = OnlineModSync.sanitizeModFolder(modFolder);
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
		}

		for (root in roots)
		{
			if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
			// Hybrid Psych + V-Slice mods: check exact-difficulty Psych chart FIRST when no V-Slice mix/voiceTrack override is active
			// (mirrors Song.hx priority so host & guest preview the exact stage of the chart that will actually play)
			if (roomVtLow.length == 0 && mixTag.length == 0)
			{
				var exactDiffSuf:String = (diffLow == 'normal' || diffLow == 'default') ? '' : ('-' + Paths.formatToSongPath(diff));
				var exactDataDir = '$root/data';
				if (FileSystem.exists(exactDataDir) && FileSystem.isDirectory(exactDataDir))
				{
					var exactDirs:Array<String> = [];
					if (rawSlugLow.length > 0 && rawSlugLow != slug && FileSystem.exists('$exactDataDir/$rawSlugLow') && FileSystem.isDirectory('$exactDataDir/$rawSlugLow'))
						exactDirs.push('$exactDataDir/$rawSlugLow');
					if (FileSystem.exists('$exactDataDir/$slug') && FileSystem.isDirectory('$exactDataDir/$slug'))
						exactDirs.push('$exactDataDir/$slug');
					for (ed in exactDirs)
					{
						var ecands:Array<String> = [];
						if (rawSlugLow.length > 0 && rawSlugLow != slug) ecands.push('$ed/$rawSlugLow$exactDiffSuf.json');
						ecands.push('$ed/$slug$exactDiffSuf.json');
						for (ec in ecands)
						{
							if (!FileSystem.exists(ec)) continue;
							try
							{
								var ej:Dynamic = haxe.Json.parse(File.getContent(ec));
								var einner:Dynamic = (ej != null && ej.song != null && !Std.isOfType(ej.song, String)) ? ej.song : ej;
								if (einner != null && einner.stage != null)
								{
									var est:String = Std.string(einner.stage).trim();
									if (est.length > 0) return est;
								}
							}
							catch (_:Dynamic) {}
						}
					}
				}
			}
			// V-Slice metadata JSON
			for (vsRel in ['data/songs', '_merge/data/songs'])
			{
				var vsDir = '$root/$vsRel';
				if (!FileSystem.exists(vsDir) || !FileSystem.isDirectory(vsDir)) continue;
				var vsFolder:String = FileSystem.exists('$vsDir/$baseSlug') ? baseSlug : slug;
				if (!FileSystem.exists('$vsDir/$vsFolder'))
				{
					var slugCompact = baseSlug.replace('-', '').replace('_', '');
					try
					{
						for (sf in FileSystem.readDirectory(vsDir))
						{
							var sfl = sf.toLowerCase();
							var sfNorm = Paths.formatToSongPath(sf);
							if (sfl == baseSlug || sfl == slug || sfNorm == baseSlug || sfNorm == slug
								|| sfl.endsWith('_' + baseSlug) || sfl.endsWith('-' + baseSlug)
								|| sfl.replace('-', '').replace('_', '') == slugCompact)
							{
								vsFolder = sf;
								break;
							}
						}
					}
					catch (_:Dynamic) {}
				}
				var vsCands:Array<String> = [];
				if (mixTag.length > 0)
					vsCands.push('$vsDir/$vsFolder/$vsFolder-metadata-$mixTag.json');
				if (roomVtLow.length > 0 && roomVtLow != mixTag)
					vsCands.push('$vsDir/$vsFolder/$vsFolder-metadata-$roomVtLow.json');
				if (diffLow == 'erect' || diffLow == 'nightmare') vsCands.push('$vsDir/$vsFolder/$vsFolder-metadata-erect.json');
				else if (diffLow.indexOf('pico') >= 0 && mixTag != 'pico') vsCands.push('$vsDir/$vsFolder/$vsFolder-metadata-pico.json');
				vsCands.push('$vsDir/$vsFolder/$vsFolder-metadata.json');
				for (vc in vsCands)
				{
					if (!FileSystem.exists(vc)) continue;
					try
					{
						var j:Dynamic = haxe.Json.parse(File.getContent(vc));
						if (j != null && j.playData != null && j.playData.stage != null)
						{
							var st:String = Std.string(j.playData.stage).trim();
							if (st.length > 0) return st;
						}
					}
					catch (_:Dynamic) {}
				}
				// generic songName scan across all *-metadata*.json in the song folder (catches any custom mix)
				var vsSongDir = '$vsDir/$vsFolder';
				if (rawSongTitleLow.length > 0 && FileSystem.exists(vsSongDir) && FileSystem.isDirectory(vsSongDir))
				{
					try
					{
						for (mf in FileSystem.readDirectory(vsSongDir))
						{
							if (!mf.toLowerCase().contains('metadata') || !mf.toLowerCase().endsWith('.json')) continue;
							var j:Dynamic = haxe.Json.parse(File.getContent('$vsSongDir/$mf'));
							if (j != null && j.songName != null && Std.string(j.songName).trim().toLowerCase() == rawSongTitleLow
								&& j.playData != null && j.playData.stage != null)
							{
								var st:String = Std.string(j.playData.stage).trim();
								if (st.length > 0) return st;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			// Psych chart JSON (data/<songDir>/<song>-<diff>.json
			var diffSuf:String = (diffLow == 'normal' || diffLow == 'default') ? '' : ('-' + Paths.formatToSongPath(diff));
			var dataDir = '$root/data';
			var dirCands:Array<String> = [];
			if (rawSlugLow.length > 0 && rawSlugLow != slug && FileSystem.exists('$dataDir/$rawSlugLow') && FileSystem.isDirectory('$dataDir/$rawSlugLow'))
				dirCands.push('$dataDir/$rawSlugLow');
			if (FileSystem.exists('$dataDir/$slug') && FileSystem.isDirectory('$dataDir/$slug'))
				dirCands.push('$dataDir/$slug');
			if (baseSlug != slug && FileSystem.exists('$dataDir/$baseSlug') && FileSystem.isDirectory('$dataDir/$baseSlug'))
				dirCands.push('$dataDir/$baseSlug');
			if (dirCands.length == 0 && FileSystem.exists(dataDir) && FileSystem.isDirectory(dataDir))
			{
				var slugCompact = baseSlug.replace('-', '').replace('_', '');
				try
				{
					for (sf in FileSystem.readDirectory(dataDir))
					{
						var sfl = sf.toLowerCase();
						if (sfl == rawSlugLow || sfl == slug || sfl == baseSlug || Paths.formatToSongPath(sf) == baseSlug || sfl.replace('-', '').replace('_', '').replace(' ', '') == slugCompact)
						{
							var candDir = '$dataDir/$sf';
							if (FileSystem.isDirectory(candDir) && !dirCands.contains(candDir))
							{
								if (sfl == rawSlugLow) dirCands.unshift(candDir);
								else dirCands.push(candDir);
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			var psCands:Array<String> = [];
			for (psSongDir in dirCands)
			{
				if (rawSlugLow.length > 0 && rawSlugLow != slug)
				{
					psCands.push('$psSongDir/$rawSlugLow$diffSuf.json');
					psCands.push('$psSongDir/$rawSlugLow.json');
				}
				psCands.push('$psSongDir/$slug$diffSuf.json');
				psCands.push('$psSongDir/$slug.json');
				if (baseSlug != slug)
				{
					psCands.push('$psSongDir/$baseSlug$diffSuf.json');
					psCands.push('$psSongDir/$baseSlug.json');
				}
				try
				{
					var folderBase = psSongDir.substr(psSongDir.lastIndexOf('/') + 1);
					psCands.push('$psSongDir/$folderBase$diffSuf.json');
					psCands.push('$psSongDir/$folderBase.json');
					for (f in FileSystem.readDirectory(psSongDir))
					{
						var fl = f.toLowerCase();
						if (!fl.endsWith('.json') || fl.contains('events') || fl.contains('dialogue')) continue;
						// Never let unrelated erect/nightmare/pico charts leak their stage onto normal/hard songs (e.g. bopeebo-hard -> stageErect!)
						var wantErect:Bool = (diffLow == 'erect' || diffLow == 'nightmare' || mixTag == 'erect');
						var wantPico:Bool = (diffLow.indexOf('pico') >= 0 || mixTag == 'pico');
						if (!wantErect && (fl.contains('-erect') || fl.contains('-nightmare'))) continue;
						if (!wantPico && fl.contains('-pico')) continue;
						psCands.push('$psSongDir/$f');
					}
				}
				catch (_:Dynamic) {}
			}
			for (pc in psCands)
			{
				if (!FileSystem.exists(pc)) continue;
				try
				{
					var j:Dynamic = haxe.Json.parse(File.getContent(pc));
					var inner:Dynamic = (j != null && j.song != null && !Std.isOfType(j.song, String)) ? j.song : j;
					if (inner != null && inner.stage != null)
					{
						var st:String = Std.string(inner.stage).trim();
						if (st.length > 0) return st;
					}
				}
				catch (_:Dynamic) {}
			}
			// Codename engine chart JSON
			var cnePacks:Array<String> = [root];
			var contentDir = '$root/content';
			if (FileSystem.exists(contentDir) && FileSystem.isDirectory(contentDir))
			{
				try
				{
					for (sub in FileSystem.readDirectory(contentDir))
					{
						var sp = '$contentDir/$sub';
						if (FileSystem.isDirectory(sp)) cnePacks.push(sp);
					}
				}
				catch (_:Dynamic) {}
			}
			var rawSongLow:String = song.trim().toLowerCase();
			for (pk in cnePacks)
			{
				var songsDir = '$pk/songs';
				if (!FileSystem.exists(songsDir) || !FileSystem.isDirectory(songsDir)) continue;
				try
				{
					for (sf in FileSystem.readDirectory(songsDir))
					{
						var sfl = sf.toLowerCase();
						if (sfl != rawSongLow && Paths.formatToSongPath(sf) != slug && Paths.formatToSongPath(sf) != baseSlug) continue;
						var chartsDir = '$songsDir/$sf/charts';
						if (!FileSystem.exists(chartsDir) || !FileSystem.isDirectory(chartsDir)) continue;
						var cCands:Array<String> = ['$chartsDir/$diffLow.json', '$chartsDir/${Paths.formatToSongPath(diff)}.json', '$chartsDir/normal.json', '$chartsDir/hard.json'];
						for (cc in cCands)
						{
							if (!FileSystem.exists(cc)) continue;
							var cj:Dynamic = haxe.Json.parse(File.getContent(cc));
							if (cj != null && cj.stage != null)
							{
								var st:String = Std.string(cj.stage).trim();
								if (st.length > 0) return st;
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		if (baseSlug == 'spaghetti') return 'sserafim';
		return upgradeStageIdIfErectDiff(backend.StageData.vanillaSongStage(baseSlug), diff);
	}

	#if (sys && LUA_ALLOWED)
	static final LUA_STAGE_PREVIEW_PRELUDE:String = "
		io = nil; os = nil; dofile = nil; loadfile = nil;
		if package then package.loadlib = nil; package.loaded.ffi = nil; if package.preload then package.preload.ffi = nil end end
		local __steps = 0
		if debug and debug.sethook then
			debug.sethook(function()
				__steps = __steps + 1
				if __steps > 250 then error('stage_preview_limit') end
			end, '', 1000)
		end

		local __sprites = {}
		local __added = {}
		local __addedSet = {}
		local __meta = {}
		function __seedMeta(k, v) __meta[k] = v end

		lowQuality = false
		downscroll = false
		middlescroll = false
		shadersEnabled = false
		flashingLights = true
		screenWidth = 1280
		screenHeight = 720
		curBpm = 120
		bpm = 120
		crochet = 500
		stepCrochet = 125
		curBeat = 0
		curStep = 0
		songName = ''
		difficultyName = 'Hard'
		boyfriendName = 'bf'
		dadName = 'dad'
		gfName = 'gf'
		version = '1.0.4'

		local function __ensure(tag)
			local k = tostring(tag)
			return __sprites[k]
		end

		function makeLuaSprite(tag, image, x, y)
			local k = tostring(tag)
			__sprites[k] = {
				tag = k,
				image = tostring(image or ''),
				x = tonumber(x) or 0,
				y = tonumber(y) or 0,
				sx = 1, sy = 1,
				sfx = 1, sfy = 1,
				alpha = 1,
				flipX = false, flipY = false,
				antialiasing = true,
				visible = true,
				hud = false,
				front = false,
				uh = false,
				gw = 0, gh = 0,
				anims = {}
			}
		end

		local __subScrollW = ((640 / 0.7) - 640)
		local __subScrollH = ((360 / 0.7) - 360)
		function subScrollPos(sx, sy)
			local a = tonumber(sx) or 1
			local b = tonumber(sy) or a
			return { __subScrollW * (a - 1), __subScrollH * (b - 1) }
		end
		function makeBackDropX(tag, image, x, y) makeLuaSprite(tag, image, x, y) end
		function addInstance(tag, front) addLuaSprite(tag, front) end
		function setObjAlpha(tag, a)
			local s = __sprites[tostring(tag)]
			if s and tonumber(a) ~= nil then s.alpha = tonumber(a) end
		end
		function getObjAlpha(tag)
			local s = __sprites[tostring(tag)]
			return (s and s.alpha) or 1
		end
		function setObjPos(tag, x, y)
			local s = __sprites[tostring(tag)]
			if not s then return end
			if tonumber(x) ~= nil then s.x = tonumber(x) end
			if tonumber(y) ~= nil then s.y = tonumber(y) end
		end
		function setObjX(tag, x)
			local s = __sprites[tostring(tag)]
			if s and tonumber(x) ~= nil then s.x = tonumber(x) end
		end
		function setObjY(tag, y)
			local s = __sprites[tostring(tag)]
			if s and tonumber(y) ~= nil then s.y = tonumber(y) end
		end
		function addToX(tag, dx)
			local s = __sprites[tostring(tag)]
			if s and tonumber(dx) ~= nil then s.x = s.x + tonumber(dx) end
		end
		function addToY(tag, dy)
			local s = __sprites[tostring(tag)]
			if s and tonumber(dy) ~= nil then s.y = s.y + tonumber(dy) end
		end
		function addToPos(tag, dx, dy)
			addToX(tag, dx); addToY(tag, dy)
		end
		function setObjectColor(tag, c) end
		function setCamFollow(x, y) end
		function blendCoeff(a) return 1 - ((tonumber(a) or 0) / 255) end
		function Random(r) return 0 end
		function makeGroup(o) end
		function makeSpriteGrp(o, x, y) end
		function addToGrp(o, g) end
		function insertInGrp(o, g, i) end
		function removeFromGrp(o, g) end

		function makeAnimatedLuaSprite(tag, image, x, y, stype)
			makeLuaSprite(tag, image, x, y)
			local s = __sprites[tostring(tag)]
			if s then s.animated = true end
		end

		function addAnimationByPrefix(tag, name, prefix, fps, loop)
			local s = __ensure(tag)
			if not s then return end
			table.insert(s.anims, {
				name = tostring(name or ''),
				prefix = tostring(prefix or ''),
				fps = tonumber(fps) or 24,
				loop = (loop == true)
			})
		end

		function addAnimationByIndices(tag, name, prefix, indices, fps)
			addAnimationByPrefix(tag, name, prefix, fps or 24, false)
		end

		function setScrollFactor(tag, sx, sy)
			local s = __ensure(tag)
			if not s then return end
			if sx == nil and sy == nil then
				s.sfx = 0
				s.sfy = 0
			else
				s.sfx = tonumber(sx) or 1
				s.sfy = tonumber(sy) or s.sfx
			end
		end

		function scaleObject(tag, sx, sy, uh)
			local t = tostring(tag or '')
			local nsx = tonumber(sx)
			if nsx and nsx > 0.02 then
				if t == 'boyfriend' or t == 'boyfriendGroup' then __meta.bfScale = nsx; return
				elseif t == 'dad' or t == 'dadGroup' then __meta.dadScale = nsx; return end
			end
			local s = __ensure(tag)
			if not s then return end
			s.sx = nsx or 1
			s.sy = tonumber(sy) or s.sx
			if uh ~= false then s.uh = true end
		end

		function setGraphicSize(tag, w, h, uh)
			local s = __ensure(tag)
			if not s then return end
			s.gw = tonumber(w) or 0
			s.gh = tonumber(h) or 0
			if uh ~= false then s.uh = true end
		end

		function setObjectCamera(tag, cam)
			local t = tostring(tag or '')
			local c = string.lower(tostring(cam or ''))
			local isHudCam = (c ~= '' and c ~= 'game' and c ~= 'camgame')
			if isHudCam then
				if t == 'boyfriend' or t == 'boyfriendGroup' then __meta.bfHud = 1; return
				elseif t == 'dad' or t == 'dadGroup' then __meta.dadHud = 1; return end
			end
			local s = __ensure(tag)
			if not s then return end
			if isHudCam then s.hud = true end
		end

		function instanceArg(name) return tostring(name or '') end

		function setProperty(prop, val)
			if type(prop) ~= 'string' then return end
			if prop == 'defaultCamZoom' then
				local nz = tonumber(val)
				if nz and nz > 0.1 then __meta.defaultZoom = nz end
				return
			end
			local dot = string.find(prop, '%.')
			if not dot then return end
			local tag = string.sub(prop, 1, dot - 1)
			local rest = string.sub(prop, dot + 1)
			if tag == 'boyfriend' or tag == 'dad' or tag == 'gf' or tag == 'boyfriendGroup' or tag == 'dadGroup' or tag == 'gfGroup' then
				if rest == 'camera' then
					local cv = string.lower(tostring(val or ''))
					if cv ~= '' and cv ~= 'game' and cv ~= 'camgame' then
						if tag == 'boyfriend' or tag == 'boyfriendGroup' then __meta.bfHud = 1
						elseif tag == 'dad' or tag == 'dadGroup' then __meta.dadHud = 1 end
					end
					return
				end
				local nv = tonumber(val)
				if nv ~= nil then
					if rest == 'x' or rest == 'y' then
						__meta[tag..'_'..rest] = nv
					elseif (rest == 'scale.x' or rest == 'scale.y') and nv > 0.02 then
						if tag == 'boyfriend' or tag == 'boyfriendGroup' then __meta.bfScale = nv
						elseif tag == 'dad' or tag == 'dadGroup' then __meta.dadScale = nv end
					end
				end
				return
			end
			local s = __sprites[tag]
			if not s then return end
			if rest == 'x' then s.x = tonumber(val) or s.x
			elseif rest == 'y' then s.y = tonumber(val) or s.y
			elseif rest == 'alpha' then s.alpha = tonumber(val) or s.alpha
			elseif rest == 'visible' then s.visible = (val ~= false and val ~= 0)
			elseif rest == 'flipX' then s.flipX = (val == true)
			elseif rest == 'flipY' then s.flipY = (val == true)
			elseif rest == 'antialiasing' then s.antialiasing = (val ~= false)
			elseif rest == 'camera' then
				local cv = string.lower(tostring(val or ''))
				if cv ~= '' and cv ~= 'game' and cv ~= 'camgame' then s.hud = true end
			elseif rest == 'scale.x' then s.sx = tonumber(val) or s.sx
			elseif rest == 'scale.y' then s.sy = tonumber(val) or s.sy
			elseif rest == 'scrollFactor.x' then s.sfx = tonumber(val) or s.sfx
			elseif rest == 'scrollFactor.y' then s.sfy = tonumber(val) or s.sfy
			end
		end

		function setCharacterX(charType, val)
			local nv = tonumber(val)
			if nv == nil then return end
			local c = string.lower(tostring(charType or ''))
			if c == 'bf' or c == 'boyfriend' then __meta.boyfriendGroup_x = nv
			elseif c == 'dad' or c == 'opponent' then __meta.dadGroup_x = nv
			elseif c == 'gf' or c == 'girlfriend' then __meta.gfGroup_x = nv; __meta.gf_x = nv end
		end
		function setCharacterY(charType, val)
			local nv = tonumber(val)
			if nv == nil then return end
			local c = string.lower(tostring(charType or ''))
			if c == 'bf' or c == 'boyfriend' then __meta.boyfriendGroup_y = nv
			elseif c == 'dad' or c == 'opponent' then __meta.dadGroup_y = nv
			elseif c == 'gf' or c == 'girlfriend' then __meta.gfGroup_y = nv; __meta.gf_y = nv end
		end

		function getProperty(prop)
			if type(prop) == 'string' then
				if prop == 'defaultCamZoom' then return __meta.defaultZoom or 0.9 end
				local dot = string.find(prop, '%.')
				if dot then
					local tag = string.sub(prop, 1, dot - 1)
					local rest = string.sub(prop, dot + 1)
					if (tag == 'boyfriend' or tag == 'dad' or tag == 'gf' or tag == 'boyfriendGroup' or tag == 'dadGroup' or tag == 'gfGroup') and (rest == 'x' or rest == 'y') then
						return __meta[tag..'_'..rest] or 0
					end
					local s = __sprites[tag]
					if s then
						if rest == 'x' then return s.x
						elseif rest == 'y' then return s.y
						elseif rest == 'alpha' then return s.alpha
						elseif rest == 'scale.x' then return s.sx
						elseif rest == 'scale.y' then return s.sy
						end
					end
				end
			end
			return 0
		end

		function addLuaSprite(tag, front)
			local k = tostring(tag)
			local s = __sprites[k]
			if not s then return end
			s.front = (front == true)
			if not __addedSet[k] then
				__addedSet[k] = true
				table.insert(__added, s)
			end
		end

		function getRandomInt(a, b) return tonumber(a) or 0 end
		function getRandomFloat(a, b) return tonumber(a) or 0 end
		function getRandomBool() return false end
		function stringStartsWith(s, p) return string.sub(tostring(s or ''), 1, #tostring(p or '')) == tostring(p or '') end
		function stringEndsWith(s, p) local a,b = tostring(s or ''), tostring(p or ''); return b == '' or string.sub(a, -#b) == b end
		function luaSpriteExists(tag) return __sprites[tostring(tag)] ~= nil end
		function setLuaSpriteScrollFactor(tag, sx, sy) setScrollFactor(tag, sx, sy) end
		function luaSpriteAddAnimationByPrefix(tag, name, prefix, fps, loop) addAnimationByPrefix(tag, name, prefix, fps, loop) end
		function luaSpritePlayAnimation(tag, name)
			local s = __ensure(tag)
			if s and name ~= nil then s.startAnim = tostring(name) end
		end
		function playAnim(tag, name)
			local s = __ensure(tag)
			if s and name ~= nil then s.startAnim = tostring(name) end
		end
		function objectPlayAnimation(tag, name)
			local s = __ensure(tag)
			if s and name ~= nil then s.startAnim = tostring(name) end
		end
		function updateHitbox(tag)
			local s = __sprites[tostring(tag)]
			if s then s.uh = true end
		end
		function setObjectOrder(tag, ord) end
		function removeLuaSprite(tag)
			local s = __sprites[tostring(tag)]
			if s then s.visible = false end
		end
		function doTweenAlpha(twTag, obj, val, dur)
			local s = __sprites[tostring(obj)]
			local d = tonumber(dur) or 0
			local a = tonumber(val)
			if s and a ~= nil and d <= 0.5 then s.alpha = a end
		end
		function screenCenter(tag, axes)
			local s = __ensure(tag)
			if not s then return end
			local a = string.lower(tostring(axes or 'xy'))
			local w = (s.gw and s.gw > 0) and (s.gw * (s.sx or 1)) or 1280
			local h = (s.gh and s.gh > 0) and (s.gh * (s.sy or 1)) or 720
			if string.find(a, 'x') then s.x = (1280 - w) * 0.5 end
			if string.find(a, 'y') then s.y = (720 - h) * 0.5 end
		end
		function setBlendMode(tag, mode)
			local s = __ensure(tag)
			if s and mode ~= nil then s.blend = string.lower(tostring(mode)) end
		end
		function makeGraphic(tag, w, h, col)
			local s = __ensure(tag)
			if not s then return end
			s.gw = tonumber(w) or 1280
			s.gh = tonumber(h) or 720
			s.solidColor = tostring(col or 'FFFFFF')
		end
		function luaSpriteMakeGraphic(tag, w, h, col)
			makeGraphic(tag, w, h, col)
		end
		function precacheImage(p) end
		function precacheSound(p) end
		function precacheMusic(p) end
		function initLuaShader(s) end
		function setSpriteShader(t, s) end
		function setShaderFloat(t, p, v) end
		function setShaderInt(t, p, v) end
		function setShaderBool(t, p, v) end
		function setPropertyFromClass(c, p, v) end
		function getPropertyFromClass(c, p) return 0 end
		function setPropertyFromGroup(g, i, p, v) end
		function getPropertyFromGroup(g, i, p) return 0 end
		function doTweenX() end; function doTweenY() end; function doTweenAlpha() end
		function doTweenAngle() end; function doTweenColor() end; function doTweenZoom() end
		function cancelTween() end; function runTimer() end; function cancelTimer() end
		function playSound() end; function playMusic() end; function debugPrint() end
		function makeLuaText() end; function addLuaText() end; function setTextSize() end
		function setTextFont() end; function setTextAlignment() end; function setTextBorder() end
		function setTextColor() end; function setTextString() end
		function addHaxeLibrary() end; function runHaxeCode() end; function addCharacterToList() end
		function triggerEvent() end; function cameraFlash() end; function cameraShake() end
		function cameraFade() end; function setHealthBarColors() end; function close() end
		function addLuaScript() end; function removeLuaScript() end; function setObjectColor() end
		function makeSpriteGrp() end; function setObjFrameRate() end; function setObjFlipXAnim() end
		function createInstance() end
		local __vars = {}
		function setVar(k, v) __vars[tostring(k)] = v end
		function getVar(k) return __vars[tostring(k)] end
		function makeBackDropX(tag, img, x, y) makeLuaSprite(tag, img, x, y) end
		function makeBackdrop(tag, img, x, y) makeLuaSprite(tag, img, x, y) end
		function addInstance(tag, front) addLuaSprite(tag, front) end
		function addToGrp(tag, grp) addLuaSprite(tag, false) end
		function setObjAlpha(tag, a)
			local s = __sprites[tostring(tag)]
			if s then s.alpha = tonumber(a) or 1 end
		end
		function getObjCen(tag) return {0, 0} end
		local __noopFn = function() return 0 end
		setmetatable(_G, {
			__index = function(_, k)
				if k == 'onCreate' or k == 'onCreatePost' or k == 'onStartCountdown' or k == 'isStoryMode' or k == 'seenCutscene' or k == 'lowQuality' or k == 'shadersEnabled' then
					return nil
				end
				return __noopFn
			end
		})

		local __BS = string.char(92)
		local __QT = string.char(34)
		local __LF = string.char(10)
		local __CR = string.char(13)
		local function __esc(str)
			local t = tostring(str or '')
			t = string.gsub(t, __BS, __BS..__BS)
			t = string.gsub(t, __QT, __BS..__QT)
			t = string.gsub(t, __LF, ' ')
			t = string.gsub(t, __CR, ' ')
			return t
		end

		function __exportStageJson()
			local out = {}
			for i = 1, #__added do
				local s = __added[i]
				local hasSolid = (s ~= nil and s.solidColor ~= nil and s.solidColor ~= '')
				local allowFront = (not s.front) or (s.image ~= '')
				if s and s.visible and not s.hud and allowFront and (s.image ~= '' or hasSolid) and s.alpha > 0.01 then
					local aParts = {}
					for j = 1, #s.anims do
						local a = s.anims[j]
						table.insert(aParts, '{'..__QT..'name'..__QT..':'..__QT..__esc(a.name)..__QT..','..__QT..'prefix'..__QT..':'..__QT..__esc(a.prefix)..__QT..','..__QT..'fps'..__QT..':'..tostring(a.fps)..','..__QT..'loop'..__QT..':'..(a.loop and 'true' or 'false')..'}')
					end
					table.insert(out,
						'{'..__QT..'image'..__QT..':'..__QT..__esc(s.image)..__QT
						..','..__QT..'solidColor'..__QT..':'..__QT..__esc(s.solidColor or '')..__QT
						..','..__QT..'position'..__QT..':['..tostring(s.x)..','..tostring(s.y)..']'
						..','..__QT..'scale'..__QT..':['..tostring(s.sx)..','..tostring(s.sy)..']'
						..','..__QT..'scroll'..__QT..':['..tostring(s.sfx)..','..tostring(s.sfy)..']'
						..','..__QT..'alpha'..__QT..':'..tostring(s.alpha)
						..','..__QT..'flipX'..__QT..':'..(s.flipX and 'true' or 'false')
						..','..__QT..'flipY'..__QT..':'..(s.flipY and 'true' or 'false')
						..','..__QT..'front'..__QT..':'..(s.front and 'true' or 'false')
						..','..__QT..'antialiasing'..__QT..':'..(s.antialiasing and 'true' or 'false')
						..','..__QT..'updateHitbox'..__QT..':'..(s.uh and 'true' or 'false')
						..','..__QT..'gw'..__QT..':'..tostring(s.gw)..','..__QT..'gh'..__QT..':'..tostring(s.gh)
						..','..__QT..'blend'..__QT..':'..__QT..__esc(s.blend or '')..__QT
						..','..__QT..'startAnim'..__QT..':'..__QT..__esc(s.startAnim or '')..__QT
						..','..__QT..'animations'..__QT..':['..table.concat(aParts, ',')..']}'
					)
				end
			end
			return '['..table.concat(out, ',')..']'
		end

		function __exportStageMetaJson()
			local parts = {}
			for k, v in pairs(__meta) do
				if type(v) == 'number' then
					table.insert(parts, __QT..__esc(k)..__QT..':'..tostring(v))
				end
			end
			return '{'..table.concat(parts, ',')..'}'
		end
	";

	public static function extractLuaStageProps(luaPath:String, stageId:String, ?songDisplay:String = '', ?diffDisplay:String = 'Hard', ?outMeta:Dynamic = null):Array<Dynamic>
	{
		if (luaPath == null || !FileSystem.exists(luaPath)) return null;
		var L = LuaL.newstate();
		if (L == null) return null;
		var parsed:Array<Dynamic> = null;
		try
		{
			LuaL.openlibs(L);
			#if android
			LuaL.dostring(L, "if jit and jit.off then jit.off() end");
			#end
			if (LuaL.dostring(L, LUA_STAGE_PREVIEW_PRELUDE) != 0)
			{
				var perr:String = Lua.tostring(L, -1);
				trace('[OnlineRoomState] Lua prelude error ($stageId): $perr');
				OnlineModSync.addTechLog('STAGE_PREVIEW', 'Lua prelude error (' + stageId + '): ' + perr, true);
				Lua.pop(L, 1);
			}
			LuaL.dostring(L, 'curStage = "' + stageId.replace('\\', '\\\\').replace('"', '\\"') + '"');
			if (songDisplay != null && songDisplay.length > 0)
				LuaL.dostring(L, 'songName = "' + songDisplay.replace('\\', '\\\\').replace('"', '\\"') + '"');
			if (diffDisplay != null && diffDisplay.length > 0)
				LuaL.dostring(L, 'difficultyName = "' + diffDisplay.replace('\\', '\\\\').replace('"', '\\"') + '"');
			if (outMeta != null)
			{
				if (outMeta.bfX != null) LuaL.dostring(L, '__seedMeta("boyfriendGroup_x", ' + outMeta.bfX + '); __seedMeta("boyfriend_x", ' + outMeta.bfX + ')');
				if (outMeta.bfY != null) LuaL.dostring(L, '__seedMeta("boyfriendGroup_y", ' + outMeta.bfY + '); __seedMeta("boyfriend_y", ' + outMeta.bfY + ')');
				if (outMeta.dadX != null) LuaL.dostring(L, '__seedMeta("dadGroup_x", ' + outMeta.dadX + '); __seedMeta("dad_x", ' + outMeta.dadX + ')');
				if (outMeta.dadY != null) LuaL.dostring(L, '__seedMeta("dadGroup_y", ' + outMeta.dadY + '); __seedMeta("dad_y", ' + outMeta.dadY + ')');
				if (outMeta.gfX != null) LuaL.dostring(L, '__seedMeta("gfGroup_x", ' + outMeta.gfX + '); __seedMeta("gf_x", ' + outMeta.gfX + ')');
				if (outMeta.gfY != null) LuaL.dostring(L, '__seedMeta("gfGroup_y", ' + outMeta.gfY + '); __seedMeta("gf_y", ' + outMeta.gfY + ')');
				if (outMeta.defaultZoom != null) LuaL.dostring(L, '__seedMeta("defaultZoom", ' + outMeta.defaultZoom + ')');
			}
			var scriptSrc = File.getContent(luaPath);
			if (scriptSrc != null && scriptSrc.length > 0)
			{
				if (scriptSrc.charCodeAt(0) == 0xFEFF) scriptSrc = scriptSrc.substr(1);
				LuaL.dostring(L, scriptSrc);
				LuaL.dostring(L, "local fn = rawget(_G, 'onCreate'); if type(fn) == 'function' then pcall(fn) end");
				LuaL.dostring(L, "local fn = rawget(_G, 'onCreatePost'); if type(fn) == 'function' then pcall(fn) end");
				LuaL.dostring(L, "__stage_json_out = __exportStageJson()");
				Lua.getglobal(L, "__stage_json_out");
				var jsonStr:String = Lua.tostring(L, -1);
				Lua.pop(L, 1);
				if (jsonStr != null && jsonStr.startsWith('['))
				{
					var dec:Dynamic = haxe.Json.parse(jsonStr);
					if (Std.isOfType(dec, Array)) parsed = cast dec;
				}
				if (outMeta != null)
				{
					LuaL.dostring(L, "__stage_meta_out = __exportStageMetaJson()");
					Lua.getglobal(L, "__stage_meta_out");
					var metaStr:String = Lua.tostring(L, -1);
					Lua.pop(L, 1);
					if (metaStr != null && metaStr.startsWith('{'))
					{
						var mObj:Dynamic = haxe.Json.parse(metaStr);
						if (mObj != null)
						{
							for (f in Reflect.fields(mObj))
								Reflect.setField(outMeta, f, Reflect.field(mObj, f));
						}
					}
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[OnlineRoomState] Lua stage preview extract fallback ($stageId): $e');
		}
		try { Lua.close(L); } catch (_:Dynamic) {}
		return parsed;
	}
	#end

	#if sys
	static function extractCodenameXmlStage(xmlPath:String):{
		props:Array<Dynamic>,
		bfX:Float, bfY:Float, bfScale:Float,
		dadX:Float, dadY:Float, dadScale:Float,
		gfX:Float, gfY:Float,
		defaultZoom:Float
	}
	{
		if (xmlPath == null || !FileSystem.exists(xmlPath)) return null;
		try
		{
			var raw = File.getContent(xmlPath);
			if (raw == null || raw.trim().length == 0) return null;
			var doc:Xml = Xml.parse(raw);
			var rootEl:Xml = doc.firstElement();
			if (rootEl == null) return null;
			var folder:String = rootEl.exists('folder') ? rootEl.get('folder').trim().replace('\\', '/') : '';
			if (folder.length > 0 && !folder.endsWith('/')) folder += '/';
			var defaultZoom = 0.9;
			if (rootEl.exists('zoom'))
			{
				var zv = Std.parseFloat(rootEl.get('zoom'));
				if (!Math.isNaN(zv) && zv > 0.15) defaultZoom = zv;
			}
			// Codename engine default char anchors (Stage.getDefaultPos)
			var bfX = 770.0;
			var bfY = 100.0;
			var bfScale = 1.0;
			var dadX = 100.0;
			var dadY = 100.0;
			var dadScale = 1.0;
			var gfX = 400.0;
			var gfY = 130.0;
			var props:Array<Dynamic> = [];
			var afterProps:Array<Dynamic> = [];
			var seenMainChar = false;

			inline function readNodeScale(el:Xml):Float
			{
				var sc = 1.0;
				if (el.exists('scale'))
				{
					var v = Std.parseFloat(el.get('scale'));
					if (!Math.isNaN(v) && v > 0.05) sc = v;
				}
				else if (el.exists('scalex'))
				{
					var v = Std.parseFloat(el.get('scalex'));
					if (!Math.isNaN(v) && v > 0.05) sc = v;
				}
				return sc;
			}

			for (el in rootEl.elements())
			{
				var tag = el.nodeName.toLowerCase();
				var charRole:String = tag;
				if ((tag == 'character' || tag == 'char') && el.exists('name'))
					charRole = el.get('name').trim().toLowerCase();

				if (charRole == 'boyfriend' || charRole == 'bf' || charRole == 'player')
				{
					seenMainChar = true;
					if (el.exists('x')) { var v = Std.parseFloat(el.get('x')); if (!Math.isNaN(v)) bfX = v; }
					if (el.exists('y')) { var v = Std.parseFloat(el.get('y')); if (!Math.isNaN(v)) bfY = v; }
					bfScale = readNodeScale(el);
					continue;
				}
				if (charRole == 'dad' || charRole == 'opponent')
				{
					seenMainChar = true;
					if (el.exists('x')) { var v = Std.parseFloat(el.get('x')); if (!Math.isNaN(v)) dadX = v; }
					if (el.exists('y')) { var v = Std.parseFloat(el.get('y')); if (!Math.isNaN(v)) dadY = v; }
					dadScale = readNodeScale(el);
					continue;
				}
				if (charRole == 'girlfriend' || charRole == 'gf')
				{
					if (el.exists('x')) { var v = Std.parseFloat(el.get('x')); if (!Math.isNaN(v)) gfX = v; }
					if (el.exists('y')) { var v = Std.parseFloat(el.get('y')); if (!Math.isNaN(v)) gfY = v; }
					continue;
				}
				// collect background sprites (before BF/Dad) separately from post-character sprites
				if (tag != 'sprite' && tag != 'spr' && tag != 'sparrow') continue;
				var spr:String = el.exists('sprite') ? el.get('sprite').trim() : '';
				if (spr.length == 0) continue;
				var px:Float = el.exists('x') ? Std.parseFloat(el.get('x')) : 0.0;
				var py:Float = el.exists('y') ? Std.parseFloat(el.get('y')) : 0.0;
				if (Math.isNaN(px)) px = 0.0;
				if (Math.isNaN(py)) py = 0.0;
				var sx:Float = el.exists('scale') ? Std.parseFloat(el.get('scale')) : 1.0;
				var sy:Float = sx;
				if (el.exists('scalex')) sx = Std.parseFloat(el.get('scalex'));
				if (el.exists('scaley')) sy = Std.parseFloat(el.get('scaley'));
				if (Math.isNaN(sx) || sx <= 0) sx = 1.0;
				if (Math.isNaN(sy) || sy <= 0) sy = sx;
				var sfx:Float = el.exists('scroll') ? Std.parseFloat(el.get('scroll')) : 1.0;
				var sfy:Float = sfx;
				if (el.exists('scrollx')) sfx = Std.parseFloat(el.get('scrollx'));
				if (el.exists('scrolly')) sfy = Std.parseFloat(el.get('scrolly'));
				if (Math.isNaN(sfx)) sfx = 1.0;
				if (Math.isNaN(sfy)) sfy = sfx;
				var sprLow = spr.toLowerCase();
				if (sfx == 0.0 && sfy == 0.0 && ((props.length + afterProps.length) > 0 || sprLow.indexOf('grain') >= 0 || sprLow.indexOf('front') >= 0 || sprLow.indexOf('vignette') >= 0 || sprLow.indexOf('border') >= 0 || sprLow.indexOf('overlay') >= 0))
					continue;
				var al:Float = el.exists('alpha') ? Std.parseFloat(el.get('alpha')) : 1.0;
				if (Math.isNaN(al)) al = 1.0;
				var anims:Array<Dynamic> = [];
				for (an in el.elementsNamed('anim'))
				{
					var anName = an.exists('name') ? an.get('name') : 'idle';
					var anPref = an.exists('anim') ? an.get('anim') : '';
					var anFps = an.exists('fps') ? Std.parseInt(an.get('fps')) : 24;
					var anLoop = an.exists('loop') ? (an.get('loop').toLowerCase() == 'true') : true;
					if (anPref != null && anPref.length > 0)
						anims.push({name: anName, prefix: anPref, fps: anFps != null ? anFps : 24, loop: anLoop});
				}
				var propFlipX:Bool = (el.exists('flipX') && el.get('flipX').toLowerCase() == 'true');
				var propFlipY:Bool = (el.exists('flipY') && el.get('flipY').toLowerCase() == 'true');
				var propUpdateHitbox:Bool = (el.exists('updateHitbox') && el.get('updateHitbox').toLowerCase() == 'true');
				for (pn in el.elementsNamed('property'))
				{
					if (!pn.exists('name') || !pn.exists('value')) continue;
					var pName:String = pn.get('name').trim().toLowerCase();
					var pVal:String = pn.get('value').trim();
					var pNum:Float = Std.parseFloat(pVal);
					switch (pName)
					{
						case 'scale.x': if (!Math.isNaN(pNum) && pNum > 0) sx = pNum;
						case 'scale.y': if (!Math.isNaN(pNum) && pNum > 0) sy = pNum;
						case 'alpha': if (!Math.isNaN(pNum)) al = Math.max(0.0, Math.min(1.0, pNum));
						case 'scrollfactor.x' | 'scroll.x': if (!Math.isNaN(pNum)) sfx = pNum;
						case 'scrollfactor.y' | 'scroll.y': if (!Math.isNaN(pNum)) sfy = pNum;
						case 'x': if (!Math.isNaN(pNum)) px = pNum;
						case 'y': if (!Math.isNaN(pNum)) py = pNum;
						case 'flipx': propFlipX = (pVal.toLowerCase() == 'true');
						case 'flipy': propFlipY = (pVal.toLowerCase() == 'true');
						default:
					}
				}
				var propObj:Dynamic = {
					image: folder + spr,
					position: [px, py],
					scale: [sx, sy],
					scroll: [sfx, sfy],
					alpha: al,
					flipX: propFlipX,
					flipY: propFlipY,
					front: seenMainChar,
					antialiasing: !(el.exists('antialiasing') && el.get('antialiasing').toLowerCase() == 'false'),
					// Codename XMLUtil.loadSpriteFromXML only calls updateHitbox when updateHitbox="true"
					updateHitbox: propUpdateHitbox,
					animations: anims
				};
				if (!seenMainChar) props.push(propObj);
				else afterProps.push(propObj);
			}
			for (ap in afterProps) props.push(ap);
			if (props.length == 0) return null;
			return {
				props: props,
				bfX: bfX, bfY: bfY, bfScale: bfScale,
				dadX: dadX, dadY: dadY, dadScale: dadScale,
				gfX: gfX, gfY: gfY,
				defaultZoom: defaultZoom
			};
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function readTexturePackerIdleFrameMetrics(jsonPath:String, idlePrefix:String):{subW:Float, subH:Float, fx:Float, fy:Float, fw:Float, fh:Float}
	{
		if (jsonPath == null || !FileSystem.exists(jsonPath)) return null;
		try
		{
			var obj:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(jsonPath)));
			if (obj == null || obj.frames == null) return null;
			var wantPref:String = (idlePrefix != null) ? idlePrefix.trim().toLowerCase() : '';
			var entries:Array<{name:String, data:Dynamic}> = [];
			if (Std.isOfType(obj.frames, Array))
			{
				for (item in (cast obj.frames : Array<Dynamic>))
					if (item != null && item.filename != null)
						entries.push({name: Std.string(item.filename), data: item});
			}
			else
			{
				for (k in Reflect.fields(obj.frames))
					entries.push({name: k, data: Reflect.field(obj.frames, k)});
				entries.sort(function(a, b) return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0));
			}
			var firstMatch:{subW:Float, subH:Float, fx:Float, fy:Float, fw:Float, fh:Float} = null;
			for (e in entries)
			{
				var fd = e.data;
				if (fd == null || fd.frame == null) continue;
				var rawW:Float = (fd.frame.w != null) ? Std.parseFloat(Std.string(fd.frame.w)) : 0.0;
				var rawH:Float = (fd.frame.h != null) ? Std.parseFloat(Std.string(fd.frame.h)) : 0.0;
				var rotated:Bool = (fd.rotated == true);
				var sss = fd.spriteSourceSize;
				var src = fd.sourceSize;
				var sssX:Float = (sss != null && sss.x != null) ? Std.parseFloat(Std.string(sss.x)) : 0.0;
				var sssY:Float = (sss != null && sss.y != null) ? Std.parseFloat(Std.string(sss.y)) : 0.0;
				var sssW:Float = (sss != null && sss.w != null) ? Std.parseFloat(Std.string(sss.w)) : (rotated ? rawH : rawW);
				var sssH:Float = (sss != null && sss.h != null) ? Std.parseFloat(Std.string(sss.h)) : (rotated ? rawW : rawH);
				var srcW:Float = (src != null && src.w != null) ? Std.parseFloat(Std.string(src.w)) : sssW;
				var srcH:Float = (src != null && src.h != null) ? Std.parseFloat(Std.string(src.h)) : sssH;
				if (Math.isNaN(sssW) || Math.isNaN(sssH) || sssW <= 0 || sssH <= 0) continue;
				if (Math.isNaN(sssX)) sssX = 0.0;
				if (Math.isNaN(sssY)) sssY = 0.0;
				if (Math.isNaN(srcW) || srcW <= 0) srcW = sssW;
				if (Math.isNaN(srcH) || srcH <= 0) srcH = sssH;
				var metric = {subW: sssW, subH: sssH, fx: -sssX, fy: -sssY, fw: srcW, fh: srcH};
				if (firstMatch == null) firstMatch = metric;
				var nl:String = e.name.toLowerCase();
				if (wantPref.length == 0 || nl.startsWith(wantPref) || nl.indexOf(wantPref) == 0)
					return metric;
			}
			return firstMatch;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function readSparrowIdleFrameMetrics(xmlPath:String, idlePrefix:String):{subW:Float, subH:Float, fx:Float, fy:Float, fw:Float, fh:Float}
	{
		if (xmlPath == null || !FileSystem.exists(xmlPath)) return null;
		try
		{
			return readSparrowIdleFrameMetricsFromText(File.getContent(xmlPath), idlePrefix);
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function readSparrowIdleFrameMetricsFromText(raw:String, idlePrefix:String):{subW:Float, subH:Float, fx:Float, fy:Float, fw:Float, fh:Float}
	{
		if (raw == null || raw.length == 0) return null;
		try
		{
			var subRe = ~/<SubTexture\b([^>]+?)\/?\s*>/gi;
			var attrRe = ~/([A-Za-z0-9_]+)\s*=\s*["']([^"']*)["']/g;
			var wantPref:String = (idlePrefix != null) ? idlePrefix.trim().toLowerCase() : '';
			var firstMatch:{subW:Float, subH:Float, fx:Float, fy:Float, fw:Float, fh:Float} = null;
			var pos = 0;
			var scanned = 0;
			while (scanned < 600 && subRe.matchSub(raw, pos))
			{
				scanned++;
				var attrsStr:String = subRe.matched(1);
				var mp = subRe.matchedPos();
				pos = mp.pos + mp.len;

				var nameVal = '';
				var subW = 0.0;
				var subH = 0.0;
				var fx = 0.0;
				var fy = 0.0;
				var fw = 0.0;
				var fh = 0.0;
				var rotated = false;
				var ap = 0;
				while (attrRe.matchSub(attrsStr, ap))
				{
					var k = attrRe.matched(1);
					var v = attrRe.matched(2);
					var amp = attrRe.matchedPos();
					ap = amp.pos + amp.len;
					switch (k)
					{
						case 'name': nameVal = v;
						case 'width': var n = Std.parseFloat(v); if (!Math.isNaN(n)) subW = n;
						case 'height': var n = Std.parseFloat(v); if (!Math.isNaN(n)) subH = n;
						case 'frameX': var n = Std.parseFloat(v); if (!Math.isNaN(n)) fx = n;
						case 'frameY': var n = Std.parseFloat(v); if (!Math.isNaN(n)) fy = n;
						case 'frameWidth': var n = Std.parseFloat(v); if (!Math.isNaN(n)) fw = n;
						case 'frameHeight': var n = Std.parseFloat(v); if (!Math.isNaN(n)) fh = n;
						case 'rotated': rotated = (v != null && v.trim().toLowerCase() == 'true');
						default:
					}
				}
				if (subW <= 2.0 || subH <= 2.0) continue;
				if (rotated)
				{
					var tmpDim:Float = subW;
					subW = subH;
					subH = tmpDim;
				}
				if (fw <= 0.0) fw = subW;
				if (fh <= 0.0) fh = subH;
				var entry = {subW: subW, subH: subH, fx: fx, fy: fy, fw: fw, fh: fh};
				if (firstMatch == null) firstMatch = entry;
				if (wantPref.length > 0 && nameVal.toLowerCase().startsWith(wantPref))
					return entry;
			}
			return firstMatch;
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function computeNativeCharWorldFeet(
		modRoot:String,
		packRoot:String,
		charId:String,
		isPlayer:Bool,
		isCodename:Bool,
		originX:Float,
		originY:Float,
		stageScale:Float = 1.0
	):{feetX:Float, feetY:Float, visH:Float}
	{
		var defW:Float = isPlayer ? 406.0 : 429.0;
		var defH:Float = isPlayer ? 412.0 : 767.0;
		var defPosY:Float = isPlayer ? 350.0 : 0.0;
		var fallback = {
			feetX: originX + defW * 0.5 * stageScale,
			feetY: originY + defPosY + defH * stageScale,
			visH: defH * stageScale
		};
		if (charId == null || charId.trim().length == 0) return fallback;
		var cleanId = charId.trim();

		var searchRoots:Array<String> = [];
		if (packRoot != null && packRoot.length > 0 && FileSystem.exists(packRoot)) searchRoots.push(packRoot);
		if (modRoot != null && modRoot.length > 0 && FileSystem.exists(modRoot) && !searchRoots.contains(modRoot)) searchRoots.push(modRoot);
		if (isCodename && modRoot != null && FileSystem.exists('$modRoot/content'))
		{
			try
			{
				for (sub in FileSystem.readDirectory('$modRoot/content'))
				{
					var pk = '$modRoot/content/$sub';
					if (FileSystem.isDirectory(pk) && !searchRoots.contains(pk)) searchRoots.push(pk);
				}
			}
			catch (_:Dynamic) {}
		}
		if (FileSystem.exists('assets/shared')) searchRoots.push('assets/shared');
		if (FileSystem.exists('assets/base_game/shared')) searchRoots.push('assets/base_game/shared');
		if (FileSystem.exists('assets/full_game/shared')) searchRoots.push('assets/full_game/shared');
		if (FileSystem.exists('assets/week6')) searchRoots.push('assets/week6');
		if (FileSystem.exists('assets/full_game/week6')) searchRoots.push('assets/full_game/week6');
		if (FileSystem.exists('assets/week5')) searchRoots.push('assets/week5');
		if (FileSystem.exists('assets/week4')) searchRoots.push('assets/week4');
		if (isCodename && FileSystem.exists('assets/codename')) searchRoots.push('assets/codename');

		if (isCodename)
		{
			var charXmlPath:String = null;
			for (sr in searchRoots)
			{
				var p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'data/characters/$cleanId.xml');
				if (p != null) { charXmlPath = p; break; }
			}
			if (charXmlPath == null) return fallback;
			try
			{
				var doc = Xml.parse(backend.CoolUtil.stripBom(File.getContent(charXmlPath)));
				var root = doc.firstElement();
				if (root == null) return fallback;
				var gx:Float = root.exists('x') ? Std.parseFloat(root.get('x')) : 0.0;
				var gy:Float = root.exists('y') ? Std.parseFloat(root.get('y')) : 0.0;
				if (Math.isNaN(gx)) gx = 0.0;
				if (Math.isNaN(gy)) gy = 0.0;
				var cScale:Float = root.exists('scale') ? Std.parseFloat(root.get('scale')) : 1.0;
				if (Math.isNaN(cScale) || cScale <= 0.05) cScale = 1.0;
				var cIsPlayer = root.exists('isPlayer') && root.get('isPlayer').toLowerCase() == 'true';
				var cFlipX = root.exists('flipX') && root.get('flipX').toLowerCase() == 'true';
				var sprName:String = root.exists('sprite') && root.get('sprite').trim().length > 0 ? root.get('sprite').trim() : cleanId;
				var idlePref = '';
				var idleAnimOffX = 0.0;
				var idleAnimOffY = 0.0;
				for (an in root.elementsNamed('anim'))
				{
					var nm = an.exists('name') ? an.get('name').toLowerCase() : '';
					if (nm == 'idle' || nm == 'danceleft')
					{
						if (an.exists('anim')) idlePref = an.get('anim');
						if (an.exists('x')) { var vx = Std.parseFloat(an.get('x')); if (!Math.isNaN(vx)) idleAnimOffX = vx; }
						if (an.exists('y')) { var vy = Std.parseFloat(an.get('y')); if (!Math.isNaN(vy)) idleAnimOffY = vy; }
						break;
					}
				}
				var sparrowPath:String = null;
				for (sr in searchRoots)
				{
					var sp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/characters/$sprName.xml');
					if (sp != null) { sparrowPath = sp; break; }
				}
				var m = readSparrowIdleFrameMetrics(sparrowPath, idlePref);
				if (m == null)
				{
					for (sr in searchRoots)
					{
						var jp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/characters/$sprName.json');
						if (jp != null) { m = readTexturePackerIdleFrameMetrics(jp, idlePref); if (m != null) break; }
					}
				}
				var fallbackDivCne:Float = (m == null && cScale >= 2.0) ? cScale : 1.0;
				var fw:Float = (m != null) ? m.fw : (defW / fallbackDivCne);
				var fh:Float = (m != null) ? m.fh : (280.0 / fallbackDivCne);
				var subW:Float = (m != null) ? m.subW : fw;
				var subH:Float = (m != null) ? m.subH : fh;
				var fx:Float = (m != null) ? m.fx : 0.0;
				var fy:Float = (m != null) ? m.fy : 0.0;
				var totScale:Float = cScale * stageScale;
				var u0:Float = -fx;
				var u1:Float = -fx + subW;
				var effFlip = (cFlipX != (isPlayer != cIsPlayer));
				if (effFlip && fw > 0)
				{
					var n0 = fw - u1;
					var n1 = fw - u0;
					u0 = n0;
					u1 = n1;
				}
				var v1:Float = -fy + subH;
				// exact Codename Character.hx + FunkinSprite.drawComplex math
				var usesBottomCenterOffset = false;
				for (sr in searchRoots)
				{
					var songsDir = '$sr/songs';
					if (!FileSystem.exists(songsDir) || !FileSystem.isDirectory(songsDir)) continue;
					try
					{
						for (sf in FileSystem.readDirectory(songsDir))
						{
							var sfl = sf.toLowerCase();
							if (!sfl.endsWith('.hx') && !sfl.endsWith('.hxc')) continue;
							var txt = File.getContent('$songsDir/$sf');
							if (txt != null && txt.indexOf('globalOffset.x') >= 0 && txt.indexOf('frameWidth') >= 0
								&& txt.indexOf('globalOffset.y') >= 0 && txt.indexOf('frameHeight') >= 0)
							{
								usesBottomCenterOffset = true;
								break;
							}
						}
					}
					catch (_:Dynamic) {}
					if (usesBottomCenterOffset) break;
				}
				var adjGx:Float = usesBottomCenterOffset ? (gx - (fw * totScale) * 0.5) : gx;
				var adjGy:Float = usesBottomCenterOffset ? (gy - (fh * totScale)) : gy;
				var effOffX:Float = (isPlayer != cIsPlayer) ? adjGx : -adjGx;
				var animFrameShiftX:Float = (isPlayer != cIsPlayer) ? idleAnimOffX : -idleAnimOffX;
				var feetX = originX - effOffX + fw * 0.5 + ((((u0 + u1) * 0.5) - fw * 0.5) + animFrameShiftX) * totScale;
				var feetY = originY + adjGy + fh * 0.5 + ((v1 - fh * 0.5) - idleAnimOffY) * totScale;
				return {feetX: feetX, feetY: feetY, visH: Math.max(40.0, subH * totScale)};
			}
			catch (_:Dynamic) {}
			return fallback;
		}
		else
		{
			var charJsonPath:String = null;
			for (sr in searchRoots)
			{
				var p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'characters/$cleanId.json');
				if (p != null) { charJsonPath = p; break; }
			}
			if (charJsonPath == null) return fallback;
			try
			{
				var cj:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(charJsonPath)));
				if (cj == null) return fallback;
				var px = 0.0;
				var py = 0.0;
				if (Std.isOfType(cj.position, Array))
				{
					var pa:Array<Dynamic> = cast cj.position;
					if (pa.length >= 2)
					{
						var vx = Std.parseFloat(Std.string(pa[0]));
						var vy = Std.parseFloat(Std.string(pa[1]));
						if (!Math.isNaN(vx)) px = vx;
						if (!Math.isNaN(vy)) py = vy;
					}
				}
				var cScale:Float = (cj.scale != null) ? Std.parseFloat(Std.string(cj.scale)) : 1.0;
				if (Math.isNaN(cScale) || cScale <= 0.05) cScale = 1.0;
				var jsonFlipX = (cj.flip_x == true);
				var imgField:String = (cj.image != null) ? Std.string(cj.image).split(',')[0].trim().replace('\\', '/') : '';
				while (imgField.startsWith('/')) imgField = imgField.substr(1);
				if (imgField.toLowerCase().startsWith('images/')) imgField = imgField.substr(7);

				var idlePref = '';
				var ax = 0.0;
				var ay = 0.0;
				if (Std.isOfType(cj.animations, Array))
				{
					for (a in (cast cj.animations : Array<Dynamic>))
					{
						if (a == null || a.anim == null) continue;
						var an:String = Std.string(a.anim).toLowerCase();
						if (an == 'idle' || an == 'danceleft')
						{
							if (a.name != null) idlePref = Std.string(a.name);
							if (Std.isOfType(a.offsets, Array))
							{
								var oa:Array<Dynamic> = cast a.offsets;
								if (oa.length >= 2)
								{
									var vx = Std.parseFloat(Std.string(oa[0]));
									var vy = Std.parseFloat(Std.string(oa[1]));
									if (!Math.isNaN(vx)) ax = vx;
									if (!Math.isNaN(vy)) ay = vy;
								}
							}
							break;
						}
					}
				}
				var sparrowPath:String = null;
				if (imgField.length > 0)
				{
					for (sr in searchRoots)
					{
						var sp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$imgField.xml');
						if (sp != null) { sparrowPath = sp; break; }
					}
				}
				var m = readSparrowIdleFrameMetrics(sparrowPath, idlePref);
				if (m == null && imgField.length > 0)
				{
					for (sr in searchRoots)
					{
						var jp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$imgField.json');
						if (jp != null) { m = readTexturePackerIdleFrameMetrics(jp, idlePref); if (m != null) break; }
					}
				}
				if (m == null && imgField.length > 0)
				{
					// Android APK embeds base assets inside OpenFL instead of loose disk folders
					for (assetCand in [
						'assets/shared/images/$imgField.xml',
						'assets/base_game/shared/images/$imgField.xml',
						'assets/week6/images/$imgField.xml',
						'assets/week6/images/weeb/$imgField.xml',
						'images/$imgField.xml'
					])
					{
						try
						{
							if (openfl.utils.Assets.exists(assetCand))
							{
								m = readSparrowIdleFrameMetricsFromText(openfl.utils.Assets.getText(assetCand), idlePref);
								if (m != null) break;
							}
						}
						catch (_:Dynamic) {}
					}
				}
				if (m == null && imgField.length > 0)
				{
					// Pure-JSON Adobe Animate Atlas idle frame bounds (avoids 406x412 fallback sinking platforms for atlas chars like bf-wiikz)
					var animJsonPath:String = null;
					var smJsonPath:String = null;
					for (sr in searchRoots)
					{
						if (animJsonPath == null) animJsonPath = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$imgField/Animation.json');
						if (smJsonPath == null) smJsonPath = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$imgField/spritemap1.json');
						if (smJsonPath == null) smJsonPath = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$imgField/spritemap.json');
						if (animJsonPath != null && smJsonPath != null) break;
					}
					if (animJsonPath != null && smJsonPath != null && FileSystem.exists(animJsonPath) && FileSystem.exists(smJsonPath))
					{
						try
						{
							var smObj:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(smJsonPath)));
							var anObj:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(animJsonPath)));
							var spLut:Map<String, {w:Float, h:Float}> = new Map();
							if (smObj != null && smObj.ATLAS != null && Std.isOfType(smObj.ATLAS.SPRITES, Array))
							{
								for (se in (cast smObj.ATLAS.SPRITES : Array<Dynamic>))
								{
									if (se == null || se.SPRITE == null || se.SPRITE.name == null) continue;
									var spw:Float = (se.SPRITE.w != null) ? Std.parseFloat(Std.string(se.SPRITE.w)) : 0.0;
									var sph:Float = (se.SPRITE.h != null) ? Std.parseFloat(Std.string(se.SPRITE.h)) : 0.0;
									if (!Math.isNaN(spw) && !Math.isNaN(sph))
										spLut.set(Std.string(se.SPRITE.name), {w: spw, h: sph});
								}
							}
							var symLut:Map<String, Dynamic> = new Map();
							if (anObj != null && anObj.SD != null && Std.isOfType(anObj.SD.S, Array))
							{
								for (sd in (cast anObj.SD.S : Array<Dynamic>))
									if (sd != null && sd.SN != null && sd.TL != null)
										symLut.set(Std.string(sd.SN), sd.TL);
							}
							var rootTl:Dynamic = (anObj != null && anObj.AN != null) ? anObj.AN.TL : null;
							if (rootTl != null && Std.isOfType(rootTl.L, Array))
							{
								var targetF:Int = 0;
								var foundIdleF:Bool = false;
								var prefLow:String = (idlePref != null) ? idlePref.toLowerCase() : '';
								if (prefLow.length > 0)
								{
									for (layer in (cast rootTl.L : Array<Dynamic>))
									{
										if (layer == null || !Std.isOfType(layer.FR, Array)) continue;
										for (fr in (cast layer.FR : Array<Dynamic>))
										{
											if (fr != null && fr.N != null && Std.string(fr.N).toLowerCase().startsWith(prefLow))
											{
												var fi:Null<Int> = Std.parseInt(Std.string(fr.I));
												if (fi != null) { targetF = fi; foundIdleF = true; break; }
											}
										}
										if (foundIdleF) break;
									}
								}
								var bMinX:Float = 1e12;
								var bMinY:Float = 1e12;
								var bMaxX:Float = -1e12;
								var bMaxY:Float = -1e12;
								var bFound:Bool = false;
								function walkTl(tl:Dynamic, ff:Int, a:Float, b:Float, c:Float, d:Float, tx:Float, ty:Float, depth:Int):Void
								{
									if (tl == null || depth > 10 || !Std.isOfType(tl.L, Array)) return;
									for (ly in (cast tl.L : Array<Dynamic>))
									{
										if (ly == null || !Std.isOfType(ly.FR, Array)) continue;
										for (fr in (cast ly.FR : Array<Dynamic>))
										{
											if (fr == null) continue;
											var fiRaw:Null<Int> = (fr.I != null) ? Std.parseInt(Std.string(fr.I)) : null;
											var duRaw:Null<Int> = (fr.DU != null) ? Std.parseInt(Std.string(fr.DU)) : null;
											var fi:Int = (fiRaw != null) ? fiRaw : 0;
											var du:Int = (duRaw != null) ? duRaw : 1;
											if (ff < fi || ff >= fi + du || !Std.isOfType(fr.E, Array)) continue;
											for (el in (cast fr.E : Array<Dynamic>))
											{
												if (el == null) continue;
												if (el.ASI != null)
												{
													var sp = spLut.get(Std.string(el.ASI.N));
													if (sp == null) continue;
													var mat:Array<Dynamic> = Std.isOfType(el.ASI.M3D, Array) ? cast el.ASI.M3D : null;
													var m0:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[0])) : 1.0;
													var m1:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[1])) : 0.0;
													var m4:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[4])) : 0.0;
													var m5:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[5])) : 1.0;
													var m12:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[12])) : 0.0;
													var m13:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[13])) : 0.0;
													var na = a * m0 + c * m1; var nb = b * m0 + d * m1;
													var nc = a * m4 + c * m5; var nd = b * m4 + d * m5;
													var ntx = a * m12 + c * m13 + tx; var nty = b * m12 + d * m13 + ty;
													for (cx in [0.0, sp.w])
													{
														for (cy in [0.0, sp.h])
														{
															var wx = na * cx + nc * cy + ntx;
															var wy = nb * cx + nd * cy + nty;
															if (!bFound) { bFound = true; bMinX = bMaxX = wx; bMinY = bMaxY = wy; }
															else { if (wx < bMinX) bMinX = wx; if (wx > bMaxX) bMaxX = wx; if (wy < bMinY) bMinY = wy; if (wy > bMaxY) bMaxY = wy; }
														}
													}
												}
												else if (el.SI != null && el.SI.SN != null)
												{
													var subTl = symLut.get(Std.string(el.SI.SN));
													if (subTl == null) continue;
													var mat:Array<Dynamic> = Std.isOfType(el.SI.M3D, Array) ? cast el.SI.M3D : null;
													var m0:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[0])) : 1.0;
													var m1:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[1])) : 0.0;
													var m4:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[4])) : 0.0;
													var m5:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[5])) : 1.0;
													var m12:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[12])) : 0.0;
													var m13:Float = (mat != null && mat.length >= 14) ? Std.parseFloat(Std.string(mat[13])) : 0.0;
													var subFfRaw:Null<Int> = (el.SI.FF != null) ? Std.parseInt(Std.string(el.SI.FF)) : null;
													var subFf:Int = (subFfRaw != null) ? subFfRaw : 0;
													walkTl(subTl, subFf, a * m0 + c * m1, b * m0 + d * m1, a * m4 + c * m5, b * m4 + d * m5, a * m12 + c * m13 + tx, b * m12 + d * m13 + ty, depth + 1);
												}
											}
										}
									}
								}
								walkTl(rootTl, targetF, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0);
								if (bFound && (bMaxY - bMinY) > 10.0 && (bMaxX - bMinX) > 10.0)
								{
									var totScaleA:Float = cScale * stageScale;
									var aLeft:Float = -ax + bMinX * totScaleA;
									var aRight:Float = -ax + bMaxX * totScaleA;
									var aTop:Float = -ay + bMinY * totScaleA;
									var aBot:Float = -ay + bMaxY * totScaleA;
									return {feetX: (originX + px) + (aLeft + aRight) * 0.5, feetY: (originY + py) + aBot, visH: Math.max(40.0, Math.abs(aBot - aTop))};
								}
							}
						}
						catch (_:Dynamic) {}
					}
				}
				// never inflate unscaled fallback pixel height (412px) by pixel-art scale: 6 (> 2472px)
				// which otherwise pushes stage floor way down and zooms the lobby camera out to 0.24x
				var fallbackDiv:Float = (m == null && cScale >= 2.0) ? cScale : 1.0;
				var fw:Float = (m != null) ? m.fw : (defW / fallbackDiv);
				var fh:Float = (m != null) ? m.fh : ((isPlayer ? 412.0 : 480.0) / fallbackDiv);
				var subW:Float = (m != null) ? m.subW : fw;
				var subH:Float = (m != null) ? m.subH : fh;
				var fx:Float = (m != null) ? m.fx : 0.0;
				var fy:Float = (m != null) ? m.fy : 0.0;
				var totScale:Float = cScale * stageScale;
				var u0:Float = -fx;
				var u1:Float = -fx + subW;
				var effFlip = (jsonFlipX != isPlayer);
				if (effFlip && fw > 0)
				{
					var n0 = fw - u1;
					var n1 = fw - u0;
					u0 = n0;
					u1 = n1;
				}
				var v0:Float = -fy;
				var v1:Float = -fy + subH;
				var ox = fw * 0.5;
				var oy = fh * 0.5;
				var left:Float = -ax + ox + (u0 - ox) * totScale;
				var right:Float = -ax + ox + (u1 - ox) * totScale;
				var top:Float = -ay + oy + (v0 - oy) * totScale;
				var bottom:Float = -ay + oy + (v1 - oy) * totScale;
				var feetX = (originX + px) + (left + right) * 0.5;
				var feetY:Float = (originY + py) + bottom;
				return {feetX: feetX, feetY: feetY, visH: Math.max(40.0, Math.abs(bottom - top))};
			}
			catch (_:Dynamic) {}
			return fallback;
		}
	}
	#end

	#if (sys && HSCRIPT_ALLOWED)
	public static function extractHxcStageProps(hxcPath:String, ?stageId:String = '', ?songName:String = '', ?modRoot:String = '', ?hxcMeta:Dynamic = null):Array<Dynamic>
	{
		if (hxcPath == null || !FileSystem.exists(hxcPath)) return null;
		try
		{
			var raw = File.getContent(hxcPath);
			if (raw == null || raw.trim().length == 0) return null;
			if (raw.charCodeAt(0) == 0xFEFF) raw = raw.substr(1);

			var cleaned = ~/^\s*(?:package|import)\s+[^;\r\n]+;/gm.replace(raw, '');
			var clsRe = ~/\bclass\s+[A-Za-z0-9_]+(?:\s+extends\s+[A-Za-z0-9_.]+)?\s*\{/;
			if (clsRe.match(cleaned))
			{
				var mp = clsRe.matchedPos();
				var before = cleaned.substr(0, mp.pos);
				var after = cleaned.substr(mp.pos + mp.len);
				var lastBrace = after.lastIndexOf('}');
				if (lastBrace >= 0)
					after = after.substr(0, lastBrace) + after.substr(lastBrace + 1);
				cleaned = before + after;
			}
			cleaned = ~/\b(?:override|public|private|static|inline)\s+(?=(?:var|final|function)\b)/g.replace(cleaned, '');
			cleaned = ~/\bfunction\s+new\s*\(/g.replace(cleaned, 'function __stageCtorUnused(');
			cleaned = ~/\bsuper\s*\.[A-Za-z0-9_]+\s*\([^)]*\)\s*;?/g.replace(cleaned, '');
			cleaned = ~/\bsuper\s*\([^)]*\)\s*;?/g.replace(cleaned, '');

			var parser = new PreviewHScriptParser();
			parser.allowTypes = true;
			parser.allowMetadata = true;
			var ast = parser.parseString(cleaned);

			var interp = new PreviewHScriptInterp();
			var added:Array<PreviewStageMockSprite> = [];
			var seen:Array<PreviewStageMockSprite> = [];
			inline function pushSpr(obj:Dynamic)
			{
				if (Std.isOfType(obj, PreviewStageMockSprite))
				{
					var s:PreviewStageMockSprite = cast obj;
					if (!seen.contains(s)) { seen.push(s); added.push(s); }
				}
			}

			var mockHudCam:Dynamic = { zoom: 1.0, alpha: 1.0, filtersEnabled: false, setFilters: function(?_:Dynamic) {}, __isMockHudCam: true };
			var mockGameCam:Dynamic = { zoom: 1.0, alpha: 1.0, filtersEnabled: false, setFilters: function(?_:Dynamic) {} };
			var mkMockChar = function(cid:String, cx:Float, cy:Float, cw:Float, ch:Float):Dynamic {
				var mc:Dynamic = {
					x: cx, y: cy, width: cw, height: ch, alpha: 1.0, visible: true, color: 0xFFFFFFFF, shader: null,
					globalOffsets: [0.0, 0.0],
					characterId: cid != null ? cid : '',
					curCharacter: cid != null ? cid : '',
					scale: { x: 1.0, y: 1.0, set: function(?sx:Float, ?sy:Float) {} },
					scrollFactor: { x: 1.0, y: 1.0, set: function(?sx:Float, ?sy:Float) {} },
					getCameraPosition: null,
					setPosition: null
				};
				mc.getCameraPosition = function() return { x: mc.x + mc.width * 0.5, y: mc.y + mc.height * 0.5 };
				mc.setPosition = function(nx:Float, ny:Float) { mc.x = nx; mc.y = ny; };
				return mc;
			};
			var initBfX:Float = (hxcMeta != null && hxcMeta.bfX != null) ? hxcMeta.bfX : 770.0;
			var initBfY:Float = (hxcMeta != null && hxcMeta.bfY != null) ? hxcMeta.bfY : 450.0;
			var initDadX:Float = (hxcMeta != null && hxcMeta.dadX != null) ? hxcMeta.dadX : 100.0;
			var initDadY:Float = (hxcMeta != null && hxcMeta.dadY != null) ? hxcMeta.dadY : 100.0;
			var initBfW:Float = (hxcMeta != null && hxcMeta.bfW != null) ? hxcMeta.bfW : 412.0;
			var initBfH:Float = (hxcMeta != null && hxcMeta.bfH != null) ? hxcMeta.bfH : 412.0;
			var initDadW:Float = (hxcMeta != null && hxcMeta.dadW != null) ? hxcMeta.dadW : 400.0;
			var initDadH:Float = (hxcMeta != null && hxcMeta.dadH != null) ? hxcMeta.dadH : 460.0;
			var mockBf:Dynamic = mkMockChar(hxcMeta != null ? hxcMeta.bfChar : 'bf', initBfX, initBfY, initBfW, initBfH);
			var mockDad:Dynamic = mkMockChar(hxcMeta != null ? hxcMeta.dadChar : 'dad', initDadX, initDadY, initDadW, initDadH);
			var mockGf:Dynamic = mkMockChar('gf', 400.0, 100.0, 400.0, 400.0);
			var mkMockGroup = function():Dynamic return {
				x: 0.0, y: 0.0,
				scrollFactor: { x: 1.0, y: 1.0, set: function(?sx:Float, ?sy:Float) {} },
				members: ([] : Array<Dynamic>)
			};
			var mockGfGroup:Dynamic = mkMockGroup();
			var mockDadGroup:Dynamic = mkMockGroup();
			var mockBfGroup:Dynamic = mkMockGroup();
			var mockUiGroup:Dynamic = mkMockGroup();
			var mockNoteGroup:Dynamic = mkMockGroup();
			var mockMembers:Array<Dynamic> = [mockGfGroup, mockDadGroup, mockBfGroup, mockUiGroup, mockNoteGroup];
			var usedLayeredInsert = false;
			var addFn = function(obj:Dynamic) {
				if (obj != null && !mockMembers.contains(obj)) mockMembers.push(obj);
				pushSpr(obj);
			};
			var insertFn = function(pos:Dynamic, obj:Dynamic) {
				usedLayeredInsert = true;
				if (obj != null)
				{
					mockMembers.remove(obj);
					var idx:Int = (pos != null && (Std.isOfType(pos, Int) || Std.isOfType(pos, Float))) ? Std.int(pos) : mockMembers.length;
					if (idx < 0) idx = 0;
					if (idx >= mockMembers.length) mockMembers.push(obj);
					else mockMembers.insert(idx, obj);
				}
				if (Std.isOfType(obj, PreviewStageMockSprite) && pos != null && (Std.isOfType(pos, Int) || Std.isOfType(pos, Float)))
				{
					var s:PreviewStageMockSprite = cast obj;
					if (s.zIndex == 0) s.zIndex = Std.int(pos);
				}
				pushSpr(obj);
			};
			var remFn = function(obj:Dynamic, ?_:Dynamic) {
				if (obj != null) mockMembers.remove(obj);
				if (Std.isOfType(obj, PreviewStageMockSprite)) added.remove(cast obj);
			};
			var addBehindAnchor = function(anchor:Dynamic, obj:Dynamic) {
				var idx = mockMembers.indexOf(anchor);
				if (idx >= 0) insertFn(idx, obj);
				else addFn(obj);
			};
			var refreshFn = function() {};
			var mockStage:Dynamic = {
				add: addFn, insert: insertFn, remove: remFn, refresh: refreshFn,
				getBoyfriend: function() return mockBf,
				getDad: function() return mockDad,
				getGirlfriend: function() return mockGf
			};
			interp.variables.set('getBoyfriend', mockStage.getBoyfriend);
			interp.variables.set('getDad', mockStage.getDad);
			interp.variables.set('getGirlfriend', mockStage.getGirlfriend);
			interp.variables.set('BfExists', function() return true);
			interp.variables.set('DadExists', function() return true);
			interp.variables.set('GfExists', function() return false);
			var mockHealthBg = new PreviewStageMockSprite();
			var mockSongObj:Dynamic = {
				song: songName != null ? songName : '',
				stage: stageId != null ? stageId : '',
				player1: (hxcMeta != null && hxcMeta.bfChar != null) ? hxcMeta.bfChar : 'bf',
				player2: (hxcMeta != null && hxcMeta.dadChar != null) ? hxcMeta.dadChar : 'dad',
				notes: ([] : Array<Dynamic>)
			};
			var mockPlayState:Dynamic = {
				currentStage: mockStage,
				currentChart: { songName: songName != null ? songName : '', stage: stageId != null ? stageId : '' },
				healthBarBG: mockHealthBg,
				healthBar: { barWidth: 593, barHeight: 11, y: 644, updateFilledBar: function() {} },
				camHUD: mockHudCam,
				camGame: mockGameCam,
				members: mockMembers,
				gfGroup: mockGfGroup,
				dadGroup: mockDadGroup,
				boyfriendGroup: mockBfGroup,
				uiGroup: mockUiGroup,
				noteGroup: mockNoteGroup,
				boyfriend: mockBf,
				dad: mockDad,
				gf: mockGf,
				skipCountdown: false,
				defaultCamZoom: 0.9,
				cameraSpeed: 1.0,
				camZoomingMult: 1.0,
				isCameraOnForcedPos: false,
				unspawnNotes: ([] : Array<Dynamic>),
				add: addFn, insert: insertFn, remove: remFn, refresh: refreshFn,
				addBehindGF: function(obj:Dynamic) addBehindAnchor(mockGfGroup, obj),
				addBehindDad: function(obj:Dynamic) addBehindAnchor(mockDadGroup, obj),
				addBehindBF: function(obj:Dynamic) addBehindAnchor(mockBfGroup, obj),
				addCharacterToList: function(?a:Dynamic, ?b:Dynamic) {},
				createRuntimeShader: function(?a:Dynamic) return null,
				startVideo: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic) return null
			};
			var readPngDims = function(imgKey:String):{w:Int, h:Int} {
				if (modRoot == null || modRoot.length == 0 || imgKey == null || imgKey.length == 0) return null;
				var cleanKey = backend.VSliceModCompat.stripLibraryPrefix(imgKey).trim();
				if (cleanKey.length == 0) return null;
				for (base in [modRoot, '$modRoot/shared'])
				{
					var p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(base, 'images/$cleanKey.png');
					if (p == null) continue;
					try
					{
						var f = sys.io.File.read(p, true);
						var hdr = haxe.io.Bytes.alloc(24);
						var got = f.readBytes(hdr, 0, 24);
						f.close();
						if (got >= 24 && hdr.get(0) == 0x89 && hdr.get(1) == 0x50 && hdr.get(2) == 0x4E && hdr.get(3) == 0x47)
						{
							var pw = (hdr.get(16) << 24) | (hdr.get(17) << 16) | (hdr.get(18) << 8) | hdr.get(19);
							var ph = (hdr.get(20) << 24) | (hdr.get(21) << 16) | (hdr.get(22) << 8) | hdr.get(23);
							if (pw > 0 && ph > 0) return { w: pw, h: ph };
						}
					}
					catch (_:Dynamic) {}
				}
				return null;
			};

			interp.variables.set('FlxSprite', PreviewStageMockSprite);
			interp.variables.set('FunkinSprite', PreviewStageMockSprite);
			interp.variables.set('FlxBackdrop', PreviewStageMockBackdrop);
			interp.variables.set('Character', PreviewStageMockChar);
			interp.variables.set('FlxTimer', PreviewStageMockDummy);
			interp.variables.set('ShaderFilter', PreviewStageMockDummy);
			interp.variables.set('FlxAxes', { X: 1, Y: 16, XY: 17 });
			interp.variables.set('FlxText', PreviewStageMockSprite);
			interp.variables.set('ClientPrefs', {
				data: {
					lowQuality: false,
					antialiasing: true,
					shaders: false,
					downScroll: false,
					middleScroll: false
				}
			});
			interp.variables.set('FlxTextBorderStyle', { NONE: 0, SHADOW: 1, OUTLINE: 2, OUTLINE_FAST: 3 });
			interp.variables.set('FunkinMemory', { cacheTexture: function(?_:Dynamic) {}, cacheSound: function(?_:Dynamic) {}, clearCache: function() {} });
			interp.variables.set('CharacterDataParser', { fetchCharacter: function(?_:Dynamic) return null, fetchCharacterData: function(?_:Dynamic) return null });
			interp.variables.set('CharacterType', { BF: 0, DAD: 1, GF: 2, OTHER: 3 });
			interp.variables.set('FullScreenScaleMode', { wideScale: { x: 1.0, y: 1.0 }, fixedScale: { x: 1.0, y: 1.0 } });
			interp.variables.set('Save', { instance: { modOptions: new haxe.ds.StringMap<Dynamic>() } });
			interp.variables.set('ControlsHandler', { usingExternalInputDevice: false });
			interp.variables.set('StageRegistry', { instance: { fetchEntry: function(?_:Dynamic) return mockStage } });
			interp.variables.set('Paths', {
				image: function(k:Dynamic, ?_:Dynamic):Dynamic {
					var ks = k != null ? Std.string(k) : '';
					var d = readPngDims(ks);
					return d != null ? ({ __isMockImg: true, key: ks, w: d.w, h: d.h } : Dynamic) : ks;
				},
				file: function(k:Dynamic, ?_:Dynamic):String return k != null ? Std.string(k) : '',
				font: function(k:Dynamic):String return k != null ? Std.string(k) : '',
				sound: function(k:Dynamic, ?_:Dynamic):String return k != null ? Std.string(k) : '',
				getSparrowAtlas: function(k:Dynamic, ?_:Dynamic):String return k != null ? Std.string(k) : '',
				formatToSongPath: function(k:Dynamic):String return backend.Paths.formatToSongPath(k != null ? Std.string(k) : '')
			});
			interp.variables.set('Assets', {
				exists: function(?k:Dynamic, ?_:Dynamic):Bool return k != null && Std.string(k).trim().length > 0
			});
			interp.variables.set('StringMap', haxe.ds.StringMap);
			interp.variables.set('PlayState', { instance: mockPlayState, SONG: mockSongObj });
			interp.variables.set('game', mockPlayState);
			interp.variables.set('songName', songName != null ? songName : '');
			interp.variables.set('curStage', stageId != null ? stageId : '');
			interp.variables.set('Conductor', { instance: { currentStep: 0, currentBeat: 0, songPosition: 0.0 }, stepCrochet: 150.0, crochet: 600.0 });
			interp.variables.set('Preferences', { downscroll: false, controlsScheme: 'Arrows' });
			interp.variables.set('FlxMath', flixel.math.FlxMath);
			interp.variables.set('add', addFn);
			interp.variables.set('insert', insertFn);
			interp.variables.set('remove', remFn);
			interp.variables.set('refresh', refreshFn);
			interp.variables.set('addBehindGF', mockPlayState.addBehindGF);
			interp.variables.set('addBehindDad', mockPlayState.addBehindDad);
			interp.variables.set('addBehindBF', mockPlayState.addBehindBF);
			interp.variables.set('camFollow', {
				x: 0.0, y: 0.0,
				setPosition: function(?nx:Dynamic, ?ny:Dynamic) {},
				getPosition: function() return { x: 0.0, y: 0.0 }
			});
			interp.variables.set('dad', mockDad);
			interp.variables.set('boyfriend', mockBf);
			interp.variables.set('gf', mockGf);
			interp.variables.set('this', { add: addFn, remove: remFn, refresh: refreshFn });
			interp.variables.set('FlxG', {
				width: 1280, height: 720,
				onMobile: false,
				camera: { zoom: 1.0, focusOn: function(?_:Dynamic) {} },
				sound: { play: function(?_:Dynamic, ?__:Dynamic) return null, music: null },
				random: {
					bool: function(?_:Dynamic):Bool return false,
					int: function(a:Int, ?_:Int):Int return a,
					float: function(a:Float, ?_:Float):Float return a
				}
			});
			interp.variables.set('FlxTween', { tween: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic) return null, cancelTweensOf: function(?a:Dynamic, ?b:Dynamic) {} });
			interp.variables.set('FlxEase', flixel.tweens.FlxEase);
			interp.variables.set('FlxColor', { WHITE: 0xFFFFFFFF, BLACK: 0xFF000000, TRANSPARENT: 0x00000000, fromString: function(s:Dynamic):Int { var c = flixel.util.FlxColor.fromString(s != null ? Std.string(s) : ''); return c != null ? c : 0xFF000000; } });
			interp.variables.set('Std', Std);
			interp.variables.set('Math', Math);
			interp.variables.set('StringTools', StringTools);

			interp.execute(ast);
			var bs = interp.variables.get('buildStage');
			if (Reflect.isFunction(bs))
			{
				try { Reflect.callMethod(null, bs, []); } catch (_:Dynamic) {}
			}
			var onCr = interp.variables.get('onCreate');
			if (Reflect.isFunction(onCr))
			{
				try { Reflect.callMethod(null, onCr, [null]); } catch (_:Dynamic) { try { Reflect.callMethod(null, onCr, []); } catch (_2:Dynamic) {} }
			}
			var onCrPost = interp.variables.get('onCreatePost');
			if (Reflect.isFunction(onCrPost))
			{
				try { Reflect.callMethod(null, onCrPost, []); } catch (_:Dynamic) {}
			}
			else if (!Reflect.isFunction(bs))
			{
				var cr = interp.variables.get('create');
				if (Reflect.isFunction(cr))
					try { Reflect.callMethod(null, cr, []); } catch (_:Dynamic) {}
				var pcr = interp.variables.get('postCreate');
				if (Reflect.isFunction(pcr))
					try { Reflect.callMethod(null, pcr, []); } catch (_:Dynamic) {}
			}
			if (hxcMeta != null && ~/\bget(?:Boyfriend|Dad)\(\)\s*\.\s*(?:x|y|setPosition)\b/.match(raw))
			{
				var onSl = interp.variables.get('onSongLoaded');
				if (Reflect.isFunction(onSl))
				{
					try { Reflect.callMethod(null, onSl, [null]); } catch (_:Dynamic) { try { Reflect.callMethod(null, onSl, []); } catch (_2:Dynamic) {} }
					var nbx:Float = Std.parseFloat(Std.string(mockBf.x));
					var nby:Float = Std.parseFloat(Std.string(mockBf.y));
					var ndx:Float = Std.parseFloat(Std.string(mockDad.x));
					var ndy:Float = Std.parseFloat(Std.string(mockDad.y));
					if (!Math.isNaN(nbx) && !Math.isNaN(nby) && !Math.isNaN(ndx) && !Math.isNaN(ndy))
					{
						hxcMeta.bfX = nbx + initBfW * 0.5;
						hxcMeta.bfY = nby + initBfH;
						hxcMeta.dadX = ndx + initDadW * 0.5;
						hxcMeta.dadY = ndy + initDadH;
						hxcMeta.hasOverride = true;
					}
				}
			}

			var emitOrder:Array<PreviewStageMockSprite> = added.copy();
			var bfMarkerIdx:Int = mockMembers.indexOf(mockBfGroup);
			if (usedLayeredInsert && mockMembers.length > 0)
			{
				emitOrder.sort(function(a:PreviewStageMockSprite, b:PreviewStageMockSprite):Int {
					var ia = mockMembers.indexOf(a);
					var ib = mockMembers.indexOf(b);
					if (ia < 0) ia = 100000;
					if (ib < 0) ib = 100000;
					return ia - ib;
				});
			}
			var out:Array<Dynamic> = [];
			for (s in emitOrder)
			{
				if (s == null || !s.visible || s.alpha <= 0.01 || s.image == null || s.image.trim().length == 0) continue;
				if (s.cameras != null && s.cameras.contains(mockHudCam)) continue;
				var isFrontLayer:Bool = (usedLayeredInsert && bfMarkerIdx >= 0 && mockMembers.indexOf(s) > bfMarkerIdx);
				out.push({
					assetPath: s.image.trim(),
					image: s.image.trim(),
					position: [s.x, s.y],
					scale: [s.scale.x, s.scale.y],
					scroll: [s.scrollFactor.x, s.scrollFactor.y],
					alpha: s.alpha,
					flipX: s.flipX,
					flipY: s.flipY,
					antialiasing: s.antialiasing,
					zIndex: s.zIndex,
					front: isFrontLayer,
					gw: s.gw,
					gh: s.gh,
					animations: s.anims
				});
			}
			return out.length > 0 ? out : null;
		}
		catch (e:Dynamic)
		{
			trace('[OnlineRoomState] HXC stage preview extract fallback ($hxcPath): $e');
		}
		return null;
	}
	#end

	function tryBuildCustomSongStageAsync(r:OnlineRoomData, stageId:String, ?onFallback:Void->Void):Bool
	{
		#if sys
		var isBuiltinSserafim:Bool = (stageId != null && stageId.trim().toLowerCase() == 'sserafim');
		if (stageBgGroup == null || r == null || stageId == null || stageId.trim().length == 0 || (r.isBaseSong && !isBuiltinSserafim)) return false;
		var safeMod:String = OnlineModSync.sanitizeModFolder(r.modFolder);
		if (safeMod.length == 0 && !isBuiltinSserafim) return false;

		var roots:Array<String> = [];
		var wantOptStage = (r.streamOptimized == true);
		if (!r.isBaseSong && safeMod.length > 0)
		{
			if (OnlineManager.isSongProvider())
			{
				if (wantOptStage)
				{
					var hostOpt = OnlineModSync.getHostOptMirrorRoot(safeMod);
					if (hostOpt != null && hostOpt.length > 0 && FileSystem.exists(hostOpt))
						roots.push(hostOpt);
				}
				roots.push(OnlineModSync.resolveHostSourceRoot(safeMod));
			}
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
		}
		if (isBuiltinSserafim)
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets/sserafim');
			roots.push('assets/full_game/sserafim');
		}

		var foundRoot:String = null;
		var stageJsonPath:String = null;
		var stageLuaPath:String = null;
		var stageHxcPath:String = null;
		var stageXmlPath:String = null;
		var stageXmlPackRoot:String = null;
		var isVSliceJson = false;

		for (root in roots)
		{
			if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
			var pPsych:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'stages/$stageId.json');
			var pLua:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'stages/$stageId.lua');
			var pPsychHx:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'stages/$stageId.hx');
			var pVs:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/stages/$stageId.json');
			var pVsHxc:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/stages/$stageId.hxc');
			var pVsShared:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'shared/data/stages/$stageId.json');
			var pVsSharedHxc:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'shared/data/stages/$stageId.hxc');
			var pVsScriptHxc:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'scripts/stages/$stageId.hxc');
			var pCneXml:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/stages/$stageId.xml');
			var pCneHx:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/stages/$stageId.hx');
			if (pCneHx == null) pCneHx = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/stages/$stageId.hxc');
			if (pPsych != null || pLua != null || pPsychHx != null)
			{
				foundRoot = root;
				stageJsonPath = pPsych;
				stageLuaPath = pLua;
				stageHxcPath = pPsychHx;
				isVSliceJson = false;
				break;
			}
			if (pVs != null || pVsHxc != null)
			{
				foundRoot = root;
				stageJsonPath = pVs;
				stageHxcPath = (pVsHxc != null) ? pVsHxc : pVsScriptHxc;
				isVSliceJson = true;
				break;
			}
			if (FileSystem.exists(pVsShared) || FileSystem.exists(pVsSharedHxc))
			{
				foundRoot = root;
				if (FileSystem.exists(pVsShared)) stageJsonPath = pVsShared;
				if (FileSystem.exists(pVsSharedHxc)) stageHxcPath = pVsSharedHxc;
				isVSliceJson = true;
				break;
			}
			if (FileSystem.exists(pCneXml)) { foundRoot = root; stageXmlPath = pCneXml; stageHxcPath = pCneHx; stageXmlPackRoot = root; break; }
			// also scan Codename engine content/<pack>/data/stages/<stageId>.xml
			var cDir = '$root/content';
			if (FileSystem.exists(cDir) && FileSystem.isDirectory(cDir))
			{
				try
				{
					for (sub in FileSystem.readDirectory(cDir))
					{
						var pk = '$cDir/$sub';
						var cx = '$pk/data/stages/$stageId.xml';
						if (FileSystem.exists(cx))
						{
							foundRoot = root;
							stageXmlPath = cx;
							var chx = '$pk/data/stages/$stageId.hx';
							if (FileSystem.exists(chx)) stageHxcPath = chx;
							stageXmlPackRoot = pk;
							break;
						}
					}
				}
				catch (_:Dynamic) {}
				if (stageXmlPath != null) break;
			}
		}
		if (foundRoot == null) return false;

		var songChars = resolveSelectedSongChars(r);
		var rawOriginBfX = 770.0;
		var rawOriginBfY = 100.0;
		var rawOriginDadX = 100.0;
		var rawOriginDadY = 100.0;
		var rawOriginGfX = 400.0;
		var rawOriginGfY = 130.0;
		var bfCharScale = 1.0;
		var dadCharScale = 1.0;
		var rawDefaultZoom = 0.9;
		var bfX = 970.0;
		var bfY = 860.0;
		var dadX = 300.0;
		var dadY = 860.0;
		var origBfH = 412.0;
		var origDadH = 520.0;
		var isPixel = false;
		var stageDirSub = '';
		var propsList:Array<Dynamic> = null;
		var modRootOrig:String = foundRoot;

		if (stageXmlPath != null)
		{
			var cneData = extractCodenameXmlStage(stageXmlPath);
			if (cneData != null)
			{
				propsList = cneData.props;
				rawOriginBfX = cneData.bfX;
				rawOriginBfY = cneData.bfY;
				rawOriginDadX = cneData.dadX;
				rawOriginDadY = cneData.dadY;
				rawOriginGfX = cneData.gfX;
				rawOriginGfY = cneData.gfY;
				bfCharScale = cneData.bfScale;
				dadCharScale = cneData.dadScale;
				rawDefaultZoom = cneData.defaultZoom;
			}
			if (stageXmlPackRoot != null) foundRoot = stageXmlPackRoot;
			#if HSCRIPT_ALLOWED
			if ((propsList == null || propsList.length == 0) && stageHxcPath != null)
			{
				propsList = extractHxcStageProps(stageHxcPath, stageId, r.song, foundRoot, {
					bfChar: songChars.p1, dadChar: songChars.p2,
					bfX: rawOriginBfX, bfY: rawOriginBfY,
					dadX: rawOriginDadX, dadY: rawOriginDadY
				});
			}
			#end
			if (propsList == null || propsList.length == 0) return false;

			var bfM = computeNativeCharWorldFeet(modRootOrig, foundRoot, songChars.p1.length > 0 ? songChars.p1 : 'bf', true, true, rawOriginBfX, rawOriginBfY, bfCharScale);
			var dadM = computeNativeCharWorldFeet(modRootOrig, foundRoot, songChars.p2.length > 0 ? songChars.p2 : 'dad', false, true, rawOriginDadX, rawOriginDadY, dadCharScale);
			bfX = bfM.feetX;
			bfY = bfM.feetY;
			origBfH = bfM.visH;
			dadX = dadM.feetX;
			dadY = dadM.feetY;
			origDadH = dadM.visH;
		}
		else
		{
			var stageObj:Dynamic = null;
			if (stageJsonPath != null)
			{
				try { stageObj = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(stageJsonPath))); } catch (_:Dynamic) { stageObj = null; }
			}
			if (stageObj != null)
			{
				isPixel = (stageObj.isPixelStage == true) || (stageObj.stageUI != null && Std.string(stageObj.stageUI).trim().toLowerCase() == 'pixel');
				if (stageObj.directory != null) stageDirSub = Std.string(stageObj.directory).trim();
				if (isVSliceJson)
				{
					if (Std.isOfType(stageObj.props, Array)) propsList = cast stageObj.props;
					if (stageObj.cameraZoom != null)
					{
						var cz = Std.parseFloat(Std.string(stageObj.cameraZoom));
						if (!Math.isNaN(cz) && cz > 0.15) rawDefaultZoom = cz;
					}
					if (stageObj.characters != null)
					{
						if (stageObj.characters.bf != null)
						{
							if (Std.isOfType(stageObj.characters.bf.position, Array))
							{
								var bp:Array<Dynamic> = cast stageObj.characters.bf.position;
								if (bp.length >= 2) { bfX = Std.parseFloat(Std.string(bp[0])); bfY = Std.parseFloat(Std.string(bp[1])); }
							}
							if (stageObj.characters.bf.scale != null)
							{
								var bs = Std.parseFloat(Std.string(stageObj.characters.bf.scale));
								if (!Math.isNaN(bs) && bs > 0.05) bfCharScale = bs;
							}
						}
						if (stageObj.characters.dad != null)
						{
							if (Std.isOfType(stageObj.characters.dad.position, Array))
							{
								var dp:Array<Dynamic> = cast stageObj.characters.dad.position;
								if (dp.length >= 2) { dadX = Std.parseFloat(Std.string(dp[0])); dadY = Std.parseFloat(Std.string(dp[1])); }
							}
							if (stageObj.characters.dad.scale != null)
							{
								var ds = Std.parseFloat(Std.string(stageObj.characters.dad.scale));
								if (!Math.isNaN(ds) && ds > 0.05) dadCharScale = ds;
							}
						}
					}
					origBfH = 412.0 * bfCharScale;
					origDadH = 580.0 * dadCharScale;
				}
				else
				{
					if (Std.isOfType(stageObj.objects, Array)) propsList = cast stageObj.objects;
					if (stageObj.defaultZoom != null)
					{
						var dz = Std.parseFloat(Std.string(stageObj.defaultZoom));
						if (!Math.isNaN(dz) && dz > 0.15) rawDefaultZoom = dz;
					}
					if (Std.isOfType(stageObj.boyfriend, Array))
					{
						var bp:Array<Dynamic> = cast stageObj.boyfriend;
						if (bp.length >= 2) { rawOriginBfX = Std.parseFloat(Std.string(bp[0])); rawOriginBfY = Std.parseFloat(Std.string(bp[1])); }
					}
					if (Std.isOfType(stageObj.opponent, Array))
					{
						var dp:Array<Dynamic> = cast stageObj.opponent;
						if (dp.length >= 2) { rawOriginDadX = Std.parseFloat(Std.string(dp[0])); rawOriginDadY = Std.parseFloat(Std.string(dp[1])); }
					}
					if (Std.isOfType(stageObj.girlfriend, Array))
					{
						var gp:Array<Dynamic> = cast stageObj.girlfriend;
						if (gp.length >= 2) { rawOriginGfX = Std.parseFloat(Std.string(gp[0])); rawOriginGfY = Std.parseFloat(Std.string(gp[1])); }
					}
				}
			}

			var luaMeta:Dynamic = {
				bfX: rawOriginBfX, bfY: rawOriginBfY,
				dadX: rawOriginDadX, dadY: rawOriginDadY,
				gfX: rawOriginGfX, gfY: rawOriginGfY,
				defaultZoom: rawDefaultZoom
			};
			// classic Psych 0.6.3 / 0.7.x / 1.0 Lua stages (stages/<stageId>.lua) when JSON has no objects array
			#if LUA_ALLOWED
			if ((propsList == null || propsList.length == 0) && stageLuaPath != null)
			{
				propsList = extractLuaStageProps(stageLuaPath, stageId, r.song, r.diff, luaMeta);
			}
			#end
			// V-Slice / Psych.hxc /.hx scripted stages (e.g. xevent but vsliced/data/stages/xchara.hxc)
			#if HSCRIPT_ALLOWED
			if ((propsList == null || propsList.length == 0) && stageHxcPath != null)
			{
				var readVsCharDims = function(cid:String, defW:Float, defH:Float):{w:Float, h:Float} {
					if (cid == null || cid.trim().length == 0) return {w: defW, h: defH};
					var chClean = cid.trim();
					var chScale = 1.0;
					var assetImg = '';
					var idlePref = 'idle';
					for (sr in [foundRoot, '$foundRoot/shared'])
					{
						var jp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'data/characters/$chClean.json');
						if (jp == null) continue;
						try {
							var cj:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(jp)));
							if (cj != null) {
								if (cj.scale != null) {
									var cs = Std.parseFloat(Std.string(cj.scale));
									if (!Math.isNaN(cs) && cs > 0.05) chScale = cs;
								}
								if (cj.assetPath != null) assetImg = Std.string(cj.assetPath).trim();
								if (cj.animations != null && Std.isOfType(cj.animations, Array)) {
									for (an in (cast cj.animations : Array<Dynamic>)) {
										if (an != null && an.name == 'idle' && an.prefix != null) {
											idlePref = Std.string(an.prefix);
											break;
										}
									}
								}
							}
						} catch (_:Dynamic) {}
						break;
					}
					if (assetImg.length > 0) {
						var cleanImg = backend.VSliceModCompat.stripLibraryPrefix(assetImg);
						for (sr in [foundRoot, '$foundRoot/shared']) {
							var xp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(sr, 'images/$cleanImg.xml');
							if (xp == null) continue;
							var m = readSparrowIdleFrameMetrics(xp, idlePref);
							if (m != null && m.fw > 0 && m.fh > 0)
								return {w: m.fw * chScale, h: m.fh * chScale};
							break;
						}
					}
					return {w: defW, h: defH};
				};
				var bfDims = readVsCharDims(songChars.p1, 412.0 * bfCharScale, origBfH);
				var dadDims = readVsCharDims(songChars.p2, 400.0 * dadCharScale, origDadH);
				var hxcMeta:Dynamic = {
					bfChar: songChars.p1, dadChar: songChars.p2,
					bfX: bfX, bfY: bfY, dadX: dadX, dadY: dadY,
					bfW: bfDims.w, bfH: bfDims.h, dadW: dadDims.w, dadH: dadDims.h,
					hasOverride: false
				};
				propsList = extractHxcStageProps(stageHxcPath, stageId, r.song, foundRoot, hxcMeta);
				if (isVSliceJson && hxcMeta.hasOverride == true)
				{
					bfX = hxcMeta.bfX;
					bfY = hxcMeta.bfY;
					dadX = hxcMeta.dadX;
					dadY = hxcMeta.dadY;
					origBfH = bfDims.h;
					origDadH = dadDims.h;
				}
			}
			#end
			#if LUA_ALLOWED
			// per-song Lua stage scripts (data/<songDir>/*.lua) for mods like B&B / found files / DDBE
			if (propsList == null || propsList.length == 0)
			{
				var songSlug:String = Paths.formatToSongPath((r.songPath != null && r.songPath.trim().length > 0) ? r.songPath : r.song);
				var dataRoot = '$foundRoot/data';
				var resolveDataDir = function(targetSlug:String):String
				{
					if (targetSlug == null || targetSlug.length == 0) return null;
					var direct = '$dataRoot/$targetSlug';
					if (FileSystem.exists(direct) && FileSystem.isDirectory(direct)) return direct;
					if (FileSystem.exists(dataRoot) && FileSystem.isDirectory(dataRoot))
					{
						var sc = targetSlug.replace('-', '').replace('_', '');
						try
						{
							for (sf in FileSystem.readDirectory(dataRoot))
							{
								var sfl = sf.toLowerCase();
								if (sfl == targetSlug || Paths.formatToSongPath(sf) == targetSlug || sfl.replace('-', '').replace('_', '').replace(' ', '') == sc)
								{
									var cand = '$dataRoot/$sf';
									if (FileSystem.isDirectory(cand)) return cand;
								}
							}
						}
						catch (_:Dynamic) {}
					}
					return null;
				};
				var rawSongTitleSlug:String = (r.song != null) ? r.song.trim().toLowerCase() : '';
				var rawPathSlug:String = (r.songPath != null && r.songPath.trim().length > 0) ? r.songPath.trim().toLowerCase() : '';
				var rawSongSlug:String = (rawSongTitleSlug.length > 0 && rawSongTitleSlug != songSlug) ? rawSongTitleSlug : ((rawPathSlug.length > 0 && rawPathSlug != songSlug) ? rawPathSlug : songSlug);
				var candidateDirs:Array<String> = [];
				var rawSongDir:String = (rawSongSlug != songSlug) ? resolveDataDir(rawSongSlug) : null;
				if (rawSongDir != null && !candidateDirs.contains(rawSongDir))
					candidateDirs.push(rawSongDir);
				var baseSongDir:String = resolveDataDir(songSlug);
				if (baseSongDir != null)
				{
					var diffLow:String = (r.diff != null && r.diff.trim().length > 0) ? r.diff.trim().toLowerCase() : 'normal';
					var chartCands:Array<String> = [
						'$baseSongDir/$songSlug-$diffLow.json',
						'$baseSongDir/$songSlug-${Paths.formatToSongPath(diffLow)}.json',
						'$baseSongDir/$songSlug.json'
					];
					if (rawSongDir != null)
					{
						chartCands.unshift('$rawSongDir/$rawSongSlug.json');
						chartCands.unshift('$rawSongDir/$rawSongSlug-$diffLow.json');
					}
					for (cp in chartCands)
					{
						if (!FileSystem.exists(cp)) continue;
						try
						{
							var parsedC:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(cp)));
							var innerSong:Dynamic = (parsedC != null && parsedC.song != null && !Std.isOfType(parsedC.song, String) && Reflect.isObject(parsedC.song))
								? parsedC.song.song
								: (parsedC != null ? parsedC.song : null);
							if (innerSong != null)
							{
								var chartSlug = Paths.formatToSongPath(Std.string(innerSong));
								if (chartSlug.length > 0 && chartSlug != songSlug)
								{
									var chartDir:String = resolveDataDir(chartSlug);
									if (chartDir != null && !candidateDirs.contains(chartDir))
										candidateDirs.push(chartDir);
								}
							}
						}
						catch (_:Dynamic) {}
						break;
					}
					if (!candidateDirs.contains(baseSongDir))
						candidateDirs.push(baseSongDir);
				}
				for (songDataDir in candidateDirs)
				{
					try
					{
						var combined:Array<Dynamic> = [];
						for (f in FileSystem.readDirectory(songDataDir))
						{
							if (!f.toLowerCase().endsWith('.lua')) continue;
							var lp = '$songDataDir/$f';
							var rawLua = File.getContent(lp);
							if (rawLua == null || (rawLua.indexOf('makeLuaSprite') < 0 && rawLua.indexOf('makeAnimatedLuaSprite') < 0)) continue;
							var extProps = extractLuaStageProps(lp, stageId, r.song, r.diff, luaMeta);
							if (extProps != null && extProps.length > 0)
							{
								for (ep in extProps) combined.push(ep);
							}
						}
						if (combined.length > 0)
						{
							propsList = combined;
							break;
						}
					}
					catch (_:Dynamic) {}
				}
			}
			#end

			if (!isVSliceJson)
			{
				// so HUD-mounted facecam characters & lua-scaled characters match their in-game screen proportions
				#if LUA_ALLOWED
				var charLuaInspect = function(cName:String):Void
				{
					if (cName == null || cName.trim().length == 0) return;
					var cleanC = cName.trim();
					var clp:String = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(foundRoot, 'characters/$cleanC.lua');
					if (clp == null && modRootOrig != null && modRootOrig != foundRoot)
						clp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(modRootOrig, 'characters/$cleanC.lua');
					if (clp != null)
						extractLuaStageProps(clp, stageId, r.song, r.diff, luaMeta);
				};
				charLuaInspect(songChars.p1);
				charLuaInspect(songChars.p2);
				#end

				var initBfX:Float = rawOriginBfX;
				var initBfY:Float = rawOriginBfY;
				var initDadX:Float = rawOriginDadX;
				var initDadY:Float = rawOriginDadY;
				if (luaMeta.defaultZoom != null && luaMeta.defaultZoom > 0.15) rawDefaultZoom = luaMeta.defaultZoom;
				if (luaMeta.boyfriendGroup_x != null && luaMeta.boyfriendGroup_x != initBfX) rawOriginBfX = luaMeta.boyfriendGroup_x;
				else if (luaMeta.boyfriend_x != null && luaMeta.boyfriend_x != initBfX) rawOriginBfX = luaMeta.boyfriend_x;
				if (luaMeta.boyfriendGroup_y != null && luaMeta.boyfriendGroup_y != initBfY) rawOriginBfY = luaMeta.boyfriendGroup_y;
				else if (luaMeta.boyfriend_y != null && luaMeta.boyfriend_y != initBfY) rawOriginBfY = luaMeta.boyfriend_y;
				if (luaMeta.dadGroup_x != null && luaMeta.dadGroup_x != initDadX) rawOriginDadX = luaMeta.dadGroup_x;
				else if (luaMeta.dad_x != null && luaMeta.dad_x != initDadX) rawOriginDadX = luaMeta.dad_x;
				if (luaMeta.dadGroup_y != null && luaMeta.dadGroup_y != initDadY) rawOriginDadY = luaMeta.dadGroup_y;
				else if (luaMeta.dad_y != null && luaMeta.dad_y != initDadY) rawOriginDadY = luaMeta.dad_y;

				if (luaMeta.bfScale != null && luaMeta.bfScale > 0.05 && luaMeta.bfScale < 6.0)
					bfCharScale *= luaMeta.bfScale;
				if (luaMeta.dadScale != null && luaMeta.dadScale > 0.05 && luaMeta.dadScale < 6.0)
					dadCharScale *= luaMeta.dadScale;

				// when a character script mounts the character on camHUD (zoom 1.0) over a zoomed world stage
				if (luaMeta.bfHud == 1 && rawDefaultZoom > 1.10)
					bfCharScale *= (1.0 / rawDefaultZoom);
				if (luaMeta.dadHud == 1 && rawDefaultZoom > 1.10)
					dadCharScale *= (1.0 / rawDefaultZoom);

				var effDadOrigX:Float = rawOriginDadX;
				var effDadOrigY:Float = rawOriginDadY;
				if (songChars.p2 != null && songChars.p2.toLowerCase().startsWith('gf'))
				{
					effDadOrigX = rawOriginGfX;
					effDadOrigY = rawOriginGfY;
					rawOriginDadX = effDadOrigX;
					rawOriginDadY = effDadOrigY;
				}
				var bfM = computeNativeCharWorldFeet(modRootOrig, foundRoot, songChars.p1.length > 0 ? songChars.p1 : 'bf', true, false, rawOriginBfX, rawOriginBfY, bfCharScale);
				var dadM = computeNativeCharWorldFeet(modRootOrig, foundRoot, songChars.p2.length > 0 ? songChars.p2 : 'dad', false, false, effDadOrigX, effDadOrigY, dadCharScale);
				bfX = bfM.feetX;
				bfY = bfM.feetY;
				origBfH = bfM.visH;
				dadX = dadM.feetX;
				dadY = dadM.feetY;
				origDadH = dadM.visH;
			}
		}

		if ((propsList == null || propsList.length == 0) && isBuiltinSserafim)
		{
			stageDirSub = 'sserafim';
			isVSliceJson = false;
			if (stageJsonPath == null)
			{
				rawDefaultZoom = 0.5;
				bfX = 1530.0;
				bfY = 970.0;
				dadX = 70.0;
				dadY = 470.0;
			}
			propsList = [
				{tag: 'bg', image: 'bg', x: -1853.0, y: -815.0, sx: 1.0, sy: 1.0, sfx: 0.75, sfy: 0.75, uh: true},
				{tag: 'floor', image: 'floor', x: -1150.0, y: 625.0, sx: 3.6, sy: 1.35, sfx: 0.93, sfy: 0.93, uh: true},
				{tag: 'back-tables', image: 'back-tables', x: -1857.0, y: 267.0, sx: 1.0, sy: 1.0, sfx: 0.93, sfy: 0.93, uh: true},
				{tag: 'back-stools', image: 'back-stools', x: -1357.0, y: 426.0, sx: 1.0, sy: 1.0, sfx: 0.94, sfy: 0.94, uh: true},
				{tag: 'truck-stuff', image: 'truck-stuff', x: -983.0, y: -707.0, sx: 1.0, sy: 1.0, sfx: 0.95, sfy: 0.95, uh: true}
			];
		}

		if (propsList == null || propsList.length == 0) return false;

		var isCodenameXmlStage:Bool = (stageXmlPath != null);

		var ordered:Array<Dynamic> = propsList.copy();
		if (isVSliceJson || (isCodenameXmlStage && stageHxcPath != null))
		{
			ordered.sort(function(a:Dynamic, b:Dynamic):Int
			{
				var za:Int = (a != null && a.zIndex != null) ? Std.int(a.zIndex) : 0;
				var zb:Int = (b != null && b.zIndex != null) ? Std.int(b.zIndex) : 0;
				return za - zb;
			});
		}

		var cacheRootSlash = foundRoot + '/';
		var toDecode:Array<{path:String, rawKey:String, cacheKey:String}> = [];
		var seenKeys:Map<String, Bool> = new Map();
		for (pr in ordered)
		{
			if (pr == null) continue;
			if (isVSliceJson)
			{
				var zi:Int = pr.zIndex != null ? Std.int(pr.zIndex) : 0;
				if (zi >= 350) continue;
			}
			var rawImg:String = (pr.assetPath != null && Std.string(pr.assetPath).trim().length > 0)
				? backend.VSliceModCompat.stripLibraryPrefix(Std.string(pr.assetPath))
				: (pr.image != null ? Std.string(pr.image) : '');
			rawImg = rawImg.trim();
			if (rawImg.length == 0 || rawImg.startsWith('#')) continue;

			var rawKey = Language.getFileTranslation('images/$rawImg') + '.png';
			var ck = '__cache__$cacheRootSlash::$safeMod::$rawKey';
			if (seenKeys.exists(ck) || Paths.isGraphicValid(Paths.currentTrackedAssets.get(ck))) continue;
			seenKeys.set(ck, true);

			var diskPath:String = null;
			var c1 = '$foundRoot/$rawKey';
			var c2 = '$foundRoot/shared/$rawKey';
			var c3:String = (stageDirSub.length > 0) ? '$foundRoot/$stageDirSub/$rawKey' : null;
			if (FileSystem.exists(c1)) diskPath = c1;
			else if (FileSystem.exists(c2)) diskPath = c2;
			else if (c3 != null && FileSystem.exists(c3)) diskPath = c3;
			else
			{
				diskPath = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(foundRoot, rawKey);
				if (diskPath == null && FileSystem.exists('$foundRoot/shared'))
					diskPath = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive('$foundRoot/shared', rawKey);
				if (diskPath == null && stageDirSub.length > 0)
				{
					for (libRoot in ['assets/$stageDirSub', 'assets/full_game/$stageDirSub', 'assets/base_game/$stageDirSub'])
					{
						if (FileSystem.exists('$libRoot/$rawKey')) { diskPath = '$libRoot/$rawKey'; break; }
						var ci = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(libRoot, rawKey);
						if (ci != null) { diskPath = ci; break; }
					}
				}
			}
			if (diskPath != null)
				toDecode.push({path: diskPath, rawKey: rawKey, cacheKey: ck});
		}

		if (ClientPrefs.data.onlineHideLobbyStage)
			toDecode = [];

		var myGen:Int = ++_stageBgLoadGen;
		var mountCustomStage = function(decodedList:Array<{img:Image, rawKey:String, cacheKey:String}>):Void
		{
			if (!exists || !alive || !_stateAlive || myGen != _stageBgLoadGen || stageBgGroup == null) return;
			var _smT0:Float = haxe.Timer.stamp();

			var prevBypass = Paths.bypassMods;
			var prevMod = Mods.currentModDirectory;
			var prevCache = Mods.onlineModCacheRoot;
			var prevStrict = Mods.onlineStrictCacheOnly;
			var prevAllowed = Mods.onlineManifestAllowed;
			var preKeys:Map<String, Bool> = new Map();
			for (k in Paths.currentTrackedAssets.keys()) preKeys.set(k, true);

			var createdEntries:Array<{sp:FlxSprite, px:Float, py:Float, sfx:Float, sfy:Float, isFront:Bool, isSolid:Bool}> = [];
			var beatAnims:Array<{sp:FlxSprite, anim:String}> = [];
			if (!ClientPrefs.data.onlineHideLobbyStage) try
			{
				Paths.bypassMods = false;
				Mods.currentModDirectory = safeMod;
				Mods.onlineModCacheRoot = cacheRootSlash;
				Mods.onlineStrictCacheOnly = false;
				Mods.onlineManifestAllowed = null;

				if (decodedList != null)
				{
					for (d in decodedList)
					{
						if (!Paths.isGraphicValid(Paths.currentTrackedAssets.get(d.cacheKey)))
						{
							try
							{
								var bmp = BitmapData.fromImage(d.img);
								if (bmp != null)
									Paths.cacheBitmap(d.rawKey, null, bmp, true, d.cacheKey);
							}
							catch (_:Dynamic) {}
						}
					}
				}

				var passedPsychCharMarker = false;
				for (pr in ordered)
				{
					if (pr == null) continue;
					var propIsFront = (pr.front == true);
					if (isVSliceJson)
					{
						var zi:Int = pr.zIndex != null ? Std.int(pr.zIndex) : 0;
						if (zi >= 350) continue;
						if (zi >= 220) propIsFront = true;
					}
					else if (pr.type != null)
					{
						var pt = Std.string(pr.type).toLowerCase();
						if (pt == 'boyfriend' || pt == 'dad') { passedPsychCharMarker = true; continue; }
						if (pt == 'gf') continue;
						if (passedPsychCharMarker) propIsFront = true;
					}
					var rawImg:String = (pr.assetPath != null && Std.string(pr.assetPath).trim().length > 0)
						? backend.VSliceModCompat.stripLibraryPrefix(Std.string(pr.assetPath))
						: (pr.image != null ? Std.string(pr.image) : '');
					rawImg = rawImg.trim();
					var solidColStr:String = (pr.solidColor != null) ? Std.string(pr.solidColor).trim() : '';
					if (rawImg.startsWith('#') && solidColStr.length == 0)
					{
						solidColStr = rawImg;
						rawImg = '';
					}
					// never draw solid-color flash curtains in front of characters
					if (propIsFront && rawImg.length == 0) continue;
					if (rawImg.length == 0 && solidColStr.length == 0) continue;

					var px = 0.0;
					var py = 0.0;
					if (Std.isOfType(pr.position, Array))
					{
						var pa:Array<Dynamic> = cast pr.position;
						if (pa.length >= 2) { px = Std.parseFloat(Std.string(pa[0])); py = Std.parseFloat(Std.string(pa[1])); }
					}
					else
					{
						// Psych 1.0 stage JSON stores coordinates directly on x and y
						if (pr.x != null) { var vx = Std.parseFloat(Std.string(pr.x)); if (!Math.isNaN(vx)) px = vx; }
						if (pr.y != null) { var vy = Std.parseFloat(Std.string(pr.y)); if (!Math.isNaN(vy)) py = vy; }
					}
					var sx = 1.0;
					var sy = 1.0;
					if (Std.isOfType(pr.scale, Array))
					{
						var sa:Array<Dynamic> = cast pr.scale;
						if (sa.length >= 2) { sx = Std.parseFloat(Std.string(sa[0])); sy = Std.parseFloat(Std.string(sa[1])); }
					}
					else if (pr.scale != null)
					{
						var sv = Std.parseFloat(Std.string(pr.scale));
						if (!Math.isNaN(sv) && sv > 0) { sx = sv; sy = sv; }
					}
					var sfx = 1.0;
					var sfy = 1.0;
					var scField:Dynamic = pr.scroll;
					if (Std.isOfType(scField, Array))
					{
						var sca:Array<Dynamic> = cast scField;
						if (sca.length >= 2) { sfx = Std.parseFloat(Std.string(sca[0])); sfy = Std.parseFloat(Std.string(sca[1])); }
					}

					var sp = new FlxSprite(px, py);
					var hasAnims:Bool = Std.isOfType(pr.animations, Array) && (cast pr.animations : Array<Dynamic>).length > 0;
					var rawKeyForProp = Language.getFileTranslation('images/$rawImg') + '.png';
					var preCacheKey = '__cache__$cacheRootSlash::$safeMod::$rawKeyForProp';
					var preGfx:FlxGraphic = Paths.currentTrackedAssets.get(preCacheKey);
					if (!Paths.isGraphicValid(preGfx)) preGfx = null;

					var loaded = false;
					if (hasAnims)
					{
						var atlas = Paths.getSparrowAtlas(rawImg);
						if (atlas == null)
						{
							// V-Slice, Psych stage directory subfolder (<dir>/images/), and Codename Sparrow XML fallback
							var xmlKey = 'images/$rawImg.xml';
							var xmlDisk:String = null;
							if (stageDirSub.length > 0 && FileSystem.exists('$foundRoot/$stageDirSub/$xmlKey')) xmlDisk = '$foundRoot/$stageDirSub/$xmlKey';
							else if (FileSystem.exists('$foundRoot/shared/$xmlKey')) xmlDisk = '$foundRoot/shared/$xmlKey';
							else if (FileSystem.exists('$foundRoot/$xmlKey')) xmlDisk = '$foundRoot/$xmlKey';
							else if (stageDirSub.length > 0 && FileSystem.exists('$foundRoot/$stageDirSub')) xmlDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive('$foundRoot/$stageDirSub', xmlKey);
							if (xmlDisk == null && FileSystem.exists('$foundRoot/shared')) xmlDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive('$foundRoot/shared', xmlKey);
							if (xmlDisk == null) xmlDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(foundRoot, xmlKey);
							if (xmlDisk != null && FileSystem.exists(xmlDisk))
							{
								var gfxA = (preGfx != null) ? preGfx : Paths.image(rawImg);
								if (gfxA != null && Paths.isGraphicValid(gfxA))
								{
									try { atlas = flixel.graphics.frames.FlxAtlasFrames.fromSparrow(gfxA, File.getContent(xmlDisk)); } catch (_:Dynamic) {}
								}
							}
						}
						if (atlas != null)
						{
							sp.frames = atlas;
							var firstAnim:String = null;
							var firstLooped = true;
							var wantStartAnim:String = (pr.startAnim != null && Std.string(pr.startAnim).trim().length > 0) ? Std.string(pr.startAnim).trim()
								: ((pr.startingAnimation != null && Std.string(pr.startingAnimation).trim().length > 0) ? Std.string(pr.startingAnimation).trim()
								: ((pr.firstAnimation != null && Std.string(pr.firstAnimation).trim().length > 0) ? Std.string(pr.firstAnimation).trim() : null));
							var chosenAnim:String = null;
							var chosenLooped = true;
							for (a in (cast pr.animations : Array<Dynamic>))
							{
								if (a == null) continue;
								// support both Psych 1.0 stage JSON ({anim, name}) AND V-Slice/Lua ({name, prefix})
								var an:String = (a.anim != null) ? Std.string(a.anim) : (a.name != null ? Std.string(a.name) : null);
								var ap:String = (a.prefix != null) ? Std.string(a.prefix) : (a.name != null ? Std.string(a.name) : null);
								if (an == null || ap == null || an.length == 0 || ap.length == 0) continue;
								var fps:Int = (a.fps != null ? Std.int(a.fps) : (a.frameRate != null ? Std.int(a.frameRate) : 24));
								var looped:Bool = (a.loop != null) ? (a.loop == true) : (a.looped == true);
								sp.animation.addByPrefix(an, ap, fps, looped);
								if (firstAnim == null) { firstAnim = an; firstLooped = looped; }
								if (wantStartAnim != null && an == wantStartAnim) { chosenAnim = an; chosenLooped = looped; }
							}
							var playTarget:String = (chosenAnim != null) ? chosenAnim : firstAnim;
							var playLooped:Bool = (chosenAnim != null) ? chosenLooped : firstLooped;
							if (playTarget != null)
							{
								sp.animation.play(playTarget, true);
								if (!playLooped) beatAnims.push({sp: sp, anim: playTarget});
							}
							loaded = true;
						}
					}
					if (!loaded)
					{
						if (solidColStr.length > 0 && rawImg.length == 0)
						{
							var cleanHex = solidColStr.replace('#', '').replace('0x', '').replace('0X', '').trim();
							var parsedCol:Null<Int> = Std.parseInt('0x' + cleanHex);
							var argb:Int = (parsedCol != null) ? ((cleanHex.length <= 6) ? (0xFF000000 | parsedCol) : parsedCol) : 0xFFFFFFFF;
							if (isVSliceJson && pr.gw == null && pr.gh == null)
							{
								// V-Slice solid-color props use 1x1 stretched directly by scale: [w, h]
								sp.makeGraphic(1, 1, argb);
							}
							else
							{
								var sgw:Int = Std.int(Math.max(1, Math.min(4096, (pr.gw != null && Std.parseFloat(Std.string(pr.gw)) > 0) ? Std.parseFloat(Std.string(pr.gw)) : 1280)));
								var sgh:Int = Std.int(Math.max(1, Math.min(4096, (pr.gh != null && Std.parseFloat(Std.string(pr.gh)) > 0) ? Std.parseFloat(Std.string(pr.gh)) : 720)));
								sp.makeGraphic(sgw, sgh, argb);
							}
							loaded = true;
						}
						else
						{
							var gfx = (preGfx != null) ? preGfx : ((stageDirSub.length > 0) ? Paths.image(rawImg, stageDirSub) : null);
							if (gfx == null) gfx = Paths.image(rawImg);
							if (gfx != null && Paths.isGraphicValid(gfx))
							{
								var tpLoaded = false;
								#if sys
								var tpKey = 'images/$rawImg.json';
								var tpDisk:String = null;
								if (stageDirSub.length > 0 && FileSystem.exists('$foundRoot/$stageDirSub/$tpKey')) tpDisk = '$foundRoot/$stageDirSub/$tpKey';
								else if (FileSystem.exists('$foundRoot/shared/$tpKey')) tpDisk = '$foundRoot/shared/$tpKey';
								else if (FileSystem.exists('$foundRoot/$tpKey')) tpDisk = '$foundRoot/$tpKey';
								else if (stageDirSub.length > 0 && FileSystem.exists('$foundRoot/$stageDirSub')) tpDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive('$foundRoot/$stageDirSub', tpKey);
								if (tpDisk == null && FileSystem.exists('$foundRoot/shared')) tpDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive('$foundRoot/shared', tpKey);
								if (tpDisk == null) tpDisk = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(foundRoot, tpKey);
								if (tpDisk != null && FileSystem.exists(tpDisk))
								{
									try
									{
										var tpFrames = flixel.graphics.frames.FlxAtlasFrames.fromTexturePackerJson(gfx, File.getContent(tpDisk));
										if (tpFrames != null && tpFrames.frames != null && tpFrames.frames.length > 0)
										{
											sp.frames = tpFrames;
											tpLoaded = true;
										}
									}
									catch (_:Dynamic) {}
								}
								#end
								if (!tpLoaded)
									sp.loadGraphic(gfx);
								loaded = true;
							}
						}
					}
					if (!loaded) { sp.destroy(); continue; }

					var gw:Float = (pr.gw != null) ? Std.parseFloat(Std.string(pr.gw)) : 0.0;
					var gh:Float = (pr.gh != null) ? Std.parseFloat(Std.string(pr.gh)) : 0.0;
					if (solidColStr.length > 0 && rawImg.length == 0)
					{
						if (isVSliceJson && pr.gw == null && pr.gh == null)
							sp.scale.set(Math.max(1.0, sx), Math.max(1.0, sy));
						else
							sp.scale.set(Math.min(8.0, Math.max(0.05, sx)), Math.min(8.0, Math.max(0.05, sy)));
					}
					else if ((gw > 0 || gh > 0) && !Math.isNaN(gw) && !Math.isNaN(gh))
						sp.setGraphicSize(Std.int(gw), Std.int(gh));
					else
						sp.scale.set(sx, sy);
					// Codename XML and Psych Lua sprites only call updateHitbox when explicitly requested
					// (scaleObject / setGraphicSize / updateHitbox(tag) / updateHitbox="true");
					// setProperty('tag.scale.x', 6) without updateHitbox scales around sprite center
					if (pr.updateHitbox == true || (!isCodenameXmlStage && pr.updateHitbox == null))
						sp.updateHitbox();
					sp.scrollFactor.set(sfx, sfy);
					sp.flipX = (pr.flipX == true);
					sp.flipY = (pr.flipY == true);
					if (pr.blend != null)
					{
						switch (Std.string(pr.blend).toLowerCase())
						{
							case 'add': sp.blend = openfl.display.BlendMode.ADD;
							case 'multiply': sp.blend = openfl.display.BlendMode.MULTIPLY;
							case 'screen': sp.blend = openfl.display.BlendMode.SCREEN;
							default:
						}
					}
					if (pr.alpha != null)
					{
						var al = Std.parseFloat(Std.string(pr.alpha));
						if (!Math.isNaN(al)) sp.alpha = Math.max(0.0, Math.min(1.0, al));
					}
					var isPxProp = isPixel || (pr.isPixel == true) || (pr.antialiasing == false);
					sp.antialiasing = isPxProp ? false : ClientPrefs.data.antialiasing;
					sp.cameras = [camStage];
					createdEntries.push({sp: sp, px: px, py: py, sfx: sfx, sfy: sfy, isFront: propIsFront, isSolid: (rawImg.length == 0)});
				}
			}
			catch (e:Dynamic)
			{
				trace('[OnlineRoomState] Custom song stage preview fallback: $e');
			}

			Paths.bypassMods = prevBypass;
			Mods.currentModDirectory = prevMod;
			Mods.onlineModCacheRoot = prevCache;
			Mods.onlineStrictCacheOnly = prevStrict;
			Mods.onlineManifestAllowed = prevAllowed;

			var imageEntryCount:Int = 0;
			for (ce in createdEntries) if (ce != null && !ce.isSolid) imageEntryCount++;
			if (!ClientPrefs.data.onlineHideLobbyStage && (createdEntries.length == 0 || imageEntryCount == 0))
			{
				for (ce in createdEntries) if (ce != null && ce.sp != null) try { ce.sp.destroy(); } catch (_:Dynamic) {}
				OnlineModSync.addTechLog('STAGE_PREVIEW', 'Fallback (0 image sprites created, total=' + createdEntries.length + ') mod=' + safeMod + ' song=' + r.song + ' stage=' + stageId + ' root=' + foundRoot, true);
				for (k in Paths.currentTrackedAssets.keys())
					if (!preKeys.exists(k) && !_songStageOwnedKeys.contains(k)) _songStageOwnedKeys.push(k);
				if (onFallback != null) onFallback();
				return;
			}
			OnlineModSync.addTechLog('STAGE_PREVIEW', 'Mounted mod=' + safeMod + ' song=' + r.song + ' stage=' + stageId + ' props=' + createdEntries.length + ' zoom=' + rawDefaultZoom + ' bf=(' + Std.int(bfX) + ',' + Std.int(bfY) + ') dad=(' + Std.int(dadX) + ',' + Std.int(dadY) + ')');

			// keep every stage prop at its exact untouched native PlayState/V-Slice/Codename world coordinates
			// pointing camStage.scroll directly at preserves 1:1 parallax alignment across all scrollFactors (0.0..1.0+)
			for (ce in createdEntries)
				ce.sp.setPosition(ce.px, ce.py);

			_customSongStageActive = true;
			_stageIsVSlice = isVSliceJson;
			_stageIsCodenameXml = isCodenameXmlStage;
			_stageRawDefaultZoom = rawDefaultZoom;
			_stageRawOriginBfX = rawOriginBfX;
			_stageRawOriginBfY = rawOriginBfY;
			_stageRawOriginDadX = rawOriginDadX;
			_stageRawOriginDadY = rawOriginDadY;
			_stageBfCharScale = bfCharScale;
			_stageDadCharScale = dadCharScale;
			_stageOrigBfHeight = origBfH;
			_stageOrigDadHeight = origDadH;
			_stageLiveAnchorSyncedBf = false;
			_stageLiveAnchorSyncedDad = false;
			_stageExpectedBfChar = (songChars.p1 != null && songChars.p1.trim().length > 0) ? songChars.p1.trim().toLowerCase() : 'bf';
			_stageExpectedDadChar = (songChars.p2 != null && songChars.p2.trim().length > 0) ? songChars.p2.trim().toLowerCase() : 'dad';
			_stageRetryPendingKey = '';
			_stageRetryTimer = 0.0;
			_stageRetryCount = 0;
			_stageDadSlot0X = dadX;
			_stageDadSlot0Y = dadY;
			_stageBfSlot0X = bfX;
			_stageBfSlot0Y = bfY;

			// protect any cached FlxGraphic reused by the freshly mounted stage so reloading the same song never turns it into HaxeFlixel logos
			var nextKeepGfx:Array<FlxGraphic> = [];
			var nextKeepKeys:Map<String, Bool> = new Map();
			for (ce in createdEntries)
			{
				if (ce.sp.graphic != null)
				{
					nextKeepGfx.push(ce.sp.graphic);
					if (ce.sp.graphic.key != null) nextKeepKeys.set(ce.sp.graphic.key, true);
				}
				if (ce.sp.frames != null && ce.sp.frames.parent != null)
				{
					nextKeepGfx.push(ce.sp.frames.parent);
					if (ce.sp.frames.parent.key != null) nextKeepKeys.set(ce.sp.frames.parent.key, true);
				}
			}

			destroyAndClearGroup(stageBgGroup);
			if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
			disposeSongStageGraphics(nextKeepGfx, nextKeepKeys);
			clearLobbyStageShadersAndFilters();
			_curLobbyStageIdx = -1;
			_songStageBeatAnims = beatAnims;
			phillyWindow = null;
			phillyTrain = null;
			_trainMoving = false;
			_trainCooldown = 0;

			for (k in nextKeepKeys.keys())
				if (!_songStageOwnedKeys.contains(k)) _songStageOwnedKeys.push(k);
			for (k in Paths.currentTrackedAssets.keys())
				if (!preKeys.exists(k) && !_songStageOwnedKeys.contains(k)) _songStageOwnedKeys.push(k);

			for (ce in createdEntries)
			{
				var sp = ce.sp;
				if (!ClientPrefs.data.reduceMotion)
				{
					var targetA:Float = sp.alpha;
					sp.alpha = 0.0;
					FlxTween.tween(sp, {alpha: targetA}, 0.28, {ease: FlxEase.quadOut});
				}
				if (ce.isFront && stageFgGroup != null)
					stageFgGroup.add(sp);
				else
					stageBgGroup.add(sp);
			}
			if (camStage != null)
			{
				camStage.bgColor = (ClientPrefs.data.onlineHideLobbyStage && !OnlineUiKit.isDarkMode) ? OnlineUiKit.BG_CANVAS : 0xFF0A0D18;
				frameCameraForCurrentStageAnchors(true, true);
			}
			_usingSongStageBg = true;
			repositionStageActorsToStageAnchors();
			applyLobbyStageActorShaders(true);
			_blurDirty = true;
			_blurForceCapture = true;
			_blurSettleTimer = ClientPrefs.data.reduceMotion ? 0.04 : 0.56;
			var _smDtMs:Int = Math.round((haxe.Timer.stamp() - _smT0) * 1000);
			if (_smDtMs >= 15)
				backend.DebugTrace.code('ONL:STAGE_MOUNT', 'mod=' + safeMod + ' count=' + createdEntries.length + ' dt=' + _smDtMs + 'ms');
		};

		_usingSongStageBg = true;
		if (toDecode.length == 0)
		{
			mountCustomStage(null);
			return true;
		}

		Thread.create(function()
		{
			var decoded:Array<{img:Image, rawKey:String, cacheKey:String}> = [];
			for (item in toDecode)
			{
				if (myGen != _stageBgLoadGen || !_stateAlive) return;
				var im = OnlineCharPreviewUtil.decodeImageSafe(item.path);
				if (im != null) decoded.push({img: im, rawKey: item.rawKey, cacheKey: item.cacheKey});
			}
			OnlineManager.runOnMain(function()
			{
				if (!exists || !alive || !_stateAlive || myGen != _stageBgLoadGen)
				{
					for (d in decoded) d.img = null;
					return;
				}
				if (decoded.length == 0)
				{
					mountCustomStage(null);
					return;
				}
				clearPendingStageUploadQueue();
				_pendingStageUploadGen = myGen;
				_pendingStageUploadOnDone = function() mountCustomStage(null);
				for (d in decoded)
					_pendingStageUploadQueue.push({img: d.img, rawKey: d.rawKey, cacheKey: d.cacheKey, bypass: false, markKeep: false});
			});
		});
		return true;
		#else
		return false;
		#end
	}

	function syncSongStageBackground()
	{
		var r = OnlineManager.room;
		if (r == null) return;
		var me = OnlineManager.getLocalPlayer();
		var hasSong:Bool = (r.song != null && r.song.trim().length > 0);
		var rawSongIdKey = hasSong ? '${r.modFolder}::${r.songPath}::${r.song}::${r.isBaseSong ? 1 : 0}' : '__DEFAULT__';
		var keepMountedDuringSkinSync = hasSong && _usingSongStageBg && _activeSongIdentityKey == rawSongIdKey;
		var canRead:Bool = hasSong && (r.isBaseSong || OnlineManager.isSongProvider() || (me != null && me.modState == 'ready') || keepMountedDuringSkinSync);
		var optStageTag:String = OnlineCharPreviewUtil.getRoomOptModeTag();
		var songIdKey:String = canRead ? rawSongIdKey : '__DEFAULT__';
		var stageVtKey:String = OnlineManager.resolveRoomVoiceTrack(r);
		var key = canRead ? '$songIdKey::${r.diff}::$stageVtKey::$optStageTag' : '__DEFAULT__';
		if (key == _activeSongStageKey) return;
		// reset drag offsets only when the actual song identity changed
		var prevIdentityKey:String = _activeSongIdentityKey;
		_activeSongStageKey = key;
		_activeSongIdentityKey = songIdKey;
		if (prevIdentityKey.length > 0 && prevIdentityKey != '__DEFAULT__' && prevIdentityKey != songIdKey)
		{
			_actorDragTargets.clear();
			OnlineManager.clearLobbyCharOffsets();
			for (actor in stageActors)
			{
				if (actor != null) { actor.dragOx = 0; actor.dragOy = 0; }
			}
		}
		else
		{
			for (pid => off in OnlineManager.lobbyCharOffsets)
				if (off != null) _actorDragTargets.set(pid, {ox: off.ox, oy: off.oy});
		}

		if (!canRead)
		{
			_stageResolveGen++;
			_stageResolveDebounceTimer = 0.0;
			_stageResolvePendingRoom = null;
			_stageResolvePendingKey = '';
			_stageRetryPendingKey = '';
			_stageRetryCount = 0;
			if (_usingSongStageBg || stageBgGroup == null || stageBgGroup.length == 0)
			{
				_usingSongStageBg = false;
				if (stageBgGroup != null) destroyAndClearGroup(stageBgGroup);
				if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
				disposeSongStageGraphics();
				buildRandomLobbyStageAsync(-1);
			}
			return;
		}

		#if sys
		// Debounce + resolve stage metadata off the main thread so switching mods/songs never hitches UI
		_stageResolveGen++;
		_stageResolvePendingRoom = r;
		_stageResolvePendingKey = key;
		_stageResolvePendingCanRead = canRead;
		_stageResolveDebounceTimer = 0.06;
		#else
		var stageId:String = resolveSelectedSongStageId(r);
		applyResolvedSongStage(r, key, canRead, stageId);
		#end
	}

	function dispatchAsyncSongStageResolve(r:OnlineRoomData, key:String, canRead:Bool)
	{
		#if sys
		var gen:Int = _stageResolveGen;
		var songStr:String = r.song;
		var songPathStr:String = r.songPath;
		var diff:String = (r.diff != null && r.diff.trim().length > 0) ? r.diff.trim() : 'Hard';
		var modFolderStr:String = r.modFolder;
		var isBaseBool:Bool = r.isBaseSong;
		var roomVt:String = OnlineManager.resolveRoomVoiceTrack(r).trim();
		var mixInfo = extractVSliceMixInfo(songStr, songPathStr, diff, roomVt.toLowerCase());
		var roots = resolveSelectedSongStageRoots(r, mixInfo.mixTag);
		Thread.create(function()
		{
			var _stT0 = haxe.Timer.stamp();
			var resolvedId:String = '';
			try
			{
				resolvedId = resolveStageIdFromFields(songStr, songPathStr, diff, modFolderStr, isBaseBool, roomVt, roots);
			}
			catch (_:Dynamic)
			{
				resolvedId = '';
			}
			var _stMs = Math.round((haxe.Timer.stamp() - _stT0) * 1000);
			backend.DebugTrace.code('ONL:STAGE_RESOLVE', 'mod=' + Std.string(modFolderStr) + ' song=' + Std.string(songStr) + ' stage=' + resolvedId + ' dt=' + _stMs + 'ms');
			_stageResolveMutex.acquire();
			if (gen == _stageResolveGen)
			{
				_stageResolveResult = {gen: gen, key: key, canRead: canRead, stageId: resolvedId, room: r};
			}
			_stageResolveMutex.release();
		});
		#else
		applyResolvedSongStage(r, key, canRead, resolveSelectedSongStageId(r));
		#end
	}

	function applyResolvedSongStage(r:OnlineRoomData, key:String, canRead:Bool, stageId:String)
	{
		if (r == null || key != _activeSongStageKey) return;
		var runFallback = function():Void
		{
			if (stageId != null && stageId.length > 0)
			{
				var effStageId:String = upgradeStageIdIfErectDiff(stageId, r.diff);
				var mappedIdx:Int = mapBuiltinStageToLobbyIdx(effStageId);
				if (mappedIdx >= 0)
				{
					_usingSongStageBg = true;
					_stageRetryPendingKey = '';
					_stageRetryCount = 0;
					destroyAndClearGroup(stageBgGroup);
					if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
					disposeSongStageGraphics();
					buildRandomLobbyStageAsync(mappedIdx);
					return;
				}
			}
			var alreadyDefault:Bool = (!_usingSongStageBg && stageBgGroup != null && stageBgGroup.length > 0);
			_usingSongStageBg = false;
			if (!r.isBaseSong && canRead && _stageRetryCount < 6)
			{
				// stage files may still be flushing on disk or manifest just arrived - schedule a clean retry
				_stageRetryPendingKey = key;
				_stageRetryTimer = 0.85;
				_stageRetryCount++;
			}
			OnlineModSync.addTechLog('STAGE_PREVIEW', 'Default fallback mod=' + r.modFolder + ' song=' + r.song + ' stageId=' + (stageId != null ? stageId : 'null') + ' retry=' + _stageRetryCount + ' keepDefault=' + alreadyDefault, true);
			if (!alreadyDefault)
			{
				destroyAndClearGroup(stageBgGroup);
				if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
				disposeSongStageGraphics();
				buildRandomLobbyStageAsync(-1);
			}
		};

		if (stageId != null && stageId.length > 0)
		{
			if (tryBuildCustomSongStageAsync(r, stageId, runFallback))
				return;
		}
		runFallback();
	}

	function buildStageDockBackdrop()
	{
		var fadeCol:Int = OnlineUiKit.isDarkMode ? 0xD4060608 : 0x55E8E8E8;
		add(OnlineUiKit.makeVGradient(0, _dockY - 36, FlxG.width, 56, (fadeCol & 0x00FFFFFF), fadeCol, camUI));
		var lowerFill = new FlxSprite(0, _dockY + 20).makeGraphic(1, 1, fadeCol);
		lowerFill.origin.set(0, 0);
		lowerFill.scale.set(FlxG.width, FlxG.height - (_dockY + 20));
		lowerFill.updateHitbox();
		lowerFill.active = false;
		lowerFill.scrollFactor.set();
		lowerFill.cameras = [camUI];
		add(lowerFill);
	}

	static function makeArrowGlyphGraphic(dir:Int, color:Int, size:Int = 18):FlxGraphic
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var shp = new openfl.display.Shape();
		var g = shp.graphics;
		var c = size * 0.5;
		var r = size * 0.36;
		g.beginFill(color & 0xFFFFFF, 1.0);
		g.lineStyle(1.3, 0xFFFFFF, 0.85);
		switch (dir)
		{
			case 0: // left
				g.moveTo(c - r, c);
				g.lineTo(c + r * 0.25, c - r);
				g.lineTo(c + r * 0.25, c - r * 0.42);
				g.lineTo(c + r, c - r * 0.42);
				g.lineTo(c + r, c + r * 0.42);
				g.lineTo(c + r * 0.25, c + r * 0.42);
				g.lineTo(c + r * 0.25, c + r);
				g.lineTo(c - r, c);
			case 1: // down
				g.moveTo(c, c + r);
				g.lineTo(c - r, c - r * 0.25);
				g.lineTo(c - r * 0.42, c - r * 0.25);
				g.lineTo(c - r * 0.42, c - r);
				g.lineTo(c + r * 0.42, c - r);
				g.lineTo(c + r * 0.42, c - r * 0.25);
				g.lineTo(c + r, c - r * 0.25);
				g.lineTo(c, c + r);
			case 2:
				g.moveTo(c, c - r);
				g.lineTo(c + r, c + r * 0.25);
				g.lineTo(c + r * 0.42, c + r * 0.25);
				g.lineTo(c + r * 0.42, c + r);
				g.lineTo(c - r * 0.42, c + r);
				g.lineTo(c - r * 0.42, c + r * 0.25);
				g.lineTo(c - r, c + r * 0.25);
				g.lineTo(c, c - r);
			default: // right
				g.moveTo(c + r, c);
				g.lineTo(c - r * 0.25, c + r);
				g.lineTo(c - r * 0.25, c + r * 0.42);
				g.lineTo(c - r, c + r * 0.42);
				g.lineTo(c - r, c - r * 0.42);
				g.lineTo(c - r * 0.25, c - r * 0.42);
				g.lineTo(c - r * 0.25, c - r);
				g.lineTo(c + r, c);
		}
		g.endFill();
		bmp.draw(shp, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic('__pose_arrow_${dir}_${color}_${size}', bmp);
	}

	static inline function roomSurfaceCol():Int return OnlineUiKit.isDarkMode ? 0xF20B0B0E : OnlineUiKit.BG_GLASS_DOCK;
	static inline function roomSurfaceSolidCol():Int return OnlineUiKit.isDarkMode ? 0xFF0C0C10 : OnlineUiKit.BG_PANEL_SOLID;
	static inline function roomInsetCol():Int return OnlineUiKit.isDarkMode ? 0xFF16161B : OnlineUiKit.BG_INSET;
	static inline function roomHoverCol():Int return OnlineUiKit.isDarkMode ? 0xFF22222A : OnlineUiKit.BG_CARD_HOVER;
	static inline function roomBorderCol():Int return OnlineUiKit.isDarkMode ? 0x22FFFFFF : OnlineUiKit.BORDER_SUBTLE;

	static function makeFrostedTopBtnGraphic(w:Int, h:Int, radius:Float, fillCol:Int, rimCol:Int, rimAlpha:Float = 1.0, sheen:Float = 0.13):FlxGraphic
	{
		var key = '__uli_top_glass_v1_${w}x${h}_${radius}_${StringTools.hex(fillCol, 8)}_${StringTools.hex(rimCol, 8)}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var bmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, w, h, radius, fillCol, rimCol, rimAlpha, sheen);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function styleFrostedTopBtn(btn:MiuixButton, fillCol:Int, hoverCol:Int, rimCol:Int, hoverRimCol:Int, txtCol:Int, radius:Float = 14):MiuixButton
	{
		if (btn == null) return null;
		btn.radius = radius;
		var nGfx = makeFrostedTopBtnGraphic(btn.btnW, btn.btnH, radius, fillCol, rimCol, 1.05, 0.12);
		var hGfx = makeFrostedTopBtnGraphic(btn.btnW, btn.btnH, radius, hoverCol, hoverRimCol, 1.15, 0.18);
		btn.setGameGraphics(nGfx, hGfx, txtCol, false);
		return btn;
	}

	function refreshServerRoomLayout()
	{
		var roomLayout = !OnlineManager.isLanMode ? online.OnlineServerInfo.getRoomLayout() : null;
		if (stageBgGroup != null) stageBgGroup.visible = (roomLayout == null || roomLayout.showStage);
		if (stageFgGroup != null) stageFgGroup.visible = (roomLayout == null || roomLayout.showStage);
		if (nameplatesGroup != null) nameplatesGroup.visible = (roomLayout == null || roomLayout.showNameplates);
		if (chatBubblesGroup != null) chatBubblesGroup.visible = (roomLayout == null || roomLayout.showChatBubbles);
		if (_serverRoomButtonsGroup == null) return;
		destroyAndClearGroup(_serverRoomButtonsGroup);
		if (OnlineManager.isLanMode) return;
		for (rb in online.OnlineServerInfo.getRoomLayoutButtons())
		{
			var capBtn = rb.btn;
			var bgCol:Int = (online.OnlineServerInfo.parseAccentColor(rb.bgHex) != null) ? online.OnlineServerInfo.parseAccentColor(rb.bgHex) : 0xD8141926;
			var fgCol:Int = (online.OnlineServerInfo.parseAccentColor(rb.fgHex) != null) ? online.OnlineServerInfo.parseAccentColor(rb.fgHex) : 0xFFE2E8F0;
			var hovCol:Int = 0xFF222B3F;
			var uiBtn = styleFrostedTopBtn(new MiuixButton(rb.x, rb.y, rb.w, rb.h, capBtn.label, function()
			{
				PsychUIInputText.focusOn = null;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				online.OnlineServerInfo.executeButton(capBtn, function(msg:String) {
					showNotice(msg, OnlineUiKit.ACCENT_CYAN);
				}, null, null, openSubState);
			}, bgCol, hovCol, fgCol, 12, 12, camUI), bgCol, hovCol, 0x55FFFFFF, 0x99FFFFFF, fgCol, 12);
			_serverRoomButtonsGroup.add(uiBtn);
		}
	}

	function buildLobbyUI()
	{
		// cybernetic frosted-glass top header bar
		var roomBarBg:Int = 0xC0141926;
		var roomBarHov:Int = 0xD4232B3E;
		var roomInsetBg:Int = roomInsetCol();
		var roomBarBorder:Int = 0x46FFFFFF;
		var roomBarBorderHov:Int = 0x72FFFFFF;

		var leaveBtn = styleFrostedTopBtn(new MiuixButton(_ox, _oy + 4, 108, 42, tr('online_leave_btn', '< Leave'), function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			PsychUIInputText.focusOn = null;
			restoreMenuMusic();
			if (OnlineManager.room != null && OnlineManager.room.id != null)
				_roomStageById.remove(OnlineManager.room.id.trim().toUpperCase());
			_roomStageById.remove('LAN');
			_roomStageById.remove('LOCAL');
			OnlineManager.leaveRoom();
			MusicBeatState.switchState(new OnlineMenuState());
		}, 0xB8DC2626, 0xD8EF4444, 0xFFFFFFFF, 14, 13, camUI),
			0xB8DC2626, 0xD8EF4444, 0x62FCA5A5, 0x99FECACA, 0xFFFFFFFF, 14);
		add(leaveBtn);

		// room identity capsule (sleek frosted glass matching top bar + drawers)
		var hdrCapSpr = new FlxSprite(_ox + 118, _oy + 2).loadGraphic(makeFrostedTopBtnGraphic(386, 46, 16, roomBarBg, roomBarBorder, 1.05, 0.10));
		hdrCapSpr.antialiasing = true;
		hdrCapSpr.scrollFactor.set();
		hdrCapSpr.cameras = [camUI];
		add(hdrCapSpr);

		headerTitle = makeRosterText(_ox + 134, _oy + 6, 356, tr('online_room_default', 'Room'), 16, 0xFFF4F7FC, true, LEFT);
		add(headerTitle);
		headerSub = makeRosterText(_ox + 134, _oy + 28, 356, '', 10, 0xFF7CB8FF, true, LEFT);
		add(headerSub);

		#if windows
		firewallBtn = styleFrostedTopBtn(new MiuixButton(_ox + _panelW - 694, _oy + 4, 126, 42, 'Allow Firewall', function()
		{
			firewallBtn.enabled = false;
			firewallBtn.setText('Opening UAC...');
			showNotice('Approve the Windows Firewall prompt so phones/PCs on Wi-Fi can join...', OnlineUiKit.ACCENT_AMBER_TXT);
			online.LanDiscovery.requestWindowsLanFirewallAllowAsync(function(ok:Bool)
			{
				if (!exists || !alive || !_stateAlive) return;
				firewallBtn.enabled = true;
				if (ok)
				{
					firewallBtn.setText('Firewall OK');
					styleFrostedTopBtn(firewallBtn, 0xC816A34A, 0xE022C55E, 0x7086EFAC, 0x99BBF7D0, 0xFFFFFFFF, 14);
					showNotice('Windows Firewall configured! LAN guests can now join this PC.', OnlineUiKit.ACCENT_GREEN_TXT);
					OnlineManager.pushLocalSystemChat('Windows Firewall rule enabled (TCP 2567 + UDP 2568). LAN guests can now join!');
				}
				else
				{
					firewallBtn.setText('Allow Firewall');
					showNotice('Firewall permission cancelled. Guests on Public Wi-Fi may be blocked.', OnlineUiKit.ACCENT_RED_TXT);
				}
			});
		}, 0xC4D97706, 0xDCF59E0B, 0xFFFFFFFF, 14, 11, camUI),
			0xC4D97706, 0xDCF59E0B, 0x70FCD34D, 0x99FDE68A, 0xFFFFFFFF, 14);
		firewallBtn.visible = false;
		add(firewallBtn);

		if (OnlineManager.isLanMode && OnlineManager.isHostingLanServer)
		{
			online.LanDiscovery.checkWindowsLanFirewallAsync(function(ok:Bool)
			{
				if (!exists || !alive || !_stateAlive || firewallBtn == null) return;
				if (!ok)
				{
					firewallBtn.visible = true;
					OnlineManager.pushLocalSystemChat('Windows Firewall may block LAN guests on Public Wi-Fi. Click "Allow Firewall" above so phones/PCs can join!');
				}
			});
		}
		#end

		// top-Right action row: [#CODE / IP] [Eye] [+ invite] [Skin] [Settings]
		codeBtn = styleFrostedTopBtn(new MiuixButton(_ox + _panelW - 606, _oy + 4, 158, 42, '#------', function()
		{
			if (OnlineManager.room != null)
			{
				if (OnlineManager.isLanMode)
				{
					var addr = OnlineManager.getLanShareAddress();
					Clipboard.text = addr;
					showNotice(_hideCodeIp ? 'Copied LAN address to clipboard!' : 'Copied LAN address: $addr', OnlineUiKit.ACCENT_GREEN_TXT);
				}
				else
				{
					Clipboard.text = OnlineManager.room.id;
					showNotice(_hideCodeIp ? 'Copied Room Code to clipboard!' : 'Copied Room Code ${OnlineManager.room.id}!', OnlineUiKit.ACCENT_GREEN_TXT);
				}
			}
		}, roomBarBg, roomBarHov, 0xFFFDE047, 14, 13, camUI),
			roomBarBg, roomBarHov, roomBarBorder, roomBarBorderHov, 0xFFFDE047, 14);
		add(codeBtn);

		var eyeX:Float = _ox + _panelW - 442;
		var eyeY:Float = _oy + 4;
		_hideCodeIp = OnlineManager.hideCodeIp;
		codeEyeBtn = styleFrostedTopBtn(new MiuixButton(eyeX, eyeY, 42, 42, '', function()
		{
			_hideCodeIp = !_hideCodeIp;
			OnlineManager.hideCodeIp = _hideCodeIp;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
			if (codeEyeOpenSpr != null) codeEyeOpenSpr.visible = !_hideCodeIp;
			if (codeEyeOffSpr != null) codeEyeOffSpr.visible = _hideCodeIp;
			refreshUI();
			refreshChat();
		}, roomBarBg, roomBarHov, 0xFFFFFFFF, 14, 12, camUI),
			roomBarBg, roomBarHov, roomBarBorder, roomBarBorderHov, 0xFFFFFFFF, 14);
		add(codeEyeBtn);

		codeEyeOpenSpr = OnlineUiKit.makeCartoonIconSprite('eye', eyeX + 21, eyeY + 21, 24, camUI);
		codeEyeOpenSpr.visible = !_hideCodeIp;
		add(codeEyeOpenSpr);
		codeEyeOffSpr = OnlineUiKit.makeCartoonIconSprite('eye_off', eyeX + 21, eyeY + 21, 24, camUI);
		codeEyeOffSpr.visible = _hideCodeIp;
		add(codeEyeOffSpr);

		inviteFriendsBtn = styleFrostedTopBtn(new MiuixButton(_ox + _panelW - 394, _oy + 4, 114, 42, tr('online_invite_btn_plus', '+ Invite'), function()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			openSubState(new OnlineFriendsSubState(true));
		}, roomBarBg, roomBarHov, 0xFFFFFFFF, 14, 12, camUI),
			roomBarBg, roomBarHov, roomBarBorder, roomBarBorderHov, 0xFFFFFFFF, 14);
		inviteFriendsBtn.visible = (!OnlineManager.isLanMode && OnlineManager.isLoggedIn());
		add(inviteFriendsBtn);

		var skinTopBg:Int = OnlineUiKit.isDarkMode ? 0xD62E3440 : 0xDCE8EDF5;
		var skinTopHov:Int = OnlineUiKit.isDarkMode ? 0xE43E4553 : 0xEEDCE4F0;
		var skinTopBd:Int = OnlineUiKit.isDarkMode ? 0x4AFFFFFF : 0x400F172A;
		var skinTopTxt:Int = OnlineUiKit.isDarkMode ? 0xFFF6F8FC : 0xFF0F172A;
		skinBtn = OnlineUiKit.styleModernButton(new MiuixButton(_ox + _panelW - 272, _oy + 4, 150, 42, '    Skin: DEFAULT', function()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			OnlineManager.setPickingSkin(true);
			openSubState(new OnlineCharacterSelectSubState(function(_)
			{
				backend.ui.MiuixUI.consumePointerClick(0.24);
				OnlineManager.setPickingSkin(false);
				_stageRosterSig = '';
				refreshUI();
			}));
		}, skinTopBg, skinTopHov, skinTopTxt, 21, 12, camUI),
			skinTopBg, skinTopHov, skinTopBd, skinTopTxt, 21);
		add(skinBtn);
		skinBtnIcon = new FlxSprite(_ox + _panelW - 256, _oy + 17, makeDockIconGraphic('skin', 16, skinTopTxt));
		skinBtnIcon.setGraphicSize(15, 15);
		skinBtnIcon.updateHitbox();
		skinBtnIcon.antialiasing = true;
		skinBtnIcon.scrollFactor.set();
		skinBtnIcon.cameras = [camUI];
		add(skinBtnIcon);
		alignDockButtonIcon(skinBtn, skinBtnIcon, 6);

		settingsToggleBtn = styleFrostedTopBtn(new MiuixButton(_ox + _panelW - 114, _oy + 4, 114, 42, tr('online_room_settings_btn', 'Settings'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			onSettingsButtonPressed();
		}, roomBarBg, roomBarHov, 0xFFF2F6FF, 14, 12, camUI),
			roomBarBg, roomBarHov, roomBarBorder, roomBarBorderHov, 0xFFF2F6FF, 14);
		add(settingsToggleBtn);

		// voice chat mic toggle + live frosted-glass waveform pill positioned left of room Code/LAN IP button
		var micBtnW:Int = 110;
		var micBtnH:Int = 40;
		var micBtnX:Float = _ox + _panelW - 724;
		var micBtnY:Float = _oy + 5;
		voiceMicBtn = new MiuixButton(micBtnX, micBtnY, micBtnW, micBtnH, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.55);
			OnlineVoiceChat.toggleMic();
			refreshVoiceMicButtonVisuals(true);
		}, 0xC0181D2B, 0xD0262D3B, 0xFFFFFFFF, 20, 11, camUI);
		add(voiceMicBtn);

		voiceMicIcon = new FlxSprite(micBtnX + 24, micBtnY + 11).loadGraphic(makeVoiceConceptMicGraphic(true));
		voiceMicIcon.setGraphicSize(18, 18);
		voiceMicIcon.updateHitbox();
		voiceMicIcon.origin.set(0, 0);
		voiceMicIcon.antialiasing = true;
		voiceMicIcon.scrollFactor.set();
		voiceMicIcon.cameras = [camUI];
		add(voiceMicIcon);

		voiceMicWaveBmp = new BitmapData(50, 22, true, 0x00000000);
		voiceMicWaveGfx = FlxGraphic.fromBitmapData(voiceMicWaveBmp, false, '__uli_top_voice_wave_${Std.random(999999)}', false);
		voiceMicWaveGfx.persist = true;
		voiceMicWaveDynamic = false;
		voiceMicWaveSpr = new FlxSprite(micBtnX + 47, micBtnY + 9).loadGraphic(makeVoiceFlatLineGraphic(50, 22, false));
		voiceMicWaveSpr.origin.set(0, 0);
		voiceMicWaveSpr.antialiasing = true;
		voiceMicWaveSpr.scrollFactor.set();
		voiceMicWaveSpr.cameras = [camUI];
		add(voiceMicWaveSpr);

		voiceOverlayGroup = new FlxGroup();
		add(voiceOverlayGroup);
		refreshVoiceMicButtonVisuals(true);

		#if mobile
		var btnH = 28;
		var poseY:Float = _dockY - 36;
		_lobbyHitboxToggleBtn = new MiuixButton(_ox + 4, poseY, 108, btnH, 'Hitbox: OFF', function()
		{
			_lobbyHitboxEnabled = !_lobbyHitboxEnabled;
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
			_lobbyHitboxToggleBtn.label.text = _lobbyHitboxEnabled ? 'Hitbox: ON' : 'Hitbox: OFF';
			if (_lobbyHitboxGroup != null)
			{
				_lobbyHitboxGroup.visible = _lobbyHitboxEnabled;
				_lobbyHitboxGroup.active = _lobbyHitboxEnabled;
			}
		}, OnlineUiKit.isDarkMode ? 0xD2111520 : 0xF2FFFFFF, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 10, 10, camUI);
		add(_lobbyHitboxToggleBtn);

		_lobbyHitboxGroup = new FlxGroup();
		_lobbyHitboxLanes = [];
		var hbCols = [0xFFC24B99, 0xFF00D4FF, 0xFF22C55E, 0xFFEF4444];
		var hbLabels = ['LEFT', 'DOWN', 'UP', 'RIGHT'];
		var hbY:Float = 70;
		var hbH = Std.int(Math.max(120, (_dockY - 40) - hbY));
		var laneW = FlxG.width / 4.0;
		for (d in 0...4)
		{
			var lx:Float = d * laneW;
			var lw = Std.int(Math.ceil(laneW)) - 4;
			var laneBg = OnlineUiKit.makeGlassPanel(lx + 2, hbY, lw, hbH, 0x260C101A, 10, hbCols[d], 1.2, false, camUI);
			laneBg.alpha = 0.28;
			_lobbyHitboxGroup.add(laneBg);
			var laneLbl = MiuixUI.makeText(lx + 2, hbY + hbH - 26, lw, hbLabels[d], 11, hbCols[d], true, CENTER, camUI);
			laneLbl.alpha = 0.65;
			_lobbyHitboxGroup.add(laneLbl);
			_lobbyHitboxLanes.push({bg: laneBg, x: lx, y: hbY, w: laneW, h: hbH, flash: 0});
		}
		_lobbyHitboxGroup.visible = false;
		_lobbyHitboxGroup.active = false;
		add(_lobbyHitboxGroup);
		#end

		// compact floating "Reset position" pill
		_resetCharPosBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_ox + _panelW - 146, _dockY - 36, 142, 28, tr('online_reset_pos_btn', 'Reset Position'), function()
		{
			resetMyCharPosition();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 11, camUI), 10);
		_resetCharPosBtn.visible = false;
		_resetCharPosBtn.active = false;
		add(_resetCharPosBtn);

		var dockY:Float = _dockY;
		var dockH:Int = FlxG.height - Std.int(dockY) - 16; // 180px at 720p
		var gap = 14;
		var mainW = 786;
		var rightW:Int = _panelW - mainW - gap;
		var mainX:Float = _ox;
		var rightX:Float = mainX + mainW + gap;

		var dockBgSpr = new FlxSprite(mainX, dockY);
		dockBgSpr.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, mainX, dockY, mainW, dockH, 22,
			OnlineUiKit.isDarkMode ? 0xD4141824 : 0xE8FFFFFF,
			OnlineUiKit.isDarkMode ? 0x2AFFFFFF : 0x24000000, 1.0, 0.05), false, 0, 0, true);
		dockBgSpr.antialiasing = true;
		dockBgSpr.scrollFactor.set();
		dockBgSpr.cameras = [camUI];
		add(dockBgSpr);

		var cInX:Float = mainX + 20;
		var cInW:Int = mainW - 40;
		_dockProgressW = cInW;

		// VIEW a: normal match controls
		idleControlsGroup = new FlxGroup();
		add(idleControlsGroup);

		// clickable spinning vinyl disc
		var vinylSz = 56;
		vinylDiscSpr = new FlxSprite(cInX, dockY + 18, makeVinylDiscGraphic(false));
		vinylDiscSpr.setGraphicSize(vinylSz, vinylSz);
		vinylDiscSpr.updateHitbox();
		vinylDiscSpr.antialiasing = true;
		vinylDiscSpr.scrollFactor.set();
		vinylDiscSpr.cameras = [camUI];
		idleControlsGroup.add(vinylDiscSpr);

		vinylOverlaySpr = new FlxSprite(cInX, dockY + 18, makeVinylPlayOverlayGraphic());
		vinylOverlaySpr.setGraphicSize(vinylSz, vinylSz);
		vinylOverlaySpr.updateHitbox();
		vinylOverlaySpr.antialiasing = true;
		vinylOverlaySpr.scrollFactor.set();
		vinylOverlaySpr.cameras = [camUI];
		vinylOverlaySpr.visible = false;
		idleControlsGroup.add(vinylOverlaySpr);

		songAccentStrip = OnlineUiKit.makeGlassPanel(cInX + 64, dockY + 18, 3, 52, 0xFFFFFFFF, 2, 0, 0, false, camUI);
		songAccentStrip.color = OnlineUiKit.ACCENT_BLUE;
		songAccentStrip.visible = false;
		idleControlsGroup.add(songAccentStrip);

		var trackTextX:Float = cInX + 72;
		var hideStageW = 116;
		var roomModsW = 72;
		var roomModsGap = 8;
		var trackTextW:Int = cInW - 72 - hideStageW - roomModsGap - roomModsW - 12;

		songTitleTxt = MiuixUI.makeText(trackTextX, dockY + 18, trackTextW, 'No Song Selected', 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		idleControlsGroup.add(songTitleTxt);

		songModTxt = MiuixUI.makeText(trackTextX, dockY + 49, cInW - 72, '', 12, OnlineUiKit.isDarkMode ? 0xFFA6B0C0 : OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		idleControlsGroup.add(songModTxt);

		songMetaTxt = MiuixUI.makeText(trackTextX, dockY + 49, cInW - 72, '', 12, OnlineUiKit.isDarkMode ? 0xFFA6B0C0 : OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		songMetaTxt.visible = false;
		idleControlsGroup.add(songMetaTxt);

		songMetaChipsGroup = new FlxGroup();
		idleControlsGroup.add(songMetaChipsGroup);

		var ghostBg:Int = OnlineUiKit.isDarkMode ? 0x10FFFFFF : 0x100F172A;
		var ghostHov:Int = OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x1E0F172A;
		var ghostBd:Int = OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x220F172A;
		var ghostTxt:Int = OnlineUiKit.isDarkMode ? 0xFFE0E6F0 : 0xFF1E293B;

		var changeSongW = 104;
		changeSongTopBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + cInW - hideStageW - roomModsGap - roomModsW - roomModsGap - changeSongW, dockY + 21, changeSongW, 30, tr('online_change_song_btn', 'Change Song'), function()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			FlxG.sound.play(Paths.sound('confirmMenu'));
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			OnlineMenuState.isPlayingLobbyTheme = false;
			_skipHeavyCleanupOnDestroy = true;
			states.FreeplayState.onlineSelectMode = true;
			if (!ClientPrefs.data.skipFreeplaySections && states.FreeplayCategoryState.getCategories().length >= 2)
			{
				states.FreeplayCategoryState.cameFromFreeplay = true;
				MusicBeatState.switchState(new states.FreeplayCategoryState());
			}
			else
			{
				states.FreeplayState.clearedForFreeplay = true;
				states.FreeplayState.currentCategory = null;
				states.FreeplayState.currentModFilter = null;
				MusicBeatState.switchState(new states.FreeplayState());
			}
		}, ghostBg, ghostHov, ghostTxt, 15, 11, camUI), ghostBg, ghostHov, ghostBd, ghostTxt, 15);
		changeSongTopBtn.visible = false;
		idleControlsGroup.add(changeSongTopBtn);

		var roomModsBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + cInW - hideStageW - roomModsGap - roomModsW, dockY + 21, roomModsW, 30, tr('online_mods_btn', 'Mods'), function()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			MusicBeatState.switchState(new online.states.GameBananaBrowserState(true));
		}, ghostBg, ghostHov, ghostTxt, 15, 11, camUI), ghostBg, ghostHov, ghostBd, ghostTxt, 15);
		idleControlsGroup.add(roomModsBtn);

		hideStageBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + cInW - hideStageW, dockY + 21, hideStageW, 30, '    Hide Stage', function()
		{
			toggleLobbyStageHidden();
		}, ghostBg, ghostHov, ghostTxt, 15, 11, camUI), ghostBg, ghostHov, ghostBd, ghostTxt, 15);
		idleControlsGroup.add(hideStageBtn);

		hideStageIcon = new FlxSprite(cInX + cInW - hideStageW + 14, dockY + 28, makeDockIconGraphic(ClientPrefs.data.onlineHideLobbyStage ? 'eye_off' : 'eye', 16, ghostTxt));
		hideStageIcon.setGraphicSize(15, 15);
		hideStageIcon.updateHitbox();
		hideStageIcon.antialiasing = true;
		hideStageIcon.scrollFactor.set();
		hideStageIcon.cameras = [camUI];
		idleControlsGroup.add(hideStageIcon);
		refreshHideStageButtonVisuals();

		bgSyncPillBtn = OnlineUiKit.styleMiuixTertiary(new MiuixButton(cInX + cInW - 218, dockY + 50, 218, 24, 'BG Sync 0% - Open', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			_transferMinimized = false;
			refreshProgressBar();
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE_TXT, 9, 10, camUI), 9);
		bgSyncPillBtn.visible = false;
		idleControlsGroup.add(bgSyncPillBtn);
		bgSyncPillIcon = loadOnlineIconSprite('minimize', 15);
		if (bgSyncPillIcon != null)
		{
			bgSyncPillIcon.setPosition(cInX + cInW - 211, dockY + 54);
			bgSyncPillIcon.visible = false;
			idleControlsGroup.add(bgSyncPillIcon);
		}

		// Concept A open airy action row (y = dockY + 90, h = 42 - clean pill buttons)
		var actY:Float = dockY + 90;
		var actH = 42;

		function openSongSelector()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			FlxG.sound.play(Paths.sound('confirmMenu'));
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			OnlineMenuState.isPlayingLobbyTheme = false;
			_skipHeavyCleanupOnDestroy = true;
			states.FreeplayState.onlineSelectMode = true;
			if (!ClientPrefs.data.skipFreeplaySections && states.FreeplayCategoryState.getCategories().length >= 2)
			{
				states.FreeplayCategoryState.cameFromFreeplay = true;
				MusicBeatState.switchState(new states.FreeplayCategoryState());
			}
			else
			{
				states.FreeplayState.clearedForFreeplay = true;
				states.FreeplayState.currentCategory = null;
				states.FreeplayState.currentModFilter = null;
				MusicBeatState.switchState(new states.FreeplayState());
			}
		}

		var swapBtnW = 196;
		var actGap = 12;
		var mainActionW:Int = cInW - swapBtnW - actGap;

		var tonBg:Int = OnlineUiKit.isDarkMode ? 0x14FFFFFF : 0x100F172A;
		var tonHov:Int = OnlineUiKit.isDarkMode ? 0x24FFFFFF : 0x1E0F172A;
		var tonBd:Int = OnlineUiKit.isDarkMode ? 0x26FFFFFF : 0x240F172A;
		var tonTxt:Int = OnlineUiKit.isDarkMode ? 0xFFECF0F8 : 0xFF1E293B;
		var skinBg:Int = OnlineUiKit.isDarkMode ? 0x20FFFFFF : 0x1C0F172A;
		var skinHov:Int = OnlineUiKit.isDarkMode ? 0x30FFFFFF : 0x2A0F172A;
		var skinBd:Int = OnlineUiKit.isDarkMode ? 0x3EFFFFFF : 0x340F172A;
		var readyBg:Int = 0xEE369C6C;
		var readyHov:Int = 0xFF40AE7A;
		var readyBd:Int = 0x5F84E2B4;
		var pickBg:Int = OnlineUiKit.isDarkMode ? 0xD83B6DB4 : 0xFF2563EB;
		var pickHov:Int = OnlineUiKit.isDarkMode ? 0xEE4A80CC : 0xFF1D4ED8;
		var pickBd:Int = OnlineUiKit.isDarkMode ? 0x588CBAF0 : 0;

		selectSongBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX, actY, 258, actH, tr('online_select_song_btn', 'Pick Song'), openSongSelector,
			pickBg, pickHov, FlxColor.WHITE, 21, 14, camUI), pickBg, pickHov, pickBd, FlxColor.WHITE, 21);
		idleControlsGroup.add(selectSongBtn);

		startMatchBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX, actY, 258, actH, '    ' + tr('online_mark_ready_btn', 'MARK READY'), function()
		{
			if (OnlineManager.room == null || OnlineManager.room.song == null || OnlineManager.room.song.trim().length == 0)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
				return;
			}
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			closePlayerContextMenu();
			var nextReady = !OnlineManager.isLocalLobbyReady();
			FlxG.sound.play(Paths.sound(nextReady ? 'confirmMenu' : 'cancelMenu'), 0.55);
			OnlineManager.setLobbyReady(nextReady);
		}, readyBg, readyHov, FlxColor.WHITE, 21, 14, camUI), readyBg, readyHov, readyBd, FlxColor.WHITE, 21);
		idleControlsGroup.add(startMatchBtn);

		// non-Host song picker button
		var djPickW = 248;
		selectSongFullBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX, actY, djPickW, actH, tr('online_select_song_dj_btn', 'Pick Song'), openSongSelector,
			pickBg, pickHov, FlxColor.WHITE, 21, 13, camUI), pickBg, pickHov, pickBd, FlxColor.WHITE, 21);
		selectSongFullBtn.visible = false;
		idleControlsGroup.add(selectSongFullBtn);

		var gReadyW = 258;
		var gSwapW = 224;
		var gSkinX:Float = cInX + gReadyW + actGap + gSwapW + actGap;
		var gSkinW:Int = cInW - gReadyW - gSwapW - actGap * 2;

		readyToggleBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX, actY, gReadyW, actH, '    ' + tr('online_mark_ready_btn', 'Mark Ready'), function()
		{
			var nextReady = !OnlineManager.isLocalLobbyReady();
			FlxG.sound.play(Paths.sound(nextReady ? 'confirmMenu' : 'cancelMenu'), 0.55);
			OnlineManager.setLobbyReady(nextReady);
		}, readyBg, readyHov, FlxColor.WHITE, 21, 14, camUI), readyBg, readyHov, readyBd, FlxColor.WHITE, 21);
		readyToggleBtn.visible = false;
		idleControlsGroup.add(readyToggleBtn);
		readyToggleIcon = new FlxSprite(cInX + 64, actY + 13, makeDockIconGraphic('check', 16, 0xFFFFFFFF));
		readyToggleIcon.setGraphicSize(16, 16);
		readyToggleIcon.updateHitbox();
		readyToggleIcon.antialiasing = true;
		readyToggleIcon.scrollFactor.set();
		readyToggleIcon.cameras = [camUI];
		readyToggleIcon.visible = false;
		idleControlsGroup.add(readyToggleIcon);

		// guest quick action buttons (balanced smoked glass pills)
		guestQuickSwapBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + gReadyW + actGap, actY, gSwapW, actH, '    ' + tr('online_switch_team_btn', 'Switch Team'), function()
		{
			if (OnlineManager.getRoomSideMode(OnlineManager.room) != 'auto')
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
				showNotice(tr('online_duet_side_locked', 'Team is locked while Duet Mode is active.'), OnlineUiKit.ACCENT_AMBER_TXT);
				return;
			}
			FlxG.sound.play(Paths.sound('scrollMenu'));
			OnlineManager.swapSide();
			_roomUiDirty = false;
			_roomUiLastFlushAt = haxe.Timer.stamp();
			refreshUI();
		}, tonBg, tonHov, tonTxt, 21, 13, camUI), tonBg, tonHov, tonBd, tonTxt, 21);
		guestQuickSwapBtn.visible = false;
		idleControlsGroup.add(guestQuickSwapBtn);
		guestQuickSwapIcon = new FlxSprite(cInX + gReadyW + actGap + 44, actY + 13, makeDockIconGraphic('swap', 16, tonTxt));
		guestQuickSwapIcon.setGraphicSize(15, 15);
		guestQuickSwapIcon.updateHitbox();
		guestQuickSwapIcon.antialiasing = true;
		guestQuickSwapIcon.scrollFactor.set();
		guestQuickSwapIcon.cameras = [camUI];
		guestQuickSwapIcon.visible = false;
		idleControlsGroup.add(guestQuickSwapIcon);

		guestQuickSkinBtn = OnlineUiKit.styleModernButton(new MiuixButton(gSkinX, actY, gSkinW, actH, '    ' + tr('online_change_skin_btn', 'Change Skin'), function()
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			closePlayerContextMenu();
			OnlineManager.setPickingSkin(true);
			openSubState(new OnlineCharacterSelectSubState(function(_)
			{
				backend.ui.MiuixUI.consumePointerClick(0.24);
				OnlineManager.setPickingSkin(false);
				_stageRosterSig = '';
				refreshUI();
			}));
		}, skinBg, skinHov, OnlineUiKit.isDarkMode ? 0xFFF6F8FC : 0xFF0F172A, 21, 13, camUI), skinBg, skinHov, skinBd, OnlineUiKit.isDarkMode ? 0xFFF6F8FC : 0xFF0F172A, 21);
		guestQuickSkinBtn.visible = false;
		idleControlsGroup.add(guestQuickSkinBtn);
		guestQuickSkinIcon = new FlxSprite(gSkinX + 46, actY + 13, makeDockIconGraphic('skin', 16, OnlineUiKit.isDarkMode ? 0xFFF2F6FC : 0xFF0F172A));
		guestQuickSkinIcon.setGraphicSize(15, 15);
		guestQuickSkinIcon.updateHitbox();
		guestQuickSkinIcon.antialiasing = true;
		guestQuickSkinIcon.scrollFactor.set();
		guestQuickSkinIcon.cameras = [camUI];
		guestQuickSkinIcon.visible = false;
		idleControlsGroup.add(guestQuickSkinIcon);

		swapSideBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + mainActionW + actGap, actY, swapBtnW, actH, '    ' + tr('online_switch_team_btn', 'Switch Team'), function()
		{
			if (OnlineManager.getRoomSideMode(OnlineManager.room) != 'auto')
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
				showNotice(tr('online_duet_side_locked', 'Team is locked while Duet Mode is active.'), OnlineUiKit.ACCENT_AMBER_TXT);
				return;
			}
			FlxG.sound.play(Paths.sound('scrollMenu'));
			OnlineManager.swapSide();
			_roomUiDirty = false;
			_roomUiLastFlushAt = haxe.Timer.stamp();
			refreshUI();
		}, tonBg, tonHov, tonTxt, 21, 13, camUI), tonBg, tonHov, tonBd, tonTxt, 21);
		idleControlsGroup.add(swapSideBtn);
		swapSideIcon = new FlxSprite(cInX + mainActionW + actGap + 28, actY + 13, makeDockIconGraphic('swap', 16, tonTxt));
		swapSideIcon.setGraphicSize(15, 15);
		swapSideIcon.updateHitbox();
		swapSideIcon.antialiasing = true;
		swapSideIcon.scrollFactor.set();
		swapSideIcon.cameras = [camUI];
		idleControlsGroup.add(swapSideIcon);

		idleControlsGroup.add(OnlineUiKit.makeDivider(cInX, dockY + 142, cInW, OnlineUiKit.isDarkMode ? 0x18FFFFFF : 0x16000000, camUI));
		readyStatusDot = OnlineUiKit.makeDot(cInX, dockY + 151, 7, 0xFF52C486, camUI);
		idleControlsGroup.add(readyStatusDot);
		readyStatusTxt = MiuixUI.makeText(cInX + 14, dockY + 147, cInW - 156, tr('online_waiting_song', 'Waiting for song selection...'), 11, OnlineUiKit.isDarkMode ? 0xFFBEC6D4 : OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		idleControlsGroup.add(readyStatusTxt);

		readyProgressBg = new FlxSprite(cInX, dockY + 167).makeGraphic(1, 3, OnlineUiKit.isDarkMode ? 0x18FFFFFF : 0x14000000);
		readyProgressBg.scale.set(cInW, 1);
		readyProgressBg.updateHitbox();
		readyProgressBg.scrollFactor.set();
		readyProgressBg.cameras = [camUI];
		readyProgressBg.visible = false;
		idleControlsGroup.add(readyProgressBg);

		readyProgressFill = new FlxSprite(cInX, dockY + 167).makeGraphic(1, 3, 0xFFFFFFFF);
		readyProgressFill.scale.set(1, 1);
		readyProgressFill.updateHitbox();
		readyProgressFill.scrollFactor.set();
		readyProgressFill.cameras = [camUI];
		readyProgressFill.visible = false;
		idleControlsGroup.add(readyProgressFill);

		retrySyncBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + cInW - 134, dockY + 140, 134, 26, tr('online_retry_sync_btn', 'Retry Sync'), function()
		{
			if (OnlineManager.requestSongResync(false))
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
				refreshUI();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
			}
		}, OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT, 8, 10, camUI),
			OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.BORDER_SUBTLE, OnlineUiKit.ACCENT_AMBER_TXT, 8);
		retrySyncBtn.visible = false;
		idleControlsGroup.add(retrySyncBtn);

		// VIEW b: dedicated sync confirmation card (fills left panel)
		var subY:Float = dockY + 10;
		var subH:Int = dockH - 20;
		confirmGroup = new FlxGroup();
		add(confirmGroup);
		confirmGroup.add(OnlineUiKit.makeGlassPanel(cInX, subY, cInW, subH, roomInsetCol(), 14, roomBorderCol(), 1.0, false, camUI));

		var cBadge = OnlineUiKit.makePill(cInX + 16, subY + 14, 108, 22, 'MOD SYNC', OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT, 9, camUI);
		confirmGroup.add(cBadge.bg);
		confirmGroup.add(cBadge.txt);

		confirmTitleTxt = MiuixUI.makeText(cInX + 134, subY + 14, cInW - 150, 'Mod Sync', 15, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		confirmGroup.add(confirmTitleTxt);

		confirmMetaTxt = MiuixUI.makeText(cInX + 16, subY + 44, cInW - 32, '', 12, OnlineUiKit.ACCENT_AMBER_TXT, true, LEFT, camUI);
		confirmGroup.add(confirmMetaTxt);

		confirmDetailTxt = MiuixUI.makeText(cInX + 16, subY + 68, cInW - 32, '', 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		confirmGroup.add(confirmDetailTxt);

		confirmDownloadBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(cInX + 16, subY + subH - 48, 200, 38, 'Download (P2P)', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'));
			OnlineManager.acceptModDownload();
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE, 11, 13, camUI), 12);
		confirmGroup.add(confirmDownloadBtn);

		confirmMirrorBtn = OnlineUiKit.styleModernButton(new MiuixButton(cInX + 226, subY + subH - 48, 178, 38, 'Mirror', function()
		{
			var pr = OnlineManager.pendingModPrompt;
			if (pr == null || pr.mirrorUrl == null || pr.mirrorUrl.length == 0) return;
			var isDriveFolder = online.mods.GameBananaClient.isGoogleDriveFolderUrl(pr.mirrorUrl);
			var isDriveFile = !isDriveFolder && online.mods.GameBananaClient.isGoogleDriveUrl(pr.mirrorUrl);
			var isExtMirror = !isDriveFolder && !isDriveFile && online.mods.GameBananaClient.isExternalBrowserMirrorUrl(pr.mirrorUrl);
			var mId = (isDriveFolder || isDriveFile || isExtMirror) ? 0 : online.mods.GameBananaClient.extractModIdFromUrl(pr.mirrorUrl);
			if (!isDriveFolder && !isDriveFile && !isExtMirror && mId <= 0)
			{
				OnlineManager.triggerDirectFallbackFromMirror('unsupported link');
				return;
			}
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
			openSubState(new online.substates.ModDownloadFilesSubState(
				mId,
				pr.modTitle,
				pr.mirrorUrl,
				function(folderName:String) {
					OnlineManager.requestSongResync(false);
					if (FlxG.state == this) refreshUI();
				},
				function(err:String) {
					OnlineManager.triggerDirectFallbackFromMirror(err);
					if (FlxG.state == this) refreshUI();
				}
			));
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_TXT, 11, 13, camUI),
			OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.BORDER_SUBTLE, OnlineUiKit.ACCENT_BLUE_TXT, 11);
		confirmMirrorBtn.visible = false;
		confirmGroup.add(confirmMirrorBtn);

		confirmDeclineBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(cInX + 414, subY + subH - 48, 116, 38, 'Decline', function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			OnlineManager.declineModDownload();
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 11, 13, camUI), 12);
		confirmGroup.add(confirmDeclineBtn);
		confirmGroup.visible = false;

		// Non-blocking full-mod download prompt shown alongside active direct transfer
		var fmW:Int = 520;
		var fmH:Int = 158;
		var fmX:Float = Math.round((FlxG.width - fmW) * 0.5);
		var fmY:Float = 76;
		fullModGroup = new FlxGroup();
		add(fullModGroup);
		var fmBg = new FlxSprite(fmX, fmY);
		fmBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, fmW, fmH, 20,
			OnlineUiKit.isDarkMode ? 0xE6141A29 : 0xF2FFFFFF,
			OnlineUiKit.isDarkMode ? 0x66FFFFFF : 0x33000000, 1.3, 0.12), false, 0, 0, true);
		fmBg.antialiasing = true;
		fmBg.scrollFactor.set();
		fmBg.cameras = [camUI];
		fullModGroup.add(fmBg);

		fullModTitleTxt = MiuixUI.makeText(fmX + 20, fmY + 14, fmW - 40, tr('online_full_mod_title', 'Download Full Mod?'), 16, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		fullModGroup.add(fullModTitleTxt);

		fullModBodyTxt = MiuixUI.makeText(fmX + 20, fmY + 42, fmW - 40, '', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		fullModGroup.add(fullModBodyTxt);

		fullModYesBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(fmX + 20, fmY + fmH - 48, 232, 36, tr('online_full_mod_yes', 'Yes'), function()
		{
			var fm = OnlineManager.fullModPrompt;
			if (fm == null) return;
			if (!fm.trusted && !_fullModWarnMode)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
				_fullModWarnMode = true;
				refreshFullModPromptUI();
				return;
			}
			var targetUrl = fm.mirrorUrl;
			var targetTitle = fm.modTitle;
			var trusted = fm.trusted;
			OnlineManager.dismissFullModPrompt();
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
			// Route GameBanana, Drive, MediaFire, GameJolt, and confirmed external mirrors through ModDownloadFilesSubState
			// (same isolated scraper/browser auto-importer used in GameBananaBrowserState).
			var isDriveFolder = online.mods.GameBananaClient.isGoogleDriveFolderUrl(targetUrl);
			var isDriveFile = !isDriveFolder && online.mods.GameBananaClient.isGoogleDriveUrl(targetUrl);
			var isExtMirror = !isDriveFolder && !isDriveFile && online.mods.GameBananaClient.isExternalBrowserMirrorUrl(targetUrl);
			var mId = (isDriveFolder || isDriveFile || isExtMirror) ? 0 : online.mods.GameBananaClient.extractModIdFromUrl(targetUrl);
			if (!isDriveFolder && !isDriveFile && !isExtMirror && mId <= 0)
			{
				backend.CoolUtil.browserLoad(targetUrl);
				return;
			}
			openSubState(new online.substates.ModDownloadFilesSubState(
				mId,
				targetTitle,
				targetUrl,
				function(_:String)
				{
					OnlineManager.requestSongResync(false);
					if (FlxG.state == this) refreshUI();
				},
				function(_:String)
				{
					if (FlxG.state == this) refreshUI();
				}
			));
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE, 11, 13, camUI), 12);
		fullModGroup.add(fullModYesBtn);

		fullModNoBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(fmX + fmW - 252, fmY + fmH - 48, 232, 36, tr('online_full_mod_no', 'No'), function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			_fullModWarnMode = false;
			OnlineManager.dismissFullModPrompt();
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 11, 13, camUI), 12);
		fullModGroup.add(fullModNoBtn);
		fullModGroup.visible = false;
		fullModGroup.active = false;

		// VIEW c: clean minimalist streaming HUD card
		progressGroup = new FlxGroup();
		add(progressGroup);

		progressPhaseBg = OnlineUiKit.makeGlassPanel(cInX + 4, subY + 12, 138, 30, 0xFFFFFFFF, 10, 0, 0, false, camUI);
		progressPhaseBg.color = OnlineUiKit.ACCENT_BLUE;
		progressGroup.add(progressPhaseBg);
		progressPhaseTxt = MiuixUI.makeText(cInX + 6, subY + 19, 134, tr('online_phase_downloading', 'DOWNLOADING'), 10, 0xFFFFFFFF, true, CENTER, camUI);
		progressGroup.add(progressPhaseTxt);

		_progressSubBaseX = cInX + 154;
		_progressSubBaseW = cInW - 300;
		progressCloudIcon = new FlxSprite(_progressSubBaseX, subY + 18, makeCloudIconGraphic());
		progressCloudIcon.scrollFactor.set();
		progressCloudIcon.cameras = [camUI];
		progressCloudIcon.antialiasing = true;
		progressCloudIcon.visible = false;
		progressGroup.add(progressCloudIcon);

		progressSubTxt = MiuixUI.makeText(_progressSubBaseX, subY + 16, _progressSubBaseW, '', 16, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		progressSubTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.OUTLINE;
		progressSubTxt.borderColor = 0xFF07080F;
		progressSubTxt.borderSize = 1.4;
		progressGroup.add(progressSubTxt);

		progressPctTxt = MiuixUI.makeText(cInX + cInW - 142, subY + 6, 138, '0%', 28, OnlineUiKit.TXT_PRIMARY, true, RIGHT, camUI);
		progressGroup.add(progressPctTxt);

		progressBar = new OnlineTransferBar(cInX + 4, subY + 62, cInW - 8, 22, OnlineUiKit.ACCENT_BLUE, camUI);
		progressGroup.add(progressBar);

		// footer row: ETA on left + [Hide / background] + [Cancel] on right
		var fRowY:Float = subY + subH - 46;
		progressEtaTxt = MiuixUI.makeText(cInX + 6, fRowY + 9, cInW - 260, tr('online_eta_estimating', 'Estimating time remaining...'), 13, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI);
		progressGroup.add(progressEtaTxt);

		progressHideBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cInX + cInW - 246, fRowY, 128, 38, '   ' + tr('online_hide_transfer_btn', 'Hide'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			_transferMinimized = true;
			refreshProgressBar();
			showNotice(tr('online_transfer_bg_notice', 'Transfer running in background — progress shown above player.'), OnlineUiKit.ACCENT_CYAN);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 11, camUI), 11);
		progressGroup.add(progressHideBtn);
		progressHideIcon = loadOnlineIconSprite('minimize', 20);
		if (progressHideIcon != null)
		{
			progressHideIcon.setPosition(cInX + cInW - 234, fRowY + 9);
			progressGroup.add(progressHideIcon);
		}

		progressGroup.add(OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(cInX + cInW - 110, fRowY, 106, 38, tr('online_cancel_btn', 'Cancel'), function()
		{
			OnlineManager.cancelActiveTransfer();
			showNotice(tr('online_transfer_cancelled', 'Transfer cancelled.'), OnlineUiKit.ACCENT_AMBER_TXT);
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 10, 11, camUI), 11));
		progressGroup.visible = false;

		var chatCardBg = new FlxSprite(rightX, dockY);
		chatCardBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, rightX, dockY, rightW, dockH, 22,
			OnlineUiKit.isDarkMode ? 0xD4141824 : 0xE8FFFFFF,
			OnlineUiKit.isDarkMode ? 0x2AFFFFFF : 0x24000000, 1.0, 0.05), false, 0, 0, true);
		chatCardBg.antialiasing = true;
		chatCardBg.scrollFactor.set();
		chatCardBg.cameras = [camUI];
		add(chatCardBg);
		add(OnlineUiKit.makeDivider(rightX + 18, dockY + 38, rightW - 36, OnlineUiKit.isDarkMode ? 0x16FFFFFF : 0x14000000, camUI));
		var chatTitleStr = tr('online_room_chat_title', 'Chat');
		var chatTitle = MiuixUI.makeText(rightX + 16, dockY + 8, 170, chatTitleStr, 15, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		add(chatTitle);

		chatTitle.drawFrame(true);
		var chatTitleSx:Float = (chatTitle.scale != null && chatTitle.scale.x > 0) ? chatTitle.scale.x : 1.0;
		var chatTitleW:Float = (chatTitle.textField != null && chatTitle.textField.textWidth > 0)
			? (chatTitle.textField.textWidth * chatTitleSx)
			: (chatTitleStr.length * 9.0);
		_chatKeyAnchorX = rightX + 16 + Math.ceil(chatTitleW) + 8;
		_chatHeaderY = dockY + 7;
		_chatHeaderRightX = rightX + rightW - 14;

		chatKeyCapBg = new FlxSprite(_chatKeyAnchorX, _chatHeaderY);
		chatKeyCapBg.scrollFactor.set();
		chatKeyCapBg.cameras = [camUI];
		add(chatKeyCapBg);

		chatKeyBtnTxt = MiuixUI.makeText(_chatKeyAnchorX, _chatHeaderY, 64, '', 10, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI);
		add(chatKeyBtnTxt);

		emoteKeyLblTxt = MiuixUI.makeText(_chatKeyAnchorX + 46, _chatHeaderY + 2, 72, tr('online_room_emote_title', 'Emote'), 11, 0xCCDCE6F8, true, LEFT, camUI);
		add(emoteKeyLblTxt);

		emoteKeyCapBg = new FlxSprite(_chatKeyAnchorX + 98, _chatHeaderY);
		emoteKeyCapBg.scrollFactor.set();
		emoteKeyCapBg.cameras = [camUI];
		add(emoteKeyCapBg);

		emoteKeyBtnTxt = MiuixUI.makeText(_chatKeyAnchorX + 98, _chatHeaderY, 64, '', 10, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI);
		add(emoteKeyBtnTxt);
		_lastEmoteCapSig = '';

		micKeyCapIcon = loadOnlineIconSprite('mic', 15);
		if (micKeyCapIcon != null)
		{
			micKeyCapIcon.scrollFactor.set();
			micKeyCapIcon.cameras = [camUI];
			add(micKeyCapIcon);
		}

		micKeyCapBg = new FlxSprite(_chatHeaderRightX - 24, _chatHeaderY);
		micKeyCapBg.scrollFactor.set();
		micKeyCapBg.cameras = [camUI];
		add(micKeyCapBg);

		micKeyBtnTxt = MiuixUI.makeText(_chatHeaderRightX - 24, _chatHeaderY, 64, '', 10, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI);
		add(micKeyBtnTxt);

		_lastChatCapSig = '';
		_lastMicCapSig = '';
		refreshChatHeaderKeycaps(false, false);

		// Concept A clean open chat area directly inside frosted glass card (rounded bubbles inside chatBubblesGroup)
		_chatBoxX = rightX + 16;
		_chatBoxY = dockY + 42;
		_chatBoxW = rightW - 32;
		_chatBoxH = dockH - 96;
		chatBubblesGroup = new FlxGroup();
		add(chatBubblesGroup);
		chatFeedTxt = MiuixUI.makeText(rightX + 20, dockY + 44, rightW - 40, '', 11, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI);
		chatFeedTxt.visible = false;
		add(chatFeedTxt);
		chatEmojiGroup = new FlxGroup();
		add(chatEmojiGroup);
		_chatMeasureTxt = new FlxText(0, 0, 0, '', chatFeedTxt.size);
		_chatMeasureTxt.setFormat(chatFeedTxt.font, chatFeedTxt.size, OnlineUiKit.TXT_PRIMARY, LEFT);
		_chatMeasureTxt.bold = chatFeedTxt.bold;

		// Concept A sleek frosted capsule input with inline monochrome emoji + muted-blue ↑ send button
		var rInpY:Float = dockY + dockH - 48;
		var rInpW:Int = rightW - 76;
		var rInpBg = new FlxSprite(rightX + 16, rInpY);
		rInpBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, rInpW, 36, 18,
			OnlineUiKit.isDarkMode ? 0x10FFFFFF : 0x100F172A,
			OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x200F172A, 1.0, 0.02), false, 0, 0, true);
		rInpBg.antialiasing = true;
		rInpBg.scrollFactor.set();
		rInpBg.cameras = [camUI];
		add(rInpBg);

		chatField = OnlineUiKit.themeInput(new MiuixInputField(rightX + 24, rInpY + 1, rInpW - 48, 34, '', tr('online_chat_ph', 'Say something...'), 12, camUI));
		chatField.showBackground = false;
		@:privateAccess
		{
			if (chatField._bgNormal != null) chatField._bgNormal.visible = false;
			if (chatField._bgFocused != null) chatField._bgFocused.visible = false;
		}
		chatField.maxLength = OnlineManager.MAX_CHAT_CHARS;
		chatField.input.androidSendAction = true;
		chatField.onSubmit = sendChatNow;
		add(chatField);

		// subtle monochrome emoji button tucked inside right edge of input capsule
		var emojiToggleX:Float = rightX + 16 + rInpW - 34;
		var emojiToggleY:Float = rInpY + 3;
		var emojiBtn = new MiuixButton(emojiToggleX, emojiToggleY, 30, 30, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.4);
			setEmojiPickerOpen(!_emojiPickerOpen);
		}, 0x00000000, OnlineUiKit.isDarkMode ? 0x1CFFFFFF : 0x140F172A, 0xFFFFFFFF, 15, 12, camUI);
		add(emojiBtn);
		var smileSpr = new FlxSprite(emojiToggleX + 6, emojiToggleY + 6, makeDockIconGraphic('smile', 18, OnlineUiKit.isDarkMode ? 0xDCC3CCE0 : 0xFF475569));
		smileSpr.setGraphicSize(18, 18);
		smileSpr.updateHitbox();
		smileSpr.antialiasing = true;
		smileSpr.scrollFactor.set();
		smileSpr.cameras = [camUI];
		add(smileSpr);

		// calm muted-blue circular ↑ send button
		var rSendBtn = OnlineUiKit.styleModernButton(new MiuixButton(rightX + rightW - 50, rInpY + 1, 34, 34, '', sendChatNow,
			0xEB4A7EC0, 0xFF5D92D4, FlxColor.WHITE, 17, 12, camUI), 0xEB4A7EC0, 0xFF5D92D4, 0x5A8CBAF0, FlxColor.WHITE, 17);
		add(rSendBtn);
		var rArBmp = new BitmapData(28, 28, true, 0x00000000);
		var rArSh = new openfl.display.Shape();
		var rag = rArSh.graphics;
		rag.lineStyle(3.0, 0xFFFFFF, 0.98, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		rag.moveTo(14, 21); rag.lineTo(14, 7.5);
		rag.moveTo(8.5, 13); rag.lineTo(14, 7.5); rag.lineTo(19.5, 13);
		rArBmp.draw(rArSh, null, null, null, null, true);
		var rArSpr = new FlxSprite(rightX + rightW - 40, rInpY + 11);
		rArSpr.loadGraphic(rArBmp, false, 0, 0, true);
		try { rArBmp.dispose(); } catch (_:Dynamic) {}
		rArSpr.setGraphicSize(14, 14);
		rArSpr.updateHitbox();
		rArSpr.antialiasing = true;
		rArSpr.scrollFactor.set();
		rArSpr.cameras = [camUI];
		add(rArSpr);

		// compact floating emoji picker popover (lazy-built on first open so creating a room is instant)
		_emojiPickerPos = {x: rightX + 12, y: dockY + dockH - 130, w: rightW - 24};

		// left-Edge slide-Out players drawer (glued arrow tab on left border -> smooth slide)
		buildRosterDrawer(0, dockY);

		// floating host room settings popover (lazy-built on first open so creating a room is instant)
		_settingsDrawerPos = {x: mainX + 120, w: 560, dockY: dockY};
		buildSettingsChoicePopover();
		buildAsymChartPrompt();

		// character-Click contextual icon menu + floating hover tooltip
		charCtxGroup = new FlxGroup();
		charCtxGroup.visible = false;
		charCtxGroup.active = false;
		add(charCtxGroup);

		charCtxTipBg = OnlineUiKit.makeGlassPanel(0, 0, 140, 26,
			OnlineUiKit.isDarkMode ? 0xF5080C18 : 0xFAFFFFFF, 9,
			OnlineUiKit.isDarkMode ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.ACCENT_BLUE, 1.5, false, camUI);
		charCtxTipBg.visible = false;
		add(charCtxTipBg);
		charCtxTipTxt = MiuixUI.makeText(0, 0, 0, '', 11, OnlineUiKit.isDarkMode ? 0xFFFFFFFF : OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		charCtxTipTxt.wordWrap = false;
		charCtxTipTxt.autoSize = true;
		charCtxTipTxt.borderStyle = OnlineUiKit.isDarkMode ? flixel.text.FlxText.FlxTextBorderStyle.OUTLINE : flixel.text.FlxText.FlxTextBorderStyle.NONE;
		charCtxTipTxt.borderColor = 0xFF04060D;
		charCtxTipTxt.borderSize = 1.2;
		charCtxTipTxt.visible = false;
		add(charCtxTipTxt);

		// bottom floating toast notice
		noticeBg = OnlineUiKit.makeGlassPanel(_ox + 180, FlxG.height - 20, _panelW - 360, 18, roomSurfaceCol(), 9, roomBorderCol(), 1.0, false, camUI);
		noticeBg.visible = false;
		add(noticeBg);
		noticeTxt = MiuixUI.makeText(_ox + 190, FlxG.height - 18, _panelW - 380, '', 10, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, camUI);
		add(noticeTxt);
	}

	static function makeProceduralOnlineIconGraphic(iconName:String, targetSize:Int):FlxGraphic
	{
		var key = '__uli_proc_icon_${iconName}_${targetSize}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var s = Std.int(Math.max(24, targetSize * 2));
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var cx:Float = s * 0.5;
		var cy:Float = s * 0.5;

		switch (iconName)
		{
			case 'hide_skin' | 'show_skin':
				var isHidden = (iconName == 'show_skin');
				var col:Int = isHidden ? 0xFFFDE047 : 0xFFFFFFFF;
				var rw:Float = s * 0.36;
				var rh:Float = s * 0.22;
				// eye contour
				g.lineStyle(s * 0.085, col, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(cx - rw, cy);
				g.curveTo(cx, cy - rh * 1.45, cx + rw, cy);
				g.curveTo(cx, cy + rh * 1.45, cx - rw, cy);
				g.lineStyle();
				// pupil
				g.beginFill(col, 1.0);
				g.drawCircle(cx, cy, s * 0.115);
				g.endFill();
				if (!isHidden)
				{
					// slash across eye = "click to hide skin"
					g.lineStyle(s * 0.12, 0xFF0A0F1E, 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(cx - rw * 0.85, cy + rw * 0.72);
					g.lineTo(cx + rw * 0.85, cy - rw * 0.72);
					g.lineStyle(s * 0.08, 0xFFF87171, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(cx - rw * 0.85, cy + rw * 0.72);
					g.lineTo(cx + rw * 0.85, cy - rw * 0.72);
				}
			case 'stage_hide' | 'stage_show':
				var stageHidden = (iconName == 'stage_show');
				var col:Int = stageHidden ? 0xFFFDE047 : 0xFFE6EEFA;
				var rw:Float = s * 0.36;
				var rh:Float = s * 0.22;
				g.lineStyle(s * 0.08, col, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(cx - rw, cy);
				g.curveTo(cx, cy - rh * 1.45, cx + rw, cy);
				g.curveTo(cx, cy + rh * 1.45, cx - rw, cy);
				g.lineStyle();
				g.beginFill(stageHidden ? col : 0xFF7DD3FC, 0.96);
				g.drawCircle(cx, cy, s * 0.11);
				g.endFill();
				if (stageHidden)
				{
					g.lineStyle(s * 0.11, 0xFF0E121E, 0.95, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.20, s * 0.80);
					g.lineTo(s * 0.80, s * 0.20);
					g.lineStyle(s * 0.075, 0xFFF87171, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.20, s * 0.80);
					g.lineTo(s * 0.80, s * 0.20);
				}
			case 'mic' | 'mic_muted':
				// Sleek Miuix vector condenser mic (replaces tiny pixel-art mic.png / mic_muted.png)
				var mutedMic = (iconName == 'mic_muted');
				var col:Int = mutedMic ? 0xFFE2E8F0 : 0xFFE6EEFA;
				g.beginFill(col, mutedMic ? 0.85 : 0.96);
				g.drawRoundRect(cx - s * 0.14, s * 0.14, s * 0.28, s * 0.42, s * 0.28, s * 0.28);
				g.endFill();
				g.lineStyle(s * 0.085, col, mutedMic ? 0.85 : 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(cx - s * 0.25, s * 0.44);
				g.curveTo(cx - s * 0.25, s * 0.69, cx, s * 0.69);
				g.curveTo(cx + s * 0.25, s * 0.69, cx + s * 0.25, s * 0.44);
				g.moveTo(cx, s * 0.69);
				g.lineTo(cx, s * 0.84);
				g.moveTo(cx - s * 0.16, s * 0.84);
				g.lineTo(cx + s * 0.16, s * 0.84);
				if (mutedMic)
				{
					g.lineStyle(s * 0.11, 0xFF0E121E, 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.18, s * 0.18);
					g.lineTo(s * 0.82, s * 0.82);
					g.lineStyle(s * 0.08, 0xFFF87171, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.18, s * 0.18);
					g.lineTo(s * 0.82, s * 0.82);
				}
			case 'team':
				// Sleek Miuix vector swap arrows (replaces blocky pixel-art team icon)
				var lw:Float = s * 0.085;
				g.lineStyle(lw, 0xFF60B2FF, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(s * 0.20, s * 0.36);
				g.lineTo(s * 0.78, s * 0.36);
				g.moveTo(s * 0.62, s * 0.22);
				g.lineTo(s * 0.78, s * 0.36);
				g.lineTo(s * 0.62, s * 0.50);
				g.lineStyle(lw, 0xFFF472B6, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(s * 0.80, s * 0.64);
				g.lineTo(s * 0.22, s * 0.64);
				g.moveTo(s * 0.38, s * 0.50);
				g.lineTo(s * 0.22, s * 0.64);
				g.lineTo(s * 0.38, s * 0.78);
			case 'sfx_on' | 'sfx_off':
				var mutedSfx = (iconName == 'sfx_off');
				var spCol:Int = mutedSfx ? 0xFFFBBF24 : 0xFF38BDF8;
				g.beginFill(spCol, 1.0);
				g.moveTo(s * 0.18, s * 0.39);
				g.lineTo(s * 0.34, s * 0.39);
				g.lineTo(s * 0.52, s * 0.23);
				g.lineTo(s * 0.52, s * 0.77);
				g.lineTo(s * 0.34, s * 0.61);
				g.lineTo(s * 0.18, s * 0.61);
				g.endFill();
				g.lineStyle(s * 0.075, spCol, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				g.moveTo(s * 0.62, s * 0.36);
				g.curveTo(s * 0.71, s * 0.50, s * 0.62, s * 0.64);
				g.lineStyle(s * 0.075, spCol, 0.82, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				g.moveTo(s * 0.72, s * 0.26);
				g.curveTo(s * 0.85, s * 0.50, s * 0.72, s * 0.74);
				if (mutedSfx)
				{
					g.lineStyle(s * 0.12, 0xFF0A0F1E, 0.95, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.16, s * 0.82);
					g.lineTo(s * 0.84, s * 0.18);
					g.lineStyle(s * 0.075, 0xFFF87171, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					g.moveTo(s * 0.16, s * 0.82);
					g.lineTo(s * 0.84, s * 0.18);
				}
			case 'add_friend' | 'remove_friend':
				var isRem = (iconName == 'remove_friend');
				var pCol:Int = isRem ? 0xFFE2E8F0 : 0xFFE6EEFA;
				var bCol:Int = isRem ? 0xFFF87171 : 0xFF60A5FA;
				// head
				g.beginFill(pCol, 0.96);
				g.drawCircle(s * 0.40, s * 0.34, s * 0.14);
				// shoulders
				g.moveTo(s * 0.16, s * 0.78);
				g.curveTo(s * 0.16, s * 0.54, s * 0.40, s * 0.54);
				g.curveTo(s * 0.64, s * 0.54, s * 0.64, s * 0.78);
				g.lineTo(s * 0.16, s * 0.78);
				g.endFill();
				// plus / cross badge
				g.lineStyle(s * 0.085, bCol, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				if (isRem)
				{
					g.moveTo(s * 0.66, s * 0.32);
					g.lineTo(s * 0.86, s * 0.52);
					g.moveTo(s * 0.86, s * 0.32);
					g.lineTo(s * 0.66, s * 0.52);
				}
				else
				{
					g.moveTo(s * 0.76, s * 0.28);
					g.lineTo(s * 0.76, s * 0.54);
					g.moveTo(s * 0.63, s * 0.41);
					g.lineTo(s * 0.89, s * 0.41);
				}
			case 'pass_dj':
				// minimalist disc + up-right handoff arrow
				g.lineStyle(s * 0.08, 0xFFE6EEFA, 0.94, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				g.drawCircle(s * 0.45, s * 0.52, s * 0.29);
				g.lineStyle();
				g.beginFill(0xFF34D399, 1.0);
				g.drawCircle(s * 0.45, s * 0.52, s * 0.095);
				g.endFill();
				// arrow top-right
				g.lineStyle(s * 0.12, 0xFF0E1320, 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(s * 0.60, s * 0.40);
				g.lineTo(s * 0.84, s * 0.18);
				g.moveTo(s * 0.66, s * 0.18);
				g.lineTo(s * 0.84, s * 0.18);
				g.lineTo(s * 0.84, s * 0.36);
				g.lineStyle(s * 0.08, 0xFF34D399, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(s * 0.60, s * 0.40);
				g.lineTo(s * 0.84, s * 0.18);
				g.moveTo(s * 0.66, s * 0.18);
				g.lineTo(s * 0.84, s * 0.18);
				g.lineTo(s * 0.84, s * 0.36);
			case 'kick':
				// sleek exit doorway + arrow
				g.lineStyle(s * 0.08, 0xFFFBBF24, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(s * 0.50, s * 0.22);
				g.lineTo(s * 0.24, s * 0.22);
				g.lineTo(s * 0.24, s * 0.78);
				g.lineTo(s * 0.50, s * 0.78);
				g.moveTo(s * 0.42, s * 0.50);
				g.lineTo(s * 0.80, s * 0.50);
				g.moveTo(s * 0.64, s * 0.34);
				g.lineTo(s * 0.80, s * 0.50);
				g.lineTo(s * 0.64, s * 0.66);
			case 'ban':
				// crisp thin slash circle
				g.lineStyle(s * 0.085, 0xFFF87171, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				g.drawCircle(cx, cy, s * 0.31);
				g.moveTo(cx - s * 0.22, cy + s * 0.22);
				g.lineTo(cx + s * 0.22, cy - s * 0.22);
			case 'report':
				// sleek thin rounded warning triangle
				g.lineStyle(s * 0.08, 0xFFFCD34D, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				g.moveTo(cx, s * 0.19);
				g.lineTo(s * 0.83, s * 0.79);
				g.lineTo(s * 0.17, s * 0.79);
				g.lineTo(cx, s * 0.19);
				g.moveTo(cx, s * 0.42);
				g.lineTo(cx, s * 0.59);
				g.lineStyle();
				g.beginFill(0xFFFCD34D, 1.0);
				g.drawCircle(cx, s * 0.70, s * 0.048);
				g.endFill();
			default:
				return null;
		}
		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	function loadOnlineIconSprite(iconName:String, targetSize:Int):FlxSprite
	{
		var g:FlxGraphic = makeProceduralOnlineIconGraphic(iconName, targetSize);
		if (g == null) g = Paths.image('online/icons/' + iconName);
		if (g == null || !Paths.isGraphicValid(g)) return null;
		var spr = new FlxSprite(0, 0, g);
		spr.antialiasing = true;
		spr.setGraphicSize(targetSize, targetSize);
		spr.updateHitbox();
		spr.scrollFactor.set();
		spr.cameras = [camUI];
		return spr;
	}

	static function makePlayersSliderTabGraphic(w:Int, h:Int, hovered:Bool, isOpen:Bool):FlxGraphic
	{
		var key = '__uli_players_tab_v4_${w}x${h}_${hovered ? 1 : 0}_${isOpen ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		var bw:Float = w - 2;
		var bh:Float = h - 4;
		var r = 16.0;

		// Sleek frosted dark slate glass matching the Players drawer
		var m = new openfl.geom.Matrix();
		m.createGradientBox(bw, bh, Math.PI * 0.5, 0, 2);
		g.beginGradientFill(
			openfl.display.GradientType.LINEAR,
			[hovered ? 0x263146 : 0x1A2030, hovered ? 0x1B2234 : 0x121622],
			[hovered ? 0.90 : 0.84, hovered ? 0.86 : 0.78],
			[0, 255], m
		);
		g.drawRoundRectComplex(0, 2, bw, bh, 0, r, 0, r);
		g.endFill();

		// Subtle glass rim (no harsh solid border)
		var rimCol:Int = hovered ? 0x60A5FA : 0xFFFFFF;
		g.lineStyle(1.1, rimCol, hovered ? 0.65 : 0.28);
		g.drawRoundRectComplex(-1, 2, bw + 1, bh, 0, r, 0, r);
		g.lineStyle();

		// Soft translucent counter pill inside bottom
		var pillW:Float = bw - 10;
		var pillH = 22.0;
		var pillX = 4.0;
		var pillY = bh - pillH - 10.0;
		g.beginFill(0xFFFFFF, hovered ? 0.16 : 0.10);
		g.drawRoundRect(pillX, pillY, pillW, pillH, 11, 11);
		g.endFill();
		g.lineStyle(0.9, 0xFFFFFF, 0.16);
		g.drawRoundRect(pillX, pillY, pillW, pillH, 11, 11);

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makePlayersSliderChevronGraphic(isOpen:Bool):FlxGraphic
	{
		var key = '__uli_players_chev_v4_${isOpen ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var sz = 28;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		g.lineStyle(2.1, 0xE8F0FF, 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		if (isOpen)
		{
			g.moveTo(17.0, 8.0);
			g.lineTo(10.5, 14.0);
			g.lineTo(17.0, 20.0);
		}
		else
		{
			g.moveTo(11.0, 8.0);
			g.lineTo(17.5, 14.0);
			g.lineTo(11.0, 20.0);
		}

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	function makeRosterText(x:Float, y:Float, w:Float, str:String, sz:Int, col:Int, bold:Bool = false, ?align:FlxTextAlign):FlxText
	{
		var t = new FlxText(x, y, w, str, sz);
		t.setFormat(Paths.font(bold ? 'loadScreenBold.ttf' : 'loadScreen.ttf'), sz, col, align != null ? align : LEFT);
		t.antialiasing = true;
		t.scrollFactor.set();
		t.cameras = [camUI];
		return t;
	}

	function refreshPlayersSliderTabVisuals()
	{
		if (rosterEdgeTabBg != null)
			rosterEdgeTabBg.loadGraphic(makePlayersSliderTabGraphic(ROSTER_TAB_W, ROSTER_TAB_H, _rosterTabHovered, _rosterOpen));
		if (rosterEdgeArrowSpr != null)
			rosterEdgeArrowSpr.loadGraphic(makePlayersSliderChevronGraphic(_rosterOpen));
	}

	function buildRosterDrawer(rx:Float, dockY:Float)
	{
		var rw:Int = ROSTER_DRAWER_W;
		var rh:Int = ROSTER_DRAWER_H;
		var ry:Float = ROSTER_DRAWER_Y;

		_rosterSlideX = -rw;
		_rosterTargetX = -rw;

		rosterSlideGroup = new flixel.group.FlxSpriteGroup(_rosterSlideX, 0);
		rosterSlideGroup.scrollFactor.set();
		rosterSlideGroup.cameras = [camUI];
		add(rosterSlideGroup);

		rosterDrawerGroup = new FlxGroup();
		add(rosterDrawerGroup);

		var panelBg = new FlxSprite(0, ry);
		panelBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, rw, rh, 22,
			OnlineUiKit.isDarkMode ? 0xD2121622 : 0xE8FFFFFF,
			OnlineUiKit.isDarkMode ? 0x56FFFFFF : 0x2E000000, 1.15, 0.11), false, 0, 0, true);
		panelBg.antialiasing = true;
		panelBg.scrollFactor.set();
		panelBg.cameras = [camUI];
		rosterSlideGroup.add(panelBg);
		rosterSlideGroup.add(OnlineUiKit.makeDivider(14, ry + 42, rw - 28, OnlineUiKit.isDarkMode ? 0x26FFFFFF : roomBorderCol(), camUI));

		rosterTitleTxt = makeRosterText(16, ry + 11, 140, tr('online_players_title', 'Players'), 16, OnlineUiKit.TXT_PRIMARY, true, LEFT);
		rosterSlideGroup.add(rosterTitleTxt);

		rosterSlideGroup.add(OnlineUiKit.makeGlassPanel(142, ry + 11, 58, 22, OnlineUiKit.isDarkMode ? 0x24FFFFFF : roomInsetCol(), 11, OnlineUiKit.isDarkMode ? 0x38FFFFFF : roomBorderCol(), 1.0, false, camUI));
		rosterCountTxt = makeRosterText(142, ry + 14, 58, '1/8', 11, OnlineUiKit.ACCENT_BLUE_TXT, true, CENTER);
		rosterSlideGroup.add(rosterCountTxt);

		var tabW:Int = ROSTER_TAB_W;
		var tabH:Int = ROSTER_TAB_H;
		var tabY:Float = ry + Math.floor((rh - tabH) * 0.5);
		rosterEdgeTabBg = new FlxSprite(rw - 2, tabY, makePlayersSliderTabGraphic(tabW, tabH, false, false));
		rosterEdgeTabBg.antialiasing = true;
		rosterEdgeTabBg.scrollFactor.set();
		rosterEdgeTabBg.cameras = [camUI];
		rosterSlideGroup.add(rosterEdgeTabBg);

		rosterEdgeArrowSpr = new FlxSprite(rw - 2 + Math.floor((tabW - 2 - 28) * 0.5), tabY + 62, makePlayersSliderChevronGraphic(false));
		rosterEdgeArrowSpr.antialiasing = true;
		rosterEdgeArrowSpr.scrollFactor.set();
		rosterEdgeArrowSpr.cameras = [camUI];
		rosterSlideGroup.add(rosterEdgeArrowSpr);

		rosterEdgeCountTxt = makeRosterText(rw + 2, tabY + tabH - 31, tabW - 12, '1/8', 10, 0xFFEAF2FF, true, CENTER);
		rosterSlideGroup.add(rosterEdgeCountTxt);

		rosterGroup = new flixel.group.FlxSpriteGroup(0, 0);
		rosterGroup.scrollFactor.set();
		rosterGroup.cameras = [camUI];
		rosterSlideGroup.add(rosterGroup);

		spectatorsTxt = makeRosterText(14, ry + rh - 22, rw - 28, '', 10, OnlineUiKit.TXT_MUTED, false, LEFT);
		rosterSlideGroup.add(spectatorsTxt);

		setRosterDrawerOpen(false);
	}

	function setRosterDrawerOpen(open:Bool)
	{
		_rosterOpen = open;
		if (_rosterOpen)
		{
			if (_settingsOpen) setSettingsDrawerOpen(false);
			closePlayerContextMenu();
		}
		_rosterTargetX = _rosterOpen ? 0.0 : -ROSTER_DRAWER_W;
		refreshPlayersSliderTabVisuals();
	}

	function setEmojiPickerOpen(open:Bool)
	{
		if (open && !_emojiPickerBuilt && _emojiPickerPos != null)
		{
			_emojiPickerBuilt = true;
			buildEmojiPicker(_emojiPickerPos.x, _emojiPickerPos.y, _emojiPickerPos.w);
		}
		_emojiPickerOpen = open;
		if (emojiPickerGroup != null)
		{
			emojiPickerGroup.visible = open;
			emojiPickerGroup.active = open;
		}
	}

	function buildEmojiPicker(px:Float, py:Float, pw:Int)
	{
		emojiPickerGroup = new FlxGroup();
		add(emojiPickerGroup);

		var ph = 84;
		emojiPickerGroup.add(OnlineUiKit.makeGlassPanel(px, py, pw, ph, roomSurfaceCol(), 16, roomBorderCol(), 1.0, false, camUI));

		var cols = 6;
		var gap = 5;
		var cellW = Std.int(Math.floor((pw - 16 - gap * (cols - 1)) / cols));
		var cellH = 32;
		var startX:Float = px + Math.floor((pw - (cellW * cols + gap * (cols - 1))) * 0.5);

		for (idx in 0...OnlineEmojiUtil.EMOJIS.length)
		{
			var em = OnlineEmojiUtil.EMOJIS[idx];
			var col:Int = idx % cols;
			var row = Std.int(idx / cols);
			var cx:Float = startX + col * (cellW + gap);
			var cy:Float = py + 8 + row * (cellH + gap);

			var eb = new MiuixButton(cx, cy, cellW, cellH, '', function()
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				if (chatField != null && chatField.text.trim().length > 0)
				{
					chatField.text = chatField.text + ' ' + em.code;
				}
				else
				{
					OnlineManager.sendChat(em.code);
					setEmojiPickerOpen(false);
				}
			}, roomInsetCol(), roomHoverCol(), FlxColor.WHITE, 9, 10, camUI);
			emojiPickerGroup.add(eb);

			var eg = OnlineEmojiUtil.getEmojiGraphic(em.id, 22);
			if (eg != null)
			{
				var es = new FlxSprite(cx + Math.floor((cellW - 22) * 0.5), cy + Math.floor((cellH - 22) * 0.5), eg);
				es.scrollFactor.set();
				es.cameras = [camUI];
				emojiPickerGroup.add(es);
			}
		}

		setEmojiPickerOpen(false);
	}

	function buildSettingsDrawer(midX:Float, midW:Int, dockY:Float)
	{
		settingsDrawerGroup = new FlxGroup();
		add(settingsDrawerGroup);

		// clean, streamlined room settings drawer
		var dw:Int = midW;
		var dh = 342;
		var dx:Float = midX;
		var dy:Float = dockY - dh - 8;
		var pad = 16;
		var halfGap = 10;
		var colW = Std.int((dw - pad * 2 - halfGap) * 0.5);

		var drBg = new FlxSprite(dx, dy);
		drBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, dw, dh, 24,
			OnlineUiKit.isDarkMode ? 0xD8121622 : 0xECFFFFFF,
			OnlineUiKit.isDarkMode ? 0x5AFFFFFF : 0x30000000, 1.2, 0.11), false, 0, 0, true);
		drBg.antialiasing = true;
		drBg.scrollFactor.set();
		drBg.cameras = [camUI];
		settingsDrawerGroup.add(drBg);
		settingsDrawerGroup.add(MiuixUI.makeText(dx + pad, dy + 10, dw - 110, tr('online_drawer_title', 'Room Settings'), 18, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));

		var closeDrawerBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(dx + dw - 84, dy + 8, 68, 28, tr('online_done_btn', 'Done'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
			setSettingsDrawerOpen(false);
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 10, 11, camUI), 10);
		settingsDrawerGroup.add(closeDrawerBtn);

		// row 1: win condition + custom skins
		var r1Y:Float = dy + 48;
		winCondBtn = new MiuixButton(dx + pad, r1Y, colW, 32, 'Win: Score', function()
		{
			var r = OnlineManager.room;
			if (r == null) return;
			var cur = r.winCondition != null ? r.winCondition : 'score';
			var next = (cur == 'score') ? 'accuracy' : (cur == 'accuracy' ? 'misses' : 'score');
			OnlineManager.updateRoomSettings(null, null, null, null, null, null, next, null, null);
			showNotice('Win Condition: ' + formatWinCondLabel(next), OnlineUiKit.ACCENT_CYAN);
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_TXT, 10, 11, camUI);
		settingsDrawerGroup.add(winCondBtn);

		skinsAllowBtn = new MiuixButton(dx + pad + colW + halfGap, r1Y, colW, 32, 'Custom Skins: ON', function()
		{
			if (OnlineManager.room != null) OnlineManager.updateRoomSettings(null, null, null, null, null, !OnlineManager.room.allowSkins);
		}, roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY, 10, 11, camUI);
		settingsDrawerGroup.add(skinsAllowBtn);

		// row 2: team mode + modcharts
		var r2Y:Float = r1Y + 38;
		sideModeBtn = new MiuixButton(dx + pad, r2Y, colW, 32, 'Team: Free Choice', function()
		{
			if (OnlineManager.room != null)
			{
				var curSide:String = OnlineManager.getRoomSideMode(OnlineManager.room);
				var nextSide:String = switch (curSide)
				{
					case 'auto': 'bf';
					case 'bf': 'dad';
					default: 'auto';
				};
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, null, null, nextSide);
				switch (nextSide)
				{
					case 'bf':
						showNotice('Team Mode: Duet Right — everyone plays the right (BF) chart.', OnlineUiKit.ACCENT_BLUE_TXT);
					case 'dad':
						showNotice('Team Mode: Duet Left — everyone plays the left (Dad) chart.', OnlineUiKit.ACCENT_AMBER_TXT);
					default:
						showNotice('Team Mode: Free Choice — players choose their own team.', OnlineUiKit.ACCENT_CYAN);
				}
			}
		}, roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY, 10, 11, camUI);
		settingsDrawerGroup.add(sideModeBtn);

		modchartsBtn = new MiuixButton(dx + pad + colW + halfGap, r2Y, colW, 32, 'Modchart: Fair play', function()
		{
			if (OnlineManager.room != null)
			{
				var r = OnlineManager.room;
				var curOff = (r.disableModcharts == true);
				var curFair = (!curOff && r.fairPlayLock == true);
				// 3-state cycle: fair play -> on -> off -> fair play
				var nextDis:Bool;
				var nextFair:Bool;
				if (curFair)
				{
					nextDis = false;
					nextFair = false;
					showNotice(tr('online_notice_mc_on', 'Modchart: On (full modcharts enabled).'), OnlineUiKit.ACCENT_CYAN);
				}
				else if (!curOff)
				{
					nextDis = true;
					nextFair = false;
					showNotice(tr('online_notice_mc_off', 'Modchart: Off for this room.'), OnlineUiKit.ACCENT_AMBER_TXT);
				}
				else
				{
					nextDis = false;
					nextFair = true;
					showNotice(tr('online_notice_mc_fair', 'Modchart: Fair play (keeps notes visible).'), OnlineUiKit.ACCENT_GREEN_TXT);
				}
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, nextDis, null, nextFair);
			}
		}, OnlineUiKit.ACCENT_GREEN_BG, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_TXT, 10, 11, camUI);
		settingsDrawerGroup.add(modchartsBtn);

		// row 3: shaders policy + stream optimization
		var r3Y:Float = r2Y + 38;
		shadersRuleBtn = new MiuixButton(dx + pad, r3Y, colW, 32, 'Shaders: User Choice', function()
		{
			if (OnlineManager.room != null)
			{
				var curPol:String = OnlineManager.getRoomShadersPolicy(OnlineManager.room);
				var nextPol:String = switch (curPol)
				{
					case 'user': 'on';
					case 'on': 'off';
					default: 'user';
				};
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, nextPol == 'off', null, nextPol);
				switch (nextPol)
				{
					case 'on':
						showNotice('Shaders forced ON for everyone in this room.', OnlineUiKit.ACCENT_GREEN_TXT);
					case 'off':
						showNotice('Shaders forced OFF for everyone in this room.', OnlineUiKit.ACCENT_AMBER_TXT);
					default:
						showNotice('Shaders set to User Choice (each player uses their own setting).', OnlineUiKit.ACCENT_CYAN);
				}
			}
		}, roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY, 10, 11, camUI);
		settingsDrawerGroup.add(shadersRuleBtn);

		streamOptBtn = new MiuixButton(dx + pad + colW + halfGap, r3Y, colW, 32, tr('online_room_opt_lite', 'Stream: Fast (Lite)'), function()
		{
			var r = OnlineManager.room;
			if (r == null) return;
			var curOpt = r.streamOptimized == true;
			var curExt = curOpt && OnlineManager.isStreamOptExtreme();
			var nextOpt = true;
			var nextExt = false;
			if (!curOpt) { nextOpt = true; nextExt = false; }
			else if (!curExt) { nextOpt = true; nextExt = true; }
			else { nextOpt = false; nextExt = false; }
			OnlineManager.updateRoomSettings(null, null, null, nextOpt, null, null, null, null, null, null, null, null, nextExt);
			var noticeTxt:String = !nextOpt
				? tr('online_notice_opt_off', 'Stream Opt: OFF (Not Recommended)')
				: (nextExt ? tr('online_notice_opt_ext', 'Stream Opt: Extreme') : tr('online_notice_opt_lite', 'Stream Opt: Lite (Recommended)'));
			showNotice(noticeTxt, nextExt ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_CYAN);
			if (OnlineManager.isSongProvider() && r.song != null && r.song.length > 0 && !r.isBaseSong && r.modFolder != null && r.modFolder.length > 0)
				OnlineManager.selectSong(r.song, r.songPath, r.diff, r.diffList, r.modFolder, r.modTitle, r.weekName, r.syncMode, nextOpt, r.isCodename, nextExt, OnlineManager.resolveRoomVoiceTrack(r));
		}, OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_TXT, 10, 10, camUI);
		settingsDrawerGroup.add(streamOptBtn);

		// row 4: sync mode (left col) + red MUTE all toggle (right col)
		var r4Y:Float = r3Y + 38;
		fairPlayBtn = null;
		syncModeBtn = new MiuixButton(dx + pad, r4Y, colW, 32, tr('online_drawer_sync_song', 'Sync: Song Only'), function()
		{
			var r = OnlineManager.room;
			if (r == null) return;
			showNotice(tr('online_notice_sync_song', 'Sync: Song Only — fast transfer of just the selected song.'), OnlineUiKit.ACCENT_CYAN);
		}, roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY, 10, 11, camUI);
		settingsDrawerGroup.add(syncModeBtn);

		drawerMuteAllBtn = new MiuixButton(dx + pad + colW + halfGap, r4Y, colW, 32, tr('online_mute_all_btn', 'MUTE ALL'), function()
		{
			onToggleMuteAllPressed();
		}, 0xFFDC2626, 0xFFEF4444, 0xFFFFFFFF, 10, 11, camUI);
		settingsDrawerGroup.add(drawerMuteAllBtn);

		// row 5: notes only mode (full width after removing Transfer: Link toggle)
		var r5Y:Float = r4Y + 38;
		notesOnlyBtn = new MiuixButton(dx + pad, r5Y, dw - pad * 2, 32, tr('online_drawer_notes_only_off', 'Notes Only: OFF'), function()
		{
			if (OnlineManager.room != null)
			{
				var nextNotesOnly = !(OnlineManager.room.notesOnly == true);
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, null, null, null, nextNotesOnly);
				showNotice(nextNotesOnly
					? tr('online_notice_notes_only_on', 'Notes Only: ON — black background, notes, special notes & modcharts only (no stage, characters or HUD).')
					: tr('online_notice_notes_only_off', 'Notes Only: OFF — normal stage, characters and HUD restored.'),
					nextNotesOnly ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.TXT_PRIMARY);
			}
		}, roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY, 10, 11, camUI);
		settingsDrawerGroup.add(notesOnlyBtn);

		// row 6: live room password
		settingsDrawerGroup.add(OnlineUiKit.makeDivider(dx + pad, r5Y + 38, dw - pad * 2, OnlineUiKit.BORDER_SUBTLE, camUI));
		var r6LblY:Float = r5Y + 44;
		settingsDrawerGroup.add(MiuixUI.makeText(dx + pad, r6LblY, 200, 'ROOM PASSWORD', 9, OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		roomPassStateTxt = MiuixUI.makeText(dx + dw - pad - 140, r6LblY, 140, 'OPEN', 9, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, camUI);
		settingsDrawerGroup.add(roomPassStateTxt);

		var r6Y:Float = r6LblY + 16;
		var passBtnW = 66;
		var clearBtnW = 66;
		var passFieldW:Int = dw - pad * 2 - passBtnW - clearBtnW - 14;
		function applyRoomPasswordNow()
		{
			if (OnlineManager.room == null) return;
			var nextPass:String = roomPassField != null ? roomPassField.text.trim().substr(0, 24) : '';
			if (roomPassField != null && roomPassField.input != null && PsychUIInputText.focusOn == roomPassField.input)
				PsychUIInputText.focusOn = null;
			OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, nextPass);
			if (roomPassField != null) roomPassField.text = '';
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			showNotice(nextPass.length > 0 ? 'Room password updated.' : 'Room password removed (room is open).', OnlineUiKit.ACCENT_GREEN_TXT);
		}
		roomPassField = OnlineUiKit.styleGameInput(new MiuixInputField(dx + pad, r6Y, passFieldW, 32, '', 'Set or change password...', 12, camUI));
		roomPassField.maxLength = 24;
		roomPassField.onSubmit = applyRoomPasswordNow;
		settingsDrawerGroup.add(roomPassField);

		roomPassSetBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(dx + pad + passFieldW + 7, r6Y, passBtnW, 32, 'Save', applyRoomPasswordNow,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 10, 11, camUI), 10);
		settingsDrawerGroup.add(roomPassSetBtn);

		roomPassClearBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(dx + pad + passFieldW + passBtnW + 14, r6Y, clearBtnW, 32, 'Clear', function()
		{
			if (OnlineManager.room == null) return;
			if (roomPassField != null)
			{
				roomPassField.text = '';
				if (roomPassField.input != null && PsychUIInputText.focusOn == roomPassField.input)
					PsychUIInputText.focusOn = null;
			}
			OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, '');
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			showNotice('Room password cleared (open room).', OnlineUiKit.ACCENT_AMBER_TXT);
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED_TXT, 10, 11, camUI), 10);
		settingsDrawerGroup.add(roomPassClearBtn);

		// style all rule toggle buttons in the drawer with Miuix secondary squircle pills
		for (btn in [winCondBtn, skinsAllowBtn, modchartsBtn, shadersRuleBtn, sideModeBtn, streamOptBtn, fairPlayBtn, syncModeBtn, notesOnlyBtn])
		{
			if (btn != null)
				OnlineUiKit.styleMiuixSecondary(btn, 10);
		}
		refreshMuteAllButtons();

		settingsDrawerGroup.visible = false;
		settingsDrawerGroup.active = false;
	}

	function buildSettingsChoicePopover()
	{
		settingsChoiceGroup = new FlxGroup();
		add(settingsChoiceGroup);

		var cw = 252;
		var ch:Int = OnlineManager.isLanMode ? 396 : 348;
		var cx:Float = _ox + _panelW - cw;
		var cy:Float = _oy + 52;

		var scBg = new FlxSprite(cx, cy);
		scBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, cw, ch, 22,
			OnlineUiKit.isDarkMode ? 0xD8121622 : 0xECFFFFFF,
			OnlineUiKit.isDarkMode ? 0x5AFFFFFF : 0x30000000, 1.2, 0.11), false, 0, 0, true);
		scBg.antialiasing = true;
		scBg.scrollFactor.set();
		scBg.cameras = [camUI];
		settingsChoiceGroup.add(scBg);

		settingsChoiceRoomBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + 12, cy + 12, cw - 24, 38, tr('online_room_settings_choice', 'Room Settings'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			setSettingsChoiceOpen(false);
			if (!OnlineManager.isHost())
			{
				showNotice(tr('online_host_only_room_settings', 'Only the Room Host can change Room Settings.'), OnlineUiKit.ACCENT_AMBER_TXT);
				return;
			}
			setSettingsDrawerOpen(true);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, camUI), 12);
		settingsChoiceGroup.add(settingsChoiceRoomBtn);

		settingsChoiceGameBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(cx + 12, cy + 56, cw - 24, 38, tr('online_game_settings_choice', 'Game Settings'), function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			setSettingsChoiceOpen(false);
			setSettingsDrawerOpen(false);
			options.OptionsState.onPlayState = false;
			options.OptionsState.onOnlineRoom = true;
			MusicBeatState.switchState(new options.OptionsState());
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 12, camUI), 12);
		settingsChoiceGroup.add(settingsChoiceGameBtn);

		// voice audio controls
		settingsChoiceGroup.add(OnlineUiKit.makeDivider(cx + 12, cy + 102, cw - 24, OnlineUiKit.BORDER_SUBTLE, camUI));

		var micRowY:Float = cy + 110;
		settingsChoiceGroup.add(MiuixUI.makeText(cx + 14, micRowY, 130, tr('online_mic_boost_lbl', 'MIC BOOST'), 10, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI));
		settingsMicGainValTxt = MiuixUI.makeText(cx + cw - 114, micRowY, 100, '100%', 10, OnlineUiKit.ACCENT_CYAN, true, RIGHT, camUI);
		settingsChoiceGroup.add(settingsMicGainValTxt);

		var barW:Int = cw - 24 - 64;
		var barX:Float = cx + 12 + 32;
		var micBarY:Float = micRowY + 21;
		var micTrack = OnlineUiKit.makeGlassPanel(barX, micBarY + 5, barW, 12, roomInsetCol(), 6, roomBorderCol(), 1.0, false, camUI);
		settingsChoiceGroup.add(micTrack);
		settingsMicGainFill = new FlxSprite(barX + 2, micBarY + 7).makeGraphic(1, 8, 0xFF34D8FF);
		settingsMicGainFill.origin.set(0, 0);
		settingsMicGainFill.scrollFactor.set();
		settingsMicGainFill.cameras = [camUI];
		settingsChoiceGroup.add(settingsMicGainFill);

		function refreshVoicePopoverControls()
		{
			var g:Float = OnlineVoiceChat.getMicGain();
			var pct = Math.round(g * 100.0);
			if (settingsMicGainValTxt != null)
			{
				settingsMicGainValTxt.text = pct > 100 ? (pct + '% (LIM)') : (pct + '%');
				settingsMicGainValTxt.color = pct > 200 ? OnlineUiKit.ACCENT_AMBER_TXT : (pct > 100 ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.TXT_PRIMARY);
			}
			if (settingsMicGainFill != null)
			{
				var t = Math.max(0.0, Math.min(1.0, (g - 0.5) / 2.5));
				settingsMicGainFill.scale.x = Math.max(2.0, (barW - 2) * t);
				settingsMicGainFill.color = pct > 200 ? 0xFFF59E0B : OnlineUiKit.ACCENT_BLUE;
			}
			var vv = Math.max(0.0, Math.min(1.5, ClientPrefs.data.onlineVoiceVolume));
			var vPct = Math.round(vv * 100.0);
			if (settingsVoiceVolValTxt != null)
			{
				settingsVoiceVolValTxt.text = vPct + '%';
				settingsVoiceVolValTxt.color = vPct == 0 ? OnlineUiKit.ACCENT_RED_TXT : OnlineUiKit.ACCENT_GREEN_TXT;
			}
			if (settingsVoiceVolFill != null)
			{
				var vt = Math.max(0.0, Math.min(1.0, vv / 1.5));
				settingsVoiceVolFill.scale.x = Math.max(2.0, (barW - 2) * vt);
			}
		}

		var micDecBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + 12, micBarY, 26, 22, '-', function()
		{
			var nextG = Math.round((OnlineVoiceChat.getMicGain() - 0.25) * 100.0) / 100.0;
			OnlineVoiceChat.setMicGain(nextG);
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
			refreshVoicePopoverControls();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 13, camUI), 8);
		settingsChoiceGroup.add(micDecBtn);

		var micIncBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + cw - 38, micBarY, 26, 22, '+', function()
		{
			var nextG = Math.round((OnlineVoiceChat.getMicGain() + 0.25) * 100.0) / 100.0;
			OnlineVoiceChat.setMicGain(nextG);
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
			refreshVoicePopoverControls();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 13, camUI), 8);
		settingsChoiceGroup.add(micIncBtn);

		settingsChoiceGroup.add(MiuixUI.makeText(cx + 14, micBarY + 26, cw - 28, tr('online_mic_boost_hint', 'Boosts quiet mics up to 300% with auto-limiter.'), 8, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));

		// voice output volume (0%.. 150%)
		var volRowY:Float = micBarY + 46;
		settingsChoiceGroup.add(MiuixUI.makeText(cx + 14, volRowY, 130, tr('online_voice_vol_lbl', 'VOICE VOLUME'), 10, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI));
		settingsVoiceVolValTxt = MiuixUI.makeText(cx + cw - 114, volRowY, 100, '90%', 10, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, camUI);
		settingsChoiceGroup.add(settingsVoiceVolValTxt);

		var volBarY:Float = volRowY + 21;
		var volTrack = OnlineUiKit.makeGlassPanel(barX, volBarY + 5, barW, 12, roomInsetCol(), 6, roomBorderCol(), 1.0, false, camUI);
		settingsChoiceGroup.add(volTrack);
		settingsVoiceVolFill = new FlxSprite(barX + 2, volBarY + 7).makeGraphic(1, 8, OnlineUiKit.ACCENT_GREEN);
		settingsVoiceVolFill.origin.set(0, 0);
		settingsVoiceVolFill.scrollFactor.set();
		settingsVoiceVolFill.cameras = [camUI];
		settingsChoiceGroup.add(settingsVoiceVolFill);

		var volDecBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + 12, volBarY, 26, 22, '-', function()
		{
			var nextV = Math.max(0.0, Math.min(1.5, Math.round((ClientPrefs.data.onlineVoiceVolume - 0.15) * 100.0) / 100.0));
			ClientPrefs.data.onlineVoiceVolume = nextV;
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
			refreshVoicePopoverControls();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 13, camUI), 8);
		settingsChoiceGroup.add(volDecBtn);

		var volIncBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + cw - 38, volBarY, 26, 22, '+', function()
		{
			var nextV = Math.max(0.0, Math.min(1.5, Math.round((ClientPrefs.data.onlineVoiceVolume + 0.15) * 100.0) / 100.0));
			ClientPrefs.data.onlineVoiceVolume = nextV;
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
			refreshVoicePopoverControls();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 13, camUI), 8);
		settingsChoiceGroup.add(volIncBtn);

		settingsChoiceMuteAllBtn = new MiuixButton(cx + 12, volBarY + 32, cw - 24, 34, tr('online_mute_all_btn', 'MUTE ALL'), function()
		{
			onToggleMuteAllPressed();
		}, OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 10, 11, camUI);
		settingsChoiceGroup.add(settingsChoiceMuteAllBtn);

		var charSfxBtn:MiuixButton = null;
		function refreshCharSfxBtn()
		{
			if (charSfxBtn == null) return;
			var on:Bool = ClientPrefs.data.onlineCharSounds;
			charSfxBtn.setText(on
				? tr('online_char_sounds_on', 'Character Sounds: ON')
				: tr('online_char_sounds_off', 'Character Sounds: OFF'));
			if (on)
				OnlineUiKit.styleModernButton(charSfxBtn, OnlineUiKit.ACCENT_GREEN_BG, OnlineUiKit.isDarkMode ? 0xFF1A4730 : 0xFFCDEFD9, 0, OnlineUiKit.ACCENT_GREEN_TXT, 10);
			else
				OnlineUiKit.styleMiuixSecondary(charSfxBtn, 10);
		}
		charSfxBtn = new MiuixButton(cx + 12, volBarY + 74, cw - 24, 34, '', function()
		{
			ClientPrefs.data.onlineCharSounds = !ClientPrefs.data.onlineCharSounds;
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
			refreshCharSfxBtn();
		}, 0xFF1F8558, 0xFF2BA870, 0xFFFFFFFF, 10, 11, camUI);
		refreshCharSfxBtn();
		settingsChoiceGroup.add(charSfxBtn);

		if (OnlineManager.isLanMode)
		{
			settingsChoiceAddPlayerBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(cx + 12, cy + 346, cw - 24, 38,
				tr('online_add_player_btn', '+ Add Player'), function()
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
				setSettingsChoiceOpen(false);
				openLocalCoopModal();
			}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 12, 12, camUI), 12);
			settingsChoiceGroup.add(settingsChoiceAddPlayerBtn);
		}
		else
		{
			online.LocalCoopManager.disableIfNotLan();
		}

		refreshVoicePopoverControls();
		refreshMuteAllButtons();

		settingsChoiceGroup.visible = false;
		settingsChoiceGroup.active = false;
	}

	function onToggleMuteAllPressed()
	{
		var activeNow:Bool = OnlineVoiceChat.toggleMuteAll();
		FlxG.sound.play(Paths.sound(activeNow ? 'cancelMenu' : 'confirmMenu', false), 0.55);
		refreshMuteAllButtons();
		if (charCtxGroup != null && charCtxGroup.visible && charCtxTargetId != null)
			openPlayerContextMenuForId(charCtxTargetId, _charCtxLastAnchorX, _charCtxLastAnchorY, true);
		showNotice(
			activeNow
				? tr('online_notice_mute_all_on', 'Muted all players. Click any player to unmute them individually.')
				: tr('online_notice_mute_all_off', 'Unmuted all players in voice chat.'),
			activeNow ? OnlineUiKit.ACCENT_RED_TXT : OnlineUiKit.ACCENT_GREEN_TXT
		);
	}

	function refreshMuteAllButtons()
	{
		var allMuted:Bool = OnlineVoiceChat.muteAllActive;
		var unmutedCnt:Int = allMuted ? OnlineVoiceChat.getExplicitlyUnmutedCount() : 0;
		var lbl:String = !allMuted
			? tr('online_mute_all_btn', 'MUTE ALL')
			: (unmutedCnt > 0
				? tr('online_unmute_all_partial_fmt', 'UNMUTE ALL ({1} ON)', [unmutedCnt])
				: tr('online_unmute_all_btn', 'UNMUTE ALL'));
		for (btn in [settingsChoiceMuteAllBtn, drawerMuteAllBtn])
		{
			if (btn == null) continue;
			btn.setText(lbl);
			if (allMuted)
				OnlineUiKit.styleModernButton(btn, OnlineUiKit.ACCENT_GREEN_BG, OnlineUiKit.isDarkMode ? 0xFF1A4730 : 0xFFCDEFD9, 0, OnlineUiKit.ACCENT_GREEN_TXT, 10);
			else
				OnlineUiKit.styleMiuixDangerSoft(btn, 10);
		}
	}

	function onSettingsButtonPressed()
	{
		if (_settingsOpen)
		{
			setSettingsDrawerOpen(false);
			return;
		}
		setSettingsChoiceOpen(!_settingsChoiceOpen);
	}

	function setSettingsChoiceOpen(open:Bool)
	{
		_settingsChoiceOpen = open;
		if (_settingsChoiceOpen)
		{
			if (_rosterOpen) setRosterDrawerOpen(false);
			if (_emojiPickerOpen) setEmojiPickerOpen(false);
			if (settingsChoiceRoomBtn != null)
			{
				var host:Bool = OnlineManager.isHost();
				settingsChoiceRoomBtn.setText(host ? tr('online_room_settings_choice', 'Room Settings') : tr('online_room_settings_host_only', 'Room Settings (Host)'));
				settingsChoiceRoomBtn.alpha = host ? 1.0 : 0.6;
			}
			if (settingsChoiceAddPlayerBtn != null)
			{
				var on2p:Bool = online.LocalCoopManager.enabled;
				settingsChoiceAddPlayerBtn.setText(on2p
					? tr('online_add_player_active_btn', 'Local 2P: ON (Edit)')
					: tr('online_add_player_btn', '+ Add Player'));
				if (on2p)
					OnlineUiKit.styleModernButton(settingsChoiceAddPlayerBtn, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, 12);
				else
					OnlineUiKit.styleMiuixSecondary(settingsChoiceAddPlayerBtn, 12);
			}
			refreshMuteAllButtons();
		}
		if (settingsChoiceGroup != null)
		{
			settingsChoiceGroup.visible = _settingsChoiceOpen;
			settingsChoiceGroup.active = _settingsChoiceOpen;
		}
	}

	function buildAsymChartPrompt()
	{
		asymGroup = new FlxGroup();
		add(asymGroup);

		var scrim = new FlxSprite(0, 0).makeGraphic(1, 1, 0x99060912);
		scrim.scale.set(FlxG.width, FlxG.height);
		scrim.updateHitbox();
		scrim.scrollFactor.set();
		scrim.cameras = [camUI];
		asymGroup.add(scrim);

		var mw = Std.int(Math.min(540, FlxG.width - 60));
		var mh = 258;
		var mx = (FlxG.width - mw) * 0.5;
		var my = (FlxG.height - mh) * 0.5;

		asymGroup.add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, roomSurfaceSolidCol(), 20, roomBorderCol(), 1.0, false, camUI));

		asymTitleTxt = MiuixUI.makeText(mx + 22, my + 22, mw - 44, 'Uneven Note Count', 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		asymGroup.add(asymTitleTxt);

		asymCountsTxt = MiuixUI.makeText(mx + 22, my + 60, mw - 44, '', 14, OnlineUiKit.ACCENT_AMBER_TXT, true, LEFT, camUI);
		asymGroup.add(asymCountsTxt);

		asymDescTxt = MiuixUI.makeText(mx + 22, my + 94, mw - 44, '', 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		asymGroup.add(asymDescTxt);

		var btnY:Float = my + mh - 56;
		var halfW = Std.int((mw - 56) * 0.5);
		asymEnableBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(mx + 22, btnY, halfW, 40, 'Enable Duet Mode', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
			if (OnlineManager.room != null && OnlineManager.isHost())
			{
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, null, null, _asymSuggestedSide);
				var sideLbl = (_asymSuggestedSide == 'dad') ? 'Duet Left' : 'Duet Right';
				showNotice('Enabled $sideLbl so both players share the active chart.', OnlineUiKit.ACCENT_BLUE_TXT);
			}
			setAsymPromptOpen(false);
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 12, camUI), 12);
		asymGroup.add(asymEnableBtn);

		var keepBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + 34 + halfW, btnY, halfW, 40, 'Keep Split Sides', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			setAsymPromptOpen(false);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, camUI), 12);
		asymGroup.add(keepBtn);

		asymGroup.visible = false;
		asymGroup.active = false;
	}

	function setAsymPromptOpen(open:Bool)
	{
		_asymOpen = open;
		if (asymGroup != null)
		{
			asymGroup.visible = _asymOpen;
			asymGroup.active = _asymOpen;
		}
	}

	function analyzeSongNoteCounts(r:OnlineRoomData):{bf:Int, dad:Int}
	{
		var res = {bf: 0, dad: 0};
		if (r == null || r.song == null || r.song.trim().length == 0) return res;
		#if sys
		var slug = (r.songPath != null && r.songPath.length > 0) ? Paths.formatToSongPath(r.songPath) : Paths.formatToSongPath(r.song);
		if (slug.length == 0) return res;
		var dSlug = (r.diff != null && r.diff.trim().length > 0) ? Paths.formatToSongPath(r.diff) : '';
		var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var chartNames = ['$slug$diffSuff.json', '$slug.json'];

		var roots:Array<String> = [];
		var safeMod = OnlineModSync.sanitizeModFolder(r.modFolder);
		if (!r.isBaseSong && safeMod.length > 0)
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
		}
		else
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets/shared');
			roots.push('assets/full_game/shared');
		}

		for (root in roots)
		{
			if (root == null || root.length == 0) continue;
			for (cn in chartNames)
			{
				var candidates = [
					root + '/data/' + slug + '/' + cn,
					root + '/songs/' + slug + '/charts/' + (dSlug.length > 0 ? dSlug : 'normal') + '.json'
				];
				for (full in candidates)
				{
					if (!FileSystem.exists(full) || FileSystem.isDirectory(full)) continue;
					try
					{
						var raw = backend.CoolUtil.stripBom(File.getContent(full));
						var parsed:Dynamic = Json.parse(raw);
						if (parsed == null) continue;

						// V-Slice chart (notes.<diff> array of {d: lane})
						if (parsed.notes != null && !Std.isOfType(parsed.notes, Array))
						{
							var diffKey = (dSlug.length > 0) ? dSlug : 'normal';
							var arr:Array<Dynamic> = Reflect.field(parsed.notes, diffKey);
							if (arr == null)
							{
								for (k in Reflect.fields(parsed.notes))
								{
									var a = Reflect.field(parsed.notes, k);
									if (Std.isOfType(a, Array)) { arr = cast a; break; }
								}
							}
							if (arr != null)
							{
								for (n in arr)
								{
									if (n == null || n.d == null) continue;
									var lane = Std.int(n.d);
									if (lane >= 0 && lane < 4) res.bf++;
									else if (lane >= 4 && lane < 8) res.dad++;
								}
								return res;
							}
						}

						// Codename engine (strumLines)
						if (Std.isOfType(parsed.strumLines, Array))
						{
							for (sl in (cast parsed.strumLines : Array<Dynamic>))
							{
								if (sl == null || !Std.isOfType(sl.notes, Array)) continue;
								var slNotes:Array<Dynamic> = cast sl.notes;
								var posType:Int = sl.type != null ? Std.int(sl.type) : (sl.position != null ? Std.int(sl.position) : 0);
								if (posType == 1) res.bf += slNotes.length;
								else if (posType == 0) res.dad += slNotes.length;
							}
							if (res.bf + res.dad > 0) return res;
						}

						// Psych engine (song.notes sections) - handle both legacy (mustHitSection flips lanes) and psych_v1*
						var songObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
						if (songObj != null && Std.isOfType(songObj.notes, Array))
						{
							var fmtLow:String = (songObj.format != null) ? Std.string(songObj.format).trim().toLowerCase()
								: ((parsed.format != null) ? Std.string(parsed.format).trim().toLowerCase() : '');
							var isPsychV1:Bool = fmtLow.startsWith('psych_v1');
							var cols:Int = backend.ManiaUtil.resolveManiaFromJson(songObj) + 1;
							for (sec in (cast songObj.notes : Array<Dynamic>))
							{
								if (sec == null || !Std.isOfType(sec.sectionNotes, Array)) continue;
								var mustHit = (sec.mustHitSection != false);
								for (sn in (cast sec.sectionNotes : Array<Dynamic>))
								{
									if (!Std.isOfType(sn, Array)) continue;
									var arr:Array<Dynamic> = cast sn;
									if (arr.length < 2) continue;
									var lane = Std.int(arr[1]);
									if (lane < 0) continue;
									var isP1:Bool = isPsychV1 ? (lane < cols) : ((lane < cols) ? mustHit : !mustHit);
									if (isP1) res.bf++; else res.dad++;
								}
							}
							return res;
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		return res;
	}

	function checkAsymmetricChartPrompt(r:OnlineRoomData)
	{
		if (r == null || !OnlineManager.isHost() || r.inGame == true)
		{
			setAsymPromptOpen(false);
			return;
		}
		if (OnlineManager.isSelectingSong || (OnlineManager.statusText != null && OnlineManager.statusText.startsWith('Scanning')))
		{
			_asymCheckedKey = '';
			setAsymPromptOpen(false);
			return;
		}
		if (r.song == null || r.song.trim().length == 0) { _asymCheckedKey = ''; setAsymPromptOpen(false); return; }
		if (OnlineManager.getRoomSideMode(r) != 'auto') { setAsymPromptOpen(false); return; }

		var key = '${r.modFolder}|${r.song}|${r.diff}';
		if (key == _asymCheckedKey) return;
		_asymCheckedKey = key;
		// always dismiss any previous song's modal before evaluating the newly selected song
		setAsymPromptOpen(false);

		var counts = analyzeSongNoteCounts(r);
		var hi = Std.int(Math.max(counts.bf, counts.dad));
		var lo = Std.int(Math.min(counts.bf, counts.dad));
		// if one side has 0 notes, the engine automatically mirrors the chart onto the empty side
		if (hi < 80 || lo <= 0) return;
		var ratio = hi / lo;
		// only recommend duet mode when the minority side actually has notes (>= 1) yet is severely sidelined
		var trulyDeadSide = (lo < 35 && hi >= 100);
		var extremeImbalance = (lo < 150 && ratio >= 4.5 && (hi - lo) >= 250);
		if (!trulyDeadSide && !extremeImbalance) return;

		_asymSuggestedSide = (counts.bf >= counts.dad) ? 'bf' : 'dad';
		var heavyLabel = (_asymSuggestedSide == 'bf') ? 'Right (BF)' : 'Left (Dad)';
		var duetLabel = (_asymSuggestedSide == 'bf') ? 'Duet Right' : 'Duet Left';
		if (asymCountsTxt != null)
			asymCountsTxt.text = 'Right (BF): ${counts.bf} notes   •   Left (Dad): ${counts.dad} notes';
		if (asymDescTxt != null)
			asymDescTxt.text = 'The $heavyLabel side carries far more notes than the other side. Enable $duetLabel so all players play the full chart fairly?';
		if (asymEnableBtn != null)
			asymEnableBtn.setText('Enable $duetLabel');
		setAsymPromptOpen(true);
	}

	function setSettingsDrawerOpen(open:Bool)
	{
		_settingsOpen = open && OnlineManager.isHost();
		if (_settingsOpen && !_settingsDrawerBuilt && _settingsDrawerPos != null)
		{
			_settingsDrawerBuilt = true;
			buildSettingsDrawer(_settingsDrawerPos.x, _settingsDrawerPos.w, _settingsDrawerPos.dockY);
			refreshUI();
		}
		if (_settingsOpen) setSettingsChoiceOpen(false);
		if (_settingsOpen && _rosterOpen) setRosterDrawerOpen(false);
		if (!_settingsOpen && roomPassField != null && roomPassField.input != null && PsychUIInputText.focusOn == roomPassField.input)
			PsychUIInputText.focusOn = null;
		if (settingsDrawerGroup != null)
		{
			settingsDrawerGroup.visible = _settingsOpen;
			settingsDrawerGroup.active = _settingsOpen;
		}
		if (_settingsOpen) refreshMuteAllButtons();
		for (btn in [settingsToggleBtn])
		{
			if (btn == null) continue;
			btn.setText(_settingsOpen ? tr('online_done_btn', 'Done') : tr('online_room_settings_btn', 'Settings'));
			if (_settingsOpen)
				OnlineUiKit.styleMiuixPrimary(btn, 14);
			else
				OnlineUiKit.styleMiuixSurface(btn, 14);
		}
	}

	function formatWinCondLabel(wc:String):String
	{
		return switch (wc)
		{
			case 'accuracy': tr('online_win_accuracy', 'Accuracy');
			case 'misses': tr('online_win_misses', 'Least Misses');
			default: tr('online_win_score', 'Score');
		};
	}

	function resolveSelectedSongChars(r:OnlineRoomData):{p1:String, p2:String}
	{
		var out = {p1: '', p2: ''};
		if (r == null || r.song == null || r.song.trim().length == 0) return out;

		var rawTitleLowChars = (r.song != null) ? r.song.trim().toLowerCase() : '';
		var rawPathLowChars = (r.songPath != null && r.songPath.trim().length > 0) ? r.songPath.trim().toLowerCase() : '';
		var slug = (r.songPath != null && r.songPath.length > 0) ? Paths.formatToSongPath(r.songPath) : Paths.formatToSongPath(r.song);
		var rawSlugLowChars = (rawTitleLowChars.length > 0 && rawTitleLowChars != slug) ? rawTitleLowChars : ((rawPathLowChars.length > 0 && rawPathLowChars != slug) ? rawPathLowChars : '');
		if (slug.length == 0) return out;
		var dSlug = (r.diff != null && r.diff.trim().length > 0) ? Paths.formatToSongPath(r.diff) : '';
		var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var chartNames:Array<String> = [];
		if (rawSlugLowChars.length > 0 && rawSlugLowChars != slug)
		{
			chartNames.push('$rawSlugLowChars$diffSuff.json');
			chartNames.push('$rawSlugLowChars.json');
		}
		chartNames.push('$slug$diffSuff.json');
		chartNames.push('$slug.json');

		function parseChartText(rawTxt:String):Bool
		{
			if (rawTxt == null || rawTxt.length == 0) return false;
			try
			{
				rawTxt = backend.CoolUtil.stripBom(rawTxt);
				var parsed:Dynamic = Json.parse(rawTxt);
				if (parsed == null) return false;
				var songObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
				if (songObj != null)
				{
					if (songObj.player1 != null) out.p1 = Std.string(songObj.player1).trim();
					if (songObj.player2 != null) out.p2 = Std.string(songObj.player2).trim();
					if (out.p1.length == 0 && out.p2.length == 0 && parsed.playData != null && parsed.playData.characters != null)
					{
						var vc:Dynamic = parsed.playData.characters;
						if (vc.player != null) out.p1 = Std.string(vc.player).trim();
						if (vc.opponent != null) out.p2 = Std.string(vc.opponent).trim();
					}
					return out.p1.length > 0 || out.p2.length > 0;
				}
			}
			catch (_:Dynamic) {}
			return false;
		}

		#if sys
		var roots:Array<String> = [];
		var safeMod = OnlineModSync.sanitizeModFolder(r.modFolder);
		if (!r.isBaseSong && safeMod.length > 0)
		{
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
			roots.push(mobile.StorageUtil.getModsDirectory().substr(0, mobile.StorageUtil.getModsDirectory().length - 1));
		}
		else
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets/shared');
			roots.push('assets/full_game/shared');
		}
		for (root in roots)
		{
			if (root == null || root.length == 0) continue;

			// Codename engine song chart (songs/<slug>/charts/<diff>.json + content/*/)
			if (r.isCodename == true || backend.CNECompact.isCodenameDiskDir(root))
			{
				var rawSlug = (r.songPath != null && r.songPath.trim().length > 0) ? r.songPath.trim() : slug;
				var cneChars = OnlineCharPreviewUtil.resolveCodenameSongChars(root, rawSlug, r.diff);
				if (cneChars.p1.length > 0 || cneChars.p2.length > 0)
					return cneChars;
			}

			// Psych engine song chart (data/<slug>/<chart>.json, case-insensitive for Android & dotted names)
			var dataSubNames:Array<String> = [];
			if (rawSlugLowChars.length > 0 && rawSlugLowChars != slug) dataSubNames.push(rawSlugLowChars);
			dataSubNames.push(slug);
			for (dsn in dataSubNames)
			{
				for (cn in chartNames)
				{
					var full = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/' + dsn + '/' + cn);
					if (full != null && FileSystem.exists(full) && !FileSystem.isDirectory(full))
					{
						try
						{
							if (parseChartText(File.getContent(full))) return out;
						}
						catch (_:Dynamic) {}
					}
				}
			}
			var psDataDir = root + '/data';
			if (FileSystem.exists(psDataDir) && FileSystem.isDirectory(psDataDir))
			{
				var slugCompact2 = slug.replace('-', '').replace('_', '');
				try
				{
					var candDirs:Array<String> = [];
					for (sf in FileSystem.readDirectory(psDataDir))
					{
						var sfl = sf.toLowerCase();
						if ((rawSlugLowChars.length > 0 && sfl == rawSlugLowChars) || sfl == slug || Paths.formatToSongPath(sf) == slug || sfl.replace('-', '').replace('_', '').replace(' ', '') == slugCompact2)
						{
							var songDirCand = '$psDataDir/$sf';
							if (FileSystem.isDirectory(songDirCand))
							{
								if (rawSlugLowChars.length > 0 && sfl == rawSlugLowChars) candDirs.unshift(songDirCand);
								else candDirs.push(songDirCand);
							}
						}
					}
					for (songDirCand in candDirs)
					{
						for (cn in chartNames)
						{
							var fCand = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(songDirCand, cn);
							if (fCand != null && parseChartText(File.getContent(fCand))) return out;
						}
						for (cf in FileSystem.readDirectory(songDirCand))
						{
							var cfl = cf.toLowerCase();
							if (cfl.endsWith('.json') && !cfl.contains('events') && !cfl.contains('dialogue'))
							{
								if (parseChartText(File.getContent('$songDirCand/$cf'))) return out;
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}

			// V-Slice song metadata
			var roomVtLowChars:String = OnlineManager.resolveRoomVoiceTrack(r).trim().toLowerCase();
			var diffLowChars:String = (r.diff != null && r.diff.trim().length > 0) ? r.diff.trim().toLowerCase() : '';
			var slugCompactChars = slug.replace('-', '').replace('_', '');
			var normSongAlnum = '';
			{
				var sb = new StringBuf();
				var src = (r.songPath != null && r.songPath.length > 0 ? r.songPath : r.song).toLowerCase();
				for (ci in 0...src.length)
				{
					var chCode = src.charCodeAt(ci);
					if ((chCode >= 97 && chCode <= 122) || (chCode >= 48 && chCode <= 57)) sb.addChar(chCode);
				}
				normSongAlnum = sb.toString();
			}
			var tryVSliceMetaFolder = function(folderDir:String, folderName:String):Bool
			{
				var vcCands:Array<String> = [];
				if (roomVtLowChars.length > 0)
					vcCands.push(folderDir + '/' + folderName + '-metadata-' + roomVtLowChars + '.json');
				if (diffLowChars == 'erect' || diffLowChars == 'nightmare')
					vcCands.push(folderDir + '/' + folderName + '-metadata-erect.json');
				else if (diffLowChars.indexOf('pico') >= 0 && roomVtLowChars != 'pico')
					vcCands.push(folderDir + '/' + folderName + '-metadata-pico.json');
				vcCands.push(folderDir + '/' + folderName + '-metadata.json');
				for (vc in vcCands)
				{
					if (!FileSystem.exists(vc) || FileSystem.isDirectory(vc)) continue;
					try
					{
						if (parseChartText(File.getContent(vc))) return true;
					}
					catch (_:Dynamic) {}
				}
				return false;
			};
			for (sp in ['', '/shared', '/preload'])
			{
				var exactDir = root + sp + '/data/songs/' + slug;
				if (FileSystem.exists(exactDir) && FileSystem.isDirectory(exactDir))
				{
					if (tryVSliceMetaFolder(exactDir, slug)) return out;
				}
				var vsDir = root + sp + '/data/songs';
				if (FileSystem.exists(vsDir) && FileSystem.isDirectory(vsDir))
				{
					try
					{
						for (entry in FileSystem.readDirectory(vsDir))
						{
							var ePath = vsDir + '/' + entry;
							if (!FileSystem.isDirectory(ePath)) continue;
							var sb2 = new StringBuf();
							var el = entry.toLowerCase();
							for (ci in 0...el.length)
							{
								var cc = el.charCodeAt(ci);
								if ((cc >= 97 && cc <= 122) || (cc >= 48 && cc <= 57)) sb2.addChar(cc);
							}
							if (el == slug || Paths.formatToSongPath(entry) == slug
								|| el.endsWith('_' + slug) || el.endsWith('-' + slug)
								|| el.replace('-', '').replace('_', '') == slugCompactChars
								|| (normSongAlnum.length > 0 && sb2.toString() == normSongAlnum))
							{
								if (tryVSliceMetaFolder(ePath, entry)) return out;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end

		// embedded APK base assets fallback
		for (cn in chartNames)
		{
			var assetId = 'assets/shared/data/$slug/$cn';
			if (openfl.utils.Assets.exists(assetId))
			{
				try
				{
					if (parseChartText(openfl.utils.Assets.getText(assetId))) return out;
				}
				catch (_:Dynamic) {}
			}
		}
		return out;
	}

	function findEquippedSkinSourceFromList(charId:String, enabledMods:Array<String>):{modFolder:String, kind:String}
	{
		if (charId == null || charId.trim().length == 0) return {modFolder: '', kind: 'vanilla'};
		#if (sys && MODS_ALLOWED)
		var clean = charId.trim();
		if (enabledMods != null)
		{
			for (mod in enabledMods)
			{
				var modDir = Paths.mods(mod);
				if (FileSystem.exists(modDir + '/characters/' + clean + '.json'))
					return {modFolder: mod, kind: 'psych'};
				for (sp in ['', '/shared', '/preload'])
				{
					if (FileSystem.exists(modDir + sp + '/data/characters/' + clean + '.json'))
						return {modFolder: mod, kind: 'vslice'};
				}
				if (OnlineCharPreviewUtil.findCodenameCharXmlPath(modDir, clean) != null)
					return {modFolder: mod, kind: 'codename'};
			}
		}
		#end
		return {modFolder: '', kind: 'vanilla'};
	}

	function resolveBaseEmbeddedSongChars(r:OnlineRoomData):{p1:String, p2:String}
	{
		var out = {p1: '', p2: ''};
		if (r == null || !r.isBaseSong || r.song == null || r.song.trim().length == 0) return out;
		var slug = (r.songPath != null && r.songPath.length > 0) ? Paths.formatToSongPath(r.songPath) : Paths.formatToSongPath(r.song);
		if (slug.length == 0) return out;
		var dSlug = (r.diff != null && r.diff.trim().length > 0) ? Paths.formatToSongPath(r.diff) : '';
		var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var roomVt:String = OnlineManager.resolveRoomVoiceTrack(r).trim().toLowerCase();
		var mixInfo = extractVSliceMixInfo(r.song, r.songPath, r.diff, roomVt);
		var baseSlug:String = mixInfo.baseSlug;
		var mixTag:String = mixInfo.mixTag;

		var cands:Array<String> = [];
		if (mixTag.length > 0)
		{
			cands.push('assets/shared/data/$baseSlug/$baseSlug-$mixTag$diffSuff.json');
			cands.push('assets/shared/data/$baseSlug/$baseSlug-$mixTag.json');
			if (slug != baseSlug)
			{
				cands.push('assets/shared/data/$slug/$slug-$mixTag$diffSuff.json');
				cands.push('assets/shared/data/$slug/$slug-$mixTag.json');
			}
		}
		else
		{
			cands.push('assets/shared/data/$slug/$slug$diffSuff.json');
			cands.push('assets/shared/data/$slug/$slug.json');
		}
		for (assetId in cands)
		{
			if (openfl.utils.Assets.exists(assetId))
			{
				try
				{
					var rawTxt = openfl.utils.Assets.getText(assetId);
					if (rawTxt != null && rawTxt.length > 0)
					{
						rawTxt = backend.CoolUtil.stripBom(rawTxt);
						var parsed:Dynamic = Json.parse(rawTxt);
						var songObj:Dynamic = (parsed != null && parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
						if (songObj != null)
						{
							if (songObj.player1 != null) out.p1 = Std.string(songObj.player1).trim();
							if (songObj.player2 != null) out.p2 = Std.string(songObj.player2).trim();
							if (out.p1.length > 0 || out.p2.length > 0) return out;
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		return out;
	}

	static var _baseCharSetCache:Map<String, Bool> = null;
	static function getBaseCharNameSet():Map<String, Bool>
	{
		if (_baseCharSetCache != null) return _baseCharSetCache;
		_baseCharSetCache = new Map();
		try
		{
			var pref = 'assets/shared/characters/';
			for (id in openfl.utils.Assets.list())
			{
				if (id != null && id.startsWith(pref) && id.endsWith('.json'))
					_baseCharSetCache.set(id.substr(pref.length, id.length - pref.length - 5).toLowerCase(), true);
			}
		}
		catch (_:Dynamic) {}
		#if sys
		for (baseCharDir in ['assets/shared/characters', 'assets/base_game/shared/characters', 'assets/full_game/shared/characters'])
		{
			if (FileSystem.exists(baseCharDir) && FileSystem.isDirectory(baseCharDir))
			{
				try
				{
					for (f in FileSystem.readDirectory(baseCharDir))
						if (f.toLowerCase().endsWith('.json'))
							_baseCharSetCache.set(f.substr(0, f.length - 5).toLowerCase(), true);
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		return _baseCharSetCache;
	}

	function hasPendingLobbyCharUpgrade():Bool
	{
		var r = OnlineManager.room;
		if (r == null || r.song == null || r.song.trim().length == 0 || r.isBaseSong) return false;
		if (Lambda.count(stageActors) == 0) return true;
		for (actor in stageActors)
		{
			if (actor != null && actor.isPlaceholder) return true;
		}
		return false;
	}

function spawnIsolatedLobbyChar(
		charId:String,
		isBf:Bool,
		sourceMode:String,
		modFolder:String,
		?skinKind:String = '',
		?skinModFolder:String = '',
		?preImage:Image = null,
		?preImageKey:String = '',
		?preCacheKey:String = '',
		?preIsCodename:Bool = false,
		?preCodenamePng:String = ''
	):{char:Character, usedFallback:Bool}
	{
		var prevBypass = Paths.bypassMods;
		var prevModDir = Mods.currentModDirectory;
		var prevCacheRoot = Mods.onlineModCacheRoot;
		var prevStrict = Mods.onlineStrictCacheOnly;
		var prevVsForce = backend.VSliceModCompat.onlineForceActive;

		// push off-thread decoded PNG straight into texture cache
		if (preImage != null)
		{
			try
			{
				if (preIsCodename && preCodenamePng != null && preCodenamePng.length > 0)
				{
					var cneKey = 'cne_prev::$preCodenamePng';
					if (!Paths.isGraphicValid(Paths.currentTrackedAssets.get(cneKey)))
					{
						var bmp = BitmapData.fromImage(preImage);
						if (bmp != null)
						{
							var g = Paths.cacheBitmap(cneKey, null, bmp, true, cneKey);
							if (!Paths.isGraphicValid(g))
								try { bmp.dispose(); } catch (_:Dynamic) {}
						}
					}
				}
				else if (preCacheKey != null && preCacheKey.length > 0 && !Paths.currentTrackedAssets.exists(preCacheKey))
				{
					var bmp = BitmapData.fromImage(preImage);
					if (bmp != null)
						Paths.cacheBitmap(preImageKey, null, bmp, true, preCacheKey);
				}
			}
			catch (_:Dynamic) {}
		}

		var ch:Character = null;
		var usedFallback = false;
		try
		{
			if (sourceMode == 'vanilla')
			{
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				ch = new Character(0, 0, charId, isBf);
			}
			else if (sourceMode == 'songMod')
			{
				var safeMod = OnlineModSync.sanitizeModFolder(modFolder);
				var hasInModOrCache = false;
				var isVSliceCharFound = false;
				var codenameRootFound = '';
				#if sys
				var cacheRoot = safeMod.length > 0 ? (OnlineModSync.getGuestTargetRoot(safeMod, true) + '/') : '';
				var optRoot = safeMod.length > 0 ? (OnlineModSync.getHostOptMirrorRoot(safeMod) + '/') : '';
				var modRoot = safeMod.length > 0 ? (mobile.StorageUtil.getModsDirectory() + safeMod + '/') : '';
				var rootMods = mobile.StorageUtil.getModsDirectory();

				var activeCache = '';
				if (!OnlineManager.isSongProvider() && cacheRoot.length > 0 && FileSystem.exists(cacheRoot))
					activeCache = cacheRoot;
				else if (OnlineManager.isSongProvider() && OnlineManager.room != null && OnlineManager.room.streamOptimized && optRoot.length > 0 && FileSystem.exists(optRoot))
					activeCache = optRoot;

				var resolvedPsychId:String = charId;
				function probeCharFormat(baseDir:String):Bool
				{
					if (baseDir == null || baseDir.length == 0 || !FileSystem.exists(baseDir)) return false;
					var pJson = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, 'characters/' + charId + '.json');
					if (pJson != null)
					{
						var norm = pJson.replace('\\', '/');
						var bn = norm.substr(norm.lastIndexOf('/') + 1);
						if (bn.toLowerCase().endsWith('.json')) resolvedPsychId = bn.substr(0, bn.length - 5);
						return true;
					}
					for (sp in ['', 'shared/', 'preload/'])
					{
						var vJson = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'data/characters/' + charId + '.json');
						if (vJson != null)
						{
							var norm = vJson.replace('\\', '/');
							var bn = norm.substr(norm.lastIndexOf('/') + 1);
							if (bn.toLowerCase().endsWith('.json')) resolvedPsychId = bn.substr(0, bn.length - 5);
							isVSliceCharFound = true;
							return true;
						}
					}
					if (OnlineCharPreviewUtil.findCodenameCharXmlPath(baseDir, charId) != null)
					{
						codenameRootFound = baseDir;
						return true;
					}
					return false;
				}

				if (probeCharFormat(activeCache))
					hasInModOrCache = true;
				else if (probeCharFormat(modRoot))
				{
					hasInModOrCache = true;
					// host may not have prewarmed this char into.opt/ yet -> load directly from modRoot
					if (OnlineManager.isSongProvider()) activeCache = '';
				}
				else if (probeCharFormat(rootMods))
				{
					hasInModOrCache = true;
					if (OnlineManager.isSongProvider()) activeCache = '';
				}

				if (codenameRootFound.length > 0)
				{
					ch = OnlineCharPreviewUtil.spawnCodenamePreviewChar(charId, codenameRootFound, isBf);
				}
				else if (hasInModOrCache)
				{
					Paths.bypassMods = false;
					Mods.currentModDirectory = safeMod;
					Mods.onlineModCacheRoot = activeCache;
					Mods.onlineStrictCacheOnly = (!OnlineManager.isSongProvider() && activeCache.length > 0);
					if (isVSliceCharFound) backend.VSliceModCompat.onlineForceActive = true;
					ch = new Character(0, 0, resolvedPsychId, isBf);
				}
				else
				{
					// Character is a base-game char (e.g. bf or gf) not overridden by this mod -> load clean vanilla
					Paths.bypassMods = true;
					Mods.currentModDirectory = '';
					Mods.onlineModCacheRoot = '';
					Mods.onlineStrictCacheOnly = false;
					ch = new Character(0, 0, charId, isBf);
				}
				#else
				Paths.bypassMods = true;
				ch = new Character(0, 0, charId, isBf);
				#end
			}
			else // 'playerSkin'
			{
				#if sys
				var spawnedSkin = OnlineCharPreviewUtil.spawnSkinCharacter(charId, isBf, modFolder);
				if (spawnedSkin != null && spawnedSkin.char != null)
					ch = spawnedSkin.char;
				#else
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				ch = new Character(0, 0, charId, isBf);
				#end
			}
		}
		catch (_:Dynamic)
		{
			ch = null;
		}

		// clean vanilla fallback if the requested character isn't downloaded yet, missing assets, or failed
		if (ch != null && (ch.missingCharacter || (ch.isAnimateAtlas ? (ch.atlas == null || ch.atlas.anim == null) : (ch.frames == null || ch.frames.frames == null || ch.frames.frames.length == 0 || ch.graphic == null))))
		{
			try { ch.destroy(); } catch (_:Dynamic) {}
			ch = null;
		}
		if (ch == null)
		{
			usedFallback = true;
			try
			{
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				ch = new Character(0, 0, isBf ? 'bf' : 'pico', isBf);
			}
			catch (_:Dynamic)
			{
				try { ch = new Character(0, 0, isBf ? 'bf' : 'dad', isBf); } catch (_:Dynamic) {}
			}
		}

		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevModDir;
		Mods.onlineModCacheRoot = prevCacheRoot;
		Mods.onlineStrictCacheOnly = prevStrict;
		backend.VSliceModCompat.onlineForceActive = prevVsForce;
		return {char: ch, usedFallback: usedFallback};
	}

	@:access(flixel.animation.FlxAnimation)
	static function trimTrailingBlankIdleFrames(ch:Character)
	{
		if (ch == null || ch.animation == null || ch.frames == null || ch.frames.frames == null) return;
		var allFrames = ch.frames.frames;
		for (animName in ['idle', 'danceLeft', 'danceRight'])
		{
			var anim = ch.animation.getByName(animName);
			if (anim == null || anim.frames == null || anim.frames.length < 2) continue;
			var hasRealFrame = false;
			for (fi in anim.frames)
			{
				if (fi >= 0 && fi < allFrames.length)
				{
					var fr = allFrames[fi];
					if (fr != null && fr.frame != null && (fr.frame.width >= 12 || fr.frame.height >= 12))
					{
						hasRealFrame = true;
						break;
					}
				}
			}
			if (!hasRealFrame) continue;
			var lastValid:Int = anim.frames.length - 1;
			while (lastValid > 0)
			{
				var fi:Int = anim.frames[lastValid];
				var isBlank = false;
				if (fi >= 0 && fi < allFrames.length)
				{
					var fr = allFrames[fi];
					if (fr != null && fr.frame != null && fr.frame.width <= 2 && fr.frame.height <= 2)
						isBlank = true;
				}
				if (!isBlank) break;
				lastValid--;
			}
			if (lastValid < anim.frames.length - 1)
				anim.frames = anim.frames.slice(0, lastValid + 1);
		}
	}

	function applyActorAnimOffset(actor:LobbyStageActor, animName:String)
	{
		if (actor == null || actor.char == null) return;
		var effAnim:String = actor.char.getAnimationName();
		if (effAnim == null || effAnim.length == 0) effAnim = animName != null ? animName : '';
		actor.lastAnim = effAnim;
		actor.lastFrameW = actor.char.getLiveMirrorFrameWidth();
		if (actor.char.isVSliceChar && !actor.char.isAnimateAtlas)
		{
			actor.char.offset.set(actor.baseOffX, actor.baseOffY);
			return;
		}
		var ax:Float = actor.char.getEffectiveAnimOffsetX(effAnim);
		var da = actor.char.animOffsets.get(effAnim);
		var ay:Float = da != null ? da[1] : actor.idleRawY;
		if (Math.abs(actor.heightScale - 1.0) <= 0.002)
		{
			if (!actor.char.isVSliceChar && !actor.char.isAnimateAtlas)
				actor.char.offset.set(ax * actor.char.onlineScaleRatio, ay * actor.char.onlineScaleRatio);
		}
		else
		{
			var offScale:Float = actor.heightScale * actor.char.onlineScaleRatio;
			actor.char.offset.set(
				actor.baseOffX + (ax - actor.idleRawX) * offScale,
				actor.baseOffY + (ay - actor.idleRawY) * offScale
			);
		}
		actor.char.setOnlineEmoteIdleOffset(actor.baseOffX, actor.baseOffY);
		actor.char.clampOnlineEmoteOffset(actor.baseOffX, actor.baseOffY);
	}

	static final DAD_SLOT_CENTERS:Array<Float> = [275.0, -35.0, -310.0, -565.0];
	static final BF_SLOT_CENTERS:Array<Float> = [955.0, 1255.0, 1530.0, 1785.0];

	function removeChatBubble(ownerId:String)
	{
		if (ownerId == null) return;
		var old = _chatBubbles.get(ownerId);
		if (old == null) return;
		_chatBubbles.remove(ownerId);
		if (old.bg != null)
		{
			chatBubblesGroup.remove(old.bg, true);
			try { old.bg.destroy(); } catch (_:Dynamic) {}
		}
		if (old.tail != null)
		{
			chatBubblesGroup.remove(old.tail, true);
			try { old.tail.destroy(); } catch (_:Dynamic) {}
		}
		if (old.txt != null)
		{
			chatBubblesGroup.remove(old.txt, true);
			try { old.txt.destroy(); } catch (_:Dynamic) {}
		}
		if (old.emojis != null)
		{
			for (es in old.emojis)
			{
				if (es != null)
				{
					chatBubblesGroup.remove(es, true);
					try { es.destroy(); } catch (_:Dynamic) {}
				}
			}
		}
	}

	function spawnLobbyChatBubble(fromId:String, senderName:String, rawText:String, ?customColor:String = '')
	{
		if (!_stateAlive || !exists || !alive || chatBubblesGroup == null) return;
		var msg:String = rawText != null ? rawText.trim() : '';
		if (msg.length == 0) return;

		var parsed = OnlineEmojiUtil.extractEmojis(OnlineManager.maskSensitiveChatText(msg), 4);
		var emojiIds:Array<String> = parsed.emojiIds;
		var cleanTxt:String = parsed.cleanText;

		var ownerKey:String = (fromId != null && fromId.length > 0) ? fromId : ('__spec_' + (senderName != null ? senderName : 'chat'));
		removeChatBubble(ownerKey);

		var actor:LobbyStageActor = (fromId != null && fromId.length > 0) ? stageActors.get(fromId) : null;
		var isAnchored:Bool = (actor != null && actor.plateBg != null);
		var displayMsg:String = isAnchored ? cleanTxt : ((senderName != null && senderName.length > 0) ? (cleanTxt.length > 0 ? '$senderName: $cleanTxt' : '$senderName:') : cleanTxt);
		var accent:Int = isAnchored ? (actor.bfSide ? 0xFF60CAF0 : 0xFFBC86F2) : 0xFF7CB4FA;
		var msgCol:Null<FlxColor> = (customColor != null && customColor.trim().length > 0) ? FlxColor.fromString(customColor.trim()) : null;

		var isEmojiOnly = (emojiIds.length > 0 && displayMsg.length == 0);
		var iconSize:Int = isEmojiOnly ? 24 : 16;
		var iconGap:Int = isEmojiOnly ? 6 : 4;
		var iconsRowW:Int = (emojiIds.length > 0) ? (emojiIds.length * iconSize + (emojiIds.length - 1) * iconGap) : 0;

		var txt:FlxText = null;
		var textW:Float = 0;
		var textH:Float = 0;
		var isMultiLine = false;
		if (displayMsg.length > 0)
		{
			var maxTextW = 276;
			var baseCol:Int = (isAnchored && msgCol != null) ? msgCol : 0xFFF8FAFF;
			txt = MiuixUI.makeText(0, 0, 0, displayMsg, 12, baseCol, false, LEFT, camUI);
			txt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.OUTLINE;
			txt.borderColor = 0xDD06080F;
			txt.borderSize = 1.4;
			txt.wordWrap = false;
			txt.autoSize = true;
			txt.drawFrame(true);
			var txSx:Float = (txt.scale != null && txt.scale.x > 0) ? txt.scale.x : 1.0;
			var singleW:Float = (txt.textField != null && txt.textField.textWidth > 0)
				? Math.ceil(txt.textField.textWidth * txSx) + 10
				: (displayMsg.length * 7.6 + 10);
			if (singleW > maxTextW)
			{
				txt.autoSize = false;
				txt.wordWrap = true;
				txt.fieldWidth = maxTextW;
				txt.alignment = CENTER;
				isMultiLine = true;
			}
			else
			{
				txt.autoSize = false;
				txt.fieldWidth = singleW;
				txt.alignment = LEFT;
			}
			if (!isAnchored && msgCol != null && cleanTxt.length > 0 && senderName != null && senderName.length > 0)
			{
				var mk = '\u0002';
				var sClean = senderName.replace(mk, '');
				var mClean = cleanTxt.replace(mk, '');
				txt.applyMarkup('$sClean: $mk$mClean$mk', [new flixel.text.FlxText.FlxTextFormatMarkerPair(new flixel.text.FlxText.FlxTextFormat(msgCol), mk)]);
			}
			txt.drawFrame(true);
			textW = isMultiLine ? Math.ceil(txt.width) : singleW;
			textH = Math.ceil(txt.height);
		}

		var dotSize = 6;
		var dotGap = 6;
		var inlineEmojiGap = 7;
		var inlineEmojis = (!isEmojiOnly && !isMultiLine && emojiIds.length > 0 && (textW + inlineEmojiGap + iconsRowW <= 290));
		var rowContentW:Float = isEmojiOnly
			? iconsRowW
			: (inlineEmojis ? (textW + inlineEmojiGap + iconsRowW) : Math.max(textW, iconsRowW));
		var totalCoreW:Float = dotSize + dotGap + rowContentW;
		var contentH:Float = isEmojiOnly
			? iconSize
			: (inlineEmojis ? Math.max(textH, iconSize) : (textH + (emojiIds.length > 0 ? (iconSize + 4) : 0)));
		var fadePad = 30;
		var bubW = Std.int(Math.max(108, Math.min(368, Math.ceil(totalCoreW) + fadePad * 2)));
		var bubH = Std.int(Math.max(isEmojiOnly ? 34 : 28, Math.min(220, Math.ceil(contentH) + 10)));

		var centerX:Float = isAnchored ? (actor.plateBg.x + actor.plateBg.width * 0.5) : (FlxG.width * 0.5);
		var anchorBottomY:Float = isAnchored
			? ((actor.pingBg != null && actor.pingBg.visible ? actor.pingBg.y : actor.plateBg.y) - 6)
			: 120;

		var bubX = Math.max(8, Math.min(FlxG.width - bubW - 8, Math.round(centerX - bubW * 0.5)));
		var bubY = Math.max(52, Math.round(anchorBottomY - bubH));

		var bg = new FlxSprite(bubX, bubY, OnlineUiKit.getFadeBandGraphic(bubW, bubH, 0.58, 28));
		bg.setGraphicSize(bubW, bubH);
		bg.updateHitbox();
		bg.scrollFactor.set();
		bg.cameras = [camUI];
		bg.alpha = 0;
		chatBubblesGroup.add(bg);

		var coreStartX:Float = Math.round(bubX + (bubW - totalCoreW) * 0.5);
		var dotGfx = OnlineUiKit.getTeamDotGraphic(dotSize, accent);
		var firstLineCenterY:Float = (!isEmojiOnly && !inlineEmojis && emojiIds.length > 0)
			? (bubY + 5 + textH * 0.5)
			: (bubY + bubH * 0.5);
		var tail = new FlxSprite(coreStartX - 2, Math.round(firstLineCenterY - dotGfx.height * 0.5), dotGfx);
		tail.scrollFactor.set();
		tail.cameras = [camUI];
		tail.alpha = 0;
		chatBubblesGroup.add(tail);

		var txtBaseY:Float = 0;
		var bodyStartX:Float = coreStartX + dotSize + dotGap;
		if (txt != null)
		{
			txt.x = bodyStartX;
			txt.y = Math.round((!inlineEmojis && emojiIds.length > 0) ? (bubY + 5) : (bubY + (bubH - textH) * 0.5));
			txt.alpha = 0;
			txtBaseY = txt.y;
			chatBubblesGroup.add(txt);
		}

		var emojiSprites:Array<FlxSprite> = [];
		var emojiOffXs:Array<Float> = [];
		var emojiOffYs:Array<Float> = [];
		if (emojiIds.length > 0)
		{
			var startEX:Float = isEmojiOnly
				? bodyStartX
				: (inlineEmojis ? (bodyStartX + textW + inlineEmojiGap) : Math.round(bubX + (bubW - iconsRowW) * 0.5));
			var eY:Float = (isEmojiOnly || inlineEmojis)
				? Math.round(bubY + (bubH - iconSize) * 0.5)
				: Math.round(bubY + 5 + textH + 4);
			for (i in 0...emojiIds.length)
			{
				var eg = OnlineEmojiUtil.getEmojiGraphic(emojiIds[i], iconSize);
				if (eg != null)
				{
					var ex:Float = startEX + i * (iconSize + iconGap);
					var es = new FlxSprite(ex, eY, eg);
					es.scrollFactor.set();
					es.cameras = [camUI];
					es.alpha = 0;
					chatBubblesGroup.add(es);
					emojiSprites.push(es);
					emojiOffXs.push(ex - bubX);
					emojiOffYs.push(eY - bubY);
				}
			}
		}

		_chatBubbles.set(ownerKey, {
			ownerId: ownerKey,
			isAnchored: isAnchored,
			bg: bg,
			tail: tail,
			txt: txt,
			emojis: emojiSprites,
			emojiOffXs: emojiOffXs,
			emojiOffYs: emojiOffYs,
			life: 0.0,
			maxLife: 4.8,
			bubW: bubW,
			bubH: bubH,
			baseX: bubX,
			baseY: bubY,
			tailOffX: tail != null ? (tail.x - bubX) : 0.0,
			tailOffY: tail != null ? (tail.y - bubY) : 0.0,
			txtOffX: txt != null ? (txt.x - bubX) : 0.0,
			txtOffY: txt != null ? (txtBaseY - bubY) : 0.0
		});
	}

	function disposeActorOwnedGraphics(playerId:String, runGc:Bool = false)
	{
		var owned = _lobbyOwnedGraphicKeys.get(playerId);
		if (owned == null || owned.length == 0)
		{
			_lobbyOwnedGraphicKeys.remove(playerId);
			return;
		}
		_lobbyOwnedGraphicKeys.remove(playerId);

		// keep any graphic still referenced by another active lobby actor
		var stillUsed:Map<String, Bool> = new Map();
		for (_ => list in _lobbyOwnedGraphicKeys)
		{
			if (list == null) continue;
			for (k in list) stillUsed.set(k, true);
		}
		if (_songStageOwnedKeys != null)
			for (sk in _songStageOwnedKeys) stillUsed.set(sk, true);
		var liveGraphics:Array<FlxGraphic> = [];
		for (grp in [stageBgGroup, stageFgGroup])
		{
			if (grp == null || grp.members == null) continue;
			for (m in grp.members)
			{
				if (Std.isOfType(m, FlxSprite))
				{
					var bsp:FlxSprite = cast m;
					if (bsp.graphic != null)
					{
						liveGraphics.push(bsp.graphic);
						if (bsp.graphic.key != null) stillUsed.set(bsp.graphic.key, true);
					}
					if (bsp.frames != null && bsp.frames.parent != null)
					{
						liveGraphics.push(bsp.frames.parent);
						if (bsp.frames.parent.key != null) stillUsed.set(bsp.frames.parent.key, true);
					}
				}
			}
		}
		for (_ => act in stageActors)
		{
			if (act == null) continue;
			if (act.char != null)
			{
				if (act.char.graphic != null)
				{
					liveGraphics.push(act.char.graphic);
					if (act.char.graphic.key != null) stillUsed.set(act.char.graphic.key, true);
				}
				if (act.char.frames != null && act.char.frames.parent != null)
				{
					liveGraphics.push(act.char.frames.parent);
					if (act.char.frames.parent.key != null) stillUsed.set(act.char.frames.parent.key, true);
				}
			}
			if (act.lipOverlay != null && act.lipOverlay.graphic != null)
			{
				liveGraphics.push(act.lipOverlay.graphic);
				if (act.lipOverlay.graphic.key != null) stillUsed.set(act.lipOverlay.graphic.key, true);
			}
		}

		for (k in owned)
		{
			if (stillUsed.exists(k)) continue;
			// keep tiny vanilla base-game character textures hot while in the lobby so switch team is instant (0ms reload)
			if (!runGc && k.startsWith('__base__::')) continue;
			var g = Paths.currentTrackedAssets.get(k);
			if (g != null)
			{
				if (liveGraphics.contains(g) || g.useCount > 0) continue;
				Paths.currentTrackedAssets.remove(k);
				Paths.localTrackedAssets.remove(k);
				try
				{
					Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
			try { openfl.utils.Assets.cache.removeBitmapData(k); } catch (_:Dynamic) {}
		}
		#if cpp
		if (owned.length > 0)
			try { cpp.vm.Gc.run(runGc); } catch (_:Dynamic) {}
		#end
	}

	function ensureSlotLoadingPlaceholder(playerId:String, bfSide:Bool, slotIndex:Int)
	{
		if (stageCharsGroup == null || playerId == null || playerId.length == 0) return;
		if (_loadingPlaceholders.exists(playerId)) return;
		var anc = getStageSlotAnchor(bfSide, slotIndex);
		var slotCenterX:Float = anc.x;
		var floorY:Float = anc.y;
		var accent:Int = bfSide ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.ACCENT_VIOLET;
		var ph = new OnlineCharPlaceholder(slotCenterX, floorY, 390.0, accent, camStage, 1.0, !bfSide);
		_loadingPlaceholders.set(playerId, ph);
		stageCharsGroup.add(ph);
	}

	function clearSlotLoadingPlaceholder(playerId:String)
	{
		if (playerId == null || !_loadingPlaceholders.exists(playerId)) return;
		var ph = _loadingPlaceholders.get(playerId);
		_loadingPlaceholders.remove(playerId);
		if (ph != null)
		{
			if (stageCharsGroup != null) stageCharsGroup.remove(ph, true);
			try { ph.destroy(); } catch (_:Dynamic) {}
		}
	}

	function removeStageActor(playerId:String, disposeGfx:Bool = true)
	{
		clearSlotLoadingPlaceholder(playerId);
		removeChatBubble(playerId);
		var old = stageActors.get(playerId);
		if (old == null)
		{
			if (disposeGfx) disposeActorOwnedGraphics(playerId, false);
			return;
		}
		stageActors.remove(playerId);
		if (old.lipOverlay != null)
		{
			FlxTween.cancelTweensOf(old.lipOverlay);
			stageCharsGroup.remove(old.lipOverlay, true);
			try { old.lipOverlay.destroy(); } catch (_:Dynamic) {}
		}
		if (old.char != null)
		{
			FlxTween.cancelTweensOf(old.char);
			FlxTween.cancelTweensOf(old.char.scale);
			stageCharsGroup.remove(old.char, true);
			try { old.char.destroy(); } catch (_:Dynamic) {}
		}
		if (old.plateBg != null)
		{
			disposeActorPlateSprite(old.plateBg);
		}
		if (old.plateTxt != null)
		{
			FlxTween.cancelTweensOf(old.plateTxt);
			nameplatesGroup.remove(old.plateTxt, true);
			try { old.plateTxt.destroy(); } catch (_:Dynamic) {}
		}
		if (old.plateAvatar != null)
		{
			FlxTween.cancelTweensOf(old.plateAvatar);
			nameplatesGroup.remove(old.plateAvatar, true);
			try { old.plateAvatar.destroy(); } catch (_:Dynamic) {}
		}
		if (old.plateAvatarIcon != null)
		{
			FlxTween.cancelTweensOf(old.plateAvatarIcon);
			nameplatesGroup.remove(old.plateAvatarIcon, true);
			try { old.plateAvatarIcon.destroy(); } catch (_:Dynamic) {}
		}
		if (old.plateStatusTxt != null)
		{
			FlxTween.cancelTweensOf(old.plateStatusTxt);
			nameplatesGroup.remove(old.plateStatusTxt, true);
			try { old.plateStatusTxt.destroy(); } catch (_:Dynamic) {}
		}
		if (old.pingBg != null)
		{
			nameplatesGroup.remove(old.pingBg, true);
			try { old.pingBg.destroy(); } catch (_:Dynamic) {}
		}
		if (old.pingIcon != null)
		{
			nameplatesGroup.remove(old.pingIcon, true);
			try { old.pingIcon.destroy(); } catch (_:Dynamic) {}
		}
		if (old.pingTxt != null)
		{
			nameplatesGroup.remove(old.pingTxt, true);
			try { old.pingTxt.destroy(); } catch (_:Dynamic) {}
		}
		if (old.dlBarBg != null)
		{
			nameplatesGroup.remove(old.dlBarBg, true);
			try { old.dlBarBg.destroy(); } catch (_:Dynamic) {}
		}
		if (old.dlBarFill != null)
		{
			nameplatesGroup.remove(old.dlBarFill, true);
			try { old.dlBarFill.destroy(); } catch (_:Dynamic) {}
		}
		if (old.dlBarTxt != null)
		{
			nameplatesGroup.remove(old.dlBarTxt, true);
			try { old.dlBarTxt.destroy(); } catch (_:Dynamic) {}
		}
		if (disposeGfx) disposeActorOwnedGraphics(playerId, false);
	}

	static function getPingAntennaGraphic(bars:Int, col:Int):FlxGraphic
	{
		var rgb:Int = col & 0xFFFFFF;
		var key = '__ping_bars_miuix_${bars}_' + StringTools.hex(rgb, 6);
		var existing = FlxG.bitmap.get(key);
		if (Paths.isGraphicValid(existing))
			return existing;
		if (existing != null)
			try { Paths.destroyGraphic(existing); } catch (_:Dynamic) {}

		// Clean 4-bar rounded signal meter (no antenna mast) at 2x supersampling
		var sc = 2;
		var w = 22 * sc;
		var h = 16 * sc;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		var heights = [0.34, 0.56, 0.78, 1.0];
		for (i in 0...4)
		{
			var bx = (1.5 + i * 5.0) * sc;
			var bw = 3.2 * sc;
			var bh:Float = (h - 2.0 * sc) * heights[i];
			var lit = (i < bars);
			g.beginFill(lit ? rgb : 0xFFFFFF, lit ? 1.0 : 0.24);
			g.drawRoundRect(bx, h - bh - sc, bw, bh, bw * 0.5, bw * 0.5);
			g.endFill();
		}

		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(22, 16, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return @:privateAccess OnlineUiKit.storeGraphic(key, out);
	}

	static function resolvePlayerPingState(playerId:String):{visible:Bool, label:String, col:Int, bars:Int}
	{
		var prog = OnlineModSync.getProgressSnapshot();
		var r = OnlineManager.room;
		if (r == null || !prog.active || prog.transferId == 'host_opt' || prog.transport != 'P2P')
			return {visible: false, label: '', col: 0xFF4ADE80, bars: 4};

		var providerId:String = (r.songProviderId != null && r.songProviderId.length > 0) ? r.songProviderId : r.hostId;
		var p:OnlinePlayer = null;
		if (r.members != null)
		{
			for (m in r.members)
				if (m != null && m.id == playerId) { p = m; break; }
		}

		var showForActor = false;
		if (OnlineManager.myId == providerId)
		{
			if (playerId != OnlineManager.myId && p != null && p.modState == 'downloading')
				showForActor = true;
		}
		else
		{
			if (playerId == providerId)
				showForActor = true;
		}
		if (!showForActor)
			return {visible: false, label: '', col: 0xFF4ADE80, bars: 4};

		var p2pRtt:Int = OnlineP2PTransfer.getLiveP2PRttMs();
		if (p2pRtt <= 0)
			return {visible: true, label: 'P2P...', col: OnlineUiKit.ACCENT_CYAN, bars: 3};

		var lbl = '$p2pRtt ms';
		if (p2pRtt <= 65) return {visible: true, label: lbl, col: 0xFF4ADE80, bars: 4};
		if (p2pRtt <= 135) return {visible: true, label: lbl, col: 0xFFFACC15, bars: 3};
		if (p2pRtt <= 220) return {visible: true, label: lbl, col: 0xFFFB923C, bars: 2};
		return {visible: true, label: lbl, col: 0xFFF87171, bars: 1};
	}

	static function formatOrdinalRank(n:Int):String
	{
		return online.competitive.CompetitiveClient.formatOrdinalRank(n);
	}

	static function getMemberRankSuffix(playerId:String):String
	{
		if (OnlineManager.room == null || OnlineManager.room.members == null) return '';
		for (rm in OnlineManager.room.members)
		{
			if (rm != null && rm.id == playerId && rm.globalRank != null && rm.globalRank > 0)
			{
				var fpVal = rm.globalFP != null ? Std.int(Math.floor(rm.globalFP)) : 0;
				return '  ·  ${formatOrdinalRank(rm.globalRank)} · ${fpVal} FP';
			}
		}
		return '';
	}

	static function resolveCardPingState(playerId:String):{label:String, col:Int, bars:Int}
	{
		var p2p = resolvePlayerPingState(playerId);
		if (p2p.visible && p2p.label.length > 0)
			return {label: p2p.label, col: p2p.col, bars: p2p.bars};

		var r = OnlineManager.room;
		var pingMs = -1;
		if (r != null && r.members != null)
		{
			for (m in r.members)
			{
				if (m != null && m.id == playerId)
				{
					pingMs = m.ping;
					break;
				}
			}
		}
		if (OnlineManager.isLanMode && pingMs <= 0)
			return {label: 'LAN', col: 0xFF4ADE80, bars: 4};
		if (pingMs <= 0)
			return {label: 'Online', col: 0xFF93C5FD, bars: 4};
		var lbl = '${pingMs} ms';
		if (pingMs <= 75) return {label: lbl, col: 0xFF4ADE80, bars: 4};
		if (pingMs <= 145) return {label: lbl, col: 0xFFFACC15, bars: 3};
		if (pingMs <= 230) return {label: lbl, col: 0xFFF49A6C, bars: 2};
		return {label: lbl, col: 0xFFF47A6C, bars: 2};
	}

	static function resolveCardLobbyStatus(playerId:String):{label:String, col:Int}
	{
		var r = OnlineManager.room;
		if (r != null && r.members != null)
		{
			for (m in r.members)
			{
				if (m != null && m.id == playerId)
				{
					if (m.modState == 'downloading')
						return {label: '${Std.int(Math.max(0, Math.min(100, m.modPercent)))}%', col: 0xFF38D6FF};
					if (m.pickingSkin)
						return {label: 'Skin...', col: 0xFFFBBF24};
					if (m.lobbyReady == true)
						return {label: 'Ready', col: 0xFF4ADE80};
					return {label: 'Not Ready', col: 0xFF94A3B8};
				}
			}
		}
		return {label: 'Not Ready', col: 0xFF94A3B8};
	}

	function resolveMemberCardMeta(playerId:String):{name:String, hash:String, skin:String, isHost:Bool, tags:Array<Dynamic>}
	{
		var r = OnlineManager.room;
		if (r != null && r.members != null)
		{
			for (m in r.members)
			{
				if (m != null && m.id == playerId)
				{
					var h:String = (m.avatarHash != null) ? m.avatarHash.trim() : '';
					return {
						name: m.name != null ? m.name : '',
						hash: h,
						skin: m.skin != null ? m.skin : '',
						isHost: m.isHost == true,
						tags: m.tags
					};
				}
			}
		}
		return {name: '', hash: '', skin: '', isHost: false, tags: null};
	}

	function disposeActorPlateSprite(sp:FlxSprite)
	{
		if (sp == null) return;
		try FlxTween.cancelTweensOf(sp) catch (_:Dynamic) {}
		var oldGfx:flixel.graphics.FlxGraphic = sp.graphic;
		if (nameplatesGroup != null) nameplatesGroup.remove(sp, true);
		try { sp.destroy(); } catch (_:Dynamic) {}
		if (oldGfx != null && oldGfx.key != null && oldGfx.key.startsWith('__uli_np_'))
		{
			try { Paths.destroyGraphic(oldGfx); } catch (_:Dynamic) {}
		}
	}

	function ensureLobbyBlurBackdrop(force:Bool = false):BitmapData
	{
		if (ClientPrefs.data == null || ClientPrefs.data.onlineHideLobbyStage)
			return null;
		if (stageBgGroup == null || camStage == null || camStage.scroll == null) return null;
		// Coarse quantization so tiny camera/lerp drift never triggers costly CPU backdrop redraws
		var scx:Int = Std.int(Math.round(camStage.scroll.x / 12.0));
		var scy:Int = Std.int(Math.round(camStage.scroll.y / 12.0));
		var zm:Int = Std.int(Math.round(camStage.zoom * 60.0));
		var len:Int = (stageBgGroup.members != null) ? stageBgGroup.members.length : 0;
		var sig:String = '${_curLobbyStageIdx}_${_customSongStageActive ? 1 : 0}_${len}_${scx}_${scy}_${zm}_${OnlineUiKit.isDarkMode ? 1 : 0}';
		if (!force && _lobbyBlurBackdrop != null && sig == _lobbyBlurSig)
			return _lobbyBlurBackdrop;
		var reused = OnlineUiKit.captureStageBackdropBlur(stageBgGroup, camStage, camStage.bgColor, 3, 2, 1.32, _lobbyBlurBackdrop);
		if (reused == null)
			return _lobbyBlurBackdrop;
		_lobbyBlurBackdrop = reused;
		_lobbyBlurSig = sig;
		return _lobbyBlurBackdrop;
	}

	function refreshAllNameplateFrostedGlass(forceBackdrop:Bool = false)
	{
		if (ClientPrefs.data == null) return;
		var _glT0:Float = haxe.Timer.stamp();
		var bd = ensureLobbyBlurBackdrop(forceBackdrop);
		var _glT1:Float = haxe.Timer.stamp();
		if (bd == null && !ClientPrefs.data.onlineHideLobbyStage) return;
		var tintCol:Int = OnlineUiKit.isDarkMode ? 0xBA0B101C : 0xD8FFFFFF;
		var rimCol:Int = OnlineUiKit.isDarkMode ? 0x60FFFFFF : OnlineUiKit.BORDER_SUBTLE;
		if (stageActors != null)
		{
			for (pid => actor in stageActors)
			{
				if (actor == null || actor.plateBg == null || !actor.plateBg.exists || actor.plateBg.origin == null || actor.plateBg.scale == null) continue;
				var existingGfx:flixel.graphics.FlxGraphic = actor.plateBg.graphic;
				var existingBmp:BitmapData = (existingGfx != null) ? existingGfx.bitmap : null;
				var fw:Int = Std.int(Math.max(4, actor.plateBg.frameWidth > 0 ? actor.plateBg.frameWidth : Math.round(actor.plateBg.width)));
				var fh:Int = Std.int(Math.max(4, actor.plateBg.frameHeight > 0 ? actor.plateBg.frameHeight : Math.round(actor.plateBg.height)));
				var cs:Float = (_cardZoomScales != null && _cardZoomScales.exists(pid)) ? _cardZoomScales.get(pid) : ((actor.plateBg.scale.x > 0.01) ? actor.plateBg.scale.x : 1.0);
				if (cs <= 0.01) cs = 1.0;
				if (Math.abs(actor.plateBg.scale.x - cs) > 0.002 || Math.abs(actor.plateBg.scale.y - cs) > 0.002)
					actor.plateBg.scale.set(cs, cs);
				var sx:Float = actor.plateBg.x + actor.plateBg.origin.x * (1.0 - cs);
				var sy:Float = actor.plateBg.y + actor.plateBg.origin.y * (1.0 - cs);
				var isOwnedUnique:Bool = (existingGfx != null && existingGfx.key != null && existingGfx.key.startsWith('__uli_np_'));
				var reusable:BitmapData = (isOwnedUnique && existingBmp != null && existingBmp.readable && existingBmp.image != null && existingBmp.width == fw && existingBmp.height == fh) ? existingBmp : null;
				var bmp = OnlineUiKit.buildFrostedCardBitmap(bd, sx, sy, fw, fh, 22, tintCol, rimCol, 1.0, 0.14, cs, reusable);
				if (bmp != null)
				{
					if (reusable != null)
					{
						actor.plateBg.dirty = true;
					}
					else
					{
						var oldOwned:flixel.graphics.FlxGraphic = isOwnedUnique ? existingGfx : null;
						var newGfx = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, '__uli_np_${pid}_${fw}x${fh}_${Std.random(999999)}', false);
						if (Paths.isGraphicValid(newGfx))
							actor.plateBg.loadGraphic(newGfx);
						else
							actor.plateBg.loadGraphic(bmp, false, 0, 0, true);
						actor.plateBg.origin.set(fw * 0.5, fh * 0.5);
						actor.plateBg.scale.set(cs, cs);
						actor.plateBg.antialiasing = true;
						if (oldOwned != null && oldOwned != actor.plateBg.graphic)
							try { Paths.destroyGraphic(oldOwned); } catch (_:Dynamic) {}
					}
				}
			}
		}
		if (voiceMicBtn != null && voiceMicBtn.exists)
			refreshVoiceMicButtonVisuals(false);
		if (_actorVoiceBadges != null)
		{
			for (pid => badge in _actorVoiceBadges)
			{
				if (badge == null || badge.bg == null || !badge.bg.exists || badge.bg.scale == null) continue;
				var isMutedPeer = (pid != OnlineManager.myId && OnlineVoiceChat.isPeerMuted(pid));
				var cs:Float = (_cardZoomScales != null && _cardZoomScales.exists(pid)) ? _cardZoomScales.get(pid) : badge.bg.scale.x;
				if (cs <= 0.01) cs = 1.0;
				refreshActorVoiceBadgeBg(pid, badge.bg, badge.bg.x, badge.bg.y, cs, isMutedPeer, bd);
			}
		}
		var _glTotMs:Int = Math.round((haxe.Timer.stamp() - _glT0) * 1000);
		if (_glTotMs >= 15)
			OnlineManager.logFreeze('ONL:GLASS', 'tot=' + _glTotMs + 'ms cap=' + Math.round((_glT1 - _glT0) * 1000) + ' force=' + forceBackdrop);
	}

	static function makeStatusChipBitmap(w:Int, h:Int, dotCol:Int):BitmapData
	{
		var sc = 2;
		var bw = w * sc;
		var bh = h * sc;
		var bmp = new BitmapData(bw, bh, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var rgb = dotCol & 0xFFFFFF;
		var isReady = (rgb == 0x4ADE80);
		var isSkin = (rgb == 0xFBBF24);
		var isDl = (rgb == 0x38D6FF);
		var fillRgb:Int = isReady ? 0x369C6C : (isSkin ? 0xD99B26 : (isDl ? 0x2596C4 : (OnlineUiKit.isDarkMode ? 0xFFFFFF : 0x0F172A)));
		var fillA:Float = OnlineUiKit.isDarkMode
			? (isReady ? 0.34 : (isSkin || isDl ? 0.28 : 0.11))
			: (isReady ? 0.24 : (isSkin || isDl ? 0.22 : 0.08));
		var bdRgb:Int = isReady ? 0x84E2B4 : (isSkin ? 0xFCD34D : (isDl ? 0x7DD3FC : (OnlineUiKit.isDarkMode ? 0xFFFFFF : 0x0F172A)));
		var bdA:Float = OnlineUiKit.isDarkMode
			? (isReady ? 0.62 : (isSkin || isDl ? 0.54 : 0.22))
			: (isReady ? 0.52 : (isSkin || isDl ? 0.48 : 0.16));
		// True full-stadium pill (OpenFL drawRoundRect uses ellipse diameter, not radius)
		var diam:Float = bh - 2;
		g.beginFill(fillRgb, fillA);
		g.drawRoundRect(1, 1, bw - 2, bh - 2, diam, diam);
		g.endFill();
		g.lineStyle(1.8, bdRgb, bdA);
		g.drawRoundRect(1, 1, bw - 2, bh - 2, diam, diam);
		var icx:Float = 12 * sc;
		var icy:Float = bh * 0.5;
		if (isReady)
		{
			// Crisp checkmark for Ready
			g.lineStyle(2.2 * sc, 0x86EFAC, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
			g.moveTo(icx - 3.6 * sc, icy + 0.1 * sc);
			g.lineTo(icx - 1.0 * sc, icy + 2.8 * sc);
			g.lineTo(icx + 3.8 * sc, icy - 2.6 * sc);
		}
		else if (isSkin || isDl)
		{
			g.lineStyle(0, 0, 0);
			g.beginFill(rgb, 0.30);
			g.drawCircle(icx, icy, 5.2 * sc);
			g.endFill();
			g.beginFill(rgb, 1.0);
			g.drawCircle(icx, icy, 2.8 * sc);
			g.endFill();
		}
		else
		{
			// Clean subtle ring for Not Ready
			g.lineStyle(1.7 * sc, OnlineUiKit.isDarkMode ? 0xCBD5E1 : 0x64748B, OnlineUiKit.isDarkMode ? 0.72 : 0.78);
			g.drawCircle(icx, icy, 3.0 * sc);
		}
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(w, h, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	function buildActorNameplate(slotCenterX:Float, headWorldY:Float, isBf:Bool, tagTxt:String, playerId:String):{
		bg:FlxSprite, txt:FlxText, avatar:FlxSprite, avatarIcon:FlxSprite, avatarHash:String, tagsSig:String,
		statusTxt:FlxText, statusStr:String, statusCol:Int,
		pillY:Float, pingBg:FlxSprite, pingIcon:FlxSprite, pingTxt:FlxText,
		pingStr:String, pingCol:Int, pingBars:Int, pingW:Int,
		dlBarBg:FlxSprite, dlBarFill:FlxSprite, dlBarTxt:FlxText, dlBarMaxW:Float
	}
	{
		var meta = resolveMemberCardMeta(playerId);
		var nameAccent:Int = OnlineUiKit.isDarkMode ? 0xFFB8DCFF : 0xFF2563EB;
		var rimCol:Int = OnlineUiKit.isDarkMode ? 0x60FFFFFF : OnlineUiKit.BORDER_SUBTLE;
		var screenCenterX = worldToScreenX(slotCenterX, 1.0);
		var screenHeadY = worldToScreenY(headWorldY, 1.0);

		var avBmp = (meta.hash.length > 0) ? online.OnlineAvatarManager.getBitmap(meta.name, meta.hash, false) : null;
		var hasAvPhoto:Bool = (avBmp != null);

		// Direct FlxText (scale=1.0) so loadScreenBold.ttf renders at EXACT pixel size with zero HiDpi shrinkage
		var plateTxt = new FlxText(0, 0, 0, tagTxt, 19);
		plateTxt.setFormat(Paths.font('loadScreenBold.ttf'), 19, nameAccent, LEFT, OnlineUiKit.isDarkMode ? FlxTextBorderStyle.SHADOW : FlxTextBorderStyle.NONE, 0xB8000000);
		if (OnlineUiKit.isDarkMode) { plateTxt.borderSize = 1.4; plateTxt.shadowOffset.set(0, 1.5); }
		plateTxt.antialiasing = true;
		plateTxt.scrollFactor.set();
		plateTxt.cameras = [camUI];
		plateTxt.wordWrap = false;
		plateTxt.autoSize = true;
		plateTxt.drawFrame(true);
		var measuredW:Float = (plateTxt.textField != null && plateTxt.textField.textWidth > 0)
			? Math.ceil(plateTxt.textField.textWidth)
			: (tagTxt.length * 10.6);
		plateTxt.autoSize = false;

		// Sleek floating lobby card (clean gap above head + bold geometric font, wide enough for [HOST])
		var cardTags = online.OnlineTagChip.parseTags(meta.tags);
		var cardTagsSig:String = online.OnlineTagChip.signature(meta.tags);
		var hasCardTags:Bool = (cardTags.length > 0);
		var cardH = hasCardTags ? 114 : 88;
		var avSize = 68;
		var chipW = 90;
		var chipH = 24;
		var rankSuffix = getMemberRankSuffix(playerId);
		var baseMinW = hasAvPhoto ? 286 : 210;
		var minRankW = rankSuffix.length > 0 ? (hasAvPhoto ? 348 : 268) : baseMinW;
		var cardW:Int = hasAvPhoto
			? Std.int(Math.max(minRankW, Math.min(448, 10 + avSize + 15 + measuredW + 14 + chipW + 12)))
			: Std.int(Math.max(minRankW, Math.min(392, measuredW + chipW + 46)));
		var cardX = Math.max(8, Math.min(FlxG.width - cardW - 8, Math.round(screenCenterX - cardW * 0.5)));
		var cardY = Math.max(24, Math.min(_dockY - cardH - 18, Math.round(screenHeadY - cardH - 22)));

		var plateFill:Int = OnlineUiKit.isDarkMode ? 0xBA0B101C : 0xD8FFFFFF;
		var blurBd:BitmapData = ensureLobbyBlurBackdrop(false);
		var fbBmp = OnlineUiKit.buildFrostedCardBitmap(blurBd, cardX, cardY, cardW, cardH, 22, plateFill, rimCol, 1.0, 0.14);
		if (hasCardTags)
		{
			var tagRowLocalX:Float = hasAvPhoto ? (10 + avSize + 15) : 16;
			online.OnlineTagChip.drawRowIntoBitmap(fbBmp, meta.tags, tagRowLocalX, 82, cardW - 14, 21, 10, 6);
		}
		var plateGfx = flixel.graphics.FlxGraphic.fromBitmapData(fbBmp, false, '__uli_np_${playerId}_${cardW}x${cardH}_${Std.random(999999)}', false);
		var plateBg:FlxSprite = new FlxSprite(cardX, cardY);
		if (Paths.isGraphicValid(plateGfx))
			plateBg.loadGraphic(plateGfx);
		else
			plateBg.loadGraphic(fbBmp, false, 0, 0, true);
		plateBg.antialiasing = true;
		plateBg.active = false;
		plateBg.scrollFactor.set();
		if (camUI != null) plateBg.cameras = [camUI];
		nameplatesGroup.add(plateBg);
		_cardZoomScales.set(playerId, 1.0);

		var plateAvatar:FlxSprite = null;
		var plateAvatarIcon:FlxSprite = null; // right-aligned frosted status chip pill with vector dot
		if (hasAvPhoto)
		{
			var avCx = cardX + 10 + avSize * 0.5;
			var avCy = cardY + 44;
			plateAvatar = online.OnlineAvatarManager.makeSquirclePhotoSprite(
				avCx, avCy, avSize, avBmp, 'np2_' + meta.name + '_' + meta.hash, 0x58FFFFFF, OnlineUiKit.BG_INSET, camUI
			);
			nameplatesGroup.add(plateAvatar);
		}

		var stInfo = resolveCardLobbyStatus(playerId);
		var chipX = cardX + cardW - chipW - 12;
		var chipY = cardY + 17;
		plateAvatarIcon = new FlxSprite(chipX, chipY, makeStatusChipBitmap(chipW, chipH, stInfo.col));
		plateAvatarIcon.antialiasing = true;
		plateAvatarIcon.active = false;
		plateAvatarIcon.scrollFactor.set();
		plateAvatarIcon.cameras = [camUI];
		nameplatesGroup.add(plateAvatarIcon);

		var infoX:Float = hasAvPhoto ? (cardX + 10 + avSize + 15) : (cardX + 16);
		var infoW:Float = Math.max(70, chipX - infoX - 8);

		// Keep username + [HOST]/[PICKER] strictly single-line so it never wraps over the ping row
		var fitSize:Int = 19;
		var curMeasuredW:Float = measuredW;
		if (curMeasuredW > infoW - 2)
		{
			for (sz in [17, 15, 14])
			{
				fitSize = sz;
				plateTxt.size = sz;
				plateTxt.autoSize = true;
				plateTxt.wordWrap = false;
				plateTxt.drawFrame(true);
				curMeasuredW = (plateTxt.textField != null && plateTxt.textField.textWidth > 0) ? Math.ceil(plateTxt.textField.textWidth) : (tagTxt.length * sz * 0.58);
				if (curMeasuredW <= infoW - 2) break;
			}
			if (curMeasuredW > infoW - 2)
			{
				var suffix = '';
				var baseLabel = tagTxt;
				if (baseLabel.endsWith(' [HOST]')) { suffix = ' [HOST]'; baseLabel = baseLabel.substr(0, baseLabel.length - 7); }
				else if (baseLabel.endsWith(' [PICKER]')) { suffix = ' [PICKER]'; baseLabel = baseLabel.substr(0, baseLabel.length - 9); }
				while (baseLabel.length > 3 && curMeasuredW > infoW - 2)
				{
					baseLabel = baseLabel.substr(0, baseLabel.length - 1);
					plateTxt.text = baseLabel + '...' + suffix;
					plateTxt.autoSize = true;
					plateTxt.wordWrap = false;
					plateTxt.drawFrame(true);
					curMeasuredW = (plateTxt.textField != null && plateTxt.textField.textWidth > 0) ? Math.ceil(plateTxt.textField.textWidth) : (plateTxt.text.length * fitSize * 0.58);
				}
			}
			plateTxt.autoSize = false;
		}
		plateTxt.alignment = LEFT;
		plateTxt.fieldWidth = infoW;
		plateTxt.wordWrap = false;
		if (plateTxt.textField != null) plateTxt.textField.wordWrap = false;
		plateTxt.drawFrame(true);
		var pNameH:Float = (plateTxt.textField != null && plateTxt.textField.textHeight > 0) ? plateTxt.textField.textHeight : (fitSize + 4);
		plateTxt.setPosition(infoX, Math.round(chipY + (chipH - pNameH) * 0.5) - 1);
		nameplatesGroup.add(plateTxt);

		var pState = resolveCardPingState(playerId);
		var pingRowCy:Float = cardY + 57;
		var pingIcon = new FlxSprite(infoX, Math.round(pingRowCy - 8)).loadGraphic(getPingAntennaGraphic(pState.bars, pState.col));
		pingIcon.origin.set(0, 0);
		pingIcon.offset.set(0, 0);
		pingIcon.scale.set(1.0, 1.0);
		pingIcon.antialiasing = true;
		pingIcon.scrollFactor.set();
		pingIcon.cameras = [camUI];
		nameplatesGroup.add(pingIcon);

		var pingTxt = new FlxText(infoX + 28, 0, Math.max(96, (cardX + cardW - 14) - (infoX + 28)), pState.label + rankSuffix, 13);
		pingTxt.setFormat(Paths.font('loadScreen.ttf'), 14, OnlineUiKit.isDarkMode ? 0xFFF1F5F9 : 0xFF334155, LEFT, OnlineUiKit.isDarkMode ? FlxTextBorderStyle.SHADOW : FlxTextBorderStyle.NONE, 0xB8000000);
		if (OnlineUiKit.isDarkMode) { pingTxt.borderSize = 1.2; pingTxt.shadowOffset.set(0, 1.2); }
		pingTxt.antialiasing = true;
		pingTxt.scrollFactor.set();
		pingTxt.cameras = [camUI];
		pingTxt.wordWrap = false;
		pingTxt.drawFrame(true);
		var pTh:Float = (pingTxt.textField != null && pingTxt.textField.textHeight > 0) ? pingTxt.textField.textHeight : 16;
		pingTxt.y = Math.round(pingRowCy - pTh * 0.5) - 1;
		nameplatesGroup.add(pingTxt);

		var stRgb:Int = stInfo.col & 0xFFFFFF;
		var stTxtCol:Int = OnlineUiKit.isDarkMode
			? (stRgb == 0x4ADE80 ? 0xFFE8FFF2 : (stRgb == 0xFBBF24 ? 0xFFFEF3C7 : (stRgb == 0x38D6FF ? 0xFFE0F7FF : 0xFFE2E8F0)))
			: (stRgb == 0x4ADE80 ? 0xFF14532D : (stRgb == 0xFBBF24 ? 0xFF78350F : (stRgb == 0x38D6FF ? 0xFF0C4A6E : 0xFF334155)));
		var plateStatusTxt = new FlxText(chipX + 19, 0, chipW - 24, stInfo.label, 11);
		plateStatusTxt.setFormat(Paths.font('loadScreenBold.ttf'), 11, stTxtCol, CENTER, FlxTextBorderStyle.NONE, 0);
		plateStatusTxt.antialiasing = true;
		plateStatusTxt.scrollFactor.set();
		plateStatusTxt.cameras = [camUI];
		plateStatusTxt.wordWrap = false;
		plateStatusTxt.drawFrame(true);
		var sTh:Float = (plateStatusTxt.textField != null && plateStatusTxt.textField.textHeight > 0) ? plateStatusTxt.textField.textHeight : 14;
		plateStatusTxt.y = Math.round(chipY + (chipH - sTh) * 0.5) - 1;
		nameplatesGroup.add(plateStatusTxt);

		// Frosted-glass overhead download progress bar cleanly above (or below if near top bar) the player card
		var dlW = Std.int(Math.max(180, Math.min(cardW, 224)));
		var dlH = 30;
		var dlX = Math.max(12, Math.min(FlxG.width - dlW - 12, (cardX + cardW * 0.5) - dlW * 0.5));
		var dlY:Float = (cardY - (dlH + 8) >= 56) ? (cardY - (dlH + 8)) : (cardY + cardH + 8);
		var dlTrackX = 12;
		var dlTrackY = dlH - 8;
		var dlTrackW = dlW - 24;
		var dlTrackH = 4;

		var dlBgBmp = new openfl.display.BitmapData(dlW * 2, dlH * 2, true, 0x00000000);
		var dlSh = new openfl.display.Shape();
		var dg = dlSh.graphics;
		dg.beginFill(0x121622, 0.72);
		dg.lineStyle(1.2, 0xFFFFFF, 0.30);
		dg.drawRoundRect(1, 1, dlW - 2, dlH - 2, 26, 26);
		dg.endFill();
		dg.lineStyle(0, 0, 0);
		dg.beginFill(0xFFFFFF, 0.16);
		dg.drawRoundRect(dlTrackX, dlTrackY, dlTrackW, dlTrackH, 4, 4);
		dg.endFill();
		var dlMat = new openfl.geom.Matrix();
		dlMat.scale(2, 2);
		dlBgBmp.draw(dlSh, dlMat, null, null, null, true);

		var dlBarBg = new FlxSprite(dlX, dlY).loadGraphic(dlBgBmp);
		dlBarBg.origin.set(0, 0);
		dlBarBg.scale.set(0.5, 0.5);
		dlBarBg.width = dlW;
		dlBarBg.height = dlH;
		dlBarBg.antialiasing = true;
		dlBarBg.scrollFactor.set();
		dlBarBg.cameras = [camUI];
		dlBarBg.visible = false;
		nameplatesGroup.add(dlBarBg);

		var dlBarMaxW:Float = dlTrackW;
		var dlFillBmp = new openfl.display.BitmapData(dlTrackW * 2, dlTrackH * 2, true, 0x00000000);
		var dlFSh = new openfl.display.Shape();
		var dfg = dlFSh.graphics;
		dfg.beginFill(0x38A0FF, 0.96);
		dfg.drawRoundRect(0, 0, dlTrackW, dlTrackH, 4, 4);
		dfg.endFill();
		dlFillBmp.draw(dlFSh, dlMat, null, null, null, true);

		var dlBarFill = new FlxSprite(dlX + dlTrackX, dlY + dlTrackY).loadGraphic(dlFillBmp);
		dlBarFill.origin.set(0, 0);
		dlBarFill.scale.set(0.5, 0.5);
		dlBarFill.width = dlTrackW;
		dlBarFill.height = dlTrackH;
		dlBarFill.antialiasing = true;
		dlBarFill.scrollFactor.set();
		dlBarFill.cameras = [camUI];
		dlBarFill.clipRect = new flixel.math.FlxRect(0, 0, 4, dlTrackH * 2);
		dlBarFill.visible = false;
		nameplatesGroup.add(dlBarFill);

		var dlBarTxt = new FlxText(dlX + 12, dlY + 5, dlW - 24, 'Downloading...  0%', 11);
		dlBarTxt.setFormat(Paths.font('loadScreenBold.ttf'), 11, 0xFFE2E8F0, CENTER);
		dlBarTxt.antialiasing = true;
		dlBarTxt.scrollFactor.set();
		dlBarTxt.cameras = [camUI];
		dlBarTxt.wordWrap = false;
		dlBarTxt.visible = false;
		nameplatesGroup.add(dlBarTxt);

		// Immediately apply current camera zoom card scale so newly created/rebuilt cards
		// never spawn oversized with stale blur until a camera move occurs
		var initCardScale:Float = Math.max(0.58, Math.min(1.0, _stageCamZoomMult));
		if (initCardScale < 0.995 && plateBg != null)
		{
			var baseH:Float = (plateBg.frameHeight > 0) ? plateBg.frameHeight : plateBg.height;
			var ax:Float = plateBg.x + plateBg.origin.x;
			var ay:Float = plateBg.y + plateBg.origin.y + (baseH * 0.5);
			inline function scaleInitPart(sp:FlxSprite):Void
			{
				if (sp == null) return;
				var px = sp.x + sp.origin.x;
				var py = sp.y + sp.origin.y;
				sp.x = (ax + (px - ax) * initCardScale) - sp.origin.x;
				sp.y = (ay + (py - ay) * initCardScale) - sp.origin.y;
				sp.scale.set(sp.scale.x * initCardScale, sp.scale.y * initCardScale);
			}
			scaleInitPart(plateBg);
			scaleInitPart(plateTxt);
			scaleInitPart(plateAvatar);
			scaleInitPart(plateAvatarIcon);
			scaleInitPart(plateStatusTxt);
			scaleInitPart(pingIcon);
			scaleInitPart(pingTxt);
			scaleInitPart(dlBarBg);
			scaleInitPart(dlBarFill);
			scaleInitPart(dlBarTxt);
			_cardZoomScales.set(playerId, initCardScale);
			if (blurBd != null)
			{
				var sxScaled:Float = plateBg.x + plateBg.origin.x * (1.0 - initCardScale);
				var syScaled:Float = plateBg.y + plateBg.origin.y * (1.0 - initCardScale);
				var existingB:BitmapData = (plateBg.graphic != null) ? plateBg.graphic.bitmap : null;
				var reBmp:BitmapData = (existingB != null && existingB.readable && existingB.image != null && existingB.width == cardW && existingB.height == cardH) ? existingB : null;
				var nb = OnlineUiKit.buildFrostedCardBitmap(blurBd, sxScaled, syScaled, cardW, cardH, 22, plateFill, rimCol, 1.0, 0.14, initCardScale, reBmp);
				if (nb != null && reBmp != null)
				{
					plateBg.dirty = true;
				}
			}
		}

		return {
			bg: plateBg, txt: plateTxt, avatar: plateAvatar, avatarIcon: plateAvatarIcon,
			avatarHash: hasAvPhoto ? meta.hash : '',
			tagsSig: cardTagsSig,
			statusTxt: plateStatusTxt, statusStr: stInfo.label, statusCol: stInfo.col,
			pillY: cardY, pingBg: null, pingIcon: pingIcon, pingTxt: pingTxt,
			pingStr: pState.label, pingCol: pState.col, pingBars: pState.bars, pingW: Std.int(infoW),
			dlBarBg: dlBarBg, dlBarFill: dlBarFill, dlBarTxt: dlBarTxt, dlBarMaxW: dlBarMaxW
		};
	}

	function formatPlayerTag(name:String, isHost:Bool, isDj:Bool):String
	{
		var tagTxt = name + (isHost ? ' [HOST]' : (isDj ? ' [PICKER]' : ''));
		if (tagTxt.length > 20) tagTxt = tagTxt.substr(0, 19) + '.';
		return tagTxt;
	}

	function spawnOnePlannedActor(entry:LobbySpawnPlanEntry)
	{
		if (!_stateAlive || !exists || !alive || entry == null) return;
		var anc = getStageSlotAnchor(entry.bfSide, entry.slotIndex);
		var slotCenterX:Float = anc.x;
		var floorY:Float = anc.y;

		var swapOrig = _actorSwapOrigin.get(entry.playerId);
		_actorSwapOrigin.remove(entry.playerId);
		var prevActor = stageActors.get(entry.playerId);
		var keepHotGfx = false;
		if (prevActor != null && prevActor.charKey != null && entry.charKey != null)
		{
			var pParts = prevActor.charKey.split('::');
			var nParts = entry.charKey.split('::');
			if (pParts.length >= 2 && nParts.length >= 2 && pParts.slice(0, pParts.length - 1).join('::') == nParts.slice(0, nParts.length - 1).join('::'))
				keepHotGfx = true;
		}
		// remove previous actor & free its old spritesheet before loading the replacement
		removeStageActor(entry.playerId, !keepHotGfx);

		var preKeys:Map<String, Bool> = new Map();
		for (k in Paths.currentTrackedAssets.keys()) preKeys.set(k, true);

		var spawnCharId = entry.canLoadModChar ? entry.wantChar : (entry.bfSide ? 'bf' : 'pico');
		var spawnMode = entry.canLoadModChar ? entry.sourceMode : 'vanilla';
		if (spawnMode == 'vanilla' && entry.preImage != null && entry.preCacheKey != null && entry.preCacheKey.length > 0)
		{
			OnlineCharPreviewUtil.injectPreDecodedImage({
				image: entry.preImage,
				cacheKey: entry.preCacheKey,
				pngPath: '',
				isCodename: false
			});
		}
		var _asT0:Float = haxe.Timer.stamp();
		var spawned = spawnIsolatedLobbyChar(
			spawnCharId,
			entry.bfSide,
			spawnMode,
			entry.modFolder,
			entry.skinKind,
			entry.skinModFolder,
			entry.canLoadModChar ? entry.preImage : null,
			entry.preImageKey,
			entry.preCacheKey,
			entry.preIsCodename,
			entry.preCodenamePng
		);
		var _asDtMs:Int = Math.round((haxe.Timer.stamp() - _asT0) * 1000);
		if (_asDtMs >= 15)
			backend.DebugTrace.code('ONL:ACTOR_SPAWN', 'char=' + spawnCharId + ' mode=' + spawnMode + ' dt=' + _asDtMs + 'ms');
		entry.preImage = null;
		var ch = spawned.char;
		var newKeys:Array<String> = (keepHotGfx && _lobbyOwnedGraphicKeys.exists(entry.playerId))
			? _lobbyOwnedGraphicKeys.get(entry.playerId).copy()
			: [];
		for (k in Paths.currentTrackedAssets.keys())
		{
			if (!preKeys.exists(k) && !newKeys.contains(k)) newKeys.push(k);
		}
		if (ch == null)
		{
			if (newKeys.length > 0) _lobbyOwnedGraphicKeys.set(entry.playerId, newKeys);
			if (!keepHotGfx) disposeActorOwnedGraphics(entry.playerId, false);
			return;
		}
		if (ch.graphic != null && ch.graphic.key != null && Paths.currentTrackedAssets.exists(ch.graphic.key) && !newKeys.contains(ch.graphic.key))
			newKeys.push(ch.graphic.key);
		if (ch.frames != null && ch.frames.parent != null && ch.frames.parent.key != null && Paths.currentTrackedAssets.exists(ch.frames.parent.key) && !newKeys.contains(ch.frames.parent.key))
			newKeys.push(ch.frames.parent.key);
		if (newKeys.length > 0) _lobbyOwnedGraphicKeys.set(entry.playerId, newKeys);

		var isPlaceholder = !entry.canLoadModChar || spawned.usedFallback;
		var isCustomSkin = (entry.sourceMode == 'playerSkin');
		if (entry.playerId != OnlineManager.myId)
			OnlineManager.setPeerSkinRenderMissing(entry.playerId, isCustomSkin ? entry.wantChar : '', isCustomSkin && isPlaceholder);
		var nativeSX:Float = ch.scale.x;
		var nativeSY:Float = ch.scale.y;

		ch.scrollFactor.set(1, 1);
		ch.cameras = [camStage];
		trimTrailingBlankIdleFrames(ch);
		ch.enableOnlineMirrorOffsets();
		ch.dance();

		var grounded = applyStageScaleAndAnchorToChar(ch, nativeSX, nativeSY, entry.bfSide, isCustomSkin, isPlaceholder, slotCenterX, floorY);
		var shiftedAnchor:Bool = syncLiveNativePsychAnchorIfNeeded(ch, entry.bfSide, entry.slotIndex, isCustomSkin, isPlaceholder);
		if (shiftedAnchor)
		{
			anc = getStageSlotAnchor(entry.bfSide, entry.slotIndex);
			slotCenterX = anc.x;
			floorY = anc.y;
			grounded = applyStageScaleAndAnchorToChar(ch, nativeSX, nativeSY, entry.bfSide, isCustomSkin, isPlaceholder, slotCenterX, floorY);
			frameCameraForCurrentStageAnchors(false);
			repositionStageActorsToStageAnchors();
		}
		var idleName = ch.getAnimationName();
		var finalX:Float = ch.x;
		var finalY:Float = ch.y;
		var finalSX:Float = ch.scale.x;
		var finalSY:Float = ch.scale.y;
		var isSideSwap:Bool = (swapOrig != null && swapOrig.bfSide != entry.bfSide);
		if (isSideSwap)
		{
			_actorDragTargets.remove(entry.playerId);
			OnlineManager.lobbyCharOffsets.remove(entry.playerId);
		}
		var savedDrag = isSideSwap ? null : _actorDragTargets.get(entry.playerId);
		if (!isSideSwap && savedDrag == null) savedDrag = OnlineManager.lobbyCharOffsets.get(entry.playerId);
		var initOx:Float = (savedDrag != null) ? savedDrag.ox : 0.0;
		var initOy:Float = (savedDrag != null) ? savedDrag.oy : 0.0;
		var dispX:Float = finalX + initOx;
		var dispY:Float = finalY + initOy;
		ch.setPosition(dispX, dispY);
		stageCharsGroup.add(ch);
		if (isSideSwap && !ClientPrefs.data.reduceMotion)
		{
			// smooth cross-stage horizontal glide when clicking switch team
			var bfOnRight = (_stageBfSlot0X >= _stageDadSlot0X);
			var slideDx:Float = (entry.bfSide == bfOnRight) ? -320.0 : 320.0;
			ch.x = dispX + slideDx;
			ch.y = dispY;
			ch.alpha = 0.0;
			FlxTween.tween(ch, {x: dispX, alpha: 1.0}, 0.28, {ease: FlxEase.quartOut});
		}
		else if (!ClientPrefs.data.reduceMotion)
		{
			ch.alpha = 0;
			ch.y = dispY - 40;
			ch.scale.set(finalSX * 0.84, finalSY * 1.12);
			FlxTween.tween(ch, {alpha: 1.0, y: dispY}, 0.34, {ease: FlxEase.backOut});
			FlxTween.tween(ch.scale, {x: finalSX, y: finalSY}, 0.38, {ease: FlxEase.elasticOut});
		}

		var lipOv:FlxSprite = null;
		#if flxanimate
		var hintMod:String = (entry.skinModFolder != null && entry.skinModFolder.length > 0) ? entry.skinModFolder : entry.modFolder;
		lipOv = states.stages.Sserafim.createStandaloneLipOverlay(ch, camStage, hintMod);
		if (lipOv != null)
			stageCharsGroup.add(lipOv);
		#end

		var tagTxt = formatPlayerTag(entry.playerName, entry.isHost, entry.isDj);
		var plate = buildActorNameplate(slotCenterX + initOx, dispY + grounded.bounds.top, entry.bfSide, tagTxt, entry.playerId);
		if (isSideSwap && !ClientPrefs.data.reduceMotion)
		{
			var pSlideDx:Float = entry.bfSide ? -150.0 : 150.0;
			inline function tweenSwapEl(sp:FlxSprite)
			{
				if (sp == null) return;
				var tx:Float = sp.x;
				sp.x = tx + pSlideDx;
				sp.alpha = 0.0;
				FlxTween.tween(sp, {x: tx, alpha: 1.0}, 0.28, {ease: FlxEase.quartOut});
			}
			tweenSwapEl(plate.bg);
			tweenSwapEl(plate.txt);
			tweenSwapEl(plate.avatar);
			tweenSwapEl(plate.avatarIcon);
			tweenSwapEl(plate.statusTxt);
			tweenSwapEl(plate.pingIcon);
			tweenSwapEl(plate.pingTxt);
			_blurDirty = true;
			_blurSettleTimer = 0.32;
		}

		stageActors.set(entry.playerId, {
			playerId: entry.playerId,
			bfSide: entry.bfSide,
			char: ch,
			lipOverlay: lipOv,
			charKey: entry.charKey,
			isPlaceholder: isPlaceholder,
			isCustomSkin: isCustomSkin,
			nativeScaleX: nativeSX,
			nativeScaleY: nativeSY,
			slotIndex: entry.slotIndex,
			tagTxt: tagTxt,
			plateBg: plate.bg,
			plateTxt: plate.txt,
			plateAvatar: plate.avatar,
			plateAvatarIcon: plate.avatarIcon,
			plateAvatarHash: plate.avatarHash,
			plateTagsSig: plate.tagsSig,
			plateStatusTxt: plate.statusTxt,
			plateStatusStr: plate.statusStr,
			plateStatusCol: plate.statusCol,
			pingBg: plate.pingBg,
			pingIcon: plate.pingIcon,
			pingTxt: plate.pingTxt,
			pingStr: plate.pingStr,
			pingCol: plate.pingCol,
			pingBars: plate.pingBars,
			pingW: plate.pingW,
			dlBarBg: plate.dlBarBg,
			dlBarFill: plate.dlBarFill,
			dlBarTxt: plate.dlBarTxt,
			dlBarMaxW: plate.dlBarMaxW,
			dlLastPct: -1,
			bfSideFlag: entry.bfSide,
			heightScale: grounded.heightScale,
			baseOffX: grounded.baseOffX,
			baseOffY: grounded.baseOffY,
			idleRawX: (idleName != null) ? ch.getEffectiveAnimOffsetX(idleName) : grounded.idleRawX,
			idleRawY: grounded.idleRawY,
			lastAnim: idleName != null ? idleName : '',
			lastFrameW: ch.getLiveMirrorFrameWidth(),
			poseTimer: 0,
			heldDir: -1,
			holdElapsed: 0.0,
			holdRepeatTimer: 0.0,
			holdTimeout: 0.0,
			bounds: grounded.bounds,
			baseWorldX: finalX,
			baseWorldY: finalY,
			basePlateX: plate.bg != null ? plate.bg.x : 0.0,
			basePlateY: plate.bg != null ? plate.bg.y : 0.0,
			dragOx: initOx,
			dragOy: initOy
		});
		var spawnedActor = stageActors.get(entry.playerId);
		if (spawnedActor != null) applyLobbyShaderToSingleActor(spawnedActor);

		if (_rosterSeeded && !_knownMemberIds.exists(entry.playerId))
		{
			_knownMemberIds.set(entry.playerId, true);
			var screenCenterX = worldToScreenX(slotCenterX, 1.0);
			var screenFootY = worldToScreenY(floorY, 1.0);
			spawnPlayerJoinBurst(screenCenterX, screenFootY, plate.pillY - 6, entry.bfSide, entry.playerName);
		}
	}

	function applyLobbyStagePlan(plan:Array<LobbySpawnPlanEntry>, presentIds:Map<String, Bool>)
	{
		if (!_stateAlive || !exists || !alive) return;

		var activeIds:Map<String, Bool> = new Map();
		for (e in plan) activeIds.set(e.playerId, true);

		var toRemove:Array<String> = [];
		for (pid in stageActors.keys())
			if (!activeIds.exists(pid)) toRemove.push(pid);
		for (pid in toRemove) removeStageActor(pid);

		// cancel any queued spawns for removed players
		_pendingSpawnQueue = _pendingSpawnQueue.filter(function(q) return activeIds.exists(q.playerId));

		// incremental diff: reuse unchanged actors untouched; only queue new/changed/upgrading actors
		var newlyQueued = 0;
		for (entry in plan)
		{
			var existing = stageActors.get(entry.playerId);
			var tagTxt = formatPlayerTag(entry.playerName, entry.isHost, entry.isDj);
			var existingValid = (existing != null && existing.char != null
				&& (existing.char.isAnimateAtlas || (existing.char.frames != null && Paths.isGraphicValid(existing.char.graphic))));
			var sameCharLoaded = (existingValid && existing.charKey == entry.charKey
				&& (!existing.isPlaceholder || !entry.canLoadModChar));

			if (sameCharLoaded)
			{
				entry.preImage = null;
				var anc = getStageSlotAnchor(entry.bfSide, entry.slotIndex);
				var slotCenterX:Float = anc.x;
				var floorY:Float = anc.y;
				var movedSlot = (existing.slotIndex != entry.slotIndex || existing.bfSide != entry.bfSide);
				if (movedSlot)
					OnlineManager.lobbyCharOffsets.remove(entry.playerId);
				var targetCharX:Float = existing.char.x;
				var targetCharY:Float = existing.char.y;
				var oldPlateX:Float = (existing.plateBg != null) ? existing.plateBg.x : 0.0;
				var oldPlateY:Float = (existing.plateBg != null) ? existing.plateBg.y : 0.0;
				var hadOldPlate:Bool = (existing.plateBg != null);
				if (movedSlot && existing.bounds != null)
				{
					var visCenterX = (existing.bounds.left + existing.bounds.right) * 0.5;
					targetCharX = Math.round(slotCenterX - visCenterX);
					targetCharY = Math.round(floorY - existing.bounds.bottom);
					FlxTween.cancelTweensOf(existing.char);
					if (!ClientPrefs.data.reduceMotion)
						FlxTween.tween(existing.char, {x: targetCharX, y: targetCharY}, 0.28, {ease: FlxEase.quartOut});
					else
					{
						existing.char.x = targetCharX;
						existing.char.y = targetCharY;
					}
					existing.slotIndex = entry.slotIndex;
					existing.bfSide = entry.bfSide;
					existing.baseWorldX = targetCharX;
					existing.baseWorldY = targetCharY;
					existing.dragOx = 0.0;
					existing.dragOy = 0.0;
					_actorDragTargets.remove(entry.playerId);
				}
				var liveAvInfo = resolveMemberCardMeta(entry.playerId);
				var liveAvReady:Bool = (liveAvInfo.hash.length > 0 && online.OnlineAvatarManager.getBitmap(liveAvInfo.name, liveAvInfo.hash, false) != null);
				var wantAvHash:String = liveAvReady ? liveAvInfo.hash : '';
				var wantTagsSig:String = online.OnlineTagChip.signature(liveAvInfo.tags);
				var avatarChanged = (existing.plateAvatarHash != wantAvHash || existing.plateTagsSig != wantTagsSig);
				if (movedSlot || existing.tagTxt != tagTxt || avatarChanged)
				{
					if (existing.plateBg != null) disposeActorPlateSprite(existing.plateBg);
					if (existing.plateTxt != null) { FlxTween.cancelTweensOf(existing.plateTxt); nameplatesGroup.remove(existing.plateTxt, true); try { existing.plateTxt.destroy(); } catch (_:Dynamic) {} }
					if (existing.plateAvatar != null) { FlxTween.cancelTweensOf(existing.plateAvatar); nameplatesGroup.remove(existing.plateAvatar, true); try { existing.plateAvatar.destroy(); } catch (_:Dynamic) {} }
					if (existing.plateAvatarIcon != null) { FlxTween.cancelTweensOf(existing.plateAvatarIcon); nameplatesGroup.remove(existing.plateAvatarIcon, true); try { existing.plateAvatarIcon.destroy(); } catch (_:Dynamic) {} }
					if (existing.plateStatusTxt != null) { FlxTween.cancelTweensOf(existing.plateStatusTxt); nameplatesGroup.remove(existing.plateStatusTxt, true); try { existing.plateStatusTxt.destroy(); } catch (_:Dynamic) {} }
					if (existing.pingBg != null) { nameplatesGroup.remove(existing.pingBg, true); try { existing.pingBg.destroy(); } catch (_:Dynamic) {} }
					if (existing.pingIcon != null) { nameplatesGroup.remove(existing.pingIcon, true); try { existing.pingIcon.destroy(); } catch (_:Dynamic) {} }
					if (existing.pingTxt != null) { nameplatesGroup.remove(existing.pingTxt, true); try { existing.pingTxt.destroy(); } catch (_:Dynamic) {} }
					if (existing.dlBarBg != null) { nameplatesGroup.remove(existing.dlBarBg, true); try { existing.dlBarBg.destroy(); } catch (_:Dynamic) {} }
					if (existing.dlBarFill != null) { nameplatesGroup.remove(existing.dlBarFill, true); try { existing.dlBarFill.destroy(); } catch (_:Dynamic) {} }
					if (existing.dlBarTxt != null) { nameplatesGroup.remove(existing.dlBarTxt, true); try { existing.dlBarTxt.destroy(); } catch (_:Dynamic) {} }
					var headY = targetCharY + (existing.bounds != null ? existing.bounds.top : 0);
					var plate = buildActorNameplate(slotCenterX + (movedSlot ? 0.0 : existing.dragOx), headY, entry.bfSide, tagTxt, entry.playerId);
					if (movedSlot && hadOldPlate && !ClientPrefs.data.reduceMotion)
					{
						var nPx:Float = plate.bg.x;
						var nPy:Float = plate.bg.y;
						var dxP:Float = oldPlateX - nPx;
						var dyP:Float = oldPlateY - nPy;
						inline function tweenChild(sp:FlxSprite)
						{
							if (sp == null) return;
							var nx:Float = sp.x;
							var ny:Float = sp.y;
							sp.setPosition(nx + dxP, ny + dyP);
							FlxTween.tween(sp, {x: nx, y: ny}, 0.28, {ease: FlxEase.quartOut});
						}
						tweenChild(plate.bg);
						tweenChild(plate.txt);
						tweenChild(plate.avatar);
						tweenChild(plate.avatarIcon);
						tweenChild(plate.statusTxt);
						tweenChild(plate.pingIcon);
						tweenChild(plate.pingTxt);
						_blurDirty = true;
						_blurSettleTimer = 0.32;
					}
					existing.plateBg = plate.bg;
					existing.plateTxt = plate.txt;
					existing.plateAvatar = plate.avatar;
					existing.plateAvatarIcon = plate.avatarIcon;
					existing.plateAvatarHash = plate.avatarHash;
					existing.plateTagsSig = plate.tagsSig;
					existing.plateStatusTxt = plate.statusTxt;
					existing.plateStatusStr = plate.statusStr;
					existing.plateStatusCol = plate.statusCol;
					existing.pingBg = plate.pingBg;
					existing.pingIcon = plate.pingIcon;
					existing.pingTxt = plate.pingTxt;
					existing.pingStr = plate.pingStr;
					existing.pingCol = plate.pingCol;
					existing.pingBars = plate.pingBars;
					existing.pingW = plate.pingW;
					existing.dlBarBg = plate.dlBarBg;
					existing.dlBarFill = plate.dlBarFill;
					existing.dlBarTxt = plate.dlBarTxt;
					existing.dlBarMaxW = plate.dlBarMaxW;
					existing.dlLastPct = -1;
					existing.tagTxt = tagTxt;
					existing.basePlateX = plate.bg != null ? plate.bg.x : 0.0;
					existing.basePlateY = plate.bg != null ? plate.bg.y : 0.0;
				}
			}
			else
			{
				if (existing != null && existing.char != null && existing.bfSide != entry.bfSide)
					_actorSwapOrigin.set(entry.playerId, {x: existing.char.x, y: existing.char.y, bfSide: existing.bfSide});
				// replace any older queued task for this player
				_pendingSpawnQueue = _pendingSpawnQueue.filter(function(q) return q.playerId != entry.playerId);
				_pendingSpawnQueue.push(entry);
				newlyQueued++;
			}
		}

		var stalePhIds:Array<String> = [];
		for (phId in _loadingPlaceholders.keys())
			if (!activeIds.exists(phId)) stalePhIds.push(phId);
		for (spid in stalePhIds)
			clearSlotLoadingPlaceholder(spid);

		for (pid in presentIds.keys())
		{
			if (!_rosterSeeded || !_knownMemberIds.exists(pid))
				_knownMemberIds.set(pid, true);
		}
		var staleIds:Array<String> = [];
		for (kid in _knownMemberIds.keys())
			if (!presentIds.exists(kid)) staleIds.push(kid);
		for (sid in staleIds)
			_knownMemberIds.remove(sid);
		_rosterSeeded = true;
	}

	function openLocalCoopModal()
	{
		openSubState(new online.substates.LocalCoopSubState(
			function()
			{
				refreshUI();
				rebuildLobbyStageChars();
			},
			function(slotIdx:Int)
			{
				if (slotIdx == 0)
				{
					OnlineManager.setPickingSkin(true);
					openSubState(new OnlineCharacterSelectSubState(function(_)
					{
						refreshUI();
						rebuildLobbyStageChars();
					}));
				}
				else
				{
					openSubState(new OnlineCharacterSelectSubState(function(chosen:String)
					{
						online.LocalCoopManager.p2Skin = (chosen != null) ? chosen.trim() : '';
						refreshUI();
						rebuildLobbyStageChars();
					}, online.LocalCoopManager.p2Skin));
				}
			}
		));
	}

	function rebuildLobbyStageChars()
	{
		var r = OnlineManager.room;
		if (r == null) return;

		var mePlayer = OnlineManager.getLocalPlayer();
		var progSnap = OnlineModSync.getProgressSnapshot();
		var isProvider = OnlineManager.isSongProvider();
		var downloadActive:Bool = !r.isBaseSong && !isProvider && (progSnap.active || (mePlayer != null && mePlayer.modState != 'ready'));

		var active:Array<OnlinePlayer> = [];
		var presentIds:Map<String, Bool> = new Map();
		// do not include progSnap.filesDone in sigParts - otherwise every downloaded file cancels & restarts
		// PNG decoding mid-flight so characters never finish loading while streaming
		var optModeTag:String = OnlineCharPreviewUtil.getRoomOptModeTag();
		var meReadyFlag:Int = (mePlayer != null && mePlayer.modState == 'ready') ? 1 : 0;
		var localP2On:Bool = online.LocalCoopManager.isActiveInRoom() && mePlayer != null;
		var localP2SkinSig:String = (localP2On && r.allowSkins && online.LocalCoopManager.p2Skin != null) ? online.LocalCoopManager.p2Skin.trim() : '';
		var roomVt:String = OnlineManager.resolveRoomVoiceTrack(r);
		var sigParts:Array<String> = ['${r.song}::${r.diff}::$roomVt::${r.modFolder}::${r.isBaseSong ? 1 : 0}::${downloadActive ? 1 : 0}::$meReadyFlag::${OnlineManager.areCustomSkinsVisible() ? 1 : 0}::$optModeTag::p2=${localP2On ? 1 : 0}:$localP2SkinSig:${online.LocalCoopManager.p2Device}:${online.LocalCoopManager.p2SameTeam ? 1 : 0}'];
		for (m in r.members)
		{
			if (m == null) continue;
			if (m.id != null) presentIds.set(m.id, true);
			if (m.isSpectator) continue;
			active.push(m);
			var effSkin = (r.allowSkins && m.skin != null && OnlineManager.shouldDisplayPlayerSkin(m.id)) ? m.skin : '';
			sigParts.push('${m.id}:${m.bfSide ? 1 : 0}:$effSkin:${m.isHost ? 1 : 0}:${m.id == r.songSelectorId ? 1 : 0}:${OnlineManager.formatMemberDisplay(m)}');
		}
		if (localP2On)
			presentIds.set(online.LocalCoopManager.LOCAL_P2_ID, true);
		var sig = sigParts.join('|');
		if (sig == _stageRosterSig) return;
		_stageRosterSig = sig;

		// snapshot all main-thread-only data before launching async background worker
		var myGen = ++_stagePrepGen;
		var baseCharsMain = resolveBaseEmbeddedSongChars(r);
		var baseCharSet = getBaseCharNameSet();
		var enabledModsSnap:Array<String> = #if (sys && MODS_ALLOWED) Mods.parseList().enabled.copy() #else [] #end;
		var roomSnap = {
			song: r.song,
			songPath: r.songPath,
			diff: r.diff,
			voiceTrack: roomVt,
			modFolder: r.modFolder,
			modTitle: r.modTitle,
			isBaseSong: r.isBaseSong,
			isCodename: r.isCodename,
			allowSkins: r.allowSkins,
			streamOptimized: r.streamOptimized,
			songSelectorId: r.songSelectorId
		};
		var existingSnap:Map<String, {charKey:String, isPlaceholder:Bool}> = new Map();
		for (pid => act in stageActors)
		{
			if (act != null)
				existingSnap.set(pid, {charKey: act.charKey, isPlaceholder: act.isPlaceholder});
		}
		var trackedKeysSnap:Map<String, Bool> = new Map();
		for (k in Paths.currentTrackedAssets.keys()) trackedKeysSnap.set(k, true);

		var dadList:Array<{id:String, name:String, isHost:Bool, isDj:Bool, skin:String}> = [];
		var bfList:Array<{id:String, name:String, isHost:Bool, isDj:Bool, skin:String}> = [];
		for (p in active)
		{
			var item = {
				id: p.id,
				name: OnlineManager.formatMemberDisplay(p),
				isHost: p.isHost,
				isDj: (r.songSelectorId != null && r.songSelectorId == p.id && !p.isHost),
				skin: (r.allowSkins && p.skin != null && OnlineManager.shouldDisplayPlayerSkin(p.id)) ? p.skin.trim() : ''
			};
			if (p.bfSide) bfList.push(item);
			else dadList.push(item);
		}
		if (localP2On)
		{
			var esLang:Bool = (ClientPrefs.data != null && ClientPrefs.data.language != null
				&& ClientPrefs.data.language.toLowerCase().startsWith('es'));
			var p2Item = {
				id: online.LocalCoopManager.LOCAL_P2_ID,
				name: online.LocalCoopManager.getP2DisplayName(esLang),
				isHost: false,
				isDj: false,
				skin: localP2SkinSig
			};
			if (online.LocalCoopManager.getP2BfSide(mePlayer.bfSide)) bfList.push(p2Item);
			else dadList.push(p2Item);
		}

		// instant main-thread fast path for switch team when song chars are already cached & no disk decoding is needed
		var songCharsCacheKey = '${roomSnap.modFolder}::${roomSnap.song}::${roomSnap.songPath}::${roomSnap.diff}::${roomSnap.voiceTrack}::${roomSnap.isBaseSong ? 1 : 0}';
		var noSongSelected:Bool = (roomSnap.song == null || roomSnap.song.trim().length == 0);
		var hasBaseMixMain = roomSnap.isBaseSong && extractVSliceMixInfo(roomSnap.song, roomSnap.songPath, roomSnap.diff, roomSnap.voiceTrack).mixTag.length > 0;
		var fastSongChars:{p1:String, p2:String, charMod:String} = noSongSelected
			? {p1: '', p2: '', charMod: ''}
			: ((roomSnap.isBaseSong && (!hasBaseMixMain || baseCharsMain.p1.length > 0 || baseCharsMain.p2.length > 0))
				? {p1: baseCharsMain.p1, p2: baseCharsMain.p2, charMod: ''}
				: (_cachedSongCharsKey == songCharsCacheKey ? _cachedSongChars : null));
		var fastHasSongChars:Bool = noSongSelected || (roomSnap.isBaseSong && !hasBaseMixMain) || (fastSongChars != null && (fastSongChars.p1.length > 0 || fastSongChars.p2.length > 0));
		if (!downloadActive && fastSongChars != null && fastHasSongChars && !hasPendingLobbyCharUpgrade() && Lambda.count(stageActors) > 0)
		{
			var canRunSync = true;
			var fastPlan:Array<LobbySpawnPlanEntry> = [];
			function tryBuildFastTeam(list:Array<{id:String, name:String, isHost:Bool, isDj:Bool, skin:String}>, isBf:Bool)
			{
				for (i in 0...list.length)
				{
					if (!canRunSync) return;
					var p = list[i];
					var wantChar = '';
					var sourceMode = 'vanilla';
					var entryModFolder:String = (fastSongChars.charMod != null && fastSongChars.charMod.length > 0) ? fastSongChars.charMod : roomSnap.modFolder;
					if (roomSnap.allowSkins && p.skin.length > 0)
					{
						wantChar = p.skin;
						sourceMode = 'playerSkin';
					}
					else if (!noSongSelected)
					{
						var fromSong = isBf ? fastSongChars.p1 : fastSongChars.p2;
						if (fromSong.length > 0)
						{
							wantChar = fromSong;
							sourceMode = (!roomSnap.isBaseSong || (fastSongChars.charMod != null && fastSongChars.charMod.length > 0)) ? 'songMod' : 'vanilla';
						}
						else
						{
							wantChar = isBf ? 'bf' : 'pico';
							sourceMode = 'vanilla';
						}
					}
					else
					{
						wantChar = isBf ? 'bf' : 'pico';
						sourceMode = 'vanilla';
					}
					var charKey = (sourceMode == 'playerSkin')
						? 'playerSkin::$optModeTag::$wantChar::${isBf ? 1 : 0}'
						: '$sourceMode::$optModeTag::$entryModFolder::$wantChar::${isBf ? 1 : 0}';
					var prev = existingSnap.get(p.id);
					var alreadyLoadedExact = (prev != null && prev.charKey == charKey && !prev.isPlaceholder);
					var prevSameBaseSkin = (sourceMode == 'playerSkin' && prev != null && !prev.isPlaceholder && prev.charKey != null && prev.charKey.startsWith('playerSkin::$optModeTag::$wantChar::'));
					// only run synchronously if actor is unchanged, same already-loaded skin flipping side, or tiny vanilla char
					if (!alreadyLoadedExact && !prevSameBaseSkin && sourceMode != 'vanilla')
					{
						canRunSync = false;
						return;
					}
					fastPlan.push({
						playerId: p.id,
						playerName: p.name,
						isHost: p.isHost,
						isDj: p.isDj,
						bfSide: isBf,
						slotIndex: i,
						wantChar: wantChar,
						sourceMode: sourceMode,
						modFolder: entryModFolder,
						charKey: charKey,
						skinKind: '',
						skinModFolder: '',
						canLoadModChar: true,
						preImage: null,
						preImageKey: '',
						preCacheKey: '',
						preIsCodename: false,
						preCodenamePng: ''
					});
				}
			}
			tryBuildFastTeam(dadList, false);
			tryBuildFastTeam(bfList, true);
			if (canRunSync)
			{
				_stagePrepRunning = false;
				applyLobbyStagePlan(fastPlan, presentIds);
				var drained = 0;
				while (_pendingSpawnQueue.length > 0 && drained < 2)
				{
					try { spawnOnePlannedActor(_pendingSpawnQueue.shift()); } catch (e:Dynamic) { trace('[OnlineRoomState] fast swap spawn error: $e'); }
					drained++;
				}
				return;
			}
		}

		// immediately dispose swapped skins to reclaim RAM and display silhouette + spinning ring while decoding off-thread
		inline function prepareSlotPlaceholderIfChanging(itemId:String, itemSkin:String, isBf:Bool, slotIdx:Int)
		{
			var curAct = stageActors.get(itemId);
			if (curAct == null)
			{
				ensureSlotLoadingPlaceholder(itemId, isBf, slotIdx);
				return;
			}
			var wantPrefix:String = (roomSnap.allowSkins && itemSkin.length > 0)
				? 'playerSkin::$optModeTag::$itemSkin::'
				: null;
			var skinSwapped:Bool = (wantPrefix != null && (curAct.charKey == null || !curAct.charKey.startsWith(wantPrefix)))
				|| (wantPrefix == null && curAct.isCustomSkin);
			if (skinSwapped)
			{
				removeStageActor(itemId, true);
				ensureSlotLoadingPlaceholder(itemId, isBf, slotIdx);
			}
		}
		for (di in 0...dadList.length)
			prepareSlotPlaceholderIfChanging(dadList[di].id, dadList[di].skin, false, di);
		for (bi in 0...bfList.length)
			prepareSlotPlaceholderIfChanging(bfList[bi].id, bfList[bi].skin, true, bi);

		#if sys
		_stagePrepRunning = true;
		Thread.create(function()
		{
			if (!_stateAlive || myGen != _stagePrepGen) return;

			var songChars:{p1:String, p2:String, charMod:String} = (roomSnap.isBaseSong && (baseCharsMain.p1.length > 0 || baseCharsMain.p2.length > 0))
				? {p1: baseCharsMain.p1, p2: baseCharsMain.p2, charMod: ''}
				: {p1: '', p2: '', charMod: ''};
			if (songChars.p1.length == 0 && songChars.p2.length == 0 && roomSnap.song != null && roomSnap.song.trim().length > 0)
			{
				songChars = resolveSelectedSongCharsDiskOnly(
					roomSnap.modFolder,
					roomSnap.song,
					roomSnap.songPath,
					roomSnap.diff,
					roomSnap.isBaseSong,
					roomSnap.isCodename == true,
					roomSnap.voiceTrack,
					enabledModsSnap
				);
			}
			// if base song with a mix has not finished downloading its mix files yet, keep placeholder/upgradeable state
			var waitingBaseMixDl:Bool = roomSnap.isBaseSong && hasBaseMixMain && downloadActive && (songChars.charMod == null || songChars.charMod.length == 0);

			var effectiveCharMod:String = (songChars.charMod != null && songChars.charMod.length > 0) ? songChars.charMod : roomSnap.modFolder;
			var safeMod = OnlineModSync.sanitizeModFolder(effectiveCharMod);
			var cacheRoot = safeMod.length > 0 ? (OnlineModSync.getGuestTargetRoot(safeMod, true) + '/') : '';
			var optRoot = safeMod.length > 0 ? (OnlineModSync.getHostOptMirrorRoot(safeMod) + '/') : '';
			var modRoot = safeMod.length > 0 ? (mobile.StorageUtil.getModsDirectory() + safeMod + '/') : '';
			var rootMods = mobile.StorageUtil.getModsDirectory();
			var activeCache = '';
			if (!isProvider && cacheRoot.length > 0 && FileSystem.exists(cacheRoot))
				activeCache = cacheRoot;
			else if (isProvider && roomSnap.streamOptimized && optRoot.length > 0 && FileSystem.exists(optRoot))
				activeCache = optRoot;

			// helper: check if a mod character's def + image sheet are actually on disk AND pre-decode its PNG off-thread
			var decodedByPath:Map<String, Image> = new Map();
			function preDecodePng(pngAbs:String):Image
			{
				if (pngAbs == null || pngAbs.length == 0 || !FileSystem.exists(pngAbs)) return null;
				if (decodedByPath.exists(pngAbs)) return decodedByPath.get(pngAbs);
				var img:Image = OnlineCharPreviewUtil.decodeImageSafe(pngAbs);
				decodedByPath.set(pngAbs, img);
				return img;
			}

			function resolveImgDiskIn(baseDir:String, imgRel:String, vsliceSubs:Bool):{png:String, imgKey:String, ok:Bool}
			{
				var stripped = (imgRel != null) ? backend.VSliceModCompat.stripLibraryPrefix(imgRel) : '';
				var clean = (stripped != null ? stripped : '').trim().replace('\\', '/');
				while (clean.startsWith('/')) clean = clean.substr(1);
				if (clean.toLowerCase().startsWith('images/')) clean = clean.substr(7);
				var low = clean.toLowerCase();
				if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) clean = clean.substr(0, clean.length - 4);
				while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
				if (clean.length == 0) return {png: '', imgKey: '', ok: false};

				var subs = vsliceSubs ? ['', 'shared/', 'preload/'] : [''];
				for (sp in subs)
				{
					var p1 = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '.png');
					if (p1 != null)
					{
						var xml1 = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '.xml');
						var txt1 = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '.txt');
						// wait until sparrow XML or packer TXT finishes downloading too
						var atlasReady = (xml1 != null || txt1 != null);
						return {png: p1, imgKey: 'images/$clean.png', ok: atlasReady || !downloadActive};
					}
					for (sm in ['spritemap1', 'spritemap'])
					{
						var pSm = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '/' + sm + '.png');
						var jSm = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '/' + sm + '.json');
						var aSm = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'images/' + clean + '/Animation.json');
						if (pSm != null && jSm != null && aSm != null)
							return {png: pSm, imgKey: 'images/$clean/$sm.png', ok: true};
					}
				}
				return {png: '', imgKey: '', ok: false};
			}

			var plan:Array<LobbySpawnPlanEntry> = [];
			function planTeam(list:Array<{id:String, name:String, isHost:Bool, isDj:Bool, skin:String}>, isBf:Bool)
			{
				for (i in 0...list.length)
				{
					if (!_stateAlive || myGen != _stagePrepGen) return;
					var p = list[i];
					var wantChar = '';
					var sourceMode = 'vanilla';

					if (roomSnap.allowSkins && p.skin.length > 0)
					{
						wantChar = p.skin;
						sourceMode = 'playerSkin';
					}
					else if (roomSnap.song != null && roomSnap.song.trim().length > 0)
					{
						var fromSong = isBf ? songChars.p1 : songChars.p2;
						if (fromSong.length > 0)
						{
							wantChar = fromSong;
							sourceMode = (!roomSnap.isBaseSong || (songChars.charMod != null && songChars.charMod.length > 0)) ? 'songMod' : 'vanilla';
						}
						else
						{
							wantChar = isBf ? 'bf' : 'pico';
							sourceMode = 'vanilla';
						}
					}
					else
					{
						wantChar = isBf ? 'bf' : 'pico';
						sourceMode = 'vanilla';
					}

					var skinSrc = (sourceMode == 'playerSkin') ? OnlineCharPreviewUtil.findSkinSourceAnywhere(wantChar, roomSnap.modFolder, enabledModsSnap) : null;
					if (skinSrc != null && optModeTag.length > 0)
						skinSrc = OnlineCharPreviewUtil.resolveOptimizedSkinSource(skinSrc, wantChar, roomSnap.modFolder);
					var charKey = (sourceMode == 'playerSkin')
						? 'playerSkin::$optModeTag::$wantChar::${isBf ? 1 : 0}'
						: '$sourceMode::$optModeTag::$effectiveCharMod::$wantChar::${isBf ? 1 : 0}';
					var skinKind = '';
					var skinModFolder = '';
					var canLoadModChar = true;
					var preImg:Image = null;
					var preImgKey = '';
					var preCacheKey = '';
					var preIsCodename = false;
					var preCodenamePng = '';

					var prev = existingSnap.get(p.id);
					var alreadyLoadedExact = (prev != null && prev.charKey == charKey && !prev.isPlaceholder);

					if (!alreadyLoadedExact)
					{
						if (sourceMode == 'songMod')
						{
							var searchDirs = [activeCache, modRoot, rootMods];
							var foundDef = false;
							for (baseDir in searchDirs)
							{
								if (baseDir == null || baseDir.length == 0 || !FileSystem.exists(baseDir)) continue;
								var psychJson = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, 'characters/' + wantChar + '.json');
								if (psychJson != null)
								{
									foundDef = true;
									try
									{
										var raw = backend.CoolUtil.stripBom(File.getContent(psychJson));
										var co:Dynamic = Json.parse(raw);
										if (co != null && co.image != null)
										{
											var firstImg = Std.string(co.image).split(',')[0].trim();
											var res = resolveImgDiskIn(baseDir, firstImg, false);
											if (res.ok && res.png.length > 0)
											{
												var ck = (baseDir == activeCache && activeCache.length > 0)
													? '__cache__$activeCache::$safeMod::${res.imgKey}'
													: (safeMod.length > 0 ? '$safeMod::${res.imgKey}' : res.imgKey);
												if (!trackedKeysSnap.exists(ck))
												{
													preImg = preDecodePng(res.png);
													preImgKey = res.imgKey;
													preCacheKey = ck;
												}
											}
											else if (downloadActive)
											{
												// Character JSON arrived, still waiting for PNG + XML to finish downloading
												canLoadModChar = false;
											}
										}
									}
									catch (_:Dynamic) {}
									break;
								}
								for (sp in ['', 'shared/', 'preload/'])
								{
									var vsJson = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(baseDir, sp + 'data/characters/' + wantChar + '.json');
									if (vsJson != null)
									{
										foundDef = true;
										try
										{
											var raw = backend.CoolUtil.stripBom(File.getContent(vsJson));
											var co:Dynamic = Json.parse(raw);
											var imgField:String = (co != null && co.assetPath != null) ? Std.string(co.assetPath) : ((co != null && co.image != null) ? Std.string(co.image).split(',')[0] : '');
											if (imgField.length > 0)
											{
												var res = resolveImgDiskIn(baseDir, imgField, true);
												if (res.ok && res.png.length > 0)
												{
													var ck = (baseDir == activeCache && activeCache.length > 0)
														? '__cache__$activeCache::$safeMod::${res.imgKey}'
														: (safeMod.length > 0 ? '$safeMod::${res.imgKey}' : res.imgKey);
													if (!trackedKeysSnap.exists(ck))
													{
														preImg = preDecodePng(res.png);
														preImgKey = res.imgKey;
														preCacheKey = ck;
													}
												}
												else if (downloadActive)
												{
													canLoadModChar = false;
												}
											}
										}
										catch (_:Dynamic) {}
										break;
									}
								}
								if (foundDef) break;
								var cneXml = OnlineCharPreviewUtil.findCodenameCharXmlPath(baseDir, wantChar);
								if (cneXml != null)
								{
									foundDef = true;
									try
									{
										var rawXml = File.getContent(cneXml);
										var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
										var sprName = sprRe.match(rawXml) ? sprRe.matched(1).trim() : wantChar;
										var res = resolveImgDiskIn(baseDir, 'characters/' + sprName, false);
										if (!res.ok) res = resolveImgDiskIn(baseDir, sprName, false);
										if (res.ok && res.png.length > 0)
										{
											preIsCodename = true;
											preCodenamePng = res.png;
											if (!trackedKeysSnap.exists('cne_prev::${res.png}'))
												preImg = preDecodePng(res.png);
										}
										else if (downloadActive)
										{
											canLoadModChar = false;
										}
									}
									catch (_:Dynamic) {}
									break;
								}
							}
							if (!foundDef && downloadActive && !baseCharSet.exists(wantChar.toLowerCase()))
								canLoadModChar = false;
						}
						else if (sourceMode == 'playerSkin')
						{
							if (skinSrc != null)
							{
								skinKind = skinSrc.kind;
								skinModFolder = skinSrc.modFolder;
								if (skinSrc.rootDir.length > 0)
								{
									var skDir = skinSrc.rootDir + '/';
									if (skinKind == 'psych' && skinSrc.defPath.length > 0 && FileSystem.exists(skinSrc.defPath))
									{
										try
										{
											var co:Dynamic = Json.parse(File.getContent(skinSrc.defPath));
											if (co != null && co.image != null)
											{
												var res = resolveImgDiskIn(skDir, Std.string(co.image).split(',')[0], false);
												if (res.ok && res.png.length > 0)
												{
													var ck = '__cache__$skDir::$skinModFolder::${res.imgKey}';
													if (!trackedKeysSnap.exists(ck))
													{
														preImg = preDecodePng(res.png);
														preImgKey = res.imgKey;
														preCacheKey = ck;
													}
												}
												else if (downloadActive)
													canLoadModChar = false;
											}
										}
										catch (_:Dynamic) {}
									}
									else if (skinKind == 'vslice' && skinSrc.defPath.length > 0 && FileSystem.exists(skinSrc.defPath))
									{
										try
										{
											var co:Dynamic = Json.parse(backend.CoolUtil.stripBom(File.getContent(skinSrc.defPath)));
											var imgField:String = (co != null && co.assetPath != null)
												? backend.VSliceModCompat.stripLibraryPrefix(Std.string(co.assetPath))
												: ((co != null && co.image != null) ? Std.string(co.image).split(',')[0] : '');
											if (imgField.length > 0)
											{
												var res = resolveImgDiskIn(skDir, imgField, true);
												if (!res.ok && imgField.toLowerCase().startsWith('characters/'))
													res = resolveImgDiskIn(skDir, imgField.substr('characters/'.length), true);
												if (res.ok && res.png.length > 0)
												{
													var ck = '__cache__$skDir::$skinModFolder::${res.imgKey}';
													if (!trackedKeysSnap.exists(ck))
													{
														preImg = preDecodePng(res.png);
														preImgKey = res.imgKey;
														preCacheKey = ck;
													}
												}
												else if (downloadActive)
													canLoadModChar = false;
											}
										}
										catch (_:Dynamic) {}
									}
									else if (skinKind == 'codename' && skinSrc.defPath.length > 0 && FileSystem.exists(skinSrc.defPath))
									{
										try
										{
											var rawXml = File.getContent(skinSrc.defPath);
											var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
											var sprName = sprRe.match(rawXml) ? sprRe.matched(1).trim() : skinSrc.actualId;
											var res = resolveImgDiskIn(skDir, 'characters/' + sprName, false);
											if (!res.ok) res = resolveImgDiskIn(skDir, sprName, false);
											if (res.ok && res.png.length > 0)
											{
												preIsCodename = true;
												preCodenamePng = res.png;
												if (!trackedKeysSnap.exists('cne_prev::${res.png}'))
													preImg = preDecodePng(res.png);
											}
											else if (downloadActive)
												canLoadModChar = false;
										}
										catch (_:Dynamic) {}
									}
								}
							}
							else if (downloadActive && !baseCharSet.exists(wantChar.toLowerCase()))
							{
								// streamed _online_skins/ files have not arrived yet -> show placeholder and upgrade once arrived
								canLoadModChar = false;
							}
						}
						else if (sourceMode == 'vanilla')
						{
							var vPre = OnlineCharPreviewUtil.preDecodeSkinImageOffThread(wantChar, []);
							if (vPre != null && vPre.image != null && vPre.cacheKey.length > 0 && !trackedKeysSnap.exists(vPre.cacheKey))
							{
								preImg = vPre.image;
								preCacheKey = vPre.cacheKey;
							}
						}
					}

					plan.push({
						playerId: p.id,
						playerName: p.name,
						isHost: p.isHost,
						isDj: p.isDj,
						bfSide: isBf,
						slotIndex: i,
						wantChar: wantChar,
						sourceMode: sourceMode,
						modFolder: (sourceMode == 'songMod') ? effectiveCharMod : roomSnap.modFolder,
						charKey: charKey,
						skinKind: skinKind,
						skinModFolder: skinModFolder,
						canLoadModChar: canLoadModChar,
						preImage: preImg,
						preImageKey: preImgKey,
						preCacheKey: preCacheKey,
						preIsCodename: preIsCodename,
						preCodenamePng: preCodenamePng
					});
				}
			}

			planTeam(dadList, false);
			planTeam(bfList, true);

			if (!_stateAlive || myGen != _stagePrepGen) return;
			OnlineManager.runOnMain(function()
			{
				if (myGen == _stagePrepGen) _stagePrepRunning = false;
				if (!_stateAlive || !exists || !alive || myGen != _stagePrepGen) return;
				if (!waitingBaseMixDl && (noSongSelected || (roomSnap.isBaseSong && !hasBaseMixMain) || songChars.p1.length > 0 || songChars.p2.length > 0))
				{
					_cachedSongCharsKey = songCharsCacheKey;
					_cachedSongChars = songChars;
				}
				applyLobbyStagePlan(plan, presentIds);
			});
		});
		#end
	}

	function resolveSelectedSongCharsDiskOnly(modFolder:String, song:String, songPath:String, diff:String, isBaseSong:Bool, isCodename:Bool, ?voiceTrack:String = '', ?enabledModsSnap:Array<String> = null):{p1:String, p2:String, charMod:String}
	{
		var out = {p1: '', p2: '', charMod: ''};
		if (song == null || song.trim().length == 0) return out;
		var rawTitleLowDisk = (song != null) ? song.trim().toLowerCase() : '';
		var rawPathLowDisk = (songPath != null && songPath.trim().length > 0) ? songPath.trim().toLowerCase() : '';
		var slug = (songPath != null && songPath.length > 0) ? Paths.formatToSongPath(songPath) : Paths.formatToSongPath(song);
		var rawSlugLowDisk = (rawTitleLowDisk.length > 0 && rawTitleLowDisk != slug) ? rawTitleLowDisk : ((rawPathLowDisk.length > 0 && rawPathLowDisk != slug) ? rawPathLowDisk : '');
		if (slug.length == 0) return out;
		var dSlug = (diff != null && diff.trim().length > 0) ? Paths.formatToSongPath(diff) : '';
		var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var mixInfoDisk = extractVSliceMixInfo(song, songPath, diff, voiceTrack);
		var baseSlugDisk:String = mixInfoDisk.baseSlug;
		var mixTagDisk:String = mixInfoDisk.mixTag;

		var mixChartNames:Array<String> = [];
		if (mixTagDisk.length > 0)
		{
			mixChartNames.push('$baseSlugDisk-$mixTagDisk$diffSuff.json');
			mixChartNames.push('$baseSlugDisk-$mixTagDisk.json');
			if (slug != baseSlugDisk)
			{
				mixChartNames.push('$slug-$mixTagDisk$diffSuff.json');
				mixChartNames.push('$slug-$mixTagDisk.json');
			}
		}
		var chartNames:Array<String> = [];
		if (rawSlugLowDisk.length > 0 && rawSlugLowDisk != slug)
		{
			chartNames.push('$rawSlugLowDisk$diffSuff.json');
			chartNames.push('$rawSlugLowDisk.json');
		}
		chartNames.push('$slug$diffSuff.json');
		chartNames.push('$slug.json');

		function parseChartText(rawTxt:String):Bool
		{
			if (rawTxt == null || rawTxt.length == 0) return false;
			try
			{
				rawTxt = backend.CoolUtil.stripBom(rawTxt);
				var parsed:Dynamic = Json.parse(rawTxt);
				if (parsed == null) return false;
				var songObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
				if (songObj != null)
				{
					if (songObj.player1 != null) out.p1 = Std.string(songObj.player1).trim();
					if (songObj.player2 != null) out.p2 = Std.string(songObj.player2).trim();
					if (out.p1.length == 0 && out.p2.length == 0 && parsed.playData != null && parsed.playData.characters != null)
					{
						var vc:Dynamic = parsed.playData.characters;
						if (vc.player != null) out.p1 = Std.string(vc.player).trim();
						if (vc.opponent != null) out.p2 = Std.string(vc.opponent).trim();
					}
					return out.p1.length > 0 || out.p2.length > 0;
				}
			}
			catch (_:Dynamic) {}
			return false;
		}

		#if sys
		var rootEntries:Array<{root:String, mod:String}> = [];
		var safeMod = OnlineModSync.sanitizeModFolder(modFolder);
		if (!isBaseSong && safeMod.length > 0)
		{
			rootEntries.push({root: OnlineModSync.getGuestTargetRoot(safeMod, true), mod: safeMod});
			rootEntries.push({root: OnlineModSync.getHostOptMirrorRoot(safeMod), mod: safeMod});
			rootEntries.push({root: mobile.StorageUtil.getModsDirectory() + safeMod, mod: safeMod});
			rootEntries.push({root: mobile.StorageUtil.getModsDirectory().substr(0, mobile.StorageUtil.getModsDirectory().length - 1), mod: ''});
		}
		else
		{
			if (mixTagDisk.length > 0)
			{
				rootEntries.push({root: OnlineModSync.getGuestTargetRoot(OnlineModSync.BASE_ONLINE_MOD_FOLDER, true), mod: OnlineModSync.BASE_ONLINE_MOD_FOLDER});
				var modList:Array<String> = (enabledModsSnap != null) ? enabledModsSnap : #if MODS_ALLOWED Mods.parseList().enabled #else [] #end;
				for (gm in modList)
					rootEntries.push({root: mobile.StorageUtil.getModsDirectory() + gm, mod: gm});
			}
			rootEntries.push({root: mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER, mod: OnlineModSync.BASE_ONLINE_MOD_FOLDER});
			rootEntries.push({root: 'assets/shared', mod: ''});
			rootEntries.push({root: 'assets/full_game/shared', mod: ''});
		}
		var vtLowDisk:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		var diffLowDisk:String = (diff != null && diff.trim().length > 0) ? diff.trim().toLowerCase() : '';
		var slugCompactDisk = baseSlugDisk.replace('-', '').replace('_', '');

		function tryResolveVSliceMetadataInRoot(root:String, mixOnly:Bool):Bool
		{
			for (sp in ['', '_merge/', 'shared/', 'preload/'])
			{
				var vsBaseDisk = root + '/' + sp + 'data/songs';
				if (!FileSystem.exists(vsBaseDisk) || !FileSystem.isDirectory(vsBaseDisk)) continue;
				var vsFolderDisk:String = FileSystem.exists(vsBaseDisk + '/' + baseSlugDisk) ? baseSlugDisk : slug;
				if (!FileSystem.exists(vsBaseDisk + '/' + vsFolderDisk))
				{
					try
					{
						for (entry in FileSystem.readDirectory(vsBaseDisk))
						{
							var ePath = vsBaseDisk + '/' + entry;
							if (!FileSystem.isDirectory(ePath)) continue;
							var el = entry.toLowerCase();
							if (el == baseSlugDisk || el == slug || Paths.formatToSongPath(entry) == baseSlugDisk || Paths.formatToSongPath(entry) == slug
								|| el.endsWith('_' + baseSlugDisk) || el.endsWith('-' + baseSlugDisk)
								|| el.replace('-', '').replace('_', '') == slugCompactDisk)
							{
								vsFolderDisk = entry;
								break;
							}
						}
					}
					catch (_:Dynamic) {}
				}
				var vmetaCands:Array<String> = [];
				if (mixTagDisk.length > 0)
					vmetaCands.push(sp + 'data/songs/' + vsFolderDisk + '/' + vsFolderDisk + '-metadata-' + mixTagDisk + '.json');
				if (vtLowDisk.length > 0 && vtLowDisk != mixTagDisk)
					vmetaCands.push(sp + 'data/songs/' + vsFolderDisk + '/' + vsFolderDisk + '-metadata-' + vtLowDisk + '.json');
				if (!mixOnly)
				{
					if (diffLowDisk == 'erect' || diffLowDisk == 'nightmare')
						vmetaCands.push(sp + 'data/songs/' + vsFolderDisk + '/' + vsFolderDisk + '-metadata-erect.json');
					else if (diffLowDisk.indexOf('pico') >= 0 && mixTagDisk != 'pico')
						vmetaCands.push(sp + 'data/songs/' + vsFolderDisk + '/' + vsFolderDisk + '-metadata-pico.json');
					vmetaCands.push(sp + 'data/songs/' + vsFolderDisk + '/' + vsFolderDisk + '-metadata.json');
				}
				for (vmRel in vmetaCands)
				{
					var vmeta = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, vmRel);
					if (vmeta != null)
					{
						try { if (parseChartText(File.getContent(vmeta))) return true; } catch (_:Dynamic) {}
					}
				}
				if (!mixOnly)
				{
					var vsSongPath = vsBaseDisk + '/' + vsFolderDisk;
					if (rawTitleLowDisk.length > 0 && FileSystem.exists(vsSongPath) && FileSystem.isDirectory(vsSongPath))
					{
						try
						{
							for (mf in FileSystem.readDirectory(vsSongPath))
							{
								if (!mf.toLowerCase().contains('metadata') || !mf.toLowerCase().endsWith('.json')) continue;
								var txt = File.getContent(vsSongPath + '/' + mf);
								var parsedM:Dynamic = Json.parse(backend.CoolUtil.stripBom(txt));
								if (parsedM != null && parsedM.songName != null && Std.string(parsedM.songName).trim().toLowerCase() == rawTitleLowDisk)
								{
									if (parseChartText(txt)) return true;
								}
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			return false;
		}

		// pass 1: resolve mix-specific V-Slice metadata or mix-specific Psych charts across all roots first
		if (mixTagDisk.length > 0)
		{
			var mixSubNames:Array<String> = [baseSlugDisk];
			if (slug != baseSlugDisk) mixSubNames.push(slug);
			for (re in rootEntries)
			{
				if (re.root == null || re.root.length == 0 || !FileSystem.exists(re.root)) continue;
				if (tryResolveVSliceMetadataInRoot(re.root, true))
				{
					out.charMod = re.mod;
					return out;
				}
				for (dsn in mixSubNames)
				{
					for (cn in mixChartNames)
					{
						var full = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(re.root, 'data/' + dsn + '/' + cn);
						if (full != null)
						{
							try
							{
								if (parseChartText(File.getContent(full)))
								{
									out.charMod = re.mod;
									return out;
								}
							}
							catch (_:Dynamic) {}
						}
					}
				}
			}
		}

		// standard Codename / Psych / V-Slice resolution
		for (re in rootEntries)
		{
			var root = re.root;
			if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
			if (isCodename || backend.CNECompact.isCodenameDiskDir(root))
			{
				var rawSlug = (songPath != null && songPath.trim().length > 0) ? songPath.trim() : slug;
				var cneChars = OnlineCharPreviewUtil.resolveCodenameSongChars(root, rawSlug, diff);
				if (cneChars.p1.length > 0 || cneChars.p2.length > 0)
					return {p1: cneChars.p1, p2: cneChars.p2, charMod: re.mod};
			}

			var dataSubNamesDisk:Array<String> = [];
			if (rawSlugLowDisk.length > 0 && rawSlugLowDisk != slug) dataSubNamesDisk.push(rawSlugLowDisk);
			dataSubNamesDisk.push(slug);
			if (baseSlugDisk != slug) dataSubNamesDisk.push(baseSlugDisk);
			for (dsn in dataSubNamesDisk)
			{
				for (cn in chartNames)
				{
					var full = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/' + dsn + '/' + cn);
					if (full != null)
					{
						try
						{
							if (parseChartText(File.getContent(full)))
							{
								out.charMod = re.mod;
								return out;
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			if (tryResolveVSliceMetadataInRoot(root, false))
			{
				out.charMod = re.mod;
				return out;
			}
		}
		#end
		return out;
	}

	function spawnPlayerJoinBurst(screenX:Float, screenFootY:Float, screenTopY:Float, isBfSide:Bool, playerName:String)
	{
		if (joinFxGroup == null) return;
		try
		{
			var snd = FlxG.sound.play(Paths.sound('confirmMenu', false), 0.58);
			#if (FLX_PITCH && !mobile)
			if (snd != null) snd.pitch = 1.20;
			#end
		}
		catch (_:Dynamic) {}

		var centerY = (screenFootY + screenTopY) * 0.52;
		var palette:Array<Int> = isBfSide
			? [0xFF38BDF8, 0xFF00F5D4, 0xFFFFFFFF, 0xFF60A5FA]
			: [0xFFC084FC, 0xFFFF5CA8, 0xFFA855F7, 0xFFFDE047];

		// vertical glowing teleport light beam rising from the player's feet
		var beamH = Std.int(Math.max(160, Math.min(340, screenFootY - Math.max(40, screenTopY - 40))));
		var beamSpr = OnlineUiKit.makeVGradient(screenX - 44, screenFootY - beamH, 88, beamH, (0x00 << 24) | (palette[0] & 0xFFFFFF), (0x66 << 24) | (palette[0] & 0xFFFFFF), camUI);
		beamSpr.alpha = 0.88;
		joinFxGroup.add(beamSpr);
		FlxTween.tween(beamSpr, {alpha: 0.0}, 0.48, {
			ease: FlxEase.quadOut,
			onComplete: function(_) {
				if (joinFxGroup != null) joinFxGroup.remove(beamSpr, true);
				try { beamSpr.destroy(); } catch (_:Dynamic) {}
			}
		});

		// double concentric expanding shockwave rings (accent outer + bright white inner flash)
		var ringSpr = new FlxSprite(screenX - 28, centerY - 28).loadGraphic(getCachedCircleGraphic(56, palette[0]));
		ringSpr.scrollFactor.set();
		ringSpr.cameras = [camUI];
		ringSpr.alpha = 0.78;
		ringSpr.scale.set(0.32, 0.32);
		joinFxGroup.add(ringSpr);
		_joinParticles.push({
			spr: ringSpr,
			txt: null,
			vx: 0,
			vy: 0,
			gravity: 0,
			life: 0,
			maxLife: 0.72,
			startScale: 0.32,
			endScale: 3.6,
			isRing: true
		});

		var innerRing = new FlxSprite(screenX - 20, screenFootY - 20).loadGraphic(getCachedCircleGraphic(40, 0xFFFFFFFF));
		innerRing.scrollFactor.set();
		innerRing.cameras = [camUI];
		innerRing.alpha = 0.65;
		innerRing.scale.set(0.4, 0.18);
		joinFxGroup.add(innerRing);
		FlxTween.tween(innerRing.scale, {x: 3.8, y: 0.65}, 0.45, {ease: FlxEase.expoOut});
		FlxTween.tween(innerRing, {alpha: 0.0}, 0.45, {
			ease: FlxEase.quadOut,
			onComplete: function(_) {
				if (joinFxGroup != null) joinFxGroup.remove(innerRing, true);
				try { innerRing.destroy(); } catch (_:Dynamic) {}
			}
		});

		// radial burst of 34 sparkling particles
		var count = 34;
		for (i in 0...count)
		{
			var angle = (i / count) * Math.PI * 2.0 + FlxG.random.float(-0.16, 0.16);
			var speed:Float = FlxG.random.float(130.0, 340.0);
			var col:Int = palette[i % palette.length];
			var dotSize:Int = (i % 4 == 0) ? 14 : ((i % 2 == 0) ? 10 : 7);
			var dot = new FlxSprite(screenX - dotSize * 0.5, centerY - dotSize * 0.5).loadGraphic(getCachedCircleGraphic(dotSize, col));
			dot.scrollFactor.set();
			dot.cameras = [camUI];
			var s0:Float = FlxG.random.float(0.85, 1.40);
			dot.scale.set(s0, s0);
			joinFxGroup.add(dot);
			_joinParticles.push({
				spr: dot,
				txt: null,
				vx: Math.cos(angle) * speed,
				vy: Math.sin(angle) * speed - FlxG.random.float(60.0, 130.0),
				gravity: 320.0,
				life: 0,
				maxLife: FlxG.random.float(0.65, 1.15),
				startScale: s0,
				endScale: 0.08,
				isRing: false
			});
		}

		// animated glass join banner sliding in at top-center
		var cleanName = (playerName != null && playerName.length > 18) ? (playerName.substr(0, 17) + '.') : playerName;
		var bannerW = 310;
		var bannerH = 38;
		var bannerX:Float = Math.floor((FlxG.width - bannerW) * 0.5);
		var accentC:Int = isBfSide ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.ACCENT_VIOLET;
		var bannerBg = OnlineUiKit.makeGlassPanel(bannerX, -48, bannerW, bannerH, roomSurfaceCol(), 19, accentC, 1.4, true, camUI);
		var bannerDot = OnlineUiKit.makeDot(bannerX + 16, -34, 10, OnlineUiKit.ACCENT_GREEN, camUI);
		var bannerTxt = MiuixUI.makeText(bannerX + 32, -38, bannerW - 44, '$cleanName joined the room!', 13, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		joinFxGroup.add(bannerBg);
		joinFxGroup.add(bannerDot);
		joinFxGroup.add(bannerTxt);

		var targetY:Float = 68;
		FlxTween.tween(bannerBg, {y: targetY}, 0.34, {ease: FlxEase.backOut});
		FlxTween.tween(bannerDot, {y: targetY + 14}, 0.34, {ease: FlxEase.backOut});
		FlxTween.tween(bannerTxt, {y: targetY + 10}, 0.34, {ease: FlxEase.backOut});

		new flixel.util.FlxTimer().start(2.3, function(_) {
			if (!exists || !alive || joinFxGroup == null) return;
			FlxTween.tween(bannerBg, {y: -48, alpha: 0}, 0.28, {
				ease: FlxEase.quadIn,
				onComplete: function(_) {
					if (joinFxGroup != null) joinFxGroup.remove(bannerBg, true);
					try { bannerBg.destroy(); } catch (_:Dynamic) {}
				}
			});
			FlxTween.tween(bannerDot, {y: -34, alpha: 0}, 0.28, {
				ease: FlxEase.quadIn,
				onComplete: function(_) {
					if (joinFxGroup != null) joinFxGroup.remove(bannerDot, true);
					try { bannerDot.destroy(); } catch (_:Dynamic) {}
				}
			});
			FlxTween.tween(bannerTxt, {y: -38, alpha: 0}, 0.28, {
				ease: FlxEase.quadIn,
				onComplete: function(_) {
					if (joinFxGroup != null) joinFxGroup.remove(bannerTxt, true);
					try { bannerTxt.destroy(); } catch (_:Dynamic) {}
				}
			});
		});

		// floating "+ <Name>" spark label rising above their character
		var joinLbl = MiuixUI.makeText(screenX - 120, Math.max(58, screenTopY - 18), 240, '+ $cleanName', 14, palette[0], true, CENTER, camUI);
		joinLbl.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.OUTLINE;
		joinLbl.borderColor = 0xFF080A14;
		joinLbl.borderSize = 1.6;
		joinFxGroup.add(joinLbl);
		_joinParticles.push({
			spr: null,
			txt: joinLbl,
			vx: 0,
			vy: -42.0,
			gravity: 0,
			life: 0,
			maxLife: 1.35,
			startScale: 1.0,
			endScale: 1.0,
			isRing: false
		});
	}

	function showDjHandoffBanner(text:String, accentCol:Int)
	{
		showNotice(text, accentCol);
		try
		{
			var snd = FlxG.sound.play(Paths.sound('confirmMenu', false), 0.62);
			#if (FLX_PITCH && !mobile)
			if (snd != null) snd.pitch = 1.06;
			#end
		}
		catch (_:Dynamic) {}

		if (djToastBg != null) { remove(djToastBg, true); djToastBg.destroy(); djToastBg = null; }
		if (djToastTxt != null) { remove(djToastTxt, true); djToastTxt.destroy(); djToastTxt = null; }

		var bw = 520;
		var bh = 38;
		var bx:Float = Math.floor((FlxG.width - bw) * 0.5);
		var by:Float = _oy + 58;

		djToastBg = MiuixUI.makeRoundedSprite(bx, by, bw, bh, roomSurfaceCol(), 19, accentCol, 1.4, camUI);
		add(djToastBg);
		djToastTxt = MiuixUI.makeText(bx + 14, by + 10, bw - 28, text, 13, FlxColor.WHITE, true, CENTER, camUI);
		add(djToastTxt);
		_djToastTimer = 3.8;
	}

	function resolveActorSingAnim(ch:objects.Character, dir:Int):String
	{
		if (ch == null || dir < 0 || dir > 3) return null;
		var anim:String = SING_ANIMS[dir];
		if (ch.hasAnimation(anim)) return anim;
		if (dir == 0 && ch.hasAnimation('singRIGHT')) return 'singRIGHT';
		if (dir == 3 && ch.hasAnimation('singLEFT')) return 'singLEFT';
		return null;
	}

	function resolveActorMissAnim(ch:objects.Character, dir:Int):String
	{
		if (ch == null || dir < 0 || dir > 3) return null;
		var base:String = SING_ANIMS[dir];
		if (ch.hasAnimation(base + 'miss')) return base + 'miss';
		if (ch.hasAnimation(base + '-miss')) return base + '-miss';
		if (dir == 0)
		{
			if (ch.hasAnimation('singRIGHTmiss')) return 'singRIGHTmiss';
			if (ch.hasAnimation('singRIGHT-miss')) return 'singRIGHT-miss';
		}
		else if (dir == 3)
		{
			if (ch.hasAnimation('singLEFTmiss')) return 'singLEFTmiss';
			if (ch.hasAnimation('singLEFT-miss')) return 'singLEFT-miss';
		}
		return null;
	}

	function playLobbyPose(playerId:String, dir:Int, broadcast:Bool, hold:Bool = false, miss:Bool = false)
	{
		if (dir < 0 || dir > 3) return;
		if (broadcast) OnlineManager.sendLobbyPose(dir, hold && !miss, miss);

		var actor = stageActors.get(playerId);
		if (actor == null || actor.char == null) return;

		var anim:String = null;
		var fakeMissTint = false;
		if (miss)
		{
			anim = resolveActorMissAnim(actor.char, dir);
			if (anim == null)
			{
				anim = resolveActorSingAnim(actor.char, dir);
				fakeMissTint = true;
			}
		}
		else
		{
			anim = resolveActorSingAnim(actor.char, dir);
		}
		if (anim == null) return;

		actor.char.color = fakeMissTint ? 0xFF9966CC : FlxColor.WHITE;
		actor.char.playAnim(anim, true);
		if (miss)
		{
			if (ClientPrefs.data.onlineCharSounds && !OnlineManager.isPlayerSkinSoundMuted(playerId))
			{
				try { FlxG.sound.play(Paths.soundRandom('missnote', 1, 3), 0.42); } catch (_:Dynamic) {}
			}
			if (OnlineManager.shouldPlayPlayerSkinSound(playerId, true))
				actor.char.playAnimSound(anim, true);
		}
		else if (OnlineManager.shouldPlayPlayerSkinSound(playerId, true))
		{
			actor.char.playAnimSound(anim, true);
		}
		actor.char.holdTimer = 0;
		applyActorAnimOffset(actor, anim);
		actor.heldDir = (hold && !miss) ? dir : -1;
		actor.holdElapsed = 0.0;
		actor.holdRepeatTimer = 0.0;
		actor.holdTimeout = (hold && !miss) ? 6.0 : 0.0;
		actor.poseTimer = miss ? 0.58 : 0.72;
	}

	function releaseRemoteLobbyPose(playerId:String)
	{
		var actor = stageActors.get(playerId);
		if (actor == null) return;
		var wasLongHold = (actor.holdElapsed >= 0.24);
		actor.heldDir = -1;
		actor.holdElapsed = 0.0;
		actor.holdRepeatTimer = 0.0;
		actor.holdTimeout = 0.0;
		if (actor.char != null) actor.char.holdTimer = 0;
		actor.poseTimer = wasLongHold ? 0.28 : 0.68;
	}

	function pressLocalLobbyPose(dir:Int, miss:Bool = false)
	{
		if (dir < 0 || dir > 3) return;
		if (miss)
		{
			_lobbyHeldPoseStack.remove(dir);
			_lobbyHoldElapsed = 0.0;
			playLobbyPose(OnlineManager.myId, dir, true, false, true);
			return;
		}
		_lobbyHeldPoseStack.remove(dir);
		_lobbyHeldPoseStack.push(dir);
		_lobbyHoldElapsed = 0.0;
		playLobbyPose(OnlineManager.myId, dir, true, true, false);
	}

	function releaseLocalLobbyPose(dir:Int)
	{
		if (dir < 0 || dir > 3) return;
		var wasActive = (_lobbyHeldPoseStack.length > 0 && _lobbyHeldPoseStack[_lobbyHeldPoseStack.length - 1] == dir);
		_lobbyHeldPoseStack.remove(dir);
		if (_lobbyHeldPoseStack.length > 0)
		{
			if (wasActive)
			{
				var prevDir:Int = _lobbyHeldPoseStack[_lobbyHeldPoseStack.length - 1];
				_lobbyHoldElapsed = 0.0;
				playLobbyPose(OnlineManager.myId, prevDir, true, true);
			}
		}
		else if (wasActive)
		{
			_lobbyHoldElapsed = 0.0;
			releaseRemoteLobbyPose(OnlineManager.myId);
			OnlineManager.sendLobbyPose(-1, false);
		}
	}

	function releaseAllLocalLobbyPoses()
	{
		var hadAny = (_lobbyHeldPoseStack.length > 0);
		_lobbyHeldPoseStack = [];
		for (i in 0...4) _lobbyKeyHeld[i] = false;
		_lobbyMobileHeldDir = -1;
		_lobbyHoldElapsed = 0.0;
		if (hadAny)
		{
			releaseRemoteLobbyPose(OnlineManager.myId);
			OnlineManager.sendLobbyPose(-1, false);
		}
	}

	function openOrToggleEmoteWheel()
	{
		if (emoteWheel == null) return;
		if (emoteWheel.isOpen)
		{
			emoteWheel.close();
			FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
			return;
		}
		releaseAllLocalLobbyPoses();
		closePlayerContextMenu();
		var myActor = stageActors.get(OnlineManager.myId);
		if (myActor == null || myActor.char == null) return;
		FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
		emoteWheel.setBackdrop(ensureLobbyBlurBackdrop(false));
		emoteWheel.openForCharacter(myActor.char);
	}

	function playLobbyEmote(playerId:String, animName:String, broadcast:Bool)
	{
		if (animName == null) return;
		var clean = animName.trim();
		if (clean.length == 0 || clean.length > 48) return;
		if (broadcast) OnlineManager.sendLobbyEmote(clean);

		var actor = stageActors.get(playerId);
		if (actor == null || actor.char == null) return;
		if (!actor.char.hasAnimation(clean)) return;

		actor.heldDir = -1;
		actor.holdElapsed = 0.0;
		actor.holdRepeatTimer = 0.0;
		actor.holdTimeout = 0.0;
		actor.char.playAnim(clean, true);
		if (OnlineManager.shouldPlayPlayerSkinSound(playerId, false))
			actor.char.playAnimSound(clean, true);
		actor.char.holdTimer = 0;
		applyActorAnimOffset(actor, clean);
		actor.poseTimer = online.OnlineEmoteWheel.estimateAnimDuration(actor.char, clean);
	}

	function playLobbyReadyHey(playerId:String)
	{
		var actor = stageActors.get(playerId);
		if (actor == null || actor.char == null) return;
		var anim:String = actor.char.hasAnimation('hey') ? 'hey' : (actor.char.hasAnimation('win') ? 'win' : '');
		if (anim.length == 0) return;
		actor.heldDir = -1;
		actor.holdElapsed = 0.0;
		actor.holdRepeatTimer = 0.0;
		actor.holdTimeout = 0.0;
		actor.char.playAnim(anim, true);
		if (OnlineManager.shouldPlayPlayerSkinSound(playerId, false))
			actor.char.playAnimSound(anim, true);
		actor.char.holdTimer = 0;
		applyActorAnimOffset(actor, anim);
		actor.poseTimer = Math.min(1.15, Math.max(0.45, online.OnlineEmoteWheel.estimateAnimDuration(actor.char, anim)));
	}

	function readPreviewBpmFromDisk(chartPath:String):Float
	{
		#if sys
		if (chartPath == null || !FileSystem.exists(chartPath)) return 0;
		try
		{
			var raw = Json.parse(File.getContent(chartPath));
			if (raw == null) return 0;
			if (raw.song != null && !Std.isOfType(raw.song, String) && raw.song.bpm != null)
				return Std.parseFloat(Std.string(raw.song.bpm));
			if (raw.bpm != null)
				return Std.parseFloat(Std.string(raw.bpm));
			if (raw.timeChanges != null && Std.isOfType(raw.timeChanges, Array) && (cast raw.timeChanges : Array<Dynamic>).length > 0)
			{
				var tc0:Dynamic = (cast raw.timeChanges : Array<Dynamic>)[0];
				if (tc0 != null && tc0.bpm != null)
					return Std.parseFloat(Std.string(tc0.bpm));
			}
		}
		catch (_:Dynamic) {}
		#end
		return 0;
	}

	function findLocalSongInstPathWithGlobals(modFolder:String, songPath:String, diff:String, isBase:Bool, globalMods:Array<String>, ?voiceTrack:String = '', ?rawSongTitle:String = ''):String
	{
		#if sys
		var slug = Paths.formatToSongPath(songPath);
		if (slug.length == 0 && rawSongTitle != null) slug = Paths.formatToSongPath(rawSongTitle);
		if (slug.length == 0) return null;
		var dLow = diff != null ? diff.toLowerCase() : '';
		var wantErect = (dLow == 'erect' || dLow == 'nightmare');
		var vtLow = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';

		var fileNames:Array<String> = wantErect
			? ['Inst-erect.ogg', 'Inst-Erect.ogg', 'Inst.ogg', 'inst.ogg']
			: ['Inst.ogg', 'inst.ogg', 'Inst-erect.ogg'];
		if (vtLow.length > 0 && vtLow != 'default' && vtLow != 'bf')
		{
			fileNames.insert(0, 'Inst-' + vtLow + '.ogg');
			fileNames.insert(1, 'inst-' + vtLow + '.ogg');
		}

		var slugsToCheck:Array<String> = [slug];
		if (dLow.length > 0 && dLow != 'normal' && dLow != 'easy' && dLow != 'hard')
		{
			var dFmt = Paths.formatToSongPath(dLow);
			if (dFmt.length > 0 && !slugsToCheck.contains('$slug-$dFmt'))
				slugsToCheck.insert(0, '$slug-$dFmt');
		}
		if (songPath != null && songPath.trim().length > 0 && !slugsToCheck.contains(songPath.trim()))
			slugsToCheck.push(songPath.trim());
		if (rawSongTitle != null && rawSongTitle.trim().length > 0)
		{
			var rawTrim = rawSongTitle.trim();
			if (!slugsToCheck.contains(rawTrim)) slugsToCheck.push(rawTrim);
			var rawFmt = Paths.formatToSongPath(rawTrim);
			if (rawFmt.length > 0 && !slugsToCheck.contains(rawFmt)) slugsToCheck.push(rawFmt);
		}
		// also check chart's internal SONG.song slug (e.g. bopeebo-flip.json -> songs/bopeebo-b/Inst.ogg)
		{
			var dSlug = (diff != null && diff.trim().length > 0) ? Paths.formatToSongPath(diff) : '';
			var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
			var safeM = OnlineModSync.sanitizeModFolder(modFolder);
			var chartDirs = [
				safeM.length > 0 ? OnlineModSync.getGuestTargetRoot(safeM, true) : '',
				safeM.length > 0 ? (mobile.StorageUtil.getModsDirectory() + safeM) : '',
				mobile.StorageUtil.getModsDirectory().substr(0, mobile.StorageUtil.getModsDirectory().length - 1)
			];
			for (cd in chartDirs)
			{
				if (cd.length == 0) continue;
				var cp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cd, 'data/' + slug + '/' + slug + diffSuff + '.json');
				if (cp == null) cp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(cd, 'data/' + slug + '/' + slug + '.json');
				if (cp != null)
				{
					try
					{
						var p:Dynamic = Json.parse(File.getContent(cp));
						var s:Dynamic = (p != null && p.song != null && !Std.isOfType(p.song, String)) ? p.song : p;
						if (s != null && s.song != null && Std.isOfType(s.song, String))
						{
							var rawChartSong = Std.string(s.song).trim();
							var altSlug = Paths.formatToSongPath(rawChartSong);
							if (altSlug.length > 0 && !slugsToCheck.contains(altSlug))
								slugsToCheck.insert(0, altSlug);
							if (rawChartSong.length > 0 && !slugsToCheck.contains(rawChartSong))
								slugsToCheck.push(rawChartSong);
						}
					}
					catch (_:Dynamic) {}
					break;
				}
			}
		}

		var roots:Array<String> = [];
		var safeMod = OnlineModSync.sanitizeModFolder(modFolder);
		if (safeMod.length > 0 && !isBase)
		{
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(OnlineModSync.getHostOptMirrorRoot(safeMod));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
		}
		if (isBase)
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets');
			roots.push('assets/full_game');
		}
		if (globalMods != null)
		{
			for (gm in globalMods)
				roots.push(mobile.StorageUtil.getModsDirectory() + gm);
		}
		roots.push(mobile.StorageUtil.getModsDirectory().substr(0, mobile.StorageUtil.getModsDirectory().length - 1));

		for (candSlug in slugsToCheck)
		{
			for (root in roots)
			{
				if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
				var dirsToTry:Array<String> = [];
				inline function pushDirCI(relDir:String)
				{
					var hit = OnlineCharPreviewUtil.resolveDiskDirCaseInsensitive(root, relDir);
					if (hit != null && !dirsToTry.contains(hit))
						dirsToTry.push(hit);
				}
				pushDirCI('songs/' + candSlug);
				pushDirCI('songs/' + candSlug + '/song');
				pushDirCI('shared/songs/' + candSlug);
				pushDirCI('preload/songs/' + candSlug);
				var contentRoot = OnlineCharPreviewUtil.resolveDiskDirCaseInsensitive(root, 'content');
				if (contentRoot != null)
				{
					try
					{
						for (pack in FileSystem.readDirectory(contentRoot))
						{
							var pSong = OnlineCharPreviewUtil.resolveDiskDirCaseInsensitive(contentRoot + '/' + pack, 'songs/' + candSlug);
							if (pSong != null)
							{
								var pSub = OnlineCharPreviewUtil.resolveDiskDirCaseInsensitive(pSong, 'song');
								if (pSub != null && !dirsToTry.contains(pSub)) dirsToTry.push(pSub);
								if (!dirsToTry.contains(pSong)) dirsToTry.push(pSong);
							}
						}
					}
					catch (_:Dynamic) {}
				}
				for (songDir in dirsToTry)
				{
					for (fn in fileNames)
					{
						var full = songDir + '/' + fn;
						if (FileSystem.exists(full) && !FileSystem.isDirectory(full))
							return full;
					}
					if (FileSystem.exists(songDir) && FileSystem.isDirectory(songDir))
					{
						try
						{
							var entries = FileSystem.readDirectory(songDir);
							for (want in fileNames)
							{
								var wl = want.toLowerCase();
								for (e in entries)
									if (e.toLowerCase() == wl) return songDir + '/' + e;
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
		}
		#end
		return null;
	}

	function findLocalChartBpmWithGlobals(modFolder:String, songPath:String, diff:String, isBase:Bool, globalMods:Array<String>):Float
	{
		#if sys
		var slug = Paths.formatToSongPath(songPath);
		if (slug.length == 0) return 0;
		var dSlug = diff != null ? Paths.formatToSongPath(diff) : '';
		var diffSuff = (dSlug.length > 0 && dSlug != 'normal') ? ('-' + dSlug) : '';
		var candidates = ['$slug$diffSuff.json', '$slug.json'];

		var roots:Array<String> = [];
		var safeMod = OnlineModSync.sanitizeModFolder(modFolder);
		if (safeMod.length > 0 && !isBase)
		{
			roots.push(OnlineModSync.getGuestTargetRoot(safeMod, true));
			roots.push(mobile.StorageUtil.getModsDirectory() + safeMod);
		}
		if (isBase)
		{
			roots.push(mobile.StorageUtil.getModsDirectory() + OnlineModSync.BASE_ONLINE_MOD_FOLDER);
			roots.push('assets/shared');
			roots.push('assets/full_game/shared');
		}
		if (globalMods != null)
		{
			for (gm in globalMods)
				roots.push(mobile.StorageUtil.getModsDirectory() + gm);
		}
		roots.push(mobile.StorageUtil.getModsDirectory().substr(0, mobile.StorageUtil.getModsDirectory().length - 1));

		for (root in roots)
		{
			if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
			for (c in candidates)
			{
				var p = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, 'data/' + slug + '/' + c);
				if (p != null)
				{
					var b = readPreviewBpmFromDisk(p);
					if (b > 30) return b;
				}
			}
			for (sp in ['', 'shared/', 'preload/'])
			{
				var vp = OnlineCharPreviewUtil.resolveDiskFileCaseInsensitive(root, sp + 'data/songs/' + slug + '/' + slug + '-metadata.json');
				if (vp != null)
				{
					var b = readPreviewBpmFromDisk(vp);
					if (b > 30) return b;
				}
			}
		}
		#end
		return 0;
	}

	function tryPlaySongPreview(force:Bool)
	{
		var r = OnlineManager.room;
		if (r == null || r.song == null || r.song.length == 0)
		{
			_previewLoadGen++;
			_previewLoadingKey = '';
			if (_previewPlaying)
			{
				_previewPlaying = false;
				_previewKey = '';
				restoreMenuMusic();
			}
			return;
		}

		if (_previewMutedByUser)
		{
			_previewLoadGen++;
			_previewLoadingKey = '';
			return;
		}

		var slug = (r.songPath != null && r.songPath.length > 0) ? r.songPath : Paths.formatToSongPath(r.song);
		var roomVt:String = OnlineManager.resolveRoomVoiceTrack(r);
		var targetKey = '${r.modFolder}::$slug::${r.diff}::$roomVt';
		if (_previewLoadingKey == targetKey && (!force || _previewLoadingHasDisk)) return;
		if (!force && _previewPlaying && _previewKey == targetKey) return;
		if (!force && _previewMissKey == targetKey && (haxe.Timer.stamp() - _previewMissAt) < 1.5) return;

		var myGen = ++_previewLoadGen;
		_previewLoadingKey = targetKey;
		_previewLoadingHasDisk = false;

		var modF = r.modFolder;
		var rawSongTitle = r.song;
		var diffStr = r.diff;
		var isBase = r.isBaseSong;
		var globalModsSnap = #if (sys && MODS_ALLOWED) Mods.getGlobalMods().copy() #else [] #end;

		#if sys
		Thread.create(function()
		{
			if (!_stateAlive || myGen != _previewLoadGen) return;
			var _pvT0 = haxe.Timer.stamp();
			var diskInst = findLocalSongInstPathWithGlobals(modF, slug, diffStr, isBase, globalModsSnap, roomVt, rawSongTitle);
			var buf:AudioBuffer = null;
			var bpm:Float = 0;
			if (diskInst != null)
			{
				if (myGen == _previewLoadGen) { _previewLoadingHasDisk = true; _previewMissKey = ''; }
				_previewDecodeMutex.acquire();
				if (_stateAlive && myGen == _previewLoadGen)
					buf = OnlineCharPreviewUtil.decodeAudioSafe(diskInst);
				_previewDecodeMutex.release();
				if (buf != null)
					bpm = findLocalChartBpmWithGlobals(modF, slug, diffStr, isBase, globalModsSnap);
			}
			backend.DebugTrace.code('ONL:PREVIEW', 'song=' + Std.string(rawSongTitle) + ' found=' + (diskInst != null) + ' ok=' + (buf != null) + ' dt=' + Math.round((haxe.Timer.stamp() - _pvT0) * 1000) + 'ms');
			if (!_stateAlive || myGen != _previewLoadGen)
			{
				if (buf != null) try buf.dispose() catch (_:Dynamic) {}
				return;
			}

			OnlineManager.runOnMain(function()
			{
				if (!_stateAlive || !exists || !alive || myGen != _previewLoadGen || _previewMutedByUser)
				{
					if (buf != null) try buf.dispose() catch (_:Dynamic) {}
					return;
				}
				_previewLoadingKey = '';
				_previewLoadingHasDisk = false;
				if (diskInst == null) { _previewMissKey = targetKey; _previewMissAt = haxe.Timer.stamp(); }
				var ownedDecoded = false;
				var snd:Sound = null;
				if (buf != null)
				{
					var _puT0:Float = haxe.Timer.stamp();
					snd = Sound.fromAudioBuffer(buf);
					var _puDtMs:Int = Math.round((haxe.Timer.stamp() - _puT0) * 1000);
					if (_puDtMs >= 15)
						backend.DebugTrace.code('ONL:PREVIEW_UPLOAD', 'song=' + Std.string(rawSongTitle) + ' ok=' + (snd != null) + ' dt=' + _puDtMs + 'ms');
					if (snd != null) ownedDecoded = true;
					else try buf.dispose() catch (_:Dynamic) {}
				}
				if (snd == null && isBase)
				{
					backend.VSliceModCompat.activeVoiceTrack = roomVt;
					try { snd = Paths.instForDifficulty(slug, diffStr); } catch (_:Dynamic) { snd = null; }
					if (snd != null && bpm <= 30)
						bpm = findLocalChartBpmWithGlobals(modF, slug, diffStr, isBase, globalModsSnap);
				}
				if (snd != null)
				{
					disposeActivePreviewSound();
					if (ownedDecoded) _activePreviewSound = snd;
					Conductor.bpm = (bpm > 30) ? bpm : 115;
					Conductor.songPosition = 0;
					#if mobile
					FlxG.sound.playMusic(snd, 0.58, true);
					#else
					FlxG.sound.playMusic(snd, 0.0, true);
					if (FlxG.sound.music != null)
						FlxG.sound.music.fadeIn(0.6, 0.0, 0.62);
					#end
					#if FLX_PITCH
					if (FlxG.sound.music != null) FlxG.sound.music.pitch = 1.0;
					#end
					OnlineMenuState.isPlayingLobbyTheme = false;
					_previewKey = targetKey;
					_previewPlaying = true;
					refreshVinylVisuals();
				}
			});
		});
		#end
	}

	static function makeDockIconGraphic(kind:String, size:Int, color:Int):FlxGraphic
	{
		var key = '__uli_dock_ic_v1_${kind}_${size}_${color}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var s = size * 2;
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var rgb:Int = color & 0xFFFFFF;
		var al:Float = ((color >>> 24) & 0xFF) / 255.0;
		if (al <= 0.01) al = 1.0;
		var cx:Float = s * 0.5;
		var cy:Float = s * 0.5;
		var caps = openfl.display.CapsStyle.ROUND;
		var joints = openfl.display.JointStyle.ROUND;

		switch (kind)
		{
			case 'check':
				g.lineStyle(4.2, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.moveTo(s * 0.16, s * 0.52);
				g.lineTo(s * 0.42, s * 0.78);
				g.lineTo(s * 0.85, s * 0.24);
			case 'swap':
				g.lineStyle(3.2, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.moveTo(s * 0.16, s * 0.34); g.lineTo(s * 0.84, s * 0.34);
				g.moveTo(s * 0.66, s * 0.18); g.lineTo(s * 0.84, s * 0.34); g.lineTo(s * 0.66, s * 0.50);
				g.moveTo(s * 0.84, s * 0.68); g.lineTo(s * 0.16, s * 0.68);
				g.moveTo(s * 0.34, s * 0.52); g.lineTo(s * 0.16, s * 0.68); g.lineTo(s * 0.34, s * 0.84);
			case 'skin':
				g.lineStyle(3.0, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.drawCircle(cx, s * 0.31, s * 0.17);
				g.moveTo(s * 0.18, s * 0.84);
				g.curveTo(cx, s * 0.50, s * 0.82, s * 0.84);
			case 'eye', 'eye_off':
				g.lineStyle(2.8, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.moveTo(s * 0.10, cy);
				g.curveTo(cx, s * 0.12, s * 0.90, cy);
				g.curveTo(cx, s * 0.88, s * 0.10, cy);
				g.drawCircle(cx, cy, s * 0.13);
				if (kind == 'eye_off')
				{
					g.moveTo(s * 0.18, s * 0.82);
					g.lineTo(s * 0.82, s * 0.18);
				}
			case 'smile':
				g.lineStyle(2.8, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.drawCircle(cx, cy, s * 0.40);
				g.lineStyle();
				g.beginFill(rgb, al);
				g.drawCircle(s * 0.36, s * 0.40, s * 0.05);
				g.drawCircle(s * 0.64, s * 0.40, s * 0.05);
				g.endFill();
				g.lineStyle(2.6, rgb, al, false, openfl.display.LineScaleMode.NORMAL, caps, joints);
				g.moveTo(s * 0.31, s * 0.58);
				g.curveTo(cx, s * 0.78, s * 0.69, s * 0.58);
		}

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function alignDockButtonIcon(btn:MiuixButton, icon:FlxSprite, gapPx:Float = 6.0)
	{
		if (btn == null || icon == null) return;
		var lblW:Float = 0.0;
		if (btn.label != null)
		{
			btn.label.drawFrame(true);
			var sx:Float = (btn.label.scale != null && btn.label.scale.x > 0) ? btn.label.scale.x : 1.0;
			lblW = (btn.label.textField != null && btn.label.textField.textWidth > 0)
				? (btn.label.textField.textWidth * sx)
				: (btn.label.text != null ? btn.label.text.trim().length * 7.2 : 0.0);
		}
		var totalW:Float = icon.width + gapPx + lblW;
		var btnW:Float = (btn.bg != null && btn.bg.width > 0) ? btn.bg.width : btn.width;
		icon.setPosition(btn.x + Math.max(12.0, (btnW - totalW) * 0.5), btn.y + Math.floor((btn.height - icon.height) * 0.5));
	}

	static function makeVinylDiscGraphic(active:Bool):FlxGraphic
	{
		var key = '__uli_preview_tile_v2_${active ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var s = 112;
		var r = 28;
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		// Concept A frosted indigo-violet preview tile (replaces flat black vinyl disc)
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(s, s, Math.PI * 0.28, 0, 0);
		var c0:Int = active ? 0x3D4674 : 0x323757;
		var c1:Int = active ? 0x6A5498 : 0x524578;
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [c0, c1], [0.94, 0.94], [0, 255], mat);
		g.drawRoundRect(1, 1, s - 2, s - 2, r, r);
		g.endFill();

		// crisp subtle glass rim
		g.lineStyle(2.0, active ? 0xB8C7FF : 0xFFFFFF, active ? 0.34 : 0.20);
		g.drawRoundRect(1, 1, s - 2, s - 2, r, r);
		g.lineStyle();

		// centered clean play triangle (or soft pause bars when playing)
		g.beginFill(0xFFFFFF, 0.96);
		if (active)
		{
			g.drawRoundRect(40, 36, 11, 40, 5, 5);
			g.drawRoundRect(61, 36, 11, 40, 5, 5);
		}
		else
		{
			g.moveTo(43, 35);
			g.lineTo(75, 56);
			g.lineTo(43, 77);
			g.lineTo(43, 35);
		}
		g.endFill();

		// delicate 4-bar equalizer motif in bottom-right corner
		var eqH:Array<Int> = active ? [12, 22, 14, 24] : [9, 16, 11, 19];
		g.beginFill(0xFFFFFF, active ? 0.88 : 0.62);
		for (bi in 0...eqH.length)
		{
			var bh = eqH[bi];
			var bx = 78 + bi * 6;
			g.drawRoundRect(bx, 98 - bh, 3.6, bh, 3, 3);
		}
		g.endFill();

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makeVinylPlayOverlayGraphic():FlxGraphic
	{
		var key = '__uli_preview_play_ov_v2';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var s = 112;
		var r = 28;
		var bmp = new BitmapData(s, s, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;

		g.beginFill(0x0A0E1C, 0.44);
		g.drawRoundRect(1, 1, s - 2, s - 2, r, r);
		g.endFill();

		g.beginFill(0xF8FAFC, 0.96);
		g.moveTo(43, 35);
		g.lineTo(75, 56);
		g.lineTo(43, 77);
		g.lineTo(43, 35);
		g.endFill();

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	function refreshVinylVisuals()
	{
		if (vinylDiscSpr == null) return;
		var r = OnlineManager.room;
		var hasSong:Bool = (r != null && r.song != null && r.song.trim().length > 0);
		var isSpinningNow:Bool = hasSong && _previewPlaying && !_previewMutedByUser && FlxG.sound.music != null && FlxG.sound.music.playing;
		if (_vinylLastActive != isSpinningNow)
		{
			_vinylLastActive = isSpinningNow;
			var prevAng:Float = vinylDiscSpr.angle;
			vinylDiscSpr.loadGraphic(makeVinylDiscGraphic(isSpinningNow));
			vinylDiscSpr.setGraphicSize(56, 56);
			vinylDiscSpr.updateHitbox();
			vinylDiscSpr.angle = prevAng;
		}
		if (vinylOverlaySpr != null)
		{
			vinylOverlaySpr.visible = hasSong && _previewMutedByUser;
		}
	}

	function toggleLobbyPreviewMusic()
	{
		var r = OnlineManager.room;
		var hasSong:Bool = (r != null && r.song != null && r.song.trim().length > 0);
		if (!hasSong)
		{
			FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
			showNotice(tr('online_vinyl_no_song', 'Pick a song to play its instrumental preview.'), OnlineUiKit.ACCENT_AMBER_TXT);
			return;
		}
		if (!_previewMutedByUser)
		{
			_previewMutedByUser = true;
			_previewLoadGen++;
			_previewLoadingKey = '';
			if (FlxG.sound.music != null && FlxG.sound.music.playing)
				FlxG.sound.music.pause();
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
			refreshVinylVisuals();
		}
		else
		{
			_previewMutedByUser = false;
			FlxG.sound.play(Paths.sound('confirmMenu', false), 0.45);
			if (_previewPlaying && FlxG.sound.music != null)
			{
				FlxG.sound.music.resume();
				if (FlxG.sound.music.volume < 0.05) FlxG.sound.music.volume = 0.58;
			}
			else
			{
				tryPlaySongPreview(true);
			}
			refreshVinylVisuals();
		}
	}

	function refreshHideStageButtonVisuals()
	{
		if (hideStageBtn == null) return;
		var hidden = (ClientPrefs.data.onlineHideLobbyStage == true);
		hideStageBtn.setText('    ' + (hidden ? tr('online_show_stage_btn', 'Show Stage') : tr('online_hide_stage_btn', 'Hide Stage')));
		var ghostTxt:Int = OnlineUiKit.isDarkMode ? 0xFFE0E6F0 : 0xFF1E293B;
		if (hidden)
			OnlineUiKit.styleModernButton(hideStageBtn, 0x264A7EC0, 0x3A5D92D4, 0x5A8CBAF0, 0xFFEAF2FF, 15);
		else
			OnlineUiKit.styleModernButton(hideStageBtn, OnlineUiKit.isDarkMode ? 0x10FFFFFF : 0x100F172A, OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x1E0F172A, OnlineUiKit.isDarkMode ? 0x22FFFFFF : 0x220F172A, ghostTxt, 15);
		if (hideStageIcon != null)
		{
			var icGfx = makeDockIconGraphic(hidden ? 'eye_off' : 'eye', 16, hidden ? 0xFFEAF2FF : ghostTxt);
			if (icGfx != null)
			{
				hideStageIcon.loadGraphic(icGfx);
				hideStageIcon.setGraphicSize(15, 15);
				hideStageIcon.updateHitbox();
			}
			alignDockButtonIcon(hideStageBtn, hideStageIcon, 5);
		}
	}

	function toggleLobbyStageHidden()
	{
		ClientPrefs.data.onlineHideLobbyStage = !ClientPrefs.data.onlineHideLobbyStage;
		ClientPrefs.saveSettings();
		var nowHidden:Bool = ClientPrefs.data.onlineHideLobbyStage;
		FlxG.sound.play(Paths.sound(nowHidden ? 'cancelMenu' : 'confirmMenu', false), 0.5);
		refreshHideStageButtonVisuals();
		if (nowHidden)
		{
			// free all stage sprite textures immediately while keeping exact song stage scale, anchors & camera zoom
			_stageBgLoadGen++;
			if (stageBgGroup != null) destroyAndClearGroup(stageBgGroup);
			if (stageFgGroup != null) destroyAndClearGroup(stageFgGroup);
			disposeSongStageGraphics();
			_songStageBeatAnims = [];
			clearLobbyStageShadersAndFilters();
			phillyWindow = null;
			phillyTrain = null;
			_trainMoving = false;
			if (camStage != null) camStage.bgColor = OnlineUiKit.isDarkMode ? 0xFF0A0D18 : OnlineUiKit.BG_CANVAS;
			applyLobbyStageActorShaders(true);
			showNotice(tr('online_stage_hidden_notice', 'Stage hidden.'), OnlineUiKit.ACCENT_AMBER_TXT);
		}
		else
		{
			_customSongStageActive = false;
			_activeSongStageKey = '';
			syncSongStageBackground();
			showNotice(tr('online_stage_shown_notice', 'Stage visible again.'), OnlineUiKit.ACCENT_GREEN_TXT);
		}
	}

	function restoreMenuMusic()
	{
		OnlineMenuState.playOnlineLobbyMusic();
		refreshVinylVisuals();
	}

	function sendChatNow()
	{
		if (chatField == null) return;
		var txt = OnlineManager.limitChatText(OnlineEmojiUtil.normalizeUnicodeToCodes(chatField.text.trim()));
		if (txt.length > 0)
		{
			OnlineManager.sendChat(txt);
			chatField.text = '';
			setEmojiPickerOpen(false);
		}
		if (chatField.input != null && PsychUIInputText.focusOn == chatField.input)
			PsychUIInputText.focusOn = null;
	}

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	function showNotice(msg:String, col:Int = -1)
	{
		if (col == -1) col = OnlineUiKit.ACCENT_AMBER_TXT;
		if (noticeTxt == null) return;
		var clean = msg != null ? msg.trim() : '';
		noticeTxt.text = clean;
		noticeTxt.color = col;
		if (noticeBg != null) noticeBg.visible = (clean.length > 0);
		_noticeTimer = 5.0;
	}

	static function makeCloudIconGraphic():flixel.graphics.FlxGraphic
	{
		var key = 'ouik_cloud_icon_v1';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		g.beginFill(0xFFE0F2FE, 1.0);
		g.drawRoundRect(2, 8, 18, 7, 6, 6);
		g.drawCircle(7, 8, 4.2);
		g.drawCircle(12, 6, 5.2);
		g.drawCircle(16.5, 9.5, 3.3);
		g.endFill();
		var bmp = new openfl.display.BitmapData(22, 17, true, 0x00000000);
		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function formatTransferSpeed(bps:Float):String
	{
		if (bps <= 0) return '';
		if (bps >= 1048576.0)
			return (Math.round(bps / 10485.76) / 100.0) + ' MB/s';
		return Math.round(bps / 1024.0) + ' KB/s';
	}

	static function getConnSpeedColor(bps:Float, ping:Int, isTransferring:Bool):Int
	{
		if (isTransferring && bps > 0)
		{
			if (bps >= 524288.0) return 0xFF34D399; // green >= 512 KB/s
			if (bps >= 122880.0) return 0xFFFBBF24; // yellow >= 120 KB/s
			return 0xFFF87171; // red < 120 KB/s
		}
		if (ping <= 90) return 0xFF34D399;
		if (ping <= 180) return 0xFFFBBF24;
		return 0xFFF87171;
	}

	function formatModBadge(p:OnlinePlayer):{text:String, color:Int, bg:Int}
	{
		if (p == null) return {text: '', color: OnlineUiKit.TXT_SECONDARY, bg: OnlineUiKit.BG_INSET};
		if (p.pickingSkin == true) return {text: 'SKIN', color: OnlineUiKit.ACCENT_VIOLET_TXT, bg: OnlineUiKit.ACCENT_VIOLET_BG};
		return switch (p.modState)
		{
			case 'ready':
				if (p.lobbyReady == true)
					{text: tr('online_badge_ready', 'READY'), color: OnlineUiKit.ACCENT_GREEN_TXT, bg: OnlineUiKit.ACCENT_GREEN_BG};
				else
					{text: tr('online_badge_not_ready', 'NOT READY'), color: OnlineUiKit.ACCENT_AMBER_TXT, bg: OnlineUiKit.ACCENT_AMBER_BG};
			case 'checking': {text: 'CHECK', color: OnlineUiKit.ACCENT_AMBER_TXT, bg: OnlineUiKit.ACCENT_AMBER_BG};
			case 'need_confirm': {text: 'SYNC', color: OnlineUiKit.ACCENT_AMBER_TXT, bg: OnlineUiKit.ACCENT_AMBER_BG};
			case 'downloading': {text: '${p.modPercent}%', color: OnlineUiKit.ACCENT_BLUE_TXT, bg: OnlineUiKit.ACCENT_BLUE_BG};
			case 'missing_base': {text: 'NO BASE', color: OnlineUiKit.ACCENT_RED_TXT, bg: OnlineUiKit.ACCENT_RED_BG};
			case 'declined': {text: 'DECLINED', color: OnlineUiKit.ACCENT_RED_TXT, bg: OnlineUiKit.ACCENT_RED_BG};
			default: {text: p.modState.toUpperCase(), color: OnlineUiKit.TXT_SECONDARY, bg: OnlineUiKit.BG_INSET};
		};
	}

	function rebuildRoster()
	{
		if (rosterGroup == null) return;
		var r = OnlineManager.room;
		if (r == null)
		{
			_lastRosterSig = '';
			destroyAndClearSpriteGroup(rosterGroup);
			rosterClickRows = [];
			return;
		}
		var sigBuf = new StringBuf();
		sigBuf.add(r.maxPlayers);
		sigBuf.addChar(r.allowSkins ? 49 : 48);
		sigBuf.add(r.songSelectorId);
		sigBuf.add('|');
		for (m in r.members)
		{
			sigBuf.add(m.id); sigBuf.add(':');
			sigBuf.add(m.name); sigBuf.add(':');
			sigBuf.addChar(m.bfSide ? 66 : 68);
			sigBuf.add(m.slotIndex);
			sigBuf.addChar(m.isSpectator ? 83 : 80);
			sigBuf.addChar(m.isHost ? 72 : 45);
			sigBuf.addChar(m.pickingSkin ? 75 : 45);
			sigBuf.addChar(m.lobbyReady ? 82 : 45);
			sigBuf.add(m.skin); sigBuf.add(':');
			sigBuf.add(m.modState); sigBuf.add(':');
			sigBuf.add(m.modPercent); sigBuf.add(':');
			sigBuf.add(m.globalRank != null ? m.globalRank : 0); sigBuf.add(':');
			sigBuf.add(m.globalFP != null ? Std.int(m.globalFP) : 0); sigBuf.add(':');
			sigBuf.add(online.OnlineTagChip.signature(m.tags)); sigBuf.add(';');
		}
		var sig:String = sigBuf.toString();
		if (sig == _lastRosterSig) return;
		_lastRosterSig = sig;
		destroyAndClearSpriteGroup(rosterGroup);
		rosterClickRows = [];

		var rw:Int = ROSTER_DRAWER_W;
		var cardW:Int = rw - 24;

		var active:Array<OnlinePlayer> = [];
		var specs:Array<String> = [];
		for (m in r.members)
		{
			if (m.isSpectator) specs.push(OnlineManager.formatMemberDisplay(m));
			else active.push(m);
		}
		active.sort(function(a, b)
		{
			if (a.bfSide != b.bfSide) return a.bfSide ? 1 : -1;
			return a.slotIndex - b.slotIndex;
		});

		var countLbl = '${active.length}/${r.maxPlayers}';
		if (rosterCountTxt != null) rosterCountTxt.text = countLbl;
		if (rosterEdgeCountTxt != null) rosterEdgeCountTxt.text = countLbl;

		var maxRows = Std.int(Math.min(8, r.maxPlayers));
		var compact = maxRows > 5;
		var rowH:Int = maxRows >= 8 ? 34 : (maxRows == 7 ? 38 : (maxRows >= 5 ? 46 : 58));
		var rowGap:Int = maxRows >= 7 ? 4 : 6;
		var pillH:Int = compact ? 20 : 24;
		var curY:Float = ROSTER_DRAWER_Y + 48;

		for (i in 0...maxRows)
		{
			var p:OnlinePlayer = i < active.length ? active[i] : null;
			if (p != null)
			{
				var isMe = (p.id == OnlineManager.myId);
				var isDj = (r.songSelectorId != null && r.songSelectorId == p.id);
				var sideCol = p.bfSide ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.ACCENT_VIOLET;
				var cardBgCol = isMe ? (OnlineUiKit.isDarkMode ? 0x422B7BF6 : 0x262B7BF6) : (OnlineUiKit.isDarkMode ? 0x1EFFFFFF : 0x120F172A);
				var cardBdrCol = isMe ? 0xAA60A5FA : (OnlineUiKit.isDarkMode ? 0x2EFFFFFF : 0x1E0F172A);
				rosterGroup.add(OnlineUiKit.makeGlassPanel(
					12, curY, cardW, rowH,
					cardBgCol, compact ? 12 : 16, cardBdrCol, 1.0, false, camUI
				));
				if (!isMe && p.id != null)
					rosterClickRows.push({playerId: p.id, x: 12, y: curY, w: cardW, h: rowH});

				var dispName = OnlineManager.formatMemberDisplay(p);
				var cleanInit:String = online.OnlineAvatarManager.extractMiuixInitial(dispName);
				var showAvatar = !compact;
				var textLeftX:Float = 24;
				if (showAvatar)
				{
					var avSize = 38;
					var avX:Float = 20;
					var avY:Float = curY + Math.floor((rowH - avSize) * 0.5);
					var rAvHash:String = (p.avatarHash != null) ? p.avatarHash.trim() : '';
					var rAvBmp = (rAvHash.length > 0) ? online.OnlineAvatarManager.getBitmap(p.name, rAvHash, false) : null;
					if (rAvBmp != null)
					{
						rosterGroup.add(online.OnlineAvatarManager.makeSquirclePhotoSprite(avX + avSize * 0.5, avY + avSize * 0.5, avSize, rAvBmp, 'ros_' + p.name + '_' + rAvHash, sideCol, OnlineUiKit.BG_CARD, camUI));
					}
					else
					{
						var seedKey:String = (p.name != null && p.name.length > 0) ? p.name : dispName;
						rosterGroup.add(online.OnlineAvatarManager.makeMiuixInitialBgSprite(avX + avSize * 0.5, avY + avSize * 0.5, avSize, seedKey, camUI));
						var initTxt = makeRosterText(avX, avY, avSize, cleanInit, 16, 0xFFFFFFFF, true, CENTER);
						initTxt.wordWrap = false;
						initTxt.drawFrame(true);
						var itScaleY:Float = (initTxt.scale != null && initTxt.scale.y > 0) ? initTxt.scale.y : 1.0;
						var itH:Float = (initTxt.textField != null && initTxt.textField.textHeight > 0) ? (initTxt.textField.textHeight * itScaleY) : 16.0;
						initTxt.y = avY + Math.round((avSize - itH) * 0.5) - 2;
						rosterGroup.add(initTxt);
					}
					textLeftX = avX + avSize + 10;
				}

				var badgeW = 96;
				var badgeX:Float = 12 + cardW - badgeW - 14;
				var nameAreaW = Math.max(90, badgeX - textLeftX - 8);

				var nameLabel:String = isMe ? (dispName + ' (You)') : dispName;
				var hasRoleTag = (p.isHost || isDj);
				var roleText:String = p.isHost ? 'HOST' : (isDj ? 'DJ' : '');
				var roleTagW:Int = p.isHost ? 46 : 28;
				var nameMaxW:Float = hasRoleTag ? Math.max(60, nameAreaW - roleTagW - 6) : nameAreaW;
				var nameY:Float = compact ? (curY + 3) : (curY + 8);
				var nameTxt = makeRosterText(textLeftX, nameY, nameMaxW, nameLabel, compact ? 11 : 14, OnlineUiKit.TXT_PRIMARY, true, LEFT);
				rosterGroup.add(nameTxt);

				nameTxt.drawFrame(true);
				var measuredNameW:Float = (nameTxt.textField != null && nameTxt.textField.textWidth > 0)
					? Math.min(nameMaxW, nameTxt.textField.textWidth + 10)
					: Math.min(nameMaxW, nameLabel.length * (compact ? 6.5 : 8.0) + 10);
				var afterNameX:Float = textLeftX + measuredNameW;
				if (hasRoleTag)
				{
					var rCol:Int = p.isHost ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_VIOLET_TXT;
					var roleTxt = makeRosterText(afterNameX, nameY + (compact ? 1 : 2), roleTagW, roleText, compact ? 9 : 10, rCol, true, LEFT);
					rosterGroup.add(roleTxt);
					afterNameX += roleTagW + 4;
				}
				if (p.tags != null)
					online.OnlineTagChip.renderRowToSpriteGroup(rosterGroup, p.tags, afterNameX, nameY + (compact ? 0 : 1), badgeX - 6, compact ? 14 : 17, 9, 4, camUI);

				var teamLbl = p.bfSide ? tr('online_team_right', 'Team Right') : tr('online_team_left', 'Team Left');
				var skLabel = if (OnlineManager.isPlayerSkinHidden(p.id))
					tr('online_skin_hidden_word', 'Hidden')
				else if (r.allowSkins && p.skin != null && p.skin.length > 0 && OnlineManager.shouldDisplayPlayerSkin(p.id))
					p.skin
				else
					tr('online_skin_default_word', 'Default');
				rosterGroup.add(makeRosterText(textLeftX, compact ? (curY + 17) : (curY + 31), nameAreaW, '$teamLbl - $skLabel', compact ? 9 : 11, OnlineManager.isPlayerSkinHidden(p.id) ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.TXT_SECONDARY, false, LEFT));

				var badge = formatModBadge(p);
				var statusFontSz:Int = compact ? 10 : 12;
				var statusTxt = makeRosterText(badgeX, curY + Math.floor((rowH - (statusFontSz + 6)) * 0.5), badgeW, badge.text, statusFontSz, badge.color, true, RIGHT);
				rosterGroup.add(statusTxt);

				var isReadyBadge = (p.modState == 'ready' && p.pickingSkin != true && p.lobbyReady == true);
				if (isReadyBadge)
				{
					statusTxt.drawFrame(true);
					var sTextW:Float = (statusTxt.textField != null && statusTxt.textField.textWidth > 0) ? statusTxt.textField.textWidth : 44.0;
					var icoSz:Int = compact ? 12 : 14;
					var chkSpr = loadOnlineIconSprite('ready', icoSz);
					if (chkSpr != null)
					{
						chkSpr.setPosition(badgeX + badgeW - sTextW - icoSz - 6, curY + Math.floor((rowH - icoSz) * 0.5));
						chkSpr.color = badge.color;
						chkSpr.scrollFactor.set();
						chkSpr.cameras = [camUI];
						rosterGroup.add(chkSpr);
					}
				}
			}
			else
			{
				rosterGroup.add(OnlineUiKit.makeGlassPanel(12, curY, cardW, rowH, OnlineUiKit.isDarkMode ? 0x14FFFFFF : 0x0C0F172A, compact ? 12 : 16, OnlineUiKit.isDarkMode ? 0x24FFFFFF : 0x180F172A, 1.0, false, camUI));
				rosterGroup.add(makeRosterText(24, curY + Math.floor((rowH - 14) * 0.5), cardW - 36, '+ Open Slot', compact ? 10 : 12, OnlineUiKit.TXT_MUTED, false, LEFT));
			}
			curY += rowH + rowGap;
		}

		spectatorsTxt.text = specs.length > 0 ? ('Spectators: ' + specs.join(', ')) : tr('online_click_char_hint', 'Click any player on stage for quick actions');
	}

	function refreshUI()
	{
		var r = OnlineManager.room;
		if (r == null) return;
		if (r.members != null)
		{
			var aliveIds:Map<String, Bool> = new Map();
			for (m in r.members)
			{
				if (m == null || m.id == null) continue;
				aliveIds.set(m.id, true);
				var nowReady:Bool = (!m.isSpectator && m.lobbyReady == true && m.pickingSkin != true && m.modState == 'ready');
				var known:Bool = _prevLobbyReadyById.exists(m.id);
				var prevReady:Bool = known ? _prevLobbyReadyById.get(m.id) : nowReady;
				_prevLobbyReadyById.set(m.id, nowReady);
				if (known && !prevReady && nowReady)
					playLobbyReadyHey(m.id);
			}
			var stale:Array<String> = [];
			for (k in _prevLobbyReadyById.keys())
				if (!aliveIds.exists(k)) stale.push(k);
			for (k in stale) _prevLobbyReadyById.remove(k);
		}
		var _uiT0:Float = haxe.Timer.stamp();

		var isHost = OnlineManager.isHost();
		var canPick = OnlineManager.canSelectSong();
		var isProvider = OnlineManager.isSongProvider();
		if (!isHost && _settingsOpen) setSettingsDrawerOpen(false);

		var activeCount = 0;
		var djName = '';
		var hostName = '';
		for (m in r.members)
		{
			if (!m.isSpectator) activeCount++;
			var md = OnlineManager.formatMemberDisplay(m);
			if (m.isHost) hostName = md;
			if (r.songSelectorId != null && m.id == r.songSelectorId) djName = md;
		}

		var curSelectorId:String = (r.songSelectorId != null) ? r.songSelectorId : '';
		if (_djSeeded && curSelectorId != _lastSongSelectorId)
		{
			_lastSongSelectorId = curSelectorId;
			if (curSelectorId == OnlineManager.myId)
				showDjHandoffBanner('SONG PICKER  •  You are now the Song Picker! Pick any song or mod.', OnlineUiKit.ACCENT_GREEN);
			else if (curSelectorId.length == 0)
			{
				var hLbl = hostName.length > 0 ? hostName : 'Host';
				showDjHandoffBanner(OnlineManager.isHost()
					? 'SONG PICKER  •  You reclaimed Song Picker control.'
					: 'SONG PICKER  •  $hLbl (Host) is now the Song Picker!', OnlineUiKit.ACCENT_BLUE);
			}
			else
			{
				var dLbl = djName.length > 0 ? djName : 'Player';
				showDjHandoffBanner('SONG PICKER  •  $dLbl is now the Song Picker!', OnlineUiKit.ACCENT_CYAN);
			}
		}
		else if (!_djSeeded)
		{
			_lastSongSelectorId = curSelectorId;
			_djSeeded = true;
		}

		var wcName = formatWinCondLabel(r.winCondition != null ? r.winCondition : 'score');
		var wantHeaderTitle:String = OnlineManager.isLanMode ? ('(LAN) ' + r.name) : r.name;
		if (headerTitle.text != wantHeaderTitle) headerTitle.text = wantHeaderTitle;
		if (OnlineManager.isLanMode)
		{
			_lastHeaderModeIsLan = true;
			var lanVis = r.isPrivate ? tr('online_vis_private', 'Private') : tr('online_vis_discoverable', 'Discoverable');
			var nextSub = '${activeCount}/${r.maxPlayers}  •  ${tr("online_win_prefix", "Win")}: $wcName  •  ${OnlineManager.getEffectivePingMs()} ms  •  $lanVis';
			if (headerSub.text != nextSub) headerSub.text = nextSub;
			codeBtn.setText(_hideCodeIp ? 'IP: •••.•••.•••' : ('IP: ' + OnlineManager.getLanShareAddress()));
		}
		else
		{
			_lastHeaderModeIsLan = false;
			var globalOnline = OnlineManager.serverOnlineCount > 0 ? '  •  ${OnlineManager.serverOnlineCount} Online' : '';
			var pubPriv = r.isPrivate ? tr('online_vis_private', 'Private') : tr('online_vis_public', 'Public');
			var nextSub = '${activeCount}/${r.maxPlayers}  •  ${tr("online_win_prefix", "Win")}: $wcName  •  ${OnlineManager.getEffectivePingMs()} ms$globalOnline  •  $pubPriv';
			if (headerSub.text != nextSub) headerSub.text = nextSub;
			codeBtn.setText(_hideCodeIp ? '#••••••' : '#${r.id}');
		}
		var mySkin = OnlineManager.getSkin();
		var nextSkinTxt:String = '    ' + (mySkin.length > 0
			? tr('online_skin_btn_fmt', 'Skin: {1}', [mySkin.length > 11 ? mySkin.substr(0, 10) + '.' : mySkin])
			: 'Skin: ' + tr('online_skin_default_word', 'DEFAULT'));
		if (nextSkinTxt != _lastSkinBtnText)
		{
			_lastSkinBtnText = nextSkinTxt;
			skinBtn.setText(nextSkinTxt);
			if (skinBtnIcon != null) alignDockButtonIcon(skinBtn, skinBtnIcon, 6);
		}

		// auto-close floating player action menu if that player was kicked, banned, or left
		if (charCtxGroup != null && charCtxGroup.visible && charCtxTargetId != null && charCtxTargetId.length > 0)
		{
			var targetStillHere = false;
			for (m in r.members)
			{
				if (m != null && m.id == charCtxTargetId) { targetStillHere = true; break; }
			}
			if (!targetStillHere)
				closePlayerContextMenu();
		}

		rebuildRoster();
		rebuildLobbyStageChars();

		var activeShPol:String = OnlineManager.getRoomShadersPolicy(r);
		var activeSideMode:String = OnlineManager.getRoomSideMode(r);

		if (r.song != null && r.song.length > 0)
		{
			songTitleTxt.text = r.song;
			var diffUp = (r.diff != null && r.diff.trim().length > 0) ? r.diff.trim().toUpperCase() : 'HARD';
			var mcDisabled = (r.disableModcharts == true);
			var hasMc = (r.hasModchart == true);
			if (songAccentStrip != null)
				songAccentStrip.color = (hasMc && !mcDisabled) ? OnlineUiKit.ACCENT_AMBER : (r.isBaseSong ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.ACCENT_VIOLET);

			var shKey = '${r.modFolder}::${r.song}::${r.isBaseSong ? 1 : 0}';
			var kKey = '${r.modFolder}::${r.song}::${r.diff}::${r.isBaseSong ? 1 : 0}';
			if (shKey != _shadersBadgeCacheKey || kKey != _keysBadgeCacheKey)
			{
				_shadersBadgeCacheKey = shKey;
				_keysBadgeCacheKey = kKey;
				_shadersBadgeCached = false;
				_keysBadgeCached = 4;
				#if sys
				var myBadgeEpoch:Int = ++_badgeProbeEpoch;
				var probeSnap:Dynamic = {
					modFolder: r.modFolder,
					song: r.song,
					diff: r.diff,
					isBaseSong: r.isBaseSong
				};
				var expectShKey = shKey;
				var expectKKey = kKey;
				Thread.create(function()
				{
					var t0 = haxe.Timer.stamp();
					var hasSh = false;
					var kc = 4;
					try { hasSh = detectSongHasShaders(probeSnap); } catch (_:Dynamic) {}
					try { kc = detectSongKeyCount(probeSnap); } catch (_:Dynamic) {}
					var dtMs = Math.round((haxe.Timer.stamp() - t0) * 1000);
					if (dtMs >= 15)
						backend.DebugTrace.code('ONL:BADGE_PROBE', 'song=' + Std.string(probeSnap.song) + ' sh=' + hasSh + ' keys=' + kc + ' dt=' + dtMs + 'ms');
					OnlineManager.runOnMain(function()
					{
						if (!_stateAlive || myBadgeEpoch != _badgeProbeEpoch) return;
						if (_shadersBadgeCacheKey == expectShKey && _keysBadgeCacheKey == expectKKey)
						{
							if (_shadersBadgeCached != hasSh || _keysBadgeCached != kc)
							{
								_shadersBadgeCached = hasSh;
								_keysBadgeCached = kc;
								_roomUiDirty = true;
							}
						}
					});
				});
				#else
				_shadersBadgeCached = detectSongHasShaders(r);
				_keysBadgeCached = detectSongKeyCount(r);
				#end
			}
			var _uiDtMs:Int = Math.round((haxe.Timer.stamp() - _uiT0) * 1000);
			if (_uiDtMs >= 16)
				backend.DebugTrace.code('ONL:ROOM_UI', 'slow refreshUI dt=' + _uiDtMs + 'ms song=' + Std.string(r.song));

			var modLineStr:String = '';
			if (r.isBaseSong)
			{
				var roomVtDisp:String = OnlineManager.resolveRoomVoiceTrack(r);
				modLineStr = (roomVtDisp.length > 0)
					? (tr('freeplay_base_game', 'Base Game') + ' (' + roomVtDisp.toUpperCase() + ')')
					: tr('freeplay_base_game', 'Base Game');
			}
			else
			{
				var cneTag = (r.isCodename == true || (r.weekName != null && StringTools.startsWith(Std.string(r.weekName), 'cne_'))) ? ' [Codename]' : ((r.isVSlice == true) ? ' [V-Slice]' : '');
				var roomVtMod:String = OnlineManager.resolveRoomVoiceTrack(r);
				var mixTag:String = (roomVtMod.length > 0) ? (' (' + roomVtMod.toUpperCase() + ')') : '';
				modLineStr = '${r.modTitle}$cneTag$mixTag';
			}
			songModTxt.visible = false;
			songModTxt.text = modLineStr;

			// Concept A clean single-line typographic metadata (only difficulty carries subtle accent)
			if (songMetaChipsGroup != null)
			{
				var mutedCol:Int = OnlineUiKit.isDarkMode ? 0xFFA6B0C0 : 0xFF475569;
				var modCol:Int = OnlineUiKit.isDarkMode ? 0xFFAFB8C8 : 0xFF334155;
				var chips:Array<{label:String, col:Int}> = [];
				if (modLineStr.length > 0) chips.push({label: modLineStr, col: modCol});
				var dLow = diffUp.toLowerCase();
				var diffCol:Int = (dLow == 'erect' || dLow == 'nightmare') ? 0xFFC4A0FA
					: (dLow == 'easy' ? 0xFF6ED5A0 : 0xFF76BCFC);
				chips.push({label: diffUp, col: diffCol});
				if (_keysBadgeCached > 4) chips.push({label: '${_keysBadgeCached}K', col: mutedCol});
				if (hasMc && !mcDisabled) chips.push({label: 'Modchart', col: mutedCol});
				else if (mcDisabled) chips.push({label: tr('online_chip_modcharts_off', 'Modcharts OFF'), col: mutedCol});
				if (activeShPol == 'off') chips.push({label: 'Shaders OFF', col: mutedCol});
				else if (activeShPol == 'on') chips.push({label: 'Shaders ON', col: mutedCol});
				else if (_shadersBadgeCached) chips.push({label: 'Shaders', col: mutedCol});
				if (r.portKeys != null && r.portKeys >= 1 && r.portKeys <= 9) chips.push({label: '${r.portKeys}K', col: mutedCol});
				if (r.overchart != null && r.overchart >= 1 && r.overchart <= 3) chips.push({label: 'OC ' + backend.OverchartUtil.getLevelLabel(r.overchart), col: mutedCol});
				if (r.notesOnly == true) chips.push({label: tr('online_chip_notes_only', 'NOTES ONLY'), col: mutedCol});
				chips.push({label: wcName, col: mutedCol});
				if (!r.allowSkins) chips.push({label: 'Skins OFF', col: mutedCol});
				if (activeSideMode == 'bf') chips.push({label: tr('online_chip_duet_right', 'Duet Right'), col: mutedCol});
				else if (activeSideMode == 'dad') chips.push({label: tr('online_chip_duet_left', 'Duet Left'), col: mutedCol});
				if (r.fairPlayLock == true) chips.push({label: tr('online_chip_fair_on', 'Fair play'), col: mutedCol});
				if (r.syncMode == 'full') chips.push({label: 'Full Mod', col: mutedCol});
				if (r.hasPassword) chips.push({label: tr('online_locked_badge', 'Locked'), col: mutedCol});
				rebuildSongMetaChips(chips);
			}
		}
		else
		{
			if (songAccentStrip != null) songAccentStrip.color = OnlineUiKit.BORDER_STRONG;
			if (songMetaChipsGroup != null)
			{
				destroyAndClearGroup(songMetaChipsGroup);
				_lastMetaChipsSig = '__IDLE__';
			}
			songTitleTxt.text = tr('online_no_song_selected', 'No Song Selected');
			songModTxt.visible = true;
			songModTxt.text = canPick
				? tr('online_click_select_song', 'Click "Pick Song" below to pick any track.')
				: (djName.length > 0
					? tr('online_waiting_dj_song', 'Waiting for {1} (Song Picker) to pick a song...', [djName])
					: tr('online_waiting_host_song', 'Waiting for Host to pick a song...'));
		}

		if (isHost && _settingsDrawerBuilt && streamOptBtn != null)
		{
			var isExtOpt = (r.streamOptimized == true) && OnlineManager.isStreamOptExtreme();
			streamOptBtn.enabled = true;
			streamOptBtn.setText(!r.streamOptimized
				? tr('online_room_opt_slow', 'Stream: OFF (Slow)')
				: (isExtOpt ? tr('online_room_opt_ext', 'Stream: Extreme') : tr('online_room_opt_fast', 'Stream: Fast (Lite)')));
			streamOptBtn.setColors(
				!r.streamOptimized ? roomInsetCol() : (isExtOpt ? OnlineUiKit.ACCENT_AMBER_BG : OnlineUiKit.ACCENT_BLUE_BG),
				isExtOpt ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_BLUE,
				!r.streamOptimized ? OnlineUiKit.TXT_SECONDARY : (isExtOpt ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_BLUE_TXT)
			);
			winCondBtn.setText('${tr("online_win_prefix", "Win")}: $wcName');
			skinsAllowBtn.setText(r.allowSkins ? tr('online_drawer_skins_on', 'Custom Skins: ON') : tr('online_drawer_skins_off', 'Custom Skins: OFF'));
			skinsAllowBtn.setColors(roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY);
			if (modchartsBtn != null)
			{
				var mcOff = (r.disableModcharts == true);
				var mcFair = (!mcOff && r.fairPlayLock == true);
				if (mcOff)
				{
					modchartsBtn.setText(tr('online_drawer_mc_off', 'Modchart: Off'));
					modchartsBtn.setColors(OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.ACCENT_AMBER_TXT);
				}
				else if (mcFair)
				{
					modchartsBtn.setText(tr('online_drawer_mc_fair', 'Modchart: Fair play'));
					modchartsBtn.setColors(OnlineUiKit.ACCENT_GREEN_BG, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_TXT);
				}
				else
				{
					modchartsBtn.setText(tr('online_drawer_mc_on', 'Modchart: On'));
					modchartsBtn.setColors(roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY);
				}
			}
			if (shadersRuleBtn != null)
			{
				var shPol = OnlineManager.getRoomShadersPolicy(r);
				switch (shPol)
				{
					case 'on':
						shadersRuleBtn.setText(tr('online_drawer_sh_on', 'Shaders: Force ON'));
						shadersRuleBtn.setColors(OnlineUiKit.ACCENT_GREEN_BG, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_TXT);
					case 'off':
						shadersRuleBtn.setText(tr('online_drawer_sh_off', 'Shaders: Force OFF'));
						shadersRuleBtn.setColors(OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.ACCENT_AMBER_TXT);
					default:
						shadersRuleBtn.setText(tr('online_drawer_sh_user', 'Shaders: User Choice'));
						shadersRuleBtn.setColors(roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY);
				}
			}
			if (sideModeBtn != null)
			{
				var sm = OnlineManager.getRoomSideMode(r);
				switch (sm)
				{
					case 'bf':
						sideModeBtn.setText(tr('online_drawer_team_bf', 'Team: Duet Right'));
						sideModeBtn.setColors(OnlineUiKit.ACCENT_BLUE_BG, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_TXT);
					case 'dad':
						sideModeBtn.setText(tr('online_drawer_team_dad', 'Team: Duet Left'));
						sideModeBtn.setColors(OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.ACCENT_AMBER_TXT);
					default:
						sideModeBtn.setText(tr('online_drawer_team_auto', 'Team: Free Choice'));
						sideModeBtn.setColors(roomInsetCol(), roomHoverCol(), OnlineUiKit.TXT_PRIMARY);
				}
			}
			if (fairPlayBtn != null)
			{
				var fairOn = (r.fairPlayLock == true);
				fairPlayBtn.setText(fairOn ? tr('online_drawer_fair_on', 'Fair play: ON') : tr('online_drawer_fair_off', 'Fair play: OFF'));
				fairPlayBtn.setColors(
					fairOn ? OnlineUiKit.ACCENT_GREEN_BG : OnlineUiKit.ACCENT_AMBER_BG,
					fairOn ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.BTN_SECONDARY_HOVER,
					fairOn ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_AMBER_TXT
				);
			}
			if (syncModeBtn != null)
			{
				syncModeBtn.setText(tr('online_drawer_sync_song', 'Sync: Song Only'));
				syncModeBtn.setColors(roomInsetCol(), roomInsetCol(), OnlineUiKit.TXT_MUTED);
			}
			if (notesOnlyBtn != null)
			{
				var notesOnlyOn = (r.notesOnly == true);
				notesOnlyBtn.setText(notesOnlyOn
					? tr('online_drawer_notes_only_on', 'Notes Only: ON')
					: tr('online_drawer_notes_only_off', 'Notes Only: OFF'));
				notesOnlyBtn.setColors(
					notesOnlyOn ? OnlineUiKit.ACCENT_BLUE_BG : roomInsetCol(),
					notesOnlyOn ? OnlineUiKit.ACCENT_BLUE : roomHoverCol(),
					notesOnlyOn ? OnlineUiKit.ACCENT_BLUE_TXT : OnlineUiKit.TXT_PRIMARY
				);
			}
			// auto-sync host's gameplay "Turn countdown" setting to all players in the room
			var hostCd = (ClientPrefs.data.turnCountdown != false);
			if (_lastSyncedHostTurnCd != hostCd && (r.turnCountdown != false) != hostCd)
			{
				_lastSyncedHostTurnCd = hostCd;
				OnlineManager.updateRoomSettings(null, null, null, null, null, null, null, null, null, null, null, null, null, null, null, hostCd);
			}
			if (roomPassStateTxt != null)
			{
				roomPassStateTxt.text = r.hasPassword ? 'PASSWORD SET' : 'OPEN ROOM';
				roomPassStateTxt.color = r.hasPassword ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT;
			}
			if (roomPassClearBtn != null)
				roomPassClearBtn.enabled = r.hasPassword;
			if (settingsChoiceAddPlayerBtn != null)
			{
				var on2p:Bool = online.LocalCoopManager.enabled;
				settingsChoiceAddPlayerBtn.setText(on2p
					? tr('online_add_player_active_btn', 'Local 2P: ON (Edit)')
					: tr('online_add_player_btn', '+ Add Player'));
				if (on2p)
					OnlineUiKit.styleModernButton(settingsChoiceAddPlayerBtn, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, 12);
				else
					OnlineUiKit.styleMiuixSecondary(settingsChoiceAddPlayerBtn, 12);
			}
			refreshMuteAllButtons();
		}
		if (swapSideBtn != null)
		{
			var smSwap = OnlineManager.getRoomSideMode(r);
			var duetLocked = (smSwap == 'bf' || smSwap == 'dad');
			swapSideBtn.setText('    ' + (duetLocked ? tr('online_duet_locked_btn', 'Team Locked') : tr('online_switch_team_btn', 'Switch Team')));
			swapSideBtn.alpha = duetLocked ? 0.52 : 1.0;
			if (swapSideIcon != null) { alignDockButtonIcon(swapSideBtn, swapSideIcon, 6); swapSideIcon.alpha = swapSideBtn.alpha; }
		}
		if (guestQuickSwapBtn != null)
		{
			var smSwapG = OnlineManager.getRoomSideMode(r);
			var duetLockedG = (smSwapG == 'bf' || smSwapG == 'dad');
			guestQuickSwapBtn.setText('    ' + (duetLockedG ? tr('online_duet_locked_btn', 'Team Locked') : tr('online_switch_team_btn', 'Switch Team')));
			guestQuickSwapBtn.alpha = duetLockedG ? 0.52 : 1.0;
			if (guestQuickSwapIcon != null) { alignDockButtonIcon(guestQuickSwapBtn, guestQuickSwapIcon, 6); guestQuickSwapIcon.alpha = guestQuickSwapBtn.alpha; }
		}
		if (guestQuickSkinBtn != null && guestQuickSkinIcon != null)
			alignDockButtonIcon(guestQuickSkinBtn, guestQuickSkinIcon, 6);

		var hasSong:Bool = (r.song != null && r.song.length > 0);
		var allSynced:Bool = hasSong;
		var allLobbyReady = true;
		var guestTotal = 0;
		var guestReadyCount = 0;
		var unreadyNames:Array<String> = [];
		var pickingWho = '';
		var syncingWho = '';
		var syncingPct = 0;
		var syncingState = '';
		for (m in r.members)
		{
			if (m.isSpectator) continue;
			var md2 = OnlineManager.formatMemberDisplay(m);
			if (m.pickingSkin == true && pickingWho.length == 0) pickingWho = md2;
			if (m.modState != 'ready')
			{
				allSynced = false;
				if (syncingWho.length == 0)
				{
					syncingWho = md2;
					syncingPct = m.modPercent;
					syncingState = m.modState != null ? m.modState : '';
				}
			}
			guestTotal++;
			if (m.lobbyReady == true) guestReadyCount++;
			else
			{
				allLobbyReady = false;
				unreadyNames.push(md2);
			}
		}

		var prog = OnlineModSync.getProgressSnapshot();
		var showConfirm = !isProvider && OnlineManager.pendingModPrompt != null && !prog.active;
		var showFullProgress = prog.active && !_transferMinimized;

		idleControlsGroup.visible = !showFullProgress && !showConfirm;
		idleControlsGroup.active = !showFullProgress && !showConfirm;
		confirmGroup.visible = showConfirm;
		confirmGroup.active = showConfirm;
		progressGroup.visible = showFullProgress;
		progressGroup.active = showFullProgress;

		if (changeSongTopBtn != null)
			changeSongTopBtn.visible = canPick && hasSong;
		if (songTitleTxt != null)
			songTitleTxt.fieldWidth = (canPick && hasSong) ? (_dockProgressW - 72 - 318) : (_dockProgressW - 72 - 208);

		var showPickSlot = canPick && !hasSong;
		var showHostReadySlot = isHost && hasSong;
		var showGuestReadySlot = !isHost && (hasSong || !canPick);
		selectSongBtn.visible = showPickSlot;
		selectSongBtn.enabled = showPickSlot;
		selectSongBtn.setText(tr('online_select_song_btn', 'Pick Song'));
		if (selectSongFullBtn != null) selectSongFullBtn.visible = false;
		settingsToggleBtn.visible = true;
		checkAsymmetricChartPrompt(r);

		if (readyToggleBtn != null)
		{
			readyToggleBtn.visible = showGuestReadySlot;
			if (showGuestReadySlot)
			{
				var targetX:Float = _ox + 20;
				if (Math.abs(readyToggleBtn.x - targetX) > 1.0)
				{
					readyToggleBtn.x = targetX;
					if (readyToggleBtn.label != null) readyToggleBtn.label.x = targetX;
				}
				readyToggleBtn.enabled = hasSong && !prog.active && !showConfirm;
				if (!hasSong)
				{
					readyToggleBtn.setText(tr('online_waiting_short', 'Waiting...'));
					OnlineUiKit.styleModernButton(readyToggleBtn, OnlineUiKit.isDarkMode ? 0x10FFFFFF : 0x0E0F172A, OnlineUiKit.isDarkMode ? 0x18FFFFFF : 0x140F172A, OnlineUiKit.isDarkMode ? 0x20FFFFFF : 0x1E0F172A, OnlineUiKit.isDarkMode ? 0xFFA6B0C0 : 0xFF64748B, 21);
					if (readyToggleIcon != null) readyToggleIcon.visible = false;
				}
				else
				{
					var myReady:Bool = OnlineManager.isLocalLobbyReady();
					readyToggleBtn.setText(myReady ? ('    ' + tr('online_ready_on_btn', 'READY!')) : ('    ' + tr('online_mark_ready_btn', 'MARK READY')));
					if (myReady)
						OnlineUiKit.styleModernButton(readyToggleBtn, 0xEE369C6C, 0xFF40AE7A, 0x5F84E2B4, 0xFFFFFFFF, 21);
					else
						OnlineUiKit.styleModernButton(readyToggleBtn, 0xE6B98228, 0xFFCA9334, 0x55FDE68A, 0xFFFFFFFF, 21);
					if (readyToggleIcon != null)
					{
						readyToggleIcon.visible = true;
						alignDockButtonIcon(readyToggleBtn, readyToggleIcon, 6);
					}
				}
			}
			else if (readyToggleIcon != null && !showHostReadySlot)
			{
				readyToggleIcon.visible = false;
			}
		}

		// Always show balanced Concept A trio: [Slot 1] [Switch Team] [Change Skin]
		if (guestQuickSwapBtn != null) guestQuickSwapBtn.visible = true;
		if (guestQuickSwapIcon != null) guestQuickSwapIcon.visible = true;
		if (guestQuickSkinBtn != null) guestQuickSkinBtn.visible = true;
		if (guestQuickSkinIcon != null) guestQuickSkinIcon.visible = true;
		if (swapSideBtn != null) swapSideBtn.visible = false;
		if (swapSideIcon != null) swapSideIcon.visible = false;
		startMatchBtn.visible = showHostReadySlot;
		var showRetrySync = hasSong && !isProvider && !prog.active && !showConfirm && OnlineManager.canRetrySync();
		if (retrySyncBtn != null)
		{
			retrySyncBtn.visible = showRetrySync;
			if (showRetrySync)
			{
				retrySyncBtn.enabled = OnlineManager.getSyncRetryCooldownLeft() <= 0.0;
				retrySyncBtn.setText(tr('online_retry_sync_btn', 'Retry Sync'));
			}
		}

		if (!hasSong)
		{
			readyStatusDot.color = OnlineUiKit.TXT_MUTED;
			readyStatusTxt.color = OnlineUiKit.TXT_SECONDARY;
			readyStatusTxt.text = canPick
				? tr('online_ready_pick_song', 'Select a song to prepare the match.')
				: tr('online_waiting_song', 'Waiting for a song to be selected...');
		}
		else if (pickingWho.length > 0)
		{
			readyStatusDot.color = OnlineUiKit.ACCENT_VIOLET;
			readyStatusTxt.color = OnlineUiKit.ACCENT_VIOLET_TXT;
			readyStatusTxt.text = tr('online_picking_skin_fmt', '{1} is choosing a character skin...', [pickingWho]);
		}
		else if (showRetrySync)
		{
			var localSt = OnlineManager.getLocalPlayer();
			var isHardFail:Bool = (localSt != null && (localSt.modState == 'error' || localSt.modState == 'declined' || localSt.modState == 'missing_base'));
			readyStatusDot.color = isHardFail ? OnlineUiKit.ACCENT_RED : OnlineUiKit.ACCENT_AMBER;
			readyStatusTxt.color = isHardFail ? OnlineUiKit.ACCENT_RED_TXT : OnlineUiKit.ACCENT_AMBER_TXT;
			var customReason = OnlineManager.getSyncFailureNotice();
			readyStatusTxt.text = (customReason != null && customReason.length > 0)
				? customReason
				: (isHardFail
					? tr('online_sync_failed_short', 'Sync failed - tap Retry.')
					: tr('online_sync_stalled_hint', 'Sync stalled - tap Retry.'));
		}
		else if (!allSynced)
		{
			var isOtherFail = (syncingState == 'error' || syncingState == 'declined' || syncingState == 'missing_base');
			readyStatusDot.color = isOtherFail ? OnlineUiKit.ACCENT_RED : OnlineUiKit.ACCENT_AMBER;
			readyStatusTxt.color = isOtherFail ? OnlineUiKit.ACCENT_RED_TXT : OnlineUiKit.ACCENT_AMBER_TXT;
			var checkLbl = tr('online_checking_word', 'checking');
			var snapSpd = OnlineModSync.getProgressSnapshot();
			var stateLbl = switch (syncingState)
			{
				case 'error': tr('online_sync_err_word', 'sync error');
				case 'declined': tr('online_sync_declined_word', 'paused');
				case 'missing_base': tr('online_sync_missing_base_word', 'missing base');
				default: checkLbl;
			};
			var pctStr = (!isOtherFail && syncingPct > 0) ? (syncingPct + '%') : (!isOtherFail && snapSpd.active && snapSpd.percent > 0 ? (snapSpd.percent + '%') : stateLbl);
			var spdStr = (!isOtherFail && snapSpd.active && snapSpd.speedBps > 0) ? (' • ' + formatTransferSpeed(snapSpd.speedBps)) : '';
			readyStatusTxt.text = syncingWho.length > 0
				? '${syncingWho}: ${pctStr}${spdStr}'
				: tr('online_waiting_sync', 'Waiting for all players to finish syncing...');
		}
		else if (!allLobbyReady)
		{
			readyStatusDot.color = OnlineUiKit.ACCENT_AMBER;
			readyStatusTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
			var waitList = unreadyNames.slice(0, 2).join(', ') + (unreadyNames.length > 2 ? ' +${unreadyNames.length - 2}' : '');
			readyStatusTxt.text = isHost
				? tr('online_waiting_ready_host_fmt', 'Waiting Ready ({1}/{2}): {3}', [guestReadyCount, guestTotal, waitList])
				: tr('online_waiting_ready_guest_fmt', 'Waiting Ready ({1}/{2}): {3}', [guestReadyCount, guestTotal, waitList]);
		}
		else
		{
			readyStatusDot.color = OnlineUiKit.ACCENT_GREEN;
			readyStatusTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
			readyStatusTxt.text = tr('online_all_ready_starting', 'All players ready — starting match!');
		}

		if (readyProgressBg != null && readyProgressFill != null)
		{
			var barFrac:Float = 0.0;
			var barCol:Int = 0xEB4CBA80;
			if (!hasSong)
			{
				barFrac = 0.0;
			}
			else if (!allSynced)
			{
				var snapBar = OnlineModSync.getProgressSnapshot();
				var pBar:Int = syncingPct > 0 ? syncingPct : (snapBar.active ? snapBar.percent : 0);
				barFrac = Math.max(0.0, Math.min(1.0, pBar / 100.0));
				barCol = (syncingState == 'error' || syncingState == 'declined' || syncingState == 'missing_base') ? 0xEBEF6B6B : 0xEB4CBA80;
			}
			else if (guestTotal > 0 && !allLobbyReady)
			{
				barFrac = Math.max(0.0, Math.min(1.0, guestReadyCount / guestTotal));
				barCol = 0xEBD4A23A;
			}
			else if (allLobbyReady)
			{
				barFrac = 1.0;
				barCol = 0xEB4CBA80;
			}
			readyProgressBg.visible = hasSong;
			readyProgressFill.visible = hasSong && barFrac > 0.004;
			if (readyProgressFill.visible)
			{
				readyProgressFill.color = barCol & 0xFFFFFF;
				readyProgressFill.alpha = ((barCol >>> 24) & 0xFF) / 255.0;
				readyProgressFill.scale.set(Math.max(1.0, Math.round(_dockProgressW * barFrac)), 1);
				readyProgressFill.updateHitbox();
			}
		}

		if (isHost && hasSong)
		{
			var myReadyHost:Bool = OnlineManager.isLocalLobbyReady();
			var hostBtnStyle:Int = myReadyHost ? 2 : 1;
			if (hostBtnStyle != _lastHostReadyStyle)
			{
				_lastHostReadyStyle = hostBtnStyle;
				if (hostBtnStyle == 2)
					OnlineUiKit.styleModernButton(startMatchBtn, 0xEE369C6C, 0xFF40AE7A, 0x5F84E2B4, 0xFFFFFFFF, 21);
				else
					OnlineUiKit.styleModernButton(startMatchBtn, 0xE6B98228, 0xFFCA9334, 0x55FDE68A, 0xFFFFFFFF, 21);
			}
			startMatchBtn.enabled = !prog.active && !showConfirm;
			if (myReadyHost)
				startMatchBtn.setText('    ' + tr('online_ready_on_btn', 'READY!') + (guestTotal > 1 ? ' ($guestReadyCount/$guestTotal)' : ''));
			else
				startMatchBtn.setText('    ' + tr('online_mark_ready_btn', 'MARK READY') + (guestTotal > 1 ? ' ($guestReadyCount/$guestTotal)' : ''));
			if (readyToggleIcon != null)
			{
				readyToggleIcon.visible = true;
				alignDockButtonIcon(startMatchBtn, readyToggleIcon, 6);
			}
		}

		if (showConfirm)
		{
			var pr = OnlineManager.pendingModPrompt;
			var destLabel = pr.isTemporaryCache ? 'modsCache/${pr.modFolder}/' : 'mods/${pr.modFolder}/';
			confirmTitleTxt.text = pr.modTitle != null && pr.modTitle.length > 0 ? pr.modTitle : pr.modFolder;
			confirmMetaTxt.text = '${pr.missingIndices.length} files  •  ${OnlineModSync.formatBytes(pr.missingBytes)}  •  Destination: $destLabel';
			var hasMirror = (pr.mirrorUrl != null && pr.mirrorUrl.length > 0);
			if (confirmMirrorBtn != null)
			{
				confirmMirrorBtn.visible = hasMirror;
				confirmMirrorBtn.active = hasMirror;
			}
			confirmDetailTxt.text = (pr.alteredSummary != null && pr.alteredSummary.length > 0)
				? ('Integrity check: ' + pr.alteredSummary)
				: (hasMirror
					? 'Download from mirror or directly via P2P.'
					: (pr.isTemporaryCache
						? 'Saved in modsCache/ (cleans after 7 days unused).'
						: 'Installs to your mods/ folder.'));
		}

		refreshFullModPromptUI();
		refreshProgressBar();
	}

	function refreshFullModPromptUI()
	{
		if (fullModGroup == null) return;
		var fm = OnlineManager.fullModPrompt;
		var showFm = (fm != null && !OnlineManager.inMatch);
		if (!showFm)
		{
			_fullModWarnMode = false;
			_lastFullModKey = '';
			fullModGroup.visible = false;
			fullModGroup.active = false;
			return;
		}
		var fmKey = fm.modFolder + '|' + fm.mirrorUrl;
		if (fmKey != _lastFullModKey)
		{
			_lastFullModKey = fmKey;
			_fullModWarnMode = false;
		}
		fullModGroup.visible = true;
		fullModGroup.active = true;
		if (_fullModWarnMode)
		{
			fullModTitleTxt.text = tr('online_untrusted_title', 'Unrecognized Website');
			fullModTitleTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
			var hLabel = (fm.rawHost != null && fm.rawHost.length > 0) ? fm.rawHost : fm.hostLabel;
			fullModBodyTxt.text = tr('online_untrusted_body', 'Be careful where you go! "{1}" is not recognized by Uli Engine.\nOnly continue if you trust this link.', [hLabel]);
			fullModYesBtn.setText(tr('online_untrusted_continue', 'Continue'));
			fullModYesBtn.setColors(OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER, FlxColor.BLACK);
			fullModNoBtn.setText(tr('online_untrusted_cancel', 'Cancel'));
		}
		else
		{
			fullModTitleTxt.text = tr('online_full_mod_title', 'Download Full Mod?');
			fullModTitleTxt.color = OnlineUiKit.TXT_PRIMARY;
			fullModBodyTxt.text = tr('online_full_mod_body', 'This song has a link on {1} ({2}).\nDirect transfer is running in the background.', [fm.hostLabel, fm.modTitle]);
			fullModYesBtn.setText(tr('online_full_mod_yes', 'Yes'));
			fullModYesBtn.setColors(OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE);
			fullModNoBtn.setText(tr('online_full_mod_no', 'No'));
		}
	}

	function refreshProgressBar()
	{
		var prog = OnlineModSync.getProgressSnapshot();
		if (_wasTransferActive && !prog.active)
		{
			_pendingCharRefresh = true;
			_transferMinimized = false;
		}
		_wasTransferActive = prog.active;

		var curRoom = OnlineManager.room;
		for (actor in stageActors)
		{
			if (actor == null || actor.plateBg == null || actor.pingTxt == null) continue;

			// translucent overhead download bar right above player name
			var showDlBar = false;
			var dlPct = 0;
			if (curRoom != null && curRoom.members != null)
			{
				for (mem in curRoom.members)
				{
					if (mem != null && mem.id == actor.playerId)
					{
						if (mem.modState == 'downloading')
						{
							showDlBar = true;
							dlPct = Std.int(Math.max(0, Math.min(100, mem.modPercent)));
						}
						break;
					}
				}
			}
			if (!showDlBar && prog.active && !prog.isUploading && actor.playerId == OnlineManager.myId)
			{
				showDlBar = true;
				dlPct = Std.int(Math.max(0, Math.min(100, prog.percent)));
			}

			if (actor.dlBarBg != null && actor.dlBarFill != null && actor.dlBarTxt != null)
			{
				actor.dlBarBg.visible = showDlBar;
				actor.dlBarFill.visible = showDlBar;
				actor.dlBarTxt.visible = showDlBar;
				if (showDlBar && dlPct != actor.dlLastPct)
				{
					actor.dlLastPct = dlPct;
					var fillW2x = Math.max(4.0, actor.dlBarMaxW * 2.0 * (dlPct / 100.0));
					if (actor.dlBarFill.clipRect == null)
						actor.dlBarFill.clipRect = new flixel.math.FlxRect(0, 0, fillW2x, 8);
					else
					{
						actor.dlBarFill.clipRect.set(0, 0, fillW2x, 8);
						actor.dlBarFill.clipRect = actor.dlBarFill.clipRect;
					}
					actor.dlBarTxt.text = 'Downloading...   $dlPct%';
				}
			}

			// keep integrated ping + antenna & lobby status rows inside the floating player card updated in place
			var pState = resolveCardPingState(actor.playerId);
			var fullPingLabel = pState.label + getMemberRankSuffix(actor.playerId);
			if (fullPingLabel != actor.pingStr || pState.col != actor.pingCol || pState.bars != actor.pingBars)
			{
				if (actor.pingIcon != null && (pState.bars != actor.pingBars || pState.col != actor.pingCol))
				{
					var pcs:Float = _cardZoomScales.exists(actor.playerId) ? _cardZoomScales.get(actor.playerId) : 1.0;
					var pOrigX = actor.pingIcon.x;
					var pOrigY = actor.pingIcon.y;
					actor.pingIcon.loadGraphic(getPingAntennaGraphic(pState.bars, pState.col));
					actor.pingIcon.origin.set(0, 0);
					actor.pingIcon.offset.set(0, 0);
					actor.pingIcon.scale.set(pcs, pcs);
					actor.pingIcon.setPosition(pOrigX, pOrigY);
					actor.pingIcon.antialiasing = true;
				}
				actor.pingTxt.wordWrap = false;
				actor.pingTxt.text = fullPingLabel;
				actor.pingTxt.color = OnlineUiKit.isDarkMode ? 0xFFDDE2EC : 0xFF334155;
				actor.pingStr = fullPingLabel;
				actor.pingCol = pState.col;
				actor.pingBars = pState.bars;
			}
			if (actor.plateStatusTxt != null)
			{
				var stInfo = resolveCardLobbyStatus(actor.playerId);
				if (stInfo.label != actor.plateStatusStr || stInfo.col != actor.plateStatusCol)
				{
					actor.plateStatusTxt.wordWrap = false;
					var uRgb:Int = stInfo.col & 0xFFFFFF;
					actor.plateStatusTxt.text = stInfo.label;
					actor.plateStatusTxt.color = OnlineUiKit.isDarkMode
						? (uRgb == 0x4ADE80 ? 0xFFE8FFF2 : (uRgb == 0xFBBF24 ? 0xFFFEF3C7 : (uRgb == 0x38D6FF ? 0xFFE0F7FF : 0xFFE2E8F0)))
						: (uRgb == 0x4ADE80 ? 0xFF14532D : (uRgb == 0xFBBF24 ? 0xFF78350F : (uRgb == 0x38D6FF ? 0xFF0C4A6E : 0xFF334155)));
					if (actor.plateAvatarIcon != null)
					{
						var scs:Float = _cardZoomScales.exists(actor.playerId) ? _cardZoomScales.get(actor.playerId) : 1.0;
						var sOrigX = actor.plateAvatarIcon.x;
						var sOrigY = actor.plateAvatarIcon.y;
						var chipKeepW:Int = (actor.plateAvatarIcon.frameWidth > 20) ? actor.plateAvatarIcon.frameWidth : 90;
						actor.plateAvatarIcon.loadGraphic(makeStatusChipBitmap(chipKeepW, 24, stInfo.col));
						actor.plateAvatarIcon.scale.set(scs, scs);
						actor.plateAvatarIcon.setPosition(sOrigX, sOrigY);
						actor.plateAvatarIcon.antialiasing = true;
					}
					actor.plateStatusStr = stInfo.label;
					actor.plateStatusCol = stInfo.col;
				}
			}
		}

		var showConfirm = !OnlineManager.isSongProvider() && OnlineManager.pendingModPrompt != null && !prog.active;
		var showFullProgress = prog.active && !_transferMinimized;
		var showBgPill = prog.active && _transferMinimized && !showConfirm;
		progressGroup.visible = showFullProgress;
		progressGroup.active = showFullProgress;
		confirmGroup.visible = showConfirm;
		confirmGroup.active = showConfirm;
		idleControlsGroup.visible = !showFullProgress && !showConfirm;
		idleControlsGroup.active = !showFullProgress && !showConfirm;

		if (bgSyncPillBtn != null)
		{
			bgSyncPillBtn.visible = showBgPill;
			if (bgSyncPillIcon != null) bgSyncPillIcon.visible = showBgPill;
			if (showBgPill)
				bgSyncPillBtn.setText('     BG Sync ${prog.percent}%  •  Open');
		}

		if (!prog.active)
		{
			if (progressCloudIcon != null) progressCloudIcon.visible = false;
			return;
		}

		if (inviteFriendsBtn != null) inviteFriendsBtn.visible = (!OnlineManager.isLanMode && OnlineManager.isLoggedIn());

		var r = OnlineManager.room;
		var baseTitleLbl:String = (r != null && r.song != null && r.song.length > 0)
			? (r.diff != null && r.diff.length > 0 ? '${r.song} [${r.diff}]' : r.song)
			: ((prog.modFolder != null && prog.modFolder.length > 0) ? prog.modFolder : '');
		var txTag = (prog.transport == 'LAN') ? 'LAN' : '';
		var titleLbl:String = (txTag.length > 0) ? '$baseTitleLbl  [$txTag]' : baseTitleLbl;
		var isCloudDrop = (prog.transport == 'DROP' && prog.transferId != 'host_opt');
		if (progressCloudIcon != null) progressCloudIcon.visible = isCloudDrop;
		if (progressSubTxt != null)
		{
			var wantSubX = _progressSubBaseX + (isCloudDrop ? 26 : 0);
			var wantSubW = _progressSubBaseW - (isCloudDrop ? 26 : 0);
			if (progressSubTxt.x != wantSubX) progressSubTxt.x = wantSubX;
			if (progressSubTxt.fieldWidth != wantSubW) progressSubTxt.fieldWidth = wantSubW;
		}

		if (prog.transferId == 'host_opt')
		{
			progressPhaseBg.color = 0xFF8B5CF6;
			progressPhaseTxt.color = 0xFFFFFFFF;
			progressPhaseTxt.text = tr('online_phase_preparing', 'PREPARING');
			progressSubTxt.text = baseTitleLbl;
			progressBar.setAccentColor(OnlineUiKit.ACCENT_VIOLET);
		}
		else if (prog.isUploading)
		{
			progressPhaseBg.color = (prog.transport == 'DROP') ? 0xFF0EA5E9 : 0xFF28B9E8;
			progressPhaseTxt.color = 0xFFFFFFFF;
			progressPhaseTxt.text = tr('online_phase_uploading', 'UPLOADING');
			progressSubTxt.text = titleLbl;
			progressBar.setAccentColor(OnlineUiKit.ACCENT_CYAN);
		}
		else
		{
			progressPhaseBg.color = (prog.transport == 'DROP') ? 0xFF0284C7 : 0xFF2A7CF8;
			progressPhaseTxt.color = 0xFFFFFFFF;
			progressPhaseTxt.text = tr('online_phase_downloading', 'DOWNLOADING');
			progressSubTxt.text = titleLbl;
			progressBar.setAccentColor(0xFF38D2FF);
		}

		progressPctTxt.text = '${prog.percent}%';
		progressBar.targetProgress = prog.percent / 100.0;

		var remFilesStr = '';
		if (prog.totalFiles > 0)
		{
			var remFiles = Std.int(Math.max(0, prog.totalFiles - prog.filesDone));
			remFilesStr = '  •  ' + ((remFiles == 1)
				? tr('online_file_remaining_one', '1 file left')
				: tr('online_files_remaining', '{1} files left', [remFiles]));
		}

		if (prog.speedBps > 512 && prog.totalBytes > 0)
		{
			var effDone:Float = (prog.sourceBytesDone > prog.bytesDone) ? prog.sourceBytesDone : prog.bytesDone;
			var remBytes = Math.max(0.0, prog.totalBytes - effDone);
			var etaStr:String = OnlineUiKit.formatEta(remBytes, prog.speedBps);
			var spdStr = OnlineModSync.formatBytes(prog.speedBps) + '/s';
			progressEtaTxt.text = spdStr + '  •  ' + tr('online_eta_remaining', 'Estimated time: {1}', [etaStr]) + remFilesStr;
		}
		else
		{
			progressEtaTxt.text = tr('online_eta_estimating', 'Estimating time remaining...') + remFilesStr;
		}
	}

	function detectSongHasShaders(r:Dynamic):Bool
	{
		if (r == null || r.isBaseSong || r.modFolder == null || StringTools.trim(Std.string(r.modFolder)).length == 0) return false;
		#if sys
		var safeMod = OnlineModSync.sanitizeModFolder(r.modFolder);
		if (safeMod.length == 0) return false;
		var roots:Array<String> = [
			OnlineModSync.getGuestTargetRoot(safeMod, true),
			mobile.StorageUtil.getModsDirectory() + safeMod
		];
		var slug = Paths.formatToSongPath(r.song != null ? r.song : '');
		for (root in roots)
		{
			if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
			var shDir = root + '/shaders';
			if (FileSystem.exists(shDir) && FileSystem.isDirectory(shDir))
			{
				try
				{
					for (f in FileSystem.readDirectory(shDir))
					{
						var lf = f.toLowerCase();
						if (lf.endsWith('.frag') || lf.endsWith('.vert')) return true;
					}
				}
				catch (_:Dynamic) {}
			}
			if (slug.length > 0)
			{
				var songDir = root + '/data/' + slug;
				if (FileSystem.exists(songDir) && FileSystem.isDirectory(songDir))
				{
					try
					{
						for (f in FileSystem.readDirectory(songDir))
						{
							var lf = f.toLowerCase();
							if (!lf.endsWith('.lua') && !lf.endsWith('.hx') && !lf.endsWith('.hxc')) continue;
							var txt = File.getContent(songDir + '/' + f);
							if (txt != null && (txt.indexOf('ShaderFilter') >= 0 || txt.indexOf('FlxRuntimeShader') >= 0 || txt.indexOf('initLuaShader') >= 0 || txt.indexOf('setSpriteShader') >= 0))
								return true;
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		return false;
	}

	function detectSongKeyCount(r:Dynamic):Int
	{
		if (r == null || r.song == null || StringTools.trim(Std.string(r.song)).length == 0) return 4;
		#if sys
		var slug = Paths.formatToSongPath(r.song);
		var diffSlug = Paths.formatToSongPath(r.diff != null ? Std.string(r.diff) : 'hard');
		var candidates:Array<String> = [];
		if (r.isBaseSong != true && r.modFolder != null && StringTools.trim(Std.string(r.modFolder)).length > 0)
		{
			var safeMod = OnlineModSync.sanitizeModFolder(r.modFolder);
			if (safeMod.length > 0)
			{
				for (root in [OnlineModSync.getGuestTargetRoot(safeMod, true), mobile.StorageUtil.getModsDirectory() + safeMod])
				{
					if (root == null || root.length == 0 || !FileSystem.exists(root)) continue;
					if (diffSlug.length > 0 && diffSlug != 'normal')
						candidates.push('$root/data/$slug/$slug-$diffSlug.json');
					candidates.push('$root/data/$slug/$slug.json');
					candidates.push('$root/songs/$slug/charts/$diffSlug.json');
				}
			}
		}
		else
		{
			if (diffSlug.length > 0 && diffSlug != 'normal')
				candidates.push(Paths.getSharedPath('data/$slug/$slug-$diffSlug.json'));
			candidates.push(Paths.getSharedPath('data/$slug/$slug.json'));
		}

		var keyRe = ~/"(mania|keyCount|keys|numKeys)"\s*:\s*(\d+)/;
		for (cp in candidates)
		{
			if (cp == null || !FileSystem.exists(cp) || FileSystem.isDirectory(cp)) continue;
			try
			{
				var raw = File.getContent(cp);
				if (raw == null || raw.length == 0) continue;
				var parsed:Dynamic = null;
				try { parsed = Json.parse(raw); } catch (_:Dynamic) {}
				if (parsed != null)
				{
					var sObj:Dynamic = (parsed.song != null && !Std.isOfType(parsed.song, String)) ? parsed.song : parsed;
					var kc:Int = backend.ManiaUtil.getKeyCount(cast sObj);
					// Check actual note lanes when raw "mania" is ambiguous (Shaggy 1/2/3 vs Psych 0-based 3=4K)
					var rawMania:Dynamic = Reflect.field(sObj, 'mania');
					if (rawMania != null && !Std.isOfType(sObj.keyCount, Int))
					{
						var mv:Null<Int> = Std.isOfType(rawMania, Int) ? cast rawMania : Std.parseInt(Std.string(rawMania));
						if (mv != null && mv >= 1 && mv <= 3)
						{
							// Default to standard 4K unless actual notes use lanes >= 4 (mustPress side)
							var maxLane:Int = -1;
							var secArr:Dynamic = Reflect.field(sObj, 'notes');
							if (secArr != null && Std.isOfType(secArr, Array))
							{
								for (sec in (cast secArr : Array<Dynamic>))
								{
									if (sec == null) continue;
									var sn:Dynamic = Reflect.field(sec, 'sectionNotes');
									if (sn == null || !Std.isOfType(sn, Array)) continue;
									for (n in (cast sn : Array<Dynamic>))
									{
										if (n == null || !Std.isOfType(n, Array)) continue;
										var na:Array<Dynamic> = cast n;
										if (na.length >= 2 && na[1] != null)
										{
											var d:Null<Int> = Std.isOfType(na[1], Int) ? cast na[1] : Std.parseInt(Std.string(na[1]));
											if (d != null && d > maxLane && d < 36) maxLane = d;
										}
									}
								}
							}
							if (maxLane >= 16) return 9;
							if (maxLane >= 12) return 7;
							if (maxLane >= 10) return 6;
							return 4;
						}
					}
					if (kc > 4 && kc <= 18) return kc;
					// Codename Engine strumLines check
					var slArr:Dynamic = Reflect.field(parsed, 'strumLines');
					if (slArr != null && Std.isOfType(slArr, Array))
					{
						var bestKc = 4;
						for (sl in (cast slArr : Array<Dynamic>))
						{
							var slKc:Dynamic = (sl != null) ? Reflect.field(sl, 'keyCount') : null;
							if (slKc != null)
							{
								var kv:Null<Int> = Std.isOfType(slKc, Int) ? cast slKc : Std.parseInt(Std.string(slKc));
								if (kv != null && kv > bestKc && kv <= 18) bestKc = kv;
							}
						}
						if (bestKc > 4) return bestKc;
					}
					return 4;
				}
				if (keyRe.match(raw))
				{
					var matchedField:String = keyRe.matched(1);
					var val:Int = Std.parseInt(keyRe.matched(2));
					if (matchedField != 'mania' && val > 4 && val <= 18) return val;
				}
				break;
			}
			catch (_:Dynamic) {}
		}
		#end
		return 4;
	}

	static function getKeycapGraphic(w:Int, h:Int, mode:Int):flixel.graphics.FlxGraphic
	{
		var dark:Bool = OnlineUiKit.isDarkMode;
		var key = '__uli_keycap_v2_${dark ? 1 : 0}_${w}x${h}_$mode';
		var cached = flixel.FlxG.bitmap.get(key);
		if (backend.Paths.isGraphicValid(cached))
			return cached;
		if (cached != null)
		{
			try { flixel.FlxG.bitmap.remove(cached); } catch (_:Dynamic) {}
		}

		// Sleek Miuix translucent glass shortcut pill (matches Concept A)
		var bmp = new openfl.display.BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var fillCol:Int = (mode == 2) ? 0xFFFFD84A : (dark ? 0xFFFFFF : 0x0F172A);
		var fillAlpha:Float = (mode == 2) ? 0.92 : (dark ? ((mode == 1) ? 0.24 : 0.14) : ((mode == 1) ? 0.14 : 0.08));
		var rimCol:Int = (mode == 2) ? 0xFFFFF4B8 : (dark ? 0xFFFFFF : 0x0F172A);
		var rimAlpha:Float = (mode == 2) ? 0.80 : (dark ? ((mode == 1) ? 0.48 : 0.28) : 0.22);

		g.beginFill(fillCol, fillAlpha);
		g.lineStyle(1.0, rimCol, rimAlpha);
		g.drawRoundRect(0.5, 0.5, w - 1.0, h - 1.0, h - 1.0, h - 1.0);
		g.endFill();

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	function measureKeycapWidth(label:String, txtRef:FlxText):Int
	{
		if (txtRef == null) return 24;
		var prevW:Float = txtRef.fieldWidth;
		txtRef.fieldWidth = 0;
		txtRef.autoSize = true;
		txtRef.text = label;
		txtRef.drawFrame(true);
		var sx:Float = (txtRef.scale != null && txtRef.scale.x > 0) ? txtRef.scale.x : 1.0;
		var tw:Float = (txtRef.textField != null && txtRef.textField.textWidth > 0)
			? (txtRef.textField.textWidth * sx)
			: (label.length * 6.5);
		txtRef.autoSize = false;
		txtRef.fieldWidth = prevW > 0 ? prevW : 64;
		return Std.int(Math.max(24, Math.min(72, Math.ceil(tw) + 12)));
	}

	function refreshChatHeaderKeycaps(chatHover:Bool, micHover:Bool, emoteHover:Bool = false)
	{
		var capH = 22;
		if (chatKeyCapBg != null && chatKeyBtnTxt != null)
		{
			var chatLbl:String = _rebindingChatKey ? '...' : ((controls != null) ? controls.getOnlineChatKeyLabel() : 'T');
			var chatMode:Int = _rebindingChatKey ? 2 : (chatHover ? 1 : 0);
			var sig = chatLbl + '|' + chatMode;
			if (sig != _lastChatCapSig)
			{
				_lastChatCapSig = sig;
				var cw:Int = measureKeycapWidth(chatLbl, chatKeyBtnTxt);
				var gfx = getKeycapGraphic(cw, capH, chatMode);
				if (gfx != null)
				{
					chatKeyCapBg.loadGraphic(gfx);
					chatKeyCapBg.setGraphicSize(cw, capH);
					chatKeyCapBg.updateHitbox();
				}
				chatKeyCapBg.setPosition(_chatKeyAnchorX, _chatHeaderY);
				var yNudge:Float = (chatMode == 2) ? 4.5 : ((chatMode == 1) ? 3.5 : 2.5);
				chatKeyBtnTxt.fieldWidth = cw;
				chatKeyBtnTxt.text = chatLbl;
				chatKeyBtnTxt.color = (chatMode == 2) ? 0xFF1A1103 : (chatMode == 1 ? 0xFFFFFFFF : 0xFFE4EAF8);
				chatKeyBtnTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.NONE;
				chatKeyBtnTxt.setPosition(_chatKeyAnchorX, _chatHeaderY + 3.5);
				_chatKeyHitX = _chatKeyAnchorX - 2;
				_chatKeyHitY = _chatHeaderY - 2;
				_chatKeyHitW = cw + 4;
				_chatKeyHitH = capH + 4;
			}
		}

		if (micKeyCapBg != null && micKeyBtnTxt != null)
		{
			var micLbl:String = _rebindingMicKey ? '...' : ((controls != null) ? controls.getOnlineMicKeyLabel() : 'M');
			var micMode:Int = _rebindingMicKey ? 2 : (micHover ? 1 : 0);
			var msig = micLbl + '|' + micMode;
			if (msig != _lastMicCapSig)
			{
				_lastMicCapSig = msig;
				var mw:Int = measureKeycapWidth(micLbl, micKeyBtnTxt);
				var mx:Float = _chatHeaderRightX - mw;
				var mgfx = getKeycapGraphic(mw, capH, micMode);
				if (mgfx != null)
				{
					micKeyCapBg.loadGraphic(mgfx);
					micKeyCapBg.setGraphicSize(mw, capH);
					micKeyCapBg.updateHitbox();
				}
				micKeyCapBg.setPosition(mx, _chatHeaderY);
				var myNudge:Float = (micMode == 2) ? 4.5 : ((micMode == 1) ? 3.5 : 2.5);
				micKeyBtnTxt.fieldWidth = mw;
				micKeyBtnTxt.text = micLbl;
				micKeyBtnTxt.color = (micMode == 2) ? 0xFF1A1103 : (micMode == 1 ? 0xFFFFFFFF : 0xFFE4EAF8);
				micKeyBtnTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.NONE;
				micKeyBtnTxt.setPosition(mx, _chatHeaderY + 3.5);

				var iconSpan:Float = 0;
				if (micKeyCapIcon != null)
				{
					iconSpan = 20;
					micKeyCapIcon.setPosition(mx - iconSpan + 1, _chatHeaderY + 3);
					micKeyCapIcon.alpha = (micMode > 0) ? 1.0 : 0.80;
					micKeyCapIcon.color = (micMode == 2) ? 0xFFFFD84A : 0xFFFFFFFF;
				}
				_micKeyHitX = mx - iconSpan - 2;
				_micKeyHitY = _chatHeaderY - 2;
				_micKeyHitW = mw + iconSpan + 4;
				_micKeyHitH = capH + 4;
			}
		}

		if (emoteKeyLblTxt != null && emoteKeyCapBg != null && emoteKeyBtnTxt != null)
		{
			var wheelActive:Bool = (emoteWheel != null && emoteWheel.isOpen);
			var emoteLbl:String = _rebindingEmoteKey ? '...' : ((controls != null) ? controls.getOnlineEmoteKeyLabel() : 'E');
			var emoteMode:Int = _rebindingEmoteKey ? 2 : ((emoteHover || wheelActive) ? 1 : 0);
			var availLeft:Float = (_chatKeyHitW > 0) ? (_chatKeyHitX + _chatKeyHitW + 6) : (_chatKeyAnchorX + 34);
			var availRight:Float = (_micKeyHitW > 0) ? (_micKeyHitX - 6) : (_chatHeaderRightX - 48);
			var esig = emoteLbl + '|' + emoteMode + '|' + Math.round(availLeft) + '|' + Math.round(availRight);
			if (esig != _lastEmoteCapSig)
			{
				_lastEmoteCapSig = esig;
				var ew:Int = measureKeycapWidth(emoteLbl, emoteKeyBtnTxt);
				emoteKeyLblTxt.drawFrame(true);
				var emLblSx:Float = (emoteKeyLblTxt.scale != null && emoteKeyLblTxt.scale.x > 0) ? emoteKeyLblTxt.scale.x : 1.0;
				var lblW = Math.max(32, Math.min(72, (emoteKeyLblTxt.textField != null ? emoteKeyLblTxt.textField.textWidth * emLblSx : 38.0) + 4));
				var gap:Float = 6;
				var showCap = true;
				#if mobile
				showCap = false;
				#end
				var totalW:Float = showCap ? (lblW + gap + ew) : lblW;
				var spanW = Math.max(0, availRight - availLeft);
				var startX:Float = availLeft + Math.max(0, (spanW - totalW) * 0.5);
				var fits = (spanW >= lblW + 4);
				emoteKeyLblTxt.visible = fits;
				emoteKeyLblTxt.fieldWidth = lblW + 2;
				emoteKeyLblTxt.setPosition(startX, _chatHeaderY + 3);
				emoteKeyLblTxt.color = (emoteMode == 2) ? 0xFFFFE57F : ((emoteMode == 1) ? 0xFFFFFFFF : (OnlineUiKit.isDarkMode ? 0xFFC8D0E0 : 0xFF334155));

				emoteKeyCapBg.visible = fits && showCap && (spanW >= totalW);
				emoteKeyBtnTxt.visible = emoteKeyCapBg.visible;
				if (emoteKeyCapBg.visible)
				{
					var ex:Float = startX + lblW + gap;
					var egfx = getKeycapGraphic(ew, capH, emoteMode);
					if (egfx != null)
					{
						emoteKeyCapBg.loadGraphic(egfx);
						emoteKeyCapBg.setGraphicSize(ew, capH);
						emoteKeyCapBg.updateHitbox();
					}
					emoteKeyCapBg.setPosition(ex, _chatHeaderY);
					var eyNudge:Float = (emoteMode == 2) ? 4.5 : ((emoteMode == 1) ? 3.5 : 2.5);
					emoteKeyBtnTxt.fieldWidth = ew;
					emoteKeyBtnTxt.text = emoteLbl;
					emoteKeyBtnTxt.color = (emoteMode == 2) ? 0xFF1A1103 : (emoteMode == 1 ? 0xFFFFFFFF : 0xFFE4EAF8);
					emoteKeyBtnTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.NONE;
					emoteKeyBtnTxt.setPosition(ex, _chatHeaderY + 3.5);
					_emoteBtnHitX = startX - 4;
					_emoteBtnHitY = _chatHeaderY - 2;
					_emoteBtnHitW = lblW + 6;
					_emoteBtnHitH = capH + 4;
					_emoteKeyHitX = ex - 2;
					_emoteKeyHitY = _chatHeaderY - 2;
					_emoteKeyHitW = ew + 4;
					_emoteKeyHitH = capH + 4;
				}
				else if (fits)
				{
					var btnX:Float = availLeft + Math.max(0, (spanW - lblW) * 0.5);
					emoteKeyLblTxt.setPosition(btnX, _chatHeaderY + 3);
					_emoteBtnHitX = btnX - 8;
					_emoteBtnHitY = _chatHeaderY - 4;
					_emoteBtnHitW = lblW + 16;
					_emoteBtnHitH = capH + 8;
					_emoteKeyHitW = 0;
					_emoteKeyHitH = 0;
				}
				else
				{
					_emoteBtnHitW = 0;
					_emoteKeyHitW = 0;
				}
			}
		}
	}

	function closePlayerContextMenu()
	{
		charCtxTargetId = null;
		charCtxItems = [];
		_charCtxVolDragging = false;
		charCtxVolFill = null;
		charCtxVolKnob = null;
		charCtxVolValTxt = null;
		charCtxVolIcon = null;
		if (charCtxGroup != null)
		{
			destroyAndClearGroup(charCtxGroup);
			charCtxGroup.visible = false;
			charCtxGroup.active = false;
		}
		hideHoverTooltip();
	}

	function refreshCharCtxVolumeVisuals()
	{
		if (charCtxTargetId == null) return;
		var muted:Bool = OnlineVoiceChat.isPeerMuted(charCtxTargetId);
		var pv:Float = muted ? 0.0 : OnlineVoiceChat.getPeerVolume(charCtxTargetId);
		var pct = Math.round(pv * 100.0);
		var t = Math.max(0.0, Math.min(1.0, pv / 2.0));
		var innerW = Math.max(2.0, _charCtxVolTrackW - 4.0);
		var fillCol:Int = (muted || pct == 0) ? 0xFFFF5263 : (pct > 100 ? 0xFFFFD242 : 0xFF34D8FF);

		if (charCtxVolFill != null)
		{
			var fw:Float = innerW * t;
			charCtxVolFill.visible = (fw > 0.5);
			charCtxVolFill.scale.x = Math.max(1.0, fw);
			charCtxVolFill.color = fillCol;
		}
		if (charCtxVolKnob != null)
		{
			var kx = _charCtxVolTrackX + 2.0 + innerW * t - charCtxVolKnob.width * 0.5;
			var ky = _charCtxVolTrackY + (_charCtxVolTrackH - charCtxVolKnob.height) * 0.5;
			charCtxVolKnob.setPosition(kx, ky);
		}
		if (charCtxVolValTxt != null)
		{
			charCtxVolValTxt.text = muted ? 'MUTE' : (pct + '%');
			charCtxVolValTxt.color = (muted || pct == 0) ? OnlineUiKit.ACCENT_RED_TXT : (pct > 100 ? 0xFFFFD84D : (pct < 100 ? OnlineUiKit.ACCENT_CYAN : 0xFFFFFFFF));
		}
		if (charCtxVolIcon != null)
		{
			charCtxVolIcon.color = (muted || pct == 0) ? 0xFFFF6B7A : 0xFFFFFFFF;
			charCtxVolIcon.alpha = (muted || pct == 0) ? 0.72 : 0.95;
		}
	}

	function applyCharCtxVolumeFromScreenX(screenX:Float)
	{
		if (charCtxTargetId == null || _charCtxVolTrackW <= 4.0) return;
		var innerW = _charCtxVolTrackW - 4.0;
		var t = Math.max(0.0, Math.min(1.0, (screenX - (_charCtxVolTrackX + 2.0)) / innerW));
		var vol = Math.round(t * 200.0) / 100.0;
		if (Math.abs(vol - 1.0) <= 0.03) vol = 1.0; // gentle detent at 100%
		var wasMuted:Bool = OnlineVoiceChat.isPeerMuted(charCtxTargetId);
		OnlineVoiceChat.setPeerVolume(charCtxTargetId, vol);
		if (wasMuted && vol > 0.001)
		{
			if (settingsChoiceAddPlayerBtn != null)
			{
				var on2p:Bool = online.LocalCoopManager.enabled;
				settingsChoiceAddPlayerBtn.setText(on2p
					? tr('online_add_player_active_btn', 'Local 2P: ON (Edit)')
					: tr('online_add_player_btn', '+ Add Player'));
				if (on2p)
					OnlineUiKit.styleModernButton(settingsChoiceAddPlayerBtn, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, 12);
				else
					OnlineUiKit.styleMiuixSecondary(settingsChoiceAddPlayerBtn, 12);
			}
			refreshMuteAllButtons();
			openPlayerContextMenuForId(charCtxTargetId, _charCtxLastAnchorX, _charCtxLastAnchorY, true);
			_charCtxVolDragging = true;
			return;
		}
		refreshCharCtxVolumeVisuals();
	}

	function hideHoverTooltip()
	{
		_lastCtxTipText = '';
		if (charCtxTipBg != null) charCtxTipBg.visible = false;
		if (charCtxTipTxt != null) charCtxTipTxt.visible = false;
	}

	function showHoverTooltip(text:String, anchorCenterX:Float, anchorTopY:Float)
	{
		if (charCtxTipBg == null || charCtxTipTxt == null || text == null || text.length == 0)
		{
			hideHoverTooltip();
			return;
		}
		if (_lastCtxTipText != text)
		{
			_lastCtxTipText = text;
			charCtxTipTxt.color = OnlineUiKit.isDarkMode ? 0xFFFFFFFF : OnlineUiKit.TXT_PRIMARY;
			charCtxTipTxt.borderStyle = OnlineUiKit.isDarkMode ? flixel.text.FlxText.FlxTextBorderStyle.OUTLINE : flixel.text.FlxText.FlxTextBorderStyle.NONE;
			charCtxTipTxt.wordWrap = false;
			charCtxTipTxt.autoSize = true;
			charCtxTipTxt.text = text;
			charCtxTipTxt.drawFrame(true);
			var realW:Float = (charCtxTipTxt.textField != null && charCtxTipTxt.textField.textWidth > 0)
				? charCtxTipTxt.textField.textWidth
				: charCtxTipTxt.width;
			var tipW = Std.int(Math.max(84, Math.ceil(realW) + 28));
			charCtxTipBg.loadGraphic(OnlineUiKit.getPanelGraphic(tipW, 26,
				OnlineUiKit.isDarkMode ? 0xF5080C18 : 0xFAFFFFFF, 9,
				OnlineUiKit.isDarkMode ? OnlineUiKit.ACCENT_CYAN : OnlineUiKit.ACCENT_BLUE, 1.5, false));
			charCtxTipBg.setGraphicSize(tipW, 26);
			charCtxTipBg.updateHitbox();
		}
		var boxW:Float = charCtxTipBg.width;
		var tx = Math.max(8, Math.min(FlxG.width - boxW - 8, anchorCenterX - boxW * 0.5));
		var ty = Math.max(8, anchorTopY - 32);
		charCtxTipBg.setPosition(tx, ty);
		charCtxTipTxt.setPosition(Math.round(tx + (boxW - charCtxTipTxt.width) * 0.5), Math.round(ty + (26 - charCtxTipTxt.height) * 0.5));
		charCtxTipBg.visible = true;
		charCtxTipTxt.visible = true;
	}

	function openPlayerContextMenu(actor:LobbyStageActor)
	{
		if (actor == null || actor.playerId == null) return;
		var anchorX:Float = (actor.plateBg != null) ? (actor.plateBg.x + actor.plateBg.width * 0.5) : (FlxG.width * 0.5);
		var anchorY:Float = (actor.plateBg != null) ? (actor.plateBg.y + 30) : 220;
		openPlayerContextMenuForId(actor.playerId, anchorX, anchorY, false);
	}

	function openPlayerContextMenuForId(playerId:String, anchorX:Float, anchorY:Float, forceReopen:Bool = false)
	{
		if (playerId == online.LocalCoopManager.LOCAL_P2_ID)
		{
			FlxG.sound.play(Paths.sound('confirmMenu', false), 0.5);
			openLocalCoopModal();
			return;
		}
		if (playerId == null || playerId == OnlineManager.myId) return;
		var r = OnlineManager.room;
		if (r == null || r.members == null) return;
		var targetPlayer:OnlinePlayer = null;
		for (m in r.members)
		{
			if (m != null && m.id == playerId)
			{
				targetPlayer = m;
				break;
			}
		}
		if (targetPlayer == null) return;

		if (!forceReopen && charCtxTargetId == targetPlayer.id && charCtxGroup != null && charCtxGroup.visible)
		{
			closePlayerContextMenu();
			return;
		}

		setSettingsDrawerOpen(false);
		setSettingsChoiceOpen(false);
		setEmojiPickerOpen(false);
		closePlayerContextMenu();

		charCtxTargetId = targetPlayer.id;
		_charCtxLastAnchorX = anchorX;
		_charCtxLastAnchorY = anchorY;
		var isHost:Bool = OnlineManager.isHost();
		var isDj:Bool = (r.songSelectorId != null && r.songSelectorId == targetPlayer.id);
		var dispName:String = OnlineManager.formatMemberDisplay(targetPlayer);
		var rawName:String = targetPlayer.name != null ? targetPlayer.name : '';
		var alreadyFriend:Bool = OnlineManager.isUserFriend(rawName);

		var actions:Array<{icon:String, tip:String, bg:Int, hover:Int, sh:Int, onClick:Void->Void}> = [];

		// mute / unmute individual player voice chat
		var peerMutedNow:Bool = OnlineVoiceChat.isPeerMuted(targetPlayer.id);
		actions.push({
			icon: peerMutedNow ? 'mic' : 'mic_muted',
			tip: peerMutedNow ? tr('online_ctx_unmute_voice', 'Unmute Voice') : tr('online_ctx_mute_voice', 'Mute Voice'),
			bg: peerMutedNow ? 0xFF19382E : 0xFF33202A,
			hover: peerMutedNow ? 0xFF214E3F : 0xFF472B3A,
			sh: peerMutedNow ? 0xFF0D2B1E : 0xFF260E15,
			onClick: function()
			{
				var pid:String = targetPlayer.id;
				var nowMuted:Bool = OnlineVoiceChat.togglePeerMuted(pid);
				if (!nowMuted && OnlineVoiceChat.getPeerVolume(pid) <= 0.001)
					OnlineVoiceChat.setPeerVolume(pid, 1.0);
				if (settingsChoiceAddPlayerBtn != null)
			{
				var on2p:Bool = online.LocalCoopManager.enabled;
				settingsChoiceAddPlayerBtn.setText(on2p
					? tr('online_add_player_active_btn', 'Local 2P: ON (Edit)')
					: tr('online_add_player_btn', '+ Add Player'));
				if (on2p)
					OnlineUiKit.styleModernButton(settingsChoiceAddPlayerBtn, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, 12);
				else
					OnlineUiKit.styleMiuixSecondary(settingsChoiceAddPlayerBtn, 12);
			}
			refreshMuteAllButtons();
				FlxG.sound.play(Paths.sound(nowMuted ? 'cancelMenu' : 'confirmMenu', false), 0.55);
				openPlayerContextMenuForId(pid, _charCtxLastAnchorX, _charCtxLastAnchorY, true);
				showNotice(
					nowMuted
						? tr('online_voice_peer_muted_fmt', 'Muted {1}.', [dispName])
						: tr('online_voice_peer_unmuted_fmt', 'Unmuted {1}.', [dispName]),
					nowMuted ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT
				);
			}
		});

		// 0b. hide / show custom skin for this specific player (instant UGC safety toggle)
		var skinHiddenNow:Bool = OnlineManager.isPlayerSkinHidden(targetPlayer.id);
		actions.push({
			icon: skinHiddenNow ? 'show_skin' : 'hide_skin',
			tip: skinHiddenNow ? tr('online_ctx_show_skin', 'Show Skin') : tr('online_ctx_hide_skin', 'Hide Skin'),
			bg: skinHiddenNow ? 0xFF332B19 : 0xFF1F2739,
			hover: skinHiddenNow ? 0xFF483C21 : 0xFF2B3650,
			sh: skinHiddenNow ? 0xFF1F1808 : 0xFF0E1220,
			onClick: function()
			{
				var pid:String = targetPlayer.id;
				var nowHidden:Bool = OnlineManager.togglePlayerSkinHidden(pid);
				FlxG.sound.play(Paths.sound(nowHidden ? 'cancelMenu' : 'confirmMenu', false), 0.55);
				_stageRosterSig = '';
				rebuildLobbyStageChars();
				refreshUI();
				openPlayerContextMenuForId(pid, _charCtxLastAnchorX, _charCtxLastAnchorY, true);
				showNotice(
					nowHidden
						? tr('online_skin_peer_hidden_fmt', 'Hidden custom skin for {1}.', [dispName])
						: tr('online_skin_peer_shown_fmt', 'Showing custom skin for {1}.', [dispName]),
					nowHidden ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT
				);
			}
		});

		// 0c. mute / unmute skin sounds for this specific player
		var skinSfxMutedNow:Bool = OnlineManager.isPlayerSkinSoundMuted(targetPlayer.id);
		actions.push({
			icon: skinSfxMutedNow ? 'sfx_on' : 'sfx_off',
			tip: skinSfxMutedNow ? tr('online_ctx_unmute_skin_sfx', 'Unmute Skin SFX') : tr('online_ctx_mute_skin_sfx', 'Mute Skin SFX'),
			bg: skinSfxMutedNow ? 0xFF332B19 : 0xFF1F2739,
			hover: skinSfxMutedNow ? 0xFF483C21 : 0xFF2B3650,
			sh: skinSfxMutedNow ? 0xFF1F1808 : 0xFF0E1220,
			onClick: function()
			{
				var pid:String = targetPlayer.id;
				var nowMuted:Bool = OnlineManager.togglePlayerSkinSoundMuted(pid);
				FlxG.sound.play(Paths.sound(nowMuted ? 'cancelMenu' : 'confirmMenu', false), 0.55);
				openPlayerContextMenuForId(pid, _charCtxLastAnchorX, _charCtxLastAnchorY, true);
				showNotice(
					nowMuted
						? tr('online_skin_sfx_muted_fmt', 'Muted skin sounds for {1}.', [dispName])
						: tr('online_skin_sfx_unmuted_fmt', 'Unmuted skin sounds for {1}.', [dispName]),
					nowMuted ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_GREEN_TXT
				);
			}
		});

		if (alreadyFriend)
		{
			actions.push({
				icon: 'remove_friend',
				tip: tr('online_ctx_remove_friend', 'Remove Friend'),
				bg: 0xFF272133, hover: 0xFF392F4B, sh: 0xFF15101D,
				onClick: function()
				{
					closePlayerContextMenu();
					if (OnlineManager.isLanMode || !OnlineManager.isLoggedIn())
					{
						showNotice(tr('online_friends_global_only', 'Friends require Global Online login.'), OnlineUiKit.ACCENT_AMBER_TXT);
						return;
					}
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
					OnlineManager.removeFriend(rawName);
					OnlineManager.requestFriendsList();
					showNotice(tr('online_friend_removed_fmt', 'Removed {1} from friends.', [dispName]), OnlineUiKit.ACCENT_AMBER_TXT);
				}
			});
		}
		else
		{
			actions.push({
				icon: 'add_friend',
				tip: tr('online_ctx_add_friend', 'Add Friend'),
				bg: 0xFF1B2B44, hover: 0xFF263E62, sh: 0xFF0E1A2E,
				onClick: function()
				{
					closePlayerContextMenu();
					if (OnlineManager.isLanMode || !OnlineManager.isLoggedIn())
					{
						showNotice(tr('online_friends_global_only', 'Friends require Global Online login.'), OnlineUiKit.ACCENT_AMBER_TXT);
						return;
					}
					if (targetPlayer.isAccount != true)
					{
						showNotice(tr('online_guest_no_friend', 'Guest players cannot be added as friends.'), OnlineUiKit.ACCENT_AMBER_TXT);
						return;
					}
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
					OnlineManager.sendFriendRequest(rawName);
					showNotice(tr('online_friend_sent_fmt', 'Friend request sent to {1}!', [dispName]), OnlineUiKit.ACCENT_GREEN_TXT);
				}
			});
		}

		// host / admin-only actions: pass DJ, kick, ban
		if (isHost && !targetPlayer.isHost)
		{
			actions.push({
				icon: 'pass_dj',
				tip: isDj ? tr('online_ctx_reclaim_dj', 'Reclaim Song Picker') : tr('online_ctx_pass_dj', 'Pass Song Picker'),
				bg: isDj ? 0xFF19382E : 0xFF1E293D, hover: isDj ? 0xFF214E3F : 0xFF2B3B58, sh: 0xFF0F1626,
				onClick: function()
				{
					closePlayerContextMenu();
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
					OnlineManager.setSongSelector(isDj ? '' : targetPlayer.id);
				}
			});
			actions.push({
				icon: 'kick',
				tip: tr('online_ctx_kick', 'Kick Player'),
				bg: 0xFF332619, hover: 0xFF4A3621, sh: 0xFF26160A,
				onClick: function()
				{
					closePlayerContextMenu();
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
					OnlineManager.kickPlayer(targetPlayer.id);
					showNotice(tr('online_kicked_fmt', 'Kicked {1} from the room.', [dispName]), OnlineUiKit.ACCENT_AMBER_TXT);
				}
			});
			actions.push({
				icon: 'ban',
				tip: tr('online_ctx_ban', 'Ban from Room'),
				bg: 0xFF3A1E24, hover: 0xFF522832, sh: 0xFF2B0B10,
				onClick: function()
				{
					closePlayerContextMenu();
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.65);
					OnlineManager.banPlayer(targetPlayer.id);
					showNotice(tr('online_banned_fmt', 'Banned {1} from this room.', [dispName]), OnlineUiKit.ACCENT_RED_TXT);
				}
			});
		}

		// report player
		actions.push({
			icon: 'report',
			tip: tr('online_ctx_report', 'Report Player'),
			bg: 0xFF332B19, hover: 0xFF483C21, sh: 0xFF1F1808,
			onClick: function()
			{
				closePlayerContextMenu();
				if (OnlineManager.isLanMode)
				{
					showNotice(tr('online_report_global_only', 'Reports are only available in Global Online.'), OnlineUiKit.ACCENT_AMBER_TXT);
					return;
				}
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				persistentUpdate = false;
				var reportedSkin:String = (targetPlayer.skin != null) ? targetPlayer.skin.trim() : '';
				openSubState(new online.substates.OnlineReportSubState('user', dispName, null, targetPlayer.id, reportedSkin));
			}
		});

		var btnSize = 44;
		var gap = 8;
		var padX = 14;
		var btnsTotalW:Int = actions.length * btnSize + (actions.length - 1) * gap;
		var panelW = Std.int(Math.max(220, padX * 2 + btnsTotalW));
		var panelH = 112;

		charCtxPanelX = Math.max(16, Math.min(FlxG.width - panelW - 16, anchorX - panelW * 0.5));
		charCtxPanelY = Math.max(76, Math.min(_dockY - panelH - 12, anchorY));
		charCtxPanelW = panelW;
		charCtxPanelH = panelH;

		charCtxGroup.add(OnlineUiKit.makeGlassPanel(charCtxPanelX, charCtxPanelY, panelW, panelH, roomSurfaceCol(), 16, OnlineUiKit.BORDER_STRONG, 1.0, false, camUI));
		var hdrTxt = MiuixUI.makeText(charCtxPanelX + 12, charCtxPanelY + 7, panelW - 24, dispName, 11, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI);
		charCtxGroup.add(hdrTxt);

		var curX:Float = charCtxPanelX + Math.round((panelW - btnsTotalW) * 0.5);
		var btnY:Float = charCtxPanelY + 26;
		for (act in actions)
		{
			var cb = act.onClick;
			var btn = OnlineUiKit.styleModernButton(new MiuixButton(curX, btnY, btnSize, btnSize, '', function() {
				_ctxActionConsumedClick = true;
				if (cb != null) cb();
			}, act.bg, act.hover, 0xFFFFFFFF, 12, 10, camUI),
				act.bg, act.hover, OnlineUiKit.BORDER_SUBTLE, 0xFFFFFFFF, 12);
			charCtxGroup.add(btn);

			var ic = loadOnlineIconSprite(act.icon, 24);
			if (ic != null)
			{
				ic.setPosition(curX + 10, btnY + 10);
				charCtxGroup.add(ic);
			}
			charCtxItems.push({btn: btn, icon: ic, tip: act.tip, cx: curX + btnSize * 0.5, cy: btnY});
			curX += btnSize + gap;
		}

		// per-player voice chat volume slider (0%.. 200%, center notch)
		var divY:Float = btnY + btnSize + 8;
		charCtxGroup.add(OnlineUiKit.makeDivider(charCtxPanelX + 12, divY, panelW - 24, OnlineUiKit.BORDER_SUBTLE, camUI));

		var volRowY:Float = divY + 10;
		charCtxVolIcon = loadOnlineIconSprite(peerMutedNow ? 'mic_muted' : 'mic', 14);
		if (charCtxVolIcon != null)
		{
			charCtxVolIcon.setPosition(charCtxPanelX + 12, volRowY - 1);
			charCtxVolIcon.scrollFactor.set();
			charCtxVolIcon.cameras = [camUI];
			charCtxGroup.add(charCtxVolIcon);
		}

		_charCtxVolTrackX = charCtxPanelX + 31;
		_charCtxVolTrackY = volRowY;
		_charCtxVolTrackH = 12;
		_charCtxVolTrackW = Math.max(84, panelW - 31 - 52);

		var volTrack = OnlineUiKit.makeGlassPanel(_charCtxVolTrackX, _charCtxVolTrackY, Std.int(_charCtxVolTrackW), Std.int(_charCtxVolTrackH), roomInsetCol(), 6, roomBorderCol(), 1.0, false, camUI);
		charCtxGroup.add(volTrack);

		var midTick = new FlxSprite(Math.round(_charCtxVolTrackX + _charCtxVolTrackW * 0.5), _charCtxVolTrackY + 2).makeGraphic(1, 8, OnlineUiKit.isDarkMode ? 0x55FFFFFF : 0x44000000);
		midTick.scrollFactor.set();
		midTick.cameras = [camUI];
		charCtxGroup.add(midTick);

		charCtxVolFill = new FlxSprite(_charCtxVolTrackX + 2, _charCtxVolTrackY + 2).makeGraphic(1, 8, OnlineUiKit.isDarkMode ? 0xFFFFFFFF : OnlineUiKit.ACCENT_BLUE);
		charCtxVolFill.origin.set(0, 0);
		charCtxVolFill.scrollFactor.set();
		charCtxVolFill.cameras = [camUI];
		charCtxGroup.add(charCtxVolFill);

		charCtxVolKnob = OnlineUiKit.makeGlassPanel(0, 0, 14, 16, OnlineUiKit.isDarkMode ? 0xFFF4F7FF : 0xFFFFFFFF, 7, OnlineUiKit.BORDER_STRONG, 1.0, false, camUI);
		charCtxGroup.add(charCtxVolKnob);

		charCtxVolValTxt = MiuixUI.makeText(charCtxPanelX + panelW - 48, volRowY - 1, 38, '100%', 10, OnlineUiKit.TXT_PRIMARY, true, RIGHT, camUI);
		charCtxGroup.add(charCtxVolValTxt);
		refreshCharCtxVolumeVisuals();

		charCtxGroup.visible = true;
		charCtxGroup.active = true;
		if (!forceReopen)
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
	}

	function updateHoverTooltips()
	{
		if (subState != null)
		{
			hideHoverTooltip();
			return;
		}
		var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
		if (charCtxGroup != null && charCtxGroup.visible)
		{
			for (it in charCtxItems)
			{
				if (it.btn != null && mp.x >= it.btn.x && mp.x <= it.btn.x + it.btn.width && mp.y >= it.btn.y && mp.y <= it.btn.y + it.btn.height)
				{
					showHoverTooltip(it.tip, it.cx, it.cy);
					return;
				}
			}
		}
		if (rosterEdgeTabBg != null && mp.x >= rosterEdgeTabBg.x && mp.x <= rosterEdgeTabBg.x + rosterEdgeTabBg.width && mp.y >= rosterEdgeTabBg.y && mp.y <= rosterEdgeTabBg.y + rosterEdgeTabBg.height)
		{
			showHoverTooltip(_rosterOpen ? tr('online_close_players_tip', 'Hide Players') : tr('online_open_players_tip', 'Players'), rosterEdgeTabBg.x + rosterEdgeTabBg.width * 0.5, rosterEdgeTabBg.y);
			return;
		}
		if (chatKeyCapBg != null && _chatKeyHovered && !_rebindingChatKey)
		{
			showHoverTooltip(tr('online_ctx_rebind_chat', 'Change Chat Key'), _chatKeyHitX + _chatKeyHitW * 0.5, _chatKeyHitY);
			return;
		}
		if (micKeyCapBg != null && _micKeyHovered && !_rebindingMicKey)
		{
			showHoverTooltip(tr('online_ctx_rebind_mic', 'Change Mic Key'), _micKeyHitX + _micKeyHitW * 0.5, _micKeyHitY);
			return;
		}
		if (vinylDiscSpr != null && idleControlsGroup != null && idleControlsGroup.visible && _vinylHovered)
		{
			var vTip:String = _previewMutedByUser
				? tr('online_vinyl_resume_tip', 'Click to play Instrumental')
				: tr('online_vinyl_pause_tip', 'Click to pause Instrumental');
			showHoverTooltip(vTip, vinylDiscSpr.x + vinylDiscSpr.width * 0.5, vinylDiscSpr.y);
			return;
		}
		hideHoverTooltip();
	}

	static function wrapPlainLines(text:String, maxCols:Int):Array<String>
	{
		var out:Array<String> = [];
		if (text == null || text.length == 0) return out;
		var lim = Std.int(Math.max(12, maxCols));
		var words:Array<String> = text.split(' ');
		var cur = '';
		for (w in words)
		{
			if (w.length == 0) continue;
			if (w.length > lim)
			{
				if (cur.length > 0)
				{
					out.push(cur);
					cur = '';
				}
				var pos = 0;
				while (pos < w.length)
				{
					var take = Std.int(Math.min(lim, w.length - pos));
					var piece = w.substr(pos, take);
					pos += take;
					if (pos < w.length) out.push(piece);
					else cur = piece;
				}
				continue;
			}
			if (cur.length == 0)
				cur = w;
			else if (cur.length + 1 + w.length <= lim)
				cur += ' ' + w;
			else
			{
				out.push(cur);
				cur = w;
			}
		}
		if (cur.length > 0) out.push(cur);
		return out;
	}

	function rebuildSongMetaChips(chips:Array<{label:String, col:Int}>)
	{
		if (songMetaChipsGroup == null || songMetaTxt == null) return;
		var sigParts:Array<String> = [for (c in chips) c.label + ':' + c.col];
		var sig = sigParts.join('|');
		if (sig == _lastMetaChipsSig) return;
		_lastMetaChipsSig = sig;
		destroyAndClearGroup(songMetaChipsGroup);

		var cx:Float = songMetaTxt.x;
		var cy:Float = songMetaTxt.y;
		var maxRight:Float = cx + 668;
		var sepCol:Int = OnlineUiKit.isDarkMode ? 0xB4788091 : 0x9964748B;
		var idx = 0;
		for (c in chips)
		{
			if (c.label == null || c.label.length == 0) continue;
			if (idx > 0)
			{
				var sep = MiuixUI.makeText(cx, cy, 0, '  ·  ', 12, sepCol, false, LEFT, camUI);
				sep.wordWrap = false;
				sep.autoSize = true;
				sep.drawFrame(true);
				var ssx:Float = (sep.scale != null && sep.scale.x > 0) ? sep.scale.x : 1.0;
				var sw:Float = (sep.textField != null && sep.textField.textWidth > 0) ? (sep.textField.textWidth * ssx) : 14.0;
				if (cx + sw > maxRight) { sep.destroy(); break; }
				songMetaChipsGroup.add(sep);
				cx += sw;
			}
			var t = MiuixUI.makeText(cx, cy, 0, c.label, 12, c.col, false, LEFT, camUI);
			t.wordWrap = false;
			t.autoSize = true;
			t.drawFrame(true);
			var sx:Float = (t.scale != null && t.scale.x > 0) ? t.scale.x : 1.0;
			var tw:Float = (t.textField != null && t.textField.textWidth > 0) ? (t.textField.textWidth * sx) : (c.label.length * 6.4);
			if (cx + tw > maxRight) { t.destroy(); break; }
			songMetaChipsGroup.add(t);
			cx += tw;
			idx++;
		}
	}

	function refreshChat()
	{
		if (chatFeedTxt == null) return;
		if (chatEmojiGroup != null) destroyAndClearGroup(chatEmojiGroup);
		if (chatBubblesGroup != null)
		{
			destroyAndClearGroup(chatBubblesGroup);
			var log = OnlineManager.chatLog;
			var totalMsgs:Int = log != null ? log.length : 0;
			if (_chatScrollOffset < 0) _chatScrollOffset = 0;
			var maxScrollMsgs = Std.int(Math.max(0, totalMsgs - 1));
			if (_chatScrollOffset > maxScrollMsgs) _chatScrollOffset = maxScrollMsgs;
			var endIdx:Int = totalMsgs - _chatScrollOffset;
			var cursorY:Float = _chatBoxY + _chatBoxH - 4;
			var minY:Float = _chatBoxY;
			var maxBubW:Int = Std.int(Math.max(120, Math.floor(_chatBoxW * 0.78)));

			var i = endIdx - 1;
			while (i >= 0 && cursorY > minY + 12)
			{
				var e = log[i--];
				if (e == null) continue;
				var maskedTxt:String = OnlineManager.maskSensitiveChatText(e.text);
				var displayTxt:String = OnlineEmojiUtil.formatPlainTextLine(maskedTxt);
				if (displayTxt == null || displayTxt.trim().length == 0) continue;

				if (e.system)
				{
					var lowSys = displayTxt.toLowerCase();
					var sysCol:Int = (lowSys.indexOf('ready') >= 0 || lowSys.indexOf('listo') >= 0) ? 0xD086C49E : (OnlineUiKit.isDarkMode ? 0xAA94A3B8 : 0xFF64748B);
					var sysTxt = MiuixUI.makeText(_chatBoxX + 2, 0, _chatBoxW - 4, displayTxt, 11, sysCol, false, LEFT, camUI);
					sysTxt.wordWrap = true;
					sysTxt.drawFrame(true);
					var sh:Float = (sysTxt.textField != null && sysTxt.textField.textHeight > 0)
						? Math.max(15.0, sysTxt.textField.textHeight * ((sysTxt.scale != null && sysTxt.scale.y > 0) ? sysTxt.scale.y : 1.0))
						: 15.0;
					if (cursorY - sh < minY) { sysTxt.destroy(); break; }
					sysTxt.y = cursorY - sh;
					chatBubblesGroup.add(sysTxt);
					cursorY -= sh + 5;
					continue;
				}

				var isSelf:Bool = (e.from != null && OnlineManager.myId != null && e.from == OnlineManager.myId);
				var senderDisp:String = OnlineManager.resolveDisplayName(e.from, e.name, e.isAccount, e.displayName);
				var sameAsPrev:Bool = false;
				if (!isSelf && i >= 0 && log[i] != null && !log[i].system)
				{
					var pe = log[i];
					sameAsPrev = (pe.from != null && e.from != null && pe.from == e.from);
				}
				var showSender:Bool = !isSelf && !sameAsPrev && senderDisp != null && senderDisp.length > 0;

				// Detect single-emoji messages and inline :emoji: codes (renders real emoji bitmaps!)
				var trimmedCode:String = displayTxt.trim().toLowerCase();
				var singleEm:OnlineEmojiUtil.ChatEmojiDef = null;
				for (em in OnlineEmojiUtil.EMOJIS)
				{
					if (trimmedCode == em.code) { singleEm = em; break; }
				}
				if (singleEm != null)
				{
					var emSz = 18;
					var emGfx = OnlineEmojiUtil.getEmojiGraphic(singleEm.id, emSz);
					if (emGfx != null)
					{
						var rowH = 20;
						if (cursorY - rowH < minY) break;
						var by:Float = cursorY - rowH;
						var emOffX:Float = _chatBoxX + 2;
						if (senderDisp != null && senderDisp.length > 0)
						{
							var nmCol:Int = (e.color != null && e.color.trim().length > 0)
								? (FlxColor.fromString(e.color.trim()) != null ? FlxColor.fromString(e.color.trim()) : 0xFF68BAF6)
								: 0xFF68BAF6;
							var nmTxt = MiuixUI.makeText(emOffX, by + 2, 0, senderDisp, 11, nmCol, true, LEFT, camUI);
							nmTxt.wordWrap = false;
							nmTxt.autoSize = true;
							nmTxt.drawFrame(true);
							var nsx:Float = (nmTxt.scale != null && nmTxt.scale.x > 0) ? nmTxt.scale.x : 1.0;
							var nw:Float = (nmTxt.textField != null && nmTxt.textField.textWidth > 0) ? (nmTxt.textField.textWidth * nsx) : (senderDisp.length * 6.5);
							chatBubblesGroup.add(nmTxt);
							emOffX += nw + 8;
						}
						var emSpr = new FlxSprite(emOffX, by + 1, emGfx);
						emSpr.antialiasing = true;
						emSpr.scrollFactor.set();
						emSpr.cameras = [camUI];
						chatBubblesGroup.add(emSpr);
						cursorY = by - 5;
						continue;
					}
				}

				// Replace inline :emoji: codes with spaces and overlay crisp emoji sprites inside the bubble
				var inlineEms:Array<{before:String, id:String}> = [];
				var outMsg = '';
				var scanP = 0;
				while (scanP < displayTxt.length)
				{
					var matchedEm:OnlineEmojiUtil.ChatEmojiDef = null;
					if (displayTxt.charAt(scanP) == ':')
					{
						for (em in OnlineEmojiUtil.EMOJIS)
						{
							if (displayTxt.substr(scanP, em.code.length).toLowerCase() == em.code)
							{
								matchedEm = em;
								break;
							}
						}
					}
					if (matchedEm != null)
					{
						inlineEms.push({before: outMsg, id: matchedEm.id});
						outMsg += '     ';
						scanP += matchedEm.code.length;
					}
					else
					{
						outMsg += displayTxt.charAt(scanP);
						scanP++;
					}
				}

				var nmTxt:FlxText = null;
				var msgStartX:Float = _chatBoxX + 2;
				if (senderDisp != null && senderDisp.length > 0)
				{
					var nmCol:Int = (e.color != null && e.color.trim().length > 0)
						? (FlxColor.fromString(e.color.trim()) != null ? FlxColor.fromString(e.color.trim()) : 0xFF68BAF6)
						: (isSelf ? 0xFF8CC5FF : 0xFF68BAF6);
					nmTxt = MiuixUI.makeText(msgStartX, 0, 0, senderDisp, 11, nmCol, true, LEFT, camUI);
					nmTxt.wordWrap = false;
					nmTxt.autoSize = true;
					nmTxt.drawFrame(true);
					var nsx:Float = (nmTxt.scale != null && nmTxt.scale.x > 0) ? nmTxt.scale.x : 1.0;
					var nw:Float = (nmTxt.textField != null && nmTxt.textField.textWidth > 0) ? (nmTxt.textField.textWidth * nsx) : (senderDisp.length * 6.5);
					msgStartX += nw + 8;
				}
				var availMsgW:Float = Math.max(80.0, (_chatBoxX + _chatBoxW - 4) - msgStartX);
				var msgTxt = MiuixUI.makeText(0, 0, availMsgW, outMsg, 11, OnlineUiKit.isDarkMode ? 0xFFE6EBF4 : 0xFF1E293B, false, LEFT, camUI);
				msgTxt.wordWrap = true;
				msgTxt.drawFrame(true);
				var mSx:Float = (msgTxt.scale != null && msgTxt.scale.x > 0) ? msgTxt.scale.x : 1.0;
				var mSy:Float = (msgTxt.scale != null && msgTxt.scale.y > 0) ? msgTxt.scale.y : 1.0;
				var mTh:Float = (msgTxt.textField != null && msgTxt.textField.textHeight > 0) ? (msgTxt.textField.textHeight * mSy) : 15.0;
				var bh:Float = Math.max(16.0, Math.ceil(mTh));
				if (cursorY - bh < minY) { msgTxt.destroy(); if (nmTxt != null) nmTxt.destroy(); break; }

				var by:Float = cursorY - bh;
				if (nmTxt != null)
				{
					nmTxt.y = by;
					chatBubblesGroup.add(nmTxt);
				}
				msgTxt.setPosition(msgStartX, by);
				chatBubblesGroup.add(msgTxt);

				if (inlineEms.length > 0)
				{
					var emSzIn = 14;
					var pW = 0.0;
					if (_chatMeasureTxt != null)
					{
						_chatMeasureTxt.setFormat(msgTxt.font, msgTxt.size, 0xFFFFFFFF, LEFT);
						_chatMeasureTxt.text = '|';
						_chatMeasureTxt.drawFrame(true);
						if (_chatMeasureTxt.textField != null) pW = _chatMeasureTxt.textField.textWidth;
					}
					for (ie in inlineEms)
					{
						var eg = OnlineEmojiUtil.getEmojiGraphic(ie.id, emSzIn);
						if (eg == null) continue;
						var offX = 0.0;
						if (_chatMeasureTxt != null && ie.before.length > 0)
						{
							_chatMeasureTxt.text = ie.before + '|';
							_chatMeasureTxt.drawFrame(true);
							if (_chatMeasureTxt.textField != null)
								offX = Math.max(0.0, (_chatMeasureTxt.textField.textWidth - pW) * mSx);
						}
						var es = new FlxSprite(msgTxt.x + offX, msgTxt.y + Math.floor((mTh - emSzIn) * 0.5) + 1, eg);
						es.antialiasing = true;
						es.scrollFactor.set();
						es.cameras = [camUI];
						chatBubblesGroup.add(es);
					}
				}

				cursorY = by - 6;
			}
			return;
		}
		var visibleLines = Std.int(Math.max(5, Math.floor((_chatBoxH - 10) / 15)));
		var maxCols = Std.int(Math.max(20, Math.floor((_chatBoxW - 24) / 7.2)));
		var markers:Array<String> = ['\u0002', '\u0003', '\u0004', '\u0005', '\u0006', '\u0007', '\u000B', '\u000E', '\u000F'];

		// exact trailing-space-safe text width helper scaled by HiDpiFlxText scale.x
		var emojiSz = 13;
		var chatScaleX:Float = (chatFeedTxt.scale != null && chatFeedTxt.scale.x > 0) ? chatFeedTxt.scale.x : 1.0;
		var chatScaleY:Float = (chatFeedTxt.scale != null && chatFeedTxt.scale.y > 0) ? chatFeedTxt.scale.y : 1.0;
		var pipeW = 0.0;
		if (_chatMeasureTxt != null)
		{
			if (_chatMeasureTxt.size != chatFeedTxt.size || _chatMeasureTxt.font != chatFeedTxt.font || _chatMeasureTxt.bold != chatFeedTxt.bold)
			{
				_chatMeasureTxt.setFormat(chatFeedTxt.font, chatFeedTxt.size, OnlineUiKit.TXT_PRIMARY, LEFT);
				_chatMeasureTxt.bold = chatFeedTxt.bold;
			}
			_chatMeasureTxt.text = '|';
			_chatMeasureTxt.drawFrame(true);
			if (_chatMeasureTxt.textField != null)
				pipeW = _chatMeasureTxt.textField.textWidth;
		}
		function measureExactW(s:String):Float
		{
			if (s == null || s.length == 0) return 0.0;
			if (_chatMeasureTxt != null)
			{
				_chatMeasureTxt.text = s + '|';
				_chatMeasureTxt.drawFrame(true);
				if (_chatMeasureTxt.textField != null)
					return Math.max(0.0, (_chatMeasureTxt.textField.textWidth - pipeW) * chatScaleX);
			}
			return s.length * 6.0;
		}
		var spaceW = Math.max(2.5, measureExactW(' '));
		var padCount = Std.int(Math.max(5, Math.ceil((emojiSz + 5.0) / spaceW)));
		var emojiPad = '';
		for (_ in 0...padCount) emojiPad += ' ';
		var emojiPadW:Float = measureExactW(emojiPad);

		var visualRows:Array<{prefix:String, body:String, isSys:Bool, customCol:Null<FlxColor>}> = [];
		for (e in OnlineManager.chatLog)
		{
			if (e == null) continue;
			var maskedTxt:String = OnlineManager.maskSensitiveChatText(e.text);
			var cleanMsg:String = OnlineEmojiUtil.formatPlainTextLine(maskedTxt);
			var senderDisp:String = e.system ? '' : OnlineManager.resolveDisplayName(e.from, e.name, e.isAccount, e.displayName);
			for (mk in markers)
			{
				cleanMsg = cleanMsg.replace(mk, '');
				senderDisp = senderDisp.replace(mk, '');
			}
			var customCol:Null<FlxColor> = (e.color != null && e.color.trim().length > 0) ? FlxColor.fromString(e.color.trim()) : null;
			var prefix = e.system ? '• ' : '$senderDisp: ';
			var fullLine:String = prefix + cleanMsg;
			var wrapped:Array<String> = wrapPlainLines(fullLine, maxCols);
			if (wrapped.length == 0) wrapped.push(prefix);
			for (wi in 0...wrapped.length)
			{
				var wLine:String = wrapped[wi];
				if (wi == 0 && !e.system && wLine.startsWith(prefix))
					visualRows.push({prefix: prefix, body: wLine.substr(prefix.length), isSys: false, customCol: customCol});
				else
					visualRows.push({prefix: '', body: wLine, isSys: e.system, customCol: customCol});
			}
		}

		var total:Int = visualRows.length;
		var maxScroll = Std.int(Math.max(0, total - visibleLines));
		if (_chatScrollOffset < 0) _chatScrollOffset = 0;
		if (_chatScrollOffset > maxScroll) _chatScrollOffset = maxScroll;
		var endIdx:Int = total - _chatScrollOffset;
		var startIdx = Std.int(Math.max(0, endIdx - visibleLines));

		var lines:Array<String> = [];
		var pairs:Array<flixel.text.FlxText.FlxTextFormatMarkerPair> = [];
		var emojiPlacements:Array<{row:Int, before:String, id:String}> = [];
		var mIdx = 0;
		var rowIdx = 0;
		for (i in startIdx...endIdx)
		{
			var vr = visualRows[i];
			// replace recognized:emoji: codes with 4 spaces and record exact inline sprite positions
			var bodyOut = '';
			var srcBody:String = vr.body;
			var pos = 0;
			while (pos < srcBody.length)
			{
				var matched:OnlineEmojiUtil.ChatEmojiDef = null;
				if (srcBody.charAt(pos) == ':')
				{
					for (em in OnlineEmojiUtil.EMOJIS)
					{
						if (srcBody.substr(pos, em.code.length).toLowerCase() == em.code)
						{
							matched = em;
							break;
						}
					}
				}
				if (matched != null)
				{
					emojiPlacements.push({row: rowIdx, before: vr.prefix + bodyOut, id: matched.id});
					bodyOut += emojiPad;
					pos += matched.code.length;
				}
				else
				{
					bodyOut += srcBody.charAt(pos);
					pos++;
				}
			}

			if (vr.customCol != null && mIdx < markers.length)
			{
				var mk = markers[mIdx++];
				pairs.push(new flixel.text.FlxText.FlxTextFormatMarkerPair(new flixel.text.FlxText.FlxTextFormat(vr.customCol), mk));
				lines.push((vr.prefix.length > 0 ? vr.prefix : '') + '$mk${bodyOut}$mk');
			}
			else
			{
				lines.push(vr.prefix + bodyOut);
			}
			rowIdx++;
		}
		var joined = lines.join('\n');
		chatFeedTxt.wordWrap = false;
		if (pairs.length > 0)
			chatFeedTxt.applyMarkup(joined, pairs);
		else
		{
			chatFeedTxt.clearFormats();
			chatFeedTxt.text = joined;
		}
		chatFeedTxt.drawFrame(true);

		// spawn inline emoji sprites aligned pixel- with each rendered chat row
		if (chatEmojiGroup != null && emojiPlacements.length > 0)
		{
			var numRenderedRows = Std.int(Math.max(1, lines.length));
			var rowTops:Array<Float> = [];
			var rowHeights:Array<Float> = [];
			var tf = chatFeedTxt.textField;
			var accY = 2.0 * chatScaleY; // OpenFL TextField top gutter in screen coords
			var fallbackH:Float = (tf != null && tf.textHeight > 0) ? ((tf.textHeight * chatScaleY) / numRenderedRows) : 14.5;
			for (r in 0...numRenderedRows)
			{
				var rh:Float = fallbackH;
				if (tf != null)
				{
					try
					{
						var lm = tf.getLineMetrics(r);
						if (lm != null && lm.height > 4)
							rh = lm.height * chatScaleY;
					}
					catch (_:Dynamic) {}
				}
				rowTops.push(accY);
				rowHeights.push(rh);
				accY += rh;
			}
			for (ep in emojiPlacements)
			{
				var gfx = OnlineEmojiUtil.getEmojiGraphic(ep.id, emojiSz);
				if (gfx == null) continue;
				var preW:Float = measureExactW(ep.before);
				var rTop:Float = (ep.row >= 0 && ep.row < rowTops.length) ? rowTops[ep.row] : (2.0 * chatScaleY + ep.row * fallbackH);
				var rH:Float = (ep.row >= 0 && ep.row < rowHeights.length) ? rowHeights[ep.row] : fallbackH;
				var ex = chatFeedTxt.x + 2.0 * chatScaleX + preW + Math.max(0.0, (emojiPadW - emojiSz) * 0.5);
				var ey = chatFeedTxt.y + rTop + (rH - emojiSz) * 0.5;
				if (ex + emojiSz <= _chatBoxX + _chatBoxW - 3 && ey + emojiSz <= _chatBoxY + _chatBoxH)
				{
					var es = new FlxSprite(ex, ey, gfx);
					es.scrollFactor.set();
					es.cameras = [camUI];
					es.antialiasing = true;
					chatEmojiGroup.add(es);
				}
			}
		}
	}

	override function beatHit()
	{
		super.beatHit();

		if (_songStageBeatAnims != null && _songStageBeatAnims.length > 0 && curBeat % 2 == 0)
		{
			for (ba in _songStageBeatAnims)
				if (ba != null && ba.sp != null && ba.sp.exists && ba.sp.animation != null)
					ba.sp.animation.play(ba.anim, true);
		}

		if (phillyWindow != null && curBeat % 4 == 0)
		{
			var pal = _isErectPhillyLights ? PHILLY_ERECT_LIGHTS : PHILLY_LIGHTS;
			_phillyLightIdx = (_phillyLightIdx + 1) % pal.length;
			phillyWindow.color = pal[_phillyLightIdx];
			phillyWindow.alpha = 0.92;
		}

		if (!_trainMoving && phillyTrain != null)
		{
			_trainCooldown++;
			if (_trainCooldown >= 16)
			{
				_trainCooldown = 0;
				_trainMoving = true;
				phillyTrain.x = 2600;
			}
		}

		for (actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			if (actor.poseTimer <= 0 && actor.heldDir < 0)
			{
				actor.char.dance();
				var curAnim = actor.char.getAnimationName();
				if (curAnim != null) applyActorAnimOffset(actor, curAnim);
			}
		}
	}

	function refreshActorNameplateAvatars()
	{
		for (pid => actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			var avInfo = resolveMemberCardMeta(pid);
			var ready:Bool = (avInfo.hash.length > 0 && online.OnlineAvatarManager.getBitmap(avInfo.name, avInfo.hash, false) != null);
			var wantHash:String = ready ? avInfo.hash : '';
			var wantTagsSig:String = online.OnlineTagChip.signature(avInfo.tags);
			if (actor.plateAvatarHash == wantHash && actor.plateTagsSig == wantTagsSig) continue;
			if (actor.plateBg != null) disposeActorPlateSprite(actor.plateBg);
			if (actor.plateTxt != null) { FlxTween.cancelTweensOf(actor.plateTxt); nameplatesGroup.remove(actor.plateTxt, true); try { actor.plateTxt.destroy(); } catch (_:Dynamic) {} }
			if (actor.plateAvatar != null) { FlxTween.cancelTweensOf(actor.plateAvatar); nameplatesGroup.remove(actor.plateAvatar, true); try { actor.plateAvatar.destroy(); } catch (_:Dynamic) {} }
			if (actor.plateAvatarIcon != null) { FlxTween.cancelTweensOf(actor.plateAvatarIcon); nameplatesGroup.remove(actor.plateAvatarIcon, true); try { actor.plateAvatarIcon.destroy(); } catch (_:Dynamic) {} }
			if (actor.plateStatusTxt != null) { FlxTween.cancelTweensOf(actor.plateStatusTxt); nameplatesGroup.remove(actor.plateStatusTxt, true); try { actor.plateStatusTxt.destroy(); } catch (_:Dynamic) {} }
			if (actor.pingBg != null) { nameplatesGroup.remove(actor.pingBg, true); try { actor.pingBg.destroy(); } catch (_:Dynamic) {} }
			if (actor.pingIcon != null) { nameplatesGroup.remove(actor.pingIcon, true); try { actor.pingIcon.destroy(); } catch (_:Dynamic) {} }
			if (actor.pingTxt != null) { nameplatesGroup.remove(actor.pingTxt, true); try { actor.pingTxt.destroy(); } catch (_:Dynamic) {} }
			if (actor.dlBarBg != null) { nameplatesGroup.remove(actor.dlBarBg, true); try { actor.dlBarBg.destroy(); } catch (_:Dynamic) {} }
			if (actor.dlBarFill != null) { nameplatesGroup.remove(actor.dlBarFill, true); try { actor.dlBarFill.destroy(); } catch (_:Dynamic) {} }
			if (actor.dlBarTxt != null) { nameplatesGroup.remove(actor.dlBarTxt, true); try { actor.dlBarTxt.destroy(); } catch (_:Dynamic) {} }
			var anc = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
			var headY:Float = (actor.baseWorldY + actor.dragOy) + (actor.bounds != null ? actor.bounds.top : 0.0);
			var plate = buildActorNameplate(anc.x + actor.dragOx, headY, actor.bfSide, actor.tagTxt, pid);
			actor.plateBg = plate.bg;
			actor.basePlateX = plate.bg != null ? (plate.bg.x - actor.dragOx * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM)) : 0.0;
			actor.basePlateY = plate.bg != null ? (plate.bg.y - actor.dragOy * ((camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM)) : 0.0;
			actor.plateTxt = plate.txt;
			actor.plateAvatar = plate.avatar;
			actor.plateAvatarIcon = plate.avatarIcon;
			actor.plateAvatarHash = plate.avatarHash;
			actor.plateTagsSig = plate.tagsSig;
			actor.plateStatusTxt = plate.statusTxt;
			actor.plateStatusStr = plate.statusStr;
			actor.plateStatusCol = plate.statusCol;
			actor.pingBg = plate.pingBg;
			actor.pingIcon = plate.pingIcon;
			actor.pingTxt = plate.pingTxt;
			actor.pingStr = plate.pingStr;
			actor.pingCol = plate.pingCol;
			actor.pingBars = plate.pingBars;
			actor.pingW = plate.pingW;
			actor.dlBarBg = plate.dlBarBg;
			actor.dlBarFill = plate.dlBarFill;
			actor.dlBarTxt = plate.dlBarTxt;
			actor.dlBarMaxW = plate.dlBarMaxW;
			actor.dlLastPct = -1;
		}
	}

	var _uiTick:Float = 0;
	var _lastAvatarVer:Int = -1;
	var _lastPeerSkinVer:Int = -1;
	var _lastSkinBtnText:String = '';
	var _dbgLastUpdEnd:Float = 0.0;
	override function update(elapsed:Float)
	{
		var _dbgT0:Float = haxe.Timer.stamp();
		var _dbgOutMs:Int = (_dbgLastUpdEnd > 0.0) ? Math.round((_dbgT0 - _dbgLastUpdEnd) * 1000) : 0;
		var _dbgUpMs:Int = 0; var _dbgAvMs:Int = 0; var _dbgSupMs:Int = 0; var _dbgUiMs:Int = 0;
		if (subState != null)
		{
			_wasSubStateOpen = true;
		}
		else
		{
			_wasSubStateOpen = false;
		}
		if (subState == null && !backend.ui.GamepadUiCursor.isActive() && (FlxG.mouse.justMoved || FlxG.mouse.justPressed))
			FlxG.mouse.visible = true;
		var _dbgUp0:Float = haxe.Timer.stamp();
		tickPendingStageUploads();
		_dbgUpMs = Math.round((haxe.Timer.stamp() - _dbgUp0) * 1000);
		if (_lastPeerSkinVer != OnlineManager.peerSkinVersion)
		{
			_lastPeerSkinVer = OnlineManager.peerSkinVersion;
			_stageRosterSig = '';
			_roomUiDirty = true;
		}
		if (_lastAvatarVer != online.OnlineAvatarManager.version)
		{
			_lastAvatarVer = online.OnlineAvatarManager.version;
			var _dbgAv0:Float = haxe.Timer.stamp();
			refreshActorNameplateAvatars();
			_dbgAvMs = Math.round((haxe.Timer.stamp() - _dbgAv0) * 1000);
			_roomUiDirty = true;
		}
		if (FlxG.sound.music != null && FlxG.sound.music.playing)
		{
			Conductor.songPosition = FlxG.sound.music.time;
		}
		else
		{
			_fallbackBeatClock += elapsed * 1000.0;
			Conductor.songPosition = _fallbackBeatClock;
		}

		var _prevUiBlocked:Bool = backend.ui.MiuixUI.inputBlocked;
		if (subState != null) backend.ui.MiuixUI.inputBlocked = true;
		var _dbgSup0:Float = haxe.Timer.stamp();
		try
		{
			super.update(elapsed);
		}
		catch (e:Dynamic)
		{
			backend.ui.MiuixUI.inputBlocked = _prevUiBlocked;
			throw e;
		}
		backend.ui.MiuixUI.inputBlocked = _prevUiBlocked;
		_dbgSupMs = Math.round((haxe.Timer.stamp() - _dbgSup0) * 1000);

		// coalesce burst roomState / pingUpdate / modProgress callbacks to at most ~12 hz
		if (_stageResolveDebounceTimer > 0.0)
		{
			_stageResolveDebounceTimer -= elapsed;
			if (_stageResolveDebounceTimer <= 0.0)
			{
				_stageResolveDebounceTimer = 0.0;
				var sr = _stageResolvePendingRoom;
				var sk = _stageResolvePendingKey;
				var sc = _stageResolvePendingCanRead;
				_stageResolvePendingRoom = null;
				if (sr != null && sk == _activeSongStageKey)
					dispatchAsyncSongStageResolve(sr, sk, sc);
			}
		}
		#if sys
		var stageRes = null;
		_stageResolveMutex.acquire();
		if (_stageResolveResult != null)
		{
			stageRes = _stageResolveResult;
			_stageResolveResult = null;
		}
		_stageResolveMutex.release();
		if (stageRes != null && stageRes.gen == _stageResolveGen && stageRes.key == _activeSongStageKey && exists && alive)
		{
			applyResolvedSongStage(stageRes.room, stageRes.key, stageRes.canRead, stageRes.stageId);
		}
		#end
		if (_roomUiDirty)
		{
			var nowT:Float = haxe.Timer.stamp();
			if ((nowT - _roomUiLastFlushAt) >= 0.08)
			{
				_roomUiDirty = false;
				_roomUiLastFlushAt = nowT;
				var wantPrev:Bool = _roomUiPendingPreview;
				_roomUiPendingPreview = false;
				var _dbgUi0:Float = haxe.Timer.stamp();
				try { refreshUI(); } catch (e:Dynamic) { trace('[OnlineRoomState] refreshUI error: $e'); }
				_dbgUiMs = Math.round((haxe.Timer.stamp() - _dbgUi0) * 1000);
				if (wantPrev)
				{
					try { tryPlaySongPreview(false); } catch (e:Dynamic) { trace('[OnlineRoomState] tryPlaySongPreview error: $e'); }
				}
			}
		}

		if (phillyWindow != null && phillyWindow.alpha > 0.14)
		{
			phillyWindow.alpha = Math.max(0.14, phillyWindow.alpha - (Conductor.crochet / 1000.0) * elapsed * 1.35);
		}

		if (_trainMoving && phillyTrain != null)
		{
			phillyTrain.x -= elapsed * 3200.0;
			if (phillyTrain.x < -phillyTrain.width - 800)
				_trainMoving = false;
		}

		applyLobbyStageActorShaders(false);

		if (_erectRainShader != null && areLobbyStageShadersAllowed())
		{
			_erectRainShader.update(elapsed);
			if (_erectRainBgSprite != null && _erectRainBgSprite.exists && _erectRainBgSprite.frame != null)
				_erectRainShader.updateFrameInfo(_erectRainBgSprite.frame);
			if (_curLobbyStageIdx == 19 && camStage != null)
				_erectRainShader.updateViewInfo(FlxG.width, FlxG.height, camStage);
		}
		if (_erectWiggleShaders != null && _erectWiggleShaders.length > 0 && areLobbyStageShadersAllowed())
		{
			for (w in _erectWiggleShaders)
				if (w != null) w.update(elapsed);
		}
		if (_lobbyRimShaders != null && _lobbyRimShaders.length > 0 && areLobbyStageShadersAllowed())
		{
			for (rs in _lobbyRimShaders)
				if (rs != null && rs.sh != null && rs.sp != null && rs.sp.exists && rs.sp.frame != null)
					rs.sh.updateFrameInfo(rs.sp.frame);
		}

		for (actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			if (actor.heldDir >= 0)
			{
				actor.char.holdTimer = 0;
				actor.holdElapsed += elapsed;
				actor.holdTimeout -= elapsed;
				if (actor.holdTimeout <= 0)
				{
					actor.heldDir = -1;
					actor.holdElapsed = 0.0;
					actor.poseTimer = 0.24;
				}
				else
				{
					actor.poseTimer = (actor.holdElapsed >= 0.24) ? 0.28 : 0.68;
					var baseSing:String = resolveActorSingAnim(actor.char, actor.heldDir);
					if (baseSing != null)
					{
						var loopAnim:String = actor.char.hasAnimation(baseSing + '-loop') ? (baseSing + '-loop')
							: (actor.char.hasAnimation(baseSing + '-hold') ? (baseSing + '-hold') : null);
						if (loopAnim != null)
						{
							if (actor.char.getAnimationName() != loopAnim && actor.char.isAnimationFinished())
							{
								actor.char.playAnim(loopAnim, true);
								actor.char.holdTimer = 0;
								applyActorAnimOffset(actor, loopAnim);
							}
						}
						else
						{
							actor.holdRepeatTimer += elapsed;
							if (actor.holdRepeatTimer >= 0.16)
							{
								actor.holdRepeatTimer = 0.0;
								actor.char.playAnim(baseSing, true);
								actor.char.holdTimer = 0;
								applyActorAnimOffset(actor, baseSing);
							}
						}
					}
				}
			}
			else if (actor.poseTimer > 0)
			{
				actor.char.holdTimer = 0;
				actor.poseTimer -= elapsed;
				if (actor.poseTimer <= 0)
				{
					actor.char.color = FlxColor.WHITE;
					actor.char.dance();
					var curAnim = actor.char.getAnimationName();
					if (curAnim != null) applyActorAnimOffset(actor, curAnim);
				}
			}
			// re-apply scaled offset whenever Character.update auto-transitions or changes frameWidth mid-anim while mirrored
			var liveAnim = actor.char.getAnimationName();
			var liveFW:Float = actor.char.isOnlineHorizontallyMirrored() ? actor.char.getLiveMirrorFrameWidth() : 0.0;
			if (liveAnim != null && (liveAnim != actor.lastAnim || (liveFW > 1.0 && Math.abs(liveFW - actor.lastFrameW) > 0.5)))
				applyActorAnimOffset(actor, liveAnim);
		}

		// spinning vinyl disc animation + click/tap pause-resume handler for lobby instrumental
		if (vinylDiscSpr != null && idleControlsGroup != null && idleControlsGroup.visible)
		{
			var rVin = OnlineManager.room;
			var vinHasSong:Bool = (rVin != null && rVin.song != null && rVin.song.trim().length > 0);
			var vinSpinning:Bool = vinHasSong && _previewPlaying && !_previewMutedByUser && FlxG.sound.music != null && FlxG.sound.music.playing;
			refreshVinylVisuals();
			_vinylSpinSpeed = 0.0;
			vinylDiscSpr.angle = 0.0;

			if (subState == null)
			{
				var vp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
				var overVinyl = (vp.x >= vinylDiscSpr.x - 4 && vp.x <= vinylDiscSpr.x + vinylDiscSpr.width + 4
					&& vp.y >= vinylDiscSpr.y - 4 && vp.y <= vinylDiscSpr.y + vinylDiscSpr.height + 4);
				_vinylHovered = overVinyl;
				var targetSc:Float = overVinyl ? 1.07 : 1.0;
				var baseSc = 56.0 / Math.max(1.0, vinylDiscSpr.frameWidth);
				vinylDiscSpr.scale.x = FlxMath.lerp(vinylDiscSpr.scale.x, baseSc * targetSc, Math.min(1.0, elapsed * 14.0));
				vinylDiscSpr.scale.y = vinylDiscSpr.scale.x;

				var vinylTapped = false;
				if (!backend.ui.MiuixUI.inputBlocked)
				{
					if (overVinyl && backend.ui.MiuixUI.isPointerJustPressed()) vinylTapped = true;
					#if FLX_TOUCH
					if (!vinylTapped)
					{
						for (t in FlxG.touches.justStarted())
						{
							var tpv = t.getScreenPosition(camUI, _mouseUiPt);
							if (tpv.x >= vinylDiscSpr.x - 6 && tpv.x <= vinylDiscSpr.x + vinylDiscSpr.width + 6
								&& tpv.y >= vinylDiscSpr.y - 6 && tpv.y <= vinylDiscSpr.y + vinylDiscSpr.height + 6)
							{
								vinylTapped = true;
								break;
							}
						}
					}
					#end
				}
				if (vinylTapped)
				{
					backend.ui.MiuixUI.consumePointerClick(0.14);
					toggleLobbyPreviewMusic();
				}
			}
			else
			{
				_vinylHovered = false;
			}
		}

		// smooth left-edge players drawer slide animation + attached edge arrow tab click
		if (rosterSlideGroup != null)
		{
			var nextSlideX = FlxMath.lerp(_rosterTargetX, _rosterSlideX, Math.exp(-elapsed * 14.0));
			if (Math.abs(nextSlideX - _rosterTargetX) < 0.5) nextSlideX = _rosterTargetX;
			if (Math.abs(nextSlideX - _rosterSlideX) > 0.01)
			{
				_rosterSlideX = nextSlideX;
				rosterSlideGroup.x = _rosterSlideX;
			}
			if (subState == null && rosterEdgeTabBg != null)
			{
				var tp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
				var overTab = (tp.x >= rosterEdgeTabBg.x && tp.x <= rosterEdgeTabBg.x + rosterEdgeTabBg.width
					&& tp.y >= rosterEdgeTabBg.y && tp.y <= rosterEdgeTabBg.y + rosterEdgeTabBg.height);
				if (overTab != _rosterTabHovered)
				{
					_rosterTabHovered = overTab;
					refreshPlayersSliderTabVisuals();
				}
				if (overTab && FlxG.mouse.justPressed)
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
					setRosterDrawerOpen(!_rosterOpen);
				}
			}
		}

		// character-click contextual menu + hover tooltips
		if (subState == null)
		{
			updateHoverTooltips();
			var stageTapPressed = false;
			var mpUIX:Float = 0;
			var mpUIY:Float = 0;
			#if FLX_TOUCH
			for (t in FlxG.touches.justStarted())
			{
				var tp = t.getScreenPosition(camUI);
				mpUIX = tp.x;
				mpUIY = tp.y;
				stageTapPressed = true;
				break;
			}
			#end
			if (!stageTapPressed && FlxG.mouse.justPressed)
			{
				var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
				mpUIX = mp.x;
				mpUIY = mp.y;
				stageTapPressed = true;
			}

			if (charCtxGroup != null && charCtxGroup.visible && charCtxTargetId != null)
			{
				var vpX:Float = mpUIX;
				var vpY:Float = mpUIY;
				var vpPressed:Bool = stageTapPressed;
				var vpHeld:Bool = FlxG.mouse.pressed;
				#if FLX_TOUCH
				var activeTouch = FlxG.touches.getFirst();
				if (activeTouch != null)
				{
					var tp = activeTouch.getScreenPosition(camUI);
					vpX = tp.x;
					vpY = tp.y;
					vpHeld = true;
				}
				#end
				if (vpPressed && vpX >= _charCtxVolTrackX - 8 && vpX <= _charCtxVolTrackX + _charCtxVolTrackW + 8
					&& vpY >= _charCtxVolTrackY - 10 && vpY <= _charCtxVolTrackY + _charCtxVolTrackH + 10)
				{
					_charCtxVolDragging = true;
					applyCharCtxVolumeFromScreenX(vpX);
					stageTapPressed = false;
				}
				else if (_charCtxVolDragging)
				{
					if (vpHeld)
					{
						var dragPt = FlxG.mouse.getScreenPosition(camUI);
						applyCharCtxVolumeFromScreenX(#if FLX_TOUCH (activeTouch != null ? vpX : dragPt.x) #else dragPt.x #end);
					}
					else
					{
						_charCtxVolDragging = false;
					}
					stageTapPressed = false;
				}
			}
			else
			{
				_charCtxVolDragging = false;
			}

			if (_ctxActionConsumedClick)
			{
				_ctxActionConsumedClick = false;
				stageTapPressed = false;
			}
			if (stageTapPressed && !_settingsOpen && !_settingsChoiceOpen && !_asymOpen && !_emojiPickerOpen && (emoteWheel == null || !emoteWheel.isOpen))
			{
				var clickedInsideCtx:Bool = (charCtxGroup != null && charCtxGroup.visible
					&& mpUIX >= charCtxPanelX && mpUIX <= charCtxPanelX + charCtxPanelW
					&& mpUIY >= charCtxPanelY && mpUIY <= charCtxPanelY + charCtxPanelH);
				var clickedInsideRoster = (_rosterOpen && mpUIX <= (_rosterSlideX + ROSTER_DRAWER_W + ROSTER_TAB_W) && mpUIY >= ROSTER_DRAWER_Y && mpUIY <= ROSTER_DRAWER_Y + ROSTER_DRAWER_H);
				var clickedEdgeTab:Bool = (rosterEdgeTabBg != null && mpUIX >= rosterEdgeTabBg.x && mpUIX <= rosterEdgeTabBg.x + rosterEdgeTabBg.width && mpUIY >= rosterEdgeTabBg.y && mpUIY <= rosterEdgeTabBg.y + rosterEdgeTabBg.height);
				if (clickedInsideRoster && !clickedEdgeTab && rosterClickRows.length > 0)
				{
					var localRX:Float = mpUIX - _rosterSlideX;
					for (row in rosterClickRows)
					{
						if (localRX >= row.x && localRX <= row.x + row.w && mpUIY >= row.y && mpUIY <= row.y + row.h)
						{
							openPlayerContextMenuForId(row.playerId, _rosterSlideX + ROSTER_DRAWER_W + 166, row.y, false);
							break;
						}
					}
				}
				var clickedResetPosBtn:Bool = (_resetCharPosBtn != null && _resetCharPosBtn.visible
					&& mpUIX >= _resetCharPosBtn.x - 4 && mpUIX <= _resetCharPosBtn.x + _resetCharPosBtn.width + 4
					&& mpUIY >= _resetCharPosBtn.y - 4 && mpUIY <= _resetCharPosBtn.y + _resetCharPosBtn.height + 4);
				if (!clickedInsideCtx && !clickedInsideRoster && !clickedEdgeTab && !clickedResetPosBtn && mpUIY > 62 && mpUIY < _dockY)
				{
					var myActor:LobbyStageActor = (OnlineManager.myId != null) ? stageActors.get(OnlineManager.myId) : null;
					var grabbedMe = false;
					if (myActor != null && myActor.char != null #if mobile && !_lobbyHitboxEnabled #end)
					{
						var mePad:Float = #if mobile 28.0 #else 12.0 #end;
						var hitMyPlate:Bool = (myActor.plateBg != null
							&& mpUIX >= myActor.plateBg.x - 10 && mpUIX <= myActor.plateBg.x + myActor.plateBg.width + 10
							&& mpUIY >= myActor.plateBg.y - 10 && mpUIY <= myActor.plateBg.y + myActor.plateBg.height + 10);
						var mx0:Float = (myActor.bounds != null) ? worldToScreenX(myActor.char.x + myActor.bounds.left, 1.0) : worldToScreenX(myActor.char.x, 1.0);
						var mx1:Float = (myActor.bounds != null) ? worldToScreenX(myActor.char.x + myActor.bounds.right, 1.0) : worldToScreenX(myActor.char.x + Math.max(120, myActor.char.width), 1.0);
						var my0:Float = (myActor.bounds != null) ? worldToScreenY(myActor.char.y + myActor.bounds.top, 1.0) : worldToScreenY(myActor.char.y, 1.0);
						var my1:Float = (myActor.bounds != null) ? worldToScreenY(myActor.char.y + myActor.bounds.bottom, 1.0) : worldToScreenY(myActor.char.y + Math.max(180, myActor.char.height), 1.0);
						if (mx1 < mx0) { var t = mx0; mx0 = mx1; mx1 = t; }
						if (my1 < my0) { var t = my0; my0 = my1; my1 = t; }
						var myAnc = getStageSlotAnchor(myActor.bfSide, myActor.slotIndex);
						var myAncX0 = worldToScreenX(myAnc.x + myActor.dragOx - 72.0, 1.0);
						var myAncX1 = worldToScreenX(myAnc.x + myActor.dragOx + 72.0, 1.0);
						var myAncY0 = worldToScreenY(myAnc.y + myActor.dragOy - 270.0, 1.0);
						var myAncY1 = worldToScreenY(myAnc.y + myActor.dragOy, 1.0);
						if (myAncX1 < myAncX0) { var t = myAncX0; myAncX0 = myAncX1; myAncX1 = t; }
						if (myAncY1 < myAncY0) { var t = myAncY0; myAncY0 = myAncY1; myAncY1 = t; }
						var hitMyAnchor = (mpUIX >= myAncX0 - mePad && mpUIX <= myAncX1 + mePad && mpUIY >= myAncY0 - mePad && mpUIY <= myAncY1 + mePad);
						if (hitMyPlate || hitMyAnchor || (mpUIX >= mx0 - mePad && mpUIX <= mx1 + mePad && mpUIY >= my0 - mePad && mpUIY <= my1 + mePad))
						{
							grabbedMe = true;
							_draggingMyChar = true;
							try FlxTween.cancelTweensOf(myActor.char) catch (_:Dynamic) {}
							myActor.char.alpha = 1.0;
							_dragTouchId = -1;
							#if FLX_TOUCH
							for (t in FlxG.touches.justStarted()) { _dragTouchId = t.touchPointID; break; }
							#end
							_dragStartUIX = mpUIX;
							_dragStartUIY = mpUIY;
							var curT = _actorDragTargets.get(OnlineManager.myId);
							_dragInitOx = (curT != null) ? curT.ox : myActor.dragOx;
							_dragInitOy = (curT != null) ? curT.oy : myActor.dragOy;
							if (emoteWheel != null && emoteWheel.isOpen)
			{
				FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
				emoteWheel.close();
			}
			else if (charCtxGroup != null && charCtxGroup.visible) closePlayerContextMenu();
						}
					}

					var hitActor:LobbyStageActor = null;
					var bestDistSq = 1e18;
					var platePad:Float = #if mobile 16.0 #else 6.0 #end;
					var charPad:Float = #if mobile 32.0 #else 12.0 #end;
					for (actor in stageActors)
					{
						if (grabbedMe || actor == null || actor.playerId == OnlineManager.myId) continue;
						if (actor.plateBg != null
							&& mpUIX >= actor.plateBg.x - platePad && mpUIX <= actor.plateBg.x + actor.plateBg.width + platePad
							&& mpUIY >= actor.plateBg.y - platePad && mpUIY <= actor.plateBg.y + actor.plateBg.height + platePad)
						{
							hitActor = actor;
							break;
						}
						// project character visual bounds directly into camUI screen space via worldToScreenX/Y
						// (consistent across zoom + widescreen Android displays)
						if (actor.char != null)
						{
							var sx0:Float;
							var sx1:Float;
							var sy0:Float;
							var sy1:Float;
							if (actor.bounds != null)
							{
								sx0 = worldToScreenX(actor.char.x + actor.bounds.left, 1.0);
								sx1 = worldToScreenX(actor.char.x + actor.bounds.right, 1.0);
								sy0 = worldToScreenY(actor.char.y + actor.bounds.top, 1.0);
								sy1 = worldToScreenY(actor.char.y + actor.bounds.bottom, 1.0);
							}
							else
							{
								sx0 = worldToScreenX(actor.char.x, 1.0);
								sx1 = worldToScreenX(actor.char.x + Math.max(120, actor.char.width), 1.0);
								sy0 = worldToScreenY(actor.char.y, 1.0);
								sy1 = worldToScreenY(actor.char.y + Math.max(180, actor.char.height), 1.0);
							}
							if (sx1 < sx0) { var t = sx0; sx0 = sx1; sx1 = t; }
							if (sy1 < sy0) { var t = sy0; sy0 = sy1; sy1 = t; }
							// keep a minimum tap area around the character
							if ((sx1 - sx0) < 110) { var cx = (sx0 + sx1) * 0.5; sx0 = cx - 55; sx1 = cx + 55; }
							if ((sy1 - sy0) < 150) { var cy = (sy0 + sy1) * 0.5; sy0 = cy - 75; sy1 = cy + 75; }
							var ancPos = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
							var ax0 = worldToScreenX(ancPos.x + actor.dragOx - 72.0, 1.0);
							var ax1 = worldToScreenX(ancPos.x + actor.dragOx + 72.0, 1.0);
							var ay0 = worldToScreenY(ancPos.y + actor.dragOy - 270.0, 1.0);
							var ay1 = worldToScreenY(ancPos.y + actor.dragOy, 1.0);
							if (ax1 < ax0) { var t = ax0; ax0 = ax1; ax1 = t; }
							if (ay1 < ay0) { var t = ay0; ay0 = ay1; ay1 = t; }
							var hitVisual = (mpUIX >= sx0 - charPad && mpUIX <= sx1 + charPad && mpUIY >= sy0 - charPad && mpUIY <= sy1 + charPad);
							var hitSlotFallback = (mpUIX >= ax0 - charPad && mpUIX <= ax1 + charPad && mpUIY >= ay0 - charPad && mpUIY <= ay1 + charPad);
							if (hitVisual || hitSlotFallback)
							{
								var cx = hitVisual ? ((sx0 + sx1) * 0.5) : ((ax0 + ax1) * 0.5);
								var cy = hitVisual ? ((sy0 + sy1) * 0.5) : ((ay0 + ay1) * 0.5);
								var dsq = (mpUIX - cx) * (mpUIX - cx) + (mpUIY - cy) * (mpUIY - cy);
								if (dsq < bestDistSq)
								{
									bestDistSq = dsq;
									hitActor = actor;
								}
							}
						}
						else
						{
							var ancPos2 = getStageSlotAnchor(actor.bfSide, actor.slotIndex);
							var ax0 = worldToScreenX(ancPos2.x + actor.dragOx - 72.0, 1.0);
							var ax1 = worldToScreenX(ancPos2.x + actor.dragOx + 72.0, 1.0);
							var ay0 = worldToScreenY(ancPos2.y + actor.dragOy - 270.0, 1.0);
							var ay1 = worldToScreenY(ancPos2.y + actor.dragOy, 1.0);
							if (ax1 < ax0) { var t = ax0; ax0 = ax1; ax1 = t; }
							if (ay1 < ay0) { var t = ay0; ay0 = ay1; ay1 = t; }
							if (mpUIX >= ax0 - charPad && mpUIX <= ax1 + charPad && mpUIY >= ay0 - charPad && mpUIY <= ay1 + charPad)
							{
								var cx = (ax0 + ax1) * 0.5;
								var cy = (ay0 + ay1) * 0.5;
								var dsq = (mpUIX - cx) * (mpUIX - cx) + (mpUIY - cy) * (mpUIY - cy);
								if (dsq < bestDistSq)
								{
									bestDistSq = dsq;
									hitActor = actor;
								}
							}
						}
					}
					if (hitActor != null)
					{
						openPlayerContextMenu(hitActor);
					}
					else
					{
						if (emoteWheel != null && emoteWheel.isOpen)
			{
				FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
				emoteWheel.close();
			}
			else if (charCtxGroup != null && charCtxGroup.visible)
							closePlayerContextMenu();
						if (!grabbedMe #if mobile && !_lobbyHitboxEnabled #end)
						{
							var nowTap:Float = haxe.Timer.stamp();
							if ((nowTap - _lastEmptyStageTapAt) < 0.32)
							{
								// double-click empty stage resets camera pan & zoom (just like stage editor)
								_stageCamTargetPanX = 0.0;
								_stageCamTargetPanY = 0.0;
								_stageCamTargetZoomMult = 1.0;
								_lastEmptyStageTapAt = 0.0;
							}
							else
							{
								_lastEmptyStageTapAt = nowTap;
								_panningStageCam = true;
								_panTouchId = -1;
								#if FLX_TOUCH
								for (t in FlxG.touches.justStarted()) { _panTouchId = t.touchPointID; break; }
								#end
								_panStartUIX = mpUIX;
								_panStartUIY = mpUIY;
								_panInitX = _stageCamTargetPanX;
								_panInitY = _stageCamTargetPanY;
							}
						}
					}
				}
				else if (!clickedInsideCtx && charCtxGroup != null && charCtxGroup.visible && (mpUIY >= _dockY || mpUIY <= 62))
				{
					closePlayerContextMenu();
				}
			}
		}

		// lobby chat scrolling (mouse wheel + touch/mouse vertical drag inside chat viewport)
		if (subState == null && !_emojiPickerOpen && (emoteWheel == null || !emoteWheel.isOpen) && _chatBoxW > 0 && _chatBoxH > 0)
		{
			var cp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
			var overChat = (cp.x >= _chatBoxX && cp.x <= _chatBoxX + _chatBoxW && cp.y >= _chatBoxY && cp.y <= _chatBoxY + _chatBoxH);
			if (overChat && FlxG.mouse.wheel != 0)
			{
				_chatScrollOffset += (FlxG.mouse.wheel > 0 ? 1 : -1);
				refreshChat();
			}
			if (overChat && FlxG.mouse.justPressed)
			{
				_chatDragActive = true;
				_chatDragLastY = cp.y;
				_chatDragAccum = 0;
			}
			else if (_chatDragActive)
			{
				if (FlxG.mouse.pressed)
				{
					_chatDragAccum += (cp.y - _chatDragLastY);
					_chatDragLastY = cp.y;
					if (Math.abs(_chatDragAccum) >= 16)
					{
						var steps = Std.int(_chatDragAccum / 16);
						_chatScrollOffset += steps;
						_chatDragAccum -= steps * 16;
						refreshChat();
					}
				}
				else
				{
					_chatDragActive = false;
				}
			}
		}

		// tactile arcade keycaps in chat header (CHAT [T] left, [mic] [M] right) -> click to rebind
		if (subState == null && (chatKeyCapBg != null || micKeyCapBg != null))
		{
			var kp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
			var overChatKey:Bool = (chatKeyCapBg != null && kp.x >= _chatKeyHitX && kp.x <= _chatKeyHitX + _chatKeyHitW
				&& kp.y >= _chatKeyHitY && kp.y <= _chatKeyHitY + _chatKeyHitH);
			var overMicKey:Bool = (micKeyCapBg != null && kp.x >= _micKeyHitX && kp.x <= _micKeyHitX + _micKeyHitW
				&& kp.y >= _micKeyHitY && kp.y <= _micKeyHitY + _micKeyHitH);
			var overEmoteBtn:Bool = (emoteKeyLblTxt != null && emoteKeyLblTxt.visible && _emoteBtnHitW > 0
				&& kp.x >= _emoteBtnHitX && kp.x <= _emoteBtnHitX + _emoteBtnHitW
				&& kp.y >= _emoteBtnHitY && kp.y <= _emoteBtnHitY + _emoteBtnHitH);
			var overEmoteKey:Bool = (emoteKeyCapBg != null && emoteKeyCapBg.visible && _emoteKeyHitW > 0
				&& kp.x >= _emoteKeyHitX && kp.x <= _emoteKeyHitX + _emoteKeyHitW
				&& kp.y >= _emoteKeyHitY && kp.y <= _emoteKeyHitY + _emoteKeyHitH);
			_chatKeyHovered = overChatKey;
			_micKeyHovered = overMicKey;
			_emoteKeyHovered = overEmoteBtn || overEmoteKey;

			if (FlxG.mouse.justPressed)
			{
				if (overChatKey)
				{
					_rebindingChatKey = !_rebindingChatKey;
					_rebindingMicKey = false;
					_rebindingEmoteKey = false;
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
					if (_rebindingChatKey)
						showNotice(tr('online_chat_rebind_tip', 'Press any key for Chat shortcut (ESC to cancel).'), OnlineUiKit.ACCENT_AMBER_TXT);
				}
				else if (overMicKey)
				{
					_rebindingMicKey = !_rebindingMicKey;
					_rebindingChatKey = false;
					_rebindingEmoteKey = false;
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
					if (_rebindingMicKey)
						showNotice(tr('online_mic_rebind_tip', 'Press any key for Mic toggle (ESC to cancel).'), OnlineUiKit.ACCENT_AMBER_TXT);
				}
				else if (overEmoteBtn)
				{
					_rebindingChatKey = false;
					_rebindingMicKey = false;
					_rebindingEmoteKey = false;
					PsychUIInputText.focusOn = null;
					openOrToggleEmoteWheel();
				}
				else if (overEmoteKey)
				{
					#if mobile
					openOrToggleEmoteWheel();
					#else
					_rebindingEmoteKey = !_rebindingEmoteKey;
					_rebindingChatKey = false;
					_rebindingMicKey = false;
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
					if (_rebindingEmoteKey)
						showNotice(tr('online_emote_rebind_tip', 'Press any key for Emote wheel (ESC to cancel).'), OnlineUiKit.ACCENT_AMBER_TXT);
					#end
				}
			}

			if (_rebindingChatKey)
			{
				var newKey:flixel.input.keyboard.FlxKey = FlxG.keys.firstJustPressed();
				if (newKey != flixel.input.keyboard.FlxKey.NONE)
				{
					_rebindingChatKey = false;
					if (newKey == flixel.input.keyboard.FlxKey.ESCAPE)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
					}
					else
					{
						if (ClientPrefs.keyBinds != null)
							ClientPrefs.keyBinds.set('online_chat', [newKey]);
						if (controls != null && controls.keyboardBinds != null)
							controls.keyboardBinds.set('online_chat', [newKey]);
						ClientPrefs.saveSettings();
						FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
						var boundLbl:String = (controls != null) ? controls.getOnlineChatKeyLabel() : Std.string(newKey);
						showNotice(tr('online_chat_rebind_done', 'Chat key bound to {1}.', [boundLbl]), OnlineUiKit.ACCENT_GREEN_TXT);
					}
				}
			}
			else if (_rebindingMicKey)
			{
				var newMicKey:flixel.input.keyboard.FlxKey = FlxG.keys.firstJustPressed();
				if (newMicKey != flixel.input.keyboard.FlxKey.NONE)
				{
					_rebindingMicKey = false;
					if (newMicKey == flixel.input.keyboard.FlxKey.ESCAPE)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
					}
					else
					{
						if (ClientPrefs.keyBinds != null)
							ClientPrefs.keyBinds.set('online_mic', [newMicKey]);
						if (controls != null && controls.keyboardBinds != null)
							controls.keyboardBinds.set('online_mic', [newMicKey]);
						ClientPrefs.saveSettings();
						FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
						var boundMicLbl:String = (controls != null) ? controls.getOnlineMicKeyLabel() : Std.string(newMicKey);
						showNotice(tr('online_mic_rebind_done', 'Mic key bound to {1}.', [boundMicLbl]), OnlineUiKit.ACCENT_GREEN_TXT);
					}
				}
			}
			else if (_rebindingEmoteKey)
			{
				var newEmoteKey:flixel.input.keyboard.FlxKey = FlxG.keys.firstJustPressed();
				if (newEmoteKey != flixel.input.keyboard.FlxKey.NONE)
				{
					_rebindingEmoteKey = false;
					if (newEmoteKey == flixel.input.keyboard.FlxKey.ESCAPE)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
					}
					else
					{
						if (ClientPrefs.keyBinds != null)
							ClientPrefs.keyBinds.set('online_emote', [newEmoteKey]);
						if (controls != null && controls.keyboardBinds != null)
							controls.keyboardBinds.set('online_emote', [newEmoteKey]);
						ClientPrefs.saveSettings();
						FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
						var boundEmoteLbl:String = (controls != null) ? controls.getOnlineEmoteKeyLabel() : Std.string(newEmoteKey);
						showNotice(tr('online_emote_rebind_done', 'Emote key bound to {1}.', [boundEmoteLbl]), OnlineUiKit.ACCENT_GREEN_TXT);
					}
				}
			}

			refreshChatHeaderKeycaps(overChatKey, overMicKey, _emoteKeyHovered);
		}

		// online chat (T), emote wheel (E), & holdable directional pose controls
		if (_focusChatNextFrame)
		{
			_focusChatNextFrame = false;
			releaseAllLocalLobbyPoses();
			if (chatField != null && chatField.input != null)
				PsychUIInputText.focusOn = chatField.input;
		}
		else if (!_rebindingChatKey && !_rebindingMicKey && !_rebindingEmoteKey && subState == null && PsychUIInputText.focusOn == null)
		{
			var wheelOpen:Bool = (emoteWheel != null && emoteWheel.isOpen);
			if (controls.ONLINE_EMOTE_P && !_settingsOpen && !_settingsChoiceOpen && !_asymOpen && !_emojiPickerOpen)
			{
				openOrToggleEmoteWheel();
			}
			else if (!wheelOpen && controls.ONLINE_CHAT_P && chatField != null && chatField.input != null)
			{
				releaseAllLocalLobbyPoses();
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				_focusChatNextFrame = true;
			}
			else if (!wheelOpen)
			{
				var shiftMiss:Bool = FlxG.keys.pressed.SHIFT;
				var localCoopLobby:Bool = online.LocalCoopManager.isActiveInRoom();
				if (localCoopLobby)
					online.LocalCoopManager.pollFrame();
				var p1LobbyPad:Int = localCoopLobby ? online.LocalCoopManager.p1Device : -1;
				var p1LobbyUsesPad:Bool = online.LocalCoopManager.isDeviceGamepad(p1LobbyPad);
				var p1LobbyKbOnly = localCoopLobby && !p1LobbyUsesPad;
				var lobbyKeys:Array<String> = ['note_left', 'note_down', 'note_up', 'note_right'];
				var dirJustPressed:Array<Bool> = [
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadJustPressed(p1LobbyPad, 0) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardJustPressed(lobbyKeys[0]) : controls.NOTE_LEFT_P),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadJustPressed(p1LobbyPad, 1) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardJustPressed(lobbyKeys[1]) : controls.NOTE_DOWN_P),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadJustPressed(p1LobbyPad, 2) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardJustPressed(lobbyKeys[2]) : controls.NOTE_UP_P),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadJustPressed(p1LobbyPad, 3) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardJustPressed(lobbyKeys[3]) : controls.NOTE_RIGHT_P)
				];
				var dirHeld:Array<Bool> = [
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadPressed(p1LobbyPad, 0) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardPressed(lobbyKeys[0]) : controls.NOTE_LEFT),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadPressed(p1LobbyPad, 1) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardPressed(lobbyKeys[1]) : controls.NOTE_DOWN),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadPressed(p1LobbyPad, 2) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardPressed(lobbyKeys[2]) : controls.NOTE_UP),
					p1LobbyUsesPad ? online.LocalCoopManager.isGamepadPressed(p1LobbyPad, 3) : (p1LobbyKbOnly ? online.LocalCoopManager.isP1KeyboardPressed(lobbyKeys[3]) : controls.NOTE_RIGHT)
				];
				for (d in 0...4)
				{
					if (dirJustPressed[d] || (dirHeld[d] && !_lobbyKeyHeld[d]))
					{
						_lobbyKeyHeld[d] = true;
						pressLocalLobbyPose(d, shiftMiss);
					}
					else if (!dirHeld[d] && _lobbyKeyHeld[d])
					{
						_lobbyKeyHeld[d] = false;
						releaseLocalLobbyPose(d);
					}
				}
				if (localCoopLobby)
				{
					for (d in 0...4)
					{
						if (online.LocalCoopManager.isP2JustPressed(d))
							playLobbyPose(online.LocalCoopManager.LOCAL_P2_ID, d, false, false, false);
					}
				}
				if (_lobbyHeldPoseStack.length > 0)
				{
					_lobbyHoldElapsed += elapsed;
					if (_lobbyHoldElapsed >= 2.8)
					{
						_lobbyHoldElapsed = 0.0;
						var curHoldDir:Int = _lobbyHeldPoseStack[_lobbyHeldPoseStack.length - 1];
						var myActor = stageActors.get(OnlineManager.myId);
						if (myActor != null) myActor.holdTimeout = 6.0;
						OnlineManager.sendLobbyPose(curHoldDir, true);
					}
				}
			}
		}
		else if (_lobbyHeldPoseStack.length > 0)
		{
			releaseAllLocalLobbyPoses();
		}

		#if mobile
		var wheelOpenMob:Bool = (emoteWheel != null && emoteWheel.isOpen);
		if (_lobbyHitboxEnabled && !wheelOpenMob && subState == null && PsychUIInputText.focusOn == null && _lobbyHitboxLanes != null)
		{
			var laneCounts:Array<Int> = [0, 0, 0, 0];
			var laneJust:Array<Bool> = [false, false, false, false];
			#if FLX_TOUCH
			for (t in FlxG.touches.list)
			{
				if (t == null || (!t.pressed && !t.justPressed)) continue;
				var tp = t.getScreenPosition(camUI, _mouseUiPt);
				for (d in 0..._lobbyHitboxLanes.length)
				{
					var ln = _lobbyHitboxLanes[d];
					if (tp.x >= ln.x && tp.x < ln.x + ln.w && tp.y >= ln.y && tp.y <= ln.y + ln.h)
					{
						laneCounts[d]++;
						if (t.justPressed) laneJust[d] = true;
						ln.flash = 1.0;
						break;
					}
				}
			}
			#end
			// 2 fingers touching the same hitbox lane = miss pose + miss sound
			var triggeredTwoFingerMiss = false;
			for (d in 0...4)
			{
				if (laneCounts[d] >= 2 && laneJust[d])
				{
					triggeredTwoFingerMiss = true;
					pressLocalLobbyPose(d, true);
					break;
				}
			}
			var touchedDir = -1;
			if (!triggeredTwoFingerMiss)
			{
				for (d in 0...4)
				{
					if (laneCounts[d] == 1)
					{
						touchedDir = d;
						break;
					}
				}
				if (touchedDir < 0 && FlxG.mouse.pressed)
				{
					var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
					for (d in 0..._lobbyHitboxLanes.length)
					{
						var ln = _lobbyHitboxLanes[d];
						if (mp.x >= ln.x && mp.x < ln.x + ln.w && mp.y >= ln.y && mp.y <= ln.y + ln.h)
						{
							touchedDir = d;
							ln.flash = 1.0;
							break;
						}
					}
				}
			}
			if (!triggeredTwoFingerMiss && touchedDir != _lobbyMobileHeldDir)
			{
				if (_lobbyMobileHeldDir >= 0)
					releaseLocalLobbyPose(_lobbyMobileHeldDir);
				_lobbyMobileHeldDir = touchedDir;
				if (touchedDir >= 0)
					pressLocalLobbyPose(touchedDir, false);
			}
			for (d in 0..._lobbyHitboxLanes.length)
			{
				var ln = _lobbyHitboxLanes[d];
				if (d == _lobbyMobileHeldDir)
				{
					ln.bg.alpha = 0.88;
				}
				else if (ln.flash > 0)
				{
					ln.flash = Math.max(0, ln.flash - elapsed * 4.5);
					ln.bg.alpha = 0.45 + ln.flash * 0.45;
				}
			}
		}
		else if (_lobbyMobileHeldDir >= 0)
		{
			releaseLocalLobbyPose(_lobbyMobileHeldDir);
			_lobbyMobileHeldDir = -1;
		}
		#end

		// dynamically track the speaker's nameplate in camUI so bubbles stay pinned above their head even when panning/zooming camStage
		var expiredBubbles:Array<String> = null;
		for (ownerKey => bub in _chatBubbles)
		{
			bub.life += elapsed;
			var alphaVal = 1.0;
			var dy = 0.0;
			if (bub.life < 0.16)
			{
				var p = bub.life / 0.16;
				var easeP:Float = 1.0 - (1.0 - p) * (1.0 - p);
				alphaVal = easeP;
				dy = (1.0 - easeP) * 8.0;
			}
			else if (bub.life > bub.maxLife - 0.55)
			{
				var fadeP = Math.min(1.0, (bub.life - (bub.maxLife - 0.55)) / 0.55);
				alphaVal = Math.max(0.0, 1.0 - fadeP);
				dy = -fadeP * 10.0;
			}
			if (bub.isAnchored)
			{
				var actor:LobbyStageActor = stageActors.get(bub.ownerId);
				if (actor != null && actor.plateBg != null)
				{
					var cX = actor.plateBg.x + actor.plateBg.width * 0.5;
					var aBotY:Float = ((actor.pingBg != null && actor.pingBg.visible) ? actor.pingBg.y : actor.plateBg.y) - 6;
					bub.baseX = Math.max(8, Math.min(FlxG.width - bub.bubW - 8, Math.round(cX - bub.bubW * 0.5)));
					bub.baseY = Math.max(52, Math.round(aBotY - bub.bubH));
				}
			}
			var bx:Float = bub.baseX;
			var by:Float = bub.baseY + dy;
			if (bub.bg != null) { bub.bg.x = bx; bub.bg.y = by; bub.bg.alpha = alphaVal; }
			if (bub.tail != null) { bub.tail.x = bx + bub.tailOffX; bub.tail.y = by + bub.tailOffY; bub.tail.alpha = alphaVal; }
			if (bub.txt != null) { bub.txt.x = bx + bub.txtOffX; bub.txt.y = by + bub.txtOffY; bub.txt.alpha = alphaVal; }
			if (bub.emojis != null && bub.emojiOffXs != null && bub.emojiOffYs != null)
			{
				for (ei in 0...bub.emojis.length)
				{
					var es = bub.emojis[ei];
					if (es != null)
					{
						es.x = bx + bub.emojiOffXs[ei];
						es.y = by + bub.emojiOffYs[ei];
						es.alpha = alphaVal;
					}
				}
			}
			if (bub.life >= bub.maxLife)
			{
				if (expiredBubbles == null) expiredBubbles = [];
				expiredBubbles.push(ownerKey);
			}
		}
		if (expiredBubbles != null)
		{
			for (ek in expiredBubbles) removeChatBubble(ek);
		}

		if (_joinParticles.length > 0)
		{
			var pi:Int = _joinParticles.length - 1;
			while (pi >= 0)
			{
				var pt = _joinParticles[pi];
				pt.life += elapsed;
				var t = Math.min(1.0, pt.life / Math.max(0.01, pt.maxLife));
				if (pt.spr != null)
				{
					pt.vy += pt.gravity * elapsed;
					pt.spr.x += pt.vx * elapsed;
					pt.spr.y += pt.vy * elapsed;
					var sc:Float = pt.startScale + (pt.endScale - pt.startScale) * t;
					pt.spr.scale.set(sc, sc);
					pt.spr.alpha = (pt.isRing ? 0.72 : 1.0) * (1.0 - t);
				}
				if (pt.txt != null)
				{
					pt.txt.y += pt.vy * elapsed;
					pt.txt.alpha = (t < 0.7) ? 1.0 : ((1.0 - t) / 0.3);
				}
				if (pt.life >= pt.maxLife)
				{
					if (pt.spr != null) { joinFxGroup.remove(pt.spr, true); pt.spr.destroy(); }
					if (pt.txt != null) { joinFxGroup.remove(pt.txt, true); pt.txt.destroy(); }
					_joinParticles.splice(pi, 1);
				}
				pi--;
			}
		}

		if (_djToastTimer > 0)
		{
			_djToastTimer -= elapsed;
			var alphaVal:Float = (_djToastTimer < 0.45) ? Math.max(0.0, _djToastTimer / 0.45) : 1.0;
			if (djToastBg != null) djToastBg.alpha = alphaVal;
			if (djToastTxt != null) djToastTxt.alpha = alphaVal;
			if (_djToastTimer <= 0)
			{
				if (djToastBg != null) { remove(djToastBg, true); djToastBg.destroy(); djToastBg = null; }
				if (djToastTxt != null) { remove(djToastTxt, true); djToastTxt.destroy(); djToastTxt = null; }
			}
		}

		updateCharacterDragAndPositions(elapsed);
		updateVoiceChatVisuals(elapsed);

		online.competitive.CompetitiveClient.pollMainCallbacks();
		var pendingRankPop = online.competitive.CompetitiveClient.pendingPopup;
		if (pendingRankPop != null && !pendingRankPop.submitting)
		{
			online.competitive.CompetitiveClient.pendingPopup = null;
			if (pendingRankPop.ranked)
			{
				if (pendingRankPop.totalPoints > 0 && OnlineManager.room != null && OnlineManager.room.members != null)
				{
					for (m in OnlineManager.room.members)
					{
						if (m != null && m.id == OnlineManager.myId)
						{
							if (m.globalFP == null || pendingRankPop.totalPoints > m.globalFP)
								m.globalFP = pendingRankPop.totalPoints;
							break;
						}
					}
				}
				var gFP:Int = Math.floor(pendingRankPop.gainedPoints);
				var gRk:Int = pendingRankPop.climbedRanks;
				if (gFP > 0 || gRk > 0)
				{
					if (_gainToast != null)
					{
						remove(_gainToast, true);
						_gainToast.destroy();
						_gainToast = null;
					}
					var selfToast:online.competitive.FreeplayGainToast = null;
					selfToast = new online.competitive.FreeplayGainToast(gFP, gRk, function() {
						if (_gainToast == selfToast)
						{
							remove(selfToast, true);
							selfToast.destroy();
							_gainToast = null;
						}
					});
					selfToast.cameras = [camUI];
					_gainToast = selfToast;
					add(selfToast);
				}
			}
		}

		if (_noticeTimer > 0)
		{
			_noticeTimer -= elapsed;
			if (_noticeTimer <= 0 && noticeTxt != null)
			{
				noticeTxt.text = '';
				if (noticeBg != null) noticeBg.visible = false;
			}
		}

		if (_pendingInitialStageBuild)
		{
			_pendingInitialStageBuild = false;
			syncSongStageBackground();
			if (!_usingSongStageBg)
				buildRandomLobbyStageAsync(-1);
		}
		else
		{
			if (_stageRetryPendingKey.length > 0 && !_usingSongStageBg)
			{
				_stageRetryTimer -= elapsed;
				if (_stageRetryTimer <= 0.0)
				{
					_stageRetryPendingKey = '';
					_activeSongStageKey = '';
				}
			}
			syncSongStageBackground();
			if (!_usingSongStageBg && OnlineManager.room != null && OnlineManager.room.lobbyStageIdx != null && OnlineManager.room.lobbyStageIdx >= 0)
			{
				var wantStage:Int = OnlineManager.room.lobbyStageIdx % LOBBY_STAGE_NAMES.length;
				if (_curLobbyStageIdx != wantStage)
					buildRandomLobbyStageAsync(wantStage);
			}
		}
		if (_pendingSpawnQueue.length > 0)
		{
			try { spawnOnePlannedActor(_pendingSpawnQueue.shift()); } catch (e:Dynamic) { trace('[OnlineRoomState] spawnOnePlannedActor error: $e'); }
		}

		_uiTick += elapsed;
		if (_charRefreshCooldown > 0) _charRefreshCooldown -= elapsed;
		if (_uiTick >= 0.15)
		{
			_uiTick = 0;
			try { refreshProgressBar(); } catch (e:Dynamic) { trace('[OnlineRoomState] refreshProgressBar error: $e'); }
			if (_pendingCharRefresh && !_stagePrepRunning && _charRefreshCooldown <= 0)
			{
				_pendingCharRefresh = false;
				_charRefreshCooldown = 0.55;
				_stageRosterSig = '';
				try { rebuildLobbyStageChars(); } catch (e:Dynamic) { trace('[OnlineRoomState] rebuildLobbyStageChars error: $e'); }
			}
		}

		if (chatField != null && chatField.isFocused() && FlxG.keys.justPressed.ENTER)
		{
			sendChatNow();
		}

		if (subState == null && PsychUIInputText.focusOn == null && !Controls.isBackSuppressed() && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
		{
			if (emoteWheel != null && emoteWheel.isOpen)
			{
				FlxG.sound.play(Paths.sound('cancelMenu', false), 0.35);
				emoteWheel.close();
			}
			else if (charCtxGroup != null && charCtxGroup.visible)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				closePlayerContextMenu();
			}
			else if (_rosterOpen)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				setRosterDrawerOpen(false);
			}
			else if (_asymOpen)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				setAsymPromptOpen(false);
			}
			else if (_settingsChoiceOpen)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				setSettingsChoiceOpen(false);
			}
			else if (_emojiPickerOpen)
			{
				setEmojiPickerOpen(false);
			}
			else if (_settingsOpen)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				setSettingsDrawerOpen(false);
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu', false));
				restoreMenuMusic();
				OnlineManager.leaveRoom();
				MusicBeatState.switchState(new OnlineMenuState());
			}
		}
		var _dbgEnd:Float = haxe.Timer.stamp();
		var _dbgInMs:Int = Math.round((_dbgEnd - _dbgT0) * 1000);
		if (_dbgOutMs >= 80 || _dbgInMs >= 50)
			OnlineManager.logFreeze('ONL:STALL', 'out=' + _dbgOutMs + 'ms in=' + _dbgInMs + 'ms up=' + _dbgUpMs + ' av=' + _dbgAvMs + ' sup=' + _dbgSupMs + ' ui=' + _dbgUiMs + ' sub=' + (subState != null));
		_dbgLastUpdEnd = _dbgEnd;
	}

	function cancelStageCamTween()
	{
		if (_stageCamTween != null)
		{
			try _stageCamTween.cancel() catch (_:Dynamic) {}
			_stageCamTween = null;
		}
	}

	function applyStageCameraBase(baseX:Float, baseY:Float, baseZoom:Float, resetUserPan:Bool = false, animateTransition:Bool = false)
	{
		if (camStage == null) return;
		cancelStageCamTween();
		var prevHeads:Map<String, {x:Float, y:Float}> = captureActorOverlayScreenPositions();
		_stageCamBaseX = baseX;
		_stageCamBaseY = baseY;
		_stageCamBaseZoom = baseZoom;
		if (resetUserPan)
		{
			_stageCamPanX = 0.0;
			_stageCamPanY = 0.0;
			_stageCamTargetPanX = 0.0;
			_stageCamTargetPanY = 0.0;
			_stageCamZoomMult = 1.0;
			_stageCamTargetZoomMult = 1.0;
			_panningStageCam = false;
			_panTouchId = -1;
		}
		var targetZoom:Float = _stageCamBaseZoom * _stageCamZoomMult;
		var targetX:Float = _stageCamBaseX + _stageCamPanX;
		var targetY:Float = _stageCamBaseY + _stageCamPanY;

		if (animateTransition && !ClientPrefs.data.reduceMotion)
		{
			var startZoom:Float = _stageCamInitialized ? camStage.zoom : Math.max(0.24, targetZoom * 0.90);
			var startX:Float = _stageCamInitialized ? camStage.scroll.x : targetX;
			var startY:Float = _stageCamInitialized ? camStage.scroll.y : targetY;
			_stageCamInitialized = true;
			_stageCamTweenState.x = startX;
			_stageCamTweenState.y = startY;
			_stageCamTweenState.zoom = startZoom;
			camStage.zoom = startZoom;
			camStage.scroll.set(startX, startY);
			shiftActorOverlaysAfterCameraChange(prevHeads);
			_stageCamTween = FlxTween.tween(_stageCamTweenState, {x: targetX, y: targetY, zoom: targetZoom}, 0.50, {
				ease: FlxEase.quartOut,
				onUpdate: function(_)
				{
					if (camStage == null || !_stateAlive) return;
					var stepHeads = captureActorOverlayScreenPositions();
					camStage.zoom = _stageCamTweenState.zoom;
					camStage.scroll.set(_stageCamTweenState.x, _stageCamTweenState.y);
					shiftActorOverlaysAfterCameraChange(stepHeads);
				},
				onComplete: function(_)
				{
					_stageCamTween = null;
					_blurDirty = true;
					_blurForceCapture = true;
					_blurSettleTimer = 0.05;
				}
			});
			return;
		}

		_stageCamInitialized = true;
		camStage.zoom = targetZoom;
		camStage.scroll.set(targetX, targetY);
		shiftActorOverlaysAfterCameraChange(prevHeads);
		_blurDirty = true;
		_blurForceCapture = true;
		if (_blurSettleTimer < 0.05) _blurSettleTimer = 0.05;
	}

	function captureActorOverlayScreenPositions():Map<String, {x:Float, y:Float}>
	{
		var out:Map<String, {x:Float, y:Float}> = new Map();
		for (pid => actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			var wx:Float = actor.char.x + (actor.bounds != null ? (actor.bounds.left + actor.bounds.right) * 0.5 : actor.char.width * 0.5);
			var wy:Float = actor.char.y + (actor.bounds != null ? actor.bounds.top : 0.0);
			out.set(pid, {x: worldToScreenX(wx, 1.0), y: worldToScreenY(wy, 1.0)});
		}
		return out;
	}

	function shiftActorOverlaysAfterCameraChange(prevHeads:Map<String, {x:Float, y:Float}>)
	{
		if (prevHeads == null) return;
		var targetCardScale:Float = Math.max(0.58, Math.min(1.0, _stageCamZoomMult));
		for (pid => actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			var prev = prevHeads.get(pid);
			if (prev == null) continue;
			var wx:Float = actor.char.x + (actor.bounds != null ? (actor.bounds.left + actor.bounds.right) * 0.5 : actor.char.width * 0.5);
			var wy:Float = actor.char.y + (actor.bounds != null ? actor.bounds.top : 0.0);
			var dSx:Float = worldToScreenX(wx, 1.0) - prev.x;
			var dSy:Float = worldToScreenY(wy, 1.0) - prev.y;
			if (Math.abs(dSx) >= 0.01 || Math.abs(dSy) >= 0.01)
			{
				if (actor.plateBg != null) { actor.plateBg.x += dSx; actor.plateBg.y += dSy; }
				if (actor.plateTxt != null) { actor.plateTxt.x += dSx; actor.plateTxt.y += dSy; }
				if (actor.plateAvatar != null) { actor.plateAvatar.x += dSx; actor.plateAvatar.y += dSy; }
				if (actor.plateAvatarIcon != null) { actor.plateAvatarIcon.x += dSx; actor.plateAvatarIcon.y += dSy; }
				if (actor.plateStatusTxt != null) { actor.plateStatusTxt.x += dSx; actor.plateStatusTxt.y += dSy; }
				if (actor.pingBg != null) { actor.pingBg.x += dSx; actor.pingBg.y += dSy; }
				if (actor.pingIcon != null) { actor.pingIcon.x += dSx; actor.pingIcon.y += dSy; }
				if (actor.pingTxt != null) { actor.pingTxt.x += dSx; actor.pingTxt.y += dSy; }
				if (actor.dlBarBg != null) { actor.dlBarBg.x += dSx; actor.dlBarBg.y += dSy; }
				if (actor.dlBarFill != null) { actor.dlBarFill.x += dSx; actor.dlBarFill.y += dSy; }
				if (actor.dlBarTxt != null) { actor.dlBarTxt.x += dSx; actor.dlBarTxt.y += dSy; }
				if (Math.abs(dSx) >= 0.1 || Math.abs(dSy) >= 0.1)
				{
					_blurDirty = true;
					_blurSettleTimer = 0.20;
				}
			}
			// Scale floating card proportionally when zooming out so it never swallows the character
			if (actor.plateBg != null)
			{
				var prevS:Float = _cardZoomScales.exists(pid) ? _cardZoomScales.get(pid) : 1.0;
				if (Math.abs(targetCardScale - prevS) > 0.005)
				{
					var ratio:Float = targetCardScale / prevS;
					var baseH:Float = (actor.plateBg.frameHeight > 0) ? actor.plateBg.frameHeight : actor.plateBg.height;
					var ax:Float = actor.plateBg.x + actor.plateBg.origin.x;
					var ay:Float = actor.plateBg.y + actor.plateBg.origin.y + (baseH * 0.5 * prevS);
					inline function scaleCardPart(sp:FlxSprite):Void
					{
						if (sp == null) return;
						var px = sp.x + sp.origin.x;
						var py = sp.y + sp.origin.y;
						sp.x = (ax + (px - ax) * ratio) - sp.origin.x;
						sp.y = (ay + (py - ay) * ratio) - sp.origin.y;
						sp.scale.set(sp.scale.x * ratio, sp.scale.y * ratio);
					}
					scaleCardPart(actor.plateBg);
					scaleCardPart(actor.plateTxt);
					scaleCardPart(actor.plateAvatar);
					scaleCardPart(actor.plateAvatarIcon);
					scaleCardPart(actor.plateStatusTxt);
					scaleCardPart(actor.pingBg);
					scaleCardPart(actor.pingIcon);
					scaleCardPart(actor.pingTxt);
					scaleCardPart(actor.dlBarBg);
					scaleCardPart(actor.dlBarFill);
					scaleCardPart(actor.dlBarTxt);
					_cardZoomScales.set(pid, targetCardScale);
					_blurDirty = true;
					_blurSettleTimer = 0.22;
				}
			}
		}
	}

	function updateStageCameraControls(elapsed:Float)
	{
		if (camStage == null || subState != null) return;

		var canInteract:Bool = (!_settingsOpen && !_settingsChoiceOpen && !_asymOpen && !_emojiPickerOpen && PsychUIInputText.focusOn == null);

		// two-finger pinch-to-zoom on mobile/touchscreens over the live stage viewport
		#if FLX_TOUCH
		if (canInteract)
		{
			var stageTouches:Array<flixel.input.touch.FlxTouch> = [];
			for (t in FlxG.touches.list)
			{
				if (t != null && t.pressed)
				{
					var tp = t.getScreenPosition(camUI);
					if (tp.y > 62 && tp.y < _dockY)
						stageTouches.push(t);
				}
			}
			if (stageTouches.length >= 2)
			{
				var p0 = stageTouches[0].getScreenPosition(camUI);
				var p1 = stageTouches[1].getScreenPosition(camUI);
				var dist = Math.sqrt((p1.x - p0.x) * (p1.x - p0.x) + (p1.y - p0.y) * (p1.y - p0.y));
				if (!_pinchingStageCam)
				{
					_pinchingStageCam = true;
					_panningStageCam = false;
					_panTouchId = -1;
					_draggingMyChar = false;
					_dragTouchId = -1;
					_pinchStartDist = Math.max(24.0, dist);
					_pinchInitZoomMult = _stageCamTargetZoomMult;
				}
				else if (_pinchStartDist > 10.0)
				{
					var ratio = dist / _pinchStartDist;
					_stageCamTargetZoomMult = Math.max(0.55, Math.min(1.85, _pinchInitZoomMult * ratio));
				}
			}
			else if (_pinchingStageCam)
			{
				_pinchingStageCam = false;
			}
		}
		else
		{
			_pinchingStageCam = false;
		}
		#end
		// right-click or middle-click drag anywhere on the stage also pans the camera (like stage editor)
		#if (!mobile && FLX_MOUSE)
		if (canInteract && !_panningStageCam && !_draggingMyChar && (FlxG.mouse.justPressedRight || FlxG.mouse.justPressedMiddle))
		{
			var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
			if (mp.y > 62 && mp.y < _dockY)
			{
				_panningStageCam = true;
				_panTouchId = -1;
				_panStartUIX = mp.x;
				_panStartUIY = mp.y;
				_panInitX = _stageCamTargetPanX;
				_panInitY = _stageCamTargetPanY;
			}
		}
		#end

		if (_panningStageCam)
		{
			var stillDown = false;
			var curX:Float = _panStartUIX;
			var curY:Float = _panStartUIY;
			#if FLX_TOUCH
			if (_panTouchId >= 0)
			{
				for (t in FlxG.touches.list)
				{
					if (t != null && t.touchPointID == _panTouchId && t.pressed)
					{
						var tp = t.getScreenPosition(camUI);
						curX = tp.x;
						curY = tp.y;
						stillDown = true;
						break;
					}
				}
			}
			#end
			if (!stillDown && _panTouchId < 0 && (FlxG.mouse.pressed #if (!mobile && FLX_MOUSE) || FlxG.mouse.pressedRight || FlxG.mouse.pressedMiddle #end))
			{
				var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
				curX = mp.x;
				curY = mp.y;
				stillDown = true;
			}

			if (stillDown)
			{
				var zoomDiv = Math.max(0.25, camStage.zoom);
				_stageCamTargetPanX = Math.max(-1100.0, Math.min(1100.0, _panInitX - (curX - _panStartUIX) / zoomDiv));
				_stageCamTargetPanY = Math.max(-650.0, Math.min(650.0, _panInitY - (curY - _panStartUIY) / zoomDiv));
			}
			else
			{
				_panningStageCam = false;
				_panTouchId = -1;
			}
		}

		// mouse wheel zooms the stage when pointer is over the stage viewport
		if (canInteract && FlxG.mouse.wheel != 0)
		{
			var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
			var inChat = (_chatBoxW > 0 && _chatBoxH > 0 && mp.x >= _chatBoxX && mp.x <= _chatBoxX + _chatBoxW && mp.y >= _chatBoxY && mp.y <= _chatBoxY + _chatBoxH);
			if (!inChat && mp.y > 62 && mp.y < _dockY)
			{
				cancelStageCamTween();
				_stageCamTargetZoomMult = Math.max(0.55, Math.min(1.85, _stageCamTargetZoomMult + (FlxG.mouse.wheel > 0 ? 0.09 : -0.09)));
			}
		}

		// press R (when not typing) to reset camera pan & zoom
		if (canInteract && !_rebindingChatKey && !_rebindingMicKey && FlxG.keys.justPressed.R)
		{
			_stageCamTargetPanX = 0.0;
			_stageCamTargetPanY = 0.0;
			_stageCamTargetZoomMult = 1.0;
		}

		#if desktop
		if (canInteract && !_rebindingChatKey && !_rebindingMicKey && subState == null && (OnlineManager.room == null || OnlineManager.room.allowSkins) && FlxG.keys.justPressed.TAB)
		{
			PsychUIInputText.focusOn = null;
			setSettingsDrawerOpen(false);
			setRosterDrawerOpen(false);
			closePlayerContextMenu();
			OnlineManager.setPickingSkin(true);
			openSubState(new OnlineCharacterSelectSubState(function(_)
			{
				backend.ui.MiuixUI.consumePointerClick(0.24);
				OnlineManager.setPickingSkin(false);
				_stageRosterSig = '';
				refreshUI();
			}));
		}
		#end

		var camLerp = Math.min(1.0, elapsed * 14.0);
		var nextPanX:Float = _stageCamPanX + (_stageCamTargetPanX - _stageCamPanX) * camLerp;
		var nextPanY:Float = _stageCamPanY + (_stageCamTargetPanY - _stageCamPanY) * camLerp;
		var nextZoomMult:Float = _stageCamZoomMult + (_stageCamTargetZoomMult - _stageCamZoomMult) * camLerp;
		if (Math.abs(nextPanX - _stageCamTargetPanX) < 0.25) nextPanX = _stageCamTargetPanX;
		if (Math.abs(nextPanY - _stageCamTargetPanY) < 0.25) nextPanY = _stageCamTargetPanY;
		if (Math.abs(nextZoomMult - _stageCamTargetZoomMult) < 0.002) nextZoomMult = _stageCamTargetZoomMult;

		if (Math.abs(nextPanX - _stageCamPanX) > 0.01 || Math.abs(nextPanY - _stageCamPanY) > 0.01 || Math.abs(nextZoomMult - _stageCamZoomMult) > 0.0005)
		{
			cancelStageCamTween();
			var prevHeads = captureActorOverlayScreenPositions();
			var movedCam:Bool = (Math.abs(nextPanX - _stageCamPanX) >= 0.1 || Math.abs(nextPanY - _stageCamPanY) >= 0.1 || Math.abs(nextZoomMult - _stageCamZoomMult) >= 0.002);
			_stageCamPanX = nextPanX;
			_stageCamPanY = nextPanY;
			_stageCamZoomMult = nextZoomMult;
			camStage.zoom = _stageCamBaseZoom * _stageCamZoomMult;
			camStage.scroll.set(_stageCamBaseX + _stageCamPanX, _stageCamBaseY + _stageCamPanY);
			shiftActorOverlaysAfterCameraChange(prevHeads);
			if (movedCam)
			{
				_blurDirty = true;
				_blurForceCapture = true;
				_blurSettleTimer = 0.20; // wait until pan/zoom settles before one clean blur refresh (flat 144 FPS while moving!)
			}
		}
		if (_blurSettleTimer > 0.0) _blurSettleTimer -= elapsed;
		if (_blurCooldown > 0.0) _blurCooldown -= elapsed;
		if (_blurDirty && _blurSettleTimer <= 0.0 && _blurCooldown <= 0.0)
		{
			var forceCap = _blurForceCapture;
			_blurDirty = false;
			_blurForceCapture = false;
			_blurCooldown = 0.28;
			refreshAllNameplateFrostedGlass(forceCap);
		}
	}

	function resetMyCharPosition()
	{
		if (OnlineManager.myId == null) return;
		FlxG.sound.play(Paths.sound('scrollMenu', false), 0.5);
		_draggingMyChar = false;
		_dragTouchId = -1;
		_actorDragTargets.set(OnlineManager.myId, {ox: 0.0, oy: 0.0});
		OnlineManager.lobbyCharOffsets.remove(OnlineManager.myId);
		_dragLastSentOx = 0.0;
		_dragLastSentOy = 0.0;
		_dragLastSendAt = haxe.Timer.stamp();
		OnlineManager.sendLobbyMove(0.0, 0.0);
		if (_resetCharPosBtn != null)
		{
			_resetCharPosBtn.visible = false;
			_resetCharPosBtn.active = false;
		}
	}

	function updateCharacterDragAndPositions(elapsed:Float)
	{
		updateStageCameraControls(elapsed);
		if (_draggingMyChar)
		{
			var stillDown = false;
			var curX:Float = _dragStartUIX;
			var curY:Float = _dragStartUIY;
			#if FLX_TOUCH
			if (_dragTouchId >= 0)
			{
				for (t in FlxG.touches.list)
				{
					if (t != null && t.touchPointID == _dragTouchId && t.pressed)
					{
						var tp = t.getScreenPosition(camUI);
						curX = tp.x;
						curY = tp.y;
						stillDown = true;
						break;
					}
				}
			}
			#end
			if (!stillDown && _dragTouchId < 0 && FlxG.mouse.pressed)
			{
				var mp = FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
				curX = mp.x;
				curY = mp.y;
				stillDown = true;
			}

			var now:Float = haxe.Timer.stamp();
			if (stillDown)
			{
				var zoomDiv:Float = (camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM;
				var activeCount:Int = OnlineManager.getActivePlayers().length;
				var dragMult:Float = (activeCount >= 5) ? 1.90 : ((activeCount >= 3) ? 1.50 : 1.0);
				var limX = Math.min(410.0, MAX_CHAR_DRAG_X * dragMult);
				var limY = Math.min(230.0, MAX_CHAR_DRAG_Y * dragMult);
				var newOx:Float = Math.round(Math.max(-limX, Math.min(limX, _dragInitOx + (curX - _dragStartUIX) / zoomDiv)));
				var newOy:Float = Math.round(Math.max(-limY, Math.min(limY, _dragInitOy + (curY - _dragStartUIY) / zoomDiv)));
				if (OnlineManager.myId != null)
				{
					_actorDragTargets.set(OnlineManager.myId, {ox: newOx, oy: newOy});
					OnlineManager.lobbyCharOffsets.set(OnlineManager.myId, {ox: newOx, oy: newOy});
				}
				// bandwidth-friendly throttle: receivers lerp at 60 FPS with minimal Render traffic
				if ((now - _dragLastSendAt) >= 0.16 && (Math.abs(newOx - _dragLastSentOx) >= 3.0 || Math.abs(newOy - _dragLastSentOy) >= 3.0))
				{
					_dragLastSendAt = now;
					_dragLastSentOx = newOx;
					_dragLastSentOy = newOy;
					OnlineManager.sendLobbyMove(newOx, newOy);
				}
			}
			else
			{
				// on release, keep the final dragged offset instead of resetting to _dragStartUIX
				var finalT = (OnlineManager.myId != null) ? _actorDragTargets.get(OnlineManager.myId) : null;
				if (finalT != null && (Math.abs(finalT.ox - _dragLastSentOx) >= 0.5 || Math.abs(finalT.oy - _dragLastSentOy) >= 0.5))
				{
					_dragLastSentOx = finalT.ox;
					_dragLastSentOy = finalT.oy;
					OnlineManager.sendLobbyMove(finalT.ox, finalT.oy);
				}
				_draggingMyChar = false;
				_dragTouchId = -1;
			}
		}

		var lerpK = Math.min(1.0, elapsed * 16.0);
		var curZoom:Float = (camStage != null && camStage.zoom > 0.1) ? camStage.zoom : STAGE_ZOOM;
		for (pid => actor in stageActors)
		{
			if (actor == null || actor.char == null) continue;
			var tgt = _actorDragTargets.get(pid);
			var tx:Float = (tgt != null) ? tgt.ox : 0.0;
			var ty:Float = (tgt != null) ? tgt.oy : 0.0;
			if (Math.abs(actor.dragOx - tx) > 0.05 || Math.abs(actor.dragOy - ty) > 0.05)
			{
				var prevOx:Float = actor.dragOx;
				var prevOy:Float = actor.dragOy;
				actor.dragOx += (tx - actor.dragOx) * lerpK;
				actor.dragOy += (ty - actor.dragOy) * lerpK;
				if (Math.abs(actor.dragOx - tx) < 0.25) actor.dragOx = tx;
				if (Math.abs(actor.dragOy - ty) < 0.25) actor.dragOy = ty;

				var dWx:Float = actor.dragOx - prevOx;
				var dWy:Float = actor.dragOy - prevOy;
				actor.char.x += dWx;
				actor.char.y += dWy;

				var dSx:Float = dWx * curZoom;
				var dSy:Float = dWy * curZoom;
				if (actor.plateBg != null) { actor.plateBg.x += dSx; actor.plateBg.y += dSy; }
				if (actor.plateTxt != null) { actor.plateTxt.x += dSx; actor.plateTxt.y += dSy; }
				if (actor.plateAvatar != null) { actor.plateAvatar.x += dSx; actor.plateAvatar.y += dSy; }
				if (actor.plateAvatarIcon != null) { actor.plateAvatarIcon.x += dSx; actor.plateAvatarIcon.y += dSy; }
				if (actor.plateStatusTxt != null) { actor.plateStatusTxt.x += dSx; actor.plateStatusTxt.y += dSy; }
				if (actor.pingBg != null) { actor.pingBg.x += dSx; actor.pingBg.y += dSy; }
				if (actor.pingIcon != null) { actor.pingIcon.x += dSx; actor.pingIcon.y += dSy; }
				if (actor.pingTxt != null) { actor.pingTxt.x += dSx; actor.pingTxt.y += dSy; }
				if (actor.dlBarBg != null) { actor.dlBarBg.x += dSx; actor.dlBarBg.y += dSy; }
				if (actor.dlBarFill != null) { actor.dlBarFill.x += dSx; actor.dlBarFill.y += dSy; }
				if (actor.dlBarTxt != null) { actor.dlBarTxt.x += dSx; actor.dlBarTxt.y += dSy; }
				if (Math.abs(dSx) >= 0.1 || Math.abs(dSy) >= 0.1)
				{
					_blurDirty = true;
					_blurSettleTimer = 0.20;
				}
			}
		}

		if (_resetCharPosBtn != null)
		{
			var myTgt = (OnlineManager.myId != null) ? _actorDragTargets.get(OnlineManager.myId) : null;
			var myAct = (OnlineManager.myId != null) ? stageActors.get(OnlineManager.myId) : null;
			var curOx:Float = (myTgt != null) ? myTgt.ox : ((myAct != null) ? myAct.dragOx : 0.0);
			var curOy:Float = (myTgt != null) ? myTgt.oy : ((myAct != null) ? myAct.dragOy : 0.0);
			var moved:Bool = (Math.abs(curOx) > 2.0 || Math.abs(curOy) > 2.0)
				&& !_settingsOpen && !_settingsChoiceOpen && !_asymOpen && !_emojiPickerOpen && (emoteWheel == null || !emoteWheel.isOpen);
			if (_resetCharPosBtn.visible != moved)
			{
				_resetCharPosBtn.visible = moved;
				_resetCharPosBtn.active = moved;
			}
		}
	}

	function refreshVoiceMicButtonVisuals(force:Bool = false)
	{
		if (voiceMicBtn == null) return;
		var isMicOn:Bool = OnlineVoiceChat.micEnabled;
		var stateCode:Int = isMicOn ? 2 : (OnlineVoiceChat.hasConsent() ? 1 : 0);
		var bd:BitmapData = ClientPrefs.data.onlineHideLobbyStage ? null : _lobbyBlurBackdrop;
		var curBlurSig:String = (bd != null) ? _lobbyBlurSig : 'none';
		if (force || stateCode != voiceMicLastState || curBlurSig != voiceMicLastBlurSig)
		{
			voiceMicLastState = stateCode;
			voiceMicLastBlurSig = curBlurSig;
			var bw = voiceMicBtn.btnW;
			var bh = voiceMicBtn.btnH;
			var needInit = (voiceMicBgNormBmp == null || voiceMicBgNormBmp.width != bw || voiceMicBgNormBmp.height != bh || voiceMicBgNormGfx == null || !Paths.isGraphicValid(voiceMicBgNormGfx)
				|| voiceMicBgHovBmp == null || voiceMicBgHovBmp.width != bw || voiceMicBgHovBmp.height != bh || voiceMicBgHovGfx == null || !Paths.isGraphicValid(voiceMicBgHovGfx));
			if (needInit)
			{
				if (voiceMicBgNormGfx != null) { voiceMicBgNormGfx.persist = false; try { Paths.destroyGraphic(voiceMicBgNormGfx); } catch (_:Dynamic) {} voiceMicBgNormGfx = null; }
				if (voiceMicBgHovGfx != null) { voiceMicBgHovGfx.persist = false; try { Paths.destroyGraphic(voiceMicBgHovGfx); } catch (_:Dynamic) {} voiceMicBgHovGfx = null; }
				if (voiceMicBgNormBmp != null) { try { voiceMicBgNormBmp.dispose(); } catch (_:Dynamic) {} voiceMicBgNormBmp = null; }
				if (voiceMicBgHovBmp != null) { try { voiceMicBgHovBmp.dispose(); } catch (_:Dynamic) {} voiceMicBgHovBmp = null; }
				voiceMicBgNormBmp = drawVoicePillBitmap(bw, bh, isMicOn, false, bd, voiceMicBtn.x, voiceMicBtn.y, 1.0, null);
				voiceMicBgHovBmp = drawVoicePillBitmap(bw, bh, isMicOn, true, bd, voiceMicBtn.x, voiceMicBtn.y, 1.0, null);
				voiceMicBgNormGfx = FlxGraphic.fromBitmapData(voiceMicBgNormBmp, false, '__uli_top_voice_bg_n_${Std.random(999999)}', false);
				voiceMicBgHovGfx = FlxGraphic.fromBitmapData(voiceMicBgHovBmp, false, '__uli_top_voice_bg_h_${Std.random(999999)}', false);
				if (voiceMicBgNormGfx != null) { voiceMicBgNormGfx.persist = true; voiceMicBgNormGfx.destroyOnNoUse = false; }
				if (voiceMicBgHovGfx != null) { voiceMicBgHovGfx.persist = true; voiceMicBgHovGfx.destroyOnNoUse = false; }
			}
			else
			{
				drawVoicePillBitmap(bw, bh, isMicOn, false, bd, voiceMicBtn.x, voiceMicBtn.y, 1.0, voiceMicBgNormBmp);
				drawVoicePillBitmap(bw, bh, isMicOn, true, bd, voiceMicBtn.x, voiceMicBtn.y, 1.0, voiceMicBgHovBmp);
			}
			var nGfx:FlxGraphic = (voiceMicBgNormGfx != null && Paths.isGraphicValid(voiceMicBgNormGfx)) ? voiceMicBgNormGfx : makeVoicePillConceptBgGraphic(bw, bh, isMicOn, false);
			var hGfx:FlxGraphic = (voiceMicBgHovGfx != null && Paths.isGraphicValid(voiceMicBgHovGfx)) ? voiceMicBgHovGfx : makeVoicePillConceptBgGraphic(bw, bh, isMicOn, true);
			voiceMicBtn.setGameGraphics(nGfx, hGfx, 0xFFFFFFFF, false);
			if (voiceMicBtn.bg != null) voiceMicBtn.bg.dirty = true;

			if (voiceMicIcon != null)
			{
				var iconGfx = makeVoiceConceptMicGraphic(!isMicOn);
				if (iconGfx != null && Paths.isGraphicValid(iconGfx))
				{
					voiceMicIcon.loadGraphic(iconGfx);
					voiceMicIcon.setGraphicSize(18, 18);
					voiceMicIcon.updateHitbox();
					voiceMicIcon.origin.set(0, 0);
					voiceMicIcon.offset.set(0, 0);
					voiceMicIcon.setPosition(voiceMicBtn.x + 24, voiceMicBtn.y + 11);
					voiceMicIcon.antialiasing = true;
				}
			}

			if (voiceMicWaveSpr != null && !isMicOn)
			{
				voiceMicWaveDynamic = false;
				voiceMicWaveIsOn = false;
				voiceMicWaveSpr.loadGraphic(makeVoiceFlatLineGraphic(50, 22, false));
				voiceMicWaveSpr.origin.set(0, 0);
				voiceMicWaveSpr.setPosition(voiceMicBtn.x + 47, voiceMicBtn.y + 9);
				voiceMicWaveSpr.antialiasing = true;
			}
			else if (voiceMicWaveSpr != null && isMicOn && !voiceMicWaveDynamic)
			{
				voiceMicWaveIsOn = true;
				voiceMicWaveSpr.loadGraphic(makeVoiceFlatLineGraphic(50, 22, true));
				voiceMicWaveSpr.origin.set(0, 0);
				voiceMicWaveSpr.setPosition(voiceMicBtn.x + 47, voiceMicBtn.y + 9);
				voiceMicWaveSpr.antialiasing = true;
			}
		}
	}

	static function drawVoicePillBitmap(w:Int, h:Int, active:Bool, hovered:Bool, ?backdrop:BitmapData, bx:Float = 0, by:Float = 0, cs:Float = 1.0, ?dstBmp:BitmapData):BitmapData
	{
		var fillCol:Int = active
			? (hovered ? 0xD81B364C : 0xC8122638)
			: (hovered ? 0xD4232B3E : 0xC4141926);
		var rimCol:Int = active
			? (hovered ? 0x99A7F3D0 : 0x706EE7B7)
			: (hovered ? 0x72FFFFFF : 0x46FFFFFF);

		var bmp = OnlineUiKit.buildFrostedCardBitmap(backdrop, bx, by, w, h, h * 0.5, fillCol, rimCol, 1.05, 0.10, cs, dstBmp);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var dotX:Float = Math.round(h * 0.42);
		var dotY:Float = h * 0.5;
		if (active)
		{
			g.beginFill(0x34D399, 0.18);
			g.drawCircle(dotX, dotY, h * 0.30);
			g.endFill();
			g.beginFill(0x4ADE80, 0.34);
			g.drawCircle(dotX, dotY, h * 0.21);
			g.endFill();
			g.beginFill(0xFF4ADE80, 1.0);
			g.drawCircle(dotX, dotY, h * 0.115);
			g.endFill();
		}
		else
		{
			g.beginFill(0xFF94A3B8, 0.86);
			g.drawCircle(dotX, dotY, h * 0.105);
			g.endFill();
		}
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	static function refreshActorVoiceBadgeBg(pid:String, spr:FlxSprite, bx:Float, by:Float, cs:Float, active:Bool, ?backdrop:BitmapData)
	{
		if (spr == null) return;
		if (backdrop == null)
		{
			var fb = makeVoicePillConceptBgGraphic(110, 32, active, false);
			if (Paths.isGraphicValid(fb) && spr.graphic != fb)
			{
				var prevOwned = (spr.graphic != null && spr.graphic.key != null && spr.graphic.key.startsWith('__uli_vpb_')) ? spr.graphic : null;
				spr.loadGraphic(fb);
				spr.origin.set(0, 0);
				if (prevOwned != null) try { Paths.destroyGraphic(prevOwned); } catch (_:Dynamic) {}
			}
			return;
		}
		var existingGfx = spr.graphic;
		var existingBmp = (existingGfx != null) ? existingGfx.bitmap : null;
		var isOwned = (existingGfx != null && existingGfx.key != null && existingGfx.key.startsWith('__uli_vpb_'));
		var reusable:BitmapData = (isOwned && existingBmp != null && existingBmp.readable && existingBmp.image != null && existingBmp.width == 110 && existingBmp.height == 32) ? existingBmp : null;
		var bmp = drawVoicePillBitmap(110, 32, active, false, backdrop, bx, by, cs, reusable);
		if (reusable != null)
		{
			spr.dirty = true;
		}
		else
		{
			var oldOwned = isOwned ? existingGfx : null;
			var g = FlxGraphic.fromBitmapData(bmp, false, '__uli_vpb_${pid}_${Std.random(999999)}', false);
			if (Paths.isGraphicValid(g))
				spr.loadGraphic(g);
			else
				spr.loadGraphic(bmp, false, 0, 0, true);
			spr.origin.set(0, 0);
			spr.antialiasing = true;
			if (oldOwned != null && oldOwned != spr.graphic)
				try { Paths.destroyGraphic(oldOwned); } catch (_:Dynamic) {}
		}
	}

	static function makeVoicePillConceptBgGraphic(w:Int, h:Int, active:Bool, hovered:Bool = false):FlxGraphic
	{
		var key = '__uli_voice_concept_bg_v2_${w}x${h}_${active ? 1 : 0}_${hovered ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var bmp = drawVoicePillBitmap(w, h, active, hovered, null, 0, 0, 1.0, null);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makeVoiceConceptMicGraphic(muted:Bool):FlxGraphic
	{
		var key = '__uli_voice_concept_mic_v3_${muted ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var sz = 48;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var col:Int = muted ? 0xB8C2D4 : 0xE8EEF7;
		var cx = sz * 0.5;

		// rounded mic capsule
		g.beginFill(col, muted ? 0.90 : 1.0);
		g.drawRoundRect(cx - 6.6, 7.0, 13.2, 20.4, 13.2, 13.2);
		g.endFill();

		// u-cradle arc around capsule
		g.lineStyle(3.2, col, muted ? 0.88 : 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		var cy = 20.2;
		var r = 11.4;
		for (i in 0...19)
		{
			var a = (i / 18.0) * Math.PI;
			var px:Float = cx + Math.cos(a) * r;
			var py:Float = cy + Math.sin(a) * r;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		// stem & base
		g.moveTo(cx, cy + r);
		g.lineTo(cx, 39.8);
		g.moveTo(cx - 7.6, 39.8);
		g.lineTo(cx + 7.6, 39.8);

		if (muted)
		{
			g.lineStyle(6.8, 0x0E1422, 0.62, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			g.moveTo(8.5, 8.5);
			g.lineTo(39.5, 39.5);
			g.lineStyle(3.4, 0xB4BDD0, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			g.moveTo(8.5, 8.5);
			g.lineTo(39.5, 39.5);
		}

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makeVoiceFlatLineGraphic(w:Int, h:Int, active:Bool):FlxGraphic
	{
		var key = '__uli_voice_flat_line_v2_${w}x${h}_${active ? 1 : 0}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var midY:Float = h * 0.5;
		g.lineStyle(1.8, active ? 0x6EE7B7 : 0x9AA6B8, active ? 0.55 : 0.78, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(2.0, midY);
		g.lineTo(w - 2.0, midY);
		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function drawVoiceSineWave(bmp:BitmapData, w:Int, h:Int, phase:Float, level:Float, seed:Float):Void
	{
		if (bmp == null) return;
		if (_voiceWaveShape == null) _voiceWaveShape = new openfl.display.Shape();
		var g = _voiceWaveShape.graphics;
		g.clear();

		var midY:Float = h * 0.5;
		var clamped:Float = Math.max(0.18, Math.min(1.0, level));
		var maxAmp:Float = (h * 0.36) * clamped;
		var x0:Float = 2.0;
		var span:Float = Math.max(4.0, w - 4.0);
		var segs:Int = 22;

		// Soft mint outer glow pass
		g.lineStyle(4.2, 0x34D399, 0.25, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		for (i in 0...(segs + 1))
		{
			var t:Float = i / segs;
			var env:Float = Math.sin(t * Math.PI);
			env = env * Math.sqrt(env);
			var px:Float = x0 + t * span;
			var py:Float = midY - Math.sin(t * Math.PI * 2.15 - phase + seed) * maxAmp * env;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}

		// Crisp glowing mint-aqua core curve
		g.lineStyle(1.85, 0x7CEEC8, 0.98, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		for (i in 0...(segs + 1))
		{
			var t:Float = i / segs;
			var env:Float = Math.sin(t * Math.PI);
			env = env * Math.sqrt(env);
			var px:Float = x0 + t * span;
			var py:Float = midY - Math.sin(t * Math.PI * 2.15 - phase + seed) * maxAmp * env;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}

		bmp.fillRect(bmp.rect, 0x00000000);
		bmp.draw(_voiceWaveShape, null, null, null, null, true);
	}

	static function makeDeafenedHeadphonesGraphic():FlxGraphic
	{
		var key = '__uli_deaf_headphones_v2';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var sz = 32;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var hpCol:Int = 0xD2D6DE;

		// headband arc
		g.lineStyle(2.7, hpCol, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		var cx = 16.0;
		var cy = 17.5;
		var r = 9.8;
		for (i in 0...21)
		{
			var a = Math.PI + (i / 20.0) * Math.PI;
			var px:Float = cx + Math.cos(a) * r;
			var py:Float = cy + Math.sin(a) * r;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
		g.lineStyle();

		// earcups
		g.beginFill(hpCol, 0.96);
		g.drawRoundRect(4.4, 16.2, 4.8, 9.6, 4.4, 4.4);
		g.drawRoundRect(22.8, 16.2, 4.8, 9.6, 4.4, 4.4);
		g.endFill();

		// dark knockout + discord-style red slash
		g.lineStyle(5.0, 0x16181E, 0.96, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(5.2, 5.2);
		g.lineTo(26.8, 26.8);
		g.lineStyle(2.7, 0xEF4444, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(5.2, 5.2);
		g.lineTo(26.8, 26.8);

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makeSkinHiddenEyeGraphic():FlxGraphic
	{
		var key = '__uli_skin_hidden_eye_v2';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var sz = 32;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		var eyeCol:Int = 0xA0AEC0;

		// minimalist eye outline
		g.lineStyle(2.1, eyeCol, 0.88, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		g.moveTo(4.0, 16.0);
		g.curveTo(16.0, 6.2, 28.0, 16.0);
		g.curveTo(16.0, 25.8, 4.0, 16.0);
		g.lineStyle();

		// subtle pupil
		g.beginFill(eyeCol, 0.88);
		g.drawCircle(16.0, 16.0, 3.2);
		g.endFill();

		// knockout + subtle slash
		g.lineStyle(4.2, 0x16181E, 0.92, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(6.2, 6.2);
		g.lineTo(25.8, 25.8);
		g.lineStyle(2.1, eyeCol, 0.94, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		g.moveTo(6.2, 6.2);
		g.lineTo(25.8, 25.8);

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function makeStatusTipBgGraphic(w:Int, h:Int):FlxGraphic
	{
		var key = '__uli_status_tip_${OnlineUiKit.isDarkMode ? 1 : 0}_${w}x${h}';
		var cached = FlxG.bitmap.get(key);
		if (cached != null && Paths.isGraphicValid(cached)) return cached;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new openfl.display.Shape();
		var g = sh.graphics;
		g.beginFill(OnlineUiKit.BG_PANEL_SOLID & 0xFFFFFF, 0.96);
		g.lineStyle(1.1, OnlineUiKit.BORDER_STRONG & 0xFFFFFF, 0.92);
		g.drawRoundRect(1, 1, w - 2, h - 2, 14, 14);
		g.endFill();
		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static inline function isSpanishUi():Bool
	{
		var lang:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : '';
		return StringTools.startsWith(lang, 'es');
	}

	function updateVoiceChatVisuals(elapsed:Float)
	{
		_voiceUiPhase += elapsed * 14.0;
		refreshVoiceMicButtonVisuals(false);

		// configurable online mic toggle shortcut (default M) when not typing in chat or rebinding
		if (subState == null && !_rebindingChatKey && !_rebindingMicKey && PsychUIInputText.focusOn == null && controls != null && controls.ONLINE_MIC_P)
		{
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.55);
			OnlineVoiceChat.toggleMic();
			refreshVoiceMicButtonVisuals(true);
		}

		// animate the smooth sine waveform inside the top-bar voice pill (throttled ~30Hz)
		if (voiceMicWaveSpr != null && voiceMicWaveBmp != null && voiceMicWaveGfx != null)
		{
			var isMicOn:Bool = OnlineVoiceChat.micEnabled;
			var lvl:Float = isMicOn ? OnlineVoiceChat.localLevel : 0.0;
			var wantDynamicWave:Bool = isMicOn && (lvl > 0.03);
			if (wantDynamicWave)
			{
				voiceMicWaveTick += elapsed;
				if (!voiceMicWaveDynamic || voiceMicWaveTick >= 0.032)
				{
					voiceMicWaveTick = 0.0;
					var amp:Float = Math.max(0.28, Math.min(1.0, lvl * 1.35));
					drawVoiceSineWave(voiceMicWaveBmp, 50, 22, _voiceUiPhase * 0.65, amp, 0.0);
					if (!voiceMicWaveDynamic)
					{
						voiceMicWaveDynamic = true;
						if (Paths.isGraphicValid(voiceMicWaveGfx))
							voiceMicWaveSpr.loadGraphic(voiceMicWaveGfx);
						voiceMicWaveSpr.origin.set(0, 0);
						voiceMicWaveSpr.antialiasing = true;
					}
					else
					{
						voiceMicWaveSpr.dirty = true;
					}
				}
			}
			else if (voiceMicWaveDynamic || voiceMicWaveIsOn != isMicOn)
			{
				voiceMicWaveDynamic = false;
				voiceMicWaveIsOn = isMicOn;
				var flatGfx = makeVoiceFlatLineGraphic(50, 22, isMicOn);
				if (Paths.isGraphicValid(flatGfx))
					voiceMicWaveSpr.loadGraphic(flatGfx);
				voiceMicWaveSpr.origin.set(0, 0);
				voiceMicWaveSpr.antialiasing = true;
			}
		}

		// lookup room member records for deafened / skin-hidden status indicators
		_voiceMemberById.clear();
		if (OnlineManager.room != null && OnlineManager.room.members != null)
		{
			for (m in OnlineManager.room.members)
				if (m != null && m.id != null) _voiceMemberById.set(m.id, m);
		}

		// pointer position on camUI for icon tooltips (hover on PC, tap on mobile)
		if (_mouseUiPt == null) _mouseUiPt = FlxPoint.get();
		var ptrX = -9999.0;
		var ptrY = -9999.0;
		var ptrJustPressed = false;
		#if (mobile && FLX_TOUCH)
		if (FlxG.touches != null && FlxG.touches.list != null && FlxG.touches.list.length > 0)
		{
			var t = FlxG.touches.list[0];
			if (t != null)
			{
				t.getScreenPosition(camUI, _mouseUiPt);
				ptrX = _mouseUiPt.x;
				ptrY = _mouseUiPt.y;
				ptrJustPressed = t.justPressed;
			}
		}
		#else
		if (FlxG.mouse != null)
		{
			FlxG.mouse.getScreenPosition(camUI, _mouseUiPt);
			ptrX = _mouseUiPt.x;
			ptrY = _mouseUiPt.y;
			ptrJustPressed = FlxG.mouse.justPressed;
		}
		#end
		if (_statusTipMobileTimer > 0) _statusTipMobileTimer = Math.max(0.0, _statusTipMobileTimer - elapsed);

		var hoverTipText = '';
		var hoverTipX = 0.0;
		var hoverTipY = 0.0;

		for (pid => actor in stageActors)
		{
			if (actor == null || actor.plateBg == null) continue;

			// gentle proximity pan based on horizontal stage position (0.42 left.. +0.42 right)
			if (pid != OnlineManager.myId)
			{
				var centerX = actor.plateBg.x + actor.plateBg.width * 0.5;
				var normX = (centerX / Math.max(1.0, FlxG.width)) - 0.5;
				var prevPan:Null<Float> = _lastActorPan.get(pid);
				if (prevPan == null || Math.abs(normX - prevPan) > 0.005)
				{
					_lastActorPan.set(pid, normX);
					OnlineVoiceChat.setPeerPan(pid, normX * 0.82);
				}
			}

			var isMutedPeer = (pid != OnlineManager.myId && OnlineVoiceChat.isPeerMuted(pid));
			var spkLvl:Float = isMutedPeer ? 0.0 : OnlineVoiceChat.getPeerVisualSpeakingLevel(pid);
			var talking = (!isMutedPeer && spkLvl > 0.05);
			var wantBadge = (talking || isMutedPeer);
			var badge = _actorVoiceBadges.get(pid);
			if (wantBadge && badge == null && voiceOverlayGroup != null)
			{
				var bBg = new FlxSprite(0, 0);
				var bBgGfx = makeVoicePillConceptBgGraphic(110, 32, !isMutedPeer, false);
				if (Paths.isGraphicValid(bBgGfx)) bBg.loadGraphic(bBgGfx);
				bBg.origin.set(0, 0);
				bBg.antialiasing = true;
				bBg.scrollFactor.set();
				bBg.cameras = [camUI];
				voiceOverlayGroup.add(bBg);

				var bIco = new FlxSprite(0, 0);
				var bIcoGfx = makeVoiceConceptMicGraphic(isMutedPeer);
				if (Paths.isGraphicValid(bIcoGfx)) bIco.loadGraphic(bIcoGfx);
				bIco.setGraphicSize(17, 17);
				bIco.updateHitbox();
				bIco.origin.set(0, 0);
				bIco.antialiasing = true;
				bIco.scrollFactor.set();
				bIco.cameras = [camUI];
				voiceOverlayGroup.add(bIco);

				var bWaveBmp = new BitmapData(52, 20, true, 0x00000000);
				var bWaveGfx = FlxGraphic.fromBitmapData(bWaveBmp, false, '__uli_actor_wave_${pid}_${Std.random(999999)}', false);
				if (bWaveGfx != null) bWaveGfx.persist = true;
				var bWave = new FlxSprite(0, 0);
				var bWaveFlat = makeVoiceFlatLineGraphic(52, 20, !isMutedPeer);
				if (Paths.isGraphicValid(bWaveFlat)) bWave.loadGraphic(bWaveFlat);
				bWave.origin.set(0, 0);
				bWave.antialiasing = true;
				bWave.scrollFactor.set();
				bWave.cameras = [camUI];
				voiceOverlayGroup.add(bWave);

				badge = {bg: bBg, icon: bIco, wave: bWave, waveBmp: bWaveBmp, waveGfx: bWaveGfx, waveDynamic: false, waveTick: 0.0, alpha: 0.0};
				_actorVoiceBadges.set(pid, badge);
				_actorBadgeMuted.set(pid, isMutedPeer);
			}

			// Exact visual bounds of actor.plateBg after camera-zoom scaling
			var cs:Float = _cardZoomScales.exists(pid) ? _cardZoomScales.get(pid) : actor.plateBg.scale.x;
			if (cs <= 0.01) cs = 1.0;
			var cardLeft:Float  = actor.plateBg.x + actor.plateBg.origin.x * (1.0 - cs);
			var cardTop:Float   = actor.plateBg.y + actor.plateBg.origin.y * (1.0 - cs);
			var cardRight:Float = cardLeft + actor.plateBg.width * cs;
			var cardH:Float     = actor.plateBg.height * cs;

			if (badge != null)
			{
				badge.alpha = wantBadge
					? Math.min(1.0, badge.alpha + elapsed * 10.0)
					: Math.max(0.0, badge.alpha - elapsed * 6.0);
				var showB = badge.alpha > 0.01;
				var badgeW:Float = 110.0 * cs;
				var badgeH:Float = 32.0 * cs;
				var gap:Float = 8.0 * cs;
				var bx:Float = cardRight + gap;
				if (bx + badgeW > FlxG.width - 8) bx = Math.max(8, cardLeft - badgeW - gap);
				var by:Float = cardTop + (cardH - badgeH) * 0.5;

				var prevMuted:Null<Bool> = _actorBadgeMuted.get(pid);
				if (prevMuted == null || prevMuted != isMutedPeer)
				{
					_actorBadgeMuted.set(pid, isMutedPeer);
					refreshActorVoiceBadgeBg(pid, badge.bg, bx, by, cs, !isMutedPeer, ClientPrefs.data.onlineHideLobbyStage ? null : _lobbyBlurBackdrop);
					badge.bg.origin.set(0, 0);
					if (badge.icon != null)
					{
						var icGfx = makeVoiceConceptMicGraphic(isMutedPeer);
						if (Paths.isGraphicValid(icGfx)) badge.icon.loadGraphic(icGfx);
						badge.icon.origin.set(0, 0);
						badge.icon.offset.set(0, 0);
					}
					badge.waveDynamic = false;
					if (badge.wave != null)
					{
						var fwGfx = makeVoiceFlatLineGraphic(52, 20, !isMutedPeer);
						if (Paths.isGraphicValid(fwGfx)) badge.wave.loadGraphic(fwGfx);
						badge.wave.origin.set(0, 0);
					}
				}

				badge.bg.visible = showB;
				badge.bg.setPosition(bx, by);
				badge.bg.scale.set(cs, cs);
				badge.bg.alpha = badge.alpha;
				badge.bg.color = 0xFFFFFFFF;
				if (badge.icon != null)
				{
					badge.icon.visible = showB;
					badge.icon.offset.set(0, 0);
					badge.icon.origin.set(0, 0);
					badge.icon.setPosition(bx + 23.0 * cs, by + 7.5 * cs);
					badge.icon.scale.set(
						(17.0 / Math.max(1.0, badge.icon.frameWidth)) * cs,
						(17.0 / Math.max(1.0, badge.icon.frameHeight)) * cs
					);
					badge.icon.alpha = badge.alpha;
					badge.icon.color = 0xFFFFFFFF;
				}
				if (badge.wave != null)
				{
					badge.wave.visible = showB;
					badge.wave.alpha = badge.alpha;
					badge.wave.setPosition(bx + 45.0 * cs, by + 6.0 * cs);
					badge.wave.scale.set(cs, cs);
					if (showB && !isMutedPeer && spkLvl > 0.03)
					{
						badge.waveTick += elapsed;
						if (!badge.waveDynamic || badge.waveTick >= 0.032)
						{
							badge.waveTick = 0.0;
							var amp:Float = Math.max(0.32, Math.min(1.0, spkLvl * 1.35));
							drawVoiceSineWave(badge.waveBmp, 52, 20, _voiceUiPhase * 0.65, amp, pid.length * 1.1);
							if (!badge.waveDynamic)
							{
								badge.waveDynamic = true;
								if (Paths.isGraphicValid(badge.waveGfx))
									badge.wave.loadGraphic(badge.waveGfx);
								badge.wave.origin.set(0, 0);
								badge.wave.antialiasing = true;
							}
							else
							{
								badge.wave.dirty = true;
							}
						}
					}
					else if (badge.waveDynamic)
					{
						badge.waveDynamic = false;
						var bFlat = makeVoiceFlatLineGraphic(52, 20, !isMutedPeer);
						if (Paths.isGraphicValid(bFlat))
							badge.wave.loadGraphic(bFlat);
						badge.wave.origin.set(0, 0);
						badge.wave.antialiasing = true;
					}
				}
			}

			// minimalist bottom-right nameplate icons for other players: deafened/Muted-you + skin-hidden
			var member = (pid != OnlineManager.myId) ? _voiceMemberById.get(pid) : null;
			var deafInfo = (member != null) ? OnlineManager.isPeerDeafenedToMe(member) : {deaf: false, mutedMe: false};
			var showDeaf:Bool = deafInfo.deaf;
			var skinVis = (member != null) ? OnlineManager.getPeerSkinVisibilityState(member) : {canSee: true, downloading: false};
			var showSkinHid = !skinVis.canSee;
			var stIcons = _actorStatusIcons.get(pid);
			if ((showDeaf || showSkinHid) && stIcons == null && voiceOverlayGroup != null)
			{
				var dSpr = new FlxSprite(0, 0);
				var dGfx = makeDeafenedHeadphonesGraphic();
				if (Paths.isGraphicValid(dGfx)) dSpr.loadGraphic(dGfx);
				dSpr.setGraphicSize(16, 16);
				dSpr.updateHitbox();
				dSpr.antialiasing = true;
				dSpr.scrollFactor.set();
				dSpr.cameras = [camUI];
				dSpr.visible = false;
				voiceOverlayGroup.add(dSpr);

				var sSpr = new FlxSprite(0, 0);
				var sGfx = makeSkinHiddenEyeGraphic();
				if (Paths.isGraphicValid(sGfx)) sSpr.loadGraphic(sGfx);
				sSpr.setGraphicSize(16, 16);
				sSpr.updateHitbox();
				sSpr.antialiasing = true;
				sSpr.scrollFactor.set();
				sSpr.cameras = [camUI];
				sSpr.visible = false;
				voiceOverlayGroup.add(sSpr);

				stIcons = {deaf: dSpr, skinHid: sSpr};
				_actorStatusIcons.set(pid, stIcons);
			}
			if (stIcons != null)
			{
				var plateVis = (actor.plateBg.visible && actor.plateBg.alpha > 0.05);
				var baseRx:Float = cardRight - 22.0 * cs;
				var baseRy:Float = cardTop + cardH - 22.0 * cs;

				stIcons.skinHid.visible = plateVis && showSkinHid;
				if (stIcons.skinHid.visible)
				{
					stIcons.skinHid.origin.set(0, 0);
					stIcons.skinHid.setPosition(baseRx, baseRy);
					stIcons.skinHid.scale.set(
						(16.0 / Math.max(1.0, stIcons.skinHid.frameWidth)) * cs,
						(16.0 / Math.max(1.0, stIcons.skinHid.frameHeight)) * cs
					);
					stIcons.skinHid.alpha = actor.plateBg.alpha * 0.92;
				}

				stIcons.deaf.visible = plateVis && showDeaf;
				if (stIcons.deaf.visible)
				{
					stIcons.deaf.origin.set(0, 0);
					stIcons.deaf.setPosition(showSkinHid ? (baseRx - 20.0 * cs) : baseRx, baseRy);
					stIcons.deaf.scale.set(
						(16.0 / Math.max(1.0, stIcons.deaf.frameWidth)) * cs,
						(16.0 / Math.max(1.0, stIcons.deaf.frameHeight)) * cs
					);
					stIcons.deaf.alpha = actor.plateBg.alpha;
				}

				// hit test for hover (PC) / tap (mobile) tooltip
				if (plateVis)
				{
					var es:Bool = isSpanishUi();
					if (stIcons.deaf.visible
						&& ptrX >= stIcons.deaf.x - 4 && ptrX <= stIcons.deaf.x + 20
						&& ptrY >= stIcons.deaf.y - 4 && ptrY <= stIcons.deaf.y + 20)
					{
						var msg:String = deafInfo.mutedMe
							? tr('online_tip_muted_you', es ? 'Te silenció (no puede escucharte)' : 'Muted you (cannot hear you)')
							: tr('online_tip_voice_off', es ? 'Chat de voz apagado (no puede escucharte)' : 'Voice chat off (cannot hear you)');
						hoverTipText = msg;
						hoverTipX = stIcons.deaf.x + 8;
						hoverTipY = stIcons.deaf.y - 6;
						if (ptrJustPressed)
						{
							_statusTipMobileText = msg;
							_statusTipMobileX = hoverTipX;
							_statusTipMobileY = hoverTipY;
							_statusTipMobileTimer = 2.6;
						}
					}
					else if (stIcons.skinHid.visible
						&& ptrX >= stIcons.skinHid.x - 4 && ptrX <= stIcons.skinHid.x + 20
						&& ptrY >= stIcons.skinHid.y - 4 && ptrY <= stIcons.skinHid.y + 20)
					{
						var msg:String = skinVis.downloading
							? tr('online_tip_skin_downloading', es ? 'Descargando tu skin...' : 'Downloading your skin...')
							: tr('online_tip_skin_hidden', es ? 'No puede ver tu skin' : 'Cannot see your custom skin');
						hoverTipText = msg;
						hoverTipX = stIcons.skinHid.x + 8;
						hoverTipY = stIcons.skinHid.y - 6;
						if (ptrJustPressed)
						{
							_statusTipMobileText = msg;
							_statusTipMobileX = hoverTipX;
							_statusTipMobileY = hoverTipY;
							_statusTipMobileTimer = 2.6;
						}
					}
				}
			}
		}

		var activeTipText:String = hoverTipText;
		var activeTipX:Float = hoverTipX;
		var activeTipY:Float = hoverTipY;
		#if mobile
		if (activeTipText.length == 0 && _statusTipMobileTimer > 0 && _statusTipMobileText.length > 0)
		{
			activeTipText = _statusTipMobileText;
			activeTipX = _statusTipMobileX;
			activeTipY = _statusTipMobileY;
		}
		#end
		if (activeTipText.length > 0 && voiceOverlayGroup != null)
		{
			if (_statusTipTxt == null)
			{
				_statusTipBg = new FlxSprite(0, 0);
				_statusTipBg.scrollFactor.set();
				_statusTipBg.cameras = [camUI];
				voiceOverlayGroup.add(_statusTipBg);

				_statusTipTxt = MiuixUI.makeText(0, 0, 0, '', 12, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI);
				voiceOverlayGroup.add(_statusTipTxt);
			}
			if (_statusTipLastText != activeTipText)
			{
				_statusTipLastText = activeTipText;
				_statusTipTxt.text = activeTipText;
				var tw = Std.int(Math.max(48, Math.ceil(_statusTipTxt.width) + 18));
				var th = 24;
				_statusTipBg.loadGraphic(makeStatusTipBgGraphic(tw, th));
			}
			var tipW:Float = _statusTipBg.width;
			var tipH:Float = _statusTipBg.height;
			var tx = Math.max(8, Math.min(FlxG.width - tipW - 8, activeTipX - tipW * 0.5));
			var ty = Math.max(8, activeTipY - tipH);
			_statusTipBg.setPosition(tx, ty);
			_statusTipBg.visible = true;
			_statusTipTxt.setPosition(tx + 9, ty + 4);
			_statusTipTxt.visible = true;
		}
		else if (_statusTipBg != null && _statusTipTxt != null)
		{
			_statusTipBg.visible = false;
			_statusTipTxt.visible = false;
		}

		var deadPids:Array<String> = null;
		for (k in _actorVoiceBadges.keys())
		{
			var act = stageActors.get(k);
			if (act == null || act.plateBg == null)
			{
				if (deadPids == null) deadPids = [];
				deadPids.push(k);
			}
		}
		for (k in _actorStatusIcons.keys())
		{
			var act = stageActors.get(k);
			if (act == null || act.plateBg == null)
			{
				if (deadPids == null) deadPids = [];
				if (deadPids.indexOf(k) < 0) deadPids.push(k);
			}
		}
		if (deadPids != null)
		for (dp in deadPids)
		{
			var b = _actorVoiceBadges.get(dp);
			_actorVoiceBadges.remove(dp);
			_actorBadgeMuted.remove(dp);
			_lastActorPan.remove(dp);
			if (b != null && voiceOverlayGroup != null)
			{
				var bgGfx = (b.bg != null && b.bg.graphic != null && b.bg.graphic.key != null && b.bg.graphic.key.startsWith('__uli_vpb_')) ? b.bg.graphic : null;
				voiceOverlayGroup.remove(b.bg, true);
				try { b.bg.destroy(); } catch (_:Dynamic) {}
				if (bgGfx != null) try { Paths.destroyGraphic(bgGfx); } catch (_:Dynamic) {}
				if (b.icon != null) { voiceOverlayGroup.remove(b.icon, true); try { b.icon.destroy(); } catch (_:Dynamic) {} }
				if (b.wave != null) { voiceOverlayGroup.remove(b.wave, true); try { b.wave.destroy(); } catch (_:Dynamic) {} }
				if (b.waveGfx != null) { b.waveGfx.persist = false; try { Paths.destroyGraphic(b.waveGfx); } catch (_:Dynamic) {} }
				if (b.waveBmp != null) { try { b.waveBmp.dispose(); } catch (_:Dynamic) {} }
			}
			var si = _actorStatusIcons.get(dp);
			_actorStatusIcons.remove(dp);
			if (si != null && voiceOverlayGroup != null)
			{
				if (si.deaf != null) { voiceOverlayGroup.remove(si.deaf, true); try { si.deaf.destroy(); } catch (_:Dynamic) {} }
				if (si.skinHid != null) { voiceOverlayGroup.remove(si.skinHid, true); try { si.skinHid.destroy(); } catch (_:Dynamic) {} }
			}
		}
	}

	override function destroy()
	{
		_stateAlive = false;
		cancelStageCamTween();
		_stageBgLoadGen++;
		_stagePrepGen++;
		_previewLoadGen++;
		disposeActivePreviewSound();
		if (_chatMeasureTxt != null) { try _chatMeasureTxt.destroy() catch (_:Dynamic) {} _chatMeasureTxt = null; }
		if (_gainToast != null) { try _gainToast.destroy() catch (_:Dynamic) {} _gainToast = null; }
		if (_mouseUiPt != null) { _mouseUiPt.put(); _mouseUiPt = null; }
		_lastActorPan.clear();
		_actorBadgeMuted.clear();
		_prevLobbyReadyById.clear();
		for (b in _actorVoiceBadges)
		{
			if (b != null)
			{
				var bgGfx = (b.bg != null && b.bg.graphic != null && b.bg.graphic.key != null && b.bg.graphic.key.startsWith('__uli_vpb_')) ? b.bg.graphic : null;
				if (bgGfx != null) try { Paths.destroyGraphic(bgGfx); } catch (_:Dynamic) {}
				if (b.waveGfx != null) { b.waveGfx.persist = false; try { Paths.destroyGraphic(b.waveGfx); } catch (_:Dynamic) {} }
				if (b.waveBmp != null) { try { b.waveBmp.dispose(); } catch (_:Dynamic) {} }
			}
		}
		_actorVoiceBadges.clear();
		if (voiceMicBgNormGfx != null) { voiceMicBgNormGfx.persist = false; try { Paths.destroyGraphic(voiceMicBgNormGfx); } catch (_:Dynamic) {} voiceMicBgNormGfx = null; }
		if (voiceMicBgHovGfx != null) { voiceMicBgHovGfx.persist = false; try { Paths.destroyGraphic(voiceMicBgHovGfx); } catch (_:Dynamic) {} voiceMicBgHovGfx = null; }
		if (voiceMicBgNormBmp != null) { try { voiceMicBgNormBmp.dispose(); } catch (_:Dynamic) {} voiceMicBgNormBmp = null; }
		if (voiceMicBgHovBmp != null) { try { voiceMicBgHovBmp.dispose(); } catch (_:Dynamic) {} voiceMicBgHovBmp = null; }
		if (voiceMicWaveGfx != null) { voiceMicWaveGfx.persist = false; try { Paths.destroyGraphic(voiceMicWaveGfx); } catch (_:Dynamic) {} voiceMicWaveGfx = null; }
		if (voiceMicWaveBmp != null) { try { voiceMicWaveBmp.dispose(); } catch (_:Dynamic) {} voiceMicWaveBmp = null; }
		_actorStatusIcons.clear();
		_statusTipBg = null;
		_statusTipTxt = null;
		_statusTipLastText = '';
		_pendingSpawnQueue = [];
		clearPendingStageUploadQueue();
		_chatBubbles.clear();
		for (actor in stageActors)
			if (actor != null && actor.plateBg != null) disposeActorPlateSprite(actor.plateBg);
		if (_lobbyBlurBackdrop != null) { try { _lobbyBlurBackdrop.dispose(); } catch (_:Dynamic) {} _lobbyBlurBackdrop = null; }
		_cardZoomScales.clear();
		#if sys
		OnlineModSync.onGuestFileReceived = null;
		OnlineCharPreviewUtil.waitIdleDecode();
		#end
		OnlineManager.clearUiCallbacks();
		online.OnlineServerInfo.onUpdated = _prevOnServerInfoUpdated;
		PsychUIInputText.focusOn = null;
		super.destroy();
		stageActors.clear();
		disposeSongStageGraphics();
		var allOwnedIds:Array<String> = [for (pid in _lobbyOwnedGraphicKeys.keys()) pid];
		for (pid in allOwnedIds) disposeActorOwnedGraphics(pid, true);
		OnlineUiKit.clearCache();
		MiuixUI.clearCache();
		if (OnlineManager.room == null)
		{
			OnlineAvatarManager.clearRuntimeCaches();
			objects.Character.clearOnlineCharSfxCache();
		}
		#if cpp
		try
		{
			if (_skipHeavyCleanupOnDestroy)
			{
				cpp.vm.Gc.run(false);
			}
			else
			{
				cpp.vm.Gc.run(true);
				cpp.vm.Gc.compact();
				backend.Native.trimProcessMemory();
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	var _voiceMemberById:Map<String, OnlinePlayer> = new Map();
}

#if (sys && HSCRIPT_ALLOWED)
@:keep
private class PreviewStageMockSprite
{
	public var x:Float = 0.0;
	public var y:Float = 0.0;
	public var width:Float = 0.0;
	public var height:Float = 0.0;
	public var frameWidth:Float = 0.0;
	public var frameHeight:Float = 0.0;
	public var alpha:Float = 1.0;
	public var visible:Bool = true;
	public var active:Bool = true;
	public var flipX:Bool = false;
	public var flipY:Bool = false;
	public var antialiasing:Bool = true;
	public var zIndex:Int = 0;
	public var blend:Dynamic = null;
	public var cameras:Array<Dynamic> = null;
	public var color:Int = 0xFFFFFFFF;
	public var text:String = '';
	public var gw:Float = 0.0;
	public var gh:Float = 0.0;
	public var image:String = '';
	public var anims:Array<Dynamic> = [];
	public var scale:{x:Float, y:Float, set:Float->?Float->Void};
	public var scrollFactor:{x:Float, y:Float, set:Float->?Float->Void};
	public var velocity:{x:Float, y:Float, set:Float->?Float->Void};
	public var shader:Dynamic = null;
	public var animation:Dynamic;
	public var frames(default, set):Dynamic = null;

	public function new(?x:Float = 0.0, ?y:Float = 0.0)
	{
		this.x = x;
		this.y = y;
		var self = this;
		this.scale = {
			x: 1.0,
			y: 1.0,
			set: function(sx:Float, ?sy:Float) {
				self.scale.x = sx;
				self.scale.y = (sy != null) ? sy : sx;
			}
		};
		this.scrollFactor = {
			x: 1.0,
			y: 1.0,
			set: function(sx:Float, ?sy:Float) {
				self.scrollFactor.x = sx;
				self.scrollFactor.y = (sy != null) ? sy : sx;
			}
		};
		this.velocity = {
			x: 0.0,
			y: 0.0,
			set: function(vx:Float, ?vy:Float) {
				self.velocity.x = vx;
				self.velocity.y = (vy != null) ? vy : vx;
			}
		};
		var dummyAnim:Dynamic = { curFrame: 0, frameRate: 24, name: '' };
		this.animation = {
			curAnim: dummyAnim,
			getByName: function(?_:String):Dynamic return dummyAnim,
			addByPrefix: function(name:String, prefix:String, ?fps:Int = 24, ?looped:Bool = true) {
				if (name != null && prefix != null)
					self.anims.push({name: name, prefix: prefix, fps: fps != null ? fps : 24, loop: looped == true});
			},
			addByIndices: function(name:String, prefix:String, _:Dynamic, ?__:String, ?fps:Int = 24, ?looped:Bool = false) {
				if (name != null && prefix != null)
					self.anims.push({name: name, prefix: prefix, fps: fps != null ? fps : 24, loop: looped == true});
			},
			play: function(?n:String, ?__:Bool = false) { if (n != null) dummyAnim.name = n; }
		};
	}

	function set_frames(v:Dynamic):Dynamic
	{
		this.frames = v;
		if (v != null && Std.isOfType(v, String))
		{
			var s:String = cast v;
			if (s.length > 0) this.image = s;
		}
		return v;
	}

	public function loadGraphic(img:Dynamic, ?_:Dynamic, ?__:Dynamic, ?___:Dynamic):PreviewStageMockSprite
	{
		if (img != null && Std.isOfType(img, String))
		{
			var s:String = cast img;
			if (s.length > 0) this.image = s;
		}
		else if (img != null && Reflect.hasField(img, '__isMockImg'))
		{
			var ks:Dynamic = Reflect.field(img, 'key');
			if (ks != null && Std.string(ks).length > 0) this.image = Std.string(ks);
			var pw:Int = Std.int(Reflect.field(img, 'w'));
			var ph:Int = Std.int(Reflect.field(img, 'h'));
			if (pw > 0 && ph > 0)
			{
				this.frameWidth = pw;
				this.frameHeight = ph;
				this.width = pw;
				this.height = ph;
			}
		}
		return this;
	}

	public function setGraphicSize(?w:Float = 0.0, ?h:Float = 0.0)
	{
		var nw:Float = w != null ? w : 0.0;
		var nh:Float = h != null ? h : 0.0;
		this.gw = nw;
		this.gh = nh;
		if (this.frameWidth > 0 && this.frameHeight > 0)
		{
			if (nw > 0 && nh <= 0)
			{
				var s:Float = nw / this.frameWidth;
				this.scale.set(s, s);
			}
			else if (nh > 0 && nw <= 0)
			{
				var s:Float = nh / this.frameHeight;
				this.scale.set(s, s);
			}
			else if (nw > 0 && nh > 0)
			{
				this.scale.set(nw / this.frameWidth, nh / this.frameHeight);
			}
		}
	}

	public function makeGraphic(?w:Int = 1, ?h:Int = 1, ?col:Int = 0):PreviewStageMockSprite
	{
		if (w != null) this.width = w;
		if (h != null) this.height = h;
		return this;
	}
	public function setPosition(?nx:Float = 0.0, ?ny:Float = 0.0):Void { this.x = nx != null ? nx : 0.0; this.y = ny != null ? ny : 0.0; }
	public function setFormat(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic, ?f:Dynamic):PreviewStageMockSprite return this;
	public function setColorTransform(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic, ?f:Dynamic, ?g:Dynamic, ?h:Dynamic):Void {}
	public function kill():Void {}
	public function destroy():Void {}
	public function updateHitbox()
	{
		if (this.frameWidth > 0 && this.frameHeight > 0)
		{
			this.width = this.frameWidth * Math.abs(this.scale.x);
			this.height = this.frameHeight * Math.abs(this.scale.y);
		}
	}
	public function loadSprite(img:Dynamic, ?_:Dynamic, ?__:Dynamic):PreviewStageMockSprite return loadGraphic(img);
	public function addAnim(name:String, prefix:String, ?fps:Float = 24, ?looped:Bool = false, ?_:Dynamic, ?__:Dynamic, ?___:Dynamic):Void
	{
		if (name != null && prefix != null)
			this.anims.push({name: name, prefix: prefix, fps: fps != null ? Std.int(fps) : 24, loop: looped == true});
	}
	public function playAnim(?_:Dynamic, ?__:Dynamic, ?___:Dynamic, ?____:Dynamic, ?_____:Dynamic):Void {}
	public function screenCenter(?axes:Dynamic):PreviewStageMockSprite
	{
		var ax:Int = (axes != null && Std.isOfType(axes, Int)) ? cast axes : 17;
		if ((ax & 1) != 0) this.x = (1280.0 - this.width) * 0.5;
		if ((ax & 16) != 0) this.y = (720.0 - this.height) * 0.5;
		return this;
	}
}

private class PreviewStageMockBackdrop extends PreviewStageMockSprite
{
	public function new(?img:Dynamic, ?repeatAxes:Dynamic, ?spacingX:Float = 0.0, ?spacingY:Float = 0.0)
	{
		super(0, 0);
		if (img != null) loadGraphic(img);
	}
}

@:keep
private class PreviewStageMockChar extends PreviewStageMockSprite
{
	public var curCharacter:String = '';
	public var isPlayer:Bool = false;
	public function new(?x:Float = 0.0, ?y:Float = 0.0, ?char:String = 'bf', ?isPlayer:Bool = false)
	{
		super(x, y);
		this.curCharacter = char != null ? char : 'bf';
		this.isPlayer = isPlayer == true;
	}
}

@:keep
private class PreviewStageMockDummy
{
	public function new(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic) {}
	public function start(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):PreviewStageMockDummy return this;
	public function cancel():Void {}
}
#end
