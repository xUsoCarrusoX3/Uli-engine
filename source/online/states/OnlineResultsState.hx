package online.states;

import backend.ClientPrefs;
import backend.Paths;
import backend.VSliceModCompat.VSliceDropShadowShader;
import backend.WidescreenUtil;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.effects.FlxFlicker;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxMath;
import flixel.sound.FlxSound;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import objects.Character;
import objects.HealthIcon;
import online.OnlineAvatarManager;
import online.OnlineCharPreviewUtil;
import online.OnlineManager;
import online.OnlineUiKit;
import openfl.display.BitmapData;
import openfl.display.BlendMode;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;

using StringTools;

private typedef ResultStageActor =
{
	var playerIdx:Int;
	var char:Character;
	var grounded:OnlineCharPreviewUtil.GroundedCharResult;
	var shadow:FlxSprite;
	var anchorX:Float;
	var anchorY:Float;
	var shadowW:Float;
	var shadowH:Float;
	var footRisePx:Float;
	var lastAnim:String;
	var isWinner:Bool;
	var defeated:Bool;
	var isTie:Bool;
	var rimShader:VSliceDropShadowShader;
	var reacted:Bool;
	var loopTarget:String;
}

private typedef ResultAvatarSlot =
{
	var playerId:String;
	var username:String;
	var avatarHash:String;
	var skin:String;
	var bfSide:Bool;
	var cx:Float;
	var cy:Float;
	var size:Int;
	var borderCol:Int;
	var isPhoto:Bool;
	var sprite:FlxSprite;
}

private typedef ResultCardHit =
{
	var playerIdx:Int;
	var hitX:Float;
	var hitY:Float;
	var hitW:Float;
	var hitH:Float;
	var highlightSpr:FlxSprite;
	var arrowTxt:FlxText;
}

class OnlineResultsState extends MusicBeatState
{
	static final RANK_COLORS:Array<Int> = [0xFFFFE044, 0xFF7BE3FF, 0xFFD08CFF, 0xFFB8C1D1];
	static inline final RES_IMG_DIR:String = 'online/results/';

	var _data:OnlineMatchResultsData;
	var camStage:FlxCamera;
	var camUI:FlxCamera;

	var _stageChars:Array<Character> = [];
	var _stageActors:Array<ResultStageActor> = [];
	var _avatarSlots:Array<ResultAvatarSlot> = [];
	var _cardHits:Array<ResultCardHit> = [];
	var _timers:Array<FlxTimer> = [];
	var _ownedGraphics:Array<FlxGraphic> = [];
	var _stageBlurBmp:BitmapData = null;

	var _dimOverlay:FlxSprite = null;
	var _spotlightCone:FlxSprite = null;
	var _spotlightPool:FlxSprite = null;
	var _calloutGroup:Array<FlxSprite> = [];
	var _calloutBaseY:Float = 0;
	var _spotMotes:Array<{spr:FlxSprite, baseX:Float, speedY:Float, phase:Float, ampX:Float, baseA:Float}> = [];
	var _cardAnimGroups:Array<Array<{spr:FlxSprite, targetY:Float}>> = [];
	var _rollingNums:Array<{scoreTxt:FlxText, accTxt:FlxText, targetScore:Int, targetAcc:Float, compact:Bool}> = [];
	var _rollProgress:Float = 0.0;
	var _rollActive:Bool = false;
	var _revealDone:Bool = false;
	var _backGroup:Array<FlxSprite> = [];
	var _backHitX:Float = 0;
	var _backHitY:Float = 0;
	var _backHitW:Float = 0;
	var _backHitH:Float = 0;
	var _backBtnSpr:FlxSprite = null;
	var _judgeSpr:FlxSprite = null;
	var _judgeTargetX:Float = 0;
	var _judgeTargetY:Float = 0;
	var _judgeTargetScale:Float = 0.65;

	var _rankBadgeTxt:FlxText = null;
	var _rankFpTxt:FlxText = null;
	var _inspectTitleTxt:FlxText = null;
	var _inspectStatsTxt:FlxText = null;
	var _inspectJudgesTxt:FlxText = null;
	var _gainToast:online.competitive.FreeplayGainToast = null;
	var _lastRankRev:Int = -1;
	var _rankPopupDone:Bool = false;
	var _selectedIdx:Int = 0;

	var _resultsIntroMusic:FlxSound = null;
	var _resultsMusic:FlxSound = null;
	var _musicOutcome:String = 'complete';
	var _musicPerfect:Bool = false;
	var _musicStarted:Bool = false;

	var _lastAvatarVer:Int = -1;
	var _openTime:Float = 0;
	var _beatAccum:Float = 0;
	var _beatCount:Int = 0;
	var _disableInput:Bool = true;
	var _exiting:Bool = false;
	var _camPanOriginX:Float = 0;
	var _camPanOriginY:Float = 0;
	var _spotlightX:Float = 0;
	var _hasSpotlight:Bool = false;

	public function new(?data:OnlineMatchResultsData)
	{
		super();
		_data = data != null ? data : OnlineManager.lastResults;
	}

	inline function scheduleTimer(delay:Float, cb:FlxTimer->Void):FlxTimer
	{
		var t = new FlxTimer().start(delay, cb);
		_timers.push(t);
		return t;
	}

	static function rankColor(idx:Int):Int
	{
		if (idx < 0) return 0xFFB8C1D1;
		return idx < RANK_COLORS.length ? RANK_COLORS[idx] : 0xFFB8C1D1;
	}

	static function formatNumber(n:Int):String
	{
		var neg = n < 0;
		var s = Std.string(Math.abs(n));
		var out = '';
		var cnt = 0;
		var i = s.length - 1;
		while (i >= 0)
		{
			if (cnt > 0 && cnt % 3 == 0) out = ',' + out;
			out = s.charAt(i) + out;
			cnt++;
			i--;
		}
		return (neg ? '-' : '') + out;
	}

	static function formatAcc(acc:Float):String
	{
		var rounded = Math.round(acc * 10.0) / 10.0;
		var whole = Math.floor(rounded);
		var tenths = Math.round((rounded - whole) * 10.0);
		if (tenths >= 10)
		{
			whole++;
			tenths = 0;
		}
		return '$whole.$tenths%';
	}

	function makeText(x:Float, y:Float, fieldW:Float, text:String, size:Int, color:Int, align:FlxTextAlign = LEFT, borderSize:Float = 2.0, ?fontName:String = 'vcr.ttf'):FlxText
	{
		var t = new FlxText(x, y, fieldW, text, size);
		t.setFormat(Paths.font(fontName), size, color, align, FlxTextBorderStyle.OUTLINE, 0xFF0B0610);
		t.borderSize = borderSize;
		t.antialiasing = ClientPrefs.data.antialiasing;
		t.scrollFactor.set();
		t.cameras = [camUI];
		return t;
	}

	function makeOwnedGraphic(bmp:BitmapData, key:String):FlxGraphic
	{
		var g = FlxGraphic.fromBitmapData(bmp, false, key, false);
		if (g != null)
		{
			g.persist = false;
			g.destroyOnNoUse = false;
			_ownedGraphics.push(g);
		}
		return g;
	}

	function makeGlassCardSprite(x:Float, y:Float, w:Int, h:Int, radius:Float, tintCol:Int, borderCol:Int, borderW:Float = 1.4, sheenAlpha:Float = 0.16, keyTag:String = 'card'):FlxSprite
	{
		var bmp = OnlineUiKit.buildFrostedCardBitmap(
			_stageBlurBmp,
			x, y, w, h, radius,
			tintCol, borderCol, borderW, sheenAlpha, 1.0
		);
		var g = makeOwnedGraphic(bmp, 'uli_res_glass_${keyTag}_${w}x${h}');
		var spr = new FlxSprite(Math.round(x), Math.round(y)).loadGraphic(g);
		spr.antialiasing = true;
		spr.scrollFactor.set();
		spr.cameras = [camUI];
		return spr;
	}

	function makeProfilePhotoSprite(cx:Float, cy:Float, size:Int, photoBmp:BitmapData, cacheTag:String, accentCol:Int):FlxSprite
	{
		return OnlineAvatarManager.makeSquirclePhotoSprite(cx, cy, size, photoBmp, 'res_' + cacheTag, accentCol, 0xFF140B18, camUI);
	}

	function resolvePlayerAvatarMeta(r:OnlineResultRow):{username:String, hash:String}
	{
		var uname:String = (r != null && r.name != null) ? r.name.trim() : '';
		var hash = '';
		if (OnlineManager.room != null && OnlineManager.room.members != null && r != null)
		{
			for (m in OnlineManager.room.members)
			{
				if (m != null && m.id == r.id)
				{
					if (m.name != null && m.name.trim().length > 0) uname = m.name.trim();
					if (m.avatarHash != null && m.avatarHash.trim().length > 0)
						hash = m.avatarHash.trim();
					break;
				}
			}
		}
		if (hash.length == 0 && r != null && r.id == OnlineManager.myId && OnlineManager.account != null)
		{
			if (OnlineManager.account.username != null && OnlineManager.account.username.trim().length > 0)
				uname = OnlineManager.account.username.trim();
			if (OnlineManager.account.avatarHash != null && OnlineManager.account.avatarHash.trim().length > 0)
				hash = OnlineManager.account.avatarHash.trim();
		}
		return {username: uname, hash: hash};
	}

	function fetchPlayerPhotoBitmap(playerId:String, username:String, avatarHash:String):BitmapData
	{
		if (playerId == OnlineManager.myId && OnlineManager.account != null)
		{
			var localPrev = OnlineAvatarManager.getLocalPreview(OnlineManager.account.username);
			if (localPrev != null) return localPrev;
		}
		if (avatarHash != null && avatarHash.length > 0 && username != null && username.length > 0)
			return OnlineAvatarManager.getBitmap(username, avatarHash, false);
		return null;
	}

	function buildPsychOnlineStage(floorY:Float)
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;

		var w = FlxG.width * 1.0;
		var h = FlxG.height * 1.0;
		var midX = w * 0.5;

		// 1. Dark plum back wall behind curtains spanning wide enough for 20:9 + mouse parallax
		var wall = new FlxSprite(-360, -240).makeGraphic(Std.int(w + 720), Std.int(h + 480), 0xFF1A0D18);
		wall.scrollFactor.set(0, 0);
		wall.cameras = [camStage];
		add(wall);

		// 2. Stage floor shifted up so the glowing footlight seam sits behind every character's soles
		var floorGfx = Paths.image(RES_IMG_DIR + 'stageFloor');
		var fScale = 1.0;
		var woodEdgeY = floorY - 52.0;
		if (floorGfx != null)
		{
			var stageFloor = new FlxSprite().loadGraphic(floorGfx);
			stageFloor.antialiasing = ClientPrefs.data.antialiasing;
			fScale = Math.max(1.02, (w * 2.35) / Math.max(1.0, stageFloor.frameWidth));
			stageFloor.scale.set(fScale, fScale);
			stageFloor.updateHitbox();
			stageFloor.x = midX - stageFloor.width * 0.5;
			stageFloor.y = floorY - Math.round(74.0 * fScale);
			woodEdgeY = stageFloor.y + 40.0 * fScale;
			stageFloor.scrollFactor.set(1.0, 1.0);
			stageFloor.cameras = [camStage];
			add(stageFloor);
		}

		// 3. Red velvet curtains anchored cleanly behind the back edge of the wooden floor
		var curGfx = Paths.image(RES_IMG_DIR + 'curtains');
		if (curGfx != null)
		{
			var curtains = new FlxSprite().loadGraphic(curGfx);
			curtains.antialiasing = ClientPrefs.data.antialiasing;
			var cScale = Math.max(1.05, (w * 2.05) / Math.max(1.0, curtains.frameWidth));
			var cHeightNeed = (woodEdgeY + 26.0) / Math.max(1.0, curtains.frameHeight);
			if (cHeightNeed > cScale) cScale = cHeightNeed;
			curtains.scale.set(cScale, cScale);
			curtains.updateHitbox();
			curtains.x = midX - curtains.width * 0.5;
			curtains.y = (woodEdgeY + 8.0) - curtains.height;
			curtains.scrollFactor.set(0.95, 0.85);
			curtains.cameras = [camStage];
			add(curtains);
		}

		// 4. Overhead lighting truss & cables (Psych Online scrollFactor 0.55, 0.7)
		var lightGfx = Paths.image(RES_IMG_DIR + 'lights');
		if (lightGfx != null)
		{
			var lights = new FlxSprite().loadGraphic(lightGfx);
			lights.antialiasing = ClientPrefs.data.antialiasing;
			var lScale = Math.max(0.82, (w * 1.18) / Math.max(1.0, lights.frameWidth));
			lights.scale.set(lScale, lScale);
			lights.updateHitbox();
			lights.x = midX - lights.width * 0.5;
			lights.y = -28;
			lights.angle = 1.0;
			lights.scrollFactor.set(0.55, 0.7);
			lights.cameras = [camStage];
			add(lights);
		}

		Paths.bypassMods = prevBypass;
	}

	function buildSpotlight(targetX:Float, floorY:Float, tintColor:Int)
	{
		_spotlightX = targetX;
		_hasSpotlight = true;

		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var spGfx:FlxGraphic = null;
		try { spGfx = Paths.image('erect/brightLightSmall', 'week1'); } catch (_:Dynamic) {}
		Paths.bypassMods = prevBypass;

		if (spGfx != null)
		{
			_spotlightCone = new FlxSprite(0, -10).loadGraphic(spGfx);
			var spW = Math.max(480.0, spGfx.width * 0.92);
			_spotlightCone.setGraphicSize(Std.int(spW));
			_spotlightCone.updateHitbox();
			_spotlightCone.x = targetX - _spotlightCone.width * 0.5;
			_spotlightCone.y = Math.min(80.0, floorY - _spotlightCone.height + 70.0);
			_spotlightCone.color = tintColor;
			_spotlightCone.blend = BlendMode.ADD;
			_spotlightCone.antialiasing = true;
			_spotlightCone.scrollFactor.set(0.95, 0.9);
			_spotlightCone.alpha = 0.0;
			_spotlightCone.cameras = [camStage];
			add(_spotlightCone);
		}

		// Warm floor pool glow directly beneath the spotlighted character
		var poolW = 380;
		var poolH = 74;
		var pBmp = new BitmapData(poolW, poolH, true, 0x00000000);
		var pSh = new Shape();
		var pg = pSh.graphics;
		var pm = new Matrix();
		pm.createGradientBox(poolW, poolH, 0, 0, 0);
		pg.beginGradientFill(
			GradientType.RADIAL,
			[0xFFFFFFFF, tintColor & 0xFFFFFF, tintColor & 0xFFFFFF],
			[0.42, 0.18, 0.0],
			[0, 145, 255],
			pm
		);
		pg.drawEllipse(0, 0, poolW, poolH);
		pg.endFill();
		pBmp.draw(pSh, null, null, null, null, true);

		var poolGfx = makeOwnedGraphic(pBmp, 'uli_res_spot_pool');
		_spotlightPool = new FlxSprite(Math.round(targetX - poolW * 0.5), Math.round(floorY - poolH * 0.52)).loadGraphic(poolGfx);
		_spotlightPool.blend = BlendMode.ADD;
		_spotlightPool.antialiasing = true;
		_spotlightPool.scrollFactor.set(1.0, 1.0);
		_spotlightPool.alpha = 0.0;
		_spotlightPool.cameras = [camStage];
		add(_spotlightPool);

		// Subtle floating golden motes rising through the spotlight beam
		var moteBmp = new BitmapData(10, 10, true, 0x00000000);
		var mSh = new Shape();
		var mm = new Matrix();
		mm.createGradientBox(10, 10, 0, 0, 0);
		mSh.graphics.beginGradientFill(GradientType.RADIAL, [0xFFFFFFFF, tintColor & 0xFFFFFF], [0.9, 0.0], [0, 255], mm);
		mSh.graphics.drawCircle(5, 5, 5);
		mSh.graphics.endFill();
		moteBmp.draw(mSh, null, null, null, null, true);
		var moteGfx = makeOwnedGraphic(moteBmp, 'uli_res_mote');
		for (i in 0...14)
		{
			var bx = targetX + FlxG.random.float(-135, 135);
			var by = FlxG.random.float(60, floorY - 18);
			var sc = FlxG.random.float(0.35, 1.05);
			var ms = new FlxSprite(bx, by).loadGraphic(moteGfx);
			ms.scale.set(sc, sc);
			ms.blend = BlendMode.ADD;
			ms.scrollFactor.set(0.92, 0.85);
			ms.alpha = 0.0;
			ms.cameras = [camStage];
			add(ms);
			_spotMotes.push({
				spr: ms,
				baseX: bx,
				speedY: FlxG.random.float(14, 30),
				phase: FlxG.random.float(0, Math.PI * 2),
				ampX: FlxG.random.float(8, 20),
				baseA: FlxG.random.float(0.24, 0.62)
			});
		}
	}

	function triggerSpotlightFlicker()
	{
		if (_exiting || !_hasSpotlight || !ClientPrefs.data.flashing) return;
		if (_spotlightCone != null && _spotlightCone.exists)
			FlxFlicker.flicker(_spotlightCone, 0.22, 0.055, true);
		scheduleTimer(FlxG.random.float(3.5, 9.0), function(_) {
			if (!_exiting) triggerSpotlightFlicker();
		});
	}

	function makeGroundShadow(cx:Float, footY:Float, charW:Float, charH:Float, isFloatingSeat:Bool = false, ?riseOverride:Float = -1.0):FlxSprite
	{
		// Soft radial contact shadow tucked cleanly up under skewed shoes so heels never float above the oval
		var sw = Std.int(Math.max(52, Math.round(charW * 0.88)));
		var shH = Std.int(Math.max(18, Math.round(charH * 0.14)));
		var bmp = new BitmapData(sw, shH, true, 0x00000000);
		var sh = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(sw, shH, 0, 0, 0);
		sh.graphics.beginGradientFill(
			GradientType.RADIAL,
			[0x0C0308, 0x14050C, 0x14050C],
			[0.78, 0.44, 0.0],
			[0, 148, 255],
			mat
		);
		sh.graphics.drawEllipse(0, 0, sw, shH);
		sh.graphics.endFill();
		bmp.draw(sh, null, null, null, null, true);
		var risePx:Float = (riseOverride >= 0.0) ? riseOverride : (isFloatingSeat ? Math.max(6.0, charH * 0.032) : Math.max(8.0, charH * 0.068));
		var g = makeOwnedGraphic(bmp, 'uli_res_sh_${sw}x${shH}_${Std.int(cx)}');
		var spr = new FlxSprite(Math.round(cx - sw * 0.5), Math.round((footY - risePx) - shH * 0.5)).loadGraphic(g);
		spr.antialiasing = true;
		spr.scrollFactor.set(1.0, 1.0);
		spr.cameras = [camStage];
		return spr;
	}

	function spawnStageCharacter(playerIdx:Int, skinName:String, dataIsBf:Bool, faceIsBf:Bool, centerX:Float, floorY:Float, maxW:Float, maxH:Float, isWinner:Bool, isDefeated:Bool, isTie:Bool):ResultStageActor
	{
		var targetChar:String = (skinName != null && skinName.trim().length > 0) ? skinName.trim() : '';
		if (targetChar.length == 0)
		{
			var songChar:String = dataIsBf ? OnlineManager.lastMatchSongBfChar : OnlineManager.lastMatchSongDadChar;
			if (songChar != null && songChar.trim().length > 0)
				targetChar = songChar.trim();
			else
			{
				var liveChar:String = dataIsBf ? OnlineManager.lastMatchBfChar : OnlineManager.lastMatchDadChar;
				if (liveChar != null && liveChar.trim().length > 0)
					targetChar = liveChar.trim();
			}
		}
		var modF:String = (_data != null && _data.modFolder != null && _data.modFolder.trim().length > 0)
			? _data.modFolder.trim()
			: ((OnlineManager.room != null && OnlineManager.room.modFolder != null) ? OnlineManager.room.modFolder.trim() : '');

		var ch:Character = null;
		var prevBypass = Paths.bypassMods;
		var prevMod = Mods.currentModDirectory;
		var prevCache = Mods.onlineModCacheRoot;
		var prevStrict = Mods.onlineStrictCacheOnly;
		try
		{
			#if sys
			if (targetChar.length > 0)
			{
				var spawned = OnlineCharPreviewUtil.spawnSkinCharacter(targetChar, faceIsBf, modF);
				if (spawned != null && spawned.char != null)
					ch = spawned.char;
			}
			#end
			if (ch == null)
			{
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				ch = new Character(0, 0, dataIsBf ? 'bf' : 'dad', faceIsBf);
			}
		}
		catch (_:Dynamic)
		{
			ch = null;
		}
		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevMod;
		Mods.onlineModCacheRoot = prevCache;
		Mods.onlineStrictCacheOnly = prevStrict;

		if (ch == null) return null;
		if (ch.missingCharacter || (!ch.isAnimateAtlas && (ch.frames == null || ch.graphic == null)))
		{
			try { ch.destroy(); } catch (_:Dynamic) {}
			return null;
		}

		ch.scrollFactor.set(1.0, 1.0);
		ch.cameras = [camStage];
		ch.dance();
		var fitH:Float = isDefeated ? maxH * 0.92 : maxH;
		var grounded = OnlineCharPreviewUtil.positionGrounded(ch, centerX, floorY, maxW, fitH, false);

		var rim:VSliceDropShadowShader = null;
		if (ClientPrefs.data.shaders && !ch.isAnimateAtlas)
		{
			try
			{
				rim = new VSliceDropShadowShader();
				rim.angle = faceIsBf ? 110 : 70;
				rim.threshold = 0.14;
				if (isDefeated)
				{
					rim.color = 0xFF423656;
					rim.distance = 8;
					rim.strength = 0.30;
					rim.setAdjustColor(-34, -18, 6, -55);
				}
				else if (isWinner)
				{
					rim.color = 0xFFFFE57A;
					rim.distance = 13;
					rim.strength = 0.88;
					rim.setAdjustColor(6, -6, 12, 4);
				}
				else
				{
					rim.color = 0xFFE9A080;
					rim.distance = 10;
					rim.strength = 0.52;
					rim.setAdjustColor(-6, -12, 6, -8);
				}
				rim.attachedSprite = ch;
				if (ch.frame != null) rim.updateFrameInfo(ch.frame);
				ch.shader = rim;
			}
			catch (_:Dynamic)
			{
				rim = null;
			}
		}
		else
		{
			ch.color = isDefeated ? 0xFF8C7E98 : (isWinner ? 0xFFFFF4DC : 0xFFEEDBD0);
			if (isDefeated) ch.alpha = 0.92;
		}

		// grounded.bounds is already in final scaled screen pixels — do NOT multiply by ch.scale again
		var b = (grounded != null) ? grounded.bounds : null;
		var drawnW:Float = (b != null && b.width > 10) ? b.width : Math.max(48.0, ch.width);
		var drawnH:Float = (b != null && b.height > 10) ? b.height : fitH;
		var footW:Float = (b != null && b.footWidth > 10) ? b.footWidth : drawnW;
		var shadowSpanW:Float = Math.min(maxW, Math.max(footW * 1.18, drawnW * 0.72));
		var shadowSpanH:Float = Math.min(fitH, drawnH);
		var footCX:Float = (b != null) ? (ch.x + b.footCenterX) : centerX;
		var footLift:Float = (b != null) ? Math.max(0.0, b.bottom - b.footContactY) : 0.0;
		var isSeatChar:Bool = (targetChar.toLowerCase().indexOf('gf') >= 0);
		var risePx:Float = isSeatChar
			? Math.max(6.0, shadowSpanH * 0.032)
			: Math.max(8.0, Math.min(shadowSpanH * 0.095, shadowSpanH * 0.048 + footLift * 0.65));
		var shSpr = makeGroundShadow(footCX, floorY, shadowSpanW, shadowSpanH, isSeatChar, risePx);
		add(shSpr);
		var initAnim:String = ch.getAnimationName() != null ? ch.getAnimationName() : '';
		var actor:ResultStageActor = {
			playerIdx: playerIdx,
			char: ch,
			grounded: grounded,
			shadow: shSpr,
			anchorX: centerX,
			anchorY: floorY,
			shadowW: shSpr.width,
			shadowH: shSpr.height,
			footRisePx: risePx,
			lastAnim: initAnim,
			isWinner: isWinner,
			defeated: isDefeated,
			isTie: isTie,
			rimShader: rim,
			reacted: false,
			loopTarget: ''
		};
		_stageChars.push(ch);
		_stageActors.push(actor);
		add(ch);
		return actor;
	}

	function syncActorGrounding(act:ResultStageActor, forceReground:Bool = false)
	{
		if (act == null || act.char == null || !act.char.exists) return;
		var ch = act.char;
		var g = act.grounded;
		var curAnim:String = ch.getAnimationName() != null ? ch.getAnimationName() : '';
		var animChanged:Bool = forceReground || (curAnim != act.lastAnim);

		if (g != null && !ch.isVSliceChar)
		{
			var sx = Math.abs(ch.scale.x);
			var sy = Math.abs(ch.scale.y);
			if (Math.abs(sx - 1.0) > 0.002 || Math.abs(sy - 1.0) > 0.002 || Math.abs(g.heightScale - 1.0) > 0.002)
			{
				var da = curAnim.length > 0 ? ch.animOffsets.get(curAnim) : null;
				var ax:Float = da != null ? da[0] : g.idleRawX;
				var ay:Float = da != null ? da[1] : g.idleRawY;
				if (ch.isAnimateAtlas)
				{
					// Character.playAnim resets offset to unscaled animOffsets; keep atlas offset scaled around origin (0, 0).
					ch.offset.set(ax * sx, ay * sy);
				}
				else
				{
					ch.offset.set(
						g.baseOffX + (ax - g.idleRawX) * sx,
						g.baseOffY + (ay - g.idleRawY) * sy
					);
				}
			}
		}
		else if (animChanged && ch.isVSliceChar && ch.isAnimateAtlas)
		{
			ch.applyVSliceCurrentOffset();
		}

		if (animChanged)
		{
			act.lastAnim = curAnim;
			var b = OnlineCharPreviewUtil.measureVisualBounds(ch);
			if (b != null && b.height > 10)
			{
				ch.y = Math.round(act.anchorY - b.bottom);
				if (act.shadow != null && act.shadow.exists)
				{
					var fcx:Float = ch.x + b.footCenterX;
					act.shadow.x = Math.round(fcx - act.shadowW * 0.5);
					act.shadow.y = Math.round((act.anchorY - act.footRisePx) - act.shadowH * 0.5);
				}
			}
		}
	}

	function triggerCharacterReaction(act:ResultStageActor)
	{
		if (act == null || act.char == null || !act.char.exists) return;
		var ch = act.char;
		act.reacted = true;
		var play:String = null;
		var loop:String = '';

		if (act.isTie)
		{
			if (ch.hasAnimation('tie'))
			{
				play = 'tie';
				if (ch.hasAnimation('tieLoop')) loop = 'tieLoop';
			}
			else if (ch.hasAnimation('hurt'))
			{
				play = 'hurt';
			}
		}
		else if (act.isWinner)
		{
			if (ch.hasAnimation('win'))
			{
				play = 'win';
				if (ch.hasAnimation('winLoop')) loop = 'winLoop';
			}
			else if (ch.hasAnimation('hey'))
			{
				play = 'hey';
			}
		}
		else if (act.defeated)
		{
			if (ch.hasAnimation('lose'))
			{
				play = 'lose';
				if (ch.hasAnimation('loseLoop')) loop = 'loseLoop';
			}
			else if (ch.hasAnimation('hurt'))
			{
				play = 'hurt';
			}
		}

		if (play != null)
		{
			act.loopTarget = loop;
			try { ch.playAnim(play, true); } catch (_:Dynamic) {}
			syncActorGrounding(act, true);
		}
		else
		{
			act.reacted = false;
		}
	}

	function spawnAvatarIcon(skinName:String, isBf:Bool, cx:Float, cy:Float, boxSize:Int):HealthIcon
	{
		var iconKey = isBf ? 'bf' : 'dad';
		var diskIconPath:String = null;
		var targetChar:String = (skinName != null && skinName.trim().length > 0) ? skinName.trim() : '';

		if (targetChar.length == 0)
		{
			var songChar:String = isBf ? OnlineManager.lastMatchSongBfChar : OnlineManager.lastMatchSongDadChar;
			var songIcon:String = isBf ? OnlineManager.lastMatchSongBfIcon : OnlineManager.lastMatchSongDadIcon;
			var liveChar:String = isBf ? OnlineManager.lastMatchBfChar : OnlineManager.lastMatchDadChar;
			var hasUnswappedSongIcon:Bool = (songIcon != null && songIcon.trim().length > 0);
			var matchesLiveUnoverridden:Bool = (songChar != null && liveChar != null && songChar.trim().length > 0 && songChar.trim() == liveChar.trim());

			if (hasUnswappedSongIcon)
				iconKey = songIcon.trim();
			#if sys
			if (hasUnswappedSongIcon || matchesLiveUnoverridden)
			{
				var livePath:String = isBf ? OnlineManager.lastMatchBfIconPath : OnlineManager.lastMatchDadIconPath;
				if (livePath != null && livePath.length > 0 && sys.FileSystem.exists(livePath) && !sys.FileSystem.isDirectory(livePath))
					diskIconPath = livePath;
			}
			#end
			if (diskIconPath == null)
			{
				if (songChar != null && songChar.trim().length > 0)
					targetChar = songChar.trim();
				else if (liveChar != null && liveChar.trim().length > 0)
					targetChar = liveChar.trim();
			}
		}

		#if sys
		if (diskIconPath == null && targetChar.length > 0)
		{
			var src = OnlineCharPreviewUtil.findSkinSourceAnywhere(targetChar, _data != null ? _data.modFolder : '');
			if (src != null)
			{
				if (src.kind == 'vanilla')
				{
					iconKey = src.actualId;
				}
				else if (src.rootDir != null && src.rootDir.length > 0)
				{
					var resolvedIc:String = null;
					try
					{
						if (src.kind == 'psych' && src.defPath != null && sys.FileSystem.exists(src.defPath))
						{
							var co:Dynamic = haxe.Json.parse(sys.io.File.getContent(src.defPath));
							if (co != null && co.healthicon != null) resolvedIc = Std.string(co.healthicon).trim();
						}
						else if (src.kind == 'vslice' && src.defPath != null && sys.FileSystem.exists(src.defPath))
						{
							var co:Dynamic = haxe.Json.parse(sys.io.File.getContent(src.defPath));
							if (co != null && co.healthIcon != null && co.healthIcon.id != null)
								resolvedIc = Std.string(co.healthIcon.id).trim();
						}
						else if (src.kind == 'codename' && src.defPath != null && sys.FileSystem.exists(src.defPath))
						{
							var rawXml = sys.io.File.getContent(src.defPath);
							var re = ~/\bicon\s*=\s*["']([^"']+)["']/i;
							if (re.match(rawXml)) resolvedIc = re.matched(1).trim();
						}
					}
					catch (_:Dynamic) {}
					if (resolvedIc == null || resolvedIc.length == 0) resolvedIc = src.actualId;
					iconKey = resolvedIc;
					diskIconPath = OnlineCharPreviewUtil.resolveSkinIconPath(src.rootDir, src.kind, resolvedIc);
				}
			}
		}
		#end

		var ic:HealthIcon = null;
		try
		{
			if (diskIconPath != null && diskIconPath.length > 0)
			{
				ic = new HealthIcon('face', isBf);
				ic.changeIcon(iconKey, true, 'disk::' + diskIconPath);
			}
			else
			{
				ic = new HealthIcon(iconKey, isBf);
			}
			var maxDim = Math.max(1.0, Math.max(ic.frameWidth, ic.frameHeight));
			var sc = Math.min(0.42, (boxSize + 4.0) / maxDim);
			ic.autoAdjustOffset = false;
			ic.scale.set(sc, sc);
			ic.updateHitbox();
			ic.origin.set(ic.frameWidth * 0.5, ic.frameHeight * 0.5);
			ic.offset.set(0.5 * (ic.frameWidth - ic.width), 0.5 * (ic.frameHeight - ic.height));
			ic.scrollFactor.set();
			ic.cameras = [camUI];
			ic.x = Math.round(cx - ic.width * 0.5);
			ic.y = Math.round(cy - ic.height * 0.5);
		}
		catch (_:Dynamic)
		{
			ic = null;
		}
		return ic;
	}

	function spawnPlayerAvatarSlot(r:OnlineResultRow, cx:Float, cy:Float, size:Int, borderCol:Int)
	{
		var meta = resolvePlayerAvatarMeta(r);
		var photoBmp = fetchPlayerPhotoBitmap(r.id, meta.username, meta.hash);
		var spr:FlxSprite = null;
		var isPhoto = false;

		if (photoBmp != null)
		{
			var tag = (meta.username.length > 0 ? meta.username : r.id) + '_' + meta.hash;
			spr = makeProfilePhotoSprite(cx, cy, size, photoBmp, tag, borderCol);
			isPhoto = true;
		}
		else
		{
			spr = spawnAvatarIcon(r.skin, r.bfSide, cx, cy, size);
		}

		if (spr != null) add(spr);
		_avatarSlots.push({
			playerId: r.id,
			username: meta.username,
			avatarHash: meta.hash,
			skin: r.skin,
			bfSide: r.bfSide,
			cx: cx,
			cy: cy,
			size: size,
			borderCol: borderCol,
			isPhoto: isPhoto,
			sprite: spr
		});
	}

	function refreshPendingAvatars()
	{
		for (slot in _avatarSlots)
		{
			if (slot == null || slot.isPhoto) continue;
			var bmp = fetchPlayerPhotoBitmap(slot.playerId, slot.username, slot.avatarHash);
			if (bmp == null) continue;

			var idx:Int = slot.sprite != null ? members.indexOf(slot.sprite) : -1;
			var tag = (slot.username.length > 0 ? slot.username : slot.playerId) + '_' + slot.avatarHash;
			var nextSpr = makeProfilePhotoSprite(slot.cx, slot.cy, slot.size, bmp, tag, slot.borderCol);
			if (slot.sprite != null)
			{
				remove(slot.sprite, true);
				try { slot.sprite.destroy(); } catch (_:Dynamic) {}
			}
			if (idx >= 0) insert(idx, nextSpr) else add(nextSpr);
			slot.sprite = nextSpr;
			slot.isPhoto = true;
		}
	}

	function startResultsMusic(outcome:String, isPerfectWin:Bool)
	{
		if (_musicStarted) return;
		_musicStarted = true;

		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var pauseKey:String = (ClientPrefs.data != null && ClientPrefs.data.pauseMusic != null && ClientPrefs.data.pauseMusic.trim().length > 0)
			? Paths.formatToSongPath(ClientPrefs.data.pauseMusic)
			: 'tea-time';
		var started = false;
		try
		{
			// Match Psych Online default results soundtrack: title intro fading into pause music loop
			var loopSnd = Paths.music(pauseKey);
			if (loopSnd == null && pauseKey != 'tea-time') loopSnd = Paths.music('tea-time');
			if (loopSnd != null)
			{
				_resultsMusic = new FlxSound().loadEmbedded(loopSnd, true, false);
				_resultsMusic.volume = 0.0;
				FlxG.sound.list.add(_resultsMusic);
			}

			var titleSnd = Paths.music('title');
			if (titleSnd != null)
			{
				_resultsIntroMusic = new FlxSound().loadEmbedded(titleSnd, false, false, function() {
					if (!_exiting && _resultsMusic != null)
					{
						_resultsMusic.play();
						_resultsMusic.fadeIn(5.0, 0.0, 0.70);
					}
				});
				_resultsIntroMusic.volume = 0.0;
				FlxG.sound.list.add(_resultsIntroMusic);
				_resultsIntroMusic.play();
				_resultsIntroMusic.fadeIn(5.0, 0.0, 0.70);
				started = true;
			}
			else if (_resultsMusic != null)
			{
				_resultsMusic.play();
				_resultsMusic.fadeIn(5.0, 0.0, 0.70);
				started = true;
			}
		}
		catch (_:Dynamic) {}
		if (!started)
		{
			try
			{
				if (FlxG.sound.music == null || !FlxG.sound.music.playing)
				{
					Paths.playMenuMusic(0.0);
					FlxG.sound.music.fadeIn(5.0, 0.0, 0.70);
				}
			}
			catch (_:Dynamic) {}
		}
		Paths.bypassMods = prevBypass;
	}

	function selectInspectedPlayer(idx:Int)
	{
		var results = (_data != null && _data.results != null) ? _data.results : [];
		if (results.length == 0) return;
		if (idx < 0) idx = results.length - 1;
		if (idx >= results.length) idx = 0;
		_selectedIdx = idx;

		for (hit in _cardHits)
		{
			var active = (hit.playerIdx == idx);
			if (hit.highlightSpr != null) hit.highlightSpr.alpha = active ? 1.0 : 0.0;
			if (hit.arrowTxt != null) hit.arrowTxt.visible = active;
		}

		if (_inspectTitleTxt != null && _inspectStatsTxt != null && _inspectJudgesTxt != null)
		{
			var r = results[idx];
			var disp = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
			if (r.id == OnlineManager.myId) disp += ' (YOU)';
			_inspectTitleTxt.text = '#${idx + 1}  $disp';
			_inspectTitleTxt.color = rankColor(idx);
			_inspectStatsTxt.text = '${formatNumber(r.score)}  -  ${formatAcc(r.accuracy)}  -  Combo ${r.maxCombo}';
			_inspectJudgesTxt.text = 'S ${r.sicks}   G ${r.goods}   B ${r.bads}   Sh ${r.shits}   M ${r.misses}';
		}
	}

	function buildCalloutBanner(outcome:String, isTie:Bool, cx:Float, cy:Float, scaleMul:Float = 1.0)
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var atlas = Paths.getSparrowAtlas(RES_IMG_DIR + 'onlineJudges');
		Paths.bypassMods = prevBypass;

		_calloutBaseY = cy;
		if (atlas != null)
		{
			_judgeSpr = new FlxSprite();
			_judgeSpr.antialiasing = ClientPrefs.data.antialiasing;
			_judgeSpr.frames = atlas;
			_judgeSpr.animation.addByPrefix('win', 'weiner', 24, true);
			_judgeSpr.animation.addByPrefix('lose', 'loser', 24, true);
			_judgeSpr.animation.addByPrefix('tie', 'tie', 24, true);
			var animName = isTie ? 'tie' : (outcome == 'loss' ? 'lose' : 'win');
			var sc = (isTie ? 0.62 : (outcome == 'loss' ? 0.60 : 0.68)) * scaleMul;
			_judgeTargetScale = sc;
			_judgeSpr.animation.play(animName, true);
			_judgeSpr.scale.set(sc * 0.55, sc * 0.55);
			_judgeSpr.updateHitbox();
			_judgeSpr.x = cx - _judgeSpr.width * 0.5;
			_judgeSpr.y = cy;
			_judgeTargetX = cx;
			_judgeTargetY = cy;
			_judgeSpr.alpha = 0.0;
			_judgeSpr.scrollFactor.set();
			_judgeSpr.cameras = [camUI];
			add(_judgeSpr);
			_calloutGroup.push(_judgeSpr);
			return;
		}

		// Fallback text if atlas missing
		var lbl = isTie ? 'TIE...' : (outcome == 'loss' ? 'LOSE' : 'WIN!');
		var col = isTie ? 0xFF8EE2FF : (outcome == 'loss' ? 0xFFFF7A9A : 0xFFFFE45C);
		var txt = makeText(cx - 200, cy, 400, lbl, 54, col, CENTER, 4.5, 'vcr.ttf');
		txt.alpha = 0.0;
		txt.scale.set(0.6, 0.6);
		add(txt);
		_calloutGroup.push(txt);
	}

	function buildDetailedGlassCard(r:OnlineResultRow, idx:Int, x:Float, y:Float, w:Int, h:Int, isBestSolo:Bool)
	{
		var col = rankColor(idx);
		var isMe = (r.id == OnlineManager.myId);
		var tint = isMe ? 0x8A281A30 : 0x7A18111E;
		var border = isMe ? ((0xCC << 24) | (col & 0xFFFFFF)) : 0x56FFFFFF;
		var grp:Array<{spr:FlxSprite, targetY:Float}> = [];
		inline function track(sp:FlxSprite):FlxSprite
		{
			if (sp != null)
			{
				grp.push({spr: sp, targetY: sp.y});
				sp.y += 30;
				sp.alpha = 0.0;
			}
			return sp;
		}

		add(track(makeGlassCardSprite(x, y, w, h, 18, tint, border, isMe ? 1.8 : 1.2, 0.16, 'detail_$idx')));

		var hl = makeGlassCardSprite(x, y, w, h, 18, 0x18FFFFFF, (0xEE << 24) | (col & 0xFFFFFF), 2.2, 0.08, 'hl_$idx');
		hl.alpha = 0.0;
		add(hl);

		var avSize = 42;
		spawnPlayerAvatarSlot(r, x + 32, y + 32, avSize, col);
		if (_avatarSlots.length > 0 && _avatarSlots[_avatarSlots.length - 1].sprite != null)
			track(_avatarSlots[_avatarSlots.length - 1].sprite);

		var disp = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
		if (disp.length > 15) disp = disp.substr(0, 14) + '..';
		var badge = (r.ratingFC == 'Left') ? ' [LEFT]' : (isMe ? ' (YOU)' : '');
		add(track(makeText(x + 62, y + 12, w - 122, '#${idx + 1} $disp$badge', 18, col, LEFT, 2.2)));

		var sub = (isBestSolo ? 'BEST SOLO - ' : '') + ((r.ratingFC != null && r.ratingFC.length > 0 && r.ratingFC != 'Left') ? r.ratingFC : formatAcc(r.accuracy));
		add(track(makeText(x + 62, y + 35, w - 122, sub, 13, isBestSolo ? 0xFFFFE044 : 0xFFD9DCE6, LEFT, 1.8)));

		// Right-aligned rolling accuracy
		var accTxt = makeText(x + w - 92, y + 13, 78, '0.0%', 18, 0xFFFFFFFF, RIGHT, 2.2);
		add(track(accTxt));

		// Big clean rolling score line
		var scoreTxt = makeText(x + 18, y + 66, w - 36, '0', 30, 0xFFFFFFFF, LEFT, 3.0);
		add(track(scoreTxt));
		add(track(makeText(x + w - 130, y + 74, 112, 'COMBO ${r.maxCombo}', 13, 0xFFD3C9DA, RIGHT, 1.8)));

		_rollingNums.push({scoreTxt: scoreTxt, accTxt: accTxt, targetScore: r.score, targetAcc: r.accuracy, compact: false});

		// Divider
		var div = new FlxSprite(Math.round(x + 18), Math.round(y + 106)).makeGraphic(w - 36, 1, 0x38FFFFFF);
		div.scrollFactor.set();
		div.cameras = [camUI];
		add(track(div));

		// Compact color-coded judgement columns
		var cols:Array<{lbl:String, val:Int, c:Int}> = [
			{lbl: 'SICK', val: r.sicks, c: 0xFF7BE89A},
			{lbl: 'GOOD', val: r.goods, c: 0xFF60D5FF},
			{lbl: 'BAD', val: r.bads, c: 0xFFFFCA52},
			{lbl: 'SHIT', val: r.shits, c: 0xFFFF6E6A},
			{lbl: 'MISS', val: r.misses, c: 0xFFD08CFF}
		];
		var cellW = (w - 36) / cols.length;
		for (ci in 0...cols.length)
		{
			var item = cols[ci];
			var cx = x + 18 + ci * cellW;
			add(track(makeText(cx, y + 114, cellW, '${item.val}', 18, item.c, CENTER, 2.0)));
			add(track(makeText(cx, y + 136, cellW, item.lbl, 11, 0xFFC5BDCC, CENTER, 1.5)));
		}

		_cardAnimGroups.push(grp);
		_cardHits.push({
			playerIdx: idx,
			hitX: x,
			hitY: y,
			hitW: w,
			hitH: h,
			highlightSpr: hl,
			arrowTxt: null
		});
	}

	function buildCompactCard(r:OnlineResultRow, idx:Int, x:Float, y:Float, w:Int, h:Int, isBestSolo:Bool)
	{
		var col = rankColor(idx);
		var isMe = (r.id == OnlineManager.myId);
		var tint = isMe ? 0x8C281A30 : 0x7A17101E;
		var border = isMe ? ((0xCC << 24) | (col & 0xFFFFFF)) : 0x52FFFFFF;
		var grp:Array<{spr:FlxSprite, targetY:Float}> = [];
		inline function track(sp:FlxSprite):FlxSprite
		{
			if (sp != null)
			{
				grp.push({spr: sp, targetY: sp.y});
				sp.y += 26;
				sp.alpha = 0.0;
			}
			return sp;
		}

		add(track(makeGlassCardSprite(x, y, w, h, 15, tint, border, isMe ? 1.8 : 1.1, 0.15, 'cmp_$idx')));

		var hl = makeGlassCardSprite(x, y, w, h, 15, 0x16FFFFFF, (0xEE << 24) | (col & 0xFFFFFF), 2.0, 0.08, 'ch_$idx');
		hl.alpha = 0.0;
		add(hl);

		spawnPlayerAvatarSlot(r, x + 28, y + 28, 34, col);
		if (_avatarSlots.length > 0 && _avatarSlots[_avatarSlots.length - 1].sprite != null)
			track(_avatarSlots[_avatarSlots.length - 1].sprite);

		var disp = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
		if (isMe) disp += '*';
		if (r.ratingFC == 'Left') disp += ' [L]';
		if (disp.length > 13) disp = disp.substr(0, 12) + '..';
		add(track(makeText(x + 52, y + 10, w - 62, '#${idx + 1} $disp', 15, col, LEFT, 2.0)));

		var metaTxt = makeText(x + 52, y + 30, w - 62, '0 - 0.0%', 13, 0xFFFFFFFF, LEFT, 1.8);
		add(track(metaTxt));
		_rollingNums.push({scoreTxt: metaTxt, accTxt: null, targetScore: r.score, targetAcc: r.accuracy, compact: true});

		var lineY = y + 58;
		var div = new FlxSprite(Math.round(x + 12), Math.round(lineY - 4)).makeGraphic(w - 24, 1, 0x33FFFFFF);
		div.scrollFactor.set();
		div.cameras = [camUI];
		add(track(div));

		var jText = 'S:${r.sicks} G:${r.goods} B:${r.bads} Sh:${r.shits} M:${r.misses}';
		add(track(makeText(x + 12, lineY + 2, w - 24, jText, 12, 0xFFE6DDE9, CENTER, 1.6)));

		var foot = isBestSolo ? 'BEST SOLO - COMBO ${r.maxCombo}' : 'MAX COMBO ${r.maxCombo}';
		add(track(makeText(x + 12, lineY + 22, w - 24, foot, 11, isBestSolo ? 0xFFFFE044 : 0xFFB8AEBE, CENTER, 1.5)));

		_cardAnimGroups.push(grp);
		_cardHits.push({
			playerIdx: idx,
			hitX: x,
			hitY: y,
			hitW: w,
			hitH: h,
			highlightSpr: hl,
			arrowTxt: null
		});
	}

	function buildPsychProfileBox(r:OnlineResultRow, rankIdx:Int, cx:Float, y:Float, w:Int, h:Int, isBestSolo:Bool, statusTag:String, statusCol:Int)
	{
		var x = Math.round(cx - w * 0.5);
		var col = rankColor(rankIdx);
		var isMe = (r.id == OnlineManager.myId);
		var tint = isMe ? 0x90281A30 : 0x8016101E;
		var border = isBestSolo ? 0xEEFFE044 : (isMe ? ((0xD8 << 24) | (col & 0xFFFFFF)) : ((statusTag == 'WIN TEAM') ? 0xAA7BE3FF : 0x56FFFFFF));
		var grp:Array<{spr:FlxSprite, targetY:Float}> = [];
		inline function track(sp:FlxSprite):FlxSprite
		{
			if (sp != null)
			{
				grp.push({spr: sp, targetY: sp.y});
				sp.y += 22;
				sp.alpha = 0.0;
			}
			return sp;
		}

		add(track(makeGlassCardSprite(x, y, w, h, 14, tint, border, (isBestSolo || isMe) ? 2.0 : 1.2, 0.14, 'pb_$rankIdx')));
		var hl = makeGlassCardSprite(x, y, w, h, 14, 0x18FFFFFF, (0xEE << 24) | (col & 0xFFFFFF), 2.2, 0.08, 'pbh_$rankIdx');
		hl.alpha = 0.0;
		add(hl);

		var avSize = (w >= 166) ? 24 : 20;
		spawnPlayerAvatarSlot(r, x + 10 + avSize * 0.5, y + 18, avSize, col);
		if (_avatarSlots.length > 0 && _avatarSlots[_avatarSlots.length - 1].sprite != null)
			track(_avatarSlots[_avatarSlots.length - 1].sprite);

		var maxChars = (w >= 168) ? 12 : 10;
		var disp = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
		if (disp.length > maxChars) disp = disp.substr(0, maxChars - 1) + '..';
		add(track(makeText(x + 14 + avSize, y + 10, w - avSize - 20, disp, (w >= 168) ? 12 : 11, isBestSolo ? 0xFFFFE044 : col, LEFT, 1.6)));

		var div = new FlxSprite(x + 10, Math.round(y + 34)).makeGraphic(w - 20, 1, 0x38FFFFFF);
		div.scrollFactor.set();
		div.cameras = [camUI];
		add(track(div));

		var fSz = (w >= 166) ? 11 : 10;
		var rowY = y + 40;
		var rowStep = Math.floor((h - 68) / 5);
		var accTxt = makeText(x + 10, rowY, w - 20, 'Acc: 0.0%', fSz, 0xFFEAE2F0, LEFT, 1.5);
		var scoreTxt = makeText(x + 10, rowY + rowStep, w - 20, 'Score: 0', fSz, 0xFFFFFFFF, LEFT, 1.5);
		add(track(accTxt));
		add(track(scoreTxt));
		_rollingNums.push({scoreTxt: scoreTxt, accTxt: accTxt, targetScore: r.score, targetAcc: r.accuracy, compact: false});
		add(track(makeText(x + 10, rowY + rowStep * 2, w - 20, 'Combo: ${r.maxCombo}', fSz, 0xFFD9CEE0, LEFT, 1.5)));
		add(track(makeText(x + 10, rowY + rowStep * 3, w - 20, 'S:${r.sicks} G:${r.goods} B:${r.bads}', fSz, 0xFFDFD5E6, LEFT, 1.4)));
		add(track(makeText(x + 10, rowY + rowStep * 4, w - 20, 'Sh:${r.shits} M:${r.misses}', fSz, 0xFFD08CFF, LEFT, 1.4)));

		add(track(makeText(x + 6, y + h - 22, w - 12, statusTag, fSz, statusCol, CENTER, 1.6)));

		_cardAnimGroups.push(grp);
		_cardHits.push({
			playerIdx: rankIdx,
			hitX: x,
			hitY: y,
			hitW: w,
			hitH: h,
			highlightSpr: hl,
			arrowTxt: null
		});
	}

	function buildBackButton(x:Float, y:Float)
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var atlas = Paths.getSparrowAtlas(RES_IMG_DIR + 'backspace');
		Paths.bypassMods = prevBypass;

		if (atlas != null)
		{
			_backBtnSpr = new FlxSprite(x, y);
			_backBtnSpr.antialiasing = ClientPrefs.data.antialiasing;
			_backBtnSpr.frames = atlas;
			_backBtnSpr.animation.addByPrefix('idle', 'backspace to exit white', 24, true);
			_backBtnSpr.animation.addByPrefix('black', 'backspace to exit0', 24, true);
			_backBtnSpr.animation.addByPrefix('press', 'backspace PRESSED', 24, false);
			_backBtnSpr.animation.play('black', true);
			_backBtnSpr.scale.set(0.50, 0.50);
			_backBtnSpr.updateHitbox();
			_backBtnSpr.y = FlxG.height - _backBtnSpr.height - 20;
			_backBtnSpr.alpha = 0.0;
			_backBtnSpr.scrollFactor.set();
			_backBtnSpr.cameras = [camUI];
			add(_backBtnSpr);
			_backHitX = _backBtnSpr.x - 6;
			_backHitY = _backBtnSpr.y - 6;
			_backHitW = _backBtnSpr.width + 12;
			_backHitH = _backBtnSpr.height + 12;
			_backGroup.push(_backBtnSpr);
			return;
		}

		var bw = 148;
		var bh = 42;
		_backHitX = x;
		_backHitY = FlxG.height - bh - 20;
		_backHitW = bw;
		_backHitH = bh;
		_backBtnSpr = makeGlassCardSprite(_backHitX, _backHitY, bw, bh, 21, 0x8C181020, 0x72FFFFFF, 1.4, 0.16, 'back');
		_backBtnSpr.alpha = 0.0;
		add(_backBtnSpr);
		var lbl = makeText(_backHitX, _backHitY + 10, bw, '<  BACK', 17, 0xFFFFFFFF, CENTER, 2.0);
		lbl.alpha = 0.0;
		add(lbl);
		_backGroup.push(_backBtnSpr);
		_backGroup.push(lbl);
	}

	override function create()
	{
		// Evict heavy song textures, audio PCM buffers, and Codename caches before building results UI
		if (FlxG.sound.music != null)
		{
			try
			{
				FlxG.sound.music.stop();
				@:privateAccess FlxG.sound.music._sound = null;
			}
			catch (_:Dynamic) {}
		}
		states.PlayState.SONG = null;
		backend.CNECompact.clearPendingSong();
		if (states.PlayState.instance == null)
		{
			try { backend.CNECompact.clearCaches(); } catch (_:Dynamic) {}
		}
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory(true);
		super.create();

		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end

		FlxG.mouse.visible = true;
		persistentUpdate = true;
		_lastAvatarVer = OnlineAvatarManager.version;

		camStage = initPsychCamera();
		camStage.bgColor = 0xFF140812;
		camStage.zoom = 1.07;

		camUI = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		camUI.bgColor = 0x00000000;
		FlxG.cameras.add(camUI, false);
		camUI.fade(0xFF000000, 0.24, true);

		var results = (_data != null && _data.results != null) ? _data.results : [];
		var pCount = Std.int(Math.min(8, results.length));
		var isTie:Bool = (_data != null && _data.winnerId == 'TIE');

		var hasBf = false;
		var hasDad = false;
		var myIdx = -1;
		for (i in 0...pCount)
		{
			if (results[i].bfSide) hasBf = true else hasDad = true;
			if (results[i].id == OnlineManager.myId) myIdx = i;
		}
		var hasBothSides = hasBf && hasDad;
		var winnerSideBf:Bool = (pCount > 0) ? results[0].bfSide : true;

		// Determine local outcome for music + headline callout
		var outcome = 'complete';
		var isPerfectWin = false;
		if (pCount >= 2)
		{
			if (isTie)
			{
				outcome = 'tie';
			}
			else if (hasBothSides && pCount >= 3)
			{
				var myRow = myIdx >= 0 ? results[myIdx] : null;
				var myTeamWon:Bool = (myRow != null && myRow.bfSide == winnerSideBf) || (_data.winnerId == OnlineManager.myId);
				outcome = myRow == null ? 'complete' : (myTeamWon ? 'win' : 'loss');
				if (myRow != null && myTeamWon && myRow.misses == 0 && myRow.accuracy >= 99.5) isPerfectWin = true;
			}
			else if (_data.winnerId == OnlineManager.myId)
			{
				outcome = 'win';
				if (myIdx >= 0 && results[myIdx].misses == 0 && results[myIdx].accuracy >= 99.5) isPerfectWin = true;
			}
			else if (myIdx < 0)
			{
				outcome = 'complete';
			}
			else
			{
				outcome = 'loss';
			}
		}
		_musicOutcome = outcome;
		_musicPerfect = isPerfectWin;

		// 1. Stage geometry & Psych Online layered stage (floor shifted up so footlights sit behind feet!)
		var w = FlxG.width * 1.0;
		var h = FlxG.height * 1.0;
		var midX = w * 0.5;
		var isRowLayout = (pCount >= 3);
		var floorY = isRowLayout ? 606.0 : 596.0;
		buildPsychOnlineStage(floorY);

		// Build ordered 1-row slots: left team (!bfSide) on left, right team (bfSide) on right, outer-to-inner z-order
		var rowOrder:Array<{rIdx:Int, cx:Float, fy:Float, maxW:Float, maxH:Float, faceIsBf:Bool}> = [];
		if (!isRowLayout)
		{
			if (pCount == 1)
			{
				rowOrder.push({rIdx: 0, cx: midX, fy: floorY + 6, maxW: 360, maxH: 365, faceIsBf: true});
			}
			else if (pCount == 2)
			{
				rowOrder.push({rIdx: 0, cx: midX - Math.min(200, w * 0.16), fy: floorY + 4, maxW: 320, maxH: 345, faceIsBf: false});
				rowOrder.push({rIdx: 1, cx: midX + Math.min(200, w * 0.16), fy: floorY + 4, maxW: 300, maxH: 325, faceIsBf: true});
			}
		}
		else
		{
			var leftSide:Array<Int> = [];
			var rightSide:Array<Int> = [];
			if (hasBothSides)
			{
				for (i in 0...pCount)
					if (results[i].bfSide) rightSide.push(i) else leftSide.push(i);
			}
			else
			{
				for (i in 0...pCount)
					if (i % 2 == 0) rightSide.push(i) else leftSide.push(i);
			}
			// Keep strongest near center (exact Psych Online ox=0 center ordering)
			leftSide.reverse();
			var combined:Array<{rIdx:Int, isRight:Bool}> = [];
			for (li in leftSide) combined.push({rIdx: li, isRight: false});
			for (ri in rightSide) combined.push({rIdx: ri, isRight: true});

			var slotStep:Float = Math.min(216.0, (w - 36.0) / pCount);
			var totalRowW:Float = slotStep * (pCount - 1);
			var startX:Float = midX - totalRowW * 0.5;
			var rowScale:Float = (pCount <= 4) ? 0.72 : ((pCount <= 6) ? 0.62 : 0.54);
			var maxH:Float = Math.round(420.0 * rowScale);
			var maxW:Float = Math.round(Math.min(300.0, slotStep * 1.42));
			for (di in 0...combined.length)
			{
				var entry = combined[di];
				rowOrder.push({
					rIdx: entry.rIdx,
					cx: startX + di * slotStep,
					fy: floorY,
					maxW: maxW,
					maxH: maxH,
					faceIsBf: entry.isRight
				});
			}
		}

		// Spotlight X targets the winner (or winning team average X, or stage center on tie/solo)
		var spotX = midX;
		var spotCol = 0xFFFFDF73;
		if (pCount >= 2 && isTie)
		{
			spotCol = 0xFF9EE0FF;
		}
		else if (rowOrder.length > 0)
		{
			if (hasBothSides && pCount >= 3)
			{
				var sumX = 0.0;
				var cntX = 0;
				for (sl in rowOrder)
				{
					if (results[sl.rIdx].bfSide == winnerSideBf)
					{
						sumX += sl.cx;
						cntX++;
					}
				}
				if (cntX > 0) spotX = sumX / cntX;
			}
			else
			{
				for (sl in rowOrder)
					if (sl.rIdx == 0) { spotX = sl.cx; break; }
			}
		}
		buildSpotlight(spotX, floorY + 2, spotCol);

		// Spawn stage characters back-to-front (outer edges first, center/#1 cleanly in front)
		var drawOrder = rowOrder.copy();
		drawOrder.sort(function(a, b):Int {
			var da = Math.abs(a.cx - midX);
			var db = Math.abs(b.cx - midX);
			if (db != da) return (db > da) ? 1 : -1;
			return b.rIdx - a.rIdx;
		});
		for (sl in drawOrder)
		{
			var r = results[sl.rIdx];
			var isDefeated = false;
			if (!isTie && pCount > 1)
				isDefeated = hasBothSides ? (r.bfSide != winnerSideBf) : (r.id != _data.winnerId && sl.rIdx > 0);
			var isWinner = !isDefeated && (sl.rIdx == 0 || (hasBothSides && r.bfSide == winnerSideBf));
			spawnStageCharacter(sl.rIdx, r.skin, r.bfSide, sl.faceIsBf, sl.cx, sl.fy, sl.maxW, sl.maxH, isWinner, isDefeated, isTie);
		}

		// Capture real blurred stage snapshot ONCE for true creamy Miuix frosted glass cards
		try
		{
			_stageBlurBmp = OnlineUiKit.captureStateBackdropBlur(this, camUI, 0xFF200A16, 4, 3, 1.24);
		}
		catch (_:Dynamic)
		{
			_stageBlurBmp = null;
		}

		// 3. Dramatic dim reveal layer on camUI (starts dark, fades away to reveal spotlighted winners!)
		_dimOverlay = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xFF0A040A);
		_dimOverlay.alpha = 0.88;
		_dimOverlay.scrollFactor.set();
		_dimOverlay.cameras = [camUI];
		add(_dimOverlay);

		// 4. Floating frosted-glass top header pill (song name · difficulty · win condition · ranked status)
		var songStr = (_data != null && _data.song != null && _data.song.trim().length > 0) ? _data.song.trim().toUpperCase() : 'ONLINE MATCH';
		if (songStr.length > 34) songStr = songStr.substr(0, 33) + '..';
		var diffStr = (_data != null && _data.diff != null && _data.diff.trim().length > 0) ? _data.diff.trim().toUpperCase() : 'HARD';
		var condStr = (_data != null && _data.winCondition != null && _data.winCondition.trim().length > 0) ? _data.winCondition.trim().toUpperCase() : 'SCORE';

		var hdrW = Std.int(Math.min(w - 360, 690));
		var hdrH = 54;
		var hdrX = (w - hdrW) * 0.5;
		var hdrY = 14.0;
		add(makeGlassCardSprite(hdrX, hdrY, hdrW, hdrH, 27, 0x7A180D1B, 0x5EFFFFFF, 1.3, 0.14, 'hdr'));
		add(makeText(hdrX + 20, hdrY + 7, hdrW - 40, songStr, 21, 0xFFFFFFFF, CENTER, 2.4));
		add(makeText(hdrX + 20, hdrY + 31, hdrW - 40, '$diffStr   -   WIN BY $condStr', 12, 0xFFFFD8A8, CENTER, 1.6));

		// Ranked / FP status chip (top-right)
		var rpW = 166;
		var rpX = w - rpW - 18;
		add(makeGlassCardSprite(rpX, hdrY + 6, rpW, 42, 21, 0x78180D1B, 0x48FFFFFF, 1.2, 0.12, 'rpchip'));
		_rankFpTxt = makeText(rpX + 8, hdrY + 18, rpW - 16, 'RESULTS', 13, 0xFFD9CEE0, CENTER, 1.6);
		add(_rankFpTxt);

		// Back button (Psych Online animated backspace stays bottom-left for 1..8p!)
		buildBackButton(24, h - 78);

		// 5. Psych Online animated onlineJudges (WIN / LOSE / TIE...)
		// Anchor WIN/TIE/complete to spotlight; anchor LOSE to the local player (or losing team), never above the winner!
		var callAnchorX = spotX;
		if (outcome == 'loss' && !isTie && rowOrder.length > 0)
		{
			if (hasBothSides && pCount >= 3)
			{
				var lSumX = 0.0;
				var lCntX = 0;
				for (sl in rowOrder)
				{
					if (results[sl.rIdx].bfSide != winnerSideBf)
					{
						lSumX += sl.cx;
						lCntX++;
					}
				}
				if (lCntX > 0) callAnchorX = lSumX / lCntX;
			}
			else if (myIdx >= 0)
			{
				for (sl in rowOrder)
					if (sl.rIdx == myIdx) { callAnchorX = sl.cx; break; }
			}
		}
		var callY = isRowLayout ? 60.0 : 84.0;
		var callScale = isRowLayout ? 0.56 : 1.0;
		var callX = Math.max(220, Math.min(w - 220, callAnchorX));
		buildCalloutBanner(outcome, isTie, callX, callY, callScale);

		// 6. Sleek frosted-glass player profile cards (1-2P bottom wings; 3-8P Psych Online 1-row profileBoxes above players)
		if (pCount == 1)
		{
			var cw = Std.int(Math.min(384, Math.max(304, w * 0.285)));
			buildDetailedGlassCard(results[0], 0, 22, h - 252, cw, 162, false);
		}
		else if (pCount == 2)
		{
			var cw = Std.int(Math.min(372, Math.max(290, w * 0.28)));
			var cy = h - 252;
			buildDetailedGlassCard(results[0], 0, 20, cy, cw, 162, false);
			buildDetailedGlassCard(results[1], 1, w - cw - 20, cy, cw, 162, false);
		}
		else
		{
			var slotStep:Float = Math.min(216.0, (w - 36.0) / pCount);
			var cardW:Int = Std.int(Math.min(184, Math.floor(slotStep - 10)));
			var cardH:Int = (pCount >= 7) ? 156 : 166;
			var cardY:Float = 118.0;
			for (sl in rowOrder)
			{
				var r = results[sl.rIdx];
				var isBestSolo = (sl.rIdx == 0 && !isTie);
				var statusTag = isTie ? 'TIE' : (hasBothSides
					? (r.bfSide == winnerSideBf ? (isBestSolo ? '- BEST SOLO -' : 'WIN TEAM') : 'LOSE TEAM')
					: (isBestSolo ? '- WINNER -' : '#${sl.rIdx + 1}'));
				var statusCol = isTie ? 0xFF9EE0FF : (hasBothSides
					? (r.bfSide == winnerSideBf ? (isBestSolo ? 0xFFFFE044 : 0xFF7BE3FF) : 0xFFFF8CA0)
					: (isBestSolo ? 0xFFFFE044 : 0xFFD9CEE0));
				buildPsychProfileBox(r, sl.rIdx, sl.cx, cardY, cardW, cardH, isBestSolo, statusTag, statusCol);
			}
		}

		// Dramatic reveal sequence (mirrors Psych Online theatrical stage timing!)
		if (_dimOverlay != null)
			FlxTween.tween(_dimOverlay, {alpha: 0.06}, 1.35, {ease: FlxEase.quadInOut});
		FlxTween.tween(camStage, {zoom: 1.0}, 1.45, {ease: FlxEase.quartOut});

		var initialIdx:Int = (myIdx >= 0) ? myIdx : 0;
		selectInspectedPlayer(initialIdx);

		scheduleTimer(0.68, function(_) {
			if (_exiting) return;
			_revealDone = true;
			if (_spotlightCone != null)
				FlxTween.tween(_spotlightCone, {alpha: 0.42}, 0.42, {ease: FlxEase.quartOut});
			if (_spotlightPool != null)
				FlxTween.tween(_spotlightPool, {alpha: 0.94}, 0.40, {ease: FlxEase.quartOut});
			triggerSpotlightFlicker();

			for (act in _stageActors)
				triggerCharacterReaction(act);

			for (spr in _calloutGroup)
			{
				if (spr == null) continue;
				var targetSc = (spr == _judgeSpr) ? _judgeTargetScale : 1.0;
				FlxTween.tween(spr, {alpha: 1.0}, 0.35, {ease: FlxEase.quartOut});
				FlxTween.tween(spr.scale, {x: targetSc, y: targetSc}, 0.45, {
					ease: FlxEase.backOut,
					onUpdate: function(_) {
						if (spr == _judgeSpr) { spr.updateHitbox(); spr.x = _judgeTargetX - spr.width * 0.5; }
					}
				});
			}

			for (gi in 0..._cardAnimGroups.length)
			{
				var grp = _cardAnimGroups[gi];
				var delay = 0.06 + gi * 0.08;
				for (entry in grp)
				{
					if (entry.spr == null) continue;
					FlxTween.tween(entry.spr, {y: entry.targetY, alpha: 1.0}, 0.42, {ease: FlxEase.quartOut, startDelay: delay});
				}
			}
			_rollActive = true;
			_rollProgress = 0.0;
			startResultsMusic(_musicOutcome, _musicPerfect);
		});

		scheduleTimer(1.05, function(_) {
			_disableInput = false;
			if (_backBtnSpr != null && _backBtnSpr.animation != null && _backBtnSpr.animation.exists('idle'))
				_backBtnSpr.animation.play('idle', true);
			for (bs in _backGroup)
				if (bs != null) FlxTween.tween(bs, {alpha: 1.0}, 0.45, {ease: FlxEase.quartOut});
		});
	}

	function stopResultsMusic()
	{
		if (_resultsIntroMusic != null)
		{
			try
			{
				_resultsIntroMusic.onComplete = null;
				_resultsIntroMusic.stop();
				FlxG.sound.list.remove(_resultsIntroMusic, true);
				_resultsIntroMusic.destroy();
			}
			catch (_:Dynamic) {}
			_resultsIntroMusic = null;
		}
		if (_resultsMusic != null)
		{
			try
			{
				_resultsMusic.stop();
				FlxG.sound.list.remove(_resultsMusic, true);
				_resultsMusic.destroy();
			}
			catch (_:Dynamic) {}
			_resultsMusic = null;
		}
	}

	function goBackToLobby()
	{
		if (_exiting) return;
		_exiting = true;
		stopResultsMusic();
		FlxG.sound.play(Paths.sound('cancelMenu', false));
		if (_backBtnSpr != null && _backBtnSpr.animation != null && _backBtnSpr.animation.exists('press'))
		{
			_backBtnSpr.animation.play('press', true);
			_backBtnSpr.offset.set(80, 50);
		}
		scheduleTimer(0.26, function(_) {
			if (OnlineManager.connected && OnlineManager.room != null)
				MusicBeatState.switchState(new OnlineRoomState());
			else
				MusicBeatState.switchState(new OnlineMenuState());
		});
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_exiting) return;
		_openTime += elapsed;

		// Subtle Psych Online-style camera parallax tracking mouse / touch
		if (camStage != null)
		{
			var targetPx = _camPanOriginX + (FlxG.mouse.screenX - FlxG.width * 0.5) * 0.12;
			var targetPy = _camPanOriginY + (FlxG.mouse.screenY - FlxG.height * 0.5) * 0.04;
			targetPx = FlxMath.bound(targetPx, -90.0, 90.0);
			targetPy = FlxMath.bound(targetPy, -28.0, 28.0);
			camStage.scroll.set(
				FlxMath.lerp(camStage.scroll.x, targetPx, Math.min(1.0, elapsed * 3.0)),
				FlxMath.lerp(camStage.scroll.y, targetPy, Math.min(1.0, elapsed * 3.0))
			);
		}

		// Ambient spotlight dust motes + gentle idle breathing
		for (m in _spotMotes)
		{
			if (m.spr == null || !m.spr.exists) continue;
			m.spr.y -= m.speedY * elapsed;
			if (m.spr.y < 30) m.spr.y = 580;
			m.spr.x = m.baseX + Math.sin(_openTime * 1.4 + m.phase) * m.ampX;
			if (_revealDone)
			{
				var twk = 0.65 + 0.35 * Math.sin(_openTime * 2.8 + m.phase);
				m.spr.alpha = m.baseA * twk;
			}
		}
		if (_revealDone)
		{
			for (spr in _calloutGroup)
			{
				if (spr != null && spr.exists && _openTime > 1.25)
					spr.y = _calloutBaseY + Math.sin(_openTime * 2.1) * 4.5;
			}
			if (_spotlightPool != null && _spotlightPool.exists && _openTime > 1.15)
				_spotlightPool.alpha = 0.82 + 0.14 * Math.sin(_openTime * 2.6);
		}

		// Live rolling score & accuracy counters
		if (_rollActive)
		{
			_rollProgress = Math.min(1.0, _rollProgress + elapsed / 0.95);
			var e = FlxEase.quartOut(_rollProgress);
			for (rn in _rollingNums)
			{
				var curS = Math.round(rn.targetScore * e);
				var curA = rn.targetAcc * e;
				if (rn.compact)
				{
					rn.scoreTxt.text = formatNumber(curS) + ' - ' + formatAcc(curA);
				}
				else if (rn.accTxt != null && rn.scoreTxt.text != null && rn.scoreTxt.text.startsWith('Score:'))
				{
					rn.scoreTxt.text = 'Score: ' + formatNumber(curS);
					rn.accTxt.text = 'Acc: ' + formatAcc(curA);
				}
				else
				{
					rn.scoreTxt.text = formatNumber(curS);
					if (rn.accTxt != null) rn.accTxt.text = formatAcc(curA);
				}
			}
			if (_rollProgress >= 1.0) _rollActive = false;
		}

		if (OnlineAvatarManager.version != _lastAvatarVer)
		{
			_lastAvatarVer = OnlineAvatarManager.version;
			refreshPendingAvatars();
		}

		online.competitive.CompetitiveClient.pollMainCallbacks();
		var rp = online.competitive.CompetitiveClient.pendingPopup;
		if (rp != null && !_rankPopupDone)
		{
			if (rp.submitting)
			{
				if (_rankFpTxt != null)
				{
					_rankFpTxt.text = 'RANKED CHECK...';
					_rankFpTxt.color = 0xFF93C5FD;
				}
			}
			else if (rp.updateRev != _lastRankRev || !rp.submitting)
			{
				_lastRankRev = rp.updateRev;
				_rankPopupDone = true;
				online.competitive.CompetitiveClient.pendingPopup = null;
				if (rp.ranked)
				{
					var gFP:Int = Math.floor(rp.gainedPoints);
					var gRk:Int = rp.climbedRanks;
					if (_rankFpTxt != null)
					{
						_rankFpTxt.text = (gFP > 0)
							? '+$gFP FP - RANKED'
							: 'RANKED - ${Math.floor(rp.pointsEarnedChart)} FP';
						_rankFpTxt.color = (gFP > 0) ? 0xFF6EE7B7 : 0xFF93C5FD;
					}
					if (rp.totalPoints > 0 && OnlineManager.room != null && OnlineManager.room.members != null)
					{
						for (m in OnlineManager.room.members)
						{
							if (m != null && m.id == OnlineManager.myId)
							{
								if (m.globalFP == null || rp.totalPoints > m.globalFP)
									m.globalFP = rp.totalPoints;
								break;
							}
						}
					}
					if (gFP > 0 || gRk > 0)
					{
						try { FlxG.sound.play(Paths.sound('fap', false), 0.72); } catch (_:Dynamic) {}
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
				else if (_rankFpTxt != null)
				{
					var errLow = rp.errorMsg != null ? rp.errorMsg.toLowerCase() : '';
					if (rp.verdict == 'rejected_modifiers')
					{
						_rankFpTxt.text = backend.Language.getPhrase('online_rank_mod', 'UNRANKED (MOD)');
						_rankFpTxt.color = 0xFFFCA5A5;
					}
					else if (rp.verdict == 'local')
					{
						if (errLow.indexOf('not signed') >= 0)
							_rankFpTxt.text = backend.Language.getPhrase('online_rank_signin', 'SIGN IN TO RANK');
						else if (errLow.indexOf('mod link') >= 0)
							_rankFpTxt.text = backend.Language.getPhrase('online_rank_nolink', 'UNRANKED (NO LINK)');
						else if (errLow.indexOf('accuracy') >= 0)
							_rankFpTxt.text = backend.Language.getPhrase('online_rank_lowacc', 'UNRANKED (<5% ACC)');
						else
							_rankFpTxt.text = backend.Language.getPhrase('online_rank_unranked', 'UNRANKED');
						_rankFpTxt.color = 0xFFB8AEBE;
					}
					else if (errLow.indexOf('mod link') >= 0)
					{
						_rankFpTxt.text = backend.Language.getPhrase('online_rank_nolink', 'UNRANKED (NO LINK)');
						_rankFpTxt.color = 0xFFB8AEBE;
					}
					else if (rp.verdict == 'error')
					{
						_rankFpTxt.text = backend.Language.getPhrase('online_rank_failed', 'SUBMIT FAILED');
						_rankFpTxt.color = 0xFFFCA5A5;
						if (rp.errorMsg != null && rp.errorMsg.length > 0)
							trace('[OnlineResults] Submit failed: ' + rp.errorMsg);
					}
					else
					{
						_rankFpTxt.text = backend.Language.getPhrase('online_rank_results', 'RESULTS');
						_rankFpTxt.color = 0xFFD9CEE0;
					}
				}
			}
		}

		// Update rim shader frames & winLoop/loseLoop/tieLoop transitions
		for (act in _stageActors)
		{
			if (act == null || act.char == null || !act.char.exists) continue;
			if (act.rimShader != null && act.char.frame != null)
				act.rimShader.updateFrameInfo(act.char.frame);
			if (act.reacted && act.loopTarget != null && act.loopTarget.length > 0 && act.char.isAnimationFinished())
			{
				var lp = act.loopTarget;
				act.loopTarget = '';
				try { act.char.playAnim(lp, true); } catch (_:Dynamic) {}
			}
		}

		_beatAccum += elapsed;
		if (_beatAccum >= 0.52)
		{
			_beatAccum -= 0.52;
			_beatCount++;
			for (act in _stageActors)
			{
				if (act == null || act.char == null || !act.char.exists || act.reacted) continue;
				if (act.defeated && (_beatCount % 2 != 0)) continue;
				try { act.char.dance(); } catch (_:Dynamic) {}
			}
		}

		// Re-apply scaled animation offset & floor/shadow grounding on animation changes
		for (act in _stageActors)
			syncActorGrounding(act, false);

		// Keyboard cycling between player cards
		if (_cardHits.length > 1)
		{
			if (controls.UI_LEFT_P || controls.UI_UP_P)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				selectInspectedPlayer(_selectedIdx - 1);
			}
			else if (controls.UI_RIGHT_P || controls.UI_DOWN_P)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				selectInspectedPlayer(_selectedIdx + 1);
			}
		}

		// Mouse / touch click on BACK button or player cards
		if (FlxG.mouse.justPressed)
		{
			var mp = FlxG.mouse.getScreenPosition(camUI);
			if (mp.x >= _backHitX && mp.x <= _backHitX + _backHitW && mp.y >= _backHitY && mp.y <= _backHitY + _backHitH)
			{
				mp.put();
				goBackToLobby();
				return;
			}
			for (hit in _cardHits)
			{
				if (mp.x >= hit.hitX && mp.x <= hit.hitX + hit.hitW && mp.y >= hit.hitY && mp.y <= hit.hitY + hit.hitH)
				{
					if (hit.playerIdx != _selectedIdx)
					{
						FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
						selectInspectedPlayer(hit.playerIdx);
					}
					break;
				}
			}
			mp.put();
		}

		if (!_disableInput && (controls.ACCEPT || controls.BACK || FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.BACKSPACE #if android || FlxG.android.justReleased.BACK #end))
			goBackToLobby();
	}

	override function destroy()
	{
		if (_gainToast != null)
		{
			try { _gainToast.destroy(); } catch (_:Dynamic) {}
			_gainToast = null;
		}
		for (t in _timers)
			if (t != null) t.cancel();
		_timers = [];
		stopResultsMusic();

		if (_spotlightCone != null)
			try { FlxFlicker.stopFlickering(_spotlightCone); } catch (_:Dynamic) {}

		for (ch in _stageChars)
			if (ch != null) try { ch.destroy(); } catch (_:Dynamic) {}
		_stageChars = [];
		_stageActors = [];
		_avatarSlots = [];
		_cardHits = [];
		_calloutGroup = [];
		_judgeSpr = null;
		_backBtnSpr = null;
		_backGroup = [];
		_spotMotes = [];
		_cardAnimGroups = [];
		_rollingNums = [];

		if (_stageBlurBmp != null)
		{
			try { _stageBlurBmp.dispose(); } catch (_:Dynamic) {}
			_stageBlurBmp = null;
		}

		if (camUI != null)
		{
			try { FlxG.cameras.remove(camUI, true); } catch (_:Dynamic) {}
			camUI = null;
		}
		var gfxToFree = _ownedGraphics;
		_ownedGraphics = [];
		super.destroy();

		for (g in gfxToFree)
		{
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					FlxG.bitmap.remove(g);
					if (!g.isDestroyed) backend.Paths.destroyGraphic(g);
				}
				catch (_:Dynamic) {}
			}
		}
	}
}
