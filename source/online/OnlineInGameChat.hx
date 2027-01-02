package online;

import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import online.OnlineManager.OnlineChatEntry;
import openfl.display.BitmapData;
import openfl.display.Shape;

using StringTools;

typedef InGameSpeakerAnchor =
{
	var x:Float;
	var y:Float;
	var bfSide:Bool;
}

private typedef InGameChatBubble =
{
	var ownerKey:String;
	var fromId:String;
	var bg:FlxSprite;
	var tail:FlxSprite;
	var nameTxt:FlxText;
	var msgTxt:FlxText;
	var emojis:Array<FlxSprite>;
	var bubW:Int;
	var bubH:Int;
	var tailRelX:Float;
	var tailRelY:Float;
	var nameRelX:Float;
	var nameRelY:Float;
	var msgRelX:Float;
	var msgRelY:Float;
	var emojiRelXs:Array<Float>;
	var emojiRelYs:Array<Float>;
	var curX:Float;
	var curY:Float;
	var life:Float;
	var maxLife:Float;
}

class OnlineInGameChat extends FlxGroup
{
	public static var activeInstance:OnlineInGameChat = null;

	public var isOpen(default, null):Bool = false;

	var cam:FlxCamera;
	var chatCam:FlxCamera;
	var _feedScrollOffset:Int = 0;
	var onPauseClick:Void->Void;
	public var onEmoteClick:Void->Void = null;
	var showPcPauseBtn:Bool;
	var resolveSpeakerAnchor:String->Null<InGameSpeakerAnchor>;
	var leaderboardHud:OnlineLeaderboardHud;

	// live floating speech bubbles above characters during gameplay
	var bubbleGroup:FlxGroup;
	var _bubbles:Map<String, InGameChatBubble> = new Map();

	// top-right game-aesthetic circular buttons
	var chatBtnBg:FlxSprite;
	var chatBtnIcon:FlxSprite;
	var unreadDot:FlxSprite;
	var lbBtnBg:FlxSprite;
	var lbBtnIconShown:FlxSprite;
	var lbBtnIconHidden:FlxSprite;
	var micBtnBg:FlxSprite;
	var micBtnRing:FlxSprite;
	var micBtnIcon:FlxSprite;
	var micBtnEqBars:Array<FlxSprite> = [];
	var micLastState:Int = -1; // 0=muted, 1=open, 2=speaking
	var emoteBtnBg:FlxSprite;
	var emoteBtnIcon:FlxSprite;
	var voiceHudBg:FlxSprite;
	var voiceHudAvatar:FlxSprite;
	var voiceHudAvatarKey:String = '';
	var voiceHudIcon:FlxSprite;
	var voiceHudTxt:FlxText;
	var voiceHudBars:Array<FlxSprite> = [];
	var _voiceHudPhase:Float = 0.0;
	var pcPauseBg:FlxSprite;
	var pcPauseIcon:FlxSprite;

	// floating toast feed (visible while drawer is closed) with vector emoji sprites
	var toastBg:FlxSprite;
	var toastAccent:FlxSprite;
	var toastLinesGroup:FlxGroup;
	var toastTextGroup:FlxGroup;
	var toastRowPairs:Array<{prefix:FlxText, body:FlxText}> = [];
	var toastSprites:Array<FlxSprite> = [];
	var toastTimer:Float = 0;
	var recentToastEntries:Array<OnlineChatEntry> = [];
	var toastX:Float = 0;
	var toastY:Float = 96;
	var toastW:Int = 400;

	// interactive glass chat drawer with rich vector-emoji feed & full 12-emoji bar
	var drawerGroup:FlxGroup;
	var feedRowsGroup:FlxGroup;
	var feedRowPairs:Array<{prefix:FlxText, body:FlxText}> = [];
	var drawerX:Float = 0;
	var drawerY:Float = 0;
	var drawerW:Int = 446;
	var drawerH:Int = 318;
	var feedEmptyTxt:FlxText;
	var drawerOnlineTxt:FlxText = null;
	var inputField:MiuixInputField;
	var sendBtn:MiuixButton;
	var closeBtn:MiuixButton;
	var quickBtns:Array<MiuixButton> = [];

	var _unreadCount:Int = 0;
	var _wasMouseVisible:Bool = false;
	var _closedCooldownFrames:Int = 0;
	var _focusInputNextFrame:Bool = false;
	var _feedDirty:Bool = true;
	var _lastFeedLogCount:Int = -1;
	var _lastFeedScroll:Int = -999;
	var drawerHintTxt:FlxText = null;

	public static inline function getEmoteButtonX():Float
	{
		return FlxG.width - 400;
	}

	public static inline function getMicButtonX():Float
	{
		return FlxG.width - 322;
	}

	public static inline function getLeaderboardButtonX():Float
	{
		return FlxG.width - 244;
	}

	public static inline function getChatButtonX():Float
	{
		return FlxG.width - 166;
	}

	public static inline function getChatButtonY():Float
	{
		return 20;
	}

	public static inline function getChatButtonSize():Int
	{
		return 68;
	}

	public static function isBlockingTouch():Bool
	{
		if (OnlineEmoteWheel.isAnyOpen()) return true;
		return activeInstance != null && activeInstance.exists && activeInstance.isOpen;
	}

	public static function isPointOverChatButton(sx:Float, sy:Float):Bool
	{
		if (OnlineEmoteWheel.isAnyOpen()) return true;
		if (OnlineEmoteWheel.isPointOverSoloButton(sx, sy)) return true;
		if (activeInstance == null || !activeInstance.exists) return false;
		var bx = getChatButtonX();
		var by = getChatButtonY();
		var bs = getChatButtonSize();
		if (sx >= bx - 10 && sx < bx + bs + 10 && sy >= by - 10 && sy < by + bs + 10)
			return true;
		if (activeInstance.lbBtnBg != null)
		{
			var lbx = getLeaderboardButtonX();
			if (sx >= lbx - 10 && sx < lbx + bs + 10 && sy >= by - 10 && sy < by + bs + 10)
				return true;
		}
		if (activeInstance.micBtnBg != null)
		{
			var mx = getMicButtonX();
			if (sx >= mx - 10 && sx < mx + bs + 10 && sy >= by - 10 && sy < by + bs + 10)
				return true;
		}
		if (activeInstance.emoteBtnBg != null && activeInstance.emoteBtnBg.visible)
		{
			var ex = getEmoteButtonX();
			if (sx >= ex - 10 && sx < ex + bs + 10 && sy >= by - 10 && sy < by + bs + 10)
				return true;
		}
		return false;
	}

	public function setEmoteHandler(cb:Void->Void)
	{
		onEmoteClick = cb;
		var show:Bool = (cb != null);
		if (emoteBtnBg != null) emoteBtnBg.visible = show;
		if (emoteBtnIcon != null) emoteBtnIcon.visible = show;
	}

	public static function makeEmoteIconBitmap(size:Int):BitmapData
	{
		var sc = 2;
		var sz = size * sc;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var shp = new Shape();
		var g = shp.graphics;
		var cx = sz * 0.5;
		var cy = sz * 0.5;
		var r = sz * 0.235;
		var st = Math.max(3.6, sz * 0.044);
		g.lineStyle(st, 0xF4F6FA, 0.96);
		g.drawCircle(cx, cy, r);
		g.lineStyle(0, 0, 0);
		g.beginFill(0xF4F6FA, 0.96);
		g.drawCircle(cx - r * 0.36, cy - r * 0.22, sz * 0.032);
		g.drawCircle(cx + r * 0.36, cy - r * 0.22, sz * 0.032);
		g.endFill();
		g.lineStyle(st * 0.9, 0xF4F6FA, 0.96);
		g.moveTo(cx - r * 0.44, cy + r * 0.14);
		g.curveTo(cx, cy + r * 0.62, cx + r * 0.44, cy + r * 0.14);
		bmp.draw(shp, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	public function new(camera:FlxCamera, showPcPauseButton:Bool, ?onPausePressed:Void->Void, ?speakerAnchorResolver:String->Null<InGameSpeakerAnchor>, ?leaderboard:OnlineLeaderboardHud, ?underlayCamera:FlxCamera)
	{
		super();
		this.cam = camera;
		this.chatCam = (underlayCamera != null) ? underlayCamera : camera;
		this.showPcPauseBtn = showPcPauseButton;
		this.onPauseClick = onPausePressed;
		this.resolveSpeakerAnchor = speakerAnchorResolver;
		this.leaderboardHud = leaderboard;
		activeInstance = this;

		bubbleGroup = new FlxGroup();
		add(bubbleGroup);

		buildTopButtons();
		buildFloatingToast();
		buildDrawer();

		OnlineManager.onInGameChatAdded = onIncomingChat;
		refreshFeed();
	}

	function buildTopButtons()
	{
		var btnSize:Int = getChatButtonSize();
		var chatX:Float = getChatButtonX();
		var chatY:Float = getChatButtonY();
		var pauseX:Float = FlxG.width - 88;
		var pauseY:Float = 20;

		var isVSlice:Bool = mobile.TouchHitbox.isVSliceActiveInGameplay();
		var baseBgAlpha:Float = isVSlice ? 0.42 : Math.max(0.32, ClientPrefs.data.hitboxAlpha * 0.55);
		var baseIconAlpha:Float = isVSlice ? 0.90 : Math.max(0.65, ClientPrefs.data.hitboxAlpha);

		var pCircle = Paths.image('pauseCircle');

		// circular Miuix frosted chat button
		chatBtnBg = new FlxSprite(chatX, chatY, makeMiuixMicCircleBg(btnSize, 0));
		chatBtnBg.antialiasing = true;
		chatBtnBg.alpha = 0.96;
		chatBtnBg.scrollFactor.set();
		chatBtnBg.cameras = [cam];
		add(chatBtnBg);

		chatBtnIcon = new FlxSprite(chatX, chatY, makeChatBubbleIconBitmap(btnSize));
		chatBtnIcon.antialiasing = true;
		chatBtnIcon.alpha = 0.98;
		chatBtnIcon.scrollFactor.set();
		chatBtnIcon.cameras = [cam];
		add(chatBtnIcon);

		// unread notification badge dot
		unreadDot = new FlxSprite(chatX + btnSize - 17, chatY + 4).loadGraphic(MiuixUI.makeCircleBitmap(14, MiuixUI.COL_PRIMARY));
		unreadDot.scrollFactor.set();
		unreadDot.cameras = [cam];
		unreadDot.visible = false;
		add(unreadDot);

		// circular Miuix frosted leaderboard hide/show toggle button right beside chat
		if (leaderboardHud != null)
		{
			var lbX:Float = getLeaderboardButtonX();
			var lbY:Float = getChatButtonY();
			lbBtnBg = new FlxSprite(lbX, lbY, makeMiuixMicCircleBg(btnSize, 0));
			lbBtnBg.antialiasing = true;
			lbBtnBg.alpha = 0.96;
			lbBtnBg.scrollFactor.set();
			lbBtnBg.cameras = [cam];
			add(lbBtnBg);

			lbBtnIconShown = new FlxSprite(lbX, lbY, makeLeaderboardIconBitmap(btnSize, false));
			lbBtnIconShown.antialiasing = true;
			lbBtnIconShown.alpha = 0.98;
			lbBtnIconShown.scrollFactor.set();
			lbBtnIconShown.cameras = [cam];
			add(lbBtnIconShown);

			lbBtnIconHidden = new FlxSprite(lbX, lbY, makeLeaderboardIconBitmap(btnSize, true));
			lbBtnIconHidden.antialiasing = true;
			lbBtnIconHidden.alpha = 0.98;
			lbBtnIconHidden.scrollFactor.set();
			lbBtnIconHidden.cameras = [cam];
			add(lbBtnIconHidden);

			syncLeaderboardButtonVisuals();
		}

		// circular Miuix frosted voice chat mic button right beside leaderboard
		var micX:Float = getMicButtonX();
		var micY:Float = getChatButtonY();
		micBtnBg = new FlxSprite(micX, micY, makeMiuixMicCircleBg(btnSize, 0));
		micBtnBg.antialiasing = true;
		micBtnBg.alpha = 0.96;
		micBtnBg.scrollFactor.set();
		micBtnBg.cameras = [cam];
		add(micBtnBg);

		micBtnRing = new FlxSprite(micX - 3, micY - 3, makeMiuixMicSpeakingRing(btnSize + 6));
		micBtnRing.antialiasing = true;
		micBtnRing.scrollFactor.set();
		micBtnRing.cameras = [cam];
		micBtnRing.visible = false;
		add(micBtnRing);

		micBtnIcon = new FlxSprite(micX, micY, makeMiuixMicGlyphBitmap(btnSize, OnlineVoiceChat.micEnabled ? 1 : 0));
		micBtnIcon.antialiasing = true;
		micBtnIcon.alpha = 0.98;
		micBtnIcon.scrollFactor.set();
		micBtnIcon.cameras = [cam];
		add(micBtnIcon);

		micBtnEqBars = [];
		for (mbi in 0...3)
		{
			var mb = new FlxSprite(micX + btnSize * 0.62 + mbi * 5, micY + btnSize * 0.44).makeGraphic(3, 1, 0xFF36DA7A, false, '__ouik_mic_eq_3x1');
			mb.origin.set(0, 0.5);
			mb.scale.set(1.0, 6.0);
			mb.scrollFactor.set();
			mb.cameras = [cam];
			mb.visible = false;
			add(mb);
			micBtnEqBars.push(mb);
		}
		micLastState = OnlineVoiceChat.micEnabled ? 1 : 0;

		// circular Miuix frosted in-Round emote wheel button to the left of mic
		var emX:Float = getEmoteButtonX();
		var emY:Float = getChatButtonY();
		emoteBtnBg = new FlxSprite(emX, emY, makeMiuixMicCircleBg(btnSize, 0));
		emoteBtnBg.antialiasing = true;
		emoteBtnBg.alpha = 0.96;
		emoteBtnBg.scrollFactor.set();
		emoteBtnBg.cameras = [cam];
		emoteBtnBg.visible = (onEmoteClick != null);
		add(emoteBtnBg);

		emoteBtnIcon = new FlxSprite(emX, emY, makeEmoteIconBitmap(btnSize));
		emoteBtnIcon.antialiasing = true;
		emoteBtnIcon.alpha = 0.98;
		emoteBtnIcon.scrollFactor.set();
		emoteBtnIcon.cameras = [cam];
		emoteBtnIcon.visible = (onEmoteClick != null);
		add(emoteBtnIcon);

		// Miuix frosted live speaker pill below top-right cluster (avatar + @name + 3 minimal EQ bars)
		var vhW = 166;
		var vhH = 34;
		var vhX:Float = FlxG.width - vhW - 18;
		var vhY:Float = getChatButtonY() + btnSize + 12;
		voiceHudBg = new FlxSprite(vhX, vhY);
		voiceHudBg.loadGraphic(OnlineUiKit.buildFrostedCardBitmap(null, vhX, vhY, vhW, vhH, 17, 0xB812141A, 0x4EFFFFFF, 1.1, 0.14));
		voiceHudBg.antialiasing = true;
		voiceHudBg.scrollFactor.set();
		voiceHudBg.cameras = [cam];
		voiceHudBg.visible = false;
		add(voiceHudBg);

		voiceHudAvatar = new FlxSprite(vhX + 7, vhY + 6);
		voiceHudAvatar.scrollFactor.set();
		voiceHudAvatar.cameras = [cam];
		voiceHudAvatar.visible = false;
		add(voiceHudAvatar);

		voiceHudIcon = new FlxSprite(vhX + 7, vhY + 6, makeMiniUserGlyphBitmap(22));
		voiceHudIcon.antialiasing = true;
		voiceHudIcon.scrollFactor.set();
		voiceHudIcon.cameras = [cam];
		voiceHudIcon.visible = false;
		add(voiceHudIcon);

		voiceHudTxt = new FlxText(vhX + 35, vhY + 9, vhW - 72, '', 13);
		voiceHudTxt.setFormat(Paths.font('loadScreenBold.ttf'), 13, 0xFFF4F6FA, LEFT);
		voiceHudTxt.antialiasing = true;
		voiceHudTxt.scrollFactor.set();
		voiceHudTxt.cameras = [cam];
		voiceHudTxt.wordWrap = false;
		voiceHudTxt.visible = false;
		add(voiceHudTxt);

		voiceHudBars = [];
		for (bi in 0...3)
		{
			var bar = new FlxSprite(vhX + vhW - 28 + bi * 6, vhY + vhH * 0.5).makeGraphic(3, 1, 0xFF36DA7A, false, '__ouik_spk_eq_3x1');
			bar.origin.set(0, 0.5);
			bar.scale.set(1.0, 6.0);
			bar.scrollFactor.set();
			bar.cameras = [cam];
			bar.visible = false;
			add(bar);
			voiceHudBars.push(bar);
		}

		// on PC without TouchHitbox, render a matching Miuix frosted pause button right beside chat
		if (showPcPauseBtn)
		{
			pcPauseBg = new FlxSprite(pauseX, pauseY, makeMiuixMicCircleBg(btnSize, 0));
			pcPauseBg.antialiasing = true;
			pcPauseBg.alpha = 0.96;
			pcPauseBg.scrollFactor.set();
			pcPauseBg.cameras = [cam];
			add(pcPauseBg);

			pcPauseIcon = new FlxSprite(pauseX, pauseY, makeMiuixPauseIconBitmap(btnSize));
			pcPauseIcon.antialiasing = true;
			pcPauseIcon.alpha = 0.98;
			pcPauseIcon.scrollFactor.set();
			pcPauseIcon.cameras = [cam];
			add(pcPauseIcon);
		}
	}

	function buildFloatingToast()
	{
		toastW = Std.int(Math.min(372, FlxG.width - 32));
		var th = 56;
		toastX = FlxG.width - toastW - 16;
		toastY = getChatButtonY() + getChatButtonSize() + 18;

		var initBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, toastW, th, 18, 0xD0121620, 0x5CFFFFFF, 1.05, 0.12);
		toastBg = new FlxSprite(toastX, toastY);
		toastBg.loadGraphic(initBmp, false, 0, 0, true);
		try { initBmp.dispose(); } catch (_:Dynamic) {}
		toastBg.antialiasing = true;
		toastBg.scrollFactor.set();
		toastBg.cameras = [chatCam];
		toastBg.visible = false;
		add(toastBg);

		// No side accent bar in Concept A crystal-bubble incoming style
		toastAccent = null;

		toastLinesGroup = new FlxGroup();
		toastLinesGroup.visible = false;
		add(toastLinesGroup);

		toastTextGroup = new FlxGroup();
		toastTextGroup.visible = false;
		add(toastTextGroup);

		toastRowPairs = [];
		for (ri in 0...4)
		{
			var pTxt = new FlxText(toastX + 14, toastY + 10 + ri * 20, toastW - 28, '', 12);
			pTxt.setFormat(Paths.font('loadScreenBold.ttf'), 12, 0xFFB8DCFF, LEFT);
			pTxt.wordWrap = false;
			pTxt.antialiasing = true;
			pTxt.active = false;
			pTxt.visible = false;
			pTxt.scrollFactor.set();
			pTxt.cameras = [chatCam];
			toastTextGroup.add(pTxt);

			var bTxt = new FlxText(toastX + 14, toastY + 10 + ri * 20, toastW - 28, '', 12);
			bTxt.setFormat(Paths.font('loadScreen.ttf'), 12, 0xFFF8FAFF, LEFT);
			bTxt.wordWrap = false;
			bTxt.antialiasing = true;
			bTxt.active = false;
			bTxt.visible = false;
			bTxt.scrollFactor.set();
			bTxt.cameras = [chatCam];
			toastTextGroup.add(bTxt);

			toastRowPairs.push({prefix: pTxt, body: bTxt});
		}
	}

	function buildDrawer()
	{
		drawerGroup = new FlxGroup();
		add(drawerGroup);

		// Concept A ("Minimal Matte Deck"): matte #121622 surface, hairline 1px rim, keycap chips, unified emoji strip
		drawerW = Std.int(Math.min(410, FlxG.width - 32));
		drawerH = 342;
		drawerX = Math.max(12, FlxG.width - drawerW - 16);
		drawerY = 70;

		// Soft subtle drop shadow behind the matte drawer
		var shPad = 14;
		var shBmp = new openfl.display.BitmapData(drawerW + shPad * 2, drawerH + shPad * 2, true, 0x00000000);
		var shShape = new openfl.display.Shape();
		var sg = shShape.graphics;
		for (layer in 0...5)
		{
			var sp:Float = (4 - layer) * 2.4;
			sg.beginFill(0x03050C, 0.038 + layer * 0.025);
			sg.drawRoundRect(shPad - sp, shPad + 4.0 - sp * 0.7, drawerW + sp * 2.0, drawerH + sp * 1.4, 36 + sp, 36 + sp);
			sg.endFill();
		}
		shBmp.draw(shShape, null, null, null, null, true);
		var shSpr = new FlxSprite(drawerX - shPad, drawerY - shPad);
		shSpr.loadGraphic(shBmp, false, 0, 0, true);
		try { shBmp.dispose(); } catch (_:Dynamic) {}
		shSpr.antialiasing = true;
		shSpr.scrollFactor.set();
		shSpr.cameras = [cam];
		drawerGroup.add(shSpr);

		// Matte translucent deck surface + delicate hairline rim
		var dBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, drawerW, drawerH, 18, 0xE0121622, 0x26FFFFFF, 1.0, 0.05);
		var dSpr = new FlxSprite(drawerX, drawerY);
		dSpr.loadGraphic(dBmp, false, 0, 0, true);
		try { dBmp.dispose(); } catch (_:Dynamic) {}
		dSpr.antialiasing = true;
		dSpr.scrollFactor.set();
		dSpr.cameras = [cam];
		drawerGroup.add(dSpr);

		// Header: "Chat" + keycap chips ([T] close · [Enter] send) + ghost × button
		var titleTxt = new FlxText(drawerX + 18, drawerY + 13, 60, 'Chat', 17);
		titleTxt.setFormat(Paths.font('loadScreenBold.ttf'), 17, 0xFFF2F5FC, LEFT);
		titleTxt.antialiasing = true;
		titleTxt.scrollFactor.set();
		titleTxt.cameras = [cam];
		drawerGroup.add(titleTxt);

		drawerOnlineTxt = null;

		var chatKeyLbl:String = (backend.Controls.instance != null) ? backend.Controls.instance.getOnlineChatKeyLabel() : 'T';
		#if !mobile
		var k1W:Int = Std.int(Math.max(20, 8 + chatKeyLbl.length * 7));
		var k1BgBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, k1W, 18, 5, 0x18FFFFFF, 0x26FFFFFF, 1.0, 0.0);
		var k1Bg = new FlxSprite(drawerX + 68, drawerY + 16);
		k1Bg.loadGraphic(k1BgBmp, false, 0, 0, true);
		try { k1BgBmp.dispose(); } catch (_:Dynamic) {}
		k1Bg.scrollFactor.set();
		k1Bg.cameras = [cam];
		drawerGroup.add(k1Bg);

		drawerHintTxt = new FlxText(drawerX + 68, drawerY + 18, k1W, chatKeyLbl, 9);
		drawerHintTxt.setFormat(Paths.font('loadScreenBold.ttf'), 9, 0xE6DCE6F8, CENTER);
		drawerHintTxt.antialiasing = true;
		drawerHintTxt.scrollFactor.set();
		drawerHintTxt.cameras = [cam];
		drawerGroup.add(drawerHintTxt);

		var closeLblTxt = new FlxText(drawerX + 68 + k1W + 6, drawerY + 18, 42, 'close', 10);
		closeLblTxt.setFormat(Paths.font('loadScreen.ttf'), 10, 0xC8AAB6CA, LEFT);
		closeLblTxt.antialiasing = true;
		closeLblTxt.scrollFactor.set();
		closeLblTxt.cameras = [cam];
		drawerGroup.add(closeLblTxt);

		var k2X:Float = drawerX + 68 + k1W + 44;
		var k2BgBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, 38, 18, 5, 0x18FFFFFF, 0x26FFFFFF, 1.0, 0.0);
		var k2Bg = new FlxSprite(k2X, drawerY + 16);
		k2Bg.loadGraphic(k2BgBmp, false, 0, 0, true);
		try { k2BgBmp.dispose(); } catch (_:Dynamic) {}
		k2Bg.scrollFactor.set();
		k2Bg.cameras = [cam];
		drawerGroup.add(k2Bg);

		var k2Txt = new FlxText(k2X, drawerY + 18, 38, 'Enter', 9);
		k2Txt.setFormat(Paths.font('loadScreenBold.ttf'), 9, 0xE6DCE6F8, CENTER);
		k2Txt.antialiasing = true;
		k2Txt.scrollFactor.set();
		k2Txt.cameras = [cam];
		drawerGroup.add(k2Txt);

		var sendLblTxt = new FlxText(k2X + 44, drawerY + 18, 42, 'send', 10);
		sendLblTxt.setFormat(Paths.font('loadScreen.ttf'), 10, 0xC8AAB6CA, LEFT);
		sendLblTxt.antialiasing = true;
		sendLblTxt.scrollFactor.set();
		sendLblTxt.cameras = [cam];
		drawerGroup.add(sendLblTxt);
		#else
		drawerHintTxt = new FlxText(drawerX + 68, drawerY + 18, drawerW - 120, 'Tap below to type', 10);
		drawerHintTxt.setFormat(Paths.font('loadScreen.ttf'), 10, 0xC8AAB6CA, LEFT);
		drawerHintTxt.antialiasing = true;
		drawerHintTxt.scrollFactor.set();
		drawerHintTxt.cameras = [cam];
		drawerGroup.add(drawerHintTxt);
		#end

		// Subtle ghost rounded-square × button
		closeBtn = new MiuixButton(drawerX + drawerW - 40, drawerY + 12, 26, 26, '', function() closeDrawer(),
			0xFF202634, 0xFFE11D48, 0xFFFFFFFF, 8, 11, cam);
		closeBtn.bg.alpha = 0.55;
		drawerGroup.add(closeBtn);
		var xBmp = new openfl.display.BitmapData(24, 24, true, 0x00000000);
		var xSh = new openfl.display.Shape();
		var xg = xSh.graphics;
		xg.lineStyle(2.4, 0xD0DAE9, 0.90, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		xg.moveTo(6.5, 6.5); xg.lineTo(17.5, 17.5);
		xg.moveTo(17.5, 6.5); xg.lineTo(6.5, 17.5);
		xBmp.draw(xSh, null, null, null, null, true);
		var xIco = new FlxSprite(drawerX + drawerW - 33, drawerY + 19);
		xIco.loadGraphic(xBmp, false, 0, 0, true);
		try { xBmp.dispose(); } catch (_:Dynamic) {}
		xIco.setGraphicSize(12, 12);
		xIco.updateHitbox();
		xIco.antialiasing = true;
		xIco.scrollFactor.set();
		xIco.cameras = [cam];
		drawerGroup.add(xIco);

		var headerDiv = new FlxSprite(drawerX + 16, drawerY + 46).makeGraphic(drawerW - 32, 1, 0x1AFFFFFF);
		headerDiv.scrollFactor.set();
		headerDiv.cameras = [cam];
		drawerGroup.add(headerDiv);

		feedEmptyTxt = new FlxText(drawerX + 24, drawerY + 114, drawerW - 48, 'No messages yet. Say hi!', 12);
		feedEmptyTxt.setFormat(Paths.font('loadScreen.ttf'), 12, 0x9994A3B8, CENTER);
		feedEmptyTxt.antialiasing = true;
		feedEmptyTxt.scrollFactor.set();
		feedEmptyTxt.cameras = [cam];
		drawerGroup.add(feedEmptyTxt);

		// Inline message feed renders inside feedRowsGroup
		feedRowPairs = [];
		feedRowsGroup = new FlxGroup();
		drawerGroup.add(feedRowsGroup);

		// Unified recessed emoji strip (single sleek bar instead of 12 boxy squares)
		var eRowY:Float = drawerY + 244;
		var eBarW:Int = drawerW - 32;
		var eBarBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, eBarW, 34, 11, 0x0EFFFFFF, 0x18FFFFFF, 1.0, 0.0);
		var eBarSpr = new FlxSprite(drawerX + 16, eRowY);
		eBarSpr.loadGraphic(eBarBmp, false, 0, 0, true);
		try { eBarBmp.dispose(); } catch (_:Dynamic) {}
		eBarSpr.antialiasing = true;
		eBarSpr.scrollFactor.set();
		eBarSpr.cameras = [cam];
		drawerGroup.add(eBarSpr);

		var eCount:Int = OnlineEmojiUtil.EMOJIS.length;
		var eSlotW:Int = Std.int(Math.max(22, Math.floor((eBarW - 12) / eCount)));
		var eStartX:Float = drawerX + 16 + Math.floor((eBarW - eCount * eSlotW) * 0.5);
		var icoSz = Std.int(Math.min(19, eSlotW - 6));
		for (ei in 0...eCount)
		{
			var em = OnlineEmojiUtil.EMOJIS[ei];
			var ex:Float = eStartX + ei * eSlotW;
			var eb = new MiuixButton(ex, eRowY + 2, eSlotW, 30, '', function()
			{
				if (inputField != null && inputField.text.trim().length > 0)
					inputField.text = inputField.text + ' ' + em.code;
				else
				{
					OnlineManager.sendChat(em.code);
					closeDrawer();
				}
			}, 0xFF283244, 0xFF3E4A63, 0xFFFFFFFF, 8, 10, cam);
			eb.bg.alpha = 0.01;
			drawerGroup.add(eb);
			quickBtns.push(eb);

			var icoGfx = OnlineEmojiUtil.getEmojiGraphic(em.id, icoSz);
			if (icoGfx != null)
			{
				var ico = new FlxSprite(ex + Math.floor((eSlotW - icoSz) * 0.5), eRowY + Math.floor((34 - icoSz) * 0.5), icoGfx);
				ico.scrollFactor.set();
				ico.cameras = [cam];
				drawerGroup.add(ico);
			}
		}

		// Flat matte input pill + muted slate-blue circular ↑ vector send button
		var inpY:Float = drawerY + drawerH - 52;
		var inpBgBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, drawerW - 78, 38, 19, 0x14FFFFFF, 0x28FFFFFF, 1.0, 0.0);
		var inpBgSpr = new FlxSprite(drawerX + 16, inpY);
		inpBgSpr.loadGraphic(inpBgBmp, false, 0, 0, true);
		try { inpBgBmp.dispose(); } catch (_:Dynamic) {}
		inpBgSpr.antialiasing = true;
		inpBgSpr.scrollFactor.set();
		inpBgSpr.cameras = [cam];
		drawerGroup.add(inpBgSpr);

		inputField = OnlineUiKit.themeInput(new MiuixInputField(drawerX + 22, inpY, drawerW - 90, 38, '', 'Message...', 13, cam));
		inputField.maxLength = OnlineManager.MAX_CHAT_CHARS;
		inputField.input.androidSendAction = true;
		inputField.onSubmit = sendAndClose;
		inputField.alpha = 1.0;
		inputField.showBackground = false;
		@:privateAccess
		{
			if (inputField._bgNormal != null) inputField._bgNormal.visible = false;
			if (inputField._bgFocused != null) inputField._bgFocused.visible = false;
		}
		drawerGroup.add(inputField);

		sendBtn = new MiuixButton(drawerX + drawerW - 54, inpY + 1, 36, 36, '', function() sendAndClose(),
			0xFF487ECC, 0xFF5A90DE, FlxColor.WHITE, 18, 13, cam);
		sendBtn.bg.alpha = 0.94;
		drawerGroup.add(sendBtn);

		var arBmp = new openfl.display.BitmapData(28, 28, true, 0x00000000);
		var arSh = new openfl.display.Shape();
		var ag = arSh.graphics;
		ag.lineStyle(3.0, 0xFFFFFF, 0.98, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
		ag.moveTo(14, 21); ag.lineTo(14, 7.5);
		ag.moveTo(8.5, 13); ag.lineTo(14, 7.5); ag.lineTo(19.5, 13);
		arBmp.draw(arSh, null, null, null, null, true);
		var arSpr = new FlxSprite(drawerX + drawerW - 43, inpY + 12);
		arSpr.loadGraphic(arBmp, false, 0, 0, true);
		try { arBmp.dispose(); } catch (_:Dynamic) {}
		arSpr.setGraphicSize(14, 14);
		arSpr.updateHitbox();
		arSpr.antialiasing = true;
		arSpr.scrollFactor.set();
		arSpr.cameras = [cam];
		drawerGroup.add(arSpr);

		drawerGroup.visible = false;
		drawerGroup.active = false;
	}

	public function isInputActive():Bool
	{
		return isOpen || _closedCooldownFrames > 0 || (inputField != null && inputField.isFocused()) || PsychUIInputText.focusOn != null;
	}

	public function toggleDrawer()
	{
		if (isOpen) closeDrawer();
		else openDrawer();
	}

	public function openDrawer()
	{
		if (isOpen) return;
		isOpen = true;
		_unreadCount = 0;
		if (unreadDot != null) unreadDot.visible = false;
		if (toastBg != null) toastBg.visible = false;
		if (toastAccent != null) toastAccent.visible = false;
		if (toastLinesGroup != null) toastLinesGroup.visible = false;
		if (toastTextGroup != null) toastTextGroup.visible = false;

		_wasMouseVisible = FlxG.mouse.visible;
		FlxG.mouse.visible = true;

		drawerGroup.visible = true;
		drawerGroup.active = true;
		if (bubbleGroup != null) bubbleGroup.visible = false;
		#if !mobile
		if (drawerHintTxt != null)
		{
			var chatKeyLbl:String = (backend.Controls.instance != null) ? backend.Controls.instance.getOnlineChatKeyLabel() : 'T';
			drawerHintTxt.text = chatKeyLbl;
		}
		if (drawerOnlineTxt != null)
		{
			var cnt:Int = (OnlineManager.room != null && OnlineManager.room.members != null && OnlineManager.room.members.length > 0)
				? OnlineManager.room.members.length : 1;
			drawerOnlineTxt.text = '$cnt online';
		}
		#end
		if (inputField != null && inputField.input != null)
		{
			inputField.input.bg.visible = false;
			inputField.input.bg.active = false;
			inputField.input.behindText.visible = false;
			inputField.input.behindText.active = false;
		}
		refreshFeed();

		#if !mobile
		_focusInputNextFrame = true;
		#end
	}

	public function closeDrawer()
	{
		if (!isOpen) return;
		isOpen = false;
		_closedCooldownFrames = 3;
		_focusInputNextFrame = false;
		if (inputField != null && PsychUIInputText.focusOn == inputField.input)
			PsychUIInputText.focusOn = null;
		if (FlxG.stage != null)
		{
			FlxG.stage.focus = null;
			if (FlxG.stage.window != null) FlxG.stage.window.textInputEnabled = false;
		}
		drawerGroup.visible = false;
		drawerGroup.active = false;
		if (bubbleGroup != null) bubbleGroup.visible = true;
		#if !mobile
		FlxG.mouse.visible = _wasMouseVisible;
		#end
	}

	function sendAndClose()
	{
		if (inputField != null)
		{
			var txt = OnlineManager.limitChatText(OnlineEmojiUtil.normalizeUnicodeToCodes(inputField.text.trim()));
			if (txt.length > 0)
			{
				OnlineManager.sendChat(txt);
				inputField.text = '';
			}
		}
		closeDrawer();
	}

	function clearGroupSprites(grp:FlxGroup)
	{
		if (grp == null) return;
		var snapshot = grp.members.copy();
		for (m in snapshot)
		{
			if (m != null)
			{
				m.visible = false;
				m.active = false;
				m.exists = false;
				grp.remove(m, true);
				try { m.destroy(); } catch (_:Dynamic) {}
			}
		}
		grp.clear();
	}

	function buildRichChatLine(grp:FlxGroup, outList:Array<FlxSprite>, x:Float, y:Float, maxW:Float, fontSize:Int, emojiSize:Int, entry:OnlineChatEntry, ?targetCam:FlxCamera)
	{
		if (grp == null || entry == null) return;
		var drawCam:FlxCamera = targetCam != null ? targetCam : chatCam;
		var parsed = OnlineEmojiUtil.extractEmojis(entry.text, 4);
		var isSys = (entry.system == true);
		var dispSender:String = isSys ? '' : OnlineManager.resolveDisplayName(entry.from, entry.name, entry.isAccount, entry.displayName);
		var prefix = isSys ? '• ' : '$dispSender: ';
		var body:String = parsed.cleanText;
		var maxChars = Std.int(Math.max(12, Math.floor((maxW - (parsed.emojiIds.length * (emojiSize + 3))) / (fontSize * 0.58))));
		var fullText:String = prefix + body;
		if (fullText.length > maxChars)
			fullText = fullText.substr(0, Std.int(Math.max(4, maxChars - 1))).trim() + '…';

		var customCol:Null<FlxColor> = (entry.color != null && entry.color.trim().length > 0) ? FlxColor.fromString(entry.color.trim()) : null;
		var txtCol:Int = isSys ? OnlineUiKit.TXT_SECONDARY : OnlineUiKit.TXT_PRIMARY;
		var txt:FlxText = null;
		if (customCol != null && !isSys && body.length > 0)
		{
			var mk = '\u0002';
			var safePrefix = prefix.replace(mk, '');
			var availBody = Std.int(Math.max(4, maxChars - safePrefix.length));
			var safeBody = body.replace(mk, '');
			if (safeBody.length > availBody)
				safeBody = safeBody.substr(0, Std.int(Math.max(2, availBody - 1))).trim() + '…';
			txt = MiuixUI.makeText(x, y, maxW, '', fontSize, txtCol, false, LEFT, drawCam);
			txt.applyMarkup('$safePrefix$mk$safeBody$mk', [new flixel.text.FlxText.FlxTextFormatMarkerPair(new flixel.text.FlxText.FlxTextFormat(customCol), mk)]);
		}
		else
		{
			txt = MiuixUI.makeText(x, y, maxW, fullText, (isSys && customCol != null) ? customCol : txtCol, false, LEFT, drawCam);
		}
		grp.add(txt);
		if (outList != null) outList.push(txt);

		if (parsed.emojiIds.length > 0)
		{
			var txtSx:Float = (txt.scale != null && txt.scale.x > 0) ? txt.scale.x : 1.0;
			var textPx:Float = (txt.textField != null && txt.textField.textWidth > 0)
				? (txt.textField.textWidth * txtSx + 6)
				: (fullText.length * fontSize * 0.56 + 6);
			var curEX:Float = x + Math.min(maxW - (parsed.emojiIds.length * (emojiSize + 3)), textPx);
			var eY:Float = Math.round(y + Math.max(0, (txt.height - emojiSize) * 0.5) - 1);
			for (eid in parsed.emojiIds)
			{
				if (curEX + emojiSize > x + maxW) break;
				var eg = OnlineEmojiUtil.getEmojiGraphic(eid, emojiSize);
				if (eg != null)
				{
					var es = new FlxSprite(Math.round(curEX), eY, eg);
					es.scrollFactor.set();
					es.cameras = [drawCam];
					grp.add(es);
					if (outList != null) outList.push(es);
					curEX += emojiSize + 3;
				}
			}
		}
	}

	function removeInGameBubble(ownerKey:String)
	{
		var bub = _bubbles.get(ownerKey);
		if (bub == null) return;
		_bubbles.remove(ownerKey);
		inline function dropSpr(s:FlxSprite)
		{
			if (s != null)
			{
				if (bubbleGroup != null) bubbleGroup.remove(s, true);
				try { s.destroy(); } catch (_:Dynamic) {}
			}
		}
		dropSpr(bub.bg);
		dropSpr(bub.tail);
		dropSpr(bub.nameTxt);
		dropSpr(bub.msgTxt);
		if (bub.emojis != null)
			for (e in bub.emojis) dropSpr(e);
	}

	function computeBubbleCoords(fromId:String, bubW:Int, bubH:Int):{x:Float, y:Float, tailX:Float, showTail:Bool, bfSide:Bool, anchored:Bool}
	{
		var anchor:Null<InGameSpeakerAnchor> = (resolveSpeakerAnchor != null && fromId != null && fromId.length > 0) ? resolveSpeakerAnchor(fromId) : null;
		var isDown:Bool = ClientPrefs.data.downScroll;
		var minY:Float = isDown ? 84.0 : 148.0;
		var maxY:Float = isDown ? Math.max(minY, FlxG.height - bubH - 160.0) : Math.max(minY, FlxG.height - bubH - 28.0);

		if (anchor != null)
		{
			var onScreenX = (anchor.x >= 24 && anchor.x <= FlxG.width - 24);
			var targetX = Math.max(16, Math.min(FlxG.width - bubW - 16, Math.round(anchor.x - bubW * 0.5)));
			var targetY = Math.max(minY, Math.min(maxY, Math.round(anchor.y - bubH - 12)));
			var tailX = Math.max(targetX + 14, Math.min(targetX + bubW - 28, Math.round(anchor.x - 7)));
			return {x: targetX, y: targetY, tailX: tailX, showTail: onScreenX, bfSide: anchor.bfSide, anchored: true};
		}

		// spectator or unresolved speaker: clean top-center stage callout
		var fallbackX:Float = Math.round((FlxG.width - bubW) * 0.5);
		var fallbackY:Float = minY + 6;
		return {x: fallbackX, y: fallbackY, tailX: fallbackX + bubW * 0.5 - 7, showTail: false, bfSide: false, anchored: false};
	}

	function spawnInGameBubble(entry:OnlineChatEntry)
	{
		if (bubbleGroup == null || entry == null || entry.system) return;
		var msg:String = entry.text != null ? entry.text.trim() : '';
		if (msg.length == 0) return;

		var parsed = OnlineEmojiUtil.extractEmojis(OnlineManager.maskSensitiveChatText(msg), 4);
		var emojiIds:Array<String> = parsed.emojiIds;
		var cleanTxt:String = parsed.cleanText;

		var ownerKey:String = (entry.from != null && entry.from.length > 0) ? entry.from : ('__spec_' + (entry.name != null ? entry.name : 'chat'));
		removeInGameBubble(ownerKey);

		var probeAnchor:Null<InGameSpeakerAnchor> = (resolveSpeakerAnchor != null && entry.from != null && entry.from.length > 0) ? resolveSpeakerAnchor(entry.from) : null;
		var customCol:Null<FlxColor> = (entry.color != null && entry.color.trim().length > 0) ? FlxColor.fromString(entry.color.trim()) : null;
		var accent:Int = (probeAnchor != null) ? (probeAnchor.bfSide ? 0xFF60CAF0 : 0xFFBC86F2) : 0xFF7CB4FA;
		var nameCol:Int = (probeAnchor != null) ? (probeAnchor.bfSide ? 0xFF9EE0F8 : 0xFFD4B2F8) : 0xFFA8CCFC;
		var senderName:String = OnlineManager.resolveDisplayName(entry.from, entry.name, entry.isAccount, entry.displayName);
		if (senderName.length > 20) senderName = senderName.substr(0, 19) + '…';

		var isEmojiOnly = (emojiIds.length > 0 && cleanTxt.length == 0);
		var iconSize:Int = isEmojiOnly ? 24 : 16;
		var iconGap:Int = isEmojiOnly ? 6 : 4;
		var iconsRowW:Int = (emojiIds.length > 0) ? (emojiIds.length * iconSize + (emojiIds.length - 1) * iconGap) : 0;

		var nameTxt = MiuixUI.makeText(0, 0, 0, senderName, 10, nameCol, true, LEFT, chatCam);
		nameTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.OUTLINE;
		nameTxt.borderColor = 0xDD06080F;
		nameTxt.borderSize = 1.2;
		nameTxt.wordWrap = false;
		nameTxt.autoSize = true;
		nameTxt.drawFrame(true);
		var nmSx:Float = (nameTxt.scale != null && nameTxt.scale.x > 0) ? nameTxt.scale.x : 1.0;
		var nameW:Float = (nameTxt.textField != null && nameTxt.textField.textWidth > 0)
			? Math.min(236, Math.ceil(nameTxt.textField.textWidth * nmSx) + 10)
			: Math.max(48, senderName.length * 7.2 + 10);
		nameTxt.autoSize = false;
		nameTxt.fieldWidth = nameW;
		var nameH:Float = Math.ceil(nameTxt.height);

		var msgTxt:FlxText = null;
		var textW:Float = 0;
		var textH:Float = 0;
		var isMultiLine = false;
		if (cleanTxt.length > 0)
		{
			var maxMsgW = 276;
			var msgCol:Int = (customCol != null) ? customCol : 0xFFF6F8FF;
			msgTxt = MiuixUI.makeText(0, 0, 0, cleanTxt, 12, msgCol, false, LEFT, chatCam);
			msgTxt.borderStyle = flixel.text.FlxText.FlxTextBorderStyle.OUTLINE;
			msgTxt.borderColor = 0xDD06080F;
			msgTxt.borderSize = 1.4;
			msgTxt.wordWrap = false;
			msgTxt.autoSize = true;
			msgTxt.drawFrame(true);
			var mSx:Float = (msgTxt.scale != null && msgTxt.scale.x > 0) ? msgTxt.scale.x : 1.0;
			var singleW:Float = (msgTxt.textField != null && msgTxt.textField.textWidth > 0)
				? Math.ceil(msgTxt.textField.textWidth * mSx) + 10
				: (cleanTxt.length * 7.6 + 10);
			if (singleW > maxMsgW)
			{
				msgTxt.autoSize = false;
				msgTxt.wordWrap = true;
				msgTxt.fieldWidth = maxMsgW;
				isMultiLine = true;
			}
			else
			{
				msgTxt.autoSize = false;
				msgTxt.fieldWidth = singleW;
			}
			msgTxt.drawFrame(true);
			textW = isMultiLine ? Math.ceil(msgTxt.width) : singleW;
			textH = Math.ceil(msgTxt.height);
		}

		var dotSize = 6;
		var dotGap = 5;
		var inlineEmojiGap = 7;
		var inlineEmojis = (!isEmojiOnly && !isMultiLine && emojiIds.length > 0 && (textW + inlineEmojiGap + iconsRowW <= 290));
		var headerW:Float = dotSize + dotGap + nameW;
		var bodyW:Float = isEmojiOnly ? iconsRowW : (inlineEmojis ? (textW + inlineEmojiGap + iconsRowW) : Math.max(textW, iconsRowW));
		var contentW = Math.max(headerW, bodyW);
		var bodyH:Float = isEmojiOnly ? iconSize : (inlineEmojis ? Math.max(textH, iconSize) : (textH + (emojiIds.length > 0 ? (iconSize + 4) : 0)));
		var fadePad = 30;
		var bubW = Std.int(Math.max(122, Math.min(368, Math.ceil(contentW) + fadePad * 2)));
		var bubH = Std.int(Math.max(38, Math.min(220, Math.ceil(nameH + 1 + bodyH) + 8)));

		var pos = computeBubbleCoords(entry.from, bubW, bubH);

		var bg = new FlxSprite(pos.x, pos.y, OnlineUiKit.getFadeBandGraphic(bubW, bubH, 0.57, 28));
		bg.setGraphicSize(bubW, bubH);
		bg.updateHitbox();
		bg.scrollFactor.set();
		bg.cameras = [chatCam];
		bg.alpha = 0;
		bubbleGroup.add(bg);

		var blockLeftX:Float = Math.round((bubW - contentW) * 0.5);
		var nameRelY:Float = 4;
		var dotGfx = OnlineUiKit.getTeamDotGraphic(dotSize, accent);
		var tailRelX:Float = blockLeftX - 2;
		var tailRelY:Float = Math.round(nameRelY + nameH * 0.5 - dotGfx.height * 0.5);
		var tail = new FlxSprite(pos.x + tailRelX, pos.y + tailRelY, dotGfx);
		tail.scrollFactor.set();
		tail.cameras = [chatCam];
		tail.alpha = 0;
		bubbleGroup.add(tail);

		var nameRelX:Float = blockLeftX + dotSize + dotGap;
		nameTxt.setPosition(pos.x + nameRelX, pos.y + nameRelY);
		nameTxt.alpha = 0;
		bubbleGroup.add(nameTxt);

		var msgRelX:Float = blockLeftX;
		var msgRelY:Float = nameRelY + nameH + 1;
		if (msgTxt != null)
		{
			msgTxt.setPosition(pos.x + msgRelX, pos.y + msgRelY);
			msgTxt.alpha = 0;
			bubbleGroup.add(msgTxt);
		}

		var emojiSprites:Array<FlxSprite> = [];
		var emojiRelXs:Array<Float> = [];
		var emojiRelYs:Array<Float> = [];
		if (emojiIds.length > 0)
		{
			var startRelX:Float = isEmojiOnly
				? blockLeftX
				: (inlineEmojis ? (blockLeftX + textW + inlineEmojiGap) : blockLeftX);
			var relY:Float = isEmojiOnly
				? Math.round(nameRelY + nameH + 2)
				: (inlineEmojis ? Math.round(msgRelY + (textH - iconSize) * 0.5) : Math.round(msgRelY + textH + 3));
			for (i in 0...emojiIds.length)
			{
				var eg = OnlineEmojiUtil.getEmojiGraphic(emojiIds[i], iconSize);
				if (eg != null)
				{
					var rx:Float = startRelX + i * (iconSize + iconGap);
					var es = new FlxSprite(pos.x + rx, pos.y + relY, eg);
					es.scrollFactor.set();
					es.cameras = [chatCam];
					es.alpha = 0;
					bubbleGroup.add(es);
					emojiSprites.push(es);
					emojiRelXs.push(rx);
					emojiRelYs.push(relY);
				}
			}
		}

		_bubbles.set(ownerKey, {
			ownerKey: ownerKey,
			fromId: entry.from != null ? entry.from : '',
			bg: bg,
			tail: tail,
			nameTxt: nameTxt,
			msgTxt: msgTxt,
			emojis: emojiSprites,
			bubW: bubW,
			bubH: bubH,
			tailRelX: tailRelX,
			tailRelY: tailRelY,
			nameRelX: nameRelX,
			nameRelY: nameRelY,
			msgRelX: msgRelX,
			msgRelY: msgRelY,
			emojiRelXs: emojiRelXs,
			emojiRelYs: emojiRelYs,
			curX: pos.x,
			curY: pos.y,
			life: 0.0,
			maxLife: 4.6
		});
	}

	static function wrapTextWords(text:String, firstLineCols:Int, nextLineCols:Int):Array<String>
	{
		var out:Array<String> = [];
		if (text == null || text.length == 0) return out;
		var words:Array<String> = text.split(' ');
		var cur = '';
		var lim = Std.int(Math.max(8, firstLineCols));
		inline function nextLim():Int return Std.int(Math.max(12, nextLineCols));
		for (w in words)
		{
			if (w.length == 0) continue;
			if (w.length > lim)
			{
				if (cur.length > 0)
				{
					out.push(cur);
					cur = '';
					lim = nextLim();
				}
				var pos = 0;
				while (pos < w.length)
				{
					var take = Std.int(Math.min(lim, w.length - pos));
					var piece = w.substr(pos, take);
					pos += take;
					if (pos < w.length)
					{
						out.push(piece);
						lim = nextLim();
					}
					else
					{
						cur = piece;
					}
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
				lim = nextLim();
			}
		}
		if (cur.length > 0) out.push(cur);
		return out;
	}

	function buildWrappedRowsForEntries(entries:Array<OnlineChatEntry>, maxW:Float, emojiSize:Int):Array<{prefix:String, body:String, isSys:Bool, customCol:Null<FlxColor>, emojiIds:Array<String>}>
	{
		var rows:Array<{prefix:String, body:String, isSys:Bool, customCol:Null<FlxColor>, emojiIds:Array<String>}> = [];
		if (entries == null) return rows;
		var baseCols = Std.int(Math.max(18, Math.floor(maxW / (13 * 0.62))));
		for (entry in entries)
		{
			if (entry == null) continue;
			var rawTxt:String = OnlineManager.maskSensitiveChatText(entry.text != null ? entry.text : '').replace('\r', ' ').replace('\n', ' ');
			var parsed = OnlineEmojiUtil.extractEmojis(rawTxt, 4);
			var isSys = (entry.system == true);
			var dispSender:String = isSys ? '' : OnlineManager.resolveDisplayName(entry.from, entry.name, entry.isAccount, entry.displayName);
			var prefix = isSys ? '• ' : '$dispSender: ';
			var body = parsed.cleanText.replace('\r', ' ').replace('\n', ' ').trim();
			var customCol:Null<FlxColor> = (entry.color != null && entry.color.trim().length > 0) ? FlxColor.fromString(entry.color.trim()) : null;

			if (body.length == 0)
			{
				rows.push({prefix: prefix, body: '', isSys: isSys, customCol: customCol, emojiIds: parsed.emojiIds});
				continue;
			}

			var firstAvail = Std.int(Math.max(8, baseCols - prefix.length));
			var wrapped:Array<String> = wrapTextWords(body, firstAvail, baseCols);
			if (wrapped.length == 0) wrapped.push(body);
			for (wi in 0...wrapped.length)
			{
				var isLast = (wi == wrapped.length - 1);
				rows.push({
					prefix: wi == 0 ? prefix : '',
					body: wrapped[wi],
					isSys: isSys,
					customCol: customCol,
					emojiIds: isLast ? parsed.emojiIds : []
				});
			}
		}
		return rows;
	}

	function layoutWrappedChatRow(pair:{prefix:FlxText, body:FlxText}, emojiGroup:FlxGroup, outSprites:Array<FlxSprite>, x:Float, y:Float, maxW:Float, emojiSize:Int, row:{prefix:String, body:String, isSys:Bool, customCol:Null<FlxColor>, emojiIds:Array<String>}, drawCam:FlxCamera)
	{
		if (pair == null || row == null) return;
		var prefix:String = row.prefix;
		var body:String = row.body;
		var isSys:Bool = row.isSys;
		var customCol:Null<FlxColor> = row.customCol;

		if (isSys)
		{
			pair.prefix.color = (customCol != null) ? customCol : OnlineUiKit.TXT_SECONDARY;
			pair.prefix.text = prefix + body;
			pair.prefix.setPosition(x, y);
			pair.prefix.visible = true;
			pair.body.visible = false;
		}
		else if (prefix.length > 0)
		{
			pair.prefix.color = (customCol != null) ? customCol : OnlineUiKit.ACCENT_CYAN;
			pair.prefix.text = prefix;
			pair.prefix.setPosition(x, y);
			pair.prefix.visible = true;

			var prefixPx:Float = (pair.prefix.textField != null && pair.prefix.textField.textWidth > 0)
				? (pair.prefix.textField.textWidth + 3)
				: (prefix.length * 13 * 0.58);
			pair.body.color = OnlineUiKit.TXT_PRIMARY;
			pair.body.text = body;
			pair.body.setPosition(x + prefixPx, y);
			pair.body.visible = (body.length > 0);
		}
		else
		{
			pair.prefix.visible = false;
			pair.body.color = OnlineUiKit.TXT_PRIMARY;
			pair.body.text = body;
			pair.body.setPosition(x, y);
			pair.body.visible = (body.length > 0);
		}

		if (emojiGroup != null && row.emojiIds != null && row.emojiIds.length > 0)
		{
			var emojiReserve:Float = row.emojiIds.length * (emojiSize + 3);
			var totalPx = (prefix.length + body.length) * 13 * 0.56 + 8;
			var curEX:Float = x + Math.min(maxW - emojiReserve, totalPx);
			var eY:Float = Math.round(y + 1);
			for (eid in row.emojiIds)
			{
				if (curEX + emojiSize > x + maxW) break;
				var eg = OnlineEmojiUtil.getEmojiGraphic(eid, emojiSize);
				if (eg != null)
				{
					var es = new FlxSprite(Math.round(curEX), eY, eg);
					es.scrollFactor.set();
					es.cameras = [drawCam];
					emojiGroup.add(es);
					if (outSprites != null) outSprites.push(es);
					curEX += emojiSize + 3;
				}
			}
		}
	}

	function rebuildToastRows()
	{
		clearGroupSprites(toastLinesGroup);
		toastSprites = [];
		for (pair in toastRowPairs)
		{
			if (pair != null)
			{
				pair.prefix.visible = false;
				pair.body.visible = false;
			}
		}
		var wrapped = buildWrappedRowsForEntries(recentToastEntries, toastW - 28, 17);
		var maxRows = Std.int(Math.min(toastRowPairs.length, wrapped.length));
		var startIdx:Int = wrapped.length - maxRows;
		for (ri in 0...maxRows)
		{
			layoutWrappedChatRow(toastRowPairs[ri], toastLinesGroup, toastSprites, toastX + 14, toastY + 10 + ri * 20, toastW - 28, 17, wrapped[startIdx + ri], chatCam);
		}
		if (toastBg != null && maxRows > 0)
		{
			var nextH = Std.int(Math.max(42, 20 + maxRows * 20));
			var tBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, toastW, nextH, Math.min(18, nextH * 0.45), 0xD2121620, 0x5CFFFFFF, 1.05, 0.12);
			toastBg.loadGraphic(tBmp, false, 0, 0, true);
			try { tBmp.dispose(); } catch (_:Dynamic) {}
		}
	}

	function onIncomingChat(entry:OnlineChatEntry)
	{
		if (!exists || entry == null) return;
		if (isOpen)
			refreshFeed();
		else
			_feedDirty = true;
		try
		{
			var isSys = (entry.system == true);
			var snd = FlxG.sound.play(backend.Paths.sound('scrollMenu', false), isSys ? 0.50 : 0.78);
			#if (FLX_PITCH && !mobile)
			if (snd != null) snd.pitch = isSys ? 1.08 : 1.32;
			#end
		}
		catch (_:Dynamic) {}

		// always spawn a floating character speech bubble with vector emojis for player messages
		if (!entry.system)
			spawnInGameBubble(entry);

		recentToastEntries.push(entry);
		if (recentToastEntries.length > 2) recentToastEntries.shift();

		if (!isOpen)
		{
			_unreadCount++;
			if (unreadDot != null)
			{
				unreadDot.visible = true;
				unreadDot.scale.set(1.35, 1.35);
				FlxTween.cancelTweensOf(unreadDot.scale);
				FlxTween.tween(unreadDot.scale, {x: 1, y: 1}, 0.25, {ease: FlxEase.backOut});
			}
			if (toastBg != null && toastLinesGroup != null)
			{
				rebuildToastRows();
				toastBg.visible = true;
				if (toastAccent != null) { toastAccent.visible = true; toastAccent.alpha = 1; }
				toastLinesGroup.visible = true;
				if (toastTextGroup != null) toastTextGroup.visible = true;
				toastBg.alpha = 1;
				for (pair in toastRowPairs)
				{
					if (pair != null) { pair.prefix.alpha = 1; pair.body.alpha = 1; }
				}
				for (s in toastSprites) if (s != null) s.alpha = 1;
				toastTimer = 5.0;
			}
		}
	}

	function refreshFeed()
	{
		if (feedRowsGroup == null) return;
		var curCount = OnlineManager.chatLog.length;
		if (!_feedDirty && curCount == _lastFeedLogCount && _feedScrollOffset == _lastFeedScroll)
			return;
		_feedDirty = false;
		_lastFeedLogCount = curCount;
		_lastFeedScroll = _feedScrollOffset;
		clearGroupSprites(feedRowsGroup);

		if (drawerOnlineTxt != null)
		{
			var cnt:Int = (OnlineManager.room != null && OnlineManager.room.members != null && OnlineManager.room.members.length > 0)
				? OnlineManager.room.members.length : 1;
			drawerOnlineTxt.text = '$cnt online';
		}

		if (curCount == 0)
		{
			if (feedEmptyTxt != null) feedEmptyTxt.visible = true;
			return;
		}
		if (feedEmptyTxt != null) feedEmptyTxt.visible = false;

		// Concept A ("Minimal Matte Deck"): inline clean rows, soft blue accent row for own messages
		var streamTop:Float = drawerY + 52;
		var streamBot:Float = drawerY + 236;
		var maxScroll:Int = Std.int(Math.max(0, curCount - 1));
		if (_feedScrollOffset < 0) _feedScrollOffset = 0;
		if (_feedScrollOffset > maxScroll) _feedScrollOffset = maxScroll;
		var endIdx:Int = curCount - _feedScrollOffset;
		var startIdx:Int = Std.int(Math.max(0, endIdx - 8));

		var curY:Float = streamBot;
		var idx:Int = endIdx - 1;
		var drawnAny:Bool = false;
		while (idx >= startIdx)
		{
			var entry = OnlineManager.chatLog[idx];
			var prevEntry = (idx > startIdx) ? OnlineManager.chatLog[idx - 1] : null;
			idx--;
			if (entry == null) continue;

			var isSys = (entry.system == true);
			var isMe = (!isSys && entry.from != null && OnlineManager.myId != null && entry.from == OnlineManager.myId);
			var rawTxt:String = OnlineManager.maskSensitiveChatText(entry.text != null ? entry.text : '').replace('\r', ' ').replace('\n', ' ');
			var parsed = OnlineEmojiUtil.extractEmojis(rawTxt, 4);
			var body:String = parsed.cleanText.trim();
			var emojiCount:Int = parsed.emojiIds.length;

			if (isSys)
			{
				var st = new FlxText(drawerX + 26, 0, drawerW - 44, body, 11);
				st.setFormat(Paths.font('loadScreen.ttf'), 11, 0xFF6EE7B7, LEFT);
				st.wordWrap = true;
				st.antialiasing = true;
				st.scrollFactor.set();
				st.cameras = [cam];
				st.drawFrame(true);
				var sysH:Float = Math.max(20, Math.ceil(st.height) + 4);
				curY -= sysH + 4;
				if (drawnAny && curY < streamTop)
				{
					try { st.destroy(); } catch (_:Dynamic) {}
					break;
				}
				if (curY < streamTop) curY = streamTop;
				st.y = curY + 2;
				feedRowsGroup.add(st);
				drawnAny = true;
				continue;
			}

			var groupedPrev:Bool = (!isMe && prevEntry != null && prevEntry.system != true && prevEntry.from != null && prevEntry.from == entry.from);
			var dispName:String = OnlineManager.resolveDisplayName(entry.from, entry.name, entry.isAccount, entry.displayName);
			if (!dispName.startsWith('@')) dispName = '@' + dispName;
			var customCol:Null<FlxColor> = (entry.color != null && entry.color.trim().length > 0) ? FlxColor.fromString(entry.color.trim()) : null;
			var nCol:Int = isMe ? 0xFF93C5FD : ((customCol != null) ? customCol : 0xFF60A5FA);

			var nameW:Float = 0;
			var nt:FlxText = null;
			if (!groupedPrev)
			{
				nt = new FlxText(0, 0, 0, dispName, 12);
				nt.setFormat(Paths.font('loadScreenBold.ttf'), 12, nCol, LEFT);
				nt.wordWrap = false;
				nt.autoSize = true;
				nt.antialiasing = true;
				nt.scrollFactor.set();
				nt.cameras = [cam];
				nt.drawFrame(true);
				nameW = (nt.textField != null && nt.textField.textWidth > 0) ? Math.ceil(nt.textField.textWidth + 4) : Math.ceil(dispName.length * 7.0);
				if (nameW > 130) nameW = 130;
			}

			var contentStartX:Float = isMe ? (drawerX + 26 + nameW + 6) : (drawerX + 28 + (groupedPrev ? 8 : (nameW + 8)));
			var maxTextW:Float = Math.max(80, (drawerX + drawerW - 22) - contentStartX);

			var mt:FlxText = null;
			var realTextW:Float = 0;
			var realTextH:Float = 16;
			if (body.length > 0)
			{
				mt = new FlxText(0, 0, 0, body, 12);
				mt.setFormat(Paths.font('loadScreen.ttf'), 12, 0xFFEEF2F9, LEFT);
				mt.wordWrap = false;
				mt.autoSize = true;
				mt.antialiasing = true;
				mt.scrollFactor.set();
				mt.cameras = [cam];
				mt.drawFrame(true);
				var singleW:Float = (mt.textField != null && mt.textField.textWidth > 0)
					? Math.ceil(mt.textField.textWidth + 4)
					: Math.ceil(body.length * 6.8);
				if (singleW > maxTextW)
				{
					mt.autoSize = false;
					mt.wordWrap = true;
					mt.fieldWidth = maxTextW;
					mt.drawFrame(true);
					realTextW = maxTextW;
				}
				else
				{
					mt.autoSize = false;
					mt.fieldWidth = Math.max(8, singleW);
					mt.drawFrame(true);
					realTextW = singleW;
				}
				realTextH = Math.ceil(mt.height);
			}
			var rawEmojiSpan:Float = (emojiCount > 0) ? (emojiCount * 18 + (emojiCount - 1) * 3) : 0;
			var rowH:Int = Std.int(Math.max(isMe ? 28 : 22, Math.max(realTextH, emojiCount > 0 ? 18 : 0) + (isMe ? 10 : 6)));
			curY -= (rowH + (groupedPrev ? 2 : 5));
			if (drawnAny && curY < streamTop)
			{
				if (nt != null) try { nt.destroy(); } catch (_:Dynamic) {}
				if (mt != null) try { mt.destroy(); } catch (_:Dynamic) {}
				break;
			}
			if (curY < streamTop) curY = streamTop;

			if (isMe)
			{
				var rBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, drawerW - 28, rowH, 8, 0x1C3B82F6, 0x00000000, 0.0, 0.0);
				var rSpr = new FlxSprite(drawerX + 14, curY);
				rSpr.loadGraphic(rBmp, false, 0, 0, true);
				try { rBmp.dispose(); } catch (_:Dynamic) {}
				rSpr.scrollFactor.set();
				rSpr.cameras = [cam];
				feedRowsGroup.add(rSpr);

				var barSpr = new FlxSprite(drawerX + 14, curY + 4).makeGraphic(3, Std.int(Math.max(12, rowH - 8)), 0xE660A5FA);
				barSpr.scrollFactor.set();
				barSpr.cameras = [cam];
				feedRowsGroup.add(barSpr);
			}
			else if (!groupedPrev)
			{
				var dotBmp = new openfl.display.BitmapData(8, 8, true, 0x00000000);
				var dSh = new openfl.display.Shape();
				dSh.graphics.beginFill(nCol & 0xFFFFFF, 1.0);
				dSh.graphics.drawCircle(4, 4, 3);
				dSh.graphics.endFill();
				dotBmp.draw(dSh, null, null, null, null, true);
				var dotSpr = new FlxSprite(drawerX + 16, curY + Math.round((rowH - 6) * 0.5));
				dotSpr.loadGraphic(dotBmp, false, 0, 0, true);
				try { dotBmp.dispose(); } catch (_:Dynamic) {}
				dotSpr.setGraphicSize(6, 6);
				dotSpr.updateHitbox();
				dotSpr.antialiasing = true;
				dotSpr.scrollFactor.set();
				dotSpr.cameras = [cam];
				feedRowsGroup.add(dotSpr);
			}

			if (nt != null)
			{
				nt.setPosition(isMe ? (drawerX + 26) : (drawerX + 28), curY + Math.round((rowH - nt.height) * 0.5));
				feedRowsGroup.add(nt);
			}

			if (mt != null)
			{
				mt.setPosition(contentStartX, curY + (realTextH > 20 ? 4 : Math.round((rowH - realTextH) * 0.5)));
				feedRowsGroup.add(mt);
			}

			if (emojiCount > 0)
			{
				var ex:Float = (mt == null) ? contentStartX : (contentStartX + realTextW + 6);
				if (ex + rawEmojiSpan > drawerX + drawerW - 18) ex = Math.max(contentStartX, drawerX + drawerW - 18 - rawEmojiSpan);
				var ey:Float = curY + Math.round((rowH - 18) * 0.5);
				for (eid in parsed.emojiIds)
				{
					var eg = OnlineEmojiUtil.getEmojiGraphic(eid, 18);
					if (eg != null)
					{
						var es = new FlxSprite(Math.round(ex), Math.round(ey), eg);
						es.scrollFactor.set();
						es.cameras = [cam];
						feedRowsGroup.add(es);
						ex += 21;
					}
				}
			}
			drawnAny = true;
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (bubbleGroup != null) bubbleGroup.visible = !isOpen;

		var expiredBubbles:Array<String> = null;
		for (ownerKey => bub in _bubbles)
		{
			bub.life += elapsed;
			var alphaVal = 0.94;
			var dy = 0.0;
			if (bub.life < 0.16)
			{
				var p = bub.life / 0.16;
				var easeP = 1.0 - (1.0 - p) * (1.0 - p);
				alphaVal = 0.94 * easeP;
				dy = (1.0 - easeP) * 8.0;
			}
			else if (bub.life > bub.maxLife - 0.55)
			{
				var rem = Math.max(0.0, bub.maxLife - bub.life);
				var f = rem / 0.55;
				alphaVal = 0.94 * f;
				dy = -(1.0 - f) * 14.0;
			}

			var target = computeBubbleCoords(bub.fromId, bub.bubW, bub.bubH);
			var blend = Math.min(1.0, elapsed * 12.0);
			bub.curX = FlxMath.lerp(bub.curX, target.x, blend);
			bub.curY = FlxMath.lerp(bub.curY, target.y, blend);
			var drawX:Float = Math.round(bub.curX);
			var drawY:Float = Math.round(bub.curY + dy);

			if (bub.bg != null) { bub.bg.setPosition(drawX, drawY); bub.bg.alpha = alphaVal; }
			if (bub.tail != null)
			{
				bub.tail.visible = true;
				bub.tail.setPosition(drawX + bub.tailRelX, drawY + bub.tailRelY);
				bub.tail.alpha = alphaVal;
			}
			if (bub.nameTxt != null) { bub.nameTxt.setPosition(drawX + bub.nameRelX, drawY + bub.nameRelY); bub.nameTxt.alpha = alphaVal; }
			if (bub.msgTxt != null) { bub.msgTxt.setPosition(drawX + bub.msgRelX, drawY + bub.msgRelY); bub.msgTxt.alpha = alphaVal; }
			if (bub.emojis != null)
			{
				for (ei in 0...bub.emojis.length)
				{
					var es = bub.emojis[ei];
					if (es != null)
					{
						es.setPosition(drawX + bub.emojiRelXs[ei], drawY + bub.emojiRelYs[ei]);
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
			for (ek in expiredBubbles) removeInGameBubble(ek);

		// toast fade-out timer
		if (!isOpen && toastTimer > 0)
		{
			toastTimer -= elapsed;
			if (toastTimer <= 0.7 && toastBg != null && toastLinesGroup != null)
			{
				var a = Math.max(0, toastTimer / 0.7);
				toastBg.alpha = a;
				if (toastAccent != null) toastAccent.alpha = a;
				for (pair in toastRowPairs)
				{
					if (pair != null) { pair.prefix.alpha = a; pair.body.alpha = a; }
				}
				for (s in toastSprites) if (s != null) s.alpha = a;
				if (toastTimer <= 0)
				{
					toastBg.visible = false;
					if (toastAccent != null) toastAccent.visible = false;
					toastLinesGroup.visible = false;
					if (toastTextGroup != null) toastTextGroup.visible = false;
				}
			}
		}

		// PC keyboard shortcuts: TAB toggles leaderboard
		#if !mobile
		if (_focusInputNextFrame)
		{
			_focusInputNextFrame = false;
			if (isOpen && inputField != null && inputField.input != null)
			{
				PsychUIInputText.focusOn = inputField.input;
				inputField.input.caretIndex = (inputField.input.text != null) ? inputField.input.text.length : 0;
			}
		}
		else
		{
			if (!isOpen && leaderboardHud != null && PsychUIInputText.focusOn == null && FlxG.keys.justPressed.TAB)
			{
				leaderboardHud.toggleBoardVisible();
				syncLeaderboardButtonVisuals();
				return;
			}

			var chatShortcutPressed:Bool = (PsychUIInputText.focusOn == null && backend.Controls.instance != null && backend.Controls.instance.ONLINE_CHAT_P);
			if (chatShortcutPressed)
			{
				toggleDrawer();
				if (_closedCooldownFrames > 0) _closedCooldownFrames--;
				return;
			}
		}
		#end

		if (isOpen)
		{
			if (FlxG.mouse.wheel != 0)
			{
				var mp = FlxG.mouse.getScreenPosition(cam);
				if (mp.x >= drawerX + 12 && mp.x <= drawerX + drawerW - 12 && mp.y >= drawerY + 42 && mp.y <= drawerY + 226)
				{
					_feedScrollOffset += (FlxG.mouse.wheel > 0 ? 1 : -1);
					refreshFeed();
				}
			}
			if (FlxG.keys.justPressed.ENTER)
			{
				sendAndClose();
				return;
			}
			if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
			{
				closeDrawer();
				return;
			}
		}

		// tap / click handling for chat, leaderboard toggle, mic toggle, and PC pause buttons
		var tappedChat = false;
		var tappedLeaderboard = false;
		var tappedMic = false;
		var tappedPause = false;

		var tappedEmote = false;
		if (!isOpen && PsychUIInputText.focusOn == null && backend.Controls.instance != null && backend.Controls.instance.ONLINE_MIC_P)
			tappedMic = true;
		if (!isOpen && onEmoteClick != null && PsychUIInputText.focusOn == null && backend.Controls.instance != null && backend.Controls.instance.ONLINE_EMOTE_P)
			tappedEmote = true;

		#if FLX_TOUCH
		for (touch in FlxG.touches.justStarted())
		{
			var p = touch.getScreenPosition(cam);
			if (hitSprite(chatBtnBg, p.x, p.y, 10))
			{
				tappedChat = true;
				break;
			}
			if (lbBtnBg != null && hitSprite(lbBtnBg, p.x, p.y, 10))
			{
				tappedLeaderboard = true;
				break;
			}
			if (micBtnBg != null && hitSprite(micBtnBg, p.x, p.y, 10))
			{
				tappedMic = true;
				break;
			}
			if (emoteBtnBg != null && emoteBtnBg.visible && hitSprite(emoteBtnBg, p.x, p.y, 10))
			{
				tappedEmote = true;
				break;
			}
			if (showPcPauseBtn && pcPauseBg != null && hitSprite(pcPauseBg, p.x, p.y, 10))
			{
				tappedPause = true;
				break;
			}
		}
		#end

		if (!tappedChat && !tappedLeaderboard && !tappedMic && !tappedEmote && !tappedPause && FlxG.mouse.justPressed)
		{
			var mp = FlxG.mouse.getScreenPosition(cam);
			if (hitSprite(chatBtnBg, mp.x, mp.y, 10))
				tappedChat = true;
			else if (lbBtnBg != null && hitSprite(lbBtnBg, mp.x, mp.y, 10))
				tappedLeaderboard = true;
			else if (micBtnBg != null && hitSprite(micBtnBg, mp.x, mp.y, 10))
				tappedMic = true;
			else if (emoteBtnBg != null && emoteBtnBg.visible && hitSprite(emoteBtnBg, mp.x, mp.y, 10))
				tappedEmote = true;
			else if (showPcPauseBtn && pcPauseBg != null && hitSprite(pcPauseBg, mp.x, mp.y, 10))
				tappedPause = true;
			else if (isOpen && (mp.x < drawerX - 10 || mp.x > drawerX + drawerW + 10 || mp.y < drawerY - 10 || mp.y > drawerY + drawerH + 10))
				closeDrawer();
		}

		if (tappedChat)
		{
			#if mobile mobile.MobileHaptic.vibrate(22, 130); #end
			if (OnlineEmoteWheel.activeInstance != null && OnlineEmoteWheel.activeInstance.isOpen)
				OnlineEmoteWheel.activeInstance.close();
			toggleDrawer();
		}
		else if (tappedEmote && onEmoteClick != null)
		{
			#if mobile mobile.MobileHaptic.vibrate(18, 110); #end
			if (isOpen) closeDrawer();
			onEmoteClick();
		}
		else if (tappedMic)
		{
			#if mobile mobile.MobileHaptic.vibrate(18, 110); #end
			FlxG.sound.play(Paths.sound('scrollMenu', false), 0.5);
			OnlineVoiceChat.toggleMic();
		}
		else if (tappedLeaderboard && leaderboardHud != null)
		{
			#if mobile mobile.MobileHaptic.vibrate(18, 110); #end
			leaderboardHud.toggleBoardVisible();
			syncLeaderboardButtonVisuals();
		}
		else if (tappedPause && onPauseClick != null)
		{
			if (isOpen) closeDrawer();
			onPauseClick();
		}

		// subtle highlight when hovered / open
		var isVSlice:Bool = mobile.TouchHitbox.isVSliceActiveInGameplay();
		var baseBgAlpha:Float = isVSlice ? 0.42 : Math.max(0.32, ClientPrefs.data.hitboxAlpha * 0.55);

		_voiceHudPhase += elapsed * 14.0;
		var speakers = OnlineVoiceChat.hasConsent() ? OnlineVoiceChat.getActiveSpeakers() : null;
		var localSpeaking:Bool = false;
		var localLevel:Float = 0.0;
		if (speakers != null && OnlineManager.myId != null)
		{
			for (sp in speakers)
			{
				if (sp != null && sp.id == OnlineManager.myId)
				{
					localSpeaking = true;
					localLevel = sp.level;
					break;
				}
			}
		}

		// 3-state Miuix mic button: 0=muted, 1=open/idle, 2=speaking
		var desiredMicState:Int = !OnlineVoiceChat.micEnabled ? 0 : (localSpeaking ? 2 : 1);
		if (desiredMicState != micLastState)
		{
			micLastState = desiredMicState;
			var btnSz:Int = getChatButtonSize();
			if (micBtnBg != null) micBtnBg.loadGraphic(makeMiuixMicCircleBg(btnSz, desiredMicState));
			if (micBtnIcon != null) micBtnIcon.loadGraphic(makeMiuixMicGlyphBitmap(btnSz, desiredMicState));
			if (micBtnRing != null) micBtnRing.visible = (desiredMicState == 2);
		}
		if (desiredMicState == 2)
		{
			var pScale:Float = 1.0 + 0.025 * Math.sin(_voiceHudPhase * 0.9);
			if (micBtnRing != null)
			{
				micBtnRing.visible = true;
				micBtnRing.scale.set(pScale, pScale);
				micBtnRing.alpha = 0.85 + 0.15 * Math.sin(_voiceHudPhase);
			}
			for (mbi in 0...micBtnEqBars.length)
			{
				var mb = micBtnEqBars[mbi];
				mb.visible = true;
				var mw = 0.65 + 0.35 * Math.sin(_voiceHudPhase + mbi * 1.7);
				var mh = Math.max(4.0, Math.min(16.0, 5.0 + localLevel * 12.0 * VOICE_BAR_WEIGHTS[mbi] * mw));
				mb.scale.set(1.0, mh);
			}
		}
		else
		{
			if (micBtnRing != null) micBtnRing.visible = false;
			for (mb in micBtnEqBars) mb.visible = false;
		}

		var showVoiceHud:Bool = (speakers != null && speakers.length > 0 && !isOpen);
		if (voiceHudBg != null) voiceHudBg.visible = showVoiceHud;
		if (voiceHudTxt != null) voiceHudTxt.visible = showVoiceHud;
		if (showVoiceHud)
		{
			var topSpk = speakers[0];
			for (si in 1...speakers.length)
				if (speakers[si].level > topSpk.level) topSpk = speakers[si];
			var spkName:String = topSpk.id;
			var spkRawName:String = '';
			var spkAvHash:String = '';
			if (OnlineManager.room != null && OnlineManager.room.members != null)
			{
				for (m in OnlineManager.room.members)
				{
					if (m != null && m.id == topSpk.id)
					{
						spkRawName = (m.name != null) ? m.name : '';
						spkAvHash = (m.avatarHash != null) ? m.avatarHash.trim() : '';
						spkName = '@' + (spkRawName.length > 0 ? spkRawName : OnlineManager.formatMemberDisplay(m));
						break;
					}
				}
			}
			var avBmp = (spkAvHash.length > 0) ? OnlineAvatarManager.getBitmap(spkRawName, spkAvHash, false) : null;
			var avKey = (avBmp != null) ? (spkRawName + '_' + spkAvHash) : '';
			var hasAv:Bool = (avBmp != null && voiceHudAvatar != null);
			var maxNameLen:Int = hasAv ? 11 : 14;
			if (spkName.length > maxNameLen) spkName = spkName.substr(0, maxNameLen - 1) + '.';
			if (speakers.length > 1) spkName += ' +${speakers.length - 1}';
			if (voiceHudTxt != null)
			{
				if (voiceHudBg != null)
				{
					var wantX = hasAv ? (voiceHudBg.x + 35) : (voiceHudBg.x + 15);
					var wantW = hasAv ? (voiceHudBg.width - 72) : (voiceHudBg.width - 48);
					if (Math.abs(voiceHudTxt.x - wantX) > 0.5) voiceHudTxt.x = wantX;
					if (Math.abs(voiceHudTxt.fieldWidth - wantW) > 0.5) voiceHudTxt.fieldWidth = wantW;
				}
				if (voiceHudTxt.text != spkName) voiceHudTxt.text = spkName;
			}
			if (hasAv)
			{
				if (voiceHudAvatarKey != avKey)
				{
					voiceHudAvatarKey = avKey;
					var avSpr = OnlineAvatarManager.makeSquirclePhotoSprite(0, 0, 22, avBmp, 'vh_' + avKey, 0x38FFFFFF, 0xFF1A1A20, cam);
					if (avSpr != null && avSpr.graphic != null)
					{
						voiceHudAvatar.loadGraphic(avSpr.graphic);
						voiceHudAvatar.setGraphicSize(22, 22);
						voiceHudAvatar.updateHitbox();
						voiceHudAvatar.antialiasing = true;
					}
				}
				voiceHudAvatar.visible = true;
			}
			else
			{
				if (voiceHudAvatar != null) voiceHudAvatar.visible = false;
			}
			// Never show a generic placeholder avatar icon inside the live speaker pill
			if (voiceHudIcon != null) voiceHudIcon.visible = false;

			for (bi in 0...voiceHudBars.length)
			{
				var bar = voiceHudBars[bi];
				bar.visible = true;
				var wave = 0.68 + 0.32 * Math.sin(_voiceHudPhase + bi * 1.8);
				var bh = Math.max(4.0, Math.min(16.0, 5.0 + topSpk.level * 12.0 * VOICE_BAR_WEIGHTS[bi] * wave));
				bar.scale.set(1.0, bh);
				bar.color = 0xFF36DA7A;
			}
		}
		else
		{
			if (voiceHudAvatar != null) voiceHudAvatar.visible = false;
			if (voiceHudIcon != null) voiceHudIcon.visible = false;
			for (bar in voiceHudBars) bar.visible = false;
		}
		if (chatBtnBg != null)
			chatBtnBg.alpha = isOpen ? 1.0 : 0.96;
		if (lbBtnBg != null && leaderboardHud != null)
			lbBtnBg.alpha = leaderboardHud.isBoardVisible() ? 0.96 : 0.62;

		if (_closedCooldownFrames > 0)
			_closedCooldownFrames--;
	}

	static inline function hitSprite(spr:FlxSprite, x:Float, y:Float, pad:Float):Bool
	{
		return spr != null && x >= spr.x - pad && x < spr.x + spr.width + pad && y >= spr.y - pad && y < spr.y + spr.height + pad;
	}

	static function makeCircleButtonBgBitmap(size:Int):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(0x0E1117, 0.58);
		sh.graphics.drawCircle(size * 0.5, size * 0.5, size * 0.47);
		sh.graphics.endFill();
		sh.graphics.lineStyle(2.5, 0xFFFFFF, 0.35);
		sh.graphics.drawCircle(size * 0.5, size * 0.5, size * 0.46);
		bmp.draw(sh);
		return bmp;
	}

	static function makePauseFallbackBitmap(size:Int):BitmapData
	{
		var bmp = makeCircleButtonBgBitmap(size);
		var sh = new Shape();
		sh.graphics.beginFill(0xFFFFFF, 0.92);
		sh.graphics.drawRoundRect(20, 17, 10, 34, 5, 5);
		sh.graphics.drawRoundRect(38, 17, 10, 34, 5, 5);
		sh.graphics.endFill();
		bmp.draw(sh);
		return bmp;
	}

	static function makeMiuixPauseIconBitmap(size:Int):BitmapData
	{
		var sc = 2;
		var sz = size * sc;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var bw = sz * 0.115;
		var bh = sz * 0.36;
		var gap = sz * 0.08;
		var cx = sz * 0.5;
		var cy = sz * 0.5;
		g.beginFill(0xF4F6FA, 0.96);
		g.drawRoundRect(cx - gap - bw, cy - bh * 0.5, bw, bh, bw, bw);
		g.drawRoundRect(cx + gap, cy - bh * 0.5, bw, bh, bw, bw);
		g.endFill();
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	static function makeChatBubbleIconBitmap(size:Int):BitmapData
	{
		var sc = 2;
		var sz = size * sc;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var bw = sz * 0.44;
		var bh = sz * 0.33;
		var bx = (sz - bw) * 0.5;
		var by = (sz - bh) * 0.5 - sz * 0.015;
		var st = Math.max(3.6, sz * 0.044);
		g.lineStyle(st, 0xF4F6FA, 0.96);
		g.drawRoundRect(bx, by, bw, bh, sz * 0.09, sz * 0.09);
		g.moveTo(bx + bw * 0.24, by + bh * 0.38);
		g.lineTo(bx + bw * 0.76, by + bh * 0.38);
		g.moveTo(bx + bw * 0.24, by + bh * 0.65);
		g.lineTo(bx + bw * 0.58, by + bh * 0.65);
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	function syncLeaderboardButtonVisuals()
	{
		var shown:Bool = (leaderboardHud != null && leaderboardHud.isBoardVisible());
		if (lbBtnIconShown != null) lbBtnIconShown.visible = shown;
		if (lbBtnIconHidden != null) lbBtnIconHidden.visible = !shown;
	}

	static function makeLeaderboardIconBitmap(size:Int, hidden:Bool):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		var barAlpha:Float = hidden ? 0.42 : 0.94;
		sh.graphics.beginFill(0xFFFFFF, barAlpha);
		sh.graphics.drawRoundRect(16, 29, 9, 20, 3, 3);
		sh.graphics.drawRoundRect(29, 19, 10, 30, 3, 3);
		sh.graphics.drawRoundRect(43, 35, 9, 14, 3, 3);
		sh.graphics.endFill();
		if (hidden)
		{
			// clean diagonal slash when leaderboard is hidden
			sh.graphics.lineStyle(4.2, 0xFFFFFF, 0.95);
			sh.graphics.moveTo(18, 18);
			sh.graphics.lineTo(50, 50);
		}
		bmp.draw(sh);
		return bmp;
	}

	public static function makeMiuixMicCircleBg(size:Int, state:Int):BitmapData
	{
		var sc = 2;
		var bmp = new BitmapData(size * sc, size * sc, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = size * sc * 0.5;
		var r = size * sc * 0.47;
		var fillCol:Int = (state == 2) ? 0x102218 : ((state == 1) ? 0x161D2E : 0x12141A);
		var fillAlpha:Float = (state == 2) ? 0.68 : 0.62;
		var borderCol:Int = (state == 2) ? 0x36DA7A : ((state == 1) ? 0x4D8DFF : 0xFFFFFF);
		var borderAlpha:Float = (state == 2) ? 0.72 : ((state == 1) ? 0.52 : 0.34);
		g.beginFill(fillCol, fillAlpha);
		g.drawCircle(cx, cx, r);
		g.endFill();
		var gm = new openfl.geom.Matrix();
		gm.createGradientBox(size * sc, size * sc, Math.PI * 0.5, 0, 0);
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0x000000], [0.16, 0.03, 0.08], [0, 125, 255], gm);
		g.drawCircle(cx, cx, r);
		g.endFill();
		g.lineStyle(2.4, borderCol, borderAlpha);
		g.drawCircle(cx, cx, r);
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	static function makeMiuixMicSpeakingRing(size:Int):BitmapData
	{
		var sc = 2;
		var bmp = new BitmapData(size * sc, size * sc, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = size * sc * 0.5;
		var r = size * sc * 0.47;
		g.lineStyle(4.2, 0x30D670, 0.95);
		g.drawCircle(cx, cx, r);
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	static function makeMiuixMicGlyphBitmap(size:Int, state:Int):BitmapData
	{
		var sc = 2;
		var sz = size * sc;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var col:Int = (state == 2) ? 0x36DA7A : ((state == 1) ? 0xF4F6FA : 0xB8BEC8);
		var cx = sz * 0.5 - (state == 2 ? sz * 0.05 : 0);
		var cy = sz * 0.46;
		var mw = sz * 0.17;
		var mh = sz * 0.28;
		// capsule mic head
		g.beginFill(col, 0.96);
		g.drawRoundRect(cx - mw * 0.5, cy - mh * 0.5, mw, mh, mw, mw);
		g.endFill();
		// U-shaped cradle arc
		var st = Math.max(3.5, sz * 0.044);
		g.lineStyle(st, col, 0.96);
		var cr = sz * 0.145;
		var acy = cy + sz * 0.025;
		g.moveTo(cx - cr, acy);
		var steps = 16;
		for (i in 1...steps + 1)
		{
			var ang = Math.PI - (Math.PI * i / steps);
			g.lineTo(cx + Math.cos(ang) * cr, acy + Math.sin(ang) * cr);
		}
		// stem + base
		g.moveTo(cx, acy + cr);
		g.lineTo(cx, acy + cr + sz * 0.075);
		g.moveTo(cx - sz * 0.09, acy + cr + sz * 0.075);
		g.lineTo(cx + sz * 0.09, acy + cr + sz * 0.075);

		if (state == 0)
		{
			// clean coral-red slash when muted
			g.lineStyle(Math.max(4.5, sz * 0.052), 0xEF4444, 0.96);
			g.moveTo(sz * 0.30, sz * 0.29);
			g.lineTo(sz * 0.70, sz * 0.71);
		}

		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	static function makeMiniUserGlyphBitmap(size:Int):BitmapData
	{
		var sc = 2;
		var sz = size * sc;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		g.beginFill(0xFFFFFF, 0.14);
		g.drawRoundRect(1, 1, sz - 2, sz - 2, sz * 0.32, sz * 0.32);
		g.endFill();
		g.lineStyle(2.0, 0xFFFFFF, 0.26);
		g.drawRoundRect(1, 1, sz - 2, sz - 2, sz * 0.32, sz * 0.32);
		g.lineStyle(2.6, 0xE2E8F0, 0.92);
		g.drawCircle(sz * 0.5, sz * 0.38, sz * 0.14);
		g.moveTo(sz * 0.26, sz * 0.78);
		g.curveTo(sz * 0.5, sz * 0.52, sz * 0.74, sz * 0.78);
		bmp.draw(sh, null, null, null, null, true);
		var out = new BitmapData(size, size, true, 0x00000000);
		var m = new openfl.geom.Matrix();
		m.scale(0.5, 0.5);
		out.draw(bmp, m, null, null, null, true);
		bmp.dispose();
		return out;
	}

	static final VOICE_BAR_WEIGHTS:Array<Float> = [0.68, 1.0, 0.85, 0.62];

	override public function destroy()
	{
		if (unreadDot != null) FlxTween.cancelTweensOf(unreadDot.scale);
		_bubbles.clear();
		toastSprites = [];
		resolveSpeakerAnchor = null;
		leaderboardHud = null;
		if (OnlineManager.onInGameChatAdded == onIncomingChat)
			OnlineManager.onInGameChatAdded = null;
		if (inputField != null && PsychUIInputText.focusOn == inputField.input)
			PsychUIInputText.focusOn = null;
		if (activeInstance == this)
			activeInstance = null;
		super.destroy();
	}
}
