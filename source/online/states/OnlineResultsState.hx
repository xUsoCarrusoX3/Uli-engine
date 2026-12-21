package online.states;

import backend.ClientPrefs;
import backend.Paths;
import backend.VSliceModCompat.VSliceDropShadowShader;
import backend.WidescreenUtil;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxBitmapFont;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.math.FlxPoint;
import flixel.sound.FlxSound;
import flixel.text.FlxBitmapText;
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
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;

using StringTools;

private typedef ResultStageActor =
{
	var playerIdx:Int;
	var char:Character;
	var grounded:OnlineCharPreviewUtil.GroundedCharResult;
	var isWinner:Bool;
	var defeated:Bool;
	var rimShader:VSliceDropShadowShader;
	var heyHoldTimer:Float;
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
	var borderW:Int;
	var isPhoto:Bool;
	var sprite:FlxSprite;
}

private typedef ResultStandingRowUI =
{
	var playerIdx:Int;
	var hitX:Float;
	var hitY:Float;
	var hitW:Float;
	var hitH:Float;
	var selBg:FlxSprite;
	var arrowTxt:FlxText;
}

class OnlineResultsState extends MusicBeatState
{
	static final RANK_COLORS:Array<Int> = [0xFFFFE044, 0xFF6EDEFF, 0xFFC98AE5, 0xFFB9BEC8];

	var _data:OnlineMatchResultsData;
	var camUI:FlxCamera;

	var _stageChars:Array<Character> = [];
	var _stageActors:Array<ResultStageActor> = [];
	var _avatarSlots:Array<ResultAvatarSlot> = [];
	var _standingRows:Array<ResultStandingRowUI> = [];
	var _timers:Array<FlxTimer> = [];
	var _ownedGraphics:Array<FlxGraphic> = [];

	var _tallies:Array<OnlineTallyCounter> = [];
	var _scoreDisplay:OnlineScoreDisplay = null;
	var _inspectLbl:FlxText = null;
	var _selectedIdx:Int = 0;

	var _resultsIntroMusic:FlxSound = null;
	var _resultsMusic:FlxSound = null;

	var _lastAvatarVer:Int = -1;
	var _openTime:Float = 0;
	var _beatAccum:Float = 0;
	var _beatCount:Int = 0;
	var _exiting:Bool = false;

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
		if (idx < 0) return 0xFFB9BEC8;
		return idx < RANK_COLORS.length ? RANK_COLORS[idx] : 0xFFB9BEC8;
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

	function makeVcrText(x:Float, y:Float, fieldW:Float, text:String, size:Int, color:Int, align:FlxTextAlign = LEFT, borderSize:Float = 2.5):FlxText
	{
		var t = new FlxText(x, y, fieldW, text, size);
		t.setFormat(Paths.font('vcr.ttf'), size, color, align, FlxTextBorderStyle.OUTLINE, 0xFF000000);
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

	function makeProfilePhotoSprite(cx:Float, cy:Float, size:Int, photoBmp:BitmapData, cacheTag:String, accentCol:Int):FlxSprite
	{
		return OnlineAvatarManager.makeSquirclePhotoSprite(cx, cy, size, photoBmp, 'res_' + cacheTag, accentCol, 0xFF0E1220, camUI);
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

	static function sanitizeTardlingTitle(raw:String):String
	{
		var allowed = "AaBbCcDdEeFfGgHhiIJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz:1234567890().- ";
		var src = (raw != null && raw.trim().length > 0) ? raw.trim() : 'Online Match';
		var out = new StringBuf();
		for (i in 0...src.length)
		{
			var ch = src.charAt(i);
			if (allowed.indexOf(ch) >= 0) out.add(ch);
			else if (ch == '_' || ch == '/') out.add(' ');
		}
		var res = out.toString().trim();
		if (res.length > 22) res = res.substr(0, 22).trim();
		return res.length > 0 ? res : 'Online Match';
	}

	function buildPhillyErectBackdrop()
	{
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var loadedAny = false;
		var cover = Math.max(1.0, Math.max(FlxG.width / 1280.0, FlxG.height / 720.0));
		var extraX = (FlxG.width - 1280.0 * cover) * 0.5;

		// pan philly erect slightly right so the real blue rooftop spotlight pool sits squarely under the right-side characters
		var layers:Array<{img:String, xOff:Float, yOff:Float, sc:Float}> = [
			{img: 'philly/erect/sky', xOff: -10.0, yOff: -25.0, sc: 0.88},
			{img: 'philly/erect/city', xOff: -80.0, yOff: 20.0, sc: 0.80},
			{img: 'philly/erect/behindTrain', xOff: 0.0, yOff: 55.0, sc: 0.78},
			{img: 'philly/erect/street', xOff: 0.0, yOff: 62.0, sc: 0.78}
		];

		for (lr in layers)
		{
			var gfx:FlxGraphic = null;
			try
			{
				gfx = Paths.image(lr.img, 'week3');
			}
			catch (_:Dynamic) {}
			if (gfx == null) continue;
			loadedAny = true;

			var spr = new FlxSprite(0, 0).loadGraphic(gfx);
			spr.antialiasing = ClientPrefs.data.antialiasing;
			spr.origin.set(0, 0);
			var sc:Float = lr.sc * cover;
			spr.scale.set(sc, sc);
			spr.x = Math.round(lr.xOff * cover + extraX);
			spr.y = Math.round(lr.yOff * cover);
			spr.scrollFactor.set();
			spr.cameras = [camUI];
			add(spr);
		}
		Paths.bypassMods = prevBypass;

		if (!loadedAny)
		{
			var fallback:FlxSprite = null;
			try
			{
				var g = Paths.image('online/results_stage_bg');
				if (g != null) fallback = new FlxSprite().loadGraphic(g);
			}
			catch (_:Dynamic) {}
			if (fallback == null)
			{
				fallback = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF0E0C1C);
			}
			else
			{
				fallback.antialiasing = true;
				WidescreenUtil.fitCoverBackground(fallback);
			}
			fallback.scrollFactor.set();
			fallback.cameras = [camUI];
			add(fallback);
		}
	}

	function buildLeftFadeOverlay():FlxSprite
	{
		var fadeW = 560;
		var bmp = new BitmapData(fadeW, 1, true, 0x00000000);
		for (x in 0...fadeW)
		{
			var t:Float = x <= 390 ? 0.0 : (x - 390.0) / 170.0;
			var a = Std.int(Math.round(195.0 * (1.0 - Math.max(0.0, Math.min(1.0, t)))));
			bmp.setPixel32(x, 0, (a << 24) | 0x080610);
		}
		var g = makeOwnedGraphic(bmp, 'uli_res_leftfade');
		var spr = new FlxSprite(0, 0).loadGraphic(g);
		spr.origin.set(0, 0);
		spr.scale.set(1.0, FlxG.height);
		spr.scrollFactor.set();
		spr.cameras = [camUI];
		return spr;
	}

	function makeGroundShadow(cx:Float, footY:Float, targetH:Float):FlxSprite
	{
		var sw = Std.int(Math.max(60, Math.round(targetH * 0.68)));
		var shH = 22;
		var bmp = new BitmapData(sw, shH, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(0x000000, 0.58);
		sh.graphics.drawEllipse(1, 1, sw - 2, shH - 2);
		sh.graphics.endFill();
		var inW = sw * 0.72;
		var inH = shH * 0.48;
		sh.graphics.beginFill(0x000000, 0.80);
		sh.graphics.drawEllipse((sw - inW) * 0.5, (shH - inH) * 0.5, inW, inH);
		sh.graphics.endFill();
		bmp.draw(sh, null, null, null, null, true);
		var g = makeOwnedGraphic(bmp, 'uli_res_sh_${sw}_${Std.int(cx)}');
		var spr = new FlxSprite(Math.round(cx - sw * 0.5), Math.round(footY - shH * 0.52)).loadGraphic(g);
		spr.antialiasing = true;
		spr.scrollFactor.set();
		spr.cameras = [camUI];
		return spr;
	}

	function spawnStageCharacter(playerIdx:Int, skinName:String, dataIsBf:Bool, faceIsBf:Bool, centerX:Float, floorY:Float, maxW:Float, maxH:Float, isWinner:Bool, isDefeated:Bool):ResultStageActor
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

		ch.scrollFactor.set();
		ch.cameras = [camUI];
		// always start in normal idle animation
		ch.dance();
		var fitH:Float = isDefeated ? maxH * 0.94 : maxH;
		var grounded = OnlineCharPreviewUtil.positionGrounded(ch, centerX, floorY, maxW, fitH, false);

		var rim:VSliceDropShadowShader = null;
		if (ClientPrefs.data.shaders && !ch.isAnimateAtlas)
		{
			try
			{
				rim = new VSliceDropShadowShader();
				rim.angle = faceIsBf ? 115 : 65;
				rim.threshold = 0.14;
				if (isDefeated)
				{
					rim.color = 0xFF3A4466;
					rim.distance = 9;
					rim.strength = 0.32;
					rim.setAdjustColor(-36, -16, 4, -65);
				}
				else
				{
					rim.color = isWinner ? ((playerIdx == 0) ? 0xFFFFE268 : 0xFF6EDEFF) : 0xFF3E6EFF;
					rim.distance = 13;
					rim.strength = isWinner ? 0.85 : 0.58;
					rim.setAdjustColor(-10, -18, 8, -6);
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
			ch.color = isDefeated ? 0xFF7B849E : 0xFFC8D6F5;
			if (isDefeated) ch.alpha = 0.94;
		}

		add(makeGroundShadow(centerX, floorY, fitH));
		var actor:ResultStageActor = {
			playerIdx: playerIdx,
			char: ch,
			grounded: grounded,
			isWinner: isWinner,
			defeated: isDefeated,
			rimShader: rim,
			heyHoldTimer: 0
		};
		_stageChars.push(ch);
		_stageActors.push(actor);
		add(ch);
		return actor;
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
			var sc = Math.min(0.46, (boxSize + 4.0) / maxDim);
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

	function spawnPlayerAvatarSlot(r:OnlineResultRow, cx:Float, cy:Float, size:Int, borderCol:Int, borderW:Int)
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
			borderW: borderW,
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
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		var folder:String = switch (outcome)
		{
			case 'win': isPerfectWin ? 'resultsPERFECT' : 'resultsEXCELLENT';
			case 'loss': 'resultsSHIT';
			default: 'resultsNORMAL';
		};
		var introKey = '$folder/$folder-intro';
		var loopKey = '$folder/$folder';
		var started = false;
		try
		{
			var loopSnd = Paths.music(loopKey);
			var hasIntro:Bool = Paths.fileExists('music/$introKey.${Paths.SOUND_EXT}', SOUND);
			if (loopSnd != null)
			{
				_resultsMusic = new FlxSound().loadEmbedded(loopSnd, true, false);
				_resultsMusic.volume = 0.65;
				FlxG.sound.list.add(_resultsMusic);

				if (hasIntro)
				{
					var introSnd = Paths.music(introKey);
					if (introSnd != null)
					{
						_resultsIntroMusic = new FlxSound().loadEmbedded(introSnd, false, false, function() {
							if (!_exiting && _resultsMusic != null)
								_resultsMusic.play();
						});
						_resultsIntroMusic.volume = 0.65;
						FlxG.sound.list.add(_resultsIntroMusic);
						_resultsIntroMusic.play();
						started = true;
					}
				}
				if (!started)
				{
					_resultsMusic.play();
					started = true;
				}
			}
		}
		catch (_:Dynamic) {}
		if (!started)
		{
			try
			{
				if (FlxG.sound.music == null || !FlxG.sound.music.playing)
					FlxG.sound.playMusic(Paths.music('freakyMenu'), 0.65);
			}
			catch (_:Dynamic) {}
		}
		Paths.bypassMods = prevBypass;
	}

	function selectInspectedPlayer(idx:Int, animate:Bool = true)
	{
		var results = (_data != null && _data.results != null) ? _data.results : [];
		if (results.length == 0) return;
		if (idx < 0) idx = results.length - 1;
		if (idx >= results.length) idx = 0;
		_selectedIdx = idx;

		var r = results[idx];
		var totalNotes:Int = r.sicks + r.goods + r.bads + r.shits + r.misses;
		var vals:Array<Int> = [totalNotes, r.maxCombo, r.sicks, r.goods, r.bads, r.shits, r.misses];

		for (i in 0..._tallies.length)
		{
			var counter = _tallies[i];
			if (counter == null) continue;
			var target:Int = i < vals.length ? vals[i] : 0;
			counter.neededNumber = target;
			FlxTween.cancelTweensOf(counter);
			if (animate)
			{
				counter.visible = true;
				counter.curNumber = 0;
				FlxTween.tween(counter, {curNumber: target}, 0.42, {ease: FlxEase.quartOut});
			}
			else
			{
				counter.curNumber = 0;
			}
		}

		if (_scoreDisplay != null)
		{
			if (animate) _scoreDisplay.visible = true;
			_scoreDisplay.setScore(r.score, animate);
		}

		if (_inspectLbl != null)
		{
			var disp = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
			if (r.id == OnlineManager.myId) disp += ' (YOU)';
			_inspectLbl.text = disp.toUpperCase();
			_inspectLbl.color = rankColor(idx);
		}

		for (row in _standingRows)
		{
			var active = (row.playerIdx == idx);
			if (row.selBg != null) row.selBg.alpha = active ? 0.16 : 0.0;
			if (row.arrowTxt != null) row.arrowTxt.visible = active;
		}
	}

	override function create()
	{
		// evict heavy song textures, audio PCM buffers, and Codename caches before building results UI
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

		camUI = initPsychCamera();
		camUI.bgColor = 0xFF0E0C1C;
		camUI.fade(0xFF000000, 0.28, true);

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

		// determine outcome for V-Slice results music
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
			else
			{
				outcome = 'loss';
			}
		}

		startResultsMusic(outcome, isPerfectWin);

		// philly erect rooftop stage
		buildPhillyErectBackdrop();

		// live grounded stage characters planted LOW & BIG on the philly erect foreground asphalt (zero floating)
		var stageLeft = 550.0;
		var stageRight = FlxG.width - 24.0;
		var stageCenterX = (stageLeft + stageRight) * 0.5;
		var floorY = 696.0;
		var stageCount = Std.int(Math.min(4, pCount));

		var slotDefs:Array<{cx:Float, fy:Float, maxW:Float, maxH:Float, faceIsBf:Bool}> = switch (stageCount)
		{
			case 1:
				[{cx: stageCenterX, fy: floorY + 6, maxW: 330, maxH: 335, faceIsBf: true}];
			case 2:
				[
					{cx: stageCenterX - 55, fy: floorY + 6, maxW: 325, maxH: 330, faceIsBf: false},
					{cx: stageCenterX + 175, fy: floorY - 18, maxW: 280, maxH: 285, faceIsBf: true}
				];
			case 3:
				[
					{cx: stageCenterX + 6, fy: floorY + 8, maxW: 325, maxH: 330, faceIsBf: true},
					{cx: stageCenterX - 218, fy: floorY - 10, maxW: 280, maxH: 285, faceIsBf: false},
					{cx: stageCenterX + 236, fy: floorY - 24, maxW: 275, maxH: 285, faceIsBf: true}
				];
			default:
				[
					{cx: stageCenterX - 20, fy: floorY + 8, maxW: 315, maxH: 320, faceIsBf: true},
					{cx: stageCenterX - 222, fy: floorY - 10, maxW: 270, maxH: 278, faceIsBf: false},
					{cx: stageCenterX + 150, fy: floorY - 18, maxW: 265, maxH: 272, faceIsBf: true},
					{cx: Math.min(FlxG.width - 72, stageCenterX + 286), fy: floorY - 32, maxW: 245, maxH: 252, faceIsBf: true}
				];
		};

		var actorBySlot:Array<ResultStageActor> = [];
		for (i in 0...stageCount) actorBySlot.push(null);

		var drawIdx:Int = stageCount - 1;
		while (drawIdx >= 0)
		{
			var r = results[drawIdx];
			var sd = slotDefs[drawIdx];
			var isDefeated = false;
			if (!isTie && pCount > 1)
				isDefeated = hasBothSides ? (r.bfSide != winnerSideBf) : (r.id != _data.winnerId && drawIdx > 0);
			var isWinner = !isDefeated && (drawIdx == 0 || (hasBothSides && r.bfSide == winnerSideBf));
			actorBySlot[drawIdx] = spawnStageCharacter(drawIdx, r.skin, r.bfSide, sd.faceIsBf, sd.cx, sd.fy, sd.maxW, sd.maxH, isWinner, isDefeated);
			drawIdx--;
		}

		// frameless rounded-square profile photo + #Rank @Name tucked right above each character's head
		for (i in 0...stageCount)
		{
			var r = results[i];
			var sd = slotDefs[i];
			var act = actorBySlot[i];
			var col = rankColor(i);
			var photoSize:Int = (i == 0) ? 46 : 38;

			var headY:Float = (act != null && act.char != null && act.grounded != null)
				? (act.char.y + act.grounded.bounds.top)
				: (sd.fy - sd.maxH);
			var minPhotoTop:Float = (pCount <= 4) ? 248.0 : 280.0;
			var nameY = Math.max(minPhotoTop + photoSize + 6.0, headY - 22.0);
			var photoCy = nameY - photoSize * 0.5 - 6.0;

			spawnPlayerAvatarSlot(r, sd.cx, photoCy, photoSize, col, 0);

			var dispName = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
			if (dispName.length > 15) dispName = dispName.substr(0, 14) + '..';
			var tagText = '#${i + 1} $dispName';
			var tagW:Float = 200;
			var tagLbl = makeVcrText(sd.cx - tagW * 0.5, nameY, tagW, tagText, i == 0 ? 18 : 15, col, CENTER, 2.8);
			add(tagLbl);
		}

		add(buildLeftFadeOverlay());

		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;

		// official V-Slice soundSystem (measured real_offset = (7, 314)
		var soundSystem = new FlxSprite(-29, -240);
		soundSystem.frames = Paths.getSparrowAtlas('resultScreen/soundSystem');
		soundSystem.animation.addByPrefix('idle', 'sound system', 24, false);
		soundSystem.origin.set(0, 0);
		soundSystem.offset.set(0, 0);
		soundSystem.scale.set(0.72, 0.72);
		soundSystem.antialiasing = ClientPrefs.data.antialiasing;
		soundSystem.visible = false;
		soundSystem.scrollFactor.set();
		soundSystem.cameras = [camUI];
		add(soundSystem);
		scheduleTimer(6 / 24, _ -> {
			if (soundSystem == null || !soundSystem.exists) return;
			soundSystem.visible = true;
			soundSystem.animation.play('idle');
		});

		// official V-Slice ratingsPopin (measured real_offset = (158, 8)
		var ratingsPopin = new FlxSprite(-151, 127);
		ratingsPopin.frames = Paths.getSparrowAtlas('resultScreen/ratingsPopin');
		ratingsPopin.animation.addByPrefix('idle', 'Categories', 24, false);
		ratingsPopin.origin.set(0, 0);
		ratingsPopin.offset.set(0, 0);
		ratingsPopin.scale.set(0.88, 0.88);
		ratingsPopin.antialiasing = ClientPrefs.data.antialiasing;
		ratingsPopin.visible = false;
		ratingsPopin.scrollFactor.set();
		ratingsPopin.cameras = [camUI];
		add(ratingsPopin);
		scheduleTimer(14 / 24, _ -> {
			if (ratingsPopin == null || !ratingsPopin.exists) return;
			ratingsPopin.visible = true;
			ratingsPopin.animation.play('idle');
		});

		// official V-Slice tallieNumber counters aligned directly beside ratingsPopin rows
		var tallySpecs:Array<{x:Float, y:Float, col:Int, sc:Float}> = [
			{x: 280, y: 146, col: 0xFFFFFFFF, sc: 0.90}, // total notes
			{x: 280, y: 196, col: 0xFFFFFFFF, sc: 0.90}, // max combo
			{x: 195, y: 258, col: 0xFF89E59E, sc: 0.88}, // sick
			{x: 185, y: 306, col: 0xFF60CCEB, sc: 0.88}, // good
			{x: 168, y: 354, col: 0xFFE6B72B, sc: 0.88}, // bad
			{x: 182, y: 402, col: 0xFFDC3834, sc: 0.88}, // shit
			{x: 222, y: 450, col: 0xFFC98AE5, sc: 0.88}  // missed
		];
		for (ind => spec in tallySpecs)
		{
			var tc = new OnlineTallyCounter(spec.x, spec.y, 0, spec.col, spec.sc, camUI);
			tc.visible = false;
			add(tc);
			_tallies.push(tc);
			scheduleTimer(0.68 + 0.12 * ind, _ -> {
				if (tc == null || !tc.exists || tc.visible) return;
				tc.visible = true;
				tc.curNumber = 0;
				FlxTween.cancelTweensOf(tc);
				FlxTween.tween(tc, {curNumber: tc.neededNumber}, 0.45, {ease: FlxEase.quartOut});
			});
		}

		// official V-Slice scorePopin (measured real_offset = (210, 31)
		var scorePopin = new FlxSprite(-199, 487);
		scorePopin.frames = Paths.getSparrowAtlas('resultScreen/scorePopin');
		scorePopin.animation.addByPrefix('score', 'tally score', 24, false);
		scorePopin.origin.set(0, 0);
		scorePopin.offset.set(0, 0);
		scorePopin.scale.set(0.88, 0.88);
		scorePopin.antialiasing = ClientPrefs.data.antialiasing;
		scorePopin.visible = false;
		scorePopin.scrollFactor.set();
		scorePopin.cameras = [camUI];
		add(scorePopin);
		scheduleTimer(22 / 24, _ -> {
			if (scorePopin == null || !scorePopin.exists) return;
			scorePopin.visible = true;
			scorePopin.animation.play('score');
		});

		// official V-Slice rolling digital score (DIGITAL0005 frameXY = (15, -16)
		_scoreDisplay = new OnlineScoreDisplay(32, 566, 7, 0, 0.78, camUI);
		_scoreDisplay.visible = false;
		add(_scoreDisplay);
		scheduleTimer(26 / 24, _ -> {
			if (_scoreDisplay == null || !_scoreDisplay.exists || _scoreDisplay.visible) return;
			_scoreDisplay.visible = true;
			_scoreDisplay.animateNumbers();
		});

		if (pCount > 1)
		{
			_inspectLbl = makeVcrText(262, 540, 290, '', 16, 0xFFFFE044, LEFT, 2.5);
			add(_inspectLbl);
		}

		// official V-Slice top black angled bar + animated "RESULTS" + difficulty badge + song name + winner callout
		var topBarGfx = Paths.image('resultScreen/topBarBlack');
		var topBar = new FlxSprite(0, -148);
		if (topBarGfx != null)
		{
			topBar.loadGraphic(topBarGfx);
			topBar.origin.set(0, 0);
			topBar.scale.set(FlxG.width / Math.max(1.0, topBar.frameWidth), 1.0);
		}
		else
		{
			topBar.makeGraphic(FlxG.width, 112, 0xFF000000);
		}
		topBar.antialiasing = ClientPrefs.data.antialiasing;
		topBar.scrollFactor.set();
		topBar.cameras = [camUI];
		add(topBar);
		FlxTween.tween(topBar, {y: -24}, 0.28, {ease: FlxEase.quartOut, startDelay: 0.06});

		// official V-Slice "RESULTS" (measured real_offset = (571, 12)
		var resultsAnim = new FlxSprite(-459, -13);
		resultsAnim.frames = Paths.getSparrowAtlas('resultScreen/results');
		resultsAnim.animation.addByPrefix('result', 'results instance 1', 24, false);
		resultsAnim.origin.set(0, 0);
		resultsAnim.offset.set(0, 0);
		resultsAnim.scale.set(0.78, 0.78);
		resultsAnim.antialiasing = ClientPrefs.data.antialiasing;
		resultsAnim.visible = false;
		resultsAnim.scrollFactor.set();
		resultsAnim.cameras = [camUI];
		add(resultsAnim);
		scheduleTimer(4 / 24, _ -> {
			if (resultsAnim == null || !resultsAnim.exists) return;
			resultsAnim.visible = true;
			resultsAnim.animation.play('result');
		});

		// difficulty badge (official diff_*.png or clean outlined VCR fallback for custom mod difficulties)
		var diffRaw:String = (_data != null && _data.diff != null && _data.diff.trim().length > 0) ? _data.diff.trim() : 'hard';
		var diffKey = diffRaw.toLowerCase();
		var diffPath:String = switch (diffKey)
		{
			case 'easy': 'resultScreen/diff_easy';
			case 'normal': 'resultScreen/diff_normal';
			case 'hard': 'resultScreen/diff_hard';
			case 'erect': 'resultScreen/diff_erect';
			case 'nightmare': 'resultScreen/diff_nightmare';
			default: '';
		};
		var songTitleX = 605.0;
		var diffGfx:FlxGraphic = (diffPath.length > 0) ? Paths.image(diffPath) : null;
		if (diffGfx != null)
		{
			var diffSpr = new FlxSprite(462, -64).loadGraphic(diffGfx);
			diffSpr.origin.set(0, 0);
			diffSpr.scale.set(0.82, 0.82);
			diffSpr.antialiasing = ClientPrefs.data.antialiasing;
			diffSpr.scrollFactor.set();
			diffSpr.cameras = [camUI];
			add(diffSpr);
			FlxTween.tween(diffSpr, {y: 16}, 0.28, {ease: FlxEase.quartOut, startDelay: 0.08});
			songTitleX = 462 + Math.round(diffSpr.frameWidth * 0.82) + 18;
		}
		else
		{
			var customDiff = makeVcrText(462, -58, 150, diffRaw.toUpperCase(), 24, 0xFFFF5E7E, LEFT, 3.0);
			add(customDiff);
			FlxTween.tween(customDiff, {y: 22}, 0.28, {ease: FlxEase.quartOut, startDelay: 0.08});
			songTitleX = 462 + Math.min(155, customDiff.textField.textWidth + 24);
		}

		// official V-Slice hand-drawn tilted song title (tardlingSpritesheet)
		var songTitleRaw:String = (_data != null && _data.song != null && _data.song.trim().length > 0) ? _data.song.trim() : 'Online Match';
		var fontGfx = Paths.image('resultScreen/tardlingSpritesheet');
		Paths.bypassMods = prevBypass;

		if (fontGfx != null)
		{
			var fontLetters = "AaBbCcDdEeFfGgHhiIJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz:1234567890().-";
			var songBmp = new FlxBitmapText(FlxBitmapFont.fromMonospace(fontGfx, fontLetters, FlxPoint.get(49, 61)));
			songBmp.text = sanitizeTardlingTitle(songTitleRaw);
			songBmp.letterSpacing = -15;
			songBmp.origin.set(0, 0);
			var maxW = Math.max(240.0, (FlxG.width - 28.0) - (songTitleX + 10.0));
			var fitSc = Math.min(0.80, maxW / Math.max(1.0, songBmp.width));
			songBmp.scale.set(fitSc, fitSc);
			songBmp.angle = -3.8;
			songBmp.x = songTitleX + 10;
			songBmp.y = -64;
			songBmp.antialiasing = ClientPrefs.data.antialiasing;
			songBmp.scrollFactor.set();
			songBmp.cameras = [camUI];
			add(songBmp);
			FlxTween.tween(songBmp, {y: 16}, 0.28, {ease: FlxEase.quartOut, startDelay: 0.10});
		}
		else
		{
			var maxTitleW = Math.max(240, (FlxG.width - 28) - songTitleX);
			var songTxt = makeVcrText(songTitleX, -62, maxTitleW, songTitleRaw.toUpperCase(), 30, 0xFFFFFFFF, LEFT, 3.0);
			add(songTxt);
			FlxTween.tween(songTxt, {y: 18}, 0.28, {ease: FlxEase.quartOut, startDelay: 0.10});
		}

		// top-Right raw FNF arcade standings over the dark philly sky
		if (pCount > 0)
		{
			var twoCol = pCount > 4;
			var startY = 104.0;
			var rowH = 32;

			if (twoCol)
			{
				var gapX = 16.0;
				var totalW = Math.min(700.0, FlxG.width - 564.0);
				var colW:Float = Math.floor((totalW - gapX) * 0.5);
				var startX = FlxG.width - totalW - 14.0;

				for (i in 0...pCount)
				{
					var r = results[i];
					var col = rankColor(i);
					var colI:Int = i < 4 ? 0 : 1;
					var rowI:Int = i % 4;
					var cx0:Float = startX + colI * (colW + gapX);
					var ry:Float = startY + rowI * rowH;
					var cy = ry + rowH * 0.5;
					var isMe = (r.id == OnlineManager.myId);

					var arrowTxt = makeVcrText(cx0 - 16, ry + 6, 16, '>', 16, 0xFFFFE044, LEFT, 2.2);
					arrowTxt.visible = false;
					add(arrowTxt);

					var posTxt = makeVcrText(cx0, ry + 6, 30, '#${i + 1}', 16, col, LEFT, 2.4);
					add(posTxt);

					spawnPlayerAvatarSlot(r, cx0 + 40, cy, 22, col, 0);

					var dispName = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
					if (r.ratingFC == 'Left') dispName += ' [L]';
					else if (isMe) dispName += '*';
					if (dispName.length > 11) dispName = dispName.substr(0, 10) + '..';
					var nameTxt = makeVcrText(cx0 + 56, ry + 6, colW - 196, dispName, 16, 0xFFFFFFFF, LEFT, 2.4);
					add(nameTxt);

					var accTxt = makeVcrText(cx0 + colW - 146, ry + 7, 58, formatAcc(r.accuracy), 14, col, RIGHT, 2.2);
					add(accTxt);

					var scTxt = makeVcrText(cx0 + colW - 86, ry + 6, 86, formatNumber(r.score), 16, 0xFFFFFFFF, RIGHT, 2.4);
					add(scTxt);

					_standingRows.push({
						playerIdx: i,
						hitX: cx0 - 16,
						hitY: ry,
						hitW: colW + 16,
						hitH: rowH,
						selBg: null,
						arrowTxt: arrowTxt
					});
				}
			}
			else
			{
				var listW = Math.min(595.0, FlxG.width - 665.0);
				var listX = FlxG.width - listW - 24.0;

				for (i in 0...pCount)
				{
					var r = results[i];
					var col = rankColor(i);
					var ry:Float = startY + i * rowH;
					var cy = ry + rowH * 0.5;
					var isMe = (r.id == OnlineManager.myId);

					var arrowTxt = makeVcrText(listX - 20, ry + 5, 18, '>', 18, 0xFFFFE044, LEFT, 2.5);
					arrowTxt.visible = false;
					add(arrowTxt);

					var posTxt = makeVcrText(listX, ry + 5, 42, '#${i + 1}', 19, col, LEFT, 2.8);
					add(posTxt);

					spawnPlayerAvatarSlot(r, listX + 50, cy, 24, col, 0);

					var dispName = OnlineManager.resolveDisplayName(r.id, r.name, r.isAccount, r.displayName);
					if (r.ratingFC == 'Left') dispName += ' [LEFT]';
					else if (isMe) dispName += ' (YOU)';
					if (dispName.length > 18) dispName = dispName.substr(0, 17) + '..';
					var nameTxt = makeVcrText(listX + 72, ry + 5, listW - 300, dispName, 19, 0xFFFFFFFF, LEFT, 2.8);
					add(nameTxt);

					var accTxt = makeVcrText(listX + listW - 224, ry + 6, 84, formatAcc(r.accuracy), 17, col, RIGHT, 2.5);
					add(accTxt);

					var scTxt = makeVcrText(listX + listW - 134, ry + 5, 134, formatNumber(r.score), 20, 0xFFFFFFFF, RIGHT, 2.8);
					add(scTxt);

					_standingRows.push({
						playerIdx: i,
						hitX: listX - 24,
						hitY: ry,
						hitW: listW + 24,
						hitH: rowH,
						selBg: null,
						arrowTxt: arrowTxt
					});
				}
			}
		}

		var initialIdx:Int = (myIdx >= 0) ? myIdx : 0;
		selectInspectedPlayer(initialIdx, false);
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
		FlxG.sound.play(Paths.sound('confirmMenu', false));
		if (OnlineManager.connected && OnlineManager.room != null)
			MusicBeatState.switchState(new OnlineRoomState());
		else
			MusicBeatState.switchState(new OnlineMenuState());
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_exiting) return;
		_openTime += elapsed;

		if (OnlineAvatarManager.version != _lastAvatarVer)
		{
			_lastAvatarVer = OnlineAvatarManager.version;
			refreshPendingAvatars();
		}

		for (act in _stageActors)
		{
			if (act == null || act.char == null || !act.char.exists) continue;
			if (act.rimShader != null && act.char.frame != null)
				act.rimShader.updateFrameInfo(act.char.frame);
		}

		_beatAccum += elapsed;
		if (_beatAccum >= 0.52)
		{
			_beatAccum -= 0.52;
			_beatCount++;
			for (act in _stageActors)
			{
				if (act == null || act.char == null || !act.char.exists) continue;
				if (act.defeated && (_beatCount % 2 != 0)) continue;
				try
				{
					act.char.dance();
				}
				catch (_:Dynamic) {}
			}
		}

		// re-apply scaled animation offset EVERY frame so characters with idle
		for (act in _stageActors)
		{
			if (act == null || act.char == null || !act.char.exists) continue;
			var g = act.grounded;
			if (g != null && Math.abs(g.heightScale - 1.0) > 0.002 && !act.char.isVSliceChar && !act.char.isAnimateAtlas)
			{
				var curAnim = act.char.getAnimationName();
				var da = curAnim != null ? act.char.animOffsets.get(curAnim) : null;
				var ax:Float = da != null ? da[0] : g.idleRawX;
				var ay:Float = da != null ? da[1] : g.idleRawY;
				act.char.offset.set(
					g.baseOffX + (ax - g.idleRawX) * g.heightScale,
					g.baseOffY + (ay - g.idleRawY) * g.heightScale
				);
			}
		}

		// keyboard navigation through standings strip to inspect each player's tallies
		if (_standingRows.length > 1)
		{
			if (controls.UI_UP_P)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				selectInspectedPlayer(_selectedIdx - 1, true);
			}
			else if (controls.UI_DOWN_P)
			{
				FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
				selectInspectedPlayer(_selectedIdx + 1, true);
			}
		}

		// mouse / touch interaction: click/tap a standings row to inspect player
		if (FlxG.mouse.justPressed)
		{
			var mp = FlxG.mouse.getScreenPosition(camUI);
			var hitRow = false;
			for (row in _standingRows)
			{
				if (mp.x >= row.hitX && mp.x <= row.hitX + row.hitW && mp.y >= row.hitY && mp.y <= row.hitY + row.hitH)
				{
					hitRow = true;
					if (row.playerIdx != _selectedIdx)
					{
						FlxG.sound.play(Paths.sound('scrollMenu', false), 0.45);
						selectInspectedPlayer(row.playerIdx, true);
					}
					break;
				}
			}
			mp.put();
			#if mobile
			if (!hitRow && _openTime >= 0.55)
			{
				goBackToLobby();
				return;
			}
			#end
		}

		if (controls.ACCEPT || controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
			goBackToLobby();
	}

	override function destroy()
	{
		for (t in _timers)
			if (t != null) t.cancel();
		_timers = [];
		stopResultsMusic();

		for (ch in _stageChars)
			if (ch != null) try { ch.destroy(); } catch (_:Dynamic) {}
		_stageChars = [];
		_stageActors = [];
		_avatarSlots = [];
		_standingRows = [];

		for (g in _ownedGraphics)
		{
			if (g != null)
			{
				try
				{
					g.persist = false;
					g.destroyOnNoUse = true;
					FlxG.bitmap.remove(g);
				}
				catch (_:Dynamic) {}
			}
		}
		_ownedGraphics = [];
		super.destroy();
	}
}

private class OnlineTallyCounter extends FlxTypedSpriteGroup<FlxSprite>
{
	public var curNumber:Float = 0;
	public var neededNumber:Int = 0;
	public var flavour:Int = 0xFFFFFFFF;
	var _digitScale:Float = 0.88;
	var _cam:FlxCamera = null;
	var _lastDrawn:Int = -1;

	public function new(x:Float, y:Float, neededNumber:Int = 0, flavour:Int = 0xFFFFFFFF, digitScale:Float = 0.88, ?cam:FlxCamera)
	{
		super(x, y);
		this.flavour = flavour;
		this.neededNumber = neededNumber < 0 ? 0 : neededNumber;
		this._digitScale = digitScale;
		this._cam = cam;
		scrollFactor.set();
		if (cam != null) cameras = [cam];
		drawNumbers();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		var rounded = Math.round(curNumber);
		if (rounded != _lastDrawn)
			drawNumbers();
	}

	function drawNumbers()
	{
		var temp = Math.round(curNumber);
		if (temp < 0) temp = 0;
		_lastDrawn = temp;

		var digits:Array<Int> = [];
		while (temp > 0)
		{
			digits.push(temp % 10);
			temp = Math.floor(temp / 10);
		}
		if (digits.length == 0) digits.push(0);
		digits.reverse();

		var stepX = 35.0 * _digitScale;
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		for (ind => num in digits)
		{
			if (ind >= members.length)
			{
				var spr = new FlxSprite(ind * stepX, 0);
				spr.frames = Paths.getSparrowAtlas('resultScreen/tallieNumber');
				for (i in 0...10)
					spr.animation.addByPrefix(Std.string(i), '$i small', 24, false);
				spr.animation.play(Std.string(num));
				spr.origin.set(0, 0);
				spr.offset.set(0, 0);
				spr.scale.set(_digitScale, _digitScale);
				spr.antialiasing = ClientPrefs.data.antialiasing;
				spr.color = flavour;
				spr.scrollFactor.set();
				if (_cam != null) spr.cameras = [_cam];
				add(spr);
			}
			else
			{
				var spr = members[ind];
				spr.animation.play(Std.string(num));
				spr.color = flavour;
				spr.visible = true;
			}
		}
		Paths.bypassMods = prevBypass;
		for (i in digits.length...members.length)
			members[i].visible = false;
	}
}

private class OnlineScoreDisplay extends FlxTypedSpriteGroup<OnlineScoreDigit>
{
	public var scoreStart:Int = 0;
	var _timers:Array<FlxTimer> = [];

	public function new(x:Float, y:Float, digitCount:Int, finalScore:Int, digitScale:Float = 0.78, ?cam:FlxCamera)
	{
		super(x, y);
		scrollFactor.set();
		if (cam != null) cameras = [cam];
		var stepX:Float = Math.round(64.0 * digitScale * 0.96);
		var prevBypass = Paths.bypassMods;
		Paths.bypassMods = true;
		for (i in 0...digitCount)
		{
			var d = new OnlineScoreDigit(i * stepX, 0, digitScale, cam);
			add(d);
		}
		Paths.bypassMods = prevBypass;
		setScoreValue(finalScore);
	}

	public function setScore(val:Int, animate:Bool)
	{
		cancelTimers();
		for (m in members)
			if (m != null) m.cancelInternal();
		setScoreValue(val);
		if (animate)
		{
			animateNumbers();
		}
		else
		{
			for (m in members)
			{
				if (m == null) continue;
				if (m.finalDigit >= 0 && m.finalDigit <= 9)
					m.snapToFinal();
				else
					m.setDisabled();
			}
		}
	}

	function setScoreValue(val:Int)
	{
		if (members == null || members.length == 0) return;
		var clamped:Int = val < 0 ? 0 : val;
		var maxVal = Std.int(Math.min(2147483647, Math.pow(10, members.length) - 1));
		if (clamped > maxVal) clamped = maxVal;

		var loopNum:Int = members.length - 1;
		scoreStart = 0;
		if (clamped == 0)
		{
			scoreStart = 1;
			members[loopNum].finalDigit = 0;
			loopNum--;
		}
		else
		{
			while (clamped > 0 && loopNum >= 0)
			{
				scoreStart++;
				members[loopNum].finalDigit = clamped % 10;
				clamped = Math.floor(clamped / 10);
				loopNum--;
			}
		}
		while (loopNum >= 0)
		{
			members[loopNum].finalDigit = 0;
			members[loopNum].digit = 0;
			loopNum--;
		}
		scoreStart = members.length;
	}

	public function animateNumbers()
	{
		cancelTimers();
		for (i in 0...members.length)
		{
			var idx = i;
			var t = new FlxTimer().start(idx * (1.2 / 24.0), _ -> {
				if (members == null || idx >= members.length || members[idx] == null) return;
				members[idx].finalDelay = Math.max(0, (members.length - idx) * 0.6);
				members[idx].playAnim();
				members[idx].shuffle();
			});
			_timers.push(t);
		}
	}

	function cancelTimers()
	{
		for (t in _timers)
			if (t != null) t.cancel();
		_timers = [];
	}

	override function destroy()
	{
		cancelTimers();
		super.destroy();
	}
}

private class OnlineScoreDigit extends FlxSprite
{
	public var digit(default, set):Int = 10;
	public var finalDigit:Int = 0;
	public var glow:Bool = true;
	public var finalDelay:Float = 0;
	var _shuffleTimer:FlxTimer = null;
	var _glowTimer:FlxTimer = null;

	static final NUM_NAMES:Array<String> = [
		'ZERO', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE', 'DISABLED'
	];

	function set_digit(val:Int):Int
	{
		if (val >= 0 && val < NUM_NAMES.length && (animation.curAnim == null || animation.curAnim.name != NUM_NAMES[val]))
		{
			if (glow)
			{
				animation.play(NUM_NAMES[val], true, false, 0);
				glow = false;
			}
			else
			{
				animation.play(NUM_NAMES[val], true, false, 4);
			}
		}
		return digit = val;
	}

	public function new(x:Float, y:Float, digitScale:Float = 0.78, ?cam:FlxCamera)
	{
		super(x, y);
		frames = Paths.getSparrowAtlas('resultScreen/score-digital-numbers');
		for (i in 0...10)
			animation.addByPrefix(NUM_NAMES[i], '${NUM_NAMES[i]} DIGITAL', 24, false);
		animation.addByPrefix('DISABLED', 'DISABLED', 24, false);
		animation.addByPrefix('GONE', 'GONE', 24, false);
		origin.set(0, 0);
		offset.set(0, 0);
		scale.set(digitScale, digitScale);
		antialiasing = ClientPrefs.data.antialiasing;
		scrollFactor.set();
		if (cam != null) cameras = [cam];
		digit = 0;
		animation.play('ZERO', true, false, 4);
	}

	public function snapToFinal()
	{
		cancelInternal();
		glow = false;
		digit = finalDigit;
		if (finalDigit >= 0 && finalDigit <= 9)
			animation.play(NUM_NAMES[finalDigit], true, false, 4);
	}

	public function setDisabled()
	{
		cancelInternal();
		digit = 10;
		animation.play('DISABLED', true);
	}

	public function playAnim()
	{
		if (digit >= 0 && digit < NUM_NAMES.length)
			animation.play(NUM_NAMES[digit], true, false, 0);
	}

	public function shuffle()
	{
		cancelInternal();
		var duration = 24 / 24;
		var interval = 1 / 24;
		_shuffleTimer = new FlxTimer().start(interval, function(t:FlxTimer) {
			if (!exists || animation == null) return;
			var nextD:Int = digit + 1;
			if (nextD > 9 || nextD < 0) nextD = 0;
			digit = nextD;
			if (t.loops > 0 && t.loopsLeft == 0)
				finishShuffleTween();
		}, Std.int(duration / interval));
	}

	function finishShuffleTween()
	{
		FlxTween.cancelTweensOf(this);
		FlxTween.num(0.0, finalDigit, 14 / 24, {
			ease: FlxEase.quadOut,
			onComplete: _ -> {
				if (!exists || animation == null) return;
				digit = finalDigit;
				_glowTimer = new FlxTimer().start(finalDelay / 24, _ -> {
					if (exists && animation != null && animation.curAnim != null)
						animation.play(animation.curAnim.name, true, false, 0);
				});
			}
		}, function(v:Float) {
			if (exists) digit = Math.floor(v);
		});
	}

	public function cancelInternal()
	{
		if (_shuffleTimer != null) { _shuffleTimer.cancel(); _shuffleTimer = null; }
		if (_glowTimer != null) { _glowTimer.cancel(); _glowTimer = null; }
		FlxTween.cancelTweensOf(this);
	}

	override function destroy()
	{
		cancelInternal();
		super.destroy();
	}
}
