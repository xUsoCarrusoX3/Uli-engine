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
	var micBtnIcon:FlxSprite;
	var micLastEnabled:Bool = false;
	var emoteBtnBg:FlxSprite;
	var emoteBtnIcon:FlxSprite;
	var voiceHudBg:FlxSprite;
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

	static function makeEmoteIconBitmap(size:Int):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var shp = new Shape();
		var g = shp.graphics;
		var cx = size * 0.5;
		var cy = size * 0.5;
		var r = size * 0.24;
		g.lineStyle(3.2, 0xFFFFFFFF, 1.0);
		g.drawCircle(cx, cy, r);
		g.lineStyle(0, 0, 0);
		g.beginFill(0xFFFFFFFF, 1.0);
		g.drawCircle(cx - r * 0.36, cy - r * 0.22, 2.4);
		g.drawCircle(cx + r * 0.36, cy - r * 0.22, 2.4);
		g.endFill();
		g.lineStyle(2.8, 0xFFFFFFFF, 1.0);
		g.moveTo(cx - r * 0.44, cy + r * 0.14);
		g.curveTo(cx, cy + r * 0.64, cx + r * 0.44, cy + r * 0.14);
		bmp.draw(shp, null, null, null, null, true);
		return bmp;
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

		// circular chat button matching the exact game pause button aesthetic
		if (pCircle != null)
		{
			chatBtnBg = new FlxSprite(chatX, chatY).loadGraphic(pCircle);
			chatBtnBg.setGraphicSize(btnSize, btnSize);
			chatBtnBg.updateHitbox();
			chatBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			chatBtnBg.alpha = baseBgAlpha;
		}
		else
		{
			chatBtnBg = new FlxSprite(chatX, chatY, makeCircleButtonBgBitmap(btnSize));
			chatBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			chatBtnBg.alpha = 0.85;
		}
		chatBtnBg.scrollFactor.set();
		chatBtnBg.cameras = [cam];
		add(chatBtnBg);

		chatBtnIcon = new FlxSprite(chatX, chatY, makeChatBubbleIconBitmap(btnSize));
		chatBtnIcon.antialiasing = ClientPrefs.data.antialiasing;
		chatBtnIcon.alpha = baseIconAlpha;
		chatBtnIcon.scrollFactor.set();
		chatBtnIcon.cameras = [cam];
		add(chatBtnIcon);

		// unread notification badge dot
		unreadDot = new FlxSprite(chatX + btnSize - 17, chatY + 4).loadGraphic(MiuixUI.makeCircleBitmap(14, MiuixUI.COL_PRIMARY));
		unreadDot.scrollFactor.set();
		unreadDot.cameras = [cam];
		unreadDot.visible = false;
		add(unreadDot);

		// circular leaderboard hide/show toggle button right beside chat
		if (leaderboardHud != null)
		{
			var lbX:Float = getLeaderboardButtonX();
			var lbY:Float = getChatButtonY();
			if (pCircle != null)
			{
				lbBtnBg = new FlxSprite(lbX, lbY).loadGraphic(pCircle);
				lbBtnBg.setGraphicSize(btnSize, btnSize);
				lbBtnBg.updateHitbox();
				lbBtnBg.antialiasing = ClientPrefs.data.antialiasing;
				lbBtnBg.alpha = baseBgAlpha;
			}
			else
			{
				lbBtnBg = new FlxSprite(lbX, lbY, makeCircleButtonBgBitmap(btnSize));
				lbBtnBg.antialiasing = ClientPrefs.data.antialiasing;
				lbBtnBg.alpha = 0.85;
			}
			lbBtnBg.scrollFactor.set();
			lbBtnBg.cameras = [cam];
			add(lbBtnBg);

			lbBtnIconShown = new FlxSprite(lbX, lbY, makeLeaderboardIconBitmap(btnSize, false));
			lbBtnIconShown.antialiasing = ClientPrefs.data.antialiasing;
			lbBtnIconShown.alpha = baseIconAlpha;
			lbBtnIconShown.scrollFactor.set();
			lbBtnIconShown.cameras = [cam];
			add(lbBtnIconShown);

			lbBtnIconHidden = new FlxSprite(lbX, lbY, makeLeaderboardIconBitmap(btnSize, true));
			lbBtnIconHidden.antialiasing = ClientPrefs.data.antialiasing;
			lbBtnIconHidden.alpha = baseIconAlpha;
			lbBtnIconHidden.scrollFactor.set();
			lbBtnIconHidden.cameras = [cam];
			add(lbBtnIconHidden);

			syncLeaderboardButtonVisuals();
		}

		// circular voice chat mic toggle button right beside leaderboard
		var micX:Float = getMicButtonX();
		var micY:Float = getChatButtonY();
		if (pCircle != null)
		{
			micBtnBg = new FlxSprite(micX, micY).loadGraphic(pCircle);
			micBtnBg.setGraphicSize(btnSize, btnSize);
			micBtnBg.updateHitbox();
			micBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			micBtnBg.alpha = baseBgAlpha;
		}
		else
		{
			micBtnBg = new FlxSprite(micX, micY, makeCircleButtonBgBitmap(btnSize));
			micBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			micBtnBg.alpha = 0.85;
		}
		micBtnBg.scrollFactor.set();
		micBtnBg.cameras = [cam];
		add(micBtnBg);

		var micInitGfx = Paths.image(OnlineVoiceChat.micEnabled ? 'online/icons/mic' : 'online/icons/mic_muted');
		if (micInitGfx != null && Paths.isGraphicValid(micInitGfx))
		{
			micBtnIcon = new FlxSprite(micX + 16, micY + 16, micInitGfx);
			micBtnIcon.setGraphicSize(36, 36);
			micBtnIcon.updateHitbox();
			micBtnIcon.antialiasing = ClientPrefs.data.antialiasing;
			micBtnIcon.alpha = baseIconAlpha;
			micBtnIcon.scrollFactor.set();
			micBtnIcon.cameras = [cam];
			add(micBtnIcon);
		}
		micLastEnabled = OnlineVoiceChat.micEnabled;

		// circular in-Round emote wheel button to the left of mic
		var emX:Float = getEmoteButtonX();
		var emY:Float = getChatButtonY();
		if (pCircle != null)
		{
			emoteBtnBg = new FlxSprite(emX, emY).loadGraphic(pCircle);
			emoteBtnBg.setGraphicSize(btnSize, btnSize);
			emoteBtnBg.updateHitbox();
			emoteBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			emoteBtnBg.alpha = baseBgAlpha;
		}
		else
		{
			emoteBtnBg = new FlxSprite(emX, emY, makeCircleButtonBgBitmap(btnSize));
			emoteBtnBg.antialiasing = ClientPrefs.data.antialiasing;
			emoteBtnBg.alpha = 0.85;
		}
		emoteBtnBg.scrollFactor.set();
		emoteBtnBg.cameras = [cam];
		emoteBtnBg.visible = (onEmoteClick != null);
		add(emoteBtnBg);

		emoteBtnIcon = new FlxSprite(emX, emY, makeEmoteIconBitmap(btnSize));
		emoteBtnIcon.antialiasing = ClientPrefs.data.antialiasing;
		emoteBtnIcon.alpha = baseIconAlpha;
		emoteBtnIcon.scrollFactor.set();
		emoteBtnIcon.cameras = [cam];
		emoteBtnIcon.visible = (onEmoteClick != null);
		add(emoteBtnIcon);

		// live in-Game speaking indicator pill (shows active speaker + mic icon + 4 dancing EQ bars)
		var vhW = 196;
		var vhH = 28;
		var vhX:Float = FlxG.width - vhW - 18;
		var vhY:Float = getChatButtonY() + btnSize + 10;
		voiceHudBg = OnlineUiKit.makeGlassPanel(vhX, vhY, vhW, vhH, OnlineUiKit.BG_GLASS_DOCK, 12, OnlineUiKit.BORDER_STRONG, 1.1, false, cam);
		voiceHudBg.visible = false;
		add(voiceHudBg);
		var vhMic = Paths.image('online/icons/mic');
		if (vhMic != null && Paths.isGraphicValid(vhMic))
		{
			voiceHudIcon = new FlxSprite(vhX + 7, vhY + 5, vhMic);
			voiceHudIcon.setGraphicSize(18, 18);
			voiceHudIcon.updateHitbox();
			voiceHudIcon.antialiasing = true;
			voiceHudIcon.color = OnlineUiKit.TXT_PRIMARY;
			voiceHudIcon.scrollFactor.set();
			voiceHudIcon.cameras = [cam];
			voiceHudIcon.visible = false;
			add(voiceHudIcon);
		}
		voiceHudTxt = MiuixUI.makeText(vhX + 29, vhY + 6, vhW - 72, '', 11, OnlineUiKit.TXT_PRIMARY, true, LEFT, cam);
		voiceHudTxt.visible = false;
		add(voiceHudTxt);
		voiceHudBars = [];
		for (bi in 0...4)
		{
			var bar = new FlxSprite(vhX + vhW - 38 + bi * 8, vhY + vhH - 6).makeGraphic(4, 1, 0xFFFFFFFF, false, '__ouik_white_4x1');
			bar.origin.set(0, 1);
			bar.scale.set(1.0, 4.0);
			bar.scrollFactor.set();
			bar.cameras = [cam];
			bar.visible = false;
			add(bar);
			voiceHudBars.push(bar);
		}

		// on PC without TouchHitbox, render a matching pause button right beside chat
		if (showPcPauseBtn)
		{
			var pFrames = Paths.getSparrowAtlas('pauseButton');
			if (pCircle != null && pFrames != null)
			{
				pcPauseBg = new FlxSprite(pauseX, pauseY).loadGraphic(pCircle);
				pcPauseBg.setGraphicSize(btnSize, btnSize);
				pcPauseBg.updateHitbox();
				pcPauseBg.antialiasing = ClientPrefs.data.antialiasing;
				pcPauseBg.alpha = baseBgAlpha;
				pcPauseBg.scrollFactor.set();
				pcPauseBg.cameras = [cam];
				add(pcPauseBg);

				pcPauseIcon = new FlxSprite();
				pcPauseIcon.frames = pFrames;
				pcPauseIcon.animation.addByIndices('idle', 'pause', [0], '', 24, false);
				pcPauseIcon.animation.play('idle');
				pcPauseIcon.antialiasing = ClientPrefs.data.antialiasing;
				pcPauseIcon.scale.set(0.42, 0.42);
				pcPauseIcon.updateHitbox();
				pcPauseIcon.setPosition(pcPauseBg.x + (pcPauseBg.width - pcPauseIcon.width) * 0.5, pcPauseBg.y + (pcPauseBg.height - pcPauseIcon.height) * 0.5);
				pcPauseIcon.alpha = baseIconAlpha;
				pcPauseIcon.scrollFactor.set();
				pcPauseIcon.cameras = [cam];
				add(pcPauseIcon);
			}
			else
			{
				pcPauseBg = new FlxSprite(pauseX, pauseY, makePauseFallbackBitmap(btnSize));
				pcPauseBg.antialiasing = ClientPrefs.data.antialiasing;
				pcPauseBg.alpha = 0.85;
				pcPauseBg.scrollFactor.set();
				pcPauseBg.cameras = [cam];
				add(pcPauseBg);
			}
		}
	}

	function buildFloatingToast()
	{
		toastW = Std.int(Math.min(392, FlxG.width - 32));
		var th = 64;
		toastX = FlxG.width - toastW - 16;
		toastY = 96;

		toastBg = OnlineUiKit.makeGlassPanel(toastX, toastY, toastW, th, OnlineUiKit.BG_GLASS_DOCK, 13, OnlineUiKit.BORDER_SUBTLE, 1.0, false, chatCam);
		toastBg.visible = false;
		add(toastBg);

		toastAccent = OnlineUiKit.makeGlassPanel(toastX + 4, toastY + 8, 3, th - 16, OnlineUiKit.ACCENT_BLUE, 2, 0, 0, false, chatCam);
		toastAccent.visible = false;
		add(toastAccent);

		toastLinesGroup = new FlxGroup();
		toastLinesGroup.visible = false;
		add(toastLinesGroup);

		toastTextGroup = new FlxGroup();
		toastTextGroup.visible = false;
		add(toastTextGroup);

		toastRowPairs = [];
		for (ri in 0...4)
		{
			var pTxt = new FlxText(toastX + 14, toastY + 9 + ri * 20, toastW - 26, '', 13);
			pTxt.setFormat(Paths.resolveUiFontForText(null), 13, OnlineUiKit.TXT_PRIMARY, LEFT,
				!OnlineUiKit.isDarkMode ? flixel.text.FlxText.FlxTextBorderStyle.NONE : flixel.text.FlxText.FlxTextBorderStyle.OUTLINE, 0x99000000);
			pTxt.borderSize = 1.0;
			pTxt.wordWrap = false;
			pTxt.active = false;
			pTxt.visible = false;
			pTxt.scrollFactor.set();
			pTxt.cameras = [chatCam];
			toastTextGroup.add(pTxt);

			var bTxt = new FlxText(toastX + 14, toastY + 9 + ri * 20, toastW - 26, '', 13);
			bTxt.setFormat(Paths.resolveUiFontForText(null), 13, OnlineUiKit.TXT_PRIMARY, LEFT,
				!OnlineUiKit.isDarkMode ? flixel.text.FlxText.FlxTextBorderStyle.NONE : flixel.text.FlxText.FlxTextBorderStyle.OUTLINE, 0x99000000);
			bTxt.borderSize = 1.1;
			bTxt.wordWrap = false;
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

		// modern translucent midnight glass in-game chat drawer (v2 layout)
		drawerW = Std.int(Math.min(404, FlxG.width - 32));
		drawerH = 304;
		drawerX = Math.max(12, FlxG.width - drawerW - 16);
		drawerY = 94;

		drawerGroup.add(OnlineUiKit.makeGlassPanel(drawerX, drawerY, drawerW, drawerH,
			!OnlineUiKit.isDarkMode ? OnlineUiKit.BG_PANEL : 0xF0242424, 16, OnlineUiKit.BORDER_SUBTLE, 1.1, false, cam));
		drawerGroup.add(OnlineUiKit.makeDivider(drawerX + 12, drawerY + 40, drawerW - 24, OnlineUiKit.BORDER_SUBTLE, cam));

		drawerGroup.add(MiuixUI.makeText(drawerX + 16, drawerY + 12, 96, 'Chat', 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, cam));
		var chatKeyLbl:String = (backend.Controls.instance != null) ? backend.Controls.instance.getOnlineChatKeyLabel() : 'T';
		drawerHintTxt = MiuixUI.makeText(drawerX + 70, drawerY + 15, drawerW - 116, #if mobile 'Tap below to type' #else '$chatKeyLbl close / Enter send' #end, 10, OnlineUiKit.TXT_MUTED, false, LEFT, cam);
		drawerGroup.add(drawerHintTxt);

		closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(drawerX + drawerW - 38, drawerY + 8, 26, 26, 'X', function() closeDrawer(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.ACCENT_RED, OnlineUiKit.TXT_PRIMARY, 9, 11, cam), 9);
		drawerGroup.add(closeBtn);

		// recessed translucent dark message stream
		drawerGroup.add(OnlineUiKit.makeGlassPanel(drawerX + 12, drawerY + 46, drawerW - 24, 152, OnlineUiKit.BG_INSET, 11, OnlineUiKit.BORDER_SUBTLE, 1.0, false, cam));
		feedEmptyTxt = MiuixUI.makeText(drawerX + 22, drawerY + 58, drawerW - 44, 'No messages yet. Say hi!', 12, OnlineUiKit.TXT_MUTED, false, LEFT, cam);
		drawerGroup.add(feedEmptyTxt);
		feedRowPairs = [];
		for (ri in 0...7)
		{
			var pTxt = new FlxText(drawerX + 18, drawerY + 52 + ri * 20, drawerW - 36, '', 13);
			pTxt.setFormat(Paths.resolveUiFontForText(null), 13, OnlineUiKit.TXT_PRIMARY, LEFT, flixel.text.FlxText.FlxTextBorderStyle.NONE, FlxColor.BLACK);
			pTxt.wordWrap = false;
			pTxt.active = false;
			pTxt.visible = false;
			pTxt.scrollFactor.set();
			pTxt.cameras = [cam];
			drawerGroup.add(pTxt);

			var bTxt = new FlxText(drawerX + 18, drawerY + 52 + ri * 20, drawerW - 36, '', 13);
			bTxt.setFormat(Paths.resolveUiFontForText(null), 13, OnlineUiKit.TXT_PRIMARY, LEFT, flixel.text.FlxText.FlxTextBorderStyle.NONE, FlxColor.BLACK);
			bTxt.wordWrap = false;
			bTxt.active = false;
			bTxt.visible = false;
			bTxt.scrollFactor.set();
			bTxt.cameras = [cam];
			drawerGroup.add(bTxt);

			feedRowPairs.push({prefix: pTxt, body: bTxt});
		}
		feedRowsGroup = new FlxGroup();
		drawerGroup.add(feedRowsGroup);

		var eRowY:Float = drawerY + 206;
		var eCount:Int = OnlineEmojiUtil.EMOJIS.length;
		var availW:Int = drawerW - 24;
		var eGap = 3;
		var eSlotW = Std.int(Math.max(24, Math.floor((availW - (eCount - 1) * eGap) / eCount)));
		var eStartX:Float = drawerX + 12 + Math.floor((availW - (eCount * eSlotW + (eCount - 1) * eGap)) * 0.5);
		var icoSz = Std.int(Math.min(20, eSlotW - 6));
		for (ei in 0...eCount)
		{
			var em = OnlineEmojiUtil.EMOJIS[ei];
			var ex:Float = eStartX + ei * (eSlotW + eGap);
			var eb = new MiuixButton(ex, eRowY, eSlotW, 30, '', function()
			{
				if (inputField != null && inputField.text.trim().length > 0)
					inputField.text = inputField.text + ' ' + em.code;
				else
				{
					OnlineManager.sendChat(em.code);
					closeDrawer();
				}
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 9, 10, cam);
			drawerGroup.add(eb);
			quickBtns.push(eb);

			var icoGfx = OnlineEmojiUtil.getEmojiGraphic(em.id, icoSz);
			if (icoGfx != null)
			{
				var ico = new FlxSprite(ex + Math.floor((eSlotW - icoSz) * 0.5), eRowY + Math.floor((30 - icoSz) * 0.5), icoGfx);
				ico.scrollFactor.set();
				ico.cameras = [cam];
				drawerGroup.add(ico);
			}
		}

		// capsule input + send pill
		var inpY:Float = drawerY + 246;
		inputField = OnlineUiKit.themeInput(new MiuixInputField(drawerX + 12, inpY, drawerW - 102, 38, '', 'Message...', 13, cam));
		inputField.maxLength = OnlineManager.MAX_CHAT_CHARS;
		inputField.input.androidSendAction = true;
		inputField.onSubmit = sendAndClose;
		drawerGroup.add(inputField);

		sendBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(drawerX + drawerW - 82, inpY, 70, 38, 'Send', function() sendAndClose(),
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 12, 13, cam), 12);
		drawerGroup.add(sendBtn);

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
		#if !mobile
		if (drawerHintTxt != null)
		{
			var chatKeyLbl:String = (backend.Controls.instance != null) ? backend.Controls.instance.getOnlineChatKeyLabel() : 'T';
			drawerHintTxt.text = '$chatKeyLbl toggle / Enter send';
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
		var wrapped = buildWrappedRowsForEntries(recentToastEntries, toastW - 24, 18);
		var maxRows = Std.int(Math.min(toastRowPairs.length, wrapped.length));
		var startIdx:Int = wrapped.length - maxRows;
		for (ri in 0...maxRows)
		{
			layoutWrappedChatRow(toastRowPairs[ri], toastLinesGroup, toastSprites, toastX + 12, toastY + 9 + ri * 20, toastW - 24, 18, wrapped[startIdx + ri], chatCam);
		}
		if (toastBg != null && maxRows > 0)
		{
			var nextH = Std.int(Math.max(44, 18 + maxRows * 20));
			toastBg.loadGraphic(OnlineUiKit.getPanelGraphic(toastW, nextH, 0xA8070B16, 13, 0x3894A3B8, 1.1, false));
			if (toastAccent != null)
				toastAccent.loadGraphic(OnlineUiKit.getPanelGraphic(3, Std.int(Math.max(16, nextH - 16)), 0xFF38BDF8, 2, 0, 0, false));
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
		for (pair in feedRowPairs)
		{
			if (pair != null) { pair.prefix.visible = false; pair.body.visible = false; }
		}
		if (OnlineManager.chatLog.length == 0)
		{
			if (feedEmptyTxt != null) feedEmptyTxt.visible = true;
			return;
		}
		if (feedEmptyTxt != null) feedEmptyTxt.visible = false;
		var maxRows:Int = feedRowPairs.length > 0 ? feedRowPairs.length : 7;
		var wrapped = buildWrappedRowsForEntries(OnlineManager.chatLog, drawerW - 36, 16);
		var total:Int = wrapped.length;
		var maxScroll = Std.int(Math.max(0, total - maxRows));
		if (_feedScrollOffset < 0) _feedScrollOffset = 0;
		if (_feedScrollOffset > maxScroll) _feedScrollOffset = maxScroll;
		var end:Int = total - _feedScrollOffset;
		var start = Std.int(Math.max(0, end - maxRows));
		var rowIdx = 0;
		for (i in start...end)
		{
			if (rowIdx < feedRowPairs.length)
				layoutWrappedChatRow(feedRowPairs[rowIdx], feedRowsGroup, null, drawerX + 18, drawerY + 48 + rowIdx * 20, drawerW - 36, 16, wrapped[i], cam);
			rowIdx++;
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);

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
				if (mp.x >= drawerX + 12 && mp.x <= drawerX + drawerW - 12 && mp.y >= drawerY + 42 && mp.y <= drawerY + 194)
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

		if (micBtnIcon != null && OnlineVoiceChat.micEnabled != micLastEnabled)
		{
			micLastEnabled = OnlineVoiceChat.micEnabled;
			var mg = Paths.image(micLastEnabled ? 'online/icons/mic' : 'online/icons/mic_muted');
			if (mg != null && Paths.isGraphicValid(mg))
			{
				micBtnIcon.loadGraphic(mg);
				micBtnIcon.setGraphicSize(36, 36);
				micBtnIcon.updateHitbox();
			}
		}
		if (micBtnBg != null)
			micBtnBg.color = OnlineVoiceChat.micEnabled ? 0xFF4ADE80 : 0xFFFFFFFF;

		_voiceHudPhase += elapsed * 14.0;
		var speakers = (!isOpen && OnlineVoiceChat.hasConsent()) ? OnlineVoiceChat.getActiveSpeakers() : null;
		var showVoiceHud:Bool = (speakers != null && speakers.length > 0 && !isOpen);
		if (voiceHudBg != null) voiceHudBg.visible = showVoiceHud;
		if (voiceHudIcon != null) voiceHudIcon.visible = showVoiceHud;
		if (voiceHudTxt != null) voiceHudTxt.visible = showVoiceHud;
		if (showVoiceHud)
		{
			var topSpk = speakers[0];
			for (si in 1...speakers.length)
				if (speakers[si].level > topSpk.level) topSpk = speakers[si];
			var spkName:String = topSpk.id;
			if (OnlineManager.room != null && OnlineManager.room.members != null)
			{
				for (m in OnlineManager.room.members)
				{
					if (m != null && m.id == topSpk.id)
					{
						spkName = OnlineManager.formatMemberDisplay(m);
						break;
					}
				}
			}
			if (speakers.length > 1) spkName += ' +${speakers.length - 1}';
			if (voiceHudTxt != null && voiceHudTxt.text != spkName) voiceHudTxt.text = spkName;
			for (bi in 0...voiceHudBars.length)
			{
				var bar = voiceHudBars[bi];
				bar.visible = true;
				var wave = 0.72 + 0.28 * Math.sin(_voiceHudPhase + bi * 1.6);
				var bh = Math.max(3.0, Math.min(16.0, 3.0 + topSpk.level * 14.0 * VOICE_BAR_WEIGHTS[bi] * wave));
				bar.scale.set(1.0, bh);
				bar.color = (topSpk.level > 0.52) ? 0xFF4ADE80 : 0xFF38BDF8;
			}
		}
		else
		{
			for (bar in voiceHudBars) bar.visible = false;
		}
		if (chatBtnBg != null)
			chatBtnBg.alpha = isOpen ? 0.85 : baseBgAlpha;
		if (lbBtnBg != null && leaderboardHud != null)
			lbBtnBg.alpha = leaderboardHud.isBoardVisible() ? baseBgAlpha : Math.max(0.20, baseBgAlpha * 0.65);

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

	static function makeChatBubbleIconBitmap(size:Int):BitmapData
	{
		var bmp = new BitmapData(size, size, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(0xFFFFFF, 0.94);
		sh.graphics.drawRoundRect(16, 17, 36, 26, 10, 10);
		sh.graphics.moveTo(24, 42);
		sh.graphics.lineTo(19, 51);
		sh.graphics.lineTo(34, 42);
		sh.graphics.endFill();
		// three clean chat dots carved inside the bubble
		sh.graphics.beginFill(0x141722, 0.92);
		sh.graphics.drawCircle(26, 30, 2.7);
		sh.graphics.drawCircle(34, 30, 2.7);
		sh.graphics.drawCircle(42, 30, 2.7);
		sh.graphics.endFill();
		bmp.draw(sh);
		return bmp;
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
